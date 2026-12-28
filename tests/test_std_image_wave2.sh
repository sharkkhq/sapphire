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
TMP="$(mktemp -d "$TMP_BASE/test_std_image_wave2.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

MODS=(
	"std/image/png.hydro:std/image/png.hydro"
	"std/image/hdr.hydro:std/image/hdr.hydro"
	"std/image/qoi.hydro:std/image/qoi.hydro"
	"std/image/gif.hydro:std/image/gif.hydro"
	"std/image/pcx.hydro:std/image/pcx.hydro"
	"std/image/sgi.hydro:std/image/sgi.hydro"
	"std/image/dds.hydro:std/image/dds.hydro"
	"std/image/ico.hydro:std/image/ico.hydro"
)

echo "=== 1. Zero-Byte Import, 6-ABI Contract/Pin/Lint Proofs & Reproducible Parity (Wave 2) ==="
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
	compare_hydro_assembly "$SAPPHIRE" "$asm" "$TMP/${base}_repro.asm" || { echo "FAIL: reproducible mismatch for $asm"; exit 1; }
	echo "  PASS: $asm (0B import, 6-ABI proven+lint-clean, reproducible)"
done

echo "=== 2. Dual-Arch End-to-End Runtime Tests (PNG/APNG, HDR, QOI, GIF, PCX, SGI, DDS, ICO/CUR) ==="
cat > "$TMP/driver.hydro" <<'EOF'
import "std/image/types.asm" as it
import "std/image/png.hydro" as png
import "std/image/hdr.hydro" as hdr
import "std/image/qoi.hydro" as qoi
import "std/image/gif.hydro" as gif
import "std/image/pcx.hydro" as pcx
import "std/image/sgi.hydro" as sgi
import "std/image/dds.hydro" as dds
import "std/image/ico.hydro" as ico

export struct Wave2Bufs
	scratch: [131072]u8
	work_a:  [8192]u8
	work_b:  [8192]u8
	work_c:  [8192]u8
end

region text

function fill_rgba8(dst: *u8, n: usize)
	local i: usize = 0
	while i < n do
		dst[i * 4 + 0] = ((i * 19 + 5) & 255) as u8
		dst[i * 4 + 1] = ((240 - i * 7) & 255) as u8
		dst[i * 4 + 2] = ((i * 31 + 11) & 255) as u8
		dst[i * 4 + 3] = 255
		i = i + 1
	end
	dst[3] = 0
	dst[7] = 128
end

function test_png_qoi_gif(b: *Wave2Bufs): i32
	fill_rgba8(&b.work_a[0], 24) // 6x4 RGBA8
	local out_len: usize = 0
	local info: it.ImageInfo
	local ed: it.EncodeDesc = { ..0 }
	local dd: it.DecodeDesc = { ..0 }

	// 1. PNG 3rd Ed adaptive filter encode (Display P3 + PQ cICP) + decode round-trip
	ed.src = &b.work_a[0]
	ed.dst = &b.work_b[0]
	ed.dst_capacity = 8192
	ed.scratch_ptr = &b.scratch[0]
	ed.scratch_len = 131072
	ed.out_bytes = &out_len
	ed.width = 6
	ed.height = 4
	ed.src_format = it.FMT_RGBA8
	ed.color_space = it.CS_DISPLAY_P3
	ed.transfer = it.TRANSFER_PQ
	if png.encode(&ed) ~= it.OK or out_len == 0 or out_len > png.encode_bound(6, 4, 0) then return 10 end
	if not png.probe(&b.work_b[0], out_len) then return 11 end
	if png.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 12 end
	if info.width ~= 6 or info.height ~= 4 or (info.flags & it.IMG_FLAG_HAS_CICP) == 0 or (info.flags & it.IMG_FLAG_HDR) == 0 then return 13 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.scratch_ptr = &b.scratch[0]
	dd.scratch_len = 131072
	dd.info_out = &info
	dd.desired_format = info.pixel_format
	if png.decode(&dd) ~= it.OK then return 14 end
	local i: usize = 0
	while i < 96 do
		if b.work_c[i] ~= b.work_a[i] then return 15 end
		i = i + 1
	end
	// Trailing byte after IEND must fail!
	b.work_b[out_len] = 0
	if png.decode_header(&b.work_b[0], out_len + 1, &info) == it.OK then return 16 end

	// 2. QOI RGBA8 + RGB8 round-trips (including 3-channel decode_header -> desired_format=0!)
	ed.color_space = it.CS_LINEAR
	ed.transfer = it.TRANSFER_LINEAR
	ed.src_format = it.FMT_RGBA8
	if qoi.encode(&ed) ~= it.OK or out_len > qoi.encode_bound(6, 4, 0) then return 20 end
	if qoi.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 21 end
	if info.color_space ~= it.CS_LINEAR then return 22 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = 0
	if qoi.decode(&dd) ~= it.OK then return 23 end
	i = 0
	while i < 96 do
		if b.work_c[i] ~= b.work_a[i] then return 24 end
		i = i + 1
	end
	// 3-channel RGB8 QOI
	ed.src_format = it.FMT_RGB8
	if qoi.encode(&ed) ~= it.OK then return 25 end
	if qoi.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 26 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = 0
	if qoi.decode(&dd) ~= it.OK then return 27 end

	// 3. GIF89a encode + decode round-trip with transparency & tightened scratch
	ed.src_format = it.FMT_RGBA8
	ed.scratch_len = gif.encode_scratch_size(6, 4)
	if ed.scratch_len ~= (65536 + 24) then return 30 end
	if gif.encode(&ed) ~= it.OK or out_len > gif.encode_bound(6, 4, 0) then return 31 end
	if not gif.probe(&b.work_b[0], out_len) then return 32 end
	if gif.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 33 end
	if (info.flags & it.IMG_FLAG_HAS_ALPHA) == 0 then return 34 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.scratch_ptr = &b.scratch[0]
	dd.scratch_len = 131072
	dd.info_out = &info
	dd.desired_format = it.FMT_RGBA8
	if gif.decode(&dd) ~= it.OK then return 35 end
	if info.channels ~= 4 or b.work_c[3] ~= 0 or b.work_c[11] ~= 255 then return 36 end
	return 0
end

function test_hdr_pcx_sgi_dds_ico(b: *Wave2Bufs): i32
	fill_rgba8(&b.work_a[0], 64) // 8x8 RGBA8
	local out_len: usize = 0
	local info: it.ImageInfo
	local ed: it.EncodeDesc = { ..0 }
	local dd: it.DecodeDesc = { ..0 }
	ed.src = &b.work_a[0]
	ed.dst = &b.work_b[0]
	ed.dst_capacity = 8192
	ed.out_bytes = &out_len
	ed.width = 8
	ed.height = 8
	ed.src_format = it.FMT_RGBA8

	// 4. Radiance HDR RLE encode (RGBA8 -> linear RGBE -> RGBA32F) + decode
	ed.flags = it.ENC_FLAG_RLE
	if hdr.encode(&ed) ~= it.OK or out_len > hdr.encode_bound(8, 8, ed.flags) then return 40 end
	if not hdr.probe(&b.work_b[0], out_len) then return 41 end
	if hdr.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 42 end
	if info.codec ~= it.CODEC_HDR or (info.flags & it.IMG_FLAG_HDR) == 0 then return 43 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.info_out = &info
	dd.desired_format = 0
	if hdr.decode(&dd) ~= it.OK then return 44 end

	// 5. PCX 32-bit RGBA8 RLE round-trip (scratch_ptr == nil, <= 4 KiB scanline)
	ed.flags = 0
	if pcx.encode(&ed) ~= it.OK or out_len > pcx.encode_bound(8, 8, 0) then return 50 end
	if not pcx.probe(&b.work_b[0], out_len) then return 51 end
	if pcx.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 52 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.scratch_ptr = 0 as *u8
	dd.scratch_len = 0
	dd.desired_format = info.pixel_format
	if pcx.decode(&dd) ~= it.OK then return 53 end
	local i: usize = 0
	while i < 256 do
		if b.work_c[i] ~= b.work_a[i] then return 54 end
		i = i + 1
	end

	// 6. SGI RGB RLE round-trip (bottom-up flip!)
	ed.flags = it.ENC_FLAG_RLE
	if sgi.encode(&ed) ~= it.OK or out_len > sgi.encode_bound(8, 8, ed.flags) then return 60 end
	if not sgi.probe(&b.work_b[0], out_len) then return 61 end
	if sgi.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 62 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = info.pixel_format
	if sgi.decode(&dd) ~= it.OK then return 63 end
	i = 0
	while i < 256 do
		if b.work_c[i] ~= b.work_a[i] then return 64 end
		i = i + 1
	end

	// 7. DDS DX10 BC7 compressed encode + raw block pass-through + CPU decode!
	ed.flags = 0
	if dds.encode_compressed(&ed, it.FMT_BC7) ~= it.OK then return 70 end
	if not dds.probe(&b.work_b[0], out_len) then return 71 end
	if dds.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 72 end
	if info.pixel_format ~= it.FMT_BC7 then return 73 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	dd.flags = 0
	if dds.decode(&dd) ~= it.OK then return 74 end
	dd.flags = it.DEC_FLAG_KEEP_BLOCKS
	if dds.decode(&dd) ~= it.OK then return 75 end

	// 8. ICO & CUR hotspot round-trip!
	ed.hotspot_x = 3
	ed.hotspot_y = 5
	if ico.encode_cur(&ed) ~= it.OK or out_len ~= ico.encode_bound(8, 8, 0) then return 80 end
	if not ico.probe(&b.work_b[0], out_len) then return 81 end
	if ico.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 82 end
	if info.codec ~= it.CODEC_CUR or info.hotspot_x ~= 3 or info.hotspot_y ~= 5 then return 83 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	dd.flags = 0
	if ico.decode(&dd) ~= it.OK then return 84 end
	i = 0
	while i < 256 do
		if b.work_c[i] ~= b.work_a[i] then return 85 end
		i = i + 1
	end
	return 0
end

export function run_all(b: *Wave2Bufs): i32
	local rc: i32 = test_png_qoi_gif(b)
	if rc ~= 0 then return rc end
	return test_hdr_pcx_sgi_dds_ico(b)
end
end
EOF

"$HYDRO" compile "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/mem.hydro" as smem
import "std/compress/deflate.hydro" as deflate
import "std/compress/lzw.hydro" as lzw
import "std/image/tex.hydro" as tex
import "std/image/tex_codec.hydro" as tex_codec
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/image/png.hydro" as png
import "std/image/hdr.hydro" as hdr
import "std/image/qoi.hydro" as qoi
import "std/image/gif.hydro" as gif
import "std/image/pcx.hydro" as pcx
import "std/image/sgi.hydro" as sgi
import "std/image/dds.hydro" as dds
import "std/image/ico.hydro" as ico
import "$TMP/driver.asm" as drv

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr @a0, wave2_bufs
		invoke drv.run_all
		a0 := r0
		sys_trap lsys.SYS_EXIT
	end
	emit smem.text
	emit deflate.text
	emit lzw.text
	emit tex_codec.text
	emit png.text
	emit hdr.text
	emit qoi.text
	emit gif.text
	emit pcx.text
	emit sgi.text
	emit dds.text
	emit ico.text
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
	wave2_bufs: reserve drv.Wave2Bufs, align=16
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

echo "PASS: test_std_image_wave2.sh"
