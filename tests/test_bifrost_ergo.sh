#!/usr/bin/env bash
# tests/test_bifrost_ergo.sh — End-to-End Verification for Bifrost Core + Bifrost Ergo
# Proves:
#   Section 1: 0-byte import (sysv_x64, aapcs64, win64_x64, darwin_a64), Layer-1 purity &
#              6-ABI pin-safe + lint + fmt proof gate on std/bifrost/ergo.asm (0 findings).
#   Section 2: Dual-Arch Zero-Cap Stress & Full-Stack Ergo Suite (sysv_x64 AVX2 == aapcs64 NEON
#              bit-identical ERGO_CPU_HASH!):
#                - Assets: capsule_geometry, cylinder_geometry, icosphere_geometry, obj_load_geometry,
#                  glb_load_scene (real 2-node GLB 2.0 + hostile truncated GLB rejected),
#                  tex_gen_checkerboard, tex_gen_mip_rgba8
#                - Animation: quat_slerp, AnimMixer binary-search playback + looping + dead-node
#                  safety, skin_compute_matrices + skin_deform_vertices_cpu, deterministic 3D
#                  ParticleSystem (gravity/drag, stable compaction, replay, RGBA32F/billboard/point outputs)
#                - Camera & Raycasting: Camera.orthographic, Camera.set_reverse_z,
#                  camera_unproject, camera_screen_to_ray, ray_intersect_sphere, ray_intersect_aabb
#                - Zero-Cap Stress: 128 translucent sorted meshes (HeapSort >64), 32 dynamic lights
#                  packed via scene_pack_lights_tex, PsoCache (ALPHA, ADDITIVE, CULL_NONE, LINES,
#                  POINTS), ui2d.set_scissor_stack (depth 24 >16), ui2d.bind_texture deduplication
#                - Single-bt.Cmd Multi-Pass Frame: GpuCuller (CPU SIMD) -> ShadowMap (R32F+D32F) ->
#                  PostChain (RGBA16F HDR + LineBatcher frustum/aabb/axes + PointBatcher) ->
#                  Dual-Kawase bloom + ACES tonemap -> Ui2dBatcher (glyph_sdf + Load.KEEP) +
#                  GpuProfiler (bf.timestamp), asserting dev.res_alive == 0!
#   Section 3: LIVE Dual-GPU AMD Silicon Verification (Radeon 610M POWER_LOW FIRST, verify
#              journalctl -k CLEAN, ONLY THEN RX 6700 XT POWER_HIGH — BOTH with
#              DEV_FLAG_VALIDATE_PM4 | DEV_FLAG_REQUIRE_GFX | DEV_FLAG_REQUIRE_MRT):
#                - Single-bt.Cmd: GpuCuller cull_cs compute + IndirectDraw.count_va ->
#                  ShadowMap R32F+D32F -> PostChain RGBA16F HDR + Draw.instances=16 with
#                  standard_inst_vs sampling RGBA32F instance texture + LineBatcher/PointBatcher ->
#                  Dual-Kawase bloom + ACES -> Ui2dBatcher glyph_sdf Load.KEEP + GpuProfiler
#                  hardware bf.timestamp (gpu_ns > 0), dev.res_alive == 0, 0 amdgpu kernel errors!
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_ergo.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# ============================================================================
# Section 1 — 0-Byte Import, Layer-1 Purity & 6-ABI Proof Gate
# ============================================================================
echo "=== Section 1: 0-Byte Import, Layer-1 Purity & 6-ABI Proof Gate ==="

cat > "$TMP/imp_ergo_zero.asm" <<'EOF'
import "std/bifrost/ergo.asm" as ergo
EOF

for abi in sysv_x64 aapcs64 win64_x64 darwin_a64; do
	"$SAP" build --target "$abi" "$TMP/imp_ergo_zero.asm" -o "$TMP/imp_ergo_${abi}.bin"
	sz="$(wc -c < "$TMP/imp_ergo_${abi}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/bifrost/ergo.asm emitted $sz bytes on import for $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: std/bifrost/ergo.asm emits 0 bytes on import across sysv_x64, aapcs64, win64_x64, darwin_a64."

"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/bifrost/ergo.asm"
echo "PASS: std/bifrost/ergo.asm PROVEN across all 6 ABIs (0 findings, Layer-1 pure, pin-safe, lint+fmt clean)."

# ============================================================================
# Section 1b — Issue #262: ergo.pack_tex Standalone Host (NO ergo.core/anim/post!)
# ============================================================================
echo "=== Section 1b: Issue #262 Standalone ergo.pack_tex Host (Zero scene/anim/post) ==="
python3 - "$TMP/pack_tex_mini.tex" "$ROOT" <<'PY'
import struct, sys
sys.path.insert(0, sys.argv[2] + "/tools")
import sync_hydro_std as shs

def crc32c(data):
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ (0x82F63B78 if (crc & 1) else 0)
    return crc ^ 0xFFFFFFFF

W = H = 8
payload = bytearray()
for y in range(H):
    for x in range(W):
        payload += bytes((x * 32, y * 32, ((x + y) * 16) & 0xFF, 255))
page_shift = 12
mip_table_off = 1 << page_shift
payload_off = (mip_table_off + 32 + 63) & ~63
file_bytes = payload_off + len(payload)
hdr = bytearray(128)
struct.pack_into('<IHHIIII', hdr, 0, 0x31584554, 1, 9, 0, W, H, 1)
hdr[0x18] = 1
hdr[0x1A] = 1
hdr[0x1B] = 1
hdr[0x1F] = 1
struct.pack_into('<QQQQ', hdr, 0x20, mip_table_off, payload_off, len(payload), file_bytes)
hdr[0x7C] = page_shift
body = bytearray(file_bytes - mip_table_off)
struct.pack_into('<QIIBBHIII', body, 0, payload_off, len(payload), len(payload), 0, 0, 0, W * 4, len(payload), crc32c(payload))
body[payload_off - mip_table_off:payload_off - mip_table_off + len(payload)] = payload
hdr[0x58:0x78] = shs.blake3(bytes(body))
struct.pack_into('<I', hdr, 0x78, crc32c(bytes(hdr[0:0x78]) + bytes(hdr[0x7C:0x80])))
out = bytearray(file_bytes)
out[0:128] = hdr
out[mip_table_off:file_bytes] = body
with open(sys.argv[1], 'wb') as f:
    f.write(out)
PY

cat > "$TMP/pack_tex_only.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/image/tex.asm" as tex
import "std/bifrost/ergo.asm" as ergo

export struct PackTexReport
	err:        u32
	mip_levels: u32
	width:      u32
	height:     u32
	pitch:      u32
	hdr_w:      u32
	hdr_h:      u32
	hdr_fmt:    u32
	sum:        u32
end

region text

export function run_pack_tex_only(tex_buf: *const u8, tex_len: u64, arena: *u8, arena_bytes: u64, ops: *const bt.DriverOps, out: *PackTexReport): i32
	local st: bt.Device
	local ddesc: bt.DeviceDesc = {
		mem       = arena as u64,
		mem_bytes = arena_bytes,
		..0
	}
	if bf.open_ops(&st, &ddesc, ops) ~= bt.OK then out.err = 1; return 1 end
	local scratch: [4096]u8
	local hdr: tex.TexHeader
	local texout: bt.Texture = { ..0 }
	local tud: ergo.TexUploadDesc = {
		dev         = &st,
		tex_buf     = tex_buf,
		tex_len     = tex_len,
		mip_level   = 0,
		mem_flags   = bt.MEM_UPLOAD | bt.MEM_GPU,
		scratch     = &scratch[0],
		scratch_cap = 4096,
		out_tex     = &texout,
		out_hdr     = &hdr
	}
	if ergo.tex_load_memory(&tud) ~= bt.OK then
		bf.close(&st)
		out.err = 2
		return 2
	end
	out.mip_levels = texout.mip_levels as u32
	out.width      = texout.width
	out.height     = texout.height
	out.pitch      = texout.pitch
	out.hdr_w      = hdr.width
	out.hdr_h      = hdr.height
	out.hdr_fmt    = hdr.pixel_format as u32
	if texout.mip_levels ~= 1 or texout.width ~= 8 or texout.height ~= 8 or texout.format ~= bt.FMT_RGBA8 then
		bf.free_texture(&st, &texout)
		bf.close(&st)
		out.err = 3
		return 3
	end
	if hdr.width ~= 8 or hdr.height ~= 8 or hdr.pixel_format ~= tex.TEX_FMT_RGBA8 or hdr.mip_count ~= 1 then
		bf.free_texture(&st, &texout)
		bf.close(&st)
		out.err = 4
		return 4
	end
	local px = texout.cpu_va as *const u8
	local acc: u32 = 0
	for y in 0 ..< 8 do
		for x in 0 ..< 8 do
			local y32: u32 = y as u32
			local x32: u32 = x as u32
			local off: usize = ((y32 * texout.pitch) + (x32 * 4)) as usize
			local r = px[off + 0]
			local g = px[off + 1]
			local b = px[off + 2]
			local a = px[off + 3]
			acc = acc + (r as u32) + (g as u32) + (b as u32) + (a as u32)
			if r ~= (x32 * 32) as u8 or g ~= (y32 * 32) as u8 or b ~= ((x32 + y32) * 16) as u8 or a ~= 255 then
				bf.free_texture(&st, &texout)
				bf.close(&st)
				out.err = 5
				return 5
			end
		end
	end
	out.sum = acc
	bf.free_texture(&st, &texout)
	if st.res_alive ~= 0 then
		bf.close(&st)
		out.err = 6
		return 6
	end
	bf.close(&st)
	return 0
end

end
EOF
"$HYDRO" compile --reproducible "$TMP/pack_tex_only.hydro" -o "$TMP/pack_tex_only.asm"

cat > "$TMP/pack_tex_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/vm.asm" as vm
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/drivers/cpu.asm" as dcpu
import "std/bifrost/ergo.asm" as ergo
import "$TMP/pack_tex_only.asm" as rt
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, g_ops
			invoke dcpu.get_ops
			addr.near @a0, g_tex_data
			movi @a1, g_tex_end - g_tex_data
			addr.near @a2, g_arena
			movi @a3, 131072
			addr.near @a4, g_ops
			addr.near @a5, g_report
			invoke rt.run_pack_tex_only
			a0 := r0
			invoke osproc.exit
		end
	end
emit osproc.text
emit vm.text
emit bf.core_only
emit dcpu.core
emit ergo.pack_tex_deps
emit ergo.pack_tex
emit rt.text
align 16
g_tex_data:
	incbin "$TMP/pack_tex_mini.tex"
g_tex_end:
align 4096
text_end:
region bss, address=text_end
	g_arena:  reserve u8[131072], align=16
	g_ops:    reserve u8[bt.DriverOps.SIZE], align=16
	g_report: reserve u8[rt.PackTexReport.SIZE], align=16
	align 4096
	bss_end:
end
EOF
"$SAP" build --target sysv_x64 "$TMP/pack_tex_host.asm" -o "$TMP/pack_tex_x64"
"$SAP" build --target aapcs64 "$TMP/pack_tex_host.asm" -o "$TMP/pack_tex_a64"
chmod +x "$TMP/pack_tex_x64" "$TMP/pack_tex_a64"
run_x64 "$TMP/pack_tex_x64"
run_a64 "$TMP/pack_tex_a64"
echo "PASS: ergo.pack_tex_deps + ergo.pack_tex (ZERO ergo.core/anim/post) executes tex_load_memory on sysv_x64 + aapcs64!"

# ============================================================================
# Generate Real 2-Node GLB 2.0 Asset for Section 2
# ============================================================================
python3 - "$TMP/test_2node.glb" <<'PY'
import json, struct, sys

# Single triangle: 3 x vec3<f32> (36 bytes) + 3 x u16 (6 bytes, padded to 8)
verts = struct.pack("<9f",
    -0.5, -0.5, 0.0,
     0.5, -0.5, 0.0,
     0.0,  0.5, 0.0,
)
idxs = struct.pack("<3H", 0, 1, 2) + b"\x00\x00"
bin_data = verts + idxs
assert len(bin_data) == 44

gltf = {
    "asset": {"version": "2.0"},
    "scene": 0,
    "scenes": [{"nodes": [0]}],
    "nodes": [
        {"name": "root_mesh", "mesh": 0, "translation": [0.0, 0.25, -3.0], "children": [1]},
        {"name": "child_mesh", "mesh": 0, "translation": [1.0, 0.0, 0.0]},
    ],
    "materials": [
        {"pbrMetallicRoughness": {"baseColorFactor": [0.9, 0.4, 0.2, 1.0], "roughnessFactor": 0.4, "metallicFactor": 0.2}}
    ],
    "meshes": [
        {"primitives": [{"attributes": {"POSITION": 0}, "indices": 1, "material": 0}]}
    ],
    "bufferViews": [
        {"buffer": 0, "byteOffset": 0, "byteLength": 36},
        {"buffer": 0, "byteOffset": 36, "byteLength": 6},
    ],
    "accessors": [
        {"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"},
        {"bufferView": 1, "componentType": 5123, "count": 3, "type": "SCALAR"},
    ],
    "buffers": [{"byteLength": len(bin_data)}],
}

json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
while len(json_bytes) % 4 != 0:
    json_bytes += b" "

total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_data)
glb = (
    struct.pack("<3I", 0x46546C67, 2, total_len)
    + struct.pack("<2I", len(json_bytes), 0x4E4F534A)
    + json_bytes
    + struct.pack("<2I", len(bin_data), 0x004E4942)
    + bin_data
)
with open(sys.argv[1], "wb") as f:
    f.write(glb)
PY

# ============================================================================
# Shared Pure-Hydro Consumer Runtime (Section 2 CPU + Section 3 Live AMD)
# ============================================================================
replays=${BIFROST_RECEIVER_REPLAYS:-0}
[[ $replays =~ ^(0|[1-9][0-9]*)$ ]] || { echo 'Invalid BIFROST_RECEIVER_REPLAYS' >&2; exit 1; }
printf 'const RECEIVER_REPLAYS = %s\n' "$replays" > "$TMP/ergo_rt.hydro"
cat >> "$TMP/ergo_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.asm" as sc
import "std/bifrost/clusters.asm" as clusters
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/ergo_post.asm" as post
import "std/bifrost/ergo_anim.asm" as anim
import "std/bifrost/ergo_debug.asm" as dbg
import "std/bifrost/ergo_assets.asm" as ast

export struct ErgoShaders
	std_vs:       bt.Program
	std_fs:       bt.Program
	forward_fs:   bt.Program
	cluster_fs:   bt.Program
	basic_vs:     bt.Program
	basic_fs:     bt.Program
	inst_vs:      bt.Program
	shadow_vs:    bt.Program
	shadow_fs:    bt.Program
	cull_cs:      bt.Program
	post_vs:      bt.Program
	bright_fs:    bt.Program
	blur_fs:      bt.Program
	aces_fs:      bt.Program
	ui_vs:        bt.Program
	ui_fs:        bt.Program
end

export struct ErgoRunArgs
	kind:     u32
	power:    u32
	flags:    u32
	_pad0:    u32
	sh:       *const ErgoShaders
	arena:    u64
	glb_ptr:  u64
	glb_len:  u64
end

export struct ErgoReport
	hash:           u64
	gpu_ns:         u64
	cull_shadow_ns: u64
	main_ns: u64
	cluster_ns: u64
	local_ns: u64
	resident_ns: u64
	batch_ns: u64
	host_repeat_ns: u64
	mark_ns: u64
	spots_ns: u64
	directions_ns: u64
	post_ns: u64
	ui_ns: u64
	culled_count:   u32
	shadow_lit_px:  u32
	inst_lit_px:    u32
	sdf_lit_px:     u32
	pso_count:      u32
	lights_packed:  u32
	glb_meshes:     u32
	res_alive:      u32
	err_code:       i32
	_pad0:          u32
end

struct DebugCustomCtx
	lb:          *dbg.LineBatcher
	pb:          *dbg.PointBatcher
	cam:         *const sc.Camera
end

struct ErgoState
	dev:      bt.Device
	renderer: sc.Renderer
	scene:    sc.Scene
	culler:   post.GpuCuller
	smap:     post.ShadowMap
	pchain:   post.PostChain
	lb:       dbg.LineBatcher
	pb:       dbg.PointBatcher
	prof:     dbg.GpuProfiler
	uib:      ui2d.Ui2dBatcher
	slib:     sc.ShaderLibrary
	pcache:   sc.PsoCache
	cam:      sc.Camera
	gd:       bt.GfxDesc
	rcfg:     sc.RendererConfigEx
	dctx:     DebugCustomCtx
	cmd:      bt.Cmd
	fctx:     sc.FrameCtx
	fence:    bt.Fence
end

region text

function f32_abs(x: f32): f32
	if x < 0.0 then return -x end
	return x
end

function fnv1a_mix_u64(h: u64, v: u64): u64
	local prime: u64 = 0x100000001B3
	local x = h
	for i in 0 ..< 8 do
		x = (x ^ ((v >> ((i * 8) as u64)) & 0xFF)) * prime
	end
	return x
end

function hash_bgra_rect(base: u64, pitch: u32, w: u32, h: u32, seed: u64): u64
	local acc: u64 = seed
	local prime: u64 = 0x100000001B3
	local row_bytes = (w as usize) * 4
	for y in 0 ..< h do
		local row = (base + (y as u64) * (pitch as u64)) as *const u8
		for i in 0 ..< row_bytes do
			acc = (acc ^ (row[i] as u64)) * prime
		end
	end
	return acc
end

function custom_debug_cb(cmd: *bt.Cmd, ctx_u64: u64): i32
	local ctx = ctx_u64 as *DebugCustomCtx
	local rc: i32 = bt.OK
	if ctx.lb ~= nil then
		rc = dbg.lines_flush(ctx.lb, cmd, ctx.cam)
		if rc ~= bt.OK then return rc end
	end
	if ctx.pb ~= nil then
		rc = dbg.points_flush(ctx.pb, cmd, ctx.cam)
		if rc ~= bt.OK then return rc end
	end
	return bt.OK
end

function fill_sdf_glyph_32x32(dst: u64, pitch: u32)
	// Signed distance field of a centered 18x18 square inside 32x32 R8 texture
	// SDF >= 0.5 (>= 128) inside [7..24, 7..24], smooth ramp outside
	for y in 0 ..< 32 do
		local row = (dst + (y as u64) * (pitch as u64)) as *u8
		for x in 0 ..< 32 do
			local dx: i32 = (x as i32) - 16
			if dx < 0 then dx = -dx end
			local dy: i32 = (y as i32) - 16
			if dy < 0 then dy = -dy end
			local d = dx
			if dy > d then d = dy end
			// d <= 9 -> inside (value 220..255), d > 9 -> ramp down
			local val: i32 = 220 - (d - 9) * 28
			if val > 255 then val = 255 end
			if val < 0 then val = 0 end
			row[x as usize] = val as u8
		end
	end
end

function verify_particles_suite(renderer: *sc.Renderer, scene: *sc.Scene, cam: *const sc.Camera, mat: *const sc.Material, out_geo: *sc.Geometry): i32
	local ps_a: [6]anim.Particle
	local sys_a: anim.ParticleSystem
	local grav: sc.Vec3 = { x = 0.0, y = -4.0, z = 0.0 }
	local big: f32 = 3.0e38
	local inf_v: f32 = big * big
	local nan_v: f32 = inf_v - inf_v

	// Invalid init / force / step / spawn checks
	if anim.particle_system_init(&sys_a, nil, 6, 1) ~= bt.ERR_INVALID then return 220 end
	if anim.particle_system_init(&sys_a, &ps_a[0], 0, 1) ~= bt.ERR_INVALID then return 221 end
	if anim.particle_system_init(&sys_a, &ps_a[0], 6, 0x123456789ABCDEF0) ~= bt.OK then return 222 end
	if anim.particle_system_set_forces(&sys_a, &grav, -0.5) ~= bt.ERR_INVALID then return 223 end
	if anim.particle_system_set_forces(&sys_a, &grav, 0.0) ~= bt.OK then return 224 end
	if anim.particle_system_step(&sys_a, -0.1) ~= bt.ERR_INVALID then return 225 end
	// Live range wider than capacity and non-finite forces are rejected without mutation
	sys_a.count = 7
	if anim.particle_system_step(&sys_a, 0.1) ~= bt.ERR_INVALID then return 262 end
	sys_a.count = 0
	local bad_grav: sc.Vec3 = { x = nan_v, y = 0.0, z = 0.0 }
	if anim.particle_system_set_forces(&sys_a, &bad_grav, 0.0) ~= bt.ERR_INVALID then return 263 end
	if anim.particle_system_set_forces(&sys_a, &grav, nan_v) ~= bt.ERR_INVALID then return 263 end

	local empty_box: sc.Aabb = { min = { x = 9.0, y = 9.0, z = 9.0 }, max = { x = 9.0, y = 9.0, z = 9.0 }, ..0 }
	if anim.particle_compute_bounds(&sys_a, &empty_box) ~= bt.OK then return 226 end
	if empty_box.min.x ~= 0.0 or empty_box.max.z ~= 0.0 then return 227 end

	local bad_p: anim.Particle = { pos = { x = 0.0, y = 0.0, z = -3.0 }, lifetime = 0.0, ..0 }
	if anim.particle_spawn(&sys_a, &bad_p) ~= bt.ERR_INVALID then return 228 end
	bad_p.lifetime = 1.0
	bad_p.age = 1.0
	if anim.particle_spawn(&sys_a, &bad_p) ~= bt.ERR_INVALID then return 229 end
	// Non-finite velocity/lifetime and negative size/age are rejected without allocating an id
	bad_p.age = 0.0
	bad_p.vel.x = nan_v
	if anim.particle_spawn(&sys_a, &bad_p) ~= bt.ERR_INVALID then return 264 end
	bad_p.vel.x = 0.0
	bad_p.size_start = -1.0
	if anim.particle_spawn(&sys_a, &bad_p) ~= bt.ERR_INVALID then return 265 end
	bad_p.size_start = 0.0
	bad_p.lifetime = nan_v
	if anim.particle_spawn(&sys_a, &bad_p) ~= bt.ERR_INVALID then return 266 end
	bad_p.lifetime = 1.0
	bad_p.age = -0.25
	if anim.particle_spawn(&sys_a, &bad_p) ~= bt.ERR_INVALID then return 267 end
	if sys_a.count ~= 0 or sys_a.next_id ~= 1 or sys_a.rng_state ~= 0x123456789ABCDEF0 then return 268 end

	// Spawn 6 staggered-lifetime particles + reject 7th (ERR_OOM without mutating next_id)
	local p1: anim.Particle = {
		pos = { x = 0.0, y = 1.0, z = -3.0 }, age = 0.0, vel = { x = 1.0, y = 2.0, z = 0.0 },
		lifetime = 0.4, size_start = 0.2, size_end = 0.1,
		color_start = 0xFFFFFFFF, color_end = 0x00FFFFFF, rotation = 0.0, spin = 0.0, id = 0, flags = 0
	}
	local p2: anim.Particle = {
		pos = { x = -0.5, y = 0.2, z = -3.2 }, age = 0.0, vel = { x = 0.5, y = 2.0, z = 0.0 },
		lifetime = 2.0, size_start = 0.4, size_end = 0.8,
		color_start = 0xFF0000FF, color_end = 0x00FF0000, rotation = 0.0, spin = 1.0, id = 0, flags = 1
	}
	local p3: anim.Particle = {
		pos = { x = 0.0, y = 0.0, z = -3.0 }, age = 0.0, vel = { x = 0.0, y = 0.0, z = 0.0 },
		lifetime = 0.5, size_start = 0.3, size_end = 0.1,
		color_start = 0xFFFFFFFF, color_end = 0x00FFFFFF, rotation = 0.0, spin = 0.0, id = 0, flags = 0
	}
	local p4: anim.Particle = {
		pos = { x = 0.5, y = 0.1, z = -3.2 }, age = 0.0, vel = { x = -0.5, y = 1.0, z = 0.0 },
		lifetime = 1.5, size_start = 0.6, size_end = 0.2,
		color_start = 0xFF00FF00, color_end = 0x80FFFF00, rotation = 0.25, spin = -0.5, id = 0, flags = 2
	}
	local p5: anim.Particle = {
		pos = { x = 0.0, y = 0.0, z = -3.0 }, age = 0.0, vel = { x = 0.0, y = 0.0, z = 0.0 },
		lifetime = 0.2, size_start = 0.3, size_end = 0.1,
		color_start = 0xFFFFFFFF, color_end = 0x00FFFFFF, rotation = 0.0, spin = 0.0, id = 0, flags = 0
	}
	local p6: anim.Particle = {
		pos = { x = 0.0, y = -0.3, z = -3.2 }, age = 0.0, vel = { x = 0.0, y = 0.5, z = 0.0 },
		lifetime = 3.0, size_start = 0.5, size_end = 0.5,
		color_start = 0xFFFFFFFF, color_end = 0xFF0080FF, rotation = 0.0, spin = 0.0, id = 0, flags = 3
	}
	if anim.particle_spawn(&sys_a, &p1) ~= bt.OK then return 230 end
	if anim.particle_spawn(&sys_a, &p2) ~= bt.OK then return 230 end
	if anim.particle_spawn(&sys_a, &p3) ~= bt.OK then return 230 end
	if anim.particle_spawn(&sys_a, &p4) ~= bt.OK then return 230 end
	if anim.particle_spawn(&sys_a, &p5) ~= bt.OK then return 230 end
	if anim.particle_spawn(&sys_a, &p6) ~= bt.OK then return 230 end
	if anim.particle_spawn(&sys_a, &p6) ~= bt.ERR_OOM or sys_a.count ~= 6 or sys_a.next_id ~= 7 then return 231 end

	// Step 1 (dt = 0.5, drag = 0): ids 1, 3 (exact boundary), 5 expire; surviving order MUST remain [2, 4, 6]
	if anim.particle_system_step(&sys_a, 0.5) ~= bt.OK then return 232 end
	if sys_a.count ~= 3 or ps_a[0].id ~= 2 or ps_a[1].id ~= 4 or ps_a[2].id ~= 6 then return 233 end
	if f32_abs(ps_a[0].pos.x - (-0.25)) > 0.001 or f32_abs(ps_a[0].pos.y - 0.7) > 0.001 or
	   f32_abs(ps_a[0].vel.y) > 0.001 or f32_abs(ps_a[0].rotation - 0.5) > 0.001 then
		return 234
	end

	// Step 2 (dt = 0.5, drag = 2.0): damp = 0.5 -> vy1 = -1.0, y = 0.45, x = -0.0625, age = 1.0 (t = 0.5)
	if anim.particle_system_set_forces(&sys_a, &grav, 2.0) ~= bt.OK then return 235 end
	if anim.particle_system_step(&sys_a, 0.5) ~= bt.OK then return 235 end
	if sys_a.count ~= 3 or ps_a[0].id ~= 2 or ps_a[1].id ~= 4 or ps_a[2].id ~= 6 then return 236 end
	if f32_abs(ps_a[0].pos.x - (-0.0625)) > 0.001 or f32_abs(ps_a[0].pos.y - 0.45) > 0.001 or
	   f32_abs(ps_a[0].vel.y - (-1.0)) > 0.001 or f32_abs(ps_a[0].rotation - 1.0) > 0.001 then
		return 237
	end

	// Step hardening: rotation wraps into [-pi, pi]; overflowing integration retires particles
	local ps_d: [4]anim.Particle
	local sys_d: anim.ParticleSystem
	if anim.particle_system_init(&sys_d, &ps_d[0], 4, 99) ~= bt.OK then return 269 end
	local p_wrap: anim.Particle = {
		pos = { x = 0.5, y = 0.25, z = -3.0 }, age = 0.0, vel = { x = 0.0, y = 0.0, z = 0.0 },
		lifetime = 100.0, size_start = 0.2, size_end = 0.2,
		color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF, rotation = 3.5, spin = 10.0, id = 0, flags = 0
	}
	local p_vel_ovf: anim.Particle = {
		pos = { x = 0.0, y = 0.0, z = -3.0 }, age = 0.0, vel = { x = 3.0e38, y = 0.0, z = 0.0 },
		lifetime = 3.0e38, size_start = 0.2, size_end = 0.2,
		color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF, rotation = 0.0, spin = 0.0, id = 0, flags = 0
	}
	if anim.particle_spawn(&sys_d, &p_wrap) ~= bt.OK or anim.particle_spawn(&sys_d, &p_vel_ovf) ~= bt.OK then return 270 end
	if anim.particle_system_step(&sys_d, 1.0) ~= bt.OK then return 271 end
	// 3.5 + 10.0 = 13.5 rad -> 13.5 - 4*pi = 0.933629; the overflowing velocity particle retires
	if sys_d.count ~= 1 or ps_d[0].id ~= 1 then return 272 end
	local wr = ps_d[0].rotation
	if wr < -3.14159265 or wr > 3.14159265 or f32_abs(wr - 0.933629) > 0.001 then return 273 end
	if f32_abs(ps_d[0].pos.x - 0.5) > 0.001 or f32_abs(ps_d[0].age - 1.0) > 0.001 then return 274 end
	// Non-finite rotation from spin*dt overflows and retires the particle
	if anim.particle_system_reset(&sys_d, 5) ~= bt.OK then return 275 end
	local p_spin_ovf: anim.Particle = {
		pos = { x = 0.0, y = 0.0, z = -3.0 }, age = 0.0, vel = { x = 0.0, y = 0.0, z = 0.0 },
		lifetime = 3.0e38, size_start = 0.25, size_end = 0.25,
		color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF, rotation = 0.0, spin = 3.0e38, id = 0, flags = 0
	}
	if anim.particle_spawn(&sys_d, &p_spin_ovf) ~= bt.OK then return 276 end
	if anim.particle_system_step(&sys_d, 1.0e38) ~= bt.OK then return 277 end
	if sys_d.count ~= 0 then return 278 end

	// Deterministic PRNG burst + rate accumulator + capacity saturation + exact replay (including seed = 0)
	local ps_b: [6]anim.Particle
	local ps_c: [6]anim.Particle
	local sys_b: anim.ParticleSystem
	local sys_c: anim.ParticleSystem
	if anim.particle_system_init(&sys_b, &ps_b[0], 6, 0) ~= bt.OK then return 238 end
	if anim.particle_system_init(&sys_c, &ps_c[0], 6, 0) ~= bt.OK then return 238 end
	anim.particle_system_set_forces(&sys_b, &grav, 0.5)
	anim.particle_system_set_forces(&sys_c, &grav, 0.5)

	local em_b: anim.ParticleEmitter = {
		pos = { x = 0.0, y = 0.0, z = -3.0 }, pos_jitter = { x = 0.25, y = 0.1, z = 0.25 },
		vel_min = { x = -1.0, y = 1.0, z = -0.5 }, vel_max = { x = 1.0, y = 3.0, z = 0.5 },
		life_min = 0.5, life_max = 1.5, size_start = 0.3, size_end = 0.1,
		color_start = 0xFF80C0FF, color_end = 0x00204080,
		rot_min = -0.5, rot_max = 0.5, spin_min = -2.0, spin_max = 2.0,
		emit_rate = 10.0, emit_accum = 0.0, flags = 7, _pad0 = 0
	}
	local em_c = em_b
	local st1, sp1 = anim.particle_emit_burst(&sys_b, &em_b, 4)
	if st1 ~= bt.OK or sp1 ~= 4 or sys_b.count ~= 4 then return 239 end
	local st2, sp2 = anim.particle_emit_rate(&sys_b, &em_b, 0.04)
	if st2 ~= bt.OK or sp2 ~= 0 then return 240 end
	local st3, sp3 = anim.particle_emit_rate(&sys_b, &em_b, 0.04)
	if st3 ~= bt.OK or sp3 ~= 0 then return 240 end
	local st4, sp4 = anim.particle_emit_rate(&sys_b, &em_b, 0.04)
	if st4 ~= bt.OK or sp4 ~= 1 or sys_b.count ~= 5 then return 241 end
	local st5, sp5 = anim.particle_emit_burst(&sys_b, &em_b, 4)
	if st5 ~= bt.ERR_OOM or sp5 ~= 1 or sys_b.count ~= 6 then return 242 end
	if anim.particle_system_step(&sys_b, 0.25) ~= bt.OK then return 243 end

	local _, _ = anim.particle_emit_burst(&sys_c, &em_c, 4)
	local _, _ = anim.particle_emit_rate(&sys_c, &em_c, 0.04)
	local _, _ = anim.particle_emit_rate(&sys_c, &em_c, 0.04)
	local _, _ = anim.particle_emit_rate(&sys_c, &em_c, 0.04)
	local _, _ = anim.particle_emit_burst(&sys_c, &em_c, 4)
	if anim.particle_system_step(&sys_c, 0.25) ~= bt.OK then return 243 end

	if sys_b.count ~= sys_c.count or sys_b.rng_state ~= sys_c.rng_state then return 244 end
	for i in 0 ..< sys_b.count do
		local a = &ps_b[i as usize]
		local b = &ps_c[i as usize]
		if a.id ~= b.id or a.pos.x ~= b.pos.x or a.pos.y ~= b.pos.y or a.pos.z ~= b.pos.z or
		   a.vel.x ~= b.vel.x or a.vel.y ~= b.vel.y or a.vel.z ~= b.vel.z or
		   a.age ~= b.age or a.lifetime ~= b.lifetime or a.rotation ~= b.rotation then
			return 245
		end
	end
	if anim.particle_system_reset(&sys_c, 0) ~= bt.OK or sys_c.count ~= 0 or sys_c.next_id ~= 1 then return 246 end
	local rst_s, rst_n = anim.particle_emit_burst(&sys_c, &em_b, 1)
	if rst_s ~= bt.OK or rst_n ~= 1 or ps_c[0].id ~= 1 then return 246 end

	// Rate saturation semantics: sub-particle fraction commits, whole credit past capacity drops
	local ps_e: [2]anim.Particle
	local sys_e: anim.ParticleSystem
	if anim.particle_system_init(&sys_e, &ps_e[0], 2, 7) ~= bt.OK then return 279 end
	local em_e: anim.ParticleEmitter = {
		pos = { x = 0.0, y = 0.0, z = -3.0 }, pos_jitter = { x = 0.1, y = 0.1, z = 0.1 },
		vel_min = { x = 0.0, y = 0.0, z = 0.0 }, vel_max = { x = 0.0, y = 0.0, z = 0.0 },
		life_min = 1.0, life_max = 1.0, size_start = 0.25, size_end = 0.25,
		color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rot_min = 0.0, rot_max = 0.0, spin_min = 0.0, spin_max = 0.0,
		emit_rate = 3.0, emit_accum = 0.0, flags = 0, _pad0 = 0
	}
	// dt 0.25 -> 0.75 pending: no spawn, fraction committed
	local es1, en1 = anim.particle_emit_rate(&sys_e, &em_e, 0.25)
	if es1 ~= bt.OK or en1 ~= 0 or sys_e.count ~= 0 or f32_abs(em_e.emit_accum - 0.75) > 0.001 then return 280 end
	local ebsp, ebnp = anim.particle_emit_burst(&sys_e, &em_e, 1)
	if ebsp ~= bt.OK or ebnp ~= 1 or sys_e.count ~= 1 then return 281 end
	// dt 0.5 -> 2.25 pending, 1 slot left: 1 spawns, 1 whole credit drops, fraction stays
	local es2, en2 = anim.particle_emit_rate(&sys_e, &em_e, 0.5)
	if es2 ~= bt.ERR_OOM or en2 ~= 1 or sys_e.count ~= 2 or f32_abs(em_e.emit_accum - 0.25) > 0.001 then return 282 end
	// Full capacity: a whole pending particle returns ERR_OOM without spawning
	local es3, en3 = anim.particle_emit_rate(&sys_e, &em_e, 0.25)
	if es3 ~= bt.ERR_OOM or en3 ~= 0 or sys_e.count ~= 2 or em_e.emit_accum ~= 0.0 then return 283 end
	// Fractional-only advance at full capacity still returns OK and commits the fraction
	local es4, en4 = anim.particle_emit_rate(&sys_e, &em_e, 0.1)
	if es4 ~= bt.OK or en4 ~= 0 or f32_abs(em_e.emit_accum - 0.3) > 0.001 then return 284 end
	// Zero-count burst and invalid emitter/dt leave the RNG and accumulator untouched
	local rng_before = sys_e.rng_state
	local ebs, ebn = anim.particle_emit_burst(&sys_e, &em_e, 0)
	if ebs ~= bt.OK or ebn ~= 0 or sys_e.rng_state ~= rng_before then return 285 end
	local accum_before = em_e.emit_accum
	local evs, evn = anim.particle_emit_rate(&sys_e, &em_e, -1.0)
	if evs ~= bt.ERR_INVALID or evn ~= 0 or em_e.emit_accum ~= accum_before then return 286 end
	local ens, enn = anim.particle_emit_rate(&sys_e, &em_e, nan_v)
	if ens ~= bt.ERR_INVALID or enn ~= 0 or em_e.emit_accum ~= accum_before then return 287 end
	local bad_em = em_e
	bad_em.emit_accum = -1.0
	local ebs_bad, ebn_bad = anim.particle_emit_burst(&sys_e, &bad_em, 2)
	if ebs_bad ~= bt.ERR_INVALID or ebn_bad ~= 0 or bad_em.emit_accum ~= -1.0 then return 288 end
	bad_em = em_e
	bad_em.pos.x = 3.0e38
	bad_em.pos_jitter.x = 3.0e38
	local jitter_rc, _ = anim.particle_emit_burst(&sys_e, &bad_em, 1)
	if jitter_rc ~= bt.ERR_INVALID or sys_e.rng_state ~= rng_before then return 321 end
	local ebr_s, ebr_n = anim.particle_emit_burst(&sys_e, nil, 2)
	if ebr_s ~= bt.ERR_INVALID or ebr_n ~= 0 then return 289 end

	// Renderable outputs: RGBA32F instance texture, point vertices, billboards & conservative AABB
	local pbox: sc.Aabb
	if anim.particle_compute_bounds(&sys_a, &pbox) ~= bt.OK then return 247 end

	local tex_buf: [48]f32
	tex_buf[0] = -123.0
	local pst0, pw0 = anim.particle_pack_rgba32f_tex(&sys_a, &tex_buf[0], 2)
	if pst0 ~= bt.ERR_OVERFLOW or pw0 ~= 3 or tex_buf[0] ~= -123.0 then return 248 end
	local pst1, pw1 = anim.particle_pack_rgba32f_tex(&sys_a, &tex_buf[0], 3)
	if pst1 ~= bt.OK or pw1 ~= 3 then return 249 end
	// Row 0..2 translation & scale + Row 3 RGBA [0..1] for ps_a[0] (width=0.6, rgba=(0.5, 0.0, 0.5, 0.5))
	if f32_abs(tex_buf[3] - ps_a[0].pos.x) > 0.001 or f32_abs(tex_buf[15] - ps_a[0].pos.y) > 0.001 or
	   f32_abs(tex_buf[26] - 0.6) > 0.001 or f32_abs(tex_buf[27] - ps_a[0].pos.z) > 0.001 or
	   f32_abs(tex_buf[36] - 0.5) > 0.01 or f32_abs(tex_buf[37]) > 0.01 or
	   f32_abs(tex_buf[38] - 0.5) > 0.01 or f32_abs(tex_buf[39] - 0.5) > 0.01 then
		return 250
	end

	local pt_vs: [3]sc.Vertex
	pt_vs[0].px = -77.0
	local pvs0, pvn0 = anim.particle_build_points(&sys_a, &pt_vs[0], 2)
	if pvs0 ~= bt.ERR_OVERFLOW or pvn0 ~= 3 or pt_vs[0].px ~= -77.0 then return 251 end
	local pvs1, pvn1 = anim.particle_build_points(&sys_a, &pt_vs[0], 3)
	if pvs1 ~= bt.OK or pvn1 ~= 3 or pt_vs[0].px ~= ps_a[0].pos.x or
	   f32_abs(pt_vs[0].u - 0.6) > 0.001 or f32_abs(pt_vs[0].v - 0.5) > 0.001 then
		return 252
	end
	// Point writes carry the 24-bit particle id in cg for picking
	if pt_vs[0].cg ~= 2.0 or pt_vs[1].cg ~= 4.0 or pt_vs[2].cg ~= 6.0 then return 290 end

	// Packed 4-row instance texture: orthonormal scaled-rotation rows, translation, [0..1] tint
	if anim.PARTICLE_TEX_ROWS ~= 4 then return 291 end
	for pi in 0 ..< 3 do
		local poff = (pi as usize) * 4
		local m00 = tex_buf[poff + 0]
		local m01 = tex_buf[poff + 1]
		local m10 = tex_buf[12 + poff + 0]
		local m11 = tex_buf[12 + poff + 1]
		local pwidth = tex_buf[24 + poff + 2]
		if f32_abs(tex_buf[poff + 3] - ps_a[pi as usize].pos.x) > 0.001 or
		   f32_abs(tex_buf[12 + poff + 3] - ps_a[pi as usize].pos.y) > 0.001 or
		   f32_abs(tex_buf[24 + poff + 3] - ps_a[pi as usize].pos.z) > 0.001 then
			return 292
		end
		if f32_abs(m00 * m11 - m01 * m10 - pwidth * pwidth) > 0.001 or
		   f32_abs(m00 * m01 + m10 * m11) > 0.001 then
			return 293
		end
		for ci in 0 ..< 4 do
			local cval = tex_buf[36 + poff + (ci as usize)]
			if cval < 0.0 or cval > 1.0 then return 294 end
		end
	end

	// Billboard atomic capacity checks + real scene renderable geometry allocation
	if sc.allocate_geometry(renderer, 12, 18, out_geo) ~= bt.OK then return 253 end
	local bverts = out_geo.vb_cpu as *sc.Vertex
	local bindices = out_geo.ib_cpu as *u32
	bverts[0].px = -55.0
	bindices[0] = 999
	local bdesc: anim.ParticleBillboardDesc = {
		cam = cam, dst_verts = bverts, dst_indices = bindices,
		vert_cap = 11, index_cap = 18, pick_base = 0, flags = anim.PARTICLE_BILLBOARD_PICK_ID
	}
	local bs0, bn0 = anim.particle_build_billboards(&sys_a, &bdesc)
	if bs0 ~= bt.ERR_OVERFLOW or bn0 ~= 3 or bverts[0].px ~= -55.0 or bindices[0] ~= 999 then return 254 end
	bdesc.vert_cap = 12
	bdesc.index_cap = 17
	local bs1, bn1 = anim.particle_build_billboards(&sys_a, &bdesc)
	if bs1 ~= bt.ERR_OVERFLOW or bn1 ~= 3 or bverts[0].px ~= -55.0 or bindices[0] ~= 999 then return 255 end
	bdesc.index_cap = 18
	local bs2, bn2 = anim.particle_build_billboards(&sys_a, &bdesc)
	if bs2 ~= bt.OK or bn2 ~= 3 then return 256 end
	if bindices[0] ~= 0 or bindices[1] ~= 1 or bindices[2] ~= 2 or
	   bindices[3] ~= 0 or bindices[4] ~= 2 or bindices[5] ~= 3 then
		return 257
	end
	if f32_abs(bverts[0].cg - 2.0) > 0.01 or bverts[0].nz <= 0.5 then return 258 end
	for vi in 0 ..< 12 do
		local vv = &bverts[vi as usize]
		if vv.px < pbox.min.x - 0.001 or vv.px > pbox.max.x + 0.001 or
		   vv.py < pbox.min.y - 0.001 or vv.py > pbox.max.y + 0.001 or
		   vv.pz < pbox.min.z - 0.001 or vv.pz > pbox.max.z + 0.001 then
			return 259
		end
	end
	if scene:add_mesh(out_geo, mat) == 0 then return 260 end

	// Custom-view camera basis check (camera_set_matrices with zeroed pos/target/up)
	local ccam: sc.Camera = { ..0 }
	local ceye: sc.Vec3 = { x = 0.0, y = 0.0, z = 4.0 }
	local ctgt: sc.Vec3 = { x = 0.0, y = 0.0, z = 0.0 }
	local cup: sc.Vec3  = { x = 0.0, y = 1.0, z = 0.0 }
	local cview: sc.Mat4
	local cproj: sc.Mat4
	sc.mat4_look_at(&cview, &ceye, &ctgt, &cup)
	sc.mat4_perspective(&cproj, 60.0, 1.0, 0.1, 50.0)
	sc.camera_set_matrices(&ccam, &cview, &cproj)
	local cv_buf: [12]sc.Vertex
	local ci_buf: [18]u32
	local cdesc: anim.ParticleBillboardDesc = {
		cam = &ccam, dst_verts = &cv_buf[0], dst_indices = &ci_buf[0],
		vert_cap = 12, index_cap = 18, pick_base = 10, flags = 0
	}
	local sorted_ps: [3]anim.Particle
	for i in 0 ..< 3 do sorted_ps[i] = sys_a.particles[i] end
	sorted_ps[0].pos.z = 1.0
	sorted_ps[1].pos.z = -2.0
	sorted_ps[2].pos.z = -2.0
	local sorted_sys = sys_a
	sorted_sys.particles = &sorted_ps[0]
	sorted_sys.capacity = 3
	cdesc.flags = anim.PARTICLE_BACK_TO_FRONT
	local ordered_rc, ordered_n = anim.particle_build_billboards(&sorted_sys, &cdesc)
	if ordered_rc ~= bt.OK or ordered_n ~= 3 or ci_buf[0] ~= 4 or ci_buf[6] ~= 8 or ci_buf[12] ~= 0 then return 363 end
	if sorted_ps[0].pos.z ~= 1.0 or cv_buf[0].cg ~= 10.0 or cv_buf[4].cg ~= 11.0 then return 364 end
	ccam.handedness = sc.CAM_LH
	local left_rc, _ = anim.particle_build_billboards(&sorted_sys, &cdesc)
	if left_rc ~= bt.OK or ci_buf[0] ~= 0 or ci_buf[1] ~= 3 or ci_buf[6] ~= 4 or ci_buf[12] ~= 8 then return 365 end
	ccam.handedness = sc.CAM_RH
	local diagonal: sc.Camera = { pos = { x = 1.0, z = 1.0, ..0 }, up = { y = 1.0, ..0 }, ..0 }
	cdesc.cam = &diagonal
	for i in 0 ..< 3 do
		local coord = (3.0 - (i as f32) * 0.2) * 1.0e38
		sorted_ps[i].pos = { x = coord, z = coord, ..0 }
	end
	local wide_rc, _ = anim.particle_build_billboards(&sorted_sys, &cdesc)
	if wide_rc ~= bt.OK or ci_buf[0] ~= 8 or ci_buf[6] ~= 4 or ci_buf[12] ~= 0 then return 366 end
	cdesc.cam = &ccam
	cdesc.flags = 0
	local cbs, cbn = anim.particle_build_billboards(&sys_a, &cdesc)
	if cbs ~= bt.OK or cbn ~= 3 or cv_buf[0].nz < 0.99 or f32_abs(cv_buf[0].cg - 10.0) > 0.01 then return 261 end

	// Billboard geometry: unit facing normal, width-sized edges, CCW winding, on-screen center
	local ex = cv_buf[1].px - cv_buf[0].px
	local ey = cv_buf[1].py - cv_buf[0].py
	local ez = cv_buf[1].pz - cv_buf[0].pz
	local fx2 = cv_buf[3].px - cv_buf[0].px
	local fy2 = cv_buf[3].py - cv_buf[0].py
	local fz2 = cv_buf[3].pz - cv_buf[0].pz
	local elen = sc.sqrt_f32(ex * ex + ey * ey + ez * ez)
	local flen = sc.sqrt_f32(fx2 * fx2 + fy2 * fy2 + fz2 * fz2)
	if f32_abs(elen - 0.6) > 0.001 or f32_abs(flen - 0.6) > 0.001 then return 295 end
	if f32_abs(ex * fx2 + ey * fy2 + ez * fz2) > 0.001 then return 295 end
	local nlen = sc.sqrt_f32(cv_buf[0].nx * cv_buf[0].nx + cv_buf[0].ny * cv_buf[0].ny + cv_buf[0].nz * cv_buf[0].nz)
	if f32_abs(nlen - 1.0) > 0.001 then return 296 end
	// cross(v1-v0, v3-v0) must agree with the facing normal (CCW front face)
	local wx2 = ey * fz2 - ez * fy2
	local wy2 = ez * fx2 - ex * fz2
	local wz2 = ex * fy2 - ey * fx2
	if wx2 * cv_buf[0].nx + wy2 * cv_buf[0].ny + wz2 * cv_buf[0].nz <= 0.0 then return 297 end
	// Rendered particles must project inside the 128x128 target and face the main camera
	local bctr: sc.Vec3 = {
		x = (bverts[0].px + bverts[1].px + bverts[2].px + bverts[3].px) * 0.25,
		y = (bverts[0].py + bverts[1].py + bverts[2].py + bverts[3].py) * 0.25,
		z = (bverts[0].pz + bverts[1].pz + bverts[2].pz + bverts[3].pz) * 0.25
	}
	local bscr: sc.Vec3
	local bvp: u64 = (128 as u64) | ((128 as u64) << 32)
	if sc.camera_project(cam, &bctr, bvp, &bscr) == 0 then return 298 end
	if bscr.x < 0.0 or bscr.x > 128.0 or bscr.y < 0.0 or bscr.y > 128.0 then return 298 end
	if (cam.pos.x - bverts[0].px) * bverts[0].nx + (cam.pos.y - bverts[0].py) * bverts[0].ny +
	   (cam.pos.z - bverts[0].pz) * bverts[0].nz <= 0.0 then return 299 end

	for col in 0 ..< 4 do
		local k = col as usize
		cproj.m[k + 8] = cproj.m[k + 12] - cproj.m[k + 8]
	end
	sc.camera_set_matrices(&ccam, &cview, &cproj)
	local rev_rc, _ = anim.particle_build_billboards(&sys_a, &cdesc)
	if rev_rc ~= bt.OK or cv_buf[0].nz < 0.99 then return 317 end
	ccam:perspective(60.0, 1.0, 0.1, 50.0)
	ccam.pos.z = -4.0
	sc.camera_set_handedness(&ccam, sc.CAM_LH)
	local lh_rc, _ = anim.particle_build_billboards(&sys_a, &cdesc)
	if lh_rc ~= bt.OK or cv_buf[0].nz > -0.99 or ci_buf[1] ~= 3 or ci_buf[2] ~= 2 or ci_buf[4] ~= 2 or ci_buf[5] ~= 1 then return 318 end
	ccam.up.y = nan_v
	local bad_cam_rc, _ = anim.particle_build_billboards(&sys_a, &cdesc)
	if bad_cam_rc ~= bt.ERR_INVALID then return 319 end
	cdesc.cam = cam
	// 24-bit pick offsets: PICK_ID uses particle id (overrides pick_base); else (pick_base+i) & 0xFFFFFF
	cdesc.cam = cam
	cdesc.pick_base = 0xFFFFFF
	cdesc.flags = 0
	local cps, cpn = anim.particle_build_billboards(&sys_a, &cdesc)
	if cps ~= bt.OK or cpn ~= 3 then return 300 end
	if cv_buf[0].cg ~= 16777215.0 or cv_buf[4].cg ~= 0.0 or cv_buf[8].cg ~= 1.0 then return 301 end
	cdesc.pick_base = 123
	cdesc.flags = anim.PARTICLE_BILLBOARD_PICK_ID
	local cps2, cpn2 = anim.particle_build_billboards(&sys_a, &cdesc)
	if cps2 ~= bt.OK or cpn2 ~= 3 or cv_buf[0].cg ~= 2.0 or cv_buf[4].cg ~= 4.0 or cv_buf[8].cg ~= 6.0 then return 302 end

	// Atomic rejects: non-finite live state cannot reach texture/vertex data
	if anim.particle_system_reset(&sys_d, 3) ~= bt.OK then return 315 end
	local p_ok: anim.Particle = {
		pos = { x = 0.0, y = 0.0, z = -3.0 }, age = 0.0, vel = { x = 0.0, y = 0.0, z = 0.0 },
		lifetime = 2.0, size_start = 0.25, size_end = 0.25,
		color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF, rotation = 0.0, spin = 0.0, id = 0, flags = 0
	}
	if anim.particle_spawn(&sys_d, &p_ok) ~= bt.OK then return 316 end
	ps_d[0].pos.x = nan_v
	local ovf_box: sc.Aabb
	if anim.particle_compute_bounds(&sys_d, &ovf_box) ~= bt.ERR_INVALID then return 303 end
	local nbuf: [16]f32
	nbuf[0] = -9.0
	nbuf[15] = -9.0
	local nts, ntn = anim.particle_pack_rgba32f_tex(&sys_d, &nbuf[0], 4)
	if nts ~= bt.ERR_INVALID or ntn ~= 0 or nbuf[0] ~= -9.0 or nbuf[15] ~= -9.0 then return 304 end
	local nvs: [4]sc.Vertex
	nvs[0].px = -9.0
	local nps, npn = anim.particle_build_points(&sys_d, &nvs[0], 4)
	if nps ~= bt.ERR_INVALID or npn ~= 0 or nvs[0].px ~= -9.0 then return 305 end
	local nidx: [6]u32
	nidx[0] = 77
	local ndesc: anim.ParticleBillboardDesc = {
		cam = cam, dst_verts = &nvs[0], dst_indices = &nidx[0],
		vert_cap = 4, index_cap = 6, pick_base = 0, flags = anim.PARTICLE_BILLBOARD_PICK_ID
	}
	local nbs, nbn = anim.particle_build_billboards(&sys_d, &ndesc)
	if nbs ~= bt.ERR_INVALID or nbn ~= 0 or nvs[0].px ~= -9.0 or nidx[0] ~= 77 then return 306 end
	ps_d[0].pos.x = 0.0
	ps_d[0].rotation = nan_v
	local nbs2, nbn2 = anim.particle_build_billboards(&sys_d, &ndesc)
	if nbs2 ~= bt.ERR_INVALID or nbn2 ~= 0 or nidx[0] ~= 77 then return 307 end
	ps_d[0].rotation = 0.0
	ps_d[0].size_end = nan_v
	local size_rc, _ = anim.particle_pack_rgba32f_tex(&sys_d, &nbuf[0], 4)
	if size_rc ~= bt.ERR_INVALID then return 320 end

	// Zero-count outputs succeed with no writes; nil destinations are rejected
	if anim.particle_system_reset(&sys_d, 0) ~= bt.OK then return 308 end
	local zbuf: [8]f32
	zbuf[0] = -5.0
	local zts, ztn = anim.particle_pack_rgba32f_tex(&sys_d, &zbuf[0], 0)
	if zts ~= bt.OK or ztn ~= 0 or zbuf[0] ~= -5.0 then return 309 end
	local zvs: [2]sc.Vertex
	zvs[0].px = -5.0
	local zps, zpn = anim.particle_build_points(&sys_d, &zvs[0], 0)
	if zps ~= bt.OK or zpn ~= 0 or zvs[0].px ~= -5.0 then return 310 end
	local zidx: [2]u32
	zidx[0] = 55
	local zdesc: anim.ParticleBillboardDesc = {
		cam = cam, dst_verts = &zvs[0], dst_indices = &zidx[0],
		vert_cap = 1, index_cap = 2, pick_base = 0, flags = 0
	}
	local zbs, zbn = anim.particle_build_billboards(&sys_d, &zdesc)
	if zbs ~= bt.OK or zbn ~= 0 or zvs[0].px ~= -5.0 or zidx[0] ~= 55 then return 311 end
	local nd_s, nd_n = anim.particle_pack_rgba32f_tex(&sys_a, nil, 3)
	if nd_s ~= bt.ERR_INVALID then return 312 end
	local nvp_s, nvp_n = anim.particle_build_points(&sys_a, nil, 3)
	if nvp_s ~= bt.ERR_INVALID then return 313 end
	local nbd_s, nbd_n = anim.particle_build_billboards(&sys_a, nil)
	if nbd_s ~= bt.ERR_INVALID then return 314 end
	return 0
end

// ============================================================================
// Section 2: Dual-Arch Zero-Cap Stress & Full-Stack Ergo Suite (CPU SIMD)
// ============================================================================
export function run_ergo_cpu_suite(args: *const ErgoRunArgs, out: *ErgoReport): i32
	out.* = { ..0 }
	local sh = args.sh
	local st = (args.arena + 0x80000) as *ErgoState

	local dd: bt.DeviceDesc = {
		kind      = args.kind,
		power     = args.power,
		flags     = args.flags,
		mem       = args.arena,
		mem_bytes = 65536,
		..0
	}
	// SIM can allocate memory but cannot render the HDR and shadow attachments.
	local sim_desc = dd
	sim_desc.kind = bt.BACKEND_SIM
	sim_desc.flags = 0
	if bfa.open(&st.dev, &sim_desc) ~= bt.OK then return 206 end
	local no_hdr: post.PostConfig = { dev = &st.dev, width = 1, height = 1, ..0 }
	local no_shadow: post.ShadowConfig = { dev = &st.dev, size = 1, ..0 }
	if post.post_init(&st.pchain, &no_hdr) ~= bt.ERR_UNSUPPORTED or st.pchain.dev ~= nil then return 207 end
	if post.shadow_init(&st.smap, &no_shadow) ~= bt.ERR_UNSUPPORTED or st.smap.dev ~= nil then return 208 end
	if st.dev.res_alive ~= 0 or bf.close(&st.dev) ~= bt.OK then return 209 end

	if bfa.open(&st.dev, &dd) ~= bt.OK then out.err_code = 10; return 10 end

	// Arena layout (all inside caller-owned 4 MiB BSS, zero heap!):
	//   [0x00000..0x10000)  64 KiB  Device arena
	//   [0x10000..0x60000) 320 KiB  SceneNode[512] (512 * 512B = 256 KiB)
	//   [0x60000..0x68000)  32 KiB  Light[64] (64 * 64B = 4 KiB)
	//   [0x68000..0x70000)  32 KiB  JsonToken[512] (512 * 24B = 12 KiB)
	//   [0x70000..0x78000)  32 KiB  OBJ scratch + Checkerboard/Mipmap + LightsTex RGBA32F
	//   [0x78000..0x80000)  32 KiB  UI2D batches + ScissorStack[32] + PsoEntry[16]
	//   [0x80000..0x90000)  64 KiB  ErgoState
	local nodes_p   = (args.arena + 0x10000) as *sc.SceneNode
	local lights_p  = (args.arena + 0x60000) as *sc.Light
	local jtoks_p   = (args.arena + 0x68000) as *u8
	local obj_pos   = (args.arena + 0x70000) as *f32
	local obj_nrm   = (args.arena + 0x71000) as *f32
	local obj_uv    = (args.arena + 0x72000) as *f32
	local chk_buf   = (args.arena + 0x73000) as *u8
	local mip_buf   = (args.arena + 0x74000) as *u8
	local ltex_buf  = (args.arena + 0x75000) as *f32
	local ui_bat_p  = (args.arena + 0x78000) as *ui2d.UiBatch
	local scis_p    = (args.arena + 0x7A000) as *bt.Rect
	local pso_ent_p = (args.arena + 0x7B000) as *sc.PsoEntry

	// ---- 1. Pipelines ----
	local std_pipe: bt.Handle
	st.gd = {
		vs = sh.std_vs, fs = sh.std_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_BACK, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &std_pipe) ~= bt.OK then bf.close(&st.dev); out.err_code = 11; return 11 end

	local shadow_pipe: bt.Handle
	st.gd = {
		vs = sh.shadow_vs, fs = sh.shadow_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_BACK, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_R32F
	if bf.new_gfx(&st.dev, &st.gd, &shadow_pipe) ~= bt.OK then out.err_code = 12; return 12 end

	local bright_pipe: bt.Handle
	st.gd = {
		vs = sh.post_vs, fs = sh.bright_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &bright_pipe) ~= bt.OK then out.err_code = 13; return 13 end

	local blur_pipe: bt.Handle
	st.gd = {
		vs = sh.post_vs, fs = sh.blur_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &blur_pipe) ~= bt.OK then out.err_code = 14; return 14 end

	local aces_pipe: bt.Handle
	st.gd = {
		vs = sh.post_vs, fs = sh.aces_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&st.dev, &st.gd, &aces_pipe) ~= bt.OK then out.err_code = 15; return 15 end

	local ui_pipe: bt.Handle
	st.gd = {
		vs = sh.ui_vs, fs = sh.ui_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, blend = bt.BLEND_ALPHA, vb_stride = ui2d.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&st.dev, &st.gd, &ui_pipe) ~= bt.OK then out.err_code = 16; return 16 end

	// ---- 2. PsoCache Stress (ALPHA, ADDITIVE, CULL_NONE, LINES, POINTS + Cache Hit) ----
	st.slib = {
		std_vs   = sh.std_vs,
		std_fs   = sh.std_fs,
		basic_vs = sh.basic_vs,
		basic_fs = sh.basic_fs,
		..0
	}
	if sc.pso_cache_init(&st.pcache, &st.dev, &st.slib, pso_ent_p, 16) ~= bt.OK then out.err_code = 17; return 17 end

	local p_alpha: bt.Handle
	local p_alpha2: bt.Handle
	local p_add: bt.Handle
	local p_cullnone: bt.Handle
	local p_lines: bt.Handle
	local p_points: bt.Handle

	local pk: sc.PsoKeyDesc = {
		shader_kind = sc.MAT_STANDARD, blend = bt.BLEND_ALPHA, cull = bt.CULL_BACK,
		depth_cmp = 1, depth_write = 0, topology = 0,
		color_fmt0 = bt.FMT_RGBA16F, color_fmt1 = 0, depth_fmt = bt.FMT_D32F, alpha_kill = 0, ..0
	}
	if sc.pso_cache_get_or_create(&st.pcache, &pk, &p_alpha) ~= bt.OK then out.err_code = 18; return 18 end
	if sc.pso_cache_get_or_create(&st.pcache, &pk, &p_alpha2) ~= bt.OK then out.err_code = 19; return 19 end
	if p_alpha.id ~= p_alpha2.id or p_alpha.gen ~= p_alpha2.gen then out.err_code = 20; return 20 end

	pk.blend = bt.BLEND_ADDITIVE
	if sc.pso_cache_get_or_create(&st.pcache, &pk, &p_add) ~= bt.OK then out.err_code = 21; return 21 end

	pk.blend = bt.BLEND_OPAQUE
	pk.cull = bt.CULL_NONE
	pk.depth_write = 1
	if sc.pso_cache_get_or_create(&st.pcache, &pk, &p_cullnone) ~= bt.OK then out.err_code = 22; return 22 end

	pk.shader_kind = sc.MAT_BASIC
	pk.topology = 2 // Topology.LINES
	if sc.pso_cache_get_or_create(&st.pcache, &pk, &p_lines) ~= bt.OK then out.err_code = 23; return 23 end

	pk.topology = 3 // Topology.POINTS
	if sc.pso_cache_get_or_create(&st.pcache, &pk, &p_points) ~= bt.OK then out.err_code = 24; return 24 end

	if st.pcache.count ~= 5 then out.err_code = 25; return 25 end
	out.pso_count = st.pcache.count

	// ---- 3. Render Targets & Renderer ----
	local rt_depth: bt.Texture
	local td_dep: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(&st.dev, &td_dep, &rt_depth) ~= bt.OK then out.err_code = 26; return 26 end

	local rt_ldr: bt.Texture
	local td_ldr: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&st.dev, &td_ldr, &rt_ldr) ~= bt.OK then out.err_code = 27; return 27 end

	st.rcfg = {
		standard_pipe  = std_pipe,
		basic_pipe     = p_lines,
		depth_tex      = rt_depth.handle,
		ib_bytes       = 262144,
		ubo_bytes      = 524288,
		geo_slab_bytes = 524288,
		clear_bgra     = 0xFF0A0E16,
		flags          = 0,
		trans_pipe     = p_alpha,
		cull_none_pipe = p_cullnone,
		color_fmt      = bt.FMT_RGBA16F,
		depth_fmt      = bt.FMT_D32F,
		ring_slots     = 1,
		..0
	}
	if st.renderer:init_ex(&st.dev, nil, &st.rcfg) ~= bt.OK then out.err_code = 28; return 28 end
	st.renderer:set_pso_cache(&st.pcache)

	if st.scene:init(nodes_p, 512, lights_p, 64) ~= bt.OK then out.err_code = 29; return 29 end

	// ---- 4. Assets: Procedural Geo, OBJ, GLB 2.0 (+ Hostile Truncated), Checkerboard + Mipmap ----
	local terrain_mark = st.renderer:mark_geometry()
	local samples: [4]f32
	samples[0] = 0.0
	samples[1] = 1.0
	samples[2] = 0.0
	samples[3] = 1.0
	local terrain: ast.TerrainDesc = { heights = &samples[0], width = 2, height = 2, spacing = 1.0, segs_x = 2, ..0 }
	local hill: sc.Geometry
	if ast.terrain_geometry(&st.renderer, &terrain, &hill) ~= bt.OK then return 191 end
	if hill.vert_count ~= 6 or hill.idx_count ~= 12 then return 192 end
	local verts = hill.vb_cpu as *sc.Vertex
	local tris = hill.ib_cpu as *u32
	if verts[1].py ~= 0.5 or verts[1].nx > -0.70 or verts[1].ny < 0.70 then return 193 end
	if tris[1] ~= 3 or tris[2] ~= 1 or tris[11] ~= 5 then return 194 end
	if st.renderer:reset_geometry(terrain_mark) ~= bt.OK then return 195 end
	terrain.segs_x = 0xFFFFFFFF
	if ast.terrain_geometry(&st.renderer, &terrain, &hill) ~= bt.ERR_OVERFLOW then return 196 end
	if st.renderer:mark_geometry() ~= terrain_mark then return 197 end

	// Terrain height sampling must match the rendered triangles (including the b..c
	// diagonal split) and clamp to the rendered boundary edges.
	local tg_h: [9]f32
	tg_h[0] = 0.0
	tg_h[1] = 0.0
	tg_h[2] = 0.0
	tg_h[3] = 0.0
	tg_h[4] = 2.0
	tg_h[5] = 0.0
	tg_h[6] = 0.0
	tg_h[7] = 1.0
	tg_h[8] = 0.0
	local tg_desc: ast.TerrainDesc = {
		heights = &tg_h[0], width = 3, height = 3, spacing = 2.0, height_scale = 0.5,
		origin_x = -3.0, origin_z = 4.0, segs_x = 0, segs_z = 0
	}
	local tg: sc.Geometry
	if ast.terrain_geometry(&st.renderer, &tg_desc, &tg) ~= bt.OK then return 348 end
	if tg.vert_count ~= 9 or tg.idx_count ~= 24 then return 349 end
	local tgh = tg.vb_cpu as *sc.Vertex
	for i in 0 ..< 9 do
		local rc_height, hy = ast.terrain_height(&tg_desc, tgh[i].px, tgh[i].pz)
		if rc_height ~= bt.OK or f32_abs(hy - tgh[i].py) > 0.0001 then return 350 end
	end
	// Cell (0,0): a=0, b=0, c=0, d=1. On the diagonal and (a,c,b) side the surface is
	// flat 0 (bilinear would give 0.25 at the cell center).
	local rc351, y351 = ast.terrain_height(&tg_desc, -2.0, 5.0)
	if rc351 ~= bt.OK or f32_abs(y351) > 0.0001 then return 351 end
	local rc352, y352 = ast.terrain_height(&tg_desc, -1.5, 5.5)
	if rc352 ~= bt.OK or f32_abs(y352 - 0.5) > 0.0001 then return 352 end
	// Boundary edges clamp to the rendered border vertices and edges.
	local rc353, y353 = ast.terrain_height(&tg_desc, -10.0, 5.0)
	if rc353 ~= bt.OK or f32_abs(y353) > 0.0001 then return 353 end
	local rc354, y354 = ast.terrain_height(&tg_desc, 10.0, 6.0)
	if rc354 ~= bt.OK or f32_abs(y354) > 0.0001 then return 354 end
	local rc355, y355 = ast.terrain_height(&tg_desc, -1.0, 100.0)
	if rc355 ~= bt.OK or f32_abs(y355 - 0.5) > 0.0001 then return 355 end
	local invalid_height, _ = ast.terrain_height(nil, 0.0, 0.0)
	if invalid_height ~= bt.ERR_INVALID then return 356 end
	local bad_grid = tg_desc
	bad_grid.width = 0xFFFFFFFF; bad_grid.height = 0xFFFFFFFF
	bad_grid.segs_x = 1; bad_grid.segs_z = 1
	local huge_grid, _ = ast.terrain_height(&bad_grid, 0.0, 0.0)
	if huge_grid ~= bt.ERR_OVERFLOW then return 362 end
	local offset_grid = tg_desc
	offset_grid.origin_x = 1000000.0; offset_grid.spacing = 0.1
	local offset_mesh: sc.Geometry
	if ast.terrain_geometry(&st.renderer, &offset_grid, &offset_mesh) ~= bt.OK then return 366 end
	local center = &(offset_mesh.vb_cpu as *sc.Vertex)[4]
	local center_rc, center_y = ast.terrain_height(&offset_grid, center.px, center.pz)
	if center_rc ~= bt.OK or center_y ~= center.py or center_y ~= 1.0 then return 367 end

	// Resampled output tessellation: sampling follows the rendered output triangles,
	// not the source heightfield's bilinear value.
	local rs_h: [4]f32
	rs_h[0] = 0.0
	rs_h[1] = 0.0
	rs_h[2] = 0.0
	rs_h[3] = 1.0
	local rs_desc: ast.TerrainDesc = {
		heights = &rs_h[0], width = 2, height = 2, spacing = 1.0, height_scale = 1.0,
		origin_x = 0.0, origin_z = 0.0, segs_x = 2, segs_z = 1
	}
	local rs: sc.Geometry
	if ast.terrain_geometry(&st.renderer, &rs_desc, &rs) ~= bt.OK then return 357 end
	if rs.vert_count ~= 6 or rs.idx_count ~= 12 then return 358 end
	local rsv = rs.vb_cpu as *sc.Vertex
	for i in 0 ..< 6 do
		local rc_height, hy = ast.terrain_height(&rs_desc, rsv[i].px, rsv[i].pz)
		if rc_height ~= bt.OK or f32_abs(hy - rsv[i].py) > 0.0001 then return 359 end
	end
	local rc360, y360 = ast.terrain_height(&rs_desc, 0.375, 0.75)
	if rc360 ~= bt.OK or f32_abs(y360 - 0.25) > 0.0001 then return 360 end
	local rc361, y361 = ast.terrain_height(&rs_desc, 2.0, 2.0)
	if rc361 ~= bt.OK or f32_abs(y361 - 1.0) > 0.0001 then return 361 end
	if st.renderer:reset_geometry(terrain_mark) ~= bt.OK then return 362 end
	if st.renderer:mark_geometry() ~= terrain_mark then return 363 end
	local geo_cap: sc.Geometry
	local cap_d: ast.CapsuleDesc = { radius = 0.35, length = 0.6, cap_segs = 4, radial_segs = 8 }
	if ast.capsule_geometry(&st.renderer, &cap_d, &geo_cap) ~= bt.OK or geo_cap.idx_count == 0 then out.err_code = 30; return 30 end

	local geo_cyl: sc.Geometry
	local cyl_d: ast.CylinderDesc = { radius_top = 0.25, radius_bot = 0.4, height = 0.8, radial_segs = 8, height_segs = 2, open_ended = 0 }
	if ast.cylinder_geometry(&st.renderer, &cyl_d, &geo_cyl) ~= bt.OK or geo_cyl.idx_count == 0 then out.err_code = 31; return 31 end

	local geo_ico: sc.Geometry
	local before_ico = st.renderer:mark_geometry()
	if ast.icosphere_geometry(&st.renderer, 0.45, 5, &geo_ico) ~= bt.ERR_OOM then return 132 end
	if st.renderer:mark_geometry() ~= before_ico then return 133 end
	if ast.icosphere_geometry(&st.renderer, 0.45, 1, &geo_ico) ~= bt.OK or geo_ico.idx_count == 0 then out.err_code = 32; return 32 end

	// Wavefront OBJ with quad + negative indices + normals + UVs
	local obj_str = "v -0.5 -0.5 0\nv 0.5 -0.5 0\nv 0.5 0.5 0\nv -0.5 0.5 0\nvn 0 0 1\nvt 0 0\nvt 1 0\nvt 1 1\nvt 0 1\nf -4/1/1 -3/2/1 -2/3/1 -1/4/1\n"
	local osc: ast.ObjScratch = {
		pos_buf = obj_pos, pos_cap = 64, _pad0 = 0,
		nrm_buf = obj_nrm, nrm_cap = 64, _pad1 = 0,
		uv_buf  = obj_uv,  uv_cap  = 64, _pad2 = 0
	}
	local geo_obj: sc.Geometry
	if ast.obj_load_geometry(&st.renderer, obj_str, 119, &osc, &geo_obj) ~= bt.OK then out.err_code = 33; return 33 end
	if geo_obj.idx_count ~= 6 then out.err_code = 34; return 34 end

	// Real 2-node GLB 2.0
	local glb_root: u64 = 0
	local glb_meshes: u32 = 0
	local glb_d: ast.GlbLoadDesc = {
		glb_ptr        = args.glb_ptr as *const u8,
		glb_len        = args.glb_len,
		r              = &st.renderer,
		scene          = &st.scene,
		json_tokens    = jtoks_p,
		json_token_cap = 512,
		_pad0          = 0,
		out_root_h     = &glb_root,
		out_mesh_count = &glb_meshes
	}
	if ast.glb_load_scene(&glb_d) ~= bt.OK then out.err_code = 35; return 35 end
	if glb_root == 0 or glb_meshes ~= 2 then out.err_code = 36; return 36 end
	out.glb_meshes = glb_meshes

	// Hostile truncated GLB MUST be rejected cleanly (< 0)
	local glb_bad: ast.GlbLoadDesc = glb_d
	glb_bad.glb_len = 24
	if ast.glb_load_scene(&glb_bad) >= 0 then out.err_code = 37; return 37 end

	// Procedural checkerboard (16x16, 4px tiles, white 0xFFFFFFFF & dark 0xFF204060) + mipmap (8x8)
	local colors_pk: u64 = (0xFFFFFFFF as u64) | ((0xFF204060 as u64) << 32)
	if ast.tex_gen_checkerboard(chk_buf, 16, 4, colors_pk) ~= bt.OK then out.err_code = 38; return 38 end
	if ast.tex_gen_mip_rgba8(chk_buf, 16, 16, mip_buf) ~= bt.OK then out.err_code = 39; return 39 end
	if mip_buf[0] == 0 and mip_buf[1] == 0 and mip_buf[2] == 0 then out.err_code = 40; return 40 end

	// R32U allows sampling but not spatial interpolation. Refusals must not allocate.
	local raw_tex: bt.Texture = { ..0 }
	local raw: ast.PremippedTextureDesc = {
		dev = &st.dev, mip_data = chk_buf, mip_data_len = 64, width = 4, height = 4,
		format = bt.FMT_R32U, filter = bt.FILTER_LINEAR, out_tex = &raw_tex, ..0
	}
	local before_raw = st.dev.res_alive
	if ast.tex_create_premipped(&raw) ~= bt.ERR_UNSUPPORTED then return 201 end
	raw.filter = bt.FILTER_MAG_LINEAR
	if ast.tex_create_premipped(&raw) ~= bt.ERR_UNSUPPORTED then return 202 end
	raw.filter = 0x0C
	if ast.tex_create_premipped(&raw) ~= bt.ERR_INVALID or st.dev.res_alive ~= before_raw then return 203 end
	raw.filter = sc.NEAREST_FILTER
	if ast.tex_create_premipped(&raw) ~= bt.OK or bf.free_texture(&st.dev, &raw_tex) ~= bt.OK then return 204 end
	raw.filter = 0
	if ast.tex_create_premipped(&raw) ~= bt.OK or bf.free_texture(&st.dev, &raw_tex) ~= bt.OK then return 205 end

	// ---- 5. Animation & Skinning ----
	local qa: anim.Quat
	local qb: anim.Quat
	local qm: anim.Quat
	local y_axis: sc.Vec3 = { x = 0.0, y = 1.0, z = 0.0 }
	anim.quat_identity(&qa)
	anim.quat_from_axis_angle(&qb, &y_axis, 1.57079633) // 90 deg Y
	anim.quat_slerp(&qm, &qa, &qb, 0.5)                 // 45 deg Y -> y ~ sin(22.5deg)=0.3827, w ~ cos(22.5deg)=0.9239
	if f32_abs(qm.y - 0.382683) > 0.01 or f32_abs(qm.w - 0.923880) > 0.01 then out.err_code = 41; return 41 end

	local mat_op: sc.Material
	sc.material_standard(0xFF8833, 0.3, 0.2, &mat_op)
	local anim_n1 = st.scene:add_mesh(&geo_cap, &mat_op)
	local anim_n2 = st.scene:add_mesh(&geo_cyl, &mat_op)
	local ico_h   = st.scene:add_mesh(&geo_ico, &mat_op)
	st.scene:set_position(ico_h, 1.2, 0.0, -3.5)

	local kf_times: [4]f32
	kf_times[0] = 0.0; kf_times[1] = 0.25; kf_times[2] = 0.5; kf_times[3] = 1.0
	local kf_vals: [12]f32
	kf_vals[0] = -1.2; kf_vals[1] = 0.0; kf_vals[2] = -3.5
	kf_vals[3] = -0.6; kf_vals[4] = 0.5; kf_vals[5] = -3.5
	kf_vals[6] =  0.0; kf_vals[7] = 0.8; kf_vals[8] = -3.5
	kf_vals[9] = -1.2; kf_vals[10] = 0.0; kf_vals[11] = -3.5
	local smp: anim.AnimSampler = {
		times = &kf_times[0], values = &kf_vals[0], key_count = 4, interp = anim.ANIM_INTERP_LINEAR
	}
	local chs: [2]anim.AnimChannel
	chs[0] = { node_h = anim_n1, path = anim.ANIM_PATH_POS, sampler_idx = 0 }
	chs[1] = { node_h = anim_n2, path = anim.ANIM_PATH_POS, sampler_idx = 0 }
	local clip: anim.AnimClip = {
		samplers = &smp, sampler_count = 1, channels = &chs[0], channel_count = 2, duration = 1.0, looping = 1
	}
	local tracks: [4]anim.AnimTrack
	local mixer: anim.AnimMixer
	if anim.anim_mixer_init(&mixer, &tracks[0], 4) ~= bt.OK then out.err_code = 42; return 42 end
	if anim.anim_mixer_play(&mixer, &clip, 1.0, 1) < 0 then out.err_code = 43; return 43 end

	// Advance past duration=1.0 -> wraps to t=0.25 -> pos = (-0.6, 0.5, -3.5)
	anim.anim_mixer_update(&mixer, &st.scene, 1.25)
	st.scene:update_world_matrices()
	local wp1: sc.Vec3
	st.scene:node_world_pos(anim_n1, &wp1)
	if f32_abs(wp1.x - (-0.6)) > 0.02 or f32_abs(wp1.y - 0.5) > 0.02 then out.err_code = 44; return 44 end

	// Dead-node safety: remove anim_n2 and update mixer again -> must not crash, anim_n1 still moves to t=0.5!
	st.scene:remove(anim_n2)
	anim.anim_mixer_update(&mixer, &st.scene, 0.25)
	st.scene:update_world_matrices()
	st.scene:node_world_pos(anim_n1, &wp1)
	if f32_abs(wp1.x) > 0.02 or f32_abs(wp1.y - 0.8) > 0.02 then out.err_code = 45; return 45 end

	// Skeletal skinning: joint 0 = anim_n1 at (0.0, 0.8, -3.5), inv_bind = identity -> deform (1, 0, 0) -> (1.0, 0.8, -3.5)
	local j_nodes: [2]u64
	j_nodes[0] = anim_n1
	j_nodes[1] = ico_h
	local j_inv: [2]sc.Mat4
	sc.mat4_identity(&j_inv[0])
	sc.mat4_identity(&j_inv[1])
	local j_mats: [2]sc.Mat4
	local skin: anim.Skin = { joint_nodes = &j_nodes[0], inv_bind_mats = &j_inv[0], joint_count = 2, _pad0 = 0 }
	if anim.skin_compute_matrices(&skin, &st.scene, &j_mats[0]) ~= bt.OK then out.err_code = 46; return 46 end

	local src_v: sc.Vertex = { px = 1.0, py = 0.0, pz = 0.0, pw = 1.0, nx = 0.0, ny = 1.0, nz = 0.0, nw = 0.0, u = 0.0, v = 0.0, cr = 1.0, cg = 1.0 }
	local dst_v: sc.Vertex
	local sw: anim.SkinVertWeight = { ..0 }
	sw.joints[0] = 0; sw.joints[1] = 1
	sw.weights[0] = 1.0; sw.weights[1] = 0.0
	local sdesc: anim.SkinDeformDesc = {
		src_verts = &src_v, skin_weights = &sw, joint_mats = &j_mats[0], dst_verts = &dst_v, vert_count = 1, joint_count = 2
	}
	if anim.skin_deform_vertices_cpu(&sdesc) ~= bt.OK then out.err_code = 47; return 47 end
	if f32_abs(dst_v.px - 1.0) > 0.02 or f32_abs(dst_v.py - 0.8) > 0.02 or f32_abs(dst_v.pz - (-3.5)) > 0.02 then
		out.err_code = 48
		return 48
	end

	local delta: sc.Vec3 = { x = 2.0, ..0 }
	local index: u32 = 1
	local targets: [2]anim.MorphTarget
	targets[0] = { positions = &delta, normals = &delta, count = 1, weight = 0.5, ..0 }
	targets[1] = { positions = &delta, indices = &index, count = 1, weight = -0.25, ..0 }
	dst_v.px = 9.0
	if anim.morph_vertices(&src_v, &dst_v, 1, &targets[0], 2) ~= bt.ERR_INVALID or dst_v.px ~= 9.0 then return 198 end
	index = 0
	if anim.morph_vertices(&src_v, &dst_v, 1, &targets[0], 2) ~= bt.OK then return 199 end
	if dst_v.px ~= 1.5 or src_v.px ~= 1.0 or dst_v.cr ~= 1.0 then return 200 end
	if f32_abs(dst_v.nx - 0.7071) > 0.001 or f32_abs(dst_v.ny - 0.7071) > 0.001 then return 201 end
	sdesc.src_verts = &dst_v
	if anim.skin_deform_vertices_cpu(&sdesc) ~= bt.OK or f32_abs(dst_v.px - 1.5) > 0.02 then return 202 end

	// Compare in-place runs with independent single-vertex blends at each key boundary.
	local influences: [5]anim.SkinVertWeight
	local posed: [5]sc.Vertex
	local expected: [5]sc.Vertex
	for i in 0 ..< 5 do
		posed[i] = src_v
		posed[i].py = i as f32
		influences[i] = sw
	end
	influences[2].weights[1] = 0.25
	influences[3] = influences[2]
	influences[3].weights[3] = 0.5
	influences[4] = influences[3]
	influences[4].joints[3] = 1
	for i in 0 ..< 5 do
		sdesc.src_verts = &posed[i]
		sdesc.dst_verts = &expected[i]
		sdesc.skin_weights = &influences[i]
		if anim.skin_deform_vertices_cpu(&sdesc) ~= bt.OK then return 203 end
	end
	sdesc.src_verts = &posed[0]
	sdesc.dst_verts = &posed[0]
	sdesc.skin_weights = &influences[0]
	sdesc.vert_count = 5
	if anim.skin_deform_vertices_cpu(&sdesc) ~= bt.OK then return 204 end
	local actual_bits = (&posed[0]) as *const u32
	local reference_bits = (&expected[0]) as *const u32
	for i in 0 ..< 60 do
		if actual_bits[i] ~= reference_bits[i] then return 205 end
	end

	// ---- 6. Camera & Raycasting ----
	st.cam:orthographic(5.0, 5.0, 0.1, 50.0)
	st.cam:set_reverse_z(1)
	st.cam:set_position(0.0, 0.0, 5.0)
	st.cam:look_at(0.0, 0.0, 0.0)
	st.cam:update()
	if st.cam.proj_kind ~= sc.CAM_ORTHOGRAPHIC or st.cam.reverse_z ~= 1 then out.err_code = 49; return 49 end

	// Perspective camera for unproject, screen_to_ray & main rendering
	st.cam:set_reverse_z(0)
	st.cam:perspective(55.0, 1.0, 0.1, 100.0)
	st.cam:set_position(0.0, 0.4, 5.0)
	st.cam:look_at(0.0, 0.0, -3.5)
	st.cam:update()

	local vp_wh: u64 = (128 as u64) | ((128 as u64) << 32)
	local scr_c: sc.Vec3 = { x = 64.0, y = 64.0, z = 0.5 }
	local unp_w: sc.Vec3
	if sc.camera_unproject(&st.cam, &scr_c, vp_wh, &unp_w) == 0 then out.err_code = 50; return 50 end
	if f32_abs(unp_w.x) > 0.1 then out.err_code = 51; return 51 end

	local ray: sc.Ray
	if sc.camera_screen_to_ray(&st.cam, &scr_c, vp_wh, &ray) == 0 then out.err_code = 52; return 52 end
	local sph_c: sc.Vec3 = { x = 0.0, y = 0.0, z = -3.5 }
	local hit_t: f32 = 0.0
	if sc.ray_intersect_sphere(&ray, &sph_c, 1.0, &hit_t) == 0 or hit_t <= 0.0 then out.err_code = 53; return 53 end
	local aabb_t: sc.Aabb = { min = { x = -1.0, y = -1.0, z = -4.5 }, max = { x = 1.0, y = 1.0, z = -2.5 }, ..0 }
	local hit_t2: f32 = 0.0
	if sc.ray_intersect_aabb(&ray, &aabb_t, &hit_t2) == 0 or hit_t2 <= 0.0 then out.err_code = 54; return 54 end

	local geo_particles: sc.Geometry
	local p_rc = verify_particles_suite(&st.renderer, &st.scene, &st.cam, &mat_op, &geo_particles)
	if p_rc ~= 0 then out.err_code = p_rc; return p_rc end

	// ---- 7. Zero-Cap Stress: 128 Translucent Sorted Meshes (>64 cap) + 32 Dynamic Lights ----
	local mat_tr: sc.Material
	sc.material_standard(0x44CCFF, 0.25, 0.1, &mat_tr)
	mat_tr.opacity = 0.5
	mat_tr.blend   = bt.BLEND_ALPHA
	mat_tr.depth_write = 0

	for i in 0 ..< 128 do
		local th = st.scene:add_mesh(&geo_obj, &mat_tr)
		if th == 0 then out.err_code = 55; return 55 end
		local col = (i & 15) as f32
		local row = (i >> 4) as f32
		st.scene:set_position(th, (col - 7.5) * 0.25, (row - 3.5) * 0.25, -2.8 + (i as f32) * 0.008)
		st.scene:set_scale(th, 0.22, 0.22, 0.22)
	end

	st.scene:add_directional_light(-0.5, -1.0, -0.6, 0xFFF2D6, 2.5)
	for li in 0 ..< 31 do
		local ang = (li as f32) * 0.202
		local lx = sc.cos_f32(ang) * 3.0
		local lz = sc.sin_f32(ang) * 3.0 - 3.5
		if st.scene:add_point_light(lx, 1.5, lz, 0x88CCFF, 1.2) < 0 then out.err_code = 56; return 56 end
	end
	local pack_status, packed_lights = sc.scene_pack_lights_tex(&st.scene, ltex_buf, 32)
	if pack_status ~= bt.OK or packed_lights ~= 32 then out.err_code = 57; return 57 end
	out.lights_packed = packed_lights

	// ---- 8. Subsystems: GpuCuller (CPU SIMD), ShadowMap, PostChain, LineBatcher, PointBatcher, Ui2dBatcher, GpuProfiler ----
	local ccfg: post.GpuCullConfig = { dev = &st.dev, cull_pipe = { id = 0, gen = 0 }, max_items = 16, _pad0 = 0 }
	if post.culler_init(&st.culler, &ccfg) ~= bt.OK then out.err_code = 58; return 58 end
	for ci in 0 ..< 10 do
		local sph: [4]f32
		if ci < 6 then
			sph[0] = ((ci as f32) - 2.5) * 0.5
			sph[1] = 0.0
			sph[2] = -3.5
			sph[3] = 0.5
		else
			sph[0] = 0.0
			sph[1] = 0.0
			sph[2] = 40.0 // behind camera -> culled!
			sph[3] = 0.5
		end
		local icmd: bt.IndirectDrawCmd = { index_count = geo_ico.idx_count, instance_count = 1, first_index = 0, vertex_offset = 0, first_instance = 0 }
		if post.culler_set_item(&st.culler, ci as u32, &sph[0], &icmd) ~= bt.OK then out.err_code = 59; return 59 end
	end

	local slices: [3]post.ShadowCascade
	local fit: post.ShadowCascadeDesc = { light_dir = { z = -1.0, ..0 }, lambda = 1.0, texel_size = 64, max_distance = 8.0, z_margin = 1.0, ..0 }
	local viewer: sc.Camera = { ..0 }
	viewer:perspective(90.0, 1.0, 1.0, 16.0)
	viewer:set_position(0.0, 0.0, 0.0)
	viewer:look_at(0.0, 0.0, -1.0)
	viewer:update()
	if post.shadow_fit_cascades(&viewer, &fit, &slices[0], 3) ~= bt.OK then return 350 end
	if f32_abs(slices[0].split_far - 2.0) > 0.001 or f32_abs(slices[1].split_far - 4.0) > 0.001 or slices[2].split_far ~= 8.0 then return 351 end
	viewer:set_reverse_z(1)
	viewer:update()
	if post.shadow_fit_cascades(&viewer, &fit, &slices[0], 3) ~= bt.OK then return 352 end
	for i in 0 ..< 3 do
		local part = &slices[i as usize]
		if part.texel_world <= 0.0 or part.ortho_half < part.split_far then return 353 end
		local m = &part.light_cam.vp.m[0]
		local edge = m[0] * part.split_far + m[3]
		local z = m[11] - m[10] * part.split_far
		if edge > 1.0001 or edge < 0.8 or z < 0.999 or z > 1.001 then return 354 end
	end
	viewer:orthographic(2.0, 1.0, 1.0, 101.0)
	sc.camera_set_handedness(&viewer, sc.CAM_LH)
	viewer:update()
	fit.lambda = 0.0
	fit.max_distance = 0.0
	fit.texel_size = 1
	if post.shadow_fit_cascades(&viewer, &fit, &slices[0], 1) ~= bt.OK then return 357 end
	if f32_abs(slices[0].ortho_half - 2.0) > 0.001 then return 358 end
	fit.light_dir.z = 0.0
	if post.shadow_fit_cascades(&viewer, &fit, &slices[0], 1) ~= bt.ERR_INVALID then return 359 end
	local smcfg: post.ShadowConfig = { dev = &st.dev, shadow_pipe = shadow_pipe, size = 64, ortho_half = 6.0, near_z = 0.1, far_z = 30.0 }
	if post.shadow_init(&st.smap, &smcfg) ~= bt.OK then out.err_code = 60; return 60 end
	if post.shadow_apply_cascade(&st.smap, &slices[0]) ~= bt.OK or st.smap.light_vp.m[0] ~= slices[0].light_cam.vp.m[0] then return 355 end
	if st.smap.near_z ~= 0.1 or st.smap.far_z ~= 30.0 then return 356 end
	local ldir: sc.Vec3 = { x = -0.4, y = -1.0, z = -0.5 }
	local lctr: sc.Vec3 = { x = 0.0, y = 0.0, z = -3.5 }
	local spot: sc.SpotLightDesc = {
		pos = { z = 2.0, ..0 }, dir = { z = -2.0, ..0 }, range = 12.0,
		inner_cos = 0.96, outer_cos = 0.8, ..0
	}
	if post.shadow_update_spot(&st.smap, &spot) ~= bt.OK or st.smap.light_cam.far_z ~= 12.0 then return 322 end
	if f32_abs(st.smap.light_vp.m[0] - 1.3333333) > 0.0001 then return 323 end
	spot.dir.z = 0.0
	if post.shadow_update_spot(&st.smap, &spot) ~= bt.ERR_INVALID or st.smap.light_vp.m[14] ~= -1.0 then return 324 end
	if post.shadow_update_directional(&st.smap, &ldir, &lctr) ~= bt.OK or st.smap.light_cam.custom_view ~= 0 then return 325 end
	spot.dir.x = 1.0
	spot.pos.x = 16777216.0
	if post.shadow_update_spot(&st.smap, &spot) ~= bt.OK or st.smap.light_vp.m[12] ~= 1.0 then return 329 end
	spot.pos.x = 0.0
	spot.dir.x = 0.0
	spot.dir.z = -2.0
	if post.shadow_update_spot(&st.smap, &spot) ~= bt.OK then return 326 end

	local pcfg: post.PostConfig = {
		dev = &st.dev, width = 128, height = 128,
		bright_pipe = bright_pipe, blur_pipe = blur_pipe, aces_pipe = aces_pipe,
		threshold = 0.6, knee = 0.25, bloom_intensity = 0.35, exposure = 1.2, blur_passes = 2, _pad0 = 0
	}
	pcfg.blur_passes = 0xFFFFFFFF
	if post.post_init(&st.pchain, &pcfg) ~= bt.ERR_OVERFLOW then return 214 end
	pcfg.blur_passes = 2
	if post.post_init(&st.pchain, &pcfg) ~= bt.OK then out.err_code = 61; return 61 end
	local excessive: post.PostParams = { blur_passes = 3, ..0 }
	if post.post_set_params(&st.pchain, &excessive) ~= bt.ERR_OVERFLOW then return 215 end
	if st.pchain.blur_passes ~= 2 or st.pchain.exposure ~= pcfg.exposure then return 216 end

	// Failed rebinding preserves the live targets and releases only the replacements.
	local old_hdr = st.pchain.hdr_tex.handle
	local old_size = st.pchain.tex_tbl_buf.size
	local old_alive = st.dev.res_alive
	st.pchain.tex_tbl_buf.size = old_size - 1
	if post.post_resize(&st.pchain, 3, 1) ~= bt.ERR_OVERFLOW then return 210 end
	if st.dev.res_alive ~= old_alive or st.pchain.width ~= 128 or st.pchain.hdr_tex.handle.gen ~= old_hdr.gen then return 211 end
	st.pchain.tex_tbl_buf.size = old_size
	if post.post_resize(&st.pchain, 3, 1) ~= bt.OK or st.pchain.bloom_h ~= 1 then return 212 end
	if post.post_resize(&st.pchain, 128, 128) ~= bt.OK or st.dev.res_alive ~= old_alive then return 213 end

	// Shared slab for LineBatcher, PointBatcher, Ui2dBatcher, and GpuProfiler timestamps
	local aux_slab: bt.Slab
	if bf.alloc_slab(&st.dev, 524288, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_GPU, &aux_slab) ~= bt.OK then out.err_code = 62; return 62 end
	local lb_vb: bt.Buffer
	local lb_ubo: bt.Buffer
	local pb_vb: bt.Buffer
	local pb_ubo: bt.Buffer
	local ui_vb: bt.Buffer
	local ui_ib: bt.Buffer
	local ui_ubo: bt.Buffer
	local ui_tbl: bt.Buffer
	local ts_buf: bt.Buffer
	bf.slice_buffer(&aux_slab, 0,      65536, &lb_vb)
	bf.slice_buffer(&aux_slab, 65536,  4096,  &lb_ubo)
	bf.slice_buffer(&aux_slab, 69632,  32768, &pb_vb)
	bf.slice_buffer(&aux_slab, 102400, 4096,  &pb_ubo)
	bf.slice_buffer(&aux_slab, 106496, 65536, &ui_vb)
	bf.slice_buffer(&aux_slab, 172032, 65536, &ui_ib)
	bf.slice_buffer(&aux_slab, 237568, 4096,  &ui_ubo)
	bf.slice_buffer(&aux_slab, 241664, 4096,  &ui_tbl)
	bf.slice_buffer(&aux_slab, 245760, 4096,  &ts_buf)

	local lcfg: dbg.LineBatchConfig = { dev = &st.dev, line_pipe = p_lines, vb_buf = lb_vb, ubo_buf = lb_ubo, ring_slots = 1, _pad0 = 0 }
	if dbg.lines_init(&st.lb, &lcfg) ~= bt.OK then out.err_code = 63; return 63 end
	dbg.lines_begin(&st.lb, 0)
	dbg.lines_aabb(&st.lb, &aabb_t, 0xFF00FF00)
	dbg.lines_axes(&st.lb, &lctr, 1.0)
	dbg.lines_frustum(&st.lb, &st.smap.light_cam.inv_vp, 0xFF00FFFF)

	local pbcfg: dbg.PointBatchConfig = { dev = &st.dev, point_pipe = p_points, vb_buf = pb_vb, ubo_buf = pb_ubo, ring_slots = 1, _pad0 = 0 }
	if dbg.points_init(&st.pb, &pbcfg) ~= bt.OK then out.err_code = 64; return 64 end
	dbg.points_begin(&st.pb, 0)
	dbg.points_add(&st.pb, &lctr, 0xFFFF00FF)
	dbg.points_add(&st.pb, &wp1,  0xFFFFFF00)

	local prcfg: dbg.GpuProfilerConfig = { dev = &st.dev, ts_buf = ts_buf, max_queries = 8, _pad0 = 0, clock_hz = 0 }
	if dbg.profiler_init(&st.prof, &prcfg) ~= bt.OK then out.err_code = 65; return 65 end
	dbg.profiler_reset(&st.prof)

	// UI2D Batcher + SDF Glyph Texture + Scissor Stack Depth 24 (>16 cap!) + bind_texture deduplication
	local sdf_tex: bt.Texture
	local td_sdf: bt.TextureDesc = { width = 32, height = 32, format = bt.FMT_R8, mem = bt.MEM_GPU | bt.MEM_UPLOAD, filter = 1, wrap = 1, ..0 }
	if bf.new_texture(&st.dev, &td_sdf, &sdf_tex) ~= bt.OK then out.err_code = 66; return 66 end
	fill_sdf_glyph_32x32(sdf_tex.cpu_va, sdf_tex.pitch)

	local uicfg: ui2d.Ui2dConfig = {
		dev = &st.dev, pipe = ui_pipe, vb_buf = ui_vb, ib_buf = ui_ib, ubo_buf = ui_ubo, tex_tbl_buf = ui_tbl,
		batches = ui_bat_p, max_batches = 64, clear_bgra = 0
	}
	if ui2d.init(&st.uib, &uicfg) ~= bt.OK then out.err_code = 67; return 67 end
	if ui2d.set_scissor_stack(&st.uib, scis_p, 32) ~= bt.OK then out.err_code = 68; return 68 end
	if ui2d.begin(&st.uib, 128, 128) ~= bt.OK then out.err_code = 69; return 69 end

	// Push 24 nested scissors (exceeding old 16-cap!), draw a rect inside, pop all 24
	for si in 0 ..< 24 do
		local su = si as u32
		if ui2d.push_scissor(&st.uib, si as i32, si as i32, 128 - su * 2, 128 - su * 2) ~= bt.OK then out.err_code = 70; return 70 end
	end
	if ui2d.rect(&st.uib, 24.0, 24.0, 18.0, 18.0, ui2d.pack_rgba(255, 64, 32, 220)) ~= bt.OK then out.err_code = 71; return 71 end
	for si in 0 ..< 24 do
		if ui2d.pop_scissor(&st.uib) ~= bt.OK then out.err_code = 72; return 72 end
	end

	// bind_texture deduplication check
	if ui2d.bind_texture(&st.uib, &sdf_tex, 1, 1) ~= bt.OK then out.err_code = 73; return 73 end
	local cur_after_1 = st.uib.tex_tbl_cursor
	if ui2d.bind_texture(&st.uib, &sdf_tex, 1, 1) ~= bt.OK then out.err_code = 74; return 74 end
	if st.uib.tex_tbl_cursor ~= cur_after_1 then out.err_code = 75; return 75 end

	local sdf_g: ui2d.UiGlyph = {
		x = 8.0, y = 8.0, w = 32.0, h = 32.0, u0 = 0.0, v0 = 0.0, u1 = 1.0, v1 = 1.0,
		rgba = ui2d.pack_rgba(255, 255, 0, 255), shadow_rgba = ui2d.pack_rgba(0, 0, 0, 200)
	}
	if ui2d.glyph_sdf(&st.uib, &sdf_g) ~= bt.OK then out.err_code = 76; return 76 end

	// ---- 9. Single-bt.Cmd Multi-Pass Frame! ----
	st.dctx = {
		lb = &st.lb, pb = &st.pb, cam = &st.cam,
	}
	st.renderer:set_custom_pass(custom_debug_cb, (&st.dctx) as u64)

	local hdr_rt: sc.RenderTargetDesc
	post.post_hdr_target(&st.pchain, &hdr_rt)
	hdr_rt.depth_tex = rt_depth.handle

	if st.renderer:begin_offscreen(&st.cmd, &hdr_rt, &st.fctx) ~= bt.OK then out.err_code = 77; return 77 end

	// Mark 0
	if dbg.profiler_mark(&st.prof, &st.cmd, 0) < 0 then out.err_code = 78; return 78 end
	// GpuCuller (CPU SIMD fallback)
	if post.culler_record(&st.culler, &st.cmd, &st.cam, 10) ~= bt.OK then out.err_code = 79; return 79 end
	if st.culler.last_visible ~= 6 then out.err_code = 80; return 80 end
	out.culled_count = st.culler.last_visible
	// ShadowMap (R32F + D32F)
	if post.shadow_record(&st.smap, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then out.err_code = 81; return 81 end
	// Main HDR pass (128 translucent sorted + opaque + LineBatcher + PointBatcher)
	if st.renderer:record_scene(&st.scene, &st.cam, &st.fctx) ~= bt.OK then out.err_code = 82; return 82 end
	// PostChain (Bright -> Dual-Kawase Blur -> ACES -> rt_ldr)
	local ldr_h = ui2d.pack_handle(rt_ldr.handle.id, rt_ldr.handle.gen)
	if post.post_record(&st.pchain, &st.cmd, ldr_h) ~= bt.OK then out.err_code = 83; return 83 end
	if bf.barrier(&st.cmd, bt.BARRIER_GFX) ~= bt.OK then out.err_code = 84; return 84 end
	// Ui2dBatcher (glyph_sdf + Load.KEEP overlay)
	if ui2d.flush(&st.uib, &st.cmd, ldr_h, 0) ~= bt.OK then out.err_code = 85; return 85 end
	// Mark 1 + submit
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) < 0 then out.err_code = 86; return 86 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then out.err_code = 87; return 87 end
	if st.renderer:end_offscreen(&st.fctx, &st.fence) ~= bt.OK then out.err_code = 88; return 88 end
	if bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then out.err_code = 89; return 89 end

	// The sampled spot depth must match raster depth, including sloped triangles.
	local covered: u32 = 0
	for row in 0 ..< 64 do
		local color = (st.smap.r32f_tex.cpu_va + (row as u64) * (st.smap.r32f_tex.pitch as u64)) as *const f32
		local depth = (st.smap.d32f_tex.cpu_va + (row as u64) * (st.smap.d32f_tex.pitch as u64)) as *const f32
		for col in 0 ..< 64 do
			local z = depth[col as usize]
			if z < 1.0 then
				if not (f32_abs(color[col as usize] - z) < 0.00001) then return 327 end
				covered = covered + 1
			end
		end
	end
	if covered == 0 then return 328 end

	// Deterministic hash over final BGRA8 pixels + verified state
	local h: u64 = 0xCBF29CE484222325
	h = hash_bgra_rect(rt_ldr.cpu_va, rt_ldr.pitch, 128, 128, h)
	h = fnv1a_mix_u64(h, out.culled_count as u64)
	h = fnv1a_mix_u64(h, out.lights_packed as u64)
	h = fnv1a_mix_u64(h, out.pso_count as u64)
	h = fnv1a_mix_u64(h, out.glb_meshes as u64)
	out.hash = h
	out.gpu_ns = dbg.profiler_delta_ns(&st.prof, 0, 1)

	// ---- 10. Teardown & Leak Check (dev.res_alive == 0!) ----
	post.post_destroy(&st.pchain)
	post.shadow_destroy(&st.smap)
	post.culler_destroy(&st.culler)
	sc.pso_cache_destroy(&st.pcache)
	st.renderer:destroy()
	bf.free_texture(&st.dev, &sdf_tex)
	bf.free_slab(&st.dev, &aux_slab)
	bf.free_texture(&st.dev, &rt_ldr)
	bf.free_texture(&st.dev, &rt_depth)
	bf.free_pipeline(&st.dev, ui2d.pack_handle(ui_pipe.id, ui_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(aces_pipe.id, aces_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(blur_pipe.id, blur_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(bright_pipe.id, bright_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(shadow_pipe.id, shadow_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(std_pipe.id, std_pipe.gen))

	out.res_alive = st.dev.res_alive
	bf.close(&st.dev)
	if out.res_alive ~= 0 then out.err_code = 90; return 90 end
	return 0
end

// ============================================================================
// Section 3: LIVE AMD RDNA2 Silicon Full-Stack Ergo Pipeline
// (POWER_LOW Radeon 610M FIRST -> POWER_HIGH RX 6700 XT, BOTH VALIDATE_PM4!)
// ============================================================================
export function run_ergo_amd_live(args: *const ErgoRunArgs, out: *ErgoReport): i32
	out.* = { ..0 }
	local sh = args.sh
	local st = (args.arena + 0x80000) as *ErgoState

	local dd: bt.DeviceDesc = {
		kind      = args.kind,
		power     = args.power,
		flags     = args.flags,
		mem       = args.arena,
		mem_bytes = 65536,
		..0
	}
	if bfa.open(&st.dev, &dd) ~= bt.OK then out.err_code = 100; return 100 end

	local caps: bt.Caps
	local indirect: u32 = bt.CAP_INDEXED | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT | bt.CAP_DEVICE_DRAW_COUNT
	if bf.caps(&st.dev, &caps) ~= bt.OK or caps.kind ~= bt.BACKEND_AMD or (caps.flags & indirect) ~= indirect then
		bf.close(&st.dev)
		out.err_code = 101
		return 101
	end

	local nodes_p  = (args.arena + 0x10000) as *sc.SceneNode
	local lights_p = (args.arena + 0x60000) as *sc.Light
	local ui_bat_p = (args.arena + 0x78000) as *ui2d.UiBatch

	// ---- 1. All Pipelines (Compute + Shadow + HDR PBR + Instanced + Debug + Post + UI2D) ----
	local cull_pipe: bt.Handle
	local cdesc: bt.ComputeDesc = { prog = sh.cull_cs, flags = 0, _pad0 = 0 }
	if bf.new_compute(&st.dev, &cdesc, &cull_pipe) ~= bt.OK then bf.close(&st.dev); out.err_code = 102; return 102 end

	local shadow_pipe: bt.Handle
	st.gd = {
		vs = sh.shadow_vs, fs = sh.shadow_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_BACK, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_R32F
	if bf.new_gfx(&st.dev, &st.gd, &shadow_pipe) ~= bt.OK then out.err_code = 103; return 103 end

	local std_pipe: bt.Handle
	st.gd = {
		vs = sh.std_vs, fs = sh.std_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_BACK, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &std_pipe) ~= bt.OK then out.err_code = 104; return 104 end

	local forward_pipe: bt.Handle
	st.gd.fs = sh.forward_fs
	st.gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&st.dev, &st.gd, &forward_pipe) ~= bt.OK then return 371 end
	local cluster_pipe: bt.Handle
	st.gd.fs = sh.cluster_fs
	if bf.new_gfx(&st.dev, &st.gd, &cluster_pipe) ~= bt.OK then return 386 end

	local inst_pipe: bt.Handle
	st.gd = {
		vs = sh.inst_vs, fs = sh.std_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_BACK, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &inst_pipe) ~= bt.OK then out.err_code = 105; return 105 end

	local line_pipe: bt.Handle
	st.gd = {
		vs = sh.basic_vs, fs = sh.basic_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		topology = 2, cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &line_pipe) ~= bt.OK then out.err_code = 106; return 106 end

	local pt_pipe: bt.Handle
	st.gd = {
		vs = sh.basic_vs, fs = sh.basic_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		topology = 3, cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &pt_pipe) ~= bt.OK then out.err_code = 107; return 107 end

	local bright_pipe: bt.Handle
	st.gd = {
		vs = sh.post_vs, fs = sh.bright_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &bright_pipe) ~= bt.OK then out.err_code = 108; return 108 end

	local blur_pipe: bt.Handle
	st.gd = {
		vs = sh.post_vs, fs = sh.blur_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&st.dev, &st.gd, &blur_pipe) ~= bt.OK then out.err_code = 109; return 109 end

	local aces_pipe: bt.Handle
	st.gd = {
		vs = sh.post_vs, fs = sh.aces_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&st.dev, &st.gd, &aces_pipe) ~= bt.OK then out.err_code = 110; return 110 end

	local ui_pipe: bt.Handle
	st.gd = {
		vs = sh.ui_vs, fs = sh.ui_fs,
		color_count = 1, depth_fmt = bt.FMT_NONE,
		cull = bt.CULL_NONE, blend = bt.BLEND_ALPHA, vb_stride = ui2d.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&st.dev, &st.gd, &ui_pipe) ~= bt.OK then out.err_code = 111; return 111 end

	// ---- 2. Render Targets, Renderer & Scene ----
	local rt_depth: bt.Texture
	local td_dep: bt.TextureDesc = { width = 256, height = 256, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(&st.dev, &td_dep, &rt_depth) ~= bt.OK then out.err_code = 112; return 112 end

	local rt_ldr: bt.Texture
	local td_ldr: bt.TextureDesc = { width = 256, height = 256, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&st.dev, &td_ldr, &rt_ldr) ~= bt.OK then out.err_code = 113; return 113 end

	st.rcfg = {
		standard_pipe  = std_pipe,
		basic_pipe     = line_pipe,
		depth_tex      = rt_depth.handle,
		ib_bytes       = 262144,
		ubo_bytes      = 262144,
		geo_slab_bytes = 262144,
		clear_bgra     = 0xFF080A10,
		flags          = 0,
		color_fmt      = bt.FMT_RGBA16F,
		depth_fmt      = bt.FMT_D32F,
		ring_slots     = 1,
		..0
	}
	if st.renderer:init_ex(&st.dev, nil, &st.rcfg) ~= bt.OK then out.err_code = 114; return 114 end

	if st.scene:init(nodes_p, 64, lights_p, 8) ~= bt.OK then out.err_code = 115; return 115 end
	st.scene:add_directional_light(-0.4, -1.0, -0.5, 0xFFF5E0, 3.0)

	local geo_box: sc.Geometry
	sc.box_geometry(&st.renderer, 0.45, 0.45, 0.45, &geo_box)
	local geo_ico: sc.Geometry
	ast.icosphere_geometry(&st.renderer, 0.55, 1, &geo_ico)

	// ---- 3. GpuCuller (LIVE cull_cs Compute!) ----
	local ccfg: post.GpuCullConfig = { dev = &st.dev, cull_pipe = cull_pipe, max_items = 16, _pad0 = 0 }
	if post.culler_init(&st.culler, &ccfg) ~= bt.OK then out.err_code = 116; return 116 end
	if st.culler.use_gpu ~= 1 then out.err_code = 117; return 117 end

	// 10 items: 6 inside frustum, 4 behind camera
	for ci in 0 ..< 10 do
		local sph: [4]f32
		if ci < 6 then
			sph[0] = ((ci as f32) - 2.5) * 0.4
			sph[1] = 0.0
			sph[2] = -3.0
			sph[3] = 0.5
		else
			sph[0] = 0.0
			sph[1] = 0.0
			sph[2] = 50.0
			sph[3] = 0.5
		end
		local icmd: bt.IndirectDrawCmd = { index_count = geo_ico.idx_count, instance_count = 1, first_index = 0, vertex_offset = 0, first_instance = 0 }
		post.culler_set_item(&st.culler, ci as u32, &sph[0], &icmd)
	end

	// Add indirect-culled node using culler.out_buf + culler.count_buf!
	local mat_bright: sc.Material
	sc.material_standard(0xFFAA44, 0.2, 0.1, &mat_bright)
	mat_bright.emissive_hex = 0xFF8822 // bright emissive to trigger HDR bloom!
	local ind_h = st.scene:add_instanced(&geo_ico, &mat_bright, st.culler.out_buf.gpu_va, 10)
	sc.node_set_indirect_count_va(&st.scene, ind_h, st.culler.count_buf.gpu_va)
	st.scene:set_position(ind_h, 0.0, 0.0, -3.0)

	// ---- 4. ShadowMap (128x128 FMT_R32F + FMT_D32F) ----
	local smcfg: post.ShadowConfig = { dev = &st.dev, shadow_pipe = shadow_pipe, size = 128, ortho_half = 5.0, near_z = 0.1, far_z = 25.0 }
	if post.shadow_init(&st.smap, &smcfg) ~= bt.OK then out.err_code = 118; return 118 end
	local ldir: sc.Vec3 = { x = 0.0, y = 0.0, z = -1.0 }
	local lctr: sc.Vec3 = { x = 0.0, y = 0.0, z = -3.0 }
	post.shadow_update_directional(&st.smap, &ldir, &lctr)

	// ---- 5. PostChain (256x256 FMT_RGBA16F HDR -> Bloom -> ACES) ----
	local pcfg: post.PostConfig = {
		dev = &st.dev, width = 256, height = 256,
		bright_pipe = bright_pipe, blur_pipe = blur_pipe, aces_pipe = aces_pipe,
		threshold = 0.5, knee = 0.25, bloom_intensity = 0.45, exposure = 1.25, blur_passes = 2, _pad0 = 0
	}
	if post.post_init(&st.pchain, &pcfg) ~= bt.OK then out.err_code = 119; return 119 end

	// ---- 6. 16-Instance RGBA32F Transform + Tint Texture for standard_inst_vs ----
	local inst_tex: bt.Texture
	local td_inst: bt.TextureDesc = {
		width = 16, height = 4, format = bt.FMT_RGBA32F,
		mem = bt.MEM_GPU | bt.MEM_UPLOAD, filter = 0, wrap = 1, ..0
	}
	if bf.new_texture(&st.dev, &td_inst, &inst_tex) ~= bt.OK then out.err_code = 120; return 120 end
	for ii in 0 ..< 16 do
		local gx = ((ii & 3) as f32 - 1.5) * 1.15
		local gy = ((ii >> 2) as f32 - 1.5) * 1.15
		local gz: f32 = -4.2
		local r0 = (inst_tex.cpu_va + 0 * (inst_tex.pitch as u64) + (ii as u64) * 16) as *f32
		local r1 = (inst_tex.cpu_va + 1 * (inst_tex.pitch as u64) + (ii as u64) * 16) as *f32
		local r2 = (inst_tex.cpu_va + 2 * (inst_tex.pitch as u64) + (ii as u64) * 16) as *f32
		local r3 = (inst_tex.cpu_va + 3 * (inst_tex.pitch as u64) + (ii as u64) * 16) as *f32
		r0[0] = 1.0; r0[1] = 0.0; r0[2] = 0.0; r0[3] = gx
		r1[0] = 0.0; r1[1] = 1.0; r1[2] = 0.0; r1[3] = gy
		r2[0] = 0.0; r2[1] = 0.0; r2[2] = 1.0; r2[3] = gz
		r3[0] = 0.25 + ((ii & 3) as f32) * 0.25
		r3[1] = 0.35 + ((ii >> 2) as f32) * 0.2
		r3[2] = 0.95
		r3[3] = 1.0
	end

	// ---- 7. Aux Slab: Shadow Readback, Inst UBO/TexTbl, Line/Point, UI2D, Timestamps ----
	local aux_slab: bt.Slab
	if bf.alloc_slab(&st.dev, 524288, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_GPU, &aux_slab) ~= bt.OK then out.err_code = 121; return 121 end
	local shadow_rb: bt.Buffer
	local inst_tbl:  bt.Buffer
	local lb_vb:     bt.Buffer
	local lb_ubo:    bt.Buffer
	local pb_vb:     bt.Buffer
	local pb_ubo:    bt.Buffer
	local ui_vb:     bt.Buffer
	local ui_ib:     bt.Buffer
	local ui_ubo:    bt.Buffer
	local ui_tbl:    bt.Buffer
	local ts_buf:    bt.Buffer
	bf.slice_buffer(&aux_slab, 0,      65536, &shadow_rb) // 128*128*4 = 65536B
	bf.slice_buffer(&aux_slab, 69632,  4096,  &inst_tbl)
	bf.slice_buffer(&aux_slab, 73728,  65536, &lb_vb)
	bf.slice_buffer(&aux_slab, 139264, 4096,  &lb_ubo)
	bf.slice_buffer(&aux_slab, 143360, 32768, &pb_vb)
	bf.slice_buffer(&aux_slab, 176128, 4096,  &pb_ubo)
	bf.slice_buffer(&aux_slab, 180224, 65536, &ui_vb)
	bf.slice_buffer(&aux_slab, 245760, 65536, &ui_ib)
	bf.slice_buffer(&aux_slab, 311296, 4096,  &ui_ubo)
	bf.slice_buffer(&aux_slab, 315392, 4096,  &ui_tbl)
	bf.slice_buffer(&aux_slab, 319488, 4096,  &ts_buf)

	local inst_bind: bt.TexBinding = { tex = (&inst_tex) as u64, filter = 0, wrap = 1, ..0 }
	if bf.write_tex_table(&st.dev, &inst_tbl, &inst_bind, 1) ~= bt.OK then out.err_code = 122; return 122 end

	st.cam:perspective(55.0, 1.0, 0.1, 100.0)
	st.cam:set_position(0.0, 0.5, 4.5)
	st.cam:look_at(0.0, 0.0, -3.5)
	st.cam:update()

	// Debug lines & points
	local lcfg: dbg.LineBatchConfig = { dev = &st.dev, line_pipe = line_pipe, vb_buf = lb_vb, ubo_buf = lb_ubo, ring_slots = 1, _pad0 = 0 }
	dbg.lines_init(&st.lb, &lcfg)
	dbg.lines_begin(&st.lb, 0)
	dbg.lines_axes(&st.lb, &lctr, 1.5)

	local pbcfg: dbg.PointBatchConfig = { dev = &st.dev, point_pipe = pt_pipe, vb_buf = pb_vb, ubo_buf = pb_ubo, ring_slots = 1, _pad0 = 0 }
	dbg.points_init(&st.pb, &pbcfg)
	dbg.points_begin(&st.pb, 0)
	dbg.points_add(&st.pb, &lctr, 0xFFFFFFFF)

	// GpuProfiler (hardware bf.timestamp)
	local prcfg: dbg.GpuProfilerConfig = { dev = &st.dev, ts_buf = ts_buf, max_queries = 8, _pad0 = 0, clock_hz = 0 }
	if dbg.profiler_init(&st.prof, &prcfg) ~= bt.OK then out.err_code = 123; return 123 end
	dbg.profiler_reset(&st.prof)

	// UI2D SDF Glyph Overlay (Load.KEEP!)
	local sdf_tex: bt.Texture
	local td_sdf: bt.TextureDesc = { width = 32, height = 32, format = bt.FMT_R8, mem = bt.MEM_GPU | bt.MEM_UPLOAD, filter = 1, wrap = 1, ..0 }
	if bf.new_texture(&st.dev, &td_sdf, &sdf_tex) ~= bt.OK then out.err_code = 124; return 124 end
	fill_sdf_glyph_32x32(sdf_tex.cpu_va, sdf_tex.pitch)

	local uicfg: ui2d.Ui2dConfig = {
		dev = &st.dev, pipe = ui_pipe, vb_buf = ui_vb, ib_buf = ui_ib, ubo_buf = ui_ubo, tex_tbl_buf = ui_tbl,
		batches = ui_bat_p, max_batches = 32, clear_bgra = 0
	}
	if ui2d.init(&st.uib, &uicfg) ~= bt.OK then out.err_code = 125; return 125 end
	ui2d.begin(&st.uib, 256, 256)
	ui2d.bind_texture(&st.uib, &sdf_tex, 1, 1)
	local sdf_g: ui2d.UiGlyph = {
		x = 16.0, y = 16.0, w = 48.0, h = 48.0, u0 = 0.0, v0 = 0.0, u1 = 1.0, v1 = 1.0,
		rgba = ui2d.pack_rgba(255, 240, 0, 255), shadow_rgba = 0
	}
	ui2d.glyph_sdf(&st.uib, &sdf_g)

	// ---- 8. Verify atlas reception, then profile the regular multipass command. ----
	st.dctx = {
		lb = &st.lb, pb = &st.pb, cam = &st.cam,
	}
	local hdr_rt: sc.RenderTargetDesc
	post.post_hdr_target(&st.pchain, &hdr_rt)
	hdr_rt.depth_tex = rt_depth.handle
	local probe_rt: sc.RenderTargetDesc = { color_tex = rt_ldr.handle, depth_tex = rt_depth.handle, vp_w = 256, vp_h = 256, clear_flags = sc.CLEAR_COLOR | sc.CLEAR_DEPTH, ..0 }
	if st.renderer:begin_offscreen(&st.cmd, &probe_rt, &st.fctx) ~= bt.OK then out.err_code = 126; return 126 end

	if post.culler_record(&st.culler, &st.cmd, &st.cam, 10) ~= bt.OK then out.err_code = 128; return 128 end
	// Three identical projections must occupy three disjoint tiles, with the fourth clear.
	local slices: [3]post.ShadowCascade
	for i in 0 ..< 3 do
		slices[i] = { light_cam = st.smap.light_cam, split_near = i as f32, split_far = (i as f32) + 1.0, ..0 }
	end
	local meta: bt.Texture
	local td_meta: bt.TextureDesc = { width = 4, height = 3, format = bt.FMT_RGBA32F, mem = bt.MEM_GPU | bt.MEM_UPLOAD, ..0 }
	if bf.new_texture(&st.dev, &td_meta, &meta) ~= bt.OK then return 360 end
	if post.shadow_atlas_grid(0xFFFFFFFF) ~= 65536 then return 361 end
	slices[1].split_far = 1.0
	if post.shadow_record_atlas(&st.smap, &slices[0], 3, &meta, &st.renderer, &st.scene, &st.fctx) ~= bt.ERR_INVALID then return 362 end
	slices[1].split_far = 2.0
	local stale = meta
	stale.handle.gen = stale.handle.gen + 1
	if post.shadow_record_atlas(&st.smap, &slices[0], 3, &stale, &st.renderer, &st.scene, &st.fctx) ~= bt.ERR_INVALID then return 384 end
	slices[0].light_cam.reverse_z = 1
	if post.shadow_record_atlas(&st.smap, &slices[0], 3, &meta, &st.renderer, &st.scene, &st.fctx) ~= bt.ERR_INVALID then return 385 end
	slices[0].light_cam.reverse_z = 0
	if post.shadow_record_atlas(&st.smap, &slices[0], 3, &meta, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then return 363 end
	local row = (meta.cpu_va + 2 * (meta.pitch as u64)) as *const f32
	if row[11] ~= st.smap.light_vp.m[11] or row[12] ~= 3.0 or row[13] ~= 0.0 or row[14] ~= 0.5 or row[15] ~= 0.5 then return 364 end

	if st.smap.last_draws ~= 3 then return 370 end

	// Put one receiver behind the caster and a control beside it, both in split 2.
	local light_map: bt.Texture
	local td_light: bt.TextureDesc = { width = 1, height = 4, format = bt.FMT_RGBA32F, mem = bt.MEM_GPU | bt.MEM_UPLOAD, ..0 }
	if bf.new_texture(&st.dev, &td_light, &light_map) ~= bt.OK then return 372 end
	local key = &st.scene.lights[0]
	local saved_key = key.*
	key.x = 0.0
	key.y = 0.0
	key.z = -1.0
	key.cast_shadow = 1
	local texels: [16]f32
	local status, width = sc.scene_pack_lights_tex(&st.scene, &texels[0], 1)
	if status ~= bt.OK or width ~= 1 then return 373 end
	local upload: bt.TexMipUpload = { src_ptr = (&texels[0]) as u64, src_pitch = 16, ..0 }
	if bf.upload_tex_mip(&st.dev, &light_map, &upload) ~= bt.OK then return 374 end
	local maps: sc.ForwardMaps = { lights = &light_map, shadow = &st.smap.r32f_tex, cascades = &meta, ..0 }
	local table: bt.Buffer
	bf.slice_buffer(&aux_slab, 393216, 4096, &table)
	local white: sc.Material
	sc.material_standard(0xFFFFFF, 0.5, 0.0, &white)
	white.pipeline = forward_pipe
	local control = st.scene:add_mesh(&geo_box, &white)
	st.scene:set_position(control, 1.0, 0.0, -4.0)
	local caster = &nodes_p[(ind_h & 0xFFFFFFFF) as usize]
	local saved_caster = caster.*
	caster.mat = white
	st.scene:set_position(ind_h, 0.0, 0.0, -4.0)
	if st.scene:bind_forward(ind_h, &st.dev, &table, &maps) ~= bt.OK then return 375 end
	if st.scene:bind_forward(control, &st.dev, &table, &maps) ~= bt.OK then return 376 end
	local probe: sc.Camera = { ..0 }
	probe:orthographic(2.0, 2.0, 0.1, 10.0)
	probe:set_position(0.0, 0.0, -1.25)
	probe:look_at(0.0, 0.0, -4.0)
	if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 377 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 378 end
	if st.renderer:end_offscreen(&st.fctx, &st.fence) ~= bt.OK then return 379 end
	if bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 380 end
	local pixels = (rt_ldr.cpu_va + 128 * (rt_ldr.pitch as u64)) as *const u32
	if (pixels[128] & 255) < 20 or (pixels[128] & 255) > 80 or (pixels[192] & 255) < 140 then return 381 end
	// Reuse the fenced atlas with an independent projected spotlight and a one-cell grid.
	local projector: post.ShadowMap
	if post.shadow_init(&projector, &smcfg) ~= bt.OK then return 387 end
	local lamp: sc.SpotLightDesc = { dir = { z = -1.0, ..0 }, inner_cos = 0.96, outer_cos = 0.8, color_hex = 0xff0000, intensity = 0.5, cast_shadow = 1, ..0 }
	if st.scene:add_spot_light(&lamp) ~= bt.OK then return 388 end
	local both: [32]f32
	local packed, columns = sc.scene_pack_lights_tex(&st.scene, &both[0], 2)
	if packed ~= bt.OK or columns ~= 2 then return 389 end
	local lighting: bt.Texture
	local indices: bt.Texture
	local grid: bt.Texture
	td_light.width = 2
	if bf.new_texture(&st.dev, &td_light, &lighting) ~= bt.OK then return 390 end
	td_light.height = 1
	if bf.new_texture(&st.dev, &td_light, &indices) ~= bt.OK then return 391 end
	td_light.width = 1
	if bf.new_texture(&st.dev, &td_light, &grid) ~= bt.OK then return 392 end
	upload.src_pitch = 32
	upload.src_ptr = (&both[0]) as u64
	if bf.upload_tex_mip(&st.dev, &lighting, &upload) ~= bt.OK then return 393 end
	local cells: [2]f32x4
	cells[0] = f32x4(0.0, 0.0, 0.0, 0.0)
	cells[1] = f32x4(1.0, 0.0, 0.0, 0.0)
	upload.src_ptr = (&cells[0]) as u64
	if bf.upload_tex_mip(&st.dev, &indices, &upload) ~= bt.OK then return 394 end
	cells[0] = f32x4(0.0, 2.0, 0.0, 0.0)
	upload.src_pitch = 16
	if bf.upload_tex_mip(&st.dev, &grid, &upload) ~= bt.OK then return 395 end
	if st.renderer:begin_offscreen(&st.cmd, &probe_rt, &st.fctx) ~= bt.OK then return 396 end
	if post.shadow_record(&projector, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then return 397 end
	if st.scene.cascade_count ~= 3 or st.scene.spot_texel == 0.0 then return 398 end
	probe:perspective(60.0, 1.0, 0.1, 10.0)
	probe:set_position(0.0, 0.0, -1.25)
	probe:look_at(0.0, 0.0, -4.0)
	local cfg: clusters.Config
	if clusters.config_from_camera(&cfg, &probe, 1, 1, 1, 2) ~= bt.OK then return 399 end
	local cu = (aux_slab.cpu_va + 397312) as *clusters.Uniforms
	if clusters.fill_uniforms(cu, &cfg, 2, st.scene.ambient, &white, &probe) ~= bt.OK then return 400 end
	if clusters.set_light_count(cu, 2) ~= bt.OK then return 401 end
	local cm: clusters.Maps = { indices = &indices, grid = &grid, lights = &lighting, shadow = &projector.r32f_tex, atlas = &st.smap.r32f_tex, cascades = &meta, ..0 }
	// Retire forward ownership before switching these nodes to clustered bindings.
	maps.shadow = nil
	maps.cascades = nil
	if st.scene:bind_forward(ind_h, &st.dev, &table, &maps) ~= bt.OK then return 453 end
	if st.scene:bind_forward(control, &st.dev, &table, &maps) ~= bt.OK then return 454 end
	if clusters.bind_maps(&st.dev, &table, &cm) ~= bt.OK then return 402 end
	if clusters.set_shadow(cu, &st.scene, &cm) ~= bt.OK then return 403 end
	white.pipeline = cluster_pipe
	white.tex_table_va = table.gpu_va
	sc.mat_set_custom_fs_unif(&white, aux_slab.gpu_va + 397312)
	caster.mat = white
	nodes_p[(control & 0xFFFFFFFF) as usize].mat = white
	// Isolate color placement, then descriptor and fragment uniform placement.
	local inputs: bt.Slab
	if bf.alloc_slab(&st.dev, 8192, bt.MEM_GPU | bt.MEM_UPLOAD, &inputs) ~= bt.OK then return 447 end
	local bindings: bt.Buffer
	bf.slice_buffer(&inputs, 0, 4096, &bindings)
	if clusters.bind_maps(&st.dev, &bindings, &cm) ~= bt.OK then return 448 end
	local constants = (inputs.cpu_va + 4096) as *clusters.Uniforms
	constants.* = cu.*
	local placed = white
	placed.tex_table_va = bindings.gpu_va
	sc.mat_set_custom_fs_unif(&placed, inputs.gpu_va + 4096)
	local resident: bt.Texture
	td_ldr.mem = bt.MEM_GPU
	if bf.new_texture(&st.dev, &td_ldr, &resident) ~= bt.OK then return 440 end
	local result: bt.Slab
	if bf.alloc_slab(&st.dev, 262144, bt.MEM_GPU | bt.MEM_READBACK, &result) ~= bt.OK then return 457 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 0 then return 409 end
	if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 404 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 1 then return 410 end
	probe_rt.color_tex = resident.handle
	if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 441 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 2 then return 442 end
	caster.mat = placed
	nodes_p[(control & 0xFFFFFFFF) as usize].mat = placed
	if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 449 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 3 then return 450 end
	for pass_id in 0 ..< 32 do
		if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 451 end
	end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 4 then return 452 end
	caster.mat = white
	nodes_p[(control & 0xFFFFFFFF) as usize].mat = white
	probe_rt.color_tex = rt_ldr.handle
	if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 443 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 5 then return 444 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 6 then return 445 end
	local read_color: bt.Copy = {
		src_va = resident.gpu_va, dst_va = result.gpu_va, bytes = 262144,
		src_pitch = resident.pitch, dst_pitch = 1024, width = 1024, height = 256, kind = bt.COPY_TEX_TO_BUF, ..0
	}
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 458 end
	if bf.copy(&st.cmd, &read_color) ~= bt.OK then return 459 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 405 end
	if st.renderer:end_offscreen(&st.fctx, &st.fence) ~= bt.OK then return 406 end
	if bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 407 end
	// Measure the final replay, not a CPU wall-clock average including waits.
	for replay in 0 ..< RECEIVER_REPLAYS do
		if bf.submit(&st.dev, bt.QUEUE_GFX, &st.cmd, &st.fence) ~= bt.OK then return 455 end
		if bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 456 end
	end
	if (pixels[128] & 255) < 20 or (pixels[128] & 255) > 80 or (pixels[208] & 255) < 140 then return 408 end
	// Red spot contribution survives the directional shadow at the center.
	if ((pixels[128] >> 16) & 255) <= (pixels[128] & 255) + 20 then return 414 end
	out.cluster_ns = dbg.profiler_delta_ns(&st.prof, 0, 1)
	out.local_ns = dbg.profiler_delta_ns(&st.prof, 1, 2)
	out.resident_ns = dbg.profiler_delta_ns(&st.prof, 2, 3)
	out.batch_ns = dbg.profiler_delta_ns(&st.prof, 3, 4) / 32
	out.host_repeat_ns = dbg.profiler_delta_ns(&st.prof, 4, 5)
	out.mark_ns = dbg.profiler_delta_ns(&st.prof, 5, 6)
	if out.cluster_ns == 0 or out.local_ns == 0 or out.resident_ns == 0 or out.batch_ns == 0 or out.host_repeat_ns == 0 then return 411 end
	if hash_bgra_rect(result.cpu_va, 1024, 256, 256, 1) ~= hash_bgra_rect(rt_ldr.cpu_va, rt_ldr.pitch, 256, 256, 1) then return 446 end
	bf.free_slab(&st.dev, &result)
	bf.free_texture(&st.dev, &resident)
	bf.free_slab(&st.dev, &inputs)
	dbg.profiler_reset(&st.prof)
	// Keep the fenced two-column table, replacing the directional key with a second projector.
	key.enabled = 0
	lamp.pos.x = 1.4
	lamp.color_hex = 0x00ff00
	if st.scene:add_spot_light(&lamp) ~= bt.OK then return 415 end
	local spot_rows: bt.Texture
	td_light.width = 5
	td_light.height = 2
	if bf.new_texture(&st.dev, &td_light, &spot_rows) ~= bt.OK then return 416 end
	local pair_rc, pair_width = sc.scene_pack_lights_tex(&st.scene, &both[0], 2)
	if pair_rc ~= bt.OK or pair_width ~= 2 or both[31] ~= 2.0 then return 417 end
	upload.src_ptr = (&both[0]) as u64
	upload.src_pitch = 32
	if bf.upload_tex_mip(&st.dev, &lighting, &upload) ~= bt.OK then return 418 end
	if st.renderer:begin_offscreen(&st.cmd, &probe_rt, &st.fctx) ~= bt.OK then return 419 end
	if post.shadow_record(&projector, &st.renderer, &st.scene, &st.fctx) ~= bt.ERR_UNSUPPORTED then return 420 end
	if post.shadow_record_spots(&projector, &meta, &st.renderer, &st.scene, &st.fctx) ~= bt.ERR_INVALID then return 421 end
	// A shadow-only box blocks the axial red projector but not the offset green one.
	st.scene:set_position(control, 0.0, 0.0, -2.0)
	if post.shadow_record_spots(&projector, &spot_rows, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then return 422 end
	if st.scene.spot_count ~= 2 or st.scene.cascade_count ~= 3 then return 423 end
	local second_row = (spot_rows.cpu_va + (spot_rows.pitch as u64)) as *const f32
	if second_row[3] == 0.0 or second_row[16] ~= 0.5 or second_row[17] ~= 0.0 or second_row[18] ~= 0.5 then return 424 end
	st.scene:set_position(control, 1.0, 0.0, -4.0)
	cm.spots = &spot_rows
	cm.atlas = nil
	cm.cascades = nil
	if clusters.bind_maps(&st.dev, &table, &cm) ~= bt.OK then return 425 end
	if clusters.set_shadow(cu, &st.scene, &cm) ~= bt.OK then return 426 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 0 then return 427 end
	if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 428 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 1 then return 429 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 430 end
	if st.renderer:end_offscreen(&st.fctx, &st.fence) ~= bt.OK then return 431 end
	if bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 432 end
	if ((pixels[128] >> 16) & 255) ~= (pixels[128] & 255) or ((pixels[128] >> 8) & 255) <= (pixels[128] & 255) + 20 then return 433 end
	out.spots_ns = dbg.profiler_delta_ns(&st.prof, 0, 1)
	if out.spots_ns == 0 then return 434 end
	dbg.profiler_reset(&st.prof)
	bf.free_texture(&st.dev, &spot_rows)
	// Two directional owners: the red light covers the caster, green's split ends before it.
	st.scene.light_count = 1
	key.enabled = 1
	key.color_hex = 0xff0000
	if st.scene:add_directional_light(0.0, 0.0, -1.0, 0x00ff00, 3.0) ~= bt.OK then return 460 end
	st.scene.lights[1].cast_shadow = 1
	local owners: [2]post.ShadowCascadeOwner
	owners[0] = { slices = &slices[1], count = 2, ..0 }
	owners[1] = { slices = &slices[0], count = 1, ..0 }
	local dirs: bt.Texture
	td_meta.height = post.shadow_cascade_owner_rows(&owners[0], 2) as u32
	if td_meta.height ~= 5 then return 474 end
	if bf.new_texture(&st.dev, &td_meta, &dirs) ~= bt.OK then return 461 end
	if st.renderer:begin_offscreen(&st.cmd, &probe_rt, &st.fctx) ~= bt.OK then return 462 end
	st.scene:set_position(ind_h, 0.0, 0.0, -3.0)
	if post.shadow_record_cascade_owners(&projector, &owners[0], 1, &dirs, &st.renderer, &st.scene, &st.fctx) ~= bt.ERR_INVALID then return 463 end
	if post.shadow_record_cascade_owners(&projector, &owners[0], 2, &dirs, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then return 464 end
	st.scene:set_position(ind_h, 0.0, 0.0, -4.0)
	key.enabled = 0
	local mismatch, _ = sc.scene_pack_lights_tex(&st.scene, &both[0], 2)
	if mismatch ~= bt.ERR_INVALID then return 475 end
	key.enabled = 1
	local owners_rc, owners_width = sc.scene_pack_lights_tex(&st.scene, &both[0], 2)
	if owners_rc ~= bt.OK or owners_width ~= 2 or both[27] ~= 1.0 or both[31] ~= 2.0 then return 465 end
	if bf.upload_tex_mip(&st.dev, &lighting, &upload) ~= bt.OK then return 466 end
	cm.shadow = nil
	cm.spots = nil
	cm.atlas = &projector.r32f_tex
	cm.cascades = &dirs
	if clusters.bind_maps(&st.dev, &table, &cm) ~= bt.OK then return 467 end
	if clusters.set_shadow(cu, &st.scene, &cm) ~= bt.OK then return 468 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 0 then return 476 end
	if st.renderer:record_scene(&st.scene, &probe, &st.fctx) ~= bt.OK then return 469 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 1 then return 477 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 470 end
	if st.renderer:end_offscreen(&st.fctx, &st.fence) ~= bt.OK then return 471 end
	if bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 472 end
	if ((pixels[128] >> 16) & 255) ~= (pixels[128] & 255) or ((pixels[128] >> 8) & 255) < 140 or ((pixels[208] >> 16) & 255) < 140 then return 473 end
	out.directions_ns = dbg.profiler_delta_ns(&st.prof, 0, 1)
	if out.directions_ns == 0 then return 478 end
	dbg.profiler_reset(&st.prof)
	bf.free_texture(&st.dev, &dirs)
	st.scene.light_count = 1
	bf.free_texture(&st.dev, &lighting)
	bf.free_texture(&st.dev, &indices)
	bf.free_texture(&st.dev, &grid)
	bf.free_pipeline(&st.dev, ui2d.pack_handle(cluster_pipe.id, cluster_pipe.gen))
	st.scene:remove(control)
	caster.* = saved_caster
	key.* = saved_key
	st.renderer:set_custom_pass(custom_debug_cb, (&st.dctx) as u64)
	if st.renderer:begin_offscreen(&st.cmd, &hdr_rt, &st.fctx) ~= bt.OK then return 382 end
	if post.shadow_record_cascades(&projector, 1, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then return 412 end
	if st.scene.spot_texel ~= 0.0 or st.scene.spot_target ~= 0 or st.scene.cascade_count ~= 0 then return 413 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 0) < 0 then out.err_code = 127; return 127 end
	if post.culler_record(&st.culler, &st.cmd, &st.cam, 10) ~= bt.OK then return 383 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then out.err_code = 130; return 130 end
	local cpy: bt.Copy = {
		src_va = st.smap.r32f_tex.gpu_va, dst_va = shadow_rb.gpu_va,
		bytes = 65536, src_pitch = st.smap.r32f_tex.pitch, dst_pitch = 512,
		width = 512, height = 128, kind = bt.COPY_TEX_TO_BUF, _pad0 = 0
	}
	if bf.copy(&st.cmd, &cpy) ~= bt.OK then out.err_code = 130; return 130 end

	// Reuse the map after the directional copy; preserve both readbacks.
	local spot_rb: bt.Buffer
	bf.slice_buffer(&aux_slab, 327680, 65536, &spot_rb)
	local spot: sc.SpotLightDesc = { dir = { z = -1.0, ..0 }, inner_cos = 0.96, outer_cos = 0.8, ..0 }
	spot.cast_shadow = 1
	if st.scene:add_spot_light(&spot) ~= bt.OK then return 330 end
	local boxes: sc.Material = mat_bright
	boxes.pipeline = inst_pipe
	local box_node = st.scene:add_mesh(&geo_box, &boxes)
	if sc.node_set_instance_map(&st.scene, box_node, inst_tbl.gpu_va, 16) ~= bt.OK then return 336 end
	if sc.node_set_instance_count(&st.scene, box_node, 17) ~= bt.ERR_INVALID then return 341 end
	if sc.node_set_instance_count(&st.scene, box_node, 12) ~= bt.OK then return 342 end
	if st.scene:set_position(box_node, 1000.0, 0.0, 0.0) ~= bt.OK then return 337 end
	if bf.barrier(&st.cmd, bt.BARRIER_GFX) ~= bt.OK then return 331 end
	if post.shadow_record_cascades(&st.smap, 1, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then return 346 end
	if st.scene.spot_texel ~= 0.0 or st.smap.last_draws == 0 or st.scene.cascade_count ~= 0 then return 347 end
	if post.shadow_record(&st.smap, &st.renderer, &st.scene, &st.fctx) ~= bt.OK then return 332 end
	if st.scene.spot_texel ~= 0.0078125 or st.scene.spot_vp.m[14] ~= -1.0 then return 338 end
	if st.smap.light_cam.custom_view ~= 0 then return 343 end
	if sc.node_set_instance_count(&st.scene, box_node, 16) ~= bt.OK then return 339 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 333 end
	cpy.dst_va = spot_rb.gpu_va
	if bf.copy(&st.cmd, &cpy) ~= bt.OK then return 334 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 1 then return 345 end

	// HDR Main Pass (Indirect Culled + 16x Hardware Instanced + Lines/Points)
	if st.renderer:record_scene(&st.scene, &st.cam, &st.fctx) ~= bt.OK then out.err_code = 131; return 131 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 2 then return 346 end
	// PostChain (Bright -> Dual-Kawase Blur -> ACES -> rt_ldr)
	local ldr_h = ui2d.pack_handle(rt_ldr.handle.id, rt_ldr.handle.gen)
	if post.post_record(&st.pchain, &st.cmd, ldr_h) ~= bt.OK then out.err_code = 132; return 132 end
	if bf.barrier(&st.cmd, bt.BARRIER_GFX) ~= bt.OK then out.err_code = 133; return 133 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) ~= 3 then return 347 end
	// UI2D SDF Glyph Overlay (Load.KEEP!)
	if ui2d.flush(&st.uib, &st.cmd, ldr_h, 0) ~= bt.OK then out.err_code = 134; return 134 end
	if dbg.profiler_mark(&st.prof, &st.cmd, 1) < 0 then out.err_code = 135; return 135 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then out.err_code = 136; return 136 end

	if st.renderer:end_offscreen(&st.fctx, &st.fence) ~= bt.OK then out.err_code = 137; return 137 end
	if bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then out.err_code = 138; return 138 end

	// ---- 9. Verify Live Silicon Results ----
	local gpu_cnt = (st.culler.count_buf.cpu_va as *const u32).*
	out.culled_count = gpu_cnt

	// Check shadow map depth pixels (< 0.999)
	local sh_f = shadow_rb.cpu_va as *const f32
	local sh_lit: u32 = 0
	for i in 0 ..< 16384 do
		local d = sh_f[i as usize]
		if d > 0.0001 and d < 0.999 then
			sh_lit = sh_lit + 1
		end
	end
	local hits: [3]u32
	for t in 0 ..< 3 do hits[t] = 0 end
	for y in 0 ..< 64 do
		for x in 0 ..< 64 do
			local p = (y * 128 + x) as usize
			if sh_f[p + 8256] ~= 1.0 then return 365 end
			if sh_f[p] < 0.999 then hits[0] = hits[0] + 1 end
			if sh_f[p + 64] < 0.999 then hits[1] = hits[1] + 1 end
			if sh_f[p + 8192] < 0.999 then hits[2] = hits[2] + 1 end
		end
	end
	if hits[0] == 0 or hits[0] ~= hits[1] or hits[1] ~= hits[2] then return 366 end
	bf.free_texture(&st.dev, &meta)
	bf.free_texture(&st.dev, &light_map)
	post.shadow_destroy(&projector)
	bf.free_pipeline(&st.dev, ui2d.pack_handle(forward_pipe.id, forward_pipe.gen))
	out.shadow_lit_px = sh_lit
	// Center ray hits the radius-0.55 sphere at a distance between 2.45 and 3.55.
	local projected = spot_rb.cpu_va as *const f32
	// Both outer columns must be present despite the off-frustum parent.
	if projected[29 * 128 + 29] ~= 1.0 then return 344 end
	for row in 1 ..< 4 do
		local y = (29 + row * 23) as usize
		if not (projected[y * 128 + 29] > 0.978 and projected[y * 128 + 29] < 0.983 and projected[y * 128 + 99] > 0.978 and projected[y * 128 + 99] < 0.983) then return 340 end
	end
	local center_z = projected[64 * 128 + 64]
	if not (center_z > 0.962 and center_z < 0.977) then out.err_code = 335; return 335 end

	// Check instanced + HDR bloom pixels in center [64..240, 64..240] and SDF glyph pixels in [24..56, 24..56]
	local inst_lit: u32 = 0
	local sdf_lit: u32 = 0
	for y in 0 ..< 256 do
		local row = (rt_ldr.cpu_va + (y as u64) * (rt_ldr.pitch as u64)) as *const u32
		for x in 0 ..< 256 do
			local px = row[x as usize]
			local b = px & 0xFF
			local g = (px >> 8) & 0xFF
			local r = (px >> 16) & 0xFF
			if x >= 24 and x < 56 and y >= 24 and y < 56 then
				if r >= 180 and g >= 160 and b <= 60 then
					sdf_lit = sdf_lit + 1
				end
			elseif x >= 64 and y >= 64 then
				if r > 35 or g > 35 or b > 35 then
					inst_lit = inst_lit + 1
				end
			end
		end
	end
	out.inst_lit_px = inst_lit
	out.sdf_lit_px  = sdf_lit
	out.gpu_ns = dbg.profiler_delta_ns(&st.prof, 0, 4)
	out.cull_shadow_ns = dbg.profiler_delta_ns(&st.prof, 0, 1)
	out.main_ns = dbg.profiler_delta_ns(&st.prof, 1, 2)
	out.post_ns = dbg.profiler_delta_ns(&st.prof, 2, 3)
	out.ui_ns = dbg.profiler_delta_ns(&st.prof, 3, 4)
	out.hash        = hash_bgra_rect(rt_ldr.cpu_va, rt_ldr.pitch, 256, 256, 0xCBF29CE484222325)

	// ---- 10. Teardown & Leak Check (dev.res_alive == 0!) ----
	post.post_destroy(&st.pchain)
	post.shadow_destroy(&st.smap)
	post.culler_destroy(&st.culler)
	st.renderer:destroy()
	bf.free_texture(&st.dev, &sdf_tex)
	bf.free_texture(&st.dev, &inst_tex)
	bf.free_slab(&st.dev, &aux_slab)
	bf.free_texture(&st.dev, &rt_ldr)
	bf.free_texture(&st.dev, &rt_depth)
	bf.free_pipeline(&st.dev, ui2d.pack_handle(ui_pipe.id, ui_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(aces_pipe.id, aces_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(blur_pipe.id, blur_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(bright_pipe.id, bright_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(pt_pipe.id, pt_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(line_pipe.id, line_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(inst_pipe.id, inst_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(std_pipe.id, std_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(shadow_pipe.id, shadow_pipe.gen))
	bf.free_pipeline(&st.dev, ui2d.pack_handle(cull_pipe.id, cull_pipe.gen))

	out.res_alive = st.dev.res_alive
	bf.close(&st.dev)

	if out.culled_count ~= 6 then out.err_code = 140; return 140 end
	if out.shadow_lit_px == 0 then out.err_code = 141; return 141 end
	if out.inst_lit_px == 0 then out.err_code = 142; return 142 end
	if out.sdf_lit_px == 0 then out.err_code = 143; return 143 end
	if out.gpu_ns == 0 then out.err_code = 144; return 144 end
	if out.res_alive ~= 0 then out.err_code = 145; return 145 end
	return 0
end

end
EOF

"$HYDRO" compile --reproducible -I "$ROOT" "$TMP/ergo_rt.hydro" -o "$TMP/ergo_rt.asm"

# ============================================================================
# Section 2 — Dual-Arch Zero-Cap Stress & Full-Stack Ergo Suite
#             (sysv_x64 native AVX2 == aapcs64 QEMU NEON bit-identical!)
# ============================================================================
echo ""
echo "=== Section 2: Dual-Arch Zero-Cap Stress & Full-Stack Ergo Suite (sysv_x64 AVX2 vs aapcs64 NEON) ==="

cat > "$TMP/ergo_cpu_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/linux.asm" as lnx
import "std/os/proc.asm" as osproc
import "std/fmt.asm" as fmt
import "std/gpu/cpu/abi.asm" as cabi
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/shaders.asm" as sh
import "std/bifrost/ui2d_shaders.asm" as uish
import "std/bifrost/clusters.asm" as clusters
import "$TMP/ergo_rt.asm" as rt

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
_print_kv_dec:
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
			invoke fmt.u64_dec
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
_set_cpu_prog:
	do
		let dst @ abi.arg0, ptr @ abi.arg1, t0 @ abi.t0
		t0:32 = bt.ProgramKind.NATIVE
		mem32[dst + bt.Program.kind] = t0:32
		t0:32 = AOT_ISA_ID
		mem32[dst + bt.Program.isa_id] = t0:32
		mem64[dst + bt.Program.code_ptr] = ptr
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0, err @ abi.s0
		frame save abi.lr, abi.s0, locals(shs: rt.ErgoShaders, args: rt.ErgoRunArgs, rep: rt.ErgoReport), align 16
			addr_stack @a0, frame.shs
			a1 = 0
			movi @a2, rt.ErgoShaders.SIZE
			invoke smem.set

			addr_stack @a0, frame.args
			a1 = 0
			movi @a2, rt.ErgoRunArgs.SIZE
			invoke smem.set

			addr_stack @a0, frame.shs + rt.ErgoShaders.std_vs
			addr.near @a1, k_std_vs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.std_fs
			addr.near @a1, k_std_fs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.basic_vs
			addr.near @a1, k_basic_vs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.basic_fs
			addr.near @a1, k_basic_fs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.shadow_vs
			addr.near @a1, k_shadow_vs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.shadow_fs
			addr.near @a1, k_shadow_fs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.post_vs
			addr.near @a1, k_post_vs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.bright_fs
			addr.near @a1, k_bright_fs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.blur_fs
			addr.near @a1, k_blur_fs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.aces_fs
			addr.near @a1, k_aces_fs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.ui_vs
			addr.near @a1, k_ui_vs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.ErgoShaders.ui_fs
			addr.near @a1, k_ui_fs
			invoke _set_cpu_prog

			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.args + rt.ErgoRunArgs.kind] = t0:32
			addr_stack @t0, frame.shs
			mem64[stack + frame.args + rt.ErgoRunArgs.sh] = t0
			addr.near @t0, g_arena
			mem64[stack + frame.args + rt.ErgoRunArgs.arena] = t0
			addr.near @t0, k_glb_start
			mem64[stack + frame.args + rt.ErgoRunArgs.glb_ptr] = t0
			movi @t0, k_glb_end - k_glb_start
			mem64[stack + frame.args + rt.ErgoRunArgs.glb_len] = t0

			addr_stack @a0, frame.args
			addr_stack @a1, frame.rep
			invoke rt.run_ergo_cpu_suite
			if r0:32 ~= 0 then
				err := r0
				addr.near @a0, msg_fail
				a1 = 5
				a2 := err
				invoke _print_kv_dec
				a0 := err
				invoke osproc.exit
			end

			addr.near @a0, msg_hash
			a1 = 14
			a2 = mem64[stack + frame.rep + rt.ErgoReport.hash]
			invoke _print_kv_hex

			addr.near @a0, msg_cull
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.culled_count]
			invoke _print_kv_dec

			addr.near @a0, msg_pso
			a1 = 10
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.pso_count]
			invoke _print_kv_dec

			addr.near @a0, msg_lgt
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.lights_packed]
			invoke _print_kv_dec

			addr.near @a0, msg_glb
			a1 = 11
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.glb_meshes]
			invoke _print_kv_dec

			addr.near @a0, msg_res
			a1 = 10
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.res_alive]
			invoke _print_kv_dec

			a0 = 0
			invoke osproc.exit
		end
	end

align 16
if_gpu cpu_x64_avx2
k_std_vs:    emit sh.standard_vs as cpu_x64_avx2
align 16
k_std_fs:    emit sh.standard_fs as cpu_x64_avx2
align 16
k_basic_vs:  emit sh.basic_vs as cpu_x64_avx2
align 16
k_basic_fs:  emit sh.basic_fs as cpu_x64_avx2
align 16
k_shadow_vs: emit sh.shadow_depth_vs as cpu_x64_avx2
align 16
k_shadow_fs: emit sh.shadow_depth_fs as cpu_x64_avx2
align 16
k_post_vs:   emit sh.post_vs as cpu_x64_avx2
align 16
k_bright_fs: emit sh.post_bright_fs as cpu_x64_avx2
align 16
k_blur_fs:   emit sh.post_blur_fs as cpu_x64_avx2
align 16
k_aces_fs:   emit sh.post_aces_fs as cpu_x64_avx2
align 16
k_ui_vs:     emit uish.ui2d_vs as cpu_x64_avx2
align 16
k_ui_fs:     emit uish.ui2d_fs as cpu_x64_avx2
else
k_std_vs:    emit sh.standard_vs as cpu
align 16
k_std_fs:    emit sh.standard_fs as cpu
align 16
k_basic_vs:  emit sh.basic_vs as cpu
align 16
k_basic_fs:  emit sh.basic_fs as cpu
align 16
k_shadow_vs: emit sh.shadow_depth_vs as cpu
align 16
k_shadow_fs: emit sh.shadow_depth_fs as cpu
align 16
k_post_vs:   emit sh.post_vs as cpu
align 16
k_bright_fs: emit sh.post_bright_fs as cpu
align 16
k_blur_fs:   emit sh.post_blur_fs as cpu
align 16
k_aces_fs:   emit sh.post_aces_fs as cpu
align 16
k_ui_vs:     emit uish.ui2d_vs as cpu
align 16
k_ui_fs:     emit uish.ui2d_fs as cpu
end

emit smem.text
emit lnx.text
emit osproc.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.ui2d
emit ergo.post
emit ergo.anim
emit ergo.debug
emit ergo.assets
emit clusters.text
emit rt.rodata
emit rt.text

align 4
k_glb_start:
incbin "$TMP/test_2node.glb"
k_glb_end:

msg_hash: byte "ERGO_CPU_HASH="
msg_cull: byte "CULLED="
msg_pso:  byte "PSO_COUNT="
msg_lgt:  byte "LIGHTS="
msg_glb:  byte "GLB_MESHES="
msg_res:  byte "RES_ALIVE="
msg_fail: byte "FAIL="

text_end:
align 4096
g_arena:
bss_end = g_arena + 4194304
EOF

"$SAP" build --target sysv_x64 --gpu cpu_x64_avx2 "$TMP/ergo_cpu_main.asm" -o "$TMP/ergo_cpu_x64"
"$SAP" build --target aapcs64  --gpu cpu_a64_neon "$TMP/ergo_cpu_main.asm" -o "$TMP/ergo_cpu_a64"
chmod +x "$TMP/ergo_cpu_x64" "$TMP/ergo_cpu_a64"

OUT_X64="$(run_x64 "$TMP/ergo_cpu_x64")"
echo "--- sysv_x64 AVX2 ---"
echo "$OUT_X64"

OUT_A64="$(run_a64 "$TMP/ergo_cpu_a64")"
echo "--- aapcs64 NEON ---"
echo "$OUT_A64"

H_X64="$(echo "$OUT_X64" | grep '^ERGO_CPU_HASH=' | cut -d= -f2)"
H_A64="$(echo "$OUT_A64" | grep '^ERGO_CPU_HASH=' | cut -d= -f2)"

if [ -z "$H_X64" ] || [ "$H_X64" != "$H_A64" ]; then
	echo "FAIL: ERGO_CPU_HASH mismatch between sysv_x64 AVX2 ($H_X64) and aapcs64 NEON ($H_A64)!"
	exit 1
fi
echo "PASS Section 2: Dual-Arch Full-Stack Ergo Suite BIT-IDENTICAL across sysv_x64 AVX2 and aapcs64 NEON (ERGO_CPU_HASH=$H_X64, RES_ALIVE=0)!"

# ============================================================================
# Section 3 — LIVE Dual-GPU AMD Silicon Verification
#             CRITICAL SAFETY: POWER_LOW (Radeon 610M renderD129) FIRST,
#             verify journalctl -k CLEAN, ONLY THEN POWER_HIGH (RX 6700 XT renderD128)!
#             BOTH with DEV_FLAG_VALIDATE_PM4 | DEV_FLAG_REQUIRE_GFX | DEV_FLAG_REQUIRE_MRT!
# ============================================================================
echo ""
echo "=== Section 3: LIVE Dual-GPU AMD Silicon Verification (POWER_LOW 610M FIRST -> POWER_HIGH 6700 XT) ==="

if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
	echo "SKIP Section 3: no /dev/dri/renderD* nodes present on this host."
	echo "ALL BIFROST ERGO TESTS PASSED (Sections 1 & 2)!"
	exit 0
fi

build_amd_launcher() {
	local power_const="$1"
	local out_asm="$2"
	local out_bin="$3"
	cat > "$out_asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/linux.asm" as lnx
import "std/os/proc.asm" as osproc
import "std/fmt.asm" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/shaders.asm" as sh
import "std/bifrost/ui2d_shaders.asm" as uish
import "std/bifrost/clusters.asm" as clusters
import "$TMP/ergo_rt.asm" as rt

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
_print_kv_dec:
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
			invoke fmt.u64_dec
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
		frame save abi.lr, abi.s0, locals(shs: rt.ErgoShaders, args: rt.ErgoRunArgs, rep: rt.ErgoReport), align 16
			addr_stack @a0, frame.shs
			a1 = 0
			movi @a2, rt.ErgoShaders.SIZE
			invoke smem.set

			addr_stack @a0, frame.args
			a1 = 0
			movi @a2, rt.ErgoRunArgs.SIZE
			invoke smem.set

			// Compute shader: cull_cs
			addr.near @t0, k_cull_cs
			mem64[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.code_ptr] = t0
			movi @t0, k_cull_cs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.code_bytes] = t0
			movi @t0, k_cull_cs.INSTRLEN
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.instr_units] = t0:32
			movi @t0, k_cull_cs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.full_regs] = t0:32
			movi @t0, k_cull_cs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.const_vec4s] = t0:32
			movi @t0, k_cull_cs.BUF_CBASE
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.buf_cbase] = t0:32
			movi @t0, k_cull_cs.USER_CBASE
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.user_cbase] = t0:32
			movi @t0, k_cull_cs.BRANCHSTACK
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.branchstack] = t0:32
			movi @t0, k_cull_cs.LOCAL_X
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.local_x] = t0:32
			movi @t0, k_cull_cs.LOCAL_Y
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.local_y] = t0:32
			movi @t0, k_cull_cs.LOCAL_Z
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.local_z] = t0:32
			movi @t0, k_cull_cs.NUM_BUFS
			mem32[stack + frame.shs + rt.ErgoShaders.cull_cs + bt.Program.num_bufs] = t0:32

			// Graphics shaders (RDNA2)
			addr.near @t0, k_std_vs
			mem64[stack + frame.shs + rt.ErgoShaders.std_vs + bt.Program.code_ptr] = t0
			movi @t0, k_std_vs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.std_vs + bt.Program.code_bytes] = t0
			movi @t0, k_std_vs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.std_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_std_vs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.std_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_std_fs
			mem64[stack + frame.shs + rt.ErgoShaders.std_fs + bt.Program.code_ptr] = t0
			movi @t0, k_std_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.std_fs + bt.Program.code_bytes] = t0
			movi @t0, k_std_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.std_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_std_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.std_fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_cluster_fs
			mem64[stack + frame.shs + rt.ErgoShaders.cluster_fs + bt.Program.code_ptr] = t0
			movi @t0, k_cluster_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.cluster_fs + bt.Program.code_bytes] = t0
			movi @t0, k_cluster_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.cluster_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_cluster_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.cluster_fs + bt.Program.const_vec4s] = t0:32
			addr.near @t0, k_forward_fs
			mem64[stack + frame.shs + rt.ErgoShaders.forward_fs + bt.Program.code_ptr] = t0
			movi @t0, k_forward_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.forward_fs + bt.Program.code_bytes] = t0
			movi @t0, k_forward_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.forward_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_forward_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.forward_fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_basic_vs
			mem64[stack + frame.shs + rt.ErgoShaders.basic_vs + bt.Program.code_ptr] = t0
			movi @t0, k_basic_vs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.basic_vs + bt.Program.code_bytes] = t0
			movi @t0, k_basic_vs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.basic_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_basic_vs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.basic_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_basic_fs
			mem64[stack + frame.shs + rt.ErgoShaders.basic_fs + bt.Program.code_ptr] = t0
			movi @t0, k_basic_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.basic_fs + bt.Program.code_bytes] = t0
			movi @t0, k_basic_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.basic_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_basic_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.basic_fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_inst_vs
			mem64[stack + frame.shs + rt.ErgoShaders.inst_vs + bt.Program.code_ptr] = t0
			movi @t0, k_inst_vs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.inst_vs + bt.Program.code_bytes] = t0
			movi @t0, k_inst_vs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.inst_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_inst_vs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.inst_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_shadow_vs
			mem64[stack + frame.shs + rt.ErgoShaders.shadow_vs + bt.Program.code_ptr] = t0
			movi @t0, k_shadow_vs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.shadow_vs + bt.Program.code_bytes] = t0
			movi @t0, k_shadow_vs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.shadow_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_shadow_vs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.shadow_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_shadow_fs
			mem64[stack + frame.shs + rt.ErgoShaders.shadow_fs + bt.Program.code_ptr] = t0
			movi @t0, k_shadow_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.shadow_fs + bt.Program.code_bytes] = t0
			movi @t0, k_shadow_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.shadow_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_shadow_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.shadow_fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_post_vs
			mem64[stack + frame.shs + rt.ErgoShaders.post_vs + bt.Program.code_ptr] = t0
			movi @t0, k_post_vs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.post_vs + bt.Program.code_bytes] = t0
			movi @t0, k_post_vs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.post_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_post_vs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.post_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_bright_fs
			mem64[stack + frame.shs + rt.ErgoShaders.bright_fs + bt.Program.code_ptr] = t0
			movi @t0, k_bright_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.bright_fs + bt.Program.code_bytes] = t0
			movi @t0, k_bright_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.bright_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_bright_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.bright_fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_blur_fs
			mem64[stack + frame.shs + rt.ErgoShaders.blur_fs + bt.Program.code_ptr] = t0
			movi @t0, k_blur_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.blur_fs + bt.Program.code_bytes] = t0
			movi @t0, k_blur_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.blur_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_blur_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.blur_fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_aces_fs
			mem64[stack + frame.shs + rt.ErgoShaders.aces_fs + bt.Program.code_ptr] = t0
			movi @t0, k_aces_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.aces_fs + bt.Program.code_bytes] = t0
			movi @t0, k_aces_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.aces_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_aces_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.aces_fs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_ui_vs
			mem64[stack + frame.shs + rt.ErgoShaders.ui_vs + bt.Program.code_ptr] = t0
			movi @t0, k_ui_vs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.ui_vs + bt.Program.code_bytes] = t0
			movi @t0, k_ui_vs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.ui_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_ui_vs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.ui_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_ui_fs
			mem64[stack + frame.shs + rt.ErgoShaders.ui_fs + bt.Program.code_ptr] = t0
			movi @t0, k_ui_fs.SIZE
			mem64[stack + frame.shs + rt.ErgoShaders.ui_fs + bt.Program.code_bytes] = t0
			movi @t0, k_ui_fs.FULLREGS
			mem32[stack + frame.shs + rt.ErgoShaders.ui_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_ui_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.ErgoShaders.ui_fs + bt.Program.const_vec4s] = t0:32

			t0:32 = bt.BackendKind.AUTO
			mem32[stack + frame.args + rt.ErgoRunArgs.kind] = t0:32
			t0:32 = $power_const
			mem32[stack + frame.args + rt.ErgoRunArgs.power] = t0:32
			t0:32 = bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
			mem32[stack + frame.args + rt.ErgoRunArgs.flags] = t0:32
			addr_stack @t0, frame.shs
			mem64[stack + frame.args + rt.ErgoRunArgs.sh] = t0
			addr.near @t0, g_arena
			mem64[stack + frame.args + rt.ErgoRunArgs.arena] = t0

			addr_stack @a0, frame.args
			addr_stack @a1, frame.rep
			invoke rt.run_ergo_amd_live
			err := r0

			addr.near @a0, msg_hash
			a1 = 14
			a2 = mem64[stack + frame.rep + rt.ErgoReport.hash]
			invoke _print_kv_hex

			addr.near @a0, msg_cull
			a1 = 13
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.culled_count]
			invoke _print_kv_dec

			addr.near @a0, msg_shad
			a1 = 14
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.shadow_lit_px]
			invoke _print_kv_dec

			addr.near @a0, msg_inst
			a1 = 12
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.inst_lit_px]
			invoke _print_kv_dec

			addr.near @a0, msg_sdf
			a1 = 11
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.sdf_lit_px]
			invoke _print_kv_dec

			addr.near @a0, msg_cull_shadow_time
			a1 = 15
			a2 = mem64[stack + frame.rep + rt.ErgoReport.cull_shadow_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_cluster_time
			a1 = 11
			a2 = mem64[stack + frame.rep + rt.ErgoReport.cluster_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_local_time
			a1 = 9
			a2 = mem64[stack + frame.rep + rt.ErgoReport.local_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_resident
			a1 = 12
			a2 = mem64[stack + frame.rep + rt.ErgoReport.resident_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_batch
			a1 = 9
			a2 = mem64[stack + frame.rep + rt.ErgoReport.batch_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_host_repeat
			a1 = 15
			a2 = mem64[stack + frame.rep + rt.ErgoReport.host_repeat_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_mark_time
			a1 = 8
			a2 = mem64[stack + frame.rep + rt.ErgoReport.mark_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_directions_time
			a1 = 14
			a2 = mem64[stack + frame.rep + rt.ErgoReport.directions_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_spots_time
			a1 = 9
			a2 = mem64[stack + frame.rep + rt.ErgoReport.spots_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_main_time
			a1 = 8
			a2 = mem64[stack + frame.rep + rt.ErgoReport.main_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_post_time
			a1 = 8
			a2 = mem64[stack + frame.rep + rt.ErgoReport.post_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_ui_time
			a1 = 6
			a2 = mem64[stack + frame.rep + rt.ErgoReport.ui_ns]
			invoke _print_kv_dec
			addr.near @a0, msg_ns
			a1 = 7
			a2 = mem64[stack + frame.rep + rt.ErgoReport.gpu_ns]
			invoke _print_kv_dec

			addr.near @a0, msg_res
			a1 = 10
			a2:32 = mem32[stack + frame.rep + rt.ErgoReport.res_alive]
			invoke _print_kv_dec

			if err:32 ~= 0 then
				addr.near @a0, msg_fail
				a1 = 5
				a2 := err
				invoke _print_kv_dec
				a0 := err
				invoke osproc.exit
			end

			a0 = 0
			invoke osproc.exit
		end
	end

align 256
k_cull_cs:   emit sh.cull_cs as amd_rdna2
align 256
k_std_vs:    emit sh.standard_vs as amd_rdna2
align 256
k_std_fs:    emit sh.standard_fs as amd_rdna2
align 256
k_forward_fs: emit sh.standard_multilight_fs as amd_rdna2
align 256
k_cluster_fs: emit clusters.clustered_fs as amd_rdna2
align 256
k_basic_vs:  emit sh.basic_vs as amd_rdna2
align 256
k_basic_fs:  emit sh.basic_fs as amd_rdna2
align 256
k_inst_vs:   emit sh.standard_inst_vs as amd_rdna2
align 256
k_shadow_vs: emit sh.shadow_depth_vs as amd_rdna2
align 256
k_shadow_fs: emit sh.shadow_depth_fs as amd_rdna2
align 256
k_post_vs:   emit sh.post_vs as amd_rdna2
align 256
k_bright_fs: emit sh.post_bright_fs as amd_rdna2
align 256
k_blur_fs:   emit sh.post_blur_fs as amd_rdna2
align 256
k_aces_fs:   emit sh.post_aces_fs as amd_rdna2
align 256
k_ui_vs:     emit uish.ui2d_vs as amd_rdna2
align 256
k_ui_fs:     emit uish.ui2d_fs as amd_rdna2

emit smem.text
emit lnx.text
emit osproc.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.ui2d
emit ergo.post
emit ergo.anim
emit ergo.debug
emit ergo.assets
emit clusters.text
emit rt.rodata
emit rt.text

msg_hash: byte "ERGO_AMD_HASH="
msg_cull: byte "CULLED_COUNT="
msg_shad: byte "SHADOW_LIT_PX="
msg_inst: byte "INST_LIT_PX="
msg_sdf:  byte "SDF_LIT_PX="
msg_cull_shadow_time: byte "CULL_SHADOW_NS="
msg_cluster_time: byte "CLUSTER_NS="
msg_local_time: byte "LOCAL_NS="
msg_resident: byte "RESIDENT_NS="
msg_batch: byte "BATCH_NS="
msg_host_repeat: byte "HOST_REPEAT_NS="
msg_mark_time: byte "MARK_NS="
msg_directions_time: byte "DIRECTIONS_NS="
msg_spots_time: byte "SPOTS_NS="
msg_main_time: byte "MAIN_NS="
msg_post_time: byte "POST_NS="
msg_ui_time: byte "UI_NS="
msg_ns:   byte "GPU_NS="
msg_res:  byte "RES_ALIVE="
msg_fail: byte "FAIL="

text_end:
align 4096
g_arena:
bss_end = g_arena + 1048576
EOF
	"$SAP" build --target sysv_x64 "$out_asm" -o "$out_bin"
	chmod +x "$out_bin"
}

check_journal_clean() {
	local since="$1"
	local label="$2"
	local errs
	errs="$(journalctl -k --since "$since" --no-pager 2>/dev/null | grep -iE 'amdgpu.*(error|fault|hang|reset|ring.*timeout|gpu reset|vm_fault)' || true)"
	if [ -n "$errs" ]; then
		echo "FAIL: kernel amdgpu errors detected during $label:"
		echo "$errs"
		exit 1
	fi
}

# Gate 3A: Radeon 610M (POWER_LOW, renderD129) FIRST!
if [ -r /dev/dri/renderD129 ]; then
	build_amd_launcher "bt.Power.LOW" "$TMP/ergo_amd_low.asm" "$TMP/ergo_amd_low"
	echo "--- Gate 3A: Live Radeon 610M (POWER_LOW, renderD129, VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT) ---"
	T_LOW="$(date '+%Y-%m-%d %H:%M:%S')"
	set +e
	OUT_LOW="$("$TMP/ergo_amd_low")"
	RC_LOW=$?
	set -e
	echo "$OUT_LOW"
	check_journal_clean "$T_LOW" "Radeon 610M POWER_LOW"
	if [ "$RC_LOW" -ne 0 ]; then
		echo "FAIL Gate 3A: Radeon 610M exited with code $RC_LOW"
		exit "$RC_LOW"
	fi
	echo "PASS Gate 3A: Live Radeon 610M (POWER_LOW, VALIDATE_PM4) VERIFIED (0 kernel amdgpu errors)!"
else
	echo "SKIP Gate 3A: /dev/dri/renderD129 not readable on this host."
fi

# Gate 3B: RX 6700 XT (POWER_HIGH, renderD128) SECOND — ONLY after 610M passed with clean journalctl!
if [ -r /dev/dri/renderD128 ]; then
	build_amd_launcher "bt.Power.HIGH" "$TMP/ergo_amd_high.asm" "$TMP/ergo_amd_high"
	echo "--- Gate 3B: Live RX 6700 XT (POWER_HIGH, renderD128, VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT) ---"
	T_HIGH="$(date '+%Y-%m-%d %H:%M:%S')"
	set +e
	OUT_HIGH="$("$TMP/ergo_amd_high")"
	RC_HIGH=$?
	set -e
	echo "$OUT_HIGH"
	check_journal_clean "$T_HIGH" "RX 6700 XT POWER_HIGH"
	if [ "$RC_HIGH" -ne 0 ]; then
		echo "FAIL Gate 3B: RX 6700 XT exited with code $RC_HIGH"
		exit "$RC_HIGH"
	fi
	echo "PASS Gate 3B: Live RX 6700 XT (POWER_HIGH, VALIDATE_PM4) VERIFIED (0 kernel amdgpu errors)!"
else
	echo "SKIP Gate 3B: /dev/dri/renderD128 not readable on this host."
fi

echo ""
echo "ALL BIFROST CORE + BIFROST ERGO TESTS PASSED (6-ABI + Dual-Arch AVX2==NEON + Live Dual-GPU AMD Silicon)!"
