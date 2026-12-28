#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
JSON_OUT="${1:-/tmp/opencode/bifrost_bench.json}"
export BIFROST_VRS="${BIFROST_VRS:-1x1}"
case "$BIFROST_VRS" in
	1x1) rate=0 ;;
	2x1|1x2|2x2) rate="bt.GfxFlags.VRS_${BIFROST_VRS^^}" ;;
	*) echo 'BIFROST_VRS must be 1x1, 2x1, 1x2 or 2x2' >&2; exit 2 ;;
esac
export BIFROST_COLOR_MASK="${BIFROST_COLOR_MASK:-rgba}"
case "$BIFROST_COLOR_MASK" in
	rgba) disabled=0 ;;
	rgb) disabled=bt.GfxFlags.NO_ALPHA ;;
	r) disabled='bt.GfxFlags.NO_GREEN | bt.GfxFlags.NO_BLUE | bt.GfxFlags.NO_ALPHA' ;;
	none) disabled=bt.GfxFlags.NO_COLOR ;;
	*) echo 'BIFROST_COLOR_MASK must be rgba, rgb, r or none' >&2; exit 2 ;;
esac
mkdir -p "$(dirname "$JSON_OUT")"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bench_bifrost.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/bench_core.hydro" <<'EOF'
module_version 1, 0, 0

import "std/os/time.asm" as ostime
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/amd.asm" as drv
import "std/bifrost/drivers/shader_lower.asm" as shl
import "std/bifrost/scene.hydro" as three

export struct BenchShaders
	xor_cs:   bt.Program
	xor_ir:   bt.Program
	std_vs:   bt.Program
	std_fs:   bt.Program
	bas_vs:   bt.Program
	bas_fs:   bt.Program
	gfx_flags: u32
end

export struct BenchResults
	// Device caps
	dgpu_clock_hz:    u64
	dgpu_vram_mb:     u64
	igpu_clock_hz:    u64
	igpu_vram_mb:     u64
	// 1A. Sync round-trip latency (1-WG compute, 200 iters)
	rt_wall_ns:       u64
	rt_iters:         u64
	// 1B. 1080p Compute GTT Readback: 1-deep sync (100 iters) vs 4-in-flight pipelined (100 iters)
	cs1_wall_ns:      u64
	cs1_gpu_ticks:    u64
	cs4_wall_ns:      u64
	cs4_gpu_ticks:    u64
	// 1D. 1080p Compute Pure VRAM (MEM_GPU): 1-deep sync (100 iters) vs 4-in-flight pipelined (100 iters)
	cs_vram_wall_ns:    u64
	cs_vram_gpu_ticks:  u64
	cs_vram_p4_wall_ns: u64
	cs_vram_p4_ticks:   u64
	cs_iters:         u64
	// 2. Pure CPU raw PM4 recording ceiling (1,000 draws x 50 iters)
	raw_rec_ns:       u64
	raw_ib_bytes:     u64
	raw_draws:        u64
	raw_iters:        u64
	// 3. Scene Graph scaling (2,001 nodes x 100 iters)
	sg_static_ns:     u64
	sg_rot_root_ns:   u64
	sg_deep8_ns:      u64
	sg_nodes:         u64
	sg_iters:         u64
	// 4A. 720p 1,000-Draw PBR Scene (pure GDDR6 VRAM, 1-deep sync, 50 frames)
	gfx720_sync_ns:   u64
	gfx720_rec_ns:    u64
	gfx720_draws:     u64
	gfx720_culled:    u64
	gfx720_frames:    u64
	// 4B. 720p 1,000-Draw PBR Scene (3-in-flight Mailbox Swapchain pipelined, 60 frames)
	gfx720_mb_ns:     u64
	gfx720_mb_frames: u64
	// 4C. 1080p 1,000-Draw PBR Scene (pure GDDR6 VRAM, 3-in-flight pipelined, 60 frames)
	gfx1080_vram_ns:  u64
	gfx1080_frames:   u64
	// 5. Per-ISA ShaderIr lowering (100 iters each)
	low_amd_ns:       u64
	low_intel_ns:     u64
	low_nv_ns:        u64
	low_adreno_ns:    u64
	low_amd_bytes:    u64
	low_intel_bytes:  u64
	low_nv_bytes:     u64
	low_adreno_bytes: u64
	low_iters:        u64
	// 6. Radeon 610M iGPU 1080p Compute GTT Readback + Pure VRAM (50 iters each, own clock_hz)
	igpu_wall_ns:          u64
	igpu_gpu_ticks:        u64
	igpu_vram_wall_ns:     u64
	igpu_vram_gpu_ticks:   u64
	igpu_iters:            u64
	// 6B. Radeon 610M iGPU 3D Lit PBR (720p 1-deep, 720p 3-in-flight Mailbox, 1080p 3-in-flight)
	igpu_gfx720_sync_ns:   u64
	igpu_gfx720_frames:    u64
	igpu_gfx720_mb_ns:     u64
	igpu_gfx720_mb_frames: u64
	igpu_gfx1080_ns:       u64
	igpu_gfx1080_frames:   u64
	// Hardware execution health (drv.hw_exec_state == 1)
	dgpu_hw_exec:          u64
	igpu_hw_exec:          u64
	// Sample buffers for p50/p95/MAD (stored in arena)
	gfx_samples_ptr:  u64
	gfx_samples_cnt:  u64
	cs_samples_ptr:   u64
	cs_samples_cnt:   u64
	err_code:         i32
	_pad0:            u32
end

region text

// ============================================================================
// Bench 1: Sync Round-Trip + 1080p Compute (1-deep vs 4-in-flight Pipelined)
// ============================================================================
function bench_compute(dev: *bt.Device, sh: *const BenchShaders, out: *BenchResults, samples: *u64): i32
	local cs_pipe: bt.Handle
	local cdesc: bt.ComputeDesc = { prog = sh.xor_cs, ..0 }
	if bf.new_compute(dev, &cdesc, &cs_pipe) ~= bt.OK then return 10 end

	// 4 x 64 KiB IB slices (256 KiB) + 8,294,400 B 1080p FB + 4 KiB timestamps -> 9 MiB slab
	local slab: bt.Slab
	if bf.alloc_slab(dev, 9437184, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &slab) ~= bt.OK then
		return 11
	end
	local ibs: [4]bt.Buffer
	for k in 0 ..< 4 do
		bf.slice_buffer(&slab, (k as u64) * 65536, 65536, &ibs[k as usize])
	end
	local fb: bt.Buffer
	local ts: bt.Buffer
	bf.slice_buffer(&slab, 262144, 8294400, &fb)
	bf.slice_buffer(&slab, 8556544, 4096, &ts)

	local unif: [4]u32
	unif[0] = 1920
	local cmd: bt.Cmd
	local fence: bt.Fence

	// 1A. Minimal 1-WG sync round-trip latency (20 warmup + 200 timed)
	local d_tiny: bt.Dispatch = { pipeline = cs_pipe, gx = 1, gy = 1, gz = 1, push_ptr = (&unif[0]) as u64, push_bytes = 4, ..0 }
	d_tiny.buf_va[0] = fb.gpu_va
	for _ in 0 ..< 20 do
		if bf.begin(dev, &cmd, &ibs[0]) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_tiny) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 70 end
		if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end
	local rt0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 200 do
		if bf.begin(dev, &cmd, &ibs[0]) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_tiny) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 70 end
		if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end
	local rt1 = ostime.clock_monotonic_ns()
	out.rt_wall_ns = rt1 - rt0
	out.rt_iters   = 200

	// 1B. Full 1080p Compute (1920x1080 = 2,073,600 threads) — 1-deep sync (10 warmup + 100 timed)
	local d_full: bt.Dispatch = { pipeline = cs_pipe, gx = 240, gy = 135, gz = 1, push_ptr = (&unif[0]) as u64, push_bytes = 4, ..0 }
	d_full.buf_va[0] = fb.gpu_va
	for _ in 0 ..< 10 do
		if bf.begin(dev, &cmd, &ibs[0]) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_full) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 70 end
		if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end

	local tsp = ts.cpu_va as *const u64
	local tot_ticks1: u64 = 0
	local c0 = ostime.clock_monotonic_ns()
	for i in 0 ..< 100 do
		local s0 = ostime.clock_monotonic_ns()
		if bf.begin(dev, &cmd, &ibs[0]) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts.gpu_va, 0) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_full) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts.gpu_va + 8, 0) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 70 end
		if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
		local s1 = ostime.clock_monotonic_ns()
		samples[i as usize] = s1 - s0
		tot_ticks1 = tot_ticks1 + (tsp[1] - tsp[0])
	end
	local c1 = ostime.clock_monotonic_ns()
	out.cs1_wall_ns    = c1 - c0
	out.cs1_gpu_ticks  = tot_ticks1
	out.cs_samples_ptr = samples as u64
	out.cs_samples_cnt = 100
	out.cs_iters       = 100

	// Verify bit-exact 1080p output at (1234, 789)
	local fb32 = fb.cpu_va as *const u32
	local px_got = fb32[789 * 1920 + 1234]
	local px_exp = (1234 as u32) | ((789 as u32) << 8) | (((1234 ^ 789) as u32) << 16) | 0xff000000
	if px_got ~= px_exp then
		bf.free_slab(dev, &slab)
		return 12
	end

	// 1C. Full 1080p Compute — 4-in-flight pipelined ring (100 dispatches, 4 distinct IBs + Fences!)
	local fences: [4]bt.Fence
	local p0 = ostime.clock_monotonic_ns()
	local tot_ticks4: u64 = 0
	for i in 0 ..< 100 do
		local slot = (i & 3) as usize
		if i >= 4 then
			if bf.wait(dev, &fences[slot], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
			local t_off = (slot * 2) as usize
			tot_ticks4 = tot_ticks4 + (tsp[t_off + 1] - tsp[t_off])
		end
		local ts_va = ts.gpu_va + ((slot as u64) * 16)
		if bf.begin(dev, &cmd, &ibs[slot]) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts_va, 0) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_full) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts_va + 8, 0) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fences[slot]) ~= bt.OK then return 70 end
	end
	for slot in 0 ..< 4 do
		if bf.wait(dev, &fences[slot as usize], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
		local t_off = ((slot as usize) * 2)
		tot_ticks4 = tot_ticks4 + (tsp[t_off + 1] - tsp[t_off])
	end
	local p1 = ostime.clock_monotonic_ns()
	out.cs4_wall_ns   = p1 - p0
	out.cs4_gpu_ticks = tot_ticks4

	// 1D & 1E. Full 1080p Compute in Pure GDDR6 VRAM (bt.MEM_GPU, 8 MiB slab)
	local fb_vram_slab: bt.Slab
	if bf.alloc_slab(dev, 8388608, bt.MEM_GPU, &fb_vram_slab) ~= bt.OK then
		bf.free_slab(dev, &slab)
		bf.free_pipeline(dev, (cs_pipe.id as u64) | ((cs_pipe.gen as u64) << 32))
		return 13
	end
	local fb_vram: bt.Buffer
	bf.slice_buffer(&fb_vram_slab, 0, 8294400, &fb_vram)
	local d_vram: bt.Dispatch = { pipeline = cs_pipe, gx = 240, gy = 135, gz = 1, push_ptr = (&unif[0]) as u64, push_bytes = 4, ..0 }
	d_vram.buf_va[0] = fb_vram.gpu_va

	// Warmup 10 dispatches to local GDDR6 VRAM
	for _ in 0 ..< 10 do
		if bf.begin(dev, &cmd, &ibs[0]) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_vram) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 70 end
		if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end

	// 1D. 1-deep sync (100 timed)
	local tot_vticks1: u64 = 0
	local vc0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do
		if bf.begin(dev, &cmd, &ibs[0]) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts.gpu_va, 0) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_vram) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts.gpu_va + 8, 0) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 70 end
		if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
		tot_vticks1 = tot_vticks1 + (tsp[1] - tsp[0])
	end
	local vc1 = ostime.clock_monotonic_ns()
	out.cs_vram_wall_ns   = vc1 - vc0
	out.cs_vram_gpu_ticks = tot_vticks1

	// 1E. 4-in-flight pipelined ring (100 dispatches)
	local vp0 = ostime.clock_monotonic_ns()
	local tot_vticks4: u64 = 0
	for i in 0 ..< 100 do
		local slot = (i & 3) as usize
		if i >= 4 then
			if bf.wait(dev, &fences[slot], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
			local t_off = (slot * 2) as usize
			tot_vticks4 = tot_vticks4 + (tsp[t_off + 1] - tsp[t_off])
		end
		local ts_va = ts.gpu_va + ((slot as u64) * 16)
		if bf.begin(dev, &cmd, &ibs[slot]) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts_va, 0) ~= bt.OK then return 70 end
		if bf.dispatch(&cmd, &d_vram) ~= bt.OK then return 70 end
		if bf.timestamp(&cmd, ts_va + 8, 0) ~= bt.OK then return 70 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fences[slot]) ~= bt.OK then return 70 end
	end
	for slot in 0 ..< 4 do
		if bf.wait(dev, &fences[slot as usize], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
		local t_off = ((slot as usize) * 2)
		tot_vticks4 = tot_vticks4 + (tsp[t_off + 1] - tsp[t_off])
	end
	local vp1 = ostime.clock_monotonic_ns()
	out.cs_vram_p4_wall_ns = vp1 - vp0
	out.cs_vram_p4_ticks   = tot_vticks4

	bf.free_slab(dev, &fb_vram_slab)
	bf.free_slab(dev, &slab)
	bf.free_pipeline(dev, (cs_pipe.id as u64) | ((cs_pipe.gen as u64) << 32))
	return 0
end

// ============================================================================
// Bench 2 & 3 & 4: Raw PM4 Ceiling + Scene Graph Scaling + Live 720p/1080p PBR
// ============================================================================
// Untimed verification only. Opaque PBR fragments must differ from the clear alpha.
function verify_pbr(renderer: *three.Renderer, scene: *three.Scene, cam: *three.Camera, color: *bt.Texture, flags: u32, render_error: i32): i32
	local disabled = flags & bt.GFX_FLAG_NO_COLOR
	local saved_clear = renderer.clear_bgra
	local saved_depth = renderer.depth_tex
	local depth: bt.Texture
	if disabled == bt.GFX_FLAG_NO_COLOR then
		// With no color writes, depth is the independent witness that fragments ran.
		local desc: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_D32F, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
		if bf.new_texture(renderer.dev, &desc, &depth) ~= bt.OK then return render_error end
		renderer.depth_tex = depth.handle
	end
	// Packed clears require bit 31; keep alpha distinct from opaque output.
	local background: u32 = 0x800E121B
	renderer:set_clear_color(background)
	local target = (color.handle.id as u64) | ((color.handle.gen as u64) << 32)
	local fence: bt.Fence
	local rc = renderer:render_to_target(scene, cam, target, &fence)
	renderer:set_clear_color(saved_clear)
	renderer.depth_tex = saved_depth
	if rc ~= bt.OK then
		if disabled == bt.GFX_FLAG_NO_COLOR then bf.free_texture(renderer.dev, &depth) end
		return render_error
	end
	if bf.wait(renderer.dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then
		if disabled == bt.GFX_FLAG_NO_COLOR then bf.free_texture(renderer.dev, &depth) end
		return 70
	end

	local mismatch = render_error + 1
	if disabled == bt.GFX_FLAG_NO_COLOR then
		// Scan interior D32F tiles, excluding the partially padded bottom tile row.
		if depth.cpu_va == 0 then bf.free_texture(renderer.dev, &depth); return mismatch end
		local values = depth.cpu_va as *const f32
		local covered = false
		for i in 0 ..< 1280 * (720 / 128) * 128 do
			local z = values[i as usize]
			if z > 0.0 and z < 1.0 then covered = true; break end
		end
		bf.free_texture(renderer.dev, &depth)
		if not covered then return mismatch end
	end

	// BGRA8 in memory: red occupies bits 16..23, not the low byte.
	if color.cpu_va == 0 then return mismatch end
	local saw_background = false
	local pixels = color.cpu_va as *const u32
	local changed: u32 = 0
	for y in 0 ..< 720 do
		local row = (y as usize) * ((color.pitch >> 2) as usize)
		for x in 0 ..< 1280 do
			local delta = pixels[row + (x as usize)] ^ background
			if delta == 0 then saw_background = true end
			changed = changed | delta
		end
	end
	local unchanged: u32 = 0
	if (changed & 0x00FF0000) == 0 then unchanged = unchanged | bt.GFX_FLAG_NO_RED end
	if (changed & 0x0000FF00) == 0 then unchanged = unchanged | bt.GFX_FLAG_NO_GREEN end
	if (changed & 0x000000FF) == 0 then unchanged = unchanged | bt.GFX_FLAG_NO_BLUE end
	if (changed & 0xFF000000) == 0 then unchanged = unchanged | bt.GFX_FLAG_NO_ALPHA end
	if not saw_background or unchanged ~= disabled then return mismatch end
	return 0
end

function bench_scene_and_gfx(dev: *bt.Device, sh: *const BenchShaders, arena: *u8, out: *BenchResults, samples: *u64): i32
	local std_pipe: bt.Handle
	local gdesc: bt.GfxDesc = {
		vs          = sh.std_vs,
		fs          = sh.std_fs,
		flags       = sh.gfx_flags,
		color_count = 1,
		depth_fmt   = bt.FMT_D32F,
		cull        = bt.CULL_BACK,
		vb_stride   = three.VERTEX_STRIDE,
		..0
	}
	gdesc.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(dev, &gdesc, &std_pipe) ~= bt.OK then return 20 end

	// Pure GDDR6 VRAM render targets (720p color + D32F depth) + 1 readback verification target
	local rt_col: bt.Texture
	local rt_dep: bt.Texture
	local rt_ver: bt.Texture
	local td_col: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_BGRA8, mem = bt.MEM_GPU, ..0 }
	local td_dep: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_D32F,  mem = bt.MEM_GPU, ..0 }
	local td_ver: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(dev, &td_col, &rt_col) ~= bt.OK then return 21 end
	if bf.new_texture(dev, &td_dep, &rt_dep) ~= bt.OK then return 22 end
	if bf.new_texture(dev, &td_ver, &rt_ver) ~= bt.OK then return 23 end

	// 3-slot headless Mailbox Swapchain (exercises Renderer's 3-slot IB/UBO ring slicing!)
	local slots: [3]bt.SwapSlot
	local sc: bt.Swapchain
	local scd: bt.SwapchainDesc = {
		slots_ptr  = (&slots[0]) as u64,
		slot_count = 3,
		width      = 1280,
		height     = 720,
		format     = bt.FMT_BGRA8,
		..0
	}
	if bf.new_swapchain(dev, &sc, &scd) ~= bt.OK then return 24 end

	local renderer: three.Renderer
	local rcfg: three.RendererConfig = {
		standard_pipe  = std_pipe,
		basic_pipe     = std_pipe,
		depth_tex      = rt_dep.handle,
		ib_bytes       = 131072,    // 128 KiB per slot (1,000 draws = ~58 KiB!)
		ubo_bytes      = 524288,    // 512 KiB per slot (2,048 draws/frame)
		geo_slab_bytes = 131072,
		clear_bgra     = 0xFF0E121B,
		flags          = 0
	}
	if renderer:init(dev, &sc, &rcfg) ~= bt.OK then return 25 end

	local geo_box: three.Geometry
	three.box_geometry(&renderer, 0.35, 0.35, 0.35, &geo_box)
	local mat_pbr: three.Material
	three.material_standard(0x3399FF, 0.25, 0.80, &mat_pbr)

	// ---- Bench 2: Pure CPU Raw PM4 Recording Ceiling (1,000 draws x 50 iters) ----
	local mcmd: bt.Cmd
	local mp: bt.Pass = { color_count = 1, depth_tex = rt_dep.handle, depth_load = bt.LOAD_CLEAR, clear_depth = 1.0, ..0 }
	mp.color[0].tex  = rt_col.handle
	mp.color[0].load = bt.LOAD_CLEAR
	local mdr: bt.Draw = { pipeline = std_pipe, vb_va = geo_box.vb_va, ib_va = geo_box.ib_va, idx_type = bt.IDX_U32, count = 36, instances = 1, vb_stride = three.VERTEX_STRIDE, ..0 }
	local rr0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 50 do
		if bf.begin(dev, &mcmd, &renderer.ib_buf) ~= bt.OK then return 70 end
		if bf.begin_pass(&mcmd, &mp) ~= bt.OK then return 70 end
		for di in 0 ..< 1000 do
			local uva = renderer.ubo_slab.gpu_va + ((di as u64) << 8)
			if bf.constants(&mcmd, 3, uva as *const u8, 256) ~= bt.OK then return 70 end
			if bf.draw(&mcmd, &mdr) ~= bt.OK then return 70 end
		end
		if bf.end_pass(&mcmd) ~= bt.OK then return 70 end
		if bf.finish(&mcmd) ~= bt.OK then return 70 end
	end
	local rr1 = ostime.clock_monotonic_ns()
	out.raw_rec_ns   = rr1 - rr0
	out.raw_ib_bytes = mcmd.cursor
	out.raw_draws    = 1000
	out.raw_iters    = 50

	// ---- Bench 3: Three.js Scene Graph Scaling (2,001 nodes) ----
	local nodes_p  = (&arena[131072]) as *three.SceneNode
	local lights_p = (&arena[2097152]) as *three.Light
	local scene: three.Scene
	scene:init(nodes_p, 2048, lights_p, 8)
	scene:add_directional_light(-0.6, -1.0, -0.7, 0xFFF5E8, 2.5)
	scene:add_point_light(0.0, 4.0, 2.0, 0xFF8844, 5.0)

	local root_h = scene:add_group()
	for r in 0 ..< 25 do
		for c in 0 ..< 40 do
			local mh = scene:add_mesh(&geo_box, &mat_pbr)
			scene:set_parent(mh, root_h)
			local px = ((c as f32) - 19.5) * 0.55
			local py = ((r as f32) - 12.0) * 0.55
			scene:set_position(mh, px, py, -4.0)
		end
	end
	for k in 0 ..< 1000 do
		local ch = scene:add_mesh(&geo_box, &mat_pbr)
		scene:set_position(ch, (k as f32) * 0.1, 0.0, 80.0)
	end

	// Prime initial dirty matrices once, then measure static fast-path vs rotating root!
	scene:update_world_matrices()
	local st0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do
		scene:update_world_matrices()
	end
	local st1 = ostime.clock_monotonic_ns()
	out.sg_static_ns = st1 - st0

	local sr0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do
		scene:rotate_y(root_h, 0.001)
		scene:update_world_matrices()
	end
	local sr1 = ostime.clock_monotonic_ns()
	out.sg_rot_root_ns = sr1 - sr0
	out.sg_nodes       = 2001
	out.sg_iters       = 100
	scene:set_rotation(root_h, 0.0, 0.0, 0.0)

	// Deep depth-8 hierarchy (250 chains x depth 8 = 2,000 nodes) in separate scratch area
	local dnodes_p = (&arena[2228224]) as *three.SceneNode
	local dscene: three.Scene
	dscene:init(dnodes_p, 2048, lights_p, 8)
	local deep_root: u64 = 0
	for ch_i in 0 ..< 250 do
		local prev: u64 = 0
		for d in 0 ..< 8 do
			local nh = dscene:add_group()
			dscene:set_position(nh, 0.1, 0.0, 0.0)
			if prev ~= 0 then dscene:set_parent(nh, prev) end
			if d == 0 and ch_i == 0 then deep_root = nh end
			prev = nh
		end
	end
	dscene:update_world_matrices()
	local sd0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do
		dscene:rotate_y(deep_root, 0.002)
		dscene:update_world_matrices()
	end
	local sd1 = ostime.clock_monotonic_ns()
	out.sg_deep8_ns = sd1 - sd0

	// ---- Bench 4A: Live 720p 1,000-Draw PBR Scene (Pure GDDR6 VRAM, 1-deep sync) ----
	local cam: three.Camera
	cam:perspective(55.0, 1.7777778, 0.1, 100.0)
	cam:set_position(0.0, 0.0, 14.0)
	cam:look_at(0.0, 0.0, -4.0)

	local ctex_h = (rt_col.handle.id as u64) | ((rt_col.handle.gen as u64) << 32)
	for _ in 0 ..< 10 do
		local wf: bt.Fence
		local wrc = renderer:render_to_target(&scene, &cam, ctex_h, &wf)
		if wrc ~= bt.OK then return 100 - wrc end
		if bf.wait(dev, &wf, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end

	local tot_rec: u64 = 0
	local g0 = ostime.clock_monotonic_ns()
	for i in 0 ..< 50 do
		local f: bt.Fence
		local f0 = ostime.clock_monotonic_ns()
		local grc = renderer:render_to_target(&scene, &cam, ctex_h, &f)
		local f_rec = ostime.clock_monotonic_ns()
		if grc ~= bt.OK then return 120 - grc end
		if bf.wait(dev, &f, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
		local f1 = ostime.clock_monotonic_ns()
		tot_rec = tot_rec + (f_rec - f0)
		samples[i as usize] = f1 - f0
	end
	local g1 = ostime.clock_monotonic_ns()
	out.gfx720_sync_ns  = g1 - g0
	out.gfx720_rec_ns   = tot_rec
	out.gfx720_draws    = renderer.last_draws as u64
	out.gfx720_culled   = renderer.last_culled as u64
	out.gfx720_frames   = 50
	out.gfx_samples_ptr = samples as u64
	out.gfx_samples_cnt = 50

	local verification = verify_pbr(&renderer, &scene, &cam, &rt_ver, sh.gfx_flags, 26)
	if verification ~= 0 then return verification end

	// ---- Bench 4B: 720p 1,000-Draw PBR Scene (3-in-flight Mailbox Swapchain Pipelined!) ----
	for _ in 0 ..< 10 do
		local mrc = renderer:render(&scene, &cam)
		if mrc ~= bt.OK then return 140 - mrc end
	end
	if bf.drain(&sc) ~= bt.OK then return 70 end
	local mb0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 60 do
		local mrc = renderer:render(&scene, &cam)
		if mrc ~= bt.OK then return 160 - mrc end
	end
	if bf.drain(&sc) ~= bt.OK then return 70 end
	local mb1 = ostime.clock_monotonic_ns()
	out.gfx720_mb_ns     = mb1 - mb0
	out.gfx720_mb_frames = 60

	// ---- Bench 4C: 1080p (1920x1080) Pure GDDR6 VRAM 1,000-Draw PBR (3-in-flight Pipelined!) ----
	local rt1080_c: bt.Texture
	local rt1080_d: bt.Texture
	local td1080_c: bt.TextureDesc = { width = 1920, height = 1080, format = bt.FMT_BGRA8, mem = bt.MEM_GPU, ..0 }
	local td1080_d: bt.TextureDesc = { width = 1920, height = 1080, format = bt.FMT_D32F,  mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(dev, &td1080_c, &rt1080_c) ~= bt.OK then return 28 end
	if bf.new_texture(dev, &td1080_d, &rt1080_d) ~= bt.OK then return 29 end
	renderer:set_depth_texture((rt1080_d.handle.id as u64) | ((rt1080_d.handle.gen as u64) << 32))
	local c1080_h = (rt1080_c.handle.id as u64) | ((rt1080_c.handle.gen as u64) << 32)
	local pfences: [3]bt.Fence
	for i in 0 ..< 6 do
		local sl = (i % 3) as usize
		if i >= 3 then if bf.wait(dev, &pfences[sl], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end
		if renderer:render_to_target(&scene, &cam, c1080_h, &pfences[sl]) ~= bt.OK then return 30 end
	end
	for sl in 0 ..< 3 do if bf.wait(dev, &pfences[sl as usize], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end

	local f1080_0 = ostime.clock_monotonic_ns()
	for i in 0 ..< 60 do
		local sl = (i % 3) as usize
		if i >= 3 then if bf.wait(dev, &pfences[sl], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end
		if renderer:render_to_target(&scene, &cam, c1080_h, &pfences[sl]) ~= bt.OK then return 31 end
	end
	for sl in 0 ..< 3 do if bf.wait(dev, &pfences[sl as usize], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end
	local f1080_1 = ostime.clock_monotonic_ns()
	out.gfx1080_vram_ns = f1080_1 - f1080_0
	out.gfx1080_frames  = 60

	renderer:destroy()
	bf.free_swapchain(&sc)
	bf.free_texture(dev, &rt1080_c)
	bf.free_texture(dev, &rt1080_d)
	bf.free_texture(dev, &rt_col)
	bf.free_texture(dev, &rt_dep)
	bf.free_texture(dev, &rt_ver)
	bf.free_pipeline(dev, (std_pipe.id as u64) | ((std_pipe.gen as u64) << 32))
	return 0
end

// ============================================================================
// Bench 5: Per-ISA On-Device Portable ShaderIr Lowering (4 ISAs x 100 iters)
// ============================================================================
function bench_shader_lower(sh: *const BenchShaders, scratch: u64, out: *BenchResults): i32
	local out_p: bt.Program
	local rdesc: shl.ResolveDesc = {
		prog         = (&sh.xor_ir) as u64,
		scratch_code = scratch,
		scratch_cap  = 8192,
		target_kind  = bt.BACKEND_AMD,
		..0
	}
	// Warmup I-cache / D-cache
	for _ in 0 ..< 10 do
		rdesc.target_kind = bt.BACKEND_AMD;    if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end
		rdesc.target_kind = bt.BACKEND_INTEL;  if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end
		rdesc.target_kind = bt.BACKEND_NVIDIA; if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end
		rdesc.target_kind = bt.BACKEND_ADRENO; if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end
	end

	rdesc.target_kind = bt.BACKEND_AMD
	local t0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end end
	out.low_amd_ns    = ostime.clock_monotonic_ns() - t0
	out.low_amd_bytes = out_p.code_bytes

	rdesc.target_kind = bt.BACKEND_INTEL
	t0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end end
	out.low_intel_ns    = ostime.clock_monotonic_ns() - t0
	out.low_intel_bytes = out_p.code_bytes

	rdesc.target_kind = bt.BACKEND_NVIDIA
	t0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end end
	out.low_nv_ns    = ostime.clock_monotonic_ns() - t0
	out.low_nv_bytes = out_p.code_bytes

	rdesc.target_kind = bt.BACKEND_ADRENO
	t0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 100 do if shl.resolve_program(&rdesc, &out_p) ~= bt.OK then return 71 end end
	out.low_adreno_ns    = ostime.clock_monotonic_ns() - t0
	out.low_adreno_bytes = out_p.code_bytes
	out.low_iters        = 100
	return 0
end

// ============================================================================
// Bench 6B: Secondary GPU (Radeon 610M Power.LOW) 720p & 1080p 1,000-Draw PBR
// ============================================================================
function bench_igpu_gfx(dev: *bt.Device, sh: *const BenchShaders, arena: *u8, out: *BenchResults): i32
	local std_pipe: bt.Handle
	local gdesc: bt.GfxDesc = {
		vs          = sh.std_vs,
		fs          = sh.std_fs,
		flags       = sh.gfx_flags,
		color_count = 1,
		depth_fmt   = bt.FMT_D32F,
		cull        = bt.CULL_BACK,
		vb_stride   = three.VERTEX_STRIDE,
		..0
	}
	gdesc.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(dev, &gdesc, &std_pipe) ~= bt.OK then return 50 end

	local rt_col: bt.Texture
	local rt_dep: bt.Texture
	local rt_ver: bt.Texture
	local td_col: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_BGRA8, mem = bt.MEM_GPU, ..0 }
	local td_dep: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_D32F,  mem = bt.MEM_GPU, ..0 }
	local td_ver: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(dev, &td_col, &rt_col) ~= bt.OK then return 51 end
	if bf.new_texture(dev, &td_dep, &rt_dep) ~= bt.OK then return 52 end
	if bf.new_texture(dev, &td_ver, &rt_ver) ~= bt.OK then return 53 end

	local slots: [3]bt.SwapSlot
	local sc: bt.Swapchain
	local scd: bt.SwapchainDesc = {
		slots_ptr  = (&slots[0]) as u64,
		slot_count = 3,
		width      = 1280,
		height     = 720,
		format     = bt.FMT_BGRA8,
		..0
	}
	if bf.new_swapchain(dev, &sc, &scd) ~= bt.OK then return 54 end

	local renderer: three.Renderer
	local rcfg: three.RendererConfig = {
		standard_pipe  = std_pipe,
		basic_pipe     = std_pipe,
		depth_tex      = rt_dep.handle,
		ib_bytes       = 131072,
		ubo_bytes      = 524288,
		geo_slab_bytes = 131072,
		clear_bgra     = 0xFF0E121B,
		flags          = 0
	}
	if renderer:init(dev, &sc, &rcfg) ~= bt.OK then return 55 end

	local geo_box: three.Geometry
	three.box_geometry(&renderer, 0.35, 0.35, 0.35, &geo_box)
	local mat_pbr: three.Material
	three.material_standard(0x3399FF, 0.25, 0.80, &mat_pbr)

	local nodes_p  = (&arena[131072]) as *three.SceneNode
	local lights_p = (&arena[2097152]) as *three.Light
	local scene: three.Scene
	scene:init(nodes_p, 2048, lights_p, 8)
	scene:add_directional_light(-0.6, -1.0, -0.7, 0xFFF5E8, 2.5)
	scene:add_point_light(0.0, 4.0, 2.0, 0xFF8844, 5.0)

	local root_h = scene:add_group()
	for r in 0 ..< 25 do
		for c in 0 ..< 40 do
			local mh = scene:add_mesh(&geo_box, &mat_pbr)
			scene:set_parent(mh, root_h)
			local px = ((c as f32) - 19.5) * 0.55
			local py = ((r as f32) - 12.0) * 0.55
			scene:set_position(mh, px, py, -4.0)
		end
	end
	for k in 0 ..< 1000 do
		local ch = scene:add_mesh(&geo_box, &mat_pbr)
		scene:set_position(ch, (k as f32) * 0.1, 0.0, 80.0)
	end
	scene:update_world_matrices()

	local cam: three.Camera
	cam:perspective(55.0, 1.7777778, 0.1, 100.0)
	cam:set_position(0.0, 0.0, 14.0)
	cam:look_at(0.0, 0.0, -4.0)

	// 6B-1: 720p 1,000-Draw PBR (1-deep sync: 5 warmup + 20 timed)
	local ctex_h = (rt_col.handle.id as u64) | ((rt_col.handle.gen as u64) << 32)
	for _ in 0 ..< 5 do
		local wf: bt.Fence
		if renderer:render_to_target(&scene, &cam, ctex_h, &wf) ~= bt.OK then return 56 end
		if bf.wait(dev, &wf, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end
	local g0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 20 do
		local f: bt.Fence
		if renderer:render_to_target(&scene, &cam, ctex_h, &f) ~= bt.OK then return 57 end
		if bf.wait(dev, &f, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end
	out.igpu_gfx720_sync_ns = ostime.clock_monotonic_ns() - g0
	out.igpu_gfx720_frames  = 20

	local verification = verify_pbr(&renderer, &scene, &cam, &rt_ver, sh.gfx_flags, 58)
	if verification ~= 0 then return verification end

	// 6B-2: 720p 1,000-Draw PBR (3-in-flight Mailbox Swapchain: 6 warmup + 30 timed)
	for _ in 0 ..< 6 do
		if renderer:render(&scene, &cam) ~= bt.OK then return 60 end
	end
	if bf.drain(&sc) ~= bt.OK then return 70 end
	local mb0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 30 do
		if renderer:render(&scene, &cam) ~= bt.OK then return 61 end
	end
	if bf.drain(&sc) ~= bt.OK then return 70 end
	out.igpu_gfx720_mb_ns     = ostime.clock_monotonic_ns() - mb0
	out.igpu_gfx720_mb_frames = 30

	// 6B-3: 1080p 1,000-Draw PBR (3-in-flight pipelined: 6 warmup + 30 timed)
	local rt1080_c: bt.Texture
	local rt1080_d: bt.Texture
	local td1080_c: bt.TextureDesc = { width = 1920, height = 1080, format = bt.FMT_BGRA8, mem = bt.MEM_GPU, ..0 }
	local td1080_d: bt.TextureDesc = { width = 1920, height = 1080, format = bt.FMT_D32F,  mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(dev, &td1080_c, &rt1080_c) ~= bt.OK then return 62 end
	if bf.new_texture(dev, &td1080_d, &rt1080_d) ~= bt.OK then return 63 end
	renderer:set_depth_texture((rt1080_d.handle.id as u64) | ((rt1080_d.handle.gen as u64) << 32))
	local c1080_h = (rt1080_c.handle.id as u64) | ((rt1080_c.handle.gen as u64) << 32)
	local pfences: [3]bt.Fence
	for i in 0 ..< 6 do
		local sl = (i % 3) as usize
		if i >= 3 then if bf.wait(dev, &pfences[sl], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end
		if renderer:render_to_target(&scene, &cam, c1080_h, &pfences[sl]) ~= bt.OK then return 64 end
	end
	for sl in 0 ..< 3 do if bf.wait(dev, &pfences[sl as usize], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end

	local f1080_0 = ostime.clock_monotonic_ns()
	for i in 0 ..< 30 do
		local sl = (i % 3) as usize
		if i >= 3 then if bf.wait(dev, &pfences[sl], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end
		if renderer:render_to_target(&scene, &cam, c1080_h, &pfences[sl]) ~= bt.OK then return 65 end
	end
	for sl in 0 ..< 3 do if bf.wait(dev, &pfences[sl as usize], 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end end
	out.igpu_gfx1080_ns     = ostime.clock_monotonic_ns() - f1080_0
	out.igpu_gfx1080_frames = 30

	renderer:destroy()
	bf.free_swapchain(&sc)
	bf.free_texture(dev, &rt1080_c)
	bf.free_texture(dev, &rt1080_d)
	bf.free_texture(dev, &rt_col)
	bf.free_texture(dev, &rt_dep)
	bf.free_texture(dev, &rt_ver)
	bf.free_pipeline(dev, (std_pipe.id as u64) | ((std_pipe.gen as u64) << 32))
	return 0
end

// ============================================================================
// Bench 6: Secondary GPU (Radeon 610M Power.LOW) 1080p Compute + 3D Lit PBR
// ============================================================================
function bench_igpu(sh: *const BenchShaders, arena: *u8, out: *BenchResults): i32
	local adps_lo: [8]bt.Adapter
	local nlo: u32 = 0
	bfa.adapters(&adps_lo[0], 8, bt.POWER_LOW, &nlo)
	if nlo == 0 or adps_lo[0].kind ~= bt.BACKEND_AMD then return 0 end

	local amd_cnt: u32 = 0
	for i in 0 ..< (nlo as usize) do
		if adps_lo[i].kind == bt.BACKEND_AMD then
			amd_cnt = amd_cnt + 1
		end
	end
	local adps_hi: [8]bt.Adapter
	local nhi: u32 = 0
	bfa.adapters(&adps_hi[0], 8, bt.POWER_HIGH, &nhi)
	if amd_cnt < 2 then return 0 end
	if nhi > 0 and adps_hi[0].kind == bt.BACKEND_AMD and adps_lo[0].node_index == adps_hi[0].node_index then
		return 0
	end

	local dev2: bt.Device
	local dd2: bt.DeviceDesc = {
		kind          = bt.BACKEND_AUTO,
		power         = bt.POWER_LOW,
		mem           = arena as u64,
		mem_bytes     = 65536,
		max_buffers   = 32,
		max_textures  = 32,
		max_pipelines = 16,
		max_slabs     = 32,
		..0
	}
	if bfa.open(&dev2, &dd2) ~= bt.OK then return 42 end
	local cap2: bt.Caps
	if bf.caps(&dev2, &cap2) ~= bt.OK then bf.close(&dev2); return 42 end
	if (sh.gfx_flags & bt.GFX_FLAG_VRS_2X2) ~= 0 and (cap2.flags & bt.CAP_VRS) == 0 then bf.close(&dev2); return 72 end
	if (sh.gfx_flags & bt.GFX_FLAG_NO_COLOR) ~= 0 and (cap2.flags & bt.CAP_COLOR_MASK) == 0 then bf.close(&dev2); return 73 end
	out.igpu_clock_hz = cap2.clock_hz
	out.igpu_vram_mb  = cap2.vram_bytes >> 20

	local p2: bt.Handle
	local cdesc: bt.ComputeDesc = { prog = sh.xor_cs, ..0 }
	if bf.new_compute(&dev2, &cdesc, &p2) ~= bt.OK then bf.close(&dev2); return 43 end
	local s2: bt.Slab
	if bf.alloc_slab(&dev2, 9437184, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &s2) ~= bt.OK then
		bf.free_pipeline(&dev2, (p2.id as u64) | ((p2.gen as u64) << 32))
		bf.close(&dev2)
		return 44
	end
	local ib2: bt.Buffer
	local fb2: bt.Buffer
	local ts2: bt.Buffer
	bf.slice_buffer(&s2, 0, 65536, &ib2)
	bf.slice_buffer(&s2, 65536, 8294400, &fb2)
	bf.slice_buffer(&s2, 8360000, 4096, &ts2)
	local u2: [4]u32
	u2[0] = 1920
	local d2: bt.Dispatch = { pipeline = p2, gx = 240, gy = 135, gz = 1, push_ptr = (&u2[0]) as u64, push_bytes = 4, ..0 }
	d2.buf_va[0] = fb2.gpu_va
	local c2: bt.Cmd
	local f2: bt.Fence
	// Warmup 5
	for _ in 0 ..< 5 do
		if bf.begin(&dev2, &c2, &ib2) ~= bt.OK then return 70 end
		if bf.dispatch(&c2, &d2) ~= bt.OK then return 70 end
		if bf.finish(&c2) ~= bt.OK then return 70 end
		if bf.submit(&dev2, bt.QUEUE_COMPUTE, &c2, &f2) ~= bt.OK then return 70 end
		if bf.wait(&dev2, &f2, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end
	local tp2 = ts2.cpu_va as *const u64
	local ticks: u64 = 0
	local ig0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 50 do
		if bf.begin(&dev2, &c2, &ib2) ~= bt.OK then return 70 end
		if bf.timestamp(&c2, ts2.gpu_va, 0) ~= bt.OK then return 70 end
		if bf.dispatch(&c2, &d2) ~= bt.OK then return 70 end
		if bf.timestamp(&c2, ts2.gpu_va + 8, 0) ~= bt.OK then return 70 end
		if bf.finish(&c2) ~= bt.OK then return 70 end
		if bf.submit(&dev2, bt.QUEUE_COMPUTE, &c2, &f2) ~= bt.OK then return 70 end
		if bf.wait(&dev2, &f2, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
		ticks = ticks + (tp2[1] - tp2[0])
	end
	out.igpu_wall_ns   = ostime.clock_monotonic_ns() - ig0
	out.igpu_gpu_ticks = ticks
	out.igpu_iters     = 50

	// 6A-VRAM: 1080p Compute in Pure Device Memory (bt.MEM_GPU, 8 MiB slab)
	local fb_vram_slab: bt.Slab
	if bf.alloc_slab(&dev2, 8388608, bt.MEM_GPU, &fb_vram_slab) ~= bt.OK then
		bf.free_slab(&dev2, &s2)
		bf.free_pipeline(&dev2, (p2.id as u64) | ((p2.gen as u64) << 32))
		bf.close(&dev2)
		return 45
	end
	local fb_vram: bt.Buffer
	bf.slice_buffer(&fb_vram_slab, 0, 8294400, &fb_vram)
	local d2_vram: bt.Dispatch = { pipeline = p2, gx = 240, gy = 135, gz = 1, push_ptr = (&u2[0]) as u64, push_bytes = 4, ..0 }
	d2_vram.buf_va[0] = fb_vram.gpu_va
	for _ in 0 ..< 5 do
		if bf.begin(&dev2, &c2, &ib2) ~= bt.OK then return 70 end
		if bf.dispatch(&c2, &d2_vram) ~= bt.OK then return 70 end
		if bf.finish(&c2) ~= bt.OK then return 70 end
		if bf.submit(&dev2, bt.QUEUE_COMPUTE, &c2, &f2) ~= bt.OK then return 70 end
		if bf.wait(&dev2, &f2, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
	end
	local vticks: u64 = 0
	local igv0 = ostime.clock_monotonic_ns()
	for _ in 0 ..< 50 do
		if bf.begin(&dev2, &c2, &ib2) ~= bt.OK then return 70 end
		if bf.timestamp(&c2, ts2.gpu_va, 0) ~= bt.OK then return 70 end
		if bf.dispatch(&c2, &d2_vram) ~= bt.OK then return 70 end
		if bf.timestamp(&c2, ts2.gpu_va + 8, 0) ~= bt.OK then return 70 end
		if bf.finish(&c2) ~= bt.OK then return 70 end
		if bf.submit(&dev2, bt.QUEUE_COMPUTE, &c2, &f2) ~= bt.OK then return 70 end
		if bf.wait(&dev2, &f2, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 70 end
		vticks = vticks + (tp2[1] - tp2[0])
	end
	out.igpu_vram_wall_ns   = ostime.clock_monotonic_ns() - igv0
	out.igpu_vram_gpu_ticks = vticks
	bf.free_slab(&dev2, &fb_vram_slab)
	bf.free_slab(&dev2, &s2)
	bf.free_pipeline(&dev2, (p2.id as u64) | ((p2.gen as u64) << 32))

	local rc = bench_igpu_gfx(&dev2, sh, arena, out)
	if rc ~= 0 then bf.close(&dev2); return rc end

	if dev2.kind == bt.BACKEND_AMD then
		local st2 = drv.hw_exec_state(&dev2)
		out.igpu_hw_exec = st2 as u64
		if st2 ~= 1 then bf.close(&dev2); return 41 end
	end

	bf.close(&dev2)
	return 0
end

export function run_e2e_bench(sh: *const BenchShaders, arena: *u8, out: *BenchResults): i32
	out.* = { ..0 }

	local dev: bt.Device
	local dd: bt.DeviceDesc = {
		kind          = bt.BACKEND_AUTO,
		power         = bt.POWER_HIGH,
		mem           = arena as u64,
		mem_bytes     = 65536,
		max_buffers   = 32,
		max_textures  = 32,
		max_pipelines = 16,
		max_slabs     = 32,
		..0
	}
	if bfa.open(&dev, &dd) ~= bt.OK then out.err_code = 1; return 1 end
	local cap: bt.Caps
	if bf.caps(&dev, &cap) ~= bt.OK then bf.close(&dev); return 1 end
	if (sh.gfx_flags & bt.GFX_FLAG_VRS_2X2) ~= 0 and (cap.flags & bt.CAP_VRS) == 0 then bf.close(&dev); return 72 end
	if (sh.gfx_flags & bt.GFX_FLAG_NO_COLOR) ~= 0 and (cap.flags & bt.CAP_COLOR_MASK) == 0 then bf.close(&dev); return 73 end
	out.dgpu_clock_hz = cap.clock_hz
	out.dgpu_vram_mb  = cap.vram_bytes >> 20

	local cs_samples  = (&arena[3145728]) as *u64
	local gfx_samples = (&arena[3153920]) as *u64

	local rc = bench_compute(&dev, sh, out, cs_samples)
	if rc ~= 0 then out.err_code = rc; bf.close(&dev); return rc end

	rc = bench_scene_and_gfx(&dev, sh, arena, out, gfx_samples)
	if rc ~= 0 then out.err_code = rc; bf.close(&dev); return rc end

	if dev.kind == bt.BACKEND_AMD then
		local st = drv.hw_exec_state(&dev)
		out.dgpu_hw_exec = st as u64
		if st ~= 1 then out.err_code = 40; bf.close(&dev); return 40 end
	end

	bf.close(&dev)

	rc = bench_shader_lower(sh, (&arena[3200000]) as u64, out)
	if rc ~= 0 then out.err_code = rc; return rc end
	rc = bench_igpu(sh, arena, out)
	if rc ~= 0 then out.err_code = rc; return rc end
	return 0
end

end
EOF

"$HYDRO" compile -t portable --reproducible -I "$ROOT" "$TMP/bench_core.hydro" -o "$TMP/bench_core.asm"

cat > "$TMP/bench_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/linux.asm" as lnx
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/os/time.asm" as ostime
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/shader_lower.asm" as shl
import "std/bifrost/scene.hydro" as three
import "std/bifrost/shaders.hydro" as sh
import "$TMP/bench_core.asm" as bc

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

shader compute xor_rgba, local=(8, 8, 1)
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
	store32 fb[off], px
	end_shader
end

print_kv:
	do
		let lbl @ abi.arg0, lsz @ abi.arg1, val @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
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
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

print_samples:
	do
		let lbl @ abi.arg0, lsz @ abi.arg1, ptr @ abi.arg2, cnt @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sptr @ abi.s0, scnt @ abi.s1, idx @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			sptr := ptr
			scnt := cnt
			a2 := lsz
			a1 := lbl
			a0 = osio.STDOUT_FD
			invoke osio.write_all
			idx = 0
			while idx <u scnt do
				if idx ~= 0 then
					a0 = osio.STDOUT_FD
					addr.near @a1, s_comma
					a2 = 1
					invoke osio.write_all
				end
				addr_stack @a0, frame.buf
				a1 = 32
				a2 = mem64[sptr + idx * 8]
				invoke fmt.u64_dec
				a2 := r0
				a0 = osio.STDOUT_FD
				addr_stack @a1, frame.buf
				invoke osio.write_all
				idx += 1
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, locals(bsh: bc.BenchShaders, res: bc.BenchResults), align 16
			addr_stack @a0, frame.bsh
			movi @a1, bc.BenchShaders.SIZE
			invoke core._zero

			// xor_cs (amd_rdna2)
			addr.near @t0, k_xor
			mem64[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.code_ptr] = t0
			movi @t0, k_xor.SIZE
			mem64[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.code_bytes] = t0
			movi @t0, k_xor.INSTRLEN
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.instr_units] = t0:32
			movi @t0, k_xor.FULLREGS
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.full_regs] = t0:32
			movi @t0, k_xor.CONSTVEC4S
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.const_vec4s] = t0:32
			movi @t0, k_xor.BUF_CBASE
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.buf_cbase] = t0:32
			movi @t0, k_xor.USER_CBASE
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.user_cbase] = t0:32
			movi @t0, k_xor.BRANCHSTACK
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.branchstack] = t0:32
			movi @t0, k_xor.LOCAL_X
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.local_x] = t0:32
			movi @t0, k_xor.LOCAL_Y
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.local_y] = t0:32
			movi @t0, k_xor.LOCAL_Z
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.local_z] = t0:32
			movi @t0, k_xor.NUM_BUFS
			mem32[stack + frame.bsh + bc.BenchShaders.xor_cs + bt.Program.num_bufs] = t0:32

			// xor_ir (portable shader_ir)
			t0 = bt.ProgramKind.SHADER_IR
			mem32[stack + frame.bsh + bc.BenchShaders.xor_ir + bt.Program.kind] = t0:32
			addr.near @t0, k_xor_ir
			mem64[stack + frame.bsh + bc.BenchShaders.xor_ir + bt.Program.code_ptr] = t0
			movi @t0, k_xor_ir.SIZE
			mem64[stack + frame.bsh + bc.BenchShaders.xor_ir + bt.Program.code_bytes] = t0
			t0 = 8
			mem32[stack + frame.bsh + bc.BenchShaders.xor_ir + bt.Program.local_x] = t0:32
			mem32[stack + frame.bsh + bc.BenchShaders.xor_ir + bt.Program.local_y] = t0:32
			t0 = 1
			mem32[stack + frame.bsh + bc.BenchShaders.xor_ir + bt.Program.local_z] = t0:32
			mem32[stack + frame.bsh + bc.BenchShaders.xor_ir + bt.Program.num_bufs] = t0:32

			t0 = $rate | $disabled
			mem32[stack + frame.bsh + bc.BenchShaders.gfx_flags] = t0:32
			// std_vs & std_fs (24 VGPRs!)
			addr.near @t0, k_std_vs
			mem64[stack + frame.bsh + bc.BenchShaders.std_vs + bt.Program.code_ptr] = t0
			movi @t0, k_std_vs.SIZE
			mem64[stack + frame.bsh + bc.BenchShaders.std_vs + bt.Program.code_bytes] = t0
			movi @t0, k_std_vs.FULLREGS
			mem32[stack + frame.bsh + bc.BenchShaders.std_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_std_vs.CONSTVEC4S
			mem32[stack + frame.bsh + bc.BenchShaders.std_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_std_fs
			mem64[stack + frame.bsh + bc.BenchShaders.std_fs + bt.Program.code_ptr] = t0
			movi @t0, k_std_fs.SIZE
			mem64[stack + frame.bsh + bc.BenchShaders.std_fs + bt.Program.code_bytes] = t0
			movi @t0, k_std_fs.FULLREGS
			mem32[stack + frame.bsh + bc.BenchShaders.std_fs + bt.Program.full_regs] = t0:32

			addr_stack @a0, frame.bsh
			addr.near @a1, g_bench_arena
			addr_stack @a2, frame.res
			invoke bc.run_e2e_bench
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end

			addr.near @a0, k_dclk
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.dgpu_clock_hz]
			invoke print_kv
			addr.near @a0, k_dvrm
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.dgpu_vram_mb]
			invoke print_kv
			addr.near @a0, k_iclk
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_clock_hz]
			invoke print_kv
			addr.near @a0, k_ivrm
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_vram_mb]
			invoke print_kv
			addr.near @a0, k_rtns
			a1 = 11
			a2 = mem64[stack + frame.res + bc.BenchResults.rt_wall_ns]
			invoke print_kv
			addr.near @a0, k_cs1w
			a1 = 12
			a2 = mem64[stack + frame.res + bc.BenchResults.cs1_wall_ns]
			invoke print_kv
			addr.near @a0, k_cs1t
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.cs1_gpu_ticks]
			invoke print_kv
			addr.near @a0, k_cs4w
			a1 = 12
			a2 = mem64[stack + frame.res + bc.BenchResults.cs4_wall_ns]
			invoke print_kv
			addr.near @a0, k_cs4t
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.cs4_gpu_ticks]
			invoke print_kv
			addr.near @a0, k_csvw
			a1 = 16
			a2 = mem64[stack + frame.res + bc.BenchResults.cs_vram_wall_ns]
			invoke print_kv
			addr.near @a0, k_csvt
			a1 = 18
			a2 = mem64[stack + frame.res + bc.BenchResults.cs_vram_gpu_ticks]
			invoke print_kv
			addr.near @a0, k_cspw
			a1 = 19
			a2 = mem64[stack + frame.res + bc.BenchResults.cs_vram_p4_wall_ns]
			invoke print_kv
			addr.near @a0, k_cspt
			a1 = 17
			a2 = mem64[stack + frame.res + bc.BenchResults.cs_vram_p4_ticks]
			invoke print_kv
			addr.near @a0, k_rrec
			a1 = 11
			a2 = mem64[stack + frame.res + bc.BenchResults.raw_rec_ns]
			invoke print_kv
			addr.near @a0, k_rib
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.raw_ib_bytes]
			invoke print_kv
			addr.near @a0, k_sgst
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.sg_static_ns]
			invoke print_kv
			addr.near @a0, k_sgrt
			a1 = 15
			a2 = mem64[stack + frame.res + bc.BenchResults.sg_rot_root_ns]
			invoke print_kv
			addr.near @a0, k_sgd8
			a1 = 12
			a2 = mem64[stack + frame.res + bc.BenchResults.sg_deep8_ns]
			invoke print_kv
			addr.near @a0, k_g720
			a1 = 15
			a2 = mem64[stack + frame.res + bc.BenchResults.gfx720_sync_ns]
			invoke print_kv
			addr.near @a0, k_grec
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.gfx720_rec_ns]
			invoke print_kv
			addr.near @a0, k_gdr
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.gfx720_draws]
			invoke print_kv
			addr.near @a0, k_gcu
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.gfx720_culled]
			invoke print_kv
			addr.near @a0, k_gmb
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.gfx720_mb_ns]
			invoke print_kv
			addr.near @a0, k_g108
			a1 = 16
			a2 = mem64[stack + frame.res + bc.BenchResults.gfx1080_vram_ns]
			invoke print_kv
			addr.near @a0, k_lamd
			a1 = 11
			a2 = mem64[stack + frame.res + bc.BenchResults.low_amd_ns]
			invoke print_kv
			addr.near @a0, k_lint
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.low_intel_ns]
			invoke print_kv
			addr.near @a0, k_lnv
			a1 = 10
			a2 = mem64[stack + frame.res + bc.BenchResults.low_nv_ns]
			invoke print_kv
			addr.near @a0, k_ladr
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.low_adreno_ns]
			invoke print_kv
			addr.near @a0, k_bamd
			a1 = 14
			a2 = mem64[stack + frame.res + bc.BenchResults.low_amd_bytes]
			invoke print_kv
			addr.near @a0, k_bint
			a1 = 16
			a2 = mem64[stack + frame.res + bc.BenchResults.low_intel_bytes]
			invoke print_kv
			addr.near @a0, k_bnv
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.low_nv_bytes]
			invoke print_kv
			addr.near @a0, k_badr
			a1 = 17
			a2 = mem64[stack + frame.res + bc.BenchResults.low_adreno_bytes]
			invoke print_kv
			addr.near @a0, k_igw
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_wall_ns]
			invoke print_kv
			addr.near @a0, k_igt
			a1 = 15
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_gpu_ticks]
			invoke print_kv
			addr.near @a0, k_igvw
			a1 = 18
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_vram_wall_ns]
			invoke print_kv
			addr.near @a0, k_igvt
			a1 = 20
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_vram_gpu_ticks]
			invoke print_kv
			addr.near @a0, k_ig720
			a1 = 20
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_gfx720_sync_ns]
			invoke print_kv
			addr.near @a0, k_ig720f
			a1 = 19
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_gfx720_frames]
			invoke print_kv
			addr.near @a0, k_igmb
			a1 = 18
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_gfx720_mb_ns]
			invoke print_kv
			addr.near @a0, k_igmbf
			a1 = 22
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_gfx720_mb_frames]
			invoke print_kv
			addr.near @a0, k_ig108
			a1 = 16
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_gfx1080_ns]
			invoke print_kv
			addr.near @a0, k_ig108f
			a1 = 20
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_gfx1080_frames]
			invoke print_kv
			addr.near @a0, k_dhwe
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.dgpu_hw_exec]
			invoke print_kv
			addr.near @a0, k_ihwe
			a1 = 13
			a2 = mem64[stack + frame.res + bc.BenchResults.igpu_hw_exec]
			invoke print_kv

			addr.near @a0, k_csmp
			a1 = 11
			a2 = mem64[stack + frame.res + bc.BenchResults.cs_samples_ptr]
			a3 = mem64[stack + frame.res + bc.BenchResults.cs_samples_cnt]
			invoke print_samples

			addr.near @a0, k_gsmp
			a1 = 12
			a2 = mem64[stack + frame.res + bc.BenchResults.gfx_samples_ptr]
			a3 = mem64[stack + frame.res + bc.BenchResults.gfx_samples_cnt]
			invoke print_samples

			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit smem.text
emit osproc.text
emit osio.text
emit ostime.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit shl.all_lowerers
emit three.text
emit bc.text

align 256
k_xor:    emit xor_rgba as amd_rdna2
align 8
k_xor_ir: emit xor_rgba as shader_ir
align 256
k_std_vs: emit sh.standard_vs as amd_rdna2
align 256
k_std_fs: emit sh.standard_fs as amd_rdna2

k_dclk: byte "dgpu_clock_hz="
k_dvrm: byte "dgpu_vram_mb="
k_iclk: byte "igpu_clock_hz="
k_ivrm: byte "igpu_vram_mb="
k_rtns: byte "rt_wall_ns="
k_cs1w: byte "cs1_wall_ns="
k_cs1t: byte "cs1_gpu_ticks="
k_cs4w: byte "cs4_wall_ns="
k_cs4t: byte "cs4_gpu_ticks="
k_csvw: byte "cs_vram_wall_ns="
k_csvt: byte "cs_vram_gpu_ticks="
k_cspw: byte "cs_vram_p4_wall_ns="
k_cspt: byte "cs_vram_p4_ticks="
k_rrec: byte "raw_rec_ns="
k_rib:  byte "raw_ib_bytes="
k_sgst: byte "sg_static_ns="
k_sgrt: byte "sg_rot_root_ns="
k_sgd8: byte "sg_deep8_ns="
k_g720: byte "gfx720_sync_ns="
k_grec: byte "gfx720_rec_ns="
k_gdr:  byte "gfx720_draws="
k_gcu:  byte "gfx720_culled="
k_gmb:  byte "gfx720_mb_ns="
k_g108: byte "gfx1080_vram_ns="
k_lamd: byte "low_amd_ns="
k_lint: byte "low_intel_ns="
k_lnv:  byte "low_nv_ns="
k_ladr: byte "low_adreno_ns="
k_bamd: byte "low_amd_bytes="
k_bint: byte "low_intel_bytes="
k_bnv:  byte "low_nv_bytes="
k_badr: byte "low_adreno_bytes="
k_igw:    byte "igpu_wall_ns="
k_igt:    byte "igpu_gpu_ticks="
k_igvw:   byte "igpu_vram_wall_ns="
k_igvt:   byte "igpu_vram_gpu_ticks="
k_ig720:  byte "igpu_gfx720_sync_ns="
k_ig720f: byte "igpu_gfx720_frames="
k_igmb:   byte "igpu_gfx720_mb_ns="
k_igmbf:  byte "igpu_gfx720_mb_frames="
k_ig108:  byte "igpu_gfx1080_ns="
k_ig108f: byte "igpu_gfx1080_frames="
k_dhwe:   byte "dgpu_hw_exec="
k_ihwe:   byte "igpu_hw_exec="
k_csmp:   byte "cs_samples="
k_gsmp: byte "gfx_samples="
s_comma: byte ","
s_nl:    byte 10

text_end:
align 4096
g_bench_arena:
bss_end = g_bench_arena + 4194304
EOF

"$KY" build --target sysv_x64 "$TMP/bench_host.asm" -o "$TMP/bf_bench"
chmod +x "$TMP/bf_bench"

T_BEFORE="$(date '+%Y-%m-%d %H:%M:%S')"
"$TMP/bf_bench" > "$TMP/raw.txt" || {
	rc=$?
	if [ "$rc" = 72 ]; then echo "PBR rate $BIFROST_VRS requires CAP_VRS on each measured device" >&2; fi
	if [ "$rc" = 73 ]; then echo "PBR color mask $BIFROST_COLOR_MASK requires CAP_COLOR_MASK on each measured device" >&2; fi
	exit "$rc"
}

KM=""
if command -v journalctl >/dev/null 2>&1; then
	KM="$(journalctl -k --since "$T_BEFORE" --no-pager 2>/dev/null | grep -iE "amdgpu.*(error|fault|timeout|reset|illegal)" || true)"
fi

JSON_OUT="$JSON_OUT" GIT_SHA="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)" KERNEL_CLEAN="$( [ -z "$KM" ] && echo 1 || echo 0 )" python3 - "$TMP/raw.txt" <<'PY'
import json, os, statistics, sys

kv = {}
samples = {}
raw_all = open(sys.argv[1]).read()
for line in raw_all.splitlines():
    if "=" not in line:
        continue
    k, v = line.strip().split("=", 1)
    if k.endswith("_samples"):
        samples[k] = [int(x) for x in v.split(",") if x]
    else:
        kv[k] = int(v)

if "rt_wall_ns" not in kv:
    print("DEBUG RAW LEN:", len(raw_all), "HEAD:", repr(raw_all[:200]), file=sys.stderr)
    sys.exit(2)

def stats_us(arr_ns):
    if not arr_ns:
        return {"p50": 0.0, "p95": 0.0, "mad": 0.0}
    s = sorted(x / 1000.0 for x in arr_ns)
    p50 = statistics.median(s)
    p95 = s[min(int(len(s) * 0.95), len(s) - 1)]
    mad = statistics.median(abs(x - p50) for x in s)
    return {"p50": round(p50, 2), "p95": round(p95, 2), "mad": round(mad, 2)}

for name, count, total in (("cs_samples", 100, "cs1_wall_ns"), ("gfx_samples", 50, "gfx720_sync_ns")):
    values = samples[name]
    if len(values) != count or min(values) <= 0 or sum(values) > kv[total]:
        sys.exit(f"invalid timing samples: {name}")
if (kv["gfx720_draws"], kv["gfx720_culled"]) != (1000, 1000):
    sys.exit("unexpected scene draw or culling count")
dclk = kv["dgpu_clock_hz"]
iclk = kv["igpu_clock_hz"]
for name, value in kv.items():
    if name.startswith("igpu_") and not kv["igpu_wall_ns"]:
        continue
    if name.endswith(("_ticks", "_clock_hz")) and value <= 0:
        sys.exit(f"invalid GPU timing: {name}={value}")
rt_us   = kv["rt_wall_ns"] / 200.0 / 1000.0
cs1_w   = kv["cs1_wall_ns"] / 100.0 / 1000.0
cs1_g   = (kv["cs1_gpu_ticks"] / 100.0) / dclk * 1e6
cs1_gpx = (1920 * 1080) / (cs1_g * 1e-6) / 1e9 if cs1_g > 0 else 0.0
cs1_gbs = (1920 * 1080 * 4) / (cs1_g * 1e-6) / 1e9 if cs1_g > 0 else 0.0
cs4_w   = kv["cs4_wall_ns"] / 100.0 / 1000.0
cs4_g   = (kv["cs4_gpu_ticks"] / 100.0) / dclk * 1e6
cs4_gpx = (1920 * 1080) / (cs4_w * 1e-6) / 1e9 if cs4_w > 0 else 0.0

csv_w   = kv.get("cs_vram_wall_ns", 0) / 100.0 / 1000.0
csv_g   = (kv.get("cs_vram_gpu_ticks", 0) / 100.0) / dclk * 1e6
csv_gpx = (1920 * 1080) / (csv_g * 1e-6) / 1e9 if csv_g > 0 else 0.0
csv_gbs = (1920 * 1080 * 4) / (csv_g * 1e-6) / 1e9 if csv_g > 0 else 0.0
csp4_w   = kv.get("cs_vram_p4_wall_ns", 0) / 100.0 / 1000.0
csp4_g   = (kv.get("cs_vram_p4_ticks", 0) / 100.0) / dclk * 1e6
csp4_gpx = (1920 * 1080) / (csp4_w * 1e-6) / 1e9 if csp4_w > 0 else 0.0
csp4_gbs = (1920 * 1080 * 4) / (csp4_w * 1e-6) / 1e9 if csp4_w > 0 else 0.0

raw_ns_d = kv["raw_rec_ns"] / (50.0 * 1000.0)
raw_mdrs = 1e3 / raw_ns_d if raw_ns_d > 0 else 0.0
raw_b_d  = kv["raw_ib_bytes"] / 1000.0

sg_st_us = kv["sg_static_ns"] / 100.0 / 1000.0
sg_rt_us = kv["sg_rot_root_ns"] / 100.0 / 1000.0
sg_d8_us = kv["sg_deep8_ns"] / 100.0 / 1000.0

g720_ms  = kv["gfx720_sync_ns"] / 50.0 / 1e6
g720_fps = 1000.0 / g720_ms if g720_ms > 0 else 0.0
g720_rec = kv["gfx720_rec_ns"] / 50.0 / 1000.0
g720_nsd = (kv["gfx720_rec_ns"] / 50.0) / max(kv["gfx720_draws"], 1)

gmb_ms   = kv["gfx720_mb_ns"] / 60.0 / 1e6
gmb_fps  = 1000.0 / gmb_ms if gmb_ms > 0 else 0.0

g108_ms  = kv["gfx1080_vram_ns"] / 60.0 / 1e6
g108_fps = 1000.0 / g108_ms if g108_ms > 0 else 0.0

cs_st  = stats_us(samples.get("cs_samples", []))
gfx_st = stats_us(samples.get("gfx_samples", []))

has_igpu = kv.get("igpu_wall_ns", 0) > 0
ig_w = ig_g = ig_gpx = ig_gbs = 0.0
igv_w = igv_g = igv_gpx = igv_gbs = 0.0
ig720_ms = ig720_fps = igmb_ms = igmb_fps = ig108_ms = ig108_fps = 0.0
if has_igpu:
    ig_w = kv["igpu_wall_ns"] / 50.0 / 1000.0
    ig_g = (kv["igpu_gpu_ticks"] / 50.0) / iclk * 1e6
    ig_gpx = (1920 * 1080) / (ig_g * 1e-6) / 1e9 if ig_g > 0 else 0.0
    ig_gbs = (1920 * 1080 * 4) / (ig_g * 1e-6) / 1e9 if ig_g > 0 else 0.0
    if kv.get("igpu_vram_wall_ns", 0) > 0:
        igv_w = kv["igpu_vram_wall_ns"] / 50.0 / 1000.0
        igv_g = (kv.get("igpu_vram_gpu_ticks", 0) / 50.0) / iclk * 1e6
        igv_gpx = (1920 * 1080) / (igv_g * 1e-6) / 1e9 if igv_g > 0 else 0.0
        igv_gbs = (1920 * 1080 * 4) / (igv_g * 1e-6) / 1e9 if igv_g > 0 else 0.0
    if kv.get("igpu_gfx720_sync_ns", 0) > 0:
        ig720_ms  = kv["igpu_gfx720_sync_ns"] / max(kv.get("igpu_gfx720_frames", 20), 1) / 1e6
        ig720_fps = 1000.0 / ig720_ms if ig720_ms > 0 else 0.0
    if kv.get("igpu_gfx720_mb_ns", 0) > 0:
        igmb_ms   = kv["igpu_gfx720_mb_ns"] / max(kv.get("igpu_gfx720_mb_frames", 30), 1) / 1e6
        igmb_fps  = 1000.0 / igmb_ms if igmb_ms > 0 else 0.0
    if kv.get("igpu_gfx1080_ns", 0) > 0:
        ig108_ms  = kv["igpu_gfx1080_ns"] / max(kv.get("igpu_gfx1080_frames", 30), 1) / 1e6
        ig108_fps = 1000.0 / ig108_ms if ig108_ms > 0 else 0.0

report = {
    "meta": {
        "git_sha": os.environ.get("GIT_SHA", "unknown"),
        "pbr_shading_rate": os.environ["BIFROST_VRS"],
        "pbr_color_mask": os.environ["BIFROST_COLOR_MASK"],
        "kernel_clean": os.environ.get("KERNEL_CLEAN", "1") == "1",
        "dgpu": {"vram_mb": kv.get("dgpu_vram_mb", 0), "clock_hz": dclk, "hw_exec_state": kv.get("dgpu_hw_exec", 0)},
        "igpu": {"vram_mb": kv.get("igpu_vram_mb", 0), "clock_hz": iclk, "hw_exec_state": kv.get("igpu_hw_exec", 0)},
    },
    "benchmarks": {
        "compute_1wg_sync_rt_us": round(rt_us, 2),
        "compute_1080p_1deep": {"wall_mean_us": round(cs1_w, 2), "wall_stats_us": cs_st, "gpu_us": round(cs1_g, 2), "gpu_gpx_s": round(cs1_gpx, 2), "gpu_gb_s": round(cs1_gbs, 2)},
        "compute_1080p_4inflight": {"wall_mean_us": round(cs4_w, 2), "wall_fps": round(1e6 / cs4_w, 1), "gpu_us": round(cs4_g, 2), "effective_gpx_s": round(cs4_gpx, 2)},
        "compute_1080p_vram_1deep": {"wall_mean_us": round(csv_w, 2), "gpu_us": round(csv_g, 2), "gpu_gpx_s": round(csv_gpx, 2), "gpu_gb_s": round(csv_gbs, 2)},
        "compute_1080p_vram_4inflight": {"wall_mean_us": round(csp4_w, 2), "wall_fps": round(1e6 / csp4_w, 1) if csp4_w > 0 else 0.0, "gpu_us": round(csp4_g, 2), "effective_gpx_s": round(csp4_gpx, 2), "effective_gb_s": round(csp4_gbs, 2)},
        "raw_pm4_record_1000draws": {"ns_per_draw": round(raw_ns_d, 1), "m_draws_per_s": round(raw_mdrs, 2), "ib_bytes": kv["raw_ib_bytes"], "bytes_per_draw": round(raw_b_d, 1)},
        "scene_graph_2001nodes": {"static_us": round(sg_st_us, 2), "rot_root_us": round(sg_rt_us, 2), "deep8_us": round(sg_d8_us, 2)},
        "pbr_720p_1000draws_vram_1deep": {"mean_ms": round(g720_ms, 3), "fps": round(g720_fps, 1), "wall_stats_us": gfx_st, "cpu_record_us": round(g720_rec, 1), "ns_per_draw": round(g720_nsd, 1), "draws": kv["gfx720_draws"], "culled": kv["gfx720_culled"]},
        "pbr_720p_1000draws_mailbox_3inflight": {"mean_ms": round(gmb_ms, 3), "fps": round(gmb_fps, 1)},
        "pbr_1080p_1000draws_vram_3inflight": {"mean_ms": round(g108_ms, 3), "fps": round(g108_fps, 1)},
        "shader_ir_lower_us": {
            "amd_rdna":   {"us": round(kv["low_amd_ns"] / 100.0 / 1000.0, 2), "bytes": kv["low_amd_bytes"]},
            "intel_xe":   {"us": round(kv["low_intel_ns"] / 100.0 / 1000.0, 2), "bytes": kv["low_intel_bytes"]},
            "nvidia_sm":  {"us": round(kv["low_nv_ns"] / 100.0 / 1000.0, 2), "bytes": kv["low_nv_bytes"]},
            "adreno_ir3": {"us": round(kv["low_adreno_ns"] / 100.0 / 1000.0, 2), "bytes": kv["low_adreno_bytes"]},
        },
    },
}
if has_igpu:
    report["benchmarks"]["igpu_1080p_compute"] = {"wall_us": round(ig_w, 2), "gpu_us": round(ig_g, 2), "gpu_gpx_s": round(ig_gpx, 2), "gpu_gb_s": round(ig_gbs, 2), "fps": round(1e6 / ig_w, 1)}
    if igv_w > 0:
        report["benchmarks"]["igpu_1080p_compute_vram"] = {"wall_us": round(igv_w, 2), "gpu_us": round(igv_g, 2), "gpu_gpx_s": round(igv_gpx, 2), "gpu_gb_s": round(igv_gbs, 2), "fps": round(1e6 / igv_w, 1)}
    if ig720_ms > 0:
        report["benchmarks"]["igpu_pbr_720p_1000draws_vram_1deep"] = {"mean_ms": round(ig720_ms, 3), "fps": round(ig720_fps, 1), "frames": kv.get("igpu_gfx720_frames", 20)}
    if igmb_ms > 0:
        report["benchmarks"]["igpu_pbr_720p_1000draws_mailbox_3inflight"] = {"mean_ms": round(igmb_ms, 3), "fps": round(igmb_fps, 1), "frames": kv.get("igpu_gfx720_mb_frames", 30)}
    if ig108_ms > 0:
        report["benchmarks"]["igpu_pbr_1080p_1000draws_vram_3inflight"] = {"mean_ms": round(ig108_ms, 3), "fps": round(ig108_fps, 1), "frames": kv.get("igpu_gfx1080_frames", 30)}

out_path = os.environ.get("JSON_OUT", "")
if out_path:
    with open(out_path, "w") as f:
        json.dump(report, f, indent=2)

print("\n==================== BIFROST E2E SILICON PERFORMANCE REPORT ====================")
print(f"dGPU: {kv['dgpu_vram_mb']} MiB VRAM @ {dclk/1e6:.0f} MHz TS (hw_exec={kv.get('dgpu_hw_exec', 0)}) | iGPU: {kv['igpu_vram_mb']} MiB @ {iclk/1e6:.0f} MHz TS (hw_exec={kv.get('igpu_hw_exec', 0)}) | commit {report['meta']['git_sha']}")
print("--------------------------------------------------------------------------------")
print(f"1A. Kernel Sync Round-Trip (1-WG compute, 200x):        {rt_us:7.1f} us/submit")
print(f"1B. 1080p Compute GTT Readback (1-deep sync, 100x):     p50={cs_st['p50']:6.1f} us (p95={cs_st['p95']:6.1f}, MAD={cs_st['mad']:4.1f}) | HW GPU={cs1_g:5.1f} us ({cs1_gpx:5.2f} GPx/s, {cs1_gbs:5.1f} GB/s)")
print(f"1C. 1080p Compute GTT Readback (4-in-flight, 100x):     {cs4_w:7.1f} us/disp ({1e6/cs4_w:6.0f} FPS, {cs4_gpx:5.2f} eff GPx/s) | HW GPU={cs4_g:5.1f} us")
print(f"1D. 1080p Compute Pure VRAM (1-deep sync, 100x):        {csv_w:7.1f} us wall | HW GPU={csv_g:5.1f} us ({csv_gpx:5.2f} GPx/s, {csv_gbs:5.1f} GB/s)")
print(f"1E. 1080p Compute Pure VRAM (4-in-flight, 100x):        {csp4_w:7.1f} us/disp ({(1e6/csp4_w if csp4_w > 0 else 0.0):6.0f} FPS, {csp4_gpx:5.2f} eff GPx/s, {csp4_gbs:5.1f} GB/s) | HW GPU={csp4_g:5.1f} us")
print(f"2.  Raw PM4 Recording Ceiling (1,000 draws x 50):       {raw_ns_d:6.1f} ns/draw ({raw_mdrs:5.2f} M draws/s) | IB={kv['raw_ib_bytes']:,} B ({raw_b_d:.1f} B/draw)")
print(f"3.  Three.js Scene Graph (2,001 nodes x 100):")
print(f"    Static (dirty-skip): {sg_st_us:6.2f} us ({sg_st_us*1000/2001:4.1f} ns/node) | Rot-Root (SIMD): {sg_rt_us:6.2f} us ({sg_rt_us*1000/2001:4.1f} ns/node) | Depth-8: {sg_d8_us:6.2f} us")
print(f"4A. 720p Lit PBR 3D (VRAM, 1-deep, {kv['gfx720_draws']} draws + {kv['gfx720_culled']} culled, 24 VGPR):")
print(f"    Wall: p50={gfx_st['p50']/1000:5.3f} ms (p95={gfx_st['p95']/1000:5.3f}, mean={g720_ms:5.3f} ms = {g720_fps:6.1f} FPS) | CPU Rec+Sub: {g720_rec:5.1f} us ({g720_nsd:5.1f} ns/draw)")
print(f"4B. 720p Lit PBR 3D (3-in-flight Mailbox Swapchain):    {gmb_ms:6.3f} ms/frame ({gmb_fps:7.1f} FPS)")
print(f"4C. 1080p Lit PBR 3D (VRAM, 3-in-flight pipelined):     {g108_ms:6.3f} ms/frame ({g108_fps:7.1f} FPS)")
print(f"5.  Host ShaderIr Lowering (100x per ISA):")
print(f"    AMD RDNA: {kv['low_amd_ns']/1e5:5.2f} us ({kv['low_amd_bytes']}B) | Intel Xe: {kv['low_intel_ns']/1e5:5.2f} us ({kv['low_intel_bytes']}B) | NV SASS: {kv['low_nv_ns']/1e5:5.2f} us ({kv['low_nv_bytes']}B) | Adreno: {kv['low_adreno_ns']/1e5:5.2f} us ({kv['low_adreno_bytes']}B)")
if has_igpu:
    print("--------------------------------------------------------------------------------")
    print("6.  DUAL-GPU COMPARISON")
    print(f"    {'Workload':<42} | {'AMD POWER_HIGH':<34} | {'AMD POWER_LOW':<34}")
    print(f"    {'-'*42}-+-{'-'*34}-+-{'-'*34}")
    if igv_g > 0:
        d_vram_col = f"{csv_g:5.1f} us ({csv_gpx:5.1f} GPx/s, {csv_gbs:5.1f} GB/s)"
        i_vram_col = f"{igv_g:5.1f} us ({igv_gpx:5.1f} GPx/s, {igv_gbs:5.1f} GB/s)"
        print(f"    {'1080p Compute (VRAM — GDDR6/IC)':<42} | {d_vram_col:<34} | {i_vram_col:<34}")
    d_gtt_col = f"{cs1_w:6.1f} us wall / {cs1_g:5.1f} us GPU"
    i_gtt_col = f"{ig_w:6.1f} us wall / {ig_g:5.1f} us GPU"
    print(f"    {'1080p Compute (GTT Readback — PCIe/DDR5)':<42} | {d_gtt_col:<34} | {i_gtt_col:<34}")
    if ig720_ms > 0:
        d_720_col = f"{g720_ms:6.3f} ms ({g720_fps:6.1f} FPS)"
        i_720_col = f"{ig720_ms:6.3f} ms ({ig720_fps:6.1f} FPS)"
        print(f"    {'720p 1,000-Draw Lit PBR (1-deep)':<42} | {d_720_col:<34} | {i_720_col:<34}")
    if igmb_ms > 0:
        d_mb_col = f"{gmb_ms:6.3f} ms ({gmb_fps:6.1f} FPS)"
        i_mb_col = f"{igmb_ms:6.3f} ms ({igmb_fps:6.1f} FPS)"
        print(f"    {'720p 1,000-Draw Lit PBR (3x Mailbox)':<42} | {d_mb_col:<34} | {i_mb_col:<34}")
    if ig108_ms > 0:
        d_108_col = f"{g108_ms:6.3f} ms ({g108_fps:6.1f} FPS)"
        i_108_col = f"{ig108_ms:6.3f} ms ({ig108_fps:6.1f} FPS)"
        print(f"    {'1080p 1,000-Draw Lit PBR (3x VRAM)':<42} | {d_108_col:<34} | {i_108_col:<34}")
if out_path:
    print(f"JSON report written to: {out_path}")
print("================================================================================")
PY

if [ -n "$KM" ]; then
	echo "FAIL: kernel amdgpu error detected during Bifrost benchmark!" >&2
	echo "$KM" >&2
	exit 1
fi
if command -v journalctl >/dev/null 2>&1; then
	echo "PASS: 0 kernel amdgpu faults/timeouts/resets during dual-GPU benchmark!"
fi
