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
TMP="$(mktemp -d "$TMP_BASE/test_std_image_wave4.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

MODS=(
	"tools/formats/etc_codec.hydro:std/image/etc.asm"
	"tools/formats/pkm.hydro:std/image/pkm.asm"
	"tools/formats/pvr.hydro:std/image/pvr.asm"
	"tools/formats/psd.hydro:std/image/psd.asm"
	"tools/formats/fits.hydro:std/image/fits.asm"
	"tools/formats/jpegls.hydro:std/image/jpegls.asm"
	"tools/formats/xbm.hydro:std/image/xbm.asm"
	"tools/formats/icc.hydro:std/image/icc.asm"
	"tools/formats/vp8.hydro:std/image/vp8.asm"
)

echo "=== 1. Zero-Byte Import, 6-ABI Contract/Pin/Lint Proofs & Reproducible Parity (Wave 4) ==="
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

echo "=== 2. Dual-Arch End-to-End Runtime Tests (ETC/PKM/PVR, PSD, FITS, JPEG-LS, XBM/XPM3, ICC, VP8/WebP) ==="
cat > "$TMP/driver.hydro" <<'EOF'
import "std/image/types.asm" as it
import "std/image/etc.asm" as etc
import "std/image/pkm.asm" as pkm
import "std/image/pvr.asm" as pvr
import "std/image/psd.asm" as psd
import "std/image/fits.asm" as fits
import "std/image/jpegls.asm" as jls
import "std/image/xbm.asm" as xbm
import "std/image/icc.asm" as icc
import "std/image/vp8.asm" as vp8
import "std/image/webp.asm" as webp

export struct Wave4Bufs
	scratch: [131072]u8
	work_a:  [16384]u8
	work_b:  [16384]u8
	work_c:  [16384]u8
	prof:    icc.IccProfile
end

region text

function fill_rgba8(dst: *u8, n: usize)
	local i: usize = 0
	while i < n do
		dst[i * 4 + 0] = ((i * 13 + 7) & 255) as u8
		dst[i * 4 + 1] = ((230 - i * 9) & 255) as u8
		dst[i * 4 + 2] = ((i * 27 + 3) & 255) as u8
		dst[i * 4 + 3] = 255
		i = i + 1
	end
	dst[3] = 0
end

function test_etc_pkm_pvr(b: *Wave4Bufs): i32
	// 1. ETC1 block (solid color via individual mode) wrapped in PKM 10 -> decode!
	b.work_a[0] = 0x80; b.work_a[1] = 0x40; b.work_a[2] = 0x20; b.work_a[3] = 0x00
	b.work_a[4] = 0x00; b.work_a[5] = 0x00; b.work_a[6] = 0x00; b.work_a[7] = 0x00
	local out_len: usize = 0
	local info: it.ImageInfo
	local ed: it.EncodeDesc
	local dd: it.DecodeDesc
	ed.src = &b.work_a[0]
	ed.dst = &b.work_b[0]
	ed.dst_capacity = 16384
	ed.out_bytes = &out_len
	ed.width = 4
	ed.height = 4
	ed.src_format = it.FMT_ETC1
	if pkm.encode(&ed) ~= it.OK or out_len ~= 24 then return 10 end
	if not pkm.probe(&b.work_b[0], out_len) then return 11 end
	if pkm.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 12 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.info_out = &info
	dd.desired_format = it.FMT_RGBA8
	if pkm.decode(&dd) ~= it.OK then return 13 end
	if b.work_c[3] ~= 255 then return 14 end

	// 2. PVR v3 encode (RGBA8) + decode round-trip!
	fill_rgba8(&b.work_a[0], 16)
	ed.src_format = it.FMT_RGBA8
	if pvr.encode(&ed) ~= it.OK or out_len ~= (52 + 64) then return 20 end
	if not pvr.probe(&b.work_b[0], out_len) then return 21 end
	if pvr.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 22 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	if pvr.decode(&dd) ~= it.OK then return 23 end
	local i: usize = 0
	while i < 64 do
		if b.work_c[i] ~= b.work_a[i] then return 24 end
		i = i + 1
	end
	return 0
end

function test_psd_fits_jpegls(b: *Wave4Bufs): i32
	fill_rgba8(&b.work_a[0], 48) // 8x6 RGBA8
	local out_len: usize = 0
	local info: it.ImageInfo
	local ed: it.EncodeDesc
	local dd: it.DecodeDesc
	ed.src = &b.work_a[0]
	ed.dst = &b.work_b[0]
	ed.dst_capacity = 16384
	ed.scratch_ptr = &b.scratch[0]
	ed.scratch_len = 131072
	ed.out_bytes = &out_len
	ed.width = 8
	ed.height = 6
	ed.src_format = it.FMT_RGBA8

	// 3. Adobe PSD v1 PackBits RLE round-trip!
	ed.flags = it.ENC_FLAG_RLE
	if psd.encode(&ed) ~= it.OK or out_len > psd.encode_bound(8, 6, ed.flags) then return 30 end
	if not psd.probe(&b.work_b[0], out_len) then return 31 end
	if psd.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 32 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.scratch_ptr = &b.scratch[0]
	dd.scratch_len = 131072
	dd.info_out = &info
	dd.desired_format = it.FMT_RGBA8
	if psd.decode(&dd) ~= it.OK then return 33 end
	local i: usize = 0
	while i < 192 do
		if b.work_c[i] ~= b.work_a[i] then return 34 end
		i = i + 1
	end

	// 4. NASA FITS 4.0 round-trip + wraparound negative check!
	ed.flags = 0
	if fits.encode_bound(1073741810, 1073741838, 0) ~= 0 then return 40 end
	if fits.encode(&ed) ~= it.OK or out_len ~= 5760 then return 41 end
	if not fits.probe(&b.work_b[0], out_len) then return 42 end
	if fits.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 43 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	if fits.decode(&dd) ~= it.OK then return 44 end
	i = 0
	while i < 192 do
		if b.work_c[i] ~= b.work_a[i] then return 45 end
		i = i + 1
	end

	// 5. ITU-T T.87 JPEG-LS (LOCO-I) bit-exact lossless round-trip!
	ed.flags = it.ENC_FLAG_LOSSLESS
	ed.quality = 100
	if jls.encode(&ed) ~= it.OK or out_len > jls.encode_bound(8, 6, ed.flags) then return 50 end
	if not jls.probe(&b.work_b[0], out_len) then return 51 end
	if jls.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 52 end
	dd.src_len = out_len
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	if jls.decode(&dd) ~= it.OK then return 53 end
	i = 0
	while i < 192 do
		if b.work_c[i] ~= b.work_a[i] then return 54 end
		i = i + 1
	end
	return 0
end

function test_xbm_icc_vp8(b: *Wave4Bufs): i32
	// 6. XPM3 round-trip with transparency + hotspot!
	b.work_a[0] = 255; b.work_a[1] = 0; b.work_a[2] = 0; b.work_a[3] = 255
	b.work_a[4] = 0; b.work_a[5] = 0; b.work_a[6] = 0; b.work_a[7] = 0
	b.work_a[8] = 0; b.work_a[9] = 255; b.work_a[10] = 0; b.work_a[11] = 255
	b.work_a[12] = 0; b.work_a[13] = 0; b.work_a[14] = 255; b.work_a[15] = 255
	local out_len: usize = 0
	local info: it.ImageInfo
	local ed: it.EncodeDesc
	local dd: it.DecodeDesc
	ed.src = &b.work_a[0]
	ed.dst = &b.work_b[0]
	ed.dst_capacity = 16384
	ed.out_bytes = &out_len
	ed.width = 2
	ed.height = 2
	ed.stride_bytes = 0
	ed.flags = 0
	ed.src_format = it.FMT_RGBA8
	ed.hotspot_x = 1
	ed.hotspot_y = 0
	if xbm.encode(&ed) ~= it.OK or out_len > xbm.encode_bound(2, 2, 0) then return 60 end
	if not xbm.probe(&b.work_b[0], out_len) then return 61 end
	if xbm.decode_header(&b.work_b[0], out_len, &info) ~= it.OK then return 62 end
	if info.codec ~= it.CODEC_XPM or info.hotspot_x ~= 1 then return 63 end
	dd.src = &b.work_b[0]
	dd.src_len = out_len
	dd.dst = &b.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.info_out = &info
	dd.desired_format = it.FMT_RGBA8
	if xbm.decode(&dd) ~= it.OK then return 64 end
	local i: usize = 0
	while i < 16 do
		if b.work_c[i] ~= b.work_a[i] then return 65 end
		i = i + 1
	end

	// 7. ICC CICP Display P3 / BT.2020 matrix check (row sum == 1.0)
	local mat: [9]f32
	if icc.cicp_to_srgb_matrix(12, &mat[0]) ~= it.OK then return 70 end
	local s0: f32 = mat[0] + mat[1] + mat[2]
	if s0 < 0.999 or s0 > 1.001 then return 71 end
	if icc.cicp_to_srgb_matrix(9, &mat[0]) ~= it.OK then return 72 end
	local s1: f32 = mat[3] + mat[4] + mat[5]
	if s1 < 0.999 or s1 > 1.001 then return 73 end
	if icc.cicp_to_srgb_matrix(99, &mat[0]) ~= it.ERR_UNSUPPORTED then return 74 end

	// 8. VP8 probe + decode_header(*ImageInfo) negative check
	local bad: [16]u8
	if vp8.probe(&bad[0], 16) then return 80 end
	bad[0] = 0x30; bad[1] = 0x00; bad[2] = 0x00 // frame_type=0, show=1, first_part=1
	bad[3] = 0x9D; bad[4] = 0x01; bad[5] = 0x2A
	bad[6] = 16; bad[7] = 0; bad[8] = 16; bad[9] = 0
	if not vp8.probe(&bad[0], 16) then return 81 end
	if vp8.decode_header(&bad[0], 16, &info) ~= it.OK then return 82 end
	if info.width ~= 16 or info.height ~= 16 or info.scratch_needed < 4600 then return 83 end
	return 0
end

export function run_all(b: *Wave4Bufs): i32
	local rc: i32 = test_etc_pkm_pvr(b)
	if rc ~= 0 then return rc end
	rc = test_psd_fits_jpegls(b)
	if rc ~= 0 then return rc end
	return test_xbm_icc_vp8(b)
end
end
EOF

"$HYDRO" compile "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/mem.asm" as smem
import "std/compress/packbits.asm" as packbits
import "std/parse/riff.asm" as riff
import "std/image/tex_codec.asm" as tex_codec
import "std/image/etc.asm" as etc
import "std/image/pkm.asm" as pkm
import "std/image/pvr.asm" as pvr
import "std/image/psd.asm" as psd
import "std/image/fits.asm" as fits
import "std/image/jpegls.asm" as jls
import "std/image/xbm.asm" as xbm
import "std/image/icc.asm" as icc
import "std/image/vp8.asm" as vp8
import "std/image/webp.asm" as webp
import "$TMP/driver.asm" as drv

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr @a0, wave4_bufs
		invoke drv.run_all
		a0 := r0
		sys_trap lsys.SYS_EXIT
	end
	emit smem.text
	emit packbits.text
	emit riff.text
	emit tex_codec.text
	emit etc.text
	emit pkm.text
	emit pvr.text
	emit psd.text
	emit fits.text
	emit jls.text
	emit xbm.text
	emit icc.text
	emit vp8.text
	emit webp.text
	emit drv.text
end

region rodata, align=16
	emit xbm.rodata
end

emit text
emit rodata
align 4096
text_end:

region bss, address=text_end
	wave4_bufs: reserve drv.Wave4Bufs, align=16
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

echo "PASS: test_std_image_wave4.sh"
