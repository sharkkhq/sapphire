#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh
SAP="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_glyf3_svg.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export PYTHONDONTWRITEBYTECODE=1

sapphire_zero_import "$SAP" std/font/glyf3_svg.asm "$TMP" || exit 1
echo "PASS: 0-byte import across $SIX_ABI_LIST"
sapphire_six_abi_check "$SAP" std/font/glyf3_svg.asm --lint || exit 1
sapphire_hydro_parity "$HYDRO" "$SAP" std/font/glyf3_svg.hydro std/font/glyf3_svg.asm "$TMP" || exit 1
python3 tools/sync_hydro_std.py --check
echo "PASS: Hydro source and compiled .asm are fresh and reproducible"

python3 -m tools.glyf build examples/glyf/signal.glyft -o "$TMP/signal.glyf"
python3 -m tools.glyf build std/font/fonts.glyf -o "$TMP/five.glyf"

cat > "$TMP/features.glyft" <<'EOF'
glyf 3
family "Features"
units 1000
ascent 800
descent 200

face regular
	palette default
		translucent #12AB3480
		clear #01020300
		solid #AABBCC
	end
	glyph empty U+0020
		advance 300
	end
	glyph base U+0041
		advance 600
		move 10 20
		cubic 20 120 80 120 90 20
		close
	end
	glyph eo U+0042
		advance 600
		fill evenodd
		move 0 0
		line 100 0
		line 100 100
		line 0 100
		close
		move 20 20
		line 80 20
		line 80 80
		line 20 80
		close
	end
	glyph eo_comp U+0043
		advance 600
		fill evenodd
		use base at 5 10
	end
	glyph mid U+0044
		advance 600
		use base at 10 20
	end
	glyph nested U+0045
		advance 600
		use mid at 30 40
	end
	glyph layered U+0046
		advance 600
		layer empty solid 0 0 255
		layer eo translucent 10 20 51
		layer nested current 5 -10 51
		layer base clear 0 0 0
	end
	glyph stroke_only U+0047
		advance 600
		move 0 0
		line 100 100
		open
	end
	glyph mixed_open U+0048
		advance 600
		move 0 0
		line 100 0
		line 50 100
		close
		move 0 200
		line 100 200
		open
	end
	glyph comp_open U+0049
		advance 600
		use stroke_only at 10 0
	end
	glyph layer_open U+004A
		advance 600
		layer stroke_only solid 0 0 255
	end
	glyph local_and_comp U+004B
		advance 600
		move 0 0
		line 10 0
		line 10 10
		close
		use empty
		use base at -5 -10
	end
	glyph extreme U+004C
		advance 600
		move -32768 32767
		line 32767 -32768
		line 0 0
		close
	end
end
EOF
python3 -m tools.glyf build "$TMP/features.glyft" -o "$TMP/features.glyf"

python3 - "$TMP/deep.glyft" <<'PY'
import sys
lines = [
    "glyf 3",
    'family "Deep"',
    "units 1000",
    "ascent 800",
    "descent 200",
    "face regular",
    "\tglyph g0 U+0041",
    "\t\tadvance 500",
    "\t\tmove 0 0",
    "\t\tline 10 0",
    "\t\tline 10 10",
    "\t\tclose",
    "\tend",
]
for i in range(1, 65):
    cp = 0xE100 + i
    lines.extend([
        f"\tglyph g{i} U+{cp:04X}",
        "\t\tadvance 500",
        f"\t\tuse g{i - 1} at 1 0",
        "\tend",
    ])
lines.append("end")
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
PY
python3 -m tools.glyf build "$TMP/deep.glyft" -o "$TMP/deep.glyf"

cat > "$TMP/test.hydro" <<'EOF'
import "std/font/glyf3.asm" as font
import "std/font/glyf3_svg.asm" as svg

region text
	function str_len(s: *const u8): usize
		local n: usize = 0
		while s[n] ~= 0 do
			n += 1
		end
		return n
	end

	function bytes_eq(a: *const u8, a_len: usize, b: *const u8): bool
		local b_len = str_len(b)
		if a_len ~= b_len then return false end
		local i: usize = 0
		while i < a_len do
			if a[i] ~= b[i] then return false end
			i += 1
		end
		return true
	end

	function check_svg(data: *const u8, length: usize, face_idx: u32, glyph: u32, expected: *const u8): u32
		local expected_len = str_len(expected)
		local sized, err = svg.write(data, length, face_idx, glyph, nil, 0)
		if err ~= svg.OK or sized ~= expected_len then return 1 end
		local sized2, err_cap = svg.write(data, length, face_idx, glyph, nil, 999)
		if err_cap ~= svg.OK or sized2 ~= expected_len then return 7 end
		local buf: [1024]u8
		local i: usize = 0
		while i < 1024 do
			buf[i] = 0xa5
			i += 1
		end
		local need0, err0 = svg.write(data, length, face_idx, glyph, &buf[0], 0)
		if err0 ~= svg.NO_SPACE or need0 ~= expected_len or buf[0] ~= 0xa5 then return 2 end
		if expected_len > 0 then
			local need1, err1 = svg.write(data, length, face_idx, glyph, &buf[0], expected_len - 1)
			if err1 ~= svg.NO_SPACE or need1 ~= expected_len or buf[0] ~= 0xa5 or buf[expected_len - 1] ~= 0xa5 then return 3 end
		end
		local written, err2 = svg.write(data, length, face_idx, glyph, &buf[0], expected_len)
		if err2 ~= svg.OK or written ~= expected_len then return 4 end
		if not bytes_eq(&buf[0], written, expected) then return 5 end
		if expected_len < 1024 and buf[expected_len] ~= 0xa5 then return 6 end
		return 0
	end

	function check_err(data: *const u8, length: usize, face_idx: u32, glyph: u32, out: *u8, cap: usize, want_err: u32): bool
		local s, e = svg.write(data, length, face_idx, glyph, out, cap)
		return s == 0 and e == want_err
	end

	export function run_signal(data: *u8, length: usize): u32
		local face: font.Face
		if font.init(&face, data, length as u64, 0) ~= font.OK then return 10 end
		local g_space = font.lookup(&face, 0x0020)
		local g_a = font.lookup(&face, 0x0041)
		local g_dot = font.lookup(&face, 0x0307)
		local g_adot = font.lookup(&face, 0x0226)
		local g_alert = font.lookup(&face, 0xe001)
		local g_doublev = font.lookup(&face, 0x0057)

		if check_svg(data, length, 0, g_space, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"250\" height=\"1000\" viewBox=\"0 0 250 1000\">\n</svg>\n") ~= 0 then return 11 end
		if check_svg(data, length, 0, g_a, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"700\" height=\"1000\" viewBox=\"0 0 700 1000\">\n<path d=\"M 25 800 L 300 100 L 400 100 L 675 800 L 560 800 L 480 590 L 220 590 L 140 800 Z M 260 490 L 440 490 L 350 245 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 12 end
		if check_svg(data, length, 0, g_dot, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1000\" height=\"1000\" viewBox=\"0 0 1000 1000\">\n<path d=\"M -50 750 Q -50 800 0 800 Q 50 800 50 750 Q 50 700 0 700 Q -50 700 -50 750 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 13 end
		if check_svg(data, length, 0, g_adot, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"700\" height=\"1000\" viewBox=\"0 0 700 1000\">\n<path d=\"M 25 800 L 300 100 L 400 100 L 675 800 L 560 800 L 480 590 L 220 590 L 140 800 Z M 260 490 L 440 490 L 350 245 Z M 300 30 Q 300 80 350 80 Q 400 80 400 30 Q 400 -20 350 -20 Q 300 -20 300 30 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 14 end
		if check_svg(data, length, 0, g_alert, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"700\" height=\"1000\" viewBox=\"0 0 700 1000\">\n<path d=\"M 25 800 L 300 100 L 400 100 L 675 800 L 560 800 L 480 590 L 220 590 L 140 800 Z M 260 490 L 440 490 L 350 245 Z\" fill=\"currentColor\"/>\n<path d=\"M 300 30 Q 300 80 350 80 Q 400 80 400 30 Q 400 -20 350 -20 Q 300 -20 300 30 Z\" fill=\"#ff6040\"/>\n</svg>\n") ~= 0 then return 15 end
		if check_svg(data, length, 0, g_doublev, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1240\" height=\"1000\" viewBox=\"0 0 1240 1000\">\n<path d=\"M 25 100 L 145 100 L 350 650 L 555 100 L 675 100 L 400 800 L 300 800 Z M 565 100 L 685 100 L 890 650 L 1095 100 L 1215 100 L 940 800 L 840 800 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 16 end

		// Negative error paths.
		if not check_err(nil, length, 0, g_a, nil, 0, svg.INVALID) then return 20 end
		if not check_err(data, length - 1, 0, g_a, nil, 0, svg.INVALID) then return 21 end
		data[length - 1] = data[length - 1] ^ 1
		local crc_ok = check_err(data, length, 0, g_a, nil, 0, svg.CHECKSUM)
		data[length - 1] = data[length - 1] ^ 1
		if not crc_ok then return 22 end
		if not check_err(data, length, 1, g_a, nil, 0, svg.INVALID) then return 23 end
		if not check_err(data, length, 0, 0, nil, 0, svg.MISSING) then return 24 end
		if not check_err(data, length, 0, face.count + 1, nil, 0, svg.MISSING) then return 25 end
		return 0
	end

	export function run_features(data: *const u8, length: usize): u32
		local face: font.Face
		if font.init(&face, data, length as u64, 0) ~= font.OK then return 30 end
		local g_base = font.lookup(&face, 0x0041)
		local g_eo = font.lookup(&face, 0x0042)
		local g_eo_comp = font.lookup(&face, 0x0043)
		local g_nested = font.lookup(&face, 0x0045)
		local g_layered = font.lookup(&face, 0x0046)
		local g_open = font.lookup(&face, 0x0047)
		local g_mixed = font.lookup(&face, 0x0048)
		local g_comp_open = font.lookup(&face, 0x0049)
		local g_layer_open = font.lookup(&face, 0x004a)
		local g_local_comp = font.lookup(&face, 0x004b)
		local g_extreme = font.lookup(&face, 0x004c)

		if check_svg(data, length, 0, g_base, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"600\" height=\"1000\" viewBox=\"0 0 600 1000\">\n<path d=\"M 10 780 C 20 680 80 680 90 780 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 31 end
		if check_svg(data, length, 0, g_eo, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"600\" height=\"1000\" viewBox=\"0 0 600 1000\">\n<path d=\"M 0 800 L 100 800 L 100 700 L 0 700 Z M 20 780 L 80 780 L 80 720 L 20 720 Z\" fill=\"currentColor\" fill-rule=\"evenodd\"/>\n</svg>\n") ~= 0 then return 32 end
		if check_svg(data, length, 0, g_eo_comp, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"600\" height=\"1000\" viewBox=\"0 0 600 1000\">\n<path d=\"M 15 770 C 25 670 85 670 95 770 Z\" fill=\"currentColor\" fill-rule=\"evenodd\"/>\n</svg>\n") ~= 0 then return 33 end
		if check_svg(data, length, 0, g_nested, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"600\" height=\"1000\" viewBox=\"0 0 600 1000\">\n<path d=\"M 50 720 C 60 620 120 620 130 720 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 34 end
		if check_svg(data, length, 0, g_layered, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"600\" height=\"1000\" viewBox=\"0 0 600 1000\">\n<path d=\"M 10 780 L 110 780 L 110 680 L 10 680 Z M 30 760 L 90 760 L 90 700 L 30 700 Z\" fill=\"#12ab34\" fill-rule=\"evenodd\" fill-opacity=\"0.501961\" opacity=\"0.2\"/>\n<path d=\"M 55 730 C 65 630 125 630 135 730 Z\" fill=\"currentColor\" opacity=\"0.2\"/>\n<path d=\"M 10 780 C 20 680 80 680 90 780 Z\" fill=\"#010203\" fill-opacity=\"0\" opacity=\"0\"/>\n</svg>\n") ~= 0 then return 35 end
		if check_svg(data, length, 0, g_local_comp, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"600\" height=\"1000\" viewBox=\"0 0 600 1000\">\n<path d=\"M 0 800 L 10 800 L 10 790 Z M 5 790 C 15 690 75 690 85 790 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 41 end
		if check_svg(data, length, 0, g_extreme, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"600\" height=\"1000\" viewBox=\"0 0 600 1000\">\n<path d=\"M -32768 -31967 L 32767 33568 L 0 800 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 42 end

		// Open contours anywhere in exported glyph/components/layers must be rejected without touching output.
		local sentinel: [64]u8
		sentinel[0] = 0x5a
		if not check_err(data, length, 0, g_open, nil, 0, svg.UNSUPPORTED) then return 36 end
		if not check_err(data, length, 0, g_open, &sentinel[0], 64, svg.UNSUPPORTED) or sentinel[0] ~= 0x5a then return 37 end
		if not check_err(data, length, 0, g_mixed, &sentinel[0], 64, svg.UNSUPPORTED) or sentinel[0] ~= 0x5a then return 38 end
		if not check_err(data, length, 0, g_comp_open, &sentinel[0], 64, svg.UNSUPPORTED) or sentinel[0] ~= 0x5a then return 39 end
		if not check_err(data, length, 0, g_layer_open, &sentinel[0], 64, svg.UNSUPPORTED) or sentinel[0] ~= 0x5a then return 40 end
		return 0
	end

	export function run_collection(data: *const u8, length: usize): u32
		local face0: font.Face
		local face4: font.Face
		if font.init(&face0, data, length as u64, 0) ~= font.OK then return 50 end
		if font.init(&face4, data, length as u64, 4) ~= font.OK then return 51 end
		local g0 = font.lookup(&face0, 65)
		local g4 = font.lookup(&face4, 65)
		local n0, e0 = svg.write(data, length, 0, g0, nil, 0)
		local n4, e4 = svg.write(data, length, 4, g4, nil, 0)
		if e0 ~= svg.OK or n0 == 0 or e4 ~= svg.OK or n4 == 0 then return 52 end
		local buf: [4096]u8
		if n0 > 4096 or n4 > 4096 then return 53 end
		local w0, ew0 = svg.write(data, length, 0, g0, &buf[0], n0)
		if ew0 ~= svg.OK or w0 ~= n0 then return 54 end
		local w4, ew4 = svg.write(data, length, 4, g4, &buf[0], n4)
		if ew4 ~= svg.OK or w4 ~= n4 then return 55 end
		local n5, e5 = svg.write(data, length, 5, 1, nil, 0)
		if e5 ~= svg.INVALID or n5 ~= 0 then return 56 end
		return 0
	end

	export function run_deep(data: *const u8, length: usize): u32
		local face: font.Face
		if font.init(&face, data, length as u64, 0) ~= font.OK then return 60 end
		// g63 has depth 64 (root + 63 nested components): must succeed.
		local g63 = font.lookup(&face, 0xe100 + 63)
		if check_svg(data, length, 0, g63, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"500\" height=\"1000\" viewBox=\"0 0 500 1000\">\n<path d=\"M 63 800 L 73 800 L 73 790 Z\" fill=\"currentColor\"/>\n</svg>\n") ~= 0 then return 61 end
		// One extra level needs caller-provided traversal storage.
		local g64 = font.lookup(&face, 0xe100 + 64)
		local s, e = svg.write(data, length, 0, g64, nil, 0)
		if e ~= svg.NO_SPACE or s ~= 0 then return 62 end
		local nodes: [65]svg.Node
		local size, status = svg.write_face(&face, g64, &nodes[0], 65, nil, 0)
		if status ~= svg.OK or size == 0 then return 63 end
		return 0
	end
end
EOF
"$HYDRO" compile --reproducible "$TMP/test.hydro" -o "$TMP/test.asm"

cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/font/glyf3.asm" as font
import "std/font/glyf3_svg.asm" as svg
import "std/ds/writer.asm" as writer
import "std/mem.asm" as mem
import "std/str.asm" as strings
import "std/fmt.asm" as fmt
import "std/hash/crc32c.asm" as crc
import "std/enc/codec.asm" as codec
import "./test.asm" as test
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, signal_start
			movi @a1, features_start - signal_start
			invoke test.run_signal
			if result == 0 then
				addr @a0, features_start
				movi @a1, five_start - features_start
				invoke test.run_features
			end
			if result == 0 then
				addr @a0, five_start
				movi @a1, deep_start - five_start
				invoke test.run_collection
			end
			if result == 0 then
				addr @a0, deep_start
				movi @a1, data_end - deep_start
				invoke test.run_deep
			end
		end
		ret
	end
emit writer.text
emit mem.text
emit strings.text
emit fmt.text
emit crc.text
emit crc.rodata
emit codec.text
emit codec.rodata
emit font.text
emit svg.text
emit svg.rodata
emit test.text
emit test.rodata
text_end:
align host.PAGE_SIZE
data_start:
signal_start:
	incbin "./signal.glyf"
features_start:
	incbin "./features.glyf"
five_start:
	incbin "./five.glyf"
deep_start:
	incbin "./deep.glyf"
data_end:
EOF

for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" --prune --opt safe "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
run_x64 "$TMP/sysv_x64"
run_a64 "$TMP/aapcs64"

# Also verify the emitted SVGs parse cleanly as XML and convert via tools/svg_to_vex.py.
python3 - <<'PY'
import xml.etree.ElementTree as ET
from pathlib import Path
from tempfile import TemporaryDirectory
from tools.svg_to_vex import convert_svg_file

samples = [
    '<svg xmlns="http://www.w3.org/2000/svg" width="700" height="1000" viewBox="0 0 700 1000">\n'
    '<path d="M 25 800 L 300 100 L 400 100 L 675 800 L 560 800 L 480 590 L 220 590 L 140 800 Z M 260 490 L 440 490 L 350 245 Z" fill="currentColor"/>\n'
    '<path d="M 300 30 Q 300 80 350 80 Q 400 80 400 30 Q 400 -20 350 -20 Q 300 -20 300 30 Z" fill="#ff6040"/>\n'
    '</svg>\n',
    '<svg xmlns="http://www.w3.org/2000/svg" width="600" height="1000" viewBox="0 0 600 1000">\n'
    '<path d="M 10 780 L 110 780 L 110 680 L 10 680 Z M 30 760 L 90 760 L 90 700 L 30 700 Z" fill="#12ab34" fill-rule="evenodd" fill-opacity="0.501961" opacity="0.2"/>\n'
    '<path d="M 55 730 C 65 630 125 630 135 730 Z" fill="currentColor" opacity="0.2"/>\n'
    '</svg>\n',
]
with TemporaryDirectory() as td:
    for idx, src in enumerate(samples):
        root = ET.fromstring(src)
        assert root.tag == "{http://www.w3.org/2000/svg}svg"
        p = Path(td) / f"s{idx}.svg"
        p.write_text(src, encoding="utf-8")
        vex_text, warnings, info = convert_svg_file(p)
        assert not warnings, warnings
        assert "vex 1" in vex_text and info.canvas_w > 0 and info.canvas_h > 0
PY
