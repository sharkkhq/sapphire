#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_image_wave3.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

MODS=(
	"tools/formats/ktx.hydro:std/image/ktx.asm"
	"tools/formats/astc_file.hydro:std/image/astc.asm"
	"tools/formats/exr.hydro:std/image/exr.asm"
	"tools/formats/jpeg_img.hydro:std/image/jpeg.asm"
	"tools/formats/webp.hydro:std/image/webp.asm"
	"tools/formats/tiff.hydro:std/image/tiff.asm"
)

echo "=== 1. Zero-Byte Import, 6-ABI Contract/Pin/Lint Proofs & Reproducible Parity (Wave 3) ==="
for pair in "${MODS[@]}"; do
	hsrc="${pair%%:*}"
	asm="${pair##*:}"
	base="$(basename "$asm" .asm)"
	printf 'import "%s" as mod\n' "$asm" > "$TMP/imp_${base}.asm"
	for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
		"$SAPPHIRE" build --target "$abi" "$TMP/imp_${base}.asm" -o "$TMP/imp_${base}_${abi}.bin"
		[ "$(wc -c < "$TMP/imp_${base}_${abi}.bin")" -eq 0 ] || { echo "FAIL: $asm emitted bytes on $abi"; exit 1; }
		out="$("$SAPPHIRE" check --target "$abi" --check-unemitted --std-pin --pin-safe --lint --fmt "$asm")"
		echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || {
			echo "FAIL: check failed on $asm ($abi):"
			echo "$out"
			exit 1
		}
	done
	"$HYDRO" check "$hsrc" >/dev/null
	"$HYDRO" compile --reproducible "$hsrc" -o "$TMP/${base}_repro.asm"
	"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/${base}_repro.asm" >/dev/null
	cmp "$asm" "$TMP/${base}_repro.asm" || { echo "FAIL: reproducible mismatch for $asm"; exit 1; }
	echo "  PASS: $asm (0B import, 6-ABI proven+lint-clean, reproducible)"
done

echo "=== 2. Dual-Arch End-to-End Runtime Tests (KTX2/Zstd, ASTC, OpenEXR/ZIP, JPEG Enc/Dec, WebP/VP8L, TIFF) ==="
cat > "$TMP/driver.hydro" <<'EOF'
import "std/image/types.asm" as it
import "std/image/ktx.asm" as ktx
import "std/image/astc.asm" as astc
import "std/image/exr.asm" as exr
import "std/image/jpeg.asm" as jpeg
import "std/image/webp.asm" as webp
import "std/image/tiff.asm" as tiff

export struct Wave3Bufs
	scratch: [524288]u8
	work_a:  [16384]u8
	work_b:  [16384]u8
	work_c:  [16384]u8
end

region text

function fill_smooth_rgba8(dst: *u8, w: usize, h: usize)
	local y: usize = 0
	while y < h do
		local x: usize = 0
		while x < w do
			local idx: usize = (y * w + x) * 4
			dst[idx + 0] = (32 + x * 12) as u8
			dst[idx + 1] = (48 + y * 10) as u8
			dst[idx + 2] = (180 - x * 6) as u8
			dst[idx + 3] = 255
			x = x + 1
		end
		y = y + 1
	end
end

function abs_diff(a: u8, b: u8): u32
	if a >= b then return (a - b) as u32 end
	return (b - a) as u32
end

function test_ktx_astc_exr(b: *Wave3Bufs): i32
	fill_smooth_rgba8(&b.work_a[0], 8, 8)
	local out_len: usize = 0
	local info: it.ImageInfo
	local ed: it.EncodeDesc
	local dd: it.DecodeDesc
	ed.src = &b.work_a[0]
	ed.dst = &b.work_b[0]
	ed.dst_capacity = 16384
	ed.scratch_ptr = &b.scratch[0]
	ed.scratch_len = 524288
	ed.out_bytes = &out_len
	ed.width = 8
	ed.height = 8
	ed.src_format = it.FMT_RGBA8

	// 1. KTX2 with Zstd supercompression round-trip!
	ed.flags = it.ENC_FLAG_RLE
	if ktx.encode(&ed) ~= it.OK or out_len == 0 or out_len > ktx.encode_bound(8, 8, ed.flags) then return 10 end
	if not ktx.probe(&b.work_b[0], out_len) then return 11 end
	if ktx.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 12 end
	if info.codec ~= it.CODEC_KTX2 or info.width ~= 8 or info.height ~= 8 then return 13 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.scratch_ptr = &b.scratch[0]
	dd.scratch_len = 524288
	dd.info_out = &info
	dd.desired_format = it.FMT_RGBA8
	if ktx.decode(&dd) ~= it.OK then return 14 end
	local i: usize = 0
	while i < 256 do
		if b.work_c[i] ~= b.work_a[i] then return 15 end
		i = i + 1
	end

	// 2. ARM .astc 4x4 RGBA8 encode + decode + KEEP_BLOCKS!
	ed.flags = 0
	if astc.encode(&ed) ~= it.OK or out_len ~= (16 + 4 * 16) then return 20 end
	if not astc.probe(&b.work_b[0], out_len) then return 21 end
	if astc.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 22 end
	if info.pixel_format ~= it.FMT_ASTC_4X4 then return 23 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	dd.flags = 0
	if astc.decode(&dd) ~= it.OK then return 24 end
	dd.flags = it.DEC_FLAG_KEEP_BLOCKS
	if astc.decode(&dd) ~= it.OK then return 25 end

	// 3. OpenEXR 2.0 ZIP (16-line predictor+interleave+zlib) round-trip!
	ed.flags = it.ENC_FLAG_LOSSLESS
	if exr.encode(&ed) ~= it.OK or out_len == 0 or out_len > exr.encode_bound(8, 8, ed.flags) then return 30 end
	if not exr.probe(&b.work_b[0], out_len) then return 31 end
	if exr.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 32 end
	if info.codec ~= it.CODEC_EXR or (info.flags & it.IMG_FLAG_HDR) == 0 then return 33 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = 0
	dd.flags = 0
	if exr.decode(&dd) ~= it.OK then return 34 end
	return 0
end

function test_jpeg_webp_tiff(b: *Wave3Bufs): i32
	fill_smooth_rgba8(&b.work_a[0], 16, 8) // 16x8 smooth gradient
	local out_len: usize = 0
	local info: it.ImageInfo
	local ed: it.EncodeDesc
	local dd: it.DecodeDesc
	ed.src = &b.work_a[0]
	ed.dst = &b.work_b[0]
	ed.dst_capacity = 16384
	ed.scratch_ptr = &b.scratch[0]
	ed.scratch_len = 524288
	ed.out_bytes = &out_len
	ed.width = 16
	ed.height = 8
	ed.src_format = it.FMT_RGBA8

	// 4. Baseline JPEG encode (quality 95) -> decode round-trip!
	ed.quality = 95
	ed.flags = 0
	if jpeg.encode(&ed) ~= it.OK or out_len == 0 or out_len > jpeg.encode_bound(16, 8, 0) then return 40 end
	if not jpeg.probe(&b.work_b[0], out_len) then return 41 end
	if jpeg.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 42 end
	if info.width ~= 16 or info.height ~= 8 then return 43 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.scratch_ptr = &b.scratch[0]
	dd.scratch_len = 524288
	dd.info_out = &info
	dd.desired_format = it.FMT_RGBA8
	if jpeg.decode(&dd) ~= it.OK then return 44 end
	local i: usize = 0
	while i < 512 do
		if abs_diff(b.work_c[i], b.work_a[i]) > 10 then return 45 end
		i = i + 1
	end

	// 5. WebP RFC 9649 VP8L lossless encode -> decode bit-exact round-trip!
	if webp.encode(&ed) ~= it.OK or out_len == 0 or out_len > webp.encode_bound(16, 8, 0) then return 50 end
	if not webp.probe(&b.work_b[0], out_len) then return 51 end
	if webp.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 52 end
	if info.codec ~= it.CODEC_WEBP or info.width ~= 16 or info.height ~= 8 then return 53 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	if webp.decode(&dd) ~= it.OK then return 54 end
	i = 0
	while i < 512 do
		if b.work_c[i] ~= b.work_a[i] then return 55 end
		i = i + 1
	end

	// 6. TIFF 6.0 Deflate + PackBits encode -> decode bit-exact round-trip!
	ed.flags = it.ENC_FLAG_LOSSLESS
	if tiff.encode(&ed) ~= it.OK or out_len == 0 or out_len > tiff.encode_bound(16, 8, ed.flags) then return 60 end
	if not tiff.probe(&b.work_b[0], out_len) then return 61 end
	if tiff.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 62 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	if tiff.decode(&dd) ~= it.OK then return 63 end
	i = 0
	while i < 512 do
		if b.work_c[i] ~= b.work_a[i] then return 64 end
		i = i + 1
	end
	ed.flags = it.ENC_FLAG_RLE
	if tiff.encode(&ed) ~= it.OK or out_len > tiff.encode_bound(16, 8, ed.flags) then return 65 end
	dd.src_len = out_len
	if tiff.decode(&dd) ~= it.OK then return 66 end
	i = 0
	while i < 512 do
		if b.work_c[i] ~= b.work_a[i] then return 67 end
		i = i + 1
	end
	return 0
end

export function run_all(b: *Wave3Bufs): i32
	local rc: i32 = test_ktx_astc_exr(b)
	if rc ~= 0 then return rc end
	return test_jpeg_webp_tiff(b)
end
end
EOF

"$HYDRO" compile "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/mem.asm" as smem
import "std/compress/deflate.asm" as deflate
import "std/compress/zstd.asm" as zstd
import "std/compress/lzw.asm" as lzw
import "std/compress/packbits.asm" as packbits
import "std/parse/riff.asm" as riff
import "std/parse/tiff_ifd.asm" as tif
import "std/image/pixel.asm" as px
import "std/image/jpeg_core.asm" as gjpeg
import "std/image/tex_codec.asm" as tex_codec
import "std/image/ktx.asm" as ktx
import "std/image/astc.asm" as astc
import "std/image/exr.asm" as exr
import "std/image/jpeg.asm" as jpeg
import "std/image/vp8.asm" as vp8
import "std/image/webp.asm" as webp
import "std/image/tiff.asm" as tiff
import "$TMP/driver.asm" as drv

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr @a0, wave3_bufs
		invoke drv.run_all
		a0 := r0
		sys_trap lsys.SYS_EXIT
	end
	emit smem.text
	emit deflate.text
	emit zstd.text
	emit lzw.text
	emit packbits.text
	emit riff.text
	emit tif.text
	emit px.text
	emit gjpeg.text
	emit tex_codec.text
	emit ktx.text
	emit astc.text
	emit exr.text
	emit jpeg.text
	emit vp8.text
	emit webp.text
	emit tiff.text
	emit drv.text
end

region rodata, align=16
	emit deflate.rodata
end

emit text
emit rodata
align 4096
text_end:

region bss, address=text_end
	wave3_bufs: reserve drv.Wave3Bufs, align=16
mem_end:
end
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/test_x64"
	chmod +x "$TMP/test_x64"
	run_x64 "$TMP/test_x64"
	echo "  PASS: sysv_x64 runtime vectors & round-trips"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/test_a64"
	chmod +x "$TMP/test_a64"
	run_a64 "$TMP/test_a64"
	echo "  PASS: aapcs64 runtime vectors & round-trips"
fi

echo "PASS: test_std_image_wave3.sh"
