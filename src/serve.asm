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
	diag_cache: u64     // +40 lazily mmapped 16-slot ServeDiagEntry array (or 0)
	diag_seq:   u64     // +48 monotonic LRU access sequence
end
assert ServeCtx.SIZE == 56

SERVE_DIAG_SLOTS    = 16
SERVE_DIAG_RESP_MAX = 256
SERVE_DIAG_MMAP_SZ  = 8192

struct ServeDiagKey, layout=c
	flags:     u64
	path_hash: u8[32]
	file_hash: u8[32]
	tgt_hash:  u8[32]
	only_hash: u8[32]
end
assert ServeDiagKey.SIZE == 136

struct ServeDiagEntry, layout=c
	valid:        u64
	lru_seq:      u64
	flags:        u64
	resp_len:     u64
	dep_blob_ptr: u64
	dep_blob_len: u64
	path_hash:    u8[32]
	file_hash:    u8[32]
	tgt_hash:     u8[32]
	only_hash:    u8[32]
	resp_buf:     u8[256]
end
assert ServeDiagEntry.SIZE == 432
assert SERVE_DIAG_SLOTS * ServeDiagEntry.SIZE <= SERVE_DIAG_MMAP_SZ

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

contract _js_parse_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _serve_join_csv
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_u64_to_cstr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_prove
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _js_parse_str_arr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _js_val_to_cstr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_validate_targets
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_trim_nl
	inputs    state
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _serve_emit_mcp_result
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_api
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_query
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_hash_cstr_arr
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_read_check_source
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_verify_hydro_file
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_has_external_deps
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _serve_diag_lookup
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_diag_store
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_check
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_fix
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_project_open
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_project_apply
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_scaffold
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _op_plan
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _serve_exec_tool
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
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
// _js_parse_u64(arg0=val_start, arg1=val_end) -> ret0=val, ret1=ok(0/1)
_js_parse_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, p @ abi.arg3, endp @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		assert_distinct r0, r1
		p = a0
		endp = a1
		if p == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if p >=u endp then
			r0 = 0
			r1 = 0
			ret
		end
		// Optional surrounding quotes
		t0:32 = mem8[p]
		if t0:32 == '"' then
			p += 1
			if p >=u endp then
				r0 = 0
				r1 = 0
				ret
			end
		end
		r0 = 0
		r1 = 0
		.jpu_lp:
		if p >=u endp then
			ret
		end
		t0:32 = mem8[p]
		if t0:32 == '"' then
			ret
		end
		if t0:32 <u '0' then
			r0 = 0
			r1 = 0
			ret
		end
		if t0:32 >u '9' then
			r0 = 0
			r1 = 0
			ret
		end
		t0 -= '0'
		movi @t1, 0x1999999999999999
		if r0 >u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		if r0 == t1 then
			if t0 >u 5 then
				r0 = 0
				r1 = 0
				ret
			end
		end
		t1 = r0
		r0 <<= 3
		t1 <<= 1
		r0 += t1
		r0 += t0
		r1 = 1
		p += 1
		goto .jpu_lp
	end

align 4
// _serve_join_csv(arg0=cstr* arr, arg1=count) -> ret0=comma-joined cstr (or 0)
_serve_join_csv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let arr @ abi.s0, cnt @ abi.s1, tot @ abi.s2, idx @ abi.s3, dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(outp: u64), align 16
			arr = a0
			cnt = a1
			if arr == 0 then
				r0 = 0
				goto .sjc_ret
			end
			if cnt == 0 then
				r0 = 0
				goto .sjc_ret
			end
			if cnt == 1 then
				r0 = mem64[arr]
				goto .sjc_ret
			end
			tot = 0
			idx = 0
			while idx <u cnt do
				a0 = mem64[arr + idx * 8]
				invoke sys.strlen
				tot += r0
				if idx >u 0 then
					tot += 1
				end
				idx += 1
			end
			a0 = tot
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.outp] = r0
			dst = r0
			idx = 0
			while idx <u cnt do
				if idx >u 0 then
					t0 = ','
					mem8[dst] = t0:32
					dst += 1
				end
				t1 = mem64[arr + idx * 8]
				.sjc_cp:
				t0:32 = mem8[t1]
				if t0:32 ~= 0 then
					mem8[dst] = t0:32
					dst += 1
					t1 += 1
					goto .sjc_cp
				end
				idx += 1
			end
			t0 = 0
			mem8[dst] = t0:32
			r0 = mem64[stack + frame.outp]
			.sjc_ret:
		end
		ret
	end

align 4
// _serve_u64_to_cstr(arg0=val) -> ret0=decimal cstr
_serve_u64_to_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let v @ abi.s0, sv_len @ abi.s1, sv_out @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			v = a0
			sv_len = mem64[state + sapphire.ST_OUT_LEN]
			a0 = v
			invoke sys.out_dec
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			t1 = t0
			t1 -= sv_len
			sv_out = mem64[state + sapphire.ST_OUT_BUF]
			a0 = sv_out
			a0 += sv_len
			a1 = t1
			invoke sys.strndup
			mem64[state + sapphire.ST_OUT_LEN] = sv_len
		end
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

align 4
// _js_val_to_cstr(arg0=val_start, arg1=val_end) -> ret0=cstr (0 if missing/invalid)
// Accepts either a JSON string or a JSON integer (e.g. 42 or "42").
_js_val_to_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, endp @ abi.s1, dst @ abi.s2, n @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = 0
				goto .jvc_ret
			end
			endp = a1
			invoke _js_skip_ws
			p = r0
			if p >=u endp then
				r0 = 0
				goto .jvc_ret
			end
			t0:32 = mem8[p]
			if t0:32 == '"' then
				a0 = p
				a1 = endp
				invoke _js_decode_str
				goto .jvc_ret
			end
			// Trim trailing whitespace from primitive slice
			while endp >u p do
				t0 = endp
				t0 -= 1
				t1:32 = mem8[t0]
				if t1:32 == ' ' then
					endp = t0
				elseif t1:32 == 9 then
					endp = t0
				elseif t1:32 == 10 then
					endp = t0
				elseif t1:32 == 13 then
					endp = t0
				else
					break
				end
			end
			n = endp
			n -= p
			if n == 0 then
				r0 = 0
				goto .jvc_ret
			end
			// Verify integer syntax: optional leading '-', then 1+ ASCII digits
			t0 = 0
			t1:32 = mem8[p]
			if t1:32 == '-' then
				t0 = 1
				if n <=u 1 then
					r0 = 0
					goto .jvc_ret
				end
			end
			while t0 <u n do
				t1:32 = mem8[p + t0]
				if t1:32 <u '0' then
					r0 = 0
					goto .jvc_ret
				end
				if t1:32 >u '9' then
					r0 = 0
					goto .jvc_ret
				end
				t0 += 1
			end
			a0 = n
			a0 += 1
			invoke sys.alloc
			dst = r0
			t0 = 0
			while t0 <u n do
				t1:32 = mem8[p + t0]
				mem8[dst + t0] = t1:32
				t0 += 1
			end
			t1 = 0
			mem8[dst + n] = t1:32
			r0 = dst
			.jvc_ret:
		end
		ret
	end

align 4
// _serve_validate_targets(arg0=cstr* arr, arg1=cnt) -> ret0=1(all valid)/0(invalid)
_serve_validate_targets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let arr @ abi.s0, cnt @ abi.s1, idx @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			arr = a0
			cnt = a1
			idx = 0
			while idx <u cnt do
				a0 = mem64[arr + idx * 8]
				invoke cli.parse_target
				if r0 == 0 then
					r0 = 0
					goto .svt_ret
				end
				idx += 1
			end
			r0 = 1
			.svt_ret:
		end
		ret
	end

align 4
// _serve_trim_nl() — trims trailing '\n' / '\r' from ST_OUT_BUF
_serve_trim_nl:
	do
		let t0 @ abi.t0, t1 @ abi.t1
		.stnl_lp:
		t0 = mem64[state + sapphire.ST_OUT_LEN]
		if t0 == 0 then
			ret
		end
		t0 -= 1
		t1 = mem64[state + sapphire.ST_OUT_BUF]
		t1:32 = mem8[t1 + t0]
		if t1:32 == 10 then
			mem64[state + sapphire.ST_OUT_LEN] = t0
			goto .stnl_lp
		elseif t1:32 == 13 then
			mem64[state + sapphire.ST_OUT_LEN] = t0
			goto .stnl_lp
		end
		ret
	end

align 4
// _serve_emit_mcp_result(arg0=ids, arg1=ide, arg2=payload_ptr, arg3=payload_len, arg4=is_err)
_serve_emit_mcp_result:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ids @ abi.s0, ide @ abi.s1, pptr @ abi.s2, plen @ abi.s3, is_e @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ids = a0
			ide = a1
			pptr = a2
			plen = a3
			is_e = a4
			a0 = ids
			a1 = ide
			invoke _rpc_ok_prefix
			addr.near @a0, srv_mcp_tc1
			invoke sys.out_cstr
			a0 = pptr
			a1 = plen
			invoke sys.out_json_str
			if is_e ~= 0 then
				addr.near @a0, srv_mcp_tc_err
			else
				addr.near @a0, srv_mcp_tc_ok
			end
			invoke sys.out_cstr
		end
		ret
	end

// ============================================================================
// Bidirectional Projection Engine (`project.open` & `project.apply`)
// ============================================================================

align 4
// _proj_find_item(arg0=ApiList*, arg1=sym_cstr) -> ret0=ApiItem* or 0
// Prefer exact declaration names, then match assembly aggregate headers.
_proj_find_item:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lst @ abi.s0, sym @ abi.s1, idx @ abi.s2, cnt @ abi.s3, it @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			lst = a0
			sym = a1
			cnt = mem64[lst + api.ApiList.len]
			// Pass 1: exact contract or Hydro declaration name match
			idx = 0
			while idx <u cnt do
				it = idx
				it <<= 7
				t0 = mem64[lst + api.ApiList.items]
				it += t0
				t0 = mem64[it + api.ApiItem.kind]
				if t0 == api.ApiKind.CONTRACT then
					goto .pfi_exact
				end
				if t0 >=u api.ApiKind.FUNCTION then
					.pfi_exact:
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
			a3 = fpath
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

			a0 = mem64[it + api.ApiItem.kind]
			a1 = mem64[it + api.ApiItem.extra]
			a2 = 1
			invoke api._emit_signature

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
			invoke hydro_paths.ends_with_hydro
			if r0 ~= 0 then
				addr.near @a0, srv_pa_hydro
				invoke sys.out_cstr
				r0 = 1
				goto .pae_ret
			end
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
			a3 = mem64[req + ProjApplyReq.file_path]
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
			invoke api.build_std_api_index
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
				a0 = t0
				a1 = 1
				invoke api._emit_kind
				addr.near @a0, api.api_j_name
				invoke sys.out_cstr
				a0 = mem64[stack + frame.rname]
				invoke sys.out_json_cstr
				addr.near @a0, api.api_j_line
				invoke sys.out_cstr
				a0 = mem64[stack + frame.rline]
				invoke sys.out_dec
				a0 = mem64[stack + frame.rkind]
				a1 = mem64[stack + frame.rextra]
				a2 = 1
				invoke api._emit_signature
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

// ============================================================================
// Unified Operation Handlers (Shared by Raw JSON-RPC 2.0 & MCP tools/call)
// Contract: write compact single-line JSON into ST_OUT_BUF[0..ST_OUT_LEN],
//           return ret0=0 (ok), ret0=-32602 (bad params), or ret0<0 (err code), ret1=err_cstr.
// ============================================================================

align 4
// _op_api(arg0=ServeCtx*, arg1=ps, arg2=pe) -> ret0=code, ret1=err_cstr
_op_api:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, ps @ abi.s1, pe @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(q_one: u64, q_arr: u64, q_cnt: u64, f_one: u64, f_arr: u64, f_cnt: u64, flt: u64, obuf: u64, olen: u64, ocap: u64, tmp_p: u64, tmp_l: u64, resolved: u64, lst: u8[api.ApiList.SIZE]), align 16
			sctx = a0
			ps = a1
			pe = a2

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_queries
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_parse_str_arr
			mem64[stack + frame.q_arr] = r0
			mem64[stack + frame.q_cnt] = r1

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_query
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			mem64[stack + frame.q_one] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_files
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_parse_str_arr
			mem64[stack + frame.f_arr] = r0
			mem64[stack + frame.f_cnt] = r1

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_file
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			mem64[stack + frame.f_one] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_filter
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			mem64[stack + frame.flt] = r0

			// Fast path 1: single "query" only (exact api.search schema)
			t0 = mem64[stack + frame.q_one]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.q_cnt]
				a0 = mem64[stack + frame.f_one]
				t1 |= a0
				a0 = mem64[stack + frame.f_cnt]
				t1 |= a0
				if t1 == 0 then
					t1 = 0
					mem64[state + sapphire.ST_OUT_LEN] = t1
					a0 = sctx
					a1 = t0
					invoke _serve_api_search
					r0 = 0
					r1 = 0
					goto .oa_ret
				end
			end

			// Fast path 2: single "file" only (exact api.outline schema)
			t0 = mem64[stack + frame.f_one]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.f_cnt]
				a0 = mem64[stack + frame.q_one]
				t1 |= a0
				a0 = mem64[stack + frame.q_cnt]
				t1 |= a0
				if t1 == 0 then
					a0 = t0
					addr.near @a1, fix.fix_s_dash
					invoke sys.streq
					if r0 ~= 0 then
						movi @r0, -32602
						addr.near @r1, srv_e_badpar
						goto .oa_ret
					end
					a0 = mem64[stack + frame.f_one]
					invoke api._resolve_api_path
					mem64[stack + frame.resolved] = r0
					a0 := r0
					invoke sys.read_file
					if r0 == 0 then
						movi @r0, -32001
						addr.near @r1, srv_e_read
						goto .oa_ret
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
					a3 = mem64[stack + frame.resolved]
					invoke api._scan_source
					a0 = mem64[stack + frame.f_one]
					addr_stack @a1, frame.lst
					a2 = mem64[stack + frame.flt]
					invoke api._emit_api_json
					invoke _serve_trim_nl
					r0 = 0
					r1 = 0
					goto .oa_ret
				end
			end

			// Batch / combined mode: normalize single query/file into 1-elem array if needed
			t0 = mem64[stack + frame.q_cnt]
			if t0 == 0 then
				t1 = mem64[stack + frame.q_one]
				if t1 ~= 0 then
					addr_stack @t0, frame.q_one
					mem64[stack + frame.q_arr] = t0
					t0 = 1
					mem64[stack + frame.q_cnt] = t0
				end
			end
			t0 = mem64[stack + frame.f_cnt]
			if t0 == 0 then
				t1 = mem64[stack + frame.f_one]
				if t1 ~= 0 then
					addr_stack @t0, frame.f_one
					mem64[stack + frame.f_arr] = t0
					t0 = 1
					mem64[stack + frame.f_cnt] = t0
				end
			end
			t0 = mem64[stack + frame.q_cnt]
			t1 = mem64[stack + frame.f_cnt]
			t0 |= t1
			if t0 == 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .oa_ret
			end

			t0 = 0
			mem64[stack + frame.obuf] = t0
			mem64[stack + frame.olen] = t0
			mem64[stack + frame.ocap] = t0
			addr_stack @a0, frame.obuf
			addr_stack @a1, frame.olen
			addr_stack @a2, frame.ocap
			addr.near @a3, srv_s_lbrace
			a4 = 1
			invoke fix._buf_append

			// Batch searches
			cnt = mem64[stack + frame.q_cnt]
			if cnt >u 0 then
				addr_stack @a0, frame.obuf
				addr_stack @a1, frame.olen
				addr_stack @a2, frame.ocap
				addr.near @a3, srv_j_srchs
				a4 = 12
				invoke fix._buf_append
				idx = 0
				while idx <u cnt do
					if idx ~= 0 then
						addr_stack @a0, frame.obuf
						addr_stack @a1, frame.olen
						addr_stack @a2, frame.ocap
						addr.near @a3, srv_s_comma
						a4 = 1
						invoke fix._buf_append
					end
					t0 = 0
					mem64[state + sapphire.ST_OUT_LEN] = t0
					a0 = sctx
					t1 = mem64[stack + frame.q_arr]
					a1 = mem64[t1 + idx * 8]
					invoke _serve_api_search
					addr_stack @a0, frame.obuf
					addr_stack @a1, frame.olen
					addr_stack @a2, frame.ocap
					a3 = mem64[state + sapphire.ST_OUT_BUF]
					a4 = mem64[state + sapphire.ST_OUT_LEN]
					invoke fix._buf_append
					idx += 1
				end
				addr_stack @a0, frame.obuf
				addr_stack @a1, frame.olen
				addr_stack @a2, frame.ocap
				addr.near @a3, srv_s_rbrack
				a4 = 1
				invoke fix._buf_append
			end

			// Batch outlines
			cnt = mem64[stack + frame.f_cnt]
			if cnt >u 0 then
				t0 = mem64[stack + frame.q_cnt]
				if t0 >u 0 then
					addr_stack @a0, frame.obuf
					addr_stack @a1, frame.olen
					addr_stack @a2, frame.ocap
					addr.near @a3, srv_s_comma
					a4 = 1
					invoke fix._buf_append
				end
				addr_stack @a0, frame.obuf
				addr_stack @a1, frame.olen
				addr_stack @a2, frame.ocap
				addr.near @a3, srv_j_outls
				a4 = 12
				invoke fix._buf_append
				idx = 0
				while idx <u cnt do
					t1 = mem64[stack + frame.f_arr]
					a0 = mem64[t1 + idx * 8]
					addr.near @a1, fix.fix_s_dash
					invoke sys.streq
					if r0 ~= 0 then
						movi @r0, -32602
						addr.near @r1, srv_e_badpar
						goto .oa_ret
					end
					if idx ~= 0 then
						addr_stack @a0, frame.obuf
						addr_stack @a1, frame.olen
						addr_stack @a2, frame.ocap
						addr.near @a3, srv_s_comma
						a4 = 1
						invoke fix._buf_append
					end
					t1 = mem64[stack + frame.f_arr]
					a0 = mem64[t1 + idx * 8]
					invoke api._resolve_api_path
					mem64[stack + frame.resolved] = r0
					a0 := r0
					invoke sys.read_file
					if r0 == 0 then
						t0 = 0
						mem64[state + sapphire.ST_OUT_LEN] = t0
						addr.near @a0, srv_pj_1
						invoke sys.out_cstr
						t1 = mem64[stack + frame.f_arr]
						a0 = mem64[t1 + idx * 8]
						invoke sys.out_json_cstr
						addr.near @a0, srv_j_err_rd
						invoke sys.out_cstr
					else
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
						a3 = mem64[stack + frame.resolved]
						invoke api._scan_source
						t1 = mem64[stack + frame.f_arr]
						a0 = mem64[t1 + idx * 8]
						addr_stack @a1, frame.lst
						a2 = mem64[stack + frame.flt]
						invoke api._emit_api_json
						invoke _serve_trim_nl
					end
					addr_stack @a0, frame.obuf
					addr_stack @a1, frame.olen
					addr_stack @a2, frame.ocap
					a3 = mem64[state + sapphire.ST_OUT_BUF]
					a4 = mem64[state + sapphire.ST_OUT_LEN]
					invoke fix._buf_append
					idx += 1
				end
				addr_stack @a0, frame.obuf
				addr_stack @a1, frame.olen
				addr_stack @a2, frame.ocap
				addr.near @a3, srv_s_rbrack
				a4 = 1
				invoke fix._buf_append
			end

			addr_stack @a0, frame.obuf
			addr_stack @a1, frame.olen
			addr_stack @a2, frame.ocap
			addr.near @a3, srv_s_rbrace
			a4 = 1
			invoke fix._buf_append

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			a0 = mem64[stack + frame.obuf]
			a1 = mem64[stack + frame.olen]
			invoke sys.out_bytes
			r0 = 0
			r1 = 0
			.oa_ret:
		end
		ret
	end

align 4
// _op_query(arg0=ps, arg1=pe, arg2=def_kind_or_0) -> ret0=code, ret1=err_cstr
_op_query:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ps @ abi.s0, pe @ abi.s1, kind @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arr: u64, tmp: u64, fpath: u64, sym: u64, pfx: u64, pos: u64[4], cfg: u8[cli.CFG_SIZE]), align 16
			ps = a0
			pe = a1
			kind = a2
			if kind == 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_kind
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				kind = r0
				if kind == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .oq_ret
				end
			end

			// 1. query abi (optional targets: string[], zero cap, rejects invalid targets!)
			a0 = kind
			addr.near @a1, query.q_sub_abi
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_targets
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				mem64[stack + frame.arr] = r0
				cnt = r1
				if cnt >u 0 then
					a0 := r0
					a1 = cnt
					invoke _serve_validate_targets
					if r0 == 0 then
						movi @r0, -32002
						addr.near @r1, srv_e_badtgt
						goto .oq_ret
					end
				end
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				addr.near @a0, query.q_j_abis_open
				invoke sys.out_cstr
				if cnt == 0 then
					idx = 1
					while idx <=u sapphire.ABI_COUNT do
						if idx ~= 1 then
							a0 = ','
							invoke sys.out_push_byte
						end
						a0 = idx
						a1 = 1
						invoke query._emit_one_abi
						idx += 1
					end
				else
					idx = 0
					while idx <u cnt do
						if idx ~= 0 then
							a0 = ','
							invoke sys.out_push_byte
						end
						t1 = mem64[stack + frame.arr]
						a0 = mem64[t1 + idx * 8]
						invoke query._abi_num_from_name
						if r0 == 0 then
							t1 = mem64[stack + frame.arr]
							a0 = mem64[t1 + idx * 8]
							addr.near @a1, query.q_s_aarch64
							invoke sys.streq
							if r0 ~= 0 then
								r0 = sapphire.ABI_AAPCS64
							else
								r0 = sapphire.ABI_SYSV_X64
							end
						end
						a0 := r0
						a1 = 1
						invoke query._emit_one_abi
						idx += 1
					end
				end
				addr.near @a0, srv_s_arr_cls
				invoke sys.out_cstr
				r0 = 0
				r1 = 0
				goto .oq_ret
			end

			// 2. query ident (accepts names: string[] or single name: string; returns ok + reason)
			a0 = kind
			addr.near @a1, query.q_sub_ident
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_names
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_parse_str_arr
				mem64[stack + frame.arr] = r0
				cnt = r1
				if cnt == 0 then
					a0 = ps
					a1 = pe
					addr.near @a2, srv_k_name
					invoke _js_find_key
					a0 := r0
					a1 := r1
					invoke _js_decode_str
					if r0 ~= 0 then
						mem64[stack + frame.pos] = r0
						addr_stack @t0, frame.pos
						mem64[stack + frame.arr] = t0
						cnt = 1
					end
				end
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				addr.near @a0, srv_qi_open
				invoke sys.out_cstr
				idx = 0
				while idx <u cnt do
					if idx ~= 0 then
						a0 = ','
						invoke sys.out_push_byte
					end
					t1 = mem64[stack + frame.arr]
					a0 = mem64[t1 + idx * 8]
					mem64[stack + frame.sym] = a0
					invoke query._classify_ident
					mem64[stack + frame.tmp] = r0
					addr.near @a0, srv_qi_it1
					invoke sys.out_cstr
					a0 = mem64[stack + frame.sym]
					invoke sys.out_json_cstr
					addr.near @a0, srv_qi_it2
					invoke sys.out_cstr
					t0 = mem64[stack + frame.tmp]
					if t0 == 0 then
						addr.near @a0, fix.fix_j_true
						invoke sys.out_cstr
					else
						addr.near @a0, fix.fix_j_false
						invoke sys.out_cstr
						addr.near @a0, srv_qi_rsn
						invoke sys.out_cstr
						a0 = mem64[stack + frame.tmp]
						invoke sys.out_json_cstr
					end
					a0 = '}'
					invoke sys.out_push_byte
					idx += 1
				end
				addr.near @a0, srv_s_arr_cls
				invoke sys.out_cstr
				r0 = 0
				r1 = 0
				goto .oq_ret
			end

			// 3/4/5. query symbol / state / scope — prepare clean CliCfg with CFGF_JSON | CFGF_NO_STDOUT
			addr_stack @a2, frame.cfg
			t0 = 0
			t1 = 0
			while t0 <u cli.CFG_SIZE do
				mem64[a2 + t0] = t1
				t0 += 8
			end
			movi @t0, cli.CFGF_JSON | cli.CFGF_NO_STDOUT
			mem64[a2 + cli.CFG_FLAGS] = t0
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0

			// Optional single "target"
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_target
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 ~= 0 then
				a0 := r0
				invoke cli.parse_target
				if r0 == 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_badtgt
					goto .oq_ret
				end
			end

			// Required "file" (reject "-")
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_file
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 == 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .oq_ret
			end
			mem64[stack + frame.fpath] = r0
			a0 := r0
			addr.near @a1, fix.fix_s_dash
			invoke sys.streq
			if r0 ~= 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .oq_ret
			end

			// 3. query symbol
			a0 = kind
			addr.near @a1, query.q_sub_symbol
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_symbol
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .oq_ret
				end
				addr_stack @a2, frame.pos
				mem64[a2] = kind
				t0 = mem64[stack + frame.fpath]
				mem64[a2 + 8] = t0
				mem64[a2 + 16] = r0
				addr_stack @a0, frame.cfg
				mem64[a0 + cli.CFG_POS_ARGS] = a2
				t0 = 3
				mem64[a0 + cli.CFG_POS_LEN] = t0
				invoke query._run_query_symbol
				if r0 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_nosym
					goto .oq_ret
				end
				invoke _serve_trim_nl
				r0 = 0
				r1 = 0
				goto .oq_ret
			end

			// 4. query state
			a0 = kind
			addr.near @a1, query.q_sub_state
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_line
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_val_to_cstr
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .oq_ret
				end
				addr_stack @a2, frame.pos
				mem64[a2] = kind
				t0 = mem64[stack + frame.fpath]
				mem64[a2 + 8] = t0
				mem64[a2 + 16] = r0
				addr_stack @a0, frame.cfg
				mem64[a0 + cli.CFG_POS_ARGS] = a2
				t0 = 3
				mem64[a0 + cli.CFG_POS_LEN] = t0
				invoke query._run_query_state
				if r0 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_qfail
					goto .oq_ret
				end
				invoke _serve_trim_nl
				r0 = 0
				r1 = 0
				goto .oq_ret
			end

			// 5. query scope
			a0 = kind
			addr.near @a1, query.q_sub_scope
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_line
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_val_to_cstr
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .oq_ret
				end
				mem64[stack + frame.sym] = r0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_prefix
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				mem64[stack + frame.pfx] = r0
				addr_stack @a2, frame.pos
				mem64[a2] = kind
				t0 = mem64[stack + frame.fpath]
				mem64[a2 + 8] = t0
				t0 = mem64[stack + frame.sym]
				mem64[a2 + 16] = t0
				addr_stack @a0, frame.cfg
				mem64[a0 + cli.CFG_POS_ARGS] = a2
				t0 = 3
				mem64[a0 + cli.CFG_POS_LEN] = t0
				t0 = mem64[stack + frame.pfx]
				mem64[a0 + cli.CFG_KEY] = t0
				invoke query._run_query_scope
				if r0 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_qfail
					goto .oq_ret
				end
				invoke _serve_trim_nl
				r0 = 0
				r1 = 0
				goto .oq_ret
			end

			movi @r0, -32602
			addr.near @r1, srv_e_badpar
			.oq_ret:
		end
		ret
	end

align 4
// _serve_hash_cstr_arr(arg0=arr_ptr, arg1=cnt, arg2=out_32b)
// Hashes NUL-separated strings into 32-byte BLAKE3 digest (or 32 zero bytes when cnt==0).
_serve_hash_cstr_arr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let arr @ abi.s0, cnt @ abi.s1, out @ abi.s2, buf @ abi.s3, tot @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64, pos: u64), align 16
			arr = a0
			cnt = a1
			out = a2
			if arr == 0 then
				goto .shca_zero
			end
			if cnt == 0 then
				goto .shca_zero
			end
			tot = 0
			t0 = 0
			mem64[stack + frame.idx] = t0
			while t0 <u cnt do
				a0 = mem64[arr + t0 * 8]
				invoke sys.strlen
				tot += r0
				tot += 1
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
			end
			a0 = tot
			invoke sys.alloc
			buf = r0
			t0 = 0
			mem64[stack + frame.idx] = t0
			mem64[stack + frame.pos] = t0
			while t0 <u cnt do
				a1 = mem64[arr + t0 * 8]
				a2 = mem64[stack + frame.pos]
				.shca_cp:
				t1:32 = mem8[a1]
				mem8[buf + a2] = t1:32
				a2 += 1
				a1 += 1
				if t1:32 ~= 0 then
					goto .shca_cp
				end
				mem64[stack + frame.pos] = a2
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
			end
			a0 = buf
			a1 = tot
			a2 = out
			a3 = 32
			invoke blake3.hash
			goto .shca_ret

			.shca_zero:
			t0 = 0
			t1 = 0
			while t0 <u 32 do
				mem64[out + t0] = t1
				t0 += 8
			end
			.shca_ret:
		end
		ret
	end

align 4
// Read a check source file. For .hydro roots:
// - In direct/direct_strict modes, verify existence and return (canon_path, 0)
//   so callers invoke _serve_verify_hydro_file -> core_emit.assemble_file(canon_path)
//   directly without synthesizing assembly text or quoting paths.
_serve_read_check_source:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, path @ abi.s0
		frame save abi.lr, abi.s0, align 16
			path = a0
			invoke hydro_paths.ends_with_hydro
			if r0 == 0 then
				a0 = path
				invoke sys.read_file
			else
				a0 = path
				invoke sys.file_exists
				if r0 ~= 0 then
					a0 = path
					invoke sys.canon_path
				end
				r1 = 0
			end
		end
		ret
	end

align 4
// _serve_verify_hydro_file(arg0=FixReq*, arg1=canon_hydro_path, arg2=FixVerifyRes*)
// Verifies a .hydro root across all targets by passing canon_hydro_path directly to
// core_emit.assemble_file (which routes through parse_include_ex(PIA_IS_ROOT=1) ->
// direct_lower.lower_hydro_root with zero synthetic assembly text).
_serve_verify_hydro_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let req @ abi.s0, hpath @ abi.s1, out @ abi.s2, slen @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(snap: u8[sapphire.ST_SIZE], ti: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64, has_err_diag: u64, has_err_file: u64, err_file_buf: u8[256], err_msg_buf: u8[256], neg_buf: u64, neg_len: u64, neg_cap: u64, neg_old_cap: u64, neg_idx: u64, neg_ptr: u64), align 16
			req = a0
			hpath = a1
			out = a2

			// Zero FixVerifyRes, diagnostic capture flags, and merged negative-probe buffer
			t0 = 0
			t1 = 0
			mem64[stack + frame.has_err_diag] = t0
			mem64[stack + frame.has_err_file] = t0
			mem64[stack + frame.neg_buf] = t0
			mem64[stack + frame.neg_len] = t0
			mem64[stack + frame.neg_cap] = t0
			while t0 <u fix.FixVerifyRes.SIZE do
				mem64[out + t0] = t1
				t0 += 8
			end
			t0 = 1
			mem64[out + fix.FixVerifyRes.ok_all] = t0

			// Snapshot caller State once
			addr_stack @a1, frame.snap
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[state + t0]
				mem64[a1 + t0] = t1
				t0 += 8
			end

			t0 = 0
			mem64[stack + frame.ti] = t0

			.svhf_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[req + fix.FixReq.ntargets]
			if t0 >=u t1 then
				goto .svhf_done
			end

			// Restore clean per-target State from snapshot, keeping ST_OUT_MMAP live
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

			// Fresh per-trial slab chain & transient per-assembly state
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[state + sapphire.ST_SLAB_HEAD] = t0
			mem64[state + sapphire.ST_ARENA_CUR] = t0
			mem64[state + sapphire.ST_ARENA_END] = t0
			mem64[state + sapphire.ST_ERR_COUNT] = t0
			mem64[state + sapphire.ST_ADV_CTX_OUT] = t0
			mem64[state + sapphire.ST_INTERN_TBL] = t0
			mem64[state + sapphire.ST_MOD_ALIAS_HT] = t0
			mem64[state + sapphire.ST_MOD_ALIAS_MASK] = t0
			mem64[state + sapphire.ST_MOD_ALIAS_CNT] = t0
			mem64[state + sapphire.ST_CT_HT] = t0
			mem64[state + sapphire.ST_CT_HT_MASK] = t0
			mem64[state + sapphire.ST_SYM_HT_MASK] = t0
			mem64[state + sapphire.ST_LOC_HT_MASK] = t0
			mem64[state + sapphire.ST_SYM_HT_CNT] = t0
			mem64[state + sapphire.ST_LOC_HT_CNT] = t0
			mem64[state + sapphire.ST_OPT_APPLIED] = t0
			mem64[state + sapphire.ST_PROVE_CLAUSES] = t0
			mem64[state + sapphire.ST_PROVE_CLAUSE_LEN] = t0
			mem64[state + sapphire.ST_PROVE_CLAUSE_CAP] = t0
			mem64[state + sapphire.ST_NEG_PROBES] = t0
			mem64[state + sapphire.ST_NEG_PROBE_LEN] = t0
			mem64[state + sapphire.ST_NEG_PROBE_CAP] = t0
			mem64[state + sapphire.ST_PROVE_ANNOTS] = t0
			mem64[state + sapphire.ST_PROVE_ANNOT_LEN] = t0
			mem64[state + sapphire.ST_PROVE_ANNOT_CAP] = t0
			mem64[state + sapphire.ST_DLLEXPORT] = t0
			mem64[state + sapphire.ST_DO_SCRATCH] = t0
			mem64[state + sapphire.ST_DO_SCRATCH_CAP] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH_CAP] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH1] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH1_CAP] = t0
			mem64[state + sapphire.ST_PCHKS] = t0
			mem64[state + sapphire.ST_PCHK_LEN] = t0
			mem64[state + sapphire.ST_PCHK_CAP] = t0
			mem64[state + sapphire.ST_AL_CLOBS] = t0
			mem64[state + sapphire.ST_AL_CLOB_LEN] = t0
			mem64[state + sapphire.ST_DFG_HLOCS] = t0
			mem64[state + sapphire.ST_DFG_HLOC_LEN] = t0
			mem64[state + sapphire.ST_DFG_HLOC_CAP] = t0
			mem64[state + sapphire.ST_DFG_HLOCALS] = t0
			mem64[state + sapphire.ST_DFG_HLOCAL_LEN] = t0
			mem64[state + sapphire.ST_DFG_HLOCAL_CAP] = t0
			mem64[state + sapphire.ST_LAST_ERR_FILE] = t0
			mem64[state + sapphire.ST_LAST_ERR_LINE] = t0
			mem64[state + sapphire.ST_LAST_ERR_MSG] = t0
			mem64[state + sapphire.ST_STDIN_BUF] = t0
			mem64[state + sapphire.ST_STDIN_LEN] = t0
			mem64[state + sapphire.ST_MOD_IFACES] = t0
			mem64[state + sapphire.ST_MOD_IFACE_LEN] = t0
			mem64[state + sapphire.ST_MOD_IFACE_CAP] = t0
			mem64[state + sapphire.ST_IR_PLANS] = t0
			mem64[state + sapphire.ST_IR_PLAN_LEN] = t0
			mem64[state + sapphire.ST_IR_PLAN_CAP] = t0

			t0 = mem64[req + fix.FixReq.base_dir]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_BASE_DIR] = t0
			end
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			mem64[state + sapphire.ST_COLLECT_ADV] = t0

			// Configure advise flags for this trial
			t0 = sapphire.ADVF_STRICT | sapphire.ADVF_CONTRACTS | sapphire.ADVF_LINT | sapphire.ADVF_FMT
			t1 = mem64[req + fix.FixReq.flags]
			a0 = t1
			a0 &= fix.FIXF_CHECK_UNEMIT
			if a0 ~= 0 then
				movi @a1, sapphire.ADVF_CHECK_UNEMITTED
				t0 |= a1
			end
			a0 = t1
			a0 &= fix.FIXF_STD_PIN
			if a0 ~= 0 then
				movi @a1, sapphire.ADVF_STD_PIN
				t0 |= a1
			end
			a0 = t1
			a0 &= fix.FIXF_PIN_SAFE
			if a0 ~= 0 then
				movi @a1, sapphire.ADVF_PIN_SAFE
				t0 |= a1
			end
			mem64[state + sapphire.ST_ADV_FLAGS] = t0

			// Select target[ti]
			t0 = mem64[stack + frame.ti]
			t1 = mem64[req + fix.FixReq.targets_ptr]
			a0 = mem64[t1 + t0 * 8]
			invoke cli.parse_target
			if r0 == 0 then
				t1 = mem64[out + fix.FixVerifyRes.errs]
				t1 += 1
				mem64[out + fix.FixVerifyRes.errs] = t1
				t0 = 0
				mem64[out + fix.FixVerifyRes.ok_all] = t0
				goto .svhf_cleanup
			end

			// Assemble the canonical .hydro root directly (no synthetic wrapper)
			a0 = hpath
			invoke core_emit.assemble_file
			if r0 == 0 then
				t0 = mem64[stack + frame.has_err_diag]
				if t0 == 0 then
					a4 = mem64[state + sapphire.ST_LAST_ERR_MSG]
					if a4 ~= 0 then
						t0 = 1
						mem64[stack + frame.has_err_diag] = t0
						t0 = mem64[state + sapphire.ST_LAST_ERR_LINE]
						mem64[out + fix.FixVerifyRes.err_line] = t0
						addr_stack @a5, frame.err_msg_buf
						t0 = 0
						while t0 <u 255 do
							t1:32 = mem8[a4 + t0]
							mem8[a5 + t0] = t1:32
							if t1:32 == 0 then
								break
							end
							t0 += 1
						end
						t1 = 0
						mem8[a5 + t0] = t1:32
						a4 = mem64[state + sapphire.ST_LAST_ERR_FILE]
						if a4 ~= 0 then
							t0 = 1
							mem64[stack + frame.has_err_file] = t0
							addr_stack @a5, frame.err_file_buf
							t0 = 0
							while t0 <u 255 do
								t1:32 = mem8[a4 + t0]
								mem8[a5 + t0] = t1:32
								if t1:32 == 0 then
									break
								end
								t0 += 1
							end
							t1 = 0
							mem8[a5 + t0] = t1:32
						end
					end
				end
				t0 = mem64[state + sapphire.ST_ERR_COUNT]
				if t0 == 0 then
					t0 = 1
				end
				t1 = mem64[out + fix.FixVerifyRes.errs]
				t1 += t0
				mem64[out + fix.FixVerifyRes.errs] = t1
				t0 = 0
				mem64[out + fix.FixVerifyRes.ok_all] = t0
				goto .svhf_cleanup
			end

			invoke advise.run_advise
			a2 = mem64[state + sapphire.ST_ADV_CTX_OUT]
			if a2 ~= 0 then
				t0 = mem64[a2 + advise.AC_CT_VIOL]
				t1 = mem64[out + fix.FixVerifyRes.viols]
				t1 += t0
				mem64[out + fix.FixVerifyRes.viols] = t1
				t0 = mem64[a2 + advise.AC_CT_UNPROV]
				t1 = mem64[out + fix.FixVerifyRes.unprov]
				t1 += t0
				mem64[out + fix.FixVerifyRes.unprov] = t1
				t0 = mem64[a2 + advise.AC_FIND_LEN]
				t1 = mem64[out + fix.FixVerifyRes.findings]
				t1 += t0
				mem64[out + fix.FixVerifyRes.findings] = t1
				t0 = mem64[a2 + advise.AC_CT_PROVEN]
				t1 = mem64[out + fix.FixVerifyRes.proven]
				t1 += t0
				mem64[out + fix.FixVerifyRes.proven] = t1
			end

			.svhf_cleanup:
			// Preserve this target's negative probes outside the compilation arena
			// before storage.release_compilation frees the trial slabs.
			t0 = 0
			mem64[stack + frame.neg_idx] = t0
			.svhf_neg_lp:
			t0 = mem64[stack + frame.neg_idx]
			t1 = mem64[state + sapphire.ST_NEG_PROBE_LEN]
			if t0 >=u t1 then
				goto .svhf_neg_done
			end
			a4 = mem64[state + sapphire.ST_NEG_PROBES]
			a0 = mem64[a4 + t0 * 8]
			if a0 == 0 then
				goto .svhf_neg_next
			end
			mem64[stack + frame.neg_ptr] = a0
			invoke sys.strlen
			slen = r0
			a1 = mem64[stack + frame.neg_len]
			a1 += slen
			a1 += 1
			a2 = mem64[stack + frame.neg_cap]
			if a1 >u a2 then
				mem64[stack + frame.neg_old_cap] = a2
				if a2 == 0 then
					movi @a2, 65536
				end
				while a2 <u a1 do
					a2 <<= 1
				end
				mem64[stack + frame.neg_cap] = a2
				a0 := a2
				invoke sys.mmap_anon
				a4 := r0
				a5 = mem64[stack + frame.neg_buf]
				mem64[stack + frame.neg_buf] = a4
				if a5 ~= 0 then
					a2 = mem64[stack + frame.neg_len]
					t0 = 0
					while t0 <u a2 do
						t1:32 = mem8[a5 + t0]
						mem8[a4 + t0] = t1:32
						t0 += 1
					end
					a0 = a5
					a1 = mem64[stack + frame.neg_old_cap]
					invoke sys.munmap_anon
				end
			end
			a4 = mem64[stack + frame.neg_buf]
			a5 = mem64[stack + frame.neg_len]
			a4 += a5
			a3 = mem64[stack + frame.neg_ptr]
			t0 = 0
			while t0 <=u slen do
				t1:32 = mem8[a3 + t0]
				mem8[a4 + t0] = t1:32
				t0 += 1
			end
			a5 += slen
			a5 += 1
			mem64[stack + frame.neg_len] = a5
			.svhf_neg_next:
			t0 = mem64[stack + frame.neg_idx]
			t0 += 1
			mem64[stack + frame.neg_idx] = t0
			goto .svhf_neg_lp
			.svhf_neg_done:

			invoke storage.release_compilation

			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .svhf_lp

			.svhf_done:
			// Restore caller State cleanly, preserving live ST_OUT_BUF/CAP/MMAP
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

			// Re-register merged negative probes from all checked targets into caller State
			// so frag_cache.capture_dep_blob records target overrides for every target.
			t0 = 0
			mem64[state + sapphire.ST_NEG_PROBES] = t0
			mem64[state + sapphire.ST_NEG_PROBE_LEN] = t0
			mem64[state + sapphire.ST_NEG_PROBE_CAP] = t0
			t0 = mem64[stack + frame.neg_buf]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.neg_idx] = t0
				.svhf_rereg_lp:
				t0 = mem64[stack + frame.neg_idx]
				t1 = mem64[stack + frame.neg_len]
				if t0 >=u t1 then
					goto .svhf_rereg_done
				end
				a0 = mem64[stack + frame.neg_buf]
				a0 += t0
				mem64[stack + frame.neg_ptr] = a0
				invoke frag_cache.record_neg_probe
				a0 = mem64[stack + frame.neg_ptr]
				invoke sys.strlen
				t0 = mem64[stack + frame.neg_idx]
				t0 += r0
				t0 += 1
				mem64[stack + frame.neg_idx] = t0
				goto .svhf_rereg_lp
				.svhf_rereg_done:
				a0 = mem64[stack + frame.neg_buf]
				a1 = mem64[stack + frame.neg_cap]
				invoke sys.munmap_anon
			end

			// Copy captured diagnostic strings into caller arena (safe after release_compilation)
			t0 = mem64[stack + frame.has_err_diag]
			if t0 ~= 0 then
				addr_stack @a0, frame.err_msg_buf
				invoke sys.strlen
				slen = r0
				a0 = slen
				a0 += 1
				invoke sys.alloc
				addr_stack @a4, frame.err_msg_buf
				t0 = 0
				while t0 <u slen do
					t1:32 = mem8[a4 + t0]
					mem8[r0 + t0] = t1:32
					t0 += 1
				end
				t1 = 0
				mem8[r0 + slen] = t1:32
				mem64[out + fix.FixVerifyRes.err_msg] = r0
				t0 = mem64[stack + frame.has_err_file]
				if t0 ~= 0 then
					addr_stack @a0, frame.err_file_buf
					invoke sys.strlen
					slen = r0
					a0 = slen
					a0 += 1
					invoke sys.alloc
					addr_stack @a4, frame.err_file_buf
					t0 = 0
					while t0 <u slen do
						t1:32 = mem8[a4 + t0]
						mem8[r0 + t0] = t1:32
						t0 += 1
					end
					t1 = 0
					mem8[r0 + slen] = t1:32
					mem64[out + fix.FixVerifyRes.err_file] = r0
				end
			end
		end
		ret
	end

align 4
// _serve_has_external_deps(source, length, path) -> 1 for Hydro or possible file directives
_serve_has_external_deps:
	do
		let source @ abi.arg0, remaining @ abi.arg1, path @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		// Scan anywhere, including after labels and comments. A false positive
		// only skips caching; missing a dependency can return stale diagnostics.
		while remaining >=u 4 do
			t0:32 = mem8[source]
			t0 |= 32
			if t0 == 'i' then
				t0:32 = mem32[source]
				movi @t1, 0x20202020
				t0 |= t1
				movi @t1, 0x6f706d69 // impo
				if t0 == t1 then
					r0 = 1
					ret
				end
				movi @t1, 0x6c636e69 // incl
				if t0 == t1 then
					r0 = 1
					ret
				end
				movi @t1, 0x62636e69 // incb
				if t0 == t1 then
					r0 = 1
					ret
				end
			end
			source += 1
			remaining -= 1
		end
		source = path
		tail_invoke hydro_paths.ends_with_hydro
	end

align 4
// _serve_diag_lookup(arg0=ServeCtx*, arg1=ServeDiagKey*) -> ret0=ServeDiagEntry* or 0
_serve_diag_lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, key @ abi.s1, base @ abi.s2, idx @ abi.s3, ent @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sctx = a0
			key = a1
			base = mem64[sctx + ServeCtx.diag_cache]
			if base == 0 then
				r0 = 0
				goto .sdl_ret
			end
			idx = 0
			while idx <u SERVE_DIAG_SLOTS do
				ent = idx
				t0 = ServeDiagEntry.SIZE
				ent *= t0
				ent += base
				t0 = mem64[ent + ServeDiagEntry.valid]
				if t0 ~= 0 then
					t0 = mem64[ent + ServeDiagEntry.flags]
					t1 = mem64[key + ServeDiagKey.flags]
					if t0 == t1 then
						a0 = ent
						a0 += ServeDiagEntry.path_hash
						a1 = key
						a1 += ServeDiagKey.path_hash
						a2 = 0
						a3 = 1
						while a2 <u 128 do
							t0 = mem64[a0 + a2]
							t1 = mem64[a1 + a2]
							if t0 ~= t1 then
								a3 = 0
								break
							end
							a2 += 8
						end
						if a3 ~= 0 then
							t0 = mem64[ent + ServeDiagEntry.dep_blob_len]
							if t0 ~= 0 then
								a0 = mem64[ent + ServeDiagEntry.dep_blob_ptr]
								a1 = t0
								invoke frag_cache.validate_dep_blob
								if r0 == 0 then
									t0 = 0
									mem64[ent + ServeDiagEntry.valid] = t0
									a0 = mem64[ent + ServeDiagEntry.dep_blob_ptr]
									a1 = mem64[ent + ServeDiagEntry.dep_blob_len]
									if a0 ~= 0 then
										invoke sys.munmap_anon
									end
									t0 = 0
									mem64[ent + ServeDiagEntry.dep_blob_ptr] = t0
									mem64[ent + ServeDiagEntry.dep_blob_len] = t0
									r0 = 0
									goto .sdl_ret
								end
							end
							t0 = mem64[sctx + ServeCtx.diag_seq]
							t0 += 1
							mem64[sctx + ServeCtx.diag_seq] = t0
							mem64[ent + ServeDiagEntry.lru_seq] = t0
							r0 = ent
							goto .sdl_ret
						end
					end
				end
				idx += 1
			end
			r0 = 0
			.sdl_ret:
		end
		ret
	end

align 4
// _serve_diag_store(arg0=ServeCtx*, arg1=ServeDiagKey*, arg2=resp_ptr, arg3=resp_len, arg4=dep_blob_ptr, arg5=dep_blob_len)
_serve_diag_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, key @ abi.s1, rptr @ abi.s2, rlen @ abi.s3, base @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(best_ent: u64, best_seq: u64, dptr: u64, dlen: u64), align 16
			sctx = a0
			key = a1
			rptr = a2
			rlen = a3
			mem64[stack + frame.dptr] = a4
			mem64[stack + frame.dlen] = a5
			if rlen >u SERVE_DIAG_RESP_MAX then
				goto .sds_ret
			end
			base = mem64[sctx + ServeCtx.diag_cache]
			if base == 0 then
				movi @a0, SERVE_DIAG_MMAP_SZ
				invoke sys.mmap_anon
				if r0 == 0 then
					goto .sds_ret
				end
				base = r0
				mem64[sctx + ServeCtx.diag_cache] = base
			end

			// Find empty slot or oldest LRU slot
			mem64[stack + frame.best_ent] = base
			t0 = -1
			mem64[stack + frame.best_seq] = t0
			a0 = 0
			while a0 <u SERVE_DIAG_SLOTS do
				a1 = a0
				t0 = ServeDiagEntry.SIZE
				a1 *= t0
				a1 += base
				t0 = mem64[a1 + ServeDiagEntry.valid]
				if t0 == 0 then
					mem64[stack + frame.best_ent] = a1
					break
				end
				t0 = mem64[a1 + ServeDiagEntry.lru_seq]
				t1 = mem64[stack + frame.best_seq]
				if t0 <u t1 then
					mem64[stack + frame.best_seq] = t0
					mem64[stack + frame.best_ent] = a1
				end
				a0 += 1
			end

			// Release any previously owned dep_blob on evicted slot
			a1 = mem64[stack + frame.best_ent]
			a0 = mem64[a1 + ServeDiagEntry.dep_blob_ptr]
			t0 = mem64[a1 + ServeDiagEntry.dep_blob_len]
			if a0 ~= 0 then
				a1 = t0
				invoke sys.munmap_anon
			end
			a1 = mem64[stack + frame.best_ent]
			t0 = 0
			mem64[a1 + ServeDiagEntry.dep_blob_ptr] = t0
			mem64[a1 + ServeDiagEntry.dep_blob_len] = t0

			// Copy dep_blob into slot-owned mmap_anon buffer (survives per-RPC arena release)
			a0 = mem64[stack + frame.dlen]
			if a0 ~= 0 then
				t0 = mem64[stack + frame.dptr]
				if t0 ~= 0 then
					invoke sys.mmap_anon
					if r0 == 0 then
						goto .sds_ret
					end
					a1 = mem64[stack + frame.best_ent]
					mem64[a1 + ServeDiagEntry.dep_blob_ptr] = r0
					t1 = mem64[stack + frame.dlen]
					mem64[a1 + ServeDiagEntry.dep_blob_len] = t1
					a3 = r0
					a2 = mem64[stack + frame.dptr]
					a0 = 0
					while a0 <u t1 do
						t0:32 = mem8[a2 + a0]
						mem8[a3 + a0] = t0:32
						a0 += 1
					end
				end
			end

			a1 = mem64[stack + frame.best_ent]
			t0 = mem64[key + ServeDiagKey.flags]
			mem64[a1 + ServeDiagEntry.flags] = t0
			mem64[a1 + ServeDiagEntry.resp_len] = rlen

			// Copy 128 bytes of hashes
			a2 = a1
			a2 += ServeDiagEntry.path_hash
			a3 = key
			a3 += ServeDiagKey.path_hash
			a0 = 0
			while a0 <u 128 do
				t0 = mem64[a3 + a0]
				mem64[a2 + a0] = t0
				a0 += 8
			end

			// Copy JSON response bytes
			a2 = a1
			a2 += ServeDiagEntry.resp_buf
			a0 = 0
			while a0 <u rlen do
				t0:32 = mem8[rptr + a0]
				mem8[a2 + a0] = t0:32
				a0 += 1
			end

			t0 = mem64[sctx + ServeCtx.diag_seq]
			t0 += 1
			mem64[sctx + ServeCtx.diag_seq] = t0
			mem64[a1 + ServeDiagEntry.lru_seq] = t0
			t0 = 1
			mem64[a1 + ServeDiagEntry.valid] = t0
			.sds_ret:
		end
		ret
	end

align 4
// _op_prove(arg0=ServeCtx*, arg1=ps, arg2=pe) -> ret0=code, ret1=err_cstr
// Executes the exact CLI `sapphire prove --json` pipeline in an isolated child process,
// honoring embedded Unown by default, profile/trans_val/solver/cross_check/solver_budget/emit_vapor.
_op_prove:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ps @ abi.s0, pe @ abi.s1, ac @ abi.s2, fpath @ abi.s3, src_p @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_l: u64, def_tgt: u64, tgts_csv: u64, only_csv: u64, is_ver: u64, farr: u64, fcnt: u64, fidx: u64, base_ac: u64, spa: u8[sys.SPA_SIZE], argv: u64[48], obuf: u64, olen: u64), align 16
			ps = a1
			pe = a2
			ac = 0
			fpath = 0
			src_p = 0
			t0 = 0
			mem64[stack + frame.src_l] = t0
			mem64[stack + frame.tgts_csv] = t0
			mem64[stack + frame.only_csv] = t0
			mem64[stack + frame.is_ver] = t0
			mem64[stack + frame.obuf] = t0
			mem64[stack + frame.olen] = t0

			// Resolve self executable path
			invoke sys.readlink_exe
			if r0 == 0 then
				movi @r0, -32002
				addr.near @r1, srv_e_provefail
				goto .opv_ret
			end
			addr_stack @t0, frame.argv
			mem64[t0] = r0
			ac = 1
			addr.near @t1, srv_m_prove
			mem64[t0 + ac * 8] = t1
			ac += 1
			addr.near @t1, srv_arg_json
			mem64[t0 + ac * 8] = t1
			ac += 1

			// Parse optional targets / target (validate every target!)
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_targets
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_parse_str_arr
			if r1 == 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_target
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 ~= 0 then
					mem64[stack + frame.def_tgt] = r0
					addr_stack @r0, frame.def_tgt
					r1 = 1
				end
			end
			if r1 >u 0 then
				mem64[stack + frame.tgts_csv] = r0
				mem64[stack + frame.only_csv] = r1
				a0 := r0
				a1 := r1
				invoke _serve_validate_targets
				if r0 == 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_badtgt
					goto .opv_ret
				end
				a0 = mem64[stack + frame.tgts_csv]
				a1 = mem64[stack + frame.only_csv]
				invoke _serve_join_csv
				if r0 ~= 0 then
					addr_stack @t0, frame.argv
					addr.near @t1, srv_arg_target
					mem64[t0 + ac * 8] = t1
					ac += 1
					mem64[t0 + ac * 8] = r0
					ac += 1
				end
			end

			// Parse optional only (array or string)
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_only
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_parse_str_arr
			if r1 >u 0 then
				a0 := r0
				a1 := r1
				invoke _serve_join_csv
			else
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_only
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
			end
			if r0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_only
				mem64[t0 + ac * 8] = t1
				ac += 1
				mem64[t0 + ac * 8] = r0
				ac += 1
			end

			// Parse optional profile
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_profile
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 ~= 0 then
				a0 := r0
				addr.near @a1, srv_v_verified
				invoke sys.streq
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.is_ver] = t0
					addr_stack @t0, frame.argv
					addr.near @t1, srv_arg_profile
					mem64[t0 + ac * 8] = t1
					ac += 1
					addr.near @t1, srv_v_verified
					mem64[t0 + ac * 8] = t1
					ac += 1
				end
			end

			// Parse optional trans_val (when both prove:true and trans_val:true, forward check --prove --trans-val)
			t0 = mem64[stack + frame.is_ver]
			if t0 == 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_trans_val
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					a0 = ps
					a1 = pe
					addr.near @a2, srv_k_prove
					invoke _js_find_key
					a0 := r0
					a1 := r1
					a2 = 0
					invoke _js_parse_bool
					if r0 ~= 0 then
						addr_stack @t0, frame.argv
						addr.near @t1, srv_m_check
						mem64[t0 + 8] = t1
						addr.near @t1, srv_arg_prove
						mem64[t0 + ac * 8] = t1
						ac += 1
					end
					addr_stack @t0, frame.argv
					addr.near @t1, srv_arg_trans_val
					mem64[t0 + ac * 8] = t1
					ac += 1
				end
			end

			// Parse boolean verification flags
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_chk_mem
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_chk_mem
				mem64[t0 + ac * 8] = t1
				ac += 1
			end
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_chk_arith
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_chk_arith
				mem64[t0 + ac * 8] = t1
				ac += 1
			end
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_chk_ct
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_chk_ct
				mem64[t0 + ac * 8] = t1
				ac += 1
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
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_cu
				mem64[t0 + ac * 8] = t1
				ac += 1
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
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_stdpin
				mem64[t0 + ac * 8] = t1
				ac += 1
			end

			// Solver override (param > ST_TOOLS_UNOWN > embedded default; fallback to find_solver only if embedded disabled)
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_solver
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 == 0 then
				r0 = mem64[state + sapphire.ST_TOOLS_UNOWN]
			end
			if r0 == 0 then
				invoke unown_solver.is_available
				if r0 == 0 then
					a0 = 0
					invoke sys.find_solver
				else
					r0 = 0
				end
			end
			if r0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_solver
				mem64[t0 + ac * 8] = t1
				ac += 1
				mem64[t0 + ac * 8] = r0
				ac += 1
			end

			// Cross-check solver (param > ST_CROSS_CHECK)
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_xcheck
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 == 0 then
				r0 = mem64[state + sapphire.ST_CROSS_CHECK]
			end
			if r0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_xcheck
				mem64[t0 + ac * 8] = t1
				ac += 1
				mem64[t0 + ac * 8] = r0
				ac += 1
			end

			// Emit VAPOR witness path (param > ST_EMIT_VAPOR)
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_emit_vapor
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 == 0 then
				r0 = mem64[state + sapphire.ST_EMIT_VAPOR]
			end
			if r0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_vapor
				mem64[t0 + ac * 8] = t1
				ac += 1
				mem64[t0 + ac * 8] = r0
				ac += 1
			end

			// Solver budget (param > ST_SOLVER_BUDGET); reject <=0, non-integer, or overflow when present
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_sbudget
			invoke _js_find_key
			if r0 ~= 0 then
				t0:32 = mem8[r0]
				if t0:32 == '"' then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .opv_ret
				end
				a0 := r0
				a1 := r1
				invoke _js_parse_u64
				if r1 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .opv_ret
				end
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .opv_ret
				end
			else
				r0 = mem64[state + sapphire.ST_SOLVER_BUDGET]
			end
			if r0 ~= 0 then
				a0 := r0
				invoke _serve_u64_to_cstr
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_sbudget
				mem64[t0 + ac * 8] = t1
				ac += 1
				mem64[t0 + ac * 8] = r0
				ac += 1
			end

			// Propagate serve cache/std settings
			t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
			t0 &= sapphire.CACHEF_DISABLED
			if t0 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @t1, srv_arg_nocache
				mem64[t0 + ac * 8] = t1
				ac += 1
			end
			t1 = mem64[state + sapphire.ST_CACHE_DIR]
			if t1 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @a0, srv_arg_cachedir
				mem64[t0 + ac * 8] = a0
				ac += 1
				mem64[t0 + ac * 8] = t1
				ac += 1
			end
			t1 = mem64[state + sapphire.ST_STD_DIR]
			if t1 ~= 0 then
				addr_stack @t0, frame.argv
				addr.near @a0, srv_arg_std
				mem64[t0 + ac * 8] = a0
				ac += 1
				mem64[t0 + ac * 8] = t1
				ac += 1
			end

			// Batch `files: [...]` support: run each file in isolation and return {"files":[...]}
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_files
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_parse_str_arr
			if r1 >u 0 then
				mem64[stack + frame.farr] = r0
				mem64[stack + frame.fcnt] = r1
				mem64[stack + frame.base_ac] = ac
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				addr.near @a0, srv_j_files_obj
				invoke sys.out_cstr
				t0 = 0
				mem64[stack + frame.fidx] = t0
				.opv_flp:
				t0 = mem64[stack + frame.fidx]
				t1 = mem64[stack + frame.fcnt]
				if t0 >=u t1 then
					goto .opv_fdone
				end
				if t0 >u 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				a1 = mem64[stack + frame.farr]
				fpath = mem64[a1 + t0 * 8]
				ac = mem64[stack + frame.base_ac]
				addr_stack @t0, frame.argv
				mem64[t0 + ac * 8] = fpath
				ac += 1
				t1 = 0
				mem64[t0 + ac * 8] = t1

				addr_stack @a0, frame.spa
				t1 = mem64[t0]
				mem64[a0 + sys.SPA_EXE] = t1
				mem64[a0 + sys.SPA_ARGV] = t0
				t1 = 0
				mem64[a0 + sys.SPA_IN_BUF] = t1
				mem64[a0 + sys.SPA_IN_LEN] = t1
				mem64[stack + frame.obuf] = t1
				mem64[stack + frame.olen] = t1
				addr_stack @t1, frame.obuf
				mem64[a0 + sys.SPA_OUT_BUF] = t1
				addr_stack @t1, frame.olen
				mem64[a0 + sys.SPA_OUT_LEN] = t1
				movi @t1, 60000
				mem64[a0 + sys.SPA_TIMEOUT] = t1
				invoke sys.spawn_pipe
				if r0 <s 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_provefail
					goto .opv_ret
				end

				src_p = mem64[stack + frame.obuf]
				ac = mem64[stack + frame.olen]
				while ac >u 0 do
					t0 = ac
					t0 -= 1
					t1:32 = mem8[src_p + t0]
					if t1:32 == 10 then
						ac -= 1
					elseif t1:32 == 13 then
						ac -= 1
					else
						break
					end
				end
				if ac == 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_provefail
					goto .opv_ret
				end

				t0 = 0
				fpath = 0
				while t0 <u ac do
					t1:32 = mem8[src_p + t0]
					if t1:32 == 10 then
						a0 = t0
						a0 += 1
						if a0 <u ac then
							a1:32 = mem8[src_p + a0]
							if a1:32 == '{' then
								fpath = 1
								break
							end
						end
					end
					t0 += 1
				end
				if fpath == 0 then
					fpath = 0
					while fpath <u ac do
						t1:32 = mem8[src_p + fpath]
						if t1:32 ~= 10 then
							if t1:32 ~= 13 then
								a0 = t1
								invoke sys.out_push_byte
							end
						end
						fpath += 1
					end
				else
					a0 = '['
					invoke sys.out_push_byte
					fpath = 0
					while fpath <u ac do
						t1:32 = mem8[src_p + fpath]
						if t1:32 == 10 then
							a0 = fpath
							a0 += 1
							if a0 <u ac then
								a1:32 = mem8[src_p + a0]
								if a1:32 == '{' then
									a0 = ','
									invoke sys.out_push_byte
								end
							end
						elseif t1:32 ~= 13 then
							a0 = t1
							invoke sys.out_push_byte
						end
						fpath += 1
					end
					a0 = ']'
					invoke sys.out_push_byte
				end

				t0 = mem64[stack + frame.fidx]
				t0 += 1
				mem64[stack + frame.fidx] = t0
				goto .opv_flp

				.opv_fdone:
				addr.near @a0, srv_s_arr_cls
				invoke sys.out_cstr
				r0 = 0
				r1 = 0
				goto .opv_ret
			end

			// Parse file and optional source
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_file
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			fpath = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_source
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			src_p = r0
			mem64[stack + frame.src_l] = r1

			if src_p ~= 0 then
				if fpath ~= 0 then
					a0 = fpath
					addr.near @a1, fix.fix_s_dash
					invoke sys.streq
					if r0 == 0 then
						a0 = fpath
						invoke fix._dirname_of
						if r0 ~= 0 then
							addr_stack @t0, frame.argv
							addr.near @t1, srv_arg_basedir
							mem64[t0 + ac * 8] = t1
							ac += 1
							mem64[t0 + ac * 8] = r0
							ac += 1
						end
					end
				end
				addr.near @fpath, fix.fix_s_dash
			else
				if fpath == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .opv_ret
				end
			end

			addr_stack @t0, frame.argv
			mem64[t0 + ac * 8] = fpath
			ac += 1
			t1 = 0
			mem64[t0 + ac * 8] = t1

			// Execute child via sys.spawn_pipe
			addr_stack @a0, frame.spa
			t1 = mem64[t0]
			mem64[a0 + sys.SPA_EXE] = t1
			mem64[a0 + sys.SPA_ARGV] = t0
			mem64[a0 + sys.SPA_IN_BUF] = src_p
			t1 = mem64[stack + frame.src_l]
			mem64[a0 + sys.SPA_IN_LEN] = t1
			addr_stack @t1, frame.obuf
			mem64[a0 + sys.SPA_OUT_BUF] = t1
			addr_stack @t1, frame.olen
			mem64[a0 + sys.SPA_OUT_LEN] = t1
			movi @t1, 60000
			mem64[a0 + sys.SPA_TIMEOUT] = t1
			invoke sys.spawn_pipe
			if r0 <s 0 then
				movi @r0, -32002
				addr.near @r1, srv_e_provefail
				goto .opv_ret
			end

			// Trim trailing newlines/CR from captured JSON
			src_p = mem64[stack + frame.obuf]
			ac = mem64[stack + frame.olen]
			while ac >u 0 do
				t0 = ac
				t0 -= 1
				t1:32 = mem8[src_p + t0]
				if t1:32 == 10 then
					ac -= 1
				elseif t1:32 == 13 then
					ac -= 1
				else
					break
				end
			end
			if ac == 0 then
				movi @r0, -32002
				addr.near @r1, srv_e_provefail
				goto .opv_ret
			end

			// Check if multi-line NDJSON (specifically `}\n{` between multiple target objects) -> wrap in JSON array
			t0 = 0
			fpath = 0
			while t0 <u ac do
				t1:32 = mem8[src_p + t0]
				if t1:32 == 10 then
					a0 = t0
					a0 += 1
					if a0 <u ac then
						a1:32 = mem8[src_p + a0]
						if a1:32 == '{' then
							fpath = 1
							break
						end
					end
				end
				t0 += 1
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			if fpath == 0 then
				// Single JSON object: strip embedded newlines cleanly
				fpath = 0
				while fpath <u ac do
					t1:32 = mem8[src_p + fpath]
					if t1:32 ~= 10 then
						if t1:32 ~= 13 then
							a0 = t1
							invoke sys.out_push_byte
						end
					end
					fpath += 1
				end
			else
				a0 = '['
				invoke sys.out_push_byte
				fpath = 0
				while fpath <u ac do
					t1:32 = mem8[src_p + fpath]
					if t1:32 == 10 then
						a0 = fpath
						a0 += 1
						if a0 <u ac then
							a1:32 = mem8[src_p + a0]
							if a1:32 == '{' then
								a0 = ','
								invoke sys.out_push_byte
							end
						end
					elseif t1:32 ~= 13 then
						a0 = t1
						invoke sys.out_push_byte
					end
					fpath += 1
				end
				a0 = ']'
				invoke sys.out_push_byte
			end

			r0 = 0
			r1 = 0
			.opv_ret:
		end
		ret
	end

align 4
// _op_check(arg0=ServeCtx*, arg1=ps, arg2=pe) -> ret0=code, ret1=err_cstr
// Supports single `file` (+ optional `source`) OR batch `files: string[]`, across 1..N `targets: string[]`.
_op_check:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ps @ abi.s0, pe @ abi.s1, idx @ abi.s2, fcnt @ abi.s3, flg @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sctx: u64, fpath: u64, farr: u64, tmp_p: u64, tmp_l: u64, def_tgt: u64, sv_op: u64, sv_ol: u64, cache_ok: u64, has_ext: u64, dkey: u8[ServeDiagKey.SIZE], freq: u8[fix.FixReq.SIZE], vres: u8[fix.FixVerifyRes.SIZE], tot_e: u64, tot_v: u64, tot_u: u64, tot_f: u64, tot_p: u64, all_ok: u64, obuf: u64, olen: u64, ocap: u64), align 16
			mem64[stack + frame.sctx] = a0
			ps = a1
			pe = a2

			// Route prove / trans_val / profile=="verified" through the formal verification engine
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_prove
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				a0 = mem64[stack + frame.sctx]
				a1 = ps
				a2 = pe
				invoke _op_prove
				goto .oc_ret
			end
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_trans_val
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				a0 = mem64[stack + frame.sctx]
				a1 = ps
				a2 = pe
				invoke _op_prove
				goto .oc_ret
			end
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_profile
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 ~= 0 then
				a0 := r0
				addr.near @a1, srv_v_verified
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[stack + frame.sctx]
					a1 = ps
					a2 = pe
					invoke _op_prove
					goto .oc_ret
				end
			end

			// Parse targets (validate every target!)
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_targets
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_parse_str_arr
			if r1 == 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_target
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					addr.near @r0, fix.fix_tgt_host
				end
				mem64[stack + frame.def_tgt] = r0
				addr_stack @r0, frame.def_tgt
				r1 = 1
			end
			addr_stack @a3, frame.freq
			mem64[a3 + fix.FixReq.targets_ptr] = r0
			mem64[a3 + fix.FixReq.ntargets] = r1
			a0 := r0
			a1 := r1
			invoke _serve_validate_targets
			if r0 == 0 then
				movi @r0, -32002
				addr.near @r1, srv_e_badtgt
				goto .oc_ret
			end

			// Parse boolean flags into flg
			flg = 0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_cu
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				flg |= fix.FIXF_CHECK_UNEMIT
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
				flg |= fix.FIXF_STD_PIN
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
				flg |= fix.FIXF_PIN_SAFE
			end
			addr_stack @a3, frame.freq
			mem64[a3 + fix.FixReq.flags] = flg

			// Parse files array vs single file
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_files
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_parse_str_arr
			mem64[stack + frame.farr] = r0
			fcnt = r1

			// Save ST_ONLY_SYMS and apply optional "only"
			t0 = mem64[state + sapphire.ST_ONLY_SYMS]
			mem64[stack + frame.sv_op] = t0
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			mem64[stack + frame.sv_ol] = t0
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

			if fcnt == 0 then
				// Single-file check (backward-compatible exact schema)
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_file
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					t0 = mem64[stack + frame.sv_op]
					mem64[state + sapphire.ST_ONLY_SYMS] = t0
					t0 = mem64[stack + frame.sv_ol]
					mem64[state + sapphire.ST_ONLY_LEN] = t0
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .oc_ret
				end
				mem64[stack + frame.fpath] = r0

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
						t0 = mem64[stack + frame.sv_op]
						mem64[state + sapphire.ST_ONLY_SYMS] = t0
						t0 = mem64[stack + frame.sv_ol]
						mem64[state + sapphire.ST_ONLY_LEN] = t0
						movi @r0, -32602
						addr.near @r1, srv_e_badpar
						goto .oc_ret
					end
					a0 = mem64[stack + frame.fpath]
					invoke _serve_read_check_source
					if r0 == 0 then
						t0 = mem64[stack + frame.sv_op]
						mem64[state + sapphire.ST_ONLY_SYMS] = t0
						t0 = mem64[stack + frame.sv_ol]
						mem64[state + sapphire.ST_ONLY_LEN] = t0
						movi @r0, -32001
						addr.near @r1, srv_e_read
						goto .oc_ret
					end
				end
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_l] = r1

				// Warm-session diagnostic cache lookup (when CACHEF_DISABLED == 0; multi-module files use shared dep+neg-probe blob)
				t0 = 0
				mem64[stack + frame.cache_ok] = t0
				t0 = 1
				mem64[stack + frame.has_ext] = t0
				t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
				t0 &= sapphire.CACHEF_DISABLED
				if t0 == 0 then
					t1 = mem64[stack + frame.sctx]
					if t1 ~= 0 then
						t0 = 1
						mem64[stack + frame.cache_ok] = t0
						a0 = mem64[stack + frame.tmp_p]
						a1 = mem64[stack + frame.tmp_l]
						a2 = mem64[stack + frame.fpath]
						invoke _serve_has_external_deps
						mem64[stack + frame.has_ext] = r0
					end
				end
				t0 = mem64[stack + frame.cache_ok]
				if t0 ~= 0 then
					if t0 ~= 0 then
						addr_stack @a2, frame.dkey
						mem64[a2 + ServeDiagKey.flags] = flg
						// path_hash = blake3(fpath)
						a0 = mem64[stack + frame.fpath]
						invoke sys.strlen
						a1 := r0
						a0 = mem64[stack + frame.fpath]
						addr_stack @a2, frame.dkey
						a2 += ServeDiagKey.path_hash
						a3 = 32
						invoke blake3.hash
						// file_hash = blake3(tmp_p, tmp_l)
						a0 = mem64[stack + frame.tmp_p]
						a1 = mem64[stack + frame.tmp_l]
						addr_stack @a2, frame.dkey
						a2 += ServeDiagKey.file_hash
						a3 = 32
						invoke blake3.hash
						// tgt_hash = hash(targets)
						addr_stack @a3, frame.freq
						a0 = mem64[a3 + fix.FixReq.targets_ptr]
						a1 = mem64[a3 + fix.FixReq.ntargets]
						addr_stack @a2, frame.dkey
						a2 += ServeDiagKey.tgt_hash
						invoke _serve_hash_cstr_arr
						// only_hash = hash(ST_ONLY_SYMS)
						a0 = mem64[state + sapphire.ST_ONLY_SYMS]
						a1 = mem64[state + sapphire.ST_ONLY_LEN]
						addr_stack @a2, frame.dkey
						a2 += ServeDiagKey.only_hash
						invoke _serve_hash_cstr_arr

						a0 = mem64[stack + frame.sctx]
						addr_stack @a1, frame.dkey
						invoke _serve_diag_lookup
						if r0 ~= 0 then
							a2 := r0
							t0 = mem64[stack + frame.sv_op]
							mem64[state + sapphire.ST_ONLY_SYMS] = t0
							t0 = mem64[stack + frame.sv_ol]
							mem64[state + sapphire.ST_ONLY_LEN] = t0
							t0 = 0
							mem64[state + sapphire.ST_OUT_LEN] = t0
							a0 = a2
							a0 += ServeDiagEntry.resp_buf
							a1 = mem64[a2 + ServeDiagEntry.resp_len]
							invoke sys.out_bytes
							addr.near @idx, srv_chk_hit
							goto .oc_report_cache
						end
					end
				end

				addr_stack @a2, frame.freq
				t0 = mem64[stack + frame.fpath]
				mem64[a2 + fix.FixReq.in_path] = t0
				a0 = t0
				invoke fix._dirname_of
				addr_stack @a2, frame.freq
				mem64[a2 + fix.FixReq.base_dir] = r0

				t0 = mem64[stack + frame.tmp_l]
				if t0 == 0 then
					a1 = mem64[stack + frame.tmp_p]
					t1:32 = mem8[a1]
					if t1:32 ~= 0 then
						a0 = mem64[stack + frame.fpath]
						invoke hydro_paths.ends_with_hydro
						if r0 ~= 0 then
							addr_stack @a0, frame.freq
							a1 = mem64[stack + frame.tmp_p]
							addr_stack @a2, frame.vres
							invoke _serve_verify_hydro_file
							goto .oc_after_verify
						end
					end
				end
				addr_stack @a0, frame.freq
				a1 = mem64[stack + frame.tmp_p]
				a2 = mem64[stack + frame.tmp_l]
				a3 = 0
				addr_stack @a4, frame.vres
				invoke fix._verify_buf_all
				.oc_after_verify:

				t0 = mem64[stack + frame.sv_op]
				mem64[state + sapphire.ST_ONLY_SYMS] = t0
				t0 = mem64[stack + frame.sv_ol]
				mem64[state + sapphire.ST_ONLY_LEN] = t0

				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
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
				addr.near @a0, srv_chk_reused
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_CACHE_REUSED_FNS]
				invoke sys.out_dec
				addr.near @a0, srv_chk_lowered
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_CACHE_LOWERED_FNS]
				invoke sys.out_dec
				addr.near @a0, srv_chk_relinked
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_CACHE_RELINKED_FNS]
				invoke sys.out_dec
				addr.near @a0, srv_chk_reproved
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_CACHE_REPROVED]
				invoke sys.out_dec
				addr.near @a0, srv_chk_phits
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_CACHE_PROOF_HITS]
				invoke sys.out_dec
				addr_stack @a2, frame.vres
				t0 = mem64[a2 + fix.FixVerifyRes.err_msg]
				if t0 ~= 0 then
					t1 = mem64[a2 + fix.FixVerifyRes.err_file]
					if t1 ~= 0 then
						addr.near @a0, srv_chk_ef
						invoke sys.out_cstr
						addr_stack @a2, frame.vres
						a0 = mem64[a2 + fix.FixVerifyRes.err_file]
						invoke sys.out_json_cstr
					end
					addr.near @a0, srv_chk_el
					invoke sys.out_cstr
					addr_stack @a2, frame.vres
					a0 = mem64[a2 + fix.FixVerifyRes.err_line]
					invoke sys.out_dec
					addr.near @a0, srv_chk_em
					invoke sys.out_cstr
					addr_stack @a2, frame.vres
					a0 = mem64[a2 + fix.FixVerifyRes.err_msg]
					invoke sys.out_json_cstr
				end
				a0 = '}'
				invoke sys.out_push_byte

				t0 = mem64[stack + frame.cache_ok]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.fpath]
					invoke frag_cache.capture_dep_blob
					a4 := r0
					a5 := r1
					t0 = a5
					t1 = mem64[stack + frame.has_ext]
					if t0 == 0 then
						if t1 ~= 0 then
							goto .oc_skip_store
						end
					end
					a0 = mem64[stack + frame.sctx]
					addr_stack @a1, frame.dkey
					a2 = mem64[state + sapphire.ST_OUT_BUF]
					a3 = mem64[state + sapphire.ST_OUT_LEN]
					invoke _serve_diag_store
					.oc_skip_store:
				end

				// Append request metadata only after storing the reusable verdict.
				addr.near @idx, srv_chk_miss
				.oc_report_cache:
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_report_cache
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[state + sapphire.ST_OUT_LEN]
					t0 -= 1
					mem64[state + sapphire.ST_OUT_LEN] = t0
					a0 = idx
					invoke sys.out_cstr
				end
				r0 = 0
				r1 = 0
				goto .oc_ret
			end

			// Batch multi-file check!
			t0 = 0
			mem64[stack + frame.tot_e] = t0
			mem64[stack + frame.tot_v] = t0
			mem64[stack + frame.tot_u] = t0
			mem64[stack + frame.tot_f] = t0
			mem64[stack + frame.tot_p] = t0
			mem64[stack + frame.obuf] = t0
			mem64[stack + frame.olen] = t0
			mem64[stack + frame.ocap] = t0
			t0 = 1
			mem64[stack + frame.all_ok] = t0

			idx = 0
			while idx <u fcnt do
				t1 = mem64[stack + frame.farr]
				a0 = mem64[t1 + idx * 8]
				mem64[stack + frame.fpath] = a0
				addr.near @a1, fix.fix_s_dash
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.sv_op]
					mem64[state + sapphire.ST_ONLY_SYMS] = t0
					t0 = mem64[stack + frame.sv_ol]
					mem64[state + sapphire.ST_ONLY_LEN] = t0
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .oc_ret
				end
				if idx ~= 0 then
					addr_stack @a0, frame.obuf
					addr_stack @a1, frame.olen
					addr_stack @a2, frame.ocap
					addr.near @a3, srv_s_comma
					a4 = 1
					invoke fix._buf_append
				end
				a0 = mem64[stack + frame.fpath]
				invoke _serve_read_check_source
				if r0 == 0 then
					t0 = 0
					mem64[stack + frame.all_ok] = t0
					t1 = mem64[stack + frame.tot_e]
					t1 += 1
					mem64[stack + frame.tot_e] = t1
					mem64[state + sapphire.ST_OUT_LEN] = t0
					addr.near @a0, srv_pj_1
					invoke sys.out_cstr
					a0 = mem64[stack + frame.fpath]
					invoke sys.out_json_cstr
					addr.near @a0, srv_j_err_rd_okf
					invoke sys.out_cstr
				else
					mem64[stack + frame.tmp_p] = r0
					mem64[stack + frame.tmp_l] = r1
					addr_stack @a2, frame.freq
					t0 = mem64[stack + frame.fpath]
					mem64[a2 + fix.FixReq.in_path] = t0
					a0 = t0
					invoke fix._dirname_of
					addr_stack @a2, frame.freq
					mem64[a2 + fix.FixReq.base_dir] = r0

					t0 = mem64[stack + frame.tmp_l]
					if t0 == 0 then
						a0 = mem64[stack + frame.fpath]
						invoke hydro_paths.ends_with_hydro
						if r0 ~= 0 then
							addr_stack @a0, frame.freq
							a1 = mem64[stack + frame.tmp_p]
							addr_stack @a2, frame.vres
							invoke _serve_verify_hydro_file
							goto .oc_mf_after_verify
						end
					end
					addr_stack @a0, frame.freq
					a1 = mem64[stack + frame.tmp_p]
					a2 = mem64[stack + frame.tmp_l]
					a3 = 0
					addr_stack @a4, frame.vres
					invoke fix._verify_buf_all
					.oc_mf_after_verify:

					addr_stack @a2, frame.vres
					t0 = mem64[a2 + fix.FixVerifyRes.errs]
					t1 = mem64[stack + frame.tot_e]
					t1 += t0
					mem64[stack + frame.tot_e] = t1
					t0 = mem64[a2 + fix.FixVerifyRes.viols]
					t1 = mem64[stack + frame.tot_v]
					t1 += t0
					mem64[stack + frame.tot_v] = t1
					t0 = mem64[a2 + fix.FixVerifyRes.unprov]
					t1 = mem64[stack + frame.tot_u]
					t1 += t0
					mem64[stack + frame.tot_u] = t1
					t0 = mem64[a2 + fix.FixVerifyRes.findings]
					t1 = mem64[stack + frame.tot_f]
					t1 += t0
					mem64[stack + frame.tot_f] = t1
					t0 = mem64[a2 + fix.FixVerifyRes.proven]
					t1 = mem64[stack + frame.tot_p]
					t1 += t0
					mem64[stack + frame.tot_p] = t1

					t0 = 0
					mem64[state + sapphire.ST_OUT_LEN] = t0
					addr.near @a0, srv_pj_1
					invoke sys.out_cstr
					a0 = mem64[stack + frame.fpath]
					invoke sys.out_json_cstr
					addr.near @a0, srv_j_c_ok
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
						t1 = 0
						mem64[stack + frame.all_ok] = t1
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
					addr_stack @a2, frame.vres
					t0 = mem64[a2 + fix.FixVerifyRes.err_msg]
					if t0 ~= 0 then
						t1 = mem64[a2 + fix.FixVerifyRes.err_file]
						if t1 ~= 0 then
							addr.near @a0, srv_chk_ef
							invoke sys.out_cstr
							addr_stack @a2, frame.vres
							a0 = mem64[a2 + fix.FixVerifyRes.err_file]
							invoke sys.out_json_cstr
						end
						addr.near @a0, srv_chk_el
						invoke sys.out_cstr
						addr_stack @a2, frame.vres
						a0 = mem64[a2 + fix.FixVerifyRes.err_line]
						invoke sys.out_dec
						addr.near @a0, srv_chk_em
						invoke sys.out_cstr
						addr_stack @a2, frame.vres
						a0 = mem64[a2 + fix.FixVerifyRes.err_msg]
						invoke sys.out_json_cstr
					end
					a0 = '}'
					invoke sys.out_push_byte
				end
				addr_stack @a0, frame.obuf
				addr_stack @a1, frame.olen
				addr_stack @a2, frame.ocap
				a3 = mem64[state + sapphire.ST_OUT_BUF]
				a4 = mem64[state + sapphire.ST_OUT_LEN]
				invoke fix._buf_append
				idx += 1
			end

			t0 = mem64[stack + frame.sv_op]
			mem64[state + sapphire.ST_ONLY_SYMS] = t0
			t0 = mem64[stack + frame.sv_ol]
			mem64[state + sapphire.ST_ONLY_LEN] = t0

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, srv_chk_ok
			invoke sys.out_cstr
			t0 = mem64[stack + frame.all_ok]
			if t0 ~= 0 then
				addr.near @a0, fix.fix_j_true
			else
				addr.near @a0, fix.fix_j_false
			end
			invoke sys.out_cstr
			addr.near @a0, srv_chk_err
			invoke sys.out_cstr
			a0 = mem64[stack + frame.tot_e]
			invoke sys.out_dec
			addr.near @a0, srv_chk_vio
			invoke sys.out_cstr
			a0 = mem64[stack + frame.tot_v]
			invoke sys.out_dec
			addr.near @a0, srv_chk_unp
			invoke sys.out_cstr
			a0 = mem64[stack + frame.tot_u]
			invoke sys.out_dec
			addr.near @a0, srv_chk_fnd
			invoke sys.out_cstr
			a0 = mem64[stack + frame.tot_f]
			invoke sys.out_dec
			addr.near @a0, srv_chk_prv
			invoke sys.out_cstr
			a0 = mem64[stack + frame.tot_p]
			invoke sys.out_dec
			addr.near @a0, srv_j_files
			invoke sys.out_cstr
			a0 = mem64[stack + frame.obuf]
			a1 = mem64[stack + frame.olen]
			invoke sys.out_bytes
			addr.near @a0, srv_s_arr_cls
			invoke sys.out_cstr
			r0 = 0
			r1 = 0
			.oc_ret:
		end
		ret
	end

align 4
// _op_fix(arg0=ps, arg1=pe) -> ret0=code, ret1=err_cstr
_op_fix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ps @ abi.s0, pe @ abi.s1, flg @ abi.s2
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fpath: u64, tmp_p: u64, tmp_l: u64, def_tgt: u64, sv_op: u64, sv_ol: u64, freq: u8[fix.FixReq.SIZE]), align 16
			ps = a0
			pe = a1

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
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .of_ret
				end
				a0 = mem64[stack + frame.fpath]
				invoke sys.read_file
				if r0 == 0 then
					movi @r0, -32001
					addr.near @r1, srv_e_read
					goto .of_ret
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
			if r1 >u 0 then
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_l] = r1
				a0 := r0
				a1 := r1
				invoke _serve_validate_targets
				if r0 == 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_badtgt
					goto .of_ret
				end
				addr_stack @a3, frame.freq
				t0 = mem64[stack + frame.tmp_p]
				t1 = mem64[stack + frame.tmp_l]
				mem64[a3 + fix.FixReq.targets_ptr] = t0
				mem64[a3 + fix.FixReq.ntargets] = t1
			else
				addr_stack @a3, frame.freq
				addr.near @t0, fix.fix_tgt_host
				mem64[stack + frame.def_tgt] = t0
				addr_stack @t0, frame.def_tgt
				mem64[a3 + fix.FixReq.targets_ptr] = t0
				t0 = 1
				mem64[a3 + fix.FixReq.ntargets] = t0
			end

			flg = 0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_write
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				flg |= fix.FIXF_WRITE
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
				flg |= fix.FIXF_ALLOW_WEAKEN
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
				flg |= fix.FIXF_CHECK_UNEMIT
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
				flg |= fix.FIXF_STD_PIN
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
				flg |= fix.FIXF_PIN_SAFE
			end
			addr_stack @a3, frame.freq
			mem64[a3 + fix.FixReq.flags] = flg

			t0 = mem64[state + sapphire.ST_ONLY_SYMS]
			mem64[stack + frame.sv_op] = t0
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			mem64[stack + frame.sv_ol] = t0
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

			t0 = mem64[stack + frame.sv_op]
			mem64[state + sapphire.ST_ONLY_SYMS] = t0
			t0 = mem64[stack + frame.sv_ol]
			mem64[state + sapphire.ST_ONLY_LEN] = t0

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
							movi @r0, -32001
							addr.near @r1, srv_e_write
							goto .of_ret
						end
					end
				end
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr_stack @a0, frame.freq
			invoke fix.emit_fix_json
			r0 = 0
			r1 = 0
			.of_ret:
		end
		ret
	end

align 4
// _op_project_open(arg0=ps, arg1=pe) -> ret0=code, ret1=err_cstr
_op_project_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ps @ abi.s0, pe @ abi.s1, fpath @ abi.s2, sym @ abi.s3
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ps = a0
			pe = a1
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_file
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			fpath = r0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_symbol
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			sym = r0
			if fpath == 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .opo_ret
			end
			if sym == 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .opo_ret
			end
			a0 = fpath
			addr.near @a1, fix.fix_s_dash
			invoke sys.streq
			if r0 ~= 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .opo_ret
			end
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			a0 = fpath
			a1 = sym
			a2 = 1
			invoke _proj_open_emit
			if r0 ~= 0 then
				movi @r0, -32002
				addr.near @r1, srv_e_nosym
				goto .opo_ret
			end
			r0 = 0
			r1 = 0
			.opo_ret:
		end
		ret
	end

align 4
// _op_project_apply(arg0=ps, arg1=pe) -> ret0=code, ret1=err_cstr
_op_project_apply:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ps @ abi.s0, pe @ abi.s1
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, locals(pareq: u8[ProjApplyReq.SIZE], tmp_p: u64, tmp_l: u64), align 16
			ps = a0
			pe = a1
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
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .opa_ret
			end
			if r0 == 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .opa_ret
			end
			a0 = t0
			addr.near @a1, fix.fix_s_dash
			invoke sys.streq
			if r0 ~= 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .opa_ret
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
			if r1 >u 0 then
				mem64[stack + frame.tmp_p] = r0
				mem64[stack + frame.tmp_l] = r1
				a0 := r0
				a1 := r1
				invoke _serve_validate_targets
				if r0 == 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_badtgt
					goto .opa_ret
				end
				addr_stack @a3, frame.pareq
				t0 = mem64[stack + frame.tmp_p]
				t1 = mem64[stack + frame.tmp_l]
				mem64[a3 + ProjApplyReq.targets_ptr] = t0
				mem64[a3 + ProjApplyReq.ntargets] = t1
			end
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_autofix
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			addr_stack @a3, frame.pareq
			mem64[a3 + ProjApplyReq.auto_fix] = r0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_fixct
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			addr_stack @a3, frame.pareq
			mem64[a3 + ProjApplyReq.fix_contracts] = r0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_reqprf
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 1
			invoke _js_parse_bool
			addr_stack @a3, frame.pareq
			mem64[a3 + ProjApplyReq.require_proof] = r0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_write
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			addr_stack @a3, frame.pareq
			mem64[a3 + ProjApplyReq.write_disk] = r0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_cu
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			addr_stack @a3, frame.pareq
			mem64[a3 + ProjApplyReq.check_unemit] = r0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_stdpin
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			addr_stack @a3, frame.pareq
			mem64[a3 + ProjApplyReq.std_pin] = r0
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_pinsafe
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			addr_stack @a3, frame.pareq
			mem64[a3 + ProjApplyReq.pin_safe] = r0

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr_stack @a0, frame.pareq
			invoke _proj_apply_emit
			r0 = 0
			r1 = 0
			.opa_ret:
		end
		ret
	end

align 4
// _op_scaffold(arg0=ps, arg1=pe) -> ret0=code, ret1=err_cstr
_op_scaffold:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ps @ abi.s0, pe @ abi.s1, kind @ abi.s2
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fpath: u64, sym: u64, pos: u64[4], cfg: u8[cli.CFG_SIZE]), align 16
			ps = a0
			pe = a1
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_kind
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			kind = r0
			if kind == 0 then
				movi @r0, -32602
				addr.near @r1, srv_e_badpar
				goto .osc_ret
			end

			addr_stack @a2, frame.cfg
			t0 = 0
			t1 = 0
			while t0 <u cli.CFG_SIZE do
				mem64[a2 + t0] = t1
				t0 += 8
			end
			movi @t0, cli.CFGF_JSON | cli.CFGF_NO_STDOUT
			mem64[a2 + cli.CFG_FLAGS] = t0
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0

			// Optional "target"
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_target
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 ~= 0 then
				a0 := r0
				invoke cli.parse_target
				if r0 == 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_badtgt
					goto .osc_ret
				end
			end

			// Common optional string/int fields -> CliCfg
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_in
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_val_to_cstr
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_IN] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_out
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_val_to_cstr
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_OUT] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_save
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_val_to_cstr
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_SAVE] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_locals
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_LOCALS] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_hydro
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_HYDRO] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_fields
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_FIELDS] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_layout
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_LAYOUT] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_layer
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_LAYER] = r0

			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_regions
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			addr_stack @a2, frame.cfg
			mem64[a2 + cli.CFG_OPT_REGIONS] = r0

			// 1. routine
			a0 = kind
			addr.near @a1, scaffold.sc_sub_routine
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_name
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .osc_ret
				end
				addr_stack @a2, frame.pos
				mem64[a2] = kind
				mem64[a2 + 8] = r0
				addr_stack @a0, frame.cfg
				mem64[a0 + cli.CFG_POS_ARGS] = a2
				t0 = 2
				mem64[a0 + cli.CFG_POS_LEN] = t0
				invoke scaffold._run_scaffold_routine
				if r0 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_scfail
					goto .osc_ret
				end
				invoke _serve_trim_nl
				r0 = 0
				r1 = 0
				goto .osc_ret
			end

			// 2. struct
			a0 = kind
			addr.near @a1, scaffold.sc_sub_struct
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_name
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .osc_ret
				end
				addr_stack @a2, frame.pos
				mem64[a2] = kind
				mem64[a2 + 8] = r0
				addr_stack @a0, frame.cfg
				t1 = mem64[a0 + cli.CFG_OPT_FIELDS]
				if t1 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .osc_ret
				end
				mem64[a0 + cli.CFG_POS_ARGS] = a2
				t0 = 2
				mem64[a0 + cli.CFG_POS_LEN] = t0
				invoke scaffold._run_scaffold_struct
				if r0 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_scfail
					goto .osc_ret
				end
				invoke _serve_trim_nl
				r0 = 0
				r1 = 0
				goto .osc_ret
			end

			// 3. module
			a0 = kind
			addr.near @a1, scaffold.sc_sub_module
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_name
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .osc_ret
				end
				addr_stack @a2, frame.pos
				mem64[a2] = kind
				mem64[a2 + 8] = r0
				addr_stack @a0, frame.cfg
				mem64[a0 + cli.CFG_POS_ARGS] = a2
				t0 = 2
				mem64[a0 + cli.CFG_POS_LEN] = t0
				invoke scaffold._run_scaffold_module
				if r0 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_scfail
					goto .osc_ret
				end
				invoke _serve_trim_nl
				r0 = 0
				r1 = 0
				goto .osc_ret
			end

			// 4. contract
			a0 = kind
			addr.near @a1, scaffold.sc_sub_contract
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
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .osc_ret
				end
				mem64[stack + frame.fpath] = r0
				a0 := r0
				addr.near @a1, fix.fix_s_dash
				invoke sys.streq
				if r0 ~= 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .osc_ret
				end
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_symbol
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				if r0 == 0 then
					movi @r0, -32602
					addr.near @r1, srv_e_badpar
					goto .osc_ret
				end
				mem64[stack + frame.sym] = r0
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_cu
				invoke _js_find_key
				a0 := r0
				a1 := r1
				a2 = 0
				invoke _js_parse_bool
				if r0 ~= 0 then
					t0 = mem64[state + sapphire.ST_ADV_FLAGS]
					movi @t1, sapphire.ADVF_CHECK_UNEMITTED
					t0 |= t1
					mem64[state + sapphire.ST_ADV_FLAGS] = t0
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
					t0 = mem64[state + sapphire.ST_ADV_FLAGS]
					movi @t1, sapphire.ADVF_STD_PIN
					t0 |= t1
					mem64[state + sapphire.ST_ADV_FLAGS] = t0
				end
				addr_stack @a2, frame.pos
				mem64[a2] = kind
				t0 = mem64[stack + frame.fpath]
				mem64[a2 + 8] = t0
				t0 = mem64[stack + frame.sym]
				mem64[a2 + 16] = t0
				addr_stack @a0, frame.cfg
				mem64[a0 + cli.CFG_POS_ARGS] = a2
				t0 = 3
				mem64[a0 + cli.CFG_POS_LEN] = t0
				invoke scaffold._run_scaffold_contract
				if r0 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_scfail
					goto .osc_ret
				end
				invoke _serve_trim_nl
				r0 = 0
				r1 = 0
				goto .osc_ret
			end

			movi @r0, -32602
			addr.near @r1, srv_e_badpar
			.osc_ret:
		end
		ret
	end

align 4
// _op_plan(arg0=ps, arg1=pe) -> ret0=code (0=ok), ret1=err_cstr
_op_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ps @ abi.s0, pe @ abi.s1
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, locals(cfg: u8[cli.CFG_SIZE], pl: u8[plan.BP_SIZE], sv_abi: u64, sv_abi_nm: u64, sv_arch: u64, sv_fmt: u64), align 16
			ps = a0
			pe = a1
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			t0 = mem64[state + sapphire.ST_ABI]
			mem64[stack + frame.sv_abi] = t0
			t0 = mem64[state + sapphire.ST_ABI_NAME]
			mem64[stack + frame.sv_abi_nm] = t0
			t0 = mem64[state + sapphire.ST_ARCH]
			mem64[stack + frame.sv_arch] = t0
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			mem64[stack + frame.sv_fmt] = t0

			addr_stack @a2, frame.cfg
			t0 = 0
			t1 = 0
			while t0 <u cli.CFG_SIZE do
				mem64[a2 + t0] = t1
				t0 += 8
			end
			movi @t0, cli.CFGF_JSON | cli.CFGF_NO_STDOUT
			mem64[a2 + cli.CFG_FLAGS] = t0
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0

			// Optional "file" or "name" or "bin" -> CFG_IN
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_file
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 == 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_name
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
			end
			if r0 == 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_bin
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
			end
			if r0 ~= 0 then
				addr_stack @a2, frame.cfg
				mem64[a2 + cli.CFG_IN] = r0
			end

			// Optional "target" -> parse_target + CFGF_EXP_TARGET
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_target
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 ~= 0 then
				a0 := r0
				invoke cli.parse_target
				if r0 == 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_badtgt
					goto .opl_ret
				end
				addr_stack @a2, frame.cfg
				t0 = mem64[a2 + cli.CFG_FLAGS]
				movi @t1, cli.CFGF_EXP_TARGET
				t0 |= t1
				mem64[a2 + cli.CFG_FLAGS] = t0
			end

			// Optional "out" -> CFG_OUT
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_out
			invoke _js_find_key
			a0 := r0
			a1 := r1
			invoke _js_decode_str
			if r0 ~= 0 then
				addr_stack @a2, frame.cfg
				mem64[a2 + cli.CFG_OUT] = r0
			end

			// Optional "all" -> CFGF_ALL
			a0 = ps
			a1 = pe
			addr.near @a2, srv_k_all
			invoke _js_find_key
			a0 := r0
			a1 := r1
			a2 = 0
			invoke _js_parse_bool
			if r0 ~= 0 then
				addr_stack @a2, frame.cfg
				t0 = mem64[a2 + cli.CFG_FLAGS]
				movi @t1, cli.CFGF_ALL
				t0 |= t1
				mem64[a2 + cli.CFG_FLAGS] = t0
			end

			invoke toml.discover_and_load
			if r0 == 0 then
				movi @r0, -32002
				addr.near @r1, srv_e_planfail
				goto .opl_ret
			end
			invoke toml.discover_std

			movi @a0, cli.VERB_PLAN
			addr_stack @a1, frame.cfg
			invoke cli.should_build_all_bins
			if r0 == 2 then
				movi @r0, -32002
				addr.near @r1, srv_e_planfail
				goto .opl_ret
			end
			if r0 == 1 then
				a2 = mem64[state + sapphire.ST_OUT_CAP]
				if a2 <=u 1 then
					movi @r0, -32002
					addr.near @r1, srv_e_planfail
					goto .opl_ret
				end
				a2 -= 1
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				a1 = mem64[state + sapphire.ST_OUT_LEN]
				addr_stack @a3, frame.cfg
				invoke plan.append_multi_plan_json
				if r1 ~= 0 then
					movi @r0, -32002
					addr.near @r1, srv_e_planfail
					goto .opl_ret
				end
				mem64[state + sapphire.ST_OUT_LEN] = r0
				r0 = 0
				r1 = 0
				goto .opl_ret
			end

			movi @a0, cli.VERB_PLAN
			addr_stack @a1, frame.cfg
			addr_stack @a2, frame.pl
			invoke plan.resolve_build_plan
			if r0 ~= 0 then
				movi @r0, -32002
				addr.near @r1, srv_e_planfail
				goto .opl_ret
			end

			a2 = mem64[state + sapphire.ST_OUT_CAP]
			if a2 <=u 1 then
				movi @r0, -32002
				addr.near @r1, srv_e_planfail
				goto .opl_ret
			end
			a2 -= 1
			a0 = mem64[state + sapphire.ST_OUT_BUF]
			a1 = mem64[state + sapphire.ST_OUT_LEN]
			addr_stack @a3, frame.pl
			invoke plan.append_plan_json
			t0 = mem64[state + sapphire.ST_OUT_CAP]
			t0 -= 1
			if r0 >=u t0 then
				movi @r0, -32002
				addr.near @r1, srv_e_planfail
				goto .opl_ret
			end
			mem64[state + sapphire.ST_OUT_LEN] = r0
			r0 = 0
			r1 = 0
			.opl_ret:
			t0 = mem64[stack + frame.sv_abi]
			mem64[state + sapphire.ST_ABI] = t0
			t0 = mem64[stack + frame.sv_abi_nm]
			mem64[state + sapphire.ST_ABI_NAME] = t0
			t0 = mem64[stack + frame.sv_arch]
			mem64[state + sapphire.ST_ARCH] = t0
			t0 = mem64[stack + frame.sv_fmt]
			mem64[state + sapphire.ST_OUT_FMT] = t0
		end
		ret
	end

align 4
// _serve_exec_tool(arg0=ServeCtx*, arg1=name_cstr, arg2=ps, arg3=pe) -> ret0=code (0=ok, -32601=unknown), ret1=err_cstr
_serve_exec_tool:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let sctx @ abi.s0, nm @ abi.s1, ps @ abi.s2, pe @ abi.s3
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sctx = a0
			nm = a1
			ps = a2
			pe = a3

			// Reset per-request lowering origin counters before each request
			t0 = 0
			mem64[state + sapphire.ST_GEN_ASM_BYTES] = t0
			mem64[state + sapphire.ST_GEN_PARSE_ENTRIES] = t0
			mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES] = t0
			mem64[state + sapphire.ST_DIRECT_HYDRO_MODS] = t0

			// 1. sapphire_api / api.search / api.outline
			a0 = nm
			addr.near @a1, srv_t_api
			invoke sys.streq
			if r0 ~= 0 then
				a0 = sctx
				a1 = ps
				a2 = pe
				invoke _op_api
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_apisrch
			invoke sys.streq
			if r0 ~= 0 then
				a0 = sctx
				a1 = ps
				a2 = pe
				invoke _op_api
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_apiout
			invoke sys.streq
			if r0 ~= 0 then
				a0 = sctx
				a1 = ps
				a2 = pe
				invoke _op_api
				goto .set_ret
			end

			// 2. sapphire_query / query.{abi,ident,symbol,state,scope}
			a0 = nm
			addr.near @a1, srv_t_query
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				a2 = 0
				invoke _op_query
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_qabi
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, query.q_sub_abi
				invoke _op_query
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_qident
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, query.q_sub_ident
				invoke _op_query
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_qsym
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, query.q_sub_symbol
				invoke _op_query
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_qstate
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, query.q_sub_state
				invoke _op_query
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_qscope
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, query.q_sub_scope
				invoke _op_query
				goto .set_ret
			end

			// 3. sapphire_check / check
			a0 = nm
			addr.near @a1, srv_t_check
			invoke sys.streq
			if r0 ~= 0 then
				a0 = sctx
				a1 = ps
				a2 = pe
				invoke _op_check
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_check
			invoke sys.streq
			if r0 ~= 0 then
				a0 = sctx
				a1 = ps
				a2 = pe
				invoke _op_check
				goto .set_ret
			end

			// 3b. sapphire_prove / prove
			a0 = nm
			addr.near @a1, srv_t_prove
			invoke sys.streq
			if r0 ~= 0 then
				a0 = sctx
				a1 = ps
				a2 = pe
				invoke _op_prove
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_prove
			invoke sys.streq
			if r0 ~= 0 then
				a0 = sctx
				a1 = ps
				a2 = pe
				invoke _op_prove
				goto .set_ret
			end

			// 4. sapphire_fix / fix
			a0 = nm
			addr.near @a1, srv_t_fix
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_fix
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_fix
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_fix
				goto .set_ret
			end

			// 5. sapphire_project_open / project.open
			a0 = nm
			addr.near @a1, srv_t_popen
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_project_open
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_popen
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_project_open
				goto .set_ret
			end

			// 6. sapphire_project_apply / project.apply
			a0 = nm
			addr.near @a1, srv_t_papply
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_project_apply
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_papply
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_project_apply
				goto .set_ret
			end

			// 7. sapphire_scaffold / scaffold
			a0 = nm
			addr.near @a1, srv_t_scaff
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_scaffold
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_scaff
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_scaffold
				goto .set_ret
			end

			// 8. sapphire_plan / plan
			a0 = nm
			addr.near @a1, srv_t_plan
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_plan
				goto .set_ret
			end
			a0 = nm
			addr.near @a1, srv_m_plan
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				invoke _op_plan
				goto .set_ret
			end

			movi @r0, -32601
			addr.near @r1, srv_e_nometh
			.set_ret:
		end
		ret
	end

align 4
// _serve_dispatch(arg0=ServeCtx*, arg1=line_ptr, arg2=line_len) — handles 1 JSON-RPC 2.0 / MCP request line
_serve_dispatch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, lptr @ abi.s1, lend @ abi.s2, ps @ abi.s3, pe @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ids: u64, ide: u64, meth: u64, tmp_p: u64, tmp_l: u64, arg_s: u64, arg_e: u64, tnm: u64, pver: u64), align 16
			sctx = a0
			lptr = a1
			lend = a1
			lend += a2

			// Validate root JSON object first (-32700 on invalid JSON, -32600 on non-object root)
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

			// Parse "id" (raw JSON token), "method" (string), and "params" (object)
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

			// JSON-RPC 2.0 / MCP notifications (no "id"): handle shutdown side-effect, emit 0 bytes!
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

			// ---- 1. ping ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_ping
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				t0 = mem64[sctx + ServeCtx.mcp_mode]
				if t0 ~= 0 then
					addr.near @a0, srv_s_empty_obj
				else
					addr.near @a0, srv_r_pong
				end
				invoke sys.out_cstr
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 2. initialize (MCP handshake if --mcp OR params.protocolVersion present; else raw) ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_init
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_pver
				invoke _js_find_key
				a0 := r0
				a1 := r1
				invoke _js_decode_str
				mem64[stack + frame.pver] = r0
				t0 = mem64[sctx + ServeCtx.mcp_mode]
				t0 |= r0
				if t0 ~= 0 then
					// Switch context into MCP mode if client negotiated MCP protocolVersion
					t1 = 1
					mem64[sctx + ServeCtx.mcp_mode] = t1
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					invoke _rpc_ok_prefix
					addr.near @a0, srv_mcp_init1
					invoke sys.out_cstr
					a0 = mem64[stack + frame.pver]
					if a0 == 0 then
						addr.near @a0, srv_mcp_pver
					else
						t1:32 = mem8[a0]
						if t1:32 == 0 then
							addr.near @a0, srv_mcp_pver
						end
					end
					invoke sys.out_json_cstr
					addr.near @a0, srv_mcp_init2
					invoke sys.out_cstr
					addr.near @a0, srv_rpc_end1
					invoke sys.out_cstr
				else
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					invoke _rpc_ok_prefix
					addr.near @a0, srv_r_init
					invoke sys.out_cstr
					addr.near @a0, srv_rpc_end1
					invoke sys.out_cstr
				end
				goto .sd_flush
			end

			// ---- 3. shutdown ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_shut
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 0
				mem64[sctx + ServeCtx.running] = t0
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				t0 = mem64[sctx + ServeCtx.mcp_mode]
				if t0 ~= 0 then
					addr.near @a0, srv_s_empty_obj
				else
					addr.near @a0, srv_r_shut
				end
				invoke sys.out_cstr
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 4. MCP tools/list ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_tlist
			invoke sys.streq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				invoke _rpc_ok_prefix
				addr.near @a0, srv_mcp_tools_list
				invoke sys.out_cstr
				addr.near @a0, srv_rpc_end1
				invoke sys.out_cstr
				goto .sd_flush
			end

			// ---- 5. MCP tools/call ----
			a0 = mem64[stack + frame.meth]
			addr.near @a1, srv_m_tcall
			invoke sys.streq
			if r0 ~= 0 then
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_name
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
				mem64[stack + frame.tnm] = r0

				// Verify tool name has "sapphire_" prefix (official MCP catalog)
				a0 := r0
				addr.near @a1, srv_t_pfx
				a2 = 0
				while a2 <u 9 do
					t0:32 = mem8[a0 + a2]
					t1:32 = mem8[a1 + a2]
					if t0:32 ~= t1:32 then
						a0 = mem64[stack + frame.ids]
						a1 = mem64[stack + frame.ide]
						movi @a2, -32602
						addr.near @a3, srv_e_unktool
						invoke _rpc_err_emit
						goto .sd_flush
					end
					a2 += 1
				end

				// Extract optional params.arguments (must be object or omitted/null)
				a0 = ps
				a1 = pe
				addr.near @a2, srv_k_args
				invoke _js_find_key
				if r0 == 0 then
					addr.near @t0, srv_s_empty_obj
					mem64[stack + frame.arg_s] = t0
					t0 += 2
					mem64[stack + frame.arg_e] = t0
				else
					mem64[stack + frame.arg_e] = r1
					a0 := r0
					a1 := r1
					invoke _js_skip_ws
					t0 = mem64[stack + frame.arg_e]
					if r0 >=u t0 then
						addr.near @t0, srv_s_empty_obj
						mem64[stack + frame.arg_s] = t0
						t0 += 2
						mem64[stack + frame.arg_e] = t0
					else
						t1:32 = mem8[r0]
						if t1:32 == '{' then
							mem64[stack + frame.arg_s] = r0
						elseif t1:32 == 'n' then
							addr.near @t0, srv_s_empty_obj
							mem64[stack + frame.arg_s] = t0
							t0 += 2
							mem64[stack + frame.arg_e] = t0
						else
							a0 = mem64[stack + frame.ids]
							a1 = mem64[stack + frame.ide]
							movi @a2, -32602
							addr.near @a3, srv_e_badpar
							invoke _rpc_err_emit
							goto .sd_flush
						end
					end
				end

				a0 = sctx
				a1 = mem64[stack + frame.tnm]
				a2 = mem64[stack + frame.arg_s]
				a3 = mem64[stack + frame.arg_e]
				invoke _serve_exec_tool
				if r0 == 0 then
					a1 = mem64[state + sapphire.ST_OUT_LEN]
					mem64[stack + frame.tmp_l] = a1
					a0 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.strndup
					a2 := r0
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					a3 = mem64[stack + frame.tmp_l]
					a4 = 0
					invoke _serve_emit_mcp_result
					goto .sd_flush
				end
				movi @t0, -32601
				if r0 == t0 then
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32602
					addr.near @a3, srv_e_unktool
					invoke _rpc_err_emit
					goto .sd_flush
				end
				movi @t0, -32602
				if r0 == t0 then
					a3 = r1
					a0 = mem64[stack + frame.ids]
					a1 = mem64[stack + frame.ide]
					movi @a2, -32602
					invoke _rpc_err_emit
					goto .sd_flush
				end
				// Domain/IO error -> structured MCP tool error (isError: true)
				mem64[stack + frame.tmp_p] = r1
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				addr.near @a0, srv_j_err_o
				invoke sys.out_cstr
				a0 = mem64[stack + frame.tmp_p]
				invoke sys.out_json_cstr
				a0 = '}'
				invoke sys.out_push_byte
				a1 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.tmp_l] = a1
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				invoke sys.strndup
				a2 := r0
				a0 = mem64[stack + frame.ids]
				a1 = mem64[stack + frame.ide]
				a3 = mem64[stack + frame.tmp_l]
				a4 = 1
				invoke _serve_emit_mcp_result
				goto .sd_flush
			end

			// ---- 6. Raw JSON-RPC 2.0 dispatch (api.*, query.*, check, fix, project.*, scaffold) ----
			a0 = sctx
			a1 = mem64[stack + frame.meth]
			a2 = ps
			a3 = pe
			invoke _serve_exec_tool
			if r0 == 0 then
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
			a3 := r1
			a2 := r0
			a0 = mem64[stack + frame.ids]
			a1 = mem64[stack + frame.ide]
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sctx: u8[ServeCtx.SIZE], snap: u8[sapphire.ST_SIZE], lcap: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64, eof_f: u64), align 16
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
			t0 = 0
			mem64[a1 + ServeCtx.diag_cache] = t0
			mem64[a1 + ServeCtx.diag_seq] = t0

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

			invoke storage.release_compilation

			t0 = mem64[stack + frame.eof_f]
			if t0 ~= 0 then
				goto .srv_exit
			end
			goto .srv_loop

			.srv_exit:
			addr_stack @a1, frame.sctx
			rlen = mem64[a1 + ServeCtx.diag_cache]
			if rlen ~= 0 then
				rpos = 0
				while rpos <u SERVE_DIAG_SLOTS do
					t1 = rpos
					t0 = ServeDiagEntry.SIZE
					t1 *= t0
					t1 += rlen
					a0 = mem64[t1 + ServeDiagEntry.dep_blob_ptr]
					a1 = mem64[t1 + ServeDiagEntry.dep_blob_len]
					if a0 ~= 0 then
						invoke sys.munmap_anon
					end
					rpos += 1
				end
				a0 = rlen
				movi @a1, SERVE_DIAG_MMAP_SZ
				invoke sys.munmap_anon
			end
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
srv_r_init:      byte "{\"server\":\"sapphire\",\"version\":\"2.1.0\",\"methods\":[\"ping\",\"initialize\",\"shutdown\",\"api.search\",\"api.outline\",\"query.abi\",\"query.ident\",\"query.symbol\",\"query.state\",\"query.scope\",\"check\",\"prove\",\"fix\",\"project.open\",\"project.apply\",\"scaffold\",\"plan\",\"tools/list\",\"tools/call\"]}", 0
srv_r_shut:      byte "{\"shutdown\":true}", 0

srv_s_lbrace:    byte "{", 0
srv_s_rbrace:    byte "}", 0
srv_s_rbrack:    byte "]", 0
srv_s_comma:     byte ",", 0

srv_k_queries:   byte "queries", 0
srv_k_files:     byte "files", 0
srv_k_kind:      byte "kind", 0
srv_k_name:      byte "name", 0
srv_k_target:    byte "target", 0
srv_k_line:      byte "line", 0
srv_k_prefix:    byte "prefix", 0
srv_k_in:        byte "in", 0
srv_k_out:       byte "out", 0
srv_k_save:      byte "save", 0
srv_k_locals:    byte "locals", 0
srv_k_hydro:     byte "hydro", 0
srv_k_fields:    byte "fields", 0
srv_k_layout:    byte "layout", 0
srv_k_layer:     byte "layer", 0
srv_k_regions:   byte "regions", 0
srv_k_pver:      byte "protocolVersion", 0
srv_k_args:      byte "arguments", 0

srv_m_qabi:      byte "query.abi", 0
srv_m_qsym:      byte "query.symbol", 0
srv_m_qstate:    byte "query.state", 0
srv_m_qscope:    byte "query.scope", 0
srv_m_scaff:     byte "scaffold", 0
srv_m_plan:      byte "plan", 0
srv_m_tlist:     byte "tools/list", 0
srv_m_tcall:     byte "tools/call", 0

srv_t_pfx:       byte "sapphire_", 0
srv_t_api:       byte "sapphire_api", 0
srv_t_query:     byte "sapphire_query", 0
srv_t_check:     byte "sapphire_check", 0
srv_t_fix:       byte "sapphire_fix", 0
srv_t_popen:     byte "sapphire_project_open", 0
srv_t_papply:    byte "sapphire_project_apply", 0
srv_t_scaff:     byte "sapphire_scaffold", 0
srv_t_plan:      byte "sapphire_plan", 0
srv_t_prove:     byte "sapphire_prove", 0
srv_m_prove:     byte "prove", 0
srv_k_bin:       byte "bin", 0
srv_k_all:       byte "all", 0
srv_k_prove:     byte "prove", 0
srv_k_trans_val: byte "trans_val", 0
srv_k_profile:   byte "profile", 0
srv_k_solver:    byte "solver", 0
srv_k_xcheck:    byte "cross_check", 0
srv_k_sbudget:   byte "solver_budget", 0
srv_k_emit_vapor: byte "emit_vapor", 0
srv_k_chk_mem:   byte "check_mem", 0
srv_k_chk_arith: byte "check_arith", 0
srv_k_chk_ct:    byte "check_ct", 0
srv_v_verified:  byte "verified", 0
srv_arg_json:    byte "--json", 0
srv_arg_target:  byte "--target", 0
srv_arg_only:    byte "--only", 0
srv_arg_profile: byte "--profile", 0
srv_arg_prove:   byte "--prove", 0
srv_arg_trans_val: byte "--trans-val", 0
srv_arg_chk_mem: byte "--check-mem", 0
srv_arg_chk_arith: byte "--check-arith", 0
srv_arg_chk_ct:  byte "--check-ct", 0
srv_arg_cu:      byte "--check-unemitted", 0
srv_arg_stdpin:  byte "--std-pin", 0
srv_arg_solver:  byte "--solver", 0
srv_arg_xcheck:  byte "--cross-check", 0
srv_arg_vapor:   byte "--emit-vapor", 0
srv_arg_sbudget: byte "--solver-budget", 0
srv_arg_nocache: byte "--no-cache", 0
srv_arg_cachedir: byte "--cache-dir", 0
srv_arg_std:     byte "-S", 0
srv_arg_basedir: byte "--base-dir", 0
srv_e_planfail:  byte "plan resolution failed", 0
srv_e_provefail: byte "formal verification failed", 0

srv_j_srchs:     byte "\"searches\":[", 0
srv_j_outls:     byte "\"outlines\":[", 0
srv_j_files:     byte ",\"files\":[", 0
srv_j_files_obj: byte "{\"files\":[", 0
srv_j_c_ok:      byte ",\"ok\":", 0
srv_j_err_o:     byte "{\"ok\":false,\"error\":", 0
srv_j_err_rd:    byte ",\"error\":\"cannot read file\"}", 0
srv_j_err_rd_okf: byte ",\"ok\":false,\"error\":\"cannot read file\"}", 0

srv_mcp_pver:    byte "2024-11-05", 0
srv_mcp_init1:   byte "{\"protocolVersion\":", 0
srv_mcp_init2:   byte ",\"capabilities\":{\"tools\":{}},\"serverInfo\":{\"name\":\"sapphire\",\"version\":\"2.1.0\"}}", 0
srv_mcp_tc1:     byte "{\"content\":[{\"type\":\"text\",\"text\":", 0
srv_mcp_tc_ok:   byte "}],\"isError\":false}}\n", 0
srv_mcp_tc_err:  byte "}],\"isError\":true}}\n", 0

srv_mcp_tools_list:
	byte "{\"tools\":["
	byte "{\"name\":\"sapphire_api\",\"description\":\"Search warm std/ API index (query/queries) and/or outline .asm files (file/files). Returns compact JSON.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"query\":{\"type\":\"string\"},\"queries\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"file\":{\"type\":\"string\"},\"files\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"filter\":{\"type\":\"string\"}}}},"
	byte "{\"name\":\"sapphire_query\",\"description\":\"Query ABI register maps (abi), identifier legality (ident), symbol metadata (symbol), line register state (state), or legal identifiers in scope (scope).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"kind\":{\"type\":\"string\",\"enum\":[\"abi\",\"ident\",\"symbol\",\"state\",\"scope\"]},\"targets\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"target\":{\"type\":\"string\"},\"names\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"name\":{\"type\":\"string\"},\"file\":{\"type\":\"string\"},\"symbol\":{\"type\":\"string\"},\"line\":{\"type\":[\"integer\",\"string\"]},\"prefix\":{\"type\":\"string\"}},\"required\":[\"kind\"]}},"
	byte "{\"name\":\"sapphire_check\",\"description\":\"Check .asm or .hydro files or inline assembly across one or more target ABIs (supports formal verification via prove/trans_val/profile=verified).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"file\":{\"type\":\"string\"},\"files\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"source\":{\"type\":\"string\"},\"target\":{\"type\":\"string\"},\"targets\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"only\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"profile\":{\"type\":\"string\",\"enum\":[\"fast\",\"strict\",\"stdlib\",\"verified\"]},\"prove\":{\"type\":\"boolean\"},\"trans_val\":{\"type\":\"boolean\"},\"solver\":{\"type\":\"string\"},\"cross_check\":{\"type\":\"string\"},\"solver_budget\":{\"type\":\"integer\"},\"emit_vapor\":{\"type\":\"string\"},\"check_mem\":{\"type\":\"boolean\"},\"check_arith\":{\"type\":\"boolean\"},\"check_ct\":{\"type\":\"boolean\"},\"check_unemitted\":{\"type\":\"boolean\"},\"std_pin\":{\"type\":\"boolean\"},\"pin_safe\":{\"type\":\"boolean\"}}}},"
	byte "{\"name\":\"sapphire_prove\",\"description\":\"Run formal SMT verification (using embedded Unown by default) with CLI --json parity.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"file\":{\"type\":\"string\"},\"files\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"source\":{\"type\":\"string\"},\"target\":{\"type\":\"string\"},\"targets\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"only\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"profile\":{\"type\":\"string\",\"enum\":[\"fast\",\"strict\",\"stdlib\",\"verified\"]},\"trans_val\":{\"type\":\"boolean\"},\"solver\":{\"type\":\"string\"},\"cross_check\":{\"type\":\"string\"},\"solver_budget\":{\"type\":\"integer\"},\"emit_vapor\":{\"type\":\"string\"},\"check_mem\":{\"type\":\"boolean\"},\"check_arith\":{\"type\":\"boolean\"},\"check_ct\":{\"type\":\"boolean\"},\"check_unemitted\":{\"type\":\"boolean\"},\"std_pin\":{\"type\":\"boolean\"}}}},"
	byte "{\"name\":\"sapphire_fix\",\"description\":\"Proof-gated transactional repair for .asm files (zero auto-weakening, idempotent, multi-ABI).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"file\":{\"type\":\"string\"},\"source\":{\"type\":\"string\"},\"targets\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"only\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"write\":{\"type\":\"boolean\"},\"fix_contracts\":{\"type\":\"boolean\"},\"check_unemitted\":{\"type\":\"boolean\"},\"std_pin\":{\"type\":\"boolean\"},\"pin_safe\":{\"type\":\"boolean\"}}}},"
	byte "{\"name\":\"sapphire_project_open\",\"description\":\"Open a lossless editable routine/struct projection lens with BLAKE3 hashes, byte spans, and callees.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"file\":{\"type\":\"string\"},\"symbol\":{\"type\":\"string\"}},\"required\":[\"file\",\"symbol\"]}},"
	byte "{\"name\":\"sapphire_project_apply\",\"description\":\"Optimistic-locked, proof-gated splice of an edited routine/struct projection back into its canonical .asm file.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"file\":{\"type\":\"string\"},\"symbol\":{\"type\":\"string\"},\"expected_file_hash\":{\"type\":\"string\"},\"view\":{\"type\":\"string\"},\"contract\":{\"type\":\"string\"},\"body\":{\"type\":\"string\"},\"targets\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"auto_fix\":{\"type\":\"boolean\"},\"fix_contracts\":{\"type\":\"boolean\"},\"require_proof\":{\"type\":\"boolean\"},\"write\":{\"type\":\"boolean\"},\"check_unemitted\":{\"type\":\"boolean\"},\"std_pin\":{\"type\":\"boolean\"},\"pin_safe\":{\"type\":\"boolean\"}},\"required\":[\"file\",\"symbol\"]}},"
	byte "{\"name\":\"sapphire_scaffold\",\"description\":\"Generate contract-ready single-tab Sapphire boilerplate (routine, struct, module, or contract).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"kind\":{\"type\":\"string\",\"enum\":[\"routine\",\"struct\",\"module\",\"contract\"]},\"name\":{\"type\":\"string\"},\"file\":{\"type\":\"string\"},\"symbol\":{\"type\":\"string\"},\"target\":{\"type\":\"string\"},\"in\":{\"type\":[\"integer\",\"string\"]},\"out\":{\"type\":[\"integer\",\"string\"]},\"save\":{\"type\":[\"integer\",\"string\"]},\"locals\":{\"type\":\"string\"},\"hydro\":{\"type\":\"string\"},\"fields\":{\"type\":\"string\"},\"layout\":{\"type\":\"string\"},\"layer\":{\"type\":\"string\"},\"regions\":{\"type\":\"string\"},\"check_unemitted\":{\"type\":\"boolean\"},\"std_pin\":{\"type\":\"boolean\"}},\"required\":[\"kind\"]}},"
	byte "{\"name\":\"sapphire_plan\",\"description\":\"Resolve the active project build plan and setting origins (same plan as sapphire inspect plan --json).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"bin\":{\"type\":\"string\"},\"file\":{\"type\":\"string\"},\"target\":{\"type\":\"string\"},\"out\":{\"type\":\"string\"},\"all\":{\"type\":\"boolean\"}}}}"
	byte "]}", 0

srv_e_unktool:   byte "unknown tool", 0
srv_e_badtgt:    byte "invalid target ABI", 0
srv_e_qfail:     byte "query failed", 0
srv_e_scfail:    byte "scaffold failed", 0

srv_qi_open:     byte "{\"items\":[", 0
srv_qi_it1:      byte "{\"name\":", 0
srv_qi_it2:      byte ",\"ok\":", 0
srv_qi_rsn:      byte ",\"reason\":", 0
srv_s_rp_nl:     byte ")\n", 0
srv_e_write:     byte "cannot write file", 0

srv_k_report_cache: byte "report_cache", 0
srv_chk_hit: byte ",\"diagnostic_hit\":true}", 0
srv_chk_miss: byte ",\"diagnostic_hit\":false}", 0
srv_chk_ok:      byte "{\"ok\":", 0
srv_chk_err:     byte ",\"errors\":", 0
srv_chk_vio:     byte ",\"violations\":", 0
srv_chk_unp:     byte ",\"unproven\":", 0
srv_chk_fnd:     byte ",\"findings\":", 0
srv_chk_prv:     byte ",\"proven\":", 0
srv_chk_reused:  byte ",\"reused_fns\":", 0
srv_chk_lowered: byte ",\"lowered_fns\":", 0
srv_chk_relinked: byte ",\"relinked_fns\":", 0
srv_chk_reproved: byte ",\"reproved_fns\":", 0
srv_chk_phits:   byte ",\"proof_hits\":", 0
srv_chk_ef:      byte ",\"error_file\":", 0
srv_chk_el:      byte ",\"error_line\":", 0
srv_chk_em:      byte ",\"error_message\":", 0

srv_pj_1:        byte "{\"file\":", 0
srv_pj_sym:      byte ",\"symbol\":", 0
srv_pj_fh:       byte ",\"file_hash\":", 0
srv_pj_cs:       byte ",\"contract_span\":{\"start\":", 0
srv_pj_bs:       byte ",\"body_span\":{\"start\":", 0
srv_pj_end:      byte ",\"end\":", 0
srv_pj_line:     byte ",\"line\":", 0
srv_pj_hash:     byte ",\"hash\":", 0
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
srv_pa_hydro: byte "{\"ok\":false,\"error\":\"project.apply does not support Hydro edits\"}", 0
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
