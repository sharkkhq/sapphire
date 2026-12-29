#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source tests/test_common.sh
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_glyf.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

"$SAP" check --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_a64 \
	--check-unemitted --std-pin --pin-safe --no-simd --lint --fmt std/font/glyf.hydro

cat > "$TMP/test.hydro" <<'EOF'
import "std/font/glyf.hydro" as font
import "std/bifrost/surface.hydro" as blit

region text
	export function run(pack: *u8, length: u64, cache: *u8, pixels: *u32): i64
		local service: font.Service
		local size: u64 = font.MIN_CACHE_BYTES
		if font.init(&service, pack, length, cache, size - 1) ~= font.ERR_CACHE_TOO_SMALL then return 1 end
		if font.init(&service, pack, length - 1, cache, size) ~= font.ERR_BAD_PACK then return 2 end
		pack[16] = pack[16] ^ 1
		if font.init(&service, pack, length, cache, size) ~= font.ERR_BAD_PACK then return 3 end
		pack[16] = pack[16] ^ 1
		if font.init(&service, pack, length, cache, size) ~= font.OK then return 4 end
		local face = font.resolve_face(&service, font.ROLE_SANS, 600, font.SLANT_UPRIGHT)
		local info: font.FaceInfo
		if font.face_info(&service, face, &info) ~= 0 or info.weight ~= 600 then return 5 end
		if font.face_info(&service, service.num_faces, &info) ~= font.ERR_INVALID_FACE then return 6 end
		local metrics: font.LineMetrics
		if font.line_metrics(&service, face, 18 * 64, &metrics) ~= 0 or metrics.ascent_px <= 0 then return 7 end
		local surface: blit.BlitSurface = {
			pixels = pixels as u64, width = 128, height = 64, stride_px = 128,
			clip_x0 = 2, clip_y0 = 0, clip_x1 = 120, clip_y1 = 64, ..0
		}
		local params: font.DrawParams = {
			face = face, ppem_q6 = 18 * 64, x_q6 = 16, base_y = 21, fg_argb = 0xff183050, ..0
		}
		local i: u64 = 0
		while i < 128 * 64 do
			pixels[i] = 0xffffffff
			i += 1
		end
		local text: *const u8 = "AVATAR caf\xc3\xa9"
		local width = font.measure_text(&service, &params, text, 12)
		if width <= 0 or font.draw_text(&service, &surface, &params, text, 12) ~= params.x_q6 + width then return 8 end
		local before: font.Stats
		font.stats(&service, &before)
		params.base_y = 41
		font.draw_text(&service, &surface, &params, text, 12)
		local after: font.Stats
		font.stats(&service, &after)
		if after.hits <= before.hits or after.outline_rasts ~= before.outline_rasts or after.outline_rasts == 0 then return 9 end
		params.flags = font.FLAG_LCD_RGB
		params.base_y = 61
		font.draw_text(&service, &surface, &params, text, 12)
		if font.set_fallback(&service, pack, length) ~= 0 then return 10 end
		if font.face_info(&service, font.FACE_FALLBACK_BASE, &info) ~= 0 then return 11 end
		if font.set_fallback(&service, 0 as *const u8, 0) ~= 0 then return 12 end
		if font.face_info(&service, font.FACE_FALLBACK_BASE, &info) ~= font.ERR_INVALID_FACE then return 13 end
		return 0
	end
end
EOF
"$HYDRO" compile --reproducible "$TMP/test.hydro" -o "$TMP/test.asm"

cat > "$TMP/main.asm" <<'EOF'
import "std/font/glyf.hydro" as font
import "std/host_exe.asm" as host
import "std/os/io.asm" as osio
import "std/compress/deflate.hydro" as deflate
import "std/hash/crc32c.hydro" as crc32c
import "std/math/fixed.hydro" as fixed
import "std/bifrost/color.hydro" as color
import "./test.asm" as test
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, font.pack_start
			movi @a1, font.pack_end - font.pack_start
			addr @a2, cache
			addr @a3, pixels
			invoke test.run
			if result == 0 then
				a0 = 1
				addr @a1, pixels
				movi @a2, 128 * 64 * 4
				invoke osio.write_all
				movi @a1, 128 * 64 * 4
				result -= a1
			end
		end
		ret
	end
emit osio.text
emit deflate.text
emit deflate.rodata
emit crc32c.text
emit crc32c.rodata
emit fixed.text
emit fixed.rodata
emit color.text
emit color.rodata
emit font.text
emit test.text
emit test.rodata
text_end:
align host.PAGE_SIZE
data_start:
emit font.default_pack
data_end:
region bss, nobits, address=data_end
	cache: reserve u8[font.MIN_CACHE_BYTES], align=16
	pixels: reserve u32[128 * 64], align=16
mem_end:
end
EOF

echo 'import "std/font/glyf.hydro" as font' > "$TMP/import.asm"
for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" "$TMP/import.asm" -o "$TMP/import.bin"
	if [[ -s "$TMP/import.bin" ]]; then echo "GLYF import emitted bytes on $target" >&2; exit 1; fi
	"$SAP" build --target "$target" --prune --opt safe "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
run_x64 "$TMP/sysv_x64" > "$TMP/x64.pixels"
run_a64 "$TMP/aapcs64" > "$TMP/a64.pixels"
cmp "$TMP/x64.pixels" "$TMP/a64.pixels"
# Reference pixels from Milotic's GLYF v2 engine before migration.
echo "676664a8dcc084cfef07d278d2febb8eda8bda9dd536d7c8964722ec4b976b16  $TMP/x64.pixels" | sha256sum -c -
