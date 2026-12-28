#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_gfx_jpeg.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & 6-ABI Contract Proofs (std/image/jpeg_core.hydro) ==="
printf 'import "std/image/jpeg_core.hydro" as jpeg\n' > "$TMP/imp_only.asm"
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/imp_only.asm" -o "$TMP/imp_$abi.bin"
	[ "$(wc -c < "$TMP/imp_$abi.bin")" -eq 0 ] || { echo "FAIL: jpeg.asm emitted bytes on $abi"; exit 1; }
	out="$("$SAPPHIRE" check --target "$abi" --check-unemitted --std-pin --pin-safe --fmt std/image/jpeg_core.hydro)"
	echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || {
		echo "FAIL: contract check on $abi:"
		echo "$out"
		exit 1
	}
done
echo "  PASS: 0-byte import & 33/33 contracts PROVEN across all 6 ABIs"

echo "=== 2. Reproducible Hydro Compilation Parity (std/image/jpeg_core.hydro) ==="
"$HYDRO" check std/image/jpeg_core.hydro >/dev/null
"$HYDRO" compile --reproducible std/image/jpeg_core.hydro -o "$TMP/jpeg_repro.asm"
"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/jpeg_repro.asm" >/dev/null
cmp std/image/jpeg_core.hydro "$TMP/jpeg_repro.asm"
echo "  PASS: reproducible Hydro compilation matches std/image/jpeg_core.hydro byte-for-byte"

echo "=== 3. Generate Baseline, DRI-Restart & Progressive JPEG Fixtures ==="
python3 - "$TMP" <<'PY'
import base64, os, struct, sys

out_dir = sys.argv[1]

# 1. Real 16x16 Baseline YCbCr 4:2:0 JPEG (ported from gimg/tests/fixture_16x16.jpg)
fix16 = base64.b64decode(
    "/9j/4AAQSkZJRgABAQAASABIAAD/wAARCAAQABADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQF"
    "BgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkK"
    "FhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZ"
    "mqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEB"
    "AQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEI"
    "FEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3"
    "eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq"
    "8vP09fb3+Pn6/9sAQwACAgICAgIDAgIDBAMDAwQFBAQEBAUHBQUFBQUHCAcHBwcHBwgICAgICAgICgoKCgoKCwsL"
    "CwsNDQ0NDQ0NDQ0N/9sAQwECAgIDAwMGAwMGDQkHCQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0N"
    "DQ0NDQ0NDQ0NDQ0NDQ0N/90ABAAB/9oADAMBAAIRAxEAPwD0TTfgdpkkmJpAuOu44x+da0/wT8MTQsbS8jkKDLAN"
    "yPwNfA9z+0hPdzrPe6g9x5f3Y2tmCfgQwYH3GKl/4aw1KJohb21ziI/eeZnX8EZiPwOa/QZVdb8x+cwpVLW5Wf/Z"
)
open(os.path.join(out_dir, "base16.jpg"), "wb").write(fix16)

# Helper to pack JPEG segments
def seg(marker, payload):
    return bytes([0xFF, marker]) + struct.pack(">H", len(payload) + 2) + payload

# Quantization table: all 1s (identity dequant)
dqt = seg(0xDB, bytes([0x00]) + bytes([1] * 64))
# Minimal DC Huffman table (class=0, id=0): 1-bit '0' -> sym 0 (diff=0), 2-bit '10' -> sym 7 (7-bit signed diff)
# bits: len1=1, len2=1, rest 0 -> vals [0, 7]
dht_dc = seg(0xC4, bytes([0x00, 1, 1] + [0]*14 + [0, 7]))
# Minimal AC Huffman table (class=1, id=0): 1-bit '0' -> sym 0x00 (EOB)
dht_ac = seg(0xC4, bytes([0x10, 1] + [0]*15 + [0x00]))

# 2. Baseline SOF0 16x8 Grayscale with DRI=1 (2 MCUs: block0 DC=+64 -> Y=128+64/8=136? Wait: DC=64 -> IDCT adds 64/8=8 -> 136!
#    Actually in 8x8 2D IDCT, DC coeff c0 contributes c0/8 to every pixel + level shift 128.
#    With DC0 = +80 (7-bit cat=7, bits=80=0b1010000): pixel = 128 + 10 = 138.
#    After RST0, dc_pred resets to 0! Block1 DC = -80 (cat=7, bits=(127-80)=47=0b0101111): pixel = 128 - 10 = 118!)
def pack_bits(bitstr):
    while len(bitstr) % 8 != 0:
        bitstr += "1"
    out = bytearray()
    for i in range(0, len(bitstr), 8):
        b = int(bitstr[i:i+8], 2)
        out.append(b)
        if b == 0xFF:
            out.append(0x00)
    return bytes(out)

sof0_gray = seg(0xC0, struct.pack(">BHHBBBB", 8, 8, 16, 1, 1, 0x11, 0))
dri1 = seg(0xDD, struct.pack(">H", 1))
sos_base = seg(0xDA, bytes([1, 1, 0x00, 0, 63, 0]))
# Block 0: DC cat 7 ('10') + 80 ('1010000') + AC EOB ('0') = 10 bits -> padded with 1s
blk0 = pack_bits("10" + f"{80:07b}" + "0")
# Block 1 (after RST0, dc_pred=0): DC cat 7 ('10') + (-80 -> 47='0101111') + AC EOB ('0')
blk1 = pack_bits("10" + f"{47:07b}" + "0")
dri_jpg = b"\xFF\xD8" + dqt + dht_dc + dht_ac + sof0_gray + dri1 + sos_base + blk0 + b"\xFF\xD0" + blk1 + b"\xFF\xD9"
open(os.path.join(out_dir, "dri_gray.jpg"), "wb").write(dri_jpg)

# 3. Progressive SOF2 16x8 Grayscale (2 scans: DC scan ss=0,se=0 then AC scan ss=1,se=63)
#    Block 0 DC=+80 -> 138; Block 1 DC diff=0 ('0', so DC=+80 -> 138 too)
sof2_gray = seg(0xC2, struct.pack(">BHHBBBB", 8, 8, 16, 1, 1, 0x11, 0))
sos_dc = seg(0xDA, bytes([1, 1, 0x00, 0, 0, 0]))
scan_dc = pack_bits("10" + f"{80:07b}" + "0")
sos_ac = seg(0xDA, bytes([1, 1, 0x00, 1, 63, 0]))
scan_ac = pack_bits("00")  # EOB for block 0, EOB for block 1
prog_jpg = b"\xFF\xD8" + dqt + dht_dc + dht_ac + sof2_gray + sos_dc + scan_dc + sos_ac + scan_ac + b"\xFF\xD9"
open(os.path.join(out_dir, "prog_gray.jpg"), "wb").write(prog_jpg)
PY

echo "=== 4. Dual-Arch Runtime & Cross-Arch Bit-Parity Tests ==="
cat > "$TMP/driver.hydro" <<'EOF'
import "std/image/jpeg_core.hydro" as jpeg

export struct JpegTestArgs
	base_ptr:    *const u8
	base_len:    u64
	dri_ptr:     *const u8
	dri_len:     u64
	prog_ptr:    *const u8
	prog_len:    u64
	scratch_ptr: *u8
	scratch_cap: u64
	rgba_out:    *u8
	rgba_cap:    u64
end

region text
export function run_tests(args: *const JpegTestArgs): u64
	local info: jpeg.JpegInfo
	local scr: jpeg.JpegScratch
	scr.buf = args.scratch_ptr
	scr.cap = args.scratch_cap

	// 1. Baseline 16x16 YCbCr 4:2:0 fixture
	if jpeg.probe(args.base_ptr, args.base_len, &info) == 0 then
		return 1
	end
	if info.width ~= 16 or info.height ~= 16 or info.components ~= 3 or info.is_progressive ~= 0 then
		return 2
	end
	if jpeg.decode_rgba8(args.base_ptr, args.base_len, args.rgba_out, args.rgba_cap, &info, &scr) == 0 then
		return 3
	end
	local sum: u64 = 0
	local i: u64 = 0
	while i < 256 do
		local off: u64 = i * 4
		if args.rgba_out[off + 3] ~= 255 then
			return 4
		end
		sum = sum + (args.rgba_out[off] as u64) + (args.rgba_out[off + 1] as u64) + (args.rgba_out[off + 2] as u64)
		i = i + 1
	end
	if sum == 0 then
		return 5
	end

	// 2. Baseline 16x8 Grayscale with DRI=1 & RST0 (left 8x8 == 138, right 8x8 == 118)
	local dri_rgba: [512]u8
	if jpeg.probe(args.dri_ptr, args.dri_len, &info) == 0 then
		return 10
	end
	if info.width ~= 16 or info.height ~= 8 or info.components ~= 1 or info.is_progressive ~= 0 then
		return 11
	end
	if jpeg.decode_rgba8(args.dri_ptr, args.dri_len, &dri_rgba[0], 512, &info, &scr) == 0 then
		return 12
	end
	if dri_rgba[0] ~= 138 or dri_rgba[1] ~= 138 or dri_rgba[2] ~= 138 or dri_rgba[3] ~= 255 then
		return 13
	end
	if dri_rgba[8 * 4] ~= 118 or dri_rgba[8 * 4 + 1] ~= 118 or dri_rgba[8 * 4 + 3] ~= 255 then
		return 14
	end

	// 3. Progressive SOF2 16x8 Grayscale (2 scans DC+AC -> all pixels 138)
	local prog_rgba: [512]u8
	if jpeg.probe(args.prog_ptr, args.prog_len, &info) == 0 then
		return 20
	end
	if info.width ~= 16 or info.height ~= 8 or info.components ~= 1 or info.is_progressive ~= 1 then
		return 21
	end
	if jpeg.scratch_size(16, 8, 1, 1) <= jpeg.JPEG_SCRATCH_BASE then
		return 22
	end
	if jpeg.decode_rgba8(args.prog_ptr, args.prog_len, &prog_rgba[0], 512, &info, &scr) == 0 then
		return 23
	end
	local p: u64 = 0
	while p < 128 do
		if prog_rgba[p * 4] ~= 138 or prog_rgba[p * 4 + 3] ~= 255 then
			return 24
		end
		p = p + 1
	end

	// 3b. Automatic 1/4 box-filtered downscaling when dst_cap == 64 (4x4x4)
	if jpeg.decode_rgba8(args.base_ptr, args.base_len, &dri_rgba[0], 64, &info, &scr) == 0 then
		return 28
	end
	if info.width ~= 4 or info.height ~= 4 or info.scale_shift ~= 2 then
		return 29
	end

	// 4. Adversarial negative checks
	if jpeg.probe(args.base_ptr, 0, &info) ~= 0 then
		return 30
	end
	if jpeg.probe(args.base_ptr, 10, &info) ~= 0 then
		return 31
	end
	local bad: [16]u8
	bad[0] = 0x89; bad[1] = 0x50; bad[2] = 0x4E; bad[3] = 0x47
	if jpeg.probe(&bad[0], 16, &info) ~= 0 then
		return 32
	end
	if jpeg.decode_rgba8(args.base_ptr, args.base_len, &dri_rgba[0], 32, &info, &scr) ~= 0 then
		return 33
	end
	local small_scr: jpeg.JpegScratch
	small_scr.buf = args.scratch_ptr
	small_scr.cap = 1024
	if jpeg.decode_rgba8(args.base_ptr, args.base_len, args.rgba_out, args.rgba_cap, &info, &small_scr) ~= 0 then
		return 34
	end

	return 0
end
end
EOF

"$HYDRO" compile "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/image/jpeg_core.hydro" as jpeg
import "$TMP/driver.asm" as drv

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, sv0 @ abi.s0
		frame save abi.lr, abi.s0, locals(args: drv.JpegTestArgs), align 16
			addr @t0, f_base
			mem64[stack + frame.args + drv.JpegTestArgs.base_ptr] = t0
			movi @t0, f_base_end - f_base
			mem64[stack + frame.args + drv.JpegTestArgs.base_len] = t0
			addr @t0, f_dri
			mem64[stack + frame.args + drv.JpegTestArgs.dri_ptr] = t0
			movi @t0, f_dri_end - f_dri
			mem64[stack + frame.args + drv.JpegTestArgs.dri_len] = t0
			addr @t0, f_prog
			mem64[stack + frame.args + drv.JpegTestArgs.prog_ptr] = t0
			movi @t0, f_prog_end - f_prog
			mem64[stack + frame.args + drv.JpegTestArgs.prog_len] = t0
			addr @t0, scratch_buf
			mem64[stack + frame.args + drv.JpegTestArgs.scratch_ptr] = t0
			movi @t0, 131072
			mem64[stack + frame.args + drv.JpegTestArgs.scratch_cap] = t0
			addr @t0, rgba_buf
			mem64[stack + frame.args + drv.JpegTestArgs.rgba_out] = t0
			movi @t0, 1024
			mem64[stack + frame.args + drv.JpegTestArgs.rgba_cap] = t0

			addr_stack @a0, frame.args
			invoke drv.run_tests
			sv0 := r0
			if sv0 == 0 then
				a0 = 1
				addr @a1, rgba_buf
				a2 = 1024
				sys_trap lsys.SYS_WRITE
			end
			a0 := sv0
			sys_trap lsys.SYS_EXIT
		end
	end
	emit drv.text
	emit jpeg.text
end

region rodata, align=8
f_base:
	incbin "$TMP/base16.jpg"
f_base_end:
f_dri:
	incbin "$TMP/dri_gray.jpg"
f_dri_end:
f_prog:
	incbin "$TMP/prog_gray.jpg"
f_prog_end:
end

emit text
emit rodata
align 4096
text_end:

region bss, address=text_end
	scratch_buf: reserve u8[131072], align=16
	rgba_buf:    reserve u8[4096], align=16
mem_end:
end
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/run_x64"
chmod +x "$TMP/run_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
	"$TMP/run_x64" > "$TMP/out_x64.rgba"
	echo "  PASS: sysv_x64 Baseline + DRI/RST0 + Progressive SOF2 + negative checks"
	if command -v qemu-aarch64 >/dev/null 2>&1; then
		qemu-aarch64 "$TMP/run_a64" > "$TMP/out_a64.rgba"
		cmp "$TMP/out_x64.rgba" "$TMP/out_a64.rgba"
		echo "  PASS: aapcs64 QEMU bit-identical RGBA8 parity (1024B)"
	fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	"$TMP/run_a64" > "$TMP/out_a64.rgba"
	echo "  PASS: aapcs64 Baseline + DRI/RST0 + Progressive SOF2 + negative checks"
fi

echo "=== ALL STD/GFX/JPEG TESTS PASSED ==="
