#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source tests/test_common.sh
SAP=${SAPPHIRE:-./sapphire}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export PYTHONDONTWRITEBYTECODE=1

# Add contextual forms to the same outline fixture used by the native reader.
sed '$d' examples/glyf/signal.glyft > "$TMP/font.glyft"
cat >> "$TMP/font.glyft" <<'EOF'
	glyph beh U+0628
		advance 600
		use A
	end
	glyph initial U+FE91
		advance 610
		use V
	end
	glyph final U+FE90
		advance 620
		use A
	end
end
EOF
python3 -m tools.glyf build "$TMP/font.glyft" -o "$TMP/font"
for kind in a8 mtsdf; do
	python3 -m tools.glyf atlas "$TMP/font" --format "$kind" --ppem 16 --width 128 --padding 4 --distance 3 --packed -o "$TMP/$kind"
done

check_modules() {
	for file; do
		"$SAP" check -t sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe "$file"
		echo "import \"$file\" as subject" > "$TMP/import.asm"
		"$SAP" build -t sysv_x64 "$TMP/import.asm" -o "$TMP/import.bin"
		test ! -s "$TMP/import.bin"
	done
}

run_fixture() {
	cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_run.hydro" as runs
import "std/font/glyf3_pack.hydro" as packs
import "std/ds/writer.hydro" as writer
import "std/mem.hydro" as mem
import "std/str.hydro" as strings
import "std/fmt.hydro" as fmt
import "std/hash/crc32c.hydro" as crc
import "std/enc/codec.hydro" as codec
import "std/unicode.hydro" as unicode
import "std/unicode/norm.hydro" as norm
import "./test.hydro" as test
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			addr @a0, data_start
			movi @a1, coverage_start - data_start
			movi @a2, distance_start - coverage_start
			movi @a3, data_end - distance_start
			invoke test.run
		end
		ret
	end
emit test.text
emit test.rodata
emit unicode.text_props
emit unicode.rodata_props
emit norm.text
emit norm.rodata
emit runs.text
emit font.text
emit packs.text
emit writer.text
emit mem.text
emit strings.text
emit fmt.text
emit crc.text
emit crc.rodata
emit codec.text
emit codec.rodata
EOF
	if [[ -f "$TMP/extra.asm" ]]; then cat "$TMP/extra.asm" >> "$TMP/main.asm"; fi
	cat >> "$TMP/main.asm" <<'EOF'
text_end:
align host.PAGE_SIZE
data_start:
	incbin "./font"
coverage_start:
	incbin "./a8"
distance_start:
	incbin "./mtsdf"
data_end:
EOF
	for target in sysv_x64 aapcs64; do
		"$SAP" build -t "$target" --prune --opt safe "$TMP/main.asm" -o "$TMP/$target"
		chmod +x "$TMP/$target"
	done
	run_x64 "$TMP/sysv_x64"
	run_a64 "$TMP/aapcs64"
}

if [[ ${BASH_SOURCE[0]} != "$0" ]]; then return; fi
check_modules std/font/glyf3{,_pack,_run}.hydro
cat > "$TMP/test.hydro" <<'EOF'
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_pack.hydro" as packs
import "std/font/glyf3_run.hydro" as runs
import "std/ds/writer.hydro" as writer
region text
	export function run(data: *const u8, length: usize, mask: usize, field: usize): u32
		local face: font.Face
		if font.init(&face, data, length as u64, 0) ~= 0 or face.mtsdf.page ~= nil then return 1 end
		local bytes: [65536]u8
		local header = data as *const font.Header
		local entries = &data[24] as *const font.Entry
		local pack: packs.Pack
		packs.init(&pack, &bytes[0], 65536, 1, header.count + 1)
		local i: u32 = 0
		while i < header.count do
			local w: writer.Writer
			packs.begin_payload(&pack, &w)
			writer.append(&w, &data[entries[i].start], entries[i].length as usize)
			packs.end_payload(&pack, 0, entries[i].tag, &w)
			i += 1
		end
		if packs.mtsdf(&pack, 0, &face, &data[length], mask) ~= font.INVALID then return 2 end
		if packs.mtsdf(&pack, 0, &face, &data[length + mask], field) ~= 0 then return 3 end
		local size, status = packs.finish(&pack)
		local embedded: font.Face
		if status ~= 0 or font.init(&embedded, &bytes[0], size as u64, 0) ~= 0 or embedded.mtsdf.page.distance ~= 3 then return 4 end
		local sources: [2]runs.Source
		local boxes: [16]runs.Box
		if runs.prepare(&sources[0], &face, &boxes[0], 16) ~= 0 then return 5 end
		sources[1] = sources[0]
		sources[1].face = &embedded
		local spans: [16]runs.Span
		local scratch: [16]font.Placement
		local work: runs.Scratch = { spans = &spans[0], items = &scratch[0], capacity = 16 }
		local items: [16]runs.Glyph
		local result: runs.Run = { items = &items[0], capacity = 16, ..0 }
		local req: runs.Request = { sources = &sources[0], faces = 2, text = "Ȧ ببVV", length = 10, ppem = 1056, ..0 }
		if runs.shape(&req, &work, &result) ~= 0 or result.count ~= 6 then return 6 end
		if items[0].stop ~= 3 or items[1].start ~= 0 or items[1].advance ~= 0 or items[1].offset_y >= 0 or not items[2].break_after then return 7 end
		if items[3].start ~= 6 or items[4].start ~= 4 or items[3].glyph ~= font.lookup(&face, 0xfe90) or items[4].glyph ~= font.lookup(&face, 0xfe91) then return 8 end
		if items[5].start ~= 8 or items[5].stop ~= 10 or not result.ink.present or result.logical.right ~= items[5].x + items[5].advance then return 9 end
		local byte, trailing = runs.x_to_caret(&result, items[3].x + 1)
		local x, ok = runs.caret_to_x(&result, byte, trailing)
		if not ok or byte ~= 8 or not trailing or x ~= items[3].x then return 10 end
		local width = result.logical.right
		face.codes = 3
		if runs.shape(&req, &work, &result) ~= 0 or items[0].face ~= 1 or items[1].face ~= 1 or width ~= result.logical.right then return 11 end
		result.capacity = 1
		if runs.shape(&req, &work, &result) ~= font.NO_SPACE or result.count ~= 0 then return 12 end
		req.text = "?"
		req.length = 1
		if runs.shape(&req, &work, &result) ~= font.MISSING then return 13 end
		req.text = "ب"
		if runs.shape(&req, &work, &result) ~= font.BAD_TEXT then return 14 end
		local clusters, segmented = runs.segment("क्ष👩‍💻🇨🇦", 28, false, &spans[0], 16)
		if segmented ~= 0 or clusters ~= 3 or spans[0].stop ~= 9 or spans[1].stop ~= 20 or spans[2].stop ~= 28 then return 15 end
		return 0
	end
end
EOF
run_fixture
