// std/gpu/adreno/ir3_v2.asm — Layer 1: Unbounded Bindless Adreno A7xx ir3 (ShaderIr2) Lowering Backend
// Dependencies: Layer 1 (std/gpu/shader_ir.asm). 0 bytes on import, 6-ABI pin-safe.

module_version 1, 0, 0

import "../shader_ir.asm" as shir

// ---- Hardware Register IDs & Constants ----
IR3_REG_LOCAL_X    = 0          // r0.x
IR3_REG_V0_BASE    = 4          // r1.x for CS/FS (v0..v31 -> regid 4..35)
IR3_REG_V0_BASE_VS = 12         // r3.x for VS (disjoint from r0=in_pos, r1=in_col, r2=in_uv)
IR3_REG_SCR0_LO    = 20         // r5.x when max_vreg < 16 (CS/FS)
IR3_REG_SCR0_HI    = 36         // r9.x when max_vreg >= 16 (CS/FS)
IR3_REG_WGID_X     = 192        // r48.x (0xc0 shared high GPR)
IR3_REG_P0_X       = 248        // p0.x (regid 62*4+0, hardware predicate register)
IR3_FULL_REGS_LO   = 6          // per-fiber r0..r5 (excludes r48 shared GPRs)
IR3_FULL_REGS_HI   = 10         // per-fiber r0..r9 (v0..v31 + r9 scratch)
IR3_INSTR_ALIGN    = 16         // A7xx SP_CS_INSTR_SIZE unit = 16 insns (128 bytes)

// ---- ir3 Cat1 Type IDs (src/freedreno/isa/ir3-common.xml) ----
IR3_TYPE_F16     = 0 // advise:ignore enum-opportunity
IR3_TYPE_F32     = 1
IR3_TYPE_U16     = 2
IR3_TYPE_U32     = 3
IR3_TYPE_S32     = 5

// ---- ir3 Cat2 Opcodes (src/freedreno/isa/ir3-cat2.xml) ----
IR3_OPC_ADD_F    = 0 // advise:ignore enum-opportunity
IR3_OPC_MIN_F    = 1
IR3_OPC_MAX_F    = 2
IR3_OPC_MUL_F    = 3
IR3_OPC_CMPS_F   = 5
IR3_OPC_ABSNEG_F = 6
IR3_OPC_FLOOR_F  = 9
IR3_OPC_ADD_U    = 16
IR3_OPC_SUB_U    = 18
IR3_OPC_CMPS_U   = 20 // advise:ignore enum-opportunity
IR3_OPC_CMPS_S   = 21
IR3_OPC_MIN_U    = 22
IR3_OPC_MIN_S    = 23
IR3_OPC_MAX_U    = 24
IR3_OPC_MAX_S    = 25
IR3_OPC_AND_B    = 28
IR3_OPC_OR_B     = 29
IR3_OPC_XOR_B    = 31
IR3_OPC_MUL_U24  = 48
IR3_OPC_MULL_U   = 50
IR3_OPC_SHL_B    = 54
IR3_OPC_SHR_B    = 55
IR3_OPC_ASHR_B   = 56

// ---- ir3 Cat4 SFU Opcodes (src/freedreno/isa/ir3-cat4.xml) ----
IR3_CAT4_RCP     = 0 // advise:ignore enum-opportunity
IR3_CAT4_RSQ     = 1
IR3_CAT4_LOG2    = 2
IR3_CAT4_EXP2    = 3
IR3_CAT4_SIN     = 4
IR3_CAT4_COS     = 5
IR3_CAT4_SQRT    = 6

IR3_COND_LT      = 0

// ---- Structured Control-Flow Frame Kinds ----
IR3_CF_IF         = 1 // advise:ignore enum-opportunity
IR3_CF_IF_ELSE    = 2
IR3_CF_WHILE_HDR  = 3
IR3_CF_WHILE_COND = 4

// ---- ShaderIr v2 Unbounded Lowering Context (64 bytes, caller-stack owned) ----
HW_AVAIL = 28            // r1.x..r7.w (28 coalesced physical 32-bit GPRs)
SCR0     = 32            // r8.x..r9.w (8 internal scratch/spill GPRs)

struct Ir3V2Ctx, layout=c
	out_base:     u64           // +0: u64* output machine-code buffer
	out_cnt:      u64           // +8: emitted 64-bit instruction count
	out_cap:      u64           // +16: capacity in 64-bit instructions
	reg_map:      u64           // +24: u32* regalloc_linear_v2 map
	cf_stack:     u64           // +32: dynamic control-flow stack (16B/entry)
	cf_sp:        u32           // +40: current CF depth
	cf_cap:       u32           // +44: max CF entries in scratch
	max_vreg:     u32           // +48: ir2.max_vreg
	err:          u32           // +52: sticky overflow/invalid flag
	stage:        u32           // +56: SH_STAGE_*
	v0_base:      u32           // +60: 4 (CS/FS) or 12 (VS)
	local_x:      u32           // +64: workgroup local_x (for per-fiber spill stride)
	spill_stride: u32           // +68: num_spills * 4 bytes per fiber
end
assert Ir3V2Ctx.SIZE == 72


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

	contract _v2_mov_imm
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_mov_gpr
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_cat2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_addr64_const
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract _v2_ldg
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	contract _v2_stg
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_dst_reg
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _v2_load_src
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	contract _v2_store_dst
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	contract _v2_emit_bindless
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 240
		stack_net 0
	end

	// hydro: function lower_v2(desc: *const shir.ShaderLowerDesc): i64
	contract lower_v2
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 448
		stack_net 0
	end


	region text, align=4
	align 4
	// ============================================================================
	// ShaderIr v2 Unbounded Bindless Lowerer (<= 4 GP args, full 6-ABI parity)
	// ============================================================================

	// _v2_push(arg0=ctx, arg1=insn64)
	_v2_push:
		do
			let ctx @ abi.arg0, insn @ abi.arg1, cnt @ abi.arg2
			let cap @ abi.t0, ptr @ abi.t1
			cnt = mem64[ctx + Ir3V2Ctx.out_cnt]
			cap = mem64[ctx + Ir3V2Ctx.out_cap]
			if cnt >=u cap then
				cap:32 = 1
				mem32[ctx + Ir3V2Ctx.err] = cap:32
				ret
			end
			ptr = mem64[ctx + Ir3V2Ctx.out_base]
			mem64[ptr + cnt * 8] = insn
			cnt += 1
			mem64[ctx + Ir3V2Ctx.out_cnt] = cnt
			ret
		end

	// _v2_mov_imm(arg0=ctx, arg1=dst_gpr, arg2=imm32)
	_v2_mov_imm:
		do
			let ctx @ abi.arg0, dst_g @ abi.arg1, imm @ abi.arg2
			let acc @ abi.t0, tmp @ abi.t1
			dst_g &= 0xff
			tmp:32 = imm:32                 // zero-extend 32 -> 64
			movi @acc, (1 << 61) | (1 << 50) | (IR3_TYPE_U32 << 46) | (IR3_TYPE_U32 << 53)
			dst_g <<= 32
			acc |= dst_g
			acc |= tmp
			dst_g := acc
			tail_invoke _v2_push
		end

	// _v2_mov_gpr(arg0=ctx, arg1=dst_gpr, arg2=src_gpr)
	_v2_mov_gpr:
		do
			let ctx @ abi.arg0, dst_g @ abi.arg1, src_g @ abi.arg2
			let acc @ abi.t0
			dst_g &= 0xff
			src_g &= 0xff
			movi @acc, (1 << 61) | (IR3_TYPE_U32 << 46) | (IR3_TYPE_U32 << 53)
			dst_g <<= 32
			acc |= dst_g
			acc |= src_g
			dst_g := acc
			tail_invoke _v2_push
		end

	// _v2_cat2(arg0=ctx, arg1=opc|(cond<<8), arg2=dst_gpr, arg3=src1|(src2<<16))
	_v2_cat2:
		do
			let ctx @ abi.arg0, opc_c @ abi.arg1, dst_g @ abi.arg2, srcs @ abi.arg3
			let acc @ abi.t0, tmp @ abi.t1
			movi @acc, (2 << 61) | (1 << 52)
			tmp := opc_c
			tmp &= 0x3f
			tmp <<= 53
			acc |= tmp
			tmp := opc_c
			tmp >>= 8
			tmp &= 7
			tmp <<= 46
			acc |= tmp
			dst_g &= 0xff
			dst_g <<= 32
			acc |= dst_g
			tmp := srcs
			tmp &= 0x3fff
			acc |= tmp
			tmp := srcs
			tmp >>= 16
			tmp &= 0x3fff
			tmp <<= 16
			acc |= tmp
			opc_c := acc
			tail_invoke _v2_push
		end

	// _v2_addr64_const(arg0=ctx, arg1=cslot_lo, arg2=off_gpr, arg3=dst_pair_gpr)
	// Computes 64-bit VA = c[cslot_lo:cslot_lo+1] + off_gpr into dst_pair:dst_pair+1
	_v2_addr64_const:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let ctx @ abi.s0, cslot @ abi.s1, off_g @ abi.s2, dst_p @ abi.s3
				ctx := a0
				cslot:32 = a1:32
				off_g:32 = a2:32
				dst_p:32 = a3:32
				// 1. add.u dst_p, off_g, c[cslot]
				a0 := ctx
				a1:32 = IR3_OPC_ADD_U
				a2:32 = dst_p:32
				a3:32 = cslot:32
				a3:32 |= 0x1000
				a3:32 <<= 16
				a3:32 |= off_g:32
				invoke _v2_cat2
				// (rpt5)nop for ALU latency
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push
				// 2. cmps.u.lt dst_p+1, dst_p, off_g
				a0 := ctx
				a1:32 = IR3_OPC_CMPS_U | (IR3_COND_LT << 8)
				a2:32 = dst_p:32
				a2:32 += 1
				a3:32 = off_g:32
				a3:32 <<= 16
				a3:32 |= dst_p:32
				invoke _v2_cat2
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push
				// 3. add.u dst_p+1, dst_p+1, c[cslot+1]
				a0 := ctx
				a1:32 = IR3_OPC_ADD_U
				a2:32 = dst_p:32
				a2:32 += 1
				a3:32 = cslot:32
				a3:32 += 1
				a3:32 |= 0x1000
				a3:32 <<= 16
				a3:32 |= a2:32
				invoke _v2_cat2
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push
			end
			ret
		end

	// _v2_ldg(arg0=ctx, arg1=dst_gpr, arg2=addr_pair_gpr) — emits ldg.u32 + (sy)nop
	_v2_ldg:
		do
			frame save abi.lr, abi.s0, align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let ctx @ abi.s0, acc @ abi.t0
				ctx := a0
				a1 &= 0xff
				a2 &= 0xff
				movi @acc, (6 << 61) | (3 << 49) | (1 << 24) | (1 << 23) | 1
				a1 <<= 32
				acc |= a1
				a2 <<= 14
				acc |= a2
				a1 := acc
				invoke _v2_push
				a0 := ctx
				movi @a1, 1 << 60               // (sy)nop
				invoke _v2_push
			end
			ret
		end

	// _v2_stg(arg0=ctx, arg1=addr_pair_gpr, arg2=val_gpr) — emits stg.u32
	_v2_stg:
		do
			let ctx @ abi.arg0, base_g @ abi.arg1, val_g @ abi.arg2
			let acc @ abi.t0
			base_g &= 0xff
			val_g &= 0xff
			movi @acc, (6 << 61) | (3 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (3 << 22)
			base_g <<= 41
			acc |= base_g
			val_g <<= 1
			acc |= val_g
			base_g := acc
			tail_invoke _v2_push
		end

	// _v2_dst_reg(arg0=ctx, arg1=vreg, arg2=tmp_g) -> ret0=phys_gpr
	_v2_dst_reg:
		do
			let ctx @ abi.arg0, vreg @ abi.arg1, tmp_g @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			t0:32 = mem32[ctx + Ir3V2Ctx.max_vreg]
			if vreg:32 >u t0:32 then
				res:32 = tmp_g:32
				ret
			end
			t0 = mem64[ctx + Ir3V2Ctx.reg_map]
			t1:32 = vreg:32
			t1 <<= 2
			t0 += t1
			t0:32 = mem32[t0]
			t1:32 = t0:32
			t1:32 += 1
			if t1:32 == 0 then
				res:32 = mem32[ctx + Ir3V2Ctx.v0_base]
				ret
			end
			t1:32 = t0:32
			t1:32 >>= 31
			if t1:32 ~= 0 then
				res:32 = tmp_g:32
				ret
			end
			t1:32 = mem32[ctx + Ir3V2Ctx.v0_base]
			res:32 = t0:32
			res:32 += t1:32
			ret
		end

	// _v2_load_src(arg0=ctx, arg1=vreg, arg2=tmp_g) -> ret0=phys_gpr (emits per-fiber private scratch ldg.u32 if spilled)
	_v2_load_src:
		do
			let ctx @ abi.arg0, vreg @ abi.arg1, tmp_g @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			t0:32 = mem32[ctx + Ir3V2Ctx.max_vreg]
			if vreg:32 >u t0:32 then
				res:32 = tmp_g:32
				ret
			end
			t0 = mem64[ctx + Ir3V2Ctx.reg_map]
			t1:32 = vreg:32
			t1 <<= 2
			t0 += t1
			t0:32 = mem32[t0]
			t1:32 = t0:32
			t1:32 += 1
			if t1:32 == 0 then
				res:32 = mem32[ctx + Ir3V2Ctx.v0_base]
				ret
			end
			t1:32 = t0:32
			t1:32 >>= 31
			if t1:32 == 0 then
				t1:32 = mem32[ctx + Ir3V2Ctx.v0_base]
				res:32 = t0:32
				res:32 += t1:32
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				let ctx_s @ abi.s0, tmp_s @ abi.s1, off_s @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				ctx_s := ctx
				tmp_s:32 = tmp_g:32
				off_s:32 = t0:32
				off_s:32 &= 0x7fffffff
				off_s:32 <<= 2
				// Per-fiber scratch offset: (wg_id_x * local_x + local_id_x) * spill_stride + slot*4
				a0 := ctx_s
				a1:32 = SCR0 + 5
				a2:32 = mem32[ctx_s + Ir3V2Ctx.local_x]
				invoke _v2_mov_imm
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_MULL_U
				a2:32 = SCR0 + 6
				movi @a3:32, ((SCR0 + 5) << 16) | IR3_REG_WGID_X
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_ADD_U
				a2:32 = SCR0 + 6
				movi @a3:32, (IR3_REG_LOCAL_X << 16) | (SCR0 + 6)
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = SCR0 + 5
				a2:32 = mem32[ctx_s + Ir3V2Ctx.spill_stride]
				invoke _v2_mov_imm
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_MULL_U
				a2:32 = SCR0 + 6
				movi @a3:32, ((SCR0 + 5) << 16) | (SCR0 + 6)
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = SCR0 + 5
				a2:32 = off_s:32
				invoke _v2_mov_imm
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_ADD_U
				a2:32 = SCR0 + 6
				movi @a3:32, ((SCR0 + 5) << 16) | (SCR0 + 6)
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = 4                       // c[4:5] = private scratch VA
				a2:32 = SCR0 + 6
				a3:32 = SCR0 + 4
				invoke _v2_addr64_const
				a0 := ctx_s
				a1:32 = tmp_s:32
				a2:32 = SCR0 + 4
				invoke _v2_ldg
				res:32 = tmp_s:32
			end
			ret
		end

	// _v2_store_dst(arg0=ctx, arg1=vreg, arg2=tmp_g) — emits per-fiber private scratch stg.u32 if spilled
	_v2_store_dst:
		do
			let ctx @ abi.arg0, vreg @ abi.arg1, tmp_g @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1
			t0:32 = mem32[ctx + Ir3V2Ctx.max_vreg]
			if vreg:32 >u t0:32 then
				ret
			end
			t0 = mem64[ctx + Ir3V2Ctx.reg_map]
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
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				ctx_s := ctx
				tmp_s:32 = tmp_g:32
				off_s:32 = t0:32
				off_s:32 &= 0x7fffffff
				off_s:32 <<= 2
				// Per-fiber scratch offset: (wg_id_x * local_x + local_id_x) * spill_stride + slot*4
				a0 := ctx_s
				a1:32 = SCR0 + 5
				a2:32 = mem32[ctx_s + Ir3V2Ctx.local_x]
				invoke _v2_mov_imm
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_MULL_U
				a2:32 = SCR0 + 6
				movi @a3:32, ((SCR0 + 5) << 16) | IR3_REG_WGID_X
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_ADD_U
				a2:32 = SCR0 + 6
				movi @a3:32, (IR3_REG_LOCAL_X << 16) | (SCR0 + 6)
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = SCR0 + 5
				a2:32 = mem32[ctx_s + Ir3V2Ctx.spill_stride]
				invoke _v2_mov_imm
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_MULL_U
				a2:32 = SCR0 + 6
				movi @a3:32, ((SCR0 + 5) << 16) | (SCR0 + 6)
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = SCR0 + 5
				a2:32 = off_s:32
				invoke _v2_mov_imm
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = IR3_OPC_ADD_U
				a2:32 = SCR0 + 6
				movi @a3:32, ((SCR0 + 5) << 16) | (SCR0 + 6)
				invoke _v2_cat2
				a0 := ctx_s
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx_s
				a1:32 = 4                       // c[4:5] = private scratch VA
				a2:32 = SCR0 + 6
				a3:32 = SCR0 + 4
				invoke _v2_addr64_const
				a0 := ctx_s
				a1:32 = SCR0 + 4
				a2:32 = tmp_s:32
				invoke _v2_stg
			end
			ret
		end

	// _v2_emit_bindless(arg0=ctx, arg1=op_ptr) — lowers ShaderIrOp2 opcodes 83..90
	// Root constant ABI: c[0:1] = desc_heap_va, c[2:3] = push_const_va, c[4:5] = scratch_va
	_v2_emit_bindless:
		do
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op_c: u32, imm_v: u32, pv0: u32, pv1: u32), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let ctx @ abi.s0, op_p @ abi.s1, g_idx @ abi.s2, g_off @ abi.s3, g_dst @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				ctx := a0
				op_p := a1
				t0:32 = mem16[op_p + shir.ShaderIrOp2.op]
				mem32[stack + frame.op_c] = t0:32
				t1:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
				mem32[stack + frame.imm_v] = t1:32

				if t0:32 == shir.SH_OP_LOAD_PC_U32 then
					// dst = *(u32*)(c[2:3] + imm32 + (src0 != NONE ? src0 : 0))
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 3
					invoke _v2_dst_reg
					g_dst:32 = res:32
					a0 := ctx
					a1:32 = SCR0 + 2
					a2:32 = mem32[stack + frame.imm_v]
					invoke _v2_mov_imm
					a0 := ctx
					movi @a1, (5 << 8)
					invoke _v2_push
					t0:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					t1:32 = t0:32
					t1:32 += 1
					if t1:32 ~= 0 then
						a0 := ctx
						a1:32 = t0:32
						a2:32 = SCR0 + 3
						invoke _v2_load_src
						a3:32 = res:32
						a3:32 <<= 16
						t0:32 = SCR0 + 2
						a3:32 |= t0:32
						a0 := ctx
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0 + 2
						invoke _v2_cat2
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
					end
					a0 := ctx
					a1:32 = 2                       // c[2:3] = push_const_va
					a2:32 = SCR0 + 2
					a3:32 = SCR0
					invoke _v2_addr64_const
					a0 := ctx
					a1:32 = g_dst:32
					a2:32 = SCR0
					invoke _v2_ldg
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = g_dst:32
					invoke _v2_store_dst
					goto .ir3_bl_done
				end

				if t0:32 == shir.SH_OP_LOAD_BDA_U32 then
					// dst = *(u32*)(u64(src0, src1) + imm32)
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0
					invoke _v2_load_src
					if res:32 ~= SCR0 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0
						invoke _v2_mov_gpr
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= SCR0 + 1 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0 + 1
						invoke _v2_mov_gpr
					end
					a0 := ctx
					movi @a1, (5 << 8)
					invoke _v2_push
					t0:32 = mem32[stack + frame.imm_v]
					if t0:32 ~= 0 then
						// 64-bit carry: SCR0 += imm32; SCR0+2 = (SCR0 < imm32); SCR0+1 += SCR0+2
						a0 := ctx
						a1:32 = SCR0 + 2
						a2:32 = t0:32
						invoke _v2_mov_imm
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0
						movi @a3:32, ((SCR0 + 2) << 16) | SCR0
						invoke _v2_cat2
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx
						a1:32 = IR3_OPC_CMPS_U | (IR3_COND_LT << 8)
						a2:32 = SCR0 + 2
						movi @a3:32, ((SCR0 + 2) << 16) | SCR0
						invoke _v2_cat2
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0 + 1
						movi @a3:32, ((SCR0 + 2) << 16) | (SCR0 + 1)
						invoke _v2_cat2
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 3
					invoke _v2_dst_reg
					g_dst:32 = res:32
					a0 := ctx
					a1:32 = g_dst:32
					a2:32 = SCR0
					invoke _v2_ldg
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = g_dst:32
					invoke _v2_store_dst
					goto .ir3_bl_done
				end

				if t0:32 == shir.SH_OP_STORE_BDA_U32 then
					// *(u32*)(u64(src0, src1) + imm32) = dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0
					invoke _v2_load_src
					if res:32 ~= SCR0 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0
						invoke _v2_mov_gpr
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= SCR0 + 1 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0 + 1
						invoke _v2_mov_gpr
					end
					a0 := ctx
					movi @a1, (5 << 8)
					invoke _v2_push
					t0:32 = mem32[stack + frame.imm_v]
					if t0:32 ~= 0 then
						// 64-bit carry: SCR0 += imm32; SCR0+2 = (SCR0 < imm32); SCR0+1 += SCR0+2
						a0 := ctx
						a1:32 = SCR0 + 2
						a2:32 = t0:32
						invoke _v2_mov_imm
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0
						movi @a3:32, ((SCR0 + 2) << 16) | SCR0
						invoke _v2_cat2
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx
						a1:32 = IR3_OPC_CMPS_U | (IR3_COND_LT << 8)
						a2:32 = SCR0 + 2
						movi @a3:32, ((SCR0 + 2) << 16) | SCR0
						invoke _v2_cat2
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0 + 1
						movi @a3:32, ((SCR0 + 2) << 16) | (SCR0 + 1)
						invoke _v2_cat2
						a0 := ctx
						movi @a1, (5 << 8)
						invoke _v2_push
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 3
					invoke _v2_load_src
					g_dst:32 = res:32
					a0 := ctx
					movi @a1, (5 << 8)
					invoke _v2_push
					a0 := ctx
					a1:32 = SCR0
					a2:32 = g_dst:32
					invoke _v2_stg
					goto .ir3_bl_done
				end

				if t0:32 == shir.SH_OP_SAMPLE_BINDLESS_2D then
					// Bindless Cat5 sam.f32 (S2EN_BINDLESS=1 bit 48): (dst..dst+3) = sam(u, v, tex, samp)
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0
					invoke _v2_load_src
					if res:32 ~= SCR0 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0
						invoke _v2_mov_gpr
					end
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 1
					invoke _v2_load_src
					if res:32 ~= SCR0 + 1 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0 + 1
						invoke _v2_mov_gpr
					end
					// Pack (samp << 16) | tex into SCR0+2 for bindless s2en descriptor index
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					a1:32 &= 0xffff
					a2:32 = SCR0 + 2
					invoke _v2_load_src
					g_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					a1:32 >>= 16
					a2:32 = SCR0 + 3
					invoke _v2_load_src
					g_off:32 = res:32
					a0 := ctx
					a1:32 = IR3_OPC_SHL_B
					a2:32 = SCR0 + 3
					movi @a3:32, 0x2010 << 16
					a3:32 |= g_off:32
					invoke _v2_cat2
					a0 := ctx
					movi @a1, (5 << 8)
					invoke _v2_push
					a0 := ctx
					a1:32 = IR3_OPC_OR_B
					a2:32 = SCR0 + 2
					movi @a3:32, (SCR0 + 3) << 16
					a3:32 |= g_idx:32
					invoke _v2_cat2
					a0 := ctx
					movi @a1, (5 << 8)
					invoke _v2_push
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 4
					invoke _v2_dst_reg
					g_dst:32 = res:32
					// Cat5 bindless sam.f32 (xyzw)rDst, r[SCR0], r[SCR0+2] (bit48=S2EN_BINDLESS)
					movi @t0, (5 << 61) | (3 << 54) | (1 << 48) | (1 << 44) | (0xf << 40) | 1
					t1:32 = g_dst:32
					t1 &= 0xff
					t1 <<= 32
					t0 |= t1
					movi @t1, ((SCR0 + 2) << 9) | (SCR0 << 1)
					t0 |= t1
					a0 := ctx
					a1 := t0
					invoke _v2_push
					a0 := ctx
					movi @a1, 1 << 60               // (sy)nop
					invoke _v2_push
					// Store all 4 RGBA lanes dst..dst+3 if spilled
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = g_dst:32
					invoke _v2_store_dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a1:32 += 1
					a2:32 = g_dst:32
					a2:32 += 1
					invoke _v2_store_dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a1:32 += 2
					a2:32 = g_dst:32
					a2:32 += 2
					invoke _v2_store_dst
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a1:32 += 3
					a2:32 = g_dst:32
					a2:32 += 3
					invoke _v2_store_dst
					goto .ir3_bl_done
				end

				// Bindless buffer ops (84..87): load 64-bit VA from c[0:1] + (idx << 4) via ldg, add byte_off, emit op
				if t0:32 == shir.SH_OP_STORE_BINDLESS_U32 then
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 2
					invoke _v2_load_src
					g_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0 + 3
					invoke _v2_load_src
					g_off:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 7
					invoke _v2_load_src
					g_dst:32 = res:32
				else
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
					a2:32 = SCR0 + 2
					invoke _v2_load_src
					g_idx:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
					a2:32 = SCR0 + 3
					invoke _v2_load_src
					g_off:32 = res:32
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = SCR0 + 7
					invoke _v2_dst_reg
					g_dst:32 = res:32
				end

				// 1. desc_off = idx << 4 -> r[SCR0+2]; desc_va = c[0:1] + r[SCR0+2] -> r[SCR0:SCR0+1]
				a0 := ctx
				a1:32 = IR3_OPC_SHL_B
				a2:32 = SCR0 + 2
				movi @a3:32, 0x2004 << 16
				a3:32 |= g_idx:32
				invoke _v2_cat2
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx
				a1:32 = 0                           // c[0:1] = desc_heap_va
				a2:32 = SCR0 + 2
				a3:32 = SCR0
				invoke _v2_addr64_const
				// 2. Load 64-bit buffer VA (lo -> SCR0+4, hi -> SCR0+5) via ldg.u32
				a0 := ctx
				a1:32 = SCR0 + 4
				a2:32 = SCR0
				invoke _v2_ldg
				a0 := ctx
				a1:32 = IR3_OPC_ADD_U
				a2:32 = SCR0
				movi @a3:32, (0x2004 << 16) | SCR0
				invoke _v2_cat2
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx
				a1:32 = SCR0 + 5
				a2:32 = SCR0
				invoke _v2_ldg
				// 3. Add byte_off (g_off) with 64-bit carry into SCR0:SCR0+1
				a0 := ctx
				a1:32 = IR3_OPC_ADD_U
				a2:32 = SCR0
				a3:32 = g_off:32
				a3:32 <<= 16
				t0:32 = SCR0 + 4
				a3:32 |= t0:32
				invoke _v2_cat2
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx
				a1:32 = IR3_OPC_CMPS_U | (IR3_COND_LT << 8)
				a2:32 = SCR0 + 1
				a3:32 = g_off:32
				a3:32 <<= 16
				a3:32 |= SCR0
				invoke _v2_cat2
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push
				a0 := ctx
				a1:32 = IR3_OPC_ADD_U
				a2:32 = SCR0 + 1
				movi @a3:32, ((SCR0 + 5) << 16) | (SCR0 + 1)
				invoke _v2_cat2
				a0 := ctx
				movi @a1, (5 << 8)
				invoke _v2_push

				// 4. Emit the actual Cat6 memory/atomic op at r[SCR0:SCR0+1]
				t0:32 = mem32[stack + frame.op_c]
				if t0:32 == shir.SH_OP_LOAD_BINDLESS_U32 then
					a0 := ctx
					a1:32 = g_dst:32
					a2:32 = SCR0
					invoke _v2_ldg
				elseif t0:32 == shir.SH_OP_STORE_BINDLESS_U32 then
					a0 := ctx
					a1:32 = SCR0
					a2:32 = g_dst:32
					invoke _v2_stg
				elseif t0:32 == shir.SH_OP_ATOMIC_BINDLESS_U32 then
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					a1:32 &= 0xffffff
					a2:32 = SCR0 + 6
					invoke _v2_load_src
					// Dispatch on atom_op = imm32 >> 24 (0=ADD:16,1=SUB:17,2=UMIN:21,3=UMAX:20,4=AND:19,5=OR:18,6=XOR:23,7=XCHG:15)
					t1:32 = mem32[stack + frame.imm_v]
					t1:32 >>= 24
					a2 = 16
					if t1:32 == 1 then
						a2 = 17
					elseif t1:32 == 2 then
						a2 = 21
					elseif t1:32 == 3 then
						a2 = 20
					elseif t1:32 == 4 then
						a2 = 19
					elseif t1:32 == 5 then
						a2 = 18
					elseif t1:32 == 6 then
						a2 = 23
					elseif t1:32 == 7 then
						a2 = 15
					end
					a2 <<= 54
					movi @t0, (6 << 61) | (1 << 52) | (3 << 49) | 1
					t0 |= a2
					t1:32 = g_dst:32
					t1 &= 0xff
					t1 <<= 32
					t0 |= t1
					movi @t1, SCR0 << 14
					t0 |= t1
					t1:32 = res:32
					t1 &= 0xff
					t1 <<= 24
					t0 |= t1
					a0 := ctx
					a1 := t0
					invoke _v2_push
					a0 := ctx
					movi @a1, 1 << 60
					invoke _v2_push
				else
					// SH_OP_ATOMIC_CAS_BINDLESS: load expected -> SCR0+6 and desired -> SCR0+7, emit atomic.g.cmpxchg (opc=22)
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					a1:32 &= 0xffff
					a2:32 = SCR0 + 6
					invoke _v2_load_src
					if res:32 ~= SCR0 + 6 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0 + 6
						invoke _v2_mov_gpr
					end
					a0 := ctx
					a1:32 = mem32[stack + frame.imm_v]
					a1:32 >>= 16
					a2:32 = SCR0 + 7
					invoke _v2_load_src
					if res:32 ~= SCR0 + 7 then
						a2:32 = res:32
						a0 := ctx
						a1:32 = SCR0 + 7
						invoke _v2_mov_gpr
					end
					a0 := ctx
					movi @a1, (5 << 8)
					invoke _v2_push
					movi @t0, (6 << 61) | (22 << 54) | (1 << 52) | (3 << 49) | 1
					t1:32 = g_dst:32
					t1 &= 0xff
					t1 <<= 32
					t0 |= t1
					movi @t1, (SCR0 << 14) | ((SCR0 + 6) << 24)
					t0 |= t1
					a0 := ctx
					a1 := t0
					invoke _v2_push
					a0 := ctx
					movi @a1, 1 << 60
					invoke _v2_push
				end

				t0:32 = mem32[stack + frame.op_c]
				if t0:32 ~= shir.SH_OP_STORE_BINDLESS_U32 then
					a0 := ctx
					a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
					a2:32 = g_dst:32
					invoke _v2_store_dst
				end
				.ir3_bl_done:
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
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[72], desc_p: u64, ir2_p: u64, art_p: u64, used_hw: u32, num_sp: u32, op_idx: u64, op_cnt: u64, ops_base: u64), align 16
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let ctx_p @ abi.s0, op_p @ abi.s1, gs0 @ abi.s2, gs1 @ abi.s3, gd @ abi.s4
				let res1 @ abi.ret1
				mem64[stack + frame.desc_p] = d_in
				t0 = mem64[d_in + shir.ShaderLowerDesc.ir_ptr]
				mem64[stack + frame.ir2_p] = t0
				t1 = mem64[d_in + shir.ShaderLowerDesc.artifact]
				mem64[stack + frame.art_p] = t1
				if t0 == 0 then
					res = -1
					goto .ir3_v2_done
				end
				if t1 == 0 then
					res = -1
					goto .ir3_v2_done
				end
				a1:32 = mem32[t0 + shir.ShaderIr2.magic]
				movi @a2:32, shir.SHIR_V2_MAGIC
				if a1:32 ~= a2:32 then
					res = -1
					goto .ir3_v2_done
				end
				a1 = mem64[t0 + shir.ShaderIr2.count]
				a2 = mem64[t0 + shir.ShaderIr2.ops]
				if a1 == 0 then
					res = -1
					goto .ir3_v2_done
				end
				if a2 == 0 then
					res = -1
					goto .ir3_v2_done
				end
				mem64[stack + frame.op_cnt] = a1
				mem64[stack + frame.ops_base] = a2

				a1 = mem64[d_in + shir.ShaderLowerDesc.out_buf]
				a2 = mem64[d_in + shir.ShaderLowerDesc.out_cap]
				if a1 == 0 then
					res = -1
					goto .ir3_v2_done
				end
				if a2 <u 8 then
					res = -2
					goto .ir3_v2_done
				end
				addr_stack @ctx_p, frame.ctx
				mem64[ctx_p + Ir3V2Ctx.out_base] = a1
				a3 = 0
				mem64[ctx_p + Ir3V2Ctx.out_cnt] = a3
				a2 >>= 3                        // capacity in 64-bit instructions
				mem64[ctx_p + Ir3V2Ctx.out_cap] = a2
				mem32[ctx_p + Ir3V2Ctx.cf_sp] = a3:32
				mem32[ctx_p + Ir3V2Ctx.err] = a3:32
				a1:32 = mem32[t0 + shir.ShaderIr2.max_vreg]
				mem32[ctx_p + Ir3V2Ctx.max_vreg] = a1:32
				a2:32 = mem16[t0 + shir.ShaderIr2.stage]
				mem32[ctx_p + Ir3V2Ctx.stage] = a2:32
				a3:32 = IR3_REG_V0_BASE
				if a2:32 == shir.SH_STAGE_VERTEX then
					a3:32 = IR3_REG_V0_BASE_VS
				end
				mem32[ctx_p + Ir3V2Ctx.v0_base] = a3:32
				a3:32 = mem32[t0 + shir.ShaderIr2.local_x]
				if a3:32 == 0 then
					a3:32 = 1
				end
				mem32[ctx_p + Ir3V2Ctx.local_x] = a3:32

				// Carve reg_map + intervals + dynamic cf_stack from desc.scratch (ZERO fixed caps!)
				a2:32 = a1:32
				a2 += 1
				a3 = a2
				a3 <<= 2
				a3 += 7
				a3 &= -8                        // rmap_bytes
				gs0 = a2
				gs0 <<= 3                       // iv_bytes
				gs1:32 = mem32[t0 + shir.ShaderIr2.cf_max_depth]
				gs1 += 1
				mem32[ctx_p + Ir3V2Ctx.cf_cap] = gs1:32
				gd = gs1
				gd <<= 4                        // cf_bytes
				a1 = a3
				a1 += gs0
				a1 += gd
				a2 = mem64[d_in + shir.ShaderLowerDesc.scratch]
				if a2 == 0 then
					res = -2
					goto .ir3_v2_done
				end
				t1 = mem64[d_in + shir.ShaderLowerDesc.scratch_bytes]
				if a1 >u t1 then
					res = -2
					goto .ir3_v2_done
				end
				mem64[ctx_p + Ir3V2Ctx.reg_map] = a2
				gs0 += a3
				gs0 += a2
				mem64[ctx_p + Ir3V2Ctx.cf_stack] = gs0

				// Run linear-scan register allocator (hw_avail = 28 scalar GPRs)
				a0 := t0
				a1:32 = HW_AVAIL
				a3 += a2                        // intervals
				invoke shir.regalloc_linear_v2
				mem32[stack + frame.used_hw] = res:32
				t0:32 = res1:32
				mem32[stack + frame.num_sp] = t0:32
				t0:32 <<= 2
				mem32[ctx_p + Ir3V2Ctx.spill_stride] = t0:32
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
							goto .ir3_v2_next
						end
					end

					if t0:32 == shir.SH_OP_END then
						a0 := ctx_p
						movi @a1, (1 << 60) | (3 << 52) // (sy)end
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_MOV_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0
						invoke _v2_dst_reg
						gd:32 = res:32
						a0 := ctx_p
						a1:32 = gd:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MOV_REG then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						gd:32 = res:32
						a0 := ctx_p
						a1:32 = gd:32
						a2:32 = gs0:32
						invoke _v2_mov_gpr
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MOV_SYS then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0
						invoke _v2_dst_reg
						gd:32 = res:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						if a2:32 <=u shir.SH_SYS_LOCAL_ID_Z then
							a2:32 += IR3_REG_LOCAL_X
						elseif a2:32 <=u shir.SH_SYS_WG_ID_Z then
							a2:32 -= shir.SH_SYS_WG_ID_X
							a2:32 += IR3_REG_WGID_X
						else
							a2:32 = IR3_REG_LOCAL_X
						end
						a0 := ctx_p
						a1:32 = gd:32
						invoke _v2_mov_gpr
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_ADD_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_FADD then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_F
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_FMUL then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_MUL_F
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MOV_UNIFORM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 3
						invoke _v2_dst_reg
						gd:32 = res:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 <<= 2
						a0 := ctx_p
						a1:32 = SCR0 + 2
						invoke _v2_mov_imm
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = 2                       // c[2:3] = push_const / uniform VA
						a2:32 = SCR0 + 2
						a3:32 = SCR0
						invoke _v2_addr64_const
						a0 := ctx_p
						a1:32 = gd:32
						a2:32 = SCR0
						invoke _v2_ldg
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_SUB_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_SUB_U
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_MUL_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_MULL_U
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_AND_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_AND_B
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_OR_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_OR_B
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_XOR_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_XOR_B
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_SHL_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						a3:32 &= 31
						a3:32 |= 0x2000
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_SHL_B
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_SHR_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 1
						invoke _v2_dst_reg
						gd:32 = res:32
						a3:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						a3:32 &= 31
						a3:32 |= 0x2000
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_SHR_B
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_ADD_U32_IMM then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = SCR0 + 1
						a2:32 = mem32[op_p + shir.ShaderIrOp2.imm32]
						invoke _v2_mov_imm
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 2
						invoke _v2_dst_reg
						gd:32 = res:32
						movi @a3:32, (SCR0 + 1) << 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = gd:32
						invoke _v2_cat2
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_LOAD_U32 then
						// Bound buffer load via desc heap c[0:1] + buf_id*16
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 3
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = SCR0 + 7
						invoke _v2_dst_reg
						gd:32 = res:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 <<= 4
						a0 := ctx_p
						a1:32 = SCR0 + 2
						invoke _v2_mov_imm
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = 0
						a2:32 = SCR0 + 2
						a3:32 = SCR0
						invoke _v2_addr64_const
						a0 := ctx_p
						a1:32 = SCR0 + 4
						a2:32 = SCR0
						invoke _v2_ldg
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0
						movi @a3:32, (0x2004 << 16) | SCR0
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = SCR0 + 5
						a2:32 = SCR0
						invoke _v2_ldg
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0
						a3:32 = gs1:32
						a3:32 <<= 16
						t1:32 = SCR0 + 4
						a3:32 |= t1:32
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = IR3_OPC_CMPS_U | (IR3_COND_LT << 8)
						a2:32 = SCR0 + 1
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= SCR0
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0 + 1
						movi @a3:32, ((SCR0 + 5) << 16) | (SCR0 + 1)
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = gd:32
						a2:32 = SCR0
						invoke _v2_ldg
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 = gd:32
						invoke _v2_store_dst
					elseif t0:32 == shir.SH_OP_STORE_U32 then
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0 + 3
						invoke _v2_load_src
						gs1:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 7
						invoke _v2_load_src
						gd:32 = res:32
						a2:32 = mem32[op_p + shir.ShaderIrOp2.dst]
						a2:32 <<= 4
						a0 := ctx_p
						a1:32 = SCR0 + 2
						invoke _v2_mov_imm
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = 0
						a2:32 = SCR0 + 2
						a3:32 = SCR0
						invoke _v2_addr64_const
						a0 := ctx_p
						a1:32 = SCR0 + 4
						a2:32 = SCR0
						invoke _v2_ldg
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0
						movi @a3:32, (0x2004 << 16) | SCR0
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = SCR0 + 5
						a2:32 = SCR0
						invoke _v2_ldg
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0
						a3:32 = gs1:32
						a3:32 <<= 16
						t1:32 = SCR0 + 4
						a3:32 |= t1:32
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = IR3_OPC_CMPS_U | (IR3_COND_LT << 8)
						a2:32 = SCR0 + 1
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= SCR0
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = IR3_OPC_ADD_U
						a2:32 = SCR0 + 1
						movi @a3:32, ((SCR0 + 5) << 16) | (SCR0 + 1)
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						a0 := ctx_p
						a1:32 = SCR0
						a2:32 = gd:32
						invoke _v2_stg
					elseif t0:32 == shir.SH_OP_SHARED_BYTES then
						t0:32 = 0
					elseif t0:32 == shir.SH_OP_IF then
						t0:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_cap]
						if t0:32 >=u t1:32 then
							t1:32 = 1
							mem32[ctx_p + Ir3V2Ctx.err] = t1:32
							goto .ir3_v2_next
						end
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						// cmps.u p0.x, gs0, gs1 + br !p0.x, #0 (patched at ELSE/ENDIF)
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_CMPS_U
						a2:32 = IR3_REG_P0_X
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + Ir3V2Ctx.cf_stack]
						a2 += a3
						a1:32 = IR3_CF_IF
						mem32[a2 + 0] = a1:32
						mem32[a2 + 4] = t0:32
						t1:32 += 1
						mem32[ctx_p + Ir3V2Ctx.cf_sp] = t1:32
						a0 := ctx_p
						movi @a1, (1 << 52) | (1 << 40) // br !p0.x, #0
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_ELSE then
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .ir3_v2_done
						end
						t1:32 -= 1
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + Ir3V2Ctx.cf_stack]
						a2 += a3
						gs0:32 = mem32[a2 + 4]          // if-br insn idx
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						mem32[a2 + 4] = t0:32           // jump-to-endif insn idx
						a1:32 = IR3_CF_IF_ELSE
						mem32[a2 + 0] = a1:32
						a0 := ctx_p
						movi @a1, (2 << 52)             // jump #0 (patched at ENDIF)
						invoke _v2_push
						// Patch IF br target to here + emit (jp)nop
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						a3:32 = t0:32
						a3:32 -= gs0:32
						a3:32 &= 0xffff
						t0 = mem64[ctx_p + Ir3V2Ctx.out_base]
						t1 = gs0
						t1 <<= 3
						t0 += t1
						a1 = mem64[t0]
						a1 |= a3
						mem64[t0] = a1
						a0 := ctx_p
						movi @a1, 1 << 59               // (jp)nop
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_ENDIF then
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .ir3_v2_done
						end
						t1:32 -= 1
						mem32[ctx_p + Ir3V2Ctx.cf_sp] = t1:32
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + Ir3V2Ctx.cf_stack]
						a2 += a3
						gs0:32 = mem32[a2 + 4]
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						a3:32 = t0:32
						a3:32 -= gs0:32
						a3:32 &= 0xffff
						t0 = mem64[ctx_p + Ir3V2Ctx.out_base]
						t1 = gs0
						t1 <<= 3
						t0 += t1
						a1 = mem64[t0]
						a1 |= a3
						mem64[t0] = a1
						a0 := ctx_p
						movi @a1, 1 << 59               // (jp)nop
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_WHILE_BEGIN then
						t0:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_cap]
						if t0:32 >=u t1:32 then
							t1:32 = 1
							mem32[ctx_p + Ir3V2Ctx.err] = t1:32
							goto .ir3_v2_next
						end
						a0 := ctx_p
						movi @a1, 1 << 59               // (jp)nop loop hdr
						invoke _v2_push
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						t0 -= 1
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + Ir3V2Ctx.cf_stack]
						a2 += a3
						a1:32 = IR3_CF_WHILE_HDR
						mem32[a2 + 0] = a1:32
						mem32[a2 + 4] = t0:32
						t1:32 += 1
						mem32[ctx_p + Ir3V2Ctx.cf_sp] = t1:32
					elseif t0:32 == shir.SH_OP_WHILE_COND then
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .ir3_v2_done
						end
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src0]
						a2:32 = SCR0
						invoke _v2_load_src
						gs0:32 = res:32
						a0 := ctx_p
						a1:32 = mem32[op_p + shir.ShaderIrOp2.src1]
						a2:32 = SCR0 + 1
						invoke _v2_load_src
						gs1:32 = res:32
						a3:32 = gs1:32
						a3:32 <<= 16
						a3:32 |= gs0:32
						a0 := ctx_p
						a1:32 = IR3_OPC_CMPS_U
						a2:32 = IR3_REG_P0_X
						invoke _v2_cat2
						a0 := ctx_p
						movi @a1, (5 << 8)
						invoke _v2_push
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						t1:32 -= 1
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + Ir3V2Ctx.cf_stack]
						a2 += a3
						mem32[a2 + 8] = t0:32           // exit br insn idx
						a0 := ctx_p
						movi @a1, (1 << 52) | (1 << 40) // br !p0.x, exit
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_WHILE_END then
						t1:32 = mem32[ctx_p + Ir3V2Ctx.cf_sp]
						if t1:32 == 0 then
							res = -3
							goto .ir3_v2_done
						end
						t1:32 -= 1
						mem32[ctx_p + Ir3V2Ctx.cf_sp] = t1:32
						a2 = t1
						a2 <<= 4
						a3 = mem64[ctx_p + Ir3V2Ctx.cf_stack]
						a2 += a3
						gs0:32 = mem32[a2 + 4]          // loop hdr
						gs1:32 = mem32[a2 + 8]          // exit br
						// Emit back-edge jump to gs0
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						a1:32 = gs0:32
						a1:32 -= t0:32
						a1 &= 0xffff
						movi @t0, 2 << 52
						a1 |= t0
						a0 := ctx_p
						invoke _v2_push
						// Patch exit br to here + (jp)nop
						t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
						a3:32 = t0:32
						a3:32 -= gs1:32
						a3:32 &= 0xffff
						t0 = mem64[ctx_p + Ir3V2Ctx.out_base]
						t1 = gs1
						t1 <<= 3
						t0 += t1
						a1 = mem64[t0]
						a1 |= a3
						mem64[t0] = a1
						a0 := ctx_p
						movi @a1, 1 << 59
						invoke _v2_push
					elseif t0:32 == shir.SH_OP_BARRIER then
						a0 := ctx_p
						movi @a1, (7 << 61) | (1 << 60) | (0xf << 51) | (1 << 49)
						invoke _v2_push
					else
						// Explicit error (-3) on unsupported opcode — NEVER emit silent NOP!
						res = -3
						goto .ir3_v2_done
					end

					.ir3_v2_next:
					t0:32 = mem32[ctx_p + Ir3V2Ctx.err]
					if t0:32 ~= 0 then
						res = -2
						goto .ir3_v2_done
					end
					t0 = mem64[stack + frame.op_idx]
					t0 += 1
					mem64[stack + frame.op_idx] = t0
					t1 = mem64[stack + frame.op_cnt]
				until t0 >=u t1

				// Align to IR3_INSTR_ALIGN (16 insns = 128 bytes)
				repeat
					t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
					t1 = t0
					t1 &= IR3_INSTR_ALIGN - 1
					if t1 == 0 then
						break
					end
					a0 := ctx_p
					a1 = 0
					invoke _v2_push
					t0:32 = mem32[ctx_p + Ir3V2Ctx.err]
					if t0:32 ~= 0 then
						res = -2
						goto .ir3_v2_done
					end
					t0 = 0
				until t0 ~= 0

				// Populate ShaderArtifact
				a0 = mem64[stack + frame.art_p]
				t0 = mem64[ctx_p + Ir3V2Ctx.out_cnt]
				t1 = t0
				t1 <<= 3                        // code_bytes = insns * 8
				mem64[a0 + shir.ShaderArtifact.code_bytes] = t1
				a1 = t0
				a1 >>= 4                        // instr_units = insns / 16
				mem32[a0 + shir.ShaderArtifact.instr_units] = a1:32
				// full_regs in vec4 units: (v0_base + used_hw + 8 + 3) / 4
				a1:32 = mem32[ctx_p + Ir3V2Ctx.v0_base]
				a2:32 = mem32[stack + frame.used_hw]
				a1:32 += a2:32
				a1:32 += 11
				a1:32 >>= 2
				mem32[a0 + shir.ShaderArtifact.full_regs] = a1:32
				a1:32 = 4                       // const_vec4s (min 4: c[0..5] root VAs)
				mem32[a0 + shir.ShaderArtifact.const_vec4s] = a1:32
				a1:32 = 0
				mem32[a0 + shir.ShaderArtifact.buf_cbase] = a1:32
				a1:32 = 2                       // c[2:3] = push_const_va
				mem32[a0 + shir.ShaderArtifact.user_cbase] = a1:32
				a2 = mem64[stack + frame.ir2_p]
				a1:32 = mem32[a2 + shir.ShaderIr2.cf_max_depth]
				a1:32 <<= 1
				if a1:32 >u 64 then
					a1:32 = 64
				end
				a3:32 = mem16[a2 + shir.ShaderIr2.stage]
				a3:32 <<= 8
				a1:32 |= a3:32
				a3:32 = mem32[stack + frame.num_sp]
				if a3:32 ~= 0 then
					a1:32 |= 1 << 16            // bit 16 = spilled
				end
				mem32[a0 + shir.ShaderArtifact.flags] = a1:32
				res := t1
				.ir3_v2_done:
			end
			ret
		end

	end
end
