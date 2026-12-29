// std/bifrost/drivers/amd.asm — Layer 2: Raw Bare-Metal AMD RDNA 2/3 Bifrost Driver (Linux AMDGPU DRM)
// Zero libc, zero Mesa, zero Vulkan, zero OpenGL, zero hidden globals, 0 bytes emitted on import.
// Drives AMDGPU_HW_IP_GFX + AMDGPU_HW_IP_COMPUTE directly via raw PM4 command streams (`std/gpu/backend/amd_drm.asm`).
// On non-sysv_x64 targets, exposes a clean 0-byte-import stub returning Status.UNSUPPORTED so
// cross-platform code compiles uniformly across all 6 ABI profiles.

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "amd_layout.asm" as tiled
import "transport.asm" as xport
if_abi linux
	import "std/mem.hydro" as smem
	import "std/math/f16.hydro" as half
	import "std/os/linux.asm" as linux
end

// Safe VAPOR fault-injection & recovery state (48 bytes; embedded in AmdState.faults)
// Never submits corrupt PM4 or invalid GPU VAs to hardware — zero desktop/kernel TDR risk!
FAULT_ALLOC    = 1 << 0
FAULT_TEXTURE  = 1 << 1
FAULT_GFX      = 1 << 2
FAULT_DRAW     = 1 << 3
FAULT_SUBMIT   = 1 << 4

struct AmdFaults, layout=c
	inject_mask:     u32 // +0  FAULT_* bitmask
	inject_err:      i32 // +4  Status error to return (0 -> default)
	crash_at_submit: u32 // +8  if nonzero: next submit latches Device.lost=1 in software (0 HW TDR!)
	faults_hit:      u32 // +12 total injected faults observed
	recover_count:   u32 // +16 total successful recover() calls
	submits_seen:    u32 // +20 total submit/submit_batch calls observed
	last_ctx_flags:  u64 // +24 last AMDGPU_CTX_OP_QUERY_STATE2 flags
	_pad0:           u64 // +32
	_pad1:           u64 // +40
end
assert AmdFaults.SIZE == 48

if_abi linux
	import "std/abi/linux.asm" as lsys
	import "std/abi/drm.asm" as drm
	import "std/os/vm.asm" as vm
	import "std/gpu/types.asm" as gt
	import "std/gpu/shader_ir.hydro" as shir
	import "std/gpu/amd/rdna.hydro" as rdna
	import "std/gpu/mem.hydro" as gmem
	import "std/gpu/amd/pm4_regs.asm" as apm4r
	import "std/gpu/amd/gfx10_regs.asm" as ag10r
	import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
	import "std/gpu/amd/pm4.hydro" as apm4
	import "std/gpu/amd/compute.hydro" as acs
	import "std/gpu/amd/cmd.hydro" as acmd
	import "std/gpu/amd/gfx.hydro" as agfx
	import "std/gpu/amd/cmd_gfx.hydro" as agcmd
	import "std/gpu/amd/pm4_verify.hydro" as pm4v
	import "std/gpu/drm/amdgpu_rt.asm" as amdgpu
	import "std/gpu/backend/amd_drm.asm" as amd

	assert (bt.GfxFlags.VRS_2X1 << 10) == agfx.AMD_GFX_DRAW_VRS_2X1
	assert (bt.GfxFlags.VRS_1X2 << 10) == agfx.AMD_GFX_DRAW_VRS_1X2
	assert bt.Blend.OPAQUE == 0
	assert bt.Blend.ALPHA == 1
	assert bt.Blend.PREMUL == 2
	assert bt.Blend.ADDITIVE == 3
	assert (bt.GFX_COLOR_MASK_BITS << 8) == agfx.AMD_GFX_DRAW_COLOR_BITS
	assert bt.GFX_EQUATION_MIN == 0
	assert bt.GFX_EQUATION_MAX == 1
	assert bt.GFX_EQUATION_SUBTRACT == 2
	assert bt.GFX_EQUATION_REVERSE_SUBTRACT == 3
	assert bt.COMBINE_SHIFT == ag3d.CB_BLEND0_CONTROL_COLOR_COMB_FCN_SHIFT
	assert bt.DEST_FACTOR_SHIFT == ag3d.CB_BLEND0_CONTROL_COLOR_DESTBLEND_SHIFT
	assert bt.ALPHA_SHIFT == ag3d.CB_BLEND0_CONTROL_ALPHA_SRCBLEND_SHIFT
	assert bt.FACTOR_ONE_MINUS_CONSTANT_COLOR == bt.FACTOR_CONSTANT_COLOR + 1
	assert bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA == bt.FACTOR_CONSTANT_ALPHA + 1
	assert bt.LOGIC_COPY * 17 == ag3d.ROP3_COPY
	assert bt.LOGIC_XOR * 17 == ag3d.ROP3_XOR
	assert bt.Format.BGRA8 == bt.Format.RGBA8 + 1
	_PIPELINE_FLAGS = agfx.AMD_GFX_DRAW_EQUATION | agfx.AMD_GFX_DRAW_COLOR_BITS | gt.GPU_PASS_BLEND_PREMUL | gt.GPU_PASS_BLEND_ADDITIVE | gt.GPU_PASS_DEPTH_NO_WRITE | gt.GPU_PASS_PS_MULTI_BUF | gt.GPU_PASS_REVZ | gt.GPU_PASS_KILL_ENABLE | agfx.AMD_GFX_DRAW_BLEND_ALPHA | agfx.AMD_GFX_DRAW_VRS_2X2
	SHADER_SLAB_BYTES = 2 * 1024 * 1024
	SHADER_CODE_CEIL  = 1536 * 1024 // Lower 1.5 MiB for shader binaries; top 512 KiB is push-constant ring
	PUSH_RING_OFF     = 1536 * 1024
	PUSH_RING_MASK    = 2047        // 2,048 x 256 B wrapping slots = 512 KiB
	PIPE_COMPUTE = 1
	PIPE_GFX = 2

	// Blend modes 0..7 index the preset tables. Logic applies to the entire pass.
	_CUSTOM = 8
	_LOGIC = 9
	_KEEP_DESTINATION = 10
	CB_BLEND_RED = 0x28414 // GFX10.3: four consecutive RGBA float registers

	// Resident AMD compute or 3D graphics pipeline record
	struct AmdPipe, layout=c
		gpipe: gt.GpuPipeline // +0..87 (88B; compute GpuPipeline or VS code_buf/meta)
		fs_va: u64            // +88    FS machine code GPU VA
		fs_vgprs: u32         // +96    FS FULLREGS
		vs_params: u32        // +100   VS CONSTVEC4S (1..4 param exports = up to 16 scalar varyings)
		cull: u8              // +104   GPU_CULL_*
		depth_clamp: u8
		line_width: u16       // PA_SU_LINE_CNTL; zero skips the register on non-lines
		pass_flags: u32       // +108   blend, depth-write & VRS rate GPU_PASS_* / AMD_GFX_DRAW_* bits
		vb_stride: u32        // +112   bytes per vertex
		blends: u32           // +116   one mode nibble per MRT starting at MRT0
		kind: u32             // +120   PIPE_COMPUTE or PIPE_GFX
		depth_cmp: u8         // +124   GFX10 FRAG_* (0..7; default FRAG_LESS=1)
		topology: u8          // +125   GFX10 DI_PT_* (default DI_PT_TRILIST=4)
		write_mask_hi: u16    // +126   write-disable nibbles for MRT4..7
		depth_bias_const: u32 // +128   f32 polygon offset constant
		depth_bias_slope: u32 // +132   f32 polygon offset slope factor
		color_control: u32[8] // +136   CB_BLENDn_CONTROL or logic CB_COLOR_CONTROL in slot 0
		blend_opt: u32[8]     // +168   SX_MRTn_BLEND_OPT
		color_formats: u64    // +200   selector + 1 per MRT, zero for unused
		constants: f32[4]
		uses_constants: u32
		raster: u32
		dual_source: u8
		cs_flags: u8
		stencil_depth: u32
		stencil_control: u32
		stencil_masks: u32[2]
	end
	assert AmdPipe.SIZE == 256
	assert AmdPipe.fs_va == 88
	assert AmdPipe.kind == 120
	assert AmdPipe.depth_cmp == 124
	assert AmdPipe.depth_bias_const == 128
	assert AmdPipe.depth_bias_slope == 132

	// GFX10.3 polygon offset context registers (not emitted by gpu-specgen table)
	PA_SU_LINE_CNTL = 0x28a08
	PA_SU_POLY_OFFSET_DB_FMT_CNTL = 0x28b78
	PA_SU_POLY_OFFSET_CLAMP = 0x28b7c
	PA_SU_POLY_OFFSET_FRONT_SCALE = 0x28b80
	PA_SU_POLY_OFFSET_FRONT_OFFSET = 0x28b84
	PA_SU_POLY_OFFSET_BACK_SCALE = 0x28b88
	PA_SU_POLY_OFFSET_BACK_OFFSET = 0x28b8c
	POLY_OFFSET_DB_FMT_Z32F = 0x1e9 // NEG_NUM_DB_BITS(-23) | DB_IS_FLOAT_FMT(1)

	// Pass-scoped MRT 1..7 attachment descriptor (32 bytes)
	struct AmdMrtSlot, layout=c
		gpu_va: u64           // +0
		width: u32            // +8
		height: u32           // +12
		pitch: u32            // +16
		format: u32           // +20
		_pad: u64             // +24
	end
	assert AmdMrtSlot.SIZE == 32
	assert AmdMrtSlot.height == AmdMrtSlot.width + 4
	assert bt.ResSlot.h == bt.ResSlot.w + 4
	assert gt.GpuRenderPass.height == gt.GpuRenderPass.width + 4

	// Caller-owned AMD driver state carved from DeviceDesc.mem
	struct AmdState, layout=c
		res_tbl: bt.ResTable        // +0..31    (32B)
		amd_dev: amd.GpuDevice      // +32..247  (216B)
		shader_slab: gt.GpuSlab     // +248..295 (48B)
		shader_arena: gt.GpuArena   // +296..343 (48B)
		cur_pass: gt.GpuRenderPass  // +344..471 (128B)
		pipes_ptr: u64              // +472      caller-sized AmdPipe[pipe_cap]
		pipe_cap: u32               // +480
		pipe_next: u32              // +484
		pass_started: u32           // +488
		cur_queue: u32              // +492
		vs_unif_va: u64             // +496
		fs_unif_va: u64             // +504
		node_index: u32             // +512
		adapter_flags: u32          // +516 device-specific capabilities
		bound_ap: u64               // +520      pass-scoped cached AmdPipe*
		bound_vb_va: u64            // +528      pass-scoped cached VB GPU VA
		bound_tex_va: u64           // +536      pass-scoped cached FS tex table VA
		bound_vs_unif_va: u64       // +544      pass-scoped cached VS uniform VA
		bound_fs_unif_va: u64       // +552      pass-scoped cached FS uniform VA
		bound_vb_stride: u32        // +560      pass-scoped cached VB stride
		bound_idx_type: u32         // +564      pass-scoped cached index type (0/1/2/3)
		has_custom_vp: u32          // +568      1 if bf.viewport() set a custom viewport in pass
		pass_export_bo: u32         // +572      GEM BO handle of exportable color[0] for implicit sync
		cur_vp: gt.GpuViewport      // +576..591 (16B) active pass viewport
		mmu: pm4v.Pm4MmuTable       // +592..607 (16B) virtual GPU MMU shadow table
		faults: AmdFaults           // +608..655 (48B) VAPOR fault-injection & recovery telemetry
		push_cursor: u32            // +656      wrapping slot index [0..2047] into shader_slab top 512 KiB
		has_custom_sc: u32          // +660      1 if bf.scissor() set a custom scissor in pass
		cur_sc: bt.Rect             // +664..679 (16B) active pass scissor
		pass_color_count: u32       // +680      0..8 color attachments in current pass
		mrt0_format: u32            // +684      bt.Format of color[0]
		mrts: AmdMrtSlot[7]         // +688..911 MRT 1..7 descriptors
		bound_instances: u32        // +912      pass-scoped cached PKT3_NUM_INSTANCES (1 after begin_pass, 0 after indirect)
		color_formats: u64          // +920      Same encoding as AmdPipe.color_formats
		cs_buf_va: u64[4]           // +928..959 last compute s[0:7] buffer VAs for dispatch_indirect
		cs_push: u32[32]            // +960..1087 compute push constants (s[8:15] inline + extended ring)
		vs_buf_va: u64              // +1088     VS storage buffer 0 GPU VA (Stage.VS_BUF -> SPI_SHADER_USER_DATA_VS_8..9)
		bound_vs_buf_va: u64        // +1096     pass-scoped cached VS storage buffer 0 GPU VA
		stencil_va: u64
		stencil_clear: u32
	end
	assert AmdState.SIZE == 1120
	assert AmdState.SIZE <= 4096
	assert AmdState.amd_dev == 32
	assert AmdState.shader_slab == 248
	assert AmdState.cur_pass == 344
	assert AmdState.pipes_ptr == 472
	assert AmdState.mmu == 592
	assert AmdState.faults == 608
	assert AmdState.push_cursor == 656
	assert AmdState.mrts == 688
	assert AmdState.bound_instances == 912
	assert AmdState.cs_buf_va == 928
	assert AmdState.cs_push == 960
	assert AmdState.vs_buf_va == 1088
	assert AmdState.bound_vs_buf_va == 1096
end

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function get_ops(out_ops: *bt.DriverOps)
contract get_ops
	inputs    abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function open(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 2048
	stack_net 0
end

// hydro: function close(dev: *bt.Device): i32
contract close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function caps(dev: *const bt.Device, out_caps: *bt.Caps): i32
contract caps
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function export_dmabuf(dev: *bt.Device, slab: *const bt.Slab, out_fd: *i32): i32
contract export_dmabuf
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function faults_ptr(dev: *bt.Device): *AmdFaults
contract faults_ptr
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function hw_exec_state(dev: *bt.Device): i32
contract hw_exec_state
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function recover(dev: *bt.Device): i32
contract recover
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

if_abi linux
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
		stack_max 256
		stack_net 0
	end

	contract sync_host
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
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
		stack_max 352
		stack_net 0
	end

	contract new_texture
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract free_texture
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 352
		stack_net 0
	end

	contract _amd_lower_ir
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 4096
		stack_net 0
	end

	contract new_compute
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 4608
		stack_net 0
	end

	contract new_gfx
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 4608
		stack_net 0
	end

	contract free_pipeline
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 160
		stack_net 0
	end

	contract begin
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 160
		stack_net 0
	end

	contract finish
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract bind
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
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
		stack_max 384
		stack_net 0
	end

	contract viewport
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract scissor
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract draw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract draw_indirect
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract end_pass
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 576
		stack_net 0
	end

	contract dispatch_indirect
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract copy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract barrier
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract timestamp
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract submit
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end

	contract submit_batch
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end

	contract wait
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract poll
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _custom_blend
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _fmt_to_swap
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _clear_attachment
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 272
		stack_net 0
	end

	contract _clear_word
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	contract _f32_mul16
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.ret0, flags
		stack_max 0
		stack_net 0
	end

	contract _cb_load
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _cb_store
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _resolve_push_va
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract _emit_vertex_base
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract _emit_scissor_regs
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract _emit_pass_overrides
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 272
		stack_net 0
	end

	contract _emit_dma_copy
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract _patch_cs_indirect_mec
		inputs    abi.arg0
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.ret0, flags
		stack_max 0
		stack_net 0
	end
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

if_abi linux

	// First f32 at each byte transition: ceil_f32(sRGB_decode((i+0.5)/255))
	// and ceil_f32((i+0.5)/127) for signed magnitudes.
	align 4
	_clear_srgb:
		dword 0x391f22b4, 0x39eeb40e, 0x3a46eb61, 0x3a8b3e5e, 0x3ab3070b, 0x3adacfb8, 0x3b014c33, 0x3b153089
		dword 0x3b2914df, 0x3b3cf936, 0x3b50f2d1, 0x3b65fb9b, 0x3b7c3403, 0x3b89d060, 0x3b962333, 0x3ba314bd
		dword 0x3bb0a731, 0x3bbedcb7, 0x3bcdb76d, 0x3bdd3967, 0x3bed64af, 0x3bfe3b46, 0x3c07df91, 0x3c10f91b
		dword 0x3c1a6b32, 0x3c2436c8, 0x3c2e5cc7, 0x3c38de1a, 0x3c43bba4, 0x3c4ef648, 0x3c5a8ee4, 0x3c668654
		dword 0x3c72dd71, 0x3c7f950f, 0x3c865702, 0x3c8d148f, 0x3c940396, 0x3c9b247c, 0x3ca277a6, 0x3ca9fd78
		dword 0x3cb1b653, 0x3cb9a298, 0x3cc1c2a9, 0x3cca16e3, 0x3cd29fa4, 0x3cdb5d4b, 0x3ce45032, 0x3ced78b5
		dword 0x3cf6d72e, 0x3d0035fc, 0x3d051bb4, 0x3d0a1cec, 0x3d0f39d0, 0x3d14728a, 0x3d19c745, 0x3d1f382c
		dword 0x3d24c567, 0x3d2a6f22, 0x3d303584, 0x3d3618b7, 0x3d3c18e4, 0x3d423632, 0x3d4870ca, 0x3d4ec8d2
		dword 0x3d553e73, 0x3d5bd1d3, 0x3d628318, 0x3d69526a, 0x3d703fee, 0x3d774bca, 0x3d7e7624, 0x3d82df90
		dword 0x3d869372, 0x3d8a56cb, 0x3d8e29ab, 0x3d920c27, 0x3d95fe4f, 0x3d9a0035, 0x3d9e11ec, 0x3da23384
		dword 0x3da66510, 0x3daaa6a0, 0x3daef847, 0x3db35a15, 0x3db7cc1b, 0x3dbc4e6b, 0x3dc0e114, 0x3dc58429
		dword 0x3dca37b9, 0x3dcefbd6, 0x3dd3d08f, 0x3dd8b5f5, 0x3dddac19, 0x3de2b30a, 0x3de7cad9, 0x3decf395
		dword 0x3df22d50, 0x3df77817, 0x3dfcd3fc, 0x3e012087, 0x3e03dfae, 0x3e06a77b, 0x3e0977f6, 0x3e0c5126
		dword 0x3e0f3314, 0x3e121dc5, 0x3e151143, 0x3e180d95, 0x3e1b12c2, 0x3e1e20d1, 0x3e2137cb, 0x3e2457b6
		dword 0x3e278099, 0x3e2ab27d, 0x3e2ded68, 0x3e313161, 0x3e347e70, 0x3e37d49c, 0x3e3b33ec, 0x3e3e9c67
		dword 0x3e420e15, 0x3e4588fb, 0x3e490d22, 0x3e4c9a90, 0x3e50314c, 0x3e53d15d, 0x3e577aca, 0x3e5b2d9a
		dword 0x3e5ee9d4, 0x3e62af7e, 0x3e667e9f, 0x3e6a573e, 0x3e6e3962, 0x3e722511, 0x3e761a52, 0x3e7a192c
		dword 0x3e7e21a5, 0x3e8119e2, 0x3e8327c7, 0x3e853a86, 0x3e875222, 0x3e896e9d, 0x3e8b8ffc, 0x3e8db641
		dword 0x3e8fe170, 0x3e92118b, 0x3e944696, 0x3e968095, 0x3e98bf89, 0x3e9b0377, 0x3e9d4c62, 0x3e9f9a4c
		dword 0x3ea1ed38, 0x3ea4452b, 0x3ea6a226, 0x3ea9042e, 0x3eab6b44, 0x3eadd76d, 0x3eb048aa, 0x3eb2bf00
		dword 0x3eb53a71, 0x3eb7bb00, 0x3eba40b1, 0x3ebccb85, 0x3ebf5b81, 0x3ec1f0a7, 0x3ec48af9, 0x3ec72a7c
		dword 0x3ec9cf32, 0x3ecc791e, 0x3ecf2842, 0x3ed1dca2, 0x3ed49641, 0x3ed75521, 0x3eda1946, 0x3edce2b2
		dword 0x3edfb168, 0x3ee2856a, 0x3ee55ebd, 0x3ee83d63, 0x3eeb215d, 0x3eee0ab1, 0x3ef0f95f, 0x3ef3ed6b
		dword 0x3ef6e6d8, 0x3ef9e5a8, 0x3efce9de, 0x3efff37e, 0x3f018145, 0x3f030b82, 0x3f049877, 0x3f062827
		dword 0x3f07ba92, 0x3f094fb9, 0x3f0ae79f, 0x3f0c8244, 0x3f0e1faa, 0x3f0fbfd2, 0x3f1162be, 0x3f13086e
		dword 0x3f14b0e4, 0x3f165c22, 0x3f180a29, 0x3f19bafa, 0x3f1b6e96, 0x3f1d24ff, 0x3f1ede36, 0x3f209a3c
		dword 0x3f225913, 0x3f241abc, 0x3f25df38, 0x3f27a689, 0x3f2970af, 0x3f2b3dad, 0x3f2d0d83, 0x3f2ee032
		dword 0x3f30b5bd, 0x3f328e24, 0x3f346968, 0x3f36478b, 0x3f38288f, 0x3f3a0c73, 0x3f3bf33a, 0x3f3ddce5
		dword 0x3f3fc975, 0x3f41b8eb, 0x3f43ab48, 0x3f45a08f, 0x3f4798bf, 0x3f4993db, 0x3f4b91e3, 0x3f4d92d8
		dword 0x3f4f96bd, 0x3f519d92, 0x3f53a758, 0x3f55b411, 0x3f57c3be, 0x3f59d65f, 0x3f5bebf7, 0x3f5e0486
		dword 0x3f60200e, 0x3f623e90, 0x3f64600c, 0x3f668485, 0x3f68abfb, 0x3f6ad670, 0x3f6d03e5, 0x3f6f345a
		dword 0x3f7167d2, 0x3f739e4d, 0x3f75d7cc, 0x3f781451, 0x3f7a53dd, 0x3f7c9671, 0x3f7edc0e
	_clear_snorm:
		dword 0x3b810205, 0x3c418307, 0x3ca14286, 0x3ce1c388, 0x3d112245, 0x3d3162c6, 0x3d51a347, 0x3d71e3c8
		dword 0x3d891225, 0x3d993265, 0x3da952a6, 0x3db972e6, 0x3dc99327, 0x3dd9b367, 0x3de9d3a8, 0x3df9f3e8
		dword 0x3e050a15, 0x3e0d1a35, 0x3e152a55, 0x3e1d3a75, 0x3e254a96, 0x3e2d5ab6, 0x3e356ad6, 0x3e3d7af6
		dword 0x3e458b17, 0x3e4d9b37, 0x3e55ab57, 0x3e5dbb77, 0x3e65cb98, 0x3e6ddbb8, 0x3e75ebd8, 0x3e7dfbf8
		dword 0x3e83060d, 0x3e870e1d, 0x3e8b162d, 0x3e8f1e3d, 0x3e93264d, 0x3e972e5d, 0x3e9b366d, 0x3e9f3e7d
		dword 0x3ea3468e, 0x3ea74e9e, 0x3eab56ae, 0x3eaf5ebe, 0x3eb366ce, 0x3eb76ede, 0x3ebb76ee, 0x3ebf7efe
		dword 0x3ec3870f, 0x3ec78f1f, 0x3ecb972f, 0x3ecf9f3f, 0x3ed3a74f, 0x3ed7af5f, 0x3edbb76f, 0x3edfbf7f
		dword 0x3ee3c790, 0x3ee7cfa0, 0x3eebd7b0, 0x3eefdfc0, 0x3ef3e7d0, 0x3ef7efe0, 0x3efbf7f0, 0x3f000000
		dword 0x3f020409, 0x3f040811, 0x3f060c19, 0x3f081021, 0x3f0a1429, 0x3f0c1831, 0x3f0e1c39, 0x3f102041
		dword 0x3f122449, 0x3f142851, 0x3f162c59, 0x3f183061, 0x3f1a3469, 0x3f1c3871, 0x3f1e3c79, 0x3f204082
		dword 0x3f22448a, 0x3f244892, 0x3f264c9a, 0x3f2850a2, 0x3f2a54aa, 0x3f2c58b2, 0x3f2e5cba, 0x3f3060c2
		dword 0x3f3264ca, 0x3f3468d2, 0x3f366cda, 0x3f3870e2, 0x3f3a74ea, 0x3f3c78f2, 0x3f3e7cfa, 0x3f408103
		dword 0x3f42850b, 0x3f448913, 0x3f468d1b, 0x3f489123, 0x3f4a952b, 0x3f4c9933, 0x3f4e9d3b, 0x3f50a143
		dword 0x3f52a54b, 0x3f54a953, 0x3f56ad5b, 0x3f58b163, 0x3f5ab56b, 0x3f5cb973, 0x3f5ebd7b, 0x3f60c184
		dword 0x3f62c58c, 0x3f64c994, 0x3f66cd9c, 0x3f68d1a4, 0x3f6ad5ac, 0x3f6cd9b4, 0x3f6eddbc, 0x3f70e1c4
		dword 0x3f72e5cc, 0x3f74e9d4, 0x3f76eddc, 0x3f78f1e4, 0x3f7af5ec, 0x3f7cf9f4, 0x3f7efdfc

		// (pipeline + 4 * slot, word, extended: 0 shared, 1 slot, 2 single MRT0)
		// -> uses constants (0/1) or INVALID.
		// MIN/MAX ignore factors; RB+ uses the CB combine code plus one.
	_custom_blend:
		do
			let ap @ abi.arg5, word_in @ abi.arg1, control @ abi.arg2, opt @ abi.arg3, remaining @ abi.arg4
			let half_in @ abi.t0, result @ abi.ret0, input_pipe @ abi.arg0
			let extended @ abi.t1
			ap := input_pipe
			extended := control
			// Each byte starts with a factor. Only source bytes may carry operation bits.
			movi @result:32, 0xe000e000
			result:32 &= word_in:32
			if result:32 ~= 0 then
				goto .invalid
			end
			control:32 = word_in:32
			while control:32 ~= 0 do
				result:32 = control:32
				result:32 &= 31
				if result:32 >u bt.FACTOR_SRC_ALPHA_SATURATE then
					if extended == 0 then
						goto .invalid
					end
					if result:32 <u bt.FACTOR_CONSTANT_COLOR then
						goto .invalid
					elseif result:32 >u bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA then
						goto .invalid
					end
					result:32 -= bt.FACTOR_SRC1_COLOR
					if result:32 <=u 3 then
						if extended ~= 2 then
							goto .invalid
						end
						result = 1
						mem8[ap + AmdPipe.dual_source] = result
					end
				end
				control:32 >>= 8
			end
			opt = 0
			remaining = 2
			while remaining ~= 0 do
				half_in:32 = word_in:32
				half_in:32 >>= bt.ALPHA_SHIFT
				word_in:32 <<= bt.ALPHA_SHIFT
				result:32 = half_in:32
				result:32 >>= bt.COMBINE_SHIFT
				result:32 &= 7
				if result:32 >u bt.COMBINE_REVERSE_SUBTRACT then
					goto .invalid
				end
				if result:32 == bt.COMBINE_MIN then
					half_in = (bt.COMBINE_MIN << bt.COMBINE_SHIFT) | (bt.FACTOR_ONE << bt.DEST_FACTOR_SHIFT) | bt.FACTOR_ONE
				elseif result:32 == bt.COMBINE_MAX then
					half_in = (bt.COMBINE_MAX << bt.COMBINE_SHIFT) | (bt.FACTOR_ONE << bt.DEST_FACTOR_SHIFT) | bt.FACTOR_ONE
				end
				control:32 <<= 16
				control:32 |= half_in:32
				result:32 += 1
				result:32 <<= 8
				result:32 += 0x77
				opt:32 <<= 16
				opt:32 |= result:32
				remaining -= 1
			end
			movi @result:32, ag3d.CB_BLEND0_CONTROL_ENABLE_MASK | ag3d.CB_BLEND0_CONTROL_SEPARATE_ALPHA_BLEND_MASK
			control:32 |= result:32
			mem32[ap + AmdPipe.color_control] = control:32
			mem32[ap + AmdPipe.blend_opt] = opt:32
			// Inspect the normalized word: MIN/MAX never consume constants.
			while control:32 ~= 0 do
				result:32 = control:32
				result:32 &= 31
				result:32 -= bt.FACTOR_CONSTANT_COLOR
				if result:32 <=u 1 then
					result = 1
					ret
				end
				result:32 -= (bt.FACTOR_CONSTANT_ALPHA - bt.FACTOR_CONSTANT_COLOR)
				if result:32 <=u 1 then
					result = 1
					ret
				end
				control:32 >>= 8
			end
			result = 0
			ret
			.invalid:
			result = bt.Status.INVALID
			ret
		end

	_fmt_to_swap:
		do
			let fmt @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			t0:32 = fmt:32
			r0 = bt.Status.UNSUPPORTED
			match t0
				when bt.Format.RGBA8 then
					r0 = gt.GPU_COLOR_RGBA8
				when bt.Format.BGRA8 then
					r0 = gt.GPU_COLOR_BGRA8
				when bt.Format.RGBA16F then
					r0 = gt.GPU_COLOR_RGBA16F
				when bt.Format.R32U then
					r0 = gt.GPU_COLOR_R32_UINT
				when bt.Format.R32F then
					r0 = agfx.AMD_GFX_COLOR_R32F
				when bt.Format.RGBA32F then
					r0 = agfx.AMD_GFX_COLOR_RGBA32F
				when bt.Format.RG16F then
					r0 = agfx.AMD_GFX_COLOR_RG16F
				when bt.Format.R8 then
					r0 = agfx.AMD_GFX_COLOR_R8
				when bt.Format.RGBA8_SRGB then
					r0 = agfx.AMD_GFX_COLOR_RGBA8_SRGB
				when bt.Format.RGBA8_SNORM then
					r0 = agfx.AMD_GFX_COLOR_RGBA8_SNORM
				when bt.Format.RGB10A2 then
					r0 = agfx.AMD_GFX_COLOR_RGB10A2
				when bt.Format.R11G11B10F then
					r0 = agfx.AMD_GFX_COLOR_R11G11B10F
			end
			ret
		end

	// CP DMA repeats one dword. Keep successful words zero-extended, errors signed.
	_clear_word:
		do
			let input @ abi.arg0, att @ abi.arg1, index @ abi.arg2
			let low @ abi.arg4, high @ abi.arg5, value @ abi.t0, mid @ abi.t1, result @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				let table @ abi.s0, fmt @ abi.s1
				fmt:32 = input:32
				if fmt:32 == bt.Format.RGBA32F then
					result:32 = mem32[att + bt.Attach.clear_r]
					value:32 = mem32[att + bt.Attach.clear_g]
					if value:32 ~= result:32 then
						goto .unsupported
					end
					value:32 = mem32[att + bt.Attach.clear_b]
					if value:32 ~= result:32 then
						goto .unsupported
					end
					value:32 = mem32[att + bt.Attach.clear_a]
					if value:32 ~= result:32 then
						goto .unsupported
					end
				elseif fmt:32 == bt.Format.RGBA16F then
					table := att
					input:32 = mem32[table + bt.Attach.clear_r]
					att:32 = mem32[table + bt.Attach.clear_g]
					invoke half.f16_pack2
					fmt:32 = result:32
					input:32 = mem32[table + bt.Attach.clear_b]
					att:32 = mem32[table + bt.Attach.clear_a]
					invoke half.f16_pack2
					if result:32 ~= fmt:32 then
						goto .unsupported
					end
				elseif fmt:32 == bt.Format.R8 then
					input:32 = mem32[att + bt.Attach.clear_r]
					invoke core._f32_unorm8
					movi @value:32, 0x01010101
					result:32 *= value:32
				elseif fmt:32 == bt.Format.RG16F then
					input:32 = mem32[att + bt.Attach.clear_r]
					att:32 = mem32[att + bt.Attach.clear_g]
					invoke half.f16_pack2
				elseif fmt:32 == bt.Format.RGB10A2 then
					// Exact significand product, rounded half up like core._f32_unorm8.
					let shift @ abi.arg3
					result = 0
					index = bt.Attach.clear_a
					high = 3
					.unorm_channel:
					value:32 = mem32[att + index]
					low = value
					low >>= 23
					movi @mid:32, 0x7f800000
					if value >u mid then
						value = 0
					elseif low >=u 127 then
						value = high
					elseif low <u 116 then
						value = 0
					else
						value &= 0x7fffff
						value |= 0x800000
						value *= high
						shift = 149
						shift -= low
						value >>= shift
						value += 1
						value >>= 1
					end
					result:32 <<= 10
					result:32 |= value:32
					high = 1023
					index -= 4
					if index >=u bt.Attach.clear_r then
						goto .unorm_channel
					end
				elseif fmt:32 == bt.Format.R11G11B10F then
					// B has five fraction bits, G and R six. Round directly from f32
					// to avoid double rounding through binary16.
					let shift @ abi.arg3
					result = 0
					index = bt.Attach.clear_b
					.float_channel:
					value:32 = mem32[att + index]
					low = value
					low &= 0x7fffffff
					movi @mid:32, 0x7f800000
					shift = 17
					if index == bt.Attach.clear_b then
						shift = 18
					end
					if low >u mid then
						movi @value, (31 << 23) | (1 << 22) // canonical quiet NaN
					elseif value >u mid then
						value = 0
					elseif value == mid then
						movi @value, 31 << 23 // positive infinity
					else
						low >>= 23
						if low <u 106 then
							value = 0
						elseif low <u 113 then
							value &= 0x7fffff
							value |= 0x800000
							shift += 113
							shift -= low
						else
							movi @mid, 112 << 23
							value -= mid
						end
						// Add half an ulp minus one plus the retained parity bit.
						low = value
						low >>= shift
						low &= 1
						high = 1
						high <<= shift
						high >>= 1
						high -= 1
						value += low
						value += high
						movi @mid, (31 << 23) - 1 // saturate finite overflow
						if value >u mid then
							value = mid
						end
					end
					value >>= shift
					result:32 <<= 11
					result:32 |= value:32
					index -= 4
					if index >=u bt.Attach.clear_r then
						goto .float_channel
					end
				elseif fmt:32 == bt.Format.RGBA8_SRGB then
					let packed @ abi.arg3
					table := att
					input:32 = mem32[att + bt.Attach.clear_a]
					invoke core._f32_unorm8
					att := table
					packed:32 = result:32
					index = bt.Attach.clear_b
					addr.near @table, _clear_srgb
					goto .channel
				elseif fmt:32 == bt.Format.RGBA8_SNORM then
					let packed @ abi.arg3
					packed = 0
					index = bt.Attach.clear_a
					addr.near @table, _clear_snorm
					.channel:
					value:32 = mem32[att + index]
					low = 0
					high = 255
					if fmt:32 == bt.Format.RGBA8_SNORM then
						value:32 &= 0x7fffffff
						high = 127
					end
					movi @mid:32, 0x7f800000
					if value:32 <=u mid:32 then
						while low <u high do
							mid = low
							mid += high
							mid >>= 1
							result = mid
							result <<= 2
							result:32 = mem32[table + result]
							if value:32 <u result:32 then
								high = mid
							else
								low = mid
								low += 1
							end
						end
					end
					value:32 = mem32[att + index]
					if value:32 <s 0 then
						result = 0
						result -= low
						low:32 = result:32
						low:32 &= 255
					end
					packed:32 <<= 8
					packed:32 |= low:32
					index -= 4
					if index >=u bt.Attach.clear_r then
						goto .channel
					end
					result:32 = packed:32
				else
					invoke core.pack_clear_color
				end
				goto .done
				.unsupported:
				result = bt.Status.UNSUPPORTED
				.done:
			end
			ret
		end

	// The caller commits the cursor only after validating the entire pass.
	_clear_attachment:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, fmt @ abi.arg4
			let cb @ abi.s0, base @ abi.s1, bytes @ abi.s2, written @ abi.s3, pixel @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, result @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: apm4.AmdPm4Stream), align 16
				cb := a0
				base := a1
				bytes := a2
				pixel := a3
				written:32 = fmt:32
				if fmt:32 == bt.Format.D32F_S8 then
					movi @result:32, 0x01010101
					result:32 *= pixel:32
				else
					a0:32 = fmt:32
					a1 := pixel
					invoke _clear_word
				end
				if result >=s 0 then
					a3:32 = result:32
					t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
					mem64[stack + frame.stream + apm4.AmdPm4Stream.base] = t0
					t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
					t0 >>= 2
					mem64[stack + frame.stream + apm4.AmdPm4Stream.dwords] = t0
					t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
					t0 >>= 2
					mem64[stack + frame.stream + apm4.AmdPm4Stream.cap] = t0
					addr_stack @a0, frame.stream
					a1 := base
					a2 := bytes
					fmt = apm4r.PM4_SHADER_TYPE_GFX
					invoke apm4.emit_dma_fill32
					if result == 0 then
						result = bt.Status.OVERFLOW
						goto .done
					end
					t0 = mem64[stack + frame.stream + apm4.AmdPm4Stream.dwords]
					t0 <<= 2
					mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
					result = bt.Status.OK
					goto .done
				end

				// Seed 16 bytes in L2, then double with synchronized, non-overlapping copies.
				fmt:32 = written:32
				if bytes <u 16 then
					result = bt.Status.INVALID
					goto .done
				end
				written = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				written += 32
				if written >u t0 then
					result = bt.Status.OVERFLOW
					goto .done
				end
				t1 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				if t1 == 0 then
					result = bt.Status.INVALID
					goto .done
				end
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = written
				written += t1
				written -= 32
				movi @t0, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_WRITE_DATA << apm4r.PM4_OPCODE_SHIFT)
				mem32[written] = t0:32
				movi @t0, (apm4r.WRITE_DATA_DST_TC_L2 << apm4r.WRITE_DATA_DST_SEL_SHIFT) | apm4r.WRITE_DATA_WR_CONFIRM
				mem32[written + 4] = t0:32
				mem64[written + 8] = base
				if fmt:32 == bt.Format.RGBA16F then
					a0:32 = mem32[pixel + bt.Attach.clear_r]
					a1:32 = mem32[pixel + bt.Attach.clear_g]
					invoke half.f16_pack2
					mem32[written + 16] = result:32
					mem32[written + 24] = result:32
					a0:32 = mem32[pixel + bt.Attach.clear_b]
					a1:32 = mem32[pixel + bt.Attach.clear_a]
					invoke half.f16_pack2
					mem32[written + 20] = result:32
					mem32[written + 28] = result:32
				else
					t0 = mem64[pixel + bt.Attach.clear_r]
					mem64[written + 16] = t0
					t0 = mem64[pixel + bt.Attach.clear_b]
					mem64[written + 24] = t0
				end
				written = 16
				while written <u bytes do
					a0 := cb
					a1 := base
					a2 := base
					a2 += written
					a3 := bytes
					a3 -= written
					if a3 >u written then
						a3 := written
					end
					written += a3
					invoke _emit_dma_copy
					if result ~= bt.Status.OK then
						goto .done
					end
				end
				result = bt.Status.OK
				.done:
			end
			ret
		end

	// _f32_mul16(bits: arg0) -> ret0 exact f32(bits) * 16.0 via exponent adjustment
	_f32_mul16:
		do
			let x @ abi.arg0, tmp @ abi.arg1, r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			t0:32 = x:32
			t0:32 &= 0x80000000
			t1:32 = x:32
			t1:32 &= 0x7FFFFFFF
			if t1:32 == 0 then
				r0:32 = x:32
				ret
			end
			x:32 = t1:32
			x:32 >>= 23
			if x:32 == 0xFF then
				r0:32 = t0:32
				r0:32 |= t1:32
				ret
			end
			if x:32 == 0 then
				t1:32 <<= 4
				movi @tmp, 0x00800000
				if t1:32 >=u tmp:32 then
					x:32 = 1
					movi @tmp, 0x01000000
					while t1:32 >=u tmp:32 do
						t1:32 >>= 1
						x:32 += 1
					end
					movi @tmp, 0x007FFFFF
					t1:32 &= tmp:32
					x:32 <<= 23
					t1:32 |= x:32
				end
				r0:32 = t0:32
				r0:32 |= t1:32
				ret
			end
			if x:32 >=u 251 then
				movi @t1, 0x7F800000
				r0:32 = t0:32
				r0:32 |= t1:32
				ret
			end
			movi @r0, 0x02000000
			t1:32 += r0:32
			r0:32 = t0:32
			r0:32 |= t1:32
			ret
		end

	// _cb_load(cmd: arg0, out_cb: arg1) — copy bt.Cmd ring cursor into gt.GpuCmdBuf
	_cb_load:
		do
			let cmd @ abi.arg0, cb @ abi.arg1, t0 @ abi.t0
			t0 = mem64[cmd + bt.Cmd.ib_gpu_va]
			mem64[cb + gt.GpuCmdBuf.ib_gpu_va] = t0
			t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
			mem64[cb + gt.GpuCmdBuf.ib_cpu_va] = t0
			t0 = mem64[cmd + bt.Cmd.ib_cap]
			mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = t0
			t0 = mem64[cmd + bt.Cmd.cursor]
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			t0 = 0
			mem32[cb + gt.GpuCmdBuf.dispatch_count] = t0:32
			t0:32 = mem32[cmd + bt.Cmd.flags]
			mem32[cb + gt.GpuCmdBuf.flags] = t0:32
			t0:32 = mem32[cmd + bt.Cmd.err]
			mem32[cb + gt.GpuCmdBuf.err] = t0:32
			t0 = 0
			mem32[cb + gt.GpuCmdBuf._pad0] = t0:32
			ret
		end

	// _cb_store(cmd: arg0, cb: arg1) — sync updated cursor & sticky err back to bt.Cmd
	_cb_store:
		do
			let cmd @ abi.arg0, cb @ abi.arg1, t0 @ abi.t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			mem64[cmd + bt.Cmd.cursor] = t0
			t0:32 = mem32[cb + gt.GpuCmdBuf.err]
			mem32[cmd + bt.Cmd.err] = t0:32
			ret
		end

	// _resolve_push_va(st: arg0, ptr: arg1, bytes: arg2) -> gpu_va: ret0
	// Zero-copy if ptr is already a mapped GPU VA in st.mmu; otherwise stages into shader_slab push ring.
	_resolve_push_va:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0, ptr @ abi.s1, bytes @ abi.s2, off @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a1 == 0 then
					r0 = 0
					goto .done
				end
				st := a0
				ptr := a1
				bytes:32 = a2:32
				t0:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.count]
				if t0:32 >u 0 then
					a0 = st
					a0 += AmdState.mmu
					a1 := ptr
					a2 = 4
					a3 = 0
					invoke pm4v.mmu_lookup
					if r0 ~= 0 then
						r0 := ptr
						goto .done
					end
				end
				if bytes:32 == 0 then
					r0 := ptr
					goto .done
				end
				if bytes:32 >u 256 then
					bytes = 256
				end
				t0:32 = mem32[st + AmdState.push_cursor]
				t1:32 = t0:32
				t1:32 += 1
				movi @r0, PUSH_RING_MASK
				t1:32 &= r0:32
				mem32[st + AmdState.push_cursor] = t1:32
				off = t0
				off <<= 8
				movi @t1, PUSH_RING_OFF
				off += t1
				a0 = mem64[st + AmdState.shader_slab + gt.GpuSlab.cpu_va]
				a0 += off
				a1 := ptr
				a2:32 = bytes:32
				invoke core._copy
				r0 = mem64[st + AmdState.shader_slab + gt.GpuSlab.gpu_va]
				r0 += off
				.done:
			end
			ret
		end

	_emit_vertex_base:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cb @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				cb := a0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0
				a2 := a1
				movi @a1, ag3d.GE_INDX_OFFSET
				addr_stack @a0, frame.s
				invoke apm4.emit_set_uconfig_reg1
				if r0 ~= 0 then
					t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
					t0 <<= 2
					mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				end
			end
			ret
		end

	// _emit_scissor_regs(cb: arg0, sc: arg1) -> Status.OK (0) or Status.OVERFLOW
	_emit_scissor_regs:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cb @ abi.s0, sc @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(s: apm4.AmdPm4Stream), align 16
				cb := a0
				sc := a1
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				t0:32 = mem32[sc + bt.Rect.x]
				t1:32 = mem32[sc + bt.Rect.y]
				movi @r0, 0x7fff
				t0:32 &= r0:32
				t1:32 &= r0:32
				t1:32 <<= 16
				t0:32 |= t1:32
				movi @r0, 0x80000000
				t0:32 |= r0:32
				addr_stack @a0, frame.s
				movi @a1, ag3d.PA_SC_GENERIC_SCISSOR_TL
				a2:32 = t0:32
				invoke apm4.emit_set_context_reg1
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end

				t0:32 = mem32[sc + bt.Rect.x]
				t1:32 = mem32[sc + bt.Rect.w]
				t0:32 += t1:32
				t1:32 = mem32[sc + bt.Rect.y]
				r0:32 = mem32[sc + bt.Rect.h]
				t1:32 += r0:32
				movi @r0, 0x7fff
				t0:32 &= r0:32
				t1:32 &= r0:32
				t1:32 <<= 16
				t0:32 |= t1:32
				addr_stack @a0, frame.s
				movi @a1, ag3d.PA_SC_GENERIC_SCISSOR_BR
				a2:32 = t0:32
				invoke apm4.emit_set_context_reg1
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	_stencil_regs:
		dword pm4v.DB_STENCIL_READ_BASE, pm4v.DB_STENCIL_WRITE_BASE
		dword pm4v.DB_STENCIL_READ_BASE_HI, pm4v.DB_STENCIL_WRITE_BASE_HI
		dword 0x28028, ag3d.DB_STENCIL_INFO // DB_STENCIL_CLEAR, INFO
		dword 0x2842c, 0x28430, 0x28434 // CONTROL, REFMASK, REFMASK_BF

		// _emit_pass_overrides(cb: arg0, st: arg1, ap: arg2) -> Status.OK or Status.OVERFLOW
		// Emits non-default DB_DEPTH_CONTROL, VGT_PRIMITIVE_TYPE, MRT1..7 state, and custom scissor.
		// The default single-target pipeline needs no overrides.
	_emit_pass_overrides:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cb @ abi.s0, st @ abi.s1, ap @ abi.s2, idx @ abi.s3, mrt @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(s: apm4.AmdPm4Stream, col_fmt: u32, cb_mask: u32, down: u32, epsilon: u32, shift: u32, blends: u32, stencil: u32[9]), align 16
				cb := a0
				st := a1
				ap := a2

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				// The base bind disables stencil. Only opt-in pipelines override it.
				t0:32 = mem32[ap + AmdPipe.stencil_depth]
				if t0:32 ~= 0 then
					t0 = mem64[st + AmdState.stencil_va]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					addr_stack @mrt, frame.stencil
					t0 >>= 8
					mem32[mrt] = t0:32
					mem32[mrt + 4] = t0:32
					t0 >>= 32
					mem32[mrt + 8] = t0:32
					mem32[mrt + 12] = t0:32
					t0:32 = mem32[st + AmdState.stencil_clear]
					mem32[mrt + 16] = t0:32
					movi @t0:32, pm4v.S8_INFO
					mem32[mrt + 20] = t0:32
					t0:32 = mem32[ap + AmdPipe.stencil_control]
					mem32[mrt + 24] = t0:32
					t0 = mem64[ap + AmdPipe.stencil_masks]
					mem64[mrt + 28] = t0
					idx = 0
					while idx <u 9 do
						addr_stack @a0, frame.s
						addr.near @a1, _stencil_regs
						a1:32 = mem32[a1 + idx * 4]
						a2:32 = mem32[mrt + idx * 4]
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
						idx += 1
					end
				end
				t0 = mem64[st + AmdState.cur_pass + gt.GpuRenderPass.depth_gpu_va]
				if t0 ~= 0 then
					t1:32 = mem8[ap + AmdPipe.depth_cmp]
					t0:32 = mem32[ap + AmdPipe.stencil_depth]
					if t0:32 == 0 then
						if t1:32 == ag3d.FRAG_LESS then
							goto .depth_done
						end
					end
					t1:32 <<= ag3d.DB_DEPTH_CONTROL_ZFUNC_SHIFT
					t1:32 |= t0:32
					t1:32 |= ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK
					t0:32 = mem32[ap + AmdPipe.pass_flags]
					t0:32 &= gt.GPU_PASS_DEPTH_NO_WRITE
					if t0:32 == 0 then
						t1:32 |= ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK
					end
					addr_stack @a0, frame.s
					movi @a1, ag3d.DB_DEPTH_CONTROL
					a2:32 = t1:32
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				.depth_done:
				// 2. Primitive topology override when topology != DI_PT_TRILIST
				t0:32 = mem8[ap + AmdPipe.topology]
				if t0:32 ~= apm4r.DI_PT_TRILIST then
					addr_stack @a0, frame.s
					movi @a1, ag3d.VGT_PRIMITIVE_TYPE
					a2:32 = t0:32
					a3 = 1
					invoke apm4.emit_set_uconfig_reg_idx1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				t0:32 = mem32[ap + AmdPipe.uses_constants]
				if t0:32 ~= 0 then
					// One SET_CONTEXT_REG packet for all four channels.
					t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
					t1 = mem64[stack + frame.s + apm4.AmdPm4Stream.cap]
					a0 = t0
					a0 += 6
					if a0 >u t1 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = a0
					t1 = mem64[stack + frame.s + apm4.AmdPm4Stream.base]
					t0 <<= 2
					t1 += t0
					movi @a0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
					mem32[t1] = a0:32
					a0 = (CB_BLEND_RED - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
					mem32[t1 + 4] = a0:32
					a0 = mem64[ap + AmdPipe.constants]
					a1 = mem64[ap + AmdPipe.constants + 8]
					mem64[t1 + 8] = a0
					mem64[t1 + 16] = a1
				end

				// The base pass writes opaque MRT0 and ROP3_COPY on extended-mode binds.
				t0:32 = mem16[ap + AmdPipe.blends]
				t0:32 &= 15
				if t0:32 == _LOGIC then
					addr_stack @a0, frame.s
					movi @a1, ag3d.CB_COLOR_CONTROL
					a2:32 = mem32[ap + AmdPipe.color_control]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				elseif t0:32 == _CUSTOM then
					addr_stack @a0, frame.s
					movi @a1, ag3d.CB_BLEND0_CONTROL
					a2:32 = mem32[ap + AmdPipe.color_control]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, ag3d.SX_MRT0_BLEND_OPT
					a2:32 = mem32[ap + AmdPipe.blend_opt]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				// Dual source adds a shader export, not a second attachment.
				t0:32 = mem32[st + AmdState.pass_color_count]
				t1:32 = mem8[ap + AmdPipe.dual_source]
				t0:32 += t1:32
				if t0:32 >=u 2 then
					t0:32 = mem32[ap + AmdPipe.blends]
					t0:32 >>= 4
					mem32[stack + frame.blends] = t0:32
					// Program CB_COLOR{i}_* and CB_BLEND{i}_CONTROL for i = 1 ..< pass_color_count
					idx = 1
					.mrt_reg_lp:
					t0:32 = mem32[st + AmdState.pass_color_count]
					if idx:32 <u t0:32 then
						mrt = idx
						mrt -= 1
						mrt <<= 5
						mrt += st
						mrt += AmdState.mrts

						// CB_COLOR{i}_BASE (0x28c60 + i * 0x3c)
						t0 = idx
						t1 = 0x3c
						t0 *= t1
						movi @a1, ag3d.CB_COLOR0_BASE
						a1:32 += t0:32
						a2 = mem64[mrt + AmdMrtSlot.gpu_va]
						a2 >>= 8
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// CB_COLOR{i}_BASE_EXT (0x28e40 + i * 4)
						t0 = idx
						t0 <<= 2
						movi @a1, ag3d.CB_COLOR0_BASE_EXT
						a1:32 += t0:32
						a2 = mem64[mrt + AmdMrtSlot.gpu_va]
						a2 >>= 40
						a2:32 &= 0xff
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// CB_COLOR{i}_VIEW (0x28c6c + i * 0x3c) = 0
						t0 = idx
						t1 = 0x3c
						t0 *= t1
						movi @a1, ag3d.CB_COLOR0_VIEW
						a1:32 += t0:32
						a2 = 0
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// CB_COLOR{i}_ATTRIB (0x28c74 + i * 0x3c) = 0
						t0 = idx
						t1 = 0x3c
						t0 *= t1
						movi @a1, ag3d.CB_COLOR0_ATTRIB
						a1:32 += t0:32
						a2 = 0
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// CB_COLOR{i}_INFO (0x28c70 + i * 0x3c)
						t1 = st
						t1 += AmdState.color_formats
						t1:32 = mem8[t1 + idx]
						t1 -= 1
						t1 <<= 2
						addr.near @t0, agfx.color_fmt_info
						a2:32 = mem32[t0 + t1]
						t0 = idx
						t1 = 0x3c
						t0 *= t1
						movi @a1, ag3d.CB_COLOR0_INFO
						a1:32 += t0:32
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// CB_COLOR{i}_ATTRIB2 (0x28ec0 + i * 4): MIP0_WIDTH(pitch_px-1) | MIP0_HEIGHT(h-1)
						t0 = idx
						t0 <<= 2
						movi @a1, ag3d.CB_COLOR0_ATTRIB2
						a1:32 += t0:32
						a2:32 = mem32[mrt + AmdMrtSlot.pitch]
						if a2:32 ~= 0 then
							t1:32 = mem32[mrt + AmdMrtSlot.format]
							if t1:32 == bt.Format.RGBA16F then
								a2:32 >>= 3
							elseif t1:32 == bt.Format.RGBA32F then
								a2:32 >>= 4
							elseif t1:32 ~= bt.Format.R8 then
								a2:32 >>= 2
							end
						else
							a2:32 = mem32[mrt + AmdMrtSlot.width]
						end
						a2:32 -= 1
						a2:32 <<= ag3d.CB_COLOR0_ATTRIB2_MIP0_WIDTH_SHIFT
						t1:32 = mem32[mrt + AmdMrtSlot.height]
						t1:32 -= 1
						a2:32 |= t1:32
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// CB_COLOR{i}_ATTRIB3 (0x28ee0 + i * 4)
						t0 = idx
						t0 <<= 2
						movi @a1, ag3d.CB_COLOR0_ATTRIB3
						a1:32 += t0:32
						movi @a2, 1 | (apm4r.RADEON_RESOURCE_2D << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_TYPE_SHIFT) | (1 << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_LEVEL_SHIFT)
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// CB_COLOR{i}_DCC_CONTROL (0x28c78 + i * 0x3c) = 0
						t0 = idx
						t1 = 0x3c
						t0 *= t1
						movi @a1, ag3d.CB_COLOR0_DCC_CONTROL
						a1:32 += t0:32
						a2 = 0
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						t0 = idx
						t0 <<= 2
						movi @a1, ag3d.CB_BLEND0_CONTROL
						a1:32 += t0:32
						t0:32 = mem32[stack + frame.blends]
						t0:32 &= 15
						if t0:32 == _CUSTOM then
							t1 = ap
							t1 += AmdPipe.color_control
							a2:32 = mem32[t1 + idx * 4]
						else
							addr.near @t1, agfx.blend_control
							a2:32 = mem32[t1 + t0 * 4]
						end
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						// Reset both registers on switches back to opaque.
						t0 = idx
						t0 <<= 2
						movi @a1, ag3d.SX_MRT0_BLEND_OPT
						a1:32 += t0:32
						t0:32 = mem32[stack + frame.blends]
						t1:32 = t0:32
						t1:32 >>= 4
						mem32[stack + frame.blends] = t1:32
						t0:32 &= 15
						if t0:32 == _CUSTOM then
							t1 = ap
							t1 += AmdPipe.blend_opt
							a2:32 = mem32[t1 + idx * 4]
						else
							addr.near @t1, agfx.blend_opt
							a2:32 = mem32[t1 + t0 * 4]
						end
						addr_stack @a0, frame.s
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end

						idx:32 += 1
						goto .mrt_reg_lp
					end

					// Pack high to low so every slot costs one shift per register.
					idx:32 = mem32[st + AmdState.pass_color_count]
					a0 = 0
					a1 = 0
					a2 = 0
					a3 = 0
					while idx ~= 0 do
						idx -= 1
						t1 = st
						t1 += AmdState.color_formats
						t1:32 = mem8[t1 + idx]
						t1 -= 1
						t1 <<= 2
						addr.near @t0, agfx.color_fmt_spi
						t0:32 = mem32[t0 + t1]
						a0:32 <<= 4
						a0:32 |= t0:32
						addr.near @t0, agfx.color_fmt_chan
						t0:32 = mem32[t0 + t1]
						a1:32 <<= 4
						a1:32 |= t0:32
						addr.near @t0, agfx.color_fmt_down
						t0:32 = mem32[t0 + t1]
						a2:32 <<= 4
						a2:32 |= t0:32
						addr.near @t0, agfx.color_fmt_eps
						t0:32 = mem32[t0 + t1]
						a3:32 <<= 4
						a3:32 |= t0:32
					end
					t0:32 = mem8[ap + AmdPipe.dual_source]
					if t0:32 ~= 0 then
						t1:32 = a0:32
						t1:32 <<= 4
						a0:32 |= t1:32
						a2 = 0
						a3 = 0
					end
					mem32[stack + frame.col_fmt] = a0:32
					mem32[stack + frame.cb_mask] = a1:32
					mem32[stack + frame.down] = a2:32
					mem32[stack + frame.epsilon] = a3:32

					t0:32 = mem8[ap + AmdPipe.dual_source]
					if t0:32 ~= 0 then
						addr_stack @a0, frame.s
						movi @a1, ag3d.CB_COLOR_CONTROL
						movi @a2, (ag3d.CB_NORMAL << ag3d.CB_COLOR_CONTROL_MODE_SHIFT) | (ag3d.ROP3_COPY << ag3d.CB_COLOR_CONTROL_ROP3_SHIFT) | ag3d.CB_COLOR_CONTROL_DISABLE_DUAL_QUAD_MASK
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
						addr_stack @a0, frame.s
						movi @a1, ag3d.CB_COLOR0_INFO + 0x3c
						a2 = 0
						invoke apm4.emit_set_context_reg1
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
					end
					addr_stack @a0, frame.s
					movi @a1, ag3d.SPI_SHADER_COL_FORMAT
					a2:32 = mem32[stack + frame.col_fmt]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, ag3d.CB_TARGET_MASK
					a2:32 = mem32[stack + frame.cb_mask]
					t0:32 = mem32[ap + AmdPipe.pass_flags]
					t0:32 >>= agfx.AMD_GFX_DRAW_COLOR_SHIFT
					t1:32 = mem16[ap + AmdPipe.write_mask_hi]
					t1:32 <<= 16
					t0:32 |= t1:32
					movi @t1:32, 0xffffffff
					t0:32 ^= t1:32
					a2:32 &= t0:32
					t0:32 = mem8[ap + AmdPipe.dual_source]
					if t0:32 ~= 0 then
						t1:32 = a2:32
						t1:32 <<= 4
						a2:32 |= t1:32
					end
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, ag3d.CB_SHADER_MASK
					a2:32 = mem32[stack + frame.cb_mask]
					t0:32 = mem8[ap + AmdPipe.dual_source]
					if t0:32 ~= 0 then
						a2 = 0xff
					end
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, ag3d.SX_PS_DOWNCONVERT
					a2:32 = mem32[stack + frame.down]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, ag3d.SX_BLEND_OPT_EPSILON
					a2:32 = mem32[stack + frame.epsilon]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				// The base bind restores both clip planes and DB viewport clamping.
				t0:32 = mem8[ap + AmdPipe.depth_clamp]
				if t0:32 ~= 0 then
					addr_stack @a0, frame.s
					movi @a1, ag3d.PA_CL_CLIP_CNTL
					movi @a2, ag3d.PA_CL_CLIP_CNTL_DX_CLIP_SPACE_DEF_MASK | ag3d.PA_CL_CLIP_CNTL_DX_LINEAR_ATTR_CLIP_ENA_MASK | ag3d.PA_CL_CLIP_CNTL_ZCLIP_NEAR_DISABLE_MASK | ag3d.PA_CL_CLIP_CNTL_ZCLIP_FAR_DISABLE_MASK
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				a2:32 = mem16[ap + AmdPipe.line_width]
				if a2:32 ~= 0 then
					addr_stack @a0, frame.s
					movi @a1, PA_SU_LINE_CNTL
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end
				addr_stack @a0, frame.s
				movi @a1, ag3d.PA_SU_SC_MODE_CNTL
				a2:32 = mem32[ap + AmdPipe.raster]
				invoke apm4.emit_set_context_reg1
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end

				t0:32 = mem32[ap + AmdPipe.raster]
				t0:32 &= ag3d.PA_SU_SC_MODE_CNTL_POLY_OFFSET_FRONT_ENABLE_MASK
				if t0:32 ~= 0 then
					// Z32_FLOAT depth format: NEG_NUM_DB_BITS(-23) | DB_IS_FLOAT_FMT(1)
					addr_stack @a0, frame.s
					movi @a1, PA_SU_POLY_OFFSET_DB_FMT_CNTL
					movi @a2, POLY_OFFSET_DB_FMT_Z32F
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, PA_SU_POLY_OFFSET_CLAMP
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					// Hardware scale is slope * 16 (matches Vulkan/RADV/RadeonSI convention)
					a0:32 = mem32[ap + AmdPipe.depth_bias_slope]
					invoke _f32_mul16
					mem32[stack + frame.shift] = r0:32

					addr_stack @a0, frame.s
					movi @a1, PA_SU_POLY_OFFSET_FRONT_SCALE
					a2:32 = mem32[stack + frame.shift]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, PA_SU_POLY_OFFSET_FRONT_OFFSET
					a2:32 = mem32[ap + AmdPipe.depth_bias_const]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, PA_SU_POLY_OFFSET_BACK_SCALE
					a2:32 = mem32[stack + frame.shift]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.s
					movi @a1, PA_SU_POLY_OFFSET_BACK_OFFSET
					a2:32 = mem32[ap + AmdPipe.depth_bias_const]
					invoke apm4.emit_set_context_reg1
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0

				// 5. Re-apply custom scissor if caller invoked bf.scissor() in this pass
				t0:32 = mem32[st + AmdState.has_custom_sc]
				if t0:32 ~= 0 then
					a0 := cb
					a1 = st
					a1 += AmdState.cur_sc
					invoke _emit_scissor_regs
					if r0 ~= bt.Status.OK then
						goto .done
					end
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// _emit_dma_copy(cb: arg0, src_va: arg1, dst_va: arg2, bytes: arg3) -> Status.OK or Status.OVERFLOW
	// Emits one or more 7-dword PKT3_DMA_DATA packets (chunked <= DMA_DATA_MAX_CHUNK = 32 MiB).
	_emit_dma_copy:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cb @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, base @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cb := a0
				src := a1
				dst := a2
				rem := a3
				base = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				if base == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				.clp:
				if rem >u 0 then
					t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
					t1 = t0
					t1 += 28
					r0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
					if t1 >u r0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					a0 := rem
					movi @a1, apm4r.DMA_DATA_MAX_CHUNK
					if a0 >u a1 then
						a0 := a1
					end
					a2 := base
					a2 += t0
					movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (5 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DMA_DATA << apm4r.PM4_OPCODE_SHIFT)
					mem32[a2 + 0] = a3:32
					movi @a3, apm4r.DMA_DATA_CP_SYNC | apm4r.DMA_DATA_SRC_TC_L2 | apm4r.DMA_DATA_DST_TC_L2
					mem32[a2 + 4] = a3:32
					mem32[a2 + 8] = src:32
					a3 := src
					a3 >>= 32
					mem32[a2 + 12] = a3:32
					mem32[a2 + 16] = dst:32
					a3 := dst
					a3 >>= 32
					mem32[a2 + 20] = a3:32
					mem32[a2 + 24] = a0:32
					mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t1
					src += a0
					dst += a0
					rem -= a0
					goto .clp
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// _patch_cs_indirect_mec(cmd: arg0) — in-place rewrite of 7-dw GFX indirect compute pair
	// (PKT3_SET_BASE(1, va) + PKT3_DISPATCH_INDIRECT(1, off, init)) into MEC-native
	// (PKT3_DISPATCH_INDIRECT(2, va_lo, va_hi, init) + PKT3_NOP(1, 0, 0)). Idempotent.
	_patch_cs_indirect_mec:
		do
			let cmd @ abi.arg0, base @ abi.arg1, cur @ abi.arg2, tot @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			if cmd == 0 then
				ret
			end
			base = mem64[cmd + bt.Cmd.ib_cpu_va]
			if base == 0 then
				ret
			end
			tot = mem64[cmd + bt.Cmd.cursor]
			tot >>= 2
			cur = 0
			.plp:
			if cur >=u tot then
				ret
			end
			t0 := cur
			t0 <<= 2
			t0 += base
			t1:32 = mem32[t0]
			r0:32 = t1:32
			r0:32 >>= 30
			if r0:32 ~= 3 then
				ret
			end
			// Decode opcode (r0) and count (t1)
			r0:32 = t1:32
			r0:32 >>= 8
			r0:32 &= 0xff
			t1:32 >>= 16
			t1:32 &= 0x3fff
			if r0:32 == apm4r.PKT3_NOP then
				movi @r0, 0x3fff
				if t1:32 == r0:32 then
					cur += 1
					goto .plp
				end
				r0 = apm4r.PKT3_NOP
			end
			// Match 7-dw pair: PKT3_SET_BASE(cnt=2, idx=1) + PKT3_DISPATCH_INDIRECT(cnt=1)
			if r0:32 == apm4r.PKT3_SET_BASE then
				if t1:32 == 2 then
					r0 = cur
					r0 += 7
					if r0 <=u tot then
						r0:32 = mem32[t0 + 4]
						if r0:32 == 1 then
							r0:32 = mem32[t0 + 16]
							t1:32 = r0:32
							t1:32 >>= 30
							if t1:32 == 3 then
								t1:32 = r0:32
								t1:32 >>= 8
								t1:32 &= 0xff
								if t1:32 == apm4r.PKT3_DISPATCH_INDIRECT then
									t1:32 = r0:32
									t1:32 >>= 16
									t1:32 &= 0x3fff
									if t1:32 == 1 then
										// va = (base[cur+2] | (base[cur+3] << 32)) + base[cur+5]
										r0 = mem32[t0 + 8]
										t1 = mem32[t0 + 12]
										t1 <<= 32
										r0 |= t1
										t1:32 = mem32[t0 + 20]
										r0 += t1
										t1:32 = mem32[t0 + 24]  // initiator
										mem32[t0 + 4] = r0:32
										r0 >>= 32
										mem32[t0 + 8] = r0:32
										mem32[t0 + 12] = t1:32
										movi @r0, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DISPATCH_INDIRECT << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
										mem32[t0 + 0] = r0:32
										movi @r0, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_NOP << apm4r.PM4_OPCODE_SHIFT)
										mem32[t0 + 16] = r0:32
										r0 = 0
										mem32[t0 + 20] = r0:32
										mem32[t0 + 24] = r0:32
										cur += 7
										goto .plp
									end
								end
							end
						end
					end
					t1 = 2
				end
			end
			t1 += 2
			cur += t1
			goto .plp
		end

	get_ops:
		do
			let out @ abi.arg0, fn_p @ abi.t0
			if out == 0 then
				ret
			end
			addr.near @fn_p, open
			mem64[out + bt.DriverOps.open] = fn_p
			addr.near @fn_p, close
			mem64[out + bt.DriverOps.close] = fn_p
			addr.near @fn_p, caps
			mem64[out + bt.DriverOps.caps] = fn_p
			addr.near @fn_p, alloc_slab
			mem64[out + bt.DriverOps.alloc_slab] = fn_p
			addr.near @fn_p, free_slab
			mem64[out + bt.DriverOps.free_slab] = fn_p
			addr.near @fn_p, sync_host
			mem64[out + bt.DriverOps.sync_host] = fn_p
			addr.near @fn_p, new_buffer
			mem64[out + bt.DriverOps.new_buffer] = fn_p
			addr.near @fn_p, free_buffer
			mem64[out + bt.DriverOps.free_buffer] = fn_p
			addr.near @fn_p, new_texture
			mem64[out + bt.DriverOps.new_texture] = fn_p
			addr.near @fn_p, free_texture
			mem64[out + bt.DriverOps.free_texture] = fn_p
			addr.near @fn_p, new_compute
			mem64[out + bt.DriverOps.new_compute] = fn_p
			addr.near @fn_p, new_gfx
			mem64[out + bt.DriverOps.new_gfx] = fn_p
			addr.near @fn_p, free_pipeline
			mem64[out + bt.DriverOps.free_pipeline] = fn_p
			addr.near @fn_p, begin
			mem64[out + bt.DriverOps.begin] = fn_p
			addr.near @fn_p, finish
			mem64[out + bt.DriverOps.finish] = fn_p
			addr.near @fn_p, bind
			mem64[out + bt.DriverOps.bind] = fn_p
			addr.near @fn_p, constants
			mem64[out + bt.DriverOps.constants] = fn_p
			addr.near @fn_p, begin_pass
			mem64[out + bt.DriverOps.begin_pass] = fn_p
			addr.near @fn_p, viewport
			mem64[out + bt.DriverOps.viewport] = fn_p
			addr.near @fn_p, scissor
			mem64[out + bt.DriverOps.scissor] = fn_p
			addr.near @fn_p, draw
			mem64[out + bt.DriverOps.draw] = fn_p
			addr.near @fn_p, draw_indirect
			mem64[out + bt.DriverOps.draw_indirect] = fn_p
			addr.near @fn_p, end_pass
			mem64[out + bt.DriverOps.end_pass] = fn_p
			addr.near @fn_p, dispatch
			mem64[out + bt.DriverOps.dispatch] = fn_p
			addr.near @fn_p, dispatch_indirect
			mem64[out + bt.DriverOps.dispatch_indirect] = fn_p
			addr.near @fn_p, copy
			mem64[out + bt.DriverOps.copy] = fn_p
			addr.near @fn_p, barrier
			mem64[out + bt.DriverOps.barrier] = fn_p
			addr.near @fn_p, timestamp
			mem64[out + bt.DriverOps.timestamp] = fn_p
			addr.near @fn_p, submit
			mem64[out + bt.DriverOps.submit] = fn_p
			addr.near @fn_p, submit_batch
			mem64[out + bt.DriverOps.submit_batch] = fn_p
			addr.near @fn_p, wait
			mem64[out + bt.DriverOps.wait] = fn_p
			addr.near @fn_p, poll
			mem64[out + bt.DriverOps.poll] = fn_p
			ret
		end

	open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, desc @ abi.s1, st @ abi.s2, cur @ abi.s3, rcap @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(adps: bt.Adapter[8], cnt: u32, pbuf: u8[24], pcap: u32), align 16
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
				t0 = mem64[desc + bt.DeviceDesc.mem]
				t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @r0, 4096
				if t1 <u r0 then
					r0 = bt.Status.OOM
					goto .done
				end
				st := t0
				a0 := st
				movi @a1, AmdState.SIZE
				invoke core._zero

				// Carve caller-sized ResTable (0 artificial cap)
				rcap = 0
				t0:32 = mem32[desc + bt.DeviceDesc.max_buffers]
				rcap += t0
				t0:32 = mem32[desc + bt.DeviceDesc.max_textures]
				rcap += t0
				t0:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
				rcap += t0
				t0:32 = mem32[desc + bt.DeviceDesc.max_slabs]
				rcap += t0
				if rcap == 0 then
					rcap = 64
				end

				t0:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
				if t0:32 == 0 then
					t0 = 32
				end
				mem32[stack + frame.pcap] = t0:32

				cur = AmdState.SIZE
				cur += 63
				cur &= -64
				t0 = rcap
				t0 <<= 6
				t1 = cur
				t1 += t0
				r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if t1 >=u r0 then
					r0 = bt.Status.OOM
					goto .done
				end

				a0 := st
				a1 = st
				a1 += cur
				a2 := rcap
				invoke core.table_init
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0 = rcap
				t0 <<= 6
				cur += t0
				cur += 63
				cur &= -64

				// Carve AmdPipe[pcap]
				t0:32 = mem32[stack + frame.pcap]
				t1 = AmdPipe.SIZE
				t1 *= t0
				r0 = cur
				r0 += t1
				t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if r0 >u t1 then
					r0 = bt.Status.OOM
					goto .done
				end
				t1 = st
				t1 += cur
				mem64[st + AmdState.pipes_ptr] = t1
				mem32[st + AmdState.pipe_cap] = t0:32
				t0 = 0
				mem32[st + AmdState.pipe_next] = t0:32

				// Carve Pm4MmuEntry[] from ALL remaining 16B-aligned bytes of DeviceDesc.mem (zero artificial cap)
				cur = r0
				cur += 15
				cur &= -16
				t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
				t0 = 0
				if cur <u t1 then
					t0 = t1
					t0 -= cur
					t0 >>= 4
				end
				a0 = st
				a0 += AmdState.mmu
				a1 = st
				a1 += cur
				a2:32 = t0:32
				invoke pm4v.mmu_init
				t0:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.cap]
				t1 = t0
				t1 <<= 4
				cur += t1
				mem64[dev + bt.Device.mem_used] = cur
				t1:32 = mem32[desc + bt.DeviceDesc.flags]
				t1:32 &= bt.DEV_FLAG_VALIDATE_PM4
				if t1:32 ~= 0 then
					if t0:32 <u 2 then
						r0 = bt.Status.OOM
						goto .done
					end
				end

				// Pick target DRM render node: explicit path_cstr, or best scored AMD adapter
				t1 = mem64[desc + bt.DeviceDesc.path_cstr]
				if t1 ~= 0 then
					a0 = st
					a0 += AmdState.amd_dev
					a1 := t1
					invoke amd.dev_open_path
					if r0 ~= 0 then
						r0 = bt.Status.NO_DEVICE
						goto .done
					end
					t0 = mem64[st + AmdState.amd_dev + amd.GpuDevice.info + gt.GpuDeviceInfo.vram_bytes]
					movi @t1, 1073741824
					if t0 >u t1 then
						t0 = bt.CapFlags.DISCRETE
						mem32[st + AmdState.adapter_flags] = t0:32
					end
					goto .opened
				end

				// Enumerate & score adapters according to desc.power (HIGH -> RX 6700 XT, LOW -> 610M)
				addr_stack @a0, frame.adps
				a1 = 8
				a2:32 = mem32[desc + bt.DeviceDesc.power]
				addr_stack @a3, frame.cnt
				invoke xport.adapters
				if r0 ~= bt.Status.OK then
					r0 = bt.Status.NO_DEVICE
					goto .done
				end

				// Select matching AMD adapter (respecting optional adapter_index)
				t0 = 0
				t1:32 = mem32[stack + frame.cnt]
				rcap:32 = mem32[desc + bt.DeviceDesc.adapter_index]
				.find_amd:
				if t0:32 >=u t1:32 then
					r0 = bt.Status.NO_DEVICE
					goto .done
				end
				cur = t0
				cur <<= 6
				addr_stack @r0, frame.adps
				r0 += cur
				cur:32 = mem32[r0 + bt.Adapter.kind]
				if cur:32 == bt.BackendKind.AMD then
					if rcap:32 == 0 then
						cur:32 = mem32[r0 + bt.Adapter.node_index]
						mem32[st + AmdState.node_index] = cur:32
						t1:32 = mem32[r0 + bt.Adapter.flags]
						t1:32 &= bt.CapFlags.DISCRETE
						mem32[st + AmdState.adapter_flags] = t1:32
						a0:32 = cur:32
						addr_stack @a1, frame.pbuf
						a2 = 24
						invoke xport.drm_render_path
						a0 = st
						a0 += AmdState.amd_dev
						addr_stack @a1, frame.pbuf
						invoke amd.dev_open_path
						if r0 ~= 0 then
							r0 = bt.Status.NO_DEVICE
							goto .done
						end
						goto .opened
					end
					rcap:32 -= 1
				end
				t0:32 += 1
				goto .find_amd

				.opened:
				t0:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_major]
				t1:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_minor]
				t0:32 <<= 8
				t0:32 |= t1:32
				if t0:32 == xport.GFX10_3 then
					t0:32 = mem32[st + AmdState.adapter_flags]
					t0:32 |= bt.CAP_VRS
					t0:32 |= bt.CAP_RASTER_MODES
					t0:32 |= bt.CAP_SAMPLER_STATE
					t0:32 |= bt.CAP_STENCIL
					mem32[st + AmdState.adapter_flags] = t0:32
				end
				// Allocate 2 MiB GPU shader code slab + linear arena
				a0 = st
				a0 += AmdState.amd_dev
				movi @a1, SHADER_SLAB_BYTES
				movi @a2, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_SHADER_CODE
				a3 = st
				a3 += AmdState.shader_slab
				invoke amd.slab_alloc
				if r0 ~= 0 then
					a0 = st
					a0 += AmdState.amd_dev
					invoke amd.dev_close
					r0 = bt.Status.OOM
					goto .done
				end
				a0 = st
				a0 += AmdState.shader_arena
				a1 = st
				a1 += AmdState.shader_slab
				invoke gmem.arena_init
				// Reserve top 512 KiB [1.5 MiB .. 2.0 MiB) of shader_slab for push-constant ring
				movi @t0, SHADER_CODE_CEIL
				mem64[st + AmdState.shader_arena + gt.GpuArena.size] = t0
				t0 = 0
				mem32[st + AmdState.push_cursor] = t0:32
				t0:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.cap]
				if t0:32 >u 0 then
					a0 = st
					a0 += AmdState.mmu
					a1 = mem64[st + AmdState.shader_slab + gt.GpuSlab.gpu_va]
					a2 = mem64[st + AmdState.shader_slab + gt.GpuSlab.size]
					invoke pm4v.mmu_map
				end

				// Populate Device header
				mem64[dev + bt.Device.state] = st
				mem64[dev + bt.Device.mem] = st
				t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				mem64[dev + bt.Device.mem_bytes] = t0
				t0 = bt.BackendKind.AMD
				mem32[dev + bt.Device.kind] = t0:32
				// Cache the detected sampler capability for the shared table writer.
				t0:32 = mem32[desc + bt.DeviceDesc.flags]
				movi @t1:32, ~bt.CAP_SAMPLER_STATE
				t0:32 &= t1:32
				t1:32 = mem32[st + AmdState.adapter_flags]
				t1:32 &= bt.CAP_SAMPLER_STATE
				t0:32 |= t1:32
				mem32[dev + bt.Device.flags] = t0:32
				t0 = mem64[desc + bt.DeviceDesc.user_ctx]
				mem64[dev + bt.Device.user_ctx] = t0
				mem64[dev + bt.Device.res_table] = st
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.cap]
				mem32[dev + bt.Device.res_cap] = t0:32
				t0 = 0
				mem32[dev + bt.Device.res_alive] = t0:32
				mem32[dev + bt.Device.lost] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	close:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let dev @ abi.s0, st @ abi.s1
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				t0 = mem64[st + AmdState.shader_slab + gt.GpuSlab.size]
				if t0 ~= 0 then
					a0 = st
					a0 += AmdState.amd_dev
					a1 = st
					a1 += AmdState.shader_slab
					invoke amd.slab_free
				end
				a0 = st
				a0 += AmdState.amd_dev
				invoke amd.dev_close
				t0 = 0
				mem64[dev + bt.Device.state] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	caps:
		do
			let dev @ abi.arg0, out @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			if dev == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			if out == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t1 = mem64[dev + bt.Device.state]
			if t1 == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 = bt.BackendKind.AMD
			mem32[out + bt.Caps.kind] = t0:32
			t0 = 0x1002
			mem32[out + bt.Caps.vendor_id] = t0:32
			t0:32 = mem32[t1 + AmdState.amd_dev + amd.GpuDevice.info + gt.GpuDeviceInfo.device_id]
			mem32[out + bt.Caps.device_id] = t0:32
			movi @t0, xport.AMD_FLAGS | bt.CAP_DUAL_SOURCE_BLEND | bt.CAP_MRT8 | bt.CAP_WAVE64 | bt.CAP_STORAGE_IMAGE
			r0:32 = mem32[t1 + AmdState.adapter_flags]
			t0:32 |= r0:32
			mem32[out + bt.Caps.flags] = t0:32
			t0 = mem64[t1 + AmdState.amd_dev + amd.GpuDevice.info + gt.GpuDeviceInfo.vram_bytes]
			mem64[out + bt.Caps.vram_bytes] = t0
			t0 = mem64[t1 + AmdState.amd_dev + amd.GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz]
			mem64[out + bt.Caps.clock_hz] = t0
			t0 = 32
			mem32[out + bt.Caps.wave_size] = t0:32
			t0 = 1024
			mem32[out + bt.Caps.max_wg_size] = t0:32
			t0 = 8
			mem32[out + bt.Caps.max_mrts] = t0:32
			t0 = 256
			mem32[out + bt.Caps.max_push_bytes] = t0:32
			t0 = 256
			mem32[out + bt.Caps.min_buf_align] = t0:32
			mem32[out + bt.Caps.tex_pitch_align] = t0:32
			mem32[out + bt.Caps.shader_align] = t0:32
			t0 = 16
			mem32[out + bt.Caps.max_anisotropy] = t0:32
			r0 = bt.Status.OK
			ret
		end

	export_dmabuf:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let st @ abi.s0, out_fd @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(gs: gt.GpuSlab), align 16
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
				st = mem64[a0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				out_fd := a2
				// Mirror bt.Slab into gt.GpuSlab (handle at +24)
				t0 = mem64[a1 + bt.Slab.gpu_va]
				mem64[stack + frame.gs + gt.GpuSlab.gpu_va] = t0
				t0 = mem64[a1 + bt.Slab.cpu_va]
				mem64[stack + frame.gs + gt.GpuSlab.cpu_va] = t0
				t0 = mem64[a1 + bt.Slab.size]
				mem64[stack + frame.gs + gt.GpuSlab.size] = t0
				t0:32 = mem32[a1 + bt.Slab.handle]
				mem32[stack + frame.gs + gt.GpuSlab.handle] = t0:32
				a0 = st
				a0 += AmdState.amd_dev
				addr_stack @a1, frame.gs
				invoke amd.slab_export_dmabuf
				if r0 <s 0 then
					r0 = bt.Status.IO
					goto .done
				end
				mem32[out_fd] = r0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// faults_ptr(dev: *bt.Device) -> *AmdFaults (0 if invalid or not AMD)
	faults_ptr:
		do
			let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			if dev == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[dev + bt.Device.kind]
			if t0:32 ~= bt.BackendKind.AMD then
				r0 = 0
				ret
			end
			r0 = mem64[dev + bt.Device.state]
			if r0 == 0 then
				ret
			end
			r0 += AmdState.faults
			ret
		end

	// hw_exec_state(dev: *bt.Device) -> 1 if healthy (qflags == 0), 0 if faulted/reset/VRAMLOST, <0 on ioctl error
	hw_exec_state:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let dev @ abi.s0, st @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(qflags: u64), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = 0
				mem64[stack + frame.qflags] = t0
				a0 = st
				a0 += AmdState.amd_dev
				addr_stack @a1, frame.qflags
				invoke amd.ctx_query_state2
				if r0 ~= 0 then
					r0 = bt.Status.IO
					goto .done
				end
				t0 = mem64[stack + frame.qflags]
				mem64[st + AmdState.faults + AmdFaults.last_ctx_flags] = t0
				if t0 == 0 then
					r0 = 1
					goto .done
				end
				movi @t1, drm.AMDGPU_CTX_QUERY2_FLAGS_RESET | drm.AMDGPU_CTX_QUERY2_FLAGS_VRAMLOST | drm.AMDGPU_CTX_QUERY2_FLAGS_GUILTY | drm.AMDGPU_CTX_QUERY2_FLAGS_RAS_UE
				t1 &= t0
				if t1 ~= 0 then
					t0 = 1
					mem32[dev + bt.Device.lost] = t0:32
				end
				r0 = 0
				.done:
			end
			ret
		end

	// recover(dev: *bt.Device) -> Status.OK (clears injected faults, verifies no VRAMLOST, recreates AMDGPU ctx, clears Device.lost)
	recover:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let dev @ abi.s0, st @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(qflags: u64), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = 0
				mem32[st + AmdState.faults + AmdFaults.inject_mask] = t0:32
				mem32[st + AmdState.faults + AmdFaults.inject_err] = t0:32
				mem32[st + AmdState.faults + AmdFaults.crash_at_submit] = t0:32
				mem64[stack + frame.qflags] = t0
				a0 = st
				a0 += AmdState.amd_dev
				addr_stack @a1, frame.qflags
				invoke amd.ctx_query_state2
				if r0 ~= 0 then
					r0 = bt.Status.IO
					goto .done
				end
				t0 = mem64[stack + frame.qflags]
				mem64[st + AmdState.faults + AmdFaults.last_ctx_flags] = t0
				t1 = t0
				t1 &= drm.AMDGPU_CTX_QUERY2_FLAGS_VRAMLOST
				if t1 ~= 0 then
					t0 = 1
					mem32[dev + bt.Device.lost] = t0:32
					r0 = bt.Status.LOST
					goto .done
				end
				a0 = st
				a0 += AmdState.amd_dev
				invoke amd.recreate_ctx
				if r0 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0 = 0
				mem32[st + AmdState.pass_started] = t0:32
				mem32[st + AmdState.pass_export_bo] = t0:32
				mem64[st + AmdState.bound_ap] = t0
				mem32[st + AmdState.has_custom_vp] = t0:32
				mem32[st + AmdState.has_custom_sc] = t0:32
				mem32[dev + bt.Device.lost] = t0:32
				t0:32 = mem32[st + AmdState.faults + AmdFaults.recover_count]
				t0:32 += 1
				mem32[st + AmdState.faults + AmdFaults.recover_count] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	alloc_slab:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, st @ abi.s1, bytes @ abi.s2, out @ abi.s3, mflags @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gs: gt.GpuSlab), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a3 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				bytes := a1
				mflags:32 = a2:32
				out := a3
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.inject_mask]
				t0:32 &= FAULT_ALLOC
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = smem32[st + AmdState.faults + AmdFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.OOM
					end
					goto .done
				end

				t0:32 = mem32[dev + bt.Device.flags]
				t0:32 &= bt.DEV_FLAG_VALIDATE_PM4
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.count]
					t1:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.cap]
					if t0:32 >=u t1:32 then
						r0 = bt.Status.OOM
						goto .done
					end
				end

				// Translate bt.Mem flags -> gt.GPU_MEM_* flags:
				// - Place MEM_GPU (without MEM_READBACK) in local GDDR6 VRAM (GPU_MEM_DEVICE_LOCAL)
				//   for 384+ GB/s + Infinity Cache bandwidth instead of PCIe GTT!
				// - Never put MEM_READBACK in VRAM (CPU WC BAR reads are ~600x slower than cached GTT).
				// - Only request HOST_VISIBLE when CPU access is needed (UPLOAD/READBACK/CMD/EXPORT/non-GPU).
				t0 = gt.GPU_MEM_STORAGE_BUF
				t1:32 = mflags:32
				t1:32 &= bt.Mem.GPU
				if t1:32 ~= 0 then
					t1:32 = mflags:32
					t1:32 &= bt.Mem.READBACK
					if t1:32 == 0 then
						t0 |= gt.GPU_MEM_DEVICE_LOCAL
					end
				end
				movi @t1, bt.Mem.UPLOAD | bt.Mem.READBACK | bt.Mem.CMD | bt.Mem.EXPORT
				t1:32 &= mflags:32
				if t1:32 ~= 0 then
					t0 |= gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT
				else
					t1:32 = mflags:32
					t1:32 &= bt.Mem.GPU
					if t1:32 == 0 then
						t0 |= gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT
					end
				end
				t1:32 = mflags:32
				t1:32 &= bt.Mem.EXPORT
				if t1:32 ~= 0 then
					t0 |= gt.GPU_MEM_EXPORTABLE
				end
				t1:32 = mflags:32
				t1:32 &= bt.Mem.CMD
				if t1:32 ~= 0 then
					t0 |= gt.GPU_MEM_CMD_BUFFER
				end
				t1:32 = mflags:32
				t1:32 &= bt.Mem.SHADER
				if t1:32 ~= 0 then
					t0 |= gt.GPU_MEM_SHADER_CODE | gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT
				end

				a0 = st
				a0 += AmdState.amd_dev
				a1 := bytes
				a2:32 = t0:32
				addr_stack @a3, frame.gs
				invoke amd.slab_alloc
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end

				t0:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.cap]
				if t0:32 >u 0 then
					a0 = st
					a0 += AmdState.mmu
					a1 = mem64[stack + frame.gs + gt.GpuSlab.gpu_va]
					a2 = mem64[stack + frame.gs + gt.GpuSlab.size]
					invoke pm4v.mmu_map
					if r0 ~= pm4v.PM4_OK then
						t0:32 = mem32[dev + bt.Device.flags]
						t0:32 &= bt.DEV_FLAG_VALIDATE_PM4
						if t0:32 ~= 0 then
							a0 = st
							a0 += AmdState.amd_dev
							addr_stack @a1, frame.gs
							invoke amd.slab_free
							r0 = bt.Status.OOM
							goto .done
						end
					end
				end

				t0 = mem64[stack + frame.gs + gt.GpuSlab.gpu_va]
				mem64[out + bt.Slab.gpu_va] = t0
				t0 = mem64[stack + frame.gs + gt.GpuSlab.cpu_va]
				mem64[out + bt.Slab.cpu_va] = t0
				t0 = mem64[stack + frame.gs + gt.GpuSlab.size]
				mem64[out + bt.Slab.size] = t0
				t0:32 = mem32[stack + frame.gs + gt.GpuSlab.handle]
				mem32[out + bt.Slab.handle] = t0:32
				t0:32 = mem32[stack + frame.gs + gt.GpuSlab.resource]
				mem32[out + bt.Slab.aux] = t0:32
				mem32[out + bt.Slab.mem] = mflags:32
				t0 = bt.BackendKind.AMD
				mem32[out + bt.Slab.tag] = t0:32
				mem64[out + bt.Slab.owner] = dev
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	free_slab:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let st @ abi.s0, slab @ abi.s1, dev @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(gs: gt.GpuSlab), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				slab := a1
				t0 = mem64[slab + bt.Slab.size]
				if t0 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				t0 = mem64[slab + bt.Slab.gpu_va]
				mem64[stack + frame.gs + gt.GpuSlab.gpu_va] = t0
				t0 = mem64[slab + bt.Slab.cpu_va]
				mem64[stack + frame.gs + gt.GpuSlab.cpu_va] = t0
				t0 = mem64[slab + bt.Slab.size]
				mem64[stack + frame.gs + gt.GpuSlab.size] = t0
				t0:32 = mem32[slab + bt.Slab.handle]
				mem32[stack + frame.gs + gt.GpuSlab.handle] = t0:32
				t0:32 = mem32[slab + bt.Slab.aux]
				mem32[stack + frame.gs + gt.GpuSlab.resource] = t0:32
				a0 = st
				a0 += AmdState.amd_dev
				addr_stack @a1, frame.gs
				invoke amd.slab_free
				t0:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.cap]
				if t0:32 >u 0 then
					a0 = st
					a0 += AmdState.mmu
					a1 = mem64[slab + bt.Slab.gpu_va]
					invoke pm4v.mmu_unmap
				end
				t0 = 0
				mem64[slab + bt.Slab.gpu_va] = t0
				mem64[slab + bt.Slab.cpu_va] = t0
				mem64[slab + bt.Slab.size] = t0
				mem32[slab + bt.Slab.handle] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	sync_host:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 = mem64[a0 + bt.Device.state]
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 += AmdState.amd_dev
				invoke amd.slab_sync_host
				.done:
			end
			ret
		end

	new_buffer:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, slab_p @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_slab: bt.Slab, h: bt.Handle), align 16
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
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0 = mem64[desc + bt.BufferDesc.size]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				slab_p = mem64[desc + bt.BufferDesc.slab]
				if slab_p == 0 then
					a0 := dev
					a1 := t0
					a2:32 = mem32[desc + bt.BufferDesc.mem]
					t1 = mem64[desc + bt.BufferDesc.init_data]
					if t1 ~= 0 then
						a2:32 |= bt.Mem.UPLOAD
					end
					addr_stack @a3, frame.tmp_slab
					invoke alloc_slab
					if r0 ~= bt.Status.OK then
						goto .done
					end
					addr_stack @slab_p, frame.tmp_slab
				else
					t1 = mem64[slab_p + bt.Slab.size]
					if t0 >u t1 then
						r0 = bt.Status.OOM
						goto .done
					end
				end

				a0 := st
				a1 = bt.ResKind.BUFFER
				addr_stack @a2, frame.h
				invoke core.table_alloc
				if r0 ~= bt.Status.OK then
					t0 = mem64[desc + bt.BufferDesc.slab]
					if t0 == 0 then
						a0 := dev
						addr_stack @a1, frame.tmp_slab
						invoke free_slab
					end
					r0 = bt.Status.OOM
					goto .done
				end

				t0 = mem64[slab_p + bt.Slab.gpu_va]
				mem64[out + bt.Buffer.gpu_va] = t0
				t0 = mem64[slab_p + bt.Slab.cpu_va]
				mem64[out + bt.Buffer.cpu_va] = t0
				t0 = mem64[desc + bt.BufferDesc.size]
				mem64[out + bt.Buffer.size] = t0
				t1 = 0
				mem64[out + bt.Buffer.offset] = t1
				t0 = mem64[stack + frame.h]
				mem64[out + bt.Buffer.handle] = t0
				t1:32 = mem32[desc + bt.BufferDesc.mem]
				mem32[out + bt.Buffer.mem] = t1:32

				// Record owned GEM handle + slab size in ResSlot for clean free_buffer
				a0 := st
				a1 = mem64[stack + frame.h]
				a2 = bt.ResKind.BUFFER
				invoke core.table_get
				if r0 ~= 0 then
					t0 = mem64[slab_p + bt.Slab.gpu_va]
					mem64[r0 + bt.ResSlot.va] = t0
					t0 = mem64[slab_p + bt.Slab.cpu_va]
					mem64[r0 + bt.ResSlot.cpu_va] = t0
					t0 = mem64[slab_p + bt.Slab.size]
					mem64[r0 + bt.ResSlot.size] = t0
					t0 = mem64[desc + bt.BufferDesc.slab]
					if t0 == 0 then
						t0:32 = mem32[stack + frame.tmp_slab + bt.Slab.handle]
						mem64[r0 + bt.ResSlot.aux0] = t0
					end
				end

				t0 = mem64[desc + bt.BufferDesc.init_data]
				t1 = mem64[desc + bt.BufferDesc.init_bytes]
				if t0 ~= 0 then
					if t1 >u 0 then
						r0 = mem64[out + bt.Buffer.size]
						if t1 >u r0 then
							t1 := r0
						end
						a0 = mem64[out + bt.Buffer.cpu_va]
						if a0 ~= 0 then
							a1 := t0
							a2 := t1
							invoke core._copy
						end
					end
				end
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.alive]
				mem32[dev + bt.Device.res_alive] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	free_buffer:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, st @ abi.s1, buf @ abi.s2
			let t0 @ abi.t0, r0 @ abi.ret0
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
				buf := a1
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := st
				a1 = mem64[buf + bt.Buffer.handle]
				a2 = bt.ResKind.BUFFER
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[r0 + bt.ResSlot.aux0]
				if t0 ~= 0 then
					mem32[stack + frame.sl + bt.Slab.handle] = t0:32
					t0 = mem64[r0 + bt.ResSlot.va]
					mem64[stack + frame.sl + bt.Slab.gpu_va] = t0
					t0 = mem64[r0 + bt.ResSlot.cpu_va]
					mem64[stack + frame.sl + bt.Slab.cpu_va] = t0
					t0 = mem64[r0 + bt.ResSlot.size]
					mem64[stack + frame.sl + bt.Slab.size] = t0
					a0 := dev
					addr_stack @a1, frame.sl
					invoke free_slab
				end
				a0 := st
				a1 = mem64[buf + bt.Buffer.handle]
				a2 = bt.ResKind.BUFFER
				invoke core.table_free
				t0 = 0
				mem64[buf + bt.Buffer.handle] = t0
				mem64[buf + bt.Buffer.gpu_va] = t0
				mem64[buf + bt.Buffer.cpu_va] = t0
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.alive]
				mem32[dev + bt.Device.res_alive] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	new_texture:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, pitch @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_slab: bt.Slab, h: bt.Handle, total: u64, slab_p: u64, mips: u32), align 16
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
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.inject_mask]
				t0:32 &= FAULT_TEXTURE
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = smem32[st + AmdState.faults + AmdFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.OOM
					end
					goto .done
				end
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
				movi @a0:32, 16384
				if t0:32 >u a0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1:32 >u a0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := desc
				a1:32 = mem32[st + AmdState.adapter_flags]
				a1:32 &= bt.CAP_SAMPLER_STATE
				a1:32 |= bt.BackendKind.AMD
				invoke core.validate_texture
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0:32 = mem32[desc + bt.TextureDesc.format]
				if t0:32 == bt.Format.ASTC_4X4 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				if t0:32 == bt.Format.ASTC_4X4_SRGB then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				a0:32 = mem32[desc + bt.TextureDesc.width]
				a1:32 = mem32[desc + bt.TextureDesc.height]
				a2:32 = mem32[desc + bt.TextureDesc.mip_levels]
				invoke core.resolve_mip_levels
				mem32[stack + frame.mips] = r0:32

				a0:32 = mem32[desc + bt.TextureDesc.format]
				if a0:32 == bt.Format.D32F_S8 then
					t0:32 = mem32[st + AmdState.adapter_flags]
					t0:32 &= bt.CAP_STENCIL
					if t0:32 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					a0 = bt.Format.D32F
				end
				invoke core.format_info
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				pitch:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				t0:32 = mem32[stack + frame.mips]
				if t0:32 >u 1 then
					t1:32 = mem32[desc + bt.TextureDesc.format]
					if t1:32 == bt.Format.D32F_S8 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					if t1:32 == bt.Format.D32F then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					// GFX10.3 SW_4KB_S tiled multi-mip allocation (supports RGBA8, HDR, R8, BC1..BC7, NPOT!)
					a0:32 = t1:32
					a1:32 = mem32[desc + bt.TextureDesc.width]
					a2:32 = mem32[desc + bt.TextureDesc.height]
					a3:32 = t0:32
					invoke tiled.total_bytes
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem64[stack + frame.total] = r0
					pitch = 0
				else
					r0:32 = mem8[r0 + bt.FormatInfo.block_width]
					r0:32 -= 1
					if r0:32 ~= 0 then
						// Linear 256B-aligned BCn allocation: blocks_w=(w+3)>>2, blocks_h=(h+3)>>2
						t0:32 = mem32[desc + bt.TextureDesc.width]
						t0 += 3
						t0 >>= 2
						pitch *= t0
						pitch += 255
						pitch &= -256
						t1:32 = mem32[desc + bt.TextureDesc.height]
						t1 += 3
						t1 >>= 2
						t0 = pitch
						t0 *= t1
						mem64[stack + frame.total] = t0
					else
						// Single source of truth for GFX10.3 linear color (256B pitch) & SW_64KB_Z D32F (128x128 macrotiles)
						a0:32 = pitch:32
						a1 = pm4v.SW_LINEAR
						t0:32 = mem32[desc + bt.TextureDesc.format]
						if t0:32 == bt.Format.D32F_S8 then
							a1 = pm4v.SW_64KB_Z
						elseif t0:32 == bt.Format.D32F then
							a1 = pm4v.SW_64KB_Z
						end
						a2:32 = mem32[desc + bt.TextureDesc.width]
						a3:32 = mem32[desc + bt.TextureDesc.height]
						invoke pm4v.surface_layout
						if r0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						pitch := r0
						mem64[stack + frame.total] = r1
						t0:32 = mem32[desc + bt.TextureDesc.format]
						if t0:32 == bt.Format.D32F_S8 then
							a0 = 1
							a1 = pm4v.SW_64KB_Z
							a2:32 = mem32[desc + bt.TextureDesc.width]
							a3:32 = mem32[desc + bt.TextureDesc.height]
							invoke pm4v.surface_layout
							t0 = mem64[stack + frame.total]
							t0 += r1
							mem64[stack + frame.total] = t0
						end
					end
				end

				t1 = mem64[desc + bt.TextureDesc.slab]
				if t1 == 0 then
					a0 := dev
					a1 = mem64[stack + frame.total]
					a2:32 = mem32[desc + bt.TextureDesc.mem]
					addr_stack @a3, frame.tmp_slab
					invoke alloc_slab
					if r0 ~= bt.Status.OK then
						goto .done
					end
					addr_stack @t1, frame.tmp_slab
				else
					t0 = mem64[t1 + bt.Slab.size]
					r0 = mem64[stack + frame.total]
					if t0 <u r0 then
						r0 = bt.Status.OOM
						goto .done
					end
					t0 = mem64[t1 + bt.Slab.gpu_va]
					r0:32 = mem32[desc + bt.TextureDesc.format]
					if r0:32 == bt.Format.D32F_S8 then
						t0 &= 0xffff
					elseif r0:32 == bt.Format.D32F then
						t0 &= 0xffff
					else
						r0:32 = mem32[stack + frame.mips]
						if r0:32 >u 1 then
							t0 &= 0xfff // 4 KiB aligned for SW_4KB_S!
						else
							t0 &= 0xff
						end
					end
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
				end
				mem64[stack + frame.slab_p] = t1

				a0 := st
				a1 = bt.ResKind.TEXTURE
				addr_stack @a2, frame.h
				invoke core.table_alloc
				if r0 ~= bt.Status.OK then
					t0 = mem64[desc + bt.TextureDesc.slab]
					if t0 == 0 then
						a0 := dev
						addr_stack @a1, frame.tmp_slab
						invoke free_slab
					end
					r0 = bt.Status.OOM
					goto .done
				end

				t1 = mem64[stack + frame.slab_p]
				t0 = mem64[t1 + bt.Slab.gpu_va]
				mem64[out + bt.Texture.gpu_va] = t0
				t0 = mem64[t1 + bt.Slab.cpu_va]
				mem64[out + bt.Texture.cpu_va] = t0
				t0 = mem64[stack + frame.h]
				mem64[out + bt.Texture.handle] = t0
				t0:32 = mem32[desc + bt.TextureDesc.width]
				mem32[out + bt.Texture.width] = t0:32
				t0:32 = mem32[desc + bt.TextureDesc.height]
				mem32[out + bt.Texture.height] = t0:32
				mem32[out + bt.Texture.pitch] = pitch:32
				t0:32 = mem32[desc + bt.TextureDesc.format]
				mem32[out + bt.Texture.format] = t0:32
				t0:32 = mem32[desc + bt.TextureDesc.mem]
				mem32[out + bt.Texture.mem] = t0:32
				t0:32 = mem32[stack + frame.mips]
				mem32[out + bt.Texture.mip_levels] = t0:32

				a0 := st
				a1 = mem64[stack + frame.h]
				a2 = bt.ResKind.TEXTURE
				invoke core.table_get
				if r0 ~= 0 then
					t0:32 = mem32[stack + frame.mips]
					t0:32 <<= 8
					t0:32 |= 1
					mem32[r0 + bt.ResSlot.flags] = t0:32
					t0 = mem64[out + bt.Texture.gpu_va]
					mem64[r0 + bt.ResSlot.va] = t0
					t0 = mem64[out + bt.Texture.cpu_va]
					mem64[r0 + bt.ResSlot.cpu_va] = t0
					t0 = mem64[stack + frame.total]
					mem64[r0 + bt.ResSlot.size] = t0
					t0:32 = mem32[out + bt.Texture.width]
					mem32[r0 + bt.ResSlot.w] = t0:32
					t0:32 = mem32[out + bt.Texture.height]
					mem32[r0 + bt.ResSlot.h] = t0:32
					// Pack pitch (lo32) | format (hi32) into aux1
					t0:32 = mem32[out + bt.Texture.format]
					t0 <<= 32
					t0 |= pitch
					mem64[r0 + bt.ResSlot.aux1] = t0
					// Pack owned GEM handle (lo32) | exportable BO handle (hi32) into aux0
					t0 = 0
					t1 = mem64[stack + frame.slab_p]
					a2:32 = mem32[t1 + bt.Slab.mem]
					a3:32 = mem32[desc + bt.TextureDesc.mem]
					a2:32 |= a3:32
					a2:32 &= bt.Mem.EXPORT
					if a2:32 ~= 0 then
						t0:32 = mem32[t1 + bt.Slab.handle]
						t0 <<= 32
					end
					t1 = mem64[desc + bt.TextureDesc.slab]
					if t1 == 0 then
						t1:32 = mem32[stack + frame.tmp_slab + bt.Slab.handle]
						t0 |= t1
					end
					mem64[r0 + bt.ResSlot.aux0] = t0
				end
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.alive]
				mem32[dev + bt.Device.res_alive] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	free_texture:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, st @ abi.s1, tex @ abi.s2
			let t0 @ abi.t0, r0 @ abi.ret0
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
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := st
				a1 = mem64[tex + bt.Texture.handle]
				a2 = bt.ResKind.TEXTURE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[r0 + bt.ResSlot.aux0]
				if t0:32 ~= 0 then
					mem32[stack + frame.sl + bt.Slab.handle] = t0:32
					t0 = mem64[r0 + bt.ResSlot.va]
					mem64[stack + frame.sl + bt.Slab.gpu_va] = t0
					t0 = mem64[r0 + bt.ResSlot.cpu_va]
					mem64[stack + frame.sl + bt.Slab.cpu_va] = t0
					t0 = mem64[r0 + bt.ResSlot.size]
					mem64[stack + frame.sl + bt.Slab.size] = t0
					a0 := dev
					addr_stack @a1, frame.sl
					invoke free_slab
				end
				a0 := st
				a1 = mem64[tex + bt.Texture.handle]
				a2 = bt.ResKind.TEXTURE
				invoke core.table_free
				t0 = 0
				mem64[tex + bt.Texture.handle] = t0
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.alive]
				mem32[dev + bt.Device.res_alive] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// _amd_lower_ir(prog: arg0, gfx_major: arg1, stage: arg2, out_prog: arg3, compute_flags: arg4) -> Status
	// Lowers portable ProgramKind.SHADER_IR on-device into a 64 KiB vm.alloc_rw scratch buffer.
	// Caller MUST vm.free(out_prog.code_ptr, 65536) after uploading into GPU shader_arena.
	_amd_lower_ir:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let prog @ abi.s0, gmajor @ abi.s1, stage @ abi.s2, out @ abi.s3, scr @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir: shir.ShaderIr, art: shir.ShaderArtifact, compute_flags: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a3 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				prog := a0
				gmajor:32 = a1:32
				stage:32 = a2:32
				out := a3
				if a4:32 == bt.COMPUTE_FLAG_WAVE64 then
					if gmajor:32 ~= rdna.RDNA_GEN_2 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				mem32[stack + frame.compute_flags] = a4:32
				t0 = mem64[prog + bt.Program.code_ptr]
				t1 = mem64[prog + bt.Program.code_bytes]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1 <u 8 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @a0, 65536
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				scr := r0

				addr_stack @a0, frame.ir
				a1 = shir.ShaderIr.SIZE
				invoke core._zero
				t0 = mem64[prog + bt.Program.code_ptr]
				mem64[stack + frame.ir + shir.ShaderIr.ops] = t0
				t0 = mem64[prog + bt.Program.code_bytes]
				t0 >>= 3
				mem64[stack + frame.ir + shir.ShaderIr.count] = t0
				mem64[stack + frame.ir + shir.ShaderIr.cap] = t0
				t0:32 = mem32[prog + bt.Program.local_x]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.ir + shir.ShaderIr.local_x] = t0:32
				t0:32 = mem32[prog + bt.Program.local_y]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.ir + shir.ShaderIr.local_y] = t0:32
				t0:32 = mem32[prog + bt.Program.local_z]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.ir + shir.ShaderIr.local_z] = t0:32
				t0:32 = mem32[prog + bt.Program.num_bufs]
				t0:32 &= 0xff
				t1:32 = stage:32
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.ir + shir.ShaderIr.num_bufs] = t0:32

				addr_stack @a0, frame.ir
				a1 := scr
				movi @a2, 65536 >> 2
				addr_stack @a3, frame.art
				t0:32 = mem32[stack + frame.compute_flags]
				if t0:32 == bt.COMPUTE_FLAG_WAVE64 then
					invoke rdna.lower_wave64
				elseif gmajor:32 >=u 11 then
					invoke rdna.lower_rdna3
				else
					invoke rdna.lower
				end
				if r0 == 0 then
					a0 := scr
					movi @a1, 65536
					invoke vm.free
					r0 = bt.Status.INVALID
					goto .done
				end

				t0 = bt.ProgramKind.NATIVE
				mem32[out + bt.Program.kind] = t0:32
				t0 = bt.IsaId.AMD_RDNA2
				if gmajor:32 >=u 11 then
					t0 = bt.IsaId.AMD_RDNA3
				end
				mem32[out + bt.Program.isa_id] = t0:32
				mem64[out + bt.Program.code_ptr] = scr
				t0 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				mem64[out + bt.Program.code_bytes] = t0
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem32[out + bt.Program.instr_units] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem32[out + bt.Program.full_regs] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
				mem32[out + bt.Program.const_vec4s] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
				mem32[out + bt.Program.buf_cbase] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
				mem32[out + bt.Program.user_cbase] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
				mem32[out + bt.Program.branchstack] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_x]
				mem32[out + bt.Program.local_x] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_y]
				mem32[out + bt.Program.local_y] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_z]
				mem32[out + bt.Program.local_z] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.num_bufs]
				t0:32 &= 0xff
				mem32[out + bt.Program.num_bufs] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	new_compute:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, ap @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sd: gt.GpuShaderDesc, low_prog: bt.Program, low_scr: u64, ret_v: i64), align 16
				t0 = 0
				mem64[stack + frame.low_scr] = t0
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
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[desc + bt.ComputeDesc.flags]
				if t0:32 >u bt.COMPUTE_FLAG_WAVE64 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[st + AmdState.pipe_next]
				t1:32 = mem32[st + AmdState.pipe_cap]
				if t0:32 >=u t1:32 then
					r0 = bt.Status.OOM
					goto .done
				end
				ap = AmdPipe.SIZE
				ap *= t0
				t1 = mem64[st + AmdState.pipes_ptr]
				ap += t1

				// Resolve ProgramKind.BUNDLE (prefer RDNA3 on GFX11+, else RDNA2; fallback to SHADER_IR)
				a0 := desc
				a0 += bt.ComputeDesc.prog
				a1 = bt.IsaId.AMD_RDNA2
				a2 = bt.IsaId.AMD_RDNA3
				t0:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_major]
				if t0:32 >=u 11 then
					a1 = bt.IsaId.AMD_RDNA3
					a2 = bt.IsaId.AMD_RDNA2
				end
				invoke core.resolve_program
				if r0 == 0 then
					a0 := desc
					a0 += bt.ComputeDesc.prog
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
					if r0 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				t0:32 = mem32[r0 + bt.Program.kind]
				t1:32 = mem32[r0 + bt.Program.isa_id]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					goto .lower_cs
				elseif t1:32 == bt.IsaId.SHADER_IR then
					.lower_cs:
					a0 := r0
					a1:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_major]
					a2 = shir.SH_STAGE_COMPUTE
					addr_stack @a3, frame.low_prog
					a4:32 = mem32[desc + bt.ComputeDesc.flags]
					invoke _amd_lower_ir
					if r0 ~= bt.Status.OK then
						goto .done
					end
					t0 = mem64[stack + frame.low_prog + bt.Program.code_ptr]
					mem64[stack + frame.low_scr] = t0
					addr_stack @r0, frame.low_prog
				end

				// Translate resolved bt.Program -> gt.GpuShaderDesc (56B exact field match)
				t0 = mem64[r0 + bt.Program.code_ptr]
				mem64[stack + frame.sd + gt.GpuShaderDesc.code_ptr] = t0
				t0 = mem64[r0 + bt.Program.code_bytes]
				mem64[stack + frame.sd + gt.GpuShaderDesc.code_bytes] = t0
				t0:32 = mem32[r0 + bt.Program.instr_units]
				mem32[stack + frame.sd + gt.GpuShaderDesc.instr_units] = t0:32
				t0:32 = mem32[r0 + bt.Program.full_regs]
				mem32[stack + frame.sd + gt.GpuShaderDesc.full_regs] = t0:32
				t0:32 = mem32[r0 + bt.Program.const_vec4s]
				mem32[stack + frame.sd + gt.GpuShaderDesc.const_vec4s] = t0:32
				t0:32 = mem32[r0 + bt.Program.buf_cbase]
				mem32[stack + frame.sd + gt.GpuShaderDesc.buf_cbase] = t0:32
				t0:32 = mem32[r0 + bt.Program.user_cbase]
				mem32[stack + frame.sd + gt.GpuShaderDesc.user_cbase] = t0:32
				t0:32 = mem32[r0 + bt.Program.branchstack]
				mem32[stack + frame.sd + gt.GpuShaderDesc.branchstack] = t0:32
				t0:32 = mem32[r0 + bt.Program.local_x]
				mem32[stack + frame.sd + gt.GpuShaderDesc.local_x] = t0:32
				t0:32 = mem32[r0 + bt.Program.local_y]
				mem32[stack + frame.sd + gt.GpuShaderDesc.local_y] = t0:32
				t0:32 = mem32[r0 + bt.Program.local_z]
				mem32[stack + frame.sd + gt.GpuShaderDesc.local_z] = t0:32
				t0:32 = mem32[r0 + bt.Program.num_bufs]
				mem32[stack + frame.sd + gt.GpuShaderDesc.num_bufs] = t0:32

				// Upload shader binary into 256B-aligned GPU shader_arena via amd.pipeline_create
				a0 := ap
				addr_stack @a1, frame.sd
				a2 = st
				a2 += AmdState.shader_arena
				invoke amd.pipeline_create
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t0 = PIPE_COMPUTE
				mem32[ap + AmdPipe.kind] = t0:32
				t0:32 = mem32[desc + bt.ComputeDesc.flags]
				if t0:32 == bt.COMPUTE_FLAG_WAVE64 then
					t0 = acs.AMD_CS_FLAG_WAVE64
				end
				mem8[ap + AmdPipe.cs_flags] = t0:32

				a0 := st
				a1 = bt.ResKind.PIPELINE
				a2 := out
				invoke core.table_alloc
				if r0 ~= bt.Status.OK then
					goto .done
				end
				a0 := st
				a1 = mem64[out]
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 ~= 0 then
					mem64[r0 + bt.ResSlot.aux0] = ap
				end
				t0:32 = mem32[st + AmdState.pipe_next]
				t0:32 += 1
				mem32[st + AmdState.pipe_next] = t0:32
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.alive]
				mem32[dev + bt.Device.res_alive] = t0:32
				r0 = bt.Status.OK
				.done:
				t0 = mem64[stack + frame.low_scr]
				if t0 ~= 0 then
					mem64[stack + frame.ret_v] = r0
					a0 := t0
					movi @a1, 65536
					invoke vm.free
					r0 = mem64[stack + frame.ret_v]
				end
			end
			ret
		end

	_stencil_functions:
		byte ag3d.FRAG_NOTEQUAL, ag3d.FRAG_LESS, ag3d.FRAG_LEQUAL, ag3d.FRAG_GREATER
		byte ag3d.FRAG_GEQUAL, ag3d.FRAG_EQUAL, ag3d.FRAG_ALWAYS, ag3d.FRAG_NEVER

	new_gfx:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, mode @ abi.arg5
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, ap @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vs_buf: gt.GpuBuffer, fs_buf: gt.GpuBuffer, vs_p: u64, fs_p: u64, vs_low: bt.Program, fs_low: bt.Program, vs_scr: u64, fs_scr: u64, ret_v: i64, slot_offset: u32, target_count: u32, line_width: u32), align 16
				t0 = 0
				mem64[stack + frame.vs_scr] = t0
				mem64[stack + frame.fs_scr] = t0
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
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[desc + bt.GfxDesc.cull]
				if t0:32 >u bt.Cull.FRONT then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.GfxDesc.topology]
				movi @t1:32, 0xffff ^ bt.GFX_DEPTH_CLAMP ^ bt.GFX_FLAG_STENCIL
				t1:32 &= t0:32
				a3:32 = t0:32
				a3:32 >>= bt.GFX_LINE_WIDTH_SHIFT
				match t1
					when bt.Topology.LINES, bt.Topology.LINE_STRIP, bt.Topology.TRIANGLES | bt.GFX_WIREFRAME, bt.Topology.TRI_STRIP | bt.GFX_WIREFRAME, bt.Topology.TRI_FAN | bt.GFX_WIREFRAME then
						if a3:32 == 0 then
							a3 = 8
						end
					when bt.Topology.TRIANGLES, bt.Topology.TRI_STRIP, bt.Topology.TRI_FAN, bt.Topology.POINTS then
						if a3:32 ~= 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
					else
						r0 = bt.Status.INVALID
						goto .done
				end
				mem32[stack + frame.line_width] = a3:32
				if t0:32 >u bt.Topology.POINTS then
					t0:32 = mem32[st + AmdState.adapter_flags]
					t0:32 &= bt.CAP_RASTER_MODES
					if t0:32 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				t0:32 = mem32[desc + bt.GfxDesc.flags]
				t0:32 &= bt.GfxFlags.VRS_2X2
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.adapter_flags]
					t0:32 &= bt.CAP_VRS
					if t0:32 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.inject_mask]
				t0:32 &= FAULT_GFX
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = smem32[st + AmdState.faults + AmdFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.OOM
					end
					goto .done
				end
				t0:32 = mem32[st + AmdState.pipe_next]
				t1:32 = mem32[st + AmdState.pipe_cap]
				if t0:32 >=u t1:32 then
					r0 = bt.Status.OOM
					goto .done
				end
				ap = AmdPipe.SIZE
				ap *= t0
				t1 = mem64[st + AmdState.pipes_ptr]
				ap += t1

				t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
				if t0:32 == bt.Format.D32F_S8 then
					t1:32 = mem32[st + AmdState.adapter_flags]
					t1:32 &= bt.CAP_STENCIL
					if t1:32 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				elseif t0:32 ~= bt.Format.NONE then
					if t0:32 ~= bt.Format.D32F then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				t1 = 0
				mem64[ap + AmdPipe.stencil_depth] = t1
				mem64[ap + AmdPipe.stencil_masks] = t1
				t1:32 = mem32[desc + bt.GfxDesc.topology]
				t1:32 &= bt.GFX_FLAG_STENCIL
				if t1:32 == 0 then
					goto .blend_desc
				end
				if t0:32 ~= bt.Format.D32F_S8 then
					goto .bad_stencil
				end
				t0:32 = mem32[desc + bt.GfxDesc.flags]
				t0:32 >>= bt.GFX_BLEND1_SHIFT
				if t0:32 == (bt.GFX_FLAG_SLOT_BLEND >> bt.GFX_BLEND1_SHIFT) then
					goto .bad_stencil
				end
				t0:32 = mem32[desc + bt.GfxStencilDesc.stencil_flags]
				if t0:32 == 0 then
					goto .blend_desc
				elseif t0:32 >u 3 then
					goto .bad_stencil
				elseif t0:32 == bt.STENCIL_TWO_SIDED then
					goto .bad_stencil
				end
				a0 = desc
				a0 += bt.GfxStencilDesc.front
				.stencil_face:
				t0:32 = mem32[a0 + bt.StencilFace.cmp]
				if t0:32 >u 7 then
					goto .bad_stencil
				end
				addr.near @a4, _stencil_functions
				a4:32 = mem8[a4 + t0]
				a1 = 0
				a2 = bt.StencilFace.zfail_op
				.stencil_op:
				t0:32 = mem8[a0 + a2]
				if t0:32 >u bt.StencilOp.DECR_WRAP then
					goto .bad_stencil
				elseif t0:32 == 2 then
					goto .bad_stencil
				elseif t0:32 == 4 then
					goto .bad_stencil
				end
				a1:32 <<= 4
				a1:32 |= t0:32
				a2 -= 1
				if a2 >=u bt.StencilFace.fail_op then
					goto .stencil_op
				end
				a3:32 = mem32[a0 + bt.StencilFace.op_val]
				if a3:32 == 0 then
					a3 = 1 // GFX10 ADD/SUB uses STENCILOPVAL, not an implicit unit.
				elseif a3:32 >u 255 then
					goto .bad_stencil
				end
				a3:32 <<= 16
				t0:32 = mem16[a0 + bt.StencilFace.read_mask]
				a3:32 |= t0:32
				a3:32 <<= 8
				t0:32 = mem8[a0 + bt.StencilFace.ref]
				a3:32 |= t0:32
				t0:32 = mem32[ap + AmdPipe.stencil_depth]
				if t0:32 == 0 then
					a4:32 <<= ag3d.DB_DEPTH_CONTROL_STENCILFUNC_SHIFT
					a4:32 |= ag3d.DB_DEPTH_CONTROL_STENCIL_ENABLE_MASK
					mem32[ap + AmdPipe.stencil_depth] = a4:32
					mem32[ap + AmdPipe.stencil_control] = a1:32
					mem32[ap + AmdPipe.stencil_masks] = a3:32
					t0:32 = mem32[desc + bt.GfxStencilDesc.stencil_flags]
					t0:32 &= bt.STENCIL_TWO_SIDED
					if t0:32 ~= 0 then
						a0 += bt.StencilFace.SIZE
						goto .stencil_face
					end
				else
					a4:32 <<= ag3d.DB_DEPTH_CONTROL_STENCILFUNC_BF_SHIFT
					a4:32 |= ag3d.DB_DEPTH_CONTROL_BACKFACE_ENABLE_MASK
					a4:32 |= t0:32
					mem32[ap + AmdPipe.stencil_depth] = a4:32
					a1:32 <<= 12
					t0:32 = mem32[ap + AmdPipe.stencil_control]
					a1:32 |= t0:32
					mem32[ap + AmdPipe.stencil_control] = a1:32
					mem32[ap + AmdPipe.stencil_masks + 4] = a3:32
				end
				goto .blend_desc
				.bad_stencil:
				r0 = bt.Status.INVALID
				goto .done
				.blend_desc:
				t1:32 = mem32[desc + bt.GfxDesc.color_count]
				t0:32 = mem32[desc + bt.GfxDesc.flags]
				t0:32 >>= bt.GFX_BLEND1_SHIFT
				a2:32 = mem32[desc + bt.GfxDesc.blend]
				a4 = 0
				mem8[ap + AmdPipe.dual_source] = a4
				mem16[ap + AmdPipe.write_mask_hi] = a4
				mem32[ap + AmdPipe.uses_constants] = a4:32
				if t0:32 == (bt.GFX_FLAG_SLOT_BLEND >> bt.GFX_BLEND1_SHIFT) then
					if a2:32 == bt.GfxMrt8Desc.SIZE then
						r0 = bt.Status.INVALID
						if t1:32 == 0 then
							goto .done
						elseif t1:32 >u 8 then
							goto .done
						end
						a0:32 = mem32[desc + bt.GfxMrt8Desc.extra_write_masks]
						mem16[ap + AmdPipe.write_mask_hi] = a0
						// Fold the high modes first; the four legacy nibbles follow below.
						a1 = t1
						while a1 >u 4 do
							a1 -= 1
							a4:32 <<= 4
							a0 = desc
							a0 += bt.GfxMrt8Desc.extra_blends - 16
							a0:32 = mem32[a0 + a1 * 4]
							if a0:32 ~= 0 then
								a0 = desc
								a0 += bt.GfxMrt8Desc.extra_color_fmt - 16
								a0:32 = mem32[a0 + a1 * 4]
								if a0:32 == bt.Format.R32U then
									r0 = bt.Status.UNSUPPORTED
									goto .done
								end
								a4:32 |= _CUSTOM
							end
						end
						goto .blend_modes
					end
				end
				if t1:32 == 0 then
					a0:32 = mem32[desc + bt.GfxDesc.color_fmt]
					if a0:32 ~= bt.Format.NONE then
						t1 = 1
					end
				elseif t1:32 >u 4 then
					r0 = bt.Status.INVALID
					goto .done
				end
				.blend_modes:
				a3:32 = mem32[desc + bt.GfxDesc.flags]
				a3:32 &= bt.GFX_EQUATION_BITS
				if t0:32 == (bt.GFX_FLAG_LOGIC >> bt.GFX_BLEND1_SHIFT) then
					r0 = bt.Status.INVALID
					if a3:32 ~= 0 then
						goto .done
					end
					if a2:32 >u 15 then
						goto .done
					end
					if t1:32 == 0 then
						goto .done
					end
					a0 = desc
					a0 += bt.GfxDesc.color_fmt
					a1 = 0
					while a1:32 <u t1:32 do
						t0:32 = mem32[a0 + a1 * 4]
						if t0:32 ~= bt.Format.R8 then
							t0:32 -= bt.Format.RGBA8
							if t0:32 >u (bt.Format.BGRA8 - bt.Format.RGBA8) then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
						end
						a1 += 1
					end
					// Identity operations need neither a destination read nor an RB+ override.
					if a2:32 == bt.LOGIC_COPY then
						a4 = 0
						goto .store_blends
					elseif a2:32 == bt.LOGIC_NO_OP then
						a4 = _KEEP_DESTINATION
						goto .store_blends
					end
					// Replicate the two-input truth table across both ROP3 pattern values.
					t0:32 = a2:32
					t0:32 <<= 4
					t0:32 |= a2:32
					t0:32 <<= ag3d.CB_COLOR_CONTROL_ROP3_SHIFT
					t0:32 += (ag3d.CB_NORMAL << ag3d.CB_COLOR_CONTROL_MODE_SHIFT) | ag3d.CB_COLOR_CONTROL_DISABLE_DUAL_QUAD_MASK
					mem32[ap + AmdPipe.color_control] = t0:32
					a4 = _LOGIC
					goto .store_blends
				elseif t0:32 == (bt.GFX_FLAG_SLOT_BLEND >> bt.GFX_BLEND1_SHIFT) then
					if a2:32 == bt.GfxMrt8Desc.SIZE then
						goto .slot_modes
					elseif a2:32 ~= bt.GfxBlendDesc.SIZE then
						r0 = bt.Status.INVALID
						goto .done
					end
					goto .custom_slots
				elseif t0:32 == (bt.GFX_FLAG_CUSTOM_BLEND >> bt.GFX_BLEND1_SHIFT) then
					.custom_slots:
					if a3:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					.slot_modes:
					mode = _CUSTOM
					t0 = 0
				else
					// Reject overlapping modes or secondary presets in either extended mode.
					if t0:32 >u (bt.GFX_BLEND_BITS >> bt.GFX_BLEND1_SHIFT) then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a2:32 >u bt.Blend.ADDITIVE then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 <<= 2
					t0:32 |= a2:32
					mode = 4
				end
				a3:32 >>= bt.GFX_EQUATION_SHIFT
				// Merge the equation bit with each preset once, not on every bind.
				a1 = 4
				while a1:32 ~= 0 do
					a1 -= 1
					a2:32 = t0:32
					a2:32 >>= 6
					a2:32 &= 3
					a0:32 = a3:32
					a0:32 &= 8
					if a0:32 ~= 0 then
						a2:32 |= mode:32
					end
					a4:32 <<= 4
					a4:32 |= a2:32
					if a2:32 ~= 0 then
						if a1:32 >=u t1:32 then
							r0 = bt.Status.INVALID
							goto .done
						end
						a0 = desc
						a0 += bt.GfxDesc.color_fmt
						a2:32 = mem32[a0 + a1 * 4]
						if a2:32 == bt.Format.R32U then
							r0 = bt.Status.UNSUPPORTED
							goto .done
						end
					end
					t0:32 <<= 2
					a3:32 <<= 1
				end
				.store_blends:
				mem32[ap + AmdPipe.blends] = a4:32
				t0:32 = mem32[desc + bt.GfxDesc.flags]
				t0:32 &= bt.GFX_FLAG_CUSTOM_BLEND
				if t0:32 ~= 0 then
					mem32[stack + frame.target_count] = t1:32
					a4 = 0
					// A slot's byte offset is also its mode nibble's bit offset.
					while a4 <u 32 do
						t0:32 = mem32[ap + AmdPipe.blends]
						t0:32 >>= a4:32
						t0:32 &= 15
						if t0:32 == _CUSTOM then
							mem32[stack + frame.slot_offset] = a4:32
							a0 = ap
							a0 += a4
							a2:32 = mem32[desc + bt.GfxDesc.flags]
							a2:32 >>= bt.GFX_BLEND1_SHIFT
							if a2:32 == (bt.GFX_FLAG_SLOT_BLEND >> bt.GFX_BLEND1_SHIFT) then
								a1 = desc
								if a4 <u 16 then
									a1 += bt.GfxBlendDesc.blends
								else
									a1 += bt.GfxMrt8Desc.extra_blends - 16
								end
								a1:32 = mem32[a1 + a4]
								a2 = 1
								t0:32 = mem32[desc + bt.GfxDesc.color_count]
								if t0:32 == 1 then
									a2 = 2
								end
							else
								a1:32 = mem32[desc + bt.GfxDesc.blend]
								a2 = 0
							end
							invoke _custom_blend
							if r0 <s 0 then
								goto .done
							end
							if r0 ~= 0 then
								mem32[ap + AmdPipe.uses_constants] = r0:32
							end
							a4:32 = mem32[stack + frame.slot_offset]
						end
						a4 += 4
					end
					t0:32 = mem32[ap + AmdPipe.uses_constants]
					if t0:32 ~= 0 then
						a0 = mem64[desc + bt.GfxBlendDesc.constants]
						a1 = mem64[desc + bt.GfxBlendDesc.constants + 8]
						mem64[ap + AmdPipe.constants] = a0
						mem64[ap + AmdPipe.constants + 8] = a1
					end
					t1:32 = mem32[stack + frame.target_count]
				end
				a2 = 0
				t1 <<= 2
				while t1 >u 0 do
					t1 -= 4
					a0 = desc
					if t1 <u 16 then
						a0 += bt.GfxDesc.color_fmt
					else
						a0 += bt.GfxMrt8Desc.extra_color_fmt - 16
					end
					a0:32 = mem32[a0 + t1]
					invoke _fmt_to_swap
					if r0 <s 0 then
						goto .done
					end
					r0 += 1
					a2 <<= 8
					a2 |= r0
				end
				mem64[ap + AmdPipe.color_formats] = a2

				// Resolve ProgramKind.BUNDLE for VS and FS (prefer RDNA3 on GFX11+, else RDNA2; fallback to SHADER_IR)
				a0 := desc
				a0 += bt.GfxDesc.vs
				a1 = bt.IsaId.AMD_RDNA2
				a2 = bt.IsaId.AMD_RDNA3
				t0:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_major]
				if t0:32 >=u 11 then
					a1 = bt.IsaId.AMD_RDNA3
					a2 = bt.IsaId.AMD_RDNA2
				end
				invoke core.resolve_program
				if r0 == 0 then
					a0 := desc
					a0 += bt.GfxDesc.vs
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
					if r0 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				t0:32 = mem32[r0 + bt.Program.kind]
				t1:32 = mem32[r0 + bt.Program.isa_id]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					goto .lower_vs
				elseif t1:32 == bt.IsaId.SHADER_IR then
					.lower_vs:
					a0 := r0
					a1:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_major]
					a2 = shir.SH_STAGE_VERTEX
					addr_stack @a3, frame.vs_low
					a4 = 0
					invoke _amd_lower_ir
					if r0 ~= bt.Status.OK then
						goto .done
					end
					t0 = mem64[stack + frame.vs_low + bt.Program.code_ptr]
					mem64[stack + frame.vs_scr] = t0
					addr_stack @r0, frame.vs_low
				end
				mem64[stack + frame.vs_p] = r0

				a0 := desc
				a0 += bt.GfxDesc.fs
				a1 = bt.IsaId.AMD_RDNA2
				a2 = bt.IsaId.AMD_RDNA3
				t0:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_major]
				if t0:32 >=u 11 then
					a1 = bt.IsaId.AMD_RDNA3
					a2 = bt.IsaId.AMD_RDNA2
				end
				invoke core.resolve_program
				if r0 == 0 then
					a0 := desc
					a0 += bt.GfxDesc.fs
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
					if r0 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				t0:32 = mem32[r0 + bt.Program.kind]
				t1:32 = mem32[r0 + bt.Program.isa_id]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					goto .lower_fs
				elseif t1:32 == bt.IsaId.SHADER_IR then
					.lower_fs:
					a0 := r0
					a1:32 = mem32[st + AmdState.amd_dev + amd.GpuDevice.rt + amdgpu.AmdgpuDevice.gfx_major]
					a2 = shir.SH_STAGE_FRAGMENT
					addr_stack @a3, frame.fs_low
					a4 = 0
					invoke _amd_lower_ir
					if r0 ~= bt.Status.OK then
						goto .done
					end
					t0 = mem64[stack + frame.fs_low + bt.Program.code_ptr]
					mem64[stack + frame.fs_scr] = t0
					addr_stack @r0, frame.fs_low
				end
				mem64[stack + frame.fs_p] = r0

				// Upload VS binary into 256B-aligned GPU shader_arena
				t1 = mem64[stack + frame.vs_p]
				t0 = mem64[t1 + bt.Program.code_bytes]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 = st
				a0 += AmdState.shader_arena
				a1 := t0
				a2 = 256
				a3 = gt.GPU_MEM_SHADER_CODE
				addr_stack @a4, frame.vs_buf
				invoke gmem.arena_alloc
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t1 = mem64[stack + frame.vs_p]
				a0 = mem64[stack + frame.vs_buf + gt.GpuBuffer.cpu_va]
				a1 = mem64[t1 + bt.Program.code_ptr]
				a2 = mem64[t1 + bt.Program.code_bytes]
				invoke core._copy

				// Upload FS binary into 256B-aligned GPU shader_arena
				t1 = mem64[stack + frame.fs_p]
				t0 = mem64[t1 + bt.Program.code_bytes]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 = st
				a0 += AmdState.shader_arena
				a1 := t0
				a2 = 256
				a3 = gt.GPU_MEM_SHADER_CODE
				addr_stack @a4, frame.fs_buf
				invoke gmem.arena_alloc
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t1 = mem64[stack + frame.fs_p]
				a0 = mem64[stack + frame.fs_buf + gt.GpuBuffer.cpu_va]
				a1 = mem64[t1 + bt.Program.code_ptr]
				a2 = mem64[t1 + bt.Program.code_bytes]
				invoke core._copy

				// Populate AmdPipe GFX record
				t1 = mem64[stack + frame.vs_p]
				t0 = mem64[stack + frame.vs_buf + gt.GpuBuffer.gpu_va]
				mem64[ap + AmdPipe.gpipe + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va] = t0
				t0:32 = mem32[t1 + bt.Program.full_regs]
				mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.full_regs] = t0:32
				t0:32 = mem32[t1 + bt.Program.const_vec4s]
				mem32[ap + AmdPipe.vs_params] = t0:32
				t1 = mem64[stack + frame.fs_p]
				t0 = mem64[stack + frame.fs_buf + gt.GpuBuffer.gpu_va]
				mem64[ap + AmdPipe.fs_va] = t0
				t0:32 = mem32[t1 + bt.Program.full_regs]
				mem32[ap + AmdPipe.fs_vgprs] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.cull]
				mem8[ap + AmdPipe.cull] = t0
				t0:32 = mem32[desc + bt.GfxDesc.vb_stride]
				mem32[ap + AmdPipe.vb_stride] = t0:32

				// Translate blend & depth_write to GPU_PASS_* / AMD_GFX_DRAW_* flags
				t0 = 0
				t1:32 = mem16[ap + AmdPipe.blends]
				t1:32 &= 15
				if t1:32 == _KEEP_DESTINATION then
					movi @t0:32, agfx.AMD_GFX_DRAW_COLOR_BITS
				elseif t1:32 >=u _CUSTOM then
					goto .depth_flags
				elseif t1:32 >=u 4 then
					t0:32 = t1:32
					t0:32 &= 3
					t0:32 <<= 5
					t0:32 |= agfx.AMD_GFX_DRAW_EQUATION
				elseif t1:32 == bt.Blend.PREMUL then
					t0 |= gt.GPU_PASS_BLEND_PREMUL
				elseif t1:32 == bt.Blend.ADDITIVE then
					t0 |= gt.GPU_PASS_BLEND_ADDITIVE
				elseif t1:32 == bt.Blend.ALPHA then
					t0 |= agfx.AMD_GFX_DRAW_BLEND_ALPHA
				end
				.depth_flags:
				t1:32 = mem32[desc + bt.GfxDesc.depth_fmt]
				if t1:32 ~= bt.Format.NONE then
					t1:32 = mem32[desc + bt.GfxDesc.depth_write]
					if t1:32 == bt.DepthWrite.OFF then
						t0 |= gt.GPU_PASS_DEPTH_NO_WRITE
					else
						t1:32 = mem32[desc + bt.GfxDesc.flags]
						t1:32 &= bt.GfxFlags.DEPTH_NO_WRITE
						if t1:32 ~= 0 then
							t0 |= gt.GPU_PASS_DEPTH_NO_WRITE
						end
					end
				end
				t1:32 = mem32[desc + bt.GfxDesc.flags]
				t1:32 &= bt.GfxFlags.ALPHA_KILL
				if t1:32 ~= 0 then
					t0 |= gt.GPU_PASS_KILL_ENABLE
				end
				t1:32 = mem32[desc + bt.GfxDesc.flags]
				t1:32 &= bt.GfxFlags.VRS_2X2
				t1:32 <<= 10
				t0:32 |= t1:32
				t1:32 = mem32[desc + bt.GfxDesc.flags]
				t1:32 &= bt.GFX_COLOR_MASK_BITS
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[ap + AmdPipe.pass_flags] = t0:32

				// Map GfxDesc.depth_cmp -> GFX10 DB_DEPTH_CONTROL.ZFUNC (FRAG_*)
				t1:32 = mem32[desc + bt.GfxDesc.depth_cmp]
				t0 = ag3d.FRAG_LESS
				match t1
					when bt.Compare.LESS then
						t0 = ag3d.FRAG_LESS
					when bt.Compare.LEQUAL then
						t0 = ag3d.FRAG_LEQUAL
					when bt.Compare.GREATER then
						t0 = ag3d.FRAG_GREATER
					when bt.Compare.GEQUAL then
						t0 = ag3d.FRAG_GEQUAL
					when bt.Compare.EQUAL then
						t0 = ag3d.FRAG_EQUAL
					when bt.Compare.ALWAYS then
						t0 = ag3d.FRAG_ALWAYS
					when bt.Compare.NEVER then
						t0 = ag3d.FRAG_NEVER
				end
				mem8[ap + AmdPipe.depth_cmp] = t0

				// Map GfxDesc.topology -> GFX10 VGT_PRIMITIVE_TYPE (DI_PT_*)
				t1:32 = mem32[desc + bt.GfxDesc.topology]
				t0:32 = t1:32
				t0:32 &= bt.GFX_DEPTH_CLAMP
				t0:32 >>= 9
				mem8[ap + AmdPipe.depth_clamp] = t0
				t0:32 = mem32[stack + frame.line_width]
				mem16[ap + AmdPipe.line_width] = t0
				t1:32 &= 255
				t0 = apm4r.DI_PT_TRILIST
				match t1
					when bt.Topology.TRI_STRIP then
						t0 = 6
					when bt.Topology.LINES then
						t0 = 2
					when bt.Topology.POINTS then
						t0 = 1
					when bt.Topology.LINE_STRIP then
						t0 = 3
					when bt.Topology.TRI_FAN then
						t0 = 5
				end
				mem8[ap + AmdPipe.topology] = t0

				movi @t1, ag3d.PA_SU_SC_MODE_CNTL_VTX_WINDOW_OFFSET_ENABLE_MASK
				t0:32 = mem8[ap + AmdPipe.cull]
				if t0:32 == bt.Cull.BACK then
					t1:32 |= ag3d.PA_SU_SC_MODE_CNTL_CULL_BACK_MASK
				elseif t0:32 == bt.Cull.FRONT then
					t1:32 |= ag3d.PA_SU_SC_MODE_CNTL_CULL_FRONT_MASK
				end
				t0:32 = mem32[ap + AmdPipe.stencil_depth]
				if t0:32 ~= 0 then
					t0:32 = mem32[desc + bt.GfxDesc.front]
					if t0:32 == bt.Front.CW then
						t1:32 |= ag3d.PA_SU_SC_MODE_CNTL_FACE_MASK
					end
				end
				t0:32 = mem32[desc + bt.GfxDesc.topology]
				t0:32 &= bt.GFX_WIREFRAME
				if t0:32 ~= 0 then
					// POLY_MODE_DUAL, both face types LINE.
					movi @t0:32, (1 << ag3d.PA_SU_SC_MODE_CNTL_POLY_MODE_SHIFT) | (1 << ag3d.PA_SU_SC_MODE_CNTL_POLYMODE_FRONT_PTYPE_SHIFT) | (1 << ag3d.PA_SU_SC_MODE_CNTL_POLYMODE_BACK_PTYPE_SHIFT)
					t1:32 |= t0:32
				end
				t0 = mem64[desc + bt.GfxDesc.depth_bias_const]
				mem64[ap + AmdPipe.depth_bias_const] = t0
				if t0 ~= 0 then
					t1:32 |= ag3d.PA_SU_SC_MODE_CNTL_POLY_OFFSET_FRONT_ENABLE_MASK
					t1:32 |= ag3d.PA_SU_SC_MODE_CNTL_POLY_OFFSET_BACK_ENABLE_MASK
				end
				mem32[ap + AmdPipe.raster] = t1:32
				t0 = PIPE_GFX
				mem32[ap + AmdPipe.kind] = t0:32

				a0 := st
				a1 = bt.ResKind.PIPELINE
				a2 := out
				invoke core.table_alloc
				if r0 ~= bt.Status.OK then
					goto .done
				end
				a0 := st
				a1 = mem64[out]
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 ~= 0 then
					mem64[r0 + bt.ResSlot.aux0] = ap
				end
				t0:32 = mem32[st + AmdState.pipe_next]
				t0:32 += 1
				mem32[st + AmdState.pipe_next] = t0:32
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.alive]
				mem32[dev + bt.Device.res_alive] = t0:32
				r0 = bt.Status.OK
				.done:
				mem64[stack + frame.ret_v] = r0
				t0 = mem64[stack + frame.vs_scr]
				if t0 ~= 0 then
					a0 := t0
					movi @a1, 65536
					invoke vm.free
				end
				t0 = mem64[stack + frame.fs_scr]
				if t0 ~= 0 then
					a0 := t0
					movi @a1, 65536
					invoke vm.free
				end
				r0 = mem64[stack + frame.ret_v]
			end
			ret
		end

	free_pipeline:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, st @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := st
				a2 = bt.ResKind.PIPELINE
				invoke core.table_free
				t0:32 = mem32[st + AmdState.res_tbl + bt.ResTable.alive]
				mem32[dev + bt.Device.res_alive] = t0:32
				.done:
			end
			ret
		end

	begin:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, cmd @ abi.s1, ib @ abi.s2
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cb: gt.GpuCmdBuf, gb: gt.GpuBuffer), align 16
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
				dev := a0
				cmd := a1
				ib := a2

				t0 = mem64[ib + bt.Buffer.gpu_va]
				mem64[stack + frame.gb + gt.GpuBuffer.gpu_va] = t0
				t0 = mem64[ib + bt.Buffer.cpu_va]
				mem64[stack + frame.gb + gt.GpuBuffer.cpu_va] = t0
				t0 = mem64[ib + bt.Buffer.size]
				mem64[stack + frame.gb + gt.GpuBuffer.size] = t0
				t0 = 0
				mem64[stack + frame.gb + gt.GpuBuffer.offset] = t0

				addr_stack @a0, frame.cb
				addr_stack @a1, frame.gb
				invoke amd.cmd_begin
				if r0 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem64[cmd + bt.Cmd.dev] = dev
				t0 = mem64[dev + bt.Device.ops]
				mem64[cmd + bt.Cmd.ops] = t0
				t0 = mem64[ib + bt.Buffer.gpu_va]
				mem64[cmd + bt.Cmd.ib_gpu_va] = t0
				t0 = mem64[ib + bt.Buffer.cpu_va]
				mem64[cmd + bt.Cmd.ib_cpu_va] = t0
				t0 = mem64[ib + bt.Buffer.size]
				mem64[cmd + bt.Cmd.ib_cap] = t0
				t0 = 0
				mem64[cmd + bt.Cmd.cursor] = t0
				mem64[cmd + bt.Cmd.cur_pipe] = t0
				mem32[cmd + bt.Cmd.flags] = t0:32
				mem32[cmd + bt.Cmd.err] = t0:32
				t0 = bt.CmdState.RECORDING
				mem32[cmd + bt.Cmd.state] = t0:32
				t0 = mem64[dev + bt.Device.state]
				if t0 ~= 0 then
					r0 = 0
					mem32[t0 + AmdState.pass_export_bo] = r0:32
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	finish:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cmd @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, locals(cb: gt.GpuCmdBuf), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.RECORDING then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load
				addr_stack @a0, frame.cb
				invoke amd.cmd_end
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				t0 = bt.CmdState.FINISHED
				mem32[cmd + bt.Cmd.state] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	bind:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, h @ abi.s1, st @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				h := a1
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				a0 := st
				a1 := h
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem64[cmd + bt.Cmd.cur_pipe] = h
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// constants(cmd, stage, gpu_va_or_ptr, bytes) — binds VS/FS/CS uniform buffer VA or stages host push constants
	constants:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0, stage @ abi.s1, ptr @ abi.s2, bytes @ abi.s3, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[a0 + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				stage:32 = a1:32
				ptr := a2
				bytes:32 = a3:32
				t0:32 = stage:32
				t0:32 &= bt.Stage.VERTEX | bt.Stage.FRAGMENT
				if t0:32 ~= 0 then
					a0 := st
					a1 := ptr
					a2:32 = bytes:32
					invoke _resolve_push_va
					t0:32 = stage:32
					t0:32 &= bt.Stage.VERTEX
					if t0:32 ~= 0 then
						mem64[st + AmdState.vs_unif_va] = r0
					end
					t0:32 = stage:32
					t0:32 &= bt.Stage.FRAGMENT
					if t0:32 ~= 0 then
						mem64[st + AmdState.fs_unif_va] = r0
					end
				end
				t0:32 = stage:32
				t0:32 &= bt.Stage.VS_BUF
				if t0:32 ~= 0 then
					mem64[st + AmdState.vs_buf_va] = ptr
				end
				t0:32 = stage:32
				t0:32 &= bt.Stage.COMPUTE
				if t0:32 ~= 0 then
					if ptr ~= 0 then
						if bytes:32 == 0 then
							mem64[st + AmdState.cs_buf_va + 0] = ptr
						else
							// Check if ptr is a GPU VA -> cs_buf_va[0]
							t0:32 = mem32[st + AmdState.mmu + pm4v.Pm4MmuTable.count]
							if t0:32 >u 0 then
								a0 = st
								a0 += AmdState.mmu
								a1 := ptr
								a2 = 4
								a3 = 0
								invoke pm4v.mmu_lookup
								if r0 ~= 0 then
									mem64[st + AmdState.cs_buf_va + 0] = ptr
									goto .cs_done
								end
							end
							// Host block of 32..64B starting with a valid GPU VA -> { cs_buf_va[4], cs_push[0..7] }
							if bytes:32 >=u 32 then
								if bytes:32 <=u 64 then
									t0 = mem64[ptr + 0]
									if t0 ~= 0 then
										a0 = st
										a0 += AmdState.mmu
										a1 := t0
										a2 = 4
										a3 = 3
										invoke pm4v.mmu_lookup
										if r0 ~= 0 then
											a0 = st
											a0 += AmdState.cs_buf_va
											a1 := ptr
											a2:32 = bytes:32
											invoke core._copy
											goto .cs_done
										end
									end
								end
							end
							// Compute push constants (up to 128 bytes -> st.cs_push[0..31])
							a2:32 = bytes:32
							if a2:32 >u 128 then
								a2 = 128
							end
							a0 = st
							a0 += AmdState.cs_push
							a1 := ptr
							invoke core._copy
						end
						.cs_done:
					end
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	begin_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cmd @ abi.s0, pass @ abi.s1, st @ abi.s2, rp @ abi.s3, idx @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(att_p: u64, cb: gt.GpuCmdBuf), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				pass := a1
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.RECORDING then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[pass + bt.Pass.flags]
				t0:32 = t1:32
				t0:32 &= bt.PASS_FLAG_CLEAR_STENCIL
				if t0:32 ~= 0 then
					movi @t0:32, ~(bt.PASS_FLAG_CLEAR_STENCIL | (255 << bt.PASS_CLEAR_STENCIL_SHIFT))
					t1:32 &= t0:32
				end
				t0:32 = mem32[pass + bt.Pass.color_count]
				if t1:32 == bt.PASS_FLAG_MRT8 then
					r0 = bt.Status.INVALID
					if t0:32 <=u 4 then
						goto .done
					elseif t0:32 >u 8 then
						goto .done
					end
				elseif t1:32 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				elseif t0:32 >u 4 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t0:32 == 0 then
					t1 = mem64[pass + bt.Pass.depth_tex]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
				end
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = 0
				mem32[st + AmdState.pass_export_bo] = t0:32
				mem64[st + AmdState.color_formats] = t0
				t0:32 = mem32[pass + bt.Pass.color_count]
				mem32[st + AmdState.pass_color_count] = t0:32
				rp = st
				rp += AmdState.cur_pass
				a0 := rp
				a1 = gt.GpuRenderPass.SIZE
				invoke core._zero

				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load

				// Resolve color0 texture attachment (or NONE for depth-only pass)
				t0:32 = mem32[pass + bt.Pass.color_count]
				if t0:32 >u 0 then
					a0 := st
					a1 = mem64[pass + bt.Pass.color + bt.Attach.tex]
					a2 = bt.ResKind.TEXTURE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[r0 + bt.ResSlot.flags]
					t0:32 >>= 8
					if t0:32 >u 1 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					t0 = mem64[r0 + bt.ResSlot.aux0]
					t0 >>= 32
					mem32[st + AmdState.pass_export_bo] = t0:32
					t0 = mem64[r0 + bt.ResSlot.va]
					mem64[rp + gt.GpuRenderPass.color_gpu_va] = t0
					t0 = mem64[r0 + bt.ResSlot.w]
					mem64[rp + gt.GpuRenderPass.width] = t0
					t0 = mem64[r0 + bt.ResSlot.aux1]
					mem32[rp + gt.GpuRenderPass.color_pitch] = t0:32
					t0 >>= 32
					mem32[st + AmdState.mrt0_format] = t0:32
					a0:32 = t0:32
					invoke _fmt_to_swap
					if r0 <s 0 then
						goto .done
					end
					mem32[rp + gt.GpuRenderPass.color_swap] = r0:32
					r0 += 1
					mem8[st + AmdState.color_formats] = r0
					t0:32 = mem32[pass + bt.Pass.color + bt.Attach.load]
					if t0:32 == bt.Load.CLEAR then
						addr_stack @a0, frame.cb
						a1 = mem64[rp + gt.GpuRenderPass.color_gpu_va]
						a2:32 = mem32[rp + gt.GpuRenderPass.color_pitch]
						t0:32 = mem32[rp + gt.GpuRenderPass.height]
						a2 *= t0
						a3 := pass
						a3 += bt.Pass.color
						a4:32 = mem32[st + AmdState.mrt0_format]
						invoke _clear_attachment
						if r0 ~= bt.Status.OK then
							goto .done
						end
					end

					// Resolve optional MRT 1..7 attachments
					idx = 1
					.bp_mrt_lp:
					t0:32 = mem32[st + AmdState.pass_color_count]
					if idx:32 <u t0:32 then
						t1 = idx
						t1 <<= 5
						t1 += pass
						if idx <u 4 then
							t1 += bt.Pass.color
						else
							t1 += bt.PassMrt8.extra_color - 4 * bt.Attach.SIZE
						end
						mem64[stack + frame.att_p] = t1
						a0 := st
						a1 = mem64[t1 + bt.Attach.tex]
						a2 = bt.ResKind.TEXTURE
						invoke core.table_get
						if r0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						t0:32 = mem32[r0 + bt.ResSlot.flags]
						t0:32 >>= 8
						if t0:32 >u 1 then
							r0 = bt.Status.UNSUPPORTED
							goto .done
						end
						t1 = idx
						t1 -= 1
						t1 <<= 5
						t1 += st
						t1 += AmdState.mrts
						t0 = mem64[r0 + bt.ResSlot.va]
						mem64[t1 + AmdMrtSlot.gpu_va] = t0
						t0 = mem64[r0 + bt.ResSlot.w]
						a2 = mem64[rp + gt.GpuRenderPass.width]
						if t0 ~= a2 then
							r0 = bt.Status.INVALID
							goto .done
						end
						mem64[t1 + AmdMrtSlot.width] = t0
						t0 = mem64[r0 + bt.ResSlot.aux1]
						mem32[t1 + AmdMrtSlot.pitch] = t0:32
						t0 >>= 32
						mem32[t1 + AmdMrtSlot.format] = t0:32
						a0:32 = t0:32
						invoke _fmt_to_swap
						if r0 <s 0 then
							goto .done
						end
						r0 += 1
						a1 = st
						a1 += AmdState.color_formats
						mem8[a1 + idx] = r0
						a1 = mem64[stack + frame.att_p]
						t0:32 = mem32[a1 + bt.Attach.load]
						if t0:32 == bt.Load.CLEAR then
							addr_stack @a0, frame.cb
							a1 = mem64[t1 + AmdMrtSlot.gpu_va]
							a2:32 = mem32[t1 + AmdMrtSlot.pitch]
							t0:32 = mem32[t1 + AmdMrtSlot.height]
							a2 *= t0
							a3 = mem64[stack + frame.att_p]
							a4:32 = mem32[t1 + AmdMrtSlot.format]
							invoke _clear_attachment
							if r0 ~= bt.Status.OK then
								goto .done
							end
						end
						idx:32 += 1
						goto .bp_mrt_lp
					end
				else
					movi @t0, gt.GPU_COLOR_NONE
					mem32[rp + gt.GpuRenderPass.color_swap] = t0:32
				end

				// Resolve optional depth texture
				t0 = 0
				mem64[st + AmdState.stencil_va] = t0
				mem32[st + AmdState.stencil_clear] = t0:32
				t0 = mem64[pass + bt.Pass.depth_tex]
				if t0 ~= 0 then
					a0 := st
					a1 := t0
					a2 = bt.ResKind.TEXTURE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[r0 + bt.ResSlot.va]
					t1 = mem64[r0 + bt.ResSlot.aux1]
					t1 >>= 32
					if t1:32 == bt.Format.D32F_S8 then
						// Z pitch and height are rounded to whole 128x128 tiles.
						idx:32 = mem32[r0 + bt.ResSlot.h]
						idx += 127
						idx &= -128
						t1:32 = mem32[r0 + bt.ResSlot.aux1]
						idx *= t1
						t1 = mem64[r0 + bt.ResSlot.size]
						t1 -= idx
						idx += t0
						mem64[st + AmdState.stencil_va] = idx
						idx := t1
					elseif t1:32 ~= bt.Format.D32F then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					mem64[rp + gt.GpuRenderPass.depth_gpu_va] = t0
					// If depth-only pass, inherit dimensions from depth texture
					t0 = mem64[r0 + bt.ResSlot.w]
					t1 = mem64[rp + gt.GpuRenderPass.width]
					if t1 == 0 then
						mem64[rp + gt.GpuRenderPass.width] = t0
					elseif t0 ~= t1 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[pass + bt.Pass.depth_load]
					if t0:32 == bt.Load.CLEAR then
						t1:32 = mem32[rp + gt.GpuRenderPass.pass_flags]
						t1:32 |= gt.GPU_PASS_CLEAR_DEPTH
						mem32[rp + gt.GpuRenderPass.pass_flags] = t1:32
						t1:32 = mem32[pass + bt.Pass.clear_depth]
						mem32[rp + gt.GpuRenderPass.clear_depth] = t1:32
					end
				end

				t0:32 = mem32[pass + bt.Pass.flags]
				t0:32 &= bt.PASS_FLAG_CLEAR_STENCIL
				if t0:32 ~= 0 then
					a1 = mem64[st + AmdState.stencil_va]
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					addr_stack @a0, frame.cb
					a2 := idx
					a3:32 = mem32[pass + bt.Pass.flags]
					a3:32 >>= bt.PASS_CLEAR_STENCIL_SHIFT
					mem32[st + AmdState.stencil_clear] = a3:32
					a4 = bt.Format.D32F_S8
					invoke _clear_attachment
					if r0 ~= bt.Status.OK then
						goto .done
					end
				end

				t0:32 = mem32[st + AmdState.adapter_flags]
				t0:32 &= bt.CAP_VRS
				if t0:32 == 0 then
					t1:32 = mem32[rp + gt.GpuRenderPass.pass_flags]
					t1:32 |= agfx.AMD_GFX_DRAW_NO_VRS_REG
					mem32[rp + gt.GpuRenderPass.pass_flags] = t1:32
				end

				t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
				t1 = mem64[cmd + bt.Cmd.cursor]
				if t0 ~= t1 then
					// Write back color clears before the graphics prologue invalidates L2.
					addr_stack @a0, frame.cb
					a1 = gt.GPU_BARRIER_ALL
					invoke amd.cmd_barrier
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					a0 := cmd
					addr_stack @a1, frame.cb
					invoke _cb_store
				end
				t0 = 0
				mem32[st + AmdState.pass_started] = t0:32
				mem64[st + AmdState.bound_ap] = t0
				mem64[st + AmdState.bound_vb_va] = t0
				mem64[st + AmdState.bound_tex_va] = t0
				mem64[st + AmdState.bound_vs_unif_va] = t0
				mem64[st + AmdState.bound_fs_unif_va] = t0
				mem64[st + AmdState.bound_vs_buf_va] = t0
				mem32[st + AmdState.bound_vb_stride] = t0:32
				mem32[st + AmdState.bound_idx_type] = t0:32
				mem32[st + AmdState.bound_instances] = t0:32
				mem32[st + AmdState.has_custom_vp] = t0:32
				mem32[st + AmdState.has_custom_sc] = t0:32
				t0 = bt.CmdState.IN_PASS
				mem32[cmd + bt.Cmd.state] = t0:32
				t0:32 = mem32[cmd + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_GFX
				mem32[cmd + bt.Cmd.flags] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	viewport:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, vp @ abi.s1, st @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cb: gt.GpuCmdBuf), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				vp := a1
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				// Persist pass viewport so pipeline switches/first-draw STATE_ONLY preserve it
				a0 = st
				a0 += AmdState.cur_vp
				a1 := vp
				a2 = gt.GpuViewport.SIZE
				invoke core._copy
				t0 = 1
				mem32[st + AmdState.has_custom_vp] = t0:32
				t0:32 = mem32[st + AmdState.pass_started]
				if t0:32 ~= 0 then
					a0 := cmd
					addr_stack @a1, frame.cb
					invoke _cb_load
					addr_stack @a0, frame.cb
					a1 := vp
					invoke amd.cmd_set_viewport
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					a0 := cmd
					addr_stack @a1, frame.cb
					invoke _cb_store
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	scissor:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cmd @ abi.s0, rect @ abi.s1, st @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cb: gt.GpuCmdBuf), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				rect := a1
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Clamp (x, y, w, h) to current pass render target dimensions
				t0 = smem32[rect + bt.Rect.x]
				if t0 <s 0 then
					t0 = 0
				end
				t1:32 = mem32[st + AmdState.cur_pass + gt.GpuRenderPass.width]
				if t1:32 >u 0 then
					if t0:32 >u t1:32 then
						t0:32 = t1:32
					end
				end
				mem32[st + AmdState.cur_sc + bt.Rect.x] = t0:32
				a0:32 = mem32[rect + bt.Rect.w]
				a1:32 = t0:32
				a1:32 += a0:32
				if a1:32 <u t0:32 then
					a1:32 = t1:32
				end
				if t1:32 >u 0 then
					if a1:32 >u t1:32 then
						a1:32 = t1:32
					end
				end
				a1:32 -= t0:32
				mem32[st + AmdState.cur_sc + bt.Rect.w] = a1:32

				t0 = smem32[rect + bt.Rect.y]
				if t0 <s 0 then
					t0 = 0
				end
				t1:32 = mem32[st + AmdState.cur_pass + gt.GpuRenderPass.height]
				if t1:32 >u 0 then
					if t0:32 >u t1:32 then
						t0:32 = t1:32
					end
				end
				mem32[st + AmdState.cur_sc + bt.Rect.y] = t0:32
				a0:32 = mem32[rect + bt.Rect.h]
				a1:32 = t0:32
				a1:32 += a0:32
				if a1:32 <u t0:32 then
					a1:32 = t1:32
				end
				if t1:32 >u 0 then
					if a1:32 >u t1:32 then
						a1:32 = t1:32
					end
				end
				a1:32 -= t0:32
				mem32[st + AmdState.cur_sc + bt.Rect.h] = a1:32

				t0 = 1
				mem32[st + AmdState.has_custom_sc] = t0:32
				t0:32 = mem32[st + AmdState.pass_started]
				if t0:32 ~= 0 then
					a0 := cmd
					addr_stack @a1, frame.cb
					invoke _cb_load
					addr_stack @a0, frame.cb
					a1 = st
					a1 += AmdState.cur_sc
					invoke _emit_scissor_regs
					if r0 ~= bt.Status.OK then
						goto .done
					end
					a0 := cmd
					addr_stack @a1, frame.cb
					invoke _cb_store
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	draw:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, rp @ abi.s3, ap @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: gt.GpuCmdBuf, vertex_base: u32, vb_stride: u32, vs_u: u64, fs_u: u64, eff_vs_u: u64, eff_fs_u: u64), align 16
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
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.IN_PASS then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[desc + bt.Draw.vb_va]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.Draw.count]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.Draw.idx_type]
				if t0:32 >u bt.IndexType.U8 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t0:32 ~= bt.IndexType.NONE then
					t1 = mem64[desc + bt.Draw.ib_va]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if t0:32 == bt.IndexType.U16 then
						t1 &= 1
						if t1 ~= 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
					elseif t0:32 == bt.IndexType.U32 then
						t1 &= 3
						if t1 ~= 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
					end
				end
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.inject_mask]
				t0:32 &= FAULT_DRAW
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = smem32[st + AmdState.faults + AmdFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.TIMEOUT
					end
					goto .done
				end
				rp = st
				rp += AmdState.cur_pass

				a1 = mem64[desc + bt.Draw.pipeline]
				if a1 == 0 then
					a1 = mem64[cmd + bt.Cmd.cur_pipe]
				end
				a0 := st
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				ap = mem64[r0 + bt.ResSlot.aux0]
				t0:32 = mem32[ap + AmdPipe.kind]
				if t0:32 ~= PIPE_GFX then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Reject incompatible attachments before staging inline constants.
				t0 = mem64[ap + AmdPipe.color_formats]
				t1 = mem64[st + AmdState.color_formats]
				if t0 ~= t1 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.Draw.vb_stride]
				if t0:32 == 0 then
					t0:32 = mem32[ap + AmdPipe.vb_stride]
				end
				mem32[stack + frame.vb_stride] = t0:32

				// Resolve effective VS/FS uniform VA (inline Draw.push_ptr overrides bound constants for this draw)
				t0 = mem64[desc + bt.Draw.push_ptr]
				if t0 ~= 0 then
					a0 := st
					a1 := t0
					a2:32 = mem32[desc + bt.Draw.push_bytes]
					invoke _resolve_push_va
					mem64[stack + frame.eff_vs_u] = r0
					mem64[stack + frame.eff_fs_u] = r0
				else
					t0 = mem64[st + AmdState.vs_unif_va]
					mem64[stack + frame.eff_vs_u] = t0
					t0 = mem64[st + AmdState.fs_unif_va]
					mem64[stack + frame.eff_fs_u] = t0
				end

				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load

				// Fast path when pass is active, pipeline matches, and index type matches:
				// emit ONLY changed VB/Tex/UBO SH-regs + 6-dw DRAW_INDEX_2 (24..56 B vs 1,648 B!).
				t0:32 = mem32[st + AmdState.pass_started]
				if t0:32 == 0 then
					goto .slow_state
				end
				t0 = mem64[st + AmdState.bound_ap]
				if t0 ~= ap then
					goto .slow_state
				end
				t0:32 = mem32[desc + bt.Draw.idx_type]
				if t0:32 ~= 0 then
					t1:32 = mem32[st + AmdState.bound_idx_type]
					if t0:32 ~= t1:32 then
						goto .slow_state
					end
				end

				// Incremental VB rebind (only if vb_va or vb_stride changed)
				t0 = mem64[desc + bt.Draw.vb_va]
				t1 = mem64[st + AmdState.bound_vb_va]
				if t0 ~= t1 then
					goto .rebind_vb
				end
				t0:32 = mem32[stack + frame.vb_stride]
				t1:32 = mem32[st + AmdState.bound_vb_stride]
				if t0:32 ~= t1:32 then
					.rebind_vb:
					addr_stack @a0, frame.cb
					a1 = mem64[desc + bt.Draw.vb_va]
					a2:32 = mem32[stack + frame.vb_stride]
					invoke amd.cmd_bind_vs_vb
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					t0:32 = mem32[stack + frame.vb_stride]
					mem32[st + AmdState.bound_vb_stride] = t0:32
				end

				// Incremental PS + VS texture table rebind (only if tex_table_va changed on direct draw!)
				t0 = mem64[desc + bt.Draw.tex_table_va]
				t1 = mem64[st + AmdState.bound_tex_va]
				if t0 ~= t1 then
					addr_stack @a0, frame.cb
					a1 := t0
					invoke amd.cmd_bind_fs_tex
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					// Also update SPI_SHADER_USER_DATA_VS_6..7 for direct instanced VS sample2d
					a0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
					a1 = a0
					a1 += 16
					a3 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes]
					if a1 >u a3 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					a2 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cpu_va]
					a2 += a0
					movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
					mem32[a2 + 0] = a3:32
					movi @a3, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 24) - apm4r.SI_SH_REG_OFFSET) >> 2
					mem32[a2 + 4] = a3:32
					t0 = mem64[desc + bt.Draw.tex_table_va]
					mem32[a2 + 8] = t0:32
					t1 := t0
					t1 >>= 32
					mem32[a2 + 12] = t1:32
					mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes] = a1
					mem64[st + AmdState.bound_tex_va] = t0
				end

				// Incremental VS storage buffer 0 rebind (SPI_SHADER_USER_DATA_VS_8..9) when vs_buf_va changed
				t0 = mem64[st + AmdState.vs_buf_va]
				t1 = mem64[st + AmdState.bound_vs_buf_va]
				if t0 ~= t1 then
					addr_stack @a0, frame.cb
					a1 = 0
					if t0 ~= 0 then
						a2 := t0
					else
						a2 = mem64[stack + frame.eff_vs_u]
					end
					invoke amd.cmd_bind_vs_buf
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					t0 = mem64[st + AmdState.vs_buf_va]
					mem64[st + AmdState.bound_vs_buf_va] = t0
				end

				// Compute VS/FS uniform deltas (pass 0 to draw_fast when unchanged!)
				t0 = mem64[stack + frame.eff_vs_u]
				t1 = mem64[st + AmdState.bound_vs_unif_va]
				if t0 == t1 then
					t0 = 0
				else
					mem64[st + AmdState.bound_vs_unif_va] = t0
				end
				mem64[stack + frame.vs_u] = t0

				t0 = mem64[stack + frame.eff_fs_u]
				t1 = mem64[st + AmdState.bound_fs_unif_va]
				if t0 == t1 then
					t0 = 0
				else
					mem64[st + AmdState.bound_fs_unif_va] = t0
				end
				mem64[stack + frame.fs_u] = t0
				goto .emit_fast

				.slow_state:
				// Full pipeline/pass state bind via GPU_PASS_STATE_ONLY + GPU_PASS_NO_FLUSH
				t0 = mem64[ap + AmdPipe.gpipe + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
				mem64[rp + gt.GpuRenderPass.vs_gpu_va] = t0
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.full_regs]
				mem32[rp + gt.GpuRenderPass.vs_vgprs] = t0:32
				t0:32 = mem32[ap + AmdPipe.vs_params]
				mem32[rp + gt.GpuRenderPass.vs_num_params] = t0:32
				t0 = mem64[ap + AmdPipe.fs_va]
				mem64[rp + gt.GpuRenderPass.fs_gpu_va] = t0
				t0:32 = mem32[ap + AmdPipe.fs_vgprs]
				mem32[rp + gt.GpuRenderPass.fs_vgprs] = t0:32
				t0:32 = mem8[ap + AmdPipe.cull]
				mem32[rp + gt.GpuRenderPass.cull_mode] = t0:32
				t0 = mem64[stack + frame.eff_vs_u]
				mem64[rp + gt.GpuRenderPass.vs_unif_gpu_va] = t0
				t0 = mem64[stack + frame.eff_fs_u]
				mem64[rp + gt.GpuRenderPass.fs_unif_gpu_va] = t0
				t0 = mem64[desc + bt.Draw.vb_va]
				mem64[rp + gt.GpuRenderPass.vb_gpu_va] = t0
				t0:32 = mem32[stack + frame.vb_stride]
				mem32[rp + gt.GpuRenderPass.vb_stride] = t0:32
				t0:32 = mem32[desc + bt.Draw.count]
				mem32[rp + gt.GpuRenderPass.vertex_count] = t0:32
				t0 = mem64[desc + bt.Draw.tex_table_va]
				mem64[rp + gt.GpuRenderPass.fs_tex_table_gpu_va] = t0
				t0 = mem64[desc + bt.Draw.ib_va]
				mem64[rp + gt.GpuRenderPass.idx_gpu_va] = t0
				t0:32 = mem32[desc + bt.Draw.idx_type]
				mem32[rp + gt.GpuRenderPass.idx_type] = t0:32

				// Replace pipeline-owned flags cleanly; keep CB/DB hot until end_pass
				t0:32 = mem32[rp + gt.GpuRenderPass.pass_flags]
				movi @t1, 0xFFFFFFFF ^ _PIPELINE_FLAGS
				t0:32 &= t1:32
				t1:32 = mem32[ap + AmdPipe.pass_flags]
				t0:32 |= t1:32
				movi @t1, gt.GPU_PASS_STATE_ONLY | gt.GPU_PASS_NO_FLUSH
				t0:32 |= t1:32
				t1:32 = mem32[st + AmdState.pass_started]
				if t1:32 ~= 0 then
					t0:32 |= gt.GPU_PASS_NO_CLEAR_STATE
					movi @t1, 0xFFFFFFFF ^ gt.GPU_PASS_CLEAR_DEPTH
					t0:32 &= t1:32
				end
				mem32[rp + gt.GpuRenderPass.pass_flags] = t0:32

				addr_stack @a0, frame.cb
				a1 := rp
				invoke amd.cmd_begin_pass
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .discard
				end

				// Apply depth_cmp, topology, MRT 1..7 regs, and custom scissor (0 bytes on default single-RT!)
				addr_stack @a0, frame.cb
				a1 := st
				a2 := ap
				invoke _emit_pass_overrides
				if r0 ~= bt.Status.OK then
					goto .discard
				end

				// Re-apply custom viewport if caller invoked bf.viewport() in this pass
				t0:32 = mem32[st + AmdState.has_custom_vp]
				if t0:32 ~= 0 then
					addr_stack @a0, frame.cb
					a1 = st
					a1 += AmdState.cur_vp
					invoke amd.cmd_set_viewport
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
				end

				// Seed pass-scoped state cache from bound GpuRenderPass
				mem64[st + AmdState.bound_ap] = ap
				t0:32 = mem32[stack + frame.vb_stride]
				mem32[st + AmdState.bound_vb_stride] = t0:32
				t0 = mem64[desc + bt.Draw.tex_table_va]
				if t0 ~= 0 then
					// Explicitly bind SPI_SHADER_USER_DATA_VS_6..7 for VS sample2d on first draw & pipeline switches
					a0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
					a1 = a0
					a1 += 16
					a3 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes]
					if a1 >u a3 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					a2 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cpu_va]
					a2 += a0
					movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
					mem32[a2 + 0] = a3:32
					movi @a3, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 24) - apm4r.SI_SH_REG_OFFSET) >> 2
					mem32[a2 + 4] = a3:32
					mem32[a2 + 8] = t0:32
					t1 := t0
					t1 >>= 32
					mem32[a2 + 12] = t1:32
					mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes] = a1
				end
				mem64[st + AmdState.bound_tex_va] = t0
				// Override SPI_SHADER_USER_DATA_VS_8..9 with VS storage buffer 0 when Stage.VS_BUF is bound
				t0 = mem64[st + AmdState.vs_buf_va]
				if t0 ~= 0 then
					addr_stack @a0, frame.cb
					a1 = 0
					a2 := t0
					invoke amd.cmd_bind_vs_buf
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					t0 = mem64[st + AmdState.vs_buf_va]
				end
				mem64[st + AmdState.bound_vs_buf_va] = t0
				t0 = mem64[stack + frame.eff_vs_u]
				mem64[st + AmdState.bound_vs_unif_va] = t0
				t0 = mem64[stack + frame.eff_fs_u]
				mem64[st + AmdState.bound_fs_unif_va] = t0
				t0:32 = mem32[desc + bt.Draw.idx_type]
				if t0:32 ~= 0 then
					mem32[st + AmdState.bound_idx_type] = t0:32
				end
				t0 = 1
				mem32[st + AmdState.bound_instances] = t0:32
				t0 = 0
				mem64[stack + frame.vs_u] = t0
				mem64[stack + frame.fs_u] = t0

				.emit_fast:
				// Emit 2-dw PKT3_NUM_INSTANCES only when effective instance count differs from cached bound_instances
				t0:32 = mem32[desc + bt.Draw.instances]
				if t0:32 == 0 then
					t0 = 1
				end
				t1:32 = mem32[st + AmdState.bound_instances]
				if t0:32 ~= t1:32 then
					a0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
					a1 = a0
					a1 += 8
					a3 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes]
					if a1 >u a3 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					a2 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cpu_va]
					a2 += a0
					movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NUM_INSTANCES << apm4r.PM4_OPCODE_SHIFT)
					mem32[a2 + 0] = a3:32
					mem32[a2 + 4] = t0:32
					mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes] = a1
					mem32[st + AmdState.bound_instances] = t0:32
				end
				t0:32 = mem32[desc + bt.Draw.idx_type]
				if t0:32 == bt.IndexType.NONE then
					a1:32 = mem32[desc + bt.Draw.first_vertex]
				else
					a1:32 = mem32[desc + bt.Draw.vertex_offset]
				end
				mem32[stack + frame.vertex_base] = a1:32
				if a1:32 ~= 0 then
					addr_stack @a0, frame.cb
					invoke _emit_vertex_base
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
				end
				addr_stack @a0, frame.cb
				a1 = mem64[stack + frame.vs_u]
				a2 = mem64[stack + frame.fs_u]
				a3:32 = mem32[desc + bt.Draw.count]
				a4 = 0
				t0:32 = mem32[desc + bt.Draw.idx_type]
				if t0:32 ~= 0 then
					a4 = mem64[desc + bt.Draw.ib_va]
					t1:32 = mem32[desc + bt.Draw.first_index]
					if t1:32 ~= 0 then
						if t0:32 == bt.IndexType.U32 then
							t1 <<= 2
						elseif t0:32 == bt.IndexType.U16 then
							t1 <<= 1
						end
						a4 += t1
					end
				end
				invoke amd.cmd_draw_fast
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .discard
				end
				// Restore the pass default for cached and indirect draws.
				t0:32 = mem32[stack + frame.vertex_base]
				if t0:32 ~= 0 then
					addr_stack @a0, frame.cb
					a1 = 0
					invoke _emit_vertex_base
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
				end
				t0 = mem64[desc + bt.Draw.pipeline]
				if t0 ~= 0 then
					mem64[cmd + bt.Cmd.cur_pipe] = t0
				end
				t0 = mem64[desc + bt.Draw.vb_va]
				mem64[st + AmdState.bound_vb_va] = t0
				t0 = 1
				mem32[st + AmdState.pass_started] = t0:32
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				r0 = bt.Status.OK
				goto .done
				.discard:
				// Cached register changes belong to uncommitted packets. Force a full bind on retry.
				t0 = 0
				mem64[st + AmdState.bound_ap] = t0
				mem32[st + AmdState.bound_idx_type] = t0:32
				.done:
			end
			ret
		end

	draw_indirect:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, rp @ abi.s3, ap @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: gt.GpuCmdBuf, cur_i: u32, stride: u32, max_d: u32, off_b: u32, eff_stride: u32, eff_vb: u64, index_count: u32), align 16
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
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.IN_PASS then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				t0:32 = mem32[desc + bt.IndirectDraw.idx_type]
				if t0:32 >u bt.IndexType.U8 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t0:32 ~= bt.IndexType.NONE then
					// Derive INDEX_BUFFER_SIZE from the mapped range before recording any state.
					a0 = st
					a0 += AmdState.mmu
					a1 = mem64[desc + bt.IndirectDraw.ib_va]
					a2 = 1
					if t0:32 == bt.IndexType.U16 then
						a2 = 2
					elseif t0:32 == bt.IndexType.U32 then
						a2 = 4
					end
					a3 := a2
					a3 -= 1
					invoke pm4v.mmu_lookup
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t1:32 = mem32[desc + bt.IndirectDraw.idx_type]
					if t1:32 == bt.IndexType.U32 then
						r0 >>= 2
					elseif t1:32 == bt.IndexType.U16 then
						r0 >>= 1
					end
					movi @t0, 0xffffffff
					if r0 >u t0 then
						r0 = t0
					end
					mem32[stack + frame.index_count] = r0:32
				end
				rp = st
				rp += AmdState.cur_pass

				a1 = mem64[desc + bt.IndirectDraw.pipeline]
				if a1 == 0 then
					a1 = mem64[cmd + bt.Cmd.cur_pipe]
				end
				a0 := st
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				ap = mem64[r0 + bt.ResSlot.aux0]

				// Resolve effective vb_va / vb_stride from 72B IndirectDraw
				t0 = mem64[desc + bt.IndirectDraw.vb_va]
				if t0 == 0 then
					t0 = mem64[st + AmdState.bound_vb_va]
					if t0 == 0 then
						t0 = mem64[desc + bt.IndirectDraw.args_va]
					end
				end
				mem64[stack + frame.eff_vb] = t0
				t0:32 = mem32[desc + bt.IndirectDraw.vb_stride]
				if t0:32 == 0 then
					t0:32 = mem32[ap + AmdPipe.vb_stride]
				end
				if t0:32 <u 16 then
					t0 = 16
				end
				mem32[stack + frame.eff_stride] = t0:32

				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load

				// Bind pipeline & pass state via GPU_PASS_STATE_ONLY if first draw or pipeline/idx_type changed
				t1:32 = mem32[st + AmdState.pass_started]
				if t1:32 == 0 then
					goto .ind_bind
				end
				t0 = mem64[st + AmdState.bound_ap]
				if t0 ~= ap then
					goto .ind_bind
				end
				t0:32 = mem32[desc + bt.IndirectDraw.idx_type]
				if t0:32 ~= 0 then
					t1:32 = mem32[st + AmdState.bound_idx_type]
					if t0:32 ~= t1:32 then
						goto .ind_bind
					end
				end
				// Incremental VB / Tex rebind on fast path when IndirectDraw specifies them
				t0 = mem64[desc + bt.IndirectDraw.vb_va]
				if t0 ~= 0 then
					t1 = mem64[st + AmdState.bound_vb_va]
					if t0 ~= t1 then
						goto .ind_rebind_vb
					end
					t0:32 = mem32[stack + frame.eff_stride]
					t1:32 = mem32[st + AmdState.bound_vb_stride]
					if t0:32 ~= t1:32 then
						.ind_rebind_vb:
						addr_stack @a0, frame.cb
						a1 = mem64[stack + frame.eff_vb]
						a2:32 = mem32[stack + frame.eff_stride]
						invoke amd.cmd_bind_vs_vb
						if r0 ~= 0 then
							r0 = bt.Status.OVERFLOW
							goto .discard
						end
						t0:32 = mem32[stack + frame.eff_stride]
						mem32[st + AmdState.bound_vb_stride] = t0:32
					end
				end
				t0 = mem64[desc + bt.IndirectDraw.tex_table_va]
				if t0 ~= 0 then
					t1 = mem64[st + AmdState.bound_tex_va]
					if t0 ~= t1 then
						addr_stack @a0, frame.cb
						a1 := t0
						invoke amd.cmd_bind_fs_tex
						if r0 ~= 0 then
							r0 = bt.Status.OVERFLOW
							goto .discard
						end
						t0 = mem64[desc + bt.IndirectDraw.tex_table_va]
						mem64[st + AmdState.bound_tex_va] = t0
					end
				end
				goto .ind_ready

				.ind_bind:
				t0:32 = mem32[ap + AmdPipe.kind]
				if t0:32 ~= PIPE_GFX then
					r0 = bt.Status.INVALID
					goto .discard
				end
				t0 = mem64[ap + AmdPipe.color_formats]
				t1 = mem64[st + AmdState.color_formats]
				if t0 ~= t1 then
					r0 = bt.Status.INVALID
					goto .discard
				end
				t0 = mem64[ap + AmdPipe.gpipe + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
				mem64[rp + gt.GpuRenderPass.vs_gpu_va] = t0
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.full_regs]
				mem32[rp + gt.GpuRenderPass.vs_vgprs] = t0:32
				t0:32 = mem32[ap + AmdPipe.vs_params]
				mem32[rp + gt.GpuRenderPass.vs_num_params] = t0:32
				t0 = mem64[ap + AmdPipe.fs_va]
				mem64[rp + gt.GpuRenderPass.fs_gpu_va] = t0
				t0:32 = mem32[ap + AmdPipe.fs_vgprs]
				mem32[rp + gt.GpuRenderPass.fs_vgprs] = t0:32
				t0:32 = mem8[ap + AmdPipe.cull]
				mem32[rp + gt.GpuRenderPass.cull_mode] = t0:32
				t0 = mem64[st + AmdState.vs_unif_va]
				mem64[rp + gt.GpuRenderPass.vs_unif_gpu_va] = t0
				t0 = mem64[st + AmdState.fs_unif_va]
				mem64[rp + gt.GpuRenderPass.fs_unif_gpu_va] = t0
				t0 = mem64[stack + frame.eff_vb]
				mem64[rp + gt.GpuRenderPass.vb_gpu_va] = t0
				t0:32 = mem32[stack + frame.eff_stride]
				mem32[rp + gt.GpuRenderPass.vb_stride] = t0:32
				t0 = mem64[desc + bt.IndirectDraw.tex_table_va]
				mem64[rp + gt.GpuRenderPass.fs_tex_table_gpu_va] = t0
				t0 = mem64[desc + bt.IndirectDraw.ib_va]
				mem64[rp + gt.GpuRenderPass.idx_gpu_va] = t0
				t0:32 = mem32[desc + bt.IndirectDraw.idx_type]
				mem32[rp + gt.GpuRenderPass.idx_type] = t0:32
				t0:32 = mem32[rp + gt.GpuRenderPass.pass_flags]
				movi @t1, 0xFFFFFFFF ^ _PIPELINE_FLAGS
				t0:32 &= t1:32
				t1:32 = mem32[ap + AmdPipe.pass_flags]
				t0:32 |= t1:32
				movi @t1, gt.GPU_PASS_STATE_ONLY | gt.GPU_PASS_NO_FLUSH
				t0:32 |= t1:32
				t1:32 = mem32[st + AmdState.pass_started]
				if t1:32 ~= 0 then
					t0:32 |= gt.GPU_PASS_NO_CLEAR_STATE
					movi @t1, 0xFFFFFFFF ^ gt.GPU_PASS_CLEAR_DEPTH
					t0:32 &= t1:32
				end
				mem32[rp + gt.GpuRenderPass.pass_flags] = t0:32
				addr_stack @a0, frame.cb
				a1 := rp
				invoke amd.cmd_begin_pass
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .discard
				end
				addr_stack @a0, frame.cb
				a1 := st
				a2 := ap
				invoke _emit_pass_overrides
				if r0 ~= bt.Status.OK then
					goto .discard
				end
				t0:32 = mem32[st + AmdState.has_custom_vp]
				if t0:32 ~= 0 then
					addr_stack @a0, frame.cb
					a1 = st
					a1 += AmdState.cur_vp
					invoke amd.cmd_set_viewport
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
				end
				mem64[st + AmdState.bound_ap] = ap
				t0:32 = mem32[stack + frame.eff_stride]
				mem32[st + AmdState.bound_vb_stride] = t0:32
				t0 = mem64[desc + bt.IndirectDraw.tex_table_va]
				mem64[st + AmdState.bound_tex_va] = t0
				t0 = mem64[st + AmdState.vs_buf_va]
				if t0 ~= 0 then
					addr_stack @a0, frame.cb
					a1 = 0
					a2 := t0
					invoke amd.cmd_bind_vs_buf
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					t0 = mem64[st + AmdState.vs_buf_va]
				end
				mem64[st + AmdState.bound_vs_buf_va] = t0
				t0 = mem64[st + AmdState.vs_unif_va]
				mem64[st + AmdState.bound_vs_unif_va] = t0
				t0 = mem64[st + AmdState.fs_unif_va]
				mem64[st + AmdState.bound_fs_unif_va] = t0
				t0:32 = mem32[desc + bt.IndirectDraw.idx_type]
				if t0:32 ~= 0 then
					mem32[st + AmdState.bound_idx_type] = t0:32
				end
				t0 = 1
				mem32[st + AmdState.bound_instances] = t0:32

				.ind_ready:
				t0:32 = mem32[desc + bt.IndirectDraw.idx_type]
				if t0:32 ~= 0 then
					a2:32 = mem32[stack + frame.index_count]
					addr_stack @a0, frame.cb
					a1 = mem64[desc + bt.IndirectDraw.ib_va]
					invoke amd.cmd_bind_index_buf
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
				end

				t0:32 = mem32[desc + bt.IndirectDraw.stride]
				if t0:32 == 0 then
					t1:32 = mem32[desc + bt.IndirectDraw.idx_type]
					if t1:32 ~= 0 then
						t0 = 20
					else
						t0 = 16
					end
				end
				mem32[stack + frame.stride] = t0:32
				t0:32 = mem32[desc + bt.IndirectDraw.max_draws]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.max_d] = t0:32

				// When count_va != 0, emit single 10-dw PKT3_DRAW_{INDEX_,}INDIRECT_MULTI with COUNT_INDIRECT_ENABLE
				t0 = mem64[desc + bt.IndirectDraw.count_va]
				if t0 ~= 0 then
					t1 := t0
					t1 &= 3
					if t1 ~= 0 then
						r0 = bt.Status.INVALID
						goto .discard
					end
					t1 = mem64[desc + bt.IndirectDraw.args_va]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .discard
					end
					r0 := t1
					r0 &= 3
					if r0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .discard
					end
					// Worst case: 8 dw (optional VS_4..5 + VS_8..9) + 4 dw (SET_BASE) + 10 dw (MULTI) = 22 dw (88 B)
					a0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
					a1 = a0
					a1 += 88
					a3 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes]
					if a1 >u a3 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					a2 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cpu_va]
					a2 += a0
					t0 = mem64[st + AmdState.vs_unif_va]
					if t0 ~= 0 then
						movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
						mem32[a2 + 0] = a3:32
						movi @a3, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 16) - apm4r.SI_SH_REG_OFFSET) >> 2
						mem32[a2 + 4] = a3:32
						mem32[a2 + 8] = t0:32
						t1 := t0
						t1 >>= 32
						mem32[a2 + 12] = t1:32
						a2 += 16
						a0 += 16
					end
					a3 = mem64[st + AmdState.vs_buf_va]
					if a3 ~= 0 then
						t0 := a3
					end
					if t0 ~= 0 then
						movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
						mem32[a2 + 0] = a3:32
						movi @a3, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 32) - apm4r.SI_SH_REG_OFFSET) >> 2
						mem32[a2 + 4] = a3:32
						mem32[a2 + 8] = t0:32
						t1 := t0
						t1 >>= 32
						mem32[a2 + 12] = t1:32
						a2 += 16
						a0 += 16
						a3 = mem64[st + AmdState.vs_buf_va]
						mem64[st + AmdState.bound_vs_buf_va] = a3
					end
					// 4-dw PKT3_SET_BASE(1, args_va)
					movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_BASE << apm4r.PM4_OPCODE_SHIFT)
					mem32[a2 + 0] = a3:32
					a3 = 1
					mem32[a2 + 4] = a3:32
					t0 = mem64[desc + bt.IndirectDraw.args_va]
					mem32[a2 + 8] = t0:32
					t0 >>= 32
					mem32[a2 + 12] = t0:32
					// 10-dw PKT3_DRAW_INDEX_INDIRECT_MULTI (0x38) or PKT3_DRAW_INDIRECT_MULTI (0x2c)
					t1:32 = mem32[desc + bt.IndirectDraw.idx_type]
					if t1:32 ~= 0 then
						movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (8 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_INDIRECT_MULTI << apm4r.PM4_OPCODE_SHIFT)
						a1 = apm4r.DI_SRC_SEL_DMA
					else
						movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (8 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDIRECT_MULTI << apm4r.PM4_OPCODE_SHIFT)
						a1 = apm4r.DI_SRC_SEL_AUTO_INDEX
					end
					mem32[a2 + 16] = a3:32
					a3 = 0
					mem32[a2 + 20] = a3:32      // pkt[1]: data_offset = 0
					movi @a3, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 24) - apm4r.SI_SH_REG_OFFSET) >> 2
					mem32[a2 + 24] = a3:32      // pkt[2]: base_vtx_loc = VS_6
					movi @a3, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 28) - apm4r.SI_SH_REG_OFFSET) >> 2
					mem32[a2 + 28] = a3:32      // pkt[3]: start_inst_loc = VS_7
					movi @a3, apm4r.S_2C3_COUNT_INDIRECT_ENABLE
					mem32[a2 + 32] = a3:32      // pkt[4]: COUNT_INDIRECT_ENABLE
					a3:32 = mem32[stack + frame.max_d]
					mem32[a2 + 36] = a3:32      // pkt[5]: max_draws
					t0 = mem64[desc + bt.IndirectDraw.count_va]
					mem32[a2 + 40] = t0:32      // pkt[6]: count_va lo
					t0 >>= 32
					mem32[a2 + 44] = t0:32      // pkt[7]: count_va hi
					a3:32 = mem32[stack + frame.stride]
					mem32[a2 + 48] = a3:32      // pkt[8]: stride
					mem32[a2 + 52] = a1:32      // pkt[9]: draw_initiator
					a0 += 56
					mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes] = a0
					goto .ind_done
				end

				t0 = 0
				mem32[stack + frame.cur_i] = t0:32
				mem32[stack + frame.off_b] = t0:32

				// Emit PKT3_DRAW_INDEX_INDIRECT(cb, vs_unif_va, args_va, byte_off) per indirect entry
				.ind_lp:
				t0:32 = mem32[stack + frame.cur_i]
				t1:32 = mem32[stack + frame.max_d]
				if t0:32 <u t1:32 then
					addr_stack @a0, frame.cb
					a1 = 0
					if t0:32 == 0 then
						a1 = mem64[st + AmdState.vs_unif_va]
					end
					a2 = mem64[desc + bt.IndirectDraw.args_va]
					a3:32 = mem32[stack + frame.off_b]
					invoke amd.cmd_draw_indirect
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .discard
					end
					t0:32 = mem32[stack + frame.cur_i]
					t0:32 += 1
					mem32[stack + frame.cur_i] = t0:32
					t0:32 = mem32[stack + frame.off_b]
					t1:32 = mem32[stack + frame.stride]
					t0:32 += t1:32
					mem32[stack + frame.off_b] = t0:32
					goto .ind_lp
				end

				.ind_done:
				// PKT3_DRAW_INDEX_INDIRECT* writes VS_6..7 & hardware instance count, invalidating cached state
				t0 = 0
				mem64[st + AmdState.bound_tex_va] = t0
				mem32[st + AmdState.bound_instances] = t0:32
				t0 = mem64[desc + bt.IndirectDraw.pipeline]
				if t0 ~= 0 then
					mem64[cmd + bt.Cmd.cur_pipe] = t0
				end
				t0 = mem64[stack + frame.eff_vb]
				mem64[st + AmdState.bound_vb_va] = t0
				t0 = 1
				mem32[st + AmdState.pass_started] = t0:32
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				r0 = bt.Status.OK
				goto .done
				.discard:
				// Cached register changes belong to uncommitted packets. Force a full bind on retry.
				t0 = 0
				mem64[st + AmdState.bound_ap] = t0
				mem32[st + AmdState.bound_idx_type] = t0:32
				.done:
			end
			ret
		end

	end_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cmd @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, locals(cb: gt.GpuCmdBuf), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.IN_PASS then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load
				addr_stack @a0, frame.cb
				a1 = 0
				invoke amd.cmd_end_pass
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				t0 = bt.CmdState.RECORDING
				mem32[cmd + bt.Cmd.state] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	dispatch:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, ap @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(cb: gt.GpuCmdBuf, gd: gt.GpuDispatch), align 16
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
				st = mem64[t0 + bt.Device.state]

				t0 = mem64[desc + bt.Dispatch.pipeline]
				if t0 ~= 0 then
					mem64[cmd + bt.Cmd.cur_pipe] = t0
				end
				a0 := st
				a1 = mem64[cmd + bt.Cmd.cur_pipe]
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				ap = mem64[r0 + bt.ResSlot.aux0]
				t0:32 = mem32[ap + AmdPipe.kind]
				if t0:32 ~= PIPE_COMPUTE then
					r0 = bt.Status.INVALID
					goto .done
				end

				addr_stack @a0, frame.gd
				a1 = gt.GpuDispatch.SIZE
				invoke core._zero
				mem64[stack + frame.gd + gt.GpuDispatch.pipeline_ptr] = ap
				t0:32 = mem8[ap + AmdPipe.cs_flags]
				mem32[stack + frame.gd + gt.GpuDispatch.flags] = t0:32
				t0 = mem64[desc + bt.Dispatch.buf_va + 0]
				mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 0] = t0
				mem64[st + AmdState.cs_buf_va + 0] = t0
				t0 = mem64[desc + bt.Dispatch.buf_va + 8]
				mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 8] = t0
				mem64[st + AmdState.cs_buf_va + 8] = t0
				t0 = mem64[desc + bt.Dispatch.buf_va + 16]
				mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 16] = t0
				mem64[st + AmdState.cs_buf_va + 16] = t0
				t0 = mem64[desc + bt.Dispatch.buf_va + 24]
				mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 24] = t0
				mem64[st + AmdState.cs_buf_va + 24] = t0
				t0:32 = mem32[desc + bt.Dispatch.gx]
				mem32[stack + frame.gd + gt.GpuDispatch.grid_x] = t0:32
				t0:32 = mem32[desc + bt.Dispatch.gy]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.gd + gt.GpuDispatch.grid_y] = t0:32
				t0:32 = mem32[desc + bt.Dispatch.gz]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.gd + gt.GpuDispatch.grid_z] = t0:32

				// Copy up to 8 inline u32 push constants into gt.GpuDispatch.uniforms[0..7]
				// and mirror up to 128B into st.cs_push[0..31] for extended push / dispatch_indirect
				t0 = mem64[desc + bt.Dispatch.push_ptr]
				t1:32 = mem32[desc + bt.Dispatch.push_bytes]
				if t0 ~= 0 then
					if t1:32 >u 0 then
						if t1:32 >u 128 then
							t1 = 128
						end
						a0 = st
						a0 += AmdState.cs_push
						a1 := t0
						a2 := t1
						invoke core._copy
						t0 = mem64[desc + bt.Dispatch.push_ptr]
						t1:32 = mem32[desc + bt.Dispatch.push_bytes]
						if t1:32 >u 32 then
							t1 = 32
						end
						addr_stack @a0, frame.gd
						a0 += gt.GpuDispatch.uniforms
						a1 := t0
						a2 := t1
						invoke core._copy
						t1:32 = mem32[desc + bt.Dispatch.push_bytes]
						if t1:32 >u 32 then
							t1 = 32
						end
						t1:32 += 3
						t1:32 >>= 2
						mem32[stack + frame.gd + gt.GpuDispatch.num_uniforms] = t1:32
					end
				end

				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load
				addr_stack @a0, frame.cb
				addr_stack @a1, frame.gd
				invoke amd.cmd_dispatch
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				t0:32 = mem32[cmd + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_COMPUTE
				mem32[cmd + bt.Cmd.flags] = t0:32
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	dispatch_indirect:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cmd @ abi.s0, va @ abi.s1, st @ abi.s2, ap @ abi.s3, saved_dw @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: gt.GpuCmdBuf, s: apm4.AmdPm4Stream, regs: u32[8]), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.RECORDING then
					r0 = bt.Status.INVALID
					goto .done
				end
				va := a1
				va += a2
				if va <u a1 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 := va
				t0 &= 3
				if t0 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := st
				a1 = mem64[cmd + bt.Cmd.cur_pipe]
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				ap = mem64[r0 + bt.ResSlot.aux0]
				t0:32 = mem32[ap + AmdPipe.kind]
				if t0:32 ~= PIPE_COMPUTE then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Validate compute pipeline shader VA, VGPRs, LDS blocks, and workgroup size
				t0 = mem64[ap + AmdPipe.gpipe + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 &= 255
				if t0 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.full_regs]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t0:32 >u 256 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.local_x]
				t1:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.local_y]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 *= t1
				t1:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.local_z]
				if t1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 *= t1
				if t0 >u 1024 then
					r0 = bt.Status.INVALID
					goto .done
				end

				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load
				t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				saved_dw := t0
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				// 1. Invalidate caches before compute dispatch
				addr_stack @a0, frame.s
				movi @a1, apm4r.GCR_GLI_INV_ALL | apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_INV
				a2 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_acquire_mem
				if r0 == 0 then
					goto .ovf_rb
				end

				// 2. COMPUTE_PGM_LO / HI
				t0 = mem64[ap + AmdPipe.gpipe + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
				t0 >>= 8
				addr_stack @a2, frame.regs
				mem32[a2 + 0] = t0:32
				t0 >>= 32
				t0:32 &= 0xff
				mem32[a2 + 4] = t0:32
				addr_stack @a0, frame.s
				movi @a1, ag10r.COMPUTE_PGM_LO
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_set_sh_regs
				if r0 == 0 then
					goto .ovf_rb
				end

				// 3. COMPUTE_PGM_RSRC1 & COMPUTE_PGM_RSRC2
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.full_regs]
				t0:32 -= 1
				t1:32 = mem8[ap + AmdPipe.cs_flags]
				if t1:32 == acs.AMD_CS_FLAG_WAVE64 then
					t0:32 >>= 2
				else
					t0:32 >>= 3
				end
				movi @t1, (0xc0 << ag10r.COMPUTE_PGM_RSRC1_FLOAT_MODE_SHIFT) | ag10r.COMPUTE_PGM_RSRC1_WGP_MODE_MASK | ag10r.COMPUTE_PGM_RSRC1_MEM_ORDERED_MASK | ag10r.COMPUTE_PGM_RSRC1_FWD_PROGRESS_MASK
				t0:32 |= t1:32
				addr_stack @a2, frame.regs
				mem32[a2 + 0] = t0:32
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.const_vec4s]
				t0:32 &= 0x1ff
				t0:32 <<= ag10r.COMPUTE_PGM_RSRC2_LDS_SIZE_SHIFT
				movi @t1, (16 << ag10r.COMPUTE_PGM_RSRC2_USER_SGPR_SHIFT) | ag10r.COMPUTE_PGM_RSRC2_TGID_X_EN_MASK | ag10r.COMPUTE_PGM_RSRC2_TGID_Y_EN_MASK | ag10r.COMPUTE_PGM_RSRC2_TGID_Z_EN_MASK | (2 << ag10r.COMPUTE_PGM_RSRC2_TIDIG_COMP_CNT_SHIFT)
				t0:32 |= t1:32
				mem32[a2 + 4] = t0:32
				addr_stack @a0, frame.s
				movi @a1, ag10r.COMPUTE_PGM_RSRC1
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_set_sh_regs
				if r0 == 0 then
					goto .ovf_rb
				end

				// 4. COMPUTE_PGM_RSRC3 = 0, COMPUTE_RESOURCE_LIMITS = 0, COMPUTE_TMPRING_SIZE = 0
				addr_stack @a0, frame.s
				movi @a1, ag10r.COMPUTE_PGM_RSRC3
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_set_sh_reg1
				if r0 == 0 then
					goto .ovf_rb
				end
				addr_stack @a0, frame.s
				movi @a1, ag10r.COMPUTE_RESOURCE_LIMITS
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_set_sh_reg1
				if r0 == 0 then
					goto .ovf_rb
				end
				addr_stack @a0, frame.s
				movi @a1, ag10r.COMPUTE_TMPRING_SIZE
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_set_sh_reg1
				if r0 == 0 then
					goto .ovf_rb
				end

				// 5. COMPUTE_START_X/Y/Z = 0, COMPUTE_NUM_THREAD_X/Y/Z = local_x/y/z
				addr_stack @a2, frame.regs
				t0 = 0
				mem32[a2 + 0] = t0:32
				mem32[a2 + 4] = t0:32
				mem32[a2 + 8] = t0:32
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.local_x]
				mem32[a2 + 12] = t0:32
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.local_y]
				mem32[a2 + 16] = t0:32
				t0:32 = mem32[ap + AmdPipe.gpipe + gt.GpuPipeline.local_z]
				mem32[a2 + 20] = t0:32
				addr_stack @a0, frame.s
				movi @a1, ag10r.COMPUTE_START_X
				a3 = 6
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_set_sh_regs
				if r0 == 0 then
					goto .ovf_rb
				end

				// 6. COMPUTE_USER_DATA_0..15 (st.cs_buf_va[0..3] + st.cs_push[0..7])
				addr_stack @a0, frame.s
				movi @a1, ag10r.COMPUTE_USER_DATA_0
				a2 = st
				a2 += AmdState.cs_buf_va
				a3 = 16
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_set_sh_regs
				if r0 == 0 then
					goto .ovf_rb
				end

				// 7. 7-dw GFX sequence: PKT3_SET_BASE(1, va) + PKT3_DISPATCH_INDIRECT(1, 0, initiator)
				// (Rewritten in-place to MEC-native PKT3_DISPATCH_INDIRECT(2, va_lo, va_hi, initiator) + PKT3_NOP(1) on Queue.COMPUTE submit!)
				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t1 = t0
				t1 += 7
				r0 = mem64[stack + frame.s + apm4.AmdPm4Stream.cap]
				if t1 >u r0 then
					goto .ovf_rb
				end
				a2 = mem64[stack + frame.s + apm4.AmdPm4Stream.base]
				a0 := t0
				a0 <<= 2
				a2 += a0
				movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_BASE << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
				mem32[a2 + 0] = a3:32
				a3 = 1
				mem32[a2 + 4] = a3:32
				mem32[a2 + 8] = va:32
				a3 := va
				a3 >>= 32
				mem32[a2 + 12] = a3:32
				movi @a3, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DISPATCH_INDIRECT << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
				mem32[a2 + 16] = a3:32
				a3 = 0
				mem32[a2 + 20] = a3:32
				movi @a3, ag10r.COMPUTE_DISPATCH_INITIATOR_COMPUTE_SHADER_EN_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_FORCE_START_AT_000_MASK
				t0:32 = mem8[ap + AmdPipe.cs_flags]
				if t0:32 == 0 then
					a3:32 |= ag10r.COMPUTE_DISPATCH_INITIATOR_CS_W32_EN_MASK
				end
				mem32[a2 + 24] = a3:32
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t1

				// 8. Post-dispatch compute barrier (CS_PARTIAL_FLUSH + GLV/GL1/GL2 WB+INV, valid on GFX & MEC!)
				addr_stack @a0, frame.s
				invoke acs.emit_barrier
				if r0 == 0 then
					goto .ovf_rb
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes] = t0
				t0:32 = mem32[cmd + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_COMPUTE | bt.CMD_FLAG_HAS_CS_INDIRECT
				mem32[cmd + bt.Cmd.flags] = t0:32
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				r0 = bt.Status.OK
				goto .done

				.ovf_rb:
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = saved_dw
				r0 = bt.Status.OVERFLOW
				.done:
			end
			ret
		end

	copy:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cmd @ abi.s0, desc @ abi.s1, y @ abi.s2, h @ abi.s3, row_b @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: gt.GpuCmdBuf, s: apm4.AmdPm4Stream), align 16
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
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.RECORDING then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[desc + bt.Copy.dst_va]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1 := t0
				t1 &= 3
				if t1 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load

				t0:32 = mem32[desc + bt.Copy.kind]
				if t0:32 == bt.CopyKind.FILL_U32 then
					t1 = mem64[desc + bt.Copy.bytes]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					r0 := t1
					r0 &= 3
					if r0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cpu_va]
					mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
					t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
					t0 >>= 2
					mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
					t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes]
					t0 >>= 2
					mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0
					addr_stack @a0, frame.s
					a1 = mem64[desc + bt.Copy.dst_va]
					a2 := t1
					a3:32 = mem32[desc + bt.Copy.src_va]
					a4 = apm4r.PM4_SHADER_TYPE_GFX
					invoke apm4.emit_dma_fill32
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
					t0 <<= 2
					mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes] = t0
					goto .ok_store
				end

				// Non-fill copies require valid 4B-aligned src_va
				t1 = mem64[desc + bt.Copy.src_va]
				if t1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				r0 := t1
				r0 &= 3
				if r0 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				if t0:32 == bt.CopyKind.BUF_TO_BUF then
					a3 = mem64[desc + bt.Copy.bytes]
					if a3 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					addr_stack @a0, frame.cb
					a1 = mem64[desc + bt.Copy.src_va]
					a2 = mem64[desc + bt.Copy.dst_va]
					invoke _emit_dma_copy
					if r0 ~= bt.Status.OK then
						goto .done
					end
					goto .ok_store
				end

				if t0:32 == bt.CopyKind.BUF_TO_TEX then
					goto .do_2d
				end
				if t0:32 == bt.CopyKind.TEX_TO_BUF then
					.do_2d:
					h:32 = mem32[desc + bt.Copy.height]
					if h:32 == 0 then
						h = 1
					end
					row_b:32 = mem32[desc + bt.Copy.width]
					if row_b:32 == 0 then
						row_b:32 = mem32[desc + bt.Copy.src_pitch]
					end
					t0:32 = mem32[desc + bt.Copy.src_pitch]
					t1:32 = mem32[desc + bt.Copy.dst_pitch]
					// Contiguous fast path when src_pitch == dst_pitch and rows are packed
					if t0:32 == t1:32 then
						if t0:32 == 0 then
							goto .do_2d_flat
						end
						if t0:32 == row_b:32 then
							.do_2d_flat:
							a3 = mem64[desc + bt.Copy.bytes]
							if a3 == 0 then
								a3 := row_b
								a3 *= h
							end
							if a3 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							addr_stack @a0, frame.cb
							a1 = mem64[desc + bt.Copy.src_va]
							a2 = mem64[desc + bt.Copy.dst_va]
							invoke _emit_dma_copy
							if r0 ~= bt.Status.OK then
								goto .done
							end
							goto .ok_store
						end
					end
					// Row-by-row pitch copy
					if row_b:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if t0:32 <u row_b:32 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if t1:32 <u row_b:32 then
						r0 = bt.Status.INVALID
						goto .done
					end
					y = 0
					.row_lp:
					if y:32 <u h:32 then
						t0:32 = mem32[desc + bt.Copy.src_pitch]
						t0 *= y
						a1 = mem64[desc + bt.Copy.src_va]
						a1 += t0
						t1:32 = mem32[desc + bt.Copy.dst_pitch]
						t1 *= y
						a2 = mem64[desc + bt.Copy.dst_va]
						a2 += t1
						addr_stack @a0, frame.cb
						a3:32 = row_b:32
						invoke _emit_dma_copy
						if r0 ~= bt.Status.OK then
							goto .done
						end
						y:32 += 1
						goto .row_lp
					end
					goto .ok_store
				end

				r0 = bt.Status.INVALID
				goto .done

				.ok_store:
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	barrier:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cmd @ abi.s0, mask @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(cb: gt.GpuCmdBuf), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				mask:32 = a1:32
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load

				// Emit GFX-only PFP_SYNC_ME only when caller explicitly targets TO_INDIRECT (not generic Barrier.ALL on MEC compute ring)
				if mask:32 ~= bt.Barrier.ALL then
					t0:32 = mask:32
					t0:32 &= bt.Barrier.TO_INDIRECT
					if t0:32 ~= 0 then
						t0:32 = mem32[cmd + bt.Cmd.flags]
						t0:32 |= bt.CMD_FLAG_HAS_GFX
						mem32[cmd + bt.Cmd.flags] = t0:32
						addr_stack @a0, frame.cb
						invoke amd.cmd_barrier_indirect
						if r0 ~= 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
					end
				end

				t0:32 = mask:32
				movi @r0, bt.Barrier.COMPUTE | bt.Barrier.TO_GFX | bt.Barrier.TO_COMPUTE | bt.Barrier.GFX | bt.Barrier.TO_HOST
				t0:32 &= r0:32
				if t0:32 ~= 0 then
					addr_stack @a0, frame.cb
					a1 = gt.GPU_BARRIER_ALL
					invoke amd.cmd_barrier
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	timestamp:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cmd @ abi.s0, dst @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(cb: gt.GpuCmdBuf), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				dst := a1
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load
				t0:32 = mem32[cmd + bt.Cmd.state]
				addr_stack @a0, frame.cb
				a1 := dst
				if t0:32 == bt.CmdState.IN_PASS then
					invoke amd.cmd_gfx_timestamp
				else
					invoke amd.cmd_timestamp
				end
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_store
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	submit:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let dev @ abi.s0, q @ abi.s1, cmd @ abi.s2, out @ abi.s3, st @ abi.s4
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: gt.GpuCmdBuf, gf: gt.GpuFence, vdesc: pm4v.Pm4VerifyDesc, verr: pm4v.Pm4VerifyError), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a3 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				q:32 = a1:32
				cmd := a2
				out := a3
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.submits_seen]
				t0:32 += 1
				mem32[st + AmdState.faults + AmdFaults.submits_seen] = t0:32
				t0:32 = mem32[st + AmdState.faults + AmdFaults.crash_at_submit]
				if t0:32 ~= 0 then
					t0 = 0
					mem32[st + AmdState.faults + AmdFaults.crash_at_submit] = t0:32
					t0 = 1
					mem32[dev + bt.Device.lost] = t0:32
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.inject_mask]
				t0:32 &= FAULT_SUBMIT
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = smem32[st + AmdState.faults + AmdFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.TIMEOUT
					end
					goto .done
				end
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.FINISHED then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[cmd + bt.Cmd.err]
				if t0:32 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				// Hardware ring-safety guard: never submit GFX-only PM4 packets to MEC Compute ring!
				if q:32 == bt.Queue.COMPUTE then
					t0:32 = mem32[cmd + bt.Cmd.flags]
					t0:32 &= bt.CMD_FLAG_HAS_GFX
					if t0:32 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[cmd + bt.Cmd.flags]
					t0:32 &= bt.CMD_FLAG_HAS_CS_INDIRECT
					if t0:32 ~= 0 then
						a0 := cmd
						invoke _patch_cs_indirect_mec
					end
				end
				// Guard AMDGPU kernel single-IB ceiling (AMDGPU_IB_MAX_SIZE = 1 MiB)
				t0 = mem64[cmd + bt.Cmd.cursor]
				movi @r0, 1048576
				if t0 >u r0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.flags]
				t0:32 &= bt.DEV_FLAG_VALIDATE_PM4
				if t0:32 ~= 0 then
					t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
					mem64[stack + frame.vdesc + pm4v.Pm4VerifyDesc.ib_cpu_va] = t0
					t0 = mem64[cmd + bt.Cmd.ib_gpu_va]
					mem64[stack + frame.vdesc + pm4v.Pm4VerifyDesc.ib_gpu_va] = t0
					t0 = mem64[cmd + bt.Cmd.cursor]
					mem64[stack + frame.vdesc + pm4v.Pm4VerifyDesc.ib_bytes] = t0
					mem32[stack + frame.vdesc + pm4v.Pm4VerifyDesc.queue] = q:32
					t0 = 0
					mem32[stack + frame.vdesc + pm4v.Pm4VerifyDesc.flags] = t0:32
					a0 = st
					a0 += AmdState.mmu
					addr_stack @a1, frame.vdesc
					addr_stack @a2, frame.verr
					invoke pm4v.verify_ib
					if r0 ~= pm4v.PM4_OK then
						t0:32 = mem32[stack + frame.verr + pm4v.Pm4VerifyError.dword_idx]
						t0 <<= 32
						r0:32 = mem32[stack + frame.verr + pm4v.Pm4VerifyError.code]
						t0 |= r0
						mem64[dev + bt.Device.aux0] = t0
						t0 = mem64[stack + frame.verr + pm4v.Pm4VerifyError.bad_va]
						mem64[dev + bt.Device.aux1] = t0
						t0:32 = mem32[stack + frame.verr + pm4v.Pm4VerifyError.code]
						movi @r0, pm4v.PM4_ERR_IB_SIZE
						if t0:32 == r0:32 then
							r0 = bt.Status.OVERFLOW
						else
							r0 = bt.Status.HAZARD
						end
						goto .done
					end
				end
				a0 := cmd
				addr_stack @a1, frame.cb
				invoke _cb_load

				// amd.submit_queue(rdi=amd_dev*, rsi=GpuCmdBuf*, edx=queue_id, ecx=shared_bo, r8=GpuFence*)
				a0 = st
				a0 += AmdState.amd_dev
				addr_stack @a1, frame.cb
				a2:32 = q:32
				a3 = 0
				if q:32 == bt.Queue.GFX then
					a3:32 = mem32[st + AmdState.pass_export_bo]
					t0 = 0
					mem32[st + AmdState.pass_export_bo] = t0:32
				end
				addr_stack @a4, frame.gf
				invoke amd.submit_queue
				if r0 ~= 0 then
					r0 = bt.Status.IO
					goto .done
				end
				t0 = mem64[stack + frame.gf + gt.GpuFence.value]
				mem64[out + bt.Fence.value] = t0
				t0 = 0
				mem64[out + bt.Fence.cpu_va] = t0
				t0:32 = mem32[stack + frame.gf + gt.GpuFence.sync_obj]
				mem32[out + bt.Fence.sync_obj] = t0:32
				mem32[out + bt.Fence.queue] = q:32
				t0 = bt.BackendKind.AMD
				mem32[out + bt.Fence.tag] = t0:32
				t0 = 0
				mem32[out + bt.Fence.status] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	submit_batch:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, idx @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: gt.GpuCmdBuf, gf: gt.GpuFence, vdesc: pm4v.Pm4VerifyDesc, verr: pm4v.Pm4VerifyError), align 16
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
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.submits_seen]
				t0:32 += 1
				mem32[st + AmdState.faults + AmdFaults.submits_seen] = t0:32
				t0:32 = mem32[st + AmdState.faults + AmdFaults.crash_at_submit]
				if t0:32 ~= 0 then
					t0 = 0
					mem32[st + AmdState.faults + AmdFaults.crash_at_submit] = t0:32
					t0 = 1
					mem32[dev + bt.Device.lost] = t0:32
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = bt.Status.LOST
					goto .done
				end
				t0:32 = mem32[st + AmdState.faults + AmdFaults.inject_mask]
				t0:32 &= FAULT_SUBMIT
				if t0:32 ~= 0 then
					t0:32 = mem32[st + AmdState.faults + AmdFaults.faults_hit]
					t0:32 += 1
					mem32[st + AmdState.faults + AmdFaults.faults_hit] = t0:32
					r0 = smem32[st + AmdState.faults + AmdFaults.inject_err]
					if r0 == 0 then
						r0 = bt.Status.TIMEOUT
					end
					goto .done
				end

				// Atomic fail-closed pre-validation of ALL 0 ..< cmd_count IBs before submitting IB 0
				idx = 0
				.vlp:
				t0:32 = mem32[desc + bt.Submit.cmd_count]
				if idx:32 <u t0:32 then
					a0 = mem64[desc + bt.Submit.cmds]
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t1 = idx
					t1 <<= 3
					a0 = mem64[a0 + t1]
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[a0 + bt.Cmd.state]
					if t0:32 ~= bt.CmdState.FINISHED then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[a0 + bt.Cmd.err]
					if t0:32 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0:32 = mem32[desc + bt.Submit.queue]
					if t0:32 == bt.Queue.COMPUTE then
						t0:32 = mem32[a0 + bt.Cmd.flags]
						t0:32 &= bt.CMD_FLAG_HAS_GFX
						if t0:32 ~= 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						t0:32 = mem32[a0 + bt.Cmd.flags]
						t0:32 &= bt.CMD_FLAG_HAS_CS_INDIRECT
						if t0:32 ~= 0 then
							invoke _patch_cs_indirect_mec
							a0 = mem64[desc + bt.Submit.cmds]
							t1 = idx
							t1 <<= 3
							a0 = mem64[a0 + t1]
						end
					end
					t0 = mem64[a0 + bt.Cmd.cursor]
					movi @t1, 1048576
					if t0 >u t1 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0:32 = mem32[dev + bt.Device.flags]
					t0:32 &= bt.DEV_FLAG_VALIDATE_PM4
					if t0:32 ~= 0 then
						t0 = mem64[a0 + bt.Cmd.ib_cpu_va]
						mem64[stack + frame.vdesc + pm4v.Pm4VerifyDesc.ib_cpu_va] = t0
						t0 = mem64[a0 + bt.Cmd.ib_gpu_va]
						mem64[stack + frame.vdesc + pm4v.Pm4VerifyDesc.ib_gpu_va] = t0
						t0 = mem64[a0 + bt.Cmd.cursor]
						mem64[stack + frame.vdesc + pm4v.Pm4VerifyDesc.ib_bytes] = t0
						t0:32 = mem32[desc + bt.Submit.queue]
						mem32[stack + frame.vdesc + pm4v.Pm4VerifyDesc.queue] = t0:32
						t0 = 0
						mem32[stack + frame.vdesc + pm4v.Pm4VerifyDesc.flags] = t0:32
						a0 = st
						a0 += AmdState.mmu
						addr_stack @a1, frame.vdesc
						addr_stack @a2, frame.verr
						invoke pm4v.verify_ib
						if r0 ~= pm4v.PM4_OK then
							t0:32 = mem32[stack + frame.verr + pm4v.Pm4VerifyError.dword_idx]
							t0 <<= 32
							r0:32 = mem32[stack + frame.verr + pm4v.Pm4VerifyError.code]
							t0 |= r0
							mem64[dev + bt.Device.aux0] = t0
							t0 = mem64[stack + frame.verr + pm4v.Pm4VerifyError.bad_va]
							mem64[dev + bt.Device.aux1] = t0
							t0:32 = mem32[stack + frame.verr + pm4v.Pm4VerifyError.code]
							movi @r0, pm4v.PM4_ERR_IB_SIZE
							if t0:32 == r0:32 then
								r0 = bt.Status.OVERFLOW
							else
								r0 = bt.Status.HAZARD
							end
							goto .done
						end
					end
					idx:32 += 1
					goto .vlp
				end

				// Wait on any cross-queue wait_fences first
				idx = 0
				.wlp:
				t0:32 = mem32[desc + bt.Submit.wait_count]
				if idx:32 <u t0:32 then
					t1 = idx
					t1 <<= 5
					a1 = mem64[desc + bt.Submit.wait_fences]
					a1 += t1
					a0 := dev
					movi @a2, -1
					invoke wait
					if r0 ~= bt.Status.OK then
						goto .done
					end
					idx:32 += 1
					goto .wlp
				end

				// Submit each command buffer on desc.queue with optional shared_bo (DMA-BUF)
				idx = 0
				.slp:
				t0:32 = mem32[desc + bt.Submit.cmd_count]
				if idx:32 <u t0:32 then
					t1 = idx
					t1 <<= 3
					a0 = mem64[desc + bt.Submit.cmds]
					a0 = mem64[a0 + t1]
					addr_stack @a1, frame.cb
					invoke _cb_load
					a0 = st
					a0 += AmdState.amd_dev
					addr_stack @a1, frame.cb
					a2:32 = mem32[desc + bt.Submit.queue]
					a3:32 = mem32[desc + bt.Submit.shared_bo]
					addr_stack @a4, frame.gf
					invoke amd.submit_queue
					if r0 ~= 0 then
						r0 = bt.Status.IO
						goto .done
					end
					idx:32 += 1
					goto .slp
				end
				t0 = mem64[stack + frame.gf + gt.GpuFence.value]
				mem64[out + bt.Fence.value] = t0
				t0 = 0
				mem64[out + bt.Fence.cpu_va] = t0
				t0:32 = mem32[stack + frame.gf + gt.GpuFence.sync_obj]
				mem32[out + bt.Fence.sync_obj] = t0:32
				t0:32 = mem32[desc + bt.Submit.queue]
				mem32[out + bt.Fence.queue] = t0:32
				t0 = bt.BackendKind.AMD
				mem32[out + bt.Fence.tag] = t0:32
				t0 = 0
				mem32[out + bt.Fence.status] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	wait:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let st @ abi.s0, tout @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(gf: gt.GpuFence, ts: lsys.Timespec), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				st = mem64[a0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				tout := a2
				t0 = mem64[a1 + bt.Fence.value]
				mem64[stack + frame.gf + gt.GpuFence.value] = t0
				t0:32 = mem32[a1 + bt.Fence.sync_obj]
				mem32[stack + frame.gf + gt.GpuFence.sync_obj] = t0:32
				// Convert relative timeout_ns to absolute CLOCK_MONOTONIC deadline for AMDGPU_WAIT_CS
				// (preserve 0 = non-blocking poll and 0xFFFFFFFFFFFFFFFF = infinite wait)
				if tout ~= 0 then
					t0 = -1
					if tout ~= t0 then
						a0 = lsys.CLOCK_MONOTONIC
						addr_stack @a1, frame.ts
						sys_trap lsys.SYS_CLOCK_GETTIME
						if r0 == 0 then
							t0 = mem64[stack + frame.ts + lsys.Timespec.tv_sec]
							t1 = mem64[stack + frame.ts + lsys.Timespec.tv_nsec]
							movi @a0, 1000000000
							t0 *= a0
							t0 += t1
							t1 := t0
							t1 += tout
							if t1 <u t0 then
								t1 = -1
							end
							tout := t1
						else
							tout = -1
						end
					end
				end
				a0 = st
				a0 += AmdState.amd_dev
				addr_stack @a1, frame.gf
				a2 := tout
				invoke amd.wait_fence
				movi @t0, gt.GPU_ERR_TIMEOUT
				if r0 == t0 then
					r0 = bt.Status.TIMEOUT
				elseif r0 ~= 0 then
					r0 = bt.Status.IO
				end
				.done:
			end
			ret
		end

	poll:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let st @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, locals(gf: gt.GpuFence), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				st = mem64[a0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[a1 + bt.Fence.value]
				mem64[stack + frame.gf + gt.GpuFence.value] = t0
				t0:32 = mem32[a1 + bt.Fence.sync_obj]
				mem32[stack + frame.gf + gt.GpuFence.sync_obj] = t0:32
				a0 = st
				a0 += AmdState.amd_dev
				addr_stack @a1, frame.gf
				invoke amd.poll_fence
				movi @t0, gt.GPU_ERR_TIMEOUT
				if r0 == 0 then
					r0 = 1
				elseif r0 == t0 then
					r0 = 0
				else
					r0 = bt.Status.IO
				end
				.done:
			end
			ret
		end

else

	// Clean 6-ABI stub on non-sysv_x64 targets
	get_ops:
		do
			let out @ abi.arg0, fn_p @ abi.t0
			if out == 0 then
				ret
			end
			addr.near @fn_p, open
			mem64[out + bt.DriverOps.open] = fn_p
			addr.near @fn_p, close
			mem64[out + bt.DriverOps.close] = fn_p
			addr.near @fn_p, caps
			mem64[out + bt.DriverOps.caps] = fn_p
			ret
		end

	open:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	close:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	caps:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	export_dmabuf:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	faults_ptr:
		do
			let r0 @ abi.ret0
			r0 = 0
			ret
		end

	hw_exec_state:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	recover:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

end

end

// Composable backend regions (emits internal AMD PM4/DRM/gmem dependencies cleanly)
region core, exec, align=16
if_abi linux
	emit_once smem.text
	emit_once half.text
	emit_once linux.text
	emit_once xport.text
	emit_once vm.text
	emit_once rdna.text
	emit_once gmem.text
	emit amdgpu.text
	emit apm4.text
	emit acmd.core
	emit amd.core
	emit acs.text
	emit acmd.compute
	emit amd.compute
	emit agfx.text
	emit agcmd.text
	emit amd.gfx
	emit pm4v.text
end
	emit text
end
