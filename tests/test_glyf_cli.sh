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
printf '<svg viewBox="0 0 20 20"><g transform="translate(1 2)"><polygon fill="#abcdef" opacity="0.5" points="0,0 2,4 6,0"/></g><rect width="1" height="2"/></svg>' > "$TMP/shapes.svg"
printf '<svg viewBox="2 3 50 40"><g transform="translate(5 -1)"><path transform="translate(-8 4)" fill="#10203080" opacity="0.75" fill-rule="evenodd" d="M2 4h6v7M1 3Q2 4 5 6C1 2 3 4 5 6z"/><rect width="3" height="4"/></g><polygon points="1,2 3,4 5,6" fill="currentColor"/></svg>' > "$TMP/nested.svg"
printf '<svg><rect width="1.00001" height="1"/></svg>' > "$TMP/fraction.svg"
for module in std/vex/{geometry,filled}.asm std/font/glyf3_{meta,pack,source,vex}.asm; do
	sapphire_zero_import "${SAPPHIRE:-./sapphire}" "$module" "$TMP"
	sapphire_six_abi_check "${SAPPHIRE:-./sapphire}" "$module" --lint
done
{
	printf 'vex 1\ncanvas 32 32\nwinding evenodd\nfill #1234567F\n'
	for ((i=0; i<12; ++i)); do printf 'rect %d 1 2 3\n' "$i"; done
	printf 'path\nmove -32768 0\ncubic 32767 1 -32768 2 10 3\nend\n'
} > "$TMP/many.vex"
printf 'vex 1\r\ncanvas 32 32\r\n// comment\r\nopacity 0.500000\r\npolygon -1.0 1 3 4 5 6 // end\r\n' > "$TMP/decimal.vex"
printf 'vex 1\ncanvas 32 32\nrect 0.000001 0 1 1\n' > "$TMP/fraction.vex"
for target in sysv_x64 aapcs64; do
	"${SAPPHIRE:-./sapphire}" build --prune --target "$target" "$TMP/main.asm" -o "$TMP/$target"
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
	cli import "$TMP/$target.vex" --char A -o "$TMP/from-vex.glyft"
	cli import "$TMP/id.svg" --char A -o "$TMP/from-svg.glyft"
	cmp "$TMP/from-vex.glyft" "$TMP/from-svg.glyft"
	python3 -m tools.glyf build "$TMP/from-svg.glyft" -o "$TMP/icon.glyf"
	cli import "$TMP/id.svg" --char A -o "$TMP/native.glyf"
	cmp "$TMP/icon.glyf" "$TMP/native.glyf"
	cli export "$TMP/native.glyf" --char A -o "$TMP/roundtrip.svg"
	cmp "$TMP/id.svg" "$TMP/roundtrip.svg"
	for artwork in nested.svg shapes.svg many.vex decimal.vex; do
		cli import "$TMP/$artwork" -o "$TMP/${artwork%.*}.glyft"
		cli import "$TMP/$artwork" -o "$TMP/native.glyf"
		python3 -m tools.glyf build "$TMP/${artwork%.*}.glyft" -o "$TMP/reference.glyf"
		cmp "$TMP/reference.glyf" "$TMP/native.glyf"
		if [[ $artwork == *.svg ]]; then
			cli svg-to-vex "$TMP/$artwork" -o "$TMP/indirect.vex"
			cli import "$TMP/indirect.vex" -o "$TMP/indirect.glyf"
			cmp "$TMP/native.glyf" "$TMP/indirect.glyf"
		fi
	done
	grep -q 'layer part0 #10203080 -5 0 191' "$TMP/nested.glyft"
	grep -q 'layer part2 current -2 3 255' "$TMP/nested.glyft"
	for shape in '<circle r="1"/>' '<path d="M0 1A2 3 0 0 1 4 5"/>' '<rect width="4" height="4" rx="1"/>' '<path stroke="red" d="M1 2L3 4"/>' '<g transform="scale(2)"><rect width="1" height="1"/></g>'; do
		printf '<svg><rect width="2" height="2"/>%s</svg>' "$shape" > "$TMP/reject.svg"
		if cli import "$TMP/reject.svg" -o "$TMP/native.glyf" 2> "$TMP/error"; then exit 1; fi
		grep -q 'static filled' "$TMP/error"
		cmp "$TMP/reference.glyf" "$TMP/native.glyf"
	done
	grep -q 'layer part0 #ABCDEF 1 -2 128' "$TMP/shapes.glyft"
	grep -q 'layer part1 #000000$' "$TMP/shapes.glyft"
	grep -q 'line 2 16' "$TMP/shapes.glyft"
	grep -q 'move -1 31' "$TMP/decimal.glyft"
	grep -q 'layer part0 #000000 0 0 128' "$TMP/decimal.glyft"
	if cli import "$TMP/fraction.vex" -o "$TMP/native.glyf" 2> "$TMP/error"; then exit 1; fi
	grep -q 'integral' "$TMP/error"
	if cli import "$TMP/fraction.svg" -o "$TMP/native.glyf" 2> "$TMP/error"; then exit 1; fi
	grep -q 'integral' "$TMP/error"
	cmp "$TMP/reference.glyf" "$TMP/native.glyf"
	if cli export "$TMP/signal.glyf" --char A --budget 1 -o "$TMP/id.svg" 2> "$TMP/error"; then exit 1; fi
	grep -q 'budget' "$TMP/error"
	if cli svg-to-vex "$TMP/bad.svg" -o "$TMP/id.svg" 2> "$TMP/error"; then exit 1; fi
	grep -q 'unsupported SVG' "$TMP/error"
	cmp "$TMP/$target.svg" "$TMP/id.svg"
done
cmp "$TMP/sysv_x64.vex" "$TMP/aapcs64.vex"
