#!/usr/bin/env bash
# Reproducibly sync and compile the pinned freestanding L1 QF_ABV + Model-Checker
# core of Unown into third_party/unown/ and refresh SHA256SUMS.
#
# Usage:
#   bash tools/sync_unown_snapshot.sh [--from /path/to/unown] [--check]
#
# Keeps upstream Unown completely untouched and independently buildable.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SNAP="$ROOT/third_party/unown"
HYDRO="$ROOT/hydro"
UNOWN_DIR="${UNOWN_DIR:-$HOME/Sharkk/unown}"
CHECK_ONLY=0

while [ $# -gt 0 ]; do
	case "$1" in
		--from)
			UNOWN_DIR="$2"
			shift 2
			;;
		--check)
			CHECK_ONLY=1
			shift
			;;
		*)
			echo "Usage: $0 [--from /path/to/unown] [--check]" >&2
			exit 2
			;;
	esac
done

if [ "$CHECK_ONLY" -eq 1 ]; then
	cd "$SNAP"
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum -c SHA256SUMS
	else
		shasum -a 256 -c SHA256SUMS
	fi
	python3 - "$ROOT/src/compiler/verify/unown_solver.asm" <<'PY'
import difflib
from pathlib import Path
import re
import sys
import tomllib

solver = Path(sys.argv[1])
text = solver.read_text()
pin = tomllib.loads(Path('UPSTREAM.toml').read_text())
short = pin['upstream']['short_commit']
identities = re.findall(r'^\s*byte "unown-embedded \(([^)]*)\)", 0$', text, re.M)
if identities != [short]:
    sys.exit(f'{solver}: expected pinned short_commit {short!r}, found {identities!r}')

# Reproduce EXE1 flattening from the snapshot, never from the embedded bodies.
# Imports and region wrappers disappear; module-local symbols get unique prefixes.
def flatten(path, prefix):
    source = path.read_text()
    imports = re.findall(r'^import ".*" as (\w+)$', source, re.M)
    source = re.sub(r'^(?:module_version |import |region ).*\n|^end\n(?=\nregion |\n?// @hydro-provenance)',
                    '', source, flags=re.M)
    names = re.findall(r'^(?:struct |\talias )?(\w+)(?=[:,]| =)', source, re.M)
    local = re.compile(r'(?<!\.)\b(?:' + '|'.join(names) + r')\b')
    qualified = re.compile(r'\b(' + '|'.join(imports) + r')\.(\w+)')
    def qualify(match):
        module, symbol = match.groups()
        if module == 'abi' and symbol[0].islower():
            return match[0]  # Sapphire ABI registers
        if module == 'smem':
            module = 'mem'
        return f'unown_{module}_{symbol}'

    lines = []
    for line in source.splitlines(keepends=True):
        if line.startswith('//'):
            line = re.sub(r'\babi\.([A-Z]\w*)', r'unown_abi_\1', line)
        else:
            line = qualified.sub(qualify, line)
            line = local.sub(rf'unown_{prefix}_\g<0>', line)
        lines.append(line)
    return ''.join(lines)

prefixes = ['hsh', 'bn', 'ast', 'sat', 'drat', 'fpe', 'mchk', 'bvb', 'tarr']
modules = pin['modules']['l1_hydro']
expected = []
for module, prefix in zip(modules, prefixes, strict=True):
    path = Path(module).with_suffix('.asm')
    expected.append(f'// Pinned third_party/unown/{path} (region contents; nested imports/regions are forbidden in EXE1 includes).\n')
    expected.append(flatten(path, prefix) + '\n')
begin = '// Begin pinned Unown L1 modules\n'
end = '// End pinned Unown L1 modules\n'
if text.count(begin) != 1 or text.count(end) != 1 or text.index(begin) >= text.index(end):
    sys.exit(f'{solver}: missing, repeated or misordered Unown L1 boundaries')
actual = text[text.index(begin) + len(begin):text.index(end)]
expected = ''.join(expected).removesuffix('\n')
if actual != expected:
    print(f'{solver}: embedded Unown modules differ from third_party/unown:', file=sys.stderr)
    sys.stderr.writelines(difflib.unified_diff(expected.splitlines(True), actual.splitlines(True),
                                             'pinned modules', str(solver), n=2))
    sys.exit(1)
PY
	echo "unown snapshot checksums, identity and embedded modules OK"
	exit 0
fi

if [ ! -x "$HYDRO" ]; then
	echo "error: $HYDRO not found; run 'make hydro' first" >&2
	exit 1
fi
if [ ! -d "$UNOWN_DIR/unown" ]; then
	echo "error: upstream Unown directory not found at $UNOWN_DIR" >&2
	exit 1
fi

COMMIT="$(git -C "$UNOWN_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
SHORT="${COMMIT:0:8}"

L0_FILES=(
	unown/abi/types.asm
)

HYDRO_MODS=(
	unown/core/hash
	unown/core/bignum
	unown/core/ast
	unown/sat/cdcl
	unown/proof/drat
	unown/proof/fp_eval
	unown/proof/model_check
	unown/theory/bv_blast
	unown/theory/array
)

# Copy LICENSE and L0 types verbatim
cp -f "$UNOWN_DIR/LICENSE" "$SNAP/LICENSE"
for rel in "${L0_FILES[@]}"; do
	mkdir -p "$SNAP/$(dirname "$rel")"
	cp -f "$UNOWN_DIR/$rel" "$SNAP/$rel"
done

# Copy canonical upstream .hydro sources verbatim
for mod in "${HYDRO_MODS[@]}"; do
	mkdir -p "$SNAP/$(dirname "$mod")"
	cp -f "$UNOWN_DIR/$mod.hydro" "$SNAP/$mod.hydro"
done

# Compile each .hydro reproducibly in an isolated temp workspace using upstream layout
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/unown" "$TMP/build/asm/unown"
cp -r "$SNAP/unown" "$TMP/"

for mod in "${HYDRO_MODS[@]}"; do
	mkdir -p "$TMP/build/asm/$(dirname "$mod")"
	(
		cd "$TMP"
		"$HYDRO" compile --reproducible -I "$ROOT" "$mod.hydro" -o "build/asm/$mod.asm"
	)
	# Rewrite build-relative Unown imports to workspace-relative third_party/unown/ paths
	# so offline Stage-0 bootstrap needs no external package configuration or build/ dir.
	python3 - "$TMP/build/asm/$mod.asm" "$SNAP/$mod.asm" <<'PY'
import sys
src_path, dst_path = sys.argv[1], sys.argv[2]
with open(src_path, "r", encoding="utf-8") as f:
    text = f.read()
text = text.replace('import "build/asm/unown/', 'import "third_party/unown/unown/')
text = text.replace('import "unown/', 'import "third_party/unown/unown/')
with open(dst_path, "w", encoding="utf-8") as f:
    f.write(text)
PY
done

# Refresh SHA256SUMS deterministically
(
	cd "$SNAP"
	FILES=(LICENSE)
	for rel in "${L0_FILES[@]}"; do
		FILES+=("$rel")
	done
	for mod in "${HYDRO_MODS[@]}"; do
		FILES+=("$mod.hydro" "$mod.asm")
	done
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "${FILES[@]}" > SHA256SUMS
	else
		shasum -a 256 "${FILES[@]}" > SHA256SUMS
	fi
)

echo "Synced Unown freestanding QF_ABV core snapshot ($SHORT) into third_party/unown/"
