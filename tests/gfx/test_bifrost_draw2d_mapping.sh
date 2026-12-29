#!/usr/bin/env bash
# Bifrost operation mapping: frozen scalar oracle, CPU dispatch and headless UI2D.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bifrost_mapping.XXXXXX")"
trap 'if [ "${KEEP_MAPPING_TMP:-0}" = 0 ]; then rm -rf "$TMP"; fi' EXIT

cat > "$TMP/import.asm" <<'EOF'
import "std/bifrost/ui2d.hydro" as ui
import "std/bifrost/ui2d_ops.hydro" as ops
import "std/bifrost/color.hydro" as color
import "std/bifrost/geom.hydro" as geom
import "std/bifrost/motion.hydro" as motion
import "std/bifrost/drivers/cpu_pixel.hydro" as px
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd
EOF
for target in sysv_x64 aapcs64; do
	"$SAP" build -t "$target" "$TMP/import.asm" -o "$TMP/import_$target"
	[ "$(wc -c < "$TMP/import_$target")" -eq 0 ]
done

cat > "$TMP/mapping.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/ui2d.hydro" as ui
import "std/bifrost/ui2d_ops.hydro" as ops
import "std/bifrost/color.hydro" as color
import "std/bifrost/geom.hydro" as geom
import "std/bifrost/motion.hydro" as motion
import "std/bifrost/drivers/cpu_pixel.hydro" as px
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd

region text
	function same(a: *const u8, b: *const u8, n: usize): bool
		for i in 0 ..< n do if a[i] ~= b[i] then return false end end
		return true
	end
	function ref_swizzle_row(p: *u32, n: u64)
		for i in 0 ..< n do local v = p[i]; p[i] = (v & 0xff00ff00) | ((v & 255) << 16) | ((v >> 16) & 255) end
	end
	function ref_swizzle_rect(p: *u32, stride: u64, w: u64, h: u64)
		for y in 0 ..< h do ref_swizzle_row(&p[y * stride], w) end
	end
	function ref_fill_rect(p: *u32, stride: u64, dims: u64, v: u32)
		for y in 0 ..< (dims >> 32) do for x in 0 ..< (dims & 0xffffffff) do p[y * stride + x] = v end end
	end
	function ref_box(p: *u32, w: u32, h: u32, stride: u32, radius: u32, scratch: *u32)
		local r = radius as i64; if r > 128 then r = 128 end
		for y in 0 as i64 ..< h as i64 do
			for x in 0 as i64 ..< w as i64 do
				local a: u64 = 0; local rr: u64 = 0; local g: u64 = 0; local b: u64 = 0
				for k in 0 - r ..< r + 1 do
					local xx = x + k; if xx < 0 then xx = 0 elseif xx >= w as i64 then xx = w as i64 - 1 end
					local v = p[y as u64 * stride as u64 + xx as u64]; a += (v as u64) >> 24; rr += ((v as u64) >> 16) & 255; g += ((v as u64) >> 8) & 255; b += (v as u64) & 255
				end
				local n = (2 * r + 1) as u64; scratch[x as u64] = (((a + n / 2) / n) << 24) as u32 | (((rr + n / 2) / n) << 16) as u32 | (((g + n / 2) / n) << 8) as u32 | ((b + n / 2) / n) as u32
			end
			for x in 0 as u64 ..< w as u64 do p[y as u64 * stride as u64 + x] = scratch[x] end
		end
		for x in 0 as i64 ..< w as i64 do
			for y in 0 as i64 ..< h as i64 do
				local a: u64 = 0; local rr: u64 = 0; local g: u64 = 0; local b: u64 = 0
				for k in 0 - r ..< r + 1 do
					local yy = y + k; if yy < 0 then yy = 0 elseif yy >= h as i64 then yy = h as i64 - 1 end
					local v = p[yy as u64 * stride as u64 + x as u64]; a += (v as u64) >> 24; rr += ((v as u64) >> 16) & 255; g += ((v as u64) >> 8) & 255; b += (v as u64) & 255
				end
				local n = (2 * r + 1) as u64; scratch[y as u64] = (((a + n / 2) / n) << 24) as u32 | (((rr + n / 2) / n) << 16) as u32 | (((g + n / 2) / n) << 8) as u32 | ((b + n / 2) / n) as u32
			end
			for y in 0 as u64 ..< h as u64 do p[y * stride as u64 + x as u64] = scratch[y] end
		end
	end
	function ref_half(h: u32): u32
		local e = (h >> 10) & 31; local m = h & 1023
		if e == 0 then return color.from_linear12((m >> 8) * 4095 / 65536) end
		if e == 31 then if m ~= 0 or (h & 0x8000) ~= 0 then return 0 end; return 255 end
		if (h & 0x8000) ~= 0 then return 0 end
		if e >= 24 then return 255 end
		if e < 9 then local v = (m + 1024) >> (9 - e); local d = v as u64 + 65536; return color.from_linear12(((v as u64 * 4095 + d / 2) / d) as u32) end
		local v = ((m + 1024) as u64) << (e - 9) as u64
		local d = v + 65536
		local lin = ((v * 4095) as u32 as u64 + d / 2) / d
		if lin > 4095 then lin = 4095 end
		return color.from_linear12(lin as u32)
	end
	function pixel(features: u64): i32
		local a: [1400]u32; local b: [1400]u32
		for i in 0 as usize ..< 1400 do a[i] = i as u32 * 0x1020304 + 0x12345678; b[i] = a[i] end
		local state: u32 = 0x12345678
		for i in 0 as usize ..< 1027 do state = state * 1664525 + 1013904223; a[i] = state; b[i] = state end
		pxd.swizzle_argb_rgba_row_with_features(&a[0], 1027, features)
		ref_swizzle_row(&b[0], 1027)
		if not same(&a[0] as *const u8, &b[0] as *const u8, 5600) then return 10 end
		pxd.swizzle_argb_rgba_rect_with_features(&a[0], 43, 37, 29, features)
		ref_swizzle_rect(&b[0], 43, 37, 29)
		if not same(&a[0] as *const u8, &b[0] as *const u8, 5600) then return 11 end
		pxd.fill_u32_rect_with_features(&a[0], 43, 37 | (29 as u64 << 32), 0xA1B2C3D4, features)
		ref_fill_rect(&b[0], 43, 37 | (29 as u64 << 32), 0xA1B2C3D4)
		if not same(&a[0] as *const u8, &b[0] as *const u8, 5600) then return 12 end
		pxd.swizzle_argb_rgba_row(&a[0], 1027); ref_swizzle_row(&b[0], 1027)
		pxd.swizzle_argb_rgba_rect(&a[0], 43, 37, 29); ref_swizzle_rect(&b[0], 43, 37, 29)
		pxd.fill_u32_rect(&a[0], 43, 37 | (29 as u64 << 32), 0x12345678); ref_fill_rect(&b[0], 43, 37 | (29 as u64 << 32), 0x12345678)
		if not same(&a[0] as *const u8, &b[0] as *const u8, 5600) then return 13 end
		local f: [128]f32
		local rt: [32]u32
		px.rgba8_to_f32x4_linear(&f[0], &a[0] as *const u8, 32)
		px.f32x4_to_rgba8_linear(&rt[0] as *u8, &f[0], 32)
		if not same(&a[0] as *const u8, &rt[0] as *const u8, 128) then return 15 end
		for i in 0 as usize ..< 1400 do a[i] = i as u32 * 0x1020304 + 0x12345678; b[i] = a[i] end
		local scratch_a: [43]u32; local scratch_b: [43]u32
		px.box_separable(&a[0], 37, 29, 43, 3, &scratch_a[0]); ref_box(&b[0], 37, 29, 43, 3, &scratch_b[0])
		if not same(&a[0] as *const u8, &b[0] as *const u8, 5600) then return 16 end
		return 0
	end
	function resources(): i32
		local n: [32]ops.AtlasNode
		local a: ops.Atlas
		if not ops.atlas_init(&a, &n[0], 32, (32 as u64 << 32) | 32) then return 20 end
		local packed_area: u64 = 0
		for i in 0 as u32 ..< 8 do
			local xy: [2]u32
			local w = (i * 5) % 13 + 1; local h = (i * 3) % 11 + 1
			if ops.atlas_pack(&a, w, h, &xy[0]) == 1 then
				if xy[0] + w > 32 or xy[1] + h > 32 then return 22 end
				packed_area += (w * h) as u64
			end
		end
		if packed_area == 0 or a.used_area ~= packed_area or ops.atlas_occupancy(&a) == 0 then return 23 end
		ops.atlas_reset(&a)
		if a.node_len ~= 1 or a.used_area ~= 0 then return 24 end
		local icon: [10]u8; local dst: [10]u8; local ref: [10]u8
		for i in 0 as usize ..< 10 do icon[i] = i as u8 * 13 end
		local desc: ops.IconDesc = { cov_off = 8, width = 2, height = 1 }
		local p, wh = ops.icon_get(&desc, 1, 0)
		if p as u64 ~= (&desc as u64) + 8 or wh ~= 0x00010002 then return 25 end
		if ops.icon_dilate_bold(&dst[0], &icon[0], 5, 2, 5, 5) < 0 then return 26 end
		for y in 0 as usize ..< 2 do
			for x in 0 as usize ..< 5 do
				local best = icon[y * 5 + x]
				if x > 0 and icon[y * 5 + x - 1] > best then best = icon[y * 5 + x - 1] end
				ref[y * 5 + x] = best
			end
		end
		if not same(&dst[0], &ref[0], 10) then return 27 end
		if color.to_linear12(0) ~= 0 or color.to_linear12(255) ~= 4095 then return 28 end
		if color.from_linear12(0) ~= 0 or color.from_linear12(4095) ~= 255 then return 28 end
		for i in 0 as u32 ..< 255 do
			if color.to_linear12(i) > color.to_linear12(i + 1) then return 28 end
		end
		if color.premul_px(0x80FFFFFF) ~= 0x80808080 or color.premul_px(0x00FFFFFF) ~= 0 then return 29 end
		if color.unpremul_px(0x80808080) ~= 0x80FFFFFF or color.unpremul_px(0x00123456) ~= 0 then return 30 end
		if color.lerp_rgb(0xFF000000, 0xFF112233, 0) ~= 0xFF000000 or color.lerp_rgb(0xFF000000, 0xFF112233, 255) ~= 0xFF112233 then return 31 end
		if ops.half_to_alpha_u8(0x0000) ~= 0 or ops.half_to_alpha_u8(0x3c00) ~= 255 or ops.half_to_alpha_u8(0x3800) ~= 128 or ops.half_to_alpha_u8(0x8000) ~= 0 or ops.half_to_alpha_u8(0x7c00) ~= 255 or ops.half_to_alpha_u8(0x7e00) ~= 0 then return 32 end
		for i in 0 as u32 ..< 65536 do
			local e = (i >> 10) & 31
			if e >= 9 and e < 24 and (i & 0x8000) == 0 then
				local m = (i & 1023) + 1024
				local v = m as u64 << (e - 9) as u64
				local d = v + 65536
				local lin = (v * 4095 + d / 2) / d
				if lin > 4095 then lin = 4095 end
				if ops.half_to_srgb_u8(i) ~= color.from_linear12(lin as u32) then return 32 end
			elseif ops.half_to_srgb_u8(i) ~= ref_half(i) then return 100 + e as i32 end
		end
		if ops.half_to_srgb_u8(0x7bff) ~= 255 or ops.half_to_srgb_u8(0x7c00) ~= 255 or ops.half_to_srgb_u8(0x7e00) ~= 0 then return 35 end
		if ops.half_to_srgb_u8(0x4c01) ~= color.from_linear12(3854) or ops.half_to_srgb_u8(0x4fff) ~= color.from_linear12(3971) then return 37 end
		if ops.half_to_srgb_u8(0x4c01) == ref_half(0x4c01) then return 38 end
		if ops.rgba16f_to_xrgb8888(0x3c007bff7bff7bff) ~= 0xffffffff then return 36 end
		local vp: ops.AspectViewport = { src_w = 13, src_h = 7, dst_w = 37, dst_h = 29, ..0 }
		ops.aspect_viewport_compute(&vp)
		if vp.vp_x ~= 0 or vp.vp_y ~= 5 or vp.vp_w ~= 37 or vp.vp_h ~= 19 then return 33 end
		local source: [364]u8
		for i in 0 as usize ..< 364 do source[i] = i as u8 end
		local aout: [4300]u8
		ops.aspect_rgba_to_bgra(&source[0], &aout[0], &vp, 0x12345678)
		local top_px = aout[0] as u32 | (aout[1] as u32 << 8) | (aout[2] as u32 << 16) | (aout[3] as u32 << 24)
		if top_px ~= 0x12345678 then return 34 end
		local mid_off: usize = (5 * 37) * 4
		if aout[mid_off] ~= source[2] or aout[mid_off + 1] ~= source[1] or aout[mid_off + 2] ~= source[0] or aout[mid_off + 3] ~= source[3] then return 34 end
		return 0
	end
	function helpers(): i32
		local a: geom.RectI32 = { x0 = -3, y0 = 2, x1 = 12, y1 = 17 }
		if not geom.rect_contains_pt(&a, 4, 5) or geom.rect_contains_pt(&a, 12, 5) or geom.rect_contains_pt(&a, -4, 5) then return 40 end
		if geom.checked_surface_bytes(37, 29, 43, 4, 2) ~= 9976 then return 41 end
		if motion.ease_out_cubic(0) ~= 0 or motion.ease_out_cubic(65536) ~= 65536 or motion.ease_out_cubic(32768) ~= 57344 then return 42 end
		local sp: motion.ScrollbarSpec = { track_len = 100, viewport_len = 20, content_len = 300, scroll_pos = 12, min_thumb = 4, ..0 }
		local v, n = motion.scrollbar_thumb(&sp)
		if n < 4 or n > 100 or v + n > 100 then return 43 end
		local q: i64 = 0
		if geom.mul_q16(&q, 0x7fffffffffffffff, 65536) ~= 0 or q ~= 0x7fffffffffffffff then return 44 end
		if geom.mul_q16(&q, -0x7fffffffffffffff, 65536) ~= 0 or q ~= -0x7fffffffffffffff then return 45 end
		if geom.mul_q16(&q, 0x4000000000000000, 131072) ~= -1 then return 46 end
		if geom.mul_q16(&q, 0x123456789abcdef0, 0x34567) ~= 0 or q ~= 0x3b8c71c71c71c6e4 then return 47 end
		if geom.mul_q16(&q, -0x123456789abcdef0, 0x34567) ~= 0 or q ~= -0x3b8c71c71c71c6e4 then return 48 end
		if geom.mul_q16(&q, 0x4000000000000000, 65536) ~= 0 or q ~= 0x4000000000000000 then return 49 end
		if geom.mul_q16(&q, -0x8000000000000000, 65536) ~= 0 or q ~= -0x8000000000000000 then return 72 end
		local edge: geom.RectI32 = { x0 = 2147483646, y0 = 2147483646, x1 = 2147483647, y1 = 2147483647 }
		geom.rect_inflate(&a, &edge, -2147483648, -2147483648)
		if a.x0 ~= 2147483647 or a.y0 ~= 2147483647 or a.x1 ~= -1 or a.y1 ~= -1 then return 60 end
		local low: geom.RectI32 = { x0 = -2147483648, y0 = -2147483648, x1 = -2147483647, y1 = -2147483647 }
		geom.rect_inflate(&a, &low, 2147483647, 2147483647)
		if a.x0 ~= -2147483648 or a.y0 ~= -2147483648 or a.x1 ~= 0 or a.y1 ~= 0 then return 61 end
		local s: motion.SmoothScroller
		motion.scroller_init(&s, 0, 2147483647); motion.scroller_jump(&s, 2147483646)
		if motion.scroller_impulse(&s, 2147483647, 1, 1) ~= 0 or s.target_q8 ~= 2147483647 or s.pos_q8 ~= 2147483647 then return 62 end
		motion.scroller_init(&s, -2147483648, 0); motion.scroller_jump(&s, -2147483647)
		if motion.scroller_impulse(&s, -2147483648, 1, 1) ~= 0 or s.target_q8 ~= -2147483648 or s.pos_q8 ~= -2147483648 then return 63 end
		return 0
	end
	function batch(): i32
		local dev: bt.Device; local batches: [8]ui.UiBatch; local verts: [128]ui.UiVertex; local indices: [192]u32; local ubo: [256]u8
		local cfg: ui.Ui2dConfig = { dev = &dev, batches = &batches[0], max_batches = 8, ..0 }
		cfg.vb_buf.cpu_va = &verts[0] as u64; cfg.vb_buf.size = 6144
		cfg.ib_buf.cpu_va = &indices[0] as u64; cfg.ib_buf.size = 768
		cfg.ubo_buf.cpu_va = &ubo[0] as u64; cfg.ubo_buf.size = 256
		local b: ui.Ui2dBatcher
		if ui.init(&b, &cfg) ~= bt.OK or ui.begin(&b, 64, 64) ~= bt.OK then return 50 end
		local d: ui.UiRectRoundedGrad = { x = 2.0, y = 2.0, w = 20.0, h = 20.0, radius_px = 4.0, top_rgba = 0xFF0000FF, bottom_rgba = 0x0000FFFF, ..0 }
		if ui.rect_rounded_grad(&b, &d) ~= bt.OK then return 51 end
		if verts[0].r ~= 1.0 or verts[2].b ~= 1.0 or verts[3].b ~= 1.0 or verts[2].mode ~= ui.MODE_ROUNDED then return 52 end
		local ring: ui.UiDisc = { cx = 35.0, cy = 35.0, radius = 12.0, rgba = 0xFFFFFFFF, ..0 }
		if ui.disc_ring(&b, &ring, 3.0, 0xFF0000FF) ~= bt.OK then return 53 end
		if verts[4].mode ~= ui.MODE_DISC_RING or verts[4].param ~= 0.25 or verts[8].mode ~= ui.MODE_DISC then return 54 end
		local prev: ui.UiSprite = { x = 1.0, y = 1.0, w = 8.0, h = 8.0, u1 = 1.0, v1 = 1.0, rgba = 0xFFFFFFFF, ..0 }
		local next: ui.UiSprite = prev
		if ui.sprite_crossfade(&b, &prev, &next, 128) ~= bt.OK then return 55 end
		if b.vert_count ~= 20 or b.index_count ~= 30 or b.batch_count ~= 1 then return 56 end
		if verts[12].a ~= 1.0 or verts[12].r ~= 1.0 or verts[16].a < 0.50 or verts[16].a > 0.51 or verts[16].r ~= 1.0 then return 57 end
		if ui.rgba_from_argb(0x12345678) ~= 0x34567812 or ui.argb_from_rgba(0x34567812) ~= 0x12345678 then return 58 end
		if ui.disc_ring(nil, &ring, 3.0, 0xFF0000FF) ~= bt.ERR_INVALID or ui.sprite_crossfade(nil, &prev, &next, 128) ~= bt.ERR_INVALID or ui.rect_rounded_grad(nil, &d) ~= bt.ERR_INVALID then return 59 end
		if ui.disc_ring(nil, &ring, 0.0, 0) ~= bt.ERR_INVALID or ui.sprite_crossfade(nil, &prev, &next, 0) ~= bt.ERR_INVALID then return 64 end
		local empty: ui.UiSprite = { w = 0.0, h = 0.0, ..0 }
		if ui.sprite_crossfade(&b, &empty, &next, 128) ~= bt.OK or b.vert_count ~= 24 or verts[20].a < 0.50 or verts[20].a > 0.51 then return 65 end
		if ui.sprite_crossfade(&b, &prev, &empty, 128) ~= bt.OK or b.vert_count ~= 28 or verts[24].a < 0.49 or verts[24].a > 0.50 then return 66 end
		if ui.sprite_crossfade(&b, &empty, &empty, 128) ~= bt.OK or b.vert_count ~= 28 then return 67 end
		if ui.disc_ring(&b, &ring, 12.0, 0xFF0000FF) ~= bt.OK or b.vert_count ~= 32 or verts[28].param ~= 1.0 then return 68 end
		if ui.disc_ring(&b, &ring, 3.0, 0xFF000000) ~= bt.OK or b.vert_count ~= 36 or verts[32].mode ~= ui.MODE_DISC then return 69 end
		if ui.disc_ring(&b, &ring, 12.0, 0xFF000000) ~= bt.OK or b.vert_count ~= 36 then return 70 end
		return 0
	end
	export function run(features: u64): i32
		local rc = pixel(features); if rc ~= 0 then return rc end
		rc = resources(); if rc ~= 0 then return rc end
		rc = helpers(); if rc ~= 0 then return rc end
		return batch()
	end
end
EOF
cat > "$TMP/main.asm" <<EOF
import "std/host_exe.asm" as host
import "std/os/proc.asm" as proc
import "std/os/io.asm" as osio
import "std/arch/cpu.asm" as cpu
import "std/math/fixed.hydro" as fixed
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ui2d.hydro" as ui
import "std/bifrost/ui2d_ops.hydro" as ops
import "std/bifrost/color.hydro" as color
import "std/bifrost/geom.hydro" as geom
import "std/bifrost/motion.hydro" as motion
import "std/bifrost/drivers/cpu_pixel.hydro" as px
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd
import "$TMP/mapping.hydro" as mapping
assert cpu.FEAT_AVX2 == 8
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0
		frame save abi.lr, align 16
			a0 = 0
			invoke mapping.run
			if rv ~= 0 then
				a0 := rv
				invoke proc.exit
			end
			invoke cpu.has_avx2
			if rv ~= 0 then
				a0 = cpu.FEAT_AVX2
				invoke mapping.run
				if rv ~= 0 then
					a0 := rv
					invoke proc.exit
				end
			end
			invoke cpu.has_avx2
			if rv ~= 0 then
				addr.near @a1, msg_avx2
			else
				addr.near @a1, msg_base
			end
			a0 = 1
			a2 = 10
			invoke osio.write_all
			a0 = 0
			invoke proc.exit
		end
	end
emit host.start_main(entry_fn=main)
emit mapping.text
emit proc.text
emit osio.text
emit cpu.text
emit fixed.text
emit bf.core
emit ui.text
emit ops.text
emit color.text
emit color.rodata
emit geom.text
emit motion.text
emit px.text
emit px.blur
emit px.rodata
if_arch x86_64
	emit px.text_avx2
end
emit pxd.text
msg_avx2: byte "SIMD=AVX2", 10
msg_base: byte "SIMD=BASE", 10
text_end:
align 4096
data_start:
data_end:
EOF
for target in sysv_x64 aapcs64; do
	"$SAP" build -t "$target" "$TMP/main.asm" -o "$TMP/mapping_$target"
	chmod +x "$TMP/mapping_$target"
done
echo 'sysv_x64 forced baseline: SSE2; host path follows:'
run_x64 "$TMP/mapping_sysv_x64"
if command -v qemu-aarch64 >/dev/null 2>&1; then echo 'aapcs64 baseline: NEON; host path follows:'; run_a64 "$TMP/mapping_aapcs64"; else echo 'SKIP: qemu-aarch64 unavailable; NEON not run'; fi
echo 'PASS: Bifrost mapping forced baseline, host dispatch, resources and batching parity'
# Real CPU driver rendering, no GPU initialization: ShaderIR, SSE2, AVX2 and NEON.
BIFROST_MAPPING_SCENE=1 bash tests/test_bifrost_ui_bundle.sh | tee "$TMP/headless.log"
grep -q 'BUNDLE_HASH=8acb75873b57679c' "$TMP/headless.log"
