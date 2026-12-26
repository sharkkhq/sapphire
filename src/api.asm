// src/api.asm — Fast native module, contract, and stdlib API introspection (`sapphire api`)
// Portable across sysv_x64, aapcs64, and darwin_a64; 100% contract-verified, zero artificial caps.

// ============================================================================
// Item Record Layout (96 bytes, dynamically grown array)
// ============================================================================

enum ApiKind
	REGION
	EXPORT
	ALIAS
	STRUCT
	ENUM
	CONTRACT
	IMPORT
	PIN
	BITFIELD
	SHADER
	FUNCTION
	UNION
	TYPE
	CONST
end
assert ApiKind.COUNT == 14

struct ApiItem
	kind:       u64     // +0   ApiKind.*
	line:       u64     // +8   1-based source line
	name:       u64     // +16  primary name/header cstr
	extra:      u64     // +24  secondary text (region attrs / alias target / struct fields / enum variants / hydro sig)
	in_str:     u64     // +32  contract inputs cstr (or 0)
	out_str:    u64     // +40  contract outputs cstr (or 0)
	clob_str:   u64     // +48  contract clobbers cstr (or 0)
	smax_str:   u64     // +56  contract stack_max cstr (or 0)
	snet_str:   u64     // +64  contract stack_net cstr (or 0)
	flags:      u64     // +72  bit0=callback, bit1=noreturn
	start_off:  u64     // +80  byte offset of declaration start (incl. preceding // hydro: line)
	end_off:    u64     // +88  exclusive byte offset of declaration end
	body_line:  u64     // +96  1-based line of matching routine label (0 if none)
	body_start: u64     // +104 byte offset of routine body start
	body_end:   u64     // +112 exclusive byte offset of routine body end
	_pad:       u64     // +120
end
assert ApiItem.SIZE == 128

AF_CALLBACK = 1
AF_NORETURN = 2
AF_HYDRO_SIGNATURE = 4

struct ApiList
	items: u64          // +0  ApiItem*
	len:   u64          // +8
	cap:   u64          // +16
	ver:   u64          // +24 module_version cstr (or 0)
end
assert ApiList.SIZE == 32

// ============================================================================
// Contracts
// ============================================================================

contract _has_substr_ci
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _starts_kw
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _trim_slice
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _strip_comment
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _dup_slice
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _join_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _push_item
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _resolve_api_path
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _item_matches_filter
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _scan_source
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _scan_lines
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _hydro_keyword
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _hydro_decl
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _hydro_depth
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _emit_api_json
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _emit_api_text
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _run_std_list
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _run_std_search
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_api_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract write_std_api_index
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================

align 4
// _has_substr_ci(arg0=haystack_cstr, arg1=needle_cstr) -> ret0=1 if needle in haystack (case-insensitive)
_has_substr_ci:
	do
		let hay @ abi.arg0, ndl @ abi.arg1, i @ abi.arg2, j @ abi.arg3
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if ndl == 0 then
			res = 1
			ret
		end
		c2:32 = mem8[ndl]
		if c2:32 == 0 then
			res = 1
			ret
		end
		if hay == 0 then
			res = 0
			ret
		end
		i = 0
		while hay == hay do
			c1:32 = mem8[hay + i]
			if c1:32 == 0 then
				res = 0
				ret
			end
			j = 0
			while hay == hay do
				c2:32 = mem8[ndl + j]
				if c2:32 == 0 then
					res = 1
					ret
				end
				c1 = i
				c1 += j
				c1:32 = mem8[hay + c1]
				if c1:32 == 0 then
					res = 0
					ret
				end
				if c1:32 >=u 'A' then
					if c1:32 <=u 'Z' then
						c1 += 32
					end
				end
				if c2:32 >=u 'A' then
					if c2:32 <=u 'Z' then
						c2 += 32
					end
				end
				if c1:32 ~= c2:32 then
					break
				end
				j += 1
			end
			i += 1
		end
		res = 0
		ret
	end

align 4
// _starts_kw(arg0=ptr, arg1=end, arg2=kw_cstr) -> ret0=ptr_after_kw_and_ws (or 0 if no word-boundary match)
_starts_kw:
	do
		let ptr @ abi.arg0, endp @ abi.arg1, kw @ abi.arg2, i @ abi.arg3
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		i = 0
		while ptr == ptr do
			c2:32 = mem8[kw + i]
			if c2:32 == 0 then
				break
			end
			c1 = ptr
			c1 += i
			if c1 >=u endp then
				res = 0
				ret
			end
			c1:32 = mem8[c1]
			if c1:32 ~= c2:32 then
				res = 0
				ret
			end
			i += 1
		end
		res := ptr
		res += i
		if res <u endp then
			c1:32 = mem8[res]
			// Must end at whitespace, ',', ':', or end-of-slice (not ident char)
			if c1:32 ~= ' ' then
				if c1:32 ~= 9 then
					if c1:32 ~= ',' then
						if c1:32 ~= ':' then
							res = 0
							ret
						end
					end
				end
			end
			while res <u endp do
				c1:32 = mem8[res]
				if c1:32 == ' ' then
					res += 1
				elseif c1:32 == 9 then
					res += 1
				else
					break
				end
			end
		end
		ret
	end

align 4
// _trim_slice(arg0=ptr, arg1=end) -> ret0=new_ptr, ret1=new_end
_trim_slice:
	do
		let ptr @ abi.arg0, endp @ abi.arg1, tmp @ abi.arg2, c @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1
		while ptr <u endp do
			c:32 = mem8[ptr]
			if c:32 == ' ' then
				ptr += 1
			elseif c:32 == 9 then
				ptr += 1
			elseif c:32 == 13 then
				ptr += 1
			else
				break
			end
		end
		while endp >u ptr do
			tmp = endp
			tmp -= 1
			c:32 = mem8[tmp]
			if c:32 == ' ' then
				endp = tmp
			elseif c:32 == 9 then
				endp = tmp
			elseif c:32 == 13 then
				endp = tmp
			else
				break
			end
		end
		r0 := ptr
		r1 := endp
		ret
	end

align 4
// _strip_comment(arg0=ptr, arg1=end) -> ret0=new_end (stops at unquoted //)
_strip_comment:
	do
		let ptr @ abi.arg0, endp @ abi.arg1, cur @ abi.arg2, inq @ abi.arg3
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		cur = ptr
		inq = 0
		while cur <u endp do
			c1:32 = mem8[cur]
			if inq ~= 0 then
				if c1:32 == '\\' then
					cur += 2
					continue
				end
				if c1:32 == inq:32 then
					inq = 0
				end
				cur += 1
			else
				if c1:32 == '"' then
					inq = '"'
					cur += 1
				elseif c1:32 == '\'' then
					inq = '\''
					cur += 1
				elseif c1:32 == '/' then
					c2 = cur
					c2 += 1
					if c2 <u endp then
						c2:32 = mem8[c2]
						if c2:32 == '/' then
							res := cur
							ret
						end
					end
					cur += 1
				else
					cur += 1
				end
			end
		end
		res := endp
		ret
	end

align 4
// _dup_slice(arg0=ptr, arg1=end) -> ret0=arena NUL-terminated cstr
_dup_slice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let ptr @ abi.s0, n @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ptr = a0
			n = a1
			n -= a0
			a0 = n
			a0 += 1
			invoke sys.alloc
			t0 = 0
			while t0 <u n do
				a1:32 = mem8[ptr + t0]
				mem8[r0 + t0] = a1:32
				t0 += 1
			end
			t0 = 0
			mem8[r0 + n] = t0:32
		end
		ret
	end

align 4
// _join_cstr(arg0=a_or_0, arg1=sep_cstr, arg2=b_cstr) -> ret0=joined cstr (returns b if a==0)
_join_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let sa @ abi.s0, sep @ abi.s1, sb @ abi.s2, la @ abi.s3, lsep @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lb: u64, dst: u64), align 16
			if a0 == 0 then
				r0 := a2
				goto .jc_ret
			end
			sa = a0
			sep = a1
			sb = a2
			invoke sys.strlen
			la = r0
			a0 = sep
			invoke sys.strlen
			lsep = r0
			a0 = sb
			invoke sys.strlen
			mem64[stack + frame.lb] = r0
			// Join into newly allocated buffer
			a0 := r0
			a0 += la
			a0 += lsep
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.dst] = r0
			a1 := r0
			t0 = 0
			while t0 <u la do
				a2:32 = mem8[sa + t0]
				mem8[a1 + t0] = a2:32
				t0 += 1
			end
			a1 += la
			t0 = 0
			while t0 <u lsep do
				a2:32 = mem8[sep + t0]
				mem8[a1 + t0] = a2:32
				t0 += 1
			end
			a1 += lsep
			la = mem64[stack + frame.lb]
			t0 = 0
			while t0 <u la do
				a2:32 = mem8[sb + t0]
				mem8[a1 + t0] = a2:32
				t0 += 1
			end
			t0 = 0
			mem8[a1 + la] = t0:32
			r0 = mem64[stack + frame.dst]
			.jc_ret:
		end
		ret
	end

align 4
// _push_item(arg0=ApiList*) -> ret0=zeroed ApiItem*
_push_item:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lst @ abi.s0, n @ abi.s1, cap @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			lst = a0
			n = mem64[lst + ApiList.len]
			cap = mem64[lst + ApiList.cap]
			if n >=u cap then
				if cap == 0 then
					cap = 32
				else
					cap <<= 1
				end
				// cap * 128 = cap << 7
				a0 = cap
				a0 <<= 7
				invoke sys.alloc
				a1 = mem64[lst + ApiList.items]
				a2 = n
				a2 <<= 7
				t0 = 0
				while t0 <u a2 do
					t1 = mem64[a1 + t0]
					mem64[r0 + t0] = t1
					t0 += 8
				end
				mem64[lst + ApiList.items] = r0
				mem64[lst + ApiList.cap] = cap
			end
			a0 = mem64[lst + ApiList.items]
			t0 = n
			t0 <<= 7
			r0 := a0
			r0 += t0
			n += 1
			mem64[lst + ApiList.len] = n
		end
		ret
	end

align 4
// _resolve_api_path(arg0=in_path) -> ret0=resolved_path_cstr
_resolve_api_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let in_p @ abi.s0, std_d @ abi.s1, slash @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			in_p = a0
			// Standalone '-' (stdin) or existing local path: use directly
			t0:32 = mem8[in_p]
			if t0:32 == '-' then
				t0:32 = mem8[in_p + 1]
				if t0:32 == 0 then
					r0 := in_p
					goto .rap_ret
				end
			end
			a0 = in_p
			invoke sys.file_exists
			if r0 ~= 0 then
				r0 := in_p
				goto .rap_ret
			end
			// Try std/<rest> via discovered ST_STD_DIR
			t0:32 = mem8[in_p]
			if t0:32 == 's' then
				t0:32 = mem8[in_p + 1]
				if t0:32 == 't' then
					t0:32 = mem8[in_p + 2]
					if t0:32 == 'd' then
						t0:32 = mem8[in_p + 3]
						if t0:32 == '/' then
							std_d = mem64[state + sapphire.ST_STD_DIR]
							if std_d ~= 0 then
								a0 = std_d
								addr.near @a1, api_s_slash
								a2 = in_p
								a2 += 4
								invoke _join_cstr
								goto .rap_ret
							end
						end
					end
				end
			end
			// Try <pkg>/<rest> via sapphire.toml [packages]
			slash = 0
			t0 = 0
			while in_p == in_p do
				t1:32 = mem8[in_p + t0]
				if t1:32 == 0 then
					break
				end
				if t1:32 == '/' then
					slash = t0
					break
				end
				t0 += 1
			end
			if slash ~= 0 then
				a0 = in_p
				a1 = slash
				invoke toml.find_pkg
				if r0 ~= 0 then
					a0 := r0
					addr.near @a1, api_s_slash
					a2 = in_p
					a2 += slash
					a2 += 1
					invoke _join_cstr
					goto .rap_ret
				end
			end
			r0 := in_p
			.rap_ret:
		end
		ret
	end

align 4
// _item_matches_filter(arg0=ApiItem*, arg1=filter_cstr_or_0) -> ret0=1/0
_item_matches_filter:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let it @ abi.s0, flt @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			it = a0
			flt = a1
			if flt == 0 then
				r0 = 1
				goto .imf_ret
			end
			a0 = mem64[it + ApiItem.name]
			a1 = flt
			invoke _has_substr_ci
			if r0 ~= 0 then
				goto .imf_ret
			end
			a0 = mem64[it + ApiItem.extra]
			a1 = flt
			invoke _has_substr_ci
			.imf_ret:
		end
		ret
	end

align 4
// Match a table of (relative keyword offset, value) pairs.
_hydro_keyword:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let first @ abi.s0, last @ abi.s1, table @ abi.s2, entry @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			first = a0
			last = a1
			table = a2
			entry = table
			.hk_next:
			a2 = mem64[entry]
			if a2 == 0 then
				r0 = 0
				r1 = 0
			else
				a2 += table
				a0 = first
				a1 = last
				invoke _starts_kw
				if r0 == 0 then
					entry += 16
					goto .hk_next
				end
				r1 = mem64[entry + 8]
			end
		end
		ret
	end

align 4
// Return (item, kind). Private functions and shaders still open a body but have no item.
_hydro_decl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let first @ abi.s0, last @ abi.s1, lst @ abi.s2, name_p @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(exported: u64), align 16
			first = a0
			last = a1
			lst = a2
			addr.near @a2, api_kw_export
			invoke _starts_kw
			mem64[stack + frame.exported] = r0
			a0 := r0
			if a0 == 0 then
				a0 = first
			elseif a0 <u last then
				// Skip the ABI literal without moving the signature start.
				t0:32 = mem8[a0]
				if t0:32 == '"' then
					a0 += 1
					while a0 <u last do
						t0:32 = mem8[a0]
						a0 += 1
						if t0:32 == '"' then
							break
						elseif t0:32 == '\\' then
							a0 += 1
						end
					end
					a1 = last
					invoke _trim_slice
					a0 := r0
				end
			end
			a1 = last
			addr.near @a2, api_h_decls
			invoke _hydro_keyword
			if r0 == 0 then
				goto .hd_done
			end
			kind = r1
			name_p = r0
			t0 = mem64[stack + frame.exported]
			if t0 == 0 then
				r0 = 0
				goto .hd_done
			end
			if kind == ApiKind.SHADER then
				a0 = name_p
				a1 = last
				addr.near @a2, api_h_stages
				invoke _hydro_keyword
				if r0 == 0 then
					goto .hd_done
				end
				name_p = r0
			end
			first = name_p
			while first <u last do
				a0:32 = mem8[first]
				if kind == ApiKind.FUNCTION then
					if a0:32 == '.' then
						first += 1
						continue
					end
				end
				invoke sys.is_ident_char
				if r0 == 0 then
					break
				end
				first += 1
			end
			if first == name_p then
				goto .hd_skip
			end
			if kind == ApiKind.CONST then
				// Exclude const assert(...), const if and const for.
				a0 = first
				a1 = last
				invoke _trim_slice
				if r0 >=u last then
					goto .hd_skip
				end
				t0:32 = mem8[r0]
				if t0:32 ~= ':' then
					if t0:32 ~= '=' then
						goto .hd_skip
					end
				end
			end
			a0 = name_p
			a1 = first
			invoke _dup_slice
			name_p = r0
			a0 = lst
			invoke _push_item
			mem64[r0 + ApiItem.kind] = kind
			mem64[r0 + ApiItem.name] = name_p
			r1 = kind
			goto .hd_done
			.hd_skip:
			r0 = 0
			r1 = 0
			.hd_done:
		end
		ret
	end

align 4
// Count block tokens, including balanced one-line `if ... then ... end`.
_hydro_depth:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, c @ abi.t0
		let pos @ abi.s0, last @ abi.s1, depth @ abi.s2, first @ abi.s3, quote @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pos = a0
			last = a1
			depth = a2
			while pos <u last do
				c:32 = mem8[pos]
				if c:32 == '"' then
					goto .hy_quote
				elseif c:32 == '\'' then
					.hy_quote:
					quote = c
					pos += 1
					while pos <u last do
						c:32 = mem8[pos]
						pos += 1
						if c == quote then
							break
						elseif c:32 == '\\' then
							pos += 1
						end
					end
					continue
				end
				first = pos
				if c:32 == '.' then
					pos += 1
				end
				while pos <u last do
					a0:32 = mem8[pos]
					invoke sys.is_ident_char
					if r0 == 0 then
						break
					end
					pos += 1
				end
				if pos == first then
					pos += 1
					continue
				end
				a0 = first
				a1 = pos
				addr.near @a2, api_h_blocks
				invoke _hydro_keyword
				if r1 == 2 then
					// Only block defer opens a scope; defer call() does not.
					a0 = pos
					a1 = last
					invoke _trim_slice
					a0 := r0
					a1 = last
					addr.near @a2, api_kw_do
					invoke _starts_kw
					if r0 ~= 0 then
						depth += 1
						pos = r0
					end
					continue
				end
				depth += r1
				if depth == 0 then
					break
				end
			end
			r0 = depth
		end
		ret
	end

align 4
// The server and std index always supply assembly sources.
_scan_source:
	do
		let hydro_mode @ abi.arg3
		hydro_mode = 0
		tail_invoke _scan_lines
	end

align 4
_scan_lines:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cur @ abi.s0, endp @ abi.s1, lst @ abi.s2, lno @ abi.s3, mode @ abi.s4
		// mode: 0=top, 1=contract, 2=fields, 3=enum, 4=Hydro body, 5=signature, 6=attributes
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hydro_mode: u64, signature: u64, parens: u64, src_base: u64, lstart: u64, lend: u64, active_it: u64, pend_hydro: u64, pend_hoff: u64, p_raw: u64, p_end: u64, body_it: u64, body_depth: u64, body_saw_do: u64), align 16
			mem64[stack + frame.hydro_mode] = a3
			mem64[stack + frame.src_base] = a0
			cur = a0
			endp = a0
			endp += a1
			lst = a2
			lno = 0
			mode = 0
			t0 = 0
			mem64[stack + frame.active_it] = t0
			mem64[stack + frame.pend_hydro] = t0
			mem64[stack + frame.pend_hoff] = t0
			mem64[stack + frame.body_it] = t0
			mem64[stack + frame.body_depth] = t0
			mem64[stack + frame.body_saw_do] = t0

			while cur <u endp do
				lno += 1
				mem64[stack + frame.lstart] = cur
				// Find line end
				t0 = cur
				while t0 <u endp do
					t1:32 = mem8[t0]
					if t1:32 == 10 then
						break
					end
					t0 += 1
				end
				mem64[stack + frame.lend] = t0
				if t0 <u endp then
					cur = t0
					cur += 1
				else
					cur = endp
				end

				// Trim full line first to inspect // hydro: comments
				a0 = mem64[stack + frame.lstart]
				a1 = mem64[stack + frame.lend]
				invoke _trim_slice
				mem64[stack + frame.p_raw] = r0
				mem64[stack + frame.p_end] = r1
				if r0 >=u r1 then
					continue
				end

				// Check comment line
				t0:32 = mem8[r0]
				if t0:32 == '/' then
					t1 = r0
					t1 += 1
					if t1 <u r1 then
						t0:32 = mem8[t1]
						if t0:32 == '/' then
							t0 = mem64[stack + frame.hydro_mode]
							if t0 ~= 0 then
								continue
							end
							// Check for `// hydro:`
							a0 := r0
							a0 += 2
							a1 := r1
							invoke _trim_slice
							a0 := r0
							a1 := r1
							addr.near @a2, api_kw_hydro
							invoke _starts_kw
							if r0 ~= 0 then
								// Skip optional ':' and whitespace
								t0 = r0
								t1 = mem64[stack + frame.p_end]
								if t0 <u t1 then
									a2:32 = mem8[t0]
									if a2:32 == ':' then
										t0 += 1
									end
								end
								a0 = t0
								a1 = t1
								invoke _trim_slice
								if r0 <u r1 then
									a0 := r0
									a1 := r1
									invoke _dup_slice
									mem64[stack + frame.pend_hydro] = r0
									t0 = mem64[stack + frame.lstart]
									t1 = mem64[stack + frame.src_base]
									t0 -= t1
									mem64[stack + frame.pend_hoff] = t0
								end
							end
							continue
						end
					end
				end

				// Strip trailing // comments and re-trim
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				invoke _strip_comment
				a1 := r0
				a0 = mem64[stack + frame.p_raw]
				invoke _trim_slice
				mem64[stack + frame.p_raw] = r0
				mem64[stack + frame.p_end] = r1
				if r0 >=u r1 then
					continue
				end

				if mode == 5 then
					goto .hy_signature
				elseif mode == 6 then
					a0 := r0
					a1 := r1
					addr.near @a2, api_h_attrs
					invoke _hydro_keyword
					if r0 ~= 0 then
						if r1 == ApiItem.smax_str then
							a0 := r0
							a1 = mem64[stack + frame.p_end]
							invoke _dup_slice
							t0 = mem64[stack + frame.active_it]
							mem64[t0 + ApiItem.smax_str] = r0
						end
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						invoke _dup_slice
						a2 := r0
						t0 = mem64[stack + frame.active_it]
						a0 = mem64[t0 + ApiItem.extra]
						addr.near @a1, api_s_space
						invoke _join_cstr
						t0 = mem64[stack + frame.active_it]
						mem64[t0 + ApiItem.extra] = r0
						continue
					end
					mode = 4
				end
				if mode == 4 then
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					a2 = mem64[stack + frame.body_depth]
					invoke _hydro_depth
					mem64[stack + frame.body_depth] = r0
					if r0 == 0 then
						mode = 0
						a0 = mem64[stack + frame.active_it]
						if a0 ~= 0 then
							t0 = cur
							t1 = mem64[stack + frame.src_base]
							t0 -= t1
							mem64[a0 + ApiItem.end_off] = t0
						end
					end
					continue
				end

				// Handle active multi-line block body (contract / struct / enum)
				if mode ~= 0 then
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_kw_end
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.p_end]
						if r0 == t0 then
							a0 = mem64[stack + frame.active_it]
							if a0 ~= 0 then
								t0 = cur
								t1 = mem64[stack + frame.src_base]
								t0 -= t1
								mem64[a0 + ApiItem.end_off] = t0
							end
							mode = 0
							t0 = 0
							mem64[stack + frame.active_it] = t0
							continue
						end
					end

					if mode == 1 then
						// Inside contract: inputs / outputs / clobbers / stack_max / stack_net / callback / noreturn
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						addr.near @a2, api_kw_callback
						invoke _starts_kw
						if r0 ~= 0 then
							a0 = mem64[stack + frame.active_it]
							t0 = mem64[a0 + ApiItem.flags]
							t0 |= AF_CALLBACK
							mem64[a0 + ApiItem.flags] = t0
							continue
						end
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						addr.near @a2, api_kw_noreturn
						invoke _starts_kw
						if r0 ~= 0 then
							a0 = mem64[stack + frame.active_it]
							t0 = mem64[a0 + ApiItem.flags]
							t0 |= AF_NORETURN
							mem64[a0 + ApiItem.flags] = t0
							continue
						end
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						addr.near @a2, api_kw_inputs
						invoke _starts_kw
						if r0 ~= 0 then
							a0 := r0
							a1 = mem64[stack + frame.p_end]
							invoke _dup_slice
							t0 = mem64[stack + frame.active_it]
							mem64[t0 + ApiItem.in_str] = r0
							continue
						end
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						addr.near @a2, api_kw_outputs
						invoke _starts_kw
						if r0 ~= 0 then
							a0 := r0
							a1 = mem64[stack + frame.p_end]
							invoke _dup_slice
							t0 = mem64[stack + frame.active_it]
							mem64[t0 + ApiItem.out_str] = r0
							continue
						end
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						addr.near @a2, api_kw_clobbers
						invoke _starts_kw
						if r0 ~= 0 then
							a0 := r0
							a1 = mem64[stack + frame.p_end]
							invoke _dup_slice
							t0 = mem64[stack + frame.active_it]
							mem64[t0 + ApiItem.clob_str] = r0
							continue
						end
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						addr.near @a2, api_kw_smax
						invoke _starts_kw
						if r0 ~= 0 then
							a0 := r0
							a1 = mem64[stack + frame.p_end]
							invoke _dup_slice
							t0 = mem64[stack + frame.active_it]
							mem64[t0 + ApiItem.smax_str] = r0
							continue
						end
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						addr.near @a2, api_kw_snet
						invoke _starts_kw
						if r0 ~= 0 then
							a0 := r0
							a1 = mem64[stack + frame.p_end]
							invoke _dup_slice
							t0 = mem64[stack + frame.active_it]
							mem64[t0 + ApiItem.snet_str] = r0
							continue
						end
						continue
					end

					// Inside struct (mode==2) or enum (mode==3): append field/variant to extra
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					a2 := r0
					a0 = mem64[stack + frame.active_it]
					a0 = mem64[a0 + ApiItem.extra]
					addr.near @a1, api_s_comma_sp
					invoke _join_cstr
					t0 = mem64[stack + frame.active_it]
					mem64[t0 + ApiItem.extra] = r0
					continue
				end

				// Top-level declarations (mode == 0)
				// 1. module_version
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_modver
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[lst + ApiList.ver] = r0
					t0 = 0
					mem64[stack + frame.pend_hydro] = t0
					continue
				end

				t0 = mem64[stack + frame.hydro_mode]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					a2 = lst
					invoke _hydro_decl
					mem64[stack + frame.active_it] = r0
					t0 = 1
					mem64[stack + frame.body_depth] = t0
					if r0 == 0 then
						if r1 == ApiKind.FUNCTION then
							mode = 4
						elseif r1 == ApiKind.SHADER then
							mode = 4
						end
						continue
					end
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.lstart]
					t1 = mem64[stack + frame.src_base]
					t0 -= t1
					mem64[r0 + ApiItem.start_off] = t0
					t0 = cur
					t0 -= t1
					mem64[r0 + ApiItem.end_off] = t0
					if r1 == ApiKind.STRUCT then
						mode = 2
						continue
					elseif r1 == ApiKind.UNION then
						mode = 2
						continue
					elseif r1 == ApiKind.ENUM then
						mode = 3
						continue
					end
					t0 = mem64[stack + frame.p_raw]
					mem64[stack + frame.signature] = t0
					if r1 == ApiKind.SHADER then
						mode = 4
					elseif r1 == ApiKind.FUNCTION then
						t0 = 0
						mem64[stack + frame.parens] = t0
						.hy_signature:
						a0 = mem64[stack + frame.p_raw]
						a1 = mem64[stack + frame.p_end]
						t0 = mem64[stack + frame.parens]
						while a0 <u a1 do
							t1:32 = mem8[a0]
							if t1:32 == '(' then
								t0 += 1
							elseif t1:32 == ')' then
								t0 -= 1
							end
							a0 += 1
						end
						if t0 ~= 0 then
							mem64[stack + frame.parens] = t0
							mode = 5
							continue
						end
						mode = 6
					end
					a0 = mem64[stack + frame.signature]
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					t0 = mem64[stack + frame.active_it]
					mem64[t0 + ApiItem.extra] = r0
					t1 = AF_HYDRO_SIGNATURE
					mem64[t0 + ApiItem.flags] = t1
					continue
				end

				// 2. contract <name>
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_contract
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.CONTRACT
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					t0 = mem64[stack + frame.pend_hydro]
					mem64[r0 + ApiItem.extra] = t0
					if t0 ~= 0 then
						t1 = mem64[stack + frame.pend_hoff]
					else
						t1 = mem64[stack + frame.lstart]
						a2 = mem64[stack + frame.src_base]
						t1 -= a2
					end
					mem64[r0 + ApiItem.start_off] = t1
					t1 = cur
					a2 = mem64[stack + frame.src_base]
					t1 -= a2
					mem64[r0 + ApiItem.end_off] = t1
					t0 = 0
					mem64[stack + frame.pend_hydro] = t0
					mem64[stack + frame.active_it] = r0
					mode = 1
					continue
				end

				// Generated contracts can be wrapped in target conditionals.
				t0 = mem64[stack + frame.pend_hydro]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_conditionals
					invoke _hydro_keyword
					if r0 ~= 0 then
						continue
					end
					t0 = 0
					mem64[stack + frame.pend_hydro] = t0
				end

				// 3. region <header>
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_region
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.REGION
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					continue
				end

				// 4. struct <header>
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_struct
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.STRUCT
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					t0 = mem64[stack + frame.lstart]
					t1 = mem64[stack + frame.src_base]
					t0 -= t1
					mem64[r0 + ApiItem.start_off] = t0
					t0 = cur
					t0 -= t1
					mem64[r0 + ApiItem.end_off] = t0
					mem64[stack + frame.active_it] = r0
					mode = 2
					continue
				end

				// 5. enum <name>
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_enum
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.ENUM
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					t0 = mem64[stack + frame.lstart]
					t1 = mem64[stack + frame.src_base]
					t0 -= t1
					mem64[r0 + ApiItem.start_off] = t0
					t0 = cur
					t0 -= t1
					mem64[r0 + ApiItem.end_off] = t0
					mem64[stack + frame.active_it] = r0
					mode = 3
					continue
				end

				// 6. export <sym>
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_export
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.EXPORT
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					continue
				end

				// 7. alias <name> = <target>
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_alias
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.ALIAS
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					continue
				end

				// Top-level `import ...`
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_import
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.IMPORT
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					continue
				end

				// Top-level `pin ...`
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_pin
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.PIN
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					continue
				end

				// Top-level `bitfield ...`
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_bitfield
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.BITFIELD
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					t0 = mem64[stack + frame.lstart]
					t1 = mem64[stack + frame.src_base]
					t0 -= t1
					mem64[r0 + ApiItem.start_off] = t0
					t0 = cur
					t0 -= t1
					mem64[r0 + ApiItem.end_off] = t0
					mem64[stack + frame.active_it] = r0
					mode = 2
					continue
				end

				// Top-level `shader ...`
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				addr.near @a2, api_kw_shader
				invoke _starts_kw
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[stack + frame.p_end]
					invoke _dup_slice
					mem64[stack + frame.p_raw] = r0
					a0 = lst
					invoke _push_item
					t0 = ApiKind.SHADER
					mem64[r0 + ApiItem.kind] = t0
					mem64[r0 + ApiItem.line] = lno
					t0 = mem64[stack + frame.p_raw]
					mem64[r0 + ApiItem.name] = t0
					t0 = mem64[stack + frame.lstart]
					t1 = mem64[stack + frame.src_base]
					t0 -= t1
					mem64[r0 + ApiItem.start_off] = t0
					t0 = cur
					t0 -= t1
					mem64[r0 + ApiItem.end_off] = t0
					continue
				end

				// Track active routine body block depth (`do`/`frame`/`if`/`while`/`match`/`if_arch`/`if_abi`/`if_gpu` ... `end`)
				a0 = mem64[stack + frame.body_it]
				if a0 ~= 0 then
					// Check block-open keywords on trimmed line
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					t0 = a1
					t0 -= a0
					// Exact `do` or `do portable`
					if t0 == 2 then
						t1:32 = mem8[a0]
						if t1:32 == 'd' then
							t1:32 = mem8[a0 + 1]
							if t1:32 == 'o' then
								t0 = mem64[stack + frame.body_depth]
								t0 += 1
								mem64[stack + frame.body_depth] = t0
								t1 = 1
								mem64[stack + frame.body_saw_do] = t1
								continue
							end
						end
					elseif t0 == 3 then
						t1:32 = mem8[a0]
						if t1:32 == 'e' then
							t1:32 = mem8[a0 + 1]
							if t1:32 == 'n' then
								t1:32 = mem8[a0 + 2]
								if t1:32 == 'd' then
									t0 = mem64[stack + frame.body_depth]
									if t0 >u 0 then
										t0 -= 1
										mem64[stack + frame.body_depth] = t0
										if t0 == 0 then
											t1 = mem64[stack + frame.body_saw_do]
											if t1 ~= 0 then
												a0 = mem64[stack + frame.body_it]
												t0 = cur
												t1 = mem64[stack + frame.src_base]
												t0 -= t1
												mem64[a0 + ApiItem.body_end] = t0
												t0 = 0
												mem64[stack + frame.body_it] = t0
												mem64[stack + frame.body_saw_do] = t0
											end
										end
									end
									continue
								end
							end
						end
					end
					// Nested block openers inside body: frame / if / if_arch / if_abi / if_gpu / while / match
					addr.near @a2, api_kw_if
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.body_depth]
						t0 += 1
						mem64[stack + frame.body_depth] = t0
						continue
					end
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_kw_while
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.body_depth]
						t0 += 1
						mem64[stack + frame.body_depth] = t0
						continue
					end
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_kw_frame
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.body_depth]
						t0 += 1
						mem64[stack + frame.body_depth] = t0
						continue
					end
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_kw_match
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.body_depth]
						t0 += 1
						mem64[stack + frame.body_depth] = t0
						continue
					end
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_kw_ifarch
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.body_depth]
						t0 += 1
						mem64[stack + frame.body_depth] = t0
						continue
					end
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_kw_ifabi
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.body_depth]
						t0 += 1
						mem64[stack + frame.body_depth] = t0
						continue
					end
					a0 = mem64[stack + frame.p_raw]
					a1 = mem64[stack + frame.p_end]
					addr.near @a2, api_kw_ifgpu
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = mem64[stack + frame.body_depth]
						t0 += 1
						mem64[stack + frame.body_depth] = t0
						continue
					end
				end

				// Top-level label `<name>:` (not `.local:`): attach body span to matching CONTRACT item
				a0 = mem64[stack + frame.p_raw]
				a1 = mem64[stack + frame.p_end]
				t0 = a1
				t0 -= a0
				if t0 >=u 2 then
					t1:32 = mem8[a1 - 1]
					if t1:32 == ':' then
						t1:32 = mem8[a0]
						if t1:32 ~= '.' then
							// Verify all chars in [a0 .. a1-1) are ident chars (no spaces)
							a2 = a0
							a1 -= 1
							while a2 <u a1 do
								t1:32 = mem8[a2]
								if t1:32 == ' ' then
									break
								end
								if t1:32 == 9 then
									break
								end
								if t1:32 == ':' then
									break
								end
								a2 += 1
							end
							if a2 == a1 then
								// Close any previous raw routine body at this label's start
								t0 = mem64[stack + frame.body_it]
								if t0 ~= 0 then
									t1 = mem64[stack + frame.lstart]
									a2 = mem64[stack + frame.src_base]
									t1 -= a2
									mem64[t0 + ApiItem.body_end] = t1
									t0 = 0
									mem64[stack + frame.body_it] = t0
									mem64[stack + frame.body_depth] = t0
									mem64[stack + frame.body_saw_do] = t0
								end
								// Match against existing CONTRACT items in lst
								a2 = 0
								t1 = mem64[lst + ApiList.len]
								while a2 <u t1 do
									a3 = a2
									a3 <<= 7
									a4 = mem64[lst + ApiList.items]
									a3 += a4
									a4 = mem64[a3 + ApiItem.kind]
									if a4 == ApiKind.CONTRACT then
										a4 = mem64[a3 + ApiItem.body_line]
										if a4 == 0 then
											// Compare ApiItem.name against [p_raw .. a1)
											a5 = mem64[a3 + ApiItem.name]
											t0 = mem64[stack + frame.p_raw]
											while t0 <u a1 do
												a4:32 = mem8[t0]
												a0:32 = mem8[a5]
												if a4:32 ~= a0:32 then
													break
												end
												t0 += 1
												a5 += 1
											end
											if t0 == a1 then
												a0:32 = mem8[a5]
												if a0:32 == 0 then
													mem64[a3 + ApiItem.body_line] = lno
													t0 = mem64[stack + frame.lstart]
													a4 = mem64[stack + frame.src_base]
													t0 -= a4
													mem64[a3 + ApiItem.body_start] = t0
													t0 = cur
													t0 -= a4
													mem64[a3 + ApiItem.body_end] = t0
													mem64[stack + frame.body_it] = a3
													t0 = 0
													mem64[stack + frame.body_depth] = t0
													mem64[stack + frame.body_saw_do] = t0
													break
												end
											end
										end
									end
									a2 += 1
								end
							end
						end
					end
				end
			end
			// Close any trailing raw routine body at EOF
			a0 = mem64[stack + frame.body_it]
			if a0 ~= 0 then
				t0 = endp
				t1 = mem64[stack + frame.src_base]
				t0 -= t1
				mem64[a0 + ApiItem.body_end] = t0
			end
		end
		ret
	end

align 4
// _emit_api_text(arg0=file_cstr, arg1=ApiList*, arg2=filter_or_0)
_emit_api_text:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lst @ abi.s0, flt @ abi.s1, idx @ abi.s2, cnt @ abi.s3, it @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file_p: u64), align 16
			mem64[stack + frame.file_p] = a0
			lst = a1
			flt = a2
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			// Header: # <file> [(vM, m, p)]\n
			addr.near @a0, api_t_hdr
			invoke sys.out_cstr
			a0 = mem64[stack + frame.file_p]
			invoke sys.out_cstr
			t0 = mem64[lst + ApiList.ver]
			if t0 ~= 0 then
				addr.near @a0, api_t_ver_pre
				invoke sys.out_cstr
				a0 = mem64[lst + ApiList.ver]
				invoke sys.out_cstr
				a0 = ')'
				invoke sys.out_push_byte
			end
			a0 = 10
			invoke sys.out_push_byte

			cnt = mem64[lst + ApiList.len]
			idx = 0
			while idx <u cnt do
				it = idx
				it <<= 7
				t0 = mem64[lst + ApiList.items]
				it += t0

				a0 = it
				a1 = flt
				invoke _item_matches_filter
				if r0 == 0 then
					idx += 1
					continue
				end

				t0 = mem64[it + ApiItem.flags]
				t0 &= AF_HYDRO_SIGNATURE
				if t0 ~= 0 then
					a0 = mem64[it + ApiItem.extra]
					.api_signature:
					invoke sys.out_cstr
					addr.near @a0, api_t_line
					invoke sys.out_cstr
					a0 = mem64[it + ApiItem.line]
					invoke sys.out_dec
					addr.near @a0, api_t_rp_nl
					invoke sys.out_cstr
					idx += 1
					continue
				end
				t0 = mem64[it + ApiItem.kind]
				match t0
					when ApiKind.REGION then
						addr.near @a0, api_t_region
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.EXPORT then
						addr.near @a0, api_t_export
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.ALIAS then
						addr.near @a0, api_t_alias
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.IMPORT then
						addr.near @a0, api_t_import
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.PIN then
						addr.near @a0, api_t_pin
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.BITFIELD then
						addr.near @a0, api_t_bitfield
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.extra]
						if a0 ~= 0 then
							addr.near @a0, api_t_lbr
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.extra]
							invoke sys.out_cstr
							a0 = '}'
							invoke sys.out_push_byte
						end
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.SHADER then
						addr.near @a0, api_t_shader
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.UNION then
						addr.near @a0, api_t_union
						goto .api_fields
					when ApiKind.STRUCT then
						addr.near @a0, api_t_struct
						.api_fields:
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.extra]
						if a0 ~= 0 then
							addr.near @a0, api_t_lbr
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.extra]
							invoke sys.out_cstr
							a0 = '}'
							invoke sys.out_push_byte
						end
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.ENUM then
						addr.near @a0, api_t_enum
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.extra]
						if a0 ~= 0 then
							addr.near @a0, api_t_lbr
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.extra]
							invoke sys.out_cstr
							a0 = '}'
							invoke sys.out_push_byte
						end
						a0 = 10
						invoke sys.out_push_byte
					when ApiKind.FUNCTION then
						addr.near @a0, api_t_function
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						goto .api_signature
					else
						// ApiKind.CONTRACT
						addr.near @a0, api_t_contract
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.name]
						invoke sys.out_cstr
						addr.near @a0, api_t_line
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.line]
						invoke sys.out_dec
						a0 = ')'
						invoke sys.out_push_byte
						t1 = mem64[it + ApiItem.flags]
						t0 = t1
						t0 &= AF_CALLBACK
						if t0 ~= 0 then
							addr.near @a0, api_t_cb
							invoke sys.out_cstr
						end
						t0 = t1
						t0 &= AF_NORETURN
						if t0 ~= 0 then
							addr.near @a0, api_t_nr
							invoke sys.out_cstr
						end
						a0 = mem64[it + ApiItem.extra]
						if a0 ~= 0 then
							addr.near @a0, api_t_hydro
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.extra]
							invoke sys.out_cstr
							a0 = ']'
							invoke sys.out_push_byte
						end
						a0 = 10
						invoke sys.out_push_byte
						// Compact attribute line
						a0 = mem64[it + ApiItem.in_str]
						if a0 ~= 0 then
							addr.near @a0, api_t_in
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.in_str]
							invoke sys.out_cstr
						end
						a0 = mem64[it + ApiItem.out_str]
						if a0 ~= 0 then
							addr.near @a0, api_t_out
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.out_str]
							invoke sys.out_cstr
						end
						a0 = mem64[it + ApiItem.clob_str]
						if a0 ~= 0 then
							addr.near @a0, api_t_clob
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.clob_str]
							invoke sys.out_cstr
						end
						a0 = mem64[it + ApiItem.smax_str]
						if a0 ~= 0 then
							addr.near @a0, api_t_smax
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.smax_str]
							invoke sys.out_cstr
						end
						a0 = mem64[it + ApiItem.snet_str]
						if a0 ~= 0 then
							addr.near @a0, api_t_snet
							invoke sys.out_cstr
							a0 = mem64[it + ApiItem.snet_str]
							invoke sys.out_cstr
						end
						a0 = 10
						invoke sys.out_push_byte
				end
				idx += 1
			end
		end
		ret
	end

align 4
// _emit_api_json(arg0=file_cstr, arg1=ApiList*, arg2=filter_or_0)
_emit_api_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lst @ abi.s0, flt @ abi.s1, idx @ abi.s2, cnt @ abi.s3, it @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file_p: u64, emitted: u64), align 16
			mem64[stack + frame.file_p] = a0
			lst = a1
			flt = a2
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[stack + frame.emitted] = t0

			addr.near @a0, api_j_open
			invoke sys.out_cstr
			a0 = mem64[stack + frame.file_p]
			invoke sys.out_json_cstr
			a0 = mem64[lst + ApiList.ver]
			if a0 ~= 0 then
				addr.near @a0, api_j_ver
				invoke sys.out_cstr
				a0 = mem64[lst + ApiList.ver]
				invoke sys.out_json_cstr
			end
			addr.near @a0, api_j_items
			invoke sys.out_cstr

			cnt = mem64[lst + ApiList.len]
			idx = 0
			while idx <u cnt do
				it = idx
				it <<= 7
				t0 = mem64[lst + ApiList.items]
				it += t0

				a0 = it
				a1 = flt
				invoke _item_matches_filter
				if r0 == 0 then
					idx += 1
					continue
				end

				t0 = mem64[stack + frame.emitted]
				if t0 ~= 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				t0 += 1
				mem64[stack + frame.emitted] = t0

				addr.near @a0, api_j_kind
				invoke sys.out_cstr
				t0 = mem64[it + ApiItem.kind]
				match t0
					when ApiKind.REGION then
						addr.near @a0, api_j_k_reg
					when ApiKind.EXPORT then
						addr.near @a0, api_j_k_exp
					when ApiKind.ALIAS then
						addr.near @a0, api_j_k_als
					when ApiKind.STRUCT then
						addr.near @a0, api_j_k_str
					when ApiKind.ENUM then
						addr.near @a0, api_j_k_enm
					when ApiKind.IMPORT then
						addr.near @a0, api_j_k_imp
					when ApiKind.PIN then
						addr.near @a0, api_j_k_pin
					when ApiKind.BITFIELD then
						addr.near @a0, api_j_k_bf
					when ApiKind.SHADER then
						addr.near @a0, api_j_k_shd
					when ApiKind.FUNCTION then
						addr.near @a0, api_j_k_function
					when ApiKind.UNION then
						addr.near @a0, api_j_k_union
					when ApiKind.TYPE then
						addr.near @a0, api_j_k_type
					when ApiKind.CONST then
						addr.near @a0, api_j_k_const
					else
						addr.near @a0, api_j_k_ct
				end
				invoke sys.out_cstr
				addr.near @a0, api_j_name
				invoke sys.out_cstr
				a0 = mem64[it + ApiItem.name]
				invoke sys.out_json_cstr
				addr.near @a0, api_j_line
				invoke sys.out_cstr
				a0 = mem64[it + ApiItem.line]
				invoke sys.out_dec
				t0 = mem64[it + ApiItem.end_off]
				if t0 ~= 0 then
					addr.near @a0, api_j_soff
					invoke sys.out_cstr
					a0 = mem64[it + ApiItem.start_off]
					invoke sys.out_dec
					addr.near @a0, api_j_eoff
					invoke sys.out_cstr
					a0 = mem64[it + ApiItem.end_off]
					invoke sys.out_dec
				end
				t0 = mem64[it + ApiItem.body_line]
				if t0 ~= 0 then
					addr.near @a0, api_j_bline
					invoke sys.out_cstr
					a0 = mem64[it + ApiItem.body_line]
					invoke sys.out_dec
					addr.near @a0, api_j_bsoff
					invoke sys.out_cstr
					a0 = mem64[it + ApiItem.body_start]
					invoke sys.out_dec
					addr.near @a0, api_j_beoff
					invoke sys.out_cstr
					a0 = mem64[it + ApiItem.body_end]
					invoke sys.out_dec
				end

				t0 = mem64[it + ApiItem.kind]
				t1 = mem64[it + ApiItem.flags]
				t1 &= AF_HYDRO_SIGNATURE
				if t0 == ApiKind.CONTRACT then
					t1 = 1
				end
				if t1 ~= 0 then
					a0 = mem64[it + ApiItem.extra]
					if a0 ~= 0 then
						addr.near @a0, api_j_hydro
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.extra]
						invoke sys.out_json_cstr
					end
					t1 = mem64[it + ApiItem.flags]
					t0 = t1
					t0 &= AF_CALLBACK
					if t0 ~= 0 then
						addr.near @a0, api_j_cb
						invoke sys.out_cstr
					end
					t0 = t1
					t0 &= AF_NORETURN
					if t0 ~= 0 then
						addr.near @a0, api_j_nr
						invoke sys.out_cstr
					end
					a0 = mem64[it + ApiItem.in_str]
					if a0 ~= 0 then
						addr.near @a0, api_j_in
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.in_str]
						invoke sys.out_json_cstr
					end
					a0 = mem64[it + ApiItem.out_str]
					if a0 ~= 0 then
						addr.near @a0, api_j_out
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.out_str]
						invoke sys.out_json_cstr
					end
					a0 = mem64[it + ApiItem.clob_str]
					if a0 ~= 0 then
						addr.near @a0, api_j_clob
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.clob_str]
						invoke sys.out_json_cstr
					end
					a0 = mem64[it + ApiItem.smax_str]
					if a0 ~= 0 then
						addr.near @a0, api_j_smax
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.smax_str]
						invoke sys.out_json_cstr
					end
					a0 = mem64[it + ApiItem.snet_str]
					if a0 ~= 0 then
						addr.near @a0, api_j_snet
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.snet_str]
						invoke sys.out_json_cstr
					end
				elseif t0 == ApiKind.UNION then
					goto .api_json_fields
				elseif t0 == ApiKind.STRUCT then
					.api_json_fields:
					a0 = mem64[it + ApiItem.extra]
					if a0 ~= 0 then
						addr.near @a0, api_j_fields
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.extra]
						invoke sys.out_json_cstr
					end
				elseif t0 == ApiKind.BITFIELD then
					a0 = mem64[it + ApiItem.extra]
					if a0 ~= 0 then
						addr.near @a0, api_j_fields
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.extra]
						invoke sys.out_json_cstr
					end
				elseif t0 == ApiKind.ENUM then
					a0 = mem64[it + ApiItem.extra]
					if a0 ~= 0 then
						addr.near @a0, api_j_vals
						invoke sys.out_cstr
						a0 = mem64[it + ApiItem.extra]
						invoke sys.out_json_cstr
					end
				end
				a0 = '}'
				invoke sys.out_push_byte
				idx += 1
			end
			addr.near @a0, api_j_close
			invoke sys.out_cstr
		end
		ret
	end

align 4
// _run_std_list(arg0=is_json, arg1=filter_cstr_or_0) -> ret0=exit_code
_run_std_list:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let is_j @ abi.s0, flt @ abi.s1, cur @ abi.s2, endp @ abi.s3, cur_path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(emitted: u64, lstart: u64, lend: u64), align 16
			is_j = a0
			flt = a1
			t0 = 0
			mem64[stack + frame.emitted] = t0
			cur_path = 0

			a0 = mem64[state + sapphire.ST_STD_DIR]
			if a0 == 0 then
				a0 = 2
				addr.near @a1, api_err_nostd
				invoke sys.write_cstr
				r0 = 1
				goto .rsl_ret
			end
			addr.near @a1, api_s_slash
			addr.near @a2, api_s_man_toml
			invoke _join_cstr
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, api_err_noman
				invoke sys.write_cstr
				r0 = 1
				goto .rsl_ret
			end
			cur = r0
			endp = r0
			endp += r1

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			if is_j ~= 0 then
				addr.near @a0, api_j_mods_open
				invoke sys.out_cstr
			end

			while cur <u endp do
				mem64[stack + frame.lstart] = cur
				t0 = cur
				while t0 <u endp do
					t1:32 = mem8[t0]
					if t1:32 == 10 then
						break
					end
					t0 += 1
				end
				mem64[stack + frame.lend] = t0
				if t0 <u endp then
					cur = t0
					cur += 1
				else
					cur = endp
				end

				a0 = mem64[stack + frame.lstart]
				a1 = mem64[stack + frame.lend]
				invoke _trim_slice
				mem64[stack + frame.lstart] = r0
				mem64[stack + frame.lend] = r1
				if r0 >=u r1 then
					continue
				end

				// Match `path = "..."`
				a0 = mem64[stack + frame.lstart]
				a1 = mem64[stack + frame.lend]
				addr.near @a2, api_kw_path
				invoke _starts_kw
				if r0 ~= 0 then
					// Find opening '"' and closing '"'
					t0 = r0
					t1 = mem64[stack + frame.lend]
					while t0 <u t1 do
						a2:32 = mem8[t0]
						if a2:32 == '"' then
							t0 += 1
							break
						end
						t0 += 1
					end
					a0 = t0
					while t0 <u t1 do
						a2:32 = mem8[t0]
						if a2:32 == '"' then
							break
						end
						t0 += 1
					end
					a1 = t0
					invoke _dup_slice
					cur_path = r0
					continue
				end

				// Match `version = "..."` paired with cur_path
				if cur_path ~= 0 then
					a0 = mem64[stack + frame.lstart]
					a1 = mem64[stack + frame.lend]
					addr.near @a2, api_kw_version
					invoke _starts_kw
					if r0 ~= 0 then
						t0 = r0
						t1 = mem64[stack + frame.lend]
						while t0 <u t1 do
							a2:32 = mem8[t0]
							if a2:32 == '"' then
								t0 += 1
								break
							end
							t0 += 1
						end
						a0 = t0
						while t0 <u t1 do
							a2:32 = mem8[t0]
							if a2:32 == '"' then
								break
							end
							t0 += 1
						end
						a1 = t0
						invoke _dup_slice
						mem64[stack + frame.lstart] = r0

						a0 = cur_path
						a1 = flt
						invoke _has_substr_ci
						if r0 ~= 0 then
							if is_j ~= 0 then
								t0 = mem64[stack + frame.emitted]
								if t0 ~= 0 then
									a0 = ','
									invoke sys.out_push_byte
								end
								t0 += 1
								mem64[stack + frame.emitted] = t0
								addr.near @a0, api_j_mp
								invoke sys.out_cstr
								a0 = cur_path
								invoke sys.out_json_cstr
								addr.near @a0, api_j_ver
								invoke sys.out_cstr
								a0 = mem64[stack + frame.lstart]
								invoke sys.out_json_cstr
								a0 = '}'
								invoke sys.out_push_byte
							else
								a0 = cur_path
								invoke sys.out_cstr
								addr.near @a0, api_t_lp
								invoke sys.out_cstr
								a0 = mem64[stack + frame.lstart]
								invoke sys.out_cstr
								addr.near @a0, api_t_rp_nl
								invoke sys.out_cstr
							end
						end
						cur_path = 0
					end
				end
			end

			if is_j ~= 0 then
				addr.near @a0, api_j_close
				invoke sys.out_cstr
			end
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			if a2 ~= 0 then
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				invoke sys.write_fd
			end
			r0 = 0
			.rsl_ret:
		end
		ret
	end

align 4
// _run_std_search(arg0=is_json, arg1=query_cstr) -> ret0=exit_code
_run_std_search:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let is_j @ abi.s0, qry @ abi.s1, cur @ abi.s2, endp @ abi.s3, cur_path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(emitted: u64, lstart: u64, lend: u64, idx: u64, cnt: u64, it: u64, mptr: u64, mlen: u64, lst: u8[ApiList.SIZE]), align 16
			is_j = a0
			qry = a1
			t0 = 0
			mem64[stack + frame.emitted] = t0

			a0 = mem64[state + sapphire.ST_STD_DIR]
			if a0 == 0 then
				a0 = 2
				addr.near @a1, api_err_nostd
				invoke sys.write_cstr
				r0 = 1
				goto .rss_ret
			end
			// Fast path: use std/api.kidx when present and its 32-byte Merkle matches std/manifest.kidx
			addr.near @a1, api_s_slash
			addr.near @a2, api_s_man_kidx
			invoke _join_cstr
			a0 := r0
			invoke sys.read_file
			if r0 ~= 0 then
				if r1 >=u 56 then
					mem64[stack + frame.mptr] = r0
					a0 = mem64[state + sapphire.ST_STD_DIR]
					addr.near @a1, api_s_slash
					addr.near @a2, api_s_api_kidx
					invoke _join_cstr
					a0 := r0
					invoke sys.read_file
					if r0 ~= 0 then
						if r1 >=u 44 then
							cur = r0
							endp = r0
							endp += r1
							// Verify "KAPI" magic + version==1 + 32-byte Merkle == manifest.kidx[24..56]
							t0:32 = mem32[cur]
							movi @t1, 0x4950414b
							if t0:32 == t1:32 then
								t0:32 = mem32[cur + 4]
								if t0:32 == 1 then
									a0 = mem64[stack + frame.mptr]
									a0 += 24
									a1 = cur
									a1 += 12
									a2 = 0
									while a2 <u 32 do
										t0 = mem64[a0 + a2]
										t1 = mem64[a1 + a2]
										if t0 ~= t1 then
											break
										end
										a2 += 8
									end
									if a2 == 32 then
										// Verified fresh api.kidx! Scan compact records in-place (<0.5 ms)
										t0 = 0
										mem64[state + sapphire.ST_OUT_LEN] = t0
										if is_j ~= 0 then
											addr.near @a0, api_j_srch_open
											invoke sys.out_cstr
											a0 = qry
											invoke sys.out_json_cstr
											addr.near @a0, api_j_srch_m
											invoke sys.out_cstr
										end
										t0:32 = mem32[cur + 8]
										mem64[stack + frame.cnt] = t0
										t0 = 0
										mem64[stack + frame.idx] = t0
										cur += 44
										.rss_kidx_lp:
										t0 = mem64[stack + frame.idx]
										t1 = mem64[stack + frame.cnt]
										if t0 >=u t1 then
											goto .rss_kidx_done
										end
										a0 = cur
										a0 += 11
										if a0 >u endp then
											goto .rss_kidx_done
										end
										t0:32 = mem8[cur]          // kind
										t1:32 = mem32[cur + 1]     // line
										a2:32 = mem16[cur + 5]     // path_len
										a3:32 = mem16[cur + 7]     // name_len
										a4:32 = mem16[cur + 9]     // extra_len
										cur_path = cur
										cur_path += 11
										a0 = cur_path
										a0 += a2
										a0 += 1                    // name_ptr
										a1 = a0
										a1 += a3
										a1 += 1                    // extra_ptr
										a5 = a1
										a5 += a4
										a5 += 1                    // next_rec
										if a5 >u endp then
											goto .rss_kidx_done
										end
										cur = a5
										mem64[stack + frame.lstart] = t0   // kind
										mem64[stack + frame.lend] = t1     // line
										mem64[stack + frame.mptr] = a0     // name
										if a4 == 0 then
											a1 = 0
										end
										mem64[stack + frame.mlen] = a1     // extra (or 0)
										// Match qry against name or extra
										a1 = qry
										invoke _has_substr_ci
										if r0 == 0 then
											t0 = mem64[stack + frame.mlen]
											if t0 ~= 0 then
												a0 = t0
												a1 = qry
												invoke _has_substr_ci
											end
										end
										if r0 ~= 0 then
											if is_j ~= 0 then
												t0 = mem64[stack + frame.emitted]
												if t0 ~= 0 then
													a0 = ','
													invoke sys.out_push_byte
												end
												t0 += 1
												mem64[stack + frame.emitted] = t0
												addr.near @a0, api_j_mp
												invoke sys.out_cstr
												a0 = cur_path
												invoke sys.out_json_cstr
												addr.near @a0, api_j_kind_c
												invoke sys.out_cstr
												t0 = mem64[stack + frame.lstart]
												match t0
													when ApiKind.REGION then
														addr.near @a0, api_j_k_reg
													when ApiKind.EXPORT then
														addr.near @a0, api_j_k_exp
													when ApiKind.ALIAS then
														addr.near @a0, api_j_k_als
													when ApiKind.STRUCT then
														addr.near @a0, api_j_k_str
													when ApiKind.ENUM then
														addr.near @a0, api_j_k_enm
													when ApiKind.IMPORT then
														addr.near @a0, api_j_k_imp
													when ApiKind.PIN then
														addr.near @a0, api_j_k_pin
													when ApiKind.BITFIELD then
														addr.near @a0, api_j_k_bf
													when ApiKind.SHADER then
														addr.near @a0, api_j_k_shd
													else
														addr.near @a0, api_j_k_ct
												end
												invoke sys.out_cstr
												addr.near @a0, api_j_name
												invoke sys.out_cstr
												a0 = mem64[stack + frame.mptr]
												invoke sys.out_json_cstr
												addr.near @a0, api_j_line
												invoke sys.out_cstr
												a0 = mem64[stack + frame.lend]
												invoke sys.out_dec
												t0 = mem64[stack + frame.lstart]
												if t0 == ApiKind.CONTRACT then
													a0 = mem64[stack + frame.mlen]
													if a0 ~= 0 then
														addr.near @a0, api_j_hydro
														invoke sys.out_cstr
														a0 = mem64[stack + frame.mlen]
														invoke sys.out_json_cstr
													end
												end
												a0 = '}'
												invoke sys.out_push_byte
											else
												a0 = cur_path
												invoke sys.out_cstr
												a0 = ':'
												invoke sys.out_push_byte
												a0 = mem64[stack + frame.lend]
												invoke sys.out_dec
												a0 = ' '
												invoke sys.out_push_byte
												t0 = mem64[stack + frame.lstart]
												match t0
													when ApiKind.REGION then
														addr.near @a0, api_t_region
													when ApiKind.EXPORT then
														addr.near @a0, api_t_export
													when ApiKind.ALIAS then
														addr.near @a0, api_t_alias
													when ApiKind.STRUCT then
														addr.near @a0, api_t_struct
													when ApiKind.ENUM then
														addr.near @a0, api_t_enum
													when ApiKind.IMPORT then
														addr.near @a0, api_t_import
													when ApiKind.PIN then
														addr.near @a0, api_t_pin
													when ApiKind.BITFIELD then
														addr.near @a0, api_t_bitfield
													when ApiKind.SHADER then
														addr.near @a0, api_t_shader
													else
														addr.near @a0, api_t_contract
												end
												invoke sys.out_cstr
												a0 = mem64[stack + frame.mptr]
												invoke sys.out_cstr
												t0 = mem64[stack + frame.lstart]
												if t0 == ApiKind.CONTRACT then
													a0 = mem64[stack + frame.mlen]
													if a0 ~= 0 then
														addr.near @a0, api_t_hydro
														invoke sys.out_cstr
														a0 = mem64[stack + frame.mlen]
														invoke sys.out_cstr
														a0 = ']'
														invoke sys.out_push_byte
													end
												end
												a0 = 10
												invoke sys.out_push_byte
											end
										end
										t0 = mem64[stack + frame.idx]
										t0 += 1
										mem64[stack + frame.idx] = t0
										goto .rss_kidx_lp
										.rss_kidx_done:
										if is_j ~= 0 then
											addr.near @a0, api_j_close
											invoke sys.out_cstr
										end
										a2 = mem64[state + sapphire.ST_OUT_LEN]
										if a2 ~= 0 then
											a0 = 1
											a1 = mem64[state + sapphire.ST_OUT_BUF]
											invoke sys.write_fd
										end
										r0 = 0
										goto .rss_ret
									end
								end
							end
						end
					end
				end
			end

			a0 = mem64[state + sapphire.ST_STD_DIR]
			addr.near @a1, api_s_slash
			addr.near @a2, api_s_man_toml
			invoke _join_cstr
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, api_err_noman
				invoke sys.write_cstr
				r0 = 1
				goto .rss_ret
			end
			cur = r0
			endp = r0
			endp += r1

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			if is_j ~= 0 then
				addr.near @a0, api_j_srch_open
				invoke sys.out_cstr
				a0 = qry
				invoke sys.out_json_cstr
				addr.near @a0, api_j_srch_m
				invoke sys.out_cstr
			end

			while cur <u endp do
				mem64[stack + frame.lstart] = cur
				t0 = cur
				while t0 <u endp do
					t1:32 = mem8[t0]
					if t1:32 == 10 then
						break
					end
					t0 += 1
				end
				mem64[stack + frame.lend] = t0
				if t0 <u endp then
					cur = t0
					cur += 1
				else
					cur = endp
				end

				a0 = mem64[stack + frame.lstart]
				a1 = mem64[stack + frame.lend]
				invoke _trim_slice
				mem64[stack + frame.lstart] = r0
				mem64[stack + frame.lend] = r1
				if r0 >=u r1 then
					continue
				end

				a0 = mem64[stack + frame.lstart]
				a1 = mem64[stack + frame.lend]
				addr.near @a2, api_kw_path
				invoke _starts_kw
				if r0 == 0 then
					continue
				end

				t0 = r0
				t1 = mem64[stack + frame.lend]
				while t0 <u t1 do
					a2:32 = mem8[t0]
					if a2:32 == '"' then
						t0 += 1
						break
					end
					t0 += 1
				end
				a0 = t0
				while t0 <u t1 do
					a2:32 = mem8[t0]
					if a2:32 == '"' then
						break
					end
					t0 += 1
				end
				a1 = t0
				invoke _dup_slice
				cur_path = r0

				a0 = cur_path
				invoke _resolve_api_path
				a0 := r0
				invoke sys.read_file
				if r0 == 0 then
					continue
				end
				mem64[stack + frame.mptr] = r0
				mem64[stack + frame.mlen] = r1

				// Scan module into stack ApiList
				addr_stack @a2, frame.lst
				t0 = 0
				mem64[a2 + ApiList.items] = t0
				mem64[a2 + ApiList.len] = t0
				mem64[a2 + ApiList.cap] = t0
				mem64[a2 + ApiList.ver] = t0
				a0 = mem64[stack + frame.mptr]
				a1 = mem64[stack + frame.mlen]
				invoke _scan_source

				addr_stack @t0, frame.lst
				t1 = mem64[t0 + ApiList.len]
				mem64[stack + frame.cnt] = t1
				t1 = 0
				mem64[stack + frame.idx] = t1

				.rss_it_lp:
				t0 = mem64[stack + frame.idx]
				t1 = mem64[stack + frame.cnt]
				if t0 >=u t1 then
					goto .rss_mod_done
				end
				a0 = t0
				a0 <<= 7
				addr_stack @t1, frame.lst
				t1 = mem64[t1 + ApiList.items]
				a0 += t1
				mem64[stack + frame.it] = a0

				a1 = qry
				invoke _item_matches_filter
				if r0 == 0 then
					t0 = mem64[stack + frame.idx]
					t0 += 1
					mem64[stack + frame.idx] = t0
					goto .rss_it_lp
				end

				if is_j ~= 0 then
					t0 = mem64[stack + frame.emitted]
					if t0 ~= 0 then
						a0 = ','
						invoke sys.out_push_byte
					end
					t0 += 1
					mem64[stack + frame.emitted] = t0

					addr.near @a0, api_j_mp
					invoke sys.out_cstr
					a0 = cur_path
					invoke sys.out_json_cstr
					addr.near @a0, api_j_kind_c
					invoke sys.out_cstr
					a1 = mem64[stack + frame.it]
					t0 = mem64[a1 + ApiItem.kind]
					match t0
						when ApiKind.REGION then
							addr.near @a0, api_j_k_reg
						when ApiKind.EXPORT then
							addr.near @a0, api_j_k_exp
						when ApiKind.ALIAS then
							addr.near @a0, api_j_k_als
						when ApiKind.STRUCT then
							addr.near @a0, api_j_k_str
						when ApiKind.ENUM then
							addr.near @a0, api_j_k_enm
						when ApiKind.IMPORT then
							addr.near @a0, api_j_k_imp
						when ApiKind.PIN then
							addr.near @a0, api_j_k_pin
						when ApiKind.BITFIELD then
							addr.near @a0, api_j_k_bf
						when ApiKind.SHADER then
							addr.near @a0, api_j_k_shd
						else
							addr.near @a0, api_j_k_ct
					end
					invoke sys.out_cstr
					addr.near @a0, api_j_name
					invoke sys.out_cstr
					a1 = mem64[stack + frame.it]
					a0 = mem64[a1 + ApiItem.name]
					invoke sys.out_json_cstr
					addr.near @a0, api_j_line
					invoke sys.out_cstr
					a1 = mem64[stack + frame.it]
					a0 = mem64[a1 + ApiItem.line]
					invoke sys.out_dec
					a1 = mem64[stack + frame.it]
					t0 = mem64[a1 + ApiItem.kind]
					if t0 == ApiKind.CONTRACT then
						a0 = mem64[a1 + ApiItem.extra]
						if a0 ~= 0 then
							addr.near @a0, api_j_hydro
							invoke sys.out_cstr
							a1 = mem64[stack + frame.it]
							a0 = mem64[a1 + ApiItem.extra]
							invoke sys.out_json_cstr
						end
					end
					a0 = '}'
					invoke sys.out_push_byte
				else
					// Text: <path>:<line> <kind> <name> [hydro: ...]
					a0 = cur_path
					invoke sys.out_cstr
					a0 = ':'
					invoke sys.out_push_byte
					a1 = mem64[stack + frame.it]
					a0 = mem64[a1 + ApiItem.line]
					invoke sys.out_dec
					a0 = ' '
					invoke sys.out_push_byte
					a1 = mem64[stack + frame.it]
					t0 = mem64[a1 + ApiItem.kind]
					match t0
						when ApiKind.REGION then
							addr.near @a0, api_t_region
						when ApiKind.EXPORT then
							addr.near @a0, api_t_export
						when ApiKind.ALIAS then
							addr.near @a0, api_t_alias
						when ApiKind.STRUCT then
							addr.near @a0, api_t_struct
						when ApiKind.ENUM then
							addr.near @a0, api_t_enum
						when ApiKind.IMPORT then
							addr.near @a0, api_t_import
						when ApiKind.PIN then
							addr.near @a0, api_t_pin
						when ApiKind.BITFIELD then
							addr.near @a0, api_t_bitfield
						when ApiKind.SHADER then
							addr.near @a0, api_t_shader
						else
							addr.near @a0, api_t_contract
					end
					invoke sys.out_cstr
					a1 = mem64[stack + frame.it]
					a0 = mem64[a1 + ApiItem.name]
					invoke sys.out_cstr
					a1 = mem64[stack + frame.it]
					t0 = mem64[a1 + ApiItem.kind]
					if t0 == ApiKind.CONTRACT then
						a0 = mem64[a1 + ApiItem.extra]
						if a0 ~= 0 then
							addr.near @a0, api_t_hydro
							invoke sys.out_cstr
							a1 = mem64[stack + frame.it]
							a0 = mem64[a1 + ApiItem.extra]
							invoke sys.out_cstr
							a0 = ']'
							invoke sys.out_push_byte
						end
					end
					a0 = 10
					invoke sys.out_push_byte
				end

				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rss_it_lp
				.rss_mod_done:
			end

			if is_j ~= 0 then
				addr.near @a0, api_j_close
				invoke sys.out_cstr
			end
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			if a2 ~= 0 then
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				invoke sys.write_fd
			end
			r0 = 0
			.rss_ret:
		end
		ret
	end

align 4
// run_api_cmd(arg0=CliCfg*) -> ret0=exit_code
contract _try_fill_from_mod_iface
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _try_fill_from_mod_iface(arg0=res_path_cstr, arg1=ApiList*) -> ret0=1(filled)/0(not_found)
_try_fill_from_mod_iface:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let rpath @ abi.s0, lst @ abi.s1, mif @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym_p: u64, it: u64), align 16
			rpath = a0
			lst = a1
			cnt = mem64[state + sapphire.ST_MOD_IFACE_LEN]
			if cnt == 0 then
				r0 = 0
				goto .tfm_ret
			end
			mif = 0
			idx = 0
			while idx <u cnt do
				t0 = mem64[state + sapphire.ST_MOD_IFACES]
				t1 = idx
				t1 <<= 6
				t0 += t1
				a0 = mem64[t0 + mod_iface.ModIface.src_path]
				if a0 ~= 0 then
					a1 = rpath
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[state + sapphire.ST_MOD_IFACES]
						t1 = idx
						t1 <<= 6
						t0 += t1
						a0 = mem64[t0 + mod_iface.ModIface.mod_idx]
						invoke mod_iface.find_by_mod
						mif = r0
						break
					end
				end
				idx += 1
			end
			if mif == 0 then
				r0 = 0
				goto .tfm_ret
			end
			cnt = mem64[mif + mod_iface.ModIface.sym_len]
			if cnt == 0 then
				r0 = 0
				goto .tfm_ret
			end
			idx = 0
			while idx <u cnt do
				t0 = idx
				t1 = mod_iface.ModIfaceSym.SIZE
				t0 *= t1
				t1 = mem64[mif + mod_iface.ModIface.syms_ptr]
				t0 += t1
				t1 = mem64[t0 + mod_iface.ModIfaceSym.flags]
				t1 &= mod_iface.MIF_FLG_EXPORT
				if t1 ~= 0 then
					mem64[stack + frame.sym_p] = t0

					a0 = lst
					invoke _push_item
					mem64[stack + frame.it] = r0
					t0 = 0
					t1 = 0
					while t0 <u ApiItem.SIZE do
						mem64[r0 + t0] = t1
						t0 += 8
					end

					t0 = mem64[stack + frame.sym_p]
					t1 = mem64[t0 + mod_iface.ModIfaceSym.kind]
					a2 = ApiKind.FUNCTION
					if t1 == mod_iface.MIF_SYM_CONST then
						a2 = ApiKind.CONST
					elseif t1 == mod_iface.MIF_SYM_TYPE then
						a2 = ApiKind.TYPE
					elseif t1 == mod_iface.MIF_SYM_STRUCT then
						a2 = ApiKind.STRUCT
					elseif t1 == mod_iface.MIF_SYM_ENUM then
						a2 = ApiKind.ENUM
					elseif t1 == mod_iface.MIF_SYM_SHADER then
						a2 = ApiKind.SHADER
					elseif t1 == mod_iface.MIF_SYM_PIN then
						a2 = ApiKind.PIN
					end
					a1 = mem64[stack + frame.it]
					mem64[a1 + ApiItem.kind] = a2
					t1 = mem64[t0 + mod_iface.ModIfaceSym.src_line]
					mem64[a1 + ApiItem.line] = t1
					a0 = mem64[t0 + mod_iface.ModIfaceSym.name_ptr]
					a1 = mem64[t0 + mod_iface.ModIfaceSym.name_len]
					invoke _dup_slice
					a1 = mem64[stack + frame.it]
					mem64[a1 + ApiItem.name] = r0
					t0 = mem64[stack + frame.sym_p]
					t1 = mem64[t0 + mod_iface.ModIfaceSym.sig_ptr]
					if t1 ~= 0 then
						mem64[a1 + ApiItem.extra] = t1
						t0 = AF_HYDRO_SIGNATURE
						mem64[a1 + ApiItem.flags] = t0
					end
				end
				idx += 1
			end
			r0 = 1
			.tfm_ret:
		end
		ret
	end

align 4
run_api_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let cfg @ abi.s0, in_p @ abi.s1, flt @ abi.s2, is_j @ abi.s3, res_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, src_l: u64, lst: u8[ApiList.SIZE]), align 16
			cfg = a0
			in_p = mem64[cfg + cli.CFG_IN]
			flt = mem64[cfg + cli.CFG_KEY]
			is_j = mem64[cfg + cli.CFG_FLAGS]
			is_j &= cli.CFGF_JSON

			invoke toml.discover_and_load
			invoke toml.discover_std

			// --search <SUBSTR> -> full-stdlib symbol/signature search
			a1 = mem64[cfg + cli.CFG_TRUST]
			if a1 ~= 0 then
				a0 = is_j
				invoke _run_std_search
				goto .rac_ret
			end

			// No positional file -> list std/ modules from manifest.toml
			if in_p == 0 then
				a0 = is_j
				a1 = flt
				invoke _run_std_list
				goto .rac_ret
			end

			a0 = in_p
			invoke _resolve_api_path
			res_p = r0

			// Zero ApiList and consult in-memory ModIface first when available
			addr_stack @a2, frame.lst
			t0 = 0
			mem64[a2 + ApiList.items] = t0
			mem64[a2 + ApiList.len] = t0
			mem64[a2 + ApiList.cap] = t0
			mem64[a2 + ApiList.ver] = t0
			a0 = res_p
			a1 := a2
			invoke _try_fill_from_mod_iface
			if r0 ~= 0 then
				goto .rac_emit
			end

			a0 = res_p
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, api_err_read
				invoke sys.write_cstr
				a0 = 2
				a1 = in_p
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, api_s_nl
				invoke sys.write_cstr
				r0 = 1
				goto .rac_ret
			end

			mem64[stack + frame.src_p] = r0
			mem64[stack + frame.src_l] = r1
			a0 = res_p
			invoke hydro_bridge.ends_with_hydro
			a3 := r0
			addr_stack @a2, frame.lst
			a0 = mem64[stack + frame.src_p]
			a1 = mem64[stack + frame.src_l]
			invoke _scan_lines

			.rac_emit:
			a0 = in_p
			addr_stack @a1, frame.lst
			a2 = flt
			if is_j ~= 0 then
				invoke _emit_api_json
			else
				invoke _emit_api_text
			end

			a2 = mem64[state + sapphire.ST_OUT_LEN]
			if a2 ~= 0 then
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				invoke sys.write_fd
			end
			r0 = 0
			.rac_ret:
		end
		ret
	end

align 4
// write_std_api_index(arg0=std_dir_cstr, arg1=merkle32_ptr) -> ret0=0(ok)/1(err)
// Builds compact <std_dir>/api.kidx from <std_dir>/manifest.toml for <0.5ms `sapphire api --search`.
write_std_api_index:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let std_d @ abi.s0, cur @ abi.s1, endp @ abi.s2, cur_path @ abi.s3, total @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(merkle: u64, lstart: u64, lend: u64, idx: u64, cnt: u64, it: u64, plen: u64, nlen: u64, elen: u64, mptr: u64, mlen: u64, lst: u8[ApiList.SIZE]), align 16
			std_d = a0
			mem64[stack + frame.merkle] = a1
			total = 0

			addr.near @a1, api_s_slash
			addr.near @a2, api_s_man_toml
			invoke _join_cstr
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				r0 = 1
				goto .wsi_ret
			end
			cur = r0
			endp = r0
			endp += r1

			// Emit 44-byte header into ST_OUT_BUF (patch rec_count at +8 after scan)
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, api_s_kapi_mag
			a1 = 4
			invoke sys.out_bytes
			a0 = 1
			invoke sys.out_push_u32
			a0 = 0
			invoke sys.out_push_u32
			a0 = mem64[stack + frame.merkle]
			if a0 ~= 0 then
				a1 = 32
				invoke sys.out_bytes
			else
				a0 = 0
				invoke sys.out_push_u64
				a0 = 0
				invoke sys.out_push_u64
				a0 = 0
				invoke sys.out_push_u64
				a0 = 0
				invoke sys.out_push_u64
			end

			while cur <u endp do
				mem64[stack + frame.lstart] = cur
				t0 = cur
				while t0 <u endp do
					t1:32 = mem8[t0]
					if t1:32 == 10 then
						break
					end
					t0 += 1
				end
				mem64[stack + frame.lend] = t0
				if t0 <u endp then
					cur = t0
					cur += 1
				else
					cur = endp
				end

				a0 = mem64[stack + frame.lstart]
				a1 = mem64[stack + frame.lend]
				invoke _trim_slice
				mem64[stack + frame.lstart] = r0
				mem64[stack + frame.lend] = r1
				if r0 >=u r1 then
					continue
				end

				a0 = mem64[stack + frame.lstart]
				a1 = mem64[stack + frame.lend]
				addr.near @a2, api_kw_path
				invoke _starts_kw
				if r0 == 0 then
					continue
				end

				t0 = r0
				t1 = mem64[stack + frame.lend]
				while t0 <u t1 do
					a2:32 = mem8[t0]
					if a2:32 == '"' then
						t0 += 1
						break
					end
					t0 += 1
				end
				a0 = t0
				while t0 <u t1 do
					a2:32 = mem8[t0]
					if a2:32 == '"' then
						break
					end
					t0 += 1
				end
				a1 = t0
				invoke _dup_slice
				cur_path = r0
				a0 = cur_path
				invoke sys.strlen
				mem64[stack + frame.plen] = r0

				// Resolve relative to std_d (strip leading "std/" if present)
				a2 = cur_path
				t0:32 = mem8[a2]
				if t0:32 == 's' then
					t0:32 = mem8[a2 + 1]
					if t0:32 == 't' then
						t0:32 = mem8[a2 + 2]
						if t0:32 == 'd' then
							t0:32 = mem8[a2 + 3]
							if t0:32 == '/' then
								a2 += 4
							end
						end
					end
				end
				a0 = std_d
				addr.near @a1, api_s_slash
				invoke _join_cstr
				a0 := r0
				invoke sys.read_file
				if r0 == 0 then
					continue
				end
				mem64[stack + frame.mptr] = r0
				mem64[stack + frame.mlen] = r1

				addr_stack @a2, frame.lst
				t0 = 0
				mem64[a2 + ApiList.items] = t0
				mem64[a2 + ApiList.len] = t0
				mem64[a2 + ApiList.cap] = t0
				mem64[a2 + ApiList.ver] = t0
				a0 = mem64[stack + frame.mptr]
				a1 = mem64[stack + frame.mlen]
				invoke _scan_source

				addr_stack @t0, frame.lst
				t1 = mem64[t0 + ApiList.len]
				mem64[stack + frame.cnt] = t1
				t1 = 0
				mem64[stack + frame.idx] = t1

				.wsi_it_lp:
				t0 = mem64[stack + frame.idx]
				t1 = mem64[stack + frame.cnt]
				if t0 >=u t1 then
					goto .wsi_mod_done
				end
				a0 = t0
				a0 <<= 7
				addr_stack @t1, frame.lst
				t1 = mem64[t1 + ApiList.items]
				a0 += t1
				mem64[stack + frame.it] = a0

				a0 = mem64[a0 + ApiItem.name]
				if a0 == 0 then
					goto .wsi_it_nx
				end
				invoke sys.strlen
				movi @t0, 65530
				if r0 >u t0 then
					goto .wsi_it_nx
				end
				mem64[stack + frame.nlen] = r0
				a1 = mem64[stack + frame.it]
				a0 = mem64[a1 + ApiItem.extra]
				if a0 ~= 0 then
					invoke sys.strlen
					movi @t0, 65530
					if r0 >u t0 then
						r0 = 0
					end
					mem64[stack + frame.elen] = r0
				else
					t0 = 0
					mem64[stack + frame.elen] = t0
				end

				// Write record: u8 kind, u32 line, u16 plen, u16 nlen, u16 elen, path\0, name\0, extra\0
				a1 = mem64[stack + frame.it]
				a0 = mem64[a1 + ApiItem.kind]
				invoke sys.out_push_byte
				a1 = mem64[stack + frame.it]
				a0 = mem64[a1 + ApiItem.line]
				invoke sys.out_push_u32
				a0 = mem64[stack + frame.plen]
				invoke sys.out_push_u16
				a0 = mem64[stack + frame.nlen]
				invoke sys.out_push_u16
				a0 = mem64[stack + frame.elen]
				invoke sys.out_push_u16
				a0 = cur_path
				a1 = mem64[stack + frame.plen]
				a1 += 1
				invoke sys.out_bytes
				a2 = mem64[stack + frame.it]
				a0 = mem64[a2 + ApiItem.name]
				a1 = mem64[stack + frame.nlen]
				a1 += 1
				invoke sys.out_bytes
				a1 = mem64[stack + frame.elen]
				if a1 ~= 0 then
					a2 = mem64[stack + frame.it]
					a0 = mem64[a2 + ApiItem.extra]
					a1 += 1
					invoke sys.out_bytes
				else
					a0 = 0
					invoke sys.out_push_byte
				end
				total += 1

				.wsi_it_nx:
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .wsi_it_lp
				.wsi_mod_done:
			end

			// Patch total record count at header +8
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			mem32[t0 + 8] = total:32

			// Write <std_dir>/api.kidx (when merkle != 0; merkle == 0 builds in-memory into ST_OUT_BUF)
			t0 = mem64[stack + frame.merkle]
			if t0 == 0 then
				r0 = 0
				goto .wsi_ret
			end
			a0 = std_d
			addr.near @a1, api_s_slash
			addr.near @a2, api_s_api_kidx
			invoke _join_cstr
			a0 := r0
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_file
			if r0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
			.wsi_ret:
		end
		ret
	end

// ============================================================================
// String Literals
// ============================================================================

align 8
api_h_decls:
	qword api_kw_function - api_h_decls, ApiKind.FUNCTION
	qword api_kw_struct - api_h_decls, ApiKind.STRUCT
	qword api_kw_enum - api_h_decls, ApiKind.ENUM
	qword api_kw_union - api_h_decls, ApiKind.UNION
	qword api_kw_type - api_h_decls, ApiKind.TYPE
	qword api_kw_const - api_h_decls, ApiKind.CONST
	qword api_kw_shader - api_h_decls, ApiKind.SHADER
	qword 0
api_h_stages:
	qword api_kw_compute - api_h_stages, ApiKind.SHADER
	qword api_kw_vertex - api_h_stages, ApiKind.SHADER
	qword api_kw_fragment - api_h_stages, ApiKind.SHADER
	qword 0
api_h_attrs:
	qword api_kw_smax - api_h_attrs, ApiItem.smax_str
	qword api_kw_calls - api_h_attrs, 0
	qword api_kw_spills - api_h_attrs, 0
	qword 0
api_conditionals:
	qword api_kw_ifarch - api_conditionals, 0
	qword api_kw_elseifarch - api_conditionals, 0
	qword api_kw_ifabi - api_conditionals, 0
	qword api_kw_elseifabi - api_conditionals, 0
	qword api_kw_else - api_conditionals, 0
	qword api_kw_end - api_conditionals, 0
	qword 0
api_h_blocks:
	qword api_kw_defer - api_h_blocks, 2
	qword api_kw_end - api_h_blocks, -1
	qword api_kw_if - api_h_blocks, 1
	qword api_kw_while - api_h_blocks, 1
	qword api_kw_for - api_h_blocks, 1
	qword api_kw_match - api_h_blocks, 1
	qword 0
api_kw_elseifarch: byte "elseif_arch", 0
api_kw_elseifabi: byte "elseif_abi", 0
api_kw_else: byte "else", 0
api_kw_defer: byte "defer", 0
api_kw_do: byte "do", 0
api_kw_function: byte "function", 0
api_kw_union: byte "union", 0
api_kw_type: byte "type", 0
api_kw_const: byte "const", 0
api_kw_compute: byte "compute", 0
api_kw_vertex: byte "vertex", 0
api_kw_fragment: byte "fragment", 0
api_kw_calls: byte "calls", 0
api_kw_spills: byte "spills", 0
api_kw_for: byte "for", 0
api_s_space: byte " ", 0
api_s_slash:     byte "/", 0
api_s_nl:        byte "\n", 0
api_s_comma_sp:  byte ", ", 0
api_s_man_toml:  byte "manifest.toml", 0
api_kw_hydro:    byte "hydro", 0
api_kw_end:      byte "end", 0
api_kw_modver:   byte "module_version", 0
api_kw_contract: byte "contract", 0
api_kw_region:   byte "region", 0
api_kw_struct:   byte "struct", 0
api_kw_enum:     byte "enum", 0
api_kw_export:   byte "export", 0
api_kw_alias:    byte "alias", 0
api_kw_import:   byte "import", 0
api_kw_pin:      byte "pin", 0
api_kw_bitfield: byte "bitfield", 0
api_kw_shader:   byte "shader", 0
api_kw_callback: byte "callback", 0
api_kw_noreturn: byte "noreturn", 0
api_kw_inputs:   byte "inputs", 0
api_kw_outputs:  byte "outputs", 0
api_kw_clobbers: byte "clobbers", 0
api_kw_smax:     byte "stack_max", 0
api_kw_snet:     byte "stack_net", 0
api_kw_path:     byte "path", 0
api_kw_version:  byte "version", 0
api_kw_if:       byte "if", 0
api_kw_while:    byte "while", 0
api_kw_frame:    byte "frame", 0
api_kw_match:    byte "match", 0
api_kw_ifarch:   byte "if_arch", 0
api_kw_ifabi:    byte "if_abi", 0
api_kw_ifgpu:    byte "if_gpu", 0
api_s_man_kidx:  byte "manifest.kidx", 0
api_s_api_kidx:  byte "api.kidx", 0
api_s_kapi_mag:  byte "KAPI", 0

api_t_hdr:       byte "# ", 0
api_t_ver_pre:   byte " (v", 0
api_t_region:    byte "region ", 0
api_t_export:    byte "export ", 0
api_t_alias:     byte "alias ", 0
api_t_import:    byte "import ", 0
api_t_pin:       byte "pin ", 0
api_t_bitfield:  byte "bitfield ", 0
api_t_shader:    byte "shader ", 0
api_t_function: byte "function ", 0
api_t_union: byte "union ", 0
api_t_struct:    byte "struct ", 0
api_t_enum:      byte "enum ", 0
api_t_lbr:       byte " { ", 0
api_t_contract:  byte "contract ", 0
api_t_line:      byte " (:", 0
api_t_cb:        byte " [callback]", 0
api_t_nr:        byte " [noreturn]", 0
api_t_hydro:     byte " [hydro: ", 0
api_t_in:        byte "  in: ", 0
api_t_out:       byte " | out: ", 0
api_t_clob:      byte " | clob: ", 0
api_t_smax:      byte " | smax: ", 0
api_t_snet:      byte " | snet: ", 0
api_t_lp:        byte " (", 0
api_t_rp_nl:     byte ")\n", 0

api_j_open:      byte "{\"file\":", 0
api_j_ver:       byte ",\"version\":", 0
api_j_items:     byte ",\"items\":[", 0
api_j_kind:      byte "{\"kind\":", 0
api_j_k_reg:     byte "\"region\"", 0
api_j_k_exp:     byte "\"export\"", 0
api_j_k_als:     byte "\"alias\"", 0
api_j_k_str:     byte "\"struct\"", 0
api_j_k_enm:     byte "\"enum\"", 0
api_j_k_imp:     byte "\"import\"", 0
api_j_k_pin:     byte "\"pin\"", 0
api_j_k_bf:      byte "\"bitfield\"", 0
api_j_k_shd:     byte "\"shader\"", 0
api_j_k_function: byte "\"function\"", 0
api_j_k_union: byte "\"union\"", 0
api_j_k_type: byte "\"type\"", 0
api_j_k_const: byte "\"const\"", 0
api_j_k_ct:      byte "\"contract\"", 0
api_j_kind_c:    byte ",\"kind\":", 0
api_j_srch_open: byte "{\"query\":", 0
api_j_srch_m:    byte ",\"matches\":[", 0
api_j_name:      byte ",\"name\":", 0
api_j_line:      byte ",\"line\":", 0
api_j_soff:      byte ",\"start_off\":", 0
api_j_eoff:      byte ",\"end_off\":", 0
api_j_bline:     byte ",\"body_line\":", 0
api_j_bsoff:     byte ",\"body_start\":", 0
api_j_beoff:     byte ",\"body_end\":", 0
api_j_hydro:     byte ",\"hydro\":", 0
api_j_cb:        byte ",\"callback\":true", 0
api_j_nr:        byte ",\"noreturn\":true", 0
api_j_in:        byte ",\"inputs\":", 0
api_j_out:       byte ",\"outputs\":", 0
api_j_clob:      byte ",\"clobbers\":", 0
api_j_smax:      byte ",\"stack_max\":", 0
api_j_snet:      byte ",\"stack_net\":", 0
api_j_fields:    byte ",\"fields\":", 0
api_j_vals:      byte ",\"values\":", 0
api_j_mods_open: byte "{\"modules\":[", 0
api_j_mp:        byte "{\"path\":", 0
api_j_close:     byte "]}\n", 0

api_err_nostd:   byte "sapphire api: cannot locate std/ directory (pass -S <dir>)\n", 0
api_err_noman:   byte "sapphire api: cannot read std/manifest.toml\n", 0
api_err_read:    byte "sapphire api: cannot read file: ", 0
align 4
