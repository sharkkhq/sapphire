// std/bifrost/drivers/profiles.asm — Layer 1: Centralized Silicon Profile & Ops Registry
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero globals, 0 bytes emitted on import, pin-safe.
// Single authoritative source mapping every Bifrost driver family to its SiliconProfile
// so Core (caps, views, program_bindings, textures) never branches on BackendKind.

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/silicon.asm" as hw
import "std/bifrost/drivers/amd/rdna2.asm" as amd_r2
import "std/bifrost/drivers/amd/rdna3.asm" as amd_r3
import "std/bifrost/drivers/intel/xe.asm" as intel_xe
import "std/bifrost/drivers/nvidia/ampere.asm" as nv_amp
import "std/bifrost/drivers/adreno/a7xx.asm" as adreno_a7
import "std/bifrost/drivers/apple/agx.asm" as apple_agx
import "std/bifrost/drivers/mali/valhall.asm" as mali_vh
import "std/bifrost/drivers/videocore/v3d.asm" as vc_v3d
if_arch x86
	import "std/bifrost/drivers/cpu/x64.asm" as cpu_arch
else
	import "std/bifrost/drivers/cpu/a64.asm" as cpu_arch
end
import "std/bifrost/drivers/sim/model.asm" as sim_m

_BCAP_FULL = bt.BCAP_FIXED_ARRAY | bt.BCAP_DYN_UNIFORM_IDX | bt.BCAP_PARTIAL_BIND | bt.BCAP_COMPUTE_TABLE
_GCAP_CPU = bt.GCAP_MULTI_STREAM | bt.GCAP_INST_DIVISOR | bt.GCAP_PRIM_RESTART | bt.GCAP_STENCIL | bt.GCAP_INDEP_BLEND | bt.GCAP_DEPTH_BOUNDS | bt.GCAP_DEPTH_CLAMP | bt.GCAP_MSAA_2X | bt.GCAP_MSAA_4X | bt.GCAP_MSAA_RESOLVE | bt.GCAP_ALPHA_TO_COV
_GCAP_AMD = bt.GCAP_STENCIL | bt.GCAP_INDEP_BLEND

contract cb_silicon_profile
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract cb_silicon_ops
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function fill_profile_kind(kind: u32, gen_hint: u32, out: *hw.SiliconProfile): i32
contract fill_profile_kind
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function fill_profile_caps(caps: *const bt.Caps, out: *hw.SiliconProfile): i32
contract fill_profile_caps
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

// hydro: function fill_profile_device(dev: *const bt.Device, out: *hw.SiliconProfile): i32
contract fill_profile_device
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function fill_silicon_ops(dev: *const bt.Device, out: *hw.SiliconOps): i32
contract fill_silicon_ops
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

// Per-driver SiliconProfile callbacks (compatible with DriverOps.silicon_profile)
// hydro: function probe_amd(dev: *const bt.Device, out: *hw.SiliconProfile): i32
contract probe_amd
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_cpu
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_sim
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_intel
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_nvidia
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_adreno
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_metal
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_mali
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract probe_videocore
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract _zero_profile
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16

_zero_profile:
	do
		let p @ abi.arg0, i @ abi.t0, z @ abi.t1, r0 @ abi.ret0
		i = 0
		z = 0
		while i <u hw.SiliconProfile.SIZE do
			mem64[p + i] = z
			i += 8
		end
		r0 = 0
		ret
	end

// fill_profile_kind(kind: arg0, gen_hint: arg1, out: arg2) -> Status.OK / -err
fill_profile_kind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let kind @ abi.s0, gen @ abi.s1, out @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			kind:32 = a0:32
			gen:32 = a1:32
			out := a2
			a0 := out
			invoke _zero_profile

			if kind:32 == bt.BackendKind.AUTO then
				r0 = bt.Status.UNSUPPORTED
				goto .done
			elseif kind:32 == bt.BackendKind.AMD then
				if gen:32 == 11 then
					t0 = amd_r3.FAMILY
					mem32[out + hw.SiliconProfile.family] = t0:32
					t0 = amd_r3.GEN_ID
					mem32[out + hw.SiliconProfile.gen_id] = t0:32
					t0 = amd_r3.TRANSPORTS
					mem32[out + hw.SiliconProfile.transports] = t0:32
					t0 = amd_r3.WAVE_MIN
					mem32[out + hw.SiliconProfile.wave_min] = t0:32
					t0 = amd_r3.WAVE_MAX
					mem32[out + hw.SiliconProfile.wave_max] = t0:32
					movi @t0, amd_r3.LDS_BYTES
					mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
					movi @t0, amd_r3.TILE_MEM_BYTES
					mem32[out + hw.SiliconProfile.tile_mem_bytes] = t0:32
					t0 = amd_r3.MAX_WG_SIZE
					mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
					t0 = amd_r3.TEX_DESC_BYTES
					mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
					t0 = amd_r3.BUF_DESC_BYTES
					mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
					t0 = amd_r3.SAMP_DESC_BYTES
					mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
					t0 = amd_r3.VA_BITS
					mem32[out + hw.SiliconProfile.va_bits] = t0:32
					t0 = amd_r3.PITCH_ALIGN
					mem32[out + hw.SiliconProfile.pitch_align] = t0:32
					t0 = amd_r3.UBO_ALIGN
					mem32[out + hw.SiliconProfile.ubo_align] = t0:32
					t0 = amd_r3.SSBO_ALIGN
					mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
					movi @t0, amd_r3.SIL_EXEC
					mem64[out + hw.SiliconProfile.exec_caps] = t0
					movi @t0, amd_r3.SIL_GFX
					mem64[out + hw.SiliconProfile.gfx_caps] = t0
					movi @t0, amd_r3.SIL_TEX
					mem64[out + hw.SiliconProfile.tex_caps] = t0
					movi @t0, amd_r3.SIL_SYNC
					mem64[out + hw.SiliconProfile.sync_caps] = t0
					movi @t0, amd_r3.WIRED_EXEC
					mem64[out + hw.SiliconProfile.wired_exec] = t0
					movi @t0, amd_r3.WIRED_GFX
					mem64[out + hw.SiliconProfile.wired_gfx] = t0
					movi @t0, amd_r3.WIRED_TEX
					mem64[out + hw.SiliconProfile.wired_tex] = t0
					movi @t0, amd_r3.WIRED_SYNC
					mem64[out + hw.SiliconProfile.wired_sync] = t0
				else
					t0 = amd_r2.FAMILY
					mem32[out + hw.SiliconProfile.family] = t0:32
					t0 = amd_r2.GEN_ID
					mem32[out + hw.SiliconProfile.gen_id] = t0:32
					t0 = amd_r2.TRANSPORTS
					mem32[out + hw.SiliconProfile.transports] = t0:32
					t0 = amd_r2.WAVE_MIN
					mem32[out + hw.SiliconProfile.wave_min] = t0:32
					t0 = amd_r2.WAVE_MAX
					mem32[out + hw.SiliconProfile.wave_max] = t0:32
					movi @t0, amd_r2.LDS_BYTES
					mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
					movi @t0, amd_r2.TILE_MEM_BYTES
					mem32[out + hw.SiliconProfile.tile_mem_bytes] = t0:32
					t0 = amd_r2.MAX_WG_SIZE
					mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
					t0 = amd_r2.TEX_DESC_BYTES
					mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
					t0 = amd_r2.BUF_DESC_BYTES
					mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
					t0 = amd_r2.SAMP_DESC_BYTES
					mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
					t0 = amd_r2.VA_BITS
					mem32[out + hw.SiliconProfile.va_bits] = t0:32
					t0 = amd_r2.PITCH_ALIGN
					mem32[out + hw.SiliconProfile.pitch_align] = t0:32
					t0 = amd_r2.UBO_ALIGN
					mem32[out + hw.SiliconProfile.ubo_align] = t0:32
					t0 = amd_r2.SSBO_ALIGN
					mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
					movi @t0, amd_r2.SIL_EXEC
					mem64[out + hw.SiliconProfile.exec_caps] = t0
					movi @t0, amd_r2.SIL_GFX
					mem64[out + hw.SiliconProfile.gfx_caps] = t0
					movi @t0, amd_r2.SIL_TEX
					mem64[out + hw.SiliconProfile.tex_caps] = t0
					movi @t0, amd_r2.SIL_SYNC
					mem64[out + hw.SiliconProfile.sync_caps] = t0
					movi @t0, amd_r2.WIRED_EXEC
					mem64[out + hw.SiliconProfile.wired_exec] = t0
					movi @t0, amd_r2.WIRED_GFX
					mem64[out + hw.SiliconProfile.wired_gfx] = t0
					movi @t0, amd_r2.WIRED_TEX
					mem64[out + hw.SiliconProfile.wired_tex] = t0
					movi @t0, amd_r2.WIRED_SYNC
					mem64[out + hw.SiliconProfile.wired_sync] = t0
				end
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 24
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = _BCAP_FULL
				mem32[out + hw.SiliconProfile.binding_caps] = t0:32
				t0 = _GCAP_AMD
				mem32[out + hw.SiliconProfile.gfx_state_caps] = t0:32
				t0 = hw.PROF_FLG_NEEDS_GPU_VA | hw.PROF_FLG_TILED_MULTI_MIP | hw.PROF_FLG_STORAGE_4_16
				mem32[out + hw.SiliconProfile.profile_flags] = t0:32
			elseif kind:32 == bt.BackendKind.CPU then
				t0 = cpu_arch.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = cpu_arch.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = cpu_arch.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = cpu_arch.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = cpu_arch.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, cpu_arch.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				t0 = cpu_arch.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = cpu_arch.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = cpu_arch.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = cpu_arch.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = cpu_arch.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = cpu_arch.PITCH_ALIGN
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = cpu_arch.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = cpu_arch.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				movi @t0, cpu_arch.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, cpu_arch.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, cpu_arch.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, cpu_arch.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				movi @t0, cpu_arch.WIRED_EXEC
				mem64[out + hw.SiliconProfile.wired_exec] = t0
				movi @t0, cpu_arch.WIRED_GFX
				mem64[out + hw.SiliconProfile.wired_gfx] = t0
				movi @t0, cpu_arch.WIRED_TEX
				mem64[out + hw.SiliconProfile.wired_tex] = t0
				movi @t0, cpu_arch.WIRED_SYNC
				mem64[out + hw.SiliconProfile.wired_sync] = t0
				t0 = bt.EXEC_HOST_EMULATION
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 24
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1 | 2 | 4
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = _BCAP_FULL
				mem32[out + hw.SiliconProfile.binding_caps] = t0:32
				t0 = _GCAP_CPU
				mem32[out + hw.SiliconProfile.gfx_state_caps] = t0:32
				t0 = hw.PROF_FLG_NEEDS_CPU_VA | hw.PROF_FLG_CPU_FMT_TABLE
				mem32[out + hw.SiliconProfile.profile_flags] = t0:32
			elseif kind:32 == bt.BackendKind.SIM then
				t0 = sim_m.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = sim_m.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = bt.EXEC_MODEL
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = sim_m.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = sim_m.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = sim_m.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, sim_m.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				t0 = sim_m.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = sim_m.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = sim_m.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = sim_m.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = sim_m.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = sim_m.PITCH_ALIGN
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = sim_m.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = sim_m.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 24
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1 | 2 | 4
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = _BCAP_FULL
				mem32[out + hw.SiliconProfile.binding_caps] = t0:32
				t0 = _GCAP_CPU
				mem32[out + hw.SiliconProfile.gfx_state_caps] = t0:32
				movi @t0, sim_m.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, sim_m.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, sim_m.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, sim_m.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				movi @t0, sim_m.WIRED_EXEC
				mem64[out + hw.SiliconProfile.wired_exec] = t0
				movi @t0, sim_m.WIRED_GFX
				mem64[out + hw.SiliconProfile.wired_gfx] = t0
				movi @t0, sim_m.WIRED_TEX
				mem64[out + hw.SiliconProfile.wired_tex] = t0
				movi @t0, sim_m.WIRED_SYNC
				mem64[out + hw.SiliconProfile.wired_sync] = t0
			elseif kind:32 == bt.BackendKind.INTEL then
				t0 = intel_xe.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = intel_xe.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = intel_xe.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = intel_xe.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = intel_xe.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, intel_xe.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				t0 = intel_xe.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = intel_xe.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = intel_xe.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = intel_xe.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = intel_xe.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = intel_xe.PITCH_ALIGN
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = intel_xe.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = intel_xe.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 20
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = bt.BCAP_FIXED_ARRAY
				mem32[out + hw.SiliconProfile.binding_caps] = t0:32
				movi @t0, intel_xe.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, intel_xe.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, intel_xe.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, intel_xe.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				movi @t0, intel_xe.WIRED_EXEC
				mem64[out + hw.SiliconProfile.wired_exec] = t0
				movi @t0, intel_xe.WIRED_GFX
				mem64[out + hw.SiliconProfile.wired_gfx] = t0
				movi @t0, intel_xe.WIRED_TEX
				mem64[out + hw.SiliconProfile.wired_tex] = t0
				movi @t0, intel_xe.WIRED_SYNC
				mem64[out + hw.SiliconProfile.wired_sync] = t0
			elseif kind:32 == bt.BackendKind.NVIDIA then
				t0 = nv_amp.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = nv_amp.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = nv_amp.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = nv_amp.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = nv_amp.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, nv_amp.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				t0 = nv_amp.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = nv_amp.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = nv_amp.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = nv_amp.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = nv_amp.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = nv_amp.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = nv_amp.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 20
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = bt.BCAP_FIXED_ARRAY
				mem32[out + hw.SiliconProfile.binding_caps] = t0:32
				movi @t0, nv_amp.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, nv_amp.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, nv_amp.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, nv_amp.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				movi @t0, nv_amp.WIRED_EXEC
				mem64[out + hw.SiliconProfile.wired_exec] = t0
				movi @t0, nv_amp.WIRED_GFX
				mem64[out + hw.SiliconProfile.wired_gfx] = t0
				movi @t0, nv_amp.WIRED_TEX
				mem64[out + hw.SiliconProfile.wired_tex] = t0
				movi @t0, nv_amp.WIRED_SYNC
				mem64[out + hw.SiliconProfile.wired_sync] = t0
			elseif kind:32 == bt.BackendKind.ADRENO then
				t0 = adreno_a7.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = adreno_a7.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = adreno_a7.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = adreno_a7.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = adreno_a7.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, adreno_a7.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				movi @t0, adreno_a7.TILE_MEM_BYTES
				mem32[out + hw.SiliconProfile.tile_mem_bytes] = t0:32
				t0 = adreno_a7.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = adreno_a7.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = adreno_a7.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = adreno_a7.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = 32
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = adreno_a7.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = adreno_a7.PITCH_ALIGN
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = adreno_a7.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = adreno_a7.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				t0 = bt.MIP_LAYOUT_ADRENO_LIN
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 20
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = bt.BCAP_FIXED_ARRAY
				mem32[out + hw.SiliconProfile.binding_caps] = t0:32
				movi @t0, adreno_a7.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, adreno_a7.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, adreno_a7.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, adreno_a7.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				movi @t0, adreno_a7.WIRED_EXEC
				mem64[out + hw.SiliconProfile.wired_exec] = t0
				movi @t0, adreno_a7.WIRED_GFX
				mem64[out + hw.SiliconProfile.wired_gfx] = t0
				movi @t0, adreno_a7.WIRED_TEX
				mem64[out + hw.SiliconProfile.wired_tex] = t0
				movi @t0, adreno_a7.WIRED_SYNC
				mem64[out + hw.SiliconProfile.wired_sync] = t0
			elseif kind:32 == bt.BackendKind.METAL then
				t0 = apple_agx.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = apple_agx.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = apple_agx.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = apple_agx.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = apple_agx.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, apple_agx.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				movi @t0, apple_agx.TILE_MEM_BYTES
				mem32[out + hw.SiliconProfile.tile_mem_bytes] = t0:32
				t0 = apple_agx.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = apple_agx.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = apple_agx.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = apple_agx.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = apple_agx.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = apple_agx.PITCH_ALIGN
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = apple_agx.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = apple_agx.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 20
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = bt.BCAP_FIXED_ARRAY
				mem32[out + hw.SiliconProfile.binding_caps] = t0:32
				movi @t0, apple_agx.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, apple_agx.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, apple_agx.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, apple_agx.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				movi @t0, apple_agx.WIRED_EXEC
				mem64[out + hw.SiliconProfile.wired_exec] = t0
				movi @t0, apple_agx.WIRED_GFX
				mem64[out + hw.SiliconProfile.wired_gfx] = t0
				movi @t0, apple_agx.WIRED_TEX
				mem64[out + hw.SiliconProfile.wired_tex] = t0
				movi @t0, apple_agx.WIRED_SYNC
				mem64[out + hw.SiliconProfile.wired_sync] = t0
			elseif kind:32 == bt.BackendKind.MALI then
				t0 = mali_vh.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = mali_vh.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = mali_vh.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = mali_vh.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = mali_vh.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, mali_vh.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				movi @t0, mali_vh.TILE_MEM_BYTES
				mem32[out + hw.SiliconProfile.tile_mem_bytes] = t0:32
				t0 = mali_vh.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = mali_vh.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = mali_vh.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = mali_vh.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = mali_vh.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = mali_vh.PITCH_ALIGN
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = mali_vh.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = mali_vh.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 20
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				movi @t0, mali_vh.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, mali_vh.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, mali_vh.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, mali_vh.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				// WIRED_* intentionally 0 (scaffold — not yet wired)
			elseif kind:32 == bt.BackendKind.VIDEOCORE then
				t0 = vc_v3d.FAMILY
				mem32[out + hw.SiliconProfile.family] = t0:32
				t0 = vc_v3d.GEN_ID
				mem32[out + hw.SiliconProfile.gen_id] = t0:32
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = vc_v3d.TRANSPORTS
				mem32[out + hw.SiliconProfile.transports] = t0:32
				t0 = vc_v3d.WAVE_MIN
				mem32[out + hw.SiliconProfile.wave_min] = t0:32
				t0 = vc_v3d.WAVE_MAX
				mem32[out + hw.SiliconProfile.wave_max] = t0:32
				movi @t0, vc_v3d.LDS_BYTES
				mem32[out + hw.SiliconProfile.lds_bytes] = t0:32
				movi @t0, vc_v3d.TILE_MEM_BYTES
				mem32[out + hw.SiliconProfile.tile_mem_bytes] = t0:32
				t0 = vc_v3d.MAX_WG_SIZE
				mem32[out + hw.SiliconProfile.max_wg_size] = t0:32
				t0 = vc_v3d.TEX_DESC_BYTES
				mem32[out + hw.SiliconProfile.tex_desc_bytes] = t0:32
				t0 = vc_v3d.BUF_DESC_BYTES
				mem32[out + hw.SiliconProfile.buf_desc_bytes] = t0:32
				t0 = vc_v3d.SAMP_DESC_BYTES
				mem32[out + hw.SiliconProfile.samp_desc_bytes] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = vc_v3d.VA_BITS
				mem32[out + hw.SiliconProfile.va_bits] = t0:32
				t0 = vc_v3d.PITCH_ALIGN
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				t0 = vc_v3d.UBO_ALIGN
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				t0 = vc_v3d.SSBO_ALIGN
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 20
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				movi @t0, vc_v3d.SIL_EXEC
				mem64[out + hw.SiliconProfile.exec_caps] = t0
				movi @t0, vc_v3d.SIL_GFX
				mem64[out + hw.SiliconProfile.gfx_caps] = t0
				movi @t0, vc_v3d.SIL_TEX
				mem64[out + hw.SiliconProfile.tex_caps] = t0
				movi @t0, vc_v3d.SIL_SYNC
				mem64[out + hw.SiliconProfile.sync_caps] = t0
				// WIRED_* intentionally 0 (scaffold — not yet wired)
			elseif kind:32 >=u bt.BackendKind.CUSTOM then
				// Conservative generic fallback for custom drivers without silicon_profile
				t0 = bt.EXEC_NATIVE
				mem32[out + hw.SiliconProfile.exec_mode] = t0:32
				t0 = 48
				mem32[out + hw.SiliconProfile.tex_table_stride] = t0:32
				t0 = 16
				mem32[out + hw.SiliconProfile.pitch_align] = t0:32
				mem32[out + hw.SiliconProfile.ubo_align] = t0:32
				mem32[out + hw.SiliconProfile.ssbo_align] = t0:32
				mem32[out + hw.SiliconProfile.max_samplers] = t0:32
				mem32[out + hw.SiliconProfile.max_vertex_attribs] = t0:32
				t0 = bt.MIP_LAYOUT_LINEAR
				mem32[out + hw.SiliconProfile.mip_layout] = t0:32
				t0 = 4
				mem32[out + hw.SiliconProfile.max_color_attachments] = t0:32
				t0 = 20
				mem32[out + hw.SiliconProfile.max_bindings] = t0:32
				t0 = 1
				mem32[out + hw.SiliconProfile.color_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.depth_sample_counts] = t0:32
				mem32[out + hw.SiliconProfile.max_viewports] = t0:32
			else
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

// fill_profile_caps(caps: arg0, out: arg1) -> Status.OK / -err
fill_profile_caps:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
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
			a2 := a1
			a0:32 = mem32[a0 + bt.Caps.kind]
			a1 = 0
			invoke fill_profile_kind
			.done:
		end
		ret
	end

// fill_profile_device(dev: arg0, out: arg1) -> Status.OK / -err
// Prefers live DriverOps.silicon_profile(dev, out); falls back to fill_profile_kind(dev.kind).
fill_profile_device:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, out @ abi.s1, fn_p @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			out := a1
			fn_p = mem64[dev + bt.Device.ops]
			if fn_p ~= 0 then
				fn_p = mem64[fn_p + bt.DriverOps.silicon_profile]
				if fn_p ~= 0 then
					a0 := dev
					a1 := out
					invoke_ind @fn_p // advise:contract cb_silicon_profile
					goto .done
				end
			end
			a0:32 = mem32[dev + bt.Device.kind]
			a1 = 0
			a2 := out
			invoke fill_profile_kind
			.done:
		end
		ret
	end

// fill_silicon_ops(dev: arg0, out: arg1) -> Status.OK / -err
// Zeroes out, then invokes DriverOps.silicon_ops(dev, out) if populated.
fill_silicon_ops:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let dev @ abi.s0, out @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			out := a1
			t0 = 0
			t1 = 0
			while t0 <u hw.SiliconOps.SIZE do
				mem64[out + t0] = t1
				t0 += 8
			end
			t0 = mem64[dev + bt.Device.ops]
			if t0 ~= 0 then
				t0 = mem64[t0 + bt.DriverOps.silicon_ops]
				if t0 ~= 0 then
					a0 := dev
					a1 := out
					invoke_ind @t0 // advise:contract cb_silicon_ops
					goto .done
				end
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

probe_amd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, align 16
			a2 := a1
			t0 = 10
			if a0 ~= 0 then
				a1 = mem64[a0 + bt.Device.state]
				if a1 ~= 0 then
					a1:32 = mem32[a1 + bt.ResTable.isa_id]
					if a1:32 ~= 0 then
						t0:32 = a1:32
					end
				end
			end
			a0 = bt.BackendKind.AMD
			a1:32 = t0:32
			invoke fill_profile_kind
		end
		ret
	end

probe_cpu:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.CPU
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end

probe_sim:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.SIM
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end

probe_intel:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.INTEL
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end

probe_nvidia:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.NVIDIA
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end

probe_adreno:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.ADRENO
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end

probe_metal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.METAL
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end

probe_mali:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.MALI
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end

probe_videocore:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a0 = bt.BackendKind.VIDEOCORE
			a1 = 0
			invoke fill_profile_kind
		end
		ret
	end
end
