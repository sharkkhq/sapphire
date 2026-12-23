#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
"${HYDRO:-./hydro}" compile --reproducible tools/glyf/cli.hydro -o "$TMP/cli.asm"
sed 's|build/glyf/cli.asm|./cli.asm|' tools/glyf/main.asm > "$TMP/main.asm"
python3 -m tools.glyf build examples/glyf/signal.glyft -o "$TMP/signal.glyf"
printf '<svg><path fill="url(#paint)" d="M0 0L5 5Z"/></svg>' > "$TMP/bad.svg"
for target in sysv_x64 aapcs64; do
	"${SAPPHIRE:-./sapphire}" build --target "$target" "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
	runner=run_x64
	if [[ $target == aapcs64 ]]; then runner=run_a64; fi
	cli() { "$runner" "$TMP/$target" "$@"; }
	cli inspect "$TMP/signal.glyf" > "$TMP/info"
	grep -qx 'glyphs: 7' "$TMP/info"
	cli export "$TMP/signal.glyf" --char $'\uE001' -o "$TMP/$target.svg"
	cli export "$TMP/signal.glyf" --glyph 6 --face 0 -o "$TMP/id.svg"
	cmp "$TMP/$target.svg" "$TMP/id.svg"
	cli svg-to-vex "$TMP/id.svg" -o "$TMP/$target.vex"
	grep -qx 'fill current' "$TMP/$target.vex"
	grep -qx 'fill #FF6040' "$TMP/$target.vex"
	grep -qx '    quad 300 80 350 80' "$TMP/$target.vex"
	if cli export "$TMP/signal.glyf" --char A --budget 1 -o "$TMP/id.svg" 2> "$TMP/error"; then exit 1; fi
	grep -q 'budget' "$TMP/error"
	if cli svg-to-vex "$TMP/bad.svg" -o "$TMP/id.svg" 2> "$TMP/error"; then exit 1; fi
	grep -q 'unsupported SVG' "$TMP/error"
	cmp "$TMP/$target.svg" "$TMP/id.svg"
done
cmp "$TMP/sysv_x64.vex" "$TMP/aapcs64.vex"
