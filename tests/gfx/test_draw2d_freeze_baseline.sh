#!/usr/bin/env bash
# tests/gfx/test_draw2d_freeze_baseline.sh — Section 2.1 Draw2D Behavior Freeze Oracle & Benchmark
# Exercises all 12 std/draw2d/*.hydro modules plus GLYF3, Icon, and VEX rasterization across:
#   - empty & clipped rectangles (zero/negative dims, out-of-bounds, partial clip + guard pixels)
#   - odd strides (non-multiple-of-4/16 row strides with sentinel padding verification)
#   - alpha boundaries (0, 1, 127, 128, 254, 255; premultiplied & straight)
#   - overlapping blits (all 4 shift directions on same surface, opaque & premul)
#   - glyphs (GLYF3 + draw2d), icons (icon.hydro + alpha_mask), VEX rasterization (std/vex + draw2d)
#   - blur, sdf, surface, tonemap, atlas, color, geom, motion
#   - scalar vs accelerated (pixel / pixel_dispatch SSE2/NEON/AVX2) parity & representative timings
# Verifies bit-for-bit identical FNV-1a 64-bit hashes across sysv_x64 (SSE2 & AVX2) and aapcs64 (NEON).
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_draw2d_freeze_baseline.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export PYTHONDONTWRITEBYTECODE=1

# Build deterministic GLYF3 face + atlas page from examples/glyf/signal.glyft
python3 -m tools.glyf build examples/glyf/signal.glyft -o "$TMP/signal.glyf"
python3 -m tools.glyf atlas "$TMP/signal.glyf" --format a4 --padding 1 --width 65 --ppem 20 --packed -o "$TMP/page.glyfa"

cat > "$TMP/baseline.hydro" <<'EOF'
module_version 1, 0, 0

import "std/draw2d/atlas.hydro" as atlas
import "std/draw2d/blit.hydro" as blit
import "std/draw2d/blur.hydro" as blur
import "std/draw2d/color.hydro" as color
import "std/draw2d/geom.hydro" as geom
import "std/draw2d/icon.hydro" as icon
import "std/draw2d/motion.hydro" as motion
import "std/draw2d/pixel.hydro" as px
import "std/draw2d/pixel_dispatch.hydro" as pxd
import "std/draw2d/sdf.hydro" as sdf
import "std/draw2d/surface.hydro" as surfmod
import "std/draw2d/tonemap.hydro" as tonemap
import "std/font/glyf3.hydro" as glyf3
import "std/font/glyf3_draw.hydro" as glyf3_draw
import "std/bifrost/surface.hydro" as bfsurf
import "std/bifrost/color.hydro" as bfcolor
import "std/vex/vex.hydro" as vex
import "std/os/time.asm" as ostime

const FNV_OFFSET: u64 = 0xcbf29ce484222325
const FNV_PRIME: u64 = 0x100000001b3
const FEAT_AVX2: u64 = 8 // matches std/arch/cpu.asm FEAT_AVX2 (asserted in main.asm)

export struct HostAccel
	has_avx2: u32
	_pad: u32
	rgba8_to_f32_avx2: function(dst: *f32, src: *const u8, n: u64)
	f32_to_rgba8_avx2: function(dst: *u8, src: *const f32, n: u64)
	mat3x3_avx2: function(dst: *f32, src: *const f32, mat: *const f32, n: u64)
	write_stdout: function(p: *const u8, n: usize)
end

export struct BenchBuffers
	pix_a: *u32
	pix_b: *u32
	pix_c: *u32
	f32_a: *f32
	f32_b: *f32
	scratch: *u8
	scratch_len: u64
	glyf_data: *const u8
	glyf_len: u64
	page_data: *const u8
	page_len: u64
	vex_src: *const u8
	vex_len: u64
	accel: *const HostAccel
end

region text
	function fnv_bytes(h_in: u64, data: *const u8, len: u64): u64
		local h = h_in
		for i in 0 as u64 ..< len do
			h = (h ^ (data[i] as u64)) * FNV_PRIME
		end
		return h
	end

	function fnv_u32_arr(h_in: u64, data: *const u32, count: u64): u64
		return fnv_bytes(h_in, data as *const u8, count * 4)
	end

	function fnv_u64(h_in: u64, v: u64): u64
		local tmp: [1]u64
		tmp[0] = v
		return fnv_bytes(h_in, &tmp[0] as *const u8, 8)
	end

	function fnv_u32(h_in: u64, v: u32): u64
		local tmp: [1]u32
		tmp[0] = v
		return fnv_bytes(h_in, &tmp[0] as *const u8, 4)
	end

	function write_str(acc: *const HostAccel, p: *const u8, n: usize)
		local fn_w = acc.write_stdout
		fn_w(p, n)
	end

	function write_hex64(acc: *const HostAccel, v: u64)
		local buf: [16]u8
		for i in 0 as usize ..< 16 do
			local shift = (60 - i * 4) as u64
			local nib = ((v >> shift) & 15) as u8
			if nib < 10 then buf[i] = (48 + nib) as u8 else buf[i] = (87 + nib) as u8 end
		end
		write_str(acc, &buf[0], 16)
	end

	function write_u64_dec(acc: *const HostAccel, v: u64)
		local buf: [24]u8
		if v == 0 then
			buf[0] = 48
			write_str(acc, &buf[0], 1)
			return
		end
		local n: usize = 0
		local cur = v
		while cur > 0 do
			buf[n] = (48 + (cur % 10)) as u8
			cur = cur / 10
			n += 1
		end
		local rev: [24]u8
		for i in 0 as usize ..< n do
			rev[i] = buf[n - 1 - i]
		end
		write_str(acc, &rev[0], n)
	end

	function emit_hash(acc: *const HostAccel, name: *const u8, name_len: usize, h: u64)
		write_str(acc, "HASH ", 5)
		write_str(acc, name, name_len)
		write_str(acc, "=", 1)
		write_hex64(acc, h)
		write_str(acc, "\n", 1)
	end

	function emit_bench(acc: *const HostAccel, name: *const u8, name_len: usize, ns: u64, iters: u64)
		write_str(acc, "BENCH ", 6)
		write_str(acc, name, name_len)
		write_str(acc, " ns_total=", 10)
		write_u64_dec(acc, ns)
		write_str(acc, " iters=", 7)
		write_u64_dec(acc, iters)
		write_str(acc, " ns_per_op=", 11)
		write_u64_dec(acc, ns / iters)
		write_str(acc, "\n", 1)
	end

	function fill_pattern(buf: *u32, count: u64, seed: u32)
		local st = seed
		for i in 0 as u64 ..< count do
			st = st * 1664525 + 1013904223
			buf[i] = st
		end
	end

	// 1. Empty & clipped rectangles + guard pixel integrity
	function test_empty_clip(buf: *u32): (u64, i32)
		local w: u32 = 64
		local h: u32 = 64
		local total: u64 = (w * h) as u64
		for i in 0 as u64 ..< total do buf[i] = 0xCAFEBABE end

		local sf: blit.BlitSurface
		if blit.surface_init(&sf, buf, w, h, w) ~= 0 then return 0, 10 end
		blit.set_clip(&sf, 5, 7, 57, 53)

		// Empty / zero / negative dims — must be complete no-ops
		blit.fill_rect(&sf, 10, 10, 0, 20, 0xFF112233)
		blit.fill_rect(&sf, 10, 10, 20, 0, 0xFF112233)
		blit.fill_rect(&sf, 10, 10, -5, 10, 0xFF112233)
		blit.fill_rect(&sf, 10, 10, 10, -5, 0xFF112233)
		blit.blend_color_rect(&sf, 10, 10, 0, 0, 0x80402010)
		blit.blend_straight_rect(&sf, 10, 10, -2, -2, 0x80FF0000)
		blit.vgrad_rect(&sf, 10, 10, 0, 0xFFFF0000, 0xFF0000FF)
		blit.fill_round_rect_aa(&sf, 10, 10, 0, 4, 0xFF224466)
		blit.fill_disc_aa(&sf, 20, 20, 0, 0xFF224466)

		// Out-of-bounds rectangles — must be no-ops
		blit.fill_rect(&sf, -40, -40, 20, 20, 0xFF00FF00)
		blit.fill_rect(&sf, 60, 10, 20, 20, 0xFF00FF00)
		blit.fill_rect(&sf, 10, 55, 20, 20, 0xFF00FF00)
		blit.fill_rect(&sf, 0, 0, 5, 64, 0xFF00FF00)

		// Partially clipped across all 4 edges
		blit.fill_rect(&sf, 0, 0, 20, 20, 0xFF1A2B3C)
		blit.blend_color_rect(&sf, 45, 40, 30, 30, 0x80402010)
		blit.blend_straight_rect(&sf, -4, 25, 25, 16, 0x7FFF8844)
		blit.vgrad_rect(&sf, 20, -5, (24 << 16) | 20, 0xFF2266AA, 0xFFAA6622)
		blit.fill_round_rect_aa(&sf, 40, 2, (24 << 16) | 18, 6, 0xC0306090)
		blit.fill_disc_aa(&sf, 55, 28, 10, 0xB0603090)

		// Verify all pixels outside [5..57) x [7..53) are untouched guard 0xCAFEBABE
		for yy in 0 as u32 ..< h do
			for xx in 0 as u32 ..< w do
				if xx < 5 or xx >= 57 or yy < 7 or yy >= 53 then
					if buf[(yy * w + xx) as u64] ~= 0xCAFEBABE then return 0, 11 end
				end
			end
		end
		return fnv_u32_arr(FNV_OFFSET, buf, total), 0
	end

	// 2. Odd strides (w=37, h=29, stride=43) + padding sentinel check + pixel_dispatch parity
	function test_odd_stride(buf_a: *u32, buf_b: *u32, buf_c: *u32, has_avx2: u32): (u64, i32)
		local w: u32 = 37
		local h: u32 = 29
		local stride: u32 = 43
		local total: u64 = (stride * h) as u64

		// Initialize buf_a and buf_b with sentinel padding in [37..43)
		for yy in 0 as u32 ..< h do
			for xx in 0 as u32 ..< stride do
				local idx = (yy * stride + xx) as u64
				if xx >= w then
					buf_a[idx] = 0xDEADBEEF
					buf_b[idx] = 0xDEADBEEF
					buf_c[idx] = 0xDEADBEEF
				else
					buf_a[idx] = 0xFF102030 + ((yy * 7 + xx * 3) & 0xFF)
					buf_b[idx] = 0x80203040 + ((yy * 5 + xx * 11) & 0x7F)
					buf_c[idx] = buf_a[idx]
				end
			end
		end

		local sfa: blit.BlitSurface
		local sfb: blit.BlitSurface
		if blit.surface_init(&sfa, buf_a, w, h, stride) ~= 0 then return 0, 20 end
		if blit.surface_init(&sfb, buf_b, w, h, stride) ~= 0 then return 0, 21 end

		blit.fill_rect(&sfa, 2, 3, 15, 11, 0xFF334455)
		blit.blend_color_rect(&sfa, 10, 8, 21, 13, 0x80204060)
		blit.vgrad_rect(&sfa, 19, 1, (17 << 16) | 15, 0xFF11AA55, 0xFF5522AA)
		blit.fill_round_rect_aa(&sfa, 3, 14, (29 << 16) | 13, 5, 0xC0503070)
		blit.fill_disc_aa(&sfa, 28, 21, 7, 0xA0705010)

		local cop: blit.BlitCopyOp = { sx = 2, sy = 2, dx = 1, dy = 1, w = 13, h = 9 }
		blit.copy_premul(&sfa, &sfb, &cop)
		local sop: blit.BlitScaleOp = { sx = 0, sy = 0, sw = 19, sh = 17, dx = 14, dy = 11, dw = 21, dh = 16 }
		blit.scale_bilinear(&sfa, &sfb, &sop)
		local rop: blit.BlitRoundOp = { sx = 4, sy = 4, dx = 6, dy = 5, w = 17, h = 15, radius_px = 4, mode = blit.MODE_PREMUL }
		blit.copy_rounded(&sfa, &sfb, &rop)

		// Verify padding columns untouched
		for yy in 0 as u32 ..< h do
			for xx in w ..< stride do
				if buf_a[(yy * stride + xx) as u64] ~= 0xDEADBEEF then return 0, 22 end
			end
		end

		// Verify pixel_dispatch fill_u32_rect & swizzle_argb_rgba_rect on odd stride (baseline vs avx2 when supported)
		for i in 0 as u64 ..< total do buf_b[i] = buf_a[i]; buf_c[i] = buf_a[i] end
		local dims_wh: u64 = ((w as u64) << 32) | (h as u64)
		pxd.fill_u32_rect_with_features(buf_b, stride as u64, dims_wh, 0xAA112233, 0)
		if has_avx2 ~= 0 then
			pxd.fill_u32_rect_with_features(buf_c, stride as u64, dims_wh, 0xAA112233, FEAT_AVX2)
			for i in 0 as u64 ..< total do
				if buf_b[i] ~= buf_c[i] then return 0, 23 end
			end
		end
		for yy in 0 as u32 ..< h do
			for xx in w ..< stride do
				if buf_b[(yy * stride + xx) as u64] ~= 0xDEADBEEF then return 0, 24 end
			end
		end

		for i in 0 as u64 ..< total do buf_b[i] = buf_a[i]; buf_c[i] = buf_a[i] end
		pxd.swizzle_argb_rgba_rect_with_features(buf_b, stride as u64, w as u64, h as u64, 0)
		if has_avx2 ~= 0 then
			pxd.swizzle_argb_rgba_rect_with_features(buf_c, stride as u64, w as u64, h as u64, FEAT_AVX2)
			for i in 0 as u64 ..< total do
				if buf_b[i] ~= buf_c[i] then return 0, 25 end
			end
		end
		for yy in 0 as u32 ..< h do
			for xx in w ..< stride do
				if buf_b[(yy * stride + xx) as u64] ~= 0xDEADBEEF then return 0, 26 end
			end
		end

		local hash = fnv_u32_arr(FNV_OFFSET, buf_a, total)
		hash = fnv_u32_arr(hash, buf_b, total)
		return hash, 0
	end

	// 3. Alpha boundaries (0, 1, 127, 128, 254, 255) — premul & straight
	function test_alpha_boundaries(): u64
		local alphas: [6]u32
		alphas[0] = 0; alphas[1] = 1; alphas[2] = 127; alphas[3] = 128; alphas[4] = 254; alphas[5] = 255
		local h = FNV_OFFSET
		local rgb_src: u32 = 0xE57F13
		local rgb_dst: u32 = 0x2A9C64

		for i in 0 as usize ..< 6 do
			local a = alphas[i]
			local pm_s = blit.premul_rgb(rgb_src, a)
			local st_s = (a << 24) | rgb_src
			h = fnv_u32(h, pm_s)
			h = fnv_u32(h, blit.premul_px(st_s))
			h = fnv_u32(h, blit.unpremul_px(pm_s))
			h = fnv_u32(h, color.scale_alpha(st_s, a))
			for j in 0 as usize ..< 6 do
				local b = alphas[j]
				local pm_d = blit.premul_rgb(rgb_dst, b)
				local st_d = (b << 24) | rgb_dst
				h = fnv_u32(h, blit.mul255(a, b))
				h = fnv_u32(h, blit.blend_over(pm_d, pm_s))
				h = fnv_u32(h, color.blend_straight_over(st_d, rgb_src, a))
				h = fnv_u32(h, color.blend_linear_over(st_d, st_s, a))
			end
		end

		// Also exercise pixel.premul_rgba8_to_bgra8 & unpremul_bgra8_to_rgba8 on all 6 boundary alphas
		local rgba_in: [24]u8
		local bgra_pm: [24]u8
		local rgba_rt: [24]u8
		for i in 0 as usize ..< 6 do
			rgba_in[i * 4 + 0] = 0xE5
			rgba_in[i * 4 + 1] = 0x7F
			rgba_in[i * 4 + 2] = 0x13
			rgba_in[i * 4 + 3] = alphas[i] as u8
		end
		px.premul_rgba8_to_bgra8(&bgra_pm[0], &rgba_in[0], 6)
		px.unpremul_bgra8_to_rgba8(&rgba_rt[0], &bgra_pm[0], 6)
		h = fnv_bytes(h, &bgra_pm[0], 24)
		h = fnv_bytes(h, &rgba_rt[0], 24)
		return h
	end

	// 4. Overlapping blits: independent 4-direction (+x/+y, -x/+y, +x/-y, -x/-y) + same-row (+x/0)
	//    for BOTH copy_opaque and copy_premul, verified against non-overlapping snapshot reference.
	function test_overlap_blits(buf_a: *u32, buf_b: *u32, buf_c: *u32): (u64, i32)
		local w: u32 = 64
		local h: u32 = 64
		local stride: u32 = 67
		local total: u64 = (stride * h) as u64
		for yy in 0 as u32 ..< h do
			for xx in 0 as u32 ..< stride do
				local idx = (yy * stride + xx) as u64
				if xx >= w then
					buf_b[idx] = 0x55AA55AA
				else
					local a = ((xx * 3 + yy * 5) & 0xFF)
					local rgb = ((xx * 4) << 16) | ((yy * 4) << 8) | (((xx ^ yy) * 4) & 0xFF)
					buf_b[idx] = blit.premul_rgb(rgb, a)
				end
			end
		end
		local sfa: blit.BlitSurface
		local sfb: blit.BlitSurface
		local sfc: blit.BlitSurface
		if blit.surface_init(&sfa, buf_a, w, h, stride) ~= 0 then return 0, 40 end
		if blit.surface_init(&sfb, buf_b, w, h, stride) ~= 0 then return 0, 40 end
		if blit.surface_init(&sfc, buf_c, w, h, stride) ~= 0 then return 0, 40 end

		local dx_arr: [5]i32
		local dy_arr: [5]i32
		// (+x/+y), (-x/+y), (+x/-y), (-x/-y), (+x/0)
		dx_arr[0] = 5;  dy_arr[0] = 7
		dx_arr[1] = -5; dy_arr[1] = 7
		dx_arr[2] = 5;  dy_arr[2] = -7
		dx_arr[3] = -5; dy_arr[3] = -7
		dx_arr[4] = 7;  dy_arr[4] = 0

		local hash = FNV_OFFSET
		for mode in 0 as u32 ..< 2 do
			for d in 0 as usize ..< 5 do
				for i in 0 as u64 ..< total do
					buf_a[i] = buf_b[i]
					buf_c[i] = buf_b[i]
				end
				local op: blit.BlitCopyOp = {
					sx = 16, sy = 16,
					dx = 16 + dx_arr[d], dy = 16 + dy_arr[d],
					w = 24, h = 24
				}
				if mode == 0 then
					blit.copy_opaque(&sfa, &sfa, &op)
					blit.copy_opaque(&sfc, &sfb, &op)
				else
					blit.copy_premul(&sfa, &sfa, &op)
					blit.copy_premul(&sfc, &sfb, &op)
				end
				for i in 0 as u64 ..< total do
					if buf_a[i] ~= buf_c[i] then return 0, 41 end
				end
				for yy in 0 as u32 ..< h do
					for xx in w ..< stride do
						if buf_a[(yy * stride + xx) as u64] ~= 0x55AA55AA then return 0, 42 end
					end
				end
				hash = fnv_u32_arr(hash, buf_a, total)
			end
		end
		return hash, 0
	end

	// 5. Glyphs (GLYF3 + draw2d)
	function test_glyf(buf: *u32, glyf_data: *const u8, glyf_len: u64, page_data: *const u8, page_len: u64): (u64, i32)
		local face: glyf3.Face
		if glyf3.init(&face, glyf_data, glyf_len, 0) ~= glyf3.OK then return 0, 50 end
		local atl: glyf3.Atlas
		if glyf3.init_atlas(&atl, page_data, page_len) ~= glyf3.OK then return 0, 51 end

		local items: [8]glyf3.Placement
		local run: glyf3.Run = { items = &items[0], capacity = 8, ..0 }
		if glyf3.shape(&face, "AV VV", 5, &run) ~= glyf3.OK then return 0, 52 end

		local w: u32 = 80
		local h: u32 = 32
		local stride: u32 = 83
		local total: u64 = (stride * h) as u64
		for i in 0 as u64 ..< total do buf[i] = 0xFF141820 end

		local sf: blit.BlitSurface
		if blit.surface_init(&sf, buf, w, h, stride) ~= 0 then return 0, 53 end
		blit.set_clip(&sf, 2, 2, 78, 30)

		local target: glyf3_draw.Target = {
			surface = &sf as *bfsurf.BlitSurface,
			bytes = total * 4,
			x = 4,
			baseline = 24,
			argb = 0xFFE8F0FF
		}
		if glyf3_draw.draw_run(&target, &atl, &run) ~= glyf3.OK then return 0, 54 end
		return fnv_u32_arr(FNV_OFFSET, buf, total), 0
	end

	// 6. Icons (icon.hydro + dilate_bold + alpha_mask / alpha_mask_gamma)
	function test_icons(buf: *u32): (u64, i32)
		// Construct a synthetic in-memory icon table: 2 icons (9x9 diamond, 11x11 ring)
		// Table layout: [IconDesc; 2] (16 bytes) followed immediately by coverage bytes (81 + 121 = 202 bytes)
		local blob: [256]u8
		for i in 0 as usize ..< 256 do blob[i] = 0 end
		local tbl = &blob[0] as *icon.IconDesc
		tbl[0].cov_off = 16; tbl[0].width = 9; tbl[0].height = 9
		tbl[1].cov_off = 97; tbl[1].width = 11; tbl[1].height = 11

		for yy in 0 as i32 ..< 9 do
			for xx in 0 as i32 ..< 9 do
				local dx = xx - 4; if dx < 0 then dx = -dx end
				local dy = yy - 4; if dy < 0 then dy = -dy end
				local d = dx + dy
				local cov: u8 = 0
				if d <= 2 then cov = 255 elseif d == 3 then cov = 160 elseif d == 4 then cov = 64 end
				blob[16 + (yy * 9 + xx) as usize] = cov
			end
		end
		for yy in 0 as i32 ..< 11 do
			for xx in 0 as i32 ..< 11 do
				local dx = xx - 5; local dy = yy - 5
				local r2 = dx * dx + dy * dy
				local cov: u8 = 0
				if r2 >= 9 and r2 <= 20 then cov = 255 elseif r2 == 21 or r2 == 25 then cov = 128 end
				blob[97 + (yy * 11 + xx) as usize] = cov
			end
		end

		local p0, d0 = icon.get(tbl, 2, 0)
		local p1, d1 = icon.get(tbl, 2, 1)
		local p_oob, d_oob = icon.get(tbl, 2, 2)
		if p0 == nil or d0 ~= ((9 << 16) | 9) then return 0, 60 end
		if p1 == nil or d1 ~= ((11 << 16) | 11) then return 0, 61 end
		if p_oob ~= nil or d_oob ~= 0 then return 0, 62 end

		// Dilate icon 1 into odd stride 13
		local bold: [143]u8
		for i in 0 as usize ..< 143 do bold[i] = 0xAA end
		if icon.dilate_bold(&bold[0], p1, 11, 11, 11, 13) ~= 0 then return 0, 63 end

		local w: u32 = 48
		local h: u32 = 32
		local stride: u32 = 51
		local total: u64 = (stride * h) as u64
		for i in 0 as u64 ..< total do buf[i] = 0xFF101820 end
		local sf: blit.BlitSurface
		if blit.surface_init(&sf, buf, w, h, stride) ~= 0 then return 0, 64 end

		blit.alpha_mask(&sf, 4, 4, p0, d0, 0xFFFF8822)
		blit.alpha_mask_gamma(&sf, 18, 4, p1, d1, 0xFF22CCFF)
		local mview: blit.BlitMaskView = { ptr = &bold[0] as u64, stride = 13, w = 11, h = 11 }
		blit.alpha_mask_strided(&sf, 33, 10, &mview, 0xFF88FF44, color.contrast_lut_ptr())

		local hash = fnv_bytes(FNV_OFFSET, &bold[0], 143)
		hash = fnv_u32_arr(hash, buf, total)
		return hash, 0
	end

	// 7. VEX rasterization (std/vex/vex.hydro + draw2d)
	function test_vex(buf: *u32, scratch: *u8, scratch_len: u64, vex_src: *const u8, vex_len: u64): (u64, i32)
		local w: u32 = 64
		local h: u32 = 64
		local stride: u32 = 67
		local total: u64 = (stride * h) as u64
		for i in 0 as u64 ..< total do buf[i] = 0xFF0A0C10 end

		local sf: blit.BlitSurface
		if blit.surface_init(&sf, buf, w, h, stride) ~= 0 then return 0, 70 end
		local diag: vex.Diagnostic
		if vex.validate(vex_src, vex_len, &diag) ~= vex.ERR_OK then return 0, 71 end

		local spec: vex.RenderSpec = {
			src_ptr = vex_src as u64,
			src_len = vex_len,
			scratch_ptr = scratch as u64,
			scratch_len = scratch_len,
			dst_x = 0,
			dst_y = 0,
			dst_width = 64,
			dst_height = 64,
			tint_argb = 0xFF22AACC,
			flags = 0,
			out_diag = &diag as u64
		}
		if vex.render(&sf as *bfsurf.BlitSurface, &spec) ~= vex.ERR_OK then return 0, 72 end
		return fnv_u32_arr(FNV_OFFSET, buf, total), 0
	end

	struct SuiteHashes
		h_blur: u64
		h_sdf: u64
		h_surf: u64
		h_tm: u64
		h_atl: u64
		h_col: u64
		h_geo: u64
		h_mot: u64
	end

	// 8. blur, sdf, surface, tonemap, atlas, color, geom, motion
	function test_blur_sdf_surface(buf_a: *u32, buf_b: *u32, scratch: *u8, scratch_len: u64, out: *SuiteHashes): i32
		local w: u32 = 64
		local h: u32 = 64
		local stride: u32 = 67
		local total: u64 = (stride * h) as u64

		// --- blur ---
		for i in 0 as u64 ..< total do buf_a[i] = 0xFF182030 end
		local sf: blit.BlitSurface
		if blit.surface_init(&sf, buf_a, w, h, stride) ~= 0 then return 80 end
		blit.fill_rect(&sf, 14, 14, 36, 36, 0xFFDD6622)
		local sh: blur.ShadowSpecEx = {
			x = 16, y = 16, width = 32, height = 28, corner_radius = 6,
			offset_y = 4, spread = 4, alpha = 140, offset_x = 2, color_rgb = 0x081020
		}
		blur.draw_elevation_shadow_ex(&sf, &sh)
		blur.box_separable(buf_a, w, h, stride, 2, scratch as *u32)
		blur.gaussian_css(buf_a, w, h, stride, 2, scratch as *u32)
		local plan: blur.BlurPyramidPlan
		blur.plan_pyramid(48, 48, 6, &plan)
		local gspec: blur.BlurGaussRectSpec = {
			box_x0 = 8, box_y0 = 8, box_w = 48, box_h = 48,
			r_tl = 8, r_tr = 8, r_br = 8, r_bl = 8,
			sigma_px = 4, flags = blur.FLAG_OPAQUE,
			scratch_ptr = scratch as u64, scratch_bytes = scratch_len,
			src_x0 = 0, src_y0 = 0, src_w = w, src_h = h
		}
		blur.gaussian_css_rect(&sf, &gspec)
		local h_blur = fnv_u32_arr(FNV_OFFSET, buf_a, total)
		h_blur = fnv_u32(h_blur, plan.shift_d)
		h_blur = fnv_u32(h_blur, plan.r1)
		h_blur = fnv_u32(h_blur, plan.r2)
		h_blur = fnv_u32(h_blur, plan.r3)

		// --- sdf ---
		for i in 0 as u64 ..< total do buf_a[i] = 0xFF10141C end
		local dr: sdf.SdfDiscRing = {
			cx16 = 20 * 16 + 8, cy16 = 20 * 16 + 8, r16 = 12 * 16, rim16 = 3 * 16,
			fill_premul = 0xFF2288CC, rim_premul = 0xFFFFFFFF
		}
		sdf.disc_ring(&sf, &dr)
		local rrg: sdf.SdfRoundRectVGrad = {
			x = 28, y = 6, w = 30, h = 22, r16 = 6 * 16,
			top_premul = 0xFF33AA77, bot_premul = 0xFF114466
		}
		sdf.round_rect_gradient(&sf, &rrg)
		local rrb: sdf.SdfRoundRectBezel = {
			x = 6, y = 34, w = 52, h = 24, r16 = 6 * 16, border16 = 2 * 16,
			top_premul = 0xFF283848, bot_premul = 0xFF182430,
			border_premul = 0xFF88AACC, spec_premul = 0x60606060,
			sh_dx16 = 16, sh_dy16 = 32, sh_blur16 = 48, sh_premul = 0x80000000
		}
		sdf.round_rect_bezel(&sf, &rrb)
		local seg: sdf.SdfSeg16 = {
			x0_16 = 8 * 16, y0_16 = 30 * 16, x1_16 = 56 * 16, y1_16 = 12 * 16,
			hw16 = 24, premul_argb = 0xFFFFCC33
		}
		sdf.segment_aa(&sf, &seg)
		local h_sdf = fnv_u32_arr(FNV_OFFSET, buf_a, total)
		h_sdf = fnv_u32(h_sdf, sdf.coverage16(-12))
		h_sdf = fnv_u32(h_sdf, sdf.coverage16(0))
		h_sdf = fnv_u32(h_sdf, sdf.coverage16(12))
		h_sdf = fnv_u32(h_sdf, sdf.smoothstep_inv(128))

		// --- surface ---
		for i in 0 as u64 ..< total do buf_a[i] = 0xFF141A24; buf_b[i] = 0xFF336699 end
		local rbox: surfmod.RoundedBoxSpec = {
			x = 4, y = 4, width = 26, height = 24, radius_px = 6, _pad = 0,
			fill_top = 0xFF305080, fill_bottom = 0xFF1A2840,
			border_color = 0xFF90B0D0, highlight_color = 0x40FFFFFF
		}
		surfmod.draw_rounded_box(&sf, &rbox)
		local cbox: surfmod.CornerBoxSpec = {
			x = 34, y = 4, width = 26, height = 24,
			radius_tl = 8, radius_tr = 4, radius_br = 8, radius_bl = 2,
			fill_top_argb = 0xFF406040, fill_bottom_argb = 0xFF203820,
			border_argb = 0xFFA0D0A0, border_width_px = 2,
			border_sides_mask = surfmod.BORDER_SIDE_ALL | surfmod.BOX_FLAG_OUTSET_BEVEL,
			inner_highlight_argb = 0x30FFFFFF
		}
		surfmod.draw_bordered_box_ex(&sf, &cbox)
		local rblit: surfmod.RetinaBlitSpec = {
			src_pixels = buf_b as u64, src_width = 32, src_height = 32, src_stride_px = stride,
			dst_x = 6, dst_y = 34, dst_width = 24, dst_height = 24,
			corner_radius = 5, flags = surfmod.BLIT_FLAG_BILINEAR, _pad = 0
		}
		surfmod.blit_retina(&sf, &rblit)
		local cf: surfmod.CrossfadeRectSpec = {
			prev_pixels = buf_a as u64, next_pixels = buf_b as u64, src_stride_px = stride,
			x = 34, y = 34, width = 24, height = 24, alpha_u8 = 128, _pad = 0
		}
		surfmod.crossfade_xrgb_rect(&sf, &cf)
		local cclip: surfmod.CornerClipSpec = {
			x = 4, y = 4, width = 56, height = 56,
			radius_tl = 6, radius_tr = 6, radius_br = 6, radius_bl = 6,
			buf = scratch as u64
		}
		local cbytes = surfmod.corner_clip_bytes(&cclip)
		surfmod.corner_clip_save(&sf, &cclip)
		blit.fill_rect(&sf, 4, 4, 8, 8, 0xFFFF0000)
		surfmod.corner_clip_restore(&sf, &cclip)
		local h_surf = fnv_u32_arr(FNV_OFFSET, buf_a, total)
		h_surf = fnv_u64(h_surf, cbytes)

		out.h_blur = h_blur
		out.h_sdf = h_sdf
		out.h_surf = h_surf
		return 0
	end

	function test_scalar_modules(out: *SuiteHashes)
		// --- tonemap ---
		local f16_vals: [10]u32
		f16_vals[0] = 0x0000; f16_vals[1] = 0x0001; f16_vals[2] = 0x0400; f16_vals[3] = 0x3555; f16_vals[4] = 0x3800
		f16_vals[5] = 0x3C00; f16_vals[6] = 0x4000; f16_vals[7] = 0x7BFF; f16_vals[8] = 0x7C00; f16_vals[9] = 0xBC00
		local h_tm = FNV_OFFSET
		for i in 0 as usize ..< 10 do
			h_tm = fnv_u32(h_tm, tonemap.half_to_srgb_u8(f16_vals[i]))
			h_tm = fnv_u32(h_tm, tonemap.half_to_alpha_u8(f16_vals[i]))
			local px64: u64 = (f16_vals[i] as u64)
				| ((f16_vals[(i + 2) % 10] as u64) << 16)
				| ((f16_vals[(i + 5) % 10] as u64) << 32)
				| ((f16_vals[(i + 7) % 10] as u64) << 48)
			h_tm = fnv_u32(h_tm, tonemap.rgba16f_to_xrgb8888(px64))
			h_tm = fnv_u32(h_tm, tonemap.rgba16f_to_argb8888(px64))
		end

		// --- atlas ---
		local nodes: [64]atlas.AtlasNode
		local atl: atlas.Atlas
		local h_atl = FNV_OFFSET
		if atlas.init(&atl, &nodes[0], 64, (128 << 32) | 128) then
			local sizes_w: [8]u32
			sizes_w[0] = 32; sizes_w[1] = 48; sizes_w[2] = 17; sizes_w[3] = 64
			sizes_w[4] = 33; sizes_w[5] = 25; sizes_w[6] = 40; sizes_w[7] = 19
			local sizes_h: [8]u32
			sizes_h[0] = 24; sizes_h[1] = 30; sizes_h[2] = 19; sizes_h[3] = 16
			sizes_h[4] = 41; sizes_h[5] = 27; sizes_h[6] = 22; sizes_h[7] = 15
			for i in 0 as usize ..< 8 do
				local xy: [2]u32
				local rc = atlas.pack(&atl, sizes_w[i], sizes_h[i], &xy[0])
				h_atl = fnv_u64(h_atl, rc as u64)
				h_atl = fnv_u32(h_atl, xy[0])
				h_atl = fnv_u32(h_atl, xy[1])
			end
			h_atl = fnv_u32(h_atl, atlas.occupancy(&atl))
			atlas.reset(&atl)
			h_atl = fnv_u32(h_atl, atlas.occupancy(&atl))
		end

		// --- color ---
		local h_col = FNV_OFFSET
		for v in 0 as u32 ..< 256 do
			local lin = color.to_linear12(v)
			local back = color.from_linear12(lin)
			h_col = fnv_u32(h_col, (lin << 16) | back)
		end
		h_col = fnv_u32(h_col, color.lerp_linear_rgb(0xFF204080, 0xFFE08020, 32768))
		h_col = fnv_u32(h_col, color.contrast_ink(0xFF101010))
		h_col = fnv_u32(h_col, color.contrast_ink(0xFFF0F0F0))

		// --- geom ---
		local h_geo = FNV_OFFSET
		local qout: i64 = 0
		local rc1 = geom.mul_q16(&qout, 98304, 131072) // 1.5 * 2.0 = 3.0
		h_geo = fnv_u64(h_geo, rc1 as u64); h_geo = fnv_u64(h_geo, qout as u64)
		local rc2 = geom.div_q16(&qout, 196608, 98304) // 3.0 / 1.5 = 2.0
		h_geo = fnv_u64(h_geo, rc2 as u64); h_geo = fnv_u64(h_geo, qout as u64)
		local pr: geom.RectI32
		local rc3 = geom.pt_to_px_rect(&pr, 10, 15, 100, 50, 98304) // 1.5x scale
		h_geo = fnv_u64(h_geo, rc3 as u64)
		h_geo = fnv_u32(h_geo, pr.x0 as u32); h_geo = fnv_u32(h_geo, pr.y0 as u32)
		h_geo = fnv_u32(h_geo, pr.x1 as u32); h_geo = fnv_u32(h_geo, pr.y1 as u32)
		h_geo = fnv_u64(h_geo, geom.checked_surface_bytes(1920, 1080, 1920, 4, 2))
		h_geo = fnv_u64(h_geo, geom.checked_view_bytes(37, 29, 43, 4))
		local ra: geom.RectI32 = { x0 = 5, y0 = 10, x1 = 40, y1 = 50 }
		local rb: geom.RectI32 = { x0 = 20, y0 = 30, x1 = 60, y1 = 70 }
		local ru: geom.RectI32
		local ri: geom.RectI32
		geom.rect_union(&ru, &ra, &rb)
		local hit = geom.rect_intersect(&ri, &ra, &rb)
		local hit_u32: u32 = 0
		if hit then hit_u32 = 1 end
		h_geo = fnv_u32(h_geo, hit_u32)
		h_geo = fnv_u32(h_geo, ru.x0 as u32); h_geo = fnv_u32(h_geo, ru.x1 as u32)
		h_geo = fnv_u32(h_geo, ri.x0 as u32); h_geo = fnv_u32(h_geo, ri.y1 as u32)
		local drects: [8]geom.RectI32
		local dmg: geom.DamageRegion
		geom.damage_init(&dmg, &drects[0], 8)
		geom.damage_add(&dmg, &ra)
		geom.damage_add(&dmg, &rb)
		h_geo = fnv_u32(h_geo, dmg.count)
		h_geo = fnv_u32(h_geo, dmg.bounds.x1 as u32)

		// --- motion ---
		local h_mot = FNV_OFFSET
		local ts: [5]u32
		ts[0] = 0; ts[1] = 16384; ts[2] = 32768; ts[3] = 49152; ts[4] = 65536
		for i in 0 as usize ..< 5 do
			h_mot = fnv_u32(h_mot, motion.ease_out_cubic(ts[i]))
			h_mot = fnv_u32(h_mot, motion.ease_in_out_cubic(ts[i]))
			h_mot = fnv_u32(h_mot, motion.ease_out_quad(ts[i]))
			h_mot = fnv_u32(h_mot, motion.lerp_i32(-100, 200, ts[i]) as u32)
			h_mot = fnv_u32(h_mot, motion.lerp_u32(10, 1000, ts[i]))
		end
		h_mot = fnv_u32(h_mot, motion.step_toward_q16(0, 65536, 16, 45) as u32)
		local tw: motion.Tween
		motion.tween_init(&tw, 0)
		motion.tween_set(&tw, 65536, 200000000, 1000000000)
		h_mot = fnv_u32(h_mot, motion.tween_step(&tw, 1100000000))
		h_mot = fnv_u32(h_mot, motion.tween_alpha_u8(&tw))
		local scr: motion.SmoothScroller
		motion.scroller_init(&scr, 0, 256000)
		motion.scroller_impulse(&scr, 12800, 1000000000, 0)
		h_mot = fnv_u32(h_mot, motion.scroller_step(&scr, 1016000000))
		h_mot = fnv_u32(h_mot, scr.pos_q8 as u32)
		local sb: motion.ScrollbarSpec = {
			track_len = 400, viewport_len = 120, content_len = 1000,
			scroll_pos = 300, min_thumb = 24, _pad0 = 0
		}
		local tpos, tlen = motion.scrollbar_thumb(&sb)
		h_mot = fnv_u32(h_mot, tpos as u32)
		h_mot = fnv_u32(h_mot, tlen as u32)

		out.h_tm = h_tm
		out.h_atl = h_atl
		out.h_col = h_col
		out.h_geo = h_geo
		out.h_mot = h_mot
	end

	// 9. Pixel SIMD kernels parity (baseline SSE2/NEON vs AVX2 on x86-64)
	function test_pixel_parity(bb: *const BenchBuffers): (u64, i32)
		local n: u64 = 1027 // odd count!
		fill_pattern(bb.pix_a, n, 0x12345678)

		px.rgba8_to_f32x4_linear(bb.f32_a, bb.pix_a as *const u8, n)
		local h = fnv_bytes(FNV_OFFSET, bb.f32_a as *const u8, n * 16)

		if bb.accel.has_avx2 ~= 0 then
			local fn_r2f = bb.accel.rgba8_to_f32_avx2
			fn_r2f(bb.f32_b, bb.pix_a as *const u8, n)
			local pa = bb.f32_a as *const u32
			local pb = bb.f32_b as *const u32
			for i in 0 as u64 ..< n * 4 do
				if pa[i] ~= pb[i] then return 0, 90 end
			end
		end

		px.f32x4_to_rgba8_linear(bb.pix_b as *u8, bb.f32_a, n)
		h = fnv_u32_arr(h, bb.pix_b, n)
		if bb.accel.has_avx2 ~= 0 then
			local fn_f2r = bb.accel.f32_to_rgba8_avx2
			fn_f2r(bb.pix_c as *u8, bb.f32_a, n)
			for i in 0 as u64 ..< n do
				if bb.pix_b[i] ~= bb.pix_c[i] then return 0, 91 end
			end
		end

		local mat: [9]f32
		mat[0] = 0.75; mat[1] = 0.25; mat[2] = 0.0
		mat[3] = 0.125; mat[4] = 0.75; mat[5] = 0.125
		mat[6] = 0.0; mat[7] = 0.25; mat[8] = 0.75
		px.color_mat3x3_f32x4(bb.f32_b, bb.f32_a, &mat[0], n)
		h = fnv_bytes(h, bb.f32_b as *const u8, n * 16)
		if bb.accel.has_avx2 ~= 0 then
			local fn_mat = bb.accel.mat3x3_avx2
			// Use scratch buffer (262144B >= 1027 * 16 = 16432B) to hold mat3x3_avx2 output
			local f32_cmp = bb.scratch as *f32
			fn_mat(f32_cmp, bb.f32_a, &mat[0], n)
			local pa = bb.f32_b as *const u32
			local pb = f32_cmp as *const u32
			for i in 0 as u64 ..< n * 4 do
				if pa[i] ~= pb[i] then return 0, 93 end
			end
		end

		// Also verify sRGB roundtrip & swizzle_rb_row
		px.rgba8_srgb_to_f32x4(bb.f32_a, bb.pix_a as *const u8, n)
		px.f32x4_to_rgba8_srgb(bb.pix_b as *u8, bb.f32_a, n)
		h = fnv_u32_arr(h, bb.pix_b, n)

		for i in 0 as u64 ..< n do bb.pix_b[i] = bb.pix_a[i]; bb.pix_c[i] = bb.pix_a[i] end
		pxd.swizzle_argb_rgba_row_with_features(bb.pix_b, n, 0)
		if bb.accel.has_avx2 ~= 0 then
			pxd.swizzle_argb_rgba_row_with_features(bb.pix_c, n, FEAT_AVX2)
			for i in 0 as u64 ..< n do
				if bb.pix_b[i] ~= bb.pix_c[i] then return 0, 92 end
			end
		end
		h = fnv_u32_arr(h, bb.pix_b, n)
		return h, 0
	end

	// 10. Representative benchmarks (scalar vs accelerated)
	function run_benchmarks(bb: *const BenchBuffers)
		local bw: u32 = 256
		local bh: u32 = 256
		local n: u64 = 65536
		local iters: u64 = 200
		local dims_wh: u64 = ((bw as u64) << 32) | (bh as u64)

		local sf: blit.BlitSurface
		blit.surface_init(&sf, bb.pix_a, bw, bh, bw)
		local sf_src: blit.BlitSurface
		blit.surface_init(&sf_src, bb.pix_b, bw, bh, bw)
		fill_pattern(bb.pix_a, n, 0x11223344)
		fill_pattern(bb.pix_b, n, 0x55667788)

		// fill_rect: scalar vs baseline SIMD vs AVX2
		local acc = bb.accel
		local t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< iters do
			blit.fill_rect(&sf, 0, 0, 256, 256, 0xFF336699)
		end
		local t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "fill_rect_256x256_scalar", 24, t1 - t0, iters)

		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< iters do
			pxd.fill_u32_rect_with_features(bb.pix_a, bw as u64, dims_wh, 0xFF336699, 0)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "fill_u32_rect_256x256_base", 26, t1 - t0, iters)

		if acc.has_avx2 ~= 0 then
			t0 = ostime.clock_monotonic_ns()
			for i in 0 as u64 ..< iters do
				pxd.fill_u32_rect_with_features(bb.pix_a, bw as u64, dims_wh, 0xFF336699, FEAT_AVX2)
			end
			t1 = ostime.clock_monotonic_ns()
			emit_bench(acc, "fill_u32_rect_256x256_avx2", 26, t1 - t0, iters)
		end

		// swizzle_row: baseline SIMD vs AVX2
		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< iters do
			pxd.swizzle_argb_rgba_row_with_features(bb.pix_a, n, 0)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "swizzle_row_65536_base", 22, t1 - t0, iters)

		if acc.has_avx2 ~= 0 then
			t0 = ostime.clock_monotonic_ns()
			for i in 0 as u64 ..< iters do
				pxd.swizzle_argb_rgba_row_with_features(bb.pix_a, n, FEAT_AVX2)
			end
			t1 = ostime.clock_monotonic_ns()
			emit_bench(acc, "swizzle_row_65536_avx2", 22, t1 - t0, iters)
		end

		// swizzle_rect odd stride (253x251, stride=259)
		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< iters do
			pxd.swizzle_argb_rgba_rect_with_features(bb.pix_a, 259, 253, 251, 0)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "swizzle_rect_odd_base", 21, t1 - t0, iters)

		if acc.has_avx2 ~= 0 then
			t0 = ostime.clock_monotonic_ns()
			for i in 0 as u64 ..< iters do
				pxd.swizzle_argb_rgba_rect_with_features(bb.pix_a, 259, 253, 251, FEAT_AVX2)
			end
			t1 = ostime.clock_monotonic_ns()
			emit_bench(acc, "swizzle_rect_odd_avx2", 21, t1 - t0, iters)
		end

		// rgba8_to_f32x4_linear: baseline vs AVX2
		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< 100 do
			px.rgba8_to_f32x4_linear(bb.f32_a, bb.pix_a as *const u8, n)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "rgba8_to_f32_65536_base", 23, t1 - t0, 100)

		if acc.has_avx2 ~= 0 then
			local fn_r2f = acc.rgba8_to_f32_avx2
			t0 = ostime.clock_monotonic_ns()
			for i in 0 as u64 ..< 100 do
				fn_r2f(bb.f32_a, bb.pix_a as *const u8, n)
			end
			t1 = ostime.clock_monotonic_ns()
			emit_bench(acc, "rgba8_to_f32_65536_avx2", 23, t1 - t0, 100)
		end

		// Representative scalar composite/effect ops (64x64)
		local sf64: blit.BlitSurface
		blit.surface_init(&sf64, bb.pix_a, 64, 64, 64)
		local sf64_s: blit.BlitSurface
		blit.surface_init(&sf64_s, bb.pix_b, 64, 64, 64)

		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< iters do
			blit.blend_color_rect(&sf64, 0, 0, 64, 64, 0x80204060)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "blend_color_64x64_scalar", 24, t1 - t0, iters)

		local cop: blit.BlitCopyOp = { sx = 0, sy = 0, dx = 0, dy = 0, w = 64, h = 64 }
		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< iters do
			blit.copy_premul(&sf64, &sf64_s, &cop)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "copy_premul_64x64_scalar", 24, t1 - t0, iters)

		local rrb: sdf.SdfRoundRectBezel = {
			x = 4, y = 4, w = 56, h = 56, r16 = 8 * 16, border16 = 2 * 16,
			top_premul = 0xFF283848, bot_premul = 0xFF182430,
			border_premul = 0xFF88AACC, spec_premul = 0x60606060,
			sh_dx16 = 16, sh_dy16 = 32, sh_blur16 = 48, sh_premul = 0x80000000
		}
		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< 50 do
			sdf.round_rect_bezel(&sf64, &rrb)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "sdf_bezel_64x64_scalar", 22, t1 - t0, 50)

		local gspec: blur.BlurGaussRectSpec = {
			box_x0 = 4, box_y0 = 4, box_w = 56, box_h = 56,
			r_tl = 6, r_tr = 6, r_br = 6, r_bl = 6,
			sigma_px = 4, flags = blur.FLAG_OPAQUE,
			scratch_ptr = bb.scratch as u64, scratch_bytes = bb.scratch_len,
			src_x0 = 0, src_y0 = 0, src_w = 64, src_h = 64
		}
		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< 50 do
			blur.gaussian_css_rect(&sf64, &gspec)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "blur_gauss_64x64_scalar", 23, t1 - t0, 50)

		local diag: vex.Diagnostic
		local vspec: vex.RenderSpec = {
			src_ptr = bb.vex_src as u64, src_len = bb.vex_len,
			scratch_ptr = bb.scratch as u64, scratch_len = bb.scratch_len,
			dst_x = 0, dst_y = 0, dst_width = 64, dst_height = 64,
			tint_argb = 0xFF22AACC, flags = 0, out_diag = &diag as u64
		}
		t0 = ostime.clock_monotonic_ns()
		for i in 0 as u64 ..< 20 do
			vex.render(&sf64 as *bfsurf.BlitSurface, &vspec)
		end
		t1 = ostime.clock_monotonic_ns()
		emit_bench(acc, "vex_render_64x64_scalar", 23, t1 - t0, 20)
	end

	export function run_all(bb: *const BenchBuffers, do_bench: u32): i32
		local acc = bb.accel
		local h1, rc1 = test_empty_clip(bb.pix_a)
		if rc1 ~= 0 then return rc1 end
		emit_hash(acc, "empty_clip", 10, h1)

		local h2, rc2 = test_odd_stride(bb.pix_a, bb.pix_b, bb.pix_c, acc.has_avx2)
		if rc2 ~= 0 then return rc2 end
		emit_hash(acc, "odd_stride", 10, h2)

		local h3 = test_alpha_boundaries()
		emit_hash(acc, "alpha_bounds", 12, h3)

		local h4, rc4 = test_overlap_blits(bb.pix_a, bb.pix_b, bb.pix_c)
		if rc4 ~= 0 then return rc4 end
		emit_hash(acc, "overlap_blits", 13, h4)

		local h5, rc5 = test_glyf(bb.pix_a, bb.glyf_data, bb.glyf_len, bb.page_data, bb.page_len)
		if rc5 ~= 0 then return rc5 end
		emit_hash(acc, "glyf_draw2d", 11, h5)

		local h6, rc6 = test_icons(bb.pix_a)
		if rc6 ~= 0 then return rc6 end
		emit_hash(acc, "icon_draw2d", 11, h6)

		local h7, rc7 = test_vex(bb.pix_a, bb.scratch, bb.scratch_len, bb.vex_src, bb.vex_len)
		if rc7 ~= 0 then return rc7 end
		emit_hash(acc, "vex_draw2d", 10, h7)

		local sh: SuiteHashes
		local rc8 = test_blur_sdf_surface(bb.pix_a, bb.pix_b, bb.scratch, bb.scratch_len, &sh)
		if rc8 ~= 0 then return rc8 end
		emit_hash(acc, "blur", 4, sh.h_blur)
		emit_hash(acc, "sdf", 3, sh.h_sdf)
		emit_hash(acc, "surface", 7, sh.h_surf)

		test_scalar_modules(&sh)
		emit_hash(acc, "tonemap", 7, sh.h_tm)
		emit_hash(acc, "atlas", 5, sh.h_atl)
		emit_hash(acc, "color", 5, sh.h_col)
		emit_hash(acc, "geom", 4, sh.h_geo)
		emit_hash(acc, "motion", 6, sh.h_mot)

		local h_px, rc9 = test_pixel_parity(bb)
		if rc9 ~= 0 then return rc9 end
		emit_hash(acc, "pixel_parity", 12, h_px)

		if do_bench ~= 0 then
			run_benchmarks(bb)
		end
		return 0
	end
	export function init_accel(
		acc: *HostAccel,
		has_avx2: u32,
		f_r2f: function(dst: *f32, src: *const u8, n: u64),
		f_f2r: function(dst: *u8, src: *const f32, n: u64),
		f_mat: function(dst: *f32, src: *const f32, mat: *const f32, n: u64),
		f_out: function(p: *const u8, n: usize)
	)
		acc.has_avx2 = has_avx2
		acc._pad = 0
		acc.rgba8_to_f32_avx2 = f_r2f
		acc.f32_to_rgba8_avx2 = f_f2r
		acc.mat3x3_avx2 = f_mat
		acc.write_stdout = f_out
	end

	export function run_entry(
		bss_base: *u8,
		glyf_hdr: *const u64,
		page_hdr: *const u64,
		vex_hdr: *const u64,
		do_bench: u32,
		acc: *const HostAccel
	): i32
		local bb: BenchBuffers
		local base_addr = bss_base as u64
		bb.pix_a = (base_addr + 256) as *u32
		bb.pix_b = (base_addr + 268544) as *u32
		bb.pix_c = (base_addr + 536832) as *u32
		bb.f32_a = (base_addr + 805120) as *f32
		bb.f32_b = (base_addr + 1853696) as *f32
		bb.scratch = (base_addr + 2902272) as *u8
		bb.scratch_len = 262144
		bb.glyf_len = glyf_hdr[0]
		bb.glyf_data = ((glyf_hdr as u64) + 8) as *const u8
		bb.page_len = page_hdr[0]
		bb.page_data = ((page_hdr as u64) + 8) as *const u8
		bb.vex_len = vex_hdr[0]
		bb.vex_src = ((vex_hdr as u64) + 8) as *const u8
		bb.accel = acc
		return run_all(&bb, do_bench)
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/baseline.hydro" -o "$TMP/baseline.asm"

cat > "$TMP/main.asm" <<EOF
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/os/io.asm" as osio
import "std/os/time.asm" as ostime
import "std/mem.hydro" as mem
import "std/math/fixed.hydro" as fixed
import "std/enc/codec.hydro" as codec
import "std/compress/deflate.hydro" as deflate
import "std/image/png.hydro" as png
import "std/hash/crc32c.hydro" as crc32c
import "std/draw2d/atlas.hydro" as atlas
import "std/draw2d/blit.hydro" as blit
import "std/draw2d/blur.hydro" as blur
import "std/draw2d/color.hydro" as color
import "std/draw2d/geom.hydro" as geom
import "std/draw2d/icon.hydro" as icon
import "std/draw2d/motion.hydro" as motion
import "std/draw2d/pixel.hydro" as px
import "std/draw2d/pixel_dispatch.hydro" as pxd
import "std/draw2d/sdf.hydro" as sdf
import "std/draw2d/surface.hydro" as surfmod
import "std/draw2d/tonemap.hydro" as tonemap
import "std/font/glyf3.hydro" as glyf3
import "std/font/glyf3_draw.hydro" as glyf3_draw
import "std/bifrost/surface.hydro" as bfsurf
import "std/bifrost/color.hydro" as bfcolor
import "std/vex/vex.hydro" as vex
import "$TMP/baseline.asm" as base

org host.ORG_BASE
assert cpu.FEAT_AVX2 == 8
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end + 3342336)
emit host.start_main(entry_fn=main)

main:
	do
		let argc @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, rv @ abi.ret0
		let s_bench @ abi.s0, s_acc @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_bench = 0
			if argc >u 1 then
				s_bench = 1
			end

			addr @s_acc, data_end
			a0 = s_acc
			invoke host_setup_accel

			a0 = s_acc
			addr @a1, glyf_hdr
			addr @a2, page_hdr
			addr @a3, vex_hdr
			a4 = s_bench
			a5 = s_acc
			invoke base.run_entry
		end
		ret
	end

host_setup_accel:
if_arch x86_64
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, rv @ abi.ret0
		let s_acc @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_acc = a0
			invoke cpu.has_avx2
			a1 = rv
			a0 = s_acc
			addr @a2, px.rgba8_to_f32x4_linear_avx2
			addr @a3, px.f32x4_to_rgba8_linear_avx2
			addr @a4, px.color_mat3x3_f32x4_avx2
			addr @a5, host_write_stdout
			invoke base.init_accel
		end
		ret
	end
else
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		frame save abi.lr, align 16
			movi @a1, 0
			movi @a2, 0
			movi @a3, 0
			movi @a4, 0
			addr @a5, host_write_stdout
			invoke base.init_accel
		end
		ret
	end
end

host_write_stdout:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 = a1
			a1 = a0
			movi @a0, 1
			invoke osio.write_all
		end
		ret
	end

emit cpu.text
emit osio.text
emit ostime.text
emit mem.text
emit fixed.text
emit codec.text
emit deflate.text
emit png.text
emit crc32c.text
emit atlas.text
emit blit.text
emit blit.text_op
emit blit.text_ui
emit blit.text_aspect
emit blur.text
emit color.text
emit geom.text
emit icon.text
emit motion.text
emit px.text
if_arch x86_64
	emit px.text_avx2
end
emit pxd.text
emit sdf.text
emit surfmod.text
emit tonemap.text
emit glyf3.text
emit glyf3_draw.text
emit bfsurf.text
emit bfcolor.text
emit bfcolor.rodata
emit vex.text
emit base.text

align 16
emit color.rodata
emit fixed.rodata
emit codec.rodata
emit deflate.rodata
emit crc32c.rodata
emit px.rodata
emit vex.rodata
emit base.rodata

align host.PAGE_SIZE
text_end:
data_start:
align 8
glyf_hdr:
	qword glyf_end - glyf_start
glyf_start:
	incbin "$TMP/signal.glyf"
glyf_end:
align 8
page_hdr:
	qword page_end - page_start
page_start:
	incbin "$TMP/page.glyfa"
page_end:
align 8
vex_hdr:
	qword vex_end - vex_start
vex_start:
	byte "vex 1\ncanvas 64 64\nfill #203050\nroundrect 4 4 56 56 8\nfill #22AACC\ncircle 32 32 18\nfill none\nstroke #FFFFFF\nwidth 2\nroundrect 10 10 44 44 6\n"
vex_end:
align 64
data_end:
EOF

echo "=== Building draw2d freeze baseline (sysv_x64) ==="
"$SAP" build --target sysv_x64 "$TMP/main.asm" -o "$TMP/baseline_x64"
chmod +x "$TMP/baseline_x64"
OUT_X64="$("$TMP/baseline_x64" --bench)"
printf '%s\n' "$OUT_X64"

EXPECTED_HASHES="$(cat <<'HASHEOF'
HASH empty_clip=68285301d7ed7275
HASH odd_stride=c054cb2ed1f0aa29
HASH alpha_bounds=c2b19293dabf31f0
HASH overlap_blits=f03cc863baecc5bc
HASH glyf_draw2d=680bc49d9fd057e3
HASH icon_draw2d=31e642b690d5d262
HASH vex_draw2d=ad7e32310a7ad1f7
HASH blur=ff461195edf4d9b5
HASH sdf=09668315279c406e
HASH surface=fc68b3f74a7eafbe
HASH tonemap=c0dc3996c2fece9b
HASH atlas=bfe1bb2640dde80c
HASH color=78e6634efca24b70
HASH geom=6cc4d1bc0e052a24
HASH motion=6fdc07f8bdc9526c
HASH pixel_parity=29addef98a73cd07
HASHEOF
)"

HASH_X64="$(printf '%s\n' "$OUT_X64" | grep '^HASH ')"
if [ "$HASH_X64" != "$EXPECTED_HASHES" ]; then
	echo "FAIL: sysv_x64 hashes diverged from frozen Section 2.1 baseline!"
	diff -u <(printf '%s\n' "$EXPECTED_HASHES") <(printf '%s\n' "$HASH_X64") || true
	exit 1
fi
echo "PASS: sysv_x64 matches all 16 frozen Section 2.1 baseline hashes!"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	echo "=== Building & verifying draw2d freeze baseline (aapcs64 via qemu-aarch64) ==="
	"$SAP" build --target aapcs64 "$TMP/main.asm" -o "$TMP/baseline_a64"
	chmod +x "$TMP/baseline_a64"
	OUT_A64="$(qemu-aarch64 "$TMP/baseline_a64")"
	HASH_A64="$(printf '%s\n' "$OUT_A64" | grep '^HASH ')"
	if [ "$HASH_A64" != "$EXPECTED_HASHES" ]; then
		echo "FAIL: aapcs64 hashes diverged from frozen Section 2.1 baseline!"
		diff -u <(printf '%s\n' "$EXPECTED_HASHES") <(printf '%s\n' "$HASH_A64") || true
		exit 1
	fi
	echo "PASS: sysv_x64 and aapcs64 hashes are 100% BIT-IDENTICAL and match frozen baseline!"
fi

echo "PASS: tests/gfx/test_draw2d_freeze_baseline.sh"
