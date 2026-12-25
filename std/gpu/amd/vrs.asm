// std/gpu/amd/vrs.asm — Layer 1: Freestanding AMD RDNA 2 (GFX10.3) Advanced VRS Emitters (6-ABI Portable)
// Dependencies: Layer 0 (pm4_regs.asm, gfx10_3d_regs.asm) + pm4.asm (AmdPm4Stream struct only).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import, pin-safe across all 6 ABIs.
// Provides:
//   - Hardware VRS combiner packing & PM4 emission (`PA_CL_VRS_CNTL`, `DB_VRS_OVERRIDE_CNTL`)
//   - Per-primitive / per-vertex VRS (`PA_CL_VS_OUT_CNTL`, `SPI_SHADER_POS_FORMAT`, `VGT_PRIMITIVEID_EN`, `pack_vtx_vrs_rate`)
//   - Attachment / image-based HTILE VRS (`pack_htile_vrs`, `htile_vrs_bytes`, `emit_htile_vrs_enable`)
// All PM4 emitters validate stream capacity atomically before writing (never leave partial packets).

module_version 1, 0, 0

import "pm4_regs.asm" as apm4r
import "gfx10_3d_regs.asm" as ag3d
import "pm4.asm" as apm4

// ============================================================================
// GFX10.3 VRS Register Offsets & Constants
// ============================================================================

DB_HTILE_DATA_BASE = 0x28014
DB_HTILE_DATA_BASE_HI = 0x28018
DB_VRS_OVERRIDE_CNTL = 0x28064
DB_PRELOAD_CONTROL = 0x28ab4
DB_HTILE_SURFACE = 0x28abc

// Combiner modes (PA_CL_VRS_CNTL & DB_VRS_OVERRIDE_CNTL[3:0])
enum Combiner
	PASSTHRU = 0
	OVERRIDE = 1
	MIN = 2
	MAX = 3
	SATURATE = 4
end

// Per-axis shading rate encodings (0 = 1 pixel, 1 = 2 pixels)
RATE_1 = 0
RATE_2 = 1

// DB_VRS_OVERRIDE_CNTL bit shifts
DB_VRS_OVERRIDE_COMB_SHIFT = 0
DB_VRS_OVERRIDE_RATE_X_SHIFT = 4
DB_VRS_OVERRIDE_RATE_Y_SHIFT = 6

// DB_HTILE_SURFACE.VRS_HTILE_ENCODING values (bits [20:19])
HTILE_ENCODING_NONE = 0
HTILE_ENCODING_1BIT = 1
HTILE_ENCODING_2BIT = 2

// HTILE 32-bit word VRS bit layout (2-bit encoding: X in [7:6], Y in [11:10])
HTILE_VRS_X_SHIFT = 6
HTILE_VRS_Y_SHIFT = 10
HTILE_VRS_MASK = 0x0cc0

// Default HTILE base word for VRS + Z=1.0 (ZMASK=0xf expanded, VRS bits cleared)
HTILE_VRS_BASE_Z1 = 0xfffff33f

// Per-vertex / per-primitive VRS rate bit layout in VS `exp pos1.y` (X in [3:2], Y in [5:4])
VTX_VRS_RATE_X_SHIFT = 2
VTX_VRS_RATE_Y_SHIFT = 4

// PA_CL_VS_OUT_CNTL flags enabling per-vertex VRS rate via `exp pos1`
VS_OUT_VRS_FLAGS = ag3d.PA_CL_VS_OUT_CNTL_USE_VTX_VRS_RATE_MASK | ag3d.PA_CL_VS_OUT_CNTL_VS_OUT_MISC_VEC_ENA_MASK | ag3d.PA_CL_VS_OUT_CNTL_VS_OUT_MISC_SIDE_BUS_ENA_MASK

// SPI_SHADER_POS_FORMAT presets
POS_FORMAT_POS0_ONLY = ag3d.SPI_SHADER_4COMP
POS_FORMAT_POS0_POS1 = ag3d.SPI_SHADER_4COMP | (ag3d.SPI_SHADER_4COMP << ag3d.SPI_SHADER_POS_FORMAT_POS1_EXPORT_FORMAT_SHIFT)

// ============================================================================
// Machine-Checkable 6-ABI Pin-Safe Contracts
// ============================================================================

// hydro: function pack_vrs_cntl(vertex_mode: u32, prim_mode: u32, htile_mode: u32, sample_mode: u32): u32
contract pack_vrs_cntl
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack_vrs_override(comb_mode: u32, rate_x: u32, rate_y: u32): u32
contract pack_vrs_override
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack_vtx_vrs_rate(rate_x: u32, rate_y: u32): u32
contract pack_vtx_vrs_rate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack_htile_vrs(base_htile_word: u32, rate_x: u32, rate_y: u32): u32
contract pack_htile_vrs
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function htile_vrs_bytes(width: u32, height: u32): u64
contract htile_vrs_bytes
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_vrs_cntl(stream: *apm4.AmdPm4Stream, vrs_cntl: u32): i64
contract emit_vrs_cntl
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_vrs_override(stream: *apm4.AmdPm4Stream, comb_mode: u32, rate_x: u32, rate_y: u32): i64
contract emit_vrs_override
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_vrs_per_prim_enable(stream: *apm4.AmdPm4Stream, vs_out_cntl_extra: u32, enable_prim_id: u32): i64
contract emit_vrs_per_prim_enable
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_vrs_per_prim_disable(stream: *apm4.AmdPm4Stream): i64
contract emit_vrs_per_prim_disable
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_htile_vrs_enable(stream: *apm4.AmdPm4Stream, htile_gpu_va: u64, htile_surface_extra: u32, z_info_base: u32): i64
contract emit_htile_vrs_enable
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// pack_vrs_cntl(arg0=vertex_mode, arg1=prim_mode, arg2=htile_mode, arg3=sample_mode) -> ret0=PA_CL_VRS_CNTL u32
pack_vrs_cntl:
	do
		let vm @ abi.arg0, pm @ abi.arg1, hm @ abi.arg2, sm @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0:32 = vm:32
		t0:32 &= 7
		t1:32 = pm:32
		t1:32 &= 7
		t1:32 <<= ag3d.PA_CL_VRS_CNTL_PRIMITIVE_RATE_COMBINER_MODE_SHIFT
		t0:32 |= t1:32
		t1:32 = hm:32
		t1:32 &= 7
		t1:32 <<= ag3d.PA_CL_VRS_CNTL_HTILE_RATE_COMBINER_MODE_SHIFT
		t0:32 |= t1:32
		t1:32 = sm:32
		t1:32 &= 7
		t1:32 <<= ag3d.PA_CL_VRS_CNTL_SAMPLE_ITER_COMBINER_MODE_SHIFT
		t0:32 |= t1:32
		res:32 := t0:32
		ret
	end

// pack_vrs_override(arg0=comb_mode, arg1=rate_x, arg2=rate_y) -> ret0=DB_VRS_OVERRIDE_CNTL u32
pack_vrs_override:
	do
		let cm @ abi.arg0, rx @ abi.arg1, ry @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0:32 = cm:32
		t0:32 &= 15
		t1:32 = rx:32
		t1:32 &= 3
		t1:32 <<= DB_VRS_OVERRIDE_RATE_X_SHIFT
		t0:32 |= t1:32
		t1:32 = ry:32
		t1:32 &= 3
		t1:32 <<= DB_VRS_OVERRIDE_RATE_Y_SHIFT
		t0:32 |= t1:32
		res:32 := t0:32
		ret
	end

// pack_vtx_vrs_rate(arg0=rate_x, arg1=rate_y) -> ret0=packed VRS rate word for VS `exp pos1`
pack_vtx_vrs_rate:
	do
		let rx @ abi.arg0, ry @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0:32 = rx:32
		t0:32 &= 3
		t0:32 <<= VTX_VRS_RATE_X_SHIFT
		t1:32 = ry:32
		t1:32 &= 3
		t1:32 <<= VTX_VRS_RATE_Y_SHIFT
		t0:32 |= t1:32
		res:32 := t0:32
		ret
	end

// pack_htile_vrs(arg0=base_htile_word, arg1=rate_x, arg2=rate_y) -> ret0=HTILE word with 2-bit X/Y VRS rate
pack_htile_vrs:
	do
		let base_w @ abi.arg0, rx @ abi.arg1, ry @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		movi @t1:32, ~HTILE_VRS_MASK
		t0:32 = base_w:32
		t0:32 &= t1:32
		t1:32 = rx:32
		t1:32 &= 3
		t1:32 <<= HTILE_VRS_X_SHIFT
		t0:32 |= t1:32
		t1:32 = ry:32
		t1:32 &= 3
		t1:32 <<= HTILE_VRS_Y_SHIFT
		t0:32 |= t1:32
		res:32 := t0:32
		ret
	end

// htile_vrs_bytes(arg0=width, arg1=height) -> ret0=HTILE buffer bytes (64 KiB aligned, 0 on invalid dims)
htile_vrs_bytes:
	do
		let w @ abi.arg0, h @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if w:32 == 0 then
			res = 0
			ret
		end
		if h:32 == 0 then
			res = 0
			ret
		end
		movi @t0:32, 16384
		if w:32 >u t0:32 then
			res = 0
			ret
		end
		if h:32 >u t0:32 then
			res = 0
			ret
		end
		t0:32 = w:32
		t0:32 += 7
		t0:32 >>= 3
		t0:32 += 15
		movi @t1:32, ~15
		t0:32 &= t1:32
		t1:32 = h:32
		t1:32 += 7
		t1:32 >>= 3
		t0 *= t1
		t0 <<= 2
		movi @t1, 65535
		t0 += t1
		movi @t1, ~65535
		t0 &= t1
		res := t0
		ret
	end

// emit_vrs_cntl(arg0=AmdPm4Stream*, arg1=vrs_cntl) -> ret0=1/0 (3 dwords, atomic)
emit_vrs_cntl:
	do
		let st @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.cap]
		t0 += 3
		if t0 >u t1 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.base]
		t0 <<= 2
		t1 += t0
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 0] = t0:32
		movi @t0:32, (ag3d.PA_CL_VRS_CNTL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 4] = t0:32
		mem32[t1 + 8] = val:32
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t0 += 3
		mem64[st + apm4.AmdPm4Stream.dwords] = t0
		res = 1
		ret
	end

// emit_vrs_override(arg0=AmdPm4Stream*, arg1=comb_mode, arg2=rate_x, arg3=rate_y) -> ret0=1/0 (3 dwords, atomic)
emit_vrs_override:
	do
		let st @ abi.arg0, cm @ abi.arg1, rx @ abi.arg2, ry @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.cap]
		t0 += 3
		if t0 >u t1 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.base]
		t0 <<= 2
		t1 += t0
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 0] = t0:32
		movi @t0:32, (DB_VRS_OVERRIDE_CNTL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 4] = t0:32
		// Pack DB_VRS_OVERRIDE_CNTL = (cm & 15) | ((rx & 3) << 4) | ((ry & 3) << 6)
		cm:32 &= 15
		t0:32 = rx:32
		t0:32 &= 3
		t0:32 <<= DB_VRS_OVERRIDE_RATE_X_SHIFT
		cm:32 |= t0:32
		t0:32 = ry:32
		t0:32 &= 3
		t0:32 <<= DB_VRS_OVERRIDE_RATE_Y_SHIFT
		cm:32 |= t0:32
		mem32[t1 + 8] = cm:32
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t0 += 3
		mem64[st + apm4.AmdPm4Stream.dwords] = t0
		res = 1
		ret
	end

// emit_vrs_per_prim_enable(arg0=AmdPm4Stream*, arg1=vs_out_cntl_extra, arg2=enable_prim_id) -> ret0=1/0 (9 dwords, atomic)
// Emits:
//   1. PA_CL_VS_OUT_CNTL     = vs_out_cntl_extra | USE_VTX_VRS_RATE | VS_OUT_MISC_VEC_ENA | VS_OUT_MISC_SIDE_BUS_ENA
//   2. SPI_SHADER_POS_FORMAT = POS0_4COMP | POS1_4COMP
//   3. VGT_PRIMITIVEID_EN    = enable_prim_id & 1
emit_vrs_per_prim_enable:
	do
		let st @ abi.arg0, extra @ abi.arg1, prim_id @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.cap]
		t0 += 9
		if t0 >u t1 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.base]
		t0 <<= 2
		t1 += t0
		// 1. PA_CL_VS_OUT_CNTL
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 0] = t0:32
		movi @t0:32, (ag3d.PA_CL_VS_OUT_CNTL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 4] = t0:32
		movi @t0:32, VS_OUT_VRS_FLAGS
		t0:32 |= extra:32
		mem32[t1 + 8] = t0:32
		// 2. SPI_SHADER_POS_FORMAT
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 12] = t0:32
		movi @t0:32, (ag3d.SPI_SHADER_POS_FORMAT - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 16] = t0:32
		movi @t0:32, POS_FORMAT_POS0_POS1
		mem32[t1 + 20] = t0:32
		// 3. VGT_PRIMITIVEID_EN
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 24] = t0:32
		movi @t0:32, (ag3d.VGT_PRIMITIVEID_EN - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 28] = t0:32
		t0:32 = prim_id:32
		t0:32 &= 1
		mem32[t1 + 32] = t0:32
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t0 += 9
		mem64[st + apm4.AmdPm4Stream.dwords] = t0
		res = 1
		ret
	end

// emit_vrs_per_prim_disable(arg0=AmdPm4Stream*) -> ret0=1/0 (9 dwords, atomic)
// Resets PA_CL_VS_OUT_CNTL=0, SPI_SHADER_POS_FORMAT=POS0_4COMP, VGT_PRIMITIVEID_EN=0.
emit_vrs_per_prim_disable:
	do
		let st @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.cap]
		t0 += 9
		if t0 >u t1 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 = mem64[st + apm4.AmdPm4Stream.base]
		t0 <<= 2
		t1 += t0
		// 1. PA_CL_VS_OUT_CNTL = 0
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 0] = t0:32
		movi @t0:32, (ag3d.PA_CL_VS_OUT_CNTL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 4] = t0:32
		t0:32 = 0
		mem32[t1 + 8] = t0:32
		// 2. SPI_SHADER_POS_FORMAT = POS0_4COMP
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 12] = t0:32
		movi @t0:32, (ag3d.SPI_SHADER_POS_FORMAT - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 16] = t0:32
		movi @t0:32, POS_FORMAT_POS0_ONLY
		mem32[t1 + 20] = t0:32
		// 3. VGT_PRIMITIVEID_EN = 0
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[t1 + 24] = t0:32
		movi @t0:32, (ag3d.VGT_PRIMITIVEID_EN - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[t1 + 28] = t0:32
		t0:32 = 0
		mem32[t1 + 32] = t0:32
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t0 += 9
		mem64[st + apm4.AmdPm4Stream.dwords] = t0
		res = 1
		ret
	end

// emit_htile_vrs_enable(arg0=AmdPm4Stream*, arg1=htile_gpu_va, arg2=htile_surface_extra, arg3=z_info_base) -> ret0=1/0 (15 dwords, atomic)
// Emits:
//   1. DB_HTILE_DATA_BASE    = htile_gpu_va >> 8
//   2. DB_HTILE_DATA_BASE_HI = (htile_gpu_va >> 40) & 0xff
//   3. DB_HTILE_SURFACE      = htile_surface_extra | (VRS_HTILE_ENCODING_2BIT << 19)
//   4. DB_PRELOAD_CONTROL    = 0
//   5. DB_Z_INFO             = z_info_base | TILE_SURFACE_ENABLE
emit_htile_vrs_enable:
	frame save abi.s0, abi.s1 align 16
		do
			let st @ abi.arg0, h_va @ abi.arg1, surf_extra @ abi.arg2, z_info @ abi.arg3
			let p @ abi.s0, hdr @ abi.s1
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				goto .done
			end
			if h_va == 0 then
				res = 0
				goto .done
			end
			t0 = h_va
			t0 &= 255
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			t0 = mem64[st + apm4.AmdPm4Stream.dwords]
			t1 = mem64[st + apm4.AmdPm4Stream.cap]
			t0 += 15
			if t0 >u t1 then
				res = 0
				goto .done
			end
			t0 = mem64[st + apm4.AmdPm4Stream.dwords]
			p = mem64[st + apm4.AmdPm4Stream.base]
			t0 <<= 2
			p += t0
			movi @hdr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
			// 1. DB_HTILE_DATA_BASE = htile_gpu_va >> 8
			mem32[p + 0] = hdr:32
			movi @t0:32, (DB_HTILE_DATA_BASE - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[p + 4] = t0:32
			t0 = h_va
			t0 >>= 8
			mem32[p + 8] = t0:32
			// 2. DB_HTILE_DATA_BASE_HI = (htile_gpu_va >> 40) & 0xff
			mem32[p + 12] = hdr:32
			movi @t0:32, (DB_HTILE_DATA_BASE_HI - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[p + 16] = t0:32
			t0 = h_va
			t0 >>= 40
			t0:32 &= 0xff
			mem32[p + 20] = t0:32
			// 3. DB_HTILE_SURFACE = (surf_extra & ~VRS_HTILE_ENCODING_MASK) | (2 << 19)
			mem32[p + 24] = hdr:32
			movi @t0:32, (DB_HTILE_SURFACE - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[p + 28] = t0:32
			movi @t1:32, ~ag3d.DB_HTILE_SURFACE_VRS_HTILE_ENCODING_MASK
			t0:32 = surf_extra:32
			t0:32 &= t1:32
			movi @t1:32, HTILE_ENCODING_2BIT << ag3d.DB_HTILE_SURFACE_VRS_HTILE_ENCODING_SHIFT
			t0:32 |= t1:32
			mem32[p + 32] = t0:32
			// 4. DB_PRELOAD_CONTROL = 0
			mem32[p + 36] = hdr:32
			movi @t0:32, (DB_PRELOAD_CONTROL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[p + 40] = t0:32
			t0:32 = 0
			mem32[p + 44] = t0:32
			// 5. DB_Z_INFO = z_info_base | TILE_SURFACE_ENABLE
			mem32[p + 48] = hdr:32
			movi @t0:32, (ag3d.DB_Z_INFO - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[p + 52] = t0:32
			movi @t0:32, ag3d.DB_Z_INFO_TILE_SURFACE_ENABLE_MASK
			t0:32 |= z_info:32
			mem32[p + 56] = t0:32
			t0 = mem64[st + apm4.AmdPm4Stream.dwords]
			t0 += 15
			mem64[st + apm4.AmdPm4Stream.dwords] = t0
			res = 1
			.done:
		end
	end
	do
		ret
	end
end
