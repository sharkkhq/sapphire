// Relocatable function-level fragment cache, dependency/override validation,
// and incremental telemetry reporting (shared between fresh builds and serve).
include once "src/state.asm" as st
include once "tools/hydro/defs.asm" as defs

// Record a negative-probe target-override path (deduplicated in ST_NEG_PROBES).
contract record_neg_probe
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Compute separate iface_hash[32], impl_hash[32], proof_hash[32], frag_key[32]
// for a Hydro function node (arg0=DirectCtx*, arg1=fn_node_idx, arg2=FragCapture*).
// Returns 1 on success, 0 if function is not fragment-cacheable.
contract compute_fn_identities
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Load & validate a cached relocatable fragment before lowering/encoding.
// arg0=FragCapture* (with frag_key populated). Returns LoadedFrag* or 0 on miss.
contract try_load_frag
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Atomically store a validated relocatable fragment (arg0=FragCapture*, arg1=LoadedFrag*).
// Returns 1 on publish, 0 on skip/failure.
contract store_frag
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Record an incremental per-function event into ST_CACHE_FN_LOG.
// arg0=sym_name, arg1=mod_idx, arg2=CFN_ACT_*, arg3=reason_cstr
contract record_fn_event
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Emit observed incremental cache report JSON (to ST_CACHE_REPORT_PATH or stderr).
// Returns 1 when disabled or successful, 0 when writing the report fails.
contract emit_cache_report
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Capture current compilation's dependency + negative-probe blob for shared
// invalidation between fresh builds and warm `serve` sessions.
// arg0=root_path -> ret0=blob_ptr (0 on failure), ret1=blob_len
contract capture_dep_blob
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

// Validate a dependency + negative-probe blob (arg0=blob_ptr, arg1=blob_len).
// Returns 1 if all deps match digests and all negative probes remain absent, 0 otherwise.
contract validate_dep_blob
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _node
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _copy
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _append
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _text
	inputs abi.arg0, abi.arg1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _word
	inputs abi.arg0, abi.arg1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _grow
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _dependency
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _blob_add
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _blob_size
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _publish_frag
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _source
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _scan
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _has
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _layout
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _path
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _corrupt
	inputs abi.arg0, abi.arg1, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _type
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _sym
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _function
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _aliases
	inputs abi.arg0, abi.arg1, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _walk
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _inline
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _json
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_copy:
	do
		let dst @ abi.arg0, src @ abi.arg1, length @ abi.arg2, t0 @ abi.t0
		while length >=u 8 do
			t0 = mem64[src]
			mem64[dst] = t0
			dst += 8
			src += 8
			length -= 8
		end
		while length ~= 0 do
			t0 = mem8[src]
			mem8[dst] = t0
			dst += 1
			src += 1
			length -= 1
		end
		ret
	end

align 4
_append:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		if a2 == 0 then
			ret
		end
		if a1 == 0 then
			ret
		end
		tail_invoke blake3.update
	end

align 4
_text:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let hash @ abi.s0, value @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(value: u64), align 16
			hash = a0
			value = a1
			if value == 0 then
				t0 = 0
				mem64[stack + frame.value] = t0
				a0 = hash
				addr_stack @a1, frame.value
				a2 = 8
				invoke blake3.update
			else
				a0 = value
				invoke sys.strlen
				t0 = r0
				a0 = hash
				a1 = value
				a2 = t0
				invoke _append
			end
			a0 = hash
			addr.near @a1, _separator
			a2 = 1
			invoke blake3.update
		end
		ret
	end

align 4
_word:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, locals(value: u64), align 16
			mem64[stack + frame.value] = a1
			addr_stack @a1, frame.value
			a2 = 8
			invoke blake3.update
		end
		ret
	end

align 4
_grow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let old @ abi.s0, length @ abi.s1, stride @ abi.s2, cap @ abi.s3, fresh @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			old = a0
			length = a1
			stride = a2
			cap = a3
			if cap == 0 then
				cap = 8
			else
				cap <<= 1
			end
			a0 = cap
			a0 *= stride
			invoke sys.alloc
			fresh = r0
			if length ~= 0 then
				if old ~= 0 then
					t0 = fresh
					a1 = old
					a2 = length
					a2 *= stride
					a0 = t0
					invoke _copy
				end
			end
			r0 = fresh
			r1 = cap
		end
		ret
	end

align 4
_dependency:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
		let out @ abi.s0, data @ abi.s1, length @ abi.s2, cap @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			out = a1
			a1 = 1
			invoke sys.read_file_ex
			if r0 == 0 then
				goto .done
			end
			data = r0
			length = r1
			cap = a3
			a0 = data
			a1 = length
			a2 = out
			a3 = 32
			invoke blake3.hash
			if cap ~= 0 then
				a0 = data
				a1 = cap
				invoke sys.munmap_anon
			end
			r0 = 1
			.done:
		end
		ret
	end

align 4
_blob_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let blob @ abi.s0, pos @ abi.s1, path @ abi.s2, negative @ abi.s3, length @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			blob = a0
			pos = a1
			path = a2
			negative = a3
			if path == 0 then
				r0 = pos
				goto .done
			end
			a0 = path
			invoke sys.strlen
			if r0 == 0 then
				r0 = pos
				goto .done
			end
			length = r0
			mem64[blob + pos] = length
			pos += 8
			a0 = blob
			a0 += pos
			a1 = path
			a2 = length
			invoke _copy
			pos += length
			if negative == 0 then
				a0 = path
				a1 = blob
				a1 += pos
				invoke _dependency
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				pos += 32
			end
			r0 = pos
			.done:
		end
		ret
	end

align 4
_blob_size:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let length @ abi.s0, list @ abi.s1, index @ abi.s2, root @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			root = a0
			length = 16
			list = mem64[state + st.ST_NEG_PROBES]
			index = 0
			t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			while index <u t0 do
				a0 = mem64[list + index * 8]
				invoke sys.strlen
				length += r0
				length += 8
				index += 1
				t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			end
			index = 0
			t0 = mem64[state + st.ST_MOD_LEN]
			while index <u t0 do
				t0 = mem64[state + st.ST_MODS]
				a0 = index
				movi @a1, st.MOD_SIZE
					a0 *= a1
				t0 += a0
				a0 = mem64[t0 + st.MOD_NORM]
				if a0 ~= 0 then
					invoke sys.strlen
					length += r0
					length += 40
				end
				index += 1
				t0 = mem64[state + st.ST_MOD_LEN]
			end
			index = 0
			t0 = mem64[state + st.ST_DEP_LEN]
			while index <u t0 do
				t0 = mem64[state + st.ST_DEP_LIST]
				a0 = mem64[t0 + index * 8]
				invoke sys.strlen
				length += r0
				length += 40
				index += 1
				t0 = mem64[state + st.ST_DEP_LEN]
			end
			index = 0
			t0 = mem64[state + st.ST_INCBIN_LEN]
			while index <u t0 do
				t0 = mem64[state + st.ST_INCBINS]
				a0 = index
				movi @a1, st.IB_SIZE
					a0 *= a1
				t0 += a0
				a0 = mem64[t0 + st.IB_PATH]
				invoke sys.strlen
				length += r0
				length += 40
				index += 1
				t0 = mem64[state + st.ST_INCBIN_LEN]
			end
			if root == 0 then
				goto .done
			end
			a0 = root
			invoke sys.strlen
			length += r0
			length += 40
			.done:
			r0 = length
		end
		ret
	end

align 4
_node:
	do
		let h @ abi.arg0, id @ abi.arg1, p @ abi.t0, r @ abi.ret0
		p = id
		p >>= defs.NODE_PAGE_SHIFT
		p <<= 3
		h = mem64[h + defs.State.nodes]
		h = mem64[h + p]
		id &= defs.NODE_PAGE_MASK
		id <<= 6
		h += id
		r := h
		ret
	end

align 4
_sym:
	do
		let h @ abi.arg0, id @ abi.arg1, p @ abi.t0, r @ abi.ret0
		p = id
		p >>= defs.SYM_PAGE_SHIFT
		p <<= 3
		h = mem64[h + defs.State.syms]
		h = mem64[h + p]
		id &= defs.SYM_PAGE_MASK
		id <<= 6
		h += id
		r := h
		ret
	end

align 4
_type:
	do
		let h @ abi.arg0, id @ abi.arg1, p @ abi.t0, r @ abi.ret0
		p = id
		p >>= defs.TYPE_PAGE_SHIFT
		p <<= 3
		h = mem64[h + defs.State.types]
		h = mem64[h + p]
		id &= defs.TYPE_PAGE_MASK
		id <<= 5
		h += id
		r := h
		ret
	end

align 4
_inline:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let h @ abi.s0, n @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(expr: u64), align 16
			h = a0
			invoke _node
			n = r0
			t0 = mem32[n + defs.AstNode.flags]
			t0 &= defs.NFLG_INLINE
			if t0 ~= 0 then
				goto .yes
			end
			a0 = h
			a1 = mem32[n + defs.AstNode.d]
			if a1 ~= 0 then
				invoke _sym
				t0 = mem32[r0 + defs.Sym.flags]
				movi @a1, defs.SFLG_INLINE
				t0 &= a1
				if t0 ~= 0 then
					goto .yes
				end
			end
			t0 = mem64[state + st.ST_OPT_LEVEL]
			if t0 <u st.OPT_LVL_SAFE then
				goto .no
			end
			t0 = mem32[n + defs.AstNode.flags]
			t0 &= defs.NFLG_NOINLINE
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[n + defs.AstNode.flags]
			t0 &= defs.NFLG_HAS_CALLS
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[n + defs.AstNode.a]
			if t0 ~= 0 then
				t0 = mem64[state + st.ST_OPT_LEVEL]
				if t0 <u st.OPT_LVL_SAFE then
					goto .no
				end
			end
			a0 = h
			a1 = mem32[n + defs.AstNode.c]
			if a1 == 0 then
				goto .no
			end
			invoke _node
			a1 = mem32[r0 + defs.AstNode.a]
			if a1 == 0 then
				goto .no
			end
			a0 = h
			invoke _node
			t0 = mem32[r0 + defs.AstNode.kind]
			if t0 ~= defs.NK_RETURN then
				goto .no
			end
			t0 = mem32[r0 + defs.AstNode.next]
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[r0 + defs.AstNode.b]
			if t0 ~= 0 then
				goto .no
			end
			a1 = mem32[r0 + defs.AstNode.a]
			if a1 == 0 then
				goto .no
			end
			a0 = h
			invoke _node
			mem64[stack + frame.expr] = r0
			t0 = mem32[r0 + defs.AstNode.kind]
			if t0 == defs.NK_INT_LIT then
				goto .yes
			elseif t0 == defs.NK_BOOL_LIT then
				goto .yes
			elseif t0 == defs.NK_NIL_LIT then
				goto .yes
			elseif t0 == defs.NK_IDENT then
				goto .yes
			elseif t0 == defs.NK_BINARY then
				t0 = mem32[r0 + defs.AstNode.op]
				if t0 == defs.OP_ADD then
					t0 = mem64[stack + frame.expr]
					a0 = h
					a1 = mem32[t0 + defs.AstNode.a]
					invoke _node
					t0 = mem32[r0 + defs.AstNode.kind]
					if t0 ~= defs.NK_IDENT then
						goto .no
					end
					t0 = mem64[stack + frame.expr]
					a0 = h
					a1 = mem32[t0 + defs.AstNode.b]
					invoke _node
					t0 = mem32[r0 + defs.AstNode.kind]
					if t0 == defs.NK_INT_LIT then
						goto .yes
					end
				end
			end
			goto .no
			.yes:
			r0 = 1
			goto .done
			.no:
			r0 = 0
			.done:
		end
		ret
	end

align 4
_function:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let h @ abi.s0, id @ abi.s1, hash @ abi.s2, mode @ abi.s3, n @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(value: u64, path: u64[2]), align 16
			h = a0
			id = a1
			hash = a2
			mode = a3
			// The trailing hash-context word is a caller-local active-function stack.
			t0 = mem64[hash + blake3.Blake3Ctx.SIZE]
			mem64[stack + frame.path + 8] = t0
			while t0 ~= 0 do
				a0 = mem64[t0]
				if a0 == id then
					goto .done
				end
				t0 = mem64[t0 + 8]
			end
			mem64[stack + frame.path] = id
			addr_stack @t0, frame.path
			mem64[hash + blake3.Blake3Ctx.SIZE] = t0
			a0 = h
			a1 = id
			invoke _node
			n = r0
			a0 = hash
			a1 = mem64[n + defs.AstNode.ptr]
			a2 = mem64[n + defs.AstNode.len]
			invoke _append
			a0 = hash
			t0 = mem32[n + defs.AstNode.flags]
			movi @a1, defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C | defs.NFLG_EXTERN_ASM | defs.NFLG_EXPORT | defs.NFLG_METHOD
			t0 &= a1
			a1 = t0
			invoke _word
			a0 = h
			a1 = mem32[n + defs.AstNode.a]
			a2 = hash
			a3 = 1
			invoke _walk
			a0 = h
			a1 = mem32[n + defs.AstNode.b]
			a2 = hash
			a3 = 1
			invoke _walk
			a0 = h
			a1 = mem32[n + defs.AstNode.op]
			a2 = hash
			a3 = 1
			invoke _walk
			a0 = h
			a1 = mem32[n + defs.AstNode.c]
			if a1 ~= 0 then
				invoke _node
				a1 = mem32[r0 + defs.AstNode.a]
				while a1 ~= 0 do
					mem64[stack + frame.value] = a1
					a0 = h
					invoke _node
					t0 = mem32[r0 + defs.AstNode.kind]
					if t0 ~= defs.NK_FN_CONTRACT then
						break
					end
					a0 = h
					a1 = mem64[stack + frame.value]
					a2 = hash
					a3 = 1
					invoke _walk
					a0 = h
					a1 = mem64[stack + frame.value]
					invoke _node
					a1 = mem32[r0 + defs.AstNode.next]
				end
			end
			if mode == 0 then
				a0 = h
				a1 = mem32[n + defs.AstNode.c]
				a2 = hash
				a3 = 0
				invoke _walk
			end
			t0 = mem64[stack + frame.path + 8]
			mem64[hash + blake3.Blake3Ctx.SIZE] = t0
			.done:
			r0 = 1
		end
		ret
	end

align 4
_aliases:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let hash @ abi.s0, entry @ abi.s1, target @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			hash = a1
			t0 = mem64[state + st.ST_MOD_LEN]
			if a0 >=u t0 then
				goto .done
			end
			invoke core.mod_ptr
			entry = mem64[r0 + st.MOD_ALIASES]
			while entry ~= 0 do
				a0 = hash
				a1 = mem64[entry + st.MA_NAME]
				invoke _text
				target = mem64[entry + st.MA_TARGET]
				a0 = hash
				a1 = target
				invoke _word
				t0 = mem64[state + st.ST_MOD_LEN]
				if target <u t0 then
					a0 = target
					invoke core.mod_ptr
					a1 = mem64[r0 + st.MOD_NORM]
					a0 = hash
					invoke _text
				end
				entry = mem64[entry + st.MA_NEXT]
			end
			.done:
		end
		ret
	end

align 4
_walk:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let h @ abi.s0, id @ abi.s1, hash @ abi.s2, mode @ abi.s3, n @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(field: u64), align 16
			.start:
			if a1 == 0 then
				goto .done
			end
			t0 = mem64[a0 + defs.State.node_cnt]
			if a1 >=u t0 then
				goto .done
			end
			h = a0
			id = a1
			hash = a2
			mode = a3
			invoke _node
			n = r0
			a0 = hash
			a1 = mem32[n + defs.AstNode.kind]
			invoke _word
			a0 = hash
			a1 = mem32[n + defs.AstNode.op]
			invoke _word
			a0 = hash
			a1 = mem64[n + defs.AstNode.val]
			invoke _word
			a0 = hash
			a1 = mem64[n + defs.AstNode.ptr]
			a2 = mem64[n + defs.AstNode.len]
			invoke _append
			t0 = mem32[n + defs.AstNode.kind]
			if t0 == defs.NK_TY_NAME then
				a0 = h
				a1 = mem32[n + defs.AstNode.type_id]
				a2 = hash
				invoke _layout
			end
			t0 = mem32[n + defs.AstNode.kind]
			if t0 == defs.NK_IDENT then
				a0 = h
				a1 = mem32[n + defs.AstNode.d]
				if a1 ~= 0 then
					invoke _sym
					t0 = mem32[r0 + defs.Sym.kind]
					if t0 == defs.SYMK_CONST then
						t0 = r0
						a0 = hash
						a1 = mem64[t0 + defs.Sym.val]
						invoke _word
					end
				end
			end
			t0 = mem32[n + defs.AstNode.kind]
			if t0 == defs.NK_FN_CONTRACT then
				if mode == 1 then
					a0 = h
					a1 = mem32[n + defs.AstNode.a]
					a2 = hash
					a3 = 0
					invoke _walk
					goto .done
				end
			end
			if mode == 1 then
				t0 = mem32[n + defs.AstNode.kind]
				if t0 == defs.NK_PARAM then
					a0 = h
					a1 = mem32[n + defs.AstNode.a]
					a2 = hash
					a3 = 1
					invoke _walk
					goto .next
				end
				t0 = mem32[n + defs.AstNode.kind]
				if t0 == defs.NK_TY_PTR then
					a0 = h
					a1 = mem32[n + defs.AstNode.a]
					a2 = hash
					a3 = 1
					invoke _walk
				end
				goto .done
			end
			t0 = mem32[n + defs.AstNode.kind]
			if t0 == defs.NK_FLOAT_LIT then
				a0 = hash
				a1 = mem32[n + defs.AstNode.a]
				invoke _word
				goto .next
			elseif t0 == defs.NK_SHADER_META then
				a0 = hash
				a1 = mem32[n + defs.AstNode.a]
				invoke _word
				a0 = hash
				a1 = mem32[n + defs.AstNode.b]
				invoke _word
				a0 = hash
				a1 = mem32[n + defs.AstNode.c]
				invoke _word
				a0 = hash
				a1 = mem32[n + defs.AstNode.d]
				invoke _word
				goto .next
			elseif t0 == defs.NK_INT_LIT then
				goto .next
			elseif t0 == defs.NK_BOOL_LIT then
				goto .next
			elseif t0 == defs.NK_NIL_LIT then
				goto .next
			elseif t0 == defs.NK_STR_LIT then
				goto .next
			elseif t0 == defs.NK_IDENT then
				goto .next
			elseif t0 == defs.NK_ENUM_DOT then
				goto .next
			elseif t0 == defs.NK_TY_NAME then
				goto .next
			elseif t0 == defs.NK_RAW_ASM then
				goto .next
			elseif t0 == defs.NK_MOD_VERSION then
				goto .next
			elseif t0 == defs.NK_REGION_ALIGN then
				goto .next
			elseif t0 == defs.NK_BREAK then
				goto .next
			elseif t0 == defs.NK_CONTINUE then
				goto .next
			end
			a0 = h
			a1 = mem32[n + defs.AstNode.a]
			a2 = hash
			a3 = 0
			invoke _walk
			a0 = h
			a1 = mem32[n + defs.AstNode.b]
			a2 = hash
			a3 = 0
			invoke _walk
			t0 = mem32[n + defs.AstNode.kind]
			if t0 == defs.NK_IF then
				goto .third
			elseif t0 == defs.NK_LOCAL2 then
				goto .third
			elseif t0 == defs.NK_MATCH then
				goto .third
			elseif t0 == defs.NK_FOR_RANGE then
				goto .third
			elseif t0 == defs.NK_CONST_IF then
				goto .third
			elseif t0 == defs.NK_CONST_FOR then
				goto .third
			elseif t0 == defs.NK_SUBSPAN then
				goto .third
			end
			goto .third_done
			.third:
			a0 = h
			a1 = mem32[n + defs.AstNode.c]
			a2 = hash
			a3 = 0
			invoke _walk
			.third_done:
			t0 = mem32[n + defs.AstNode.kind]
			if t0 == defs.NK_CALL then
				goto .callee
			elseif t0 == defs.NK_METHOD_CALL then
				goto .callee
			end
			goto .next
			.callee:
				a0 = h
				a1 = mem32[n + defs.AstNode.d]
				if a1 ~= 0 then
					invoke _sym
					a1 = mem32[r0 + defs.Sym.node_id]
					if a1 ~= 0 then
						mem64[stack + frame.field] = a1
						a0 = h
						invoke _inline
						t0 = r0
						a1 = mem64[stack + frame.field]
						a0 = h
						a2 = hash
						a3 = 1
						if t0 ~= 0 then
							a3 = 0
						end
						invoke _function
					end
				end
			.next:
			a0 = h
			a1 = mem32[n + defs.AstNode.next]
			a2 = hash
			a3 = mode
			goto .start
			.done:
			r0 = 1
		end
		ret
	end

align 4
_source:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let h @ abi.s0, src @ abi.s1, end_p @ abi.s2, line @ abi.s3, hash @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start: u64, limit: u64), align 16
			h = a0
			hash = a2
			invoke _node
			line = mem32[r0 + defs.AstNode.line]
			t0 = mem32[r0 + defs.AstNode.next]
			t1 = 0
			if t0 ~= 0 then
				a0 = h
				a1 = t0
				invoke _node
				t1 = mem32[r0 + defs.AstNode.line]
			end
			mem64[stack + frame.limit] = t1
			src = mem64[h + defs.State.src_ptr]
			end_p = mem64[h + defs.State.src_len]
			if src == 0 then
				goto .done
			end
			end_p += src
			t0 = 1
			while src <u end_p do
				if t0 == line then
					break
				end
				t1 = mem8[src]
				if t1 == 10 then
					t0 += 1
				end
				src += 1
			end
			mem64[stack + frame.start] = src
			while src <u end_p do
				t1 = mem64[stack + frame.limit]
				if t1 ~= 0 then
					if t0 == t1 then
						break
					end
				end
				t1 = mem8[src]
				if t1 == 10 then
					t0 += 1
				end
				src += 1
			end
			a0 = hash
			a1 = mem64[stack + frame.start]
			a2 = src
			a2 -= a1
			invoke _append
			.done:
		end
		ret
	end

align 4
_has:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let blob @ abi.s0, end_p @ abi.s1, path @ abi.s2, cur @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(length: u64), align 16
			blob = a0
			end_p = a1
			path = a2
			cur = 16
			while cur <u end_p do
				t0 = mem64[blob + cur]
				mem64[stack + frame.length] = t0
				cur += 8
				a0 = path
				invoke sys.strlen
				t0 = mem64[stack + frame.length]
				if r0 == t0 then
					a0 = blob
					a0 += cur
					a1 = path
					t1 = 0
					while t1 <u t0 do
						t0 = mem8[a0 + t1]
						a2 = mem8[a1 + t1]
						if t0 ~= a2 then
							break
						end
						t1 += 1
						t0 = mem64[stack + frame.length]
					end
					if t1 == t0 then
						r0 = 1
						goto .done
					end
				end
				cur += t0
				cur += 32
			end
			r0 = 0
			.done:
		end
		ret
	end

align 4
_scan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, ctx @ abi.s1, src @ abi.s2, end_p @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(name: u64, length: u64, fresh: u64, cap: u64), align 16
			path = a0
			ctx = a1
			t0 = 0
			mem64[stack + frame.cap] = t0
			a1 = 1
			invoke sys.read_file_ex
			if r0 == 0 then
				goto .done
			end
			src = r0
			mem64[stack + frame.cap] = a3
			end_p = src
			end_p += r1
			cur = src
			while cur <u end_p do
				t0 = mem8[cur]
				if t0 == 32 then
					cur += 1
					continue
				end
				if t0 == 9 then
					cur += 1
					continue
				end
				if t0 == '/' then
					goto .line
				end
				t0 = mem8[cur]
				if t0 == 'i' then
					t0 = end_p
					t0 -= cur
					if t0 <u 8 then
						goto .line
					end
					t0 = mem8[cur + 1]
					if t0 == 'm' then
						t0 = mem8[cur + 2]
						if t0 == 'p' then
							cur += 6
							goto .keyword
						end
					elseif t0 == 'n' then
						t0 = mem8[cur + 2]
						if t0 == 'c' then
							cur += 7
							goto .keyword
						end
					end
				end
				goto .line
				.keyword:
				while cur <u end_p do
					t0 = mem8[cur]
					if t0 == 34 then
						break
					end
					if t0 == 10 then
						goto .line
					end
					cur += 1
				end
				if cur >=u end_p then
					goto .done
				end
				cur += 1
				mem64[stack + frame.name] = cur
				while cur <u end_p do
					t0 = mem8[cur]
					if t0 == 34 then
						break
					end
					cur += 1
				end
				if cur >=u end_p then
					goto .done
				end
				t0 = cur
				t1 = mem64[stack + frame.name]
				t0 -= t1
				mem64[stack + frame.length] = t0
				a0 = t0
				a0 += 1
				invoke sys.alloc
				mem64[stack + frame.fresh] = r0
				a0 := r0
				a1 = mem64[stack + frame.name]
				a2 = mem64[stack + frame.length]
				invoke _copy
				t0 = mem64[stack + frame.fresh]
				t1 = mem64[stack + frame.length]
				a0 = 0
				mem8[t0 + t1] = a0
				a0 = path
				a1 = mem64[stack + frame.fresh]
				invoke core_decl.resolve_inc_path
				if r0 == 0 then
					goto .line
				end
				mem64[stack + frame.fresh] = r0
				a0 := r0
				invoke sys.file_exists
				if r0 == 0 then
					goto .line
				end
				a0 = mem64[ctx]
				a1 = mem64[ctx + 8]
				a2 = mem64[stack + frame.fresh]
				invoke _has
				if r0 ~= 0 then
					goto .line
				end
				a0 = mem64[stack + frame.fresh]
				invoke sys.strlen
				mem64[stack + frame.length] = r0
				t0 = mem64[ctx + 8]
				t1 = mem64[stack + frame.length]
				t0 += t1
				t0 += 40
				t1 = mem64[ctx + 24]
				if t0 >u t1 then
					a0 = t0
					a0 <<= 1
					invoke sys.alloc
					mem64[stack + frame.name] = r0
					a0 := r0
					a1 = mem64[ctx]
					a2 = mem64[ctx + 8]
					invoke _copy
					t0 = mem64[ctx + 8]
					t1 = mem64[stack + frame.length]
					t0 += t1
					t0 += 40
					t0 <<= 1
					mem64[ctx + 24] = t0
					t0 = mem64[stack + frame.name]
					mem64[ctx] = t0
				end
				a0 = mem64[ctx]
				a1 = mem64[ctx + 8]
				a2 = mem64[stack + frame.fresh]
				a3 = 0
				invoke _blob_add
				if r0 == 0 then
					goto .line
				end
				mem64[ctx + 8] = r0
				t0 = mem64[ctx + 16]
				t0 += 1
				mem64[ctx + 16] = t0
				a0 = mem64[stack + frame.fresh]
				a1 = ctx
				invoke _scan
			.line:
			while cur <u end_p do
				t0 = mem8[cur]
				cur += 1
				if t0 == 10 then
					break
				end
			end
		end
		.done:
		t0 = mem64[stack + frame.cap]
		if t0 ~= 0 then
			a0 = src
			a1 = t0
			invoke sys.munmap_anon
		end
		r0 = 1
		end
		ret
	end

align 4
_layout:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let h @ abi.s0, ty @ abi.s1, hash @ abi.s2, sym @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			h = a0
			hash = a2
			if a1 == 0 then
				goto .done
			end
			invoke _type
			ty = r0
			a0 = hash
			a1 = mem32[ty + defs.TypeDesc.kind]
			invoke _word
			a0 = hash
			a1 = mem32[ty + defs.TypeDesc.size]
			invoke _word
			a0 = hash
			a1 = mem32[ty + defs.TypeDesc.align]
			invoke _word
			t0 = mem32[ty + defs.TypeDesc.kind]
			if t0 == defs.TY_STRUCT then
				goto .fields
			elseif t0 == defs.TY_ENUM then
				goto .fields
			end
			goto .done
			.fields:
			a0 = hash
			a1 = mem32[ty + defs.TypeDesc.count]
			invoke _word
			a0 = hash
			a1 = mem64[ty + defs.TypeDesc.name_ptr]
			invoke _text
			sym = mem32[ty + defs.TypeDesc.elem]
			while sym ~= 0 do
				a0 = h
				a1 = sym
				invoke _sym
				sym = r0
				a0 = hash
				a1 = mem64[sym + defs.Sym.name_ptr]
				a2 = mem64[sym + defs.Sym.name_len]
				invoke _append
				a0 = hash
				a1 = mem32[sym + defs.Sym.slot]
				invoke _word
				a0 = hash
				a1 = mem64[sym + defs.Sym.val]
				invoke _word
				a0 = hash
				a1 = mem64[sym + defs.Sym.aux]
				invoke _word
				t0 = mem32[ty + defs.TypeDesc.kind]
				if t0 == defs.TY_STRUCT then
					a0 = h
					a1 = mem32[sym + defs.Sym.type_id]
					invoke _type
					t0 = r0
					a0 = hash
					a1 = mem32[t0 + defs.TypeDesc.size]
					invoke _word
					a0 = h
					a1 = mem32[sym + defs.Sym.type_id]
					invoke _type
					t0 = r0
					a0 = hash
					a1 = mem32[t0 + defs.TypeDesc.align]
					invoke _word
				end
				sym = mem32[sym + defs.Sym.next_field]
			end
			.done:
		end
		ret
	end

align 4
_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let key @ abi.s0, name @ abi.s1, index @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			key = a0
			a0 = state
			invoke cache.resolve_dir
			a0 := r0
			addr.near @a1, _frag_dir
			invoke sys.path_join
			name = r0
			a0 = 72
			invoke sys.alloc
			index = r0
			a0 = key
			a1 = index
			invoke cache_policy.hex_encode32
			a0 = index
			a1 = 64
			a2 = 71
			addr.near @a3, _frag_ext
			invoke sys.buf_append_cstr
			a0 = name
			a1 = index
			invoke sys.path_join
		end
		ret
	end

align 4
_corrupt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let cap @ abi.s0
		frame save abi.lr, abi.s0, align 16
			cap = a1
			if a0 ~= 0 then
				invoke sys.unlink_file
			end
			if cap ~= 0 then
				addr.near @t0, _corrupt_reason
				mem64[cap + st.FragCapture.reason] = t0
			end
			addr.near @t0, _corrupt_reason
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
		end
		ret
	end

align 4
_publish_frag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, data @ abi.s1, length @ abi.s2, dest @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			path = a0
			data = a2
			length = a3
			a0 = length
			a0 += 40
			invoke sys.alloc
			dest = r0
			movi @t0, cache_policy.MAGIC_FRAG_V3
			mem32[dest] = t0:32
			t0 = cache_policy.ENVELOPE_VER_FRAG
			mem32[dest + 4] = t0:32
			a0 = data
			a1 = length
			a2 = dest
			a2 += 8
			a3 = 32
			invoke blake3.hash
			a0 = dest
			a0 += 40
			a1 = data
			a2 = length
			invoke _copy
			a0 = path
			a1 = dest
			a2 = length
			a2 += 40
			invoke cache._write_file_atomic
			if r0 == 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

align 4
_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let data @ abi.s0, pos @ abi.s1, value @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			data = a0
			pos = a1
			value = a2
			t0 = 34
			mem8[data + pos] = t0
			pos += 1
			if value ~= 0 then
				t0 = mem8[value]
				while t0 ~= 0 do
					t0 = mem8[value]
					if t0 == 34 then
						t0 = 92
						mem8[data + pos] = t0
						pos += 1
						t0 = 34
					elseif t0 == 92 then
						t0 = 92
						mem8[data + pos] = t0
						pos += 1
					elseif t0 <u 32 then
						t0 = 32
					end
					mem8[data + pos] = t0
					pos += 1
					value += 1
					t0 = mem8[value]
				end
			end
			t0 = 34
			mem8[data + pos] = t0
			pos += 1
			t0 = 0
			mem8[data + pos] = t0
			r0 = pos
		end
		ret
	end

align 4
record_neg_probe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let path @ abi.s0, list @ abi.s1, length @ abi.s2, index @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				goto .done
			end
			invoke sys.canon_path
			path = r0
			if path == 0 then
				goto .done
			end
			list = mem64[state + st.ST_NEG_PROBES]
			length = mem64[state + st.ST_NEG_PROBE_LEN]
			index = 0
			while index <u length do
				a0 = path
				a1 = mem64[list + index * 8]
				invoke sys.streq
				if r0 ~= 0 then
					goto .done
				end
				index += 1
			end
			t0 = mem64[state + st.ST_NEG_PROBE_CAP]
			if length >=u t0 then
				a0 = list
				a1 = length
				a2 = 8
				a3 = t0
				invoke _grow
				list = r0
				mem64[state + st.ST_NEG_PROBES] = list
				mem64[state + st.ST_NEG_PROBE_CAP] = r1
			end
			mem64[list + length * 8] = path
			length += 1
			mem64[state + st.ST_NEG_PROBE_LEN] = length
			.done:
		end
		ret
	end

align 4
compute_fn_identities:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, fn @ abi.s1, cap @ abi.s2, hydro @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(hash: u8[blake3.Blake3Ctx.SIZE], active: u64, value: u64), align 16
			ctx = a0
			fn = a1
			cap = a2
			if ctx == 0 then
				goto .bad
			end
			t0 = mem64[state + st.ST_DEFOGGER_PATH]
			if t0 ~= 0 then
				goto .bad
			end
			if cap == 0 then
				goto .bad
			end
			if fn == 0 then
				goto .bad
			end
			t0 = 0
			mem64[cap + st.FragCapture.cacheable] = t0
			addr.near @t0, _absent
			mem64[cap + st.FragCapture.reason] = t0
			hydro = mem64[ctx + 8]
			if hydro == 0 then
				goto .bad
			end
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_DISABLED
			if t0 ~= 0 then
				goto .bad
			end
			a0 = hydro
			a1 = fn
			invoke _node
			t0 = mem32[r0 + defs.AstNode.kind]
			if t0 ~= defs.NK_FUNC_DECL then
				goto .bad
			end
			t0 = 0
			mem64[stack + frame.active] = t0
			addr_stack @a0, frame.hash
			invoke blake3.init
			addr_stack @a0, frame.hash
			a1 = mem64[ctx + 32]
			invoke _text
			a0 = hydro
			a1 = fn
			addr_stack @a2, frame.hash
			a3 = 1
			invoke _function
			addr_stack @a0, frame.hash
			a1 = cap
			a1 += st.FragCapture.iface_hash
			a2 = 32
			invoke blake3.finish
			addr_stack @a0, frame.hash
			invoke blake3.init
			a0 = hydro
			a1 = fn
			addr_stack @a2, frame.hash
			a3 = 0
			invoke _function
			a0 = mem64[ctx + 16]
			addr_stack @a1, frame.hash
			invoke _aliases
			t0 = mem64[state + st.ST_DEFOGGER_PATH]
			if t0 ~= 0 then
				a0 = hydro
				a1 = fn
				invoke _node
				a1 = mem32[r0 + defs.AstNode.line]
				addr_stack @a0, frame.hash
				invoke _word
			end
			a0 = hydro
			a1 = fn
			addr_stack @a2, frame.hash
			invoke _source
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_ARCH]
			invoke _word
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_ABI]
			invoke _word
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_OPT_LEVEL]
			invoke _word
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_GPU]
			invoke _word
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_OUT_FMT]
			invoke _word
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_HYDRO_LOWER_MODE]
			invoke _word
			addr_stack @a0, frame.hash
			movi @a1, st.SAPPHIRE_VER_MAJOR | (st.SAPPHIRE_VER_MINOR << 16) | (st.SAPPHIRE_VER_PATCH << 32)
			invoke _word
			addr_stack @a0, frame.hash
			a1 = mem64[ctx + 32]
			invoke _text
			a0 = 0
			t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			while a0 <u t0 do
				t0 = mem64[state + st.ST_NEG_PROBES]
				a1 = mem64[t0 + a0 * 8]
				mem64[stack + frame.value] = a0
				addr_stack @a0, frame.hash
				invoke _text
				a0 = mem64[stack + frame.value]
				a0 += 1
				t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			end
			addr_stack @a0, frame.hash
			a1 = cap
			a1 += st.FragCapture.impl_hash
			a2 = 32
			invoke blake3.finish
			addr_stack @a0, frame.hash
			invoke blake3.init
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_SOLVER_ID]
			invoke _text
			addr_stack @a0, frame.hash
			a1 = mem64[state + st.ST_SOLVER_BUDGET]
			invoke _word
			addr_stack @a0, frame.hash
			a1 = cap
			a1 += st.FragCapture.iface_hash
			a2 = 32
			invoke blake3.update
			addr_stack @a0, frame.hash
			a1 = cap
			a1 += st.FragCapture.impl_hash
			a2 = 32
			invoke blake3.update
			addr_stack @a0, frame.hash
			a1 = cap
			a1 += st.FragCapture.proof_hash
			a2 = 32
			invoke blake3.finish
			addr_stack @a0, frame.hash
			invoke blake3.init
			addr_stack @a0, frame.hash
			addr.near @a1, _magic_text
			a2 = 4
			invoke blake3.update
			a0 = mem64[ctx + 32]
			invoke sys.strlen
			t0 = r0
			addr_stack @a0, frame.hash
			a1 = mem64[ctx + 32]
			a2 = t0
			invoke _append
			a0 = mem64[cap + st.FragCapture.sym_name]
			invoke sys.strlen
			t0 = r0
			addr_stack @a0, frame.hash
			a1 = mem64[cap + st.FragCapture.sym_name]
			a2 = t0
			invoke _append
			addr_stack @a0, frame.hash
			a1 = cap
			a1 += st.FragCapture.impl_hash
			a2 = 32
			invoke blake3.update
			addr_stack @a0, frame.hash
			a1 = cap
			a1 += st.FragCapture.frag_key
			a2 = 32
			invoke blake3.finish
			t0 = 1
			mem64[cap + st.FragCapture.cacheable] = t0
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

align 4
try_load_frag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cap @ abi.s0, path @ abi.s1, data @ abi.s2, end_p @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(digest: u8[32], loaded: u64, count: u64, stride: u64, item: u64, dest: u64), align 16
			cap = a0
			path = 0
			if cap == 0 then
				goto .miss
			end
			t0 = mem64[cap + st.FragCapture.cacheable]
			if t0 == 0 then
				goto .miss
			end
			a0 = cap
			a0 += st.FragCapture.frag_key
			invoke _path
			path = r0
			a0 = path
			invoke cache.read_artifact
			if r0 == 0 then
				goto .miss
			end
			data = r0
			end_p = data
			end_p += r1
			a0 = data
			a1 := r1
			movi @a2, cache_policy.MAGIC_FRAG_V3
			a3 = cache_policy.ENVELOPE_VER_FRAG
			invoke cache_policy.validate_envelope_header
			if r0 == 0 then
				goto .corrupt
			end
			a0 = data
			a0 += cache_policy.ENVELOPE_HDR_SIZE
			a1 = end_p
			a1 -= a0
			addr_stack @a2, frame.digest
			a3 = 32
			invoke blake3.hash
			a0 = data
			a0 += 8
			addr_stack @a1, frame.digest
			invoke cache_policy.hash_eq32
			if r0 == 0 then
				goto .corrupt
			end
			data += cache_policy.ENVELOPE_HDR_SIZE
			a0 = data
			a1 = end_p
			a1 -= data
			a2 = 0
			invoke cache_policy.validate_frag_header
			if r0 == 0 then
				goto .corrupt
			end
			cur = data
			cur += cache_policy.FRAG_HDR_SIZE
			mem64[stack + frame.item] = cur
			t0 = mem64[data + cache_policy.FragHeaderView.sym_name_len]
			cur += t0
			cur += 1
			a0 = cur
			a1 = mem64[data + cache_policy.FragHeaderView.dep_blob_len]
			invoke validate_dep_blob
			if r0 == 0 then
				t0 = mem64[state + st.ST_CACHE_MISS_REASON]
				addr.near @t1, _override
				if t0 == t1 then
					goto .miss
				end
				addr.near @t1, _input_changed
				if t0 == t1 then
					goto .miss
				end
				goto .corrupt
			end
			t0 = mem64[data]
			cur += t0
			a0 = st.LoadedFrag.SIZE
			invoke sys.alloc
			mem64[stack + frame.loaded] = r0
			t0 = cur
			mem64[r0 + st.LoadedFrag.code_ptr] = t0
			t0 = mem64[data + 8]
			mem64[r0 + st.LoadedFrag.code_len] = t0
			cur += t0
			t0 = mem64[stack + frame.item]
			mem64[r0 + st.LoadedFrag.sym_name] = t0
			t0 = mem64[data + 32]
			mem64[r0 + st.LoadedFrag.align_pow2] = t0
			t0 = mem64[data + 40]
			mem64[r0 + st.LoadedFrag.align_fill] = t0
			t0 = mem64[data + 48]
			mem64[r0 + st.LoadedFrag.mod_idx] = t0
			t0 = mem64[data + 56]
			mem64[r0 + st.LoadedFrag.stmt_count] = t0
			t0 = mem64[data + 64]
			mem64[r0 + st.LoadedFrag.cost_stack] = t0
			t0 = mem64[data + 72]
			mem64[r0 + st.LoadedFrag.cost_spills] = t0
			t0 = mem64[data + 80]
			mem64[r0 + st.LoadedFrag.cost_calls] = t0
			t0 = mem64[data + 88]
			mem64[r0 + st.LoadedFrag.cost_flags] = t0
			t0 = mem64[data + 96]
			mem64[r0 + st.LoadedFrag.proof_status] = t0
			t0 = mem64[data + 16]
			mem64[stack + frame.count] = t0
			mem64[r0 + st.LoadedFrag.fixup_len] = t0
			mem64[stack + frame.dest] = t0
			if t0 ~= 0 then
				a0 = t0
				movi @t1, st.FragFixup.SIZE
				a0 *= t1
				invoke sys.alloc
				mem64[stack + frame.dest] = r0
			end
			t0 = mem64[stack + frame.dest]
			t1 = mem64[stack + frame.loaded]
			mem64[t1 + st.LoadedFrag.fixups] = t0
			t0 = st.FragFixup.SIZE
			mem64[stack + frame.stride] = t0
			goto .list
			.fix_done:
			t0 = mem64[data + 24]
			t1 = end_p
			t1 -= cur
			t1 >>= 4
			if t0 >u t1 then
				goto .corrupt
			end
			mem64[stack + frame.count] = t0
			t0 = mem64[stack + frame.loaded]
			t1 = mem64[data + 24]
			mem64[t0 + st.LoadedFrag.smap_len] = t1
			mem64[stack + frame.dest] = t1
			if t1 ~= 0 then
				a0 = t1
				movi @t1, st.FragSrcMap.SIZE
				a0 *= t1
				invoke sys.alloc
				mem64[stack + frame.dest] = r0
			end
			t0 = mem64[stack + frame.dest]
			t1 = mem64[stack + frame.loaded]
			mem64[t1 + st.LoadedFrag.smaps] = t0
			t0 = st.FragSrcMap.SIZE
			mem64[stack + frame.stride] = t0
			goto .list
			.map_done:
			if cur ~= end_p then
				goto .corrupt
			end
			r0 = mem64[stack + frame.loaded]
			goto .done
			.list:
			t0 = mem64[stack + frame.count]
			if t0 == 0 then
				goto .list_done
			end
			t1 = end_p
			t1 -= cur
			t0 = mem64[stack + frame.stride]
			if t0 >u t1 then
				goto .corrupt
			end
			a0 = mem64[stack + frame.dest]
			mem64[stack + frame.item] = a0
			a1 = cur
			a2 = t0
			invoke _copy
			t0 = mem64[stack + frame.stride]
			cur += t0
			t1 = end_p
			t1 -= cur
			if t1 <u 8 then
				goto .corrupt
			end
			t0 = mem64[cur]
			cur += 8
			if t0 == 0 then
				goto .corrupt
			end
			t1 = end_p
			t1 -= cur
			if t0 >=u t1 then
				goto .corrupt
			end
			a0 = mem64[stack + frame.item]
			a1 = mem64[stack + frame.stride]
			a1 -= 8
			mem64[a0 + a1] = cur
			cur += t0
			t0 = mem8[cur]
			if t0 ~= 0 then
				goto .corrupt
			end
			cur += 1
			t0 = mem64[stack + frame.dest]
			t1 = mem64[stack + frame.stride]
			t0 += t1
			mem64[stack + frame.dest] = t0
			t0 = mem64[stack + frame.count]
			t0 -= 1
			mem64[stack + frame.count] = t0
			goto .list
			.list_done:
			t0 = mem64[stack + frame.stride]
			movi @t1, st.FragFixup.SIZE
			if t0 == t1 then
				goto .fix_done
			end
			goto .map_done
			.corrupt:
			a0 = path
			a1 = cap
			invoke _corrupt
			.miss:
			r0 = 0
			.done:
		end
		ret
	end

align 4
store_frag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cap @ abi.s0, frag @ abi.s1, data @ abi.s2, pos @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(blob: u64, blob_len: u64, count: u64, item: u64, stride: u64, length: u64, string: u64, total: u64), align 16
			cap = a0
			frag = a1
			if cap == 0 then
				goto .fail
			end
			if frag == 0 then
				goto .fail
			end
			t0 = mem64[cap + st.FragCapture.cacheable]
			if t0 == 0 then
				goto .fail
			end
			a0 = 0
			invoke capture_dep_blob
			if r0 == 0 then
				goto .fail
			end
			mem64[stack + frame.blob] = r0
			mem64[stack + frame.blob_len] = r1
			a0 = r1
			a0 += 112
			t0 = mem64[frag + st.LoadedFrag.code_len]
			a0 += t0
			t0 = mem64[frag + st.LoadedFrag.fixup_len]
			movi @t1, st.FragFixup.SIZE
			t0 *= t1
			a0 += t0
			t0 = mem64[frag + st.LoadedFrag.smap_len]
			movi @t1, st.FragSrcMap.SIZE
			t0 *= t1
			a0 += t0
			a0 += 1
			mem64[stack + frame.total] = a0
			t0 = mem64[frag + st.LoadedFrag.sym_name]
			if t0 ~= 0 then
				a0 = t0
				invoke sys.strlen
				t0 = r0
				t0 += 1
				a0 = mem64[stack + frame.total]
				a0 += t0
				mem64[stack + frame.total] = a0
			end
			t0 = mem64[frag + st.LoadedFrag.fixups]
			mem64[stack + frame.item] = t0
			t0 = mem64[frag + st.LoadedFrag.fixup_len]
			mem64[stack + frame.count] = t0
			t0 = st.FragFixup.SIZE
			mem64[stack + frame.stride] = t0
			goto .size_list
			.size_fix_done:
			t0 = mem64[frag + st.LoadedFrag.smaps]
			mem64[stack + frame.item] = t0
			t0 = mem64[frag + st.LoadedFrag.smap_len]
			mem64[stack + frame.count] = t0
			t0 = st.FragSrcMap.SIZE
			mem64[stack + frame.stride] = t0
			goto .size_list
			.size_map_done:
			a0 = mem64[stack + frame.total]
			goto .alloc
			.size_list:
			t0 = mem64[stack + frame.count]
			if t0 == 0 then
				goto .size_done
			end
			t0 = mem64[stack + frame.item]
			t1 = mem64[stack + frame.stride]
			t1 -= 8
			a0 = mem64[t0 + t1]
			if a0 == 0 then
				goto .fail
			end
			invoke sys.strlen
			t0 = r0
			t0 += 9
			a0 = mem64[stack + frame.total]
			a0 += t0
			mem64[stack + frame.total] = a0
			t0 = mem64[stack + frame.item]
			t1 = mem64[stack + frame.stride]
			t0 += t1
			mem64[stack + frame.item] = t0
			t0 = mem64[stack + frame.count]
			t0 -= 1
			mem64[stack + frame.count] = t0
			goto .size_list
			.size_done:
			t0 = mem64[stack + frame.stride]
			movi @t1, st.FragFixup.SIZE
			if t0 == t1 then
				goto .size_fix_done
			end
			goto .size_map_done
			.alloc:
			invoke sys.alloc
			data = r0
			pos = 112
			t0 = mem64[stack + frame.blob_len]
			mem64[data] = t0
			t0 = mem64[frag + st.LoadedFrag.code_len]
			mem64[data + 8] = t0
			t0 = mem64[frag + st.LoadedFrag.fixup_len]
			mem64[data + 16] = t0
			t0 = mem64[frag + st.LoadedFrag.smap_len]
			mem64[data + 24] = t0
			t0 = mem64[frag + st.LoadedFrag.align_pow2]
			mem64[data + 32] = t0
			t0 = mem64[frag + st.LoadedFrag.align_fill]
			mem64[data + 40] = t0
			t0 = mem64[frag + st.LoadedFrag.mod_idx]
			mem64[data + 48] = t0
			t0 = mem64[frag + st.LoadedFrag.stmt_count]
			mem64[data + 56] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_stack]
			mem64[data + 64] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_spills]
			mem64[data + 72] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_calls]
			mem64[data + 80] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_flags]
			mem64[data + 88] = t0
			a0 = mem64[frag + st.LoadedFrag.proof_status]
			invoke cache_policy.normalize_frag_proof_status
			mem64[data + 96] = r0
			a0 = mem64[frag + st.LoadedFrag.sym_name]
			if a0 == 0 then
				goto .fail
			end
			invoke sys.strlen
			mem64[data + 104] = r0
			mem64[stack + frame.length] = r0
			t0 = r0
			a0 = data
			a0 += pos
			a1 = mem64[frag + st.LoadedFrag.sym_name]
			a2 = t0
			invoke _copy
			t0 = mem64[stack + frame.length]
			pos += t0
			t0 = 0
			mem8[data + pos] = t0
			pos += 1
			a0 = data
			a0 += pos
			a1 = mem64[stack + frame.blob]
			a2 = mem64[stack + frame.blob_len]
			invoke _copy
			t0 = mem64[stack + frame.blob_len]
			pos += t0
			a0 = data
			a0 += pos
			a1 = mem64[frag + st.LoadedFrag.code_ptr]
			a2 = mem64[frag + st.LoadedFrag.code_len]
			invoke _copy
			t0 = mem64[frag + st.LoadedFrag.code_len]
			pos += t0
			t0 = mem64[frag + st.LoadedFrag.fixup_len]
			mem64[stack + frame.count] = t0
			t0 = mem64[frag + st.LoadedFrag.fixups]
			mem64[stack + frame.item] = t0
			t0 = st.FragFixup.SIZE
			mem64[stack + frame.stride] = t0
			goto .list
			.fix_done:
			t0 = mem64[frag + st.LoadedFrag.smap_len]
			mem64[stack + frame.count] = t0
			t0 = mem64[frag + st.LoadedFrag.smaps]
			mem64[stack + frame.item] = t0
			t0 = st.FragSrcMap.SIZE
			mem64[stack + frame.stride] = t0
			goto .list
			.map_done:
			a0 = cap
			a0 += st.FragCapture.frag_key
			invoke _path
			path = r0
			a0 = path
			invoke sys.path_dirname
			a0 := r0
			invoke sys.mkdir_p
			if r0 ~= 0 then
				goto .fail
			end
			a0 = path
			movi @a1, cache_policy.MAGIC_FRAG_V3
			a2 = data
			a3 = pos
			invoke _publish_frag
			goto .done
			.list:
			t0 = mem64[stack + frame.count]
			if t0 == 0 then
				goto .list_done
			end
			a0 = data
			a0 += pos
			a1 = mem64[stack + frame.item]
			a2 = mem64[stack + frame.stride]
			invoke _copy
			t0 = mem64[stack + frame.stride]
			pos += t0
			t0 = mem64[stack + frame.stride]
			t0 -= 8
			a0 = mem64[stack + frame.item]
			a0 = mem64[a0 + t0]
			if a0 == 0 then
				goto .fail
			end
			mem64[stack + frame.string] = a0
			invoke sys.strlen
			mem64[data + pos] = r0
			mem64[stack + frame.length] = r0
			pos += 8
			a0 = data
			a0 += pos
			a1 = mem64[stack + frame.string]
			a2 = mem64[stack + frame.length]
			invoke _copy
			t0 = mem64[stack + frame.length]
			pos += t0
			t0 = 0
			mem8[data + pos] = t0
			pos += 1
			t0 = mem64[stack + frame.item]
			t1 = mem64[stack + frame.stride]
			t0 += t1
			mem64[stack + frame.item] = t0
			t0 = mem64[stack + frame.count]
			t0 -= 1
			mem64[stack + frame.count] = t0
			goto .list
			.list_done:
			t0 = mem64[stack + frame.stride]
			movi @t1, st.FragFixup.SIZE
			if t0 == t1 then
				goto .fix_done
			end
			goto .map_done
			.fail:
			r0 = 0
			.done:
		end
		ret
	end

align 4
record_fn_event:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let list @ abi.s0, length @ abi.s1, entry @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(event: u8[st.CacheFnEvent.SIZE]), align 16
			mem64[stack + frame.event] = a0
			mem64[stack + frame.event + 8] = a1
			mem64[stack + frame.event + 16] = a2
			mem64[stack + frame.event + 24] = a3
			list = mem64[state + st.ST_CACHE_FN_LOG]
			length = mem64[state + st.ST_CACHE_FN_LOG_LEN]
			t0 = mem64[state + st.ST_CACHE_FN_LOG_CAP]
			if length >=u t0 then
				a0 = list
				a1 = length
				a2 = st.CacheFnEvent.SIZE
				a3 = t0
				invoke _grow
				list = r0
				mem64[state + st.ST_CACHE_FN_LOG] = list
				mem64[state + st.ST_CACHE_FN_LOG_CAP] = r1
			end
			entry = length
			entry <<= 5
			entry += list
			a0 = entry
			addr_stack @a1, frame.event
			a2 = st.CacheFnEvent.SIZE
			invoke _copy
			length += 1
			mem64[state + st.ST_CACHE_FN_LOG_LEN] = length
		end
		ret
	end

align 4
emit_cache_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let data @ abi.s0, pos @ abi.s1, index @ abi.s2, count @ abi.s3, event @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, size: u64), align 16
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_REPORT
			a0 = mem64[state + st.ST_CACHE_REPORT_PATH]
			if t0 == 0 then
				if a0 == 0 then
					goto .ok
				end
			end
			mem64[stack + frame.path] = a0
			a0 = 4096
			mem64[stack + frame.size] = a0
			count = mem64[state + st.ST_CACHE_FN_LOG_LEN]
			index = 0
			while index <u count do
				t0 = mem64[state + st.ST_CACHE_FN_LOG]
				event = index
				event <<= 5
				event += t0
				a0 = mem64[event]
				invoke sys.strlen
				t0 = r0
				a0 = mem64[event + 24]
				invoke sys.strlen
				t0 += r0
				t0 <<= 3
				t0 += 64
				a0 = mem64[stack + frame.size]
				a0 += t0
				mem64[stack + frame.size] = a0
				index += 1
			end
			a0 = mem64[stack + frame.size]
			invoke sys.alloc
			data = r0
			pos = 0
			a0 = data
			a1 = pos
			a2 = -1
			addr.near @a3, _report_start
			invoke sys.buf_append_cstr
			pos = r0
			a0 = data
			a1 = pos
			a2 = -1
			t0 = mem64[state + st.ST_CACHE_IMG_HIT]
			if t0 == 0 then
				addr.near @a3, _false
			else
				addr.near @a3, _true
			end
			invoke sys.buf_append_cstr
			pos = r0
			index = 0
			while index <u 11 do
				a0 = data
				a1 = pos
				a2 = -1
				if index == 0 then
					addr.near @a3, _r_frag_hits
				elseif index == 1 then
					addr.near @a3, _r_frag_misses
				elseif index == 2 then
					addr.near @a3, _r_lowered
				elseif index == 3 then
					addr.near @a3, _r_encoded
				elseif index == 4 then
					addr.near @a3, _r_reused
				elseif index == 5 then
					addr.near @a3, _r_relinked
				elseif index == 6 then
					addr.near @a3, _r_reproved
				elseif index == 7 then
					addr.near @a3, _r_proof_hits
				elseif index == 8 then
					addr.near @a3, _r_workers
				elseif index == 9 then
					addr.near @a3, _r_parallel_lowered
				else
					addr.near @a3, _r_status
				end
				invoke sys.buf_append_cstr
				pos = r0
				if index == 10 then
					a0 = mem64[state + st.ST_CACHE_STATUS]
					invoke cache.status_cstr
					t0 = r0
					a0 = data
					a1 = pos
					a2 = t0
					invoke _json
					pos = r0
				else
					if index == 0 then
						t0 = mem64[state + st.ST_CACHE_FRAG_HITS]
					elseif index == 1 then
						t0 = mem64[state + st.ST_CACHE_FRAG_MISSES]
					elseif index == 2 then
						t0 = mem64[state + st.ST_CACHE_LOWERED_FNS]
					elseif index == 3 then
						t0 = mem64[state + st.ST_CACHE_ENCODED_FNS]
					elseif index == 4 then
						t0 = mem64[state + st.ST_CACHE_REUSED_FNS]
					elseif index == 5 then
						t0 = mem64[state + st.ST_CACHE_RELINKED_FNS]
					elseif index == 6 then
						t0 = mem64[state + st.ST_CACHE_REPROVED]
					elseif index == 7 then
						t0 = mem64[state + st.ST_CACHE_PROOF_HITS]
					elseif index == 8 then
						t0 = mem64[state + st.ST_PAR_FN_WORKERS]
					else
						t0 = mem64[state + st.ST_PARALLEL_LOWERED_FNS]
					end
					a0 = data
					a1 = pos
					a2 = -1
					a3 = t0
					invoke sys.buf_append_u64
					pos = r0
				end
				index += 1
			end
			a0 = data
			a1 = pos
			a2 = -1
			addr.near @a3, _r_miss_reason
			invoke sys.buf_append_cstr
			pos = r0
			a0 = data
			a1 = pos
			a2 = mem64[state + st.ST_CACHE_MISS_REASON]
			invoke _json
			pos = r0
			a0 = data
			a1 = pos
			a2 = -1
			addr.near @a3, _r_functions
			invoke sys.buf_append_cstr
			pos = r0
			index = 0
			while index <u count do
				if index ~= 0 then
					a0 = data
					a1 = pos
					a2 = -1
					addr.near @a3, _comma
					invoke sys.buf_append_cstr
					pos = r0
				end
				t0 = mem64[state + st.ST_CACHE_FN_LOG]
				event = index
				event <<= 5
				event += t0
				a0 = data
				a1 = pos
				a2 = -1
				addr.near @a3, _r_name
				invoke sys.buf_append_cstr
				pos = r0
				a0 = data
				a1 = pos
				a2 = mem64[event]
				invoke _json
				pos = r0
				a0 = data
				a1 = pos
				a2 = -1
				addr.near @a3, _r_action
				invoke sys.buf_append_cstr
				pos = r0
				a0 = mem64[event + 16]
				invoke cache_policy.action_cstr
				t0 = r0
				a0 = data
				a1 = pos
				a2 = t0
				invoke _json
				pos = r0
				a0 = data
				a1 = pos
				a2 = -1
				addr.near @a3, _r_reason
				invoke sys.buf_append_cstr
				pos = r0
				a0 = data
				a1 = pos
				a2 = mem64[event + 24]
				invoke _json
				pos = r0
				t0 = '}'
				mem8[data + pos] = t0
				pos += 1
				index += 1
			end
			t0 = ']'
			mem8[data + pos] = t0
			pos += 1
			t0 = '}'
			mem8[data + pos] = t0
			pos += 1
			t0 = 10
			mem8[data + pos] = t0
			pos += 1
			a0 = mem64[stack + frame.path]
			if a0 ~= 0 then
				a1 = data
				a2 = pos
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = mem64[stack + frame.path]
					a1 = 0
					addr.near @a2, _report_error
					invoke sys.diag_err
					r0 = 0
					goto .done
				end
			else
				a0 = 2
				a1 = data
				a2 = pos
				invoke sys.write_fd
			end
			.ok:
			r0 = 1
			.done:
		end
		ret
	end

align 4
capture_dep_blob:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let root @ abi.s0, blob @ abi.s1, pos @ abi.s2, index @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, phase: u64, scan: u64[4]), align 16
			root = a0
			invoke _blob_size
			a0 := r0
			invoke sys.alloc
			blob = r0
			pos = 16
			count = 0
			if root ~= 0 then
				a0 = root
				invoke sys.canon_path
				root = r0
				a0 = blob
				a1 = pos
				a2 = root
				a3 = 0
				invoke _blob_add
				if r0 == 0 then
					goto .fail
				end
				pos = r0
				count += 1
			end
			if root ~= 0 then
				mem64[stack + frame.scan] = blob
				mem64[stack + frame.scan + 8] = pos
				mem64[stack + frame.scan + 16] = count
				a0 = root
				invoke _blob_size
				mem64[stack + frame.scan + 24] = r0
				a0 = root
				addr_stack @a1, frame.scan
				invoke _scan
				blob = mem64[stack + frame.scan]
				pos = mem64[stack + frame.scan + 8]
				count = mem64[stack + frame.scan + 16]
			end
			index = 0
			t0 = 0
			mem64[stack + frame.phase] = t0
			if root == 0 then
				goto .neg
			end
			.mod:
			t0 = mem64[state + st.ST_MOD_LEN]
			if index >=u t0 then
				index = 0
				t0 = 1
				mem64[stack + frame.phase] = t0
				goto .dep
			end
			t0 = mem64[state + st.ST_MODS]
			a0 = index
			movi @a1, st.MOD_SIZE
					a0 *= a1
			t0 += a0
			a0 = mem64[t0 + st.MOD_NORM]
			goto .add
			.dep:
			t0 = mem64[state + st.ST_DEP_LEN]
			if index >=u t0 then
				index = 0
				t0 = 2
				mem64[stack + frame.phase] = t0
				goto .inc
			end
			t0 = mem64[state + st.ST_DEP_LIST]
			a0 = mem64[t0 + index * 8]
			goto .add
			.inc:
			t0 = mem64[state + st.ST_INCBIN_LEN]
			if index >=u t0 then
				goto .neg
			end
			t0 = mem64[state + st.ST_INCBINS]
			a0 = index
			movi @a1, st.IB_SIZE
					a0 *= a1
			t0 += a0
			a0 = mem64[t0 + st.IB_PATH]
			.add:
			if a0 == 0 then
				goto .next
			end
			t0 = mem8[a0]
			if t0 == '<' then
				goto .next
			end
			invoke sys.canon_path
			mem64[stack + frame.path] = r0
			if root ~= 0 then
				a0 = mem64[stack + frame.path]
				a1 = root
				invoke sys.streq
				if r0 ~= 0 then
					goto .next
				end
			end
			a0 = blob
			a1 = pos
			a2 = mem64[stack + frame.path]
			invoke _has
			if r0 ~= 0 then
				goto .next
			end
			a0 = blob
			a1 = pos
			a2 = mem64[stack + frame.path]
			a3 = 0
			invoke _blob_add
			if r0 == 0 then
				goto .fail
			end
			pos = r0
			count += 1
			.next:
			index += 1
			t0 = mem64[stack + frame.phase]
			if t0 == 0 then
				goto .mod
			elseif t0 == 1 then
				goto .dep
			else
				goto .inc
			end
			.neg:
			index = 0
			t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			while index <u t0 do
				t0 = mem64[state + st.ST_NEG_PROBES]
				a0 = blob
				a1 = pos
				a2 = mem64[t0 + index * 8]
				a3 = 1
				invoke _blob_add
				pos = r0
				index += 1
				t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			end
			mem64[blob] = count
			mem64[blob + 8] = index
			r0 = blob
			r1 = pos
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

align 4
validate_dep_blob:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let blob @ abi.s0, end_p @ abi.s1, cur @ abi.s2, count @ abi.s3, negative @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(digest: u8[32], saved: u64, path: u64), align 16
			blob = a0
			t0 = 0
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
			end_p = blob
			end_p += a1
			invoke cache_policy.validate_dep_blob_header
			if r0 == 0 then
				goto .bad
			end
			cur = blob
			cur += cache_policy.DEP_BLOB_HDR_SIZE
			count = mem64[blob]
			negative = 0
			while count ~= 0 do
				goto .entry
				.present:
				count -= 1
			end
			count = mem64[blob + 8]
			negative = 1
			while count ~= 0 do
				goto .entry
				.absent:
				count -= 1
			end
			if cur ~= end_p then
				goto .bad
			end
			r0 = 1
			goto .done
			.entry:
			t0 = end_p
			t0 -= cur
			if t0 <u 8 then
				goto .bad
			end
			t0 = mem64[cur]
			cur += 8
			if t0 == 0 then
				goto .bad
			end
			t1 = end_p
			t1 -= cur
			if t0 >u t1 then
				goto .bad
			end
			if negative == 0 then
				t1 -= t0
				if t1 <u 32 then
					goto .bad
				end
			end
			mem64[stack + frame.saved] = t0
			a0 = t0
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.path] = r0
			a0 := r0
			a1 = cur
			a2 = mem64[stack + frame.saved]
			invoke _copy
			t0 = mem64[stack + frame.saved]
			a0 = mem64[stack + frame.path]
			t1 = 0
			mem8[a0 + t0] = t1
			if negative ~= 0 then
				invoke sys.file_exists
				if r0 ~= 0 then
					addr.near @t0, _override
					mem64[state + st.ST_CACHE_MISS_REASON] = t0
					goto .bad
				end
				t0 = mem64[stack + frame.saved]
			cur += t0
				goto .absent
			end
			addr_stack @a1, frame.digest
			invoke _dependency
			if r0 == 0 then
				addr.near @t0, _input_changed
				mem64[state + st.ST_CACHE_MISS_REASON] = t0
				goto .bad
			end
			t0 = mem64[stack + frame.saved]
			cur += t0
			a0 = cur
			addr_stack @a1, frame.digest
			invoke cache_policy.hash_eq32
			if r0 == 0 then
				addr.near @t0, _input_changed
				mem64[state + st.ST_CACHE_MISS_REASON] = t0
				goto .bad
			end
			cur += 32
			goto .present
			.bad:
			t0 = mem64[state + st.ST_CACHE_MISS_REASON]
			if t0 == 0 then
				addr.near @t0, _corrupt_reason
				mem64[state + st.ST_CACHE_MISS_REASON] = t0
			end
			r0 = 0
			.done:
		end
		ret
	end

_separator: byte 0
_frag_dir: byte "frag", 0
_frag_ext: byte ".scfrg", 0
_absent: byte "cache_miss_absent", 0
_corrupt_reason: byte "cache_corrupt", 0
_override: byte "target_override_added", 0
// Separate keys from fragments that stored a duplicate code length at offset 56.
_magic_text: byte "FRG3", 0

_report_start: byte "{\"image_hit\":", 0
_report_error: byte "failed to write cache report", 0
_r_frag_hits: byte ",\"fragment_hits\":", 0
_r_frag_misses: byte ",\"fragment_misses\":", 0
_r_lowered: byte ",\"lowered_fns\":", 0
_r_encoded: byte ",\"encoded_fns\":", 0
_r_reused: byte ",\"reused_fns\":", 0
_r_relinked: byte ",\"relinked_fns\":", 0
_r_reproved: byte ",\"reproved_fns\":", 0
_r_proof_hits: byte ",\"proof_hits\":", 0
_r_workers: byte ",\"workers_used\":", 0
_r_parallel_lowered: byte ",\"parallel_lowered_fns\":", 0
_r_status: byte ",\"status\":", 0
_r_reason: byte ",\"reason\":", 0
_r_functions: byte ",\"functions\":[", 0
_r_name: byte "{\"name\":", 0
_r_action: byte ",\"action\":", 0
_comma: byte ",", 0
_r_miss_reason: byte ",\"miss_reason\":", 0
_false: byte "false", 0
_true: byte "true", 0
_input_changed: byte "input_dependency_changed", 0
