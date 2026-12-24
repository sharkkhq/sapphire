#!/usr/bin/env bash
# tests/test_bifrost_motion.sh — Rigid, deformed and instanced motion vectors for temporal rendering
# Proves:
#   1. std/bifrost/motion.hydro reproduces std/bifrost/motion.asm byte-for-byte.
#   2. 0-byte import across all 6 ABIs, 6-ABI pin-safe/lint/fmt proof, Layer 1 freestanding.
#   3. motion_vs/motion_fs lower across CPU SIMD, shader_ir and every vendor GPU target.
#   4. Caller-owned history semantics: init/reset/resize/jitter, transactional capture,
#      per-node uniform packing (current + previous MVP), new/recycled generations
#      invalidating stale slots, instanced and non-affine rejection, floating-point motion
#      target contract and transactional flip, CPU motion reference (perspective,
#      reverse-Z and orthographic) with (-2,-2) invalid sentinel.
#   5. Live CPU motion pass on real GPU-simulated draws: motion_fs writes exact
#      previous-minus-current UV motion into an RGBA32F target, writes the (-2,-2)
#      out-of-viewport sentinel before history exists and after a discontinuity so
#      shaders.temporal_fs rejects history, accounts for jitter in the raster clip,
#      and resolves history at the emitted vector (proving the sign convention).
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_bifrost_motion.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

echo "=== 1. Hydro source / generated asm freshness ==="
"$HYDRO" compile --reproducible std/bifrost/motion.hydro -o "$TMP/motion.asm"
cmp std/bifrost/motion.asm "$TMP/motion.asm"
grep -q '@hydro-input kind=hydro path=std/bifrost/motion.hydro ' std/bifrost/motion.asm
echo "  PASS: std/bifrost/motion.asm matches std/bifrost/motion.hydro"

echo "=== 2. 0-byte import, 6-ABI proofs & Layer 1 freestanding ==="
sapphire_zero_import "$SAPPHIRE" std/bifrost/motion.asm "$TMP"
"$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/bifrost/motion.asm >/dev/null
if sed 's|//.*||' std/bifrost/motion.asm | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/bifrost/motion.asm must be Layer 1 freestanding (0 syscalls)"
	exit 1
fi
grep -q 'shader vertex motion_vs' std/bifrost/motion.asm
grep -q 'shader vertex motion_deform_vs' std/bifrost/motion.asm
grep -q 'shader vertex motion_inst_vs' std/bifrost/motion.asm
grep -q 'shader fragment motion_fs' std/bifrost/motion.asm
grep -q 'motion_vs_u_WORDS = 64' std/bifrost/motion.asm
grep -q 'motion_deform_vs_u_WORDS = 64' std/bifrost/motion.asm
grep -q 'motion_inst_vs_u_WORDS = 64' std/bifrost/motion.asm
grep -q 'motion_inst_vs_cur_map_SLOT = 0' std/bifrost/motion.asm
grep -q 'motion_inst_vs_prev_map_SLOT = 1' std/bifrost/motion.asm
grep -q 'motion_fs_u_WORDS = 64' std/bifrost/motion.asm
echo "  PASS: motion.asm imports 0 bytes, proves across 6 ABIs, 0 syscalls, 64-dword uniform block"

echo "=== 3. motion_vs/motion_deform_vs/motion_inst_vs/motion_fs lower across CPU SIMD, shader_ir and GPU targets ==="
for target in cpu_x64_sse2 cpu_x64_avx2 cpu_a64_neon cpu shader_ir amd_rdna2 amd_rdna3 adreno_a7xx spirv10 apple_msl dxil intel_gen9 intel_gen12 intel_xe intel_xe2 nvidia_sm80 nvidia_sm50 nvidia_sm35 nvidia_sm30; do
	for stage in motion_vs motion_deform_vs motion_inst_vs motion_fs; do
		printf 'import "std/bifrost/motion.asm" as motion\nemit motion.%s as %s\n' "$stage" "$target" > "$TMP/emit_motion.asm"
		"$SAPPHIRE" build --target sysv_x64 "$TMP/emit_motion.asm" -o "$TMP/motion_$target.bin" >/dev/null
		test -s "$TMP/motion_$target.bin" || { echo "FAIL: empty $stage for $target"; exit 1; }
	done
done
echo "  PASS: motion_vs/motion_deform_vs/motion_inst_vs/motion_fs lower on all listed CPU/GPU targets"

echo "=== 4. Caller-owned history, per-node uniforms, temporal targets & CPU reference ==="
cat > "$TMP/motion_api.hydro" <<'MOTION_API_HYDRO_EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/scene.asm" as three
import "std/bifrost/motion.asm" as motion

union F32Bits
	f: f32
	u: u32
end

function near(a: f32, b: f32, eps: f32): bool
	local d = a - b
	if d < 0.0 then d = -d end
	return d <= eps
end

function mat4_near(a: *const three.Mat4, b: *const three.Mat4, eps: f32): bool
	for i in 0 ..< 16 do
		if not near(a.m[i], b.m[i], eps) then return false end
	end
	return true
end

function read_mvp(u: *const motion.Uniforms, prev: u32, out: *three.Mat4)
	if prev == 0 then
		out.m[0] = u.cur_row0.x
		out.m[1] = u.cur_row0.y
		out.m[2] = u.cur_row0.z
		out.m[3] = u.cur_row0.w
		out.m[4] = u.cur_row1.x
		out.m[5] = u.cur_row1.y
		out.m[6] = u.cur_row1.z
		out.m[7] = u.cur_row1.w
		out.m[8] = u.cur_row2.x
		out.m[9] = u.cur_row2.y
		out.m[10] = u.cur_row2.z
		out.m[11] = u.cur_row2.w
		out.m[12] = u.cur_row3.x
		out.m[13] = u.cur_row3.y
		out.m[14] = u.cur_row3.z
		out.m[15] = u.cur_row3.w
	else
		out.m[0] = u.prev_row0.x
		out.m[1] = u.prev_row0.y
		out.m[2] = u.prev_row0.z
		out.m[3] = u.prev_row0.w
		out.m[4] = u.prev_row1.x
		out.m[5] = u.prev_row1.y
		out.m[6] = u.prev_row1.z
		out.m[7] = u.prev_row1.w
		out.m[8] = u.prev_row2.x
		out.m[9] = u.prev_row2.y
		out.m[10] = u.prev_row2.z
		out.m[11] = u.prev_row2.w
		out.m[12] = u.prev_row3.x
		out.m[13] = u.prev_row3.y
		out.m[14] = u.prev_row3.z
		out.m[15] = u.prev_row3.w
	end
end

function write_mvp(u: *motion.Uniforms, prev: u32, m: *const three.Mat4)
	if prev == 0 then
		u.cur_row0 = f32x4(m.m[0], m.m[1], m.m[2], m.m[3])
		u.cur_row1 = f32x4(m.m[4], m.m[5], m.m[6], m.m[7])
		u.cur_row2 = f32x4(m.m[8], m.m[9], m.m[10], m.m[11])
		u.cur_row3 = f32x4(m.m[12], m.m[13], m.m[14], m.m[15])
	else
		u.prev_row0 = f32x4(m.m[0], m.m[1], m.m[2], m.m[3])
		u.prev_row1 = f32x4(m.m[4], m.m[5], m.m[6], m.m[7])
		u.prev_row2 = f32x4(m.m[8], m.m[9], m.m[10], m.m[11])
		u.prev_row3 = f32x4(m.m[12], m.m[13], m.m[14], m.m[15])
	end
end

// Independent UV projection used to cross-check `motion.project_motion`.
function world_uv(out: *motion.Motion, m: *const three.Mat4, x: f32, y: f32, z: f32, w: f32, jx: f32, jy: f32, iw: f32, ih: f32): i32
	local cx = m.m[0] * x + m.m[1] * y + m.m[2] * z + m.m[3] * w
	local cy = m.m[4] * x + m.m[5] * y + m.m[6] * z + m.m[7] * w
	local cw = m.m[12] * x + m.m[13] * y + m.m[14] * z + m.m[15] * w
	if not (cw > 0.0) then
		out.x = 0.0
		out.y = 0.0
		return 0
	end
	out.x = 0.5 + 0.5 * (cx / cw) + jx * iw
	out.y = 0.5 - 0.5 * (cy / cw) + jy * ih
	return 1
end

export "c" function hydro_main(): u64
	// ---- Layout parity with the 256-byte uniform block and history records ----
	if sizeof(motion.Uniforms) ~= 256 then return 1 end
	if sizeof(motion.DeformVertex) ~= 32 then return 176 end
	if sizeof(motion.Link) ~= 24 then return 2 end
	if sizeof(motion.Motion) ~= 8 then return 3 end
	if sizeof(motion.Slot) ~= 72 then return 4 end
	if sizeof(motion.History) ~= 112 then return 5 end
	if sizeof(motion.Targets) ~= 24 then return 6 end

	local nodes: [6]three.SceneNode
	local scene: three.Scene
	if scene:init(&nodes[0], 6, nil, 0) ~= bt.OK then return 7 end
	local geo: three.Geometry = { ..0 }
	local mat: three.Material = { ..0 }
	local h_a = scene:add_mesh(&geo, &mat)
	local h_b = scene:add_mesh(&geo, &mat)
	if h_a == 0 or h_b == 0 then return 8 end
	local id_a = (h_a & 0xFFFFFFFF) as u32
	local id_b = (h_b & 0xFFFFFFFF) as u32
	if id_a == id_b then return 9 end

	local cam: three.Camera
	cam:perspective(60.0, 1.0, 0.1, 100.0)
	cam:set_position(0.0, 0.0, 5.0)
	cam:look_at(0.0, 0.0, 0.0)

	local nan_bits: F32Bits = { u = 0x7FC00000 }
	local nan: f32 = nan_bits.f
	local inf_bits: F32Bits = { u = 0x7F800000 }
	local inf: f32 = inf_bits.f

	// ---- history_init / reset / resize / jitter ----
	local slots: [8]motion.Slot
	for i in 0 ..< 8 do
		slots[i].gen = 0xFFFFFFFF
	end
	local hist: motion.History
	if motion.history_init(nil, &slots[0], 8, 160, 90) ~= bt.ERR_INVALID then return 10 end
	if motion.history_init(&hist, nil, 8, 160, 90) ~= bt.ERR_INVALID then return 11 end
	if motion.history_init(&hist, &slots[0], 0, 160, 90) ~= bt.ERR_INVALID then return 12 end
	if motion.history_init(&hist, &slots[0], 8, 0, 90) ~= bt.ERR_INVALID then return 13 end
	if motion.history_init(&hist, &slots[0], 8, 160, 90) ~= bt.OK then return 14 end
	if hist.captured ~= 0 or hist.frame ~= 0 then return 15 end
	if hist.capacity ~= 8 or hist.width ~= 160 or hist.height ~= 90 then return 16 end
	for i in 0 ..< 8 do
		if slots[i].gen ~= 0 then return 17 end
	end

	if motion.history_set_jitter(&hist, nan, 0.0) ~= bt.ERR_INVALID then return 18 end
	if motion.history_set_jitter(&hist, 0.0, inf) ~= bt.ERR_INVALID then return 19 end
	if motion.history_set_jitter(&hist, 2.0, -1.5) ~= bt.OK then return 20 end
	if hist.jitter_x ~= 2.0 or hist.jitter_y ~= -1.5 then return 21 end

	// ---- transactional capture: undersized slot table leaves history untouched ----
	local tiny: [1]motion.Slot
	local h_small: motion.History
	if motion.history_init(&h_small, &tiny[0], 1, 160, 90) ~= bt.OK then return 22 end
	if motion.history_capture(&h_small, &scene, &cam) ~= bt.ERR_OVERFLOW then return 23 end
	if h_small.captured ~= 0 or h_small.frame ~= 0 then return 24 end
	if motion.history_capture(nil, &scene, &cam) ~= bt.ERR_INVALID then return 25 end
	if motion.history_capture(&hist, &scene, nil) ~= bt.ERR_INVALID then return 26 end

	// ---- first capture: previous frame equals the frame just captured ----
	if motion.history_capture(&hist, &scene, &cam) ~= bt.OK then return 27 end
	if hist.captured ~= scene.node_bump or hist.frame ~= 1 then return 28 end
	if not mat4_near(&hist.prev_vp, &cam.vp, 0.0) then return 29 end
	if hist.prev_jitter_x ~= 2.0 or hist.prev_jitter_y ~= -1.5 then return 30 end

	local u: motion.Uniforms
	if motion.node_uniforms(&u, &hist, &scene, id_a, &cam.vp) ~= bt.OK then return 31 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 32 end
	if not near(u.inv_width, 1.0 / 160.0, 0.000001) then return 33 end
	if not near(u.inv_height, 1.0 / 90.0, 0.000001) then return 34 end
	local want_cur: three.Mat4
	local want_prev: three.Mat4
	local got_cur: three.Mat4
	local got_prev: three.Mat4
	three.mat4_mul(&want_cur, &cam.vp, &nodes[id_a as usize].world_mat)
	read_mvp(&u, 0, &got_cur)
	if not mat4_near(&got_cur, &want_cur, 0.0) then return 35 end
	read_mvp(&u, 1, &got_prev)
	if not mat4_near(&got_prev, &want_cur, 0.0) then return 36 end

	local mv: motion.Motion
	local origin: f32x4 = f32x4(0.0, 0.0, 0.0, 1.0)
	if motion.project_motion(&mv, &origin, &u) ~= 1 then return 37 end
	if not near(mv.x, 0.0, 0.000001) or not near(mv.y, 0.0, 0.000001) then return 38 end

	// ---- frame 2: node + camera move, jitter changes ----
	local prev_world: three.Mat4 = nodes[id_a as usize].world_mat
	if scene:set_position(h_a, 0.5, 0.25, 0.0) ~= bt.OK then return 39 end
	cam:set_position(0.25, 0.0, 5.0)
	if motion.history_set_jitter(&hist, 1.0, 0.5) ~= bt.OK then return 40 end
	scene:update_world_matrices()
	local cur_world: three.Mat4 = nodes[id_a as usize].world_mat
	if motion.node_uniforms(&u, &hist, &scene, id_a, &cam.vp) ~= bt.OK then return 41 end
	if u.jitter_x ~= 1.0 or u.jitter_y ~= 0.5 then return 42 end
	if u.prev_jitter_x ~= 2.0 or u.prev_jitter_y ~= -1.5 then return 43 end
	three.mat4_mul(&want_cur, &cam.vp, &cur_world)
	three.mat4_mul(&want_prev, &hist.prev_vp, &prev_world)
	read_mvp(&u, 0, &got_cur)
	if not mat4_near(&got_cur, &want_cur, 0.0) then return 44 end
	read_mvp(&u, 1, &got_prev)
	if not mat4_near(&got_prev, &want_prev, 0.0) then return 45 end
	// Per-node uniform rows must match the current/previous model-space projection
	// of the same local vertex, which is what the shader interpolates.
	if not mat4_near(&want_cur, &want_prev, 1.0) then return 46 end

	local cur_uv: motion.Motion
	local prev_uv: motion.Motion
	local iw: f32 = 1.0 / 160.0
	local ih: f32 = 1.0 / 90.0
	if world_uv(&cur_uv, &want_cur, 0.0, 0.0, 0.0, 1.0, 1.0, 0.5, iw, ih) ~= 1 then return 47 end
	if world_uv(&prev_uv, &want_prev, 0.0, 0.0, 0.0, 1.0, 2.0, -1.5, iw, ih) ~= 1 then return 48 end
	if motion.project_motion(&mv, &origin, &u) ~= 1 then return 49 end
	if not near(mv.x, prev_uv.x - cur_uv.x, 0.00001) then return 50 end
	if not near(mv.y, prev_uv.y - cur_uv.y, 0.00001) then return 51 end
	// Camera and node both moved +x: the image moves left (negative motion.x).
	if not (mv.x < -0.001) then return 52 end

	// ---- a node that moved since the captured frame uses its previous world ----
	if scene:set_position(h_b, -1.0, 0.0, 0.0) ~= bt.OK then return 53 end
	scene:update_world_matrices()
	if motion.node_uniforms(&u, &hist, &scene, id_b, &cam.vp) ~= bt.OK then return 54 end
	three.mat4_mul(&want_cur, &cam.vp, &nodes[id_b as usize].world_mat)
	local b_prev_world: three.Mat4
	three.mat4_identity(&b_prev_world)
	three.mat4_mul(&want_prev, &hist.prev_vp, &b_prev_world)
	read_mvp(&u, 0, &got_cur)
	if not mat4_near(&got_cur, &want_cur, 0.0) then return 55 end
	read_mvp(&u, 1, &got_prev)
	if not mat4_near(&got_prev, &want_prev, 0.0) then return 56 end

	// ---- a node created after the capture has no previous transform: any stale
	// ---- slot entry is cleared and the vector is the invalid sentinel ----
	local h_new = scene:add_mesh(&geo, &mat)
	if h_new == 0 then return 57 end
	local id_new = (h_new & 0xFFFFFFFF) as u32
	if id_new >= 8 then return 57 end
	slots[id_new as usize].gen = 0xBEEF
	slots[id_new as usize].world.m[12] = 99.0
	if scene:set_position(h_new, 0.2, 0.0, 0.0) ~= bt.OK then return 58 end
	scene:update_world_matrices()
	if motion.node_uniforms(&u, &hist, &scene, id_new, &cam.vp) ~= bt.OK then return 59 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 60 end
	if slots[id_new as usize].gen ~= 0 then return 61 end
	three.mat4_mul(&want_cur, &cam.vp, &nodes[id_new as usize].world_mat)
	read_mvp(&u, 0, &got_cur)
	if not mat4_near(&got_cur, &want_cur, 0.0) then return 62 end
	if motion.project_motion(&mv, &origin, &u) ~= 0 then return 63 end
	if mv.x ~= -2.0 or mv.y ~= -2.0 then return 64 end

	// ---- capture frame 2, then recycle node A: a new generation invalidates the
	// ---- stale slot and emits the invalid sentinel instead of reusing its world ----
	if motion.history_capture(&hist, &scene, &cam) ~= bt.OK then return 65 end
	if hist.frame ~= 2 then return 66 end
	if slots[id_a as usize].gen == 0 then return 66 end
	if scene:remove(h_a) ~= bt.OK then return 67 end
	local h_a2 = scene:add_mesh(&geo, &mat)
	if h_a2 == 0 then return 68 end
	if ((h_a2 & 0xFFFFFFFF) as u32) ~= id_a then return 69 end
	if (h_a2 >> 32) == (h_a >> 32) then return 70 end
	scene:update_world_matrices()
	if motion.node_uniforms(&u, &hist, &scene, id_a, &cam.vp) ~= bt.OK then return 71 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 72 end
	if slots[id_a as usize].gen ~= 0 then return 73 end
	three.mat4_mul(&want_cur, &cam.vp, &nodes[id_a as usize].world_mat)
	read_mvp(&u, 0, &got_cur)
	if not mat4_near(&got_cur, &want_cur, 0.0) then return 74 end
	if motion.project_motion(&mv, &origin, &u) ~= 0 then return 75 end
	if mv.x ~= -2.0 or mv.y ~= -2.0 then return 76 end

	// ---- non-mesh, instanced, out-of-range and malformed transforms ----
	local h_g = scene:add_group()
	if h_g == 0 then return 74 end
	local id_g = (h_g & 0xFFFFFFFF) as u32
	if motion.node_uniforms(&u, &hist, &scene, id_g, &cam.vp) ~= bt.ERR_UNSUPPORTED then return 75 end
	local h_i = scene:add_instanced(&geo, &mat, 0x1000, 4)
	if h_i == 0 then return 76 end
	local id_i = (h_i & 0xFFFFFFFF) as u32
	if motion.node_uniforms(&u, &hist, &scene, id_i, &cam.vp) ~= bt.ERR_UNSUPPORTED then return 77 end
	if motion.node_uniforms(&u, &hist, &scene, 9999, &cam.vp) ~= bt.ERR_INVALID then return 78 end
	if motion.node_uniforms(nil, &hist, &scene, id_a, &cam.vp) ~= bt.ERR_INVALID then return 79 end
	if motion.node_uniforms(&u, &hist, &scene, id_a, nil) ~= bt.ERR_INVALID then return 80 end

	nodes[id_a as usize].world_mat.m[12] = 0.5
	if motion.node_uniforms(&u, &hist, &scene, id_a, &cam.vp) ~= bt.ERR_UNSUPPORTED then return 81 end
	nodes[id_a as usize].world_mat.m[12] = 0.0
	nodes[id_a as usize].world_mat.m[0] = nan
	if motion.node_uniforms(&u, &hist, &scene, id_a, &cam.vp) ~= bt.ERR_UNSUPPORTED then return 82 end
	nodes[id_a as usize].world_mat.m[0] = 1.0
	local nan_vp: three.Mat4 = cam.vp
	nan_vp.m[5] = nan
	if motion.node_uniforms(&u, &hist, &scene, id_a, &nan_vp) ~= bt.ERR_INVALID then return 83 end

	local frame_before = hist.frame
	local valid_before = hist.captured
	local saved_gen = slots[id_a as usize].gen
	nodes[id_a as usize].world_mat.m[13] = 0.25
	if motion.history_capture(&hist, &scene, &cam) ~= bt.ERR_UNSUPPORTED then return 84 end
	if hist.frame ~= frame_before or hist.captured ~= valid_before then return 85 end
	if slots[id_a as usize].gen ~= saved_gen then return 86 end
	nodes[id_a as usize].world_mat.m[13] = 0.0

	// capture refuses a non-finite view-projection or nil scene nodes without mutating history
	local bad_cam: three.Camera = cam
	bad_cam.vp.m[3] = inf
	if motion.history_capture(&hist, &scene, &bad_cam) ~= bt.ERR_INVALID then return 87 end
	if hist.frame ~= frame_before then return 88 end
	local empty_scene: three.Scene = { node_bump = 1, ..0 }
	if motion.history_capture(&hist, &empty_scene, &cam) ~= bt.ERR_INVALID then return 150 end
	if motion.node_uniforms(&u, &hist, &empty_scene, 0, &cam.vp) ~= bt.ERR_INVALID then return 151 end
	if hist.frame ~= frame_before then return 152 end

	// ---- resize is a discontinuity only when the size actually changes ----
	if motion.history_resize(&hist, 160, 90) ~= bt.OK then return 89 end
	if hist.captured ~= valid_before then return 90 end
	if motion.history_resize(&hist, 0, 90) ~= bt.ERR_INVALID then return 91 end
	if motion.history_resize(&hist, 320, 90) ~= bt.OK then return 92 end
	if hist.captured ~= 0 or hist.width ~= 320 or hist.height ~= 90 then return 93 end
	if hist.prev_jitter_x ~= 0.0 or hist.prev_jitter_y ~= 0.0 then return 94 end
	for i in 0 ..< 8 do
		if slots[i].gen ~= 0 then return 95 end
	end
	// Invalid history: flags clear and the out-of-viewport sentinel rejects history.
	if motion.node_uniforms(&u, &hist, &scene, id_a, &cam.vp) ~= bt.OK then return 96 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 97 end
	if motion.project_motion(&mv, &origin, &u) ~= 0 then return 98 end
	if mv.x ~= -2.0 or mv.y ~= -2.0 then return 99 end

	// ---- history_reset clears a live history completely ----
	if motion.history_resize(&hist, 160, 90) ~= bt.OK then return 100 end
	if motion.history_capture(&hist, &scene, &cam) ~= bt.OK then return 101 end
	if hist.captured ~= scene.node_bump then return 102 end
	motion.history_reset(&hist)
	if hist.captured ~= 0 then return 103 end
	if hist.prev_jitter_x ~= 0.0 or hist.prev_jitter_y ~= 0.0 then return 104 end
	for i in 0 ..< 8 do
		if slots[i].gen ~= 0 then return 105 end
	end

	// ---- caller-owned temporal targets: distinctness & ping-pong ----
	local t_prev: bt.Texture = { width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	local t_next: bt.Texture = { width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	local t_motion: bt.Texture = { width = 160, height = 90, format = bt.FMT_RGBA32F, ..0 }
	local t_motion16: bt.Texture = { width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	local t_small: bt.Texture = { width = 80, height = 90, format = bt.FMT_RGBA16F, ..0 }
	local t_u8: bt.Texture = { width = 160, height = 90, format = bt.FMT_RGBA8, ..0 }
	local t_other_fmt: bt.Texture = { width = 160, height = 90, format = bt.FMT_RGBA32F, ..0 }
	local tg: motion.Targets
	if motion.targets_set(nil, &t_prev, &t_next, &t_motion) ~= bt.ERR_INVALID then return 106 end
	if motion.targets_set(&tg, nil, &t_next, &t_motion) ~= bt.ERR_INVALID then return 107 end
	if motion.targets_set(&tg, &t_prev, nil, &t_motion) ~= bt.ERR_INVALID then return 108 end
	if motion.targets_set(&tg, &t_prev, &t_next, nil) ~= bt.ERR_INVALID then return 109 end
	if motion.targets_set(&tg, &t_prev, &t_prev, &t_motion) ~= bt.ERR_INVALID then return 110 end
	if motion.targets_set(&tg, &t_prev, &t_next, &t_next) ~= bt.ERR_INVALID then return 111 end
	if motion.targets_set(&tg, &t_prev, &t_next, &t_prev) ~= bt.ERR_INVALID then return 112 end
	if motion.targets_set(&tg, &t_prev, &t_small, &t_motion) ~= bt.ERR_INVALID then return 113 end
	if motion.targets_set(&tg, &t_prev, &t_next, &t_small) ~= bt.ERR_INVALID then return 114 end
	if motion.targets_set(&tg, &t_prev, &t_next, &t_u8) ~= bt.ERR_INVALID then return 115 end
	if motion.targets_set(&tg, &t_prev, &t_next, &t_motion16) ~= bt.OK then return 115 end
	if motion.targets_set(&tg, &t_prev, &t_other_fmt, &t_motion) ~= bt.ERR_INVALID then return 116 end
	if motion.targets_set(&tg, &t_prev, &t_next, &t_motion) ~= bt.OK then return 117 end
	if tg.prev ~= &t_prev or tg.next ~= &t_next or tg.motion ~= &t_motion then return 118 end
	// Value-copied textures sharing gpu_va, cpu_va or handle must also be rejected as aliases.
	local t_gpu_a: bt.Texture = { gpu_va = 0x1000, width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	local t_gpu_b: bt.Texture = { gpu_va = 0x1000, width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	if motion.targets_set(&tg, &t_gpu_a, &t_gpu_b, &t_motion) ~= bt.ERR_INVALID then return 153 end
	local t_cpu_a: bt.Texture = { cpu_va = 0x2000, width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	local t_cpu_b: bt.Texture = { cpu_va = 0x2000, width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	if motion.targets_set(&tg, &t_cpu_a, &t_cpu_b, &t_motion) ~= bt.ERR_INVALID then return 154 end
	local t_hdl_a: bt.Texture = { width = 160, height = 90, format = bt.FMT_RGBA16F, ..0 }
	t_hdl_a.handle.id = 7
	t_hdl_a.handle.gen = 2
	local t_hdl_b: bt.Texture = t_hdl_a
	if motion.targets_set(&tg, &t_hdl_a, &t_hdl_b, &t_motion) ~= bt.ERR_INVALID then return 155 end
	// Transactional flip: malformed bindings leave the struct untouched.
	local flip_prev = tg.prev
	local flip_next = tg.next
	tg.next = tg.prev
	if motion.targets_flip(&tg) ~= bt.ERR_INVALID then return 118 end
	if tg.prev ~= flip_prev or tg.next ~= flip_prev or tg.motion ~= &t_motion then return 118 end
	tg.next = flip_next
	tg.prev = &t_small
	if motion.targets_flip(&tg) ~= bt.ERR_INVALID then return 118 end
	if tg.prev ~= &t_small or tg.next ~= &t_next or tg.motion ~= &t_motion then return 118 end
	tg.prev = flip_prev
	tg.motion = &t_prev
	if motion.targets_flip(&tg) ~= bt.ERR_INVALID then return 118 end
	if tg.prev ~= flip_prev or tg.next ~= flip_next or tg.motion ~= &t_prev then return 118 end
	tg.motion = &t_motion
	if motion.targets_flip(&tg) ~= bt.OK then return 119 end
	if tg.prev ~= &t_next or tg.next ~= &t_prev or tg.motion ~= &t_motion then return 120 end
	if motion.targets_flip(&tg) ~= bt.OK then return 121 end
	if tg.prev ~= &t_prev or tg.next ~= &t_next then return 122 end
	if motion.targets_flip(nil) ~= bt.ERR_INVALID then return 123 end

	// ---- project_motion reference: jitter, perspective and behind-camera cases ----
	local uu: motion.Uniforms = { ..0 }
	local id_m: three.Mat4
	three.mat4_identity(&id_m)
	write_mvp(&uu, 0, &id_m)
	write_mvp(&uu, 1, &id_m)
	uu.inv_width = 1.0 / 160.0
	uu.inv_height = 1.0 / 90.0
	uu.flags = motion.FLAG_VALID
	uu.jitter_x = 4.0
	uu.jitter_y = -2.0
	uu.prev_jitter_x = -4.0
	uu.prev_jitter_y = 2.0
	// Motion is previous UV minus current UV, so jitter-only motion is -2 * jitter / size.
	if motion.project_motion(&mv, &origin, &uu) ~= 1 then return 124 end
	if not near(mv.x, -8.0 / 160.0, 0.00001) then return 125 end
	if not near(mv.y, 4.0 / 90.0, 0.00001) then return 126 end
	uu.jitter_x = 0.0
	uu.jitter_y = 0.0
	uu.prev_jitter_x = 0.0
	uu.prev_jitter_y = 0.0
	if motion.project_motion(&mv, &origin, &uu) ~= 1 then return 127 end
	if not near(mv.x, 0.0, 0.0) or not near(mv.y, 0.0, 0.0) then return 128 end

	// Behind either camera: no meaningful motion, out is the sentinel.
	local sx: f32 = -2.0
	local sy: f32 = -2.0
	local flipped: three.Mat4 = id_m
	flipped.m[15] = -1.0
	write_mvp(&uu, 0, &flipped)
	if motion.project_motion(&mv, &origin, &uu) ~= 0 then return 129 end
	if mv.x ~= sx or mv.y ~= sy then return 130 end
	write_mvp(&uu, 0, &id_m)
	write_mvp(&uu, 1, &flipped)
	if motion.project_motion(&mv, &origin, &uu) ~= 0 then return 131 end
	if mv.x ~= sx or mv.y ~= sy then return 132 end
	write_mvp(&uu, 1, &id_m)
	uu.flags = 0
	if motion.project_motion(&mv, &origin, &uu) ~= 0 then return 133 end
	if mv.x ~= sx or mv.y ~= sy then return 133 end
	uu.flags = motion.FLAG_VALID
	if motion.project_motion(nil, &origin, &uu) ~= 0 then return 134 end
	if motion.project_motion(&mv, nil, &uu) ~= 0 then return 135 end
	if mv.x ~= sx or mv.y ~= sy then return 135 end
	if motion.project_motion(&mv, &origin, nil) ~= 0 then return 136 end
	if mv.x ~= sx or mv.y ~= sy then return 136 end
	local nan_pos: f32x4 = f32x4(nan, 0.0, 0.0, 1.0)
	if motion.project_motion(&mv, &nan_pos, &uu) ~= 0 then return 156 end
	if mv.x ~= sx or mv.y ~= sy then return 157 end

	// Perspective camera moved in x: compare against the independent UV projection.
	local cam_prev: three.Mat4
	local cam_cur: three.Mat4
	local view_m: three.Mat4
	local proj_m: three.Mat4
	local eye: three.Vec3 = { x = 0.0, y = 0.0, z = 5.0 }
	local tgt: three.Vec3 = { x = 0.0, y = 0.0, z = 0.0 }
	local upv: three.Vec3 = { x = 0.0, y = 1.0, z = 0.0 }
	three.mat4_perspective(&proj_m, 60.0, 1.5, 0.1, 100.0)
	three.mat4_look_at(&view_m, &eye, &tgt, &upv)
	three.mat4_mul(&cam_prev, &proj_m, &view_m)
	eye.x = 0.75
	three.mat4_look_at(&view_m, &eye, &tgt, &upv)
	three.mat4_mul(&cam_cur, &proj_m, &view_m)
	write_mvp(&uu, 0, &cam_cur)
	write_mvp(&uu, 1, &cam_prev)
	uu.jitter_x = 1.5
	uu.jitter_y = -0.75
	uu.prev_jitter_x = 2.25
	uu.prev_jitter_y = 0.5
	local px: f32 = 0.35
	local py: f32 = -0.2
	local pz: f32 = 0.1
	local p4: f32x4 = f32x4(px, py, pz, 1.0)
	if world_uv(&cur_uv, &cam_cur, px, py, pz, 1.0, 1.5, -0.75, iw, ih) ~= 1 then return 137 end
	if world_uv(&prev_uv, &cam_prev, px, py, pz, 1.0, 2.25, 0.5, iw, ih) ~= 1 then return 138 end
	if motion.project_motion(&mv, &p4, &uu) ~= 1 then return 139 end
	if not near(mv.x, prev_uv.x - cur_uv.x, 0.00001) then return 140 end
	if not near(mv.y, prev_uv.y - cur_uv.y, 0.00001) then return 141 end

	// Reverse-Z rewrites only the projection's z row (as Camera.update does):
	// the motion vector must be bit-for-bit the same.
	local r_cur: three.Mat4 = cam_cur
	local r_prev: three.Mat4 = cam_prev
	r_cur.m[8] = r_cur.m[12] - r_cur.m[8]
	r_cur.m[9] = r_cur.m[13] - r_cur.m[9]
	r_cur.m[10] = r_cur.m[14] - r_cur.m[10]
	r_cur.m[11] = r_cur.m[15] - r_cur.m[11]
	r_prev.m[8] = r_prev.m[12] - r_prev.m[8]
	r_prev.m[9] = r_prev.m[13] - r_prev.m[9]
	r_prev.m[10] = r_prev.m[14] - r_prev.m[10]
	r_prev.m[11] = r_prev.m[15] - r_prev.m[11]
	write_mvp(&uu, 0, &r_cur)
	write_mvp(&uu, 1, &r_prev)
	local rmv: motion.Motion
	if motion.project_motion(&rmv, &p4, &uu) ~= 1 then return 142 end
	if rmv.x ~= mv.x or rmv.y ~= mv.y then return 143 end

	// Orthographic cameras reproject through the same matrices.
	local ortho_proj: three.Mat4
	local od: three.OrthoDesc = { left = -2.0, right = 2.0, bottom = -2.0, top = 2.0, near_z = 0.1, far_z = 50.0 }
	three.mat4_orthographic(&ortho_proj, &od)
	eye.x = 0.0
	three.mat4_look_at(&view_m, &eye, &tgt, &upv)
	three.mat4_mul(&cam_prev, &ortho_proj, &view_m)
	eye.x = 0.5
	tgt.x = 0.5
	three.mat4_look_at(&view_m, &eye, &tgt, &upv)
	three.mat4_mul(&cam_cur, &ortho_proj, &view_m)
	write_mvp(&uu, 0, &cam_cur)
	write_mvp(&uu, 1, &cam_prev)
	if world_uv(&cur_uv, &cam_cur, px, py, pz, 1.0, 1.5, -0.75, iw, ih) ~= 1 then return 144 end
	if world_uv(&prev_uv, &cam_prev, px, py, pz, 1.0, 2.25, 0.5, iw, ih) ~= 1 then return 145 end
	if motion.project_motion(&mv, &p4, &uu) ~= 1 then return 146 end
	if not near(mv.x, prev_uv.x - cur_uv.x, 0.00001) then return 147 end
	if not near(mv.y, prev_uv.y - cur_uv.y, 0.00001) then return 148 end
	// Ortho camera +0.5 x with a static point drifts the image by +0.5 / 4 in u
	// (the object slides left, so its previous UV is the larger one), on top of
	// the jitter delta (2.25 - 1.5) texels.
	if not near(mv.x, 0.125 + 0.75 * iw, 0.00001) then return 149 end

	// Parent-child hierarchy + mirrored scale (-1, 1, 1) rigid motion.
	if scene:set_parent(h_b, h_g) ~= bt.OK then return 158 end
	if scene:set_position(h_g, 0.0, 0.0, 0.0) ~= bt.OK then return 159 end
	if scene:set_position(h_b, 0.25, 0.0, 0.0) ~= bt.OK then return 160 end
	if scene:set_scale(h_b, -1.0, 1.0, 1.0) ~= bt.OK then return 161 end
	if motion.history_set_jitter(&hist, 0.0, 0.0) ~= bt.OK then return 162 end
	if motion.history_capture(&hist, &scene, &cam) ~= bt.OK then return 163 end
	if scene:set_position(h_g, 0.5, 0.0, 0.0) ~= bt.OK then return 164 end
	scene:update_world_matrices()
	if motion.node_uniforms(&u, &hist, &scene, id_b, &cam.vp) ~= bt.OK then return 165 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 166 end
	local child_pt: f32x4 = f32x4(0.1, 0.0, 0.0, 1.0)
	if motion.project_motion(&mv, &child_pt, &u) ~= 1 then return 167 end
	three.mat4_mul(&want_cur, &cam.vp, &nodes[id_b as usize].world_mat)
	three.mat4_mul(&want_prev, &hist.prev_vp, &slots[id_b as usize].world)
	if world_uv(&cur_uv, &want_cur, 0.1, 0.0, 0.0, 1.0, 0.0, 0.0, iw, ih) ~= 1 then return 168 end
	if world_uv(&prev_uv, &want_prev, 0.1, 0.0, 0.0, 1.0, 0.0, 0.0, iw, ih) ~= 1 then return 169 end
	if not near(mv.x, prev_uv.x - cur_uv.x, 0.00001) then return 170 end
	if not near(mv.y, prev_uv.y - cur_uv.y, 0.00001) then return 171 end

	// ---- Deformable per-vertex motion reference (DeformVertex path) ----
	write_mvp(&uu, 0, &cam_cur)
	write_mvp(&uu, 1, &cam_prev)
	uu.jitter_x = 0.75
	uu.jitter_y = -0.25
	uu.prev_jitter_x = 1.0
	uu.prev_jitter_y = 0.5
	uu.inst_inv_width = 0.0
	uu.prev_inst_inv_width = 0.0
	uu.flags = motion.FLAG_VALID
	local dcur: f32x4 = f32x4(0.35, -0.2, 0.1, 1.0)
	local dprev: f32x4 = f32x4(0.5, -0.05, 0.1, 1.0)
	local dmv: motion.Motion
	if world_uv(&cur_uv, &cam_cur, 0.35, -0.2, 0.1, 1.0, 0.75, -0.25, iw, ih) ~= 1 then return 172 end
	if world_uv(&prev_uv, &cam_prev, 0.5, -0.05, 0.1, 1.0, 1.0, 0.5, iw, ih) ~= 1 then return 173 end
	if motion.project_deform_motion(&dmv, &dcur, &dprev, &uu) ~= 1 then return 174 end
	if not near(dmv.x, prev_uv.x - cur_uv.x, 0.00001) then return 175 end
	if not near(dmv.y, prev_uv.y - cur_uv.y, 0.00001) then return 176 end
	// Equal previous position reduces to rigid project_motion bit-for-bit.
	local drigid: motion.Motion
	if motion.project_motion(&drigid, &dcur, &uu) ~= 1 then return 177 end
	if motion.project_deform_motion(&dmv, &dcur, &dcur, &uu) ~= 1 then return 178 end
	if dmv.x ~= drigid.x or dmv.y ~= drigid.y then return 179 end
	// A pure per-vertex deformation moves the vertex off its rigid prediction.
	if motion.project_deform_motion(&dmv, &dcur, &dprev, &uu) ~= 1 then return 180 end
	if near(dmv.x, drigid.x, 0.00001) and near(dmv.y, drigid.y, 0.00001) then return 181 end
	// Invalid history, behind-camera, nil and non-finite inputs emit the sentinel.
	local uu_bad = uu
	uu_bad.flags = 0
	if motion.project_deform_motion(&dmv, &dcur, &dprev, &uu_bad) ~= 0 then return 185 end
	if dmv.x ~= sx or dmv.y ~= sy then return 186 end
	local behind_m: three.Mat4 = id_m
	behind_m.m[15] = -1.0
	write_mvp(&uu, 1, &behind_m)
	if motion.project_deform_motion(&dmv, &dcur, &dprev, &uu) ~= 0 then return 187 end
	if dmv.x ~= sx or dmv.y ~= sy then return 188 end
	write_mvp(&uu, 1, &cam_prev)
	if motion.project_deform_motion(nil, &dcur, &dprev, &uu) ~= 0 then return 189 end
	if motion.project_deform_motion(&dmv, nil, &dprev, &uu) ~= 0 then return 190 end
	if motion.project_deform_motion(&dmv, &dcur, nil, &uu) ~= 0 then return 191 end
	if motion.project_deform_motion(&dmv, &dcur, &dprev, nil) ~= 0 then return 192 end
	if dmv.x ~= sx or dmv.y ~= sy then return 193 end
	local dprev_nan: f32x4 = f32x4(nan, 0.0, 0.0, 1.0)
	if motion.project_deform_motion(&dmv, &dcur, &dprev_nan, &uu) ~= 0 then return 194 end
	if dmv.x ~= sx or dmv.y ~= sy then return 195 end

	// ---- Per-instance motion uniforms & CPU reference ----
	local ipair: three.ShaderPair = { ..0 }
	local imat: three.Material = { programs = &ipair, ..0 }
	local igeo: three.Geometry = { ..0 }
	local inodes: [4]three.SceneNode
	local iscene: three.Scene
	if iscene:init(&inodes[0], 4, nil, 0) ~= bt.OK then return 196 end
	local hint = iscene:add_instanced(&igeo, &imat, 0x1000, 4)
	if hint == 0 then return 197 end
	local iid = (hint & 0xFFFFFFFF) as u32
	local islots: [4]motion.Slot
	local ihist: motion.History
	if motion.history_init(&ihist, &islots[0], 4, 160, 90) ~= bt.OK then return 198 end
	// An indirect instanced node without an instance map participates in no pass.
	if motion.node_uniforms(&u, &ihist, &iscene, iid, &cam.vp) ~= bt.ERR_UNSUPPORTED then return 199 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, iid, &cam.vp, 4) ~= bt.ERR_UNSUPPORTED then return 200 end
	if three.node_set_instance_map(&iscene, hint, 0x2000, 4) ~= bt.OK then return 201 end
	// node_uniforms still rejects instance-mapped nodes.
	if motion.node_uniforms(&u, &ihist, &iscene, iid, &cam.vp) ~= bt.ERR_UNSUPPORTED then return 202 end
	// Before capture: rows carry the current VP and history is invalid.
	if motion.instanced_uniforms(&u, &ihist, &iscene, iid, &cam.vp, 4) ~= bt.OK then return 203 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 204 end
	if not near(u.inst_inv_width, 0.25, 0.000001) then return 205 end
	if not near(u.prev_inst_inv_width, 0.25, 0.000001) then return 206 end
	read_mvp(&u, 0, &got_cur)
	if not mat4_near(&got_cur, &cam.vp, 0.0) then return 207 end
	read_mvp(&u, 1, &got_prev)
	if not mat4_near(&got_prev, &cam.vp, 0.0) then return 208 end
	if motion.project_instanced_motion(&mv, &origin, &id_m, &id_m, &u) ~= 0 then return 209 end
	if mv.x ~= sx or mv.y ~= sy then return 210 end
	// Capture records the instance-map width per node.
	if motion.history_capture(&ihist, &iscene, &cam) ~= bt.OK then return 211 end
	if islots[iid].inst_width ~= 4 then return 212 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, iid, &cam.vp, 4) ~= bt.OK then return 213 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 214 end
	read_mvp(&u, 0, &got_cur)
	if not mat4_near(&got_cur, &cam.vp, 0.0) then return 215 end
	read_mvp(&u, 1, &got_prev)
	if not mat4_near(&got_prev, &ihist.prev_vp, 0.0) then return 216 end
	if iscene:set_visible(hint, 0) ~= bt.OK then return 271 end
	if motion.history_capture(&ihist, &iscene, &cam) ~= bt.OK then return 272 end
	if iscene:set_visible(hint, 1) ~= bt.OK then return 273 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, iid, &cam.vp, 4) ~= bt.OK or u.flags ~= 0 then return 274 end
	if motion.history_capture(&ihist, &iscene, &cam) ~= bt.OK then return 275 end
	// A previous-map width mismatch invalidates and clears the slot.
	if motion.instanced_uniforms(&u, &ihist, &iscene, iid, &cam.vp, 8) ~= bt.OK then return 217 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 218 end
	if islots[iid].gen ~= 0 or islots[iid].inst_width ~= 0 then return 219 end
	if motion.history_capture(&ihist, &iscene, &cam) ~= bt.OK then return 220 end
	// Changing the node's instance-map width also invalidates history.
	if three.node_set_instance_map(&iscene, hint, 0x2000, 8) ~= bt.OK then return 221 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, iid, &cam.vp, 8) ~= bt.OK then return 222 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 223 end
	if not near(u.inst_inv_width, 0.125, 0.000001) then return 224 end
	// A mesh node may switch between rigid and instance-mapped motion.
	local h_mesh = iscene:add_mesh(&igeo, &imat)
	if h_mesh == 0 then return 225 end
	local id_mesh = (h_mesh & 0xFFFFFFFF) as u32
	if motion.history_capture(&ihist, &iscene, &cam) ~= bt.OK then return 226 end
	if islots[id_mesh].inst_width ~= 0 then return 227 end
	if islots[iid].inst_width ~= 8 then return 228 end
	if motion.node_uniforms(&u, &ihist, &iscene, id_mesh, &cam.vp) ~= bt.OK then return 229 end
	if three.node_set_instance_map(&iscene, h_mesh, 0x2000, 2) ~= bt.OK then return 230 end
	if motion.node_uniforms(&u, &ihist, &iscene, id_mesh, &cam.vp) ~= bt.ERR_UNSUPPORTED then return 231 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, id_mesh, &cam.vp, 2) ~= bt.OK then return 232 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 233 end
	if motion.history_capture(&ihist, &iscene, &cam) ~= bt.OK then return 234 end
	if islots[id_mesh].inst_width ~= 2 then return 235 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, id_mesh, &cam.vp, 2) ~= bt.OK then return 236 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 237 end
	// Argument validation mirrors node_uniforms.
	if motion.instanced_uniforms(nil, &ihist, &iscene, iid, &cam.vp, 8) ~= bt.ERR_INVALID then return 238 end
	if motion.instanced_uniforms(&u, nil, &iscene, iid, &cam.vp, 8) ~= bt.ERR_INVALID then return 239 end
	if motion.instanced_uniforms(&u, &ihist, nil, iid, &cam.vp, 8) ~= bt.ERR_INVALID then return 240 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, iid, nil, 8) ~= bt.ERR_INVALID then return 241 end
	if motion.instanced_uniforms(&u, &ihist, &iscene, 9999, &cam.vp, 8) ~= bt.ERR_INVALID then return 242 end
	local h_ig = iscene:add_group()
	if h_ig == 0 then return 243 end
	local id_ig = (h_ig & 0xFFFFFFFF) as u32
	if motion.instanced_uniforms(&u, &ihist, &iscene, id_ig, &cam.vp, 8) ~= bt.ERR_UNSUPPORTED then return 244 end
	// CPU reference: each instance projects its own current/previous world rows.
	write_mvp(&uu, 0, &cam_cur)
	write_mvp(&uu, 1, &cam_prev)
	uu.flags = motion.FLAG_VALID
	uu.jitter_x = 0.75
	uu.jitter_y = -0.25
	uu.prev_jitter_x = 1.0
	uu.prev_jitter_y = 0.5
	uu.inst_inv_width = 0.5
	uu.prev_inst_inv_width = 0.5
	local i_cur: three.Mat4 = id_m
	i_cur.m[3] = 0.25
	i_cur.m[7] = -0.5
	local i_prev: three.Mat4 = id_m
	i_prev.m[3] = -0.25
	i_prev.m[7] = 0.5
	local ipt: f32x4 = f32x4(0.1, -0.2, 0.0, 1.0)
	if world_uv(&cur_uv, &cam_cur, 0.35, -0.7, 0.0, 1.0, 0.75, -0.25, iw, ih) ~= 1 then return 244 end
	if world_uv(&prev_uv, &cam_prev, -0.15, 0.3, 0.0, 1.0, 1.0, 0.5, iw, ih) ~= 1 then return 245 end
	if motion.project_instanced_motion(&mv, &ipt, &i_cur, &i_prev, &uu) ~= 1 then return 246 end
	if not near(mv.x, prev_uv.x - cur_uv.x, 0.00001) then return 247 end
	if not near(mv.y, prev_uv.y - cur_uv.y, 0.00001) then return 248 end
	// Missing instance widths, invalid flags, non-affine rows and nils sentinel.
	local uu_inst_bad = uu
	uu_inst_bad.inst_inv_width = 0.0
	if motion.project_instanced_motion(&mv, &ipt, &i_cur, &i_prev, &uu_inst_bad) ~= 0 then return 249 end
	if mv.x ~= sx or mv.y ~= sy then return 250 end
	uu_inst_bad = uu
	uu_inst_bad.prev_inst_inv_width = 0.0
	if motion.project_instanced_motion(&mv, &ipt, &i_cur, &i_prev, &uu_inst_bad) ~= 0 then return 251 end
	uu_inst_bad = uu
	uu_inst_bad.flags = 0
	if motion.project_instanced_motion(&mv, &ipt, &i_cur, &i_prev, &uu_inst_bad) ~= 0 then return 252 end
	if mv.x ~= sx or mv.y ~= sy then return 253 end
	local i_cur_bad: three.Mat4 = i_cur
	i_cur_bad.m[15] = 2.0
	if motion.project_instanced_motion(&mv, &ipt, &i_cur_bad, &i_prev, &uu) ~= 0 then return 254 end
	if motion.project_instanced_motion(&mv, &ipt, &i_cur, &i_prev, nil) ~= 0 then return 255 end
	if mv.x ~= sx or mv.y ~= sy then return 173 end
	if motion.project_instanced_motion(nil, &ipt, &i_cur, &i_prev, &uu) ~= 0 then return 174 end
	if motion.project_instanced_motion(&mv, nil, &i_cur, &i_prev, &uu) ~= 0 then return 175 end
	return 0
end
MOTION_API_HYDRO_EOF
"$HYDRO" compile --reproducible "$TMP/motion_api.hydro" -o "$TMP/prog.asm"

cat > "$TMP/motion_api_harness.asm" <<'MOTION_API_HARNESS_EOF'
// Dual-arch Linux ELF64 runner for the Hydro-compiled motion API test.
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.asm" as three
import "std/bifrost/motion.asm" as motion

org 0x400000
emit elf.wx(entry=_start, text_end=file_end, mem_end=file_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		invoke osproc.exit
	end

include once "prog.asm"

emit osproc.text
emit motion.text
emit three.text
emit bf.core
emit bf.swapchain
emit bf.gfx
align 4096
file_end:
MOTION_API_HARNESS_EOF
"$SAPPHIRE" build --target sysv_x64 -I "$TMP" "$TMP/motion_api_harness.asm" -o "$TMP/motion_api_x64"
chmod +x "$TMP/motion_api_x64"
if [ "$X64_CAN_RUN" -eq 0 ]; then
	echo 'SKIP: x86-64 runtime unavailable'
elif run_x64 "$TMP/motion_api_x64"; then :; else
	rc=$?
	echo "FAIL: motion API test failed on x86-64 (exit $rc)"
	exit 1
fi
"$SAPPHIRE" build --target aapcs64 -I "$TMP" "$TMP/motion_api_harness.asm" -o "$TMP/motion_api_a64"
chmod +x "$TMP/motion_api_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$A64_QEMU" ]; then
	if run_a64 "$TMP/motion_api_a64"; then :; else
		rc=$?
		echo "FAIL: motion API test failed on aarch64 (exit $rc)"
		exit 1
	fi
fi
echo "  PASS: history lifecycle, transactional capture, per-node uniforms, targets, CPU reference"

echo "=== 5. Live CPU motion pass + temporal_fs resolve: exact motion and history reset ==="
cat > "$TMP/motion_render.hydro" <<'MOTION_RENDER_HYDRO_EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.asm" as three
import "std/bifrost/motion.asm" as motion
import "std/bifrost/shaders.asm" as sh

const WIDTH: u32 = 32
const HEIGHT: u32 = 32

// Shader programs the live motion passes draw with.
export struct Programs
	motion_vs: bt.Program
	motion_fs: bt.Program
	deform_vs: bt.Program
	inst_vs: bt.Program
	post_vs: bt.Program
	temporal_fs: bt.Program
end
const assert(sizeof(Programs) == 384)

region text

function near(a: f32, b: f32, eps: f32): bool
	local d = a - b
	if d < 0.0 then d = -d end
	return d <= eps
end

function texel_u(x: u32): f32
	return ((x as f32) + 0.5) * (1.0 / (WIDTH as f32))
end

function texel_v(y: u32): f32
	return ((y as f32) + 0.5) * (1.0 / (HEIGHT as f32))
end

function quad_vert(vp: *f32, i: u32, x: f32, y: f32)
	local b = (i as usize) * 4
	vp[b + 0] = x
	vp[b + 1] = y
	vp[b + 2] = 0.0
	vp[b + 3] = 1.0
end

// Two CCW triangles covering [-1, 1] x [-1, 1] in the z = 0 plane.
function write_quad(vp: *f32)
	quad_vert(vp, 0, -1.0, -1.0)
	quad_vert(vp, 1, 1.0, -1.0)
	quad_vert(vp, 2, 1.0, 1.0)
	quad_vert(vp, 3, -1.0, -1.0)
	quad_vert(vp, 4, 1.0, 1.0)
	quad_vert(vp, 5, -1.0, 1.0)
end

// Fullscreen triangle for `post_vs` (48-byte vertex stride).
function write_fullscreen(vs: *three.Vertex)
	vs[0] = { px = -1.0, py = -1.0, pz = 0.0, pw = 1.0, nx = 0.0, ny = 0.0, nz = 1.0, nw = 1.0, u = 0.0, v = 1.0, cr = 1.0, cg = 1.0 }
	vs[1] = { px = 3.0, py = -1.0, pz = 0.0, pw = 1.0, nx = 0.0, ny = 0.0, nz = 1.0, nw = 1.0, u = 2.0, v = 1.0, cr = 1.0, cg = 1.0 }
	vs[2] = { px = -1.0, py = 3.0, pz = 0.0, pw = 1.0, nx = 0.0, ny = 0.0, nz = 1.0, nw = 1.0, u = 0.0, v = -1.0, cr = 1.0, cg = 1.0 }
end

// Perspective camera 5 units from the z = 0 plane, aimed straight down -Z.
function set_camera(cam: *three.Camera, eye_x: f32)
	local proj: three.Mat4
	local view: three.Mat4
	three.mat4_perspective(&proj, 60.0, 1.0, 0.1, 100.0)
	local eye: three.Vec3 = { x = eye_x, y = 0.0, z = 5.0 }
	local tgt: three.Vec3 = { x = eye_x, y = 0.0, z = 0.0 }
	local up: three.Vec3 = { x = 0.0, y = 1.0, z = 0.0 }
	three.mat4_look_at(&view, &eye, &tgt, &up)
	three.camera_set_matrices(cam, &view, &proj)
end

// UV gradient (u, v, 0, 1) per texel: linear in both axes, so bilinear sampling
// returns the exact UV at any offset and the temporal neighborhood clamp stays
// inside one texel.
function fill_gradient(tex: *const bt.Texture)
	for y in 0 ..< HEIGHT do
		for x in 0 ..< WIDTH do
			local base = tex.cpu_va + (y as u64) * (tex.pitch as u64) + (x as u64) * 16
			local p = base as *f32
			p[0] = texel_u(x)
			p[1] = texel_v(y)
			p[2] = 0.0
			p[3] = 1.0
		end
	end
end

function fill_constant(tex: *const bt.Texture, r: f32, g: f32, b: f32, a: f32)
	for y in 0 ..< HEIGHT do
		for x in 0 ..< WIDTH do
			local base = tex.cpu_va + (y as u64) * (tex.pitch as u64) + (x as u64) * 16
			local p = base as *f32
			p[0] = r
			p[1] = g
			p[2] = b
			p[3] = a
		end
	end
end

function read_texel(tex: *const bt.Texture, x: u32, y: u32, out: *f32)
	local base = tex.cpu_va + (y as u64) * (tex.pitch as u64) + (x as u64) * 16
	local p = base as *const f32
	out[0] = p[0]
	out[1] = p[1]
	out[2] = p[2]
	out[3] = p[3]
end

function submit(dev: *bt.Device, cmd: *bt.Cmd): i32
	if bf.barrier(cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 6 end
	if bf.finish(cmd) ~= bt.OK then return 7 end
	local fence: bt.Fence
	if bf.submit(dev, bt.QUEUE_GFX, cmd, &fence) ~= bt.OK then return 8 end
	if bf.wait(dev, &fence, 1000000000) ~= bt.OK then return 9 end
	return 0
end

function render_motion(dev: *bt.Device, cmd: *bt.Cmd, ib: *const bt.Buffer, pipe: *const bt.Handle, vb_va: u64, dst: *const bt.Texture, u: *const motion.Uniforms, stride: u32, instances: u32, first_instance: u32, table_va: u64, bind_count: u32): i32
	if bf.begin(dev, cmd, ib) ~= bt.OK then return 1 end
	local pass: bt.Pass = { color_count = 1, ..0 }
	if motion.attachment(&pass.color[0], dst) ~= bt.OK then return 10 end
	pass.vp.w = WIDTH
	pass.vp.h = HEIGHT
	if bf.begin_pass(cmd, &pass) ~= bt.OK then return 2 end
	if bf.constants(cmd, bt.STAGE_ALL_GFX, u as *const u8, motion.UNIFORM_BYTES) ~= bt.OK then return 3 end
	local dr: bt.Draw = {
		pipeline = pipe.*,
		vb_va = vb_va,
		count = 6,
		instances = instances,
		first_instance = first_instance,
		vb_stride = stride,
		tex_table_va = table_va,
		binding_count = bind_count,
		..0
	}
	if bf.draw(cmd, &dr) ~= bt.OK then return 4 end
	if bf.end_pass(cmd) ~= bt.OK then return 5 end
	return submit(dev, cmd)
end

function render_resolve(dev: *bt.Device, cmd: *bt.Cmd, ib: *const bt.Buffer, pipe: *const bt.Handle, vb_va: u64, table_va: u64, dst: *const bt.Texture, u: *const sh.TemporalUniforms): i32
	if bf.begin(dev, cmd, ib) ~= bt.OK then return 1 end
	local pass: bt.Pass = { color_count = 1, ..0 }
	pass.color[0].tex = dst.handle
	pass.color[0].load = bt.LOAD_CLEAR
	pass.color[0].store = bt.STORE_KEEP
	pass.vp.w = WIDTH
	pass.vp.h = HEIGHT
	if bf.begin_pass(cmd, &pass) ~= bt.OK then return 2 end
	if bf.constants(cmd, bt.STAGE_ALL_GFX, u as *const u8, sizeof(sh.TemporalUniforms) as u32) ~= bt.OK then return 3 end
	local dr: bt.Draw = {
		pipeline = pipe.*,
		vb_va = vb_va,
		count = 3,
		instances = 1,
		vb_stride = three.VERTEX_STRIDE,
		tex_table_va = table_va,
		binding_count = 3,
		..0
	}
	if bf.draw(cmd, &dr) ~= bt.OK then return 4 end
	if bf.end_pass(cmd) ~= bt.OK then return 5 end
	return submit(dev, cmd)
end

// Every interior pixel must carry the same motion vector: the quad lies in a
// plane of constant depth, so previous-minus-current UV motion is uniform.
function expect_motion(tex: *const bt.Texture, want_x: f32, want_y: f32, want_valid: f32, code: i32): i32
	local t: [4]f32
	read_texel(tex, 16, 16, &t[0])
	if not near(t[0], want_x, 0.00002) then return code end
	if not near(t[1], want_y, 0.00002) then return code end
	if not near(t[2], 0.0, 0.000001) then return code end
	if not near(t[3], want_valid, 0.000001) then return code end
	read_texel(tex, 16, 14, &t[0])
	if not near(t[0], want_x, 0.00002) or not near(t[1], want_y, 0.00002) then return code end
	if not near(t[3], want_valid, 0.000001) then return code end
	read_texel(tex, 18, 13, &t[0])
	if not near(t[0], want_x, 0.00002) or not near(t[1], want_y, 0.00002) then return code end
	if not near(t[3], want_valid, 0.000001) then return code end
	// Outside the quad the pass clear color must survive untouched.
	read_texel(tex, 2, 2, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 then return code end
	if t[2] ~= 0.0 or t[3] ~= 0.0 then return code end
	return 0
end

export function run_motion_render(arena: u64, ops: u64, progs: *const Programs): i32
	local dev: bt.Device = { ..0 }
	local dd: bt.DeviceDesc = {
		mem = arena,
		mem_bytes = 65536,
		power = bt.POWER_LOW,
		flags = bt.DEV_FLAG_REQUIRE_GFX,
		..0
	}
	if bf.open_ops(&dev, &dd, ops as *const bt.DriverOps) ~= bt.OK then return 1 end

	local vb: bt.Slab
	if bf.alloc_slab(&dev, 4096, bt.MEM_UPLOAD, &vb) ~= bt.OK then return 2 end
	write_quad(vb.cpu_va as *f32)

	local fs_slab: bt.Slab
	if bf.alloc_slab(&dev, 4096, bt.MEM_UPLOAD, &fs_slab) ~= bt.OK then return 3 end
	write_fullscreen(fs_slab.cpu_va as *three.Vertex)

	local ib_slab: bt.Slab
	if bf.alloc_slab(&dev, 131072, bt.MEM_UPLOAD, &ib_slab) ~= bt.OK then return 4 end
	local ib: bt.Buffer
	if bf.slice_buffer(&ib_slab, 0, 131072, &ib) ~= bt.OK then return 5 end

	local tbl_slab: bt.Slab
	if bf.alloc_slab(&dev, 512, bt.MEM_UPLOAD, &tbl_slab) ~= bt.OK then return 6 end
	local tbl: bt.Buffer
	if bf.slice_buffer(&tbl_slab, 0, 512, &tbl) ~= bt.OK then return 7 end

	local tex: bt.Texture
	local td: bt.TextureDesc = { width = WIDTH, height = HEIGHT, format = bt.FMT_RGBA32F, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&dev, &td, &tex) ~= bt.OK then return 8 end
	local cur: bt.Texture
	if bf.new_texture(&dev, &td, &cur) ~= bt.OK then return 9 end
	local hist: bt.Texture
	if bf.new_texture(&dev, &td, &hist) ~= bt.OK then return 10 end
	local out_tex: bt.Texture
	if bf.new_texture(&dev, &td, &out_tex) ~= bt.OK then return 11 end
	fill_gradient(&cur)
	fill_gradient(&hist)

	// The live temporal read set must satisfy the module's distinctness contract:
	// history sampled at slot 1, resolve output written to its own texture, motion
	// at slot 2, then a ping-pong flip so the resolved frame becomes next history.
	local tg: motion.Targets
	if motion.targets_set(&tg, &hist, &out_tex, &tex) ~= bt.OK then return 45 end
	if motion.targets_set(&tg, &out_tex, &out_tex, &tex) ~= bt.ERR_INVALID then return 46 end
	if motion.targets_set(&tg, &hist, &out_tex, &hist) ~= bt.ERR_INVALID then return 47 end
	if motion.targets_flip(&tg) ~= bt.OK then return 48 end
	if tg.prev ~= &out_tex or tg.next ~= &hist or tg.motion ~= &tex then return 49 end

	local pipe: bt.Handle
	local gd: bt.GfxDesc = {
		vs = progs.motion_vs,
		fs = progs.motion_fs,
		color_count = 1,
		depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE,
		vb_stride = 16,
		..0
	}
	gd.color_fmt[0] = bt.FMT_RGBA32F
	if bf.new_gfx(&dev, &gd, &pipe) ~= bt.OK then return 12 end

	local resolve: bt.Handle
	local rd: bt.GfxDesc = {
		vs = progs.post_vs,
		fs = progs.temporal_fs,
		color_count = 1,
		depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE,
		vb_stride = three.VERTEX_STRIDE,
		..0
	}
	rd.color_fmt[0] = bt.FMT_RGBA32F
	if bf.new_gfx(&dev, &rd, &resolve) ~= bt.OK then return 13 end

	// Temporal read set: slot 0 current, slot 1 history, slot 2 motion (shaders.temporal_fs).
	local slots: [3]bt.TexBinding
	slots[0] = { tex = (&cur) as u64, filter = bt.FILTER_LINEAR, wrap = three.CLAMP_TO_EDGE_WRAPPING, ..0 }
	slots[1] = { tex = (&hist) as u64, filter = bt.FILTER_LINEAR, wrap = three.CLAMP_TO_EDGE_WRAPPING, ..0 }
	slots[2] = { tex = (&tex) as u64, filter = bt.FILTER_NEAREST, wrap = three.CLAMP_TO_EDGE_WRAPPING, ..0 }
	if bf.write_tex_table(&dev, &tbl, &slots[0], 3) ~= bt.OK then return 14 end

	local cmd: bt.Cmd
	local nodes: [2]three.SceneNode
	local scene: three.Scene
	if scene:init(&nodes[0], 2, nil, 0) ~= bt.OK then return 15 end
	local geo: three.Geometry = { ..0 }
	local gm: three.Material = { ..0 }
	local h_quad = scene:add_mesh(&geo, &gm)
	if h_quad == 0 then return 16 end
	local id_quad = (h_quad & 0xFFFFFFFF) as u32

	local cam: three.Camera
	cam:perspective(60.0, 1.0, 0.1, 100.0)
	local slots_h: [4]motion.Slot
	local hst: motion.History
	if motion.history_init(&hst, &slots_h[0], 4, WIDTH, HEIGHT) ~= bt.OK then return 17 end

	// tan(30 deg) * 5: half-height of the frustum at the quad's depth.
	local half_h: f32 = 5.0 * 0.57735027
	local u: motion.Uniforms
	local t: [4]f32
	local tu: sh.TemporalUniforms = { texel_x = 1.0 / (WIDTH as f32), texel_y = 1.0 / (HEIGHT as f32), history_weight = 1.0 }
	local rc: i32 = 0

	// ---- Frame 0: no history yet -> out-of-viewport sentinel and reset alpha ----
	set_camera(&cam, 0.0)
	scene:update_world_matrices()
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 18 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 19 end
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 1, 0, 0, 0)
	if rc ~= 0 then return 100 + rc end
	read_texel(&tex, 16, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 then return 20 end
	if t[2] ~= 0.0 or t[3] ~= 0.0 then return 20 end
	read_texel(&tex, 2, 2, &t[0])
	if t[0] ~= -2.0 or t[3] ~= 0.0 then return 59 end
	// The sentinel must make temporal_fs reject history even at weight 1.
	fill_constant(&hist, 0.9, 0.9, 0.9, 1.0)
	rc = render_resolve(&dev, &cmd, &ib, &resolve, fs_slab.gpu_va, tbl.gpu_va, &out_tex, &tu)
	if rc ~= 0 then return 105 + rc end
	read_texel(&out_tex, 16, 16, &t[0])
	if not near(t[0], texel_u(16), 0.00005) or not near(t[1], texel_v(16), 0.00005) then return 21 end
	read_texel(&out_tex, 2, 2, &t[0])
	if not near(t[0], texel_u(2), 0.00001) or not near(t[1], texel_v(2), 0.00001) then return 61 end
	fill_gradient(&hist)

	// ---- Frame 1: node +0.1 in x -> -0.05/(2*5*tan30) = -0.0173 UV motion ----
	if motion.history_capture(&hst, &scene, &cam) ~= bt.OK then return 22 end
	if hst.captured ~= scene.node_bump or hst.frame ~= 1 then return 23 end
	if scene:set_position(h_quad, 0.1, 0.0, 0.0) ~= bt.OK then return 24 end
	scene:update_world_matrices()
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 25 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 26 end
	local m1x: f32 = -0.05 / half_h
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 1, 0, 0, 0)
	if rc ~= 0 then return 110 + rc end
	rc = expect_motion(&tex, m1x, 0.0, 1.0, 27)
	if rc ~= 0 then return rc end
	// The CPU reference must agree with the rendered texture.
	local ref: motion.Motion
	local local_origin: f32x4 = f32x4(0.0, 0.0, 0.0, 1.0)
	if motion.project_motion(&ref, &local_origin, &u) ~= 1 then return 28 end
	if not near(ref.x, m1x, 0.00002) or not near(ref.y, 0.0, 0.00002) then return 29 end

	// ---- Temporal resolve: shaders.temporal_fs samples history at uv + motion ----
	// With weight 1 the gradient history must land exactly one motion vector away,
	// which proves the emitted vector is previous_uv - current_uv and not its negation.
	rc = render_resolve(&dev, &cmd, &ib, &resolve, fs_slab.gpu_va, tbl.gpu_va, &out_tex, &tu)
	if rc ~= 0 then return 120 + rc end
	read_texel(&out_tex, 16, 16, &t[0])
	if not near(t[0], texel_u(16) + m1x, 0.00005) then return 30 end
	if not near(t[1], texel_v(16), 0.00005) then return 31 end
	read_texel(&out_tex, 18, 13, &t[0])
	if not near(t[0], texel_u(18) + m1x, 0.00005) then return 32 end
	if not near(t[1], texel_v(13), 0.00005) then return 33 end
	read_texel(&out_tex, 2, 2, &t[0])
	if not near(t[0], texel_u(2), 0.00001) or not near(t[1], texel_v(2), 0.00001) then return 60 end
	// Weight 0 resets the pixel to the current frame only.
	tu.history_weight = 0.0
	rc = render_resolve(&dev, &cmd, &ib, &resolve, fs_slab.gpu_va, tbl.gpu_va, &out_tex, &tu)
	if rc ~= 0 then return 130 + rc end
	read_texel(&out_tex, 16, 16, &t[0])
	if not near(t[0], texel_u(16), 0.00001) or not near(t[1], texel_v(16), 0.00001) then return 34 end

	// ---- Frame 2: node -> (0.5, 0.75, 0), camera +0.25 -> both UV axes move ----
	if motion.history_capture(&hst, &scene, &cam) ~= bt.OK then return 35 end
	if hst.frame ~= 2 then return 36 end
	if scene:set_position(h_quad, 0.5, 0.75, 0.0) ~= bt.OK then return 37 end
	set_camera(&cam, 0.25)
	scene:update_world_matrices()
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 38 end
	local m2x: f32 = -0.075 / half_h
	local m2y: f32 = 0.375 / half_h
	if m2y <= 0.0 then return 39 end
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 1, 0, 0, 0)
	if rc ~= 0 then return 140 + rc end
	rc = expect_motion(&tex, m2x, m2y, 1.0, 40)
	if rc ~= 0 then return rc end

	// ---- Discontinuity: reset clears history, so the next pass reports reset ----
	motion.history_reset(&hst)
	if hst.captured ~= 0 then return 41 end
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 42 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 43 end
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 1, 0, 0, 0)
	if rc ~= 0 then return 150 + rc end
	read_texel(&tex, 16, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 then return 44 end
	if t[2] ~= 0.0 or t[3] ~= 0.0 then return 44 end

	// ---- Jitter moves the raster clip as well as the sampled UV ----
	// The ±1 quad projects to UV [0.3268, 0.6732] (pixels 10..21). With current
	// jitter (8, -8) texels its clip shifts to UV [0.5768, 0.9232] x
	// [0.0768, 0.4232] (pixels 18..29 x 2..13), so pixels the unjittered quad
	// would cover are rejected and vice versa.
	if scene:set_position(h_quad, 0.0, 0.0, 0.0) ~= bt.OK then return 45 end
	set_camera(&cam, 0.0)
	scene:update_world_matrices()
	motion.history_reset(&hst)
	if motion.history_set_jitter(&hst, 0.0, 0.0) ~= bt.OK then return 46 end
	if motion.history_capture(&hst, &scene, &cam) ~= bt.OK then return 47 end
	if motion.history_set_jitter(&hst, 8.0, -8.0) ~= bt.OK then return 48 end
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 49 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 50 end
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 1, 0, 0, 0)
	if rc ~= 0 then return 160 + rc end
	local mjx: f32 = -8.0 / (WIDTH as f32)
	local mjy: f32 = 8.0 / (HEIGHT as f32)
	read_texel(&tex, 20, 8, &t[0])
	if not near(t[0], mjx, 0.00005) or not near(t[1], mjy, 0.00005) then return 51 end
	if not near(t[3], 1.0, 0.000001) then return 52 end
	read_texel(&tex, 27, 4, &t[0])
	if not near(t[0], mjx, 0.00005) or not near(t[1], mjy, 0.00005) then return 53 end
	if not near(t[3], 1.0, 0.000001) then return 54 end
	// Pixels covered without clip jitter must be clear once the raster shifts.
	read_texel(&tex, 12, 12, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 then return 55 end
	if t[2] ~= 0.0 or t[3] ~= 0.0 then return 56 end
	read_texel(&tex, 20, 20, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 then return 57 end
	if t[2] ~= 0.0 or t[3] ~= 0.0 then return 58 end

	bf.free_pipeline(&dev, (resolve.id as u64) | ((resolve.gen as u64) << 32))
	bf.free_pipeline(&dev, (pipe.id as u64) | ((pipe.gen as u64) << 32))
	bf.free_texture(&dev, &out_tex)
	bf.free_texture(&dev, &hist)
	bf.free_texture(&dev, &cur)
	bf.free_texture(&dev, &tex)
	bf.free_slab(&dev, &tbl_slab)
	bf.free_slab(&dev, &ib_slab)
	bf.free_slab(&dev, &fs_slab)
	bf.free_slab(&dev, &vb)
	bf.close(&dev)
	return 0
end

function deform_vert(vp: *f32, i: u32, x: f32, y: f32)
	local b = (i as usize) * 8
	vp[b + 0] = x
	vp[b + 1] = y
	vp[b + 2] = 0.0
	vp[b + 3] = 1.0
	vp[b + 4] = x * 0.5
	vp[b + 5] = y + 0.25
	vp[b + 6] = 0.0
	vp[b + 7] = 1.0
end

// DeformVertex quad: current local position in in_pos, previous in in_col. The
// previous quad is a non-rigid x scale plus y shift, so no single node vector fits.
function write_deform_quad(vp: *f32)
	deform_vert(vp, 0, -1.0, -1.0)
	deform_vert(vp, 1, 1.0, -1.0)
	deform_vert(vp, 2, 1.0, 1.0)
	deform_vert(vp, 3, -1.0, -1.0)
	deform_vert(vp, 4, 1.0, 1.0)
	deform_vert(vp, 5, -1.0, 1.0)
end

// Two-instance RGBA32F instance map (3x4 world rows + tint) at translations tx0/tx1.
function fill_instance_map(tex: *const bt.Texture, tx0: f32, tx1: f32)
	for i in 0 ..< 2 do
		local tx: f32 = tx0
		if i == 1 then tx = tx1 end
		local base = tex.cpu_va + (i as u64) * 16
		local r0 = base as *f32
		r0[0] = 0.35
		r0[1] = 0.0
		r0[2] = 0.0
		r0[3] = tx
		local r1 = (base + (tex.pitch as u64)) as *f32
		r1[0] = 0.0
		r1[1] = 0.5
		r1[2] = 0.0
		r1[3] = 0.0
		local r2 = (base + 2 * (tex.pitch as u64)) as *f32
		r2[0] = 0.0
		r2[1] = 0.0
		r2[2] = 1.0
		r2[3] = 0.0
		local r3 = (base + 3 * (tex.pitch as u64)) as *f32
		r3[0] = 1.0
		r3[1] = 1.0
		r3[2] = 1.0
		r3[3] = 1.0
	end
end

export function run_deform_render(arena: u64, ops: u64, progs: *const Programs): i32
	local dev: bt.Device = { ..0 }
	local dd: bt.DeviceDesc = {
		mem = arena,
		mem_bytes = 65536,
		power = bt.POWER_LOW,
		flags = bt.DEV_FLAG_REQUIRE_GFX,
		..0
	}
	if bf.open_ops(&dev, &dd, ops as *const bt.DriverOps) ~= bt.OK then return 1 end
	local vb: bt.Slab
	if bf.alloc_slab(&dev, 4096, bt.MEM_UPLOAD, &vb) ~= bt.OK then return 2 end
	write_deform_quad(vb.cpu_va as *f32)
	local ib_slab: bt.Slab
	if bf.alloc_slab(&dev, 131072, bt.MEM_UPLOAD, &ib_slab) ~= bt.OK then return 3 end
	local ib: bt.Buffer
	if bf.slice_buffer(&ib_slab, 0, 131072, &ib) ~= bt.OK then return 4 end
	local tex: bt.Texture
	local td: bt.TextureDesc = { width = WIDTH, height = HEIGHT, format = bt.FMT_RGBA32F, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&dev, &td, &tex) ~= bt.OK then return 5 end
	local pipe: bt.Handle
	local gd: bt.GfxDesc = {
		vs = progs.deform_vs,
		fs = progs.motion_fs,
		color_count = 1,
		depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE,
		vb_stride = 32,
		..0
	}
	gd.color_fmt[0] = bt.FMT_RGBA32F
	if bf.new_gfx(&dev, &gd, &pipe) ~= bt.OK then return 6 end

	local cmd: bt.Cmd
	local nodes: [2]three.SceneNode
	local scene: three.Scene
	if scene:init(&nodes[0], 2, nil, 0) ~= bt.OK then return 7 end
	local geo: three.Geometry = { ..0 }
	local gm: three.Material = { ..0 }
	local h_quad = scene:add_mesh(&geo, &gm)
	if h_quad == 0 then return 8 end
	local id_quad = (h_quad & 0xFFFFFFFF) as u32
	local cam: three.Camera
	cam:perspective(60.0, 1.0, 0.1, 100.0)
	set_camera(&cam, 0.0)
	scene:update_world_matrices()
	local slots_h: [4]motion.Slot
	local hst: motion.History
	if motion.history_init(&hst, &slots_h[0], 4, WIDTH, HEIGHT) ~= bt.OK then return 9 end
	local half_h: f32 = 5.0 * 0.57735027
	local u: motion.Uniforms
	local t: [4]f32
	// Without captured history the whole target is the reset sentinel.
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 10 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 11 end
	local rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 32, 1, 0, 0, 0)
	if rc ~= 0 then return 100 + rc end
	read_texel(&tex, 16, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 then return 12 end
	if t[2] ~= 0.0 or t[3] ~= 0.0 then return 12 end
	// prev = (0.5x, y + 0.25) at constant depth 5: mx = -0.25 * local_x / half_h,
	// my = -0.125 / half_h. Constant clip w makes both linear in screen space.
	if motion.history_capture(&hst, &scene, &cam) ~= bt.OK then return 13 end
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 14 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 15 end
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 32, 1, 0, 0, 0)
	if rc ~= 0 then return 110 + rc end
	local want_y: f32 = -0.125 / half_h
	// Interpolation uses vertex coordinates snapped to the CPU's 28.4 grid.
	local radius = (((16.0 / half_h * 16.0 + 0.5) as u32) as f32) / 16.0
	local mx16 = -0.25 * 0.5 / (radius * half_h)
	local mx12 = 0.25 * 3.5 / (radius * half_h)
	local mx20 = -0.25 * 4.5 / (radius * half_h)
	read_texel(&tex, 16, 16, &t[0])
	if not near(t[0], mx16, 0.00005) then return 16 end
	if not near(t[1], want_y, 0.00005) then return 17 end
	if not near(t[3], 1.0, 0.000001) then return 18 end
	read_texel(&tex, 12, 12, &t[0])
	if not near(t[0], mx12, 0.00005) then return 19 end
	if not near(t[1], want_y, 0.00005) then return 19 end
	read_texel(&tex, 20, 14, &t[0])
	if not near(t[0], mx20, 0.00005) then return 20 end
	if not near(t[1], want_y, 0.00005) then return 20 end
	// Distinct pixels prove per-vertex motion instead of one rigid vector.
	if near(mx16, mx12, 0.01) then return 21 end
	read_texel(&tex, 2, 2, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 or t[3] ~= 0.0 then return 22 end
	// A projection that overflows on division must reject temporal history.
	local invalid = u
	invalid.prev_row0.w = 3.0e38
	invalid.prev_row3 = f32x4(0.0, 0.0, 0.0, 0.01)
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &invalid, 32, 1, 0, 0, 0)
	if rc ~= 0 then return 130 + rc end
	read_texel(&tex, 16, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 or t[3] ~= 0.0 then return 25 end
	// CPU reference at the center vertex agrees with the rendered pixel.
	local ref: motion.Motion
	local cpos: f32x4 = f32x4(0.0, 0.0, 0.0, 1.0)
	local ppos: f32x4 = f32x4(0.0, 0.25, 0.0, 1.0)
	if motion.project_deform_motion(&ref, &cpos, &ppos, &u) ~= 1 then return 23 end
	if not near(ref.x, 0.0, 0.00002) or not near(ref.y, want_y, 0.00005) then return 24 end
	// A discontinuity resets the pass back to sentinels.
	motion.history_reset(&hst)
	if motion.node_uniforms(&u, &hst, &scene, id_quad, &cam.vp) ~= bt.OK then return 25 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 26 end
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 32, 1, 0, 0, 0)
	if rc ~= 0 then return 120 + rc end
	read_texel(&tex, 16, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 or t[3] ~= 0.0 then return 27 end

	bf.free_pipeline(&dev, (pipe.id as u64) | ((pipe.gen as u64) << 32))
	bf.free_texture(&dev, &tex)
	bf.free_slab(&dev, &ib_slab)
	bf.free_slab(&dev, &vb)
	bf.close(&dev)
	return 0
end

export function run_instanced_render(arena: u64, ops: u64, progs: *const Programs): i32
	local dev: bt.Device = { ..0 }
	local dd: bt.DeviceDesc = {
		mem = arena,
		mem_bytes = 65536,
		power = bt.POWER_LOW,
		flags = bt.DEV_FLAG_REQUIRE_GFX,
		..0
	}
	if bf.open_ops(&dev, &dd, ops as *const bt.DriverOps) ~= bt.OK then return 1 end
	local vb: bt.Slab
	if bf.alloc_slab(&dev, 4096, bt.MEM_UPLOAD, &vb) ~= bt.OK then return 2 end
	write_quad(vb.cpu_va as *f32)
	local ib_slab: bt.Slab
	if bf.alloc_slab(&dev, 131072, bt.MEM_UPLOAD, &ib_slab) ~= bt.OK then return 3 end
	local ib: bt.Buffer
	if bf.slice_buffer(&ib_slab, 0, 131072, &ib) ~= bt.OK then return 4 end
	local tbl_slab: bt.Slab
	if bf.alloc_slab(&dev, 512, bt.MEM_UPLOAD, &tbl_slab) ~= bt.OK then return 5 end
	local tbl: bt.Buffer
	if bf.slice_buffer(&tbl_slab, 0, 512, &tbl) ~= bt.OK then return 6 end
	local tex: bt.Texture
	local td: bt.TextureDesc = { width = WIDTH, height = HEIGHT, format = bt.FMT_RGBA32F, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&dev, &td, &tex) ~= bt.OK then return 7 end
	local cur_map: bt.Texture
	local prev_map: bt.Texture
	local td_map: bt.TextureDesc = { width = 2, height = 4, format = bt.FMT_RGBA32F, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&dev, &td_map, &cur_map) ~= bt.OK then return 8 end
	if bf.new_texture(&dev, &td_map, &prev_map) ~= bt.OK then return 9 end
	fill_instance_map(&cur_map, -0.5, 0.5)
	fill_instance_map(&prev_map, -0.4, 0.4)
	local slots: [2]bt.TexBinding
	slots[0] = { tex = (&cur_map) as u64, filter = bt.FILTER_NEAREST, wrap = three.CLAMP_TO_EDGE_WRAPPING, ..0 }
	slots[1] = { tex = (&prev_map) as u64, filter = bt.FILTER_NEAREST, wrap = three.CLAMP_TO_EDGE_WRAPPING, ..0 }
	if bf.write_tex_table(&dev, &tbl, &slots[0], 2) ~= bt.OK then return 10 end
	local pipe: bt.Handle
	local gd: bt.GfxDesc = {
		vs = progs.inst_vs,
		fs = progs.motion_fs,
		color_count = 1,
		depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE,
		vb_stride = 16,
		..0
	}
	gd.color_fmt[0] = bt.FMT_RGBA32F
	if bf.new_gfx(&dev, &gd, &pipe) ~= bt.OK then return 11 end

	local cmd: bt.Cmd
	local nodes: [2]three.SceneNode
	local scene: three.Scene
	if scene:init(&nodes[0], 2, nil, 0) ~= bt.OK then return 12 end
	local pair: three.ShaderPair = { ..0 }
	local mat: three.Material = { programs = &pair, ..0 }
	local geo: three.Geometry = { ..0 }
	local h_inst = scene:add_mesh(&geo, &mat)
	if h_inst == 0 then return 13 end
	if three.node_set_instance_map(&scene, h_inst, tbl.gpu_va, 2) ~= bt.OK then return 14 end
	local id_inst = (h_inst & 0xFFFFFFFF) as u32
	local cam: three.Camera
	cam:perspective(60.0, 1.0, 0.1, 100.0)
	set_camera(&cam, 0.0)
	scene:update_world_matrices()
	local slots_h: [4]motion.Slot
	local hst: motion.History
	if motion.history_init(&hst, &slots_h[0], 4, WIDTH, HEIGHT) ~= bt.OK then return 15 end
	local half_h: f32 = 5.0 * 0.57735027
	local u: motion.Uniforms
	local t: [4]f32
	// No history yet: both instance regions and the clear area are sentinels.
	if motion.instanced_uniforms(&u, &hst, &scene, id_inst, &cam.vp, 2) ~= bt.OK then return 16 end
	if (u.flags & motion.FLAG_VALID) ~= 0 then return 17 end
	local rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 2, 0, tbl.gpu_va, 1)
	if rc ~= 0 then return 100 + rc end
	read_texel(&tex, 13, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 or t[3] ~= 0.0 then return 18 end
	read_texel(&tex, 18, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 or t[3] ~= 0.0 then return 19 end
	// Capture: each instance keeps its own previous transform row.
	if motion.history_capture(&hst, &scene, &cam) ~= bt.OK then return 20 end
	if motion.instanced_uniforms(&u, &hst, &scene, id_inst, &cam.vp, 2) ~= bt.OK then return 21 end
	if (u.flags & motion.FLAG_VALID) == 0 then return 22 end
	if not near(u.inst_inv_width, 0.5, 0.000001) then return 23 end
	if not near(u.prev_inst_inv_width, 0.5, 0.000001) then return 24 end
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 2, 0, tbl.gpu_va, 2)
	if rc ~= 0 then return 110 + rc end
	local m_left: f32 = 0.05 / half_h
	read_texel(&tex, 13, 16, &t[0])
	if not near(t[0], m_left, 0.00005) or not near(t[1], 0.0, 0.00005) then return 25 end
	if not near(t[3], 1.0, 0.000001) then return 26 end
	read_texel(&tex, 18, 16, &t[0])
	if not near(t[0], -m_left, 0.00005) or not near(t[1], 0.0, 0.00005) then return 27 end
	if not near(t[3], 1.0, 0.000001) then return 28 end
	read_texel(&tex, 2, 2, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 or t[3] ~= 0.0 then return 29 end
	// CPU reference agrees for each instance's own world rows.
	local ocw: three.Mat4
	local opw: three.Mat4
	three.mat4_identity(&ocw)
	three.mat4_identity(&opw)
	ocw.m[3] = -0.5
	opw.m[3] = -0.4
	local ref: motion.Motion
	local origin: f32x4 = f32x4(0.0, 0.0, 0.0, 1.0)
	if motion.project_instanced_motion(&ref, &origin, &ocw, &opw, &u) ~= 1 then return 30 end
	if not near(ref.x, m_left, 0.00002) then return 31 end
	ocw.m[3] = 0.5
	opw.m[3] = 0.4
	if motion.project_instanced_motion(&ref, &origin, &ocw, &opw, &u) ~= 1 then return 32 end
	if not near(ref.x, -m_left, 0.00002) then return 33 end
	// first_instance offsets the per-instance map lookup to instance 1 only.
	rc = render_motion(&dev, &cmd, &ib, &pipe, vb.gpu_va, &tex, &u, 16, 1, 1, tbl.gpu_va, 2)
	if rc ~= 0 then return 120 + rc end
	read_texel(&tex, 13, 16, &t[0])
	if t[0] ~= -2.0 or t[1] ~= -2.0 or t[3] ~= 0.0 then return 34 end
	read_texel(&tex, 18, 16, &t[0])
	if not near(t[0], -m_left, 0.00005) or not near(t[1], 0.0, 0.00005) then return 35 end
	if not near(t[3], 1.0, 0.000001) then return 36 end

	bf.free_pipeline(&dev, (pipe.id as u64) | ((pipe.gen as u64) << 32))
	bf.free_texture(&dev, &prev_map)
	bf.free_texture(&dev, &cur_map)
	bf.free_texture(&dev, &tex)
	bf.free_slab(&dev, &tbl_slab)
	bf.free_slab(&dev, &ib_slab)
	bf.free_slab(&dev, &vb)
	bf.close(&dev)
	return 0
end
end
MOTION_RENDER_HYDRO_EOF
"$HYDRO" compile --reproducible "$TMP/motion_render.hydro" -o "$TMP/motion_render.asm"

for variant in rigid:run_motion_render deform:run_deform_render instanced:run_instanced_render; do
	name="${variant%%:*}"
	fn="${variant##*:}"
	cat > "$TMP/${name}_root.asm" <<MOTION_RENDER_ROOT_EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/gpu/cpu/abi.asm" as cabi
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/drivers/cpu.asm" as dcpu
import "std/bifrost/scene.asm" as three
import "std/bifrost/shaders.asm" as sh
import "std/bifrost/motion.asm" as motion
import "$TMP/motion_render.asm" as rt

if_arch aarch64
	HOST_CPU_ISA = cabi.CPU_ISA_NEON
elseif_arch x86
	HOST_CPU_ISA = cabi.CPU_ISA_SSE2
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_fill_prog:
	do
		let dst @ abi.arg0, code @ abi.arg1, t0 @ abi.t0
		let offset_bytes @ abi.t1
		t0 = 0
		offset_bytes = 0
		while offset_bytes <u bt.Program.SIZE do
			mem64[dst + offset_bytes] = t0
			offset_bytes += 8
		end
		t0:32 = HOST_CPU_ISA
		mem32[dst + bt.Program.isa_id] = t0:32
		mem64[dst + bt.Program.code_ptr] = code
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		frame save abi.lr, locals(ops: bt.DriverOps), align 16
			addr_stack @a0, frame.ops
			invoke dcpu.get_ops
			addr.near @a0, g_progs + rt.Programs.motion_vs
			addr.near @a1, k_motion_vs
			invoke _fill_prog
			addr.near @a0, g_progs + rt.Programs.motion_fs
			addr.near @a1, k_motion_fs
			invoke _fill_prog
			addr.near @a0, g_progs + rt.Programs.deform_vs
			addr.near @a1, k_motion_deform_vs
			invoke _fill_prog
			addr.near @a0, g_progs + rt.Programs.inst_vs
			addr.near @a1, k_motion_inst_vs
			invoke _fill_prog
			addr.near @a0, g_progs + rt.Programs.post_vs
			addr.near @a1, k_post_vs
			invoke _fill_prog
			addr.near @a0, g_progs + rt.Programs.temporal_fs
			addr.near @a1, k_temporal_fs
			invoke _fill_prog
			addr.near @a0, g_arena
			addr_stack @a1, frame.ops
			addr.near @a2, g_progs
			invoke rt.$fn
			a0 := r0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit bf.core_only
emit bf.swapchain
emit dcpu.core
emit three.text
emit motion.text
emit rt.text
align 16
if_arch aarch64
	k_motion_vs: emit motion.motion_vs as cpu_a64_neon
	align 16
	k_motion_deform_vs: emit motion.motion_deform_vs as cpu_a64_neon
	align 16
	k_motion_inst_vs: emit motion.motion_inst_vs as cpu_a64_neon
	align 16
	k_motion_fs: emit motion.motion_fs as cpu_a64_neon
	align 16
	k_post_vs: emit sh.post_vs as cpu_a64_neon
	align 16
	k_temporal_fs: emit sh.temporal_fs as cpu_a64_neon
elseif_arch x86
	k_motion_vs: emit motion.motion_vs as cpu_x64_sse2
	align 16
	k_motion_deform_vs: emit motion.motion_deform_vs as cpu_x64_sse2
	align 16
	k_motion_inst_vs: emit motion.motion_inst_vs as cpu_x64_sse2
	align 16
	k_motion_fs: emit motion.motion_fs as cpu_x64_sse2
	align 16
	k_post_vs: emit sh.post_vs as cpu_x64_sse2
	align 16
	k_temporal_fs: emit sh.temporal_fs as cpu_x64_sse2
end
align 4096
text_end:
region bss, address=text_end
	g_arena: reserve u8[65536], align=16
	g_progs: reserve u8[rt.Programs.SIZE], align=16
	align 4096
	bss_end:
end
MOTION_RENDER_ROOT_EOF
	"$SAPPHIRE" build --target sysv_x64 "$TMP/${name}_root.asm" -o "$TMP/${name}_x64"
	chmod +x "$TMP/${name}_x64"
	if [ "$X64_CAN_RUN" -eq 0 ]; then
		echo 'SKIP: x86-64 runtime unavailable'
	elif run_x64 "$TMP/${name}_x64"; then :; else
		rc=$?
		echo "FAIL: live CPU $name motion pass failed on x86-64 (exit $rc)"
		exit 1
	fi
	"$SAPPHIRE" build --target aapcs64 "$TMP/${name}_root.asm" -o "$TMP/${name}_a64"
	chmod +x "$TMP/${name}_a64"
	if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$A64_QEMU" ]; then
		if run_a64 "$TMP/${name}_a64"; then :; else
			rc=$?
			echo "FAIL: live CPU $name motion pass failed on aarch64 (exit $rc)"
			exit 1
		fi
	fi
done
echo "  PASS: motion_fs feeds temporal_fs with exact previous-minus-current UV motion, deformed per-vertex motion and per-instance motion, and resets on discontinuity"

echo "ALL MOTION TESTS PASSED"
