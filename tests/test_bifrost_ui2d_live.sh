#!/usr/bin/env bash
# tests/test_bifrost_ui2d_live.sh — Live & Dual-Arch Verification for Bifrost UI2D + Window Presenter (Issue #188)
# Proves:
#   1. 6-ABI pin-safe + lint + fmt + 0-byte import gate for std/bifrost/ui2d.asm & std/bifrost/window_present.asm
#   2. Full 3D (Pass 1 clear) + 2D HUD (Pass 2 ui2d.flush Load.KEEP, depth off, 0 CPU backbuffer touch)
#      covering rect, rect_grad, rect_outline, rect_rounded, BGRA8 textured sprite, R8 glyph_r8 + 1px drop shadow,
#      nested push_scissor/pop_scissor, and rotated circularly-masked disc plus transformed atlas sprites
#      (pivot scale, texel inset, rotation, FLIP_H) and ordered coalescing sprite_batch/atlas_batch runs, plus
#      ordered connected polyline strokes with miter-joined corners (atomic capacity reject + explicit errors),
#      dashed polyline strokes with phase (live rendering, negative/large phase wrapping, shared miter joins
#      across corners, odd dash_count doubling, atomic capacity reject, nonprogress guards + explicit errors),
#      quadratic & cubic bezier strokes (live curve rendering, aliasing-safe scratch, atomic reject + errors),
#      plus viewport-culled atlas tilemaps (unaligned viewport, edge-culling, empty cells, FLIP_H/FLIP_V + tint,
#      large/negative grid bounds without cutoffs, cross-call painter order, atomic reject on full capacity) on:
#        - driver_cpu (dual-arch sysv_x64 + aapcs64, verified bit-identical!)
#        - live driver_amd (Radeon 610M POWER_LOW + DEV_FLAG_VALIDATE_PM4 | DEV_FLAG_REQUIRE_GFX, 0 kernel amdgpu errors!)
#   3. Non-64px-aligned stride & CSD chrome_h=28 Swapchain + wp.sync_window resize across 1277x719, 1920x1080, 3440x1440
#      + oswin.surface_validate accepting stride_bytes == pitch > width * 4 cleanly.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_ui2d_live.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI Proof Gate & 0-Byte Import (ui2d.asm + window_present.asm) ==="
for f in std/bifrost/ui2d.asm std/bifrost/window_present.asm; do
	"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
cat > "$TMP/imp_zero.asm" <<'EOF'
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/ui2d_shaders.asm" as uish
import "std/bifrost/window_present.asm" as wp
EOF
"$SAP" build --target sysv_x64 "$TMP/imp_zero.asm" -o "$TMP/imp_zero_x64.bin"
"$SAP" build --target aapcs64 "$TMP/imp_zero.asm" -o "$TMP/imp_zero_a64.bin"
if [ "$(wc -c < "$TMP/imp_zero_x64.bin")" -ne 0 ] || [ "$(wc -c < "$TMP/imp_zero_a64.bin")" -ne 0 ]; then
	echo "FAIL: ui2d/ui2d_shaders/window_present emitted non-zero bytes on import"
	exit 1
fi
echo "PASS: std/bifrost/ui2d.asm & std/bifrost/window_present.asm PROVEN across all 6 ABIs (0 findings, 0-byte import)."

# Portable Hydro test runtime shared identically across sysv_x64 CPU, aapcs64 CPU, and live AMD RDNA2!
cat > "$TMP/ui2d_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/abi/window.asm" as wabi
import "std/os/window.asm" as oswin
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/window_present.asm" as wp

export struct Ui2dRunArgs
	kind:     u32
	power:    u32
	flags:    u32
	_pad0:    u32
	vs:       bt.Program
	fs:       bt.Program
	arena:    u64
	out_hash: u64
end

region text

function px_at(base: u64, pitch: u32, x: u32, y: u32): u32
	local p = (base + (y as u64) * (pitch as u64) + ((x as u64) << 2)) as *const u32
	return p[0]
end

// BGRA8 LE u32: B=[7:0], G=[15:8], R=[23:16], A=[31:24]
// Pass 1 clear color (0.0, 0.125, 0.25, 1.0) -> R=0, G~32, B~64, A=255
function is_bg(px: u32): u32
	local b = px & 0xFF
	local g = (px >> 8) & 0xFF
	local r = (px >> 16) & 0xFF
	local a = (px >> 24) & 0xFF
	if r <= 4 and g >= 29 and g <= 35 and b >= 61 and b <= 67 and a >= 250 then
		return 1
	end
	return 0
end

function abs_diff(a: u32, b: u32): u32
	if a >= b then return a - b end
	return b - a
end

function is_rgb(px: u32, r_exp: u32, g_exp: u32, b_exp: u32, tol: u32): u32
	local b = px & 0xFF
	local g = (px >> 8) & 0xFF
	local r = (px >> 16) & 0xFF
	local a = (px >> 24) & 0xFF
	if abs_diff(r, r_exp) <= tol and abs_diff(g, g_exp) <= tol and abs_diff(b, b_exp) <= tol and a >= 250 then
		return 1
	end
	return 0
end

function hash_bgra_256(base: u64, pitch: u32): u64
	local h: u64 = 0xCBF29CE484222325
	local prime: u64 = 0x100000001B3
	for y in 0 ..< 256 do
		local row = (base + (y as u64) * (pitch as u64)) as *const u8
		for i in 0 ..< 1024 do
			h = (h ^ (row[i as usize] as u64)) * prime
		end
	end
	return h
end

export function run_ui2d_frame(args: *Ui2dRunArgs): i32
	local dev: bt.Device
	local dd: bt.DeviceDesc = {
		kind      = args.kind,
		power     = args.power,
		flags     = args.flags,
		mem       = args.arena,
		mem_bytes = 65536,
		..0
	}
	if bfa.open(&dev, &dd) ~= bt.OK then return 10 end

	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK then bf.close(&dev); return 11 end
	if args.kind == bt.BACKEND_CPU then
		if caps.kind ~= bt.BACKEND_CPU then bf.close(&dev); return 12 end
	else
		if caps.kind ~= bt.BACKEND_AMD then bf.close(&dev); return 13 end
	end

	// Allocate 1 MiB slab for cmd IB + UI2D VB/IB/UBO/TexTable
	local slab: bt.Slab
	if bf.alloc_slab(&dev, 1048576, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &slab) ~= bt.OK then
		bf.close(&dev)
		return 14
	end
	local ib_cmd: bt.Buffer
	local vb_buf: bt.Buffer
	local ib_buf: bt.Buffer
	local ubo_buf: bt.Buffer
	local tex_tbl_buf: bt.Buffer
	local bg_vb_buf: bt.Buffer
	bf.slice_buffer(&slab, 0, 65536, &ib_cmd)
	bf.slice_buffer(&slab, 65536, 65536, &vb_buf)
	bf.slice_buffer(&slab, 131072, 65536, &ib_buf)
	bf.slice_buffer(&slab, 196608, 4096, &ubo_buf)
	bf.slice_buffer(&slab, 200704, 4096, &tex_tbl_buf)
	bf.slice_buffer(&slab, 204800, 4096, &bg_vb_buf)

	// Populate 3 vertices (UiVertex 48B) for Pass 1 3D background triangle in bottom-right [180..240, 180..230]
	// Color = opaque teal (0.0, 0.5, 0.5, 1.0), mode = MODE_SOLID (0.0)
	local bgv = bg_vb_buf.cpu_va as *ui2d.UiVertex
	bgv[0] = { sx = 210.0, sy = 180.0, lx = 0.0, ly = 0.0, r = 0.0, g = 0.5, b = 0.5, a = 1.0, u = 0.0, v = 0.0, param = 0.0, mode = 0.0 }
	bgv[1] = { sx = 240.0, sy = 230.0, lx = 0.0, ly = 0.0, r = 0.0, g = 0.5, b = 0.5, a = 1.0, u = 0.0, v = 0.0, param = 0.0, mode = 0.0 }
	bgv[2] = { sx = 180.0, sy = 230.0, lx = 0.0, ly = 0.0, r = 0.0, g = 0.5, b = 0.5, a = 1.0, u = 0.0, v = 0.0, param = 0.0, mode = 0.0 }

	// 1. 256x256 BGRA8 backbuffer render target
	local rt: bt.Texture
	local td_rt: bt.TextureDesc = {
		width  = 256,
		height = 256,
		format = bt.FMT_BGRA8,
		mem    = bt.MEM_GPU | bt.MEM_READBACK,
		..0
	}
	if bf.new_texture(&dev, &td_rt, &rt) ~= bt.OK then
		bf.free_slab(&dev, &slab)
		bf.close(&dev)
		return 15
	end

	// 2. 64x64 BGRA8 checkerboard texture (TL/BR = Magenta 0xFFFF00FF, TR/BL = Green 0xFF00FF00)
	local tex_chk: bt.Texture
	local td_chk: bt.TextureDesc = {
		width  = 64,
		height = 64,
		format = bt.FMT_BGRA8,
		mem    = bt.MEM_GPU | bt.MEM_UPLOAD | bt.MEM_READBACK,
		filter = 0, // NEAREST
		wrap   = 1, // CLAMP
		..0
	}
	if bf.new_texture(&dev, &td_chk, &tex_chk) ~= bt.OK then
		bf.free_texture(&dev, &rt)
		bf.free_slab(&dev, &slab)
		bf.close(&dev)
		return 16
	end
	for y in 0 ..< 64 do
		local row = (tex_chk.cpu_va + (y as u64) * (tex_chk.pitch as u64)) as *u32
		for x in 0 ..< 64 do
			local qx: u32 = 0
			local qy: u32 = 0
			if x >= 32 then qx = 1 end
			if y >= 32 then qy = 1 end
			if (qx ^ qy) == 0 then
				row[x as usize] = 0xFFFF00FF // BGRA8 Magenta (R=255, G=0, B=255, A=255)
			else
				row[x as usize] = 0xFF00FF00 // BGRA8 Green   (R=0, G=255, B=0, A=255)
			end
		end
	end

	// 3. 16x16 R8 alpha-mask glyph texture (center 8x8 [4..12) = 255, border = 0)
	local tex_r8: bt.Texture
	local td_r8: bt.TextureDesc = {
		width  = 16,
		height = 16,
		format = bt.FMT_R8,
		mem    = bt.MEM_GPU | bt.MEM_UPLOAD | bt.MEM_READBACK,
		filter = 0, // NEAREST
		wrap   = 1, // CLAMP
		..0
	}
	if bf.new_texture(&dev, &td_r8, &tex_r8) ~= bt.OK then
		bf.free_texture(&dev, &tex_chk)
		bf.free_texture(&dev, &rt)
		bf.free_slab(&dev, &slab)
		bf.close(&dev)
		return 17
	end
	for y in 0 ..< 16 do
		local row = (tex_r8.cpu_va + (y as u64) * (tex_r8.pitch as u64)) as *u8
		for x in 0 ..< 16 do
			if x >= 4 and x < 12 and y >= 4 and y < 12 then
				row[x as usize] = 255
			else
				row[x as usize] = 0
			end
		end
	end

	// 4. Create UI2D Graphics Pipeline (BGRA8, depth disabled, Cull.NONE, Blend.ALPHA, 48B stride)
	local pipe: bt.Handle
	local gdesc: bt.GfxDesc = {
		vs          = args.vs,
		fs          = args.fs,
		color_count = 1,
		depth_fmt   = bt.FMT_NONE,
		cull        = bt.CULL_NONE,
		blend       = bt.BLEND_ALPHA,
		vb_stride   = ui2d.VERTEX_STRIDE,
		..0
	}
	gdesc.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&dev, &gdesc, &pipe) ~= bt.OK then
		bf.free_texture(&dev, &tex_r8)
		bf.free_texture(&dev, &tex_chk)
		bf.free_texture(&dev, &rt)
		bf.free_slab(&dev, &slab)
		bf.close(&dev)
		return 18
	end

	// 5. Initialize Ui2dBatcher
	local batches: [32]ui2d.UiBatch
	local ucfg: ui2d.Ui2dConfig = {
		dev         = &dev,
		pipe        = pipe,
		vb_buf      = vb_buf,
		ib_buf      = ib_buf,
		ubo_buf     = ubo_buf,
		tex_tbl_buf = tex_tbl_buf,
		batches     = &batches[0],
		max_batches = 32,
		clear_bgra  = 0
	}
	local b: ui2d.Ui2dBatcher
	if ui2d.init(&b, &ucfg) ~= bt.OK then return 19 end
	if ui2d.begin(&b, 256, 256) ~= bt.OK then return 20 end

	// ---- Queue ALL 2D HUD Primitives ----
	// P1: Solid rect at (16, 16, 40, 32) -> Pure Red
	if ui2d.rect(&b, 16.0, 16.0, 40.0, 32.0, ui2d.pack_rgba(255, 0, 0, 255)) ~= bt.OK then return 21 end

	// P2: 4-corner rect_grad at (64, 16, 48, 32) -> TL=Red, TR=Green, BR=Blue, BL=Yellow
	local rg: ui2d.UiRectGrad = {
		x    = 64.0,
		y    = 16.0,
		w    = 48.0,
		h    = 32.0,
		c_tl = ui2d.pack_rgba(255, 0, 0, 255),
		c_tr = ui2d.pack_rgba(0, 255, 0, 255),
		c_br = ui2d.pack_rgba(0, 0, 255, 255),
		c_bl = ui2d.pack_rgba(255, 255, 0, 255)
	}
	if ui2d.rect_grad(&b, &rg) ~= bt.OK then return 22 end

	// P3: rect_outline at (128, 16, 40, 32), thickness=4 -> Yellow frame, hollow interior
	local ro: ui2d.UiOutline = {
		x         = 128.0,
		y         = 16.0,
		w         = 40.0,
		h         = 32.0,
		thickness = 4.0,
		rgba      = ui2d.pack_rgba(255, 255, 0, 255)
	}
	if ui2d.rect_outline(&b, &ro) ~= bt.OK then return 23 end

	// P4: rect_rounded at (184, 16, 48, 32), radius_px=12 -> Cyan rounded pill
	local rr: ui2d.UiRectRounded = {
		x         = 184.0,
		y         = 16.0,
		w         = 48.0,
		h         = 32.0,
		radius_px = 12.0,
		rgba      = ui2d.pack_rgba(0, 255, 255, 255)
	}
	if ui2d.rect_rounded(&b, &rr) ~= bt.OK then return 24 end

	// P5: Textured sprite (64x64 BGRA8 checkerboard, Filter.NEAREST via ui2d.bind_texture) at (16, 72, 64, 64)
	if ui2d.bind_texture(&b, &tex_chk, 0, 1) ~= bt.OK then return 25 end
	local sp: ui2d.UiSprite = {
		x         = 16.0,
		y         = 72.0,
		w         = 64.0,
		h         = 64.0,
		u0        = 0.0,
		v0        = 0.0,
		u1        = 1.0,
		v1        = 1.0,
		angle_rad = 0.0,
		pivot_x   = 0.5,
		pivot_y   = 0.5,
		rgba      = ui2d.pack_rgba(255, 255, 255, 255),
		flags     = 0,
		_pad0     = 0
	}
	if ui2d.sprite(&b, &sp) ~= bt.OK then return 26 end

	// P6: R8 alpha-mask glyph_r8 with 1px drop shadow at (100, 80, 16, 16)
	if ui2d.bind_texture(&b, &tex_r8, 0, 1) ~= bt.OK then return 27 end
	local gl: ui2d.UiGlyph = {
		x           = 100.0,
		y           = 80.0,
		w           = 16.0,
		h           = 16.0,
		u0          = 0.0,
		v0          = 0.0,
		u1          = 1.0,
		v1          = 1.0,
		rgba        = ui2d.pack_rgba(255, 255, 255, 255),
		shadow_rgba = ui2d.pack_rgba(0, 0, 0, 255)
	}
	if ui2d.glyph_r8(&b, &gl) ~= bt.OK then return 28 end

	// P7: Nested push_scissor / pop_scissor clipped orange panel
	// Outer [144..240, 72..136], Nested [160..208, 88..120]
	if ui2d.push_scissor(&b, 144, 72, 96, 64) ~= bt.OK then return 29 end
	if ui2d.push_scissor(&b, 160, 88, 48, 32) ~= bt.OK then return 30 end
	if ui2d.rect(&b, 144.0, 72.0, 96.0, 64.0, ui2d.pack_rgba(255, 128, 0, 255)) ~= bt.OK then return 31 end
	if ui2d.pop_scissor(&b) ~= bt.OK then return 32 end
	if ui2d.pop_scissor(&b) ~= bt.OK then return 33 end

	// P8: Rotated circularly-masked disc at (64, 200), radius=30, angle=pi/4, textured with checkerboard TL quadrant (Magenta)
	if ui2d.bind_texture(&b, &tex_chk, 0, 1) ~= bt.OK then return 34 end
	local dc: ui2d.UiDisc = {
		cx        = 64.0,
		cy        = 200.0,
		radius    = 30.0,
		angle_rad = 0.78539816,
		u0        = 0.0,
		v0        = 0.0,
		u1        = 0.45,
		v1        = 0.45,
		rgba      = ui2d.pack_rgba(255, 255, 255, 255),
		textured  = 1
	}
	if ui2d.disc(&b, &dc) ~= bt.OK then return 35 end

	// ---- P9..P15: Transformed Atlas Sprites & Ordered Coalesced Batching ----
	// The 64x64 checkerboard doubles as an atlas page: TL/BR = Magenta, TR/BL = Green.
	local page: ui2d.UiAtlasPage = {
		width  = 64.0,
		height = 64.0,
		inset  = 0.0,
		_pad0  = 0
	}
	if ui2d.bind_texture(&b, &tex_chk, 0, 1) ~= bt.OK then return 110 end

	// P9: 2x scale about the pivot grows the 8x8 quad @(16,144) to [12..28, 140..156]
	local sp_scale: ui2d.UiAtlasSprite = {
		x          = 16.0,
		y          = 144.0,
		w          = 8.0,
		h          = 8.0,
		region_x   = 0.0,
		region_y   = 0.0,
		region_w   = 32.0,
		region_h   = 32.0,
		angle_rad  = 0.0,
		pivot_x    = 0.5,
		pivot_y    = 0.5,
		scale_x    = 2.0,
		scale_y    = 2.0,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255),
		flags      = 0,
		_pad0      = 0
	}
	if ui2d.atlas_sprite(&b, &page, &sp_scale) ~= bt.OK then return 111 end

	// P10: inset=16 collapses the sampled region onto the single center texel (32,32) = Magenta
	local page_inset: ui2d.UiAtlasPage = {
		width  = 64.0,
		height = 64.0,
		inset  = 16.0,
		_pad0  = 0
	}
	local sp_inset: ui2d.UiAtlasSprite = {
		x          = 32.0,
		y          = 140.0,
		w          = 32.0,
		h          = 32.0,
		region_x   = 16.0,
		region_y   = 16.0,
		region_w   = 32.0,
		region_h   = 32.0,
		angle_rad  = 0.0,
		pivot_x    = 0.5,
		pivot_y    = 0.5,
		scale_x    = 1.0,
		scale_y    = 1.0,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255),
		flags      = 0,
		_pad0      = 0
	}
	if ui2d.atlas_sprite(&b, &page_inset, &sp_inset) ~= bt.OK then return 112 end

	// P11: 90-degree rotation about the pivot swaps the sampled checker quadrants
	local sp_rot: ui2d.UiAtlasSprite = {
		x          = 72.0,
		y          = 140.0,
		w          = 32.0,
		h          = 32.0,
		region_x   = 16.0,
		region_y   = 16.0,
		region_w   = 32.0,
		region_h   = 32.0,
		angle_rad  = 1.57079632,
		pivot_x    = 0.5,
		pivot_y    = 0.5,
		scale_x    = 1.0,
		scale_y    = 1.0,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255),
		flags      = 0,
		_pad0      = 0
	}
	if ui2d.atlas_sprite(&b, &page, &sp_rot) ~= bt.OK then return 113 end

	// P12: FLIP_H mirrors the region in U
	local sp_flip: ui2d.UiAtlasSprite = {
		x          = 112.0,
		y          = 140.0,
		w          = 32.0,
		h          = 32.0,
		region_x   = 16.0,
		region_y   = 16.0,
		region_w   = 32.0,
		region_h   = 32.0,
		angle_rad  = 0.0,
		pivot_x    = 0.5,
		pivot_y    = 0.5,
		scale_x    = 1.0,
		scale_y    = 1.0,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255),
		flags      = ui2d.FLIP_H,
		_pad0      = 0
	}
	if ui2d.atlas_sprite(&b, &page, &sp_flip) ~= bt.OK then return 114 end

	// P13: Ordered atlas_batch of two overlapping sprites — order preserved, and the
	//      whole run opens exactly ONE sub-batch. A tex_r8 glyph is emitted first so the
	//      measurement cannot be satisfied by reusing the previous sub-batch.
	local gl2: ui2d.UiGlyph = {
		x           = 216.0,
		y           = 144.0,
		w           = 16.0,
		h           = 16.0,
		u0          = 0.0,
		v0          = 0.0,
		u1          = 1.0,
		v1          = 1.0,
		rgba        = ui2d.pack_rgba(255, 255, 255, 255),
		shadow_rgba = 0
	}
	if ui2d.bind_texture(&b, &tex_r8, 0, 1) ~= bt.OK then return 115 end
	if ui2d.glyph_r8(&b, &gl2) ~= bt.OK then return 116 end

	local run: [2]ui2d.UiAtlasSprite
	run[0] = {
		x          = 152.0,
		y          = 140.0,
		w          = 24.0,
		h          = 24.0,
		region_x   = 32.0,
		region_y   = 0.0,
		region_w   = 32.0,
		region_h   = 32.0,
		angle_rad  = 0.0,
		pivot_x    = 0.5,
		pivot_y    = 0.5,
		scale_x    = 1.0,
		scale_y    = 1.0,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255),
		flags      = 0,
		_pad0      = 0
	}
	run[1] = {
		x          = 160.0,
		y          = 148.0,
		w          = 24.0,
		h          = 24.0,
		region_x   = 0.0,
		region_y   = 0.0,
		region_w   = 32.0,
		region_h   = 32.0,
		angle_rad  = 0.0,
		pivot_x    = 0.5,
		pivot_y    = 0.5,
		scale_x    = 1.0,
		scale_y    = 1.0,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255),
		flags      = 0,
		_pad0      = 0
	}
	if ui2d.bind_texture(&b, &tex_chk, 0, 1) ~= bt.OK then return 117 end
	local bc_run = b.batch_count
	if ui2d.atlas_batch(&b, &page, &run[0], 2) ~= bt.OK then return 118 end
	if b.batch_count ~= bc_run + 1 then return 130 end

	// P14: sprite_batch coalesces into that same active sub-batch (0 new UiBatch) and
	//      preserves painter's order across overlapping sprites
	local plain: [2]ui2d.UiSprite
	plain[0] = {
		x         = 100.0,
		y         = 196.0,
		w         = 24.0,
		h         = 24.0,
		u0        = 0.5,
		v0        = 0.0,
		u1        = 1.0,
		v1        = 0.5,
		angle_rad = 0.0,
		pivot_x   = 0.5,
		pivot_y   = 0.5,
		rgba      = ui2d.pack_rgba(255, 255, 255, 255),
		flags     = 0,
		_pad0     = 0
	}
	plain[1] = {
		x         = 112.0,
		y         = 208.0,
		w         = 24.0,
		h         = 24.0,
		u0        = 0.0,
		v0        = 0.0,
		u1        = 0.5,
		v1        = 0.5,
		angle_rad = 0.0,
		pivot_x   = 0.5,
		pivot_y   = 0.5,
		rgba      = ui2d.pack_rgba(255, 255, 255, 255),
		flags     = 0,
		_pad0     = 0
	}
	local bc_plain = b.batch_count
	if ui2d.sprite_batch(&b, &plain[0], 2) ~= bt.OK then return 119 end
	if b.batch_count ~= bc_plain then return 131 end

	// P15: Ordered runs are atomic (reject without emitting) and rejoin the active
	//      sub-batch at the max_batches limit without opening a new slot.
	//      384B vb = 8 verts, 48B ib = 12 indices, 1 sub-batch slot.
	local vb_small: bt.Buffer
	local ib_small: bt.Buffer
	local ubo_small: bt.Buffer
	bf.slice_buffer(&slab, 208896, 384, &vb_small)
	bf.slice_buffer(&slab, 209280, 48, &ib_small)
	bf.slice_buffer(&slab, 209344, 256, &ubo_small)
	local sbatches: [1]ui2d.UiBatch
	local scfg: ui2d.Ui2dConfig = {
		dev         = &dev,
		pipe        = pipe,
		vb_buf      = vb_small,
		ib_buf      = ib_small,
		ubo_buf     = ubo_small,
		tex_tbl_buf = tex_tbl_buf,
		batches     = &sbatches[0],
		max_batches = 1,
		clear_bgra  = 0
	}
	local sb: ui2d.Ui2dBatcher
	if ui2d.init(&sb, &scfg) ~= bt.OK then return 120 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 121 end
	if ui2d.set_texture(&sb, 0x10000) ~= bt.OK then return 122 end
	if ui2d.atlas_batch(&sb, &page, &run[0], 1) ~= bt.OK then return 123 end
	// A different texture table would need a 2nd sub-batch slot -> atomic reject
	if ui2d.set_texture(&sb, 0x20000) ~= bt.OK then return 124 end
	if ui2d.atlas_batch(&sb, &page, &run[0], 1) ~= bt.ERR_OVERFLOW then return 125 end
	if sb.vert_count ~= 4 or sb.index_count ~= 6 or sb.batch_count ~= 1 then return 140 end
	// Rejoining the active sub-batch needs no slot, but 2 quads exceed the vertex cap
	if ui2d.set_texture(&sb, 0x10000) ~= bt.OK then return 126 end
	if ui2d.atlas_batch(&sb, &page, &run[0], 2) ~= bt.ERR_OVERFLOW then return 127 end
	if sb.vert_count ~= 4 or sb.index_count ~= 6 or sb.batch_count ~= 1 then return 141 end
	local shaded: ui2d.UiGlyph = { w = 8.0, h = 8.0, shadow_rgba = 255, ..0 }
	if ui2d.glyph_r8(&sb, &shaded) ~= bt.ERR_OVERFLOW or
	   ui2d.glyph_sdf(&sb, &shaded) ~= bt.ERR_OVERFLOW or
	   ui2d.glyph_msdf(&sb, &shaded) ~= bt.ERR_OVERFLOW then return 221 end
	if sb.vert_count ~= 4 or sb.index_count ~= 6 or sb.batch_count ~= 1 then return 222 end
	// One quad rejoins the existing sub-batch and fills vb/ib exactly (no new slot)
	run[1].region_w = 0.0
	if ui2d.atlas_batch(&sb, &page, &run[0], 2) ~= bt.OK then return 128 end
	if ui2d.sprite_batch(&sb, nil, 0) ~= bt.OK then return 146 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb.batch_count ~= 1 then return 142 end
	// Shared reserve_quad index pattern: 0,1,2, 0,2,3 then 4,5,6, 4,6,7
	local sidx = ib_small.cpu_va as *u32
	if sidx[0] ~= 0 or sidx[1] ~= 1 or sidx[2] ~= 2 or sidx[3] ~= 0 or sidx[4] ~= 2 or sidx[5] ~= 3 then return 143 end
	if sidx[6] ~= 4 or sidx[7] ~= 5 or sidx[8] ~= 6 or sidx[9] ~= 4 or sidx[10] ~= 6 or sidx[11] ~= 7 then return 144 end
	// Fully loaded: one more quad rejects without touching counts
	if ui2d.atlas_batch(&sb, &page, &run[0], 1) ~= bt.ERR_OVERFLOW then return 129 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb.batch_count ~= 1 then return 145 end

	// Mirrored bends with a duplicate point in the first join.
	local pl: [5]ui2d.UiPoint
	pl[0] = { x = 216.0, y = 52.0 }
	pl[1] = { x = 216.0, y = 108.0 }
	pl[2] = pl[1]
	pl[3] = { x = 248.0, y = 108.0 }
	pl[4] = { x = 248.0, y = 116.0 }
	local stroke: ui2d.UiPolyline = {
		points = &pl[0], count = 5, thickness = 8.0, rgba = 0xFFFFFFFF, ..0
	}
	local pl_vc = b.vert_count
	local pl_ic = b.index_count
	local pl_bc = b.batch_count
	if ui2d.polyline(&b, &stroke) ~= bt.OK then return 147 end
	if b.vert_count ~= pl_vc + 12 or b.index_count ~= pl_ic + 18 then return 148 end
	if b.batch_count ~= pl_bc then return 149 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 150 end
	if ui2d.polyline(&sb, &stroke) ~= bt.ERR_OVERFLOW then return 151 end
	if sb.vert_count ~= 0 or sb.index_count ~= 0 or sb.batch_count ~= 0 then return 152 end
	stroke.count = 4
	if ui2d.polyline(&sb, &stroke) ~= bt.OK then return 153 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 then return 154 end
	stroke.points = nil
	if ui2d.polyline(&sb, &stroke) ~= bt.ERR_INVALID then return 155 end

	local samples: [9]ui2d.UiPoint
	stroke.points = &pl[0]
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 195 end
	if ui2d.bezier(&sb, &stroke, &samples[0], 4) ~= bt.ERR_OVERFLOW or sb.vert_count ~= 0 then return 196 end
	if ui2d.bezier(&sb, &stroke, &samples[0], 3) ~= bt.OK then return 197 end
	if samples[1].x ~= 220.0 or samples[1].y ~= 101.0 or sb.vert_count ~= 8 then return 198 end
	// Aliased scratch == curve.points must snapshot control points before writing
	local alias_pts: [4]ui2d.UiPoint
	alias_pts[0] = pl[0]; alias_pts[1] = pl[1]; alias_pts[2] = pl[2]; alias_pts[3] = pl[3]
	local alias_curve: ui2d.UiPolyline = { points = &alias_pts[0], count = 4, thickness = 8.0, rgba = 0xFFFFFFFF, ..0 }
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 204 end
	if ui2d.bezier(&sb, &alias_curve, &alias_pts[0], 3) ~= bt.OK then return 205 end
	if alias_pts[1].x ~= 220.0 or alias_pts[1].y ~= 101.0 or sb.vert_count ~= 8 then return 206 end
	// samples == 2 emits a single straight chord segment (4 verts, 6 indices)
	stroke.count = 3
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 207 end
	if ui2d.bezier(&sb, &stroke, &samples[0], 2) ~= bt.OK then return 208 end
	if sb.vert_count ~= 4 or sb.index_count ~= 6 then return 209 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 199 end
	if ui2d.bezier(&sb, &stroke, &samples[0], 3) ~= bt.OK then return 200 end
	if samples[1].y ~= 94.0 or samples[2].y ~= 108.0 or sb.index_count ~= 12 then return 201 end
	// Bezier error surface & zero-thickness no-op
	local zero_f: f32 = 0.0
	local nan_f: f32 = zero_f / zero_f
	local inf_f: f32 = 1.0 / zero_f
	if ui2d.bezier(nil, &stroke, &samples[0], 3) ~= bt.ERR_INVALID then return 210 end
	if ui2d.bezier(&sb, nil, &samples[0], 3) ~= bt.ERR_INVALID then return 211 end
	if ui2d.bezier(&sb, &stroke, nil, 3) ~= bt.ERR_INVALID then return 212 end
	if ui2d.bezier(&sb, &stroke, &samples[0], 1) ~= bt.ERR_INVALID then return 213 end
	local bad_bz = stroke
	bad_bz.count = 2
	if ui2d.bezier(&sb, &bad_bz, &samples[0], 3) ~= bt.ERR_INVALID then return 214 end
	bad_bz.count = 5
	if ui2d.bezier(&sb, &bad_bz, &samples[0], 3) ~= bt.ERR_INVALID then return 215 end
	bad_bz = stroke
	bad_bz.thickness = nan_f
	if ui2d.bezier(&sb, &bad_bz, &samples[0], 3) ~= bt.ERR_INVALID then return 216 end
	local bad_pts: [3]ui2d.UiPoint
	bad_pts[0] = { x = 0.0, y = 0.0 }
	bad_pts[1] = { x = nan_f, y = 1.0 }
	bad_pts[2] = { x = 2.0, y = 0.0 }
	bad_bz = stroke
	bad_bz.points = &bad_pts[0]
	if ui2d.bezier(&sb, &bad_bz, &samples[0], 3) ~= bt.ERR_INVALID then return 217 end
	bad_bz = stroke
	bad_bz.thickness = 0.0
	if ui2d.bezier(&sb, &bad_bz, &samples[0], 3) ~= bt.OK or sb.vert_count ~= 8 then return 218 end

	// Live rendered quadratic (Cyan arch in [16..88, 235..252]) & cubic (Yellow S-curve in [176..248, 236..252])
	local q_pts: [3]ui2d.UiPoint
	q_pts[0] = { x = 16.0, y = 250.0 }
	q_pts[1] = { x = 52.0, y = 224.0 }
	q_pts[2] = { x = 88.0, y = 250.0 }
	local q_curve: ui2d.UiPolyline = {
		points = &q_pts[0], count = 3, thickness = 4.0, rgba = ui2d.pack_rgba(0, 255, 255, 255), ..0
	}
	local bz_vc = b.vert_count
	local bz_ic = b.index_count
	local bz_bc = b.batch_count
	if ui2d.bezier(&b, &q_curve, &samples[0], 9) ~= bt.OK then return 219 end
	if b.vert_count ~= bz_vc + 32 or b.index_count ~= bz_ic + 48 or b.batch_count ~= bz_bc then return 220 end

	local c_pts: [4]ui2d.UiPoint
	c_pts[0] = { x = 176.0, y = 244.0 }
	c_pts[1] = { x = 196.0, y = 224.0 }
	c_pts[2] = { x = 228.0, y = 264.0 }
	c_pts[3] = { x = 248.0, y = 244.0 }
	local c_curve: ui2d.UiPolyline = {
		points = &c_pts[0], count = 4, thickness = 4.0, rgba = ui2d.pack_rgba(255, 255, 0, 255), ..0
	}
	if ui2d.bezier(&b, &c_curve, &samples[0], 9) ~= bt.OK then return 221 end
	if b.vert_count ~= bz_vc + 64 or b.index_count ~= bz_ic + 96 or b.batch_count ~= bz_bc then return 222 end

	// ---- Dashed Polyline Strokes with Phase (Live + Atomic Capacity + Nonprogress + Error Surface) ----
	// Live 1: Horizontal dashed line y=60, x=16..96 (len 80), pattern [16, 12], phase=6 ->
	//   dashes [16..26], [38..54], [66..82], [94..96] (4 quads, Magenta).
	local dh_pts: [2]ui2d.UiPoint
	dh_pts[0] = { x = 16.0, y = 60.0 }
	dh_pts[1] = { x = 96.0, y = 60.0 }
	local dh_pat: [2]f32
	dh_pat[0] = 16.0
	dh_pat[1] = 12.0
	local dh_desc: ui2d.UiDashedPolyline = {
		points = &dh_pts[0], dashes = &dh_pat[0], count = 2, dash_count = 2,
		thickness = 4.0, phase = 6.0, rgba = ui2d.pack_rgba(255, 0, 255, 255), _pad0 = 0
	}
	local dp_vc = b.vert_count
	local dp_ic = b.index_count
	local dp_bc = b.batch_count
	if ui2d.dashed_polyline(&b, &dh_desc) ~= bt.OK then return 244 end
	if b.vert_count ~= dp_vc + 16 or b.index_count ~= dp_ic + 24 or b.batch_count ~= dp_bc then return 245 end

	// Live 2: Bent polyline with negative phase (-4 wraps to 24 on cycle 28 -> 4px leading gap),
	//   pattern [20, 8], crossing the 90-degree corner (136,56) with a shared miter join (2 quads, Lime).
	local db_pts: [4]ui2d.UiPoint
	db_pts[0] = { x = 116.0, y = 56.0 }
	db_pts[1] = { x = 136.0, y = 56.0 }
	db_pts[2] = db_pts[1] // duplicate vertex must preserve dash phase & miter join
	db_pts[3] = { x = 136.0, y = 68.0 }
	local db_pat: [2]f32
	db_pat[0] = 20.0
	db_pat[1] = 8.0
	local db_desc: ui2d.UiDashedPolyline = {
		points = &db_pts[0], dashes = &db_pat[0], count = 4, dash_count = 2,
		thickness = 4.0, phase = -4.0, rgba = ui2d.pack_rgba(0, 255, 0, 255), _pad0 = 0
	}
	if ui2d.dashed_polyline(&b, &db_desc) ~= bt.OK then return 246 end
	if b.vert_count ~= dp_vc + 24 or b.index_count ~= dp_ic + 36 or b.batch_count ~= dp_bc then return 247 end

	// Atomic capacity & full-batcher behavior on `sb` (capacity = 2 quads = 8 verts, 12 indices)
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 248 end
	if ui2d.dashed_polyline(&sb, &dh_desc) ~= bt.ERR_OVERFLOW then return 248 end
	if sb.vert_count ~= 0 or sb.index_count ~= 0 or sb.batch_count ~= 0 then return 248 end
	if ui2d.dashed_polyline(&sb, &db_desc) ~= bt.OK then return 249 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb.batch_count ~= 1 then return 249 end
	// Full batcher: a segment lying completely inside a gap emits 0 quads and succeeds
	local gap_pts: [2]ui2d.UiPoint
	gap_pts[0] = { x = 0.0, y = 0.0 }
	gap_pts[1] = { x = 4.0, y = 0.0 }
	local gap_desc: ui2d.UiDashedPolyline = {
		points = &gap_pts[0], dashes = &dh_pat[0], count = 2, dash_count = 2,
		thickness = 4.0, phase = 16.0, rgba = 0xFFFFFFFF, _pad0 = 0
	}
	if ui2d.dashed_polyline(&sb, &gap_desc) ~= bt.OK or sb.vert_count ~= 8 then return 250 end
	// Full batcher: 1-quad dash rejects atomically
	gap_desc.phase = 0.0
	if ui2d.dashed_polyline(&sb, &gap_desc) ~= bt.ERR_OVERFLOW or sb.vert_count ~= 8 then return 250 end

	// Odd dash_count doubling rule, zero-length entries, and solid/empty degenerate patterns
	local odd_pts: [2]ui2d.UiPoint
	odd_pts[0] = { x = 0.0, y = 0.0 }
	odd_pts[1] = { x = 30.0, y = 0.0 }
	local odd_pat: [1]f32
	odd_pat[0] = 10.0
	local odd_desc: ui2d.UiDashedPolyline = {
		points = &odd_pts[0], dashes = &odd_pat[0], count = 2, dash_count = 1,
		thickness = 4.0, phase = 0.0, rgba = 0xFFFFFFFF, _pad0 = 0
	}
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 251 end
	if ui2d.dashed_polyline(&sb, &odd_desc) ~= bt.OK or sb.vert_count ~= 8 then return 251 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 251 end
	odd_desc.phase = 10.0
	if ui2d.dashed_polyline(&sb, &odd_desc) ~= bt.OK or sb.vert_count ~= 4 then return 251 end

	// Zero-length pattern entries: all-gap -> 0 quads, all-dash -> solid 1 quad, 0-gap coalesces dashes
	local zp_gap: [2]f32
	zp_gap[0] = 0.0; zp_gap[1] = 10.0
	local zp_solid: [2]f32
	zp_solid[0] = 10.0; zp_solid[1] = 0.0
	local zp_coal: [4]f32
	zp_coal[0] = 5.0; zp_coal[1] = 0.0; zp_coal[2] = 5.0; zp_coal[3] = 10.0
	local z_desc = odd_desc
	z_desc.points = &gap_pts[0]
	gap_pts[1] = { x = 20.0, y = 0.0 }
	z_desc.phase = 0.0
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 252 end
	z_desc.dashes = &zp_gap[0]; z_desc.dash_count = 2
	if ui2d.dashed_polyline(&sb, &z_desc) ~= bt.OK or sb.vert_count ~= 0 then return 252 end
	z_desc.dashes = &zp_solid[0]; z_desc.dash_count = 2
	if ui2d.dashed_polyline(&sb, &z_desc) ~= bt.OK or sb.vert_count ~= 4 then return 252 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 252 end
	z_desc.dashes = &zp_coal[0]; z_desc.dash_count = 4
	if ui2d.dashed_polyline(&sb, &z_desc) ~= bt.OK or sb.vert_count ~= 4 then return 252 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 252 end
	z_desc.dashes = nil; z_desc.dash_count = 0
	if ui2d.dashed_polyline(&sb, &z_desc) ~= bt.OK or sb.vert_count ~= 4 then return 252 end

	// Nonprogress & extreme input guards: huge +/- phase, huge segment / tiny dash, sub-ULP gap
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 253 end
	local ext_desc = z_desc
	ext_desc.dashes = &dh_pat[0]; ext_desc.dash_count = 2; ext_desc.phase = 1.0e20
	if ui2d.dashed_polyline(&sb, &ext_desc) ~= bt.OK or sb.vert_count ~= 4 then return 253 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 253 end
	ext_desc.phase = -1.0e20
	if ui2d.dashed_polyline(&sb, &ext_desc) ~= bt.OK or sb.vert_count ~= 4 then return 253 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 253 end
	local huge_pts: [2]ui2d.UiPoint
	huge_pts[0] = { x = 0.0, y = 0.0 }
	huge_pts[1] = { x = 1.0e8, y = 0.0 }
	local tiny_pat: [2]f32
	tiny_pat[0] = 0.001; tiny_pat[1] = 0.001
	ext_desc.points = &huge_pts[0]; ext_desc.dashes = &tiny_pat[0]; ext_desc.phase = 0.0
	if ui2d.dashed_polyline(&sb, &ext_desc) ~= bt.ERR_OVERFLOW or sb.vert_count ~= 0 then return 253 end
	local subulp_pat: [2]f32
	subulp_pat[0] = 10.0; subulp_pat[1] = 1.0e-30
	ext_desc.points = &gap_pts[0]; ext_desc.dashes = &subulp_pat[0]
	if ui2d.dashed_polyline(&sb, &ext_desc) ~= bt.OK or sb.vert_count ~= 8 then return 253 end

	local dash_vs = sb.vb_buf.cpu_va as *ui2d.UiVertex
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 201 end
	subulp_pat[0] = 16.0; subulp_pat[1] = 1.0e20
	ext_desc.phase = -4.0
	if ui2d.dashed_polyline(&sb, &ext_desc) ~= bt.OK or sb.vert_count ~= 4 or dash_vs[0].sx ~= 4.0 then return 202 end
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 203 end
	db_pat[0] = 21.0; db_pat[1] = 20.0
	db_desc.phase = 0.0; db_desc.thickness = 8.0
	if ui2d.dashed_polyline(&sb, &db_desc) ~= bt.OK or sb.vert_count ~= 8 then return 204 end
	if dash_vs[7].sy >= dash_vs[6].sy or dash_vs[7].sy ~= dash_vs[2].sy then return 205 end

	// Error surface: nil, negative/NaN/Inf/all-zero dashes, NaN/Inf phase/thickness/points, no-op thickness/count
	if ui2d.dashed_polyline(nil, &dh_desc) ~= bt.ERR_INVALID then return 254 end
	if ui2d.dashed_polyline(&sb, nil) ~= bt.ERR_INVALID then return 254 end
	local bad_dp = dh_desc
	bad_dp.dashes = nil
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_dp = dh_desc; bad_dp.points = nil
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	local bad_pat: [2]f32
	bad_pat[0] = -1.0; bad_pat[1] = 4.0
	bad_dp = dh_desc; bad_dp.dashes = &bad_pat[0]
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_pat[0] = nan_f; bad_pat[1] = 4.0
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_pat[0] = inf_f; bad_pat[1] = 4.0
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_pat[0] = 0.0; bad_pat[1] = 0.0
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_dp = dh_desc; bad_dp.phase = nan_f
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_dp = dh_desc; bad_dp.phase = inf_f
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_dp = dh_desc; bad_dp.thickness = nan_f
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_dp = dh_desc; bad_dp.points = &bad_pts[0]
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.ERR_INVALID then return 254 end
	bad_dp = dh_desc; bad_dp.thickness = 0.0
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.OK or sb.vert_count ~= 8 then return 254 end
	bad_dp = dh_desc; bad_dp.count = 1
	if ui2d.dashed_polyline(&sb, &bad_dp) ~= bt.OK or sb.vert_count ~= 8 then return 254 end

	// ---- P16..P20: Viewport-Culled Atlas Tilemaps ----
	// An 8x8 cell grid at [104..136, 236..252] over a RED backing: a culled cell is provably
	// unemitted because the red survives, and culled/empty cells consume no quad capacity.
	if ui2d.bind_texture(&b, &tex_chk, 0, 1) ~= bt.OK then return 160 end
	if ui2d.rect(&b, 104.0, 236.0, 32.0, 16.0, ui2d.pack_rgba(255, 0, 0, 255)) ~= bt.OK then return 161 end

	local tiles: [6]ui2d.UiAtlasTile
	tiles[0] = { region_x = 0.0,  region_y = 0.0, region_w = 32.0, region_h = 32.0, flags = 0, _pad0 = 0 }
	tiles[1] = { region_x = 32.0, region_y = 0.0, region_w = 32.0, region_h = 32.0, flags = 0, _pad0 = 0 }
	tiles[2] = { region_x = 0.0,  region_y = 0.0, region_w = 64.0, region_h = 64.0, flags = 0, _pad0 = 0 }
	tiles[3] = { region_x = 0.0,  region_y = 0.0, region_w = 64.0, region_h = 64.0, flags = ui2d.FLIP_H, _pad0 = 0 }
	tiles[4] = { region_x = 0.0,  region_y = 0.0, region_w = 0.0,  region_h = 0.0,  flags = 0, _pad0 = 0 }
	tiles[5] = { region_x = 0.0,  region_y = 0.0, region_w = 64.0, region_h = 64.0, flags = ui2d.FLIP_V, _pad0 = 0 }

	// 4x2 grid, row-major: row0 = 0,1,2,3 (Magenta, Green, checker, FLIP_H checker);
	// row1 = TILE_NONE, zero-area region, out-of-range id 9, FLIP_H checker.
	local mi: [8]u32
	mi[0] = 0
	mi[1] = 1
	mi[2] = 2
	mi[3] = 3
	mi[4] = ui2d.TILE_NONE
	mi[5] = 4
	mi[6] = 9
	mi[7] = 3

	// P16: unaligned viewport [110..124, 234..244] — cells (0,0),(1,0),(2,0) intersect, col3 is
	// right of the view and row1 only touches its bottom edge at y=244 (zero overlap) -> 3 cells.
	local tm_cull: ui2d.UiTilemap = {
		origin_x   = 104.0,
		origin_y   = 236.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 110.0,
		view_y     = 234.0,
		view_w     = 14.0,
		view_h     = 10.0,
		indices    = &mi[0],
		tiles      = &tiles[0],
		cols       = 4,
		rows       = 2,
		tile_count = 5,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255)
	}
	local tm_vc = b.vert_count
	local tm_ic = b.index_count
	local tm_bc = b.batch_count
	if ui2d.tilemap(&b, &page, &tm_cull) ~= bt.OK then return 162 end
	if b.vert_count ~= tm_vc + 12 or b.index_count ~= tm_ic + 18 then return 163 end
	if b.batch_count ~= tm_bc then return 164 end

	// P17: col3 only (both rows) -> 2 FLIP_H checker cells
	local tm_flip: ui2d.UiTilemap = {
		origin_x   = 104.0,
		origin_y   = 236.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 128.0,
		view_y     = 236.0,
		view_w     = 8.0,
		view_h     = 16.0,
		indices    = &mi[0],
		tiles      = &tiles[0],
		cols       = 4,
		rows       = 2,
		tile_count = 5,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255)
	}
	if ui2d.tilemap(&b, &page, &tm_flip) ~= bt.OK then return 165 end
	if b.vert_count ~= tm_vc + 20 or b.batch_count ~= tm_bc then return 166 end

	// P18: row1 only — TILE_NONE, a zero-area tile and an out-of-range id emit nothing, so only
	// the last cell (col3) draws (4 verts, 6 indices)
	local tm_empty: ui2d.UiTilemap = {
		origin_x   = 104.0,
		origin_y   = 236.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 104.0,
		view_y     = 244.0,
		view_w     = 32.0,
		view_h     = 8.0,
		indices    = &mi[0],
		tiles      = &tiles[0],
		cols       = 4,
		rows       = 2,
		tile_count = 5,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255)
	}
	if ui2d.tilemap(&b, &page, &tm_empty) ~= bt.OK then return 167 end
	if b.vert_count ~= tm_vc + 24 or b.index_count ~= tm_ic + 36 then return 168 end
	if b.batch_count ~= tm_bc then return 169 end

	// P19: painter order across overlapping tilemap calls — map A (2x1 Green cells) then map B
	// (1x1 checker cell at (148,240)) so B covers the overlap and A stays visible around it
	local ma_i: [2]u32
	ma_i[0] = 1
	ma_i[1] = 1
	local mb_i: [1]u32
	mb_i[0] = 2
	local tm_a: ui2d.UiTilemap = {
		origin_x   = 144.0,
		origin_y   = 236.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 144.0,
		view_y     = 236.0,
		view_w     = 16.0,
		view_h     = 8.0,
		indices    = &ma_i[0],
		tiles      = &tiles[0],
		cols       = 2,
		rows       = 1,
		tile_count = 5,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255)
	}
	local tm_b: ui2d.UiTilemap = {
		origin_x   = 148.0,
		origin_y   = 240.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 148.0,
		view_y     = 240.0,
		view_w     = 8.0,
		view_h     = 8.0,
		indices    = &mb_i[0],
		tiles      = &tiles[0],
		cols       = 1,
		rows       = 1,
		tile_count = 5,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255)
	}
	if ui2d.tilemap(&b, &page, &tm_a) ~= bt.OK then return 170 end
	if ui2d.tilemap(&b, &page, &tm_b) ~= bt.OK then return 171 end
	if b.vert_count ~= tm_vc + 36 or b.index_count ~= tm_ic + 54 then return 172 end
	if b.batch_count ~= tm_bc then return 173 end

	// FLIP_V + Yellow tint cell at [162..170, 236..244]: TL/BR Green, TR/BL Red (Magenta * Yellow)
	local mc_i: [1]u32
	mc_i[0] = 5
	local tm_fv: ui2d.UiTilemap = {
		origin_x   = 162.0,
		origin_y   = 236.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 162.0,
		view_y     = 236.0,
		view_w     = 8.0,
		view_h     = 8.0,
		indices    = &mc_i[0],
		tiles      = &tiles[0],
		cols       = 1,
		rows       = 1,
		tile_count = 6,
		rgba       = ui2d.pack_rgba(255, 255, 0, 255)
	}
	if ui2d.tilemap(&b, &page, &tm_fv) ~= bt.OK then return 223 end
	if b.vert_count ~= tm_vc + 40 or b.index_count ~= tm_ic + 60 or b.batch_count ~= tm_bc then return 224 end

	// ---- P20: Tilemap atomic reservation, actual grid bounds & error surface (384B vb = 8 verts, 1 slot) ----
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 174 end
	if ui2d.set_texture(&sb, 0x10000) ~= bt.OK then return 175 end
	// Two visible cells fill vb/ib exactly (8 verts, 12 indices) in the existing sub-batch
	if ui2d.tilemap(&sb, &page, &tm_a) ~= bt.OK then return 176 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb.batch_count ~= 1 then return 177 end
	// A fully culled map needs no capacity: OK even on a full batcher
	local tm_far: ui2d.UiTilemap = {
		origin_x   = 1000.0,
		origin_y   = 1000.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 0.0,
		view_y     = 0.0,
		view_w     = 8.0,
		view_h     = 8.0,
		indices    = &ma_i[0],
		tiles      = &tiles[0],
		cols       = 2,
		rows       = 1,
		tile_count = 5,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255)
	}
	if ui2d.tilemap(&sb, &page, &tm_far) ~= bt.OK then return 178 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb.batch_count ~= 1 then return 179 end
	// A viewport covering only empty cells (TILE_NONE, zero-area, OOB id) needs no capacity on a full batcher
	local tm_only_empty = tm_empty
	tm_only_empty.view_w = 24.0
	if ui2d.tilemap(&sb, &page, &tm_only_empty) ~= bt.OK then return 225 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb.batch_count ~= 1 then return 226 end
	// One visible cell on a full batcher rejects atomically without emitting
	if ui2d.tilemap(&sb, &page, &tm_b) ~= bt.ERR_OVERFLOW then return 180 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb.batch_count ~= 1 then return 181 end
	// Actual grid bounds without arbitrary coordinate/dimension cutoffs:
	// 1) Huge virtual grid (100M cols) culled outside left/right bounds never dereferences indices
	local tm_huge: ui2d.UiTilemap = tm_b
	tm_huge.cols = 100000000
	tm_huge.rows = 1
	tm_huge.origin_x = 0.0
	tm_huge.view_x = -16.0
	tm_huge.view_w = 8.0
	if ui2d.tilemap(&sb, &page, &tm_huge) ~= bt.OK then return 227 end
	tm_huge.view_x = 1.0e12
	if ui2d.tilemap(&sb, &page, &tm_huge) ~= bt.OK then return 228 end
	// 2) Large offset (> 2^24) culls against the exact quad writer edges and emits cells 2..4
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 229 end
	if ui2d.set_texture(&sb, 0x10000) ~= bt.OK then return 230 end
	local tm_large: ui2d.UiTilemap = {
		origin_x   = 33554432.0,
		origin_y   = 0.0,
		tile_w     = 8.0,
		tile_h     = 8.0,
		view_x     = 33554448.0,
		view_y     = 0.0,
		view_w     = 16.0,
		view_h     = 8.0,
		indices    = &mi[0],
		tiles      = &tiles[0],
		cols       = 4,
		rows       = 1,
		tile_count = 5,
		rgba       = ui2d.pack_rgba(255, 255, 255, 255)
	}
	if ui2d.tilemap(&sb, &page, &tm_large) ~= bt.OK then return 231 end
	local sb_vs = vb_small.cpu_va as *ui2d.UiVertex
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb_vs[0].sx ~= 33554448.0 or sb_vs[4].sx ~= 33554456.0 then return 232 end
	// 3) Negative origin culls cleanly to cells 1..3 of row0
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 233 end
	if ui2d.set_texture(&sb, 0x10000) ~= bt.OK then return 234 end
	local tm_neg = tm_large
	tm_neg.origin_x = -24.0
	tm_neg.view_x = -10.0
	tm_neg.view_w = 10.0
	if ui2d.tilemap(&sb, &page, &tm_neg) ~= bt.OK then return 235 end
	if sb.vert_count ~= 8 or sb.index_count ~= 12 or sb_vs[0].sx ~= -16.0 or sb_vs[4].sx ~= -8.0 then return 236 end
	// Another texture table would need a 2nd sub-batch slot: atomic reject, counts untouched
	if ui2d.begin(&sb, 256, 256) ~= bt.OK then return 182 end
	if ui2d.set_texture(&sb, 0x10000) ~= bt.OK then return 183 end
	if ui2d.tilemap(&sb, &page, &tm_b) ~= bt.OK then return 184 end
	if ui2d.set_texture(&sb, 0x20000) ~= bt.OK then return 185 end
	if ui2d.tilemap(&sb, &page, &tm_b) ~= bt.ERR_OVERFLOW then return 186 end
	if sb.vert_count ~= 4 or sb.index_count ~= 6 or sb.batch_count ~= 1 then return 187 end
	// Error surface: nil/zero/non-finite inputs reject, empty grid/viewport is a pure no-op
	if ui2d.tilemap(&sb, nil, &tm_b) ~= bt.ERR_INVALID then return 188 end
	if ui2d.tilemap(&sb, &page, nil) ~= bt.ERR_INVALID then return 189 end
	if ui2d.tilemap(nil, &page, &tm_b) ~= bt.ERR_INVALID then return 190 end
	local page_zero: ui2d.UiAtlasPage = { width = 0.0, height = 64.0, inset = 0.0, _pad0 = 0 }
	if ui2d.tilemap(&sb, &page_zero, &tm_b) ~= bt.ERR_INVALID then return 191 end
	local page_inf: ui2d.UiAtlasPage = { width = inf_f, height = 64.0, inset = 0.0, _pad0 = 0 }
	if ui2d.tilemap(&sb, &page_inf, &tm_b) ~= bt.ERR_INVALID then return 237 end
	local tm_bad: ui2d.UiTilemap = tm_b
	tm_bad.tile_w = 0.0
	if ui2d.tilemap(&sb, &page, &tm_bad) ~= bt.ERR_INVALID then return 192 end
	tm_bad = tm_b
	tm_bad.tile_w = inf_f
	if ui2d.tilemap(&sb, &page, &tm_bad) ~= bt.ERR_INVALID then return 238 end
	tm_bad = tm_b
	tm_bad.origin_x = nan_f
	if ui2d.tilemap(&sb, &page, &tm_bad) ~= bt.ERR_INVALID then return 239 end
	tm_bad = tm_b
	tm_bad.view_w = nan_f
	if ui2d.tilemap(&sb, &page, &tm_bad) ~= bt.ERR_INVALID then return 240 end
	// Oversized cols * rows * sizeof(u32) overflow tested on `&b` (which has spare capacity!)
	local ovf_vc = b.vert_count
	tm_bad = tm_b
	tm_bad.cols = 0xffffffff
	tm_bad.rows = 0xffffffff
	if ui2d.tilemap(&b, &page, &tm_bad) ~= bt.ERR_OVERFLOW or b.vert_count ~= ovf_vc then return 202 end
	tm_bad.cols = 0x80000000
	tm_bad.rows = 0x80000000
	if ui2d.tilemap(&b, &page, &tm_bad) ~= bt.ERR_OVERFLOW or b.vert_count ~= ovf_vc then return 241 end
	local tm_noview: ui2d.UiTilemap = tm_b
	tm_noview.view_w = 0.0
	if ui2d.tilemap(&sb, &page, &tm_noview) ~= bt.OK then return 193 end
	local tm_empty_grid: ui2d.UiTilemap = tm_b
	tm_empty_grid.cols = 0
	tm_empty_grid.indices = nil
	tm_empty_grid.tiles = nil
	if ui2d.tilemap(&sb, &page, &tm_empty_grid) ~= bt.OK then return 242 end
	// NaN tile region is treated as empty and emits nothing
	local nan_tile: ui2d.UiAtlasTile = { region_x = 0.0, region_y = 0.0, region_w = nan_f, region_h = 32.0, flags = 0, _pad0 = 0 }
	local nan_idx: [1]u32
	nan_idx[0] = 0
	local tm_nan_tile = tm_b
	tm_nan_tile.indices = &nan_idx[0]
	tm_nan_tile.tiles = &nan_tile
	tm_nan_tile.tile_count = 1
	if ui2d.tilemap(&b, &page, &tm_nan_tile) ~= bt.OK or b.vert_count ~= ovf_vc then return 243 end
	local tm_noidx: ui2d.UiTilemap = tm_b
	tm_noidx.indices = nil
	if ui2d.tilemap(&sb, &page, &tm_noidx) ~= bt.ERR_INVALID then return 194 end
	if sb.vert_count ~= 4 or sb.index_count ~= 6 or sb.batch_count ~= 1 then return 203 end

	// ---- Single Command Buffer: Pass 1 (3D Clear) -> Barrier -> Pass 2 (ui2d.flush Load.KEEP, 0 CPU touch!) ----
	local cmd: bt.Cmd
	local fence: bt.Fence
	if bf.begin(&dev, &cmd, &ib_cmd) ~= bt.OK then return 36 end

	local pass1: bt.Pass = {
		color_count = 1,
		depth_load  = bt.LOAD_DISCARD,
		depth_store = bt.STORE_DISCARD,
		vp          = { x = 0, y = 0, w = 256, h = 256 },
		..0
	}
	pass1.color[0].tex     = rt.handle
	pass1.color[0].load    = bt.LOAD_CLEAR
	pass1.color[0].store   = bt.STORE_KEEP
	pass1.color[0].clear_r = 0.0
	pass1.color[0].clear_g = 0.125
	pass1.color[0].clear_b = 0.25
	pass1.color[0].clear_a = 1.0

	if bf.begin_pass(&cmd, &pass1) ~= bt.OK then return 37 end
	if bf.viewport(&cmd, &pass1.vp) ~= bt.OK then return 37 end
	if bf.constants(&cmd, 3, ubo_buf.gpu_va as *const u8, 256) ~= bt.OK then return 37 end
	local bg_dr: bt.Draw = {
		pipeline  = pipe,
		vb_va     = bg_vb_buf.gpu_va,
		idx_type  = bt.IDX_NONE,
		count     = 3,
		instances = 1,
		vb_stride = ui2d.VERTEX_STRIDE,
		..0
	}
	if bf.draw(&cmd, &bg_dr) ~= bt.OK then return 37 end
	if bf.end_pass(&cmd) ~= bt.OK then return 38 end
	if bf.barrier(&cmd, bt.BARRIER_GFX) ~= bt.OK then return 39 end

	local rt_h = ui2d.pack_handle(rt.handle.id, rt.handle.gen)
	if ui2d.flush(&b, &cmd, rt_h, 0) ~= bt.OK then return 40 end

	if bf.barrier(&cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 41 end
	if bf.finish(&cmd) ~= bt.OK then return 42 end
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 43 end
	if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 44 end

	// ---- Exact Pixel Verification on EVERY Primitive ----
	local fb = rt.cpu_va
	local pitch = rt.pitch
	local err: i32 = 0

	// 0. Untouched 3D background at (4, 4) & Pass 1 3D teal triangle preserved across Load.KEEP at (210, 210)
	if is_bg(px_at(fb, pitch, 4, 4)) == 0 then err = 50 end
	if err == 0 and is_rgb(px_at(fb, pitch, 210, 210), 0, 128, 128, 8) == 0 then err = 49 end

	// 1. Solid rect: center (36, 32) = Red; outside (12, 32) = BG
	if err == 0 and is_rgb(px_at(fb, pitch, 36, 32), 255, 0, 0, 5) == 0 then err = 51 end
	if err == 0 and is_bg(px_at(fb, pitch, 12, 32)) == 0 then err = 52 end

	// 2. 4-corner rect_grad: TL=Red, TR=Green, BR=Blue, BL=Yellow, Center=Blended (~128, 128, 64)
	if err == 0 and is_rgb(px_at(fb, pitch, 66, 18), 240, 20, 5, 45) == 0 then err = 53 end
	if err == 0 and is_rgb(px_at(fb, pitch, 109, 18), 15, 235, 20, 45) == 0 then err = 54 end
	if err == 0 and is_rgb(px_at(fb, pitch, 109, 45), 20, 20, 235, 45) == 0 then err = 55 end
	if err == 0 and is_rgb(px_at(fb, pitch, 66, 45), 240, 235, 10, 45) == 0 then err = 56 end
	if err == 0 and is_rgb(px_at(fb, pitch, 88, 32), 128, 0, 128, 20) == 0 then err = 57 end

	// 3. rect_outline: top border (148, 18) = Yellow, left border (130, 32) = Yellow, hollow interior (148, 32) = BG
	if err == 0 and is_rgb(px_at(fb, pitch, 148, 18), 255, 255, 0, 5) == 0 then err = 58 end
	if err == 0 and is_rgb(px_at(fb, pitch, 130, 32), 255, 255, 0, 5) == 0 then err = 59 end
	if err == 0 and is_bg(px_at(fb, pitch, 148, 32)) == 0 then err = 60 end

	// 4. rect_rounded: center (208, 32) = Cyan, cut-off top-left corner (185, 17) = BG
	if err == 0 and is_rgb(px_at(fb, pitch, 208, 32), 0, 255, 255, 5) == 0 then err = 61 end
	if err == 0 and is_bg(px_at(fb, pitch, 185, 17)) == 0 then err = 62 end

	// 5. Textured sprite (64x64 BGRA8 checkerboard): TL=Magenta, TR=Green, BL=Green, BR=Magenta
	if err == 0 and is_rgb(px_at(fb, pitch, 32, 88), 255, 0, 255, 5) == 0 then err = 63 end
	if err == 0 and is_rgb(px_at(fb, pitch, 64, 88), 0, 255, 0, 5) == 0 then err = 64 end
	if err == 0 and is_rgb(px_at(fb, pitch, 32, 120), 0, 255, 0, 5) == 0 then err = 65 end
	if err == 0 and is_rgb(px_at(fb, pitch, 64, 120), 255, 0, 255, 5) == 0 then err = 66 end

	// 6. R8 glyph_r8 + 1px drop shadow:
	//    fg (107, 87) = White; 1px shadow right/bottom (112, 88) & (108, 92) = Black; transparent border (101, 81) = BG
	if err == 0 and is_rgb(px_at(fb, pitch, 107, 87), 255, 255, 255, 5) == 0 then err = 67 end
	if err == 0 and is_rgb(px_at(fb, pitch, 112, 88), 0, 0, 0, 5) == 0 then err = 68 end
	if err == 0 and is_rgb(px_at(fb, pitch, 108, 92), 0, 0, 0, 5) == 0 then err = 69 end
	if err == 0 and is_bg(px_at(fb, pitch, 101, 81)) == 0 then err = 70 end

	// 7. Nested push_scissor/pop_scissor: inside (184, 104) = Orange; outside nested (150, 80) & (220, 125) = BG
	if err == 0 and is_rgb(px_at(fb, pitch, 184, 104), 255, 128, 0, 8) == 0 then err = 71 end
	if err == 0 and is_bg(px_at(fb, pitch, 150, 80)) == 0 then err = 72 end
	if err == 0 and is_bg(px_at(fb, pitch, 220, 125)) == 0 then err = 73 end

	// 8. Rotated circularly-masked textured disc: center (64, 200) = Magenta; outside corners (36, 172) & (92, 228) = BG
	if err == 0 and is_rgb(px_at(fb, pitch, 64, 200), 255, 0, 255, 5) == 0 then err = 74 end
	if err == 0 and is_bg(px_at(fb, pitch, 36, 172)) == 0 then err = 75 end
	if err == 0 and is_bg(px_at(fb, pitch, 92, 228)) == 0 then err = 76 end

	// 9. Scaled atlas sprite: 2x about the pivot fills [12..28, 140..156] with Magenta;
	//    (14,142) lies outside the unscaled 8x8 rect, (20,160) below the scaled rect
	if err == 0 and is_rgb(px_at(fb, pitch, 14, 142), 255, 0, 255, 5) == 0 then err = 77 end
	if err == 0 and is_rgb(px_at(fb, pitch, 20, 148), 255, 0, 255, 5) == 0 then err = 78 end
	if err == 0 and is_bg(px_at(fb, pitch, 20, 160)) == 0 then err = 79 end

	// 10. page inset=16 collapses every sample onto texel (32,32) = Magenta, so the box
	//     corners that are Green at inset 0 become Magenta
	if err == 0 and is_rgb(px_at(fb, pitch, 56, 148), 255, 0, 255, 5) == 0 then err = 80 end
	if err == 0 and is_rgb(px_at(fb, pitch, 40, 164), 255, 0, 255, 5) == 0 then err = 81 end

	// 11. 90-degree rotation about the pivot swaps the checker quadrants: TL/BR Green, TR/BL Magenta
	if err == 0 and is_rgb(px_at(fb, pitch, 80, 148), 0, 255, 0, 5) == 0 then err = 82 end
	if err == 0 and is_rgb(px_at(fb, pitch, 96, 148), 255, 0, 255, 5) == 0 then err = 83 end
	if err == 0 and is_rgb(px_at(fb, pitch, 80, 164), 255, 0, 255, 5) == 0 then err = 84 end
	if err == 0 and is_rgb(px_at(fb, pitch, 96, 164), 0, 255, 0, 5) == 0 then err = 85 end

	// 12. FLIP_H mirrors the atlas region in U: TL Green, TR Magenta
	if err == 0 and is_rgb(px_at(fb, pitch, 120, 148), 0, 255, 0, 5) == 0 then err = 86 end
	if err == 0 and is_rgb(px_at(fb, pitch, 136, 148), 255, 0, 255, 5) == 0 then err = 87 end

	// 13. atlas_batch order: the later Magenta sprite covers the earlier Green one
	if err == 0 and is_rgb(px_at(fb, pitch, 156, 144), 0, 255, 0, 5) == 0 then err = 88 end
	if err == 0 and is_rgb(px_at(fb, pitch, 168, 156), 255, 0, 255, 5) == 0 then err = 89 end
	if err == 0 and is_rgb(px_at(fb, pitch, 180, 166), 255, 0, 255, 5) == 0 then err = 90 end

	// 14. sprite_batch order: the later Magenta sprite covers the earlier Green one
	if err == 0 and is_rgb(px_at(fb, pitch, 105, 200), 0, 255, 0, 5) == 0 then err = 91 end
	if err == 0 and is_rgb(px_at(fb, pitch, 118, 214), 255, 0, 255, 5) == 0 then err = 92 end
	if err == 0 and is_rgb(px_at(fb, pitch, 110, 218), 0, 255, 0, 5) == 0 then err = 93 end

	// the extra R8 glyph that opened a tex_r8 sub-batch for the P13 batch measurement
	if err == 0 and is_rgb(px_at(fb, pitch, 223, 151), 255, 255, 255, 5) == 0 then err = 94 end

	// 16. Polyline stroke: the miter join fills the outer corner pixel (213,110) that neither
	//     segment quad nor a bevel-clamped join reaches, both segments are filled, butt caps
	//     and off-path stay BG
	if err == 0 and is_rgb(px_at(fb, pitch, 213, 110), 255, 255, 255, 5) == 0 then err = 95 end
	if err == 0 and is_rgb(px_at(fb, pitch, 216, 60), 255, 255, 255, 5) == 0 then err = 96 end
	if err == 0 and is_rgb(px_at(fb, pitch, 240, 108), 255, 255, 255, 5) == 0 then err = 97 end
	if err == 0 and is_bg(px_at(fb, pitch, 216, 50)) == 0 then err = 98 end
	if err == 0 and is_rgb(px_at(fb, pitch, 250, 105), 255, 255, 255, 5) == 0 then err = 99 end

	// 17. Tilemap cull: cells (0,0),(1,0),(2,0) emit whole quads (so (106,238) is Magenta even
	//     though the viewport starts at x=110); col3 and row1 stay RED (culled -> unemitted)
	if err == 0 and is_rgb(px_at(fb, pitch, 106, 238), 255, 0, 255, 5) == 0 then err = 100 end
	if err == 0 and is_rgb(px_at(fb, pitch, 116, 238), 0, 255, 0, 5) == 0 then err = 101 end
	if err == 0 and is_rgb(px_at(fb, pitch, 122, 238), 255, 0, 255, 5) == 0 then err = 102 end
	if err == 0 and is_rgb(px_at(fb, pitch, 126, 238), 0, 255, 0, 5) == 0 then err = 103 end
	if err == 0 and is_rgb(px_at(fb, pitch, 122, 242), 0, 255, 0, 5) == 0 then err = 104 end
	if err == 0 and is_rgb(px_at(fb, pitch, 126, 242), 255, 0, 255, 5) == 0 then err = 105 end
	if err == 0 and is_rgb(px_at(fb, pitch, 105, 238), 255, 0, 255, 5) == 0 then err = 106 end
	if err == 0 and is_rgb(px_at(fb, pitch, 108, 248), 255, 0, 0, 5) == 0 then err = 107 end

	// 18. FLIP_H tile cells (col3, both rows) mirror the atlas region in U: TL Green, TR Magenta
	if err == 0 and is_rgb(px_at(fb, pitch, 130, 238), 0, 255, 0, 5) == 0 then err = 108 end
	if err == 0 and is_rgb(px_at(fb, pitch, 134, 238), 255, 0, 255, 5) == 0 then err = 109 end
	if err == 0 and is_rgb(px_at(fb, pitch, 130, 242), 255, 0, 255, 5) == 0 then err = 110 end
	if err == 0 and is_rgb(px_at(fb, pitch, 134, 242), 0, 255, 0, 5) == 0 then err = 111 end
	if err == 0 and is_rgb(px_at(fb, pitch, 130, 246), 0, 255, 0, 5) == 0 then err = 112 end

	// 19. Empty cells (TILE_NONE, zero-area region, out-of-range id) emit nothing: row1 col0..2
	//     keeps the RED backing next to the repainted FLIP_H cell
	if err == 0 and is_rgb(px_at(fb, pitch, 116, 248), 255, 0, 0, 5) == 0 then err = 113 end
	if err == 0 and is_rgb(px_at(fb, pitch, 124, 248), 255, 0, 0, 5) == 0 then err = 114 end

	// 20. Painter order across overlapping tilemap calls: map B's checker cell covers map A's
	//     Green cell in the overlap, and A shows through where B does not reach
	if err == 0 and is_rgb(px_at(fb, pitch, 146, 238), 0, 255, 0, 5) == 0 then err = 115 end
	if err == 0 and is_rgb(px_at(fb, pitch, 156, 238), 0, 255, 0, 5) == 0 then err = 116 end
	if err == 0 and is_rgb(px_at(fb, pitch, 150, 242), 255, 0, 255, 5) == 0 then err = 117 end
	if err == 0 and is_rgb(px_at(fb, pitch, 154, 242), 0, 255, 0, 5) == 0 then err = 118 end
	if err == 0 and is_rgb(px_at(fb, pitch, 150, 246), 0, 255, 0, 5) == 0 then err = 119 end
	if err == 0 and is_rgb(px_at(fb, pitch, 154, 246), 255, 0, 255, 5) == 0 then err = 120 end
	if err == 0 and is_rgb(px_at(fb, pitch, 146, 242), 0, 255, 0, 5) == 0 then err = 121 end
	if err == 0 and is_rgb(px_at(fb, pitch, 158, 242), 0, 255, 0, 5) == 0 then err = 122 end

	// 21. FLIP_V + Yellow-tinted tilemap cell at [162..170, 236..244]: TL/BR Green, TR/BL Red
	if err == 0 and is_rgb(px_at(fb, pitch, 164, 238), 0, 255, 0, 5) == 0 then err = 123 end
	if err == 0 and is_rgb(px_at(fb, pitch, 168, 238), 255, 0, 0, 5) == 0 then err = 124 end
	if err == 0 and is_rgb(px_at(fb, pitch, 164, 242), 255, 0, 0, 5) == 0 then err = 125 end
	if err == 0 and is_rgb(px_at(fb, pitch, 168, 242), 0, 255, 0, 5) == 0 then err = 128 end

	// 22. Quadratic Bezier (Cyan arch): apex (52,237) & flanks painted, chord & off-curve stay BG
	if err == 0 and is_rgb(px_at(fb, pitch, 52, 237), 0, 255, 255, 5) == 0 then err = 129 end
	if err == 0 and is_rgb(px_at(fb, pitch, 34, 240), 0, 255, 255, 5) == 0 then err = 130 end
	if err == 0 and is_rgb(px_at(fb, pitch, 70, 240), 0, 255, 255, 5) == 0 then err = 131 end
	if err == 0 and is_bg(px_at(fb, pitch, 52, 250)) == 0 then err = 132 end
	if err == 0 and is_bg(px_at(fb, pitch, 20, 236)) == 0 then err = 133 end

	// 23. Cubic Bezier (Yellow S-curve): upper lobe, inflection, lower lobe painted; off-lobe stays BG
	if err == 0 and is_rgb(px_at(fb, pitch, 193, 238), 255, 255, 0, 5) == 0 then err = 134 end
	if err == 0 and is_rgb(px_at(fb, pitch, 212, 244), 255, 255, 0, 5) == 0 then err = 135 end
	if err == 0 and is_rgb(px_at(fb, pitch, 231, 250), 255, 255, 0, 5) == 0 then err = 136 end
	if err == 0 and is_bg(px_at(fb, pitch, 193, 250)) == 0 then err = 137 end
	if err == 0 and is_bg(px_at(fb, pitch, 231, 238)) == 0 then err = 138 end

	// 24. Dashed horizontal line (y=60, x=16..96, [16,12], phase=6, Magenta):
	//     dashes at [16..26], [38..54], [66..82]; gaps at [26..38], [54..66], [82..94]
	if err == 0 and is_rgb(px_at(fb, pitch, 21, 60), 255, 0, 255, 5) == 0 then err = 139 end
	if err == 0 and is_bg(px_at(fb, pitch, 32, 60)) == 0 then err = 140 end
	if err == 0 and is_rgb(px_at(fb, pitch, 46, 60), 255, 0, 255, 5) == 0 then err = 141 end
	if err == 0 and is_bg(px_at(fb, pitch, 60, 60)) == 0 then err = 142 end
	if err == 0 and is_rgb(px_at(fb, pitch, 74, 60), 255, 0, 255, 5) == 0 then err = 143 end
	if err == 0 and is_bg(px_at(fb, pitch, 88, 60)) == 0 then err = 144 end

	// 25. Dashed bent polyline with negative phase (-4) & shared miter join across (136,56) (Lime):
	//     leading gap (118,56)=BG, dash (128,56)=Lime, outer miter corner (137,55)=Lime,
	//     post-corner dash (136,58)=Lime, trailing gap (136,65)=BG
	if err == 0 and is_bg(px_at(fb, pitch, 118, 56)) == 0 then err = 145 end
	if err == 0 and is_rgb(px_at(fb, pitch, 128, 56), 0, 255, 0, 5) == 0 then err = 146 end
	if err == 0 and is_rgb(px_at(fb, pitch, 137, 55), 0, 255, 0, 5) == 0 then err = 147 end
	if err == 0 and is_rgb(px_at(fb, pitch, 136, 58), 0, 255, 0, 5) == 0 then err = 148 end
	if err == 0 and is_bg(px_at(fb, pitch, 136, 65)) == 0 then err = 149 end

	if err == 0 then
		args.out_hash = hash_bgra_256(fb, pitch)
	end

	bf.free_texture(&dev, &tex_r8)
	bf.free_texture(&dev, &tex_chk)
	bf.free_texture(&dev, &rt)
	bf.free_slab(&dev, &slab)
	bf.close(&dev)
	return err
end

// Section 3: Non-64px-Aligned Stride & CSD chrome_h=28 Swapchain / Window Sync Verification
function verify_swapchain_dim(sc: *bt.Swapchain, slots: *bt.SwapSlot, win: *wabi.Window, exp_w: u32, exp_h: u32, exp_sync: i32): i32
	win.client_w = exp_w
	win.client_h = exp_h
	local rc = wp.sync_window(sc, win)
	if rc ~= exp_sync then return 80 end

	local exp_sc_h = exp_h - 28
	local exp_pitch = ((exp_w * 4) + 255) & 0xFFFFFF00
	if sc.width ~= exp_w then return 81 end
	if sc.height ~= exp_sc_h then return 82 end
	if sc.gpu_w ~= exp_pitch then return 83 end
	if (exp_w & 63) ~= 0 and sc.gpu_w <= exp_w * 4 then return 84 end

	local bb: bt.Backbuffer
	if bf.acquire(sc, &bb) ~= bt.OK then return 85 end
	if bb.width ~= exp_w or bb.height ~= exp_sc_h or bb.pitch ~= exp_pitch then return 86 end

	local surf: wabi.Surface = {
		pixels       = bb.cpu_va,
		width        = bb.width,
		height       = bb.height,
		stride_bytes = bb.pitch,
		_reserved    = 0,
		byte_len     = (bb.pitch as u64) * (bb.height as u64)
	}
	if oswin.surface_validate(&surf) ~= wabi.WIN_OK then return 87 end

	// Release acquired slot back to FREE for next dimension check
	slots[bb.slot as usize].state = 0
	return 0
end

export function run_swapchain_sync_test(arena: u64): i32
	local dev: bt.Device
	local dd: bt.DeviceDesc = {
		kind      = bt.BACKEND_CPU,
		mem       = arena,
		mem_bytes = 65536,
		..0
	}
	if bfa.open(&dev, &dd) ~= bt.OK then return 90 end

	local slots: [2]bt.SwapSlot
	local sc: bt.Swapchain
	local scd: bt.SwapchainDesc = {
		slots_ptr    = (&slots[0]) as u64,
		slot_count   = 2,
		width        = 1277,
		height       = 719 - 28,
		format       = bt.FMT_BGRA8,
		chrome_h     = 28,
		max_fb_bytes = 20971520, // 20 MiB covers up to 3440x1440 (13824 * 1412 = 19.5 MiB)
		..0
	}
	if bf.new_swapchain(&dev, &sc, &scd) ~= bt.OK then
		bf.close(&dev)
		return 91
	end

	local win: wabi.Window = {
		client_w = 1277,
		client_h = 719,
		..0
	}

	// 1. Initial 1277x719 (non-64px-aligned! pitch=5120 > 5108, chrome_h=28 -> sc.height=691) -> unchanged (0)
	local err = verify_swapchain_dim(&sc, &slots[0], &win, 1277, 719, 0)
	// 2. Resize to 1920x1080 (chrome_h=28 -> sc.height=1052, pitch=7680) -> resized (1)
	if err == 0 then err = verify_swapchain_dim(&sc, &slots[0], &win, 1920, 1080, 1) end
	// 3. Resize to 3440x1440 (non-64px-aligned! pitch=13824 > 13760, chrome_h=28 -> sc.height=1412) -> resized (1)
	if err == 0 then err = verify_swapchain_dim(&sc, &slots[0], &win, 3440, 1440, 1) end
	// 4. Re-sync at 3440x1440 -> unchanged (0)
	if err == 0 then err = verify_swapchain_dim(&sc, &slots[0], &win, 3440, 1440, 0) end

	bf.free_swapchain(&sc)
	bf.close(&dev)
	return err
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/ui2d_rt.hydro" -o "$TMP/ui2d_rt.asm"

# Launcher 1: Pure-CPU Bifrost (portable sysv_x64 + aapcs64) — runs BOTH Section 2 (driver_cpu) AND Section 3 (swapchain sync)
cat > "$TMP/driver_cpu_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/linux.asm" as lnx
import "std/os/wayland.asm" as wl
import "std/os/x11.asm" as x11c
import "std/os/linux_window.asm" as lwin
import "std/os/window.asm" as oswin
import "std/os/proc.asm" as osproc
import "std/fmt.asm" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/ui2d_shaders.asm" as uish
import "std/bifrost/window_present.asm" as wp
import "std/gpu/cpu/abi.asm" as cabi
import "$TMP/ui2d_rt.asm" as rt

if_gpu cpu_x64_avx2
	AOT_ISA_ID = cabi.CPU_ISA_AVX2
elseif_gpu cpu_a64_neon
	AOT_ISA_ID = cabi.CPU_ISA_NEON
else
	AOT_ISA_ID = cabi.CPU_ISA_SSE2
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_print_kv_hex:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = 1
			a1 := lp
			a2 := ll
			invoke lnx.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = 1
			invoke lnx.write_all
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0, err @ abi.s0
		frame save abi.lr, abi.s0, locals(args: rt.Ui2dRunArgs), align 16
			// Zero args
			addr_stack @a0, frame.args
			a1 = 0
			a2 = rt.Ui2dRunArgs.SIZE
			invoke smem.set

			// Populate CPU UI2D run args
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.args + rt.Ui2dRunArgs.kind] = t0:32
			t0:32 = bt.ProgramKind.NATIVE
			mem32[stack + frame.args + rt.Ui2dRunArgs.vs + bt.Program.kind] = t0:32
			mem32[stack + frame.args + rt.Ui2dRunArgs.fs + bt.Program.kind] = t0:32
			t0:32 = AOT_ISA_ID
			mem32[stack + frame.args + rt.Ui2dRunArgs.vs + bt.Program.isa_id] = t0:32
			mem32[stack + frame.args + rt.Ui2dRunArgs.fs + bt.Program.isa_id] = t0:32
			addr.near @t0, sh_vs_cpu
			mem64[stack + frame.args + rt.Ui2dRunArgs.vs + bt.Program.code_ptr] = t0
			addr.near @t0, sh_fs_cpu
			mem64[stack + frame.args + rt.Ui2dRunArgs.fs + bt.Program.code_ptr] = t0
			addr.near @t0, g_arena
			mem64[stack + frame.args + rt.Ui2dRunArgs.arena] = t0

			addr_stack @a0, frame.args
			invoke rt.run_ui2d_frame
			if r0:32 ~= 0 then
				err := r0
				goto .fail
			end

			// Section 3: Swapchain non-64px stride & chrome_h=28 sync test
			addr.near @a0, g_arena
			invoke rt.run_swapchain_sync_test
			if r0:32 ~= 0 then
				err := r0
				goto .fail
			end

			addr.near @a0, msg_ok
			a1 = 10
			a2 = mem64[stack + frame.args + rt.Ui2dRunArgs.out_hash]
			invoke _print_kv_hex
			a0 = 0
			invoke osproc.exit

			.fail:
			addr.near @a0, msg_fail
			a1 = 5
			a2 := err
			invoke _print_kv_hex
			a0 := err
			invoke osproc.exit
		end
	end

align 16
sh_vs_cpu:
if_gpu cpu_x64_avx2
	emit uish.ui2d_vs as cpu_x64_avx2
else
	emit uish.ui2d_vs as cpu
end
align 16
sh_fs_cpu:
if_gpu cpu_x64_avx2
	emit uish.ui2d_fs as cpu_x64_avx2
else
	emit uish.ui2d_fs as cpu
end

emit smem.text
emit lnx.text
emit lnx.ipc
emit lnx.net
emit wl.text
emit x11c.text
emit lwin.text
emit oswin.text
emit osproc.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit ui2d.text
emit wp.text
emit rt.text

msg_ok:   byte "UI2D_HASH="
msg_fail: byte "FAIL="

text_end:
align 4096
g_arena:
bss_end = g_arena + 65536
EOF

echo "=== 2. Building & Executing Dual-Arch driver_cpu (sysv_x64 + aapcs64) + Section 3 Swapchain Sync ==="
"$SAP" build --target sysv_x64 --gpu cpu_x64_sse2 "$TMP/driver_cpu_main.asm" -o "$TMP/ui2d_cpu_x64"
"$SAP" build --target aapcs64 --gpu cpu_a64_neon "$TMP/driver_cpu_main.asm" -o "$TMP/ui2d_cpu_a64"
chmod +x "$TMP/ui2d_cpu_x64" "$TMP/ui2d_cpu_a64"

H_X64="$(run_x64 "$TMP/ui2d_cpu_x64")"
echo "  driver_cpu sysv_x64 (SSE2): $H_X64"
H_A64="$(run_a64 "$TMP/ui2d_cpu_a64")"
echo "  driver_cpu aapcs64  (NEON): $H_A64"

if [ "$H_X64" != "$H_A64" ]; then
	echo "FAIL: driver_cpu framebuffer hash mismatch between sysv_x64 ($H_X64) and aapcs64 ($H_A64)!"
	exit 1
fi
echo "PASS: driver_cpu 3D+UI2D HUD frame BIT-IDENTICAL across sysv_x64 and aapcs64 ($H_X64)!"
echo "PASS: Section 3 non-64px-aligned stride (1277x719, 1920x1080, 3440x1440) + chrome_h=28 + oswin.surface_validate VERIFIED on both arches!"

# Launcher 2: Live AMD RDNA2 Hardware (Radeon 610M renderD129 via POWER_LOW + DEV_FLAG_VALIDATE_PM4 | DEV_FLAG_REQUIRE_GFX)
cat > "$TMP/driver_amd_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/linux.asm" as lnx
import "std/os/wayland.asm" as wl
import "std/os/x11.asm" as x11c
import "std/os/linux_window.asm" as lwin
import "std/os/window.asm" as oswin
import "std/os/proc.asm" as osproc
import "std/fmt.asm" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/ui2d_shaders.asm" as uish
import "std/bifrost/window_present.asm" as wp
import "$TMP/ui2d_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_print_kv_hex:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = 1
			a1 := lp
			a2 := ll
			invoke lnx.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = 1
			invoke lnx.write_all
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0, err @ abi.s0
		frame save abi.lr, abi.s0, locals(args: rt.Ui2dRunArgs), align 16
			addr_stack @a0, frame.args
			a1 = 0
			a2 = rt.Ui2dRunArgs.SIZE
			invoke smem.set

			// CRITICAL SAFETY: POWER_LOW (Radeon 610M renderD129) + VALIDATE_PM4 | REQUIRE_GFX
			t0:32 = bt.BackendKind.AUTO
			mem32[stack + frame.args + rt.Ui2dRunArgs.kind] = t0:32
			t0:32 = bt.Power.LOW
			mem32[stack + frame.args + rt.Ui2dRunArgs.power] = t0:32
			t0:32 = bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX
			mem32[stack + frame.args + rt.Ui2dRunArgs.flags] = t0:32

			// RDNA2 VS metadata
			addr.near @t0, sh_vs_amd
			mem64[stack + frame.args + rt.Ui2dRunArgs.vs + bt.Program.code_ptr] = t0
			movi @t0, sh_vs_amd.SIZE
			mem64[stack + frame.args + rt.Ui2dRunArgs.vs + bt.Program.code_bytes] = t0
			movi @t0, sh_vs_amd.FULLREGS
			mem32[stack + frame.args + rt.Ui2dRunArgs.vs + bt.Program.full_regs] = t0:32
			movi @t0, sh_vs_amd.CONSTVEC4S
			mem32[stack + frame.args + rt.Ui2dRunArgs.vs + bt.Program.const_vec4s] = t0:32

			// RDNA2 FS metadata
			addr.near @t0, sh_fs_amd
			mem64[stack + frame.args + rt.Ui2dRunArgs.fs + bt.Program.code_ptr] = t0
			movi @t0, sh_fs_amd.SIZE
			mem64[stack + frame.args + rt.Ui2dRunArgs.fs + bt.Program.code_bytes] = t0
			movi @t0, sh_fs_amd.FULLREGS
			mem32[stack + frame.args + rt.Ui2dRunArgs.fs + bt.Program.full_regs] = t0:32
			movi @t0, sh_fs_amd.CONSTVEC4S
			mem32[stack + frame.args + rt.Ui2dRunArgs.fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, g_arena
			mem64[stack + frame.args + rt.Ui2dRunArgs.arena] = t0

			addr_stack @a0, frame.args
			invoke rt.run_ui2d_frame
			if r0:32 ~= 0 then
				err := r0
				goto .fail
			end

			addr.near @a0, msg_ok
			a1 = 10
			a2 = mem64[stack + frame.args + rt.Ui2dRunArgs.out_hash]
			invoke _print_kv_hex
			a0 = 0
			invoke osproc.exit

			.fail:
			addr.near @a0, msg_fail
			a1 = 5
			a2 := err
			invoke _print_kv_hex
			a0 := err
			invoke osproc.exit
		end
	end

align 256
sh_vs_amd: emit uish.ui2d_vs as amd_rdna2
align 256
sh_fs_amd: emit uish.ui2d_fs as amd_rdna2

emit smem.text
emit lnx.text
emit lnx.ipc
emit lnx.net
emit wl.text
emit x11c.text
emit lwin.text
emit oswin.text
emit osproc.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit ui2d.text
emit wp.text
emit rt.text

msg_ok:   byte "UI2D_HASH="
msg_fail: byte "FAIL="

text_end:
align 4096
g_arena:
bss_end = g_arena + 65536
EOF

echo "=== 3. Live AMD RDNA2 Hardware Execution (Radeon 610M POWER_LOW + DEV_FLAG_VALIDATE_PM4) ==="
"$SAP" build --target sysv_x64 "$TMP/driver_amd_main.asm" -o "$TMP/ui2d_amd_x64"
chmod +x "$TMP/ui2d_amd_x64"
echo "PASS: built live AMD RDNA2 UI2D ELF64 ($(wc -c < "$TMP/ui2d_amd_x64") bytes, zero libc/Mesa/Vulkan)."

if [ -r /dev/dri/renderD129 ]; then
	T_START="$(date '+%Y-%m-%d %H:%M:%S')"
	H_AMD="$("$TMP/ui2d_amd_x64")"
	echo "  driver_amd 610M (POWER_LOW + VALIDATE_PM4): $H_AMD"
	AMD_ERRS="$(journalctl -k --since "$T_START" --no-pager 2>/dev/null | grep -iE 'amdgpu.*(error|fault|hang|reset|ring.*timeout|gpu reset|vm_fault)' || true)"
	if [ -n "$AMD_ERRS" ]; then
		echo "FAIL: kernel amdgpu errors detected during live run:"
		echo "$AMD_ERRS"
		exit 1
	fi
	echo "PASS: LIVE AMD RDNA2 (Radeon 610M renderD129, POWER_LOW, VALIDATE_PM4) 3D+UI2D HUD VERIFIED (0 kernel amdgpu errors)!"
else
	echo "SKIP: /dev/dri/renderD129 (non-display Radeon 610M) not readable on this host."
fi

echo "ALL BIFROST UI2D & WINDOW PRESENTER (ISSUE #188) TESTS PASSED!"
