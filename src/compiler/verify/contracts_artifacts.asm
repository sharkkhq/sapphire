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
	first_spill_off: u64
	first_spill_mnem: u64
	plan_ptr: u64
	plan_mismatch: u64
end
assert Artifact.SIZE == 96
AF_BYTES = Artifact.bytes
AF_SAVES = Artifact.saves
AF_SPILLS = Artifact.spills
AF_CALLS = Artifact.calls
AF_SYSCALLS = Artifact.syscalls
AF_ALLOCS = Artifact.allocations
AF_SEEN = Artifact.seen
AF_PUSHES = Artifact.pushes
AF_FIRST_SPILL_OFF = Artifact.first_spill_off
AF_FIRST_SPILL_MNEM = Artifact.first_spill_mnem
AF_PLAN_PTR = Artifact.plan_ptr
AF_PLAN_MISMATCH = Artifact.plan_mismatch
AF_SIZE = Artifact.SIZE

contract spill_reason_name
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _art_note_spill
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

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
	stack_max 832
	stack_net 0
end

spill_reason_name:
	do
		let rsn @ abi.arg0, r0 @ abi.ret0
		match rsn
			when 1 then
				addr.near @r0, _art_sr_frame_locals
			when 2 then
				addr.near @r0, _art_sr_callee_saves
			when 3 then
				addr.near @r0, _art_sr_live_pressure
			when 4 then
				addr.near @r0, _art_sr_addr_taken
			when 5 then
				addr.near @r0, _art_sr_exact_barrier
			when 6 then
				addr.near @r0, _art_sr_fixed_reg
			when 7 then
				addr.near @r0, _art_sr_call_clobber
			when 8 then
				addr.near @r0, _art_sr_abi_stack_arg
			else
				addr.near @r0, _art_sr_none
		end
		ret
	end

// _art_note_spill(arg0=Artifact*, arg1=Stmt*, arg2=mnem_cstr, arg3=entry_stmt_idx)
_art_note_spill:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let af @ abi.s0, st @ abi.s1
		t0 = mem64[a0 + AF_FIRST_SPILL_MNEM]
		if t0 ~= 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			af = a0
			st = a1
			mem64[af + AF_FIRST_SPILL_MNEM] = a2
			t0 = mem64[st + sapphire.SN_OFFSET]
			if a3 >=s 0 then
				a0 = a3
				invoke core.stmt_ptr
				t1 = mem64[r0 + sapphire.SN_OFFSET]
				t0 = mem64[st + sapphire.SN_OFFSET]
				if t0 >=u t1 then
					t0 -= t1
				end
			end
			mem64[af + AF_FIRST_SPILL_OFF] = t0
		end
		ret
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
	outputs abi.ret0, abi.ret1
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

contract _art_control
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _art_xstore
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _art_astore
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_net 0
end

// 0=other, 1=call, 2=unconditional branch, 3=conditional branch, 4=return.
// r1 is the immediate target expression, or zero for an indirect transfer.
_art_control:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, locals(target: u64), align 16
			let ins @ abi.s0, mn @ abi.s1
			ins = a0
			r0 = 0
			r1 = 0
			mem64[stack + frame.target] = r1
			if ins == 0 then
				goto .ac_done
			end
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				mn = mem64[ins + a64_enc.AI_MNEM]
			else
				mn = mem64[ins + x86_enc.XI_MNEM]
			end
			if mn == 0 then
				goto .ac_done
			end
			a0 = mn
			addr.near @a1, _art_ret
			invoke _art_mn
			if r0 ~= 0 then
				r0 = 4
				goto .ac_done
			end
			a0 = mn
			addr.near @a1, _art_call
			invoke _art_mn
			if r0 == 0 then
				a0 = mn
				addr.near @a1, _art_bl
				invoke _art_mn
			end
			if r0 ~= 0 then
				r0 = 1
				goto .ac_target
			end
			a0 = mn
			addr.near @a1, _art_jmp
			invoke _art_mn
			if r0 == 0 then
				a0 = mn
				addr.near @a1, _art_b
				invoke _art_mn
			end
			if r0 ~= 0 then
				r0 = 2
				goto .ac_target
			end
			a0 = mn
			addr.near @a1, _art_blr
			invoke _art_mn
			if r0 ~= 0 then
				r0 = 1
				r1 = 0
				goto .ac_done
			end
			a0 = mn
			addr.near @a1, _art_br
			invoke _art_mn
			if r0 ~= 0 then
				r0 = 2
				r1 = 0
				goto .ac_done
			end
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0:32 = mem8[mn]
				t1:32 = mem8[mn + 1]
				if t0 == 'b' then
					if t1 == '.' then
						r0 = 3
						goto .ac_target
					end
				end
				a0 = mn
				addr.near @a1, _art_cb_tbl
				invoke advise.str_in_tbl
				if r0 ~= 0 then
					r0 = 3
					goto .ac_target
				end
			else
				t0:32 = mem8[mn]
				if t0 == 'j' then
					r0 = 3
					goto .ac_target
				end
			end
			goto .ac_done
			.ac_target:
			r1 = 0
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0 = mem64[ins + a64_enc.AI_NOPS]
				if t0 == 0 then
					goto .ac_done
				end
				t0 -= 1
				t1 = a64_enc.AO_SIZE
				t0 *= t1
				t0 += ins
				t0 += a64_enc.AI_OPS
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_IMM then
					r1 = mem64[t0 + a64_enc.AO_E]
					mem64[stack + frame.target] = r1
				end
			else
				t0:32 = mem8[ins + x86_enc.XI_NOPS]
				if t0 == 1 then
					t0 = ins
					t0 += x86_enc.XI_OPS
					t1:32 = mem8[t0 + x86_enc.XO_KIND]
					if t1 == x86_enc.XOP_IMM then
						r1 = mem64[t0 + x86_enc.XO_BASE_CLS]
						mem64[stack + frame.target] = r1
					end
				end
			end
			.ac_done:
			r1 = mem64[stack + frame.target]
		end
		ret
	end

_art_xstore:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a1, _art_xread_tbl
			invoke advise.str_in_tbl
			if r0 == 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

_art_astore:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0:32 = mem8[a0]
		t1:32 = mem8[a0 + 1]
		r0 = 0
		if t0 == 's' then
			if t1 == 't' then
				r0 = 1
			end
		end
		ret
	end

// Classify a concrete instruction. a0=Stmt, a1=Artifact, a2=owner, a3=sym2stmt.
// ret0=control kind, ret1=external callee symbol (or -1).
_art_ins:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, af @ abi.s1, owner @ abi.s2, sym2stmt @ abi.s3, ins @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64, mn: u64, n: u64, kind: u64, control: u64, target: u64, edge: u64), align 16
			st = a0
			af = a1
			owner = a2
			sym2stmt = a3
			r0 = 0
			r1 = -1
			mem64[stack + frame.edge] = r1
			mem64[stack + frame.control] = r0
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
			t0 = mem64[af + AF_ALLOCS]
			if t0 == 0 then
				t0 = 1
				mem64[af + AF_ALLOCS] = t0
			end
			goto .ai_done

			.ai_calls:
			a0 = ins
			invoke _art_control
			mem64[stack + frame.control] = r0
			mem64[stack + frame.target] = r1
			if r0 == 0 then
				goto .ai_stack
			end
			if r0 == 4 then
				goto .ai_done
			end
			if r1 == 0 then
				goto .ai_indirect
			end
			a0 = st
			a1 := r1
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .ai_indirect
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .ai_indirect
			end
			mem64[stack + frame.kind] = r0
			a0 := r0
			invoke core.sym_ptr
			if r0 == 0 then
				goto .ai_indirect
			end
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 == sapphire.SYM_LOCAL_LABEL then
				t0 = mem64[r0 + sapphire.SM_PARENT]
				if t0 == owner then
					goto .ai_local
				end
			elseif t0 == sapphire.SYM_PRIVATE_LABEL then
				t0 = mem64[stack + frame.kind]
				t0 = mem64[sym2stmt + t0 * 8]
				if t0 >=s 0 then
					a0 = t0
					invoke core.stmt_ptr
					t0 = mem64[r0 + sapphire.SN_SCOPE]
					if t0 == owner then
						goto .ai_local
					end
				end
			end
			t0 = mem64[af + AF_CALLS]
			t0 += 1
			mem64[af + AF_CALLS] = t0
			t0 = mem64[stack + frame.kind]
			a0 = t0
			invoke core.sym_ptr
			a0 = mem64[r0 + sapphire.SM_NAME]
			if a0 ~= 0 then
				invoke _art_allocator
				if r0 ~= 0 then
					t0 = mem64[af + AF_ALLOCS]
					if t0 == 0 then
						t0 = 1
						mem64[af + AF_ALLOCS] = t0
					end
				end
			end
			r1 = mem64[stack + frame.kind]
			mem64[stack + frame.edge] = r1
			goto .ai_done
			.ai_local:
			t0 = mem64[stack + frame.control]
			if t0 == 1 then
				t0 = mem64[af + AF_CALLS]
				t0 += 1
				mem64[af + AF_CALLS] = t0
			end
			goto .ai_stack_done
			.ai_indirect:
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
					a0 = af
					a1 = st
					a2 = mem64[stack + frame.mn]
					a3 = mem64[sym2stmt + owner * 8]
					invoke _art_note_spill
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
			invoke _art_xstore
			if r0 == 0 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.n]
			if t0 == 0 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.op]
			t1:32 = mem8[t0 + x86_enc.XO_KIND]
			if t1 ~= x86_enc.XOP_MEM then
				goto .ai_xother
			end
			t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
			if t1 ~= x86_enc.XR_GP64 then
				goto .ai_stack_done
			end
			t1 = mem64[t0 + x86_enc.XO_BASE_NUM]
			if t1 ~= 4 then
				if t1 ~= 5 then
					goto .ai_stack_done
				end
			end
			t0 = mem64[stack + frame.n]
			if t0 <u 2 then
				goto .ai_xspill
			end
			t0 = mem64[stack + frame.op]
			t0 += x86_enc.XO_SIZE
			t1:32 = mem8[t0 + x86_enc.XO_KIND]
			if t1 == x86_enc.XOP_REG then
				t1 = smem8[t0 + x86_enc.XO_RCLS]
				if t1 == x86_enc.XR_GP64 then
					a0 = mem64[stack + frame.mn]
					addr.near @a1, _art_mov
					invoke _art_mn
					if r0 ~= 0 then
						t0 = mem64[stack + frame.op]
						t0 += x86_enc.XO_SIZE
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
							t0 = mem64[af + AF_SAVES]
							t0 += 1
							mem64[af + AF_SAVES] = t0
							a0 = af
							a1 = st
							a2 = mem64[stack + frame.mn]
							a3 = mem64[sym2stmt + owner * 8]
							invoke _art_note_spill
							goto .ai_stack_done
						end
					end
				end
			end
			goto .ai_xspill
			.ai_xother:
			t0 = mem64[stack + frame.n]
			if t0 <u 2 then
				goto .ai_stack_done
			end
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_xchg
			invoke _art_mn
			if r0 == 0 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.op]
			t0 += x86_enc.XO_SIZE
			t1:32 = mem8[t0 + x86_enc.XO_KIND]
			if t1 ~= x86_enc.XOP_MEM then
				goto .ai_stack_done
			end
			t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
			if t1 ~= x86_enc.XR_GP64 then
				goto .ai_stack_done
			end
			t1 = mem64[t0 + x86_enc.XO_BASE_NUM]
			if t1 ~= 4 then
				if t1 ~= 5 then
					goto .ai_stack_done
				end
			end
			.ai_xspill:
			t0 = mem64[af + AF_SPILLS]
			t0 += 1
			mem64[af + AF_SPILLS] = t0
			a0 = af
			a1 = st
			a2 = mem64[stack + frame.mn]
			a3 = mem64[sym2stmt + owner * 8]
			invoke _art_note_spill
			goto .ai_stack_done
			.ai_a64_stack:
			a0 = mem64[stack + frame.mn]
			invoke _art_astore
			if r0 == 0 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.n]
			if t0 <u 2 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.op]
			t1 = mem64[stack + frame.n]
			.ai_a64_mem:
			if t1 == 0 then
				goto .ai_stack_done
			end
			mem64[stack + frame.kind] = t0
			a0:32 = mem16[t0 + a64_enc.AO_KIND]
			if a0 == a64_enc.AOP_MEM then
				goto .ai_a64_mem_found
			end
			t0 += a64_enc.AO_SIZE
			t1 -= 1
			goto .ai_a64_mem
			.ai_a64_mem_found:
			t1 = mem64[t0 + a64_enc.AO_B]
			if t1 ~= 31 then
				if t1 ~= 29 then
					goto .ai_stack_done
				end
			end
			t0 = mem64[stack + frame.op]
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_REG then
				goto .ai_stack_done
			end
			t1:32 = mem16[t0 + a64_enc.AO_A]
			if t1 == a64_enc.RCLS_X then
				t1 = mem64[t0 + a64_enc.AO_B]
				if t1 >=u 19 then
					if t1 <=u 30 then
						goto .ai_a64_save
					end
				end
			end
			t0 = mem64[af + AF_SPILLS]
			t0 += 1
			mem64[af + AF_SPILLS] = t0
			a0 = af
			a1 = st
			a2 = mem64[stack + frame.mn]
			a3 = mem64[sym2stmt + owner * 8]
			invoke _art_note_spill
			goto .ai_a64_second
			.ai_a64_save:
			t0 = mem64[af + AF_SAVES]
			t0 += 1
			mem64[af + AF_SAVES] = t0
			.ai_a64_second:
			a0 = mem64[stack + frame.mn]
			addr.near @a1, _art_stp
			invoke _art_mn
			if r0 == 0 then
				a0 = mem64[stack + frame.mn]
				addr.near @a1, _art_stnp
				invoke _art_mn
			end
			if r0 == 0 then
				goto .ai_stack_done
			end
			t0 = mem64[stack + frame.n]
			if t0 == 3 then
				t0 = mem64[stack + frame.op]
				t0 += a64_enc.AO_SIZE
				t1:32 = mem16[t0 + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_REG then
					t1:32 = mem16[t0 + a64_enc.AO_A]
					if t1 == a64_enc.RCLS_X then
						t1 = mem64[t0 + a64_enc.AO_B]
						if t1 >=u 19 then
							if t1 <=u 30 then
								goto .ai_a64_second_save
							end
						end
					end
					t0 = mem64[af + AF_SPILLS]
					t0 += 1
					mem64[af + AF_SPILLS] = t0
					a0 = af
					a1 = st
					a2 = mem64[stack + frame.mn]
					a3 = mem64[sym2stmt + owner * 8]
					invoke _art_note_spill
					goto .ai_stack_done
					.ai_a64_second_save:
					t0 = mem64[af + AF_SAVES]
					t0 += 1
					mem64[af + AF_SAVES] = t0
				end
			end
			goto .ai_stack_done
			.ai_stack_done:
			.ai_done:
			r0 = mem64[stack + frame.control]
			r1 = mem64[stack + frame.edge]
		end
		ret
	end

// Returns Artifact[ST_SYM_LEN]; unknown external edges taint at their call sites.
measure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let arr @ abi.s0, edges @ abi.s1, current @ abi.s2, idx @ abi.s3, sym2stmt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nstmt: u64, visited: u64, queue: u64, head: u64, tail: u64, generation: u64, changed: u64, af: u64, stmt: u64, control: u64, edge: u64, expr: u64, target: u64), align 16
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			a0 = t0
			t1 = AF_SIZE
			a0 *= t1
			invoke sys.alloc
			arr = r0
			a0 = mem64[state + sapphire.ST_SYM_LEN]
			a0 <<= 3
			invoke sys.alloc
			sym2stmt = r0
			idx = 0
			.am_init_sym:
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			if idx >=u t0 then
				goto .am_init_done
			end
			t0 = -1
			mem64[sym2stmt + idx * 8] = t0
			idx += 1
			goto .am_init_sym
			.am_init_done:
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.nstmt] = t0
			a0 = t0
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.visited] = r0
			a0 = mem64[stack + frame.nstmt]
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.queue] = r0
			edges = 0
			idx = 0
			.am_map:
			t0 = mem64[stack + frame.nstmt]
			if idx >=u t0 then
				goto .am_roots
			end
			a0 = idx
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_LABEL then
				t0 = mem64[r0 + sapphire.SN_ARG1]
				if t0 >=s 0 then
					mem64[sym2stmt + t0 * 8] = idx
				end
			end
			idx += 1
			goto .am_map
			.am_roots:
			idx = 0
			.am_scan:
			t0 = mem64[stack + frame.nstmt]
			if idx >=u t0 then
				goto .am_fix
			end
			a0 = idx
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_LABEL then
				goto .am_next
			end
			current = mem64[r0 + sapphire.SN_ARG1]
			if current <s 0 then
				goto .am_next
			end
			a0 = current
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_LABEL then
				goto .am_next
			end
			t0 = current
			t1 = AF_SIZE
			t0 *= t1
			t0 += arr
			mem64[stack + frame.af] = t0
			t0 = current
			t0 += 1
			mem64[stack + frame.generation] = t0
			t0 = 0
			mem64[stack + frame.head] = t0
			t0 = 1
			mem64[stack + frame.tail] = t0
			t0 = mem64[stack + frame.queue]
			mem64[t0] = idx
			t0 = mem64[stack + frame.visited]
			t1 = mem64[stack + frame.generation]
			mem64[t0 + idx * 8] = t1
			.am_walk:
			t0 = mem64[stack + frame.head]
			t1 = mem64[stack + frame.tail]
			if t0 >=u t1 then
				goto .am_next
			end
			t1 = mem64[stack + frame.queue]
			t1 = mem64[t1 + t0 * 8]
			t0 += 1
			mem64[stack + frame.head] = t0
			a0 = mem64[stack + frame.nstmt]
			if t1 >=u a0 then
				goto .am_walk
			end
			a0 = t1
			mem64[stack + frame.stmt] = t1
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_LABEL then
				goto .am_fall
			elseif t0 == sapphire.STMT_ANCHOR then
				goto .am_fall
			elseif t0 == sapphire.STMT_ALIGN then
				t1 = mem64[r0 + sapphire.SN_SIZE_B]
				if t1 == 0 then
					goto .am_fall
				end
				t1 = mem64[r0 + sapphire.SN_ARG2]
				if t1 == sapphire.ALIGN_FILL_NOP then
					goto .am_fall
				end
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_X86 then
					if t1 == 0x90 then
						goto .am_fall
					end
				end
				goto .am_walk
			end
			if t0 ~= sapphire.STMT_INSN then
				goto .am_walk
			end
			t0 = mem64[stack + frame.af]
			t1 = 1
			mem64[t0 + AF_SEEN] = t1
			a0 := r0
			a1 = t0
			a2 = current
			a3 = sym2stmt
			invoke _art_ins
			mem64[stack + frame.control] = r0
			mem64[stack + frame.edge] = r1
			if r1 >=s 0 then
				a0 = 24
				invoke sys.alloc
				t0 = mem64[stack + frame.edge]
				mem64[r0] = t0
				t0 = mem64[stack + frame.af]
				mem64[r0 + 8] = t0
				mem64[r0 + 16] = edges
				edges = r0
			end
			t0 = mem64[stack + frame.control]
			if t0 == 4 then
				goto .am_walk
			end
			if t0 == 2 then
				goto .am_branch
			end
			if t0 == 3 then
				goto .am_branch
			end
			goto .am_fall
			.am_branch:
			a0 = mem64[stack + frame.stmt]
			invoke core.stmt_ptr
			a0 = mem64[r0 + sapphire.SN_ARG1]
			invoke _art_control
			if r1 == 0 then
				goto .am_fall_if
			end
			mem64[stack + frame.expr] = r1
			a0 = mem64[stack + frame.stmt]
			invoke core.stmt_ptr
			a0 := r0
			a1 = mem64[stack + frame.expr]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .am_fall_if
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .am_fall_if
			end
			t0 = mem64[sym2stmt + r0 * 8]
			if t0 <s 0 then
				goto .am_fall_if
			end
			mem64[stack + frame.target] = t0
			a0 := r0
			invoke core.sym_ptr
			t1 = mem64[r0 + sapphire.SM_KIND]
			if t1 == sapphire.SYM_LOCAL_LABEL then
				t1 = mem64[r0 + sapphire.SM_PARENT]
				if t1 ~= current then
					goto .am_fall_if
				end
			elseif t1 == sapphire.SYM_PRIVATE_LABEL then
				a0 = mem64[stack + frame.target]
				invoke core.stmt_ptr
				t1 = mem64[r0 + sapphire.SN_SCOPE]
				if t1 ~= current then
					goto .am_fall_if
				end
			else
				goto .am_fall_if
			end
			t0 = mem64[stack + frame.target]
			goto .am_enqueue
			.am_fall_if:
			t0 = mem64[stack + frame.control]
			if t0 == 2 then
				goto .am_walk
			end
			.am_fall:
			t0 = mem64[stack + frame.stmt]
			t0 += 1
			.am_enqueue:
			a0 = mem64[stack + frame.nstmt]
			if t0 >=u a0 then
				goto .am_walk
			end
			a0 = mem64[stack + frame.visited]
			a1 = mem64[a0 + t0 * 8]
			t1 = mem64[stack + frame.generation]
			if a1 == t1 then
				goto .am_walk
			end
			mem64[a0 + t0 * 8] = t1
			t1 = mem64[stack + frame.tail]
			a0 = mem64[stack + frame.queue]
			mem64[a0 + t1 * 8] = t0
			t1 += 1
			mem64[stack + frame.tail] = t1
			goto .am_walk
			.am_next:
			idx += 1
			goto .am_scan

			.am_fix:
			t0 = 0
			mem64[stack + frame.changed] = t0
			idx = edges
			.am_edges:
			if idx == 0 then
				goto .am_fix_done
			end
			t0 = mem64[idx]
			if t0 <s 0 then
				goto .am_edge_next
			end
			t1 = AF_SIZE
			t0 *= t1
			a0 = arr
			a0 += t0
			a1 = mem64[idx + 8]
			t1 = mem64[a0 + AF_SEEN]
			if t1 == 0 then
				// External symbols without a body are unknown, even when a contract is present.
				t0 = mem64[a1 + AF_SYSCALLS]
				if t0 == 0 then
					t0 = 1
					mem64[a1 + AF_SYSCALLS] = t0
					mem64[stack + frame.changed] = t0
				end
				t0 = mem64[a1 + AF_ALLOCS]
				if t0 == 0 then
					t0 = 1
					mem64[a1 + AF_ALLOCS] = t0
					mem64[stack + frame.changed] = t0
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
			if t0 ~= 0 then
				t0 = mem64[a1 + AF_ALLOCS]
				if t0 == 0 then
					t0 = 1
					mem64[a1 + AF_ALLOCS] = t0
					mem64[stack + frame.changed] = t0
				end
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
			idx = mem64[idx + 16]
			goto .am_edges
			.am_fix_done:
			t0 = mem64[stack + frame.changed]
			if t0 ~= 0 then
				goto .am_fix
			end
			// Reconcile planned IR costs from State.ST_IR_PLANS with decoded Artifacts
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				edges = mem64[state + sapphire.ST_IR_PLANS]
				current = mem64[state + sapphire.ST_IR_PLAN_LEN]
				if edges ~= 0 then
					idx = 0
					while idx <u current do
						t0 = ir_builder.IrPlannedCost.SIZE
						t0 *= idx
						t0 += edges
						mem64[stack + frame.af] = t0
						a0 = mem64[t0 + ir_builder.IrPlannedCost.mod_idx]
						a1 = mem64[t0 + ir_builder.IrPlannedCost.sym_name]
						if a1 ~= 0 then
							invoke core.find_ordinary_sym
							if r0 >=s 0 then
								a0 := r0
								invoke core.resolve_alias_sym
								if r0 >=s 0 then
									t0 = mem64[state + sapphire.ST_SYM_LEN]
									if r0 <u t0 then
										t1 = AF_SIZE
										a2 := r0
										a2 *= t1
										a2 += arr
										t0 = mem64[stack + frame.af]
										mem64[a2 + AF_PLAN_PTR] = t0
										a0 = mem64[a2 + AF_SPILLS]
										a1 = mem64[t0 + ir_builder.IrPlannedCost.planned_spills]
										if a0 >u a1 then
											t1 = 1
											mem64[a2 + AF_PLAN_MISMATCH] = t1
										else
											a0 = mem64[a2 + AF_CALLS]
											a1 = mem64[t0 + ir_builder.IrPlannedCost.planned_calls]
											if a0 >u a1 then
												t1 = 1
												mem64[a2 + AF_PLAN_MISMATCH] = t1
											else
												a0 = mem64[a2 + AF_SAVES]
												a1 = mem64[t0 + ir_builder.IrPlannedCost.planned_saves]
												if a0 >u a1 then
													t1 = 1
													mem64[a2 + AF_PLAN_MISMATCH] = t1
												end
											end
										end
									end
								end
							end
						end
						idx += 1
					end
				end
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
_art_stnp: byte "stnp", 0
_art_ret: byte "ret", 0
_art_cbz: byte "cbz", 0
_art_cbnz: byte "cbnz", 0
_art_tbz: byte "tbz", 0
_art_tbnz: byte "tbnz", 0
_art_cmp: byte "cmp", 0
_art_test: byte "test", 0
_art_bt: byte "bt", 0
_art_lea: byte "lea", 0
_art_clflush: byte "clflush", 0
_art_prefetch: byte "prefetch", 0
_art_prefetcht0: byte "prefetcht0", 0
_art_prefetcht1: byte "prefetcht1", 0
_art_prefetcht2: byte "prefetcht2", 0
_art_prefetchnta: byte "prefetchnta", 0
_art_nop: byte "nop", 0
_art_xchg: byte "xchg", 0
align 8
_art_cb_tbl:
	qword _art_cbz - _art_cb_tbl, _art_cbnz - _art_cb_tbl, _art_tbz - _art_cb_tbl, _art_tbnz - _art_cb_tbl, 0
_art_xread_tbl:
	qword _art_cmp - _art_xread_tbl, _art_test - _art_xread_tbl, _art_bt - _art_xread_tbl, _art_lea - _art_xread_tbl
	qword _art_push - _art_xread_tbl, _art_clflush - _art_xread_tbl, _art_prefetch - _art_xread_tbl, _art_prefetcht0 - _art_xread_tbl
	qword _art_prefetcht1 - _art_xread_tbl, _art_prefetcht2 - _art_xread_tbl, _art_prefetchnta - _art_xread_tbl, _art_nop - _art_xread_tbl, 0
_art_sr_none: byte "none", 0
_art_sr_frame_locals: byte "frame_locals", 0
_art_sr_callee_saves: byte "callee_saves", 0
_art_sr_live_pressure: byte "live_pressure", 0
_art_sr_addr_taken: byte "address_taken", 0
_art_sr_exact_barrier: byte "exact_barrier", 0
_art_sr_fixed_reg: byte "fixed_reg_conflict", 0
_art_sr_call_clobber: byte "call_clobber", 0
_art_sr_abi_stack_arg: byte "abi_stack_arg", 0
align 4
