#!/usr/bin/env bash
# Reproducibly sync the pinned freestanding L1 QF_ABV + Model-Checker
# core of Unown into third_party/unown/ and refresh SHA256SUMS.
#
# Usage:
#   bash tools/sync_unown_snapshot.sh [--from /path/to/unown] [--check]
#
# Keeps upstream Unown completely untouched and independently buildable.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SNAP="$ROOT/third_party/unown"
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
import hashlib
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

begin = '// Begin pinned Unown L1 modules\n'
end = '// End pinned Unown L1 modules\n'
if text.count(begin) != 1 or text.count(end) != 1 or text.index(begin) >= text.index(end):
    sys.exit(f'{solver}: missing, repeated or misordered Unown L1 boundaries')
actual = text[text.index(begin) + len(begin):text.index(end)]
if hashlib.sha256(actual.encode()).hexdigest() != pin['upstream']['embedded_sha256']:
    sys.exit(f'{solver}: flattened EXE1 region differs from the pinned snapshot')
PY
	echo "unown snapshot checksums, identity and embedded modules OK"
	exit 0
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

# Normalize upstream build imports without generating intermediate assembly.
for mod in "${HYDRO_MODS[@]}"; do
	mkdir -p "$SNAP/$(dirname "$mod")"
	python3 - "$UNOWN_DIR/$mod.hydro" "$SNAP/$mod.hydro" "$ROOT" <<'PY'
from pathlib import Path
import re
import sys
source, destination, root = map(Path, sys.argv[1:])
def canonical(match):
    path = match[1].removeprefix('build/asm/')
    if path.startswith('unown/'):
        path = 'third_party/unown/' + path
    if path.startswith(('third_party/unown/', 'std/')) and not (root / path).exists():
        path = str(Path(path).with_suffix('.hydro'))
    return f'import "{path}"'
destination.write_text(re.sub(r'^import "([^"\n]+\.asm)"', canonical, source.read_text(), flags=re.M))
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
		FILES+=("$mod.hydro")
	done
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "${FILES[@]}" > SHA256SUMS
	else
		shasum -a 256 "${FILES[@]}" > SHA256SUMS
	fi
)

echo "Synced Unown freestanding QF_ABV core snapshot ($SHORT) into third_party/unown/"
