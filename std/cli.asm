// std/cli.asm — Layer 1: Freestanding Command-Line & Environment Parser
// Dependencies: none (genuinely freestanding, OS-independent)
// Regions: text (0 bytes emitted on import)

module_version 1, 0, 0

// ---- Routine Contracts ----

// hydro: function has_flag(argc: u64, argv: **const u8, flag: *const u8): u64
contract has_flag
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 24
	stack_net 0
end

// hydro: function find_flag(argc: u64, argv: **const u8, flag: *const u8): *const u8
contract find_flag
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 24
	stack_net 0
end

// hydro: function positional(argc: u64, argv: **const u8, index: u64): *const u8
contract positional
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 24
	stack_net 0
end

// hydro: function cmdline_has_flag(cmdline: *const u8, flag: *const u8): u64
contract cmdline_has_flag
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmdline_find_flag(cmdline: *const u8, flag: *const u8, out_buf: *u8, out_cap: u64): *const u8
contract cmdline_find_flag
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 24
	stack_net 0
end

// hydro: function env_get(envp: **const u8, key: *const u8): *const u8
contract env_get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16

// has_flag(arg0=argc, arg1=argv, arg2=flag) -> ret0=1 if found in argv[1..argc-1] before "--", else 0
// Supports "--flag" and "--flag=val"; stops at standalone "--".
align 4
has_flag:
	frame save abi.s0, abi.s1 align 16
		do native
			let argc @ abi.arg0, argv @ abi.arg1, flag @ abi.arg2
			let i @ abi.arg3, s @ abi.t0, j @ abi.t1
			let c1 @ abi.s0, c2 @ abi.s1, res @ abi.ret0
			if argv == 0 then
				res = 0
				goto .done
			end
			if flag == 0 then
				res = 0
				goto .done
			end
			c2 = mem8[flag]
			if c2 == 0 then
				res = 0
				goto .done
			end
			i = 1
			while i <u argc do
				s = mem64[argv + i * 8]
				if s == 0 then
					break
				end
				// Stop at end-of-options sentinel "--"
				c1 = mem8[s]
				if c1 == '-' then
					c1 = mem8[s + 1]
					if c1 == '-' then
						c1 = mem8[s + 2]
						if c1 == 0 then
							break
						end
					end
				end
				// Match s == flag or s starts with flag followed by '='
				j = 0
				repeat
					c2 = mem8[flag + j]
					if c2 == 0 then
						c1 = mem8[s + j]
						if c1 == 0 then
							res = 1
							goto .done
						end
						if c1 == '=' then
							res = 1
							goto .done
						end
						break
					end
					c1 = mem8[s + j]
					if c1 ~= c2 then
						break
					end
					j += 1
				until j <s 0
				i += 1
			end
			res = 0
			.done:
		end
	end
	ret

	// find_flag(arg0=argc, arg1=argv, arg2=flag) -> ret0=value cstr ptr or 0
	// Supports "--flag val" and "--flag=val"; stops at "--".
	align 4
find_flag:
	frame save abi.s0, abi.s1 align 16
		do native
			let argc @ abi.arg0, argv @ abi.arg1, flag @ abi.arg2
			let i @ abi.arg3, s @ abi.t0, j @ abi.t1
			let c1 @ abi.s0, c2 @ abi.s1, res @ abi.ret0
			if argv == 0 then
				res = 0
				goto .done
			end
			if flag == 0 then
				res = 0
				goto .done
			end
			c2 = mem8[flag]
			if c2 == 0 then
				res = 0
				goto .done
			end
			i = 1
			while i <u argc do
				s = mem64[argv + i * 8]
				if s == 0 then
					break
				end
				// Stop at end-of-options sentinel "--"
				c1 = mem8[s]
				if c1 == '-' then
					c1 = mem8[s + 1]
					if c1 == '-' then
						c1 = mem8[s + 2]
						if c1 == 0 then
							break
						end
					end
				end
				// Match flag prefix against s
				j = 0
				repeat
					c2 = mem8[flag + j]
					if c2 == 0 then
						c1 = mem8[s + j]
						if c1 == '=' then
							s += j
							s += 1
							res = s
							goto .done
						end
						if c1 == 0 then
							i += 1
							if i <u argc then
								res = mem64[argv + i * 8]
								goto .done
							end
							res = 0
							goto .done
						end
						break
					end
					c1 = mem8[s + j]
					if c1 ~= c2 then
						break
					end
					j += 1
				until j <s 0
				i += 1
			end
			res = 0
			.done:
		end
	end
	ret

	// positional(arg0=argc, arg1=argv, arg2=index) -> ret0=index-th non-flag positional arg or 0
	// Skips "-*" flags before "--"; treats all tokens after "--" as positional arguments.
	align 4
positional:
	frame save abi.s0, abi.s1 align 16
		do native
			let argc @ abi.arg0, argv @ abi.arg1, index @ abi.arg2
			let i @ abi.arg3, s @ abi.t0, c1 @ abi.t1
			let pos_count @ abi.s0, after_dd @ abi.s1, res @ abi.ret0
			if argv == 0 then
				res = 0
				goto .done
			end
			i = 1
			pos_count = 0
			after_dd = 0
			while i <u argc do
				s = mem64[argv + i * 8]
				if s == 0 then
					break
				end
				if after_dd == 0 then
					c1 = mem8[s]
					if c1 == '-' then
						c1 = mem8[s + 1]
						if c1 == '-' then
							c1 = mem8[s + 2]
							if c1 == 0 then
								after_dd = 1
							end
						end
						i += 1
						continue
					end
				end
				if pos_count == index then
					res = s
					goto .done
				end
				pos_count += 1
				i += 1
			end
			res = 0
			.done:
		end
	end
	ret

	// cmdline_has_flag(arg0=cmdline_cstr, arg1=flag_cstr) -> ret0=1 if found as whole unquoted token (or --flag=val) before "--", else 0
	align 4
cmdline_has_flag:
	do native
		let cmdline @ abi.arg0, flag @ abi.arg1
		let j @ abi.arg2, c1 @ abi.arg3, c2 @ abi.t0
		let res @ abi.ret0
		if cmdline == 0 then
			res = 0
			ret
		end
		if flag == 0 then
			res = 0
			ret
		end
		c2 = mem8[flag]
		if c2 == 0 then
			res = 0
			ret
		end
		.next_tok:
		c1 = mem8[cmdline]
		while c1 ~= 0 do
			match c1
				when ' ', 9, 10, 13 then
					cmdline += 1
					c1 = mem8[cmdline]
				else
					break
			end
		end
		if c1 == 0 then
			res = 0
			ret
		end
		// Stop at standalone "--" end-of-options sentinel
		if c1 == '-' then
			c2 = mem8[cmdline + 1]
			if c2 == '-' then
				c2 = mem8[cmdline + 2]
				match c2
					when 0, ' ', 9, 10, 13 then
						res = 0
						ret
				end
			end
		end
		// Match flag at start of unquoted token (supports --flag and --flag=val)
		if c1 ~= '"' then
			j = 0
			repeat
				c2 = mem8[flag + j]
				if c2 == 0 then
					c1 = mem8[cmdline + j]
					match c1
						when 0, ' ', 9, 10, 13, '=' then
							res = 1
							ret
					end
					break
				end
				c1 = mem8[cmdline + j]
				if c1 ~= c2 then
					break
				end
				j += 1
			until j <s 0
		end
		// Skip remainder of current token, skipping "..." quoted spans (handling \" and \\)
		c1 = mem8[cmdline]
		while c1 ~= 0 do
			match c1
				when ' ', 9, 10, 13 goto .next_tok
				when '"' then
					cmdline += 1
					c1 = mem8[cmdline]
					while c1 ~= 0 do
						cmdline += 1
						if c1 == '"' then
							break
						end
						if c1 == '\\' then
							c2 = mem8[cmdline]
							if c2 == '"' then
								cmdline += 1
							elseif c2 == '\\' then
								cmdline += 1
							end
						end
						c1 = mem8[cmdline]
					end
				else
					cmdline += 1
			end
			c1 = mem8[cmdline]
		end
		res = 0
		ret
	end

// cmdline_find_flag(arg0=cmdline_cstr, arg1=flag_cstr, arg2=out_buf, arg3=out_cap) -> ret0=out_buf or 0
// Tokenizes cmdline_cstr at unquoted whitespace boundaries, stops at standalone "--", skips "..."
// quoted spans, and extracts the value for "--flag val" or "--flag=val" (unquoting "..." and
// unescaping \" and \\) into out_buf (NUL-terminated, bounded by out_cap).
// Returns out_buf on match, 0 if flag not found or value missing or out_cap < 2.
align 4
cmdline_find_flag:
	frame save abi.s0, abi.s1 align 16
		do native
			let cmdline @ abi.arg0, flag @ abi.arg1, out_buf @ abi.arg2, out_cap @ abi.arg3
			let j @ abi.t0, c2 @ abi.t1, c1 @ abi.s0, esc @ abi.s1
			let dst @ abi.t0, rem @ abi.t1
			let res @ abi.ret0
			if out_cap <u 2 then
				goto .none
			end
			if cmdline == 0 then
				goto .none
			end
			if flag == 0 then
				goto .none
			end
			if out_buf == 0 then
				goto .none
			end
			c1 = mem8[flag]
			if c1 == 0 then
				goto .none
			end

			.next_tok:
			c1 = mem8[cmdline]
			while c1 ~= 0 do
				match c1
					when ' ', 9, 10, 13 then
						cmdline += 1
						c1 = mem8[cmdline]
					else
						break
				end
			end
			if c1 == 0 then
				goto .none
			end
			// Stop at standalone "--" end-of-options sentinel
			if c1 == '-' then
				c2 = mem8[cmdline + 1]
				if c2 == '-' then
					c2 = mem8[cmdline + 2]
					match c2
						when 0, ' ', 9, 10, 13 goto .none
					end
				end
			end
			// Match flag at start of unquoted token
			if c1 ~= '"' then
				j = 0
				repeat
					c2 = mem8[flag + j]
					if c2 == 0 then
						c1 = mem8[cmdline + j]
						if c1 == '=' then
							cmdline += j
							cmdline += 1
							c1 = mem8[cmdline]
							if c1 == 0 then
								goto .none
							end
							goto .copy
						end
						match c1
							when ' ', 9, 10, 13 then
								cmdline += j
								goto .ws
						end
						break
					end
					c1 = mem8[cmdline + j]
					if c1 ~= c2 then
						break
					end
					j += 1
				until j <s 0
			end
			// Skip remainder of current token, skipping "..." quoted spans (handling \" and \\)
			c1 = mem8[cmdline]
			while c1 ~= 0 do
				match c1
					when ' ', 9, 10, 13 goto .next_tok
					when '"' then
						cmdline += 1
						c1 = mem8[cmdline]
						while c1 ~= 0 do
							cmdline += 1
							if c1 == '"' then
								break
							end
							if c1 == '\\' then
								c2 = mem8[cmdline]
								if c2 == '"' then
									cmdline += 1
								elseif c2 == '\\' then
									cmdline += 1
								end
							end
							c1 = mem8[cmdline]
						end
					else
						cmdline += 1
				end
				c1 = mem8[cmdline]
			end
			goto .none

			.ws:
			c1 = mem8[cmdline]
			while c1 ~= 0 do
				match c1
					when ' ', 9, 10, 13 then
						cmdline += 1
						c1 = mem8[cmdline]
					else
						goto .copy
				end
			end
			goto .none

			.copy:
			dst = out_buf
			rem = out_cap
			rem -= 1
			if c1 == '"' then
				cmdline += 1
				repeat
					c1 = mem8[cmdline]
					if c1 == 0 then
						break
					end
					cmdline += 1
					if c1 == '"' then
						break
					end
					if c1 == '\\' then
						esc = mem8[cmdline]
						if esc == '"' then
							c1 = esc
							cmdline += 1
						elseif esc == '\\' then
							c1 = esc
							cmdline += 1
						end
					end
					if rem == 0 then
						break
					end
					mem8[dst] = c1
					dst += 1
					rem -= 1
				until rem <s 0
			else
				repeat
					c1 = mem8[cmdline]
					match c1
						when 0, ' ', 9, 10, 13 then
							break
					end
					cmdline += 1
					if rem == 0 then
						break
					end
					mem8[dst] = c1
					dst += 1
					rem -= 1
				until rem <s 0
			end
			c1 = 0
			mem8[dst] = c1
			if dst == out_buf then
				goto .none
			end
			res = out_buf
			goto .done

			.none:
			res = 0
			.done:
		end
	end
	ret

	// env_get(arg0=envp, arg1=key) -> ret0=pointer to VALUE in "KEY=VALUE" or 0
	align 4
env_get:
	do native
		let envp @ abi.arg0, key @ abi.arg1
		let entry @ abi.arg2, j @ abi.arg3, c1 @ abi.t0, c2 @ abi.t1
		let res @ abi.ret0
		if envp == 0 then
			res = 0
			ret
		end
		if key == 0 then
			res = 0
			ret
		end
		c2 = mem8[key]
		if c2 == 0 then
			res = 0
			ret
		end
		entry = mem64[envp]
		while entry ~= 0 do
			j = 0
			repeat
				c2 = mem8[key + j]
				if c2 == 0 then
					c1 = mem8[entry + j]
					if c1 == '=' then
						entry += j
						entry += 1
						res = entry
						ret
					end
					break
				end
				c1 = mem8[entry + j]
				if c1 ~= c2 then
					break
				end
				j += 1
			until j <s 0
			envp += 8
			entry = mem64[envp]
		end
		res = 0
		ret
	end

end
