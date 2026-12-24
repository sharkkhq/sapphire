#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_bifrost_scene.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee & Layer 1 Freestanding Check (scene + shaders) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/bifrost/scene.asm" as three
import "std/bifrost/shaders.asm" as sh
EOF
for target in sysv_x64 aapcs64 win64_x64 darwin_a64; do
	"$KY" build --target "$target" "$TMP/imp.asm" -o "$TMP/imp_${target}.bin"
	if [ "$(wc -c < "$TMP/imp_${target}.bin")" -ne 0 ]; then
		echo "FAIL: import-only emitted non-zero bytes on $target"
		exit 1
	fi
done
if sed 's|//.*||' "$ROOT/std/bifrost/scene.asm" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/bifrost/scene.asm must have 0 syscall instructions (Layer 1 freestanding)"
	exit 1
fi
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract Proofs (scene.asm + shaders.asm) ==="
"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe "$ROOT/std/bifrost/scene.asm" >/dev/null
"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --hide enum-opportunity --fmt "$ROOT/std/bifrost/shaders.asm" >/dev/null # Hydro reflects consecutive binding slots as constants.
echo "PASS: scene.asm & shaders.asm PROVEN across all 6 ABIs."
for target in cpu_x64_sse2 cpu_a64_neon shader_ir amd_rdna2 amd_rdna3 adreno_a7xx spirv10 apple_msl dxil intel_xe nvidia_sm80; do
	printf 'import "std/bifrost/shaders.asm" as sh\nemit sh.standard_multilight_fs as %s\n' "$target" | \
		"$KY" build - -o "$TMP/lights_$target.bin"
done

echo "=== 3. Dual-Arch Hydro Three.js-Style Scene Suite (Math, Geometry, Hierarchy, Culling, Renderer, SnapHash) ==="
cat > "$TMP/scene_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/sim.asm" as sim
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.asm" as three

import "std/gpu/cpu/abi.asm" as wave

region text

function check_cone(scene: *three.Scene, receiver: u64, program: u64, texels: *f32, registers: *f32, packed: *const three.DrawUniforms): bool
	local helpers: wave.CpuShaderHelpers
	wave.init_helpers(&helpers)
	local table: [4]wave.CpuTexDesc
	local cpu: bt.Device = { kind = bt.BACKEND_CPU, ..0 }
	local target: bt.Buffer = { cpu_va = (&table[0]) as u64, size = (sizeof(wave.CpuTexDesc) as u64) * 4, ..0 }
	local light: bt.Texture = { cpu_va = texels as u64, width = 2, height = three.LIGHT_TEX_ROWS, pitch = 32, format = bt.FMT_RGBA32F, ..0 }
	local rows: [16]f32
	for j in 0 ..< 16 do rows[j] = 0.0 end
	local transforms: bt.Texture = { cpu_va = (&rows[0]) as u64, width = 1, height = 4, pitch = 16, format = bt.FMT_RGBA32F, ..0 }
	local maps: three.ForwardMaps = { lights = &light, instances = &transforms, ..0 }
	if three.bind_forward_maps(&cpu, &target, &maps) ~= bt.OK then return false end
	if table[0].data_ptr ~= transforms.cpu_va or table[2].data_ptr ~= light.cpu_va then return false end
	local uniforms: three.DrawUniforms = { ..0 }
	local words = (&uniforms) as *u32
	words[31] = 2
	uniforms.base_color[1] = 1.0
	local vary: [24]f32
	for k in 0 ..< 24 do vary[k as usize] = 0.0 end
	for i in 0 ..< 4 do
		local lane = i as usize
		vary[4 + lane] = 1.0
		vary[12 + lane] = 2.0 + (lane as f32) * 0.5
	end
	local context: wave.CpuWaveCtx = {
		vregs = registers as u64, exec_mask = 15, alive_mask = 15, uniforms = (&uniforms) as u64,
		tex_descs = (&table[0]) as u64, bary_vals = (&vary[0]) as u64, helpers = (&helpers) as u64,
		stage = 2, wave_width = 4, ..0
	}
	texels[3] = 0.0 // Isolate the second column's spotlight from the directional key.
	local run = program as function(*wave.CpuWaveCtx)
	run(&context)
	// Green channel: axis, inner penumbra, outer penumbra, outside.
	if registers[4] < 0.5 or registers[7] < 0.24 or registers[7] > 0.245 then return false end
	if not (registers[4] > registers[5] and registers[5] > registers[6] and registers[6] > registers[7]) then return false end
	local lit = registers[4]
	local depth: f32 = 0.4
	local shadow: bt.Texture = { cpu_va = (&depth) as u64, width = 1, height = 1, pitch = 4, format = bt.FMT_R32F, ..0 }
	maps.shadow = &shadow
	if three.bind_forward_maps(&cpu, &target, &maps) ~= bt.OK then return false end
	if table[1].data_ptr ~= shadow.cpu_va or table[3].data_ptr ~= light.cpu_va then return false end
	if table[0]._rsv1 ~= 4 or table[1]._rsv1 ~= 3 or table[2]._rsv1 ~= 2 or table[3]._rsv1 ~= 1 then return false end
	uniforms = packed.*
	uniforms.base_color[1] = 1.0
	run(&context)
	if registers[4] > 0.245 then return false end
	depth = 0.6 // Z/W = 0.5, not clip Z = 1
	run(&context)
	if registers[4] ~= lit then return false end
	depth = 0.4
	uniforms.pt_col_pad[3] = -2.0
	run(&context)
	if registers[4] ~= lit then return false end
	uniforms.pt_col_pad[3] = 2.0
	texels[31] = 0.0 // Non-owning spotlight
	run(&context)
	if registers[4] ~= lit then return false end

	// At the right edge of tile zero, every tap must stay inside the dark tile.
	local atlas: [16]f32
	for i in 0 ..< 16 do atlas[i] = 1.0 end
	atlas[0] = 0.0
	atlas[1] = 0.0
	atlas[4] = 0.0
	atlas[5] = 0.0
	shadow = { cpu_va = (&atlas[0]) as u64, width = 4, height = 4, pitch = 16, format = bt.FMT_R32F, ..0 }
	local splits: [32]f32
	for i in 0 ..< 32 do splits[i] = 0.0 end
	for i in 0 ..< 2 do
		local base = i * 16
		splits[base + 3] = 1.0
		splits[base + 11] = 0.5
		splits[base + 12] = 2.5 + (i as f32) * 0.5
		splits[base + 13] = (i as f32) * 0.5
		splits[base + 15] = 0.5
	end
	local metadata: bt.Texture = { cpu_va = (&splits[0]) as u64, width = 4, height = 2, pitch = 64, format = bt.FMT_RGBA32F, ..0 }
	maps.cascades = &metadata
	shadow.handle.id = scene.cascade_atlas as u32
	shadow.handle.gen = (scene.cascade_atlas >> 32) as u32
	metadata.handle.id = scene.cascade_rows as u32
	metadata.handle.gen = (scene.cascade_rows >> 32) as u32
	target.gpu_va = target.cpu_va
	if scene:bind_forward(receiver, &cpu, &target, &maps) ~= bt.OK or table[3].data_ptr ~= metadata.cpu_va then return false end
	words[28] = 2048
	uniforms.model[13] = 0.25
	uniforms.light_dir_int[0] = 1.0
	uniforms.light_dir_int[3] = 0.0
	uniforms.light_col_amb[0] = 0.5
	uniforms.light_col_amb[1] = 0.0005
	uniforms.light_col_amb[2] = 2.0
	uniforms.light_col_amb[3] = 2.0
	texels[0] = 0.0
	texels[1] = 1.0
	texels[2] = 0.0
	texels[3] = 1.0
	texels[7] = 0.0
	texels[9] = 1.0
	texels[27] = 1.0
	run(&context)
	if not (registers[4] == registers[5] and registers[5] < registers[6] and registers[6] == registers[7]) then return false end
	local bright = registers[7]
	for i in 0 ..< 16 do atlas[i] = 0.0 end
	run(&context)
	if not (registers[6] == registers[4] and registers[7] == bright) then return false end
	uniforms.light_col_amb[3] = 2.25
	run(&context)
	if registers[4] ~= bright or registers[5] == bright then return false end
	texels[27] = 0.0
	run(&context)
	return registers[4] == bright and registers[6] == bright
end

export function custom_hook(cmd: *bt.Cmd, ctx: u64): i32
	local counter = ctx as *u32
	counter.* = counter.* + 1
	return bt.OK
end

export function run_scene_tests(arena: *u8, arena_bytes: u64, hook_fn: u64, program: u64): (i32, u64)
	// Carve device memory, SceneNode[64], Light[8], SwapSlot[3] cleanly from caller arena
	local dev: bt.Device
	local ddesc: bt.DeviceDesc = {
		kind = bt.BACKEND_SIM,
		mem = arena as u64,
		mem_bytes = 524288,
		max_buffers = 64,
		max_textures = 32,
		max_pipelines = 16,
		max_slabs = 32,
		..0
	}
	if bf.open(&dev, &ddesc) ~= bt.OK then return 1, 0 end

	// Create dummy standard + basic pipelines and D32F depth texture
	local std_pipe: bt.Handle
	local bas_pipe: bt.Handle
	local gdesc: bt.GfxDesc = { color_count = 1, depth_fmt = bt.FMT_D32F, ..0 }
	gdesc.color_fmt[0] = bt.FMT_RGBA8
	if bf.new_gfx(&dev, &gdesc, &std_pipe) ~= bt.OK then return 2, 0 end
	if bf.new_gfx(&dev, &gdesc, &bas_pipe) ~= bt.OK then return 3, 0 end

	local depth_tex: bt.Texture
	local dtd: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(&dev, &dtd, &depth_tex) ~= bt.OK then return 4, 0 end

	// 3-slot Swapchain
	local slots: [3]bt.SwapSlot
	local sc: bt.Swapchain
	local scd: bt.SwapchainDesc = {
		slots_ptr = (&slots[0]) as u64,
		slot_count = 3,
		width = 128,
		height = 128,
		format = bt.FMT_RGBA8,
		..0
	}
	if bf.new_swapchain(&dev, &sc, &scd) ~= bt.OK then return 5, 0 end

	// Initialize Three.js-style Renderer (caller-sized GPU slabs, zero hidden malloc!)
	local renderer: three.Renderer
	local rcfg: three.RendererConfig = {
		standard_pipe  = std_pipe,
		basic_pipe     = bas_pipe,
		depth_tex      = depth_tex.handle,
		ib_bytes       = 8192,
		ubo_bytes      = 16384,
		geo_slab_bytes = 65536,
		clear_bgra     = 0xFF141822,
		flags          = 0
	}
	if renderer:init(&dev, &sc, &rcfg) ~= bt.OK then return 6, 0 end

	// The vertices fit, but not the indices. Neither reservation may survive failure.
	local rejected: three.Geometry
	local mark = renderer.geo_slab.size - 192
	if renderer:reset_geometry(mark) ~= bt.OK then return 81, 0 end
	if three.plane_geometry(&renderer, 1.0, 1.0, &rejected) ~= bt.ERR_OOM then return 82, 0 end
	if renderer:mark_geometry() ~= mark then return 83, 0 end
	if three.sphere_geometry(&renderer, 1.0, 0xFFFFFFFF, 3, &rejected) ~= bt.ERR_OVERFLOW then return 84, 0 end
	if renderer:mark_geometry() ~= mark or renderer:reset_geometry(0) ~= bt.OK then return 85, 0 end

	// Test all 4 procedural geometries: Plane, Box, Sphere, Torus
	local g_plane: three.Geometry
	local g_box: three.Geometry
	local g_sphere: three.Geometry
	local g_torus: three.Geometry
	if three.plane_geometry(&renderer, 4.0, 4.0, &g_plane) ~= bt.OK then return 7, 0 end
	if g_plane.vert_count ~= 4 or g_plane.idx_count ~= 6 then return 8, 0 end
	if three.box_geometry(&renderer, 1.0, 1.0, 1.0, &g_box) ~= bt.OK then return 9, 0 end
	if g_box.vert_count ~= 24 or g_box.idx_count ~= 36 then return 10, 0 end
	if three.sphere_geometry(&renderer, 0.8, 12, 8, &g_sphere) ~= bt.OK then return 11, 0 end
	if g_sphere.vert_count ~= 117 or g_sphere.idx_count ~= 576 then return 12, 0 end
	if three.torus_geometry(&renderer, 1.0, 0.3, 16, 12, &g_torus) ~= bt.OK then return 13, 0 end
	if g_torus.vert_count ~= 221 or g_torus.idx_count ~= 1152 then return 14, 0 end

	// Verify torus normals are unit length and all indices are in bounds
	local t_verts = g_torus.vb_cpu as *const three.Vertex
	local t_idxs  = g_torus.ib_cpu as *const u32
	for vi in 0 ..< g_torus.vert_count do
		local n2 = t_verts[vi as usize].nx * t_verts[vi as usize].nx +
		           t_verts[vi as usize].ny * t_verts[vi as usize].ny +
		           t_verts[vi as usize].nz * t_verts[vi as usize].nz
		if n2 < 0.98 or n2 > 1.02 then return 15, 0 end
	end
	for ii in 0 ..< g_torus.idx_count do
		if t_idxs[ii as usize] >= g_torus.vert_count then return 16, 0 end
	end

	// Build Three.js Scene (zero hardcoded node cap!)
	local nodes_mem  = (&arena[524288]) as *three.SceneNode
	local lights_mem = (&arena[655360]) as *three.Light
	local scene: three.Scene
	if scene:init(nodes_mem, 64, lights_mem, 8) ~= bt.OK then return 17, 0 end
	scene:set_background(0x141822)
	if scene:add_directional_light(-1.0, -2.0, -1.0, 0xffffff, 2.0) ~= bt.OK then return 18, 0 end
	if scene:add_point_light(2.0, 1.5, 2.0, 0xffaa44, 3.0) ~= bt.OK then return 19, 0 end

	local mat_std: three.Material
	local mat_bas: three.Material
	three.material_standard(0x3399ff, 0.25, 0.85, &mat_std)
	three.material_basic(0xffcc33, &mat_bas)

	// Hierarchical transform test: child allocated BEFORE parent!
	local child_h  = scene:add_mesh(&g_box, &mat_bas)
	local parent_h = scene:add_group()
	local torus_h  = scene:add_mesh(&g_torus, &mat_std)
	if child_h == 0 or parent_h == 0 or torus_h == 0 then return 20, 0 end

	if scene:set_parent(child_h, parent_h) ~= bt.OK then return 21, 0 end
	scene:set_position(parent_h, 1.0, 2.0, 0.0)
	scene:set_position(child_h,  0.5, 0.0, 0.0)
	scene:update_world_matrices()
	local wp: three.Vec3
	if scene:node_world_pos(child_h, &wp) ~= bt.OK then return 22, 0 end
	if wp.x < 1.49 or wp.x > 1.51 or wp.y < 1.99 or wp.y > 2.01 then return 23, 0 end

	// Adversarial cycle rejection: self-parent & parent -> child -> parent cycle MUST fail!
	if scene:set_parent(parent_h, parent_h) ~= bt.ERR_INVALID then return 24, 0 end
	if scene:set_parent(parent_h, child_h)  ~= bt.ERR_INVALID then return 25, 0 end

	// Add 2 out-of-frustum meshes FAR behind camera (z = +50) to prove frustum culling!
	local culled1 = scene:add_mesh(&g_sphere, &mat_std)
	local culled2 = scene:add_mesh(&g_plane,  &mat_bas)
	scene:set_position(culled1, 0.0, 0.0, 50.0)
	scene:set_position(culled2, 0.0, 0.0, 80.0)

	// Add an InstancedMesh (GPU-driven draw_indirect) in view!
	local inst_h = scene:add_instanced(&g_box, &mat_std, g_box.ib_va, 4)
	if inst_h == 0 then return 26, 0 end

	// Generational UAF check: remove temporary mesh and ensure stale handle fails
	local tmp_h = scene:add_mesh(&g_plane, &mat_bas)
	if scene:remove(tmp_h) ~= bt.OK then return 27, 0 end
	if scene:set_position(tmp_h, 1.0, 2.0, 3.0) ~= bt.ERR_INVALID then return 28, 0 end

	// Camera looking down -Z from (0, 1.5, 5.0)
	local cam: three.Camera
	cam:perspective(60.0, 1.0, 0.1, 100.0)
	cam:set_position(0.0, 1.5, 5.0)
	cam:look_at(0.0, 0.0, 0.0)

	// Attach bare-metal custom pass escape hatch callback
	local hook_hits: u32 = 0
	renderer:set_custom_pass(hook_fn as function(*bt.Cmd, u64): i32, (&hook_hits) as u64)

	// Render 3 frames via 1-call Three.js `renderer:render(&scene, &cam)`!
	for _ in 0 ..< 3 do
		scene:rotate_y(torus_h, 0.1)
		local rc = renderer:render(&scene, &cam)
		if rc ~= bt.OK then return 29, 0 end
	end

	// Expected visible draws = 3 (child_h, torus_h, inst_h); culled = 2 (culled1, culled2); hook_hits == 3!
	if renderer.last_draws ~= 3 then return 30, 0 end
	if renderer.last_culled ~= 2 then return 31, 0 end
	if hook_hits ~= 3 then return 32, 0 end
	if renderer.frames_rendered ~= 3 then return 33, 0 end

	// Verify SIM invariants (0 hazards, 0 UAF) and capture deterministic zero-pointer snap_hash!
	if sim.check_invariants(&dev) ~= sim.INV_OK then return 34, 0 end
	local sh = renderer:snap_hash(&scene)

	// At half depth a radius-0.8 blocker covers the torus, not the offset child.
	local blocker: three.Occluder = { center = { x = 0.0, y = 0.75, z = 2.5 }, radius = 0.8, layer_mask = 1 }
	if scene:set_occluders(&blocker, 1) ~= bt.OK then return 86, 0 end
	if scene:set_occluders(nil, 1) ~= bt.ERR_INVALID then return 87, 0 end
	scene:set_position(inst_h, 0.0, 0.0, 80.0)
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 2 then return 88, 0 end
	cam:set_reverse_z(1)
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_culled ~= 3 then return 89, 0 end
	three.camera_set_layer_mask(&cam, 2)
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 3 then return 90, 0 end
	three.camera_set_layer_mask(&cam, 1)
	blocker.radius = 0.6
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 3 then return 91, 0 end
	// Only the intermediate geometry fits behind this blocker. Bad replacement
	// tables must not detach the working levels.
	local levels: [2]three.DetailLevel
	levels[0] = { distance = 5.0, geometry = g_sphere }
	levels[1] = { distance = 6.0, geometry = g_plane }
	if scene:set_detail_levels(torus_h, &levels[0], 2) ~= bt.OK then return 103, 0 end
	if scene:set_detail_levels(inst_h, &levels[0], 2) ~= bt.ERR_INVALID then return 104, 0 end
	local bad: three.DetailLevel = { distance = -1.0, geometry = g_box }
	if scene:set_detail_levels(torus_h, &bad, 1) ~= bt.ERR_INVALID then return 105, 0 end
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 2 then return 106, 0 end
	cam:set_position(0.0, 1.8, 6.0)
	cam:look_at(0.0, 0.0, 0.0)
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 3 then return 107, 0 end
	local far_detail = renderer.detail_hash
	if far_detail == 0 then return 109, 0 end
	blocker.radius = 0.4
	cam:set_position(0.0, 1.2, 4.0)
	cam:look_at(0.0, 0.0, 0.0)
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 3 then return 110, 0 end
	if renderer.detail_hash == 0 or renderer.detail_hash == far_detail then return 111, 0 end
	if scene:set_detail_levels(torus_h, nil, 0) ~= bt.OK then return 108, 0 end
	cam:orthographic(4.0, 4.0, 0.1, 100.0)
	blocker.center.y = 0.0
	blocker.radius = 1.4
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 2 then return 92, 0 end
	blocker.center.z = 4.8
	if renderer:render(&scene, &cam) ~= bt.OK or renderer.last_draws ~= 3 then return 93, 0 end
	if scene:set_occluders(nil, 0) ~= bt.OK then return 94, 0 end

	local spot: three.SpotLightDesc = {
		pos = { x = 2.0, y = 1.0, z = 0.0 }, dir = { x = 0.0, y = -2.0, z = 0.0 },
		inner_cos = 0.9, outer_cos = 0.6, intensity = 2.0, range = 2.0, color_hex = 0x00FF00, ..0
	}
	spot.cast_shadow = 1
	if scene:add_spot_light(&spot) ~= bt.OK then return 95, 0 end
	spot.cast_shadow = 0
	spot.inner_cos = 0.4
	if scene:add_spot_light(&spot) ~= bt.ERR_INVALID then return 96, 0 end
	scene.lights[1].enabled = 0
	local texels: [48]f32
	texels[0] = 123.0
	local status, width = three.scene_pack_lights_tex(&scene, &texels[0], 1)
	if status ~= bt.ERR_OVERFLOW or width ~= 2 or texels[0] ~= 123.0 then return 97, 0 end
	local packed_status, packed_width = three.scene_pack_lights_tex(&scene, &texels[0], 3)
	if packed_status ~= bt.OK or packed_width ~= 2 then return 98, 0 end
	if texels[4] ~= 2.0 or texels[13] < 0.999 or texels[15] ~= 0.25 then return 99, 0 end
	if texels[21] > -0.999 or texels[23] ~= 0.6 or texels[28] ~= 0.9 or texels[29] ~= 4.0 then return 100, 0 end

	local atlas: bt.Texture
	local metadata: bt.Texture
	local target: bt.TextureDesc = { width = 4, height = 4, format = bt.FMT_R32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(&dev, &target, &atlas) ~= bt.OK then return 119, 0 end
	target.height = 2
	target.format = bt.FMT_RGBA32F
	if bf.new_texture(&dev, &target, &metadata) ~= bt.OK then return 120, 0 end
	scene.cascade_atlas = (atlas.handle.id as u64) | ((atlas.handle.gen as u64) << 32)
	scene.cascade_rows = (metadata.handle.id as u64) | ((metadata.handle.gen as u64) << 32)
	local receiver = &nodes_mem[(torus_h & 0xFFFFFFFF) as usize]
	receiver.mat.flags = three.MAT_FLG_SHADOW_MAP
	receiver.mat.tex_table_va = g_box.ib_va
	scene.spot_vp = { ..0 }
	scene.spot_vp.m[11] = 1.0
	scene.spot_vp.m[15] = 2.0
	scene.spot_texel = 1.0
	if renderer:render(&scene, &cam) ~= bt.OK then return 112, 0 end
	local found = false
	for slot in 0 ..< renderer.ring_slots do
		for draw in 0 ..< renderer.last_draws do
			local offset = (slot as u64) * renderer.ubo_slot_bytes + (draw as u64) * three.UBO_STRIDE
			local packed_draw = (renderer.ubo_slab.cpu_va + offset) as *const three.DrawUniforms
			if packed_draw.extra[2] == receiver.pick_id and packed_draw.model[13] == 1.0 then
				if not check_cone(&scene, torus_h, program, &texels[0], (&arena[720896]) as *f32, packed_draw) then return 101, 0 end
				found = true
			end
		end
	end
	if not found then return 113, 0 end

	scene.lights[0].cast_shadow = 1
	local combined, owners = three.scene_pack_lights_tex(&scene, &texels[0], 3)
	if combined ~= bt.OK or owners ~= 2 or texels[27] ~= 1.0 or texels[31] ~= 1.0 then return 117, 0 end
	local saved_kind = scene.lights[2].kind
	scene.lights[2].kind = three.LIGHT_DIR
	local duplicate, _ = three.scene_pack_lights_tex(&scene, &texels[0], 3)
	if duplicate ~= bt.ERR_UNSUPPORTED then return 118, 0 end
	scene.lights[2].kind = saved_kind
	spot.inner_cos = 0.9
	spot.cast_shadow = 1
	if scene:add_spot_light(&spot) ~= bt.OK then return 102, 0 end
	local multi, cols = three.scene_pack_lights_tex(&scene, &texels[0], 3)
	if multi ~= bt.OK or cols ~= 3 or texels[43] ~= 1.0 or texels[47] ~= 2.0 then return 123, 0 end
	scene.spot_target = scene.cascade_atlas
	scene.spot_rows = scene.cascade_rows
	scene.spot_count = 2
	scene.spot_texel = 0.25
	receiver.cascade_rows = 0
	if renderer:render(&scene, &cam) ~= bt.ERR_INVALID then return 125, 0 end
	receiver.cascade_rows = scene.cascade_rows
	if scene:set_light_range(3, -1.0) ~= bt.ERR_INVALID or scene.spot_count ~= 2 then return 126, 0 end
	if scene:set_light_range(3, 3.0) ~= bt.OK or scene.spot_target ~= 0 or scene.spot_rows ~= 0 then return 127, 0 end
	scene.lights[2].enabled = 0
	local single, remaining = three.scene_pack_lights_tex(&scene, &texels[0], 3)
	if single ~= bt.OK or remaining ~= 2 or texels[31] ~= 1.0 then return 124, 0 end
	scene.lights[3].enabled = 0
	scene.cascade_count = 2
	scene.atlas_size = 128
	cam:set_reverse_z(1)
	cam:set_position(0.0, 0.0, 4.0)
	cam:look_at(0.0, 0.0, 0.0)
	if renderer:render(&scene, &cam) ~= bt.OK then return 114, 0 end
	found = false
	for slot in 0 ..< renderer.ring_slots do
		for draw in 0 ..< renderer.last_draws do
			local offset = (slot as u64) * renderer.ubo_slot_bytes + (draw as u64) * three.UBO_STRIDE
			local packed_draw = (renderer.ubo_slab.cpu_va + offset) as *const three.DrawUniforms
			if packed_draw.extra[2] == receiver.pick_id and packed_draw.model[13] == 0.0078125 then
				if packed_draw.light_col_amb[0] ~= 0.5 or packed_draw.light_dir_int[2] > -0.999 or packed_draw.light_dir_int[3] < 3.999 or packed_draw.light_dir_int[3] > 4.001 then return 115, 0 end
				found = true
			end
		end
	end
	if not found then return 116, 0 end

	bf.free_texture(&dev, &metadata)
	if renderer:render(&scene, &cam) ~= bt.ERR_INVALID then return 121, 0 end
	bf.free_texture(&dev, &atlas)
	scene.spot_target = 1 << 32
	scene.spot_rows = (1 << 32) | 1
	scene.spot_count = 2
	scene.spot_texel = 0.25
	if scene:add_spot_light(&spot) ~= bt.OK or scene.spot_target ~= 0 or scene.spot_texel ~= 0.0 or scene.spot_count ~= 0 or scene.spot_rows ~= 0 then return 122, 0 end

	// Clean teardown -> zero leaked GPU handles!
	renderer:destroy()
	bf.free_swapchain(&sc)
	bf.free_texture(&dev, &depth_tex)
	bf.free_pipeline(&dev, (std_pipe.id as u64) | ((std_pipe.gen as u64) << 32))
	bf.free_pipeline(&dev, (bas_pipe.id as u64) | ((bas_pipe.gen as u64) << 32))
	if dev.res_alive ~= 0 then return 35, 0 end
	bf.close(&dev)
	return 0, sh
end

end
EOF

"$HYDRO" compile -t portable --reproducible -I "$ROOT" "$TMP/scene_rt.hydro" -o "$TMP/scene_rt.asm"

cat > "$TMP/scene_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.asm" as fmt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.asm" as three
import "$TMP/scene_rt.asm" as rt
import "std/gpu/cpu/abi.asm" as wave
import "std/bifrost/shaders.asm" as shaders

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let code @ abi.s0, hash @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[32]), align 16
			addr.near @a0, g_arena
			movi @a1, 786432
			addr.near @a2, rt.custom_hook
			let a3 @ abi.arg3
			addr.near @a3, light_shader
			invoke rt.run_scene_tests
			code := r0
			hash := r1
			if code:32 ~= 0 then
				a0 = code
				invoke osproc.exit
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_pfx
			a2 = 11
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := hash
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text
emit bf.core
emit bf.swapchain
emit three.text
emit rt.text

emit wave.helpers
align 16
light_shader: emit shaders.standard_multilight_fs as cpu

s_pfx: byte "SCENE_HASH="
s_nl:  byte 10
text_end:
align 4096
g_arena:
bss_end = g_arena + 786432
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/scene_host.asm" >/dev/null
"$KY" build --target sysv_x64 "$TMP/scene_host.asm" -o "$TMP/scene_x64"
"$KY" build --target aapcs64  "$TMP/scene_host.asm" -o "$TMP/scene_a64"
chmod +x "$TMP/scene_x64" "$TMP/scene_a64"

OUT_X64="$(run_x64 "$TMP/scene_x64")"
echo "  x86-64:  $OUT_X64"
if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	OUT_A64="$(run_a64 "$TMP/scene_a64")"
	echo "  aarch64: $OUT_A64"
	if [ "$OUT_X64" != "$OUT_A64" ]; then
		echo "FAIL: SCENE_HASH mismatch between x86-64 and AArch64!"
		exit 1
	fi
	echo "PASS: Bit-identical Three.js-style SCENE_HASH across sysv_x64 and aapcs64!"
fi

echo "=== 4. Optional VAPOR Adversarial Scene & Renderer Stress Test ==="
VAPOR_DIR="${VAPOR_DIR:-$ROOT/../vapor}"
if [ -f "$VAPOR_DIR/vapor/lib.asm" ]; then
	cat > "$TMP/scene_vapor.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/sim.asm" as sim
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.asm" as three
import "vapor/types.asm" as vt
import "vapor/engine.asm" as veng

export const SCENE_CAP_ID: u32 = 88

export struct SceneCbTable
	apply_move_fn: u64
	step_fn: u64
	check_inv_fn: u64
	snap_hash_fn: u64
	reset_fn: u64
end

export struct SceneVaporCap
	dev:       bt.Device
	sc:        bt.Swapchain
	slots:     [3]bt.SwapSlot
	renderer:  three.Renderer
	scene:     three.Scene
	cam:       three.Camera
	pipe:      bt.Handle
	torus_h:   u64
	arena_ptr: *u8
	nodes_ptr: *three.SceneNode
	lights_ptr: *three.Light
	ok_frames: u64
	err_frames: u64
end

region text

function setup_scene(c: *SceneVaporCap)
	local dd: bt.DeviceDesc = { kind = bt.BACKEND_SIM, mem = c.arena_ptr as u64, mem_bytes = 262144, max_buffers = 32, max_textures = 16, max_pipelines = 8, max_slabs = 16, ..0 }
	bf.open(&c.dev, &dd)
	local gd: bt.GfxDesc = { color_count = 1, ..0 }
	gd.color_fmt[0] = bt.FMT_RGBA8
	bf.new_gfx(&c.dev, &gd, &c.pipe)
	local scd: bt.SwapchainDesc = { slots_ptr = (&c.slots[0]) as u64, slot_count = 3, width = 64, height = 64, format = bt.FMT_RGBA8, ..0 }
	bf.new_swapchain(&c.dev, &c.sc, &scd)
	local rcfg: three.RendererConfig = { standard_pipe = c.pipe, basic_pipe = c.pipe, ib_bytes = 4096, ubo_bytes = 8192, geo_slab_bytes = 32768, clear_bgra = 0xFF141822, ..0 }
	c.renderer:init(&c.dev, &c.sc, &rcfg)
	c.scene:init(c.nodes_ptr, 16, c.lights_ptr, 4)
	c.cam:perspective(60.0, 1.0, 0.1, 100.0)
	c.cam:set_position(0.0, 1.5, 4.0)
	c.cam:look_at(0.0, 0.0, 0.0)
	local g: three.Geometry
	local m: three.Material
	three.box_geometry(&c.renderer, 1.0, 1.0, 1.0, &g)
	three.material_standard(0x3399ff, 0.3, 0.7, &m)
	c.torus_h = c.scene:add_mesh(&g, &m)
end

export function sc_apply(e: *u8, cr: *u8, mr: *const u8): i32
	local cap = cr as *const vt.VaporCapability
	local c = cap.user_ctx as *SceneVaporCap
	local mv = mr as *const vt.VaporMove
	local f = sim.faults_ptr(&c.dev)
	if f == nil then return 0 end
	match mv.kind
	when vt.MOVE_SPIKES then f.latency_ns = 3000000
	when vt.MOVE_THUNDER_WAVE then f.stall_mask = sim.STALL_COMPOSITOR
	when vt.MOVE_DISABLE then
		f.inject_mask = sim.FAULT_ACQUIRE
		f.inject_err = bt.ERR_OUT_OF_DATE
	when vt.MOVE_PERISH_SONG then sim.trigger_lost(&c.dev)
	when vt.MOVE_RECOVER then sim.recover(&c.dev)
	when vt.MOVE_REFRESH then
		f.inject_mask = 0
		f.stall_mask = 0
	when vt.MOVE_HAZE then
		f.latency_ns = 0
	else
	end
	return 0
end

export function sc_step(e: *u8, cr: *u8, now_ns: u64): i32
	local cap = cr as *const vt.VaporCapability
	local c = cap.user_ctx as *SceneVaporCap
	sim.advance(&c.dev, now_ns)
	c.scene:rotate_y(c.torus_h, 0.05)
	local rc = c.renderer:render(&c.scene, &c.cam)
	if rc == bt.OK then
		c.ok_frames = c.ok_frames + 1
	else
		c.err_frames = c.err_frames + 1
	end
	return 0
end

export function sc_inv(e: *u8, cr: *u8): i32
	local cap = cr as *const vt.VaporCapability
	local c = cap.user_ctx as *SceneVaporCap
	return sim.check_invariants(&c.dev)
end

export function sc_hash(e: *u8, cr: *u8): u64
	local cap = cr as *const vt.VaporCapability
	local c = cap.user_ctx as *SceneVaporCap
	return c.renderer:snap_hash(&c.scene) ^ sim.snap_hash(&c.dev)
end

export function sc_reset(e: *u8, cr: *u8): i32
	local cap = cr as *const vt.VaporCapability
	local c = cap.user_ctx as *SceneVaporCap
	c.ok_frames = 0
	c.err_frames = 0
	setup_scene(c)
	return 0
end

export function run_scene_vapor(arena: *u8, cb: *const SceneCbTable): (i32, u64)
	local eng = arena as *veng.VaporEngine
	local evs = (&arena[4096]) as *vt.VaporEvent
	local caps = (&arena[36864]) as *vt.VaporCapability
	local sc_cap = (&arena[40960]) as *SceneVaporCap
	sc_cap.arena_ptr  = &arena[65536]
	sc_cap.nodes_ptr  = (&arena[327680]) as *three.SceneNode
	sc_cap.lights_ptr = (&arena[393216]) as *three.Light
	setup_scene(sc_cap)

	veng.engine_init(eng, caps, 4, evs, 256)
	veng.engine_set_step_dt(eng, 1000000)
	local vc: vt.VaporCapability = {
		id = SCENE_CAP_ID,
		kind = vt.CAP_KIND_CUSTOM,
		user_ctx = sc_cap as u64,
		apply_move_fn = cb.apply_move_fn,
		step_fn = cb.step_fn,
		check_inv_fn = cb.check_inv_fn,
		snap_hash_fn = cb.snap_hash_fn,
		reset_fn = cb.reset_fn,
		..0
	}
	if veng.engine_register_cap(eng, &vc) ~= 0 then return 1, 0 end

	local moves: [8]vt.VaporMove
	for i in 0 ..< 8 do
		moves[i] = { ..0 }
		moves[i].cap_id = SCENE_CAP_ID
		moves[i].target_node = vt.NODE_ALL
	end
	moves[0].at_step = 2
	moves[0].kind = vt.MOVE_SPIKES
	moves[1].at_step = 4
	moves[1].kind = vt.MOVE_THUNDER_WAVE
	moves[2].at_step = 6
	moves[2].kind = vt.MOVE_DISABLE
	moves[3].at_step = 8
	moves[3].kind = vt.MOVE_PERISH_SONG
	moves[4].at_step = 10
	moves[4].kind = vt.MOVE_RECOVER
	moves[5].at_step = 12
	moves[5].kind = vt.MOVE_REFRESH
	moves[6].at_step = 14
	moves[6].kind = vt.MOVE_SAFEGUARD
	moves[7].at_step = 16
	moves[7].kind = vt.MOVE_MIST

	local res: vt.VaporResult
	local rc = veng.engine_run_steps(eng, 0x3EEB1F, 22, &moves[0], 8, &res)
	if rc ~= 0 or res.passed == 0 then return 2, 0 end
	if sc_cap.ok_frames == 0 or sc_cap.err_frames == 0 then return 3, 0 end
	return 0, res.trace_hash
end

end
EOF
	"$HYDRO" compile -t portable --reproducible -I "$ROOT" -I "$VAPOR_DIR" "$TMP/scene_vapor.hydro" -o "$TMP/scene_vapor.asm"

	cat > "$TMP/scene_vapor_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.asm" as fmt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.asm" as three
import "vapor/lib.asm" as vapor
import "$TMP/scene_vapor.asm" as sv

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let code @ abi.s0, hash @ abi.s1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, locals(cb: sv.SceneCbTable, buf: u8[32]), align 16
			addr_stack @a1, frame.cb
			addr.near @t0, sv.sc_apply
			mem64[a1 + sv.SceneCbTable.apply_move_fn] = t0
			addr.near @t0, sv.sc_step
			mem64[a1 + sv.SceneCbTable.step_fn] = t0
			addr.near @t0, sv.sc_inv
			mem64[a1 + sv.SceneCbTable.check_inv_fn] = t0
			addr.near @t0, sv.sc_hash
			mem64[a1 + sv.SceneCbTable.snap_hash_fn] = t0
			addr.near @t0, sv.sc_reset
			mem64[a1 + sv.SceneCbTable.reset_fn] = t0
			addr.near @a0, g_sv_arena
			invoke sv.run_scene_vapor
			code := r0
			hash := r1
			if code:32 ~= 0 then
				a0 = code
				invoke osproc.exit
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_vp
			a2 = 17
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := hash
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text
emit bf.core
emit bf.swapchain
emit three.text
emit vapor.rodata
emit vapor.text
emit sv.text

s_vp: byte "SCENE_VAPOR_HASH="
s_nl: byte 10
text_end:
align 4096
g_sv_arena:
bss_end = g_sv_arena + 524288
EOF

	"$KY" build -I "$VAPOR_DIR" --target sysv_x64 "$TMP/scene_vapor_host.asm" -o "$TMP/sv_x64"
	"$KY" build -I "$VAPOR_DIR" --target aapcs64  "$TMP/scene_vapor_host.asm" -o "$TMP/sv_a64"
	chmod +x "$TMP/sv_x64" "$TMP/sv_a64"
	SV_X64="$(run_x64 "$TMP/sv_x64")"
	echo "  VAPOR x86-64:  $SV_X64"
	if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
		SV_A64="$(run_a64 "$TMP/sv_a64")"
		echo "  VAPOR aarch64: $SV_A64"
		if [ "$SV_X64" != "$SV_A64" ]; then
			echo "FAIL: SCENE_VAPOR_HASH mismatch between x86-64 and AArch64!"
			exit 1
		fi
		echo "PASS: VAPOR Three.js-style Scene adversarial storm bit-identical across x86-64 & AArch64!"
	fi
fi

echo "ALL BIFROST SCENE TESTS PASSED!"
