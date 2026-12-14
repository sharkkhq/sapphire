// std/gpu/nvidia/gfx.asm — Layer 1: NVIDIA SPH v3/v4, TIC/TSC Texture Descriptors & 3D State Emitters
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/nvidia/regs.asm), Layer 1 (std/gpu/nvidia/cmd.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Verified against open-gpu-doc cla097sph.h / clc797sph.h / clc597tex.h / clc797.h.

module_version 1, 0, 0

import "../types.asm" as gt
import "./regs.asm" as nvr
import "./cmd.asm" as nvcmd

// ============================================================================
// SPH Flags & 3D Color Target Descriptor
// ============================================================================

SPH_FLAG_MRT_ENABLE   = 1 << 0
SPH_FLAG_KILLS_PIXELS = 1 << 1
SPH_FLAG_GLOBAL_STORE = 1 << 2
SPH_FLAG_OMAP_DEPTH   = 1 << 3
TIC_DW0_RGBA8 = nvr.TIC_FMT_RGBA8 | (nvr.TIC_DATA_UNORM << 7) | (nvr.TIC_DATA_UNORM << 10) | (nvr.TIC_DATA_UNORM << 13) | (nvr.TIC_DATA_UNORM << 16) | (nvr.TicSource.R << 19) | (nvr.TicSource.G << 22) | (nvr.TicSource.B << 25) | (nvr.TicSource.A << 28)
TIC_V1_DW0_RGBA8 = nvr.TIC_V1_FMT_RGBA8 | (nvr.TIC_DATA_UNORM << 6) | (nvr.TIC_DATA_UNORM << 9) | (nvr.TIC_DATA_UNORM << 12) | (nvr.TIC_DATA_UNORM << 15) | (nvr.TicSource.R << 18) | (nvr.TicSource.G << 21) | (nvr.TicSource.B << 24) | (nvr.TicSource.A << 27)

struct ColorTargetDesc
	va:      u64 // +0
	width:   u32 // +8
	height:  u32 // +12
	format:  u32 // +16 CT_FMT_*
	memory:  u32 // +20 CT_MEM_LAYOUT_PITCH or blocklinear params
	slot:    u32 // +24 0..7
	_pad0:   u32 // +28
end
assert ColorTargetDesc.SIZE == 32

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function pack_sph_vtg(out_sph: *u8, sph_ver: u32, stage: u32, omap_sys_ab: u32, local_bytes: u32): i64
contract pack_sph_vtg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack_sph_ps(out_sph: *u8, sph_ver: u32, omap_targets: u32, flags: u32, local_bytes: u32): i64
contract pack_sph_ps
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack_tic_2d_pitch(out_tic32: *u8, va: u64, width: u32, height: u32, pitch_bytes: u32): i64
contract pack_tic_2d_pitch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack_tic_2d_pitch_kepler(out_tic32: *u8, va: u64, width: u32, height: u32, pitch_bytes: u32): i64
contract pack_tic_2d_pitch_kepler
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack_tsc_2d(out_tsc32: *u8, linear: u32, clamp_edge: u32): i64
contract pack_tsc_2d
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_color_target(stream: *u8, desc: *const ColorTargetDesc): i64
contract emit_color_target
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_bind_shader(stream: *u8, slot: u32, stage_type: u32, reg_count: u32, prog_va: u64): i64
contract emit_bind_shader
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_bind_shader_prevolta(stream: *u8, slot: u32, stage_type: u32, reg_count: u32, prog_va: u64): i64
contract emit_bind_shader_prevolta
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_draw_arrays(stream: *u8, topology: u32, first: u32, count: u32): i64
contract emit_draw_arrays
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit gfx.text`)
// ============================================================================

region text, align=16

// pack_sph_vtg(out_sph, sph_ver (3=80B, 4=128B), stage (1..4), omap_sys_ab, local_bytes) -> i64
pack_sph_vtg:
	do
		let out @ abi.arg0, ver @ abi.arg1, stg @ abi.arg2
		let omap_ab @ abi.arg3, lbytes @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if out == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if ver == 3 then
			ta = 0
			tb = 0
			while ta <u nvr.SPH_V3_SIZE do
				mem64[out + ta] = tb
				ta = ta + 8
			end
		elseif ver == 4 then
			ta = 0
			tb = 0
			while ta <u nvr.SPH_V4_SIZE do
				mem64[out + ta] = tb
				ta = ta + 8
			end
		else
			rv = gt.GPU_ERR_INVALID
			ret
		end
		// DW0: SPH_TYPE(1=VTG)[4:0] | VERSION[9:5] | SHADER_TYPE[13:10] | SASS_VERSION(1)[20:17]
		ta = nvr.SPH_TYPE_VTG
		tb := ver
		tb = tb << 5
		ta = ta | tb
		tb := stg
		tb = tb & 0xf
		tb = tb << 10
		ta = ta | tb
		movi @tb, 1 << 17
		ta = ta | tb
		mem32[out] = ta
		// DW1: SHADER_LOCAL_MEMORY_LOW_SIZE[23:0] (rounded up to 16B)
		ta := lbytes
		if ta ~= 0 then
			ta = ta + 15
			ta = ta & 0xfffff0
		end
		mem32[out + 4] = ta
		// DW12 (bits 431:400, byte +48): OMAP_SYSTEM_VALUES_A/B (e.g., Pos.XYZW = bits 28..31 = 0xf0000000)
		mem32[out + 48] = omap_ab
		rv = 0
		ret
	end

// pack_sph_ps(out_sph, sph_ver (3=80B, 4=128B), omap_targets, flags, local_bytes) -> i64
pack_sph_ps:
	do
		let out @ abi.arg0, ver @ abi.arg1, omap_t @ abi.arg2
		let flg @ abi.arg3, lbytes @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if out == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if ver == 3 then
			ta = 0
			tb = 0
			while ta <u nvr.SPH_V3_SIZE do
				mem64[out + ta] = tb
				ta = ta + 8
			end
		elseif ver == 4 then
			ta = 0
			tb = 0
			while ta <u nvr.SPH_V4_SIZE do
				mem64[out + ta] = tb
				ta = ta + 8
			end
		else
			rv = gt.GPU_ERR_INVALID
			ret
		end
		// DW0: SPH_TYPE(2=PS)[4:0] | VERSION[9:5] | SHADER_TYPE(5=PIXEL)[13:10]
		//      | MRT_ENABLE[14] | KILLS_PIXELS[15] | DOES_GLOBAL_STORE[16] | SASS_VERSION(1)[20:17]
		ta = nvr.SPH_TYPE_PS | (nvr.SphStage.PIXEL << 10)
		tb := ver
		tb = tb << 5
		ta = ta | tb
		movi @tb, 1 << 17
		ta = ta | tb
		tb := flg
		tb = tb & SPH_FLAG_MRT_ENABLE
		if tb ~= 0 then
			ta = ta | (1 << 14)
		end
		tb := flg
		tb = tb & SPH_FLAG_KILLS_PIXELS
		if tb ~= 0 then
			ta = ta | (1 << 15)
		end
		tb := flg
		tb = tb & SPH_FLAG_GLOBAL_STORE
		if tb ~= 0 then
			ta = ta | (1 << 16)
		end
		mem32[out] = ta
		// DW1: SHADER_LOCAL_MEMORY_LOW_SIZE[23:0]
		ta := lbytes
		if ta ~= 0 then
			ta = ta + 15
			ta = ta & 0xfffff0
		end
		mem32[out + 4] = ta
		// DW18 (bits 607:576, byte +72): OMAP_TARGETS (8 RTs x 4 RGBA bits)
		mem32[out + 72] = omap_t
		// DW19 (bits 639:608, byte +76): OMAP_DEPTH[1]
		tb := flg
		tb = tb & SPH_FLAG_OMAP_DEPTH
		if tb ~= 0 then
			ta = 1 << 1
			mem32[out + 76] = ta
		end
		rv = 0
		ret
	end

// pack_tic_2d_pitch(out_tic32, va, width, height, pitch_bytes) -> i64
// Packs 32-byte NVC597_TEXHEAD_PITCH RGBA8_UNORM 2D texture descriptor (open-gpu-doc clc597tex.h).
pack_tic_2d_pitch:
	do
		let out @ abi.arg0, va @ abi.arg1, w @ abi.arg2
		let h @ abi.arg3, pitch @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if out == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if w == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if h == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		// Zero 32 bytes
		ta = 0
		mem64[out] = ta
		mem64[out + 8] = ta
		mem64[out + 16] = ta
		mem64[out + 24] = ta
		// DW0: COMPONENTS(0x2a)[6:0] | R/G/B/A_DATA_TYPE(UNORM=2)[18:7] | X/Y/Z/W_SRC(R,G,B,A)[30:19]
		movi @ta, TIC_DW0_RGBA8
		mem32[out] = ta
		// DW1: ADDRESS_BITS31TO5 (pitch alignment 32B)
		ta := va
		movi @tb, 0xffffffe0
		ta = ta & tb
		mem32[out + 4] = ta
		// DW2: ADDRESS_BITS48TO32[16:0] | HEADER_VERSION(1=PITCH)[23:21]
		ta := va
		ta = ta >> 32
		movi @tb, 0x1ffff
		ta = ta & tb
		movi @tb, nvr.TIC_HDR_VER_PITCH << 21
		ta = ta | tb
		mem32[out + 8] = ta
		// DW3: PITCH_BITS20TO5[15:0] (pitch >> 5)
		ta := pitch
		ta = ta >> 5
		ta = ta & 0xffff
		mem32[out + 12] = ta
		// DW4: WIDTH_MINUS_ONE[16:0] | TEXTURE_TYPE(7=2D_NO_MIPMAP)[26:23]
		ta := w
		ta = ta - 1
		movi @tb, 0x1ffff
		ta = ta & tb
		movi @tb, nvr.TIC_TYPE_2D_PITCH << 23
		ta = ta | tb
		mem32[out + 16] = ta
		// DW5: HEIGHT_MINUS_ONE[15:0] | NORMALIZED_COORDS[31] = 1
		ta := h
		ta = ta - 1
		ta = ta & 0xffff
		movi @tb, 0x80000000
		ta = ta | tb
		mem32[out + 20] = ta
		rv = 0
		ret
	end

// pack_tic_2d_pitch_kepler(out_tic32, va, width, height, pitch_bytes) -> i64
// Packs 32-byte Kepler TIC v1 (NVA097_TEXHEADV2) RGBA8_UNORM 2D pitch descriptor (open-gpu-doc cla097tex.h).
pack_tic_2d_pitch_kepler:
	do
		let out @ abi.arg0, va @ abi.arg1, w @ abi.arg2
		let h @ abi.arg3, pitch @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if out == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if w == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if h == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		ta = 0
		mem64[out] = ta
		mem64[out + 8] = ta
		mem64[out + 16] = ta
		mem64[out + 24] = ta
		// DW0: COMPONENT_SIZES(A8B8G8R8=0x08)[5:0] | R/G/B/A_DATA_TYPE[17:6] | X/Y/Z/W_SRC[29:18]
		movi @ta, TIC_V1_DW0_RGBA8
		mem32[out] = ta
		// DW1: OFFSET_LOWER[31:0] (full byte VA)
		mem32[out + 4] = va
		// DW2: OFFSET_UPPER[7:0] | TEXTURE_TYPE(7=2D_NO_MIPMAP)[17:14] | MEMORY_LAYOUT(1=PITCH)[18] | NORMALIZED_COORDS[31]
		ta := va
		ta = ta >> 32
		ta = ta & 0xff
		movi @tb, (nvr.TIC_TYPE_2D_PITCH << 14) | nvr.TIC_V1_LAYOUT_PITCH | 0x80000000
		ta = ta | tb
		mem32[out + 8] = ta
		// DW3: PITCH[19:0] (unshifted byte pitch)
		ta := pitch
		movi @tb, 0xfffff
		ta = ta & tb
		mem32[out + 12] = ta
		// DW4: WIDTH[29:0] | USE_TEXTURE_HEADER_VERSION2[31] = 1
		ta := w
		movi @tb, 0x3fffffff
		ta = ta & tb
		movi @tb, 0x80000000
		ta = ta | tb
		mem32[out + 16] = ta
		// DW5: HEIGHT[15:0] | DEPTH(1)[27:16]
		ta := h
		ta = ta & 0xffff
		movi @tb, 1 << 16
		ta = ta | tb
		mem32[out + 20] = ta
		rv = 0
		ret
	end

// pack_tsc_2d(out_tsc32, linear, clamp_edge) -> i64
// Packs 32-byte NVC597_TEXSAMP0..7 sampler descriptor (open-gpu-doc clc597tex.h).
pack_tsc_2d:
	do
		let out @ abi.arg0, lin @ abi.arg1, clamp @ abi.arg2
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if out == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		ta = 0
		mem64[out] = ta
		mem64[out + 8] = ta
		mem64[out + 16] = ta
		mem64[out + 24] = ta
		// DW0: ADDRESS_U[2:0] | ADDRESS_V[5:3] | ADDRESS_P[8:6]
		if clamp ~= 0 then
			ta = nvr.TSC_ADDR_CLAMP_EDGE | (nvr.TSC_ADDR_CLAMP_EDGE << 3) | (nvr.TSC_ADDR_CLAMP_EDGE << 6)
		else
			ta = nvr.TSC_ADDR_WRAP
		end
		mem32[out] = ta
		// DW1: MAG_FILTER[2:0] | MIN_FILTER[5:4] | MIP_FILTER[7:6] | FLOAT_COORD_NORMALIZATION[25]
		if lin ~= 0 then
			ta = nvr.TSC_FILTER_LINEAR | (nvr.TSC_FILTER_LINEAR << 4) | (nvr.TSC_MIP_NONE << 6)
		else
			ta = nvr.TSC_FILTER_NEAREST | (nvr.TSC_FILTER_NEAREST << 4) | (nvr.TSC_MIP_NONE << 6)
		end
		mem32[out + 4] = ta
		rv = 0
		ret
	end

// emit_color_target(stream, desc: *ColorTargetDesc) -> i64
// Atomic 7-dword INC write on SUBCH_3D (0): SET_COLOR_TARGET_A..MEMORY for slot j.
emit_color_target:
	do
		let st @ abi.arg0, desc @ abi.arg1
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if st == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if desc == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		ta = mem32[desc + ColorTargetDesc.slot]
		if ta >=u 8 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		ta = mem32[st + nvcmd.PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + nvcmd.PushStream.pos_dw]
		ta = ta + 7
		tb = mem32[st + nvcmd.PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + nvcmd.PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		tb = mem32[st + nvcmd.PushStream.pos_dw]
		tb = tb + 7
		mem32[st + nvcmd.PushStream.pos_dw] = tb
		tb = tb - 7
		tb = tb << 2
		rv = mem64[st + nvcmd.PushStream.base]
		rv = rv + tb
		// method = 0x0800 + slot * 0x40 -> dword offset = (0x0800 >> 2) + (slot << 4)
		ta = mem32[desc + ColorTargetDesc.slot]
		ta = ta << 4
		movi @tb, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (6 << nvr.PB_COUNT_SHIFT) | (nvr.Subchannel.GRAPHICS << nvr.PB_SUBCH_SHIFT) | (nvr.MTH_3D_CT_BASE >> 2)
		ta = ta | tb
		mem32[rv] = ta
		ta = mem64[desc + ColorTargetDesc.va]
		tb := ta
		tb = tb >> 32
		tb = tb & 0xff
		mem32[rv + 4] = tb
		mem32[rv + 8] = ta
		ta = mem32[desc + ColorTargetDesc.width]
		mem32[rv + 12] = ta
		ta = mem32[desc + ColorTargetDesc.height]
		mem32[rv + 16] = ta
		ta = mem32[desc + ColorTargetDesc.format]
		mem32[rv + 20] = ta
		ta = mem32[desc + ColorTargetDesc.memory]
		mem32[rv + 24] = ta
		rv = 0
		ret
	end

// emit_bind_shader(stream, slot (1=VS, 5=PS), stage_type (1=VS, 5=PS), reg_count, prog_va) -> i64
emit_bind_shader:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let st @ abi.s0, mbase @ abi.s1, regs @ abi.s2, pva @ abi.s3
			st := a0
			mbase := a1
			mbase = mbase << 6
			movi @ta, nvr.MTH_3D_PIPE_BASE
			mbase = mbase + ta
			regs := a3
			pva := a4
			// SET_PIPELINE_SHADER(slot) = ENABLE(1) | (stage_type << 4)
			ta := a2
			ta = ta & 0xf
			ta = ta << 4
			ta = ta | 1
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 := mbase
			a3 := ta
			invoke nvcmd.inc1
			if rv ~= 0 then
				goto .bs_ret
			end
			// SET_PIPELINE_REGISTER_COUNT(slot)
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 := mbase
			a2 = a2 + nvr.MTH_3D_PIPE_OFF_REG_COUNT
			a3 := regs
			a3 = a3 & 0x1ff
			invoke nvcmd.inc1
			if rv ~= 0 then
				goto .bs_ret
			end
			// SET_PIPELINE_PROGRAM_ADDRESS_A/B(slot) (40-bit VA: hi[7:0], lo[31:0])
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 := mbase
			a2 = a2 + nvr.MTH_3D_PIPE_OFF_PROG_ADDR_A
			a3 := pva
			a3 = a3 >> 32
			a3 = a3 & 0xff
			a4 := pva
			invoke nvcmd.inc2
			.bs_ret:
		end
		ret
	end

// emit_bind_shader_prevolta(stream, slot (1=VS, 5=PS), stage_type (1=VS, 5=PS), reg_count (<=255), prog_va (< 1 TiB)) -> i64
// Pre-Volta 3D (0xa097..0xc197): SET_PROGRAM_REGION_A/B (40-bit shared 3D arena) + SET_PIPELINE_SHADER + SET_PIPELINE_PROGRAM + REG_COUNT.
// Note: SET_PROGRAM_REGION_A/B is engine-wide across all 3D stages; VS & PS shaders must share the same 4 GiB upper VA prefix.
emit_bind_shader_prevolta:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let st @ abi.s0, mbase @ abi.s1, regs @ abi.s2, pva @ abi.s3
			if a3 >u 255 then
				rv = gt.GPU_ERR_INVALID
				goto .bsp_ret
			end
			ta := a4
			ta = ta >> 40
			if ta ~= 0 then
				rv = gt.GPU_ERR_INVALID
				goto .bsp_ret
			end
			st := a0
			mbase := a1
			mbase = mbase << 6
			movi @ta, nvr.MTH_3D_PIPE_BASE
			mbase = mbase + ta
			regs := a3
			pva := a4
			// SET_PIPELINE_SHADER(slot) = ENABLE(1) | (stage_type << 4)
			ta := a2
			ta = ta & 0xf
			ta = ta << 4
			ta = ta | 1
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 := mbase
			a3 := ta
			invoke nvcmd.inc1
			if rv ~= 0 then
				goto .bsp_ret
			end
			// SET_PROGRAM_REGION_A/B = ((prog_va >> 32) & 0xff, 0) — 40-bit VA per cla097.h..clc197.h
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 = nvr.MTH_3D_SET_PROGRAM_REGION_A
			a3 := pva
			a3 = a3 >> 32
			a3 = a3 & 0xff
			a4 = 0
			invoke nvcmd.inc2
			if rv ~= 0 then
				goto .bsp_ret
			end
			// SET_PIPELINE_PROGRAM(slot) = prog_va & 0xffffffff
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 := mbase
			a2 = a2 + nvr.MTH_3D_PIPE_OFF_PROG_OFF
			a3 := pva
			invoke nvcmd.inc1
			if rv ~= 0 then
				goto .bsp_ret
			end
			// SET_PIPELINE_REGISTER_COUNT(slot) — 8-bit [7:0] on pre-Volta 3D
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 := mbase
			a2 = a2 + nvr.MTH_3D_PIPE_OFF_REG_COUNT
			a3 := regs
			a3 = a3 & 0xff
			invoke nvcmd.inc1
			.bsp_ret:
		end
		ret
	end

// emit_draw_arrays(stream, topology, first, count) -> i64
emit_draw_arrays:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let st @ abi.s0, first @ abi.s1, cnt @ abi.s2
			st := a0
			first := a2
			cnt := a3
			// BEGIN(topology)
			a0 := st
			a3 := a1
			a1 = nvr.Subchannel.GRAPHICS
			a2 = nvr.MTH_3D_BEGIN
			invoke nvcmd.inc1
			if rv ~= 0 then
				goto .da_ret
			end
			// SET_VERTEX_ARRAY_START + DRAW_VERTEX_ARRAY
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 = nvr.MTH_3D_SET_VERTEX_ARRAY_START
			a3 := first
			a4 := cnt
			invoke nvcmd.inc2
			if rv ~= 0 then
				goto .da_ret
			end
			// END(0)
			a0 := st
			a1 = nvr.Subchannel.GRAPHICS
			a2 = nvr.MTH_3D_END
			a3 = 0
			invoke nvcmd.inc1
			.da_ret:
		end
		ret
	end
end
