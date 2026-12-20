// Sapphire Advisor — Idiomatic Style & Linter Engine (Phase 3 / Milestone B)
// Portable dual-arch (`sysv_x64`, `aapcs64`, `darwin_a64`), single-tab indented.
//
// Tier-1 auto-fixable rules (`--fix`):
//   1. redundant-bits64         2. redundant-sys-trap-guard   3. contract-volatile-gp
//   4. dead-import              5. relative-package-import    6. hydro-annotation-drift
//   7. tail-jump-alias
// Tier-2 suggestion rules (`prefix-stutter` auto-fixable under `--fix --unsafe`):
//   8. prefix-stutter           9. c-ism-naming              10. posix-cruft
//  11. std-pin-safety          12. match-opportunity         13. enum-opportunity
//  14. manual-prologue         15. manual-iat-table

// ============================================================================
// Portable Contracts
// ============================================================================

contract is_word_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract is_word_cont
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract sb_bytes
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract tok_ieq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstr_has_ipfx
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstr_ends_with
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract span_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract hydro_name_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract trim_code_span
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract build_trimmed_lines
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract next_tok_span
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract parse_int_span
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract line_off_start
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract line_off_next
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract rule_active
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract emit_finding
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract emit_edit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract is_exported_sym
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract is_reserved_ident
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract check_redundant_bits64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_redundant_sys_trap
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_contract_volatile_gp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract alias_used_in_src
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract check_dead_import
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_relative_pkg_import
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract check_hydro_drift
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_hydro_zero_hash
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_tail_jump_alias
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract push_rename_edits
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_symbol_rules
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract check_pin_safety
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_match_opportunity
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_enum_opportunity
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_manual_prologue
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_manual_iat
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract check_win64_shadow_rsp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_dead_frame_slots
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract check_abi_div_clobber
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1216
	stack_net 0
end

contract run_lint
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1472
	stack_net 0
end

// ============================================================================
// Lexical & Span Helpers
// ============================================================================

align 4
// is_word_start(arg0=chr) -> ret0=1/0 ([A-Za-z_])
is_word_start:
	do
		let chr @ abi.arg0, res @ abi.ret0
		if chr >=u 'a' then
			if chr <=u 'z' then
				res = 1
				ret
			end
		end
		if chr >=u 'A' then
			if chr <=u 'Z' then
				res = 1
				ret
			end
		end
		if chr == '_' then
			res = 1
			ret
		end
		res = 0
		ret
	end

align 4
// is_word_cont(arg0=chr) -> ret0=1/0 ([A-Za-z0-9_])
is_word_cont:
	do
		let chr @ abi.arg0, res @ abi.ret0
		if chr >=u '0' then
			if chr <=u '9' then
				res = 1
				ret
			end
		end
		if chr >=u 'a' then
			if chr <=u 'z' then
				res = 1
				ret
			end
		end
		if chr >=u 'A' then
			if chr <=u 'Z' then
				res = 1
				ret
			end
		end
		if chr == '_' then
			res = 1
			ret
		end
		res = 0
		ret
	end

align 4
// sb_bytes(arg0=ptr, arg1=len) — appends `len` bytes from `ptr` to arena string builder
sb_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let ptr @ abi.s0, n @ abi.s1, k @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ptr = a0
			n = a1
			k = 0
			while k <u n do
				a0 = mem8[ptr + k]
				invoke advise.sb_ch
				k += 1
			end
		end
		ret
	end

align 4
// tok_ieq(arg0=ptr, arg1=len, arg2=cstr) -> ret0=1/0 (case-insensitive)
tok_ieq:
	do
		let p @ abi.arg0, n @ abi.arg1, kw @ abi.arg2
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if p == 0 then
			res = 0
			ret
		end
		while n ~= 0 do
			c1 = mem8[p]
			c2 = mem8[kw]
			if c2 == 0 then
				res = 0
				ret
			end
			if c1 >=u 'A' then
				if c1 <=u 'Z' then
					c1 += 32
				end
			end
			if c2 >=u 'A' then
				if c2 <=u 'Z' then
					c2 += 32
				end
			end
			if c1 ~= c2 then
				res = 0
				ret
			end
			p += 1
			kw += 1
			n -= 1
		end
		c2 = mem8[kw]
		if c2 == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

align 4
// cstr_has_ipfx(arg0=s, arg1=pfx) -> ret0=1/0 (case-insensitive prefix)
cstr_has_ipfx:
	do
		let s @ abi.arg0, pfx @ abi.arg1
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if s == 0 then
			res = 0
			ret
		end
		if pfx == 0 then
			res = 0
			ret
		end
		c2 = mem8[pfx]
		while c2 ~= 0 do
			c1 = mem8[s]
			if c1 == 0 then
				res = 0
				ret
			end
			if c1 >=u 'A' then
				if c1 <=u 'Z' then
					c1 += 32
				end
			end
			if c2 >=u 'A' then
				if c2 <=u 'Z' then
					c2 += 32
				end
			end
			if c1 ~= c2 then
				res = 0
				ret
			end
			s += 1
			pfx += 1
			c2 = mem8[pfx]
		end
		res = 1
		ret
	end

align 4
// cstr_ends_with(arg0=s, arg1=suf) -> ret0=1/0
cstr_ends_with:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0, suf @ abi.s1, slen @ abi.s2, suflen @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s = a0
			suf = a1
			if s == 0 then
				r0 = 0
			elseif suf == 0 then
				r0 = 0
			else
				a0 = s
				invoke sys.strlen
				slen = r0
				a0 = suf
				invoke sys.strlen
				suflen = r0
				if slen <u suflen then
					r0 = 0
				else
					a0 = s
					a0 += slen
					a0 -= suflen
					a1 = suf
					invoke sys.streq
				end
			end
		end
		ret
	end

align 4
// span_eq(arg0=p1, arg1=n1, arg2=p2, arg3=n2) -> ret0=1/0
span_eq:
	do
		let p1 @ abi.arg0, n1 @ abi.arg1, p2 @ abi.arg2, n2 @ abi.arg3
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if n1 ~= n2 then
			res = 0
			ret
		end
		while n1 ~= 0 do
			c1 = mem8[p1]
			c2 = mem8[p2]
			if c1 ~= c2 then
				res = 0
				ret
			end
			p1 += 1
			p2 += 1
			n1 -= 1
		end
		res = 1
		ret
	end

align 4
// hydro_name_eq(arg0=hp, arg1=hn, arg2=cp, arg3=cn) -> ret0=1/0
// Matches Hydro annotation name against contract name where '.' matches '__'.
hydro_name_eq:
	do
		let hp @ abi.arg0, hn @ abi.arg1, cp @ abi.arg2, cn @ abi.arg3
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		while hn ~= 0 do
			if cn == 0 then
				res = 0
				ret
			end
			c1 = mem8[hp]
			if c1 == '.' then
				if cn <u 2 then
					res = 0
					ret
				end
				c2 = mem8[cp]
				if c2 ~= '_' then
					res = 0
					ret
				end
				c2 = mem8[cp + 1]
				if c2 ~= '_' then
					res = 0
					ret
				end
				hp += 1
				hn -= 1
				cp += 2
				cn -= 2
			else
				c2 = mem8[cp]
				if c1 ~= c2 then
					res = 0
					ret
				end
				hp += 1
				hn -= 1
				cp += 1
				cn -= 1
			end
		end
		if cn ~= 0 then
			res = 0
			ret
		end
		res = 1
		ret
	end

align 4
// trim_code_span(arg0=line_ptr, arg1=line_len) -> ret0=trimmed_ptr, ret1=trimmed_len
// Strips leading whitespace, trailing `// ...` comment (outside quotes), and trailing ws/CR.
trim_code_span:
	do
		let ptr @ abi.arg0, len @ abi.arg1, pos @ abi.arg2, inq @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		// Skip leading ws
		while len ~= 0 do
			t0 = mem8[ptr]
			if t0 == ' ' then
				ptr += 1
				len -= 1
			elseif t0 == 9 then
				ptr += 1
				len -= 1
			else
				break
			end
		end
		// Find first `//` outside quotes
		pos = 0
		inq = 0
		while pos <u len do
			t0 = mem8[ptr + pos]
			if inq ~= 0 then
				if t0 == 92 then
					pos += 2
					continue
				end
				if t0 == inq then
					inq = 0
				end
				pos += 1
				continue
			end
			if t0 == '"' then
				inq = t0
				pos += 1
				continue
			end
			if t0 == 39 then
				inq = t0
				pos += 1
				continue
			end
			if t0 == '/' then
				t1 = pos
				t1 += 1
				if t1 <u len then
					t1 = mem8[ptr + t1]
					if t1 == '/' then
						len = pos
						break
					end
				end
			end
			pos += 1
		end
		// Strip trailing ws / CR
		while len ~= 0 do
			t0 = len
			t0 -= 1
			t0 = mem8[ptr + t0]
			if t0 == ' ' then
				len -= 1
			elseif t0 == 9 then
				len -= 1
			elseif t0 == 13 then
				len -= 1
			else
				break
			end
		end
		r0 := ptr
		r1 := len
		ret
	end

align 4
// build_trimmed_lines(arg0=lines, arg1=nlines) -> ret0=LineSpan* trimmed cache
// Tracks multi-line & inline /* ... */ block comments, // comments, and leading/trailing ws.
build_trimmed_lines:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lines @ abi.s0, nlines @ abi.s1, out @ abi.s2, i @ abi.s3, in_blk @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lptr: u64, llen: u64, cpos: u64), align 16
			lines = a0
			nlines = a1
			a0 = nlines
			a0 <<= 4
			if a0 == 0 then
				a0 = 16
			end
			invoke sys.alloc
			out = r0
			in_blk = 0
			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				a0 = mem64[t0 + advise_fix.LS_PTR]
				a1 = mem64[t0 + advise_fix.LS_LEN]

				// 1. If inside a multi-line /* ... */ block comment, scan for closing */
				if in_blk ~= 0 then
					a2 = 0
					while a2 <u a1 do
						t0 = mem8[a0 + a2]
						if t0 == '*' then
							t1 = a2
							t1 += 1
							if t1 <u a1 then
								t1 = mem8[a0 + t1]
								if t1 == '/' then
									a2 += 2
									a0 += a2
									a1 -= a2
									in_blk = 0
									break
								end
							end
						end
						a2 += 1
					end
					if in_blk ~= 0 then
						a1 = 0
						goto .btl_store
					end
				end

				// 2. Skip leading whitespace and any leading /* ... */ block comments
				.btl_lead:
				while a1 ~= 0 do
					t0 = mem8[a0]
					if t0 == ' ' then
						a0 += 1
						a1 -= 1
					elseif t0 == 9 then
						a0 += 1
						a1 -= 1
					else
						break
					end
				end
				if a1 >=u 2 then
					t0 = mem8[a0]
					if t0 == '/' then
						t1 = mem8[a0 + 1]
						if t1 == '*' then
							a2 = 2
							in_blk = 1
							while a2 <u a1 do
								t0 = mem8[a0 + a2]
								if t0 == '*' then
									t1 = a2
									t1 += 1
									if t1 <u a1 then
										t1 = mem8[a0 + t1]
										if t1 == '/' then
											a2 += 2
											a0 += a2
											a1 -= a2
											in_blk = 0
											goto .btl_lead
										end
									end
								end
								a2 += 1
							end
							a1 = 0
							goto .btl_store
						end
					end
				end

				// 3. Scan code for // or /* outside quotes
				a2 = 0
				a3 = 0
				while a2 <u a1 do
					t0 = mem8[a0 + a2]
					if a3 ~= 0 then
						if t0 == 92 then
							a2 += 2
							continue
						end
						if t0 == a3 then
							a3 = 0
						end
						a2 += 1
						continue
					end
					if t0 == '"' then
						a3 = t0
						a2 += 1
						continue
					end
					if t0 == 39 then
						a3 = t0
						a2 += 1
						continue
					end
					if t0 == '/' then
						t1 = a2
						t1 += 1
						if t1 <u a1 then
							t1 = mem8[a0 + t1]
							if t1 == '/' then
								a1 = a2
								break
							end
							if t1 == '*' then
								// Check if matching */ is followed by non-ws code on this same line
								t0 = a2
								a2 += 2
								in_blk = 1
								a3 = 0
								a4 = 0
								while a2 <u a1 do
									if in_blk ~= 0 then
										t1 = mem8[a0 + a2]
										if t1 == '*' then
											t1 = a2
											t1 += 1
											if t1 <u a1 then
												t1 = mem8[a0 + t1]
												if t1 == '/' then
													in_blk = 0
													a2 += 2
													continue
												end
											end
										end
										a2 += 1
									else
										t1 = mem8[a0 + a2]
										if t1 == ' ' then
											a2 += 1
											continue
										elseif t1 == 9 then
											a2 += 1
											continue
										elseif t1 == 13 then
											a2 += 1
											continue
										end
										if t1 == '/' then
											t1 = a2
											t1 += 1
											if t1 <u a1 then
												t1 = mem8[a0 + t1]
												if t1 == '/' then
													break
												end
												if t1 == '*' then
													in_blk = 1
													a2 += 2
													continue
												end
											end
										end
										a4 = 1
										break
									end
								end
								if a4 == 0 then
									// Fast path: no code follows /* ... */ on this line -> zero-alloc slice
									a1 = t0
									break
								end
								// Mid-line inline /* ... */ followed by code: build stripped copy replacing each /* ... */ with ' '
								mem64[stack + frame.lptr] = a0
								mem64[stack + frame.llen] = a1
								a0 = a1
								a0 += 1
								invoke sys.alloc
								a4 = r0
								a0 = mem64[stack + frame.lptr]
								a1 = mem64[stack + frame.llen]
								a2 = 0
								a5 = 0
								a3 = 0
								in_blk = 0
								while a2 <u a1 do
									if in_blk ~= 0 then
										t1 = mem8[a0 + a2]
										if t1 == '*' then
											t1 = a2
											t1 += 1
											if t1 <u a1 then
												t1 = mem8[a0 + t1]
												if t1 == '/' then
													in_blk = 0
													a2 += 2
													t0 = ' '
													mem8[a4 + a5] = t0:32
													a5 += 1
													continue
												end
											end
										end
										a2 += 1
									else
										t1 = mem8[a0 + a2]
										if a3 ~= 0 then
											if t1 == 92 then
												mem8[a4 + a5] = t1:32
												a5 += 1
												a2 += 1
												if a2 <u a1 then
													t1 = mem8[a0 + a2]
													mem8[a4 + a5] = t1:32
													a5 += 1
													a2 += 1
												end
												continue
											end
											if t1 == a3 then
												a3 = 0
											end
											mem8[a4 + a5] = t1:32
											a5 += 1
											a2 += 1
											continue
										end
										if t1 == '"' then
											a3 = t1
											mem8[a4 + a5] = t1:32
											a5 += 1
											a2 += 1
											continue
										end
										if t1 == 39 then
											a3 = t1
											mem8[a4 + a5] = t1:32
											a5 += 1
											a2 += 1
											continue
										end
										if t1 == '/' then
											t0 = a2
											t0 += 1
											if t0 <u a1 then
												t0 = mem8[a0 + t0]
												if t0 == '/' then
													break
												end
												if t0 == '*' then
													in_blk = 1
													a2 += 2
													continue
												end
											end
										end
										mem8[a4 + a5] = t1:32
										a5 += 1
										a2 += 1
									end
								end
								t0 = 0
								mem8[a4 + a5] = t0:32
								a0 = a4
								a1 = a5
								break
							end
						end
					end
					a2 += 1
				end

				// 4. Strip trailing ws / CR
				while a1 ~= 0 do
					t0 = a1
					t0 -= 1
					t0 = mem8[a0 + t0]
					if t0 == ' ' then
						a1 -= 1
					elseif t0 == 9 then
						a1 -= 1
					elseif t0 == 13 then
						a1 -= 1
					else
						break
					end
				end

				.btl_store:
				t0 = i
				t0 <<= 4
				t0 += out
				mem64[t0 + advise_fix.LS_PTR] = a0
				mem64[t0 + advise_fix.LS_LEN] = a1
				i += 1
			end
			r0 = out
		end
		ret
	end

align 4
// next_tok_span(arg0=ptr, arg1=len, arg2=pos) -> ret0=tok_ptr, ret1=tok_len, arg3=next_pos
// Reads next identifier (`[A-Za-z0-9_.]`), integer, quoted string, or 1-2 char operator (`==`).
next_tok_span:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ptr @ abi.s0, len @ abi.s1, pos @ abi.s2, start @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr = a0
			len = a1
			pos = a2
			while pos <u len do
				t0 = mem8[ptr + pos]
				if t0 == ' ' then
					pos += 1
				elseif t0 == 9 then
					pos += 1
				else
					break
				end
			end
			if pos >=u len then
				r0 = 0
				r1 = 0
				a3 = pos
				goto .nts_ret
			end
			start = pos
			t0 = mem8[ptr + pos]
			if t0 == '"' then
				pos += 1
				while pos <u len do
					t1 = mem8[ptr + pos]
					if t1 == 92 then
						pos += 2
						continue
					end
					pos += 1
					if t1 == '"' then
						break
					end
				end
				r0 = ptr
				r0 += start
				r1 = pos
				r1 -= start
				a3 = pos
				goto .nts_ret
			end
			a0 = t0
			invoke advise_fmt.is_ident_cont
			if r0 ~= 0 then
				pos += 1
				while pos <u len do
					a0 = mem8[ptr + pos]
					invoke advise_fmt.is_ident_cont
					if r0 == 0 then
						break
					end
					pos += 1
				end
				r0 = ptr
				r0 += start
				r1 = pos
				r1 -= start
				a3 = pos
				goto .nts_ret
			end
			// Check 2-char `==` or `:=`
			pos += 1
			if pos <u len then
				t1 = mem8[ptr + pos]
				if t0 == '=' then
					if t1 == '=' then
						pos += 1
					end
				elseif t0 == ':' then
					if t1 == '=' then
						pos += 1
					end
				end
			end
			r0 = ptr
			r0 += start
			r1 = pos
			r1 -= start
			a3 = pos
			.nts_ret:
		end
		ret
	end

align 4
// parse_int_span(arg0=ptr, arg1=len) -> ret0=val, ret1=ok(1/0)
// Parses non-negative decimal or 0x hex integer.
parse_int_span:
	do
		let ptr @ abi.arg0, len @ abi.arg1, pos @ abi.arg2, acc @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		if len == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		pos = 0
		acc = 0
		if len >=u 3 then
			t0 = mem8[ptr]
			t1 = mem8[ptr + 1]
			if t0 == '0' then
				if t1 == 'x' then
					pos = 2
				elseif t1 == 'X' then
					pos = 2
				end
			end
		end
		if pos == 2 then
			while pos <u len do
				t0 = mem8[ptr + pos]
				if t0 >=u '0' then
					if t0 <=u '9' then
						t0 -= '0'
					elseif t0 >=u 'a' then
						if t0 <=u 'f' then
							t0 -= 'a'
							t0 += 10
						else
							r0 = 0
							r1 = 0
							ret
						end
					elseif t0 >=u 'A' then
						if t0 <=u 'F' then
							t0 -= 'A'
							t0 += 10
						else
							r0 = 0
							r1 = 0
							ret
						end
					else
						r0 = 0
						r1 = 0
						ret
					end
				else
					r0 = 0
					r1 = 0
					ret
				end
				acc <<= 4
				acc += t0
				pos += 1
			end
			r0 = acc
			r1 = 1
			ret
		end
		while pos <u len do
			t0 = mem8[ptr + pos]
			if t0 <u '0' then
				r0 = 0
				r1 = 0
				ret
			end
			if t0 >u '9' then
				r0 = 0
				r1 = 0
				ret
			end
			t0 -= '0'
			t1 = acc
			t1 <<= 3
			acc <<= 1
			acc += t1
			acc += t0
			pos += 1
		end
		r0 = acc
		r1 = 1
		ret
	end

align 4
// line_off_start(arg0=src, arg1=lines, arg2=idx) -> ret0=byte_off
line_off_start:
	do
		let src @ abi.arg0, lines @ abi.arg1, idx @ abi.arg2, t0 @ abi.t0, res @ abi.ret0
		idx <<= 4
		lines += idx
		t0 = mem64[lines + advise_fix.LS_PTR]
		t0 -= src
		res := t0
		ret
	end

align 4
// line_off_next(arg0=src, arg1=slen, arg2=lines, arg3=idx) -> ret0=byte_off (after \n)
line_off_next:
	do
		let src @ abi.arg0, slen @ abi.arg1, lines @ abi.arg2, idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		idx <<= 4
		lines += idx
		t1 = mem64[lines + advise_fix.LS_PTR]
		t1 -= src
		t0 = mem64[lines + advise_fix.LS_LEN]
		t1 += t0
		if t1 <u slen then
			t0 = mem8[src + t1]
			if t0 == 10 then
				t1 += 1
			end
		end
		res := t1
		ret
	end

// ============================================================================
// Suppression, Finding, Edit & Symbol Query Helpers
// ============================================================================

align 4
// rule_active(arg0=rule_cstr, arg1=file_cstr, arg2=line_no) -> ret0=1 if active
rule_active:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let rule @ abi.s0, file @ abi.s1, lno @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			rule = a0
			file = a1
			lno = a2
			a0 = rule
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				r0 = 0
				goto .ra_ret
			end
			a0 = file
			a1 = lno
			a2 = rule
			invoke advise.is_suppressed_at
			if r0 ~= 0 then
				r0 = 0
				goto .ra_ret
			end
			r0 = 1
			.ra_ret:
		end
		ret
	end

align 4
// emit_finding(arg0=ctx, arg1=rule, arg2=file, arg3=line_no, arg4=msg, arg5=edit_tier)
// Skips emitting finding when --diff is active, or when --fix will auto-apply this edit_tier.
emit_finding:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0
		frame save abi.lr, abi.s0, locals(fd: u8[64]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t1 = t0
			t1 &= sapphire.ADVF_DIFF
			if t1 ~= 0 then
				goto .ef_ret
			end
			t1 = t0
			t1 &= sapphire.ADVF_FIX
			if t1 ~= 0 then
				if a5 == 1 then
					goto .ef_ret
				end
				if a5 == 2 then
					t1 = t0
					t1 &= sapphire.ADVF_UNSAFE
					if t1 ~= 0 then
						goto .ef_ret
					end
				end
			end
			addr_stack @t0, frame.fd
			mem64[t0 + advise.FD_RULE] = a1
			mem64[t0 + advise.FD_FILE] = a2
			mem64[t0 + advise.FD_LINE] = a3
			mem64[t0 + advise.FD_MSG] = a4
			mem64[t0 + advise.FD_ACT] = a1
			mem64[t0 + advise.FD_CAN] = a4
			addr.near @t1, ex_lint_evs
			mem64[t0 + advise.FD_EVS] = t1
			addr.near @t1, ex_lint_cs
			mem64[t0 + advise.FD_CS] = t1
			a0 = ctx
			a1 = t0
			invoke advise.push_finding_rec
			.ef_ret:
		end
		ret
	end

align 4
// emit_edit(arg0=ctx, arg1=file, arg2=start_off, arg3=end_off, arg4=rep_cstr, arg5=tier)
emit_edit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0
		frame save abi.lr, abi.s0, locals(fe: u8[48]), align 16
			ctx = a0
			addr_stack @t0, frame.fe
			mem64[t0 + advise_fix.FE_FILE] = a1
			mem64[t0 + advise_fix.FE_START_OFF] = a2
			mem64[t0 + advise_fix.FE_END_OFF] = a3
			mem64[t0 + advise_fix.FE_REP_PTR] = a4
			mem64[t0 + advise_fix.FE_TIER] = a5
			if a4 == 0 then
				r0 = 0
			else
				a0 = a4
				invoke sys.strlen
			end
			addr_stack @a1, frame.fe
			mem64[a1 + advise_fix.FE_REP_LEN] = r0
			a0 = ctx
			invoke advise_fix.push_edit
		end
		ret
	end

align 4
// is_exported_sym(arg0=mod_idx, arg1=name_cstr) -> ret0=1/0
// Matches direct exports and any exported alias resolving to the same canonical symbol.
is_exported_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let midx @ abi.s0, name @ abi.s1, idx @ abi.s2, lim @ abi.s3, arr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(target_sym: u64), align 16
			midx = a0
			name = a1
			arr = mem64[state + sapphire.ST_EXPORTS]
			lim = mem64[state + sapphire.ST_EXPORT_LEN]
			if arr == 0 then
				r0 = 0
				goto .ies_ret
			end
			if lim <=s 0 then
				r0 = 0
				goto .ies_ret
			end
			a0 = midx
			a1 = name
			invoke core.find_ordinary_sym
			if r0 >=s 0 then
				a0 := r0
				invoke core.resolve_alias_sym
			end
			mem64[stack + frame.target_sym] = r0
			idx = 0
			while idx <s lim do
				t0 = idx
				t1 = sapphire.ED_SIZE
				t0 *= t1
				t0 += arr
				a0 = mem64[t0 + sapphire.ED_NAME]
				if a0 ~= 0 then
					t1 = mem64[t0 + sapphire.ED_MOD]
					if t1 == midx then
						a1 = name
						invoke sys.streq
						if r0 ~= 0 then
							r0 = 1
							goto .ies_ret
						end
					end
					t1 = mem64[stack + frame.target_sym]
					if t1 >=s 0 then
						t0 = idx
						t1 = sapphire.ED_SIZE
						t0 *= t1
						t0 += arr
						a0 = mem64[t0 + sapphire.ED_MOD]
						a1 = mem64[t0 + sapphire.ED_NAME]
						invoke core.find_ordinary_sym
						if r0 >=s 0 then
							a0 := r0
							invoke core.resolve_alias_sym
							t1 = mem64[stack + frame.target_sym]
							if r0 == t1 then
								r0 = 1
								goto .ies_ret
							end
						end
					end
				end
				idx += 1
			end
			r0 = 0
			.ies_ret:
		end
		ret
	end

align 4
// is_reserved_ident(arg0=name_cstr) -> ret0=1 if reserved/directive/reg/syntax word
is_reserved_ident:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			name = a0
			invoke core.is_reserved
			if r0 ~= 0 then
				r0 = 1
				goto .iri_ret
			end
			a0 = name
			invoke core.is_directive
			if r0 ~= 0 then
				r0 = 1
				goto .iri_ret
			end
			a0 = name
			invoke ext.is_any_arch_reg
			if r0 ~= 0 then
				r0 = 1
				goto .iri_ret
			end
			a0 = name
			invoke ext.is_syntax_word
			if r0 ~= 0 then
				r0 = 1
				goto .iri_ret
			end
			// Guard common ISA mnemonics that cause ambiguity as bare labels/aliases
			a0 = name
			invoke sys.strlen
			a1 := r0
			a0 = name
			addr.near @a2, tbl_extra_res
			invoke advise_fmt.tok_in_tbl
			if r0 ~= 0 then
				r0 = 1
				goto .iri_ret
			end
			r0 = 0
			.iri_ret:
		end
		ret
	end

// ============================================================================
// Rule 1: redundant-bits64 (Tier 1)
// ============================================================================

align 4
// check_redundant_bits64(arg0=ctx, arg1=file, arg2=src, arg3=slen, arg4=lines, arg5=nlines)
check_redundant_bits64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, cptr: u64, clen: u64, pos: u64, soff: u64, eoff: u64), align 16
			ctx = a0
			file = a1
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3
			lines = a4
			nlines = a5

			i = 0
			while i <s nlines do
				t0 = i
				t0 += 2
				if t0 >=s nlines then
					break
				end

				// Line i: `if_arch x86`
				t0 = i
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_if_arch
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_x86
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				if r1 ~= 0 then
					i += 1
					continue
				end

				// Line i+1: `bits 64`
				t0 = i
				t0 += 1
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_bits
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_64
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				if r1 ~= 0 then
					i += 1
					continue
				end

				// Line i+2: `end`
				t0 = i
				t0 += 2
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				a0 := r0
				a1 := r1
				addr.near @a2, kw_end
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end

				// Matched!
				addr.near @a0, r_red_bits64
				a1 = file
				a2 = i
				a2 += 1
				invoke rule_active
				if r0 ~= 0 then
					a0 = mem64[stack + frame.src]
					a1 = lines
					a2 = i
					invoke line_off_start
					mem64[stack + frame.soff] = r0

					a0 = mem64[stack + frame.src]
					a1 = mem64[stack + frame.slen]
					a2 = lines
					a3 = i
					a3 += 2
					invoke line_off_next
					mem64[stack + frame.eoff] = r0

					a0 = ctx
					a1 = file
					a2 = mem64[stack + frame.soff]
					a3 = mem64[stack + frame.eoff]
					addr.near @a4, s_empty
					a5 = 1
					invoke emit_edit

					a0 = ctx
					addr.near @a1, r_red_bits64
					a2 = file
					a3 = i
					a3 += 1
					addr.near @a4, msg_red_bits64
					a5 = 1
					invoke emit_finding
				end
				i += 3
			end
		end
		ret
	end

// ============================================================================
// Rule 2: redundant-sys-trap-guard (Tier 1)
// ============================================================================

align 4
// check_redundant_sys_trap(arg0=ctx, arg1=file, arg2=src, arg3=slen, arg4=lines, arg5=nlines)
check_redundant_sys_trap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, cptr: u64, clen: u64, pos: u64, arch1: u64, arg1_p: u64, arg1_n: u64, soff: u64, eoff: u64, sbp: u64, ws_p: u64, ws_n: u64), align 16
			ctx = a0
			file = a1
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3
			lines = a4
			nlines = a5

			i = 0
			while i <s nlines do
				t0 = i
				t0 += 4
				if t0 >=s nlines then
					break
				end

				// Line i: `if_arch x86` or `if_arch aarch64`
				t0 = i
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_if_arch
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				t0 = 0
				a0 := r0
				a1 := r1
				addr.near @a2, kw_x86
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = 1
				else
					// Re-check aarch64
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = 7
					invoke next_tok_span
					a0 := r0
					a1 := r1
					addr.near @a2, kw_aarch64
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t0 = 2
					else
						t0 = 0
					end
				end
				if t0 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.arch1] = t0

				// Line i+1: `sys_trap <X>`
				t0 = i
				t0 += 1
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_sys_trap
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				// Remainder of line i+1 after `sys_trap`
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				a0 += a2
				a1 -= a2
				invoke trim_code_span
				if r1 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.arg1_p] = r0
				mem64[stack + frame.arg1_n] = r1

				// Line i+2: `elseif_arch <other_arch>`
				t0 = i
				t0 += 2
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_elseif_arch
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				t0 = mem64[stack + frame.arch1]
				a0 := r0
				a1 := r1
				if t0 == 1 then
					addr.near @a2, kw_aarch64
				else
					addr.near @a2, kw_x86
				end
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end

				// Line i+3: `sys_trap <X>` with identical `<X>`
				t0 = i
				t0 += 3
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_sys_trap
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				a0 += a2
				a1 -= a2
				invoke trim_code_span
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.arg1_p]
				a3 = mem64[stack + frame.arg1_n]
				invoke span_eq
				if r0 == 0 then
					i += 1
					continue
				end

				// Line i+4: `end`
				t0 = i
				t0 += 4
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				a0 := r0
				a1 := r1
				addr.near @a2, kw_end
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end

				// Matched!
				addr.near @a0, r_red_systrap
				a1 = file
				a2 = i
				a2 += 1
				invoke rule_active
				if r0 ~= 0 then
					a0 = mem64[stack + frame.src]
					a1 = lines
					a2 = i
					invoke line_off_start
					mem64[stack + frame.soff] = r0

					a0 = mem64[stack + frame.src]
					a1 = mem64[stack + frame.slen]
					a2 = lines
					a3 = i
					a3 += 4
					invoke line_off_next
					mem64[stack + frame.eoff] = r0

					// Build replacement: <ws of line i>sys_trap <X>\n
					t0 = i
					t0 <<= 4
					t0 += lines
					a0 = mem64[t0 + advise_fix.LS_PTR]
					a1 = mem64[t0 + advise_fix.LS_LEN]
					mem64[stack + frame.ws_p] = a0
					a2 = 0
					while a2 <u a1 do
						t0 = mem8[a0 + a2]
						if t0 == ' ' then
							a2 += 1
						elseif t0 == 9 then
							a2 += 1
						else
							break
						end
					end
					mem64[stack + frame.ws_n] = a2

					invoke advise.sb_begin
					mem64[stack + frame.sbp] = r0
					a0 = mem64[stack + frame.ws_p]
					a1 = mem64[stack + frame.ws_n]
					invoke sb_bytes
					addr.near @a0, s_systrap_sp
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.arg1_p]
					a1 = mem64[stack + frame.arg1_n]
					invoke sb_bytes
					a0 = 10
					invoke advise.sb_ch
					a0 = mem64[stack + frame.sbp]
					invoke advise.sb_end

					a4 := r0
					a0 = ctx
					a1 = file
					a2 = mem64[stack + frame.soff]
					a3 = mem64[stack + frame.eoff]
					a5 = 1
					invoke emit_edit

					a0 = ctx
					addr.near @a1, r_red_systrap
					a2 = file
					a3 = i
					a3 += 1
					addr.near @a4, msg_red_systrap
					a5 = 1
					invoke emit_finding
				end
				i += 5
			end
		end
		ret
	end

// ============================================================================
// Rule 3: contract-volatile-gp (Tier 1)
// ============================================================================

align 4
// check_contract_volatile_gp(arg0=ctx, arg1=file, arg2=src, arg3=slen, arg4=lines, arg5=nlines)
check_contract_volatile_gp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, in_ct: u64, ct_nest: u64, cptr: u64, clen: u64, pos: u64, mask: u64, k: u64, tok_p: u64, tok_n: u64, soff: u64, eoff: u64, sbp: u64, ws_p: u64, ws_n: u64, is_vol: u64), align 16
			ctx = a0
			file = a1
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3
			lines = a4
			nlines = a5

			t0 = 0
			mem64[stack + frame.in_ct] = t0
			mem64[stack + frame.ct_nest] = t0
			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				mem64[stack + frame.tok_p] = r0
				mem64[stack + frame.tok_n] = r1

				a0 := r0
				a1 := r1
				addr.near @a2, kw_contract
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.in_ct] = t0
					t0 = 0
					mem64[stack + frame.ct_nest] = t0
					i += 1
					continue
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_end
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.ct_nest]
					if t0 >s 0 then
						t0 -= 1
						mem64[stack + frame.ct_nest] = t0
					else
						t0 = 0
						mem64[stack + frame.in_ct] = t0
					end
					i += 1
					continue
				end

				t0 = mem64[stack + frame.in_ct]
				if t0 == 0 then
					i += 1
					continue
				end

				// Track nested `if_abi`/`if_arch`/`if_gpu`/`if_const` inside `contract ... end`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, tbl_block_open
				invoke advise_fmt.tok_in_tbl
				if r0 ~= 0 then
					t0 = mem64[stack + frame.ct_nest]
					t0 += 1
					mem64[stack + frame.ct_nest] = t0
					i += 1
					continue
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_clobbers
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end

				// Scan tokens on `clobbers` line and set bits 0..7 for volatile GP roles
				t0 = 0
				mem64[stack + frame.mask] = t0
				a2 = mem64[stack + frame.pos]
				a1 = mem64[stack + frame.clen]
				while a2 <u a1 do
					a0 = mem64[stack + frame.cptr]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					if r1 == 0 then
						break
					end
					mem64[stack + frame.tok_p] = r0
					mem64[stack + frame.tok_n] = r1
					t0 = 0
					mem64[stack + frame.k] = t0
					while t0 <u 8 do
						addr.near @a3, tbl_vol_gp
						a2 = mem64[a3 + t0 * 8]
						a2 += a3
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						invoke advise_fmt.tok_eq
						if r0 ~= 0 then
							t0 = mem64[stack + frame.k]
							addr.near @a3, advise.d_bit32_tbl
							t1 = mem32[a3 + t0 * 4]
							a4 = mem64[stack + frame.mask]
							a4 |= t1
							mem64[stack + frame.mask] = a4
							break
						end
						t0 = mem64[stack + frame.k]
						t0 += 1
						mem64[stack + frame.k] = t0
					end
					a2 = mem64[stack + frame.pos]
					a1 = mem64[stack + frame.clen]
				end

				t0 = mem64[stack + frame.mask]
				if t0 == 0xFF then
					addr.near @a0, r_ct_vol_gp
					a1 = file
					a2 = i
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						a0 = mem64[stack + frame.src]
						a1 = lines
						a2 = i
						invoke line_off_start
						mem64[stack + frame.soff] = r0

						a0 = mem64[stack + frame.src]
						a1 = mem64[stack + frame.slen]
						a2 = lines
						a3 = i
						invoke line_off_next
						mem64[stack + frame.eoff] = r0

						// Leading ws of line i
						t0 = i
						t0 <<= 4
						t0 += lines
						a0 = mem64[t0 + advise_fix.LS_PTR]
						a1 = mem64[t0 + advise_fix.LS_LEN]
						mem64[stack + frame.ws_p] = a0
						a2 = 0
						while a2 <u a1 do
							t0 = mem8[a0 + a2]
							if t0 == ' ' then
								a2 += 1
							elseif t0 == 9 then
								a2 += 1
							else
								break
							end
						end
						mem64[stack + frame.ws_n] = a2

						// Build replacement: <ws>clobbers  abi.volatile_gp[, extra...]\n
						invoke advise.sb_begin
						mem64[stack + frame.sbp] = r0
						a0 = mem64[stack + frame.ws_p]
						a1 = mem64[stack + frame.ws_n]
						invoke sb_bytes
						addr.near @a0, s_clob_vol
						invoke advise.sb_cstr

						// Re-scan clobbers tokens and append any non-volatile-GP extras
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.clen]
						a2 = 0
						invoke next_tok_span
						mem64[stack + frame.pos] = a3
						a2 = a3
						a1 = mem64[stack + frame.clen]
						while a2 <u a1 do
							a0 = mem64[stack + frame.cptr]
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							if r1 == 0 then
								break
							end
							mem64[stack + frame.tok_p] = r0
							mem64[stack + frame.tok_n] = r1
							// Skip commas
							t0 = mem8[r0]
							if t0 == ',' then
								a2 = mem64[stack + frame.pos]
								a1 = mem64[stack + frame.clen]
								continue
							end
							// Skip the 8 volatile GP roles and abi.volatile_gp itself
							t0 = 0
							mem64[stack + frame.is_vol] = t0
							mem64[stack + frame.k] = t0
							while t0 <u 9 do
								addr.near @a3, tbl_vol_gp
								a2 = mem64[a3 + t0 * 8]
								a2 += a3
								a0 = mem64[stack + frame.tok_p]
								a1 = mem64[stack + frame.tok_n]
								invoke advise_fmt.tok_eq
								if r0 ~= 0 then
									t1 = 1
									mem64[stack + frame.is_vol] = t1
									break
								end
								t0 = mem64[stack + frame.k]
								t0 += 1
								mem64[stack + frame.k] = t0
							end
							t0 = mem64[stack + frame.is_vol]
							if t0 == 0 then
								addr.near @a0, advise.s_cma
								invoke advise.sb_cstr
								a0 = mem64[stack + frame.tok_p]
								a1 = mem64[stack + frame.tok_n]
								invoke sb_bytes
							end
							a2 = mem64[stack + frame.pos]
							a1 = mem64[stack + frame.clen]
						end
						a0 = 10
						invoke advise.sb_ch
						a0 = mem64[stack + frame.sbp]
						invoke advise.sb_end

						a4 := r0
						a0 = ctx
						a1 = file
						a2 = mem64[stack + frame.soff]
						a3 = mem64[stack + frame.eoff]
						a5 = 1
						invoke emit_edit

						a0 = ctx
						addr.near @a1, r_ct_vol_gp
						a2 = file
						a3 = i
						a3 += 1
						addr.near @a4, msg_ct_vol_gp
						a5 = 1
						invoke emit_finding
					end
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Rule 4: dead-import (Tier 1)
// ============================================================================

align 4
// alias_used_in_src(arg0=src, arg1=slen, arg2=alias_ptr, arg3=alias_len, arg4=skip_line_0based) -> ret0=1/0
alias_used_in_src:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, lno @ abi.s3, in_bc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(aptr: u64, alen: u64, skip: u64, tstart: u64, qch: u64), align 16
			src = a0
			slen = a1
			mem64[stack + frame.aptr] = a2
			mem64[stack + frame.alen] = a3
			mem64[stack + frame.skip] = a4

			pos = 0
			lno = 0
			in_bc = 0
			while pos <u slen do
				t0 = mem8[src + pos]
				if t0 == 10 then
					lno += 1
					pos += 1
					continue
				end
				if in_bc ~= 0 then
					if t0 == '*' then
						t1 = pos
						t1 += 1
						if t1 <u slen then
							t1 = mem8[src + t1]
							if t1 == '/' then
								in_bc = 0
								pos += 2
								continue
							end
						end
					end
					pos += 1
					continue
				end
				// Line or block comment
				if t0 == '/' then
					t1 = pos
					t1 += 1
					if t1 <u slen then
						t1 = mem8[src + t1]
						if t1 == '/' then
							// Treat `// hydro:` FFI signature & struct-field type annotations as live uses (issue #241)
							a0 := pos
							a0 += 2
							while a0 <u slen do
								t0 = mem8[src + a0]
								if t0 ~= 32 then
									if t0 ~= 9 then
										break
									end
								end
								a0 += 1
							end
							t0 := a0
							t0 += 6
							if t0 <=u slen then
								a2 := src
								a2 += a0
								a1 = mem8[a2]
								if a1 == 'h' then
									a1 = mem8[a2 + 1]
									if a1 == 'y' then
										a1 = mem8[a2 + 2]
										if a1 == 'd' then
											a1 = mem8[a2 + 3]
											if a1 == 'r' then
												a1 = mem8[a2 + 4]
												if a1 == 'o' then
													a1 = mem8[a2 + 5]
													if a1 == ':' then
														pos := t0
														continue
													end
												end
											end
										end
									end
								end
							end
							while pos <u slen do
								t0 = mem8[src + pos]
								if t0 == 10 then
									break
								end
								pos += 1
							end
							continue
						elseif t1 == '*' then
							in_bc = 1
							pos += 2
							continue
						end
					end
				end
				// String or char literal
				if t0 == '"' then
					mem64[stack + frame.qch] = t0
					pos += 1
					while pos <u slen do
						t0 = mem8[src + pos]
						if t0 == 10 then
							lno += 1
						elseif t0 == 92 then
							pos += 1
							if pos <u slen then
								t0 = mem8[src + pos]
								if t0 == 10 then
									lno += 1
								end
								pos += 1
							end
							continue
						end
						pos += 1
						t1 = mem64[stack + frame.qch]
						if t0 == t1 then
							break
						end
					end
					continue
				end
				if t0 == 39 then
					mem64[stack + frame.qch] = t0
					pos += 1
					while pos <u slen do
						t0 = mem8[src + pos]
						if t0 == 10 then
							lno += 1
						elseif t0 == 92 then
							pos += 1
							if pos <u slen then
								t0 = mem8[src + pos]
								if t0 == 10 then
									lno += 1
								end
								pos += 1
							end
							continue
						end
						pos += 1
						t1 = mem64[stack + frame.qch]
						if t0 == t1 then
							break
						end
					end
					continue
				end
				// Word identifier
				a0 = t0
				invoke is_word_start
				if r0 ~= 0 then
					mem64[stack + frame.tstart] = pos
					pos += 1
					while pos <u slen do
						a0 = mem8[src + pos]
						invoke is_word_cont
						if r0 == 0 then
							break
						end
						pos += 1
					end
					// Must be immediately followed by '.' and not on skip line
					t0 = mem64[stack + frame.skip]
					if lno ~= t0 then
						if pos <u slen then
							t0 = mem8[src + pos]
							if t0 == '.' then
								t1 = mem64[stack + frame.tstart]
								a0 = src
								a0 += t1
								a1 = pos
								a1 -= t1
								a2 = mem64[stack + frame.aptr]
								a3 = mem64[stack + frame.alen]
								invoke span_eq
								if r0 ~= 0 then
									r0 = 1
									goto .auis_ret
								end
							end
						end
					end
					continue
				end
				pos += 1
			end
			r0 = 0
			.auis_ret:
		end
		ret
	end

align 4
// check_dead_import(arg0=ctx, arg1=mod_idx, arg2=src, arg3=slen, arg4=lines, arg5=nlines)
check_dead_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(midx: u64, src: u64, slen: u64, cptr: u64, clen: u64, pos: u64, aptr: u64, alen: u64, soff: u64, eoff: u64, sbp: u64, m: u64, msrc: u64, found: u64), align 16
			ctx = a0
			mem64[stack + frame.midx] = a1
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3
			lines = a4
			nlines = a5

			a0 = a1
			invoke core.mod_ptr
			file = mem64[r0 + sapphire.MOD_PATH]

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				// Token 0: `import`
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_import
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				// Token 1: `"..."`
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				if r1 <u 2 then
					i += 1
					continue
				end
				t0 = mem8[r0]
				if t0 ~= '"' then
					i += 1
					continue
				end
				// Token 2: `as`
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_as
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				// Token 3: `<alias>`
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				if r1 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.aptr] = r0
				mem64[stack + frame.alen] = r1

				// Check if `<alias>.` appears anywhere else in src
				a0 = mem64[stack + frame.src]
				a1 = mem64[stack + frame.slen]
				a2 = mem64[stack + frame.aptr]
				a3 = mem64[stack + frame.alen]
				a4 = i
				invoke alias_used_in_src
				if r0 == 0 then
					// Root module (midx == 0) lexical aliases are visible to all include-unit modules (MODF_UNIT)
					t0 = mem64[stack + frame.midx]
					if t0 == 0 then
						t0 = 0
						mem64[stack + frame.found] = t0
						t0 = 1
						mem64[stack + frame.m] = t0
						t1 = mem64[state + sapphire.ST_MOD_LEN]
						while t0 <s t1 do
							a0 = t0
							invoke core.mod_ptr
							a1 = mem64[r0 + sapphire.MOD_FLAGS]
							a1 &= sapphire.MODF_UNIT
							if a1 ~= 0 then
								a0 = mem64[r0 + sapphire.MOD_SRC]
								if a0 ~= 0 then
									mem64[stack + frame.msrc] = a0
									invoke sys.strlen
									a1 := r0
									a0 = mem64[stack + frame.msrc]
									a2 = mem64[stack + frame.aptr]
									a3 = mem64[stack + frame.alen]
									a4 = -1
									invoke alias_used_in_src
									if r0 ~= 0 then
										t0 = 1
										mem64[stack + frame.found] = t0
										break
									end
								end
							end
							t0 = mem64[stack + frame.m]
							t0 += 1
							mem64[stack + frame.m] = t0
							t1 = mem64[state + sapphire.ST_MOD_LEN]
						end
						r0 = mem64[stack + frame.found]
					end
				end
				if r0 == 0 then
					addr.near @a0, r_dead_imp
					a1 = file
					a2 = i
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						a0 = mem64[stack + frame.src]
						a1 = lines
						a2 = i
						invoke line_off_start
						mem64[stack + frame.soff] = r0

						a0 = mem64[stack + frame.src]
						a1 = mem64[stack + frame.slen]
						a2 = lines
						a3 = i
						invoke line_off_next
						mem64[stack + frame.eoff] = r0

						a0 = ctx
						a1 = file
						a2 = mem64[stack + frame.soff]
						a3 = mem64[stack + frame.eoff]
						addr.near @a4, s_empty
						a5 = 1
						invoke emit_edit

						// Build message: Unused import '<alias>'; remove it to keep imports tidy.
						invoke advise.sb_begin
						mem64[stack + frame.sbp] = r0
						addr.near @a0, msg_dead_pre
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.aptr]
						a1 = mem64[stack + frame.alen]
						invoke sb_bytes
						addr.near @a0, msg_dead_suf
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.sbp]
						invoke advise.sb_end

						a4 := r0
						a0 = ctx
						addr.near @a1, r_dead_imp
						a2 = file
						a3 = i
						a3 += 1
						a5 = 1
						invoke emit_finding
					end
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Rule 5: relative-package-import (Tier 1)
// ============================================================================

align 4
// check_relative_pkg_import(arg0=ctx, arg1=mod_idx, arg2=src, arg3=slen, arg4=lines, arg5=nlines)
check_relative_pkg_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, mod_dir: u64, cptr: u64, clen: u64, pos: u64, qptr: u64, qlen: u64, imp_cstr: u64, res_path: u64, k: u64, pkg_cnt: u64, pkg_n: u64, sub_p: u64, new_imp: u64, sbp: u64), align 16
			ctx = a0
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3
			lines = a4
			nlines = a5

			t0 = mem64[state + sapphire.ST_PKG_LEN]
			if t0 <=s 0 then
				goto .crpi_ret
			end
			mem64[stack + frame.pkg_cnt] = t0

			a0 = a1
			invoke core.mod_ptr
			file = mem64[r0 + sapphire.MOD_PATH]
			t0 = mem64[r0 + sapphire.MOD_NORM]
			if t0 == 0 then
				t0 = file
			end
			a0 = t0
			invoke sys.path_dirname
			mem64[stack + frame.mod_dir] = r0

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_import
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				if r1 <u 4 then
					i += 1
					continue
				end
				t0 = mem8[r0]
				if t0 ~= '"' then
					i += 1
					continue
				end
				// Inside quotes: qptr = r0 + 1, qlen = r1 - 2
				a0 := r0
				a0 += 1
				a1 := r1
				a1 -= 2
				mem64[stack + frame.qptr] = a0
				mem64[stack + frame.qlen] = a1

				// Only check relative (`../`, `./`) or `tools/` paths
				invoke sys.strndup
				mem64[stack + frame.imp_cstr] = r0
				a0 := r0
				addr.near @a1, s_dotdot_sl
				invoke advise.str_has_prefix
				if r0 == 0 then
					a0 = mem64[stack + frame.imp_cstr]
					addr.near @a1, s_tools_sl
					invoke advise.str_has_prefix
				end
				if r0 == 0 then
					i += 1
					continue
				end

				// Resolve path: if starts with `tools/`, try canon_path(imp_cstr); else path_normalize(path_join(mod_dir, imp_cstr))
				a0 = mem64[stack + frame.imp_cstr]
				addr.near @a1, s_tools_sl
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					a0 = mem64[stack + frame.imp_cstr]
					invoke sys.canon_path
				else
					a0 = mem64[stack + frame.mod_dir]
					a1 = mem64[stack + frame.imp_cstr]
					invoke sys.path_join
					a0 := r0
					invoke sys.path_normalize
				end
				mem64[stack + frame.res_path] = r0

				// Match against registered packages
				t0 = 0
				mem64[stack + frame.k] = t0
				a2 = mem64[stack + frame.pkg_cnt]
				while t0 <s a2 do
					t1 = mem64[state + sapphire.ST_PKG_PATHS]
					a1 = mem64[t1 + t0 * 8]
					a0 = mem64[stack + frame.res_path]
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						t0 = mem64[stack + frame.k]
						t1 = mem64[state + sapphire.ST_PKG_PATHS]
						a0 = mem64[t1 + t0 * 8]
						invoke sys.strlen
						t1 = mem64[stack + frame.res_path]
						t1 += r0
						a0 = mem8[t1]
						if a0 == '/' then
							t1 += 1
							mem64[stack + frame.sub_p] = t1
							t0 = mem64[stack + frame.k]
							a2 = mem64[state + sapphire.ST_PKG_NAMES]
							a2 = mem64[a2 + t0 * 8]
							mem64[stack + frame.pkg_n] = a2

							addr.near @a0, r_rel_pkg
							a1 = file
							a2 = i
							a2 += 1
							invoke rule_active
							if r0 ~= 0 then
								// Build `<pkg>/<subpath>`
								invoke advise.sb_begin
								mem64[stack + frame.sbp] = r0
								a0 = mem64[stack + frame.pkg_n]
								invoke advise.sb_cstr
								a0 = '/'
								invoke advise.sb_ch
								a0 = mem64[stack + frame.sub_p]
								invoke advise.sb_cstr
								a0 = mem64[stack + frame.sbp]
								invoke advise.sb_end
								mem64[stack + frame.new_imp] = r0

								// FixEdit replacing inside `"..."`
								a2 = mem64[stack + frame.qptr]
								t0 = mem64[stack + frame.src]
								a2 -= t0
								a3 = a2
								t0 = mem64[stack + frame.qlen]
								a3 += t0
								a0 = ctx
								a1 = file
								a4 = mem64[stack + frame.new_imp]
								a5 = 1
								invoke emit_edit

								// Message: Use package import "<pkg>/<subpath>" instead of a relative path.
								invoke advise.sb_begin
								mem64[stack + frame.sbp] = r0
								addr.near @a0, msg_relpkg_pre
								invoke advise.sb_cstr
								a0 = mem64[stack + frame.new_imp]
								invoke advise.sb_cstr
								addr.near @a0, msg_relpkg_suf
								invoke advise.sb_cstr
								a0 = mem64[stack + frame.sbp]
								invoke advise.sb_end

								a4 := r0
								a0 = ctx
								addr.near @a1, r_rel_pkg
								a2 = file
								a3 = i
								a3 += 1
								a5 = 1
								invoke emit_finding
							end
							break
						end
					end
					t0 = mem64[stack + frame.k]
					t0 += 1
					mem64[stack + frame.k] = t0
					a2 = mem64[stack + frame.pkg_cnt]
				end
				i += 1
			end
			.crpi_ret:
		end
		ret
	end

// ============================================================================
// Rule 6: hydro-annotation-drift (Tier 1)
// ============================================================================

align 4
// check_hydro_drift(arg0=ctx, arg1=file, arg2=src, arg3=slen, arg4=lines, arg5=nlines)
check_hydro_drift:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, lptr: u64, llen: u64, pos: u64, hptr: u64, hlen: u64, cptr: u64, clen: u64, bar_p: u64, bar_n: u64, bar_cstr: u64, sbp: u64), align 16
			ctx = a0
			file = a1
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3
			lines = a4
			nlines = a5

			i = 0
			while i <s nlines do
				t0 = i
				t0 += 1
				if t0 >=s nlines then
					break
				end

				t0 = i
				t0 <<= 4
				t0 += lines
				a0 = mem64[t0 + advise_fix.LS_PTR]
				a1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.lptr] = a0
				mem64[stack + frame.llen] = a1

				// Skip leading ws
				a2 = 0
				while a2 <u a1 do
					t0 = mem8[a0 + a2]
					if t0 == ' ' then
						a2 += 1
					elseif t0 == 9 then
						a2 += 1
					else
						break
					end
				end
				// Must start with `//`
				t0 = a2
				t0 += 2
				if t0 >u a1 then
					i += 1
					continue
				end
				t0 = mem8[a0 + a2]
				t1 = a2
				t1 += 1
				t1 = mem8[a0 + t1]
				if t0 ~= '/' then
					i += 1
					continue
				end
				if t1 ~= '/' then
					i += 1
					continue
				end
				a2 += 2

				// Token after `//`: `hydro` then `:` then `function` then `<foo>`
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_hydro
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.lptr]
				a1 = mem64[stack + frame.llen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				if r1 ~= 1 then
					i += 1
					continue
				end
				t0 = mem8[r0]
				if t0 ~= ':' then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.lptr]
				a1 = mem64[stack + frame.llen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_function
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.lptr]
				a1 = mem64[stack + frame.llen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				if r1 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.hptr] = r0
				mem64[stack + frame.hlen] = r1

				// Check line i+1: `contract <bar>`
				t0 = i
				t0 += 1
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_contract
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				if r1 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.bar_p] = r0
				mem64[stack + frame.bar_n] = r1

				// Compare <foo> vs <bar> (allowing '.' in annotation to match '__' in contract)
				a0 = mem64[stack + frame.hptr]
				a1 = mem64[stack + frame.hlen]
				a2 = mem64[stack + frame.bar_p]
				a3 = mem64[stack + frame.bar_n]
				invoke hydro_name_eq
				if r0 == 0 then
					addr.near @a0, r_hydro_drift
					a1 = file
					a2 = i
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						a0 = mem64[stack + frame.bar_p]
						a1 = mem64[stack + frame.bar_n]
						invoke sys.strndup
						mem64[stack + frame.bar_cstr] = r0

						a2 = mem64[stack + frame.hptr]
						t0 = mem64[stack + frame.src]
						a2 -= t0
						a3 = a2
						t0 = mem64[stack + frame.hlen]
						a3 += t0
						a4 = mem64[stack + frame.bar_cstr]
						a0 = ctx
						a1 = file
						a5 = 1
						invoke emit_edit

						// Message: Hydro annotation names '<foo>' but the contract below is '<bar>'; keep them in sync.
						invoke advise.sb_begin
						mem64[stack + frame.sbp] = r0
						addr.near @a0, msg_hydro_1
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.hptr]
						a1 = mem64[stack + frame.hlen]
						invoke sb_bytes
						addr.near @a0, msg_hydro_2
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.bar_cstr]
						invoke advise.sb_cstr
						addr.near @a0, msg_hydro_3
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.sbp]
						invoke advise.sb_end

						a4 := r0
						a0 = ctx
						addr.near @a1, r_hydro_drift
						a2 = file
						a3 = i
						a3 += 1
						a5 = 1
						invoke emit_finding
					end
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Rule 7: tail-jump-alias (Tier 1)
// ============================================================================

align 4
// check_tail_jump_alias(arg0=ctx, arg1=mod_idx, arg2=src, arg3=slen, arg4=lines, arg5=nlines)
check_tail_jump_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(midx: u64, src: u64, slen: u64, in_reg: u64, in_do: u64, cptr: u64, clen: u64, pos: u64, lbl_p: u64, lbl_n: u64, lbl_cstr: u64, tgt_p: u64, tgt_n: u64, tgt_cstr: u64, soff: u64, eoff: u64, ws_p: u64, ws_n: u64, sbp: u64), align 16
			ctx = a0
			mem64[stack + frame.midx] = a1
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3
			lines = a4
			nlines = a5

			a0 = a1
			invoke core.mod_ptr
			file = mem64[r0 + sapphire.MOD_PATH]

			t0 = 0
			mem64[stack + frame.in_reg] = t0
			mem64[stack + frame.in_do] = t0
			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				mem64[stack + frame.lbl_p] = r0
				mem64[stack + frame.lbl_n] = r1

				// Track region / do / end depth roughly
				a0 := r0
				a1 := r1
				addr.near @a2, kw_region
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.in_reg]
					t0 += 1
					mem64[stack + frame.in_reg] = t0
					i += 1
					continue
				end
				a0 = mem64[stack + frame.lbl_p]
				a1 = mem64[stack + frame.lbl_n]
				addr.near @a2, kw_do
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.in_do]
					t0 += 1
					mem64[stack + frame.in_do] = t0
					i += 1
					continue
				end
				a0 = mem64[stack + frame.lbl_p]
				a1 = mem64[stack + frame.lbl_n]
				addr.near @a2, kw_end
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.in_do]
					if t0 >s 0 then
						t0 -= 1
						mem64[stack + frame.in_do] = t0
					else
						t0 = mem64[stack + frame.in_reg]
						if t0 >s 0 then
							t0 -= 1
							mem64[stack + frame.in_reg] = t0
						end
					end
					i += 1
					continue
				end

				// Must be in region and outside `do`, with a next line available
				t0 = mem64[stack + frame.in_reg]
				if t0 <=s 0 then
					i += 1
					continue
				end
				t0 = mem64[stack + frame.in_do]
				if t0 ~= 0 then
					i += 1
					continue
				end
				t0 = i
				t0 += 1
				if t0 >=s nlines then
					break
				end

				// Line i must be an ordinary label `<lbl>:` on its own line (not `.local`)
				a0 = mem64[stack + frame.lbl_p]
				a1 = mem64[stack + frame.lbl_n]
				a2 = mem64[stack + frame.clen]
				t0 = a1
				t0 += 1
				if t0 ~= a2 then
					i += 1
					continue
				end
				t0 = mem8[a0 + a1]
				if t0 ~= ':' then
					i += 1
					continue
				end
				t0 = mem8[a0]
				if t0 == '.' then
					i += 1
					continue
				end

				// Line i+1 must be `jmp <target>` or `b <target>`
				t0 = i
				t0 += 1
				t0 <<= 4
				a0 = mem64[ctx + advise.AC_TRIM_LINES]
				t0 += a0
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_jmp
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = 0
					invoke next_tok_span
					a0 := r0
					a1 := r1
					addr.near @a2, kw_b
					invoke advise_fmt.tok_eq
				end
				if r0 == 0 then
					i += 1
					continue
				end

				// Target token (must be single identifier, no trailing tokens)
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				if r1 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.tgt_p] = r0
				mem64[stack + frame.tgt_n] = r1
				// No extra tokens after target
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				if r1 ~= 0 then
					i += 1
					continue
				end
				// Target must start with word char (not `[`, `*`, `.`) and not be a register
				a0 = mem64[stack + frame.tgt_p]
				a0 = mem8[a0]
				invoke is_word_start
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.tgt_p]
				a1 = mem64[stack + frame.tgt_n]
				invoke sys.strndup
				mem64[stack + frame.tgt_cstr] = r0
				a0 := r0
				invoke ext.is_any_arch_reg
				if r0 ~= 0 then
					i += 1
					continue
				end

				// Label must NOT be exported
				a0 = mem64[stack + frame.lbl_p]
				a1 = mem64[stack + frame.lbl_n]
				invoke sys.strndup
				mem64[stack + frame.lbl_cstr] = r0
				a1 = r0
				a0 = mem64[stack + frame.midx]
				invoke is_exported_sym
				if r0 ~= 0 then
					i += 1
					continue
				end

				// Matched!
				addr.near @a0, r_tail_alias
				a1 = file
				a2 = i
				a2 += 1
				invoke rule_active
				if r0 ~= 0 then
					a0 = mem64[stack + frame.src]
					a1 = lines
					a2 = i
					invoke line_off_start
					mem64[stack + frame.soff] = r0

					a0 = mem64[stack + frame.src]
					a1 = mem64[stack + frame.slen]
					a2 = lines
					a3 = i
					a3 += 1
					invoke line_off_next
					mem64[stack + frame.eoff] = r0

					t0 = i
					t0 <<= 4
					t0 += lines
					a0 = mem64[t0 + advise_fix.LS_PTR]
					a1 = mem64[t0 + advise_fix.LS_LEN]
					mem64[stack + frame.ws_p] = a0
					a2 = 0
					while a2 <u a1 do
						t0 = mem8[a0 + a2]
						if t0 == ' ' then
							a2 += 1
						elseif t0 == 9 then
							a2 += 1
						else
							break
						end
					end
					mem64[stack + frame.ws_n] = a2

					// Build replacement: <ws>alias <lbl> = <tgt>\n
					invoke advise.sb_begin
					mem64[stack + frame.sbp] = r0
					a0 = mem64[stack + frame.ws_p]
					a1 = mem64[stack + frame.ws_n]
					invoke sb_bytes
					addr.near @a0, s_alias_pre
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.lbl_cstr]
					invoke advise.sb_cstr
					addr.near @a0, s_eq_sp
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.tgt_cstr]
					invoke advise.sb_cstr
					a0 = 10
					invoke advise.sb_ch
					a0 = mem64[stack + frame.sbp]
					invoke advise.sb_end

					a4 := r0
					a0 = ctx
					a1 = file
					a2 = mem64[stack + frame.soff]
					a3 = mem64[stack + frame.eoff]
					a5 = 1
					invoke emit_edit

					// Message: Replace this 1-instruction jump wrapper with a zero-byte 'alias <lbl> = <target>'.
					invoke advise.sb_begin
					mem64[stack + frame.sbp] = r0
					addr.near @a0, msg_tail_1
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.lbl_cstr]
					invoke advise.sb_cstr
					addr.near @a0, s_eq_sp
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.tgt_cstr]
					invoke advise.sb_cstr
					addr.near @a0, msg_tail_2
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.sbp]
					invoke advise.sb_end

					a4 := r0
					a0 = ctx
					addr.near @a1, r_tail_alias
					a2 = file
					a3 = i
					a3 += 1
					a5 = 1
					invoke emit_finding
				end
				i += 2
			end
		end
		ret
	end

// ============================================================================
// Rules 8, 9, 10: prefix-stutter (Tier 2, --unsafe fix), c-ism-naming, posix-cruft
// ============================================================================

align 4
// push_rename_edits(arg0=ctx, arg1=file, arg2=src, arg3=slen, arg4=old_cstr, arg5=new_cstr)
// Emits tier=2 FixEdits for every whole-identifier occurrence of old_cstr in src
// (including inside `// hydro:` comments, excluding other comments, strings, and `.old_cstr`).
push_rename_edits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, src @ abi.s2, slen @ abi.s3, pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_s: u64, old_n: u64, new_s: u64, in_bc: u64, qch: u64, tstart: u64), align 16
			ctx = a0
			file = a1
			src = a2
			slen = a3
			mem64[stack + frame.old_s] = a4
			mem64[stack + frame.new_s] = a5

			a0 = a4
			invoke sys.strlen
			mem64[stack + frame.old_n] = r0

			t0 = 0
			mem64[stack + frame.in_bc] = t0
			pos = 0
			while pos <u slen do
				t0 = mem8[src + pos]
				t1 = mem64[stack + frame.in_bc]
				if t1 ~= 0 then
					if t0 == '*' then
						t1 = pos
						t1 += 1
						if t1 <u slen then
							t1 = mem8[src + t1]
							if t1 == '/' then
								t1 = 0
								mem64[stack + frame.in_bc] = t1
								pos += 2
								continue
							end
						end
					end
					pos += 1
					continue
				end
				// Comments: allow `// hydro:` comments to be scanned, skip all other `//` and `/*`
				if t0 == '/' then
					t1 = pos
					t1 += 1
					if t1 <u slen then
						t1 = mem8[src + t1]
						if t1 == '/' then
							a0 = src
							a0 += pos
							a0 += 2
							// Skip spaces after //
							a1 = src
							a1 += slen
							while a0 <u a1 do
								t0 = mem8[a0]
								if t0 == ' ' then
									a0 += 1
								elseif t0 == 9 then
									a0 += 1
								else
									break
								end
							end
							addr.near @a1, s_hydro_colon
							invoke advise.str_has_prefix
							if r0 ~= 0 then
								pos += 2
								continue
							end
							while pos <u slen do
								t0 = mem8[src + pos]
								if t0 == 10 then
									break
								end
								pos += 1
							end
							continue
						elseif t1 == '*' then
							t1 = 1
							mem64[stack + frame.in_bc] = t1
							pos += 2
							continue
						end
					end
				end
				// Skip string / char literals
				if t0 == '"' then
					mem64[stack + frame.qch] = t0
					pos += 1
					while pos <u slen do
						t0 = mem8[src + pos]
						if t0 == 92 then
							pos += 2
							continue
						end
						pos += 1
						t1 = mem64[stack + frame.qch]
						if t0 == t1 then
							break
						end
					end
					continue
				end
				if t0 == 39 then
					mem64[stack + frame.qch] = t0
					pos += 1
					while pos <u slen do
						t0 = mem8[src + pos]
						if t0 == 92 then
							pos += 2
							continue
						end
						pos += 1
						t1 = mem64[stack + frame.qch]
						if t0 == t1 then
							break
						end
					end
					continue
				end
				a0 = t0
				invoke is_word_start
				if r0 ~= 0 then
					mem64[stack + frame.tstart] = pos
					pos += 1
					while pos <u slen do
						a0 = mem8[src + pos]
						invoke is_word_cont
						if r0 == 0 then
							break
						end
						pos += 1
					end
					// Check not preceded by '.'
					t0 = mem64[stack + frame.tstart]
					t1 = 0
					if t0 >u 0 then
						a0 = t0
						a0 -= 1
						a0 = mem8[src + a0]
						if a0 == '.' then
							t1 = 1
						end
					end
					if t1 == 0 then
						a0 = src
						a0 += t0
						a1 = pos
						a1 -= t0
						a2 = mem64[stack + frame.old_s]
						a3 = mem64[stack + frame.old_n]
						invoke span_eq
						if r0 ~= 0 then
							a0 = ctx
							a1 = file
							a2 = mem64[stack + frame.tstart]
							a3 = pos
							a4 = mem64[stack + frame.new_s]
							a5 = 2
							invoke emit_edit
						end
					end
					continue
				end
				pos += 1
			end
		end
		ret
	end

align 4
// check_symbol_rules(arg0=ctx, arg1=mod_idx, arg2=src, arg3=slen, arg4=lines_unused)
// Runs rules 8 (prefix-stutter), 9 (c-ism-naming), 10 (posix-cruft) on public symbols of mod_idx.
check_symbol_rules:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, midx @ abi.s1, file @ abi.s2, mod_name @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, sym_len: u64, sym_p: u64, sname: u64, sline: u64, skip_stutter: u64, npfx: u64, pfx_arr: u64[6], pfx_k: u64, stripped: u64, sbp: u64, hit: u64), align 16
			ctx = a0
			midx = a1
			mem64[stack + frame.src] = a2
			mem64[stack + frame.slen] = a3

			a0 = midx
			invoke core.mod_ptr
			file = mem64[r0 + sapphire.MOD_PATH]
			mod_name = mem64[r0 + sapphire.MOD_NAME]
			if file == 0 then
				goto .csr_ret
			end

			// Skip prefix-stutter on *_regs.asm and *_regs_gen.asm
			t0 = 0
			mem64[stack + frame.skip_stutter] = t0
			a0 = file
			addr.near @a1, s_suf_regs
			invoke cstr_ends_with
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.skip_stutter] = t0
			else
				a0 = file
				addr.near @a1, s_suf_regs_gen
				invoke cstr_ends_with
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.skip_stutter] = t0
				end
			end

			// Build candidate stutter prefixes from mod_name (up to 6)
			t0 = 0
			mem64[stack + frame.npfx] = t0
			if mod_name ~= 0 then
				a0 = mod_name
				invoke sys.strlen
				if r0 >=u 2 then
					// Candidate 0: "<mod_name>_"
					invoke advise.sb_begin
					mem64[stack + frame.sbp] = r0
					a0 = mod_name
					invoke advise.sb_cstr
					a0 = '_'
					invoke advise.sb_ch
					a0 = mem64[stack + frame.sbp]
					invoke advise.sb_end
					addr_stack @a1, frame.pfx_arr
					t0 = mem64[stack + frame.npfx]
					mem64[a1 + t0 * 8] = r0
					t0 += 1
					mem64[stack + frame.npfx] = t0

					// If mod_name has an OS/arch prefix (linux_, win32_, darwin_, macos_, amd_, adreno_, apple_):
					// add "<rest>_"
					addr.near @a2, tbl_os_pfx
					a1 = mem64[a2]
					while a1 ~= 0 do
						mem64[stack + frame.pfx_k] = a2
						addr.near @t0, tbl_os_pfx
						a1 += t0
						a0 = mod_name
						invoke advise.str_has_prefix
						if r0 ~= 0 then
							a2 = mem64[stack + frame.pfx_k]
							a0 = mem64[a2]
							addr.near @t0, tbl_os_pfx
							a0 += t0
							invoke sys.strlen
							t0 = r0
							a0 = mod_name
							a0 += t0
							t1 = mem8[a0]
							if t1 ~= 0 then
								mem64[stack + frame.stripped] = a0
								invoke advise.sb_begin
								mem64[stack + frame.sbp] = r0
								a0 = mem64[stack + frame.stripped]
								invoke advise.sb_cstr
								a0 = '_'
								invoke advise.sb_ch
								a0 = mem64[stack + frame.sbp]
								invoke advise.sb_end
								addr_stack @a1, frame.pfx_arr
								t0 = mem64[stack + frame.npfx]
								if t0 <u 6 then
									mem64[a1 + t0 * 8] = r0
									t0 += 1
									mem64[stack + frame.npfx] = t0
								end
								// If rest is "window", also add "win_"
								a0 = mem64[stack + frame.stripped]
								addr.near @a1, s_window
								invoke sys.streq
								if r0 ~= 0 then
									addr_stack @a1, frame.pfx_arr
									t0 = mem64[stack + frame.npfx]
									if t0 <u 6 then
										addr.near @t1, s_win_u
										mem64[a1 + t0 * 8] = t1
										t0 += 1
										mem64[stack + frame.npfx] = t0
									end
								end
							end
							break
						end
						a2 = mem64[stack + frame.pfx_k]
						a2 += 8
						a1 = mem64[a2]
					end

					// If mod_name ends with OS/arch suffix (_linux, _win32, _darwin, _macos, _x64, _a64):
					// add "<stem>_"
					addr.near @a2, tbl_os_suf
					a1 = mem64[a2]
					while a1 ~= 0 do
						mem64[stack + frame.pfx_k] = a2
						addr.near @t0, tbl_os_suf
						a1 += t0
						a0 = mod_name
						invoke cstr_ends_with
						if r0 ~= 0 then
							a2 = mem64[stack + frame.pfx_k]
							a0 = mem64[a2]
							addr.near @t0, tbl_os_suf
							a0 += t0
							invoke sys.strlen
							mem64[stack + frame.stripped] = r0
							a0 = mod_name
							invoke sys.strlen
							t1 = mem64[stack + frame.stripped]
							r0 -= t1
							if r0 >=u 2 then
								a1 = r0
								a0 = mod_name
								invoke sys.strndup
								mem64[stack + frame.stripped] = r0
								invoke advise.sb_begin
								mem64[stack + frame.sbp] = r0
								a0 = mem64[stack + frame.stripped]
								invoke advise.sb_cstr
								a0 = '_'
								invoke advise.sb_ch
								a0 = mem64[stack + frame.sbp]
								invoke advise.sb_end
								addr_stack @a1, frame.pfx_arr
								t0 = mem64[stack + frame.npfx]
								if t0 <u 6 then
									mem64[a1 + t0 * 8] = r0
									t0 += 1
									mem64[stack + frame.npfx] = t0
								end
							end
							break
						end
						a2 = mem64[stack + frame.pfx_k]
						a2 += 8
						a1 = mem64[a2]
					end

					// Common short aliases: window -> win_, hashmap -> hm_, bytebuf -> bb_
					a0 = mod_name
					addr.near @a1, s_window
					invoke sys.streq
					if r0 ~= 0 then
						addr_stack @a1, frame.pfx_arr
						t0 = mem64[stack + frame.npfx]
						if t0 <u 6 then
							addr.near @t1, s_win_u
							mem64[a1 + t0 * 8] = t1
							t0 += 1
							mem64[stack + frame.npfx] = t0
						end
					end
					a0 = mod_name
					addr.near @a1, s_hashmap
					invoke sys.streq
					if r0 ~= 0 then
						addr_stack @a1, frame.pfx_arr
						t0 = mem64[stack + frame.npfx]
						if t0 <u 6 then
							addr.near @t1, s_hm_u
							mem64[a1 + t0 * 8] = t1
							t0 += 1
							mem64[stack + frame.npfx] = t0
						end
					end
					a0 = mod_name
					addr.near @a1, s_bytebuf
					invoke sys.streq
					if r0 ~= 0 then
						addr_stack @a1, frame.pfx_arr
						t0 = mem64[stack + frame.npfx]
						if t0 <u 6 then
							addr.near @t1, s_bb_u
							mem64[a1 + t0 * 8] = t1
							t0 += 1
							mem64[stack + frame.npfx] = t0
						end
					end
				end
			end

			// Iterate all symbols in this module
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			mem64[stack + frame.sym_len] = t0
			idx = 0
			.csr_loop:
			t0 = mem64[stack + frame.sym_len]
			if idx >=s t0 then
				goto .csr_ret
			end
			a0 = idx
			invoke core.sym_ptr
			mem64[stack + frame.sym_p] = r0
			t0 = mem64[r0 + sapphire.SM_MOD]
			if t0 ~= midx then
				goto .csr_next
			end
			// Only ordinary labels (0), constants (SYM_CONST), aliases (SYM_ALIAS)
			t0 = mem64[r0 + sapphire.SM_KIND]
			t1 = 0
			if t0 == sapphire.SYM_LABEL then
				t1 = 1
			elseif t0 == sapphire.SYM_CONST then
				t1 = 1
			elseif t0 == sapphire.SYM_ALIAS then
				t1 = 1
			end
			if t1 == 0 then
				goto .csr_next
			end
			// Must belong to this module's file
			a0 = mem64[r0 + sapphire.SM_FILE]
			if a0 == 0 then
				goto .csr_next
			end
			a1 = file
			invoke sys.streq
			if r0 == 0 then
				goto .csr_next
			end

			t0 = mem64[stack + frame.sym_p]
			a0 = mem64[t0 + sapphire.SM_NAME]
			t1 = mem64[t0 + sapphire.SM_LINE]
			if a0 == 0 then
				goto .csr_next
			end
			mem64[stack + frame.sname] = a0
			mem64[stack + frame.sline] = t1

			// Skip private (`_`-prefixed) symbols
			t0 = mem8[a0]
			if t0 == '_' then
				goto .csr_next
			end
			// Skip `main`
			addr.near @a1, s_main
			invoke sys.streq
			if r0 ~= 0 then
				goto .csr_next
			end
			// Skip symbols containing '.' (struct fields / enum variants; handle struct names on `.SIZE`)
			a0 = mem64[stack + frame.sname]
			a1 = '.'
			invoke sys.str_has_char
			if r0 ~= 0 then
				// If `<StructName>.SIZE`, check `<StructName>` as a struct name!
				a0 = mem64[stack + frame.sname]
				addr.near @a1, s_dot_size
				invoke cstr_ends_with
				if r0 == 0 then
					goto .csr_next
				end
				a0 = mem64[stack + frame.sname]
				invoke sys.strlen
				if r0 <=u 5 then
					goto .csr_next
				end
				a1 = r0
				a1 -= 5
				a0 = mem64[stack + frame.sname]
				invoke sys.strndup
				mem64[stack + frame.sname] = r0
				// Skip private structs
				t0 = mem8[r0]
				if t0 == '_' then
					goto .csr_next
				end
			end

			// Skip exported C-ABI symbols
			a0 = midx
			a1 = mem64[stack + frame.sname]
			invoke is_exported_sym
			if r0 ~= 0 then
				goto .csr_next
			end

			// ---- Rule 8: prefix-stutter ----
			t0 = mem64[stack + frame.skip_stutter]
			if t0 == 0 then
				t0 = 0
				mem64[stack + frame.pfx_k] = t0
				t1 = mem64[stack + frame.npfx]
				while t0 <u t1 do
					addr_stack @a2, frame.pfx_arr
					a1 = mem64[a2 + t0 * 8]
					a0 = mem64[stack + frame.sname]
					invoke cstr_has_ipfx
					if r0 ~= 0 then
						t0 = mem64[stack + frame.pfx_k]
						addr_stack @a2, frame.pfx_arr
						a0 = mem64[a2 + t0 * 8]
						invoke sys.strlen
						t0 = r0
						a0 = mem64[stack + frame.sname]
						a0 += t0
						mem64[stack + frame.stripped] = a0
						// Stripped must start with [A-Za-z]
						t1 = mem8[a0]
						a2 = 0
						if t1 >=u 'a' then
							if t1 <=u 'z' then
								a2 = 1
							end
						end
						if t1 >=u 'A' then
							if t1 <=u 'Z' then
								a2 = 1
							end
						end
						if a2 ~= 0 then
							// Must NOT be a reserved keyword / directive / register / syntax word
							a0 = mem64[stack + frame.stripped]
							invoke is_reserved_ident
							if r0 == 0 then
								// Must NOT collide with an existing symbol in this module
								a0 = midx
								a1 = mem64[stack + frame.stripped]
								invoke core.find_ordinary_sym
								if r0 <s 0 then
									addr.near @a0, r_pfx_stutter
									a1 = file
									a2 = mem64[stack + frame.sline]
									invoke rule_active
									if r0 ~= 0 then
										// Under --unsafe, push tier=2 rename FixEdits across file
										t1 = mem64[state + sapphire.ST_ADV_FLAGS]
										t1 &= sapphire.ADVF_UNSAFE
										if t1 ~= 0 then
											a0 = ctx
											a1 = file
											a2 = mem64[stack + frame.src]
											a3 = mem64[stack + frame.slen]
											a4 = mem64[stack + frame.sname]
											a5 = mem64[stack + frame.stripped]
											invoke push_rename_edits
										end

										// Message: '<sym>' repeats the '<mod>' module name; prefer '<stripped>' (callers already write '<mod>.<stripped>').
										invoke advise.sb_begin
										mem64[stack + frame.sbp] = r0
										a0 = '\''
										invoke advise.sb_ch
										a0 = mem64[stack + frame.sname]
										invoke advise.sb_cstr
										addr.near @a0, msg_stut_1
										invoke advise.sb_cstr
										a0 = mod_name
										invoke advise.sb_cstr
										addr.near @a0, msg_stut_2
										invoke advise.sb_cstr
										a0 = mem64[stack + frame.stripped]
										invoke advise.sb_cstr
										addr.near @a0, msg_stut_3
										invoke advise.sb_cstr
										a0 = mod_name
										invoke advise.sb_cstr
										a0 = '.'
										invoke advise.sb_ch
										a0 = mem64[stack + frame.stripped]
										invoke advise.sb_cstr
										addr.near @a0, msg_stut_4
										invoke advise.sb_cstr
										a0 = mem64[stack + frame.sbp]
										invoke advise.sb_end

										a4 := r0
										a0 = ctx
										addr.near @a1, r_pfx_stutter
										a2 = file
										a3 = mem64[stack + frame.sline]
										a5 = 2
										invoke emit_finding
									end
								end
							end
						end
						break
					end
					t0 = mem64[stack + frame.pfx_k]
					t0 += 1
					mem64[stack + frame.pfx_k] = t0
					t1 = mem64[stack + frame.npfx]
				end
			end

			// ---- Rule 9: c-ism-naming ----
			t0 = 0
			mem64[stack + frame.hit] = t0
			a0 = mem64[stack + frame.sname]
			addr.near @a1, s_NULL
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.hit] = t0
			else
				addr.near @a2, tbl_cism_suf
				a1 = mem64[a2]
				while a1 ~= 0 do
					mem64[stack + frame.pfx_k] = a2
					addr.near @t0, tbl_cism_suf
					a1 += t0
					a0 = mem64[stack + frame.sname]
					invoke cstr_ends_with
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.hit] = t0
						break
					end
					a2 = mem64[stack + frame.pfx_k]
					a2 += 8
					a1 = mem64[a2]
				end
			end
			t0 = mem64[stack + frame.hit]
			if t0 ~= 0 then
				addr.near @a0, r_cism
				a1 = file
				a2 = mem64[stack + frame.sline]
				invoke rule_active
				if r0 ~= 0 then
					invoke advise.sb_begin
					mem64[stack + frame.sbp] = r0
					addr.near @a0, msg_cism_1
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.sname]
					invoke advise.sb_cstr
					addr.near @a0, msg_cism_2
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.sbp]
					invoke advise.sb_end

					a4 := r0
					a0 = ctx
					addr.near @a1, r_cism
					a2 = file
					a3 = mem64[stack + frame.sline]
					a5 = 0
					invoke emit_finding
				end
			end

			// ---- Rule 10: posix-cruft ----
			t0 = 0
			mem64[stack + frame.hit] = t0
			addr.near @a2, tbl_posix
			a1 = mem64[a2]
			while a1 ~= 0 do
				mem64[stack + frame.pfx_k] = a2
				addr.near @t0, tbl_posix
				a1 += t0
				a0 = mem64[stack + frame.sname]
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.hit] = t0
					break
				end
				a2 = mem64[stack + frame.pfx_k]
				a2 += 8
				a1 = mem64[a2]
			end
			t0 = mem64[stack + frame.hit]
			if t0 ~= 0 then
				addr.near @a0, r_posix
				a1 = file
				a2 = mem64[stack + frame.sline]
				invoke rule_active
				if r0 ~= 0 then
					invoke advise.sb_begin
					mem64[stack + frame.sbp] = r0
					addr.near @a0, msg_posix_1
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.sname]
					invoke advise.sb_cstr
					addr.near @a0, msg_posix_2
					invoke advise.sb_cstr
					a0 = mem64[stack + frame.sbp]
					invoke advise.sb_end

					a4 := r0
					a0 = ctx
					addr.near @a1, r_posix
					a2 = file
					a3 = mem64[stack + frame.sline]
					a5 = 0
					invoke emit_finding
				end
			end

			.csr_next:
			idx += 1
			goto .csr_loop
			.csr_ret:
		end
		ret
	end

// ============================================================================
// Rule 11: std-pin-safety (Tier 2)
// ============================================================================

align 4
// check_pin_safety(arg0=ctx, arg1=file, arg2=lines, arg3=nlines, arg4=unused)
check_pin_safety:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, pos: u64, tok_p: u64, tok_n: u64, hit_reg: u64, k: u64, sbp: u64), align 16
			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end

				t0 = 0
				mem64[stack + frame.hit_reg] = t0
				a2 = 0
				a1 = mem64[stack + frame.clen]
				while a2 <u a1 do
					a0 = mem64[stack + frame.cptr]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					if r1 == 0 then
						break
					end
					mem64[stack + frame.tok_p] = r0
					mem64[stack + frame.tok_n] = r1
					t0 = mem8[r0]
					if t0 == '"' then
						a2 = mem64[stack + frame.pos]
						a1 = mem64[stack + frame.clen]
						continue
					end
					// Check against tbl_pin_regs
					addr.near @a3, tbl_pin_regs
					a2 = mem64[a3]
					while a2 ~= 0 do
						mem64[stack + frame.k] = a3
						addr.near @t0, tbl_pin_regs
						a2 += t0
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						invoke tok_ieq
						if r0 ~= 0 then
							a3 = mem64[stack + frame.k]
							t0 = mem64[a3]
							addr.near @a3, tbl_pin_regs
							t0 += a3
							mem64[stack + frame.hit_reg] = t0
							break
						end
						a3 = mem64[stack + frame.k]
						a3 += 8
						a2 = mem64[a3]
					end
					t0 = mem64[stack + frame.hit_reg]
					if t0 ~= 0 then
						break
					end
					a2 = mem64[stack + frame.pos]
					a1 = mem64[stack + frame.clen]
				end

				t0 = mem64[stack + frame.hit_reg]
				if t0 ~= 0 then
					addr.near @a0, r_pin_safe
					a1 = file
					a2 = i
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						invoke advise.sb_begin
						mem64[stack + frame.sbp] = r0
						addr.near @a0, msg_pin_1
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.hit_reg]
						invoke advise.sb_cstr
						addr.near @a0, msg_pin_2
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.sbp]
						invoke advise.sb_end

						a4 := r0
						a0 = ctx
						addr.near @a1, r_pin_safe
						a2 = file
						a3 = i
						a3 += 1
						a5 = 0
						invoke emit_finding
					end
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Rule 12: match-opportunity (Tier 2)
// ============================================================================

align 4
// check_match_opportunity(arg0=ctx, arg1=file, arg2=lines, arg3=nlines, arg4=unused)
check_match_opportunity:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, pos: u64, reg_p: u64, reg_n: u64, j: u64, sub_d: u64, bcnt: u64, tok_p: u64, tok_n: u64, sbp: u64), align 16
			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				// Match `if <reg> == <const 0..4095> then`
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_if
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				if r1 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.reg_p] = r0
				mem64[stack + frame.reg_n] = r1
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				addr.near @a2, kw_eqeq
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				a0 := r0
				a1 := r1
				invoke parse_int_span
				if r1 == 0 then
					i += 1
					continue
				end
				if r0 >u 4095 then
					i += 1
					continue
				end
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				a2 = mem64[stack + frame.pos]
				invoke next_tok_span
				a0 := r0
				a1 := r1
				addr.near @a2, kw_then
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					i += 1
					continue
				end

				// Scan forward for matching `elseif <reg> == <0..4095> then` at sub_d == 0
				t0 = 1
				mem64[stack + frame.bcnt] = t0
				t0 = 0
				mem64[stack + frame.sub_d] = t0
				t0 = i
				t0 += 1
				mem64[stack + frame.j] = t0
				while t0 <s nlines do
					t0 <<= 4
					t0 += lines
					r0 = mem64[t0 + advise_fix.LS_PTR]
					r1 = mem64[t0 + advise_fix.LS_LEN]
					mem64[stack + frame.cptr] = r0
					mem64[stack + frame.clen] = r1
					if r1 == 0 then
						t0 = mem64[stack + frame.j]
						t0 += 1
						mem64[stack + frame.j] = t0
						continue
					end
					a0 := r0
					a1 := r1
					a2 = 0
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					mem64[stack + frame.tok_p] = r0
					mem64[stack + frame.tok_n] = r1

					t0 = mem64[stack + frame.sub_d]
					if t0 == 0 then
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_elseif
						invoke advise_fmt.tok_eq
						if r0 ~= 0 then
							// Check `<reg> == <0..4095> then`
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							a0 := r0
							a1 := r1
							a2 = mem64[stack + frame.reg_p]
							a3 = mem64[stack + frame.reg_n]
							invoke span_eq
							if r0 == 0 then
								break
							end
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							a0 := r0
							a1 := r1
							addr.near @a2, kw_eqeq
							invoke advise_fmt.tok_eq
							if r0 == 0 then
								break
							end
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							a0 := r0
							a1 := r1
							invoke parse_int_span
							if r1 == 0 then
								break
							end
							if r0 >u 4095 then
								break
							end
							t0 = mem64[stack + frame.bcnt]
							t0 += 1
							mem64[stack + frame.bcnt] = t0
							t0 = mem64[stack + frame.j]
							t0 += 1
							mem64[stack + frame.j] = t0
							continue
						end
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_end
						invoke advise_fmt.tok_eq
						if r0 ~= 0 then
							break
						end
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_else
						invoke advise_fmt.tok_eq
						if r0 ~= 0 then
							break
						end
					else
						// sub_d > 0: check `end` or `until`
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_end
						invoke advise_fmt.tok_eq
						if r0 == 0 then
							a0 = mem64[stack + frame.tok_p]
							a1 = mem64[stack + frame.tok_n]
							addr.near @a2, kw_until
							invoke advise_fmt.tok_eq
						end
						if r0 ~= 0 then
							t0 = mem64[stack + frame.sub_d]
							t0 -= 1
							mem64[stack + frame.sub_d] = t0
							t0 = mem64[stack + frame.j]
							t0 += 1
							mem64[stack + frame.j] = t0
							continue
						end
					end

					// Check nested block openers
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, tbl_block_open
					invoke advise_fmt.tok_in_tbl
					if r0 ~= 0 then
						t0 = mem64[stack + frame.sub_d]
						t0 += 1
						mem64[stack + frame.sub_d] = t0
					end

					t0 = mem64[stack + frame.j]
					t0 += 1
					mem64[stack + frame.j] = t0
				end

				t0 = mem64[stack + frame.bcnt]
				if t0 >=u 4 then
					addr.near @a0, r_match_opp
					a1 = file
					a2 = i
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						// Message: Consider using 'match <reg>' instead of a <N>-branch if/elseif chain.
						invoke advise.sb_begin
						mem64[stack + frame.sbp] = r0
						addr.near @a0, msg_match_1
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.reg_p]
						a1 = mem64[stack + frame.reg_n]
						invoke sb_bytes
						addr.near @a0, msg_match_2
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.bcnt]
						invoke advise.sb_u64
						addr.near @a0, msg_match_3
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.sbp]
						invoke advise.sb_end

						a4 := r0
						a0 = ctx
						addr.near @a1, r_match_opp
						a2 = file
						a3 = i
						a3 += 1
						a5 = 0
						invoke emit_finding
					end
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Rule 13: enum-opportunity (Tier 2)
// ============================================================================

align 4
// check_enum_opportunity(arg0=ctx, arg1=file, arg2=lines, arg3=nlines, arg4=unused)
check_enum_opportunity:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, pos: u64, name_p: u64, name_n: u64, cur_pfx_p: u64, cur_pfx_n: u64, run_pfx_p: u64, run_pfx_n: u64, run_start: u64, run_cnt: u64, run_val: u64, parsed_v: u64, is_def: u64, sbp: u64), align 16
			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			t0 = 0
			mem64[stack + frame.run_cnt] = t0
			i = 0
			while i <=s nlines do
				t0 = 0
				mem64[stack + frame.is_def] = t0
				if i <s nlines then
					t0 = i
					t0 <<= 4
					t0 += lines
					r0 = mem64[t0 + advise_fix.LS_PTR]
					r1 = mem64[t0 + advise_fix.LS_LEN]
					mem64[stack + frame.cptr] = r0
					mem64[stack + frame.clen] = r1
					if r1 ~= 0 then
						// `<NAME> = <INT>` with no extra tokens
						a0 := r0
						a1 := r1
						a2 = 0
						invoke next_tok_span
						mem64[stack + frame.pos] = a3
						mem64[stack + frame.name_p] = r0
						mem64[stack + frame.name_n] = r1
						if r1 >=u 3 then
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							a0 := r0
							a1 := r1
							addr.near @a2, kw_eq
							invoke advise_fmt.tok_eq
							if r0 ~= 0 then
								a0 = mem64[stack + frame.cptr]
								a1 = mem64[stack + frame.clen]
								a2 = mem64[stack + frame.pos]
								invoke next_tok_span
								mem64[stack + frame.pos] = a3
								a0 := r0
								a1 := r1
								invoke parse_int_span
								if r1 ~= 0 then
									mem64[stack + frame.parsed_v] = r0
									// Ensure no trailing tokens
									a0 = mem64[stack + frame.cptr]
									a1 = mem64[stack + frame.clen]
									a2 = mem64[stack + frame.pos]
									invoke next_tok_span
									if r1 == 0 then
										// Find first '_' in name (must have >=1 char before and after)
										a0 = mem64[stack + frame.name_p]
										a1 = mem64[stack + frame.name_n]
										a2 = 0
										while a2 <u a1 do
											t0 = mem8[a0 + a2]
											if t0 == '_' then
												break
											end
											a2 += 1
										end
										if a2 >=u 1 then
											t0 = a2
											t0 += 1
											if t0 <u a1 then
												mem64[stack + frame.cur_pfx_p] = a0
												mem64[stack + frame.cur_pfx_n] = a2
												t0 = 1
												mem64[stack + frame.is_def] = t0
											end
										end
									end
								end
							end
						end
					end
				end

				t0 = mem64[stack + frame.is_def]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.run_cnt]
					if t1 ~= 0 then
						// Check same prefix and val == run_val + 1
						a0 = mem64[stack + frame.cur_pfx_p]
						a1 = mem64[stack + frame.cur_pfx_n]
						a2 = mem64[stack + frame.run_pfx_p]
						a3 = mem64[stack + frame.run_pfx_n]
						invoke span_eq
						if r0 ~= 0 then
							t0 = mem64[stack + frame.run_val]
							t0 += 1
							t1 = mem64[stack + frame.parsed_v]
							if t0 == t1 then
								mem64[stack + frame.run_val] = t1
								t0 = mem64[stack + frame.run_cnt]
								t0 += 1
								mem64[stack + frame.run_cnt] = t0
								i += 1
								continue
							end
						end
					end
				end

				// Flush previous run if >= 4
				t0 = mem64[stack + frame.run_cnt]
				if t0 >=u 4 then
					addr.near @a0, r_enum_opp
					a1 = file
					a2 = mem64[stack + frame.run_start]
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						// Message: Consider grouping these <N> sequential '<PFX>' constants into an 'enum'.
						invoke advise.sb_begin
						mem64[stack + frame.sbp] = r0
						addr.near @a0, msg_enum_1
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.run_cnt]
						invoke advise.sb_u64
						addr.near @a0, msg_enum_2
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.run_pfx_p]
						a1 = mem64[stack + frame.run_pfx_n]
						invoke sb_bytes
						addr.near @a0, msg_enum_3
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.sbp]
						invoke advise.sb_end

						a4 := r0
						a0 = ctx
						addr.near @a1, r_enum_opp
						a2 = file
						a3 = mem64[stack + frame.run_start]
						a3 += 1
						a5 = 0
						invoke emit_finding
					end
				end

				// Start new run if is_def, else reset
				t0 = mem64[stack + frame.is_def]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.cur_pfx_p]
					mem64[stack + frame.run_pfx_p] = t1
					t1 = mem64[stack + frame.cur_pfx_n]
					mem64[stack + frame.run_pfx_n] = t1
					mem64[stack + frame.run_start] = i
					t1 = 1
					mem64[stack + frame.run_cnt] = t1
					t1 = mem64[stack + frame.parsed_v]
					mem64[stack + frame.run_val] = t1
				else
					t1 = 0
					mem64[stack + frame.run_cnt] = t1
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Rule 14: manual-prologue (Tier 2)
// ============================================================================

align 4
// check_manual_prologue(arg0=ctx, arg1=file, arg2=lines, arg3=nlines, arg4=unused)
check_manual_prologue:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, pos: u64, tok_p: u64, tok_n: u64, in_frame: u64, fdepth: u64, j: u64, lim: u64), align 16
			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			t0 = 0
			mem64[stack + frame.in_frame] = t0
			mem64[stack + frame.fdepth] = t0
			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				mem64[stack + frame.tok_p] = r0
				mem64[stack + frame.tok_n] = r1

				// Track `frame ... end`
				a0 := r0
				a1 := r1
				addr.near @a2, kw_frame
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.in_frame]
					t0 += 1
					mem64[stack + frame.in_frame] = t0
					i += 1
					continue
				end
				t0 = mem64[stack + frame.in_frame]
				if t0 >s 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_end
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.fdepth]
						if t0 >s 0 then
							t0 -= 1
							mem64[stack + frame.fdepth] = t0
						else
							t0 = mem64[stack + frame.in_frame]
							t0 -= 1
							mem64[stack + frame.in_frame] = t0
						end
					else
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, tbl_block_open
						invoke advise_fmt.tok_in_tbl
						if r0 ~= 0 then
							t0 = mem64[stack + frame.fdepth]
							t0 += 1
							mem64[stack + frame.fdepth] = t0
						end
					end
					i += 1
					continue
				end

				// Outside frame: check `push rbx`, `push rbp`, or `stp x29, x30`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_push
				invoke tok_ieq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.tok_p] = r0
					mem64[stack + frame.tok_n] = r1
					a0 := r0
					a1 := r1
					addr.near @a2, kw_rbx
					invoke tok_ieq
					if r0 ~= 0 then
						t0 = 1
					else
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_rbp
						invoke tok_ieq
						if r0 ~= 0 then
							t0 = 1
						else
							t0 = 0
						end
					end
				else
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_stp
					invoke tok_ieq
					if r0 ~= 0 then
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.clen]
						a2 = mem64[stack + frame.pos]
						invoke next_tok_span
						mem64[stack + frame.pos] = a3
						a0 := r0
						a1 := r1
						addr.near @a2, kw_x29
						invoke tok_ieq
						if r0 ~= 0 then
							t0 = 1
						else
							t0 = 0
						end
					else
						t0 = 0
					end
				end

				if t0 ~= 0 then
					// Look ahead up to 4 lines for `sub rsp` or `sub sp`
					t0 = i
					t0 += 1
					mem64[stack + frame.j] = t0
					t0 = i
					t0 += 5
					if t0 >s nlines then
						t0 = nlines
					end
					mem64[stack + frame.lim] = t0
					t0 = mem64[stack + frame.j]
					a2 = mem64[stack + frame.lim]
					while t0 <s a2 do
						t0 <<= 4
						t0 += lines
						r0 = mem64[t0 + advise_fix.LS_PTR]
						r1 = mem64[t0 + advise_fix.LS_LEN]
						mem64[stack + frame.cptr] = r0
						mem64[stack + frame.clen] = r1
						if r1 ~= 0 then
							a0 := r0
							a1 := r1
							a2 = 0
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							a0 := r0
							a1 := r1
							addr.near @a2, kw_sub
							invoke tok_ieq
							if r0 ~= 0 then
								a0 = mem64[stack + frame.cptr]
								a1 = mem64[stack + frame.clen]
								a2 = mem64[stack + frame.pos]
								invoke next_tok_span
								mem64[stack + frame.tok_p] = r0
								mem64[stack + frame.tok_n] = r1
								a0 := r0
								a1 := r1
								addr.near @a2, kw_rsp
								invoke tok_ieq
								if r0 == 0 then
									a0 = mem64[stack + frame.tok_p]
									a1 = mem64[stack + frame.tok_n]
									addr.near @a2, kw_sp
									invoke tok_ieq
								end
								if r0 ~= 0 then
									addr.near @a0, r_man_pro
									a1 = file
									a2 = i
									a2 += 1
									invoke rule_active
									if r0 ~= 0 then
										a0 = ctx
										addr.near @a1, r_man_pro
										a2 = file
										a3 = i
										a3 += 1
										addr.near @a4, msg_man_pro
										a5 = 0
										invoke emit_finding
									end
									i = mem64[stack + frame.j]
									break
								end
							end
						end
						t0 = mem64[stack + frame.j]
						t0 += 1
						mem64[stack + frame.j] = t0
						a2 = mem64[stack + frame.lim]
					end
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Rule 15: manual-iat-table (Tier 2)
// ============================================================================

align 4
// check_manual_iat(arg0=ctx, arg1=file, arg2=lines, arg3=nlines, arg4=unused)
check_manual_iat:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, pos: u64, has_dll: u64, iat_line: u64, idt_line: u64, tok_p: u64, tok_n: u64, in_iat_idt: u64, has_data: u64), align 16
			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			t0 = 0
			mem64[stack + frame.has_dll] = t0
			mem64[stack + frame.iat_line] = t0
			mem64[stack + frame.idt_line] = t0
			mem64[stack + frame.in_iat_idt] = t0
			mem64[stack + frame.has_data] = t0

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				mem64[stack + frame.tok_p] = r0
				mem64[stack + frame.tok_n] = r1

				a0 := r0
				a1 := r1
				addr.near @a2, kw_dll_import
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.has_dll] = t0
					break
				end

				t0 = mem64[stack + frame.in_iat_idt]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_end
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t0 = 0
						mem64[stack + frame.in_iat_idt] = t0
					else
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_emit
						invoke advise_fmt.tok_eq
						if r0 == 0 then
							t0 = 1
							mem64[stack + frame.has_data] = t0
						end
					end
					i += 1
					continue
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_region
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.tok_p] = r0
					mem64[stack + frame.tok_n] = r1
					a0 := r0
					a1 := r1
					addr.near @a2, kw_iat
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.in_iat_idt] = t0
						t0 = mem64[stack + frame.iat_line]
						if t0 == 0 then
							t0 = i
							t0 += 1
							mem64[stack + frame.iat_line] = t0
						end
					else
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_idt
						invoke advise_fmt.tok_eq
						if r0 ~= 0 then
							t0 = 1
							mem64[stack + frame.in_iat_idt] = t0
							t0 = mem64[stack + frame.idt_line]
							if t0 == 0 then
								t0 = i
								t0 += 1
								mem64[stack + frame.idt_line] = t0
							end
						end
					end
				end
				i += 1
			end

			t0 = mem64[stack + frame.has_dll]
			if t0 == 0 then
				t0 = mem64[stack + frame.has_data]
				if t0 ~= 0 then
					a2 = mem64[stack + frame.iat_line]
					a3 = mem64[stack + frame.idt_line]
					if a2 ~= 0 then
						if a3 ~= 0 then
							if a3 <u a2 then
								a2 = a3
							end
							mem64[stack + frame.iat_line] = a2
							addr.near @a0, r_man_iat
							a1 = file
							invoke rule_active
							if r0 ~= 0 then
								a0 = ctx
								addr.near @a1, r_man_iat
								a2 = file
								a3 = mem64[stack + frame.iat_line]
								addr.near @a4, msg_man_iat
								a5 = 0
								invoke emit_finding
							end
						end
					end
				end
			end
		end
		ret
	end

// ============================================================================
// Top-Level Entry: run_lint(arg0=AdviseCtx*, arg1=pin_only)
// ============================================================================

align 4
run_lint:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, flg @ abi.s1, midx @ abi.s2, mlen @ abi.s3, file @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pin_only: u64, src: u64, slen: u64, lines: u64, nlines: u64, tlines: u64, do_pin: u64, modp: u64), align 16
			ctx = a0
			mem64[stack + frame.pin_only] = a1
			flg = mem64[state + sapphire.ST_ADV_FLAGS]

			mlen = mem64[state + sapphire.ST_MOD_LEN]
			midx = 0
			while midx <s mlen do
				a0 = midx
				a1 = flg
				invoke advise_fix.should_touch_mod
				if r0 ~= 0 then
					a0 = midx
					invoke core.mod_ptr
					mem64[stack + frame.modp] = r0
					file = mem64[r0 + sapphire.MOD_PATH]
					t0 = mem64[r0 + sapphire.MOD_SRC]
					mem64[stack + frame.src] = t0
					if file ~= 0 then
						if t0 ~= 0 then
							// Check if std-pin-safety applies to this module
							t0 = flg
							t0 &= sapphire.ADVF_PIN_SAFE
							if t0 ~= 0 then
								t0 = 1
							else
								a0 = file
								invoke advise_fix.path_is_std
								t0 = r0
								if t0 == 0 then
									a0 = mem64[stack + frame.modp]
									a0 = mem64[a0 + sapphire.MOD_NORM]
									if a0 ~= 0 then
										invoke advise_fix.path_is_std
										t0 = r0
									end
								end
							end
							mem64[stack + frame.do_pin] = t0

							// Skip line splitting/trimming when pin_only != 0 and do_pin == 0
							if t0 == 0 then
								a0 = mem64[stack + frame.pin_only]
								if a0 ~= 0 then
									midx += 1
									continue
								end
							end

							a0 = mem64[stack + frame.src]
							invoke sys.strlen
							mem64[stack + frame.slen] = r0

							a1 = r0
							a0 = mem64[stack + frame.src]
							invoke advise_fix.split_lines
							mem64[stack + frame.lines] = r0
							mem64[stack + frame.nlines] = r1

							a0 := r0
							a1 := r1
							invoke build_trimmed_lines
							mem64[stack + frame.tlines] = r0
							mem64[ctx + advise.AC_TRIM_LINES] = r0

							t0 = mem64[stack + frame.do_pin]
							if t0 ~= 0 then
								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.tlines]
								a3 = mem64[stack + frame.nlines]
								a4 = 0
								invoke check_pin_safety
							end

							t0 = mem64[stack + frame.pin_only]
							if t0 == 0 then
								// Tier-1 auto-fixable rules
								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = mem64[stack + frame.lines]
								a5 = mem64[stack + frame.nlines]
								invoke check_redundant_bits64

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = mem64[stack + frame.lines]
								a5 = mem64[stack + frame.nlines]
								invoke check_redundant_sys_trap

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = mem64[stack + frame.lines]
								a5 = mem64[stack + frame.nlines]
								invoke check_contract_volatile_gp

								a0 = ctx
								a1 = midx
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = mem64[stack + frame.lines]
								a5 = mem64[stack + frame.nlines]
								invoke check_dead_import

								a0 = ctx
								a1 = midx
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = mem64[stack + frame.lines]
								a5 = mem64[stack + frame.nlines]
								invoke check_relative_pkg_import

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = mem64[stack + frame.lines]
								a5 = mem64[stack + frame.nlines]
								invoke check_hydro_drift

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.lines]
								a3 = mem64[stack + frame.nlines]
								invoke check_hydro_zero_hash

								a0 = ctx
								a1 = midx
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = mem64[stack + frame.lines]
								a5 = mem64[stack + frame.nlines]
								invoke check_tail_jump_alias

								// Tier-2 rules
								a0 = ctx
								a1 = midx
								a2 = mem64[stack + frame.src]
								a3 = mem64[stack + frame.slen]
								a4 = 0
								invoke check_symbol_rules

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.tlines]
								a3 = mem64[stack + frame.nlines]
								a4 = 0
								invoke check_match_opportunity

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.tlines]
								a3 = mem64[stack + frame.nlines]
								a4 = 0
								invoke check_enum_opportunity

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.tlines]
								a3 = mem64[stack + frame.nlines]
								a4 = 0
								invoke check_manual_prologue

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.tlines]
								a3 = mem64[stack + frame.nlines]
								a4 = 0
								invoke check_manual_iat

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.tlines]
								a3 = mem64[stack + frame.nlines]
								invoke check_win64_shadow_rsp

								a0 = ctx
								a1 = file
								a2 = mem64[stack + frame.tlines]
								a3 = mem64[stack + frame.nlines]
								invoke check_abi_div_clobber

								t0 = flg
								t0 &= sapphire.ADVF_INTENT
								if t0 ~= 0 then
									a0 = ctx
									a1 = file
									a2 = mem64[stack + frame.tlines]
									a3 = mem64[stack + frame.nlines]
									invoke check_dead_frame_slots
								end
							end
						end
					end
				end
				midx += 1
			end
		end
		ret
	end

// ============================================================================
// Win64 Shadow-Space Raw RSP Access Inside `frame locals(...)`
// ============================================================================

align 4
// check_win64_shadow_rsp(arg0=ctx, arg1=file, arg2=tlines, arg3=nlines)
// Block stack states: 0=other, 1=frame (no locals), 2=frame (with locals),
// 3=conditional unmatched-skipping, 4=conditional active-matched, 5=conditional already-matched-skipping.
check_win64_shadow_rsp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, pos: u64, tok_p: u64, tok_n: u64, blk_stk: u64, blk_cap: u64, btop: u64, p_val: u64, loc_cnt: u64, skip_cnt: u64, bpos: u64, bend: u64, has_sp: u64, has_fr: u64, off_val: u64), align 16
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 ~= sapphire.ABI_WIN64_X64 then
				goto .w64_done
			end
			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			a0 = 64
			mem64[stack + frame.blk_cap] = a0
			invoke sys.alloc
			mem64[stack + frame.blk_stk] = r0

			t0 = 0
			mem64[stack + frame.btop] = t0
			mem64[stack + frame.loc_cnt] = t0
			mem64[stack + frame.skip_cnt] = t0
			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				r0 = mem64[t0 + advise_fix.LS_PTR]
				r1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end
				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				mem64[stack + frame.tok_p] = r0
				mem64[stack + frame.tok_n] = r1

				// Track `end` and `until` (closes `repeat`)
				a0 := r0
				a1 := r1
				addr.near @a2, kw_end
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_until
					invoke advise_fmt.tok_eq
				end
				if r0 ~= 0 then
					t0 = mem64[stack + frame.btop]
					if t0 >s 0 then
						t0 -= 1
						mem64[stack + frame.btop] = t0
						a0 = mem64[stack + frame.blk_stk]
						t1 = mem8[a0 + t0]
						if t1 == 2 then
							t1 = mem64[stack + frame.loc_cnt]
							if t1 >s 0 then
								t1 -= 1
								mem64[stack + frame.loc_cnt] = t1
							end
						elseif t1 == 3 then
							goto .w64_dec_skip
						elseif t1 == 5 then
							.w64_dec_skip:
							t1 = mem64[stack + frame.skip_cnt]
							if t1 >s 0 then
								t1 -= 1
								mem64[stack + frame.skip_cnt] = t1
							end
						end
					end
					i += 1
					continue
				end

				// Track `if_abi` / `if_arch` to skip non-win64_x64 / non-x86 branches
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_if_abi
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.tok_p] = r0
					mem64[stack + frame.tok_n] = r1
					a0 := r0
					a1 := r1
					addr.near @a2, tbl_w64_abi
					invoke advise_fmt.tok_in_tbl
					t1 = 3
					if r0 ~= 0 then
						t1 = 4
					end
					mem64[stack + frame.p_val] = t1
					goto .w64_push_stk
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_if_arch
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					a0 := r0
					a1 := r1
					addr.near @a2, tbl_x86_arch
					invoke advise_fmt.tok_in_tbl
					t1 = 3
					if r0 ~= 0 then
						t1 = 4
					end
					mem64[stack + frame.p_val] = t1
					goto .w64_push_stk
				end

				// Track `elseif_abi` / `elseif_arch` with 3-state machine (3=unmatched, 4=active, 5=already-matched)
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_elseif_abi
				invoke advise_fmt.tok_eq
				t1 = 1
				if r0 == 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_elseif_arch
					invoke advise_fmt.tok_eq
					t1 = 2
				end
				if r0 ~= 0 then
					mem64[stack + frame.p_val] = t1
					t0 = mem64[stack + frame.btop]
					if t0 >s 0 then
						t0 -= 1
						a0 = mem64[stack + frame.blk_stk]
						t1 = mem8[a0 + t0]
						if t1 == 4 then
							t1 = 5
							mem8[a0 + t0] = t1
							t1 = mem64[stack + frame.skip_cnt]
							t1 += 1
							mem64[stack + frame.skip_cnt] = t1
						elseif t1 == 3 then
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.tok_p] = r0
							mem64[stack + frame.tok_n] = r1
							t1 = mem64[stack + frame.p_val]
							if t1 == 1 then
								a0 := r0
								a1 := r1
								addr.near @a2, tbl_w64_abi
								invoke advise_fmt.tok_in_tbl
							else
								a0 := r0
								a1 := r1
								addr.near @a2, tbl_x86_arch
								invoke advise_fmt.tok_in_tbl
							end
							if r0 ~= 0 then
								t0 = mem64[stack + frame.btop]
								t0 -= 1
								a0 = mem64[stack + frame.blk_stk]
								t1 = 4
								mem8[a0 + t0] = t1
								t1 = mem64[stack + frame.skip_cnt]
								if t1 >s 0 then
									t1 -= 1
									mem64[stack + frame.skip_cnt] = t1
								end
							end
						end
					end
					i += 1
					continue
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_else
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.btop]
					if t0 >s 0 then
						t0 -= 1
						a0 = mem64[stack + frame.blk_stk]
						t1 = mem8[a0 + t0]
						if t1 == 3 then
							t1 = 4
							mem8[a0 + t0] = t1
							t1 = mem64[stack + frame.skip_cnt]
							if t1 >s 0 then
								t1 -= 1
								mem64[stack + frame.skip_cnt] = t1
							end
						elseif t1 == 4 then
							t1 = 5
							mem8[a0 + t0] = t1
							t1 = mem64[stack + frame.skip_cnt]
							t1 += 1
							mem64[stack + frame.skip_cnt] = t1
						end
					end
					i += 1
					continue
				end

				// Track `frame`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_frame
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.p_val] = t0
					.w64_flp:
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					if r1 == 0 then
						goto .w64_push_stk
					end
					mem64[stack + frame.pos] = a3
					a0 := r0
					a1 := r1
					addr.near @a2, kw_locals
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t0 = 2
						mem64[stack + frame.p_val] = t0
						goto .w64_push_stk
					end
					goto .w64_flp
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, tbl_w64_open
				invoke advise_fmt.tok_in_tbl
				if r0 == 0 then
					// Also recognize `label: do`
					t0 = mem64[stack + frame.tok_p]
					t1 = mem64[stack + frame.tok_n]
					if t1 >s 1 then
						t1 -= 1
						t0 = mem8[t0 + t1]
						if t0 == ':' then
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							a0 := r0
							a1 := r1
							addr.near @a2, kw_do
							invoke advise_fmt.tok_eq
						end
					end
				end
				if r0 ~= 0 then
					t0 = 0
					mem64[stack + frame.p_val] = t0
					.w64_push_stk:
					a0 = mem64[stack + frame.blk_stk]
					a1 = mem64[stack + frame.btop]
					a2 = mem64[stack + frame.blk_cap]
					a3 = 1
					invoke advise_fmt.fmt_grow_buf
					mem64[stack + frame.blk_stk] = r0
					mem64[stack + frame.blk_cap] = r1
					t0 = mem64[stack + frame.btop]
					t1 = mem64[stack + frame.p_val]
					mem8[r0 + t0] = t1
					t0 += 1
					mem64[stack + frame.btop] = t0
					if t1 == 2 then
						t1 = mem64[stack + frame.loc_cnt]
						t1 += 1
						mem64[stack + frame.loc_cnt] = t1
					elseif t1 == 3 then
						t1 = mem64[stack + frame.skip_cnt]
						t1 += 1
						mem64[stack + frame.skip_cnt] = t1
					end
					i += 1
					continue
				end

				// Inside active `frame ... locals(...)` on win64_x64: scan `[...]`
				t0 = mem64[stack + frame.skip_cnt]
				if t0 ~= 0 then
					i += 1
					continue
				end
				t0 = mem64[stack + frame.loc_cnt]
				if t0 == 0 then
					i += 1
					continue
				end

				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.clen]
				t0 = 0
				while t0 <s a1 do
					t1 = mem8[a0 + t0]
					if t1 == '"' then
						// Skip string literal so `"bad [rsp + 0]"` is never scanned
						t0 += 1
						while t0 <s a1 do
							t1 = mem8[a0 + t0]
							if t1 == '\\' then
								t0 += 2
								continue
							end
							if t1 == '"' then
								break
							end
							t0 += 1
						end
					elseif t1 == '[' then
						t0 += 1
						mem64[stack + frame.bpos] = t0
						a2 = 0
						while t0 <s a1 do
							t1 = mem8[a0 + t0]
							if t1 == ']' then
								break
							end
							match t1
								when '*', '/', '<', '>', '-', '|', '&', '^', '~' then
									a2 = 1
							end
							t0 += 1
						end
						mem64[stack + frame.bend] = t0
						t1 = 0
						mem64[stack + frame.has_sp] = t1
						mem64[stack + frame.has_fr] = a2
						mem64[stack + frame.off_val] = t1
						if a2 ~= 0 then
							goto .w64_bdone
						end
						.w64_blp:
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.bend]
						a2 = mem64[stack + frame.bpos]
						if a2 >=s a1 then
							goto .w64_bdone
						end
						invoke next_tok_span
						if r1 == 0 then
							goto .w64_bdone
						end
						mem64[stack + frame.bpos] = a3
						mem64[stack + frame.tok_p] = r0
						mem64[stack + frame.tok_n] = r1

						if r1 >s 6 then
							a0 := r0
							a1 = 6
							addr.near @a2, kw_frame_dot
							invoke advise_fmt.tok_eq
							if r0 ~= 0 then
								t1 = 1
								mem64[stack + frame.has_fr] = t1
								goto .w64_blp
							end
						end

						// Ignore `+` operator inside [...]
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						if a1 == 1 then
							t0 = mem8[a0]
							if t0 == '+' then
								goto .w64_blp
							end
						end

						// Parse numeric offset token inside [...] (decimal or 0x hex)
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						t0 = mem8[a0]
						if t0 >=s '0' then
							if t0 <=s '9' then
								a2 = 0
								a3 = 0
								if a1 >s 2 then
									if t0 == '0' then
										t1 = mem8[a0 + 1]
										t1 |= 32
										if t1 == 'x' then
											a3 = 2
										end
									end
								end
								if a3 == 2 then
									while a3 <s a1 do
										t0 = mem8[a0 + a3]
										if t0 >=s '0' then
											if t0 <=s '9' then
												t0 -= '0'
											else
												t0 |= 32
												if t0 >=s 'a' then
													if t0 <=s 'f' then
														t0 -= 'a'
														t0 += 10
													else
														break
													end
												else
													break
												end
											end
										else
											break
										end
										a2 <<= 4
										a2 += t0
										a3 += 1
									end
								else
									while a3 <s a1 do
										t0 = mem8[a0 + a3]
										if t0 <s '0' then
											t1 = 1
											mem64[stack + frame.has_fr] = t1
											break
										end
										if t0 >s '9' then
											t1 = 1
											mem64[stack + frame.has_fr] = t1
											break
										end
										t0 -= '0'
										t1 = a2
										a2 <<= 3
										t1 <<= 1
										a2 += t1
										a2 += t0
										a3 += 1
									end
								end
								t0 = mem64[stack + frame.off_val]
								t0 += a2
								mem64[stack + frame.off_val] = t0
								goto .w64_blp
							end
						end

						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_rsp
						invoke tok_ieq
						if r0 == 0 then
							a0 = mem64[stack + frame.tok_p]
							a1 = mem64[stack + frame.tok_n]
							addr.near @a2, kw_stack
							invoke tok_ieq
						end
						if r0 ~= 0 then
							t1 = 1
							mem64[stack + frame.has_sp] = t1
						else
							// Unknown symbolic/index token inside [...] -> conservatively skip
							t1 = 1
							mem64[stack + frame.has_fr] = t1
						end
						goto .w64_blp

						.w64_bdone:
						t0 = mem64[stack + frame.has_sp]
						if t0 ~= 0 then
							t1 = mem64[stack + frame.has_fr]
							if t1 == 0 then
								t0 = mem64[stack + frame.off_val]
								if t0 <u 32 then
									addr.near @a0, r_w64_rsp
									a1 = file
									a2 = i
									a2 += 1
									invoke rule_active
									if r0 ~= 0 then
										a0 = ctx
										addr.near @a1, r_w64_rsp
										a2 = file
										a3 = i
										a3 += 1
										addr.near @a4, msg_w64_rsp
										a5 = 0
										invoke emit_finding
									end
									break
								end
							end
						end
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.clen]
						t0 = mem64[stack + frame.bend]
					end
					t0 += 1
				end
				i += 1
			end
			.w64_done:
		end
		ret
	end

// ============================================================================
// Hydro Provenance Zero/Malformed BLAKE3 Digest Check
// ============================================================================

align 4
// check_hydro_zero_hash(arg0=ctx, arg1=file, arg2=lines, arg3=nlines)
check_hydro_zero_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_blk: u64, lptr: u64, llen: u64, saw_b3: u64), align 16
			ctx = a0
			file = a1
			lines = a2
			nlines = a3
			t0 = 0
			mem64[stack + frame.in_blk] = t0

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				a0 = mem64[t0 + advise_fix.LS_PTR]
				a1 = mem64[t0 + advise_fix.LS_LEN]
				// Strip trailing CR
				if a1 >u 0 then
					t0 = a1
					t0 -= 1
					t0 = mem8[a0 + t0]
					if t0 == 13 then
						a1 -= 1
					end
				end
				// Skip leading ws
				while a1 >u 0 do
					t0 = mem8[a0]
					if t0 == ' ' then
						a0 += 1
						a1 -= 1
					elseif t0 == 9 then
						a0 += 1
						a1 -= 1
					else
						break
					end
				end
				// Must start with "// @hydro-" (10 bytes)
				if a1 <u 10 then
					i += 1
					continue
				end
				mem64[stack + frame.lptr] = a0
				mem64[stack + frame.llen] = a1
				addr.near @a2, s_hp_pfx
				a3 = 0
				while a3 <u 10 do
					t0 = mem8[a0 + a3]
					t1 = mem8[a2 + a3]
					if t0 ~= t1 then
						break
					end
					a3 += 1
				end
				if a3 ~= 10 then
					i += 1
					continue
				end

				t0 = mem64[stack + frame.in_blk]
				if t0 == 0 then
					if a1 >=u 23 then
						addr.near @a2, s_hp_start
						a3 = 0
						while a3 <u 23 do
							t0 = mem8[a0 + a3]
							t1 = mem8[a2 + a3]
							if t0 ~= t1 then
								break
							end
							a3 += 1
						end
						if a3 == 23 then
							t0 = 1
							mem64[stack + frame.in_blk] = t0
						end
					end
					i += 1
					continue
				end

				// Inside block: check "// @hydro-provenance-end" (24 bytes)
				if a1 >=u 24 then
					addr.near @a2, s_hp_end
					a3 = 0
					while a3 <u 24 do
						t0 = mem8[a0 + a3]
						t1 = mem8[a2 + a3]
						if t0 ~= t1 then
							break
						end
						a3 += 1
					end
					if a3 == 24 then
						t0 = 0
						mem64[stack + frame.in_blk] = t0
						i += 1
						continue
					end
				end

				// Check "// @hydro-tool " (15 bytes) or "// @hydro-input " (16 bytes)
				a4 = 0
				if a1 >=u 15 then
					addr.near @a2, s_hp_tool
					a3 = 0
					while a3 <u 15 do
						t0 = mem8[a0 + a3]
						t1 = mem8[a2 + a3]
						if t0 ~= t1 then
							break
						end
						a3 += 1
					end
					if a3 == 15 then
						a4 = 15
					end
				end
				if a4 == 0 then
					if a1 >=u 16 then
						addr.near @a2, s_hp_input
						a3 = 0
						while a3 <u 16 do
							t0 = mem8[a0 + a3]
							t1 = mem8[a2 + a3]
							if t0 ~= t1 then
								break
							end
							a3 += 1
						end
						if a3 == 16 then
							a4 = 16
						end
					end
				end
				if a4 == 0 then
					i += 1
					continue
				end

				// Scan whitespace-delimited tokens from offset a4 to a1 for valid non-zero blake3=<64 hex>
				t0 = 0
				mem64[stack + frame.saw_b3] = t0
				while a4 <u a1 do
					// Skip ws
					while a4 <u a1 do
						t0 = mem8[a0 + a4]
						if t0 ~= ' ' then
							if t0 ~= 9 then
								break
							end
						end
						a4 += 1
					end
					if a4 >=u a1 then
						break
					end
					// Find token end in a5
					a5 = a4
					while a5 <u a1 do
						t0 = mem8[a0 + a5]
						if t0 == ' ' then
							break
						end
						if t0 == 9 then
							break
						end
						a5 += 1
					end
					// Check if token starts with "blake3=" (7 bytes)
					t0 = a5
					t0 -= a4
					if t0 >=u 7 then
						addr.near @a2, s_hp_b3
						a3 = 0
						while a3 <u 7 do
							t1 = a4
							t1 += a3
							t0 = mem8[a0 + t1]
							t1 = mem8[a2 + a3]
							if t0 ~= t1 then
								break
							end
							a3 += 1
						end
						if a3 == 7 then
							t0 = 0
							mem64[stack + frame.saw_b3] = t0
							t0 = a5
							t0 -= a4
							t0 -= 7
							if t0 == 64 then
								a2 = a4
								a2 += 7
								a3 = 0
								while a3 <u 64 do
									t1 = a2
									t1 += a3
									t0 = mem8[a0 + t1]
									if t0 >=u '0' then
										if t0 <=u '9' then
											if t0 ~= '0' then
												t1 = 1
												mem64[stack + frame.saw_b3] = t1
											end
											a3 += 1
											continue
										end
									end
									if t0 >=u 'a' then
										if t0 <=u 'f' then
											t1 = 1
											mem64[stack + frame.saw_b3] = t1
											a3 += 1
											continue
										end
									end
									if t0 >=u 'A' then
										if t0 <=u 'F' then
											t1 = 1
											mem64[stack + frame.saw_b3] = t1
											a3 += 1
											continue
										end
									end
									break
								end
								if a3 ~= 64 then
									t0 = 0
									mem64[stack + frame.saw_b3] = t0
								end
							end
						end
					end
					a4 = a5
				end

				t0 = mem64[stack + frame.saw_b3]
				if t0 == 0 then
					addr.near @a0, r_hydro_zero_hash
					a1 = file
					a2 = i
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						a0 = ctx
						addr.near @a1, r_hydro_zero_hash
						a2 = file
						a3 = i
						a3 += 1
						addr.near @a4, msg_hydro_zero_hash
						a5 = 0
						invoke emit_finding
					end
				end
				i += 1
			end
		end
		ret
	end

// ============================================================================
// Dead Frame Local Slot Detection (--intent gated)
// ============================================================================

align 4
// check_dead_frame_slots(arg0=ctx, arg1=file, arg2=tlines, arg3=nlines)
check_dead_frame_slots:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, loc_s: u64, loc_e: u64, body_e: u64, j: u64, depth: u64, has_addr: u64, lptr: u64, llen: u64, pos: u64, tok_p: u64, tok_n: u64, p: u64, name_s: u64, name_n: u64, k: u64, used: u64, sbp: u64), align 16
			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				a0 = mem64[t0 + advise_fix.LS_PTR]
				a1 = mem64[t0 + advise_fix.LS_LEN]
				if a1 <u 14 then
					i += 1
					continue
				end
				mem64[stack + frame.cptr] = a0
				mem64[stack + frame.clen] = a1

				// Line must start with "frame " or "frame\t"
				t0 = mem8[a0]
				if t0 ~= 'f' then
					i += 1
					continue
				end
				t0 = mem8[a0 + 1]
				if t0 ~= 'r' then
					i += 1
					continue
				end
				t0 = mem8[a0 + 2]
				if t0 ~= 'a' then
					i += 1
					continue
				end
				t0 = mem8[a0 + 3]
				if t0 ~= 'm' then
					i += 1
					continue
				end
				t0 = mem8[a0 + 4]
				if t0 ~= 'e' then
					i += 1
					continue
				end
				t0 = mem8[a0 + 5]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						i += 1
						continue
					end
				end

				// Search for "locals(" inside cptr[6..clen)
				a2 = 6
				t0 = 0
				mem64[stack + frame.loc_s] = t0
				while a2 <u a1 do
					t0 = a2
					t0 += 7
					if t0 >u a1 then
						break
					end
					t0 = mem8[a0 + a2]
					if t0 == 'l' then
						t1 = a0
						t1 += a2
						t0 = mem8[t1 + 1]
						if t0 == 'o' then
							t0 = mem8[t1 + 2]
							if t0 == 'c' then
								t0 = mem8[t1 + 3]
								if t0 == 'a' then
									t0 = mem8[t1 + 4]
									if t0 == 'l' then
										t0 = mem8[t1 + 5]
										if t0 == 's' then
											t0 = mem8[t1 + 6]
											if t0 == '(' then
												// Ensure preceded by non-word-cont char
												a3 = a2
												a3 -= 1
												mem64[stack + frame.p] = a2
												a0 = mem8[a0 + a3]
												invoke is_word_cont
												t1 := r0
												a0 = mem64[stack + frame.cptr]
												a1 = mem64[stack + frame.clen]
												a2 = mem64[stack + frame.p]
												if t1 == 0 then
													t0 = a2
													t0 += 7
													mem64[stack + frame.loc_s] = t0
													break
												end
											end
										end
									end
								end
							end
						end
					end
					a2 += 1
				end

				a2 = mem64[stack + frame.loc_s]
				if a2 == 0 then
					i += 1
					continue
				end

				// Find matching ')' for locals(...)
				a3 = 1
				a4 = 0
				while a2 <u a1 do
					t0 = mem8[a0 + a2]
					if t0 == '(' then
						a3 += 1
					elseif t0 == ')' then
						a3 -= 1
						if a3 == 0 then
							a4 = a2
							break
						end
					end
					a2 += 1
				end
				if a4 == 0 then
					i += 1
					continue
				end
				mem64[stack + frame.loc_e] = a4

				// Scan frame body from i+1 until matching `end` (depth == 0), checking address-taken idioms
				t0 = 1
				mem64[stack + frame.depth] = t0
				t0 = 0
				mem64[stack + frame.has_addr] = t0
				t0 = i
				t0 += 1
				mem64[stack + frame.j] = t0
				while t0 <s nlines do
					t1 = t0
					t1 <<= 4
					t1 += lines
					a0 = mem64[t1 + advise_fix.LS_PTR]
					a1 = mem64[t1 + advise_fix.LS_LEN]
					mem64[stack + frame.lptr] = a0
					mem64[stack + frame.llen] = a1
					if a1 == 0 then
						t0 = mem64[stack + frame.j]
						t0 += 1
						mem64[stack + frame.j] = t0
						continue
					end

					a2 = 0
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					mem64[stack + frame.tok_p] = r0
					mem64[stack + frame.tok_n] = r1

					// Check `end` / `until`
					a0 := r0
					a1 := r1
					addr.near @a2, kw_end
					invoke advise_fmt.tok_eq
					if r0 == 0 then
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_until
						invoke advise_fmt.tok_eq
					end
					if r0 ~= 0 then
						t0 = mem64[stack + frame.depth]
						t0 -= 1
						mem64[stack + frame.depth] = t0
						if t0 == 0 then
							t1 = mem64[stack + frame.j]
							mem64[stack + frame.body_e] = t1
							break
						end
						t0 = mem64[stack + frame.j]
						t0 += 1
						mem64[stack + frame.j] = t0
						continue
					end

					// Check block openers (do/if/if_arch/if_abi/if_os/if_gpu/if_const/while/repeat/match/frame)
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, tbl_dfs_open
					invoke advise_fmt.tok_in_tbl
					if r0 == 0 then
						// Also recognize `label: do`
						t0 = mem64[stack + frame.tok_p]
						t1 = mem64[stack + frame.tok_n]
						if t1 >s 1 then
							t1 -= 1
							t0 = mem8[t0 + t1]
							if t0 == ':' then
								a0 = mem64[stack + frame.lptr]
								a1 = mem64[stack + frame.llen]
								a2 = mem64[stack + frame.pos]
								invoke next_tok_span
								a0 := r0
								a1 := r1
								addr.near @a2, kw_do
								invoke advise_fmt.tok_eq
							end
						end
					end
					if r0 ~= 0 then
						t0 = mem64[stack + frame.depth]
						t0 += 1
						mem64[stack + frame.depth] = t0
					end

					// Address-taken idiom check:
					// 1) `addr_stack` anywhere as a token on this line
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_addr_stack
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.has_addr] = t0
						break
					end

					// 2) `lea` + `[rsp` (case-insensitive)
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_lea
					invoke tok_ieq
					if r0 ~= 0 then
						a0 = mem64[stack + frame.lptr]
						a1 = mem64[stack + frame.llen]
						a2 = 0
						while a2 <u a1 do
							t0 = a2
							t0 += 4
							if t0 >u a1 then
								break
							end
							t0 = mem8[a0 + a2]
							if t0 == '[' then
								t1 = a0
								t1 += a2
								t0 = mem8[t1 + 1]
								t0 |= 32
								if t0 == 'r' then
									t0 = mem8[t1 + 2]
									t0 |= 32
									if t0 == 's' then
										t0 = mem8[t1 + 3]
										t0 |= 32
										if t0 == 'p' then
											t0 = 1
											mem64[stack + frame.has_addr] = t0
											break
										end
									end
								end
							end
							a2 += 1
						end
						t0 = mem64[stack + frame.has_addr]
						if t0 ~= 0 then
							break
						end
					end

					// 3) `add` / `sub` + `sp` token (case-insensitive)
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_add
					invoke tok_ieq
					if r0 == 0 then
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_sub
						invoke tok_ieq
					end
					if r0 ~= 0 then
						.dfs_sp_lp:
						a0 = mem64[stack + frame.lptr]
						a1 = mem64[stack + frame.llen]
						a2 = mem64[stack + frame.pos]
						invoke next_tok_span
						if r1 == 0 then
							goto .dfs_sp_done
						end
						mem64[stack + frame.pos] = a3
						a0 := r0
						a1 := r1
						addr.near @a2, kw_sp
						invoke tok_ieq
						if r0 ~= 0 then
							t0 = 1
							mem64[stack + frame.has_addr] = t0
							goto .dfs_sp_done
						end
						goto .dfs_sp_lp
						.dfs_sp_done:
						t0 = mem64[stack + frame.has_addr]
						if t0 ~= 0 then
							break
						end
					end

					t0 = mem64[stack + frame.j]
					t0 += 1
					mem64[stack + frame.j] = t0
				end

				// Skip this frame if address-taken or unclosed
				t0 = mem64[stack + frame.has_addr]
				if t0 ~= 0 then
					i += 1
					continue
				end
				t0 = mem64[stack + frame.depth]
				if t0 ~= 0 then
					i += 1
					continue
				end

				// Parse each `<name>: <type>` inside locals(...) and check for `frame.<name>` in [i+1 .. body_e)
				t0 = mem64[stack + frame.loc_s]
				mem64[stack + frame.p] = t0
				.dfs_loc_lp:
				a0 = mem64[stack + frame.cptr]
				a1 = mem64[stack + frame.loc_e]
				a2 = mem64[stack + frame.p]
				// Skip ws and commas
				while a2 <u a1 do
					t0 = mem8[a0 + a2]
					if t0 == ' ' then
						a2 += 1
					elseif t0 == 9 then
						a2 += 1
					elseif t0 == ',' then
						a2 += 1
					else
						break
					end
				end
				if a2 >=u a1 then
					goto .dfs_next_frame
				end
				mem64[stack + frame.name_s] = a2
				// Scan identifier characters for <name>
				while a2 <u a1 do
					mem64[stack + frame.p] = a2
					a0 = mem8[a0 + a2]
					invoke is_word_cont
					t1 := r0
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.loc_e]
					a2 = mem64[stack + frame.p]
					if t1 == 0 then
						break
					end
					a2 += 1
				end
				t0 = a2
				t1 = mem64[stack + frame.name_s]
				t0 -= t1
				mem64[stack + frame.name_n] = t0

				// Advance p past `: <type>` up to the next top-level ',' or loc_e
				a3 = 0
				while a2 <u a1 do
					t0 = mem8[a0 + a2]
					if t0 == '[' then
						a3 += 1
					elseif t0 == '(' then
						a3 += 1
					elseif t0 == ']' then
						if a3 >u 0 then
							a3 -= 1
						end
					elseif t0 == ')' then
						if a3 >u 0 then
							a3 -= 1
						end
					elseif t0 == ',' then
						if a3 == 0 then
							a2 += 1
							break
						end
					end
					a2 += 1
				end
				mem64[stack + frame.p] = a2

				// Skip empty names or names starting with '_'
				t0 = mem64[stack + frame.name_n]
				if t0 == 0 then
					goto .dfs_loc_lp
				end
				t1 = mem64[stack + frame.name_s]
				t0 = mem8[a0 + t1]
				if t0 == '_' then
					goto .dfs_loc_lp
				end

				// Search [i+1 .. body_e) for identifier token `frame.<name>`
				t0 = 0
				mem64[stack + frame.used] = t0
				t0 = i
				t0 += 1
				mem64[stack + frame.k] = t0
				.dfs_scan_k:
				t0 = mem64[stack + frame.k]
				t1 = mem64[stack + frame.body_e]
				if t0 >=s t1 then
					goto .dfs_scan_done
				end
				t0 <<= 4
				t0 += lines
				a0 = mem64[t0 + advise_fix.LS_PTR]
				a1 = mem64[t0 + advise_fix.LS_LEN]
				mem64[stack + frame.lptr] = a0
				mem64[stack + frame.llen] = a1
				a2 = 0
				.dfs_scan_q:
				// Need at least 6 + name_n bytes remaining
				t0 = mem64[stack + frame.name_n]
				t0 += 6
				t0 += a2
				if t0 >u a1 then
					goto .dfs_next_k
				end
				// Check "frame."
				t0 = mem8[a0 + a2]
				if t0 == 'f' then
					t1 = a0
					t1 += a2
					t0 = mem8[t1 + 1]
					if t0 == 'r' then
						t0 = mem8[t1 + 2]
						if t0 == 'a' then
							t0 = mem8[t1 + 3]
							if t0 == 'm' then
								t0 = mem8[t1 + 4]
								if t0 == 'e' then
									t0 = mem8[t1 + 5]
									if t0 == '.' then
										// Check left boundary (a2 == 0 or !is_word_cont(lptr[a2-1]))
										mem64[stack + frame.pos] = a2
										a5 = 0
										if a2 >u 0 then
											t1 = a2
											t1 -= 1
											a0 = mem8[a0 + t1]
											invoke is_word_cont
											a5 := r0
											a0 = mem64[stack + frame.lptr]
											a1 = mem64[stack + frame.llen]
											a2 = mem64[stack + frame.pos]
										end
										if a5 == 0 then
											// Compare name bytes
											a3 = mem64[stack + frame.cptr]
											t0 = mem64[stack + frame.name_s]
											a3 += t0
											a4 = mem64[stack + frame.name_n]
											a5 = 0
											while a5 <u a4 do
												t0 = a2
												t0 += 6
												t0 += a5
												t0 = mem8[a0 + t0]
												t1 = mem8[a3 + a5]
												if t0 ~= t1 then
													break
												end
												a5 += 1
											end
											if a5 == a4 then
												// Check right boundary (end of line or !is_word_cont)
												t0 = a2
												t0 += 6
												t0 += a4
												a5 = 0
												if t0 <u a1 then
													a0 = mem8[a0 + t0]
													invoke is_word_cont
													a5 := r0
													a0 = mem64[stack + frame.lptr]
													a1 = mem64[stack + frame.llen]
													a2 = mem64[stack + frame.pos]
												end
												if a5 == 0 then
													t0 = 1
													mem64[stack + frame.used] = t0
													goto .dfs_scan_done
												end
											end
										end
									end
								end
							end
						end
					end
				end
				a2 += 1
				goto .dfs_scan_q

				.dfs_next_k:
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
				goto .dfs_scan_k

				.dfs_scan_done:
				t0 = mem64[stack + frame.used]
				if t0 == 0 then
					addr.near @a0, r_dead_frame_slot
					a1 = file
					a2 = i
					a2 += 1
					invoke rule_active
					if r0 ~= 0 then
						invoke advise.sb_begin
						mem64[stack + frame.sbp] = r0
						addr.near @a0, msg_dead_slot_1
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.cptr]
						t0 = mem64[stack + frame.name_s]
						a0 += t0
						a1 = mem64[stack + frame.name_n]
						invoke sb_bytes
						addr.near @a0, msg_dead_slot_2
						invoke advise.sb_cstr
						a0 = mem64[stack + frame.sbp]
						invoke advise.sb_end

						a4 := r0
						a0 = ctx
						addr.near @a1, r_dead_frame_slot
						a2 = file
						a3 = i
						a3 += 1
						a5 = 0
						invoke emit_finding
					end
				end
				goto .dfs_loc_lp

				.dfs_next_frame:
				i += 1
			end
		end
		ret
	end

// ============================================================================
// ABI Div Clobber Detection (Tier 2: abi-div-clobber)
// ============================================================================

align 4
// check_abi_div_clobber(arg0=ctx, arg1=file, arg2=tlines, arg3=nlines)
// Detects aliases bound to abi.arg1 (rdx on win64_x64) or abi.arg2 (rdx on
// sysv_x64/darwin_x64) read after x86 div/idiv/cqo/cdq without being restored.
check_abi_div_clobber:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, file @ abi.s1, lines @ abi.s2, nlines @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cptr: u64, clen: u64, pos: u64, tok_p: u64, tok_n: u64, tmp_p: u64, tmp_n: u64, cur_abi: u64, want_mask: u64, in_do: u64, btop: u64, blk_ovf: u64, x86_d: u64, non_x86_d: u64, al_cnt: u64, scan_pos: u64, hit_k: u64, k: u64, pend_blk: u64, al_ptr: u64[4], al_len: u64[4], al_st: u64[4], loop_ln: u64[4], blk_stk: u8[64], blk_ent: u8[64], blk_ext: u8[64], blk_els: u8[64], blk_lrd: u8[64], blk_lwr: u8[64]), align 16
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				goto .adc_ret
			end
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_AAPCS64 then
				goto .adc_ret
			elseif t0 == sapphire.ABI_WIN64_A64 then
				goto .adc_ret
			elseif t0 == sapphire.ABI_DARWIN_A64 then
				goto .adc_ret
			end
			mem64[stack + frame.cur_abi] = t0
			if t0 == sapphire.ABI_WIN64_X64 then
				t1 = 1
			else
				t1 = 2
			end
			mem64[stack + frame.want_mask] = t1

			ctx = a0
			file = a1
			lines = a2
			nlines = a3

			t0 = 0
			mem64[stack + frame.in_do] = t0
			mem64[stack + frame.btop] = t0
			mem64[stack + frame.blk_ovf] = t0
			mem64[stack + frame.x86_d] = t0
			mem64[stack + frame.non_x86_d] = t0
			mem64[stack + frame.al_cnt] = t0

			i = 0
			while i <s nlines do
				t0 = i
				t0 <<= 4
				t0 += lines
				a0 = mem64[t0 + advise_fix.LS_PTR]
				a1 = mem64[t0 + advise_fix.LS_LEN]
				if a1 == 0 then
					i += 1
					continue
				end
				invoke trim_code_span
				mem64[stack + frame.cptr] = r0
				mem64[stack + frame.clen] = r1
				if r1 == 0 then
					i += 1
					continue
				end

				a0 := r0
				a1 := r1
				a2 = 0
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				mem64[stack + frame.tok_p] = r0
				mem64[stack + frame.tok_n] = r1
				if r1 == 0 then
					i += 1
					continue
				end

				t0 = 0
				mem64[stack + frame.pend_blk] = t0

				// 1. Track `end` (both outside and inside `do`)
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_end
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.blk_ovf]
					if t0 ~= 0 then
						t0 -= 1
						mem64[stack + frame.blk_ovf] = t0
						i += 1
						continue
					end
					goto .adc_do_pop
				end

				// 2. Track `until <cond>` (scan cond first when active inside `do`, then pop loop)
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_until
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.in_do]
					if t0 ~= 0 then
						t0 = mem64[stack + frame.non_x86_d]
						if t0 == 0 then
							t0 = 9
							mem64[stack + frame.pend_blk] = t0
							goto .adc_scan_line
						end
					end
					t0 = mem64[stack + frame.blk_ovf]
					if t0 ~= 0 then
						t0 -= 1
						mem64[stack + frame.blk_ovf] = t0
						i += 1
						continue
					end
					goto .adc_do_pop
				end

				// 3. Track `if_arch`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_if_arch
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					a0 := r0
					a1 := r1
					addr.near @a2, tbl_x86_arch
					invoke advise_fmt.tok_in_tbl
					if r0 ~= 0 then
						t1 = 3
						t0 = mem64[stack + frame.x86_d]
						t0 += 1
						mem64[stack + frame.x86_d] = t0
					else
						t1 = 4
						t0 = mem64[stack + frame.non_x86_d]
						t0 += 1
						mem64[stack + frame.non_x86_d] = t0
					end
					t0 = mem64[stack + frame.btop]
					if t0 <u 64 then
						addr_stack @a0, frame.blk_stk
						mem8[a0 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.btop] = t0
					else
						t0 = mem64[stack + frame.blk_ovf]
						t0 += 1
						mem64[stack + frame.blk_ovf] = t0
					end
					i += 1
					continue
				end

				// 4. Track `if_abi` against active ST_ABI
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_if_abi
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					a0 := r0
					a1 := r1
					t0 = mem64[stack + frame.cur_abi]
					if t0 == sapphire.ABI_WIN64_X64 then
						addr.near @a2, tbl_w64_abi
					elseif t0 == sapphire.ABI_DARWIN_X64 then
						addr.near @a2, tbl_darwin_abi
					else
						addr.near @a2, tbl_linux_abi
					end
					invoke advise_fmt.tok_in_tbl
					if r0 ~= 0 then
						t1 = 3
						t0 = mem64[stack + frame.x86_d]
						t0 += 1
						mem64[stack + frame.x86_d] = t0
					else
						t1 = 4
						t0 = mem64[stack + frame.non_x86_d]
						t0 += 1
						mem64[stack + frame.non_x86_d] = t0
					end
					t0 = mem64[stack + frame.btop]
					if t0 <u 64 then
						addr_stack @a0, frame.blk_stk
						mem8[a0 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.btop] = t0
					else
						t0 = mem64[stack + frame.blk_ovf]
						t0 += 1
						mem64[stack + frame.blk_ovf] = t0
					end
					i += 1
					continue
				end

				// 5. Track `elseif_arch` / `elseif_abi` (3-state: 3=active, 4=unmatched, 5=already-matched)
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_elseif_arch
				invoke advise_fmt.tok_eq
				t1 = 1
				if r0 == 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_elseif_abi
					invoke advise_fmt.tok_eq
					t1 = 2
				end
				if r0 ~= 0 then
					mem64[stack + frame.k] = t1
					t0 = mem64[stack + frame.blk_ovf]
					if t0 == 0 then
						t0 = mem64[stack + frame.btop]
						if t0 >s 0 then
							t0 -= 1
							addr_stack @a0, frame.blk_stk
							t1 = mem8[a0 + t0]
							if t1 == 3 then
								t1 = 5
								mem8[a0 + t0] = t1:32
								t0 = mem64[stack + frame.x86_d]
								if t0 >s 0 then
									t0 -= 1
									mem64[stack + frame.x86_d] = t0
								end
								t0 = mem64[stack + frame.non_x86_d]
								t0 += 1
								mem64[stack + frame.non_x86_d] = t0
							elseif t1 == 4 then
								a0 = mem64[stack + frame.cptr]
								a1 = mem64[stack + frame.clen]
								a2 = mem64[stack + frame.pos]
								invoke next_tok_span
								a0 := r0
								a1 := r1
								t0 = mem64[stack + frame.k]
								if t0 == 1 then
									addr.near @a2, tbl_x86_arch
								else
									t0 = mem64[stack + frame.cur_abi]
									if t0 == sapphire.ABI_WIN64_X64 then
										addr.near @a2, tbl_w64_abi
									elseif t0 == sapphire.ABI_DARWIN_X64 then
										addr.near @a2, tbl_darwin_abi
									else
										addr.near @a2, tbl_linux_abi
									end
								end
								invoke advise_fmt.tok_in_tbl
								if r0 ~= 0 then
									t0 = mem64[stack + frame.btop]
									t0 -= 1
									addr_stack @a0, frame.blk_stk
									t1 = 3
									mem8[a0 + t0] = t1:32
									t0 = mem64[stack + frame.non_x86_d]
									if t0 >s 0 then
										t0 -= 1
										mem64[stack + frame.non_x86_d] = t0
									end
									t0 = mem64[stack + frame.x86_d]
									t0 += 1
									mem64[stack + frame.x86_d] = t0
								end
							end
						end
					end
					i += 1
					continue
				end

				// 6. Track `else` (if_arch/if_abi transitions AND portable if/match arm reset)
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_else
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.blk_ovf]
					if t0 == 0 then
						t0 = mem64[stack + frame.btop]
						if t0 >s 0 then
							t0 -= 1
							addr_stack @a0, frame.blk_stk
							t1 = mem8[a0 + t0]
							if t1 == 3 then
								t1 = 5
								mem8[a0 + t0] = t1:32
								t0 = mem64[stack + frame.x86_d]
								if t0 >s 0 then
									t0 -= 1
									mem64[stack + frame.x86_d] = t0
								end
								t0 = mem64[stack + frame.non_x86_d]
								t0 += 1
								mem64[stack + frame.non_x86_d] = t0
							elseif t1 == 4 then
								t1 = 3
								mem8[a0 + t0] = t1:32
								t0 = mem64[stack + frame.non_x86_d]
								if t0 >s 0 then
									t0 -= 1
									mem64[stack + frame.non_x86_d] = t0
								end
								t0 = mem64[stack + frame.x86_d]
								t0 += 1
								mem64[stack + frame.x86_d] = t0
							elseif t1 == 6 then
								goto .adc_else_br
							elseif t1 == 7 then
								.adc_else_br:
								t1 = mem64[stack + frame.non_x86_d]
								if t1 == 0 then
									// Accumulate exit mask, mark has_else, restore entry mask
									a1 = 0
									a2 = 0
									r0 = 1
									a3 = mem64[stack + frame.al_cnt]
									addr_stack @a4, frame.al_st
									while a2 <u a3 do
										a5 = a2
										a5 <<= 3
										t1 = mem64[a4 + a5]
										if t1 == 1 then
											a1 |= r0
										end
										r0 <<= 1
										a2 += 1
									end
									addr_stack @a5, frame.blk_ext
									t1 = mem8[a5 + t0]
									t1 |= a1
									mem8[a5 + t0] = t1:32
									addr_stack @a5, frame.blk_els
									t1 = 1
									mem8[a5 + t0] = t1:32
									addr_stack @a5, frame.blk_ent
									a1 = mem8[a5 + t0]
									a2 = 0
									while a2 <u a3 do
										a5 = a2
										a5 <<= 3
										t1 = mem64[a4 + a5]
										if t1 ~= 2 then
											t1 = a1
											t1 &= 1
											mem64[a4 + a5] = t1
										end
										a1 >>= 1
										a2 += 1
									end
								end
							end
						end
					end
					i += 1
					continue
				end

				// 6b. If outside `do`, only track `do` entry and top-level block openers
				t0 = mem64[stack + frame.in_do]
				if t0 == 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_do
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.non_x86_d]
						if t0 == 0 then
							t0 = 1
							mem64[stack + frame.in_do] = t0
							t0 = 0
							mem64[stack + frame.al_cnt] = t0
							t1 = 1
						else
							t1 = 2
						end
						goto .adc_push_skip
					end
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, tbl_w64_open
					invoke advise_fmt.tok_in_tbl
					if r0 == 0 then
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_if_os
						invoke advise_fmt.tok_eq
					end
					if r0 ~= 0 then
						t1 = 2
						goto .adc_push_skip
					end
					i += 1
					continue
				end

				// 7. Track portable `elseif <cond> then`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_elseif
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.non_x86_d]
					if t0 ~= 0 then
						i += 1
						continue
					end
					t0 = mem64[stack + frame.blk_ovf]
					if t0 == 0 then
						t0 = mem64[stack + frame.btop]
						if t0 >s 0 then
							t0 -= 1
							addr_stack @a0, frame.blk_stk
							t1 = mem8[a0 + t0]
							if t1 == 6 then
								a1 = 0
								a2 = 0
								r0 = 1
								a3 = mem64[stack + frame.al_cnt]
								addr_stack @a4, frame.al_st
								while a2 <u a3 do
									a5 = a2
									a5 <<= 3
									t1 = mem64[a4 + a5]
									if t1 == 1 then
										a1 |= r0
									end
									r0 <<= 1
									a2 += 1
								end
								addr_stack @a5, frame.blk_ext
								t1 = mem8[a5 + t0]
								t1 |= a1
								mem8[a5 + t0] = t1:32
								addr_stack @a5, frame.blk_ent
								a1 = mem8[a5 + t0]
								a2 = 0
								while a2 <u a3 do
									a5 = a2
									a5 <<= 3
									t1 = mem64[a4 + a5]
									if t1 ~= 2 then
										t1 = a1
										t1 &= 1
										mem64[a4 + a5] = t1
									end
									a1 >>= 1
									a2 += 1
								end
							end
						end
					end
					goto .adc_scan_line
				end

				// 8. Track `when` arm inside `match`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_when
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.non_x86_d]
					if t0 == 0 then
						t0 = mem64[stack + frame.blk_ovf]
						if t0 == 0 then
							t0 = mem64[stack + frame.btop]
							if t0 >s 0 then
								t0 -= 1
								addr_stack @a0, frame.blk_stk
								t1 = mem8[a0 + t0]
								if t1 == 7 then
									a1 = 0
									a2 = 0
									r0 = 1
									a3 = mem64[stack + frame.al_cnt]
									addr_stack @a4, frame.al_st
									while a2 <u a3 do
										a5 = a2
										a5 <<= 3
										t1 = mem64[a4 + a5]
										if t1 == 1 then
											a1 |= r0
										end
										r0 <<= 1
										a2 += 1
									end
									addr_stack @a5, frame.blk_ext
									t1 = mem8[a5 + t0]
									t1 |= a1
									mem8[a5 + t0] = t1:32
									addr_stack @a5, frame.blk_ent
									a1 = mem8[a5 + t0]
									a2 = 0
									while a2 <u a3 do
										a5 = a2
										a5 <<= 3
										t1 = mem64[a4 + a5]
										if t1 ~= 2 then
											t1 = a1
											t1 &= 1
											mem64[a4 + a5] = t1
										end
										a1 >>= 1
										a2 += 1
									end
								end
							end
						end
					end
					i += 1
					continue
				end

				// 9. Track `if`, `match`, `while`, `repeat`, and generic block openers
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_if
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.non_x86_d]
					if t0 ~= 0 then
						t1 = 6
						goto .adc_push_skip
					end
					t0 = 6
					mem64[stack + frame.pend_blk] = t0
					goto .adc_scan_line
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_match
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.non_x86_d]
					if t0 ~= 0 then
						t1 = 7
						goto .adc_push_skip
					end
					t0 = 7
					mem64[stack + frame.pend_blk] = t0
					goto .adc_scan_line
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_while
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.btop]
					if t0 <u 64 then
						addr_stack @a0, frame.blk_stk
						t1 = 8
						mem8[a0 + t0] = t1:32
						addr_stack @a0, frame.blk_lrd
						t1 = 0
						mem8[a0 + t0] = t1:32
						addr_stack @a0, frame.blk_lwr
						mem8[a0 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.btop] = t0
						addr_stack @a0, frame.loop_ln
						mem64[a0] = t1
						mem64[a0 + 8] = t1
						mem64[a0 + 16] = t1
						mem64[a0 + 24] = t1
					else
						t0 = mem64[stack + frame.blk_ovf]
						t0 += 1
						mem64[stack + frame.blk_ovf] = t0
					end
					t0 = mem64[stack + frame.non_x86_d]
					if t0 ~= 0 then
						i += 1
						continue
					end
					goto .adc_scan_line
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_repeat
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.btop]
					if t0 <u 64 then
						addr_stack @a0, frame.blk_stk
						t1 = 8
						mem8[a0 + t0] = t1:32
						addr_stack @a0, frame.blk_lrd
						t1 = 0
						mem8[a0 + t0] = t1:32
						addr_stack @a0, frame.blk_lwr
						mem8[a0 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.btop] = t0
						addr_stack @a0, frame.loop_ln
						mem64[a0] = t1
						mem64[a0 + 8] = t1
						mem64[a0 + 16] = t1
						mem64[a0 + 24] = t1
					else
						t0 = mem64[stack + frame.blk_ovf]
						t0 += 1
						mem64[stack + frame.blk_ovf] = t0
					end
					i += 1
					continue
				end

				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, tbl_div_gen_open
				invoke advise_fmt.tok_in_tbl
				if r0 ~= 0 then
					t1 = 2
					.adc_push_skip:
					t0 = mem64[stack + frame.btop]
					if t0 <u 64 then
						addr_stack @a0, frame.blk_stk
						mem8[a0 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.btop] = t0
					else
						t0 = mem64[stack + frame.blk_ovf]
						t0 += 1
						mem64[stack + frame.blk_ovf] = t0
					end
					i += 1
					continue
				end

				// 10. Skip inactive arms (e.g. if_arch aarch64 or non-matching if_abi)
				t0 = mem64[stack + frame.non_x86_d]
				if t0 ~= 0 then
					i += 1
					continue
				end

				// 11. Skip compile-time assertions (`assert`, `assert_distinct`)
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_assert_dist
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_assert
					invoke advise_fmt.tok_eq
				end
				if r0 ~= 0 then
					i += 1
					continue
				end

				// 12. Parse `let <name> @ <reg>, ...`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, kw_let
				invoke advise_fmt.tok_eq
				if r0 ~= 0 then
					a2 = mem64[stack + frame.pos]
					.adc_let_lp:
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					if r1 == 0 then
						goto .adc_next_line
					end
					mem64[stack + frame.tmp_p] = r0
					mem64[stack + frame.tmp_n] = r1

					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					if r1 ~= 1 then
						goto .adc_next_line
					end
					t0 = mem8[r0]
					if t0 ~= '@' then
						goto .adc_next_line
					end

					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					if r1 == 0 then
						goto .adc_next_line
					end
					a0 := r0
					a1 := r1
					t0 = mem64[stack + frame.want_mask]
					if t0 == 1 then
						addr.near @a2, v_arg1
					else
						addr.near @a2, v_arg2
					end
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						t1 = mem64[stack + frame.al_cnt]
						if t1 <u 4 then
							a0 = t1
							a0 <<= 3
							addr_stack @a1, frame.al_ptr
							a2 = mem64[stack + frame.tmp_p]
							mem64[a1 + a0] = a2
							addr_stack @a1, frame.al_len
							a2 = mem64[stack + frame.tmp_n]
							mem64[a1 + a0] = a2
							addr_stack @a1, frame.al_st
							a2 = 0
							mem64[a1 + a0] = a2
							t1 += 1
							mem64[stack + frame.al_cnt] = t1
						end
					end

					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					if r1 == 1 then
						t0 = mem8[r0]
						if t0 == ',' then
							a2 = mem64[stack + frame.pos]
							goto .adc_let_lp
						end
					end
					goto .adc_next_line
				end

				// 13. Detect x86 div/idiv/cqo/cdq/cwd/mul and 1-operand imul (only inside x86 native arms)
				t0 = mem64[stack + frame.x86_d]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, tbl_div_op
					invoke advise_fmt.tok_in_tbl
					if r0 ~= 0 then
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.clen]
						a2 = mem64[stack + frame.pos]
						invoke next_tok_span
						if r1 == 1 then
							t0 = mem8[r0]
							if t0 == ':' then
								goto .adc_next_line
							end
						end
						.adc_mark_clob:
						// Mark ALL active aliases (including live-in inputs) as clobbered
						a0 = 0
						a1 = mem64[stack + frame.al_cnt]
						addr_stack @a2, frame.al_st
						while a0 <u a1 do
							a4 = a0
							a4 <<= 3
							t0 = mem64[a2 + a4]
							if t0 == 0 then
								t1 = 1
								mem64[a2 + a4] = t1
							end
							a0 += 1
						end
						goto .adc_next_line
					end

					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_imul
					invoke advise_fmt.tok_eq
					if r0 ~= 0 then
						a2 = mem64[stack + frame.pos]
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.clen]
						invoke next_tok_span
						if r1 == 1 then
							t0 = mem8[r0]
							if t0 == ':' then
								goto .adc_next_line
							end
						end
						// 1-operand `imul src` has no comma; 2/3-operand `imul dst, src[, imm]` has ','
						if r1 ~= 0 then
							mem64[stack + frame.scan_pos] = a3
							t0 = 0
							mem64[stack + frame.k] = t0
							.adc_imul_lp:
							a2 = mem64[stack + frame.scan_pos]
							a1 = mem64[stack + frame.clen]
							if a2 <u a1 then
								a0 = mem64[stack + frame.cptr]
								invoke next_tok_span
								mem64[stack + frame.scan_pos] = a3
								if r1 ~= 0 then
									if r1 == 1 then
										t0 = mem8[r0]
										if t0 == ',' then
											t0 = 1
											mem64[stack + frame.k] = t0
											goto .adc_imul_done
										end
									end
									goto .adc_imul_lp
								end
							end
							.adc_imul_done:
							t0 = mem64[stack + frame.k]
							if t0 == 0 then
								goto .adc_mark_clob
							end
						end
					end
				end

				// 14. Unified read-then-write handler (both portable and post-div x86 lines)
				.adc_scan_line:
				t0 = -1
				mem64[stack + frame.hit_k] = t0
				t0 = 0
				mem64[stack + frame.scan_pos] = t0
				t1 = mem64[stack + frame.al_cnt]
				if t1 == 0 then
					goto .adc_after_scan
				end

				// Control-flow resets: ret, tail_invoke, goto
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, er_ret
				invoke advise_fmt.tok_eq
				if r0 == 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_tail_invoke
					invoke advise_fmt.tok_eq
				end
				if r0 == 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_goto
					invoke advise_fmt.tok_eq
				end
				if r0 ~= 0 then
					a0 = 0
					a1 = mem64[stack + frame.al_cnt]
					addr_stack @a2, frame.al_st
					while a0 <u a1 do
						a3 = a0
						a3 <<= 3
						t0 = mem64[a2 + a3]
						if t0 == 1 then
							t0 = 0
							mem64[a2 + a3] = t0
						end
						a0 += 1
					end
					goto .adc_after_scan
				end

				// Reassignment via `addr` / `addr.near` / `addr_stack` / `movi @<alias>, ...`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, tbl_addr_op
				invoke advise_fmt.tok_in_tbl
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					if r1 == 1 then
						t0 = mem8[r0]
						if t0 == '@' then
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.tmp_p] = r0
							mem64[stack + frame.tmp_n] = r1
							if r1 ~= 0 then
								t0 = 0
								mem64[stack + frame.k] = t0
								.adc_addr_lp:
								t0 = mem64[stack + frame.k]
								t1 = mem64[stack + frame.al_cnt]
								if t0 <u t1 then
									a0 = mem64[stack + frame.tmp_p]
									a1 = mem64[stack + frame.tmp_n]
									a3 = t0
									a3 <<= 3
									addr_stack @t1, frame.al_ptr
									a2 = mem64[t1 + a3]
									addr_stack @t1, frame.al_len
									a3 = mem64[t1 + a3]
									invoke span_eq
									if r0 ~= 0 then
										t0 = mem64[stack + frame.k]
										mem64[stack + frame.hit_k] = t0
										goto .adc_after_scan
									end
									t0 = mem64[stack + frame.k]
									t0 += 1
									mem64[stack + frame.k] = t0
									goto .adc_addr_lp
								end
							end
						end
					end
					goto .adc_after_scan
				end

				// Reassignment via `mov/lea/movzx/movsx/movsxd/pop @<alias>[:width]|rdx|edx|dx|dl, <rhs>`
				a0 = mem64[stack + frame.tok_p]
				a1 = mem64[stack + frame.tok_n]
				addr.near @a2, tbl_x86_wr_op
				invoke advise_fmt.tok_in_tbl
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cptr]
					a1 = mem64[stack + frame.clen]
					a2 = mem64[stack + frame.pos]
					invoke next_tok_span
					mem64[stack + frame.pos] = a3
					mem64[stack + frame.tmp_p] = r0
					mem64[stack + frame.tmp_n] = r1
					if r1 == 1 then
						t0 = mem8[r0]
						if t0 == '@' then
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							mem64[stack + frame.tmp_p] = r0
							mem64[stack + frame.tmp_n] = r1
							if r1 ~= 0 then
								t0 = 0
								mem64[stack + frame.k] = t0
								.adc_wr_lp:
								t0 = mem64[stack + frame.k]
								t1 = mem64[stack + frame.al_cnt]
								if t0 <u t1 then
									a0 = mem64[stack + frame.tmp_p]
									a1 = mem64[stack + frame.tmp_n]
									a3 = t0
									a3 <<= 3
									addr_stack @t1, frame.al_ptr
									a2 = mem64[t1 + a3]
									addr_stack @t1, frame.al_len
									a3 = mem64[t1 + a3]
									invoke span_eq
									if r0 ~= 0 then
										t0 = mem64[stack + frame.k]
										mem64[stack + frame.hit_k] = t0
										// Skip optional `:32` / `:16` / `:8`
										a0 = mem64[stack + frame.cptr]
										a1 = mem64[stack + frame.clen]
										a2 = mem64[stack + frame.pos]
										invoke next_tok_span
										if r1 == 1 then
											t0 = mem8[r0]
											if t0 == ':' then
												mem64[stack + frame.pos] = a3
												a0 = mem64[stack + frame.cptr]
												a1 = mem64[stack + frame.clen]
												a2 = a3
												invoke next_tok_span
												mem64[stack + frame.pos] = a3
											end
										end
										t0 = mem64[stack + frame.pos]
										mem64[stack + frame.scan_pos] = t0
										goto .adc_scan_reads
									end
									t0 = mem64[stack + frame.k]
									t0 += 1
									mem64[stack + frame.k] = t0
									goto .adc_wr_lp
								end
							end
							goto .adc_scan_reads
						end
					end
					a0 = mem64[stack + frame.tmp_p]
					a1 = mem64[stack + frame.tmp_n]
					addr.near @a2, tbl_rdx_reg
					invoke advise_fmt.tok_in_tbl
					if r0 ~= 0 then
						t0 = 4
						mem64[stack + frame.hit_k] = t0
						t0 = mem64[stack + frame.pos]
						mem64[stack + frame.scan_pos] = t0
					end
					goto .adc_scan_reads
				end

				// Reassignment via `xor/sub rdx|edx, <same>` (only inside x86 native arms)
				t0 = mem64[stack + frame.x86_d]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					addr.near @a2, kw_xor
					invoke advise_fmt.tok_eq
					if r0 == 0 then
						a0 = mem64[stack + frame.tok_p]
						a1 = mem64[stack + frame.tok_n]
						addr.near @a2, kw_sub
						invoke advise_fmt.tok_eq
					end
					if r0 ~= 0 then
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.clen]
						a2 = mem64[stack + frame.pos]
						invoke next_tok_span
						mem64[stack + frame.pos] = a3
						mem64[stack + frame.tmp_p] = r0
						mem64[stack + frame.tmp_n] = r1
						a0 := r0
						a1 := r1
						addr.near @a2, tbl_rdx_reg
						invoke advise_fmt.tok_in_tbl
						if r0 ~= 0 then
							a0 = mem64[stack + frame.cptr]
							a1 = mem64[stack + frame.clen]
							a2 = mem64[stack + frame.pos]
							invoke next_tok_span
							mem64[stack + frame.pos] = a3
							if r1 == 1 then
								t0 = mem8[r0]
								if t0 == ',' then
									a0 = mem64[stack + frame.cptr]
									a1 = mem64[stack + frame.clen]
									a2 = mem64[stack + frame.pos]
									invoke next_tok_span
									a0 := r0
									a1 := r1
									a2 = mem64[stack + frame.tmp_p]
									a3 = mem64[stack + frame.tmp_n]
									invoke span_eq
									if r0 ~= 0 then
										t0 = 4
										mem64[stack + frame.hit_k] = t0
										goto .adc_after_scan
									end
								end
							end
						end
						goto .adc_scan_reads
					end
				end

				// Check `<alias>[:width] = <rhs>` or `<alias>[:width] := <rhs>`
				t0 = 0
				mem64[stack + frame.k] = t0
				.adc_lhs_lp:
				t0 = mem64[stack + frame.k]
				t1 = mem64[stack + frame.al_cnt]
				if t0 <u t1 then
					a0 = mem64[stack + frame.tok_p]
					a1 = mem64[stack + frame.tok_n]
					a3 = t0
					a3 <<= 3
					addr_stack @t1, frame.al_ptr
					a2 = mem64[t1 + a3]
					addr_stack @t1, frame.al_len
					a3 = mem64[t1 + a3]
					invoke span_eq
					if r0 ~= 0 then
						a0 = mem64[stack + frame.cptr]
						a1 = mem64[stack + frame.clen]
						a2 = mem64[stack + frame.pos]
						invoke next_tok_span
						mem64[stack + frame.tmp_p] = r0
						mem64[stack + frame.tmp_n] = r1
						mem64[stack + frame.pos] = a3
						// Skip optional `:32` / `:16` / `:8`
						if r1 == 1 then
							t0 = mem8[r0]
							if t0 == ':' then
								a0 = mem64[stack + frame.cptr]
								a1 = mem64[stack + frame.clen]
								a2 = mem64[stack + frame.pos]
								invoke next_tok_span
								mem64[stack + frame.pos] = a3
								a0 = mem64[stack + frame.cptr]
								a1 = mem64[stack + frame.clen]
								a2 = a3
								invoke next_tok_span
								mem64[stack + frame.tmp_p] = r0
								mem64[stack + frame.tmp_n] = r1
								mem64[stack + frame.pos] = a3
							end
						end
						a0 = mem64[stack + frame.tmp_p]
						a1 = mem64[stack + frame.tmp_n]
						addr.near @a2, kw_eq
						invoke advise_fmt.tok_eq
						if r0 == 0 then
							a0 = mem64[stack + frame.tmp_p]
							a1 = mem64[stack + frame.tmp_n]
							addr.near @a2, kw_coloneq
							invoke advise_fmt.tok_eq
						end
						if r0 ~= 0 then
							t0 = mem64[stack + frame.k]
							mem64[stack + frame.hit_k] = t0
							t0 = mem64[stack + frame.pos]
							mem64[stack + frame.scan_pos] = t0
						end
						goto .adc_scan_reads
					end
					t0 = mem64[stack + frame.k]
					t0 += 1
					mem64[stack + frame.k] = t0
					goto .adc_lhs_lp
				end

				// Scan tokens starting at scan_pos for READS of tracked aliases
				.adc_scan_reads:
				a2 = mem64[stack + frame.scan_pos]
				.adc_rd_lp:
				a1 = mem64[stack + frame.clen]
				if a2 >=u a1 then
					goto .adc_after_scan
				end
				a0 = mem64[stack + frame.cptr]
				invoke next_tok_span
				mem64[stack + frame.pos] = a3
				if r1 == 0 then
					goto .adc_after_scan
				end
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_n] = r1
				t0 = mem8[r0]
				if t0 == '"' then
					a2 = mem64[stack + frame.pos]
					goto .adc_rd_lp
				end

				t0 = 0
				mem64[stack + frame.k] = t0
				.adc_rd_al_lp:
				t0 = mem64[stack + frame.k]
				t1 = mem64[stack + frame.al_cnt]
				if t0 <u t1 then
					a0 = mem64[stack + frame.tmp_p]
					a1 = mem64[stack + frame.tmp_n]
					a3 = t0
					a3 <<= 3
					addr_stack @t1, frame.al_ptr
					a2 = mem64[t1 + a3]
					addr_stack @t1, frame.al_len
					a3 = mem64[t1 + a3]
					invoke span_eq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.k]
						a3 = t0
						a3 <<= 3
						addr_stack @t1, frame.al_st
						a4 = mem64[t1 + a3]
						if a4 == 1 then
							addr.near @a0, r_abi_div_clob
							a1 = file
							a2 = i
							a2 += 1
							invoke rule_active
							if r0 ~= 0 then
								a0 = ctx
								addr.near @a1, r_abi_div_clob
								a2 = file
								a3 = i
								a3 += 1
								addr.near @a4, msg_abi_div_clob
								a5 = 0
								invoke emit_finding
								t0 = mem64[stack + frame.k]
								t0 <<= 3
								addr_stack @t1, frame.al_st
								a0 = 2
								mem64[t1 + t0] = a0
							end
						elseif a4 == 0 then
							// Record loop pre-read if not written-first in loop
							a5 = 1
							if t0 == 1 then
								a5 = 2
							elseif t0 == 2 then
								a5 = 4
							elseif t0 == 3 then
								a5 = 8
							end
							a1 = mem64[stack + frame.btop]
							addr_stack @a2, frame.blk_stk
							while a1 >s 0 do
								a1 -= 1
								t1 = mem8[a2 + a1]
								if t1 == 1 then
									break
								end
								if t1 == 8 then
									addr_stack @a4, frame.blk_lwr
									t1 = mem8[a4 + a1]
									t1 &= a5
									if t1 == 0 then
										addr_stack @a4, frame.blk_lrd
										t1 = mem8[a4 + a1]
										t1 |= a5
										mem8[a4 + a1] = t1:32
										addr_stack @a4, frame.loop_ln
										t1 = mem64[a4 + a3]
										if t1 == 0 then
											t1 = i
											t1 += 1
											mem64[a4 + a3] = t1
										end
									end
								end
							end
						end
						goto .adc_rd_al_done
					end
					t0 = mem64[stack + frame.k]
					t0 += 1
					mem64[stack + frame.k] = t0
					goto .adc_rd_al_lp
				end
				.adc_rd_al_done:
				a2 = mem64[stack + frame.pos]
				goto .adc_rd_lp

				.adc_after_scan:
				// If this line was a reassignment of hit_k (0..3) or physical rdx (4), clear clobber & mark loop written-first
				t0 = mem64[stack + frame.hit_k]
				if t0 == 4 then
					a1 = mem64[stack + frame.btop]
					addr_stack @a2, frame.blk_stk
					while a1 >s 0 do
						a1 -= 1
						t1 = mem8[a2 + a1]
						if t1 == 1 then
							break
						end
						if t1 == 8 then
							addr_stack @a4, frame.blk_lrd
							t1 = mem8[a4 + a1]
							t1 &= 15
							t1 ^= 15
							addr_stack @a4, frame.blk_lwr
							a0 = mem8[a4 + a1]
							a0 |= t1
							mem8[a4 + a1] = a0:32
						end
					end
					a0 = 0
					a1 = mem64[stack + frame.al_cnt]
					addr_stack @a2, frame.al_st
					while a0 <u a1 do
						a3 = a0
						a3 <<= 3
						t1 = mem64[a2 + a3]
						if t1 == 1 then
							t1 = 0
							mem64[a2 + a3] = t1
						end
						a0 += 1
					end
				elseif t0 >=s 0 then
					a5 = 1
					if t0 == 1 then
						a5 = 2
					elseif t0 == 2 then
						a5 = 4
					elseif t0 == 3 then
						a5 = 8
					end
					a1 = mem64[stack + frame.btop]
					addr_stack @a2, frame.blk_stk
					while a1 >s 0 do
						a1 -= 1
						t1 = mem8[a2 + a1]
						if t1 == 1 then
							break
						end
						if t1 == 8 then
							addr_stack @a4, frame.blk_lrd
							t1 = mem8[a4 + a1]
							t1 &= a5
							if t1 == 0 then
								addr_stack @a4, frame.blk_lwr
								t1 = mem8[a4 + a1]
								t1 |= a5
								mem8[a4 + a1] = t1:32
							end
						end
					end
					t0 <<= 3
					addr_stack @t1, frame.al_st
					a0 = mem64[t1 + t0]
					if a0 == 1 then
						a0 = 0
						mem64[t1 + t0] = a0
					end
				end

				// Handle deferred block push (`if`/`match`) or pop (`until`)
				t0 = mem64[stack + frame.pend_blk]
				if t0 == 6 then
					goto .adc_push_br
				elseif t0 == 7 then
					.adc_push_br:
					a0 = mem64[stack + frame.btop]
					if a0 <u 64 then
						addr_stack @a1, frame.blk_stk
						mem8[a1 + a0] = t0:32
						t0 = a0
						// Pack current al_st == 1 bitmask
						a1 = 0
						a2 = 0
						r0 = 1
						a3 = mem64[stack + frame.al_cnt]
						addr_stack @a4, frame.al_st
						while a2 <u a3 do
							a5 = a2
							a5 <<= 3
							t1 = mem64[a4 + a5]
							if t1 == 1 then
								a1 |= r0
							end
							r0 <<= 1
							a2 += 1
						end
						addr_stack @a4, frame.blk_ent
						mem8[a4 + t0] = a1:32
						addr_stack @a4, frame.blk_ext
						t1 = 0
						mem8[a4 + t0] = t1:32
						addr_stack @a4, frame.blk_els
						mem8[a4 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.btop] = t0
					else
						t0 = mem64[stack + frame.blk_ovf]
						t0 += 1
						mem64[stack + frame.blk_ovf] = t0
					end
				elseif t0 == 9 then
					t0 = mem64[stack + frame.blk_ovf]
					if t0 ~= 0 then
						t0 -= 1
						mem64[stack + frame.blk_ovf] = t0
						goto .adc_next_line
					end
					goto .adc_do_pop
				end
				goto .adc_next_line

				// 15. Pop block on `end` / `until`
				.adc_do_pop:
				t0 = mem64[stack + frame.btop]
				if t0 >s 0 then
					t0 -= 1
					mem64[stack + frame.btop] = t0
					addr_stack @a0, frame.blk_stk
					t1 = mem8[a0 + t0]
					if t1 == 1 then
						t0 = 0
						mem64[stack + frame.in_do] = t0
						mem64[stack + frame.al_cnt] = t0
					elseif t1 == 3 then
						t0 = mem64[stack + frame.x86_d]
						if t0 >s 0 then
							t0 -= 1
							mem64[stack + frame.x86_d] = t0
						end
					elseif t1 == 4 then
						goto .adc_pop_nx86
					elseif t1 == 5 then
						.adc_pop_nx86:
						t0 = mem64[stack + frame.non_x86_d]
						if t0 >s 0 then
							t0 -= 1
							mem64[stack + frame.non_x86_d] = t0
						end
					elseif t1 == 6 then
						goto .adc_pop_br
					elseif t1 == 7 then
						.adc_pop_br:
						t1 = mem64[stack + frame.non_x86_d]
						if t1 == 0 then
							// Join exit masks across arms (plus entry mask if no else arm)
							a1 = 0
							a2 = 0
							r0 = 1
							a3 = mem64[stack + frame.al_cnt]
							addr_stack @a4, frame.al_st
							while a2 <u a3 do
								a5 = a2
								a5 <<= 3
								t1 = mem64[a4 + a5]
								if t1 == 1 then
									a1 |= r0
								end
								r0 <<= 1
								a2 += 1
							end
							addr_stack @a5, frame.blk_ext
							t1 = mem8[a5 + t0]
							a1 |= t1
							addr_stack @a5, frame.blk_els
							t1 = mem8[a5 + t0]
							if t1 == 0 then
								addr_stack @a5, frame.blk_ent
								t1 = mem8[a5 + t0]
								a1 |= t1
							end
							a2 = 0
							while a2 <u a3 do
								a5 = a2
								a5 <<= 3
								t1 = mem64[a4 + a5]
								if t1 ~= 2 then
									t1 = a1
									t1 &= 1
									mem64[a4 + a5] = t1
								end
								a1 >>= 1
								a2 += 1
							end
						end
					elseif t1 == 8 then
						// Loop back-edge check: any clobbered alias read before div in loop?
						t1 = mem64[stack + frame.non_x86_d]
						if t1 == 0 then
							addr_stack @a0, frame.blk_lrd
							t1 = mem8[a0 + t0]
							if t1 ~= 0 then
								mem64[stack + frame.pend_blk] = t1
								t0 = 0
								mem64[stack + frame.k] = t0
								.adc_lbe_lp:
								t0 = mem64[stack + frame.k]
								t1 = mem64[stack + frame.al_cnt]
								if t0 <u t1 then
									a3 = t0
									a3 <<= 3
									addr_stack @t1, frame.al_st
									a4 = mem64[t1 + a3]
									if a4 == 1 then
										a5 = 1
										if t0 == 1 then
											a5 = 2
										elseif t0 == 2 then
											a5 = 4
										elseif t0 == 3 then
											a5 = 8
										end
										t1 = mem64[stack + frame.pend_blk]
										a5 &= t1
										if a5 ~= 0 then
											addr_stack @t1, frame.loop_ln
											a2 = mem64[t1 + a3]
											if a2 ~= 0 then
												mem64[stack + frame.tmp_n] = a2
												addr.near @a0, r_abi_div_clob
												a1 = file
												invoke rule_active
												if r0 ~= 0 then
													a0 = ctx
													addr.near @a1, r_abi_div_clob
													a2 = file
													a3 = mem64[stack + frame.tmp_n]
													addr.near @a4, msg_abi_div_clob
													a5 = 0
													invoke emit_finding
													t0 = mem64[stack + frame.k]
													t0 <<= 3
													addr_stack @t1, frame.al_st
													a0 = 2
													mem64[t1 + t0] = a0
												end
											end
										end
									end
									t0 = mem64[stack + frame.k]
									t0 += 1
									mem64[stack + frame.k] = t0
									goto .adc_lbe_lp
								end
							end
						end
					end
				end

				.adc_next_line:
				i += 1
			end
			.adc_ret:
		end
		ret
	end

// ============================================================================
// Rule IDs, Keywords, Tables & Friendly Plain-English Messages
// ============================================================================

r_red_bits64:  byte "redundant-bits64", 0
r_red_systrap: byte "redundant-sys-trap-guard", 0
r_ct_vol_gp:   byte "contract-volatile-gp", 0
r_dead_imp:    byte "dead-import", 0
r_rel_pkg:     byte "relative-package-import", 0
r_hydro_drift: byte "hydro-annotation-drift", 0
r_tail_alias:  byte "tail-jump-alias", 0
r_pfx_stutter: byte "prefix-stutter", 0
r_cism:        byte "c-ism-naming", 0
r_posix:       byte "posix-cruft", 0
r_pin_safe:    byte "std-pin-safety", 0
r_match_opp:   byte "match-opportunity", 0
r_enum_opp:    byte "enum-opportunity", 0
r_man_pro:     byte "manual-prologue", 0
r_man_iat:     byte "manual-iat-table", 0
r_w64_rsp:     byte "win64-shadow-space-raw-rsp", 0
r_hydro_zero_hash: byte "hydro-zero-hash", 0
r_dead_frame_slot: byte "dead-frame-slot", 0
r_abi_div_clob:    byte "abi-div-clobber", 0

msg_red_bits64:  byte "Root files already default to 64-bit mode; you can remove this if_arch x86 / bits 64 guard.", 0
msg_red_systrap: byte "sys_trap works directly inside portable do blocks; remove the if_arch wrapper.", 0
msg_ct_vol_gp:   byte "Use abi.volatile_gp instead of listing every volatile GP register.", 0
msg_dead_pre:    byte "Unused import '", 0
msg_dead_suf:    byte "'; remove it to keep imports tidy.", 0
msg_relpkg_pre:  byte "Use package import \"", 0
msg_relpkg_suf:  byte "\" instead of a relative path.", 0
msg_hydro_1:     byte "Hydro annotation names '", 0
msg_hydro_2:     byte "' but the contract below is '", 0
msg_hydro_3:     byte "'; keep them in sync.", 0
msg_tail_1:      byte "Replace this 1-instruction jump wrapper with a zero-byte 'alias ", 0
msg_tail_2:      byte "'.", 0
msg_stut_1:      byte "' repeats the '", 0
msg_stut_2:      byte "' module name; prefer '", 0
msg_stut_3:      byte "' (callers already write '", 0
msg_stut_4:      byte "').", 0
msg_cism_1:      byte "Avoid C-style naming in '", 0
msg_cism_2:      byte "'; prefer plain English like remove/capacity/size/count.", 0
msg_posix_1:     byte "Avoid legacy POSIX name '", 0
msg_posix_2:     byte "'; use a plain-English name instead.", 0
msg_pin_1:       byte "Avoid ", 0
msg_pin_2:       byte " in library code so callers can pin r15/x28 safely.", 0
msg_match_1:     byte "Consider using 'match ", 0
msg_match_2:     byte "' instead of a ", 0
msg_match_3:     byte "-branch if/elseif chain.", 0
msg_enum_1:      byte "Consider grouping these ", 0
msg_enum_2:      byte " sequential '", 0
msg_enum_3:      byte "' constants into an 'enum'.", 0
msg_man_pro:     byte "Use 'frame save ... align 16' instead of a manual stack prologue.", 0
msg_man_iat:     byte "Use 'dll_import' instead of hand-written PE32+ IAT/IDT tables.", 0
msg_w64_rsp:     byte "Avoid raw [rsp]/[stack] offsets inside 'frame locals(...)' on win64_x64 (overlaps 32-byte Win64 shadow space); use '[stack + frame.<name>]'.", 0
msg_hydro_zero_hash: byte "Hydro provenance entry has a missing, malformed, or all-zero blake3 digest.", 0
msg_dead_slot_1: byte "Unused frame local 'frame.", 0
msg_dead_slot_2: byte "'; remove it or prefix with '_' if intentional padding.", 0
msg_abi_div_clob: byte "Alias bound to abi.arg1/abi.arg2 (rdx on x86-64) is read after x86 div/idiv without being restored", 0

ex_lint_evs:     byte "style and idiom lint check", 0
ex_lint_cs:      byte "clarity and maintainability", 0

s_empty:         byte 0
s_systrap_sp:    byte "sys_trap ", 0
s_clob_vol:      byte "clobbers  abi.volatile_gp", 0
s_dotdot_sl:     byte "../", 0
s_tools_sl:      byte "tools/", 0
s_alias_pre:     byte "alias ", 0
s_eq_sp:         byte " = ", 0
s_hydro_colon:   byte "hydro:", 0
s_suf_regs:      byte "_regs.asm", 0
s_suf_regs_gen:  byte "_regs_gen.asm", 0
s_dot_size:      byte ".SIZE", 0
s_main:          byte "main", 0
s_NULL:          byte "NULL", 0
s_window:        byte "window", 0
s_hashmap:       byte "hashmap", 0
s_bytebuf:       byte "bytebuf", 0
s_win_u:         byte "win_", 0
s_hm_u:          byte "hm_", 0
s_bb_u:          byte "bb_", 0

kw_if_arch:      byte "if_arch", 0
kw_elseif_arch:  byte "elseif_arch", 0
kw_x86:          byte "x86", 0
kw_aarch64:      byte "aarch64", 0
kw_bits:         byte "bits", 0
kw_64:           byte "64", 0
kw_end:          byte "end", 0
kw_until:        byte "until", 0
kw_sys_trap:     byte "sys_trap", 0
kw_contract:     byte "contract", 0
kw_clobbers:     byte "clobbers", 0
kw_import:       byte "import", 0
kw_as:           byte "as", 0
kw_hydro:        byte "hydro", 0
kw_function:     byte "function", 0
kw_region:       byte "region", 0
kw_do:           byte "do", 0
kw_jmp:          byte "jmp", 0
kw_b:            byte "b", 0
kw_if:           byte "if", 0
kw_elseif:       byte "elseif", 0
kw_else:         byte "else", 0
kw_then:         byte "then", 0
kw_eqeq:         byte "==", 0
kw_eq:           byte "=", 0
kw_frame:        byte "frame", 0
kw_frame_dot:    byte "frame.", 0
kw_locals:       byte "locals", 0
kw_stack:        byte "stack", 0
kw_push:         byte "push", 0
kw_rbx:          byte "rbx", 0
kw_rbp:          byte "rbp", 0
kw_stp:          byte "stp", 0
kw_x29:          byte "x29", 0
kw_sub:          byte "sub", 0
kw_rsp:          byte "rsp", 0
kw_sp:           byte "sp", 0
kw_dll_import:   byte "dll_import", 0
kw_iat:          byte "iat", 0
kw_idt:          byte "idt", 0
kw_emit:         byte "emit", 0
kw_while:        byte "while", 0
kw_repeat:       byte "repeat", 0
kw_match:        byte "match", 0
kw_if_abi:       byte "if_abi", 0
kw_elseif_abi:   byte "elseif_abi", 0
kw_win64:        byte "win64", 0
kw_win64_x64:    byte "win64_x64", 0
kw_if_gpu:       byte "if_gpu", 0
kw_if_const:     byte "if_const", 0
kw_if_os:        byte "if_os", 0
kw_addr_stack:   byte "addr_stack", 0
kw_lea:          byte "lea", 0
kw_add:          byte "add", 0
s_hp_pfx:        byte "// @hydro-"
s_hp_start:      byte "// @hydro-provenance v1"
s_hp_end:        byte "// @hydro-provenance-end"
s_hp_tool:       byte "// @hydro-tool "
s_hp_input:      byte "// @hydro-input "
s_hp_b3:         byte "blake3="

v_arg0:          byte "abi.arg0", 0
v_arg1:          byte "abi.arg1", 0
v_arg2:          byte "abi.arg2", 0
v_arg3:          byte "abi.arg3", 0
v_arg4:          byte "abi.arg4", 0
v_arg5:          byte "abi.arg5", 0
v_t0:            byte "abi.t0", 0
v_t1:            byte "abi.t1", 0
v_vol:           byte "abi.volatile_gp", 0

os_p_linux:      byte "linux_", 0
os_p_win32:      byte "win32_", 0
os_p_darwin:     byte "darwin_", 0
os_p_macos:      byte "macos_", 0
os_p_amd:        byte "amd_", 0
os_p_adreno:     byte "adreno_", 0
os_p_apple:      byte "apple_", 0

os_s_linux:      byte "_linux", 0
os_s_win32:      byte "_win32", 0
os_s_darwin:     byte "_darwin", 0
os_s_macos:      byte "_macos", 0
os_s_x64:        byte "_x64", 0
os_s_a64:        byte "_a64", 0

c_suf_t:         byte "_t", 0
c_suf_del:       byte "_del", 0
c_suf_cap:       byte "_cap", 0
c_suf_sz:        byte "_sz", 0
c_suf_cnt:       byte "_cnt", 0

px_wcwidth:      byte "wcwidth", 0
px_strcasecmp:   byte "strcasecmp", 0
px_strncasecmp:  byte "strncasecmp", 0
px_pread64:      byte "pread64", 0
px_pwrite64:     byte "pwrite64", 0
px_fstat64:      byte "fstat64", 0
px_stat64:       byte "stat64", 0
px_creat:        byte "creat", 0
px_getopt:       byte "getopt", 0
px_strlcpy:      byte "strlcpy", 0

pr_abis5:        byte "abi.s5", 0
pr_r15:          byte "r15", 0
pr_r15d:         byte "r15d", 0
pr_r15w:         byte "r15w", 0
pr_r15b:         byte "r15b", 0
pr_x28:          byte "x28", 0
pr_w28:          byte "w28", 0

er_str:          byte "str", 0
er_ldr:          byte "ldr", 0
er_pop:          byte "pop", 0
er_ret:          byte "ret", 0
er_mov:          byte "mov", 0
er_add:          byte "add", 0
er_nop:          byte "nop", 0
er_call:         byte "call", 0
er_bl:           byte "bl", 0

align 8
tbl_extra_res:
	qword er_str - tbl_extra_res, er_ldr - tbl_extra_res, kw_push - tbl_extra_res, er_pop - tbl_extra_res, er_ret - tbl_extra_res, er_mov - tbl_extra_res, er_add - tbl_extra_res, kw_sub - tbl_extra_res, er_nop - tbl_extra_res, er_call - tbl_extra_res, kw_jmp - tbl_extra_res, kw_b - tbl_extra_res, er_bl - tbl_extra_res, 0
tbl_vol_gp:
	qword v_arg0 - tbl_vol_gp, v_arg1 - tbl_vol_gp, v_arg2 - tbl_vol_gp, v_arg3 - tbl_vol_gp, v_arg4 - tbl_vol_gp, v_arg5 - tbl_vol_gp, v_t0 - tbl_vol_gp, v_t1 - tbl_vol_gp, v_vol - tbl_vol_gp, 0
tbl_os_pfx:
	qword os_p_linux - tbl_os_pfx, os_p_win32 - tbl_os_pfx, os_p_darwin - tbl_os_pfx, os_p_macos - tbl_os_pfx, os_p_amd - tbl_os_pfx, os_p_adreno - tbl_os_pfx, os_p_apple - tbl_os_pfx, 0
tbl_os_suf:
	qword os_s_linux - tbl_os_suf, os_s_win32 - tbl_os_suf, os_s_darwin - tbl_os_suf, os_s_macos - tbl_os_suf, os_s_x64 - tbl_os_suf, os_s_a64 - tbl_os_suf, 0
tbl_cism_suf:
	qword c_suf_t - tbl_cism_suf, c_suf_del - tbl_cism_suf, c_suf_cap - tbl_cism_suf, c_suf_sz - tbl_cism_suf, c_suf_cnt - tbl_cism_suf, 0
tbl_posix:
	qword px_wcwidth - tbl_posix, px_strcasecmp - tbl_posix, px_strncasecmp - tbl_posix, px_pread64 - tbl_posix, px_pwrite64 - tbl_posix
	qword px_fstat64 - tbl_posix, px_stat64 - tbl_posix, px_creat - tbl_posix, px_getopt - tbl_posix, px_strlcpy - tbl_posix, 0
tbl_pin_regs:
	qword pr_abis5 - tbl_pin_regs, pr_r15 - tbl_pin_regs, pr_r15d - tbl_pin_regs, pr_r15w - tbl_pin_regs, pr_r15b - tbl_pin_regs, pr_x28 - tbl_pin_regs, pr_w28 - tbl_pin_regs, 0
tbl_block_open:
	qword kw_if - tbl_block_open, kw_while - tbl_block_open, kw_repeat - tbl_block_open, kw_match - tbl_block_open, kw_frame - tbl_block_open, kw_if_arch - tbl_block_open, kw_if_abi - tbl_block_open, kw_if_gpu - tbl_block_open, kw_if_const - tbl_block_open, kw_do - tbl_block_open, 0
tbl_dfs_open:
	qword kw_if - tbl_dfs_open, kw_while - tbl_dfs_open, kw_repeat - tbl_dfs_open, kw_match - tbl_dfs_open, kw_frame - tbl_dfs_open, kw_if_arch - tbl_dfs_open, kw_if_abi - tbl_dfs_open, kw_if_os - tbl_dfs_open, kw_if_gpu - tbl_dfs_open, kw_if_const - tbl_dfs_open, kw_do - tbl_dfs_open, 0
tbl_w64_open:
	qword kw_if - tbl_w64_open, kw_while - tbl_w64_open, kw_repeat - tbl_w64_open, kw_match - tbl_w64_open, kw_frame - tbl_w64_open, kw_if_arch - tbl_w64_open, kw_if_abi - tbl_w64_open, kw_if_gpu - tbl_w64_open, kw_if_const - tbl_w64_open, kw_do - tbl_w64_open
	qword kw_region - tbl_w64_open, kw_contract - tbl_w64_open, kw_struct - tbl_w64_open, kw_enum - tbl_w64_open, kw_callback - tbl_w64_open, kw_dll_import - tbl_w64_open, kw_shader - tbl_w64_open, 0
tbl_w64_abi:
	qword kw_win64_x64 - tbl_w64_abi, kw_win64 - tbl_w64_abi, kw_windows - tbl_w64_abi, kw_win_x86_64 - tbl_w64_abi, kw_llp64 - tbl_w64_abi, 0
tbl_x86_arch:
	qword kw_x86 - tbl_x86_arch, kw_x86_64 - tbl_x86_arch, kw_amd64 - tbl_x86_arch, 0
kw_struct:     byte "struct", 0
kw_enum:       byte "enum", 0
kw_callback:   byte "callback", 0
kw_shader:     byte "shader", 0
kw_windows:    byte "windows", 0
kw_win_x86_64: byte "windows_x86_64", 0
kw_llp64:      byte "llp64", 0
kw_x86_64:     byte "x86_64", 0
kw_amd64:      byte "amd64", 0
kw_let:        byte "let", 0
kw_div:        byte "div", 0
kw_idiv:       byte "idiv", 0
kw_cqo:        byte "cqo", 0
kw_cdq:        byte "cdq", 0
kw_cwd:        byte "cwd", 0
kw_mul:        byte "mul", 0
kw_imul:       byte "imul", 0
kw_xor:        byte "xor", 0
kw_rdx:        byte "rdx", 0
kw_edx:        byte "edx", 0
kw_addr:       byte "addr", 0
kw_addr_near:  byte "addr.near", 0
kw_movi:       byte "movi", 0
kw_tail_invoke: byte "tail_invoke", 0
kw_goto:       byte "goto", 0
kw_coloneq:    byte ":=", 0
kw_sysv_x64:   byte "sysv_x64", 0
kw_linux:      byte "linux", 0
kw_linux_x64:  byte "linux_x86_64", 0
kw_sysv_amd64: byte "sysv_amd64", 0
kw_darwin_x64: byte "darwin_x64", 0
kw_darwin:     byte "darwin", 0
kw_macos:      byte "macos", 0
kw_macos_x64:  byte "macos_x86_64", 0
kw_movzx:      byte "movzx", 0
kw_movsx:      byte "movsx", 0
kw_movsxd:     byte "movsxd", 0
kw_when:       byte "when", 0
kw_assert:     byte "assert", 0
kw_assert_dist: byte "assert_distinct", 0

align 8
tbl_linux_abi:
	qword kw_sysv_x64 - tbl_linux_abi, kw_linux - tbl_linux_abi, kw_linux_x64 - tbl_linux_abi, kw_sysv_amd64 - tbl_linux_abi, 0
tbl_darwin_abi:
	qword kw_darwin_x64 - tbl_darwin_abi, kw_darwin - tbl_darwin_abi, kw_macos - tbl_darwin_abi, kw_macos_x64 - tbl_darwin_abi, 0
tbl_div_op:
	qword kw_div - tbl_div_op, kw_idiv - tbl_div_op, kw_cqo - tbl_div_op, kw_cdq - tbl_div_op, kw_cwd - tbl_div_op, kw_mul - tbl_div_op, 0
tbl_rdx_reg:
	qword kw_rdx - tbl_rdx_reg, kw_edx - tbl_rdx_reg, 0
tbl_x86_wr_op:
	qword er_mov - tbl_x86_wr_op, kw_lea - tbl_x86_wr_op, kw_movzx - tbl_x86_wr_op, kw_movsx - tbl_x86_wr_op, kw_movsxd - tbl_x86_wr_op, er_pop - tbl_x86_wr_op, 0
tbl_addr_op:
	qword kw_addr - tbl_addr_op, kw_addr_near - tbl_addr_op, kw_addr_stack - tbl_addr_op, kw_movi - tbl_addr_op, 0
tbl_div_gen_open:
	qword kw_frame - tbl_div_gen_open, kw_if_os - tbl_div_gen_open, kw_if_gpu - tbl_div_gen_open, kw_if_const - tbl_div_gen_open, 0

align 4
