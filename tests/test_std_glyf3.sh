#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh
SAP="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_glyf3.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export PYTHONDONTWRITEBYTECODE=1

python3 -m tools.glyf build examples/glyf/signal.glyft -o "$TMP/signal.glyf"
python3 -m tools.glyf atlas "$TMP/signal.glyf" --format a4 --padding 1 --width 65 --ppem 20 --packed -o "$TMP/page.glyfa"
python3 -m unittest discover -s tests -p test_glyf3.py
"$HYDRO" compile --reproducible examples/glyf/atlas.hydro -o "$TMP/adapter.asm"
"$SAP" check --target sysv_x64,aapcs64 --check-unemitted --pin-safe "$TMP/adapter.asm"
python3 -m tools.glyf build std/font/fonts.glyf -o "$TMP/five.glyf"
python3 -m tools.glyf dump "$TMP/signal.glyf" -o "$TMP/roundtrip.glyft"
python3 -m tools.glyf build "$TMP/roundtrip.glyft" -o "$TMP/roundtrip.glyf"
cmp "$TMP/signal.glyf" "$TMP/roundtrip.glyf"
"$SAP" check --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_a64,win64_x64 \
	--check-unemitted --std-pin --pin-safe --no-simd --lint --fmt std/font/glyf3_draw.hydro

cat > "$TMP/test.hydro" <<'EOF'
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_draw.hydro" as draw
import "std/bifrost/surface.hydro" as blit

import "std/font/glyf3_meta.hydro" as meta
import "std/font/glyf3_pack.hydro" as packs
import "std/ds/writer.hydro" as writer
import "std/mem.hydro" as mem

region text
	export function payload(): u32
		local pack: packs.Pack
		local w: writer.Writer
		local glyph: meta.Name = { data = "é\"\\", length = 4, ordinal = 11 }
		local bytes: [64]u8
		local start = sizeof(font.Header) + sizeof(font.Entry)
		local capacity: usize = 0
		while capacity <= start + 10 do
			bytes[capacity] = 0xa5
			packs.init(&pack, &bytes[0], capacity, 1, 1)
			packs.begin_payload(&pack, &w)
			meta.name(&w, &glyph)
			packs.end_payload(&pack, 0, font.TAG_META, &w)
			local size, status = packs.finish(&pack)
			if size ~= start + 10 or bytes[capacity] ~= 0xa5 then return 40 end
			if capacity < size then
				if status ~= font.NO_SPACE then return 41 end
			elseif status ~= font.OK or not mem.eq(&bytes[start], "\"é\\\"\\\\10\"", 10) then return 42 end
			capacity += 1
		end
		glyph.data = "bad\n"
		packs.init(&pack, nil, 0, 1, 1)
		packs.begin_payload(&pack, &w)
		meta.name(&w, &glyph)
		packs.end_payload(&pack, 0, font.TAG_META, &w)
		if pack.status ~= font.INVALID then return 43 end
		return 0
	end

	export function collection(data: *const u8, length: u64): u32
		local face: font.Face
		local items: [3]font.Placement
		local output: font.Run = { items = &items[0], capacity = 3, ..0 }
		local i: u32 = 0
		while i < 5 do
			if font.init(&face, data, length, i) ~= 0 then return 33 end
			if font.shape(&face, "AVé", 4, &output) ~= 0 or output.count ~= 3 then return 34 end
			if i == 0 and items[0].advance_x ~= 1273 then return 35 end
			if i == 4 and items[2].advance_x ~= 1229 then return 36 end
			i += 1
		end
		if font.init(&face, data, length, 5) ~= font.INVALID then return 37 end
		return 0
	end

	export function run(data: *u8, length: u64, page: *u8, size: u64): u32
		local face: font.Face
		if font.init(&face, data, length - 1, 0) ~= font.INVALID then return 1 end
		data[length - 1] = data[length - 1] ^ 1
		if font.init(&face, data, length, 0) ~= font.CHECKSUM then return 2 end
		data[length - 1] = data[length - 1] ^ 1
		if font.init(&face, data, length, 0) ~= font.OK then return 3 end
		local letter = font.lookup(&face, 65)
		local other = font.lookup(&face, 86)
		if letter == 0 or other == 0 or font.lookup(&face, 0x110000) ~= 0 then return 4 end
		if font.kerning(&face, letter, other, false) ~= -80 then return 5 end
		if font.kerning(&face, font.lookup(&face, 0x226), other, false) ~= -60 then return 6 end
		local path: font.Outline
		local command: font.Command
		if not font.outline(&face, letter, &path) then return 7 end
		if font.next_command(&path, &command) ~= 1 or command.kind ~= font.MOVE or command.coordinates[0] ~= 25 then return 8 end
		if font.next_command(&path, &command) ~= 1 or command.coordinates[1] ~= 700 then return 9 end
		local items: [5]font.Placement
		local output: font.Run = { items = &items[0], capacity = 5, ..0 }
		if font.shape(&face, "AV VVȦ", 7, &output) ~= 0 or output.count ~= 5 then return 10 end
		if items[0].advance_x ~= 620 or items[3].cluster_length ~= 2 or items[3].advance_x ~= 1240 then return 11 end
		if items[4].cluster_start ~= 5 or items[4].cluster_length ~= 2 then return 12 end
		output.vertical = true
		if font.shape(&face, "AV", 2, &output) ~= 0 or items[0].advance_y ~= -980 then return 13 end
		if font.shape(&face, "Ȧ", 1, &output) ~= font.BAD_TEXT then return 14 end
		if font.shape(&face, "B", 1, &output) ~= font.MISSING then return 15 end
		output.capacity = 1
		if font.shape(&face, "AV", 2, &output) ~= font.NO_SPACE or output.count ~= 0 then return 16 end
		output.capacity = 5
		output.vertical = false
		if font.shape(&face, "ȦV", 4, &output) ~= 0 or output.count ~= 3 then return 24 end
		if items[0].advance_x ~= 620 or items[1].advance_x ~= 0 then return 25 end
		if items[1].offset_x ~= -270 or items[1].offset_y ~= 720 then return 26 end
		local alert = font.lookup(&face, 0xe001)
		local group = &face.ranges[alert - 1]
		if group.count ~= 2 or face.links[group.start].kind ~= font.CURRENT then return 27 end
		if face.links[group.start + 1].rgba ~= 0xff6040ff then return 28 end
		local atlas: font.Atlas
		if font.init_atlas(&atlas, page, size - 1) ~= font.INVALID then return 17 end
		page[size - 1] = page[size - 1] ^ 1
		if font.init_atlas(&atlas, page, size) ~= font.CHECKSUM then return 18 end
		page[size - 1] = page[size - 1] ^ 1
		if font.init_atlas(&atlas, page, size) ~= font.OK then return 19 end
		local tile = font.tile(&atlas, letter)
		if tile == nil or tile.top ~= -15 or tile.width ~= 16 then return 20 end
		if font.coverage(&atlas, tile.x + 6, tile.y + 1) ~= 51 then return 21 end
		if font.coverage(&atlas, tile.x + 7, tile.y + 1) ~= 255 then return 22 end
		if font.coverage(&atlas, 65, 0) ~= -1 then return 23 end
		local pixels: [16]u32
		local i: u32 = 0
		while i < 16 do pixels[i] = 0xffffffff i += 1 end
		local surface: blit.BlitSurface = {
			pixels = &pixels[0] as u64, width = 16, height = 1, stride_px = 16,
			clip_x0 = 7, clip_x1 = 16, clip_y1 = 1, ..0
		}
		local target: draw.Target = { surface = &surface, bytes = 64, x = 1, baseline = 14, argb = 0xff336699 }
		if font.shape(&face, "A", 1, &output) ~= 0 then return 29 end
		if draw.draw_run(&target, &atlas, &output) ~= 0 then return 30 end
		if pixels[6] ~= 0xffffffff or pixels[7] ~= 0xff336699 or pixels[8] ~= 0xff336699 then return 31 end
		target.bytes = 63
		if draw.draw_run(&target, &atlas, &output) ~= font.INVALID then return 32 end
		return 0
	end
end
EOF
"$HYDRO" compile --reproducible "$TMP/test.hydro" -o "$TMP/test.asm"
cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/font/glyf3_meta.hydro" as meta
import "std/font/glyf3_pack.hydro" as packs
import "std/ds/writer.hydro" as writer
import "std/mem.hydro" as mem
import "std/str.hydro" as strings
import "std/fmt.hydro" as fmt
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_draw.hydro" as draw
import "std/bifrost/surface.hydro" as blit
import "std/bifrost/color.hydro" as color
import "std/hash/crc32c.hydro" as crc
import "std/enc/codec.hydro" as codec
import "./test.asm" as test
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, data_start
			movi @a1, page_start - data_start
			addr @a2, page_start
			movi @a3, five_start - page_start
			invoke test.run
			if result == 0 then
				addr @a0, five_start
				movi @a1, data_end - five_start
				invoke test.collection
			end
			if result == 0 then
				invoke test.payload
			end
		end
		ret
	end
emit meta.text
emit meta.rodata
emit packs.text
emit writer.text
emit mem.text
emit strings.text
emit fmt.text
emit crc.text
emit crc.rodata
emit codec.text
emit codec.rodata
emit font.text
emit color.text
emit color.rodata
emit blit.text
emit draw.text
emit test.text
emit test.rodata
text_end:
align host.PAGE_SIZE
data_start:
	incbin "./signal.glyf"
page_start:
	incbin "./page.glyfa"
five_start:
	incbin "./five.glyf"
data_end:
EOF
echo 'import "std/font/glyf3_draw.hydro" as draw' > "$TMP/import.asm"
for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" "$TMP/import.asm" -o "$TMP/import.bin"
	test ! -s "$TMP/import.bin"
	"$SAP" build --target "$target" --prune --opt safe "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
run_x64 "$TMP/sysv_x64"
run_a64 "$TMP/aapcs64"
