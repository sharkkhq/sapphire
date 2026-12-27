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
	echo "unown snapshot checksums OK"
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
