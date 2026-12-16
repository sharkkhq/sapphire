// src/serve.asm — Warm Resident Stdio JSON-RPC 2.0 Server (`sapphire serve`)
//                 & Bidirectional Lossless Projection Editing (`sapphire project`, `project.open/apply`)
// Portable across sysv_x64, aapcs64, and darwin_a64; 100% contract-verified, zero artificial caps.

// ============================================================================
// Server & Projection Structures
// ============================================================================

struct ServeCtx, layout=c
	kidx_buf:   u64     // +0  pre-loaded warm std/api.kidx buffer (or 0)
	kidx_len:   u64     // +8  length of kidx_buf
	kidx_cnt:   u64     // +16 verified record count in kidx_buf
	running:    u64     // +24 1 while serving, 0 on shutdown
	mcp_mode:   u64     // +32 1 if --mcp passed on CLI
end
assert ServeCtx.SIZE == 40

struct ProjApplyReq, layout=c
	file_path:     u64  // +0   canonical file path cstr
	sym_name:      u64  // +8   target symbol name cstr
	exp_hash:      u64  // +16  optional expected 64-hex BLAKE3 file hash (or 0)
	new_ct:        u64  // +24  optional replacement contract text ptr (or 0)
	new_ct_len:    u64  // +32
	new_body:      u64  // +40  optional replacement body text ptr (or 0)
	new_body_len:  u64  // +48
	targets_ptr:   u64  // +56  optional target name cstr* array (or 0)
	ntargets:      u64  // +64
	auto_fix:      u64  // +72  1=run in-process proof-gated fix.fix_buffer
	fix_contracts: u64  // +80  1=allow caller-revalidated contract repair
	require_proof: u64  // +88  1=refuse commit if errors/violations remain
	write_disk:    u64  // +96  1=write canonical file on commit
	check_unemit:  u64  // +104 1=pass FIXF_CHECK_UNEMIT
	std_pin:       u64  // +112 1=pass FIXF_STD_PIN
	pin_safe:      u64  // +120 1=pass FIXF_PIN_SAFE
end
assert ProjApplyReq.SIZE == 128

// ============================================================================
// Portable Contracts
// ============================================================================

contract _hex_nibble
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract _blake3_hex64
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _js_skip_ws
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _js_skip_val
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _js_find_key
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _js_decode_str
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _js_parse_bool
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _js_parse_str_arr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _proj_find_item
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _proj_split_view
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _proj_open_emit
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _proj_apply_emit
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _rpc_ok_prefix
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _rpc_err_emit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_warm_kidx
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_api_search
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_dispatch
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_serve_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_project_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Hex & BLAKE3-256 Digest Helpers
// ============================================================================

align 4
// _hex_nibble(arg0=ch) -> ret0=0..15 or -1
_hex_nibble:
	do
		let chr @ abi.arg0, r0 @ abi.ret0
		if chr:32 >=u '0' then
			if chr:32 <=u '9' then
				r0:32 = chr:32
				r0:32 -= '0'
				ret
			end
		end
		if chr:32 >=u 'a' then
			if chr:32 <=u 'f' then
				r0:32 = chr:32
				r0:32 -= 'a'
				r0:32 += 10
				ret
			end
		end
		if chr:32 >=u 'A' then
			if chr:32 <=u 'F' then
				r0:32 = chr:32
				r0:32 -= 'A'
				r0:32 += 10
				ret
			end
		end
		r0 = -1
		ret
	end

align 4
// _blake3_hex64(arg0=data, arg1=len, arg2=out_buf_65B) — writes 64 lowercase hex chars + NUL
_blake3_hex64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.s0, dig @ abi.s1, idx @ abi.s2, htbl @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(raw: u8[32]), align 16
			out = a2
			addr_stack @dig, frame.raw
			a2 = dig
			a3 = 32
			invoke blake3.hash
			addr.near @htbl, srv_hex_digits
			idx = 0
			while idx <u 32 do
				t0:32 = mem8[dig + idx]
				t1:32 = t0:32
				t1:32 >>= 4
				t1:32 = mem8[htbl + t1]
				a0 = idx
				a0 <<= 1
				mem8[out + a0] = t1:32
				t0:32 &= 15
				t1:32 = mem8[htbl + t0]
				a0 += 1
				mem8[out + a0] = t1:32
				idx += 1
			end
			t0 = 0
			mem8[out + 64] = t0:32
		end
		ret
	end

// ============================================================================
// Minimal Zero-Cap RFC-8259 JSON Scanner
// ============================================================================

align 4
// _js_skip_ws(arg0=p, arg1=endp) -> ret0=first non-ws ptr
_js_skip_ws:
	do
		let p @ abi.arg0, endp @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
		while p <u endp do
			t0:32 = mem8[p]
			if t0:32 == ' ' then
				p += 1
			elseif t0:32 == 9 then
				p += 1
			elseif t0:32 == 10 then
				p += 1
			elseif t0:32 == 13 then
				p += 1
			else
				break
			end
		end
		r0 := p
		ret
	end

align 4
// _js_skip_val(arg0=p, arg1=endp) -> ret0=ptr immediately after JSON value
_js_skip_val:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, endp @ abi.s1, depth @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			endp = a1
			invoke _js_skip_ws
			p = r0
			if p >=u endp then
				r0 = endp
				goto .jsv_ret
			end
			t0:32 = mem8[p]
			if t0:32 == '"' then
				p += 1
				while p <u endp do
					t0:32 = mem8[p]
					if t0:32 == '\\' then
						p += 1
						if p <u endp then
							p += 1
						end
						continue
					end
					if t0:32 == '"' then
						p += 1
						break
					end
					p += 1
				end
				r0 = p
				goto .jsv_ret
			end
			if t0:32 == '{' then
				goto .jsv_nest
			end
			if t0:32 == '[' then
				.jsv_nest:
				depth = 1
				p += 1
				while p <u endp do
					t0:32 = mem8[p]
					if t0:32 == '"' then
						p += 1
						while p <u endp do
							t1:32 = mem8[p]
							if t1:32 == '\\' then
								p += 1
								if p <u endp then
									p += 1
								end
								continue
							end
							if t1:32 == '"' then
								p += 1
								break
							end
							p += 1
						end
						continue
					end
					if t0:32 == '{' then
						depth += 1
					elseif t0:32 == '[' then
						depth += 1
					elseif t0:32 == '}' then
						depth -= 1
						if depth == 0 then
							p += 1
							break
						end
					elseif t0:32 == ']' then
						depth -= 1
						if depth == 0 then
							p += 1
							break
						end
					end
					p += 1
				end
				r0 = p
				goto .jsv_ret
			end
			// Primitive: number / true / false / null
			while p <u endp do
				t0:32 = mem8[p]
				if t0:32 == ',' then
					break
				end
				if t0:32 == '}' then
					break
				end
				if t0:32 == ']' then
					break
				end
				if t0:32 == ' ' then
					break
				end
				if t0:32 == 9 then
					break
				end
				if t0:32 == 10 then
					break
				end
				if t0:32 == 13 then
					break
				end
				p += 1
			end
			r0 = p
			.jsv_ret:
		end
		ret
	end

align 4
// _js_find_key(arg0=obj_start, arg1=obj_end, arg2=key_cstr) -> ret0=val_start (0 if missing), ret1=val_end
_js_find_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, endp @ abi.s1, key @ abi.s2, ks @ abi.s3, ke @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			endp = a1
			key = a2
			invoke _js_skip_ws
			p = r0
			if p >=u endp then
				goto .jfk_miss
			end
			t0:32 = mem8[p]
			if t0:32 ~= '{' then
				goto .jfk_miss
			end
			p += 1
			.jfk_lp:
			a0 = p
			a1 = endp
			invoke _js_skip_ws
			p = r0
			if p >=u endp then
				goto .jfk_miss
			end
			t0:32 = mem8[p]
			if t0:32 == '}' then
				goto .jfk_miss
			end
			if t0:32 == ',' then
				p += 1
				goto .jfk_lp
			end
			if t0:32 ~= '"' then
				goto .jfk_miss
			end
			p += 1
			ks = p
			while p <u endp do
				t0:32 = mem8[p]
				if t0:32 == '\\' then
					p += 2
					continue
				end
				if t0:32 == '"' then
					break
				end
				p += 1
			end
			ke = p
			if p <u endp then
				p += 1
			end
			// Skip ':'
			a0 = p
			a1 = endp
			invoke _js_skip_ws
			p = r0
			if p >=u endp then
				goto .jfk_miss
			end
			t0:32 = mem8[p]
			if t0:32 ~= ':' then
				goto .jfk_miss
			end
			p += 1
			a0 = p
			a1 = endp
			invoke _js_skip_ws
			p = r0
			// Compute value end
			a0 = p
			a1 = endp
			invoke _js_skip_val
			// Check if ks..ke equals key
			t0 = ks
			a2 = key
			while t0 <u ke do
				t1:32 = mem8[a2]
				if t1:32 == 0 then
					goto .jfk_next
				end
				a1:32 = mem8[t0]
				if a1:32 ~= t1:32 then
					goto .jfk_next
				end
				t0 += 1
				a2 += 1
			end
			t1:32 = mem8[a2]
			if t1:32 == 0 then
				r1 := r0
				r0 = p
				goto .jfk_ret
			end
			.jfk_next:
			p = r0
			goto .jfk_lp
			.jfk_miss:
			r0 = 0
			r1 = 0
			.jfk_ret:
		end
		ret
	end

align 4
// _js_decode_str(arg0=val_start, arg1=val_end) -> ret0=cstr (0 if not string), ret1=byte_len
_js_decode_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, endp @ abi.s1, dst @ abi.s2, out_len @ abi.s3, hi @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p = a0
			endp = a1
			if p == 0 then
				goto .jds_null
			end
			if p >=u endp then
				goto .jds_null
			end
			t0:32 = mem8[p]
			if t0:32 ~= '"' then
				goto .jds_null
			end
			p += 1
			if endp >u p then
				t0:32 = mem8[endp - 1]
				if t0:32 == '"' then
					endp -= 1
				end
			end
			a0 = endp
			a0 -= p
			a0 += 1
			invoke sys.alloc
			dst = r0
			out_len = 0
			while p <u endp do
				t0:32 = mem8[p]
				if t0:32 == '\\' then
					p += 1
					if p >=u endp then
						break
					end
					t1:32 = mem8[p]
					p += 1
					if t1:32 == 'n' then
						t0 = 10
					elseif t1:32 == 'r' then
						t0 = 13
					elseif t1:32 == 't' then
						t0 = 9
					elseif t1:32 == 'b' then
						t0 = 8
					elseif t1:32 == 'f' then
						t0 = 12
					elseif t1:32 == 'u' then
						// \uXXXX -> full BMP UTF-8 (1..3 bytes, always <= 6 input bytes)
						a2 = p
						a2 += 4
						if a2 <=u endp then
							a0:32 = mem8[p]
							invoke _hex_nibble
							if r0 <s 0 then
								goto .jds_bad_u
							end
							hi = r0
							a0:32 = mem8[p + 1]
							invoke _hex_nibble
							if r0 <s 0 then
								goto .jds_bad_u
							end
							hi <<= 4
							hi |= r0
							a0:32 = mem8[p + 2]
							invoke _hex_nibble
							if r0 <s 0 then
								goto .jds_bad_u
							end
							hi <<= 4
							hi |= r0
							a0:32 = mem8[p + 3]
							invoke _hex_nibble
							if r0 <s 0 then
								goto .jds_bad_u
							end
							hi <<= 4
							hi |= r0
							p += 4
							if hi <=u 0x7f then
								mem8[dst + out_len] = hi:32
								out_len += 1
							elseif hi <=u 0x7ff then
								t0 = hi
								t0 >>= 6
								t0 |= 0xc0
								mem8[dst + out_len] = t0:32
								out_len += 1
								t0 = hi
								t0 &= 0x3f
								t0 |= 0x80
								mem8[dst + out_len] = t0:32
								out_len += 1
							else
								t0 = hi
								t0 >>= 12
								t0 |= 0xe0
								mem8[dst + out_len] = t0:32
								out_len += 1
								t0 = hi
								t0 >>= 6
								t0 &= 0x3f
								t0 |= 0x80
								mem8[dst + out_len] = t0:32
								out_len += 1
								t0 = hi
								t0 &= 0x3f
								t0 |= 0x80
								mem8[dst + out_len] = t0:32
								out_len += 1
							end
							continue
						end
						.jds_bad_u:
						t0 = '?'
					else
						t0:32 = t1:32
					end
					mem8[dst + out_len] = t0:32
					out_len += 1
					continue
				end
				mem8[dst + out_len] = t0:32
				out_len += 1
				p += 1
			end
			t0 = 0
			mem8[dst + out_len] = t0:32
			r0 = dst
			r1 = out_len
			goto .jds_ret
			.jds_null:
			r0 = 0
			r1 = 0
			.jds_ret:
		end
		ret
	end

align 4
// _js_parse_bool(arg0=val_start, arg1=val_end, arg2=default_val) -> ret0=0/1
_js_parse_bool:
	do
		let p @ abi.arg0, endp @ abi.arg1, defv @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		if p == 0 then
			r0 = defv
			ret
		end
		if p >=u endp then
			r0 = defv
			ret
		end
		t0:32 = mem8[p]
		if t0:32 == 't' then
			r0 = 1
			ret
		end
		if t0:32 == 'f' then
			r0 = 0
			ret
		end
		r0 = defv
		ret
	end

align 4
// _js_parse_str_arr(arg0=arr_start, arg1=arr_end) -> ret0=cstr* array (0 if missing/empty), ret1=count
_js_parse_str_arr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, endp @ abi.s1, arr @ abi.s2, cnt @ abi.s3, cap @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ve: u64), align 16
			arr = 0
			cnt = 0
			cap = 0
			if a0 == 0 then
				goto .jsa_done
			end
			endp = a1
			invoke _js_skip_ws
			p = r0
			if p >=u endp then
				goto .jsa_done
			end
			t0:32 = mem8[p]
			if t0:32 ~= '[' then
				goto .jsa_done
			end
			p += 1
			.jsa_lp:
			a0 = p
			a1 = endp
			invoke _js_skip_ws
			p = r0
			if p >=u endp then
				goto .jsa_done
			end
			t0:32 = mem8[p]
			if t0:32 == ']' then
				goto .jsa_done
			end
			if t0:32 == ',' then
				p += 1
				goto .jsa_lp
			end
			a0 = p
			a1 = endp
			invoke _js_skip_val
			mem64[stack + frame.ve] = r0
			a1 := r0
			a0 = p
			invoke _js_decode_str
			if r0 ~= 0 then
				if cnt >=u cap then
					if cap == 0 then
						cap = 8
					else
						cap <<= 1
					end
					a2 = r0
					a0 = cap
					a0 <<= 3
					p = a2
					invoke sys.alloc
					t1 = 0
					a1 = cnt
					a1 <<= 3
					while t1 <u a1 do
						t0 = mem64[arr + t1]
						mem64[r0 + t1] = t0
						t1 += 8
					end
					arr = r0
					mem64[arr + cnt * 8] = p
				else
					mem64[arr + cnt * 8] = r0
				end
				cnt += 1
			end
			p = mem64[stack + frame.ve]
			goto .jsa_lp
			.jsa_done:
			r0 = arr
			r1 = cnt
		end
		ret
	end

// ============================================================================
// Bidirectional Projection Engine (`project.open` & `project.apply`)
// ============================================================================

align 4
// _proj_find_item(arg0=ApiList*, arg1=sym_cstr) -> ret0=ApiItem* or 0
// Prefers ApiKind.CONTRACT, then STRUCT/ENUM/BITFIELD with exact name prefix match.
_proj_find_item:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lst @ abi.s0, sym @ abi.s1, idx @ abi.s2, cnt @ abi.s3, it @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			lst = a0
			sym = a1
			cnt = mem64[lst + api.ApiList.len]
			// Pass 1: exact contract name match
			idx = 0
			while idx <u cnt do
				it = idx
				it <<= 7
				t0 = mem64[lst + api.ApiList.items]
				it += t0
				t0 = mem64[it + api.ApiItem.kind]
				if t0 == api.ApiKind.CONTRACT then
					a0 = mem64[it + api.ApiItem.name]
					a1 = sym
					invoke sys.streq
					if r0 ~= 0 then
						r0 = it
						goto .pfi_ret
					end
				end
				idx += 1
			end
			// Pass 2: struct/enum/bitfield whose header starts with `<sym>` followed by NUL, ',', or ' '
			idx = 0
			while idx <u cnt do
				it = idx
				it <<= 7
				t0 = mem64[lst + api.ApiList.items]
				it += t0
				t0 = mem64[it + api.ApiItem.kind]
				if t0 == api.ApiKind.STRUCT then
					goto .pfi_chk_hdr
				end
				if t0 == api.ApiKind.ENUM then
					goto .pfi_chk_hdr
				end
				if t0 == api.ApiKind.BITFIELD then
					.pfi_chk_hdr:
					a0 = mem64[it + api.ApiItem.name]
					a1 = sym
					t0 = 0
					while sym == sym do
						t1:32 = mem8[a1 + t0]
						if t1:32 == 0 then
							t1:32 = mem8[a0 + t0]
							if t1:32 == 0 then
								r0 = it
								goto .pfi_ret
							end
							if t1:32 == ',' then
								r0 = it
								goto .pfi_ret
							end
							if t1:32 == ' ' then
								r0 = it
								goto .pfi_ret
							end
							break
						end
						a2:32 = mem8[a0 + t0]
						if a2:32 ~= t1:32 then
							break
						end
						t0 += 1
					end
				end
				idx += 1
			end
			r0 = 0
			.pfi_ret:
		end
		ret
	end

align 4
// _proj_split_view(arg0=view_ptr, arg1=view_len, arg2=ProjApplyReq*)
// Parses `// @project-contract\n...` and `// @project-body\n...` markers, stripping read-only `// @project-context`.
_proj_split_view:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cur @ abi.s0, endp @ abi.s1, req @ abi.s2, sec @ abi.s3, sec_start @ abi.s4
		// sec: 0=none/context, 1=contract, 2=body
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ls: u64, le: u64), align 16
			cur = a0
			endp = a0
			endp += a1
			req = a2
			sec = 0
			sec_start = 0

			while cur <u endp do
				mem64[stack + frame.ls] = cur
				t0 = cur
				while t0 <u endp do
					t1:32 = mem8[t0]
					if t1:32 == 10 then
						break
					end
					t0 += 1
				end
				mem64[stack + frame.le] = t0
				if t0 <u endp then
					cur = t0
					cur += 1
				else
					cur = endp
				end

				// Check marker `// @project-contract` (20B) or `// @project-body` (16B) or `// @project-context` (19B)
				a0 = mem64[stack + frame.ls]
				a1 = mem64[stack + frame.le]
				t0 = a1
				t0 -= a0
				if t0 >=u 16 then
					addr.near @a2, srv_m_pbody
					a1 = 0
					while a1 <u 16 do
						t0:32 = mem8[a0 + a1]
						t1:32 = mem8[a2 + a1]
						if t0:32 ~= t1:32 then
							break
						end
						a1 += 1
					end
					if a1 == 16 then
						if sec == 1 then
							mem64[req + ProjApplyReq.new_ct] = sec_start
							t0 = mem64[stack + frame.ls]
							t0 -= sec_start
							mem64[req + ProjApplyReq.new_ct_len] = t0
						end
						sec = 2
						sec_start = cur
						continue
					end
				end
				t0 = mem64[stack + frame.le]
				t0 -= a0
				if t0 >=u 20 then
					addr.near @a2, srv_m_pct
					a1 = 0
					while a1 <u 20 do
						t0:32 = mem8[a0 + a1]
						t1:32 = mem8[a2 + a1]
						if t0:32 ~= t1:32 then
							break
						end
						a1 += 1
					end
					if a1 == 20 then
						if sec == 2 then
							mem64[req + ProjApplyReq.new_body] = sec_start
							t0 = mem64[stack + frame.ls]
							t0 -= sec_start
							mem64[req + ProjApplyReq.new_body_len] = t0
						end
						sec = 1
						sec_start = cur
						continue
					end
				end
				t0 = mem64[stack + frame.le]
				t0 -= a0
				if t0 >=u 19 then
					addr.near @a2, srv_m_pctx
					a1 = 0
					while a1 <u 19 do
						t0:32 = mem8[a0 + a1]
						t1:32 = mem8[a2 + a1]
						if t0:32 ~= t1:32 then
							break
						end
						a1 += 1
					end
					if a1 == 19 then
						if sec == 1 then
							mem64[req + ProjApplyReq.new_ct] = sec_start
							t0 = mem64[stack + frame.ls]
							t0 -= sec_start
							mem64[req + ProjApplyReq.new_ct_len] = t0
						elseif sec == 2 then
							mem64[req + ProjApplyReq.new_body] = sec_start
							t0 = mem64[stack + frame.ls]
							t0 -= sec_start
							mem64[req + ProjApplyReq.new_body_len] = t0
						end
						sec = 0
						continue
					end
				end
			end

			if sec == 1 then
				mem64[req + ProjApplyReq.new_ct] = sec_start
				t0 = endp
				t0 -= sec_start
				mem64[req + ProjApplyReq.new_ct_len] = t0
			elseif sec == 2 then
				mem64[req + ProjApplyReq.new_body] = sec_start
				t0 = endp
				t0 -= sec_start
				mem64[req + ProjApplyReq.new_body_len] = t0
			end
		end
		ret
	end

align 4
// _proj_open_emit(arg0=file_cstr, arg1=sym_cstr, arg2=as_json[1=json,0=view]) -> ret0=0(ok)/1(err)
// Appends Routine / Struct Lens JSON (or editable view text) into ST_OUT_BUF.
_proj_open_emit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let fpath @ abi.s0, sym @ abi.s1, src @ abi.s2, slen @ abi.s3, it @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(as_j: u64, idx: u64, cnt: u64, any: u64, vbuf: u64, vlen: u64, vcap: u64, lst: u8[api.ApiList.SIZE], fhash: u8[72], chash: u8[72], bhash: u8[72]), align 16
			fpath = a0
			sym = a1
			mem64[stack + frame.as_j] = a2

			a0 = fpath
			invoke sys.read_file
			if r0 == 0 then
				r0 = 1
				goto .poe_ret
			end
			src = r0
			slen = r1

			addr_stack @a2, frame.lst
			t0 = 0
			mem64[a2 + api.ApiList.items] = t0
			mem64[a2 + api.ApiList.len] = t0
			mem64[a2 + api.ApiList.cap] = t0
			mem64[a2 + api.ApiList.ver] = t0
			a0 = src
			a1 = slen
			invoke api._scan_source

			addr_stack @a0, frame.lst
			a1 = sym
			invoke _proj_find_item
			if r0 == 0 then
				r0 = 1
				goto .poe_ret
			end
			it = r0

			// Compute BLAKE3-256 hex digests for file, contract span, and body span
			a0 = src
			a1 = slen
			addr_stack @a2, frame.fhash
			invoke _blake3_hex64

			a0 = src
			t0 = mem64[it + api.ApiItem.start_off]
			a0 += t0
			a1 = mem64[it + api.ApiItem.end_off]
			a1 -= t0
			addr_stack @a2, frame.chash
			invoke _blake3_hex64

			t0 = mem64[it + api.ApiItem.body_line]
			if t0 ~= 0 then
				a0 = src
				t1 = mem64[it + api.ApiItem.body_start]
				a0 += t1
				a1 = mem64[it + api.ApiItem.body_end]
				a1 -= t1
				addr_stack @a2, frame.bhash
				invoke _blake3_hex64
			else
				t0 = 0
				mem8[stack + frame.bhash] = t0:32
			end

			// Build combined lossless editable view in vbuf
			t0 = 0
			mem64[stack + frame.vbuf] = t0
			mem64[stack + frame.vlen] = t0
			mem64[stack + frame.vcap] = t0

			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			addr.near @a3, srv_v_hdr1
			a4 = 26
			invoke fix._buf_append
			a0 = fpath
			invoke sys.strlen
			a4 := r0
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			a3 = fpath
			invoke fix._buf_append
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			addr.near @a3, srv_v_hdr2
			a4 = 6
			invoke fix._buf_append
			a0 = sym
			invoke sys.strlen
			a4 := r0
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			a3 = sym
			invoke fix._buf_append
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			addr.near @a3, srv_v_hdr3
			a4 = 7
			invoke fix._buf_append
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			addr_stack @a3, frame.fhash
			a4 = 64
			invoke fix._buf_append
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			addr.near @a3, srv_s_rp_nl
			a4 = 2
			invoke fix._buf_append

			// Append read-only pin declarations from this file
			addr_stack @t0, frame.lst
			t1 = mem64[t0 + api.ApiList.len]
			mem64[stack + frame.cnt] = t1
			t0 = 0
			mem64[stack + frame.idx] = t0
			.poe_pin_lp:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.cnt]
			if t0 >=u t1 then
				goto .poe_pin_done
			end
			a3 = t0
			a3 <<= 7
			addr_stack @a4, frame.lst
			a4 = mem64[a4 + api.ApiList.items]
			a3 += a4
			t1 = mem64[a3 + api.ApiItem.kind]
			if t1 == api.ApiKind.PIN then
				a3 = mem64[a3 + api.ApiItem.name]
				mem64[stack + frame.any] = a3
				addr_stack @a0, frame.vbuf
				addr_stack @a1, frame.vlen
				addr_stack @a2, frame.vcap
				addr.near @a3, srv_v_pin
				a4 = 8
				invoke fix._buf_append
				a0 = mem64[stack + frame.any]
				invoke sys.strlen
				a4 := r0
				addr_stack @a0, frame.vbuf
				addr_stack @a1, frame.vlen
				addr_stack @a2, frame.vcap
				a3 = mem64[stack + frame.any]
				invoke fix._buf_append
				addr_stack @a0, frame.vbuf
				addr_stack @a1, frame.vlen
				addr_stack @a2, frame.vcap
				addr.near @a3, srv_s_nl
				a4 = 1
				invoke fix._buf_append
			end
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .poe_pin_lp
			.poe_pin_done:

			// Append editable contract (or struct/enum) section
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			addr.near @a3, srv_m_pct_nl
			a4 = 21
			invoke fix._buf_append
			a3 = src
			t0 = mem64[it + api.ApiItem.start_off]
			a3 += t0
			a4 = mem64[it + api.ApiItem.end_off]
			a4 -= t0
			addr_stack @a0, frame.vbuf
			addr_stack @a1, frame.vlen
			addr_stack @a2, frame.vcap
			invoke fix._buf_append

			// Append editable body section if present
			t0 = mem64[it + api.ApiItem.body_line]
			if t0 ~= 0 then
				addr_stack @a0, frame.vbuf
				addr_stack @a1, frame.vlen
				addr_stack @a2, frame.vcap
				addr.near @a3, srv_m_pbody_nl
				a4 = 17
				invoke fix._buf_append
				a3 = src
				t0 = mem64[it + api.ApiItem.body_start]
				a3 += t0
				a4 = mem64[it + api.ApiItem.body_end]
				a4 -= t0
				addr_stack @a0, frame.vbuf
				addr_stack @a1, frame.vlen
				addr_stack @a2, frame.vcap
				invoke fix._buf_append
			end

			t0 = mem64[stack + frame.as_j]
			if t0 == 0 then
				a0 = mem64[stack + frame.vbuf]
				a1 = mem64[stack + frame.vlen]
				invoke sys.out_bytes
				r0 = 0
				goto .poe_ret
			end

			// Emit full structured JSON object for Routine/Struct Lens
			addr.near @a0, srv_pj_1
			invoke sys.out_cstr
			a0 = fpath
			invoke sys.out_json_cstr
			addr.near @a0, srv_pj_sym
			invoke sys.out_cstr
			a0 = sym
			invoke sys.out_json_cstr
			addr.near @a0, srv_pj_fh
			invoke sys.out_cstr
			addr_stack @a0, frame.fhash
			invoke sys.out_json_cstr
			addr.near @a0, srv_pj_cs
			invoke sys.out_cstr
			a0 = mem64[it + api.ApiItem.start_off]
			invoke sys.out_dec
			addr.near @a0, srv_pj_end
			invoke sys.out_cstr
			a0 = mem64[it + api.ApiItem.end_off]
			invoke sys.out_dec
			addr.near @a0, srv_pj_line
			invoke sys.out_cstr
			a0 = mem64[it + api.ApiItem.line]
			invoke sys.out_dec
			addr.near @a0, srv_pj_hash
			invoke sys.out_cstr
			addr_stack @a0, frame.chash
			invoke sys.out_json_cstr
			a0 = '}'
			invoke sys.out_push_byte

			a0 = mem64[it + api.ApiItem.extra]
			if a0 ~= 0 then
				t0 = mem64[it + api.ApiItem.kind]
				if t0 == api.ApiKind.CONTRACT then
					addr.near @a0, srv_pj_hydro
					invoke sys.out_cstr
					a0 = mem64[it + api.ApiItem.extra]
					invoke sys.out_json_cstr
				end
			end

			t0 = mem64[it + api.ApiItem.body_line]
			if t0 ~= 0 then
				addr.near @a0, srv_pj_bs
				invoke sys.out_cstr
				a0 = mem64[it + api.ApiItem.body_start]
				invoke sys.out_dec
				addr.near @a0, srv_pj_end
				invoke sys.out_cstr
				a0 = mem64[it + api.ApiItem.body_end]
				invoke sys.out_dec
				addr.near @a0, srv_pj_line
				invoke sys.out_cstr
				a0 = mem64[it + api.ApiItem.body_line]
				invoke sys.out_dec
				addr.near @a0, srv_pj_hash
				invoke sys.out_cstr
				addr_stack @a0, frame.bhash
				invoke sys.out_json_cstr
				a0 = '}'
				invoke sys.out_push_byte
			end

			addr.near @a0, srv_pj_ct
			invoke sys.out_cstr
			a0 = src
			t0 = mem64[it + api.ApiItem.start_off]
			a0 += t0
			a1 = mem64[it + api.ApiItem.end_off]
			a1 -= t0
			invoke sys.out_json_str

			t0 = mem64[it + api.ApiItem.body_line]
			if t0 ~= 0 then
				addr.near @a0, srv_pj_bd
				invoke sys.out_cstr
				a0 = src
				t1 = mem64[it + api.ApiItem.body_start]
				a0 += t1
				a1 = mem64[it + api.ApiItem.body_end]
				a1 -= t1
				invoke sys.out_json_str
			end

			// Same-file callee contract summaries referenced by routine body
			addr.near @a0, srv_pj_cal
			invoke sys.out_cstr
			t0 = 0
			mem64[stack + frame.any] = t0
			t0 = mem64[it + api.ApiItem.body_line]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.idx] = t0
				.poe_cal_lp:
				t0 = mem64[stack + frame.idx]
				t1 = mem64[stack + frame.cnt]
				if t0 >=u t1 then
					goto .poe_cal_done
				end
				a3 = t0
				a3 <<= 7
				addr_stack @a4, frame.lst
				a4 = mem64[a4 + api.ApiList.items]
				a3 += a4
				if a3 ~= it then
					t1 = mem64[a3 + api.ApiItem.kind]
					if t1 == api.ApiKind.CONTRACT then
						a0 = src
						t1 = mem64[it + api.ApiItem.body_start]
						a0 += t1
						a1 = src
						t1 = mem64[it + api.ApiItem.body_end]
						a1 += t1
						a2 = mem64[a3 + api.ApiItem.name]
						invoke fix._buf_has_word
						if r0 ~= 0 then
							t0 = mem64[stack + frame.any]
							if t0 ~= 0 then
								a0 = ','
								invoke sys.out_push_byte
							end
							t0 += 1
							mem64[stack + frame.any] = t0
							// Re-load item ptr a3 after out_cstr
							addr.near @a0, srv_pj_cn
							invoke sys.out_cstr
							t0 = mem64[stack + frame.idx]
							a3 = t0
							a3 <<= 7
							addr_stack @a4, frame.lst
							a4 = mem64[a4 + api.ApiList.items]
							a3 += a4
							a0 = mem64[a3 + api.ApiItem.name]
							invoke sys.out_json_cstr
							t0 = mem64[stack + frame.idx]
							a3 = t0
							a3 <<= 7
							addr_stack @a4, frame.lst
							a4 = mem64[a4 + api.ApiList.items]
							a3 += a4
							a0 = mem64[a3 + api.ApiItem.in_str]
							if a0 ~= 0 then
								addr.near @a0, srv_pj_cin
								invoke sys.out_cstr
								t0 = mem64[stack + frame.idx]
								a3 = t0
								a3 <<= 7
								addr_stack @a4, frame.lst
								a4 = mem64[a4 + api.ApiList.items]
								a3 += a4
								a0 = mem64[a3 + api.ApiItem.in_str]
								invoke sys.out_json_cstr
							end
							t0 = mem64[stack + frame.idx]
							a3 = t0
							a3 <<= 7
							addr_stack @a4, frame.lst
							a4 = mem64[a4 + api.ApiList.items]
							a3 += a4
							a0 = mem64[a3 + api.ApiItem.clob_str]
							if a0 ~= 0 then
								addr.near @a0, srv_pj_ccl
								invoke sys.out_cstr
								t0 = mem64[stack + frame.idx]
								a3 = t0
								a3 <<= 7
								addr_stack @a4, frame.lst
								a4 = mem64[a4 + api.ApiList.items]
								a3 += a4
								a0 = mem64[a3 + api.ApiItem.clob_str]
								invoke sys.out_json_cstr
							end
							a0 = '}'
							invoke sys.out_push_byte
						end
					end
				end
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .poe_cal_lp
				.poe_cal_done:
			end
			a0 = ']'
			invoke sys.out_push_byte

			addr.near @a0, srv_pj_view
			invoke sys.out_cstr
			a0 = mem64[stack + frame.vbuf]
			a1 = mem64[stack + frame.vlen]
			invoke sys.out_json_str
			a0 = '}'
			invoke sys.out_push_byte
			r0 = 0
			.poe_ret:
		end
		ret
	end

align 4
// _proj_apply_emit(arg0=ProjApplyReq*) -> ret0=0(ok)/1(err/stale/gate-fail)
// Appends JSON result object into ST_OUT_BUF.
_proj_apply_emit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let req @ abi.s0, src @ abi.s1, slen @ abi.s2, it @ abi.s3, spliced @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(spl_len: u64, n_ed: u64, def_tgt: u64, only_arr: u64, sv_only_p: u64, sv_only_l: u64, did_fix: u64, gate_ok: u64, changed: u64, lst: u8[api.ApiList.SIZE], edits: u8[96], cur_hash: u8[72], new_hash: u8[72], freq: u8[fix.FixReq.SIZE], vres: u8[fix.FixVerifyRes.SIZE]), align 16
			req = a0
			t0 = 0
			mem64[stack + frame.did_fix] = t0
			mem64[stack + frame.changed] = t0
			t0 = 1
			mem64[stack + frame.gate_ok] = t0

			a0 = mem64[req + ProjApplyReq.file_path]
			invoke sys.read_file
			if r0 == 0 then
				addr.near @a0, srv_pa_ef
				invoke sys.out_cstr
				r0 = 1
				goto .pae_ret
			end
			src = r0
			slen = r1

			// 1. Stale-edit optimistic concurrency check via BLAKE3-256
			a0 = src
			a1 = slen
			addr_stack @a2, frame.cur_hash
			invoke _blake3_hex64

			a0 = mem64[req + ProjApplyReq.exp_hash]
			if a0 ~= 0 then
				addr_stack @a1, frame.cur_hash
				invoke sys.streq
				if r0 == 0 then
					addr.near @a0, srv_pa_stale
					invoke sys.out_cstr
					addr_stack @a0, frame.cur_hash
					invoke sys.out_json_cstr
					a0 = '}'
					invoke sys.out_push_byte
					r0 = 1
					goto .pae_ret
				end
			end

			// 2. Locate canonical spans via api._scan_source
			addr_stack @a2, frame.lst
			t0 = 0
			mem64[a2 + api.ApiList.items] = t0
			mem64[a2 + api.ApiList.len] = t0
			mem64[a2 + api.ApiList.cap] = t0
			mem64[a2 + api.ApiList.ver] = t0
			a0 = src
			a1 = slen
			invoke api._scan_source

			addr_stack @a0, frame.lst
			a1 = mem64[req + ProjApplyReq.sym_name]
			invoke _proj_find_item
			if r0 == 0 then
				addr.near @a0, srv_pa_esym
				invoke sys.out_cstr
				r0 = 1
				goto .pae_ret
			end
			it = r0

			// 3. Build up to 2 exact non-overlapping FixEdit records (contract span + body span)
			t0 = 0
			mem64[stack + frame.n_ed] = t0
			a0 = mem64[req + ProjApplyReq.new_ct]
			if a0 ~= 0 then
				addr_stack @a1, frame.edits
				t0 = mem64[req + ProjApplyReq.file_path]
				mem64[a1 + advise_fix.FE_FILE] = t0
				t0 = mem64[it + api.ApiItem.start_off]
				mem64[a1 + advise_fix.FE_START_OFF] = t0
				t0 = mem64[it + api.ApiItem.end_off]
				mem64[a1 + advise_fix.FE_END_OFF] = t0
				mem64[a1 + advise_fix.FE_REP_PTR] = a0
				t0 = mem64[req + ProjApplyReq.new_ct_len]
				mem64[a1 + advise_fix.FE_REP_LEN] = t0
				t0 = 0
				mem64[a1 + advise_fix.FE_TIER] = t0
				t0 = 1
				mem64[stack + frame.n_ed] = t0
			end
			a0 = mem64[req + ProjApplyReq.new_body]
			if a0 ~= 0 then
				t1 = mem64[it + api.ApiItem.body_line]
				if t1 ~= 0 then
					t0 = mem64[stack + frame.n_ed]
					a2 = advise_fix.FE_SIZE
					t0 *= a2
					addr_stack @a1, frame.edits
					a1 += t0
					t0 = mem64[req + ProjApplyReq.file_path]
					mem64[a1 + advise_fix.FE_FILE] = t0
					t0 = mem64[it + api.ApiItem.body_start]
					mem64[a1 + advise_fix.FE_START_OFF] = t0
					t0 = mem64[it + api.ApiItem.body_end]
					mem64[a1 + advise_fix.FE_END_OFF] = t0
					mem64[a1 + advise_fix.FE_REP_PTR] = a0
					t0 = mem64[req + ProjApplyReq.new_body_len]
					mem64[a1 + advise_fix.FE_REP_LEN] = t0
					t0 = 0
					mem64[a1 + advise_fix.FE_TIER] = t0
					t0 = mem64[stack + frame.n_ed]
					t0 += 1
					mem64[stack + frame.n_ed] = t0
				end
			end

			a3 = mem64[stack + frame.n_ed]
			if a3 >s 0 then
				a0 = src
				a1 = slen
				addr_stack @a2, frame.edits
				a4 = mem64[req + ProjApplyReq.file_path]
				a5 = 1
				invoke advise_fix.apply_edits_to_buf
				spliced = r0
				mem64[stack + frame.spl_len] = r1
			else
				spliced = src
				mem64[stack + frame.spl_len] = slen
			end

			// 4. Optional proof-gated in-process fix / verification across target ABIs (scoped to --only sym!)
			t0 = mem64[req + ProjApplyReq.auto_fix]
			t1 = mem64[req + ProjApplyReq.ntargets]
			a0 = t0
			a0 |= t1
			if a0 ~= 0 then
				// Save & scope ST_ONLY_SYMS to [sym_name] for 1-5ms single-routine verification
				t0 = mem64[state + sapphire.ST_ONLY_SYMS]
				mem64[stack + frame.sv_only_p] = t0
				t0 = mem64[state + sapphire.ST_ONLY_LEN]
				mem64[stack + frame.sv_only_l] = t0
				t0 = mem64[it + api.ApiItem.kind]
				if t0 == api.ApiKind.CONTRACT then
					t1 = mem64[req + ProjApplyReq.sym_name]
					mem64[stack + frame.only_arr] = t1
					addr_stack @t0, frame.only_arr
					mem64[state + sapphire.ST_ONLY_SYMS] = t0
					t0 = 1
					mem64[state + sapphire.ST_ONLY_LEN] = t0
				end

				addr_stack @a2, frame.freq
				t0 = mem64[req + ProjApplyReq.file_path]
				mem64[a2 + fix.FixReq.in_path] = t0
				mem64[a2 + fix.FixReq.src_ptr] = spliced
				t0 = mem64[stack + frame.spl_len]
				mem64[a2 + fix.FixReq.src_len] = t0
				a0 = mem64[req + ProjApplyReq.file_path]
				invoke fix._dirname_of
				addr_stack @a2, frame.freq
				mem64[a2 + fix.FixReq.base_dir] = r0

				t0 = mem64[req + ProjApplyReq.ntargets]
				if t0 >s 0 then
					t1 = mem64[req + ProjApplyReq.targets_ptr]
					mem64[a2 + fix.FixReq.targets_ptr] = t1
					mem64[a2 + fix.FixReq.ntargets] = t0
				else
					addr.near @t0, fix.fix_tgt_host
					mem64[stack + frame.def_tgt] = t0
					addr_stack @t0, frame.def_tgt
					mem64[a2 + fix.FixReq.targets_ptr] = t0
					t0 = 1
					mem64[a2 + fix.FixReq.ntargets] = t0
				end

				t0 = 0
				t1 = mem64[req + ProjApplyReq.fix_contracts]
				if t1 ~= 0 then
					t0 |= fix.FIXF_ALLOW_WEAKEN
				end
				t1 = mem64[req + ProjApplyReq.check_unemit]
				if t1 ~= 0 then
					t0 |= fix.FIXF_CHECK_UNEMIT
				end
				t1 = mem64[req + ProjApplyReq.std_pin]
				if t1 ~= 0 then
					t0 |= fix.FIXF_STD_PIN
				end
				t1 = mem64[req + ProjApplyReq.pin_safe]
				if t1 ~= 0 then
					t0 |= fix.FIXF_PIN_SAFE
				end
				mem64[a2 + fix.FixReq.flags] = t0

				t0 = mem64[req + ProjApplyReq.auto_fix]
				if t0 ~= 0 then
					a0 = a2
					invoke fix.fix_buffer
					t0 = 1
					mem64[stack + frame.did_fix] = t0
					addr_stack @a2, frame.freq
					spliced = mem64[a2 + fix.FixReq.out_ptr]
					t0 = mem64[a2 + fix.FixReq.out_len]
					mem64[stack + frame.spl_len] = t0
					t0 = mem64[a2 + fix.FixReq.final_errs]
					t1 = mem64[a2 + fix.FixReq.final_viols]
					t0 |= t1
					if t0 ~= 0 then
						t1 = mem64[req + ProjApplyReq.require_proof]
						if t1 ~= 0 then
							t0 = 0
							mem64[stack + frame.gate_ok] = t0
						end
					end
				else
					// Proof-only gate (no auto_fix)
					a0 = a2
					a1 = spliced
					a2 = mem64[stack + frame.spl_len]
					a3 = 0
					addr_stack @a4, frame.vres
					invoke fix._verify_buf_all
					addr_stack @a0, frame.vres
					t0 = mem64[a0 + fix.FixVerifyRes.errs]
					t1 = mem64[a0 + fix.FixVerifyRes.viols]
					t0 |= t1
					t1 = mem64[a0 + fix.FixVerifyRes.unprov]
					t0 |= t1
					if t0 ~= 0 then
						t1 = mem64[req + ProjApplyReq.require_proof]
						if t1 ~= 0 then
							t0 = 0
							mem64[stack + frame.gate_ok] = t0
						end
					end
				end

				// Restore ST_ONLY_SYMS
				t0 = mem64[stack + frame.sv_only_p]
				mem64[state + sapphire.ST_ONLY_SYMS] = t0
				t0 = mem64[stack + frame.sv_only_l]
				mem64[state + sapphire.ST_ONLY_LEN] = t0
			end

			// 5. Compare final spliced buffer vs original canonical file
			a0 = src
			a1 = slen
			a2 = spliced
			a3 = mem64[stack + frame.spl_len]
			invoke advise_fix.buf_eq
			if r0 == 0 then
				t0 = 1
				mem64[stack + frame.changed] = t0
			end

			// 6. Commit to disk ONLY if gate_ok == 1 && write_disk == 1 && changed == 1
			t0 = mem64[stack + frame.gate_ok]
			if t0 ~= 0 then
				t1 = mem64[req + ProjApplyReq.write_disk]
				if t1 ~= 0 then
					a0 = mem64[stack + frame.changed]
					if a0 ~= 0 then
						a0 = mem64[req + ProjApplyReq.file_path]
						a1 = spliced
						a2 = mem64[stack + frame.spl_len]
						invoke sys.write_file
						if r0 ~= 0 then
							t0 = 0
							mem64[stack + frame.gate_ok] = t0
						end
					end
				end
			end

			// Compute resulting BLAKE3 hash (new if gate_ok, original if rolled back)
			t0 = mem64[stack + frame.gate_ok]
			if t0 ~= 0 then
				a0 = spliced
				a1 = mem64[stack + frame.spl_len]
			else
				a0 = src
				a1 = slen
			end
			addr_stack @a2, frame.new_hash
			invoke _blake3_hex64

			// Emit JSON response
			addr.near @a0, srv_pa_ok
			invoke sys.out_cstr
			t0 = mem64[stack + frame.gate_ok]
			if t0 ~= 0 then
				addr.near @a0, fix.fix_j_true
			else
				addr.near @a0, fix.fix_j_false
			end
			invoke sys.out_cstr
			addr.near @a0, srv_pa_chg
			invoke sys.out_cstr
			t0 = mem64[stack + frame.changed]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.gate_ok]
				if t1 ~= 0 then
					addr.near @a0, fix.fix_j_true
				else
					addr.near @a0, fix.fix_j_false
				end
			else
				addr.near @a0, fix.fix_j_false
			end
			invoke sys.out_cstr
			addr.near @a0, srv_pa_fh
			invoke sys.out_cstr
			addr_stack @a0, frame.new_hash
			invoke sys.out_json_cstr

			t0 = mem64[stack + frame.did_fix]
			if t0 ~= 0 then
				addr.near @a0, srv_pa_fix
				invoke sys.out_cstr
				addr_stack @a0, frame.freq
				invoke fix.emit_fix_json
			end
			a0 = '}'
			invoke sys.out_push_byte

			t0 = mem64[stack + frame.gate_ok]
			if t0 ~= 0 then
				r0 = 0
			else
				r0 = 1
			end
			.pae_ret:
		end
		ret
	end

// ============================================================================
// Warm Resident Stdio JSON-RPC 2.0 Server (`sapphire serve`)
// ============================================================================

align 4
// _rpc_ok_prefix(arg0=id_start, arg1=id_end) — writes `{"jsonrpc":"2.0","id":<id>,"result":`
_rpc_ok_prefix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let ids @ abi.s0, ide @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ids = a0
			ide = a1
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, srv_rpc_1
			invoke sys.out_cstr
			if ids ~= 0 then
				a0 = ids
				a1 = ide
				a1 -= ids
				invoke sys.out_bytes
			else
				addr.near @a0, srv_s_null
				invoke sys.out_cstr
			end
			addr.near @a0, srv_rpc_res
			invoke sys.out_cstr
		end
		ret
	end

align 4
// _rpc_err_emit(arg0=id_start, arg1=id_end, arg2=code_neg_pos, arg3=msg_cstr)
_rpc_err_emit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0
		let ids @ abi.s0, ide @ abi.s1, code @ abi.s2, msg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ids = a0
			ide = a1
			code = a2
			msg = a3
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, srv_rpc_1
			invoke sys.out_cstr
			if ids ~= 0 then
				a0 = ids
				a1 = ide
				a1 -= ids
				invoke sys.out_bytes
			else
				addr.near @a0, srv_s_null
				invoke sys.out_cstr
			end
			addr.near @a0, srv_rpc_err1
			invoke sys.out_cstr
			if code <s 0 then
				a0 = '-'
				invoke sys.out_push_byte
				a0 = 0
				a0 -= code
			else
				a0 = code
			end
			invoke sys.out_dec
			addr.near @a0, srv_rpc_err2
			invoke sys.out_cstr
			a0 = msg
			invoke sys.out_json_cstr
			addr.near @a0, srv_rpc_end2
			invoke sys.out_cstr
		end
		ret
	end

align 4
// _serve_warm_kidx(arg0=ServeCtx*) — pre-loads verified std/api.kidx into warm RAM once
_serve_warm_kidx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, mptr @ abi.s1, kptr @ abi.s2, klen @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sctx = a0
			t0 = 0
			mem64[sctx + ServeCtx.kidx_buf] = t0
			mem64[sctx + ServeCtx.kidx_len] = t0
			mem64[sctx + ServeCtx.kidx_cnt] = t0

			// Fast path: load verified <std_dir>/api.kidx when present & fresh
			a0 = mem64[state + sapphire.ST_STD_DIR]
			if a0 == 0 then
				goto .swk_ret
			end
			addr.near @a1, api.api_s_slash
			addr.near @a2, api.api_s_man_kidx
			invoke api._join_cstr
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				goto .swk_live
			end
			if r1 <u 56 then
				goto .swk_live
			end
			mptr = r0

			a0 = mem64[state + sapphire.ST_STD_DIR]
			addr.near @a1, api.api_s_slash
			addr.near @a2, api.api_s_api_kidx
			invoke api._join_cstr
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				goto .swk_live
			end
			if r1 <u 44 then
				goto .swk_live
			end
			kptr = r0
			klen = r1
			t0:32 = mem32[kptr]
			movi @t1, 0x4950414b
			if t0:32 ~= t1:32 then
				goto .swk_live
			end
			t0:32 = mem32[kptr + 4]
			if t0:32 ~= 1 then
				goto .swk_live
			end
			// Verify 32-byte Merkle root matches manifest.kidx
			a0 = mptr
			a0 += 24
			a1 = kptr
			a1 += 12
			a2 = 0
			while a2 <u 32 do
				t0 = mem64[a0 + a2]
				t1 = mem64[a1 + a2]
				if t0 ~= t1 then
					goto .swk_live
				end
				a2 += 8
			end
			mem64[sctx + ServeCtx.kidx_buf] = kptr
			mem64[sctx + ServeCtx.kidx_len] = klen
			t0:32 = mem32[kptr + 8]
			mem64[sctx + ServeCtx.kidx_cnt] = t0
			goto .swk_ret

			.swk_live:
			// Fallback: build KAPI index in-memory from std/manifest.toml (zero disk writes, immune to stale/missing api.kidx)
			a0 = mem64[state + sapphire.ST_STD_DIR]
			a1 = 0
			invoke api.write_std_api_index
			if r0 == 0 then
				klen = mem64[state + sapphire.ST_OUT_LEN]
				if klen >=u 44 then
					a0 = klen
					invoke sys.alloc
					kptr = r0
					a0 = mem64[state + sapphire.ST_OUT_BUF]
					a1 = kptr
					a2 = 0
					while a2 <u klen do
						t0:32 = mem8[a0 + a2]
						mem8[a1 + a2] = t0:32
						a2 += 1
					end
					mem64[sctx + ServeCtx.kidx_buf] = kptr
					mem64[sctx + ServeCtx.kidx_len] = klen
					t0:32 = mem32[kptr + 8]
					mem64[sctx + ServeCtx.kidx_cnt] = t0
				end
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
			end
			.swk_ret:
		end
		ret
	end

align 4
// _serve_api_search(arg0=ServeCtx*, arg1=query_cstr) — appends `{"query":...,"matches":[...]}` to ST_OUT_BUF (<0.15ms!)
_serve_api_search:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, qry @ abi.s1, cur @ abi.s2, endp @ abi.s3, cur_path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64, cnt: u64, emitted: u64, rkind: u64, rline: u64, rname: u64, rextra: u64), align 16
			sctx = a0
			qry = a1
			t0 = 0
			mem64[stack + frame.emitted] = t0

			addr.near @a0, api.api_j_srch_open
			invoke sys.out_cstr
			a0 = qry
			invoke sys.out_json_cstr
			addr.near @a0, api.api_j_srch_m
			invoke sys.out_cstr

			cur = mem64[sctx + ServeCtx.kidx_buf]
			if cur == 0 then
				goto .sas_done
			end
			endp = cur
			t0 = mem64[sctx + ServeCtx.kidx_len]
			endp += t0
			t0 = mem64[sctx + ServeCtx.kidx_cnt]
			mem64[stack + frame.cnt] = t0
			t0 = 0
			mem64[stack + frame.idx] = t0
			cur += 44

			.sas_lp:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.cnt]
			if t0 >=u t1 then
				goto .sas_done
			end
			a0 = cur
			a0 += 11
			if a0 >u endp then
				goto .sas_done
			end
			t0:32 = mem8[cur]
			t1:32 = mem32[cur + 1]
			a2:32 = mem16[cur + 5]
			a3:32 = mem16[cur + 7]
			a4:32 = mem16[cur + 9]
			cur_path = cur
			cur_path += 11
			a0 = cur_path
			a0 += a2
			a0 += 1
			a1 = a0
			a1 += a3
			a1 += 1
			a5 = a1
			a5 += a4
			a5 += 1
			if a5 >u endp then
				goto .sas_done
			end
			cur = a5
			mem64[stack + frame.rkind] = t0
			mem64[stack + frame.rline] = t1
			mem64[stack + frame.rname] = a0
			if a4 == 0 then
				a1 = 0
			end
			mem64[stack + frame.rextra] = a1

			a1 = qry
			invoke api._has_substr_ci
			if r0 == 0 then
				t0 = mem64[stack + frame.rextra]
				if t0 ~= 0 then
					a0 = t0
					a1 = qry
					invoke api._has_substr_ci
				end
			end
			if r0 ~= 0 then
				t0 = mem64[stack + frame.emitted]
				if t0 ~= 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				t0 += 1
				mem64[stack + frame.emitted] = t0
				addr.near @a0, api.api_j_mp
				invoke sys.out_cstr
				a0 = cur_path
				invoke sys.out_json_cstr
				addr.near @a0, api.api_j_kind_c
				invoke sys.out_cstr
				t0 = mem64[stack + frame.rkind]
				match t0
					when api.ApiKind.REGION then
						addr.near @a0, api.api_j_k_reg
					when api.ApiKind.EXPORT then
						addr.near @a0, api.api_j_k_exp
					when api.ApiKind.ALIAS then
						addr.near @a0, api.api_j_k_als
					when api.ApiKind.STRUCT then
						addr.near @a0, api.api_j_k_str
					when api.ApiKind.ENUM then
						addr.near @a0, api.api_j_k_enm
					when api.ApiKind.IMPORT then
						addr.near @a0, api.api_j_k_imp
					when api.ApiKind.PIN then
						addr.near @a0, api.api_j_k_pin
					when api.ApiKind.BITFIELD then
						addr.near @a0, api.api_j_k_bf
					when api.ApiKind.SHADER then
						addr.near @a0, api.api_j_k_shd
					else
						addr.near @a0, api.api_j_k_ct
				end
				invoke sys.out_cstr
				addr.near @a0, api.api_j_name
				invoke sys.out_cstr
				a0 = mem64[stack + frame.rname]
				invoke sys.out_json_cstr
				addr.near @a0, api.api_j_line
				invoke sys.out_cstr
				a0 = mem64[stack + frame.rline]
				invoke sys.out_dec
				t0 = mem64[stack + frame.rkind]
				if t0 == api.ApiKind.CONTRACT then
					a0 = mem64[stack + frame.rextra]
					if a0 ~= 0 then
						addr.near @a0, api.api_j_hydro
						invoke sys.out_cstr
						a0 = mem64[stack + frame.rextra]
						invoke sys.out_json_cstr
					end
				end
				a0 = '}'
				invoke sys.out_push_byte
			end

			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .sas_lp

			.sas_done:
			addr.near @a0, srv_s_arr_cls
			invoke sys.out_cstr
		end
		ret
	end

align 4
// _serve_dispatch(arg0=ServeCtx*, arg1=line_ptr, arg2=line_len) — handles 1 JSON-RPC 2.0 request line
_serve_dispatch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, lptr @ abi.s1, lend @ abi.s2, ps @ abi.s3, pe @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ids: u64, ide: u64, meth: u64, fpath: u64, sym: u64, flt: u64, def_tgt: u64, freq: u8[fix.FixReq.SIZE], vres: u8[fix.FixVerifyRes.SIZE], pareq: u8[ProjApplyReq.SIZE], lst: u8[api.ApiList.SIZE], sv_only_p: u64, sv_only_l: u64, tmp_p: u64, tmp_l: u64), align 16
			sctx = a0
			lptr = a1
			lend = a1
			lend += a2

			// Validate root JSON object first (returns -32700 on invalid JSON, -32600 on non-object root!)
			a0 = lptr
			a1 = lend
			invoke _js_skip_ws
			if r0 >=u lend then
				goto .sd_done
			end
			t0:32 = mem8[r0]
			if t0:32 ~= '{' then
				if t0:32 == '[' then
					movi @a2, -32600
					addr.near @a3, srv_e_badreq
				else
					movi @a2, -32700
					addr.near @a3, srv_e_parse
				end
				a0 = 0
				a1 = 0
				invoke _rpc_err_emit
				goto .sd_flush
			end
			a0 := r0
			a1 = lend
			invoke _js_skip_val
			// Check that root '{' closed properly with '}'
			if r0 <=u lptr then
				a0 = 0
				a1 = 0
				movi @a2, -32700
				addr.near @a3, srv_e_parse
				invoke _rpc_err_emit
				goto .sd_flush
			end
			t0 = r0
			t0 -= 1
			t1:32 = mem8[t0]
			if t1:32 ~= '}' then
				a0 = 0
				a1 = 0
				movi @a2, -32700
				addr.near @a3, srv_e_parse
				invoke _rpc_err_emit
				goto .sd_flush
			end

			// Parse "id" (raw JSON token) and "method" (string) and "params" (object)
			a0 = lptr
			a1 = lend
			addr.near @a2, srv_k_id
			invoke _js_find_key
			mem64[stack + frame.ids] = r0
			mem64[stack + frame.ide] = r1

			a0 = lptr
			a1 = lend
			addr.near @a2, srv_k_method
			invoke _js_find_key
			if r0 == 0 then
				t0 = mem64[stack + frame.ids]
				if t0 == 0 then
					goto .sd_done
				end
				a0 = t0
				a1 = mem64[stack + frame.ide]
				movi @a2, -32600
				addr.near @a3, srv_e_badreq
				invoke _rpc_err_emit
				goto .sd_flush
			end
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 == 0 then
				t0 = mem64[stack + frame.ids]
				if t0 == 0 then
					goto .sd_done
				end
				a0 = t0
				a1 = mem64[stack + frame.ide]
				movi @a2, -32600
				addr.near @a3, srv_e_badreq
				invoke _rpc_err_emit
				goto .sd_flush
			end
			mem64[stack + frame.meth] = r0

			// JSON-RPC 2.0 notifications (no "id"): handle shutdown side-effect, otherwise MUST emit 0 bytes!
			t0 = mem64[stack + frame.ids]
			if t0 == 0 then
				a0 := r0
				addr.near @a1, srv_m_shut
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 0
					mem64[sctx + ServeCtx.running] = t0
				end
				goto .sd_done
			end

			a0 = lptr
			a1 = lend
			addr.near @a2, srv_k_params
			invoke _js_find_key
			ps = r0
			pe = r1
			if ps == 0 then
				addr.near @ps, srv_s_empty_obj
				pe = ps
				pe += 2
			end

			// ---- 1. ping / initialize / shutdown ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_ping
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				addr.near @a0, srv_r_pong
				invoke sys.out_cstr
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_init
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				addr.near @a0, srv_r_init
				invoke sys.out_cstr
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_shut
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 0
				mem64[sctx + ServeCtx.running] = t0
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				addr.near @a0, srv_r_shut
				invoke sys.out_cstr
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 2. api.search ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_apisrch
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_query
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32602
					addr.near @a3, srv_e_badpar
					invoke _rpc_err_emit
					goto .sd_flush
				end
				mem64[stack + frame.flt] = r0
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				a0 = sctx
				a1 = mem64[stack + frame.flt]
				invoke _serve_api_search
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 3. api.outline ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_apiout
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_file
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32602
					addr.near @a3, srv_e_badpar
					invoke _rpc_err_emit
					goto .sd_flush
				end
				mem64[stack + frame.fpath] = r0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_filter
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				mem64[stack + frame.flt] = r0
				a0 = mem64[stack + frame.fpath]
				addr.near @a1, fix.fix_s_dash
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32602
					addr.near @a3, srv_e_badpar
					invoke _rpc_err_emit
					goto .sd_flush
				end
				a0 = mem64[stack + frame.fpath]
				invoke api._resolve_api_path
				a0 := r0
				invoke sys.read_file
				if r0 == 0 then
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32001
					addr.near @a3, srv_e_read
					invoke _rpc_err_emit
					goto .sd_flush
				end
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_l] = r1
				addr_stack @a2, frame.lst
				t0 = 0
				mem64[a2 + api.ApiList.items] = t0
				mem64[a2 + api.ApiList.len] = t0
				mem64[a2 + api.ApiList.cap] = t0
				mem64[a2 + api.ApiList.ver] = t0
				a0 = mem64[stack + frame.tmp_p]
				a1 = mem64[stack + frame.tmp_l]
				invoke api._scan_source
				// Render api JSON into ST_OUT_BUF then copy out so we can wrap in JSON-RPC envelope
				a0 = mem64[stack + frame.fpath]
				addr_stack @a1, frame.lst
				a2 = mem64[stack + frame.flt]
				invoke api._emit_api_json
				a0 = mem64[state + sapphire.ST_OUT_LEN]
				if a0 >u 0 then
					t0 = mem64[state + sapphire.ST_OUT_BUF]
					t0 += a0
					t1:32 = mem8[t0 - 1]
					if t1:32 == 10 then
						a0 -= 1
					end
				end
				mem64[stack + frame.tmp_l] = a0
				a1 := a0
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				invoke sys.strndup
				mem64[stack + frame.tmp_p] = r0
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				a0 = mem64[stack + frame.tmp_p]
				a1 = mem64[stack + frame.tmp_l]
				invoke sys.out_bytes
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 4. query.ident ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_qident
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_names
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_l] = r1
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				addr.near @a0, srv_qi_open
				invoke sys.out_cstr
				a2 = 0
				.sd_qi_lp:
				a3 = mem64[stack + frame.tmp_l]
				if a2 >=u a3 then
					goto .sd_qi_done
				end
				if a2 ~= 0 then
					mem64[stack + frame.flt] = a2
					a0 = ','
					invoke sys.out_push_byte
					a2 = mem64[stack + frame.flt]
				end
				mem64[stack + frame.flt] = a2
				t0 = mem64[stack + frame.tmp_p]
				a0 = mem64[t0 + a2 * 8]
				mem64[stack + frame.sym] = a0
				invoke query._classify_ident
				mem64[stack + frame.fpath] = r0
				addr.near @a0, srv_qi_it1
				invoke sys.out_cstr
				a0 = mem64[stack + frame.sym]
				invoke sys.out_json_cstr
				addr.near @a0, srv_qi_it2
				invoke sys.out_cstr
				t0 = mem64[stack + frame.fpath]
				if t0 == 0 then
					addr.near @a0, fix.fix_j_true
					invoke sys.out_cstr
				else
					addr.near @a0, fix.fix_j_false
					invoke sys.out_cstr
					addr.near @a0, srv_qi_rsn
					invoke sys.out_cstr
					a0 = mem64[stack + frame.fpath]
					invoke sys.out_json_cstr
				end
				a0 = '}'
				invoke sys.out_push_byte
				a2 = mem64[stack + frame.flt]
				a2 += 1
				goto .sd_qi_lp
				.sd_qi_done:
				addr.near @a0, srv_s_arr_cls
				invoke sys.out_cstr
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 5. check ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_check
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_file
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32602
					addr.near @a3, srv_e_badpar
					invoke _rpc_err_emit
					goto .sd_flush
				end
				mem64[stack + frame.fpath] = r0
				// Optional inline "source" else read from disk
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_source
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					a0 = mem64[stack + frame.fpath]
					addr.near @a1, fix.fix_s_dash
					invoke sys.streq
					if r0 ~= 0 then
						a0 = mem64[stack + frame.ids]
						a1 = mem64[stack + frame.ide]
						movi @a2, -32602
						addr.near @a3, srv_e_badpar
						invoke _rpc_err_emit
						goto .sd_flush
					end
					a0 = mem64[stack + frame.fpath]
					invoke sys.read_file
					if r0 == 0 then
						a0 = mem64[stack + frame.ids]
						a1 = mem64[stack + frame.ide]
						movi @a2, -32001
						addr.near @a3, srv_e_read
						invoke _rpc_err_emit
						goto .sd_flush
					end
				end
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_l] = r1

				// Parse targets, only, check_unemitted, std_pin, pin_safe
				addr_stack @a2, frame.freq
				t0 = mem64[stack + frame.fpath]
				mem64[a2 + fix.FixReq.in_path] = t0
				a0 = t0
				invoke fix._dirname_of
				addr_stack @a2, frame.freq
				mem64[a2 + fix.FixReq.base_dir] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_targets
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				addr_stack @a3, frame.freq
				if r1 >u 0 then
					mem64[a3 + fix.FixReq.targets_ptr] = r0
					mem64[a3 + fix.FixReq.ntargets] = r1
				else
					addr.near @t0, fix.fix_tgt_host
					mem64[stack + frame.def_tgt] = t0
					addr_stack @t0, frame.def_tgt
					mem64[a3 + fix.FixReq.targets_ptr] = t0
					t0 = 1
					mem64[a3 + fix.FixReq.ntargets] = t0
				end

				t0 = 0
				mem64[stack + frame.flt] = t0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_cu
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_CHECK_UNEMIT
					mem64[stack + frame.flt] = t0
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_stdpin
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_STD_PIN
					mem64[stack + frame.flt] = t0
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_pinsafe
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_PIN_SAFE
					mem64[stack + frame.flt] = t0
				end
				addr_stack @a2, frame.freq
				t0 = mem64[stack + frame.flt]
				mem64[a2 + fix.FixReq.flags] = t0

				// Optional "only" filter array
				t0 = mem64[state + sapphire.ST_ONLY_SYMS]
				mem64[stack + frame.sv_only_p] = t0
				t0 = mem64[state + sapphire.ST_ONLY_LEN]
				mem64[stack + frame.sv_only_l] = t0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_only
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				if r1 >u 0 then
					mem64[state + sapphire.ST_ONLY_SYMS] = r0
					mem64[state + sapphire.ST_ONLY_LEN] = r1
				end

				addr_stack @a0, frame.freq
				a1 = mem64[stack + frame.tmp_p]
				a2 = mem64[stack + frame.tmp_l]
				a3 = 0
				addr_stack @a4, frame.vres
				invoke fix._verify_buf_all

				t0 = mem64[stack + frame.sv_only_p]
				mem64[state + sapphire.ST_ONLY_SYMS] = t0
				t0 = mem64[stack + frame.sv_only_l]
				mem64[state + sapphire.ST_ONLY_LEN] = t0

				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				addr.near @a0, srv_chk_ok
				invoke sys.out_cstr
				addr_stack @a2, frame.vres
				t0 = mem64[a2 + fix.FixVerifyRes.errs]
				t1 = mem64[a2 + fix.FixVerifyRes.viols]
				t0 |= t1
				t1 = mem64[a2 + fix.FixVerifyRes.unprov]
				t0 |= t1
				if t0 == 0 then
					addr.near @a0, fix.fix_j_true
				else
					addr.near @a0, fix.fix_j_false
				end
				invoke sys.out_cstr
				addr.near @a0, srv_chk_err
				invoke sys.out_cstr
				addr_stack @a2, frame.vres
				a0 = mem64[a2 + fix.FixVerifyRes.errs]
				invoke sys.out_dec
				addr.near @a0, srv_chk_vio
				invoke sys.out_cstr
				addr_stack @a2, frame.vres
				a0 = mem64[a2 + fix.FixVerifyRes.viols]
				invoke sys.out_dec
				addr.near @a0, srv_chk_unp
				invoke sys.out_cstr
				addr_stack @a2, frame.vres
				a0 = mem64[a2 + fix.FixVerifyRes.unprov]
				invoke sys.out_dec
				addr.near @a0, srv_chk_fnd
				invoke sys.out_cstr
				addr_stack @a2, frame.vres
				a0 = mem64[a2 + fix.FixVerifyRes.findings]
				invoke sys.out_dec
				addr.near @a0, srv_chk_prv
				invoke sys.out_cstr
				addr_stack @a2, frame.vres
				a0 = mem64[a2 + fix.FixVerifyRes.proven]
				invoke sys.out_dec
				a0 = '}'
				invoke sys.out_push_byte
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 6. fix (in-process proof-gated transactional repair!) ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_fix
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_file
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					addr.near @r0, fix.fix_s_dash
				end
				mem64[stack + frame.fpath] = r0

				// Optional inline "source" else read from disk
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_source
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					a0 = mem64[stack + frame.fpath]
					addr.near @a1, fix.fix_s_dash
					invoke sys.streq
					if r0 ~= 0 then
						a0 = mem64[stack + frame.ids]
						a1 = mem64[stack + frame.ide]
						movi @a2, -32602
						addr.near @a3, srv_e_badpar
						invoke _rpc_err_emit
						goto .sd_flush
					end
					a0 = mem64[stack + frame.fpath]
					invoke sys.read_file
					if r0 == 0 then
						a0 = mem64[stack + frame.ids]
						a1 = mem64[stack + frame.ide]
						movi @a2, -32001
						addr.near @a3, srv_e_read
						invoke _rpc_err_emit
						goto .sd_flush
					end
				end
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_l] = r1

				addr_stack @a2, frame.freq
				t0 = mem64[stack + frame.fpath]
				mem64[a2 + fix.FixReq.in_path] = t0
				t0 = mem64[stack + frame.tmp_p]
				mem64[a2 + fix.FixReq.src_ptr] = t0
				t0 = mem64[stack + frame.tmp_l]
				mem64[a2 + fix.FixReq.src_len] = t0
				a0 = mem64[stack + frame.fpath]
				invoke fix._dirname_of
				addr_stack @a2, frame.freq
				mem64[a2 + fix.FixReq.base_dir] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_targets
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				addr_stack @a3, frame.freq
				if r1 >u 0 then
					mem64[a3 + fix.FixReq.targets_ptr] = r0
					mem64[a3 + fix.FixReq.ntargets] = r1
				else
					addr.near @t0, fix.fix_tgt_host
					mem64[stack + frame.def_tgt] = t0
					addr_stack @t0, frame.def_tgt
					mem64[a3 + fix.FixReq.targets_ptr] = t0
					t0 = 1
					mem64[a3 + fix.FixReq.ntargets] = t0
				end

				t0 = 0
				mem64[stack + frame.flt] = t0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_write
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_WRITE
					mem64[stack + frame.flt] = t0
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_fixct
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_ALLOW_WEAKEN
					mem64[stack + frame.flt] = t0
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_cu
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_CHECK_UNEMIT
					mem64[stack + frame.flt] = t0
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_stdpin
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_STD_PIN
					mem64[stack + frame.flt] = t0
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_pinsafe
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[stack + frame.flt]
					t0 |= fix.FIXF_PIN_SAFE
					mem64[stack + frame.flt] = t0
				end
				addr_stack @a2, frame.freq
				t0 = mem64[stack + frame.flt]
				mem64[a2 + fix.FixReq.flags] = t0

				t0 = mem64[state + sapphire.ST_ONLY_SYMS]
				mem64[stack + frame.sv_only_p] = t0
				t0 = mem64[state + sapphire.ST_ONLY_LEN]
				mem64[stack + frame.sv_only_l] = t0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_only
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				if r1 >u 0 then
					mem64[state + sapphire.ST_ONLY_SYMS] = r0
					mem64[state + sapphire.ST_ONLY_LEN] = r1
				end

				addr_stack @a0, frame.freq
				invoke fix.fix_buffer

				t0 = mem64[stack + frame.sv_only_p]
				mem64[state + sapphire.ST_ONLY_SYMS] = t0
				t0 = mem64[stack + frame.sv_only_l]
				mem64[state + sapphire.ST_ONLY_LEN] = t0

				// Write to disk if requested & committed & file != "-"
				addr_stack @a2, frame.freq
				t0 = mem64[a2 + fix.FixReq.flags]
				t0 &= fix.FIXF_WRITE
				if t0 ~= 0 then
					t1 = mem64[a2 + fix.FixReq.committed]
					if t1 ~= 0 then
						a0 = mem64[stack + frame.fpath]
						addr.near @a1, fix.fix_s_dash
						invoke sys.streq
						if r0 == 0 then
							addr_stack @a2, frame.freq
							a0 = mem64[stack + frame.fpath]
							a1 = mem64[a2 + fix.FixReq.out_ptr]
							a2 = mem64[a2 + fix.FixReq.out_len]
							invoke sys.write_file
							if r0 <s 0 then
								a0 = mem64[stack + frame.ids]
								a1 = mem64[stack + frame.ide]
								movi @a2, -32001
								addr.near @a3, srv_e_write
								invoke _rpc_err_emit
								goto .sd_flush
							end
						end
					end
				end

				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				addr_stack @a0, frame.freq
				invoke fix.emit_fix_json
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 7. project.open ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_popen
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_file
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				mem64[stack + frame.fpath] = r0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_symbol
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				mem64[stack + frame.sym] = r0
				t0 = mem64[stack + frame.fpath]
				if t0 == 0 then
					goto .sd_badpar
				end
				if r0 == 0 then
					.sd_badpar:
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32602
					addr.near @a3, srv_e_badpar
					invoke _rpc_err_emit
					goto .sd_flush
				end
				a0 = mem64[stack + frame.fpath]
				addr.near @a1, fix.fix_s_dash
				invoke sys.streq
				if r0 ~= 0 then
					goto .sd_badpar
				end
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				a0 = mem64[stack + frame.fpath]
				a1 = mem64[stack + frame.sym]
				a2 = 1
				invoke _proj_open_emit
				if r0 ~= 0 then
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32002
					addr.near @a3, srv_e_nosym
					invoke _rpc_err_emit
					goto .sd_flush
				end
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 8. project.apply ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_papply
			invoke sys.streq
			if r0 ~= 0 then
				// Zero ProjApplyReq
				addr_stack @a2, frame.pareq
				t0 = 0
				t1 = 0
				while t0 <u ProjApplyReq.SIZE do
					mem64[a2 + t0] = t1
					t0 += 8
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_file
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.file_path] = r0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_symbol
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.sym_name] = r0
				t0 = mem64[a2 + ProjApplyReq.file_path]
				if t0 == 0 then
					goto .sd_badpar
				end
				if r0 == 0 then
					goto .sd_badpar
				end
				a0 = t0
				addr.near @a1, fix.fix_s_dash
				invoke sys.streq
				if r0 ~= 0 then
					goto .sd_badpar
				end

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_efh
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.exp_hash] = r0

				// Optional "view" (split into contract/body), or explicit "contract" / "body"
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_view
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 ~= 0 then
					a0 := r0
					a1 := r1
					addr_stack @a2, frame.pareq
					invoke _proj_split_view
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_ct
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 ~= 0 then
					addr_stack @a3, frame.pareq
					mem64[a3 + ProjApplyReq.new_ct] = r0
					mem64[a3 + ProjApplyReq.new_ct_len] = r1
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_body
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 ~= 0 then
					addr_stack @a3, frame.pareq
					mem64[a3 + ProjApplyReq.new_body] = r0
					mem64[a3 + ProjApplyReq.new_body_len] = r1
				end

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_targets
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				addr_stack @a3, frame.pareq
				mem64[a3 + ProjApplyReq.targets_ptr] = r0
				mem64[a3 + ProjApplyReq.ntargets] = r1

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_autofix
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.auto_fix] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_fixct
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.fix_contracts] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_reqprf
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 1
				invoke _js_parse_bool
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.require_proof] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_write
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.write_disk] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_cu
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.check_unemit] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_stdpin
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.std_pin] = r0

				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_pinsafe
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				addr_stack @a2, frame.pareq
				mem64[a2 + ProjApplyReq.pin_safe] = r0

				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				addr_stack @a0, frame.pareq
				invoke _proj_apply_emit
				a1 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.tmp_l] = a1
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				invoke sys.strndup
				mem64[stack + frame.tmp_p] = r0
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				a0 = mem64[stack + frame.tmp_p]
				a1 = mem64[stack + frame.tmp_l]
				invoke sys.out_bytes
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// Unknown method
			a0 = mem64[stack + frame.ids]
			a1 = mem64[stack + frame.ide]
			movi @a2, -32601
			addr.near @a3, srv_e_nometh
			invoke _rpc_err_emit

			.sd_flush:
			a0 = 1
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			if a2 ~= 0 then
				invoke sys.write_fd
				if r0 <s 0 then
					t0 = 0
					mem64[sctx + ServeCtx.running] = t0
				end
			end
			.sd_done:
		end
		ret
	end

// ============================================================================
// Top-Level CLI Verbs: `sapphire serve` & `sapphire project`
// ============================================================================

align 4
// run_serve_cmd(arg0=CliCfg*) -> ret0=0
run_serve_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let rbuf @ abi.s0, rlen @ abi.s1, rpos @ abi.s2, lbuf @ abi.s3, llen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sctx: u8[ServeCtx.SIZE], snap: u8[sapphire.ST_SIZE], lcap: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64, slab_nx: u64, eof_f: u64), align 16
			// Capture --mcp mode from CliCfg.flags before overwriting a0
			t0 = 0
			if a0 ~= 0 then
				t1 = mem64[a0 + cli.CFG_FLAGS]
				t1 &= cli.CFGF_MCP
				if t1 ~= 0 then
					t0 = 1
				end
			end
			addr_stack @a1, frame.sctx
			mem64[a1 + ServeCtx.mcp_mode] = t0

			// Warm discovery ONCE for the entire server lifetime
			invoke toml.discover_and_load
			invoke toml.discover_std
			addr_stack @a0, frame.sctx
			invoke _serve_warm_kidx
			addr_stack @a0, frame.sctx
			t0 = 1
			mem64[a0 + ServeCtx.running] = t0

			// Allocate streaming 64 KiB read buffer & dynamic line buffer via mmap_anon (outside per-RPC slabs!)
			movi @a0, 65536
			invoke sys.mmap_anon
			rbuf = r0
			rlen = 0
			rpos = 0
			movi @a0, 65536
			mem64[stack + frame.lcap] = a0
			invoke sys.mmap_anon
			lbuf = r0
			llen = 0
			t0 = 0
			mem64[stack + frame.eof_f] = t0

			// Snapshot clean warm State (after toml/std/kidx init)
			addr_stack @a1, frame.snap
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[state + t0]
				mem64[a1 + t0] = t1
				t0 += 8
			end

			.srv_loop:
			addr_stack @a0, frame.sctx
			t0 = mem64[a0 + ServeCtx.running]
			if t0 == 0 then
				goto .srv_exit
			end

			// Read next newline-delimited JSON-RPC request line into lbuf
			llen = 0
			.srv_rd_line:
			while rpos <u rlen do
				t0:32 = mem8[rbuf + rpos]
				rpos += 1
				if t0:32 == 10 then
					goto .srv_got_line
				end
				t1 = mem64[stack + frame.lcap]
				a0 = llen
				a0 += 2
				if a0 >=u t1 then
					// Double lbuf via mmap_anon (zero artificial line cap!)
					t1 <<= 1
					mem64[stack + frame.sv_ocap] = t1
					a0 = t1
					invoke sys.mmap_anon
					a3 := r0
					a1 = 0
					while a1 <u llen do
						a2:32 = mem8[lbuf + a1]
						mem8[a3 + a1] = a2:32
						a1 += 1
					end
					a0 = lbuf
					a1 = mem64[stack + frame.lcap]
					lbuf = a3
					t1 = mem64[stack + frame.sv_ocap]
					mem64[stack + frame.lcap] = t1
					invoke sys.munmap_anon
					a0 = rbuf
					a0 += rpos
					t0:32 = mem8[a0 - 1]
				end
				mem8[lbuf + llen] = t0:32
				llen += 1
			end
			// Refill rbuf from stdin
			a0 = rbuf
			movi @a1, 65536
			invoke sys.read_stdin_chunk
			if r0 <=s 0 then
				t0 = 1
				mem64[stack + frame.eof_f] = t0
				if llen == 0 then
					goto .srv_exit
				end
				goto .srv_got_line
			end
			rlen = r0
			rpos = 0
			goto .srv_rd_line

			.srv_got_line:
			// Strip trailing CR (\r) and skip blank / whitespace-only lines cleanly (CRLF safe!)
			while llen >u 0 do
				t0 = llen
				t0 -= 1
				t1:32 = mem8[lbuf + t0]
				if t1:32 == 13 then
					llen = t0
				elseif t1:32 == ' ' then
					llen = t0
				elseif t1:32 == 9 then
					llen = t0
				else
					break
				end
			end
			if llen == 0 then
				t0 = mem64[stack + frame.eof_f]
				if t0 ~= 0 then
					goto .srv_exit
				end
				goto .srv_loop
			end
			t0 = 0
			mem8[lbuf + llen] = t0:32

			// Restore clean per-RPC slab state from warm snapshot (zero leak across 10,000+ RPCs!)
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			t1 = mem64[state + sapphire.ST_OUT_MMAP]
			if t0 == t1 then
				mem64[stack + frame.sv_obuf] = t0
				t0 = mem64[state + sapphire.ST_OUT_CAP]
				mem64[stack + frame.sv_ocap] = t0
			else
				mem64[stack + frame.sv_obuf] = t1
				t0 = 0
				mem64[stack + frame.sv_ocap] = t0
			end
			mem64[stack + frame.sv_ommap] = t1

			addr_stack @a1, frame.snap
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[a1 + t0]
				mem64[state + t0] = t1
				t0 += 8
			end
			t0 = mem64[stack + frame.sv_obuf]
			mem64[state + sapphire.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.sv_ocap]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_OUT_CAP] = t0
			end
			t0 = mem64[stack + frame.sv_ommap]
			mem64[state + sapphire.ST_OUT_MMAP] = t0

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[state + sapphire.ST_SLAB_HEAD] = t0
			mem64[state + sapphire.ST_ARENA_CUR] = t0
			mem64[state + sapphire.ST_ARENA_END] = t0

			addr_stack @a0, frame.sctx
			a1 = lbuf
			a2 = llen
			invoke _serve_dispatch

			// Free per-RPC slab chain immediately
			t0 = mem64[state + sapphire.ST_SLAB_HEAD]
			while t0 ~= 0 do
				t1 = mem64[t0]
				mem64[stack + frame.slab_nx] = t1
				a0 = t0
				a1 = mem64[t0 + 8]
				invoke sys.munmap_anon
				t0 = mem64[stack + frame.slab_nx]
			end

			t0 = mem64[stack + frame.eof_f]
			if t0 ~= 0 then
				goto .srv_exit
			end
			goto .srv_loop

			.srv_exit:
			a0 = rbuf
			movi @a1, 65536
			invoke sys.munmap_anon
			a0 = lbuf
			a1 = mem64[stack + frame.lcap]
			invoke sys.munmap_anon
			r0 = 0
		end
		ret
	end

align 4
// run_project_cmd(arg0=CliCfg*) -> ret0=0(ok)/1(err)
// Usage:
//   sapphire project open  <file.asm> <sym> [--json]
//   sapphire project apply <file.asm> <sym> [--target <abi,...>] [--write] [--fix-contracts] [--json]  (reads edited view from stdin)
run_project_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, sub @ abi.s1, fpath @ abi.s2, sym @ abi.s3, rc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pareq: u8[ProjApplyReq.SIZE]), align 16
			cfg = a0
			invoke toml.discover_and_load
			invoke toml.discover_std

			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 <u 3 then
				a0 = 2
				addr.near @a1, srv_p_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rpc_ret
			end
			t1 = mem64[cfg + cli.CFG_POS_ARGS]
			sub = mem64[t1]
			fpath = mem64[t1 + 8]
			sym = mem64[t1 + 16]

			a0 = sub
			addr.near @a1, srv_s_open
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				a0 = fpath
				a1 = sym
				t1 = mem64[cfg + cli.CFG_FLAGS]
				t1 &= cli.CFGF_JSON
				if t1 ~= 0 then
					a2 = 1
				else
					a2 = 0
				end
				invoke _proj_open_emit
				rc = r0
				if rc == 0 then
					t1 = mem64[cfg + cli.CFG_FLAGS]
					t1 &= cli.CFGF_JSON
					if t1 ~= 0 then
						a0 = 10
						invoke sys.out_push_byte
					end
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					a2 = mem64[state + sapphire.ST_OUT_LEN]
					invoke sys.write_fd
				else
					a0 = 2
					addr.near @a1, srv_e_nosym_nl
					invoke sys.write_cstr
				end
				r0 = rc
				goto .rpc_ret
			end

			a0 = sub
			addr.near @a1, srv_s_apply
			invoke sys.streq
			if r0 ~= 0 then
				addr_stack @a2, frame.pareq
				t0 = 0
				t1 = 0
				while t0 <u ProjApplyReq.SIZE do
					mem64[a2 + t0] = t1
					t0 += 8
				end
				mem64[a2 + ProjApplyReq.file_path] = fpath
				mem64[a2 + ProjApplyReq.sym_name] = sym
				t0 = 1
				mem64[a2 + ProjApplyReq.auto_fix] = t0
				mem64[a2 + ProjApplyReq.require_proof] = t0
				t0 = mem64[cfg + cli.CFG_NTARGETS]
				if t0 >s 0 then
					a0 = cfg
					a0 += cli.CFG_TARGETS
					mem64[a2 + ProjApplyReq.targets_ptr] = a0
					mem64[a2 + ProjApplyReq.ntargets] = t0
				end
				t0 = mem64[cfg + cli.CFG_FLAGS]
				t0 &= cli.CFGF_WRITE
				if t0 ~= 0 then
					t1 = 1
					mem64[a2 + ProjApplyReq.write_disk] = t1
				end
				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				movi @t1, sapphire.ADVF_FIX_CONTRACTS
				t0 &= t1
				if t0 ~= 0 then
					t1 = 1
					mem64[a2 + ProjApplyReq.fix_contracts] = t1
				end
				t0 = mem64[state + sapphire.ST_ADV_FLAGS]
				movi @t1, sapphire.ADVF_CHECK_UNEMITTED
				t0 &= t1
				if t0 ~= 0 then
					t1 = 1
					mem64[a2 + ProjApplyReq.check_unemit] = t1
				end
				// Read edited projection view from stdin
				addr.near @a0, fix.fix_s_dash
				invoke sys.read_file
				if r0 == 0 then
					r0 = 1
					goto .rpc_ret
				end
				a0 := r0
				a1 := r1
				addr_stack @a2, frame.pareq
				invoke _proj_split_view

				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				addr_stack @a0, frame.pareq
				invoke _proj_apply_emit
				rc = r0
				a0 = 10
				invoke sys.out_push_byte
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_fd
				r0 = rc
				goto .rpc_ret
			end

			a0 = 2
			addr.near @a1, srv_p_usage
			invoke sys.write_cstr
			r0 = 2
			.rpc_ret:
		end
		ret
	end

// ============================================================================
// String Literals
// ============================================================================

srv_hex_digits:  byte "0123456789abcdef", 0
srv_s_nl:        byte "\n", 0
srv_s_null:      byte "null", 0
srv_s_empty_obj: byte "{}", 0
srv_s_arr_cls:   byte "]}", 0
srv_s_open:      byte "open", 0
srv_s_apply:     byte "apply", 0

srv_k_id:        byte "id", 0
srv_k_method:    byte "method", 0
srv_k_params:    byte "params", 0
srv_k_query:     byte "query", 0
srv_k_file:      byte "file", 0
srv_k_filter:    byte "filter", 0
srv_k_names:     byte "names", 0
srv_k_source:    byte "source", 0
srv_k_targets:   byte "targets", 0
srv_k_only:      byte "only", 0
srv_k_write:     byte "write", 0
srv_k_fixct:     byte "fix_contracts", 0
srv_k_cu:        byte "check_unemitted", 0
srv_k_stdpin:    byte "std_pin", 0
srv_k_pinsafe:   byte "pin_safe", 0
srv_k_symbol:    byte "symbol", 0
srv_k_efh:       byte "expected_file_hash", 0
srv_k_view:      byte "view", 0
srv_k_ct:        byte "contract", 0
srv_k_body:      byte "body", 0
srv_k_autofix:   byte "auto_fix", 0
srv_k_reqprf:    byte "require_proof", 0

srv_m_ping:      byte "ping", 0
srv_m_init:      byte "initialize", 0
srv_m_shut:      byte "shutdown", 0
srv_m_apisrch:   byte "api.search", 0
srv_m_apiout:    byte "api.outline", 0
srv_m_qident:    byte "query.ident", 0
srv_m_check:     byte "check", 0
srv_m_fix:       byte "fix", 0
srv_m_popen:     byte "project.open", 0
srv_m_papply:    byte "project.apply", 0

srv_m_pctx:      byte "// @project-context", 0
srv_m_pct:       byte "// @project-contract", 0
srv_m_pct_nl:    byte "// @project-contract\n", 0
srv_m_pbody:     byte "// @project-body", 0
srv_m_pbody_nl:  byte "// @project-body\n", 0

srv_v_hdr1:      byte "// @project-context (file=", 0
srv_v_hdr2:      byte ", sym=", 0
srv_v_hdr3:      byte ", hash=", 0
srv_v_pin:       byte "// pin: ", 0

srv_rpc_1:       byte "{\"jsonrpc\":\"2.0\",\"id\":", 0
srv_rpc_res:     byte ",\"result\":", 0
srv_rpc_err1:    byte ",\"error\":{\"code\":", 0
srv_rpc_err2:    byte ",\"message\":", 0
srv_rpc_end1:    byte "}\n", 0
srv_rpc_end2:    byte "}}\n", 0

srv_r_pong:      byte "{\"pong\":true}", 0
srv_r_init:      byte "{\"server\":\"sapphire\",\"version\":\"0.1.0\",\"methods\":[\"ping\",\"initialize\",\"shutdown\",\"api.search\",\"api.outline\",\"query.ident\",\"check\",\"fix\",\"project.open\",\"project.apply\"]}", 0
srv_r_shut:      byte "{\"shutdown\":true}", 0

srv_qi_open:     byte "{\"items\":[", 0
srv_qi_it1:      byte "{\"name\":", 0
srv_qi_it2:      byte ",\"ok\":", 0
srv_qi_rsn:      byte ",\"reason\":", 0
srv_s_rp_nl:     byte ")\n", 0
srv_e_write:     byte "cannot write file", 0

srv_chk_ok:      byte "{\"ok\":", 0
srv_chk_err:     byte ",\"errors\":", 0
srv_chk_vio:     byte ",\"violations\":", 0
srv_chk_unp:     byte ",\"unproven\":", 0
srv_chk_fnd:     byte ",\"findings\":", 0
srv_chk_prv:     byte ",\"proven\":", 0

srv_pj_1:        byte "{\"file\":", 0
srv_pj_sym:      byte ",\"symbol\":", 0
srv_pj_fh:       byte ",\"file_hash\":", 0
srv_pj_cs:       byte ",\"contract_span\":{\"start\":", 0
srv_pj_bs:       byte ",\"body_span\":{\"start\":", 0
srv_pj_end:      byte ",\"end\":", 0
srv_pj_line:     byte ",\"line\":", 0
srv_pj_hash:     byte ",\"hash\":", 0
srv_pj_hydro:    byte ",\"hydro\":", 0
srv_pj_ct:       byte ",\"contract\":", 0
srv_pj_bd:       byte ",\"body\":", 0
srv_pj_cal:      byte ",\"callees\":[", 0
srv_pj_cn:       byte "{\"name\":", 0
srv_pj_cin:      byte ",\"inputs\":", 0
srv_pj_ccl:      byte ",\"clobbers\":", 0
srv_pj_view:     byte ",\"view\":", 0

srv_pa_ok:       byte "{\"ok\":", 0
srv_pa_chg:      byte ",\"changed\":", 0
srv_pa_fh:       byte ",\"file_hash\":", 0
srv_pa_fix:      byte ",\"fix\":", 0
srv_pa_ef:       byte "{\"ok\":false,\"error\":\"cannot read file\"}", 0
srv_pa_esym:     byte "{\"ok\":false,\"error\":\"symbol not found\"}", 0
srv_pa_stale:    byte "{\"ok\":false,\"error\":\"stale file hash: file modified concurrently\",\"current_hash\":", 0

srv_e_parse:     byte "parse error", 0
srv_e_badreq:    byte "invalid JSON-RPC request", 0
srv_e_badpar:    byte "missing or invalid params", 0
srv_e_nometh:    byte "method not found", 0
srv_e_read:      byte "cannot read file", 0
srv_e_nosym:     byte "symbol or file not found", 0
srv_e_nosym_nl:  byte "sapphire project: symbol or file not found\n", 0
srv_p_usage:     byte "usage: sapphire project <open|apply> <file.asm> <sym> [--target <abi,...>] [--write] [--fix-contracts] [--json]\n", 0
align 4
