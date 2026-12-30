// Portable contracts

contract is_any_arch_reg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end
contract is_portable_role
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract check_w32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
	stack_max 64
	stack_net 0
end
contract phys_reg_name
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract parse_port_barrier
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract parse_port_cache
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract record_port_check
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract validate_port_checks
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract resolve_at_line
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract emit_ret
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract parse_port_movi
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract eval_native_arm_mask
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dry_run_native_line
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_native_arm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_port_frame
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_port_at_reg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract parse_port_addr_near
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_port_addr_stack
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_port_tail_invoke
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract parse_port_invoke_ind
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// ---- Portable Profile Helpers & Native Arms ----

align 4
// is_any_arch_reg(a0=name) -> r0=1 if register on ANY supported target (x86-64 or AArch64)
is_any_arch_reg:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		let name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			name = a0
			invoke x86_enc.is_reg
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 = name
			invoke a64_enc.is_reg
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			r0 = 0
			.ret:
		end
		ret
	end

// is_portable_role(x0=role_name) -> x0=1 if arg0..5, ret0..1, t0..1, s0..5 else 0
// is_portable_role(a0=role_name) -> r0=1 if arg0..5, ret0..1, t0..1, s0..5 else 0
is_portable_role:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		a1 = mem8[a0]
		a1 |= 32
		if a1 == 'a' then
			a1 = mem8[a0 + 1]
			a1 |= 32
			if a1 ~= 'r' then
				goto .pr_no
			end
			a1 = mem8[a0 + 2]
			a1 |= 32
			if a1 ~= 'g' then
				goto .pr_no
			end
			a1 = mem8[a0 + 3]
			a1 -= '0'
			if a1 >u 5 then
				goto .pr_no
			end
			a1 = mem8[a0 + 4]
			if a1 ~= 0 then
				goto .pr_no
			end
			r0 = 1
			ret
		elseif a1 == 'r' then
			a1 = mem8[a0 + 1]
			a1 |= 32
			if a1 ~= 'e' then
				goto .pr_no
			end
			a1 = mem8[a0 + 2]
			a1 |= 32
			if a1 ~= 't' then
				goto .pr_no
			end
			a1 = mem8[a0 + 3]
			a1 -= '0'
			if a1 >u 1 then
				goto .pr_no
			end
			a1 = mem8[a0 + 4]
			if a1 ~= 0 then
				goto .pr_no
			end
			r0 = 1
			ret
		elseif a1 == 't' then
			a1 = mem8[a0 + 1]
			a1 -= '0'
			if a1 >u 1 then
				goto .pr_no
			end
			a1 = mem8[a0 + 2]
			if a1 ~= 0 then
				goto .pr_no
			end
			r0 = 1
			ret
		elseif a1 == 's' then
			a1 = mem8[a0 + 1]
			a1 -= '0'
			if a1 >u 5 then
				goto .pr_no
			end
			a1 = mem8[a0 + 2]
			if a1 ~= 0 then
				goto .pr_no
			end
			r0 = 1
			ret
		end
		.pr_no:
		r0 = 0
		ret
	end

// check_w32(a0=ctx, a1=delta) -> r0=0(none), 1(:32), -1(invalid :N)
check_w32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, delta @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = a0
			delta = a1
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 == 0 then
				r0 = 0
				goto .cw_ret
			end
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				r0 = 0
				goto .cw_ret
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COLON then
				r0 = 0
				goto .cw_ret
			end
			a0 = ctx
			a1 = delta
			a1 += 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				r0 = -1
				goto .cw_ret
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_INT then
				r0 = -1
				goto .cw_ret
			end
			t0 = mem64[r0 + sapphire.TK_HI]
			if t0 ~= 0 then
				r0 = -1
				goto .cw_ret
			end
			t0 = mem64[r0 + sapphire.TK_LO]
			if t0 ~= 32 then
				r0 = -1
				goto .cw_ret
			end
			r0 = 1
			.cw_ret:
		end
		ret
	end

// record_port_check(a0=PortCheckArgs*)
record_port_check:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let args @ abi.s0
		frame save abi.lr, abi.s0, align 16
			args = a0

			// Fast-path: immediately validate literal EXPR_INT checks without recording.
			// Invalid literals still fall through so validate_port_checks reports identical diagnostics.
			a1 = mem64[args + ext.PCA_EXPR]
			if a1 ~= 0 then
				t0:32 = mem32[a1 + sapphire.EX_KIND]
				if t0 == sapphire.EXPR_INT then
					a0 = mem64[a1 + sapphire.EX_LO]
					a1 = mem64[a1 + sapphire.EX_HI]
					t0 = mem64[args + ext.PCA_KIND]
					if t0 == ext.PCHK_K_ALU then
						if a1 == 0 then
							if a0 <=u 4095 then
								goto .rpc_ret
							end
						end
					elseif t0 == ext.PCHK_K_MOV then
						if a1 == 0 then
							movi @t1, 65535
							if a0 <=u t1 then
								goto .rpc_ret
							end
						else
							t1 = -1
							if a1 == t1 then
								t1 = -65536
								if a0 >=u t1 then
									goto .rpc_ret
								end
							end
						end
					elseif t0 == ext.PCHK_K_SHIFT then
						if a1 == 0 then
							if a0 ~= 0 then
								t1 = mem64[args + ext.PCA_AUX1]
								if t1 ~= 0 then
									t1 = 31
								else
									t1 = 63
								end
								if a0 <=u t1 then
									goto .rpc_ret
								end
							end
						end
					elseif t0 == ext.PCHK_K_MDISP then
						a2 = mem64[args + ext.PCA_AUX1]
						invoke ext_helpers.a64_mem_disp_ok
						if r0 ~= 0 then
							goto .rpc_ret
						end
					elseif t0 == ext.PCHK_K_ROT then
						if a1 == 0 then
							t1 = mem64[args + ext.PCA_AUX1]
							if t1 ~= 0 then
								t1 = 31
							else
								t1 = 63
							end
							if a0 <=u t1 then
								goto .rpc_ret
							end
						end
					end
				end
			end

			t0 = mem64[state + sapphire.ST_PCHK_LEN]
			a1 = mem64[state + sapphire.ST_PCHK_CAP]
			if t0 >=u a1 then
				a0 = mem64[state + sapphire.ST_PCHKS]
				a2 = ext.PCHK_SIZE
				a3 = t0
				a3 += 1
				if t0 == 0 then
					a3 = 1024
				end
				invoke storage.grow_array
				mem64[state + sapphire.ST_PCHKS] = r0
				mem64[state + sapphire.ST_PCHK_CAP] = r1
			end
			t0 = mem64[state + sapphire.ST_PCHK_LEN]
			a1 = mem64[state + sapphire.ST_PCHKS]
			t1 = t0
			a2 = ext.PCHK_SIZE
			t1 *= a2
			a1 += t1
			t0 += 1
			mem64[state + sapphire.ST_PCHK_LEN] = t0

			a2 = mem64[args + ext.PCA_CTX]
			t0 = mem64[args + ext.PCA_KIND]
			mem32[a1 + ext.PCHK_KIND] = t0:32
			t0 = mem64[a2 + ext.EC_MOD]
			mem64[a1 + ext.PCHK_MOD] = t0
			t0 = mem64[a2 + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[a1 + ext.PCHK_SCOPE] = t0
			t0 = 0
			t1 = mem64[a2 + ext.EC_FRAME]
			if t1 ~= 0 then
				t0 = mem64[t1 + frames.FR_ID]
			end
			mem64[a1 + ext.PCHK_FID] = t0
			t0 = mem64[args + ext.PCA_EXPR]
			mem64[a1 + ext.PCHK_EXPR] = t0
			t0 = mem64[args + ext.PCA_SLOT]
			t1 = mem64[args + ext.PCA_AUX2]
			t0 |= t1
			mem64[a1 + ext.PCHK_SLOT] = t0
			t0 = mem64[args + ext.PCA_AUX1]
			mem32[a1 + ext.PCHK_AUX1] = t0:32
			t0 = mem64[args + ext.PCA_LINE]
			mem64[a1 + ext.PCHK_LINE] = t0
			t0 = mem64[a2 + ext.EC_FILE]
			mem64[a1 + ext.PCHK_FILE] = t0
			.rpc_ret:
		end
		ret
	end

// validate_port_checks(): validate all deferred portable operand checks after parsing
validate_port_checks:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let i @ abi.s0, nlen @ abi.s1, pchk @ abi.s2, lo @ abi.s3, hi @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(x86_ok: u64, a64_ok: u64), align 16
			nlen = mem64[state + sapphire.ST_PCHK_LEN]
			if nlen == 0 then
				goto .vpc_ret
			end
			invoke core.reset_const_caches

			i = 0
			.vpc_loop:
			if i >=s nlen then
				goto .vpc_ret
			end
			pchk = i
			t0 = ext.PCHK_SIZE
			pchk *= t0
			t0 = mem64[state + sapphire.ST_PCHKS]
			pchk += t0

			t0 = mem64[pchk + ext.PCHK_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[pchk + ext.PCHK_SCOPE]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[pchk + ext.PCHK_FID]
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			t0 = -1
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			t0 = 0
			mem64[state + sapphire.ST_LAYOUT_ONLY] = t0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			t0 = 1
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			t0 = -1
			t0 >>= 1
			mem64[state + sapphire.ST_MAX_ORD] = t0

			a0 = mem64[pchk + ext.PCHK_EXPR]
			invoke expr.eval
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			if a3 == 0 then
				goto .vpc_next
			end
			t0 = a2
			t0 &= sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
			if t0 ~= 0 then
				addr.near @a2, ext.ext_m_port_int
				goto .vpc_emit_err
			end

			lo = r0
			hi = a1
			t0:32 = mem32[pchk + ext.PCHK_KIND]
			if t0 == ext.PCHK_K_ALU then
				if hi ~= 0 then
					goto .vpc_err_rng
				end
				if lo >u 4095 then
					goto .vpc_err_rng
				end
				goto .vpc_next
			elseif t0 == ext.PCHK_K_MOV then
				if hi == 0 then
					movi @t0, 65535
					if lo >u t0 then
						goto .vpc_err_rng
					end
					t0 = mem64[state + sapphire.ST_ARCH]
					if t0 ~= sapphire.ARCH_AARCH64 then
						t1 = mem64[pchk + ext.PCHK_SLOT]
						if t1 ~= 0 then
							t0 = x86_enc.XR_GP32
							mem8[t1 + x86_enc.XI_OPS + x86_enc.XO_RCLS] = t0:32
						end
					end
					goto .vpc_next
				end
				t0 = -1
				if hi ~= t0 then
					goto .vpc_err_rng
				end
				t0 = -65536
				if lo <u t0 then
					goto .vpc_err_rng
				end
				goto .vpc_next
			elseif t0 == ext.PCHK_K_LOG then
				t0 = 0
				mem64[stack + frame.x86_ok] = t0
				mem64[stack + frame.a64_ok] = t0
				t0:32 = mem32[pchk + ext.PCHK_AUX1]
				if t0 == 0 then
					if hi ~= 0 then
						t1 = -1
						if hi ~= t1 then
							goto .vpc_log_chk
						end
						if lo >=s 0 then
							goto .vpc_log_chk
						end
					end
					t0 = sext32(lo)
					if t0 == lo then
						t1 = 1
					else
						t1 = 0
					end
					mem64[stack + frame.x86_ok] = t1
					a0 = lo
					a1 = 64
					invoke a64_enc.encode_bitmask
					mem64[stack + frame.a64_ok] = r0
				else
					if hi == 0 then
						t0 = lo
						t0 >>= 32
						if t0 ~= 0 then
							goto .vpc_log_chk
						end
					else
						t1 = -1
						if hi ~= t1 then
							goto .vpc_log_chk
						end
						t0 = lo
						t0 >>>= 31
						if t0 ~= t1 then
							goto .vpc_log_chk
						end
					end
					t0 = 1
					mem64[stack + frame.x86_ok] = t0
					a0:32 = lo:32
					a1 = 32
					invoke a64_enc.encode_bitmask
					mem64[stack + frame.a64_ok] = r0
				end
				.vpc_log_chk:
				t0 = mem64[stack + frame.x86_ok]
				t1 = mem64[stack + frame.a64_ok]
				if t0 == 0 then
					if t1 == 0 then
						addr.near @a2, ext.ext_m_log_imm_both
					else
						addr.near @a2, ext.ext_m_log_imm_x64
					end
					goto .vpc_emit_err
				end
				if t1 == 0 then
					addr.near @a2, ext.ext_m_log_imm_a64
					goto .vpc_emit_err
				end
				t0 = mem64[pchk + ext.PCHK_SLOT]
				if t0 ~= 0 then
					a0 = sext32(lo)
					a1 = a0
					a1 >>>= 63
					a2 = mem64[pchk + ext.PCHK_LINE]
					a3 = mem64[pchk + ext.PCHK_FILE]
					invoke expr.make_int
					t0 = mem64[pchk + ext.PCHK_SLOT]
					mem64[t0] = r0
				end
				goto .vpc_next
			elseif t0 == ext.PCHK_K_SHIFT then
				if hi ~= 0 then
					goto .vpc_err_sh
				end
				if lo == 0 then
					goto .vpc_err_sh
				end
				t0:32 = mem32[pchk + ext.PCHK_AUX1]
				if t0 ~= 0 then
					t1 = 31
				else
					t1 = 63
				end
				if lo >u t1 then
					goto .vpc_err_sh
				end
				goto .vpc_next
			elseif t0 == ext.PCHK_K_SMEM then
				if hi ~= 0 then
					goto .vpc_err_spill
				end
				if lo <s 0 then
					goto .vpc_err_spill
				end
				t0:32 = mem32[pchk + ext.PCHK_AUX1]
				t1 = mem64[pchk + ext.PCHK_AUX2]
				if lo >u t1 then
					goto .vpc_err_spill
				end
				t0 += lo
				if t0 >u t1 then
					goto .vpc_err_spill
				end
				a0 = lo
				a1 = hi
				a2:32 = mem32[pchk + ext.PCHK_AUX1]
				invoke ext_helpers.a64_mem_disp_ok
				if r0 == 0 then
					goto .vpc_err_mdisp
				end
				goto .vpc_next
			elseif t0 == ext.PCHK_K_MDISP then
				a0 = lo
				a1 = hi
				a2:32 = mem32[pchk + ext.PCHK_AUX1]
				invoke ext_helpers.a64_mem_disp_ok
				if r0 == 0 then
					goto .vpc_err_mdisp
				end
				goto .vpc_next
			elseif t0 == ext.PCHK_K_ROT then
				if hi ~= 0 then
					goto .vpc_err_rot
				end
				t0:32 = mem32[pchk + ext.PCHK_AUX1]
				if t0 ~= 0 then
					t1 = 31
				else
					t1 = 63
				end
				if lo >u t1 then
					goto .vpc_err_rot
				end
				goto .vpc_next
			else
				if hi ~= 0 then
					goto .vpc_err_astk
				end
				if lo <s 0 then
					goto .vpc_err_astk
				end
				t1 = mem64[pchk + ext.PCHK_AUX2]
				if lo >=u t1 then
					goto .vpc_err_astk
				end
				// Cross-arch invariant: AArch64 materializes addr_stack in 1 or 2 `add`
				// instructions (`add Xd, sp, #(off & 0xFFF000); add Xd, Xd, #(off & 0xFFF)`),
				// covering 0 .. 0xFFFFFF (16 MiB - 1) with zero scratch regs and zero flag clobbers.
				// On win64_x64, subtract win64_auto_shadow (PCHK_AUX1) before AArch64 check.
				t1 = lo
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 == sapphire.ABI_WIN64_X64 then
					t0:32 = mem32[pchk + ext.PCHK_AUX1]
					if t0 ~= 0 then
						if t1 >=u t0 then
							t1 -= t0
						end
					end
				end
				movi @t0, 0xFFFFFF
				if t1 >u t0 then
					goto .vpc_err_astk_rng
				end
				t0 = sext32(lo)
				if t0 ~= lo then
					goto .vpc_err_astk_rng
				end
				goto .vpc_next
			end

			.vpc_err_rng:
			addr.near @a2, ext.ext_m_imm_rng
			goto .vpc_emit_err
			.vpc_err_sh:
			addr.near @a2, ext.ext_m_port_sh
			goto .vpc_emit_err
			.vpc_err_spill:
			addr.near @a2, ext.ext_m_port_spill
			goto .vpc_emit_err
			.vpc_err_mdisp:
			addr.near @a2, ext.ext_m_mdisp_rng
			goto .vpc_emit_err
			.vpc_err_rot:
			addr.near @a2, ext.ext_m_port_rot
			goto .vpc_emit_err
			.vpc_err_astk_rng:
			addr.near @a2, ext.ext_m_astk_rng
			goto .vpc_emit_err
			.vpc_err_astk:
			addr.near @a2, ext.ext_m_as_oob
			.vpc_emit_err:
			a0 = mem64[pchk + ext.PCHK_FILE]
			a1 = mem64[pchk + ext.PCHK_LINE]
			invoke sys.diag_err
			.vpc_next:
			i += 1
			goto .vpc_loop
			.vpc_ret:
			a0 = mem64[state + sapphire.ST_PCHKS]
			if a0 ~= 0 then
				a1 = mem64[state + sapphire.ST_PCHK_CAP]
				a2 = ext.PCHK_SIZE
				invoke storage.release_array
				t0 = 0
				mem64[state + sapphire.ST_PCHKS] = t0
				mem64[state + sapphire.ST_PCHK_LEN] = t0
				mem64[state + sapphire.ST_PCHK_CAP] = t0
			end
		end
		ret
	end

// phys_reg_name(x0=reg_num, x1=is_32) -> x0=cstr
phys_reg_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		a2 = mem64[state + sapphire.ST_ARCH]
		if a2 ~= sapphire.ARCH_AARCH64 then
			if a1 ~= 0 then
				addr.near @a3, ext.ext_x64_r32_tbl
			else
				addr.near @a3, ext.ext_x64_r64_tbl
			end
			a0 &= 15
			r0 = mem64[a3 + a0 * 8]
			r0 += a3
		else
			if a1 ~= 0 then
				addr.near @a3, ext.ext_a64_w_tbl
			else
				addr.near @a3, ext.ext_a64_x_tbl
			end
			if a0 >u 30 then
				a0 = 0
			end
			r0 = mem64[a3 + a0 * 8]
			r0 += a3
		end
		ret
	end

// resolve_at_line(a0=ctx, a1=out_buf, a2=max_toks, a3=line) -> r0=out_ntoks or -1 on error
// Token-level resolution of `@name` / `@name:32` into native register operand tokens with source line provenance.
// When `ctx + EC_AT_ABI` is nonzero (counterpart portable ABI), resolves against that ABI's register names.
resolve_at_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, out_buf @ abi.s1, max_m1 @ abi.s2, line @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(at_line: u64, tmp: u64, prev_refs: u64), align 16
			ctx = a0
			out_buf = a1
			max_m1 = a2
			max_m1 -= 1
			line = a3
			cnt = 0

			.ral_lp:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .ral_done
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .ral_done
			end
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .ral_done
			end
			if cnt >=s max_m1 then
				goto .ral_err_at
			end
			if t0 == sapphire.TOK_AT then
				if cnt == 0 then
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_at_op
					invoke ext_helpers.err
					goto .ral_fail
				end
				t0 = mem64[r0 + sapphire.TK_LINE]
				mem64[stack + frame.at_line] = t0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv

				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 == 0 then
					goto .ral_err_at
				end
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					goto .ral_err_at
				end
				t0 = mem64[ctx + ext.EC_ALIAS_REFS]
				mem64[stack + frame.prev_refs] = t0
				a1 = mem64[r0 + sapphire.TK_TEXT]
				mem64[stack + frame.tmp] = a1
				a0 = ctx
				invoke ext_helpers.find_alias
				if r0 <s 0 then
					a0 = ctx
					a1 = mem64[stack + frame.tmp]
					a2 = mem64[stack + frame.at_line]
					invoke ext_alias.check_unmapped_pin
					if r0 == 0 then
						a0 = ctx
						a1 = mem64[stack + frame.at_line]
						addr.near @a2, ext.ext_m_unk_alias
						invoke ext_helpers.err
					end
					goto .ral_fail
				end
				t0 = mem64[ctx + ext.EC_AT_ABI]
				if t0 ~= 0 then
					mem64[stack + frame.tmp] = r1
				else
					mem64[stack + frame.tmp] = r0
					// Bare @alias in operand zero is tracked separately. Do not
					// confuse a raw destination with an alias in its source.
					if cnt == 1 then
						t0 = mem64[ctx + ext.EC_ALIAS_REFS]
						mem64[ctx + ext.EC_ALIAS_FIRST] = t0
						t0 = mem64[stack + frame.prev_refs]
						mem64[ctx + ext.EC_ALIAS_REFS] = t0
					end
				end
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv

				// Optional `:32`
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_COLON then
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						a0 = ctx
						invoke ext_helpers.cur_tok
						if r0 == 0 then
							goto .ral_err_at
						end
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_INT then
							goto .ral_err_at
						end
						t0 = mem64[r0 + sapphire.TK_HI]
						if t0 ~= 0 then
							goto .ral_err_at
						end
						t0 = mem64[r0 + sapphire.TK_LO]
						if t0 ~= 32 then
							goto .ral_err_at
						end
						a0 = ctx
						a1 = 1
						invoke ext_helpers.adv
						a1 = 1
						goto .ral_emit_reg
					end
				end
				a1 = 0
				.ral_emit_reg:
				a0 = mem64[stack + frame.tmp]
				t0 = mem64[ctx + ext.EC_AT_ABI]
				if t0 ~= 0 then
					if t0 == sapphire.ABI_AAPCS64 then
						goto .ral_a64
					elseif t0 == sapphire.ABI_WIN64_A64 then
						goto .ral_a64
					elseif t0 == sapphire.ABI_DARWIN_A64 then
						.ral_a64:
						if a1 ~= 0 then
							addr.near @a3, ext.ext_a64_w_tbl
						else
							addr.near @a3, ext.ext_a64_x_tbl
						end
						if a0 >u 30 then
							a0 = 0
						end
						r0 = mem64[a3 + a0 * 8]
						r0 += a3
					else
						if a1 ~= 0 then
							addr.near @a3, ext.ext_x64_r32_tbl
						else
							addr.near @a3, ext.ext_x64_r64_tbl
						end
						a0 &= 15
						r0 = mem64[a3 + a0 * 8]
						r0 += a3
					end
				else
					invoke phys_reg_name
				end
				t0 = cnt
				t1 = sapphire.TK_SIZE
				t0 *= t1
				t0 += out_buf
				t1 = sapphire.TOK_IDENT
				mem64[t0 + sapphire.TK_KIND] = t1
				t1 = mem64[stack + frame.at_line]
				mem64[t0 + sapphire.TK_LINE] = t1
				mem64[t0 + sapphire.TK_TEXT] = r0
				t1 = 0
				mem64[t0 + sapphire.TK_LO] = t1
				mem64[t0 + sapphire.TK_HI] = t1
				cnt += 1
				goto .ral_lp
			end

			// Copy Token verbatim (5 u64s = 40 bytes)
			t0 = cnt
			t1 = sapphire.TK_SIZE
			t0 *= t1
			t0 += out_buf
			t1 = mem64[r0 + sapphire.TK_KIND]
			mem64[t0 + sapphire.TK_KIND] = t1
			t1 = mem64[r0 + sapphire.TK_LINE]
			mem64[t0 + sapphire.TK_LINE] = t1
			t1 = mem64[r0 + sapphire.TK_TEXT]
			mem64[t0 + sapphire.TK_TEXT] = t1
			t1 = mem64[r0 + sapphire.TK_LO]
			mem64[t0 + sapphire.TK_LO] = t1
			t1 = mem64[r0 + sapphire.TK_HI]
			mem64[t0 + sapphire.TK_HI] = t1
			cnt += 1
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			goto .ral_lp

			.ral_done:
			t0 = cnt
			t1 = sapphire.TK_SIZE
			t0 *= t1
			t0 += out_buf
			t1 = sapphire.TOK_NEWLINE
			mem64[t0 + sapphire.TK_KIND] = t1
			mem64[t0 + sapphire.TK_LINE] = line
			t1 = 0
			mem64[t0 + sapphire.TK_TEXT] = t1
			mem64[t0 + sapphire.TK_LO] = t1
			mem64[t0 + sapphire.TK_HI] = t1
			r0 = cnt
			r0 += 1
			goto .ral_ret

			.ral_err_at:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_at
			invoke ext_helpers.err
			.ral_fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			r0 = -1
			.ral_ret:
		end
		ret
	end

// emit_ret(a0=ctx, a1=line)
// Emits native `ret` keeping SN_SUGAR = 1 so --expand prints it.
emit_ret:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = a0
			line = a1
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				addr.near @a1, ext.ext_kw_ret
				a2 = 0
				a3 = line
				invoke ext_emit.alloc_x86
			else
				addr.near @a1, ext.ext_kw_ret
				a2 = 0
				a3 = line
				invoke ext_emit.alloc_a64
			end
			a1 = r0
			a0 = ctx
			a2 = line
			invoke ext_emit.emit_stmt
		end
		ret
	end

// parse_port_movi(a0=ctx, a1=line)
// Handles `movi @alias, expr` inside a portable block.
parse_port_movi:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, lbuf @ abi.s2, lntoks @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ma: u64[7], lpos: u64, lbuf_arr: u8[2560]), align 16
			ctx = a0
			line = a1
			t0 = 0
			mem64[ctx + ext.EC_LAST_AT] = t0
			a0 = ctx
			a1 = 2
			invoke ext_helpers.peek_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_IDENT then
					t0 = mem64[r0 + sapphire.TK_TEXT]
					mem64[ctx + ext.EC_LAST_AT] = t0
				end
			end
			addr_stack @lbuf, frame.lbuf_arr
			a0 = ctx
			a1 = lbuf
			a2 = 64
			a3 = line
			invoke resolve_at_line
			if r0 <s 0 then
				goto .pm_ret
			end
			lntoks = r0
			t0 = mem64[ctx + ext.EC_LAST_AT]
			if t0 ~= 0 then
				a0 = ctx
				a1 = t0
				a2 = line
				invoke ext_alias.al_write
			end
			t0 = 0
			mem64[stack + frame.lpos] = t0
			addr_stack @a0, frame.ma
			mem64[a0 + frames.MA_TOKS] = lbuf
			mem64[a0 + frames.MA_NTOKS] = lntoks
			addr_stack @t0, frame.lpos
			mem64[a0 + frames.MA_POS_PTR] = t0
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + frames.MA_FILE] = t0
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + frames.MA_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[a0 + frames.MA_SCOPE] = t0
			t0 = mem64[ctx + ext.EC_BITS]
			mem64[a0 + frames.MA_BITS] = t0
			invoke frames.try_expand_mech_insn
			if r0 == 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_port_raw
				invoke ext_helpers.err
			end
			.pm_ret:
		end
		ret
	end

// eval_native_arm_mask(a0=ctx, a1=is_abi, a2=line) -> r0=bitmask over portable profiles
eval_native_arm_mask:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, is_abi @ abi.s1, line @ abi.s2, txt @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			is_abi = a1
			line = a2
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .bad_cond
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .bad_cond
			end
			txt = mem64[r0 + sapphire.TK_TEXT]
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			if is_abi == 0 then
				a0 = txt
				addr.near @a1, ext.ext_kw_x86
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .enam_x64
				end
				a0 = txt
				addr.near @a1, ext.ext_kw_x86_64
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .enam_x64
				end
				a0 = txt
				addr.near @a1, ext.ext_kw_amd64
				invoke sys.strcaseeq
				if r0 ~= 0 then
					.enam_x64:
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_DARWIN_X64 then
						r0 = 1 << sapphire.ABI_DARWIN_X64
					elseif t0 == sapphire.ABI_WIN64_X64 then
						r0 = 1 << sapphire.ABI_WIN64_X64
					else
						r0 = 1 << sapphire.ABI_SYSV_X64
					end
					goto .done
				end
				a0 = txt
				addr.near @a1, ext.ext_kw_aarch64
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .enam_a64
				end
				a0 = txt
				addr.near @a1, ext.ext_kw_arm64
				invoke sys.strcaseeq
				if r0 ~= 0 then
					.enam_a64:
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_DARWIN_A64 then
						r0 = 1 << sapphire.ABI_DARWIN_A64
					elseif t0 == sapphire.ABI_WIN64_A64 then
						r0 = 1 << sapphire.ABI_WIN64_A64
					else
						r0 = 1 << sapphire.ABI_AAPCS64
					end
					goto .done
				end
				a0 = txt
				addr.near @a1, ext.ext_kw_x86_16
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = txt
				addr.near @a1, ext.ext_kw_x86_32
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end
				goto .bad_cond
			else
				a0 = txt
				invoke sapphire.lookup_abi_tag
				if r0 <s 0 then
					goto .bad_cond
				end
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				a0 := r0
				invoke sapphire.abi_mask
				a1 = r0
				invoke ext_helpers.active_port_mask
				r0 &= a1
				goto .done
			end
			.bad_cond:
			a0 = ctx
			a1 = line
			if is_abi == 0 then
				addr.near @a2, ext.ext_m_bad_arch_c
			else
				addr.near @a2, ext.ext_m_bad_abi_c
			end
			invoke ext_helpers.err
			r0 = 0
			.done:
		end
		ret
	end
	align 4

// dry_run_native_line(a0=ctx, a1=target_abi, a2=line)
// Validates @alias resolution and native ISA operand syntax for a live counterpart native arm without emitting.
dry_run_native_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, tabi @ abi.s1, line @ abi.s2, lbuf @ abi.s3, lntoks @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lpos: u64, saved_at: u64, lbuf_arr: u8[2560]), align 16
			ctx = a0
			tabi = a1
			line = a2
			t0 = mem64[ctx + ext.EC_AT_ABI]
			mem64[stack + frame.saved_at] = t0
			mem64[ctx + ext.EC_AT_ABI] = tabi

			addr_stack @lbuf, frame.lbuf_arr
			a0 = ctx
			a1 = lbuf
			a2 = 64
			a3 = line
			invoke resolve_at_line
			t0 = mem64[stack + frame.saved_at]
			mem64[ctx + ext.EC_AT_ABI] = t0
			if r0 <=s 0 then
				goto .dr_ret
			end
			lntoks = r0
			t0 = mem64[lbuf + sapphire.TK_KIND]
			if t0 == sapphire.TOK_IDENT then
				a0 = mem64[lbuf + sapphire.TK_TEXT]
				invoke ext_helpers.is_mech_kw
				if r0 ~= 0 then
					goto .dr_ret
				end
			end
			t0 = 0
			mem64[stack + frame.lpos] = t0
			a0 = tabi
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				a0 = lbuf
				a1 = lntoks
				addr_stack @a2, frame.lpos
				a3 = mem64[ctx + ext.EC_FILE]
				invoke a64_enc.parse_insn
			else
				a0 = lbuf
				a1 = lntoks
				addr_stack @a2, frame.lpos
				a3 = mem64[ctx + ext.EC_FILE]
				a4 = 64
				invoke x86_enc.parse_insn
			end
			if r0 ~= 0 then
				a0 = lbuf
				a1 = lntoks
				addr_stack @a2, frame.lpos
				a3 = mem64[ctx + ext.EC_FILE]
				invoke core.expect_eol
			end
			.dr_ret:
		end
		ret
	end

// parse_native_arm(a0=ctx, a1=is_abi, a2=line, a3=avail_mask)
// Parses `if_arch`/`if_abi` ... `elseif_arch`/`elseif_abi` ... `else` ... `end` inside portable blocks.
// Enforces exhaustiveness over `avail_mask` and dry-run validates live counterpart native arms.
parse_native_arm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, avail @ abi.s2, covered @ abi.s3, cur_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prev_nat: u64, is_abi: u64, seen_else: u64, act_bit: u64, other_abi: u64, emit_act: u64, chk_oth: u64, line_pos: u64, tok_p: u64, kw_txt: u64, kw_line: u64, lntoks: u64, lpos: u64, depth: u64, next_eol: u64, dula: u64[7], ma: u64[7], lbuf_arr: u8[2560]), align 16
			ctx = a0
			mem64[stack + frame.is_abi] = a1
			line = a2
			avail = a3
			t0 = 0
			mem64[stack + frame.seen_else] = t0

			// Precompute active_bit and counterpart portable ABI
			t0 = mem64[state + sapphire.ST_ABI]
			match t0
				when sapphire.ABI_AAPCS64 then
					t1 = 1 << sapphire.ABI_AAPCS64
					a0 = sapphire.ABI_SYSV_X64
				when sapphire.ABI_DARWIN_A64 then
					t1 = 1 << sapphire.ABI_DARWIN_A64
					a0 = sapphire.ABI_SYSV_X64
				when sapphire.ABI_WIN64_A64 then
					t1 = 1 << sapphire.ABI_WIN64_A64
					a0 = sapphire.ABI_SYSV_X64
				when sapphire.ABI_DARWIN_X64 then
					t1 = 1 << sapphire.ABI_DARWIN_X64
					a0 = sapphire.ABI_AAPCS64
				when sapphire.ABI_WIN64_X64 then
					t1 = 1 << sapphire.ABI_WIN64_X64
					a0 = sapphire.ABI_AAPCS64
				else
					t1 = 1 << sapphire.ABI_SYSV_X64
					a0 = sapphire.ABI_AAPCS64
			end
			mem64[stack + frame.act_bit] = t1
			mem64[stack + frame.other_abi] = a0

			// Consume `if_arch` / `if_abi` and evaluate initial mask
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = mem64[stack + frame.is_abi]
			a2 = line
			invoke eval_native_arm_mask
			cur_mask = r0
			cur_mask &= avail
			covered = cur_mask
			a0 = ctx
			invoke ext_helpers.expect_eol

			.na_arm_loop:
			if cur_mask == 0 then
				goto .na_skip_arm
			end

			// Compute emit_act and chk_oth for this live arm
			t0 = cur_mask
			t1 = mem64[stack + frame.act_bit]
			t0 &= t1
			mem64[stack + frame.emit_act] = t0
			t1 = ~t1
			t0 = cur_mask
			t0 &= t1
			mem64[stack + frame.chk_oth] = t0

			// ---- Live native arm (active and/or counterpart portable target) ----
			t0 = mem64[ctx + ext.EC_NATIVE]
			mem64[stack + frame.prev_nat] = t0
			t0 = 1
			mem64[ctx + ext.EC_NATIVE] = t0

			.na_act_lp:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .na_act_eof
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .na_act_eof
			end
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .na_act_lp
			end

			.na_act_lbls:
			a0 = ctx
			invoke ext_helpers.cur_tok
			mem64[stack + frame.tok_p] = r0
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_IDENT then
				goto .na_lbl_pk
			end
			if t0 ~= sapphire.TOK_DOT_IDENT then
				goto .na_act_stmt
			end
			.na_lbl_pk:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .na_act_stmt
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COLON then
				goto .na_act_stmt
			end
			a0 = ctx
			a1 = 2
			invoke ext_helpers.adv
			t0 = mem64[stack + frame.emit_act]
			if t0 == 0 then
				goto .na_act_lbls
			end
			a1 = mem64[stack + frame.tok_p]
			addr_stack @a0, frame.dula
			t0 = mem64[a1 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_DOT_IDENT then
				t1 = 1
			else
				t1 = 0
			end
			mem64[a0 + core.DULA_IS_LOCAL] = t1
			t0 = mem64[a1 + sapphire.TK_TEXT]
			mem64[a0 + core.DULA_NAME] = t0
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + core.DULA_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			mem64[a0 + core.DULA_SCOPE_PTR] = t0
			t0 = mem64[ctx + ext.EC_BITS]
			mem64[a0 + core.DULA_BITS] = t0
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + core.DULA_FILE] = t0
			t0 = mem64[a1 + sapphire.TK_LINE]
			mem64[a0 + core.DULA_LINE] = t0
			invoke core.define_user_label
			goto .na_act_lbls

			.na_act_stmt:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .na_act_eof
			end
			mem64[stack + frame.tok_p] = r0
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .na_act_eof
			end
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .na_act_lp
			end
			if t0 ~= sapphire.TOK_IDENT then
				a1 = mem64[r0 + sapphire.TK_LINE]
				a0 = ctx
				addr.near @a2, ext.ext_m_bad_st
				invoke ext_helpers.err
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .na_act_lp
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.kw_txt] = t0
			t0 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.kw_line] = t0

			// Check arm terminators: end, else, elseif_arch, elseif_abi
			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_end
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.prev_nat]
				mem64[ctx + ext.EC_NATIVE] = t0
				goto .na_on_end
			end
			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_else
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.prev_nat]
				mem64[ctx + ext.EC_NATIVE] = t0
				goto .na_on_else
			end
			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_eif_arch
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.prev_nat]
				mem64[ctx + ext.EC_NATIVE] = t0
				t0 = 0
				mem64[stack + frame.is_abi] = t0
				goto .na_on_eif
			end
			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_eif_abi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.prev_nat]
				mem64[ctx + ext.EC_NATIVE] = t0
				t0 = 1
				mem64[stack + frame.is_abi] = t0
				goto .na_on_eif
			end

			// Nested if_arch / if_abi inside native arm (narrows avail_mask to cur_mask)
			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_if_arch
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 0
				a2 = mem64[stack + frame.kw_line]
				a3 = cur_mask
				invoke parse_native_arm
				goto .na_act_lp
			end
			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_if_abi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = ctx
				a1 = 1
				a2 = mem64[stack + frame.kw_line]
				a3 = cur_mask
				invoke parse_native_arm
				goto .na_act_lp
			end

			// Reject directives inside native arm
			a0 = mem64[stack + frame.kw_txt]
			invoke core.is_directive
			if r0 ~= 0 then
				a0 = ctx
				a1 = mem64[stack + frame.kw_line]
				addr.near @a2, ext.ext_m_dir
				invoke ext_helpers.err
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .na_act_lp
			end

			// Counterpart-only live arm: dry-run validate @alias and native ISA syntax
			t0 = mem64[stack + frame.emit_act]
			if t0 == 0 then
				a0 = ctx
				a1 = mem64[stack + frame.other_abi]
				a2 = mem64[stack + frame.kw_line]
				invoke dry_run_native_line
				goto .na_act_lp
			end

			// Active native instruction with token-level @name / @name:32 resolution
			t0 = 0
			mem64[ctx + ext.EC_ALIAS_REFS] = t0
			mem64[ctx + ext.EC_ALIAS_FIRST] = t0
			t0 = mem64[ctx + ext.EC_POS_PTR]
			t1 = mem64[t0]
			mem64[stack + frame.line_pos] = t1
			addr_stack @a1, frame.lbuf_arr
			a0 = ctx
			a2 = 64
			a3 = mem64[stack + frame.kw_line]
			invoke resolve_at_line
			if r0 <s 0 then
				goto .na_act_lp
			end
			mem64[stack + frame.lntoks] = r0

			// Try mechanical expansions (movi/addr/ldsym) first
			t0 = 0
			mem64[stack + frame.lpos] = t0
			addr_stack @a0, frame.ma
			addr_stack @t0, frame.lbuf_arr
			mem64[a0 + frames.MA_TOKS] = t0
			t0 = mem64[stack + frame.lntoks]
			mem64[a0 + frames.MA_NTOKS] = t0
			addr_stack @t0, frame.lpos
			mem64[a0 + frames.MA_POS_PTR] = t0
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + frames.MA_FILE] = t0
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + frames.MA_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[a0 + frames.MA_SCOPE] = t0
			t0 = mem64[ctx + ext.EC_BITS]
			mem64[a0 + frames.MA_BITS] = t0
			invoke frames.try_expand_mech_insn
			if r0 ~= 0 then
				goto .na_after_emit
			end

			// Parse native x86-64 or AArch64 instruction
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				addr_stack @a0, frame.lbuf_arr
				a1 = mem64[stack + frame.lntoks]
				addr_stack @a2, frame.lpos
				a3 = mem64[ctx + ext.EC_FILE]
				a4 = mem64[ctx + ext.EC_BITS]
				invoke x86_enc.parse_insn
			else
				addr_stack @a0, frame.lbuf_arr
				a1 = mem64[stack + frame.lntoks]
				addr_stack @a2, frame.lpos
				a3 = mem64[ctx + ext.EC_FILE]
				invoke a64_enc.parse_insn
			end
			if r0 == 0 then
				goto .na_after_emit
			end
			mem64[stack + frame.tok_p] = r0
			addr_stack @a0, frame.lbuf_arr
			a1 = mem64[stack + frame.lntoks]
			addr_stack @a2, frame.lpos
			a3 = mem64[ctx + ext.EC_FILE]
			invoke core.expect_eol
			// Emit with SN_SUGAR = 3 (native-arm inside portable block: shown in --expand, checked by pin-clobber)
			a0 = ctx
			a1 = mem64[stack + frame.tok_p]
			a2 = mem64[stack + frame.kw_line]
			invoke ext_emit.emit_stmt
			invoke core.cur_stmt_count
			if r0 >s 0 then
				a0 := r0
				a0 -= 1
				invoke core.cur_stmt_ptr
				t0 = 3
				mem16[r0 + sapphire.SN_SUGAR] = t0:32
				t1 = mem64[stack + frame.is_abi]
				if t1 ~= 0 then
					t0 = mem64[r0 + sapphire.SN_FLAGS]
					t0 |= sapphire.SNF_ABI_GUARDED
					mem64[r0 + sapphire.SN_FLAGS] = t0
				end
			end
			.na_after_emit:
			t0 = mem64[stack + frame.chk_oth]
			if t0 ~= 0 then
				t0 = mem64[ctx + ext.EC_POS_PTR]
				t1 = mem64[t0]
				mem64[stack + frame.lpos] = t1
				t1 = mem64[stack + frame.line_pos]
				mem64[t0] = t1
				a0 = ctx
				a1 = mem64[stack + frame.other_abi]
				a2 = mem64[stack + frame.kw_line]
				invoke dry_run_native_line
				t0 = mem64[ctx + ext.EC_POS_PTR]
				t1 = mem64[stack + frame.lpos]
				mem64[t0] = t1
			end
			goto .na_act_lp

			.na_act_eof:
			t0 = mem64[stack + frame.prev_nat]
			mem64[ctx + ext.EC_NATIVE] = t0
			goto .na_eof

			// ---- Dead native arm (no portable profile can reach: skip without validating) ----
			.na_skip_arm:
			t0 = 0
			mem64[stack + frame.depth] = t0
			.na_sk_lp:
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .na_eof
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .na_eof
			end
			if t0 == sapphire.TOK_NEWLINE then
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				goto .na_sk_lp
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .na_sk_line
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.kw_txt] = t0
			t0 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.kw_line] = t0

			a0 = ctx
			a1 = 1
			invoke ext_helpers.peek_tok
			a0 := r0
			invoke ext_helpers.is_eol
			mem64[stack + frame.next_eol] = r0

			t0 = mem64[stack + frame.depth]
			if t0 == 0 then
				if r0 ~= 0 then
					a0 = mem64[stack + frame.kw_txt]
					addr.near @a1, ext.ext_kw_end
					invoke sys.streq
					if r0 ~= 0 then
						goto .na_on_end
					end
					a0 = mem64[stack + frame.kw_txt]
					addr.near @a1, ext.ext_kw_else
					invoke sys.streq
					if r0 ~= 0 then
						goto .na_on_else
					end
				end
				a0 = mem64[stack + frame.kw_txt]
				addr.near @a1, ext.ext_kw_eif_arch
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = 0
					mem64[stack + frame.is_abi] = t0
					goto .na_on_eif
				end
				a0 = mem64[stack + frame.kw_txt]
				addr.near @a1, ext.ext_kw_eif_abi
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.is_abi] = t0
					goto .na_on_eif
				end
			else
				if r0 ~= 0 then
					a0 = mem64[stack + frame.kw_txt]
					addr.near @a1, ext.ext_kw_end
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.depth]
						t0 -= 1
						mem64[stack + frame.depth] = t0
						goto .na_sk_line
					end
				end
			end

			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_if_arch
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .na_sk_inc
			end
			a0 = mem64[stack + frame.kw_txt]
			addr.near @a1, ext.ext_kw_if_abi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .na_sk_inc
			end
			a0 = mem64[stack + frame.kw_txt]
			a1 = mem64[stack + frame.next_eol]
			invoke core_decl.is_end_closed_opener
			if r0 ~= 0 then
				.na_sk_inc:
				t0 = mem64[stack + frame.depth]
				t0 += 1
				mem64[stack + frame.depth] = t0
			end
			.na_sk_line:
			a0 = ctx
			invoke ext_helpers.skip_eol
			goto .na_sk_lp

			// ---- Arm transitions ----
			.na_on_eif:
			t0 = mem64[stack + frame.seen_else]
			if t0 ~= 0 then
				a0 = ctx
				a1 = mem64[stack + frame.kw_line]
				addr.near @a2, ext.ext_m_na_eif
				invoke ext_helpers.err
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .na_arm_loop
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = mem64[stack + frame.is_abi]
			a2 = mem64[stack + frame.kw_line]
			invoke eval_native_arm_mask
			cur_mask = r0
			cur_mask &= avail
			t0 = covered
			t0 = ~t0
			cur_mask &= t0
			covered |= cur_mask
			a0 = ctx
			invoke ext_helpers.expect_eol
			goto .na_arm_loop

			.na_on_else:
			t0 = mem64[stack + frame.seen_else]
			if t0 ~= 0 then
				a0 = ctx
				a1 = mem64[stack + frame.kw_line]
				addr.near @a2, ext.ext_m_na_else
				invoke ext_helpers.err
				a0 = ctx
				invoke ext_helpers.skip_eol
				goto .na_arm_loop
			end
			t0 = 1
			mem64[stack + frame.seen_else] = t0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol
			t0 = covered
			t0 = ~t0
			cur_mask = avail
			cur_mask &= t0
			covered |= cur_mask
			goto .na_arm_loop

			.na_on_end:
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol
			// Exhaustiveness invariant: every profile in avail must be covered
			t0 = covered
			t0 = ~t0
			t0 &= avail
			if t0 ~= 0 then
				a0 = ctx
				a1 = line
				t1 = (1 << sapphire.ABI_AAPCS64) | (1 << sapphire.ABI_DARWIN_A64) | (1 << sapphire.ABI_WIN64_A64)
				t0 &= t1
				if t0 ~= 0 then
					addr.near @a2, ext.ext_m_na_nonex_a64
				else
					addr.near @a2, ext.ext_m_na_nonex_x64
				end
				invoke ext_helpers.err
			end
			goto .na_ret

			.na_eof:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_eof
			invoke ext_helpers.err
			.na_ret:
		end
		ret
	end

// parse_port_frame(a0=ctx, a1=line)
// Parses `frame [save ...] [locals(...)] [outargs ...] [align 16] ... end` inside `do portable`.
// Reuses existing `frames.parse_open_portable` / `frames.emit_epilogue` recipes.
parse_port_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, fr @ abi.s2, stop_r @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(poa: u64[11]), align 16
			ctx = a0
			line = a1

			t0 = mem64[ctx + ext.EC_FRAME]
			if t0 ~= 0 then
				goto .pf_nest
			end
			t0 = mem64[state + sapphire.ST_ACT_FRAME]
			if t0 ~= 0 then
				goto .pf_nest
			end

			a1 = 1
			invoke ext_helpers.adv

			a0 = frames.FR_SIZE
			invoke sys.alloc
			fr = r0

			addr_stack @a0, frame.poa
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[a0 + frames.POA_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[a0 + frames.POA_SCOPE] = t0
			t0 = mem64[ctx + ext.EC_BITS]
			mem64[a0 + frames.POA_BITS] = t0
			t0 = mem64[ctx + ext.EC_TOKS]
			mem64[a0 + frames.POA_TOKS] = t0
			t0 = mem64[ctx + ext.EC_NTOKS]
			mem64[a0 + frames.POA_NTOKS] = t0
			t0 = mem64[ctx + ext.EC_POS_PTR]
			mem64[a0 + frames.POA_POS_PTR] = t0
			t0 = mem64[ctx + ext.EC_FILE]
			mem64[a0 + frames.POA_FILE] = t0
			mem64[a0 + frames.POA_KW_LINE] = line
			t0 = 0
			mem64[a0 + frames.POA_COND_DEPTH] = t0
			mem64[a0 + frames.POA_OUT_FR] = fr
			invoke frames.parse_open_portable
			if r0 == 0 then
				goto .pf_ret
			end

			mem64[ctx + ext.EC_FRAME] = fr
			a0 = ctx
			invoke ext_helpers.push_scope
			t0 = 0
			mem64[ctx + ext.EC_LAST_TERM] = t0
			a0 = ctx
			a1 = ext.STOP_END
			invoke ext_cf.parse_block
			stop_r = r0
			a0 = ctx
			invoke ext_helpers.pop_scope

			if stop_r == ext.STOP_END then
				a0 = mem64[ctx + ext.EC_MOD]
				a1 = mem64[ctx + ext.EC_SCOPE_PTR]
				a1 = mem64[a1]
				a2 = mem64[ctx + ext.EC_BITS]
				a3 = fr
				a4 = mem64[ctx + ext.EC_FILE]
				a5 = mem64[ctx + ext.EC_END_LINE]
				invoke frames.emit_epilogue
			end
			invoke debug_info.pop_frame_exp
			t0 = 0
			mem64[fr + frames.FR_ACTIVE] = t0
			mem64[state + sapphire.ST_ACT_FRAME] = t0
			mem64[ctx + ext.EC_FRAME] = t0
			mem64[ctx + ext.EC_LAST_TERM] = t0
			goto .pf_ret

			.pf_nest:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_port_fnest
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.pf_ret:
		end
		ret
	end

// parse_port_at_reg(a0=ctx, a1=line) -> r0=rnum (0..30) or -1 on error
// Parses a 64-bit portable `@alias` operand (rejects physical registers and `:32`).
parse_port_at_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, tok @ abi.s2, at_or_reg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			line = a1
			invoke ext_helpers.cur_tok
			tok = r0
			if tok == 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_exp_at_reg
				invoke ext_helpers.err
				r0 = -1
				goto .par_ret
			end
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_AT then
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[tok + sapphire.TK_TEXT]
					invoke is_any_arch_reg
					if r0 ~= 0 then
						goto .par_err_phys_tok
					end
				end
				a0 = ctx
				a1 = mem64[tok + sapphire.TK_LINE]
				addr.near @a2, ext.ext_m_exp_at_reg
				invoke ext_helpers.err
				r0 = -1
				goto .par_ret
			end

			at_or_reg = mem64[tok + sapphire.TK_LINE]
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			tok = r0
			if tok == 0 then
				goto .par_err_bad_at
			end
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .par_err_bad_at
			end
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_TEXT]
			mem64[ctx + ext.EC_LAST_AT] = a1
			invoke ext_helpers.find_alias
			if r0 <s 0 then
				a0 = mem64[tok + sapphire.TK_TEXT]
				invoke is_any_arch_reg
				if r0 ~= 0 then
					goto .par_err_phys_tok
				end
				a0 = ctx
				a1 = at_or_reg
				addr.near @a2, ext.ext_m_unk_alias
				invoke ext_helpers.err
				r0 = -1
				goto .par_ret
			end
			at_or_reg = r0
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			tok = r0
			if tok ~= 0 then
				t0 = mem64[tok + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COLON then
					a0 = ctx
					a1 = mem64[tok + sapphire.TK_LINE]
					addr.near @a2, ext.ext_m_at_64
					invoke ext_helpers.err
					r0 = -1
					goto .par_ret
				end
			end
			r0 = at_or_reg
			goto .par_ret

			.par_err_phys_tok:
			a0 = ctx
			a1 = mem64[tok + sapphire.TK_LINE]
			addr.near @a2, ext.ext_m_port_phys
			invoke ext_helpers.err
			r0 = -1
			goto .par_ret
			.par_err_bad_at:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_at
			invoke ext_helpers.err
			r0 = -1
			.par_ret:
		end
		ret
	end

// parse_port_addr_near(a0=ctx, a1=line, a2=mode)
// mode=0: `addr.near @d, sym`            -> A64 `adr Xd, sym` | x86-64 `lea d, [rel sym]`
// mode=1: `addr @d, sym`                 -> A64 `adrp Xd, sym; add Xd, Xd, lo12(sym)/(sym&0xfff)` | x86-64 `lea d, [rel sym]`
// mode=2: `addr.page` / `addr.far @d, sym` -> same wide ±4 GiB lowering as mode=1
parse_port_addr_near:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, dst @ abi.s2, sym_e @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mode: u64, tmp_e: u64), align 16
			ctx = a0
			line = a1
			mem64[stack + frame.mode] = a2
			if a2 == 1 then
				a1 = 1
			else
				a1 = 3
			end
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke parse_port_at_reg
			if r0 <s 0 then
				goto .an_fail
			end
			dst = r0
			a0 = ctx
			a1 = mem64[ctx + ext.EC_LAST_AT]
			a2 = line
			invoke ext_alias.al_write
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .an_err_comma
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .an_err_comma
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .an_err_sym
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				goto .an_err_sym
			end
			if t0 == sapphire.TOK_EOF then
				goto .an_err_sym
			end
			if t0 == sapphire.TOK_IDENT then
				insn = r0
				a0 = mem64[insn + sapphire.TK_TEXT]
				invoke is_any_arch_reg
				if r0 ~= 0 then
					a0 = ctx
					a1 = mem64[insn + sapphire.TK_LINE]
					addr.near @a2, ext.ext_m_port_phys
					invoke ext_helpers.err
					goto .an_fail
				end
			end
			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .an_fail
			end
			sym_e = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				// x86-64: lea d, [rel sym]
				a0 = ctx
				addr.near @a1, ext.ext_mn_lea
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = dst
				a3 = line
				invoke ext_emit.xop_reg
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				t0 = x86_enc.XOP_MEM
				mem8[a0 + x86_enc.XO_KIND] = t0:32
				mem64[a0 + x86_enc.XO_LINE] = line
				t0 = -1
				mem8[a0 + x86_enc.XO_RCLS] = t0:32
				t0 = x86_enc.XAM_REL
				mem8[a0 + x86_enc.XO_RNUM] = t0:32
				t0 = 1
				mem8[a0 + x86_enc.XO_SCALE] = t0:32
				mem64[a0 + x86_enc.XO_DISP] = sym_e
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				t0 = mem64[stack + frame.mode]
				if t0 == 0 then
					// Mach-O ARM64 has no ADR_PREL_LO21 relocation; widen addr.near to adrp+add under --emit obj.
					a0 = mem64[state + sapphire.ST_OUT_FMT]
					if a0 == sapphire.FMT_OBJECT then
						a0 = mem64[state + sapphire.ST_ABI]
						if a0 == sapphire.ABI_DARWIN_A64 then
							t0 = 1
						end
					end
				end
				if t0 == 0 then
					// AArch64 addr.near: adr Xd, sym (±1 MiB)
					a0 = ctx
					addr.near @a1, ext.ext_mn_adr
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					insn = r0
					a0 = insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = dst
					a3 = line
					invoke ext_emit.aop_reg
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = sym_e
					a2 = line
					invoke ext_emit.aop_imm
					a0 = ctx
					a1 = insn
					a2 = line
					invoke ext_emit.emit_stmt
				else
					// AArch64 wide addr / addr.page / addr.far (±4 GiB, preserves flags):
					//   1. adrp Xd, sym
					//   2. add  Xd, Xd, lo12(sym)   [ELF64 obj]  |  add Xd, Xd, ((sym) & 0xfff)  [flat bin]
					a0 = ctx
					addr.near @a1, ext.ext_mn_adrp
					a2 = 2
					a3 = line
					invoke ext_emit.alloc_a64
					insn = r0
					a0 = insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = dst
					a3 = line
					invoke ext_emit.aop_reg
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = sym_e
					a2 = line
					invoke ext_emit.aop_imm
					a0 = ctx
					a1 = insn
					a2 = line
					invoke ext_emit.emit_stmt

					t0 = mem64[state + sapphire.ST_OUT_FMT]
					if t0 == sapphire.FMT_OBJECT then
						a0 = sapphire.EXPR_RELOC
						a1 = line
						a2 = mem64[ctx + ext.EC_FILE]
						invoke expr.make_node
						t0 = sapphire.RELOC_OP_LO12
						mem32[r0 + sapphire.EX_OP] = t0:32
						mem64[r0 + sapphire.EX_A] = sym_e
						mem64[stack + frame.tmp_e] = r0
					else
						a0 = sapphire.EXPR_INT
						a1 = line
						a2 = mem64[ctx + ext.EC_FILE]
						invoke expr.make_node
						t0 = 0xfff
						mem64[r0 + sapphire.EX_LO] = t0
						t0 = 0
						mem64[r0 + sapphire.EX_HI] = t0
						mem64[stack + frame.tmp_e] = r0
						a0 = sapphire.EXPR_BINARY
						a1 = line
						a2 = mem64[ctx + ext.EC_FILE]
						invoke expr.make_node
						t0 = sapphire.TOK_AMP
						mem32[r0 + sapphire.EX_OP] = t0:32
						mem64[r0 + sapphire.EX_A] = sym_e
						t0 = mem64[stack + frame.tmp_e]
						mem64[r0 + sapphire.EX_B] = t0
						mem64[stack + frame.tmp_e] = r0
					end

					a0 = ctx
					addr.near @a1, ext.ext_mn_add
					a2 = 3
					a3 = line
					invoke ext_emit.alloc_a64
					insn = r0
					a0 = insn
					a0 += a64_enc.AI_OPS
					a1 = a64_enc.RCLS_X
					a2 = dst
					a3 = line
					invoke ext_emit.aop_reg
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
					a1 = a64_enc.RCLS_X
					a2 = dst
					a3 = line
					invoke ext_emit.aop_reg
					a0 = insn
					a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
					a1 = mem64[stack + frame.tmp_e]
					a2 = line
					invoke ext_emit.aop_imm
					a0 = ctx
					a1 = insn
					a2 = line
					invoke ext_emit.emit_stmt
				end
			end
			goto .an_ret
			.an_err_comma:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_an_comma
			invoke ext_helpers.err
			goto .an_fail
			.an_err_sym:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_an_sym
			invoke ext_helpers.err
			.an_fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.an_ret:
		end
		ret
	end

// parse_port_addr_stack(a0=ctx, a1=line)
// `addr_stack @d, frame.<slot>[+const]` -> A64 `add Xd, sp, off` (or 2-insn split >4095B) | x86-64 `lea d, [rsp + off]`
parse_port_addr_stack:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, dst @ abi.s2, off_e @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pca: ext.PortCheckArgs, ma: ext.ExtMemArgs, lim: u64, hi_e: u64, lo_e: u64), align 16
			ctx = a0
			line = a1
			a1 = 1
			invoke ext_helpers.adv
			t0 = mem64[ctx + ext.EC_FRAME]
			if t0 == 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_as_frame
				invoke ext_helpers.err
				goto .as_fail
			end
			a0 = ctx
			a1 = line
			invoke parse_port_at_reg
			if r0 <s 0 then
				goto .as_fail
			end
			dst = r0
			a0 = ctx
			a1 = mem64[ctx + ext.EC_LAST_AT]
			a2 = line
			invoke ext_alias.al_write
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .as_err_comma
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .as_err_comma
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = mem64[ctx + ext.EC_TOKS]
			a1 = mem64[ctx + ext.EC_NTOKS]
			a2 = mem64[ctx + ext.EC_POS_PTR]
			a3 = mem64[ctx + ext.EC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .as_fail
			end
			off_e = r0
			a0 = ctx
			invoke ext_helpers.expect_eol
			t0 = mem64[ctx + ext.EC_FRAME]
			t1 = mem64[t0 + frames.FR_OUTARGS_SZ]
			a1 = mem64[t0 + frames.FR_LOCALS_SZ]
			t1 += a1
			mem64[stack + frame.lim] = t1
			a1 = mem64[t0 + frames.FR_WIN64_SHADOW]
			addr_stack @a0, frame.pca
			mem64[a0 + ext.PCA_CTX] = ctx
			t0 = ext.PCHK_K_ASTK
			mem64[a0 + ext.PCA_KIND] = t0
			mem64[a0 + ext.PCA_EXPR] = off_e
			t0 = 0
			mem64[a0 + ext.PCA_SLOT] = t0
			mem64[a0 + ext.PCA_AUX1] = a1
			mem64[a0 + ext.PCA_AUX2] = t1
			mem64[a0 + ext.PCA_LINE] = line
			invoke record_port_check
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				// x86-64: lea d, [rsp + off]
				a0 = ctx
				addr.near @a1, ext.ext_mn_lea
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = dst
				a3 = line
				invoke ext_emit.xop_reg
				addr_stack @a1, frame.ma
				mem64[a1 + ext.EMA_CTX] = ctx
				t0 = 0
				mem64[a1 + ext.EMA_WIDTH] = t0
				t0 = 4
				mem64[a1 + ext.EMA_BASE] = t0
				mem64[a1 + ext.EMA_LINE] = line
				mem64[a1 + ext.EMA_OFF_EXPR] = off_e
				t0 = -1
				mem64[a1 + ext.EMA_IDX_REG] = t0
				t0 = 1
				mem64[a1 + ext.EMA_SCALE_SIGN] = t0
				a0 = insn
				a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
				invoke ext_emit.xop_mem
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				// AArch64: single `add Xd, sp, off` when encodable in 1 insn,
				// else 2-insn `add Xd, sp, #(off & 0xFFF000); add Xd, Xd, #(off & 0xFFF)` (0..16 MiB - 1).
				t0 = mem64[stack + frame.lim]
				if t0 <=u 4095 then
					goto .as_a64_single
				end
				a0 = ctx
				a1 = off_e
				invoke ext_helpers.try_eval_port_int_quiet
				if a2 ~= 0 then
					if a1 == 0 then
						if r0 >=s 0 then
							t0 = r0
							if t0 <=u 4095 then
								goto .as_a64_single
							end
							t1 = t0
							t1 &= 0xFFF
							if t1 == 0 then
								t1 = t0
								t1 >>= 12
								if t1 <=u 4095 then
									goto .as_a64_single
								end
							end
							mem64[stack + frame.lim] = t0
							movi @a0, 0xFFF000
							a0 &= t0
							a1 = 0
							a2 = line
							a3 = mem64[ctx + ext.EC_FILE]
							invoke expr.make_int
							mem64[stack + frame.hi_e] = r0
							a0 = mem64[stack + frame.lim]
							a0 &= 0xFFF
							a1 = 0
							a2 = line
							a3 = mem64[ctx + ext.EC_FILE]
							invoke expr.make_int
							mem64[stack + frame.lo_e] = r0
							goto .as_a64_pair
						end
					end
				end
				// Forward constant inside >4095B frame: split expression `(off & 0xFFF000)` + `(off & 0xFFF)`
				movi @a0, 0xFFF000
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				mem64[stack + frame.lim] = r0
				a0 = sapphire.EXPR_BINARY
				a1 = line
				a2 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_node
				t0 = sapphire.TOK_AMP
				mem32[r0 + sapphire.EX_OP] = t0:32
				mem64[r0 + sapphire.EX_A] = off_e
				t1 = mem64[stack + frame.lim]
				mem64[r0 + sapphire.EX_B] = t1
				mem64[stack + frame.hi_e] = r0

				a0 = 0xFFF
				a1 = 0
				a2 = line
				a3 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_int
				mem64[stack + frame.lim] = r0
				a0 = sapphire.EXPR_BINARY
				a1 = line
				a2 = mem64[ctx + ext.EC_FILE]
				invoke expr.make_node
				t0 = sapphire.TOK_AMP
				mem32[r0 + sapphire.EX_OP] = t0:32
				mem64[r0 + sapphire.EX_A] = off_e
				t1 = mem64[stack + frame.lim]
				mem64[r0 + sapphire.EX_B] = t1
				mem64[stack + frame.lo_e] = r0

				.as_a64_pair:
				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_SP
				a2 = 31
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = mem64[stack + frame.hi_e]
				a2 = line
				invoke ext_emit.aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt

				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = mem64[stack + frame.lo_e]
				a2 = line
				invoke ext_emit.aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
				goto .as_ret

				.as_a64_single:
				// AArch64: add Xd, sp, off
				a0 = ctx
				addr.near @a1, ext.ext_mn_add
				a2 = 3
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = dst
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_SP
				a2 = 31
				a3 = line
				invoke ext_emit.aop_reg
				a0 = insn
				a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
				a1 = off_e
				a2 = line
				invoke ext_emit.aop_imm
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			end
			goto .as_ret
			.as_err_comma:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_as_comma
			invoke ext_helpers.err
			.as_fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.as_ret:
		end
		ret
	end

// parse_port_tail_invoke(a0=ctx, a1=line)
// `tail_invoke label` -> A64 `b label` | x86-64 `jmp label` (only outside `frame`)
parse_port_tail_invoke:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, tgt @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx = a0
			line = a1
			t0 = mem64[ctx + ext.EC_FRAME]
			if t0 ~= 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_port_tinv_fr
				invoke ext_helpers.err
				goto .ti_fail
			end
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke ext_stmt.parse_label_target
			if r0 == 0 then
				goto .ti_fail
			end
			tgt = r0
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 ~= 0 then
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_LPAREN then
					a0 = ctx
					a1 = tgt
					a2 = 1
					a3 = line
					invoke ext_ergo2.parse_invoke_args
					if r0 == 0 then
						goto .ti_fail
					end
				end
			end
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = tgt
			a2 = line
			invoke ext_emit.emit_jump_expr
			t0 = 1
			mem64[ctx + ext.EC_LAST_TERM] = t0
			a0 = ctx
			a1 = tgt
			a2 = line
			a3 = 1
			invoke ext_alias.al_check_invoke
			goto .ti_ret
			.ti_fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ti_ret:
		end
		ret
	end

// parse_port_invoke_ind(a0=ctx, a1=is_tail, a2=line)
// `invoke_ind @r` -> A64 `blr Xr` | x86-64 `call r`
// `tail_invoke_ind @r` -> A64 `br Xr` | x86-64 `jmp r` (only outside `frame`)
parse_port_invoke_ind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, is_tail @ abi.s1, line @ abi.s2, rnum @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			is_tail = a1
			line = a2
			if is_tail == 0 then
				t0 = mem64[ctx + ext.EC_FRAME]
				if t0 ~= 0 then
					t0 = mem64[t0 + frames.FR_CALL_ALIGN]
					if t0 == 0 then
						a0 = ctx
						a1 = line
						addr.near @a2, ext.ext_m_port_ind_al
						invoke ext_helpers.err
						goto .ii_fail
					end
				end
			else
				t0 = mem64[ctx + ext.EC_FRAME]
				if t0 ~= 0 then
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_port_tind_fr
					invoke ext_helpers.err
					goto .ii_fail
				end
			end
			a0 = ctx
			a1 = 1
			invoke ext_helpers.adv
			a0 = ctx
			a1 = line
			invoke parse_port_at_reg
			if r0 <s 0 then
				goto .ii_fail
			end
			rnum = r0
			a0 = ctx
			a1 = mem64[ctx + ext.EC_LAST_AT]
			a2 = line
			invoke ext_alias.al_read
			if is_tail ~= 0 then
				t0 = 64
				mem64[ctx + ext.EC_AL_MASK] = t0
			else
				a0 = ctx
				invoke ext_alias.al_clear
			end
			a0 = ctx
			invoke ext_helpers.expect_eol
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if is_tail ~= 0 then
					addr.near @a1, ext.ext_mn_jmp
				else
					addr.near @a1, ext.ext_mn_call
				end
				a0 = ctx
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				a1 = x86_enc.XR_GP64
				a2 = rnum
				a3 = line
				invoke ext_emit.xop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				if is_tail ~= 0 then
					addr.near @a1, ext.ext_mn_br
				else
					addr.near @a1, ext.ext_mn_blr
				end
				a0 = ctx
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				a1 = a64_enc.RCLS_X
				a2 = rnum
				a3 = line
				invoke ext_emit.aop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			end
			if is_tail ~= 0 then
				t0 = 1
				mem64[ctx + ext.EC_LAST_TERM] = t0
			end
			goto .ii_ret
			.ii_fail:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ii_ret:
		end
		ret
	end

// parse_port_barrier(a0=ctx, a1=line)
// `barrier.r`  -> x86: `lfence` | A64: `dmb ishld`
// `barrier.w`  -> x86: `sfence` | A64: `dmb ishst`
// `barrier.rw` -> x86: `mfence` | A64: `dmb ish`
// `barrier.io` -> x86: `mfence` | A64: `dsb sy`
parse_port_barrier:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, kind @ abi.s2, suf @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			line = a1
			a0 = ctx
			a1 = 2
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .err_bar
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_bar
			end
			suf = mem64[r0 + sapphire.TK_TEXT]
			a0 = suf
			addr.near @a1, ext.ext_kw_bar_r
			invoke sys.streq
			if r0 ~= 0 then
				kind = 0
				goto .bar_ok
			end
			a0 = suf
			addr.near @a1, ext.ext_kw_bar_w
			invoke sys.streq
			if r0 ~= 0 then
				kind = 1
				goto .bar_ok
			end
			a0 = suf
			addr.near @a1, ext.ext_kw_bar_rw
			invoke sys.streq
			if r0 ~= 0 then
				kind = 2
				goto .bar_ok
			end
			a0 = suf
			addr.near @a1, ext.ext_kw_bar_io
			invoke sys.streq
			if r0 ~= 0 then
				kind = 3
				goto .bar_ok
			end
			goto .err_bar

			.bar_ok:
			a0 = ctx
			a1 = 3
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.expect_eol

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				if kind == 0 then
					addr.near @a1, ext.ext_mn_lfence
				elseif kind == 1 then
					addr.near @a1, ext.ext_mn_sfence
				else
					addr.near @a1, ext.ext_mn_mfence
				end
				a0 = ctx
				a2 = 0
				a3 = line
				invoke ext_emit.alloc_x86
				a1 := r0
				a0 = ctx
				a2 = line
				invoke ext_emit.emit_stmt
			else
				if kind == 3 then
					addr.near @a1, ext.ext_mn_dsb
				else
					addr.near @a1, ext.ext_mn_dmb
				end
				a0 = ctx
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				t0 = ext.EXT_A64_AOP_BARRIER
				mem16[a0 + a64_enc.AO_KIND] = t0:32
				mem64[a0 + a64_enc.AO_LINE] = line
				if kind == 0 then
					addr.near @t0, ext.ext_s_ishld
				elseif kind == 1 then
					addr.near @t0, ext.ext_s_ishst
				elseif kind == 2 then
					addr.near @t0, ext.ext_s_ish
				else
					addr.near @t0, ext.ext_s_sy
				end
				mem64[a0 + a64_enc.AO_B] = t0
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			end
			goto .ret

			.err_bar:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_bar
			invoke ext_helpers.err
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
		end
		ret
	end

// parse_port_cache(a0=ctx, a1=line)
// `cache.clean [@]p`       -> x86: `clflush [p]` | A64: `dc cvac, Xp`
// `cache.clean_inval [@]p` -> x86: `clflush [p]` | A64: `dc civac, Xp`
parse_port_cache:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, line @ abi.s1, kind @ abi.s2, rnum @ abi.s3, insn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rname: u64), align 16
			ctx = a0
			line = a1
			a0 = ctx
			a1 = 2
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				goto .err_cache
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .err_cache
			end
			insn = mem64[r0 + sapphire.TK_TEXT]
			a0 = insn
			addr.near @a1, ext.ext_kw_clean
			invoke sys.streq
			if r0 ~= 0 then
				kind = 0
				goto .cache_op
			end
			a0 = insn
			addr.near @a1, ext.ext_kw_clean_inval
			invoke sys.streq
			if r0 ~= 0 then
				kind = 1
				goto .cache_op
			end
			goto .err_cache

			.cache_op:
			a0 = ctx
			a1 = 3
			invoke ext_helpers.adv
			a0 = ctx
			invoke ext_helpers.cur_tok
			if r0 == 0 then
				goto .err_cache
			end
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_AT then
				a0 = ctx
				a1 = line
				invoke parse_port_at_reg
				if r0 <s 0 then
					goto .fail_skip
				end
				rnum = r0
				t0 = mem64[ctx + ext.EC_LAST_AT]
				mem64[stack + frame.rname] = t0
			elseif t0 == sapphire.TOK_IDENT then
				t0 = mem64[r0 + sapphire.TK_TEXT]
				mem64[stack + frame.rname] = t0
				a0 = ctx
				a1 = t0
				invoke ext_alias.resolve_reg
				if r0 <s 0 then
					a0 = ctx
					a1 = mem64[stack + frame.rname]
					a2 = line
					invoke ext_alias.check_unmapped_pin
					if r0 ~= 0 then
						goto .fail_skip
					end
					a0 = mem64[stack + frame.rname]
					invoke is_any_arch_reg
					if r0 ~= 0 then
						a0 = ctx
						a1 = line
						addr.near @a2, ext.ext_m_port_phys
						invoke ext_helpers.err
						goto .fail_skip
					end
					a0 = ctx
					a1 = line
					addr.near @a2, ext.ext_m_unk_alias
					invoke ext_helpers.err
					goto .fail_skip
				end
				rnum = r0
				a0 = ctx
				a1 = 1
				invoke ext_helpers.adv
				a0 = ctx
				invoke ext_helpers.cur_tok
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_COLON then
						a0 = ctx
						a1 = line
						addr.near @a2, ext.ext_m_at_64
						invoke ext_helpers.err
						goto .fail_skip
					end
				end
			else
				goto .err_cache
			end
			a0 = ctx
			invoke ext_helpers.expect_eol
			a0 = ctx
			a1 = mem64[stack + frame.rname]
			a2 = line
			invoke ext_alias.al_read

			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				a0 = ctx
				addr.near @a1, ext.ext_mn_clflush
				a2 = 1
				a3 = line
				invoke ext_emit.alloc_x86
				insn = r0
				a0 = insn
				a0 += x86_enc.XI_OPS
				t0 = x86_enc.XOP_MEM
				mem8[a0 + x86_enc.XO_KIND] = t0:32
				mem64[a0 + x86_enc.XO_LINE] = line
				t0 = 0
				mem8[a0 + x86_enc.XO_SZHINT] = t0:32
				mem8[a0 + x86_enc.XO_RNUM] = t0:32
				mem64[a0 + x86_enc.XO_DISP] = t0
				t0 = -1
				mem8[a0 + x86_enc.XO_RCLS] = t0:32
				t0 = x86_enc.XR_GP64
				mem64[a0 + x86_enc.XO_BASE_CLS] = t0
				mem64[a0 + x86_enc.XO_BASE_NUM] = rnum
				t0 = 1
				mem8[a0 + x86_enc.XO_SCALE] = t0:32
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			else
				a0 = ctx
				addr.near @a1, ext.ext_mn_dc
				a2 = 2
				a3 = line
				invoke ext_emit.alloc_a64
				insn = r0
				a0 = insn
				a0 += a64_enc.AI_OPS
				t0 = ext.EXT_A64_AOP_BARRIER
				mem16[a0 + a64_enc.AO_KIND] = t0:32
				mem64[a0 + a64_enc.AO_LINE] = line
				if kind == 0 then
					addr.near @t0, ext.ext_s_cvac
				else
					addr.near @t0, ext.ext_s_civac
				end
				mem64[a0 + a64_enc.AO_B] = t0
				a0 = insn
				a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
				a1 = a64_enc.RCLS_X
				a2 = rnum
				a3 = line
				invoke ext_emit.aop_reg
				a0 = ctx
				a1 = insn
				a2 = line
				invoke ext_emit.emit_stmt
			end
			goto .ret

			.err_cache:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_cache
			invoke ext_helpers.err
			.fail_skip:
			a0 = ctx
			invoke ext_helpers.skip_eol
			.ret:
		end
		ret
	end

