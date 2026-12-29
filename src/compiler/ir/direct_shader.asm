// src/compiler/ir/direct_shader.asm — Direct Hydro Shader AST -> Sapphire ST_SHADERS Lowering
// Lowers NK_SHADER_DECL and NK_SHADER_EMIT directly into Sapphire's shader IR
// without emitting or parsing generated shader text.
// Pure portable Sapphire assembly (6-ABI pin-safe, EXE1-compatible).

struct ShInlBind, layout=c
	name_ptr: u64
	name_len: u64
	vreg:     u64
end
assert ShInlBind.SIZE == 24

struct ShLowCtx, layout=c
	dctx:           u64 // DirectCtx*
	hstate:         u64 // Hydro defs.State*
	sob:            u8[40] // shdr.SOB_SIZE
	sab:            u8[24] // shdr.SAB_SIZE
	num_locals:     u64
	num_bufs:       u64
	stage:          u64
	had_err:        u64
	in_inline:      u64
	inl_binds:      u64 // *ShInlBind (arena-backed, dynamic growth)
	inl_cnt:        u64
	inl_cap:        u64
	inl_frame_base: u64
	inl_ret_vreg:   u64
	inl_tbase:      u64
end

contract _sh_err
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _lookup_inline
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _try_static_vreg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _push_inline_bind
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _h_node_ptr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _h_sym_ptr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _h_type_ptr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _slice_to_cstr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _slice_eq_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _cmp_op_from_binop
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _cmp_type_from_tid
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _is_f32_tid
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _is_s32_tid
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract _resolve_sys_field
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _type_lanes
	inputs abi.arg0
	outputs abi.ret0
	clobbers flags
	stack_net 0
end

contract _lower_expr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _lower_cond
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _lower_stmt
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _lower_block
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract lower_shader_decl
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract lower_shader_emit
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Hydro AST / Sym / Type Page-Table Accessors (read-only, pin-safe)
// ============================================================================

align 4
// _h_node_ptr(arg0=hstate, arg1=nid) -> ret0=AstNode*
_h_node_ptr:
	do
		let hs @ abi.arg0, nid @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = nid
		t0 >>= defs.NODE_PAGE_SHIFT
		t1 = mem64[hs + defs.State.nodes]
		t0 = mem64[t1 + t0 * 8]
		t1 = nid
		t1 &= defs.NODE_PAGE_MASK
		t1 <<= 6
		r0 := t0
		r0 += t1
		ret
	end

align 4
// _h_sym_ptr(arg0=hstate, arg1=sid) -> ret0=Sym*
_h_sym_ptr:
	do
		let hs @ abi.arg0, sid @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = sid
		t0 >>= defs.SYM_PAGE_SHIFT
		t1 = mem64[hs + defs.State.syms]
		t0 = mem64[t1 + t0 * 8]
		t1 = sid
		t1 &= defs.SYM_PAGE_MASK
		t1 <<= 6
		r0 := t0
		r0 += t1
		ret
	end

align 4
// _h_type_ptr(arg0=hstate, arg1=tid) -> ret0=TypeDesc*
_h_type_ptr:
	do
		let hs @ abi.arg0, tid @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = tid
		t0 >>= defs.TYPE_PAGE_SHIFT
		t1 = mem64[hs + defs.State.types]
		t0 = mem64[t1 + t0 * 8]
		t1 = tid
		t1 &= defs.TYPE_PAGE_MASK
		t1 <<= 5
		r0 := t0
		r0 += t1
		ret
	end

align 4
// _slice_to_cstr(arg0=ptr, arg1=len) -> ret0=cstr (in Sapphire arena)
_slice_to_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			src = a0
			slen = a1
			a0 = slen
			a0 += 1
			invoke sys.alloc
			t0 = 0
			while t0 <u slen do
				t1:32 = mem8[src + t0]
				mem8[r0 + t0] = t1:32
				t0 += 1
			end
			t1 = 0
			mem8[r0 + slen] = t1:32
		end
		ret
	end

align 4
// _slice_eq_cstr(arg0=ptr, arg1=len, arg2=cstr) -> ret0=1/0
_slice_eq_cstr:
	do
		let p @ abi.arg0, n @ abi.arg1, cstr_p @ abi.arg2, bch @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		while t0 <u n do
			t1:32 = mem8[cstr_p + t0]
			if t1:32 == 0 then
				r0 = 0
				ret
			end
			bch:32 = mem8[p + t0]
			if bch:32 ~= t1:32 then
				r0 = 0
				ret
			end
			t0 += 1
		end
		t1:32 = mem8[cstr_p + n]
		if t1:32 == 0 then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

align 4
// _cmp_op_from_binop(arg0=OP_*) -> ret0=SH_CMP_* or -1
_cmp_op_from_binop:
	do
		let op @ abi.arg0, r0 @ abi.ret0
		if op == defs.OP_LT then
			r0 = shdr.SH_CMP_LT
		elseif op == defs.OP_LE then
			r0 = shdr.SH_CMP_LE
		elseif op == defs.OP_GT then
			r0 = shdr.SH_CMP_GT
		elseif op == defs.OP_GE then
			r0 = shdr.SH_CMP_GE
		elseif op == defs.OP_EQ then
			r0 = shdr.SH_CMP_EQ
		elseif op == defs.OP_NEQ then
			r0 = shdr.SH_CMP_NE
		else
			r0 = -1
		end
		ret
	end

align 4
// _is_f32_tid(arg0=tid) -> ret0=1/0
_is_f32_tid:
	do
		let tid @ abi.arg0, r0 @ abi.ret0
		if tid == defs.TY_ID_F32 then
			r0 = 1
		elseif tid == defs.TY_ID_UNTYPED_FLOAT then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

align 4
// _is_s32_tid(arg0=tid) -> ret0=1/0
_is_s32_tid:
	do
		let tid @ abi.arg0, r0 @ abi.ret0
		if tid == defs.TY_ID_I32 then
			r0 = 1
		elseif tid == defs.TY_ID_I64 then
			r0 = 1
		elseif tid == defs.TY_ID_ISIZE then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

align 4
// _cmp_type_from_tid(arg0=hstate, arg1=tid) -> ret0=SH_CMPTYPE_*
_cmp_type_from_tid:
	do
		let hs @ abi.arg0, tid @ abi.arg1, r0 @ abi.ret0
		if tid == defs.TY_ID_F32 then
			r0 = shdr.SH_CMPTYPE_F32
			ret
		elseif tid == defs.TY_ID_UNTYPED_FLOAT then
			r0 = shdr.SH_CMPTYPE_F32
			ret
		elseif tid == defs.TY_ID_I32 then
			r0 = shdr.SH_CMPTYPE_S32
			ret
		elseif tid == defs.TY_ID_I64 then
			r0 = shdr.SH_CMPTYPE_S32
			ret
		elseif tid == defs.TY_ID_ISIZE then
			r0 = shdr.SH_CMPTYPE_S32
			ret
		end
		r0 = shdr.SH_CMPTYPE_U32
		ret
	end

align 4
// _resolve_sys_field(arg0=base_ptr, arg1=base_len, arg2=fld_ptr, arg3=fld_len) -> ret0=SH_SYS_* or -1
_resolve_sys_field:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let bptr @ abi.s0, blen @ abi.s1, fptr @ abi.s2, flen @ abi.s3, base_id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			bptr = a0
			blen = a1
			fptr = a2
			flen = a3
			base_id = -1

			a0 = bptr
			a1 = blen
			addr.near @a2, dsh_s_global_id
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				base_id = shdr.SH_SYS_GLOBAL_ID_X
				goto .rsf_comp3
			end
			a0 = bptr
			a1 = blen
			addr.near @a2, dsh_s_local_id
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				base_id = shdr.SH_SYS_LOCAL_ID_X
				goto .rsf_comp3
			end
			a0 = bptr
			a1 = blen
			addr.near @a2, dsh_s_wg_id
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				base_id = shdr.SH_SYS_WG_ID_X
				goto .rsf_comp3
			end
			a0 = bptr
			a1 = blen
			addr.near @a2, dsh_s_in_pos
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				base_id = shdr.SH_SYS_IN_POS_X
				goto .rsf_comp4
			end
			a0 = bptr
			a1 = blen
			addr.near @a2, dsh_s_in_col
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				base_id = shdr.SH_SYS_IN_COL_X
				goto .rsf_comp4
			end
			a0 = bptr
			a1 = blen
			addr.near @a2, dsh_s_in_uv
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				base_id = shdr.SH_SYS_IN_UV_X
				goto .rsf_comp4
			end
			r0 = -1
			goto .rsf_ret

			.rsf_comp3:
			if flen ~= 1 then
				r0 = -1
				goto .rsf_ret
			end
			t0:32 = mem8[fptr]
			if t0:32 == 'x' then
				r0 = base_id
			elseif t0:32 == 'y' then
				r0 = base_id
				r0 += 1
			elseif t0:32 == 'z' then
				r0 = base_id
				r0 += 2
			else
				r0 = -1
			end
			goto .rsf_ret

			.rsf_comp4:
			if flen ~= 1 then
				r0 = -1
				goto .rsf_ret
			end
			t0:32 = mem8[fptr]
			if t0:32 == 'x' then
				r0 = base_id
			elseif t0:32 == 'y' then
				r0 = base_id
				r0 += 1
			elseif t0:32 == 'z' then
				r0 = base_id
				r0 += 2
			elseif t0:32 == 'w' then
				r0 = base_id
				r0 += 3
			else
				r0 = -1
			end

			.rsf_ret:
		end
		ret
	end

align 4
// _sh_err(arg0=ShLowCtx*, arg1=msg_cstr)
// Records first located shader lowering error into ST_LAST_ERR_FILE/LINE/MSG via sys.diag_err.
_sh_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = mem64[a0 + ShLowCtx.had_err]
			if t0 == 0 then
				t1 = 1
				mem64[a0 + ShLowCtx.had_err] = t1
				a2 = a1
				t1 = mem64[a0 + ShLowCtx.dctx]
				a1 = mem64[a0 + ShLowCtx.sob + shdr.SOB_CUR_LINE]
				if a1 == 0 then
					a1 = 1
				end
				a0 = mem64[t1 + direct_lower.DirectCtx.src_path]
				invoke sys.diag_err
			end
		end
		ret
	end

align 4
// _lookup_inline(arg0=ShLowCtx*, arg1=name_ptr, arg2=name_len) -> (ret0=found 1/0, ret1=vreg)
_lookup_inline:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, nptr @ abi.s1, nlen @ abi.s2, idx @ abi.s3, ep @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sctx = a0
			nptr = a1
			nlen = a2
			idx = mem64[sctx + ShLowCtx.inl_cnt]
			.li_lp:
			t1 = mem64[sctx + ShLowCtx.inl_frame_base]
			if idx <=u t1 then
				r0 = 0
				r1 = 0
				goto .li_ret
			end
			idx -= 1
			t0 = idx
			t1 = ShInlBind.SIZE
			t0 *= t1
			ep = mem64[sctx + ShLowCtx.inl_binds]
			ep += t0
			t0 = mem64[ep + ShInlBind.name_len]
			if t0 == nlen then
				a0 = mem64[ep + ShInlBind.name_ptr]
				a1 = 0
				a2 = 1
				while a1 <u nlen do
					t0:32 = mem8[a0 + a1]
					t1:32 = mem8[nptr + a1]
					if t0:32 ~= t1:32 then
						a2 = 0
						break
					end
					a1 += 1
				end
				if a2 ~= 0 then
					r0 = 1
					r1 = mem64[ep + ShInlBind.vreg]
					goto .li_ret
				end
			end
			goto .li_lp
			.li_ret:
		end
		ret
	end

// _try_static_vreg(arg0=ShLowCtx*, arg1=nid) -> (ret0=ok, ret1=vreg)
// Returns (1, vreg) if expr lives directly in contiguous static vregs (zero temps, zero side effects).
align 4
_try_static_vreg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, np @ abi.s1, hs @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a1 == 0 then
				r0 = 0
				r1 = 0
				goto .tsv_ret
			end
			sctx = a0
			hs = mem64[sctx + ShLowCtx.hstate]
			a0 = hs
			invoke _h_node_ptr
			np = r0
			t0:32 = mem32[np + defs.AstNode.kind]
			if t0 == defs.NK_IDENT then
				t1 = mem64[sctx + ShLowCtx.in_inline]
				if t1 ~= 0 then
					a0 = sctx
					a1 = mem64[np + defs.AstNode.ptr]
					a2 = mem64[np + defs.AstNode.len]
					invoke _lookup_inline
					if r0 ~= 0 then
						goto .tsv_ret
					end
				end
				a1:32 = mem32[np + defs.AstNode.d]
				if a1 == 0 then
					r0 = 0
					r1 = 0
					goto .tsv_ret
				end
				a0 = hs
				invoke _h_sym_ptr
				t1:32 = mem32[r0 + defs.Sym.kind]
				if t1 == defs.SYMK_LOCAL then
					r1:32 = mem32[r0 + defs.Sym.slot]
					r0 = 1
					goto .tsv_ret
				elseif t1 == defs.SYMK_SH_OUTPUT then
					r1:32 = mem32[r0 + defs.Sym.slot]
					r0 = 1
					goto .tsv_ret
				elseif t1 == defs.SYMK_SH_INPUT then
					t0:32 = mem32[r0 + defs.Sym.flags]
					if t0 == defs.SHSEM_VARYINGS then
						r1:32 = mem32[r0 + defs.Sym.slot]
						r0 = 1
						goto .tsv_ret
					end
				end
				r0 = 0
				r1 = 0
				goto .tsv_ret
			elseif t0 == defs.NK_FIELD then
				t1:32 = mem32[np + defs.AstNode.op]
				if t1 == 3 then
					// Struct field on static base
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.a]
					invoke _try_static_vreg
					if r0 ~= 0 then
						t0 = mem64[np + defs.AstNode.val]
						r1 += t0
						goto .tsv_ret
					end
				elseif t1 == 2 then
					// 1-lane swizzle (lane < 4) on static base
					a0:32 = mem32[np + defs.AstNode.type_id]
					invoke _type_lanes
					if r0 == 1 then
						t0 = mem64[np + defs.AstNode.val]
						t0 &= 15
						if t0 <u 4 then
							a0 = sctx
							a1:32 = mem32[np + defs.AstNode.a]
							invoke _try_static_vreg
							if r0 ~= 0 then
								t0 = mem64[np + defs.AstNode.val]
								t0 &= 15
								r1 += t0
								goto .tsv_ret
							end
						end
					end
				end
			elseif t0 == defs.NK_INDEX then
				t1:32 = mem32[np + defs.AstNode.op]
				if t1 == 4 then
					// Const array index on static base
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.a]
					invoke _try_static_vreg
					if r0 ~= 0 then
						t0 = mem64[np + defs.AstNode.val]
						r1 += t0
						goto .tsv_ret
					end
				end
			end
			r0 = 0
			r1 = 0
			.tsv_ret:
		end
		ret
	end

align 4
// _push_inline_bind(arg0=ShLowCtx*, arg1=name_ptr, arg2=name_len, arg3=vreg)
_push_inline_bind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, nptr @ abi.s1, nlen @ abi.s2, vreg @ abi.s3, oldp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, ncap: u64), align 16
			sctx = a0
			nptr = a1
			nlen = a2
			vreg = a3
			t0 = mem64[sctx + ShLowCtx.inl_cnt]
			t1 = mem64[sctx + ShLowCtx.inl_cap]
			mem64[stack + frame.cnt] = t0
			if t0 >=u t1 then
				oldp = mem64[sctx + ShLowCtx.inl_binds]
				if t1 == 0 then
					t1 = 16
				else
					t1 <<= 1
				end
				mem64[stack + frame.ncap] = t1
				a0 = t1
				t0 = ShInlBind.SIZE
				a0 *= t0
				invoke sys.alloc
				a2 = mem64[stack + frame.cnt]
				t0 = 3
				a2 *= t0
				t0 = 0
				while t0 <u a2 do
					t1 = mem64[oldp + t0 * 8]
					mem64[r0 + t0 * 8] = t1
					t0 += 1
				end
				mem64[sctx + ShLowCtx.inl_binds] = r0
				t1 = mem64[stack + frame.ncap]
				mem64[sctx + ShLowCtx.inl_cap] = t1
			end
			t0 = mem64[stack + frame.cnt]
			t1 = t0
			t1 += 1
			mem64[sctx + ShLowCtx.inl_cnt] = t1
			t1 = ShInlBind.SIZE
			t0 *= t1
			t1 = mem64[sctx + ShLowCtx.inl_binds]
			t1 += t0
			mem64[t1 + ShInlBind.name_ptr] = nptr
			mem64[t1 + ShInlBind.name_len] = nlen
			mem64[t1 + ShInlBind.vreg] = vreg
		end
		ret
	end

align 4
// _type_lanes(arg0=type_id) -> ret0=1..4
_type_lanes:
	do
		let tid @ abi.arg0, r0 @ abi.ret0
		if tid == defs.TY_ID_F32X2 then
			r0 = 2
			ret
		elseif tid == defs.TY_ID_I32X2 then
			r0 = 2
			ret
		elseif tid == defs.TY_ID_U32X2 then
			r0 = 2
			ret
		elseif tid == defs.TY_ID_F32X3 then
			r0 = 3
			ret
		elseif tid == defs.TY_ID_I32X3 then
			r0 = 3
			ret
		elseif tid == defs.TY_ID_U32X3 then
			r0 = 3
			ret
		elseif tid == defs.TY_ID_F32X4 then
			r0 = 4
			ret
		elseif tid == defs.TY_ID_I32X4 then
			r0 = 4
			ret
		elseif tid == defs.TY_ID_U32X4 then
			r0 = 4
			ret
		end
		r0 = 1
		ret
	end

contract _buffer_offset
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg5, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_buffer_offset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let sctx @ abi.s0, tbase @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(offset: u64), align 16
			sctx = a0
			tbase = a1
			mem64[stack + frame.offset] = a2
			if a5 >u 4 then
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_MOV_IMM
				a2 = tbase
				a2 += 1
				a3 = 0
				a4 = 0
				invoke shdr.push_op
				a1 = shdr.SH_OP_MUL_U32
				a4 = tbase
				a4 += 1
				a5 = 0
			else
				a1 = shdr.SH_OP_SHL_U32_IMM
				a4 = 0
				a5 = 2
			end
			a0 = sctx
			a0 += ShLowCtx.sob
			a2 = tbase
			a3 = tbase
			invoke shdr.push_op
			a5 = mem64[stack + frame.offset]
			if a5 ~= 0 then
				a5 <<= 2
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_ADD_U32_IMM
				a2 = tbase
				a3 = tbase
				a4 = 0
				invoke shdr.push_op
			end
		end
		ret
	end

contract _buffer_words
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_buffer_words:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let ops @ abi.s0, op @ abi.s1, slot @ abi.s2, offset @ abi.s3, regno @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(left: u64), align 16
			ops = a0
			ops += ShLowCtx.sob
			op = a1
			slot = a2
			offset = a3
			regno = a4
			.loop:
			mem64[stack + frame.left] = a5
			a0 = ops
			a1 = op
			if op == shdr.SH_OP_LOAD_U32 then
				a2 = regno
				a3 = slot
				a4 = offset
			else
				a2 = slot
				a3 = offset
				a4 = regno
			end
			a5 = 0
			invoke shdr.push_op
			a5 = mem64[stack + frame.left]
			if a5 >u 1 then
				a0 = ops
				a1 = shdr.SH_OP_ADD_U32_IMM
				a2 = offset
				a3 = offset
				a4 = 0
				a5 = 4
				invoke shdr.push_op
				regno += 1
				a5 = mem64[stack + frame.left]
				a5 -= 1
				goto .loop
			end
		end
		ret
	end

// ============================================================================
// Direct Expression Lowering -> shdr.push_op
// ============================================================================

align 4
// _lower_expr(arg0=ShLowCtx*, arg1=nid, arg2=dst_vreg, arg3=tbase) -> ret0=1(ok)/0(err)
_lower_expr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, np @ abi.s1, dst @ abi.s2, tbase @ abi.s3, hs @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp0: u64, tmp1: u64, tmp2: u64, tmp3: u64, tmp4: u64, sv_cnt: u64, sv_fb: u64, sv_in: u64, sv_ret: u64, sv_itb: u64, phead: u64, pcur: u64, acur: u64, fbody: u64, nxt_v: u64, va: u64, vb: u64, vc: u64, tb1: u64, tb2: u64, tb3: u64), align 16
			sctx = a0
			dst = a2
			tbase = a3
			hs = mem64[sctx + ShLowCtx.hstate]
			a0 = hs
			// a1 = nid
			invoke _h_node_ptr
			np = r0
			t0:32 = mem32[np + defs.AstNode.line]
			mem64[sctx + ShLowCtx.sob + shdr.SOB_CUR_LINE] = t0

			t0:32 = mem32[np + defs.AstNode.kind]

			// 1. Integer literal
			if t0 == defs.NK_INT_LIT then
				a5 = mem64[np + defs.AstNode.val]
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_MOV_IMM
				a2 = dst
				a3 = 0
				a4 = 0
				invoke shdr.push_op
				goto .le_ok
			end

			// 2. Bool literal
			if t0 == defs.NK_BOOL_LIT then
				a5 = mem64[np + defs.AstNode.val]
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_MOV_IMM
				a2 = dst
				a3 = 0
				a4 = 0
				invoke shdr.push_op
				goto .le_ok
			end

			// 3. Float literal (f32 IEEE-754 bits in AstNode.a)
			if t0 == defs.NK_FLOAT_LIT then
				a5:32 = mem32[np + defs.AstNode.a]
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_MOV_IMM
				a2 = dst
				a3 = 0
				a4 = 0
				invoke shdr.push_op
				goto .le_ok
			end

			// 4. Identifier (inline param/local / local / uniform / const / stage input / sys scalar)
			if t0 == defs.NK_IDENT then
				t1 = mem64[sctx + ShLowCtx.in_inline]
				if t1 ~= 0 then
					a0 = sctx
					a1 = mem64[np + defs.AstNode.ptr]
					a2 = mem64[np + defs.AstNode.len]
					invoke _lookup_inline
					if r0 ~= 0 then
						if r1 ~= dst then
							a3 := r1
							a0 = sctx
							a0 += ShLowCtx.sob
							a1 = shdr.SH_OP_MOV_REG
							a2 = dst
							a4 = 0
							a5 = 0
							invoke shdr.push_op
						end
						goto .le_ok
					end
				end
				a1:32 = mem32[np + defs.AstNode.d]
				if a1 == 0 then
					// Check bare system scalars: instance_id / prim_id
					a0 = mem64[np + defs.AstNode.ptr]
					a1 = mem64[np + defs.AstNode.len]
					addr.near @a2, dsh_s_instance_id
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_MOV_SYS
						a2 = dst
						a3 = shdr.SH_SYS_INSTANCE_ID
						a4 = 0
						a5 = 0
						invoke shdr.push_op
						goto .le_ok
					end
					a0 = mem64[np + defs.AstNode.ptr]
					a1 = mem64[np + defs.AstNode.len]
					addr.near @a2, dsh_s_prim_id
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_MOV_SYS
						a2 = dst
						a3 = shdr.SH_SYS_PRIM_ID
						a4 = 0
						a5 = 0
						invoke shdr.push_op
						goto .le_ok
					end
					goto .le_err
				end
				a0 = hs
				invoke _h_sym_ptr
				mem64[stack + frame.tmp0] = r0
				a0:32 = mem32[np + defs.AstNode.type_id]
				invoke _type_lanes
				mem64[stack + frame.tmp2] = r0 // lanes
				t0 = mem64[stack + frame.tmp0]
				t1:32 = mem32[t0 + defs.Sym.kind]
				if t1 == defs.SYMK_LOCAL then
					t1:32 = mem32[t0 + defs.Sym.slot]
					mem64[stack + frame.tmp1] = t1
					t0 = 0
					mem64[stack + frame.tmp3] = t0
					.le_id_reg_lp:
					t0 = mem64[stack + frame.tmp3]
					t1 = mem64[stack + frame.tmp2]
					if t0 >=u t1 then
						goto .le_ok
					end
					a3 = mem64[stack + frame.tmp1]
					a3 += t0
					a2 = dst
					a2 += t0
					if a3 ~= a2 then
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_MOV_REG
						a4 = 0
						a5 = 0
						invoke shdr.push_op
					end
					t0 = mem64[stack + frame.tmp3]
					t0 += 1
					mem64[stack + frame.tmp3] = t0
					goto .le_id_reg_lp
				elseif t1 == defs.SYMK_SH_UNIFORM then
					t1:32 = mem32[t0 + defs.Sym.slot]
					mem64[stack + frame.tmp1] = t1
					t0 = 0
					mem64[stack + frame.tmp3] = t0
					.le_id_uni_lp:
					t0 = mem64[stack + frame.tmp3]
					t1 = mem64[stack + frame.tmp2]
					if t0 >=u t1 then
						goto .le_ok
					end
					a3 = mem64[stack + frame.tmp1]
					a3 += t0
					a2 = dst
					a2 += t0
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_MOV_UNIFORM
					a4 = 0
					a5 = 0
					invoke shdr.push_op
					t0 = mem64[stack + frame.tmp3]
					t0 += 1
					mem64[stack + frame.tmp3] = t0
					goto .le_id_uni_lp
				elseif t1 == defs.SYMK_CONST then
					a5 = mem64[t0 + defs.Sym.val]
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_MOV_IMM
					a2 = dst
					a3 = 0
					a4 = 0
					invoke shdr.push_op
					goto .le_ok
				elseif t1 == defs.SYMK_SH_INPUT then
					t1 = 0
					mem64[stack + frame.tmp4] = t1
					.le_input:
					t0 = mem64[stack + frame.tmp0]
					t1 = mem32[t0 + defs.Sym.flags]
					if t1 == defs.SHSEM_VARYINGS then
						t1 = mem32[t0 + defs.Sym.slot]
						t0 = mem64[stack + frame.tmp4]
						t1 += t0
						mem64[stack + frame.tmp1] = t1
						t0 = 0
						mem64[stack + frame.tmp3] = t0
						goto .le_id_reg_lp
					elseif t1 == defs.SHSEM_IN_POS then
						t1 = shdr.SH_SYS_IN_POS_X
					elseif t1 == defs.SHSEM_IN_COL then
						t1 = shdr.SH_SYS_IN_COL_X
					elseif t1 == defs.SHSEM_IN_UV then
						t1 = shdr.SH_SYS_IN_UV_X
					elseif t1 == defs.SHSEM_VERTEX_INDEX then
						t1 = shdr.SH_SYS_VERTEX_INDEX
					elseif t1 == defs.SHSEM_INSTANCE_ID then
						t1 = shdr.SH_SYS_INSTANCE_ID
					elseif t1 == defs.SHSEM_PRIM_ID then
						t1 = shdr.SH_SYS_PRIM_ID
					else
						goto .le_err
					end
					t0 = mem64[stack + frame.tmp4]
					t1 += t0
					mem64[stack + frame.tmp1] = t1
					t0 = 0
					.le_input_lane:
					t1 = mem64[stack + frame.tmp2]
					if t0 >=u t1 then
						goto .le_ok
					end
					mem64[stack + frame.tmp3] = t0
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_MOV_SYS
					a2 = dst
					a2 += t0
					a3 = mem64[stack + frame.tmp1]
					a3 += t0
					a4 = 0
					a5 = 0
					invoke shdr.push_op
					t0 = mem64[stack + frame.tmp3]
					t0 += 1
					goto .le_input_lane
				elseif t1 == defs.SYMK_SH_OUTPUT then
					t1:32 = mem32[t0 + defs.Sym.slot]
					mem64[stack + frame.tmp1] = t1
					t0 = 0
					mem64[stack + frame.tmp3] = t0
					goto .le_id_reg_lp
				end
				goto .le_err
			end

			// 5. Field access (global_id.x, local_id.x, wg_id.x, uniform/varying/output/local struct/vec field, including nested a.b.c)
			if t0 == defs.NK_FIELD then
				a1:32 = mem32[np + defs.AstNode.a]
				a0 = hs
				invoke _h_node_ptr
				mem64[stack + frame.tmp0] = r0
				t1:32 = mem32[r0 + defs.AstNode.kind]
				if t1 == defs.NK_IDENT then
					// Try system value base.comp
					t0 := r0
					a0 = mem64[t0 + defs.AstNode.ptr]
					a1 = mem64[t0 + defs.AstNode.len]
					a2 = mem64[np + defs.AstNode.ptr]
					a3 = mem64[np + defs.AstNode.len]
					invoke _resolve_sys_field
					if r0 >=s 0 then
						a3 := r0
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_MOV_SYS
						a2 = dst
						a4 = 0
						a5 = 0
						invoke shdr.push_op
						goto .le_ok
					end
				end
				.le_field_offset:
				// Shader semantic analysis records fields and fixed indices in words.
				t0 = mem64[np + defs.AstNode.val]
				mem64[stack + frame.tmp4] = t0 // total word offset
				t0 = mem64[stack + frame.tmp0]
				.le_fld_walk:
				t1:32 = mem32[t0 + defs.AstNode.kind]
				if t1 == defs.NK_INDEX then
					t1 = mem32[t0 + defs.AstNode.op]
					if t1 == 0 then
						a0 = mem32[np + defs.AstNode.type_id]
						np = t0
						goto .le_buffer
					end
					if t1 ~= 4 then
						goto .le_err
					end
					goto .le_add_offset
				end
				if t1 == defs.NK_FIELD then
					.le_add_offset:
					t1 = mem64[t0 + defs.AstNode.val]
					a0 = mem64[stack + frame.tmp4]
					a0 += t1
					mem64[stack + frame.tmp4] = a0
					a1:32 = mem32[t0 + defs.AstNode.a]
					a0 = hs
					invoke _h_node_ptr
					t0 = r0
					goto .le_fld_walk
				end
				if t1 == defs.NK_IDENT then
					a1:32 = mem32[t0 + defs.AstNode.d]
					if a1 ~= 0 then
						a0 = hs
						invoke _h_sym_ptr
						mem64[stack + frame.tmp0] = r0
						a0:32 = mem32[np + defs.AstNode.type_id]
						invoke _type_lanes
						mem64[stack + frame.tmp2] = r0 // lanes
						t0 = mem64[stack + frame.tmp0]
						t1:32 = mem32[t0 + defs.Sym.slot]
						a0 = mem64[stack + frame.tmp4]
						t1 += a0
						mem64[stack + frame.tmp1] = t1 // base slot + field word offset
						t1:32 = mem32[t0 + defs.Sym.kind]
						t0 = 0
						mem64[stack + frame.tmp3] = t0
						if t1 == defs.SYMK_SH_UNIFORM then
							goto .le_id_uni_lp
						elseif t1 == defs.SYMK_SH_INPUT then
							goto .le_input
						elseif t1 == defs.SYMK_SH_OUTPUT then
							goto .le_id_reg_lp
						elseif t1 == defs.SYMK_LOCAL then
							goto .le_id_reg_lp
						end
					end
				end
				goto .le_err
			end

			// 6. Constant uniform indexing or a buffer load.
			if t0 == defs.NK_INDEX then
				t1 = mem32[np + defs.AstNode.op]
				if t1 == 4 then
					a0 = hs
					a1 = mem32[np + defs.AstNode.a]
					invoke _h_node_ptr
					mem64[stack + frame.tmp0] = r0
					goto .le_field_offset
				end
				t0 = 0
				mem64[stack + frame.tmp4] = t0
				a0 = mem32[np + defs.AstNode.type_id]
				.le_buffer:
				invoke _type_lanes
				mem64[stack + frame.tmp2] = r0
				t0 = dst
				t0 += r0
				if tbase <u t0 then
					tbase = t0
				end
				a1:32 = mem32[np + defs.AstNode.a]
				a0 = hs
				invoke _h_node_ptr
				a1:32 = mem32[r0 + defs.AstNode.d]
				if a1 == 0 then
					goto .le_err
				end
				a0 = hs
				invoke _h_sym_ptr
				t1:32 = mem32[r0 + defs.Sym.kind]
				if t1 ~= defs.SYMK_SH_BUFFER then
					goto .le_err
				end
				t0:32 = mem32[r0 + defs.Sym.slot]
				mem64[stack + frame.tmp0] = t0 // buf_slot
				// Evaluate index into tbase
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.b]
				a2 = tbase
				a3 = tbase
				a3 += 1
				invoke _lower_expr
				if r0 == 0 then
					goto .le_err
				end
				a0 = hs
				a1 = mem32[np + defs.AstNode.type_id]
				invoke _h_type_ptr
				a5 = mem32[r0 + defs.TypeDesc.size]
				a0 = sctx
				a1 = tbase
				a2 = mem64[stack + frame.tmp4]
				invoke _buffer_offset
				a0 = sctx
				a1 = shdr.SH_OP_LOAD_U32
				a2 = mem64[stack + frame.tmp0]
				a3 = tbase
				a4 = dst
				a5 = mem64[stack + frame.tmp2]
				invoke _buffer_words
				goto .le_ok
			end

			// 7. Unary op (-, ~, not)
			if t0 == defs.NK_UNARY then
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.a]
				a2 = dst
				a3 = tbase
				invoke _lower_expr
				if r0 == 0 then
					goto .le_err
				end
				t1:32 = mem32[np + defs.AstNode.op]
				if t1 == defs.OP_NEG then
					a0:32 = mem32[np + defs.AstNode.type_id]
					invoke _is_f32_tid
					if r0 ~= 0 then
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_FNEG
						a2 = dst
						a3 = dst
						a4 = 0
						a5 = 0
						invoke shdr.push_op
					else
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_MOV_IMM
						a2 = tbase
						a3 = 0
						a4 = 0
						a5 = 0
						invoke shdr.push_op
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_SUB_U32
						a2 = dst
						a3 = tbase
						a4 = dst
						a5 = 0
						invoke shdr.push_op
					end
					goto .le_ok
				elseif t1 == defs.OP_BITNOT then
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_MOV_IMM
					a2 = tbase
					a3 = 0
					a4 = 0
					movi @a5, 0xffffffff
					invoke shdr.push_op
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_XOR_U32
					a2 = dst
					a3 = dst
					a4 = tbase
					a5 = 0
					invoke shdr.push_op
					goto .le_ok
				elseif t1 == defs.OP_NOT then
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_MOV_IMM
					a2 = tbase
					a3 = 0
					a4 = 0
					a5 = 1
					invoke shdr.push_op
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_XOR_U32
					a2 = dst
					a3 = dst
					a4 = tbase
					a5 = 0
					invoke shdr.push_op
					goto .le_ok
				end
				goto .le_err
			end

			// 8. Cast (u32 <-> f32 <-> i32)
			if t0 == defs.NK_CAST then
				a1:32 = mem32[np + defs.AstNode.a]
				a0 = hs
				invoke _h_node_ptr
				t1:32 = mem32[r0 + defs.AstNode.type_id]
				mem64[stack + frame.tmp0] = t1 // src_tid
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.a]
				a2 = dst
				a3 = tbase
				invoke _lower_expr
				if r0 == 0 then
					goto .le_err
				end
				t0:32 = mem32[np + defs.AstNode.type_id] // dst_tid
				mem64[stack + frame.tmp1] = t0
				a0 = t0
				invoke _is_f32_tid
				if r0 ~= 0 then
					a0 = mem64[stack + frame.tmp0]
					invoke _is_f32_tid
					if r0 ~= 0 then
						goto .le_ok
					end
					a0 = mem64[stack + frame.tmp0]
					invoke _is_s32_tid
					if r0 ~= 0 then
						a1 = shdr.SH_OP_S32_TO_F32
					else
						a1 = shdr.SH_OP_U32_TO_F32
					end
					a0 = sctx
					a0 += ShLowCtx.sob
					a2 = dst
					a3 = dst
					a4 = 0
					a5 = 0
					invoke shdr.push_op
					goto .le_ok
				end
				a0 = mem64[stack + frame.tmp0]
				invoke _is_f32_tid
				if r0 ~= 0 then
					a0 = mem64[stack + frame.tmp1]
					invoke _is_s32_tid
					if r0 ~= 0 then
						a1 = shdr.SH_OP_F32_TO_S32
					else
						a1 = shdr.SH_OP_F32_TO_U32
					end
					a0 = sctx
					a0 += ShLowCtx.sob
					a2 = dst
					a3 = dst
					a4 = 0
					a5 = 0
					invoke shdr.push_op
				end
				goto .le_ok
			end

			// 9. Binary op
			if t0 == defs.NK_BINARY then
				t1:32 = mem32[np + defs.AstNode.op]
				mem64[stack + frame.tmp0] = t1 // binop

				// Forward static LHS via _try_static_vreg; otherwise evaluate into tbase.
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.a]
				invoke _try_static_vreg
				if r0 ~= 0 then
					mem64[stack + frame.va] = r1
					mem64[stack + frame.tb1] = tbase
				else
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.a]
					a2 = tbase
					a3 = tbase
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					mem64[stack + frame.va] = tbase
					t0 = tbase
					t0 += 1
					mem64[stack + frame.tb1] = t0
				end

				// Check shift with constant rhs immediate
				t1 = mem64[stack + frame.tmp0]
				if t1 == defs.OP_SHL then
					a1:32 = mem32[np + defs.AstNode.b]
					a0 = hs
					invoke _h_node_ptr
					t0:32 = mem32[r0 + defs.AstNode.kind]
					if t0 == defs.NK_INT_LIT then
						a5 = mem64[r0 + defs.AstNode.val]
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_SHL_U32_IMM
						a2 = dst
						a3 = mem64[stack + frame.va]
						a4 = 0
						invoke shdr.push_op
						goto .le_ok
					end
				elseif t1 == defs.OP_SHR then
					a1:32 = mem32[np + defs.AstNode.b]
					a0 = hs
					invoke _h_node_ptr
					t0:32 = mem32[r0 + defs.AstNode.kind]
					if t0 == defs.NK_INT_LIT then
						a5 = mem64[r0 + defs.AstNode.val]
						mem64[stack + frame.tmp2] = a5
						a0:32 = mem32[np + defs.AstNode.type_id]
						invoke _is_s32_tid
						if r0 ~= 0 then
							a1 = shdr.SH_OP_SHR_S32_IMM
						else
							a1 = shdr.SH_OP_SHR_U32_IMM
						end
						a0 = sctx
						a0 += ShLowCtx.sob
						a2 = dst
						a3 = mem64[stack + frame.va]
						a4 = 0
						a5 = mem64[stack + frame.tmp2]
						invoke shdr.push_op
						goto .le_ok
					end
				end

				// Forward static RHS via _try_static_vreg; otherwise evaluate into tb1.
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.b]
				invoke _try_static_vreg
				if r0 ~= 0 then
					mem64[stack + frame.vb] = r1
					t0 = mem64[stack + frame.tb1]
					mem64[stack + frame.tb2] = t0
				else
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.b]
					a2 = mem64[stack + frame.tb1]
					a3 = a2
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					t0 = mem64[stack + frame.tb1]
					mem64[stack + frame.vb] = t0
					t0 += 1
					mem64[stack + frame.tb2] = t0
				end

				// Comparison ops -> SH_OP_CMP
				a0 = mem64[stack + frame.tmp0]
				invoke _cmp_op_from_binop
				if r0 >=s 0 then
					mem64[stack + frame.tmp1] = r0
					a1:32 = mem32[np + defs.AstNode.a]
					a0 = hs
					invoke _h_node_ptr
					a1:32 = mem32[r0 + defs.AstNode.type_id]
					a0 = hs
					invoke _cmp_type_from_tid
					r0 <<= 8
					a5 = mem64[stack + frame.tmp1]
					a5 |= r0
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_CMP
					a2 = dst
					a3 = mem64[stack + frame.va]
					a4 = mem64[stack + frame.vb]
					invoke shdr.push_op
					goto .le_ok
				end

				// Float arithmetic
				a0:32 = mem32[np + defs.AstNode.type_id]
				invoke _is_f32_tid
				if r0 ~= 0 then
					t1 = mem64[stack + frame.tmp0]
					if t1 == defs.OP_ADD then
						a1 = shdr.SH_OP_FADD
					elseif t1 == defs.OP_SUB then
						a1 = shdr.SH_OP_FSUB
					elseif t1 == defs.OP_MUL then
						a1 = shdr.SH_OP_FMUL
					elseif t1 == defs.OP_DIV then
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_FRCP
						a2 = mem64[stack + frame.tb2]
						a3 = mem64[stack + frame.vb]
						a4 = 0
						a5 = 0
						invoke shdr.push_op
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_FMUL
						a2 = dst
						a3 = mem64[stack + frame.va]
						a4 = mem64[stack + frame.tb2]
						a5 = 0
						invoke shdr.push_op
						goto .le_ok
					else
						goto .le_err
					end
					a0 = sctx
					a0 += ShLowCtx.sob
					a2 = dst
					a3 = mem64[stack + frame.va]
					a4 = mem64[stack + frame.vb]
					a5 = 0
					invoke shdr.push_op
					goto .le_ok
				end

				// Integer / bitwise arithmetic
				t1 = mem64[stack + frame.tmp0]
				if t1 == defs.OP_ADD then
					a1 = shdr.SH_OP_ADD_U32
				elseif t1 == defs.OP_SUB then
					a1 = shdr.SH_OP_SUB_U32
				elseif t1 == defs.OP_MUL then
					a1 = shdr.SH_OP_MUL_U32
				elseif t1 == defs.OP_BITAND then
					a1 = shdr.SH_OP_AND_U32
				elseif t1 == defs.OP_AND then
					a1 = shdr.SH_OP_AND_U32
				elseif t1 == defs.OP_BITOR then
					a1 = shdr.SH_OP_OR_U32
				elseif t1 == defs.OP_OR then
					a1 = shdr.SH_OP_OR_U32
				elseif t1 == defs.OP_BITXOR then
					a1 = shdr.SH_OP_XOR_U32
				else
					goto .le_err
				end
				a0 = sctx
				a0 += ShLowCtx.sob
				a2 = dst
				a3 = mem64[stack + frame.va]
				a4 = mem64[stack + frame.vb]
				a5 = 0
				invoke shdr.push_op
				goto .le_ok
			end

			// 10. Builtin / intrinsic / vector constructor call
			if t0 == defs.NK_CALL then
				// Vector constructor: f32x2..4(...), i32x2..4(...), u32x2..4(...) (sema tags AstNode.op == 15)
				t1:32 = mem32[np + defs.AstNode.op]
				if t1 == 15 then
					a0:32 = mem32[np + defs.AstNode.type_id]
					invoke _type_lanes
					mem64[stack + frame.tmp2] = r0 // target_lanes
					t0 = 0
					mem64[stack + frame.tmp3] = t0 // cur lane offset
					t0:32 = mem32[np + defs.AstNode.b]
					mem64[stack + frame.acur] = t0
					.le_vctor_lp:
					t0 = mem64[stack + frame.acur]
					if t0 == 0 then
						// Copy only after all source lanes have been read, including self-swizzles.
						t0 = mem64[stack + frame.tmp3]
						if t0 == 1 then
							t0 = 0
							mem64[stack + frame.tmp3] = t0
							.le_vsplat_lp:
							t0 = mem64[stack + frame.tmp3]
							t1 = mem64[stack + frame.tmp2]
							if t0 >=u t1 then
								goto .le_ok
							end
							a0 = sctx
							a0 += ShLowCtx.sob
							a1 = shdr.SH_OP_MOV_REG
							a2 = dst
							a2 += t0
							a3 = tbase
							a4 = 0
							a5 = 0
							invoke shdr.push_op
							t0 = mem64[stack + frame.tmp3]
							t0 += 1
							mem64[stack + frame.tmp3] = t0
							goto .le_vsplat_lp
						end
						mem64[stack + frame.tmp1] = tbase
						t0 = 0
						mem64[stack + frame.tmp3] = t0
						goto .le_id_reg_lp
					end
					a0 = hs
					a1 = t0
					invoke _h_node_ptr
					t1:32 = mem32[r0 + defs.AstNode.next]
					mem64[stack + frame.tmp4] = t1
					a0:32 = mem32[r0 + defs.AstNode.type_id]
					invoke _type_lanes
					mem64[stack + frame.tmp1] = r0 // arg lanes
					a0 = sctx
					a1 = mem64[stack + frame.acur]
					a2 = tbase
					t0 = mem64[stack + frame.tmp3]
					a2 += t0
					a3 = tbase
					t0 = mem64[stack + frame.tmp2]
					a3 += t0
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					t0 = mem64[stack + frame.tmp3]
					t1 = mem64[stack + frame.tmp1]
					t0 += t1
					mem64[stack + frame.tmp3] = t0
					t0 = mem64[stack + frame.tmp4]
					mem64[stack + frame.acur] = t0
					goto .le_vctor_lp
				end

				a1:32 = mem32[np + defs.AstNode.a]
				a0 = hs
				invoke _h_node_ptr
				mem64[stack + frame.tmp0] = r0 // callee node
				t1:32 = mem32[np + defs.AstNode.b]
				mem64[stack + frame.tmp1] = t1 // arg0 nid

				t0 := r0
				a0 = mem64[t0 + defs.AstNode.ptr]
				a1 = mem64[t0 + defs.AstNode.len]
				addr.near @a2, sh.s_intr_aadd32
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					a0 = hs
					a1 = mem64[stack + frame.tmp1]
					invoke _h_node_ptr
					t0 = mem32[r0 + defs.AstNode.next]
					mem64[stack + frame.tmp1] = t0
					a1 = mem32[r0 + defs.AstNode.d]
					a0 = hs
					invoke _h_sym_ptr
					t0 = mem32[r0 + defs.Sym.slot]
					mem64[stack + frame.tmp0] = t0
					t0 = shdr.SH_OP_ATOMIC_ADD_U32
					goto .le_call2
				end

				// sample2d(tex, uv: f32x2) or sample2d(tex, u: f32, v: f32) -> f32x4
				t0 = mem64[stack + frame.tmp0]
				a0 = mem64[t0 + defs.AstNode.ptr]
				a1 = mem64[t0 + defs.AstNode.len]
				addr.near @a2, dsh_s_sample2d
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					a1 = mem64[stack + frame.tmp1]
					if a1 == 0 then
						goto .le_err
					end
					a0 = hs
					invoke _h_node_ptr
					t1:32 = mem32[r0 + defs.AstNode.next]
					mem64[stack + frame.tmp3] = t1 // uv (or u) arg nid
					if t1 == 0 then
						goto .le_err
					end
					a1:32 = mem32[r0 + defs.AstNode.d]
					if a1 == 0 then
						goto .le_err
					end
					a0 = hs
					invoke _h_sym_ptr
					t0:32 = mem32[r0 + defs.Sym.slot]
					mem64[stack + frame.tmp2] = t0 // tex_idx
					a0 = hs
					a1 = mem64[stack + frame.tmp3]
					invoke _h_node_ptr
					t1:32 = mem32[r0 + defs.AstNode.next]
					mem64[stack + frame.tmp4] = t1 // optional v arg nid
					if t1 == 0 then
						// 2-arg: uv: f32x2 -> tbase, tbase + 1
						a0 = sctx
						a1 = mem64[stack + frame.tmp3]
						a2 = tbase
						a3 = tbase
						a3 += 2
						invoke _lower_expr
						if r0 == 0 then
							goto .le_err
						end
					else
						// 3-arg: u -> tbase, v -> tbase + 1
						a0 = sctx
						a1 = mem64[stack + frame.tmp3]
						a2 = tbase
						a3 = tbase
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .le_err
						end
						a0 = sctx
						a1 = mem64[stack + frame.tmp4]
						a2 = tbase
						a2 += 1
						a3 = tbase
						a3 += 2
						invoke _lower_expr
						if r0 == 0 then
							goto .le_err
						end
					end
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_SAMPLE_TEX2D
					a2 = dst
					a3 = tbase
					a4 = tbase
					a4 += 1
					a5 = mem64[stack + frame.tmp2]
					invoke shdr.push_op
					goto .le_ok
				end

				// Match 1-arg unary float/int intrinsics (both fabs/abs, fsqrt/sqrt, etc.)
				t0 = mem64[stack + frame.tmp0]
				a0 = mem64[t0 + defs.AstNode.ptr]
				a1 = mem64[t0 + defs.AstNode.len]
				addr.near @a2, dsh_s_fabs
				invoke _slice_eq_cstr
				if r0 == 0 then
					t0 = mem64[stack + frame.tmp0]
					a0 = mem64[t0 + defs.AstNode.ptr]
					a1 = mem64[t0 + defs.AstNode.len]
					addr.near @a2, dsh_s_abs
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FABS
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_fsqrt
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_sqrt
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FSQRT
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_frsq
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_rsqrt
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FRSQ
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_frcp
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_rcp
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FRCP
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_ffloor
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_floor
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FFLOOR
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_ffract
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_fract
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FFRACT
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_fsin
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_sin
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FSIN
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_fcos
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_cos
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FCOS
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_fexp2
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_exp2
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FEXP2
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_flog2
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_log2
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FLOG2
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_fsat
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, dsh_s_saturate
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FSAT
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_ddx
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_DDX
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_ddy
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_DDY
					goto .le_call1
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_load_sh32
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_LOAD_SHARED_U32
					goto .le_call1
				end

				// 2-arg intrinsics (min/max/min_u32/max_u32/min_s32/max_s32/pack_f16)
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_min
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					a0:32 = mem32[np + defs.AstNode.type_id]
					invoke _is_f32_tid
					if r0 ~= 0 then
						t0 = shdr.SH_OP_FMIN
					else
						a0:32 = mem32[np + defs.AstNode.type_id]
						invoke _is_s32_tid
						if r0 ~= 0 then
							t0 = shdr.SH_OP_MIN_S32
						else
							t0 = shdr.SH_OP_MIN_U32
						end
					end
					goto .le_call2
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_max
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					a0:32 = mem32[np + defs.AstNode.type_id]
					invoke _is_f32_tid
					if r0 ~= 0 then
						t0 = shdr.SH_OP_FMAX
					else
						a0:32 = mem32[np + defs.AstNode.type_id]
						invoke _is_s32_tid
						if r0 ~= 0 then
							t0 = shdr.SH_OP_MAX_S32
						else
							t0 = shdr.SH_OP_MAX_U32
						end
					end
					goto .le_call2
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_min_u32
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_MIN_U32
					goto .le_call2
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_max_u32
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_MAX_U32
					goto .le_call2
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_min_s32
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_MIN_S32
					goto .le_call2
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_max_s32
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_MAX_S32
					goto .le_call2
				end

				// The three operands are evaluated into consecutive scratch registers.
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, sh.s_intr_mix
				invoke _slice_eq_cstr
				if r0 == 0 then
					t1 = mem64[stack + frame.tmp0]
					a0 = mem64[t1 + defs.AstNode.ptr]
					a1 = mem64[t1 + defs.AstNode.len]
					addr.near @a2, sh.s_intr_lerp
					invoke _slice_eq_cstr
				end
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FSUB
					goto .le_call3
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_fma
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FMA
					goto .le_call3
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_fnma
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_FNMA
					goto .le_call3
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_select
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = shdr.SH_OP_SELECT
					goto .le_call3
				end
				t1 = mem64[stack + frame.tmp0]
				a0 = mem64[t1 + defs.AstNode.ptr]
				a1 = mem64[t1 + defs.AstNode.len]
				addr.near @a2, dsh_s_clamp
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					a1 = mem64[stack + frame.tmp1]
					if a1 == 0 then
						goto .le_err
					end
					a0 = hs
					invoke _h_node_ptr
					t1:32 = mem32[r0 + defs.AstNode.next]
					mem64[stack + frame.tmp3] = t1
					if t1 == 0 then
						goto .le_err
					end
					a0 = hs
					a1 = t1
					invoke _h_node_ptr
					t1:32 = mem32[r0 + defs.AstNode.next]
					mem64[stack + frame.tmp4] = t1
					if t1 == 0 then
						goto .le_err
					end
					a0 = sctx
					a1 = mem64[stack + frame.tmp1]
					invoke _try_static_vreg
					if r0 ~= 0 then
						mem64[stack + frame.va] = r1
						mem64[stack + frame.tb1] = tbase
					else
						a0 = sctx
						a1 = mem64[stack + frame.tmp1]
						a2 = tbase
						a3 = tbase
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .le_err
						end
						mem64[stack + frame.va] = tbase
						t0 = tbase
						t0 += 1
						mem64[stack + frame.tb1] = t0
					end
					a0 = sctx
					a1 = mem64[stack + frame.tmp3]
					invoke _try_static_vreg
					if r0 ~= 0 then
						mem64[stack + frame.vb] = r1
						t0 = mem64[stack + frame.tb1]
						mem64[stack + frame.tb2] = t0
					else
						a0 = sctx
						a1 = mem64[stack + frame.tmp3]
						a2 = mem64[stack + frame.tb1]
						a3 = a2
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .le_err
						end
						t0 = mem64[stack + frame.tb1]
						mem64[stack + frame.vb] = t0
						t0 += 1
						mem64[stack + frame.tb2] = t0
					end
					a0 = sctx
					a1 = mem64[stack + frame.tmp4]
					invoke _try_static_vreg
					if r0 ~= 0 then
						mem64[stack + frame.vc] = r1
					else
						a0 = sctx
						a1 = mem64[stack + frame.tmp4]
						a2 = mem64[stack + frame.tb2]
						a3 = a2
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .le_err
						end
						t0 = mem64[stack + frame.tb2]
						mem64[stack + frame.vc] = t0
					end
					a0:32 = mem32[np + defs.AstNode.type_id]
					invoke _is_f32_tid
					if r0 ~= 0 then
						t0 = shdr.SH_OP_FMAX
						t1 = shdr.SH_OP_FMIN
					else
						a0:32 = mem32[np + defs.AstNode.type_id]
						invoke _is_s32_tid
						if r0 ~= 0 then
							t0 = shdr.SH_OP_MAX_S32
							t1 = shdr.SH_OP_MIN_S32
						else
							t0 = shdr.SH_OP_MAX_U32
							t1 = shdr.SH_OP_MIN_U32
						end
					end
					mem64[stack + frame.tmp2] = t1
					t1 = mem64[stack + frame.vc]
					if t1 == dst then
						t1 = mem64[stack + frame.tb2]
					else
						t1 = dst
					end
					mem64[stack + frame.tmp3] = t1
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = t0
					a2 = t1
					a3 = mem64[stack + frame.va]
					a4 = mem64[stack + frame.vb]
					a5 = 0
					invoke shdr.push_op
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = mem64[stack + frame.tmp2]
					a2 = dst
					a3 = mem64[stack + frame.tmp3]
					a4 = mem64[stack + frame.vc]
					a5 = 0
					invoke shdr.push_op
					goto .le_ok
				end

				// Inline scalar helper function call (sema stores helper Sym in np.d and body NK_BLOCK in np.val)
				a1:32 = mem32[np + defs.AstNode.d]
				t0 = mem64[np + defs.AstNode.val]
				if a1 ~= 0 then
					if t0 ~= 0 then
						mem64[stack + frame.fbody] = t0
						a0 = hs
						invoke _h_sym_ptr
						a1:32 = mem32[r0 + defs.Sym.node_id]
						a0 = hs
						invoke _h_node_ptr
						t0:32 = mem32[r0 + defs.AstNode.a]
						mem64[stack + frame.phead] = t0
						mem64[stack + frame.pcur] = t0
						t0:32 = mem32[np + defs.AstNode.b]
						mem64[stack + frame.acur] = t0

						// Save caller inline state
						t0 = mem64[sctx + ShLowCtx.inl_cnt]
						mem64[stack + frame.sv_cnt] = t0
						t0 = mem64[sctx + ShLowCtx.inl_frame_base]
						mem64[stack + frame.sv_fb] = t0
						t0 = mem64[sctx + ShLowCtx.in_inline]
						mem64[stack + frame.sv_in] = t0
						t0 = mem64[sctx + ShLowCtx.inl_ret_vreg]
						mem64[stack + frame.sv_ret] = t0
						t0 = mem64[sctx + ShLowCtx.inl_tbase]
						mem64[stack + frame.sv_itb] = t0

						// Pass 1: evaluate arguments in caller inline frame into tbase..
						mem64[stack + frame.nxt_v] = tbase
						.le_inl_arg:
						t0 = mem64[stack + frame.acur]
						if t0 == 0 then
							goto .le_inl_bind
						end
						a0 = sctx
						a1 = t0
						a2 = mem64[stack + frame.nxt_v]
						a3 = a2
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .le_err
						end
						t0 = mem64[stack + frame.nxt_v]
						t0 += 1
						mem64[stack + frame.nxt_v] = t0
						a0 = hs
						a1 = mem64[stack + frame.acur]
						invoke _h_node_ptr
						t0:32 = mem32[r0 + defs.AstNode.next]
						mem64[stack + frame.acur] = t0
						goto .le_inl_arg

						// Pass 2: bind parameters into new inline frame
						.le_inl_bind:
						t0 = mem64[stack + frame.phead]
						mem64[stack + frame.pcur] = t0
						mem64[stack + frame.tmp2] = tbase
						.le_inl_b2:
						t0 = mem64[stack + frame.pcur]
						if t0 == 0 then
							goto .le_inl_body
						end
						a0 = hs
						a1 = t0
						invoke _h_node_ptr
						mem64[stack + frame.tmp3] = r0
						t1 := r0
						a0 = sctx
						a1 = mem64[t1 + defs.AstNode.ptr]
						a2 = mem64[t1 + defs.AstNode.len]
						a3 = mem64[stack + frame.tmp2]
						invoke _push_inline_bind
						t0 = mem64[stack + frame.tmp2]
						t0 += 1
						mem64[stack + frame.tmp2] = t0
						t1 = mem64[stack + frame.tmp3]
						t0:32 = mem32[t1 + defs.AstNode.next]
						mem64[stack + frame.pcur] = t0
						goto .le_inl_b2

						.le_inl_body:
						t0 = 1
						mem64[sctx + ShLowCtx.in_inline] = t0
						t0 = mem64[stack + frame.sv_cnt]
						mem64[sctx + ShLowCtx.inl_frame_base] = t0
						mem64[sctx + ShLowCtx.inl_ret_vreg] = dst
						t0 = mem64[stack + frame.nxt_v]
						mem64[sctx + ShLowCtx.inl_tbase] = t0

						a0 = sctx
						a1 = mem64[stack + frame.fbody]
						a2 = mem64[stack + frame.nxt_v]
						invoke _lower_block
						mem64[stack + frame.tmp2] = r0

						// Restore caller inline state
						t0 = mem64[stack + frame.sv_cnt]
						mem64[sctx + ShLowCtx.inl_cnt] = t0
						t0 = mem64[stack + frame.sv_fb]
						mem64[sctx + ShLowCtx.inl_frame_base] = t0
						t0 = mem64[stack + frame.sv_in]
						mem64[sctx + ShLowCtx.in_inline] = t0
						t0 = mem64[stack + frame.sv_ret]
						mem64[sctx + ShLowCtx.inl_ret_vreg] = t0
						t0 = mem64[stack + frame.sv_itb]
						mem64[sctx + ShLowCtx.inl_tbase] = t0

						t0 = mem64[stack + frame.tmp2]
						if t0 == 0 then
							goto .le_err
						end
						goto .le_ok
					end
				end

				goto .le_err

				.le_call1:
				mem64[stack + frame.tmp2] = t0
				a1 = mem64[stack + frame.tmp1]
				if a1 == 0 then
					goto .le_err
				end
				a0 = sctx
				a2 = dst
				a3 = tbase
				invoke _lower_expr
				if r0 == 0 then
					goto .le_err
				end
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = mem64[stack + frame.tmp2]
				a2 = dst
				a3 = dst
				a4 = 0
				a5 = 0
				invoke shdr.push_op
				goto .le_ok

				.le_call2:
				mem64[stack + frame.tmp2] = t0
				a1 = mem64[stack + frame.tmp1]
				if a1 == 0 then
					goto .le_err
				end
				a0 = hs
				invoke _h_node_ptr
				t1:32 = mem32[r0 + defs.AstNode.next]
				mem64[stack + frame.tmp3] = t1
				if t1 == 0 then
					goto .le_err
				end
				a0 = sctx
				a1 = mem64[stack + frame.tmp1]
				invoke _try_static_vreg
				if r0 ~= 0 then
					mem64[stack + frame.va] = r1
					mem64[stack + frame.tb1] = tbase
				else
					a0 = sctx
					a1 = mem64[stack + frame.tmp1]
					a2 = tbase
					a3 = tbase
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					mem64[stack + frame.va] = tbase
					t0 = tbase
					t0 += 1
					mem64[stack + frame.tb1] = t0
				end
				a0 = sctx
				a1 = mem64[stack + frame.tmp3]
				invoke _try_static_vreg
				if r0 ~= 0 then
					mem64[stack + frame.vb] = r1
					t0 = mem64[stack + frame.tb1]
					mem64[stack + frame.tb2] = t0
				else
					a0 = sctx
					a1 = mem64[stack + frame.tmp3]
					a2 = mem64[stack + frame.tb1]
					a3 = a2
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					t0 = mem64[stack + frame.tb1]
					mem64[stack + frame.vb] = t0
					t0 += 1
					mem64[stack + frame.tb2] = t0
				end
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = mem64[stack + frame.tmp2]
				a2 = dst
				a3 = mem64[stack + frame.va]
				a4 = mem64[stack + frame.vb]
				a5 = 0
				if a1 == shdr.SH_OP_ATOMIC_ADD_U32 then
					a1 = shdr.SH_OP_SHL_U32_IMM
					a2 = mem64[stack + frame.tb2]
					a4 = 0
					a5 = 2
					invoke shdr.push_op
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_ATOMIC_ADD_U32
					a2 = dst
					a3 = mem64[stack + frame.tb2]
					a4 = mem64[stack + frame.vb]
					a5 = mem64[stack + frame.tmp0]
				end
				invoke shdr.push_op
				goto .le_ok

				.le_call3:
				mem64[stack + frame.tmp2] = t0
				a1 = mem64[stack + frame.tmp1]
				if a1 == 0 then
					goto .le_err
				end
				a0 = hs
				invoke _h_node_ptr
				t1:32 = mem32[r0 + defs.AstNode.next]
				mem64[stack + frame.tmp3] = t1
				if t1 == 0 then
					goto .le_err
				end
				a0 = hs
				a1 = t1
				invoke _h_node_ptr
				t1:32 = mem32[r0 + defs.AstNode.next]
				mem64[stack + frame.tmp4] = t1
				if t1 == 0 then
					goto .le_err
				end
				a0 = sctx
				a1 = mem64[stack + frame.tmp1]
				invoke _try_static_vreg
				if r0 ~= 0 then
					mem64[stack + frame.va] = r1
					mem64[stack + frame.tb1] = tbase
				else
					a0 = sctx
					a1 = mem64[stack + frame.tmp1]
					a2 = tbase
					a3 = tbase
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					mem64[stack + frame.va] = tbase
					t0 = tbase
					t0 += 1
					mem64[stack + frame.tb1] = t0
				end
				a0 = sctx
				a1 = mem64[stack + frame.tmp3]
				invoke _try_static_vreg
				if r0 ~= 0 then
					mem64[stack + frame.vb] = r1
					t0 = mem64[stack + frame.tb1]
					mem64[stack + frame.tb2] = t0
				else
					a0 = sctx
					a1 = mem64[stack + frame.tmp3]
					a2 = mem64[stack + frame.tb1]
					a3 = a2
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					t0 = mem64[stack + frame.tb1]
					mem64[stack + frame.vb] = t0
					t0 += 1
					mem64[stack + frame.tb2] = t0
				end
				a0 = sctx
				a1 = mem64[stack + frame.tmp4]
				invoke _try_static_vreg
				if r0 ~= 0 then
					mem64[stack + frame.vc] = r1
					t0 = mem64[stack + frame.tb2]
					mem64[stack + frame.tb3] = t0
				else
					a0 = sctx
					a1 = mem64[stack + frame.tmp4]
					a2 = mem64[stack + frame.tb2]
					a3 = a2
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .le_err
					end
					t0 = mem64[stack + frame.tb2]
					mem64[stack + frame.vc] = t0
					t0 += 1
					mem64[stack + frame.tb3] = t0
				end
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = mem64[stack + frame.tmp2]
				a2 = dst
				a3 = mem64[stack + frame.va]
				a4 = mem64[stack + frame.vb]
				a5 = mem64[stack + frame.vc]
				if a1 == shdr.SH_OP_FSUB then
					// mix(a,b,t) = fma(b-a,t,a); write b-a to temp tb3 so static vb is preserved.
					a2 = mem64[stack + frame.tb3]
					a3 = mem64[stack + frame.vb]
					a4 = mem64[stack + frame.va]
					a5 = 0
					invoke shdr.push_op
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_FMA
					a2 = dst
					a3 = mem64[stack + frame.tb3]
					a4 = mem64[stack + frame.vc]
					a5 = mem64[stack + frame.va]
				end
				invoke shdr.push_op
				goto .le_ok
			end

			.le_err:
			a0 = sctx
			addr.near @a1, dsh_m_expr
			invoke _sh_err
			r0 = 0
			goto .le_ret

			.le_ok:
			r0 = 1
			.le_ret:
		end
		ret
	end

// ============================================================================
// Direct Condition Lowering (SH_OP_IF / SH_OP_WHILE_COND)
// ============================================================================

align 4
// _lower_cond(arg0=ShLowCtx*, arg1=cond_nid, arg2=cf_op(SH_OP_IF|SH_OP_WHILE_COND), arg3=tbase) -> ret0=1/0
_lower_cond:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, np @ abi.s1, cfop @ abi.s2, tbase @ abi.s3, hs @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cmp_op: u64, cond_nid: u64, va: u64, vb: u64, tb1: u64), align 16
			sctx = a0
			mem64[stack + frame.cond_nid] = a1
			cfop = a2
			tbase = a3
			hs = mem64[sctx + ShLowCtx.hstate]
			a0 = hs
			invoke _h_node_ptr
			np = r0
			t0:32 = mem32[np + defs.AstNode.line]
			mem64[sctx + ShLowCtx.sob + shdr.SOB_CUR_LINE] = t0

			t0:32 = mem32[np + defs.AstNode.kind]
			if t0 == defs.NK_BINARY then
				a0:32 = mem32[np + defs.AstNode.op]
				invoke _cmp_op_from_binop
				if r0 >=s 0 then
					mem64[stack + frame.cmp_op] = r0
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.a]
					invoke _try_static_vreg
					if r0 ~= 0 then
						mem64[stack + frame.va] = r1
						mem64[stack + frame.tb1] = tbase
					else
						a0 = sctx
						a1:32 = mem32[np + defs.AstNode.a]
						a2 = tbase
						a3 = tbase
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .lc_err
						end
						mem64[stack + frame.va] = tbase
						t0 = tbase
						t0 += 1
						mem64[stack + frame.tb1] = t0
					end
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.b]
					invoke _try_static_vreg
					if r0 ~= 0 then
						mem64[stack + frame.vb] = r1
					else
						a0 = sctx
						a1:32 = mem32[np + defs.AstNode.b]
						a2 = mem64[stack + frame.tb1]
						a3 = a2
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .lc_err
						end
						t0 = mem64[stack + frame.tb1]
						mem64[stack + frame.vb] = t0
					end
					a1:32 = mem32[np + defs.AstNode.a]
					a0 = hs
					invoke _h_node_ptr
					a1:32 = mem32[r0 + defs.AstNode.type_id]
					a0 = hs
					invoke _cmp_type_from_tid
					r0 <<= 8
					a5 = mem64[stack + frame.cmp_op]
					a5 |= r0
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = cfop
					a2 = 0
					a3 = mem64[stack + frame.va]
					a4 = mem64[stack + frame.vb]
					invoke shdr.push_op
					r0 = 1
					goto .lc_ret
				end
			end

			// General boolean expression: evaluate to tbase, compare != 0
			a0 = sctx
			a1 = mem64[stack + frame.cond_nid]
			a2 = tbase
			a3 = tbase
			a3 += 1
			invoke _lower_expr
			if r0 == 0 then
				goto .lc_err
			end
			a0 = sctx
			a0 += ShLowCtx.sob
			a1 = shdr.SH_OP_MOV_IMM
			a2 = tbase
			a2 += 1
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shdr.push_op
			a0 = sctx
			a0 += ShLowCtx.sob
			a1 = cfop
			a2 = 0
			a3 = tbase
			a4 = tbase
			a4 += 1
			a5 = shdr.SH_CMP_NE | (shdr.SH_CMPTYPE_U32 << 8)
			invoke shdr.push_op
			r0 = 1
			goto .lc_ret

			.lc_err:
			a0 = sctx
			addr.near @a1, dsh_m_cond
			invoke _sh_err
			r0 = 0
			.lc_ret:
		end
		ret
	end

// ============================================================================
// Direct Statement & Block Lowering
// ============================================================================

align 4
// _lower_stmt(arg0=ShLowCtx*, arg1=nid, arg2=tbase) -> ret0=1/0
_lower_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sctx @ abi.s0, np @ abi.s1, tbase @ abi.s2, hs @ abi.s3, sv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp0: u64, tmp1: u64, sv_cnt: u64, sv_itb: u64), align 16
			sctx = a0
			tbase = a2
			// Inside inlined helpers, never allocate temps below inl_tbase
			t0 = mem64[sctx + ShLowCtx.in_inline]
			if t0 ~= 0 then
				t1 = mem64[sctx + ShLowCtx.inl_tbase]
				if t1 >u tbase then
					tbase = t1
				end
			end
			hs = mem64[sctx + ShLowCtx.hstate]
			a0 = hs
			invoke _h_node_ptr
			np = r0
			t0:32 = mem32[np + defs.AstNode.line]
			mem64[sctx + ShLowCtx.sob + shdr.SOB_CUR_LINE] = t0

			t0:32 = mem32[np + defs.AstNode.kind]

			// 1. Local variable declaration
			if t0 == defs.NK_LOCAL then
				t1 = mem64[sctx + ShLowCtx.in_inline]
				if t1 ~= 0 then
					t0 = mem64[sctx + ShLowCtx.inl_tbase]
					mem64[stack + frame.tmp0] = t0
					t1 = t0
					t1 += 1
					mem64[sctx + ShLowCtx.inl_tbase] = t1
					a0 = sctx
					a1 = mem64[np + defs.AstNode.ptr]
					a2 = mem64[np + defs.AstNode.len]
					a3 = t0
					invoke _push_inline_bind
					a1:32 = mem32[np + defs.AstNode.b]
					if a1 == 0 then
						goto .ls_ok
					end
					a0 = sctx
					a2 = mem64[stack + frame.tmp0]
					a3 = mem64[sctx + ShLowCtx.inl_tbase]
					invoke _lower_expr
					goto .ls_ret
				end
				a1:32 = mem32[np + defs.AstNode.b]
				if a1 == 0 then
					goto .ls_ok
				end
				a1:32 = mem32[np + defs.AstNode.d]
				a0 = hs
				invoke _h_sym_ptr
				a2:32 = mem32[r0 + defs.Sym.slot]
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.b]
				a3 = tbase
				invoke _lower_expr
				goto .ls_ret
			end

			// 2. Assignment (ident / buf[idx])
			if t0 == defs.NK_ASSIGN then
				a1:32 = mem32[np + defs.AstNode.a]
				a0 = hs
				invoke _h_node_ptr
				sv = r0
				t1:32 = mem32[sv + defs.AstNode.kind]

				// Case A: local_var = rhs (or compound += -= *= &= |= ^=)
				if t1 == defs.NK_IDENT then
					t0 = mem64[sctx + ShLowCtx.in_inline]
					if t0 ~= 0 then
						a0 = sctx
						a1 = mem64[sv + defs.AstNode.ptr]
						a2 = mem64[sv + defs.AstNode.len]
						invoke _lookup_inline
						if r0 ~= 0 then
							t0 := r1
							goto .ls_asg_slot
						end
					end
					a1:32 = mem32[sv + defs.AstNode.d]
					a0 = hs
					invoke _h_sym_ptr
					t0:32 = mem32[r0 + defs.Sym.slot]
					.ls_asg_slot:
					mem64[stack + frame.tmp0] = t0
					t1:32 = mem32[np + defs.AstNode.op]
					if t1 == defs.TK_EQ then
						a0 = sctx
						a1:32 = mem32[np + defs.AstNode.b]
						a2 = t0
						a3 = tbase
						invoke _lower_expr
						goto .ls_ret
					end
					// Compound assignment: evaluate rhs into tbase, apply op to slot
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.b]
					a2 = tbase
					a3 = tbase
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .ls_err
					end
					a0:32 = mem32[sv + defs.AstNode.type_id]
					invoke _is_f32_tid
					t1:32 = mem32[np + defs.AstNode.op]
					if r0 ~= 0 then
						if t1 == defs.TK_PLUS_EQ then
							a1 = shdr.SH_OP_FADD
						elseif t1 == defs.TK_MINUS_EQ then
							a1 = shdr.SH_OP_FSUB
						elseif t1 == defs.TK_STAR_EQ then
							a1 = shdr.SH_OP_FMUL
						else
							goto .ls_err
						end
					else
						if t1 == defs.TK_PLUS_EQ then
							a1 = shdr.SH_OP_ADD_U32
						elseif t1 == defs.TK_MINUS_EQ then
							a1 = shdr.SH_OP_SUB_U32
						elseif t1 == defs.TK_STAR_EQ then
							a1 = shdr.SH_OP_MUL_U32
						elseif t1 == defs.TK_AMP_EQ then
							a1 = shdr.SH_OP_AND_U32
						elseif t1 == defs.TK_PIPE_EQ then
							a1 = shdr.SH_OP_OR_U32
						elseif t1 == defs.TK_CARET_EQ then
							a1 = shdr.SH_OP_XOR_U32
						else
							goto .ls_err
						end
					end
					a0 = sctx
					a0 += ShLowCtx.sob
					a2 = mem64[stack + frame.tmp0]
					a3 = a2
					a4 = tbase
					a5 = 0
					invoke shdr.push_op
					goto .ls_ok
				end

				// Case B: buf[idx] = rhs
				if t1 == defs.NK_INDEX then
					a1:32 = mem32[sv + defs.AstNode.a]
					a0 = hs
					invoke _h_node_ptr
					a1:32 = mem32[r0 + defs.AstNode.d]
					a0 = hs
					invoke _h_sym_ptr
					t0:32 = mem32[r0 + defs.Sym.slot]
					mem64[stack + frame.tmp0] = t0 // buf_slot
					// Evaluate idx into tbase
					a0 = sctx
					a1:32 = mem32[sv + defs.AstNode.b]
					a2 = tbase
					a3 = tbase
					a3 += 1
					invoke _lower_expr
					if r0 == 0 then
						goto .ls_err
					end
					// Assignment targets do not carry a result type; sema checks the RHS width.
					a0 = hs
					a1 = mem32[np + defs.AstNode.b]
					invoke _h_node_ptr
					a1 = mem32[r0 + defs.AstNode.type_id]
					mem64[stack + frame.tmp1] = a1
					a0 = hs
					invoke _h_type_ptr
					a5 = mem32[r0 + defs.TypeDesc.size]
					a0 = sctx
					a1 = tbase
					a2 = 0
					invoke _buffer_offset
					a0 = mem64[stack + frame.tmp1]
					invoke _type_lanes
					mem64[stack + frame.tmp1] = r0
					a3 = tbase
					a3 += 1
					a2 = a3
					a3 += r0
					a0 = sctx
					a1 = mem32[np + defs.AstNode.b]
					invoke _lower_expr
					if r0 == 0 then
						goto .ls_err
					end
					a0 = sctx
					a1 = shdr.SH_OP_STORE_U32
					a2 = mem64[stack + frame.tmp0]
					a3 = tbase
					a4 = tbase
					a4 += 1
					a5 = mem64[stack + frame.tmp1]
					invoke _buffer_words
					goto .ls_ok
				end

				// Case C: output/local field assignment
				if t1 == defs.NK_FIELD then
					a1:32 = mem32[sv + defs.AstNode.a]
					a0 = hs
					invoke _h_node_ptr
					a1:32 = mem32[r0 + defs.AstNode.d]
					if a1 == 0 then
						goto .ls_err
					end
					a0 = hs
					invoke _h_sym_ptr
					a2:32 = mem32[r0 + defs.Sym.slot]
					t0 = mem64[sv + defs.AstNode.val]
					a2 += t0
					a0 = sctx
					a1:32 = mem32[np + defs.AstNode.b]
					a3 = tbase
					invoke _lower_expr
					goto .ls_ret
				end
				goto .ls_err
			end

			// 3. If / Else
			if t0 == defs.NK_IF then
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.a]
				a2 = shdr.SH_OP_IF
				a3 = tbase
				invoke _lower_cond
				if r0 == 0 then
					goto .ls_err
				end
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.b]
				a2 = tbase
				invoke _lower_block
				if r0 == 0 then
					goto .ls_err
				end
				sv:32 = mem32[np + defs.AstNode.c]
				if sv ~= 0 then
					a0 = sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_ELSE
					a2 = 0
					a3 = 0
					a4 = 0
					a5 = 0
					invoke shdr.push_op
					a0 = hs
					a1 = sv
					invoke _h_node_ptr
					t1:32 = mem32[r0 + defs.AstNode.kind]
					a0 = sctx
					a1 = sv
					a2 = tbase
					if t1 == defs.NK_IF then
						invoke _lower_stmt
					else
						invoke _lower_block
					end
					if r0 == 0 then
						goto .ls_err
					end
				end
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_ENDIF
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke shdr.push_op
				goto .ls_ok
			end

			// 4. While loop
			if t0 == defs.NK_WHILE then
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_WHILE_BEGIN
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke shdr.push_op
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.a]
				a2 = shdr.SH_OP_WHILE_COND
				a3 = tbase
				invoke _lower_cond
				if r0 == 0 then
					goto .ls_err
				end
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.b]
				a2 = tbase
				invoke _lower_block
				if r0 == 0 then
					goto .ls_err
				end
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_WHILE_END
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke shdr.push_op
				goto .ls_ok
			end

			// 5. For range loop: for i in lo ..< hi do body end
			if t0 == defs.NK_FOR_RANGE then
				t1 = mem64[sctx + ShLowCtx.in_inline]
				if t1 ~= 0 then
					t0 = mem64[sctx + ShLowCtx.inl_cnt]
					mem64[stack + frame.sv_cnt] = t0
					t0 = mem64[sctx + ShLowCtx.inl_tbase]
					mem64[stack + frame.sv_itb] = t0
					sv = t0
					t0 += 1
					mem64[sctx + ShLowCtx.inl_tbase] = t0
					tbase = t0
					a0 = sctx
					a1 = mem64[np + defs.AstNode.ptr]
					a2 = mem64[np + defs.AstNode.len]
					a3 = sv
					invoke _push_inline_bind
				else
					a1:32 = mem32[np + defs.AstNode.d]
					a0 = hs
					invoke _h_sym_ptr
					sv:32 = mem32[r0 + defs.Sym.slot] // loop var vreg
				end
				// Init loop var = lo
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.a]
				a2 = sv
				a3 = tbase
				invoke _lower_expr
				if r0 == 0 then
					goto .ls_for_err
				end
				// Eval hi into tbase
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.b]
				a2 = tbase
				a3 = tbase
				a3 += 1
				invoke _lower_expr
				if r0 == 0 then
					goto .ls_for_err
				end
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_WHILE_BEGIN
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke shdr.push_op
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_WHILE_COND
				a2 = 0
				a3 = sv
				a4 = tbase
				a5 = shdr.SH_CMP_LT | (shdr.SH_CMPTYPE_U32 << 8)
				invoke shdr.push_op
				// Lower body with tbase + 1 (preserving hi in tbase)
				t0 = mem64[sctx + ShLowCtx.in_inline]
				if t0 ~= 0 then
					t1 = tbase
					t1 += 1
					mem64[sctx + ShLowCtx.inl_tbase] = t1
				end
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.c]
				a2 = tbase
				a2 += 1
				invoke _lower_block
				if r0 == 0 then
					goto .ls_for_err
				end
				// Increment loop var += 1
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_ADD_U32_IMM
				a2 = sv
				a3 = sv
				a4 = 0
				a5 = 1
				invoke shdr.push_op
				a0 = sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_WHILE_END
				a2 = 0
				a3 = 0
				a4 = 0
				a5 = 0
				invoke shdr.push_op
				t1 = mem64[sctx + ShLowCtx.in_inline]
				if t1 ~= 0 then
					t0 = mem64[stack + frame.sv_cnt]
					mem64[sctx + ShLowCtx.inl_cnt] = t0
					t0 = mem64[stack + frame.sv_itb]
					mem64[sctx + ShLowCtx.inl_tbase] = t0
				end
				goto .ls_ok
				.ls_for_err:
				t1 = mem64[sctx + ShLowCtx.in_inline]
				if t1 ~= 0 then
					t0 = mem64[stack + frame.sv_cnt]
					mem64[sctx + ShLowCtx.inl_cnt] = t0
					t0 = mem64[stack + frame.sv_itb]
					mem64[sctx + ShLowCtx.inl_tbase] = t0
				end
				goto .ls_err
			end

			// 6. Const if
			if t0 == defs.NK_CONST_IF then
				t1 = mem64[np + defs.AstNode.val]
				if t1 == 1 then
					a1:32 = mem32[np + defs.AstNode.b]
					if a1 ~= 0 then
						a0 = sctx
						a2 = tbase
						invoke _lower_block
						goto .ls_ret
					end
				elseif t1 == 2 then
					sv:32 = mem32[np + defs.AstNode.c]
					if sv ~= 0 then
						a0 = hs
						a1 = sv
						invoke _h_node_ptr
						t1:32 = mem32[r0 + defs.AstNode.kind]
						a0 = sctx
						a1 = sv
						a2 = tbase
						if t1 == defs.NK_CONST_IF then
							invoke _lower_stmt
						else
							invoke _lower_block
						end
						goto .ls_ret
					end
				end
				goto .ls_ok
			end

			// 7. Expression statements (barrier, discard, store_shared_u32)
			if t0 == defs.NK_EXPR_STMT then
				a1:32 = mem32[np + defs.AstNode.a]
				a0 = hs
				invoke _h_node_ptr
				sv = r0
				t1:32 = mem32[sv + defs.AstNode.kind]
				if t1 == defs.NK_CALL then
					a1:32 = mem32[sv + defs.AstNode.a]
					a0 = hs
					invoke _h_node_ptr
					mem64[stack + frame.tmp0] = r0
					t0 := r0
					a0 = mem64[t0 + defs.AstNode.ptr]
					a1 = mem64[t0 + defs.AstNode.len]
					addr.near @a2, dsh_s_barrier
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_BARRIER
						a2 = 0
						a3 = 0
						a4 = 0
						a5 = 0
						invoke shdr.push_op
						goto .ls_ok
					end
					t0 = mem64[stack + frame.tmp0]
					a0 = mem64[t0 + defs.AstNode.ptr]
					a1 = mem64[t0 + defs.AstNode.len]
					addr.near @a2, dsh_s_discard
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_DISCARD
						a2 = 0
						a3 = 0
						a4 = 0
						a5 = 0
						invoke shdr.push_op
						goto .ls_ok
					end
					t0 = mem64[stack + frame.tmp0]
					a0 = mem64[t0 + defs.AstNode.ptr]
					a1 = mem64[t0 + defs.AstNode.len]
					addr.near @a2, dsh_s_store_sh32
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						a1:32 = mem32[sv + defs.AstNode.b]
						mem64[stack + frame.tmp1] = a1
						a0 = sctx
						a2 = tbase
						a3 = tbase
						a3 += 1
						invoke _lower_expr
						if r0 == 0 then
							goto .ls_err
						end
						a0 = hs
						a1 = mem64[stack + frame.tmp1]
						invoke _h_node_ptr
						a1:32 = mem32[r0 + defs.AstNode.next]
						a0 = sctx
						a2 = tbase
						a2 += 1
						a3 = tbase
						a3 += 2
						invoke _lower_expr
						if r0 == 0 then
							goto .ls_err
						end
						a0 = sctx
						a0 += ShLowCtx.sob
						a1 = shdr.SH_OP_STORE_SHARED_U32
						a2 = 0
						a3 = tbase
						a4 = tbase
						a4 += 1
						a5 = 0
						invoke shdr.push_op
						goto .ls_ok
					end
				end
				// Fallback: evaluate expression into discard temp
				a0 = sctx
				a1:32 = mem32[np + defs.AstNode.a]
				a2 = tbase
				a3 = tbase
				a3 += 1
				invoke _lower_expr
				goto .ls_ret
			end

			// 8. Return (evaluates return value into inl_ret_vreg inside inlined shader helpers)
			if t0 == defs.NK_RETURN then
				t1 = mem64[sctx + ShLowCtx.in_inline]
				if t1 ~= 0 then
					a1:32 = mem32[np + defs.AstNode.a]
					if a1 ~= 0 then
						a0 = sctx
						a2 = mem64[sctx + ShLowCtx.inl_ret_vreg]
						a3 = mem64[sctx + ShLowCtx.inl_tbase]
						invoke _lower_expr
						goto .ls_ret
					end
				end
				goto .ls_ok
			end

			.ls_err:
			a0 = sctx
			addr.near @a1, dsh_m_stmt
			invoke _sh_err
			r0 = 0
			goto .ls_ret

			.ls_ok:
			r0 = 1
			.ls_ret:
		end
		ret
	end

align 4
// _lower_block(arg0=ShLowCtx*, arg1=block_nid, arg2=tbase) -> ret0=1/0
_lower_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sctx @ abi.s0, cur @ abi.s1, tbase @ abi.s2, hs @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sctx = a0
			tbase = a2
			hs = mem64[sctx + ShLowCtx.hstate]
			if a1 == 0 then
				r0 = 1
				goto .lb_ret
			end
			a0 = hs
			invoke _h_node_ptr
			cur:32 = mem32[r0 + defs.AstNode.a]
			while cur ~= 0 do
				a0 = sctx
				a1 = cur
				a2 = tbase
				invoke _lower_stmt
				if r0 == 0 then
					goto .lb_ret
				end
				a0 = hs
				a1 = cur
				invoke _h_node_ptr
				cur:32 = mem32[r0 + defs.AstNode.next]
			end
			r0 = 1
			.lb_ret:
		end
		ret
	end

// ============================================================================
// Public Entry Points: lower_shader_decl & lower_shader_emit
// ============================================================================

align 4
// lower_shader_decl(arg0=DirectCtx*, arg1=shader_node_id) -> ret0=1(ok)/0(err)
lower_shader_decl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dctx @ abi.s0, np @ abi.s1, hs @ abi.s2, cur @ abi.s3, bnode @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sctx: ShLowCtx, sh_name: u64, lx: u64, ly: u64, lz: u64, shared_b: u64, kw_line: u64, bary_base: u64, bary_lane: u64), align 16
			dctx = a0
			hs = mem64[dctx + direct_lower.DirectCtx.hydro_state]
			if hs == 0 then
				r0 = 0
				goto .lsd_ret
			end
			a0 = hs
			// a1 = shader_node_id
			invoke _h_node_ptr
			np = r0

			// Initialize ShLowCtx
			addr_stack @t0, frame.sctx
			mem64[t0 + ShLowCtx.dctx] = dctx
			mem64[t0 + ShLowCtx.hstate] = hs
			t1 = mem64[np + defs.AstNode.val]
			mem64[t0 + ShLowCtx.num_locals] = t1
			t1 = 0
			mem64[t0 + ShLowCtx.num_bufs] = t1
			mem64[t0 + ShLowCtx.had_err] = t1
			mem64[t0 + ShLowCtx.in_inline] = t1
			mem64[t0 + ShLowCtx.inl_binds] = t1
			mem64[t0 + ShLowCtx.inl_cnt] = t1
			mem64[t0 + ShLowCtx.inl_cap] = t1
			mem64[t0 + ShLowCtx.inl_frame_base] = t1
			mem64[t0 + ShLowCtx.inl_ret_vreg] = t1
			mem64[t0 + ShLowCtx.inl_tbase] = t1
			t1:32 = mem32[np + defs.AstNode.op]
			mem64[t0 + ShLowCtx.stage] = t1
			t1:32 = mem32[np + defs.AstNode.line]
			mem64[stack + frame.kw_line] = t1
			mem64[t0 + ShLowCtx.sob + shdr.SOB_CUR_LINE] = t1

			// Intern shader name
			a0 = mem64[np + defs.AstNode.ptr]
			a1 = mem64[np + defs.AstNode.len]
			invoke _slice_to_cstr
			mem64[stack + frame.sh_name] = r0

			// Allocate ShOpBuf (ops + parallel lines) and ShAliasBuf
			a0 = shdr.SH_OPS_INIT * 8
			invoke sys.alloc
			addr_stack @t0, frame.sctx
			mem64[t0 + ShLowCtx.sob + shdr.SOB_OPS] = r0
			t1 = 0
			mem64[t0 + ShLowCtx.sob + shdr.SOB_LEN] = t1
			t1 = shdr.SH_OPS_INIT
			mem64[t0 + ShLowCtx.sob + shdr.SOB_CAP] = t1
			a0 = shdr.SH_OPS_INIT * 4
			invoke sys.alloc
			addr_stack @t0, frame.sctx
			mem64[t0 + ShLowCtx.sob + shdr.SOB_LINES] = r0

			a0 = shdr.SH_ALIAS_INIT * shdr.SA_SIZE
			invoke sys.alloc
			addr_stack @t0, frame.sctx
			mem64[t0 + ShLowCtx.sab + shdr.SAB_BUF] = r0
			t1 = 0
			mem64[t0 + ShLowCtx.sab + shdr.SAB_LEN] = t1
			t1 = shdr.SH_ALIAS_INIT
			mem64[t0 + ShLowCtx.sab + shdr.SAB_CAP] = t1

			// Extract local=(lx, ly, lz) and shared_bytes from NK_SHADER_META
			t0 = 1
			mem64[stack + frame.lx] = t0
			mem64[stack + frame.ly] = t0
			mem64[stack + frame.lz] = t0
			t0 = 0
			mem64[stack + frame.shared_b] = t0
			a1:32 = mem32[np + defs.AstNode.c]
			if a1 ~= 0 then
				a0 = hs
				invoke _h_node_ptr
				t0:32 = mem32[r0 + defs.AstNode.a]
				if t0 ~= 0 then
					mem64[stack + frame.lx] = t0
				end
				t0:32 = mem32[r0 + defs.AstNode.b]
				if t0 ~= 0 then
					mem64[stack + frame.ly] = t0
				end
				t0:32 = mem32[r0 + defs.AstNode.c]
				if t0 ~= 0 then
					mem64[stack + frame.lz] = t0
				end
				t0:32 = mem32[r0 + defs.AstNode.flags]
				t0 &= defs.SHM_HAS_SHARED
				if t0 ~= 0 then
					t1:32 = mem32[r0 + defs.AstNode.op]
					mem64[stack + frame.shared_b] = t1
				end
			end

			// If shared_bytes > 0, emit SH_OP_SHARED_BYTES as op 0
			a5 = mem64[stack + frame.shared_b]
			if a5 ~= 0 then
				addr_stack @a0, frame.sctx
				a0 += ShLowCtx.sob
				a1 = shdr.SH_OP_SHARED_BYTES
				a2 = 0
				a3 = 0
				a4 = 0
				invoke shdr.push_op
			end

			// Process NK_SHADER_BIND list (buffers, uniforms, textures, mrt)
			cur:32 = mem32[np + defs.AstNode.a]
			while cur ~= 0 do
				a0 = hs
				a1 = cur
				invoke _h_node_ptr
				bnode = r0
				t0:32 = mem32[bnode + defs.AstNode.op]
				if t0 == defs.SHB_BUFFER then
					t1 = mem64[bnode + defs.AstNode.val]
					t1 += 1
					addr_stack @a0, frame.sctx
					a1 = mem64[a0 + ShLowCtx.num_bufs]
					if t1 >u a1 then
						mem64[a0 + ShLowCtx.num_bufs] = t1
					end
					a0 = mem64[bnode + defs.AstNode.ptr]
					a1 = mem64[bnode + defs.AstNode.len]
					invoke _slice_to_cstr
					a1 := r0
					addr_stack @a0, frame.sctx
					a0 += ShLowCtx.sab
					a2 = shdr.SH_ALIAS_BUF
					a3 = mem64[bnode + defs.AstNode.val]
					invoke shdr.push_alias
				elseif t0 == defs.SHB_UNIFORM then
					a0 = mem64[bnode + defs.AstNode.ptr]
					a1 = mem64[bnode + defs.AstNode.len]
					invoke _slice_to_cstr
					a1 := r0
					addr_stack @a0, frame.sctx
					a0 += ShLowCtx.sab
					a2 = shdr.SH_ALIAS_UNIF
					a3 = mem64[bnode + defs.AstNode.val]
					invoke shdr.push_alias
				elseif t0 == defs.SHB_TEXTURE then
					a0 = mem64[bnode + defs.AstNode.ptr]
					a1 = mem64[bnode + defs.AstNode.len]
					invoke _slice_to_cstr
					a1 := r0
					addr_stack @a0, frame.sctx
					a0 += ShLowCtx.sab
					a2 = shdr.SH_ALIAS_TEX
					a3 = mem64[bnode + defs.AstNode.val]
					invoke shdr.push_alias
				elseif t0 == defs.SHB_MRT then
					a0 = mem64[bnode + defs.AstNode.ptr]
					a1 = mem64[bnode + defs.AstNode.len]
					addr.near @a2, dsh_s_r32u
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						a3 = shdr.SH_MRT_FMT_R32U
					else
						a0 = mem64[bnode + defs.AstNode.ptr]
						a1 = mem64[bnode + defs.AstNode.len]
						addr.near @a2, dsh_s_rgba32f
						invoke _slice_eq_cstr
						if r0 ~= 0 then
							a3 = shdr.SH_MRT_FMT_RGBA32F
						else
							a3 = shdr.SH_MRT_FMT_RGBA_F16
						end
					end
					addr_stack @a0, frame.sctx
					a0 += ShLowCtx.sob
					a1 = shdr.SH_OP_FS_OUT
					a2 = mem64[bnode + defs.AstNode.val]
					a4 = 0
					a5 = 0
					invoke shdr.push_op
				elseif t0 == defs.SHB_INPUT then
					// Fragment varying prologue: emit SH_OP_BARY_F for each used lane in bary_used_mask
					t1:32 = mem32[bnode + defs.AstNode.flags]
					if t1 == defs.SHSEM_VARYINGS then
						a2 = mem64[bnode + defs.AstNode.val]
						if a2 ~= 0 then
							a0 = hs
							a1:32 = mem32[bnode + defs.AstNode.d]
							invoke _h_sym_ptr
							t0:32 = mem32[r0 + defs.Sym.slot]
							mem64[stack + frame.bary_base] = t0
							t0 = 0
							mem64[stack + frame.bary_lane] = t0
							while t0 <u 16 do
								a3 = t0
								a0 = 1
								t1 = 0
								while t1 <u a3 do
									a0 <<= 1
									t1 += 1
								end
								a2 = mem64[bnode + defs.AstNode.val]
								a2 &= a0
								if a2 ~= 0 then
									t1 = a0
									t1 <<= 1
									t1 -= 1
									t1 = ~t1
									a2 = mem64[bnode + defs.AstNode.val]
									a2 &= t1
									if a2 == 0 then
										a5 = 1
									else
										a5 = 0
									end
									addr_stack @a0, frame.sctx
									a0 += ShLowCtx.sob
									a1 = shdr.SH_OP_BARY_F
									a2 = mem64[stack + frame.bary_base]
									a3 = mem64[stack + frame.bary_lane]
									a2 += a3
									a4 = 0
									invoke shdr.push_op
								end
								t0 = mem64[stack + frame.bary_lane]
								t0 += 1
								mem64[stack + frame.bary_lane] = t0
							end
						end
					end
				end
				cur:32 = mem32[bnode + defs.AstNode.next]
			end

			// Lower body NK_BLOCK
			addr_stack @a0, frame.sctx
			a1:32 = mem32[np + defs.AstNode.b]
			a2 = mem64[a0 + ShLowCtx.num_locals]
			invoke _lower_block
			if r0 == 0 then
				goto .lsd_ret
			end

			// Emit terminating SH_OP_END
			addr_stack @a0, frame.sctx
			a0 += ShLowCtx.sob
			a1 = shdr.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shdr.push_op

			// Resolve scratch vregs 248..255
			addr_stack @t0, frame.sctx
			a0 = mem64[t0 + ShLowCtx.sob + shdr.SOB_OPS]
			a1 = mem64[t0 + ShLowCtx.sob + shdr.SOB_LEN]
			invoke shdr._resolve_scratch_vregs

			// Store ShaderDecl in ST_SHADERS (growing dynamically if needed)
			cur = mem64[state + sapphire.ST_SHADER_LEN]
			t1 = mem64[state + sapphire.ST_SHADER_CAP]
			if cur >=s t1 then
				if t1 == 0 then
					t1 = shdr.SHADER_INIT
				else
					t1 <<= 1
				end
				mem64[state + sapphire.ST_SHADER_CAP] = t1
				a0 = t1
				a0 <<= 7
				invoke sys.alloc
				a1 = mem64[state + sapphire.ST_SHADERS]
				if a1 ~= 0 then
					a2 = cur
					a2 <<= 4
					t0 = 0
					while t0 <s a2 do
						t1 = mem64[a1 + t0 * 8]
						mem64[r0 + t0 * 8] = t1
						t0 += 1
					end
				end
				mem64[state + sapphire.ST_SHADERS] = r0
			end
			t1 = cur
			t1 += 1
			mem64[state + sapphire.ST_SHADER_LEN] = t1
			a0 = cur
			invoke shdr.ptr
			bnode = r0

			t0 = mem64[dctx + direct_lower.DirectCtx.mod_idx]
			mem64[bnode + shdr.SD_MOD] = t0
			t0 = mem64[stack + frame.sh_name]
			mem64[bnode + shdr.SD_NAME] = t0
			t0 = mem64[stack + frame.lx]
			mem64[bnode + shdr.SD_LOCAL_X] = t0
			t0 = mem64[stack + frame.ly]
			mem64[bnode + shdr.SD_LOCAL_Y] = t0
			t0 = mem64[stack + frame.lz]
			mem64[bnode + shdr.SD_LOCAL_Z] = t0
			addr_stack @t1, frame.sctx
			t0 = mem64[t1 + ShLowCtx.num_bufs]
			mem32[bnode + shdr.SD_NUM_BUFS] = t0
			t0 = mem64[t1 + ShLowCtx.stage]
			mem32[bnode + shdr.SD_STAGE] = t0
			t0 = mem64[t1 + ShLowCtx.sob + shdr.SOB_OPS]
			mem64[bnode + shdr.SD_OPS] = t0
			t0 = mem64[t1 + ShLowCtx.sob + shdr.SOB_LEN]
			mem64[bnode + shdr.SD_OP_LEN] = t0
			t0 = mem64[dctx + direct_lower.DirectCtx.src_path]
			mem64[bnode + shdr.SD_FILE] = t0
			t0 = mem64[stack + frame.kw_line]
			mem64[bnode + shdr.SD_LINE] = t0
			t0 = mem64[state + sapphire.ST_CUR_EXP]
			mem64[bnode + shdr.SD_EXP_ID] = t0
			t0 = mem64[t1 + ShLowCtx.sob + shdr.SOB_LINES]
			mem64[bnode + shdr.SD_OP_LINES] = t0
			t0 = mem64[t1 + ShLowCtx.sab + shdr.SAB_BUF]
			mem64[bnode + shdr.SD_ALIASES] = t0
			t0 = mem64[t1 + ShLowCtx.sab + shdr.SAB_LEN]
			mem64[bnode + shdr.SD_ALIAS_LEN] = t0
			t0 = 0
			mem64[bnode + shdr.SD_RDNA2_ONLY] = t0
			r0 = 1
			.lsd_ret:
		end
		ret
	end

align 4
// lower_shader_emit(arg0=DirectCtx*, arg1=emit_node_id) -> ret0=1(ok)/0(err)
lower_shader_emit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dctx @ abi.s0, np @ abi.s1, hs @ abi.s2, sd @ abi.s3, sv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sh_name: u64, tgt_name: u64, lbl_name: u64, lbl_sym: u64, line: u64, prov_sink: u64, bptr: u64, blen: u64, gtgt: u64, smeta: u64[12], sea: u64[8], acia: u64[7]), align 16
			dctx = a0
			hs = mem64[dctx + direct_lower.DirectCtx.hydro_state]
			if hs == 0 then
				r0 = 0
				goto .lse_ret
			end
			a0 = hs
			// a1 = emit_node_id
			invoke _h_node_ptr
			np = r0
			t0:32 = mem32[np + defs.AstNode.line]
			mem64[stack + frame.line] = t0

			// Reject inside nobits or address region
			a0 = mem64[state + sapphire.ST_ACT_REG]
			if a0 >=s 0 then
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t1 = sapphire.REG_ATTR_NOBITS | sapphire.REG_ATTR_ADDRESS
				t0 &= t1
				if t0 ~= 0 then
					a0 = mem64[dctx + direct_lower.DirectCtx.src_path]
					a1 = mem64[stack + frame.line]
					addr.near @a2, dsh_m_nobits
					invoke sys.diag_err
					r0 = 0
					goto .lse_ret
				end
			end

			// Optional label emission via core.add_sym + core.add_stmt (indexed in ST_SYM_HT)
			t0 = 0
			mem64[stack + frame.lbl_name] = t0
			t1 = mem64[np + defs.AstNode.len]
			if t1 ~= 0 then
				a0 = mem64[np + defs.AstNode.ptr]
				a1 = t1
				invoke _slice_to_cstr
				mem64[stack + frame.lbl_name] = r0
				invoke core.mark_org_blocked
				a0 = sapphire.SYM_LABEL
				a1 = mem64[stack + frame.lbl_name]
				a2 = mem64[dctx + direct_lower.DirectCtx.mod_idx]
				a3 = -1
				a4 = mem64[dctx + direct_lower.DirectCtx.src_path]
				a5 = mem64[stack + frame.line]
				invoke core.add_sym
				mem64[stack + frame.lbl_sym] = r0
				a0 = sapphire.STMT_LABEL
				a1 = mem64[dctx + direct_lower.DirectCtx.src_path]
				a2 = mem64[stack + frame.line]
				a3 = mem64[dctx + direct_lower.DirectCtx.mod_idx]
				a4 = mem64[stack + frame.lbl_sym]
				a5 = 64
				invoke core.add_stmt
				t0 = mem64[stack + frame.lbl_sym]
				mem64[r0 + sapphire.SN_ARG1] = t0
			end

			// Resolve shader declaration in ST_SHADERS
			a1:32 = mem32[np + defs.AstNode.a]
			a0 = hs
			invoke _h_node_ptr
			t0 := r0
			a0 = mem64[t0 + defs.AstNode.ptr]
			a1 = mem64[t0 + defs.AstNode.len]
			invoke _slice_to_cstr
			mem64[stack + frame.sh_name] = r0
			a1 := r0
			a0 = mem64[dctx + direct_lower.DirectCtx.mod_idx]
			invoke shdr.find_decl
			if r0 <s 0 then
				a0 = mem64[dctx + direct_lower.DirectCtx.src_path]
				a1 = mem64[stack + frame.line]
				addr.near @a2, dsh_m_unk
				invoke sys.diag_err
				r0 = 0
				goto .lse_ret
			end
			a0 := r0
			invoke shdr.ptr
			sd = r0

			// Resolve target name (gpu.target or explicit target ident)
			t0:32 = mem32[np + defs.AstNode.op]
			if t0 ~= 0 then
				t1 = mem64[state + sapphire.ST_GPU_NAME]
				if t1 == 0 then
					a0 = mem64[dctx + direct_lower.DirectCtx.src_path]
					a1 = mem64[stack + frame.line]
					addr.near @a2, dsh_m_tgt
					invoke sys.diag_err
					r0 = 0
					goto .lse_ret
				end
				mem64[stack + frame.tgt_name] = t1
			else
				a1:32 = mem32[np + defs.AstNode.b]
				a0 = hs
				invoke _h_node_ptr
				t0 := r0
				a0 = mem64[t0 + defs.AstNode.ptr]
				a1 = mem64[t0 + defs.AstNode.len]
				invoke _slice_to_cstr
				mem64[stack + frame.tgt_name] = r0
			end

			// Optional Defogger ShaderProvSink
			t0 = 0
			mem64[stack + frame.prov_sink] = t0
			t0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
			if t0 ~= 0 then
				a0 = shir.ShaderProvSink.SIZE
				invoke sys.alloc
				sv = r0
				mem64[stack + frame.prov_sink] = sv
				t0 = mem64[sd + shdr.SD_OP_LEN]
				t0 <<= 5
				t0 += 512
				mem64[sv + shir.ShaderProvSink.rec_cap] = t0
				t1 = 0
				mem64[sv + shir.ShaderProvSink.rec_cnt] = t1
				a0 = t0
				a0 <<= 4
				invoke sys.alloc
				mem64[sv + shir.ShaderProvSink.recs] = r0
				t0 = 256
				mem64[sv + shir.ShaderProvSink.reg_cap] = t0
				t1 = 0
				mem64[sv + shir.ShaderProvSink.reg_cnt] = t1
				a0 = t0
				a0 <<= 4
				invoke sys.alloc
				mem64[sv + shir.ShaderProvSink.regs] = r0
			end

			// Lower shader to target bytes via shdr.lower_target
			a0 = sd
			a1 = mem64[stack + frame.tgt_name]
			addr_stack @a2, frame.smeta
			a3 = mem64[stack + frame.prov_sink]
			invoke shdr.lower_target
			if r0 == 0 then
				a0 = mem64[dctx + direct_lower.DirectCtx.src_path]
				a1 = mem64[stack + frame.line]
				addr.near @a2, dsh_m_low
				invoke sys.diag_err
				r0 = 0
				goto .lse_ret
			end
			mem64[stack + frame.bptr] = r0
			mem64[stack + frame.blen] = a1
			mem64[stack + frame.gtgt] = a2

			// Emit STMT_DATA with DI_KIND=1 raw byte buffer into active region
			invoke core.mark_org_blocked
			a0 = sapphire.DI_SIZE
			invoke sys.alloc
			sv = r0
			t0 = 1
			mem64[sv + sapphire.DI_KIND] = t0
			t0 = mem64[stack + frame.line]
			mem64[sv + sapphire.DI_LINE] = t0
			t0 = mem64[stack + frame.bptr]
			mem64[sv + sapphire.DI_PTR] = t0
			t0 = mem64[stack + frame.blen]
			mem64[sv + sapphire.DI_LEN] = t0

			a0 = sapphire.STMT_DATA
			a1 = mem64[dctx + direct_lower.DirectCtx.src_path]
			a2 = mem64[stack + frame.line]
			a3 = mem64[dctx + direct_lower.DirectCtx.mod_idx]
			a4 = mem64[dctx + direct_lower.DirectCtx.scope_id]
			a5 = 64
			invoke core.add_stmt
			t0 = 1
			mem64[r0 + sapphire.SN_ARG1] = t0
			mem64[r0 + sapphire.SN_ARG2] = sv
			mem64[r0 + sapphire.SN_ARG3] = t0

			// Record shader provenance for Defogger when --defogger is active
			t0 = mem64[stack + frame.prov_sink]
			if t0 ~= 0 then
				mem64[stack + frame.sea + debug_info.SEA_DATA_ITEM] = sv
				mem64[stack + frame.sea + debug_info.SEA_DECL] = sd
				t1 = mem64[stack + frame.gtgt]
				mem64[stack + frame.sea + debug_info.SEA_TARGET] = t1
				addr_stack @t1, frame.smeta
				mem64[stack + frame.sea + debug_info.SEA_META] = t1
				mem64[stack + frame.sea + debug_info.SEA_PROV] = t0
				t1 = mem64[dctx + direct_lower.DirectCtx.src_path]
				mem64[stack + frame.sea + debug_info.SEA_EMIT_FILE] = t1
				t1 = mem64[stack + frame.line]
				mem64[stack + frame.sea + debug_info.SEA_EMIT_LINE] = t1
				t1 = mem64[state + sapphire.ST_CUR_EXP]
				mem64[stack + frame.sea + debug_info.SEA_EMIT_EXP] = t1
				addr_stack @a0, frame.sea
				invoke debug_info.record_shader_emit
			end

			// Define all 12 metadata constants (<lbl>.SIZE, <lbl>.INSTRLEN, ...) if labeled
			sv = mem64[stack + frame.lbl_name]
			if sv ~= 0 then
				addr.near @sd, dsh_meta_fields
				hs = 0
				while hs <s 12 do
					a1 = mem64[sd + hs * 8]
					a1 += sd
					a0 = sv
					invoke sys.str_join_dot
					t0 = mem64[dctx + direct_lower.DirectCtx.mod_idx]
					mem64[stack + frame.acia + core_decl.ACIA_MOD] = t0
					t0 = mem64[dctx + direct_lower.DirectCtx.scope_id]
					mem64[stack + frame.acia + core_decl.ACIA_SCOPE] = t0
					mem64[stack + frame.acia + core_decl.ACIA_NAME] = r0
					addr_stack @t1, frame.smeta
					t0 = mem64[t1 + hs * 8]
					mem64[stack + frame.acia + core_decl.ACIA_LO] = t0
					t0 = 0
					mem64[stack + frame.acia + core_decl.ACIA_HI] = t0
					t0 = mem64[dctx + direct_lower.DirectCtx.src_path]
					mem64[stack + frame.acia + core_decl.ACIA_FILE] = t0
					t0 = mem64[stack + frame.line]
					mem64[stack + frame.acia + core_decl.ACIA_LINE] = t0
					addr_stack @a0, frame.acia
					invoke core_decl.add_const_int
					hs += 1
				end
			end

			r0 = 1
			.lse_ret:
		end
		ret
	end

// ============================================================================
// Read-Only String Tables
// ============================================================================

dsh_s_global_id:   byte "global_id", 0
dsh_s_local_id:    byte "local_id", 0
dsh_s_wg_id:       byte "wg_id", 0
dsh_s_in_pos:      byte "in_pos", 0
dsh_s_in_col:      byte "in_col", 0
dsh_s_in_uv:       byte "in_uv", 0
dsh_s_instance_id: byte "instance_id", 0
dsh_s_prim_id:     byte "prim_id", 0
dsh_s_r32u:        byte "r32u", 0
dsh_s_rgba32f:     byte "rgba32f", 0
dsh_s_fabs:        byte "fabs", 0
dsh_s_abs:         byte "abs", 0
dsh_s_fsqrt:       byte "fsqrt", 0
dsh_s_sqrt:        byte "sqrt", 0
dsh_s_frsq:        byte "frsq", 0
dsh_s_rsqrt:       byte "rsqrt", 0
dsh_s_frcp:        byte "frcp", 0
dsh_s_rcp:         byte "rcp", 0
dsh_s_ffloor:      byte "ffloor", 0
dsh_s_floor:       byte "floor", 0
dsh_s_ffract:      byte "ffract", 0
dsh_s_fract:       byte "fract", 0
dsh_s_fsin:        byte "fsin", 0
dsh_s_sin:         byte "sin", 0
dsh_s_fcos:        byte "fcos", 0
dsh_s_cos:         byte "cos", 0
dsh_s_fexp2:       byte "fexp2", 0
dsh_s_exp2:        byte "exp2", 0
dsh_s_flog2:       byte "flog2", 0
dsh_s_log2:        byte "log2", 0
dsh_s_fsat:        byte "fsat", 0
dsh_s_saturate:    byte "saturate", 0
dsh_s_ddx:         byte "ddx", 0
dsh_s_ddy:         byte "ddy", 0
dsh_s_clamp:       byte "clamp", 0
dsh_s_sample2d:    byte "sample2d", 0
dsh_s_load_sh32:   byte "load_shared_u32", 0
dsh_s_store_sh32:  byte "store_shared_u32", 0
dsh_s_min:         byte "min", 0
dsh_s_max:         byte "max", 0
dsh_s_min_u32:     byte "min_u32", 0
dsh_s_max_u32:     byte "max_u32", 0
dsh_s_min_s32:     byte "min_s32", 0
dsh_s_max_s32:     byte "max_s32", 0
dsh_s_fma:         byte "fma", 0
dsh_s_fnma:        byte "fnma", 0
dsh_s_select:      byte "select", 0
dsh_s_barrier:     byte "barrier", 0
dsh_s_discard:     byte "discard", 0

dsh_m_nobits:      byte "cannot emit shader inside nobits or address region", 0
dsh_m_unk:         byte "unknown shader in direct emit", 0
dsh_m_tgt:         byte "unknown or unset GPU target in direct shader emit", 0
dsh_m_low:         byte "direct shader lowering failed", 0
dsh_m_expr:        byte "unsupported expression in direct shader lowering", 0
dsh_m_cond:        byte "unsupported condition in direct shader lowering", 0
dsh_m_stmt:        byte "unsupported statement in direct shader lowering", 0

dsh_mf_size:       byte "SIZE", 0
dsh_mf_ilen:       byte "INSTRLEN", 0
dsh_mf_fregs:      byte "FULLREGS", 0
dsh_mf_cv4:        byte "CONSTVEC4S", 0
dsh_mf_bcb:        byte "BUF_CBASE", 0
dsh_mf_ucb:        byte "USER_CBASE", 0
dsh_mf_opc:        byte "OP_COUNT", 0
dsh_mf_nbuf:       byte "NUM_BUFS", 0
dsh_mf_lx:         byte "LOCAL_X", 0
dsh_mf_ly:         byte "LOCAL_Y", 0
dsh_mf_lz:         byte "LOCAL_Z", 0
dsh_mf_bstack:     byte "BSTACK", 0

align 8
dsh_meta_fields:
	qword dsh_mf_size - dsh_meta_fields, dsh_mf_ilen - dsh_meta_fields, dsh_mf_fregs - dsh_meta_fields, dsh_mf_cv4 - dsh_meta_fields, dsh_mf_bcb - dsh_meta_fields, dsh_mf_ucb - dsh_meta_fields
	qword dsh_mf_opc - dsh_meta_fields, dsh_mf_nbuf - dsh_meta_fields, dsh_mf_lx - dsh_meta_fields, dsh_mf_ly - dsh_meta_fields, dsh_mf_lz - dsh_meta_fields, dsh_mf_bstack - dsh_meta_fields
