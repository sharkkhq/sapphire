// x86-64 low-register renaming

contract _x64_insn_chk_lowreg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _x64_insn_rename_reg
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract opt_x64_lowreg_pass
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _x64_insn_chk_lowreg(arg0=X86Insn*, arg1=src_r[10|11]) -> ret0=flags (bit0=safe, bit1=saves_rex, bit2=uses_gp8)
_x64_insn_chk_lowreg:
	do
		let ins @ abi.arg0, src_r @ abi.arg1
		let nops @ abi.arg2, op @ abi.arg3, flg @ abi.arg4, tmp @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		// flg bits: bit0=touches_src, bit1=has_64, bit2=has_other_hi, bit3=uses_gp8
		flg = 0
		nops:32 = mem8[ins + x86_enc.XI_NOPS]
		op = ins
		op += x86_enc.XI_OPS
		while nops >s 0 do
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t1 = smem8[op + x86_enc.XO_RCLS]
				if t1 == x86_enc.XR_GP8H then
					r0 = 0
					ret
				end
				tmp:32 = mem8[op + x86_enc.XO_RNUM]
				if t1 == x86_enc.XR_GP64 then
					flg |= 2
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 == x86_enc.XR_GP32 then
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 == x86_enc.XR_GP16 then
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 == x86_enc.XR_GP8 then
					if tmp == src_r then
						flg |= 1                // touches_src
						flg |= 8                // uses_gp8
					elseif tmp >=u 8 then
						flg |= 4
					elseif tmp >=u 4 then
						flg |= 4                // spl/bpl/sil/dil require REX anyway
					end
				else
					// Non-GP reg (XMM/YMM/ZMM/etc.)
					if tmp >=u 8 then
						flg |= 4
					end
				end
			elseif t0 == x86_enc.XOP_MEM then
				t1 = mem64[op + x86_enc.XO_BASE_CLS]
				if t1 ~= 0 then
					if t1 ~= x86_enc.XR_RIP then
						tmp = mem64[op + x86_enc.XO_BASE_NUM]
						if tmp == src_r then
							flg |= 1
						elseif tmp >=u 8 then
							flg |= 4
						end
					end
				end
				t1:32 = mem8[op + x86_enc.XO_IDX_CLS]
				if t1 == x86_enc.XR_GP64 then
					goto .chk_idx_gp
				elseif t1 == x86_enc.XR_GP32 then
					.chk_idx_gp:
					tmp:32 = mem8[op + x86_enc.XO_IDX_NUM]
					if tmp == src_r then
						flg |= 1
					elseif tmp >=u 8 then
						flg |= 4
					end
				elseif t1 ~= 0 then
					// VSIB vector index (xmm/ymm/zmm): never treat as GP, mark hi if >= 8
					tmp:32 = mem8[op + x86_enc.XO_IDX_NUM]
					if tmp >=u 8 then
						flg |= 4
					end
				end
			end
			op += x86_enc.XO_SIZE
			nops -= 1
		end
		r0 = 1                                  // safe
		t0 = flg
		t0 &= 7                                 // touches_src(1) & !has_64(2) & !has_other_hi(4)
		if t0 == 1 then
			r0 |= 2                             // saves_rex
		end
		t0 = flg
		t0 &= 8
		if t0 ~= 0 then
			r0 |= 4                             // uses_gp8
		end
		ret
	end

align 4
// _x64_insn_rename_reg(arg0=X86Insn*, arg1=src_r, arg2=dst_r)
_x64_insn_rename_reg:
	do
		let ins @ abi.arg0, src_r @ abi.arg1, dst_r @ abi.arg2
		let nops @ abi.arg3, op @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		nops:32 = mem8[ins + x86_enc.XI_NOPS]
		op = ins
		op += x86_enc.XI_OPS
		while nops >s 0 do
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t1 = smem8[op + x86_enc.XO_RCLS]
				if t1 >=u x86_enc.XR_GP8 then
					if t1 <=u x86_enc.XR_GP64 then
						if t1 ~= x86_enc.XR_GP8H then
							t0:32 = mem8[op + x86_enc.XO_RNUM]
							if t0 == src_r then
								mem8[op + x86_enc.XO_RNUM] = dst_r:32
							end
						end
					end
				end
			elseif t0 == x86_enc.XOP_MEM then
				t1 = mem64[op + x86_enc.XO_BASE_CLS]
				if t1 ~= 0 then
					if t1 ~= x86_enc.XR_RIP then
						t0 = mem64[op + x86_enc.XO_BASE_NUM]
						if t0 == src_r then
							mem64[op + x86_enc.XO_BASE_NUM] = dst_r
						end
					end
				end
				t1:32 = mem8[op + x86_enc.XO_IDX_CLS]
				if t1 == x86_enc.XR_GP64 then
					goto .rn_idx_gp
				elseif t1 == x86_enc.XR_GP32 then
					.rn_idx_gp:
					t0:32 = mem8[op + x86_enc.XO_IDX_NUM]
					if t0 == src_r then
						mem8[op + x86_enc.XO_IDX_NUM] = dst_r:32
					end
				end
			end
			op += x86_enc.XO_SIZE
			nops -= 1
		end
		ret
	end

align 4
// opt_x64_lowreg_pass(arg0=AdviseCtx*) -> ret0=changes
// Contract-preserving intra-block renaming of short-lived r10/r11 -> low volatile regs (eax/ecx/edx[/esi/edi])
// whenever >= 1 instruction strictly drops a pure r8..r15 REX prefix (0x41..0x47).
opt_x64_lowreg_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cfg @ abi.s1, slen @ abi.s2, idx @ abi.s3, k @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(abi_vol: u64, allow_arr: u64, seen_arr: u64, qbuf: u64, qh: u64, qt: u64, ct_allow: u64, chg: u64, src_r: u64, src_bit: u64, cand_r: u64, cand_bit: u64, used_m: u64, win_allow: u64, win_flg: u64, bb_end: u64, bb_wr: u64), align 16
			ctx = a0
			cfg = mem64[ctx + advise.AC_CFG]
			slen = mem64[state + sapphire.ST_STMT_LEN]
			t0 = 0
			mem64[stack + frame.chg] = t0
			if slen <=s 0 then
				goto .done
			end

			// Only the low eight encodings are candidates for this pass.
			a0 = mem64[state + sapphire.ST_ABI]
			if a0 == 0 then
				t1 = 7
			else
				invoke sapphire.abi_profile
				t1 = mem64[r0 + sapphire.AP_VOLATILE_GP]
				t1 &= 255
			end
			mem64[stack + frame.abi_vol] = t1

			// Allocate allow_arr[slen] (init 0xFF), seen_arr[slen] (init 0), qbuf[slen]
			a0 = slen
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.allow_arr] = r0
			idx = 0
			t1 = 0xFF
			while idx <s slen do
				mem8[r0 + idx] = t1:32
				idx += 1
			end
			a0 = slen
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.seen_arr] = r0
			a0 = slen
			a0 += 1
			a0 <<= 2
			invoke sys.alloc
			mem64[stack + frame.qbuf] = r0

			// Phase 1: Intersect (CT_CLOB_MASK | CT_OUT_MASK) & abi_vol across every reaching contract via forward BFS
			idx = 0
			.ct_lp:
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if idx >=s t0 then
				goto .ct_done
			end
			t0 = idx
			t1 = sapphire.CT_SIZE
			t0 *= t1
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			t1 = mem64[t0 + sapphire.CT_CLOB_MASK]
			a2 = mem64[t0 + sapphire.CT_OUT_MASK]
			t1 |= a2
			a2 = mem64[stack + frame.abi_vol]
			t1 &= a2
			mem64[stack + frame.ct_allow] = t1
			a1 = mem64[t0 + sapphire.CT_NAME]
			a0 = mem64[t0 + sapphire.CT_MOD]
			invoke core.find_ordinary_sym
			if r0 >=s 0 then
				t0 = mem64[ctx + advise.AC_SYM2STMT]
				t0 = mem64[t0 + r0 * 8]
				if t0 >=s 0 then
					if t0 <s slen then
						a0 = mem64[stack + frame.allow_arr]
						a1 = mem64[stack + frame.seen_arr]
						t1:32 = mem8[a0 + t0]
						a2 = mem64[stack + frame.ct_allow]
						a3 = t1
						a3 &= a2
						a2:32 = mem8[a1 + t0]
						if a2:32 == 0 then
							goto .ct_seed
						end
						if a3 ~= t1 then
							.ct_seed:
							mem8[a0 + t0] = a3:32
							t1 = 1
							mem8[a1 + t0] = t1:32
							a2 = mem64[stack + frame.qbuf]
							mem32[a2] = t0:32
							t0 = 0
							mem64[stack + frame.qh] = t0
							t0 = 1
							mem64[stack + frame.qt] = t0
							.bfs_lp:
							t0 = mem64[stack + frame.qh]
							t1 = mem64[stack + frame.qt]
							if t0 >=s t1 then
								goto .ct_nx
							end
							a2 = mem64[stack + frame.qbuf]
							k:32 = mem32[a2 + t0 * 4]
							t0 += 1
							mem64[stack + frame.qh] = t0
							a0 = k
							t0 = advise.CF_SIZE
							a0 *= t0
							a0 += cfg
							// Enqueue SUCC0 and SUCC1
							t0 = mem64[a0 + advise.CF_SUCC0]
							if t0 >=s 0 then
								if t0 <s slen then
									a1 = mem64[stack + frame.allow_arr]
									a2 = mem64[stack + frame.seen_arr]
									t1:32 = mem8[a1 + t0]
									a3 = mem64[stack + frame.ct_allow]
									a3 &= t1
									r0:32 = mem8[a2 + t0]
									if r0:32 == 0 then
										goto .enq0
									end
									if a3 ~= t1 then
										.enq0:
										mem8[a1 + t0] = a3:32
										t1 = 1
										mem8[a2 + t0] = t1:32
										a1 = mem64[stack + frame.qbuf]
										a2 = mem64[stack + frame.qt]
										mem32[a1 + a2 * 4] = t0:32
										a2 += 1
										mem64[stack + frame.qt] = a2
									end
								end
							end
							a0 = k
							t0 = advise.CF_SIZE
							a0 *= t0
							a0 += cfg
							t0 = mem64[a0 + advise.CF_SUCC1]
							if t0 >=s 0 then
								if t0 <s slen then
									a1 = mem64[stack + frame.allow_arr]
									a2 = mem64[stack + frame.seen_arr]
									t1:32 = mem8[a1 + t0]
									a3 = mem64[stack + frame.ct_allow]
									a3 &= t1
									r0:32 = mem8[a2 + t0]
									if r0:32 == 0 then
										goto .enq1
									end
									if a3 ~= t1 then
										.enq1:
										mem8[a1 + t0] = a3:32
										t1 = 1
										mem8[a2 + t0] = t1:32
										a1 = mem64[stack + frame.qbuf]
										a2 = mem64[stack + frame.qt]
										mem32[a1 + a2 * 4] = t0:32
										a2 += 1
										mem64[stack + frame.qt] = a2
									end
								end
							end
							// Also follow fallthrough across CFM_CALL and non-RET escapes (build_cfg sets SUCC0=-1 on calls)
							a0 = k
							t0 = advise.CF_SIZE
							a0 *= t0
							a0 += cfg
							t1 = mem64[a0 + advise.CF_META]
							t0 = t1
							t0 &= advise.CFM_CALL
							if t0 ~= 0 then
								goto .enq_fall
							end
							t0 = t1
							t0 &= advise.CFM_ESCAPES
							if t0 ~= 0 then
								t0 = t1
								t0 &= advise.CFM_RET
								if t0 == 0 then
									.enq_fall:
									t0 = k
									t0 += 1
									if t0 <s slen then
										a1 = mem64[stack + frame.allow_arr]
										a2 = mem64[stack + frame.seen_arr]
										t1:32 = mem8[a1 + t0]
										a3 = mem64[stack + frame.ct_allow]
										a3 &= t1
										r0:32 = mem8[a2 + t0]
										if r0:32 == 0 then
											goto .enq2
										end
										if a3 ~= t1 then
											.enq2:
											mem8[a1 + t0] = a3:32
											t1 = 1
											mem8[a2 + t0] = t1:32
											a1 = mem64[stack + frame.qbuf]
											a2 = mem64[stack + frame.qt]
											mem32[a1 + a2 * 4] = t0:32
											a2 += 1
											mem64[stack + frame.qt] = a2
										end
									end
								end
							end
							goto .bfs_lp
						end
					end
				end
			end
			.ct_nx:
			idx += 1
			goto .ct_lp
			.ct_done:

			// Phase 2: Disallow renaming in uncontracted statements (seen_arr == 0) so we NEVER invent clobbers
			a2 = mem64[stack + frame.seen_arr]
			a3 = mem64[stack + frame.allow_arr]
			idx = 0
			t0 = 0
			while idx <s slen do
				t1:32 = mem8[a2 + idx]
				if t1:32 == 0 then
					mem8[a3 + idx] = t0:32
				end
				idx += 1
			end

			// Phase 3: Scan for intra-block r10/r11 def->last-use windows where renaming to a dead low reg drops >= 1 REX byte
			idx = 0
			.scan_lp:
			if idx >=s slen then
				goto .done
			end
			a0 = idx
			invoke core.stmt_ptr
			a0 := r0
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .scan_nx
			end
			a0 = idx
			t0 = advise.CF_SIZE
			a0 *= t0
			a0 += cfg
			t0 = mem64[a0 + advise.CF_META]
			t0 &= advise.CFM_ESCAPES | advise.CFM_UNCOND | advise.CFM_COND | advise.CFM_CALL | advise.CFM_RET
			if t0 ~= 0 then
				goto .scan_nx
			end
			t0 = mem64[a0 + advise.CF_WREGS]
			t1 = mem64[a0 + advise.CF_RREGS]
			// Check pure def of r10 (0x400), r11 (0x800), r8 (0x100), or r9 (0x200) without reading it
			t1 = ~t1
			a1 = t0
			a1 &= t1
			t0 = a1
			t0 &= 0x400
			if t0 ~= 0 then
				t0 = 10
				t1 = 0x400
			else
				t0 = a1
				t0 &= 0x800
				if t0 ~= 0 then
					t0 = 11
					t1 = 0x800
				else
					t0 = a1
					t0 &= 0x100
					if t0 ~= 0 then
						t0 = 8
						t1 = 0x100
					else
						t0 = a1
						t0 &= 0x200
						if t0 == 0 then
							goto .scan_nx
						end
						t0 = 9
						t1 = 0x200
					end
				end
			end
			mem64[stack + frame.src_r] = t0
			mem64[stack + frame.src_bit] = t1

			// Scan window [idx .. k] until src_r dies in live_out(k)
			t0 = 0
			mem64[stack + frame.used_m] = t0
			mem64[stack + frame.win_flg] = t0
			t0 = 0xFF
			mem64[stack + frame.win_allow] = t0
			k = idx
			.win_lp:
			if k >=s slen then
				goto .scan_nx
			end
			t0 = k
			t0 -= idx
			if t0 >s 32 then
				goto .scan_nx
			end
			if k >s idx then
				a0 = k
				t0 = advise.CF_SIZE
				a0 *= t0
				a0 += cfg
				t0 = mem64[a0 + advise.CF_INBR]
				if t0 ~= 0 then
					goto .scan_nx
				end
			end
			a0 = k
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_ANCHOR then
				k += 1
				goto .win_lp
			end
			a0 := r0
			invoke core_opt.is_opt_sugar
			if r0 == 0 then
				goto .scan_nx
			end
			a0 = k
			t0 = advise.CF_SIZE
			a0 *= t0
			a0 += cfg
			t0 = mem64[a0 + advise.CF_META]
			t0 &= advise.CFM_ESCAPES | advise.CFM_UNCOND | advise.CFM_COND | advise.CFM_CALL | advise.CFM_RET
			if t0 ~= 0 then
				goto .scan_nx
			end
			// Intersect allowed mask at k
			a1 = mem64[stack + frame.allow_arr]
			t0:32 = mem8[a1 + k]
			t1 = mem64[stack + frame.win_allow]
			t1 &= t0
			mem64[stack + frame.win_allow] = t1
			if t1 == 0 then
				goto .scan_nx
			end
			// Accumulate read|write regs in window (including implicit uses like rcx/rax/rdx)
			t0 = mem64[a0 + advise.CF_RREGS]
			t1 = mem64[a0 + advise.CF_WREGS]
			t0 |= t1
			t1 = mem64[stack + frame.used_m]
			t1 |= t0
			mem64[stack + frame.used_m] = t1

			// Inspect X86Insn for safety, REX savings, and GP8 usage
			a0 = k
			invoke core.stmt_ptr
			a0 = mem64[r0 + sapphire.SN_ARG1]
			if a0 == 0 then
				goto .scan_nx
			end
			t0:32 = mem8[a0 + x86_enc.XI_LOCK]
			t1:32 = mem8[a0 + x86_enc.XI_REP]
			t0 |= t1
			if t0 ~= 0 then
				goto .scan_nx
			end
			a1 = mem64[stack + frame.src_r]
			invoke _x64_insn_chk_lowreg
			if r0 == 0 then
				goto .scan_nx
			end
			// Never start a window at a partial 8-bit write (belt-and-suspenders guard)
			if k == idx then
				t0 = r0
				t0 &= 4
				if t0 ~= 0 then
					goto .scan_nx
				end
			end
			t0 = mem64[stack + frame.win_flg]
			t0 |= r0
			mem64[stack + frame.win_flg] = t0

			// Check if src_r is dead after k
			a0 = k
			t0 = advise.CF_SIZE
			a0 *= t0
			a0 += cfg
			t0 = mem64[a0 + advise.CF_LIVE_R]
			t0 >>= 32
			t1 = mem64[stack + frame.src_bit]
			t0 &= t1
			if t0 ~= 0 then
				k += 1
				goto .win_lp
			end

			// End of live range [idx .. k]: require >= 1 REX-saving instruction
			t0 = mem64[stack + frame.win_flg]
			t1 = t0
			t1 &= 2
			if t1 == 0 then
				goto .scan_nx
			end
			// Compute available candidate low regs: win_allow & ~live_in(idx) & ~used_m & ~live_out(k)
			a0 = idx
			t1 = advise.CF_SIZE
			a0 *= t1
			a0 += cfg
			a1 = mem64[a0 + advise.CF_LIVE_R]
			a1 &= 0xFFFF                        // live_in(idx)
			a0 = k
			a0 *= t1
			a0 += cfg
			a2 = mem64[a0 + advise.CF_LIVE_R]
			a2 >>= 32                           // live_out(k)
			a1 |= a2
			a2 = mem64[stack + frame.used_m]
			a1 |= a2
			a1 = ~a1
			a3 = mem64[stack + frame.win_allow]
			a3 &= a1
			// If any instruction uses src_r as GP8, disallow rsi(6)/rdi(7) (sil/dil still need REX!)
			t0 &= 4
			if t0 ~= 0 then
				a3 &= 0x07
			end
			if a3 == 0 then
				goto .scan_nx
			end
			// Pick first available candidate in priority order: rax(0), rcx(1), rdx(2), rsi(6), rdi(7)
			t0 = a3
			t0 &= 1
			if t0 ~= 0 then
				t0 = 0
				t1 = 1
			else
				t0 = a3
				t0 &= 2
				if t0 ~= 0 then
					t0 = 1
					t1 = 2
				else
					t0 = a3
					t0 &= 4
					if t0 ~= 0 then
						t0 = 2
						t1 = 4
					else
						t0 = a3
						t0 &= 64
						if t0 ~= 0 then
							t0 = 6
							t1 = 64
						else
							t0 = 7
							t1 = 128
						end
					end
				end
			end
			mem64[stack + frame.cand_r] = t0
			mem64[stack + frame.cand_bit] = t1

			// Rewrite every instruction in [idx .. k] and update CFG reg masks so overlapping r10/r11 windows stay exact!
			mem64[stack + frame.bb_end] = idx
			.rw_lp:
			a3 = mem64[stack + frame.bb_end]
			if a3 >s k then
				goto .rw_done
			end
			a0 = a3
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_INSN then
				a0 = mem64[r0 + sapphire.SN_ARG1]
				a1 = mem64[stack + frame.src_r]
				a2 = mem64[stack + frame.cand_r]
				invoke _x64_insn_rename_reg
				// Update CF_RREGS, CF_WREGS, CF_LIVE_R for statement bb_end
				a0 = mem64[stack + frame.bb_end]
				t0 = advise.CF_SIZE
				a0 *= t0
				a0 += cfg
				a1 = mem64[stack + frame.src_bit]
				a2 = mem64[stack + frame.cand_bit]
				t0 = mem64[a0 + advise.CF_RREGS]
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
					mem64[a0 + advise.CF_RREGS] = t0
				end
				t0 = mem64[a0 + advise.CF_WREGS]
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
					mem64[a0 + advise.CF_WREGS] = t0
				end
				// Update lo32 (live_in) and hi32 (live_out) of CF_LIVE_R
				t0 = mem64[a0 + advise.CF_LIVE_R]
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
				end
				a1 <<= 32
				a2 <<= 32
				t1 = t0
				t1 &= a1
				if t1 ~= 0 then
					t0 ^= a1
					t0 |= a2
				end
				mem64[a0 + advise.CF_LIVE_R] = t0
			end
			t0 = mem64[stack + frame.bb_end]
			t0 += 1
			mem64[stack + frame.bb_end] = t0
			goto .rw_lp
			.rw_done:
			t0 = mem64[stack + frame.chg]
			t0 += 1
			mem64[stack + frame.chg] = t0

			.scan_nx:
			idx += 1
			goto .scan_lp

			.done:
			r0 = mem64[stack + frame.chg]
		end
		ret
	end
