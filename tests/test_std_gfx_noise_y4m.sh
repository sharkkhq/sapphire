#!/usr/bin/env bash
# tests/test_std_gfx_noise_y4m.sh — Dual-Arch (sysv_x64 + aapcs64) runtime suite for
# std/math/noise (deterministic value/fBM/ridged/Voronoi noise) and
# std/video/y4m (streaming YUV4MPEG2 4:2:0 encoder).
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_gfx_noise_y4m.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee (sysv_x64 & aapcs64) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/math/noise.hydro" as noise
import "std/video/y4m.hydro" as y4m
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on sysv_x64 and aapcs64."

echo "=== 2. Layer 1 Freestanding Check ==="
for f in std/math/noise.hydro std/video/y4m.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall/svc/sys_trap (must be Layer 1 freestanding)"
		exit 1
	fi
	if grep -qE '^\s*import\s' "$ROOT/$f"; then
		echo "FAIL: $f contains an import (expected standalone Layer 1)"
		exit 1
	fi
done
echo "PASS: both modules are freestanding with zero OS imports and zero syscalls."

echo "=== 3. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
for f in std/math/noise.hydro std/video/y4m.hydro; do
	OUT="$("$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f")"
	CLEAN="$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)"
	if [ "$CLEAN" -ne 6 ]; then
		echo "$OUT"
		echo "FAIL: $f did not prove cleanly across all 6 ABIs (clean summaries=$CLEAN/6)"
		exit 1
	fi
done
echo "PASS: noise.asm and y4m.asm PROVEN with 0 findings across all 6 ABIs."

echo "=== 4. Dual-Arch Hydro Runtime Vectors (noise + y4m) ==="
cat > "$TMP/gfx_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/math/noise.hydro" as noise
import "std/video/y4m.hydro" as y4m

region text

function fabsd(x: f64): f64
	if x < 0.0 then
		return -x
	end
	return x
end

function clamp_u8(v: i64): u8
	if v < 0 then
		return 0
	end
	if v > 255 then
		return 255
	end
	return v as u8
end

function ref_y(r: i64, g: i64, b: i64): u8
	local y: i64 = (77 * r + 150 * g + 29 * b + 128) >> 8
	return clamp_u8(y)
end

function ref_u(rs: i64, gs: i64, bs: i64): u8
	local u: i64 = 128 + ((128 * bs - 43 * rs - 85 * gs + 512) >> 10)
	return clamp_u8(u)
end

function ref_v(rs: i64, gs: i64, bs: i64): u8
	local v: i64 = 128 + ((128 * rs - 107 * gs - 21 * bs + 512) >> 10)
	return clamp_u8(v)
end

function check_vngrad(px: f64, py: f64, pz: f64): bool
	local g: [3]f64
	local val: f64 = noise.value_noise3_grad(px, py, pz, &g[0])
	local vref: f64 = noise.value_noise3(px, py, pz)
	if fabsd(val - vref) > 1.0e-12 then
		return false
	end
	if g[0] ~= g[0] or g[1] ~= g[1] or g[2] ~= g[2] then
		return false
	end
	local h: f64 = 1.0e-5
	local fdx: f64 = (noise.value_noise3(px + h, py, pz) - noise.value_noise3(px - h, py, pz)) / (2.0 * h)
	local fdy: f64 = (noise.value_noise3(px, py + h, pz) - noise.value_noise3(px, py - h, pz)) / (2.0 * h)
	local fdz: f64 = (noise.value_noise3(px, py, pz + h) - noise.value_noise3(px, py, pz - h)) / (2.0 * h)
	if fabsd(g[0] - fdx) >= 1.0e-5 then
		return false
	end
	if fabsd(g[1] - fdy) >= 1.0e-5 then
		return false
	end
	if fabsd(g[2] - fdz) >= 1.0e-5 then
		return false
	end
	return true
end

function check_fbmgrad(px: f64, py: f64, pz: f64, oct: u32): bool
	local p: [3]f64
	p[0] = px
	p[1] = py
	p[2] = pz
	local g: [3]f64
	local val: f64 = noise.fbm3_grad(&p[0], oct, &g[0])
	local vref: f64 = noise.fbm3(px, py, pz, oct)
	if fabsd(val - vref) > 1.0e-12 then
		return false
	end
	if g[0] ~= g[0] or g[1] ~= g[1] or g[2] ~= g[2] then
		return false
	end
	local h: f64 = 1.0e-5
	local fdx: f64 = (noise.fbm3(px + h, py, pz, oct) - noise.fbm3(px - h, py, pz, oct)) / (2.0 * h)
	local fdy: f64 = (noise.fbm3(px, py + h, pz, oct) - noise.fbm3(px, py - h, pz, oct)) / (2.0 * h)
	local fdz: f64 = (noise.fbm3(px, py, pz + h, oct) - noise.fbm3(px, py, pz - h, oct)) / (2.0 * h)
	if fabsd(g[0] - fdx) >= 1.0e-5 then
		return false
	end
	if fabsd(g[1] - fdy) >= 1.0e-5 then
		return false
	end
	if fabsd(g[2] - fdz) >= 1.0e-5 then
		return false
	end
	return true
end

function bytes_eq(a: *const u8, b: *const u8, n: u64): bool
	local i: u64 = 0
	while i < n do
		if a[i] ~= b[i] then
			return false
		end
		i += 1
	end
	return true
end

function cstr_eq(buf: *const u8, len: i64, str: *const u8): bool
	local i: u64 = 0
	while true do
		local c: u8 = str[i]
		if c == 0 then
			return (i as i64) == len
		end
		if (i as i64) >= len then
			return false
		end
		if buf[i] ~= c then
			return false
		end
		i += 1
	end
end

function check_pattern(w: u32, h: u32): bool
	local src: [256]u8
	local dst: [512]u8
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local off: u32 = (y * w + x) * 3
			local rr: u32 = (x * 53 + y * 17 + 11) & 255
			local gg: u32 = (x * 29 + y * 71 + 37) & 255
			local bb: u32 = (x * 97 + y * 13 + 83) & 255
			src[off as usize] = rr as u8
			src[(off + 1) as usize] = gg as u8
			src[(off + 2) as usize] = bb as u8
			x += 1
		end
		y += 1
	end
	local d: y4m.Y4mFrameDesc = {
		src = &src[0],
		dst = &dst[0],
		dst_cap = 512,
		width = w,
		height = h,
		bpp = 3,
		row_stride = 0,
		_pad = 0
	}
	local n: i64 = y4m.encode_frame(&d)
	local bound: u64 = y4m.frame_bound(w, h)
	if n < 0 or (n as u64) ~= bound then
		return false
	end
	if dst[0] ~= 70 or dst[1] ~= 82 or dst[2] ~= 65 or dst[3] ~= 77 or dst[4] ~= 69 or dst[5] ~= 10 then
		return false
	end
	local yoff: u32 = 6
	local yy: u32 = 0
	while yy < h do
		local xx: u32 = 0
		while xx < w do
			local poff: u32 = (yy * w + xx) * 3
			local r: i64 = src[poff as usize] as i64
			local g: i64 = src[(poff + 1) as usize] as i64
			local b: i64 = src[(poff + 2) as usize] as i64
			if dst[(yoff + yy * w + xx) as usize] ~= ref_y(r, g, b) then
				return false
			end
			xx += 1
		end
		yy += 1
	end
	local cw: u32 = (w / 2) + (w & 1)
	local ch: u32 = (h / 2) + (h & 1)
	local uoff: u32 = yoff + w * h
	local voff: u32 = uoff + cw * ch
	local cy: u32 = 0
	while cy < ch do
		local y0: u32 = cy * 2
		local y1: u32 = y0 + 1
		if y1 >= h then
			y1 = h - 1
		end
		local cx: u32 = 0
		while cx < cw do
			local x0: u32 = cx * 2
			local x1: u32 = x0 + 1
			if x1 >= w then
				x1 = w - 1
			end
			local o00: u32 = (y0 * w + x0) * 3
			local o01: u32 = (y0 * w + x1) * 3
			local o10: u32 = (y1 * w + x0) * 3
			local o11: u32 = (y1 * w + x1) * 3
			local rs: i64 = (src[o00 as usize] as i64) + (src[o01 as usize] as i64) + (src[o10 as usize] as i64) + (src[o11 as usize] as i64)
			local gs: i64 = (src[(o00 + 1) as usize] as i64) + (src[(o01 + 1) as usize] as i64) + (src[(o10 + 1) as usize] as i64) + (src[(o11 + 1) as usize] as i64)
			local bs: i64 = (src[(o00 + 2) as usize] as i64) + (src[(o01 + 2) as usize] as i64) + (src[(o10 + 2) as usize] as i64) + (src[(o11 + 2) as usize] as i64)
			local ci: u32 = cy * cw + cx
			if dst[(uoff + ci) as usize] ~= ref_u(rs, gs, bs) then
				return false
			end
			if dst[(voff + ci) as usize] ~= ref_v(rs, gs, bs) then
				return false
			end
			cx += 1
		end
		cy += 1
	end
	return true
end

function c_len_str(s: *const u8): u64
	local n: u64 = 0
	while s[n] ~= 0 do
		n += 1
	end
	return n
end

function check_y4m_roundtrip(w: u32, h: u32, bpp: u32, stride_in: u32): u64
	local src: [2048]u8
	local stream: [2048]u8
	local dec: [2048]u8
	local hd: y4m.Y4mHeaderDesc = {
		dst = &stream[0],
		dst_cap = 2048,
		width = w,
		height = h,
		fps_num = 30,
		fps_den = 1
	}
	local hlen: i64 = y4m.write_header(&hd)
	if hlen <= 0 then return 1 end
	local total: u64 = hlen as u64
	local f: u32 = 0
	while f < 3 do
		local yy: u32 = 0
		while yy < h do
			local xx: u32 = 0
			while xx < w do
				local bx: u32 = xx / 2
				local by: u32 = yy / 2
				local rr: u8 = ((bx * 37 + by * 53 + f * 71 + 11) & 255) as u8
				local gg: u8 = ((bx * 29 + by * 61 + f * 43 + 37) & 255) as u8
				local bb: u8 = ((bx * 97 + by * 17 + f * 83 + 83) & 255) as u8
				local so: u64 = ((yy as u64) * (w as u64) + (xx as u64)) * (bpp as u64)
				src[so] = rr
				src[so + 1] = gg
				src[so + 2] = bb
				if bpp == 4 then
					src[so + 3] = 0x5A
				end
				xx += 1
			end
			yy += 1
		end
		local fd: y4m.Y4mFrameDesc = {
			src = &src[0],
			dst = &stream[total],
			dst_cap = 2048 - total,
			width = w,
			height = h,
			bpp = bpp,
			row_stride = 0,
			_pad = 0
		}
		local flen: i64 = y4m.encode_frame(&fd)
		if flen <= 0 then return 2 end
		if (flen as u64) ~= y4m.frame_bound(w, h) then return 3 end
		total += flen as u64
		f += 1
	end
	if not y4m.probe(&stream[0], total) then return 4 end
	if y4m.probe(&stream[0], 9) then return 5 end
	if y4m.probe(nil, total) then return 6 end
	local saved0: u8 = stream[0]
	stream[0] = 88
	if y4m.probe(&stream[0], total) then return 7 end
	stream[0] = saved0

	local info: y4m.Y4mInfo
	local gh: i64 = y4m.decode_header(&stream[0], total, &info)
	if gh ~= hlen then return 8 end
	if info.width ~= w or info.height ~= h then return 9 end
	if info.fps_num ~= 30 or info.fps_den ~= 1 then return 10 end
	if info.header_len ~= (hlen as u64) or info.chroma ~= 0 or info.interlace ~= 0 then return 11 end

	local cw: u32 = (w / 2) + (w & 1)
	local ch: u32 = (h / 2) + (h & 1)
	local stride_eff: u32 = stride_in
	if stride_eff == 0 then
		stride_eff = w * bpp
	end
	local pos: u64 = hlen as u64
	f = 0
	while f < 3 do
		local i: u64 = 0
		while i < 2048 do
			dec[i] = 0xA5
			i += 1
		end
		local d: y4m.Y4mDecodeDesc = {
			src = &stream[pos],
			src_len = total - pos,
			dst = &dec[0],
			dst_cap = 2048,
			width = w,
			height = h,
			bpp = bpp,
			row_stride = stride_in
		}
		local dn: i64 = y4m.decode_frame(&d)
		if dn ~= (y4m.frame_bound(w, h) as i64) then return 12 end
		local yoff: u64 = pos + 6
		local uoff: u64 = yoff + (w as u64) * (h as u64)
		local voff: u64 = uoff + (cw as u64) * (ch as u64)
		local yy2: u32 = 0
		while yy2 < h do
			local xx2: u32 = 0
			while xx2 < w do
				local ci: u64 = ((yy2 / 2) as u64) * (cw as u64) + ((xx2 / 2) as u64)
				local yv: i64 = stream[yoff + (yy2 as u64) * (w as u64) + (xx2 as u64)] as i64
				local cb: i64 = (stream[uoff + ci] as i64) - 128
				local cr: i64 = (stream[voff + ci] as i64) - 128
				local er: i64 = yv + ((359 * cr + 128) >> 8)
				local eg: i64 = yv - ((88 * cb + 183 * cr + 128) >> 8)
				local eb: i64 = yv + ((454 * cb + 128) >> 8)
				if er < 0 then er = 0 elseif er > 255 then er = 255 end
				if eg < 0 then eg = 0 elseif eg > 255 then eg = 255 end
				if eb < 0 then eb = 0 elseif eb > 255 then eb = 255 end
				local doff: u64 = (yy2 as u64) * (stride_eff as u64) + (xx2 as u64) * (bpp as u64)
				if dec[doff] ~= (er as u8) or dec[doff + 1] ~= (eg as u8) or dec[doff + 2] ~= (eb as u8) then
					return 13
				end
				if bpp == 4 and dec[doff + 3] ~= 255 then return 14 end
				local bx2: u32 = xx2 / 2
				local by2: u32 = yy2 / 2
				local orr: i64 = ((bx2 * 37 + by2 * 53 + f * 71 + 11) & 255) as i64
				local ogg: i64 = ((bx2 * 29 + by2 * 61 + f * 43 + 37) & 255) as i64
				local obb: i64 = ((bx2 * 97 + by2 * 17 + f * 83 + 83) & 255) as i64
				local dr: i64 = (dec[doff] as i64) - orr
				if dr < 0 then dr = -dr end
				if dr > 2 then return 15 end
				local dg: i64 = (dec[doff + 1] as i64) - ogg
				if dg < 0 then dg = -dg end
				if dg > 2 then return 16 end
				local db: i64 = (dec[doff + 2] as i64) - obb
				if db < 0 then db = -db end
				if db > 2 then return 17 end
				xx2 += 1
			end
			yy2 += 1
		end
		pos += dn as u64
		f += 1
	end
	if pos ~= total then return 18 end
	return 0
end

function _test_y4m_decode(): u64
	local rc: u64 = check_y4m_roundtrip(17, 13, 3, 0)
	if rc ~= 0 then return 200 + rc end
	rc = check_y4m_roundtrip(17, 13, 4, 17 * 4 + 8)
	if rc ~= 0 then return 230 + rc end

	local info: y4m.Y4mInfo
	local ok1: *const u8 = "YUV4MPEG2 W2 H2 F24:1 C420\n"
	local ok1len: u64 = c_len_str(ok1)
	if y4m.decode_header(ok1, ok1len, &info) ~= (ok1len as i64) then return 260 end
	if info.width ~= 2 or info.height ~= 2 or info.fps_num ~= 24 or info.fps_den ~= 1 then return 261 end
	if info.chroma ~= 0 or info.interlace ~= 0 or info.header_len ~= ok1len then return 262 end

	local ok2: *const u8 = "YUV4MPEG2 W4 H6 F25:2 It C420paldv XFOO=1\n"
	local ok2len: u64 = c_len_str(ok2)
	if y4m.decode_header(ok2, ok2len, &info) ~= (ok2len as i64) then return 263 end
	if info.width ~= 4 or info.height ~= 6 or info.fps_num ~= 25 or info.fps_den ~= 2 then return 264 end
	if info.interlace ~= 1 or info.chroma ~= 0 then return 265 end

	local ok3: *const u8 = "YUV4MPEG2 W8 H9 F60:1 Ib C420mpeg2\n"
	local ok3len: u64 = c_len_str(ok3)
	if y4m.decode_header(ok3, ok3len, &info) ~= (ok3len as i64) then return 266 end
	if info.interlace ~= 2 then return 267 end

	local b1: *const u8 = "YUV4MPEG2 W2 H2 F30:1 Ip C422\n"
	if y4m.decode_header(b1, c_len_str(b1), &info) >= 0 then return 268 end
	local b2: *const u8 = "YUV4MPEG2 W0 H2 F30:1 Ip C420\n"
	if y4m.decode_header(b2, c_len_str(b2), &info) >= 0 then return 269 end
	local b3: *const u8 = "YUV4MPEG2 W2 H0 F30:1 Ip C420\n"
	if y4m.decode_header(b3, c_len_str(b3), &info) >= 0 then return 270 end
	local b4: *const u8 = "YUV4MPEG2 W4294967296 H2 F30:1 Ip C420\n"
	if y4m.decode_header(b4, c_len_str(b4), &info) >= 0 then return 271 end
	local b5: *const u8 = "YUV4MPEG2 W2 H2 F30:0 Ip C420\n"
	if y4m.decode_header(b5, c_len_str(b5), &info) >= 0 then return 272 end
	local b6: *const u8 = "YUV4MPEG2 W2 H2 F30:1 Ip C420"
	if y4m.decode_header(b6, c_len_str(b6), &info) >= 0 then return 273 end
	local b7: *const u8 = "YUV4MPEG2 W2 H2 Ip C420\n"
	if y4m.decode_header(b7, c_len_str(b7), &info) >= 0 then return 274 end
	if y4m.decode_header(nil, 32, &info) >= 0 then return 275 end
	if y4m.decode_header(ok1, ok1len, nil) >= 0 then return 276 end

	// decode_frame negative / bounds rejection
	local fsrc: [12]u8
	for i in 0 ..< (12 as u64) do
		fsrc[i] = ((i * 21 + 7) & 255) as u8
	end
	local fbuf: [64]u8
	local fd: y4m.Y4mFrameDesc = {
		src = &fsrc[0],
		dst = &fbuf[0],
		dst_cap = 64,
		width = 2,
		height = 2,
		bpp = 3,
		row_stride = 0,
		_pad = 0
	}
	if y4m.encode_frame(&fd) ~= 12 then return 280 end
	local out: [64]u8
	local dd: y4m.Y4mDecodeDesc = {
		src = &fbuf[0],
		src_len = 12,
		dst = &out[0],
		dst_cap = 64,
		width = 2,
		height = 2,
		bpp = 3,
		row_stride = 0
	}
	if y4m.decode_frame(nil) ~= -1 then return 281 end
	if y4m.decode_frame(&dd) ~= 12 then return 282 end
	dd.src_len = 11
	if y4m.decode_frame(&dd) ~= -2 then return 283 end
	dd.src_len = 3
	if y4m.decode_frame(&dd) ~= -2 then return 284 end
	dd.src_len = 12
	dd.src = nil
	if y4m.decode_frame(&dd) ~= -1 then return 285 end
	dd.src = &fbuf[0]
	dd.dst = nil
	if y4m.decode_frame(&dd) ~= -1 then return 286 end
	dd.dst = &out[0]
	dd.width = 0
	if y4m.decode_frame(&dd) ~= -1 then return 287 end
	dd.width = 2
	dd.height = 0
	if y4m.decode_frame(&dd) ~= -1 then return 288 end
	dd.height = 2
	dd.bpp = 2
	if y4m.decode_frame(&dd) ~= -1 then return 289 end
	dd.bpp = 3
	dd.row_stride = 5
	if y4m.decode_frame(&dd) ~= -1 then return 290 end
	dd.row_stride = 0
	dd.dst_cap = 11
	if y4m.decode_frame(&dd) ~= -4 then return 291 end
	dd.dst_cap = 64
	local s0: u8 = fbuf[0]
	fbuf[0] = 88
	if y4m.decode_frame(&dd) ~= -1 then return 292 end
	fbuf[0] = s0
	local s5: u8 = fbuf[5]
	fbuf[5] = 88
	if y4m.decode_frame(&dd) ~= -1 then return 293 end
	fbuf[5] = s5

	// Frame parameters up to '\n' are accepted and skipped.
	local pbuf: [32]u8
	local pstr: *const u8 = "FRAME XTEST=1\n"
	local plen: u64 = c_len_str(pstr)
	local pi: u64 = 0
	while pi < plen do
		pbuf[pi] = pstr[pi]
		pi += 1
	end
	pbuf[plen] = 128
	pbuf[plen + 1] = 128
	pbuf[plen + 2] = 128
	pbuf[plen + 3] = 128
	pbuf[plen + 4] = 128
	pbuf[plen + 5] = 128
	dd.src = &pbuf[0]
	dd.src_len = plen + 6
	dd.dst = &out[0]
	dd.dst_cap = 64
	dd.width = 2
	dd.height = 2
	dd.bpp = 3
	dd.row_stride = 0
	if y4m.decode_frame(&dd) ~= ((plen + 6) as i64) then return 294 end
	for i in 0 ..< (12 as u64) do
		if out[i] ~= 128 then return 295 end
	end
	dd.src_len = 7
	if y4m.decode_frame(&dd) ~= -2 then return 296 end

	return 0
end

export function run_gfx_tests(): u64
	local nan: f64 = 0.0 / 0.0
	local pinf: f64 = 1.0 / 0.0

	// ---- hash3 ----
	local h0: f64 = noise.hash3(0, 0, 0)
	if h0 < 0.0 or h0 >= 1.0 or h0 ~= h0 then return 1 end
	if noise.hash3(0, 0, 0) ~= h0 then return 2 end
	if noise.hash3(1, 2, 3) == noise.hash3(1, 2, 4) then return 3 end
	local ix: i64 = -3
	while ix <= 3 do
		local iy: i64 = -2
		while iy <= 2 do
			local iz: i64 = -1
			while iz <= 1 do
				local hh: f64 = noise.hash3(ix, iy, iz)
				if hh < 0.0 or hh >= 1.0 or hh ~= hh then return 4 end
				iz += 1
			end
			iy += 1
		end
		ix += 1
	end
	local imin: i64 = -9223372036854775807 - 1
	local imax: i64 = 9223372036854775807
	local hx: f64 = noise.hash3(imin, imax, -1)
	if hx < 0.0 or hx >= 1.0 or hx ~= hx then return 5 end

	// ---- smoothstep ----
	if noise.smoothstep(0.0, 1.0, 0.0) ~= 0.0 then return 6 end
	if noise.smoothstep(0.0, 1.0, 1.0) ~= 1.0 then return 7 end
	if fabsd(noise.smoothstep(0.0, 1.0, 0.5) - 0.5) > 1.0e-12 then return 8 end
	if noise.smoothstep(0.0, 1.0, -3.0) ~= 0.0 then return 9 end
	if noise.smoothstep(0.0, 1.0, 3.0) ~= 1.0 then return 10 end
	if noise.smoothstep(2.0, 2.0, 2.0) ~= 0.0 then return 11 end
	if noise.smoothstep(0.0, 1.0, nan) ~= 0.0 then return 12 end
	if noise.smoothstep(0.0, 1.0, 0.25) < 0.0 or noise.smoothstep(0.0, 1.0, 0.25) > 1.0 then return 13 end
	if noise.smoothstep(1.0, 0.0, 0.25) < 0.0 or noise.smoothstep(1.0, 0.0, 0.25) > 1.0 then return 14 end
	if noise.smoothstep(0.0, pinf, pinf) ~= 0.0 then return 101 end
	if noise.smoothstep(-pinf, pinf, 0.0) ~= 0.0 then return 102 end
	if noise.smoothstep(0.0, 1.0, pinf) ~= 1.0 then return 103 end
	if noise.smoothstep(0.0, 1.0, -pinf) ~= 0.0 then return 104 end

	// ---- value_noise3 ----
	local vn: f64 = noise.value_noise3(1.23, -4.56, 7.89)
	if vn < 0.0 or vn > 1.0 or vn ~= vn then return 15 end
	if noise.value_noise3(1.23, -4.56, 7.89) ~= vn then return 16 end
	local vx: f64 = -2.0
	while vx <= 2.0 do
		local nv: f64 = noise.value_noise3(vx, vx * 0.5 - 0.3, -vx * 0.25 + 1.1)
		if nv < 0.0 or nv > 1.0 or nv ~= nv then return 17 end
		vx += 0.25
	end
	if noise.value_noise3(nan, 0.0, 0.0) ~= 0.0 then return 18 end
	if noise.value_noise3(0.0, pinf, 0.0) ~= 0.0 then return 19 end

	// ---- value_noise3_grad ----
	if not check_vngrad(1.234, -2.345, 0.678) then return 20 end
	if not check_vngrad(0.5, 0.5, 0.5) then return 21 end
	if not check_vngrad(-3.7, 4.2, -0.9) then return 22 end
	local vng: f64 = noise.value_noise3_grad(0.3, 0.4, 0.5, nil)
	if vng ~= noise.value_noise3(0.3, 0.4, 0.5) then return 23 end

	// ---- fbm3 ----
	local big_oct: u32 = 0xffffffff
	if noise.fbm3(1.0, 2.0, 3.0, 0) ~= 0.0 then return 24 end
	local fb: f64 = noise.fbm3(1.1, 2.2, 3.3, 5)
	if fb < 0.0 or fb > 1.0 or fb ~= fb then return 25 end
	if noise.fbm3(1.1, 2.2, 3.3, 5) ~= fb then return 26 end
	local fbig: f64 = noise.fbm3(0.25, 0.5, 0.75, big_oct)
	if fbig < 0.0 or fbig > 1.0 or fbig ~= fbig then return 27 end
	if noise.fbm3(1.1, 2.2, 3.3, 1) < 0.0 or noise.fbm3(1.1, 2.2, 3.3, 1) > 1.0 then return 28 end

	// ---- fbm3_grad ----
	if not check_fbmgrad(1.234, -2.345, 0.678, 4) then return 29 end
	if not check_fbmgrad(-0.37, 1.91, 2.14, 5) then return 30 end
	local gz: [3]f64
	gz[0] = 9.0
	gz[1] = 9.0
	gz[2] = 9.0
	local p: [3]f64
	p[0] = 0.3
	p[1] = -0.7
	p[2] = 1.2
	if noise.fbm3_grad(nil, 4, &gz[0]) ~= 0.0 then return 31 end
	if gz[0] ~= 0.0 or gz[1] ~= 0.0 or gz[2] ~= 0.0 then return 32 end
	gz[0] = 9.0
	gz[1] = 9.0
	gz[2] = 9.0
	if noise.fbm3_grad(&p[0], 0, &gz[0]) ~= 0.0 then return 33 end
	if gz[0] ~= 0.0 or gz[1] ~= 0.0 or gz[2] ~= 0.0 then return 34 end
	if noise.fbm3_grad(&p[0], 4, nil) ~= noise.fbm3(0.3, -0.7, 1.2, 4) then return 35 end
	local fgbig: f64 = noise.fbm3_grad(&p[0], big_oct, &gz[0])
	if fgbig < 0.0 or fgbig > 1.0 or fgbig ~= fgbig then return 105 end
	if gz[0] ~= gz[0] or gz[1] ~= gz[1] or gz[2] ~= gz[2] then return 106 end

	// ---- ridged_fbm3 ----
	if noise.ridged_fbm3(0.1, 0.2, 0.3, 0) ~= 0.0 then return 36 end
	local rb: f64 = noise.ridged_fbm3(0.1, 0.2, 0.3, 6)
	if rb < 0.0 or rb > 1.0 or rb ~= rb then return 37 end
	if noise.ridged_fbm3(0.1, 0.2, 0.3, 6) ~= rb then return 38 end
	local rbig: f64 = noise.ridged_fbm3(0.25, 0.5, 0.75, big_oct)
	if rbig < 0.0 or rbig > 1.0 or rbig ~= rbig then return 39 end

	// ---- voronoi3 ----
	local vo: f64 = noise.voronoi3(1.2, -3.4, 5.6)
	if vo < 0.0 or vo > 1.7320508075688772 + 1.0e-6 or vo ~= vo then return 40 end
	if noise.voronoi3(1.2, -3.4, 5.6) ~= vo then return 41 end
	if noise.voronoi3(nan, 0.0, 0.0) ~= 0.0 then return 42 end
	local gx: f64 = -1.0
	while gx <= 1.0 do
		local vv: f64 = noise.voronoi3(gx, gx * 0.5 + 0.2, -gx * 0.75 + 0.4)
		if vv < 0.0 or vv > 1.7320508075688772 + 1.0e-6 or vv ~= vv then return 43 end
		gx += 0.5
	end

	// ---- y4m header_bound / frame_bound ----
	if y4m.header_bound() ~= 128 then return 50 end
	if y4m.frame_bound(0, 5) ~= 0 then return 51 end
	if y4m.frame_bound(5, 0) ~= 0 then return 52 end
	if y4m.frame_bound(0xffffffff, 0xffffffff) ~= 0 then return 53 end
	if y4m.frame_bound(3, 3) ~= 23 then return 54 end
	if y4m.frame_bound(5, 4) ~= 38 then return 55 end
	if y4m.frame_bound(2, 2) ~= 12 then return 56 end

	// ---- y4m header writing ----
	local hbuf: [128]u8
	local hd: y4m.Y4mHeaderDesc = {
		dst = &hbuf[0],
		dst_cap = 128,
		width = 3,
		height = 3,
		fps_num = 30,
		fps_den = 0
	}
	local hn: i64 = y4m.write_header(&hd)
	if hn ~= 56 then return 57 end
	if not cstr_eq(&hbuf[0], hn, "YUV4MPEG2 W3 H3 F30:1 Ip A1:1 C420jpeg XCOLORRANGE=FULL\n") then return 58 end
	hd.dst_cap = 55
	if y4m.write_header(&hd) ~= -4 then return 59 end
	hd.dst_cap = 56
	if y4m.write_header(&hd) ~= 56 then return 60 end
	hd.dst_cap = 128
	hd.width = 640
	hd.height = 480
	hd.fps_num = 60
	hd.fps_den = 1
	local hn2: i64 = y4m.write_header(&hd)
	if hn2 ~= 60 then return 61 end
	if not cstr_eq(&hbuf[0], hn2, "YUV4MPEG2 W640 H480 F60:1 Ip A1:1 C420jpeg XCOLORRANGE=FULL\n") then return 62 end
	hd.dst = nil
	if y4m.write_header(&hd) ~= -1 then return 63 end
	hd.dst = &hbuf[0]
	hd.width = 0
	if y4m.write_header(&hd) ~= -1 then return 64 end
	hd.width = 3
	hd.height = 0
	if y4m.write_header(&hd) ~= -1 then return 65 end
	hd.height = 3
	hd.fps_num = 0
	if y4m.write_header(&hd) ~= -1 then return 66 end
	if y4m.write_header(nil) ~= -1 then return 67 end

	// ---- y4m solid colors (black, white, red, green, blue) ----
	local cin: [15]u8
	cin[0] = 0
	cin[1] = 0
	cin[2] = 0
	cin[3] = 255
	cin[4] = 255
	cin[5] = 255
	cin[6] = 255
	cin[7] = 0
	cin[8] = 0
	cin[9] = 0
	cin[10] = 255
	cin[11] = 0
	cin[12] = 0
	cin[13] = 0
	cin[14] = 255
	local cout: [15]u8
	cout[0] = 0
	cout[1] = 128
	cout[2] = 128
	cout[3] = 255
	cout[4] = 128
	cout[5] = 128
	cout[6] = 77
	cout[7] = 85
	cout[8] = 255
	cout[9] = 149
	cout[10] = 43
	cout[11] = 21
	cout[12] = 29
	cout[13] = 255
	cout[14] = 107
	local ssrc: [16]u8
	local sdst: [64]u8
	local ci: u32 = 0
	while ci < 5 do
		local k: u32 = 0
		while k < 4 do
			ssrc[(k * 3) as usize] = cin[(ci * 3) as usize]
			ssrc[(k * 3 + 1) as usize] = cin[(ci * 3 + 1) as usize]
			ssrc[(k * 3 + 2) as usize] = cin[(ci * 3 + 2) as usize]
			k += 1
		end
		local sd: y4m.Y4mFrameDesc = {
			src = &ssrc[0],
			dst = &sdst[0],
			dst_cap = 64,
			width = 2,
			height = 2,
			bpp = 3,
			row_stride = 0,
			_pad = 0
		}
		local sn: i64 = y4m.encode_frame(&sd)
		if sn ~= 12 then return 70 end
		if sdst[0] ~= 70 or sdst[1] ~= 82 or sdst[2] ~= 65 or sdst[3] ~= 77 or sdst[4] ~= 69 or sdst[5] ~= 10 then return 71 end
		local j: u32 = 0
		while j < 4 do
			if sdst[(6 + j) as usize] ~= cout[(ci * 3) as usize] then return 72 end
			j += 1
		end
		if sdst[10] ~= cout[(ci * 3 + 1) as usize] then return 73 end
		if sdst[11] ~= cout[(ci * 3 + 2) as usize] then return 74 end
		ci += 1
	end

	// ---- y4m odd-dimension patterns (3x3 and 5x4) ----
	if not check_pattern(3, 3) then return 80 end
	if not check_pattern(5, 4) then return 81 end
	if not check_pattern(4, 5) then return 82 end
	if not check_pattern(1, 1) then return 83 end

	// ---- y4m nonzero row_stride vs tight packed ----
	local s_stride: [3 * 20]u8
	local s_packed: [27]u8
	local sy: u32 = 0
	while sy < 3 do
		local sx: u32 = 0
		while sx < 3 do
			local r: u8 = ((sx * 53 + sy * 17 + 11) & 255) as u8
			local g: u8 = ((sx * 29 + sy * 71 + 37) & 255) as u8
			local b: u8 = ((sx * 97 + sy * 13 + 83) & 255) as u8
			s_stride[(sy * 20 + sx * 3) as usize] = r
			s_stride[(sy * 20 + sx * 3 + 1) as usize] = g
			s_stride[(sy * 20 + sx * 3 + 2) as usize] = b
			s_packed[(sy * 9 + sx * 3) as usize] = r
			s_packed[(sy * 9 + sx * 3 + 1) as usize] = g
			s_packed[(sy * 9 + sx * 3 + 2) as usize] = b
			sx += 1
		end
		sy += 1
	end
	local out_s: [64]u8
	local out_p: [64]u8
	local ds: y4m.Y4mFrameDesc = {
		src = &s_stride[0],
		dst = &out_s[0],
		dst_cap = 64,
		width = 3,
		height = 3,
		bpp = 3,
		row_stride = 20,
		_pad = 0
	}
	local dp: y4m.Y4mFrameDesc = {
		src = &s_packed[0],
		dst = &out_p[0],
		dst_cap = 64,
		width = 3,
		height = 3,
		bpp = 3,
		row_stride = 0,
		_pad = 0
	}
	local ns: i64 = y4m.encode_frame(&ds)
	local np: i64 = y4m.encode_frame(&dp)
	if ns ~= 23 or np ~= 23 then return 84 end
	if not bytes_eq(&out_s[0], &out_p[0], 23) then return 85 end

	// ---- y4m RGBA bpp=4 ignores alpha and matches RGB bpp=3 ----
	local s_rgba: [5 * 4 * 4]u8
	local s_rgb: [5 * 4 * 3]u8
	local ry: u32 = 0
	while ry < 4 do
		local rx: u32 = 0
		while rx < 5 do
			local r: u8 = ((rx * 41 + ry * 23 + 5) & 255) as u8
			local g: u8 = ((rx * 67 + ry * 31 + 19) & 255) as u8
			local b: u8 = ((rx * 13 + ry * 89 + 71) & 255) as u8
			local ao: u32 = (ry * 5 + rx) * 3
			s_rgb[ao as usize] = r
			s_rgb[(ao + 1) as usize] = g
			s_rgb[(ao + 2) as usize] = b
			local a4: u32 = (ry * 5 + rx) * 4
			s_rgba[a4 as usize] = r
			s_rgba[(a4 + 1) as usize] = g
			s_rgba[(a4 + 2) as usize] = b
			s_rgba[(a4 + 3) as usize] = ((rx * 7 + ry * 11) & 255) as u8
			rx += 1
		end
		ry += 1
	end
	local out_rgba: [128]u8
	local out_rgb: [128]u8
	local d4: y4m.Y4mFrameDesc = {
		src = &s_rgba[0],
		dst = &out_rgba[0],
		dst_cap = 128,
		width = 5,
		height = 4,
		bpp = 4,
		row_stride = 0,
		_pad = 0
	}
	local d3: y4m.Y4mFrameDesc = {
		src = &s_rgb[0],
		dst = &out_rgb[0],
		dst_cap = 128,
		width = 5,
		height = 4,
		bpp = 3,
		row_stride = 0,
		_pad = 0
	}
	local n4: i64 = y4m.encode_frame(&d4)
	local n3: i64 = y4m.encode_frame(&d3)
	if n4 ~= 38 or n3 ~= 38 then return 86 end
	if not bytes_eq(&out_rgba[0], &out_rgb[0], 38) then return 87 end

	// ---- y4m negative / bounds rejection ----
	local nsrc: [16]u8
	local ndst: [64]u8
	local nd: y4m.Y4mFrameDesc = {
		src = &nsrc[0],
		dst = &ndst[0],
		dst_cap = 64,
		width = 2,
		height = 2,
		bpp = 3,
		row_stride = 0,
		_pad = 0
	}
	if y4m.encode_frame(nil) ~= -1 then return 90 end
	nd.src = nil
	if y4m.encode_frame(&nd) ~= -1 then return 91 end
	nd.src = &nsrc[0]
	nd.dst = nil
	if y4m.encode_frame(&nd) ~= -1 then return 92 end
	nd.dst = &ndst[0]
	nd.width = 0
	if y4m.encode_frame(&nd) ~= -1 then return 93 end
	nd.width = 2
	nd.height = 0
	if y4m.encode_frame(&nd) ~= -1 then return 94 end
	nd.height = 2
	nd.bpp = 2
	if y4m.encode_frame(&nd) ~= -1 then return 95 end
	nd.bpp = 5
	if y4m.encode_frame(&nd) ~= -1 then return 96 end
	nd.bpp = 3
	nd.row_stride = 5
	if y4m.encode_frame(&nd) ~= -1 then return 97 end
	nd.row_stride = 0
	nd.dst_cap = 11
	if y4m.encode_frame(&nd) ~= -4 then return 98 end
	nd.dst_cap = 12
	if y4m.encode_frame(&nd) ~= 12 then return 99 end
	nd.width = 0xffffffff
	nd.height = 0xffffffff
	nd.dst_cap = 64
	if y4m.encode_frame(&nd) ~= -1 then return 100 end

	// ---- y4m bidirectional decoder (streaming + odd dims + malformed rejection) ----
	local yrc: u64 = _test_y4m_decode()
	if yrc ~= 0 then return yrc end

	return 0
end

end
EOF

"$HYDRO" check -t portable -I "$ROOT" "$TMP/gfx_rt.hydro" >/dev/null
"$HYDRO" compile -t portable --reproducible -I "$ROOT" "$TMP/gfx_rt.hydro" -o "$TMP/gfx_rt.asm"

cat > "$TMP/gfx_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/math/noise.hydro" as noise
import "std/video/y4m.hydro" as y4m
import "$TMP/gfx_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke rt.run_gfx_tests
			a0 := r0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit noise.text
emit y4m.text
emit y4m.rodata
emit rt.text
emit rt.rodata
text_end:
align 0x1000
mem_end = text_end + 0x1000
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/gfx_host.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/gfx_host.asm" -o "$TMP/gfx_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/gfx_host.asm" -o "$TMP/gfx_a64"
chmod +x "$TMP/gfx_x64" "$TMP/gfx_a64"

set +e
run_x64 "$TMP/gfx_x64"
rc_x64=$?
run_a64 "$TMP/gfx_a64"
rc_a64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 runtime suite failed with code $rc_x64"
	exit 1
fi
echo "PASS: sysv_x64 runtime suite (noise + y4m) PASS"
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 runtime suite failed with code $rc_a64"
	exit 1
fi
echo "PASS: aapcs64 runtime suite (noise + y4m) PASS"

echo "=== ALL STD/GFX NOISE + Y4M TESTS PASSED! ==="
