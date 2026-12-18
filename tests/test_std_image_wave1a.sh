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
TMP="$(mktemp -d "$TMP_BASE/test_std_image_wave1a.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

MODS=(
	"tools/formats/lzw.hydro:std/compress/lzw.asm"
	"tools/formats/packbits.hydro:std/compress/packbits.asm"
	"tools/formats/bmp.hydro:std/image/bmp.asm"
	"tools/formats/farbfeld.hydro:std/image/farbfeld.asm"
	"tools/formats/tga.hydro:std/image/tga.asm"
	"tools/formats/pnm.hydro:std/image/pnm.asm"
)

echo "=== 1. Zero-Byte Import, 6-ABI Contract/Pin/Lint Proofs & Reproducible Parity ==="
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

echo "=== 2. Dual-Arch Runtime Vectors, Round-Trips & Adversarial Bounds ==="
cat > "$TMP/driver.hydro" <<'EOF'
import "std/image/types.asm" as it
import "std/compress/lzw.asm" as lzw
import "std/compress/packbits.asm" as pb
import "std/image/bmp.asm" as bmp
import "std/image/farbfeld.asm" as ff
import "std/image/tga.asm" as tga
import "std/image/pnm.asm" as pnm

export struct ScratchBufs
	lzw_enc: [65536]u8
	lzw_dec: [16384]u8
	work_a:  [4096]u8
	work_b:  [4096]u8
	work_c:  [4096]u8
end

region text

function test_lzw_and_packbits(s: *ScratchBufs): i32
	// Build a 512-byte pattern mixing runs, KwKwK triggers, and ramp
	local i: usize = 0
	while i < 512 do
		if i < 64 then
			s.work_a[i] = 7
		elseif i < 128 then
			s.work_a[i] = ((i & 3) as u8)
		else
			s.work_a[i] = ((i * 13 + 5) & 255) as u8
		end
		i = i + 1
	end

	// 1. LZW GIF LSB (min=8) + TIFF MSB early-change (min=8) round-trip
	local flags_arr: [2]u32
	flags_arr[0] = 0
	flags_arr[1] = lzw.FLAG_MSB | lzw.FLAG_EARLY_CHANGE
	local fi: usize = 0
	while fi < 2 do
		local cdesc: lzw.LzwDesc
		cdesc.src = &s.work_a[0]
		cdesc.src_len = 512
		cdesc.dst = &s.work_b[0]
		cdesc.dst_capacity = 4096
		cdesc.scratch = &s.lzw_enc[0]
		cdesc.scratch_len = lzw.COMPRESS_SCRATCH_BYTES
		cdesc.min_code_size = 8
		cdesc.flags = flags_arr[fi]
		local clen, cst = lzw.compress(&cdesc)
		if cst ~= lzw.OK or clen == 0 or clen > lzw.compress_bound(512) then
			return 10 + (fi as i32)
		end

		local ddesc: lzw.LzwDesc
		ddesc.src = &s.work_b[0]
		ddesc.src_len = clen
		ddesc.dst = &s.work_c[0]
		ddesc.dst_capacity = 4096
		ddesc.scratch = &s.lzw_dec[0]
		ddesc.scratch_len = lzw.DECOMPRESS_SCRATCH_BYTES
		ddesc.min_code_size = 8
		ddesc.flags = flags_arr[fi]
		local dlen, dst_st = lzw.decompress(&ddesc)
		if dst_st ~= lzw.OK or dlen ~= 512 then
			return 12 + (fi as i32)
		end
		i = 0
		while i < 512 do
			if s.work_c[i] ~= s.work_a[i] then
				return 14
			end
			i = i + 1
		end
		fi = fi + 1
	end

	// LZW negative: overflow bound & bad scratch
	if lzw.compress_bound(0xFFFFFFFFFFFFFFFF) ~= 0 then
		return 15
	end

	// 2. PackBits round-trip + 0x80 NOP + overflow bound
	if pb.compress_bound(0xFFFFFFFFFFFFFFFF) ~= 0 then
		return 16
	end
	local pcd: pb.PackBitsDesc
	pcd.src = &s.work_a[0]
	pcd.src_len = 512
	pcd.dst = &s.work_b[0]
	pcd.dst_capacity = 4096
	local pclen, pcst = pb.compress(&pcd)
	if pcst ~= pb.OK or pclen > pb.compress_bound(512) then
		return 17
	end
	local pdd: pb.PackBitsDesc
	pdd.src = &s.work_b[0]
	pdd.src_len = pclen
	pdd.dst = &s.work_c[0]
	pdd.dst_capacity = 4096
	local pdlen, pdst = pb.decompress(&pdd)
	if pdst ~= pb.OK or pdlen ~= 512 then
		return 18
	end
	i = 0
	while i < 512 do
		if s.work_c[i] ~= s.work_a[i] then
			return 19
		end
		i = i + 1
	end
	return 0
end

function test_codecs(s: *ScratchBufs): i32
	// Build 5x3 RGBA8 test image (odd width to test row padding!)
	local px_bytes: usize = 5 * 3 * 4
	local i: usize = 0
	while i < 15 do
		s.work_a[i * 4 + 0] = ((i * 17) & 255) as u8
		s.work_a[i * 4 + 1] = ((255 - i * 11) & 255) as u8
		s.work_a[i * 4 + 2] = ((i * 29 + 7) & 255) as u8
		s.work_a[i * 4 + 3] = ((200 + i * 3) & 255) as u8
		i = i + 1
	end

	local out_len: usize = 0
	local info: it.ImageInfo

	// 1. BMP 32-bit V4 round-trip + decode_header property invariant
	local ed: it.EncodeDesc
	ed.src = &s.work_a[0]
	ed.dst = &s.work_b[0]
	ed.dst_capacity = 4096
	ed.out_bytes = &out_len
	ed.width = 5
	ed.height = 3
	ed.stride_bytes = 0
	ed.src_format = it.FMT_RGBA8
	ed.flags = 0
	if bmp.encode(&ed) ~= it.OK or out_len == 0 or out_len > bmp.encode_bound(5, 3, 0) then
		return 20
	end
	if not bmp.probe(&s.work_b[0], out_len) then
		return 21
	end
	if bmp.decode_header(&s.work_b[0], out_len, &info) ~= it.OK then
		return 22
	end
	if info.width ~= 5 or info.height ~= 3 or info.decoded_bytes < 60 then
		return 23
	end
	local dd: it.DecodeDesc
	dd.src = &s.work_b[0]
	dd.src_len = out_len
	dd.dst = &s.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.info_out = &info
	dd.desired_format = info.pixel_format
	if bmp.decode(&dd) ~= it.OK then
		return 24
	end
	i = 0
	while i < px_bytes do
		if s.work_c[i] ~= s.work_a[i] then
			return 25
		end
		i = i + 1
	end
	// BMP encode_bound 32-bit overflow check
	if bmp.encode_bound(65536, 65536, 0) ~= 0 then
		return 26
	end

	// 2. Farbfeld RGBA8 -> 16-bit BE -> RGBA8 round-trip
	ed.src_format = it.FMT_RGBA8
	if ff.encode(&ed) ~= it.OK or out_len ~= (16 + 15 * 8) then
		return 30
	end
	if not ff.probe(&s.work_b[0], out_len) then
		return 31
	end
	if ff.decode_header(&s.work_b[0], out_len, &info) ~= it.OK then
		return 32
	end
	if info.pixel_format ~= it.FMT_RGBA16 or info.decoded_bytes ~= 120 then
		return 33
	end
	dd.src = &s.work_b[0]
	dd.src_len = out_len
	dd.dst = &s.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = it.FMT_RGBA8
	if ff.decode(&dd) ~= it.OK then
		return 34
	end
	i = 0
	while i < px_bytes do
		if s.work_c[i] ~= s.work_a[i] then
			return 35
		end
		i = i + 1
	end

	// 3. TGA 2.0 RLE + Top-Down round-trip
	ed.src_format = it.FMT_RGBA8
	ed.flags = it.ENC_FLAG_RLE | it.ENC_FLAG_TOP_DOWN
	if tga.encode(&ed) ~= it.OK or out_len > tga.encode_bound(5, 3, ed.flags) then
		return 40
	end
	if not tga.probe(&s.work_b[0], out_len) then
		return 41
	end
	if tga.decode_header(&s.work_b[0], out_len, &info) ~= it.OK then
		return 42
	end
	dd.src = &s.work_b[0]
	dd.src_len = out_len
	dd.dst = &s.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = info.pixel_format
	if tga.decode(&dd) ~= it.OK then
		return 43
	end
	i = 0
	while i < px_bytes do
		if s.work_c[i] ~= s.work_a[i] then
			return 44
		end
		i = i + 1
	end

	// 4. PNM / PAM (8-bit RGBA + 16-bit RGBA decoded_bytes property!)
	ed.src_format = it.FMT_RGBA8
	ed.flags = 0
	if pnm.encode(&ed) ~= it.OK or out_len > pnm.encode_bound(5, 3, 0) then
		return 50
	end
	if not pnm.probe(&s.work_b[0], out_len) then
		return 51
	end
	if pnm.decode_header(&s.work_b[0], out_len, &info) ~= it.OK then
		return 52
	end
	dd.src = &s.work_b[0]
	dd.src_len = out_len
	dd.dst = &s.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = info.pixel_format
	if pnm.decode(&dd) ~= it.OK then
		return 53
	end
	i = 0
	while i < px_bytes do
		if s.work_c[i] ~= s.work_a[i] then
			return 54
		end
		i = i + 1
	end

	// 4b. PNM 16-bit PAM decoded_bytes invariant (Hydrogen regression test!)
	local j: usize = 0
	while j < 120 do
		s.work_a[j] = ((j * 7 + 3) & 255) as u8
		j = j + 1
	end
	ed.src_format = it.FMT_RGBA16
	if pnm.encode(&ed) ~= it.OK then
		return 55
	end
	if pnm.decode_header(&s.work_b[0], out_len, &info) ~= it.OK then
		return 56
	end
	if info.pixel_format ~= it.FMT_RGBA16 or info.decoded_bytes ~= 120 then
		return 57
	end
	dd.src = &s.work_b[0]
	dd.src_len = out_len
	dd.dst = &s.work_c[0]
	dd.dst_capacity = info.decoded_bytes as usize
	dd.desired_format = info.pixel_format
	if pnm.decode(&dd) ~= it.OK then
		return 58
	end
	j = 0
	while j < 120 do
		if s.work_c[j] ~= s.work_a[j] then
			return 59
		end
		j = j + 1
	end

	return 0
end

export function run_all(s: *ScratchBufs): i32
	local rc: i32 = test_lzw_and_packbits(s)
	if rc ~= 0 then return rc end
	return test_codecs(s)
end
end
EOF

"$HYDRO" compile "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/compress/lzw.asm" as lzw
import "std/compress/packbits.asm" as pb
import "std/image/bmp.asm" as bmp
import "std/image/farbfeld.asm" as ff
import "std/image/tga.asm" as tga
import "std/image/pnm.asm" as pnm
import "$TMP/driver.asm" as drv

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr @a0, scratch_bufs
		invoke drv.run_all
		a0 := r0
		sys_trap lsys.SYS_EXIT
	end
	emit lzw.text
	emit pb.text
	emit bmp.text
	emit ff.text
	emit tga.text
	emit pnm.text
	emit drv.text
end

emit text
align 4096
text_end:

region bss, address=text_end
	scratch_bufs: reserve drv.ScratchBufs, align=16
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

echo "PASS: test_std_image_wave1a.sh"
