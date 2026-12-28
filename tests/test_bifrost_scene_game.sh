#!/usr/bin/env bash
# tests/test_bifrost_scene_game.sh — End-to-End Verification of GitHub Issue #190
# Proves a single zero-branch Hydro game scene (`run_game_scene`) running identically on:
#   1. driver_cpu (sysv_x64 native AVX2)
#   2. driver_cpu (aapcs64 QEMU NEON -> bit-identical color + pick + portrait hashes!)
#   3. live driver_amd (Radeon 610M POWER_LOW with DEV_FLAG_VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_bifrost_scene_game.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Generate Portable Hydro Game Scene (ZERO backend/caps branches) ==="
cat > "$TMP/game_scene.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.hydro" as three

export struct GameBundles
	sky_vs:       bt.Program
	sky_fs:       bt.Program
	game_vs:      bt.Program
	game_fs:      bt.Program
	game_pick_fs: bt.Program
end

export struct GameResult
	main_hash:            u64
	pick_hash:            u64
	portrait_hash:        u64
	sky_top_bgra:         u32
	sky_mid_bgra:         u32
	target_sx:            u32
	target_sy:            u32
	target_bgra:          u32
	target_pick:          u32
	scenery_pick:         u32
	terrain_bgra:         u32
	dyn_bgra:             u32
	dyn_pick:             u32
	vfx_bgra:             u32
	hidden_bgra:          u32
	hidden_pick:          u32
	fog_far_bgra:         u32
	portrait_corner_bgra: u32
	portrait_center_bgra: u32
	draws_main:           u32
end

region text

function fnv1a_u32(h: u64, v: u32): u64
	local x = h ^ (v as u64)
	return x * 0x100000001B3
end

function hash_tex_u32(cpu_va: u64, pitch: u32, w: u32, h: u32): u64
	local acc: u64 = 0xCBF29CE484222325
	for y in 0 ..< h do
		local row = cpu_va + (y as u64) * (pitch as u64)
		for x in 0 ..< w do
			local p = (row + (x as u64) * 4) as *const u32
			acc = fnv1a_u32(acc, p.*)
		end
	end
	return acc
end

function hash_pick_u32(cpu_va: u64, pitch: u32, w: u32, h: u32): u64
	local acc: u64 = 0xCBF29CE484222325
	for y in 0 ..< h do
		local row = cpu_va + (y as u64) * (pitch as u64)
		for x in 0 ..< w do
			local p = (row + (x as u64) * 4) as *const u32
			local v = p.*
			if v >= 0x01000000 then
				v = 0
			end
			acc = fnv1a_u32(acc, v)
		end
	end
	return acc
end

function sample_u32(cpu_va: u64, pitch: u32, w: u32, h: u32, x: u32, y: u32): u32
	if cpu_va == 0 or x >= w or y >= h then
		return 0
	end
	local p = (cpu_va + (y as u64) * (pitch as u64) + (x as u64) * 4) as *const u32
	return p.*
end

function write_quad_vert(v: *three.Vertex, px: f32, py: f32, pz: f32, rgba: u32, pick_off: u32)
	v.px = px
	v.py = py
	v.pz = pz
	v.pw = 1.0
	v.nx = 0.0
	v.ny = 0.0
	v.nz = -1.0
	v.u  = 0.0
	v.v  = 0.0
	three.vertex_set_rgba_pick(v, rgba, pick_off)
end

function fill_front_quad(geo: *const three.Geometry, center: *const three.Vec3, half_s: f32, rgba: u32)
	local vs = geo.vb_cpu as *three.Vertex
	local is = geo.ib_cpu as *u32
	local cx = center.x
	local cy = center.y
	local cz = center.z
	write_quad_vert(&vs[0], cx - half_s, cy - half_s, cz, rgba, 0)
	write_quad_vert(&vs[1], cx + half_s, cy - half_s, cz, rgba, 0)
	write_quad_vert(&vs[2], cx + half_s, cy + half_s, cz, rgba, 0)
	write_quad_vert(&vs[3], cx - half_s, cy + half_s, cz, rgba, 0)
	is[0] = 0
	is[1] = 1
	is[2] = 2
	is[3] = 0
	is[4] = 2
	is[5] = 3
end

function pack_handle(h: *const bt.Handle): u64
	return (h.id as u64) | ((h.gen as u64) << 32)
end

// Single backend-agnostic game scene function (ZERO `if caps.kind == ...` branches!)
export function run_game_scene(dev: *bt.Device, bundles: *const GameBundles, scratch: *u8, out: *GameResult): i32
	if dev == nil or bundles == nil or scratch == nil or out == nil then
		return 1
	end

	// Equal keys must retain the original heap's deterministic draw order.
	local draws: [9]three.DrawSortItem
	local keys: u64 = 0x150950959 // nibbles, low first: 9 5 9 0 5 9 0 5 1
	local order: u64 = 0x025174863
	for i in 0 ..< 9 do
		draws[i] = { key = (keys >> (i * 4)) & 15, node_id = i as u32, aux = (i + 20) as u32 }
	end
	three.sort_draw_items(&draws[0], 9)
	for i in 0 ..< 9 do
		local id = (order >> (i * 4)) & 15
		if draws[i].node_id ~= (id as u32) or draws[i].aux ~= (id as u32) + 20 then return 154 end
		if draws[i].key ~= ((keys >> (id * 4)) & 15) then return 155 end
	end

	// 1. Allocate offscreen render targets: 128x128 BGRA8 color + D32F depth + R32U pick, 64x64 BGRA8 + D32F portrait
	local main_tex: bt.Texture
	local depth_tex: bt.Texture
	local pick_tex: bt.Texture
	local port_tex: bt.Texture
	local port_depth: bt.Texture

	local td_main: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_BGRA8, mem = bt.MEM_READBACK, ..0 }
	if bf.new_texture(dev, &td_main, &main_tex) ~= bt.OK then return 2 end

	local td_depth: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(dev, &td_depth, &depth_tex) ~= bt.OK then return 3 end

	local td_pick: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_R32U, mem = bt.MEM_READBACK, ..0 }
	if bf.new_texture(dev, &td_pick, &pick_tex) ~= bt.OK then return 4 end

	local td_port: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_BGRA8, mem = bt.MEM_READBACK, ..0 }
	if bf.new_texture(dev, &td_port, &port_tex) ~= bt.OK then return 5 end

	local td_pdepth: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(dev, &td_pdepth, &port_depth) ~= bt.OK then return 6 end

	// 2. Create sky, MRT pick, and alpha VFX pipelines directly from ProgramKind.BUNDLE descriptors
	local sky_pipe: bt.Handle
	local gd_sky: bt.GfxDesc = {
		vs          = bundles.sky_vs,
		fs          = bundles.sky_fs,
		color_count = 2,
		depth_fmt   = bt.FMT_D32F,
		cull        = bt.CULL_NONE,
		depth_cmp   = 1,
		depth_write = 0,
		vb_stride   = three.VERTEX_STRIDE,
		..0
	}
	gd_sky.color_fmt[0] = bt.FMT_BGRA8
	gd_sky.color_fmt[1] = bt.FMT_R32U
	if bf.new_gfx(dev, &gd_sky, &sky_pipe) ~= bt.OK then return 7 end

	local pick_pipe: bt.Handle
	local gd_pick: bt.GfxDesc = {
		vs          = bundles.game_vs,
		fs          = bundles.game_pick_fs,
		color_count = 2,
		depth_fmt   = bt.FMT_D32F,
		cull        = bt.CULL_NONE,
		depth_cmp   = 1,
		depth_write = 1,
		vb_stride   = three.VERTEX_STRIDE,
		..0
	}
	gd_pick.color_fmt[0] = bt.FMT_BGRA8
	gd_pick.color_fmt[1] = bt.FMT_R32U
	if bf.new_gfx(dev, &gd_pick, &pick_pipe) ~= bt.OK then return 8 end

	local trans_pipe: bt.Handle
	local gd_trans: bt.GfxDesc = {
		vs          = bundles.game_vs,
		fs          = bundles.game_pick_fs,
		color_count = 2,
		depth_fmt   = bt.FMT_D32F,
		cull        = bt.CULL_NONE,
		blend       = bt.BLEND_ALPHA,
		depth_cmp   = 1,
		depth_write = 0,
		vb_stride   = three.VERTEX_STRIDE,
		..0
	}
	gd_trans.color_fmt[0] = bt.FMT_BGRA8
	gd_trans.color_fmt[1] = bt.FMT_R32U
	if bf.new_gfx(dev, &gd_trans, &trans_pipe) ~= bt.OK then return 9 end

	// 3. Initialize Renderer via init_ex with ProgramKind.BUNDLE auto-pipeline creation (standard_pipe + basic_pipe)!
	local renderer: three.Renderer
	local rcfg: three.RendererConfigEx = {
		depth_tex      = depth_tex.handle,
		ib_bytes       = 65536,
		ubo_bytes      = 32768,
		geo_slab_bytes = 65536,
		clear_bgra     = 0xFF101820,
		flags          = 0,
		sky_pipe       = sky_pipe,
		trans_pipe     = trans_pipe,
		pick_pipe      = pick_pipe,
		pick_tex       = pick_tex.handle,
		pick_cpu_va    = pick_tex.cpu_va,
		pick_pitch     = pick_tex.pitch,
		pick_w         = 128,
		pick_h         = 128,
		std_vs_prog    = &bundles.game_vs,
		std_fs_prog    = &bundles.game_fs,
		basic_vs_prog  = &bundles.game_vs,
		basic_fs_prog  = &bundles.game_fs,
		color_fmt      = bt.FMT_BGRA8,
		depth_fmt      = bt.FMT_D32F,
		..0
	}
	if renderer:init_ex(dev, nil, &rcfg) ~= bt.OK then return 10 end

	// 4. Build StaticBatch (terrain + hero target cube + scenery pillar + far fogged block)
	local sb_vb: bt.Buffer
	local sb_ib: bt.Buffer
	local bd_sbv: bt.BufferDesc = { size = 32768, mem = bt.MEM_UPLOAD, ..0 }
	local bd_sbi: bt.BufferDesc = { size = 16384, mem = bt.MEM_UPLOAD, ..0 }
	if bf.new_buffer(dev, &bd_sbv, &sb_vb) ~= bt.OK then return 11 end
	if bf.new_buffer(dev, &bd_sbi, &sb_ib) ~= bt.OK then return 12 end

	local sb: three.StaticBatch
	if three.static_batch_init(&sb, &sb_vb, &sb_ib, 512, 2048) ~= bt.OK then return 13 end

	local unit_box: three.Geometry
	local floor_plane: three.Geometry
	if three.box_geometry(&renderer, 1.0, 1.0, 1.0, &unit_box) ~= bt.OK then return 14 end
	if three.plane_geometry(&renderer, 14.0, 14.0, &floor_plane) ~= bt.OK then return 15 end

	local xf: three.Mat4
	local pos: three.Vec3
	local rot: three.Vec3 = { x = 0.0, y = 0.0, z = 0.0 }
	local scl: three.Vec3

	// Placement 1: Terrain floor (greenish RGBA: R=0x48, G=0x90, B=0x38, A=0xFF; pick_offset = 1 -> 0x00420001)
	pos = { x = 0.0, y = -0.5, z = 2.0 }
	scl = { x = 1.0, y = 1.0, z = 1.0 }
	three.mat4_trs(&xf, &pos, &rot, &scl)
	if three.static_batch_add(&sb, &floor_plane, &xf, (0xFF389048 as u64) | ((1 as u64) << 32)) ~= bt.OK then return 16 end

	local oversized = unit_box
	oversized.vert_count = 0xFFFFFFFF
	if three.static_batch_add(&sb, &oversized, &xf, 0) ~= bt.ERR_OOM then return 151 end
	oversized = unit_box
	oversized.idx_count = 0xFFFFFFFF
	if three.static_batch_add(&sb, &oversized, &xf, 0) ~= bt.ERR_OOM then return 152 end
	if sb.vert_count ~= floor_plane.vert_count or sb.idx_count ~= floor_plane.idx_count then return 153 end

	// Placement 2: Hero target cube (bright red RGBA: R=0xE8, G=0x40, B=0x30, A=0xFF; pick_offset = 7 -> 0x00420007)
	pos = { x = 0.0, y = 0.5, z = 0.0 }
	scl = { x = 1.4, y = 1.4, z = 1.4 }
	three.mat4_trs(&xf, &pos, &rot, &scl)
	if three.static_batch_add(&sb, &unit_box, &xf, (0xFF3040E8 as u64) | ((7 as u64) << 32)) ~= bt.OK then return 17 end

	// The six floor indices leave the next SIMD store eight bytes off alignment.
	local merged = sb.ib_cpu as *const u32
	local box_indices = unit_box.ib_cpu as *const u32
	for i in 0 ..< unit_box.idx_count do
		if merged[(floor_plane.idx_count + i) as usize] ~= box_indices[i as usize] + floor_plane.vert_count then return 156 end
	end

	// Placement 3: Scenery pillar (bright blue RGBA: R=0x30, G=0x60, B=0xE0, A=0xFF; pick_offset = 12 -> 0x0042000C)
	pos = { x = -2.2, y = 0.8, z = 0.2 }
	scl = { x = 1.1, y = 1.6, z = 1.1 }
	three.mat4_trs(&xf, &pos, &rot, &scl)
	if three.static_batch_add(&sb, &unit_box, &xf, (0xFFE06030 as u64) | ((12 as u64) << 32)) ~= bt.OK then return 18 end

	// Placement 4: Far fogged block (dark red RGBA: R=0xB0, G=0x18, B=0x18, A=0xFF; pick_offset = 20 -> 0x00420014)
	pos = { x = 2.2, y = 1.6, z = 8.5 }
	scl = { x = 2.0, y = 2.0, z = 2.0 }
	three.mat4_trs(&xf, &pos, &rot, &scl)
	if three.static_batch_add(&sb, &unit_box, &xf, (0xFF1818B0 as u64) | ((20 as u64) << 32)) ~= bt.OK then return 19 end

	local batch_geo: three.Geometry
	if three.static_batch_finish(&sb, &batch_geo) ~= bt.OK then return 20 end

	// 5. Build DynamicMeshStream for animated dynamic mesh + translucent alpha VFX quad
	local dyn_vb: bt.Buffer
	local dyn_ib: bt.Buffer
	local bd_dv: bt.BufferDesc = { size = 16384, mem = bt.MEM_UPLOAD, ..0 }
	local bd_di: bt.BufferDesc = { size = 8192, mem = bt.MEM_UPLOAD, ..0 }
	if bf.new_buffer(dev, &bd_dv, &dyn_vb) ~= bt.OK then return 21 end
	if bf.new_buffer(dev, &bd_di, &dyn_ib) ~= bt.OK then return 22 end

	local ds: three.DynamicMeshStream
	if three.dyn_stream_init(&ds, &dyn_vb, &dyn_ib, 2) ~= bt.OK then return 23 end
	three.dyn_stream_begin_frame(&ds, 0)

	// Animated dynamic quad at (2.2, 0.7, 0.0), gold/yellow RGBA (R=0xF8, G=0xD8, B=0x28, A=0xFF)
	local dyn_geo: three.Geometry
	if three.dyn_stream_alloc(&ds, 4, 6, &dyn_geo) ~= bt.OK then return 24 end
	pos = { x = 2.2, y = 0.7, z = 0.0 }
	fill_front_quad(&dyn_geo, &pos, 0.65, 0xFF28D8F8)
	dyn_geo.bound_radius = 4.0

	// Translucent alpha VFX quad at (-0.8, 2.4, -1.0) over sky, 50% alpha bright green (R=0x20, G=0xF8, B=0x20, A=0x80)
	local vfx_geo: three.Geometry
	if three.dyn_stream_alloc(&ds, 4, 6, &vfx_geo) ~= bt.OK then return 25 end
	pos = { x = -0.8, y = 2.4, z = -1.0 }
	fill_front_quad(&vfx_geo, &pos, 0.65, 0x8020F820)
	vfx_geo.bound_radius = 4.0

	// Hidden-layer quad at (0.9, -0.2, -2.2) in front of terrain, bright magenta (layer_mask = 2, pick_id = 0x00DEAD01)
	local hidden_geo: three.Geometry
	if three.dyn_stream_alloc(&ds, 4, 6, &hidden_geo) ~= bt.OK then return 26 end
	pos = { x = 0.9, y = -0.2, z = -2.2 }
	fill_front_quad(&hidden_geo, &pos, 0.45, 0xFFFF10FF)
	hidden_geo.bound_radius = 4.0

	// Portrait-only hero quad at (0.05, 0.53, 0.0) on layer 4 (isolated for transparent clear_a = 0.0 portrait target!)
	local port_geo: three.Geometry
	if three.dyn_stream_alloc(&ds, 4, 6, &port_geo) ~= bt.OK then return 26 end
	pos = { x = 0.05, y = 0.53, z = 0.0 }
	fill_front_quad(&port_geo, &pos, 0.68, 0xFF3040E8)
	port_geo.bound_radius = 4.0

	// 6. Assemble Scene: sky gradient, FOG_LINEAR, directional light, nodes, layer masks, pick IDs
	local nodes_mem  = scratch as *three.SceneNode
	local lights_mem = (&scratch[32768]) as *three.Light
	local scene: three.Scene
	if scene:init(nodes_mem, 32, lights_mem, 8) ~= bt.OK then return 27 end
	scene.ambient = 0.35
	if scene:add_directional_light(-0.3, -0.8, 0.5, 0xFFFFFF, 1.1) ~= bt.OK then return 28 end
	three.scene_set_sky(&scene, 1, 0x183890, 0x80B8E8)

	local fog: three.FogDesc = {
		mode      = three.FOG_LINEAR,
		color_hex = 0xD8E4F0,
		start     = 4.0,
		end_or_d  = 14.0
	}
	three.scene_set_fog_desc(&scene, &fog)

	local mat_std: three.Material
	three.material_standard(0xFFFFFF, 0.5, 0.0, &mat_std)

	local mat_vfx: three.Material
	three.material_basic(0xFFFFFF, &mat_vfx)
	mat_vfx.blend       = bt.BLEND_ALPHA
	mat_vfx.depth_write = 0
	mat_vfx.cull        = bt.CULL_NONE

	local batch_h = scene:add_mesh(&batch_geo, &mat_std)
	local dyn_h   = scene:add_mesh(&dyn_geo, &mat_std)
	local vfx_h   = scene:add_mesh(&vfx_geo, &mat_vfx)
	local hid_h   = scene:add_mesh(&hidden_geo, &mat_std)
	local port_h  = scene:add_mesh(&port_geo, &mat_std)
	if batch_h == 0 or dyn_h == 0 or vfx_h == 0 or hid_h == 0 or port_h == 0 then return 29 end

	three.node_set_layer_mask(&scene, batch_h, 1)
	three.node_set_pick_id(&scene, batch_h, 0x00420000)

	three.node_set_layer_mask(&scene, dyn_h, 1)
	three.node_set_pick_id(&scene, dyn_h, 0x00550001)

	three.node_set_layer_mask(&scene, vfx_h, 1)
	three.node_set_pick_id(&scene, vfx_h, 0)

	three.node_set_layer_mask(&scene, hid_h, 2)
	three.node_set_pick_id(&scene, hid_h, 0x00DEAD01)

	three.node_set_layer_mask(&scene, port_h, 4)
	three.node_set_pick_id(&scene, port_h, 0)

	// 7. Left-handed camera (CAM_LH) with layer_mask = 1
	local cam: three.Camera
	cam:perspective(60.0, 1.0, 0.2, 60.0)
	cam:set_position(0.0, 2.0, -6.0)
	cam:look_at(0.0, 0.5, 0.0)
	three.camera_set_handedness(&cam, three.CAM_LH)
	three.camera_set_layer_mask(&cam, 1)

	// 8. Render main frame (sky + StaticBatch + DynamicMeshStream + alpha VFX + single-pass R32_UINT MRT picking!)
	local fence: bt.Fence
	if renderer:render_to_target(&scene, &cam, pack_handle(&main_tex.handle), &fence) ~= bt.OK then return 30 end
	if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 31 end

	out.draws_main = renderer.last_draws

	// Project world centers via camera_project and sample color + R32_UINT pick buffer!
	local vp128: u64 = (128 as u64) | ((128 as u64) << 32)
	local p_world: three.Vec3
	local p_scr: three.Vec3

	// Target hero cube front-center (0.0, 0.5, -0.7) -> pick_id == 0x00420007
	p_world = { x = 0.0, y = 0.5, z = -0.7 }
	if three.camera_project(&cam, &p_world, vp128, &p_scr) ~= 1 then return 32 end
	out.target_sx   = p_scr.x as u32
	out.target_sy   = p_scr.y as u32
	out.target_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, out.target_sx, out.target_sy)
	out.target_pick = three.renderer_pick_sample(&renderer, out.target_sx, out.target_sy)

	// Scenery pillar front-center (-2.2, 0.8, -0.35) -> pick_id == 0x0042000C
	p_world = { x = -2.2, y = 0.8, z = -0.35 }
	if three.camera_project(&cam, &p_world, vp128, &p_scr) ~= 1 then return 33 end
	out.scenery_pick = three.renderer_pick_sample(&renderer, p_scr.x as u32, p_scr.y as u32)

	// Terrain floor sample (0.0, -0.5, -1.8)
	p_world = { x = 0.0, y = -0.5, z = -1.8 }
	if three.camera_project(&cam, &p_world, vp128, &p_scr) ~= 1 then return 34 end
	out.terrain_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, p_scr.x as u32, p_scr.y as u32)

	// DynamicMeshStream quad center (2.2, 0.7, 0.0) -> pick_id == 0x00550001
	p_world = { x = 2.2, y = 0.7, z = 0.0 }
	if three.camera_project(&cam, &p_world, vp128, &p_scr) ~= 1 then return 35 end
	out.dyn_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, p_scr.x as u32, p_scr.y as u32)
	out.dyn_pick = three.renderer_pick_sample(&renderer, p_scr.x as u32, p_scr.y as u32)

	// Translucent alpha VFX quad center (-0.8, 2.4, -1.0)
	p_world = { x = -0.8, y = 2.4, z = -1.0 }
	if three.camera_project(&cam, &p_world, vp128, &p_scr) ~= 1 then return 36 end
	out.vfx_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, p_scr.x as u32, p_scr.y as u32)

	// Hidden-layer quad center (0.9, -0.2, -2.2) -> MUST see terrain behind it (pick == 0x00420001, NOT 0x00DEAD01)!
	p_world = { x = 0.9, y = -0.2, z = -2.2 }
	if three.camera_project(&cam, &p_world, vp128, &p_scr) ~= 1 then return 37 end
	out.hidden_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, p_scr.x as u32, p_scr.y as u32)
	out.hidden_pick = three.renderer_pick_sample(&renderer, p_scr.x as u32, p_scr.y as u32)

	// Far fogged block front-center (2.2, 1.6, 7.5)
	p_world = { x = 2.2, y = 1.6, z = 7.5 }
	if three.camera_project(&cam, &p_world, vp128, &p_scr) ~= 1 then return 38 end
	out.fog_far_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, p_scr.x as u32, p_scr.y as u32)

	// Sky gradient samples (top vs upper-mid)
	out.sky_top_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, 64, 4)
	out.sky_mid_bgra = sample_u32(main_tex.cpu_va, main_tex.pitch, 128, 128, 64, 24)

	out.main_hash = hash_tex_u32(main_tex.cpu_va, main_tex.pitch, 128, 128)
	out.pick_hash = hash_pick_u32(pick_tex.cpu_va, pick_tex.pitch, 128, 128)

	// 9. Offscreen Portrait Target via render_to_target_ex with transparent clear_a = 0.0!
	three.scene_set_sky(&scene, 0, 0, 0)
	local no_fog: three.FogDesc = { mode = three.FOG_NONE, ..0 }
	three.scene_set_fog_desc(&scene, &no_fog)

	local port_cam: three.Camera
	port_cam:perspective(45.0, 1.0, 0.2, 30.0)
	port_cam:set_position(0.0, 0.5, -3.6)
	port_cam:look_at(0.0, 0.5, 0.0)
	three.camera_set_handedness(&port_cam, three.CAM_LH)
	three.camera_set_layer_mask(&port_cam, 4)

	local pfence: bt.Fence
	local rtd: three.RenderTargetDesc = {
		color_tex   = port_tex.handle,
		depth_tex   = port_depth.handle,
		vp_w        = 64,
		vp_h        = 64,
		clear_r     = 0.0,
		clear_g     = 0.0,
		clear_b     = 0.0,
		clear_a     = 0.0,
		clear_flags = three.CLEAR_COLOR | three.CLEAR_DEPTH,
		_pad0       = 0,
		out_fence   = &pfence
	}
	if three.render_to_target_ex(&renderer, &scene, &port_cam, &rtd) ~= bt.OK then return 39 end
	if bf.wait(dev, &pfence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 40 end

	out.portrait_corner_bgra = sample_u32(port_tex.cpu_va, port_tex.pitch, 64, 64, 2, 2)
	out.portrait_center_bgra = sample_u32(port_tex.cpu_va, port_tex.pitch, 64, 64, 32, 32)
	out.portrait_hash        = hash_tex_u32(port_tex.cpu_va, port_tex.pitch, 64, 64)

	// 10. Clean teardown -> zero leaked GPU handles!
	renderer:destroy()
	bf.free_buffer(dev, &dyn_ib)
	bf.free_buffer(dev, &dyn_vb)
	bf.free_buffer(dev, &sb_ib)
	bf.free_buffer(dev, &sb_vb)
	bf.free_pipeline(dev, pack_handle(&trans_pipe))
	bf.free_pipeline(dev, pack_handle(&pick_pipe))
	bf.free_pipeline(dev, pack_handle(&sky_pipe))
	bf.free_texture(dev, &port_depth)
	bf.free_texture(dev, &port_tex)
	bf.free_texture(dev, &pick_tex)
	bf.free_texture(dev, &depth_tex)
	bf.free_texture(dev, &main_tex)
	if dev.res_alive ~= 0 then return 41 end
	return 0
end

end
EOF

# Static guard: verify ZERO backend/caps branches inside game_scene.hydro
if sed 's|//.*||' "$TMP/game_scene.hydro" | grep -qE 'caps\.kind|BACKEND_'; then
	echo "FAIL: game_scene.hydro must contain ZERO caps.kind / BACKEND_ branches!"
	exit 1
fi

"$HYDRO" compile -t portable --reproducible -I "$ROOT" "$TMP/game_scene.hydro" -o "$TMP/game_scene.asm"
echo "PASS: game_scene.hydro compiled cleanly (0 caps.kind branches)."

echo "=== 2. Build Multi-ISA ProgramKind.BUNDLE Host (AMD_RDNA2 + CPU_AVX2 + CPU_SSE2 + CPU_NEON) ==="
cat > "$TMP/game_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.hydro" as three
import "std/bifrost/shaders.hydro" as sh
import "$TMP/game_scene.asm" as gsc

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

// Helper: _print_kv_hex(arg0=label_ptr, arg1=label_len, arg2=val)
align 4
_print_kv_hex:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = osio.STDOUT_FD
			a1 := lp
			a2 := ll
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

// Helper: _fill_entry(arg0=entry_ptr, arg1=isa_id, arg2=code_ptr, arg3=code_bytes)
align 4
_fill_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0
		mem32[a0 + bt.ProgramEntry.isa_id] = a1:32
		t0:32 = bt.ProgramKind.NATIVE
		mem32[a0 + bt.ProgramEntry.prog + bt.Program.kind] = t0:32
		mem32[a0 + bt.ProgramEntry.prog + bt.Program.isa_id] = a1:32
		mem64[a0 + bt.ProgramEntry.prog + bt.Program.code_ptr] = a2
		mem64[a0 + bt.ProgramEntry.prog + bt.Program.code_bytes] = a3
		ret
	end

// Helper: _init_bundle_prog(arg0=prog_ptr, arg1=entries_ptr, arg2=count)
align 4
_init_bundle_prog:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		t0:32 = bt.ProgramKind.BUNDLE
		mem32[a0 + bt.Program.kind] = t0:32
		mem64[a0 + bt.Program.code_ptr] = a1
		mem64[a0 + bt.Program.code_bytes] = a2
		ret
	end

align 4
_start:
	if_arch x86_64
		mov rdi, [rsp]
		and rsp, -16
		call _main
	else
		ldr x0, [sp]
		b _main
	end

align 4
_main:
	do
		let argc @ abi.s0, bnd @ abi.s1, res @ abi.s2, ent @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dev: bt.Device, ddesc: bt.DeviceDesc, c: bt.Caps, bnd: gsc.GameBundles, res: gsc.GameResult), align 16
			argc := a0
			addr_stack @bnd, frame.bnd
			addr_stack @res, frame.res

			a0 := bnd
			movi @a1, gsc.GameBundles.SIZE
			invoke core._zero
			a0 := res
			movi @a1, gsc.GameResult.SIZE
			invoke core._zero
			addr.near @a0, g_entries
			movi @a1, bt.ProgramEntry.SIZE * 20
			invoke core._zero

			// Pack 5 ProgramKind.BUNDLE descriptors (4 ISAs each: AMD_RDNA2, CPU_AVX2, CPU_SSE2, CPU_NEON)
			// 1) sky_vs
			addr.near @ent, g_entries
			a0 := ent
			a1 = bt.IsaId.AMD_RDNA2
			addr.near @a2, k_rdna_sky_vs
			movi @a3, k_rdna_sky_vs.SIZE
			invoke _fill_entry
			movi @t0, k_rdna_sky_vs.FULLREGS
			mem32[ent + bt.ProgramEntry.prog + bt.Program.full_regs] = t0:32
			movi @t0, k_rdna_sky_vs.CONSTVEC4S
			mem32[ent + bt.ProgramEntry.prog + bt.Program.const_vec4s] = t0:32
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 1
			a1 = bt.IsaId.CPU_AVX2
			addr.near @a2, k_avx2_sky_vs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 2
			a1 = bt.IsaId.CPU_SSE2
			addr.near @a2, k_sse2_sky_vs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 3
			a1 = bt.IsaId.CPU_NEON
			addr.near @a2, k_neon_sky_vs
			a3 = 0
			invoke _fill_entry
			a0 := bnd
			a0 += gsc.GameBundles.sky_vs
			a1 := ent
			a2 = 4
			invoke _init_bundle_prog

			// 2) sky_fs
			ent += bt.ProgramEntry.SIZE * 4
			a0 := ent
			a1 = bt.IsaId.AMD_RDNA2
			addr.near @a2, k_rdna_sky_fs
			movi @a3, k_rdna_sky_fs.SIZE
			invoke _fill_entry
			movi @t0, k_rdna_sky_fs.FULLREGS
			mem32[ent + bt.ProgramEntry.prog + bt.Program.full_regs] = t0:32
			movi @t0, k_rdna_sky_fs.CONSTVEC4S
			mem32[ent + bt.ProgramEntry.prog + bt.Program.const_vec4s] = t0:32
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 1
			a1 = bt.IsaId.CPU_AVX2
			addr.near @a2, k_avx2_sky_fs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 2
			a1 = bt.IsaId.CPU_SSE2
			addr.near @a2, k_sse2_sky_fs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 3
			a1 = bt.IsaId.CPU_NEON
			addr.near @a2, k_neon_sky_fs
			a3 = 0
			invoke _fill_entry
			a0 := bnd
			a0 += gsc.GameBundles.sky_fs
			a1 := ent
			a2 = 4
			invoke _init_bundle_prog

			// 3) game_vs
			ent += bt.ProgramEntry.SIZE * 4
			a0 := ent
			a1 = bt.IsaId.AMD_RDNA2
			addr.near @a2, k_rdna_game_vs
			movi @a3, k_rdna_game_vs.SIZE
			invoke _fill_entry
			movi @t0, k_rdna_game_vs.FULLREGS
			mem32[ent + bt.ProgramEntry.prog + bt.Program.full_regs] = t0:32
			movi @t0, k_rdna_game_vs.CONSTVEC4S
			mem32[ent + bt.ProgramEntry.prog + bt.Program.const_vec4s] = t0:32
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 1
			a1 = bt.IsaId.CPU_AVX2
			addr.near @a2, k_avx2_game_vs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 2
			a1 = bt.IsaId.CPU_SSE2
			addr.near @a2, k_sse2_game_vs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 3
			a1 = bt.IsaId.CPU_NEON
			addr.near @a2, k_neon_game_vs
			a3 = 0
			invoke _fill_entry
			a0 := bnd
			a0 += gsc.GameBundles.game_vs
			a1 := ent
			a2 = 4
			invoke _init_bundle_prog

			// 4) game_fs
			ent += bt.ProgramEntry.SIZE * 4
			a0 := ent
			a1 = bt.IsaId.AMD_RDNA2
			addr.near @a2, k_rdna_game_fs
			movi @a3, k_rdna_game_fs.SIZE
			invoke _fill_entry
			movi @t0, k_rdna_game_fs.FULLREGS
			mem32[ent + bt.ProgramEntry.prog + bt.Program.full_regs] = t0:32
			movi @t0, k_rdna_game_fs.CONSTVEC4S
			mem32[ent + bt.ProgramEntry.prog + bt.Program.const_vec4s] = t0:32
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 1
			a1 = bt.IsaId.CPU_AVX2
			addr.near @a2, k_avx2_game_fs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 2
			a1 = bt.IsaId.CPU_SSE2
			addr.near @a2, k_sse2_game_fs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 3
			a1 = bt.IsaId.CPU_NEON
			addr.near @a2, k_neon_game_fs
			a3 = 0
			invoke _fill_entry
			a0 := bnd
			a0 += gsc.GameBundles.game_fs
			a1 := ent
			a2 = 4
			invoke _init_bundle_prog

			// 5) game_pick_fs
			ent += bt.ProgramEntry.SIZE * 4
			a0 := ent
			a1 = bt.IsaId.AMD_RDNA2
			addr.near @a2, k_rdna_game_pick_fs
			movi @a3, k_rdna_game_pick_fs.SIZE
			invoke _fill_entry
			movi @t0, k_rdna_game_pick_fs.FULLREGS
			mem32[ent + bt.ProgramEntry.prog + bt.Program.full_regs] = t0:32
			movi @t0, k_rdna_game_pick_fs.CONSTVEC4S
			mem32[ent + bt.ProgramEntry.prog + bt.Program.const_vec4s] = t0:32
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 1
			a1 = bt.IsaId.CPU_AVX2
			addr.near @a2, k_avx2_game_pick_fs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 2
			a1 = bt.IsaId.CPU_SSE2
			addr.near @a2, k_sse2_game_pick_fs
			a3 = 0
			invoke _fill_entry
			a0 := ent
			a0 += bt.ProgramEntry.SIZE * 3
			a1 = bt.IsaId.CPU_NEON
			addr.near @a2, k_neon_game_pick_fs
			a3 = 0
			invoke _fill_entry
			a0 := bnd
			a0 += gsc.GameBundles.game_pick_fs
			a1 := ent
			a2 = 4
			invoke _init_bundle_prog

			// Open device: argc == 1 -> BACKEND_CPU; argc > 1 -> BACKEND_AMD (POWER_LOW + VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT)
			addr_stack @a0, frame.ddesc
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			if argc >u 1 then
				t0 = bt.BackendKind.AMD
				mem32[stack + frame.ddesc + bt.DeviceDesc.kind] = t0:32
				t0 = bt.Power.LOW
				mem32[stack + frame.ddesc + bt.DeviceDesc.power] = t0:32
				t0 = bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
				mem32[stack + frame.ddesc + bt.DeviceDesc.flags] = t0:32
			else
				t0 = bt.BackendKind.CPU
				mem32[stack + frame.ddesc + bt.DeviceDesc.kind] = t0:32
				t0 = bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
				mem32[stack + frame.ddesc + bt.DeviceDesc.flags] = t0:32
			end
			addr.near @t0, g_dev_arena
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem] = t0
			movi @t0, 262144
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem_bytes] = t0

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.ddesc
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				a0 = 100
				invoke osproc.exit
			end

			// Safety guard: on AMD mode verify we opened non-discrete POWER_LOW iGPU (never renderD128!)
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.c
			invoke bf.caps
			if r0 ~= bt.Status.OK then
				a0 = 101
				invoke osproc.exit
			end
			if argc >u 1 then
				t0:32 = mem32[stack + frame.c + bt.Caps.kind]
				if t0:32 ~= bt.BackendKind.AMD then
					a0 = 102
					invoke osproc.exit
				end
				t0:32 = mem32[stack + frame.c + bt.Caps.flags]
				t0:32 &= bt.CapFlags.DISCRETE
				if t0:32 ~= 0 then
					a0 = 103
					invoke osproc.exit
				end
			end

			// Execute the SINGLE backend-agnostic Hydro game scene!
			addr_stack @a0, frame.dev
			a1 := bnd
			addr.near @a2, g_scene_scratch
			a3 := res
			invoke gsc.run_game_scene
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end

			addr_stack @a0, frame.dev
			invoke bf.close

			// Print all verified outputs in machine-readable KEY=HEX format
			addr.near @a0, k_main_hash
			a1 = 10
			a2 = mem64[res + gsc.GameResult.main_hash]
			invoke _print_kv_hex

			addr.near @a0, k_pick_hash
			a1 = 10
			a2 = mem64[res + gsc.GameResult.pick_hash]
			invoke _print_kv_hex

			addr.near @a0, k_port_hash
			a1 = 10
			a2 = mem64[res + gsc.GameResult.portrait_hash]
			invoke _print_kv_hex

			addr.near @a0, k_sky_top
			a1 = 8
			a2:32 = mem32[res + gsc.GameResult.sky_top_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_sky_mid
			a1 = 8
			a2:32 = mem32[res + gsc.GameResult.sky_mid_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_tgt_sx
			a1 = 7
			a2:32 = mem32[res + gsc.GameResult.target_sx]
			invoke _print_kv_hex

			addr.near @a0, k_tgt_sy
			a1 = 7
			a2:32 = mem32[res + gsc.GameResult.target_sy]
			invoke _print_kv_hex

			addr.near @a0, k_tgt_bgra
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.target_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_tgt_pick
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.target_pick]
			invoke _print_kv_hex

			addr.near @a0, k_scn_pick
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.scenery_pick]
			invoke _print_kv_hex

			addr.near @a0, k_trn_bgra
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.terrain_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_dyn_bgra
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.dyn_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_dyn_pick
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.dyn_pick]
			invoke _print_kv_hex

			addr.near @a0, k_vfx_bgra
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.vfx_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_hid_bgra
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.hidden_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_hid_pick
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.hidden_pick]
			invoke _print_kv_hex

			addr.near @a0, k_fog_bgra
			a1 = 9
			a2:32 = mem32[res + gsc.GameResult.fog_far_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_prt_crn
			a1 = 8
			a2:32 = mem32[res + gsc.GameResult.portrait_corner_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_prt_ctr
			a1 = 8
			a2:32 = mem32[res + gsc.GameResult.portrait_center_bgra]
			invoke _print_kv_hex

			addr.near @a0, k_draws
			a1 = 6
			a2:32 = mem32[res + gsc.GameResult.draws_main]
			invoke _print_kv_hex

			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit three.text
emit gsc.text

// Multi-ISA Shader Bundles: AMD_RDNA2 + CPU_AVX2 + CPU_SSE2 + CPU_NEON
align 256
k_rdna_sky_vs:       emit sh.sky_vs       as amd_rdna2
align 256
k_rdna_sky_fs:       emit sh.sky_fs       as amd_rdna2
align 256
k_rdna_game_vs:      emit sh.game_vs      as amd_rdna2
align 256
k_rdna_game_fs:      emit sh.game_fs      as amd_rdna2
align 256
k_rdna_game_pick_fs: emit sh.game_pick_fs as amd_rdna2

align 16
k_avx2_sky_vs:       emit sh.sky_vs       as cpu_x64_avx2
align 16
k_avx2_sky_fs:       emit sh.sky_fs       as cpu_x64_avx2
align 16
k_avx2_game_vs:      emit sh.game_vs      as cpu_x64_avx2
align 16
k_avx2_game_fs:      emit sh.game_fs      as cpu_x64_avx2
align 16
k_avx2_game_pick_fs: emit sh.game_pick_fs as cpu_x64_avx2

align 16
k_sse2_sky_vs:       emit sh.sky_vs       as cpu_x64_sse2
align 16
k_sse2_sky_fs:       emit sh.sky_fs       as cpu_x64_sse2
align 16
k_sse2_game_vs:      emit sh.game_vs      as cpu_x64_sse2
align 16
k_sse2_game_fs:      emit sh.game_fs      as cpu_x64_sse2
align 16
k_sse2_game_pick_fs: emit sh.game_pick_fs as cpu_x64_sse2

align 16
k_neon_sky_vs:       emit sh.sky_vs       as cpu_a64_neon
align 16
k_neon_sky_fs:       emit sh.sky_fs       as cpu_a64_neon
align 16
k_neon_game_vs:      emit sh.game_vs      as cpu_a64_neon
align 16
k_neon_game_fs:      emit sh.game_fs      as cpu_a64_neon
align 16
k_neon_game_pick_fs: emit sh.game_pick_fs as cpu_a64_neon

k_main_hash: byte "MAIN_HASH="
k_pick_hash: byte "PICK_HASH="
k_port_hash: byte "PORT_HASH="
k_sky_top:   byte "SKY_TOP="
k_sky_mid:   byte "SKY_MID="
k_tgt_sx:    byte "TGT_SX="
k_tgt_sy:    byte "TGT_SY="
k_tgt_bgra:  byte "TGT_BGRA="
k_tgt_pick:  byte "TGT_PICK="
k_scn_pick:  byte "SCN_PICK="
k_trn_bgra:  byte "TRN_BGRA="
k_dyn_bgra:  byte "DYN_BGRA="
k_dyn_pick:  byte "DYN_PICK="
k_vfx_bgra:  byte "VFX_BGRA="
k_hid_bgra:  byte "HID_BGRA="
k_hid_pick:  byte "HID_PICK="
k_fog_bgra:  byte "FOG_BGRA="
k_prt_crn:   byte "PRT_CRN="
k_prt_ctr:   byte "PRT_CTR="
k_draws:     byte "DRAWS="

text_end:
align 4096
g_dev_arena:
g_scene_scratch = g_dev_arena + 262144
g_entries       = g_scene_scratch + 65536
bss_end         = g_entries + 4096
EOF

"$KY" build --target sysv_x64 "$TMP/game_host.asm" -o "$TMP/game_x64"
"$KY" build --target aapcs64  "$TMP/game_host.asm" -o "$TMP/game_a64"
chmod +x "$TMP/game_x64" "$TMP/game_a64"
echo "PASS: Built dual-arch fat-bundle binaries (x64=$(wc -c < "$TMP/game_x64")B, a64=$(wc -c < "$TMP/game_a64")B)."

# Shared output validator (runs on CPU x64, CPU a64, AND live AMD GPU!)
validate_output() {
	local label="$1"
	local out="$2"
	python3 - "$label" "$out" <<'PY'
import sys

label = sys.argv[1]
raw = sys.argv[2]
kv = {}
for line in raw.strip().splitlines():
    if "=" in line:
        k, v = line.split("=", 1)
        kv[k.strip()] = int(v.strip(), 16)

def bgra(u):
    return (u & 0xFF, (u >> 8) & 0xFF, (u >> 16) & 0xFF, (u >> 24) & 0xFF)

print(f"  [{label}] MAIN_HASH={kv['MAIN_HASH']:016x} PICK_HASH={kv['PICK_HASH']:016x} PORT_HASH={kv['PORT_HASH']:016x} DRAWS={kv['DRAWS']}")

# 1. Exact draw count: StaticBatch (1) + DynamicMeshStream (1) + VFX quad (1) = 3 (hidden layer-2 node culled!)
assert kv["DRAWS"] == 3, f"{label}: expected 3 visible draws (hidden layer culled), got {kv['DRAWS']}"

# 2. Sky gradient: top (zenith) is darker blue than mid (horizon-blended), both opaque
b_top, g_top, r_top, a_top = bgra(kv["SKY_TOP"])
b_mid, g_mid, r_mid, a_mid = bgra(kv["SKY_MID"])
assert a_top == 255 and a_mid == 255, f"{label}: sky alpha not opaque: top={a_top}, mid={a_mid}"
assert b_top > r_top and b_mid > r_mid, f"{label}: sky not blue: top={(r_top,g_top,b_top)}, mid={(r_mid,g_mid,b_mid)}"
assert g_mid > g_top and r_mid > r_top, f"{label}: sky gradient did not lighten toward horizon: top={(r_top,g_top,b_top)}, mid={(r_mid,g_mid,b_mid)}"

# 3. camera_project + StaticBatch hero cube pixel & exact 32-bit R32_UINT pick_id == 0x00420007
assert 32 <= kv["TGT_SX"] <= 96 and 32 <= kv["TGT_SY"] <= 96, f"{label}: projected target out of center: ({kv['TGT_SX']},{kv['TGT_SY']})"
b_t, g_t, r_t, a_t = bgra(kv["TGT_BGRA"])
assert a_t == 255 and r_t > b_t + 40 and r_t > g_t + 30, f"{label}: target cube not red: rgba={(r_t,g_t,b_t,a_t)}"
assert kv["TGT_PICK"] == 0x00420007, f"{label}: target pick_id mismatch: got 0x{kv['TGT_PICK']:08x}, expected 0x00420007"

# 4. StaticBatch second placement distinct pick_id == 0x0042000C
assert kv["SCN_PICK"] == 0x0042000C, f"{label}: scenery pick_id mismatch: got 0x{kv['SCN_PICK']:08x}, expected 0x0042000c"

# 5. StaticBatch terrain floor pixel (greenish)
b_tr, g_tr, r_tr, a_tr = bgra(kv["TRN_BGRA"])
assert a_tr == 255 and g_tr > r_tr and g_tr > b_tr, f"{label}: terrain not greenish: rgba={(r_tr,g_tr,b_tr,a_tr)}"

# 6. DynamicMeshStream animated mesh (gold/yellow + pick_id == 0x00550001)
b_d, g_d, r_d, a_d = bgra(kv["DYN_BGRA"])
assert a_d == 255 and r_d > b_d + 40 and g_d > b_d + 30, f"{label}: dynamic mesh not gold/yellow: rgba={(r_d,g_d,b_d,a_d)}"
assert kv["DYN_PICK"] == 0x00550001, f"{label}: dynamic pick_id mismatch: got 0x{kv['DYN_PICK']:08x}, expected 0x00550001"

# 7. Translucent alpha VFX quad (50% green blended over blue sky -> green boosted AND blue still significant!)
b_v, g_v, r_v, a_v = bgra(kv["VFX_BGRA"])
assert g_v > g_mid + 30, f"{label}: VFX quad green not blended: vfx={(r_v,g_v,b_v)} vs sky_mid={(r_mid,g_mid,b_mid)}"
assert b_v > 60, f"{label}: VFX quad overwrote sky instead of alpha-blending: vfx={(r_v,g_v,b_v)}"

# 8. Visibility mask culling: layer-2 hidden node MUST NOT be drawn or picked (underlying terrain 0x00420001 visible)!
b_h, g_h, r_h, a_h = bgra(kv["HID_BGRA"])
assert kv["HID_PICK"] == 0x00420001, f"{label}: hidden layer-2 node interfered with pick! got 0x{kv['HID_PICK']:08x}, expected terrain 0x00420001"
assert g_h > r_h and g_h > b_h, f"{label}: hidden layer-2 magenta node leaked into color buffer: rgba={(r_h,g_h,b_h,a_h)}"

# 9. Distance fog (FOG_LINEAR): far dark-red block shifted strongly toward bright fog color 0xD8E4F0
b_f, g_f, r_f, a_f = bgra(kv["FOG_BGRA"])
assert a_f == 255 and b_f > 160 and g_f > 150, f"{label}: far block not fogged toward 0xD8E4F0: rgba={(r_f,g_f,b_f,a_f)}"

# 10. Offscreen portrait target (render_to_target_ex): transparent corner (alpha == 0) + opaque center (alpha == 255)
b_pc, g_pc, r_pc, a_pc = bgra(kv["PRT_CRN"])
b_pm, g_pm, r_pm, a_pm = bgra(kv["PRT_CTR"])
assert kv["PRT_CRN"] == 0, f"{label}: portrait corner not transparent 0x00000000: got 0x{kv['PRT_CRN']:08x}"
assert a_pm == 255 and r_pm > b_pm + 40, f"{label}: portrait center not opaque red hero cube: rgba={(r_pm,g_pm,b_pm,a_pm)}"

print(f"  PASS [{label}]: sky, StaticBatch, DynamicMeshStream, alpha VFX, fog, layer mask, CAM_LH project, R32U pick (0x00420007), portrait alpha=0 verified!")
PY
}

echo "=== 3. Execute on driver_cpu (sysv_x64 native AVX2 + aapcs64 QEMU NEON) ==="
OUT_CPU_X64="$(run_x64 "$TMP/game_x64")"
validate_output "driver_cpu/sysv_x64(AVX2)" "$OUT_CPU_X64"

if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	OUT_CPU_A64="$(run_a64 "$TMP/game_a64")"
	validate_output "driver_cpu/aapcs64(NEON)" "$OUT_CPU_A64"
	if [ "$OUT_CPU_X64" != "$OUT_CPU_A64" ]; then
		echo "FAIL: driver_cpu outputs differed between sysv_x64 (AVX2) and aapcs64 (NEON)!"
		diff -u <(printf '%s\n' "$OUT_CPU_X64") <(printf '%s\n' "$OUT_CPU_A64") || true
		exit 1
	fi
	echo "PASS: Bit-identical color + pick + portrait outputs across sysv_x64 (AVX2) and aapcs64 (NEON)!"
fi

echo "=== 4. Execute EXACT SAME Binary on Live driver_amd (POWER_LOW Radeon 610M + VALIDATE_PM4) ==="
if ls /dev/dri/renderD* >/dev/null 2>&1 && [ "$HOST_ARCH" = "x86_64" ]; then
	TS_BEFORE="$(date '+%Y-%m-%d %H:%M:%S')"
	OUT_AMD="$(run_x64 "$TMP/game_x64" amd)"
	validate_output "driver_amd/Radeon610M(POWER_LOW+PM4)" "$OUT_AMD"

	# Verify 0 new amdgpu kernel errors in journalctl -k!
	if command -v journalctl >/dev/null 2>&1; then
		AMD_ERRS="$(journalctl -k --since "$TS_BEFORE" --no-pager 2>/dev/null | grep -iE 'amdgpu.*(error|fault|hang|reset|ring.*timeout|page fault)' || true)"
		if [ -n "$AMD_ERRS" ]; then
			echo "FAIL: amdgpu kernel errors detected during live GPU test!"
			echo "$AMD_ERRS"
			exit 1
		fi
		echo "PASS: journalctl -k verified 0 amdgpu errors!"
	fi
else
	echo "SKIP: No /dev/dri/renderD* (or non-x86_64 host); live driver_amd check skipped cleanly."
fi

echo "=== ALL #190 GAME SCENE ACCEPTANCE CRITERIA PASSED ==="
