// std/gpu/adreno/ir3.asm — Layer 1: Adreno A7xx Native `ir3` ISA Lowering Backend
// Dependencies: Layer 1 (std/gpu/shader_ir.asm). Zero OS/kernel dependencies, 0 bytes on import.
//
// Lowers backend-agnostic ShaderIr into native 64-bit Adreno A7xx `ir3` machine code:
//   - r0.x..z  (regid 0..2)    : hardware LOCALIDREGID = 0 (32-bit local_id.xyz)
//   - r1..r4   (regid 4..19)   : portable virtual registers v0..v15
//   - r5.x..w  (regid 20..23)  : internal scratch (64-bit carry addr pair r5.x:r5.y, 32-bit imm/mul temps)
//   - r48.x..z (regid 192..194): hardware WGIDCONSTID = 0xc0 (shared high GPRs; excluded from full_regs)
//   - c[0 .. num_bufs*2-1]     : 64-bit GPU VAs (lo, hi) for abstract storage buffers buf0..buf3
//   - c[num_bufs*2 + slot]     : user uniform u0..u7
//
// Encodings verified against Mesa src/freedreno/isa/ir3-cat{0,1,2,6}.xml and live Adreno X1-85 silicon.

module_version 1, 0, 0

import "../shader_ir.asm" as shir

// ---- Hardware Register IDs & Constants ----
IR3_REG_LOCAL_X    = 0          // r0.x
IR3_REG_V0_BASE    = 4          // r1.x for CS/FS (v0..v127 -> regid 4..131)
IR3_REG_V0_BASE_VS = 12         // r3.x for VS (disjoint from r0=in_pos, r1=in_col, r2=in_uv)
IR3_REG_SCR0_LO    = 20         // r5.x when max_vreg < 16 (CS/FS)
IR3_REG_SCR0_HI    = 36         // r9.x when max_vreg >= 16 (CS/FS)
IR3_REG_WGID_X     = 192        // r48.x (0xc0 shared high GPR)
IR3_REG_P0_X       = 248        // p0.x (regid 62*4+0, hardware predicate register)
IR3_FULL_REGS_LO   = 6          // per-fiber r0..r5 (excludes r48 shared GPRs)
IR3_FULL_REGS_HI   = 10         // per-fiber r0..r9 (v0..v31 + r9 scratch)
IR3_INSTR_ALIGN    = 16         // A7xx SP_CS_INSTR_SIZE unit = 16 insns (128 bytes)

// ---- ir3 Cat1 Type IDs (src/freedreno/isa/ir3-common.xml) ----
IR3_TYPE_F16     = 0
IR3_TYPE_F32     = 1
IR3_TYPE_U16     = 2
IR3_TYPE_U32     = 3
IR3_TYPE_S32     = 5

// ---- ir3 Cat2 Opcodes (src/freedreno/isa/ir3-cat2.xml) ----
IR3_OPC_ADD_F    = 0
IR3_OPC_MIN_F    = 1
IR3_OPC_MAX_F    = 2
IR3_OPC_MUL_F    = 3
IR3_OPC_CMPS_F   = 5
IR3_OPC_ABSNEG_F = 6
IR3_OPC_FLOOR_F  = 9
IR3_OPC_ADD_U    = 16
IR3_OPC_SUB_U    = 18
IR3_OPC_CMPS_U   = 20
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
IR3_CAT4_RCP     = 0
IR3_CAT4_RSQ     = 1
IR3_CAT4_LOG2    = 2
IR3_CAT4_EXP2    = 3
IR3_CAT4_SIN     = 4
IR3_CAT4_COS     = 5
IR3_CAT4_SQRT    = 6

IR3_COND_LT      = 0

// ---- Structured Control-Flow Frame Kinds ----
IR3_CF_IF         = 1
IR3_CF_IF_ELSE    = 2
IR3_CF_WHILE_HDR  = 3
IR3_CF_WHILE_COND = 4

IR3_PEND_SY      = 1            // attach (sy) [bit 60] to next emitted instruction
IR3_PEND_SS      = 2            // attach (ss) [bit 44 on cat0/2/3/4, bit 58 on cat1] to next insn
IR3_PEND_JP      = 4            // attach (jp) [bit 59] to next emitted instruction

// ---- Internal Encoder Stream & Scoreboard State (616 bytes) ----
struct Ir3Out
	base:       u64
	count:      u64
	cap:        u64
	prov:       u64                 // optional shir.ShaderProvSink* (0 if none)
	cur_op:     u32                 // current ShaderIrOp index or SHPROV_NONE
	cur_flags:  u32                 // current SHPROV_FLG_*
	v0_base:    u32                 // 4 (r1.x) for CS/FS, 12 (r3.x) for VS
	pend_flags: u32                 // pending IR3_PEND_{SY,SS,JP} bits to fold onto next emitted insn
	cur_cycle:  u64                 // scoreboard cycle clock (starts at 16; +1/insn, +rpt per nop)
	sy_pend0:   u64                 // GPRs 0..63 (mod 128) with pending Cat5/Cat6 async writes (RAW/WAW -> (sy))
	sy_pend1:   u64                 // GPRs 64..127 (mod 128) with pending Cat5/Cat6 async writes
	ss_pend0:   u64                 // GPRs 0..63 (mod 128) with pending Cat4 SFU / Cat6 ldl writes (RAW/WAW -> (ss))
	ss_pend1:   u64                 // GPRs 64..127 (mod 128) with pending Cat4 SFU / Cat6 ldl writes
	ss_war0:    u64                 // GPRs 0..63 (mod 128) read by in-flight Cat5/Cat6 ops (WAR -> (ss))
	ss_war1:    u64                 // GPRs 64..127 (mod 128) read by in-flight Cat5/Cat6 ops
	reg_ready:  u32[128]            // ALU writeback ready cycle per GPR 0..127 (mod 128)
end
assert Ir3Out.SIZE == 616

// ============================================================================
// Machine-Checkable Contracts & Portable Implementation
// ============================================================================
if_abi none
else

	if_abi win64_x64
	else

		contract push_word
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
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

		contract enc_nop
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg1, abi.arg2, abi.arg3, flags
			stack_max 0
			stack_net 0
		end

		contract enc_end
			inputs    none
			outputs   abi.ret0
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract enc_kill
			inputs    none
			outputs   abi.ret0
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract enc_jp_nop
			inputs    none
			outputs   abi.ret0
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract enc_br
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_jump
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, flags
			stack_max 0
			stack_net 0
		end

		contract enc_cov
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
			stack_max 0
			stack_net 0
		end

		contract enc_mad_f32
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
			stack_max 0
			stack_net 0
		end

		contract enc_cat4
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
			stack_max 0
			stack_net 0
		end

		contract enc_mov_imm
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_mov_const
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_mov_gpr
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_cat2
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
			stack_max 0
			stack_net 0
		end

		contract enc_sel_b32
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
			stack_max 0
			stack_net 0
		end

		contract enc_stg_u32
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_ldg_u32
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_ldl_u32
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_stl_u32
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, flags
			stack_max 0
			stack_net 0
		end

		contract enc_fence_glrw
			inputs    none
			outputs   abi.ret0
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract enc_bar_glrw
			inputs    none
			outputs   abi.ret0
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract enc_atomic_g_add_u32
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
			stack_max 0
			stack_net 0
		end

		contract enc_bary_f
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
			stack_max 0
			stack_net 0
		end

		contract enc_sam_f32
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
			stack_max 0
			stack_net 0
		end

		contract reg_bit
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg1, abi.t0, flags
			stack_max 0
			stack_net 0
		end

		contract sb_mark_alu
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.arg1, abi.arg2, abi.arg3, flags
			stack_max 0
			stack_net 0
		end

		contract sb_mark_async
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_max 80
			stack_net 0
		end

		contract sb_wait
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 112
			stack_net 0
		end

		contract sb_flush
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 64
			stack_net 0
		end

		contract emit_addr64
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 160
			stack_net 0
		end

		contract lower_ext_op
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 176
			stack_net 0
		end

		contract lower_with_prov
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 1536
			stack_net 0
		end

		contract lower
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 1536
			stack_net 0
		end

	end

	// ============================================================================
	// Low-Level 64-Bit Instruction Encoders
	// ============================================================================

	region text, align=4

	if_abi win64_x64
	else

		// push_word(arg0=Ir3Out*, arg1=insn64) -> ret0=1 ok / 0 overflow
		// Folds pending (sy)/(ss)/(jp) flags directly onto the instruction (0 extra bytes/cycles!),
		// falling back to a standalone (ss)nop ONLY when (ss) meets a Cat5/Cat6/Cat7 instruction.
		push_word:
			do
				let out_p @ abi.arg0, insn @ abi.arg1
				let cnt @ abi.arg2, tmp @ abi.arg3, ptr @ abi.arg4, acc @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
				cnt = mem64[out_p + Ir3Out.count]
				tmp = mem64[out_p + Ir3Out.cap]
				if cnt >=u tmp then
					res = 0
					ret
				end
				ptr = mem64[out_p + Ir3Out.base]
				t0:32 = mem32[out_p + Ir3Out.pend_flags]
				if t0:32 ~= 0 then
					t1 = 0
					mem32[out_p + Ir3Out.pend_flags] = t1:32
					t1 = insn
					t1 >>= 61                   // cat = insn[63:61]
					// Check if (ss) needs standalone nop before Cat5/6/7
					acc:32 = t0:32
					acc:32 &= IR3_PEND_SS
					if acc:32 ~= 0 then
						if t1 >=u 5 then
							// Emit (ss)nop [absorbing (sy) and (jp) if set!] first
							movi @acc, 1 << 44
							t1:32 = t0:32
							t1:32 &= IR3_PEND_SY
							if t1:32 ~= 0 then
								movi @t1, 1 << 60
								acc |= t1
							end
							t1:32 = t0:32
							t1:32 &= IR3_PEND_JP
							if t1:32 ~= 0 then
								movi @t1, 1 << 59
								acc |= t1
							end
							mem64[ptr + cnt * 8] = acc
							cnt += 1
							mem64[out_p + Ir3Out.count] = cnt
							t1 = mem64[out_p + Ir3Out.cur_cycle]
							t1 += 1
							mem64[out_p + Ir3Out.cur_cycle] = t1
							if cnt >=u tmp then
								res = 0
								ret
							end
							goto .fold_done
						end
						movi @acc, 1 << 44  // Cat0/1/2/3/4 (ss) = bit 44 (verified from Mesa ir3-cat{0..4}.xml!)
						insn |= acc
					end
					t1:32 = t0:32
					t1:32 &= IR3_PEND_SY
					if t1:32 ~= 0 then
						movi @acc, 1 << 60      // (sy) = bit 60 (all categories)
						insn |= acc
					end
					t1:32 = t0:32
					t1:32 &= IR3_PEND_JP
					if t1:32 ~= 0 then
						movi @acc, 1 << 59      // (jp) = bit 59 (all categories)
						insn |= acc
					end
					.fold_done:
				end
				mem64[ptr + cnt * 8] = insn
				cnt += 1
				mem64[out_p + Ir3Out.count] = cnt
				tmp = mem64[out_p + Ir3Out.cur_cycle]
				tmp += 1
				mem64[out_p + Ir3Out.cur_cycle] = tmp
				tmp = mem64[out_p + Ir3Out.prov]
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
							tmp = mem64[out_p + Ir3Out.count]
							tmp -= 1
							tmp:32 <<= 3
							mem32[cnt + shir.ShaderProvRec.byte_off] = tmp:32
							ptr:32 = 8
							mem32[cnt + shir.ShaderProvRec.byte_len] = ptr:32
							tmp = mem64[out_p + Ir3Out.cur_op]
							mem64[cnt + shir.ShaderProvRec.ir_op_idx] = tmp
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

		// enc_nop(arg0=rpt(0..7), arg1=sy(0/1), arg2=ss(0/1)) -> ret0=insn64
		enc_nop:
			do
				let rpt @ abi.arg0, sy_bit @ abi.arg1, ss_bit @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
				acc = rpt
				acc &= 7
				acc <<= 40
				sy_bit &= 1
				sy_bit <<= 60
				acc |= sy_bit
				ss_bit &= 1
				ss_bit <<= 44
				acc |= ss_bit
				res = acc
				ret
			end

		// enc_end() -> ret0=insn64 (cat0, opc=6)
		enc_end:
			do
				let res @ abi.ret0
				movi @res, 6 << 55
				ret
			end

		// enc_kill() -> ret0=insn64 (cat0, opc=5: kill p0.x)
		enc_kill:
			do
				let res @ abi.ret0
				movi @res, 5 << 55
				ret
			end

		// enc_jp_nop() -> ret0=insn64 ((jp)nop: bit 59 = join/reconvergence point)
		enc_jp_nop:
			do
				let res @ abi.ret0
				movi @res, 1 << 59
				ret
			end

		// enc_br(arg0=inv1(0/1), arg1=signed_off32) -> ret0=insn64 (cat0 br [!]p0.x, #off)
		enc_br:
			do
				let inv1 @ abi.arg0, off_v @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				off_v:32 = off_v:32             // zero-extend 32-bit signed delta
				inv1 &= 1
				inv1 <<= 52
				movi @acc, 1 << 55
				acc |= inv1
				acc |= off_v
				res = acc
				ret
			end

		// enc_jump(arg0=signed_off32) -> ret0=insn64 (cat0 jump #off)
		enc_jump:
			do
				let off_v @ abi.arg0, acc @ abi.arg1, res @ abi.ret0
				off_v:32 = off_v:32             // zero-extend 32-bit signed delta
				movi @acc, 2 << 55
				acc |= off_v
				res = acc
				ret
			end

		// enc_cov(arg0=dst_gpr, arg1=src_gpr, arg2=src_type, arg3=dst_type) -> ret0=insn64 (cat1 cov)
		// Uses IEEE-754 ROUND_EVEN (bit 55 = 1) when converting int->f32, ROUND_ZERO (0) for f32->int.
		enc_cov:
			do
				let dst_g @ abi.arg0, src_g @ abi.arg1, src_t @ abi.arg2, dst_t @ abi.arg3
				let acc @ abi.arg4, res @ abi.ret0
				dst_g &= 0xff
				src_g &= 0xff
				src_t &= 7
				dst_t &= 7
				if dst_t:32 == IR3_TYPE_F32 then
					movi @acc, (1 << 61) | (1 << 55)
				else
					movi @acc, 1 << 61
				end
				src_t <<= 50
				acc |= src_t
				dst_t <<= 46
				acc |= dst_t
				dst_g <<= 32
				acc |= dst_g
				acc |= src_g
				res = acc
				ret
			end

		// enc_mad_f32(arg0=dst_gpr, arg1=src1_ms, arg2=src2_gpr, arg3=src3_ms) -> ret0=insn64 (cat3 mad.f32)
		enc_mad_f32:
			do
				let dst_g @ abi.arg0, s1_g @ abi.arg1, s2_g @ abi.arg2, s3_g @ abi.arg3
				let acc @ abi.arg4, res @ abi.ret0
				dst_g &= 0xff
				s1_g &= 0xffff
				s2_g &= 0xff
				s3_g &= 0xffff
				movi @acc, (3 << 61) | (7 << 55)
				s2_g <<= 47
				acc |= s2_g
				dst_g <<= 32
				acc |= dst_g
				s3_g <<= 16
				acc |= s3_g
				acc |= s1_g
				res = acc
				ret
			end

		// enc_sel_b32(arg0=dst_gpr, arg1=src1_true, arg2=src2_cond, arg3=src3_false) -> ret0=insn64 (cat3 sel.b32: cond!=0 ? src1 : src3)
		enc_sel_b32:
			do
				let dst_g @ abi.arg0, s1_g @ abi.arg1, s2_g @ abi.arg2, s3_g @ abi.arg3
				let acc @ abi.arg4, res @ abi.ret0
				dst_g &= 0xff
				s1_g &= 0xff
				s2_g &= 0xff
				s3_g &= 0xff
				movi @acc, (3 << 61) | (8 << 55)
				s2_g <<= 47
				acc |= s2_g
				dst_g <<= 32
				acc |= dst_g
				s3_g <<= 16
				acc |= s3_g
				acc |= s1_g
				res = acc
				ret
			end

		// enc_cat4(arg0=opc, arg1=dst_gpr, arg2=src_multisrc) -> ret0=insn64 (cat4 SFU, FULL=1)
		enc_cat4:
			do
				let opc @ abi.arg0, dst_g @ abi.arg1, src_m @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
				opc &= 0x3f
				dst_g &= 0xff
				src_m &= 0xffff
				movi @acc, (4 << 61) | (1 << 52)
				opc <<= 53
				acc |= opc
				dst_g <<= 32
				acc |= dst_g
				acc |= src_m
				res = acc
				ret
			end

		// enc_mov_imm(arg0=dst_regid, arg1=imm32) -> ret0=insn64 (cat1 mov.u32u32 imm)
		enc_mov_imm:
			do
				let dst_g @ abi.arg0, imm_v @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				imm_v:32 = imm_v:32             // zero-extend imm32
				dst_g &= 0xff
				movi @acc, (1 << 61) | (2 << 53) | (3 << 50) | (3 << 46)
				dst_g <<= 32
				acc |= dst_g
				acc |= imm_v
				res = acc
				ret
			end

		// enc_mov_const(arg0=dst_regid, arg1=const_regid) -> ret0=insn64 (cat1 mov.u32u32 const)
		enc_mov_const:
			do
				let dst_g @ abi.arg0, cslot @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				dst_g &= 0xff
				cslot &= 0x7ff
				movi @acc, (1 << 61) | (1 << 53) | (3 << 50) | (3 << 46)
				dst_g <<= 32
				acc |= dst_g
				acc |= cslot
				res = acc
				ret
			end

		// enc_mov_gpr(arg0=dst_regid, arg1=src_regid) -> ret0=insn64 (cat1 mov.u32u32 gpr)
		enc_mov_gpr:
			do
				let dst_g @ abi.arg0, src_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				dst_g &= 0xff
				src_g &= 0xff
				movi @acc, (1 << 61) | (0 << 53) | (3 << 50) | (3 << 46)
				dst_g <<= 32
				acc |= dst_g
				acc |= src_g
				res = acc
				ret
			end

		// enc_cat2(arg0=op, arg1=cond, arg2=dst_regid, arg3=multisrc1, arg4=multisrc2) -> ret0=insn64
		// Full 32-bit cat2 ALU instruction (FULL=1 at bit 52).
		enc_cat2:
			do
				let opc @ abi.arg0, cond_v @ abi.arg1, dst_g @ abi.arg2, ms1 @ abi.arg3, ms2 @ abi.arg4
				let acc @ abi.arg5, res @ abi.ret0
				opc &= 0x3f
				cond_v &= 7
				dst_g &= 0xff
				ms1 &= 0xffff
				ms2 &= 0xffff
				movi @acc, (2 << 61) | (1 << 52)
				opc <<= 53
				acc |= opc
				cond_v <<= 48
				acc |= cond_v
				dst_g <<= 32
				acc |= dst_g
				ms2 <<= 16
				acc |= ms2
				acc |= ms1
				res = acc
				ret
			end

		// enc_stg_u32(arg0=base_gpr_pair, arg1=val_gpr) -> ret0=insn64
		// Plain stg.u32 g[r{base}+0], r{val}, 1 (verified on Adreno X1-85).
		enc_stg_u32:
			do
				let base_g @ abi.arg0, val_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				base_g &= 0xff
				val_g &= 0xff
				movi @acc, (6 << 61) | (3 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (3 << 22)
				base_g <<= 41
				acc |= base_g
				val_g <<= 1
				acc |= val_g
				res = acc
				ret
			end

		// enc_ldg_u32(arg0=dst_gpr, arg1=base_gpr_pair) -> ret0=insn64
		// Plain ldg.u32 r{dst}, g[r{base}+0], 1 (cat6, opc=0, imm offset=0, size=1).
		enc_ldg_u32:
			do
				let dst_g @ abi.arg0, base_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				dst_g &= 0xff
				base_g &= 0xff
				movi @acc, (6 << 61) | (3 << 49) | (1 << 24) | (1 << 23) | 1
				dst_g <<= 32
				acc |= dst_g
				base_g <<= 14
				acc |= base_g
				res = acc
				ret
			end

		// enc_ldl_u32(arg0=dst_gpr, arg1=addr_gpr) -> ret0=insn64
		// Load 32-bit word from workgroup shared local memory: ldl.u32 r{dst}, l[r{addr}+0], 1 (cat6, opc=1).
		enc_ldl_u32:
			do
				let dst_g @ abi.arg0, addr_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				dst_g &= 0xff
				addr_g &= 0xff
				movi @acc, (6 << 61) | (1 << 54) | (3 << 49) | (1 << 24) | (1 << 23) | 1
				dst_g <<= 32
				acc |= dst_g
				addr_g <<= 14
				acc |= addr_g
				res = acc
				ret
			end

		// enc_stl_u32(arg0=addr_gpr, arg1=val_gpr) -> ret0=insn64
		// Store 32-bit word to workgroup shared local memory: stl.u32 l[r{addr}+0], r{val}, 1 (cat6, opc=4).
		enc_stl_u32:
			do
				let addr_g @ abi.arg0, val_g @ abi.arg1, acc @ abi.arg2, res @ abi.ret0
				addr_g &= 0xff
				val_g &= 0xff
				movi @acc, (6 << 61) | (4 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (1 << 23)
				addr_g <<= 41
				acc |= addr_g
				val_g <<= 1
				acc |= val_g
				res = acc
				ret
			end

		// enc_fence_glrw() -> ret0=insn64
		// (sy)fence.g.l.r.w (cat7, opc=1, SY=1, G|L|R|W=0xf, bit49=1).
		enc_fence_glrw:
			do
				let res @ abi.ret0
				movi @res, (7 << 61) | (1 << 60) | (1 << 55) | (0xf << 51) | (1 << 49)
				ret
			end

		// enc_bar_glrw() -> ret0=insn64
		// (sy)bar.g.l.r.w (cat7, opc=0, SY=1, G|L|R|W=0xf, bit49=1).
		enc_bar_glrw:
			do
				let res @ abi.ret0
				movi @res, (7 << 61) | (1 << 60) | (0xf << 51) | (1 << 49)
				ret
			end

		// enc_atomic_g_add_u32(arg0=dst_gpr, arg1=addr64_pair, arg2=val_gpr) -> ret0=insn64
		// atomic.g.add.untyped.1d.u32.1.g r{dst}, r{addr64}, r{val} (cat6, opc=16, G=1, type=u32).
		enc_atomic_g_add_u32:
			do
				let dst_g @ abi.arg0, addr_g @ abi.arg1, val_g @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
				dst_g &= 0xff
				addr_g &= 0xff
				val_g &= 0xff
				movi @acc, (6 << 61) | (16 << 54) | (1 << 52) | (3 << 49) | 1
				dst_g <<= 32
				acc |= dst_g
				addr_g <<= 14
				acc |= addr_g
				val_g <<= 24
				acc |= val_g
				res = acc
				ret
			end

		// enc_bary_f(arg0=dst_gpr, arg1=vpc_slot, arg2=ei) -> ret0=insn64
		// bary.f [(ei)] r{dst}, vpc_slot, r0.x (cat2, opc=57, FULL=1, src1=0x2000|slot, src2=r0.x).
		enc_bary_f:
			do
				let dst_g @ abi.arg0, slot_v @ abi.arg1, ei_v @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
				dst_g &= 0xff
				slot_v &= 0x3f
				ei_v &= 1
				movi @acc, (2 << 61) | (57 << 53) | (1 << 52) | 0x2000
				dst_g <<= 32
				acc |= dst_g
				ei_v <<= 47
				acc |= ei_v
				acc |= slot_v
				res = acc
				ret
			end

		// enc_sam_f32(arg0=dst_gpr, arg1=src1_uv_gpr, arg2=tex_samp_idx) -> ret0=insn64
		// Cat5 sam.f32 (xyzw)r{dst}, r{src1}, s#{idx}, t#{idx} (Mesa ir3-cat5.xml: cat=5, opc=3, TYPE_F32=1,
		// WRMASK=0xf, S2EN_BINDLESS=0, FULL=1).
		enc_sam_f32:
			do
				let dst_g @ abi.arg0, uv_g @ abi.arg1, idx_v @ abi.arg2, acc @ abi.arg3, res @ abi.ret0
				dst_g &= 0xff
				uv_g &= 0xff
				idx_v &= 0xf
				movi @acc, (5 << 61) | (3 << 54) | (1 << 44) | (0xf << 40) | 1
				dst_g <<= 32
				acc |= dst_g
				idx_v <<= 21                    // SAMP (bits 24:21)
				acc |= idx_v
				idx_v <<= 4                     // TEX  (bits 31:25)
				acc |= idx_v
				uv_g <<= 1                      // SRC1 (bits 8:1)
				acc |= uv_g
				res = acc
				ret
			end

		// reg_bit(arg0=reg_id) -> ret0 = (reg_id < 64) ? (1 << reg_id) : 0
		reg_bit:
			do
				let r @ abi.arg0, cnt @ abi.arg1, tmp @ abi.t0, res @ abi.ret0
				cnt:32 = r:32
				if cnt:32 >=u 64 then
					res = 0
					ret
				end
				res = 1
				tmp:32 = cnt:32
				tmp:32 &= 1
				if tmp:32 ~= 0 then
					res <<= 1
				end
				tmp:32 = cnt:32
				tmp:32 &= 2
				if tmp:32 ~= 0 then
					res <<= 2
				end
				tmp:32 = cnt:32
				tmp:32 &= 4
				if tmp:32 ~= 0 then
					res <<= 4
				end
				tmp:32 = cnt:32
				tmp:32 &= 8
				if tmp:32 ~= 0 then
					res <<= 8
				end
				tmp:32 = cnt:32
				tmp:32 &= 16
				if tmp:32 ~= 0 then
					res <<= 16
				end
				tmp:32 = cnt:32
				tmp:32 &= 32
				if tmp:32 ~= 0 then
					res <<= 32
				end
				ret
			end

		// sb_mark_alu(arg0=Ir3Out*, arg1=dst_gpr)
		// Records exact 3-cycle A6xx/A7xx ALU writeback ready cycle (cur_cycle + 3) for dst_gpr (< 192, mod 128).
		sb_mark_alu:
			do
				let out_p @ abi.arg0, dst_g @ abi.arg1, cyc @ abi.arg2, ptr @ abi.arg3
				dst_g:32 = dst_g:32
				if dst_g:32 <u 192 then
					dst_g:32 &= 0x7f
					cyc = mem64[out_p + Ir3Out.cur_cycle]
					cyc += 3
					ptr = out_p
					ptr += Ir3Out.reg_ready
					mem32[ptr + dst_g * 4] = cyc:32
				end
				ret
			end

		// sb_mark_async(arg0=Ir3Out*, arg1=packed_srcs, arg2=packed_dst_kind)
		// packed_srcs: 4 bytes of 0 (none) or 0x80|gpr (Cat5/6 source regs -> ss_war).
		// packed_dst_kind: [7:0]=0 or 0x80|d0, [15:8]=cnt(1 or 4), [23:16]=kind (0=Cat4 SFU, 1=Cat5/6 load/atomic, 2=Cat6 store, 3=Cat6 ldl).
		sb_mark_async:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc_hi: u64), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					let out_p @ abi.s0, s_pack @ abi.s1, d_pack @ abi.s2, kind @ abi.s3, acc @ abi.s4

					out_p = a0
					s_pack:32 = a1:32
					d_pack:32 = a2:32
					kind:32 = d_pack:32
					kind:32 >>= 16
					kind:32 &= 0xff

					// Mark Cat5/Cat6 source registers in ss_war0/ss_war1 (WAR protection)
					if kind:32 ~= 0 then
						acc = 0
						mem64[stack + frame.acc_hi] = acc
						while s_pack:32 ~= 0 do
							a0:32 = s_pack:32
							a0:32 &= 0xff
							s_pack:32 >>= 8
							t0:32 = a0:32
							t0:32 &= 0x80
							if t0:32 ~= 0 then
								a0:32 &= 0x7f
								if a0:32 <u 64 then
									invoke reg_bit
									acc |= res
								else
									a0:32 -= 64
									invoke reg_bit
									t0 = mem64[stack + frame.acc_hi]
									t0 |= res
									mem64[stack + frame.acc_hi] = t0
								end
							end
						end
						if acc ~= 0 then
							t0 = mem64[out_p + Ir3Out.ss_war0]
							t0 |= acc
							mem64[out_p + Ir3Out.ss_war0] = t0
						end
						t1 = mem64[stack + frame.acc_hi]
						if t1 ~= 0 then
							t0 = mem64[out_p + Ir3Out.ss_war1]
							t0 |= t1
							mem64[out_p + Ir3Out.ss_war1] = t0
						end
					end

					// Mark Cat4 SFU (kind=0) or Cat6 ldl (kind=3) -> ss_pend; Cat5/Cat6 ldg/tex/atomic (kind=1) -> sy_pend
					if kind:32 ~= 2 then
						t0:32 = d_pack:32
						t0:32 &= 0x80
						if t0:32 ~= 0 then
							s_pack:32 = d_pack:32
							s_pack:32 &= 0x7f
							a2:32 = d_pack:32
							a2:32 >>= 8
							a2:32 &= 0xff
							if a2:32 == 0 then
								a2:32 = 1
							end
							acc = 0
							mem64[stack + frame.acc_hi] = acc
							while a2:32 ~= 0 do
								a0:32 = s_pack:32
								a0:32 &= 0x7f
								if a0:32 <u 64 then
									invoke reg_bit
									acc |= res
								else
									a0:32 -= 64
									invoke reg_bit
									t0 = mem64[stack + frame.acc_hi]
									t0 |= res
									mem64[stack + frame.acc_hi] = t0
								end
								s_pack:32 += 1
								a2:32 -= 1
							end
							t1 = mem64[stack + frame.acc_hi]
							if kind:32 == 0 then
								t0 = mem64[out_p + Ir3Out.ss_pend0]
								t0 |= acc
								mem64[out_p + Ir3Out.ss_pend0] = t0
								t0 = mem64[out_p + Ir3Out.ss_pend1]
								t0 |= t1
								mem64[out_p + Ir3Out.ss_pend1] = t0
							elseif kind:32 == 3 then
								t0 = mem64[out_p + Ir3Out.ss_pend0]
								t0 |= acc
								mem64[out_p + Ir3Out.ss_pend0] = t0
								t0 = mem64[out_p + Ir3Out.ss_pend1]
								t0 |= t1
								mem64[out_p + Ir3Out.ss_pend1] = t0
							else
								t0 = mem64[out_p + Ir3Out.sy_pend0]
								t0 |= acc
								mem64[out_p + Ir3Out.sy_pend0] = t0
								t0 = mem64[out_p + Ir3Out.sy_pend1]
								t0 |= t1
								mem64[out_p + Ir3Out.sy_pend1] = t0
							end
						end
					end
				end
				ret
			end

		// sb_wait(arg0=Ir3Out*, arg1=packed_srcs, arg2=packed_dst_lat) -> ret0=1 ok / 0 overflow
		// Resolves pending (sy)/(ss) RAW/WAW/WAR hazards and minimal ALU->ALU / ALU->Cat4/5/6 (rptN)nop latency.
		sb_wait:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(s_pack: u32, extra_lat: u32, src_m1: u64, dst_m1: u64), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					let out_p @ abi.s0, d_pack @ abi.s1, src_m @ abi.s2, dst_m @ abi.s3, cur @ abi.s4

					out_p = a0
					mem32[stack + frame.s_pack] = a1:32
					d_pack:32 = a2:32
					t0:32 = a2:32
					t0:32 >>= 16
					t0:32 &= 0xff
					mem32[stack + frame.extra_lat] = t0:32

					// 1. Build 128-bit src_mask (src_m, src_m1) from packed_srcs
					src_m = 0
					mem64[stack + frame.src_m1] = src_m
					cur:32 = a1:32
					while cur:32 ~= 0 do
						a0:32 = cur:32
						a0:32 &= 0xff
						cur:32 >>= 8
						t0:32 = a0:32
						t0:32 &= 0x80
						if t0:32 ~= 0 then
							a0:32 &= 0x7f
							if a0:32 <u 64 then
								invoke reg_bit
								src_m |= res
							else
								a0:32 -= 64
								invoke reg_bit
								t0 = mem64[stack + frame.src_m1]
								t0 |= res
								mem64[stack + frame.src_m1] = t0
							end
						end
					end

					// 2. Build 128-bit dst_mask (dst_m, dst_m1) from packed_dst_lat
					dst_m = 0
					mem64[stack + frame.dst_m1] = dst_m
					t0:32 = d_pack:32
					t0:32 &= 0x80
					if t0:32 ~= 0 then
						cur:32 = d_pack:32
						cur:32 &= 0x7f
						a2:32 = d_pack:32
						a2:32 >>= 8
						a2:32 &= 0xff
						if a2:32 == 0 then
							a2:32 = 1
						end
						while a2:32 ~= 0 do
							a0:32 = cur:32
							a0:32 &= 0x7f
							if a0:32 <u 64 then
								invoke reg_bit
								dst_m |= res
							else
								a0:32 -= 64
								invoke reg_bit
								t0 = mem64[stack + frame.dst_m1]
								t0 |= res
								mem64[stack + frame.dst_m1] = t0
							end
							cur:32 += 1
							a2:32 -= 1
						end
					end

					// 3. Fold (sy)/(ss) sync directly onto the next instruction via pend_flags (0 extra bytes!)
					t0 = src_m
					t0 |= dst_m
					a3 = mem64[stack + frame.src_m1]
					t1 = mem64[stack + frame.dst_m1]
					a3 |= t1
					a1 = mem64[out_p + Ir3Out.sy_pend0]
					a1 &= t0
					a2 = mem64[out_p + Ir3Out.sy_pend1]
					a2 &= a3
					a1 |= a2
					cur:32 = 0
					if a1 ~= 0 then
						cur:32 = IR3_PEND_SY
					end
					a2 = mem64[out_p + Ir3Out.ss_pend0]
					a2 &= t0
					a1 = mem64[out_p + Ir3Out.ss_pend1]
					a1 &= a3
					a2 |= a1
					t1 = mem64[out_p + Ir3Out.ss_war0]
					t1 &= dst_m
					a2 |= t1
					t1 = mem64[out_p + Ir3Out.ss_war1]
					a1 = mem64[stack + frame.dst_m1]
					t1 &= a1
					a2 |= t1
					d_pack:32 = 0
					if a2 ~= 0 then
						d_pack:32 = IR3_PEND_SS
					end
					t0:32 = cur:32
					t0:32 |= d_pack:32
					if t0:32 ~= 0 then
						t1:32 = mem32[out_p + Ir3Out.pend_flags]
						t1:32 |= t0:32
						mem32[out_p + Ir3Out.pend_flags] = t1:32
						t0 = 0
						if cur:32 ~= 0 then
							mem64[out_p + Ir3Out.sy_pend0] = t0
							mem64[out_p + Ir3Out.sy_pend1] = t0
							mem64[out_p + Ir3Out.ss_war0] = t0
							mem64[out_p + Ir3Out.ss_war1] = t0
						end
						if d_pack:32 ~= 0 then
							mem64[out_p + Ir3Out.ss_pend0] = t0
							mem64[out_p + Ir3Out.ss_pend1] = t0
							mem64[out_p + Ir3Out.ss_war0] = t0
							mem64[out_p + Ir3Out.ss_war1] = t0
						end
					end

					// 4. Compute minimal ALU RAW gap across source registers; fold (nop1..3) onto previous Cat2..4 insn!
					a0:32 = mem32[stack + frame.s_pack]
					a1:32 = mem32[out_p + Ir3Out.cur_cycle]
					a2:32 = mem32[stack + frame.extra_lat]
					a3 = out_p
					a3 += Ir3Out.reg_ready
					cur:32 = 0
					while a0:32 ~= 0 do
						t0:32 = a0:32
						t0:32 &= 0xff
						a0:32 >>= 8
						t1:32 = t0:32
						t1:32 &= 0x80
						if t1:32 ~= 0 then
							t0:32 &= 0x7f
							t1:32 = mem32[a3 + t0 * 4]
							if t1:32 ~= 0 then
								t1:32 += a2:32
								if t1:32 >u a1:32 then
									t1:32 -= a1:32
									if t1:32 >u cur:32 then
										cur:32 = t1:32
									end
								end
							end
						end
					end
					if cur:32 ~= 0 then
						if cur:32 >u 6 then
							cur:32 = 6
						end
						// Fold inline (nop1..3) into previous Cat2 instruction (Mesa ir3-cat2.xml: bit 43 = nop[0], bit 51 = nop[1], REPEAT==0)!
						if cur:32 <=u 3 then
							a1:32 = mem32[out_p + Ir3Out.pend_flags]
							a1:32 &= IR3_PEND_JP
							if a1:32 == 0 then
								a2 = mem64[out_p + Ir3Out.count]
								if a2 ~= 0 then
									a2 -= 1
									a3 = mem64[out_p + Ir3Out.base]
									t0 = mem64[a3 + a2 * 8]
									t1 = t0
									t1 >>= 61               // prev_cat
									if t1 == 2 then
										// Require REPEAT[41:40]==0, SRC1_R[43]==0, SRC2_R[51]==0
										movi @a1, (3 << 40) | (1 << 43) | (1 << 51)
										t1 = t0
										t1 &= a1
										if t1 == 0 then
											t1:32 = cur:32
											t1:32 &= 1
											if t1:32 ~= 0 then
												movi @a1, 1 << 43
												t0 |= a1
											end
											t1:32 = cur:32
											t1:32 &= 2
											if t1:32 ~= 0 then
												movi @a1, 1 << 51
												t0 |= a1
											end
											mem64[a3 + a2 * 8] = t0
											t0 = mem64[out_p + Ir3Out.cur_cycle]
											t0 += cur
											mem64[out_p + Ir3Out.cur_cycle] = t0
											res = 1
											goto .done
										end
									elseif t1 == 3 then
										// Cat3 (mad.f32/sel.b32): REPEAT[41:40]==0, SRC1_R[43]==0, SRC2_R[15]==0
										movi @a1, (3 << 40) | (1 << 43) | (1 << 15)
										t1 = t0
										t1 &= a1
										if t1 == 0 then
											t1:32 = cur:32
											t1:32 &= 1
											if t1:32 ~= 0 then
												movi @a1, 1 << 43
												t0 |= a1
											end
											t1:32 = cur:32
											t1:32 &= 2
											if t1:32 ~= 0 then
												movi @a1, 1 << 15
												t0 |= a1
											end
											mem64[a3 + a2 * 8] = t0
											t0 = mem64[out_p + Ir3Out.cur_cycle]
											t0 += cur
											mem64[out_p + Ir3Out.cur_cycle] = t0
											res = 1
											goto .done
										end
									end
								end
							end
						end
						cur:32 -= 1
						a0:32 = cur:32
						a1:32 = 0
						a2:32 = 0
						invoke enc_nop
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						t0 = mem64[out_p + Ir3Out.cur_cycle]
						cur:32 = cur:32
						t0 += cur
						mem64[out_p + Ir3Out.cur_cycle] = t0
					end
					res = 1
					goto .done
					.fail:
					res = 0
					.done:
				end
				ret
			end

		// sb_flush(arg0=Ir3Out*, arg1=min_alu_nop, arg2=force_sy_ss) -> ret0=1 ok / 0 overflow
		// Drains all pending scoreboard hazards at control-flow boundaries, barriers, and shader end.
		sb_flush:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					let out_p @ abi.s0, min_nop @ abi.s1, force_ss @ abi.s2, max_gap @ abi.s3, ss_flg @ abi.s4

					out_p = a0
					min_nop:32 = a1:32
					force_ss:32 = a2:32

					// Scan and clear all reg_ready[0..127] entries
					a1:32 = mem32[out_p + Ir3Out.cur_cycle]
					a2:32 = 2
					if force_ss:32 ~= 0 then
						a2:32 = 0
					end
					a3 = out_p
					a3 += Ir3Out.reg_ready
					max_gap:32 = 0
					a0 = 0
					while a0 <u 128 do
						t1:32 = mem32[a3 + a0 * 4]
						if t1:32 ~= 0 then
							t0:32 = 0
							mem32[a3 + a0 * 4] = t0:32
							t1:32 += a2:32
							if t1:32 >u a1:32 then
								t1:32 -= a1:32
								if t1:32 >u max_gap:32 then
									max_gap:32 = t1:32
								end
							end
						end
						a0 += 1
					end
					if max_gap:32 <u min_nop:32 then
						max_gap:32 = min_nop:32
					end
					if max_gap:32 >u 6 then
						max_gap:32 = 6
					end

					if force_ss:32 ~= 0 then
						// Shader end: wait ALU latency, then emit (sy)(ss)nop ONLY if async ops are pending!
						t0 = mem64[out_p + Ir3Out.sy_pend0]
						t1 = mem64[out_p + Ir3Out.sy_pend1]
						t0 |= t1
						t1 = mem64[out_p + Ir3Out.ss_pend0]
						t0 |= t1
						t1 = mem64[out_p + Ir3Out.ss_pend1]
						t0 |= t1
						t1 = mem64[out_p + Ir3Out.ss_war0]
						t0 |= t1
						t1 = mem64[out_p + Ir3Out.ss_war1]
						t0 |= t1
						a0:32 = mem32[out_p + Ir3Out.pend_flags]
						a0:32 &= IR3_PEND_SY | IR3_PEND_SS
						t0 |= a0
						if t0 ~= 0 then
							if max_gap:32 >u 1 then
								max_gap:32 -= 2
								a0:32 = max_gap:32
								a1:32 = 0
								a2:32 = 0
								invoke enc_nop
								a1 = res
								a0 = out_p
								invoke push_word
								if res == 0 then
									goto .fail
								end
								t0 = mem64[out_p + Ir3Out.cur_cycle]
								max_gap:32 = max_gap:32
								t0 += max_gap
								mem64[out_p + Ir3Out.cur_cycle] = t0
							end
							a0:32 = 0
							a1:32 = 1
							a2:32 = 1
							invoke enc_nop
							a1 = res
							a0 = out_p
							invoke push_word
							if res == 0 then
								goto .fail
							end
							t0 = 0
							mem64[out_p + Ir3Out.sy_pend0] = t0
							mem64[out_p + Ir3Out.sy_pend1] = t0
							mem64[out_p + Ir3Out.ss_pend0] = t0
							mem64[out_p + Ir3Out.ss_pend1] = t0
							mem64[out_p + Ir3Out.ss_war0] = t0
							mem64[out_p + Ir3Out.ss_war1] = t0
						elseif max_gap:32 ~= 0 then
							max_gap:32 -= 1
							a0:32 = max_gap:32
							a1:32 = 0
							a2:32 = 0
							invoke enc_nop
							a1 = res
							a0 = out_p
							invoke push_word
							if res == 0 then
								goto .fail
							end
							t0 = mem64[out_p + Ir3Out.cur_cycle]
							max_gap:32 = max_gap:32
							t0 += max_gap
							mem64[out_p + Ir3Out.cur_cycle] = t0
						end
						res = 1
						goto .done
					end

					// Control-flow / barrier boundary: emit pending (sy)/(ss) sync, then remaining ALU delay
					t0 = mem64[out_p + Ir3Out.sy_pend0]
					t1 = mem64[out_p + Ir3Out.sy_pend1]
					t0 |= t1
					min_nop:32 = 0
					if t0 ~= 0 then
						min_nop:32 = 1
					end
					t0 = mem64[out_p + Ir3Out.ss_pend0]
					t1 = mem64[out_p + Ir3Out.ss_pend1]
					t0 |= t1
					t1 = mem64[out_p + Ir3Out.ss_war0]
					t0 |= t1
					t1 = mem64[out_p + Ir3Out.ss_war1]
					t0 |= t1
					ss_flg:32 = 0
					if t0 ~= 0 then
						ss_flg:32 = 1
					end
					t0:32 = min_nop:32
					t0:32 |= ss_flg:32
					if t0:32 ~= 0 then
						a0:32 = 0
						a1:32 = min_nop:32
						a2:32 = ss_flg:32
						invoke enc_nop
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						t0 = 0
						mem64[out_p + Ir3Out.sy_pend0] = t0
						mem64[out_p + Ir3Out.sy_pend1] = t0
						mem64[out_p + Ir3Out.ss_pend0] = t0
						mem64[out_p + Ir3Out.ss_pend1] = t0
						mem64[out_p + Ir3Out.ss_war0] = t0
						mem64[out_p + Ir3Out.ss_war1] = t0
						if max_gap:32 ~= 0 then
							max_gap:32 -= 1
						end
					end
					if max_gap:32 ~= 0 then
						max_gap:32 -= 1
						a0:32 = max_gap:32
						a1:32 = 0
						a2:32 = 0
						invoke enc_nop
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						t0 = mem64[out_p + Ir3Out.cur_cycle]
						max_gap:32 = max_gap:32
						t0 += max_gap
						mem64[out_p + Ir3Out.cur_cycle] = t0
					end
					res = 1
					goto .done
					.fail:
					res = 0
					.done:
				end
				ret
			end

		// emit_addr64(arg0=Ir3Out*, arg1=base_cslot, arg2=off_gpr, arg3=scr0_gpr) -> ret0=1 ok / 0 overflow
		// Computes exact 64-bit GPU VA with unsigned 32-bit carry into scr0:scr1 (scoreboard-tracked):
		emit_addr64:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
					let res @ abi.ret0
					let out_p @ abi.s0, base_cs @ abi.s1, off_g @ abi.s2, scr0_g @ abi.s3
					out_p = a0
					base_cs:32 = a1:32
					off_g:32 = a2:32
					scr0_g:32 = a3:32

					// 1. add.u scr0, off_gpr, c[base_cslot]
					a0 = out_p
					a1:32 = off_g:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .done
					end
					a0:32 = IR3_OPC_ADD_U
					a1:32 = 0
					a2:32 = scr0_g:32
					a3:32 = off_g:32
					a4:32 = base_cs:32
					a4:32 |= 0x1000
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .done
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu

					// 2. cmps.u.lt scr1, scr0, off_gpr
					a0 = out_p
					a1:32 = off_g:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a1:32 |= scr0_g:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 += 1
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .done
					end
					a0:32 = IR3_OPC_CMPS_U
					a1:32 = IR3_COND_LT
					a2:32 = scr0_g:32
					a2:32 += 1
					a3:32 = scr0_g:32
					a4:32 = off_g:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .done
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu

					// 3. add.u scr1, scr1, c[base_cslot + 1]
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .done
					end
					a0:32 = IR3_OPC_ADD_U
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 += 1
					a3:32 = a2:32
					a4:32 = base_cs:32
					a4:32 += 1
					a4:32 |= 0x1000
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .done
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu
					res = 1
					.done:
				end
				ret
			end

		// ============================================================================
		// Portable ShaderIr -> Native Adreno A7xx `ir3` Compiler
		// ============================================================================

		// lower(arg0=ShaderIr*, arg1=out_u64_buf, arg2=cap_qwords, arg3=ShaderArtifact*) -> ret0=1 ok / 0 fail
		lower:
			do
				let prov_arg @ abi.arg4
				prov_arg = 0
				tail_invoke lower_with_prov
			end

		// lower_with_prov(arg0=ShaderIr*, arg1=out_u64_buf, arg2=cap_qwords, arg3=ShaderArtifact*, arg4=ShaderProvSink*_or_0) -> ret0=1/0
		lower_with_prov:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cf_depth: u32, max_cf_depth: u32, scr0: u32, full_regs: u32, shared_kib: u32, max_cslot: u32, saw_bary_ei: u32, max_vreg: u32, art_ptr: u64, ops_ptr: u64, op_cnt: u64, op_idx: u64, saw_end: u32, tmp_a: u32, tmp_b: u32, tmp_u64: u64, mrt_cfg: u32, out: Ir3Out, cf_stack: u8[512]), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					let out_p @ abi.s0, op_p @ abi.s1, dst_v @ abi.s2, src0_v @ abi.s3, ir_p @ abi.s4

					ir_p = a0
					mem64[stack + frame.art_ptr] = a3
					mem64[stack + frame.out + Ir3Out.base] = a1
					t0 = 0
					mem64[stack + frame.out + Ir3Out.count] = t0
					mem64[stack + frame.out + Ir3Out.cap] = a2
					mem64[stack + frame.out + Ir3Out.prov] = a4
					movi @t0:32, shir.SHPROV_NONE
					mem32[stack + frame.out + Ir3Out.cur_op] = t0:32
					t0:32 = shir.SHPROV_FLG_GENERATED
					mem32[stack + frame.out + Ir3Out.cur_flags] = t0:32
					addr_stack @out_p, frame.out
					t0 = 16
					mem64[out_p + Ir3Out.cur_cycle] = t0
					t0 = 0
					mem64[out_p + Ir3Out.sy_pend0] = t0
					mem64[out_p + Ir3Out.sy_pend1] = t0
					mem64[out_p + Ir3Out.ss_pend0] = t0
					mem64[out_p + Ir3Out.ss_pend1] = t0
					mem64[out_p + Ir3Out.ss_war0] = t0
					mem64[out_p + Ir3Out.ss_war1] = t0
					a5 = out_p
					a5 += Ir3Out.reg_ready
					a4 = 0
					while a4 <u 64 do
						mem64[a5 + a4 * 8] = t0
						a4 += 1
					end
					t0:32 = 0
					mem32[stack + frame.cf_depth] = t0:32
					mem32[stack + frame.max_cf_depth] = t0:32
					mem32[stack + frame.shared_kib] = t0:32
					mem32[stack + frame.max_cslot] = t0:32
					mem32[stack + frame.saw_bary_ei] = t0:32
					mem32[stack + frame.mrt_cfg] = t0:32

					t0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					t1:32 = t0:32
					t1:32 >>= 8
					if t1:32 >=u shir.SH_STAGE_COUNT then
						goto .fail
					end
					a5:32 = IR3_REG_V0_BASE
					if t1:32 == shir.SH_STAGE_VERTEX then
						a5:32 = IR3_REG_V0_BASE_VS
					end
					mem32[out_p + Ir3Out.v0_base] = a5:32
					t1:32 = 0
					mem32[out_p + Ir3Out.pend_flags] = t1:32
					t0:32 &= 0xff
					if t0:32 >u shir.BUF_MAX then
						goto .fail
					end

					t0 = mem64[ir_p + shir.ShaderIr.ops]
					t1 = mem64[ir_p + shir.ShaderIr.count]
					mem64[stack + frame.ops_ptr] = t0
					mem64[stack + frame.op_cnt] = t1

					// Pre-scan referenced virtual registers to select two-tier scratch placement:
					//   all vregs < 16  -> scr0=20 (r5.x..w), full_regs=6  (preserves Phase 2/2.5 binaries!)
					//   any vreg 16..31 -> scr0=36 (r9.x..w), full_regs=10 (supports full v0..v31!)
					// Use a0=max_vreg, a1=scan_idx, a2=ops_ptr, a3=op_cnt, a4=cur_ptr, a5=src1, t0=op, t1=dst/src0
					a2 = t0                     // ops_ptr
					a3 = t1                     // op_cnt
					a0:32 = 0                   // max_vreg = 0
					a1 = 0                      // scan_idx = 0
					.scan_lp:
					if a1 >=u a3 then
						goto .scan_done
					end
					a4 = a1
					a4 <<= 3
					a4 += a2                    // &ops[scan_idx]
					t0:32 = mem8[a4 + shir.ShaderIrOp.op]
					if t0:32 == 0 then
						goto .scan_done
					end
					t1:32 = mem8[a4 + shir.ShaderIrOp.dst]
					// Check dst vreg
					match t0
						when shir.SH_OP_STORE_U32 goto .scan_no_dst
						when shir.SH_OP_LOAD_SHARED_U32, shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_ATOMIC_ADD_F32, shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_BARY_F goto .scan_chk_dst
						when shir.SH_OP_FS_OUT then
							// Validate FS stage, mrt_idx < 4, fmt < 3, non-duplicate; track MRT mask/fmts and max_vreg
							a5:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
							a5:32 >>= 8
							if a5:32 ~= shir.SH_STAGE_FRAGMENT then
								goto .fail
							end
							if t1:32 >=u shir.SH_MRT_MAX then
								goto .fail
							end
							a5:32 = mem8[a4 + shir.ShaderIrOp.src0]
							if a5:32 >=u shir.SH_MRT_FMT_COUNT then
								goto .fail
							end
							match t1
								when 1 then
									dst_v:32 = 2
								when 2 then
									dst_v:32 = 4
								when 3 then
									dst_v:32 = 8
								else
									dst_v:32 = 1
							end
							src0_v:32 = mem32[stack + frame.mrt_cfg]
							t0:32 = src0_v:32
							t0:32 &= dst_v:32
							if t0:32 ~= 0 then
								goto .fail
							end
							src0_v:32 |= dst_v:32
							t0:32 = a5:32
							t0:32 <<= 8
							match t1
								when 1 then
									t0:32 <<= 4
								when 2 then
									t0:32 <<= 8
								when 3 then
									t0:32 <<= 12
							end
							src0_v:32 |= t0:32
							mem32[stack + frame.mrt_cfg] = src0_v:32
							t1:32 <<= 2
							if a5:32 ~= shir.SH_MRT_FMT_R32U then
								t1:32 += 3
							end
							if t1:32 >u a0:32 then
								a0:32 = t1:32
							end
							a1 += 1
							goto .scan_lp
						when shir.SH_OP_VS_EXPORT_PRIM_ID then
							a5:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
							a5:32 >>= 8
							if a5:32 ~= shir.SH_STAGE_VERTEX then
								goto .fail
							end
							a1 += 1
							goto .scan_lp
						when shir.SH_OP_DISCARD then
							a5:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
							a5:32 >>= 8
							if a5:32 ~= shir.SH_STAGE_FRAGMENT then
								goto .fail
							end
							a1 += 1
							goto .scan_lp
						when shir.SH_OP_MOV_SYS then
							a5:32 = mem8[a4 + shir.ShaderIrOp.src0]
							if a5:32 == shir.SH_SYS_INSTANCE_ID then
								a5:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
								a5:32 >>= 8
								if a5:32 ~= shir.SH_STAGE_VERTEX then
									goto .fail
								end
								// Reserve r3.x (regid 12) for VFD_CONTROL_1.REGID4INST; shift VS v0_base to r4.x (16)
								a5:32 = 16
								mem32[out_p + Ir3Out.v0_base] = a5:32
							end
							goto .scan_chk_dst
						when shir.SH_OP_SAMPLE_TEX2D then
							t1:32 += 3              // SAMPLE_TEX2D writes dst..dst+3!
							goto .scan_chk_dst
						else
							if t0:32 <u shir.SH_OP_FSIN then
								if t0:32 >=u shir.SH_OP_IF then
									goto .scan_no_dst
								end
							end
					end
					.scan_chk_dst:
					if t1:32 >u a0:32 then
						a0:32 = t1:32
					end
					.scan_no_dst:
					// Check src0 vreg
					match t0
						when shir.SH_OP_END, shir.SH_OP_MOV_IMM, shir.SH_OP_MOV_UNIFORM, shir.SH_OP_MOV_SYS, shir.SH_OP_LOAD_U32, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_END, shir.SH_OP_BARRIER, shir.SH_OP_SHARED_BYTES, shir.SH_OP_BARY_F goto .scan_no_s0
					end
					t1:32 = mem8[a4 + shir.ShaderIrOp.src0]
					if t0:32 == shir.SH_OP_PACK_UNORM4X8_F32 then
						t1:32 += 3              // PACK_UNORM4X8 reads src0..src0+3!
					end
					if t1:32 >u a0:32 then
						a0:32 = t1:32
					end
					.scan_no_s0:
					// Check src1 vreg
					a5:32 = mem8[a4 + shir.ShaderIrOp.src1]
					match t0
						when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_STORE_U32, shir.SH_OP_LOAD_U32, shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_FMA, shir.SH_OP_IF, shir.SH_OP_WHILE_COND, shir.SH_OP_STORE_SHARED_U32, shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_SAMPLE_TEX2D goto .scan_chk_s1
						else
							if t0:32 <u shir.SH_OP_SELECT then
								goto .scan_no_s1
							end
					end
					.scan_chk_s1:
					if a5:32 >u a0:32 then
						a0:32 = a5:32
					end
					.scan_no_s1:
					// Check src2 vreg in imm32 for SH_OP_FMA, SH_OP_FNMA, and SH_OP_SELECT
					match t0
						when shir.SH_OP_FMA, shir.SH_OP_FNMA, shir.SH_OP_SELECT then
							a5:32 = mem32[a4 + shir.ShaderIrOp.imm32]
							if a5:32 >u a0:32 then
								a0:32 = a5:32
							end
						when shir.SH_OP_ATOMIC_CAS_U32 then
							a5:32 = mem32[a4 + shir.ShaderIrOp.imm32]
							a5:32 &= 0xff
							if a5:32 >u a0:32 then
								a0:32 = a5:32
							end
					end
					a1 += 1
					goto .scan_lp

					.scan_done:
					if a0:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.max_vreg] = a0:32
					// Tight vec4-aligned scratch placement right above max_vreg -> +25%..+100% SP wave occupancy!
					// Hardware ceiling: full_regs <= 48 (r0.x..r47.w = regids 0..191; r48 is shared WGID).
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					t0:32 += a0:32
					t0:32 += 4                  // ceil((v0_base + max_vreg + 1) / 4) * 4
					t0:32 &= 0xfffffffc
					t1:32 = t0:32
					t1:32 += 4
					t1:32 >>= 2
					if t1:32 >u 48 then
						goto .fail
					end
					mem32[stack + frame.scr0] = t0:32
					mem32[stack + frame.full_regs] = t1:32

					t0 = 0
					mem64[stack + frame.op_idx] = t0
					mem32[stack + frame.saw_end] = t0:32

					.op_lp:
					t0 = mem64[stack + frame.op_idx]
					t1 = mem64[stack + frame.op_cnt]
					if t0 >=u t1 then
						goto .finish
					end
					op_p = t0
					op_p <<= 3
					t1 = mem64[stack + frame.ops_ptr]
					op_p += t1                  // op_p = &ops[i]
					// Update provenance cursor for this IR op
					mem32[out_p + Ir3Out.cur_op] = t0:32
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					dst_v:32 = mem8[op_p + shir.ShaderIrOp.dst]
					src0_v:32 = mem8[op_p + shir.ShaderIrOp.src0]

					match t0
						when shir.SH_OP_IF, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_COND, shir.SH_OP_WHILE_END then
							t1:32 = shir.SHPROV_FLG_CONTROL_FLOW
						when shir.SH_OP_BARRIER then
							t1:32 = shir.SHPROV_FLG_HAZARD_SYNC
						else
							t1:32 = 0
					end
					mem32[out_p + Ir3Out.cur_flags] = t1:32
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]

					match t0
						when shir.SH_OP_END goto .op_end
						when shir.SH_OP_MOV_IMM goto .op_mov_imm
						when shir.SH_OP_MOV_UNIFORM goto .op_mov_unif
						when shir.SH_OP_MOV_SYS goto .op_mov_sys
						when shir.SH_OP_ADD_U32 then
							a0:32 = IR3_OPC_ADD_U
							goto .do_bin_cat2
						when shir.SH_OP_SUB_U32 then
							a0:32 = IR3_OPC_SUB_U
							goto .do_bin_cat2
						when shir.SH_OP_AND_U32 then
							a0:32 = IR3_OPC_AND_B
							goto .do_bin_cat2
						when shir.SH_OP_OR_U32 then
							a0:32 = IR3_OPC_OR_B
							goto .do_bin_cat2
						when shir.SH_OP_XOR_U32 then
							a0:32 = IR3_OPC_XOR_B
							goto .do_bin_cat2
						when shir.SH_OP_SHL_U32_IMM then
							a0:32 = IR3_OPC_SHL_B
							goto .do_shift_imm
						when shir.SH_OP_SHR_U32_IMM then
							a0:32 = IR3_OPC_SHR_B
							goto .do_shift_imm
						when shir.SH_OP_SHR_S32_IMM then
							a0:32 = IR3_OPC_ASHR_B
							goto .do_shift_imm
						when shir.SH_OP_MIN_U32 then
							a0:32 = IR3_OPC_MIN_U
							goto .do_bin_cat2
						when shir.SH_OP_MAX_U32 then
							a0:32 = IR3_OPC_MAX_U
							goto .do_bin_cat2
						when shir.SH_OP_MIN_S32 then
							a0:32 = IR3_OPC_MIN_S
							goto .do_bin_cat2
						when shir.SH_OP_MAX_S32 then
							a0:32 = IR3_OPC_MAX_S
							goto .do_bin_cat2
						when shir.SH_OP_FSAT goto .op_fsat
						when shir.SH_OP_BFE_U32 goto .op_bfe_u32
						when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .op_unpack_u4x8
						when shir.SH_OP_PACK_UNORM4X8_F32 goto .op_pack_u4x8
						when shir.SH_OP_ADD_U32_IMM then
							a0:32 = IR3_OPC_ADD_U
							goto .do_imm32_alu
						when shir.SH_OP_AND_U32_IMM then
							a0:32 = IR3_OPC_AND_B
							goto .do_imm32_alu
						when shir.SH_OP_OR_U32_IMM then
							a0:32 = IR3_OPC_OR_B
							goto .do_imm32_alu
						when shir.SH_OP_STORE_U32 goto .op_store_u32
						when shir.SH_OP_MOV_REG goto .op_mov_reg
						when shir.SH_OP_LOAD_U32 goto .op_load_u32
						when shir.SH_OP_FADD then
							a0:32 = IR3_OPC_ADD_F
							goto .do_bin_cat2
						when shir.SH_OP_FMUL then
							a0:32 = IR3_OPC_MUL_F
							goto .do_bin_cat2
						when shir.SH_OP_FMIN then
							a0:32 = IR3_OPC_MIN_F
							goto .do_bin_cat2
						when shir.SH_OP_FMAX then
							a0:32 = IR3_OPC_MAX_F
							goto .do_bin_cat2
						when shir.SH_OP_FSUB goto .op_fsub
						when shir.SH_OP_FNEG goto .op_fneg
						when shir.SH_OP_FABS goto .op_fabs
						when shir.SH_OP_FFLOOR goto .op_ffloor
						when shir.SH_OP_U32_TO_F32 then
							a2:32 = IR3_TYPE_U32
							a3:32 = IR3_TYPE_F32
							goto .do_cov
						when shir.SH_OP_F32_TO_U32 then
							a2:32 = IR3_TYPE_F32
							a3:32 = IR3_TYPE_U32
							goto .do_cov
						when shir.SH_OP_S32_TO_F32 then
							a2:32 = IR3_TYPE_S32
							a3:32 = IR3_TYPE_F32
							goto .do_cov
						when shir.SH_OP_F32_TO_S32 then
							a2:32 = IR3_TYPE_F32
							a3:32 = IR3_TYPE_S32
							goto .do_cov
						when shir.SH_OP_IF goto .op_if
						when shir.SH_OP_ELSE goto .op_else
						when shir.SH_OP_ENDIF goto .op_endif
						when shir.SH_OP_WHILE_BEGIN goto .op_while_begin
						when shir.SH_OP_WHILE_COND goto .op_while_cond
						when shir.SH_OP_WHILE_END goto .op_while_end
						when shir.SH_OP_ATOMIC_ADD_U32 goto .op_atomic_add_u32
						when shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID goto .next_op
						when shir.SH_OP_ATOMIC_CAS_U32 goto .op_atomic_cas_u32
						when shir.SH_OP_ATOMIC_ADD_F32 goto .op_atomic_add_f32
						when shir.SH_OP_SHARED_BYTES goto .op_shared_bytes
						when shir.SH_OP_BARY_F goto .op_bary_f
						when shir.SH_OP_DISCARD goto .op_discard
						else
							goto .op_ext
					end

					// ---- SH_OP_DISCARD (91): cmps.u32.eq p0.x, r0.x, r0.x; (rpt5)nop; kill p0.x ----
					.op_discard:
					a0:32 = IR3_OPC_CMPS_U
					a1:32 = 4               // EQ (always true for r0.x == r0.x)
					a2:32 = IR3_REG_P0_X
					a3:32 = 0
					a4:32 = 0
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = 6               // 6-cycle ALU -> cat0 predicate latency
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					invoke enc_kill
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .next_op

					// ---- SH_OP_END ----
					.op_end:
					t1:32 = mem32[stack + frame.cf_depth]
					if t1:32 ~= 0 then
						goto .fail          // reject end_shader inside unclosed if/while!
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = 1               // flush ALU + emit (sy)(ss)nop before `end`
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					invoke enc_end
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t1:32 = 1
					mem32[stack + frame.saw_end] = t1:32
					goto .finish

					// ---- SH_OP_MOV_IMM ----
					.op_mov_imm:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 += t0:32
					a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					invoke enc_mov_imm
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_MOV_UNIFORM ----
					.op_mov_unif:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.UNIF_MAX then
						goto .fail
					end
					a1:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a1:32 &= 0xff
					a1:32 <<= 1
					a1:32 += src0_v:32      // cslot = num_bufs * 2 + uniform_slot
					mem32[stack + frame.tmp_a] = a1:32
					t1:32 = mem32[stack + frame.max_cslot]
					if a1:32 >u t1:32 then
						mem32[stack + frame.max_cslot] = a1:32
					end
					// Peephole: fold single-use MOV_UNIFORM (vT = u_K) directly into next op's c[slot] when next.dst == vT!
					t0 = mem64[stack + frame.op_idx]
					t0 += 1
					t1 = mem64[stack + frame.op_cnt]
					if t0 <u t1 then
						a4 = t0
						a4 <<= 3
						t1 = mem64[stack + frame.ops_ptr]
						a4 += t1                    // a4 = &ops[i + 1]
						a5:32 = mem8[a4 + shir.ShaderIrOp.dst]
						if a5:32 == dst_v:32 then
							a0:32 = mem8[a4 + shir.ShaderIrOp.op]
							a2:32 = mem8[a4 + shir.ShaderIrOp.src0]
							a3:32 = mem8[a4 + shir.ShaderIrOp.src1]
							// Case 1: SH_OP_FMA (23): mad.f32 dst, s0, s1, s2 (src1 & src3 accept c[slot]; s0*s1 commutative!)
							if a0:32 == shir.SH_OP_FMA then
								a5:32 = mem32[a4 + shir.ShaderIrOp.imm32]
								if a2:32 <u shir.VREG_MAX then
									if a3:32 <u shir.VREG_MAX then
										if a5:32 <u shir.VREG_MAX then
											// Subcase 1a: s0 == vT, s1 != vT, s2 != vT -> mad.f32 dst, c[slot], s1, s2
											if a2:32 == dst_v:32 then
												if a3:32 ~= dst_v:32 then
													if a5:32 ~= dst_v:32 then
														mem32[stack + frame.tmp_b] = a3:32
														t0:32 = mem32[out_p + Ir3Out.v0_base]
														a1:32 = a5:32
														a1:32 += t0:32
														a1:32 |= 0x80
														a1:32 <<= 8
														a3:32 += t0:32
														a3:32 |= 0x80
														a1:32 |= a3:32
														a2:32 = dst_v:32
														a2:32 += t0:32
														a2:32 |= 0x80
														a0 = out_p
														invoke sb_wait
														if res == 0 then
															goto .fail
														end
														t0 = mem64[stack + frame.op_idx]
														t0 += 1
														mem64[stack + frame.op_idx] = t0
														a4 = t0
														a4 <<= 3
														t1 = mem64[stack + frame.ops_ptr]
														a4 += t1
														t0:32 = mem32[out_p + Ir3Out.v0_base]
														a0:32 = dst_v:32
														a0:32 += t0:32
														a1:32 = mem32[stack + frame.tmp_a]
														a1:32 |= 0x1000
														a2:32 = mem32[stack + frame.tmp_b]
														a2:32 += t0:32
														a3:32 = mem32[a4 + shir.ShaderIrOp.imm32]
														a3:32 += t0:32
														invoke enc_mad_f32
														a1 = res
														a0 = out_p
														invoke push_word
														if res == 0 then
															goto .fail
														end
														goto .mark_dst_alu
													end
												end
												// Subcase 1b: s1 == vT, s0 != vT, s2 != vT -> commute s0*s1: mad.f32 dst, c[slot], s0, s2
											elseif a3:32 == dst_v:32 then
												if a2:32 ~= dst_v:32 then
													if a5:32 ~= dst_v:32 then
														mem32[stack + frame.tmp_b] = a2:32
														t0:32 = mem32[out_p + Ir3Out.v0_base]
														a1:32 = a5:32
														a1:32 += t0:32
														a1:32 |= 0x80
														a1:32 <<= 8
														a2:32 += t0:32
														a2:32 |= 0x80
														a1:32 |= a2:32
														a2:32 = dst_v:32
														a2:32 += t0:32
														a2:32 |= 0x80
														a0 = out_p
														invoke sb_wait
														if res == 0 then
															goto .fail
														end
														t0 = mem64[stack + frame.op_idx]
														t0 += 1
														mem64[stack + frame.op_idx] = t0
														a4 = t0
														a4 <<= 3
														t1 = mem64[stack + frame.ops_ptr]
														a4 += t1
														t0:32 = mem32[out_p + Ir3Out.v0_base]
														a0:32 = dst_v:32
														a0:32 += t0:32
														a1:32 = mem32[stack + frame.tmp_a]
														a1:32 |= 0x1000
														a2:32 = mem32[stack + frame.tmp_b]
														a2:32 += t0:32
														a3:32 = mem32[a4 + shir.ShaderIrOp.imm32]
														a3:32 += t0:32
														invoke enc_mad_f32
														a1 = res
														a0 = out_p
														invoke push_word
														if res == 0 then
															goto .fail
														end
														goto .mark_dst_alu
													end
												end
												// Subcase 1c: s2 == vT, s0 != vT, s1 != vT -> mad.f32 dst, s0, s1, c[slot]
											elseif a5:32 == dst_v:32 then
												if a2:32 ~= dst_v:32 then
													if a3:32 ~= dst_v:32 then
														mem32[stack + frame.tmp_b] = a2:32
														t0:32 = mem32[out_p + Ir3Out.v0_base]
														a1:32 = a3:32
														a1:32 += t0:32
														a1:32 |= 0x80
														a1:32 <<= 8
														a2:32 += t0:32
														a2:32 |= 0x80
														a1:32 |= a2:32
														a2:32 = dst_v:32
														a2:32 += t0:32
														a2:32 |= 0x80
														a0 = out_p
														invoke sb_wait
														if res == 0 then
															goto .fail
														end
														t0 = mem64[stack + frame.op_idx]
														t0 += 1
														mem64[stack + frame.op_idx] = t0
														a4 = t0
														a4 <<= 3
														t1 = mem64[stack + frame.ops_ptr]
														a4 += t1
														t0:32 = mem32[out_p + Ir3Out.v0_base]
														a0:32 = dst_v:32
														a0:32 += t0:32
														a1:32 = mem32[stack + frame.tmp_b]
														a1:32 += t0:32
														a2:32 = mem8[a4 + shir.ShaderIrOp.src1]
														a2:32 += t0:32
														a3:32 = mem32[stack + frame.tmp_a]
														a3:32 |= 0x1000
														invoke enc_mad_f32
														a1 = res
														a0 = out_p
														invoke push_word
														if res == 0 then
															goto .fail
														end
														goto .mark_dst_alu
													end
												end
											end
										end
									end
								end
								// Case 2: Cat2 binary float/int ops (FADD/FSUB/FMUL/FMIN/FMAX/ADD_U32/SUB_U32/AND/OR/XOR)
							elseif a2:32 <u shir.VREG_MAX then
								if a3:32 <u shir.VREG_MAX then
									if a2:32 ~= a3:32 then
										t1:32 = 0xff
										match a0
											when shir.SH_OP_FADD then
												t1:32 = IR3_OPC_ADD_F
											when shir.SH_OP_FSUB then
												t1:32 = IR3_OPC_ADD_F | 0x100
											when shir.SH_OP_FMUL then
												t1:32 = IR3_OPC_MUL_F
											when shir.SH_OP_FMIN then
												t1:32 = IR3_OPC_MIN_F
											when shir.SH_OP_FMAX then
												t1:32 = IR3_OPC_MAX_F
											when shir.SH_OP_ADD_U32 then
												t1:32 = IR3_OPC_ADD_U
											when shir.SH_OP_SUB_U32 then
												t1:32 = IR3_OPC_SUB_U
											when shir.SH_OP_AND_U32 then
												t1:32 = IR3_OPC_AND_B
											when shir.SH_OP_OR_U32 then
												t1:32 = IR3_OPC_OR_B
											when shir.SH_OP_XOR_U32 then
												t1:32 = IR3_OPC_XOR_B
										end
										if t1:32 ~= 0xff then
											// Check if either src0 == vT or src1 == vT (and other is a GPR)
											a5:32 = 0xff
											if a2:32 == dst_v:32 then
												a5:32 = a3:32       // other = src1; c[slot] goes in ms1!
											elseif a3:32 == dst_v:32 then
												a5:32 = a2:32       // other = src0; c[slot] goes in ms2!
												t1:32 |= 0x200      // flag: const in ms2
											end
											if a5:32 ~= 0xff then
												mem32[stack + frame.tmp_b] = t1:32
												t0:32 = mem32[out_p + Ir3Out.v0_base]
												a1:32 = a5:32
												a1:32 += t0:32
												a1:32 |= 0x80
												a2:32 = dst_v:32
												a2:32 += t0:32
												a2:32 |= 0x80
												a0 = out_p
												invoke sb_wait
												if res == 0 then
													goto .fail
												end
												t0 = mem64[stack + frame.op_idx]
												t0 += 1
												mem64[stack + frame.op_idx] = t0
												a4 = t0
												a4 <<= 3
												t1 = mem64[stack + frame.ops_ptr]
												a4 += t1
												t1:32 = mem32[stack + frame.tmp_b]
												t0:32 = mem32[out_p + Ir3Out.v0_base]
												a0:32 = t1:32
												a0:32 &= 0x3f       // ir3 Cat2 opcode
												a1:32 = 0           // cond = 0
												a2:32 = dst_v:32
												a2:32 += t0:32
												a5:32 = t1:32
												a5:32 &= 0x200
												if a5:32 == 0 then
													// const in ms1, GPR src1 in ms2
													a3:32 = mem32[stack + frame.tmp_a]
													a3:32 |= 0x1000
													a4:32 = mem8[a4 + shir.ShaderIrOp.src1]
													a4:32 += t0:32
												else
													// GPR src0 in ms1, const in ms2
													a3:32 = mem8[a4 + shir.ShaderIrOp.src0]
													a3:32 += t0:32
													a4:32 = mem32[stack + frame.tmp_a]
													a4:32 |= 0x1000
												end
												t1:32 &= 0x100      // FSUB -> negate ms2!
												if t1:32 ~= 0 then
													a4:32 |= 0x4000
												end
												invoke enc_cat2
												a1 = res
												a0 = out_p
												invoke push_word
												if res == 0 then
													goto .fail
												end
												goto .mark_dst_alu
											end
										end
									end
								end
							end
						end
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 += t0:32
					a1:32 = mem32[stack + frame.tmp_a]
					invoke enc_mov_const
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_MOV_SYS ----
					.op_mov_sys:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.SH_SYS_COUNT then
						goto .fail
					end
					if src0_v:32 == shir.SH_SYS_INSTANCE_ID then
						t1:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
						t1:32 >>= 8
						if t1:32 ~= shir.SH_STAGE_VERTEX then
							goto .fail
						end
						// Adreno A7xx VS instance_id arrives in r3.x (regid 12) via VFD_CONTROL_1.REGID4INST (v0_base shifted to 16)
						a0 = out_p
						a1:32 = 12 | 0x80
						a2:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 += t0:32
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 += t0:32
						a1:32 = 12
						invoke enc_mov_gpr
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .mark_dst_alu
					end
					if src0_v:32 == shir.SH_SYS_PRIM_ID then
						t1:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
						t1:32 >>= 8
						if t1:32 ~= shir.SH_STAGE_FRAGMENT then
							goto .fail
						end
						// Adreno A7xx FS prim_id arrives in r0.z (regid 2) via HLSQ_CONTROL_2_REG.PRIMIDREGID
						a0 = out_p
						a1:32 = 2 | 0x80
						a2:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 += t0:32
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 += t0:32
						a1:32 = 2
						invoke enc_mov_gpr
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .mark_dst_alu
					end
					if src0_v:32 >=u shir.SH_SYS_IN_POS_X then
						// VS vertex attributes: IN_POS (r0.xyzw = 0..3), IN_COL (r1.xyzw = 4..7), IN_UV (r2.xyzw = 8..11)
						a1:32 = src0_v:32
						a1:32 -= shir.SH_SYS_IN_POS_X
						mem32[stack + frame.tmp_a] = a1:32
						a0 = out_p
						a1:32 |= 0x80
						a2:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 += t0:32
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 += t0:32
						a1:32 = mem32[stack + frame.tmp_a]
						invoke enc_mov_gpr
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .mark_dst_alu
					end
					if src0_v:32 <u shir.SH_SYS_WG_ID_X then
						// LOCAL_ID_X/Y/Z -> r0.{x,y,z}
						a0 = out_p
						a1:32 = src0_v:32
						a1:32 |= 0x80
						a2:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 += t0:32
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 += t0:32
						a1:32 = src0_v:32
						invoke enc_mov_gpr
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .mark_dst_alu
					end
					if src0_v:32 <u shir.SH_SYS_GLOBAL_ID_X then
						// WG_ID_X/Y/Z -> r48.{x,y,z} (192..194)
						a0 = out_p
						a1:32 = 0
						a2:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 += t0:32
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 += t0:32
						a1:32 = src0_v:32
						a1:32 -= shir.SH_SYS_WG_ID_X
						a1:32 += IR3_REG_WGID_X
						invoke enc_mov_gpr
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .mark_dst_alu
					end
					// GLOBAL_ID_{X,Y,Z} = wg_id * local_dim + local_id
					// When local_dim is a power of 2, emit exact 32-bit shl.b + add.u (no 24-bit truncation!).
					t1:32 = src0_v:32
					t1:32 -= shir.SH_SYS_GLOBAL_ID_X    // axis = 0, 1, 2
					mem32[stack + frame.tmp_a] = t1:32
					a1:32 = mem32[ir_p + shir.ShaderIr.local_x]
					if t1:32 == 1 then
						a1:32 = mem32[ir_p + shir.ShaderIr.local_y]
					elseif t1:32 == 2 then
						a1:32 = mem32[ir_p + shir.ShaderIr.local_z]
					end
					mem32[stack + frame.tmp_b] = a1:32
					if a1:32 == 1 then
						// Exact 32-bit add.u dst, r48.{axis}, r0.{axis}
						a0 = out_p
						a1:32 = t1:32
						a1:32 |= 0x80
						a2:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 += t0:32
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = IR3_OPC_ADD_U
						a1:32 = 0
						a2:32 = dst_v:32
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 += t0:32
						a3:32 = mem32[stack + frame.tmp_a]
						a4:32 = a3:32
						a3:32 += IR3_REG_WGID_X
						invoke enc_cat2
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .mark_dst_alu
					end
					if a1:32 ~= 0 then
						t0:32 = a1:32
						t0:32 -= 1
						t0:32 &= a1:32
						if t0:32 == 0 then
							// Power-of-2 local_dim > 1: shift = log2(d), shl.b scr1, r48.{axis}, #shift; add.u dst, scr1, r0.{axis}
							t0:32 = 0
							while a1:32 >u 1 do
								a1:32 >>= 1
								t0:32 += 1
							end
							mem32[stack + frame.tmp_b] = t0:32
							a0 = out_p
							a1:32 = 0
							a2:32 = mem32[stack + frame.scr0]
							a2:32 += 1
							a2:32 |= 0x80
							invoke sb_wait
							if res == 0 then
								goto .fail
							end
							a0:32 = IR3_OPC_SHL_B
							a1:32 = 0
							a2:32 = mem32[stack + frame.scr0]
							a2:32 += 1
							a3:32 = mem32[stack + frame.tmp_a]
							a3:32 += IR3_REG_WGID_X
							a4:32 = mem32[stack + frame.tmp_b]
							a4:32 |= 0x2000
							invoke enc_cat2
							a1 = res
							a0 = out_p
							invoke push_word
							if res == 0 then
								goto .fail
							end
							a0 = out_p
							a1:32 = mem32[stack + frame.scr0]
							a1:32 += 1
							invoke sb_mark_alu
							goto .gid_add_local
						end
					end
					// Non-power-of-2 local_dim fallback: mov_imm scr0, d; mul.u24 scr1, r48.{axis}, scr0; add.u dst, scr1, r0.{axis}
					a0 = out_p
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = mem32[stack + frame.scr0]
					a1:32 = mem32[stack + frame.tmp_b]
					invoke enc_mov_imm              // scr0 = local_dim
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a2:32 = a1:32
					a1:32 |= 0x80
					a2:32 += 1
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					// mul.u24 scr1, r48.{axis}, scr0
					a0:32 = IR3_OPC_MUL_U24
					a1:32 = 0
					a4:32 = mem32[stack + frame.scr0]
					a2:32 = a4:32
					a2:32 += 1
					a3:32 = mem32[stack + frame.tmp_a]
					a3:32 += IR3_REG_WGID_X
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					invoke sb_mark_alu
					.gid_add_local:
					// add.u dst, scr1, r0.{axis}
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					a1:32 |= 0x80
					a1:32 <<= 8
					t0:32 = mem32[stack + frame.scr0]
					t0:32 += 1
					t0:32 |= 0x80
					a1:32 |= t0:32
					a2:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = IR3_OPC_ADD_U
					a1:32 = 0
					a2:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 += t0:32
					a3:32 = mem32[stack + frame.scr0]
					a3:32 += 1
					a4:32 = mem32[stack + frame.tmp_a]
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- Binary GPR-GPR ops: ADD, SUB, AND, OR, XOR, FADD, FMUL, FMIN, FMAX ----
					.do_bin_cat2:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp_a] = a0:32
					mem32[stack + frame.tmp_b] = t1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = t1:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.tmp_a]
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem32[stack + frame.tmp_b]
					a4:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_MUL_U32 is delegated to lower_ext_op ----

					// ---- Shift-by-immediate ops: SHL_U32_IMM, SHR_U32_IMM ----
					.do_shift_imm:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp_a] = a0:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.tmp_a]
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a4:32 &= 31
					a4:32 |= 0x2000
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_FSAT (77): 1-insn max.f (sat) dst, src0, src0 ----
					.op_fsat:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_MAX_F
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = a3:32
					invoke enc_cat2
					movi @t1, 1 << 42
					a1 = res
					a1 |= t1
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_BFE_U32 (74): shr.b scr0, src0, off; mov scr0+1, mask; and.b dst, scr0, scr0+1 ----
					.op_bfe_u32:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = mem32[stack + frame.scr0]
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_SHR_B
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a4:32 &= 31
					a4:32 |= 0x2000
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					// mask = (1 << width) - 1
					a0:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a0:32 >>= 8
					a0:32 &= 31
					a1:32 = 1
					while a0:32 ~= 0 do
						a1:32 <<= 1
						a0:32 -= 1
					end
					a1:32 -= 1
					a0:32 = mem32[stack + frame.scr0]
					a0:32 += 1
					invoke enc_mov_imm
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					invoke sb_mark_alu
					// Wait & and.b dst, scr0, scr0+1
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = mem32[stack + frame.scr0]
					a3:32 |= 0x80
					a1:32 |= a3:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_AND_B
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = mem32[stack + frame.scr0]
					a4:32 = a3:32
					a4:32 += 1
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_UNPACK_UNORM4X8_F32 (75): shr -> and 0xff -> cov.u32f32 -> mul (1/255) ----
					.op_unpack_u4x8:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = mem32[stack + frame.scr0]
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_SHR_B
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a4:32 &= 3
					a4:32 <<= 3
					a4:32 |= 0x2000
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = IR3_OPC_AND_B
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a3:32 = a2:32
					a4:32 = 0x20ff
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = mem32[stack + frame.scr0]
					a1:32 = a0:32
					a2:32 = IR3_TYPE_U32
					a3:32 = IR3_TYPE_F32
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					a0:32 = mem32[stack + frame.scr0]
					a0:32 += 1
					movi @a1:32, 0x3b808081
					invoke enc_mov_imm
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = mem32[stack + frame.scr0]
					a3:32 |= 0x80
					a1:32 |= a3:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_MUL_F
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = mem32[stack + frame.scr0]
					a4:32 = a3:32
					a4:32 += 1
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_PACK_UNORM4X8_F32 (76): clamp(sat)*255+0.5 -> cov.f32u32 -> shift/or RGBA8 ----
					.op_pack_u4x8:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX - 3 then
						goto .fail
					end
					t0:32 = 0
					mem32[stack + frame.tmp_a] = t0:32
					.pack_u4_lp:
					t1:32 = mem32[stack + frame.tmp_a]
					if t1:32 >=u 4 then
						goto .pack_u4_done
					end
					// 1. max.f (sat) scr0, s0+c, s0+c
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t1:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = mem32[stack + frame.scr0]
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					t1:32 = mem32[stack + frame.tmp_a]
					a0:32 = IR3_OPC_MAX_F
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a3:32 = src0_v:32
					a3:32 += t1:32
					a3:32 += t0:32
					a4:32 = a3:32
					invoke enc_cat2
					movi @t1, 1 << 42
					a1 = res
					a1 |= t1
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					// 2. mov scr0+1, 255.0; mul.f scr0, scr0, scr0+1
					a0:32 = mem32[stack + frame.scr0]
					a0:32 += 1
					movi @a1:32, 0x437f0000
					invoke enc_mov_imm
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = mem32[stack + frame.scr0]
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = a3:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = IR3_OPC_MUL_F
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a3:32 = a2:32
					a4:32 = a2:32
					a4:32 += 1
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					// 3. mov scr0+1, 0.5; add.f scr0, scr0, scr0+1
					a0:32 = mem32[stack + frame.scr0]
					a0:32 += 1
					movi @a1:32, 0x3f000000
					invoke enc_mov_imm
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 1
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = mem32[stack + frame.scr0]
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = a3:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = IR3_OPC_ADD_F
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a3:32 = a2:32
					a4:32 = a2:32
					a4:32 += 1
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					// 4. cov.f32u32 scr0, scr0
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = mem32[stack + frame.scr0]
					a1:32 = a0:32
					a2:32 = IR3_TYPE_F32
					a3:32 = IR3_TYPE_U32
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					invoke sb_mark_alu
					t1:32 = mem32[stack + frame.tmp_a]
					if t1:32 == 0 then
						// scr0+2 = scr0
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						a1:32 |= 0x80
						a2:32 = mem32[stack + frame.scr0]
						a2:32 += 2
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = mem32[stack + frame.scr0]
						a1:32 = a0:32
						a0:32 += 2
						a2:32 = IR3_TYPE_U32
						a3:32 = IR3_TYPE_U32
						invoke enc_cov
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						a1:32 += 2
						invoke sb_mark_alu
					else
						// shl.b scr0, scr0, c*8; or.b scr0+2, scr0+2, scr0
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						a1:32 |= 0x80
						a2:32 = a1:32
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = IR3_OPC_SHL_B
						a1:32 = 0
						a2:32 = mem32[stack + frame.scr0]
						a3:32 = a2:32
						a4:32 = mem32[stack + frame.tmp_a]
						a4:32 <<= 3
						a4:32 |= 0x2000
						invoke enc_cat2
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						invoke sb_mark_alu
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						a1:32 |= 0x80
						a1:32 <<= 8
						a3:32 = mem32[stack + frame.scr0]
						a3:32 += 2
						a3:32 |= 0x80
						a1:32 |= a3:32
						a2:32 = a3:32
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = IR3_OPC_OR_B
						a1:32 = 0
						a2:32 = mem32[stack + frame.scr0]
						a2:32 += 2
						a3:32 = a2:32
						a4:32 = mem32[stack + frame.scr0]
						invoke enc_cat2
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						a1:32 += 2
						invoke sb_mark_alu
					end
					t1:32 = mem32[stack + frame.tmp_a]
					t1:32 += 1
					mem32[stack + frame.tmp_a] = t1:32
					goto .pack_u4_lp
					.pack_u4_done:
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 2
					a1:32 |= 0x80
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 2
					a2:32 = IR3_TYPE_U32
					a3:32 = IR3_TYPE_U32
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- 32-bit Immediate ALU ops: ADD_U32_IMM, AND_U32_IMM, OR_U32_IMM ----
					.do_imm32_alu:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp_a] = a0:32
					a4:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					// Check if (int32_t)imm fits signed 11-bit [-1024, 1023]: (imm + 1024) <= 2047 unsigned
					t1:32 = a4:32
					t1:32 += 1024
					if t1:32 >u 2047 then
						a0 = out_p
						a1:32 = 0
						a2:32 = mem32[stack + frame.scr0]
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = mem32[stack + frame.scr0]
						a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
						invoke enc_mov_imm
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						invoke sb_mark_alu
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0 = out_p
						a1:32 = mem32[stack + frame.scr0]
						a1:32 |= 0x80
						a1:32 <<= 8
						a3:32 = src0_v:32
						a3:32 += t0:32
						a3:32 |= 0x80
						a1:32 |= a3:32
						a2:32 = dst_v:32
						a2:32 += t0:32
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 = mem32[stack + frame.tmp_a]
						a1:32 = 0
						a2:32 = dst_v:32
						a2:32 += t0:32
						a3:32 = src0_v:32
						a3:32 += t0:32
						a4:32 = mem32[stack + frame.scr0]
						invoke enc_cat2
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .mark_dst_alu
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.tmp_a]
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a4:32 &= 0x7ff
					a4:32 |= 0x2000
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_STORE_U32: buf[dst][byte_off=src0] = val=src1 ----
					.op_store_u32:
					a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a0:32 &= 0xff
					if dst_v:32 >=u a0:32 then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = dst_v:32
					a1:32 <<= 1                 // base_cslot = buf_id * 2
					a2:32 = src0_v:32
					a2:32 += t0:32              // byte_off GPR
					a3:32 = mem32[stack + frame.scr0]
					invoke emit_addr64
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					t1:32 = mem32[stack + frame.scr0]
					a3:32 = t1:32
					a3:32 += 1
					a3:32 |= 0x80
					a1:32 |= a3:32
					a1:32 <<= 8
					t1:32 |= 0x80
					a1:32 |= t1:32              // packed_srcs = (scr0, scr1, val_g)
					mem32[stack + frame.tmp_a] = a1:32
					a0 = out_p
					movi @a2:32, 2 << 16             // extra_lat = 2 (ALU -> Cat6)
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.scr0]
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					invoke enc_stg_u32
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					movi @a2:32, 2 << 16             // kind = 2 (Cat6 store -> ss_war on scr0, scr1, val_g)
					invoke sb_mark_async
					goto .next_op

					// ---- SH_OP_MOV_REG: dst = src0 ----
					.op_mov_reg:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if dst_v:32 == src0_v:32 then
						goto .next_op
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = src0_v:32
					a1:32 += t0:32
					invoke enc_mov_gpr
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_LOAD_U32: dst = buf[src0][byte_off=src1] ----
					.op_load_u32:
					a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a0:32 &= 0xff
					if src0_v:32 >=u a0:32 then
						goto .fail
					end
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 <<= 1                 // base_cslot = buf_id * 2
					a2:32 = t1:32
					a2:32 += t0:32              // byte_off GPR
					a3:32 = mem32[stack + frame.scr0]
					invoke emit_addr64
					if res == 0 then
						goto .fail
					end
					t1:32 = mem32[stack + frame.scr0]
					a1:32 = t1:32
					a1:32 += 1
					a1:32 |= 0x80
					a1:32 <<= 8
					t1:32 |= 0x80
					a1:32 |= t1:32              // packed_srcs = (scr0, scr1)
					mem32[stack + frame.tmp_a] = a1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = mem32[stack + frame.scr0]
					invoke enc_ldg_u32
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 1 << 16    // kind = 1 -> sy_pend(dst) + ss_war(scr0, scr1)
					invoke sb_mark_async
					goto .next_op

					// ---- Phase 3: f32 Binary ALU (FSUB) ----
					.op_fsub:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp_b] = t1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = t1:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_ADD_F
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem32[stack + frame.tmp_b]
					a4:32 += t0:32
					a4:32 |= 0x4000             // (neg) on src2 -> add.f dst, src0, (neg)src1
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- SH_OP_FMA, SH_OP_SELECT, Cat4 SFU, SH_OP_FFRACT, LOAD/STORE_SHARED, BARRIER, SAMPLE_TEX2D are delegated to lower_ext_op ----

					// ---- Unary Float ALU: FNEG, FABS, FFLOOR ----
					.op_fneg:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_ABSNEG_F
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x4000             // (neg)
					a4:32 = 0
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu
					.op_fabs:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_ABSNEG_F
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x8000             // (abs)
					a4:32 = 0
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu
					.op_ffloor:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_FLOOR_F
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = 0
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- Cat4 SFU & SH_OP_FFRACT are delegated to lower_ext_op ----

					// ---- Cat1 Type Conversions: U32_TO_F32, F32_TO_U32, S32_TO_F32, F32_TO_S32 ----
					.do_cov:
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp_a] = a2:32
					mem32[stack + frame.tmp_b] = a3:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = src0_v:32
					a1:32 += t0:32
					a2:32 = mem32[stack + frame.tmp_a]
					a3:32 = mem32[stack + frame.tmp_b]
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- Structured Control Flow: IF / ELSE / ENDIF / WHILE_BEGIN / WHILE_COND / WHILE_END ----
					.op_if:
					a0:32 = mem32[stack + frame.cf_depth]
					if a0:32 >=u shir.SH_CF_MAX_DEPTH then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a5:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a1:32 = a5:32
					a1:32 &= 0xff               // cond
					a5:32 >>= 8                 // cmptype
					if a1:32 >=u shir.SH_CMP_COUNT then
						goto .fail
					end
					if a5:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .fail
					end
					a0:32 = IR3_OPC_CMPS_U
					if a5:32 == shir.SH_CMPTYPE_F32 then
						a0:32 = IR3_OPC_CMPS_F
					elseif a5:32 == shir.SH_CMPTYPE_S32 then
						a0:32 = IR3_OPC_CMPS_S
					end
					mem32[stack + frame.tmp_a] = a0:32
					mem32[stack + frame.tmp_b] = a1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = t1:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = 0
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.tmp_a]
					a1:32 = mem32[stack + frame.tmp_b]
					a2:32 = IR3_REG_P0_X
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a4:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// Flush pending hazards + 6-cycle ALU -> cat0 flow predicate latency
					a0 = out_p
					a1:32 = 6
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					// Record br_idx, emit br !p0.x, #0 placeholder
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_a] = t0:32
					a0:32 = 1                   // inv1 = 1 (!p0.x)
					a1:32 = 0
					invoke enc_br
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// Push CF_IF frame
					t0:32 = mem32[stack + frame.cf_depth]
					addr_stack @a0, frame.cf_stack
					a1 = t0
					a1 <<= 4
					a0 += a1
					a2:32 = IR3_CF_IF
					mem32[a0 + 0] = a2:32
					a2:32 = mem32[stack + frame.tmp_a]
					mem32[a0 + 4] = a2:32       // patch_idx = br_idx
					a2:32 = 0
					mem32[a0 + 8] = a2:32
					t0:32 += 1
					mem32[stack + frame.cf_depth] = t0:32
					t1:32 = mem32[stack + frame.max_cf_depth]
					if t0:32 >u t1:32 then
						mem32[stack + frame.max_cf_depth] = t0:32
					end
					goto .next_op

					.op_else:
					t1:32 = mem32[stack + frame.cf_depth]
					if t1:32 == 0 then
						goto .fail
					end
					t1:32 -= 1
					addr_stack @a0, frame.cf_stack
					a1 = t1
					a1 <<= 4
					a0 += a1
					a2:32 = mem32[a0 + 0]
					if a2:32 ~= IR3_CF_IF then
						goto .fail
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					// Emit jump #0 (placeholder -> merge_idx)
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_a] = t0:32      // jmp_idx
					a0:32 = 0
					invoke enc_jump
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// Fold (jp) onto first instruction of else block (0 extra bytes/cycles!)
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_b] = t0:32      // else_idx
					t1:32 = mem32[out_p + Ir3Out.pend_flags]
					t1:32 |= IR3_PEND_JP
					mem32[out_p + Ir3Out.pend_flags] = t1:32
					// Patch original IF br !p0.x with (else_idx - br_idx)
					t1:32 = mem32[stack + frame.cf_depth]
					t1:32 -= 1
					addr_stack @a0, frame.cf_stack
					a1 = t1
					a1 <<= 4
					a0 += a1
					a2:32 = mem32[a0 + 4]                   // br_idx
					a3:32 = mem32[stack + frame.tmp_b]      // else_idx
					a3:32 -= a2:32
					a4 = mem64[out_p + Ir3Out.base]
					a2 <<= 3
					a4 += a2
					mem32[a4] = a3:32                       // low 32 bits = IMMED
					a2:32 = IR3_CF_IF_ELSE
					mem32[a0 + 0] = a2:32
					a2:32 = mem32[stack + frame.tmp_a]      // patch_idx = jmp_idx
					mem32[a0 + 4] = a2:32
					goto .next_op

					.op_endif:
					t1:32 = mem32[stack + frame.cf_depth]
					if t1:32 == 0 then
						goto .fail
					end
					t1:32 -= 1
					addr_stack @a0, frame.cf_stack
					a1 = t1
					a1 <<= 4
					a0 += a1
					a2:32 = mem32[a0 + 0]
					if a2:32 ~= IR3_CF_IF then
						if a2:32 ~= IR3_CF_IF_ELSE then
							goto .fail
						end
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					// Fold (jp) onto first instruction after endif (0 extra bytes/cycles!)
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_a] = t0:32      // merge_idx
					t1:32 = mem32[out_p + Ir3Out.pend_flags]
					t1:32 |= IR3_PEND_JP
					mem32[out_p + Ir3Out.pend_flags] = t1:32
					// Patch br_idx (or jmp_idx) with (merge_idx - patch_idx)
					t1:32 = mem32[stack + frame.cf_depth]
					t1:32 -= 1
					mem32[stack + frame.cf_depth] = t1:32
					addr_stack @a0, frame.cf_stack
					a1 = t1
					a1 <<= 4
					a0 += a1
					a2:32 = mem32[a0 + 4]                   // patch_idx
					a3:32 = mem32[stack + frame.tmp_a]      // merge_idx
					a3:32 -= a2:32
					a4 = mem64[out_p + Ir3Out.base]
					a2 <<= 3
					a4 += a2
					mem32[a4] = a3:32
					goto .next_op

					.op_while_begin:
					t1:32 = mem32[stack + frame.cf_depth]
					if t1:32 >=u shir.SH_CF_MAX_DEPTH then
						goto .fail
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_a] = t0:32      // hdr_idx
					t1:32 = mem32[out_p + Ir3Out.pend_flags]
					t1:32 |= IR3_PEND_JP
					mem32[out_p + Ir3Out.pend_flags] = t1:32
					t0:32 = mem32[stack + frame.cf_depth]
					addr_stack @a0, frame.cf_stack
					a1 = t0
					a1 <<= 4
					a0 += a1
					a2:32 = IR3_CF_WHILE_HDR
					mem32[a0 + 0] = a2:32
					a2:32 = 0
					mem32[a0 + 4] = a2:32
					a2:32 = mem32[stack + frame.tmp_a]      // hdr_idx
					mem32[a0 + 8] = a2:32
					t0:32 += 1
					mem32[stack + frame.cf_depth] = t0:32
					t1:32 = mem32[stack + frame.max_cf_depth]
					if t0:32 >u t1:32 then
						mem32[stack + frame.max_cf_depth] = t0:32
					end
					goto .next_op

					.op_while_cond:
					a0:32 = mem32[stack + frame.cf_depth]
					if a0:32 == 0 then
						goto .fail
					end
					a0:32 -= 1
					addr_stack @a1, frame.cf_stack
					a2 = a0
					a2 <<= 4
					a1 += a2
					a2:32 = mem32[a1 + 0]
					if a2:32 ~= IR3_CF_WHILE_HDR then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					a5:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a1:32 = a5:32
					a1:32 &= 0xff               // cond
					a5:32 >>= 8                 // cmptype
					if a1:32 >=u shir.SH_CMP_COUNT then
						goto .fail
					end
					if a5:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .fail
					end
					a0:32 = IR3_OPC_CMPS_U
					if a5:32 == shir.SH_CMPTYPE_F32 then
						a0:32 = IR3_OPC_CMPS_F
					elseif a5:32 == shir.SH_CMPTYPE_S32 then
						a0:32 = IR3_OPC_CMPS_S
					end
					mem32[stack + frame.tmp_a] = a0:32
					mem32[stack + frame.tmp_b] = a1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = t1:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = 0
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.tmp_a]
					a1:32 = mem32[stack + frame.tmp_b]
					a2:32 = IR3_REG_P0_X
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a4:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = 6
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_a] = t0:32      // br_idx
					a0:32 = 1                               // inv1 = 1 (!p0.x)
					a1:32 = 0
					invoke enc_br
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[stack + frame.cf_depth]
					t0:32 -= 1
					addr_stack @a0, frame.cf_stack
					a1 = t0
					a1 <<= 4
					a0 += a1
					a2:32 = IR3_CF_WHILE_COND
					mem32[a0 + 0] = a2:32
					a2:32 = mem32[stack + frame.tmp_a]      // patch_idx = br_idx
					mem32[a0 + 4] = a2:32
					goto .next_op

					.op_while_end:
					t1:32 = mem32[stack + frame.cf_depth]
					if t1:32 == 0 then
						goto .fail
					end
					t1:32 -= 1
					addr_stack @a0, frame.cf_stack
					a1 = t1
					a1 <<= 4
					a0 += a1
					a2:32 = mem32[a0 + 0]
					if a2:32 ~= IR3_CF_WHILE_COND then
						goto .fail
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					t1:32 = mem32[stack + frame.cf_depth]
					t1:32 -= 1
					addr_stack @a0, frame.cf_stack
					a1 = t1
					a1 <<= 4
					a0 += a1
					a1:32 = mem32[a0 + 8]                   // hdr_idx
					a2 = mem64[out_p + Ir3Out.count]        // back_idx
					a0:32 = a1:32
					a0:32 -= a2:32                          // signed negative delta (hdr_idx - back_idx)
					invoke enc_jump
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// Fold (jp) onto first instruction after while loop (0 extra bytes/cycles!)
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_a] = t0:32      // exit_idx
					t1:32 = mem32[out_p + Ir3Out.pend_flags]
					t1:32 |= IR3_PEND_JP
					mem32[out_p + Ir3Out.pend_flags] = t1:32
					// Patch WHILE_COND br !p0.x with (exit_idx - br_idx)
					t1:32 = mem32[stack + frame.cf_depth]
					t1:32 -= 1
					mem32[stack + frame.cf_depth] = t1:32
					addr_stack @a0, frame.cf_stack
					a1 = t1
					a1 <<= 4
					a0 += a1
					a2:32 = mem32[a0 + 4]                   // br_idx
					a3:32 = mem32[stack + frame.tmp_a]      // exit_idx
					a3:32 -= a2:32
					a4 = mem64[out_p + Ir3Out.base]
					a2 <<= 3
					a4 += a2
					mem32[a4] = a3:32
					goto .next_op

					// ---- Track 3: SH_OP_LOAD_SHARED_U32, SH_OP_STORE_SHARED_U32, SH_OP_BARRIER are delegated to lower_ext_op ----

					// ---- Track 3: SH_OP_ATOMIC_ADD_U32 (dst = atomic_add(buf[imm32][src0], src1)) ----
					.op_atomic_add_u32:
					a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]     // buf_id
					a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a0:32 &= 0xff
					if a1:32 >=u a0:32 then
						goto .fail
					end
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 <<= 1                 // base_cslot = buf_id * 2
					a2:32 = src0_v:32
					a2:32 += t0:32              // byte_off GPR
					a3:32 = mem32[stack + frame.scr0]
					invoke emit_addr64
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					t1:32 = mem32[stack + frame.scr0]
					a3:32 = t1:32
					a3:32 += 1
					a3:32 |= 0x80
					a1:32 |= a3:32
					a1:32 <<= 8
					t1:32 |= 0x80
					a1:32 |= t1:32              // packed_srcs = (scr0, scr1, val_g)
					mem32[stack + frame.tmp_a] = a1:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32              // dst GPR (old value)
					a1:32 = mem32[stack + frame.scr0]
					a2:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a2:32 += t0:32              // val GPR
					invoke enc_atomic_g_add_u32
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 1 << 16
					invoke sb_mark_async
					goto .next_op

					// ---- SH_OP_FS_OUT (70) / SH_OP_VS_EXPORT_PRIM_ID (73) — declarative (handled in prescan & metadata) ----


					// ---- SH_OP_ATOMIC_CAS_U32 (72): atomic.g.cmpxchg (Cat6 opc=21, data pair = [expected, desired]) ----
					.op_atomic_cas_u32:
					a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a1:32 = a2:32
					a1:32 >>= 8
					a1:32 &= 0xff                       // buf_id
					a2:32 &= 0xff                       // desired_vreg
					a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a0:32 &= 0xff
					if a1:32 >=u a0:32 then
						goto .fail
					end
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp_a] = t1:32  // expected_vreg
					mem32[stack + frame.tmp_b] = a2:32  // desired_vreg
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 <<= 1                         // base_cslot = buf_id * 2
					a2:32 = src0_v:32
					a2:32 += t0:32
					a3:32 = mem32[stack + frame.scr0]
					invoke emit_addr64
					if res == 0 then
						goto .fail
					end
					// Adreno ir3 data pair: scr0+2 = expected, scr0+3 = desired (opposite of AMD!)
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = mem32[stack + frame.tmp_a]
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = mem32[stack + frame.scr0]
					a2:32 += 2
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.scr0]
					a0:32 += 2
					a1:32 = mem32[stack + frame.tmp_a]
					a1:32 += t0:32
					invoke enc_mov_gpr
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 2
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = mem32[stack + frame.tmp_b]
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = mem32[stack + frame.scr0]
					a2:32 += 3
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.scr0]
					a0:32 += 3
					a1:32 = mem32[stack + frame.tmp_b]
					a1:32 += t0:32
					invoke enc_mov_gpr
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 3
					invoke sb_mark_alu
					// Pack all 4 scratch regs (scr0..scr0+3) as Cat6 inputs (extra_lat=2)
					t1:32 = mem32[stack + frame.scr0]
					a1:32 = t1:32
					a1:32 += 3
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = t1:32
					a3:32 += 2
					a3:32 |= 0x80
					a1:32 |= a3:32
					a1:32 <<= 8
					a3:32 = t1:32
					a3:32 += 1
					a3:32 |= 0x80
					a1:32 |= a3:32
					a1:32 <<= 8
					t1:32 |= 0x80
					a1:32 |= t1:32
					mem32[stack + frame.tmp_a] = a1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					// atomic.g.cmpxchg.untyped.1d.u32.1.g r{dst+v0_base}, r{scr0}, r{scr0+2} (cat6 opc=21, G=1, type=u32)
					movi @a1, (6 << 61) | (21 << 54) | (1 << 52) | (3 << 49) | 1
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2 &= 0xff
					a2 <<= 32
					a1 |= a2
					a2:32 = mem32[stack + frame.scr0]
					a3 = a2
					a3 &= 0xff
					a3 <<= 14
					a1 |= a3
					a2 += 2
					a2 &= 0xff
					a2 <<= 24
					a1 |= a2
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 1 << 16
					invoke sb_mark_async
					goto .next_op

					// ---- SH_OP_ATOMIC_ADD_F32 (71): inline atomic.g.cmpxchg CAS loop + branchstack accounting ----
					.op_atomic_add_f32:
					a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]     // buf_id
					a0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a0:32 &= 0xff
					if a1:32 >=u a0:32 then
						goto .fail
					end
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					mem32[stack + frame.tmp_b] = t1:32  // val_vreg
					// Account for the 1 hardware branchstack level consumed by the CAS loop!
					a2:32 = mem32[stack + frame.cf_depth]
					a2:32 += 1
					a3:32 = mem32[stack + frame.max_cf_depth]
					if a2:32 >u a3:32 then
						mem32[stack + frame.max_cf_depth] = a2:32
					end
					a0 = out_p
					a1:32 = 0
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a1:32 <<= 1                         // base_cslot = buf_id * 2
					a2:32 = src0_v:32
					a2:32 += t0:32
					a3:32 = mem32[stack + frame.scr0]
					invoke emit_addr64
					if res == 0 then
						goto .fail
					end
					t1:32 = mem32[stack + frame.scr0]
					a1:32 = t1:32
					a1:32 += 1
					a1:32 |= 0x80
					a1:32 <<= 8
					t1:32 |= 0x80
					a1:32 |= t1:32
					a2:32 = mem32[stack + frame.scr0]
					a2:32 += 2
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					// 1. ldg.u32 scr0+2, g[scr0] + (sy)nop
					a0:32 = mem32[stack + frame.scr0]
					a1:32 = a0:32
					a0:32 += 2
					invoke enc_ldg_u32
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0:32 = 0
					a1:32 = 1
					a2:32 = 0
					invoke enc_nop
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// 2. loop_hdr: (jp)nop
					t0 = mem64[out_p + Ir3Out.count]
					mem32[stack + frame.tmp_a] = t0:32
					invoke enc_jp_nop
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// 3. add.f scr0+3, scr0+2, val_gpr + (rpt5)nop
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_ADD_F
					a1:32 = 0
					a2:32 = mem32[stack + frame.scr0]
					a3:32 = a2:32
					a3:32 += 2
					a2:32 += 3
					a4:32 = mem32[stack + frame.tmp_b]
					a4:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0:32 = 5
					a1:32 = 0
					a2:32 = 0
					invoke enc_nop
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// 4. atomic.g.cmpxchg scr0+3, g[scr0], scr0+2 (pair=[scr0+2(exp), scr0+3(des)], dst=scr0+3(old)) + (sy)(ss)nop
					movi @a1, (6 << 61) | (21 << 54) | (1 << 52) | (3 << 49) | 1
					a2:32 = mem32[stack + frame.scr0]
					a3 = a2
					a3 &= 0xff
					a3 <<= 14
					a1 |= a3
					a3 = a2
					a3 += 2
					a3 &= 0xff
					a3 <<= 24
					a1 |= a3
					a2 += 3
					a2 &= 0xff
					a2 <<= 32
					a1 |= a2
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0:32 = 0
					a1:32 = 1
					a2:32 = 1
					invoke enc_nop
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// 5. cmps.u.ne p0.x, scr0+3, scr0+2; mov scr0+2, scr0+3; (rpt5)nop
					a0:32 = IR3_OPC_CMPS_U
					a1:32 = shir.SH_CMP_NE
					a2:32 = IR3_REG_P0_X
					a3:32 = mem32[stack + frame.scr0]
					a4:32 = a3:32
					a3:32 += 3
					a4:32 += 2
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0:32 = mem32[stack + frame.scr0]
					a1:32 = a0:32
					a0:32 += 2
					a1:32 += 3
					invoke enc_mov_gpr
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0:32 = 5
					a1:32 = 0
					a2:32 = 0
					invoke enc_nop
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// 6. br p0.x, #(loop_hdr - cur_idx); (jp)nop; mov dst, scr0+2
					a2 = mem64[out_p + Ir3Out.count]
					a1:32 = mem32[stack + frame.tmp_a]
					a1:32 -= a2:32
					a0:32 = 0                           // inv1 = 0 (branch if p0.x true)
					invoke enc_br
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					invoke enc_jp_nop
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = mem32[stack + frame.scr0]
					a1:32 += 2
					invoke enc_mov_gpr
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					// Clear scr0..scr1 ready timestamps from emit_addr64 before marking dst
					a1:32 = mem32[stack + frame.scr0]
					a2 = out_p
					a2 += Ir3Out.reg_ready
					t0:32 = 0
					mem32[a2 + a1 * 4] = t0:32
					a1:32 += 1
					mem32[a2 + a1 * 4] = t0:32
					goto .mark_dst_alu

					// ---- Track 3: SH_OP_SHARED_BYTES (declare workgroup shared memory size 4..32768) ----
					.op_shared_bytes:
					a0:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					if a0:32 == 0 then
						goto .next_op
					end
					a1:32 = a0:32
					a1:32 &= 3
					if a1:32 ~= 0 then
						goto .fail
					end
					a1:32 = shir.SH_MAX_SHARED_BYTES
					if a0:32 >u a1:32 then
						goto .fail
					end
					a0:32 += 1023
					a0:32 >>= 10                // shared_kib = ceil(bytes / 1024) (1..32)
					a1:32 = mem32[stack + frame.shared_kib]
					if a0:32 >u a1:32 then
						mem32[stack + frame.shared_kib] = a0:32
					end
					goto .next_op

					// ---- Track 4: SH_OP_BARY_F (dst = bary.f(vpc_slot=src0, ei=imm32&1)) ----
					.op_bary_f:
					a0:32 = mem32[stack + frame.saw_bary_ei]
					if a0:32 ~= 0 then
						goto .fail              // reject bary after (ei) VPC release!
					end
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u 64 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = 0x80                // reads r0.x (regid 0)
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = src0_v:32
					a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a2:32 &= 1
					if a2:32 ~= 0 then
						mem32[stack + frame.saw_bary_ei] = a2:32
					end
					invoke enc_bary_f
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .mark_dst_alu

					// ---- Track 5: SH_OP_SAMPLE_TEX2D & extended ops delegated to lower_ext_op ----
					.op_ext:
					a0 = out_p
					a1 = op_p
					a2:32 = mem32[stack + frame.scr0]
					t1:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					t1:32 >>= 8
					t1:32 <<= 16
					a2:32 |= t1:32                  // pass stage in upper 16 bits of arg2
					invoke lower_ext_op
					if res == 0 then
						goto .fail
					end
					goto .next_op

					.mark_dst_alu:
					a0 = out_p
					a1:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 += t0:32
					invoke sb_mark_alu

					.next_op:
					t0 = mem64[stack + frame.op_idx]
					t0 += 1
					mem64[stack + frame.op_idx] = t0
					goto .op_lp

					.finish:
					// Reject unclosed structured control flow at end of IR stream
					t0:32 = mem32[stack + frame.cf_depth]
					if t0:32 ~= 0 then
						goto .fail
					end
					// If IR omitted SH_OP_END, flush scoreboard + append (sy)(ss)nop + end automatically (GENERATED)
					t0:32 = mem32[stack + frame.saw_end]
					if t0:32 == 0 then
						movi @t0:32, shir.SHPROV_NONE
						mem32[out_p + Ir3Out.cur_op] = t0:32
						t0:32 = shir.SHPROV_FLG_GENERATED
						mem32[out_p + Ir3Out.cur_flags] = t0:32
						a0 = out_p
						a1:32 = 0
						a2:32 = 1
						invoke sb_flush
						if res == 0 then
							goto .fail
						end
						invoke enc_end
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
					end

					// Pad with at least 4 trailing NOPs and round up to 16-instruction (128B) alignment
					movi @t0:32, shir.SHPROV_NONE
					mem32[out_p + Ir3Out.cur_op] = t0:32
					t0:32 = shir.SHPROV_FLG_GENERATED | shir.SHPROV_FLG_PADDING
					mem32[out_p + Ir3Out.cur_flags] = t0:32
					// Reuse op_p (abi.s1) as target_insns
					op_p = mem64[out_p + Ir3Out.count]
					op_p += 4
					op_p += IR3_INSTR_ALIGN - 1
					op_p >>= 4
					op_p <<= 4                      // target_insns = align_up(count + 4, 16)
					.pad_lp:
					t0 = mem64[out_p + Ir3Out.count]
					if t0 >=u op_p then
						goto .fill_meta
					end
					a0:32 = 0
					a1:32 = 0
					a2:32 = 0
					invoke enc_nop
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .pad_lp

					.fill_meta:
					// Populate portable ShaderArtifact (reuse dst_v = abi.s2 as art_p)
					dst_v = mem64[stack + frame.art_ptr]
					a1 = op_p
					a1 <<= 3                        // code_bytes = target_insns * 8
					mem64[dst_v + shir.ShaderArtifact.code_bytes] = a1
					a2 = op_p
					a2 >>= 4                        // instr_units = target_insns / 16
					mem32[dst_v + shir.ShaderArtifact.instr_units] = a2:32
					a2:32 = mem32[stack + frame.full_regs]
					mem32[dst_v + shir.ShaderArtifact.full_regs] = a2:32
					// Scale const_vec4s dynamically in hardware 4-vec4 (16-scalar) CONSTLEN units (min 4, uncapped!)
					a3:32 = mem32[stack + frame.max_cslot]
					a2:32 = a3:32
					a2:32 += 16
					a2:32 >>= 4
					a2:32 <<= 2
					mem32[dst_v + shir.ShaderArtifact.const_vec4s] = a2:32
					a2:32 = 0
					mem32[dst_v + shir.ShaderArtifact.buf_cbase] = a2:32
					a2:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a2:32 &= 0xff
					a2:32 <<= 1                     // user_cbase = num_bufs * 2
					mem32[dst_v + shir.ShaderArtifact.user_cbase] = a2:32
					a2:32 = mem32[stack + frame.max_cf_depth]
					a2:32 <<= 1                     // hw branchstack = max_cf_depth * 2
					if a2:32 >u 64 then
						a2:32 = 64
					end
					a3:32 = mem32[stack + frame.shared_kib]
					a3:32 <<= 8
					a2:32 |= a3:32                  // flags[15:8] = shared_kib (0..32) for CS
					a3:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
					a3:32 >>= 8
					if a3:32 == shir.SH_STAGE_FRAGMENT then
						a3:32 = mem32[stack + frame.mrt_cfg]
						t0:32 = a3:32
						t0:32 &= 0xf
						if t0:32 ~= 0 then
							t0:32 <<= 8
							a2:32 |= t0:32          // flags[11:8]  = active MRT mask
							a3:32 >>= 8
							a3:32 &= 0xffff
							a3:32 <<= 12
							a2:32 |= a3:32          // flags[27:12] = 4x4-bit MRT formats
						end
					end
					mem32[dst_v + shir.ShaderArtifact.flags] = a2:32

					// Emit register allocation records if prov sink is active
					// Save v0_base before reusing out_p=prov, op_p=code_bytes, dst_v=limit, src0_v=idx
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					mem32[stack + frame.tmp_a] = t0:32
					out_p = mem64[out_p + Ir3Out.prov]
					if out_p ~= 0 then
						op_p = mem64[dst_v + shir.ShaderArtifact.code_bytes]
						dst_v:32 = mem32[stack + frame.max_vreg]
						src0_v:32 = 0
						.ir3_rv_lp:
						if src0_v:32 >u dst_v:32 then
							goto .ir3_rs
						end
						a0 = out_p
						a1:32 = 0
						a2:32 = op_p:32
						a3:32 = src0_v:32
						a3:32 |= shir.SHREG_CLS_IR3_FULL << 16
						a4:32 = src0_v:32
						t0:32 = mem32[stack + frame.tmp_a]
						a4:32 += t0:32
						invoke reg_push
						src0_v:32 += 1
						goto .ir3_rv_lp
						.ir3_rs:
						dst_v:32 = mem32[stack + frame.scr0]
						src0_v:32 = 0
						.ir3_rs_lp:
						if src0_v:32 >=u 4 then
							goto .ir3_ok
						end
						a0 = out_p
						a1:32 = 0
						a2:32 = op_p:32
						movi @a3:32, shir.SHREG_VREG_NONE | (shir.SHREG_CLS_IR3_FULL << 16) | (shir.SHREG_FLG_SCRATCH << 24)
						a4:32 = dst_v:32
						a4:32 += src0_v:32
						invoke reg_push
						src0_v:32 += 1
						goto .ir3_rs_lp
					end

					.ir3_ok:
					res = 1
					goto .ret_ok

					.fail:
					res = 0
					.ret_ok:
				end
				ret
			end

		// lower_ext_op(arg0=Ir3Out*, arg1=ShaderIrOp*, arg2=scr0|(stage<<16)) -> ret0=1 ok / 0 fail
		// Lowers extended ops: MUL_U32, FMA, SELECT, Cat4 SFU, FFRACT, LOAD/STORE_SHARED, BARRIER, SAMPLE_TEX2D,
		// F16_LO/HI/PACK, DDX/DDY, CMP, F*_IMM, FMAMK/FMAAK/FNMA/FSIN_TURN/FCOS_TURN.
		lower_ext_op:
			do
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stage_v: u32, tmp_a: u32, tmp_b: u32), align 16
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					let out_p @ abi.s0, op_p @ abi.s1, scr0_g @ abi.s2, dst_v @ abi.s3, src0_v @ abi.s4

					out_p = a0
					op_p = a1
					t0:32 = a2:32
					t0:32 >>= 16
					mem32[stack + frame.stage_v] = t0:32
					scr0_g:32 = a2:32
					scr0_g:32 &= 0xffff
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					dst_v:32 = mem8[op_p + shir.ShaderIrOp.dst]
					src0_v:32 = mem8[op_p + shir.ShaderIrOp.src0]
					if dst_v:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if src0_v:32 >=u shir.VREG_MAX then
						goto .fail
					end

					match t0
						when shir.SH_OP_MUL_U32 goto .ext_mul_u32
						when shir.SH_OP_FMA goto .ext_fma
						when shir.SH_OP_SELECT goto .ext_select
						when shir.SH_OP_FRCP, shir.SH_OP_FRSQ, shir.SH_OP_FSQRT, shir.SH_OP_FSIN, shir.SH_OP_FCOS, shir.SH_OP_FEXP2, shir.SH_OP_FLOG2 goto .do_cat4
						when shir.SH_OP_FFRACT goto .ext_ffract
						when shir.SH_OP_LOAD_SHARED_U32 goto .ext_load_shared
						when shir.SH_OP_STORE_SHARED_U32 goto .ext_store_shared
						when shir.SH_OP_BARRIER goto .ext_barrier
						when shir.SH_OP_SAMPLE_TEX2D goto .ext_sample_tex2d
						when shir.SH_OP_F16_LO_TO_F32 goto .ext_f16_lo
						when shir.SH_OP_F16_HI_TO_F32 goto .ext_f16_hi
						when shir.SH_OP_PACK_F16 goto .ext_pack_f16
						when shir.SH_OP_DDX then
							t1:32 = 0x16
							goto .do_dxy
						when shir.SH_OP_DDY then
							t1:32 = 0x17
							goto .do_dxy
						when shir.SH_OP_CMP goto .ext_cmp
						when shir.SH_OP_FNMA goto .ext_fnma
						when shir.SH_OP_FSIN_TURN, shir.SH_OP_FCOS_TURN goto .do_trig_turn
						when shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK goto .ext_f32_imm
						else
							goto .fail
					end

					// SH_OP_MUL_U32 (6): exact 32x32->low32 via 3x 16x16->32 mull.u decomposition
					.ext_mul_u32:
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					// scr0 = mull.u(a, b) = a_lo * b_lo
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = t1:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_MULL_U
					a1:32 = 0
					a2:32 = scr0_g:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a4:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					// scr1 = shr.b(a, 16) = a_hi
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 += 1
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_SHR_B
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 += 1
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = 0x2000 | 16
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu
					// scr3 = shr.b(b, 16) = b_hi
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 += 3
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_SHR_B
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 += 3
					a3:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a3:32 += t0:32
					a4:32 = 0x2000 | 16
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 3
					invoke sb_mark_alu
					// scr1 = mull.u(scr1, b) = a_hi * b_lo
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = scr0_g:32
					a3:32 += 1
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = a3:32
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_MULL_U
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 += 1
					a3:32 = a2:32
					a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a4:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu
					// scr2 = mull.u(a, scr3) = a_lo * b_hi
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = scr0_g:32
					a1:32 += 3
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = scr0_g:32
					a2:32 += 2
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_MULL_U
					a1:32 = 0
					a2:32 = scr0_g:32
					a4:32 = a2:32
					a4:32 += 3
					a2:32 += 2
					a3:32 = src0_v:32
					a3:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 2
					invoke sb_mark_alu
					// scr2 = add.u(scr1, scr2) = a_hi*b_lo + a_lo*b_hi
					a1:32 = scr0_g:32
					a1:32 += 2
					a1:32 |= 0x80
					a2:32 = a1:32
					a1:32 <<= 8
					a3:32 = scr0_g:32
					a3:32 += 1
					a3:32 |= 0x80
					a1:32 |= a3:32
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = IR3_OPC_ADD_U
					a1:32 = 0
					a2:32 = scr0_g:32
					a3:32 = a2:32
					a3:32 += 1
					a2:32 += 2
					a4:32 = a2:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 2
					invoke sb_mark_alu
					// scr2 = shl.b(scr2, 16)
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 2
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = IR3_OPC_SHL_B
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 += 2
					a3:32 = a2:32
					a4:32 = 0x2000 | 16
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 2
					invoke sb_mark_alu
					// dst = add.u(scr0, scr2)
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = scr0_g:32
					a1:32 += 2
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = scr0_g:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_ADD_U
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = scr0_g:32
					a4:32 = scr0_g:32
					a4:32 += 2
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .alu_mark

					// SH_OP_FMA (23) / SH_OP_SELECT (52)
					.ext_fma:
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = a3:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a4:32 = t1:32
					a4:32 += t0:32
					a4:32 |= 0x80
					a1:32 |= a4:32
					a1:32 <<= 8
					a4:32 = src0_v:32
					a4:32 += t0:32
					a4:32 |= 0x80
					a1:32 |= a4:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = src0_v:32
					a1:32 += t0:32
					a2:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a2:32 += t0:32
					a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a3:32 += t0:32
					goto .do_mad
					.ext_select:
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a3:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = a3:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a4:32 = t1:32
					a4:32 += t0:32
					a4:32 |= 0x80
					a1:32 |= a4:32
					a1:32 <<= 8
					a4:32 = src0_v:32
					a4:32 += t0:32
					a4:32 |= 0x80
					a1:32 |= a4:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32              // src1 = true val
					a2:32 = src0_v:32
					a2:32 += t0:32              // src2 = cond
					a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a3:32 += t0:32              // src3 = false val
					invoke enc_sel_b32
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .alu_mark

					// Cat4 SFU: FRCP(26), FRSQ(27), FSQRT(28), FSIN(47), FCOS(48), FEXP2(49), FLOG2(50)
					.do_cat4:
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16    // extra_lat=2 (6-cycle ALU->Cat4)
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					match t0
						when shir.SH_OP_FRSQ then
							a0:32 = IR3_CAT4_RSQ
						when shir.SH_OP_FSQRT then
							a0:32 = IR3_CAT4_SQRT
						when shir.SH_OP_FLOG2 then
							a0:32 = IR3_CAT4_LOG2
						when shir.SH_OP_FEXP2 then
							a0:32 = IR3_CAT4_EXP2
						when shir.SH_OP_FSIN then
							a0:32 = IR3_CAT4_SIN
						when shir.SH_OP_FCOS then
							a0:32 = IR3_CAT4_COS
						else
							a0:32 = IR3_CAT4_RCP
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = dst_v:32
					a1:32 += t0:32
					a2:32 = src0_v:32
					a2:32 += t0:32
					invoke enc_cat4
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)                // kind = 0 (Cat4 SFU -> ss_pend)
					invoke sb_mark_async
					res = 1
					goto .done

					// SH_OP_FFRACT (51): floor.f scr0, src0; add.f dst, src0, (neg)scr0
					.ext_ffract:
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_FLOOR_F
					a1:32 = 0
					a2:32 = scr0_g:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = 0
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_ADD_F
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = scr0_g:32
					a4:32 |= 0x4000             // (neg) on src2 -> x - floor(x)
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .alu_mark

					// SH_OP_LOAD_SHARED_U32 (40)
					.ext_load_shared:
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					mem32[stack + frame.tmp_a] = a1:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = src0_v:32
					a1:32 += t0:32
					invoke enc_ldl_u32
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 3 << 16    // kind = 3 -> ldl retires on (ss): ss_pend(dst) + ss_war(addr)
					invoke sb_mark_async
					res = 1
					goto .done

					// SH_OP_STORE_SHARED_U32 (41)
					.ext_store_shared:
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = t1:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					mem32[stack + frame.tmp_a] = a1:32
					movi @a2:32, 2 << 16
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = src0_v:32
					a0:32 += t0:32
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					invoke enc_stl_u32
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					movi @a2:32, 2 << 16                         // kind = 2 -> ss_war(addr, val)
					invoke sb_mark_async
					res = 1
					goto .done

					// SH_OP_BARRIER (42)
					.ext_barrier:
					a0 = out_p
					a1:32 = 0
					a2:32 = 0
					invoke sb_flush
					if res == 0 then
						goto .fail
					end
					invoke enc_fence_glrw
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					invoke enc_bar_glrw
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0:32 = 0
					a1:32 = 1
					a2:32 = 1
					invoke enc_nop
					a1 = res
					a0 = out_p
					invoke push_word
					goto .done

					// SH_OP_SAMPLE_TEX2D (46)
					.ext_sample_tex2d:
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					if dst_v:32 >=u shir.VREG_MAX - 3 then
						goto .fail
					end
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					if a2:32 >=u shir.TEX_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = scr0_g:32
					a1:32 = src0_v:32
					a1:32 += t0:32
					invoke enc_mov_gpr
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 += 1
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = scr0_g:32
					a0:32 += 1
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					invoke enc_mov_gpr
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu
					t1:32 = mem32[stack + frame.stage_v]
					if t1:32 ~= shir.SH_STAGE_FRAGMENT then
						// Explicit LOD 0.0f in scr0_g + 2 for Compute & Vertex stages!
						a0 = out_p
						a1:32 = 0
						a2:32 = scr0_g:32
						a2:32 += 2
						a2:32 |= 0x80
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						a0:32 = scr0_g:32
						a0:32 += 2
						a1:32 = 0
						invoke enc_mov_imm
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						a0 = out_p
						a1:32 = scr0_g:32
						a1:32 += 2
						invoke sb_mark_alu
						// packed_srcs = (scr0, scr0+1, scr0+2)
						a1:32 = scr0_g:32
						a1:32 += 2
						a1:32 |= 0x80
						a1:32 <<= 8
						a3:32 = scr0_g:32
						a3:32 += 1
						a3:32 |= 0x80
						a1:32 |= a3:32
						a1:32 <<= 8
						a3:32 = scr0_g:32
						a3:32 |= 0x80
						a1:32 |= a3:32
					else
						// packed_srcs = (scr0, scr0+1)
						a1:32 = scr0_g:32
						a1:32 += 1
						a1:32 |= 0x80
						a1:32 <<= 8
						a3:32 = scr0_g:32
						a3:32 |= 0x80
						a1:32 |= a3:32
					end
					mem32[stack + frame.tmp_a] = a1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a2:32 |= 4 << 8
					a2:32 |= 2 << 16    // 4 dest regs, extra_lat=2 (6-cycle ALU->Cat5)
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t1:32 = mem32[stack + frame.stage_v]
					if t1:32 ~= shir.SH_STAGE_FRAGMENT then
						// Cat5 saml.f32 (opc=5, explicit LOD in SRC2 = scr0_g + 2)
						movi @a1, (5 << 61) | (5 << 54) | (1 << 44) | (0xf << 40) | 1
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a2:32 = dst_v:32
						a2:32 += t0:32
						a2 &= 0xff
						a2 <<= 32
						a1 |= a2
						a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
						a2 &= 0xf
						a3 = a2
						a3 <<= 21               // SAMP (bits 24:21)
						a1 |= a3
						a2 <<= 25               // TEX  (bits 31:25)
						a1 |= a2
						a2 = scr0_g
						a2 &= 0xff
						a3 = a2
						a3 += 2
						a3 &= 0xff
						a3 <<= 9                // SRC2 = LOD reg (bits 16:9)
						a1 |= a3
						a2 <<= 1                // SRC1 = UV pair (bits 8:1)
						a1 |= a2
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
					else
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 = dst_v:32
						a0:32 += t0:32
						a1:32 = scr0_g:32
						a2:32 = mem32[op_p + shir.ShaderIrOp.imm32]
						invoke enc_sam_f32
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_a]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a2:32 |= 4 << 8
					a2:32 |= 1 << 16    // kind = 1 -> sy_pend(dst..dst+3) + ss_war(uv[+lod])
					invoke sb_mark_async
					res = 1
					goto .done

					// SH_OP_F16_LO_TO_F32 (53) / F16_HI_TO_F32 (54) / PACK_F16 (55)
					.ext_f16_lo:
					if scr0_g:32 >=u 96 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = scr0_g:32
					a0:32 <<= 1                     // MERGEDREGS: hr{scr0*2} = low 16b of r{scr0}
					a1:32 = src0_v:32
					a1:32 += t0:32
					a2:32 = IR3_TYPE_U32
					a3:32 = IR3_TYPE_U16
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = scr0_g:32
					a1:32 <<= 1
					a2:32 = IR3_TYPE_F16
					a3:32 = IR3_TYPE_F32
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .alu_mark

					.ext_f16_hi:
					if scr0_g:32 >=u 96 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_SHR_B
					a1:32 = 0
					a2:32 = scr0_g:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = 0x2010
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = scr0_g:32
					a0:32 <<= 1                     // MERGEDREGS: hr{scr0*2} = low 16b of r{scr0}
					a1:32 = scr0_g:32
					a2:32 = IR3_TYPE_U32
					a3:32 = IR3_TYPE_U16
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = scr0_g:32
					a1:32 <<= 1
					a2:32 = IR3_TYPE_F16
					a3:32 = IR3_TYPE_F32
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .alu_mark

					.ext_pack_f16:
					if scr0_g:32 >=u 96 then
						goto .fail
					end
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = scr0_g:32
					a0:32 <<= 1                     // MERGEDREGS: hr{scr0*2} = low 16b of r{scr0}
					a1:32 = src0_v:32
					a1:32 += t0:32
					a2:32 = IR3_TYPE_F32
					a3:32 = IR3_TYPE_F16
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					a1:32 |= 0x80
					a2:32 = scr0_g:32
					a2:32 += 1
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = scr0_g:32
					a0:32 += 1
					a0:32 <<= 1                     // MERGEDREGS: hr{(scr0+1)*2} = low 16b of r{scr0+1}
					a1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a1:32 += t0:32
					a2:32 = IR3_TYPE_F32
					a3:32 = IR3_TYPE_F16
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = scr0_g:32
					a1:32 = scr0_g:32
					a1:32 <<= 1
					a2:32 = IR3_TYPE_U16
					a3:32 = IR3_TYPE_U32
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = scr0_g:32
					a0:32 += 1
					a1:32 = a0:32
					a1:32 <<= 1
					a2:32 = IR3_TYPE_U16
					a3:32 = IR3_TYPE_U32
					invoke enc_cov
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					a1:32 |= 0x80
					a2:32 = a1:32
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = IR3_OPC_SHL_B
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 += 1
					a3:32 = a2:32
					a4:32 = 0x2010
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 += 1
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = scr0_g:32
					a1:32 += 1
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = scr0_g:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_OR_B
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = scr0_g:32
					a4:32 = scr0_g:32
					a4:32 += 1
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .alu_mark

					// SH_OP_DDX (56) / SH_OP_DDY (57) -> Cat5 dsx.f32 / dsy.f32 (6-cycle ALU->Cat5 hazard + (sy) scoreboard)
					.do_dxy:
					mem32[stack + frame.tmp_a] = t1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x80
					mem32[stack + frame.tmp_b] = a1:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16    // extra_lat=2 (6-cycle ALU->Cat5)
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = src0_v:32
					a1:32 += t0:32
					a0 &= 0xff
					a1 &= 0xff
					t1:32 = mem32[stack + frame.tmp_a]
					t1 &= 0x1f
					movi @a3, (5 << 61) | (1 << 44) | (1 << 40) | 1
					t1 <<= 54
					a3 |= t1
					a0 <<= 32
					a3 |= a0
					a1 <<= 1
					a3 |= a1
					a1 = a3
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = mem32[stack + frame.tmp_b]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 1 << 16    // kind = 1 -> sy_pend(dst) + ss_war(src0)
					invoke sb_mark_async
					res = 1
					goto .done

					// SH_OP_CMP (58)
					.ext_cmp:
					a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
					if a4:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a1:32 = t1:32
					a1:32 &= 0xff
					t1:32 >>= 8
					if a1:32 >=u shir.SH_CMP_COUNT then
						goto .fail
					end
					if t1:32 >=u shir.SH_CMPTYPE_COUNT then
						goto .fail
					end
					a0:32 = IR3_OPC_CMPS_U
					if t1:32 == shir.SH_CMPTYPE_F32 then
						a0:32 = IR3_OPC_CMPS_F
					elseif t1:32 == shir.SH_CMPTYPE_S32 then
						a0:32 = IR3_OPC_CMPS_S
					end
					mem32[stack + frame.tmp_a] = a0:32
					mem32[stack + frame.tmp_b] = a1:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = a4:32
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = mem32[stack + frame.tmp_a]
					a1:32 = mem32[stack + frame.tmp_b]
					a2:32 = dst_v:32
					a2:32 += t0:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a4:32 += t0:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					goto .alu_mark

					// SH_OP_FNMA (67): 1-instruction mad.f32 dst, (neg)src0, src1, src2 (0 scratch GPRs, 0 extra stalls!)
					.ext_fnma:
					t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					if t1:32 >=u shir.VREG_MAX then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a1:32 += t0:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = dst_v:32
					a0:32 += t0:32
					a1:32 = src0_v:32
					a1:32 += t0:32
					a1:32 |= 0x4000             // Cat3 src1 (neg) modifier!
					a2:32 = mem8[op_p + shir.ShaderIrOp.src1]
					a2:32 += t0:32
					a3:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					a3:32 += t0:32
					goto .do_mad

					// SH_OP_FSIN_TURN (68) / SH_OP_FCOS_TURN (69): Cat4 SFU tracked via (ss) scoreboard!
					.do_trig_turn:
					a0 = out_p
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					a0:32 = scr0_g:32
					movi @a1:32, 0x40c90fdb
					invoke enc_mov_imm
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a2:32 = a1:32
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_MUL_F
					a1:32 = 0
					a2:32 = scr0_g:32
					a3:32 = src0_v:32
					a3:32 += t0:32
					a4:32 = scr0_g:32
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)
					a2:32 |= 2 << 16    // extra_lat=2 (6-cycle ALU->Cat4)
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					a0:32 = IR3_CAT4_SIN
					if t0:32 == shir.SH_OP_FCOS_TURN then
						a0:32 = IR3_CAT4_COS
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = dst_v:32
					a1:32 += t0:32
					a2:32 = scr0_g:32
					invoke enc_cat4
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a0 = out_p
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80 | (1 << 8)                // kind = 0 (Cat4 SFU -> ss_pend)
					invoke sb_mark_async
					res = 1
					goto .done

					// SH_OP_FADD_IMM (59) .. SH_OP_FMAAK (66)
					.ext_f32_imm:
					a0 = out_p
					a1:32 = 0
					a2:32 = scr0_g:32
					a2:32 |= 0x80
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					a1:32 = mem32[op_p + shir.ShaderIrOp.imm32]
					if t0:32 == shir.SH_OP_FSUB_IMM then
						a1:32 ~= 0x80000000
					end
					a0:32 = scr0_g:32
					invoke enc_mov_imm
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end
					a0 = out_p
					a1:32 = scr0_g:32
					invoke sb_mark_alu
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					if t0:32 >=u shir.SH_OP_FMAMK then
						t1:32 = mem8[op_p + shir.ShaderIrOp.src1]
						if t1:32 >=u shir.VREG_MAX then
							goto .fail
						end
						t0:32 = mem32[out_p + Ir3Out.v0_base]
						a1:32 = scr0_g:32
						a1:32 |= 0x80
						a1:32 <<= 8
						a3:32 = t1:32
						a3:32 += t0:32
						a3:32 |= 0x80
						a1:32 |= a3:32
						a1:32 <<= 8
						a3:32 = src0_v:32
						a3:32 += t0:32
						a3:32 |= 0x80
						a1:32 |= a3:32
						a2:32 = dst_v:32
						a2:32 += t0:32
						a2:32 |= 0x80
						a0 = out_p
						invoke sb_wait
						if res == 0 then
							goto .fail
						end
						t0:32 = mem8[op_p + shir.ShaderIrOp.op]
						t1:32 = mem32[out_p + Ir3Out.v0_base]
						a0:32 = dst_v:32
						a0:32 += t1:32
						a1:32 = src0_v:32
						a1:32 += t1:32
						a4:32 = mem8[op_p + shir.ShaderIrOp.src1]
						if t0:32 == shir.SH_OP_FMAMK then
							a2:32 = scr0_g:32
							a3:32 = a4:32
							a3:32 += t1:32
						else
							a2:32 = a4:32
							a2:32 += t1:32
							a3:32 = scr0_g:32
						end
						.do_mad:
						invoke enc_mad_f32
						a1 = res
						a0 = out_p
						invoke push_word
						if res == 0 then
							goto .fail
						end
						goto .alu_mark
					end

					// Cat2 f32 imm ops: FADD_IMM, FSUB_IMM, FMUL_IMM, FMIN_IMM, FMAX_IMM, FRSUB_IMM
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 = scr0_g:32
					a1:32 |= 0x80
					a1:32 <<= 8
					a3:32 = src0_v:32
					a3:32 += t0:32
					a3:32 |= 0x80
					a1:32 |= a3:32
					a2:32 = dst_v:32
					a2:32 += t0:32
					a2:32 |= 0x80
					a0 = out_p
					invoke sb_wait
					if res == 0 then
						goto .fail
					end
					t0:32 = mem8[op_p + shir.ShaderIrOp.op]
					t1:32 = mem32[out_p + Ir3Out.v0_base]
					a0:32 = IR3_OPC_ADD_F
					if t0:32 == shir.SH_OP_FRSUB_IMM then
						a1:32 = 0
						a2:32 = dst_v:32
						a2:32 += t1:32
						a3:32 = scr0_g:32
						a4:32 = src0_v:32
						a4:32 += t1:32
						a4:32 |= 0x4000
						goto .c2_emit
					end
					match t0
						when shir.SH_OP_FMUL_IMM then
							a0:32 = IR3_OPC_MUL_F
						when shir.SH_OP_FMIN_IMM then
							a0:32 = IR3_OPC_MIN_F
						when shir.SH_OP_FMAX_IMM then
							a0:32 = IR3_OPC_MAX_F
					end
					a1:32 = 0
					a2:32 = dst_v:32
					a2:32 += t1:32
					a3:32 = src0_v:32
					a3:32 += t1:32
					a4:32 = scr0_g:32
					.c2_emit:
					invoke enc_cat2
					a1 = res
					a0 = out_p
					invoke push_word
					if res == 0 then
						goto .fail
					end

					.alu_mark:
					a0 = out_p
					a1:32 = dst_v:32
					t0:32 = mem32[out_p + Ir3Out.v0_base]
					a1:32 += t0:32
					invoke sb_mark_alu
					res = 1
					goto .done

					.fail:
					res = 0
					.done:
				end
				ret
			end

	end
	end

end
