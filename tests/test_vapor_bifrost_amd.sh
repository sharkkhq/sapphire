#!/usr/bin/env bash
# tests/test_vapor_bifrost_amd.sh — Desktop-Safe Dual-GPU Live AMD VAPOR Correctness, Perf-Invariant, Fault-Recovery & Zeller ddmin Suite
# 100% Desktop/Kernel-Safe: ALWAYS opens with DEV_FLAG_VALIDATE_PM4 (0 bad DRM CS ioctls!), runs iGPU (Radeon 610M, POWER_LOW)
# FIRST and ONLY runs dGPU (RX 6700 XT, POWER_HIGH) if iGPU passes 100%; verifies hw_exec_state == 1 (ZERO TDR!) on every tick!
# Drives std/bifrost/drivers/amd.asm + std/gpu/amd/{pm4,pm4_verify,compute,cmd,gfx,cmd_gfx} + amd_drm.asm through:
#   Storm 1: Hostile API / Bounds / Type-Confusion / UAF + DEV_FLAG_VALIDATE_PM4 live rejections (0 bad DRM CS ioctls!)
#   Storm 2: Live 4-in-Flight Pipelined Compute (poll+wait) + 2-Pipeline 32-Draw 3D Hardware Raster Churn + Zero-Leak (res_alive == 0)
#   Storm 3: Real VAPOR Adversarial Fault Storm (3 seeds x 24 ticks: DISABLE, TOXIC, WILL_O_WISP, PERISH_SONG -> Device.lost, RECOVER)
#            with 6 hard invariants per tick (hw_exec_state==1, bit-exact CS+3D hash, ERR_LOST while lost, IB<=8192B, ticks<clock_hz/2, res_alive<=16)
#   Storm 4: VAPOR Zeller ddmin Shrinker Proof (shrinks 11-move storm -> 1-move MOVE_PERISH_SONG minimal reproducer on live AMD silicon!)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
VAPOR_DIR="${VAPOR_DIR:-$ROOT/../vapor}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_vapor_bifrost_amd.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
	echo "SKIP: no /dev/dri/renderD* nodes present."
	exit 0
fi

if [ ! -f "$VAPOR_DIR/vapor/lib.asm" ]; then
	echo "SKIP: $VAPOR_DIR/vapor/lib.asm not found (VAPOR repo not present)."
	exit 0
fi

echo "=== 1. Compiling Pure-Hydro VAPOR Live-AMD Dual-GPU Correctness + Perf-Invariant Harness ==="
cat > "$TMP/bf_amd_vapor.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bf
import "std/bifrost/drivers/transport.asm" as xport
import "std/bifrost/drivers/amd.asm" as drv
import "std/gpu/amd/pm4_verify.hydro" as pm4v

import "vapor/types.asm" as vt
import "vapor/engine.asm" as veng
import "vapor/scenario.asm" as vscn

export const AMD_CAP_ID: u32 = 98
export const INV_HASH_CORRUPT: i32 = 901
export const INV_HW_TDR: i32 = 902
export const INV_UNRECOVERED_LOST: i32 = 903
export const INV_PERF_IB_BLOAT: i32 = 904
export const INV_PERF_GPU_TICKS: i32 = 905
export const INV_LEAK: i32 = 906

export struct AmdVaporShaders
	cs_prog:   bt.Program
	vs_prog:   bt.Program
	fs_prog_a: bt.Program
	fs_prog_b: bt.Program
	tri_verts: *const u8
end

export struct AmdVaporCbs
	apply_move_fn: u64
	step_fn:       u64
	check_inv_fn:  u64
	snap_hash_fn:  u64
	reset_fn:      u64
end

export struct AmdVaporReport
	igpu_ran:   u64
	igpu_trace: u64
	dgpu_ran:   u64
	dgpu_trace: u64
	fail_gpu:   u64
	fail_code:  u64
	fail_aux:   u64
end

export struct AmdVaporCap
	ops:             bt.DriverOps
	dev:             bt.Device
	slab:            bt.Slab
	ibs:             [4]bt.Buffer
	fb_buf:          bt.Buffer
	vb_buf:          bt.Buffer
	ts_buf:          bt.Buffer
	rt_tex:          bt.Texture
	d_tex:           bt.Texture
	cs_pipe:         bt.Handle
	gfx_pipe_a:      bt.Handle
	gfx_pipe_b:      bt.Handle
	arena_ptr:       *u8
	arena_bytes:     u64
	sh:              *const AmdVaporShaders
	clock_hz:        u64
	golden_hash:     u64
	last_hash:       u64
	last_gfx_ib:     u64
	last_gpu_ticks:  u64
	max_gpu_ticks:   u64
	frames_ok:       u64
	frames_err:      u64
	recoveries:      u64
	power_pref:      u32
	hw_ok:           u32
	bug_mode:        u32
	opened:          u32
end

region text

function h_u64(h: *const bt.Handle): u64
	return (h.id as u64) | ((h.gen as u64) << 32)
end

function f32_bits(x: f32): u32
	local tmp: [1]f32
	tmp[0] = x
	local p: *const u32 = &tmp[0] as *const u32
	return p[0]
end

function fnv64_stride4(ptr: *const u8, bytes: u64): u64
	local p64 = ptr as *const u64
	local n = bytes >> 3
	local h: u64 = 0xCBF29CE484222325
	local i: u64 = 0
	while i < n do
		h = (h ^ p64[i]) * 0x100000001B3
		i += 1
	end
	return h
end

function free_amd_resources(c: *AmdVaporCap)
	bf.free_pipeline(&c.dev, h_u64(&c.gfx_pipe_a))
	bf.free_pipeline(&c.dev, h_u64(&c.gfx_pipe_b))
	bf.free_pipeline(&c.dev, h_u64(&c.cs_pipe))
	bf.free_texture(&c.dev, &c.rt_tex)
	bf.free_texture(&c.dev, &c.d_tex)
	bf.free_slab(&c.dev, &c.slab)
end

function close_amd_world(c: *AmdVaporCap)
	if c.opened ~= 0 then
		free_amd_resources(c)
		bf.close(&c.dev)
		c.opened = 0
	end
end

function init_amd_world(c: *AmdVaporCap): i32
	close_amd_world(c)
	drv.get_ops(&c.ops)
	local dd: bt.DeviceDesc = {
		kind      = bt.BACKEND_AMD,
		power     = c.power_pref,
		flags     = bt.DEV_FLAG_VALIDATE_PM4,
		mem       = c.arena_ptr as u64,
		mem_bytes = 65536,
		..0
	}
	local rc = bf.open_ops(&c.dev, &dd, &c.ops)
	if rc ~= bt.OK then return rc end

	local caps: bt.Caps
	rc = bf.caps(&c.dev, &caps)
	if rc ~= bt.OK then bf.close(&c.dev); return rc end
	if caps.clock_hz ~= 0 then
		c.clock_hz = caps.clock_hz
	else
		c.clock_hz = 100000000
	end

	// 2 MiB slab: 4x 64KiB IBs + 256KiB CS FB + 4KiB VB + 4KiB TS
	rc = bf.alloc_slab(&c.dev, 2097152, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &c.slab)
	if rc ~= bt.OK then bf.close(&c.dev); return rc end

	for k in 0 ..< 4 do
		bf.slice_buffer(&c.slab, (k as u64) * 65536, 65536, &c.ibs[k as usize])
	end
	bf.slice_buffer(&c.slab, 262144, 262144, &c.fb_buf)
	bf.slice_buffer(&c.slab, 524288, 4096, &c.vb_buf)
	bf.slice_buffer(&c.slab, 528384, 4096, &c.ts_buf)

	// Upload 3-vertex triangle VB (96 bytes)
	local dst_vb = c.vb_buf.cpu_va as *u8
	for j in 0 ..< 96 do
		dst_vb[j] = c.sh.tri_verts[j]
	end

	// Create 256x256 RGBA8 readback color + SW_64KB_Z D32F depth textures
	local td: bt.TextureDesc = { width = 256, height = 256, format = bt.FMT_RGBA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	rc = bf.new_texture(&c.dev, &td, &c.rt_tex)
	if rc ~= bt.OK then bf.free_slab(&c.dev, &c.slab); bf.close(&c.dev); return rc end
	td.format = bt.FMT_D32F
	td.mem = bt.MEM_GPU
	rc = bf.new_texture(&c.dev, &td, &c.d_tex)
	if rc ~= bt.OK then bf.free_texture(&c.dev, &c.rt_tex); bf.free_slab(&c.dev, &c.slab); bf.close(&c.dev); return rc end

	// Create Compute + 2 distinct 3D GFX pipelines (exercises fast draw & mid-pass switch!)
	local cd: bt.ComputeDesc = { prog = c.sh.cs_prog, ..0 }
	rc = bf.new_compute(&c.dev, &cd, &c.cs_pipe)
	if rc ~= bt.OK then
		bf.free_texture(&c.dev, &c.rt_tex)
		bf.free_texture(&c.dev, &c.d_tex)
		bf.free_slab(&c.dev, &c.slab)
		bf.close(&c.dev)
		return rc
	end

	local gd: bt.GfxDesc = {
		vs          = c.sh.vs_prog,
		fs          = c.sh.fs_prog_a,
		color_count = 1,
		depth_fmt   = bt.FMT_D32F,
		vb_stride   = 32,
		..0
	}
	gd.color_fmt[0] = bt.FMT_RGBA8
	rc = bf.new_gfx(&c.dev, &gd, &c.gfx_pipe_a)
	if rc ~= bt.OK then
		bf.free_pipeline(&c.dev, h_u64(&c.cs_pipe))
		bf.free_texture(&c.dev, &c.rt_tex)
		bf.free_texture(&c.dev, &c.d_tex)
		bf.free_slab(&c.dev, &c.slab)
		bf.close(&c.dev)
		return rc
	end

	gd.fs = c.sh.fs_prog_b
	rc = bf.new_gfx(&c.dev, &gd, &c.gfx_pipe_b)
	if rc ~= bt.OK then
		bf.free_pipeline(&c.dev, h_u64(&c.gfx_pipe_a))
		bf.free_pipeline(&c.dev, h_u64(&c.cs_pipe))
		bf.free_texture(&c.dev, &c.rt_tex)
		bf.free_texture(&c.dev, &c.d_tex)
		bf.free_slab(&c.dev, &c.slab)
		bf.close(&c.dev)
		return rc
	end

	c.opened = 1
	c.hw_ok = 1
	return bt.OK
end

// Executes LIVE AMD Compute (256x256) + 2-Pipeline 32-Draw 3D Hardware Raster in 2 PM4-validated submits
// Records exact IB size + GPU timestamp ticks + combined bit-exact framebuffer hash!
function run_live_frame(c: *AmdVaporCap, out_h: *u64): i32
	local cmd: bt.Cmd
	local fence: bt.Fence
	local rc = bf.begin(&c.dev, &cmd, &c.ibs[0])
	if rc ~= bt.OK then return rc end

	// 1. Timed 256x256 Compute Dispatch (65,536 threads)
	rc = bf.timestamp(&cmd, c.ts_buf.gpu_va, 0)
	if rc ~= bt.OK then return rc end
	local unif_w: u32 = 256
	local disp: bt.Dispatch = {
		pipeline   = c.cs_pipe,
		gx         = 32,
		gy         = 32,
		gz         = 1,
		push_ptr   = (&unif_w) as u64,
		push_bytes = 4,
		..0
	}
	disp.buf_va[0] = c.fb_buf.gpu_va
	rc = bf.dispatch(&cmd, &disp)
	if rc ~= bt.OK then return rc end
	rc = bf.timestamp(&cmd, c.ts_buf.gpu_va + 8, 0)
	if rc ~= bt.OK then return rc end
	bf.finish(&cmd)
	rc = bf.submit(&c.dev, bt.QUEUE_COMPUTE, &cmd, &fence)
	if rc ~= bt.OK then return rc end
	rc = bf.wait(&c.dev, &fence, 0xFFFFFFFFFFFFFFFF)
	if rc ~= bt.OK then return rc end

	// 2. Timed 32-Draw 2-Pipeline 3D Hardware Raster Pass (16x pipe_a + mid-pass switch + 16x pipe_b!)
	rc = bf.begin(&c.dev, &cmd, &c.ibs[1])
	if rc ~= bt.OK then return rc end
	rc = bf.timestamp(&cmd, c.ts_buf.gpu_va + 16, 0)
	if rc ~= bt.OK then return rc end

	local pass: bt.Pass = { color_count = 1, ..0 }
	pass.color[0].tex = c.rt_tex.handle
	pass.color[0].load = bt.LOAD_CLEAR
	pass.depth_tex = c.d_tex.handle
	pass.depth_load = bt.LOAD_CLEAR
	pass.clear_depth = 1.0
	rc = bf.begin_pass(&cmd, &pass)
	if rc ~= bt.OK then return rc end

	local dr: bt.Draw = {
		pipeline  = c.gfx_pipe_a,
		vb_va     = c.vb_buf.gpu_va,
		count     = 3,
		vb_stride = 32,
		..0
	}
	local di: u32 = 0
	while di < 16 do
		rc = bf.draw(&cmd, &dr)
		if rc ~= bt.OK then
			bf.end_pass(&cmd)
			return rc
		end
		di += 1
	end
	// Mid-pass pipeline switch!
	dr.pipeline = c.gfx_pipe_b
	di = 0
	while di < 16 do
		rc = bf.draw(&cmd, &dr)
		if rc ~= bt.OK then
			bf.end_pass(&cmd)
			return rc
		end
		di += 1
	end

	rc = bf.end_pass(&cmd)
	if rc ~= bt.OK then return rc end
	rc = bf.timestamp(&cmd, c.ts_buf.gpu_va + 24, 0)
	if rc ~= bt.OK then return rc end
	bf.finish(&cmd)
	c.last_gfx_ib = cmd.cursor

	rc = bf.submit(&c.dev, bt.QUEUE_GFX, &cmd, &fence)
	if rc ~= bt.OK then return rc end
	rc = bf.wait(&c.dev, &fence, 0xFFFFFFFFFFFFFFFF)
	if rc ~= bt.OK then return rc end

	// Sync readbacks & measure real GPU timestamp ticks
	bf.sync_host(&c.dev, &c.slab, 262144, 262144)
	bf.sync_host(&c.dev, &c.slab, 528384, 64)
	local ts = c.ts_buf.cpu_va as *const u64
	if ts[0] == 0 or ts[1] <= ts[0] or ts[2] == 0 or ts[3] <= ts[2] then return 190 end
	local cs_t = ts[1] - ts[0]
	local gx_t = ts[3] - ts[2]
	local tot_t = cs_t + gx_t
	c.last_gpu_ticks = tot_t
	if tot_t > c.max_gpu_ticks then
		c.max_gpu_ticks = tot_t
	end

	// Hash BOTH 256x256 Compute FB (262 KiB) AND 256x256 3D Hardware Raster RT (262 KiB)
	local h1 = fnv64_stride4(c.fb_buf.cpu_va as *const u8, 262144)
	// LESS preserves the first RGB interpolation at pixel center (128.5, 128.5).
	local pixels = c.rt_tex.cpu_va as *const u32
	if pixels[0] ~= 0 or pixels[128 * 256 + 128] ~= 0xff706f9f then return 191 end
	local h2 = fnv64_stride4(c.rt_tex.cpu_va as *const u8, 262144)
	out_h[0] = h1 ^ (h2 * 0x9E3779B97F4A7C15)
	return bt.OK
end

// Verifies bit-exact live VRS on GFX10.3 across VRS_2X1, VRS_1X2, VRS_2X2, and default (1x1),
// including mid-pass VRS_2X2 -> default (1x1) reset without CLEAR_STATE.
function verify_vrs_rates(c: *AmdVaporCap): i32
	local caps: bt.Caps
	if bf.caps(&c.dev, &caps) ~= bt.OK then return 100 end

	local gd: bt.GfxDesc = {
		vs          = c.sh.vs_prog,
		fs          = c.sh.fs_prog_a,
		color_count = 1,
		depth_fmt   = bt.FMT_NONE,
		vb_stride   = 32,
		..0
	}
	gd.color_fmt[0] = bt.FMT_RGBA8

	// On non-GFX10.3 AMD adapters (CAP_VRS absent), all coarse VRS flags MUST return ERR_UNSUPPORTED.
	if (caps.flags & bt.CAP_VRS) == 0 then
		local dummy: bt.Handle
		gd.flags = bt.GFX_FLAG_VRS_2X1
		if bf.new_gfx(&c.dev, &gd, &dummy) ~= bt.ERR_UNSUPPORTED then return 101 end
		gd.flags = bt.GFX_FLAG_VRS_1X2
		if bf.new_gfx(&c.dev, &gd, &dummy) ~= bt.ERR_UNSUPPORTED then return 102 end
		gd.flags = bt.GFX_FLAG_VRS_2X2
		if bf.new_gfx(&c.dev, &gd, &dummy) ~= bt.ERR_UNSUPPORTED then return 103 end
		return 0
	end

	// Upload 3-vertex full-screen interpolated gradient triangle at vb_buf + 128:
	//   R(sx) = (sx - 0.5) / 255.0 => pixel center (x + 0.5) quantizes to exact R == x
	//   G(sy) = (sy - 0.5) / 255.0 => pixel center (y + 0.5) quantizes to exact G == y
	//   B = 64 / 255.0 (0x40), A = 1.0 (0xff) => non-zero sentinel distinct from clear color 0
	local verts = (c.vb_buf.cpu_va + 128) as *f32
	local c0: f32 = ((0.0 as f32) - (0.5 as f32)) / (255.0 as f32)
	local c1: f32 = (511.5 as f32) / (255.0 as f32)
	local cblue: f32 = (64.0 as f32) / (255.0 as f32)
	verts[0] = (0.0 as f32) - (1.0 as f32); verts[1] = 1.0;  verts[2] = 0.5; verts[3] = 1.0
	verts[4] = c0;                          verts[5] = c0;   verts[6] = cblue; verts[7] = 1.0
	verts[8] = 3.0;                         verts[9] = 1.0;  verts[10] = 0.5; verts[11] = 1.0
	verts[12] = c1;                         verts[13] = c0;  verts[14] = cblue; verts[15] = 1.0
	verts[16] = (0.0 as f32) - (1.0 as f32); verts[17] = (0.0 as f32) - (3.0 as f32); verts[18] = 0.5; verts[19] = 1.0
	verts[20] = c0;                         verts[21] = c1;  verts[22] = cblue; verts[23] = 1.0

	// Create 4 pipelines: default (0), VRS_2X1, VRS_1X2, VRS_2X2
	local pipes: [4]bt.Handle
	local vrs_flags: [4]u32
	vrs_flags[0] = 0
	vrs_flags[1] = bt.GFX_FLAG_VRS_2X1
	vrs_flags[2] = bt.GFX_FLAG_VRS_1X2
	vrs_flags[3] = bt.GFX_FLAG_VRS_2X2

	local created: u32 = 0
	local rc: i32 = 0
	while created < 4 do
		gd.flags = vrs_flags[created as usize]
		// A single implicit target with constant alpha must survive direct and indirect binds.
		local state: bt.GfxBlendDesc = { base = gd, ..0 }
		if created == 2 then
			state.base.topology = bt.GFX_DEPTH_CLAMP
			state.base.color_count = 0
			state.base.flags = gd.flags | bt.GFX_FLAG_SLOT_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
			state.base.blend = sizeof(bt.GfxBlendDesc) as u32
			state.blends[0] = bt.FACTOR_ONE | (bt.FACTOR_CONSTANT_ALPHA << bt.ALPHA_SHIFT)
			state.constants[3] = 0.8
		end
		if bf.new_gfx(&c.dev, &state.base, &pipes[created as usize]) ~= bt.OK then
			rc = 104 + (created as i32)
			break
		end
		created += 1
	end

	local indices = (c.vb_buf.cpu_va + 256) as *u32
	for i in 0 ..< 3 do indices[i] = i as u32 end
	local args = (c.vb_buf.cpu_va + 512) as *bt.IndirectDrawCmd
	args[0] = { index_count = 3, instance_count = 1, ..0 }
	local indirect: bt.IndirectDraw = {
		vb_va = c.vb_buf.gpu_va + 128, vb_stride = 32,
		args_va = c.vb_buf.gpu_va + 512, max_draws = 1,
		ib_va = c.vb_buf.gpu_va + 256, idx_type = bt.IDX_U32, ..0
	}
	local dr: bt.Draw = { vb_va = indirect.vb_va, count = 3, vb_stride = 32, ..0 }
	local pass: bt.Pass = { color_count = 1, ..0 }
	pass.color[0].tex = c.rt_tex.handle
	pass.color[0].load = bt.LOAD_CLEAR
	local px = c.rt_tex.cpu_va as *const u32
	local cmd: bt.Cmd
	local fence: bt.Fence

	// Switch from the opposite rate without CLEAR_STATE, in both draw paths.
	local mode: u32 = 0
	local rebind_bytes: u64 = 0
	while mode < 12 and rc == 0 do
		local rate = mode & 3
		// Outside each clip plane only slot 2 may write, in either bind order.
		if mode >= 8 then
			local z: f32 = 1.5
			if mode < 10 then z = (0.0 as f32) - (0.5 as f32) end
			verts[2] = z; verts[10] = z; verts[18] = z
			rate = 1 + (mode & 1)
		end
		if bf.begin(&c.dev, &cmd, &c.ibs[0]) ~= bt.OK then rc = 108; break end
		if bf.begin_pass(&cmd, &pass) ~= bt.OK then rc = 109; break end
		for step in 0 ..< 2 do
			local slot = rate
			if step == 0 then slot = rate ^ 3 end
			local before = cmd.cursor
			if mode < 4 or mode == 8 or mode == 11 then
				dr.pipeline = pipes[slot as usize]
				if step == 1 and mode == 1 then
					// Leave room for the bind but not the final draw packet.
					local capacity = cmd.ib_cap
					cmd.ib_cap = before + rebind_bytes - 4
					local failed = bf.draw(&cmd, &dr)
					cmd.ib_cap = capacity
					if failed ~= bt.ERR_OVERFLOW or cmd.cursor ~= before then rc = 123; break end
				end
				rc = bf.draw(&cmd, &dr)
				if step == 1 and mode == 0 then rebind_bytes = cmd.cursor - before end
			else
				indirect.pipeline = pipes[slot as usize]
				if step == 1 and mode == 4 then
					indirect.count_va = indirect.args_va + 1
					local failed = bf.draw_indirect(&cmd, &indirect)
					indirect.count_va = 0
					if failed ~= bt.ERR_INVALID or cmd.cursor ~= before then rc = 124; break end
				end
				rc = bf.draw_indirect(&cmd, &indirect)
			end
			if rc ~= bt.OK then rc = 110; break end
		end
		if bf.end_pass(&cmd) ~= bt.OK then rc = 111; break end
		if rc ~= 0 then break end
		if mode == 4 and bf.draw_indirect(&cmd, &indirect) ~= bt.ERR_INVALID then rc = 125; break end
		if bf.finish(&cmd) ~= bt.OK then rc = 112; break end
		if bf.submit(&c.dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then rc = 113; break end
		if bf.wait(&c.dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then rc = 114; break end

		if mode >= 8 then rate = 2 end
		// Coarse centers round to either neighbor. Every pixel in a block must agree.
		local dx = rate & 1
		local dy = rate >> 1
		local y: u32 = 0
		while y < 256 and rc == 0 do
			local x: u32 = 0
			while x < 256 do
				local p = px[(y * 256 + x) as usize]
				local origin = ((y & ~dy) * 256) + (x & ~dx)
				local expected = 0xff400000 | (y << 8) | x
				if rate == 2 then expected = 0xcc400000 | (y << 8) | x end
				if p ~= px[origin as usize] or ((p ^ expected) & ~(dx | (dy << 8))) ~= 0 then
					rc = 115 + (mode as i32)
					break
				end
				x += 1
			end
			y += 1
		end
		mode += 1
	end

	local fi: u32 = 0
	while fi < created do
		bf.free_pipeline(&c.dev, h_u64(&pipes[fi as usize]))
		fi += 1
	end
	return rc
end

// Verifies live RGBA color write masks (NO_RED/GREEN/BLUE/ALPHA/COLOR) against a nonzero clear
// destination (including alpha) and mid-pass NO_COLOR -> full reset without CLEAR_STATE.
function verify_color_mask(c: *AmdVaporCap): i32
	local caps: bt.Caps
	if bf.caps(&c.dev, &caps) ~= bt.OK then return 130 end
	if (caps.flags & bt.CAP_COLOR_MASK) == 0 then return 131 end

	local gd: bt.GfxDesc = {
		vs          = c.sh.vs_prog,
		fs          = c.sh.fs_prog_a,
		color_count = 1,
		depth_fmt   = bt.FMT_NONE,
		vb_stride   = 32,
		..0
	}
	gd.color_fmt[0] = bt.FMT_RGBA8

	local pipes: [6]bt.Handle
	local flags: [6]u32
	flags[0] = 0
	flags[1] = bt.GFX_FLAG_NO_RED
	flags[2] = bt.GFX_FLAG_NO_GREEN
	flags[3] = bt.GFX_FLAG_NO_BLUE
	flags[4] = bt.GFX_FLAG_NO_ALPHA
	flags[5] = bt.GFX_FLAG_NO_COLOR

	local wmasks: [6]u32
	wmasks[0] = 0xffffffff
	wmasks[1] = 0xffffff00
	wmasks[2] = 0xffff00ff
	wmasks[3] = 0xff00ffff
	wmasks[4] = 0x00ffffff
	wmasks[5] = 0x00000000

	local created: u32 = 0
	local rc: i32 = 0
	while created < 6 do
		gd.flags = flags[created as usize]
		if bf.new_gfx(&c.dev, &gd, &pipes[created as usize]) ~= bt.OK then
			rc = 132 + (created as i32)
			break
		end
		created += 1
	end

	local bg: u32 = 0x44332211
	local pass: bt.Pass = { color_count = 1, ..0 }
	pass.color[0].tex = c.rt_tex.handle
	pass.color[0].load = bt.LOAD_CLEAR
	pass.color[0].clear_r = (17.0 as f32) / (255.0 as f32)
	pass.color[0].clear_g = (34.0 as f32) / (255.0 as f32)
	pass.color[0].clear_b = (51.0 as f32) / (255.0 as f32)
	pass.color[0].clear_a = (68.0 as f32) / (255.0 as f32)

	local dr: bt.Draw = { vb_va = c.vb_buf.gpu_va, count = 3, vb_stride = 32, ..0 }
	local px = c.rt_tex.cpu_va as *const u32
	local center: usize = 128 * 256 + 128
	local src: u32 = 0
	local cmd: bt.Cmd
	local fence: bt.Fence

	// Steps 0..5: full, NO_RED, NO_GREEN, NO_BLUE, NO_ALPHA, NO_COLOR; step 6: mid-pass NO_COLOR -> full reset.
	local step: u32 = 0
	while step < 7 and rc == 0 do
		if bf.begin(&c.dev, &cmd, &c.ibs[0]) ~= bt.OK then rc = 138; break end
		if bf.begin_pass(&cmd, &pass) ~= bt.OK then rc = 139; break end
		if step < 6 then
			dr.pipeline = pipes[step as usize]
			if bf.draw(&cmd, &dr) ~= bt.OK then rc = 140 end
		else
			dr.pipeline = pipes[5]
			if bf.draw(&cmd, &dr) ~= bt.OK then
				rc = 140
			else
				dr.pipeline = pipes[0]
				if bf.draw(&cmd, &dr) ~= bt.OK then rc = 140 end
			end
		end
		if bf.end_pass(&cmd) ~= bt.OK then rc = 141; break end
		if rc ~= 0 then break end
		if bf.finish(&cmd) ~= bt.OK then rc = 142; break end
		if bf.submit(&c.dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then rc = 143; break end
		if bf.wait(&c.dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then rc = 144; break end

		if px[0] ~= bg then rc = 145; break end
		local got = px[center]
		if step == 0 then
			src = got
			if ((src ^ bg) & 0x000000ff) == 0 or ((src ^ bg) & 0x0000ff00) == 0 or ((src ^ bg) & 0x00ff0000) == 0 or ((src ^ bg) & 0xff000000) == 0 then
				rc = 146
				break
			end
		else
			local wm: u32 = 0xffffffff
			if step < 6 then wm = wmasks[step as usize] end
			local expected = (src & wm) | (bg & ~wm)
			if got ~= expected then
				rc = 147 + (step as i32)
				break
			end
		end
		step += 1
	end

	local fi: u32 = 0
	while fi < created do
		bf.free_pipeline(&c.dev, h_u64(&pipes[fi as usize]))
		fi += 1
	end
	return rc
end

// ---- Storms 1 & 2: Hostile API + PM4 Verifier Rejection (0 bad DRM CS ioctls!) + 4-In-Flight Compute & 3D Churn ----
function run_hostile_and_churn(c: *AmdVaporCap): i32
	if init_amd_world(c) ~= bt.OK then return 1 end
	if drv.hw_exec_state(&c.dev) ~= 1 then return 2 end

	// Golden reference hash on real AMD silicon (under DEV_FLAG_VALIDATE_PM4)
	local gh: u64 = 0
	if run_live_frame(c, &gh) ~= bt.OK then return 3 end
	// Each Wave32 covers four 8-pixel rows. Odd columns test vote/shuffle; (x & 3) == 1 tests partial wave sums/min/max with inactive boundary lanes 0, 15, 16, 31.
	local pixels = c.fb_buf.cpu_va as *const u32
	for i in 0 ..< 65536 do
		local red = (i as u32) & 255
		local green = (i as u32) >> 8
		local blue = red ^ green
		local packed = (i as u32) | (blue << 16) | 0xff000000
		local signed_sum = (red as i8) as i32 + (green as i8) as i32 + (blue as i8) as i32 - 1
		local weighted = red + 2 * green + 3 * blue + 4 * 255
		local expected = packed + (signed_sum as u32) + weighted
		local lane = ((green & 3) << 3) | (red & 7)
		expected = expected ^ (32 << 24) ^ (lane << 16)
		local wx = red & 248
		local wy = green & 252
		local full_add: u32 = 0
		local full_inc: u32 = 0
		local full_exc: u32 = 0
		local div_add: u32 = 0
		local div_inc: u32 = 0
		local div_exc: u32 = 0
		local full_fadd: f32 = 0.0
		local full_finc: f32 = 0.0
		local full_fexc: f32 = 0.0
		local div_fadd: f32 = 0.0
		local div_finc: f32 = 0.0
		local div_fexc: f32 = 0.0
		local full_umin: u32 = 0xffffffff
		local full_umin_inc: u32 = 0xffffffff
		local full_umin_exc: u32 = 0xffffffff
		local full_umax: u32 = 0
		local full_umax_inc: u32 = 0
		local full_umax_exc: u32 = 0
		local div_umin: u32 = 0xffffffff
		local div_umin_inc: u32 = 0xffffffff
		local div_umin_exc: u32 = 0xffffffff
		local div_umax: u32 = 0
		local div_umax_inc: u32 = 0
		local div_umax_exc: u32 = 0
		// Select one integer or float extremum per wave so sign-bit errors cannot cancel.
		local floating = (green & 8) ~= 0
		local all_nan = (green & 16) ~= 0
		local has_number = false
		local selection = (red >> 3) & 7
		local sparse = (green & 4) ~= 0
		local stop: u32 = 32
		if (selection & 3) == 1 then stop = lane + 1 end
		if (selection & 3) == 2 then stop = lane end
		local smallest: i32 = 0x7fffffff
		local largest: i32 = 0x80000000 as i32
		local lu: u32 = 0
		while lu < 32 do
			local lx = wx | (lu & 7)
			local ly = wy | (lu >> 3)
			local loff: u32 = ((ly << 8) | lx) << 2
			local lv: u32 = 0x7fffffff + loff
			local uv: u32 = (((lu & 3) * 0x38000000) + ((lu & 4) * 0x14000000) + ((lu ^ 9) << 20)) | (loff | 1)
			// Full-wave extrema straddle the row split; the sparse scan must ignore both.
			local sv = uv as i32
			if lu == 9 then sv = -1 end
			if lu == 13 then sv = 0 end
			if lu == 15 then sv = 0x80000000 as i32 end
			if lu == 16 then sv = 0x7fffffff end
			if lu == 17 then sv = 0x80000001 as i32 end
			if lu == 25 then sv = 0x7ffffffe end
			if lu < stop and (not sparse or (lu & 3) == 1) then
				if not floating or (not all_nan and lu > 1) then
					has_number = true
					if sv < smallest then smallest = sv end
					if sv > largest then largest = sv end
				end
			end
			local fv_u: u32 = (lu << 1) + ((((lx ^ ly) >> 3) & 3) << 1)
			local fv: f32 = ((fv_u as f32) - (31.0 as f32)) * (0.125 as f32)
			full_add += lv
			full_fadd += fv
			if uv < full_umin then full_umin = uv end
			if uv > full_umax then full_umax = uv end
			if lu <= lane then
				full_inc += lv
				full_finc += fv
				if uv < full_umin_inc then full_umin_inc = uv end
				if uv > full_umax_inc then full_umax_inc = uv end
			end
			if lu < lane then
				full_exc += lv
				full_fexc += fv
				if uv < full_umin_exc then full_umin_exc = uv end
				if uv > full_umax_exc then full_umax_exc = uv end
			end
			if (lu & 3) == 1 then
				div_add += lv
				div_fadd += fv
				if uv < div_umin then div_umin = uv end
				if uv > div_umax then div_umax = uv end
				if lu <= lane then
					div_inc += lv
					div_finc += fv
					if uv < div_umin_inc then div_umin_inc = uv end
					if uv > div_umax_inc then div_umax_inc = uv end
				end
				if lu < lane then
					div_exc += lv
					div_fexc += fv
					if uv < div_umin_exc then div_umin_exc = uv end
					if uv > div_umax_exc then div_umax_exc = uv end
				end
			end
			lu += 1
		end
		expected = ((expected + full_add) ^ (full_inc * 3)) + (full_exc * 5)
		expected = ((expected ^ f32_bits(full_fadd)) + (f32_bits(full_finc) * 11)) ^ (f32_bits(full_fexc) * 13)
		expected = expected ^ f32_bits(lane as f32)
		expected = ((expected + full_umin) ^ (full_umin_inc * 19)) + (full_umin_exc * 23)
		expected = ((expected ^ full_umax) + (full_umax_inc * 29)) ^ (full_umax_exc * 31)
		if (red & 1) ~= 0 then
			local first = ((red & 248) + 1) | ((green & 252) << 8)
			local peer = (red ^ 6) | ((green ^ 3) << 8)
			expected = expected ^ (8 << 8) ^ (lane >> 2)
			expected = expected ^ 0x88888888 ^ (first << 2) ^ (peer << 2)
		end
		if (red & 3) == 1 then
			expected = ((expected ^ div_add) + (div_inc * 7)) ^ (div_exc * 9)
			expected = ((expected + f32_bits(div_fadd)) ^ (f32_bits(div_finc) * 15)) + (f32_bits(div_fexc) * 17)
			expected = ((expected ^ div_umin) + (div_umin_inc * 37)) ^ (div_umin_exc * 41)
			expected = ((expected + div_umax) ^ (div_umax_inc * 43)) + (div_umax_exc * 47)
		end
		if not sparse or (red & 3) == 1 then
			local extreme = smallest
			if selection >= 4 then extreme = largest end
			local bits = extreme as u32
			if floating then
				// Conversion is monotone: reduce as integers before rounding to f32.
				bits = f32_bits(extreme as f32)
				if not has_number then
					if selection < 4 then bits = 0x7f800000 else bits = 0xff800000 end
				end
			end
			expected = expected ^ bits
		end
		if pixels[i] ~= expected then return 6 end
	end
	c.golden_hash = gh
	if c.last_gfx_ib > 8192 then return 4 end
	if c.last_gpu_ticks >= (c.clock_hz >> 1) then return 5 end

	local vrs_rc = verify_vrs_rates(c)
	if vrs_rc ~= 0 then return vrs_rc end

	local mask_rc = verify_color_mask(c)
	if mask_rc ~= 0 then return mask_rc end

	// ---- Storm 1a: Hostile slab & texture dimension / format rejection (MUST fail pre-ioctl!) ----
	local dsl: bt.Slab
	if bf.alloc_slab(&c.dev, 0, bt.MEM_UPLOAD, &dsl) == bt.OK then return 10 end
	local btd: bt.TextureDesc = { width = 0, height = 64, format = bt.FMT_RGBA8, ..0 }
	local dt: bt.Texture
	if bf.new_texture(&c.dev, &btd, &dt) == bt.OK then return 11 end
	btd.width = 16385
	if bf.new_texture(&c.dev, &btd, &dt) == bt.OK then return 12 end
	btd.width = 64
	btd.depth = 2
	if bf.new_texture(&c.dev, &btd, &dt) ~= bt.ERR_UNSUPPORTED then return 7 end
	btd.depth = 1
	btd.format = 99
	if bf.new_texture(&c.dev, &btd, &dt) == bt.OK then return 13 end

	// Exhaust the axis and border selectors without submitting a descriptor.
	local words: [12]u32
	local table: bt.Buffer = { cpu_va = (&words[0]) as u64, size = 48, ..0 }
	local binding: bt.TexBinding = { tex = (&c.rt_tex) as u64, ..0 }
	local modes: [4]u32
	modes[0] = 0
	modes[1] = 2
	modes[2] = 1
	modes[3] = 6
	for code in 0 ..< 128 do
		for j in 0 ..< 12 do words[j] = 0xDEADBEEF end
		binding.wrap = code as u32
		local vertical = (binding.wrap >> 2) & 7
		local border = binding.wrap >> 5
		local status = bf.write_tex_table(&c.dev, &table, &binding, 1)
		if vertical > 4 or border == 3 then
			if status ~= bt.ERR_INVALID then return 191 end
			for j in 0 ..< 12 do if words[j] ~= 0xDEADBEEF then return 192 end end
		else
			if status ~= bt.OK then return 193 end
			local horizontal = modes[(binding.wrap & 3) as usize]
			local expected_v = horizontal
			if vertical ~= 0 then expected_v = modes[(vertical - 1) as usize] end
			if (words[8] & 63) ~= (horizontal | (expected_v << 3)) or (words[11] >> 30) ~= border then return 194 end
		end
	end

	// A malformed second sampler must not publish a new first descriptor.
	local pair: [2]bt.TexBinding
	pair[0] = { tex = (&c.rt_tex) as u64, ..0 }
	pair[1] = pair[0]
	local destination: [24]u32
	for j in 0 ..< 24 do destination[j] = 0xDEADBEEF end
	table.cpu_va = (&destination[0]) as u64
	table.size = 96
	for code in 0 ..< 6 do
		pair[1].filter = 0
		pair[1].wrap = 0
		if code == 0 then pair[1].filter = 0x0C
		elseif code == 1 then pair[1].filter = 0x50
		elseif code == 2 then pair[1].filter = 0x100
		elseif code == 3 then pair[1].filter = 0x40000000
		elseif code == 4 then pair[1].wrap = 0x100
		else pair[1].wrap = bt.WRAP_LOD_RANGE | (1 << bt.WRAP_MIN_LOD_SHIFT) end
		if bf.write_tex_table(&c.dev, &table, &pair[0], 2) ~= bt.ERR_INVALID then return 195 end
		for j in 0 ..< 24 do if destination[j] ~= 0xDEADBEEF then return 196 end end
	end
	pair[1] = pair[0]
	local overlap: bt.Buffer = { cpu_va = (&pair[1]) as u64, size = 96, ..0 }
	if bf.write_tex_table(&c.dev, &overlap, &pair[0], 2) ~= bt.ERR_INVALID then return 199 end
	local legacy: bt.Device = { kind = bt.BACKEND_AMD, ..0 }
	pair[1].wrap = bt.WRAP_LOD_RANGE
	if bf.write_tex_table(&legacy, &table, &pair[0], 2) ~= bt.ERR_UNSUPPORTED then return 197 end
	for j in 0 ..< 24 do if destination[j] ~= 0xDEADBEEF then return 198 end end

	// ---- Storm 1b: Hostile GfxDesc rejection (NULL code_ptr / zero code_bytes) ----
	local bgd: bt.GfxDesc = { vs = c.sh.vs_prog, fs = c.sh.fs_prog_a, color_count = 1, ..0 }
	local dh: bt.Handle
	bgd.color_fmt[0] = bt.FMT_BC2
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 8 end
	bgd.color_fmt[0] = bt.FMT_RGBA8
	bgd.topology = bt.GFX_WIREFRAME | 4 // line strip
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 189 end
	bgd.topology = bt.GFX_DEPTH_CLAMP | 6
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 185 end
	bgd.topology = 0x80000000
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 186 end
	bgd.topology = 8 << bt.GFX_LINE_WIDTH_SHIFT
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 187 end
	bgd.topology = 0
	bgd.cull = 256
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 188 end
	bgd.cull = 0
	bgd.flags = bt.BLEND_ALPHA << bt.GFX_BLEND1_SHIFT
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 151 end
	bgd.color_count = 2
	bgd.color_fmt[1] = bt.FMT_R32U
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 152 end
	// MIN has zero preset bits but still requires a present, blendable target.
	bgd.flags = 2 << bt.GFX_EQUATION_SHIFT
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 155 end
	bgd.color_count = 1
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 156 end
	bgd.flags = 1 << bt.GFX_EQUATION_SHIFT
	bgd.color_fmt[0] = bt.FMT_R32U
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 157 end
	bgd.color_fmt[0] = bt.FMT_RGBA8
	bgd.flags = 0
	bgd.blend = 4
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 153 end
	bgd.blend = bt.BLEND_PREMUL
	bgd.color_fmt[0] = bt.FMT_R32U
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 154 end
	bgd.color_fmt[0] = bt.FMT_RGBA8
	bgd.blend = 0
	// Custom blend requires nonempty GFX_EQUATION_BITS slot selection, no GFX_BLEND_BITS,
	// valid RGB/alpha halves (factors 0..10, ops 0..4, reserved bits 0), and blendable targets.
	bgd.flags = bt.GFX_FLAG_CUSTOM_BLEND
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 158 end
	bgd.flags = bt.GFX_FLAG_CUSTOM_BLEND | (2 << bt.GFX_EQUATION_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 159 end
	bgd.color_count = 2
	bgd.color_fmt[1] = bt.FMT_RGBA8
	bgd.flags = bt.GFX_FLAG_CUSTOM_BLEND | (1 << bt.GFX_EQUATION_SHIFT) | (bt.BLEND_ALPHA << bt.GFX_BLEND1_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 160 end
	bgd.color_count = 1
	bgd.flags = bt.GFX_FLAG_CUSTOM_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
	bgd.blend = 11
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 161 end
	bgd.blend = 5 << bt.COMBINE_SHIFT
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 162 end
	bgd.blend = 11 << bt.DEST_FACTOR_SHIFT
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 163 end
	bgd.blend = 1 << 13
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 164 end
	bgd.blend = 11 << bt.ALPHA_SHIFT
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 165 end
	bgd.blend = 5 << (bt.ALPHA_SHIFT + bt.COMBINE_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 166 end
	bgd.blend = 11 << (bt.ALPHA_SHIFT + bt.DEST_FACTOR_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 167 end
	bgd.blend = 1 << 29
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 168 end
	bgd.blend = 0
	bgd.color_fmt[0] = bt.FMT_R32U
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 169 end
	bgd.color_count = 2
	bgd.color_fmt[0] = bt.FMT_RGBA8
	bgd.color_fmt[1] = bt.FMT_R32U
	bgd.flags = bt.GFX_FLAG_CUSTOM_BLEND | (2 << bt.GFX_EQUATION_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 170 end
	bgd.flags = bt.GFX_FLAG_CUSTOM_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
	bgd.blend = bt.FACTOR_CONSTANT_COLOR
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 183 end
	// A short descriptor must fail before reading any extended fields.
	bgd.flags = bt.GFX_FLAG_SLOT_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
	bgd.blend = sizeof(bt.GfxDesc) as u32
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 178 end
	local slots: bt.GfxBlendDesc = { base = bgd, ..0 }
	slots.base.blend = sizeof(bt.GfxBlendDesc) as u32
	slots.base.flags = bt.GFX_FLAG_SLOT_BLEND | (3 << bt.GFX_EQUATION_SHIFT)
	if bf.new_gfx(&c.dev, &slots.base, &dh) ~= bt.ERR_UNSUPPORTED then return 184 end
	slots.base.color_fmt[1] = bt.FMT_RGBA8
	slots.blends[0] = bt.FACTOR_CONSTANT_COLOR
	slots.blends[1] = 15 << (bt.ALPHA_SHIFT + bt.DEST_FACTOR_SHIFT)
	if bf.new_gfx(&c.dev, &slots.base, &dh) ~= bt.ERR_INVALID then return 179 end
	slots.blends[1] = 21
	if bf.new_gfx(&c.dev, &slots.base, &dh) ~= bt.ERR_INVALID then return 180 end
	slots.base.flags = bt.GFX_FLAG_SLOT_BLEND | (4 << bt.GFX_EQUATION_SHIFT)
	if bf.new_gfx(&c.dev, &slots.base, &dh) ~= bt.ERR_INVALID then return 181 end
	slots.base.flags = bt.GFX_FLAG_SLOT_BLEND
	if bf.new_gfx(&c.dev, &slots.base, &dh) ~= bt.ERR_INVALID then return 182 end
	// Logic ops require blend 0..15, nonzero color count (including implicit), no custom/secondary/equation bits,
	// and RGBA8/BGRA8/R8 color formats only.
	bgd.color_count = 1
	bgd.color_fmt[1] = bt.FMT_NONE
	bgd.flags = bt.GFX_FLAG_LOGIC
	bgd.blend = 16
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 171 end
	bgd.blend = bt.LOGIC_XOR
	bgd.color_count = 0
	bgd.color_fmt[0] = bt.FMT_NONE
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 172 end
	bgd.color_fmt[0] = bt.FMT_RGBA16F
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 173 end
	bgd.color_count = 1
	bgd.color_fmt[0] = bt.FMT_RGBA8
	bgd.flags = bt.GFX_FLAG_LOGIC | bt.GFX_FLAG_CUSTOM_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 174 end
	bgd.flags = bt.GFX_FLAG_LOGIC | bt.GFX_FLAG_CUSTOM_BLEND
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 175 end
	bgd.flags = bt.GFX_FLAG_LOGIC | (bt.BLEND_ALPHA << bt.GFX_BLEND1_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 176 end
	bgd.flags = bt.GFX_FLAG_LOGIC | (1 << bt.GFX_EQUATION_SHIFT)
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_INVALID then return 177 end
	bgd.flags = bt.GFX_FLAG_LOGIC
	bgd.color_fmt[0] = bt.FMT_RGBA8_SRGB
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 178 end
	bgd.color_fmt[0] = bt.FMT_R32U
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 179 end
	bgd.color_count = 2
	bgd.color_fmt[0] = bt.FMT_RGBA8
	bgd.color_fmt[1] = bt.FMT_RGBA16F
	if bf.new_gfx(&c.dev, &bgd, &dh) ~= bt.ERR_UNSUPPORTED then return 180 end
	bgd.color_count = 1
	bgd.color_fmt[1] = bt.FMT_NONE
	bgd.flags = 0
	bgd.blend = bt.BLEND_OPAQUE
	bgd.vs.code_ptr = 0
	bgd.vs.code_bytes = 0
	if bf.new_gfx(&c.dev, &bgd, &dh) == bt.OK then return 14 end
	bgd.vs = c.sh.vs_prog
	bgd.fs.code_ptr = 0
	bgd.fs.code_bytes = 0
	if bf.new_gfx(&c.dev, &bgd, &dh) == bt.OK then return 15 end

	// ---- Storm 1c: Hostile pass / draw / unclosed-pass finish & submit / compute-vs-gfx type confusion ----
	local cmd: bt.Cmd
	if bf.begin(&c.dev, &cmd, &c.ibs[0]) ~= bt.OK then return 17 end
	local dr: bt.Draw = { pipeline = c.gfx_pipe_a, vb_va = c.vb_buf.gpu_va, count = 3, vb_stride = 32, ..0 }
	if bf.draw(&cmd, &dr) == bt.OK then return 18 end // draw outside pass (RECORDING)!

	local bad_pass: bt.Pass = { ..0 }
	if bf.begin_pass(&cmd, &bad_pass) == bt.OK then return 19 end // 0 color + 0 depth!
	bad_pass.color_count = 5
	if bf.begin_pass(&cmd, &bad_pass) == bt.OK then return 20 end // >4 MRTs!

	bad_pass.color_count = 0
	bad_pass.depth_tex = c.rt_tex.handle
	if bf.begin_pass(&cmd, &bad_pass) ~= bt.ERR_UNSUPPORTED then return 9 end

	local ok_pass: bt.Pass = { color_count = 1, ..0 }
	ok_pass.color[0].tex = c.rt_tex.handle
	if bf.begin_pass(&cmd, &ok_pass) ~= bt.OK then return 21 end
	if bf.begin_pass(&cmd, &ok_pass) == bt.OK then return 22 end // nested pass!
	// Unclosed-pass finish (IN_PASS) & submit MUST fail cleanly pre-ioctl!
	if bf.finish(&cmd) == bt.OK then return 23 end
	local dfence: bt.Fence
	if bf.submit(&c.dev, bt.QUEUE_GFX, &cmd, &dfence) == bt.OK then return 24 end
	// Compute pipeline passed to bf.draw MUST be rejected (AMD_PIPE_GFX type safety!)
	local bad_dr: bt.Draw = { pipeline = c.cs_pipe, vb_va = c.vb_buf.gpu_va, count = 3, vb_stride = 32, ..0 }
	if bf.draw(&cmd, &bad_dr) == bt.OK then return 25 end
	// vb_va == 0 or count == 0 MUST be rejected!
	bad_dr.pipeline = c.gfx_pipe_a
	bad_dr.vb_va = 0
	if bf.draw(&cmd, &bad_dr) == bt.OK then return 26 end
	bad_dr.vb_va = c.vb_buf.gpu_va
	bad_dr.count = 0
	if bf.draw(&cmd, &bad_dr) == bt.OK then return 27 end
	// Empty render pass -> end_pass cleanly!
	if bf.end_pass(&cmd) ~= bt.OK then return 28 end

	// ---- Storm 1d: Stale generational texture handle UAF & double-free torture ----
	local tA: bt.Texture
	local tB: bt.Texture
	local td_ok: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_RGBA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&c.dev, &td_ok, &tA) ~= bt.OK then return 29 end
	local stale_h = tA.handle
	bf.free_texture(&c.dev, &tA)
	if bf.new_texture(&c.dev, &td_ok, &tB) ~= bt.OK then return 30 end
	ok_pass.color[0].tex = stale_h
	if bf.begin_pass(&cmd, &ok_pass) == bt.OK then return 31 end // stale handle rejected!
	local fake_t: bt.Texture = { handle = stale_h, ..0 }
	bf.free_texture(&c.dev, &fake_t) // must NOT free live tB!
	bad_pass.color_count = 1
	bad_pass.color[0].tex = tB.handle
	bad_pass.depth_tex = c.d_tex.handle
	if bf.begin_pass(&cmd, &bad_pass) ~= bt.ERR_INVALID then return 33 end
	bad_pass.depth_tex = { ..0 }
	bad_pass.color_count = 2
	bad_pass.color[1].tex = c.rt_tex.handle
	if bf.begin_pass(&cmd, &bad_pass) ~= bt.ERR_INVALID then return 34 end
	ok_pass.color[0].tex = tB.handle
	if bf.begin_pass(&cmd, &ok_pass) ~= bt.OK then return 32 end
	bf.end_pass(&cmd)
	bf.free_texture(&c.dev, &tB)
	bf.free_texture(&c.dev, &tB) // double-free idempotent!

	// ---- Storm 1e: DEV_FLAG_VALIDATE_PM4 Live Rejections (0 bad DRM CS ioctls!) ----
	local unif_w: u32 = 256
	local disp: bt.Dispatch = {
		pipeline   = c.cs_pipe,
		gx         = 32,
		gy         = 32,
		gz         = 1,
		push_ptr   = (&unif_w) as u64,
		push_bytes = 4,
		..0
	}
	disp.buf_va[0] = c.fb_buf.gpu_va

	// 1e-1: Corrupt ib[0] = 0x3f800000 -> MUST reject with ERR_HAZARD + PM4_ERR_BAD_HEADER!
	if bf.begin(&c.dev, &cmd, &c.ibs[0]) ~= bt.OK then return 80 end
	if bf.dispatch(&cmd, &disp) ~= bt.OK then return 81 end
	bf.finish(&cmd)
	local ib0_32 = c.ibs[0].cpu_va as *u32
	ib0_32[0] = 0x3f800000
	local vrc = bf.submit(&c.dev, bt.QUEUE_COMPUTE, &cmd, &dfence)
	if vrc ~= bt.ERR_HAZARD then return 82 end
	if ((c.dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_BAD_HEADER then return 83 end

	// 1e-2: PKT3_PFP_SYNC_ME (0xc0004200, 0) on QUEUE_COMPUTE -> MUST reject with ERR_HAZARD + PM4_ERR_RING_VIOL!
	ib0_32[0] = 0xc0004200
	ib0_32[1] = 0
	cmd.cursor = 8
	cmd.state = 3
	vrc = bf.submit(&c.dev, bt.QUEUE_COMPUTE, &cmd, &dfence)
	if vrc ~= bt.ERR_HAZARD then return 84 end
	if ((c.dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_RING_VIOL then return 85 end

	// 1e-3: Privileged GRBM_GFX_INDEX (0x30800) UCONFIG write -> MUST reject with ERR_HAZARD + PM4_ERR_BAD_REG!
	if bf.begin(&c.dev, &cmd, &c.ibs[0]) ~= bt.OK then return 86 end
	ib0_32[0] = 0xc0017900 // PKT3_SET_UCONFIG_REG, count=1
	ib0_32[1] = 0x00000200 // (0x30800 - 0x30000) >> 2
	ib0_32[2] = 0xe0000000
	cmd.cursor = 12
	cmd.state = 3
	vrc = bf.submit(&c.dev, bt.QUEUE_GFX, &cmd, &dfence)
	if vrc ~= bt.ERR_HAZARD then return 87 end
	if ((c.dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_BAD_REG then return 88 end

	// 1e-4: Freed-BO UAF -> MUST reject with ERR_HAZARD + PM4_ERR_MMU_BOUNDS + exact bad_va!
	local tmp_slab: bt.Slab
	if bf.alloc_slab(&c.dev, 65536, bt.MEM_UPLOAD | bt.MEM_READBACK, &tmp_slab) ~= bt.OK then return 89 end
	local uaf_va = tmp_slab.gpu_va
	disp.buf_va[0] = uaf_va
	if bf.begin(&c.dev, &cmd, &c.ibs[0]) ~= bt.OK then return 90 end
	if bf.dispatch(&cmd, &disp) ~= bt.OK then return 91 end
	bf.finish(&cmd)
	bf.free_slab(&c.dev, &tmp_slab)
	vrc = bf.submit(&c.dev, bt.QUEUE_COMPUTE, &cmd, &dfence)
	if vrc ~= bt.ERR_HAZARD then return 92 end
	if ((c.dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_MMU_BOUNDS then return 93 end
	if c.dev.aux1 ~= uaf_va then return 94 end
	disp.buf_va[0] = c.fb_buf.gpu_va

	// 1e-5: Atomic submit_batch rejection (IB 0 valid NOP, IB 1 corrupt 0x3f800000 -> whole batch rejected before IB 0!)
	local ok_cmd: bt.Cmd
	local bad_cmd: bt.Cmd
	if bf.begin(&c.dev, &ok_cmd, &c.ibs[0]) ~= bt.OK then return 95 end
	ib0_32[0] = 0xffff1000
	ok_cmd.cursor = 4
	bf.finish(&ok_cmd)
	if bf.begin(&c.dev, &bad_cmd, &c.ibs[1]) ~= bt.OK then return 96 end
	local ib1_32 = c.ibs[1].cpu_va as *u32
	ib1_32[0] = 0x3f800000
	bad_cmd.cursor = 4
	bad_cmd.state = 3
	local cmd_ptrs: [2]u64
	cmd_ptrs[0] = (&ok_cmd) as u64
	cmd_ptrs[1] = (&bad_cmd) as u64
	local sub: bt.Submit = { queue = bt.QUEUE_GFX, cmds = (&cmd_ptrs[0]) as u64, cmd_count = 2, ..0 }
	vrc = bf.submit_batch(&c.dev, &sub, &dfence)
	if vrc ~= bt.ERR_HAZARD then return 97 end
	if ((c.dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_BAD_HEADER then return 98 end

	// Confirm ZERO hardware TDR after all hostile API + PM4 verifier rejection attempts
	if drv.hw_exec_state(&c.dev) ~= 1 then return 33 end

	// ---- Storm 2: 16-iter 4-in-Flight Pipelined Compute (poll+wait) + 8x Live 3D Frame + Texture Churn ----
	local fences: [4]bt.Fence
	local pi: u32 = 0
	while pi < 16 do
		local slot = (pi & 3) as usize
		if pi >= 4 then
			local pr = bf.poll(&c.dev, &fences[slot])
			if pr < 0 then return 34 end
			if pr == 0 then
				if bf.wait(&c.dev, &fences[slot], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 35 end
			end
		end
		if bf.begin(&c.dev, &cmd, &c.ibs[slot]) ~= bt.OK then return 36 end
		if bf.dispatch(&cmd, &disp) ~= bt.OK then return 37 end
		bf.finish(&cmd)
		if bf.submit(&c.dev, bt.QUEUE_COMPUTE, &cmd, &fences[slot]) ~= bt.OK then return 38 end
		pi += 1
	end
	for k in 0 ..< 4 do
		if bf.wait(&c.dev, &fences[k as usize], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 39 end
	end

	// 8x live Compute + 2-pipeline 32-draw 3D frame + texture churn proving bit-exact golden hash & 0 leaks
	local ci: u32 = 0
	while ci < 8 do
		local tmp_t: bt.Texture
		if bf.new_texture(&c.dev, &td_ok, &tmp_t) ~= bt.OK then return 40 end
		local h_now: u64 = 0
		if run_live_frame(c, &h_now) ~= bt.OK then return 41 end
		if h_now ~= gh then return 42 end
		bf.free_texture(&c.dev, &tmp_t)
		ci += 1
	end

	if drv.hw_exec_state(&c.dev) ~= 1 then return 43 end

	// Free all resources and assert ZERO leaks (dev.res_alive == 0) right before bf.close!
	free_amd_resources(c)
	if c.dev.res_alive ~= 0 then
		bf.close(&c.dev)
		c.opened = 0
		return 44
	end
	bf.close(&c.dev)
	c.opened = 0
	return 0
end

// ---- VAPOR Capability Callbacks Driving REAL Live AMD Silicon (/dev/dri/renderD*) ----
export function cap_apply_move(eng_raw: *u8, cap_raw: *u8, mv_raw: *const u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AmdVaporCap
	local mv = mv_raw as *const vt.VaporMove
	local f = drv.faults_ptr(&c.dev)
	if f == 0 as *drv.AmdFaults then return 0 end

	match mv.kind
	when vt.MOVE_DISABLE then
		f.inject_mask = drv.FAULT_SUBMIT
		f.inject_err = bt.ERR_TIMEOUT
	when vt.MOVE_TOXIC then
		f.inject_mask = drv.FAULT_ALLOC | drv.FAULT_TEXTURE | drv.FAULT_GFX
		f.inject_err = bt.ERR_OOM
	when vt.MOVE_WILL_O_WISP then
		f.inject_mask = drv.FAULT_DRAW
		f.inject_err = bt.ERR_TIMEOUT
	when vt.MOVE_PERISH_SONG then
		// Safe software-latched Device.lost on next submit (0 real hardware TDR!)
		f.crash_at_submit = 1
	when vt.MOVE_REFRESH then
		f.inject_mask = 0
		f.inject_err = 0
	when vt.MOVE_HEAL_BELL then
		f.inject_mask = 0
		f.inject_err = 0
		f.crash_at_submit = 0
	when vt.MOVE_RECOVER then
		if c.bug_mode == 0 then
			if drv.recover(&c.dev) == bt.OK then
				c.recoveries += 1
			end
		end
	else
	end
	return 0
end

export function cap_step(eng_raw: *u8, cap_raw: *u8, now_ns: u64): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AmdVaporCap

	// Invariant 1: Verify real hardware AMDGPU context is healthy (qflags == 0 -> hw_exec_state == 1 -> ZERO TDR!)
	if drv.hw_exec_state(&c.dev) ~= 1 then
		c.hw_ok = 0
		return 0
	end

	// Invariant 3: While software Device.lost is latched, mutating ops MUST return ERR_LOST; auto-recover unless bug_mode!
	if c.dev.lost ~= 0 then
		local probe_sl: bt.Slab
		if bf.alloc_slab(&c.dev, 4096, bt.MEM_UPLOAD, &probe_sl) ~= bt.ERR_LOST then
			c.last_hash = 0xBAD00001
			return 0
		end
		local probe_td: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_RGBA8, ..0 }
		local probe_tx: bt.Texture
		if bf.new_texture(&c.dev, &probe_td, &probe_tx) ~= bt.ERR_LOST then
			c.last_hash = 0xBAD00004
			return 0
		end
		if c.bug_mode == 0 then
			if drv.recover(&c.dev) == bt.OK then
				c.recoveries += 1
			end
		end
	end

	// Under MOVE_TOXIC, verify alloc_slab, new_texture & new_gfx fail cleanly with ERR_OOM & 0 leaks!
	local fp = drv.faults_ptr(&c.dev)
	if fp ~= 0 as *drv.AmdFaults and (fp.inject_mask & drv.FAULT_ALLOC) ~= 0 then
		local p_sl: bt.Slab
		if bf.alloc_slab(&c.dev, 4096, bt.MEM_UPLOAD, &p_sl) ~= bt.ERR_OOM then
			c.last_hash = 0xBAD00002
			return 0
		end
		local p_td: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_RGBA8, ..0 }
		local p_tx: bt.Texture
		if bf.new_texture(&c.dev, &p_td, &p_tx) ~= bt.ERR_OOM then
			c.last_hash = 0xBAD00003
			return 0
		end
		local p_gd: bt.GfxDesc = { vs = c.sh.vs_prog, fs = c.sh.fs_prog_a, color_count = 1, vb_stride = 32, ..0 }
		p_gd.color_fmt[0] = bt.FMT_RGBA8
		local p_gh: bt.Handle
		if bf.new_gfx(&c.dev, &p_gd, &p_gh) ~= bt.ERR_OOM then
			c.last_hash = 0xBAD00005
			return 0
		end
	end

	local h: u64 = 0
	local rc = run_live_frame(c, &h)
	if rc == bt.OK then
		c.frames_ok += 1
		c.last_hash = h
	else
		c.frames_err += 1
	end
	return 0
end

export function cap_check_inv(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AmdVaporCap
	// 1. Hardware health (0 real GPU resets!)
	if c.hw_ok == 0 then
		return INV_HW_TDR
	end
	// 3. Unrecovered Device.lost trap (for Storm 4 ddmin shrink proof!)
	if c.bug_mode ~= 0 and c.dev.lost ~= 0 then
		return INV_UNRECOVERED_LOST
	end
	if c.frames_ok > 0 then
		// 2. Bit-exact CS + 3D golden hash
		if c.last_hash ~= c.golden_hash then
			return INV_HASH_CORRUPT
		end
		// 4. GFX IB byte ceiling (<= 8192B for 32-draw pass)
		if c.last_gfx_ib > 8192 then
			return INV_PERF_IB_BLOAT
		end
		// 5. GPU timestamp tick ceiling (< clock_hz / 2, i.e., < 500 ms!)
		if c.last_gpu_ticks >= (c.clock_hz >> 1) then
			return INV_PERF_GPU_TICKS
		end
	end
	// 6. Zero resource leak under TOXIC / WILL_O_WISP
	if c.dev.res_alive > 16 then
		return INV_LEAK
	end
	return 0
end

export function cap_snap_hash(eng_raw: *u8, cap_raw: *u8): u64
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AmdVaporCap
	local h: u64 = 0xCBF29CE484222325
	h = (h ^ c.frames_ok) * 0x100000001B3
	h = (h ^ c.frames_err) * 0x100000001B3
	h = (h ^ c.recoveries) * 0x100000001B3
	h = (h ^ c.last_hash) * 0x100000001B3
	h = (h ^ (c.dev.lost as u64)) * 0x100000001B3
	return h
end

export function cap_reset(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AmdVaporCap
	c.frames_ok = 0
	c.frames_err = 0
	c.recoveries = 0
	c.last_hash = c.golden_hash
	c.hw_ok = 1
	// Fast clean reset via AMDGPU context recreate without tearing down DRM fd / BOs every ddmin probe!
	if c.opened == 0 then
		if init_amd_world(c) ~= bt.OK then return -1 end
	else
		if drv.recover(&c.dev) ~= bt.OK then return -1 end
		local fp = drv.faults_ptr(&c.dev)
		if fp ~= 0 as *drv.AmdFaults then
			fp.recover_count = 0
			fp.faults_hit = 0
		end
	end
	return 0
end

// Runs ALL 4 Storms on one AMD adapter selected by power_pref (POWER_LOW = iGPU, POWER_HIGH = dGPU)
function run_one_gpu(arena: *u8, sh: *const AmdVaporShaders, cbs: *const AmdVaporCbs, power_pref: u32): (i32, u64)
	// Carve VaporEngine + events + caps + AmdVaporCap + 64 KiB Driver Arena out of 256 KiB BSS
	local eng = arena as *veng.VaporEngine
	local ev_buf = (&arena[4096]) as *vt.VaporEvent
	local cap_buf = (&arena[36864]) as *vt.VaporCapability
	local c = (&arena[40960]) as *AmdVaporCap
	c.arena_ptr = &arena[65536]
	c.arena_bytes = 65536
	c.sh = sh
	c.power_pref = power_pref
	c.opened = 0
	c.bug_mode = 0
	c.max_gpu_ticks = 0

	// Storms 1 & 2: Hostile API + PM4 Verifier Rejections + 4-in-Flight Compute + 2-Pipe 32-Draw 3D Churn + Zero-Leak!
	local hrc = run_hostile_and_churn(c)
	if hrc ~= 0 then
		close_amd_world(c)
		return hrc, 0
	end

	// Storm 3: Real VAPOR Adversarial Fault Storm + Performance-Invariant Sweep (3 seeds x 24 ticks)!
	if init_amd_world(c) ~= bt.OK then return 50, 0 end
	if run_live_frame(c, &c.golden_hash) ~= bt.OK then
		close_amd_world(c)
		return 51, 0
	end
	c.last_hash = c.golden_hash

	veng.engine_init(eng, cap_buf, 4, ev_buf, 256)
	veng.engine_set_step_dt(eng, 1000000)

	local vcap: vt.VaporCapability = {
		id            = AMD_CAP_ID,
		kind          = vt.CAP_KIND_CUSTOM,
		user_ctx      = c as u64,
		apply_move_fn = cbs.apply_move_fn,
		step_fn       = cbs.step_fn,
		check_inv_fn  = cbs.check_inv_fn,
		snap_hash_fn  = cbs.snap_hash_fn,
		reset_fn      = cbs.reset_fn,
		..0
	}
	if veng.engine_register_cap(eng, &vcap) ~= 0 then
		close_amd_world(c)
		return 52, 0
	end

	local moves: [11]vt.VaporMove
	for i in 0 ..< 11 do
		moves[i] = { ..0 }
		moves[i].cap_id = AMD_CAP_ID
		moves[i].target_node = vt.NODE_ALL
	end
	moves[0].at_step = 2;  moves[0].kind = vt.MOVE_DISABLE
	moves[1].at_step = 4;  moves[1].kind = vt.MOVE_REFRESH
	moves[2].at_step = 6;  moves[2].kind = vt.MOVE_TOXIC
	moves[3].at_step = 8;  moves[3].kind = vt.MOVE_WILL_O_WISP
	moves[4].at_step = 10; moves[4].kind = vt.MOVE_HEAL_BELL
	moves[5].at_step = 12; moves[5].kind = vt.MOVE_PERISH_SONG
	moves[6].at_step = 14; moves[6].kind = vt.MOVE_DISABLE
	moves[7].at_step = 16; moves[7].kind = vt.MOVE_RECOVER
	moves[8].at_step = 18; moves[8].kind = vt.MOVE_PERISH_SONG
	moves[9].at_step = 20; moves[9].kind = vt.MOVE_WILL_O_WISP
	moves[10].at_step = 22; moves[10].kind = vt.MOVE_HEAL_BELL

	local trace_h: u64 = 0xCBF29CE484222325
	local seed_i: u64 = 0
	while seed_i < 3 do
		local res1: vt.VaporResult
		local rc = veng.engine_run_steps(eng, 0xA0D60001 + seed_i * 0x10001, 24, &moves[0], 11, &res1)
		if rc ~= 0 or res1.passed == 0 then
			close_amd_world(c)
			return 60, res1.fail_inv_code as u64
		end
		if c.frames_ok < 8 then
			close_amd_world(c)
			return 61, c.frames_ok
		end
		if c.frames_err < 3 then
			close_amd_world(c)
			return 62, c.frames_err
		end
		if c.recoveries < 2 then
			close_amd_world(c)
			return 63, c.recoveries
		end
		trace_h = (trace_h ^ res1.trace_hash) * 0x100000001B3
		seed_i += 1
	end

	// Storm 4: Zeller ddmin Shrinker Proof on Live AMD Silicon (shrinks 11-move storm -> 1-move MOVE_PERISH_SONG!)
	c.bug_mode = 1
	local out_moves: [11]vt.VaporMove
	local scratch_moves: [11]vt.VaporMove
	local plan: vscn.VaporShrinkPlan = {
		in_moves      = &moves[0],
		out_moves     = &out_moves[0],
		scratch_moves = &scratch_moves[0],
		in_count      = 11,
		out_count     = 0,
		max_iters     = 64,
		_pad          = 0
	}
	local res2: vt.VaporResult
	local src = vscn.scenario_shrink(eng, 0xA0D60001, 24, &plan, &res2)
	if src ~= 0 then
		close_amd_world(c)
		return 70, src as u64
	end
	if res2.fail_inv_code ~= INV_UNRECOVERED_LOST then
		close_amd_world(c)
		return 71, res2.fail_inv_code as u64
	end
	if plan.out_count ~= 1 then
		close_amd_world(c)
		return 72, plan.out_count as u64
	end
	if out_moves[0].kind ~= vt.MOVE_PERISH_SONG then
		close_amd_world(c)
		return 73, out_moves[0].kind as u64
	end

	// Final real hardware health check (hw_exec_state == 1 -> ZERO TDR!) & clean teardown
	if drv.hw_exec_state(&c.dev) ~= 1 then
		close_amd_world(c)
		return 74, 0
	end
	close_amd_world(c)
	return 0, trace_h
end

// Strict Containment Order:
//   Gate 1: Radeon 610M iGPU (bt.POWER_LOW, non-display GPU) FIRST!
//   Gate 2: RX 6700 XT dGPU (bt.POWER_HIGH, discrete GPU) ONLY if iGPU passes 100%!
// Handles single-GPU systems gracefully (runs whichever AMD adapters exist).
export function run_amd_vapor(arena: *u8, sh: *const AmdVaporShaders, cbs: *const AmdVaporCbs, out: *AmdVaporReport): i32
	out.* = { ..0 }

	local adps: [8]bt.Adapter
	local nadp: u32 = 0
	xport.adapters(&adps[0], 8, bt.POWER_LOW, &nadp)

	local has_igpu: u32 = 0
	local has_dgpu: u32 = 0
	local i: u32 = 0
	while i < nadp do
		if adps[i as usize].kind == bt.BACKEND_AMD then
			if (adps[i as usize].flags & 128) == 0 then
				has_igpu = 1
			else
				has_dgpu = 1
			end
		end
		i += 1
	end

	if has_igpu ~= 0 then
		local rc, th = run_one_gpu(arena, sh, cbs, bt.POWER_LOW)
		if rc ~= 0 then
			out.fail_gpu = 1
			out.fail_code = rc as u64
			out.fail_aux = th
			return rc
		end
		out.igpu_ran = 1
		out.igpu_trace = th
	end

	if has_dgpu ~= 0 then
		local rc, th = run_one_gpu(arena, sh, cbs, bt.POWER_HIGH)
		if rc ~= 0 then
			out.fail_gpu = 2
			out.fail_code = rc as u64
			out.fail_aux = th
			return rc
		end
		out.dgpu_ran = 1
		out.dgpu_trace = th
	end

	return 0
end

end
EOF

"$HYDRO" compile -t portable -I "$ROOT" -I "$VAPOR_DIR" --reproducible "$TMP/bf_amd_vapor.hydro" -o "$TMP/bf_amd_vapor.asm"

cat > "$TMP/bf_amd_vapor_host.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bfcore
import "std/bifrost/drivers/transport.asm" as xport
import "std/bifrost/drivers/amd.asm" as drv
import "vapor/lib.asm" as vlib
import "bf_amd_vapor.asm" as app

shader compute xor_cs, local=(8, 8, 1)
	buffer fb @ 0
	uniform width @ 0
	let gx @ v0, gy @ v1, w @ v2, off @ v3, x @ v4, g8 @ v5, b16 @ v6, px @ v7
	gx  = global_id.x
	gy  = global_id.y
	w   = width
	off = gy * w
	off = off + gx
	off = off << 2
	x   = gx ^ gy
	g8  = gy << 8
	px  = gx | g8
	b16 = x << 16
	px  = px | b16
	px  = px | 0xff000000
	v8 = 0x01010101
	v9 = 0x04030201
	v10 = dot4_i8(px, v8, px)
	px = dot4_u8(px, v9, v10)
	v8 = 0x80000000
	v9 = subgroup_count(v8)
	v8 = subgroup_exclusive_count(v8)
	v9 = v9 << 24
	v8 = v8 << 16
	px = px ^ v9
	px = px ^ v8
	// Full-wave wrapping u32 sums (v12 >= 0x7fffffff in all 32 lanes, live across divergent branches).
	v12 = 0x7fffffff
	v12 = v12 + off
	v8 = subgroup_add(v12)
	v9 = subgroup_inclusive_add(v12)
	v10 = subgroup_exclusive_add(v12)
	v11 = 3
	v9 = v9 * v11
	v11 = 5
	v10 = v10 * v11
	px = px + v8
	px = px ^ v9
	px = px + v10
	// Signed odd eighths keep all sums exact and inactive inputs nonzero.
	v14 = gy & 3
	v14 = v14 << 3
	v8 = gx & 7
	v14 = v14 | v8
	v8 = v14 << 1
	v9 = x >> 3
	v9 = v9 & 3
	v9 = v9 << 1
	v8 = v8 + v9
	v13 = u32_to_f32(v8)
	v9 = 0x41f80000
	v13 = fsub(v13, v9)
	v8 = 0x3e000000
	v13 = fmul(v13, v8)
	v8 = subgroup_fadd(v13)
	v9 = subgroup_inclusive_fadd(v13)
	v10 = subgroup_exclusive_fadd(v13)
	v11 = 11
	v9 = v9 * v11
	v11 = 13
	v10 = v10 * v11
	px = px ^ v8
	px = px + v9
	px = px ^ v10
	// At lane 31, (2^30 + 31) - 2^30 rounds to zero instead of the exclusive prefix 31.
	v8 = 0x3f800000
	v9 = 31
	if u32 v14 == v9 then
		v8 = 0x4e800000
	end
	v8 = subgroup_exclusive_fadd(v8)
	px = px ^ v8
	// High-bit unsigned min/max (v15 spans < 0x80000000 and >= 0x80000000; inactive lanes 0,16 < active min and 15,31 > active max).
	v8 = v14 & 3
	v9 = 0x38000000
	v15 = v8 * v9
	v8 = v14 & 4
	v9 = 0x14000000
	v8 = v8 * v9
	v15 = v15 + v8
	v8 = 9
	v8 = v14 ^ v8
	v8 = v8 << 20
	v15 = v15 + v8
	v8 = off | 1
	v15 = v15 | v8
	v16 = v15
	v8 = subgroup_umin(v15)
	v9 = v15
	v9 = subgroup_inclusive_umin(v9)
	v10 = v15
	v10 = subgroup_exclusive_umin(v10)
	v11 = 19
	v9 = v9 * v11
	v11 = 23
	v10 = v10 * v11
	px = px + v8
	px = px ^ v9
	px = px + v10
	v8 = v15
	v8 = subgroup_umax(v8)
	v9 = subgroup_inclusive_umax(v15)
	v10 = subgroup_exclusive_umax(v15)
	v11 = 29
	v9 = v9 * v11
	v11 = 31
	v10 = v10 * v11
	px = px ^ v8
	px = px + v9
	px = px ^ v10
	v8 = gx & 1
	v9 = 0
	if u32 v8 ~= v9 then
		v10 = gx & 2
		v11 = subgroup_count(v10)
		v11 = v11 << 8
		px = px ^ v11
		v11 = subgroup_exclusive_count(v10)
		px = px ^ v11
		v10 = subgroup_ballot(v10)
		v11 = subgroup_broadcast_first(off)
		px = px ^ v10
		px = px ^ v11
		// Reverse rows and odd columns, retaining high bits to test lane wrapping.
		v10 = gy << 3
		v11 = gx & 7
		v10 = v10 | v11
		v8 = 30
		v10 = v10 ^ v8
		v10 = subgroup_shuffle(off, v10)
		px = px ^ v10
	end
	// Divergent partial wave (lanes 1,5,9,13,17,21,25,29 active; boundary lanes 0,15,16,31 inactive with non-zero v12, v13, v15).
	v8 = gx & 3
	v9 = 1
	if u32 v8 == v9 then
		v8 = subgroup_add(v12)
		v9 = subgroup_inclusive_add(v12)
		v12 = subgroup_exclusive_add(v12)
		v11 = 7
		v9 = v9 * v11
		v11 = 9
		v12 = v12 * v11
		px = px ^ v8
		px = px + v9
		px = px ^ v12
		v8 = subgroup_fadd(v13)
		v9 = subgroup_inclusive_fadd(v13)
		v13 = subgroup_exclusive_fadd(v13)
		v11 = 15
		v9 = v9 * v11
		v11 = 17
		v13 = v13 * v11
		px = px + v8
		px = px ^ v9
		px = px + v13
		v8 = v15
		v8 = subgroup_umin(v8)
		v9 = subgroup_inclusive_umin(v15)
		v10 = subgroup_exclusive_umin(v15)
		v11 = 37
		v9 = v9 * v11
		v11 = 41
		v10 = v10 * v11
		px = px ^ v8
		px = px + v9
		px = px ^ v10
		v8 = subgroup_umax(v15)
		v9 = v15
		v9 = subgroup_inclusive_umax(v9)
		v15 = subgroup_exclusive_umax(v15)
		v11 = 43
		v9 = v9 * v11
		v11 = 47
		v15 = v15 * v11
		px = px + v8
		px = px ^ v9
		px = px + v15
	end
	// Reuse the unsigned inputs, but give the sparse wave distinct extrema.
	v8 = 9
	if u32 v14 == v8 then
		v16 = 0xffffffff
	end
	v8 = 13
	if u32 v14 == v8 then
		v16 = 0
	end
	v8 = 15
	if u32 v14 == v8 then
		v16 = 0x80000000
	end
	v8 = 16
	if u32 v14 == v8 then
		v16 = 0x7fffffff
	end
	v8 = 17
	if u32 v14 == v8 then
		v16 = 0x80000001
	end
	v8 = 25
	if u32 v14 == v8 then
		v16 = 0x7ffffffe
	end
	// Alternate full and sparse waves. Select one result per wave for exact comparison.
	v8 = gy & 4
	v9 = 0
	v10 = 1
	if u32 v8 ~= v9 then
		v10 = gx & 3
	end
	v9 = 1
	if u32 v10 == v9 then
		v8 = gy & 8
		v9 = 0
		if u32 v8 == v9 then
			v8 = subgroup_smin(v16)
			v9 = subgroup_inclusive_smin(v16)
			v10 = subgroup_exclusive_smin(v16)
			v11 = subgroup_smax(v16)
			v12 = subgroup_inclusive_smax(v16)
			v16 = subgroup_exclusive_smax(v16)
		else
			v16 = s32_to_f32(v16)
			v8 = 2
			if u32 v14 < v8 then
				v16 = 0x7fc01234
			end
			v8 = gy & 16
			if u32 v8 ~= v9 then
				v16 = 0x7fc01234
			end
			v8 = subgroup_fmin(v16)
			v9 = subgroup_inclusive_fmin(v16)
			v10 = subgroup_exclusive_fmin(v16)
			v11 = subgroup_fmax(v16)
			v12 = subgroup_inclusive_fmax(v16)
			v16 = subgroup_exclusive_fmax(v16)
		end
		v13 = gx >> 3
		v13 = v13 & 7
		v14 = 1
		if u32 v13 == v14 then
			v8 = v9
		end
		v14 = 2
		if u32 v13 == v14 then
			v8 = v10
		end
		v14 = 3
		if u32 v13 > v14 then
			v8 = v11
		end
		v14 = 5
		if u32 v13 == v14 then
			v8 = v12
		end
		v14 = 6
		if u32 v13 == v14 then
			v8 = v16
		end
		px = px ^ v8
	end
	store32 fb[off], px
	end_shader
end

shader vertex tri_vs
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let cr @ v8, cg @ v9, cb @ v10, ca @ v11
	cr = in_col.x
	cg = in_col.y
	cb = in_col.z
	ca = in_col.w
	ox = in_pos.x
	oy = in_pos.y
	oz = in_pos.z
	ow = in_pos.w
	end_shader
end

shader fragment tri_fs_a
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

shader fragment tri_fs_b
	v0 = bary(2)
	v1 = bary(0)
	v2 = bary(1)
	v3 = bary_last(3)
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

assert bt.GfxFlags.VRS_2X1 == bt.GFX_FLAG_VRS_2X1
assert bt.GfxFlags.VRS_1X2 == bt.GFX_FLAG_VRS_1X2
assert bt.GfxFlags.VRS_2X2 == bt.GFX_FLAG_VRS_2X2
assert bt.CapFlags.COLOR_MASK == bt.CAP_COLOR_MASK
assert bt.CapFlags.CUSTOM_BLEND == bt.CAP_CUSTOM_BLEND
assert bt.CapFlags.LOGIC == bt.CAP_LOGIC
assert bt.GFX_FLAG_CUSTOM_BLEND == (1 << 30)
assert bt.GFX_FLAG_LOGIC == (1 << 31)
assert bt.GfxFlags.NO_RED == bt.GFX_FLAG_NO_RED
assert bt.GfxFlags.NO_GREEN == bt.GFX_FLAG_NO_GREEN
assert bt.GfxFlags.NO_BLUE == bt.GFX_FLAG_NO_BLUE
assert bt.GfxFlags.NO_ALPHA == bt.GFX_FLAG_NO_ALPHA
assert bt.GfxFlags.NO_COLOR == bt.GFX_FLAG_NO_COLOR

print_hex_kv:
	do
		let lbl @ abi.arg0, lsz @ abi.arg1, val @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		let v_s @ abi.s0
		frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
			v_s := val
			a2 := lsz
			a1 := lbl
			a0 = osio.STDOUT_FD
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := v_s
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

print_dec_sp:
	do
		let val @ abi.arg0, sep @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sep_s @ abi.s0
		frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
			sep_s:32 = sep:32
			a2 := val
			addr_stack @a0, frame.buf
			a1 = 32
			invoke fmt.u64_dec
			a2 := r0
			addr_stack @a1, frame.buf
			mem8[a1 + a2] = sep_s:32
			a2 += 1
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let rc @ abi.s0
		frame save abi.lr, abi.s0, locals(sh: app.AmdVaporShaders, cbs: app.AmdVaporCbs, rep: app.AmdVaporReport), align 16
			addr_stack @a0, frame.sh
			movi @a1, app.AmdVaporShaders.SIZE
			invoke smem.zero

			// Populate cs_prog
			addr_stack @a0, frame.sh
			addr.near @t0, k_xor_cs
			mem64[a0 + app.AmdVaporShaders.cs_prog + bt.Program.code_ptr] = t0
			movi @t0, k_xor_cs.SIZE
			mem64[a0 + app.AmdVaporShaders.cs_prog + bt.Program.code_bytes] = t0
			movi @t0, k_xor_cs.INSTRLEN
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.instr_units] = t0:32
			movi @t0, k_xor_cs.FULLREGS
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.full_regs] = t0:32
			movi @t0, k_xor_cs.CONSTVEC4S
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.const_vec4s] = t0:32
			movi @t0, k_xor_cs.BUF_CBASE
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.buf_cbase] = t0:32
			movi @t0, k_xor_cs.USER_CBASE
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.user_cbase] = t0:32
			movi @t0, k_xor_cs.BRANCHSTACK
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.branchstack] = t0:32
			movi @t0, k_xor_cs.LOCAL_X
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.local_x] = t0:32
			movi @t0, k_xor_cs.LOCAL_Y
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.local_y] = t0:32
			movi @t0, k_xor_cs.LOCAL_Z
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.local_z] = t0:32
			movi @t0, k_xor_cs.NUM_BUFS
			mem32[a0 + app.AmdVaporShaders.cs_prog + bt.Program.num_bufs] = t0:32

			// Populate vs_prog
			addr.near @t0, k_tri_vs
			mem64[a0 + app.AmdVaporShaders.vs_prog + bt.Program.code_ptr] = t0
			movi @t0, k_tri_vs.SIZE
			mem64[a0 + app.AmdVaporShaders.vs_prog + bt.Program.code_bytes] = t0
			movi @t0, k_tri_vs.FULLREGS
			mem32[a0 + app.AmdVaporShaders.vs_prog + bt.Program.full_regs] = t0:32
			movi @t0, k_tri_vs.CONSTVEC4S
			mem32[a0 + app.AmdVaporShaders.vs_prog + bt.Program.const_vec4s] = t0:32

			// Populate fs_prog_a
			addr.near @t0, k_tri_fs_a
			mem64[a0 + app.AmdVaporShaders.fs_prog_a + bt.Program.code_ptr] = t0
			movi @t0, k_tri_fs_a.SIZE
			mem64[a0 + app.AmdVaporShaders.fs_prog_a + bt.Program.code_bytes] = t0
			movi @t0, k_tri_fs_a.FULLREGS
			mem32[a0 + app.AmdVaporShaders.fs_prog_a + bt.Program.full_regs] = t0:32

			// Populate fs_prog_b
			addr.near @t0, k_tri_fs_b
			mem64[a0 + app.AmdVaporShaders.fs_prog_b + bt.Program.code_ptr] = t0
			movi @t0, k_tri_fs_b.SIZE
			mem64[a0 + app.AmdVaporShaders.fs_prog_b + bt.Program.code_bytes] = t0
			movi @t0, k_tri_fs_b.FULLREGS
			mem32[a0 + app.AmdVaporShaders.fs_prog_b + bt.Program.full_regs] = t0:32

			addr.near @t0, tri_verts
			mem64[a0 + app.AmdVaporShaders.tri_verts] = t0

			addr_stack @a1, frame.cbs
			addr.near @t0, app.cap_apply_move
			mem64[a1 + app.AmdVaporCbs.apply_move_fn] = t0
			addr.near @t0, app.cap_step
			mem64[a1 + app.AmdVaporCbs.step_fn] = t0
			addr.near @t0, app.cap_check_inv
			mem64[a1 + app.AmdVaporCbs.check_inv_fn] = t0
			addr.near @t0, app.cap_snap_hash
			mem64[a1 + app.AmdVaporCbs.snap_hash_fn] = t0
			addr.near @t0, app.cap_reset
			mem64[a1 + app.AmdVaporCbs.reset_fn] = t0

			addr.near @a0, g_arena
			addr_stack @a1, frame.sh
			addr_stack @a2, frame.cbs
			addr_stack @a3, frame.rep
			invoke app.run_amd_vapor
			rc := r0

			if rc ~= 0 then
				a0 = osio.STDOUT_FD
				addr.near @a1, msg_fail
				a2 = 15
				invoke osio.write_all
				a0 = mem64[stack + frame.rep + app.AmdVaporReport.fail_gpu]
				a1 = 32
				invoke print_dec_sp
				a0 = mem64[stack + frame.rep + app.AmdVaporReport.fail_code]
				a1 = 32
				invoke print_dec_sp
				a0 = mem64[stack + frame.rep + app.AmdVaporReport.fail_aux]
				a1 = 10
				invoke print_dec_sp
				a0 := rc
				invoke osproc.exit
			end

			t0 = mem64[stack + frame.rep + app.AmdVaporReport.igpu_ran]
			if t0 ~= 0 then
				addr.near @a0, msg_igpu
				a1 = 21
				a2 = mem64[stack + frame.rep + app.AmdVaporReport.igpu_trace]
				invoke print_hex_kv
			end

			t0 = mem64[stack + frame.rep + app.AmdVaporReport.dgpu_ran]
			if t0 ~= 0 then
				addr.near @a0, msg_dgpu
				a1 = 21
				a2 = mem64[stack + frame.rep + app.AmdVaporReport.dgpu_trace]
				invoke print_hex_kv
			end

			a0 = mem64[stack + frame.rep + app.AmdVaporReport.igpu_ran]
			t0 = mem64[stack + frame.rep + app.AmdVaporReport.dgpu_ran]
			a0 |= t0
			if a0 == 0 then
				a0 = osio.STDOUT_FD
				addr.near @a1, msg_nogpu
				a2 = 17
				invoke osio.write_all
			end

			a0 = 0
			invoke osproc.exit
		end
	end

emit osproc.text
emit osio.text
emit fmt.text
emit bfcore.text
emit xport.text
emit drv.core
emit vlib.rodata
emit vlib.text
emit app.text

align 256
k_xor_cs:   emit xor_cs as amd_rdna2
align 256
k_tri_vs:   emit tri_vs as amd_rdna2
align 256
k_tri_fs_a: emit tri_fs_a as amd_rdna2
align 256
k_tri_fs_b: emit tri_fs_b as amd_rdna2

align 16
tri_verts:
	dword 0x00000000, 0x3f4ccccd, 0x3f000000, 0x3f800000
	dword 0x3f800000, 0x3e800000, 0x3e800000, 0x3f800000
	dword 0xbf4ccccd, 0xbf4ccccd, 0x3f000000, 0x3f800000
	dword 0x3e800000, 0x3f800000, 0x3e800000, 0x3f800000
	dword 0x3f4ccccd, 0xbf4ccccd, 0x3f000000, 0x3f800000
	dword 0x3e800000, 0x3e800000, 0x3f800000, 0x3f800000

msg_igpu:  byte "VAPOR_AMD_IGPU_TRACE="
msg_dgpu:  byte "VAPOR_AMD_DGPU_TRACE="
msg_nogpu: byte "VAPOR_AMD_NO_GPU", 10
msg_fail:  byte "VAPOR_AMD_FAIL="

text_end:
align 4096
g_arena:
bss_end = g_arena + 262144
EOF

echo "=== 2. Building Bare-Metal Live AMD Dual-GPU VAPOR Harness (sysv_x64 + AMDGPU DRM) ==="
"$SAP" build -I "$VAPOR_DIR" -I "$TMP" --target sysv_x64 "$TMP/bf_amd_vapor_host.asm" -o "$TMP/vapor_amd"
chmod +x "$TMP/vapor_amd"
echo "PASS: compiled live AMD VAPOR ELF64 ($(wc -c < "$TMP/vapor_amd") bytes)!"

if [ "$(uname -m)" != "x86_64" ]; then
	echo "SKIP: non-x86_64 host (Hydro+Sapphire compile passed)."
	exit 0
fi

echo "=== 3. Executing LIVE VAPOR Correctness + Perf-Invariant + Recovery + ddmin on AMD GPUs (iGPU -> dGPU) ==="
T_BEFORE="$(date '+%Y-%m-%d %H:%M:%S')"
OUT1="$("$TMP/vapor_amd")"
echo "  Run 1:"
echo "$OUT1" | sed 's/^/    /'
if echo "$OUT1" | grep -q "^VAPOR_AMD_NO_GPU$"; then
	echo "SKIP: no AMD DRM render adapters present on this host."
	exit 0
fi

OUT2="$("$TMP/vapor_amd")"
echo "  Run 2:"
echo "$OUT2" | sed 's/^/    /'
if [ "$OUT1" != "$OUT2" ]; then
	echo "FAIL: non-deterministic AMD VAPOR trace!"
	exit 1
fi

echo "=== 4. Post-Run Kernel AMDGPU Health Verification ==="
if command -v journalctl >/dev/null 2>&1; then
	KM="$(journalctl -k --since "$T_BEFORE" --no-pager 2>/dev/null | grep -iE "amdgpu.*(error|fault|timeout|reset|illegal)" || true)"
	if [ -n "$KM" ]; then
		echo "FAIL: kernel amdgpu error detected during VAPOR live test!"
		echo "$KM"
		exit 1
	fi
	echo "PASS: 0 kernel amdgpu faults/timeouts/resets detected!"
fi

echo "PASS: Hostile API + PM4 Verifier Rejections (0 bad DRM CS ioctls), 4-in-Flight Compute, 2-Pipe 32-Draw 3D, 3-Seed VAPOR Fault Storm + Recovery (IB<=8192B, ticks<clock_hz/2, 0 TDR, 0 leaks), & Zeller ddmin shrinking ALL PASSED deterministically on LIVE AMD silicon!"
