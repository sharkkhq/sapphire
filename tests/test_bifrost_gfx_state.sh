#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source tests/test_common.sh
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 0-byte import checks for Milestone 4 modules
printf 'import "std/bifrost/gfx_state.asm" as m1\nimport "std/bifrost/drivers/cpu_gfx_ex.asm" as m2\n' > "$TMP/imp.asm"
"$SAP" build -t sysv_x64 "$TMP/imp.asm" -o "$TMP/imp.bin"
test ! -s "$TMP/imp.bin"

# ── Shared Hydro Shaders for Milestone 4 Exit-Gate Tests ──
cat > "$TMP/shaders.hydro" <<'EOF'
module_version 1, 0, 0

// Multi-stream / instanced vertex shader:
// Input word[0..3] = (x, y, z, w) from stream 0 (per-vertex)
// Input word[4..7] = (ox, oy, r, g) from stream 1 (per-instance)
export shader vertex ms_vs
	input pos: f32x4 @ in_pos
	input inst: f32x4 @ in_col
	output v_pos: f32x4 @ clip_pos
	output v_col: f32x4 @ varyings
	v_col = f32x4(inst.z, inst.w, 0.5, 1.0)
	v_pos = f32x4(pos.x + inst.x, pos.y + inst.y, pos.z, 1.0)
end

// Dual-MRT fragment shader: MRT0 = v_col, MRT1 = (1.0, v_col.y, 0.75, 1.0)
export shader fragment mrt2_fs
	mrt 0, rgba
	mrt 1, rgba
	input v_col: f32x4 @ varyings
	output o0: f32x4 @ mrt0
	output o1: f32x4 @ mrt1
	o0 = v_col
	o1 = f32x4(1.0, v_col.y, 0.75, 1.0)
end

// Single-stream simple vertex shader (for depth-only, stencil, resolve sampling, AMD live)
export shader vertex simple_vs
	input pos: f32x4 @ in_pos
	input col: f32x4 @ in_col
	output v_pos: f32x4 @ clip_pos
	output v_col: f32x4 @ varyings
	v_col = col
	v_pos = f32x4(pos.x, pos.y, pos.z, 1.0)
end

// Solid color single-MRT FS
export shader fragment solid_fs
	mrt 0, rgba
	input v_col: f32x4 @ varyings
	output o0: f32x4 @ mrt0
	o0 = v_col
end

// Texture sampling FS (reads resolved MSAA texture)
export shader fragment sample_fs
	texture src: texture2d @ 0
	mrt 0, rgba
	input v_col: f32x4 @ varyings
	output o0: f32x4 @ mrt0
	o0 = sample2d(src, v_col.xy)
end
EOF

"$HYDRO" compile --reproducible "$TMP/shaders.hydro" -o "$TMP/shaders.asm"

# ── Portable Hydro Test Harness (CPU x86-64 / CPU AArch64 / SIM / Live AMD) ──
cat > "$TMP/harness.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/static.asm" as bf

export struct Progs
	ms_vs: bt.Program
	mrt2_fs: bt.Program
	simple_vs: bt.Program
	solid_fs: bt.Program
	sample_fs: bt.Program
end

region text

function _h64(h: *const bt.Handle): u64
	local p: *const u64 = h as *const u64
	return p[0]
end

function _fail(code: i32): i32
	return code
end

export function test_core_contracts(): i32
	// 1. Dynamic state reset defaults
	local dyn: bt.DynamicState
	dyn.stencil_ref_front = 99
	dyn.depth_bounds_min = 0.5
	dyn.depth_bounds_max = 0.2
	dyn.line_width = 5.0
	if bf.dynamic_state_reset(&dyn) ~= bt.OK then return _fail(10) end
	if dyn.stencil_ref_front ~= 0 or dyn.stencil_ref_back ~= 0 then return _fail(11) end
	if dyn.depth_bounds_min ~= 0.0 or dyn.depth_bounds_max ~= 1.0 then return _fail(12) end
	if dyn.line_width ~= 1.0 then return _fail(13) end

	// 2. Cache key padding independence & sensitivity to immutable state
	local d1: bt.GfxDesc = { topology = 0, cull = 1, color_count = 1, depth_fmt = bt.FMT_D32F, ..0 }
	local d2: bt.GfxDesc = { topology = 0, cull = 1, color_count = 1, depth_fmt = bt.FMT_D32F, ..0 }
	local ex1: bt.GfxStateEx = { dynamic_mask = bt.DYN_STENCIL_REF, shader_color_outputs = 1, _pad0 = 0x11223344, ..0 }
	local ex2: bt.GfxStateEx = { dynamic_mask = bt.DYN_STENCIL_REF, shader_color_outputs = 1, _pad0 = 0xAABBCCDD, ..0 }
	d1.state_ex = (&ex1) as u64
	d2.state_ex = (&ex2) as u64
	local h1: u64 = bf.gfx_state_hash(&d1)
	local h2: u64 = bf.gfx_state_hash(&d2)
	if h1 == 0 or h1 ~= h2 then return _fail(14) end
	ex2.dynamic_mask = bt.DYN_BLEND_CONST
	local h3: u64 = bf.gfx_state_hash(&d2)
	if h3 == h1 then return _fail(15) end

	// 3. TargetSignature compatibility
	local fmts_a: [2]u32
	fmts_a[0] = bt.FMT_RGBA8
	fmts_a[1] = bt.FMT_RGBA8
	local fmts_b: [2]u32
	fmts_b[0] = bt.FMT_RGBA8
	fmts_b[1] = bt.FMT_BGRA8
	local s1: bt.TargetSignature = { color_fmts_ptr = (&fmts_a[0]) as u64, color_count = 2, depth_fmt = bt.FMT_D32F, samples = 4, ..0 }
	local s2: bt.TargetSignature = { color_fmts_ptr = (&fmts_a[0]) as u64, color_count = 2, depth_fmt = bt.FMT_D32F, samples = 4, ..0 }
	local diag: bt.ValidationDiag
	if bf.target_signatures_compatible(&s1, &s2, &diag) ~= bt.OK then return _fail(16) end
	s2.color_fmts_ptr = (&fmts_b[0]) as u64
	if bf.target_signatures_compatible(&s1, &s2, &diag) == bt.OK then return _fail(17) end
	s2.color_fmts_ptr = (&fmts_a[0]) as u64
	s2.samples = 1
	if bf.target_signatures_compatible(&s1, &s2, &diag) == bt.OK then return _fail(18) end

	// 4. Device with fewer color attachments than shader declares
	local caps: bt.Caps = { kind = bt.BACKEND_CPU, flags = bt.CAP_GFX, max_mrts = 4, ..0 }
	local ex_too_many: bt.GfxStateEx = { shader_color_outputs = 8, ..0 }
	local d_bad: bt.GfxDesc = { state_ex = (&ex_too_many) as u64, ..0 }
	if bf.validate_gfx_desc(&caps, &d_bad, &diag) ~= bt.ERR_UNSUPPORTED then return _fail(19) end

	// 5. Resolve validation (AVERAGE illegal for R32U and D32F; legal for RGBA8/RGBA8_SRGB)
	local rd: bt.ResolveDesc = { src_tex = { id = 1, gen = 1 }, dst_tex = { id = 2, gen = 1 }, width = 16, height = 16, mode = bt.RESOLVE_AVERAGE, ..0 }
	local src_i: bt.TextureDesc = { width = 16, height = 16, format = bt.FMT_R32U, samples = 4, ..0 }
	local dst_i: bt.TextureDesc = { width = 16, height = 16, format = bt.FMT_R32U, samples = 1, ..0 }
	if bf.validate_resolve(&caps, &rd, &src_i, &dst_i, &diag) == bt.OK then return _fail(20) end
	rd.mode = bt.RESOLVE_MAX
	if bf.validate_resolve(&caps, &rd, &src_i, &dst_i, &diag) ~= bt.OK then return _fail(21) end

	return 0
end

export function test_cpu_or_sim(kind: u32, dev_mem: *u8, dev_mem_bytes: u64, progs: *const Progs): i32
	local ms_vs: *const bt.Program = &progs.ms_vs
	local mrt2_fs: *const bt.Program = &progs.mrt2_fs
	local simple_vs: *const bt.Program = &progs.simple_vs
	local solid_fs: *const bt.Program = &progs.solid_fs
	local sample_fs: *const bt.Program = &progs.sample_fs
	local dev: bt.Device
	local ddesc: bt.DeviceDesc = { kind = kind, mem = dev_mem as u64, mem_bytes = dev_mem_bytes, ..0 }
	if bf.open(&dev, &ddesc) ~= bt.OK then return _fail(30) end

	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK then return _fail(31) end
	local lim: bt.Limits
	if bf.limits(&caps, &lim) ~= bt.OK then return _fail(32) end
	if kind == bt.BACKEND_CPU then
		if lim.max_vertex_streams < 8 then return _fail(33) end
		if (lim.color_sample_counts & 4) == 0 then return _fail(34) end
	end

	// Create 16x16 4x MSAA MRT0, MRT1, Depth, plus 1x resolve destinations + 1x sampled output
	local td_msaa: bt.TextureDesc = { width = 16, height = 16, format = bt.FMT_RGBA8, samples = 4, mem = (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, ..0 }
	local td_1x: bt.TextureDesc = { width = 16, height = 16, format = bt.FMT_RGBA8, samples = 1, mem = (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, ..0 }
	local td_dmsaa: bt.TextureDesc = { width = 16, height = 16, format = bt.FMT_D32F, samples = 4, mem = (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, ..0 }
	local td_d1x: bt.TextureDesc = { width = 16, height = 16, format = bt.FMT_D32F, samples = 1, mem = (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, ..0 }
	local td_ds8: bt.TextureDesc = { width = 16, height = 16, format = bt.FMT_D32F_S8, samples = 1, mem = (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, ..0 }

	local c0_ms: bt.Texture
	local c1_ms: bt.Texture
	local d_ms: bt.Texture
	local c0_res: bt.Texture
	local c1_res: bt.Texture
	local d_res: bt.Texture
	local c_samp: bt.Texture
	local ds8: bt.Texture
	local c_st: bt.Texture

	if bf.new_texture(&dev, &td_msaa, &c0_ms) ~= bt.OK then return _fail(35) end
	if bf.new_texture(&dev, &td_msaa, &c1_ms) ~= bt.OK then return _fail(36) end
	if bf.new_texture(&dev, &td_dmsaa, &d_ms) ~= bt.OK then return _fail(37) end
	if bf.new_texture(&dev, &td_1x, &c0_res) ~= bt.OK then return _fail(38) end
	if bf.new_texture(&dev, &td_1x, &c1_res) ~= bt.OK then return _fail(39) end
	if bf.new_texture(&dev, &td_d1x, &d_res) ~= bt.OK then return _fail(40) end
	if bf.new_texture(&dev, &td_1x, &c_samp) ~= bt.OK then return _fail(41) end
	if bf.new_texture(&dev, &td_ds8, &ds8) ~= bt.OK then return _fail(42) end
	if bf.new_texture(&dev, &td_1x, &c_st) ~= bt.OK then return _fail(43) end

	// Reject shader_color_outputs > max_color_attachments (8 > 4)
	local bad_ex: bt.GfxStateEx = { shader_color_outputs = 8, ..0 }
	local bad_gd: bt.GfxDesc = { vs = ms_vs.*, fs = mrt2_fs.*, state_ex = (&bad_ex) as u64, ..0 }
	local bad_pipe: bt.Handle
	if bf.new_gfx(&dev, &bad_gd, &bad_pipe) ~= bt.ERR_UNSUPPORTED then return _fail(44) end

	// Multi-stream VertexLayout: stream 0 = per-vertex F32X4, stream 1 = per-instance F32X4 (divisor=1)
	local streams: [2]bt.VertexStream
	streams[0] = { binding = 0, stride = 16, step_rate = bt.STEP_VERTEX, divisor = 0 }
	streams[1] = { binding = 1, stride = 16, step_rate = bt.STEP_INSTANCE, divisor = 1 }
	local attribs: [2]bt.VertexAttrib
	attribs[0] = { location = 0, binding = 0, format = bt.VFMT_F32X4, offset = 0 }
	attribs[1] = { location = 1, binding = 1, format = bt.VFMT_F32X4, offset = 0 }
	local vlay: bt.VertexLayout = {
		streams_ptr = (&streams[0]) as u64,
		attribs_ptr = (&attribs[0]) as u64,
		stream_count = 2,
		attrib_count = 2,
		..0
	}
	local mrt_fmts: [2]u32
	mrt_fmts[0] = bt.FMT_RGBA8
	mrt_fmts[1] = bt.FMT_RGBA8
	local mrt_sig: bt.TargetSignature = {
		color_fmts_ptr = (&mrt_fmts[0]) as u64,
		color_count = 2,
		depth_fmt = bt.FMT_D32F,
		samples = 4,
		..0
	}
	// Independent per-target write mask: MRT0 writes RGBA, MRT1 writes G+B only (R stays cleared!)
	local btgts: [2]bt.BlendTarget
	btgts[0] = { enable = 0, write_mask = bt.COLOR_MASK_ALL, ..0 }
	btgts[1] = { enable = 0, write_mask = bt.COLOR_MASK_G | bt.COLOR_MASK_B, ..0 }
	local bstate: bt.BlendState = { targets_ptr = (&btgts[0]) as u64, target_count = 2, ..0 }
	local msaa_st: bt.MultisampleState = { samples = 4, ..0 }
	local gex: bt.GfxStateEx = {
		vertex_layout_ptr = (&vlay) as u64,
		target_sig_ptr = (&mrt_sig) as u64,
		blend_ptr = (&bstate) as u64,
		msaa_ptr = (&msaa_st) as u64,
		shader_color_outputs = 2,
		..0
	}
	local gd_ms: bt.GfxDesc = {
		vs = ms_vs.*,
		fs = mrt2_fs.*,
		depth_fmt = bt.FMT_D32F,
		depth_cmp = bt.CMP_LESS,
		state_ex = (&gex) as u64,
		..0
	}
	local pipe_ms: bt.Handle
	if bf.new_gfx(&dev, &gd_ms, &pipe_ms) ~= bt.OK then return _fail(45) end

	// 1x sampling pipeline
	local gd_samp: bt.GfxDesc = {
		vs = simple_vs.*,
		fs = sample_fs.*,
		color_count = 1,
		vb_stride = 32,
		..0
	}
	gd_samp.color_fmt[0] = bt.FMT_RGBA8
	local pipe_samp: bt.Handle
	if bf.new_gfx(&dev, &gd_samp, &pipe_samp) ~= bt.OK then return _fail(46) end

	// Depth-only D32F_S8 stencil-writer pipeline (front: REPLACE with dynamic ref)
	local do_sig: bt.TargetSignature = { color_count = 0, depth_fmt = bt.FMT_D32F_S8, stencil_fmt = bt.FMT_D32F_S8, samples = 1, ..0 }
	local st_wr: bt.StencilState = {
		front = { fail_op = bt.STENCIL_KEEP, depth_fail_op = bt.STENCIL_KEEP, pass_op = bt.STENCIL_REPLACE, compare_op = bt.CMP_ALWAYS, compare_mask = 0xFF, write_mask = 0xFF },
		back  = { fail_op = bt.STENCIL_KEEP, depth_fail_op = bt.STENCIL_KEEP, pass_op = bt.STENCIL_KEEP, compare_op = bt.CMP_ALWAYS, compare_mask = 0xFF, write_mask = 0xFF },
		enable = 1,
		ref_front = 1,
		ref_back = 1,
		..0
	}
	local do_ex: bt.GfxStateEx = {
		target_sig_ptr = (&do_sig) as u64,
		stencil_ptr = (&st_wr) as u64,
		dynamic_mask = bt.DYN_STENCIL_REF,
		shader_color_outputs = 0,
		..0
	}
	local gd_do: bt.GfxDesc = {
		vs = simple_vs.*,
		fs = solid_fs.*,
		depth_fmt = bt.FMT_D32F_S8,
		depth_cmp = bt.CMP_ALWAYS,
		vb_stride = 32,
		state_ex = (&do_ex) as u64,
		..0
	}
	local pipe_do: bt.Handle
	if bf.new_gfx(&dev, &gd_do, &pipe_do) ~= bt.OK then return _fail(47) end

	// Stencil-test RGBA8 + D32F_S8 pipeline (passes only where stencil == 7)
	local st_fmt: [1]u32
	st_fmt[0] = bt.FMT_RGBA8
	local st_sig: bt.TargetSignature = { color_fmts_ptr = (&st_fmt[0]) as u64, color_count = 1, depth_fmt = bt.FMT_D32F_S8, stencil_fmt = bt.FMT_D32F_S8, samples = 1, ..0 }
	local st_rd: bt.StencilState = {
		front = { fail_op = bt.STENCIL_KEEP, depth_fail_op = bt.STENCIL_KEEP, pass_op = bt.STENCIL_KEEP, compare_op = bt.CMP_EQUAL, compare_mask = 0xFF, write_mask = 0 },
		back  = { fail_op = bt.STENCIL_KEEP, depth_fail_op = bt.STENCIL_KEEP, pass_op = bt.STENCIL_KEEP, compare_op = bt.CMP_NEVER, compare_mask = 0xFF, write_mask = 0 },
		enable = 1,
		ref_front = 7,
		ref_back = 0,
		..0
	}
	local st_ex: bt.GfxStateEx = {
		target_sig_ptr = (&st_sig) as u64,
		stencil_ptr = (&st_rd) as u64,
		shader_color_outputs = 1,
		..0
	}
	local gd_st: bt.GfxDesc = {
		vs = simple_vs.*,
		fs = solid_fs.*,
		color_count = 1,
		depth_fmt = bt.FMT_D32F_S8,
		depth_cmp = bt.CMP_ALWAYS,
		vb_stride = 32,
		state_ex = (&st_ex) as u64,
		..0
	}
	gd_st.color_fmt[0] = bt.FMT_RGBA8
	local pipe_st: bt.Handle
	if bf.new_gfx(&dev, &gd_st, &pipe_st) ~= bt.OK then return _fail(48) end

	// Allocate host-visible slab for vertex streams, index buffer, indirect args, and texture table
	local slab: bt.Slab
	if bf.alloc_slab(&dev, 4096, (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, &slab) ~= bt.OK then return _fail(49) end
	local base: u64 = slab.cpu_va

	// Stream 0 @ +0 (48 B): 1 diagonal triangle covering lower-left half of [-0.5..0.5]
	local v0: *f32 = base as *f32
	v0[0] = -0.5
	v0[1] = -0.5
	v0[2] = 0.25
	v0[3] = 1.0
	v0[4] =  0.5
	v0[5] = -0.5
	v0[6] = 0.25
	v0[7] = 1.0
	v0[8] = -0.5
	v0[9] =  0.5
	v0[10] = 0.25
	v0[11] = 1.0

	// Stream 1 @ +256 (32 B): 2 instances (inst 0: shift (-0.25, 0), red; inst 1: shift (+0.25, 0), green)
	local v1: *f32 = (base + 256) as *f32
	v1[0] = -0.25
	v1[1] = 0.0
	v1[2] = 1.0
	v1[3] = 0.0
	v1[4] =  0.25
	v1[5] = 0.0
	v1[6] = 0.0
	v1[7] = 1.0

	// U16 Index buffer @ +512: {0, 1, 2}
	local ib: *u16 = (base + 512) as *u16
	ib[0] = 0
	ib[1] = 1
	ib[2] = 2

	// IndirectDrawCmd @ +768: 3 indices, 2 instances
	local icmd: *bt.IndirectDrawCmd = (base + 768) as *bt.IndirectDrawCmd
	icmd.index_count = 3
	icmd.instance_count = 2
	icmd.first_index = 0
	icmd.vertex_offset = 0
	icmd.first_instance = 0

	// Fullscreen quad (2 tris = 6 verts * 32 B) @ +1024 for stencil / sampling tests
	local qv: *f32 = (base + 1024) as *f32
	// Tri 0: (-1,-1) (1,-1) (1,1) with UVs (0,0) (1,0) (1,1)
	qv[0] = -1.0
	qv[1] = -1.0
	qv[2] = 0.5
	qv[3] = 1.0
	qv[4] = 0.0
	qv[5] = 0.0
	qv[6] = 1.0
	qv[7] = 1.0
	qv[8] =  1.0
	qv[9] = -1.0
	qv[10] = 0.5
	qv[11] = 1.0
	qv[12] = 1.0
	qv[13] = 0.0
	qv[14] = 1.0
	qv[15] = 1.0
	qv[16] = 1.0
	qv[17] =  1.0
	qv[18] = 0.5
	qv[19] = 1.0
	qv[20] = 1.0
	qv[21] = 1.0
	qv[22] = 1.0
	qv[23] = 1.0
	// Tri 1: (-1,-1) (1,1) (-1,1)
	qv[24] = -1.0
	qv[25] = -1.0
	qv[26] = 0.5
	qv[27] = 1.0
	qv[28] = 0.0
	qv[29] = 0.0
	qv[30] = 1.0
	qv[31] = 1.0
	qv[32] =  1.0
	qv[33] =  1.0
	qv[34] = 0.5
	qv[35] = 1.0
	qv[36] = 1.0
	qv[37] = 1.0
	qv[38] = 1.0
	qv[39] = 1.0
	qv[40] = -1.0
	qv[41] =  1.0
	qv[42] = 0.5
	qv[43] = 1.0
	qv[44] = 0.0
	qv[45] = 1.0
	qv[46] = 1.0
	qv[47] = 1.0

	// Left-half quad (x in [-1, 0]) @ +1536 for stencil mask write
	local lv: *f32 = (base + 1536) as *f32
	lv[0] = -1.0
	lv[1] = -1.0
	lv[2] = 0.5
	lv[3] = 1.0
	lv[4] = 1.0
	lv[5] = 1.0
	lv[6] = 1.0
	lv[7] = 1.0
	lv[8] =  0.0
	lv[9] = -1.0
	lv[10] = 0.5
	lv[11] = 1.0
	lv[12] = 1.0
	lv[13] = 1.0
	lv[14] = 1.0
	lv[15] = 1.0
	lv[16] = 0.0
	lv[17] =  1.0
	lv[18] = 0.5
	lv[19] = 1.0
	lv[20] = 1.0
	lv[21] = 1.0
	lv[22] = 1.0
	lv[23] = 1.0
	lv[24] = -1.0
	lv[25] = -1.0
	lv[26] = 0.5
	lv[27] = 1.0
	lv[28] = 1.0
	lv[29] = 1.0
	lv[30] = 1.0
	lv[31] = 1.0
	lv[32] =  0.0
	lv[33] =  1.0
	lv[34] = 0.5
	lv[35] = 1.0
	lv[36] = 1.0
	lv[37] = 1.0
	lv[38] = 1.0
	lv[39] = 1.0
	lv[40] = -1.0
	lv[41] =  1.0
	lv[42] = 0.5
	lv[43] = 1.0
	lv[44] = 1.0
	lv[45] = 1.0
	lv[46] = 1.0
	lv[47] = 1.0

	local cmd_slab: bt.Slab
	if bf.alloc_slab(&dev, 8192, bt.MEM_CMD, &cmd_slab) ~= bt.OK then return _fail(50) end
	local cmd_ib: bt.Buffer
	if bf.slice_buffer(&cmd_slab, 0, 8192, &cmd_ib) ~= bt.OK then return _fail(50) end
	local cmd: bt.Cmd
	if bf.begin(&dev, &cmd, &cmd_ib) ~= bt.OK then return _fail(50) end

	// Pass 1: 4x MSAA MRT0 + MRT1 + D32F with auto-resolve at end_pass
	local c_ex: [2]bt.ColorAttachEx
	c_ex[0] = { tex = c0_ms.handle, resolve_tex = c0_res.handle, load = 1, store = 1, resolve_mode = bt.RESOLVE_AVERAGE, clear_r = 0.0, clear_g = 0.0, clear_b = 0.0, clear_a = 1.0, ..0 }
	c_ex[1] = { tex = c1_ms.handle, resolve_tex = c1_res.handle, load = 1, store = 1, resolve_mode = bt.RESOLVE_AVERAGE, clear_r = 0.2, clear_g = 0.0, clear_b = 0.0, clear_a = 1.0, ..0 }
	local d_ex: bt.DepthStencilAttachEx = {
		tex = d_ms.handle,
		resolve_tex = d_res.handle,
		depth_load = 1,
		depth_store = 1,
		depth_resolve_mode = bt.RESOLVE_MIN,
		clear_depth = 1.0,
		..0
	}
	local pex1: bt.PassEx = {
		colors_ptr = (&c_ex[0]) as u64,
		depth_stencil_ptr = (&d_ex) as u64,
		color_count = 2,
		..0
	}
	local pass1: bt.Pass = { pass_ex = (&pex1) as u64, ..0 }
	if bf.begin_pass(&cmd, &pass1) ~= bt.OK then return _fail(51) end

	// Incompatible signature check: 1x single-MRT pipeline inside 4x 2-MRT pass MUST FAIL!
	local bad_dr: bt.Draw = { pipeline = pipe_samp, vb_va = slab.gpu_va + 1024, count = 6, instances = 1, ..0 }
	if bf.draw(&cmd, &bad_dr) == bt.OK then return _fail(52) end

	// Valid multi-stream indexed instanced draw (direct)
	local vbs: [2]bt.VertexBinding
	vbs[0] = { va = slab.gpu_va, size_bytes = 48, stride = 16, binding = 0 }
	vbs[1] = { va = slab.gpu_va + 256, size_bytes = 32, stride = 16, binding = 1 }
	local dr_ms: bt.Draw = {
		pipeline = pipe_ms,
		ib_va = slab.gpu_va + 512,
		idx_type = bt.IDX_U16,
		count = 3,
		instances = 2,
		streams_ptr = (&vbs[0]) as u64,
		stream_count = 2,
		..0
	}
	if bf.draw(&cmd, &dr_ms) ~= bt.OK then return _fail(53) end
	if bf.end_pass(&cmd) ~= bt.OK then return _fail(54) end

	// Pass 2: Sample resolved c0_res into c_samp
	local tb_buf: bt.Buffer
	if bf.slice_buffer(&slab, 2048, 256, &tb_buf) ~= bt.OK then return _fail(55) end
	local tb_bind: bt.TexBinding = { tex = (&c0_res) as u64, ..0 }
	if bf.write_tex_table(&dev, &tb_buf, &tb_bind, 1) ~= bt.OK then return _fail(56) end
	local pass2: bt.Pass = { color_count = 1, ..0 }
	pass2.color[0] = { tex = c_samp.handle, load = 1, store = 1, clear_a = 1.0, ..0 }
	if bf.begin_pass(&cmd, &pass2) ~= bt.OK then return _fail(57) end
	local dr_samp: bt.Draw = { pipeline = pipe_samp, vb_va = slab.gpu_va + 1024, tex_table_va = tb_buf.gpu_va, binding_count = 1, count = 6, instances = 1, ..0 }
	if bf.draw(&cmd, &dr_samp) ~= bt.OK then return _fail(58) end
	if bf.end_pass(&cmd) ~= bt.OK then return _fail(59) end

	// Pass 3: Depth-only D32F_S8 pass writing stencil = 7 on left half (using dynamic stencil_ref!)
	local ds_ex3: bt.DepthStencilAttachEx = {
		tex = ds8.handle,
		depth_load = 1,
		depth_store = 1,
		stencil_load = 1,
		stencil_store = 1,
		clear_depth = 1.0,
		clear_stencil = 0,
		..0
	}
	local pex3: bt.PassEx = { depth_stencil_ptr = (&ds_ex3) as u64, color_count = 0, ..0 }
	local pass3: bt.Pass = { pass_ex = (&pex3) as u64, ..0 }
	if bf.begin_pass(&cmd, &pass3) ~= bt.OK then return _fail(60) end
	local dyn_st: bt.DynamicState
	bf.dynamic_state_reset(&dyn_st)
	dyn_st.stencil_ref_front = 7
	if bf.set_dynamic_state(&cmd, &dyn_st) ~= bt.OK then return _fail(61) end
	local dr_do: bt.Draw = { pipeline = pipe_do, vb_va = slab.gpu_va + 1536, count = 6, instances = 1, ..0 }
	if bf.draw(&cmd, &dr_do) ~= bt.OK then return _fail(62) end
	if bf.end_pass(&cmd) ~= bt.OK then return _fail(63) end

	// Pass 4: Stencil-tested pass with PASS_FLG_DEPTH_READ_ONLY + partial render_area clear [0..16)x[0..8)
	// First pre-fill c_st with blue (0,0,255,255) on CPU so partial clear can be checked!
	if kind == bt.BACKEND_CPU then
		local p_st: *u32 = c_st.cpu_va as *u32
		local k: u32 = 0
		while k < 256 do
			p_st[k] = 0xFFFF0000 // R=0, G=0, B=255, A=255
			k = k + 1
		end
	end
	local c_ex4: bt.ColorAttachEx = { tex = c_st.handle, load = 1, store = 1, clear_r = 0.0, clear_g = 0.0, clear_b = 0.0, clear_a = 1.0, ..0 }
	local ds_ex4: bt.DepthStencilAttachEx = {
		tex = ds8.handle,
		depth_load = 0,
		depth_store = 1,
		stencil_load = 0,
		stencil_store = 1,
		flags = bt.PASS_FLG_DEPTH_READ_ONLY | bt.PASS_FLG_STENCIL_READ_ONLY,
		..0
	}
	local pex4: bt.PassEx = {
		colors_ptr = (&c_ex4) as u64,
		depth_stencil_ptr = (&ds_ex4) as u64,
		color_count = 1,
		flags = bt.PASS_FLG_RENDER_AREA,
		render_area = { x = 0, y = 0, w = 16, h = 8 },
		..0
	}
	local pass4: bt.Pass = { pass_ex = (&pex4) as u64, ..0 }
	if bf.begin_pass(&cmd, &pass4) ~= bt.OK then return _fail(64) end
	local dr_st: bt.Draw = { pipeline = pipe_st, vb_va = slab.gpu_va + 1024, count = 6, instances = 1, ..0 }
	if bf.draw(&cmd, &dr_st) ~= bt.OK then return _fail(65) end
	if bf.end_pass(&cmd) ~= bt.OK then return _fail(66) end

	// Standalone resolve_msaa check
	local rdesc: bt.ResolveDesc = { src_tex = c0_ms.handle, dst_tex = c0_res.handle, width = 16, height = 16, mode = bt.RESOLVE_AVERAGE, ..0 }
	if bf.resolve_msaa(&cmd, &rdesc) ~= bt.OK then return _fail(67) end

	if bf.finish(&cmd) ~= bt.OK then return _fail(68) end
	local fence: bt.Fence
	if bf.submit(&dev, 0, &cmd, &fence) ~= bt.OK then return _fail(69) end
	if bf.wait(&dev, &fence, 0) ~= bt.OK then return _fail(70) end

	// Pixel verification on CPU backend!
	if kind == bt.BACKEND_CPU then
		local r0_px: *const u32 = c0_res.cpu_va as *const u32
		local r1_px: *const u32 = c1_res.cpu_va as *const u32
		local sp_px: *const u32 = c_samp.cpu_va as *const u32
		local st_px: *const u32 = c_st.cpu_va as *const u32

		// 1. Check MRT0 resolved pixels: instance 0 (left) has red, instance 1 (right) has green, and at least one diagonal edge pixel has partial MSAA coverage (0 < R < 255 or 0 < G < 255)!
		local saw_red: u32 = 0
		local saw_green: u32 = 0
		local saw_partial: u32 = 0
		local y: u32 = 0
		while y < 16 do
			local x: u32 = 0
			while x < 16 do
				local px: u32 = r0_px[y * 16 + x]
				local cr: u32 = px & 0xFF
				local cg: u32 = (px >> 8) & 0xFF
				if cr == 255 and cg == 0 then saw_red = 1 end
				if cg == 255 and cr == 0 then saw_green = 1 end
				if (cr > 10 and cr < 245) or (cg > 10 and cg < 245) then saw_partial = 1 end
				x = x + 1
			end
			y = y + 1
		end
		if saw_red == 0 then return _fail(71) end
		if saw_green == 0 then return _fail(72) end
		if saw_partial == 0 then return _fail(73) end

		// 2. Check MRT1 independent write mask (COLOR_MASK_G | COLOR_MASK_B): R channel MUST stay at clear value ~51 (0.2*255), NEVER 255!
		local saw_mrt1_masked: u32 = 0
		y = 0
		while y < 16 do
			local x: u32 = 0
			while x < 16 do
				local px: u32 = r1_px[y * 16 + x]
				local cr: u32 = px & 0xFF
				local cb: u32 = (px >> 16) & 0xFF
				if cr > 55 then return _fail(74) end
				if cb > 150 then saw_mrt1_masked = 1 end
				x = x + 1
			end
			y = y + 1
		end
		if saw_mrt1_masked == 0 then return _fail(75) end

		// 3. Check sampled output from resolved MSAA texture is non-black
		local saw_samp: u32 = 0
		local k: u32 = 0
		while k < 256 do
			if (sp_px[k] & 0x00FFFFFF) ~= 0 then saw_samp = 1 end
			k = k + 1
		end
		if saw_samp == 0 then return _fail(76) end

		// 4. Check stencil + partial render_area clear:
		// Row y=2, x=2 (inside render_area [0..16)x[0..8) AND left half where stencil==7): MUST be drawn (B=255 from qv color (u,v,1,1))
		// Row y=2, x=13 (inside render_area, right half where stencil==0): MUST be cleared black (B=0)!
		// Row y=12, x=13 (OUTSIDE render_area [0..16)x[0..8)): MUST retain pre-filled blue (0xFFFF0000)!
		local p_in_st: u32 = st_px[2 * 16 + 2]
		local p_out_st: u32 = st_px[2 * 16 + 13]
		local p_out_ra: u32 = st_px[12 * 16 + 13]
		if ((p_in_st >> 16) & 0xFF) < 200 then return _fail(77) end
		if (p_out_st & 0x00FFFFFF) ~= 0 then return _fail(78) end
		if p_out_ra ~= 0xFFFF0000 then return _fail(79) end

		// 5. Verify draw_indirect produces bit-identical output to direct multi-stream draw!
		local snap0: [256]u32
		k = 0
		while k < 256 do
			snap0[k] = r0_px[k]
			k = k + 1
		end
		if bf.begin(&dev, &cmd, &cmd_ib) ~= bt.OK then return _fail(80) end
		if bf.begin_pass(&cmd, &pass1) ~= bt.OK then return _fail(81) end
		local idr: bt.IndirectDraw = {
			pipeline = pipe_ms,
			args_va = slab.gpu_va + 768,
			max_draws = 1,
			stride = 20,
			ib_va = slab.gpu_va + 512,
			idx_type = bt.IDX_U16,
			streams_ptr = (&vbs[0]) as u64,
			stream_count = 2,
			..0
		}
		if bf.draw_indirect(&cmd, &idr) ~= bt.OK then return _fail(82) end
		if bf.end_pass(&cmd) ~= bt.OK then return _fail(83) end
		if bf.finish(&cmd) ~= bt.OK then return _fail(84) end
		if bf.submit(&dev, 0, &cmd, &fence) ~= bt.OK then return _fail(85) end
		if bf.wait(&dev, &fence, 0) ~= bt.OK then return _fail(86) end
		k = 0
		while k < 256 do
			if r0_px[k] ~= snap0[k] then return _fail(87) end
			k = k + 1
		end
	end

	// Cleanup & leak check
	bf.free_slab(&dev, &cmd_slab)
	bf.free_slab(&dev, &slab)
	bf.free_pipeline(&dev, _h64(&pipe_ms))
	bf.free_pipeline(&dev, _h64(&pipe_samp))
	bf.free_pipeline(&dev, _h64(&pipe_do))
	bf.free_pipeline(&dev, _h64(&pipe_st))
	bf.free_texture(&dev, &c0_ms)
	bf.free_texture(&dev, &c1_ms)
	bf.free_texture(&dev, &d_ms)
	bf.free_texture(&dev, &c0_res)
	bf.free_texture(&dev, &c1_res)
	bf.free_texture(&dev, &d_res)
	bf.free_texture(&dev, &c_samp)
	bf.free_texture(&dev, &ds8)
	bf.free_texture(&dev, &c_st)
	if dev.res_alive ~= 0 then return _fail(88) end
	bf.close(&dev)
	return 0
end

export function test_amd_live(dev_idx: u32, dev_mem: *u8, dev_mem_bytes: u64, progs: *const Progs): i32
	local simple_vs: *const bt.Program = &progs.simple_vs
	local solid_fs: *const bt.Program = &progs.solid_fs
	local dev: bt.Device
	local ddesc: bt.DeviceDesc = { kind = bt.BACKEND_AMD, flags = dev_idx << 8, mem = dev_mem as u64, mem_bytes = dev_mem_bytes, ..0 }
	if bf.open(&dev, &ddesc) ~= bt.OK then return _fail(100) end

	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK then return _fail(101) end
	local lim: bt.Limits
	if bf.limits(&caps, &lim) ~= bt.OK then return _fail(102) end
	// AMD honestly advertises single-sample (no fake supersampling!)
	if lim.color_sample_counts ~= 1 then return _fail(103) end

	// Excess shader outputs rejected
	local bad_ex: bt.GfxStateEx = { shader_color_outputs = 8, ..0 }
	local bad_gd: bt.GfxDesc = { vs = simple_vs.*, fs = solid_fs.*, state_ex = (&bad_ex) as u64, ..0 }
	local bad_pipe: bt.Handle
	if bf.new_gfx(&dev, &bad_gd, &bad_pipe) ~= bt.ERR_UNSUPPORTED then return _fail(104) end

	// 1x RGBA8 target + 1x D32F depth
	local td_c: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_RGBA8, samples = 1, mem = (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, ..0 }
	local td_d: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_D32F, samples = 1, mem = (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, ..0 }
	local c0: bt.Texture
	local d0: bt.Texture
	if bf.new_texture(&dev, &td_c, &c0) ~= bt.OK then return _fail(105) end
	if bf.new_texture(&dev, &td_d, &d0) ~= bt.OK then return _fail(106) end

	// Pipeline with independent color mask (G+B only; R stays at clear color 0.2 -> ~51)
	local b0: bt.BlendTarget = { enable = 0, write_mask = bt.COLOR_MASK_G | bt.COLOR_MASK_B, ..0 }
	local bs: bt.BlendState = { targets_ptr = (&b0) as u64, target_count = 1, ..0 }
	local cfmt: [1]u32
	cfmt[0] = bt.FMT_RGBA8
	local sig: bt.TargetSignature = { color_fmts_ptr = (&cfmt[0]) as u64, color_count = 1, depth_fmt = bt.FMT_D32F, samples = 1, ..0 }
	local gex: bt.GfxStateEx = { target_sig_ptr = (&sig) as u64, blend_ptr = (&bs) as u64, shader_color_outputs = 1, ..0 }
	local gd: bt.GfxDesc = { vs = simple_vs.*, fs = solid_fs.*, color_count = 1, depth_fmt = bt.FMT_D32F, vb_stride = 32, state_ex = (&gex) as u64, ..0 }
	gd.color_fmt[0] = bt.FMT_RGBA8
	local pipe: bt.Handle
	if bf.new_gfx(&dev, &gd, &pipe) ~= bt.OK then return _fail(107) end

	// Depth-only pipeline (color_count = 0)
	local do_sig: bt.TargetSignature = { color_count = 0, depth_fmt = bt.FMT_D32F, samples = 1, ..0 }
	local do_ex: bt.GfxStateEx = { target_sig_ptr = (&do_sig) as u64, shader_color_outputs = 0, ..0 }
	local gd_do: bt.GfxDesc = { vs = simple_vs.*, fs = solid_fs.*, depth_fmt = bt.FMT_D32F, vb_stride = 32, state_ex = (&do_ex) as u64, ..0 }
	local pipe_do: bt.Handle
	if bf.new_gfx(&dev, &gd_do, &pipe_do) ~= bt.OK then return _fail(108) end

	local slab: bt.Slab
	if bf.alloc_slab(&dev, 4096, (bt.MEM_UPLOAD | bt.MEM_READBACK) | bt.MEM_GPU, &slab) ~= bt.OK then return _fail(109) end
	local qv: *f32 = slab.cpu_va as *f32
	qv[0] = -1.0
	qv[1] = -1.0
	qv[2] = 0.5
	qv[3] = 1.0
	qv[4] = 1.0
	qv[5] = 0.5
	qv[6] = 1.0
	qv[7] = 1.0
	qv[8] =  1.0
	qv[9] = -1.0
	qv[10] = 0.5
	qv[11] = 1.0
	qv[12] = 1.0
	qv[13] = 0.5
	qv[14] = 1.0
	qv[15] = 1.0
	qv[16] = 1.0
	qv[17] =  1.0
	qv[18] = 0.5
	qv[19] = 1.0
	qv[20] = 1.0
	qv[21] = 0.5
	qv[22] = 1.0
	qv[23] = 1.0
	qv[24] = -1.0
	qv[25] = -1.0
	qv[26] = 0.5
	qv[27] = 1.0
	qv[28] = 1.0
	qv[29] = 0.5
	qv[30] = 1.0
	qv[31] = 1.0
	qv[32] =  1.0
	qv[33] =  1.0
	qv[34] = 0.5
	qv[35] = 1.0
	qv[36] = 1.0
	qv[37] = 0.5
	qv[38] = 1.0
	qv[39] = 1.0
	qv[40] = -1.0
	qv[41] =  1.0
	qv[42] = 0.5
	qv[43] = 1.0
	qv[44] = 1.0
	qv[45] = 0.5
	qv[46] = 1.0
	qv[47] = 1.0

	local ibd: bt.BufferDesc = { size = 65536, align = 256, mem = bt.MEM_CMD | bt.MEM_COHERENT, ..0 }
	local cmd_ib: bt.Buffer
	if bf.new_buffer(&dev, &ibd, &cmd_ib) ~= bt.OK then return _fail(110) end
	local cmd: bt.Cmd = { ..0 }
	if bf.begin(&dev, &cmd, &cmd_ib) ~= bt.OK then return _fail(110) end

	// Depth-only pass
	local d_att: bt.DepthStencilAttachEx = { tex = d0.handle, depth_load = 1, depth_store = 1, clear_depth = 1.0, ..0 }
	local pex_do: bt.PassEx = { depth_stencil_ptr = (&d_att) as u64, color_count = 0, ..0 }
	local pass_do: bt.Pass = { pass_ex = (&pex_do) as u64, ..0 }
	if bf.begin_pass(&cmd, &pass_do) ~= bt.OK then return _fail(111) end
	// Incompatible signature: color pipeline inside depth-only pass MUST fail!
	local dr_bad: bt.Draw = { pipeline = pipe, vb_va = slab.gpu_va, count = 6, instances = 1, ..0 }
	if bf.draw(&cmd, &dr_bad) == bt.OK then return _fail(112) end
	local dr_do: bt.Draw = { pipeline = pipe_do, vb_va = slab.gpu_va, count = 6, instances = 1, ..0 }
	if bf.draw(&cmd, &dr_do) ~= bt.OK then return _fail(113) end
	if bf.end_pass(&cmd) ~= bt.OK then return _fail(114) end

	// Color pass with render_area [0..32)x[0..32) and G+B color write mask
	local c_att: bt.ColorAttachEx = { tex = c0.handle, load = 1, store = 1, clear_r = 0.2, clear_g = 0.0, clear_b = 0.0, clear_a = 1.0, ..0 }
	local pex_c: bt.PassEx = { colors_ptr = (&c_att) as u64, depth_stencil_ptr = (&d_att) as u64, color_count = 1, flags = bt.PASS_FLG_RENDER_AREA, render_area = { x = 0, y = 0, w = 32, h = 32 }, ..0 }
	local pass_c: bt.Pass = { pass_ex = (&pex_c) as u64, ..0 }
	if bf.begin_pass(&cmd, &pass_c) ~= bt.OK then return _fail(115) end
	local dr_c: bt.Draw = { pipeline = pipe, vb_va = slab.gpu_va, count = 6, instances = 1, ..0 }
	if bf.draw(&cmd, &dr_c) ~= bt.OK then return _fail(116) end
	if bf.end_pass(&cmd) ~= bt.OK then return _fail(117) end

	if bf.finish(&cmd) ~= bt.OK then return _fail(118) end
	local fence: bt.Fence
	if bf.submit(&dev, 0, &cmd, &fence) ~= bt.OK then return _fail(119) end
	if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return _fail(120) end

	bf.free_buffer(&dev, &cmd_ib)
	bf.free_slab(&dev, &slab)
	bf.free_pipeline(&dev, _h64(&pipe))
	bf.free_pipeline(&dev, _h64(&pipe_do))
	bf.free_texture(&dev, &c0)
	bf.free_texture(&dev, &d0)
	if dev.res_alive ~= 0 then return _fail(121) end
	bf.close(&dev)
	return 0
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/harness.hydro" -o "$TMP/harness.asm"

# ── Wrapper ELF64 builder for CPU/SIM (x86-64 & AArch64) and AMD live (x86-64) ──
build_and_run() {
	local label="$1" abi="$2" gpu_tgt="$3" mode="$4" dev_idx="$5" isa_const="$6" runner="$7" gpu_flag="$8"
	local out="$TMP/bin_${label}"
	cat > "$TMP/main_${label}.asm" <<EOF
import "std/host_exe.asm" as host
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/static.asm" as bf
import "shaders.asm" as sh
import "harness.asm" as h

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main_entry)
emit_once bf.core
emit_once h.text

main_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, locals(progs: h.Progs), align 16
			invoke h.test_core_contracts
			if r0 ~= 0 then
				goto .done
			end

			addr_stack @a0, frame.progs
			movi @a1, h.Progs.SIZE
			invoke bcore._zero
			addr_stack @a0, frame.progs

			// Populate Progs.ms_vs
			movi @t0:32, bt.PROG_NATIVE
			mem32[a0 + h.Progs.ms_vs + bt.Program.kind] = t0:32
			movi @t0:32, $isa_const
			mem32[a0 + h.Progs.ms_vs + bt.Program.isa_id] = t0:32
			addr.near @t0, k_ms_vs
			mem64[a0 + h.Progs.ms_vs + bt.Program.code_ptr] = t0
			movi @t0, k_ms_vs.SIZE
			mem64[a0 + h.Progs.ms_vs + bt.Program.code_bytes] = t0
			movi @t0:32, k_ms_vs.INSTRLEN
			mem32[a0 + h.Progs.ms_vs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_ms_vs.FULLREGS
			mem32[a0 + h.Progs.ms_vs + bt.Program.full_regs] = t0:32
			movi @t0:32, 1
			mem32[a0 + h.Progs.ms_vs + bt.Program.const_vec4s] = t0:32

			// Populate Progs.mrt2_fs
			movi @t0:32, bt.PROG_NATIVE
			mem32[a0 + h.Progs.mrt2_fs + bt.Program.kind] = t0:32
			movi @t0:32, $isa_const
			mem32[a0 + h.Progs.mrt2_fs + bt.Program.isa_id] = t0:32
			addr.near @t0, k_mrt2_fs
			mem64[a0 + h.Progs.mrt2_fs + bt.Program.code_ptr] = t0
			movi @t0, k_mrt2_fs.SIZE
			mem64[a0 + h.Progs.mrt2_fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_mrt2_fs.INSTRLEN
			mem32[a0 + h.Progs.mrt2_fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_mrt2_fs.FULLREGS
			mem32[a0 + h.Progs.mrt2_fs + bt.Program.full_regs] = t0:32

			// Populate Progs.simple_vs
			movi @t0:32, bt.PROG_NATIVE
			mem32[a0 + h.Progs.simple_vs + bt.Program.kind] = t0:32
			movi @t0:32, $isa_const
			mem32[a0 + h.Progs.simple_vs + bt.Program.isa_id] = t0:32
			addr.near @t0, k_simple_vs
			mem64[a0 + h.Progs.simple_vs + bt.Program.code_ptr] = t0
			movi @t0, k_simple_vs.SIZE
			mem64[a0 + h.Progs.simple_vs + bt.Program.code_bytes] = t0
			movi @t0:32, k_simple_vs.INSTRLEN
			mem32[a0 + h.Progs.simple_vs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_simple_vs.FULLREGS
			mem32[a0 + h.Progs.simple_vs + bt.Program.full_regs] = t0:32
			movi @t0:32, 1
			mem32[a0 + h.Progs.simple_vs + bt.Program.const_vec4s] = t0:32

			// Populate Progs.solid_fs
			movi @t0:32, bt.PROG_NATIVE
			mem32[a0 + h.Progs.solid_fs + bt.Program.kind] = t0:32
			movi @t0:32, $isa_const
			mem32[a0 + h.Progs.solid_fs + bt.Program.isa_id] = t0:32
			addr.near @t0, k_solid_fs
			mem64[a0 + h.Progs.solid_fs + bt.Program.code_ptr] = t0
			movi @t0, k_solid_fs.SIZE
			mem64[a0 + h.Progs.solid_fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_solid_fs.INSTRLEN
			mem32[a0 + h.Progs.solid_fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_solid_fs.FULLREGS
			mem32[a0 + h.Progs.solid_fs + bt.Program.full_regs] = t0:32

			// Populate Progs.sample_fs
			movi @t0:32, bt.PROG_NATIVE
			mem32[a0 + h.Progs.sample_fs + bt.Program.kind] = t0:32
			movi @t0:32, $isa_const
			mem32[a0 + h.Progs.sample_fs + bt.Program.isa_id] = t0:32
			addr.near @t0, k_sample_fs
			mem64[a0 + h.Progs.sample_fs + bt.Program.code_ptr] = t0
			movi @t0, k_sample_fs.SIZE
			mem64[a0 + h.Progs.sample_fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_sample_fs.INSTRLEN
			mem32[a0 + h.Progs.sample_fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_sample_fs.FULLREGS
			mem32[a0 + h.Progs.sample_fs + bt.Program.full_regs] = t0:32

			a3 := a0
			addr.near @a1, g_dev_mem
			movi @a2, 262144
EOF
	if [ "$mode" = "amd" ]; then
		cat >> "$TMP/main_${label}.asm" <<EOF
			a0 = $dev_idx
			invoke h.test_amd_live
EOF
	else
		local kind_const="bt.BACKEND_CPU"
		[ "$mode" = "sim" ] && kind_const="bt.BACKEND_SIM"
		cat >> "$TMP/main_${label}.asm" <<EOF
			a0 = $kind_const
			invoke h.test_cpu_or_sim
EOF
	fi
	cat >> "$TMP/main_${label}.asm" <<EOF
			.done:
		end
		ret
	end

align 256
k_ms_vs: emit sh.ms_vs as $gpu_tgt
align 256
k_mrt2_fs: emit sh.mrt2_fs as $gpu_tgt
align 256
k_simple_vs: emit sh.simple_vs as $gpu_tgt
align 256
k_solid_fs: emit sh.solid_fs as $gpu_tgt
align 256
k_sample_fs: emit sh.sample_fs as $gpu_tgt

align host.PAGE_SIZE
text_end:
align 16
g_dev_mem: fill 262144, 0
emit host.footer
mem_end:
EOF

	"$SAP" build -t "$abi" --gpu "$gpu_flag" -I "$TMP" "$TMP/main_${label}.asm" -o "$out"
	chmod +x "$out"
	if [ -n "$runner" ]; then
		"$runner" "$out"
	else
		"$out"
	fi
	echo "[PASS] bifrost_gfx_state $label"
}

build_and_run "cpu_x64" "sysv_x64" "cpu_x64_avx2" "cpu" 0 "bt.ISA_CPU_AVX2" "" "cpu"
QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
if [ -n "$QEMU_A64" ]; then
	build_and_run "cpu_a64" "aapcs64" "cpu_a64_neon" "cpu" 0 "bt.ISA_CPU_NEON" "$QEMU_A64" "cpu"
fi
build_and_run "sim_x64" "sysv_x64" "shader_ir" "sim" 0 "bt.ISA_SHADER_IR" "" "shader_ir"

if [ -e /dev/dri/renderD128 ]; then
	build_and_run "amd_dgpu" "sysv_x64" "amd_rdna2" "amd" 0 "bt.ISA_AMD_RDNA2" "" "amd_rdna2"
fi
if [ -e /dev/dri/renderD129 ]; then
	build_and_run "amd_igpu" "sysv_x64" "amd_rdna2" "amd" 1 "bt.ISA_AMD_RDNA2" "" "amd_rdna2"
fi

echo "ALL BIFROST MILESTONE 4 GFX STATE TESTS PASSED!"
