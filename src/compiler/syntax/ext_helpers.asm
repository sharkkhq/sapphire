// Portable contracts

contract cur_tok
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract peek_tok
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract is_eol
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract adv
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract skip_eol
	inputs    abi.arg0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, flags
	stack_max 96
	stack_net 0
end
contract push_scope
	inputs    abi.arg0
	clobbers  abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract pop_scope
	inputs    abi.arg0
	clobbers  abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract push_loop
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract pop_loop
	inputs    abi.arg0
	clobbers  abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract is_syntax_word
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 64
	stack_net 0
end
contract parse_elig_reg
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end
contract other_port_abi
	inputs    state
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract active_port_mask
	inputs    state
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract a64_mem_disp_ok
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract is_mech_kw
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 64
	stack_net 0
end
contract find_alias
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end
contract fill_all_port_abis
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract find_alias_for_abi
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract try_eval_port_int_quiet
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract expect_eol
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract err
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

align 4
// ---- Small Helpers ----

// cur_tok(a0=ctx) -> r0=Tok* (or 0 if at/past end)
cur_tok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		a1 = mem64[a0 + ext.EC_POS_PTR]
		a1 = mem64[a1]
		a2 = mem64[a0 + ext.EC_NTOKS]
		if a1 >=s a2 then
			r0 = 0
			ret
		end
		a0 = mem64[a0 + ext.EC_TOKS]
		tail_invoke lexer.tok_ptr
	end

// peek_tok(a0=ctx, a1=delta) -> r0=Tok* (or 0)
peek_tok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		a2 = mem64[a0 + ext.EC_POS_PTR]
		a2 = mem64[a2]
		a1 += a2
		a2 = mem64[a0 + ext.EC_NTOKS]
		if a1 >=s a2 then
			r0 = 0
			ret
		end
		a0 = mem64[a0 + ext.EC_TOKS]
		tail_invoke lexer.tok_ptr
	end

// is_eol_tok(a0=Tok*) -> r0=1 if NULL/NEWLINE/EOF else 0
is_eol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		if a0 == 0 then
			r0 = 1
			ret
		end
		a1 = mem64[a0 + sapphire.TK_KIND]
		if a1 == sapphire.TOK_NEWLINE then
			r0 = 1
			ret
		end
		if a1 == sapphire.TOK_EOF then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

// advance(a0=ctx, a1=n)
adv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a2 = mem64[a0 + ext.EC_POS_PTR]
		a3 = mem64[a2]
		a3 += a1
		mem64[a2] = a3
		ret
	end

// skip_eol(a0=ctx)
skip_eol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = mem64[a0 + ext.EC_POS_PTR]
		a1 = mem64[a0 + ext.EC_NTOKS]
		a0 = mem64[a0 + ext.EC_TOKS]
		tail_invoke core.skip_eol
	end

// expect_eol(a0=ctx)
expect_eol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a3 = mem64[a0 + ext.EC_FILE]
		a2 = mem64[a0 + ext.EC_POS_PTR]
		a1 = mem64[a0 + ext.EC_NTOKS]
		a0 = mem64[a0 + ext.EC_TOKS]
		tail_invoke core.expect_eol
	end

// err(a0=ctx, a1=line, a2=msg)
err:
	do
		let a0 @ abi.arg0
		a0 = mem64[a0 + ext.EC_FILE]
		tail_invoke sys.diag_err
	end

// push_scope(a0=ctx)
push_scope:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a1 = mem64[a0 + ext.EC_MARK_LEN]
		if a1 <s ext.EXT_MAX_DEPTH then
			a2 = mem64[a0 + ext.EC_MARKS]
			a3 = mem64[a0 + ext.EC_ALIAS_LEN]
			mem64[a2 + a1 * 8] = a3
			a1 += 1
			mem64[a0 + ext.EC_MARK_LEN] = a1
		end
		ret
	end

// pop_scope(a0=ctx)
pop_scope:
	do
		let a0 @ abi.arg0, n @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		n = mem64[a0 + ext.EC_MARK_LEN]
		if n ~= 0 then
			n -= 1
			mem64[a0 + ext.EC_MARK_LEN] = n
			a2 = mem64[a0 + ext.EC_MARKS]
			a3 = mem64[a2 + n * 8]
			mem64[a0 + ext.EC_ALIAS_LEN] = a3
		end
		ret
	end

// push_loop(a0=ctx, a1=break_sym, a2=cont_sym)
push_loop:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, t0 @ abi.t0
		a3 = mem64[a0 + ext.EC_LOOP_LEN]
		if a3 <s ext.EXT_MAX_DEPTH then
			a4 = mem64[a0 + ext.EC_LOOPS]
			t0 = a3
			t0 <<= 4
			a4 += t0
			mem64[a4] = a1
			mem64[a4 + 8] = a2
			a3 += 1
			mem64[a0 + ext.EC_LOOP_LEN] = a3
		end
		ret
	end

// pop_loop(a0=ctx)
pop_loop:
	do
		let a0 @ abi.arg0, n @ abi.arg3
		n = mem64[a0 + ext.EC_LOOP_LEN]
		if n ~= 0 then
			n -= 1
			mem64[a0 + ext.EC_LOOP_LEN] = n
		end
		ret
	end

// ---- Syntax Word, Register, and Alias Helpers ----

// is_syntax_word(a0=name) -> r0=1/0 (case-sensitive)
is_syntax_word:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let name @ abi.s0, tbl @ abi.s1, base @ abi.s2
		a1:32 = mem8[a0]
		a1 -= 'a'
		if a1 >u 25 then
			r0 = 0
			ret
		end
		addr.near @a2, ext.ext_sw_buckets
		a1 <<= 3
		a1 = mem64[a2 + a1]
		if a1 == 0 then
			r0 = 0
			ret
		end
		a1 += a2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			name = a0
			tbl = a1
			base = a2
			a1 = mem64[tbl]
			while a1 ~= 0 do
				a1 += base
				a0 = name
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				tbl += 8
				a1 = mem64[tbl]
			end
			r0 = 0
			.ret:
		end
		ret
	end

// parse_eligible_reg(a0=name) -> r0=reg_num (0..15 / 0..30) or -1
parse_elig_reg:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, align 16
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_AARCH64 then
				invoke x86_enc.parse_reg
				if r0 == x86_enc.XR_GP64 then
					if r1 ~= 4 then
						r0 = r1
						goto .ret
					end
				end
			else
				invoke a64_enc.parse_reg
				if r0 == a64_enc.RCLS_X then
					if r1 ~= 31 then
						r0 = r1
						goto .ret
					end
				end
			end
			r0 = -1
			.ret:
		end
		ret
	end

// other_port_abi() -> r0 = counterpart portable ABI (x64 <-> aarch64)
other_port_abi:
	do
		let t0 @ abi.t0, r0 @ abi.ret0
		t0 = mem64[state + sapphire.ST_ARCH]
		if t0 == sapphire.ARCH_AARCH64 then
			r0 = sapphire.ABI_SYSV_X64
		else
			r0 = sapphire.ABI_AAPCS64
		end
		ret
	end

// active_port_mask() -> r0 = (1 << active_port_a64) | (1 << active_port_x64)
active_port_mask:
	do
		let t0 @ abi.t0, r0 @ abi.ret0
		t0 = mem64[state + sapphire.ST_ABI]
		match t0
			when sapphire.ABI_DARWIN_A64 then
				r0 = (1 << sapphire.ABI_DARWIN_A64) | (1 << sapphire.ABI_SYSV_X64)
			when sapphire.ABI_WIN64_A64 then
				r0 = (1 << sapphire.ABI_WIN64_A64) | (1 << sapphire.ABI_SYSV_X64)
			when sapphire.ABI_DARWIN_X64 then
				r0 = (1 << sapphire.ABI_AAPCS64) | (1 << sapphire.ABI_DARWIN_X64)
			when sapphire.ABI_WIN64_X64 then
				r0 = (1 << sapphire.ABI_AAPCS64) | (1 << sapphire.ABI_WIN64_X64)
			else
				r0 = ext.EXT_PORT_MASK
		end
		ret
	end

// a64_mem_disp_ok(a0=lo, a1=hi, a2=access_bytes(1|2|4|8)) -> r0=1 if fits x64 disp32 AND A64 ldr/ldur
a64_mem_disp_ok:
	do
		let lo @ abi.arg0, hi @ abi.arg1, ab @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if hi == 0 then
			if lo <s 0 then
				r0 = 0
				ret
			end
		else
			t0 = -1
			if hi ~= t0 then
				r0 = 0
				ret
			end
			if lo >=s 0 then
				r0 = 0
				ret
			end
		end
		t0 = sext32(lo)
		if t0 ~= lo then
			r0 = 0
			ret
		end
		t0 = -256
		if lo >=s t0 then
			if lo <=s 255 then
				r0 = 1
				ret
			end
		end
		if lo <s 0 then
			r0 = 0
			ret
		end
		t0 = ab
		t0 -= 1
		t1 = lo
		t1 &= t0
		if t1 ~= 0 then
			r0 = 0
			ret
		end
		t1 = 4095
		t1 *= ab
		if lo <=u t1 then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

// is_mech_kw(a0=kw) -> r0=1 if movi/addr/ldsym/sys_trap else 0
is_mech_kw:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let kw @ abi.s0
		frame save abi.lr, abi.s0, align 16
			kw = a0
			addr.near @a1, ext.ext_kw_movi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = kw
			addr.near @a1, ext.ext_kw_addr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = kw
			addr.near @a1, ext.ext_kw_ldsym
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .yes
			end
			a0 = kw
			addr.near @a1, ext.ext_kw_sys_trap
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .yes
			end
			r0 = 0
			goto .done
			.yes:
			r0 = 1
			.done:
		end
		ret
	end

// find_alias(a0=ctx, a1=name) -> r0=reg_num or -1, r1=reg_other or -1
find_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		// Zero-frame leaf fast path: empty tables or exact interned-pointer hit without x86 WNAME tracking
		a2 = mem64[a0 + ext.EC_ALIAS_LEN]
		if a2 == 0 then
			t0 = mem64[a0 + ext.EC_PORTABLE]
			if t0 == 0 then
				r0 = -1
				r1 = -1
				ret
			end
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_PIN_LEN]
				if t0 == 0 then
					r0 = -1
					r1 = -1
					ret
				end
			end
		else
			t0 = mem64[a0 + ext.EC_AL_WNAME]
			a3 = 0
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_X86 then
					t0 = mem64[a0 + ext.EC_AT_ABI]
					if t0 == 0 then
						a3 = 1
					end
				end
			end
			if a3 == 0 then
				a3 = mem64[a0 + ext.EC_ALIASES]
				repeat
					a2 -= 1
					a4 = a2
					a4 <<= 5
					a4 += a3
					t0 = mem64[a4]
					if t0 == a1 then
						r0 = mem64[a4 + 8]
						r1 = mem64[a4 + 16]
						ret
					end
				until a2 == 0
			end
		end
		let ctx @ abi.s0, name @ abi.s1, idx @ abi.s2, aliases @ abi.s3, ch0 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			name = a1
			ch0:32 = mem8[name]
			idx = mem64[ctx + ext.EC_ALIAS_LEN]
			aliases = mem64[ctx + ext.EC_ALIASES]
			if idx ~= 0 then
				repeat
					idx -= 1
					t0 = idx
					t0 <<= 5
					t0 += aliases
					a1 = mem64[t0]
					if a1 == name then
						goto .fa_found
					end
					t1:32 = mem8[a1]
					if t1:32 == ch0:32 then
						a0 = name
						invoke sys.streq
						if r0 ~= 0 then
							t0 = idx
							t0 <<= 5
							t0 += aliases
							goto .fa_found
						end
					end
				until idx == 0
			end
			goto .fa_chk_pin

			.fa_found:
			aliases = t0
			r0 = mem64[aliases + 8]
			r1 = mem64[aliases + 16]
			// Preserve source operand identity before lowering. The CFG supplies
			// the actual ISA read/write effects, including implicit operands.
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .ret
			end
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 ~= sapphire.ARCH_X86 then
				goto .ret
			end
			t0 = mem64[ctx + ext.EC_AT_ABI]
			if t0 ~= 0 then
				goto .ret
			end
			if r0 <u 16 then
				// Both the high result and an input can occupy RDX. A read
				// through ret1 explicitly requests the new result of MUL/DIV.
				if r0 == 2 then
					t0 = mem64[aliases + 24]
					if t0 ~= 0 then
						t0 = mem8[t0]
						t0 |= 32
						if t0 == 'r' then
							goto .ret
						end
					end
				end
				t0 = r0
				t0 <<= 2
				addr.near @t1, ext.ext_bit32_tbl
				t0 = mem32[t1 + t0]
				t1 = mem64[ctx + ext.EC_ALIAS_REFS]
				t1 |= t0
				mem64[ctx + ext.EC_ALIAS_REFS] = t1
			end
			goto .ret

			.fa_chk_pin:
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = name
				invoke core_abi.pin_find
				if r0 ~= 0 then
					idx = r0
					a0 := r0
					invoke core_abi.pin_active_reg
					if r0 >=s 0 then
						aliases = r0
						invoke other_port_abi
						t0 = r0
						t0 -= 1
						t0 <<= 3
						t0 += core_abi.PIN_REGS
						t1 = mem64[idx + t0]
						if t1 >=s 0 then
							r0 = aliases
							r1 = t1
							goto .ret
						end
					end
				end
			end
			r0 = -1
			r1 = -1
			.ret:
		end
		ret
	end

// The profile registry defines portable eligibility for the whole compiler.
fill_all_port_abis:
	do
		let active @ abi.arg1
		active = mem64[state + sapphire.ST_ABI]
		tail_invoke sapphire.portable_profiles
	end

// find_alias_for_abi(a0=ctx, a1=name, a2=prof) -> r0=reg_num or -1
find_alias_for_abi:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, name @ abi.s1, prof @ abi.s2, idx @ abi.s3, aliases @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			name = a1
			prof = a2
			idx = mem64[ctx + ext.EC_ALIAS_LEN]
			aliases = mem64[ctx + ext.EC_ALIASES]
			if idx ~= 0 then
				repeat
					idx -= 1
					t0 = idx
					t0 <<= 5
					t0 += aliases
					a1 = mem64[t0]
					a0 = name
					invoke sys.streq
					if r0 ~= 0 then
						t0 = idx
						t0 <<= 5
						t0 += aliases
						a1 = mem64[t0 + 24]
						if a1 ~= 0 then
							t1 = mem64[state + sapphire.ST_ABI]
							if prof ~= t1 then
								a0 = prof
								invoke core_abi.abi_resolve_role_for
								if r0 == 1 then
									r0 = a1
								else
									r0 = -1
								end
								goto .fafa_ret
							end
						end
						r0 = mem64[t0 + 8]
						goto .fafa_ret
					end
				until idx == 0
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = name
				invoke core_abi.pin_find
				if r0 ~= 0 then
					idx = r0
					if prof >=s 1 then
						if prof <=s sapphire.ABI_COUNT then
							a0 = idx
							invoke core_abi.pin_active_reg
							if r0 >=s 0 then
								invoke other_port_abi
								t0 = r0
								t0 -= 1
								t0 <<= 3
								t0 += core_abi.PIN_REGS
								t1 = mem64[idx + t0]
								if t1 >=s 0 then
									t0 = prof
									t0 -= 1
									t0 <<= 3
									t0 += core_abi.PIN_REGS
									r0 = mem64[idx + t0]
									if r0 >=s 0 then
										goto .fafa_ret
									end
								end
							end
						end
					end
				end
			end
			r0 = -1
			.fafa_ret:
		end
		ret
	end

// try_eval_port_int_quiet(a0=ctx, a1=expr) -> r0=lo, a1=hi, a2=ok(1/0)
// Matches C17 asm_try_eval_port_int_quiet: evaluates label-independent constant integer quietly.
try_eval_port_int_quiet:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let ctx @ abi.s0, ex @ abi.s1, ec @ abi.s2, dq @ abi.s3, reg @ abi.s4
		assert_distinct r0, a1, a2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			ex = a1
			if ex == 0 then
				r0 = 0
				a1 = 0
				a2 = 0
				goto .tpi_ret
			end
			t0:32 = mem32[ex + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_INT then
				r0 = mem64[ex + sapphire.EX_LO]
				a1 = mem64[ex + sapphire.EX_HI]
				a2 = 1
				goto .tpi_ret
			end
			ec = mem64[state + sapphire.ST_ERR_COUNT]
			dq = mem64[state + sapphire.ST_DIAG_QUIET]
			reg = mem64[state + sapphire.ST_EVAL_REGION]
			t0 = mem64[ctx + ext.EC_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[ctx + ext.EC_SCOPE_PTR]
			t0 = mem64[t0]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[ctx + ext.EC_FRAME]
			if t0 ~= 0 then
				t0 = mem64[t0 + frames.FR_ID]
			end
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			t0 = -1
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			t0 = 0
			mem64[state + sapphire.ST_LAYOUT_ONLY] = t0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			t0 = 1
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			t0 = -1
			t0 >>= 1
			mem64[state + sapphire.ST_MAX_ORD] = t0
			invoke core.reset_const_caches
			a0 = ex
			invoke expr.eval
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			mem64[state + sapphire.ST_DOLLAR_INV] = t0
			mem64[state + sapphire.ST_DIAG_QUIET] = dq
			mem64[state + sapphire.ST_EVAL_REGION] = reg
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 == ec then
				if a3 ~= 0 then
					t0 = a2
					t0 &= sapphire.EVF_UNRES | sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
					if t0 == 0 then
						a2 = 1
						goto .tpi_ret
					end
				end
			end
			mem64[state + sapphire.ST_ERR_COUNT] = ec
			r0 = 0
			a1 = 0
			a2 = 0
			.tpi_ret:
		end
		ret
	end

