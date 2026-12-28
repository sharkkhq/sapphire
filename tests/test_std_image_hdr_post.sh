#!/usr/bin/env bash
# tests/test_std_image_hdr_post.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/image/hdr_post
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_image_hdr_post.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"

echo "=== 1. Zero-Byte Import Guarantee (6 ABIs) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/image/hdr_post.hydro" as hp
EOF
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$abi" "$TMP/imp.asm" -o "$TMP/imp_${abi}.bin"
	sz="$(wc -c < "$TMP/imp_${abi}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/image/hdr_post.hydro emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on all 6 ABIs."

echo "=== 2. Layer 1 Freestanding Check (zero OS imports/syscalls/hidden allocation) ==="
for f in std/image/hdr_post.hydro std/image/hdr_post.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall/svc/sys_trap"
		exit 1
	fi
	if sed 's|//.*||' "$ROOT/$f" | grep -qE 'std/(os|abi/linux)|vm\.alloc|alloc_rw|thr\.spawn|os/pool'; then
		echo "FAIL: $f contains OS import, hidden allocation, or hidden thread spawn"
		exit 1
	fi
done
if grep -nE '^\s*import\s' "$ROOT/std/image/hdr_post.hydro" | grep -vq 'std/math/f64_bits.hydro'; then
	echo "FAIL: std/image/hdr_post.hydro imports non-Layer-1 dependency"
	exit 1
fi
echo "PASS: std/image/hdr_post is freestanding Layer 1 (only std/math/f64_bits)."

echo "=== 3. 6-ABI Contract / Pin-Safe / Lint / Fmt Proofs ==="
OUT="$("$KY" check --target "$ALL6" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/image/hdr_post.hydro")"
CLEAN="$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)"
if [ "$CLEAN" -ne 6 ]; then
	echo "$OUT"
	echo "FAIL: hdr_post.asm clean summaries=$CLEAN/6"
	exit 1
fi
echo "PASS: std/image/hdr_post.hydro proven with 0 findings on all 6 ABIs."

echo "=== 4. Reproducible Hydro Source Parity ==="
"$HYDRO" check -t portable std/image/hdr_post.hydro >/dev/null
"$HYDRO" compile -t portable --reproducible std/image/hdr_post.hydro -o "$TMP/repro.asm"
compare_hydro_assembly "$KY" std/image/hdr_post.hydro "$TMP/repro.asm"
echo "PASS: hdr_post.hydro -> hdr_post.asm reproducible."

echo "=== 5. Dual-Arch Runtime Tests ==="
cat > "$TMP/hp_rt.hydro" <<'EOF'
import "std/image/hdr_post.hydro" as hp

region text

const OFF_RGBA_IN:    u64 = 0
const OFF_LIN:        u64 = 8192
const OFF_RGBA_OUT:   u64 = 24576
const OFF_RGBA_OUT2:  u64 = 28672
const OFF_FIRE_SRC:   u64 = 32768
const OFF_FIRE_DST1:  u64 = 49152
const OFF_FIRE_DST2:  u64 = 65536
const OFF_BLOOM_HDR:  u64 = 81920
const OFF_BLOOM_BACK: u64 = 98304
const OFF_BLOOM_HDR2: u64 = 114688
const OFF_SCR_A:      u64 = 131072
const OFF_SCR_B:      u64 = 147456
const OFF_LENS_SRC:   u64 = 163840
const OFF_LENS_DST1:  u64 = 180224
const OFF_LENS_DST2:  u64 = 196608
const OFF_AT_SRC:     u64 = 212992
const OFF_AT_DST1:    u64 = 229376
const OFF_AT_DST2:    u64 = 245760
const OFF_AT_ALB:     u64 = 262144
const OFF_AT_NRM:     u64 = 278528
const OFF_AT_DEP:     u64 = 294912
const OFF_TONE_IN:    u64 = 303104

function _ptr(b: *u8, off: u64): *u8
	return ((b as u64) + off) as *u8
end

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

function _f32_abs(x: f32): f32
	if x < 0.0 then
		return -x
	end
	return x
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

function _copy_bytes(dst: *u8, src: *const u8, n: u64)
	local i: u64 = 0
	while i < n do
		local dp: *u8 = ((dst as u64) + i) as *u8
		local sp: *const u8 = ((src as u64) + i) as *const u8
		dp.* = sp.*
		i += 1
	end
end

function _fill_rgba(dst: *u8, w: u32, h: u32)
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local off: u64 = ((y as u64) * (w as u64) + (x as u64)) * 4
			local p: *u8 = ((dst as u64) + off) as *u8
			p[0] = ((x * 19 + y * 7 + 5) & 255) as u8
			p[1] = ((x * 3 + y * 23 + 17) & 255) as u8
			p[2] = ((x * 11 + y * 13 + 61) & 255) as u8
			p[3] = 255
			x += 1
		end
		y += 1
	end
end

function _f32_set(base: *f32, idx: u64, r: f32, g: f32, b: f32)
	local p: *f32 = ((base as u64) + idx * 12) as *f32
	p[0] = r
	p[1] = g
	p[2] = b
end

function _f32_get_r(base: *const f32, idx: u64): f64
	local p: *const f32 = ((base as u64) + idx * 12) as *const f32
	return (p[0] as f64)
end

function _f32_get_g(base: *const f32, idx: u64): f64
	local p: *const f32 = ((base as u64) + idx * 12) as *const f32
	return (p[1] as f64)
end

function _f32_get_b(base: *const f32, idx: u64): f64
	local p: *const f32 = ((base as u64) + idx * 12) as *const f32
	return (p[2] as f64)
end

function _fill_rgb_f32(dst: *f32, w: u32, h: u32, kind: u32)
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local idx: u64 = (y as u64) * (w as u64) + (x as u64)
			local bx: f32 = x as f32
			local by: f32 = y as f32
			if kind == 0 then
				_f32_set(dst, idx, bx * 0.1 + 0.5, by * 0.1 + 0.25, 0.125)
			elseif kind == 1 then
				_f32_set(dst, idx, 0.1, 0.1, 0.1)
			else
				_f32_set(dst, idx, bx * 0.05, by * 0.05, (bx + by) * 0.025)
			end
			x += 1
		end
		y += 1
	end
end

// ---- sRGB conversion tests ----

function _test_srgb(b: *u8): i64
	local rgba_in: *u8 = _ptr(b, OFF_RGBA_IN)
	local lin: *f32 = _ptr(b, OFF_LIN) as *f32
	local lin_u: *u8 = _ptr(b, OFF_LIN)
	local rgba_out: *u8 = _ptr(b, OFF_RGBA_OUT)
	local rgba_out2: *u8 = _ptr(b, OFF_RGBA_OUT2)

	// 1. Exact round-trip across all 0..255 byte values (LINEAR mode).
	local x: u32 = 0
	while x < 256 do
		local off: u64 = (x as u64) * 4
		local p: *u8 = _ptr(rgba_in, off)
		p[0] = x as u8
		p[1] = (255 - x) as u8
		p[2] = ((x * 37 + 11) & 255) as u8
		p[3] = 128
		x += 1
	end
	local d: hp.SrgbConvertDesc
	d.src = rgba_in
	d.dst = lin_u
	d.width = 256
	d.height = 1
	d.y0 = 0
	d.y1 = 0
	d.exposure = 1.0
	d.mode = hp.TONE_LINEAR
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.OK then return 10 end
	d.src = lin_u
	d.dst = rgba_out
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 11 end
	x = 0
	while x < 256 do
		local off: u64 = (x as u64) * 4
		local pin_p: *const u8 = _ptr(rgba_in, off) as *const u8
		local pout: *const u8 = _ptr(rgba_out, off) as *const u8
		if pout[0] ~= pin_p[0] or pout[1] ~= pin_p[1] or pout[2] ~= pin_p[2] then return 12 end
		if pout[3] ~= 255 then return 13 end
		x += 1
	end

	// 2. Strip-split parity both directions on 16x16 pattern.
	_fill_rgba(rgba_in, 16, 16)
	d.src = rgba_in
	d.dst = lin_u
	d.width = 16
	d.height = 16
	d.y0 = 0
	d.y1 = 0
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.OK then return 14 end
	local lin_full: *const u8 = lin_u
	local lin_split: *u8 = _ptr(b, OFF_RGBA_OUT2) as *u8
	d.dst = lin_split
	// Use OUT2 as full-size split target? OUT2 only 4096 bytes but lin is 3072, fits.
	d.y0 = 0
	d.y1 = 5
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.OK then return 15 end
	d.y0 = 5
	d.y1 = 11
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.OK then return 16 end
	d.y0 = 11
	d.y1 = 16
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.OK then return 17 end
	if not _bytes_eq(lin_full, lin_split, 16 * 16 * 12) then return 18 end

	d.src = lin_u
	d.dst = rgba_out
	d.y0 = 0
	d.y1 = 0
	d.mode = hp.TONE_LINEAR
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 19 end
	d.dst = rgba_out2
	d.y0 = 0
	d.y1 = 6
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 20 end
	d.y0 = 6
	d.y1 = 16
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 21 end
	if not _bytes_eq(rgba_out, rgba_out2, 16 * 16 * 4) then return 22 end

	// 3. Tone map monotonicity for all 4 modes.
	local tone_in: *f32 = _ptr(b, OFF_TONE_IN) as *f32
	local i: u32 = 0
	while i < 32 do
		local v: f32 = (i as f32) * 0.1
		_f32_set(tone_in, i as u64, v, v, v)
		i += 1
	end
	local mode: u32 = 0
	while mode <= hp.TONE_LINEAR do
		d.src = tone_in as *const u8
		d.dst = rgba_out
		d.width = 32
		d.height = 1
		d.y0 = 0
		d.y1 = 0
		d.exposure = 1.0
		d.mode = mode
		if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 30 + (mode as i64) end
		local prev: u32 = 0
		i = 0
		while i < 32 do
			local q: u32 = _ptr(rgba_out, (i as u64) * 4).* as u32
			if q < prev then return 35 end
			prev = q
			i += 1
		end
		local first: u32 = _ptr(rgba_out, 0).* as u32
		local last: u32 = _ptr(rgba_out, 31 * 4).* as u32
		if last <= first or last < 100 then return 36 end
		mode += 1
	end

	// 4. NaN / Inf / negative safety for all modes.
	local nan: f32 = _f32_from_bits(0x7FC00000)
	local pinf: f32 = _f32_from_bits(0x7F800000)
	_f32_set(tone_in, 0, nan, nan, nan)
	_f32_set(tone_in, 1, pinf, pinf, pinf)
	_f32_set(tone_in, 2, -1.0, -2.0, -3.0)
	_f32_set(tone_in, 3, 0.0, 0.0, 0.0)
	_f32_set(tone_in, 4, 1.0e30, 1.0e30, 1.0e30)
	_f32_set(tone_in, 5, nan, pinf, -5.0)
	_f32_set(tone_in, 6, 0.5, 0.5, 0.5)
	_f32_set(tone_in, 7, pinf, 0.0, 0.0)
	mode = 0
	while mode <= hp.TONE_LINEAR do
		d.src = tone_in as *const u8
		d.dst = rgba_out
		d.width = 8
		d.height = 1
		d.y0 = 0
		d.y1 = 0
		d.exposure = 1.0
		d.mode = mode
		if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 40 end
		i = 0
		while i < 8 do
			local p: *const u8 = _ptr(rgba_out, (i as u64) * 4) as *const u8
			if p[3] ~= 255 then return 41 end
			i += 1
		end
		if _ptr(rgba_out, 0).* ~= 0 or _ptr(rgba_out, 1).* ~= 0 or _ptr(rgba_out, 2).* ~= 0 then return 42 end
		if _ptr(rgba_out, 2 * 4).* ~= 0 or _ptr(rgba_out, 2 * 4 + 1).* ~= 0 or _ptr(rgba_out, 2 * 4 + 2).* ~= 0 then return 43 end
		if _ptr(rgba_out, 3 * 4).* ~= 0 or _ptr(rgba_out, 3 * 4 + 1).* ~= 0 or _ptr(rgba_out, 3 * 4 + 2).* ~= 0 then return 44 end
		local r4: u32 = _ptr(rgba_out, 4 * 4).* as u32
		local g4: u32 = _ptr(rgba_out, 4 * 4 + 1).* as u32
		local b4: u32 = _ptr(rgba_out, 4 * 4 + 2).* as u32
		if r4 < 240 or g4 < 240 or b4 < 240 then return 45 end
		mode += 1
	end

	// 5. Exposure behavior and NaN handling.
	_f32_set(tone_in, 0, 0.5, 0.5, 0.5)
	d.src = tone_in as *const u8
	d.dst = rgba_out
	d.width = 1
	d.height = 1
	d.y0 = 0
	d.y1 = 0
	d.mode = hp.TONE_LINEAR
	d.exposure = 0.0
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 50 end
	if _ptr(rgba_out, 0).* ~= 0 or _ptr(rgba_out, 1).* ~= 0 or _ptr(rgba_out, 2).* ~= 0 then return 51 end
	d.exposure = 1.0
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 52 end
	local e1: u32 = _ptr(rgba_out, 0).* as u32
	d.exposure = 2.0
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 53 end
	local e2: u32 = _ptr(rgba_out, 0).* as u32
	if e2 <= e1 then return 54 end
	d.exposure = nan
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.OK then return 55 end
	if (_ptr(rgba_out, 0).* as u32) ~= e1 then return 56 end

	// 6. Invalid rejection.
	if hp.srgb8_to_linear_f32_strip(nil) ~= hp.ERR_INVALID then return 60 end
	d.src = rgba_in
	d.dst = rgba_out
	d.width = 0
	d.height = 4
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.ERR_INVALID then return 61 end
	d.width = 4
	d.height = 4
	d.y0 = 3
	d.y1 = 2
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.ERR_INVALID then return 62 end
	d.y0 = 0
	d.y1 = 5
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.ERR_INVALID then return 63 end
	d.y0 = 0
	d.y1 = 0
	d.mode = 9
	if hp.linear_f32_to_srgb8_strip(&d) ~= hp.ERR_INVALID then return 64 end
	d.mode = hp.TONE_LINEAR
	d.src = nil
	if hp.srgb8_to_linear_f32_strip(&d) ~= hp.ERR_BUFFER then return 65 end
	return 0
end

// ---- Firefly clamp tests ----

function _fill_fire(b: *u8, kind: u32)
	local src: *f32 = _ptr(b, OFF_FIRE_SRC) as *f32
	local y: u32 = 0
	while y < 16 do
		local x: u32 = 0
		while x < 16 do
			local idx: u64 = (y as u64) * 16 + (x as u64)
			if kind == 0 then
				_f32_set(src, idx, 0.5, 0.25, 0.125)
			else
				local base: f32 = ((x + y) & 1) as f32 * 0.1 + 0.2
				_f32_set(src, idx, base, base, base)
			end
			x += 1
		end
		y += 1
	end
	if kind == 1 then
		_f32_set(src, 8 * 16 + 8, 100.0, 100.0, 100.0)
		_f32_set(src, 3 * 16 + 4, 50.0, 50.0, 50.0)
		_f32_set(src, 12 * 16 + 13, 30.0, 30.0, 30.0)
	end
end

function _test_firefly(b: *u8): i64
	local src: *f32 = _ptr(b, OFF_FIRE_SRC) as *f32
	local dst1: *f32 = _ptr(b, OFF_FIRE_DST1) as *f32
	local dst1_u: *u8 = _ptr(b, OFF_FIRE_DST1)
	local dst2: *f32 = _ptr(b, OFF_FIRE_DST2) as *f32
	local dst2_u: *u8 = _ptr(b, OFF_FIRE_DST2)
	local src_u: *u8 = _ptr(b, OFF_FIRE_SRC)

	// 1. Uniform region bit-exact preservation.
	_fill_fire(b, 0)
	local d: hp.FireflyDesc
	d.src_rgb = src
	d.dst_rgb = dst1
	d.width = 16
	d.height = 16
	d.y0 = 0
	d.y1 = 0
	d.max_ratio = 2.0
	d.floor_lum = 0.0
	if hp.firefly_clamp_strip(&d) ~= hp.OK then return 10 end
	if not _bytes_eq(src_u, dst1_u, 16 * 16 * 12) then return 11 end

	// 2. Isolated spike suppression preserving chromaticity.
	local y: u32 = 0
	while y < 8 do
		local x: u32 = 0
		while x < 8 do
			_f32_set(src, (y as u64) * 8 + (x as u64), 1.0, 0.5, 0.25)
			x += 1
		end
		y += 1
	end
	_f32_set(src, 4 * 8 + 4, 100.0, 50.0, 25.0)
	d.width = 8
	d.height = 8
	d.dst_rgb = dst1
	d.max_ratio = 2.0
	d.floor_lum = 0.2
	if hp.firefly_clamp_strip(&d) ~= hp.OK then return 12 end
	local center_idx: u64 = 4 * 8 + 4
	if _f64_abs(_f32_get_r(dst1, center_idx) - 1.0) > 1.0e-3 then return 13 end
	if _f64_abs(_f32_get_g(dst1, center_idx) - 0.5) > 1.0e-3 then return 14 end
	if _f64_abs(_f32_get_b(dst1, center_idx) - 0.25) > 1.0e-3 then return 15 end
	// Neighbors unchanged
	if _f32_get_r(dst1, 4 * 8 + 3) ~= 1.0 or _f32_get_g(dst1, 4 * 8 + 3) ~= 0.5 then return 16 end

	// 3. floor_lum prevents clamping when above threshold exceeds floor.
	_f32_set(src, center_idx, 100.0, 50.0, 25.0)
	d.floor_lum = 200.0
	if hp.firefly_clamp_strip(&d) ~= hp.OK then return 17 end
	if _f64_abs(_f32_get_r(dst1, center_idx) - 100.0) > 1.0e-3 then return 18 end

	// 4. Strip-split bit-exact parity.
	_fill_fire(b, 1)
	d.src_rgb = src
	d.dst_rgb = dst1
	d.width = 16
	d.height = 16
	d.y0 = 0
	d.y1 = 0
	d.max_ratio = 2.0
	d.floor_lum = 0.5
	if hp.firefly_clamp_strip(&d) ~= hp.OK then return 20 end
	d.dst_rgb = dst2
	d.y0 = 0
	d.y1 = 7
	if hp.firefly_clamp_strip(&d) ~= hp.OK then return 21 end
	d.y0 = 7
	d.y1 = 16
	if hp.firefly_clamp_strip(&d) ~= hp.OK then return 22 end
	if not _bytes_eq(dst1_u, dst2_u, 16 * 16 * 12) then return 23 end

	// 5. Invalid rejection.
	if hp.firefly_clamp_strip(nil) ~= hp.ERR_INVALID then return 30 end
	d.width = 0
	if hp.firefly_clamp_strip(&d) ~= hp.ERR_INVALID then return 31 end
	d.width = 4
	d.height = 4
	d.y0 = 4
	d.y1 = 4
	if hp.firefly_clamp_strip(&d) ~= hp.ERR_INVALID then return 32 end
	d.y0 = 0
	d.y1 = 0
	d.src_rgb = nil
	if hp.firefly_clamp_strip(&d) ~= hp.ERR_BUFFER then return 33 end
	return 0
end

// ---- Bloom tests ----

function _bloom_energy(img: *const f32, w: u32, h: u32, out: *f64)
	local sr: f64 = 0.0
	local sg: f64 = 0.0
	local sb: f64 = 0.0
	local n: u64 = (w as u64) * (h as u64)
	local i: u64 = 0
	while i < n do
		local p: *const f32 = ((img as u64) + i * 12) as *const f32
		sr = sr + ((p[0] as f64))
		sg = sg + ((p[1] as f64))
		sb = sb + ((p[2] as f64))
		i += 1
	end
	out[0] = sr
	out[1] = sg
	out[2] = sb
end

function _bloom_half_energy(img: *const f32, w: u32, h: u32, x0: u32, x1: u32): f64
	local sum: f64 = 0.0
	local y: u64 = 0
	while y < (h as u64) do
		local x: u64 = x0 as u64
		while x < (x1 as u64) do
			local idx: u64 = y * (w as u64) + x
			local p: *const f32 = ((img as u64) + idx * 12) as *const f32
			sum = sum + ((p[0] as f64)) + ((p[1] as f64)) + ((p[2] as f64))
			x += 1
		end
		y += 1
	end
	return sum
end

function _test_bloom(b: *u8): i64
	local hdr: *f32 = _ptr(b, OFF_BLOOM_HDR) as *f32
	local backup: *f32 = _ptr(b, OFF_BLOOM_BACK) as *f32
	local hdr2: *f32 = _ptr(b, OFF_BLOOM_HDR2) as *f32
	local sa: *f32 = _ptr(b, OFF_SCR_A) as *f32
	local sb: *f32 = _ptr(b, OFF_SCR_B) as *f32
	local hdr_u: *u8 = _ptr(b, OFF_BLOOM_HDR)
	local backup_u: *u8 = _ptr(b, OFF_BLOOM_BACK)
	local hdr2_u: *u8 = _ptr(b, OFF_BLOOM_HDR2)

	if hp.bloom_scratch_bytes(16, 8) ~= 3072 then return 10 end
	if hp.bloom_scratch_bytes(0, 8) ~= 0 then return 11 end
	if hp.bloom_scratch_bytes(8, 0) ~= 0 then return 12 end
	if hp.bloom_scratch_bytes(0xFFFFFFFF, 0xFFFFFFFF) ~= 0 then return 13 end
	if hp.bloom_scratch_bytes(0x80000000, 0x80000000) ~= 0 then return 14 end
	if hp.bloom_scratch_bytes(0xFFFFFFFF, 1) ~= (0xFFFFFFFF as u64) * 24 then return 15 end

	// Build 16x8 image: dim background + right-half impulse.
	_fill_rgb_f32(hdr, 16, 8, 1)
	local imp_idx: u64 = 4 * 16 + 12
	_f32_set(hdr, imp_idx, 1000.0, 500.0, 250.0)
	_f32_set(hdr, 2 * 16 + 3, 3.0, 2.0, 1.0)
	_copy_bytes(backup_u, hdr_u, 16 * 8 * 12)

	local before: [3]f64
	_bloom_energy(hdr, 16, 8, &before[0])
	local d: hp.BloomDesc
	d.hdr = hdr
	d.scratch_a = sa
	d.scratch_b = sb
	d.width = 16
	d.height = 8
	d.strength = 0.5
	d.threshold = 0.5
	d.radius = 2
	d.start = 0
	d.end_idx = 0
	d.scale_r = 1.0
	d.scale_g = 1.0
	d.scale_b = 1.0
	d.out_sum_rgb = nil
	if hp.bloom_apply(&d) ~= hp.OK then return 20 end

	local after: [3]f64
	_bloom_energy(hdr, 16, 8, &after[0])
	local c: u32 = 0
	while c < 3 do
		local tol: f64 = 0.01
		local scale: f64 = _f64_abs(before[c as usize])
		if scale < 1.0 then
			scale = 1.0
		end
		if _f64_abs(after[c as usize] - before[c as usize]) > tol * scale then return 21 end
		c += 1
	end

	// Right-half impulse: spreads left, center impulse reduced, right half holds more energy.
	if _f32_get_r(hdr, imp_idx) >= 1000.0 then return 22 end
	if _f32_get_r(hdr, 4 * 16 + 11) <= 0.0 then return 23 end
	if _f32_get_r(hdr, 4 * 16 + 15) <= 0.0 then return 24 end
	local eright: f64 = _bloom_half_energy(hdr, 16, 8, 8, 16)
	local eleft: f64 = _bloom_half_energy(hdr, 16, 8, 0, 8)
	if eright <= eleft then return 25 end

	// Strip-parallel manual pipeline must match bloom_apply bit-exactly.
	_copy_bytes(hdr_u, backup_u, 16 * 8 * 12)
	local sums: [3]f64
	sums[0] = 0.0; sums[1] = 0.0; sums[2] = 0.0
	local sums2: [3]f64
	sums2[0] = 0.0; sums2[1] = 0.0; sums2[2] = 0.0
	_copy_bytes(hdr2_u, backup_u, 16 * 8 * 12)
	if hp.bloom_apply(&d) ~= hp.OK then return 30 end

	local m: hp.BloomDesc
	m.hdr = hdr2
	m.scratch_a = sa
	m.scratch_b = sb
	m.width = 16
	m.height = 8
	m.strength = 0.5
	m.threshold = 0.5
	m.radius = 2
	m.start = 0
	m.end_idx = 8
	m.scale_r = 1.0
	m.scale_g = 1.0
	m.scale_b = 1.0
	m.out_sum_rgb = &sums[0]
	// extract+h split rows (r1=2)
	m.start = 0; m.end_idx = 3
	if hp.bloom_extract_h_strip(&m) ~= hp.OK then return 31 end
	m.start = 3; m.end_idx = 6
	if hp.bloom_extract_h_strip(&m) ~= hp.OK then return 32 end
	m.start = 6; m.end_idx = 8
	if hp.bloom_extract_h_strip(&m) ~= hp.OK then return 33 end
	// v split cols (r1=2)
	m.radius = 2; m.out_sum_rgb = nil
	m.start = 0; m.end_idx = 5
	if hp.bloom_v_strip(&m) ~= hp.OK then return 34 end
	m.start = 5; m.end_idx = 11
	if hp.bloom_v_strip(&m) ~= hp.OK then return 35 end
	m.start = 11; m.end_idx = 16
	if hp.bloom_v_strip(&m) ~= hp.OK then return 36 end
	// h split rows (r2=6)
	m.radius = 6
	m.start = 0; m.end_idx = 4
	if hp.bloom_h_strip(&m) ~= hp.OK then return 37 end
	m.start = 4; m.end_idx = 8
	if hp.bloom_h_strip(&m) ~= hp.OK then return 38 end
	// v split cols (r2=6)
	m.start = 0; m.end_idx = 8
	if hp.bloom_v_strip(&m) ~= hp.OK then return 39 end
	m.start = 8; m.end_idx = 16
	if hp.bloom_v_strip(&m) ~= hp.OK then return 40 end
	// h split rows (r3=14)
	m.radius = 14
	m.start = 0; m.end_idx = 8
	if hp.bloom_h_strip(&m) ~= hp.OK then return 41 end
	// v split cols (r3=14) accumulating sums2
	m.out_sum_rgb = &sums2[0]
	m.start = 0; m.end_idx = 7
	if hp.bloom_v_strip(&m) ~= hp.OK then return 42 end
	m.start = 7; m.end_idx = 16
	if hp.bloom_v_strip(&m) ~= hp.OK then return 43 end
	local sr64: f64 = 1.0
	if sums[0] > 1.0e-30 and sums2[0] > 1.0e-30 then sr64 = sums[0] / sums2[0] end
	local sg64: f64 = 1.0
	if sums[1] > 1.0e-30 and sums2[1] > 1.0e-30 then sg64 = sums[1] / sums2[1] end
	local sb64: f64 = 1.0
	if sums[2] > 1.0e-30 and sums2[2] > 1.0e-30 then sb64 = sums[2] / sums2[2] end
	m.scale_r = sr64 as f32
	m.scale_g = sg64 as f32
	m.scale_b = sb64 as f32
	m.out_sum_rgb = nil
	m.start = 0; m.end_idx = 4
	if hp.bloom_composite_strip(&m) ~= hp.OK then return 44 end
	m.start = 4; m.end_idx = 8
	if hp.bloom_composite_strip(&m) ~= hp.OK then return 45 end
	if not _bytes_eq(hdr_u, hdr2_u, 16 * 8 * 12) then return 46 end

	// Strength 0 no-op and invalid/error rejection.
	_copy_bytes(hdr_u, backup_u, 16 * 8 * 12)
	d.hdr = hdr
	d.strength = 0.0
	if hp.bloom_apply(&d) ~= hp.OK then return 50 end
	if not _bytes_eq(hdr_u, backup_u, 16 * 8 * 12) then return 51 end
	if hp.bloom_apply(nil) ~= hp.ERR_INVALID then return 52 end
	d.width = 0
	if hp.bloom_apply(&d) ~= hp.ERR_INVALID then return 53 end
	d.width = 16
	d.scratch_a = nil
	if hp.bloom_apply(&d) ~= hp.ERR_BUFFER then return 54 end
	d.scratch_a = sa
	d.radius = 0x30000000
	d.strength = 0.5
	if hp.bloom_apply(&d) ~= hp.ERR_INVALID then return 55 end
	d.radius = 2
	if hp.bloom_extract_h_strip(nil) ~= hp.ERR_INVALID then return 56 end
	d.start = 8
	d.end_idx = 4
	if hp.bloom_h_strip(&d) ~= hp.ERR_INVALID then return 57 end
	return 0
end

// ---- Lens tests ----

function _test_lens(b: *u8): i64
	local src: *f32 = _ptr(b, OFF_LENS_SRC) as *f32
	local dst1: *f32 = _ptr(b, OFF_LENS_DST1) as *f32
	local dst2: *f32 = _ptr(b, OFF_LENS_DST2) as *f32
	local src_u: *u8 = _ptr(b, OFF_LENS_SRC)
	local dst1_u: *u8 = _ptr(b, OFF_LENS_DST1)
	local dst2_u: *u8 = _ptr(b, OFF_LENS_DST2)

	_fill_rgb_f32(src, 16, 16, 0)
	_copy_bytes(_ptr(b, OFF_BLOOM_BACK), src_u, 16 * 16 * 12)
	local d: hp.LensDesc
	d.src_rgb = src
	d.dst_rgb = dst1
	d.width = 16
	d.height = 16
	d.y0 = 0
	d.y1 = 0
	d.strength = 0.75
	d.tan_half_fov = 0.6
	d.seed = 0x123456789ABCDEF0
	if hp.lens_apply_strip(&d) ~= hp.OK then return 10 end
	d.dst_rgb = dst2
	if hp.lens_apply_strip(&d) ~= hp.OK then return 11 end
	if not _bytes_eq(dst1_u, dst2_u, 16 * 16 * 12) then return 12 end
	d.seed = 0x123456789ABCDEF1
	if hp.lens_apply_strip(&d) ~= hp.OK then return 13 end
	if _bytes_eq(dst1_u, dst2_u, 16 * 16 * 12) then return 14 end

	// Strip parity.
	d.seed = 0x0FEDCBA987654321
	d.dst_rgb = dst1
	d.y0 = 0
	d.y1 = 0
	if hp.lens_apply_strip(&d) ~= hp.OK then return 15 end
	d.dst_rgb = dst2
	d.y0 = 0
	d.y1 = 7
	if hp.lens_apply_strip(&d) ~= hp.OK then return 16 end
	d.y0 = 7
	d.y1 = 16
	if hp.lens_apply_strip(&d) ~= hp.OK then return 17 end
	if not _bytes_eq(dst1_u, dst2_u, 16 * 16 * 12) then return 18 end

	// Identity on strength <= 0 and NaN.
	d.strength = 0.0
	d.dst_rgb = dst2
	d.y0 = 0
	d.y1 = 0
	_copy_bytes(dst2_u, src_u, 16 * 16 * 12)
	if hp.lens_apply_strip(&d) ~= hp.OK then return 19 end
	if not _bytes_eq(src_u, dst2_u, 16 * 16 * 12) then return 20 end
	d.strength = _f32_from_bits(0x7FC00000)
	if hp.lens_apply_strip(&d) ~= hp.OK then return 21 end
	if not _bytes_eq(src_u, dst2_u, 16 * 16 * 12) then return 22 end

	// Chromatic aberration: R gradient sampled outward, B inward.
	// 32x8 image with R == B == x/31, G == 0.
	local y: u32 = 0
	while y < 8 do
		local x: u32 = 0
		while x < 32 do
			local v: f32 = (x as f32) / 31.0
			_f32_set(src, (y as u64) * 32 + (x as u64), v, 0.0, v)
			x += 1
		end
		y += 1
	end
	d.width = 32
	d.height = 8
	d.dst_rgb = dst1
	d.strength = 1.0
	d.tan_half_fov = 0.45
	d.seed = 0x55AA33CC
	d.y0 = 0
	d.y1 = 0
	if hp.lens_apply_strip(&d) ~= hp.OK then return 23 end
	local ridx: u64 = 4 * 32 + 28
	local lidx: u64 = 4 * 32 + 3
	local rr: f64 = _f32_get_r(dst1, ridx)
	local rb: f64 = _f32_get_b(dst1, ridx)
	if rr <= rb + 0.003 then return 24 end
	local lr: f64 = _f32_get_r(dst1, lidx)
	local lb: f64 = _f32_get_b(dst1, lidx)
	if lr >= lb - 0.003 then return 25 end

	// Vignette: corner darker than center on uniform gray.
	y = 0
	while y < 16 do
		local x: u32 = 0
		while x < 16 do
			_f32_set(src, (y as u64) * 16 + (x as u64), 1.0, 1.0, 1.0)
			x += 1
		end
		y += 1
	end
	d.width = 16
	d.height = 16
	d.dst_rgb = dst1
	d.strength = 0.5
	d.tan_half_fov = 0.45
	d.seed = 0x11112222
	if hp.lens_apply_strip(&d) ~= hp.OK then return 26 end
	local csum: f64 = 0.0
	local esum: f64 = 0.0
	local cy: u32 = 7
	while cy < 9 do
		local cx: u32 = 7
		while cx < 9 do
			csum = csum + _f32_get_r(dst1, (cy as u64) * 16 + (cx as u64))
			cx += 1
		end
		cy += 1
	end
	local ey: u32 = 0
	while ey < 2 do
		local ex: u32 = 0
		while ex < 2 do
			esum = esum + _f32_get_r(dst1, (ey as u64) * 16 + (ex as u64))
			ex += 1
		end
		ey += 1
	end
	if esum >= csum * 0.85 then return 27 end

	// Invalid rejection.
	if hp.lens_apply_strip(nil) ~= hp.ERR_INVALID then return 30 end
	d.width = 0
	if hp.lens_apply_strip(&d) ~= hp.ERR_INVALID then return 31 end
	d.width = 4
	d.height = 4
	d.y0 = 2
	d.y1 = 1
	if hp.lens_apply_strip(&d) ~= hp.ERR_INVALID then return 32 end
	d.y0 = 0
	d.y1 = 0
	d.src_rgb = nil
	if hp.lens_apply_strip(&d) ~= hp.ERR_BUFFER then return 33 end
	return 0
end

// ---- A-Trous tests ----

function _at_fill_beauty(base: *f32, w: u32, h: u32, kind: u32)
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local idx: u64 = (y as u64) * (w as u64) + (x as u64)
			if kind == 0 then
				_f32_set(base, idx, 10.0, 0.0, 0.0)
			elseif kind == 1 then
				_f32_set(base, idx, 0.0, 0.0, 10.0)
			else
				local v: f32 = ((x * 7 + y * 13) & 31) as f32 * 0.1 + 0.2
				_f32_set(base, idx, v, v * 0.5, v * 0.25)
			end
			x += 1
		end
		y += 1
	end
end

function _at_fill_guides(alb: *f32, nrm: *f32, dep: *f32, w: u32, h: u32, kind: u32)
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local idx: u64 = (y as u64) * (w as u64) + (x as u64)
			_f32_set(alb, idx, 0.5, 0.5, 0.5)
			local right: bool = kind ~= 0 and x >= (w / 2)
			if kind == 0 and x >= (w / 2) then
				// depth discontinuity
				local dp: *f32 = ((dep as u64) + idx * 4) as *f32
				dp.* = 3.0
				_f32_set(nrm, idx, 0.0, 0.0, 1.0)
			elseif kind == 1 and right then
				local dp: *f32 = ((dep as u64) + idx * 4) as *f32
				dp.* = 1.0
				_f32_set(nrm, idx, 1.0, 0.0, 0.0)
			else
				local dp: *f32 = ((dep as u64) + idx * 4) as *f32
				dp.* = 1.0
				_f32_set(nrm, idx, 0.0, 0.0, 1.0)
			end
			if kind == 2 then
				local v: f32 = ((x * 3 + y * 5) & 15) as f32 * 0.03
				_f32_set(alb, idx, 0.4 + v, 0.5 - v, 0.3 + v)
				local dp: *f32 = ((dep as u64) + idx * 4) as *f32
				dp.* = 1.0 + ((x + y) & 1) as f32 * 0.05
				_f32_set(nrm, idx, 0.0, 0.0, 1.0)
			end
			x += 1
		end
		y += 1
	end
end

function _test_atrous(b: *u8): i64
	local src: *f32 = _ptr(b, OFF_AT_SRC) as *f32
	local dst1: *f32 = _ptr(b, OFF_AT_DST1) as *f32
	local dst2: *f32 = _ptr(b, OFF_AT_DST2) as *f32
	local alb: *f32 = _ptr(b, OFF_AT_ALB) as *f32
	local nrm: *f32 = _ptr(b, OFF_AT_NRM) as *f32
	local dep: *f32 = _ptr(b, OFF_AT_DEP) as *f32
	local src_u: *u8 = _ptr(b, OFF_AT_SRC)
	local dst1_u: *u8 = _ptr(b, OFF_AT_DST1)
	local dst2_u: *u8 = _ptr(b, OFF_AT_DST2)

	// 1. Uniform field preservation (step 1 and step 2).
	_at_fill_beauty(src, 8, 8, 0)
	_at_fill_guides(alb, nrm, dep, 8, 8, 0)
	// Split kind 0 puts right half depth 3; override to uniform.
	local i: u64 = 0
	while i < 64 do
		local dp: *f32 = ((dep as u64) + i * 4) as *f32
		dp.* = 1.0
		_f32_set(src, i, 0.2, 0.4, 0.6)
		i += 1
	end
	local d: hp.AtrousDesc
	d.src_beauty = src
	d.dst_beauty = dst1
	d.albedo = alb
	d.normal = nrm
	d.depth = dep
	d.width = 8
	d.height = 8
	d.y0 = 0
	d.y1 = 0
	d.step = 1
	if hp.atrous_pass_strip(&d) ~= hp.OK then return 10 end
	i = 0
	while i < 64 do
		if _f64_abs(_f32_get_r(dst1, i) - 0.2) > 1.0e-4 then return 11 end
		if _f64_abs(_f32_get_g(dst1, i) - 0.4) > 1.0e-4 then return 12 end
		if _f64_abs(_f32_get_b(dst1, i) - 0.6) > 1.0e-4 then return 13 end
		i += 1
	end
	d.step = 2
	if hp.atrous_pass_strip(&d) ~= hp.OK then return 14 end
	i = 0
	while i < 64 do
		if _f64_abs(_f32_get_r(dst1, i) - 0.2) > 1.0e-4 then return 15 end
		i += 1
	end

	// 2. Depth discontinuity preservation.
	_at_fill_beauty(src, 8, 8, 0)
	local y: u32 = 0
	while y < 8 do
		local x: u32 = 0
		while x < 8 do
			if x >= 4 then
				_f32_set(src, (y as u64) * 8 + (x as u64), 0.0, 0.0, 10.0)
			end
			x += 1
		end
		y += 1
	end
	_at_fill_guides(alb, nrm, dep, 8, 8, 0)
	d.step = 1
	if hp.atrous_pass_strip(&d) ~= hp.OK then return 20 end
	y = 0
	while y < 8 do
		local il: u64 = (y as u64) * 8 + 3
		local ir: u64 = (y as u64) * 8 + 4
		if _f64_abs(_f32_get_r(dst1, il) - 10.0) > 1.0e-3 then return 21 end
		if _f64_abs(_f32_get_b(dst1, il)) > 1.0e-3 then return 22 end
		if _f64_abs(_f32_get_r(dst1, ir)) > 1.0e-3 then return 23 end
		if _f64_abs(_f32_get_b(dst1, ir) - 10.0) > 1.0e-3 then return 24 end
		y += 1
	end

	// 3. Normal discontinuity preservation.
	_at_fill_guides(alb, nrm, dep, 8, 8, 1)
	if hp.atrous_pass_strip(&d) ~= hp.OK then return 25 end
	y = 0
	while y < 8 do
		local il2: u64 = (y as u64) * 8 + 3
		local ir2: u64 = (y as u64) * 8 + 4
		if _f64_abs(_f32_get_r(dst1, il2) - 10.0) > 1.0e-3 then return 26 end
		if _f64_abs(_f32_get_b(dst1, il2)) > 1.0e-3 then return 27 end
		if _f64_abs(_f32_get_r(dst1, ir2)) > 1.0e-3 then return 28 end
		if _f64_abs(_f32_get_b(dst1, ir2) - 10.0) > 1.0e-3 then return 29 end
		y += 1
	end

	// 4. Strip-split bit-exact parity on 16x16 patterned image.
	_at_fill_beauty(src, 16, 16, 2)
	_at_fill_guides(alb, nrm, dep, 16, 16, 2)
	d.src_beauty = src
	d.dst_beauty = dst1
	d.width = 16
	d.height = 16
	d.y0 = 0
	d.y1 = 0
	d.step = 1
	if hp.atrous_pass_strip(&d) ~= hp.OK then return 30 end
	d.dst_beauty = dst2
	d.y0 = 0
	d.y1 = 6
	if hp.atrous_pass_strip(&d) ~= hp.OK then return 31 end
	d.y0 = 6
	d.y1 = 16
	if hp.atrous_pass_strip(&d) ~= hp.OK then return 32 end
	if not _bytes_eq(dst1_u, dst2_u, 16 * 16 * 12) then return 33 end

	// 5. Invalid rejection.
	if hp.atrous_pass_strip(nil) ~= hp.ERR_INVALID then return 40 end
	d.width = 0
	if hp.atrous_pass_strip(&d) ~= hp.ERR_INVALID then return 41 end
	d.width = 4
	d.height = 4
	d.y0 = 4
	d.y1 = 3
	if hp.atrous_pass_strip(&d) ~= hp.ERR_INVALID then return 42 end
	d.y0 = 0
	d.y1 = 0
	d.src_beauty = nil
	if hp.atrous_pass_strip(&d) ~= hp.ERR_BUFFER then return 43 end
	return 0
end

export function run_hp_tests(b: *u8): i64
	local rc: i64 = _test_srgb(b)
	if rc ~= 0 then return rc end
	rc = _test_firefly(b)
	if rc ~= 0 then return rc end
	rc = _test_bloom(b)
	if rc ~= 0 then return rc end
	rc = _test_lens(b)
	if rc ~= 0 then return rc end
	return _test_atrous(b)
end

end
EOF

"$HYDRO" check -t portable -I "$ROOT" "$TMP/hp_rt.hydro" >/dev/null
"$HYDRO" compile -t portable -I "$ROOT" "$TMP/hp_rt.hydro" -o "$TMP/hp_rt.asm"

cat > "$TMP/hp_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/math/f64_bits.hydro" as fb
import "std/image/hdr_post.hydro" as hp
import "$TMP/hp_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, bss_scratch
			invoke rt.run_hp_tests
			a0 := r0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit fb.text
emit hp.text
emit rt.text

align 0x1000
text_end:

region bss, nobits
bss_scratch: reserve u8[524288]
end
emit bss
mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/hp_host.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/hp_host.asm" -o "$TMP/hp_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/hp_host.asm" -o "$TMP/hp_a64"
chmod +x "$TMP/hp_x64" "$TMP/hp_a64"

set +e
run_x64 "$TMP/hp_x64"
rc_x64=$?
run_a64 "$TMP/hp_a64"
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

echo "=== ALL std/image/hdr_post TESTS PASSED ==="
