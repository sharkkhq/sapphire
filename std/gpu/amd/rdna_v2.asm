// std/gpu/amd/rdna_v2.asm — Layer 1: Unbounded Bindless AMD RDNA 2/3 (ShaderIr2) Lowering Backend
// Dependencies: Layer 1 (std/gpu/shader_ir.asm). 0 bytes on import, 6-ABI pin-safe.

module_version 1, 0, 0

import "../shader_ir.asm" as shir

// ---- Target Generations ----
RDNA_GEN_2       = 10           // GFX10.3 / gfx1030 (RDNA 2)
RDNA_GEN_3       = 11           // GFX11   / gfx1100 (RDNA 3)

// ---- Hardware Register & Code Layout Constants (GFX10.3 / GFX11 Wave32) ----
RDNA_V0_BASE     = 4            // portable v0..v95 -> hardware v4..v99
RDNA_SCR0_LO     = 20           // v20..v23 when max_vreg < 16 (total 24 VGPRs)
RDNA_SCR0_HI     = 36           // v36..v39 when max_vreg < 32 (total 40 VGPRs)
RDNA_SCR0_64     = 68           // v68..v71 when max_vreg < 64 (total 72 VGPRs)
RDNA_SCR0_96     = 100          // v100..v103 when max_vreg < 96 (total 104 VGPRs)
RDNA_SCR0_128    = 132          // v132..v135 when max_vreg < 128 (total 136 VGPRs, Wave32 = 8 waves/SIMD)
RDNA_VGPRS_LO    = 24
RDNA_VGPRS_HI    = 40
RDNA_SGPR_UNIF0  = 8            // s8..s15 = u0..u7 (fixed 8-slot inline compute user-SGPR ABI)
RDNA_SGPR_WGID_X = 16           // s16..s18 = wg_id.x/y/z
RDNA_SGPR_CF0    = 20           // s20..s51 = 32-deep exec_lo save stack
RDNA_SGPR_WQM_TMP = 52          // s52 = FS WQM exec_lo save around side-effecting global stores/atomics
RDNA_SGPR_VCC_LO = 0x6a
RDNA_SGPR_EXEC_LO = 0x7e
RDNA_SRC_INV_2PI = 0xf8         // inline hardware f32 constant 1/(2*pi)
RDNA_SRC_LIT32   = 0xff
RDNA_SRC_INT0    = 0x80         // inline integer 0..64 -> 0x80..0xc0
RDNA_CODE_ALIGN_DW = 64         // 64 dwords = 256 bytes code alignment

// ---- Fixed SOPP / SOPK / SOP1 Encodings (GFX10.3 vs GFX11) ----
RDNA_S_NOP_0            = 0xbf800000
RDNA_S_ENDPGM           = 0xbf810000
RDNA3_S_ENDPGM          = 0xbfb00000
RDNA_S_BRANCH_BASE      = 0xbf820000
RDNA3_S_BRANCH_BASE     = 0xbfa00000
RDNA_S_CB_EXECZ_BASE    = 0xbf880000
RDNA3_S_CB_EXECZ_BASE   = 0xbfa50000
RDNA_S_BARRIER          = 0xbf8a0000
RDNA3_S_BARRIER         = 0xbfbd0000
RDNA_S_WAITCNT_ALL      = 0xbf8c0070  // s_waitcnt vmcnt(0) lgkmcnt(0)
RDNA3_S_WAITCNT_ALL     = 0xbf890007
RDNA_S_WAITCNT_VM0      = 0xbf8c3f70  // s_waitcnt vmcnt(0)
RDNA3_S_WAITCNT_VM0     = 0xbf8903f7
RDNA_S_WAITCNT_LGKM0    = 0xbf8cc07f  // s_waitcnt lgkmcnt(0)
RDNA3_S_WAITCNT_LGKM0   = 0xbf89fc07
RDNA_S_WAITCNT_VSCNT0   = 0xbbfd0000  // s_waitcnt_vscnt null, 0
RDNA3_S_WAITCNT_VSCNT0  = 0xbc7c0000
RDNA_S_AND_SAVEEXEC_WQM_7   = 0xbeb43c07  // s_and_saveexec_b32 s52, s7  (GFX10.3)
RDNA_S_AND_SAVEEXEC_WQM_13  = 0xbeb43c0d  // s_and_saveexec_b32 s52, s13 (GFX10.3)
RDNA3_S_AND_SAVEEXEC_WQM_7  = 0xbeb42007  // s_and_saveexec_b32 s52, s7  (GFX11)
RDNA3_S_AND_SAVEEXEC_WQM_13 = 0xbeb4200d  // s_and_saveexec_b32 s52, s13 (GFX11)
RDNA_S_RESTORE_EXEC_WQM     = 0xbefe0334  // s_mov_b32 exec_lo, s52      (GFX10.3)
RDNA3_S_RESTORE_EXEC_WQM    = 0xbefe0034  // s_mov_b32 exec_lo, s52      (GFX11)

// ---- VOP1 Opcodes (bits 16:9, identical on GFX10.3 & GFX11) ----
RDNA_VOP1_MOV_B32     = 0x01
RDNA_VOP1_CVT_F32_I32 = 0x05 // advise:ignore enum-opportunity
RDNA_VOP1_CVT_F32_U32 = 0x06
RDNA_VOP1_CVT_U32_F32 = 0x07
RDNA_VOP1_CVT_I32_F32 = 0x08
RDNA_VOP1_CVT_F32_F16 = 0x0b
RDNA_VOP1_CVT_F32_UBYTE0 = 0x11 // advise:ignore enum-opportunity
RDNA_VOP1_CVT_F32_UBYTE1 = 0x12
RDNA_VOP1_CVT_F32_UBYTE2 = 0x13
RDNA_VOP1_CVT_F32_UBYTE3 = 0x14
RDNA_VOP1_FRACT_F32   = 0x20
RDNA_VOP1_FLOOR_F32   = 0x24
RDNA_VOP1_EXP_F32     = 0x25
RDNA_VOP1_LOG_F32     = 0x27
RDNA_VOP1_RCP_F32     = 0x2a
RDNA_VOP1_RSQ_F32     = 0x2e
RDNA_VOP1_SQRT_F32    = 0x33
RDNA_VOP1_SIN_F32     = 0x35
RDNA_VOP1_COS_F32     = 0x36

// ---- VOP2 Opcodes (bits 30:25) ----
RDNA_VOP2_CNDMASK_B32  = 0x01
RDNA_VOP2_ADD_F32      = 0x03
RDNA_VOP2_SUB_F32      = 0x04
RDNA_VOP2_SUBREV_F32   = 0x05       // vD = vsrc1 - src0 (for fsub_imm: vA - imm32!)
RDNA_VOP2_FMAMK_F32    = 0x2c       // vD = src0 * lit32 + vsrc1 (identical GFX10 & GFX11!)
RDNA_VOP2_FMAAK_F32    = 0x2d       // vD = src0 * vsrc1 + lit32 (identical GFX10 & GFX11!)
RDNA_VOP2_MUL_F32      = 0x08
RDNA_VOP2_MIN_F32      = 0x0f // advise:ignore enum-opportunity
RDNA_VOP2_MAX_F32      = 0x10
RDNA_VOP2_MIN_I32      = 0x11
RDNA_VOP2_MAX_I32      = 0x12
RDNA_VOP2_MIN_U32      = 0x13
RDNA_VOP2_MAX_U32      = 0x14
RDNA_VOP2_LSHRREV_B32  = 0x16
RDNA3_VOP2_LSHRREV_B32 = 0x19
RDNA_VOP2_ASHRREV_I32  = 0x18
RDNA3_VOP2_ASHRREV_I32 = 0x1a
RDNA_VOP2_LSHLREV_B32  = 0x1a
RDNA3_VOP2_LSHLREV_B32 = 0x18
RDNA_VOP2_AND_B32      = 0x1b
RDNA_VOP2_OR_B32       = 0x1c
RDNA_VOP2_XOR_B32      = 0x1d
RDNA_VOP2_ADD_NC_U32   = 0x25
RDNA_VOP2_SUB_NC_U32   = 0x26
RDNA_VOP2_CVT_PKRTZ_F16 = 0x2f

// ---- VOP3 Opcodes (bits 25:16) ----
RDNA_VOP3_MAX_F32       = 0x110       // v_max_f32_e64 (with clamp bit for fsat)
RDNA_VOP3_BFE_U32       = 0x148       // v_bfe_u32 (GFX10.3)
RDNA3_VOP3_BFE_U32      = 0x210       // v_bfe_u32 (GFX11)
RDNA_VOP3_FMA_F32       = 0x14b       // v_fma_f32
RDNA3_VOP3_FMA_F32      = 0x213
RDNA_VOP3_MUL_LO_U32    = 0x169       // v_mul_lo_u32
RDNA3_VOP3_MUL_LO_U32   = 0x32c
RDNA_VOP3_LSHL_ADD_U32  = 0x346       // v_lshl_add_u32 (full-rate shift-add for pow2 local_dim)
RDNA3_VOP3_LSHL_ADD_U32 = 0x246

// ---- Structured Control-Flow Frame Kinds ----
RDNA_CF_IF         = 1 // advise:ignore enum-opportunity
RDNA_CF_IF_ELSE    = 2
RDNA_CF_WHILE_HDR  = 3
RDNA_CF_WHILE_COND = 4

_VOPC_NE_U32_ZERO = 0x7d8a0080 // v_cmp_ne_u32_e32 vcc_lo, 0, vN (N << 9)
_READFIRSTLANE_VCC = 0x7ed40500 // v_readfirstlane_b32 vcc_lo, vN
_DS_BPERMUTE_B32 = 0xdacc0000
_VOP3_BCNT_U32_B32 = 0xd7640000 // v_bcnt_u32_b32 vD, vcc_lo, 0 (lo | D)
_VOP3_MBCNT_LO_U32_B32 = 0xd7650000 // v_mbcnt_lo_u32_b32 vD, vcc_lo, 0 (lo | D)
_VOP3_SRC_VCC_ZERO = 0x0201006a // VOP3 hi: src0=vcc_lo, src1=0, src2=0

// ---- ShaderIr v2 Unbounded Lowering Context (64 bytes, caller-stack owned) ----
HW_AVAIL = 240          // v4..v243 (240 coalesced physical VGPRs)
SCR0     = 244          // v244..v252 (9 internal scratch/spill VGPRs)

struct RdnaV2Ctx, layout=c
	out_base: u64               // +0: u32* output machine-code buffer
	out_cnt:  u64               // +8: emitted dword count
	out_cap:  u64               // +16: capacity in dwords
	reg_map:  u64               // +24: u32* regalloc_linear_v2 map
	cf_stack: u64               // +32: dynamic control-flow stack (16B/entry)
	cf_sp:    u32               // +40: current CF depth
	cf_cap:   u32               // +44: max CF entries in scratch
	max_vreg: u32               // +48: ir2.max_vreg
	err:      u32               // +52: sticky overflow/invalid flag
	stage:    u32               // +56: SH_STAGE_*
	local_x:  u32               // +60: workgroup local_x
end
assert RdnaV2Ctx.SIZE == 64
// Shared wave.encode output prefix.
assert RdnaV2Ctx.out_base == 0
assert RdnaV2Ctx.out_cnt == 8
assert RdnaV2Ctx.out_cap == 16


if_abi none
else

	// ---- ShaderIr v2 Contracts (<= 4 GP args, full 6-ABI parity) ----

	contract _v2_push
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_push2
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_load_src
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _v2_dst_reg
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_store_dst
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _v2_mov_imm
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_vop1
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_vop2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_emit_bindless
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 176
		stack_net 0
	end

	// hydro: function lower_v2(desc: *const shir.ShaderLowerDesc): i64
	contract lower_v2
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 384
		stack_net 0
	end


	region text, align=4
	align 4
	// ============================================================================
	// ShaderIr v2 Unbounded Bindless Lowerer (<= 4 GP args, full 6-ABI parity)
	// ============================================================================

	include once "wave_add.inc" as wave

	// _v2_push(arg0=ctx, arg1=dw)
	_v2_push:
		do
			let ctx @ abi.arg0, dw @ abi.arg1, cnt @ abi.arg2
			let cap @ abi.t0, ptr @ abi.t1
			cnt = mem64[ctx + RdnaV2Ctx.out_cnt]
			cap = mem64[ctx + RdnaV2Ctx.out_cap]
			if cnt >=u cap then
				cap:32 = 1
				mem32[ctx + RdnaV2Ctx.err] = cap:32
				ret
			end
			ptr = mem64[ctx + RdnaV2Ctx.out_base]
			mem32[ptr + cnt * 4] = dw:32
			cnt += 1
			mem64[ctx + RdnaV2Ctx.out_cnt] = cnt
			ret
		end

	// _v2_push2(arg0=ctx, arg1=dw0, arg2=dw1)
	_v2_push2:
		do
			let ctx @ abi.arg0, dw0 @ abi.arg1, dw1 @ abi.arg2, cnt @ abi.arg3
			let cap @ abi.t0, ptr @ abi.t1
			cnt = mem64[ctx + RdnaV2Ctx.out_cnt]
			cap = mem64[ctx + RdnaV2Ctx.out_cap]
			ptr = cnt
			ptr += 2
			if ptr >u cap then
				cap:32 = 1
				mem32[ctx + RdnaV2Ctx.err] = cap:32
				ret
			end
			ptr = mem64[ctx + RdnaV2Ctx.out_base]
			mem32[ptr + cnt * 4] = dw0:32
			cnt += 1
			mem32[ptr + cnt * 4] = dw1:32
			cnt += 1
			mem64[ctx + RdnaV2Ctx.out_cnt] = cnt
			ret
		end

	// _v2_mov_imm(arg0=ctx, arg1=vdst, arg2=imm32)
	_v2_mov_imm:
		do
			let ctx @ abi.arg0, vdst @ abi.arg1, imm @ abi.arg2
			let dw0 @ abi.arg1, dw1 @ abi.arg2, t0 @ abi.t0
			vdst:32 &= 0xff
			vdst:32 <<= 17
			movi @t0:32, 0x7e0002ff         // v_mov_b32_e32 vDst, lit32
			vdst:32 |= t0:32
			dw0:32 = vdst:32
			dw1:32 = imm:32
			tail_invoke _v2_push2
		end

	// _v2_vop1(arg0=ctx, arg1=vop1_op, arg2=vdst, arg3=src0_enc)
	_v2_vop1:
		do
			let ctx @ abi.arg0, op_v @ abi.arg1, vdst @ abi.arg2, src0 @ abi.arg3
			let dw @ abi.t0
			op_v:32 &= 0xff
			op_v:32 <<= 9
			vdst:32 &= 0xff
			vdst:32 <<= 17
			src0:32 &= 0x1ff
			movi @dw:32, 0x7e000000
			dw:32 |= vdst:32
			dw:32 |= op_v:32
			dw:32 |= src0:32
			op_v:32 = dw:32
			tail_invoke _v2_push
		end

	// _v2_vop2(arg0=ctx, arg1=vop2_op, arg2=vdst, arg3=src0_enc|(vsrc1<<16))
	_v2_vop2:
		do
			let ctx @ abi.arg0, op_v @ abi.arg1, vdst @ abi.arg2, packed @ abi.arg3
			let dw @ abi.t0, src1_v @ abi.t1
			op_v:32 &= 0x3f
			op_v:32 <<= 25
			vdst:32 &= 0xff
			vdst:32 <<= 17
			src1_v:32 = packed:32
			src1_v:32 >>= 16
			src1_v:32 &= 0xff
			src1_v:32 <<= 9
			packed:32 &= 0x1ff
			dw:32 = op_v:32
			dw:32 |= vdst:32
			dw:32 |= src1_v:32
			dw:32 |= packed:32
			op_v:32 = dw:32
			tail_invoke _v2_push
		end

	// _v2_dst_reg(arg0=ctx, arg1=vreg, arg2=tmp_v) -> ret0=phys_vgpr
	_v2_dst_reg:
		do
			let ctx @ abi.arg0, vreg @ abi.arg1, tmp_v @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			t0:32 = mem32[ctx + RdnaV2Ctx.max_vreg]
			if vreg:32 >u t0:32 then
				res:32 = tmp_v:32
				ret
			end
			t0 = mem64[ctx + RdnaV2Ctx.reg_map]
			t1:32 = vreg:32
			t1 <<= 2
			t0 += t1
			t0:32 = mem32[t0]
			t1:32 = t0:32
			t1:32 += 1
			if t1:32 == 0 then
				res:32 = RDNA_V0_BASE
				ret
			end
			t1:32 = t0:32
			t1:32 >>= 31
			if t1:32 ~= 0 then
				res:32 = tmp_v:32
				ret
			end
			res:32 = t0:32
			res:32 += RDNA_V0_BASE
			ret
		end

	// _v2_load_src(arg0=ctx, arg1=vreg, arg2=tmp_v) -> ret0=phys_vgpr (emits scratch_load_dword if spilled)
	_v2_load_src:
		do
			let ctx @ abi.arg0, vreg @ abi.arg1, tmp_v @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			t0:32 = mem32[ctx + RdnaV2Ctx.max_vreg]
			if vreg:32 >u t0:32 then
				res:32 = tmp_v:32
				ret
			end
			t0 = mem64[ctx + RdnaV2Ctx.reg_map]
			t1:32 = vreg:32
			t1 <<= 2
			t0 += t1
			t0:32 = mem32[t0]
			t1:32 = t0:32
			t1:32 += 1
			if t1:32 == 0 then
				res:32 = RDNA_V0_BASE
				ret
			end
			t1:32 = t0:32
			t1:32 >>= 31
			if t1:32 == 0 then
				res:32 = t0:32
				res:32 += RDNA_V0_BASE
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				let ctx_s @ abi.s0, tmp_s @ abi.s1, off_s @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				ctx_s := ctx
				tmp_s:32 = tmp_v:32
				off_s:32 = t0:32
				off_s:32 &= 0x7fffffff
				off_s:32 <<= 2
				if off_s:32 <=u 0xfff then
					movi @a1:32, 0xdc304000
					a1:32 |= off_s:32
					a2:32 = tmp_s:32
					a2:32 <<= 24
					a2:32 |= 0x007f0000
					a0 := ctx_s
					invoke _v2_push2
				else
					// GFX10.3 scratch_load_dword vTmp, v253, off (saddr=0x7d, vaddr=v253, disjoint from SCR0..SCR0+8)
					a0 := ctx_s
					a1:32 = SCR0 + 9
					a2:32 = off_s:32
					invoke _v2_mov_imm
					movi @a1:32, 0xdc304000
					a2:32 = tmp_s:32
					a2:32 <<= 24
					movi @t0:32, 0x007d0000 | (SCR0 + 9)
					a2:32 |= t0:32
					a0 := ctx_s
					invoke _v2_push2
				end
				a0 := ctx_s
				movi @a1:32, RDNA_S_WAITCNT_VM0
				invoke _v2_push
				res:32 = tmp_s:32
			end
			ret
		end

	// _v2_store_dst(arg0=ctx, arg1=vreg, arg2=tmp_v) — emits scratch_store_dword if spilled
	_v2_store_dst:
		do
			let ctx @ abi.arg0, vreg @ abi.arg1, tmp_v @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			t0:32 = mem32[ctx + RdnaV2Ctx.max_vreg]
			if vreg:32 >u t0:32 then
				ret
			end
			t0 = mem64[ctx + RdnaV2Ctx.reg_map]
			t1:32 = vreg:32
			t1 <<= 2
			t0 += t1
			t0:32 = mem32[t0]
			t1:32 = t0:32
			t1:32 += 1
			if t1:32 == 0 then
				ret
			end
			t1:32 = t0:32
			t1:32 >>= 31
			if t1:32 == 0 then
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				let ctx_s @ abi.s0, tmp_s @ abi.s1, off_s @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				ctx_s := ctx
				tmp_s:32 = tmp_v:32
				off_s:32 = t0:32
				off_s:32 &= 0x7fffffff
				off_s:32 <<= 2
				if off_s:32 <=u 0xfff then
					movi @a1:32, 0xdc704000
					a1:32 |= off_s:32
					a2:32 = tmp_s:32
					a2:32 <<= 8
					a2:32 |= 0x007f0000
					a0 := ctx_s
					invoke _v2_push2
				else
					// GFX10.3 scratch_store_dword v253, vTmp, off (saddr=0x7d, vaddr=v253, disjoint from SCR0..SCR0+8)
					a0 := ctx_s
					a1:32 = SCR0 + 9
					a2:32 = off_s:32
					invoke _v2_mov_imm
					movi @a1:32, 0xdc704000
					a2:32 = tmp_s:32
					a2:32 <<= 8
					movi @t0:32, 0x007d0000 | (SCR0 + 9)
					a2:32 |= t0:32
					a0 := ctx_s
					invoke _v2_push2
				end
			end
			ret
		end

	// _v2_emit_bindless(arg0=ctx, arg1=op_ptr) — lowers ShaderIrOp2 opcodes 83..90 and 130..132
	// Root ABI: s[0:1] = desc_heap_va, s[2:3] = push_const_va
	_v2_emit_bindless:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wf_hdr: u32, is_nu: u32, pv0: u32, pv1: u32, pv2: u32, pv3: u32, op_c: u32, imm_v: u32), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let ctx @ abi.s0, op_p @ abi.s1, v_idx @ abi.s2, v_off @ abi.s3, v_dst @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				ctx := a0
				op_p := a1
				t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
				mem32[stack + frame.op_c] = t0:32
				t1:32 = mem16[op_p + shir.ShaderIrOp2.flags]
				t1:32 &= shir.SH_FLG_NONUNIFORM
				mem32[stack + frame.is_nu] = t1:32
				t1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
				mem32[stack + frame.imm_v] = t1:32

				if t0:32 == shir.SH_OP_LOAD_PC_U32 then
					// dst = push_const[imm32 + (src0 != NONE ? src0 : 0)]
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 3
					invoke _v2_dst_reg
					v_dst:32 = res:32
					t0:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					t1:32 = t0:32
					t1:32 += 1
					if t1:32 == 0 then
						// Constant offset: s_load_dword s8, s[2:3], imm20
						a0 := ctx
						movi @a1:32, 0xf4000201
						a2:32 = mem32[stack + frame.imm_v]
						a2:32 &= 0xfffff
						movi @t0:32, 0xfa000000
						a2:32 |= t0:32
						invoke _v2_push2
					else
						a0 := ctx
						a1:32 = t0:32
						a2:32 = SCR0
						invoke _v2_load_src
						// v_readfirstlane_b32 s4, vSrc0
						a1:32 = res:32
						a1:32 &= 0xff
						movi @t0:32, 0x7e080500
						a1:32 |= t0:32
						a0 := ctx
						invoke _v2_push
						// s_add_u32 s5, s4, lit32
						a0 := ctx
						movi @a1:32, 0x8005ff04
						a2:32 = mem32[stack + frame.imm_v]
						invoke _v2_push2
						// s_load_dword s8, s[2:3], s5
						a0 := ctx
						movi @a1:32, 0xf4000201
						movi @a2:32, 0x0a000000
						invoke _v2_push2
					end
					a0 := ctx
					movi @a1:32, RDNA_S_WAITCNT_LGKM0
					invoke _v2_push
					// v_mov_b32 vDst, s8
					a0 := ctx
					a1:32 = RDNA_VOP1_MOV_B32
					a2:32 = v_dst:32
					a3:32 = 8
					invoke _v2_vop1
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = v_dst:32
					invoke _v2_store_dst
					goto .bl_done
				end

				if t0:32 == shir.SH_OP_LOAD_BDA_U32 then
					// dst = *(u32*)(u64(src0, src1) + imm32)
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0
					invoke _v2_load_src
					if res:32 ~= SCR0 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = SCR0
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= SCR0 + 1 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = SCR0 + 1
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 2
					invoke _v2_dst_reg
					v_dst:32 = res:32
					// If imm32 > 0xfff, add imm32 into v[SCR0:SCR0+1] with 64-bit carry
					t0:32 = mem32[stack + frame.imm_v]
					if t0:32 >u 0xfff then
						a0 := ctx
						a1:32 = SCR0 + 6
						a2:32 = t0:32
						invoke _v2_mov_imm
						a0 := ctx
						movi @a1:32, 0xd70f6af4         // v_add_co_u32 v244, vcc_lo, v250, v244
						movi @a2:32, 0x0203e9fa
						invoke _v2_push2
						a0 := ctx
						movi @a1:32, 0x51ebea80         // v_add_co_ci_u32_e32 v245, vcc_lo, 0, v245, vcc_lo
						invoke _v2_push
						t0:32 = 0
					end
					// global_load_dword vDst, v[SCR0:SCR0+1], off offset:imm12
					movi @a1:32, 0xdc308000
					a1:32 |= t0:32
					a2:32 = v_dst:32
					a2:32 <<= 24
					movi @t0:32, 0x007d0000 | SCR0
					a2:32 |= t0:32
					a0 := ctx
					invoke _v2_push2
					a0 := ctx
					movi @a1:32, RDNA_S_WAITCNT_VM0
					invoke _v2_push
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = v_dst:32
					invoke _v2_store_dst
					goto .bl_done
				end

				if t0:32 == shir.SH_OP_STORE_BDA_U32 then
					// *(u32*)(u64(src0, src1) + imm32) = dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0
					invoke _v2_load_src
					if res:32 ~= SCR0 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = SCR0
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= SCR0 + 1 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = SCR0 + 1
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 2
					invoke _v2_load_src
					v_dst:32 = res:32
					t0:32 = mem32[stack + frame.imm_v]
					if t0:32 >u 0xfff then
						a0 := ctx
						a1:32 = SCR0 + 6
						a2:32 = t0:32
						invoke _v2_mov_imm
						a0 := ctx
						movi @a1:32, 0xd70f6af4         // v_add_co_u32 v244, vcc_lo, v250, v244
						movi @a2:32, 0x0203e9fa
						invoke _v2_push2
						a0 := ctx
						movi @a1:32, 0x51ebea80         // v_add_co_ci_u32_e32 v245, vcc_lo, 0, v245, vcc_lo
						invoke _v2_push
						t0:32 = 0
					end
					// global_store_dword v[SCR0:SCR0+1], vVal, off offset:imm12
					movi @a1:32, 0xdc708000
					a1:32 |= t0:32
					a2:32 = v_dst:32
					a2:32 <<= 8
					movi @t0:32, 0x007d0000 | SCR0
					a2:32 |= t0:32
					a0 := ctx
					invoke _v2_push2
					goto .bl_done
				end

				t1:32 = 0
				if t0:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
					t1:32 = 1
				elseif t0:32 >=u shir.SH_OP_GATHER_BINDLESS_2D then
					if t0:32 <=u shir.SH_OP_GATHER_C_BINDLESS_2D then
						t1:32 = 1
					end
				end
				if t1:32 ~= 0 then
					// (dst..dst+3) = sample_lz/gather4_lz/sample_c_lz/gather4_c_lz(tex=imm32&0xffff, samp=imm32>>16, [ref=flags>>4], u=src0, v=src1)
					if t0:32 <u shir.SH_OP_SAMPLE_C_BINDLESS_2D then
						a0 := ctx
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						if res:32 ~= SCR0 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = SCR0
							invoke _v2_vop1
						end
						a0 := ctx
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						if res:32 ~= SCR0 + 1 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = SCR0 + 1
							invoke _v2_vop1
						end
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xffff
						a2:32 = SCR0 + 2
						invoke _v2_load_src
						v_idx:32 = res:32
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 >>= 16
						a2:32 = SCR0 + 3
						invoke _v2_load_src
						v_off:32 = res:32
						a0 := ctx
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 4
						invoke _v2_dst_reg
						v_dst:32 = res:32
					else
						a0 := ctx
						a1:32 = mem16[op_p + shir.ShaderIrOp2.flags]
						a1:32 >>= 4
						a2:32 = SCR0
						invoke _v2_load_src
						if res:32 ~= SCR0 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = SCR0
							invoke _v2_vop1
						end
						a0 := ctx
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						if res:32 ~= SCR0 + 1 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = SCR0 + 1
							invoke _v2_vop1
						end
						a0 := ctx
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 2
						invoke _v2_load_src
						if res:32 ~= SCR0 + 2 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = SCR0 + 2
							invoke _v2_vop1
						end
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xffff
						a2:32 = SCR0 + 3
						invoke _v2_load_src
						v_idx:32 = res:32
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 >>= 16
						a2:32 = SCR0 + 4
						invoke _v2_load_src
						v_off:32 = res:32
						a0 := ctx
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 5
						invoke _v2_dst_reg
						v_dst:32 = res:32
					end
					// Optional NONUNIFORM waterfall preamble on BOTH (tex_idx, samp_idx)
					t0:32 = mem32[stack + frame.is_nu]
					if t0:32 ~= 0 then
						a0 := ctx
						movi @a1:32, 0xbe87037e         // s_mov_b32 s7, exec_lo
						invoke _v2_push
						t0 = mem64[ctx + RdnaV2Ctx.out_cnt]
						mem32[stack + frame.wf_hdr] = t0:32
					end
					// v_readfirstlane_b32 s4, vTexIdx; v_readfirstlane_b32 s12, vSampIdx
					a1:32 = v_idx:32
					a1:32 &= 0xff
					movi @t0:32, 0x7e080500
					a1:32 |= t0:32
					a2:32 = v_off:32
					a2:32 &= 0xff
					movi @t0:32, 0x7e180500
					a2:32 |= t0:32
					a0 := ctx
					invoke _v2_push2
					t0:32 = mem32[stack + frame.is_nu]
					if t0:32 ~= 0 then
						// Mask exec_lo on BOTH tex_idx == s4 AND samp_idx == s12
						a1:32 = v_idx:32
						a1:32 &= 0xff
						a1:32 <<= 9
						movi @t0:32, 0x7d840004         // v_cmp_eq_u32_e32 vcc_lo, s4, vTexIdx
						a1:32 |= t0:32
						movi @a2:32, 0xbe8d036a         // s_mov_b32 s13, vcc_lo
						a0 := ctx
						invoke _v2_push2
						a1:32 = v_off:32
						a1:32 &= 0xff
						a1:32 <<= 9
						movi @t0:32, 0x7d84000c         // v_cmp_eq_u32_e32 vcc_lo, s12, vSampIdx
						a1:32 |= t0:32
						movi @a2:32, 0x876a0d6a         // s_and_b32 vcc_lo, vcc_lo, s13
						a0 := ctx
						invoke _v2_push2
						a0 := ctx
						movi @a1:32, 0xbe863c6a         // s_and_saveexec_b32 s6, vcc_lo
						invoke _v2_push
					end
					// T# at s[0:1] + (s4 << 5): s_lshl_b32 s5, s4, 5 + s_load_dwordx8 s[56:63], s[0:1], s5
					a0 := ctx
					movi @a1:32, 0x8f058504
					invoke _v2_push
					a0 := ctx
					movi @a1:32, 0xf40c0e00
					movi @a2:32, 0x0a000000
					invoke _v2_push2
					// S# at disjoint sub-heap s[0:1] + 0x10000 + (s12 << 4):
					a0 := ctx
					movi @a1:32, 0x8f05840c             // s_lshl_b32 s5, s12, 4
					invoke _v2_push
					a0 := ctx
					movi @a1:32, 0x8005ff05             // s_add_u32 s5, s5, 0x10000
					movi @a2:32, 0x10000
					invoke _v2_push2
					a0 := ctx
					movi @a1:32, 0xf4081000             // s_load_dwordx4 s[64:67], s[0:1], s5
					movi @a2:32, 0x0a000000
					invoke _v2_push2
					a0 := ctx
					movi @a1:32, RDNA_S_WAITCNT_LGKM0
					invoke _v2_push
					// MIMG word0: sample_lz / gather4_lz / sample_c_lz / gather4_c_lz dim:2D
					t0:32 = mem32[stack + frame.op_c]
					if t0:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
						movi @a1:32, 0xf09c0f08
					elseif t0:32 == shir.SH_OP_GATHER_BINDLESS_2D then
						t1:32 = mem16[op_p + shir.ShaderIrOp2.flags]
						t1:32 >>= 1
						t1:32 &= 3
						if t1:32 == 0 then
							movi @a1:32, 0xf11c0108
						elseif t1:32 == 1 then
							movi @a1:32, 0xf11c0208
						elseif t1:32 == 2 then
							movi @a1:32, 0xf11c0408
						else
							movi @a1:32, 0xf11c0808
						end
					elseif t0:32 == shir.SH_OP_SAMPLE_C_BINDLESS_2D then
						movi @a1:32, 0xf0bc0f08
					else
						movi @a1:32, 0xf13c0108
					end
					a2:32 = v_dst:32
					a2:32 &= 0xff
					a2:32 <<= 8
					movi @t0:32, 0x020e0000 | SCR0
					a2:32 |= t0:32
					a0 := ctx
					invoke _v2_push2
					a0 := ctx
					movi @a1:32, RDNA_S_WAITCNT_VM0
					invoke _v2_push
					t0:32 = mem32[stack + frame.is_nu]
					if t0:32 ~= 0 then
						a0 := ctx
						movi @a1:32, 0x897e067e
						invoke _v2_push
						t0 = mem64[ctx + RdnaV2Ctx.out_cnt]
						t0 += 1
						t1:32 = mem32[stack + frame.wf_hdr]
						t1:32 -= t0:32
						t1:32 &= 0xffff
						movi @a1:32, 0xbf890000
						a1:32 |= t1:32
						movi @a2:32, 0xbefe0307
						a0 := ctx
						invoke _v2_push2
					end
					// Store all 4 RGBA lanes dst..dst+3 if spilled
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = v_dst:32
					invoke _v2_store_dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a1:32 += 1
					a2:32 = v_dst:32
					a2:32 += 1
					invoke _v2_store_dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a1:32 += 2
					a2:32 = v_dst:32
					a2:32 += 2
					invoke _v2_store_dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a1:32 += 3
					a2:32 = v_dst:32
					a2:32 += 3
					invoke _v2_store_dst
					goto .bl_done
				end

				// Bindless buffer ops: LOAD_BINDLESS_U32 (84), STORE_BINDLESS_U32 (85),
				// ATOMIC_BINDLESS_U32 (86), ATOMIC_CAS_BINDLESS (87)
				if t0:32 == shir.SH_OP_STORE_BINDLESS_U32 then
					// dst=idx, src0=byte_off, src1=val
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0
					invoke _v2_load_src
					v_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0 + 1
					invoke _v2_load_src
					v_off:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 2
					invoke _v2_load_src
					v_dst:32 = res:32
				else
					// dst=dst_vreg, src0=idx, src1=byte_off
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0
					invoke _v2_load_src
					v_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 1
					invoke _v2_load_src
					v_off:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 2
					invoke _v2_dst_reg
					v_dst:32 = res:32
					t0:32 = mem32[stack + frame.op_c]
					if t0:32 == shir.SH_OP_ATOMIC_BINDLESS_U32 then
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xffffff
						a2:32 = SCR0 + 3
						invoke _v2_load_src
						mem32[stack + frame.pv0] = res:32
					elseif t0:32 == shir.SH_OP_ATOMIC_CAS_BINDLESS then
						// Pack v[SCR0+4] = desired, v[SCR0+5] = expected for global_atomic_cmpswap
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 >>= 16
						a2:32 = SCR0 + 4
						invoke _v2_load_src
						if res:32 ~= SCR0 + 4 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = SCR0 + 4
							invoke _v2_vop1
						end
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xffff
						a2:32 = SCR0 + 5
						invoke _v2_load_src
						if res:32 ~= SCR0 + 5 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = SCR0 + 5
							invoke _v2_vop1
						end
					end
				end

				// Optional NONUNIFORM waterfall loop start
				t0:32 = mem32[stack + frame.is_nu]
				if t0:32 ~= 0 then
					a0 := ctx
					movi @a1:32, 0xbe87037e             // s_mov_b32 s7, exec_lo
					invoke _v2_push
					t0 = mem64[ctx + RdnaV2Ctx.out_cnt]
					mem32[stack + frame.wf_hdr] = t0:32
				end
				// v_readfirstlane_b32 s4, vIdx
				a1:32 = v_idx:32
				a1:32 &= 0xff
				movi @t0:32, 0x7e080500
				a1:32 |= t0:32
				a0 := ctx
				invoke _v2_push
				t0:32 = mem32[stack + frame.is_nu]
				if t0:32 ~= 0 then
					// v_cmp_eq_u32_e32 vcc_lo, s4, vIdx; s_and_saveexec_b32 s6, vcc_lo
					a1:32 = v_idx:32
					a1:32 &= 0xff
					a1:32 <<= 9
					movi @t0:32, 0x7d840004
					a1:32 |= t0:32
					movi @a2:32, 0xbe863c6a
					a0 := ctx
					invoke _v2_push2
				end
				// s_lshl_b32 s5, s4, 4 (16B descriptor stride); s_load_dwordx4 s[8:11], s[0:1], s5; s_waitcnt lgkmcnt(0)
				a0 := ctx
				movi @a1:32, 0x8f058404
				invoke _v2_push
				a0 := ctx
				movi @a1:32, 0xf4080200
				movi @a2:32, 0x0a000000
				invoke _v2_push2
				a0 := ctx
				movi @a1:32, RDNA_S_WAITCNT_LGKM0
				invoke _v2_push

				// Emit the actual global memory op using s[8:9]
				t0:32 = mem32[stack + frame.op_c]
				if t0:32 == shir.SH_OP_LOAD_BINDLESS_U32 then
					movi @a1:32, 0xdc308000
					a2:32 = v_dst:32
					a2:32 <<= 24
					a2:32 |= 0x00080000
					t1:32 = v_off:32
					t1:32 &= 0xff
					a2:32 |= t1:32
					a0 := ctx
					invoke _v2_push2
					a0 := ctx
					movi @a1:32, RDNA_S_WAITCNT_VM0
					invoke _v2_push
				elseif t0:32 == shir.SH_OP_STORE_BINDLESS_U32 then
					movi @a1:32, 0xdc708000
					a2:32 = v_dst:32
					a2:32 &= 0xff
					a2:32 <<= 8
					a2:32 |= 0x00080000
					t1:32 = v_off:32
					t1:32 &= 0xff
					a2:32 |= t1:32
					a0 := ctx
					invoke _v2_push2
				elseif t0:32 == shir.SH_OP_ATOMIC_BINDLESS_U32 then
					// Dispatch on atom_op = imm32 >> 24 (0=ADD,1=SUB,2=UMIN,3=UMAX,4=AND,5=OR,6=XOR,7=SWAP)
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 24
					movi @a1:32, 0xdcc98000             // default: global_atomic_add glc
					if t1:32 == 1 then
						movi @a1:32, 0xdccd8000         // global_atomic_sub
					elseif t1:32 == 2 then
						movi @a1:32, 0xdcd98000         // global_atomic_umin
					elseif t1:32 == 3 then
						movi @a1:32, 0xdce18000         // global_atomic_umax
					elseif t1:32 == 4 then
						movi @a1:32, 0xdce58000         // global_atomic_and
					elseif t1:32 == 5 then
						movi @a1:32, 0xdce98000         // global_atomic_or
					elseif t1:32 == 6 then
						movi @a1:32, 0xdced8000         // global_atomic_xor
					elseif t1:32 == 7 then
						movi @a1:32, 0xdcc18000         // global_atomic_swap
					end
					a2:32 = v_dst:32
					a2:32 <<= 24
					a2:32 |= 0x00080000
					t1:32 = mem32[stack + frame.pv0]
					t1:32 &= 0xff
					t1:32 <<= 8
					a2:32 |= t1:32
					t1:32 = v_off:32
					t1:32 &= 0xff
					a2:32 |= t1:32
					a0 := ctx
					invoke _v2_push2
					a0 := ctx
					movi @a1:32, RDNA_S_WAITCNT_VM0
					invoke _v2_push
				else
					// SH_OP_ATOMIC_CAS_BINDLESS: global_atomic_cmpswap vDst, vOff, v[SCR0+4:SCR0+5], s[8:9] glc
					movi @a1:32, 0xdcc58000
					a2:32 = v_dst:32
					a2:32 <<= 24
					movi @t1:32, 0x00080000 | ((SCR0 + 4) << 8)
					a2:32 |= t1:32
					t1:32 = v_off:32
					t1:32 &= 0xff
					a2:32 |= t1:32
					a0 := ctx
					invoke _v2_push2
					a0 := ctx
					movi @a1:32, RDNA_S_WAITCNT_VM0
					invoke _v2_push
				end

				// Optional NONUNIFORM waterfall loop end
				t0:32 = mem32[stack + frame.is_nu]
				if t0:32 ~= 0 then
					a0 := ctx
					movi @a1:32, 0x897e067e             // s_xor_b32 exec_lo, exec_lo, s6
					invoke _v2_push
					t0 = mem64[ctx + RdnaV2Ctx.out_cnt]
					t0 += 1
					t1:32 = mem32[stack + frame.wf_hdr]
					t1:32 -= t0:32
					t1:32 &= 0xffff
					movi @a1:32, 0xbf890000             // s_cbranch_execnz .wf_hdr
					a1:32 |= t1:32
					movi @a2:32, 0xbefe0307             // s_mov_b32 exec_lo, s7
					a0 := ctx
					invoke _v2_push2
				end

				t0:32 = mem32[stack + frame.op_c]
				if t0:32 ~= shir.SH_OP_STORE_BINDLESS_U32 then
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = v_dst:32
					invoke _v2_store_dst
				end
				.bl_done:
			end
			ret
		end

	// lower_v2(arg0=ShaderLowerDesc*) -> ret0 = code_bytes (>0) or <0 on error
	lower_v2:
		do
			let d_in @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			if d_in == 0 then
				res = -1
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[64], desc_p: u64, ir2_p: u64, art_p: u64, used_hw: u32, num_sp: u32, op_idx: u64, op_cnt: u64, ops_base: u64), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let ctx_p @ abi.s0, op_p @ abi.s1, vs0 @ abi.s2, vs1 @ abi.s3, vd @ abi.s4
				mem64[stack + frame.desc_p] = d_in
				t0 = mem64[d_in + shir.ShaderLowerDesc.ir_ptr]
				mem64[stack + frame.ir2_p] = t0
				t1 = mem64[d_in + shir.ShaderLowerDesc.artifact]
				mem64[stack + frame.art_p] = t1
				if t0 == 0 then
					res = -1
					goto .v2_done
				end
				if t1 == 0 then
					res = -1
					goto .v2_done
				end
				a1:32 = mem32[t0 + shir.ShaderIr2.magic]
				movi @a2:32, shir.SHIR_V2_MAGIC
				if a1:32 ~= a2:32 then
					res = -1
					goto .v2_done
				end
				a1 = mem64[t0 + shir.ShaderIr2.count]
				a2 = mem64[t0 + shir.ShaderIr2.ops]
				if a1 == 0 then
					res = -1
					goto .v2_done
				end
				if a2 == 0 then
					res = -1
					goto .v2_done
				end
				mem64[stack + frame.op_cnt] = a1
				mem64[stack + frame.ops_base] = a2

				// Validate output buffer and scratch buffer
				a1 = mem64[d_in + shir.ShaderLowerDesc.out_buf]
				a2 = mem64[d_in + shir.ShaderLowerDesc.out_cap]
				if a1 == 0 then
					res = -1
					goto .v2_done
				end
				if a2 <u 4 then
					res = -2
					goto .v2_done
				end
				addr_stack @ctx_p, frame.ctx
				mem64[ctx_p + RdnaV2Ctx.out_base] = a1
				a3 = 0
				mem64[ctx_p + RdnaV2Ctx.out_cnt] = a3
				a2 >>= 2
				mem64[ctx_p + RdnaV2Ctx.out_cap] = a2
				mem32[ctx_p + RdnaV2Ctx.cf_sp] = a3:32
				mem32[ctx_p + RdnaV2Ctx.err] = a3:32
				a1:32 = mem32[t0 + shir.ShaderIr2.max_vreg]
				mem32[ctx_p + RdnaV2Ctx.max_vreg] = a1:32
				a2:32 = mem16[t0 + shir.ShaderIr2.stage]
				mem32[ctx_p + RdnaV2Ctx.stage] = a2:32
				a2:32 = mem32[t0 + shir.ShaderIr2.local_x]
				mem32[ctx_p + RdnaV2Ctx.local_x] = a2:32

				// Carve reg_map + intervals + dynamic cf_stack from desc.scratch (ZERO fixed caps!)
				a2:32 = a1:32
				a2 += 1
				a3 = a2
				a3 <<= 2
				a3 += 7
				a3 &= -8                        // rmap_bytes (8B aligned)
				vs0 = a2
				vs0 <<= 3                       // iv_bytes
				vs1:32 = mem32[t0 + shir.ShaderIr2.cf_max_depth]
				vs1 += 1
				mem32[ctx_p + RdnaV2Ctx.cf_cap] = vs1:32
				vd = vs1
				vd <<= 4                        // cf_bytes
				a1 = a3
				a1 += vs0
				a1 += vd                        // total_scratch_needed
				a2 = mem64[d_in + shir.ShaderLowerDesc.scratch]
				if a2 == 0 then
					res = -2
					goto .v2_done
				end
				t1 = mem64[d_in + shir.ShaderLowerDesc.scratch_bytes]
				if a1 >u t1 then
					res = -2
					goto .v2_done
				end
				mem64[ctx_p + RdnaV2Ctx.reg_map] = a2
				vs0 += a3
				vs0 += a2
				mem64[ctx_p + RdnaV2Ctx.cf_stack] = vs0

				// Run linear-scan register allocator (hw_avail = 240 VGPRs)
				let res1 @ abi.ret1
				a0 := t0
				a1:32 = HW_AVAIL
				a3 += a2                        // intervals = scratch + rmap_bytes
				invoke shir.regalloc_linear_v2
				mem32[stack + frame.used_hw] = res:32
				t0:32 = res1:32
				mem32[stack + frame.num_sp] = t0:32
				t0:32 <<= 2
				t1 = mem64[stack + frame.ir2_p]
				mem32[t1 + shir.ShaderIr2.spill_bytes] = t0:32

				// Lower each ShaderIrOp2
				t0 = 0
				mem64[stack + frame.op_idx] = t0
				repeat
					t0 = mem64[stack + frame.op_idx]
					t1 = mem64[stack + frame.op_cnt]
					if t0 >=u t1 then
						break
					end
					// op_p = ops_base + op_idx * 20
					a1 = t0
					a1 <<= 4
					a2 = t0
					a2 <<= 2
					a1 += a2
					op_p = mem64[stack + frame.ops_base]
					op_p += a1

					t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
					if t0:32 >=u shir.SH_OP_LOAD_PC_U32 then
						if t0:32 <=u shir.SH_OP_STORE_BDA_U32 then
							a0 := ctx_p
							a1 := op_p
							invoke _v2_emit_bindless
							goto .v2_next
						end
					end
					if t0:32 >=u shir.SH_OP_GATHER_BINDLESS_2D then
						if t0:32 <=u shir.SH_OP_GATHER_C_BINDLESS_2D then
							a0 := ctx_p
							a1 := op_p
							invoke _v2_emit_bindless
							goto .v2_next
						end
					end

					if t0:32 == shir.SH_OP_END then
						a0 := ctx_p
						movi @a1:32, RDNA_S_ENDPGM
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_MOV_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = vd:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MOV_REG then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = vd:32
						a3:32 = vs0:32
						a3:32 |= 0x100
						invoke _v2_vop1
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MOV_UNIFORM then
						// dst = uniform[src0] (push_const / uniform buffer at s[2:3] + src0*4)
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0
						invoke _v2_dst_reg
						vd:32 = res:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 <<= 2
						a2:32 &= 0xfffff
						movi @t0:32, 0xfa000000
						a2:32 |= t0:32
						movi @a1:32, 0xf4000201         // s_load_dword s8, s[2:3], off
						a0 := ctx_p
						invoke _v2_push2
						a0 := ctx_p
						movi @a1:32, RDNA_S_WAITCNT_LGKM0
						invoke _v2_push
						a0 := ctx_p
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = vd:32
						a3:32 = 8
						invoke _v2_vop1
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MOV_SYS then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						if a3:32 <=u shir.SH_SYS_LOCAL_ID_Z then
							a3:32 |= 0x100
							a0 := ctx_p
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = vd:32
							invoke _v2_vop1
						elseif a3:32 <=u shir.SH_SYS_WG_ID_Z then
							a3:32 -= shir.SH_SYS_WG_ID_X
							a3:32 += RDNA_SGPR_WGID_X
							a0 := ctx_p
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = vd:32
							invoke _v2_vop1
						elseif a3:32 <=u shir.SH_SYS_GLOBAL_ID_Z then
							// global_id[c] = wg_id[c] * local_dim[c] + local_id[c]
							vs0:32 = a3:32
							vs0:32 -= shir.SH_SYS_GLOBAL_ID_X
							t1 = mem64[stack + frame.ir2_p]
							if vs0:32 == 0 then
								a2:32 = mem32[t1 + shir.ShaderIr2.local_x]
							elseif vs0:32 == 1 then
								a2:32 = mem32[t1 + shir.ShaderIr2.local_y]
							else
								a2:32 = mem32[t1 + shir.ShaderIr2.local_z]
							end
							a0 := ctx_p
							a1:32 = SCR0 + 1
							invoke _v2_mov_imm
							// v_mul_lo_u32 vDst, s[16+c], v[SCR0+1]
							movi @a1:32, 0xd5690000
							a1:32 |= vd:32
							a2:32 = vs0:32
							a2:32 += RDNA_SGPR_WGID_X
							movi @t0:32, (0x100 | (SCR0 + 1)) << 9
							a2:32 |= t0:32
							a0 := ctx_p
							invoke _v2_push2
							// v_add_nc_u32 vDst, v[c], vDst
							a3:32 = vd:32
							a3:32 <<= 16
							vs0:32 |= 0x100
							a3:32 |= vs0:32
							a0 := ctx_p
							a1:32 = RDNA_VOP2_ADD_NC_U32
							a2:32 = vd:32
							invoke _v2_vop2
						else
							a3:32 = 0x100
							a0 := ctx_p
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = vd:32
							invoke _v2_vop1
						end
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_ADD_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_ADD_NC_U32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MUL_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						// v_mul_lo_u32 vDst, vS0, vS1 (VOP3 0x169)
						movi @a1:32, 0xd5690000
						a1:32 |= vd:32
						a2:32 = vs1:32
						a2:32 |= 0x100
						a2:32 <<= 9
						vs0:32 |= 0x100
						a2:32 |= vs0:32
						a0 := ctx_p
						invoke _v2_push2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_AND_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_AND_B32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_OR_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_OR_B32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_XOR_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_XOR_B32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_SHL_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs0:32
						a3:32 <<= 16
						t1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						t1:32 &= 31
						t1:32 += RDNA_SRC_INT0
						a3:32 |= t1:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_LSHLREV_B32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_SHR_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs0:32
						a3:32 <<= 16
						t1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						t1:32 &= 31
						t1:32 += RDNA_SRC_INT0
						a3:32 |= t1:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_LSHRREV_B32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_SHR_S32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs0:32
						a3:32 <<= 16
						t1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						t1:32 &= 31
						t1:32 += RDNA_SRC_INT0
						a3:32 |= t1:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_ASHRREV_I32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_AND_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = SCR0 + 2
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a3:32 = SCR0 + 2
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_AND_B32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_OR_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = SCR0 + 2
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a3:32 = SCR0 + 2
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_OR_B32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_LOAD_U32 then
						// Legacy bound buffer load via bindless heap slot src0 (s[0:1] + src0*16)
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 <<= 4
						a2:32 &= 0xfffff
						movi @t0:32, 0xfa000000
						a2:32 |= t0:32
						movi @a1:32, 0xf4080200         // s_load_dwordx4 s[8:11], s[0:1], buf_id*16
						a0 := ctx_p
						invoke _v2_push2
						a0 := ctx_p
						movi @a1:32, RDNA_S_WAITCNT_LGKM0
						invoke _v2_push
						movi @a1:32, 0xdc308000
						a2:32 = vd:32
						a2:32 <<= 24
						a2:32 |= 0x00080000
						a2:32 |= vs0:32
						a0 := ctx_p
						invoke _v2_push2
						a0 := ctx_p
						movi @a1:32, RDNA_S_WAITCNT_VM0
						invoke _v2_push
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_STORE_U32 then
						// Legacy bound buffer store via bindless heap slot dst (s[0:1] + dst*16)
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 <<= 4
						a2:32 &= 0xfffff
						movi @t0:32, 0xfa000000
						a2:32 |= t0:32
						movi @a1:32, 0xf4080200
						a0 := ctx_p
						invoke _v2_push2
						a0 := ctx_p
						movi @a1:32, RDNA_S_WAITCNT_LGKM0
						invoke _v2_push
						movi @a1:32, 0xdc708000
						a2:32 = vs1:32
						a2:32 <<= 8
						a2:32 |= 0x00080000
						a2:32 |= vs0:32
						a0 := ctx_p
						invoke _v2_push2
					elseif t0:32 == shir.SH_OP_FSUB then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_SUB_F32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_FMIN then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_MIN_F32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_FMAX then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_MAX_F32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_DOT4_I8 then
						goto .v2_ternary
					elseif t0:32 == shir.SH_OP_DOT4_U8 then
						goto .v2_ternary
					elseif t0:32 == shir.SH_OP_FMA then
						.v2_ternary:
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						a2:32 = SCR0 + 2
						invoke _v2_load_src
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 3
						invoke _v2_dst_reg
						a2:32 = vd:32
						a2:32 |= 0x100
						a2:32 <<= 18
						t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
						if t0:32 == shir.SH_OP_FMA then
							movi @a1:32, 0xd54b0000
						else
							if t0:32 == shir.SH_OP_DOT4_I8 then
								movi @a1:32, 0xcc164000
							else
								movi @a1:32, 0xcc174000
							end
							a2:32 |= 0x18000000
						end
						a1:32 |= res:32
						t0:32 = vs1:32
						t0:32 |= 0x100
						t0:32 <<= 9
						a2:32 |= t0:32
						vs0:32 |= 0x100
						a2:32 |= vs0:32
						vd:32 = res:32
						a0 := ctx_p
						invoke _v2_push2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_FRCP then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_VOP1_RCP_F32
						a2:32 = vd:32
						a3:32 = vs0:32
						a3:32 |= 0x100
						invoke _v2_vop1
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_FSQRT then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_VOP1_SQRT_F32
						a2:32 = vd:32
						a3:32 = vs0:32
						a3:32 |= 0x100
						invoke _v2_vop1
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_U32_TO_F32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_VOP1_CVT_F32_U32
						a2:32 = vd:32
						a3:32 = vs0:32
						a3:32 |= 0x100
						invoke _v2_vop1
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_F32_TO_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_VOP1_CVT_U32_F32
						a2:32 = vd:32
						a3:32 = vs0:32
						a3:32 |= 0x100
						invoke _v2_vop1
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_SHARED_BYTES then
						// Declarative: already tracked in ir2.shared_bytes
						t0:32 = 0
					elseif t0:32 == shir.SH_OP_FADD then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_ADD_F32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_FMUL then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_MUL_F32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_BARRIER then
						a0 := ctx_p
						movi @a1:32, RDNA_S_WAITCNT_ALL
						movi @a2:32, RDNA_S_BARRIER
						invoke _v2_push2
					elseif t0:32 == shir.SH_OP_IF then
						// Push dynamic CF frame, saving exec_lo per nesting depth in s[20 + (depth & 31)] (disjoint from waterfall s6/s7!)
						t0:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_cap]
						if t0:32 >=u t1:32 then
							t1:32 = 1
							mem32[ctx_p + RdnaV2Ctx.err] = t1:32
							goto .v2_next
						end
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						// Select VOPC opcode from imm32 = cmp | (cmptype << 8)
						t0:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						t1:32 = t0:32
						t1:32 >>= 8
						t0:32 &= 7
						// Base VOPC op: U32=0xc0 (0x7d80), F32=0x00 (0x7c00), S32=0x80 (0x7d00)
						movi @a1:32, 0x7d800000
						if t1:32 == shir.SH_CMPTYPE_F32 then
							movi @a1:32, 0x7c000000
						elseif t1:32 == shir.SH_CMPTYPE_S32 then
							movi @a1:32, 0x7d000000
						end
						// Map SH_CMP_* (0=LT->1,1=LE->3,2=GT->4,3=GE->6,4=EQ->2,5=NE->5)
						if t0:32 == shir.SH_CMP_LT then
							t0:32 = 1
						elseif t0:32 == shir.SH_CMP_LE then
							t0:32 = 3
						elseif t0:32 == shir.SH_CMP_GT then
							t0:32 = 4
						elseif t0:32 == shir.SH_CMP_GE then
							t0:32 = 6
						elseif t0:32 == shir.SH_CMP_EQ then
							t0:32 = 2
						else
							t0:32 = 5
						end
						t0:32 <<= 17
						a1:32 |= t0:32
						t0:32 = vs1:32
						t0:32 &= 0xff
						t0:32 <<= 9
						a1:32 |= t0:32
						vs0:32 &= 0xff
						vs0:32 |= 0x100
						a1:32 |= vs0:32
						// s_and_saveexec_b32 s[20 + (cf_sp & 31)], vcc_lo
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						a2:32 = t1:32
						a2:32 &= 31
						a2:32 += RDNA_SGPR_CF0
						a2:32 <<= 16
						movi @t0:32, 0xbe803c6a
						a2:32 |= t0:32
						a0 := ctx_p
						invoke _v2_push2
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + RdnaV2Ctx.cf_stack]
						a2 += a3
						a1:32 = RDNA_CF_IF
						mem32[a2 + 0] = a1:32
						mem32[a2 + 4] = t0:32
						a1:32 = t1:32
						a1:32 &= 31
						a1:32 += RDNA_SGPR_CF0
						mem32[a2 + 8] = a1:32           // saved exec SGPR for this depth
						t1:32 += 1
						mem32[ctx_p + RdnaV2Ctx.cf_sp] = t1:32
						a0 := ctx_p
						movi @a1:32, RDNA_S_CB_EXECZ_BASE
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_ELSE then
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .v2_done
						end
						t1:32 -= 1
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + RdnaV2Ctx.cf_stack]
						a2 += a3
						vs0:32 = mem32[a2 + 4]          // if-branch dw idx
						vs1:32 = mem32[a2 + 8]          // saved exec SGPR
						// Emit s_andn2_b32 exec_lo, s[save], exec_lo; s_cbranch_execz +0
						a1:32 = vs1:32
						movi @t0:32, 0x8a7e7e00
						a1:32 |= t0:32
						a0 := ctx_p
						invoke _v2_push
						// Patch IF branch to jump here (to s_andn2_b32)
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						t0 -= 1
						a3:32 = t0:32
						a3:32 -= vs0:32
						a3:32 -= 1
						t0:32 = a3:32
						t0:32 >>= 15
						if t0:32 ~= 0 then
							t1:32 = 1
							mem32[ctx_p + RdnaV2Ctx.err] = t1:32
							goto .v2_next
						end
						t0 = mem64[ctx_p + RdnaV2Ctx.out_base]
						t1 = vs0
						t1 <<= 2
						t0 += t1
						a1:32 = mem32[t0]
						a1:32 &= 0xffff0000
						a1:32 |= a3:32
						mem32[t0] = a1:32
						// Record ELSE branch dw idx in CF frame
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						t1:32 -= 1
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + RdnaV2Ctx.cf_stack]
						a2 += a3
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						mem32[a2 + 4] = t0:32
						a1:32 = RDNA_CF_IF_ELSE
						mem32[a2 + 0] = a1:32
						a0 := ctx_p
						movi @a1:32, RDNA_S_CB_EXECZ_BASE
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_ENDIF then
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .v2_done
						end
						t1:32 -= 1
						mem32[ctx_p + RdnaV2Ctx.cf_sp] = t1:32
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + RdnaV2Ctx.cf_stack]
						a2 += a3
						a1:32 = mem32[a2 + 4]
						vs1:32 = mem32[a2 + 8]          // saved exec SGPR
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						a3:32 = t0:32
						a3:32 -= a1:32
						a3:32 -= 1
						t0:32 = a3:32
						t0:32 >>= 15
						if t0:32 ~= 0 then
							t1:32 = 1
							mem32[ctx_p + RdnaV2Ctx.err] = t1:32
							goto .v2_next
						end
						t0 = mem64[ctx_p + RdnaV2Ctx.out_base]
						t1 = a1
						t1 <<= 2
						t0 += t1
						a2:32 = mem32[t0]
						a2:32 &= 0xffff0000
						a2:32 |= a3:32
						mem32[t0] = a2:32
						// Restore outer exec_lo: s_mov_b32 exec_lo, s[save]
						a1:32 = vs1:32
						movi @t0:32, 0xbefe0300
						a1:32 |= t0:32
						a0 := ctx_p
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_WHILE_BEGIN then
						t0:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_cap]
						if t0:32 >=u t1:32 then
							t1:32 = 1
							mem32[ctx_p + RdnaV2Ctx.err] = t1:32
							goto .v2_next
						end
						// Save outer exec_lo into s[20 + (cf_sp & 31)]
						a1:32 = t0:32
						a1:32 &= 31
						a1:32 += RDNA_SGPR_CF0
						vs1:32 = a1:32
						a1:32 <<= 16
						movi @t1:32, 0xbe80037e         // s_mov_b32 s[save], exec_lo
						a1:32 |= t1:32
						a0 := ctx_p
						invoke _v2_push
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + RdnaV2Ctx.cf_stack]
						a2 += a3
						a1:32 = RDNA_CF_WHILE_HDR
						mem32[a2 + 0] = a1:32
						mem32[a2 + 4] = t0:32           // loop header dw idx
						mem32[a2 + 8] = vs1:32          // saved exec SGPR
						t1:32 += 1
						mem32[ctx_p + RdnaV2Ctx.cf_sp] = t1:32
					elseif t0:32 == shir.SH_OP_WHILE_COND then
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .v2_done
						end
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						// v_cmp_lt_u32 / selected cmp + s_and_b32 exec_lo, exec_lo, vcc_lo + s_cbranch_execz exit
						t0:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						t1:32 = t0:32
						t1:32 >>= 8
						t0:32 &= 7
						movi @a1:32, 0x7d800000
						if t1:32 == shir.SH_CMPTYPE_F32 then
							movi @a1:32, 0x7c000000
						elseif t1:32 == shir.SH_CMPTYPE_S32 then
							movi @a1:32, 0x7d000000
						end
						if t0:32 == shir.SH_CMP_LT then
							t0:32 = 1
						elseif t0:32 == shir.SH_CMP_LE then
							t0:32 = 3
						elseif t0:32 == shir.SH_CMP_GT then
							t0:32 = 4
						elseif t0:32 == shir.SH_CMP_GE then
							t0:32 = 6
						elseif t0:32 == shir.SH_CMP_EQ then
							t0:32 = 2
						else
							t0:32 = 5
						end
						t0:32 <<= 17
						a1:32 |= t0:32
						t0:32 = vs1:32
						t0:32 &= 0xff
						t0:32 <<= 9
						a1:32 |= t0:32
						vs0:32 &= 0xff
						vs0:32 |= 0x100
						a1:32 |= vs0:32
						movi @a2:32, 0x877e6a7e         // s_and_b32 exec_lo, exec_lo, vcc_lo
						a0 := ctx_p
						invoke _v2_push2
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						t1:32 -= 1
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + RdnaV2Ctx.cf_stack]
						a2 += a3
						mem32[a2 + 12] = t0:32          // exit branch dw idx
						a0 := ctx_p
						movi @a1:32, RDNA_S_CB_EXECZ_BASE
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_WHILE_END then
						t1:32 = mem32[ctx_p + RdnaV2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .v2_done
						end
						t1:32 -= 1
						mem32[ctx_p + RdnaV2Ctx.cf_sp] = t1:32
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + RdnaV2Ctx.cf_stack]
						a2 += a3
						vs0:32 = mem32[a2 + 4]          // loop hdr dw idx
						vs1:32 = mem32[a2 + 8]          // saved exec SGPR
						vd:32 = mem32[a2 + 12]          // exit branch dw idx
						// Emit back-edge s_branch hdr
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						t0 += 1
						a1:32 = vs0:32
						a1:32 -= t0:32
						a1:32 &= 0xffff
						movi @t0:32, RDNA_S_BRANCH_BASE
						a1:32 |= t0:32
						a0 := ctx_p
						invoke _v2_push
						// Patch exit branch to jump here
						t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
						a3:32 = t0:32
						a3:32 -= vd:32
						a3:32 -= 1
						t0:32 = a3:32
						t0:32 >>= 15
						if t0:32 ~= 0 then
							t1:32 = 1
							mem32[ctx_p + RdnaV2Ctx.err] = t1:32
							goto .v2_next
						end
						t0 = mem64[ctx_p + RdnaV2Ctx.out_base]
						t1 = vd
						t1 <<= 2
						t0 += t1
						a2:32 = mem32[t0]
						a2:32 &= 0xffff0000
						a2:32 |= a3:32
						mem32[t0] = a2:32
						// Restore outer exec_lo
						a1:32 = vs1:32
						movi @t0:32, 0xbefe0300
						a1:32 |= t0:32
						a0 := ctx_p
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_SUB_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						vd:32 = res:32
						a3:32 = vs1:32
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_SUB_NC_U32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_ADD_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = SCR0 + 2
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a3:32 = SCR0 + 2
						a3:32 <<= 16
						vs0:32 |= 0x100
						a3:32 |= vs0:32
						a0 := ctx_p
						a1:32 = RDNA_VOP2_ADD_NC_U32
						a2:32 = vd:32
						invoke _v2_vop2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					elseif t0:32 >=u shir.SH_OP_SUBGROUP_BALLOT then
						if t0:32 >u shir.SH_OP_SUBGROUP_EXCLUSIVE_FMAX then
							res = -3
							goto .v2_done
						end
						t1:32 = mem32[ctx_p + RdnaV2Ctx.stage]
						if t1:32 ~= shir.SH_STAGE_COMPUTE then
							res = -3
							goto .v2_done
						end
						t1:32 = mem32[ctx_p + RdnaV2Ctx.max_vreg]
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						if a1:32 >u t1:32 then
							res = -1
							goto .v2_done
						end
						if a2:32 >u t1:32 then
							res = -1
							goto .v2_done
						end
						if t0:32 == shir.SH_OP_SUBGROUP_SHUFFLE then
							a2:32 = mem32[op_p + shir.ShaderIrOp2.src1]
							if a2:32 >u t1:32 then
								res = -1
								goto .v2_done
							end
						end
						// Keep spills and the lane address in distinct slots of the reported scratch window.
						vs1:32 = mem32[stack + frame.used_hw]
						vs1:32 += RDNA_V0_BASE
						a0 := ctx_p
						a2:32 = vs1:32
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						vs1:32 += 1
						a2:32 = vs1:32
						invoke _v2_dst_reg
						vd:32 = res:32
						t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
						if t0:32 >=u shir.SH_OP_SUBGROUP_ADD then
							a3:32 = t0:32
							a3:32 -= shir.SH_OP_SUBGROUP_ADD
							a1:32 = vd:32
							a1:32 <<= 8
							a1:32 |= vs0:32
							a2:32 = vs1:32
							a2:32 += 1
							a0 := ctx_p
							invoke wave.encode
							if res == 0 then
								res = -2
								goto .v2_done
							end
							goto .v2_subgroup_store
						end
						if t0:32 == shir.SH_OP_SUBGROUP_SHUFFLE then
							a0 := ctx_p
							a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
							vs1:32 += 1
							a2:32 = vs1:32
							invoke _v2_load_src
							// Wave32 BPERMUTE reads address bits 6:2.
							a3:32 = res:32
							a3:32 <<= 16
							a3:32 += RDNA_SRC_INT0 + 2
							a0 := ctx_p
							a1:32 = RDNA_VOP2_LSHLREV_B32
							a2:32 = vs1:32
							invoke _v2_vop2
							a0 := ctx_p
							movi @a1:32, _DS_BPERMUTE_B32
							a2:32 = vd:32
							a2:32 <<= 24
							vs0:32 <<= 8
							a2:32 |= vs0:32
							a2:32 |= vs1:32
							invoke _v2_push2
							a0 := ctx_p
							movi @a1:32, RDNA_S_WAITCNT_LGKM0
							invoke _v2_push
							goto .v2_subgroup_store
						end
						if t0:32 == shir.SH_OP_SUBGROUP_BROADCAST_FIRST then
							movi @a1:32, _READFIRSTLANE_VCC
						else
							vs0:32 <<= 9
							movi @a1:32, _VOPC_NE_U32_ZERO
						end
						a1:32 |= vs0:32
						a0 := ctx_p
						invoke _v2_push
						t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
						if t0:32 == shir.SH_OP_SUBGROUP_COUNT then
							movi @a1:32, _VOP3_BCNT_U32_B32
							goto .v2_subgroup_vop3
						elseif t0:32 == shir.SH_OP_SUBGROUP_EXCLUSIVE_COUNT then
							movi @a1:32, _VOP3_MBCNT_LO_U32_B32
							.v2_subgroup_vop3:
							a1:32 |= vd:32
							movi @a2:32, _VOP3_SRC_VCC_ZERO
							a0 := ctx_p
							invoke _v2_push2
						else
							a0 := ctx_p
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = vd:32
							a3:32 = RDNA_SGPR_VCC_LO
							invoke _v2_vop1
						end
						.v2_subgroup_store:
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = vd:32
						invoke _v2_store_dst
					else
						// Explicit error (-3) on unsupported opcode — NEVER emit silent NOP!
						res = -3
						goto .v2_done
					end

					.v2_next:
					t0:32 = mem32[ctx_p + RdnaV2Ctx.err]
					if t0:32 ~= 0 then
						res = -2
						goto .v2_done
					end
					t0 = mem64[stack + frame.op_idx]
					t0 += 1
					mem64[stack + frame.op_idx] = t0
					t1 = mem64[stack + frame.op_cnt]
				until t0 >=u t1

				// Pad code stream to 64-dword (256-byte) RDNA hardware alignment
				repeat
					t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
					t1 = t0
					t1 &= RDNA_CODE_ALIGN_DW - 1
					if t1 == 0 then
						break
					end
					a0 := ctx_p
					movi @a1:32, RDNA_S_NOP_0
					invoke _v2_push
					t0:32 = mem32[ctx_p + RdnaV2Ctx.err]
					if t0:32 ~= 0 then
						res = -2
						goto .v2_done
					end
					t0 = 0
				until t0 ~= 0

				// Populate ShaderArtifact
				a0 = mem64[stack + frame.art_p]
				t0 = mem64[ctx_p + RdnaV2Ctx.out_cnt]
				t1 = t0
				t1 <<= 2                        // code_bytes
				mem64[a0 + shir.ShaderArtifact.code_bytes] = t1
				mem32[a0 + shir.ShaderArtifact.instr_units] = t0:32
				a1:32 = 256                     // SCR0 uses hardcoded v244..v252
				mem32[a0 + shir.ShaderArtifact.full_regs] = a1:32
				a2 = mem64[stack + frame.ir2_p]
				a1:32 = mem32[a2 + shir.ShaderIr2.shared_bytes]
				if a1:32 ~= 0 then
					a1:32 += 511
					a1:32 >>= 9
				end
				mem32[a0 + shir.ShaderArtifact.const_vec4s] = a1:32
				a1:32 = 0
				mem32[a0 + shir.ShaderArtifact.buf_cbase] = a1:32
				a1:32 = 2                       // s[2:3] = push_const_va
				mem32[a0 + shir.ShaderArtifact.user_cbase] = a1:32
				a1:32 = mem32[a2 + shir.ShaderIr2.cf_max_depth]
				a1:32 &= 0x7f
				a3:32 = mem16[a2 + shir.ShaderIr2.stage]
				a3:32 <<= 8
				a1:32 |= a3:32
				a3:32 = mem32[stack + frame.num_sp]
				if a3:32 ~= 0 then
					a1:32 |= 1 << 16            // bit 16 = spilled
				end
				mem32[a0 + shir.ShaderArtifact.flags] = a1:32
				res := t1
				.v2_done:
			end
			ret
		end

	end
end
