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
TMP="$(mktemp -d "$TMP_BASE/test_std_image_wave0.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import, 6-ABI Proofs & Reproducible Parity (Wave 0) ==="
printf 'import "std/image/types.asm" as it\n' > "$TMP/imp_types.asm"
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/imp_types.asm" -o "$TMP/imp_types_${abi}.bin"
	[ "$(wc -c < "$TMP/imp_types_${abi}.bin")" -eq 0 ] || { echo "FAIL: types.asm emitted bytes on $abi"; exit 1; }
	out="$("$SAPPHIRE" check --target "$abi" --check-unemitted --std-pin --pin-safe --lint --fmt std/image/types.asm)"
	echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || { echo "FAIL: types.asm ($abi)"; echo "$out"; exit 1; }
done
echo "  PASS: std/image/types.asm (0B import, 6-ABI lint-clean)"

MODS=(
	"tools/formats/img_core.hydro:std/image/image.asm"
	"tools/formats/img_pixel.hydro:std/image/pixel.asm"
	"tools/formats/riff.hydro:std/parse/riff.asm"
	"tools/formats/tiff_ifd.hydro:std/parse/tiff_ifd.asm"
)
for pair in "${MODS[@]}"; do
	hsrc="${pair%%:*}"
	asm="${pair##*:}"
	base="$(basename "$asm" .asm)"
	printf 'import "%s" as mod\n' "$asm" > "$TMP/imp_${base}.asm"
	for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
		"$SAPPHIRE" build --target "$abi" "$TMP/imp_${base}.asm" -o "$TMP/imp_${base}_${abi}.bin"
		[ "$(wc -c < "$TMP/imp_${base}_${abi}.bin")" -eq 0 ] || { echo "FAIL: $asm emitted bytes on $abi"; exit 1; }
		out="$("$SAPPHIRE" check --target "$abi" --check-unemitted --std-pin --pin-safe --lint --fmt "$asm")"
		echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || { echo "FAIL: $asm ($abi)"; echo "$out"; exit 1; }
	done
	"$HYDRO" check "$hsrc" >/dev/null
	"$HYDRO" compile --reproducible "$hsrc" -o "$TMP/${base}_repro.asm"
	"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/${base}_repro.asm" >/dev/null
	cmp "$asm" "$TMP/${base}_repro.asm" || { echo "FAIL: reproducible mismatch for $asm"; exit 1; }
	echo "  PASS: $asm (0B import, 6-ABI proven+lint-clean, reproducible)"
done

echo "=== 2. Dual-Arch Runtime Tests (Registry, Pixel/Orient/Anim, RIFF, TIFF/BigTIFF/EXIF) ==="
cat > "$TMP/driver.hydro" <<'EOF'
import "std/image/types.asm" as it
import "std/image/image.asm" as img
import "std/image/pixel.asm" as px
import "std/parse/riff.asm" as riff
import "std/parse/tiff_ifd.asm" as tif
import "std/image/bmp.asm" as bmp
import "std/image/farbfeld.asm" as ff

export struct Wave0Bufs
	slots_dec: [8]u64
	slots_enc: [8]u64
	buf_a:     [1024]u8
	buf_b:     [1024]u8
	buf_c:     [1024]u8
end

region text

function test_probe_and_registry(b: *Wave0Bufs): i32
	// Magic probes
	local png_sig: [8]u8
	png_sig[0] = 0x89; png_sig[1] = 0x50; png_sig[2] = 0x4E; png_sig[3] = 0x47
	png_sig[4] = 0x0D; png_sig[5] = 0x0A; png_sig[6] = 0x1A; png_sig[7] = 0x0A
	if img.probe_bytes(&png_sig[0], 8) ~= it.CODEC_PNG then return 10 end
	if img.probe_bytes(&png_sig[0], 4) ~= it.CODEC_UNKNOWN then return 11 end

	local webp_sig: [12]u8
	webp_sig[0] = 0x52; webp_sig[1] = 0x49; webp_sig[2] = 0x46; webp_sig[3] = 0x46
	webp_sig[4] = 20; webp_sig[5] = 0; webp_sig[6] = 0; webp_sig[7] = 0
	webp_sig[8] = 0x57; webp_sig[9] = 0x45; webp_sig[10] = 0x42; webp_sig[11] = 0x50
	if img.probe_bytes(&webp_sig[0], 12) ~= it.CODEC_WEBP then return 12 end

	// Block & raster byte_size
	if img.byte_size(it.FMT_RGBA8, 10, 20) ~= 800 then return 13 end
	if img.byte_size(it.FMT_BC1, 5, 5) ~= 32 then return 14 end
	if img.byte_size(it.FMT_BC7, 5, 5) ~= 64 then return 15 end
	if img.byte_size(it.FMT_ASTC_8X8, 9, 9) ~= 64 then return 16 end
	if img.byte_size(it.FMT_RGBA32F, 0xFFFFFFFF, 0xFFFFFFFF) ~= 0 then return 17 end

	// End-to-end CodecRegistry dispatch using BMP & Farbfeld codecs!
	local dec_reg: it.CodecRegistry
	local enc_reg: it.CodecRegistry
	if img.registry_init_decoders(&dec_reg, &b.slots_dec[0], 8) ~= it.OK then return 18 end
	if img.registry_init_encoders(&enc_reg, &b.slots_enc[0], 8) ~= it.OK then return 19 end

	local bmp_dec: it.DecoderOps
	bmp_dec.codec_id = it.CODEC_BMP
	bmp_dec.flags = 0
	bmp_dec.probe = bmp.probe
	bmp_dec.decode_header = bmp.decode_header
	bmp_dec.decode = bmp.decode
	bmp_dec.reserved = 0

	local ff_dec: it.DecoderOps
	ff_dec.codec_id = it.CODEC_FARBFELD
	ff_dec.flags = 0
	ff_dec.probe = ff.probe
	ff_dec.decode_header = ff.decode_header
	ff_dec.decode = ff.decode
	ff_dec.reserved = 0

	local bmp_enc: it.EncoderOps
	bmp_enc.codec_id = it.CODEC_BMP
	bmp_enc.flags = 0
	bmp_enc.encode_bound = bmp.encode_bound
	bmp_enc.encode = bmp.encode
	bmp_enc.reserved = 0

	if img.register_decoder(&dec_reg, &bmp_dec) ~= it.OK then return 20 end
	if img.register_decoder(&dec_reg, &ff_dec) ~= it.OK then return 21 end
	if img.register_encoder(&enc_reg, &bmp_enc) ~= it.OK then return 22 end

	// Encode 2x2 RGBA8 via umbrella -> probe -> decode_header -> decode via umbrella!
	local k: usize = 0
	while k < 16 do
		b.buf_a[k] = ((k * 15 + 10) & 255) as u8
		k = k + 1
	end
	local out_len: usize = 0
	local ed: it.EncodeDesc
	ed.src = &b.buf_a[0]
	ed.dst = &b.buf_b[0]
	ed.dst_capacity = 1024
	ed.out_bytes = &out_len
	ed.width = 2
	ed.height = 2
	ed.src_format = it.FMT_RGBA8
	if img.encode(&enc_reg, it.CODEC_BMP, &ed) ~= it.OK then return 23 end

	local info: it.ImageInfo
	if img.decode_header(&dec_reg, &b.buf_b[0], out_len, &info) ~= it.OK then return 24 end
	if info.codec ~= it.CODEC_BMP or info.width ~= 2 or info.height ~= 2 then return 25 end

	local dd: it.DecodeDesc
	dd.src = &b.buf_b[0]
	dd.src_len = out_len
	dd.dst = &b.buf_c[0]
	dd.dst_capacity = 1024
	dd.info_out = &info
	dd.desired_format = it.FMT_RGBA8
	if img.decode(&dec_reg, &dd) ~= it.OK then return 26 end
	k = 0
	while k < 16 do
		if b.buf_c[k] ~= b.buf_a[k] then return 27 end
		k = k + 1
	end

	// Corrupted registry (count > capacity) must fail closed
	dec_reg.count = 99
	if img.find_decoder(&dec_reg, it.CODEC_BMP) ~= (0 as *const it.DecoderOps) then return 28 end
	return 0
end

function test_pixel_orient_anim(b: *Wave0Bufs): i32
	// Pixel convert RGBA8 -> RGBA16F -> RGBA8 round-trip
	b.buf_a[0] = 0; b.buf_a[1] = 128; b.buf_a[2] = 255; b.buf_a[3] = 64
	local cd: px.PixelConvertDesc
	cd.src = &b.buf_a[0]
	cd.src_len = 4
	cd.dst = &b.buf_b[0]
	cd.dst_capacity = 1024
	cd.width = 1
	cd.height = 1
	cd.src_format = it.FMT_RGBA8
	cd.dst_format = it.FMT_RGBA16F
	cd.src_stride = 0
	cd.dst_stride = 0
	if px.convert(&cd) ~= it.OK then return 30 end

	cd.src = &b.buf_b[0]
	cd.src_len = 8
	cd.dst = &b.buf_c[0]
	cd.src_format = it.FMT_RGBA16F
	cd.dst_format = it.FMT_RGBA8
	if px.convert(&cd) ~= it.OK then return 31 end
	if b.buf_c[0] ~= 0 or b.buf_c[1] ~= 128 or b.buf_c[2] ~= 255 or b.buf_c[3] ~= 64 then return 32 end

	// Orientation 6 (90 CW) on 2x1 -> 1x2 + orientation 0 (identity)
	b.buf_a[0] = 11; b.buf_a[1] = 22
	local out_w: u32 = 0
	local out_h: u32 = 0
	local od: px.OrientDesc
	od.src = &b.buf_a[0]
	od.src_len = 2
	od.dst = &b.buf_b[0]
	od.dst_capacity = 2
	od.out_width = &out_w
	od.out_height = &out_h
	od.width = 2
	od.height = 1
	od.bpp = 1
	od.orientation = it.ORIENT_ROT_90_CW
	if px.apply_orientation(&od) ~= it.OK then return 33 end
	if out_w ~= 1 or out_h ~= 2 or b.buf_b[0] ~= 11 or b.buf_b[1] ~= 22 then return 34 end
	od.orientation = 0
	if px.apply_orientation(&od) ~= it.OK or out_w ~= 2 or out_h ~= 1 then return 35 end

	// Animation composite (BLEND_OVER + DISPOSE_PREVIOUS)
	b.buf_a[0] = 100; b.buf_a[1] = 0; b.buf_a[2] = 0; b.buf_a[3] = 255
	b.buf_c[0] = 0; b.buf_c[1] = 200; b.buf_c[2] = 0; b.buf_c[3] = 128
	local fi: it.FrameInfo
	fi.x = 0; fi.y = 0; fi.width = 1; fi.height = 1
	fi.dispose_op = it.DISPOSE_PREVIOUS
	fi.blend_op = it.BLEND_OVER
	local comp: px.CompositeDesc
	comp.canvas = &b.buf_a[0]
	comp.prev_backup = &b.buf_b[0]
	comp.frame_rgba = &b.buf_c[0]
	comp.frame = &fi
	comp.canvas_width = 1
	comp.canvas_height = 1
	if px.composite_frame(&comp) ~= it.OK then return 36 end
	if b.buf_a[1] < 95 or b.buf_a[1] > 105 then return 37 end
	if px.dispose_frame(&comp) ~= it.OK then return 38 end
	if b.buf_a[0] ~= 100 or b.buf_a[1] ~= 0 then return 39 end
	return 0
end

function test_riff_and_tiff(b: *Wave0Bufs): i32
	// RIFF write odd + even chunks & read back
	local rw: riff.RiffWriter
	if riff.writer_init(&rw, &b.buf_a[0], 1024, riff.FOURCC_WEBP) ~= riff.OK then return 40 end
	local p1: [3]u8
	p1[0] = 1; p1[1] = 2; p1[2] = 3
	if riff.writer_append_chunk(&rw, riff.make_fourcc(86, 80, 56, 76), &p1[0], 3) ~= riff.OK then return 41 end
	local rlen, rst = riff.writer_finish(&rw)
	if rst ~= riff.OK or rlen ~= 24 then return 42 end

	local rr: riff.RiffReader
	if riff.reader_open(&rr, &b.buf_a[0], rlen) ~= riff.OK then return 43 end
	local ch: riff.RiffChunk
	if riff.reader_next(&rr, &ch) ~= riff.OK or ch.size ~= 3 then return 44 end
	if riff.reader_next(&rr, &ch) ~= riff.ERR_EOF then return 45 end

	// EXIF orientation with "Exif\0\0" + Classic LE TIFF + Exif 3.0 unknown tag type 129 before Orientation=6
	local ex: [48]u8
	local i: usize = 0
	while i < 48 do ex[i] = 0; i = i + 1 end
	ex[0] = 69; ex[1] = 120; ex[2] = 105; ex[3] = 102; ex[4] = 0; ex[5] = 0 // "Exif\0\0"
	ex[6] = 73; ex[7] = 73; ex[8] = 42; ex[9] = 0; ex[10] = 8 // II, 42, ifd_off=8
	ex[14] = 2; ex[15] = 0 // 2 entries
	// Entry 0: tag=0x010E, type=129 (Exif 3.0 UTF-8 unknown), count=4, inline
	ex[16] = 0x0E; ex[17] = 0x01; ex[18] = 129; ex[19] = 0; ex[20] = 4
	// Entry 1: tag=0x0112 (Orientation), type=3 (SHORT), count=1, value=6
	ex[28] = 0x12; ex[29] = 0x01; ex[30] = 3; ex[31] = 0; ex[32] = 1; ex[36] = 6
	if tif.parse_exif_orientation(&ex[0], 48) ~= 6 then return 46 end
	return 0
end

export function run_all(b: *Wave0Bufs): i32
	local rc: i32 = test_probe_and_registry(b)
	if rc ~= 0 then return rc end
	rc = test_pixel_orient_anim(b)
	if rc ~= 0 then return rc end
	return test_riff_and_tiff(b)
end
end
EOF

"$HYDRO" compile "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/image/image.asm" as img
import "std/image/pixel.asm" as px
import "std/parse/riff.asm" as riff
import "std/parse/tiff_ifd.asm" as tif
import "std/image/bmp.asm" as bmp
import "std/image/farbfeld.asm" as ff
import "$TMP/driver.asm" as drv

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr @a0, wave0_bufs
		invoke drv.run_all
		a0 := r0
		sys_trap lsys.SYS_EXIT
	end
	emit img.text
	emit px.text
	emit riff.text
	emit tif.text
	emit bmp.text
	emit ff.text
	emit drv.text
end

emit text
align 4096
text_end:

region bss, address=text_end
	wave0_bufs: reserve drv.Wave0Bufs, align=16
mem_end:
end
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/test_x64"
	chmod +x "$TMP/test_x64"
	run_x64 "$TMP/test_x64"
	echo "  PASS: sysv_x64 runtime tests"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/test_a64"
	chmod +x "$TMP/test_a64"
	run_a64 "$TMP/test_a64"
	echo "  PASS: aapcs64 runtime tests"
fi

echo "PASS: test_std_image_wave0.sh"
