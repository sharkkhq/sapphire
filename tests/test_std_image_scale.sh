#!/usr/bin/env bash
# tests/test_std_image_scale.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/image/scale
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_image_scale.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"

echo "=== 1. Zero-Byte Import Guarantee (6 ABIs) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/image/scale.hydro" as scale
EOF
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$abi" "$TMP/imp.asm" -o "$TMP/imp_${abi}.bin"
	sz="$(wc -c < "$TMP/imp_${abi}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/image/scale.hydro emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on all 6 ABIs."

echo "=== 2. Layer 1 Freestanding Check (zero OS imports/syscalls/hidden allocation) ==="
for f in std/image/scale.hydro std/image/scale.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall/svc/sys_trap"
		exit 1
	fi
	if sed 's|//.*||' "$ROOT/$f" | grep -qE 'std/(os|abi/linux)|vm\.alloc|alloc_rw|sys/watch'; then
		echo "FAIL: $f contains OS import or hidden allocation"
		exit 1
	fi
done
if grep -qE '^\s*import\s' "$ROOT/std/image/scale.hydro"; then
	echo "FAIL: std/image/scale.hydro has imports (expected standalone Layer 1)"
	exit 1
fi
echo "PASS: std/image/scale is freestanding Layer 1."

echo "=== 3. 6-ABI Contract / Pin-Safe / Lint / Fmt Proofs ==="
OUT="$("$KY" check --target "$ALL6" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/image/scale.hydro")"
CLEAN="$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)"
if [ "$CLEAN" -ne 6 ]; then
	echo "$OUT"
	echo "FAIL: scale.asm clean summaries=$CLEAN/6"
	exit 1
fi
echo "PASS: std/image/scale.hydro proven with 0 findings on all 6 ABIs."

echo "=== 4. Reproducible Hydro Source Parity ==="
"$HYDRO" check -t portable std/image/scale.hydro >/dev/null
"$HYDRO" compile -t portable --reproducible std/image/scale.hydro -o "$TMP/repro.asm"
compare_hydro_assembly "$KY" std/image/scale.hydro "$TMP/repro.asm"
echo "PASS: scale.hydro -> scale.asm reproducible."

echo "=== 5. Dual-Arch Runtime Tests ==="
cat > "$TMP/scale_rt.hydro" <<'EOF'
import "std/image/scale.hydro" as scale

region text

function _f32_from_bits(bits: u32): f32
	local tmp: u32 = bits
	local p: *const f32 = (&tmp) as *const f32
	return p.*
end

function _f64_abs(x: f64): f64
	if x < 0.0 then
		return -x
	end
	return x
end

function _buf_off(b: *u8, off: u64): *u8
	return ((b as u64) + off) as *u8
end

function _bytes_eq(a: *const u8, b: *const u8, n: u64): bool
	local i: u64 = 0
	while i < n do
		local pa: *const u8 = ((a as u64) + i) as *const u8
		local pb: *const u8 = ((b as u64) + i) as *const u8
		if pa.* ~= pb.* then
			return false
		end
		i += 1
	end
	return true
end

function _fill_rgba(dst: *u8, w: u32, h: u32, stride: u32)
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local off: u64 = (y as u64) * (stride as u64) + (x as u64) * 4
			local p: *u8 = ((dst as u64) + off) as *u8
			p[0] = ((x * 17 + y * 29 + 3) & 255) as u8
			p[1] = ((x * 7 + y * 31 + 41) & 255) as u8
			p[2] = ((x * 23 + y * 5 + 91) & 255) as u8
			p[3] = ((x * 13 + y * 19 + 7) & 255) as u8
			x += 1
		end
		y += 1
	end
end

function _fill_f32_rgb(dst: *f32, w: u32, h: u32, stride_bytes: u32)
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local off: u64 = (y as u64) * (stride_bytes as u64) + (x as u64) * 12
			local p: *f32 = ((dst as u64) + off) as *f32
			local base: u32 = y * 13 + x * 5
			p[0] = (base as f32) * 0.5
			p[1] = ((base + 7) as f32) * 0.25
			p[2] = ((base + 3) as f32) * 0.75
			x += 1
		end
		y += 1
	end
end

function _ref_box_rgba(src: *const u8, src_dims: u64, ss: u32, dst_dims: u64, ds: u32, dst: *u8)
	local sw: u32 = (src_dims & 0xFFFFFFFF) as u32
	local sh: u32 = (src_dims >> 32) as u32
	local dw: u32 = (dst_dims & 0xFFFFFFFF) as u32
	local dh: u32 = (dst_dims >> 32) as u32
	local kx: u64 = (sw / dw) as u64
	local ky: u64 = (sh / dh) as u64
	local area: u64 = kx * ky
	local half: u64 = area / 2
	local y: u64 = 0
	while y < (dh as u64) do
		local x: u64 = 0
		while x < (dw as u64) do
			local sr: u64 = 0
			local sg: u64 = 0
			local sb: u64 = 0
			local sa: u64 = 0
			local dy: u64 = 0
			while dy < ky do
				local sy: u64 = y * ky + dy
				local dx: u64 = 0
				while dx < kx do
					local sx: u64 = x * kx + dx
					local off: u64 = sy * (ss as u64) + sx * 4
					local p: *const u8 = ((src as u64) + off) as *const u8
					sr += p[0] as u64
					sg += p[1] as u64
					sb += p[2] as u64
					sa += p[3] as u64
					dx += 1
				end
				dy += 1
			end
			local doff: u64 = y * (ds as u64) + x * 4
			local dp: *u8 = ((dst as u64) + doff) as *u8
			dp[0] = ((sr + half) / area) as u8
			dp[1] = ((sg + half) / area) as u8
			dp[2] = ((sb + half) / area) as u8
			dp[3] = ((sa + half) / area) as u8
			x += 1
		end
		y += 1
	end
end

function _ref_rat_rgba(src: *const u8, src_dims: u64, ss: u32, dst_dims: u64, ds: u32, dst: *u8)
	local sw: u32 = (src_dims & 0xFFFFFFFF) as u32
	local sh: u32 = (src_dims >> 32) as u32
	local dw: u32 = (dst_dims & 0xFFFFFFFF) as u32
	local dh: u32 = (dst_dims >> 32) as u32
	local denom: u64 = (sw as u64) * (sh as u64)
	local half: u64 = denom / 2
	local y: u64 = 0
	while y < (dh as u64) do
		local y_s: u64 = y * (sh as u64)
		local y_e: u64 = (y + 1) * (sh as u64)
		local sy0: u64 = y_s / (dh as u64)
		local sy1: u64 = (y_e - 1) / (dh as u64)
		local x: u64 = 0
		while x < (dw as u64) do
			local x_s: u64 = x * (sw as u64)
			local x_e: u64 = (x + 1) * (sw as u64)
			local sx0: u64 = x_s / (dw as u64)
			local sx1: u64 = (x_e - 1) / (dw as u64)
			local sr: u64 = 0
			local sg: u64 = 0
			local sb: u64 = 0
			local sa: u64 = 0
			local sy: u64 = sy0
			while sy <= sy1 do
				local oys: u64 = sy * (dh as u64)
				local oye: u64 = (sy + 1) * (dh as u64)
				local iys: u64 = y_s
				if oys > iys then iys = oys end
				local iye: u64 = y_e
				if oye < iye then iye = oye end
				local wy: u64 = iye - iys
				local sx: u64 = sx0
				while sx <= sx1 do
					local oxs: u64 = sx * (dw as u64)
					local oxe: u64 = (sx + 1) * (dw as u64)
					local ixs: u64 = x_s
					if oxs > ixs then ixs = oxs end
					local ixe: u64 = x_e
					if oxe < ixe then ixe = oxe end
					local wx: u64 = ixe - ixs
					local w: u64 = wx * wy
					local off: u64 = sy * (ss as u64) + sx * 4
					local p: *const u8 = ((src as u64) + off) as *const u8
					sr += (p[0] as u64) * w
					sg += (p[1] as u64) * w
					sb += (p[2] as u64) * w
					sa += (p[3] as u64) * w
					sx += 1
				end
				sy += 1
			end
			local doff: u64 = y * (ds as u64) + x * 4
			local dp: *u8 = ((dst as u64) + doff) as *u8
			dp[0] = ((sr + half) / denom) as u8
			dp[1] = ((sg + half) / denom) as u8
			dp[2] = ((sb + half) / denom) as u8
			dp[3] = ((sa + half) / denom) as u8
			x += 1
		end
		y += 1
	end
end

function _test_rgba(b: *u8): i64
	local src: *u8 = _buf_off(b, 0)
	local full: *u8 = _buf_off(b, 8192)
	local split: *u8 = _buf_off(b, 16384)
	local exp: *u8 = _buf_off(b, 24576)
	local small: *u8 = _buf_off(b, 28672)

	// Exact integer 2x2 box downscale (16x12 -> 12? no: 8x6)
	_fill_rgba(src, 16, 12, 64)
	local d: scale.ScaleDesc
	d.src = src
	d.dst = full
	d.src_w = 16
	d.src_h = 12
	d.src_stride = 0
	d.dst_w = 8
	d.dst_h = 6
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.downscale_box_rgba8(&d) ~= scale.OK then return 10 end
	_ref_box_rgba(src, (16 as u64) | ((12 as u64) << 32), 64, (8 as u64) | ((6 as u64) << 32), 32, exp)
	if not _bytes_eq(full, exp, 8 * 6 * 4) then return 11 end

	// Exact integer 4x4 box downscale (16x12 -> 4x3)
	d.dst = full
	d.dst_w = 4
	d.dst_h = 3
	d.dst_stride = 0
	if scale.downscale_box_rgba8(&d) ~= scale.OK then return 12 end
	_ref_box_rgba(src, (16 as u64) | ((12 as u64) << 32), 64, (4 as u64) | ((3 as u64) << 32), 16, exp)
	if not _bytes_eq(full, exp, 4 * 3 * 4) then return 13 end

	// Rational non-integer area box (5x3 -> 2x2)
	_fill_rgba(src, 5, 3, 20)
	d.src = src
	d.src_w = 5
	d.src_h = 3
	d.src_stride = 20
	d.dst = small
	d.dst_w = 2
	d.dst_h = 2
	d.dst_stride = 8
	if scale.downscale_box_rgba8(&d) ~= scale.OK then return 14 end
	_ref_rat_rgba(src, (5 as u64) | ((3 as u64) << 32), 20, (2 as u64) | ((2 as u64) << 32), 8, exp)
	if not _bytes_eq(small, exp, 2 * 2 * 4) then return 15 end

	// Bilinear upscale center alignment (2x1 -> 4x1 => [0,64,191,255])
	local p0: *u8 = src
	local p1: *u8 = _buf_off(src, 4)
	p0[0] = 0; p0[1] = 0; p0[2] = 0; p0[3] = 0
	p1[0] = 255; p1[1] = 255; p1[2] = 255; p1[3] = 255
	d.src = src
	d.src_w = 2
	d.src_h = 1
	d.src_stride = 8
	d.dst = small
	d.dst_w = 4
	d.dst_h = 1
	d.dst_stride = 16
	d.y0 = 0
	d.y1 = 0
	if scale.upscale_bilinear_rgba8(&d) ~= scale.OK then return 16 end
	local ev: [4]u8
	ev[0] = 0
	ev[1] = 64
	ev[2] = 191
	ev[3] = 255
	local eoff: u64 = 0
	while eoff < 4 do
		local ep: *u8 = _buf_off(small, eoff * 4)
		if ep[0] ~= ev[eoff as usize] or ep[1] ~= ev[eoff as usize] or ep[2] ~= ev[eoff as usize] or ep[3] ~= ev[eoff as usize] then return 17 end
		eoff += 1
	end

	// Strip-split bit-exact parity: downscale 16x12 -> 8x6
	_fill_rgba(src, 16, 12, 64)
	d.src = src
	d.src_w = 16
	d.src_h = 12
	d.src_stride = 0
	d.dst = full
	d.dst_w = 8
	d.dst_h = 6
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.downscale_box_rgba8(&d) ~= scale.OK then return 20 end
	d.dst = split
	d.y0 = 0
	d.y1 = 3
	if scale.downscale_box_rgba8(&d) ~= scale.OK then return 21 end
	d.y0 = 3
	d.y1 = 6
	if scale.downscale_box_rgba8(&d) ~= scale.OK then return 22 end
	if not _bytes_eq(full, split, 8 * 6 * 4) then return 23 end

	// Strip-split parity: upscale 16x12 -> 32x24
	d.src = src
	d.src_w = 16
	d.src_h = 12
	d.src_stride = 0
	d.dst = full
	d.dst_w = 32
	d.dst_h = 24
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.upscale_bilinear_rgba8(&d) ~= scale.OK then return 24 end
	d.dst = split
	d.y0 = 0
	d.y1 = 11
	if scale.upscale_bilinear_rgba8(&d) ~= scale.OK then return 25 end
	d.y0 = 11
	d.y1 = 24
	if scale.upscale_bilinear_rgba8(&d) ~= scale.OK then return 26 end
	if not _bytes_eq(full, split, 32 * 24 * 4) then return 27 end

	// resample_rgba8 dispatch: copy fast path with custom strides + padding preserved
	local cs: *u8 = _buf_off(b, 32768)
	local cd: *u8 = _buf_off(b, 33792)
	local i: u64 = 0
	while i < 1024 do
		local sp: *u8 = _buf_off(cs, i)
		local dp: *u8 = _buf_off(cd, i)
		sp.* = 0xAA
		dp.* = 0x55
		i += 1
	end
	local y: u64 = 0
	while y < 4 do
		local x: u64 = 0
		while x < 20 do
			local sp: *u8 = _buf_off(cs, y * 24 + x)
			sp.* = ((y * 23 + x * 7 + 5) & 255) as u8
			x += 1
		end
		y += 1
	end
	d.src = cs
	d.dst = cd
	d.src_w = 5
	d.src_h = 4
	d.src_stride = 24
	d.dst_w = 5
	d.dst_h = 4
	d.dst_stride = 28
	d.y0 = 0
	d.y1 = 0
	if scale.resample_rgba8(&d) ~= scale.OK then return 28 end
	y = 0
	while y < 4 do
		local x: u64 = 0
		while x < 20 do
			local sp: *const u8 = _buf_off(cs, y * 24 + x) as *const u8
			local dp: *const u8 = _buf_off(cd, y * 28 + x) as *const u8
			if sp.* ~= dp.* then return 29 end
			x += 1
		end
		if _buf_off(cd, y * 28 + 20).* ~= 0x55 then return 30 end
		y += 1
	end

	// resample dispatch box + bilinear
	_fill_rgba(src, 16, 12, 64)
	d.src = src
	d.src_w = 16
	d.src_h = 12
	d.src_stride = 0
	d.dst = full
	d.dst_w = 8
	d.dst_h = 6
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.resample_rgba8(&d) ~= scale.OK then return 31 end
	_ref_box_rgba(src, (16 as u64) | ((12 as u64) << 32), 64, (8 as u64) | ((6 as u64) << 32), 32, exp)
	if not _bytes_eq(full, exp, 8 * 6 * 4) then return 32 end

	// Negative / invalid / overflow rejection
	if scale.downscale_box_rgba8(nil) ~= scale.ERR_INVALID then return 40 end
	d.src = src
	d.dst = full
	d.src_w = 0
	d.src_h = 4
	d.src_stride = 0
	d.dst_w = 4
	d.dst_h = 4
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.downscale_box_rgba8(&d) ~= scale.ERR_INVALID then return 41 end
	d.src_w = 4
	d.src_h = 4
	d.dst_w = 8
	d.dst_h = 4
	if scale.downscale_box_rgba8(&d) ~= scale.ERR_INVALID then return 42 end
	d.dst_w = 4
	d.dst_h = 4
	d.y0 = 3
	d.y1 = 2
	if scale.downscale_box_rgba8(&d) ~= scale.ERR_INVALID then return 43 end
	d.y0 = 0
	d.y1 = 5
	if scale.downscale_box_rgba8(&d) ~= scale.ERR_INVALID then return 44 end
	d.y0 = 0
	d.y1 = 0
	d.src_stride = 8
	if scale.downscale_box_rgba8(&d) ~= scale.ERR_INVALID then return 45 end
	d.src_stride = 0
	d.src_w = 0x40000001
	d.src_h = 1
	d.dst_w = 1
	d.dst_h = 1
	if scale.downscale_box_rgba8(&d) ~= scale.ERR_OVERFLOW then return 46 end
	d.src_w = 0x3FFFFFFF
	d.src_h = 0x3FFFFFFF
	d.src_stride = 0
	d.dst_w = 1
	d.dst_h = 1
	if scale.downscale_box_rgba8(&d) ~= scale.ERR_OVERFLOW then return 47 end
	return 0
end

function _test_f32(b: *u8): i64
	local sf: *f32 = _buf_off(b, 40960) as *f32
	local full: *f32 = _buf_off(b, 57344) as *f32
	local split: *f32 = _buf_off(b, 73728) as *f32
	local small: *f32 = _buf_off(b, 90112) as *f32
	local sf_u: *u8 = _buf_off(b, 40960)
	local full_u: *u8 = _buf_off(b, 57344)
	local split_u: *u8 = _buf_off(b, 73728)

	// Exact 2x2 -> 1x1 average = (7,8,9)
	small[0] = 1.0; small[1] = 2.0; small[2] = 3.0
	small[3] = 5.0; small[4] = 6.0; small[5] = 7.0
	small[6] = 9.0; small[7] = 10.0; small[8] = 11.0
	small[9] = 13.0; small[10] = 14.0; small[11] = 15.0
	local d: scale.ScaleDesc
	d.src = small as *const u8
	d.dst = sf_u
	d.src_w = 2
	d.src_h = 2
	d.src_stride = 24
	d.dst_w = 1
	d.dst_h = 1
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.downscale_box_rgb_f32(&d) ~= scale.OK then return 50 end
	if sf[0] ~= 7.0 or sf[1] ~= 8.0 or sf[2] ~= 9.0 then return 51 end

	// Sanitization: NaN/Inf/negative -> 0
	local nan: f32 = _f32_from_bits(0x7FC00000)
	local pinf: f32 = _f32_from_bits(0x7F800000)
	small[0] = nan; small[1] = pinf; small[2] = -4.0
	small[3] = 2.0; small[4] = 4.0; small[5] = 6.0
	small[6] = 0.0; small[7] = 0.0; small[8] = 0.0
	small[9] = 2.0; small[10] = 4.0; small[11] = 6.0
	d.dst = sf_u
	if scale.downscale_box_rgb_f32(&d) ~= scale.OK then return 52 end
	if sf[0] ~= 1.0 or sf[1] ~= 2.0 or sf[2] ~= 3.0 then return 53 end

	// Rational 3x1 -> 2x1: [0,100,200] -> [100/3, 500/3]
	d.src_w = 3
	d.src_h = 1
	d.src_stride = 36
	d.dst_w = 2
	d.dst_h = 1
	d.dst_stride = 0
	d.src = small as *const u8
	small[0] = 0.0; small[1] = 0.0; small[2] = 0.0
	small[3] = 100.0; small[4] = 100.0; small[5] = 100.0
	small[6] = 200.0; small[7] = 200.0; small[8] = 200.0
	d.dst = sf_u
	if scale.downscale_box_rgb_f32(&d) ~= scale.OK then return 54 end
	if _f64_abs((sf[0] as f64) - (100.0 / 3.0)) > 1.0e-4 then return 55 end
	if _f64_abs((sf[3] as f64) - (500.0 / 3.0)) > 1.0e-4 then return 56 end

	// Bilinear upscale 2x1 [0,10] -> 4x1 [0,2.5,7.5,10]
	small[0] = 0.0; small[1] = 0.0; small[2] = 0.0
	small[3] = 10.0; small[4] = 10.0; small[5] = 10.0
	d.src = small as *const u8
	d.src_w = 2
	d.src_h = 1
	d.src_stride = 24
	d.dst = sf_u
	d.dst_w = 4
	d.dst_h = 1
	d.dst_stride = 0
	if scale.upscale_bilinear_rgb_f32(&d) ~= scale.OK then return 57 end
	local expf: [4]f64
	expf[0] = 0.0
	expf[1] = 2.5
	expf[2] = 7.5
	expf[3] = 10.0
	local i: u64 = 0
	while i < 4 do
		local got: f64 = sf[i * 3] as f64
		if _f64_abs(got - expf[i as usize]) > 1.0e-5 then return 58 end
		i += 1
	end

	// Strip-split bit-exact parity: downscale 16x12 -> 8x6 f32
	_fill_f32_rgb(sf, 16, 12, 16 * 12)
	d.src = sf_u
	d.dst = full_u
	d.src_w = 16
	d.src_h = 12
	d.src_stride = 0
	d.dst_w = 8
	d.dst_h = 6
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.downscale_box_rgb_f32(&d) ~= scale.OK then return 60 end
	d.dst = split_u
	d.y0 = 0
	d.y1 = 4
	if scale.downscale_box_rgb_f32(&d) ~= scale.OK then return 61 end
	d.y0 = 4
	d.y1 = 6
	if scale.downscale_box_rgb_f32(&d) ~= scale.OK then return 62 end
	if not _bytes_eq(full_u, split_u, 8 * 6 * 12) then return 63 end

	// Upscale parity 16x12 -> 32x24 f32
	d.dst = full_u
	d.dst_w = 32
	d.dst_h = 24
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.upscale_bilinear_rgb_f32(&d) ~= scale.OK then return 64 end
	d.dst = split_u
	d.y0 = 0
	d.y1 = 9
	if scale.upscale_bilinear_rgb_f32(&d) ~= scale.OK then return 65 end
	d.y0 = 9
	d.y1 = 24
	if scale.upscale_bilinear_rgb_f32(&d) ~= scale.OK then return 66 end
	if not _bytes_eq(full_u, split_u, 32 * 24 * 12) then return 67 end

	// resample_rgb_f32 copy fast path with custom strides
	local cs: *u8 = _buf_off(b, 100352)
	local cd: *u8 = _buf_off(b, 101376)
	i = 0
	while i < 1024 do
		local sp0: *u8 = _buf_off(cs, i)
		local dp0: *u8 = _buf_off(cd, i)
		sp0.* = 0xAA
		dp0.* = 0x55
		i += 1
	end
	local y: u64 = 0
	while y < 2 do
		local x: u64 = 0
		while x < 36 do
			local sp1: *u8 = _buf_off(cs, y * 40 + x)
			sp1.* = ((y * 31 + x * 3 + 7) & 255) as u8
			x += 1
		end
		y += 1
	end
	d.src = cs
	d.dst = cd
	d.src_w = 3
	d.src_h = 2
	d.src_stride = 40
	d.dst_w = 3
	d.dst_h = 2
	d.dst_stride = 48
	d.y0 = 0
	d.y1 = 0
	if scale.resample_rgb_f32(&d) ~= scale.OK then return 68 end
	y = 0
	while y < 2 do
		local x: u64 = 0
		while x < 36 do
			local sp2: *const u8 = _buf_off(cs, y * 40 + x) as *const u8
			local dp2: *const u8 = _buf_off(cd, y * 48 + x) as *const u8
			if sp2.* ~= dp2.* then return 69 end
			x += 1
		end
		if _buf_off(cd, y * 48 + 36).* ~= 0x55 then return 70 end
		y += 1
	end

	// Negative / invalid / overflow rejection
	if scale.downscale_box_rgb_f32(nil) ~= scale.ERR_INVALID then return 80 end
	d.src = sf_u
	d.dst = full_u
	d.src_w = 4
	d.src_h = 4
	d.src_stride = 0
	d.dst_w = 8
	d.dst_h = 4
	d.dst_stride = 0
	d.y0 = 0
	d.y1 = 0
	if scale.downscale_box_rgb_f32(&d) ~= scale.ERR_INVALID then return 81 end
	d.dst_w = 4
	d.dst_h = 4
	d.src_stride = 40
	if scale.downscale_box_rgb_f32(&d) ~= scale.ERR_INVALID then return 82 end
	d.src_stride = 0
	d.src_w = 0x20000001
	d.src_h = 1
	d.dst_w = 1
	d.dst_h = 1
	if scale.downscale_box_rgb_f32(&d) ~= scale.ERR_OVERFLOW then return 83 end
	return 0
end

export function run_scale_tests(b: *u8): i64
	local rc: i64 = _test_rgba(b)
	if rc ~= 0 then
		return rc
	end
	return _test_f32(b)
end

end
EOF

"$HYDRO" check -t portable -I "$ROOT" "$TMP/scale_rt.hydro" >/dev/null
"$HYDRO" compile -t portable -I "$ROOT" "$TMP/scale_rt.hydro" -o "$TMP/scale_rt.asm"

cat > "$TMP/scale_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/image/scale.hydro" as scale
import "$TMP/scale_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, bss_scratch
			invoke rt.run_scale_tests
			a0 := r0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit scale.text
emit rt.text

align 0x1000
text_end:

region bss, nobits
bss_scratch: reserve u8[262144]
end
emit bss
mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/scale_host.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/scale_host.asm" -o "$TMP/scale_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/scale_host.asm" -o "$TMP/scale_a64"
chmod +x "$TMP/scale_x64" "$TMP/scale_a64"

set +e
run_x64 "$TMP/scale_x64"
rc_x64=$?
run_a64 "$TMP/scale_a64"
rc_a64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 runtime tests failed with code $rc_x64"
	exit 1
fi
echo "PASS: sysv_x64 runtime tests"
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 runtime tests failed with code $rc_a64"
	exit 1
fi
echo "PASS: aapcs64 runtime tests"

echo "=== ALL std/image/scale TESTS PASSED ==="
