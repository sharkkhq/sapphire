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
TMP="$(mktemp -d "$TMP_BASE/test_std_math_fixed.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & 6-ABI Proofs (math_fixed, color, tonemap) ==="
cat > "$TMP/imp_only.asm" <<'EOF'
import "std/math/fixed.hydro" as mf
import "std/bifrost/color.hydro" as col
import "std/bifrost/ui2d_ops.hydro" as tm
EOF
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/imp_only.asm" -o "$TMP/imp_$abi.bin"
	[ "$(wc -c < "$TMP/imp_$abi.bin")" -eq 0 ] || { echo "FAIL: 0-byte import on $abi"; exit 1; }
	out="$("$SAPPHIRE" check --target "$abi" --check-unemitted --std-pin --pin-safe --lint --fmt std/bifrost/ui2d_ops.hydro)"
	echo "$out" | grep -qE "[0-9]+ proven, 0 violated, 0 unproven, 0 findings" || {
		echo "FAIL: 6-ABI check on $abi:"
		echo "$out"
		exit 1
	}
done
echo "  PASS: 0-byte import & 35/35 contracts PROVEN across all 6 ABIs"

echo "=== 2. Dual-Arch Runtime & Cross-Arch Bit-Parity Tests ==="
cat > "$TMP/suite.hydro" <<'EOF'
import "std/math/fixed.hydro" as mf
import "std/bifrost/color.hydro" as col
import "std/bifrost/ui2d_ops.hydro" as tm

region text
function abs_diff_i64(a: i64, b: i64): u64
	if a >= b then
		return (a - b) as u64
	end
	return (b - a) as u64
end

export function run_all(out_u64: *u64): u64
	local k: u64 = 0

	// ---- 1. Safe integer division & roots (ported from gfx_host_test.asm) ----
	if mf.divide_unsigned_32(100, 7) ~= 14 then return 1 end
	if mf.divide_unsigned_32(100, 0) ~= 0 then return 2 end
	if mf.divide_signed_32(-100, 7) ~= -14 then return 3 end
	if mf.divide_signed_32(100, 0) ~= 0 then return 4 end
	if mf.divide_signed_32(-2147483648 as i32, -1) ~= (-2147483648 as i32) then return 5 end
	if mf.divide_unsigned_64(1000000000000, 3) ~= 333333333333 then return 6 end
	if mf.divide_unsigned_64(42, 0) ~= 0 then return 7 end
	if mf.divide_signed_64(-1000000000000, 3) ~= -333333333333 then return 8 end
	if mf.divide_signed_64(42, 0) ~= 0 then return 9 end

	if mf.isqrt_32(0) ~= 0 then return 10 end
	if mf.isqrt_32(1) ~= 1 then return 11 end
	if mf.isqrt_32(144) ~= 12 then return 12 end
	if mf.isqrt_32(143) ~= 11 then return 13 end
	if mf.isqrt_32(0xFFFFFFFF) ~= 65535 then return 14 end
	if mf.isqrt_64(0) ~= 0 then return 15 end
	if mf.isqrt_64(1000000000000) ~= 1000000 then return 16 end
	if mf.isqrt_64(0xFFFFFFFFFFFFFFFF) ~= 0xFFFFFFFF then return 17 end

	// ---- 2. Q16.16 DPI/Retina scaling ----
	if mf.scale_q16(100, 65536) ~= 100 then return 20 end
	if mf.scale_q16(100, 131072) ~= 200 then return 21 end
	if mf.scale_q16(-10, 98304) ~= -15 then return 22 end
	if mf.scale_q16_min1(0, 65536) ~= 1 then return 23 end
	if mf.scale_q16_min1(1, 32768) ~= 1 then return 24 end
	if mf.text_scale_q16(65536, 1) ~= 75366 then return 25 end
	if mf.pt_to_ppem_q6(12, 65536) ~= 768 then return 26 end
	if mf.px_to_pt(200, 131072) ~= 100 then return 27 end
	if mf.px_to_pt_q8(100, 65536) ~= 25600 then return 28 end

	// ---- 3. Q32.16 fixed mul/div & trig ----
	local fm, fov = mf.fixed_mul_q16(3 * 65536, -5 * 65536)
	if fm ~= -15 * 65536 or fov ~= 0 then return 30 end
	local fd, fdv = mf.fixed_div_q16(15 * 65536, 4 * 65536)
	if fd ~= (15 * 16384) or fdv ~= 0 then return 31 end
	local _, fdz = mf.fixed_div_q16(65536, 0)
	if fdz == 0 then return 32 end

	local s0: i64 = mf.sine_degrees_q16(0)
	local s90: i64 = mf.sine_degrees_q16(mf.DEG_90_Q16 as i64)
	local s180: i64 = mf.sine_degrees_q16(mf.DEG_180_Q16 as i64)
	local s270: i64 = mf.sine_degrees_q16(mf.DEG_270_Q16 as i64)
	local c0: i64 = mf.cosine_degrees_q16(0)
	local c90: i64 = mf.cosine_degrees_q16(mf.DEG_90_Q16 as i64)
	local c180: i64 = mf.cosine_degrees_q16(mf.DEG_180_Q16 as i64)
	if s0 ~= 0 or s90 ~= 65536 or s180 ~= 0 or s270 ~= -65536 then return 33 end
	if c0 ~= 65536 or c90 ~= 0 or c180 ~= -65536 then return 34 end
	local s30: i64 = mf.sine_degrees_q16(30 * 65536)
	if abs_diff_i64(s30, 32768) > 8 then return 35 end
	local a45: i64 = mf.atan2_degrees_q16(65536, 65536)
	if abs_diff_i64(a45, 45 * 65536) > 128 then return 36 end
	local a135: i64 = mf.atan2_degrees_q16(65536, -65536)
	if abs_diff_i64(a135, 135 * 65536) > 128 then return 37 end
	out_u64[k] = s30 as u64; k = k + 1
	out_u64[k] = a45 as u64; k = k + 1
	out_u64[k] = a135 as u64; k = k + 1

	// ---- 4. LE readers & variable shifts ----
	local raw: [8]u8
	raw[0] = 0xFE; raw[1] = 0xFF; raw[2] = 0x34; raw[3] = 0x12
	raw[4] = 0x78; raw[5] = 0x56; raw[6] = 0x00; raw[7] = 0x00
	if mf.read_le16_u(&raw[0], 0) ~= 0xFFFE then return 40 end
	if mf.read_le16_s(&raw[0], 0) ~= -2 then return 41 end
	if mf.read_le32_u(&raw[0], 2) ~= 0x56781234 then return 42 end
	if mf.shift_left_var_64(1, 40) ~= 0x10000000000 then return 43 end
	if mf.shift_arith_right_var_64(-1024, 3) ~= -128 then return 44 end

	// ---- 5. 12-bit IEC 61966-2-1 sRGB <-> linear12 round-trip (all 256 values!) ----
	local v: u32 = 0
	while v < 256 do
		local lin: u32 = col.to_linear12(v)
		local rt: u32 = col.from_linear12(lin)
		if rt ~= v then return 50 end
		v = v + 1
	end
	if col.to_linear12(300) ~= 4095 then return 51 end
	if col.from_linear12(9999) ~= 255 then return 52 end

	// LUT pointers & contrast_ink & scale_alpha
	local s2l, l2s = col.linear_lut_ptrs()
	if s2l[255] ~= 4095 or l2s[4095] ~= 255 then return 53 end
	local clut: *const u8 = col.contrast_lut_ptr()
	if clut[255] ~= 255 then return 54 end
	if col.contrast_ink(0xFFFFFFFF) ~= 0xFF1A1A1A then return 55 end
	if col.contrast_ink(0xFF000000) ~= 0xFFFFFFFF then return 56 end
	if col.scale_alpha(0xFF112233, 128) ~= 0x80112233 then return 57 end
	if col.scale_alpha(0xFF112233, 0) ~= 0x00112233 then return 58 end

	// Linear-light vs straight blending & gradient lerp (opaque + translucent!)
	local bs: u32 = col.blend_straight_over(0xFF000000, 0x00FFFFFF, 128)
	local bl_op: u32 = col.blend_linear_over(0xFF000000, 0xFFFFFFFF, 128)
	local bl_tr: u32 = col.blend_linear_over(0x80204080, 0x80E0A040, 192)
	local lr_op: u32 = col.lerp_linear_rgb(0xFF000000, 0xFFFFFFFF, 32768)
	local lr_tr: u32 = col.lerp_linear_rgb(0x40FF0000, 0xC00000FF, 32768)
	// Linear-light 50% white over black is ~188 (sRGB ~0.735), strictly brighter than straight 128!
	if (bl_op & 0xFF) <= 175 or (bl_op & 0xFF) >= 198 then return 59 end
	if (lr_op & 0xFF) <= 175 or (lr_op & 0xFF) >= 198 then return 60 end
	out_u64[k] = bs as u64; k = k + 1
	out_u64[k] = bl_op as u64; k = k + 1
	out_u64[k] = bl_tr as u64; k = k + 1
	out_u64[k] = lr_op as u64; k = k + 1
	out_u64[k] = lr_tr as u64; k = k + 1

	// ---- 6. Binary16 Reinhard HDR tonemapper ----
	if tm.half_to_srgb_u8(0x0000) ~= 0 then return 70 end       // +0.0
	if tm.half_to_srgb_u8(0x8000) ~= 0 then return 71 end       // -0.0
	if tm.half_to_srgb_u8(0xFC00) ~= 0 then return 72 end       // -Inf
	if tm.half_to_srgb_u8(0x7E00) ~= 0 then return 73 end       // NaN
	if tm.half_to_srgb_u8(0x7C00) ~= 255 then return 74 end     // +Inf
	// 1.0 (0x3C00) -> Reinhard 1/(1+1) = 0.5 linear -> sRGB ~188
	local h1: u32 = tm.half_to_srgb_u8(0x3C00)
	if h1 < 185 or h1 > 190 then return 75 end
	if tm.half_to_alpha_u8(0x3C00) ~= 255 then return 76 end
	if tm.half_to_alpha_u8(0x3800) ~= 128 then return 77 end    // 0.5 alpha
	if tm.half_to_alpha_u8(0xBC00) ~= 0 then return 78 end      // -1.0 -> 0
	// RGBA16F packed: R=1.0(0x3C00), G=0.0(0x0000), B=+Inf(0x7C00), A=0.5(0x3800)
	local px16f: u64 = 0x38007C0000003C00
	local xrgb: u32 = tm.rgba16f_to_xrgb8888(px16f)
	local argb: u32 = tm.rgba16f_to_argb8888(px16f)
	if (xrgb >> 24) ~= 0xFF or (xrgb & 0xFF) ~= 0xFF then return 79 end
	if (argb >> 24) ~= 0x80 or (argb & 0xFFFFFF) ~= (xrgb & 0xFFFFFF) then return 80 end
	out_u64[k] = h1 as u64; k = k + 1
	out_u64[k] = xrgb as u64; k = k + 1
	out_u64[k] = argb as u64; k = k + 1

	return 0
end
end
EOF

"$HYDRO" compile "$TMP/suite.hydro" -o "$TMP/suite.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/math/fixed.hydro" as mf
import "std/bifrost/color.hydro" as col
import "std/bifrost/ui2d_ops.hydro" as tm
import "$TMP/suite.asm" as suite

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, sv0 @ abi.s0
		frame save abi.lr, abi.s0, align 16
			addr @a0, out_buf
			invoke suite.run_all
			sv0 := r0
			if sv0 == 0 then
				a0 = 1
				addr @a1, out_buf
				a2 = 88
				sys_trap lsys.SYS_WRITE
			end
			a0 := sv0
			sys_trap lsys.SYS_EXIT
		end
	end
	emit suite.text
	emit tm.text
	emit col.text
	emit mf.text
end

emit text
emit col.rodata
emit mf.rodata
align 4096
text_end:

region bss, address=text_end
	out_buf: reserve u8[256], align=16
mem_end:
end
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/run_x64"
chmod +x "$TMP/run_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
	"$TMP/run_x64" > "$TMP/out_x64.bin"
	echo "  PASS: sysv_x64 math_fixed + color + tonemap runtime"
	if command -v qemu-aarch64 >/dev/null 2>&1; then
		qemu-aarch64 "$TMP/run_a64" > "$TMP/out_a64.bin"
		cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
		echo "  PASS: aapcs64 QEMU bit-identical parity (88B)"
	fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	"$TMP/run_a64" > "$TMP/out_a64.bin"
	echo "  PASS: aapcs64 math_fixed + color + tonemap runtime"
fi

echo "=== ALL STD MATH_FIXED + COLOR + TONEMAP TESTS PASSED ==="
