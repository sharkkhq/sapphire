contract ends_with_hydro
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract check_hydro_companion_conflict
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

align 4
// ends_with_hydro(arg0=cstr) -> ret0=1 if path ends with ".hydro", else 0
ends_with_hydro:
	do
		let p @ abi.arg0, n @ abi.arg1, c @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		if p == 0 then
			r0 = 0
			ret
		end
		n = 0
		.ewh_len:
		c:32 = mem8[p + n]
		if c:32 ~= 0 then
			n += 1
			goto .ewh_len
		end
		if n <u 6 then
			r0 = 0
			ret
		end
		n -= 6
		t0 = p
		t0 += n
		c:32 = mem8[t0]
		if c:32 ~= '.' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 1]
		if c:32 ~= 'h' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 2]
		if c:32 ~= 'y' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 3]
		if c:32 ~= 'd' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 4]
		if c:32 ~= 'r' then
			r0 = 0
			ret
		end
		c:32 = mem8[t0 + 5]
		if c:32 ~= 'o' then
			r0 = 0
			ret
		end
		r0 = 1
		ret
	end

align 4
// check_hydro_companion_conflict(arg0=canon_asm_path, arg1=src_ptr, arg2=src_len, arg3=inc_file, arg4=inc_line) -> ret0=1(ok)/0(conflict)
check_hydro_companion_conflict:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_path @ abi.s0, s_file @ abi.s1, s_line @ abi.s2, s_hpath @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_path = a0
			s_file = a3
			s_line = a4

			if a2 <u 21 then
				r0 = 1
				goto .chc_ret
			end
			addr.near @a0, _hb_gen_hdr
			s_idx = 0
			while s_idx <u 21 do
				t0:32 = mem8[a1 + s_idx]
				t1:32 = mem8[a0 + s_idx]
				if t0:32 ~= t1:32 then
					r0 = 1
					goto .chc_ret
				end
				s_idx += 1
			end

			a0 = s_path
			invoke sys.strlen
			if r0 <u 4 then
				r0 = 1
				goto .chc_ret
			end
			s_idx = r0
			s_idx -= 4
			a0 = s_path
			a0 += s_idx
			t0:32 = mem8[a0]
			if t0:32 ~= '.' then
				r0 = 1
				goto .chc_ret
			end
			t0:32 = mem8[a0 + 1]
			if t0:32 ~= 'a' then
				r0 = 1
				goto .chc_ret
			end
			t0:32 = mem8[a0 + 2]
			if t0:32 ~= 's' then
				r0 = 1
				goto .chc_ret
			end
			t0:32 = mem8[a0 + 3]
			if t0:32 ~= 'm' then
				r0 = 1
				goto .chc_ret
			end

			a0 = s_idx
			a0 += 7
			invoke sys.alloc
			s_hpath = r0
			a1 = 0
			while a1 <u s_idx do
				t0:32 = mem8[s_path + a1]
				mem8[s_hpath + a1] = t0
				a1 += 1
			end
			a0 = s_hpath
			a0 += s_idx
			t0 = '.'
			mem8[a0] = t0
			t0 = 'h'
			mem8[a0 + 1] = t0
			t0 = 'y'
			mem8[a0 + 2] = t0
			t0 = 'd'
			mem8[a0 + 3] = t0
			t0 = 'r'
			mem8[a0 + 4] = t0
			t0 = 'o'
			mem8[a0 + 5] = t0
			t0 = 0
			mem8[a0 + 6] = t0

			s_idx = 0
			.chc_mod_lp:
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if s_idx <s t0 then
				t1 = mem64[state + sapphire.ST_MODS]
				a0 = s_idx
				t0 = sapphire.MOD_SIZE
				a0 *= t0
				t1 += a0
				a1 = mem64[t1 + sapphire.MOD_NORM]
				a0 = s_hpath
				invoke sys.streq
				if r0 ~= 0 then
					a0 = s_file
					a1 = s_line
					addr.near @a2, _hb_m_conflict
					invoke sys.diag_err
					r0 = 0
					goto .chc_ret
				end
				s_idx += 1
				goto .chc_mod_lp
			end
			r0 = 1
			.chc_ret:
		end
		ret
	end

contract check_hydro_vs_asm_conflict
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// check_hydro_vs_asm_conflict(arg0=canon_hydro_path, arg1=inc_file, arg2=inc_line) -> ret0=1(ok)/0(conflict)
// Symmetric check when a generated .asm companion was imported BEFORE its .hydro source.
align 4
check_hydro_vs_asm_conflict:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_path @ abi.s0, s_file @ abi.s1, s_line @ abi.s2, s_apath @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_path = a0
			s_file = a1
			s_line = a2
			a0 = s_path
			invoke sys.strlen
			if r0 <u 6 then
				r0 = 1
				goto .cha_ret
			end
			s_idx = r0
			s_idx -= 6
			a0 = s_idx
			a0 += 5
			invoke sys.alloc
			s_apath = r0
			a1 = 0
			while a1 <u s_idx do
				t0:32 = mem8[s_path + a1]
				mem8[s_apath + a1] = t0:32
				a1 += 1
			end
			a0 = s_apath
			a0 += s_idx
			t0 = '.'
			mem8[a0] = t0:32
			t0 = 'a'
			mem8[a0 + 1] = t0:32
			t0 = 's'
			mem8[a0 + 2] = t0:32
			t0 = 'm'
			mem8[a0 + 3] = t0:32
			t0 = 0
			mem8[a0 + 4] = t0:32

			s_idx = 0
			.cha_mod_lp:
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if s_idx <s t0 then
				t1 = mem64[state + sapphire.ST_MODS]
				a0 = s_idx
				t0 = sapphire.MOD_SIZE
				a0 *= t0
				t1 += a0
				a1 = mem64[t1 + sapphire.MOD_NORM]
				a0 = s_apath
				invoke sys.streq
				if r0 ~= 0 then
					a0 = s_apath
					invoke sys.read_file
					if r0 ~= 0 then
						if r1 >=u 21 then
							a1 = 0
							addr.near @a2, _hb_gen_hdr
							while a1 <u 21 do
								t0:32 = mem8[r0 + a1]
								t1:32 = mem8[a2 + a1]
								if t0:32 ~= t1:32 then
									break
								end
								a1 += 1
							end
							if a1 == 21 then
								a0 = s_file
								a1 = s_line
								addr.near @a2, _hb_m_conflict
								invoke sys.diag_err
								r0 = 0
								goto .cha_ret
							end
						end
					end
				end
				s_idx += 1
				goto .cha_mod_lp
			end
			r0 = 1
			.cha_ret:
		end
		ret
	end

_hb_gen_hdr:      byte "// Generated by hydro", 0
_hb_m_conflict:   byte "conflicting import: generated .asm companion imported alongside its .hydro source", 0
