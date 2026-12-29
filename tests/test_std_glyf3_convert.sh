#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
SAP="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

sapphire_zero_import "$SAP" std/font/glyf3_convert.hydro "$TMP"
sapphire_six_abi_check "$SAP" std/font/glyf3_convert.hydro --lint
sapphire_six_abi_check "$SAP" std/bifrost/surface.hydro --lint
sapphire_six_abi_check "$SAP" std/bifrost/pixel.hydro --lint
sapphire_six_abi_check "$SAP" std/bifrost/glyf_draw.hydro --lint
for module in std/font/glyf.hydro std/font/glyf3_draw.hydro std/vex/vex.hydro std/vex/parse.hydro std/vex/rast.hydro; do
	sapphire_zero_import "$SAP" "$module" "$TMP"
	sapphire_six_abi_check "$SAP" "$module" --lint
done

python3 - "$TMP/font.ttf" "$TMP/fixtures.bin" <<'PY'
import struct, sys
from pathlib import Path
p = lambda f, *v: struct.pack('>' + f, *v)
# Header (10), endpoint (2), instruction length (2), flags (4), X (3), Y (2).
glyf = p('hhhhhH', 1, 0, 0, 8, 8, 3) + p('H', 0) + bytes([0x31, 0x36, 0x17, 0x23, 4, 4, 4, 8, 8])
glyf += bytes(24 - len(glyf))
def fmt4(segments):
    segments = segments + [(65535, 65535, 0)]
    n = len(segments); span = n * 2; power = 1 << (n.bit_length()-1)
    return (p('HHHHHHH', 4, 16 + span * 4, 0, span, power * 2, n.bit_length()-1, span - power * 2) +
            b''.join(p('H', end) for start, end, glyph in segments) + p('H', 0) +
            b''.join(p('H', start) for start, end, glyph in segments) +
            b''.join(p('H', (glyph-start) & 65535 if glyph else 1) for start, end, glyph in segments) +
            bytes(n * 2))
def fmt12(groups):
    return p('HHIHHI', 12, 0, 16 + 12 * len(groups), 0, 0, len(groups)) + b''.join(p('III', *g) for g in groups)
def cmap(records):
    start = 4 + 8 * len(records); out = p('HH', 0, len(records))
    for platform, encoding, table in records:
        out += p('HHI', platform, encoding, start); start += len(table)
    return out + b''.join(t for _, _, t in records)
def component(child, flags=3, x=0, y=0, factor=None):
    out = p('HHhh', flags, child, x, y)
    if factor is not None: out += p('h', factor)
    return out
def composite(*components):
    return p('hhhhh', -1, 0, 0, 8, 8) + b''.join(components)
def font(glyphs, mapping):
    head = bytearray(54); head[18:20] = p('H', 1000); head[50:52] = p('H', 0)
    hhea = bytearray(36); hhea[4:8] = p('hh', 800, -200); hhea[34:36] = p('H', len(glyphs))
    maxp = p('IH', 0x10000, len(glyphs))
    offsets = [0]; data = b''
    for glyph in glyphs:
        data += glyph + bytes(len(glyph) % 2); offsets.append(len(data) // 2)
    loca = b''.join(p('H', offset) for offset in offsets)
    hmtx = b''.join(p('Hh', 500 if i == 0 else 600, 0) for i in range(len(glyphs)))
    entries = {'head': head, 'hhea': hhea, 'maxp': maxp, 'loca': loca, 'hmtx': hmtx, 'cmap': mapping, 'glyf': data}
    start = 12 + len(entries) * 16
    out = bytearray(p('IHHHH', 0x10000, len(entries), 0, 0, 0))
    for tag, value in sorted(entries.items()):
        out += tag.encode() + p('III', 0, start, len(value)); start += (len(value) + 3) & ~3
    for tag, value in sorted(entries.items()):
        out += value; out += bytes((-len(value)) % 4)
    return out
base = cmap([(3, 1, fmt4([(65, 65, 1)]))])
Path(sys.argv[1]).write_bytes(font([b'', glyf], base))
formats = [(0, 4, fmt12([(65, 65, 1)]))]
rank_symbol = [(3, 0, fmt4([(66, 66, 1)])), (0, 4, fmt4([(65, 65, 1)]))]
rank_win = [(3, 0, fmt4([(66, 66, 1)])), (3, 10, fmt12([(65, 65, 1)]))]
scaled = cmap([(0, 4, fmt12([(65, 65, 2)]))])
fixtures = [
    font([b'', glyf[:22]], base),
    font([b'', composite(component(1))], base),
    font([b'', composite(component(2)), composite(component(1))], base),
    font([b'', composite(component(2, 0x23), component(2)), composite(component(1, 0x23), component(1))], base),
    font([b'', glyf], cmap([(0, 4, fmt12([(66, 66, 1), (65, 65, 1)]))])),
    font([b'', glyf], cmap([(0, 4, fmt12([(65, 66, 0), (66, 67, 0)]))])),
    font([b'', glyf], cmap([(3, 1, fmt4([(66, 66, 1), (65, 65, 1)]))])),
    font([b'', glyf], cmap([(3, 1, fmt4([(65, 65, 1), (65, 65, 1)]))])),
    font([b'', glyf], cmap(rank_symbol)),
    font([b'', glyf], cmap(rank_win)),
    font([b'', glyf, composite(component(1, 0x080b, 4, 6, 8192))], scaled),
    font([b'', glyf, composite(component(1, 0x100b, 4, 6, 8192))], scaled),
    font([b'', glyf], cmap([(0, 4, fmt12([(65, 66, 0xfffffffe)]))])),
    font([b'', glyf], cmap([(0, 4, fmt12([(65, 65, 1)]))])),
    font([b'', glyf], cmap([(3, 0, fmt4([(66, 66, 1)])), (3, 1, fmt4([(65, 65, 1)]))])),
    font([b''] + [composite(component(i + 1)) for i in range(1, 34)] + [glyf], base),
    font([b''] + [composite(component(i + 1, 0x23), component(i + 1)) for i in range(1, 12)] + [b''], base),
]
# The short format-12 header remains a selected, structurally bounded cmap.
short12 = bytearray(fmt12([(65, 65, 1)])); short12[4:8] = p('I', 14)
fixtures[13] = font([b'', glyf], cmap([(0, 4, bytes(short12[:14]) + bytes(2))]))
with open(sys.argv[2], 'wb') as output:
    for fixture in fixtures:
        output.write(struct.pack('<I', len(fixture))); output.write(fixture)
PY

cat > "$TMP/test.hydro" <<'EOF'
import "std/font/glyf3_convert.hydro" as convert
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_icon.hydro" as icons
import "std/bifrost/glyf_draw.hydro" as draw
import "std/bifrost/surface.hydro" as surface
import "std/bifrost/pixel.hydro" as pixel

region text
	function outline(face: *const font.Face, id: u32, expected: u8): u32
		local path: font.Outline
		local cmd: font.Command
		if not font.outline(face, id, &path) then return 10 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.MOVE or cmd.coordinates[0] ~= 0 or cmd.coordinates[1] ~= 0 then return 11 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= expected then return 12 end
		if expected == font.QUAD and (cmd.coordinates[0] ~= 4 or cmd.coordinates[1] ~= 8 or cmd.coordinates[2] ~= 8 or cmd.coordinates[3] ~= 0) then return 13 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.LINE then return 14 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.CLOSE then return 15 end
		if font.next_command(&path, &cmd) ~= 0 then return 16 end
		return 0
	end

	function fixture(data: *const u8, index: u32): (*const u8, usize)
		local at: usize = 0
		for i in 0 ..< index + 1 do
			local n = (data[at] as usize) | ((data[at + 1] as usize) << 8) | ((data[at + 2] as usize) << 16) | ((data[at + 3] as usize) << 24)
			at += 4
			if i == index then return &data[at], n end
			at += n
		end
		return nil, 0
	end

	function invalid(data: *const u8, index: u32, output: *u8): u32
		local p, n = fixture(data, index)
		local size, status = convert.sfnt(p, n, 0, nil, 0)
		if status ~= convert.INVALID or size ~= 0 then return 30 + index end
		output[0] = 0x5a
		local written, result = convert.sfnt(p, n, 0, output, 4096)
		if result ~= convert.INVALID or written ~= 0 or output[0] ~= 0x5a then return 50 + index end
		return 0
	end

	function valid(data: *const u8, index: u32, output: *u8, face: *font.Face): u32
		local p, n = fixture(data, index)
		local size, status = convert.sfnt(p, n, 0, nil, 0)
		if status ~= convert.OK or size == 0 then return 70 + index end
		local written, result = convert.sfnt(p, n, 0, output, size)
		if result ~= convert.OK or written ~= size or font.init(face, output, size as u64, 0) ~= font.OK then return 90 + index end
		return 0
	end

	function scaled(face: *font.Face, x: i32, y: i32): u32
		local path: font.Outline; local cmd: font.Command
		if not font.outline(face, 3, &path) then return 110 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.MOVE or cmd.coordinates[0] ~= x or cmd.coordinates[1] ~= y then return 111 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.QUAD or cmd.coordinates[0] ~= x + 2 or cmd.coordinates[1] ~= y + 4 or cmd.coordinates[2] ~= x + 4 or cmd.coordinates[3] ~= y then return 112 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.LINE or cmd.coordinates[0] ~= x + 2 or cmd.coordinates[1] ~= y then return 113 end
		if font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.CLOSE then return 114 end
		return 0
	end

	function rendering(): u32
		local pixels: [4]u32; local scratch: [4]u32
		local sf: surface.BlitSurface
		if surface.surface_init(&sf, &pixels[0], 0x80000000, 1, 0x80000000) ~= -1 then return 120 end
		if surface.surface_init(&sf, &pixels[0], 1, 0x80000000, 1) ~= -1 then return 121 end
		if surface.surface_init(&sf, &pixels[0], 1, 1, 0x20000000) ~= -1 then return 122 end
		if surface.surface_init(&sf, &pixels[0], 2, 2, 2) ~= 0 then return 123 end
		sf.width = 0x80000000
		if surface.surface_validate(&sf, 16) ~= -1 then return 124 end
		sf.width = 2; sf.height = 0x80000000
		if surface.surface_validate(&sf, 16) ~= -1 then return 125 end
		sf.height = 2; sf.stride_px = 0x20000000
		if surface.surface_validate(&sf, 16) ~= -1 then return 126 end
		sf.stride_px = 1; pixels[0] = 99
		surface.fill_rect(&sf, 0, 0, 1, 1, 42)
		if pixels[0] ~= 99 then return 127 end
		local band: pixel.BlurBand = { pixels = &pixels[0] as u64, width = 2, height = 2, stride_px = 1, radius = 1 }
		pixel.backdrop_linear_horiz_band(&band, 0, 2, &scratch[0])
		if pixels[0] ~= 99 then return 128 end
		local a: [3]u32; local b: [3]u32
		a[0] = 0; a[1] = 0xff000000; a[2] = 0
		b[0] = 0; b[1] = 0xff000000; b[2] = 0
		pixel.gaussian_css(&a[0], 3, 1, 3, 0x55555556, &scratch[0])
		pixel.gaussian_css(&b[0], 3, 1, 3, 86, &scratch[0])
		if a[0] ~= b[0] or a[1] ~= b[1] or a[2] ~= b[2] or a[1] == 0xff000000 then return 129 end
		local page: font.Page = { ppem = 0, units = 1000, ..0 }
		local atlas: font.Atlas = { page = &page, ..0 }; local run: font.Run = { ..0 }
		local target: draw.Target = { surface = &sf, bytes = 16, ..0 }
		if surface.surface_init(&sf, &pixels[0], 2, 2, 2) ~= 0 then return 130 end
		if draw.draw_run(&target, &atlas, &run) ~= font.INVALID then return 131 end
		page.ppem = 16; page.units = 0
		if draw.draw_run(&target, &atlas, &run) ~= font.INVALID then return 132 end
		page.units = 1000
		if draw.draw_run(&target, &atlas, &run) ~= font.OK then return 133 end
		return 0
	end

	export function run(data: *const u8, length: usize, fixtures: *const u8): u32
		local icon: icons.Icon = { ..0 }
		local svg = "<svg viewBox=\"0 0 8 8\"><path d=\"M0 0L8 0L8 8L0 8Z\"/></svg>"
		local parts: [1]icons.Part
		local paths: [128]u8
		local output: [4096]u8
		local size, status = convert.svg_measure(svg, 59, false, &icon)
		if status ~= font.OK or icon.count ~= 1 or size == 0 then return 1 end
		icon.parts = &parts[0]; icon.paths = &paths[0]
		local n, result = convert.svg(svg, 59, false, 65, &icon, nil, 0)
		if result ~= font.OK or n == 0 then return 2 end
		local short, rc = convert.svg(svg, 59, false, 65, &icon, &output[0], n - 1)
		if rc ~= font.NO_SPACE or short ~= n then return 3 end
		local written, final = convert.svg(svg, 59, false, 65, &icon, &output[0], n)
		if final ~= font.OK or written ~= n then return 4 end
		local face: font.Face
		if font.init(&face, &output[0], n as u64, 0) ~= font.OK or font.lookup(&face, 65) ~= 2 then return 5 end
		local path: font.Outline
		local cmd: font.Command
		if not font.outline(&face, 1, &path) or font.next_command(&path, &cmd) ~= 1 or cmd.kind ~= font.MOVE then return 6 end
		output[0] ^= 1
		if font.init(&face, &output[0], n as u64, 0) == font.OK then return 7 end
		output[0] ^= 1
		local total, sfstatus = convert.sfnt(data, length, 0, nil, 0)
		if sfstatus ~= font.OK or total == 0 then return 20 end
		local measured, short_status = convert.sfnt(data, length, 0, &output[0], total - 1)
		if short_status ~= font.NO_SPACE or measured ~= total then return 21 end
		local count, sfresult = convert.sfnt(data, length, 0, &output[0], total)
		if sfresult ~= font.OK or count ~= total then return 22 end
		if font.init(&face, &output[0], total as u64, 0) ~= font.OK or font.lookup(&face, 65) ~= 2 then return 23 end
		if face.count ~= 2 or face.info.units ~= 1000 or face.info.ascent ~= 800 or face.info.descent ~= 200 then return 24 end
		if font.glyph_metrics(&face, 2).advance ~= 600 then return 25 end
		if outline(&face, 2, font.QUAD) ~= 0 then return 26 end
		for i in 0 ..< 8 do
			local invalid_status = invalid(fixtures, i as u32, &output[0])
			if invalid_status ~= 0 then return invalid_status end
		end
		for i in 8 ..< 10 do
			local valid_status = valid(fixtures, i as u32, &output[0], &face)
			if valid_status ~= 0 then return valid_status end
			if font.lookup(&face, 65) ~= 2 or font.lookup(&face, 66) ~= 0 then return 115 end
		end
		local valid_status = valid(fixtures, 10, &output[0], &face)
		if valid_status ~= 0 then return valid_status end
		local scaled_status = scaled(&face, 2, 3)
		if scaled_status ~= 0 then return scaled_status end
		valid_status = valid(fixtures, 11, &output[0], &face)
		if valid_status ~= 0 then return valid_status end
		scaled_status = scaled(&face, 4, 6)
		if scaled_status ~= 0 then return scaled_status end
		for i in 12 ..< 14 do
			local invalid_status = invalid(fixtures, i as u32, &output[0])
			if invalid_status ~= 0 then return invalid_status end
		end
		valid_status = valid(fixtures, 14, &output[0], &face)
		if valid_status ~= 0 then return valid_status end
		if font.lookup(&face, 65) ~= 2 or font.lookup(&face, 66) ~= 0 then return 118 end
		for i in 15 ..< 17 do
			local invalid_status = invalid(fixtures, i as u32, &output[0])
			if invalid_status ~= 0 then return invalid_status end
		end
		return rendering()
	end
end
EOF
# Compute the literal length independently so a fixture edit cannot silently truncate it.
python3 - "$TMP/test.hydro" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]); s=p.read_text(); literal=s.split('local svg = "',1)[1].split('"\n',1)[0]; literal=literal.replace('\\"','"'); s=s.replace('59, false',f'{len(literal)}, false'); p.write_text(s)
PY
"$HYDRO" compile --reproducible "$TMP/test.hydro" -o "$TMP/test.asm"
cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/font/glyf3_convert.hydro" as convert
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_icon.hydro" as icons
import "std/font/glyf3_source.hydro" as source
import "std/font/glyf3_pack.hydro" as packs
import "std/font/glyf3_meta.hydro" as meta
import "std/bifrost/glyf_draw.hydro" as draw
import "std/bifrost/surface.hydro" as surface
import "std/bifrost/pixel.hydro" as pixel
import "std/bifrost/color.hydro" as color
import "std/font/sfnt.hydro" as sfnt
import "std/svg/document.hydro" as svg
import "std/vex/filled.hydro" as filled
import "std/vex/geometry.hydro" as geo
import "std/vex/scan.hydro" as scan
import "std/ds/writer.hydro" as writer
import "std/hash/crc32c.hydro" as crc
import "std/enc/codec.hydro" as codec
import "std/mem.hydro" as mem
import "std/str.hydro" as strings
import "std/fmt.hydro" as fmt
import "./test.asm" as test
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=fixtures_end, mem_end=fixtures_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			addr @a0, data_start
			movi @a1, data_end - data_start
			addr @a2, fixtures_start
			invoke test.run
		end
		ret
	end
emit convert.text
emit font.text
emit icons.text
emit icons.rodata
emit source.text
emit source.rodata
emit packs.text
emit meta.text
emit meta.rodata
emit draw.text
emit surface.text
emit pixel.blur
emit color.text
emit color.rodata
emit sfnt.text
emit svg.text
emit svg.rodata
emit filled.text
emit filled.rodata
emit geo.text
emit scan.text
emit writer.text
emit crc.text
emit crc.rodata
emit codec.text
emit codec.rodata
emit mem.text
emit strings.text
emit fmt.text
emit test.text
emit test.rodata
text_end:
align host.PAGE_SIZE
data_start:
	incbin "./font.ttf"
data_end:
fixtures_start:
	incbin "./fixtures.bin"
fixtures_end:
EOF
for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" --prune "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
	if [[ $target == aapcs64 ]]; then run_a64 "$TMP/$target"; else run_x64 "$TMP/$target"; fi
done

"$SAP" build --prune --target sysv_x64 tools/glyf/main.asm -o "$TMP/glyf"
chmod +x "$TMP/glyf"
run_x64 "$TMP/glyf" import "$TMP/font.ttf" -o "$TMP/font.glyf"
run_x64 "$TMP/glyf" inspect "$TMP/font.glyf" > "$TMP/info"
grep -qx 'glyphs: 2' "$TMP/info"
run_x64 "$TMP/glyf" export "$TMP/font.glyf" --char A -o "$TMP/font.svg"
grep -q 'Q 4 792 8 800' "$TMP/font.svg"
