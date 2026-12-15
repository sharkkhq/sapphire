// std/gpu/amd/rdna.asm — Layer 1: AMD RDNA 2 (GFX10.3 / gfx1030) & RDNA 3 (GFX11 / gfx1100) Wave32 ISA Lowering Backend
// Dependencies: Layer 1 (std/gpu/shader_ir.asm). Zero OS/kernel dependencies, 0 bytes on import.
//
// Lowers backend-agnostic compute/vertex/fragment ShaderIr into native 32/64-bit AMD RDNA 2/3 Wave32 machine code:
//   - v0..v2             : hardware local_id.x/y/z (TIDIG_COMP_CNT = 2)
//   - v4..v19 (or v4..v35): portable virtual registers v0..v15 (or v0..v31 when high vregs used)
//   - v20..v23 (or v36..v39): internal scratch VGPRs (64-bit global VA pair + temp)
//   - Compute SGPRs      : s[0:7] = buf0..3 (or s[6:7] = tex_table when sample2d used, max 3 bufs),
//                          s[8:15] = u0..u7 (USER_SGPR = 16), s[16:18] = wg_id.x/y/z
//   - Vertex SGPRs       : s[0:1] = vb_va, s2 = vb_stride, s[4:5] = vs_unif_va, s[6:7] = tex_table,
//                          s[8:15] = buf0..3 (USER_SGPR = 16), s[56:63]/s[64:67] = T#/S#
//   - Fragment SGPRs     : s[0:1] = tex_table, s[2:3] = buf0, s[4:5] = fs_unif_va;
//                          num_bufs <= 1: USER_SGPR = 6, s6 = prim_mask, s7 = exec_save, s[8:19] = T#/S#;
//                          num_bufs >= 2: USER_SGPR = 12, s[6:11] = buf1..3, s12 = prim_mask, s13 = exec_save, s[56:67] = T#/S#
//   - s20..s51           : 32-deep Wave32 exec_lo control-flow save stack (zero memory spills)
//   - s52                : dedicated FS WQM exec_lo scratch around global stores/atomics
//
// All instruction encodings are verified bit-for-bit against `llvm-mc -triple=amdgcn-amd-amdhsa -mcpu=gfx1030` and `-mcpu=gfx1100`.
// All routines are contract-verified by sapphire advise --contracts on both aapcs64 and sysv_x64.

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
RDNA_VOP1_CVT_F32_I32 = 0x05
RDNA_VOP1_CVT_F32_U32 = 0x06
RDNA_VOP1_CVT_U32_F32 = 0x07
RDNA_VOP1_CVT_I32_F32 = 0x08
RDNA_VOP1_CVT_F32_F16 = 0x0b
RDNA_VOP1_CVT_F32_UBYTE0 = 0x11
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
RDNA_VOP2_MIN_F32      = 0x0f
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
RDNA_CF_IF         = 1
RDNA_CF_IF_ELSE    = 2
RDNA_CF_WHILE_HDR  = 3
RDNA_CF_WHILE_COND = 4

// ---- Internal u32 Output Stream (48 bytes) ----
struct RdnaOut
	base:      u64
	count:     u64
	cap:       u64
	gen:       u64                  // RDNA_GEN_2 (10) or RDNA_GEN_3 (11)
	prov:      u64                  // optional shir.ShaderProvSink* (0 if none)
	cur_op:    u32                  // current ShaderIrOp index or SHPROV_NONE
	cur_flags: u32                  // current SHPROV_FLG_*
end
assert RdnaOut.SIZE == 48

// ---- Internal Deferred VMEM/LGKM Scoreboard (32 bytes, indexed by portable vreg 0..127) ----
struct RdnaSb
	vm_lo:   u64
	vm_hi:   u64
	lgkm_lo: u64
	lgkm_hi: u64
end
assert RdnaSb.SIZE == 32

// ---- ShaderIr v2 Unbounded Lowering Context (64 bytes, caller-stack owned) ----
RDNA_V2_HW_AVAIL = 240          // v4..v243 (240 coalesced physical VGPRs)
RDNA_V2_SCR0     = 244          // v244..v251 (8 internal scratch/spill VGPRs)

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

// ============================================================================
// Machine-Checkable Contracts & Portable Implementation
// ============================================================================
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

	if_abi win64
	else

		contract push_word
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg2, abi.arg3, abi.arg4, flags
			stack_max 0
			stack_net 0
		end

		contract push2
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg3, abi.arg4, abi.arg5, flags
			stack_max 0
			stack_net 0
		end

		contract push_pair
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg3, abi.arg4, abi.arg5, flags
			stack_max 0
			stack_net 0
		end

		contract reg_push
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   none
			clobbers  abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract enc_vop1
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_vop2
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, flags
			stack_max 0
			stack_net 0
		end

		contract enc_vop3
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0, abi.ret1
			clobbers  abi.arg1, abi.arg2, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract enc_vcmp
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract inline_imm
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, flags
			stack_max 0
			stack_net 0
		end

		contract emit_mov_imm
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 48
			stack_net 0
		end

		contract _buf_sgpr_pair
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract _emit_fs_wqm_mask
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
			stack_max 0
			stack_net 0
		end

		contract _emit_fs_wqm_restore
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
			stack_max 0
			stack_net 0
		end

		contract _sb_set_bit
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _sb_hit_vreg
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _sb_flush
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _sb_pre_op
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 48
			stack_net 0
		end

		contract patch_branch
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg3, abi.arg4, abi.arg5, flags
			stack_max 0
			stack_net 0
		end

		contract lower_with_prov
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 576
			stack_net 0
		end

		contract lower_gen
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 576
			stack_net 0
		end

		contract lower
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 576
			stack_net 0
		end

		contract lower_rdna3
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
			stack_max 576
			stack_net 0
		end

	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=4

	if_abi win64
	else

		// push_word(arg0=RdnaOut*, arg1=dword) -> ret0=1 ok / 0 overflow
		push_word:
			do
				let out_p @ abi.arg0, dw @ abi.arg1
				let cnt @ abi.arg2, tmp @ abi.arg3, ptr @ abi.arg4, res @ abi.ret0
				cnt = mem64[out_p + RdnaOut.count]
				tmp = mem64[out_p + RdnaOut.cap]
				if cnt >=u tmp then
					res = 0
					ret
				end
				ptr = mem64[out_p + RdnaOut.base]
				mem32[ptr + cnt * 4] = dw:32
				cnt += 1
				mem64[out_p + RdnaOut.count] = cnt
				tmp = mem64[out_p + RdnaOut.prov]
				if tmp ~= 0 then
					ptr = mem64[tmp + shir.ShaderProvSink.rec_cnt]
					cnt = mem64[tmp + shir.ShaderProvSink.rec_cap]
					if ptr <u cnt then
						cnt = mem64[tmp + shir.ShaderProvSink.recs]
						if cnt ~= 0 then
							ptr += 1
							mem64[tmp + shir.ShaderProvSink.rec_cnt] = ptr
							ptr -= 1
							ptr <<= 4
							cnt += ptr
							tmp = mem64[out_p + RdnaOut.count]
							tmp -= 1
							tmp:32 <<= 2
							mem32[cnt + shir.ShaderProvRec.byte_off] = tmp:32
							ptr:32 = 4
							mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
							tmp = mem64[out_p + RdnaOut.cur_op]
							mem64[cnt + shir.ShaderProvRec.ir_op_idx] = tmp
						end
					end
				end
				res = 1
				ret
			end

		// push2(arg0=RdnaOut*, arg1=lo, arg2=hi) -> ret0=1 ok / 0 overflow
		// Emits one 8-byte (2-dword) instruction.
		push2:
			do
				let out_p @ abi.arg0, lo @ abi.arg1, hi @ abi.arg2
				let cnt @ abi.arg3, next_cnt @ abi.arg4, ptr @ abi.arg5, res @ abi.ret0
				cnt = mem64[out_p + RdnaOut.count]
				next_cnt = cnt
				next_cnt += 2
				ptr = mem64[out_p + RdnaOut.cap]
				if next_cnt >u ptr then
					res = 0
					ret
				end
				ptr = mem64[out_p + RdnaOut.base]
				mem32[ptr + cnt * 4] = lo:32
				cnt += 1
				mem32[ptr + cnt * 4] = hi:32
				mem64[out_p + RdnaOut.count] = next_cnt
				next_cnt = mem64[out_p + RdnaOut.prov]
				if next_cnt ~= 0 then
					ptr = mem64[next_cnt + shir.ShaderProvSink.rec_cnt]
					cnt = mem64[next_cnt + shir.ShaderProvSink.rec_cap]
					if ptr <u cnt then
						cnt = mem64[next_cnt + shir.ShaderProvSink.recs]
						if cnt ~= 0 then
							ptr += 1
							mem64[next_cnt + shir.ShaderProvSink.rec_cnt] = ptr
							ptr -= 1
							ptr <<= 4
							cnt += ptr
							next_cnt = mem64[out_p + RdnaOut.count]
							next_cnt -= 2
							next_cnt:32 <<= 2
							mem32[cnt + shir.ShaderProvRec.byte_off] = next_cnt:32
							ptr:32 = 8
							mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
							next_cnt = mem64[out_p + RdnaOut.cur_op]
							mem64[cnt + shir.ShaderProvRec.ir_op_idx] = next_cnt
						end
					end
				end
				res = 1
				ret
			end

		// push_pair(arg0=RdnaOut*, arg1=insn0, arg2=insn1) -> ret0=1 ok / 0 overflow
		// Emits two consecutive 4-byte instructions with distinct provenance entries.
		push_pair:
			do
				let out_p @ abi.arg0, insn0 @ abi.arg1, insn1 @ abi.arg2
				let cnt @ abi.arg3, next_cnt @ abi.arg4, ptr @ abi.arg5, res @ abi.ret0
				cnt = mem64[out_p + RdnaOut.count]
				next_cnt = cnt
				next_cnt += 2
				ptr = mem64[out_p + RdnaOut.cap]
				if next_cnt >u ptr then
					res = 0
					ret
				end
				ptr = mem64[out_p + RdnaOut.base]
				mem32[ptr + cnt * 4] = insn0:32
				cnt += 1
				mem32[ptr + cnt * 4] = insn1:32
				mem64[out_p + RdnaOut.count] = next_cnt
				next_cnt = mem64[out_p + RdnaOut.prov]
				if next_cnt ~= 0 then
					ptr = mem64[next_cnt + shir.ShaderProvSink.rec_cnt]
					cnt = ptr
					cnt += 2
					ptr = mem64[next_cnt + shir.ShaderProvSink.rec_cap]
					if cnt <=u ptr then
						ptr = mem64[next_cnt + shir.ShaderProvSink.recs]
						if ptr ~= 0 then
							mem64[next_cnt + shir.ShaderProvSink.rec_cnt] = cnt
							cnt -= 2
							cnt <<= 4
							cnt += ptr
							next_cnt = mem64[out_p + RdnaOut.count]
							next_cnt -= 2
							next_cnt:32 <<= 2
							ptr:32 = 4
							mem32[cnt + shir.ShaderProvRec.byte_off] = next_cnt:32
							mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
							next_cnt:32 += 4
							mem32[cnt + 16 + shir.ShaderProvRec.byte_off] = next_cnt:32
							mem32[cnt + 16 + shir.ShaderProvRec.byte_len] = ptr:32
							next_cnt = mem64[out_p + RdnaOut.cur_op]
							mem64[cnt + shir.ShaderProvRec.ir_op_idx] = next_cnt
							mem64[cnt + 16 + shir.ShaderProvRec.ir_op_idx] = next_cnt
						end
					end
				end
				res = 1
				ret
			end

		// reg_push(arg0=ShaderProvSink*, arg1=start_off, arg2=end_off, arg3=vreg|(cls<<16)|(flg<<24), arg4=hw_reg)
		reg_push:
			do
				let sink @ abi.arg0, start_off @ abi.arg1, end_off @ abi.arg2, packed_v @ abi.arg3, hw_reg @ abi.arg4
				let reg_ptr @ abi.arg5, cnt @ abi.t0, tmp @ abi.t1
				if sink == 0 then
					ret
				end
				reg_ptr = mem64[sink + shir.ShaderProvSink.regs]
				if reg_ptr == 0 then
					ret
				end
				cnt = mem64[sink + shir.ShaderProvSink.reg_cnt]
				tmp = mem64[sink + shir.ShaderProvSink.reg_cap]
				if cnt >=u tmp then
					ret
				end
				tmp = cnt
				tmp <<= 4
				reg_ptr += tmp
				mem32[reg_ptr + shir.ShaderRegRec.start_off] = start_off:32
				mem32[reg_ptr + shir.ShaderRegRec.end_off] = end_off:32
				mem32[reg_ptr + shir.ShaderRegRec.vreg] = packed_v:32
				mem32[reg_ptr + shir.ShaderRegRec.hw_reg] = hw_reg:32
				cnt += 1
				mem64[sink + shir.ShaderProvSink.reg_cnt] = cnt
				ret
			end

		// enc_vop1(arg0=op, arg1=vdst, arg2=src0_9bit) -> ret0=dword
		// 0x7e000000 | ((vdst & 0xff) << 17) | ((op & 0xff) << 9) | (src0 & 0x1ff)
		enc_vop1:
			do
				let op @ abi.arg0, vdst @ abi.arg1, src0 @ abi.arg2, res @ abi.ret0
				res:32 = op:32
				res:32 &= 0xff
				res:32 <<= 9
				vdst:32 &= 0xff
				vdst:32 <<= 17
				res:32 |= vdst:32
				src0:32 &= 0x1ff
				res:32 |= src0:32
				res:32 |= 0x7e000000
				ret
			end

		// enc_vop2(arg0=op, arg1=vdst, arg2=src0_9bit, arg3=vsrc1) -> ret0=dword
		// ((op & 0x3f) << 25) | ((vdst & 0xff) << 17) | ((vsrc1 & 0xff) << 9) | (src0 & 0x1ff)
		enc_vop2:
			do
				let op @ abi.arg0, vdst @ abi.arg1, src0 @ abi.arg2, vsrc1 @ abi.arg3, res @ abi.ret0
				res:32 = op:32
				res:32 &= 0x3f
				res:32 <<= 25
				vdst:32 &= 0xff
				vdst:32 <<= 17
				res:32 |= vdst:32
				vsrc1:32 &= 0xff
				vsrc1:32 <<= 9
				res:32 |= vsrc1:32
				src0:32 &= 0x1ff
				res:32 |= src0:32
				ret
			end

		// enc_vop3(arg0=op10, arg1=vdst, arg2=sdst, arg3=src0_9, arg4=src1_9, arg5=src2_9) -> (ret0=lo, ret1=hi)
		// lo = 0xd4000000 | ((op10 & 0x3ff) << 16) | ((sdst & 0x7f) << 8) | (vdst & 0xff)
		// hi = ((src2 & 0x1ff) << 18) | ((src1 & 0x1ff) << 9) | (src0 & 0x1ff)
		enc_vop3:
			do
				let op10 @ abi.arg0, vdst @ abi.arg1, sdst @ abi.arg2
				let src0 @ abi.arg3, src1 @ abi.arg4, src2 @ abi.arg5
				let lo @ abi.t0, hi @ abi.t1, res0 @ abi.ret0, res1 @ abi.ret1
				lo:32 = op10:32
				lo:32 &= 0x3ff
				lo:32 <<= 16
				vdst:32 &= 0xff
				lo:32 |= vdst:32
				sdst:32 &= 0x7f
				sdst:32 <<= 8
				lo:32 |= sdst:32
				movi @hi:32, 0xd4000000
				lo:32 |= hi:32
				hi:32 = src0:32
				hi:32 &= 0x1ff
				src1:32 &= 0x1ff
				src1:32 <<= 9
				hi:32 |= src1:32
				src2:32 &= 0x1ff
				src2:32 <<= 18
				hi:32 |= src2:32
				res0:32 = lo:32
				res1:32 = hi:32
				ret
			end

		// enc_vcmp(arg0=cmp_op(0..5), arg1=cmptype(0=u32,1=f32,2=s32), arg2=vA, arg3=vB, arg4=gen) -> ret0=VOPC dword
		// Encodes GFX10/GFX11 Wave32 v_cmp_*_e32 vcc_lo, vA, vB:
		//   0x7c000000 | (opc8 << 17) | ((vB & 0xff) << 9) | (0x100 + (vA & 0xff))
		enc_vcmp:
			do
				let cmp_op @ abi.arg0, cmptype @ abi.arg1, va @ abi.arg2, vb @ abi.arg3, gen @ abi.arg4
				let base_op @ abi.arg5, sub_op @ abi.t0, res @ abi.ret0
				match cmp_op
					when 0 then
						sub_op:32 = 1               // LT
					when shir.SH_CMP_LE then
						sub_op:32 = 3               // LE
					when shir.SH_CMP_GT then
						sub_op:32 = 4               // GT
					when shir.SH_CMP_GE then
						sub_op:32 = 6               // GE
					when shir.SH_CMP_EQ then
						sub_op:32 = 2               // EQ
					else
						sub_op:32 = 5
						if cmptype:32 == shir.SH_CMPTYPE_F32 then
							sub_op:32 = 13
						end
				end
				// Base opcode by cmptype & gen:
				//   GFX10: u32=0xc0, s32=0x80, f32=0x00
				//   GFX11: u32=0x48, s32=0x40, f32=0x10
				if gen:32 == RDNA_GEN_3 then
					match cmptype
						when shir.SH_CMPTYPE_U32 then
							base_op:32 = 0x48
						when shir.SH_CMPTYPE_F32 then
							base_op:32 = 0x10
						else
							base_op:32 = 0x40
					end
				else
					match cmptype
						when shir.SH_CMPTYPE_U32 then
							base_op:32 = 0xc0
						when shir.SH_CMPTYPE_F32 then
							base_op:32 = 0x00
						else
							base_op:32 = 0x80
					end
				end
				sub_op:32 |= base_op:32         // opc8
				sub_op:32 <<= 17
				va:32 &= 0xff
				va:32 |= 0x100                  // src0 = VGPR vA
				vb:32 &= 0xff
				vb:32 <<= 9
				res:32 = sub_op:32
				res:32 |= vb:32
				res:32 |= va:32
				res:32 |= 0x7c000000
				ret
			end

		// inline_imm(arg0=imm32) -> ret0=src9 (hardware inline constant 0..64, -1..-16, +/-0.5/1/2/4, INV_2PI, or RDNA_SRC_LIT32)
		inline_imm:
			do
				let imm @ abi.arg0, tmp @ abi.arg1, res @ abi.ret0
				if imm:32 <=u 64 then
					res:32 = imm:32
					res:32 += RDNA_SRC_INT0
					ret
				end
				tmp:32 = imm:32
				tmp:32 = -tmp:32
				if tmp:32 >=u 1 then
					if tmp:32 <=u 16 then
						res:32 = tmp:32
						res:32 += 192
						ret
					end
				end
				movi @tmp:32, 0x3f000000
				if imm:32 == tmp:32 then
					res:32 = 240
					ret
				end
				movi @tmp:32, 0xbf000000
				if imm:32 == tmp:32 then
					res:32 = 241
					ret
				end
				movi @tmp:32, 0x3f800000
				if imm:32 == tmp:32 then
					res:32 = 242
					ret
				end
				movi @tmp:32, 0xbf800000
				if imm:32 == tmp:32 then
					res:32 = 243
					ret
				end
				movi @tmp:32, 0x40000000
				if imm:32 == tmp:32 then
					res:32 = 244
					ret
				end
				movi @tmp:32, 0xc0000000
				if imm:32 == tmp:32 then
					res:32 = 245
					ret
				end
				movi @tmp:32, 0x40800000
				if imm:32 == tmp:32 then
					res:32 = 246
					ret
				end
				movi @tmp:32, 0xc0800000
				if imm:32 == tmp:32 then
					res:32 = 247
					ret
				end
				movi @tmp:32, 0x3e22f983
				if imm:32 == tmp:32 then
					res:32 = RDNA_SRC_INV_2PI
					ret
				end
				res:32 = RDNA_SRC_LIT32
				ret
			end

		// emit_mov_imm(arg0=RdnaOut*, arg1=vdst, arg2=imm32) -> ret0=1 ok / 0 fail
		// Encodes RDNA 2/3 inline constants (0..64, -1..-16, +/-0.5/1.0/2.0/4.0, INV_2PI) as 4-byte VOP1!
		emit_mov_imm:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
					let out_p @ abi.s0, imm_v @ abi.s1, vdst_v @ abi.s2
					out_p = a0
					vdst_v:32 = a1:32
					imm_v:32 = a2:32
					a0:32 = imm_v:32
					invoke inline_imm
					a2:32 = res:32
					a1:32 = vdst_v:32
					a0:32 = RDNA_VOP1_MOV_B32
					if a2:32 == RDNA_SRC_LIT32 then
						invoke enc_vop1
						a1:32 = res:32
						a2:32 = imm_v:32
						a0 = out_p
						invoke push2
					else
						invoke enc_vop1
						a1:32 = res:32
						a0 = out_p
						invoke push_word
					end
				end
				ret
			end

		// _buf_sgpr_pair(arg0=stage, arg1=buf_id) -> ret0=sgpr_pair_idx(0..7) or 0xffffffff on out-of-range
		// Disjoint user-SGPR pair mapping across all stages:
		//   Compute  (0): buf 0..3 -> s[0:1], s[2:3], s[4:5], s[6:7]       (pairs 0..3)
		//   Vertex   (1): buf 0..3 -> s[8:9], s[10:11], s[12:13], s[14:15] (pairs 4..7; s[0:1]=vb, s2=stride, s[4:5]=unif, s[6:7]=tex)
		//   Fragment (2): buf 0    -> s[2:3]                               (pair 1; s[0:1]=tex, s[4:5]=unif)
		//                 buf 1..3 -> s[6:7], s[8:9], s[10:11]             (pairs 3..5; USER_SGPR=12, prim_mask=s12, exec_save=s13)
		_buf_sgpr_pair:
			do
				let st @ abi.arg0, bid @ abi.arg1, res @ abi.ret0
				if bid:32 >=u shir.BUF_MAX then
					movi @res:32, 0xffffffff
					ret
				end
				match st
					when shir.SH_STAGE_COMPUTE then
						res:32 = bid:32
					when shir.SH_STAGE_VERTEX then
						res:32 = bid:32
						res:32 += 4
					when shir.SH_STAGE_FRAGMENT then
						if bid:32 == 0 then
							res:32 = 1
						else
							res:32 = bid:32
							res:32 += 2
						end
					else
						movi @res:32, 0xffffffff
				end
				ret
			end

		// _emit_fs_wqm_mask(arg0=RdnaOut*, arg1=num_bufs) -> ret0=1 ok / 0 fail
		// Emits `s_and_saveexec_b32 s52, s7` (num_bufs <= 1) or `s_and_saveexec_b32 s52, s13` (num_bufs > 1)
		// to disable WQM helper pixels around FS global stores and atomics.
		_emit_fs_wqm_mask:
			do
				let out_p @ abi.arg0, nbuf @ abi.arg1, gen @ abi.t0
				gen = mem64[out_p + RdnaOut.gen]
				if nbuf:32 >u 1 then
					if gen:32 == RDNA_GEN_3 then
						movi @nbuf:32, RDNA3_S_AND_SAVEEXEC_WQM_13
					else
						movi @nbuf:32, RDNA_S_AND_SAVEEXEC_WQM_13
					end
				else
					if gen:32 == RDNA_GEN_3 then
						movi @nbuf:32, RDNA3_S_AND_SAVEEXEC_WQM_7
					else
						movi @nbuf:32, RDNA_S_AND_SAVEEXEC_WQM_7
					end
				end
				tail_invoke push_word
			end

		// _emit_fs_wqm_restore(arg0=RdnaOut*) -> ret0=1 ok / 0 fail
		// Emits `s_mov_b32 exec_lo, s52` to restore WQM exec_lo after FS global store/atomic.
		_emit_fs_wqm_restore:
			do
				let out_p @ abi.arg0, dw @ abi.arg1, gen @ abi.t0
				gen = mem64[out_p + RdnaOut.gen]
				if gen:32 == RDNA_GEN_3 then
					movi @dw:32, RDNA3_S_RESTORE_EXEC_WQM
				else
					movi @dw:32, RDNA_S_RESTORE_EXEC_WQM
				end
				tail_invoke push_word
			end

		// _sb_set_bit(arg0=RdnaSb*, arg1=bank_off(0=vm, 16=lgkm), arg2=vreg)
		_sb_set_bit:
			do
				let sb_p @ abi.arg0, off @ abi.arg1, vr @ abi.arg2
				let mask @ abi.t0, tmp @ abi.t1
				if vr:32 >=u shir.VREG_MAX then
					ret
				end
				if vr:32 >=u 64 then
					off += 8
					vr:32 -= 64
				end
				sb_p += off
				mask = 1
				tmp:32 = vr:32
				tmp:32 &= 32
				if tmp:32 ~= 0 then
					mask <<= 32
				end
				tmp:32 = vr:32
				tmp:32 &= 16
				if tmp:32 ~= 0 then
					mask <<= 16
				end
				tmp:32 = vr:32
				tmp:32 &= 8
				if tmp:32 ~= 0 then
					mask <<= 8
				end
				tmp:32 = vr:32
				tmp:32 &= 4
				if tmp:32 ~= 0 then
					mask <<= 4
				end
				tmp:32 = vr:32
				tmp:32 &= 2
				if tmp:32 ~= 0 then
					mask <<= 2
				end
				tmp:32 = vr:32
				tmp:32 &= 1
				if tmp:32 ~= 0 then
					mask <<= 1
				end
				tmp = mem64[sb_p]
				tmp |= mask
				mem64[sb_p] = tmp
				ret
			end

		// _sb_hit_vreg(arg0=RdnaSb*, arg1=vreg) -> ret0 = bit0(vm_hit) | bit1(lgkm_hit)
		_sb_hit_vreg:
			do
				let sb_p @ abi.arg0, vr @ abi.arg1, res @ abi.ret0
				let mask @ abi.arg2, tmp @ abi.t0, cur @ abi.t1
				if vr:32 >=u shir.VREG_MAX then
					res = 0
					ret
				end
				if vr:32 >=u 64 then
					sb_p += 8
					vr:32 -= 64
				end
				mask = 1
				tmp:32 = vr:32
				tmp:32 &= 32
				if tmp:32 ~= 0 then
					mask <<= 32
				end
				tmp:32 = vr:32
				tmp:32 &= 16
				if tmp:32 ~= 0 then
					mask <<= 16
				end
				tmp:32 = vr:32
				tmp:32 &= 8
				if tmp:32 ~= 0 then
					mask <<= 8
				end
				tmp:32 = vr:32
				tmp:32 &= 4
				if tmp:32 ~= 0 then
					mask <<= 4
				end
				tmp:32 = vr:32
				tmp:32 &= 2
				if tmp:32 ~= 0 then
					mask <<= 2
				end
				tmp:32 = vr:32
				tmp:32 &= 1
				if tmp:32 ~= 0 then
					mask <<= 1
				end
				tmp = 0
				cur = mem64[sb_p + RdnaSb.vm_lo]
				cur &= mask
				if cur ~= 0 then
					tmp:32 |= 1
				end
				cur = mem64[sb_p + RdnaSb.lgkm_lo]
				cur &= mask
				if cur ~= 0 then
					tmp:32 |= 2
				end
				res:32 = tmp:32
				ret
			end

		// _sb_flush(arg0=RdnaOut*, arg1=RdnaSb*, arg2=req_bits(bit0=vm, bit1=lgkm)) -> ret0=1 ok / 0 fail
		_sb_flush:
			do
				let out_p @ abi.arg0, sb_p @ abi.arg1, req @ abi.arg2
				let do_vm @ abi.arg3, do_lgkm @ abi.arg4, gen @ abi.arg5
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				do_vm = 0
				t0:32 = req:32
				t0:32 &= 1
				if t0:32 ~= 0 then
					t0 = mem64[sb_p + RdnaSb.vm_lo]
					t1 = mem64[sb_p + RdnaSb.vm_hi]
					t0 |= t1
					if t0 ~= 0 then
						do_vm = 1
						t0 = 0
						mem64[sb_p + RdnaSb.vm_lo] = t0
						mem64[sb_p + RdnaSb.vm_hi] = t0
					end
				end
				do_lgkm = 0
				t0:32 = req:32
				t0:32 &= 2
				if t0:32 ~= 0 then
					t0 = mem64[sb_p + RdnaSb.lgkm_lo]
					t1 = mem64[sb_p + RdnaSb.lgkm_hi]
					t0 |= t1
					if t0 ~= 0 then
						do_lgkm = 1
						t0 = 0
						mem64[sb_p + RdnaSb.lgkm_lo] = t0
						mem64[sb_p + RdnaSb.lgkm_hi] = t0
					end
				end
				if do_vm == 0 then
					if do_lgkm == 0 then
						res = 1
						ret
					end
				end
				gen = mem64[out_p + RdnaOut.gen]
				if do_vm ~= 0 then
					if do_lgkm ~= 0 then
						if gen:32 == RDNA_GEN_3 then
							movi @sb_p:32, RDNA3_S_WAITCNT_ALL
						else
							movi @sb_p:32, RDNA_S_WAITCNT_ALL
						end
					else
						if gen:32 == RDNA_GEN_3 then
							movi @sb_p:32, RDNA3_S_WAITCNT_VM0
						else
							movi @sb_p:32, RDNA_S_WAITCNT_VM0
						end
					end
				else
					if gen:32 == RDNA_GEN_3 then
						movi @sb_p:32, RDNA3_S_WAITCNT_LGKM0
					else
						movi @sb_p:32, RDNA_S_WAITCNT_LGKM0
					end
				end
				tail_invoke push_word
			end

		// _sb_pre_op(arg0=RdnaOut*, arg1=RdnaSb*, arg2=ShaderIrOp*, arg3=stage) -> ret0=1 ok / 0 fail
		// Flushes pending VMEM/LGKM loads before any RAW read, WAW overwrite, store, atomic, or CFG boundary.
		_sb_pre_op:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let t0 @ abi.t0, res0 @ abi.ret0
					let out_p @ abi.s0, sb_p @ abi.s1, op_p @ abi.s2, need @ abi.s3
					out_p = a0
					sb_p = a1
					op_p = a2
					need = 0
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					match t0
						when shir.SH_OP_SHARED_BYTES, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID then
							res0 = 1
							goto .done
						when shir.SH_OP_BARRIER then
							t0 = 0
							mem64[sb_p + RdnaSb.vm_lo] = t0
							mem64[sb_p + RdnaSb.vm_hi] = t0
							mem64[sb_p + RdnaSb.lgkm_lo] = t0
							mem64[sb_p + RdnaSb.lgkm_hi] = t0
							res0 = 1
							goto .done
						when shir.SH_OP_END then
							if a3:32 == shir.SH_STAGE_COMPUTE then
								t0 = 0
								mem64[sb_p + RdnaSb.vm_lo] = t0
								mem64[sb_p + RdnaSb.vm_hi] = t0
								mem64[sb_p + RdnaSb.lgkm_lo] = t0
								mem64[sb_p + RdnaSb.lgkm_hi] = t0
								res0 = 1
								goto .done
							end
							need = 3
							goto .do_flush
						when shir.SH_OP_STORE_U32, shir.SH_OP_STORE_SHARED_U32, shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_ADD_F32, shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_IF, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_COND, shir.SH_OP_WHILE_END then
							need = 3
							goto .do_flush
						when shir.SH_OP_MOV_IMM, shir.SH_OP_MOV_UNIFORM, shir.SH_OP_MOV_SYS, shir.SH_OP_BARY_F goto .chk_dst
						when shir.SH_OP_LOAD_U32 then
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
							invoke _sb_hit_vreg
							need:32 |= res0:32
							goto .chk_dst
						when shir.SH_OP_SAMPLE_TEX2D then
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.src0]
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.dst]
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.dst]
							a1:32 += 1
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.dst]
							a1:32 += 2
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.dst]
							a1:32 += 3
							invoke _sb_hit_vreg
							need:32 |= res0:32
							goto .do_flush
						when shir.SH_OP_FMA, shir.SH_OP_FNMA, shir.SH_OP_SELECT then
							a0 = sb_p
							a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
							invoke _sb_hit_vreg
							need:32 |= res0:32
							goto .chk_s0_s1_dst
						when shir.SH_OP_PACK_UNORM4X8_F32 then
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.src0]
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.src0]
							a1:32 += 1
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.src0]
							a1:32 += 2
							invoke _sb_hit_vreg
							need:32 |= res0:32
							a0 = sb_p
							a1:32 = mem8[op_p + shir.ShaderIrOp.src0]
							a1:32 += 3
							invoke _sb_hit_vreg
							need:32 |= res0:32
							goto .chk_dst
						when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_PACK_F16, shir.SH_OP_CMP, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 goto .chk_s0_s1_dst
						when shir.SH_OP_MOV_REG, shir.SH_OP_SHL_U32_IMM, shir.SH_OP_SHR_U32_IMM, shir.SH_OP_SHR_S32_IMM, shir.SH_OP_ADD_U32_IMM, shir.SH_OP_AND_U32_IMM, shir.SH_OP_OR_U32_IMM, shir.SH_OP_FNEG, shir.SH_OP_FABS, shir.SH_OP_FSAT, shir.SH_OP_FRCP, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FFLOOR, shir.SH_OP_U32_TO_F32, shir.SH_OP_F32_TO_U32, shir.SH_OP_S32_TO_F32, shir.SH_OP_F32_TO_S32, shir.SH_OP_LOAD_SHARED_U32, shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2, shir.SH_OP_FFRACT, shir.SH_OP_F16_LO_TO_F32, shir.SH_OP_F16_HI_TO_F32, shir.SH_OP_DDX, shir.SH_OP_DDY, shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM, shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN, shir.SH_OP_BFE_U32, shir.SH_OP_UNPACK_UNORM4X8_F32 goto .chk_s0_dst
						else
							res0 = 1
							goto .done
					end
					.chk_s0_s1_dst:
					a0 = sb_p
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					invoke _sb_hit_vreg
					need:32 |= res0:32
					.chk_s0_dst:
					a0 = sb_p
					a1:32 = mem8[op_p + shir.ShaderIrOp.src0]
					invoke _sb_hit_vreg
					need:32 |= res0:32
					.chk_dst:
					a0 = sb_p
					a1:32 = mem8[op_p + shir.ShaderIrOp.dst]
					invoke _sb_hit_vreg
					need:32 |= res0:32
					.do_flush:
					if need:32 == 0 then
						res0 = 1
						goto .done
					end
					a0 = out_p
					a1 = sb_p
					a2:32 = need:32
					invoke _sb_flush
					.done:
				end
				ret
			end

		// patch_branch(arg0=RdnaOut*, arg1=branch_dw_idx, arg2=target_dw_idx) -> ret0=1 ok / 0 range error
		// Patches low 16 bits of SOPP branch at branch_dw_idx with simm16 = target - (branch + 1).
		patch_branch:
			do
				let out_p @ abi.arg0, br_idx @ abi.arg1, tgt_idx @ abi.arg2
				let rel @ abi.arg3, tmp @ abi.arg4, insn_w @ abi.arg5, res @ abi.ret0
				rel = tgt_idx
				rel -= br_idx
				rel -= 1
				tmp = -32768
				if rel <s tmp then
					res = 0
					ret
				end
				tmp = 32767
				if rel >s tmp then
					res = 0
					ret
				end
				tmp = mem64[out_p + RdnaOut.base]
				insn_w:32 = mem32[tmp + br_idx * 4]
				insn_w:32 &= 0xffff0000
				rel:32 &= 0xffff
				insn_w:32 |= rel:32
				mem32[tmp + br_idx * 4] = insn_w:32
				res = 1
				ret
			end

		// lower(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art) -> ret0=1 ok / 0 fail
		lower:
			do
				let gen @ abi.arg4, prov @ abi.arg5
				gen:32 = RDNA_GEN_2
				prov = 0
				tail_invoke lower_with_prov
			end

		// lower_rdna3(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art) -> ret0=1 ok / 0 fail
		lower_rdna3:
			do
				let gen @ abi.arg4, prov @ abi.arg5
				gen:32 = RDNA_GEN_3
				prov = 0
				tail_invoke lower_with_prov
			end

		// lower_gen(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art, arg4=gen) -> ret0=1/0
		lower_gen:
			do
				let prov @ abi.arg5
				prov = 0
				tail_invoke lower_with_prov
			end

		// lower_with_prov(arg0=ShaderIr*, arg1=u32* out_buf, arg2=out_cap_dwords, arg3=ShaderArtifact* out_art, arg4=gen, arg5=ShaderProvSink*_or_0) -> ret0=1/0
		lower_with_prov:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out: RdnaOut, sb: RdnaSb, cf_kind: u8[32], cf_idx: u32[32], cf_hdr: u32[32], lds_bytes: u64, ir_ptr: u64, art_ptr: u64, op_cnt: u64, stage: u32, vs_params: u32, max_vreg: u32, num_bufs: u32, cf_depth: u32, max_cf_depth: u32, saw_end: u32, saw_vstore: u32, mrt_cfg: u32, tmp0: u32, tmp1: u32, tmp2: u32, tmp3: u32), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
					let t0 @ abi.t0, t1 @ abi.t1, res0 @ abi.ret0, res1 @ abi.ret1
					let out_p @ abi.s0, ops_p @ abi.s1, scr0 @ abi.s2, op_idx @ abi.s3, sv0 @ abi.s4

					if a0 == 0 then
						goto .fail
					end
					if a1 == 0 then
						goto .fail
					end
					if a2 == 0 then
						goto .fail
					end
					if a3 == 0 then
						goto .fail
					end

					addr_stack @out_p, frame.out
					mem64[stack + frame.ir_ptr] = a0
					mem64[stack + frame.art_ptr] = a3
					t0:32 = a4:32
					mem64[out_p + RdnaOut.gen] = t0
					mem64[out_p + RdnaOut.prov] = a5
					movi @t0:32, shir.SHPROV_NONE
					mem32[out_p + RdnaOut.cur_op] = t0:32
					t0:32 = shir.SHPROV_FLG_GENERATED
					mem32[out_p + RdnaOut.cur_flags] = t0:32

					// Support Compute (0), Vertex (1), and Fragment (2) stages
					t0:32 = mem32[a0 + shir.ShaderIr.num_bufs]
					t1:32 = t0:32
					t1:32 >>= 8
					t1:32 &= 0xff
					if t1:32 >=u shir.SH_STAGE_COUNT then
						goto .fail
					end
					mem32[stack + frame.stage] = t1:32
					t1:32 = 1
					mem32[stack + frame.vs_params] = t1:32
					t0:32 &= 0xff
					if t0:32 >u shir.BUF_MAX then
						goto .fail
					end
					mem32[stack + frame.num_bufs] = t0:32

					ops_p = mem64[a0 + shir.ShaderIr.ops]
					t1 = mem64[a0 + shir.ShaderIr.count]
					if ops_p == 0 then
						goto .fail
					end
					if t1 == 0 then
						goto .fail
					end
					mem64[stack + frame.op_cnt] = t1

					// Init RdnaOut
					mem64[out_p + RdnaOut.base] = a1
					t0 = 0
					mem64[out_p + RdnaOut.count] = t0
					mem64[out_p + RdnaOut.cap] = a2
					mem64[stack + frame.lds_bytes] = t0
					mem32[stack + frame.mrt_cfg] = t0:32

					// Pre-scan: find max referenced virtual register (0..95) to select tightest VGPR tier
					scr0:32 = 0
					op_idx = 0
					a0 = t1
					.prescan:
					if op_idx >=u a0 then
						goto .ps_done
					end
					a1 = op_idx
					a1 <<= 3
					a1 += ops_p
					a2:32 = mem8[a1 + shir.ShaderIrOp.op]
					a3:32 = mem8[a1 + shir.ShaderIrOp.dst]
					a4:32 = mem8[a1 + shir.ShaderIrOp.src0]
					a5:32 = mem8[a1 + shir.ShaderIrOp.src1]
					match a2
						when 0, shir.SH_OP_BARRIER, shir.SH_OP_SHARED_BYTES, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_END goto .ps_nx
						when shir.SH_OP_FS_OUT then
							t0:32 = mem32[stack + frame.stage]
							if t0:32 ~= shir.SH_STAGE_FRAGMENT then
								goto .fail
							end
							if a3:32 >=u shir.SH_MRT_MAX then
								goto .fail
							end
							if a4:32 >=u shir.SH_MRT_FMT_COUNT then
								goto .fail
							end
							match a3
								when 1 then
									t0:32 = 2
								when 2 then
									t0:32 = 4
								when 3 then
									t0:32 = 8
								else
									t0:32 = 1
							end
							t1:32 = mem32[stack + frame.mrt_cfg]
							a5:32 = t1:32
							a5:32 &= t0:32
							if a5:32 ~= 0 then
								goto .fail          // duplicate MRT slot!
							end
							t1:32 |= t0:32
							// Pack format nibble at bit (8 + 4*mrt_idx)
							a5:32 = a4:32
							a5:32 <<= 8
							match a3
								when 1 then
									a5:32 <<= 4
								when 2 then
									a5:32 <<= 8
								when 3 then
									a5:32 <<= 12
							end
							t1:32 |= a5:32
							mem32[stack + frame.mrt_cfg] = t1:32
							t0:32 = a3:32
							t0:32 <<= 2
							if a4:32 ~= shir.SH_MRT_FMT_R32U then
								t0:32 += 3
							end
							if t0:32 >u scr0:32 then
								scr0:32 = t0:32
							end
							goto .ps_nx
						when shir.SH_OP_VS_EXPORT_PRIM_ID then
							t0:32 = mem32[stack + frame.stage]
							if t0:32 ~= shir.SH_STAGE_VERTEX then
								goto .fail
							end
							t1:32 = mem32[stack + frame.mrt_cfg]
							t1:32 |= 0x01000000
							mem32[stack + frame.mrt_cfg] = t1:32
							goto .ps_nx
						when shir.SH_OP_STORE_U32, shir.SH_OP_STORE_SHARED_U32, shir.SH_OP_IF, shir.SH_OP_WHILE_COND goto .ps_chk_s01
					end
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_VERTEX then
						if a3:32 >=u 12 then
							if a3:32 <u 20 then
								t0:32 = 2
								if a3:32 >=u 16 then
									t0:32 = 3
								end
								t1:32 = mem32[stack + frame.vs_params]
								if t0:32 >u t1:32 then
									mem32[stack + frame.vs_params] = t0:32
								end
							end
						end
					end
					t0:32 = a3:32
					if a2:32 == shir.SH_OP_SAMPLE_TEX2D then
						t0:32 += 3
					end
					if t0:32 >u scr0:32 then
						scr0:32 = t0:32
					end
					.ps_chk_s01:
					match a2
						when shir.SH_OP_MOV_IMM, shir.SH_OP_MOV_UNIFORM, shir.SH_OP_MOV_SYS, shir.SH_OP_BARY_F goto .ps_nx
						when shir.SH_OP_LOAD_U32 goto .ps_chk_s1
					end
					if a4:32 >u scr0:32 then
						scr0:32 = a4:32
					end
					match a2
						when shir.SH_OP_PACK_UNORM4X8_F32 then
							t0:32 = a4:32
							t0:32 += 3
							if t0:32 >u scr0:32 then
								scr0:32 = t0:32
							end
							goto .ps_nx
						when shir.SH_OP_FMA, shir.SH_OP_FNMA, shir.SH_OP_SELECT goto .ps_chk_fma
						when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_STORE_U32, shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_IF, shir.SH_OP_WHILE_COND, shir.SH_OP_STORE_SHARED_U32, shir.SH_OP_SAMPLE_TEX2D, shir.SH_OP_PACK_F16, shir.SH_OP_CMP, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK, shir.SH_OP_ATOMIC_ADD_F32, shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 goto .ps_chk_s1
						when shir.SH_OP_ATOMIC_CAS_U32 then
							if a5:32 >u scr0:32 then
								scr0:32 = a5:32
							end
							t0:32 = mem32[a1 + shir.ShaderIrOp.imm32]
							t0:32 &= 0xff
							if t0:32 >u scr0:32 then
								scr0:32 = t0:32
							end
							goto .ps_nx
						else
							goto .ps_nx
					end
					.ps_chk_s1:
					if a5:32 >u scr0:32 then
						scr0:32 = a5:32
					end
					goto .ps_nx
					.ps_chk_fma:
					if a5:32 >u scr0:32 then
						scr0:32 = a5:32
					end
					t0:32 = mem32[a1 + shir.ShaderIrOp.imm32]
					if t0:32 >u scr0:32 then
						scr0:32 = t0:32
					end
					.ps_nx:
					op_idx += 1
					goto .prescan
					.ps_done:
					mem32[stack + frame.max_vreg] = scr0:32
					if scr0:32 <u 16 then
						scr0:32 = RDNA_SCR0_LO
					else
						if scr0:32 <u 32 then
							scr0:32 = RDNA_SCR0_HI
						else
							scr0:32 += 16
							scr0:32 &= ~7
							scr0:32 -= 4
						end
					end

					op_idx = 0
					t0 = 0
					mem32[stack + frame.cf_depth] = t0:32
					mem32[stack + frame.max_cf_depth] = t0:32
					mem32[stack + frame.saw_end] = t0:32
					mem32[stack + frame.saw_vstore] = t0:32
					mem64[stack + frame.sb + RdnaSb.vm_lo] = t0
					mem64[stack + frame.sb + RdnaSb.vm_hi] = t0
					mem64[stack + frame.sb + RdnaSb.lgkm_lo] = t0
					mem64[stack + frame.sb + RdnaSb.lgkm_hi] = t0

					// Fragment shader prologue:
					//   num_bufs <= 1 (USER_SGPR=6):  prim_mask=s6,  exec_save=s7
					//   num_bufs >= 2 (USER_SGPR=12): prim_mask=s12, exec_save=s13
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						t0:32 = mem32[stack + frame.num_bufs]
						t1 = mem64[out_p + RdnaOut.gen]
						if t0:32 >u 1 then
							if t1:32 == RDNA_GEN_3 then
								movi @a1:32, 0xbefd000c
							else
								movi @a1:32, 0xbefc030c
							end
						else
							if t1:32 == RDNA_GEN_3 then
								movi @a1:32, 0xbefd0006
							else
								movi @a1:32, 0xbefc0306
							end
						end
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						t0:32 = mem32[stack + frame.num_bufs]
						t1 = mem64[out_p + RdnaOut.gen]
						if t0:32 >u 1 then
							if t1:32 == RDNA_GEN_3 then
								movi @a1:32, 0xbe8d007e
								movi @a2:32, 0xbefe1c7e
							else
								movi @a1:32, 0xbe8d037e
								movi @a2:32, 0xbefe097e
							end
						else
							if t1:32 == RDNA_GEN_3 then
								movi @a1:32, 0xbe87007e
								movi @a2:32, 0xbefe1c7e
							else
								movi @a1:32, 0xbe87037e
								movi @a2:32, 0xbefe097e
							end
						end
						a0 = out_p
						invoke push_pair
						if res0 == 0 then
							goto .fail
						end
					end

					.op_lp:
					t0 = mem64[stack + frame.op_cnt]
					if op_idx >=u t0 then
						goto .after_ops
					end
					t1 = op_idx
					t1 <<= 3
					t1 += ops_p
					a0:32 = mem8[t1 + shir.ShaderIrOp.op]

					// Update provenance cursor before any deferred scoreboard waitcnt
					mem32[out_p + RdnaOut.cur_op] = op_idx:32
					match a0
						when shir.SH_OP_IF, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_COND, shir.SH_OP_WHILE_END then
							t0:32 = shir.SHPROV_FLG_CONTROL_FLOW
						when shir.SH_OP_BARRIER then
							t0:32 = shir.SHPROV_FLG_HAZARD_SYNC
						else
							t0:32 = 0
					end
					mem32[out_p + RdnaOut.cur_flags] = t0:32

					// Fast-path deferred VMEM/LGKM scoreboard check (0 calls when nothing pending)
					t0 = mem64[stack + frame.sb + RdnaSb.vm_lo]
					a1 = mem64[stack + frame.sb + RdnaSb.vm_hi]
					t0 |= a1
					a1 = mem64[stack + frame.sb + RdnaSb.lgkm_lo]
					t0 |= a1
					a1 = mem64[stack + frame.sb + RdnaSb.lgkm_hi]
					t0 |= a1
					if t0 ~= 0 then
						a0 = out_p
						addr_stack @a1, frame.sb
						a2 = t1
						a3:32 = mem32[stack + frame.stage]
						invoke _sb_pre_op
						if res0 == 0 then
							goto .fail
						end
						t1 = op_idx
						t1 <<= 3
						t1 += ops_p
					end

					a0:32 = mem8[t1 + shir.ShaderIrOp.op]
					a1:32 = mem8[t1 + shir.ShaderIrOp.dst]
					a2:32 = mem8[t1 + shir.ShaderIrOp.src0]
					a3:32 = mem8[t1 + shir.ShaderIrOp.src1]
					a4:32 = mem32[t1 + shir.ShaderIrOp.imm32]

					match a0
						when shir.SH_OP_END goto .op_end
						when shir.SH_OP_MOV_IMM goto .op_mov_imm
						when shir.SH_OP_MOV_UNIFORM goto .op_mov_unif
						when shir.SH_OP_MOV_SYS goto .op_mov_sys
						when shir.SH_OP_MOV_REG goto .op_mov_reg
						when shir.SH_OP_ADD_U32 then
							t0:32 = RDNA_VOP2_ADD_NC_U32
							goto .do_vop2_rr
						when shir.SH_OP_SUB_U32 then
							t0:32 = RDNA_VOP2_SUB_NC_U32
							goto .do_vop2_rr
						when shir.SH_OP_AND_U32 then
							t0:32 = RDNA_VOP2_AND_B32
							goto .do_vop2_rr
						when shir.SH_OP_OR_U32 then
							t0:32 = RDNA_VOP2_OR_B32
							goto .do_vop2_rr
						when shir.SH_OP_XOR_U32 then
							t0:32 = RDNA_VOP2_XOR_B32
							goto .do_vop2_rr
						when shir.SH_OP_FADD then
							t0:32 = RDNA_VOP2_ADD_F32
							goto .do_vop2_rr
						when shir.SH_OP_FSUB then
							t0:32 = RDNA_VOP2_SUB_F32
							goto .do_vop2_rr
						when shir.SH_OP_FMUL then
							t0:32 = RDNA_VOP2_MUL_F32
							goto .do_vop2_rr
						when shir.SH_OP_FMIN then
							t0:32 = RDNA_VOP2_MIN_F32
							goto .do_vop2_rr
						when shir.SH_OP_FMAX then
							t0:32 = RDNA_VOP2_MAX_F32
							goto .do_vop2_rr
						when shir.SH_OP_MIN_U32 then
							t0:32 = RDNA_VOP2_MIN_U32
							goto .do_vop2_rr
						when shir.SH_OP_MAX_U32 then
							t0:32 = RDNA_VOP2_MAX_U32
							goto .do_vop2_rr
						when shir.SH_OP_MIN_S32 then
							t0:32 = RDNA_VOP2_MIN_I32
							goto .do_vop2_rr
						when shir.SH_OP_MAX_S32 then
							t0:32 = RDNA_VOP2_MAX_I32
							goto .do_vop2_rr
						when shir.SH_OP_PACK_F16 then
							t0:32 = RDNA_VOP2_CVT_PKRTZ_F16
							goto .do_vop2_rr
						when shir.SH_OP_MUL_U32 goto .op_mul_u32
						when shir.SH_OP_FMA, shir.SH_OP_FNMA goto .do_fma
						when shir.SH_OP_SHL_U32_IMM goto .op_shl_imm
						when shir.SH_OP_SHR_U32_IMM goto .op_shr_imm
						when shir.SH_OP_SHR_S32_IMM goto .op_ashr_imm
						when shir.SH_OP_BFE_U32 goto .op_bfe_u32
						when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .op_unpack_unorm4x8
						when shir.SH_OP_PACK_UNORM4X8_F32 goto .op_pack_unorm4x8
						when shir.SH_OP_FSAT goto .op_fsat
						when shir.SH_OP_ADD_U32_IMM then
							t0:32 = RDNA_VOP2_ADD_NC_U32
							goto .do_alu_lit
						when shir.SH_OP_AND_U32_IMM then
							t0:32 = RDNA_VOP2_AND_B32
							goto .do_alu_lit
						when shir.SH_OP_OR_U32_IMM then
							t0:32 = RDNA_VOP2_OR_B32
							goto .do_alu_lit
						when shir.SH_OP_FADD_IMM then
							t0:32 = RDNA_VOP2_ADD_F32
							goto .do_alu_lit
						when shir.SH_OP_FSUB_IMM then
							t0:32 = RDNA_VOP2_SUBREV_F32
							goto .do_alu_lit
						when shir.SH_OP_FMUL_IMM then
							t0:32 = RDNA_VOP2_MUL_F32
							goto .do_alu_lit
						when shir.SH_OP_FMIN_IMM then
							t0:32 = RDNA_VOP2_MIN_F32
							goto .do_alu_lit
						when shir.SH_OP_FMAX_IMM then
							t0:32 = RDNA_VOP2_MAX_F32
							goto .do_alu_lit
						when shir.SH_OP_FRSUB_IMM then
							t0:32 = RDNA_VOP2_SUB_F32
							goto .do_alu_lit
						when shir.SH_OP_FMAMK then
							t0:32 = RDNA_VOP2_FMAMK_F32
							goto .do_fmak
						when shir.SH_OP_FMAAK then
							t0:32 = RDNA_VOP2_FMAAK_F32
							goto .do_fmak
						when shir.SH_OP_FNEG then
							t0:32 = RDNA_VOP2_XOR_B32
							movi @a4:32, 0x80000000
							goto .do_alu_lit
						when shir.SH_OP_FABS then
							t0:32 = RDNA_VOP2_AND_B32
							movi @a4:32, 0x7fffffff
							goto .do_alu_lit
						when shir.SH_OP_FRCP then
							t0:32 = RDNA_VOP1_RCP_F32
							goto .do_vop1
						when shir.SH_OP_FRSQ then
							t0:32 = RDNA_VOP1_RSQ_F32
							goto .do_vop1
						when shir.SH_OP_FSQRT then
							t0:32 = RDNA_VOP1_SQRT_F32
							goto .do_vop1
						when shir.SH_OP_FFLOOR then
							t0:32 = RDNA_VOP1_FLOOR_F32
							goto .do_vop1
						when shir.SH_OP_FFRACT then
							t0:32 = RDNA_VOP1_FRACT_F32
							goto .do_vop1
						when shir.SH_OP_FEXP2 then
							t0:32 = RDNA_VOP1_EXP_F32
							goto .do_vop1
						when shir.SH_OP_FLOG2 then
							t0:32 = RDNA_VOP1_LOG_F32
							goto .do_vop1
						when shir.SH_OP_FSIN_TURN then
							t0:32 = RDNA_VOP1_SIN_F32
							goto .do_vop1
						when shir.SH_OP_FCOS_TURN then
							t0:32 = RDNA_VOP1_COS_F32
							goto .do_vop1
						when shir.SH_OP_U32_TO_F32 then
							t0:32 = RDNA_VOP1_CVT_F32_U32
							goto .do_vop1
						when shir.SH_OP_F32_TO_U32 then
							t0:32 = RDNA_VOP1_CVT_U32_F32
							goto .do_vop1
						when shir.SH_OP_S32_TO_F32 then
							t0:32 = RDNA_VOP1_CVT_F32_I32
							goto .do_vop1
						when shir.SH_OP_F32_TO_S32 then
							t0:32 = RDNA_VOP1_CVT_I32_F32
							goto .do_vop1
						when shir.SH_OP_F16_LO_TO_F32 then
							t0:32 = RDNA_VOP1_CVT_F32_F16
							goto .do_vop1
						when shir.SH_OP_F16_HI_TO_F32 goto .op_f16_hi
						when shir.SH_OP_FSIN then
							t0:32 = RDNA_VOP1_SIN_F32
							goto .do_trig
						when shir.SH_OP_FCOS then
							t0:32 = RDNA_VOP1_COS_F32
							goto .do_trig
						when shir.SH_OP_SELECT goto .op_select
						when shir.SH_OP_STORE_U32 goto .op_store_u32
						when shir.SH_OP_LOAD_U32 goto .op_load_u32
						when shir.SH_OP_ATOMIC_ADD_U32 goto .op_atomic_add_u32
						when shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID goto .op_nx
						when shir.SH_OP_ATOMIC_CAS_U32 goto .op_atomic_cas_u32
						when shir.SH_OP_ATOMIC_ADD_F32 goto .op_atomic_add_f32
						when shir.SH_OP_LOAD_SHARED_U32 goto .op_load_shared
						when shir.SH_OP_STORE_SHARED_U32 goto .op_store_shared
						when shir.SH_OP_BARRIER goto .op_barrier
						when shir.SH_OP_SHARED_BYTES goto .op_shared_bytes
						when shir.SH_OP_IF goto .op_if
						when shir.SH_OP_ELSE goto .op_else
						when shir.SH_OP_ENDIF goto .op_endif
						when shir.SH_OP_WHILE_BEGIN goto .op_while_begin
						when shir.SH_OP_WHILE_COND goto .op_while_cond
						when shir.SH_OP_WHILE_END goto .op_while_end
						when shir.SH_OP_BARY_F goto .op_bary_f
						when shir.SH_OP_SAMPLE_TEX2D goto .op_sample_tex2d
						when shir.SH_OP_DDX, shir.SH_OP_DDY goto .ddxy_stage
						when shir.SH_OP_CMP goto .op_cmp
						else
							goto .fail
					end

					// ---- SH_OP_END (0) ----
					.op_end:
					t0:32 = mem32[stack + frame.cf_depth]
					if t0:32 ~= 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_VERTEX then
						t1 = mem64[out_p + RdnaOut.gen]
						if t1:32 ~= RDNA_GEN_3 then
							a0 = out_p
							movi @a1:32, 0xf800020f
							movi @a2:32, 0x0f0e0d0c
							invoke push2
							if res0 == 0 then
								goto .fail
							end
							t0:32 = mem32[stack + frame.vs_params]
							if t0:32 >=u 2 then
								a0 = out_p
								movi @a1:32, 0xf800021f
								movi @a2:32, 0x13121110
								invoke push2
								if res0 == 0 then
									goto .fail
								end
								t0:32 = mem32[stack + frame.vs_params]
								if t0:32 >=u 3 then
									a0 = out_p
									movi @a1:32, 0xf800022f
									movi @a2:32, 0x17161514
									invoke push2
									if res0 == 0 then
										goto .fail
									end
								end
							end
							t0:32 = mem32[stack + frame.mrt_cfg]
							t0:32 &= 0x01000000
							if t0:32 ~= 0 then
								// RDNA2 legacy VS: export HW prim_id (v2) to param3.x for PS flat attr3.x!
								a0 = out_p
								movi @a1:32, 0xf8000231
								movi @a2:32, 0x00000002
								invoke push2
								if res0 == 0 then
									goto .fail
								end
							end
						end
						a0 = out_p
						movi @a1:32, 0xf80008cf
						movi @a2:32, 0x0b0a0908
						invoke push2
						if res0 == 0 then
							goto .fail
						end
					else
						if t0:32 == shir.SH_STAGE_FRAGMENT then
							t0:32 = mem32[stack + frame.num_bufs]
							t1 = mem64[out_p + RdnaOut.gen]
							if t0:32 >u 1 then
								if t1:32 == RDNA_GEN_3 then
									movi @a1:32, 0x8b7e0d7e
								else
									movi @a1:32, 0x877e0d7e
								end
							else
								if t1:32 == RDNA_GEN_3 then
									movi @a1:32, 0x8b7e077e
								else
									movi @a1:32, 0x877e077e
								end
							end
							a0 = out_p
							invoke push_word
							if res0 == 0 then
								goto .fail
							end
							a5:32 = mem32[stack + frame.mrt_cfg]
							a5:32 &= 0xf
							if a5:32 == 0 then
								// Default single MRT0 RGBA_F16 (100% byte-identical legacy path)
								a0 = out_p
								movi @a1:32, 0x5e080b04
								movi @a2:32, 0x5e0a0f06
								invoke push_pair
								if res0 == 0 then
									goto .fail
								end
								t1 = mem64[out_p + RdnaOut.gen]
								if t1:32 == RDNA_GEN_3 then
									movi @a1:32, 0xf8000803
								else
									movi @a1:32, 0xf8001c0f
								end
								movi @a2:32, 0x00000504
								a0 = out_p
								invoke push2
								if res0 == 0 then
									goto .fail
								end
							else
								// Explicit MRT0..MRT3 export loop (DONE set ONLY on highest active MRT!)
								t0:32 = 0
								t1:32 = a5:32
								t1:32 &= 2
								if t1:32 ~= 0 then
									t0:32 = 1
								end
								t1:32 = a5:32
								t1:32 &= 4
								if t1:32 ~= 0 then
									t0:32 = 2
								end
								t1:32 = a5:32
								t1:32 &= 8
								if t1:32 ~= 0 then
									t0:32 = 3
								end
								mem32[stack + frame.tmp0] = t0:32       // last_mrt (0..3)
								sv0:32 = 0                              // m = 0..3
								while sv0:32 <u shir.SH_MRT_MAX do
									t0:32 = mem32[stack + frame.mrt_cfg]
									t1:32 = 1
									if sv0:32 == 1 then
										t1:32 = 2
									elseif sv0:32 == 2 then
										t1:32 = 4
									elseif sv0:32 == 3 then
										t1:32 = 8
									end
									t1:32 &= t0:32
									if t1:32 ~= 0 then
										// Extract fmt nibble from mrt_cfg >> (8 + 4*m)
										a3:32 = t0:32
										a3:32 >>= 8
										if sv0:32 == 1 then
											a3:32 >>= 4
										elseif sv0:32 == 2 then
											a3:32 >>= 8
										elseif sv0:32 == 3 then
											a3:32 >>= 12
										end
										a3:32 &= 0xf                    // fmt (0=RGBA_F16, 1=R32U, 2=RGBA32F)
										mem32[stack + frame.tmp1] = a3:32
										a4:32 = sv0:32
										a4:32 <<= 2
										a4:32 += RDNA_V0_BASE           // vbase = 4 + 4*m
										mem32[stack + frame.tmp2] = a4:32

										if a3:32 == shir.SH_MRT_FMT_RGBA_F16 then
											// Pack v[vbase],v[vbase+1] -> v[vbase] and v[vbase+2],v[vbase+3] -> v[vbase+1]
											movi @a1:32, 0x5e000100
											t0:32 = a4:32
											t0:32 <<= 17
											a1:32 |= t0:32
											t0:32 = a4:32
											t0:32 += 1
											t0:32 <<= 9
											a1:32 |= t0:32
											a1:32 |= a4:32
											movi @a2:32, 0x5e000100
											t0:32 = a4:32
											t0:32 += 1
											t0:32 <<= 17
											a2:32 |= t0:32
											t0:32 = a4:32
											t0:32 += 3
											t0:32 <<= 9
											a2:32 |= t0:32
											t0:32 = a4:32
											t0:32 += 2
											a2:32 |= t0:32
											a0 = out_p
											invoke push_pair
											if res0 == 0 then
												goto .fail
											end
											a4:32 = mem32[stack + frame.tmp2]
											t1 = mem64[out_p + RdnaOut.gen]
											if t1:32 == RDNA_GEN_3 then
												movi @a1:32, 0xf8000003
											else
												movi @a1:32, 0xf800140f
											end
											t0:32 = a4:32
											t0:32 += 1
											t0:32 <<= 8
											a2:32 = a4:32
											a2:32 |= t0:32
										elseif a3:32 == shir.SH_MRT_FMT_R32U then
											// Raw 32-bit integer single-channel export (NO f16 packing!)
											t1 = mem64[out_p + RdnaOut.gen]
											if t1:32 == RDNA_GEN_3 then
												movi @a1:32, 0xf8000001
											else
												movi @a1:32, 0xf8001001
											end
											a2:32 = a4:32
										else
											// Raw 4x32-bit RGBA32F export
											t1 = mem64[out_p + RdnaOut.gen]
											if t1:32 == RDNA_GEN_3 then
												movi @a1:32, 0xf800000f
											else
												movi @a1:32, 0xf800100f
											end
											a2:32 = a4:32
											t0:32 = a4:32
											t0:32 += 1
											t0:32 <<= 8
											a2:32 |= t0:32
											t0:32 = a4:32
											t0:32 += 2
											t0:32 <<= 16
											a2:32 |= t0:32
											t0:32 = a4:32
											t0:32 += 3
											t0:32 <<= 24
											a2:32 |= t0:32
										end
										t0:32 = sv0:32
										t0:32 <<= 4
										a1:32 |= t0:32                  // TARGET = mrt0..mrt3
										t0:32 = mem32[stack + frame.tmp0]
										if sv0:32 == t0:32 then
											a1:32 |= 0x800              // DONE bit ONLY on final MRT!
										end
										a0 = out_p
										invoke push2
										if res0 == 0 then
											goto .fail
										end
									end
									sv0:32 += 1
								end
							end
						else
							t1 = mem64[out_p + RdnaOut.gen]
							if t1:32 == RDNA_GEN_3 then
								movi @a1:32, RDNA3_S_WAITCNT_ALL
								movi @a2:32, RDNA3_S_WAITCNT_VSCNT0
							else
								movi @a1:32, RDNA_S_WAITCNT_ALL
								movi @a2:32, RDNA_S_WAITCNT_VSCNT0
							end
							a0 = out_p
							invoke push_pair
							if res0 == 0 then
								goto .fail
							end
						end
					end
					// G2: Drain outstanding global stores/atomics in VS/FS epilogues before s_endpgm
					t0:32 = mem32[stack + frame.stage]
					if t0:32 ~= shir.SH_STAGE_COMPUTE then
						t0:32 = mem32[stack + frame.saw_vstore]
						if t0:32 ~= 0 then
							t1 = mem64[out_p + RdnaOut.gen]
							if t1:32 == RDNA_GEN_3 then
								movi @a1:32, RDNA3_S_WAITCNT_VSCNT0
							else
								movi @a1:32, RDNA_S_WAITCNT_VSCNT0
							end
							a0 = out_p
							invoke push_word
							if res0 == 0 then
								goto .fail
							end
						end
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_ENDPGM
					else
						movi @a1:32, RDNA_S_ENDPGM
					end
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					t0:32 = 1
					mem32[stack + frame.saw_end] = t0:32
					goto .op_nx

					// ---- SH_OP_MOV_IMM ----
					.op_mov_imm:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0 = out_p
					a1:32 += RDNA_V0_BASE
					a2:32 = a4:32
					invoke emit_mov_imm
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_MOV_UNIFORM ----
					.op_mov_unif:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == 0 then
						// Compute uniforms use the fixed 8-slot inline user-SGPR ABI (s8..s15 = COMPUTE_USER_DATA_8..15;
						// s16..s18 are hardware wg_id.x/y/z; AmdCsDispatchDesc.uniforms: u32[8], GPU_MAX_UNIFORMS = 8).
						if a2:32 >=u 8 then
							goto .fail
						end
						a0:32 = RDNA_VOP1_MOV_B32
						a1:32 += RDNA_V0_BASE
						a2:32 += RDNA_SGPR_UNIF0
						invoke enc_vop1
						a1:32 = res0:32
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						goto .op_nx
					end
					if a2:32 >=u shir.UNIF_MAX then
						goto .fail
					end
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					a2:32 <<= 2
					movi @a1:32, 0xf40004c2
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @t0:32, 0xf8000000
					else
						movi @t0:32, 0xfa000000
					end
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_WAITCNT_LGKM0
					else
						movi @a1:32, RDNA_S_WAITCNT_LGKM0
					end
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					t0 = 0
					mem64[stack + frame.sb + RdnaSb.lgkm_lo] = t0
					mem64[stack + frame.sb + RdnaSb.lgkm_hi] = t0
					a0:32 = RDNA_VOP1_MOV_B32
					a1:32 = sv0:32
					a2:32 = 19
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_MOV_SYS ----
					.op_mov_sys:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp1] = a1:32
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_VERTEX then
						if a2:32 == shir.SH_SYS_INSTANCE_ID then
							a0:32 = RDNA_VOP1_MOV_B32
							a1:32 = sv0:32
							a2:32 = 0x103
							invoke enc_vop1
							a1:32 = res0:32
							a0 = out_p
							invoke push_word
							if res0 == 0 then
								goto .fail
							end
							goto .op_nx
						end
						if a2:32 <u shir.SH_SYS_IN_POS_X then
							goto .fail
						end
						if a2:32 >=u shir.SH_SYS_INSTANCE_ID then
							goto .fail
						end
						a2:32 -= shir.SH_SYS_IN_POS_X
						a2:32 <<= 2
						mem32[stack + frame.tmp0] = a2:32
						t1 = mem64[out_p + RdnaOut.gen]
						if t1:32 == RDNA_GEN_3 then
							a0:32 = RDNA3_VOP3_MUL_LO_U32
						else
							a0:32 = RDNA_VOP3_MUL_LO_U32
						end
						a1:32 = scr0:32
						a2:32 = 0
						a3:32 = 2
						a4:32 = 0x100
						a5:32 = RDNA_SRC_INT0
						invoke enc_vop3
						a2:32 = res1:32
						a1:32 = res0:32
						a0 = out_p
						invoke push2
						if res0 == 0 then
							goto .fail
						end
						// Perf 1: Hardware saddr=s[0:1] + 13-bit signed attr_off (0..44), zero 64-bit VOP3 carry math!
						t0:32 = mem32[stack + frame.tmp0]
						t1 = mem64[out_p + RdnaOut.gen]
						if t1:32 == RDNA_GEN_3 then
							movi @a1:32, 0xdc520000
						else
							movi @a1:32, 0xdc308000
						end
						a1:32 |= t0:32
						a2:32 = sv0:32
						a2:32 <<= 24
						a2:32 |= scr0:32
						a0 = out_p
						invoke push2
						if res0 == 0 then
							goto .fail
						end
						addr_stack @a0, frame.sb
						a1:32 = 0
						a2:32 = mem32[stack + frame.tmp1]
						invoke _sb_set_bit
						goto .op_nx
					end
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						if a2:32 ~= shir.SH_SYS_PRIM_ID then
							goto .fail
						end
						t1 = mem64[out_p + RdnaOut.gen]
						if t1:32 == RDNA_GEN_3 then
							// gfx1100: lds_param_load vDst, attr3.x wait_vdst:0 + s_waitcnt expcnt(0)
							movi @a1:32, 0xce000c00
							a1:32 |= sv0:32
							movi @a2:32, 0xbf89fff0
							a0 = out_p
							invoke push_pair
							if res0 == 0 then
								goto .fail
							end
						else
							// gfx1030: v_interp_mov_f32_e32 vDst, p0, attr3.x
							sv0:32 <<= 18
							movi @a1:32, 0xc8020c02
							a1:32 |= sv0:32
							a0 = out_p
							invoke push_word
							if res0 == 0 then
								goto .fail
							end
						end
						goto .op_nx
					end
					if t0:32 ~= 0 then
						goto .fail
					end
					if a2:32 >=u shir.SH_SYS_COMPUTE_COUNT then
						goto .fail
					end
					if a2:32 <u shir.SH_SYS_WG_ID_X then
						a0:32 = RDNA_VOP1_MOV_B32
						a1:32 = sv0:32
						a2:32 |= 0x100
						invoke enc_vop1
						a1:32 = res0:32
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						goto .op_nx
					end
					if a2:32 <u shir.SH_SYS_GLOBAL_ID_X then
						a2:32 -= shir.SH_SYS_WG_ID_X
						a2:32 += RDNA_SGPR_WGID_X
						a0:32 = RDNA_VOP1_MOV_B32
						a1:32 = sv0:32
						invoke enc_vop1
						a1:32 = res0:32
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						goto .op_nx
					end
					a2:32 -= shir.SH_SYS_GLOBAL_ID_X
					mem32[stack + frame.tmp0] = a2:32
					t0 = mem64[stack + frame.ir_ptr]
					if a2:32 == 0 then
						a2:32 = mem32[t0 + shir.ShaderIr.local_x]
					else
						if a2:32 == 1 then
							a2:32 = mem32[t0 + shir.ShaderIr.local_y]
						else
							a2:32 = mem32[t0 + shir.ShaderIr.local_z]
						end
					end
					// Perf 3: Full-rate shift-add for power-of-2 local_dim (avoids 1/4-rate v_mul_lo_u32)
					if a2:32 == 1 then
						// wg_id * 1 + local_id -> single 4-byte v_add_nc_u32_e32 vDst, s[16+dim], v[dim]
						a0:32 = RDNA_VOP2_ADD_NC_U32
						a1:32 = sv0:32
						a3:32 = mem32[stack + frame.tmp0]
						a2:32 = a3:32
						a2:32 += RDNA_SGPR_WGID_X
						invoke enc_vop2
						a1:32 = res0:32
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						goto .op_nx
					end
					if a2:32 ~= 0 then
						t0:32 = a2:32
						t0:32 -= 1
						t0:32 &= a2:32
						if t0:32 == 0 then
							// local_dim == 2^k (k >= 1): single full-rate v_lshl_add_u32 vDst, s[16+dim], k, v[dim]
							a4:32 = 0
							t0:32 = a2:32
							while t0:32 >u 1 do
								t0:32 >>= 1
								a4:32 += 1
							end
							a4:32 += RDNA_SRC_INT0
							t1 = mem64[out_p + RdnaOut.gen]
							if t1:32 == RDNA_GEN_3 then
								a0:32 = RDNA3_VOP3_LSHL_ADD_U32
							else
								a0:32 = RDNA_VOP3_LSHL_ADD_U32
							end
							a1:32 = sv0:32
							a2:32 = 0
							a5:32 = mem32[stack + frame.tmp0]
							a3:32 = a5:32
							a3:32 += RDNA_SGPR_WGID_X
							a5:32 |= 0x100
							invoke enc_vop3
							a2:32 = res1:32
							a1:32 = res0:32
							a0 = out_p
							invoke push2
							if res0 == 0 then
								goto .fail
							end
							goto .op_nx
						end
					end
					a0 = out_p
					a1:32 = scr0:32
					a1:32 += 2
					invoke emit_mov_imm
					if res0 == 0 then
						goto .fail
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP3_MUL_LO_U32
					else
						a0:32 = RDNA_VOP3_MUL_LO_U32
					end
					a1:32 = sv0:32
					a2:32 = 0
					a3:32 = mem32[stack + frame.tmp0]
					a3:32 += RDNA_SGPR_WGID_X
					a4:32 = scr0:32
					a4:32 += 2
					a4:32 |= 0x100
					a5:32 = RDNA_SRC_INT0
					invoke enc_vop3
					a2:32 = res1:32
					a1:32 = res0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					a0:32 = RDNA_VOP2_ADD_NC_U32
					a1:32 = sv0:32
					a2:32 = mem32[stack + frame.tmp0]
					a2:32 |= 0x100
					a3:32 = sv0:32
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_MOV_REG ----
					.op_mov_reg:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0:32 = RDNA_VOP1_MOV_B32
					a1:32 += RDNA_V0_BASE
					a2:32 += RDNA_V0_BASE
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.do_vop2_rr:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0:32 = t0:32
					a1:32 += RDNA_V0_BASE
					a2:32 += RDNA_V0_BASE
					a2:32 |= 0x100
					a3:32 += RDNA_V0_BASE
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.op_mul_u32:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP3_MUL_LO_U32
					else
						a0:32 = RDNA_VOP3_MUL_LO_U32
					end
					a1:32 += RDNA_V0_BASE
					a4:32 = a3:32
					a4:32 += RDNA_V0_BASE
					a4:32 |= 0x100
					a3:32 = a2:32
					a3:32 += RDNA_V0_BASE
					a3:32 |= 0x100
					a2:32 = 0
					a5:32 = RDNA_SRC_INT0
					invoke enc_vop3
					a2:32 = res1:32
					a1:32 = res0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.do_fma:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a4:32 >=u shir.VREG_MAX then
						goto .fail
					end
					sv0:32 = a0:32
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP3_FMA_F32
					else
						a0:32 = RDNA_VOP3_FMA_F32
					end
					a1:32 += RDNA_V0_BASE
					a5:32 = a4:32
					a5:32 += RDNA_V0_BASE
					a5:32 |= 0x100
					a4:32 = a3:32
					a4:32 += RDNA_V0_BASE
					a4:32 |= 0x100
					a3:32 = a2:32
					a3:32 += RDNA_V0_BASE
					a3:32 |= 0x100
					a2:32 = 0
					invoke enc_vop3
					a2:32 = res1:32
					if sv0:32 == shir.SH_OP_FNMA then
						a2:32 |= 0x20000000
					end
					a1:32 = res0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.op_shl_imm:
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP2_LSHLREV_B32
					else
						a0:32 = RDNA_VOP2_LSHLREV_B32
					end
					goto .do_sh_imm
					.op_shr_imm:
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP2_LSHRREV_B32
					else
						a0:32 = RDNA_VOP2_LSHRREV_B32
					end
					goto .do_sh_imm
					.op_ashr_imm:
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP2_ASHRREV_I32
					else
						a0:32 = RDNA_VOP2_ASHRREV_I32
					end
					goto .do_sh_imm

					// ---- SH_OP_BFE_U32 (74): v_bfe_u32 vD, vS0, off, width ----
					.op_bfe_u32:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP3_BFE_U32
					else
						a0:32 = RDNA_VOP3_BFE_U32
					end
					a1:32 += RDNA_V0_BASE
					a3:32 = a2:32
					a3:32 += RDNA_V0_BASE
					a3:32 |= 0x100
					a5:32 = a4:32
					a5:32 >>= 8
					a5:32 &= 31
					a5:32 += RDNA_SRC_INT0
					a4:32 &= 31
					a4:32 += RDNA_SRC_INT0
					a2:32 = 0
					invoke enc_vop3
					a2:32 = res1:32
					a1:32 = res0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_UNPACK_UNORM4X8_F32 (75): v_cvt_f32_ubyte{0..3} + v_mul_f32 (1/255) ----
					.op_unpack_unorm4x8:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					a0:32 = a4:32
					a0:32 &= 3
					a0:32 += RDNA_VOP1_CVT_F32_UBYTE0
					a1:32 = sv0:32
					a2:32 += RDNA_V0_BASE
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0:32 = RDNA_VOP2_MUL_F32
					a1:32 = sv0:32
					a2:32 = RDNA_SRC_LIT32
					a3:32 = sv0:32
					invoke enc_vop2
					a1:32 = res0:32
					movi @a2:32, 0x3b808081
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_PACK_UNORM4X8_F32 (76): clamp[0,1], *255+0.5, cvt_u32, pack RGBA8 ----
					.op_pack_unorm4x8:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX - 3 then
						goto .fail
					end
					a1:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp0] = a1:32
					a2:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp1] = a2:32
					sv0:32 = 0
					while sv0:32 <u 4 do
						// 1. v_max_f32_e64 v[scr0], v[s0+c], v[s0+c] clamp
						a0:32 = RDNA_VOP3_MAX_F32
						a1:32 = scr0:32
						a2:32 = 0
						a3:32 = mem32[stack + frame.tmp1]
						a3:32 += sv0:32
						a3:32 |= 0x100
						a4:32 = a3:32
						a5:32 = RDNA_SRC_INT0
						invoke enc_vop3
						a2:32 = res1:32
						a1:32 = res0:32
						a1:32 |= 0x8000
						a0 = out_p
						invoke push2
						if res0 == 0 then
							goto .fail
						end
						// 2. v_mul_f32_e32 v[scr0], 255.0, v[scr0]
						a0:32 = RDNA_VOP2_MUL_F32
						a1:32 = scr0:32
						a2:32 = RDNA_SRC_LIT32
						a3:32 = scr0:32
						invoke enc_vop2
						a1:32 = res0:32
						movi @a2:32, 0x437f0000
						a0 = out_p
						invoke push2
						if res0 == 0 then
							goto .fail
						end
						// 3. v_add_f32_e32 v[scr0], 0.5 (inline 0xf0), v[scr0]
						a0:32 = RDNA_VOP2_ADD_F32
						a1:32 = scr0:32
						a2:32 = 0xf0
						a3:32 = scr0:32
						invoke enc_vop2
						a1:32 = res0:32
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						// 4. v_cvt_u32_f32_e32 v[scr0], v[scr0]
						a0:32 = RDNA_VOP1_CVT_U32_F32
						a1:32 = scr0:32
						a2:32 = scr0:32
						a2:32 |= 0x100
						invoke enc_vop1
						a1:32 = res0:32
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						if sv0:32 == 0 then
							// acc (scr0+1) = scr0
							a0:32 = RDNA_VOP1_MOV_B32
							a1:32 = scr0:32
							a1:32 += 1
							a2:32 = scr0:32
							a2:32 |= 0x100
							invoke enc_vop1
							a1:32 = res0:32
							a0 = out_p
							invoke push_word
							if res0 == 0 then
								goto .fail
							end
						else
							// scr0 <<= (c * 8); acc |= scr0
							t1 = mem64[out_p + RdnaOut.gen]
							if t1:32 == RDNA_GEN_3 then
								a0:32 = RDNA3_VOP2_LSHLREV_B32
							else
								a0:32 = RDNA_VOP2_LSHLREV_B32
							end
							a1:32 = scr0:32
							a2:32 = sv0:32
							a2:32 <<= 3
							a2:32 += RDNA_SRC_INT0
							a3:32 = scr0:32
							invoke enc_vop2
							a1:32 = res0:32
							a0 = out_p
							invoke push_word
							if res0 == 0 then
								goto .fail
							end
							a0:32 = RDNA_VOP2_OR_B32
							a1:32 = scr0:32
							a1:32 += 1
							a2:32 = scr0:32
							a2:32 |= 0x100
							a3:32 = scr0:32
							a3:32 += 1
							invoke enc_vop2
							a1:32 = res0:32
							a0 = out_p
							invoke push_word
							if res0 == 0 then
								goto .fail
							end
						end
						sv0:32 += 1
					end
					// Move accumulated u32 into dst
					a0:32 = RDNA_VOP1_MOV_B32
					a1:32 = mem32[stack + frame.tmp0]
					a2:32 = scr0:32
					a2:32 += 1
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_FSAT (77): 1-insn VOP3 v_max_f32_e64 vD, vS0, vS0 clamp ----
					.op_fsat:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0:32 = RDNA_VOP3_MAX_F32
					a1:32 += RDNA_V0_BASE
					a3:32 = a2:32
					a3:32 += RDNA_V0_BASE
					a3:32 |= 0x100
					a4:32 = a3:32
					a5:32 = RDNA_SRC_INT0
					a2:32 = 0
					invoke enc_vop3
					a2:32 = res1:32
					a1:32 = res0:32
					a1:32 |= 0x8000
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx
					.do_sh_imm:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a1:32 += RDNA_V0_BASE
					a3:32 = a2:32
					a3:32 += RDNA_V0_BASE
					a2:32 = a4:32
					a2:32 &= 31
					a2:32 += RDNA_SRC_INT0
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.do_fmak:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					sv0:32 = a4:32
					a0:32 = t0:32
					a1:32 += RDNA_V0_BASE
					a2:32 += RDNA_V0_BASE
					a2:32 |= 0x100
					a3:32 += RDNA_V0_BASE
					invoke enc_vop2
					a1:32 = res0:32
					a2:32 = sv0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx
					.do_alu_lit:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp0] = t0:32
					mem32[stack + frame.tmp1] = a1:32
					mem32[stack + frame.tmp2] = a2:32
					sv0:32 = a4:32
					a0:32 = a4:32
					invoke inline_imm
					a2:32 = res0:32
					a0:32 = mem32[stack + frame.tmp0]
					a1:32 = mem32[stack + frame.tmp1]
					a1:32 += RDNA_V0_BASE
					a3:32 = mem32[stack + frame.tmp2]
					a3:32 += RDNA_V0_BASE
					if a2:32 == RDNA_SRC_LIT32 then
						invoke enc_vop2
						a1:32 = res0:32
						a2:32 = sv0:32
						a0 = out_p
						invoke push2
					else
						invoke enc_vop2
						a1:32 = res0:32
						a0 = out_p
						invoke push_word
					end
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.op_f16_hi:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						a0:32 = RDNA3_VOP2_LSHRREV_B32
					else
						a0:32 = RDNA_VOP2_LSHRREV_B32
					end
					a1:32 = scr0:32
					a3:32 = a2:32
					a3:32 += RDNA_V0_BASE
					a2:32 = RDNA_SRC_INT0 + 16
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0:32 = RDNA_VOP1_CVT_F32_F16
					a1:32 = sv0:32
					a2:32 = scr0:32
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx
					// SH_OP_SELECT (52): dst = (src0 != 0) ? src1 : imm32(src2)
					.op_select:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a4:32 >=u shir.VREG_MAX then
						goto .fail
					end
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					a3:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp0] = a3:32
					mem32[stack + frame.tmp1] = a4:32
					t0:32 = a2:32
					t0:32 += RDNA_V0_BASE
					t0:32 <<= 9
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, 0x7c9a0080
					else
						movi @a1:32, 0x7d8a0080
					end
					a1:32 |= t0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0:32 = RDNA_VOP2_CNDMASK_B32
					a1:32 = sv0:32
					a2:32 = mem32[stack + frame.tmp1]
					a2:32 += RDNA_V0_BASE
					a2:32 |= 0x100
					a3:32 = mem32[stack + frame.tmp0]
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx
					.do_trig:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp0] = t0:32
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					a0:32 = RDNA_VOP2_MUL_F32
					a1:32 = scr0:32
					a3:32 = a2:32
					a3:32 += RDNA_V0_BASE
					a2:32 = RDNA_SRC_INV_2PI
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0:32 = RDNA_VOP1_FRACT_F32
					a1:32 = scr0:32
					a2:32 = scr0:32
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0:32 = mem32[stack + frame.tmp0]
					a1:32 = sv0:32
					a2:32 = scr0:32
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx
					.do_vop1:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0:32 = t0:32
					a1:32 += RDNA_V0_BASE
					a2:32 += RDNA_V0_BASE
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.op_store_u32:
					t1:32 = mem32[stack + frame.num_bufs]
					if a1:32 >=u t1:32 then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a2:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp0] = a2:32   // vOff
					sv0:32 = a3:32
					sv0:32 += RDNA_V0_BASE              // vVal
					a0:32 = mem32[stack + frame.stage]
					invoke _buf_sgpr_pair
					if res0:32 >=u 8 then
						goto .fail
					end
					res0:32 <<= 1
					mem32[stack + frame.tmp1] = res0:32 // sgpr_lo
					t0:32 = 1
					mem32[stack + frame.saw_vstore] = t0:32
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						a1:32 = mem32[stack + frame.num_bufs]
						invoke _emit_fs_wqm_mask
						if res0 == 0 then
							goto .fail
						end
					end
					// Perf 1: Hardware saddr=s[sgpr_lo:sgpr_lo+1] + 32-bit byte offset vOff
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, 0xdc6a0000
					else
						movi @a1:32, 0xdc708000
					end
					a2:32 = mem32[stack + frame.tmp1]
					a2:32 <<= 16
					sv0:32 <<= 8
					a2:32 |= sv0:32
					t0:32 = mem32[stack + frame.tmp0]
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						invoke _emit_fs_wqm_restore
						if res0 == 0 then
							goto .fail
						end
					end
					goto .op_nx

					// ---- SH_OP_LOAD_U32 ----
					.op_load_u32:
					t1:32 = mem32[stack + frame.num_bufs]
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u t1:32 then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp0] = a1:32   // portable dst vreg
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE              // vDst
					a3:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp1] = a3:32   // vOff
					a1:32 = a2:32
					a0:32 = mem32[stack + frame.stage]
					invoke _buf_sgpr_pair
					if res0:32 >=u 8 then
						goto .fail
					end
					// Perf 1: Hardware saddr=s[sgpr_lo:sgpr_lo+1] + 32-bit byte offset vOff
					a2:32 = res0:32
					a2:32 <<= 17                        // (pair * 2) << 16
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, 0xdc520000
					else
						movi @a1:32, 0xdc308000
					end
					sv0:32 <<= 24
					a2:32 |= sv0:32
					t0:32 = mem32[stack + frame.tmp1]
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					addr_stack @a0, frame.sb
					a1:32 = 0
					a2:32 = mem32[stack + frame.tmp0]
					invoke _sb_set_bit
					goto .op_nx

					// ---- SH_OP_ATOMIC_ADD_U32 ----
					.op_atomic_add_u32:
					t1:32 = mem32[stack + frame.num_bufs]
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a4:32 >=u t1:32 then
						goto .fail
					end
					mem32[stack + frame.tmp2] = a1:32   // portable dst vreg
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE              // vDst
					a2:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp0] = a2:32   // vOff
					a3:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp1] = a3:32   // vVal
					a0:32 = mem32[stack + frame.stage]
					a1:32 = a4:32
					invoke _buf_sgpr_pair
					if res0:32 >=u 8 then
						goto .fail
					end
					res0:32 <<= 1
					mem32[stack + frame.tmp3] = res0:32 // sgpr_lo
					t0:32 = 1
					mem32[stack + frame.saw_vstore] = t0:32
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						a1:32 = mem32[stack + frame.num_bufs]
						invoke _emit_fs_wqm_mask
						if res0 == 0 then
							goto .fail
						end
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, 0xdcd64000
					else
						movi @a1:32, 0xdcc98000
					end
					a2:32 = mem32[stack + frame.tmp3]
					a2:32 <<= 16
					sv0:32 <<= 24
					t0:32 = mem32[stack + frame.tmp1]
					t0:32 <<= 8
					a2:32 |= sv0:32
					a2:32 |= t0:32
					t0:32 = mem32[stack + frame.tmp0]
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						invoke _emit_fs_wqm_restore
						if res0 == 0 then
							goto .fail
						end
					end
					addr_stack @a0, frame.sb
					a1:32 = 0
					a2:32 = mem32[stack + frame.tmp2]
					invoke _sb_set_bit
					goto .op_nx


					// ---- SH_OP_ATOMIC_CAS_U32 (72): dst = cmpswap(buf[(imm>>8)&0xff][src0], exp=src1, des=imm&0xff) ----
					.op_atomic_cas_u32:
					t0:32 = a4:32
					t0:32 &= 0xff                       // desired vreg
					t1:32 = a4:32
					t1:32 >>= 8
					t1:32 &= 0xff                       // buf_id
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t0:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a5:32 = mem32[stack + frame.num_bufs]
					if t1:32 >=u a5:32 then
						goto .fail
					end
					mem32[stack + frame.tmp3] = a1:32   // portable dst vreg
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE              // vDst
					a2:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp2] = a2:32   // vOff
					a3:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp1] = a3:32   // vExpected
					mem32[stack + frame.tmp0] = t1:32   // buf_id
					// AMD global_atomic_cmpswap data pair order: v[scr0+2] = desired, v[scr0+3] = expected!
					a2:32 = t0:32
					a2:32 += RDNA_V0_BASE
					a2:32 |= 0x100
					a0:32 = RDNA_VOP1_MOV_B32
					a1:32 = scr0:32
					a1:32 += 2
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0:32 = RDNA_VOP1_MOV_B32
					a1:32 = scr0:32
					a1:32 += 3
					a2:32 = mem32[stack + frame.tmp1]
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0:32 = mem32[stack + frame.stage]
					a1:32 = mem32[stack + frame.tmp0]   // buf_id
					invoke _buf_sgpr_pair
					if res0:32 >=u 8 then
						goto .fail
					end
					res0:32 <<= 1
					mem32[stack + frame.tmp0] = res0:32 // sgpr_lo
					t0:32 = 1
					mem32[stack + frame.saw_vstore] = t0:32
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						a1:32 = mem32[stack + frame.num_bufs]
						invoke _emit_fs_wqm_mask
						if res0 == 0 then
							goto .fail
						end
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, 0xdcd24000
					else
						movi @a1:32, 0xdcc58000
					end
					a2:32 = mem32[stack + frame.tmp0]
					a2:32 <<= 16
					sv0:32 <<= 24
					t0:32 = scr0:32
					t0:32 += 2
					t0:32 <<= 8
					a2:32 |= sv0:32
					a2:32 |= t0:32
					t0:32 = mem32[stack + frame.tmp2]
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						invoke _emit_fs_wqm_restore
						if res0 == 0 then
							goto .fail
						end
					end
					addr_stack @a0, frame.sb
					a1:32 = 0
					a2:32 = mem32[stack + frame.tmp3]
					invoke _sb_set_bit
					goto .op_nx

					// ---- SH_OP_ATOMIC_ADD_F32 (71): RDNA3 native global_atomic_add_f32; RDNA2 Wave32 CAS loop ----
					.op_atomic_add_f32:
					t1:32 = mem32[stack + frame.num_bufs]
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a4:32 >=u t1:32 then
						goto .fail
					end
					mem32[stack + frame.tmp3] = a1:32   // portable dst vreg
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE              // vDst
					a3:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp0] = a3:32   // vVal
					a2:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp1] = a2:32   // vOff
					a0:32 = mem32[stack + frame.stage]
					a1:32 = a4:32
					invoke _buf_sgpr_pair
					if res0:32 >=u 8 then
						goto .fail
					end
					res0:32 <<= 1
					mem32[stack + frame.tmp2] = res0:32 // sgpr_lo
					t0:32 = 1
					mem32[stack + frame.saw_vstore] = t0:32
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						a1:32 = mem32[stack + frame.num_bufs]
						invoke _emit_fs_wqm_mask
						if res0 == 0 then
							goto .fail
						end
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						// Native GFX11 global_atomic_add_f32 vDst, vOff, vVal, s[sgpr_lo:sgpr_lo+1] glc!
						movi @a1:32, 0xdd5a4000
						a2:32 = mem32[stack + frame.tmp2]
						a2:32 <<= 16
						sv0:32 <<= 24
						t0:32 = mem32[stack + frame.tmp0]
						t0:32 <<= 8
						a2:32 |= sv0:32
						a2:32 |= t0:32
						t0:32 = mem32[stack + frame.tmp1]
						a2:32 |= t0:32
						a0 = out_p
						invoke push2
						if res0 == 0 then
							goto .fail
						end
						t0:32 = mem32[stack + frame.stage]
						if t0:32 == shir.SH_STAGE_FRAGMENT then
							a0 = out_p
							invoke _emit_fs_wqm_restore
							if res0 == 0 then
								goto .fail
							end
						end
						addr_stack @a0, frame.sb
						a1:32 = 0
						a2:32 = mem32[stack + frame.tmp3]
						invoke _sb_set_bit
						goto .op_nx
					end
					// RDNA2 (gfx1030): Wave32 CAS loop preserving outer EXEC in s19 (WQM in s52), safe for vDst==vVal/vOff!
					// 1. global_load_dword v[scr0+3], vOff, s[sgpr_lo:sgpr_lo+1] + s_waitcnt vmcnt(0)
					movi @a1:32, 0xdc308000
					a2:32 = mem32[stack + frame.tmp2]
					a2:32 <<= 16
					t0:32 = scr0:32
					t0:32 += 3
					t0:32 <<= 24
					a2:32 |= t0:32
					t0:32 = mem32[stack + frame.tmp1]
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					// s_waitcnt vmcnt(0) + s_mov_b32 s19, exec_lo
					movi @a1:32, RDNA_S_WAITCNT_VM0
					movi @a2:32, 0xbe93037e
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					// cas_hdr = out_p.count
					t0 = mem64[out_p + RdnaOut.count]
					mem32[stack + frame.tmp3] = t0:32
					// 2. v_add_f32_e32 v[scr0+2], v[scr0+3], vVal
					a0:32 = RDNA_VOP2_ADD_F32
					a1:32 = scr0:32
					a1:32 += 2
					a2:32 = scr0:32
					a2:32 += 3
					a2:32 |= 0x100
					a3:32 = mem32[stack + frame.tmp0]
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					// 3. global_atomic_cmpswap v[scr0+2], vOff, v[scr0+2:scr0+3], s[sgpr_lo:sgpr_lo+1] glc
					movi @a1:32, 0xdcc58000
					a2:32 = mem32[stack + frame.tmp2]
					a2:32 <<= 16
					t0:32 = scr0:32
					t0:32 += 2
					t1:32 = t0:32
					t1:32 <<= 24
					t0:32 <<= 8
					a2:32 |= t1:32
					a2:32 |= t0:32
					t0:32 = mem32[stack + frame.tmp1]
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					// 4. s_waitcnt vmcnt(0) + v_cmp_eq_u32_e32 vcc_lo, v[scr0+2], v[scr0+3]
					movi @a1:32, RDNA_S_WAITCNT_VM0
					movi @a2:32, 0x7d840100
					t0:32 = scr0:32
					t0:32 += 3
					t0:32 <<= 9
					a2:32 |= t0:32
					t0:32 = scr0:32
					t0:32 += 2
					a2:32 |= t0:32
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					// 5. v_mov_b32 v[scr0+3], v[scr0+2] + s_andn2_b32 exec_lo, exec_lo, vcc_lo
					a0:32 = RDNA_VOP1_MOV_B32
					a1:32 = scr0:32
					a1:32 += 3
					a2:32 = scr0:32
					a2:32 += 2
					a2:32 |= 0x100
					invoke enc_vop1
					a1:32 = res0:32
					movi @a2:32, 0x8a7e6a7e
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					// 6. s_cbranch_execnz cas_hdr
					t0 = mem64[out_p + RdnaOut.count]
					mem32[stack + frame.tmp1] = t0:32
					movi @a1:32, 0xbf890000
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp1]
					a2:32 = mem32[stack + frame.tmp3]
					invoke patch_branch
					if res0 == 0 then
						goto .fail
					end
					// 7. s_mov_b32 exec_lo, s19 + v_mov_b32 vDst, v[scr0+3]
					a0:32 = RDNA_VOP1_MOV_B32
					a1:32 = sv0:32
					a2:32 = scr0:32
					a2:32 += 3
					a2:32 |= 0x100
					invoke enc_vop1
					a2:32 = res0:32
					movi @a1:32, 0xbefe0313
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_FRAGMENT then
						a0 = out_p
						invoke _emit_fs_wqm_restore
						if res0 == 0 then
							goto .fail
						end
					end
					goto .op_nx

					// ---- SH_OP_LOAD_SHARED_U32 ----
					.op_load_shared:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp0] = a1:32
					a1:32 += RDNA_V0_BASE
					a1:32 <<= 24
					a2:32 += RDNA_V0_BASE
					a2:32 |= a1:32
					movi @a1:32, 0xd8d80000
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					addr_stack @a0, frame.sb
					a1:32 = RdnaSb.lgkm_lo
					a2:32 = mem32[stack + frame.tmp0]
					invoke _sb_set_bit
					goto .op_nx

					// ---- SH_OP_STORE_SHARED_U32 ----
					.op_store_shared:
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a2:32 += RDNA_V0_BASE
					a3:32 += RDNA_V0_BASE
					a3:32 <<= 8
					a2:32 |= a3:32
					movi @a1:32, 0xd8340000
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_BARRIER ----
					.op_barrier:
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_WAITCNT_ALL
						movi @a2:32, RDNA3_S_WAITCNT_VSCNT0
					else
						movi @a1:32, RDNA_S_WAITCNT_ALL
						movi @a2:32, RDNA_S_WAITCNT_VSCNT0
					end
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_BARRIER
					else
						movi @a1:32, RDNA_S_BARRIER
					end
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_SHARED_BYTES ----
					.op_shared_bytes:
					if a4:32 <u 4 then
						goto .fail
					end
					t0:32 = shir.SH_MAX_SHARED_BYTES
					if a4:32 >u t0:32 then
						goto .fail
					end
					t0:32 = a4:32
					mem64[stack + frame.lds_bytes] = t0
					goto .op_nx

					// ---- SH_OP_IF ----
					.op_if:
					sv0:32 = mem32[stack + frame.cf_depth]
					if sv0:32 >=u shir.SH_CF_MAX_DEPTH then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0:32 = a4:32
					a0:32 &= 0xff
					a1:32 = a4:32
					a1:32 >>= 8
					a1:32 &= 0xff
					if a0:32 >=u shir.SH_CMP_COUNT then
						goto .fail
					end
					if a1:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .fail
					end
					a2:32 += RDNA_V0_BASE
					a3:32 += RDNA_V0_BASE
					a4 = mem64[out_p + RdnaOut.gen]
					invoke enc_vcmp
					a1:32 = res0:32
					a2:32 = sv0:32
					a2:32 += RDNA_SGPR_CF0
					a2:32 <<= 16
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @t0:32, 0xbe80206a
					else
						movi @t0:32, 0xbe803c6a
					end
					a2:32 |= t0:32
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					t0 = mem64[out_p + RdnaOut.count]
					addr_stack @t1, frame.cf_kind
					a1:32 = RDNA_CF_IF
					mem8[t1 + sv0] = a1:32
					addr_stack @t1, frame.cf_idx
					mem32[t1 + sv0 * 4] = t0:32
					sv0:32 += 1
					mem32[stack + frame.cf_depth] = sv0:32
					t0:32 = mem32[stack + frame.max_cf_depth]
					if sv0:32 >u t0:32 then
						mem32[stack + frame.max_cf_depth] = sv0:32
					end
					goto .emit_cb_execz

					// ---- SH_OP_ELSE ----
					.op_else:
					sv0:32 = mem32[stack + frame.cf_depth]
					if sv0:32 == 0 then
						goto .fail
					end
					sv0:32 -= 1
					addr_stack @t1, frame.cf_kind
					t0:32 = mem8[t1 + sv0]
					if t0:32 ~= RDNA_CF_IF then
						goto .fail
					end
					addr_stack @t1, frame.cf_idx
					a1:32 = mem32[t1 + sv0 * 4]
					a2 = mem64[out_p + RdnaOut.count]
					a0 = out_p
					invoke patch_branch
					if res0 == 0 then
						goto .fail
					end
					a1:32 = sv0:32
					a1:32 += RDNA_SGPR_CF0
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @t0:32, 0x917e7e00
					else
						movi @t0:32, 0x8a7e7e00
					end
					a1:32 |= t0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					t0 = mem64[out_p + RdnaOut.count]
					addr_stack @t1, frame.cf_kind
					a1:32 = RDNA_CF_IF_ELSE
					mem8[t1 + sv0] = a1:32
					addr_stack @t1, frame.cf_idx
					mem32[t1 + sv0 * 4] = t0:32
					goto .emit_cb_execz

					// ---- SH_OP_ENDIF ----
					.op_endif:
					sv0:32 = mem32[stack + frame.cf_depth]
					if sv0:32 == 0 then
						goto .fail
					end
					sv0:32 -= 1
					mem32[stack + frame.cf_depth] = sv0:32
					addr_stack @t1, frame.cf_kind
					t0:32 = mem8[t1 + sv0]
					if t0:32 ~= RDNA_CF_IF then
						if t0:32 ~= RDNA_CF_IF_ELSE then
							goto .fail
						end
					end
					addr_stack @t1, frame.cf_idx
					a1:32 = mem32[t1 + sv0 * 4]
					a2 = mem64[out_p + RdnaOut.count]
					a0 = out_p
					invoke patch_branch
					if res0 == 0 then
						goto .fail
					end
					a1:32 = sv0:32
					a1:32 += RDNA_SGPR_CF0
					a1:32 <<= 8
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @t0:32, 0x8c7e007e
					else
						movi @t0:32, 0x887e007e
					end
					a1:32 |= t0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_WHILE_BEGIN ----
					.op_while_begin:
					sv0:32 = mem32[stack + frame.cf_depth]
					if sv0:32 >=u shir.SH_CF_MAX_DEPTH then
						goto .fail
					end
					a1:32 = sv0:32
					a1:32 += RDNA_SGPR_CF0
					a1:32 <<= 16
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @t0:32, 0xbe80007e
					else
						movi @t0:32, 0xbe80037e
					end
					a1:32 |= t0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					t0 = mem64[out_p + RdnaOut.count]
					addr_stack @t1, frame.cf_kind
					a1:32 = RDNA_CF_WHILE_HDR
					mem8[t1 + sv0] = a1:32
					addr_stack @t1, frame.cf_hdr
					mem32[t1 + sv0 * 4] = t0:32
					sv0:32 += 1
					mem32[stack + frame.cf_depth] = sv0:32
					t0:32 = mem32[stack + frame.max_cf_depth]
					if sv0:32 >u t0:32 then
						mem32[stack + frame.max_cf_depth] = sv0:32
					end
					goto .op_nx

					// ---- SH_OP_WHILE_COND ----
					.op_while_cond:
					sv0:32 = mem32[stack + frame.cf_depth]
					if sv0:32 == 0 then
						goto .fail
					end
					sv0:32 -= 1
					addr_stack @t1, frame.cf_kind
					t0:32 = mem8[t1 + sv0]
					if t0:32 ~= RDNA_CF_WHILE_HDR then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0:32 = a4:32
					a0:32 &= 0xff
					a1:32 = a4:32
					a1:32 >>= 8
					a1:32 &= 0xff
					if a0:32 >=u shir.SH_CMP_COUNT then
						goto .fail
					end
					if a1:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .fail
					end
					a2:32 += RDNA_V0_BASE
					a3:32 += RDNA_V0_BASE
					a4 = mem64[out_p + RdnaOut.gen]
					invoke enc_vcmp
					a1:32 = res0:32
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a2:32, 0x8b7e6a7e
					else
						movi @a2:32, 0x877e6a7e
					end
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					t0 = mem64[out_p + RdnaOut.count]
					addr_stack @t1, frame.cf_kind
					a1:32 = RDNA_CF_WHILE_COND
					mem8[t1 + sv0] = a1:32
					addr_stack @t1, frame.cf_idx
					mem32[t1 + sv0 * 4] = t0:32
					goto .emit_cb_execz

					// ---- SH_OP_WHILE_END ----
					.op_while_end:
					sv0:32 = mem32[stack + frame.cf_depth]
					if sv0:32 == 0 then
						goto .fail
					end
					sv0:32 -= 1
					mem32[stack + frame.cf_depth] = sv0:32
					addr_stack @t1, frame.cf_kind
					t0:32 = mem8[t1 + sv0]
					if t0:32 ~= RDNA_CF_WHILE_COND then
						goto .fail
					end
					t0 = mem64[out_p + RdnaOut.count]
					mem32[stack + frame.tmp0] = t0:32
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_BRANCH_BASE
					else
						movi @a1:32, RDNA_S_BRANCH_BASE
					end
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					addr_stack @t1, frame.cf_hdr
					a2:32 = mem32[t1 + sv0 * 4]
					a1:32 = mem32[stack + frame.tmp0]
					a0 = out_p
					invoke patch_branch
					if res0 == 0 then
						goto .fail
					end
					addr_stack @t1, frame.cf_idx
					a1:32 = mem32[t1 + sv0 * 4]
					a2 = mem64[out_p + RdnaOut.count]
					a0 = out_p
					invoke patch_branch
					if res0 == 0 then
						goto .fail
					end
					a1:32 = sv0:32
					a1:32 += RDNA_SGPR_CF0
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @t0:32, 0xbefe0000
					else
						movi @t0:32, 0xbefe0300
					end
					a1:32 |= t0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_BARY_F (45) ----
					.op_bary_f:
					t1:32 = mem32[stack + frame.stage]
					if t1:32 ~= shir.SH_STAGE_FRAGMENT then
						goto .fail
					end
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u 12 then
						goto .fail
					end
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, 0xce000000
						a2:32 <<= 8
						a1:32 |= a2:32
						a1:32 |= scr0:32
						a0 = out_p
						invoke push_word
						if res0 == 0 then
							goto .fail
						end
						movi @a1:32, 0xcd000000
						a1:32 |= sv0:32
						t0:32 = scr0:32
						t0:32 |= 0x100
						a2:32 = t0:32
						t1:32 = 0x100
						t1:32 <<= 9
						a2:32 |= t1:32
						t0:32 <<= 18
						a2:32 |= t0:32
						a0 = out_p
						invoke push2
						if res0 == 0 then
							goto .fail
						end
						movi @a1:32, 0xcd010000
						a1:32 |= sv0:32
						a2:32 = scr0:32
						a2:32 |= 0x100
						t0:32 = 0x101
						t0:32 <<= 9
						a2:32 |= t0:32
						t1:32 = sv0:32
						t1:32 |= 0x100
						t1:32 <<= 18
						a2:32 |= t1:32
						a0 = out_p
						invoke push2
						if res0 == 0 then
							goto .fail
						end
						goto .op_nx
					end
					sv0:32 <<= 18
					a2:32 <<= 8
					sv0:32 |= a2:32
					movi @a1:32, 0xc8000000
					a1:32 |= sv0:32
					movi @a2:32, 0xc8010001
					a2:32 |= sv0:32
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					// ---- SH_OP_SAMPLE_TEX2D (46) — FS (implicit LOD), VS & CS (explicit LOD 0 via image_sample_lz) ----
					.op_sample_tex2d:
					t1:32 = mem32[stack + frame.stage]
					if t1:32 == 0 then
						// Compute stage uses buf3 slot (s[6:7]) for texture descriptor table -> max 3 storage bufs
						t0:32 = mem32[stack + frame.num_bufs]
						if t0:32 >u 3 then
							goto .fail
						end
					end
					if a1:32 >=u shir.VREG_MAX - 3 then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a4:32 >=u 16 then
						goto .fail
					end
					sv0:32 = a4:32
					sv0:32 <<= 5
					t0:32 = a4:32
					t0:32 <<= 4
					sv0:32 += t0:32
					// sbase: FS uses s[0:1] (0); CS and VS use s[6:7] (3).
					// T#/S# scratch: CS, VS, and multi-buffer FS (num_bufs > 1) use s[56:63]/s[64:67]
					// so s[8:15] (VS buffers 0..3 / FS buffers 2..3) and s[12:13] (FS prim_mask/exec_save) are never clobbered!
					t0:32 = 3
					a5:32 = 1
					if t1:32 == shir.SH_STAGE_FRAGMENT then
						t0:32 = 0
						a3:32 = mem32[stack + frame.num_bufs]
						if a3:32 <=u 1 then
							a5:32 = 0
						end
					end
					mem32[stack + frame.tmp0] = t0:32
					mem32[stack + frame.tmp1] = a5:32
					if a5:32 ~= 0 then
						movi @a1:32, 0xf40c0e00
					else
						movi @a1:32, 0xf40c0200
					end
					a1:32 |= t0:32
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a2:32, 0xf8000000
					else
						movi @a2:32, 0xfa000000
					end
					a2:32 |= sv0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					sv0:32 += 32
					t0:32 = mem32[stack + frame.tmp0]
					a5:32 = mem32[stack + frame.tmp1]
					if a5:32 ~= 0 then
						movi @a1:32, 0xf4081000
					else
						movi @a1:32, 0xf4080400
					end
					a1:32 |= t0:32
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a2:32, 0xf8000000
					else
						movi @a2:32, 0xfa000000
					end
					a2:32 |= sv0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_WAITCNT_LGKM0
					else
						movi @a1:32, RDNA_S_WAITCNT_LGKM0
					end
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					t0 = 0
					mem64[stack + frame.sb + RdnaSb.lgkm_lo] = t0
					mem64[stack + frame.sb + RdnaSb.lgkm_hi] = t0
					a5 = op_idx
					a5 <<= 3
					a5 += ops_p
					t0:32 = mem8[a5 + shir.ShaderIrOp.src0]
					t0:32 += RDNA_V0_BASE
					t1:32 = scr0:32
					t1:32 <<= 17
					movi @a1:32, 0x7e000300
					a1:32 |= t1:32
					a1:32 |= t0:32
					t0:32 = mem8[a5 + shir.ShaderIrOp.src1]
					t0:32 += RDNA_V0_BASE
					t1:32 = scr0:32
					t1:32 += 1
					t1:32 <<= 17
					movi @a2:32, 0x7e000300
					a2:32 |= t1:32
					a2:32 |= t0:32
					a0 = out_p
					invoke push_pair
					if res0 == 0 then
						goto .fail
					end
					a5 = op_idx
					a5 <<= 3
					a5 += ops_p
					t0:32 = mem8[a5 + shir.ShaderIrOp.dst]
					sv0:32 = t0:32
					t0:32 += RDNA_V0_BASE
					t0:32 <<= 8
					t1 = mem64[out_p + RdnaOut.gen]
					a3:32 = mem32[stack + frame.stage]
					a5:32 = mem32[stack + frame.tmp1]
					if t1:32 == RDNA_GEN_3 then
						if a3:32 ~= shir.SH_STAGE_FRAGMENT then
							movi @a1:32, 0xf07c0f04
						else
							movi @a1:32, 0xf06c0f04
						end
						if a5:32 ~= 0 then
							movi @a2:32, 0x400e0000     // srsrc=s[56:63], ssamp=s[64:67]
						else
							movi @a2:32, 0x10020000
						end
					else
						if a3:32 ~= shir.SH_STAGE_FRAGMENT then
							movi @a1:32, 0xf09c0f08
						else
							movi @a1:32, 0xf0800f08
						end
						if a5:32 ~= 0 then
							movi @a2:32, 0x020e0000     // srsrc=s[56:63], ssamp=s[64:67]
						else
							movi @a2:32, 0x00820000
						end
					end
					a2:32 |= t0:32
					a2:32 |= scr0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					// Defer vmcnt(0) for all 4 RGBA destination registers dst..dst+3
					addr_stack @a0, frame.sb
					a1:32 = 0
					a2:32 = sv0:32
					invoke _sb_set_bit
					addr_stack @a0, frame.sb
					a1:32 = 0
					a2:32 = sv0:32
					a2:32 += 1
					invoke _sb_set_bit
					addr_stack @a0, frame.sb
					a1:32 = 0
					a2:32 = sv0:32
					a2:32 += 2
					invoke _sb_set_bit
					addr_stack @a0, frame.sb
					a1:32 = 0
					a2:32 = sv0:32
					a2:32 += 3
					invoke _sb_set_bit
					goto .op_nx

					// ---- SH_OP_DDX (56) / SH_OP_DDY (57) ----
					.ddxy_stage:
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t1:32 = mem32[stack + frame.stage]
					if t1:32 == shir.SH_STAGE_FRAGMENT then
						if a0:32 == shir.SH_OP_DDX then
							movi @t0:32, 0xd8d480a0
							movi @sv0:32, 0xd8d480f5
						else
							movi @t0:32, 0xd8d48044
							movi @sv0:32, 0xd8d480ee
						end
					else
						if t1:32 ~= shir.SH_STAGE_COMPUTE then
							goto .fail
						end
						if a0:32 == shir.SH_OP_DDX then
							movi @t0:32, 0xd8d4001e
							movi @sv0:32, 0xd8d4003e
						else
							movi @t0:32, 0xd8d40017
							movi @sv0:32, 0xd8d40117
						end
					end
					a1:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp1] = a1:32
					a2:32 += RDNA_V0_BASE
					mem32[stack + frame.tmp0] = a2:32
					a1:32 = t0:32
					t1:32 = scr0:32
					t1:32 <<= 24
					a2:32 |= t1:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.tmp0]
					a1:32 = sv0:32
					a2:32 = scr0:32
					a2:32 += 1
					a2:32 <<= 24
					a2:32 |= t0:32
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_WAITCNT_LGKM0
					else
						movi @a1:32, RDNA_S_WAITCNT_LGKM0
					end
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					t0 = 0
					mem64[stack + frame.sb + RdnaSb.lgkm_lo] = t0
					mem64[stack + frame.sb + RdnaSb.lgkm_hi] = t0
					a0:32 = RDNA_VOP2_SUB_F32
					a1:32 = mem32[stack + frame.tmp1]
					a2:32 = scr0:32
					a2:32 += 1
					a2:32 |= 0x100
					a3:32 = scr0:32
					invoke enc_vop2
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.op_cmp:
					// ---- SH_OP_CMP (58) ----
					if a1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					sv0:32 = a1:32
					sv0:32 += RDNA_V0_BASE
					a0:32 = a4:32
					a0:32 &= 0xff
					a1:32 = a4:32
					a1:32 >>= 8
					if a0:32 >=u shir.SH_CMP_COUNT then
						goto .fail
					end
					if a1:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .fail
					end
					a2:32 += RDNA_V0_BASE
					a3:32 += RDNA_V0_BASE
					a4 = mem64[out_p + RdnaOut.gen]
					invoke enc_vcmp
					a1:32 = res0:32
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					movi @a1:32, 0xd5010000
					a1:32 |= sv0:32
					movi @a2:32, 0x01a90280
					a0 = out_p
					invoke push2
					if res0 == 0 then
						goto .fail
					end
					goto .op_nx

					.emit_cb_execz:
					t1 = mem64[out_p + RdnaOut.gen]
					if t1:32 == RDNA_GEN_3 then
						movi @a1:32, RDNA3_S_CB_EXECZ_BASE
					else
						movi @a1:32, RDNA_S_CB_EXECZ_BASE
					end
					a0 = out_p
					invoke push_word
					if res0 == 0 then
						goto .fail
					end

					.op_nx:
					op_idx += 1
					goto .op_lp

					.after_ops:
					t0:32 = mem32[stack + frame.cf_depth]
					if t0:32 ~= 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.saw_end]
					if t0:32 == 0 then
						goto .fail
					end

					// Pad code to 256-byte (64-dword) alignment with s_nop 0 (marked GENERATED | PADDING)
					movi @t0:32, shir.SHPROV_NONE
					mem32[out_p + RdnaOut.cur_op] = t0:32
					t0:32 = shir.SHPROV_FLG_GENERATED | shir.SHPROV_FLG_PADDING
					mem32[out_p + RdnaOut.cur_flags] = t0:32
					.pad_lp:
					t0 = mem64[out_p + RdnaOut.count]
					t0 &= RDNA_CODE_ALIGN_DW - 1
					if t0 == 0 then
						goto .pad_done
					end
					a0 = out_p
					movi @a1:32, RDNA_S_NOP_0
					invoke push_word
					if res0 == 0 then
						goto .fail
					end
					goto .pad_lp

					.pad_done:
					// Populate ShaderArtifact
					ops_p = mem64[stack + frame.art_ptr]
					t0 = mem64[out_p + RdnaOut.count]
					t1 = t0
					t1 <<= 2                    // code_bytes = dwords * 4
					mem64[ops_p + shir.ShaderArtifact.code_bytes] = t1
					mem32[ops_p + shir.ShaderArtifact.instr_units] = t0:32
					t0:32 = scr0:32
					t0:32 += 4                  // full_regs = vScr0 + 4
					mem32[ops_p + shir.ShaderArtifact.full_regs] = t0:32
					t0:32 = mem32[stack + frame.stage]
					if t0:32 == shir.SH_STAGE_VERTEX then
						t1:32 = mem32[stack + frame.vs_params]
					else
						t1 = mem64[stack + frame.lds_bytes]
						if t1 ~= 0 then
							t1 += 511
							t1 >>= 9
						end
					end
					mem32[ops_p + shir.ShaderArtifact.const_vec4s] = t1:32
					t0:32 = 0
					mem32[ops_p + shir.ShaderArtifact.buf_cbase] = t0:32
					t0:32 = RDNA_SGPR_UNIF0
					mem32[ops_p + shir.ShaderArtifact.user_cbase] = t0:32
					t0:32 = mem32[stack + frame.max_cf_depth]
					t1:32 = mem32[stack + frame.stage]
					if t1:32 == shir.SH_STAGE_FRAGMENT then
						a0:32 = mem32[stack + frame.mrt_cfg]
						a1:32 = a0:32
						a1:32 &= 0xf
						if a1:32 ~= 0 then
							a1:32 <<= 8
							t0:32 |= a1:32          // flags[11:8]  = active MRT mask (1..15)
							a0:32 >>= 8
							a0:32 &= 0xffff
							a0:32 <<= 12
							t0:32 |= a0:32          // flags[27:12] = 4x4-bit MRT formats
						end
					end
					mem32[ops_p + shir.ShaderArtifact.flags] = t0:32

					// Emit register allocation records if prov sink is active
					out_p = mem64[out_p + RdnaOut.prov]
					if out_p == 0 then
						goto .ret_ok
					end
					ops_p = mem64[ops_p + shir.ShaderArtifact.code_bytes]
					// 1) Virtual registers v0..max_vreg -> VGPR v4..v(4+max_vreg)
					op_idx:32 = mem32[stack + frame.max_vreg]
					sv0:32 = 0
					.reg_v_lp:
					if sv0:32 >u op_idx:32 then
						goto .reg_scr
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = ops_p:32
					a3:32 = sv0:32
					a4:32 = sv0:32
					a4:32 += RDNA_V0_BASE
					invoke reg_push
					sv0:32 += 1
					goto .reg_v_lp
					.reg_scr:
					// 2) Scratch VGPRs vScr0..vScr0+3
					sv0:32 = 0
					.reg_s_lp:
					if sv0:32 >=u 4 then
						goto .reg_cf
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = ops_p:32
					movi @a3:32, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_VGPR << 16) | (shir.SHREG_FLG_SCRATCH << 24)
					a4:32 = scr0:32
					a4:32 += sv0:32
					invoke reg_push
					sv0:32 += 1
					goto .reg_s_lp
					.reg_cf:
					// 3) Control-flow save SGPRs s20..s(20+max_cf-1)
					op_idx:32 = mem32[stack + frame.max_cf_depth]
					sv0:32 = 0
					.reg_cf_lp:
					if sv0:32 >=u op_idx:32 then
						goto .ret_ok
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = ops_p:32
					movi @a3:32, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_SGPR << 16) | (shir.SHREG_FLG_CF_SAVE << 24)
					a4:32 = sv0:32
					a4:32 += RDNA_SGPR_CF0
					invoke reg_push
					sv0:32 += 1
					goto .reg_cf_lp

					.ret_ok:
					res0 = 1
					goto .done

					.fail:
					res0 = 0
					.done:
				end
				ret
			end

	end
	end

	region text_v2
	align 4
	// ============================================================================
	// ShaderIr v2 Unbounded Bindless Lowerer (<= 4 GP args, full 6-ABI parity)
	// ============================================================================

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
					// GFX10.3 scratch_load_dword vTmp, v250, off (saddr=0x7d, vaddr=v250)
					a0 := ctx_s
					a1:32 = RDNA_V2_SCR0 + 6
					a2:32 = off_s:32
					invoke _v2_mov_imm
					movi @a1:32, 0xdc304000
					a2:32 = tmp_s:32
					a2:32 <<= 24
					movi @t0:32, 0x007d0000 | (RDNA_V2_SCR0 + 6)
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
					// GFX10.3 scratch_store_dword v250, vTmp, off (saddr=0x7d, vaddr=v250)
					a0 := ctx_s
					a1:32 = RDNA_V2_SCR0 + 6
					a2:32 = off_s:32
					invoke _v2_mov_imm
					movi @a1:32, 0xdc704000
					a2:32 = tmp_s:32
					a2:32 <<= 8
					movi @t0:32, 0x007d0000 | (RDNA_V2_SCR0 + 6)
					a2:32 |= t0:32
					a0 := ctx_s
					invoke _v2_push2
				end
			end
			ret
		end

	// _v2_emit_bindless(arg0=ctx, arg1=op_ptr) — lowers ShaderIrOp2 opcodes 83..90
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
					a2:32 = RDNA_V2_SCR0 + 3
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
						a2:32 = RDNA_V2_SCR0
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
					a2:32 = RDNA_V2_SCR0
					invoke _v2_load_src
					if res:32 ~= RDNA_V2_SCR0 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = RDNA_V2_SCR0
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = RDNA_V2_SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= RDNA_V2_SCR0 + 1 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = RDNA_V2_SCR0 + 2
					invoke _v2_dst_reg
					v_dst:32 = res:32
					// If imm32 > 0xfff, add imm32 into v[SCR0:SCR0+1] with 64-bit carry
					t0:32 = mem32[stack + frame.imm_v]
					if t0:32 >u 0xfff then
						a0 := ctx
						a1:32 = RDNA_V2_SCR0 + 6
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
					movi @t0:32, 0x007d0000 | RDNA_V2_SCR0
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
					a2:32 = RDNA_V2_SCR0
					invoke _v2_load_src
					if res:32 ~= RDNA_V2_SCR0 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = RDNA_V2_SCR0
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = RDNA_V2_SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= RDNA_V2_SCR0 + 1 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = RDNA_V2_SCR0 + 2
					invoke _v2_load_src
					v_dst:32 = res:32
					t0:32 = mem32[stack + frame.imm_v]
					if t0:32 >u 0xfff then
						a0 := ctx
						a1:32 = RDNA_V2_SCR0 + 6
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
					movi @t0:32, 0x007d0000 | RDNA_V2_SCR0
					a2:32 |= t0:32
					a0 := ctx
					invoke _v2_push2
					goto .bl_done
				end

				if t0:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
					// (dst..dst+3) = sample2d(tex=imm32&0xffff, samp=imm32>>16, u=src0, v=src1)
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = RDNA_V2_SCR0
					invoke _v2_load_src
					if res:32 ~= RDNA_V2_SCR0 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = RDNA_V2_SCR0
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = RDNA_V2_SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= RDNA_V2_SCR0 + 1 then
						a3:32 = res:32
						a3:32 |= 0x100
						a0 := ctx
						a1:32 = RDNA_VOP1_MOV_B32
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_vop1
					end
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					a1:32 &= 0xffff
					a2:32 = RDNA_V2_SCR0 + 2
					invoke _v2_load_src
					v_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					a1:32 >>= 16
					a2:32 = RDNA_V2_SCR0 + 3
					invoke _v2_load_src
					v_off:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = RDNA_V2_SCR0 + 4
					invoke _v2_dst_reg
					v_dst:32 = res:32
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
					// image_sample_lz v[dst..dst+3], v[SCR0:SCR0+1], s[56:63], s[64:67] dmask:0xf dim:2D
					movi @a1:32, 0xf09c0f08
					a2:32 = v_dst:32
					a2:32 &= 0xff
					a2:32 <<= 8
					movi @t0:32, 0x020e0000 | RDNA_V2_SCR0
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
					a2:32 = RDNA_V2_SCR0
					invoke _v2_load_src
					v_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = RDNA_V2_SCR0 + 1
					invoke _v2_load_src
					v_off:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = RDNA_V2_SCR0 + 2
					invoke _v2_load_src
					v_dst:32 = res:32
				else
					// dst=dst_vreg, src0=idx, src1=byte_off
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = RDNA_V2_SCR0
					invoke _v2_load_src
					v_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = RDNA_V2_SCR0 + 1
					invoke _v2_load_src
					v_off:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = RDNA_V2_SCR0 + 2
					invoke _v2_dst_reg
					v_dst:32 = res:32
					t0:32 = mem32[stack + frame.op_c]
					if t0:32 == shir.SH_OP_ATOMIC_BINDLESS_U32 then
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xffffff
						a2:32 = RDNA_V2_SCR0 + 3
						invoke _v2_load_src
						mem32[stack + frame.pv0] = res:32
					elseif t0:32 == shir.SH_OP_ATOMIC_CAS_BINDLESS then
						// Pack v[SCR0+4] = desired, v[SCR0+5] = expected for global_atomic_cmpswap
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 >>= 16
						a2:32 = RDNA_V2_SCR0 + 4
						invoke _v2_load_src
						if res:32 ~= RDNA_V2_SCR0 + 4 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = RDNA_V2_SCR0 + 4
							invoke _v2_vop1
						end
						a0 := ctx
						a1:32 = mem32[stack + frame.imm_v]
						a1:32 &= 0xffff
						a2:32 = RDNA_V2_SCR0 + 5
						invoke _v2_load_src
						if res:32 ~= RDNA_V2_SCR0 + 5 then
							a3:32 = res:32
							a3:32 |= 0x100
							a0 := ctx
							a1:32 = RDNA_VOP1_MOV_B32
							a2:32 = RDNA_V2_SCR0 + 5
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
					movi @t1:32, 0x00080000 | ((RDNA_V2_SCR0 + 4) << 8)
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
				a1:32 = RDNA_V2_HW_AVAIL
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

					if t0:32 == shir.SH_OP_END then
						a0 := ctx_p
						movi @a1:32, RDNA_S_ENDPGM
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_MOV_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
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
						a2:32 = RDNA_V2_SCR0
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
							a1:32 = RDNA_V2_SCR0 + 1
							invoke _v2_mov_imm
							// v_mul_lo_u32 vDst, s[16+c], v[SCR0+1]
							movi @a1:32, 0xd5690000
							a1:32 |= vd:32
							a2:32 = vs0:32
							a2:32 += RDNA_SGPR_WGID_X
							movi @t0:32, (0x100 | (RDNA_V2_SCR0 + 1)) << 9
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_V2_SCR0 + 2
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a3:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_V2_SCR0 + 2
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a3:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
					elseif t0:32 == shir.SH_OP_FMA then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						a2:32 = RDNA_V2_SCR0 + 2
						invoke _v2_load_src
						vd:32 = res:32
						// v_fma_f32 vDst, vS0, vS1, vS2 (VOP3 0x14b)
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 3
						invoke _v2_dst_reg
						movi @a1:32, 0xd54b0000
						a1:32 |= res:32
						a2:32 = vd:32
						a2:32 |= 0x100
						a2:32 <<= 18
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_load_src
						vs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 2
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
						a2:32 = RDNA_V2_SCR0
						invoke _v2_load_src
						vs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = RDNA_V2_SCR0 + 1
						invoke _v2_dst_reg
						vd:32 = res:32
						a0 := ctx_p
						a1:32 = RDNA_V2_SCR0 + 2
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a3:32 = RDNA_V2_SCR0 + 2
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
				a1:32 = mem32[stack + frame.used_hw]
				a1:32 += RDNA_V0_BASE + 8       // v0..v3 + coalesced VGPRs + 8 scratch VGPRs
				if a1:32 >u 256 then
					a1:32 = 256
				end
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
