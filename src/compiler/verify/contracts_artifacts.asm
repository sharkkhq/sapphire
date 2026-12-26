// Post-layout routine artifacts and direct call graph.

struct Artifact
	bytes: u64
	saves: u64
	spills: u64
	calls: u64
	syscalls: u64
	allocations: u64
	seen: u64
	pushes: u64
end
assert Artifact.SIZE == 64
AF_BYTES = Artifact.bytes
AF_SAVES = Artifact.saves
AF_SPILLS = Artifact.spills
AF_CALLS = Artifact.calls
AF_SYSCALLS = Artifact.syscalls
AF_ALLOCS = Artifact.allocations
AF_SEEN = Artifact.seen
AF_PUSHES = Artifact.pushes
AF_SIZE = Artifact.SIZE

contract artifact_for
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract artifact_violated
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg2, abi.t0, abi.t1, flags
	stack_net 0
end

contract measure
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

artifact_for:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, abi.s0, align 16
			let arr @ abi.s0
			arr = a0
			a0 = mem64[a1 + sapphire.CT_MOD]
			a1 = mem64[a1 + sapphire.CT_NAME]
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				r0 = 0
			else
				a0 := r0
				invoke core.resolve_alias_sym
				if r0 <s 0 then
					r0 = 0
				else
					t0 = AF_SIZE
					r0 *= t0
					r0 += arr
				end
			end
		end
		ret
	end

artifact_violated:
	do
		let a0 @ abi.arg0, cd @ abi.arg2, af @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		cd = a0
		r0 = 0
		if af == 0 then
			ret
		end
		t0 = mem64[cd + sapphire.CT_FLAGS]
		t1 = t0
		t1 &= sapphire.CT_FLG_CALLS_NONE
		if t1 ~= 0 then
			t1 = mem64[af + AF_CALLS]
			if t1 ~= 0 then
				r0 = 1
			end
		end
		t1 = t0
		t1 &= sapphire.CT_FLG_SYSCALLS_NONE
		if t1 ~= 0 then
			t1 = mem64[af + AF_SYSCALLS]
			if t1 ~= 0 then
				r0 |= 2
			end
		end
		t1 = t0
		t1 &= sapphire.CT_FLG_ALLOCS_NONE
		if t1 ~= 0 then
			t1 = mem64[af + AF_ALLOCS]
			if t1 ~= 0 then
				r0 |= 4
			end
		end
		t1 = t0
		t1 &= sapphire.CT_FLG_HAS_SPILLS
		if t1 ~= 0 then
			t1 = mem64[af + AF_SPILLS]
			t0 = mem64[cd + sapphire.CT_SPILLS_MAX]
			if t1 >u t0 then
				r0 |= 8
			end
		end
		ret
	end

contract _art_mn
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _art_allocator
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _art_ins
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// The mnemonic is also used to distinguish raw spill stores from frame saves.
_art_mn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke sys.streq
		end
		ret
	end

_art_allocator:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, align 16
			let nm @ abi.s0, row @ abi.s1
			nm = a0
			r0 = 0
			addr.near @row, _art_alloc_tbl
			while row ~= 0 do
				t0 = mem64[row]
				if t0 == 0 then
					r0 = 0
					break
				end
				a0 = nm
				a1 = t0
				addr.near @t0, _art_alloc_tbl
				a1 += t0
				invoke sys.streq
				if r0 ~= 0 then
					break
				end
				row += 8
			end
		end
		ret
	end

// Classify a concrete instruction. a0=Stmt, a1=Artifact, a2=edge slot, a3=artifacts.
// ret0=1 if an edge was written, ret1=callee symbol (or -1 for unknown).
_art_ins:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, af @ abi.s1, edge @ abi.s2, arr @ abi.s3, ins @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64, mn: u64, n: u64, kind: u64), align 16
			st = a0
			af = a1
			edge = a2
			arr = a3
			r0 = 0
			r1 = 0
			ins = mem64[st + sapphire.SN_ARG1]
			if ins == 0 then
				goto .ai_done
			end
			t0 = mem64[st + sapphire.SN_SIZE_B]
			t1 = mem64[af + AF_BYTES]
			t1 += t0
			mem64[af + AF_BYTES] = t1
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0 = mem64[ins + a64_enc.AI_MNEM]
				mem64[stack + frame.mn] = t0
				t0 = mem64[ins + a64_enc.AI_NOPS]
				mem64[stack + frame.n] = t0
				if t0 == 0 then
					goto .ai_sys
				end
				t0 = ins
				t0 += a64_enc.AI_OPS
				mem64[stack + frame.op] = t0
				t0:32 = mem16[t0 + a64_enc.AO_KIND]
				mem64[stack + frame.kind] = t0
			else
				t0 = mem64[ins + x86_enc.XI_MNEM]
				mem64[stack + frame.mn] = t0
				t0:32 = mem8[ins + x86_enc.XI_NOPS]
				mem64[stack + frame.n] = t0
				if t0 == 0 then
					goto .ai_sys
				end
				t0 = ins
				t0 += x86_enc.XI_OPS
				mem64[stack + frame.op] = t0
				t0:32 = mem8[t0 + x86_enc.XO_KIND]
				mem64[stack + frame.kind] = t0
			end
			.ai_sys:
			t0 = mem64[stack + frame.mn]
			if t0 == 0 then
				goto .ai_done
			end
			a0 = t0
			addr.near @a1, _art_syscall
			invoke _art_mn
			if r0 == 0 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, _art_sysenter
				invoke _art_mn
			end
			if r0 == 0 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, _art_svc
				invoke _art_mn
			end
			if r0 ~= 0 then
				goto .ai_sys_yes
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_int
			invoke _art_mn
			if r0 ~= 0 then
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_X86 then
					t0 = mem64[stack + frame.n]
					if t0 == 1 then
						t0 = mem64[stack + frame.kind]
						if t0 == x86_enc.XOP_IMM then
							a0 = st
							t0 = mem64[stack + frame.op]
							a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
							invoke advise.eval_pure_i64
							if r1 ~= 0 then
								if r0 == 128 then
									goto .ai_sys_yes
								end
							end
						end
					end
				end
			end
			goto .ai_calls
			.ai_sys_yes:
			r0 = 0
			t0 = mem64[af + AF_SYSCALLS]
			t0 += 1
			mem64[af + AF_SYSCALLS] = t0
			goto .ai_done

			.ai_calls:
			t0 = 0
			mem64[stack + frame.kind] = t0
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_call
			invoke _art_mn
			if r0 == 0 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, _art_bl
				invoke _art_mn
			end
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.kind] = t0
				goto .ai_call_yes
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_blr
			invoke _art_mn
			if r0 ~= 0 then
				goto .ai_indirect
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_jmp
			invoke _art_mn
			if r0 == 0 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, _art_b
				invoke _art_mn
			end
			if r0 ~= 0 then
				t0 = 2
				mem64[stack + frame.kind] = t0
				goto .ai_call_yes
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_br
			invoke _art_mn
			if r0 ~= 0 then
				goto .ai_indirect
			end
			goto .ai_stack

			.ai_call_yes:
			t0 = mem64[stack + frame.n]
			if t0 ~= 1 then
				goto .ai_indirect
			end
			t0 = mem64[stack + frame.op]
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_IMM then
					goto .ai_indirect
				end
				a1 = mem64[t0 + a64_enc.AO_E]
			else
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .ai_indirect
				end
				a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
			end
			a0 = st
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				t0 = mem64[stack + frame.kind]
				if t0 == 1 then
					goto .ai_indirect
				end
				goto .ai_stack_done
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .ai_indirect
			end
			a0 := r0
			invoke core.sym_ptr
			if r0 == 0 then
				goto .ai_indirect
			end
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 == sapphire.SYM_LOCAL_LABEL then
				goto .ai_local
			elseif t0 == sapphire.SYM_PRIVATE_LABEL then
				goto .ai_local
			end
			t0 = mem64[stack + frame.op]
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				a1 = mem64[t0 + a64_enc.AO_E]
			else
				a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
			end
			a0 = st
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .ai_indirect
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .ai_indirect
			end
			mem64[edge] = r0
			t0 = AF_SIZE
			t0 *= r0
			t0 += arr
			mem64[edge + 8] = t0
			t0 = mem64[af + AF_CALLS]
			t0 += 1
			mem64[af + AF_CALLS] = t0
			t0 = mem64[stack + frame.op]
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				a1 = mem64[t0 + a64_enc.AO_E]
			else
				a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
			end
			a0 = st
			invoke advise.resolve_expr_to_label_sym
			a0 := r0
			invoke core.sym_ptr
			a0 = mem64[r0 + sapphire.SM_NAME]
			invoke _art_allocator
			if r0 ~= 0 then
				t0 = mem64[af + AF_ALLOCS]
				if t0 == 0 then
					t0 = 1
					mem64[af + AF_ALLOCS] = t0
				end
			end
			r0 = 1
			goto .ai_done
			.ai_local:
			t0 = mem64[stack + frame.kind]
			if t0 == 1 then
				t0 = mem64[af + AF_CALLS]
				t0 += 1
				mem64[af + AF_CALLS] = t0
			end
			goto .ai_stack_done
			.ai_indirect:
			r0 = 0
			t0 = mem64[af + AF_CALLS]
			t0 += 1
			mem64[af + AF_CALLS] = t0
			t0 = mem64[af + AF_SYSCALLS]
			if t0 == 0 then
				t0 = 1
				mem64[af + AF_SYSCALLS] = t0
			end
			t0 = mem64[af + AF_ALLOCS]
			if t0 == 0 then
				t0 = 1
				mem64[af + AF_ALLOCS] = t0
			end
			goto .ai_stack_done

			.ai_stack:
			r0 = 0
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_X86 then
				goto .ai_a64_stack
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_push
			invoke _art_mn
			if r0 ~= 0 then
				t0 = mem64[stack + frame.n]
				if t0 ~= 1 then
					goto .ai_stack_done
				end
				t0 = mem64[stack + frame.op]
				t1:32 = mem8[t0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_REG then
					goto .ai_stack_done
				end
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				if t1 ~= x86_enc.XR_GP64 then
					goto .ai_stack_done
				end
				a0 = mem64[state + sapphire.ST_ABI]
				invoke sapphire.abi_profile
				mem64[stack + frame.kind] = r0
				t0 = mem64[stack + frame.op]
				t1:32 = mem8[t0 + x86_enc.XO_RNUM]
				a0 = 1
				a0 <<= t1
				t0 = mem64[stack + frame.kind]
				t0 = mem64[t0 + sapphire.AP_SAVED_GP]
				t0 &= a0
				if t0 ~= 0 then
					t0 = mem64[af + AF_SAVES]
					t0 += 1
					mem64[af + AF_SAVES] = t0
				else
					t0 = mem64[af + AF_PUSHES]
					t0 += 1
					mem64[af + AF_PUSHES] = t0
					t1 = mem64[af + AF_SPILLS]
					if t0 >u t1 then
						mem64[af + AF_SPILLS] = t0
					end
				end
				goto .ai_stack_done
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_pop
			invoke _art_mn
			if r0 ~= 0 then
				t0 = mem64[stack + frame.n]
				if t0 == 1 then
					t0 = mem64[stack + frame.op]
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_REG then
						t1 = smem8[t0 + x86_enc.XO_RCLS]
						if t1 == x86_enc.XR_GP64 then
							t1:32 = mem8[t0 + x86_enc.XO_RNUM]
							mem64[stack + frame.kind] = t1
							a0 = mem64[state + sapphire.ST_ABI]
							invoke sapphire.abi_profile
							t0 = mem64[r0 + sapphire.AP_SAVED_GP]
							t1 = mem64[stack + frame.kind]
							a0 = 1
							a0 <<= t1
							t0 &= a0
							if t0 == 0 then
								t0 = mem64[af + AF_PUSHES]
								if t0 ~= 0 then
									t0 -= 1
									mem64[af + AF_PUSHES] = t0
								end
							end
						end
					end
				end
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_mov
			invoke _art_mn
			if r0 ~= 0 then
				t0:32 = mem16[st + sapphire.SN_SUGAR]
				if t0 == 0 then
					t0 = mem64[stack + frame.n]
					if t0 == 2 then
						t0 = mem64[stack + frame.op]
						t1:32 = mem8[t0 + x86_enc.XO_KIND]
						if t1 == x86_enc.XOP_MEM then
							t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
							if t1 == x86_enc.XR_GP64 then
								t1 = mem64[t0 + x86_enc.XO_BASE_NUM]
								if t1 == 4 then
									t0 = mem64[stack + frame.op]
									t0 += x86_enc.XO_SIZE
									t1:32 = mem8[t0 + x86_enc.XO_KIND]
									if t1 == x86_enc.XOP_REG then
										t1 = smem8[t0 + x86_enc.XO_RCLS]
										if t1 == x86_enc.XR_GP64 then
											t1:32 = mem8[t0 + x86_enc.XO_RNUM]
											mem64[stack + frame.kind] = t1
											a0 = mem64[state + sapphire.ST_ABI]
											invoke sapphire.abi_profile
											t0 = mem64[r0 + sapphire.AP_SAVED_GP]
											t1 = mem64[stack + frame.kind]
											a0 = 1
											a0 <<= t1
											t0 &= a0
											if t0 ~= 0 then
												goto .ai_raw_save
											end
										end
									end
									t0 = mem64[af + AF_SPILLS]
									t0 += 1
									mem64[af + AF_SPILLS] = t0
									goto .ai_raw_done
									.ai_raw_save:
									t0 = mem64[af + AF_SAVES]
									t0 += 1
									mem64[af + AF_SAVES] = t0
									.ai_raw_done:
								end
							end
						end
					end
				end
			end
			goto .ai_stack_done
			.ai_a64_stack:
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_stp
			invoke _art_mn
			if r0 == 0 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, _art_str
				invoke _art_mn
			end
			if r0 == 0 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.n]
			if t0 <u 2 then
				goto .ai_stack_done
			end
			t0 -= 1
			t1 = a64_enc.AO_SIZE
			t0 *= t1
			t1 = mem64[stack + frame.op]
			t0 += t1
			mem64[stack + frame.kind] = t0
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_MEM then
				goto .ai_stack_done
			end
			t1 = mem64[t0 + a64_enc.AO_B]
			if t1 ~= 31 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.op]
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_REG then
				goto .ai_stack_done
			end
			t1:32 = mem16[t0 + a64_enc.AO_A]
			if t1 ~= a64_enc.RCLS_X then
				goto .ai_stack_done
			end
			t1 = mem64[t0 + a64_enc.AO_B]
			if t1 == 30 then
				goto .ai_a64_save
			end
			if t1 >=u 19 then
				if t1 <=u 28 then
					goto .ai_a64_save
				end
			end
			t0:32 = mem16[st + sapphire.SN_SUGAR]
			if t0 == 0 then
				t0 = mem64[af + AF_SPILLS]
				t0 += 1
				mem64[af + AF_SPILLS] = t0
			end
			goto .ai_a64_second
			.ai_a64_save:
			t0 = mem64[af + AF_SAVES]
			t0 += 1
			mem64[af + AF_SAVES] = t0
			.ai_a64_second:
			t0 = mem64[stack + frame.n]
			if t0 == 3 then
				t0 = mem64[stack + frame.op]
				t0 += a64_enc.AO_SIZE
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_REG then
					t1:32 = mem16[t0 + a64_enc.AO_A]
					if t1 == a64_enc.RCLS_X then
						t1 = mem64[t0 + a64_enc.AO_B]
						if t1 == 30 then
							goto .ai_a64_second_save
						end
						if t1 >=u 19 then
							if t1 <=u 28 then
								goto .ai_a64_second_save
							end
						end
						t0:32 = mem16[st + sapphire.SN_SUGAR]
						if t0 == 0 then
							t0 = mem64[af + AF_SPILLS]
							t0 += 1
							mem64[af + AF_SPILLS] = t0
						end
						goto .ai_stack_done
						.ai_a64_second_save:
						t0 = mem64[af + AF_SAVES]
						t0 += 1
						mem64[af + AF_SAVES] = t0
					end
				end
			end
			goto .ai_stack_done
			.ai_stack_done:
			r0 = 0
			.ai_done:
		end
		ret
	end

// Returns Artifact[ST_SYM_LEN]; unknown external edges taint at their call sites.
measure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let arr @ abi.s0, edges @ abi.s1, current @ abi.s2, idx @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(nstmt: u64, used: u64, changed: u64, af: u64), align 16
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			a0 = t0
			a0 <<= 6
			invoke sys.alloc
			arr = r0
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.nstmt] = t0
			a0 = t0
			t1 = 24
			a0 *= t1
			invoke sys.alloc
			edges = r0
			t0 = 0
			mem64[stack + frame.used] = t0
			current = -1
			idx = 0
			.am_scan:
			t0 = mem64[stack + frame.nstmt]
			if idx >=u t0 then
				goto .am_fix
			end
			a0 = idx
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_LABEL then
				a0 = mem64[r0 + sapphire.SN_ARG1]
				if a0 <s 0 then
					goto .am_next
				end
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 == sapphire.SYM_LABEL then
					a0 = idx
					invoke core.stmt_ptr
					a0 = mem64[r0 + sapphire.SN_ARG1]
					invoke core.resolve_alias_sym
					current = r0
				end
				goto .am_next
			end
			if current <s 0 then
				goto .am_next
			end
			if t0 ~= sapphire.STMT_INSN then
				goto .am_next
			end
			t0 = AF_SIZE
			t1 = current
			t1 *= t0
			t1 += arr
			mem64[stack + frame.af] = t1
			t0 = 1
			mem64[t1 + AF_SEEN] = t0
			a0 = idx
			invoke core.stmt_ptr
			a0 := r0
			a1 = mem64[stack + frame.af]
			t0 = mem64[stack + frame.used]
			t1 = 24
			t0 *= t1
			a2 = edges
			a2 += t0
			mem64[a2 + 16] = a1
			a3 = arr
			invoke _art_ins
			if r0 ~= 0 then
				t0 = mem64[stack + frame.used]
				t0 += 1
				mem64[stack + frame.used] = t0
			end
			.am_next:
			idx += 1
			goto .am_scan

			.am_fix:
			t0 = 0
			mem64[stack + frame.changed] = t0
			idx = 0
			.am_edges:
			t0 = mem64[stack + frame.used]
			if idx >=u t0 then
				goto .am_fix_done
			end
			t0 = idx
			t1 = 24
			t0 *= t1
			t0 += edges
			a0 = mem64[t0 + 8]
			a1 = mem64[t0 + 16]
			t1 = mem64[t0]
			if t1 <s 0 then
				goto .am_edge_next
			end
			t1 = mem64[a0 + AF_SEEN]
			if t1 == 0 then
				// External symbols without a body are unknown, even when a contract is present.
				t0 = mem64[a1 + AF_SYSCALLS]
				if t0 == 0 then
					t0 = 1
					mem64[a1 + AF_SYSCALLS] = t0
				end
				t0 = mem64[a1 + AF_ALLOCS]
				if t0 == 0 then
					t0 = 1
					mem64[a1 + AF_ALLOCS] = t0
				end
				goto .am_edge_next
			end
			t0 = mem64[a0 + AF_SYSCALLS]
			t1 = mem64[a1 + AF_SYSCALLS]
			if t0 >u t1 then
				mem64[a1 + AF_SYSCALLS] = t0
				t0 = 1
				mem64[stack + frame.changed] = t0
			end
			t0 = mem64[a0 + AF_ALLOCS]
			t1 = mem64[a1 + AF_ALLOCS]
			if t0 >u t1 then
				mem64[a1 + AF_ALLOCS] = t0
				t0 = 1
				mem64[stack + frame.changed] = t0
			end
			t0 = mem64[a0 + AF_CALLS]
			t1 = mem64[a1 + AF_CALLS]
			if t0 >u t1 then
				mem64[a1 + AF_CALLS] = t0
				t0 = 1
				mem64[stack + frame.changed] = t0
			end
			.am_edge_next:
			idx += 1
			goto .am_edges
			.am_fix_done:
			t0 = mem64[stack + frame.changed]
			if t0 ~= 0 then
				goto .am_fix
			end
			r0 = arr
		end
		ret
	end

align 8
_art_alloc_tbl:
	qword _art_alloc - _art_alloc_tbl, _art_malloc - _art_alloc_tbl, _art_calloc - _art_alloc_tbl, _art_realloc - _art_alloc_tbl
	qword _art_mmap - _art_alloc_tbl, _art_mremap - _art_alloc_tbl, _art_sbrk - _art_alloc_tbl, _art_brk - _art_alloc_tbl
	qword _art_vm_map - _art_alloc_tbl, _art_vm_alloc - _art_alloc_tbl, 0
_art_alloc: byte "alloc", 0
_art_malloc: byte "malloc", 0
_art_calloc: byte "calloc", 0
_art_realloc: byte "realloc", 0
_art_mmap: byte "mmap", 0
_art_mremap: byte "mremap", 0
_art_sbrk: byte "sbrk", 0
_art_brk: byte "brk", 0
_art_vm_map: byte "vm_map", 0
_art_vm_alloc: byte "vm_alloc", 0
_art_syscall: byte "syscall", 0
_art_sysenter: byte "sysenter", 0
_art_svc: byte "svc", 0
_art_int: byte "int", 0
_art_call: byte "call", 0
_art_bl: byte "bl", 0
_art_blr: byte "blr", 0
_art_jmp: byte "jmp", 0
_art_b: byte "b", 0
_art_br: byte "br", 0
_art_push: byte "push", 0
_art_pop: byte "pop", 0
_art_mov: byte "mov", 0
_art_stp: byte "stp", 0
_art_str: byte "str", 0
