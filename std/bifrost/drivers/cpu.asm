// std/bifrost/drivers/cpu.asm — Layer 2: Multi-Core Tiled SIMD Pure-CPU Bifrost Backend
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero hidden globals, zero libc, zero Mesa/Vulkan/W^X, 0 bytes emitted on import, pin-safe.
// Implements ALL 32 bt.DriverOps slots with:
//   - Direct AOT CPU SIMD shader execution (NEON / SSE2 / AVX2+FMA3) + 92-opcode ShaderIr fallback
//   - Multi-core work-stealing tiled 2x2-quad rasterizer & compute dispatch via std/os/pool.asm
//   - Sutherland-Hodgman near-plane clipping (z >= 0), early-Z, perspective-correct varyings,
//     true 2x2 quad ddx/ddy, discard, blending, multi-MRT (RGBA8/BGRA8/RGBA16F/RGBA32F/R32U + D32F)

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "features.asm" as features
import "std/bifrost/core.asm" as core
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/cpu/abi.asm" as cabi
import "cpu_interp.asm" as interp
import "cpu_gfx_ex.asm" as cgfx
import "textures.asm" as textures
import "std/os/vm.asm" as vm
import "std/os/pool.asm" as pool
import "std/bifrost/drivers/profiles.asm" as prof

VA_BASE      = 0x200000000
INITIAL_SLABS    = 64
INITIAL_TEXS     = 128
INITIAL_PIPES    = 128
TILE_SZ             = 64
TILE_SHIFT          = 6
GEOM_CHUNK_TRIS     = 64
PARALLEL_TRI_THRESH = 128
if_abi linux
	MAX_POOL_BYTES = 4194304 // 4 MiB demand-paged arena for up to 63 worker stacks (64KiB each; zero artificial 16-core cap!)
else
	MAX_POOL_BYTES = 16384 // 16 KiB (Win64/Darwin OS threads own their stacks; 16 KiB page-aligned on darwin_a64)
end
WORKER_LDS_BYTES     = 32768 // 32 KiB per-worker compute LDS (full SH_MAX_SHARED_BYTES)

// Per-worker off-stack wave scratch carved in CpuDev.lds_mem at +WORKER_LDS_BYTES (8192 B = 2 pages, 64B-aligned).
// Disjoint fields guarantee draw(.pts_lines_path) tri_v/sysv never alias nested _shade_pixel vregs/bary.
struct WorkerWaveScratch, layout=c
	vregs: u32[1024] // +0:    4096 B (128 vregs * 8 lanes * 4B; full 8-wide AVX2 SoA vreg file)
	sysv:  u32[192]  // +4096:  768 B (VS/CS system values)
	tri_v: u32[200]  // +4864:  800 B (VS->clipper vertex staging ring, 10 vertices * 80B)
	bary:  u32[128]  // +5664:  512 B (FS perspective-correct varyings, 16 slots * up to 8 lanes)
	_pad:  u32[504]  // +6176: 2016 B (pads to 8192 B = 2 pages)
end
assert WorkerWaveScratch.SIZE == 8192

WORKER_SCRATCH_BYTES = WORKER_LDS_BYTES + WorkerWaveScratch.SIZE // 40960 B (10 pages per worker)

if_arch aarch64
	HOST_CPU_ISA     = cabi.CPU_ISA_NEON
	FALLBACK_CPU_ISA = 0
else
	HOST_CPU_ISA     = cabi.CPU_ISA_SSE2
	FALLBACK_CPU_ISA = cabi.CPU_ISA_SSE2
end

// ---- Internal Resource Records ----

struct CpuSlabRec, layout=c
	gpu_va: u64
	cpu_va: u64
	size:   u64
	active: u32
	_pad0:  u32
end
assert CpuSlabRec.SIZE == 32

struct CpuTexRec, layout=c
	gpu_va: u64
	cpu_va: u64
	width:  u32
	height: u32
	pitch:  u32
	format: u32
	wrap:   u32
	gen:    u32
	slab_o: u32 // 1 if driver-owned vm slab
	filter: u32 // bt.Filter.*
	depth:  u32 // volume depth in slices (1 = 2D)
	slice_pitch: u32 // bytes between volume slices / MSAA sample planes (pitch * height)
	samples: u32 // 1, 2, or 4
	layers:  u32 // 1+ array layers
end
assert CpuTexRec.SIZE == 64

// Resolved executable CPU shader (AOT native fn or ShaderIr ops)
struct CpuExecProg, layout=c
	mode:       u32 // 0 = invalid, 1 = AOT native fn, 2 = ShaderIr interp
	wave_width: u32 // 4 or 8
	ptr:        u64 // fn_ptr or ShaderIrOp*
	op_count:   u64 // ShaderIrOp count (for mode == 2)
	local_x:    u32
	local_y:    u32
	local_z:    u32
	num_bufs:   u32
end
assert CpuExecProg.SIZE == 40

struct CpuPipeRec, layout=c
	kind:        u32 // 1 = compute, 2 = gfx
	gen:         u32
	vs:          CpuExecProg // compute uses `vs` slot
	fs:          CpuExecProg
	color_fmt:   u32[4]
	color_count: u32
	depth_fmt:   u32
	topology:    u32
	cull:        u32
	front:       u32
	blend:       u32
	depth_cmp:   u32
	depth_write: u32
	vb_stride:   u32
	depth_bias_const: f32
	depth_bias_slope: f32
	// Milestone 4 extended graphics state (copied by value at new_gfx)
	stencil_fmt:    u32
	samples:        u32
	view_mask:      u32
	has_ext:        u32
	dynamic_mask:   u32
	depth_clamp:    u32
	depth_bounds_en: u32
	alpha_to_cov:   u32
	sample_mask:    u32
	blend_count:    u32
	prim_restart:   u32
	restart_index:  u32
	vstream_count:  u32
	vattrib_count:  u32
	stencil:        bt.StencilState
	blend_targets:  bt.BlendTarget[4]
	blend_const:    f32[4]
	vstreams:       bt.VertexStream[8]
	vattribs:       bt.VertexAttrib[16]
end
assert CpuPipeRec.SIZE == 800

// Screen-space prepared triangle for tiled 2x2-quad rasterization (304 bytes)
struct TriSetup, layout=c
	vx:       i32[3]  // +0:   roundTiesToEven(sx * 16.0), clamped [-2^28, +2^28]
	vy:       i32[3]  // +12:  roundTiesToEven(sy * 16.0), clamped [-2^28, +2^28]
	ea:       i32[3]  // +24:  canonical screen-CCW [y2-y1, y0-y2, y1-y0]
	eb:       i32[3]  // +36:  canonical screen-CCW [x1-x2, x2-x0, x0-x1]
	sz:       u32[3]  // +48:  f32 [sz0, dz1 = sz1 - sz0, dz2 = sz2 - sz0]
	inv_w:    u32[3]  // +60:  f32 [iw0, diw1 = iw1 - iw0, diw2 = iw2 - iw0]
	bias:     i32[3]  // +72:  top-left fill bias per edge: 0 if top-left, -1 else
	inv_a2:   u32     // +84:  f32 = 1.0f / f32(area2_fp)
	x0:       u32     // +88
	y0:       u32     // +92   exact clamped >= sc_y0 (NO &= ~1 rounding!)
	x1:       u32     // +96
	y1:       u32     // +100
	state_id: u32     // +104
	zbias:    u32     // +108: f32 polygon depth bias = const + slope * max(|dz/dx|, |dz/dy|)
	vattr:    u32[48] // +112..304 (16 varyings * 3 verts)
	is_front: u32     // +304: 1 = front face, 0 = back face
	_pad_f:   u32     // +308
end
assert TriSetup.SIZE == 312

// Per-draw VS+FS+viewport+scissor+dynamic state snapshot for whole-pass parallel geometry & 64x64 tile-binned rasterization (1440 bytes)
struct PassDrawState, layout=c
	pipe:         u64                 // +0:   *CpuPipeRec
	vs_unifs:     u32[64]             // +8:   256B snapshot of CpuCmdState.vs_unifs
	fs_unifs:     u32[64]             // +264: 256B snapshot of CpuCmdState.fs_unifs
	tex_descs:    cabi.CpuTexDesc[16] // +520: 768B snapshot of CpuCmdState.tex_descs
	vs_buf_ptrs:  u64[4]              // +1288: 32B snapshot of CpuCmdState.vs_buf_ptrs
	vs_buf_sizes: u64[4]              // +1320: 32B snapshot of CpuCmdState.vs_buf_sizes
	vp_x:         u32                 // +1352
	vp_y:         u32                 // +1356
	vp_w:         u32                 // +1360
	vp_h:         u32                 // +1364
	sc_x:         i32                 // +1368
	sc_y:         i32                 // +1372
	sc_w:         u32                 // +1376
	sc_h:         u32                 // +1380
	_pad0:        u64                 // +1384
	dyn:          bt.DynamicState     // +1392..1440
end
assert PassDrawState.SIZE == 1440

// Per-draw/instance deferred triangle draw descriptor (64 bytes)
struct PassDrawRec, layout=c
	vb_host:        u64 // +0
	vb_rem:         u64 // +8
	ib_host:        u64 // +16
	ib_rem:         u64 // +24
	stride:         u32 // +32
	pstep:          u32 // +36
	first_vertex:   u32 // +40
	vertex_offset:  u32 // +44
	idx_type:       u32 // +48
	first_instance: u32 // +52
	cur_inst:       u32 // +56
	state_id:       u32 // +60
end
assert PassDrawRec.SIZE == 64

// Whole-pass parallel geometry chunk descriptor (16 bytes)
struct ChunkMeta, layout=c
	draw_id:    u32 // +0:  index into CpuPassBin.draws_ptr[]
	prim_start: u32 // +4:  starting primitive index in draw
	prim_count: u32 // +8:  triangles in chunk (1..GEOM_CHUNK_TRIS)
	out_slot:   u32 // +12: reserved base TriSetup index in tris_ptr (3*prim_count slots)
end
assert ChunkMeta.SIZE == 16

// Dynamically growable whole-pass geometry + 64x64 tile-binning storage (144 bytes in CpuDev, outside CpuCmdState!)
// All backing buffers use vm.alloc_rw directly (never touching CpuFaults.active_slabs), reset on begin_pass/recover, freed in close.
struct CpuPassBin, layout=c
	tris_ptr:     u64 // *TriSetup (304B each; zero-copy direct indexed by chunk out_slot + k!)
	tris_bytes:   u64
	tris_slots:   u32 // total reserved TriSetup slots across all queued chunks
	states_len:   u32
	states_ptr:   u64 // *PassDrawState (1392B each)
	states_bytes: u64
	draws_ptr:    u64 // *PassDrawRec (64B each)
	draws_bytes:  u64
	draws_len:    u32
	chunks_len:   u32 // non-zero iff pending deferred triangles exist in current pass!
	chunks_ptr:   u64 // *ChunkMeta (16B each)
	chunks_bytes: u64
	chunk_cnts:   u64 // *u32[chunks_len]
	chunk_cbytes: u64
	tcnt_ptr:     u64 // *u32[ntiles*3] (counts + offsets + write cursors)
	tcnt_bytes:   u64
	tlist_ptr:    u64 // *u32[total_tile_refs]
	tlist_bytes:  u64
	ms_vb_ptr:    u64 // growable materialized multi-stream VB arena for current pass
	ms_vb_bytes:  u64
	ms_vb_used:   u64
end
assert CpuPassBin.SIZE == 152

// Active render pass & command state embedded in CpuDev
struct CpuCmdState, layout=c
	in_pass:      u32
	color_count:  u32
	color_ptr:    u64[4]
	color_pitch:  u32[4]
	color_fmt:    u32[4]
	color_slice:  u32[4]
	color_w:      u32
	color_h:      u32
	depth_ptr:    u64
	depth_pitch:  u32
	depth_slice:  u32
	depth_fmt:    u32
	stencil_fmt:  u32
	depth_w:      u32
	depth_h:      u32
	pass_samples: u32
	pass_view_mask: u32
	pass_flags:   u32
	_pad_pf:      u32
	resolve_tex:  bt.Handle[4]
	resolve_mode: u32[4]
	depth_resolve_tex: bt.Handle
	depth_resolve_mode: u32
	stencil_resolve_mode: u32
	vp_x:         u32
	vp_y:         u32
	vp_w:         u32
	vp_h:         u32
	sc_x:         i32
	sc_y:         i32
	sc_w:         u32
	sc_h:         u32
	bound_pipe:      u64 // Handle
	bound_vb_va:     u64
	bound_tex_va:    u64
	bound_vb_stride: u32
	bound_tex_count: u32
	vs_unifs:        u32[64]
	fs_unifs:        u32[64]
	tex_descs:       cabi.CpuTexDesc[16]
	vs_buf_ptrs:     u64[4]
	vs_buf_sizes:    u64[4]
	dyn:             bt.DynamicState
end

MAX_TEX_DIM    = 16384
MAX_SLAB_BYTES = 0x40000000 // 1 GiB per slab sanity bound

// VAPOR-programmable CPU driver fault injection masks (zero overhead when inject_mask == 0)
FAULT_ALLOC    = 1
FAULT_TEXTURE  = 2
FAULT_PIPELINE = 4
FAULT_SUBMIT   = 8
FAULT_DRAW     = 16
FAULT_COPY     = 32

struct CpuFaults, layout=c
	inject_mask:     u32
	inject_err:      i32
	crash_at_submit: u32
	recover_count:   u32
	active_slabs:    u32
	active_texs:     u32
	active_pipes:    u32
	faults_hit:      u32
end
assert CpuFaults.SIZE == 32

// Driver state carved in caller DeviceDesc.mem (after 256B DriverOps)
struct CpuDev, layout=c
	hlp:         cabi.CpuShaderHelpers // +0..63
	wpool:       pool.Pool             // +64..191
	pool_mem:    u64
	pool_bytes:  u64
	lds_mem:     u64
	lds_bytes:   u64
	slabs_ptr:   u64
	texs_ptr:    u64
	pipes_ptr:   u64
	next_va:     u64
	fence_seq:   u64
	thr_procs:   u64 // optional DarwinThreadProcs forwarded from DarwinCtx
	slabs_cap:   u32
	texs_cap:    u32
	pipes_cap:   u32
	max_workers: u32 // 0 = auto, 1 = inline single-thread, >1 = worker limit
	pool_init_done: u32
	deterministic: u32 // non-zero when DeviceFlags.DETERMINISTIC is set
	host_isa:    u32
	wave_width:  u32
	num_threads: u32
	gen_seq:     u32
	_pad_caps:   u32
	_pad_caps2:  u32
	faults:      CpuFaults
	bin:         CpuPassBin
	cmd:         CpuCmdState
end

// Parallel 64x64 screen-tile rasterization job descriptor
struct TileJob, layout=c
	cdev:      u64 // *CpuDev
	tcnt_ptr:  u64 // *u32[ntiles]
	toff_ptr:  u64 // *u32[ntiles]
	tlist_ptr: u64 // *u32[total_refs]
	tw:        u32 // tile columns
	th:        u32 // tile rows
	target_w:  u32 // clamped target width
	target_h:  u32 // clamped target height
end
assert TileJob.SIZE == 48

// Parallel compute workgroup job descriptor
struct ComputeJob, layout=c
	cdev:      u64
	pipe:      u64
	buf_ptrs:  u64[8]
	buf_sizes: u64[8]
	gx:        u32
	gy:        u32
	gz:        u32
	_pad0:     u32
end
assert ComputeJob.SIZE == 160

// Callback contract for AOT CPU SIMD shaders: fn(ctx: *CpuWaveCtx)
contract cpu_aot_cb
	callback
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end

	// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

	// hydro: function get_ops(out_ops: *bt.DriverOps)
	contract get_ops
		inputs    abi.arg0
		outputs   none
		clobbers  abi.arg0, abi.t0
		stack_max 0
		stack_net 0
	end

	// hydro: function faults_ptr(dev: *bt.Device): *CpuFaults
	contract faults_ptr
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.ret0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function recover(dev: *bt.Device): i32
	contract recover
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function open_device(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
	contract open_device
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 576
		stack_net 0
	end

	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	contract caps
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	contract alloc_slab
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	contract free_slab
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8192
		stack_net 0
	end

	contract sync_host
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.ret0
		stack_max 0
		stack_net 0
	end

	contract new_buffer
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract free_buffer
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8448
		stack_net 0
	end

	contract new_texture
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 576
		stack_net 0
	end

	contract free_texture
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8448
		stack_net 0
	end

	contract new_compute
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8192
		stack_net 0
	end

	contract new_gfx
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8192
		stack_net 0
	end

	contract free_pipeline
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8192
		stack_net 0
	end

	contract begin
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	contract finish
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.ret0, flags
		stack_max 0
		stack_net 0
	end

	contract bind
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.ret0, flags
		stack_max 0
		stack_net 0
	end

	contract constants
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract begin_pass
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8192
		stack_net 0
	end

	contract viewport
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.ret0, flags
		stack_max 0
		stack_net 0
	end

	contract scissor
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.ret0, flags
		stack_max 0
		stack_net 0
	end

	contract draw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 5632
		stack_net 0
	end

	contract draw_indirect
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 6144
		stack_net 0
	end

	contract end_pass
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 5120
		stack_net 0
	end

	contract dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 5120
		stack_net 0
	end

	contract dispatch_indirect
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8448
		stack_net 0
	end

	contract copy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 8192
		stack_net 0
	end

	contract barrier
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret0
		stack_max 0
		stack_net 0
	end

	contract timestamp
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract submit
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 640
		stack_net 0
	end

	contract submit_batch
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 640
		stack_net 0
	end

	contract wait
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret0
		stack_max 0
		stack_net 0
	end

	contract poll
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret0
		stack_max 0
		stack_net 0
	end

	contract set_dynamic_state
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_net 0
	end

	contract resolve_msaa
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_net 0
	end

	// Internal helpers
	contract _va_to_host
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
		stack_max 64
		stack_net 0
	end

	contract _va_to_host_strict
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
		stack_max 64
		stack_net 0
	end

	contract _cpu_bda_load
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract _cpu_bda_store
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract _resolve_prog
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	contract _exec_prog_wave
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 2176
		stack_net 0
	end

	contract _bin_grow
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _table_grow
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _cpu_ensure_pool
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract _free_pass_bin
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	contract _flush_pass_bins
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 4608
		stack_net 0
	end

	contract _raster_tile_task
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 3584
		stack_net 0
	end

	contract _geom_chunk_task
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 2816
		stack_net 0
	end

	contract _compute_wg_task
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 2560
		stack_net 0
	end

	contract _setup_tri_to
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end

	contract _tri_zbias
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _clip_and_setup_tri
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 2048
		stack_net 0
	end

	contract _bind_draw_textures
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _bind_table_textures
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _write_pixel_mrt
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	contract _depth_test_f32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _udivmod_u32
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
		stack_max 0
		stack_net 0
	end

	contract _detect_cpu_isa
		inputs    none
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 16
		stack_net 0
	end

	contract _shade_pixel
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 2560
		stack_net 0
	end

	contract _raster_point
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 2816
		stack_net 0
	end

	contract _raster_line
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, abi.lr, flags
		stack_max 3072
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// get_ops(out_ops: arg0) — fills all 32 bt.DriverOps slots
	align 4
	get_ops:
		do
			let ops @ abi.arg0, t0 @ abi.t0
			addr.near @t0, open
			mem64[ops + bt.DriverOps.open] = t0
			addr.near @t0, close
			mem64[ops + bt.DriverOps.close] = t0
			addr.near @t0, caps
			mem64[ops + bt.DriverOps.caps] = t0
			addr.near @t0, alloc_slab
			mem64[ops + bt.DriverOps.alloc_slab] = t0
			addr.near @t0, free_slab
			mem64[ops + bt.DriverOps.free_slab] = t0
			addr.near @t0, sync_host
			mem64[ops + bt.DriverOps.sync_host] = t0
			addr.near @t0, new_buffer
			mem64[ops + bt.DriverOps.new_buffer] = t0
			addr.near @t0, free_buffer
			mem64[ops + bt.DriverOps.free_buffer] = t0
			addr.near @t0, new_texture
			mem64[ops + bt.DriverOps.new_texture] = t0
			addr.near @t0, free_texture
			mem64[ops + bt.DriverOps.free_texture] = t0
			addr.near @t0, new_compute
			mem64[ops + bt.DriverOps.new_compute] = t0
			addr.near @t0, new_gfx
			mem64[ops + bt.DriverOps.new_gfx] = t0
			addr.near @t0, free_pipeline
			mem64[ops + bt.DriverOps.free_pipeline] = t0
			addr.near @t0, begin
			mem64[ops + bt.DriverOps.begin] = t0
			addr.near @t0, finish
			mem64[ops + bt.DriverOps.finish] = t0
			addr.near @t0, bind
			mem64[ops + bt.DriverOps.bind] = t0
			addr.near @t0, constants
			mem64[ops + bt.DriverOps.constants] = t0
			addr.near @t0, begin_pass
			mem64[ops + bt.DriverOps.begin_pass] = t0
			addr.near @t0, viewport
			mem64[ops + bt.DriverOps.viewport] = t0
			addr.near @t0, scissor
			mem64[ops + bt.DriverOps.scissor] = t0
			addr.near @t0, draw
			mem64[ops + bt.DriverOps.draw] = t0
			addr.near @t0, draw_indirect
			mem64[ops + bt.DriverOps.draw_indirect] = t0
			addr.near @t0, end_pass
			mem64[ops + bt.DriverOps.end_pass] = t0
			addr.near @t0, dispatch
			mem64[ops + bt.DriverOps.dispatch] = t0
			addr.near @t0, dispatch_indirect
			mem64[ops + bt.DriverOps.dispatch_indirect] = t0
			addr.near @t0, copy
			mem64[ops + bt.DriverOps.copy] = t0
			addr.near @t0, barrier
			mem64[ops + bt.DriverOps.barrier] = t0
			addr.near @t0, timestamp
			mem64[ops + bt.DriverOps.timestamp] = t0
			addr.near @t0, submit
			mem64[ops + bt.DriverOps.submit] = t0
			addr.near @t0, submit_batch
			mem64[ops + bt.DriverOps.submit_batch] = t0
			addr.near @t0, wait
			mem64[ops + bt.DriverOps.wait] = t0
			addr.near @t0, poll
			mem64[ops + bt.DriverOps.poll] = t0
			addr.near @t0, set_dynamic_state
			mem64[ops + bt.DriverOps.set_dynamic_state] = t0
			addr.near @t0, resolve_msaa
			mem64[ops + bt.DriverOps.resolve_msaa] = t0
			addr.near @t0, prof.probe_cpu
			mem64[ops + bt.DriverOps.silicon_profile] = t0
			ret
		end

	// open_device(dev: arg0, desc: arg1) — carves DriverOps at desc.mem[0..DriverOps.SIZE) and opens CPU backend
	align 4
	open_device:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, desc @ abi.s1, ops_p @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dcopy: bt.DeviceDesc), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				desc := a1
				ops_p = mem64[desc + bt.DeviceDesc.mem]
				if ops_p == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if t0 <u bt.DriverOps.SIZE then
					r0 = bt.Status.OOM
					goto .done
				end
				a0 := ops_p
				invoke get_ops
				addr_stack @a0, frame.dcopy
				a1 := desc
				movi @a2, bt.DeviceDesc.SIZE
				invoke core._copy
				t0 = mem64[desc + bt.DeviceDesc.mem]
				t0 += bt.DriverOps.SIZE
				addr_stack @a1, frame.dcopy
				mem64[a1 + bt.DeviceDesc.mem] = t0
				t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				t0 -= bt.DriverOps.SIZE
				mem64[a1 + bt.DeviceDesc.mem_bytes] = t0
				a0 := dev
				a2 := ops_p
				invoke core.open_ops
				.done:
			end
			ret
		end

	// _va_to_host(cdev: arg0, va: arg1) -> (host_ptr: ret0, rem_bytes: ret1)
	// Translates BOTH virtual GPU VAs (>= VA_BASE) AND direct host pointers!
	align 4
	_va_to_host:
		do
			let cdev @ abi.s0, va @ abi.s1, slabs @ abi.s2, i @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				cdev := a0
				va := a1
				if va == 0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				movi @t0, VA_BASE
				if va <u t0 then
					// Direct host pointer (e.g. stack/static uniforms or raw buffer)
					r0 := va
					movi @r1, 0x10000000
					goto .done
				end
				slabs = mem64[cdev + CpuDev.slabs_ptr]
				i = 0
				.va_lp:
				t0:32 = mem32[cdev + CpuDev.slabs_cap]
				if i >=u t0 then
					goto .va_fb
				end
				t0 := i
				t0 <<= 5 // * 32
				t0 += slabs
				t1:32 = mem32[t0 + CpuSlabRec.active]
				if t1:32 ~= 0 then
					t1 = mem64[t0 + CpuSlabRec.gpu_va]
					if va >=u t1 then
						r1 = mem64[t0 + CpuSlabRec.size]
						r0 := va
						r0 -= t1
						if r0 <u r1 then
							r1 -= r0
							t1 = mem64[t0 + CpuSlabRec.cpu_va]
							r0 += t1
							goto .done
						end
					end
				end
				i += 1
				goto .va_lp
				.va_fb:
				// Fallback: treat as direct host pointer (e.g. high userspace stack/mmap pointer)
				r0 := va
				movi @r1, 0x10000000
				.done:
			end
			ret
		end

	// _va_to_host_strict(cdev: arg0, va: arg1) -> (ret0: host_ptr or 0, ret1: rem_bytes or 0)
	// Strict slab-only translation for shader BDA pointers: rejects null, small/wrapped VAs, and unmapped VAs.
	align 4
	_va_to_host_strict:
		do
			let cdev @ abi.s0, va @ abi.s1, slabs @ abi.s2, i @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				cdev := a0
				va := a1
				movi @t0, VA_BASE
				if va <u t0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				slabs = mem64[cdev + CpuDev.slabs_ptr]
				if slabs == 0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				i = 0
				.sva_lp:
				t0:32 = mem32[cdev + CpuDev.slabs_cap]
				if i >=u t0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				t0 := i
				t0 <<= 5 // * 32
				t0 += slabs
				t1:32 = mem32[t0 + CpuSlabRec.active]
				if t1:32 ~= 0 then
					t1 = mem64[t0 + CpuSlabRec.gpu_va]
					if va >=u t1 then
						r1 = mem64[t0 + CpuSlabRec.size]
						r0 := va
						r0 -= t1
						if r0 <u r1 then
							r1 -= r0
							t1 = mem64[t0 + CpuSlabRec.cpu_va]
							r0 += t1
							goto .done
						end
					end
				end
				i += 1
				goto .sva_lp
				.done:
			end
			ret
		end

	// _cpu_bda_load(ctx: arg0, va: arg1) -> u32 val (resolves driver_cpu GPU VA -> host CPU ptr with strict slab bounds check)
	align 4
	_cpu_bda_load:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, align 16
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				a0 = mem64[a0 + cabi.CpuWaveCtx.helpers]
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				invoke _va_to_host_strict
				if r0 ~= 0 then
					if r1 >=u 4 then
						r0:32 = mem32[r0]
						goto .done
					end
				end
				r0 = 0
				.done:
			end
			ret
		end

	// _cpu_bda_store(ctx: arg0, va: arg1, val: arg2) (resolves driver_cpu GPU VA -> host CPU ptr with strict slab bounds check)
	align 4
	_cpu_bda_store:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, val @ abi.s0
			let r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					goto .done
				end
				val:32 = a2:32
				a0 = mem64[a0 + cabi.CpuWaveCtx.helpers]
				if a0 == 0 then
					goto .done
				end
				invoke _va_to_host_strict
				if r0 ~= 0 then
					if r1 >=u 4 then
						mem32[r0] = val:32
					end
				end
				.done:
			end
			ret
		end

	// _resolve_prog(cdev: arg0, prog: arg1, out_exec: arg2) -> Status.OK / -err
	align 4
	_resolve_prog:
		do
			let cdev @ abi.s0, prog @ abi.s1, out @ abi.s2, i @ abi.s3, best @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cdev := a0
				prog := a1
				out := a2
				a0 := out
				a1 = CpuExecProg.SIZE
				invoke core._zero

				.dispatch_kind:
				t0:32 = mem32[prog + bt.Program.kind]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					t1 = mem64[prog + bt.Program.code_ptr]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = 2 // ShaderIr interp
					mem32[out + CpuExecProg.mode] = t0:32
					t0:32 = 4
					mem32[out + CpuExecProg.wave_width] = t0:32
					mem64[out + CpuExecProg.ptr] = t1
					t1 = mem64[prog + bt.Program.code_bytes]
					t1 >>= 3
					mem64[out + CpuExecProg.op_count] = t1
					goto .copy_meta
				elseif t0:32 == bt.ProgramKind.NATIVE then
					t1 = mem64[prog + bt.Program.code_ptr]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = 1 // AOT CPU SIMD fn
					mem32[out + CpuExecProg.mode] = t0:32
					t0:32 = mem32[prog + bt.Program.isa_id]
					if t0:32 == cabi.CPU_ISA_AVX2 then
						t0:32 = 8
					else
						t0:32 = 4
					end
					mem32[out + CpuExecProg.wave_width] = t0:32
					mem64[out + CpuExecProg.ptr] = t1
					goto .copy_meta
				elseif t0:32 == bt.ProgramKind.BUNDLE then
					// Resolve bundle: deterministic prefers SHADER_IR (non-FMA, cross-arch identical) ->
					// non-FMA SSE2/NEON fallback; normal mode prioritizes host_isa -> fallback -> SHADER_IR.
					a0 := prog
					t0:32 = mem32[cdev + CpuDev.deterministic]
					if t0:32 ~= 0 then
						a1 = bt.IsaId.SHADER_IR
						a2 = HOST_CPU_ISA
					else
						a1:32 = mem32[cdev + CpuDev.host_isa]
						a2 = FALLBACK_CPU_ISA
					end
					invoke core.resolve_program
					if r0 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					// Prevent nested-bundle infinite loop
					t0:32 = mem32[r0 + bt.Program.kind]
					if t0:32 == bt.ProgramKind.BUNDLE then
						r0 = bt.Status.INVALID
						goto .done
					end
					prog := r0
					goto .dispatch_kind
				else
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end

				.copy_meta:
				t0:32 = mem32[prog + bt.Program.local_x]
				if t0:32 == 0 then
					t0:32 = 1
				end
				mem32[out + CpuExecProg.local_x] = t0:32
				t0:32 = mem32[prog + bt.Program.local_y]
				if t0:32 == 0 then
					t0:32 = 1
				end
				mem32[out + CpuExecProg.local_y] = t0:32
				t0:32 = mem32[prog + bt.Program.local_z]
				if t0:32 == 0 then
					t0:32 = 1
				end
				mem32[out + CpuExecProg.local_z] = t0:32
				t0:32 = mem32[prog + bt.Program.num_bufs]
				mem32[out + CpuExecProg.num_bufs] = t0:32
				r0 = bt.Status.OK

				.done:
			end
			ret
		end

	// _exec_prog_wave(exec: arg0 = *CpuExecProg, wctx: arg1 = *cabi.CpuWaveCtx)
	align 64, nop
	_exec_prog_wave:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
			frame save abi.lr, align 16
				t0:32 = mem32[a0 + CpuExecProg.mode]
				if t0:32 == 1 then
					t1 = mem64[a0 + CpuExecProg.ptr]
					a0 := a1
					invoke_ind @t1 // advise:contract cpu_aot_cb
				elseif t0:32 == 2 then
					a2 := a1
					a1 = mem64[a0 + CpuExecProg.op_count]
					a0 = mem64[a0 + CpuExecProg.ptr]
					invoke interp.exec_wave
				end
			end
			ret
		end

	// _detect_cpu_isa() -> (isa: ret0, wave_width: ret1)
	// Runtime x86-64 CPUID (leaf 1 OSXSAVE+AVX+FMA3 + xgetbv(0) XMM+YMM + leaf 7 AVX2) -> AVX2/8 or SSE2/4.
	// On AArch64 -> NEON/4.
	align 4
	_detect_cpu_isa:
		if_arch aarch64
			mov w0, cabi.CPU_ISA_NEON
			mov w1, 4
			ret
		else
			push rbx
			mov r8d, cabi.CPU_ISA_SSE2
			mov r9d, 4
			xor eax, eax
			cpuid
			cmp eax, 7
			jb .dci_done
			mov eax, 1
			xor ecx, ecx
			cpuid
			and ecx, 0x18001000 // OSXSAVE(27) | AVX(28) | FMA3(12)
			cmp ecx, 0x18001000
			jne .dci_done
			xor ecx, ecx
			xgetbv
			and eax, 6 // XMM(1) | YMM(2)
			cmp eax, 6
			jne .dci_done
			mov eax, 7
			xor ecx, ecx
			cpuid
			test ebx, 0x00000020 // AVX2(5)
			jz .dci_done
			mov r8d, cabi.CPU_ISA_AVX2
			mov r9d, 8
		.dci_done:
			mov eax, r8d
			mov edx, r9d
			pop rbx
			ret
		end

		// _table_grow(ptr_field: arg0, cap_field: arg1, elem_size: arg2, want_slots: arg3) -> new_cap (0 = OOM)
		// Dynamically doubles a vm.alloc_rw-backed table with no artificial upper cap; index handles stay valid.
		align 4
	_table_grow:
		do
			let pslot @ abi.s0, cslot @ abi.s1, elem @ abi.s2, want @ abi.s3, oldptr @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_bytes: u64, new_bytes: u64, new_ptr: u64, new_cap: u32, _p: u32), align 16
				pslot := a0
				cslot := a1
				elem := a2
				want := a3
				oldptr = mem64[pslot]
				t0:32 = mem32[cslot]
				movi @t1:32, 0x80000000
				if t0:32 >=u t1:32 then
					r0 = 0
					goto .done
				end
				t1:32 = t0:32
				t1:32 <<= 1
				if t1:32 <u want:32 then
					t1:32 = want:32
				end
				if t1:32 == 0 then
					t1:32 = 1
				end
				mem32[stack + frame.new_cap] = t1:32
				t0 *= elem
				mem64[stack + frame.old_bytes] = t0
				t1 *= elem
				mem64[stack + frame.new_bytes] = t1
				a0 := t1
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				mem64[stack + frame.new_ptr] = r0
				if oldptr ~= 0 then
					t0 = mem64[stack + frame.old_bytes]
					if t0 ~= 0 then
						a0 = mem64[stack + frame.new_ptr]
						a1 := oldptr
						a2 := t0
						invoke core._copy
					end
					a0 := oldptr
					a1 = mem64[stack + frame.old_bytes]
					invoke vm.free
				end
				t0 = mem64[stack + frame.new_ptr]
				mem64[pslot] = t0
				t1:32 = mem32[stack + frame.new_cap]
				mem32[cslot] = t1:32
				r0:32 = t1:32
				.done:
			end
			ret
		end

	// _cpu_ensure_pool(cdev: arg0) — lazily creates worker pool/scratch on first parallel use.
	// Honors deterministic (inline), max_workers==1 (inline, zero worker threads), or max_workers>0/auto.
	align 4
	_cpu_ensure_pool:
		do
			let cdev @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, locals(pdesc: pool.PoolDesc), align 16
				cdev := a0
				if cdev == 0 then
					goto .done
				end
				t0:32 = mem32[cdev + CpuDev.pool_init_done]
				if t0:32 ~= 0 then
					t1 = mem64[cdev + CpuDev.lds_mem]
					if t1 ~= 0 then
						goto .done
					end
					goto .alloc_scratch
				end
				// Deterministic mode or max_workers == 1: inline caller thread, zero worker threads.
				t0:32 = mem32[cdev + CpuDev.deterministic]
				if t0:32 ~= 0 then
					goto .inline
				end
				t0:32 = mem32[cdev + CpuDev.max_workers]
				if t0:32 == 1 then
					goto .inline
				end
				movi @a0, MAX_POOL_BYTES
				invoke vm.alloc_rw
				if r0 == 0 then
					goto .inline
				end
				mem64[cdev + CpuDev.pool_mem] = r0
				movi @t0, MAX_POOL_BYTES
				mem64[cdev + CpuDev.pool_bytes] = t0
				t1 = 0
				t0:32 = mem32[cdev + CpuDev.max_workers]
				mem32[stack + frame.pdesc + pool.PoolDesc.max_threads] = t0:32
				mem32[stack + frame.pdesc + pool.PoolDesc._pad0] = t1:32
				t0 = mem64[cdev + CpuDev.pool_mem]
				mem64[stack + frame.pdesc + pool.PoolDesc.mem] = t0
				t0 = mem64[cdev + CpuDev.pool_bytes]
				mem64[stack + frame.pdesc + pool.PoolDesc.mem_bytes] = t0
				t0 = mem64[cdev + CpuDev.thr_procs]
				mem64[stack + frame.pdesc + pool.PoolDesc.darwin_thr_procs] = t0
				a0 := cdev
				a0 += CpuDev.wpool
				addr_stack @a1, frame.pdesc
				invoke pool.init_desc
				mem32[cdev + CpuDev.num_threads] = r0:32
				goto .alloc_scratch
				.inline:
				t0:32 = 1
				mem32[cdev + CpuDev.num_threads] = t0:32
				.alloc_scratch:
				a0:32 = mem32[cdev + CpuDev.num_threads]
				if a0:32 == 0 then
					a0:32 = 1
				end
				movi @t0, WORKER_SCRATCH_BYTES
				a0 *= t0
				mem64[cdev + CpuDev.lds_bytes] = a0
				invoke vm.alloc_rw
				mem64[cdev + CpuDev.lds_mem] = r0
				if r0 == 0 then
					t0 = 0
					mem64[cdev + CpuDev.lds_bytes] = t0
				end
				t0:32 = 1
				mem32[cdev + CpuDev.pool_init_done] = t0:32
				.done:
			end
			ret
		end

	// ---- DriverOps Lifecycle & Memory ----

	align 4
	open:
		do
			let dev @ abi.s0, desc @ abi.s1, cdev @ abi.s2, mem_p @ abi.s3, need @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sc: u32, tc: u32, pc: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				desc := a1
				mem_p = mem64[desc + bt.DeviceDesc.mem]
				need = mem64[desc + bt.DeviceDesc.mem_bytes]
				if mem_p == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @t0, CpuDev.SIZE + 64
				if need <u t0 then
					r0 = bt.Status.OOM
					goto .done
				end

				// Align cdev to 16 bytes
				t1 := mem_p
				t1 += 15
				t1 &= -16
				cdev := t1
				a0 := cdev
				movi @a1, CpuDev.SIZE
				invoke core._zero

				// Record worker-pool / deterministic preferences (pool creation is lazy)
				t0:32 = mem32[desc + bt.DeviceDesc.max_workers]
				mem32[cdev + CpuDev.max_workers] = t0:32
				t0:32 = mem32[desc + bt.DeviceDesc.flags]
				t0:32 &= bt.DeviceFlags.DETERMINISTIC
				mem32[cdev + CpuDev.deterministic] = t0:32
				t0 = 0
				mem64[cdev + CpuDev.thr_procs] = t0
				t0 = mem64[desc + bt.DeviceDesc.user_ctx]
				if t0 ~= 0 then
					a0 = mem64[t0 + bt.DarwinCtx.magic]
					movi @a1, bt.DARWIN_CTX_MAGIC
					if a0 == a1 then
						t1 = mem64[t0 + bt.DarwinCtx.thread_procs]
						mem64[cdev + CpuDev.thr_procs] = t1
					end
				end

				// Initial dynamic table capacities honor DeviceDesc.max_* when > 0, else modest defaults
				t0:32 = mem32[desc + bt.DeviceDesc.max_slabs]
				if t0:32 == 0 then
					t0:32 = INITIAL_SLABS
				end
				mem32[stack + frame.sc] = t0:32
				t0:32 = mem32[desc + bt.DeviceDesc.max_textures]
				if t0:32 == 0 then
					t0:32 = INITIAL_TEXS
				end
				mem32[stack + frame.tc] = t0:32
				t0:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
				if t0:32 == 0 then
					t0:32 = INITIAL_PIPES
				end
				mem32[stack + frame.pc] = t0:32

				// Allocate vm.alloc_rw-backed growable slabs / textures / pipelines tables
				a0 := cdev
				a0 += CpuDev.slabs_ptr
				a1 := cdev
				a1 += CpuDev.slabs_cap
				movi @a2, CpuSlabRec.SIZE
				a3:32 = mem32[stack + frame.sc]
				invoke _table_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				a0 := cdev
				a0 += CpuDev.texs_ptr
				a1 := cdev
				a1 += CpuDev.texs_cap
				movi @a2, CpuTexRec.SIZE
				a3:32 = mem32[stack + frame.tc]
				invoke _table_grow
				if r0 == 0 then
					goto .fail_texs
				end
				a0 := cdev
				a0 += CpuDev.pipes_ptr
				a1 := cdev
				a1 += CpuDev.pipes_cap
				movi @a2, CpuPipeRec.SIZE
				a3:32 = mem32[stack + frame.pc]
				invoke _table_grow
				if r0 == 0 then
					goto .fail_pipes
				end
				goto .tables_ok
				.fail_pipes:
				t0:32 = mem32[cdev + CpuDev.texs_cap]
				movi @t1, CpuTexRec.SIZE
				t0 *= t1
				a0 = mem64[cdev + CpuDev.texs_ptr]
				a1 := t0
				invoke vm.free
				.fail_texs:
				t0:32 = mem32[cdev + CpuDev.slabs_cap]
				movi @t1, CpuSlabRec.SIZE
				t0 *= t1
				a0 = mem64[cdev + CpuDev.slabs_ptr]
				a1 := t0
				invoke vm.free
				r0 = bt.Status.OOM
				goto .done
				.tables_ok:

				movi @t0, VA_BASE
				mem64[cdev + CpuDev.next_va] = t0
				t0 = 1
				mem64[cdev + CpuDev.fence_seq] = t0
				mem32[cdev + CpuDev.gen_seq] = t0:32

				// Runtime CPU SIMD ISA detection; deterministic mode disables AVX2+FMA3 selection.
				invoke _detect_cpu_isa
				t0:32 = mem32[cdev + CpuDev.deterministic]
				if t0:32 ~= 0 then
					movi @r0:32, HOST_CPU_ISA
					movi @r1:32, 4
				end
				mem32[cdev + CpuDev.host_isa] = r0:32
				mem32[cdev + CpuDev.wave_width] = r1:32

				// Initialize shader helpers vtable (override BDA load/store with GPU-VA-aware slab resolver)
				a0 := cdev
				invoke cabi.init_helpers
				addr.near @t0, _cpu_bda_load
				mem64[cdev + CpuDev.hlp + cabi.CpuShaderHelpers.fn_bda_load] = t0
				addr.near @t0, _cpu_bda_store
				mem64[cdev + CpuDev.hlp + cabi.CpuShaderHelpers.fn_bda_store] = t0

				// Populate bt.Device
				t0:32 = bt.BackendKind.CPU
				mem32[dev + bt.Device.kind] = t0:32
				t0:32 = 0
				mem32[dev + bt.Device.lost] = t0:32
				mem64[dev + bt.Device.state] = cdev
				addr.near @t0, _check_handle
				mem64[dev + bt.Device.aux0] = t0
				r0 = bt.Status.OK

				.done:
			end
			ret
		end

	// _check_handle(dev: arg0, handle: arg1, expect_kind: arg2) -> Status (OK / STALE / INVALID / LOST)
	align 4
	_check_handle:
		do
			let dev @ abi.arg0, h @ abi.arg1, kind @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			if dev == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t0 = mem64[dev + bt.Device.state]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t1 := h
			t1 >>= 32 // gen
			h:32 = h:32 // id (zero-extended)
			if kind:32 == bt.ResKind.TEXTURE then
				if t1:32 == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				r0:32 = mem32[t0 + CpuDev.texs_cap]
				if h >=u r0 then
					r0 = bt.Status.STALE
					goto .done
				end
				r0 = mem64[t0 + CpuDev.texs_ptr]
				if r0 == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				movi @t0, CpuTexRec.SIZE
				t0 *= h
				r0 += t0
				t0:32 = mem32[r0 + CpuTexRec.gen]
				if t0:32 ~= t1:32 then
					r0 = bt.Status.STALE
					goto .done
				end
				r0 = bt.Status.OK
				goto .done
			elseif kind:32 == bt.ResKind.BUFFER then
				if t1:32 == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				if t1:32 == 1 then
					// Caller-slab-borrowed buffer (caller owns slab)
					r0 = bt.Status.OK
					goto .done
				end
				if t1:32 ~= 2 then
					r0 = bt.Status.STALE
					goto .done
				end
				if h == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				h -= 1 // CPU slab handles are 1-based
				r0:32 = mem32[t0 + CpuDev.slabs_cap]
				if h >=u r0 then
					r0 = bt.Status.STALE
					goto .done
				end
				r0 = mem64[t0 + CpuDev.slabs_ptr]
				if r0 == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				movi @t0, CpuSlabRec.SIZE
				t0 *= h
				r0 += t0
				t0:32 = mem32[r0 + CpuSlabRec.active]
				if t0:32 == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				r0 = bt.Status.OK
				goto .done
			elseif kind:32 == bt.ResKind.SLAB then
				if h == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				h -= 1 // CPU slab handles are 1-based
				r0:32 = mem32[t0 + CpuDev.slabs_cap]
				if h >=u r0 then
					r0 = bt.Status.STALE
					goto .done
				end
				r0 = mem64[t0 + CpuDev.slabs_ptr]
				if r0 == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				movi @t0, CpuSlabRec.SIZE
				t0 *= h
				r0 += t0
				t0:32 = mem32[r0 + CpuSlabRec.active]
				if t0:32 == 0 then
					r0 = bt.Status.STALE
					goto .done
				end
				r0 = bt.Status.OK
				goto .done
			end
			r0 = bt.Status.INVALID
			.done:
			ret
		end

	// faults_ptr(dev: arg0) -> *CpuFaults (or 0 if invalid)
	align 4
	faults_ptr:
		do
			let dev @ abi.arg0, r0 @ abi.ret0
			if dev == 0 then
				r0 = 0
				ret
			end
			r0 = mem64[dev + bt.Device.state]
			if r0 == 0 then
				ret
			end
			r0 += CpuDev.faults
			ret
		end

	// recover(dev: arg0) -> Status.OK / Status.INVALID
	// Clears Device.lost, transient VAPOR faults, and transient command/pass state so rendering resumes cleanly!
	align 4
	recover:
		do
			let dev @ abi.s0, cdev @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				cdev = mem64[dev + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = 0
				mem32[dev + bt.Device.lost] = t0:32
				mem32[cdev + CpuDev.faults + CpuFaults.inject_mask] = t0:32
				mem32[cdev + CpuDev.faults + CpuFaults.inject_err] = t0:32
				mem32[cdev + CpuDev.faults + CpuFaults.crash_at_submit] = t0:32
				// Reset transient command & render-pass state cleanly (keep growable bin backing allocations!)
				t0:32 = 0
				mem32[cdev + CpuDev.bin + CpuPassBin.tris_slots] = t0:32
				mem32[cdev + CpuDev.bin + CpuPassBin.states_len] = t0:32
				mem32[cdev + CpuDev.bin + CpuPassBin.draws_len] = t0:32
				mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len] = t0:32
				a0 := cdev
				a0 += CpuDev.cmd
				movi @a1, CpuCmdState.SIZE
				invoke core._zero
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.recover_count]
				t0:32 += 1
				mem32[cdev + CpuDev.faults + CpuFaults.recover_count] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	close:
		do
			let dev @ abi.s0, cdev @ abi.s1, slabs @ abi.s2, i @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				dev := a0
				cdev = mem64[dev + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				// Destroy worker pool & free worker stacks ONLY if lazily initialized
				t0:32 = mem32[cdev + CpuDev.pool_init_done]
				if t0:32 ~= 0 then
					a0 := cdev
					a0 += CpuDev.wpool
					invoke pool.destroy
					a0 = mem64[cdev + CpuDev.pool_mem]
					if a0 ~= 0 then
						a1 = mem64[cdev + CpuDev.pool_bytes]
						invoke vm.free
						t0 = 0
						mem64[cdev + CpuDev.pool_mem] = t0
					end
				end
				// Free per-worker compute LDS arena & dynamic pass-binning buffers
				a0 := cdev
				invoke _free_pass_bin
				a0 = mem64[cdev + CpuDev.lds_mem]
				if a0 ~= 0 then
					a1 = mem64[cdev + CpuDev.lds_bytes]
					invoke vm.free
					t0 = 0
					mem64[cdev + CpuDev.lds_mem] = t0
				end
				// Free any leaked slabs
				slabs = mem64[cdev + CpuDev.slabs_ptr]
				i = 0
				.cl_sl_lp:
				t0:32 = mem32[cdev + CpuDev.slabs_cap]
				if i >=u t0 then
					goto .cl_sl_dn
				end
				t0 := i
				t0 <<= 5
				t0 += slabs
				a0:32 = mem32[t0 + CpuSlabRec.active]
				if a0:32 ~= 0 then
					a0 = mem64[t0 + CpuSlabRec.cpu_va]
					a1 = mem64[t0 + CpuSlabRec.size]
					if a0 ~= 0 then
						invoke vm.free
					end
					t0 := i
					t0 <<= 5
					t0 += slabs
					a0:32 = 0
					mem32[t0 + CpuSlabRec.active] = a0:32
				end
				i += 1
				goto .cl_sl_lp
				.cl_sl_dn:
				// Free dynamically grown resource tables
				a0 = mem64[cdev + CpuDev.slabs_ptr]
				if a0 ~= 0 then
					t0:32 = mem32[cdev + CpuDev.slabs_cap]
					movi @t1, CpuSlabRec.SIZE
					t0 *= t1
					a1 := t0
					invoke vm.free
				end
				a0 = mem64[cdev + CpuDev.texs_ptr]
				if a0 ~= 0 then
					t0:32 = mem32[cdev + CpuDev.texs_cap]
					movi @t1, CpuTexRec.SIZE
					t0 *= t1
					a1 := t0
					invoke vm.free
				end
				a0 = mem64[cdev + CpuDev.pipes_ptr]
				if a0 ~= 0 then
					t0:32 = mem32[cdev + CpuDev.pipes_cap]
					movi @t1, CpuPipeRec.SIZE
					t0 *= t1
					a1 := t0
					invoke vm.free
				end
				t0 = 0
				mem64[dev + bt.Device.state] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	caps:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, cdev @ abi.s0, out @ abi.s1
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				cdev = mem64[a0 + bt.Device.state]
				out := a1
				a0 := out
				a1 = bt.Caps.SIZE
				invoke core._zero
				t0:32 = bt.BackendKind.CPU
				mem32[out + bt.Caps.kind] = t0:32
				movi @t0:32, 0x53415048 // "SAPH"
				mem32[out + bt.Caps.vendor_id] = t0:32
				t0:32 = mem32[cdev + CpuDev.host_isa]
				mem32[out + bt.Caps.device_id] = t0:32
				movi @t0:32, features.CPU
				mem32[out + bt.Caps.flags] = t0:32
				movi @t0, 0x100000000 // 4 GiB virtual address space
				mem64[out + bt.Caps.vram_bytes] = t0
				movi @t0, 1000000000
				mem64[out + bt.Caps.clock_hz] = t0
				t0:32 = mem32[cdev + CpuDev.wave_width]
				mem32[out + bt.Caps.wave_size] = t0:32
				t0:32 = 1024
				mem32[out + bt.Caps.max_wg_size] = t0:32
				t0:32 = 4
				mem32[out + bt.Caps.max_mrts] = t0:32
				t0:32 = 256
				mem32[out + bt.Caps.max_push_bytes] = t0:32
				t0:32 = 16
				mem32[out + bt.Caps.min_buf_align] = t0:32
				mem32[out + bt.Caps.tex_pitch_align] = t0:32
				mem32[out + bt.Caps.shader_align] = t0:32
				t0:32 = 1
				mem32[out + bt.Caps.max_anisotropy] = t0:32
				r0 = bt.Status.OK
			end
			ret
		end

	align 4
	alloc_slab:
		do
			let cdev @ abi.s0, sz @ abi.s1, mem_k @ abi.s2, out @ abi.s3, i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a3 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[a0 + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[a0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sz := a1
				mem_k:32 = a2:32
				out := a3
				// Check VAPOR injected alloc fault
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t0:32 &= FAULT_ALLOC
				if t0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					r0 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.OOM
					end
					goto .done
				end
				if sz == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @t0, MAX_SLAB_BYTES
				if sz >u t0 then
					r0 = bt.Status.OOM
					goto .done
				end
				// Page-align size to 4096
				sz += 4095
				sz &= -4096
				// Find free slab slot (grow dynamically on exhaustion, zero cap)
				i = 0
				.as_lp:
				t1 = mem64[cdev + CpuDev.slabs_ptr]
				a0:32 = mem32[cdev + CpuDev.slabs_cap]
				if i <u a0 then
					t0 := i
					t0 <<= 5
					t0 += t1
					a0:32 = mem32[t0 + CpuSlabRec.active]
					if a0:32 == 0 then
						goto .found
					end
					i += 1
					goto .as_lp
				end
				a0 := cdev
				a0 += CpuDev.slabs_ptr
				a1 := cdev
				a1 += CpuDev.slabs_cap
				movi @a2, CpuSlabRec.SIZE
				a3:32 = mem32[cdev + CpuDev.slabs_cap]
				a3:32 += 1
				invoke _table_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				goto .as_lp

				.found:
				a0 := sz
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t1 = mem64[cdev + CpuDev.slabs_ptr]
				t0 := i
				t0 <<= 5
				t0 += t1
				mem64[t0 + CpuSlabRec.cpu_va] = r0
				mem64[t0 + CpuSlabRec.size] = sz
				t1 = mem64[cdev + CpuDev.next_va]
				mem64[out + bt.Slab.cpu_va] = r0
				mem64[t0 + CpuSlabRec.gpu_va] = t1
				a0 := t1
				a0 += sz
				a0 += 4095
				a0 &= -4096
				mem64[cdev + CpuDev.next_va] = a0
				a0:32 = 1
				mem32[t0 + CpuSlabRec.active] = a0:32

				mem64[out + bt.Slab.gpu_va] = t1
				mem64[out + bt.Slab.size] = sz
				a0:32 = i:32
				a0:32 += 1
				mem32[out + bt.Slab.handle] = a0:32
				a0:32 = 0
				mem32[out + bt.Slab.aux] = a0:32
				mem32[out + bt.Slab.mem] = mem_k:32
				mem32[out + bt.Slab.tag] = a0:32
				mem64[out + bt.Slab.owner] = cdev
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.active_slabs]
				t0:32 += 1
				mem32[cdev + CpuDev.faults + CpuFaults.active_slabs] = t0:32
				r0 = bt.Status.OK

				.done:
			end
			ret
		end

	align 4
	free_slab:
		do
			let cdev @ abi.s0, sl @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cdev = mem64[a0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sl := a1
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				t0:32 = mem32[sl + bt.Slab.handle]
				if t0:32 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				t0:32 -= 1
				a0:32 = mem32[cdev + CpuDev.slabs_cap]
				if t0:32 <u a0:32 then
					t0 <<= 5
					t1 = mem64[cdev + CpuDev.slabs_ptr]
					t0 += t1
					a0:32 = mem32[t0 + CpuSlabRec.active]
					if a0:32 ~= 0 then
						a0 = mem64[t0 + CpuSlabRec.cpu_va]
						a1 = mem64[t0 + CpuSlabRec.size]
						t1:32 = 0
						mem32[t0 + CpuSlabRec.active] = t1:32
						t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.active_slabs]
						if t1:32 >u 0 then
							t1:32 -= 1
							mem32[cdev + CpuDev.faults + CpuFaults.active_slabs] = t1:32
						end
						if a0 ~= 0 then
							// Scrub any active CpuCmdState pointers inside [a0, a0 + a1) before unmapping (prevents mid-pass UAF!)
							a2 := a0
							a2 += a1
							a3 := cdev
							a3 += CpuDev.cmd + CpuCmdState.color_ptr
							t0 = 0
							while t0 <u 4 do
								t1 = mem64[a3 + t0 * 8]
								if t1 >=u a0 then
									if t1 <u a2 then
										t1 = 0
										mem64[a3 + t0 * 8] = t1
									end
								end
								t0 += 1
							end
							t1 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
							if t1 >=u a0 then
								if t1 <u a2 then
									t1 = 0
									mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr] = t1
								end
							end
							a3 := cdev
							a3 += CpuDev.cmd + CpuCmdState.tex_descs
							t0 = 0
							while t0 <u 16 do
								t1 = mem64[a3 + cabi.CpuTexDesc.data_ptr]
								if t1 >=u a0 then
									if t1 <u a2 then
										t1 = 0
										mem64[a3 + cabi.CpuTexDesc.data_ptr] = t1
									end
								end
								a3 += cabi.CpuTexDesc.SIZE
								t0 += 1
							end
							invoke vm.free
						end
					end
				end
				t0 = 0
				mem64[sl + bt.Slab.gpu_va] = t0
				mem64[sl + bt.Slab.cpu_va] = t0
				mem64[sl + bt.Slab.size] = t0
				mem32[sl + bt.Slab.handle] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	sync_host:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.OK
			ret
		end

	align 4
	new_buffer:
		do
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, cdev @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(sl: bt.Slab), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[a0 + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				dev := a0
				desc := a1
				out := a2
				cdev = mem64[dev + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := out
				a1 = bt.Buffer.SIZE
				invoke core._zero

				// Sub-allocate from caller slab if provided, else allocate dedicated slab
				t0 = mem64[desc + bt.BufferDesc.slab]
				if t0 ~= 0 then
					t1 = mem64[t0 + bt.Slab.gpu_va]
					mem64[out + bt.Buffer.gpu_va] = t1
					t1 = mem64[t0 + bt.Slab.cpu_va]
					mem64[out + bt.Buffer.cpu_va] = t1
					t1 = mem64[desc + bt.BufferDesc.size]
					mem64[out + bt.Buffer.size] = t1
					t1:32 = mem32[desc + bt.BufferDesc.mem]
					mem32[out + bt.Buffer.mem] = t1:32
					t1:32 = 0
					mem32[out + bt.Buffer.handle + bt.Handle.id] = t1:32
					t1:32 = 1
					mem32[out + bt.Buffer.handle + bt.Handle.gen] = t1:32
				else
					a0 := dev
					a1 = mem64[desc + bt.BufferDesc.size]
					a2:32 = mem32[desc + bt.BufferDesc.mem]
					addr_stack @a3, frame.sl
					invoke alloc_slab
					if r0 ~= bt.Status.OK then
						goto .done
					end
					t0 = mem64[stack + frame.sl + bt.Slab.gpu_va]
					mem64[out + bt.Buffer.gpu_va] = t0
					t0 = mem64[stack + frame.sl + bt.Slab.cpu_va]
					mem64[out + bt.Buffer.cpu_va] = t0
					t0 = mem64[desc + bt.BufferDesc.size]
					mem64[out + bt.Buffer.size] = t0
					t0:32 = mem32[desc + bt.BufferDesc.mem]
					mem32[out + bt.Buffer.mem] = t0:32
					t0:32 = mem32[stack + frame.sl + bt.Slab.handle]
					mem32[out + bt.Buffer.handle + bt.Handle.id] = t0:32
					t0:32 = 2 // driver-owned slab
					mem32[out + bt.Buffer.handle + bt.Handle.gen] = t0:32
				end

				t0 = mem64[desc + bt.BufferDesc.init_data]
				t1 = mem64[desc + bt.BufferDesc.init_bytes]
				if t0 ~= 0 then
					if t1 ~= 0 then
						a0 = mem64[out + bt.Buffer.cpu_va]
						a1 := t0
						a2 := t1
						invoke core._copy
					end
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	free_buffer:
		do
			let dev @ abi.s0, buf @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(sl: bt.Slab), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[a0 + bt.Device.state]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				buf := a1
				t0:32 = mem32[buf + bt.Buffer.handle + bt.Handle.gen]
				if t0:32 == 2 then
					t0:32 = mem32[buf + bt.Buffer.handle + bt.Handle.id]
					mem32[stack + frame.sl + bt.Slab.handle] = t0:32
					a0 := dev
					addr_stack @a1, frame.sl
					invoke free_slab
				end
				a0 := buf
				a1 = bt.Buffer.SIZE
				invoke core._zero
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	new_texture:
		do
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, cdev @ abi.s3, i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sl: bt.Slab, pitch: u32, bytes: u64, own: u32, mips: u32, depth: u32, slice_pitch: u64, samples: u32, layers: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[a0 + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				dev := a0
				desc := a1
				out := a2
				cdev = mem64[dev + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := out
				a1 = bt.Texture.SIZE
				invoke core._zero

				// Check VAPOR injected texture fault
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t0:32 &= FAULT_TEXTURE
				if t0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					r0 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.OOM
					end
					goto .done
				end

				// Validate width & height (1..MAX_TEX_DIM)
				t0:32 = mem32[desc + bt.TextureDesc.width]
				t1:32 = mem32[desc + bt.TextureDesc.height]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @a0:32, MAX_TEX_DIM
				if t0:32 >u a0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1:32 >u a0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Validate depth (0 or 1 = 2D, > 1 = 3D volume; 1..MAX_TEX_DIM)
				t0:32 = mem32[desc + bt.TextureDesc.depth]
				if t0:32 == 0 then
					t0:32 = 1
				end
				if t0:32 >u a0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem32[stack + frame.depth] = t0:32

				// Validate samples (0 or 1 = single-sample; 2 or 4 = MSAA) and layers (0 or 1 = single layer)
				t0:32 = mem32[desc + bt.TextureDesc.samples]
				if t0:32 == 0 then
					t0:32 = 1
				end
				if t0:32 ~= 1 then
					if t0:32 ~= 2 then
						if t0:32 ~= 4 then
							r0 = bt.Status.INVALID
							goto .done
						end
					end
				end
				mem32[stack + frame.samples] = t0:32
				t1:32 = mem32[desc + bt.TextureDesc.layers]
				if t1:32 == 0 then
					t1:32 = 1
				end
				mem32[stack + frame.layers] = t1:32

				// Resolve mip count (0 -> 1, 0xFFFFFFFF -> full chain, clamped to 1..full)
				a0:32 = mem32[desc + bt.TextureDesc.width]
				a1:32 = mem32[desc + bt.TextureDesc.height]
				a2:32 = mem32[desc + bt.TextureDesc.mip_levels]
				invoke core.resolve_mip_levels
				mem32[stack + frame.mips] = r0:32

				// Reject unsupported block formats (BC6H_UF16 is not decoded on CPU)
				a0:32 = mem32[desc + bt.TextureDesc.format]
				if a0:32 == bt.Format.BC6H_UF16 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				// Compute mip-0 pitch = align16(blocks_w_or_w * bpp), bytes = full linear mip chain when mips > 1
				invoke core.format_info
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				i:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				r0:32 = mem8[r0 + bt.FormatInfo.block_width]
				r0:32 -= 1
				t0:32 = mem32[desc + bt.TextureDesc.width]
				t1:32 = mem32[desc + bt.TextureDesc.height]
				if r0:32 ~= 0 then
					t0:32 += 3
					t0:32 >>= 2
					t1:32 += 3
					t1:32 >>= 2
				end
				t0 *= i
				t0 += 15
				t0 &= -16
				mem32[stack + frame.pitch] = t0:32
				// slice_pitch = pitch * rows (64-bit math; reject u32 overflow)
				t1 *= t0
				movi @a0, 0xFFFFFFFF
				if t1 >u a0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem64[stack + frame.slice_pitch] = t1
				// MSAA (samples > 1): sample-major planes (slice_pitch * samples), force single mip
				t1:32 = mem32[stack + frame.samples]
				if t1:32 >u 1 then
					a1:32 = 1
					mem32[stack + frame.mips] = a1:32
					a0 = mem64[stack + frame.slice_pitch]
					a0 *= t1
					t0:32 = mem32[stack + frame.layers]
					a0 *= t0
					mem64[stack + frame.bytes] = a0
				else
					// 3D volume (depth > 1): allocate slice_pitch * depth (64-bit), force single mip
					t1:32 = mem32[stack + frame.depth]
					if t1:32 >u 1 then
						a1:32 = 1
						mem32[stack + frame.mips] = a1:32
						a0 = mem64[stack + frame.slice_pitch]
						a0 *= t1
						mem64[stack + frame.bytes] = a0
					else
						t1:32 = mem32[stack + frame.mips]
						if t1:32 >u 1 then
							a0:32 = mem32[desc + bt.TextureDesc.format]
							a1:32 = mem32[desc + bt.TextureDesc.width]
							a2:32 = mem32[desc + bt.TextureDesc.height]
							a3 := t1
							a3 <<= 32
							a3 |= 16
							invoke core.linear_mip_total_bytes
							if r0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0:32 = mem32[stack + frame.layers]
							r0 *= t0
							mem64[stack + frame.bytes] = r0
						else
							a0 = mem64[stack + frame.slice_pitch]
							t0:32 = mem32[stack + frame.layers]
							a0 *= t0
							mem64[stack + frame.bytes] = a0
						end
					end
				end

				// Find free texture slot (grow dynamically on exhaustion, zero cap)
				i = 0
				.nt_lp:
				t1 = mem64[cdev + CpuDev.texs_ptr]
				a0:32 = mem32[cdev + CpuDev.texs_cap]
				if i <u a0 then
					movi @t0, CpuTexRec.SIZE
					t0 *= i
					t0 += t1
					a0:32 = mem32[t0 + CpuTexRec.gen]
					if a0:32 == 0 then
						goto .t_found
					end
					i += 1
					goto .nt_lp
				end
				a0 := cdev
				a0 += CpuDev.texs_ptr
				a1 := cdev
				a1 += CpuDev.texs_cap
				movi @a2, CpuTexRec.SIZE
				a3:32 = mem32[cdev + CpuDev.texs_cap]
				a3:32 += 1
				invoke _table_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				goto .nt_lp

				.t_found:
				t0 = mem64[desc + bt.TextureDesc.slab]
				if t0 ~= 0 then
					t1 = mem64[t0 + bt.Slab.gpu_va]
					mem64[stack + frame.sl + bt.Slab.gpu_va] = t1
					t1 = mem64[t0 + bt.Slab.cpu_va]
					mem64[stack + frame.sl + bt.Slab.cpu_va] = t1
					t1:32 = 0
					mem32[stack + frame.own] = t1:32
				else
					a0 := dev
					a1 = mem64[stack + frame.bytes]
					a2:32 = mem32[desc + bt.TextureDesc.mem]
					addr_stack @a3, frame.sl
					invoke alloc_slab
					if r0 ~= bt.Status.OK then
						goto .done
					end
					t1:32 = mem32[stack + frame.sl + bt.Slab.handle]
					mem32[stack + frame.own] = t1:32
				end

				// Populate CpuTexRec[i]
				t1 = mem64[cdev + CpuDev.texs_ptr]
				movi @t0, CpuTexRec.SIZE
				t0 *= i
				t0 += t1
				a0 = mem64[stack + frame.sl + bt.Slab.gpu_va]
				mem64[t0 + CpuTexRec.gpu_va] = a0
				mem64[out + bt.Texture.gpu_va] = a0
				a0 = mem64[stack + frame.sl + bt.Slab.cpu_va]
				mem64[t0 + CpuTexRec.cpu_va] = a0
				mem64[out + bt.Texture.cpu_va] = a0
				a0:32 = mem32[desc + bt.TextureDesc.width]
				mem32[t0 + CpuTexRec.width] = a0:32
				mem32[out + bt.Texture.width] = a0:32
				a0:32 = mem32[desc + bt.TextureDesc.height]
				mem32[t0 + CpuTexRec.height] = a0:32
				mem32[out + bt.Texture.height] = a0:32
				a0:32 = mem32[stack + frame.pitch]
				mem32[t0 + CpuTexRec.pitch] = a0:32
				mem32[out + bt.Texture.pitch] = a0:32
				a0:32 = mem32[desc + bt.TextureDesc.format]
				mem32[t0 + CpuTexRec.format] = a0:32
				mem32[out + bt.Texture.format] = a0:32
				a0:32 = mem32[desc + bt.TextureDesc.wrap]
				a0:32 &= 1
				a1:32 = mem32[stack + frame.mips]
				a1:32 <<= 16
				a0:32 |= a1:32
				mem32[t0 + CpuTexRec.wrap] = a0:32
				a0:32 = mem32[desc + bt.TextureDesc.filter]
				mem32[t0 + CpuTexRec.filter] = a0:32
				a0:32 = mem32[stack + frame.depth]
				mem32[t0 + CpuTexRec.depth] = a0:32
				a0 = mem64[stack + frame.slice_pitch]
				mem32[t0 + CpuTexRec.slice_pitch] = a0:32
				a0:32 = mem32[stack + frame.samples]
				mem32[t0 + CpuTexRec.samples] = a0:32
				a0:32 = mem32[stack + frame.layers]
				mem32[t0 + CpuTexRec.layers] = a0:32
				a0:32 = mem32[stack + frame.own]
				mem32[t0 + CpuTexRec.slab_o] = a0:32
				a0:32 = mem32[cdev + CpuDev.gen_seq]
				a0:32 += 1
				mem32[cdev + CpuDev.gen_seq] = a0:32
				mem32[t0 + CpuTexRec.gen] = a0:32
				mem32[out + bt.Texture.handle + bt.Handle.id] = i:32
				mem32[out + bt.Texture.handle + bt.Handle.gen] = a0:32
				a0:32 = mem32[desc + bt.TextureDesc.mem]
				mem32[out + bt.Texture.mem] = a0:32
				a0:32 = mem32[stack + frame.mips]
				mem32[out + bt.Texture.mip_levels] = a0:32
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.active_texs]
				t0:32 += 1
				mem32[cdev + CpuDev.faults + CpuFaults.active_texs] = t0:32
				r0 = bt.Status.OK

				.done:
			end
			ret
		end

	align 4
	free_texture:
		do
			let dev @ abi.s0, tex @ abi.s1, cdev @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sl: bt.Slab), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				tex := a1
				cdev = mem64[dev + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				t0:32 = mem32[tex + bt.Texture.handle + bt.Handle.id]
				a0:32 = mem32[tex + bt.Texture.handle + bt.Handle.gen]
				if a0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.texs_cap]
					if t0:32 <u t1:32 then
						movi @t1, CpuTexRec.SIZE
						t1 *= t0
						t0 = mem64[cdev + CpuDev.texs_ptr]
						t0 += t1
						t1:32 = mem32[t0 + CpuTexRec.gen]
						if t1:32 == a0:32 then
							a0:32 = mem32[t0 + CpuTexRec.slab_o]
							t1:32 = 0
							mem32[t0 + CpuTexRec.gen] = t1:32
							mem32[t0 + CpuTexRec.slab_o] = t1:32
							t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.active_texs]
							if t1:32 >u 0 then
								t1:32 -= 1
								mem32[cdev + CpuDev.faults + CpuFaults.active_texs] = t1:32
							end
							if a0:32 ~= 0 then
								mem32[stack + frame.sl + bt.Slab.handle] = a0:32
								a0 := dev
								addr_stack @a1, frame.sl
								invoke free_slab
							end
						end
					end
				end
				a0 := tex
				a1 = bt.Texture.SIZE
				invoke core._zero
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// ---- Pipelines ----

	align 4
	new_compute:
		do
			let cdev @ abi.s0, desc @ abi.s1, out @ abi.s2, i @ abi.s3, pr @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[a0 + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[a0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				desc := a1
				out := a2
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t0:32 &= FAULT_PIPELINE
				if t0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					r0 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.INVALID
					end
					goto .done
				end
				// Flush any queued pass draws before growing/relocating the pipes table
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				// Find free pipeline slot (grow dynamically on exhaustion, zero cap)
				i = 0
				.p_scan:
				t1 = mem64[cdev + CpuDev.pipes_ptr]
				a0:32 = mem32[cdev + CpuDev.pipes_cap]
				if i <u a0 then
					movi @t0, CpuPipeRec.SIZE
					t0 *= i
					t0 += t1
					a0:32 = mem32[t0 + CpuPipeRec.gen]
					if a0:32 == 0 then
						pr := t0
						goto .p_found
					end
					i += 1
					goto .p_scan
				end
				a0 := cdev
				a0 += CpuDev.pipes_ptr
				a1 := cdev
				a1 += CpuDev.pipes_cap
				movi @a2, CpuPipeRec.SIZE
				a3:32 = mem32[cdev + CpuDev.pipes_cap]
				a3:32 += 1
				invoke _table_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				goto .p_scan

				.p_found:
				a0 := pr
				movi @a1, CpuPipeRec.SIZE
				invoke core._zero
				a0 := cdev
				a1 := desc
				a1 += bt.ComputeDesc.prog
				a2 := pr
				a2 += CpuPipeRec.vs
				invoke _resolve_prog
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0:32 = 1 // compute
				mem32[pr + CpuPipeRec.kind] = t0:32
				t0:32 = mem32[cdev + CpuDev.gen_seq]
				t0:32 += 1
				mem32[cdev + CpuDev.gen_seq] = t0:32
				mem32[pr + CpuPipeRec.gen] = t0:32
				mem32[out + bt.Handle.id] = i:32
				mem32[out + bt.Handle.gen] = t0:32
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.active_pipes]
				t0:32 += 1
				mem32[cdev + CpuDev.faults + CpuFaults.active_pipes] = t0:32
				r0 = bt.Status.OK

				.done:
			end
			ret
		end

	align 4
	new_gfx:
		do
			let cdev @ abi.s0, desc @ abi.s1, out @ abi.s2, i @ abi.s3, pr @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dev: u64, ctmp: bt.Caps, tsig: bt.TargetSignature, cfmts: u32[4]), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem64[stack + frame.dev] = a0
				t0:32 = mem32[a0 + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[a0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				desc := a1
				out := a2
				// Validate extended graphics state against CPU device capabilities
				t0 = mem64[desc + bt.GfxDesc.state_ex]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.dev]
					addr_stack @a1, frame.ctmp
					invoke caps
					addr_stack @a0, frame.ctmp
					a1 := desc
					a2 = 0
					invoke core.validate_gfx_desc
					if r0 ~= bt.Status.OK then
						goto .done
					end
				end
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t0:32 &= FAULT_PIPELINE
				if t0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					r0 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.INVALID
					end
					goto .done
				end
				// Flush any queued pass draws before growing/relocating the pipes table
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				// Find free pipeline slot (grow dynamically on exhaustion, zero cap)
				i = 0
				.p_scan:
				t1 = mem64[cdev + CpuDev.pipes_ptr]
				a0:32 = mem32[cdev + CpuDev.pipes_cap]
				if i <u a0 then
					movi @t0, CpuPipeRec.SIZE
					t0 *= i
					t0 += t1
					a0:32 = mem32[t0 + CpuPipeRec.gen]
					if a0:32 == 0 then
						pr := t0
						goto .p_found
					end
					i += 1
					goto .p_scan
				end
				a0 := cdev
				a0 += CpuDev.pipes_ptr
				a1 := cdev
				a1 += CpuDev.pipes_cap
				movi @a2, CpuPipeRec.SIZE
				a3:32 = mem32[cdev + CpuDev.pipes_cap]
				a3:32 += 1
				invoke _table_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				goto .p_scan

				.p_found:
				a0 := pr
				movi @a1, CpuPipeRec.SIZE
				invoke core._zero
				a0 := cdev
				a1 := desc
				a1 += bt.GfxDesc.vs
				a2 := pr
				a2 += CpuPipeRec.vs
				invoke _resolve_prog
				if r0 ~= bt.Status.OK then
					goto .done
				end
				a0 := cdev
				a1 := desc
				a1 += bt.GfxDesc.fs
				a2 := pr
				a2 += CpuPipeRec.fs
				invoke _resolve_prog
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0:32 = 2 // gfx
				mem32[pr + CpuPipeRec.kind] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 0]
				mem32[pr + CpuPipeRec.color_fmt + 0] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 4]
				mem32[pr + CpuPipeRec.color_fmt + 4] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 8]
				mem32[pr + CpuPipeRec.color_fmt + 8] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 12]
				mem32[pr + CpuPipeRec.color_fmt + 12] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_count]
				if t0:32 == 0 then
					t0:32 = 1
				end
				mem32[pr + CpuPipeRec.color_count] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
				mem32[pr + CpuPipeRec.depth_fmt] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.topology]
				mem32[pr + CpuPipeRec.topology] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.cull]
				mem32[pr + CpuPipeRec.cull] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.front]
				mem32[pr + CpuPipeRec.front] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.blend]
				mem32[pr + CpuPipeRec.blend] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_cmp]
				mem32[pr + CpuPipeRec.depth_cmp] = t0:32
				// DepthWrite.AUTO rule: write_en = (depth_fmt != NONE) && (depth_write != OFF) && ((flags & DEPTH_NO_WRITE) == 0)
				t0:32 = 0
				t1:32 = mem32[desc + bt.GfxDesc.depth_fmt]
				if t1:32 ~= bt.Format.NONE then
					t1:32 = mem32[desc + bt.GfxDesc.depth_write]
					if t1:32 ~= bt.DepthWrite.OFF then
						t1:32 = mem32[desc + bt.GfxDesc.flags]
						t1:32 &= bt.GfxFlags.DEPTH_NO_WRITE
						if t1:32 == 0 then
							t0:32 = 1
						end
					end
				end
				mem32[pr + CpuPipeRec.depth_write] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.vb_stride]
				if t0:32 == 0 then
					t0:32 = 48
				end
				mem32[pr + CpuPipeRec.vb_stride] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_bias_const]
				mem32[pr + CpuPipeRec.depth_bias_const] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_bias_slope]
				mem32[pr + CpuPipeRec.depth_bias_slope] = t0:32

				// Extract canonical TargetSignature (supports depth-only passes & GfxStateEx)
				a0 := desc
				addr_stack @a1, frame.tsig
				addr_stack @a2, frame.cfmts
				a3 = 4
				invoke core.extract_target_signature
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0:32 = mem32[stack + frame.tsig + bt.TargetSignature.color_count]
				mem32[pr + CpuPipeRec.color_count] = t0:32
				t0:32 = mem32[stack + frame.cfmts + 0]
				mem32[pr + CpuPipeRec.color_fmt + 0] = t0:32
				t0:32 = mem32[stack + frame.cfmts + 4]
				mem32[pr + CpuPipeRec.color_fmt + 4] = t0:32
				t0:32 = mem32[stack + frame.cfmts + 8]
				mem32[pr + CpuPipeRec.color_fmt + 8] = t0:32
				t0:32 = mem32[stack + frame.cfmts + 12]
				mem32[pr + CpuPipeRec.color_fmt + 12] = t0:32
				t0:32 = mem32[stack + frame.tsig + bt.TargetSignature.depth_fmt]
				mem32[pr + CpuPipeRec.depth_fmt] = t0:32
				t0:32 = mem32[stack + frame.tsig + bt.TargetSignature.stencil_fmt]
				mem32[pr + CpuPipeRec.stencil_fmt] = t0:32
				t0:32 = mem32[stack + frame.tsig + bt.TargetSignature.samples]
				if t0:32 == 0 then
					t0:32 = 1
				end
				mem32[pr + CpuPipeRec.samples] = t0:32
				if t0:32 >u 1 then
					t1:32 = 1
					mem32[pr + CpuPipeRec.has_ext] = t1:32
				end
				t0:32 = mem32[stack + frame.tsig + bt.TargetSignature.view_mask]
				mem32[pr + CpuPipeRec.view_mask] = t0:32

				// Copy optional GfxStateEx sub-structs by value into CpuPipeRec
				t0 = mem64[desc + bt.GfxDesc.state_ex]
				if t0 ~= 0 then
					t1:32 = mem32[t0 + bt.GfxStateEx.dynamic_mask]
					mem32[pr + CpuPipeRec.dynamic_mask] = t1:32
					// StencilState
					a1 = mem64[t0 + bt.GfxStateEx.stencil_ptr]
					if a1 ~= 0 then
						a0 := pr
						a0 += CpuPipeRec.stencil
						movi @a2, bt.StencilState.SIZE
						invoke core._copy
						t0 = mem64[desc + bt.GfxDesc.state_ex]
						t1:32 = mem32[pr + CpuPipeRec.stencil + bt.StencilState.enable]
						if t1:32 ~= 0 then
							t1:32 = 1
							mem32[pr + CpuPipeRec.has_ext] = t1:32
						end
					end
					// BlendState (copy up to 4 BlendTarget entries + static const_r/g/b/a)
					a1 = mem64[t0 + bt.GfxStateEx.blend_ptr]
					if a1 ~= 0 then
						t1:32 = mem32[a1 + bt.BlendState.const_r]
						mem32[pr + CpuPipeRec.blend_const + 0] = t1:32
						t1:32 = mem32[a1 + bt.BlendState.const_g]
						mem32[pr + CpuPipeRec.blend_const + 4] = t1:32
						t1:32 = mem32[a1 + bt.BlendState.const_b]
						mem32[pr + CpuPipeRec.blend_const + 8] = t1:32
						t1:32 = mem32[a1 + bt.BlendState.const_a]
						mem32[pr + CpuPipeRec.blend_const + 12] = t1:32
						a2:32 = mem32[a1 + bt.BlendState.target_count]
						if a2:32 >u 4 then
							a2:32 = 4
						end
						mem32[pr + CpuPipeRec.blend_count] = a2:32
						if a2:32 ~= 0 then
							a1 = mem64[a1 + bt.BlendState.targets_ptr]
							if a1 ~= 0 then
								a0 := pr
								a0 += CpuPipeRec.blend_targets
								movi @t1, bt.BlendTarget.SIZE
								a2 *= t1
								invoke core._copy
								t1:32 = 1
								mem32[pr + CpuPipeRec.has_ext] = t1:32
							end
						end
						t0 = mem64[desc + bt.GfxDesc.state_ex]
					end
					// RasterState
					a1 = mem64[t0 + bt.GfxStateEx.raster_ptr]
					if a1 ~= 0 then
						t1:32 = mem32[a1 + bt.RasterState.cull]
						if t1:32 ~= 0 then
							mem32[pr + CpuPipeRec.cull] = t1:32
						end
						t1:32 = mem32[a1 + bt.RasterState.front]
						if t1:32 ~= 0 then
							mem32[pr + CpuPipeRec.front] = t1:32
						end
						t1:32 = mem32[a1 + bt.RasterState.depth_clamp]
						mem32[pr + CpuPipeRec.depth_clamp] = t1:32
						if t1:32 ~= 0 then
							t1:32 = 1
							mem32[pr + CpuPipeRec.has_ext] = t1:32
						end
						t1:32 = mem32[a1 + bt.RasterState.depth_bounds_enable]
						mem32[pr + CpuPipeRec.depth_bounds_en] = t1:32
						if t1:32 ~= 0 then
							t1:32 = 1
							mem32[pr + CpuPipeRec.has_ext] = t1:32
						end
						t1:32 = mem32[a1 + bt.RasterState.depth_bias_const]
						if t1:32 ~= 0 then
							mem32[pr + CpuPipeRec.depth_bias_const] = t1:32
						end
						t1:32 = mem32[a1 + bt.RasterState.depth_bias_slope]
						if t1:32 ~= 0 then
							mem32[pr + CpuPipeRec.depth_bias_slope] = t1:32
						end
					end
					// MultisampleState
					a1 = mem64[t0 + bt.GfxStateEx.msaa_ptr]
					if a1 ~= 0 then
						t1:32 = mem32[a1 + bt.MultisampleState.samples]
						if t1:32 >u 1 then
							mem32[pr + CpuPipeRec.samples] = t1:32
							t1:32 = 1
							mem32[pr + CpuPipeRec.has_ext] = t1:32
						end
						t1:32 = mem32[a1 + bt.MultisampleState.sample_mask]
						mem32[pr + CpuPipeRec.sample_mask] = t1:32
						if t1:32 ~= 0 then
							t1:32 = 1
							mem32[pr + CpuPipeRec.has_ext] = t1:32
						end
						t1:32 = mem32[a1 + bt.MultisampleState.alpha_to_coverage]
						mem32[pr + CpuPipeRec.alpha_to_cov] = t1:32
						if t1:32 ~= 0 then
							t1:32 = 1
							mem32[pr + CpuPipeRec.has_ext] = t1:32
						end
					end
					// VertexLayout (copy up to 8 streams + 16 attribs)
					a1 = mem64[t0 + bt.GfxStateEx.vertex_layout_ptr]
					if a1 ~= 0 then
						t1:32 = mem32[a1 + bt.VertexLayout.flags]
						t1:32 &= bt.DRAW_FLG_PRIM_RESTART
						if t1:32 ~= 0 then
							t1:32 = 1
							mem32[pr + CpuPipeRec.prim_restart] = t1:32
						end
						t1:32 = mem32[a1 + bt.VertexLayout.restart_index]
						mem32[pr + CpuPipeRec.restart_index] = t1:32
						a2:32 = mem32[a1 + bt.VertexLayout.stream_count]
						if a2:32 >u 8 then
							a2:32 = 8
						end
						mem32[pr + CpuPipeRec.vstream_count] = a2:32
						if a2:32 ~= 0 then
							a1 = mem64[a1 + bt.VertexLayout.streams_ptr]
							if a1 ~= 0 then
								a0 := pr
								a0 += CpuPipeRec.vstreams
								movi @t1, bt.VertexStream.SIZE
								a2 *= t1
								invoke core._copy
							end
						end
						t0 = mem64[desc + bt.GfxDesc.state_ex]
						a1 = mem64[t0 + bt.GfxStateEx.vertex_layout_ptr]
						a2:32 = mem32[a1 + bt.VertexLayout.attrib_count]
						if a2:32 >u 16 then
							a2:32 = 16
						end
						mem32[pr + CpuPipeRec.vattrib_count] = a2:32
						if a2:32 ~= 0 then
							a1 = mem64[a1 + bt.VertexLayout.attribs_ptr]
							if a1 ~= 0 then
								a0 := pr
								a0 += CpuPipeRec.vattribs
								movi @t1, bt.VertexAttrib.SIZE
								a2 *= t1
								invoke core._copy
							end
						end
					end
				end

				t0:32 = mem32[cdev + CpuDev.gen_seq]
				t0:32 += 1
				mem32[cdev + CpuDev.gen_seq] = t0:32
				mem32[pr + CpuPipeRec.gen] = t0:32
				mem32[out + bt.Handle.id] = i:32
				mem32[out + bt.Handle.gen] = t0:32
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.active_pipes]
				t0:32 += 1
				mem32[cdev + CpuDev.faults + CpuFaults.active_pipes] = t0:32
				r0 = bt.Status.OK

				.done:
			end
			ret
		end

	align 4
	free_pipeline:
		do
			let cdev @ abi.s0, h @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1
			let id @ abi.t0, gen @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cdev = mem64[a0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				h := a1
				id:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if id:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				id:32 = h:32
				gen := h
				gen >>= 32 // handle.gen
				if gen:32 ~= 0 then
					r0:32 = mem32[cdev + CpuDev.pipes_cap]
					if id:32 <u r0:32 then
						movi @r0, CpuPipeRec.SIZE
						id *= r0
						r0 = mem64[cdev + CpuDev.pipes_ptr]
						r0 += id
						id:32 = mem32[r0 + CpuPipeRec.gen]
						if id:32 == gen:32 then
							gen:32 = 0
							mem32[r0 + CpuPipeRec.gen] = gen:32
							gen:32 = mem32[cdev + CpuDev.faults + CpuFaults.active_pipes]
							if gen:32 >u 0 then
								gen:32 -= 1
								mem32[cdev + CpuDev.faults + CpuFaults.active_pipes] = gen:32
							end
						end
					end
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// ---- Command Buffer State ----

	align 4
	begin:
		do
			let dev @ abi.arg0, cmd @ abi.arg1, ib @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, align 16
				if dev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if cmd == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				mem64[cmd + bt.Cmd.dev] = dev
				t0 = mem64[dev + bt.Device.ops]
				mem64[cmd + bt.Cmd.ops] = t0
				if ib ~= 0 then
					t0 = mem64[ib + bt.Buffer.gpu_va]
					mem64[cmd + bt.Cmd.ib_gpu_va] = t0
					t0 = mem64[ib + bt.Buffer.cpu_va]
					mem64[cmd + bt.Cmd.ib_cpu_va] = t0
					t0 = mem64[ib + bt.Buffer.size]
					mem64[cmd + bt.Cmd.ib_cap] = t0
				end
				t0 = mem64[dev + bt.Device.state]
				if t0 ~= 0 then
					t1 = 0
					mem32[t0 + CpuDev.cmd + CpuCmdState.in_pass] = t1:32
					mem32[t0 + CpuDev.bin + CpuPassBin.tris_slots] = t1:32
					mem32[t0 + CpuDev.bin + CpuPassBin.states_len] = t1:32
					mem32[t0 + CpuDev.bin + CpuPassBin.draws_len] = t1:32
					mem32[t0 + CpuDev.bin + CpuPassBin.chunks_len] = t1:32
				end
				t0 = 0
				mem64[cmd + bt.Cmd.cursor] = t0
				mem64[cmd + bt.Cmd.cur_pipe] = t0
				mem32[cmd + bt.Cmd.flags] = t0:32
				mem32[cmd + bt.Cmd.err] = t0:32
				t0:32 = bt.CmdState.RECORDING
				mem32[cmd + bt.Cmd.state] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	finish:
		do
			let cmd @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			t0:32 = bt.CmdState.FINISHED
			mem32[cmd + bt.Cmd.state] = t0:32
			r0 = bt.Status.OK
			ret
		end

	align 4
	bind:
		do
			let cmd @ abi.arg0, h @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
			mem64[cmd + bt.Cmd.cur_pipe] = h
			t0 = mem64[cmd + bt.Cmd.dev]
			t0 = mem64[t0 + bt.Device.state]
			mem64[t0 + CpuDev.cmd + CpuCmdState.bound_pipe] = h
			r0 = bt.Status.OK
			ret
		end

	align 4
	constants:
		do
			let cdev @ abi.s0, stg @ abi.s1, bytes @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				t0 = mem64[a0 + bt.Cmd.dev]
				cdev = mem64[t0 + bt.Device.state]
				stg:32 = a1:32
				bytes:32 = a3:32
				// Stage.VS_BUF binds a VS storage buffer (buf0) directly without 256B clamp!
				if stg:32 == bt.Stage.VS_BUF then
					if a2 == 0 then
						t0 = 0
						mem64[cdev + CpuDev.cmd + CpuCmdState.vs_buf_ptrs + 0] = t0
						mem64[cdev + CpuDev.cmd + CpuCmdState.vs_buf_sizes + 0] = t0
						r0 = bt.Status.OK
						goto .done
					end
					a0 := cdev
					a1 := a2
					invoke _va_to_host
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem64[cdev + CpuDev.cmd + CpuCmdState.vs_buf_ptrs + 0] = r0
					if bytes ~= 0 then
						if bytes <u r1 then
							r1 := bytes
						end
					end
					mem64[cdev + CpuDev.cmd + CpuCmdState.vs_buf_sizes + 0] = r1
					r0 = bt.Status.OK
					goto .done
				end
				if bytes:32 >u 256 then
					bytes:32 = 256
				end
				if a2 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				// Translate GPU VA or direct host ptr!
				a0 := cdev
				a1 := a2
				invoke _va_to_host
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a1 := r0
				a2:32 = bytes:32
				if stg:32 == bt.Stage.VERTEX then
					a0 := cdev
					a0 += CpuDev.cmd + CpuCmdState.vs_unifs
					invoke core._copy
				elseif stg:32 == bt.Stage.FRAGMENT then
					a0 := cdev
					a0 += CpuDev.cmd + CpuCmdState.fs_unifs
					invoke core._copy
				else
					// COMPUTE or ALL: copy to both vs_unifs and fs_unifs
					a0 := cdev
					a0 += CpuDev.cmd + CpuCmdState.vs_unifs
					invoke core._copy
					a0 := cdev
					a0 += CpuDev.cmd + CpuCmdState.fs_unifs
					a1 := cdev
					a1 += CpuDev.cmd + CpuCmdState.vs_unifs
					a2:32 = bytes:32
					invoke core._copy
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// ---- Depth Compare & Pixel Writeback Helpers ----

	// _depth_test_f32(cmp_mode: arg0, z_new_bits: arg1, z_cur_bits: arg2) -> 1 pass / 0 fail
	align 4
	_depth_test_f32:
		do
			let m @ abi.arg0, zn @ abi.arg1, zc @ abi.arg2, r0 @ abi.ret0
			if m:32 == bt.Compare.AUTO then
				m:32 = bt.Compare.LESS
			end
			if m:32 == bt.Compare.ALWAYS then
				r0 = 1
				ret
			elseif m:32 == bt.Compare.NEVER then
				r0 = 0
				ret
			end
			if_arch aarch64
				fmov s0, w1
				fmov s1, w2
				cmp w0, bt.Compare.LESS
				b.ne .ad_le
				fcmp s0, s1
				cset w0, mi
				ret
				.ad_le:
				cmp w0, bt.Compare.LEQUAL
				b.ne .ad_gt
				fcmp s0, s1
				cset w0, ls
				ret
				.ad_gt:
				cmp w0, bt.Compare.GREATER
				b.ne .ad_ge
				fcmp s0, s1
				cset w0, gt
				ret
				.ad_ge:
				cmp w0, bt.Compare.GEQUAL
				b.ne .ad_eq
				fcmp s0, s1
				cset w0, ge
				ret
				.ad_eq:
				cmp w0, bt.Compare.EQUAL
				b.ne .ad_fail
				fcmp s0, s1
				cset w0, eq
				ret
				.ad_fail:
				mov w0, 0
				ret
			else
				if_abi win64
					movd xmm0, edx
					movd xmm1, r8d
					mov r10d, ecx
				else
					movd xmm0, esi
					movd xmm1, edx
					mov r10d, edi
				end
				xor eax, eax
				ucomiss xmm0, xmm1
				jp .xd_fail
				cmp r10d, bt.Compare.LESS
				jne .xd_le
				ucomiss xmm0, xmm1
				setb al
				ret
				.xd_le:
				cmp r10d, bt.Compare.LEQUAL
				jne .xd_gt
				ucomiss xmm0, xmm1
				setbe al
				ret
				.xd_gt:
				cmp r10d, bt.Compare.GREATER
				jne .xd_ge
				ucomiss xmm0, xmm1
				seta al
				ret
				.xd_ge:
				cmp r10d, bt.Compare.GEQUAL
				jne .xd_eq
				ucomiss xmm0, xmm1
				setae al
				ret
				.xd_eq:
				cmp r10d, bt.Compare.EQUAL
				jne .xd_fail
				ucomiss xmm0, xmm1
				sete al
				.xd_fail:
				ret
			end
		end

	// _write_pixel_mrt(dst_ptr: arg0, fmt: arg1, blend: arg2, rgba_f32x4_ptr: arg3)
	// Writes RGBA f32 (or u32 for R32U) with optional ALPHA/ADD/PREMUL blending into RGBA8/BGRA8/RGBA16F/RGBA32F/R32U!
	align 4
	_write_pixel_mrt:
		do
			let dst @ abi.s0, fmt @ abi.s1, blm @ abi.s2, src @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(sr: u32[4], dr: u32[4]), align 16
				dst := a0
				fmt:32 = a1:32
				blm:32 = a2:32
				src := a3

				if fmt:32 == bt.Format.R32U then
					t0:32 = mem32[src + 0]
					mem32[dst] = t0:32
					goto .done
				end

				t0:32 = mem32[src + 0]
				mem32[stack + frame.sr + 0] = t0:32
				t0:32 = mem32[src + 4]
				mem32[stack + frame.sr + 4] = t0:32
				t0:32 = mem32[src + 8]
				mem32[stack + frame.sr + 8] = t0:32
				t0:32 = mem32[src + 12]
				mem32[stack + frame.sr + 12] = t0:32

				// Optional alpha / additive / premul blend for RGBA8 / BGRA8 / RGBA32F
				if blm:32 ~= bt.Blend.OPAQUE then
					if fmt:32 == bt.Format.RGBA32F then
						t0:32 = mem32[dst + 0]
						mem32[stack + frame.dr + 0] = t0:32
						t0:32 = mem32[dst + 4]
						mem32[stack + frame.dr + 4] = t0:32
						t0:32 = mem32[dst + 8]
						mem32[stack + frame.dr + 8] = t0:32
						t0:32 = mem32[dst + 12]
						mem32[stack + frame.dr + 12] = t0:32
					elseif fmt:32 == bt.Format.R32F then
						t0:32 = mem32[dst + 0]
						mem32[stack + frame.dr + 0] = t0:32
						t0:32 = 0
						mem32[stack + frame.dr + 4] = t0:32
						mem32[stack + frame.dr + 8] = t0:32
						mem32[stack + frame.dr + 12] = t0:32
					else
						// Unpack dst RGBA8 / BGRA8 -> f32[4]
						if fmt:32 == bt.Format.BGRA8 then
							t0:32 = mem8[dst + 2]
							mem32[stack + frame.dr + 0] = t0:32
							t0:32 = mem8[dst + 1]
							mem32[stack + frame.dr + 4] = t0:32
							t0:32 = mem8[dst + 0]
							mem32[stack + frame.dr + 8] = t0:32
						else
							t0:32 = mem8[dst + 0]
							mem32[stack + frame.dr + 0] = t0:32
							t0:32 = mem8[dst + 1]
							mem32[stack + frame.dr + 4] = t0:32
							t0:32 = mem8[dst + 2]
							mem32[stack + frame.dr + 8] = t0:32
						end
						t0:32 = mem8[dst + 3]
						mem32[stack + frame.dr + 12] = t0:32
						if_arch aarch64
							add x9, sp, frame.dr
							ldr q1, [x9]
							ucvtf v1.4s, v1.4s
							movi w10, 0x3B808081
							dup v2.4s, w10
							fmul v1.4s, v1.4s, v2.4s
							str q1, [x9]
						else
							movups xmm1, [rsp + frame.dr]
							cvtdq2ps xmm1, xmm1
							movi r10d, 0x3B808081
							movd xmm2, r10d
							shufps xmm2, xmm2, 0
							mulps xmm1, xmm2
							movups [rsp + frame.dr], xmm1
						end
					end
					// Blend sr and dr in SIMD (ALPHA: src*sa + dst*(1-sa); ADD: src+dst; PREMUL: src + dst*(1-sa))
					t0:32 = blm:32
					if_arch aarch64
						add x10, sp, frame.sr
						ldr q0, [x10]
						add x11, sp, frame.dr
						ldr q1, [x11]
						cmp w9, bt.Blend.ADDITIVE
						b.ne .ab_na
						fadd v0.4s, v0.4s, v1.4s
						b .ab_st
						.ab_na:
						dup v2.4s, v0.s[3]      // sa
						movi w11, 0x3F800000
						dup v3.4s, w11
						fsub v3.4s, v3.4s, v2.4s // 1 - sa
						cmp w9, bt.Blend.PREMUL
						b.eq .ab_pm
						fmul v0.4s, v0.4s, v2.4s
						ins v0.s[3], v2.s[0]     // Porter-Duff ALPHA: a_out = sa + da * (1 - sa)
						.ab_pm:
						fmul v1.4s, v1.4s, v3.4s // unfused src + dst*(1-sa) matching x86 SSE2
						fadd v0.4s, v0.4s, v1.4s
						.ab_st:
						str q0, [x10]
					else
						movups xmm0, [rsp + frame.sr]
						movups xmm1, [rsp + frame.dr]
						cmp r10d, bt.Blend.ADDITIVE
						jne .xb_na
						addps xmm0, xmm1
						jmp .xb_st
						.xb_na:
						movaps xmm2, xmm0
						shufps xmm2, xmm2, 0xFF // sa
						movi r11d, 0x3F800000
						movd xmm3, r11d
						shufps xmm3, xmm3, 0
						subps xmm3, xmm2        // 1 - sa
						cmp r10d, bt.Blend.PREMUL
						je .xb_pm
						mulps xmm0, xmm2
						movaps xmm4, xmm0
						shufps xmm4, xmm2, 0x0A // {b', b', sa, sa}
						shufps xmm0, xmm4, 0x84 // {r', g', b', sa} -> a_out = sa + da * (1 - sa)
						.xb_pm:
						mulps xmm1, xmm3
						addps xmm0, xmm1
						.xb_st:
						movups [rsp + frame.sr], xmm0
					end
				end

				if fmt:32 == bt.Format.RGBA32F then
					t0:32 = mem32[stack + frame.sr + 0]
					mem32[dst + 0] = t0:32
					t0:32 = mem32[stack + frame.sr + 4]
					mem32[dst + 4] = t0:32
					t0:32 = mem32[stack + frame.sr + 8]
					mem32[dst + 8] = t0:32
					t0:32 = mem32[stack + frame.sr + 12]
					mem32[dst + 12] = t0:32
				elseif fmt:32 == bt.Format.R32F then
					t0:32 = mem32[stack + frame.sr + 0]
					mem32[dst + 0] = t0:32
				elseif fmt:32 == bt.Format.RGBA16F then
					a0:32 = mem32[stack + frame.sr + 0]
					invoke cabi.f32_to_f16_bits
					mem16[dst + 0] = r0:32
					a0:32 = mem32[stack + frame.sr + 4]
					invoke cabi.f32_to_f16_bits
					mem16[dst + 2] = r0:32
					a0:32 = mem32[stack + frame.sr + 8]
					invoke cabi.f32_to_f16_bits
					mem16[dst + 4] = r0:32
					a0:32 = mem32[stack + frame.sr + 12]
					invoke cabi.f32_to_f16_bits
					mem16[dst + 6] = r0:32
				else
					// Clamp [0,1] * 255 + 0.5 -> u8x4
					if_arch aarch64
						add x9, sp, frame.sr
						ldr q0, [x9]
						eor v1.16b, v1.16b, v1.16b
						fmaxnm v0.4s, v0.4s, v1.4s
						movi w10, 0x3F800000
						dup v1.4s, w10
						fminnm v0.4s, v0.4s, v1.4s
						movi w10, 0x437F0000
						dup v1.4s, w10
						movi w10, 0x3F000000
						dup v2.4s, w10
						fmul v0.4s, v0.4s, v1.4s // unfused v*255 then +0.5 matching x86 SSE2
						fadd v2.4s, v2.4s, v0.4s
						fcvtzu v2.4s, v2.4s
						str q2, [x9]
					else
						movups xmm0, [rsp + frame.sr]
						xorps xmm1, xmm1
						maxps xmm0, xmm1
						movi r10d, 0x3F800000
						movd xmm1, r10d
						shufps xmm1, xmm1, 0
						minps xmm0, xmm1
						movi r10d, 0x437F0000
						movd xmm1, r10d
						shufps xmm1, xmm1, 0
						mulps xmm0, xmm1
						movi r10d, 0x3F000000
						movd xmm1, r10d
						shufps xmm1, xmm1, 0
						addps xmm0, xmm1
						cvttps2dq xmm0, xmm0
						movups [rsp + frame.sr], xmm0
					end
					if fmt:32 == bt.Format.R8 then
						t0:32 = mem32[stack + frame.sr + 0]
						mem8[dst + 0] = t0
					elseif fmt:32 == bt.Format.BGRA8 then
						t0:32 = mem32[stack + frame.sr + 8]
						mem8[dst + 0] = t0
						t0:32 = mem32[stack + frame.sr + 4]
						mem8[dst + 1] = t0
						t0:32 = mem32[stack + frame.sr + 0]
						mem8[dst + 2] = t0
						t0:32 = mem32[stack + frame.sr + 12]
						mem8[dst + 3] = t0
					else
						t0:32 = mem32[stack + frame.sr + 0]
						mem8[dst + 0] = t0
						t0:32 = mem32[stack + frame.sr + 4]
						mem8[dst + 1] = t0
						t0:32 = mem32[stack + frame.sr + 8]
						mem8[dst + 2] = t0
						t0:32 = mem32[stack + frame.sr + 12]
						mem8[dst + 3] = t0
					end
				end
				.done:
			end
			ret
		end

	// ---- Render Pass Management ----

	align 4
	begin_pass:
		do
			let cdev @ abi.s0, pass @ abi.s1, cst @ abi.s2, i @ abi.s3, y @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cmd: u64, clr_px: u32[4], row_p: u64, w: u32, h: u32, pitch: u32, fmt: u32, ccp: cgfx.ClearColorParams, cdsp: cgfx.ClearDepthStencilParams, rx0: u32, ry0: u32, rx1: u32, ry1: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .bp_done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .bp_done
				end
				mem64[stack + frame.cmd] = a0
				t0 = mem64[a0 + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .bp_done
				end
				t1:32 = mem32[t0 + bt.Device.lost]
				if t1:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .bp_done
				end
				cdev = mem64[t0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .bp_done
				end
				pass := a1
				cst := cdev
				cst += CpuDev.cmd
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				t0:32 = 0
				mem32[cdev + CpuDev.bin + CpuPassBin.tris_slots] = t0:32
				mem32[cdev + CpuDev.bin + CpuPassBin.states_len] = t0:32
				mem32[cdev + CpuDev.bin + CpuPassBin.draws_len] = t0:32
				mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len] = t0:32
				mem64[cdev + CpuDev.bin + CpuPassBin.ms_vb_used] = t0
				// Reset dynamic state at pass boundary
				a0 := cst
				a0 += CpuCmdState.dyn
				invoke core.dynamic_state_reset
				t0 = 0
				mem32[cst + CpuCmdState.color_w] = t0:32
				mem32[cst + CpuCmdState.color_h] = t0:32
				mem64[cst + CpuCmdState.depth_ptr] = t0
				mem32[cst + CpuCmdState.depth_fmt] = t0:32
				mem32[cst + CpuCmdState.stencil_fmt] = t0:32
				mem32[cst + CpuCmdState.depth_slice] = t0:32
				mem32[cst + CpuCmdState.pass_samples] = t0:32
				mem32[cst + CpuCmdState.pass_view_mask] = t0:32
				mem32[cst + CpuCmdState.pass_flags] = t0:32
				mem64[cst + CpuCmdState.depth_resolve_tex] = t0
				mem32[cst + CpuCmdState.depth_resolve_mode] = t0:32
				mem32[cst + CpuCmdState.stencil_resolve_mode] = t0:32
				mem64[cst + CpuCmdState.color_ptr + 0] = t0
				mem64[cst + CpuCmdState.color_ptr + 8] = t0
				mem64[cst + CpuCmdState.color_ptr + 16] = t0
				mem64[cst + CpuCmdState.color_ptr + 24] = t0
				mem32[cst + CpuCmdState.color_fmt + 0] = t0:32
				mem32[cst + CpuCmdState.color_fmt + 4] = t0:32
				mem32[cst + CpuCmdState.color_fmt + 8] = t0:32
				mem32[cst + CpuCmdState.color_fmt + 12] = t0:32
				mem32[cst + CpuCmdState.color_slice + 0] = t0:32
				mem32[cst + CpuCmdState.color_slice + 4] = t0:32
				mem32[cst + CpuCmdState.color_slice + 8] = t0:32
				mem32[cst + CpuCmdState.color_slice + 12] = t0:32
				mem32[cst + CpuCmdState.resolve_mode + 0] = t0:32
				mem32[cst + CpuCmdState.resolve_mode + 4] = t0:32
				mem32[cst + CpuCmdState.resolve_mode + 8] = t0:32
				mem32[cst + CpuCmdState.resolve_mode + 12] = t0:32
				mem64[cst + CpuCmdState.resolve_tex + 0] = t0
				mem64[cst + CpuCmdState.resolve_tex + 8] = t0
				mem64[cst + CpuCmdState.resolve_tex + 16] = t0
				mem64[cst + CpuCmdState.resolve_tex + 24] = t0

				// Extended PassEx path when Pass.pass_ex != 0
				t0 = mem64[pass + bt.Pass.pass_ex]
				if t0 ~= 0 then
					// Reject unsupported local attachment read
					t1:32 = mem32[t0 + bt.PassEx.flags]
					a0:32 = t1:32
					a0:32 &= bt.PASS_FLG_LOCAL_READ
					if a0:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .bp_done
					end
					mem32[cst + CpuCmdState.pass_flags] = t1:32
					t1:32 = mem32[t0 + bt.PassEx.view_mask]
					mem32[cst + CpuCmdState.pass_view_mask] = t1:32
					t1:32 = mem32[t0 + bt.PassEx.viewport_count]
					if t1:32 >u 16 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					t1:32 = mem32[t0 + bt.PassEx.scissor_count]
					if t1:32 >u 16 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					t1:32 = mem32[t0 + bt.PassEx.color_count]
					if t1:32 >u 4 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					mem32[cst + CpuCmdState.color_count] = t1:32
					if t1:32 ~= 0 then
						a0 = mem64[t0 + bt.PassEx.colors_ptr]
						if a0 == 0 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
					end

					// Bind ColorAttachEx[0..color_count-1]
					i = 0
					.pex_c_lp:
					t0 = mem64[pass + bt.Pass.pass_ex]
					t1:32 = mem32[t0 + bt.PassEx.color_count]
					if i >=u t1 then
						goto .pex_depth
					end
					a1 = mem64[t0 + bt.PassEx.colors_ptr]
					movi @t1, bt.ColorAttachEx.SIZE
					t1 *= i
					a1 += t1 // ColorAttachEx*
					y := a1
					a0:32 = mem32[y + bt.ColorAttachEx.tex + bt.Handle.id]
					a2:32 = mem32[y + bt.ColorAttachEx.tex + bt.Handle.gen]
					if a2:32 == 0 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					t1:32 = mem32[cdev + CpuDev.texs_cap]
					if a0:32 >=u t1:32 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					movi @t1, CpuTexRec.SIZE
					t1 *= a0
					a1 = mem64[cdev + CpuDev.texs_ptr]
					a1 += t1 // CpuTexRec*
					a3:32 = mem32[a1 + CpuTexRec.gen]
					if a3:32 ~= a2:32 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					// Sample count consistency across attachments
					a3:32 = mem32[a1 + CpuTexRec.samples]
					if a3:32 == 0 then
						a3:32 = 1
					end
					t1:32 = mem32[cst + CpuCmdState.pass_samples]
					if t1:32 == 0 then
						mem32[cst + CpuCmdState.pass_samples] = a3:32
					elseif t1:32 ~= a3:32 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					a2 = mem64[a1 + CpuTexRec.cpu_va]
					t1 := cst
					t1 += CpuCmdState.color_ptr
					mem64[t1 + i * 8] = a2
					a3:32 = mem32[a1 + CpuTexRec.pitch]
					t1 := cst
					t1 += CpuCmdState.color_pitch
					mem32[t1 + i * 4] = a3:32
					a3:32 = mem32[a1 + CpuTexRec.slice_pitch]
					t1 := cst
					t1 += CpuCmdState.color_slice
					mem32[t1 + i * 4] = a3:32
					a3:32 = mem32[a1 + CpuTexRec.format]
					t1 := cst
					t1 += CpuCmdState.color_fmt
					mem32[t1 + i * 4] = a3:32
					a3:32 = mem32[a1 + CpuTexRec.width]
					if i == 0 then
						mem32[cst + CpuCmdState.color_w] = a3:32
					else
						t1:32 = mem32[cst + CpuCmdState.color_w]
						if a3:32 ~= t1:32 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
					end
					a3:32 = mem32[a1 + CpuTexRec.height]
					if i == 0 then
						mem32[cst + CpuCmdState.color_h] = a3:32
					else
						t1:32 = mem32[cst + CpuCmdState.color_h]
						if a3:32 ~= t1:32 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
					end

					// Validate & record optional MSAA resolve destination
					a3:32 = mem32[y + bt.ColorAttachEx.resolve_mode]
					if a3:32 ~= bt.ResolveMode.NONE then
						t1:32 = mem32[a1 + CpuTexRec.samples]
						if t1:32 <=u 1 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						t1:32 = mem32[y + bt.ColorAttachEx.resolve_tex + bt.Handle.gen]
						if t1:32 == 0 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						t1:32 = mem32[y + bt.ColorAttachEx.resolve_tex + bt.Handle.id]
						a0:32 = mem32[cdev + CpuDev.texs_cap]
						if t1:32 >=u a0:32 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						movi @a0, CpuTexRec.SIZE
						a0 *= t1
						t1 = mem64[cdev + CpuDev.texs_ptr]
						t1 += a0
						a0:32 = mem32[t1 + CpuTexRec.gen]
						a2:32 = mem32[y + bt.ColorAttachEx.resolve_tex + bt.Handle.gen]
						if a0:32 ~= a2:32 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						a0:32 = mem32[t1 + CpuTexRec.samples]
						if a0:32 >u 1 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						a0:32 = mem32[t1 + CpuTexRec.format]
						a2:32 = mem32[a1 + CpuTexRec.format]
						if a0:32 ~= a2:32 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						a0:32 = mem32[t1 + CpuTexRec.width]
						a2:32 = mem32[a1 + CpuTexRec.width]
						if a0:32 ~= a2:32 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						a0:32 = mem32[t1 + CpuTexRec.height]
						a2:32 = mem32[a1 + CpuTexRec.height]
						if a0:32 ~= a2:32 then
							r0 = bt.Status.INVALID
							goto .bp_done
						end
						// Integer format cannot use AVERAGE
						if a3:32 == bt.ResolveMode.AVERAGE then
							if a2:32 == bt.Format.R32U then
								r0 = bt.Status.INVALID
								goto .bp_done
							end
						end
						t1 := cst
						t1 += CpuCmdState.resolve_mode
						mem32[t1 + i * 4] = a3:32
						a0 = mem64[y + bt.ColorAttachEx.resolve_tex]
						t1 := cst
						t1 += CpuCmdState.resolve_tex
						mem64[t1 + i * 8] = a0
					end

					// Optional partial/full clear across all samples
					a3:32 = mem32[y + bt.ColorAttachEx.load]
					if a3:32 == bt.Load.CLEAR then
						a0 = mem64[a1 + CpuTexRec.cpu_va]
						mem64[stack + frame.ccp + cgfx.ClearColorParams.ptr] = a0
						a0:32 = mem32[a1 + CpuTexRec.pitch]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.pitch] = a0:32
						a0:32 = mem32[a1 + CpuTexRec.slice_pitch]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.slice_pitch] = a0:32
						a0:32 = mem32[a1 + CpuTexRec.samples]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.samples] = a0:32
						a0:32 = mem32[a1 + CpuTexRec.format]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.format] = a0:32
						// Compute clamped render_area rect
						t0 = mem64[pass + bt.Pass.pass_ex]
						a2:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.w]
						a3:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.h]
						if a2:32 ~= 0 then
							if a3:32 ~= 0 then
								t1:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.x]
								a2:32 += t1:32
								a0:32 = mem32[a1 + CpuTexRec.width]
								if a2:32 >u a0:32 then
									a2:32 = a0:32
								end
								mem32[stack + frame.ccp + cgfx.ClearColorParams.x0] = t1:32
								mem32[stack + frame.ccp + cgfx.ClearColorParams.x1] = a2:32
								t1:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.y]
								a3:32 += t1:32
								a0:32 = mem32[a1 + CpuTexRec.height]
								if a3:32 >u a0:32 then
									a3:32 = a0:32
								end
								mem32[stack + frame.ccp + cgfx.ClearColorParams.y0] = t1:32
								mem32[stack + frame.ccp + cgfx.ClearColorParams.y1] = a3:32
								goto .pex_c_do_clr
							end
						end
						t1:32 = 0
						mem32[stack + frame.ccp + cgfx.ClearColorParams.x0] = t1:32
						mem32[stack + frame.ccp + cgfx.ClearColorParams.y0] = t1:32
						a0:32 = mem32[a1 + CpuTexRec.width]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.x1] = a0:32
						a0:32 = mem32[a1 + CpuTexRec.height]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.y1] = a0:32
						.pex_c_do_clr:
						a0:32 = mem32[y + bt.ColorAttachEx.clear_r]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.r] = a0:32
						a0:32 = mem32[y + bt.ColorAttachEx.clear_g]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.g] = a0:32
						a0:32 = mem32[y + bt.ColorAttachEx.clear_b]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.b] = a0:32
						a0:32 = mem32[y + bt.ColorAttachEx.clear_a]
						mem32[stack + frame.ccp + cgfx.ClearColorParams.a] = a0:32
						addr_stack @a0, frame.ccp
						invoke cgfx.clear_color_rect
					end
					i += 1
					goto .pex_c_lp

					.pex_depth:
					t0 = mem64[pass + bt.Pass.pass_ex]
					y = mem64[t0 + bt.PassEx.depth_stencil_ptr]
					if y ~= 0 then
						t1:32 = mem32[y + bt.DepthStencilAttachEx.flags]
						a0:32 = mem32[cst + CpuCmdState.pass_flags]
						a0:32 |= t1:32
						mem32[cst + CpuCmdState.pass_flags] = a0:32
						a2:32 = mem32[y + bt.DepthStencilAttachEx.tex + bt.Handle.gen]
						if a2:32 ~= 0 then
							a0:32 = mem32[y + bt.DepthStencilAttachEx.tex + bt.Handle.id]
							t1:32 = mem32[cdev + CpuDev.texs_cap]
							if a0:32 >=u t1:32 then
								r0 = bt.Status.INVALID
								goto .bp_done
							end
							movi @t1, CpuTexRec.SIZE
							t1 *= a0
							a1 = mem64[cdev + CpuDev.texs_ptr]
							a1 += t1
							t0:32 = mem32[a1 + CpuTexRec.gen]
							if t0:32 ~= a2:32 then
								r0 = bt.Status.INVALID
								goto .bp_done
							end
							a3:32 = mem32[a1 + CpuTexRec.samples]
							if a3:32 == 0 then
								a3:32 = 1
							end
							t1:32 = mem32[cst + CpuCmdState.pass_samples]
							if t1:32 == 0 then
								mem32[cst + CpuCmdState.pass_samples] = a3:32
							elseif t1:32 ~= a3:32 then
								r0 = bt.Status.INVALID
								goto .bp_done
							end
							a2 = mem64[a1 + CpuTexRec.cpu_va]
							mem64[cst + CpuCmdState.depth_ptr] = a2
							a3:32 = mem32[a1 + CpuTexRec.pitch]
							mem32[cst + CpuCmdState.depth_pitch] = a3:32
							a3:32 = mem32[a1 + CpuTexRec.slice_pitch]
							mem32[cst + CpuCmdState.depth_slice] = a3:32
							a3:32 = mem32[a1 + CpuTexRec.format]
							mem32[cst + CpuCmdState.depth_fmt] = a3:32
							if a3:32 == bt.Format.D32F_S8 then
								mem32[cst + CpuCmdState.stencil_fmt] = a3:32
							end
							a0:32 = mem32[a1 + CpuTexRec.width]
							mem32[cst + CpuCmdState.depth_w] = a0:32
							a2:32 = mem32[a1 + CpuTexRec.height]
							mem32[cst + CpuCmdState.depth_h] = a2:32
							t0:32 = mem32[cst + CpuCmdState.color_w]
							if t0:32 == 0 then
								mem32[cst + CpuCmdState.color_w] = a0:32
								mem32[cst + CpuCmdState.color_h] = a2:32
							else
								if a0:32 ~= t0:32 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								t0:32 = mem32[cst + CpuCmdState.color_h]
								if a2:32 ~= t0:32 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
							end
							// Optional depth resolve target (full handle/samples/format/dimension validation)
							a3:32 = mem32[y + bt.DepthStencilAttachEx.depth_resolve_mode]
							if a3:32 ~= bt.ResolveMode.NONE then
								if a3:32 == bt.ResolveMode.AVERAGE then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								t1:32 = mem32[a1 + CpuTexRec.samples]
								if t1:32 <=u 1 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								t1:32 = mem32[y + bt.DepthStencilAttachEx.resolve_tex + bt.Handle.gen]
								if t1:32 == 0 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								a0:32 = mem32[y + bt.DepthStencilAttachEx.resolve_tex + bt.Handle.id]
								t0:32 = mem32[cdev + CpuDev.texs_cap]
								if a0:32 >=u t0:32 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								movi @t0, CpuTexRec.SIZE
								t0 *= a0
								a0 = mem64[cdev + CpuDev.texs_ptr]
								t0 += a0
								a2:32 = mem32[t0 + CpuTexRec.gen]
								if a2:32 ~= t1:32 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								a2:32 = mem32[t0 + CpuTexRec.samples]
								if a2:32 >u 1 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								a2:32 = mem32[t0 + CpuTexRec.format]
								t1:32 = mem32[a1 + CpuTexRec.format]
								if a2:32 ~= t1:32 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								a2:32 = mem32[t0 + CpuTexRec.width]
								t1:32 = mem32[a1 + CpuTexRec.width]
								if a2:32 ~= t1:32 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								a2:32 = mem32[t0 + CpuTexRec.height]
								t1:32 = mem32[a1 + CpuTexRec.height]
								if a2:32 ~= t1:32 then
									r0 = bt.Status.INVALID
									goto .bp_done
								end
								a0 = mem64[y + bt.DepthStencilAttachEx.resolve_tex]
								mem64[cst + CpuCmdState.depth_resolve_tex] = a0
								mem32[cst + CpuCmdState.depth_resolve_mode] = a3:32
							end
							// Independent depth & stencil clear
							a0:32 = 0
							t0:32 = mem32[y + bt.DepthStencilAttachEx.depth_load]
							if t0:32 == bt.Load.CLEAR then
								a0:32 = 1
							end
							a2:32 = 0
							t0:32 = mem32[y + bt.DepthStencilAttachEx.stencil_load]
							if t0:32 == bt.Load.CLEAR then
								a2:32 = 1
							end
							t0:32 = a0:32
							t0:32 |= a2:32
							if t0:32 ~= 0 then
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.clear_depth_en] = a0:32
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.clear_stencil_en] = a2:32
								a0 = mem64[a1 + CpuTexRec.cpu_va]
								mem64[stack + frame.cdsp + cgfx.ClearDepthStencilParams.ptr] = a0
								a0:32 = mem32[a1 + CpuTexRec.pitch]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.pitch] = a0:32
								a0:32 = mem32[a1 + CpuTexRec.slice_pitch]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.slice_pitch] = a0:32
								a0:32 = mem32[a1 + CpuTexRec.samples]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.samples] = a0:32
								a0:32 = mem32[a1 + CpuTexRec.format]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.format] = a0:32
								t0 = mem64[pass + bt.Pass.pass_ex]
								a2:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.w]
								a3:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.h]
								if a2:32 ~= 0 then
									if a3:32 ~= 0 then
										t1:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.x]
										a2:32 += t1:32
										a0:32 = mem32[a1 + CpuTexRec.width]
										if a2:32 >u a0:32 then
											a2:32 = a0:32
										end
										mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.x0] = t1:32
										mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.x1] = a2:32
										t1:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.y]
										a3:32 += t1:32
										a0:32 = mem32[a1 + CpuTexRec.height]
										if a3:32 >u a0:32 then
											a3:32 = a0:32
										end
										mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.y0] = t1:32
										mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.y1] = a3:32
										goto .pex_d_do_clr
									end
								end
								t1:32 = 0
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.x0] = t1:32
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.y0] = t1:32
								a0:32 = mem32[a1 + CpuTexRec.width]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.x1] = a0:32
								a0:32 = mem32[a1 + CpuTexRec.height]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.y1] = a0:32
								.pex_d_do_clr:
								a0:32 = mem32[y + bt.DepthStencilAttachEx.clear_depth]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.clear_depth] = a0:32
								a0:32 = mem32[y + bt.DepthStencilAttachEx.clear_stencil]
								mem32[stack + frame.cdsp + cgfx.ClearDepthStencilParams.clear_stencil] = a0:32
								addr_stack @a0, frame.cdsp
								invoke cgfx.clear_ds_rect
							end
						end
					end

					t0:32 = mem32[cst + CpuCmdState.pass_samples]
					if t0:32 == 0 then
						t0:32 = 1
						mem32[cst + CpuCmdState.pass_samples] = t0:32
					end
					t0:32 = 1
					mem32[cst + CpuCmdState.in_pass] = t0:32
					// Viewport & scissor from PassEx or Pass.vp
					t0 = mem64[pass + bt.Pass.pass_ex]
					t1:32 = mem32[t0 + bt.PassEx.viewport_count]
					if t1:32 ~= 0 then
						a1 = mem64[t0 + bt.PassEx.viewports_ptr]
						if a1 ~= 0 then
							t1:32 = mem32[a1 + bt.Viewport.x]
							mem32[cst + CpuCmdState.vp_x] = t1:32
							t1:32 = mem32[a1 + bt.Viewport.y]
							mem32[cst + CpuCmdState.vp_y] = t1:32
							t1:32 = mem32[a1 + bt.Viewport.w]
							mem32[cst + CpuCmdState.vp_w] = t1:32
							t1:32 = mem32[a1 + bt.Viewport.h]
							mem32[cst + CpuCmdState.vp_h] = t1:32
							goto .pex_sc
						end
					end
					t1:32 = 0
					mem32[cst + CpuCmdState.vp_x] = t1:32
					mem32[cst + CpuCmdState.vp_y] = t1:32
					t1:32 = mem32[cst + CpuCmdState.color_w]
					mem32[cst + CpuCmdState.vp_w] = t1:32
					t1:32 = mem32[cst + CpuCmdState.color_h]
					mem32[cst + CpuCmdState.vp_h] = t1:32
					.pex_sc:
					t1:32 = mem32[t0 + bt.PassEx.scissor_count]
					if t1:32 ~= 0 then
						a1 = mem64[t0 + bt.PassEx.scissors_ptr]
						if a1 ~= 0 then
							t1:32 = mem32[a1 + bt.Rect.x]
							mem32[cst + CpuCmdState.sc_x] = t1:32
							t1:32 = mem32[a1 + bt.Rect.y]
							mem32[cst + CpuCmdState.sc_y] = t1:32
							t1:32 = mem32[a1 + bt.Rect.w]
							mem32[cst + CpuCmdState.sc_w] = t1:32
							t1:32 = mem32[a1 + bt.Rect.h]
							mem32[cst + CpuCmdState.sc_h] = t1:32
							goto .bp_finish
						end
					end
					t1:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.w]
					if t1:32 ~= 0 then
						a2:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.h]
						if a2:32 ~= 0 then
							a1:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.x]
							mem32[cst + CpuCmdState.sc_x] = a1:32
							a1:32 = mem32[t0 + bt.PassEx.render_area + bt.Rect.y]
							mem32[cst + CpuCmdState.sc_y] = a1:32
							mem32[cst + CpuCmdState.sc_w] = t1:32
							mem32[cst + CpuCmdState.sc_h] = a2:32
							goto .bp_finish
						end
					end
					t1:32 = mem32[cst + CpuCmdState.vp_x]
					mem32[cst + CpuCmdState.sc_x] = t1:32
					t1:32 = mem32[cst + CpuCmdState.vp_y]
					mem32[cst + CpuCmdState.sc_y] = t1:32
					t1:32 = mem32[cst + CpuCmdState.vp_w]
					mem32[cst + CpuCmdState.sc_w] = t1:32
					t1:32 = mem32[cst + CpuCmdState.vp_h]
					mem32[cst + CpuCmdState.sc_h] = t1:32
					goto .bp_finish
				end

				t0:32 = 1
				mem32[cst + CpuCmdState.in_pass] = t0:32
				mem32[cst + CpuCmdState.pass_samples] = t0:32
				t0:32 = mem32[pass + bt.Pass.color_count]
				if t0:32 >u 4 then
					t0:32 = 4
				end
				mem32[cst + CpuCmdState.color_count] = t0:32

				// Bind & optionally clear each active color MRT (0..color_count-1) with strict generation check
				i = 0
				.clr_mrt_lp:
				t0:32 = mem32[cst + CpuCmdState.color_count]
				if i >=u t0 then
					goto .do_depth
				end
				// Attach[i] at pass + i*32
				t0 := i
				t0 <<= 5
				t0 += pass
				a0:32 = mem32[t0 + bt.Attach.tex + bt.Handle.id]
				a2:32 = mem32[t0 + bt.Attach.tex + bt.Handle.gen]
				if a2:32 == 0 then
					r0 = bt.Status.INVALID
					goto .bp_done
				end
				t1:32 = mem32[cdev + CpuDev.texs_cap]
				if a0:32 >=u t1:32 then
					r0 = bt.Status.INVALID
					goto .bp_done
				end
				movi @t1, CpuTexRec.SIZE
				t1 *= a0
				a1 = mem64[cdev + CpuDev.texs_ptr]
				a1 += t1 // CpuTexRec*
				a3:32 = mem32[a1 + CpuTexRec.gen]
				if a3:32 ~= a2:32 then
					r0 = bt.Status.INVALID
					goto .bp_done
				end
				a2 = mem64[a1 + CpuTexRec.cpu_va]
				t1 := cst
				t1 += CpuCmdState.color_ptr
				mem64[t1 + i * 8] = a2
				a3:32 = mem32[a1 + CpuTexRec.pitch]
				t1 := cst
				t1 += CpuCmdState.color_pitch
				mem32[t1 + i * 4] = a3:32
				mem32[stack + frame.pitch] = a3:32
				a3:32 = mem32[a1 + CpuTexRec.format]
				t1 := cst
				t1 += CpuCmdState.color_fmt
				mem32[t1 + i * 4] = a3:32
				mem32[stack + frame.fmt] = a3:32
				a3:32 = mem32[a1 + CpuTexRec.width]
				mem32[stack + frame.w] = a3:32
				if i == 0 then
					mem32[cst + CpuCmdState.color_w] = a3:32
				end
				a3:32 = mem32[a1 + CpuTexRec.height]
				mem32[stack + frame.h] = a3:32
				if i == 0 then
					mem32[cst + CpuCmdState.color_h] = a3:32
				end

				a3:32 = mem32[t0 + bt.Attach.load]
				if a3:32 == bt.Load.CLEAR then
					if a2 ~= 0 then
						mem64[stack + frame.row_p] = a2
						a3:32 = mem32[stack + frame.fmt]
						if a3:32 == bt.Format.RGBA16F then
							goto .clr_float_px
						elseif a3:32 == bt.Format.RGBA32F then
							.clr_float_px:
							a0:32 = mem32[t0 + bt.Attach.clear_r]
							mem32[stack + frame.clr_px + 0] = a0:32
							a1:32 = mem32[t0 + bt.Attach.clear_g]
							mem32[stack + frame.clr_px + 4] = a1:32
							a3:32 = mem32[t0 + bt.Attach.clear_b]
							mem32[stack + frame.clr_px + 8] = a3:32
							t1:32 = mem32[t0 + bt.Attach.clear_a]
							mem32[stack + frame.clr_px + 12] = t1:32
							a0 := a2
							a1:32 = mem32[stack + frame.fmt]
							a2 = bt.Blend.OPAQUE
							addr_stack @a3, frame.clr_px
							invoke _write_pixel_mrt
							goto .clr_px_ready
						end
						// Standardized f32 RGBA (and legacy raw packed) color clear via core.pack_clear_color
						a0:32 = a3:32
						a1 := t0
						invoke core.pack_clear_color
						a2 = mem64[stack + frame.row_p]
						t0:32 = mem32[stack + frame.fmt]
						if t0:32 == bt.Format.R8 then
							mem8[a2 + 0] = r0:32
						else
							mem32[a2 + 0] = r0:32
						end
						.clr_px_ready:
						a0:32 = mem32[stack + frame.fmt]
						invoke core.format_info
						if r0 ~= 0 then
							r0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
						end
						if r0 == 0 then
							r0 = 4
						end
						// Persist bpp in dead frame.fmt slot so a0/r0 aliasing on aapcs64 (x0) never corrupts bpp!
						mem32[stack + frame.fmt] = r0:32
						// Copy pixel 0 across all (w, h)
						a1 = mem64[stack + frame.row_p]
						if r0 == 1 then
							a2:32 = mem8[a1 + 0]
						else
							a2:32 = mem32[a1 + 0]
						end
						y = 0
						.cy_lp:
						t0:32 = mem32[stack + frame.h]
						if y >=u t0 then
							goto .clr_mrt_nx
						end
						a1 = mem64[stack + frame.row_p]
						t0:32 = mem32[stack + frame.pitch]
						t0 *= y
						a1 += t0
						t1 = 0
						a3:32 = mem32[stack + frame.w]
						r0:32 = mem32[stack + frame.fmt]
						if r0 == 1 then
							while t1 <u a3 do
								mem8[a1 + t1] = a2:32
								t1 += 1
							end
						elseif r0 == 4 then
							// Fast 16-byte (4-pixel) unrolled row clear (2x u64 stores per iter!)
							a0:32 = a2:32
							t0 := a0
							t0 <<= 32
							a0 |= t0 // packed u64 = (px << 32) | px
							t0 := a3
							t0 &= -4
							while t1 <u t0 do
								mem64[a1 + 0] = a0
								mem64[a1 + 8] = a0
								a1 += 16
								t1 += 4
							end
							while t1 <u a3 do
								mem32[a1] = a2:32
								a1 += 4
								t1 += 1
							end
						elseif r0 == 8 then
							t0 = mem64[stack + frame.row_p]
							t0 = mem64[t0]
							while t1 <u a3 do
								mem64[a1 + t1 * 8] = t0
								t1 += 1
							end
						else
							// 16B RGBA32F
							while t1 <u a3 do
								a0 := t1
								a0 <<= 4
								a0 += a1
								t0 = mem64[stack + frame.row_p]
								a2 = mem64[t0 + 0]
								mem64[a0 + 0] = a2
								a2 = mem64[t0 + 8]
								mem64[a0 + 8] = a2
								t1 += 1
							end
						end
						y += 1
						goto .cy_lp
					end
				end
				.clr_mrt_nx:
				i += 1
				goto .clr_mrt_lp

				.do_depth:
				a2:32 = mem32[pass + bt.Pass.depth_tex + bt.Handle.gen]
				if a2:32 ~= 0 then
					a0:32 = mem32[pass + bt.Pass.depth_tex + bt.Handle.id]
					t1:32 = mem32[cdev + CpuDev.texs_cap]
					if a0:32 >=u t1:32 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					movi @t1, CpuTexRec.SIZE
					t1 *= a0
					a1 = mem64[cdev + CpuDev.texs_ptr]
					a1 += t1
					t0:32 = mem32[a1 + CpuTexRec.gen]
					if t0:32 ~= a2:32 then
						r0 = bt.Status.INVALID
						goto .bp_done
					end
					a2 = mem64[a1 + CpuTexRec.cpu_va]
					mem64[cst + CpuCmdState.depth_ptr] = a2
					a3:32 = mem32[a1 + CpuTexRec.pitch]
					mem32[cst + CpuCmdState.depth_pitch] = a3:32
					t0:32 = mem32[a1 + CpuTexRec.slice_pitch]
					mem32[cst + CpuCmdState.depth_slice] = t0:32
					t0:32 = mem32[a1 + CpuTexRec.format]
					mem32[cst + CpuCmdState.depth_fmt] = t0:32
					if t0:32 == bt.Format.D32F_S8 then
						mem32[cst + CpuCmdState.stencil_fmt] = t0:32
					end
					a0:32 = mem32[a1 + CpuTexRec.width]
					mem32[cst + CpuCmdState.depth_w] = a0:32
					a1:32 = mem32[a1 + CpuTexRec.height]
					mem32[cst + CpuCmdState.depth_h] = a1:32
					t0:32 = mem32[cst + CpuCmdState.color_w]
					if t0:32 == 0 then
						mem32[cst + CpuCmdState.color_w] = a0:32
						mem32[cst + CpuCmdState.color_h] = a1:32
					end
					t0:32 = mem32[pass + bt.Pass.depth_load]
					if t0:32 == bt.Load.CLEAR then
						if a2 ~= 0 then
							t1:32 = mem32[pass + bt.Pass.clear_depth]
							mem32[stack + frame.w] = a0:32
							mem32[stack + frame.h] = a1:32
							mem64[stack + frame.row_p] = a2
							mem32[stack + frame.pitch] = a3:32
							a0:32 = t1:32
							t0 := a0
							t0 <<= 32
							a0 |= t0 // packed u64 = (d << 32) | d
							y = 0
							.dy_lp:
							t0:32 = mem32[stack + frame.h]
							if y >=u t0 then
								goto .dy_done
							end
							t0:32 = mem32[stack + frame.pitch]
							t0 *= y
							a2 = mem64[stack + frame.row_p]
							a2 += t0
							a1:32 = mem32[stack + frame.w]
							a3:32 = a1:32
							a3:32 &= -4
							i = 0
							while i <u a3 do
								mem64[a2 + 0] = a0
								mem64[a2 + 8] = a0
								a2 += 16
								i += 4
							end
							while i <u a1 do
								mem32[a2] = t1:32
								a2 += 4
								i += 1
							end
							y += 1
							goto .dy_lp
							.dy_done:
						end
					end
				end

				// Initialize viewport & scissor from Pass.vp (defaulting to color_w x color_h)
				t0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.w]
				if t0:32 == 0 then
					t0:32 = 0
					mem32[cst + CpuCmdState.vp_x] = t0:32
					mem32[cst + CpuCmdState.vp_y] = t0:32
					t0:32 = mem32[cst + CpuCmdState.color_w]
					mem32[cst + CpuCmdState.vp_w] = t0:32
					t0:32 = mem32[cst + CpuCmdState.color_h]
					mem32[cst + CpuCmdState.vp_h] = t0:32
				else
					t0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.x]
					mem32[cst + CpuCmdState.vp_x] = t0:32
					t0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.y]
					mem32[cst + CpuCmdState.vp_y] = t0:32
					t0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.w]
					mem32[cst + CpuCmdState.vp_w] = t0:32
					t0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.h]
					mem32[cst + CpuCmdState.vp_h] = t0:32
				end
				t0:32 = mem32[cst + CpuCmdState.vp_x]
				mem32[cst + CpuCmdState.sc_x] = t0:32
				t0:32 = mem32[cst + CpuCmdState.vp_y]
				mem32[cst + CpuCmdState.sc_y] = t0:32
				t0:32 = mem32[cst + CpuCmdState.vp_w]
				mem32[cst + CpuCmdState.sc_w] = t0:32
				t0:32 = mem32[cst + CpuCmdState.vp_h]
				mem32[cst + CpuCmdState.sc_h] = t0:32

				.bp_finish:
				a0 = mem64[stack + frame.cmd]
				t0:32 = bt.CmdState.IN_PASS
				mem32[a0 + bt.Cmd.state] = t0:32
				t0:32 = mem32[a0 + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_GFX
				mem32[a0 + bt.Cmd.flags] = t0:32
				r0 = bt.Status.OK
				.bp_done:
			end
			ret
		end

	align 4
	viewport:
		do
			let cmd @ abi.arg0, vp @ abi.arg1, cst @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			cst = mem64[cmd + bt.Cmd.dev]
			cst = mem64[cst + bt.Device.state]
			cst += CpuDev.cmd
			t1:32 = mem32[vp + bt.Viewport.x]
			mem32[cst + CpuCmdState.vp_x] = t1:32
			t1:32 = mem32[vp + bt.Viewport.y]
			mem32[cst + CpuCmdState.vp_y] = t1:32
			t1:32 = mem32[vp + bt.Viewport.w]
			mem32[cst + CpuCmdState.vp_w] = t1:32
			t1:32 = mem32[vp + bt.Viewport.h]
			mem32[cst + CpuCmdState.vp_h] = t1:32
			r0 = bt.Status.OK
			ret
		end

	align 4
	scissor:
		do
			let cmd @ abi.arg0, sc @ abi.arg1, cst @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			cst = mem64[cmd + bt.Cmd.dev]
			cst = mem64[cst + bt.Device.state]
			cst += CpuDev.cmd
			t1:32 = mem32[sc + bt.Rect.x]
			mem32[cst + CpuCmdState.sc_x] = t1:32
			t1:32 = mem32[sc + bt.Rect.y]
			mem32[cst + CpuCmdState.sc_y] = t1:32
			t1:32 = mem32[sc + bt.Rect.w]
			mem32[cst + CpuCmdState.sc_w] = t1:32
			t1:32 = mem32[sc + bt.Rect.h]
			mem32[cst + CpuCmdState.sc_h] = t1:32
			r0 = bt.Status.OK
			ret
		end

	align 4
	end_pass:
		do
			let cmd @ abi.s0, cdev @ abi.s1, cst @ abi.s2, i @ abi.s3, a0 @ abi.arg0
			let a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(rp: cgfx.ResolveParams), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .ep_done
				end
				cmd := a0
				t0 = mem64[cmd + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .ep_done
				end
				cdev = mem64[t0 + bt.Device.state]
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end

				// Automatic MSAA resolve at end_pass for any attachment with resolve_mode != 0
				cst := cdev
				cst += CpuDev.cmd
				i = 0
				.ep_res_lp:
				t0:32 = mem32[cst + CpuCmdState.color_count]
				if i >=u t0 then
					goto .ep_res_depth
				end
				t1 := cst
				t1 += CpuCmdState.resolve_mode
				t0:32 = mem32[t1 + i * 4]
				if t0:32 ~= 0 then
					t1 := cst
					t1 += CpuCmdState.resolve_tex
					t0 := i
					t0 <<= 3
					t1 += t0
					a0:32 = mem32[t1 + bt.Handle.id]
					a1:32 = mem32[t1 + bt.Handle.gen]
					if a1:32 ~= 0 then
						t0:32 = mem32[cdev + CpuDev.texs_cap]
						if a0:32 <u t0:32 then
							movi @t0, CpuTexRec.SIZE
							t0 *= a0
							t1 = mem64[cdev + CpuDev.texs_ptr]
							t1 += t0
							t0:32 = mem32[t1 + CpuTexRec.gen]
							if t0:32 == a1:32 then
								a0 := cst
								a0 += CpuCmdState.color_ptr
								a0 = mem64[a0 + i * 8]
								mem64[stack + frame.rp + cgfx.ResolveParams.src_ptr] = a0
								a0 = mem64[t1 + CpuTexRec.cpu_va]
								mem64[stack + frame.rp + cgfx.ResolveParams.dst_ptr] = a0
								a0 := cst
								a0 += CpuCmdState.color_pitch
								a0:32 = mem32[a0 + i * 4]
								mem32[stack + frame.rp + cgfx.ResolveParams.src_pitch] = a0:32
								a0 := cst
								a0 += CpuCmdState.color_slice
								a0:32 = mem32[a0 + i * 4]
								mem32[stack + frame.rp + cgfx.ResolveParams.src_slice_pitch] = a0:32
								a0:32 = mem32[t1 + CpuTexRec.pitch]
								mem32[stack + frame.rp + cgfx.ResolveParams.dst_pitch] = a0:32
								a0:32 = mem32[cst + CpuCmdState.pass_samples]
								mem32[stack + frame.rp + cgfx.ResolveParams.src_samples] = a0:32
								a0:32 = mem32[cst + CpuCmdState.color_w]
								mem32[stack + frame.rp + cgfx.ResolveParams.width] = a0:32
								a0:32 = mem32[cst + CpuCmdState.color_h]
								mem32[stack + frame.rp + cgfx.ResolveParams.height] = a0:32
								a0 := cst
								a0 += CpuCmdState.color_fmt
								a0:32 = mem32[a0 + i * 4]
								mem32[stack + frame.rp + cgfx.ResolveParams.format] = a0:32
								a0 := cst
								a0 += CpuCmdState.resolve_mode
								a0:32 = mem32[a0 + i * 4]
								mem32[stack + frame.rp + cgfx.ResolveParams.mode] = a0:32
								addr_stack @a0, frame.rp
								invoke cgfx.resolve_msaa_pixels
							end
						end
					end
				end
				i += 1
				goto .ep_res_lp

				.ep_res_depth:
				t0:32 = mem32[cst + CpuCmdState.depth_resolve_mode]
				if t0:32 ~= 0 then
					a0:32 = mem32[cst + CpuCmdState.depth_resolve_tex + bt.Handle.id]
					a1:32 = mem32[cst + CpuCmdState.depth_resolve_tex + bt.Handle.gen]
					if a1:32 ~= 0 then
						t0:32 = mem32[cdev + CpuDev.texs_cap]
						if a0:32 <u t0:32 then
							movi @t0, CpuTexRec.SIZE
							t0 *= a0
							t1 = mem64[cdev + CpuDev.texs_ptr]
							t1 += t0
							t0:32 = mem32[t1 + CpuTexRec.gen]
							if t0:32 == a1:32 then
								a0 = mem64[cst + CpuCmdState.depth_ptr]
								mem64[stack + frame.rp + cgfx.ResolveParams.src_ptr] = a0
								a0 = mem64[t1 + CpuTexRec.cpu_va]
								mem64[stack + frame.rp + cgfx.ResolveParams.dst_ptr] = a0
								a0:32 = mem32[cst + CpuCmdState.depth_pitch]
								mem32[stack + frame.rp + cgfx.ResolveParams.src_pitch] = a0:32
								a0:32 = mem32[cst + CpuCmdState.depth_slice]
								mem32[stack + frame.rp + cgfx.ResolveParams.src_slice_pitch] = a0:32
								a0:32 = mem32[t1 + CpuTexRec.pitch]
								mem32[stack + frame.rp + cgfx.ResolveParams.dst_pitch] = a0:32
								a0:32 = mem32[cst + CpuCmdState.pass_samples]
								mem32[stack + frame.rp + cgfx.ResolveParams.src_samples] = a0:32
								a0:32 = mem32[cst + CpuCmdState.depth_w]
								mem32[stack + frame.rp + cgfx.ResolveParams.width] = a0:32
								a0:32 = mem32[cst + CpuCmdState.depth_h]
								mem32[stack + frame.rp + cgfx.ResolveParams.height] = a0:32
								a0:32 = mem32[cst + CpuCmdState.depth_fmt]
								mem32[stack + frame.rp + cgfx.ResolveParams.format] = a0:32
								a0:32 = mem32[cst + CpuCmdState.depth_resolve_mode]
								mem32[stack + frame.rp + cgfx.ResolveParams.mode] = a0:32
								addr_stack @a0, frame.rp
								invoke cgfx.resolve_msaa_pixels
							end
						end
					end
				end

				t0:32 = 0
				mem32[cdev + CpuDev.bin + CpuPassBin.states_len] = t0:32
				mem32[cst + CpuCmdState.in_pass] = t0:32
				t0:32 = bt.CmdState.RECORDING
				mem32[cmd + bt.Cmd.state] = t0:32
				r0 = bt.Status.OK
				.ep_done:
			end
			ret
		end

	align 4
	set_dynamic_state:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[a0 + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[t0 + bt.Device.lost]
				if t1:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0 = mem64[t0 + bt.Device.state]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := t0
				a0 += CpuDev.cmd + CpuCmdState.dyn
				movi @a2, bt.DynamicState.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	resolve_msaa:
		do
			let cmd @ abi.s0, desc @ abi.s1, cdev @ abi.s2, src_t @ abi.s3, dst_t @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctmp: bt.Caps, sd: bt.TextureDesc, dd: bt.TextureDesc, rp: cgfx.ResolveParams), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				desc := a1
				t0 = mem64[cmd + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[t0 + bt.Device.lost]
				if t1:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[t0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.in_pass]
				if t1:32 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Lookup src_tex and dst_tex
				a0:32 = mem32[desc + bt.ResolveDesc.src_tex + bt.Handle.id]
				a1:32 = mem32[desc + bt.ResolveDesc.src_tex + bt.Handle.gen]
				if a1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[cdev + CpuDev.texs_cap]
				if a0:32 >=u t1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @t1, CpuTexRec.SIZE
				t1 *= a0
				src_t = mem64[cdev + CpuDev.texs_ptr]
				src_t += t1
				t0:32 = mem32[src_t + CpuTexRec.gen]
				if t0:32 ~= a1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end

				a0:32 = mem32[desc + bt.ResolveDesc.dst_tex + bt.Handle.id]
				a1:32 = mem32[desc + bt.ResolveDesc.dst_tex + bt.Handle.gen]
				if a1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[cdev + CpuDev.texs_cap]
				if a0:32 >=u t1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @t1, CpuTexRec.SIZE
				t1 *= a0
				dst_t = mem64[cdev + CpuDev.texs_ptr]
				dst_t += t1
				t0:32 = mem32[dst_t + CpuTexRec.gen]
				if t0:32 ~= a1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Validate via core.validate_resolve
				addr_stack @a0, frame.sd
				a1 = bt.TextureDesc.SIZE
				invoke core._zero
				addr_stack @a0, frame.dd
				a1 = bt.TextureDesc.SIZE
				invoke core._zero
				t0:32 = mem32[src_t + CpuTexRec.width]
				mem32[stack + frame.sd + bt.TextureDesc.width] = t0:32
				t0:32 = mem32[src_t + CpuTexRec.height]
				mem32[stack + frame.sd + bt.TextureDesc.height] = t0:32
				t0:32 = mem32[src_t + CpuTexRec.format]
				mem32[stack + frame.sd + bt.TextureDesc.format] = t0:32
				t0:32 = mem32[src_t + CpuTexRec.samples]
				mem32[stack + frame.sd + bt.TextureDesc.samples] = t0:32
				t0:32 = mem32[src_t + CpuTexRec.layers]
				mem32[stack + frame.sd + bt.TextureDesc.layers] = t0:32

				t0:32 = mem32[dst_t + CpuTexRec.width]
				mem32[stack + frame.dd + bt.TextureDesc.width] = t0:32
				t0:32 = mem32[dst_t + CpuTexRec.height]
				mem32[stack + frame.dd + bt.TextureDesc.height] = t0:32
				t0:32 = mem32[dst_t + CpuTexRec.format]
				mem32[stack + frame.dd + bt.TextureDesc.format] = t0:32
				t0:32 = mem32[dst_t + CpuTexRec.samples]
				mem32[stack + frame.dd + bt.TextureDesc.samples] = t0:32
				t0:32 = mem32[dst_t + CpuTexRec.layers]
				mem32[stack + frame.dd + bt.TextureDesc.layers] = t0:32

				a0 = mem64[cmd + bt.Cmd.dev]
				addr_stack @a1, frame.ctmp
				invoke caps
				addr_stack @a0, frame.ctmp
				a1 := desc
				addr_stack @a2, frame.sd
				addr_stack @a3, frame.dd
				if_abi win64_x64
					// Reserve 48B (32B Win64 shadow + 16B aligned arg5) so [rsp + 32] never aliases frame locals!
					sub rsp, 48
					xor r10d, r10d
					mov [rsp + 32], r10
					call core.validate_resolve
					add rsp, 48
				elseif_arch x86
					xor r8d, r8d
					call core.validate_resolve
				else
					mov x4, #0
					bl core.validate_resolve
				end
				if r0 ~= bt.Status.OK then
					goto .done
				end

				// Execute reference MSAA resolve
				t0 = mem64[src_t + CpuTexRec.cpu_va]
				mem64[stack + frame.rp + cgfx.ResolveParams.src_ptr] = t0
				t0 = mem64[dst_t + CpuTexRec.cpu_va]
				mem64[stack + frame.rp + cgfx.ResolveParams.dst_ptr] = t0
				t0:32 = mem32[src_t + CpuTexRec.pitch]
				mem32[stack + frame.rp + cgfx.ResolveParams.src_pitch] = t0:32
				t0:32 = mem32[src_t + CpuTexRec.slice_pitch]
				mem32[stack + frame.rp + cgfx.ResolveParams.src_slice_pitch] = t0:32
				t0:32 = mem32[dst_t + CpuTexRec.pitch]
				mem32[stack + frame.rp + cgfx.ResolveParams.dst_pitch] = t0:32
				t0:32 = mem32[src_t + CpuTexRec.samples]
				mem32[stack + frame.rp + cgfx.ResolveParams.src_samples] = t0:32
				t0:32 = mem32[desc + bt.ResolveDesc.width]
				mem32[stack + frame.rp + cgfx.ResolveParams.width] = t0:32
				t0:32 = mem32[desc + bt.ResolveDesc.height]
				mem32[stack + frame.rp + cgfx.ResolveParams.height] = t0:32
				t0:32 = mem32[src_t + CpuTexRec.format]
				mem32[stack + frame.rp + cgfx.ResolveParams.format] = t0:32
				t0:32 = mem32[desc + bt.ResolveDesc.mode]
				mem32[stack + frame.rp + cgfx.ResolveParams.mode] = t0:32
				addr_stack @a0, frame.rp
				invoke cgfx.resolve_msaa_pixels
				.done:
			end
			ret
		end

	// ---- Dynamically Growable Per-Pass 64x64 Tile Binning Engine (Zero Caps, Zero Leaks) ----

	// _bin_grow(ptr_slot: arg0, bytes_slot: arg1, need_bytes: arg2, preserve: arg3) -> new_ptr (0 on OOM)
	align 4
	_bin_grow:
		do
			let pslot @ abi.s0, bslot @ abi.s1, need @ abi.s2, pres @ abi.s3, nptr @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				pslot := a0
				bslot := a1
				need := a2
				pres := a3
				r0 = mem64[pslot]
				t0 = mem64[bslot]
				if r0 ~= 0 then
					if t0 >=u need then
						goto .done
					end
				end
				// Page-align need and grow at least 2x previous allocation (zero artificial caps!)
				t1 := need
				t1 += 4095
				t1 &= -4096
				if t1 == 0 then
					t1 = 4096
				end
				a0 := t0
				a0 <<= 1
				if a0 >u t1 then
					t1 := a0
				end
				need := t1 // new_bytes
				a0 := need
				invoke vm.alloc_rw
				if r0 == 0 then
					goto .done
				end
				nptr := r0
				t0 = mem64[pslot]
				if t0 ~= 0 then
					t1 = mem64[bslot]
					if pres:32 ~= 0 then
						if t1 >u 0 then
							a0 := nptr
							a1 := t0
							a2 := t1
							invoke core._copy
						end
					end
					a0 = mem64[pslot]
					a1 = mem64[bslot]
					invoke vm.free
				end
				mem64[pslot] = nptr
				mem64[bslot] = need
				r0 := nptr
				.done:
			end
			ret
		end

	// _free_pass_bin(cdev: arg0) — frees all dynamic vm.alloc_rw pass-bin buffers on device close()
	align 4
	_free_pass_bin:
		do
			let bin @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
			frame save abi.lr, abi.s0, align 16
				bin := a0
				bin += CpuDev.bin
				a0 = mem64[bin + CpuPassBin.tris_ptr]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.tris_bytes]
					invoke vm.free
				end
				a0 = mem64[bin + CpuPassBin.states_ptr]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.states_bytes]
					invoke vm.free
				end
				a0 = mem64[bin + CpuPassBin.draws_ptr]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.draws_bytes]
					invoke vm.free
				end
				a0 = mem64[bin + CpuPassBin.chunks_ptr]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.chunks_bytes]
					invoke vm.free
				end
				a0 = mem64[bin + CpuPassBin.chunk_cnts]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.chunk_cbytes]
					invoke vm.free
				end
				a0 = mem64[bin + CpuPassBin.tcnt_ptr]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.tcnt_bytes]
					invoke vm.free
				end
				a0 = mem64[bin + CpuPassBin.tlist_ptr]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.tlist_bytes]
					invoke vm.free
				end
				a0 = mem64[bin + CpuPassBin.ms_vb_ptr]
				if a0 ~= 0 then
					a1 = mem64[bin + CpuPassBin.ms_vb_bytes]
					invoke vm.free
				end
				a0 := bin
				movi @a1, CpuPassBin.SIZE
				invoke core._zero
			end
			ret
		end

	// _flush_pass_bins(cdev: arg0)
	// Phase 1: ONE pool.parallel_for across ALL geometry chunks of ALL queued draws in the pass (ZERO per-draw futex wakes, ZERO 25MB TriSetup compaction!)
	// Phase 2: Zero-copy O(N) 64x64 tile-binning + ONE pool.parallel_for across all 64x64 screen tiles!
	align 4
	_flush_pass_bins:
		do
			let cdev @ abi.s0, bin @ abi.s1, tris @ abi.s2, ci @ abi.s3, nchk @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tjob: TileJob, tcur_ptr: u64, total_refs: u64, ntiles: u32, non_empty: u32, cur_tid: u32, end_tid: u32, tx0: u32, tx1: u32, ty: u32, ty1: u32), align 16
				cdev := a0
				// Lazily initialize worker pool on first parallel workload
				invoke _cpu_ensure_pool
				bin := cdev
				bin += CpuDev.bin
				nchk:32 = mem32[bin + CpuPassBin.chunks_len]
				if nchk:32 == 0 then
					goto .reset
				end

				// Resolve target dimensions
				a0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_w]
				a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_h]
				if a0:32 == 0 then
					a0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_w]
					a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_h]
				end
				if a0:32 == 0 then
					goto .reset
				end
				if a1:32 == 0 then
					goto .reset
				end
				mem32[stack + frame.tjob + TileJob.target_w] = a0:32
				mem32[stack + frame.tjob + TileJob.target_h] = a1:32
				// 64x64 tile grid: tw = (w + 63) >> 6, th = (h + 63) >> 6
				a0:32 += TILE_SZ - 1
				a0:32 >>= TILE_SHIFT
				a1:32 += TILE_SZ - 1
				a1:32 >>= TILE_SHIFT
				mem32[stack + frame.tjob + TileJob.tw] = a0:32
				mem32[stack + frame.tjob + TileJob.th] = a1:32
				a2:32 = a0:32
				a2:32 *= a1:32
				if a2:32 == 0 then
					goto .reset
				end
				mem32[stack + frame.ntiles] = a2:32

				// ---- Phase 1: Whole-Pass Parallel Geometry (ONE pool.parallel_for across ALL draws!) ----
				a0 := bin
				a0 += CpuPassBin.tris_ptr
				a1 := bin
				a1 += CpuPassBin.tris_bytes
				a2:32 = mem32[bin + CpuPassBin.tris_slots]
				if a2:32 == 0 then
					goto .reset
				end
				movi @a3, TriSetup.SIZE
				a2 *= a3
				a3 = 0
				invoke _bin_grow
				if r0 == 0 then
					goto .reset
				end
				tris := r0

				a0 := bin
				a0 += CpuPassBin.chunk_cnts
				a1 := bin
				a1 += CpuPassBin.chunk_cbytes
				a2:32 = nchk:32
				a2 <<= 2
				a3 = 0
				invoke _bin_grow
				if r0 == 0 then
					goto .reset
				end

				t0:32 = mem32[cdev + CpuDev.wpool + pool.Pool.num_spawned]
				if nchk:32 >u 1 then
					if t0:32 ~= 0 then
						a0 := cdev
						a0 += CpuDev.wpool
						a1:32 = nchk:32
						addr.near @a2, _geom_chunk_task
						a3 := cdev
						invoke pool.parallel_for
						goto .geom_done
					end
				end
				// Single chunk or single-core: execute inline with ZERO futex wake!
				ci = 0
				while ci:32 <u nchk:32 do
					a0:32 = ci:32
					a1 = 0
					a2 := cdev
					invoke _geom_chunk_task
					ci += 1
				end
				.geom_done:

				// ---- Phase 2: Zero-Copy O(N) 64x64 Tile Binning ----
				// Ensure tcnt_ptr holds 3 * ntiles u32s: [tcnt | toff | tcur]
				a0 := bin
				a0 += CpuPassBin.tcnt_ptr
				a1 := bin
				a1 += CpuPassBin.tcnt_bytes
				a2:32 = mem32[stack + frame.ntiles]
				t0:32 = a2:32
				a2 += t0
				a2 += t0
				a2 <<= 2
				a3 = 0
				invoke _bin_grow
				if r0 == 0 then
					goto .reset
				end
				mem64[stack + frame.tjob + TileJob.tcnt_ptr] = r0
				t0:32 = mem32[stack + frame.ntiles]
				t0 <<= 2
				a0 := r0
				a0 += t0
				mem64[stack + frame.tjob + TileJob.toff_ptr] = a0
				a0 += t0
				mem64[stack + frame.tcur_ptr] = a0
				// Zero tcnt[0..ntiles-1]
				a0 = mem64[stack + frame.tjob + TileJob.tcnt_ptr]
				a1 := t0
				invoke core._zero

				// Pass 1: Count triangle references per 64x64 tile directly over chunk slices (ZERO copy!)
				t0 = 0
				mem64[stack + frame.total_refs] = t0
				ci = 0
				.cnt_chk_lp:
				if ci:32 >=u nchk:32 then
					goto .cnt_dn
				end
				t0 = mem64[bin + CpuPassBin.chunk_cnts]
				t1:32 = mem32[t0 + ci * 4]
				if t1:32 == 0 then
					ci += 1
					goto .cnt_chk_lp
				end
				t0 := ci
				t0 <<= 4 // * ChunkMeta.SIZE (16)
				a0 = mem64[bin + CpuPassBin.chunks_ptr]
				a0 += t0
				a0:32 = mem32[a0 + ChunkMeta.out_slot]
				mem32[stack + frame.cur_tid] = a0:32
				a0:32 += t1:32
				mem32[stack + frame.end_tid] = a0:32

				.cnt_tri_lp:
				a0:32 = mem32[stack + frame.cur_tid]
				a1:32 = mem32[stack + frame.end_tid]
				if a0:32 >=u a1:32 then
					ci += 1
					goto .cnt_chk_lp
				end
				t0 := a0
				movi @t1, TriSetup.SIZE
				t0 *= t1
				t0 += tris
				a0:32 = mem32[t0 + TriSetup.x0]
				a1:32 = mem32[t0 + TriSetup.x1]
				a2:32 = mem32[t0 + TriSetup.y0]
				a3:32 = mem32[t0 + TriSetup.y1]
				if a0:32 <u a1:32 then
					if a2:32 <u a3:32 then
						a0:32 >>= TILE_SHIFT
						a1:32 -= 1
						a1:32 >>= TILE_SHIFT
						a2:32 >>= TILE_SHIFT
						a3:32 -= 1
						a3:32 >>= TILE_SHIFT
						mem32[stack + frame.tx0] = a0:32
						mem32[stack + frame.tx1] = a1:32
						mem32[stack + frame.ty] = a2:32
						mem32[stack + frame.ty1] = a3:32
						// Accumulate total_refs += (tx1 - tx0 + 1) * (ty1 - ty0 + 1) once per triangle
						t0:32 = a1:32
						t0:32 -= a0:32
						t0:32 += 1
						t1:32 = a3:32
						t1:32 -= a2:32
						t1:32 += 1
						t0 *= t1
						t1 = mem64[stack + frame.total_refs]
						t1 += t0
						mem64[stack + frame.total_refs] = t1
						t1 = mem64[stack + frame.tjob + TileJob.tcnt_ptr]
						.cnt_ylp:
						a2:32 = mem32[stack + frame.ty]
						a3:32 = mem32[stack + frame.ty1]
						if a2:32 >u a3:32 then
							goto .cnt_nx
						end
						t0:32 = mem32[stack + frame.tjob + TileJob.tw]
						a3:32 = a2:32
						a3:32 *= t0:32
						a0:32 = mem32[stack + frame.tx0]
						a3:32 += a0:32
						a1:32 = mem32[stack + frame.tx1]
						.cnt_xlp:
						if a0:32 >u a1:32 then
							t0:32 = mem32[stack + frame.ty]
							t0:32 += 1
							mem32[stack + frame.ty] = t0:32
							goto .cnt_ylp
						end
						t0:32 = mem32[t1 + a3 * 4]
						t0:32 += 1
						mem32[t1 + a3 * 4] = t0:32
						a3:32 += 1
						a0:32 += 1
						goto .cnt_xlp
					end
				end
				.cnt_nx:
				t0:32 = mem32[stack + frame.cur_tid]
				t0:32 += 1
				mem32[stack + frame.cur_tid] = t0:32
				goto .cnt_tri_lp
				.cnt_dn:

				t0 = mem64[stack + frame.total_refs]
				if t0 == 0 then
					goto .reset
				end
				movi @t1, 0x3FFFFFFF
				if t0 >u t1 then
					goto .reset
				end

				// Pass 2: Exclusive prefix sum toff[t] = tcur[t] = running sum; count non-empty tiles
				a1 = mem64[stack + frame.tjob + TileJob.toff_ptr]
				a2 = mem64[stack + frame.tcur_ptr]
				a3:32 = mem32[stack + frame.ntiles]
				t0:32 = 0 // sum
				t1:32 = 0 // non_empty
				ci = 0
				while ci:32 <u a3:32 do
					mem32[a1 + ci * 4] = t0:32
					mem32[a2 + ci * 4] = t0:32
					r0 = mem64[stack + frame.tjob + TileJob.tcnt_ptr]
					r0:32 = mem32[r0 + ci * 4]
					if r0:32 ~= 0 then
						t0:32 += r0:32
						t1:32 += 1
					end
					ci += 1
				end
				mem32[stack + frame.non_empty] = t1:32

				// Ensure tlist_ptr holds total_refs u32s
				a0 := bin
				a0 += CpuPassBin.tlist_ptr
				a1 := bin
				a1 += CpuPassBin.tlist_bytes
				a2 = mem64[stack + frame.total_refs]
				a2 <<= 2
				a3 = 0
				invoke _bin_grow
				if r0 == 0 then
					goto .reset
				end
				mem64[stack + frame.tjob + TileJob.tlist_ptr] = r0

				// Pass 3: Scatter direct TriSetup slot indices into tile lists in EXACT ascending draw & chunk order!
				ci = 0
				.sct_chk_lp:
				if ci:32 >=u nchk:32 then
					goto .sct_dn
				end
				t0 = mem64[bin + CpuPassBin.chunk_cnts]
				t1:32 = mem32[t0 + ci * 4]
				if t1:32 == 0 then
					ci += 1
					goto .sct_chk_lp
				end
				t0 := ci
				t0 <<= 4
				a0 = mem64[bin + CpuPassBin.chunks_ptr]
				a0 += t0
				a0:32 = mem32[a0 + ChunkMeta.out_slot]
				mem32[stack + frame.cur_tid] = a0:32
				a0:32 += t1:32
				mem32[stack + frame.end_tid] = a0:32

				.sct_tri_lp:
				a0:32 = mem32[stack + frame.cur_tid]
				a1:32 = mem32[stack + frame.end_tid]
				if a0:32 >=u a1:32 then
					ci += 1
					goto .sct_chk_lp
				end
				t0 := a0
				movi @t1, TriSetup.SIZE
				t0 *= t1
				t0 += tris
				a0:32 = mem32[t0 + TriSetup.x0]
				a1:32 = mem32[t0 + TriSetup.x1]
				a2:32 = mem32[t0 + TriSetup.y0]
				a3:32 = mem32[t0 + TriSetup.y1]
				if a0:32 <u a1:32 then
					if a2:32 <u a3:32 then
						a0:32 >>= TILE_SHIFT
						a1:32 -= 1
						a1:32 >>= TILE_SHIFT
						a2:32 >>= TILE_SHIFT
						a3:32 -= 1
						a3:32 >>= TILE_SHIFT
						mem32[stack + frame.tx0] = a0:32
						mem32[stack + frame.tx1] = a1:32
						mem32[stack + frame.ty] = a2:32
						mem32[stack + frame.ty1] = a3:32
						r0 = mem64[stack + frame.tjob + TileJob.tlist_ptr]
						t1 = mem64[stack + frame.tcur_ptr]
						a1:32 = mem32[stack + frame.cur_tid]
						.sct_ylp:
						a2:32 = mem32[stack + frame.ty]
						a3:32 = mem32[stack + frame.ty1]
						if a2:32 >u a3:32 then
							goto .sct_nx
						end
						t0:32 = mem32[stack + frame.tjob + TileJob.tw]
						a3:32 = a2:32
						a3:32 *= t0:32
						t0:32 = mem32[stack + frame.tx0]
						a3:32 += t0:32
						a2:32 = mem32[stack + frame.tx1]
						a2:32 -= t0:32
						a2:32 += 1
						.sct_xlp:
						if a2:32 == 0 then
							t0:32 = mem32[stack + frame.ty]
							t0:32 += 1
							mem32[stack + frame.ty] = t0:32
							goto .sct_ylp
						end
						t0:32 = mem32[t1 + a3 * 4]
						mem32[r0 + t0 * 4] = a1:32
						t0:32 += 1
						mem32[t1 + a3 * 4] = t0:32
						a3:32 += 1
						a2:32 -= 1
						goto .sct_xlp
					end
				end
				.sct_nx:
				t0:32 = mem32[stack + frame.cur_tid]
				t0:32 += 1
				mem32[stack + frame.cur_tid] = t0:32
				goto .sct_tri_lp
				.sct_dn:

				// Pass 4: Rasterize all 64x64 tiles (1 tile or 1-thread -> inline zero-futex; else ONE pool.parallel_for!)
				mem64[stack + frame.tjob + TileJob.cdev] = cdev
				t0:32 = mem32[stack + frame.non_empty]
				t1:32 = mem32[cdev + CpuDev.wpool + pool.Pool.num_spawned]
				if t0:32 <=u 1 then
					goto .inline_tiles
				end
				if t1:32 == 0 then
					goto .inline_tiles
				end
				a0 := cdev
				a0 += CpuDev.wpool
				a1:32 = mem32[stack + frame.ntiles]
				addr.near @a2, _raster_tile_task
				addr_stack @a3, frame.tjob
				invoke pool.parallel_for
				goto .reset

				.inline_tiles:
				ci = 0
				.inl_lp:
				t0:32 = mem32[stack + frame.ntiles]
				if ci:32 >=u t0:32 then
					goto .reset
				end
				t1 = mem64[stack + frame.tjob + TileJob.tcnt_ptr]
				t0:32 = mem32[t1 + ci * 4]
				if t0:32 ~= 0 then
					a0:32 = ci:32
					a1 = 0
					addr_stack @a2, frame.tjob
					invoke _raster_tile_task
				end
				ci += 1
				goto .inl_lp

				.reset:
				t0:32 = 0
				mem32[bin + CpuPassBin.tris_slots] = t0:32
				mem32[bin + CpuPassBin.states_len] = t0:32
				mem32[bin + CpuPassBin.draws_len] = t0:32
				mem32[bin + CpuPassBin.chunks_len] = t0:32
			end
			ret
		end

	// ---- Multi-Core 64x64 Screen-Tile 2x2-Quad Rasterizer ----

	// _raster_tile_task(tile_idx: arg0, worker_id: arg1, job_ptr: arg2)
	// Rasterizes ALL binned triangles overlapping disjoint 64x64 screen tile `tile_idx` in exact submission order!
	// Zero inter-tile data races, zero cache-line false sharing (64px * 4B = 256B = 4 cache lines), L1-cache resident!
	align 64, nop
	_raster_tile_task:
		do
			let job @ abi.s0, cdev @ abi.s1, tri @ abi.s2, qy @ abi.s3, qx @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wctx: cabi.CpuWaveCtx, cur_pipe: u64, cur_st: u64, pcp: cgfx.PixelCommitParams, wid: u32, tile_x0: u32, tile_x1: u32, tile_y0: u32, tile_y1: u32, x_min: u32, y_min: u32, y_end: u32, x_end: u32, qx0: u32, qy0: u32, cur_k: u32, end_k: u32, prev_st: u32, can_dual: u32, dual: u32, qx_step: u32, voff: u32, cov: u64, cov_b: u64, lane: u32, slot: u32, mrt: u32, ww_bytes: u32, ebase: i64[3], erow: i64[3], sx: i64[3], sy: i64[3], eq: i64[3], w0: u32[4], w1: u32[4], w2: u32[4], zq: u32[4], w0_b: u32[4], w1_b: u32[4], w2_b: u32[4], zq_b: u32[4], rgba: u32[4], px4: u32[4]), align 16
				mem32[stack + frame.wid] = a1:32
				job := a2
				cdev = mem64[job + TileJob.cdev]
				// Check tile triangle count first (instant return for empty tiles!)
				t0 = mem64[job + TileJob.tcnt_ptr]
				t1:32 = mem32[t0 + a0 * 4]
				if t1:32 == 0 then
					goto .done
				end
				t0 = mem64[job + TileJob.toff_ptr]
				a3:32 = mem32[t0 + a0 * 4]
				mem32[stack + frame.cur_k] = a3:32
				a3:32 += t1:32
				mem32[stack + frame.end_k] = a3:32

				// Compute disjoint 64x64 tile bounds [tile_x0..tile_x1) x [tile_y0..tile_y1)
				a1:32 = mem32[job + TileJob.tw]
				invoke _udivmod_u32 // r0 = tile_y, r1 = tile_x
				r1:32 <<= TILE_SHIFT
				mem32[stack + frame.tile_x0] = r1:32
				r1:32 += TILE_SZ
				t0:32 = mem32[job + TileJob.target_w]
				if r1:32 >u t0:32 then
					r1:32 = t0:32
				end
				mem32[stack + frame.tile_x1] = r1:32
				r0:32 <<= TILE_SHIFT
				mem32[stack + frame.tile_y0] = r0:32
				r0:32 += TILE_SZ
				t0:32 = mem32[job + TileJob.target_h]
				if r0:32 >u t0:32 then
					r0:32 = t0:32
				end
				mem32[stack + frame.tile_y1] = r0:32

				// Setup invariant CpuWaveCtx fields & 2x2 quad center offsets ONCE per 64x64 tile!
				addr_stack @a0, frame.wctx
				a1 = cabi.CpuWaveCtx.SIZE
				invoke core._zero
				t0 = mem64[cdev + CpuDev.lds_mem]
				if t0 == 0 then
					goto .done
				end
				t1:32 = mem32[stack + frame.wid]
				a0:32 = mem32[cdev + CpuDev.num_threads]
				if t1:32 >=u a0:32 then
					t1:32 = 0
				end
				movi @a0, WORKER_SCRATCH_BYTES
				t1 *= a0
				t0 += t1
				movi @a0, WORKER_LDS_BYTES
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs] = t0
				movi @a0, WorkerWaveScratch.bary
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.bary_vals] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.helpers] = cdev
				t0:32 = shir.SH_STAGE_FRAGMENT
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.stage] = t0:32
				movi @t0:32, 0xFFFFFFFF
				mem32[stack + frame.prev_st] = t0:32

				// Walk every binned triangle in exact submission order cur_k .. end_k - 1
				.tile_tri_lp:
				t0:32 = mem32[stack + frame.cur_k]
				t1:32 = mem32[stack + frame.end_k]
				if t0:32 >=u t1:32 then
					goto .done
				end
				a0 = mem64[job + TileJob.tlist_ptr]
				a1:32 = mem32[a0 + t0 * 4] // tri_idx
				movi @t0, TriSetup.SIZE
				t0 *= a1
				tri = mem64[cdev + CpuDev.bin + CpuPassBin.tris_ptr]
				tri += t0

				// Bind PassDrawState only when state_id changes!
				a0:32 = mem32[tri + TriSetup.state_id]
				a1:32 = mem32[stack + frame.prev_st]
				if a0:32 ~= a1:32 then
					mem32[stack + frame.prev_st] = a0:32
					movi @t0, PassDrawState.SIZE
					t0 *= a0
					t1 = mem64[cdev + CpuDev.bin + CpuPassBin.states_ptr]
					t1 += t0
					mem64[stack + frame.cur_st] = t1
					a2 = mem64[t1 + PassDrawState.pipe]
					mem64[stack + frame.cur_pipe] = a2
					a3 := t1
					a3 += PassDrawState.fs_unifs
					mem64[stack + frame.wctx + cabi.CpuWaveCtx.uniforms] = a3
					a3 := t1
					a3 += PassDrawState.tex_descs
					mem64[stack + frame.wctx + cabi.CpuWaveCtx.tex_descs] = a3
					t0:32 = mem32[a2 + CpuPipeRec.fs + CpuExecProg.wave_width]
					if t0:32 == 0 then
						t0:32 = 4
					end
					mem32[stack + frame.wctx + cabi.CpuWaveCtx.wave_width] = t0:32
					t1:32 = t0:32
					t0:32 <<= 2
					mem32[stack + frame.ww_bytes] = t0:32
					// Enable 8-wide dual-quad (4x2) AVX2 FS when wave_width==8, 1-MRT opaque RGBA8/BGRA8, and no/LESS depth
					t0:32 = 0
					if t1:32 == 8 then
						t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_count]
						if t1:32 == 1 then
							t1:32 = mem32[a2 + CpuPipeRec.blend]
							if t1:32 == bt.Blend.OPAQUE then
								t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_fmt + 0]
								if t1:32 == bt.Format.RGBA8 then
									t0:32 = 1
								elseif t1:32 == bt.Format.BGRA8 then
									t0:32 = 1
								end
								if t0:32 ~= 0 then
									a3 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
									if a3 ~= 0 then
										t1:32 = mem32[a2 + CpuPipeRec.depth_cmp]
										if t1:32 ~= bt.Compare.AUTO then
											if t1:32 ~= bt.Compare.LESS then
												t0:32 = 0
											end
										end
									end
								end
							end
						end
					end
					mem32[stack + frame.can_dual] = t0:32
				end

				// Clamp triangle bbox to this tile's disjoint rect [tile_x0..tile_x1) x [tile_y0..tile_y1)
				a0:32 = mem32[tri + TriSetup.x0]
				t0:32 = mem32[stack + frame.tile_x0]
				if a0:32 <u t0:32 then
					a0:32 = t0:32
				end
				a1:32 = mem32[tri + TriSetup.x1]
				t1:32 = mem32[stack + frame.tile_x1]
				if a1:32 >u t1:32 then
					a1:32 = t1:32
				end
				if a0:32 >=u a1:32 then
					goto .tile_tri_nx
				end
				mem32[stack + frame.x_min] = a0:32
				mem32[stack + frame.x_end] = a1:32

				a2:32 = mem32[tri + TriSetup.y0]
				t0:32 = mem32[stack + frame.tile_y0]
				if a2:32 <u t0:32 then
					a2:32 = t0:32
				end
				a3:32 = mem32[tri + TriSetup.y1]
				t1:32 = mem32[stack + frame.tile_y1]
				if a3:32 >u t1:32 then
					a3:32 = t1:32
				end
				if a2:32 >=u a3:32 then
					goto .tile_tri_nx
				end
				mem32[stack + frame.y_min] = a2:32
				mem32[stack + frame.y_end] = a3:32

				// Extended Milestone 4 per-sample rasterizer path when MSAA / Stencil / Per-target Blend / Read-Only D/S / D32F_S8 is active
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.pass_samples]
				if t0:32 >u 1 then
					goto .tile_tri_ext
				end
				a0 = mem64[stack + frame.cur_pipe]
				t0:32 = mem32[a0 + CpuPipeRec.has_ext]
				if t0:32 ~= 0 then
					goto .tile_tri_ext
				end
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_fmt]
				if t0:32 == bt.Format.D32F_S8 then
					goto .tile_tri_ext
				end
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.pass_flags]
				t0:32 &= 3 // PASS_FLG_DEPTH_READ_ONLY | PASS_FLG_STENCIL_READ_ONLY
				if t0:32 ~= 0 then
					goto .tile_tri_ext
				end

				// Compute exact anchored i64 edge bases ONCE per triangle-in-tile at (qx0, qy0)
				a0:32 = mem32[stack + frame.x_min]
				a0:32 &= 0xFFFFFFFE
				mem32[stack + frame.qx0] = a0:32
				qy:32 = a2:32
				qy:32 &= 0xFFFFFFFE // align down to even quad y (>= tile_y0 since tile_y0 is multiple of 64!)
				mem32[stack + frame.qy0] = qy:32
				a0 <<= 4
				a0 += 8 // X0 = (i64(qx0) << 4) + 8
				a1 := qy
				a1 <<= 4
				a1 += 8 // Y0 = (i64(qy0) << 4) + 8

				// Edge 0: anchor (vx[1], vy[1]) + bias[0]
				t0 = smem32[tri + TriSetup.ea + 0]
				t1 := t0
				t1 <<= 4
				mem64[stack + frame.sx + 0] = t1
				a2 = smem32[tri + TriSetup.vx + 4]
				a3 := a0
				a3 -= a2
				t0 *= a3
				t1 = smem32[tri + TriSetup.eb + 0]
				a2 := t1
				a2 <<= 4
				mem64[stack + frame.sy + 0] = a2
				a3 = smem32[tri + TriSetup.vy + 4]
				a2 := a1
				a2 -= a3
				t1 *= a2
				t0 += t1
				a2 = smem32[tri + TriSetup.bias + 0]
				t0 += a2
				mem64[stack + frame.ebase + 0] = t0

				// Edge 1: anchor (vx[2], vy[2]) + bias[1]
				t0 = smem32[tri + TriSetup.ea + 4]
				t1 := t0
				t1 <<= 4
				mem64[stack + frame.sx + 8] = t1
				a2 = smem32[tri + TriSetup.vx + 8]
				a3 := a0
				a3 -= a2
				t0 *= a3
				t1 = smem32[tri + TriSetup.eb + 4]
				a2 := t1
				a2 <<= 4
				mem64[stack + frame.sy + 8] = a2
				a3 = smem32[tri + TriSetup.vy + 8]
				a2 := a1
				a2 -= a3
				t1 *= a2
				t0 += t1
				a2 = smem32[tri + TriSetup.bias + 4]
				t0 += a2
				mem64[stack + frame.ebase + 8] = t0

				// Edge 2: anchor (vx[0], vy[0]) + bias[2]
				t0 = smem32[tri + TriSetup.ea + 8]
				t1 := t0
				t1 <<= 4
				mem64[stack + frame.sx + 16] = t1
				a2 = smem32[tri + TriSetup.vx + 0]
				a3 := a0
				a3 -= a2
				t0 *= a3
				t1 = smem32[tri + TriSetup.eb + 8]
				a2 := t1
				a2 <<= 4
				mem64[stack + frame.sy + 16] = a2
				a3 = smem32[tri + TriSetup.vy + 0]
				a2 := a1
				a2 -= a3
				t1 *= a2
				t0 += t1
				a2 = smem32[tri + TriSetup.bias + 8]
				t0 += a2
				mem64[stack + frame.ebase + 16] = t0

				// Walk 2x2 pixel quads across clamped tile intersection
				.qy_lp:
				t0:32 = mem32[stack + frame.y_end]
				if qy:32 >=u t0:32 then
					goto .tile_tri_nx
				end
				a0:32 = qy:32
				a1:32 = mem32[stack + frame.qy0]
				a0:32 -= a1:32
				t0 = mem64[stack + frame.sy + 0]
				t0 *= a0
				t1 = mem64[stack + frame.ebase + 0]
				t0 += t1
				mem64[stack + frame.erow + 0] = t0
				t0 = mem64[stack + frame.sy + 8]
				t0 *= a0
				t1 = mem64[stack + frame.ebase + 8]
				t0 += t1
				mem64[stack + frame.erow + 8] = t0
				t0 = mem64[stack + frame.sy + 16]
				t0 *= a0
				t1 = mem64[stack + frame.ebase + 16]
				t0 += t1
				mem64[stack + frame.erow + 16] = t0

				qx:32 = mem32[stack + frame.qx0]

				.qx_lp:
				t0:32 = mem32[stack + frame.x_end]
				if qx:32 >=u t0:32 then
					qy:32 += 2
					goto .qy_lp
				end

				// Pure-GP exact i64 4-lane branchless 2x2 quad edge reject!
				t1:32 = qx:32
				t0:32 = mem32[stack + frame.qx0]
				t1:32 -= t0:32 // dx >= 0 (zero-extended i64 in t1)
				if_arch aarch64
					// x10 = dx -> returns 4-bit cov mask in w10 (t1)
					ldr x4, [sp, frame.sx + 0]
					ldr x5, [sp, frame.erow + 0]
					madd x6, x4, x10, x5
					str x6, [sp, frame.eq + 0]
					mov x0, x6
					add x1, x6, x4
					ldr x5, [sp, frame.sy + 0]
					add x2, x6, x5
					add x3, x1, x5

					ldr x4, [sp, frame.sx + 8]
					ldr x5, [sp, frame.erow + 8]
					madd x6, x4, x10, x5
					str x6, [sp, frame.eq + 8]
					orr x0, x0, x6
					add x7, x6, x4
					orr x1, x1, x7
					ldr x5, [sp, frame.sy + 8]
					add x6, x6, x5
					orr x2, x2, x6
					add x7, x7, x5
					orr x3, x3, x7

					ldr x4, [sp, frame.sx + 16]
					ldr x5, [sp, frame.erow + 16]
					madd x6, x4, x10, x5
					str x6, [sp, frame.eq + 16]
					orr x0, x0, x6
					add x7, x6, x4
					orr x1, x1, x7
					ldr x5, [sp, frame.sy + 16]
					add x6, x6, x5
					orr x2, x2, x6
					add x7, x7, x5
					orr x3, x3, x7

					and x4, x0, x1
					and x4, x4, x2
					and x4, x4, x3
					mov w10, 0
					tbnz x4, 63, .a_qskip
					mvn x0, x0
					lsr x0, x0, 63
					mvn x1, x1
					lsr x1, x1, 63
					lsl x1, x1, 1
					orr x0, x0, x1
					mvn x2, x2
					lsr x2, x2, 63
					lsl x2, x2, 2
					orr x0, x0, x2
					mvn x3, x3
					lsr x3, x3, 63
					lsl x3, x3, 3
					orr x0, x0, x3
					mov w10, w0
					.a_qskip:
				else
					// r11 = dx; volatile rax/rcx/rdx/r8/r9/r10/r11 ONLY (Win64 ABI safe!) -> 4-bit cov in r11d
					mov rax, qword [rsp + frame.sx + 0]
					mov r10, rax
					imul r10, r11
					add r10, qword [rsp + frame.erow + 0]
					mov qword [rsp + frame.eq + 0], r10
					mov r8, r10
					lea r9, [r10 + rax]
					mov rax, qword [rsp + frame.sy + 0]
					lea rcx, [r10 + rax]
					lea rdx, [r9 + rax]

					mov rax, qword [rsp + frame.sx + 8]
					mov r10, rax
					imul r10, r11
					add r10, qword [rsp + frame.erow + 8]
					mov qword [rsp + frame.eq + 8], r10
					or r8, r10
					add r10, rax
					or r9, r10
					mov rax, qword [rsp + frame.sy + 8]
					add r10, rax
					or rdx, r10
					mov r10, qword [rsp + frame.eq + 8]
					add r10, rax
					or rcx, r10

					mov rax, qword [rsp + frame.sx + 16]
					mov r10, rax
					imul r10, r11
					add r10, qword [rsp + frame.erow + 16]
					mov qword [rsp + frame.eq + 16], r10
					or r8, r10
					add r10, rax
					or r9, r10
					mov rax, qword [rsp + frame.sy + 16]
					add r10, rax
					or rdx, r10
					mov r10, qword [rsp + frame.eq + 16]
					add r10, rax
					or rcx, r10

					mov rax, r8
					and rax, r9
					and rax, rcx
					and rax, rdx
					xor r11d, r11d
					test rax, rax
					js .x_qskip
					not r8
					shr r8, 63
					not r9
					shr r9, 63
					shl r9, 1
					or r8, r9
					not rcx
					shr rcx, 63
					shl rcx, 2
					or r8, rcx
					not rdx
					shr rdx, 63
					shl rdx, 3
					or r8, rdx
					mov r11d, r8d
					.x_qskip:
				end

				if t1:32 == 0 then
					qx:32 += 2
					goto .qx_lp
				end

				// Fast 4-branch tile+bbox clip on 4-bit cov mask (t1) — guarantees disjoint tile pixel ownership & exact odd y_min!
				t0:32 = mem32[stack + frame.x_min]
				if qx:32 <u t0:32 then
					a0:32 = 0xA
					t1:32 &= a0:32 // clear left lanes 0, 2
				end
				a0:32 = qx:32
				a0:32 += 1
				t0:32 = mem32[stack + frame.x_end]
				if a0:32 >=u t0:32 then
					a0:32 = 0x5
					t1:32 &= a0:32 // clear right lanes 1, 3
				end
				t0:32 = mem32[stack + frame.y_min]
				if qy:32 <u t0:32 then
					t1:32 &= 0xC // clear top lanes 0, 1
				end
				a0:32 = qy:32
				a0:32 += 1
				t0:32 = mem32[stack + frame.y_end]
				if a0:32 >=u t0:32 then
					t1:32 &= 0x3 // clear bottom lanes 2, 3
				end
				if t1:32 == 0 then
					qx:32 += 2
					goto .qx_lp
				end
				mem64[stack + frame.cov] = t1

				// Covered quad: convert exact unbiased i64 (eq[k] - bias[k]) -> f32x4 * inv_a2 + differential zq!
				t0 := tri
				if_arch aarch64
					// x9 = tri
					ldr w11, [x9, TriSetup.inv_a2]
					dup v7.4s, w11
					// w0
					ldr x10, [sp, frame.eq + 0]
					ldrsw x11, [x9, TriSetup.bias + 0]
					sub x10, x10, x11
					ldr x11, [sp, frame.sx + 0]
					ldr x12, [sp, frame.sy + 0]
					add x13, x10, x11
					add x14, x10, x12
					add x15, x13, x12
					scvtf s0, x10
					scvtf s1, x13
					scvtf s2, x14
					scvtf s6, x15
					ins v0.s[1], v1.s[0]
					ins v0.s[2], v2.s[0]
					ins v0.s[3], v6.s[0]
					fmul v3.4s, v0.4s, v7.4s
					// w1
					ldr x10, [sp, frame.eq + 8]
					ldrsw x11, [x9, TriSetup.bias + 4]
					sub x10, x10, x11
					ldr x11, [sp, frame.sx + 8]
					ldr x12, [sp, frame.sy + 8]
					add x13, x10, x11
					add x14, x10, x12
					add x15, x13, x12
					scvtf s0, x10
					scvtf s1, x13
					scvtf s2, x14
					scvtf s6, x15
					ins v0.s[1], v1.s[0]
					ins v0.s[2], v2.s[0]
					ins v0.s[3], v6.s[0]
					fmul v4.4s, v0.4s, v7.4s
					// w2
					ldr x10, [sp, frame.eq + 16]
					ldrsw x11, [x9, TriSetup.bias + 8]
					sub x10, x10, x11
					ldr x11, [sp, frame.sx + 16]
					ldr x12, [sp, frame.sy + 16]
					add x13, x10, x11
					add x14, x10, x12
					add x15, x13, x12
					scvtf s0, x10
					scvtf s1, x13
					scvtf s2, x14
					scvtf s6, x15
					ins v0.s[1], v1.s[0]
					ins v0.s[2], v2.s[0]
					ins v0.s[3], v6.s[0]
					fmul v5.4s, v0.4s, v7.4s
					add x11, sp, frame.w0
					str q3, [x11]
					add x11, sp, frame.w1
					str q4, [x11]
					add x11, sp, frame.w2
					str q5, [x11]
					// Unfused differential zq = sz0 + (w1 * dz1) + (w2 * dz2)
					ldr w11, [x9, TriSetup.sz + 0]
					dup v0.4s, w11
					ldr w11, [x9, TriSetup.sz + 4]
					dup v1.4s, w11
					fmul v1.4s, v1.4s, v4.4s
					fadd v0.4s, v0.4s, v1.4s
					ldr w11, [x9, TriSetup.sz + 8]
					dup v1.4s, w11
					fmul v1.4s, v1.4s, v5.4s
					fadd v0.4s, v0.4s, v1.4s
					ldr w10, [x9, TriSetup.zbias]
					dup v1.4s, w10
					fadd v0.4s, v0.4s, v1.4s
					movi w10, 0
					dup v2.4s, w10
					movi w10, 0x3F800000
					dup v3.4s, w10
					fmaxnm v0.4s, v0.4s, v2.4s
					fminnm v0.4s, v0.4s, v3.4s
					add x11, sp, frame.zq
					str q0, [x11]
				else
					// r10 = tri; volatile xmm0..xmm5 + rax/rcx/rdx/r8/r9/r11 ONLY (Win64 ABI safe!)
					movss xmm5, dword [r10 + TriSetup.inv_a2]
					shufps xmm5, xmm5, 0
					// w0
					mov rax, qword [rsp + frame.eq + 0]
					movsxd rcx, dword [r10 + TriSetup.bias + 0]
					sub rax, rcx
					mov rdx, qword [rsp + frame.sx + 0]
					mov r8, qword [rsp + frame.sy + 0]
					lea r9, [rax + rdx]
					lea rcx, [rax + r8]
					lea r11, [r9 + r8]
					cvtsi2ss xmm0, rax
					cvtsi2ss xmm1, r9
					cvtsi2ss xmm2, rcx
					cvtsi2ss xmm3, r11
					unpcklps xmm0, xmm1
					unpcklps xmm2, xmm3
					movlhps xmm0, xmm2
					mulps xmm0, xmm5
					movups [rsp + frame.w0], xmm0
					// w1
					mov rax, qword [rsp + frame.eq + 8]
					movsxd rcx, dword [r10 + TriSetup.bias + 4]
					sub rax, rcx
					mov rdx, qword [rsp + frame.sx + 8]
					mov r8, qword [rsp + frame.sy + 8]
					lea r9, [rax + rdx]
					lea rcx, [rax + r8]
					lea r11, [r9 + r8]
					cvtsi2ss xmm0, rax
					cvtsi2ss xmm1, r9
					cvtsi2ss xmm2, rcx
					cvtsi2ss xmm3, r11
					unpcklps xmm0, xmm1
					unpcklps xmm2, xmm3
					movlhps xmm0, xmm2
					mulps xmm0, xmm5
					movups [rsp + frame.w1], xmm0
					// w2
					mov rax, qword [rsp + frame.eq + 16]
					movsxd rcx, dword [r10 + TriSetup.bias + 8]
					sub rax, rcx
					mov rdx, qword [rsp + frame.sx + 16]
					mov r8, qword [rsp + frame.sy + 16]
					lea r9, [rax + rdx]
					lea rcx, [rax + r8]
					lea r11, [r9 + r8]
					cvtsi2ss xmm0, rax
					cvtsi2ss xmm1, r9
					cvtsi2ss xmm2, rcx
					cvtsi2ss xmm3, r11
					unpcklps xmm0, xmm1
					unpcklps xmm2, xmm3
					movlhps xmm0, xmm2
					mulps xmm0, xmm5
					movups [rsp + frame.w2], xmm0
					// Differential zq = sz0 + (w1 * dz1) + (w2 * dz2)
					movups xmm1, [rsp + frame.w1]
					movups xmm2, [rsp + frame.w2]
					movss xmm3, dword [r10 + TriSetup.sz + 0]
					shufps xmm3, xmm3, 0
					movss xmm4, dword [r10 + TriSetup.sz + 4]
					shufps xmm4, xmm4, 0
					mulps xmm4, xmm1
					addps xmm3, xmm4
					movss xmm4, dword [r10 + TriSetup.sz + 8]
					shufps xmm4, xmm4, 0
					mulps xmm4, xmm2
					addps xmm3, xmm4
					movss xmm4, dword [r10 + TriSetup.zbias]
					shufps xmm4, xmm4, 0
					addps xmm3, xmm4
					xorps xmm4, xmm4
					maxps xmm3, xmm4
					movi eax, 0x3F800000
					movd xmm4, eax
					shufps xmm4, xmm4, 0
					minps xmm3, xmm4
					movups [rsp + frame.zq], xmm3
				end

				// Early-Z depth test BEFORE barycentrics & fragment shader (inline fast path for LESS/AUTO/LEQUAL!)
				t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.cur_pipe]
					a0:32 = mem32[t1 + CpuPipeRec.depth_cmp]
					if a0:32 == bt.Compare.AUTO then
						a0:32 = bt.Compare.LESS
					end
					if a0:32 == bt.Compare.LESS then
						// Ultra-fast inline 4-lane LESS early-Z (0 function calls per quad!)
						a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
						a2 := qy
						a2 *= a1
						t0 += a2
						a2 := qx
						a2 <<= 2
						t0 += a2 // row0 depth ptr; row1 = t0 + a1
						a3 = mem64[stack + frame.cov]
						if_arch aarch64
							// x9 = drow0, x1 = dpitch, x3 = cov
							add x10, sp, frame.zq
							tbz w3, 0, .ez_a1
							ldr s0, [x10, 0]
							ldr s1, [x9, 0]
							fcmp s0, s1
							b.mi .ez_a1
							bic w3, w3, 1
							.ez_a1:
							tbz w3, 1, .ez_a2
							ldr s0, [x10, 4]
							ldr s1, [x9, 4]
							fcmp s0, s1
							b.mi .ez_a2
							bic w3, w3, 2
							.ez_a2:
							add x9, x9, x1
							tbz w3, 2, .ez_a3
							ldr s0, [x10, 8]
							ldr s1, [x9, 0]
							fcmp s0, s1
							b.mi .ez_a3
							bic w3, w3, 4
							.ez_a3:
							tbz w3, 3, .ez_ad
							ldr s0, [x10, 12]
							ldr s1, [x9, 4]
							fcmp s0, s1
							b.mi .ez_ad
							bic w3, w3, 8
							.ez_ad:
						else
							// r10 = drow0, a1 = dpitch (esi/edx), a3 = cov (rcx/r9)
							if_abi win64
								mov r11, r9
								mov rax, rdx
							else
								mov r11, rcx
								mov rax, rsi
							end
							cmp r11d, 0xF
							jne .ez_x_partial
							// Full interior 2x2 quad: branchless 4-wide SIMD Early-Z (5 insns, 100% IEEE-754 exact!)
							movq xmm1, qword [r10 + 0]
							movhps xmm1, qword [r10 + rax]
							movups xmm0, [rsp + frame.zq]
							cmpps xmm0, xmm1, 1
							movmskps r11d, xmm0
							jmp .ez_xd
							.ez_x_partial:
							test r11d, 1
							jz .ez_x1
							movss xmm0, dword [rsp + frame.zq + 0]
							ucomiss xmm0, dword [r10 + 0]
							jp .ez_x0_k
							jb .ez_x1
							.ez_x0_k:
							and r11d, 0xE
							.ez_x1:
							test r11d, 2
							jz .ez_x2
							movss xmm0, dword [rsp + frame.zq + 4]
							ucomiss xmm0, dword [r10 + 4]
							jp .ez_x1_k
							jb .ez_x2
							.ez_x1_k:
							and r11d, 0xD
							.ez_x2:
							add r10, rax
							test r11d, 4
							jz .ez_x3
							movss xmm0, dword [rsp + frame.zq + 8]
							ucomiss xmm0, dword [r10 + 0]
							jp .ez_x2_k
							jb .ez_x3
							.ez_x2_k:
							and r11d, 0xB
							.ez_x3:
							test r11d, 8
							jz .ez_xd
							movss xmm0, dword [rsp + frame.zq + 12]
							ucomiss xmm0, dword [r10 + 4]
							jp .ez_x3_k
							jb .ez_xd
							.ez_x3_k:
							and r11d, 0x7
							.ez_xd:
							if_abi win64
								mov r9, r11
							else
								mov rcx, r11
							end
						end
						mem64[stack + frame.cov] = a3
						if a3 == 0 then
							qx:32 += 2
							goto .qx_lp
						end
					elseif a0:32 ~= bt.Compare.ALWAYS then
						t0:32 = 0
						mem32[stack + frame.lane] = t0:32
						.ez_lp:
						a0:32 = mem32[stack + frame.lane]
						if a0:32 >=u 4 then
							goto .ez_done
						end
						t0 = 1
						t1:32 = a0:32
						while t1:32 >u 0 do
							t0 <<= 1
							t1:32 -= 1
						end
						t1 = mem64[stack + frame.cov]
						t1 &= t0
						if t1 ~= 0 then
							a1:32 = a0:32
							a1:32 &= 1
							a1:32 += qx:32
							a2:32 = a0:32
							a2:32 >>= 1
							a2:32 += qy:32
							t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
							t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
							t1 *= a2
							t0 += t1
							a2:32 = mem32[t0 + a1 * 4] // z_cur
							addr_stack @t0, frame.zq
							a1:32 = mem32[t0 + a0 * 4] // z_new
							t0 = mem64[stack + frame.cur_pipe]
							a0:32 = mem32[t0 + CpuPipeRec.depth_cmp]
							invoke _depth_test_f32
							if r0:32 == 0 then
								t0 = 1
								t1:32 = mem32[stack + frame.lane]
								while t1:32 >u 0 do
									t0 <<= 1
									t1:32 -= 1
								end
								t1 = mem64[stack + frame.cov]
								t1 ^= t0
								mem64[stack + frame.cov] = t1
							end
						end
						t0:32 = mem32[stack + frame.lane]
						t0:32 += 1
						mem32[stack + frame.lane] = t0:32
						goto .ez_lp
						.ez_done:
						t0 = mem64[stack + frame.cov]
						if t0 == 0 then
							qx:32 += 2
							goto .qx_lp
						end
					end
				end

				// Perspective-correct barycentric interpolation across all 16 varying slots!
				// On x86-64 AVX2 (`can_dual != 0 && qx+2 < x_end`), also evaluate adjacent quad 1 (qx+2, qy)
				// into lanes 4..7 so ONE 8-wide AVX2 FS wave shades 8 pixels (4x2 dual-quad)!
				t0:32 = 0
				mem32[stack + frame.dual] = t0:32
				t0:32 = 2
				mem32[stack + frame.qx_step] = t0:32
				t0:32 = mem32[stack + frame.can_dual]
				if t0:32 ~= 0 then
					t0:32 = qx:32
					t0:32 += 2
					t1:32 = mem32[stack + frame.x_end]
					if t0:32 <u t1:32 then
						// Evaluate quad 1 at (qx + 2, qy): exact i64 pure-GP reject + bbox clip + unbiased w_b/zq_b + Early-Z!
						if_arch aarch64
							mov w10, 0
						else
							// Volatile rax/rcx/rdx/r8/r9/r10/r11 ONLY (Win64 ABI safe!) -> 4-bit cov in r11d
							// Advance frame.eq[0..2] by +2*sx[0..2] for Quad 1 at (qx + 2, qy)!
							mov rax, qword [rsp + frame.sx + 0]
							mov r10, qword [rsp + frame.eq + 0]
							lea r10, [r10 + rax * 2]
							mov qword [rsp + frame.eq + 0], r10
							mov r8, r10
							lea r9, [r10 + rax]
							mov rax, qword [rsp + frame.sy + 0]
							lea rcx, [r10 + rax]
							lea rdx, [r9 + rax]

							mov rax, qword [rsp + frame.sx + 8]
							mov r10, qword [rsp + frame.eq + 8]
							lea r10, [r10 + rax * 2]
							mov qword [rsp + frame.eq + 8], r10
							or r8, r10
							add r10, rax
							or r9, r10
							mov rax, qword [rsp + frame.sy + 8]
							add r10, rax
							or rdx, r10
							mov r10, qword [rsp + frame.eq + 8]
							add r10, rax
							or rcx, r10

							mov rax, qword [rsp + frame.sx + 16]
							mov r10, qword [rsp + frame.eq + 16]
							lea r10, [r10 + rax * 2]
							mov qword [rsp + frame.eq + 16], r10
							or r8, r10
							add r10, rax
							or r9, r10
							mov rax, qword [rsp + frame.sy + 16]
							add r10, rax
							or rdx, r10
							mov r10, qword [rsp + frame.eq + 16]
							add r10, rax
							or rcx, r10

							mov rax, r8
							and rax, r9
							and rax, rcx
							and rax, rdx
							xor r11d, r11d
							test rax, rax
							js .dq1_skip
							not r8
							shr r8, 63
							not r9
							shr r9, 63
							shl r9, 1
							or r8, r9
							not rcx
							shr rcx, 63
							shl rcx, 2
							or r8, rcx
							not rdx
							shr rdx, 63
							shl rdx, 3
							or r8, rdx
							mov r11d, r8d
							.dq1_skip:
						end

						// Quad 1 was evaluated: step qx by 4 regardless of whether quad 1 survived!
						t0:32 = 4
						mem32[stack + frame.qx_step] = t0:32

						if t1:32 ~= 0 then
							// Tile+bbox clip quad 1 at (qx + 2, qy)
							a0:32 = qx:32
							a0:32 += 3
							t0:32 = mem32[stack + frame.x_end]
							if a0:32 >=u t0:32 then
								a0:32 = 0x5
								t1:32 &= a0:32
							end
							t0:32 = mem32[stack + frame.y_min]
							if qy:32 <u t0:32 then
								t1:32 &= 0xC
							end
							a0:32 = qy:32
							a0:32 += 1
							t0:32 = mem32[stack + frame.y_end]
							if a0:32 >=u t0:32 then
								t1:32 &= 0x3
							end
						end
						if t1:32 ~= 0 then
							// Covered Quad 1: convert unbiased i64 (eq[k] - bias[k]) -> w0_b/w1_b/w2_b + differential zq_b!
							mem64[stack + frame.cov_b] = t1
							t0 := tri
							if_arch aarch64
								nop
							else
								movss xmm5, dword [r10 + TriSetup.inv_a2]
								shufps xmm5, xmm5, 0
								// w0_b
								mov rax, qword [rsp + frame.eq + 0]
								movsxd rcx, dword [r10 + TriSetup.bias + 0]
								sub rax, rcx
								mov rdx, qword [rsp + frame.sx + 0]
								mov r8, qword [rsp + frame.sy + 0]
								lea r9, [rax + rdx]
								lea rcx, [rax + r8]
								lea r11, [r9 + r8]
								cvtsi2ss xmm0, rax
								cvtsi2ss xmm1, r9
								cvtsi2ss xmm2, rcx
								cvtsi2ss xmm3, r11
								unpcklps xmm0, xmm1
								unpcklps xmm2, xmm3
								movlhps xmm0, xmm2
								mulps xmm0, xmm5
								movups [rsp + frame.w0_b], xmm0
								// w1_b
								mov rax, qword [rsp + frame.eq + 8]
								movsxd rcx, dword [r10 + TriSetup.bias + 4]
								sub rax, rcx
								mov rdx, qword [rsp + frame.sx + 8]
								mov r8, qword [rsp + frame.sy + 8]
								lea r9, [rax + rdx]
								lea rcx, [rax + r8]
								lea r11, [r9 + r8]
								cvtsi2ss xmm0, rax
								cvtsi2ss xmm1, r9
								cvtsi2ss xmm2, rcx
								cvtsi2ss xmm3, r11
								unpcklps xmm0, xmm1
								unpcklps xmm2, xmm3
								movlhps xmm0, xmm2
								mulps xmm0, xmm5
								movups [rsp + frame.w1_b], xmm0
								// w2_b
								mov rax, qword [rsp + frame.eq + 16]
								movsxd rcx, dword [r10 + TriSetup.bias + 8]
								sub rax, rcx
								mov rdx, qword [rsp + frame.sx + 16]
								mov r8, qword [rsp + frame.sy + 16]
								lea r9, [rax + rdx]
								lea rcx, [rax + r8]
								lea r11, [r9 + r8]
								cvtsi2ss xmm0, rax
								cvtsi2ss xmm1, r9
								cvtsi2ss xmm2, rcx
								cvtsi2ss xmm3, r11
								unpcklps xmm0, xmm1
								unpcklps xmm2, xmm3
								movlhps xmm0, xmm2
								mulps xmm0, xmm5
								movups [rsp + frame.w2_b], xmm0
								// Differential zq_b = sz0 + (w1_b * dz1) + (w2_b * dz2)
								movups xmm1, [rsp + frame.w1_b]
								movups xmm2, [rsp + frame.w2_b]
								movss xmm3, dword [r10 + TriSetup.sz + 0]
								shufps xmm3, xmm3, 0
								movss xmm4, dword [r10 + TriSetup.sz + 4]
								shufps xmm4, xmm4, 0
								mulps xmm4, xmm1
								addps xmm3, xmm4
								movss xmm4, dword [r10 + TriSetup.sz + 8]
								shufps xmm4, xmm4, 0
								mulps xmm4, xmm2
								addps xmm3, xmm4
								movss xmm4, dword [r10 + TriSetup.zbias]
								shufps xmm4, xmm4, 0
								addps xmm3, xmm4
								xorps xmm4, xmm4
								maxps xmm3, xmm4
								movi eax, 0x3F800000
								movd xmm4, eax
								shufps xmm4, xmm4, 0
								minps xmm3, xmm4
								movups [rsp + frame.zq_b], xmm3
							end
							t1 = mem64[stack + frame.cov_b]
							// Early-Z for quad 1 (can_dual guarantees depth_ptr==0 or depth_cmp==LESS/AUTO!)
							t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
							if t0 ~= 0 then
								a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
								a2 := qy
								a2 *= a1
								t0 += a2
								a2 := qx
								a2 += 2
								a2 <<= 2
								t0 += a2
								a3 := t1
								if_arch aarch64
									mov w10, 0
								else
									if_abi win64
										mov r11, r9
										mov rax, rdx
									else
										mov r11, rcx
										mov rax, rsi
									end
									cmp r11d, 0xF
									jne .ezb_part
									movq xmm1, qword [r10 + 0]
									movhps xmm1, qword [r10 + rax]
									movups xmm0, [rsp + frame.zq_b]
									cmpps xmm0, xmm1, 1
									movmskps r11d, xmm0
									jmp .ezb_dn
									.ezb_part:
									test r11d, 1
									jz .ezb_1
									movss xmm0, dword [rsp + frame.zq_b + 0]
									ucomiss xmm0, dword [r10 + 0]
									jp .ezb_0_k
									jb .ezb_1
									.ezb_0_k:
									and r11d, 0xE
									.ezb_1:
									test r11d, 2
									jz .ezb_2
									movss xmm0, dword [rsp + frame.zq_b + 4]
									ucomiss xmm0, dword [r10 + 4]
									jp .ezb_1_k
									jb .ezb_2
									.ezb_1_k:
									and r11d, 0xD
									.ezb_2:
									add r10, rax
									test r11d, 4
									jz .ezb_3
									movss xmm0, dword [rsp + frame.zq_b + 8]
									ucomiss xmm0, dword [r10 + 0]
									jp .ezb_2_k
									jb .ezb_3
									.ezb_2_k:
									and r11d, 0xB
									.ezb_3:
									test r11d, 8
									jz .ezb_dn
									movss xmm0, dword [rsp + frame.zq_b + 12]
									ucomiss xmm0, dword [r10 + 4]
									jp .ezb_3_k
									jb .ezb_dn
									.ezb_3_k:
									and r11d, 0x7
									.ezb_dn:
								end
							end
						end
						if t1:32 ~= 0 then
							mem64[stack + frame.cov_b] = t1
							t0:32 = 1
							mem32[stack + frame.dual] = t0:32
						end
					end
				end

				t0 := tri
				t1 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.bary_vals]
				a0:32 = mem32[stack + frame.ww_bytes]
				if_arch aarch64
					// x9 = tri, x10 = &frame.bary[0], x0 = ww_bytes
					add x11, sp, frame.w0
					ldr q4, [x11]
					add x11, sp, frame.w1
					ldr q5, [x11]
					add x11, sp, frame.w2
					ldr q6, [x11]
					// Unfused differential invw = iw0 + (w1 * diw1) + (w2 * diw2) matching x86-64 SSE2 bit-for-bit!
					ldr w11, [x9, TriSetup.inv_w + 0]
					dup v0.4s, w11
					ldr w11, [x9, TriSetup.inv_w + 4]
					dup v1.4s, w11
					fmul v1.4s, v1.4s, v5.4s
					fadd v0.4s, v0.4s, v1.4s
					ldr w11, [x9, TriSetup.inv_w + 8]
					dup v1.4s, w11
					fmul v1.4s, v1.4s, v6.4s
					fadd v0.4s, v0.4s, v1.4s
					movi w11, 0x3F800000
					dup v1.4s, w11
					fdiv v3.4s, v1.4s, v0.4s        // w_persp = 1.0 / invw!
					fmul v4.4s, v4.4s, v3.4s        // pw0
					fmul v5.4s, v5.4s, v3.4s        // pw1
					fmul v6.4s, v6.4s, v3.4s        // pw2
					add x9, x9, TriSetup.vattr
					mov w11, 16
					.ab_lp:
					ldr w12, [x9, 0]
					dup v0.4s, w12
					fmul v0.4s, v0.4s, v4.4s
					ldr w12, [x9, 4]
					dup v1.4s, w12
					fmul v1.4s, v1.4s, v5.4s
					fadd v0.4s, v0.4s, v1.4s
					ldr w12, [x9, 8]
					dup v2.4s, w12
					fmul v2.4s, v2.4s, v6.4s
					fadd v0.4s, v0.4s, v2.4s
					str q0, [x10]
					add x9, x9, 12
					add x10, x10, x0
					subs w11, w11, 1
					b.ne .ab_lp
				else
					// x86-64 SSE2 tight register-resident loop (volatile xmm0..xmm5 ONLY!)
					// r10 = tri, r11 = &frame.bary[0], a0 = ww_bytes (edi/ecx)
					movups xmm3, [rsp + frame.w0]
					movups xmm4, [rsp + frame.w1]
					movups xmm5, [rsp + frame.w2]
					// Differential invw = iw0 + (w1 * diw1) + (w2 * diw2)
					movss xmm0, dword [r10 + TriSetup.inv_w + 0]
					shufps xmm0, xmm0, 0
					movss xmm1, dword [r10 + TriSetup.inv_w + 4]
					shufps xmm1, xmm1, 0
					mulps xmm1, xmm4
					addps xmm0, xmm1
					movss xmm1, dword [r10 + TriSetup.inv_w + 8]
					shufps xmm1, xmm1, 0
					mulps xmm1, xmm5
					addps xmm0, xmm1
					movi eax, 0x3F800000
					movd xmm1, eax
					shufps xmm1, xmm1, 0
					divps xmm1, xmm0                // w_persp = 1.0 / invw!
					mulps xmm3, xmm1                // pw0
					mulps xmm4, xmm1                // pw1
					mulps xmm5, xmm1                // pw2
					add r10, TriSetup.vattr
					mov eax, 16
					.xb_lp:
					movss xmm0, dword [r10 + 0]
					shufps xmm0, xmm0, 0
					mulps xmm0, xmm3
					movss xmm1, dword [r10 + 4]
					shufps xmm1, xmm1, 0
					mulps xmm1, xmm4
					addps xmm0, xmm1
					movss xmm2, dword [r10 + 8]
					shufps xmm2, xmm2, 0
					mulps xmm2, xmm5
					addps xmm0, xmm2
					movups [r11], xmm0
					add r10, 12
					if_abi win64
						add r11, rcx
					else
						add r11, rdi
					end
					dec eax
					jnz .xb_lp
				end
				// If dual-quad active, interpolate quad 1 into AVX2 lanes 4..7 (frame.bary + 16, stride 32)!
				t0:32 = mem32[stack + frame.dual]
				if t0:32 ~= 0 then
					t0 := tri
					t1 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.bary_vals]
					t1 += 16
					if_arch aarch64
						nop
					else
						movups xmm3, [rsp + frame.w0_b]
						movups xmm4, [rsp + frame.w1_b]
						movups xmm5, [rsp + frame.w2_b]
						// Differential invw = iw0 + (w1_b * diw1) + (w2_b * diw2)
						movss xmm0, dword [r10 + TriSetup.inv_w + 0]
						shufps xmm0, xmm0, 0
						movss xmm1, dword [r10 + TriSetup.inv_w + 4]
						shufps xmm1, xmm1, 0
						mulps xmm1, xmm4
						addps xmm0, xmm1
						movss xmm1, dword [r10 + TriSetup.inv_w + 8]
						shufps xmm1, xmm1, 0
						mulps xmm1, xmm5
						addps xmm0, xmm1
						movi eax, 0x3F800000
						movd xmm1, eax
						shufps xmm1, xmm1, 0
						divps xmm1, xmm0
						mulps xmm3, xmm1
						mulps xmm4, xmm1
						mulps xmm5, xmm1
						add r10, TriSetup.vattr
						mov eax, 16
						.xb2_lp:
						movss xmm0, dword [r10 + 0]
						shufps xmm0, xmm0, 0
						mulps xmm0, xmm3
						movss xmm1, dword [r10 + 4]
						shufps xmm1, xmm1, 0
						mulps xmm1, xmm4
						addps xmm0, xmm1
						movss xmm2, dword [r10 + 8]
						shufps xmm2, xmm2, 0
						mulps xmm2, xmm5
						addps xmm0, xmm2
						movups [r11], xmm0
						add r10, 12
						add r11, 32
						dec eax
						jnz .xb2_lp
					end
				end

				// Execute Fragment Shader on 2x2 quad (or 4x2 dual-quad when dual != 0: 8 lanes in 1 AVX2 call!)
				.run_fs:
				t1:32 = mem32[stack + frame.dual]
				if t1:32 ~= 0 then
					t0 = 0xFF
					mem64[stack + frame.wctx + cabi.CpuWaveCtx.exec_mask] = t0
					t0 = mem64[stack + frame.cov_b]
					t0 <<= 4
					t1 = mem64[stack + frame.cov]
					t0 |= t1
					mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask] = t0
				else
					t0 = 0xF
					mem64[stack + frame.wctx + cabi.CpuWaveCtx.exec_mask] = t0
					t0 = mem64[stack + frame.cov]
					mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask] = t0
				end
				a0 = mem64[stack + frame.cur_pipe]
				a0 += CpuPipeRec.fs
				addr_stack @a1, frame.wctx
				invoke _exec_prog_wave

				// Write surviving lanes (alive_mask & cov) to depth buffer and all active MRTs!
				t0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask]
				t1:32 = mem32[stack + frame.dual]
				if t1:32 ~= 0 then
					a0 := t0
					a0 >>= 4
					a1 = mem64[stack + frame.cov_b]
					a0 &= a1
					mem64[stack + frame.cov_b] = a0
					t1 = mem64[stack + frame.cov]
					t0 &= t1
					mem64[stack + frame.cov] = t0
					if t0 == 0 then
						if a0 == 0 then
							qx:32 += 4
							goto .qx_lp
						end
						// Quad 0 discarded, quad 1 survived -> jump straight to quad 1 writeback!
						t0:32 = 0
						mem32[stack + frame.dual] = t0:32
						t0:32 = 2
						mem32[stack + frame.qx_step] = t0:32
						qx:32 += 2
						mem64[stack + frame.cov] = a0
						addr_stack @a0, frame.zq
						addr_stack @a1, frame.zq_b
						t0 = mem64[a1 + 0]
						mem64[a0 + 0] = t0
						t0 = mem64[a1 + 8]
						mem64[a0 + 8] = t0
						t0:32 = 16
						mem32[stack + frame.voff] = t0:32
						a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_fmt + 0]
						goto .wb_fast4_go
					end
					t0:32 = 0
					mem32[stack + frame.voff] = t0:32
					a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_fmt + 0]
					goto .wb_fast4_go
				end
				t1 = mem64[stack + frame.cov]
				t0 &= t1
				mem64[stack + frame.cov] = t0
				if t0 == 0 then
					t0:32 = mem32[stack + frame.qx_step]
					qx:32 += t0:32
					goto .qx_lp
				end

				// FAST PATH: 4-Wide SIMD Opaque Single-MRT RGBA8 / BGRA8 Writeback (0 function calls per pixel, 4-wide & 8-wide!)
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_count]
				if t0:32 == 1 then
					t0 = mem64[stack + frame.cur_pipe]
					t1:32 = mem32[t0 + CpuPipeRec.blend]
					if t1:32 == bt.Blend.OPAQUE then
						a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_fmt + 0]
						if a1:32 == bt.Format.RGBA8 then
							goto .wb_fast4
						elseif a1:32 == bt.Format.BGRA8 then
							goto .wb_fast4
						end
					end
				end
				goto .wb_slow

				.wb_fast4:
				t0:32 = 0
				mem32[stack + frame.voff] = t0:32
				.wb_fast4_go:
				// Pack all 4 lanes of SoA vregs[0..3] + voff (0 for quad0, 16 for quad1) -> 4 packed u32 pixels in frame.px4!
				// a1 = format (RGBA8 or BGRA8), t1 = ww_bytes (16 for 4-wide, 32 for 8-wide AVX2)
				t0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs]
				t1:32 = mem32[stack + frame.voff]
				t0 += t1
				t1:32 = mem32[stack + frame.ww_bytes]
				if_arch aarch64
					// x9 = &vregs[0], x10 = ww_bytes, w1 = fmt
					ldr q0, [x9]                    // R[0..3]
					add x9, x9, x10
					ldr q1, [x9]                    // G[0..3]
					add x9, x9, x10
					ldr q2, [x9]                    // B[0..3]
					add x9, x9, x10
					ldr q3, [x9]                    // A[0..3]
					eor v4.16b, v4.16b, v4.16b      // 0.0f
					movi w11, 0x3F800000
					dup v5.4s, w11                  // 1.0f
					fmaxnm v0.4s, v0.4s, v4.4s
					fminnm v0.4s, v0.4s, v5.4s
					fmaxnm v1.4s, v1.4s, v4.4s
					fminnm v1.4s, v1.4s, v5.4s
					fmaxnm v2.4s, v2.4s, v4.4s
					fminnm v2.4s, v2.4s, v5.4s
					fmaxnm v3.4s, v3.4s, v4.4s
					fminnm v3.4s, v3.4s, v5.4s
					movi w11, 0x437F0000
					dup v4.4s, w11                  // 255.0f
					movi w11, 0x3F000000
					dup v5.4s, w11                  // 0.5f
					fmul v0.4s, v0.4s, v4.4s        // unfused v*255+0.5 matching x86 SSE2
					fadd v0.4s, v0.4s, v5.4s
					fcvtzu v0.4s, v0.4s             // R u32x4
					fmul v1.4s, v1.4s, v4.4s
					fadd v1.4s, v1.4s, v5.4s
					fcvtzu v1.4s, v1.4s             // G u32x4
					fmul v2.4s, v2.4s, v4.4s
					fadd v2.4s, v2.4s, v5.4s
					fcvtzu v2.4s, v2.4s             // B u32x4
					fmul v3.4s, v3.4s, v4.4s
					fadd v3.4s, v3.4s, v5.4s
					fcvtzu v3.4s, v3.4s             // A u32x4
					shl v1.4s, v1.4s, #8            // G << 8
					shl v3.4s, v3.4s, #24           // A << 24
					orr v1.16b, v1.16b, v3.16b
					cmp w1, bt.Format.BGRA8
					b.eq .af_bgra
					shl v2.4s, v2.4s, #16           // B << 16
					orr v0.16b, v0.16b, v2.16b
					orr v0.16b, v0.16b, v1.16b
					b .af_st
					.af_bgra:
					shl v0.4s, v0.4s, #16           // R << 16
					orr v0.16b, v0.16b, v2.16b      // B | (R << 16)
					orr v0.16b, v0.16b, v1.16b
					.af_st:
					add x11, sp, frame.px4
					str q0, [x11]
				else
					// x86-64 SSE2 4-wide RGBA8/BGRA8 pack (volatile xmm0..xmm5 ONLY; r10 = &vregs[0], r11 = ww_bytes)
					xorps xmm4, xmm4                // 0.0f
					movi eax, 0x3F800000
					movd xmm5, eax
					shufps xmm5, xmm5, 0            // 1.0f
					movi eax, 0x437F0000
					movd xmm3, eax
					shufps xmm3, xmm3, 0            // 255.0f
					// R -> frame.rgba (scratch), G -> xmm1, B -> frame.px4 (scratch), A -> xmm0
					movups xmm0, [r10]
					maxps xmm0, xmm4
					minps xmm0, xmm5
					mulps xmm0, xmm3
					movi eax, 0x3F000000
					movd xmm2, eax
					shufps xmm2, xmm2, 0            // 0.5f
					addps xmm0, xmm2
					cvttps2dq xmm0, xmm0
					movups [rsp + frame.rgba], xmm0 // R u32x4
					add r10, r11
					movups xmm1, [r10]
					maxps xmm1, xmm4
					minps xmm1, xmm5
					mulps xmm1, xmm3
					addps xmm1, xmm2
					cvttps2dq xmm1, xmm1
					pslld xmm1, 8                   // G << 8
					add r10, r11
					movups xmm0, [r10]
					maxps xmm0, xmm4
					minps xmm0, xmm5
					mulps xmm0, xmm3
					addps xmm0, xmm2
					cvttps2dq xmm0, xmm0
					movups [rsp + frame.px4], xmm0  // B u32x4
					add r10, r11
					movups xmm0, [r10]
					maxps xmm0, xmm4
					minps xmm0, xmm5
					mulps xmm0, xmm3
					addps xmm0, xmm2
					cvttps2dq xmm0, xmm0
					pslld xmm0, 24                  // A << 24
					por xmm1, xmm0                  // (G<<8) | (A<<24)
					movups xmm0, [rsp + frame.px4]  // B u32x4
					movups xmm2, [rsp + frame.rgba] // R u32x4
					if_abi win64
						cmp edx, bt.Format.BGRA8
					else
						cmp esi, bt.Format.BGRA8
					end
					je .xf_bgra
					pslld xmm0, 16                  // B << 16
					por xmm0, xmm2
					por xmm0, xmm1
					jmp .xf_st
					.xf_bgra:
					pslld xmm2, 16                  // R << 16
					por xmm0, xmm2
					por xmm0, xmm1
					.xf_st:
					movups [rsp + frame.px4], xmm0
				end

				// Write surviving lanes of color MRT0 (row0 = qy, row1 = qy+1)
				a0 = mem64[cdev + CpuDev.cmd + CpuCmdState.color_ptr + 0]
				if a0 ~= 0 then
					a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_pitch + 0]
					t0 := qy
					t0 *= a1
					a0 += t0
					t0 := qx
					t0 <<= 2
					a0 += t0 // row0 = color_ptr + qy*pitch + qx*4
					a2 = mem64[stack + frame.cov]
					if a2:32 == 0xF then
						addr_stack @t0, frame.px4
						t1 = mem64[t0 + 0]
						mem64[a0 + 0] = t1
						a0 += a1
						t1 = mem64[t0 + 8]
						mem64[a0 + 0] = t1
					else
						t0 := a2
						t0 &= 1
						if t0 ~= 0 then
							t1:32 = mem32[stack + frame.px4 + 0]
							mem32[a0 + 0] = t1:32
						end
						t0 := a2
						t0 &= 2
						if t0 ~= 0 then
							t1:32 = mem32[stack + frame.px4 + 4]
							mem32[a0 + 4] = t1:32
						end
						a0 += a1 // row1
						t0 := a2
						t0 &= 4
						if t0 ~= 0 then
							t1:32 = mem32[stack + frame.px4 + 8]
							mem32[a0 + 0] = t1:32
						end
						t0 := a2
						t0 &= 8
						if t0 ~= 0 then
							t1:32 = mem32[stack + frame.px4 + 12]
							mem32[a0 + 4] = t1:32
						end
					end
				end

				// Write surviving lanes of depth buffer if depth_write != 0
				t0 = mem64[stack + frame.cur_pipe]
				t1:32 = mem32[t0 + CpuPipeRec.depth_write]
				if t1:32 ~= 0 then
					a0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
					if a0 ~= 0 then
						a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
						t0 := qy
						t0 *= a1
						a0 += t0
						t0 := qx
						t0 <<= 2
						a0 += t0
						a2 = mem64[stack + frame.cov]
						if a2:32 == 0xF then
							addr_stack @t0, frame.zq
							t1 = mem64[t0 + 0]
							mem64[a0 + 0] = t1
							a0 += a1
							t1 = mem64[t0 + 8]
							mem64[a0 + 0] = t1
						else
							t0 := a2
							t0 &= 1
							if t0 ~= 0 then
								t1:32 = mem32[stack + frame.zq + 0]
								mem32[a0 + 0] = t1:32
							end
							t0 := a2
							t0 &= 2
							if t0 ~= 0 then
								t1:32 = mem32[stack + frame.zq + 4]
								mem32[a0 + 4] = t1:32
							end
							a0 += a1
							t0 := a2
							t0 &= 4
							if t0 ~= 0 then
								t1:32 = mem32[stack + frame.zq + 8]
								mem32[a0 + 0] = t1:32
							end
							t0 := a2
							t0 &= 8
							if t0 ~= 0 then
								t1:32 = mem32[stack + frame.zq + 12]
								mem32[a0 + 4] = t1:32
							end
						end
					end
				end
				t0:32 = mem32[stack + frame.dual]
				if t0:32 ~= 0 then
					t0:32 = 0
					mem32[stack + frame.dual] = t0:32
					qx:32 += 2
					a0 = mem64[stack + frame.cov_b]
					if a0 ~= 0 then
						mem64[stack + frame.cov] = a0
						addr_stack @a0, frame.zq
						addr_stack @a1, frame.zq_b
						t0 = mem64[a1 + 0]
						mem64[a0 + 0] = t0
						t0 = mem64[a1 + 8]
						mem64[a0 + 8] = t0
						t0:32 = 16
						mem32[stack + frame.voff] = t0:32
						t0:32 = 2
						mem32[stack + frame.qx_step] = t0:32
						a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_fmt + 0]
						goto .wb_fast4_go
					end
					qx:32 += 2
					goto .qx_lp
				end
				t0:32 = mem32[stack + frame.qx_step]
				qx:32 += t0:32
				goto .qx_lp

				.wb_slow:
				t0:32 = 0
				mem32[stack + frame.lane] = t0:32
				.wb_lane:
				a0:32 = mem32[stack + frame.lane]
				if a0:32 >=u 4 then
					qx:32 += 2
					goto .qx_lp
				end
				t0 = 1
				t1:32 = a0:32
				while t1:32 >u 0 do
					t0 <<= 1
					t1:32 -= 1
				end
				t1 = mem64[stack + frame.cov]
				t1 &= t0
				if t1 == 0 then
					goto .wb_nx_lane
				end

				// px, py
				a1:32 = a0:32
				a1:32 &= 1
				a1:32 += qx:32
				a2:32 = a0:32
				a2:32 >>= 1
				a2:32 += qy:32

				// Write depth if depth_write != 0
				t0 = mem64[stack + frame.cur_pipe]
				t1:32 = mem32[t0 + CpuPipeRec.depth_write]
				if t1:32 ~= 0 then
					t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
					if t0 ~= 0 then
						t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
						t1 *= a2
						t0 += t1
						addr_stack @a3, frame.zq
						t1:32 = mem32[a3 + a0 * 4]
						mem32[t0 + a1 * 4] = t1:32
					end
				end

				// Write active MRTs 0..color_count-1 (v0..3 -> mrt0, v4..7 -> mrt1, v8..11 -> mrt2, v12..15 -> mrt3)
				t0:32 = 0
				mem32[stack + frame.mrt] = t0:32
				.wb_mrt:
				a3:32 = mem32[stack + frame.mrt]
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_count]
				if a3:32 >=u t0:32 then
					goto .wb_nx_lane
				end
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.color_ptr
				a0 = mem64[t0 + a3 * 8]
				if a0 == 0 then
					goto .wb_nx_mrt
				end
				// Gather 4 channels from SoA vregs[mrt*4 + 0..3][lane] into frame.rgba[0..3]
				a1:32 = mem32[stack + frame.lane]
				a0:32 = mem32[stack + frame.ww_bytes] // 16 or 32 bytes per vreg
				t0 := a3
				t0 <<= 2 // mrt * 4
				t0 *= a0 // mrt * 4 * ww_bytes
				t1 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs]
				t1 += t0
				a2:32 = mem32[t1 + a1 * 4]
				mem32[stack + frame.rgba + 0] = a2:32
				t1 += a0
				a2:32 = mem32[t1 + a1 * 4]
				mem32[stack + frame.rgba + 4] = a2:32
				t1 += a0
				a2:32 = mem32[t1 + a1 * 4]
				mem32[stack + frame.rgba + 8] = a2:32
				t1 += a0
				a2:32 = mem32[t1 + a1 * 4]
				mem32[stack + frame.rgba + 12] = a2:32

				// Compute pixel byte address = color_ptr[mrt] + py*pitch + px*bpp
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.color_fmt
				a0:32 = mem32[t0 + a3 * 4]
				invoke core.format_info
				if r0 ~= 0 then
					r0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				end
				if r0 == 0 then
					r0 = 4
				end
				t0 := r0 // bpp (distinct from a0 on aapcs64!)
				a3:32 = mem32[stack + frame.mrt]
				a0:32 = mem32[stack + frame.lane]
				a1:32 = a0:32
				a1:32 &= 1
				a1:32 += qx:32
				a2:32 = a0:32
				a2:32 >>= 1
				a2:32 += qy:32
				a1 *= t0 // px * bpp
				t1 := cdev
				t1 += CpuDev.cmd + CpuCmdState.color_pitch
				t0:32 = mem32[t1 + a3 * 4]
				t0 *= a2
				t1 := cdev
				t1 += CpuDev.cmd + CpuCmdState.color_ptr
				a0 = mem64[t1 + a3 * 8]
				a0 += t0
				a0 += a1
				t1 := cdev
				t1 += CpuDev.cmd + CpuCmdState.color_fmt
				a1:32 = mem32[t1 + a3 * 4]
				t0 = mem64[stack + frame.cur_pipe]
				a2:32 = mem32[t0 + CpuPipeRec.blend]
				addr_stack @a3, frame.rgba
				invoke _write_pixel_mrt

				.wb_nx_mrt:
				t0:32 = mem32[stack + frame.mrt]
				t0:32 += 1
				mem32[stack + frame.mrt] = t0:32
				goto .wb_mrt

				.wb_nx_lane:
				t0:32 = mem32[stack + frame.lane]
				t0:32 += 1
				mem32[stack + frame.lane] = t0:32
				goto .wb_lane

				.tile_tri_nx:
				t0:32 = mem32[stack + frame.cur_k]
				t0:32 += 1
				mem32[stack + frame.cur_k] = t0:32
				goto .tile_tri_lp

				// Extended Milestone 4 per-sample rasterizer (true per-sample MSAA 2x/4x, front/back stencil, per-target blend, depth bounds/clamp, read-only D/S)
				.tile_tri_ext:
				addr_stack @a0, frame.pcp
				movi @a1, cgfx.PixelCommitParams.SIZE
				invoke core._zero
				// Populate invariant triangle & pass state in PixelCommitParams once per triangle
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.tri_vx
				a1 := tri
				a1 += TriSetup.vx
				a2 = 12
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.tri_vy
				a1 := tri
				a1 += TriSetup.vy
				a2 = 12
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.tri_ea
				a1 := tri
				a1 += TriSetup.ea
				a2 = 12
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.tri_eb
				a1 := tri
				a1 += TriSetup.eb
				a2 = 12
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.tri_bias
				a1 := tri
				a1 += TriSetup.bias
				a2 = 12
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.tri_sz
				a1 := tri
				a1 += TriSetup.sz
				a2 = 12
				invoke core._copy
				t0:32 = mem32[tri + TriSetup.inv_a2]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.tri_inv_a2] = t0:32
				t0:32 = mem32[tri + TriSetup.zbias]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.tri_zbias] = t0:32
				t0:32 = mem32[tri + TriSetup.is_front]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.is_front] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.pass_samples]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.samples] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_count]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.color_count] = t0:32
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.color_ptrs
				a1 := cdev
				a1 += CpuDev.cmd + CpuCmdState.color_ptr
				a2 = 32
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.color_pitches
				a1 := cdev
				a1 += CpuDev.cmd + CpuCmdState.color_pitch
				a2 = 16
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.color_slices
				a1 := cdev
				a1 += CpuDev.cmd + CpuCmdState.color_slice
				a2 = 16
				invoke core._copy
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.color_fmts
				a1 := cdev
				a1 += CpuDev.cmd + CpuCmdState.color_fmt
				a2 = 16
				invoke core._copy
				t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
				mem64[stack + frame.pcp + cgfx.PixelCommitParams.depth_ptr] = t0
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.depth_pitch] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_slice]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.depth_slice] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_fmt]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.depth_fmt] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.pass_flags]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.pass_flags] = t0:32
				a0 = mem64[stack + frame.cur_pipe]
				t0:32 = mem32[a0 + CpuPipeRec.depth_cmp]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.depth_cmp] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.depth_write]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.depth_write] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.depth_clamp]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.depth_clamp] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.depth_bounds_en]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.depth_bounds_en] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.sample_mask]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.sample_mask] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.alpha_to_cov]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.alpha_to_cov] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.dynamic_mask]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.dynamic_mask] = t0:32
				t0 := a0
				t0 += CpuPipeRec.stencil
				mem64[stack + frame.pcp + cgfx.PixelCommitParams.stencil] = t0
				t0:32 = mem32[a0 + CpuPipeRec.blend_count]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.blend_count] = t0:32
				if t0:32 ~= 0 then
					t0 := a0
					t0 += CpuPipeRec.blend_targets
					mem64[stack + frame.pcp + cgfx.PixelCommitParams.blend_targets] = t0
				end
				t0:32 = mem32[a0 + CpuPipeRec.blend_const + 0]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.blend_const + 0] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.blend_const + 4]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.blend_const + 4] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.blend_const + 8]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.blend_const + 8] = t0:32
				t0:32 = mem32[a0 + CpuPipeRec.blend_const + 12]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.blend_const + 12] = t0:32
				t0 = mem64[stack + frame.cur_st]
				t0 += PassDrawState.dyn
				mem64[stack + frame.pcp + cgfx.PixelCommitParams.dyn] = t0

				qy:32 = mem32[stack + frame.y_min]
				.ext_y_lp:
				t0:32 = mem32[stack + frame.y_end]
				if qy:32 >=u t0:32 then
					goto .tile_tri_nx
				end
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.py] = qy:32
				qx:32 = mem32[stack + frame.x_min]
				.ext_x_lp:
				t0:32 = mem32[stack + frame.x_end]
				if qx:32 >=u t0:32 then
					qy:32 += 1
					goto .ext_y_lp
				end
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.px] = qx:32
				addr_stack @a0, frame.pcp
				invoke cgfx.pixel_has_coverage
				if r0:32 == 0 then
					qx:32 += 1
					goto .ext_x_lp
				end
				// Shade pixel ONCE at pixel center (true MSAA, never shader supersampling!)
				addr_stack @a0, frame.pcp
				a1 := tri
				a1 += TriSetup.inv_w
				a2 := tri
				a2 += TriSetup.vattr
				a3 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.bary_vals]
				t0:32 = mem32[stack + frame.ww_bytes]
				mem32[stack + frame.pcp + cgfx.PixelCommitParams.ww_bytes] = t0:32
				invoke cgfx.interp_pixel_varyings
				t0 = 1
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.exec_mask] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask] = t0
				a0 = mem64[stack + frame.cur_pipe]
				a0 += CpuPipeRec.fs
				addr_stack @a1, frame.wctx
				invoke _exec_prog_wave
				t0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask]
				t0 &= 1
				if t0 == 0 then
					qx:32 += 1
					goto .ext_x_lp
				end
				// Extract up to color_count MRT outputs from vregs[mrt*4 .. mrt*4+3] lane 0 into pcp.fs_rgba
				a1:32 = mem32[stack + frame.ww_bytes]
				a2 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs]
				t0 = 0
				.ext_mrt_lp:
				t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_count]
				if t0:32 >=u t1:32 then
					goto .ext_mrt_done
				end
				mem32[stack + frame.mrt] = t0:32
				a3 := t0
				a3 <<= 2
				a3 *= a1
				a3 += a2
				addr_stack @a0, frame.pcp
				a0 += cgfx.PixelCommitParams.fs_rgba
				t1 := t0
				t1 <<= 4
				a0 += t1
				t1:32 = mem32[a3]
				mem32[a0 + 0] = t1:32
				a3 += a1
				t1:32 = mem32[a3]
				mem32[a0 + 4] = t1:32
				a3 += a1
				t1:32 = mem32[a3]
				mem32[a0 + 8] = t1:32
				a3 += a1
				t1:32 = mem32[a3]
				mem32[a0 + 12] = t1:32
				t0:32 = mem32[stack + frame.mrt]
				t0:32 += 1
				goto .ext_mrt_lp
				.ext_mrt_done:
				addr_stack @a0, frame.pcp
				invoke cgfx.commit_pixel_samples
				qx:32 += 1
				goto .ext_x_lp

				.done:
			end
			ret
		end

	// _tri_zbias(tri: arg0, bias_const_bits: arg1, bias_slope_bits: arg2) -> ret0 zbias f32 bits
	// Computes bias_const + bias_slope * max(|dz/dx|, |dz/dy|) with unfused IEEE-754 ops (DETERMINISTIC-safe).
	align 4
	_tri_zbias:
		do
			let a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
			// Fast path: when slope == +-0.0, skip derivative division (also eliminates 0.0*NaN on sliver triangles!)
			t0:32 = a2:32
			t0:32 &= 0x7FFFFFFF
			if t0:32 == 0 then
				r0:32 = a1:32
				ret
			end
			frame save abi.lr, locals(f: u32[24]), align 16
				if_arch aarch64
					// x0=tri, w1=bc, w2=bs
					mov x9, x0
					str w1, [sp, frame.f + 80]
					str w2, [sp, frame.f + 84]
					// Convert 28.4 fixed vx/vy to pixel-space f32 and load f32 sz0..sz2
					movi w10, 0x3D800000 // 0.0625f
					fmov s5, w10
					ldr w11, [x9, TriSetup.vx + 0]
					scvtf s0, w11
					fmul s0, s0, s5
					str s0, [sp, frame.f + 0]
					ldr w11, [x9, TriSetup.vx + 4]
					scvtf s0, w11
					fmul s0, s0, s5
					str s0, [sp, frame.f + 4]
					ldr w11, [x9, TriSetup.vx + 8]
					scvtf s0, w11
					fmul s0, s0, s5
					str s0, [sp, frame.f + 8]
					ldr w11, [x9, TriSetup.vy + 0]
					scvtf s0, w11
					fmul s0, s0, s5
					str s0, [sp, frame.f + 12]
					ldr w11, [x9, TriSetup.vy + 4]
					scvtf s0, w11
					fmul s0, s0, s5
					str s0, [sp, frame.f + 16]
					ldr w11, [x9, TriSetup.vy + 8]
					scvtf s0, w11
					fmul s0, s0, s5
					str s0, [sp, frame.f + 20]
					ldr s0, [x9, TriSetup.sz + 0]
					str s0, [sp, frame.f + 24]
					ldr s0, [x9, TriSetup.sz + 4]
					str s0, [sp, frame.f + 28]
					ldr s0, [x9, TriSetup.sz + 8]
					str s0, [sp, frame.f + 32]
					// dx1=slot1-slot0 (36), dy1=slot4-slot3 (40), dx2=slot2-slot0 (44), dy2=slot5-slot3 (48)
					ldr s0, [sp, frame.f + 4]
					ldr s1, [sp, frame.f + 0]
					fsub s2, s0, s1
					str s2, [sp, frame.f + 36]
					ldr s0, [sp, frame.f + 16]
					ldr s1, [sp, frame.f + 12]
					fsub s2, s0, s1
					str s2, [sp, frame.f + 40]
					ldr s0, [sp, frame.f + 8]
					ldr s1, [sp, frame.f + 0]
					fsub s2, s0, s1
					str s2, [sp, frame.f + 44]
					ldr s0, [sp, frame.f + 20]
					ldr s1, [sp, frame.f + 12]
					fsub s2, s0, s1
					str s2, [sp, frame.f + 48]
					// dz1=slot7-slot6 (52), dz2=slot8-slot6 (56)
					ldr s0, [sp, frame.f + 28]
					ldr s1, [sp, frame.f + 24]
					fsub s2, s0, s1
					str s2, [sp, frame.f + 52]
					ldr s0, [sp, frame.f + 32]
					ldr s1, [sp, frame.f + 24]
					fsub s2, s0, s1
					str s2, [sp, frame.f + 56]
					// det = dx1*dy2 - dx2*dy1 (60)
					ldr s0, [sp, frame.f + 36]
					ldr s1, [sp, frame.f + 48]
					fmul s2, s0, s1
					ldr s0, [sp, frame.f + 44]
					ldr s1, [sp, frame.f + 40]
					fmul s3, s0, s1
					fsub s2, s2, s3
					str s2, [sp, frame.f + 60]
					// numx = dz1*dy2 - dz2*dy1 (64)
					ldr s0, [sp, frame.f + 52]
					ldr s1, [sp, frame.f + 48]
					fmul s2, s0, s1
					ldr s0, [sp, frame.f + 56]
					ldr s1, [sp, frame.f + 40]
					fmul s3, s0, s1
					fsub s2, s2, s3
					str s2, [sp, frame.f + 64]
					// numy = dz1*dx2 - dz2*dx1 (68)
					ldr s0, [sp, frame.f + 52]
					ldr s1, [sp, frame.f + 44]
					fmul s2, s0, s1
					ldr s0, [sp, frame.f + 56]
					ldr s1, [sp, frame.f + 36]
					fmul s3, s0, s1
					fsub s2, s2, s3
					str s2, [sp, frame.f + 68]
					// Guard det == +-0.0 (collinear/sliver triangle): return bias_const
					ldr w10, [sp, frame.f + 60]
					and w10, w10, 0x7FFFFFFF
					cbz w10, .a64_det0
					// dzdx = numx / det, dzdy = numy / det
					ldr s0, [sp, frame.f + 64]
					ldr s1, [sp, frame.f + 60]
					fdiv s0, s0, s1
					fabs s0, s0
					ldr s2, [sp, frame.f + 68]
					ldr s3, [sp, frame.f + 60]
					fdiv s2, s2, s3
					fabs s2, s2
					fmaxnm s0, s0, s2 // max_slope
					// bias = const + slope * max_slope (unfused)
					ldr w10, [sp, frame.f + 84]
					fmov s1, w10
					fmul s1, s1, s0
					ldr w10, [sp, frame.f + 80]
					fmov s2, w10
					fadd s0, s1, s2
					fmov w0, s0
					b .a64_zb_done
					.a64_det0:
					ldr w0, [sp, frame.f + 80]
					.a64_zb_done:
				else
					if_abi win64
						mov r10, rcx
						mov dword [rsp + frame.f + 80], edx
						mov dword [rsp + frame.f + 84], r8d
					else
						mov r10, rdi
						mov dword [rsp + frame.f + 80], esi
						mov dword [rsp + frame.f + 84], edx
					end
					// Convert 28.4 fixed vx/vy to pixel-space f32 and load f32 sz0..sz2
					movi r11d, 0x3D800000 // 0.0625f
					movd xmm5, r11d
					cvtsi2ss xmm0, dword [r10 + TriSetup.vx + 0]
					mulss xmm0, xmm5
					movss dword [rsp + frame.f + 0], xmm0
					cvtsi2ss xmm0, dword [r10 + TriSetup.vx + 4]
					mulss xmm0, xmm5
					movss dword [rsp + frame.f + 4], xmm0
					cvtsi2ss xmm0, dword [r10 + TriSetup.vx + 8]
					mulss xmm0, xmm5
					movss dword [rsp + frame.f + 8], xmm0
					cvtsi2ss xmm0, dword [r10 + TriSetup.vy + 0]
					mulss xmm0, xmm5
					movss dword [rsp + frame.f + 12], xmm0
					cvtsi2ss xmm0, dword [r10 + TriSetup.vy + 4]
					mulss xmm0, xmm5
					movss dword [rsp + frame.f + 16], xmm0
					cvtsi2ss xmm0, dword [r10 + TriSetup.vy + 8]
					mulss xmm0, xmm5
					movss dword [rsp + frame.f + 20], xmm0
					movss xmm0, dword [r10 + TriSetup.sz + 0]
					movss dword [rsp + frame.f + 24], xmm0
					movss xmm0, dword [r10 + TriSetup.sz + 4]
					movss dword [rsp + frame.f + 28], xmm0
					movss xmm0, dword [r10 + TriSetup.sz + 8]
					movss dword [rsp + frame.f + 32], xmm0
					// dx1 (36), dy1 (40), dx2 (44), dy2 (48)
					movss xmm0, dword [rsp + frame.f + 4]
					subss xmm0, dword [rsp + frame.f + 0]
					movss dword [rsp + frame.f + 36], xmm0
					movss xmm0, dword [rsp + frame.f + 16]
					subss xmm0, dword [rsp + frame.f + 12]
					movss dword [rsp + frame.f + 40], xmm0
					movss xmm0, dword [rsp + frame.f + 8]
					subss xmm0, dword [rsp + frame.f + 0]
					movss dword [rsp + frame.f + 44], xmm0
					movss xmm0, dword [rsp + frame.f + 20]
					subss xmm0, dword [rsp + frame.f + 12]
					movss dword [rsp + frame.f + 48], xmm0
					// dz1 (52), dz2 (56)
					movss xmm0, dword [rsp + frame.f + 28]
					subss xmm0, dword [rsp + frame.f + 24]
					movss dword [rsp + frame.f + 52], xmm0
					movss xmm0, dword [rsp + frame.f + 32]
					subss xmm0, dword [rsp + frame.f + 24]
					movss dword [rsp + frame.f + 56], xmm0
					// det = dx1*dy2 - dx2*dy1 (60)
					movss xmm0, dword [rsp + frame.f + 36]
					mulss xmm0, dword [rsp + frame.f + 48]
					movss xmm1, dword [rsp + frame.f + 44]
					mulss xmm1, dword [rsp + frame.f + 40]
					subss xmm0, xmm1
					movss dword [rsp + frame.f + 60], xmm0
					// numx = dz1*dy2 - dz2*dy1 (64)
					movss xmm0, dword [rsp + frame.f + 52]
					mulss xmm0, dword [rsp + frame.f + 48]
					movss xmm1, dword [rsp + frame.f + 56]
					mulss xmm1, dword [rsp + frame.f + 40]
					subss xmm0, xmm1
					movss dword [rsp + frame.f + 64], xmm0
					// numy = dz1*dx2 - dz2*dx1 (68)
					movss xmm0, dword [rsp + frame.f + 52]
					mulss xmm0, dword [rsp + frame.f + 44]
					movss xmm1, dword [rsp + frame.f + 56]
					mulss xmm1, dword [rsp + frame.f + 36]
					subss xmm0, xmm1
					movss dword [rsp + frame.f + 68], xmm0
					// Guard det == +-0.0 (collinear/sliver triangle): return bias_const
					mov r11d, dword [rsp + frame.f + 60]
					and r11d, 0x7FFFFFFF
					jz .x64_det0
					// dzdx = numx / det, dzdy = numy / det
					movss xmm0, dword [rsp + frame.f + 64]
					divss xmm0, dword [rsp + frame.f + 60]
					movss xmm1, dword [rsp + frame.f + 68]
					divss xmm1, dword [rsp + frame.f + 60]
					movi r11d, 0x7FFFFFFF
					movd xmm2, r11d
					andps xmm0, xmm2
					andps xmm1, xmm2
					maxss xmm0, xmm1
					movss xmm1, dword [rsp + frame.f + 84]
					mulss xmm1, xmm0
					movss xmm2, dword [rsp + frame.f + 80]
					addss xmm1, xmm2
					movd r11d, xmm1
					mov eax, r11d
					jmp .x64_zb_done
					.x64_det0:
					mov eax, dword [rsp + frame.f + 80]
					.x64_zb_done:
				end
			end
			ret
		end

	// _setup_tri_to(cdev: arg0, st: arg1 (*PassDrawState), verts3_ptr: arg2, out_tri: arg3) -> ret0 (1=kept, 0=culled)
	// Pure & thread-safe! Reads snapshotted viewport/scissor/pipe from `st`, writes TriSetup into *out_tri.
	align 64, nop
	_setup_tri_to:
		do
			let cdev @ abi.s0, st @ abi.s1, vptr @ abi.s2, tri @ abi.s3, i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vpf: u32[4], area2: i64, s_ok: u32), align 16
				cdev := a0
				st := a1
				vptr := a2
				tri := a3

				// Load snapshotted viewport dims from PassDrawState
				t0:32 = mem32[st + PassDrawState.vp_x]
				mem32[stack + frame.vpf + 0] = t0:32
				t0:32 = mem32[st + PassDrawState.vp_y]
				mem32[stack + frame.vpf + 4] = t0:32
				t0:32 = mem32[st + PassDrawState.vp_w]
				mem32[stack + frame.vpf + 8] = t0:32
				t0:32 = mem32[st + PassDrawState.vp_h]
				mem32[stack + frame.vpf + 12] = t0:32

				// Project vertices with unfused viewport transform, clamp sz to [0, 1], snap sx/sy to 28.4 fixed-point
				t0:32 = 1
				mem32[stack + frame.s_ok] = t0:32
				i = 0
				while i <u 3 do
					t0 := i
					movi @t1, 80
					t0 *= t1
					t0 += vptr
					t1 := i
					t1 <<= 2 // * 4B
					a0 := tri
					if_arch aarch64
						ldr s0, [x9, 0]         // cx
						ldr s1, [x9, 4]         // cy
						ldr s2, [x9, 8]         // cz
						ldr s3, [x9, 12]        // cw
						movi w11, 0x3727C5AC    // 1e-5f
						fmov s4, w11
						fcmp s3, s4
						b.gt .a_w_ok
						str wzr, [sp, frame.s_ok]
						b .a_v_end
						.a_w_ok:
						movi w11, 0x3F800000
						fmov s4, w11
						fdiv s3, s4, s3         // inv_w = 1/w
						fmul s0, s0, s3         // ndc_x
						fmul s1, s1, s3         // ndc_y
						fmul s2, s2, s3         // ndc_z
						// Clamp sz = clamp(ndc_z, 0.0f, 1.0f)
						fmov s5, wzr
						fmaxnm s2, s2, s5
						fminnm s2, s2, s4
						// Unfused viewport transform matching x86-64 SSE2 bit-for-bit
						movi w11, 0x3F000000    // 0.5f
						fmov s4, w11
						fmul s0, s0, s4
						fadd s0, s0, s4         // ndc_x * 0.5 + 0.5
						fmul s1, s1, s4
						fsub s1, s4, s1         // 0.5 - ndc_y * 0.5 (Vulkan/Bifrost top-down Y)
						ldr w11, [sp, frame.vpf + 8]
						ucvtf s5, w11
						fmul s0, s0, s5
						ldr w11, [sp, frame.vpf + 0]
						ucvtf s6, w11
						fadd s0, s0, s6         // sx
						ldr w11, [sp, frame.vpf + 12]
						ucvtf s5, w11
						fmul s1, s1, s5
						ldr w11, [sp, frame.vpf + 4]
						ucvtf s6, w11
						fadd s1, s1, s6         // sy
						// Snap to 28.4 fixed-point: roundTiesToEven(clamp(s * 16.0, -2^28, +2^28))
						movi w11, 0x41800000    // 16.0f
						fmov s4, w11
						fmul s0, s0, s4
						fmul s1, s1, s4
						movi w11, 0xCD800000    // -2^28
						fmov s5, w11
						movi w11, 0x4D800000    // +2^28
						fmov s6, w11
						fmaxnm s0, s0, s5
						fminnm s0, s0, s6
						fmaxnm s1, s1, s5
						fminnm s1, s1, s6
						fcvtns w11, s0
						add x12, x0, TriSetup.vx
						str w11, [x12, x10]
						fcvtns w11, s1
						add x12, x0, TriSetup.vy
						str w11, [x12, x10]
						add x12, x0, TriSetup.sz
						str s2, [x12, x10]
						add x12, x0, TriSetup.inv_w
						str s3, [x12, x10]
						.a_v_end:
					else
						// t0=r10 (vptr+i*64), t1=r11 (i*4), a0=rdi(sysv)/rcx(win64) (tri)
						// Volatile xmm0..xmm5 ONLY (Win64 ABI safe!)
						movss xmm0, dword [r10 + 0]
						movss xmm1, dword [r10 + 4]
						movss xmm2, dword [r10 + 8]
						movss xmm3, dword [r10 + 12]
						movi eax, 0x3727C5AC    // 1e-5f
						movd xmm4, eax
						ucomiss xmm3, xmm4
						ja .x_w_ok
						mov dword [rsp + frame.s_ok], 0
						jmp .x_v_end
						.x_w_ok:
						movi eax, 0x3F800000
						movd xmm4, eax
						divss xmm4, xmm3        // inv_w
						mulss xmm0, xmm4        // ndc_x
						mulss xmm1, xmm4        // ndc_y
						mulss xmm2, xmm4        // ndc_z
						// Clamp sz = clamp(ndc_z, 0.0f, 1.0f)
						xorps xmm5, xmm5
						maxss xmm2, xmm5
						movi eax, 0x3F800000
						movd xmm5, eax
						minss xmm2, xmm5
						// Viewport transform
						movi eax, 0x3F000000
						movd xmm5, eax
						mulss xmm0, xmm5
						addss xmm0, xmm5
						mulss xmm1, xmm5
						movaps xmm3, xmm5
						subss xmm3, xmm1
						mov eax, dword [rsp + frame.vpf + 8]
						cvtsi2ss xmm1, eax
						mulss xmm0, xmm1
						mov eax, dword [rsp + frame.vpf + 0]
						cvtsi2ss xmm1, eax
						addss xmm0, xmm1
						mov eax, dword [rsp + frame.vpf + 12]
						cvtsi2ss xmm1, eax
						mulss xmm3, xmm1
						mov eax, dword [rsp + frame.vpf + 4]
						cvtsi2ss xmm1, eax
						addss xmm3, xmm1
						// Snap to 28.4 fixed-point: roundTiesToEven(clamp(s * 16.0, -2^28, +2^28))
						movi eax, 0x41800000    // 16.0f
						movd xmm5, eax
						mulss xmm0, xmm5
						mulss xmm3, xmm5
						movi eax, 0xCD800000    // -2^28
						movd xmm1, eax
						movi eax, 0x4D800000    // +2^28
						movd xmm5, eax
						maxss xmm0, xmm1
						minss xmm0, xmm5
						maxss xmm3, xmm1
						minss xmm3, xmm5
						cvtss2si eax, xmm0
						if_abi win64
							mov dword [rcx + TriSetup.vx + r11], eax
							cvtss2si eax, xmm3
							mov dword [rcx + TriSetup.vy + r11], eax
							movss dword [rcx + TriSetup.sz + r11], xmm2
							movss dword [rcx + TriSetup.inv_w + r11], xmm4
						else
							mov dword [rdi + TriSetup.vx + r11], eax
							cvtss2si eax, xmm3
							mov dword [rdi + TriSetup.vy + r11], eax
							movss dword [rdi + TriSetup.sz + r11], xmm2
							movss dword [rdi + TriSetup.inv_w + r11], xmm4
						end
						.x_v_end:
					end
					i += 1
				end

				t0:32 = mem32[stack + frame.s_ok]
				if t0:32 == 0 then
					goto .done
				end

				// Exact i64 canonical Y-down screen-CCW double-area: A2 = (y1 - y0)*(x2 - x0) - (x1 - x0)*(y2 - y0)
				t0 = smem32[tri + TriSetup.vy + 4]
				t1 = smem32[tri + TriSetup.vy + 0]
				t0 -= t1
				a0 = smem32[tri + TriSetup.vx + 8]
				a1 = smem32[tri + TriSetup.vx + 0]
				a0 -= a1
				t0 *= a0
				a2 = smem32[tri + TriSetup.vx + 4]
				a2 -= a1
				a3 = smem32[tri + TriSetup.vy + 8]
				a3 -= t1
				a2 *= a3
				t0 -= a2
				if t0 == 0 then
					goto .done
				end
				mem64[stack + frame.area2] = t0

				// Winding & backface/frontface culling on exact i64 A2 (>0 = screen-CCW, <0 = screen-CW)
				t1 = mem64[st + PassDrawState.pipe]
				a1:32 = 0
				if t0 >s 0 then
					a1:32 = 1
				end
				a2:32 = mem32[t1 + CpuPipeRec.front]
				if a2:32 == bt.Front.CW then
					a1:32 ^= 1
				end
				mem32[tri + TriSetup.is_front] = a1:32
				a0:32 = mem32[t1 + CpuPipeRec.cull]
				if a0:32 ~= bt.Cull.NONE then
					if a0:32 == bt.Cull.BACK then
						if a1:32 == 0 then
							goto .done
						end
					elseif a0:32 == bt.Cull.FRONT then
						if a1:32 ~= 0 then
							goto .done
						end
					end
				end

				// Canonical screen-CCW edge deltas: ea = [y2-y1, y0-y2, y1-y0], eb = [x1-x2, x2-x0, x0-x1]
				// If surviving triangle has A2 < 0 (CW / two-sided): negate A2 and all ea/eb BEFORE computing bias!
				a0 = smem32[tri + TriSetup.vy + 8]
				a1 = smem32[tri + TriSetup.vy + 4]
				a0 -= a1 // ea0 = y2 - y1
				a2 = smem32[tri + TriSetup.vx + 4]
				a3 = smem32[tri + TriSetup.vx + 8]
				a2 -= a3 // eb0 = x1 - x2
				if t0 <s 0 then
					a0 = -a0
					a2 = -a2
				end
				mem32[tri + TriSetup.ea + 0] = a0:32
				mem32[tri + TriSetup.eb + 0] = a2:32

				a0 = smem32[tri + TriSetup.vy + 0]
				a1 = smem32[tri + TriSetup.vy + 8]
				a0 -= a1 // ea1 = y0 - y2
				a2 = smem32[tri + TriSetup.vx + 8]
				a3 = smem32[tri + TriSetup.vx + 0]
				a2 -= a3 // eb1 = x2 - x0
				if t0 <s 0 then
					a0 = -a0
					a2 = -a2
				end
				mem32[tri + TriSetup.ea + 4] = a0:32
				mem32[tri + TriSetup.eb + 4] = a2:32

				a0 = smem32[tri + TriSetup.vy + 4]
				a1 = smem32[tri + TriSetup.vy + 0]
				a0 -= a1 // ea2 = y1 - y0
				a2 = smem32[tri + TriSetup.vx + 0]
				a3 = smem32[tri + TriSetup.vx + 4]
				a2 -= a3 // eb2 = x0 - x1
				if t0 <s 0 then
					a0 = -a0
					a2 = -a2
					t0 = -t0
					mem64[stack + frame.area2] = t0
				end
				mem32[tri + TriSetup.ea + 8] = a0:32
				mem32[tri + TriSetup.eb + 8] = a2:32

				// Top-left fill bias per edge: 0 if (ea > 0) || (ea == 0 && eb > 0), else -1
				i = 0
				while i <u 3 do
					t0 := i
					t0 <<= 2
					t0 += tri
					a0 = smem32[t0 + TriSetup.ea]
					a1 = smem32[t0 + TriSetup.eb]
					movi @a2:32, 0xFFFFFFFF
					if a0 >s 0 then
						a2:32 = 0
					elseif a0 == 0 then
						if a1 >s 0 then
							a2:32 = 0
						end
					end
					mem32[t0 + TriSetup.bias] = a2:32
					i += 1
				end

				// inv_a2 = 1.0f / f32(A2) from exact 64-bit positive A2
				t0 = mem64[stack + frame.area2]
				a0 := tri
				if_arch aarch64
					scvtf s0, x9
					movi w10, 0x3F800000
					fmov s1, w10
					fdiv s0, s1, s0
					str s0, [x0, TriSetup.inv_a2]
				else
					cvtsi2ss xmm0, r10
					movi eax, 0x3F800000
					movd xmm1, eax
					divss xmm1, xmm0
					if_abi win64
						movss dword [rcx + TriSetup.inv_a2], xmm1
					else
						movss dword [rdi + TriSetup.inv_a2], xmm1
					end
				end

				// Exact tight integer pixel-center AABB + 64-bit scissor clamp (before clamping sc_x/sc_y to 0!)
				a0 = smem32[tri + TriSetup.vx + 0]
				a1 := a0
				t0 = smem32[tri + TriSetup.vx + 4]
				if t0 <s a0 then
					a0 := t0
				end
				if t0 >s a1 then
					a1 := t0
				end
				t0 = smem32[tri + TriSetup.vx + 8]
				if t0 <s a0 then
					a0 := t0
				end
				if t0 >s a1 then
					a1 := t0
				end
				a0 += 7
				a0 >>>= 4 // minx = (min_vx + 7) >>s 4
				a1 += 8
				a1 >>>= 4 // maxx = (max_vx + 8) >>s 4

				t0 = smem32[st + PassDrawState.sc_x]
				t1:32 = mem32[st + PassDrawState.sc_w]
				t1 += t0
				if t0 <s 0 then
					t0 = 0
				end
				a2:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_w]
				if t1 >s a2 then
					t1 := a2
				end
				if a0 <s t0 then
					a0 := t0
				end
				if a1 >s t1 then
					a1 := t1
				end
				if a0 >=s a1 then
					goto .done
				end
				mem32[tri + TriSetup.x0] = a0:32
				mem32[tri + TriSetup.x1] = a1:32

				a0 = smem32[tri + TriSetup.vy + 0]
				a1 := a0
				t0 = smem32[tri + TriSetup.vy + 4]
				if t0 <s a0 then
					a0 := t0
				end
				if t0 >s a1 then
					a1 := t0
				end
				t0 = smem32[tri + TriSetup.vy + 8]
				if t0 <s a0 then
					a0 := t0
				end
				if t0 >s a1 then
					a1 := t0
				end
				a0 += 7
				a0 >>>= 4 // miny = (min_vy + 7) >>s 4
				a1 += 8
				a1 >>>= 4 // maxy = (max_vy + 8) >>s 4

				t0 = smem32[st + PassDrawState.sc_y]
				t1:32 = mem32[st + PassDrawState.sc_h]
				t1 += t0
				if t0 <s 0 then
					t0 = 0
				end
				a2:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_h]
				if t1 >s a2 then
					t1 := a2
				end
				if a0 <s t0 then
					a0 := t0
				end
				if a1 >s t1 then
					a1 := t1
				end
				if a0 >=s a1 then
					goto .done
				end
				// Keep exact y0 >= sc_y0 (NO &= ~1 rounding!)
				mem32[tri + TriSetup.y0] = a0:32
				mem32[tri + TriSetup.y1] = a1:32

				// Pre-divide all 16 varying slots by w: vattr[slot*3 + v] = verts[v][4 + slot] * inv_w[v]
				i = 0
				while i <u 16 do
					t0 := i
					t0 <<= 3
					t1 := i
					t1 <<= 2
					t0 += t1
					t0 += tri
					t0 += TriSetup.vattr // dst 3 f32s
					t1 := i
					t1 += 4
					t1 <<= 2             // offset in each 80B vertex
					a0 := vptr
					a0 += t1
					a1 := tri
					if_arch aarch64
						ldr s0, [x0, 0]
						ldr s3, [x1, TriSetup.inv_w + 0]
						fmul s0, s0, s3
						str s0, [x9, 0]
						ldr s0, [x0, 80]
						ldr s3, [x1, TriSetup.inv_w + 4]
						fmul s0, s0, s3
						str s0, [x9, 4]
						ldr s0, [x0, 160]
						ldr s3, [x1, TriSetup.inv_w + 8]
						fmul s0, s0, s3
						str s0, [x9, 8]
					else
						if_abi win64
							movss xmm0, dword [rcx + 0]
							mulss xmm0, dword [rdx + TriSetup.inv_w + 0]
							movss dword [r10 + 0], xmm0
							movss xmm0, dword [rcx + 80]
							mulss xmm0, dword [rdx + TriSetup.inv_w + 4]
							movss dword [r10 + 4], xmm0
							movss xmm0, dword [rcx + 160]
							mulss xmm0, dword [rdx + TriSetup.inv_w + 8]
							movss dword [r10 + 8], xmm0
						else
							movss xmm0, dword [rdi + 0]
							mulss xmm0, dword [rsi + TriSetup.inv_w + 0]
							movss dword [r10 + 0], xmm0
							movss xmm0, dword [rdi + 80]
							mulss xmm0, dword [rsi + TriSetup.inv_w + 4]
							movss dword [r10 + 4], xmm0
							movss xmm0, dword [rdi + 160]
							mulss xmm0, dword [rsi + TriSetup.inv_w + 8]
							movss dword [r10 + 8], xmm0
						end
					end
					i += 1
				end

				// Compute per-triangle polygon depth bias const + slope * max(|dz/dx|, |dz/dy|)
				t0 = mem64[st + PassDrawState.pipe]
				a0 := tri
				a1:32 = mem32[t0 + CpuPipeRec.depth_bias_const]
				a2:32 = mem32[t0 + CpuPipeRec.depth_bias_slope]
				invoke _tri_zbias
				mem32[tri + TriSetup.zbias] = r0:32

				// Store differential sz[1..2] = sz[1..2] - sz[0] and inv_w[1..2] = inv_w[1..2] - inv_w[0]
				t0 := tri
				if_arch aarch64
					ldr s0, [x9, TriSetup.sz + 0]
					ldr s1, [x9, TriSetup.sz + 4]
					ldr s2, [x9, TriSetup.sz + 8]
					fsub s1, s1, s0
					fsub s2, s2, s0
					str s1, [x9, TriSetup.sz + 4]
					str s2, [x9, TriSetup.sz + 8]
					ldr s0, [x9, TriSetup.inv_w + 0]
					ldr s1, [x9, TriSetup.inv_w + 4]
					ldr s2, [x9, TriSetup.inv_w + 8]
					fsub s1, s1, s0
					fsub s2, s2, s0
					str s1, [x9, TriSetup.inv_w + 4]
					str s2, [x9, TriSetup.inv_w + 8]
				else
					movss xmm0, dword [r10 + TriSetup.sz + 0]
					movss xmm1, dword [r10 + TriSetup.sz + 4]
					movss xmm2, dword [r10 + TriSetup.sz + 8]
					subss xmm1, xmm0
					subss xmm2, xmm0
					movss dword [r10 + TriSetup.sz + 4], xmm1
					movss dword [r10 + TriSetup.sz + 8], xmm2
					movss xmm0, dword [r10 + TriSetup.inv_w + 0]
					movss xmm1, dword [r10 + TriSetup.inv_w + 4]
					movss xmm2, dword [r10 + TriSetup.inv_w + 8]
					subss xmm1, xmm0
					subss xmm2, xmm0
					movss dword [r10 + TriSetup.inv_w + 4], xmm1
					movss dword [r10 + TriSetup.inv_w + 8], xmm2
				end

				r0 = 1
				goto .ret_ok

				.done:
				r0 = 0
				.ret_ok:
			end
			ret
		end

	// _clip_and_setup_tri(cdev: arg0, st: arg1, verts3_ptr: arg2, out_buf: arg3) -> ret0 (0..3 TriSetups written)
	// Pure & thread-safe! Canonical 2-stage Sutherland-Hodgman near (cz >= 0) + far (cz <= cw) clipper.
	align 64, nop
	_clip_and_setup_tri:
		do
			let cdev @ abi.s0, st @ abi.s1, vptr @ abi.s2, out_n @ abi.s3, e @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_buf: u64, emitted: u32, n_near: u32, n_far: u32, n_wok: u32, na: u32, nb: u32, in0: u32, in1: u32, poly_a: u32[80], poly_b: u32[100], tri_tmp: u32[60]), align 16
				cdev := a0
				st := a1
				vptr := a2
				mem64[stack + frame.out_buf] = a3
				t0:32 = 0
				mem32[stack + frame.emitted] = t0:32
				mem32[stack + frame.n_near] = t0:32
				mem32[stack + frame.n_far] = t0:32
				mem32[stack + frame.n_wok] = t0:32

				// Reject any triangle with NaN or Inf clip coords (cx, cy, cz, cw) + classify near/far/w!
				out_n = 0 // full_in count (cz >= 0 && cz <= cw && cw > 1e-5)
				e = 0
				while e <u 3 do
					t0 := e
					movi @a3, 80
					t0 *= a3
					t0 += vptr
					// IEEE-754 NaN/Inf guard: exponent 0xFF ((bits & 0x7F800000) == 0x7F800000)
					movi @a3:32, 0x7F800000
					a0:32 = mem32[t0 + 0]
					a0:32 &= a3:32
					if a0:32 == a3:32 then
						goto .done
					end
					a0:32 = mem32[t0 + 4]
					a0:32 &= a3:32
					if a0:32 == a3:32 then
						goto .done
					end
					a0:32 = mem32[t0 + 8]
					a0:32 &= a3:32
					if a0:32 == a3:32 then
						goto .done
					end
					a0:32 = mem32[t0 + 12]
					a0:32 &= a3:32
					if a0:32 == a3:32 then
						goto .done
					end
					// Classify flags in t1: bit0 = (cz >= 0), bit1 = (cz <= cw), bit2 = (cw > 1e-5)
					if_arch aarch64
						ldr s0, [x9, 8]          // cz
						ldr s1, [x9, 12]         // cw
						mov w10, 0
						fcmp s0, #0.0
						b.lt .ca_c1
						orr w10, w10, 1
						.ca_c1:
						fcmp s0, s1
						b.gt .ca_c2
						orr w10, w10, 2
						.ca_c2:
						movi w11, 0x3727C5AC     // 1e-5f
						fmov s2, w11
						fcmp s1, s2
						b.le .ca_c3
						orr w10, w10, 4
						.ca_c3:
					else
						movss xmm0, dword [r10 + 8]
						movss xmm1, dword [r10 + 12]
						xorps xmm2, xmm2
						xor r11d, r11d
						ucomiss xmm0, xmm2
						jb .cx_c1
						or r11d, 1
						.cx_c1:
						ucomiss xmm0, xmm1
						ja .cx_c2
						or r11d, 2
						.cx_c2:
						movi eax, 0x3727C5AC
						movd xmm2, eax
						ucomiss xmm1, xmm2
						jbe .cx_c3
						or r11d, 4
						.cx_c3:
					end
					a0:32 = t1:32
					a0:32 &= 1
					a1:32 = mem32[stack + frame.n_near]
					a1:32 += a0:32
					mem32[stack + frame.n_near] = a1:32
					a0:32 = t1:32
					a0:32 >>= 1
					a0:32 &= 1
					a1:32 = mem32[stack + frame.n_far]
					a1:32 += a0:32
					mem32[stack + frame.n_far] = a1:32
					a0:32 = t1:32
					a0:32 >>= 2
					a0:32 &= 1
					a1:32 = mem32[stack + frame.n_wok]
					a1:32 += a0:32
					mem32[stack + frame.n_wok] = a1:32
					if t1:32 == 7 then
						out_n:32 += 1
					end
					e += 1
				end

				// Fast-path: all 3 verts satisfy cz >= 0 && cz <= cw && cw > 1e-5
				if out_n:32 == 3 then
					// Safe clip-space frustum trivial-reject (all 3 vertices already proven finite & cw > 1e-5 > 0!)
					// Outcode bits: 1=(cx < -cw), 2=(cx > cw), 4=(cy < -cw), 8=(cy > cw); reject if (oc0 & oc1 & oc2) != 0.
					t0 := vptr
					if_arch aarch64
						mov w10, 0xF
						mov x11, 0
						.fr_a64_lp:
						add x12, x9, x11
						ldr s0, [x12, 0]       // cx
						ldr s1, [x12, 4]       // cy
						ldr s2, [x12, 12]      // cw > 0
						fneg s3, s2            // -cw
						mov w13, 0
						fcmp s0, s3
						b.ge .fr_a1
						orr w13, w13, 1
						.fr_a1:
						fcmp s0, s2
						b.le .fr_a2
						orr w13, w13, 2
						.fr_a2:
						fcmp s1, s3
						b.ge .fr_a3
						orr w13, w13, 4
						.fr_a3:
						fcmp s1, s2
						b.le .fr_a4
						orr w13, w13, 8
						.fr_a4:
						and w10, w10, w13
						cbz w10, .fr_a64_in
						add x11, x11, 80
						cmp x11, 240
						b.lt .fr_a64_lp
						b .done
						.fr_a64_in:
					else
						mov ecx, 0xF
						xor r11, r11
						.fr_x64_lp:
						movss xmm0, dword [r10 + r11 + 0]  // cx
						movss xmm1, dword [r10 + r11 + 4]  // cy
						movss xmm2, dword [r10 + r11 + 12] // cw > 0
						xorps xmm3, xmm3
						subss xmm3, xmm2                   // -cw
						xor eax, eax
						ucomiss xmm0, xmm3
						jae .fr_x1
						or eax, 1
						.fr_x1:
						ucomiss xmm0, xmm2
						jbe .fr_x2
						or eax, 2
						.fr_x2:
						ucomiss xmm1, xmm3
						jae .fr_x3
						or eax, 4
						.fr_x3:
						ucomiss xmm1, xmm2
						jbe .fr_x4
						or eax, 8
						.fr_x4:
						and ecx, eax
						jz .fr_x64_in
						add r11, 80
						cmp r11, 240
						jl .fr_x64_lp
						jmp .done
						.fr_x64_in:
					end
					a0 := cdev
					a1 := st
					a2 := vptr
					a3 = mem64[stack + frame.out_buf]
					invoke _setup_tri_to
					mem32[stack + frame.emitted] = r0:32
					goto .done
				end

				// Trivial reject if all 3 verts fail near, all 3 fail far, or all 3 have cw <= 1e-5
				t0:32 = mem32[stack + frame.n_near]
				if t0:32 == 0 then
					goto .done
				end
				t0:32 = mem32[stack + frame.n_far]
				if t0:32 == 0 then
					goto .done
				end
				t0:32 = mem32[stack + frame.n_wok]
				if t0:32 == 0 then
					goto .done
				end

				// ---- Stage 0: Sutherland-Hodgman near plane (d = cz >= 0) -> poly_a[0..na-1] ----
				out_n = 0
				e = 0
				while e <u 3 do
					t0 := e
					movi @a3, 80
					t0 *= a3
					t0 += vptr // V0
					a0:32 = e:32
					a0:32 += 1
					if a0:32 == 3 then
						a0:32 = 0
					end
					t1 := a0
					movi @a3, 80
					t1 *= a3
					t1 += vptr // V1
					// Evaluate in0 = (V0.cz >= 0), in1 = (V1.cz >= 0) -> a0 (in0), a1 (in1)
					if_arch aarch64
						ldr s0, [x9, 8]
						ldr s1, [x10, 8]
						fcmp s0, #0.0
						cset w0, ge
						fcmp s1, #0.0
						cset w1, ge
					else
						xorps xmm2, xmm2
						xor eax, eax
						movss xmm0, dword [r10 + 8]
						ucomiss xmm0, xmm2
						setae al
						mov @a0:32, eax
						xor eax, eax
						movss xmm1, dword [r11 + 8]
						ucomiss xmm1, xmm2
						setae al
						mov @a1:32, eax
					end
					mem32[stack + frame.in0] = a0:32
					mem32[stack + frame.in1] = a1:32
					if a0:32 ~= 0 then
						if out_n:32 <u 4 then
							a2 := out_n
							movi @a0, 80
							a2 *= a0
							addr_stack @a3, frame.poly_a
							a2 += a3
							a3 = 0
							while a3 <u 20 do
								r0:32 = mem32[t0 + a3 * 4]
								mem32[a2 + a3 * 4] = r0:32
								a3 += 1
							end
							out_n:32 += 1
						end
					end
					a0:32 = mem32[stack + frame.in0]
					a1:32 = mem32[stack + frame.in1]
					if a0:32 ~= a1:32 then
						if out_n:32 <u 4 then
							// Canonical orientation: always V_in (t0) -> V_out (t1)!
							if a0:32 == 0 then
								a2 := t0
								t0 := t1
								t1 := a2
							end
							a3 := out_n
							movi @a1, 80
							a3 *= a1
							addr_stack @a2, frame.poly_a
							a2 += a3
							if_arch aarch64
								// x9 = V_in, x10 = V_out, x2 = dst
								ldr s0, [x9, 8]        // d_in = cz_in >= 0
								ldr s1, [x10, 8]       // d_out = cz_out < 0
								fsub s2, s0, s1        // denom > 0
								fdiv s0, s0, s2        // t = d_in / (d_in - d_out)
								fmov s4, wzr
								fmaxnm s0, s0, s4
								movi w11, 0x3F800000
								fmov s5, w11
								fminnm s0, s0, s5      // t = clamp(t, 0.0, 1.0)
								mov x11, 0
								.c0a_lerp:
								ldr s1, [x9, x11]
								ldr s2, [x10, x11]
								fsub s2, s2, s1
								fmul s2, s0, s2
								fadd s1, s1, s2        // unfused V_in + t * (V_out - V_in)
								str s1, [x2, x11]
								add x11, x11, 4
								cmp x11, 80
								b.lo .c0a_lerp
								str wzr, [x2, 8]       // exact boundary snap: cz = 0.0f
							else
								// r10 = V_in, r11 = V_out, a2 (r8/rdx) = dst; xmm0..xmm5 only!
								movss xmm0, dword [r10 + 8]
								movss xmm1, dword [r11 + 8]
								movaps xmm2, xmm0
								subss xmm2, xmm1
								divss xmm0, xmm2
								xorps xmm4, xmm4
								maxss xmm0, xmm4
								movi eax, 0x3F800000
								movd xmm5, eax
								minss xmm0, xmm5       // t = clamp(t, 0.0, 1.0)
								xor rax, rax
								.c0x_lerp:
								movss xmm1, dword [r10 + rax]
								movss xmm2, dword [r11 + rax]
								subss xmm2, xmm1
								mulss xmm2, xmm0
								addss xmm1, xmm2
								if_abi win64
									movss dword [r8 + rax], xmm1
								else
									movss dword [rdx + rax], xmm1
								end
								add rax, 4
								cmp rax, 80
								jb .c0x_lerp
								if_abi win64
									mov dword [r8 + 8], 0
								else
									mov dword [rdx + 8], 0
								end
							end
							out_n:32 += 1
						end
					end
					e += 1
				end

				if out_n:32 <u 3 then
					goto .done
				end
				mem32[stack + frame.na] = out_n:32

				// ---- Stage 1: Sutherland-Hodgman far plane (d = cw - cz >= 0) -> poly_b[0..nb-1] ----
				out_n = 0
				e = 0
				.c1_lp:
				a0:32 = mem32[stack + frame.na]
				if e:32 >=u a0:32 then
					goto .c1_done
				end
				t0 := e
				movi @a3, 80
				t0 *= a3
				addr_stack @a2, frame.poly_a
				t0 += a2 // V0
				a1:32 = e:32
				a1:32 += 1
				if a1:32 == a0:32 then
					a1:32 = 0
				end
				t1 := a1
				movi @a3, 80
				t1 *= a3
				t1 += a2 // V1
				// Evaluate in0 = (V0.cw - V0.cz >= 0), in1 = (V1.cw - V1.cz >= 0) -> a0 (in0), a1 (in1)
				if_arch aarch64
					ldr s0, [x9, 12]
					ldr s2, [x9, 8]
					fsub s0, s0, s2
					fcmp s0, #0.0
					cset w0, ge
					ldr s1, [x10, 12]
					ldr s2, [x10, 8]
					fsub s1, s1, s2
					fcmp s1, #0.0
					cset w1, ge
				else
					xorps xmm2, xmm2
					xor eax, eax
					movss xmm0, dword [r10 + 12]
					subss xmm0, dword [r10 + 8]
					ucomiss xmm0, xmm2
					setae al
					mov @a0:32, eax
					xor eax, eax
					movss xmm1, dword [r11 + 12]
					subss xmm1, dword [r11 + 8]
					ucomiss xmm1, xmm2
					setae al
					mov @a1:32, eax
				end
				mem32[stack + frame.in0] = a0:32
				mem32[stack + frame.in1] = a1:32
				if a0:32 ~= 0 then
					if out_n:32 <u 5 then
						a2 := out_n
						movi @a0, 80
						a2 *= a0
						addr_stack @a3, frame.poly_b
						a2 += a3
						a3 = 0
						while a3 <u 20 do
							r0:32 = mem32[t0 + a3 * 4]
							mem32[a2 + a3 * 4] = r0:32
							a3 += 1
						end
						out_n:32 += 1
					end
				end
				a0:32 = mem32[stack + frame.in0]
				a1:32 = mem32[stack + frame.in1]
				if a0:32 ~= a1:32 then
					if out_n:32 <u 5 then
						// Canonical orientation: always V_in (t0) -> V_out (t1)!
						if a0:32 == 0 then
							a2 := t0
							t0 := t1
							t1 := a2
						end
						a3 := out_n
						movi @a1, 80
						a3 *= a1
						addr_stack @a2, frame.poly_b
						a2 += a3
						if_arch aarch64
							ldr s0, [x9, 12]
							ldr s3, [x9, 8]
							fsub s0, s0, s3        // d_in = cw_in - cz_in >= 0
							ldr s1, [x10, 12]
							ldr s3, [x10, 8]
							fsub s1, s1, s3        // d_out = cw_out - cz_out < 0
							fsub s2, s0, s1
							fdiv s0, s0, s2
							fmov s4, wzr
							fmaxnm s0, s0, s4
							movi w11, 0x3F800000
							fmov s5, w11
							fminnm s0, s0, s5
							mov x11, 0
							.c1a_lerp:
							ldr s1, [x9, x11]
							ldr s2, [x10, x11]
							fsub s2, s2, s1
							fmul s2, s0, s2
							fadd s1, s1, s2        // unfused V_in + t * (V_out - V_in)
							str s1, [x2, x11]
							add x11, x11, 4
							cmp x11, 80
							b.lo .c1a_lerp
							ldr w11, [x2, 12]
							str w11, [x2, 8]       // exact boundary snap: cz = cw
						else
							movss xmm0, dword [r10 + 12]
							subss xmm0, dword [r10 + 8]
							movss xmm1, dword [r11 + 12]
							subss xmm1, dword [r11 + 8]
							movaps xmm2, xmm0
							subss xmm2, xmm1
							divss xmm0, xmm2
							xorps xmm4, xmm4
							maxss xmm0, xmm4
							movi eax, 0x3F800000
							movd xmm5, eax
							minss xmm0, xmm5
							xor rax, rax
							.c1x_lerp:
							movss xmm1, dword [r10 + rax]
							movss xmm2, dword [r11 + rax]
							subss xmm2, xmm1
							mulss xmm2, xmm0
							addss xmm1, xmm2
							if_abi win64
								movss dword [r8 + rax], xmm1
							else
								movss dword [rdx + rax], xmm1
							end
							add rax, 4
							cmp rax, 80
							jb .c1x_lerp
							if_abi win64
								mov eax, dword [r8 + 12]
								mov dword [r8 + 8], eax
							else
								mov eax, dword [rdx + 12]
								mov dword [rdx + 8], eax
							end
						end
						out_n:32 += 1
					end
				end
				e += 1
				goto .c1_lp

				.c1_done:
				if out_n:32 <u 3 then
					goto .done
				end
				if out_n:32 >u 5 then
					out_n:32 = 5 // 2-plane clip of a triangle produces at most a 5-gon (3 fan triangles)
				end
				mem32[stack + frame.nb] = out_n:32

				// Fan triangulate poly_b[0], poly_b[e], poly_b[e+1] for e = 1 .. nb - 2 (up to 3 TriSetups!)
				e = 1
				.fan_lp:
				t0:32 = mem32[stack + frame.nb]
				t0:32 -= 1
				if e:32 >=u t0:32 then
					goto .done
				end
				// Copy poly_b[0] -> tri_tmp[0]
				addr_stack @a0, frame.poly_b
				addr_stack @a1, frame.tri_tmp
				t0 = 0
				while t0 <u 20 do
					t1:32 = mem32[a0 + t0 * 4]
					mem32[a1 + t0 * 4] = t1:32
					t0 += 1
				end
				// Copy poly_b[e] -> tri_tmp[1] and poly_b[e+1] -> tri_tmp[2] (160 contiguous bytes = 40 u32s!)
				t0 := e
				movi @t1, 80
				t0 *= t1
				a0 += t0
				a1 += 80
				t0 = 0
				while t0 <u 40 do
					t1:32 = mem32[a0 + t0 * 4]
					mem32[a1 + t0 * 4] = t1:32
					t0 += 1
				end
				a0 := cdev
				a1 := st
				addr_stack @a2, frame.tri_tmp
				a3 = mem64[stack + frame.out_buf]
				t0:32 = mem32[stack + frame.emitted]
				movi @t1, TriSetup.SIZE
				t1 *= t0
				a3 += t1
				invoke _setup_tri_to
				t0:32 = mem32[stack + frame.emitted]
				t0:32 += r0:32
				mem32[stack + frame.emitted] = t0:32
				e += 1
				goto .fan_lp

				.done:
				r0:32 = mem32[stack + frame.emitted]
			end
			ret
		end

	// _shade_pixel(cdev: arg0, pipe: arg1, px_py_z: arg2 = *const u32[3], varyings: arg3 = *const u32[16])
	// Shades a single screen pixel (for Topology.POINTS and Topology.LINES) with full scissor, depth, discard, blend & MRT!
	align 4
	_shade_pixel:
		do
			let cdev @ abi.s0, pipe @ abi.s1, vary @ abi.s2, mrt @ abi.s3, px @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wctx: cabi.CpuWaveCtx, py: i32, pz: u32, ww_bytes: u32, rgba: u32[4]), align 16
				cdev := a0
				pipe := a1
				vary := a3
				px = smem32[a2 + 0]
				t0:32 = mem32[a2 + 4]
				mem32[stack + frame.py] = t0:32
				t0:32 = mem32[a2 + 8]
				mem32[stack + frame.pz] = t0:32

				// Scissor & render-target bounds check (64-bit bounds before clamping sc_x/sc_y to 0!)
				t0 = smem32[cdev + CpuDev.cmd + CpuCmdState.sc_x]
				t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.sc_w]
				t1 += t0
				if t0 <s 0 then
					t0 = 0
				end
				a0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_w]
				if t1 >s a0 then
					t1 = a0
				end
				if px <s t0 then
					goto .done
				end
				if px >=s t1 then
					goto .done
				end

				a1 = smem32[stack + frame.py]
				t0 = smem32[cdev + CpuDev.cmd + CpuCmdState.sc_y]
				t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.sc_h]
				t1 += t0
				if t0 <s 0 then
					t0 = 0
				end
				a0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_h]
				if t1 >s a0 then
					t1 = a0
				end
				if a1 <s t0 then
					goto .done
				end
				if a1 >=s t1 then
					goto .done
				end

				// Early depth test
				t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
				if t0 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
					a2:32 = mem32[stack + frame.py]
					t1 *= a2
					t0 += t1
					a2:32 = mem32[t0 + px * 4] // z_cur
					a1:32 = mem32[stack + frame.pz]
					a0:32 = mem32[pipe + CpuPipeRec.depth_cmp]
					invoke _depth_test_f32
					if r0:32 == 0 then
						goto .done
					end
				end

				// Setup 1-lane FS CpuWaveCtx
				addr_stack @a0, frame.wctx
				a1 = cabi.CpuWaveCtx.SIZE
				invoke core._zero
				t0 = mem64[cdev + CpuDev.lds_mem]
				if t0 == 0 then
					goto .done
				end
				movi @a0, WORKER_LDS_BYTES
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs] = t0
				movi @a0, WorkerWaveScratch.bary
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.bary_vals] = t0
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.fs_unifs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.uniforms] = t0
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.tex_descs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.tex_descs] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.helpers] = cdev
				t0:32 = shir.SH_STAGE_FRAGMENT
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.stage] = t0:32
				t0:32 = mem32[pipe + CpuPipeRec.fs + CpuExecProg.wave_width]
				if t0:32 == 0 then
					t0:32 = 4
				end
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.wave_width] = t0:32
				t0:32 <<= 2
				mem32[stack + frame.ww_bytes] = t0:32

				// Replicate varyings[0..15] across lanes 0..3 so ddx/ddy = 0
				a0 = 0
				a1 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.bary_vals]
				a2:32 = mem32[stack + frame.ww_bytes]
				while a0 <u 16 do
					t0:32 = mem32[vary + a0 * 4]
					mem32[a1 + 0] = t0:32
					mem32[a1 + 4] = t0:32
					mem32[a1 + 8] = t0:32
					mem32[a1 + 12] = t0:32
					a1 += a2
					a0 += 1
				end

				t0 = 1
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.exec_mask] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask] = t0
				a0 := pipe
				a0 += CpuPipeRec.fs
				addr_stack @a1, frame.wctx
				invoke _exec_prog_wave

				t0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask]
				t0 &= 1
				if t0 == 0 then
					goto .done
				end

				// Write depth if enabled
				t1:32 = mem32[pipe + CpuPipeRec.depth_write]
				if t1:32 ~= 0 then
					t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.depth_ptr]
					if t0 ~= 0 then
						t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_pitch]
						a2:32 = mem32[stack + frame.py]
						t1 *= a2
						t0 += t1
						a1:32 = mem32[stack + frame.pz]
						mem32[t0 + px * 4] = a1:32
					end
				end

				// Write active MRTs 0..color_count-1
				mrt = 0
				.sp_mrt:
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_count]
				if mrt:32 >=u t0:32 then
					goto .done
				end
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.color_ptr
				a0 = mem64[t0 + mrt * 8]
				if a0 == 0 then
					mrt += 1
					goto .sp_mrt
				end
				a0:32 = mem32[stack + frame.ww_bytes]
				t0 := mrt
				t0 <<= 2
				t0 *= a0
				t1 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs]
				t1 += t0
				a2:32 = mem32[t1]
				mem32[stack + frame.rgba + 0] = a2:32
				t1 += a0
				a2:32 = mem32[t1]
				mem32[stack + frame.rgba + 4] = a2:32
				t1 += a0
				a2:32 = mem32[t1]
				mem32[stack + frame.rgba + 8] = a2:32
				t1 += a0
				a2:32 = mem32[t1]
				mem32[stack + frame.rgba + 12] = a2:32

				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.color_fmt
				a0:32 = mem32[t0 + mrt * 4]
				invoke core.format_info
				if r0 ~= 0 then
					r0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				end
				if r0 == 0 then
					r0 = 4
				end
				a1 := px
				a1 *= r0
				a2:32 = mem32[stack + frame.py]
				t1 := cdev
				t1 += CpuDev.cmd + CpuCmdState.color_pitch
				t0:32 = mem32[t1 + mrt * 4]
				t0 *= a2
				t1 := cdev
				t1 += CpuDev.cmd + CpuCmdState.color_ptr
				a0 = mem64[t1 + mrt * 8]
				a0 += t0
				a0 += a1
				t1 := cdev
				t1 += CpuDev.cmd + CpuCmdState.color_fmt
				a1:32 = mem32[t1 + mrt * 4]
				a2:32 = mem32[pipe + CpuPipeRec.blend]
				addr_stack @a3, frame.rgba
				invoke _write_pixel_mrt
				mrt += 1
				goto .sp_mrt

				.done:
			end
			ret
		end

	// _raster_point(cdev: arg0, pipe: arg1, v0_ptr: arg2)
	// 1-pixel point rasterization for Topology.POINTS.
	align 4
	_raster_point:
		do
			let cdev @ abi.s0, pipe @ abi.s1, vptr @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(vpf: u32[4], ppz: u32[3], ok: u32), align 16
				cdev := a0
				pipe := a1
				vptr := a2
				// NaN/Inf guard on clip_pos[0..3]
				movi @a3:32, 0x7F800000
				t0:32 = mem32[vptr + 0]
				t0:32 &= a3:32
				if t0:32 == a3:32 then
					goto .done
				end
				t0:32 = mem32[vptr + 4]
				t0:32 &= a3:32
				if t0:32 == a3:32 then
					goto .done
				end
				t0:32 = mem32[vptr + 8]
				t0:32 &= a3:32
				if t0:32 == a3:32 then
					goto .done
				end
				t0:32 = mem32[vptr + 12]
				t0:32 &= a3:32
				if t0:32 == a3:32 then
					goto .done
				end

				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_x]
				mem32[stack + frame.vpf + 0] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_y]
				mem32[stack + frame.vpf + 4] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_w]
				mem32[stack + frame.vpf + 8] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_h]
				mem32[stack + frame.vpf + 12] = t0:32

				t0:32 = 0
				mem32[stack + frame.ok] = t0:32
				t0 := vptr
				if_arch aarch64
					ldr s0, [x9, 0]
					ldr s1, [x9, 4]
					ldr s2, [x9, 8]
					ldr s3, [x9, 12]
					fcmp s2, #0.0
					b.lt .rp_a_out
					fcmp s2, s3
					b.gt .rp_a_out
					movi w10, 0x3727C5AC
					fmov s4, w10
					fcmp s3, s4
					b.le .rp_a_out
					movi w10, 0x3F800000
					fmov s4, w10
					fdiv s3, s4, s3
					fmul s0, s0, s3
					fmul s1, s1, s3
					fmul s2, s2, s3
					movi w10, 0x3F000000
					fmov s4, w10
					fmul s0, s0, s4
					fadd s0, s0, s4
					fmul s1, s1, s4
					fsub s1, s4, s1
					ldr w10, [sp, frame.vpf + 8]
					ucvtf s5, w10
					ldr w10, [sp, frame.vpf + 0]
					ucvtf s6, w10
					fmul s0, s0, s5
					fadd s0, s0, s6
					ldr w10, [sp, frame.vpf + 12]
					ucvtf s5, w10
					ldr w10, [sp, frame.vpf + 4]
					ucvtf s6, w10
					fmul s1, s1, s5
					fadd s1, s1, s6
					frintm s0, s0
					fcvtzs w10, s0
					str w10, [sp, frame.ppz + 0]
					frintm s1, s1
					fcvtzs w10, s1
					str w10, [sp, frame.ppz + 4]
					str s2, [sp, frame.ppz + 8]
					mov w10, 1
					str w10, [sp, frame.ok]
					.rp_a_out:
				else
					movss xmm0, dword [r10 + 0]
					movss xmm1, dword [r10 + 4]
					movss xmm2, dword [r10 + 8]
					movss xmm3, dword [r10 + 12]
					xorps xmm4, xmm4
					ucomiss xmm2, xmm4
					jb .rp_x_out
					ucomiss xmm2, xmm3
					ja .rp_x_out
					movi eax, 0x3727C5AC
					movd xmm4, eax
					ucomiss xmm3, xmm4
					jbe .rp_x_out
					movi eax, 0x3F800000
					movd xmm4, eax
					divss xmm4, xmm3
					mulss xmm0, xmm4
					mulss xmm1, xmm4
					mulss xmm2, xmm4
					movi eax, 0x3F000000
					movd xmm5, eax
					mulss xmm0, xmm5
					addss xmm0, xmm5
					mulss xmm1, xmm5
					movaps xmm3, xmm5
					subss xmm3, xmm1
					mov eax, dword [rsp + frame.vpf + 8]
					cvtsi2ss xmm1, eax
					mulss xmm0, xmm1
					mov eax, dword [rsp + frame.vpf + 0]
					cvtsi2ss xmm1, eax
					addss xmm0, xmm1
					mov eax, dword [rsp + frame.vpf + 12]
					cvtsi2ss xmm1, eax
					mulss xmm3, xmm1
					mov eax, dword [rsp + frame.vpf + 4]
					cvtsi2ss xmm1, eax
					addss xmm3, xmm1
					cvttss2si eax, xmm0
					cvtsi2ss xmm1, eax
					ucomiss xmm1, xmm0
					jbe .rp_xfx
					sub eax, 1
					.rp_xfx:
					mov dword [rsp + frame.ppz + 0], eax
					cvttss2si eax, xmm3
					cvtsi2ss xmm1, eax
					ucomiss xmm1, xmm3
					jbe .rp_xfy
					sub eax, 1
					.rp_xfy:
					mov dword [rsp + frame.ppz + 4], eax
					movss dword [rsp + frame.ppz + 8], xmm2
					mov dword [rsp + frame.ok], 1
					.rp_x_out:
				end
				t0:32 = mem32[stack + frame.ok]
				if t0:32 ~= 0 then
					a0 := cdev
					a1 := pipe
					addr_stack @a2, frame.ppz
					a3 := vptr
					a3 += 16
					invoke _shade_pixel
				end
				.done:
			end
			ret
		end

	// _raster_line(cdev: arg0, pipe: arg1, v01_ptr: arg2)
	// Near-plane clipped DDA line rasterization with linear attribute interpolation for Topology.LINES.
	align 4
	_raster_line:
		do
			let cdev @ abi.s0, pipe @ abi.s1, cur @ abi.s2, steps @ abi.s3, k @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vpf: u32[4], v0: u32[20], v1: u32[20], sc0: u32[3], sc1: u32[3], ppz: u32[3], iv: u32[16], tf: u32, in0: u32, in1: u32), align 16
				cdev := a0
				pipe := a1
				// Copy v0 and v1 (160 bytes total = 2 * 80B) to stack + NaN/Inf check on clip_pos[0..3]
				k = 0
				while k <u 2 do
					t0 := k
					movi @t1, 80
					t0 *= t1
					t0 += a2
					movi @a3:32, 0x7F800000
					t1:32 = mem32[t0 + 0]
					t1:32 &= a3:32
					if t1:32 == a3:32 then
						goto .done
					end
					t1:32 = mem32[t0 + 4]
					t1:32 &= a3:32
					if t1:32 == a3:32 then
						goto .done
					end
					t1:32 = mem32[t0 + 8]
					t1:32 &= a3:32
					if t1:32 == a3:32 then
						goto .done
					end
					t1:32 = mem32[t0 + 12]
					t1:32 &= a3:32
					if t1:32 == a3:32 then
						goto .done
					end
					k += 1
				end
				addr_stack @a0, frame.v0
				a1 := a2
				a2 = 160
				invoke core._copy

				// Near-plane classify v0 and v1 (cz >= 0 && cw > 1e-5)
				addr_stack @t0, frame.v0
				addr_stack @t1, frame.v1
				if_arch aarch64
					movi w11, 0x3727C5AC
					fmov s2, w11
					ldr s0, [x9, 8]
					ldr s1, [x9, 12]
					mov w11, 0
					fcmp s0, #0.0
					b.lt .rl_a0
					fcmp s1, s2
					b.le .rl_a0
					mov w11, 1
					.rl_a0:
					str w11, [sp, frame.in0]
					ldr s0, [x10, 8]
					ldr s1, [x10, 12]
					mov w11, 0
					fcmp s0, #0.0
					b.lt .rl_a1
					fcmp s1, s2
					b.le .rl_a1
					mov w11, 1
					.rl_a1:
					str w11, [sp, frame.in1]
				else
					xorps xmm2, xmm2
					movi eax, 0x3727C5AC
					movd xmm3, eax
					xor eax, eax
					movss xmm0, dword [r10 + 8]
					movss xmm1, dword [r10 + 12]
					ucomiss xmm0, xmm2
					jb .rl_x0
					ucomiss xmm1, xmm3
					jbe .rl_x0
					mov eax, 1
					.rl_x0:
					mov dword [rsp + frame.in0], eax
					xor eax, eax
					movss xmm0, dword [r11 + 8]
					movss xmm1, dword [r11 + 12]
					ucomiss xmm0, xmm2
					jb .rl_x1
					ucomiss xmm1, xmm3
					jbe .rl_x1
					mov eax, 1
					.rl_x1:
					mov dword [rsp + frame.in1], eax
				end

				t0:32 = mem32[stack + frame.in0]
				t1:32 = mem32[stack + frame.in1]
				a0:32 = t0:32
				a0:32 |= t1:32
				if a0:32 == 0 then
					goto .done
				end
				if t0:32 ~= t1:32 then
					// Clip outside endpoint against z = 0
					if t0:32 == 0 then
						addr_stack @a2, frame.v0
					else
						addr_stack @a2, frame.v1
					end
					addr_stack @t0, frame.v0
					addr_stack @t1, frame.v1
					if_arch aarch64
						ldr s0, [x9, 8]
						ldr s1, [x10, 8]
						fsub s2, s0, s1
						fdiv s0, s0, s2
						mov x11, 0
						.rl_ac:
						ldr s1, [x9, x11]
						ldr s2, [x10, x11]
						fsub s2, s2, s1
						fmul s2, s0, s2 // unfused V_in + t*(V_out-V_in)
						fadd s1, s1, s2
						str s1, [x2, x11]
						add x11, x11, 4
						cmp x11, 80
						b.lo .rl_ac
					else
						movss xmm0, dword [r10 + 8]
						movss xmm1, dword [r11 + 8]
						movaps xmm2, xmm0
						subss xmm2, xmm1
						divss xmm0, xmm2
						xor rax, rax
						.rl_xc:
						movss xmm1, dword [r10 + rax]
						movss xmm2, dword [r11 + rax]
						subss xmm2, xmm1
						mulss xmm2, xmm0
						addss xmm1, xmm2
						if_abi win64
							movss dword [r8 + rax], xmm1
						else
							movss dword [rdx + rax], xmm1
						end
						add rax, 4
						cmp rax, 80
						jb .rl_xc
					end
				end

				// Load viewport & transform both endpoints to screen space (sc0, sc1)
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_x]
				mem32[stack + frame.vpf + 0] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_y]
				mem32[stack + frame.vpf + 4] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_w]
				mem32[stack + frame.vpf + 8] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.vp_h]
				mem32[stack + frame.vpf + 12] = t0:32

				k = 0
				while k <u 2 do
					if k == 0 then
						addr_stack @t0, frame.v0
						addr_stack @t1, frame.sc0
					else
						addr_stack @t0, frame.v1
						addr_stack @t1, frame.sc1
					end
					if_arch aarch64
						ldr s0, [x9, 0]
						ldr s1, [x9, 4]
						ldr s2, [x9, 8]
						ldr s3, [x9, 12]
						movi w11, 0x3F800000
						fmov s4, w11
						fdiv s3, s4, s3
						fmul s0, s0, s3
						fmul s1, s1, s3
						fmul s2, s2, s3
						movi w11, 0x3F000000
						fmov s4, w11
						fmul s0, s0, s4 // unfused ndc*0.5 + 0.5 matching x86 SSE2
						fadd s0, s0, s4
						fmul s1, s1, s4
						fsub s1, s4, s1
						ldr w11, [sp, frame.vpf + 8]
						ucvtf s5, w11
						ldr w11, [sp, frame.vpf + 0]
						ucvtf s6, w11
						fmul s0, s0, s5
						fadd s0, s0, s6
						ldr w11, [sp, frame.vpf + 12]
						ucvtf s5, w11
						ldr w11, [sp, frame.vpf + 4]
						ucvtf s6, w11
						fmul s1, s1, s5
						fadd s1, s1, s6
						str s0, [x10, 0]
						str s1, [x10, 4]
						str s2, [x10, 8]
					else
						movss xmm0, dword [r10 + 0]
						movss xmm1, dword [r10 + 4]
						movss xmm2, dword [r10 + 8]
						movss xmm3, dword [r10 + 12]
						movi eax, 0x3F800000
						movd xmm4, eax
						divss xmm4, xmm3
						mulss xmm0, xmm4
						mulss xmm1, xmm4
						mulss xmm2, xmm4
						movi eax, 0x3F000000
						movd xmm5, eax
						mulss xmm0, xmm5
						addss xmm0, xmm5
						mulss xmm1, xmm5
						movaps xmm3, xmm5
						subss xmm3, xmm1
						mov eax, dword [rsp + frame.vpf + 8]
						cvtsi2ss xmm1, eax
						mulss xmm0, xmm1
						mov eax, dword [rsp + frame.vpf + 0]
						cvtsi2ss xmm1, eax
						addss xmm0, xmm1
						mov eax, dword [rsp + frame.vpf + 12]
						cvtsi2ss xmm1, eax
						mulss xmm3, xmm1
						mov eax, dword [rsp + frame.vpf + 4]
						cvtsi2ss xmm1, eax
						addss xmm3, xmm1
						movss dword [r11 + 0], xmm0
						movss dword [r11 + 4], xmm3
						movss dword [r11 + 8], xmm2
					end
					k += 1
				end

				// steps = ceil(max(|sx1 - sx0|, |sy1 - sy0|)), clamped to 32768
				if_arch aarch64
					ldr s0, [sp, frame.sc1 + 0]
					ldr s1, [sp, frame.sc0 + 0]
					fsub s0, s0, s1
					fabs s0, s0
					ldr s1, [sp, frame.sc1 + 4]
					ldr s2, [sp, frame.sc0 + 4]
					fsub s1, s1, s2
					fabs s1, s1
					fmaxnm s0, s0, s1
					frintp s0, s0
					fcvtzu w9, s0
				else
					movss xmm0, dword [rsp + frame.sc1 + 0]
					subss xmm0, dword [rsp + frame.sc0 + 0]
					movss xmm1, dword [rsp + frame.sc1 + 4]
					subss xmm1, dword [rsp + frame.sc0 + 4]
					movi eax, 0x7FFFFFFF
					movd xmm2, eax
					andps xmm0, xmm2
					andps xmm1, xmm2
					maxss xmm0, xmm1
					movi eax, 0x3F7FFFFF
					movd xmm2, eax
					addss xmm0, xmm2
					cvttss2si r10d, xmm0
				end
				steps:32 = t0:32
				movi @t0:32, 32768
				if steps:32 >u t0:32 then
					steps:32 = t0:32
				end

				// DDA loop: cur = 0 .. steps inclusive
				cur = 0
				.dda_lp:
				if cur:32 >u steps:32 then
					goto .done
				end
				t0:32 = cur:32
				t1:32 = steps:32
				if_arch aarch64
					cbz w10, .rl_az
					ucvtf s0, w9
					ucvtf s1, w10
					fdiv s0, s0, s1
					b .rl_at
					.rl_az:
					fmov s0, wzr
					.rl_at:
					str s0, [sp, frame.tf]
					// px = floor(sx0 + (sx1 - sx0) * t)
					ldr s1, [sp, frame.sc0 + 0]
					ldr s2, [sp, frame.sc1 + 0]
					fsub s2, s2, s1
					fmul s2, s0, s2
					fadd s1, s1, s2
					frintm s1, s1
					fcvtzs w9, s1
					str w9, [sp, frame.ppz + 0]
					// py = floor(sy0 + (sy1 - sy0) * t)
					ldr s1, [sp, frame.sc0 + 4]
					ldr s2, [sp, frame.sc1 + 4]
					fsub s2, s2, s1
					fmul s2, s0, s2
					fadd s1, s1, s2
					frintm s1, s1
					fcvtzs w9, s1
					str w9, [sp, frame.ppz + 4]
					// pz = sz0 + (sz1 - sz0) * t
					ldr s1, [sp, frame.sc0 + 8]
					ldr s2, [sp, frame.sc1 + 8]
					fsub s2, s2, s1
					fmul s2, s0, s2
					fadd s1, s1, s2
					str s1, [sp, frame.ppz + 8]
				else
					test r11d, r11d
					jz .rl_xz
					cvtsi2ss xmm0, r10d
					cvtsi2ss xmm1, r11d
					divss xmm0, xmm1
					jmp .rl_xt
					.rl_xz:
					xorps xmm0, xmm0
					.rl_xt:
					movss dword [rsp + frame.tf], xmm0
					movss xmm1, dword [rsp + frame.sc0 + 0]
					movss xmm2, dword [rsp + frame.sc1 + 0]
					subss xmm2, xmm1
					mulss xmm2, xmm0
					addss xmm1, xmm2
					cvttss2si eax, xmm1
					cvtsi2ss xmm2, eax
					ucomiss xmm2, xmm1
					jbe .rl_xfx
					sub eax, 1
					.rl_xfx:
					mov dword [rsp + frame.ppz + 0], eax
					movss xmm1, dword [rsp + frame.sc0 + 4]
					movss xmm2, dword [rsp + frame.sc1 + 4]
					subss xmm2, xmm1
					mulss xmm2, xmm0
					addss xmm1, xmm2
					cvttss2si eax, xmm1
					cvtsi2ss xmm2, eax
					ucomiss xmm2, xmm1
					jbe .rl_xfy
					sub eax, 1
					.rl_xfy:
					mov dword [rsp + frame.ppz + 4], eax
					movss xmm1, dword [rsp + frame.sc0 + 8]
					movss xmm2, dword [rsp + frame.sc1 + 8]
					subss xmm2, xmm1
					mulss xmm2, xmm0
					addss xmm1, xmm2
					movss dword [rsp + frame.ppz + 8], xmm1
				end

				// Linearly interpolate 16 varyings
				addr_stack @t0, frame.v0
				t0 += 16
				addr_stack @t1, frame.v1
				t1 += 16
				addr_stack @a2, frame.iv
				if_arch aarch64
					ldr s0, [sp, frame.tf]
					mov x11, 0
					.rl_av:
					ldr s1, [x9, x11]
					ldr s2, [x10, x11]
					fsub s2, s2, s1
					fmul s2, s0, s2
					fadd s1, s1, s2
					str s1, [x2, x11]
					add x11, x11, 4
					cmp x11, 64
					b.lo .rl_av
				else
					movss xmm0, dword [rsp + frame.tf]
					xor rax, rax
					.rl_xv:
					movss xmm1, dword [r10 + rax]
					movss xmm2, dword [r11 + rax]
					subss xmm2, xmm1
					mulss xmm2, xmm0
					addss xmm1, xmm2
					if_abi win64
						movss dword [r8 + rax], xmm1
					else
						movss dword [rdx + rax], xmm1
					end
					add rax, 4
					cmp rax, 64
					jb .rl_xv
				end

				a0 := cdev
				a1 := pipe
				addr_stack @a2, frame.ppz
				addr_stack @a3, frame.iv
				invoke _shade_pixel
				cur:32 += 1
				goto .dda_lp

				.done:
			end
			ret
		end

	// _bind_draw_textures(cdev: arg0, tex_table_va: arg1, binding_count: arg2)
	// Supports BOTH direct bt.Texture.gpu_va (single texture bound to slot 0)
	// AND a pointer/GPU-VA to cabi.CpuTexDesc[16] (up to 16 texture slots)!
	align 4
	_bind_draw_textures:
		do
			let cdev @ abi.s0, tva @ abi.s1, i @ abi.s2, dst @ abi.s3, remaining @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, count @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(requested: u32), align 16
				cdev := a0
				tva := a1
				if count:32 >u 16 then
					r0 = bt.Status.UNSUPPORTED
					goto .failed
				end
				mem32[stack + frame.requested] = count:32
				if tva == 0 then
					goto .done
				end
				dst := cdev
				dst += CpuDev.cmd + CpuCmdState.tex_descs

				// 1. Check if tva matches an active CpuTexRec.gpu_va directly
				i = 0
				.bdt_lp:
				t0:32 = mem32[cdev + CpuDev.texs_cap]
				if i >=u t0 then
					goto .bdt_tbl
				end
				movi @t0, CpuTexRec.SIZE
				t0 *= i
				a0 = mem64[cdev + CpuDev.texs_ptr]
				a0 += t0
				t0:32 = mem32[a0 + CpuTexRec.gen]
				if t0:32 ~= 0 then
					t1 = mem64[a0 + CpuTexRec.gpu_va]
					if t1 == tva then
						if count:32 >u 1 then
							r0 = bt.Status.INVALID
							goto .failed
						end
						t0 = mem64[a0 + CpuTexRec.cpu_va]
						mem64[dst + cabi.CpuTexDesc.data_ptr] = t0
						t0:32 = mem32[a0 + CpuTexRec.width]
						mem32[dst + cabi.CpuTexDesc.width] = t0:32
						t0:32 = mem32[a0 + CpuTexRec.height]
						mem32[dst + cabi.CpuTexDesc.height] = t0:32
						t0:32 = mem32[a0 + CpuTexRec.pitch]
						mem32[dst + cabi.CpuTexDesc.stride] = t0:32
						a1 := a0
						a0:32 = mem32[a0 + CpuTexRec.format]
						invoke textures.cpu_format
						if r0 <s 0 then
							goto .failed
						end
						mem32[dst + cabi.CpuTexDesc.fmt] = r0:32
						a0 := a1
						t0:32 = mem32[a0 + CpuTexRec.wrap]
						t1:32 = t0:32
						t1:32 >>= 16
						if t1:32 == 0 then
							t1:32 = 1
						end
						mem32[dst + cabi.CpuTexDesc.mip_levels] = t1:32
						t0:32 &= 1
						if t0:32 == bt.Wrap.CLAMP then
							t1:32 = cabi.CPU_TEX_WRAP_CLAMP
						else
							t1:32 = cabi.CPU_TEX_WRAP_REPEAT
						end
						t0:32 = mem32[a0 + CpuTexRec.filter]
						a1:32 = t0:32
						a1:32 &= 1
						if a1:32 == bt.Filter.NEAREST then
							t1:32 |= cabi.CPU_TEX_FILTER_NEAREST
						end
						t0:32 &= 0x1fc
						t1:32 |= t0:32
						mem32[dst + cabi.CpuTexDesc.flags] = t1:32
						t0:32 = mem32[a0 + CpuTexRec.depth]
						mem32[dst + cabi.CpuTexDesc.depth] = t0:32
						t0:32 = mem32[a0 + CpuTexRec.slice_pitch]
						mem32[dst + cabi.CpuTexDesc.slice_pitch] = t0:32
						i = 1
						goto .bound
					end
				end
				i += 1
				goto .bdt_lp

				.bdt_tbl:
				// 2. Otherwise treat tva as pointer/GPU-VA to CpuTexDesc[16] table
				a0 := cdev
				a1 := tva
				invoke _va_to_host
				if r0 == 0 then
					goto .done
				end
				tva := r0
				remaining := r1
				if remaining <u cabi.CpuTexDesc.SIZE then
					r0 = bt.Status.OVERFLOW
					goto .failed
				end
				// Raw descriptors use a zero terminator. Core tables carry an exact span.
				t0 = mem64[tva + cabi.CpuTexDesc._rsv1]
				t1:32 = mem32[stack + frame.requested]
				if t1 ~= 0 then
					if t0 ~= 0 then
						if t1 >u t0 then
							r0 = bt.Status.OVERFLOW
							goto .failed
						end
					end
					t0 := t1
				end
				if t0 ~= 0 then
					if t0 >u 16 then
						t0 = 16
					end
					movi @t1, cabi.CpuTexDesc.SIZE
					t0 *= t1
					if t0 >u remaining then
						r0 = bt.Status.OVERFLOW
						goto .failed
					end
					remaining := t0
				end
				i = 0
				while i <u 16 do
					if remaining <u cabi.CpuTexDesc.SIZE then
						break
					end
					remaining -= cabi.CpuTexDesc.SIZE
					movi @t0, cabi.CpuTexDesc.SIZE
					t0 *= i
					a0 := tva
					a0 += t0
					a1 = mem64[a0 + cabi.CpuTexDesc.data_ptr]
					if a1 == 0 then
						break
					end
					a0 := cdev
					invoke _va_to_host
					movi @t0, cabi.CpuTexDesc.SIZE
					t0 *= i
					t1 := dst
					t1 += t0
					mem64[t1 + cabi.CpuTexDesc.data_ptr] = r0
					a0 := tva
					a0 += t0
					t0:32 = mem32[a0 + cabi.CpuTexDesc.width]
					mem32[t1 + cabi.CpuTexDesc.width] = t0:32
					t0:32 = mem32[a0 + cabi.CpuTexDesc.height]
					mem32[t1 + cabi.CpuTexDesc.height] = t0:32
					t0:32 = mem32[a0 + cabi.CpuTexDesc.stride]
					mem32[t1 + cabi.CpuTexDesc.stride] = t0:32
					t0:32 = mem32[a0 + cabi.CpuTexDesc.fmt]
					mem32[t1 + cabi.CpuTexDesc.fmt] = t0:32
					t0:32 = mem32[a0 + cabi.CpuTexDesc.flags]
					mem32[t1 + cabi.CpuTexDesc.flags] = t0:32
					t0:32 = mem32[a0 + cabi.CpuTexDesc.mip_levels]
					mem32[t1 + cabi.CpuTexDesc.mip_levels] = t0:32
					t0:32 = mem32[a0 + cabi.CpuTexDesc.depth]
					mem32[t1 + cabi.CpuTexDesc.depth] = t0:32
					t0:32 = mem32[a0 + cabi.CpuTexDesc.slice_pitch]
					mem32[t1 + cabi.CpuTexDesc.slice_pitch] = t0:32
					i += 1
				end

				.bound:
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.bound_tex_count]
				mem32[cdev + CpuDev.cmd + CpuCmdState.bound_tex_count] = i:32
				if i <u t0 then
					t0 -= i
					movi @t1, cabi.CpuTexDesc.SIZE
					i *= t1
					t0 *= t1
					a0 := dst
					a0 += i
					a1 := t0
					invoke core._zero
				end
				.done:
				r0 = bt.Status.OK
				.failed:
			end
			ret
		end

	// _bind_table_textures(cdev: arg0, tbl: arg1)
	// Copies up to min(16, tbl.active_count, tex_region_slots) 48B CpuTexDescs from a validated
	// BindingTable into CpuCmdState.tex_descs and zeroes all retired slots >= bound_count.
	align 4
	_bind_table_textures:
		do
			let cdev @ abi.s0, tbl @ abi.s1, i @ abi.s2, dst @ abi.s3, n @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cdev := a0
				tbl := a1
				t0 = mem64[tbl + bt.BindingTable.byte_size]
				t1:32 = mem32[tbl + bt.BindingTable.tex_region_off]
				n = 0
				if t1 <u t0 then
					t0 -= t1
					while n <u 16 do
						if t0 <u cabi.CpuTexDesc.SIZE then
							break
						end
						t0 -= cabi.CpuTexDesc.SIZE
						n += 1
					end
				end
				t0:32 = mem32[tbl + bt.BindingTable.flags]
				t0:32 &= bt.BTABLE_FLG_SUBVIEW
				if t0:32 ~= 0 then
					t0:32 = mem32[tbl + bt.BindingTable.active_count]
					if t0 <u n then
						n := t0
					end
				end
				dst := cdev
				dst += CpuDev.cmd + CpuCmdState.tex_descs
				i = 0
				while i <u n do
					movi @t0, cabi.CpuTexDesc.SIZE
					t0 *= i
					a0 = mem64[tbl + bt.BindingTable.cpu_va]
					t1:32 = mem32[tbl + bt.BindingTable.tex_region_off]
					a0 += t1
					a0 += t0
					a1 = mem64[a0 + cabi.CpuTexDesc.data_ptr]
					if a1 == 0 then
						a0 := dst
						a0 += t0
						a1 = cabi.CpuTexDesc.SIZE
						invoke core._zero
					else
						a0 := cdev
						invoke _va_to_host
						movi @t0, cabi.CpuTexDesc.SIZE
						t0 *= i
						t1 := dst
						t1 += t0
						mem64[t1 + cabi.CpuTexDesc.data_ptr] = r0
						a0 = mem64[tbl + bt.BindingTable.cpu_va]
						a1:32 = mem32[tbl + bt.BindingTable.tex_region_off]
						a0 += a1
						a0 += t0
						t0:32 = mem32[a0 + cabi.CpuTexDesc.width]
						mem32[t1 + cabi.CpuTexDesc.width] = t0:32
						t0:32 = mem32[a0 + cabi.CpuTexDesc.height]
						mem32[t1 + cabi.CpuTexDesc.height] = t0:32
						t0:32 = mem32[a0 + cabi.CpuTexDesc.stride]
						mem32[t1 + cabi.CpuTexDesc.stride] = t0:32
						t0:32 = mem32[a0 + cabi.CpuTexDesc.fmt]
						mem32[t1 + cabi.CpuTexDesc.fmt] = t0:32
						t0:32 = mem32[a0 + cabi.CpuTexDesc.flags]
						mem32[t1 + cabi.CpuTexDesc.flags] = t0:32
						t0:32 = mem32[a0 + cabi.CpuTexDesc.mip_levels]
						mem32[t1 + cabi.CpuTexDesc.mip_levels] = t0:32
						t0:32 = mem32[a0 + cabi.CpuTexDesc.depth]
						mem32[t1 + cabi.CpuTexDesc.depth] = t0:32
						t0:32 = mem32[a0 + cabi.CpuTexDesc.slice_pitch]
						mem32[t1 + cabi.CpuTexDesc.slice_pitch] = t0:32
						t0 = 0
						mem64[t1 + cabi.CpuTexDesc._rsv1] = t0
					end
					i += 1
				end
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.bound_tex_count]
				mem32[cdev + CpuDev.cmd + CpuCmdState.bound_tex_count] = n:32
				if n <u t0 then
					t0 -= n
					movi @t1, cabi.CpuTexDesc.SIZE
					i := n
					i *= t1
					t0 *= t1
					a0 := dst
					a0 += i
					a1 := t0
					invoke core._zero
				end
				t0 = mem64[tbl + bt.BindingTable.cpu_va]
				t1:32 = mem32[tbl + bt.BindingTable.tex_region_off]
				t0 += t1
				mem64[cdev + CpuDev.cmd + CpuCmdState.bound_tex_va] = t0
			end
			ret
		end

	// ---- Compute Dispatch & DMA Copy ----

	// _udivmod_u32(n: arg0, d: arg1) -> (q: ret0, rem: ret1)
	align 4
	_udivmod_u32:
		do
			let n @ abi.arg0, d @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
			if d:32 == 0 then
				r0:32 = 0
				r1:32 = 0
				ret
			end
			if_arch aarch64
				udiv w9, w0, w1
				msub w1, w9, w1, w0
				mov w0, w9
			else
				if_abi win64
					mov eax, ecx
					mov r10d, edx
					xor edx, edx
					div r10d
				else
					mov eax, edi
					mov r10d, esi
					xor edx, edx
					div r10d
				end
			end
			ret
		end

	// _compute_wg_task(wg_linear: arg0, worker_id: arg1, job_ptr: arg2)
	align 4
	_compute_wg_task:
		do
			let job @ abi.s0, cdev @ abi.s1, pipe @ abi.s2, lid @ abi.s3, total_inv @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wctx: cabi.CpuWaveCtx, wid: u32, wgx: u32, wgy: u32, wgz: u32, lx: u32, ly: u32, lz: u32, ww: u32, lane: u32, em: u64), align 16
				mem32[stack + frame.wid] = a1:32
				job := a2
				cdev = mem64[job + ComputeJob.cdev]
				pipe = mem64[job + ComputeJob.pipe]
				// Decompose linear wg index -> (wgx, wgy, wgz)
				t0:32 = mem32[job + ComputeJob.gx]
				if t0:32 == 0 then
					t0:32 = 1
				end
				t1:32 = mem32[job + ComputeJob.gy]
				if t1:32 == 0 then
					t1:32 = 1
				end
				// wgx = idx % gx, rem = idx / gx; wgy = rem % gy, wgz = rem / gy
				a1:32 = t0:32
				invoke _udivmod_u32
				mem32[stack + frame.wgx] = r1:32
				a0:32 = r0:32
				a1:32 = mem32[job + ComputeJob.gy]
				if a1:32 == 0 then
					a1:32 = 1
				end
				invoke _udivmod_u32
				mem32[stack + frame.wgy] = r1:32
				mem32[stack + frame.wgz] = r0:32

				t0:32 = mem32[pipe + CpuPipeRec.vs + CpuExecProg.local_x]
				mem32[stack + frame.lx] = t0:32
				t1:32 = mem32[pipe + CpuPipeRec.vs + CpuExecProg.local_y]
				mem32[stack + frame.ly] = t1:32
				a0:32 = mem32[pipe + CpuPipeRec.vs + CpuExecProg.local_z]
				mem32[stack + frame.lz] = a0:32
				total_inv:32 = t0:32
				total_inv:32 *= t1:32
				total_inv:32 *= a0:32
				t0:32 = mem32[pipe + CpuPipeRec.vs + CpuExecProg.wave_width]
				mem32[stack + frame.ww] = t0:32

				// Setup CpuWaveCtx
				addr_stack @a0, frame.wctx
				a1 = cabi.CpuWaveCtx.SIZE
				invoke core._zero
				t0 = mem64[cdev + CpuDev.lds_mem]
				if t0 == 0 then
					goto .done
				end
				t1:32 = mem32[stack + frame.wid]
				a0:32 = mem32[cdev + CpuDev.num_threads]
				if t1:32 >=u a0:32 then
					t1:32 = 0
				end
				movi @a0, WORKER_SCRATCH_BYTES
				t1 *= a0
				t0 += t1
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.shared_ptr] = t0
				movi @a0, WORKER_LDS_BYTES
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.shared_size] = a0
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs] = t0
				movi @a0, WorkerWaveScratch.sysv
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals] = t0
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.vs_unifs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.uniforms] = t0
				t0 := job
				t0 += ComputeJob.buf_ptrs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.buf_ptrs] = t0
				t0 := job
				t0 += ComputeJob.buf_sizes
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.buf_sizes] = t0
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.tex_descs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.tex_descs] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.helpers] = cdev
				t0:32 = shir.SH_STAGE_COMPUTE
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.stage] = t0:32
				t0:32 = mem32[stack + frame.ww]
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.wave_width] = t0:32

				// Hoist sysv_ptr (in job/s0) and ww_bytes (in cdev/s1) across the entire workgroup
				job = mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals]
				cdev := t0
				cdev <<= 2
				// Pre-fill constant workgroup_id (sys 3..5) across all ww lanes once per workgroup
				a1:32 = mem32[stack + frame.wgx]
				a2:32 = mem32[stack + frame.wgy]
				a3:32 = mem32[stack + frame.wgz]
				a0 := job
				a0 += cdev // sys 1
				a0 += cdev // sys 2
				a0 += cdev // sys 3: wg_id.x
				t0 = 0
				while t0 <u cdev do
					t1 := a0
					t1 += t0
					mem32[t1] = a1:32
					t1 += cdev
					mem32[t1] = a2:32
					t1 += cdev
					mem32[t1] = a3:32
					t0 += 4
				end
				// Precompute global_id base offsets (wg * local_size) once per workgroup
				t0:32 = mem32[stack + frame.lx]
				a1:32 *= t0:32
				mem32[stack + frame.wgx] = a1:32
				t0:32 = mem32[stack + frame.ly]
				a2:32 *= t0:32
				mem32[stack + frame.wgy] = a2:32
				t0:32 = mem32[stack + frame.lz]
				a3:32 *= t0:32
				mem32[stack + frame.wgz] = a3:32

				// Walk invocations in chunks of wave_width (4 or 8)
				lid = 0
				.wave_lp:
				if lid:32 >=u total_inv:32 then
					goto .done
				end
				a0 = 0 // exec_mask
				t0:32 = 0
				mem32[stack + frame.lane] = t0:32
				.fill_lane:
				a1:32 = mem32[stack + frame.lane]
				a2:32 = cdev:32
				a2:32 >>= 2
				if a1:32 >=u a2:32 then
					goto .run_wave
				end
				t0:32 = lid:32
				t0:32 += a1:32
				if t0:32 <u total_inv:32 then
					// Set bit lane in exec_mask
					t1 = 1
					a2:32 = a1:32
					while a2:32 >u 0 do
						t1 <<= 1
						a2:32 -= 1
					end
					a0 |= t1
					// Decompose linear local idx t0 -> (loc_x, loc_y, loc_z) & populate dynamic compute sysvals (0..2, 6..8)
					mem64[stack + frame.em] = a0
					a1:32 = mem32[stack + frame.lx]
					a0:32 = t0:32
					invoke _udivmod_u32
					// r1 = loc_x, r0 = t0 / lx
					t0:32 = r1:32 // loc_x (read r1 BEFORE touching a1!)
					a1:32 = mem32[stack + frame.lane]
					t1 := job
					mem32[t1 + a1 * 4] = t0:32 // sys 0: local_id.x
					a2 := cdev
					a2 <<= 2
					a2 += cdev
					a2 += cdev // 6 * ww_bytes
					t1 += a2 // sys 6: global_id.x = gbase_x + loc_x
					a3:32 = mem32[stack + frame.wgx]
					a3:32 += t0:32
					mem32[t1 + a1 * 4] = a3:32
					// Now decompose r0 (= t0 / lx) by ly -> r1 = loc_y, r0 = loc_z
					a0:32 = r0:32
					a1:32 = mem32[stack + frame.ly]
					invoke _udivmod_u32
					// r1 = loc_y, r0 = loc_z (save into t0 & a3 BEFORE touching a1/a0!)
					t0:32 = r1:32 // loc_y
					a3:32 = r0:32 // loc_z
					a1:32 = mem32[stack + frame.lane]
					t1 := job
					t1 += cdev // sys 1: local_id.y
					mem32[t1 + a1 * 4] = t0:32
					t1 += cdev // sys 2: local_id.z
					mem32[t1 + a1 * 4] = a3:32
					a2 := cdev
					a2 <<= 2
					a2 += cdev // 5 * ww_bytes
					t1 += a2 // sys 7: global_id.y = gbase_y + loc_y
					a0:32 = mem32[stack + frame.wgy]
					a0:32 += t0:32
					mem32[t1 + a1 * 4] = a0:32
					t1 += cdev // sys 8: global_id.z = gbase_z + loc_z
					a0:32 = mem32[stack + frame.wgz]
					a0:32 += a3:32
					mem32[t1 + a1 * 4] = a0:32
					a0 = mem64[stack + frame.em]
				end
				a1:32 += 1
				mem32[stack + frame.lane] = a1:32
				goto .fill_lane

				.run_wave:
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.exec_mask] = a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask] = a0
				a0 := pipe
				a0 += CpuPipeRec.vs
				addr_stack @a1, frame.wctx
				invoke _exec_prog_wave

				t0:32 = cdev:32
				t0:32 >>= 2
				lid:32 += t0:32
				goto .wave_lp

				.done:
			end
			ret
		end

	align 4
	dispatch:
		do
			let cdev @ abi.s0, desc @ abi.s1, pipe @ abi.s2, i @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(job: ComputeJob, cmd: u64), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[a1 + bt.Dispatch.flags]
				t0:32 &= bt.DISPATCH_BIND_ONLY
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				mem64[stack + frame.cmd] = a0
				t0 = mem64[a0 + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[t0 + bt.Device.lost]
				if t1:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[t0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				desc := a1
				a0 := cdev
				invoke _cpu_ensure_pool
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				// Check VAPOR injected draw/dispatch fault
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t0:32 &= FAULT_DRAW
				if t0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					r0 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.TIMEOUT
					end
					goto .done
				end
				// Resolve pipeline with strict generational handle check
				t0 = mem64[desc + bt.Dispatch.pipeline]
				if t0 == 0 then
					t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.bound_pipe]
				end
				t1:32 = t0:32
				a2 := t0
				a2 >>= 32 // handle.gen
				if a2:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0:32 = mem32[cdev + CpuDev.pipes_cap]
				if t1:32 >=u a0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @a0, CpuPipeRec.SIZE
				a0 *= t1
				pipe = mem64[cdev + CpuDev.pipes_ptr]
				pipe += a0
				t0:32 = mem32[pipe + CpuPipeRec.gen]
				if t0:32 ~= a2:32 then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Optional inline push constants or unif_va
				t0 = mem64[desc + bt.Dispatch.push_ptr]
				t1:32 = mem32[desc + bt.Dispatch.push_bytes]
				if t0 ~= 0 then
					if t1:32 ~= 0 then
						a0 = mem64[stack + frame.cmd]
						a1 = bt.Stage.COMPUTE
						a2 := t0
						a3:32 = t1:32
						invoke constants
					end
				else
					t0 = mem64[desc + bt.Dispatch.unif_va]
					if t0 ~= 0 then
						a0 = mem64[stack + frame.cmd]
						a1 = bt.Stage.COMPUTE
						a2 := t0
						a3 = 256
						invoke constants
					end
				end

				// Translate storage buffers (from validated BindingTable or direct buf_va[0..3])
				mem64[stack + frame.job + ComputeJob.cdev] = cdev
				mem64[stack + frame.job + ComputeJob.pipe] = pipe
				t1 = mem64[desc + bt.Dispatch.bindings]
				if t1 ~= 0 then
					a0 = mem64[stack + frame.cmd]
					a0 = mem64[a0 + bt.Cmd.dev]
					a1 := t1
					a2 = 0
					a3 = 0
					invoke core.validate_table_for_use
					if r0 ~= bt.Status.OK then
						goto .done
					end
					a2 = mem64[desc + bt.Dispatch.bindings]
					a3:32 = mem32[a2 + bt.BindingTable.tex_region_off]
					t0:32 = mem32[a2 + bt.BindingTable.buf_region_off]
					a3:32 -= t0:32
					a3:32 >>= 5
					if a3:32 >u 8 then
						a3 = 8
					end
					i = 0
					while i <u 8 do
						if i <u a3 then
							t0 = mem64[a2 + bt.BindingTable.cpu_va]
							t1:32 = mem32[a2 + bt.BindingTable.buf_region_off]
							t0 += t1
							t1 := i
							t1 <<= 5
							t0 += t1
							a0 = mem64[t0 + 8]
							a1 = mem64[t0 + 16]
							if i == 0 then
								t1 = mem64[a2 + bt.BindingTable.dynamic_offset]
								if t1 ~= 0 then
									if t1 >=u a1 then
										r0 = bt.Status.OVERFLOW
										goto .done
									end
									a0 += t1
									a1 -= t1
								end
							end
						else
							a0 = 0
							a1 = 0
						end
						addr_stack @t0, frame.job
						t0 += ComputeJob.buf_ptrs
						mem64[t0 + i * 8] = a0
						addr_stack @t0, frame.job
						t0 += ComputeJob.buf_sizes
						mem64[t0 + i * 8] = a1
						i += 1
					end
					t0 = mem64[a2 + bt.BindingTable.dynamic_offset]
					if t0 ~= 0 then
						if a3 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
					end
					t0:32 = mem32[a2 + bt.BindingTable.tex_count]
					t1:32 = mem32[a2 + bt.BindingTable.img_count]
					t0:32 |= t1:32
					if t0:32 ~= 0 then
						a0 := cdev
						a1 := a2
						invoke _bind_table_textures
					else
						a0 := cdev
						a0 += CpuDev.cmd + CpuCmdState.tex_descs
						movi @a1, 16 * cabi.CpuTexDesc.SIZE
						invoke core._zero
					end
				else
					i = 0
					while i <u 4 do
						t0 := desc
						t0 += bt.Dispatch.buf_va
						a1 = mem64[t0 + i * 8]
						a0 := cdev
						invoke _va_to_host
						addr_stack @t0, frame.job
						t0 += ComputeJob.buf_ptrs
						mem64[t0 + i * 8] = r0
						addr_stack @t0, frame.job
						t0 += ComputeJob.buf_sizes
						mem64[t0 + i * 8] = r1
						i += 1
					end
					t1 = 0
					while i <u 8 do
						addr_stack @t0, frame.job
						t0 += ComputeJob.buf_ptrs
						mem64[t0 + i * 8] = t1
						addr_stack @t0, frame.job
						t0 += ComputeJob.buf_sizes
						mem64[t0 + i * 8] = t1
						i += 1
					end
				end

				t0:32 = mem32[desc + bt.Dispatch.gx]
				if t0:32 == 0 then
					t0:32 = 1
				end
				mem32[stack + frame.job + ComputeJob.gx] = t0:32
				t1:32 = mem32[desc + bt.Dispatch.gy]
				if t1:32 == 0 then
					t1:32 = 1
				end
				mem32[stack + frame.job + ComputeJob.gy] = t1:32
				a1:32 = mem32[desc + bt.Dispatch.gz]
				if a1:32 == 0 then
					a1:32 = 1
				end
				mem32[stack + frame.job + ComputeJob.gz] = a1:32
				a1:32 *= t0:32
				a1:32 *= t1:32 // total workgroups

				t0 = mem64[cdev + CpuDev.lds_mem]
				if t0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				a0 := cdev
				a0 += CpuDev.wpool
				addr.near @a2, _compute_wg_task
				addr_stack @a3, frame.job
				invoke pool.parallel_for

				a0 = mem64[stack + frame.cmd]
				t0:32 = mem32[a0 + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_COMPUTE
				mem32[a0 + bt.Cmd.flags] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	dispatch_indirect:
		do
			let cmd @ abi.s0, address @ abi.s1, off @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(d: bt.Dispatch), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				address := a1
				off := a2
				addr_stack @a0, frame.d
				a1 = bt.Dispatch.SIZE
				invoke core._zero
				t0 = mem64[cmd + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 = mem64[t0 + bt.Device.state]
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a1 := address
				invoke _va_to_host_strict
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Indirect Dispatch reads 12 bytes (gx, gy, gz): offset must leave all 12 mapped.
				if r1 <u 12 then
					r0 = bt.Status.INVALID
					goto .done
				end
				r1 -= 12
				if off >u r1 then
					r0 = bt.Status.INVALID
					goto .done
				end
				r0 += off
				t0:32 = mem32[r0 + 0]
				mem32[stack + frame.d + bt.Dispatch.gx] = t0:32
				t0:32 = mem32[r0 + 4]
				mem32[stack + frame.d + bt.Dispatch.gy] = t0:32
				t0:32 = mem32[r0 + 8]
				mem32[stack + frame.d + bt.Dispatch.gz] = t0:32
				a0 := cmd
				addr_stack @a1, frame.d
				invoke dispatch
				.done:
			end
			ret
		end

	// ---- Graphics Draw & Indirect Draw ----

	// _geom_chunk_task(chunk_idx: arg0, worker_id: arg1, cdev: arg2)
	// Whole-pass multi-core geometry worker!
	// Looks up ChunkMeta[chunk_idx] -> PassDrawRec -> PassDrawState, shades `prim_count` triangles in full
	// 8-wide AVX2 / 4-wide SSE2+NEON waves, clips & writes TriSetups directly into bin.tris_ptr[out_slot ..],
	// stamps state_id on each, and writes surviving count to bin.chunk_cnts[chunk_idx]. ZERO compaction copy!
	align 64, nop
	_geom_chunk_task:
		do
			let cdev @ abi.s0, drec @ abi.s1, st @ abi.s2, pipe @ abi.s3, rem_v @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wctx: cabi.CpuWaveCtx, out_cur: u64, sys_pos_ptr: u64, sys_inst_ptr: u64, vreg4_ptr: u64, tri_v_ptr: u64, wid: u32, chunk_idx: u32, out_cnt: u32, lane: u32, ww: u32, ww_bytes: u32, cur_prim: u32, cur_corner: u32, pend_v: u32, wave_n: u32, v_ok: u32, rd_v: u32), align 16
				mem32[stack + frame.chunk_idx] = a0:32
				mem32[stack + frame.wid] = a1:32
				cdev := a2

				// Resolve ChunkMeta[chunk_idx]
				t0 := a0
				t0 <<= 4 // * ChunkMeta.SIZE (16)
				t1 = mem64[cdev + CpuDev.bin + CpuPassBin.chunks_ptr]
				t1 += t0
				a1:32 = mem32[t1 + ChunkMeta.draw_id]
				a2:32 = mem32[t1 + ChunkMeta.prim_start]
				a3:32 = mem32[t1 + ChunkMeta.prim_count]
				t0:32 = mem32[t1 + ChunkMeta.out_slot]
				if a3:32 == 0 then
					t0 = mem64[cdev + CpuDev.bin + CpuPassBin.chunk_cnts]
					t1:32 = 0
					mem32[t0 + a0 * 4] = t1:32
					goto .done
				end
				mem32[stack + frame.cur_prim] = a2:32
				rem_v := a3
				rem_v += a3
				rem_v += a3 // rem_v = prim_count * 3

				// Direct zero-copy output slice: bin.tris_ptr + out_slot * TriSetup.SIZE
				movi @a0, TriSetup.SIZE
				t0 *= a0
				t1 = mem64[cdev + CpuDev.bin + CpuPassBin.tris_ptr]
				t1 += t0
				mem64[stack + frame.out_cur] = t1

				// Resolve PassDrawRec[draw_id] and PassDrawState[drec.state_id]
				a1 <<= 6 // * PassDrawRec.SIZE (64)
				drec = mem64[cdev + CpuDev.bin + CpuPassBin.draws_ptr]
				drec += a1
				t0:32 = mem32[drec + PassDrawRec.state_id]
				movi @t1, PassDrawState.SIZE
				t1 *= t0
				st = mem64[cdev + CpuDev.bin + CpuPassBin.states_ptr]
				st += t1
				pipe = mem64[st + PassDrawState.pipe]

				t0:32 = 0
				mem32[stack + frame.out_cnt] = t0:32
				mem32[stack + frame.cur_corner] = t0:32
				mem32[stack + frame.pend_v] = t0:32
				mem32[stack + frame.v_ok] = t0:32

				// Setup VS CpuWaveCtx from snapshotted PassDrawState once per chunk!
				t0 = mem64[cdev + CpuDev.lds_mem]
				if t0 == 0 then
					t0 = mem64[cdev + CpuDev.bin + CpuPassBin.chunk_cnts]
					a0:32 = mem32[stack + frame.chunk_idx]
					t1:32 = 0
					mem32[t0 + a0 * 4] = t1:32
					goto .done
				end
				addr_stack @a0, frame.wctx
				a1 = cabi.CpuWaveCtx.SIZE
				invoke core._zero
				t0 = mem64[cdev + CpuDev.lds_mem]
				t1:32 = mem32[stack + frame.wid]
				a0:32 = mem32[cdev + CpuDev.num_threads]
				if t1:32 >=u a0:32 then
					t1:32 = 0
				end
				movi @a0, WORKER_SCRATCH_BYTES
				t1 *= a0
				t0 += t1
				movi @a0, WORKER_LDS_BYTES
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs] = t0
				a0 := t0
				movi @t1, WorkerWaveScratch.sysv
				a0 += t1
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals] = a0
				movi @t1, WorkerWaveScratch.tri_v
				t0 += t1
				mem64[stack + frame.tri_v_ptr] = t0
				t0 := st
				t0 += PassDrawState.vs_unifs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.uniforms] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.helpers] = cdev
				t0 := st
				t0 += PassDrawState.tex_descs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.tex_descs] = t0
				t0 := st
				t0 += PassDrawState.vs_buf_ptrs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.buf_ptrs] = t0
				t0 := st
				t0 += PassDrawState.vs_buf_sizes
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.buf_sizes] = t0
				t0:32 = shir.SH_STAGE_VERTEX
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.stage] = t0:32
				t0:32 = mem32[pipe + CpuPipeRec.vs + CpuExecProg.wave_width]
				if t0:32 == 0 then
					t0:32 = 4
				end
				if t0:32 >u 8 then
					t0:32 = 8
				end
				mem32[stack + frame.ww] = t0:32
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.wave_width] = t0:32
				t0:32 <<= 2
				mem32[stack + frame.ww_bytes] = t0:32
				t1 := t0
				t1 <<= 3
				t1 += t0 // * 9
				a0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals]
				a0 += t1
				mem64[stack + frame.sys_pos_ptr] = a0
				t1 := t0
				t1 <<= 4
				a0 := t0
				a0 <<= 2
				t1 += a0
				t1 += t0 // * 21
				a0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals]
				a0 += t1
				mem64[stack + frame.sys_inst_ptr] = a0
				t1 := t0
				t1 <<= 2 // * 4
				a0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs]
				a0 += t1
				mem64[stack + frame.vreg4_ptr] = a0

				.wave_lp:
				if rem_v:32 == 0 then
					t0 = mem64[cdev + CpuDev.bin + CpuPassBin.chunk_cnts]
					t1:32 = mem32[stack + frame.chunk_idx]
					a0:32 = mem32[stack + frame.out_cnt]
					mem32[t0 + t1 * 4] = a0:32
					goto .done
				end
				t1:32 = rem_v:32
				a0:32 = mem32[stack + frame.ww]
				if t1:32 >u a0:32 then
					t1:32 = a0:32
				end
				mem32[stack + frame.wave_n] = t1:32

				t0:32 = 0
				mem32[stack + frame.lane] = t0:32
				.vload_lp:
				a0:32 = mem32[stack + frame.lane]
				t1:32 = mem32[stack + frame.wave_n]
				if a0:32 >=u t1:32 then
					goto .run_vs
				end
				a1:32 = mem32[stack + frame.cur_corner]
				a2:32 = mem32[stack + frame.cur_prim]
				t0:32 = mem32[pipe + CpuPipeRec.topology]
				if t0:32 == bt.Topology.TRI_STRIP then
					t1:32 = a2:32
					t1:32 &= 1
					if t1:32 ~= 0 then
						if a1:32 <u 2 then
							a1:32 ^= 1
						end
					end
				end
				t0:32 = mem32[drec + PassDrawRec.pstep]
				a2:32 *= t0:32
				a1 += a2
				a2:32 = mem32[drec + PassDrawRec.first_vertex]
				a1 += a2
				t0 = mem64[drec + PassDrawRec.ib_host]
				if t0 ~= 0 then
					t1:32 = mem32[drec + PassDrawRec.idx_type]
					a2 = mem64[drec + PassDrawRec.ib_rem]
					if t1:32 == bt.IndexType.U16 then
						a3 := a1
						a3 <<= 1
						a3 += 2
						if a3 >u a2 then
							goto .lane_oob
						end
						a1:32 = mem16[t0 + a1 * 2]
					else
						a3 := a1
						a3 <<= 2
						a3 += 4
						if a3 >u a2 then
							goto .lane_oob
						end
						a1:32 = mem32[t0 + a1 * 4]
					end
					t1:32 = mem32[drec + PassDrawRec.vertex_offset]
					a1:32 += t1:32
				end
				t0 = mem64[drec + PassDrawRec.vb_host]
				if t0 ~= 0 then
					t1:32 = mem32[drec + PassDrawRec.stride]
					a2 := a1
					a2 *= t1
					a3 := a2
					a3 += t1
					a1 = mem64[drec + PassDrawRec.vb_rem]
					if a3 >u a1 then
						goto .lane_oob
					end
					t0 += a2
					a1:32 = mem32[stack + frame.ww_bytes]
					a3 = mem64[stack + frame.sys_pos_ptr]
					if t1:32 >=u 4 then
						a2:32 = mem32[t0 + 0]
					else
						a2:32 = 0
					end
					mem32[a3 + a0 * 4] = a2:32
					a3 += a1
					if t1:32 >=u 8 then
						a2:32 = mem32[t0 + 4]
					else
						a2:32 = 0
					end
					mem32[a3 + a0 * 4] = a2:32
					a3 += a1
					if t1:32 >=u 12 then
						a2:32 = mem32[t0 + 8]
					else
						a2:32 = 0
					end
					mem32[a3 + a0 * 4] = a2:32
					a3 += a1
					if t1:32 >=u 16 then
						a2:32 = mem32[t0 + 12]
					else
						movi @a2:32, 0x3F800000
					end
					mem32[a3 + a0 * 4] = a2:32
					if t1:32 >=u 32 then
						a3 += a1
						a2:32 = mem32[t0 + 16]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 20]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 24]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 28]
						mem32[a3 + a0 * 4] = a2:32
					end
					if t1:32 >=u 48 then
						a3 += a1
						a2:32 = mem32[t0 + 32]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 36]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 40]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 44]
						mem32[a3 + a0 * 4] = a2:32
					end
				end
				a1:32 = mem32[stack + frame.ww_bytes]
				a3 = mem64[stack + frame.sys_inst_ptr]
				a2:32 = mem32[drec + PassDrawRec.cur_inst]
				t1:32 = mem32[drec + PassDrawRec.first_instance]
				a2:32 += t1:32
				mem32[a3 + a0 * 4] = a2:32
				a3 += a1
				a2:32 = mem32[stack + frame.cur_prim]
				mem32[a3 + a0 * 4] = a2:32
				t0:32 = 1
				a2:32 = mem32[stack + frame.pend_v]
				a2:32 += a0:32
				while a2:32 >u 0 do
					t0:32 <<= 1
					a2:32 -= 1
				end
				t1:32 = mem32[stack + frame.v_ok]
				t1:32 |= t0:32
				mem32[stack + frame.v_ok] = t1:32
				goto .lane_next

				.lane_oob:
				a1:32 = mem32[stack + frame.ww_bytes]
				a3 = mem64[stack + frame.sys_pos_ptr]
				t0:32 = 0
				mem32[a3 + a0 * 4] = t0:32
				a3 += a1
				mem32[a3 + a0 * 4] = t0:32
				a3 += a1
				mem32[a3 + a0 * 4] = t0:32
				a3 += a1
				movi @t0:32, 0x3F800000
				mem32[a3 + a0 * 4] = t0:32

				.lane_next:
				a0:32 += 1
				mem32[stack + frame.lane] = a0:32
				t0:32 = mem32[stack + frame.cur_corner]
				t0:32 += 1
				if t0:32 >=u 3 then
					t0:32 = 0
					t1:32 = mem32[stack + frame.cur_prim]
					t1:32 += 1
					mem32[stack + frame.cur_prim] = t1:32
				end
				mem32[stack + frame.cur_corner] = t0:32
				goto .vload_lp

				.run_vs:
				t0 = 1
				t1:32 = mem32[stack + frame.wave_n]
				while t1:32 >u 0 do
					t0 <<= 1
					t1:32 -= 1
				end
				t0 -= 1
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.exec_mask] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask] = t0
				a0 := pipe
				a0 += CpuPipeRec.vs
				addr_stack @a1, frame.wctx
				invoke _exec_prog_wave

				a0 = 0
				t1:32 = mem32[stack + frame.wave_n]
				a3:32 = mem32[stack + frame.ww_bytes]
				.vpack_lp:
				if a0 >=u t1 then
					goto .vpack_dn
				end
				a1:32 = mem32[stack + frame.pend_v]
				a1 += a0
				movi @t0, 80
				a1 *= t0
				a2 = mem64[stack + frame.tri_v_ptr]
				a2 += a1
				t0 = mem64[stack + frame.vreg4_ptr]
				a1 := a0
				a1 <<= 2
				t0 += a1
				a1:32 = mem32[t0]
				mem32[a2 + 0] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 4] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 8] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 12] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 16] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 20] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 24] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 28] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 32] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 36] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 40] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 44] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 48] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 52] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 56] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 60] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 64] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 68] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 72] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 76] = a1:32
				a0 += 1
				goto .vpack_lp
				.vpack_dn:

				t0:32 = mem32[stack + frame.wave_n]
				rem_v:32 -= t0:32
				t1:32 = mem32[stack + frame.pend_v]
				t1:32 += t0:32
				mem32[stack + frame.pend_v] = t1:32

				t0:32 = 0
				mem32[stack + frame.rd_v] = t0:32
				.drain_lp:
				t0:32 = mem32[stack + frame.pend_v]
				if t0:32 <u 3 then
					goto .drain_shift
				end
				a1:32 = mem32[stack + frame.v_ok]
				a1:32 &= 7
				if a1:32 == 7 then
					a2:32 = mem32[stack + frame.rd_v]
					movi @a3, 80
					a2 *= a3
					a3 = mem64[stack + frame.tri_v_ptr]
					a2 += a3
					a0 := cdev
					a1 := st
					a3 = mem64[stack + frame.out_cur]
					invoke _clip_and_setup_tri
					if r0:32 ~= 0 then
						a2:32 = r0:32
						t0 = mem64[stack + frame.out_cur]
						t1:32 = mem32[drec + PassDrawRec.state_id]
						a0 = 0
						while a0:32 <u a2:32 do
							a1 := a0
							movi @a3, TriSetup.SIZE
							a1 *= a3
							a1 += t0
							mem32[a1 + TriSetup.state_id] = t1:32
							a0 += 1
						end
						t1 := a2
						movi @a3, TriSetup.SIZE
						t1 *= a3
						t0 += t1
						mem64[stack + frame.out_cur] = t0
						t1:32 = mem32[stack + frame.out_cnt]
						t1:32 += a2:32
						mem32[stack + frame.out_cnt] = t1:32
					end
				end
				t0:32 = mem32[stack + frame.rd_v]
				t0:32 += 3
				mem32[stack + frame.rd_v] = t0:32
				t0:32 = mem32[stack + frame.pend_v]
				t0:32 -= 3
				mem32[stack + frame.pend_v] = t0:32
				a0:32 = mem32[stack + frame.v_ok]
				a0:32 >>= 3
				mem32[stack + frame.v_ok] = a0:32
				goto .drain_lp

				.drain_shift:
				t0:32 = mem32[stack + frame.pend_v]
				if t0:32 >u 0 then
					a1:32 = mem32[stack + frame.rd_v]
					if a1:32 >u 0 then
						a0 = mem64[stack + frame.tri_v_ptr]
						movi @a3, 80
						a1 *= a3
						a1 += a0
						a2 := t0
						movi @a3, 80
						a2 *= a3
						invoke core._copy
					end
				end
				goto .wave_lp

				.done:
			end
			ret
		end

	align 4
	draw:
		do
			let cmd @ abi.s0, cdev @ abi.s1, desc @ abi.s2, pipe @ abi.s3, tri_i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(drec: PassDrawRec, wctx: cabi.CpuWaveCtx, p_sig: bt.TargetSignature, pass_sig: bt.TargetSignature, vlay: bt.VertexLayout, mp: cgfx.MaterializeDrawParams, hptrs: u64[8], hsizes: u64[8], sys_pos_ptr: u64, sys_inst_ptr: u64, vreg4_ptr: u64, tri_v_ptr: u64, count: u32, insts: u32, cur_inst: u32, total_prims: u32, draw_id: u32, lane: u32, ww: u32, ww_bytes: u32, pverts: u32, total_slots: u32, cur_prim: u32, cur_corner: u32, pend_v: u32, wave_n: u32, v_ok: u32, rd_v: u32, eff_topo: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				t0 = mem64[cmd + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[t0 + bt.Device.lost]
				if t1:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[t0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				desc := a1
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.in_pass]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Check VAPOR injected draw fault
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t0:32 &= FAULT_DRAW
				if t0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					r0 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.TIMEOUT
					end
					goto .done
				end

				t0 = mem64[desc + bt.Draw.pipeline]
				if t0 == 0 then
					t0 = mem64[cdev + CpuDev.cmd + CpuCmdState.bound_pipe]
				end
				t1:32 = t0:32
				a2 := t0
				a2 >>= 32 // handle.gen
				if a2:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0:32 = mem32[cdev + CpuDev.pipes_cap]
				if t1:32 >=u a0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @a0, CpuPipeRec.SIZE
				a0 *= t1
				pipe = mem64[cdev + CpuDev.pipes_ptr]
				pipe += a0
				t0:32 = mem32[pipe + CpuPipeRec.gen]
				if t0:32 ~= a2:32 then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Enforce pipeline-to-pass TargetSignature compatibility!
				addr_stack @a0, frame.p_sig
				a1 = bt.TargetSignature.SIZE
				invoke core._zero
				addr_stack @a0, frame.pass_sig
				a1 = bt.TargetSignature.SIZE
				invoke core._zero
				t0 := pipe
				t0 += CpuPipeRec.color_fmt
				mem64[stack + frame.p_sig + bt.TargetSignature.color_fmts_ptr] = t0
				t0:32 = mem32[pipe + CpuPipeRec.color_count]
				mem32[stack + frame.p_sig + bt.TargetSignature.color_count] = t0:32
				t0:32 = mem32[pipe + CpuPipeRec.depth_fmt]
				mem32[stack + frame.p_sig + bt.TargetSignature.depth_fmt] = t0:32
				t0:32 = mem32[pipe + CpuPipeRec.stencil_fmt]
				mem32[stack + frame.p_sig + bt.TargetSignature.stencil_fmt] = t0:32
				t0:32 = mem32[pipe + CpuPipeRec.samples]
				mem32[stack + frame.p_sig + bt.TargetSignature.samples] = t0:32
				t0:32 = mem32[pipe + CpuPipeRec.view_mask]
				mem32[stack + frame.p_sig + bt.TargetSignature.view_mask] = t0:32

				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.color_fmt
				mem64[stack + frame.pass_sig + bt.TargetSignature.color_fmts_ptr] = t0
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.color_count]
				mem32[stack + frame.pass_sig + bt.TargetSignature.color_count] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.depth_fmt]
				mem32[stack + frame.pass_sig + bt.TargetSignature.depth_fmt] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.stencil_fmt]
				mem32[stack + frame.pass_sig + bt.TargetSignature.stencil_fmt] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.pass_samples]
				mem32[stack + frame.pass_sig + bt.TargetSignature.samples] = t0:32
				t0:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.pass_view_mask]
				mem32[stack + frame.pass_sig + bt.TargetSignature.view_mask] = t0:32

				addr_stack @a0, frame.p_sig
				addr_stack @a1, frame.pass_sig
				a2 = 0
				invoke core.target_signatures_compatible
				if r0 ~= bt.Status.OK then
					goto .done
				end

				// Optional inline push constants
				t0 = mem64[desc + bt.Draw.push_ptr]
				t1:32 = mem32[desc + bt.Draw.push_bytes]
				if t0 ~= 0 then
					if t1:32 ~= 0 then
						a0 := cmd
						a1 = bt.Stage.ALL
						a2 := t0
						a3:32 = t1:32
						invoke constants
					end
				end

				// Optional texture binding (validated BindingTable or direct tex_table_va)
				t1 = mem64[desc + bt.Draw.bindings]
				if t1 ~= 0 then
					a0 = mem64[cmd + bt.Cmd.dev]
					a1 := t1
					a2 = 0
					a3 = 0
					invoke core.validate_table_for_use
					if r0 ~= bt.Status.OK then
						goto .done
					end
					a0 := cdev
					a1 = mem64[desc + bt.Draw.bindings]
					invoke _bind_table_textures
				else
					a1 = mem64[desc + bt.Draw.tex_table_va]
					if a1 ~= 0 then
						a2:32 = mem32[desc + bt.Draw.binding_count]
						a0 := cdev
						invoke _bind_draw_textures
						if r0 ~= bt.Status.OK then
							goto .done
						end
						t0 = mem64[desc + bt.Draw.tex_table_va]
						mem64[cdev + CpuDev.cmd + CpuCmdState.bound_tex_va] = t0
					end
				end

				// Translate VB and optional IB into PassDrawRec (saving remaining byte bounds for OOB-safe reads!)
				a0 := cdev
				a1 = mem64[desc + bt.Draw.vb_va]
				if a1 ~= 0 then
					mem64[cdev + CpuDev.cmd + CpuCmdState.bound_vb_va] = a1
				end
				invoke _va_to_host
				mem64[stack + frame.drec + PassDrawRec.vb_host] = r0
				mem64[stack + frame.drec + PassDrawRec.vb_rem] = r1
				a0 := cdev
				a1 = mem64[desc + bt.Draw.ib_va]
				invoke _va_to_host
				if r0 ~= 0 then
					t0:32 = mem32[desc + bt.Draw.idx_type]
					if t0:32 ~= 0 then
						t1:32 = mem32[desc + bt.Draw.first_index]
						if t1:32 ~= 0 then
							if t0:32 == bt.IndexType.U32 then
								t1 <<= 2
							else
								t1 <<= 1
							end
							if t1 >=u r1 then
								// Out-of-bounds first_index: draw 0 primitives (never fall back to unindexed vb_host!)
								r0 = bt.Status.OK
								goto .done
							else
								r0 += t1
								r1 -= t1
							end
						end
					end
				end
				mem64[stack + frame.drec + PassDrawRec.ib_host] = r0
				mem64[stack + frame.drec + PassDrawRec.ib_rem] = r1

				t0:32 = mem32[desc + bt.Draw.vb_stride]
				if t0:32 ~= 0 then
					mem32[cdev + CpuDev.cmd + CpuCmdState.bound_vb_stride] = t0:32
				else
					t0:32 = mem32[pipe + CpuPipeRec.vb_stride]
				end
				mem32[stack + frame.drec + PassDrawRec.stride] = t0:32
				t0:32 = mem32[desc + bt.Draw.first_vertex]
				mem32[stack + frame.drec + PassDrawRec.first_vertex] = t0:32
				t0:32 = mem32[desc + bt.Draw.vertex_offset]
				mem32[stack + frame.drec + PassDrawRec.vertex_offset] = t0:32
				t0:32 = mem32[desc + bt.Draw.idx_type]
				mem32[stack + frame.drec + PassDrawRec.idx_type] = t0:32
				t0:32 = mem32[desc + bt.Draw.first_instance]
				mem32[stack + frame.drec + PassDrawRec.first_instance] = t0:32
				t0:32 = mem32[desc + bt.Draw.count]
				mem32[stack + frame.count] = t0:32
				t0:32 = mem32[desc + bt.Draw.instances]
				if t0:32 == 0 then
					t0:32 = 1
				end
				mem32[stack + frame.insts] = t0:32

				t0:32 = mem32[pipe + CpuPipeRec.topology]
				mem32[stack + frame.eff_topo] = t0:32

				// Counted multi-stream vertex fetch & optional primitive restart materialization
				t0:32 = mem32[desc + bt.Draw.stream_count]
				if t0:32 ~= 0 then
					if t0:32 >u 8 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t1 = mem64[desc + bt.Draw.streams_ptr]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a0:32 = mem32[pipe + CpuPipeRec.vstream_count]
					if a0:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					// Resolve each VertexBinding.va -> host ptr + clamped size
					tri_i = 0
					.ms_res_lp:
					t0:32 = mem32[desc + bt.Draw.stream_count]
					if tri_i >=u t0 then
						goto .ms_res_done
					end
					t1 = mem64[desc + bt.Draw.streams_ptr]
					movi @a0, bt.VertexBinding.SIZE
					a0 *= tri_i
					t1 += a0
					a0 := cdev
					a1 = mem64[t1 + bt.VertexBinding.va]
					invoke _va_to_host
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 := r0
					t1 := r1
					addr_stack @a0, frame.hptrs
					mem64[a0 + tri_i * 8] = t0
					// Clamp t1 to VertexBinding.size_bytes when nonzero
					a1 = mem64[desc + bt.Draw.streams_ptr]
					movi @a0, bt.VertexBinding.SIZE
					a0 *= tri_i
					a1 += a0
					a2 = mem64[a1 + bt.VertexBinding.size_bytes]
					if a2 ~= 0 then
						if a2 <u t1 then
							t1 := a2
						end
					end
					addr_stack @a0, frame.hsizes
					mem64[a0 + tri_i * 8] = t1
					tri_i += 1
					goto .ms_res_lp
					.ms_res_done:

					// Build local VertexLayout referencing CpuPipeRec.vstreams/vattribs
					addr_stack @a0, frame.vlay
					a1 = bt.VertexLayout.SIZE
					invoke core._zero
					t0 := pipe
					t0 += CpuPipeRec.vstreams
					mem64[stack + frame.vlay + bt.VertexLayout.streams_ptr] = t0
					t0 := pipe
					t0 += CpuPipeRec.vattribs
					mem64[stack + frame.vlay + bt.VertexLayout.attribs_ptr] = t0
					t0:32 = mem32[pipe + CpuPipeRec.vstream_count]
					mem32[stack + frame.vlay + bt.VertexLayout.stream_count] = t0:32
					t0:32 = mem32[pipe + CpuPipeRec.vattrib_count]
					mem32[stack + frame.vlay + bt.VertexLayout.attrib_count] = t0:32
					addr_stack @a0, frame.vlay
					invoke cgfx.layout_unpacked_words
					if r0:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.stride_words] = r0:32

					// Worst-case emitted vertices: TRI_STRIP -> (count-2)*3*insts, else count*insts
					a0:32 = mem32[stack + frame.count]
					t1:32 = mem32[pipe + CpuPipeRec.topology]
					if t1:32 == bt.Topology.TRI_STRIP then
						if a0:32 <u 3 then
							r0 = bt.Status.OK
							goto .done
						end
						a0:32 -= 2
						t0 = 3
						a0 *= t0
					end
					t1:32 = mem32[stack + frame.insts]
					a0 *= t1
					if a0 == 0 then
						r0 = bt.Status.OK
						goto .done
					end
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.out_max_verts] = a0:32
					a1:32 = mem32[stack + frame.mp + cgfx.MaterializeDrawParams.stride_words]
					a1 <<= 2 // stride_bytes
					a2 := a0
					a2 *= a1 // need_bytes for this draw
					t0 = mem64[cdev + CpuDev.bin + CpuPassBin.ms_vb_used]
					t1 = mem64[cdev + CpuDev.bin + CpuPassBin.ms_vb_bytes]
					a3 := t0
					a3 += a2
					if a3 >u t1 then
						// Flush queued draws BEFORE growing/relocating ms_vb_ptr so no earlier PassDrawRec.vb_host dangles!
						t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
						if t0:32 ~= 0 then
							mem64[stack + frame.mp + cgfx.MaterializeDrawParams.ib_rem] = a2 // save need_bytes across flush
							a0 := cdev
							invoke _flush_pass_bins
							a2 = mem64[stack + frame.mp + cgfx.MaterializeDrawParams.ib_rem]
						end
						t0 = 0
						mem64[cdev + CpuDev.bin + CpuPassBin.ms_vb_used] = t0
						a0 := cdev
						a0 += CpuDev.bin + CpuPassBin.ms_vb_ptr
						a1 := cdev
						a1 += CpuDev.bin + CpuPassBin.ms_vb_bytes
						a3 = 0 // no live draws reference old arena after flush
						invoke _bin_grow
						if r0 == 0 then
							r0 = bt.Status.OOM
							goto .done
						end
					else
						r0 = mem64[cdev + CpuDev.bin + CpuPassBin.ms_vb_ptr]
						r0 += t0
					end
					mem64[stack + frame.mp + cgfx.MaterializeDrawParams.out_buf] = r0

					addr_stack @t0, frame.vlay
					mem64[stack + frame.mp + cgfx.MaterializeDrawParams.layout] = t0
					t0 = mem64[desc + bt.Draw.streams_ptr]
					mem64[stack + frame.mp + cgfx.MaterializeDrawParams.bindings] = t0
					addr_stack @t0, frame.hptrs
					mem64[stack + frame.mp + cgfx.MaterializeDrawParams.host_ptrs] = t0
					addr_stack @t0, frame.hsizes
					mem64[stack + frame.mp + cgfx.MaterializeDrawParams.host_sizes] = t0
					t0:32 = mem32[desc + bt.Draw.stream_count]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.binding_count] = t0:32
					t0:32 = mem32[pipe + CpuPipeRec.topology]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.topology] = t0:32
					t0:32 = mem32[stack + frame.drec + PassDrawRec.idx_type]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.idx_type] = t0:32
					t0:32 = mem32[pipe + CpuPipeRec.prim_restart]
					t1:32 = mem32[desc + bt.Draw.draw_flags]
					t1:32 &= bt.DRAW_FLG_PRIM_RESTART
					t0:32 |= t1:32
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.prim_restart] = t0:32
					t0:32 = mem32[pipe + CpuPipeRec.restart_index]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.restart_index] = t0:32
					t0 = mem64[stack + frame.drec + PassDrawRec.ib_host]
					mem64[stack + frame.mp + cgfx.MaterializeDrawParams.ib_host] = t0
					t0 = mem64[stack + frame.drec + PassDrawRec.ib_rem]
					mem64[stack + frame.mp + cgfx.MaterializeDrawParams.ib_rem] = t0
					t0:32 = mem32[stack + frame.count]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.count] = t0:32
					t0:32 = mem32[stack + frame.insts]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.instances] = t0:32
					t0:32 = mem32[stack + frame.drec + PassDrawRec.first_vertex]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.first_vertex] = t0:32
					t0:32 = mem32[stack + frame.drec + PassDrawRec.vertex_offset]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.vertex_offset] = t0:32
					t0:32 = mem32[stack + frame.drec + PassDrawRec.first_instance]
					mem32[stack + frame.mp + cgfx.MaterializeDrawParams.first_instance] = t0:32
					addr_stack @a0, frame.mp
					invoke cgfx.materialize_multi_stream
					if r0 ~= bt.Status.OK then
						goto .done
					end
					a0:32 = mem32[stack + frame.mp + cgfx.MaterializeDrawParams.out_verts]
					if a0:32 == 0 then
						r0 = bt.Status.OK
						goto .done
					end
					a1:32 = mem32[stack + frame.mp + cgfx.MaterializeDrawParams.stride_words]
					a1 <<= 2
					t1 := a0
					t1 *= a1
					t0 = mem64[stack + frame.mp + cgfx.MaterializeDrawParams.out_buf]
					mem64[stack + frame.drec + PassDrawRec.vb_host] = t0
					mem64[stack + frame.drec + PassDrawRec.vb_rem] = t1
					t0 = mem64[cdev + CpuDev.bin + CpuPassBin.ms_vb_used]
					t0 += t1
					mem64[cdev + CpuDev.bin + CpuPassBin.ms_vb_used] = t0
					t0 = 0
					mem64[stack + frame.drec + PassDrawRec.ib_host] = t0
					mem64[stack + frame.drec + PassDrawRec.ib_rem] = t0
					mem32[stack + frame.drec + PassDrawRec.idx_type] = t0:32
					mem32[stack + frame.drec + PassDrawRec.first_vertex] = t0:32
					mem32[stack + frame.drec + PassDrawRec.vertex_offset] = t0:32
					mem32[stack + frame.drec + PassDrawRec.stride] = a1:32
					mem32[stack + frame.count] = a0:32
					t0:32 = 1
					mem32[stack + frame.insts] = t0:32
					// TRI_STRIP was expanded into TRI_LIST during materialization
					t0:32 = mem32[stack + frame.eff_topo]
					if t0:32 == bt.Topology.TRI_STRIP then
						t0:32 = bt.Topology.TRIANGLES
						mem32[stack + frame.eff_topo] = t0:32
					end
				end

				// Whole-pass deferred parallel-geometry + 64x64 tile-binned path for TRI_LIST & TRI_STRIP!
				t0:32 = mem32[stack + frame.eff_topo]
				if t0:32 == bt.Topology.POINTS then
					goto .pts_lines_path
				end
				if t0:32 == bt.Topology.LINES then
					goto .pts_lines_path
				end

				a0:32 = mem32[stack + frame.count]
				if t0:32 == bt.Topology.TRI_STRIP then
					t1:32 = 1
					if a0:32 <u 3 then
						a1:32 = 0
					else
						a1:32 = a0:32
						a1:32 -= 2
					end
				else
					t1:32 = 3
					if a0:32 <u 3 then
						a1:32 = 0
					else
						a1 := a0
						movi @a2, 0xAAAAAAAB
						a1 *= a2
						a1 >>= 33
					end
				end
				if a1:32 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				mem32[stack + frame.drec + PassDrawRec.pstep] = t1:32
				mem32[stack + frame.total_prims] = a1:32

				// Snapshot full PassDrawState (pipe, vs_unifs, fs_unifs, tex_descs, vp_*, sc_*) into bin.states[state_id]
				a2:32 = mem32[cdev + CpuDev.bin + CpuPassBin.states_len]
				mem32[stack + frame.drec + PassDrawRec.state_id] = a2:32
				a2:32 += 1
				movi @t0, PassDrawState.SIZE
				a2 *= t0
				a0 := cdev
				a0 += CpuDev.bin + CpuPassBin.states_ptr
				a1 := cdev
				a1 += CpuDev.bin + CpuPassBin.states_bytes
				a3 = 1
				invoke _bin_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t0:32 = mem32[stack + frame.drec + PassDrawRec.state_id]
				movi @t1, PassDrawState.SIZE
				t1 *= t0
				r0 += t1
				mem64[r0 + PassDrawState.pipe] = pipe
				// Copy vs_unifs(256) + fs_unifs(256) + tex_descs(768) + vs_buf_ptrs(32) + vs_buf_sizes(32) = 1344 contiguous bytes!
				a0 := r0
				a0 += PassDrawState.vs_unifs
				a1 := cdev
				a1 += CpuDev.cmd + CpuCmdState.vs_unifs
				a2 = 1344
				invoke core._copy
				// Copy snapshotted vp_x/y/w/h + sc_x/y/w/h (32 contiguous bytes from CpuCmdState.vp_x!)
				t0:32 = mem32[stack + frame.drec + PassDrawRec.state_id]
				movi @t1, PassDrawState.SIZE
				t1 *= t0
				a0 = mem64[cdev + CpuDev.bin + CpuPassBin.states_ptr]
				a0 += t1
				a0 += PassDrawState.vp_x
				a1 := cdev
				a1 += CpuDev.cmd + CpuCmdState.vp_x
				a2 = 32
				invoke core._copy
				// Copy snapshotted DynamicState (48 bytes) into PassDrawState.dyn
				t0:32 = mem32[stack + frame.drec + PassDrawRec.state_id]
				movi @t1, PassDrawState.SIZE
				t1 *= t0
				a0 = mem64[cdev + CpuDev.bin + CpuPassBin.states_ptr]
				a0 += t1
				a0 += PassDrawState.dyn
				a1 := cdev
				a1 += CpuDev.cmd + CpuCmdState.dyn
				a2 = bt.DynamicState.SIZE
				invoke core._copy
				t0:32 = mem32[stack + frame.drec + PassDrawRec.state_id]
				t0:32 += 1
				mem32[cdev + CpuDev.bin + CpuPassBin.states_len] = t0:32

				// Queue 1 PassDrawRec + ceil(total_prims / 64) ChunkMeta records per instance (ZERO futex wakes!)
				t0:32 = 0
				mem32[stack + frame.cur_inst] = t0:32
				.q_inst_lp:
				t0:32 = mem32[stack + frame.cur_inst]
				t1:32 = mem32[stack + frame.insts]
				if t0:32 >=u t1:32 then
					r0 = bt.Status.OK
					goto .done
				end
				mem32[stack + frame.drec + PassDrawRec.cur_inst] = t0:32

				// Append PassDrawRec to bin.draws_ptr
				a2:32 = mem32[cdev + CpuDev.bin + CpuPassBin.draws_len]
				mem32[stack + frame.draw_id] = a2:32
				a2:32 += 1
				a2 <<= 6 // * PassDrawRec.SIZE (64)
				a0 := cdev
				a0 += CpuDev.bin + CpuPassBin.draws_ptr
				a1 := cdev
				a1 += CpuDev.bin + CpuPassBin.draws_bytes
				a3 = 1
				invoke _bin_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t0:32 = mem32[stack + frame.draw_id]
				t0 <<= 6
				a0 := r0
				a0 += t0
				addr_stack @a1, frame.drec
				a2 = PassDrawRec.SIZE
				invoke core._copy
				t0:32 = mem32[stack + frame.draw_id]
				t0:32 += 1
				mem32[cdev + CpuDev.bin + CpuPassBin.draws_len] = t0:32

				// Append ceil(total_prims / GEOM_CHUNK_TRIS) ChunkMeta entries to bin.chunks_ptr (64-bit overflow-safe!)
				a0:32 = mem32[stack + frame.total_prims]
				t0 := a0
				t0 <<= 1
				t0 += a0 // 3 * total_prims worst-case near+far clip slots
				t1:32 = mem32[cdev + CpuDev.bin + CpuPassBin.tris_slots]
				t0 += t1
				movi @t1, 0x3FFFFFFF
				if t0 >u t1 then
					r0 = bt.Status.OOM
					goto .done
				end
				a0 += GEOM_CHUNK_TRIS - 1
				a0 >>= 6 // n_chunks for this instance (64-bit, zero u32 wrap!)
				a2:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				a2 += a0
				if a2 >u t1 then
					r0 = bt.Status.OOM
					goto .done
				end
				a2 <<= 4 // * ChunkMeta.SIZE (16)
				a0 := cdev
				a0 += CpuDev.bin + CpuPassBin.chunks_ptr
				a1 := cdev
				a1 += CpuDev.bin + CpuPassBin.chunks_bytes
				a3 = 1
				invoke _bin_grow
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end

				tri_i = 0 // prim_start within this draw
				.q_chk_lp:
				t0:32 = mem32[stack + frame.total_prims]
				if tri_i:32 >=u t0:32 then
					t0:32 = mem32[stack + frame.cur_inst]
					t0:32 += 1
					mem32[stack + frame.cur_inst] = t0:32
					goto .q_inst_lp
				end
				t1:32 = t0:32
				t1:32 -= tri_i:32
				if t1:32 >u GEOM_CHUNK_TRIS then
					t1:32 = GEOM_CHUNK_TRIS
				end
				a0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				a1:32 = a0:32
				a1:32 += 1
				mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len] = a1:32
				a0 <<= 4
				a2 = mem64[cdev + CpuDev.bin + CpuPassBin.chunks_ptr]
				a2 += a0
				a3:32 = mem32[stack + frame.draw_id]
				mem32[a2 + ChunkMeta.draw_id] = a3:32
				mem32[a2 + ChunkMeta.prim_start] = tri_i:32
				mem32[a2 + ChunkMeta.prim_count] = t1:32
				a3:32 = mem32[cdev + CpuDev.bin + CpuPassBin.tris_slots]
				mem32[a2 + ChunkMeta.out_slot] = a3:32
				a0:32 = t1:32
				a0:32 <<= 1
				a0:32 += t1:32 // 3 * prim_count worst-case near+far clip slots
				a3:32 += a0:32
				mem32[cdev + CpuDev.bin + CpuPassBin.tris_slots] = a3:32
				tri_i += t1
				goto .q_chk_lp

				// ---- POINTS / LINES path: flush pending triangles first to guarantee exact draw order! ----
				.pts_lines_path:
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				a0 := cdev
				invoke _cpu_ensure_pool
				t0 = mem64[cdev + CpuDev.lds_mem]
				if t0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end

				// Setup VS CpuWaveCtx for POINTS / LINES
				addr_stack @a0, frame.wctx
				a1 = cabi.CpuWaveCtx.SIZE
				invoke core._zero
				t0 = mem64[cdev + CpuDev.lds_mem]
				movi @a0, WORKER_LDS_BYTES
				t0 += a0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs] = t0
				a0 := t0
				movi @t1, WorkerWaveScratch.sysv
				a0 += t1
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals] = a0
				movi @t1, WorkerWaveScratch.tri_v
				t0 += t1
				mem64[stack + frame.tri_v_ptr] = t0
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.vs_unifs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.uniforms] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.helpers] = cdev
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.tex_descs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.tex_descs] = t0
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.vs_buf_ptrs
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.buf_ptrs] = t0
				t0 := cdev
				t0 += CpuDev.cmd + CpuCmdState.vs_buf_sizes
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.buf_sizes] = t0
				t0:32 = shir.SH_STAGE_VERTEX
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.stage] = t0:32
				t0:32 = mem32[pipe + CpuPipeRec.vs + CpuExecProg.wave_width]
				if t0:32 == 0 then
					t0:32 = 4
				end
				if t0:32 >u 8 then
					t0:32 = 8
				end
				mem32[stack + frame.ww] = t0:32
				mem32[stack + frame.wctx + cabi.CpuWaveCtx.wave_width] = t0:32
				t0:32 <<= 2
				mem32[stack + frame.ww_bytes] = t0:32
				t1 := t0
				t1 <<= 3
				t1 += t0
				a0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals]
				a0 += t1
				mem64[stack + frame.sys_pos_ptr] = a0
				t1 := t0
				t1 <<= 4
				a0 := t0
				a0 <<= 2
				t1 += a0
				t1 += t0
				a0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.sys_vals]
				a0 += t1
				mem64[stack + frame.sys_inst_ptr] = a0
				t1 := t0
				t1 <<= 2
				a0 = mem64[stack + frame.wctx + cabi.CpuWaveCtx.vregs]
				a0 += t1
				mem64[stack + frame.vreg4_ptr] = a0

				t0:32 = mem32[pipe + CpuPipeRec.topology]
				a0:32 = mem32[stack + frame.count]
				if t0:32 == bt.Topology.POINTS then
					t0:32 = 1
					t1:32 = 1
					a1:32 = a0:32
				else
					t0:32 = 2
					t1:32 = 2
					a1:32 = a0:32
					a1:32 &= 0xFFFFFFFE
				end
				mem32[stack + frame.pverts] = t0:32
				mem32[stack + frame.drec + PassDrawRec.pstep] = t1:32
				mem32[stack + frame.total_slots] = a1:32
				if a1:32 == 0 then
					r0 = bt.Status.OK
					goto .done
				end

				// Instance & rolling 10-vertex full-SIMD streaming loop (100% 8-wide AVX2 / 4-wide SSE2+NEON utilization!)
				t0:32 = 0
				mem32[stack + frame.cur_inst] = t0:32
				.inst_lp:
				t0:32 = mem32[stack + frame.cur_inst]
				t1:32 = mem32[stack + frame.insts]
				if t0:32 >=u t1:32 then
					r0 = bt.Status.OK
					goto .done
				end

				tri_i = 0 // remaining vertex slots in this instance (counts down to 0)
				tri_i:32 = mem32[stack + frame.total_slots]
				t0:32 = 0
				mem32[stack + frame.cur_prim] = t0:32
				mem32[stack + frame.cur_corner] = t0:32
				mem32[stack + frame.pend_v] = t0:32
				mem32[stack + frame.v_ok] = t0:32

				.wave_lp:
				if tri_i:32 == 0 then
					t0:32 = mem32[stack + frame.cur_inst]
					t0:32 += 1
					mem32[stack + frame.cur_inst] = t0:32
					goto .inst_lp
				end
				t1:32 = tri_i:32
				a0:32 = mem32[stack + frame.ww]
				if t1:32 >u a0:32 then
					t1:32 = a0:32
				end
				mem32[stack + frame.wave_n] = t1:32

				t0:32 = 0
				mem32[stack + frame.lane] = t0:32
				.vload_lp:
				a0:32 = mem32[stack + frame.lane]
				t1:32 = mem32[stack + frame.wave_n]
				if a0:32 >=u t1:32 then
					goto .run_vs
				end
				a1:32 = mem32[stack + frame.cur_corner]
				a2:32 = mem32[stack + frame.cur_prim]
				t0:32 = mem32[pipe + CpuPipeRec.topology]
				if t0:32 == bt.Topology.TRI_STRIP then
					t1:32 = a2:32
					t1:32 &= 1
					if t1:32 ~= 0 then
						if a1:32 <u 2 then
							a1:32 ^= 1
						end
					end
				end
				t0:32 = mem32[stack + frame.drec + PassDrawRec.pstep]
				a2:32 *= t0:32
				a1 += a2
				a2:32 = mem32[desc + bt.Draw.first_vertex]
				a1 += a2
				t0 = mem64[stack + frame.drec + PassDrawRec.ib_host]
				if t0 ~= 0 then
					t1:32 = mem32[desc + bt.Draw.idx_type]
					a2 = mem64[stack + frame.drec + PassDrawRec.ib_rem]
					if t1:32 == bt.IndexType.U16 then
						a3 := a1
						a3 <<= 1
						a3 += 2
						if a3 >u a2 then
							goto .lane_oob
						end
						a1:32 = mem16[t0 + a1 * 2]
					else
						a3 := a1
						a3 <<= 2
						a3 += 4
						if a3 >u a2 then
							goto .lane_oob
						end
						a1:32 = mem32[t0 + a1 * 4]
					end
					t1:32 = mem32[desc + bt.Draw.vertex_offset]
					a1:32 += t1:32
				end
				// Vertex pointer = vb_host + vidx * stride (bounds-checked against vb_rem!)
				t0 = mem64[stack + frame.drec + PassDrawRec.vb_host]
				if t0 ~= 0 then
					t1:32 = mem32[stack + frame.drec + PassDrawRec.stride]
					a2 := a1
					a2 *= t1
					a3 := a2
					a3 += t1
					a1 = mem64[stack + frame.drec + PassDrawRec.vb_rem]
					if a3 >u a1 then
						goto .lane_oob
					end
					t0 += a2
					// Populate SoA sys_vals using hoisted sys_pos_ptr + ww_bytes
					a1:32 = mem32[stack + frame.ww_bytes]
					a3 = mem64[stack + frame.sys_pos_ptr]
					if t1:32 >=u 4 then
						a2:32 = mem32[t0 + 0]
					else
						a2:32 = 0
					end
					mem32[a3 + a0 * 4] = a2:32
					a3 += a1
					if t1:32 >=u 8 then
						a2:32 = mem32[t0 + 4]
					else
						a2:32 = 0
					end
					mem32[a3 + a0 * 4] = a2:32
					a3 += a1
					if t1:32 >=u 12 then
						a2:32 = mem32[t0 + 8]
					else
						a2:32 = 0
					end
					mem32[a3 + a0 * 4] = a2:32
					a3 += a1
					if t1:32 >=u 16 then
						a2:32 = mem32[t0 + 12]
					else
						movi @a2:32, 0x3F800000
					end
					mem32[a3 + a0 * 4] = a2:32
					if t1:32 >=u 32 then
						a3 += a1
						a2:32 = mem32[t0 + 16]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 20]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 24]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 28]
						mem32[a3 + a0 * 4] = a2:32
					end
					if t1:32 >=u 48 then
						a3 += a1
						a2:32 = mem32[t0 + 32]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 36]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 40]
						mem32[a3 + a0 * 4] = a2:32
						a3 += a1
						a2:32 = mem32[t0 + 44]
						mem32[a3 + a0 * 4] = a2:32
					end
				end
				// instance_id (sys 21) & prim_id (sys 22) via hoisted sys_inst_ptr
				a1:32 = mem32[stack + frame.ww_bytes]
				a3 = mem64[stack + frame.sys_inst_ptr]
				a2:32 = mem32[stack + frame.cur_inst]
				t1:32 = mem32[desc + bt.Draw.first_instance]
				a2:32 += t1:32
				mem32[a3 + a0 * 4] = a2:32
				a3 += a1
				a2:32 = mem32[stack + frame.cur_prim]
				mem32[a3 + a0 * 4] = a2:32
				// Set valid bit (pend_v + lane) in v_ok
				t0:32 = 1
				a2:32 = mem32[stack + frame.pend_v]
				a2:32 += a0:32
				while a2:32 >u 0 do
					t0:32 <<= 1
					a2:32 -= 1
				end
				t1:32 = mem32[stack + frame.v_ok]
				t1:32 |= t0:32
				mem32[stack + frame.v_ok] = t1:32
				goto .lane_next

				.lane_oob:
				// Leave bit (pend_v + lane) clear in v_ok and zero its sys_pos lane
				a1:32 = mem32[stack + frame.ww_bytes]
				a3 = mem64[stack + frame.sys_pos_ptr]
				t0:32 = 0
				mem32[a3 + a0 * 4] = t0:32
				a3 += a1
				mem32[a3 + a0 * 4] = t0:32
				a3 += a1
				mem32[a3 + a0 * 4] = t0:32
				a3 += a1
				movi @t0:32, 0x3F800000
				mem32[a3 + a0 * 4] = t0:32

				.lane_next:
				a0:32 += 1
				mem32[stack + frame.lane] = a0:32
				t0:32 = mem32[stack + frame.cur_corner]
				t0:32 += 1
				t1:32 = mem32[stack + frame.pverts]
				if t0:32 >=u t1:32 then
					t0:32 = 0
					t1:32 = mem32[stack + frame.cur_prim]
					t1:32 += 1
					mem32[stack + frame.cur_prim] = t1:32
				end
				mem32[stack + frame.cur_corner] = t0:32
				goto .vload_lp

				.run_vs:
				// exec_mask = (1 << wave_n) - 1
				t0 = 1
				t1:32 = mem32[stack + frame.wave_n]
				while t1:32 >u 0 do
					t0 <<= 1
					t1:32 -= 1
				end
				t0 -= 1
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.exec_mask] = t0
				mem64[stack + frame.wctx + cabi.CpuWaveCtx.alive_mask] = t0
				a0 := pipe
				a0 += CpuPipeRec.vs
				addr_stack @a1, frame.wctx
				invoke _exec_prog_wave

				// Fast zero-multiply SoA->AoS unpack of v4..v23 for wave_n vertices into tri_v[pend_v + lane]
				a0 = 0
				t1:32 = mem32[stack + frame.wave_n]
				a3:32 = mem32[stack + frame.ww_bytes]
				.vpack_lp:
				if a0 >=u t1 then
					goto .vpack_dn
				end
				a1:32 = mem32[stack + frame.pend_v]
				a1 += a0
				movi @t0, 80
				a1 *= t0
				a2 = mem64[stack + frame.tri_v_ptr]
				a2 += a1
				t0 = mem64[stack + frame.vreg4_ptr]
				a1 := a0
				a1 <<= 2
				t0 += a1 // &vregs[4 * ww + lane]
				a1:32 = mem32[t0]
				mem32[a2 + 0] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 4] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 8] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 12] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 16] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 20] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 24] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 28] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 32] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 36] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 40] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 44] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 48] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 52] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 56] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 60] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 64] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 68] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 72] = a1:32
				t0 += a3
				a1:32 = mem32[t0]
				mem32[a2 + 76] = a1:32
				a0 += 1
				goto .vpack_lp
				.vpack_dn:

				// pend_v += wave_n; tri_i -= wave_n
				t0:32 = mem32[stack + frame.wave_n]
				tri_i:32 -= t0:32
				t1:32 = mem32[stack + frame.pend_v]
				t1:32 += t0:32
				mem32[stack + frame.pend_v] = t1:32

				// Drain all complete primitives from tri_v[rd_v ..] in exact order!
				t0:32 = 0
				mem32[stack + frame.rd_v] = t0:32
				.drain_lp:
				t0:32 = mem32[stack + frame.pend_v]
				t1:32 = mem32[stack + frame.pverts]
				if t0:32 <u t1:32 then
					goto .drain_shift
				end
				// need_mask = (1 << pverts) - 1 (1, 3, or 7)
				a0:32 = 1
				a1:32 = t1:32
				while a1:32 >u 0 do
					a0:32 <<= 1
					a1:32 -= 1
				end
				a0:32 -= 1
				a1:32 = mem32[stack + frame.v_ok]
				a1:32 &= a0:32
				if a1:32 == a0:32 then
					a2:32 = mem32[stack + frame.rd_v]
					movi @a3, 80
					a2 *= a3
					a3 = mem64[stack + frame.tri_v_ptr]
					a2 += a3
					a0 := cdev
					a1 := pipe
					t0:32 = mem32[pipe + CpuPipeRec.topology]
					if t0:32 == bt.Topology.POINTS then
						invoke _raster_point
					else
						invoke _raster_line
					end
				end
				t1:32 = mem32[stack + frame.pverts]
				t0:32 = mem32[stack + frame.rd_v]
				t0:32 += t1:32
				mem32[stack + frame.rd_v] = t0:32
				t0:32 = mem32[stack + frame.pend_v]
				t0:32 -= t1:32
				mem32[stack + frame.pend_v] = t0:32
				// v_ok >>= pverts
				a0:32 = mem32[stack + frame.v_ok]
				while t1:32 >u 0 do
					a0:32 >>= 1
					t1:32 -= 1
				end
				mem32[stack + frame.v_ok] = a0:32
				goto .drain_lp

				.drain_shift:
				// Shift 0, 1, or 2 leftover carry vertices down to tri_v[0 .. pend_v-1]
				t0:32 = mem32[stack + frame.pend_v]
				if t0:32 >u 0 then
					a1:32 = mem32[stack + frame.rd_v]
					if a1:32 >u 0 then
						a0 = mem64[stack + frame.tri_v_ptr]
						movi @a3, 80
						a1 *= a3
						a1 += a0
						a2 := t0
						movi @a3, 80
						a2 *= a3
						invoke core._copy
					end
				end
				goto .wave_lp

				.done:
			end
			ret
		end

	align 4
	draw_indirect:
		do
			let cmd @ abi.s0, cdev @ abi.s1, desc @ abi.s2, i @ abi.s3, args_h @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dr: bt.Draw, args_rem: u64, ndraws: u32, stride: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				t0 = mem64[cmd + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[t0 + bt.Device.lost]
				if t1:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[t0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				desc := a1
				// Validate and bind optional BindingTable before any early-out or draw replay
				t1 = mem64[desc + bt.IndirectDraw.bindings]
				if t1 ~= 0 then
					a0 = mem64[cmd + bt.Cmd.dev]
					a1 := t1
					a2 = 0
					a3 = 0
					invoke core.validate_table_for_use
					if r0 ~= bt.Status.OK then
						goto .done
					end
					a0 := cdev
					a1 = mem64[desc + bt.IndirectDraw.bindings]
					invoke _bind_table_textures
				end
				// Indirect arguments must live in a mapped slab: no host-pointer fallback.
				a0 := cdev
				a1 = mem64[desc + bt.IndirectDraw.args_va]
				invoke _va_to_host_strict
				args_h := r0
				if args_h == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem64[stack + frame.args_rem] = r1
				// Stride 0 selects packed records; anything below one record overlaps them.
				t0:32 = mem32[desc + bt.IndirectDraw.stride]
				if t0:32 == 0 then
					t0:32 = bt.IndirectDrawCmd.SIZE
				end
				if t0:32 <u bt.IndirectDrawCmd.SIZE then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem32[stack + frame.stride] = t0:32
				t0:32 = mem32[desc + bt.IndirectDraw.max_draws]
				mem32[stack + frame.ndraws] = t0:32
				t1 = mem64[desc + bt.IndirectDraw.count_va]
				if t1 ~= 0 then
					a0 := cdev
					a1 := t1
					invoke _va_to_host_strict
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if r1 <u 4 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[r0]
					t1:32 = mem32[stack + frame.ndraws]
					if t0:32 <u t1:32 then
						mem32[stack + frame.ndraws] = t0:32
					end
				end
				t0:32 = mem32[stack + frame.ndraws]
				if t0:32 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				// The last record must end inside the mapped slab: (ndraws - 1) * stride + 20 <= args_rem.
				t1 := t0
				t1 -= 1
				t0:32 = mem32[stack + frame.stride]
				t0 *= t1
				t0 += bt.IndirectDrawCmd.SIZE
				t1 = mem64[stack + frame.args_rem]
				if t0 >u t1 then
					r0 = bt.Status.INVALID
					goto .done
				end
				i = 0
				.di_lp:
				t0:32 = mem32[stack + frame.ndraws]
				if i >=u t0 then
					goto .di_done
				end
				t0:32 = mem32[stack + frame.stride]
				t0 *= i
				t0 += args_h
				// Zero counts or instances are legal no-ops, never a one-instance draw.
				t1:32 = mem32[t0 + bt.IndirectDrawCmd.index_count]
				if t1:32 == 0 then
					goto .di_next
				end
				t1:32 = mem32[t0 + bt.IndirectDrawCmd.instance_count]
				if t1:32 == 0 then
					goto .di_next
				end
				addr_stack @a0, frame.dr
				a1 = bt.Draw.SIZE
				invoke core._zero
				t0:32 = mem32[stack + frame.stride]
				t0 *= i
				t0 += args_h
				t1 = mem64[desc + bt.IndirectDraw.pipeline]
				mem64[stack + frame.dr + bt.Draw.pipeline] = t1
				t1 = mem64[desc + bt.IndirectDraw.vb_va]
				if t1 == 0 then
					t1 = mem64[cdev + CpuDev.cmd + CpuCmdState.bound_vb_va]
				end
				mem64[stack + frame.dr + bt.Draw.vb_va] = t1
				t1 = mem64[desc + bt.IndirectDraw.bindings]
				if t1 == 0 then
					t1 = mem64[desc + bt.IndirectDraw.tex_table_va]
					if t1 == 0 then
						t1 = mem64[cdev + CpuDev.cmd + CpuCmdState.bound_tex_va]
						a1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.bound_tex_count]
					else
						a1:32 = mem32[desc + bt.IndirectDraw.binding_count]
					end
					mem64[stack + frame.dr + bt.Draw.tex_table_va] = t1
					mem32[stack + frame.dr + bt.Draw.binding_count] = a1:32
				end
				t1:32 = mem32[desc + bt.IndirectDraw.vb_stride]
				if t1:32 == 0 then
					t1:32 = mem32[cdev + CpuDev.cmd + CpuCmdState.bound_vb_stride]
				end
				mem32[stack + frame.dr + bt.Draw.vb_stride] = t1:32
				t1 = mem64[desc + bt.IndirectDraw.ib_va]
				mem64[stack + frame.dr + bt.Draw.ib_va] = t1
				t1:32 = mem32[desc + bt.IndirectDraw.idx_type]
				mem32[stack + frame.dr + bt.Draw.idx_type] = t1:32
				t1:32 = mem32[t0 + bt.IndirectDrawCmd.index_count]
				mem32[stack + frame.dr + bt.Draw.count] = t1:32
				t1:32 = mem32[t0 + bt.IndirectDrawCmd.instance_count]
				mem32[stack + frame.dr + bt.Draw.instances] = t1:32
				t1:32 = mem32[t0 + bt.IndirectDrawCmd.first_index]
				mem32[stack + frame.dr + bt.Draw.first_vertex] = t1:32
				t1:32 = mem32[t0 + bt.IndirectDrawCmd.vertex_offset]
				mem32[stack + frame.dr + bt.Draw.vertex_offset] = t1:32
				t1:32 = mem32[t0 + bt.IndirectDrawCmd.first_instance]
				mem32[stack + frame.dr + bt.Draw.first_instance] = t1:32
				t1 = mem64[desc + bt.IndirectDraw.streams_ptr]
				mem64[stack + frame.dr + bt.Draw.streams_ptr] = t1
				t1:32 = mem32[desc + bt.IndirectDraw.stream_count]
				mem32[stack + frame.dr + bt.Draw.stream_count] = t1:32
				t1:32 = mem32[desc + bt.IndirectDraw.draw_flags]
				mem32[stack + frame.dr + bt.Draw.draw_flags] = t1:32
				a0 := cmd
				addr_stack @a1, frame.dr
				invoke draw
				if r0 ~= bt.Status.OK then
					goto .done
				end
				.di_next:
				i += 1
				goto .di_lp
				.di_done:
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// ---- DMA Copy / Fill / Sync / Fences ----

	align 4
	copy:
		do
			let cdev @ abi.s0, desc @ abi.s1, src @ abi.s2, dst @ abi.s3, y @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_rem: u64, src_rem: u64), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[a0 + bt.Cmd.dev]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[t0 + bt.Device.lost]
				if t1:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[t0 + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				desc := a1
				t0:32 = mem32[cdev + CpuDev.bin + CpuPassBin.chunks_len]
				if t0:32 ~= 0 then
					a0 := cdev
					invoke _flush_pass_bins
				end
				// Check VAPOR injected copy fault
				t0:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t0:32 &= FAULT_COPY
				if t0:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					r0 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.INVALID
					end
					goto .done
				end
				a0 := cdev
				a1 = mem64[desc + bt.Copy.dst_va]
				invoke _va_to_host
				dst := r0
				mem64[stack + frame.dst_rem] = r1
				if dst == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.Copy.kind]
				if t0:32 == bt.CopyKind.FILL_U32 then
					a0 = mem64[desc + bt.Copy.bytes]
					t0 = mem64[stack + frame.dst_rem]
					if a0 >u t0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t1:32 = mem32[desc + bt.Copy.src_va] // fill value
					a0 >>= 2
					y = 0
					while y <u a0 do
						mem32[dst + y * 4] = t1:32
						y += 1
					end
					r0 = bt.Status.OK
					goto .done
				end
				a0 := cdev
				a1 = mem64[desc + bt.Copy.src_va]
				invoke _va_to_host
				src := r0
				mem64[stack + frame.src_rem] = r1
				if src == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.Copy.kind]
				if t0:32 == bt.CopyKind.BUF_TO_BUF then
					a2 = mem64[desc + bt.Copy.bytes]
					t0 = mem64[stack + frame.dst_rem]
					if a2 >u t0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[stack + frame.src_rem]
					if a2 >u t0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a0 := dst
					a1 := src
					invoke core._copy
				else
					// 2D pitch copy (BUF_TO_TEX or TEX_TO_BUF) with strict bounds check!
					a2:32 = mem32[desc + bt.Copy.height]
					if a2:32 == 0 then
						a2:32 = 1
					end
					t0:32 = mem32[desc + bt.Copy.dst_pitch]
					t0 *= a2
					t1 = mem64[stack + frame.dst_rem]
					if t0 >u t1 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[desc + bt.Copy.src_pitch]
					t0 *= a2
					t1 = mem64[stack + frame.src_rem]
					if t0 >u t1 then
						r0 = bt.Status.INVALID
						goto .done
					end
					y = 0
					while y <u a2 do
						t0:32 = mem32[desc + bt.Copy.dst_pitch]
						t0 *= y
						a0 := dst
						a0 += t0
						t0:32 = mem32[desc + bt.Copy.src_pitch]
						t0 *= y
						a1 := src
						a1 += t0
						a2:32 = mem32[desc + bt.Copy.width]
						if a2:32 == 0 then
							a2:32 = mem32[desc + bt.Copy.src_pitch]
						end
						t0:32 = mem32[desc + bt.Copy.dst_pitch]
						if a2:32 >u t0:32 then
							r0 = bt.Status.INVALID
							goto .done
						end
						t0:32 = mem32[desc + bt.Copy.src_pitch]
						if a2:32 >u t0:32 then
							r0 = bt.Status.INVALID
							goto .done
						end
						invoke core._copy
						a2:32 = mem32[desc + bt.Copy.height]
						if a2:32 == 0 then
							a2:32 = 1
						end
						y += 1
					end
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	barrier:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.OK
			ret
		end

	align 4
	timestamp:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, cdev @ abi.s0, r0 @ abi.ret0, t0 @ abi.t0
			frame save abi.lr, abi.s0, align 16
				t0 = mem64[a0 + bt.Cmd.dev]
				cdev = mem64[t0 + bt.Device.state]
				a0 := cdev
				invoke _va_to_host
				if r0 ~= 0 then
					t0 = mem64[cdev + CpuDev.fence_seq]
					mem64[r0] = t0
				end
				r0 = bt.Status.OK
			end
			ret
		end

	align 4
	submit:
		do
			let dev @ abi.s0, q @ abi.s1, out_f @ abi.s2, cdev @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				q := a1
				out_f := a3
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[dev + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Check VAPOR injected submit fault & crash_at_submit countdown!
				t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t1:32 &= FAULT_SUBMIT
				if t1:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					t1 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if t1 == 0 then
						t1 = bt.Status.LOST
					end
					movi @t0, bt.Status.LOST
					if t1 == t0 then
						t0:32 = 1
						mem32[dev + bt.Device.lost] = t0:32
					end
					r0 := t1
					goto .done
				end
				t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.crash_at_submit]
				if t1:32 ~= 0 then
					t1:32 -= 1
					mem32[cdev + CpuDev.faults + CpuFaults.crash_at_submit] = t1:32
					if t1:32 == 0 then
						t1:32 = 1
						mem32[dev + bt.Device.lost] = t1:32
						t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
						t1:32 += 1
						mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
						r0 = bt.Status.LOST
						goto .done
					end
				end
				// Lazily initialize worker pool on first submit (no-op when already initialized/inline)
				a0 := cdev
				invoke _cpu_ensure_pool
				t1 = mem64[cdev + CpuDev.fence_seq]
				t1 += 1
				mem64[cdev + CpuDev.fence_seq] = t1
				if out_f ~= 0 then
					mem64[out_f + bt.Fence.value] = t1
					mem32[out_f + bt.Fence.queue] = q:32
					t0:32 = bt.Status.OK
					mem32[out_f + bt.Fence.status] = t0:32
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	submit_batch:
		do
			let dev @ abi.s0, desc @ abi.s1, out_f @ abi.s2, cdev @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				desc := a1
				out_f := a2
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				cdev = mem64[dev + bt.Device.state]
				if cdev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.inject_mask]
				t1:32 &= FAULT_SUBMIT
				if t1:32 ~= 0 then
					t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
					t1:32 += 1
					mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
					t1 = smem32[cdev + CpuDev.faults + CpuFaults.inject_err]
					if t1 == 0 then
						t1 = bt.Status.LOST
					end
					movi @t0, bt.Status.LOST
					if t1 == t0 then
						t0:32 = 1
						mem32[dev + bt.Device.lost] = t0:32
					end
					r0 := t1
					goto .done
				end
				t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.crash_at_submit]
				if t1:32 ~= 0 then
					t1:32 -= 1
					mem32[cdev + CpuDev.faults + CpuFaults.crash_at_submit] = t1:32
					if t1:32 == 0 then
						t1:32 = 1
						mem32[dev + bt.Device.lost] = t1:32
						t1:32 = mem32[cdev + CpuDev.faults + CpuFaults.faults_hit]
						t1:32 += 1
						mem32[cdev + CpuDev.faults + CpuFaults.faults_hit] = t1:32
						r0 = bt.Status.LOST
						goto .done
					end
				end
				// Lazily initialize worker pool on first submit
				a0 := cdev
				invoke _cpu_ensure_pool
				t1 = mem64[cdev + CpuDev.fence_seq]
				t1 += 1
				mem64[cdev + CpuDev.fence_seq] = t1
				if out_f ~= 0 then
					mem64[out_f + bt.Fence.value] = t1
					if desc ~= 0 then
						t0:32 = mem32[desc + bt.Submit.queue]
						mem32[out_f + bt.Fence.queue] = t0:32
					end
					t0:32 = bt.Status.OK
					mem32[out_f + bt.Fence.status] = t0:32
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	align 4
	wait:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.OK
			ret
		end

	align 4
	poll:
		do
			let r0 @ abi.ret0
			r0 = 1 // CPU execution is complete upon submit!
			ret
		end

	end

	// Composable region emitting CPU driver dependencies (umbrella/consumer emits shared vm.text once)
	region core, align=16
		emit_once vm.text
		emit pool.all_text
		emit cabi.helpers
		emit interp.text
		emit_once cgfx.text
		emit_once prof.text
		emit text
	end

	// Composable Win64 PE64 import regions (0 bytes on non-Win64)
	region pe_iat, align=8
	if_abi win64
		emit vm.iat
		emit pool.pe_iat
	end
	end

	region pe_idt, align=4
	if_abi win64
		emit vm.idt
		emit pool.pe_idt
	end
	end

	region pe_rdata, align=8
	if_abi win64
		emit vm.rdata
		emit pool.pe_rdata
	end
	end
