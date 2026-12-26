// tools/hydro/emit_inline.asm — 2-deep multi-statement, void, nested-leaf & cross-module inlining helpers
// ---- 2-Deep Multi-Statement, Void, Nested-Leaf & Cross-Module Inlining Helpers (Milestone 6B) ----

// cur_inl_frame(state) -> ret0 = ptr to top active InlFrame (0 if inl_depth == 0)
contract cur_inl_frame
	inputs    state
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_net 0
end
align 4
cur_inl_frame:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 = mem64[state + defs.State.inl_depth]
		if t0 == 0 then
			r0 = 0
		else
			t0 -= 1
			t0 <<= 8
			r0 := state
			r0 += defs.State.inl_frames
			r0 += t0
		end
		ret
	end

// lookup_inline_param(sym_id: arg0, state) -> ret0 = kind (0=none, 1=imm, 2=r_sK, 3=e_slot, 4=l_slot), ret1 = val
contract lookup_inline_param
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
lookup_inline_param:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_id @ abi.s0, s_fr @ abi.s1
		frame save abi.s0, abi.s1, align 16
			t0 = mem64[state + defs.State.inl_depth]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			s_id := a0
			t0 -= 1
			t0 <<= 8
			s_fr := state
			s_fr += defs.State.inl_frames
			s_fr += t0
			r0 = 0
			r1 = mem64[s_fr + defs.InlFrame.var_cnt]
			while r0 <u r1 do
				t0 := s_fr
				t0 += defs.InlFrame.sym
				t1 = mem32[t0 + r0 * 4]
				if t1 == s_id then
					t0 := s_fr
					t0 += defs.InlFrame.val
					r1 = mem64[t0 + r0 * 8]
					t0 := s_fr
					t0 += defs.InlFrame.kind
					r0 = mem8[t0 + r0]
					goto .done
				end
				r0 += 1
			end
			r0 = 0
			r1 = 0
		.done:
		end
		ret
	end

// emit_inl_store_t0(sym_id: arg0, state) -> ret0 = 1 if stored to inline frame.e<val>, else 0
contract emit_inl_store_t0
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_inl_store_t0:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
		let s_val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			invoke lookup_inline_param
			if r0 == 3 then
				s_val := r1
				addr.near @a0, codegen.s_spill_e
				invoke hsys.out_cstr
				a0 := s_val
				invoke hsys.out_u64
				addr.near @a0, codegen.s_spill_e_end
				invoke hsys.out_cstr
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

// inl_single_ret_expr(fn_id: arg0, state) -> ret0 = return expr node ID for an INL_EXPR function
contract inl_single_ret_expr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
inl_single_ret_expr:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.c]
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.a]
			invoke parser.node_ptr
			r0 = mem32[r0 + defs.AstNode.a]
		end
		ret
	end

// inline_expr_ok(expr_id: arg0, ctx_ptr: arg1, state) -> ret0 = 1 if safe & within budget else 0
// ctx layout (u64[7]): +0 budget, +8 cold_calls_rem, +16 vars_used, +24 is_xmod, +32 orig_mod, +40 cur_fn_id, +48 has_cold_call
contract inline_expr_ok
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
inline_expr_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_ctx @ abi.s1, s_kind @ abi.s2, s_arg @ abi.s3, s_id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				r0 = 1
				goto .done
			end
			s_id := a0
			s_ctx := a1
			t0 = mem64[s_ctx]
			if t0 == 0 then
				r0 = 0
				goto .done
			end
			t0 -= 1
			mem64[s_ctx] = t0
			invoke parser.node_ptr
			s_np := r0
			a0 = mem32[s_np + defs.AstNode.type_id]
			invoke sema.is_vec_type
			if r0 ~= 0 then
				r0 = 0
				goto .done
			end
			s_kind = mem32[s_np + defs.AstNode.kind]
			match s_kind
			when defs.NK_METHOD_CALL, defs.NK_RAW_ASM, defs.NK_ASM_PORTABLE, defs.NK_RECORD_LIT, defs.NK_STR_LIT then
				r0 = 0
				goto .done
			when defs.NK_IDENT then
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.kind]
				if t0 == defs.SYMK_PARAM then
					r0 = 1
				elseif t0 == defs.SYMK_LOCAL then
					r0 = 1
				elseif t0 == defs.SYMK_CONST then
					r0 = 1
				elseif t0 == defs.SYMK_PIN then
					t1 = mem64[s_ctx + 24]
					if t1 == 0 then
						r0 = 1
					else
						r0 = 0
					end
				else
					r0 = 0
				end
				goto .done
			when defs.NK_UNARY then
				t0 = mem32[s_np + defs.AstNode.op]
				if t0 == defs.OP_ADDR then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_CAST then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_FIELD then
				t0 = mem32[s_np + defs.AstNode.op]
				if t0 == 1 then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					invoke sema.sym_ptr
					t0 = mem32[r0 + defs.Sym.kind]
					if t0 == defs.SYMK_CONST then
						r0 = 1
						goto .done
					elseif t0 == defs.SYMK_ENUM_VAR then
						r0 = 1
						goto .done
					elseif t0 ~= defs.SYMK_FIELD then
						r0 = 0
						goto .done
					end
				end
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_INDEX then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_BINARY then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_CALL then
				t0 = mem32[s_np + defs.AstNode.flags]
				movi @t1, defs.NFLG_INDIRECT_CALL
				t0 &= t1
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				t0 = mem32[s_np + defs.AstNode.op]
				if t0 ~= 0 then
					// Pure 1-return scalar intrinsics only (bswap/clz/ctz/popcnt/rol/ror)
					if t0 >=u defs.INTR_BSWAP16 then
						if t0 <=u defs.INTR_POPCNT64 then
							goto .intr_args
						end
					end
					if t0 >=u defs.INTR_ROL32 then
						if t0 <=u defs.INTR_ROR64 then
							goto .intr_args
						end
					end
					r0 = 0
					goto .done
				.intr_args:
					s_arg = mem32[s_np + defs.AstNode.b]
					while s_arg ~= 0 do
						a0 := s_arg
						a1 := s_ctx
						invoke inline_expr_ok
						if r0 == 0 then
							goto .done
						end
						a0 := s_arg
						invoke parser.node_ptr
						s_arg = mem32[r0 + defs.AstNode.next]
					end
					r0 = 1
					goto .done
				end
				// Direct call: validate all argument expressions first
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				s_arg = mem32[s_np + defs.AstNode.b]
				while s_arg ~= 0 do
					a0 := s_arg
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
					a0 := s_arg
					invoke parser.node_ptr
					s_arg = mem32[r0 + defs.AstNode.next]
				end
				a0 = mem32[s_np + defs.AstNode.d]
				invoke sema.sym_ptr
				s_arg := r0 // callee_sym*
				t0 = mem32[s_arg + defs.Sym.node_id]
				if t0 ~= 0 then
					t1 = mem64[s_ctx + 40] // cur_fn_id
					if t0 ~= t1 then
						t1 = mem64[state + defs.State.inl_depth]
						if t1 == 0 then
							// Probe depth-2 inlining: temporarily push frame 0 metadata
							t0 := state
							t0 += defs.State.inl_frames
							t1 = mem64[s_ctx + 40]
							mem64[t0 + defs.InlFrame.fn_id] = t1
							t1 = mem64[s_ctx + 24]
							mem64[t0 + defs.InlFrame.mod_sym] = t1
							t1 = mem64[s_ctx + 32]
							mem64[t0 + defs.InlFrame.orig_mod] = t1
							t1 = 1
							mem64[state + defs.State.inl_depth] = t1
							a0 := s_id
							invoke can_inline_leaf
							t1 = 0
							mem64[state + defs.State.inl_depth] = t1
							if r0 ~= 0 then
								r0 = 1
								goto .done
							end
						end
					end
				end
				// Residual non-inlined cold invoke
				t0 = mem64[s_ctx + 8]
				if t0 == 0 then
					r0 = 0
					goto .done
				end
				t0 -= 1
				mem64[s_ctx + 8] = t0
				t1 = 1
				mem64[s_ctx + 48] = t1
				t0 = mem32[s_arg + defs.Sym.ret2_type_id]
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_arg + defs.Sym.type_id]
				invoke sema.is_vec_type
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end
				t0 = mem64[s_ctx + 24] // is_xmod
				if t0 ~= 0 then
					t1 = mem32[s_arg + defs.Sym.kind]
					if t1 ~= defs.SYMK_FUNC then
						if t1 ~= defs.SYMK_IMPORT_FUNC then
							r0 = 0
							goto .done
						end
					end
					t1 = mem32[s_arg + defs.Sym.flags]
					t1 &= defs.SFLG_EXTERN_C
					if t1 ~= 0 then
						r0 = 0
						goto .done
					end
					t0 = mem32[s_arg + defs.Sym.slot]
					t1 = mem64[s_ctx + 32] // orig_mod
					if t1 == 0 then
						r0 = 0
						goto .done
					end
					if t0 ~= t1 then
						r0 = 0
						goto .done
					end
				end
				r0 = 1
				goto .done
			else
				r0 = 1
			end
		.done:
		end
		ret
	end

// inline_stmt_ok(stmt_id: arg0, ctx_ptr: arg1, state) -> ret0 = 1 if safe & within budget else 0
contract inline_stmt_ok
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
inline_stmt_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_ctx @ abi.s1, s_kind @ abi.s2, s_cur @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = 1
				goto .done
			end
			s_ctx := a1
			t0 = mem64[s_ctx]
			if t0 == 0 then
				r0 = 0
				goto .done
			end
			t0 -= 1
			mem64[s_ctx] = t0
			invoke parser.node_ptr
			s_np := r0
			s_kind = mem32[s_np + defs.AstNode.kind]
			match s_kind
			when defs.NK_BLOCK then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_ctx
					invoke inline_stmt_ok
					if r0 == 0 then
						goto .done
					end
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				r0 = 1
				goto .done
			when defs.NK_LOCAL then
				t0 = mem64[s_ctx + 16]
				t0 += 1
				if t0 >u defs.MAX_INL_VARS then
					r0 = 0
					goto .done
				end
				mem64[s_ctx + 16] = t0
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 == 0 then
					r0 = 0
					goto .done
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.flags]
				t0 &= defs.SFLG_ADDR_TAKEN
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = mem32[r0 + defs.Sym.type_id]
				invoke sema.type_ptr
				t0 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_STRUCT then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_ARRAY then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_VEC then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke inline_expr_ok
				else
					r0 = 1
				end
				goto .done
			when defs.NK_ASSIGN then
				s_cur = mem32[s_np + defs.AstNode.a] // lhs node id
				a0 := s_cur
				invoke parser.node_ptr
				s_kind := r0 // lhs node*
				a0 = mem32[s_kind + defs.AstNode.type_id]
				invoke sema.type_ptr
				t0 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_STRUCT then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_ARRAY then
					r0 = 0
					goto .done
				elseif t0 == defs.TY_VEC then
					r0 = 0
					goto .done
				end
				t0 = mem32[s_kind + defs.AstNode.kind]
				if t0 == defs.NK_IDENT then
					a0 = mem32[s_kind + defs.AstNode.d]
					if a0 == 0 then
						r0 = 0
						goto .done
					end
					invoke sema.sym_ptr
					t1 = mem32[r0 + defs.Sym.kind]
					if t1 == defs.SYMK_LOCAL then
						// ok
					elseif t1 == defs.SYMK_PARAM then
						// ok
					elseif t1 == defs.SYMK_PIN then
						t0 = mem64[s_ctx + 24]
						if t0 ~= 0 then
							r0 = 0
							goto .done
						end
					else
						r0 = 0
						goto .done
					end
				elseif t0 == defs.NK_FIELD then
					t1 = mem32[s_kind + defs.AstNode.op]
					if t1 == 1 then
						r0 = 0
						goto .done
					end
					a0 := s_cur
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
				elseif t0 == defs.NK_INDEX then
					a0 := s_cur
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
				elseif t0 == defs.NK_UNARY then
					t1 = mem32[s_kind + defs.AstNode.op]
					if t1 ~= defs.OP_DEREF then
						r0 = 0
						goto .done
					end
					a0 = mem32[s_kind + defs.AstNode.a]
					a1 := s_ctx
					invoke inline_expr_ok
					if r0 == 0 then
						goto .done
					end
				else
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_IF then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke inline_stmt_ok
				if r0 == 0 then
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke inline_stmt_ok
				else
					r0 = 1
				end
				goto .done
			when defs.NK_RETURN then
				t0 = mem32[s_np + defs.AstNode.b]
				if t0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = mem32[s_np + defs.AstNode.a]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke inline_expr_ok
				else
					r0 = 1
				end
				goto .done
			when defs.NK_EXPR_STMT then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_ctx
				invoke inline_expr_ok
				goto .done
			when defs.NK_CONST_IF then
				t0 = mem64[s_np + defs.AstNode.val]
				if t0 == 1 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_ctx
					invoke inline_stmt_ok
				elseif t0 == 2 then
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_ctx
					invoke inline_stmt_ok
				else
					r0 = 1
				end
				goto .done
			else
				r0 = 0
			end
		.done:
		end
		ret
	end

// can_inline_leaf(call_id: arg0, state) -> ret0 = mode (0=INL_NONE, 1=INL_EXPR, 2=INL_STMTS), ret1 = fn_node_id
contract can_inline_leaf
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
can_inline_leaf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_call @ abi.s0, s_sym @ abi.s1, s_fn @ abi.s2, s_fn_id @ abi.s3, s_depth @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u64[7], cur_p: u64, inl_flag: u64), align 16
			s_depth = mem64[state + defs.State.inl_depth]
			if s_depth >=u defs.MAX_INL_DEPTH then
				goto .no
			end
			if a0 == 0 then
				goto .no
			end
			invoke parser.node_ptr
			s_call := r0
			if s_depth == 0 then
				t0 = mem32[s_call + defs.AstNode.flags]
				movi @t1, defs.NFLG_NO_INLINE
				t0 &= t1
				if t0 ~= 0 then
					goto .no
				end
			end
			t0 = mem32[s_call + defs.AstNode.kind]
			if t0 ~= defs.NK_CALL then
				goto .no
			end
			t0 = mem32[s_call + defs.AstNode.op]
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[s_call + defs.AstNode.flags]
			movi @t1, defs.NFLG_INDIRECT_CALL
			t0 &= t1
			if t0 ~= 0 then
				goto .no
			end
			a0 = mem32[s_call + defs.AstNode.d]
			if a0 == 0 then
				goto .no
			end
			invoke sema.sym_ptr
			s_sym := r0
			t0 = mem32[s_sym + defs.Sym.kind]
			if t0 ~= defs.SYMK_FUNC then
				if t0 ~= defs.SYMK_METHOD then
					if t0 ~= defs.SYMK_IMPORT_FUNC then
						goto .no
					end
				end
			end
			t0 = mem32[s_sym + defs.Sym.flags]
			movi @t1, defs.SFLG_NOINLINE
			t0 &= t1
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[s_sym + defs.Sym.flags]
			movi @t1, defs.SFLG_INLINE
			t0 &= t1
			mem64[stack + frame.inl_flag] = t0
			t0 = mem32[s_sym + defs.Sym.flags]
			t1 = defs.SFLG_EXPORT_C | defs.SFLG_EXTERN_C
			t0 &= t1
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem32[s_sym + defs.Sym.ret2_type_id]
			if t0 ~= 0 then
				goto .no
			end
			t0 = mem64[s_sym + defs.Sym.val]
			t1 = mem64[stack + frame.inl_flag]
			if t1 ~= 0 then
				if t0 >u defs.MAX_INL_VARS then
					goto .no
				end
			else
				if t0 >u 6 then
					goto .no
				end
			end
			a0 = mem32[s_sym + defs.Sym.type_id]
			if a0 ~= defs.TY_ID_VOID then
				invoke sema.type_ptr
				t0 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_STRUCT then
					goto .no
				elseif t0 == defs.TY_ARRAY then
					goto .no
				elseif t0 == defs.TY_VEC then
					goto .no
				end
			end

			s_fn_id = mem32[s_sym + defs.Sym.node_id]
			if s_fn_id == 0 then
				goto .no
			end
			t0 = mem64[state + defs.State.cur_fn_node]
			if s_fn_id == t0 then
				goto .no
			end
			// Reject recursion against any active inline frame
			t0 = 0
			while t0 <u s_depth do
				t1 := t0
				t1 <<= 8
				a0 := state
				a0 += defs.State.inl_frames
				a0 += t1
				a1 = mem64[a0 + defs.InlFrame.fn_id]
				if a1 == s_fn_id then
					goto .no
				end
				t0 += 1
			end

			a0 := s_fn_id
			invoke parser.node_ptr
			s_fn := r0
			t0 = mem32[s_fn + defs.AstNode.kind]
			if t0 ~= defs.NK_FUNC_DECL then
				goto .no
			end
			t0 = mem32[s_fn + defs.AstNode.c]
			if t0 == 0 then
				goto .no
			end
			t0 = mem32[s_fn + defs.AstNode.flags]
			movi @t1, defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C | defs.NFLG_EXTERN_ASM | defs.NFLG_HAS_RET2 | defs.NFLG_HAS_DEFER | defs.NFLG_ASM_WIDE | defs.NFLG_ASM_FP | defs.NFLG_NOINLINE
			t0 &= t1
			if t0 ~= 0 then
				goto .no
			end

			// Cross-module gates & orig_mod propagation
			addr_stack @a1, frame.ctx
			t0 = 0
			mem64[a1 + 24] = t0 // is_xmod = 0
			mem64[a1 + 32] = t0 // orig_mod = 0
			if s_depth ~= 0 then
				invoke cur_inl_frame
				t0 = mem64[r0 + defs.InlFrame.mod_sym]
				if t0 ~= 0 then
					// Depth-2 helper inside a cross-module frame: inherit if same orig_mod
					t0 = mem32[s_sym + defs.Sym.slot]
					t1 = mem64[r0 + defs.InlFrame.orig_mod]
					if t0 == t1 then
						t0 = mem32[s_sym + defs.Sym.flags]
						movi @a0, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
						t0 &= a0
						if t0 ~= 0 then
							goto .no
						end
						addr_stack @a1, frame.ctx
						t0 = 1
						mem64[a1 + 24] = t0
						mem64[a1 + 32] = t1
						goto .xmod_done
					end
					t0 = mem32[s_sym + defs.Sym.kind]
					if t0 ~= defs.SYMK_IMPORT_FUNC then
						goto .no
					end
				end
			end
			t0 = mem32[s_sym + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				t0 = mem32[s_sym + defs.Sym.flags]
				movi @t1, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
				t0 &= t1
				if t0 ~= 0 then
					goto .no
				end
				a0 = mem32[s_sym + defs.Sym.slot]
				if a0 == 0 then
					goto .no
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.flags]
				movi @t1, defs.SFLG_ROOT_MOD
				t0 &= t1
				if t0 == 0 then
					goto .no
				end
				a0 = mem32[s_fn + defs.AstNode.d]
				if a0 == 0 then
					goto .no
				end
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.slot]
				addr_stack @a1, frame.ctx
				t1 = 1
				mem64[a1 + 24] = t1
				mem64[a1 + 32] = t0
			end
		.xmod_done:

			// All params must be scalar/ptr/enum/float & not address-taken
			t0 = mem32[s_fn + defs.AstNode.a]
			mem64[stack + frame.cur_p] = t0
			while t0 ~= 0 do
				a0 := t0
				invoke parser.node_ptr
				t1 = mem32[r0 + defs.AstNode.next]
				mem64[stack + frame.cur_p] = t1
				a0 = mem32[r0 + defs.AstNode.d]
				invoke sema.sym_ptr
				t1 = mem32[r0 + defs.Sym.flags]
				t1 &= defs.SFLG_ADDR_TAKEN
				if t1 ~= 0 then
					goto .no
				end
				a0 = mem32[r0 + defs.Sym.type_id]
				invoke sema.type_ptr
				t1 = mem32[r0 + defs.TypeDesc.kind]
				if t1 == defs.TY_STRUCT then
					goto .no
				elseif t1 == defs.TY_ARRAY then
					goto .no
				elseif t1 == defs.TY_VEC then
					goto .no
				end
				t0 = mem64[stack + frame.cur_p]
			end

			// Initialize validation context and validate body
			addr_stack @a1, frame.ctx
			if s_depth == 0 then
				t0 = defs.INL_BUDGET
				t1 = 1
			else
				t0 = 16
				t1 = 0
			end
			// Explicit `inline function` gets 4x node/statement budget
			a0 = mem64[stack + frame.inl_flag]
			if a0 ~= 0 then
				t0 <<= 2
			end
			mem64[a1] = t0            // budget
			mem64[a1 + 8] = t1        // cold_calls_rem
			t0 = mem64[s_sym + defs.Sym.val]
			mem64[a1 + 16] = t0       // vars_used = argc
			mem64[a1 + 40] = s_fn_id  // cur_fn_id
			t0 = 0
			mem64[a1 + 48] = t0       // has_cold_call = 0

			a0 = mem32[s_fn + defs.AstNode.c]
			invoke inline_stmt_ok
			if r0 == 0 then
				goto .no
			end

			// Classify INL_EXPR (single pure non-void `return <expr>`) vs INL_STMTS
			t0 = mem32[s_sym + defs.Sym.type_id]
			if t0 ~= defs.TY_ID_VOID then
				addr_stack @a1, frame.ctx
				t1 = mem64[a1 + 48] // has_cold_call
				if t1 == 0 then
					a0 = mem32[s_fn + defs.AstNode.c]
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.a]
					if a0 ~= 0 then
						invoke parser.node_ptr
						t0 = mem32[r0 + defs.AstNode.next]
						if t0 == 0 then
							t0 = mem32[r0 + defs.AstNode.kind]
							if t0 == defs.NK_RETURN then
								t0 = mem32[r0 + defs.AstNode.b]
								if t0 == 0 then
									t0 = mem32[r0 + defs.AstNode.a]
									if t0 ~= 0 then
										r0 = defs.INL_EXPR
										r1 := s_fn_id
										goto .done
									end
								end
							end
						end
					end
				end
			end
			r0 = defs.INL_STMTS
			r1 := s_fn_id
			goto .done
		.no:
			r0 = defs.INL_NONE
			r1 = 0
		.done:
		end
		ret
	end

// scan_inl_vars(stmt_id: arg0, scan_ctx: arg1, state)
// scan_ctx layout (u64[10]): +0 mut_mask, +8 n_locs, +16 loc_buf: u32[16]
contract scan_inl_vars
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
scan_inl_vars:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_ctx @ abi.s1, s_cur @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				goto .done
			end
			s_ctx := a1
			invoke parser.node_ptr
			s_np := r0
			t0 = mem32[s_np + defs.AstNode.kind]
			match t0
			when defs.NK_BLOCK then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_ctx
					invoke scan_inl_vars
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_IF then
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_ctx
				invoke scan_inl_vars
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_ctx
					invoke scan_inl_vars
				end
			when defs.NK_CONST_IF then
				t1 = mem64[s_np + defs.AstNode.val]
				if t1 == 1 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_ctx
					invoke scan_inl_vars
				elseif t1 == 2 then
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_ctx
					invoke scan_inl_vars
				end
			when defs.NK_LOCAL then
				s_cur = mem32[s_np + defs.AstNode.d]
				if s_cur ~= 0 then
					t0 = mem64[s_ctx + 8] // n_locs
					t1 = 0
					a0 := s_ctx
					a0 += 16
					while t1 <u t0 do
						a1 = mem32[a0 + t1 * 4]
						if a1 == s_cur then
							goto .done
						end
						t1 += 1
					end
					if t0 <u defs.MAX_INL_VARS then
						mem32[a0 + t0 * 4] = s_cur:32
						t0 += 1
						mem64[s_ctx + 8] = t0
					end
				end
			when defs.NK_ASSIGN then
				a0 = mem32[s_np + defs.AstNode.a]
				invoke parser.node_ptr
				t1 = mem32[r0 + defs.AstNode.kind]
				if t1 == defs.NK_IDENT then
					a0 = mem32[r0 + defs.AstNode.d]
					if a0 ~= 0 then
						invoke sema.sym_ptr
						t1 = mem32[r0 + defs.Sym.kind]
						if t1 == defs.SYMK_PARAM then
							t0 = mem32[r0 + defs.Sym.slot]
							t1 = 1
							while t0 >u 0 do
								t1 <<= 1
								t0 -= 1
							end
							t0 = mem64[s_ctx]
							t0 |= t1
							mem64[s_ctx] = t0
						end
					end
				end
			end
		.done:
		end
		ret
	end

// gate_check_call(call_id: arg0, gctx: arg1, state)
// gctx layout (u64[3]): +0 caller_spilled_gp, +8 rem_budget, +16 rem_sites
contract gate_check_call
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
gate_check_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_call_id @ abi.s0, s_gctx @ abi.s1, s_fn_id @ abi.s2, s_body @ abi.s3, s_extra @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scan: u64[10], ictx: u64[7], inl_mode: u64), align 16
			s_call_id := a0
			s_gctx := a1
			invoke can_inline_leaf
			if r0 == defs.INL_NONE then
				goto .done
			end
			mem64[stack + frame.inl_mode] = r0
			s_fn_id := r1
			// Explicit `inline function`: generous budget, skip small-leaf pressure/site gates
			// (recursion, ABI exclusions, noinline, and MAX_INL_DEPTH are already enforced by can_inline_leaf)
			a0 := s_call_id
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.d]
			if a0 ~= 0 then
				invoke sema.sym_ptr
				t0 = mem32[r0 + defs.Sym.flags]
				movi @t1, defs.SFLG_INLINE
				t0 &= t1
				if t0 ~= 0 then
					goto .done
				end
			end
			// Per-caller auto-inline call-site cap (applies to both INL_EXPR and INL_STMTS)
			t1 = mem64[s_gctx + 16]
			if t1 == 0 then
				goto .reject
			end
			t0 = mem64[stack + frame.inl_mode]
			if t0 == defs.INL_EXPR then
				t1 -= 1
				mem64[s_gctx + 16] = t1
				goto .done
			end
			a0 := s_fn_id
			invoke parser.node_ptr
			s_body = mem32[r0 + defs.AstNode.c]

			// Count callee locals + mutated params
			addr_stack @a1, frame.scan
			t0 = 0
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			a0 := s_body
			invoke scan_inl_vars
			addr_stack @a1, frame.scan
			t0 = mem64[a1]
			s_extra = mem64[a1 + 8]
			while t0 ~= 0 do
				t1 := t0
				t1 &= 1
				s_extra += t1
				t0 >>= 1
			end

			// Measure callee AST node cost (48 - remaining budget)
			addr_stack @a1, frame.ictx
			t0 = 48
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			t0 = 0
			mem64[a1 + 16] = t0
			mem64[a1 + 24] = t0
			mem64[a1 + 32] = t0
			mem64[a1 + 40] = s_fn_id
			mem64[a1 + 48] = t0
			a0 := s_body
			invoke inline_stmt_ok
			addr_stack @a1, frame.ictx
			t1 = mem64[a1]
			t0 = 48
			t0 -= t1

			// Register-pressure gate: if caller is heavily GP-spilled (>= 4 spilled locals), gate heavy multi-local callees
			t1 = mem64[s_gctx]
			if t1 >=u 4 then
				if s_extra >=u 2 then
					goto .reject
				end
				if t0 >u 28 then
					goto .reject
				end
			end

			// Per-caller expansion budget gate
			t1 = mem64[s_gctx + 8]
			if t0 >u t1 then
				goto .reject
			end
			t1 -= t0
			mem64[s_gctx + 8] = t1
			t1 = mem64[s_gctx + 16]
			t1 -= 1
			mem64[s_gctx + 16] = t1
			goto .done
		.reject:
			a0 := s_call_id
			invoke parser.node_ptr
			t0 = mem32[r0 + defs.AstNode.flags]
			movi @t1, defs.NFLG_NO_INLINE
			t0 |= t1
			mem32[r0 + defs.AstNode.flags] = t0:32
		.done:
		end
		ret
	end

// gate_caller_inlines_walk(nid: arg0, gctx: arg1, state)
contract gate_caller_inlines_walk
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
gate_caller_inlines_walk:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_nid @ abi.s0, s_gctx @ abi.s1, s_np @ abi.s2, s_cur @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				goto .done
			end
			s_nid := a0
			s_gctx := a1
			invoke parser.node_ptr
			s_np := r0
			t0 = mem32[s_np + defs.AstNode.kind]
			match t0
			when defs.NK_BLOCK then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_IF then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_WHILE then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_FOR_RANGE then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.c]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_MATCH then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_WHEN_ARM then
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_LOCAL then
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_LOCAL2 then
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_ASSIGN then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_RETURN then
				a0 = mem32[s_np + defs.AstNode.a]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_EXPR_STMT then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_DEFER then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_CONST_IF then
				t1 = mem64[s_np + defs.AstNode.val]
				if t1 == 1 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				elseif t1 == 2 then
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
				end
			when defs.NK_CONST_FOR then
				s_cur = mem32[s_np + defs.AstNode.d]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_BINARY then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_UNARY then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_CAST then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_FIELD then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_INDEX then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
			when defs.NK_CALL then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				a0 := s_nid
				a1 := s_gctx
				invoke gate_check_call
			when defs.NK_METHOD_CALL then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_gctx
				invoke gate_caller_inlines_walk
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_RECORD_LIT then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.a]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			when defs.NK_ASM_PORTABLE then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.a]
					a1 := s_gctx
					invoke gate_caller_inlines_walk
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
			end
		.done:
		end
		ret
	end

// gate_caller_inlines(body_nid: arg0, caller_spilled_gp: arg1, state)
contract gate_caller_inlines
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
gate_caller_inlines:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		frame save abi.lr, locals(gctx: u64[3]), align 16
			mem64[stack + frame.gctx] = a1
			t0 = 160
			addr_stack @a1, frame.gctx
			mem64[a1 + 8] = t0
			t0 = defs.INL_MAX_AUTO_SITES
			mem64[a1 + 16] = t0
			invoke gate_caller_inlines_walk
		end
		ret
	end

// bind_inline_args(call_id: arg0, fn_id: arg1, depth: arg2, state) -> ret0 = next_depth (pushes InlFrame & increments inl_depth)
contract bind_inline_args
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
bind_inline_args:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_arg @ abi.s0, s_prm @ abi.s1, s_cur_d @ abi.s2, s_i @ abi.s3, s_psym @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_k: u64, tmp_v: u64, fn_id: u64, mod_sym: u64, orig_mod: u64, is_void: u64, mask: u64, scan: u64[10], l_sym: u32[16], l_kind: u8[16], l_val: u64[16]), align 16
			s_cur_d := a2
			mem64[stack + frame.fn_id] = a1
			invoke parser.node_ptr
			s_arg = mem32[r0 + defs.AstNode.b]
			a0 = mem32[r0 + defs.AstNode.d]
			invoke sema.sym_ptr
			t0 = mem32[r0 + defs.Sym.type_id]
			if t0 == defs.TY_ID_VOID then
				t1 = 1
			else
				t1 = 0
			end
			mem64[stack + frame.is_void] = t1
			s_prm := r0
			t0 = mem64[state + defs.State.inl_depth]
			if t0 ~= 0 then
				invoke cur_inl_frame
				t0 = mem64[r0 + defs.InlFrame.mod_sym]
				if t0 ~= 0 then
					t1 = mem32[s_prm + defs.Sym.slot]
					a1 = mem64[r0 + defs.InlFrame.orig_mod]
					if t1 == a1 then
						mem64[stack + frame.mod_sym] = t0
						mem64[stack + frame.orig_mod] = a1
						goto .mod_done
					end
				end
			end
			t0 = mem32[s_prm + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				t1 = mem32[s_prm + defs.Sym.slot]
				mem64[stack + frame.mod_sym] = t1
				a0 = mem64[stack + frame.fn_id]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.d]
				invoke sema.sym_ptr
				t1 = mem32[r0 + defs.Sym.slot]
				mem64[stack + frame.orig_mod] = t1
			else
				t0 = mem64[state + defs.State.inl_depth]
				if t0 ~= 0 then
					invoke cur_inl_frame
					t1 = mem64[r0 + defs.InlFrame.mod_sym]
					mem64[stack + frame.mod_sym] = t1
					t1 = mem64[r0 + defs.InlFrame.orig_mod]
					mem64[stack + frame.orig_mod] = t1
				else
					t1 = 0
					mem64[stack + frame.mod_sym] = t1
					mem64[stack + frame.orig_mod] = t1
				end
			end
		.mod_done:

			// Pre-scan callee body for mutated params and local variables
			addr_stack @a1, frame.scan
			t0 = 0
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			a0 = mem64[stack + frame.fn_id]
			invoke parser.node_ptr
			s_prm = mem32[r0 + defs.AstNode.a]
			a0 = mem32[r0 + defs.AstNode.c]
			addr_stack @a1, frame.scan
			invoke scan_inl_vars

			s_i = 0
			t0 = 1
			mem64[stack + frame.mask] = t0
			while s_arg ~= 0 do
				a0 := s_prm
				invoke parser.node_ptr
				s_psym = mem32[r0 + defs.AstNode.d]
				s_prm = mem32[r0 + defs.AstNode.next]

				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = s_psym:32

				// Mutated param MUST spill to frame.e<s_cur_d>
				addr_stack @t0, frame.scan
				t0 = mem64[t0] // mut_mask
				t1 = mem64[stack + frame.mask]
				t0 &= t1
				if t0 ~= 0 then
					goto .spill_arg
				end

				a0 := s_arg
				invoke emit_expr.classify_simple_rhs
				if r0 == 1 then
					t0 = 1
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 2 then
					mem64[stack + frame.tmp_v] = r1
					a0 := r1
					invoke emit_slots.get_slot_reg
					if r0 <u codegen.GP_SLOT_LIMIT then
						t0 = 2
						mem64[stack + frame.tmp_k] = t0
						mem64[stack + frame.tmp_v] = r0
					else
						// Always spill addr-taken stack locals so callee writes/cold calls cannot alias caller
						a0 = mem64[stack + frame.tmp_v]
						invoke emit_slots.slot_is_addr_taken
						if r0 ~= 0 then
							goto .spill_arg
						end
						t0 = 4
						mem64[stack + frame.tmp_k] = t0
					end
				elseif r0 == 3 then
					t0 = 2
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 4 then
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				else
				.spill_arg:
					// Evaluate arg in outer inline frame and spill ONCE into frame.e<s_cur_d>
					a0 := s_arg
					a1 := s_cur_d
					invoke emit_expr.expr
					addr.near @a0, codegen.s_spill_e
					invoke hsys.out_cstr
					a0 := s_cur_d
					invoke hsys.out_u64
					addr.near @a0, codegen.s_spill_e_end
					invoke hsys.out_cstr
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = s_cur_d
					s_cur_d += 1
				end

				addr_stack @t0, frame.l_kind
				t1 = mem64[stack + frame.tmp_k]
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[stack + frame.tmp_v]
				mem64[t0 + s_i * 8] = t1

				a0 := s_arg
				invoke parser.node_ptr
				s_arg = mem32[r0 + defs.AstNode.next]
				t0 = mem64[stack + frame.mask]
				t0 <<= 1
				mem64[stack + frame.mask] = t0
				s_i += 1
			end

			// Append callee local variables as kind=3 (frame.e<s_cur_d>)
			addr_stack @a0, frame.scan
			s_prm = mem64[a0 + 8] // n_locs
			s_arg = 0
			while s_arg <u s_prm do
				addr_stack @a0, frame.scan
				a0 += 16
				t1 = mem32[a0 + s_arg * 4]
				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = 3
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				mem64[t0 + s_i * 8] = s_cur_d
				s_cur_d += 1
				s_i += 1
				s_arg += 1
			end

			// Publish new InlFrame at inl_frames[inl_depth] and increment inl_depth
			t0 = mem64[state + defs.State.inl_depth]
			t1 := t0
			t1 <<= 8
			s_arg := state
			s_arg += defs.State.inl_frames
			s_arg += t1
			t1 = mem64[stack + frame.fn_id]
			mem64[s_arg + defs.InlFrame.fn_id] = t1
			t1 = 0
			mem64[s_arg + defs.InlFrame.ret_lbl] = t1
			t1 = mem64[stack + frame.mod_sym]
			mem64[s_arg + defs.InlFrame.mod_sym] = t1
			t1 = mem64[stack + frame.orig_mod]
			mem64[s_arg + defs.InlFrame.orig_mod] = t1
			mem64[s_arg + defs.InlFrame.var_cnt] = s_i
			t1 = mem64[stack + frame.is_void]
			mem64[s_arg + defs.InlFrame.is_void] = t1

			a0 = 0
			while a0 <u s_i do
				addr_stack @t0, frame.l_sym
				t1 = mem32[t0 + a0 * 4]
				t0 := s_arg
				t0 += defs.InlFrame.sym
				mem32[t0 + a0 * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = mem8[t0 + a0]
				t0 := s_arg
				t0 += defs.InlFrame.kind
				mem8[t0 + a0] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[t0 + a0 * 8]
				t0 := s_arg
				t0 += defs.InlFrame.val
				mem64[t0 + a0 * 8] = t1
				a0 += 1
			end

			t0 = mem64[state + defs.State.inl_depth]
			t0 += 1
			mem64[state + defs.State.inl_depth] = t0
			r0 := s_cur_d
		end
		ret
	end

// try_calc_spill_inline(call_id: arg0, depth: arg1, state) -> ret0 = 1 if inlined (ret1 = max_depth), else ret0 = 0
// Mirrors bind_inline_args + expr/stmt spill depth exactly across 2-deep inlining.
contract try_calc_spill_inline
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
try_calc_spill_inline:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_arg @ abi.s0, s_prm @ abi.s1, s_cur_d @ abi.s2, s_i @ abi.s3, s_max @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(call_id: u64, mode: u64, fn_id: u64, mod_sym: u64, orig_mod: u64, is_void: u64, tmp_k: u64, tmp_v: u64, mask: u64, scan: u64[10], l_sym: u32[16], l_kind: u8[16], l_val: u64[16]), align 16
			mem64[stack + frame.call_id] = a0
			s_cur_d := a1
			invoke can_inline_leaf
			if r0 == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			mem64[stack + frame.mode] = r0
			mem64[stack + frame.fn_id] = r1
			s_max = 0

			a0 = mem64[stack + frame.call_id]
			invoke parser.node_ptr
			s_arg = mem32[r0 + defs.AstNode.b]
			a0 = mem32[r0 + defs.AstNode.d]
			invoke sema.sym_ptr
			t0 = mem32[r0 + defs.Sym.type_id]
			if t0 == defs.TY_ID_VOID then
				t1 = 1
			else
				t1 = 0
			end
			mem64[stack + frame.is_void] = t1
			s_prm := r0
			t0 = mem64[state + defs.State.inl_depth]
			if t0 ~= 0 then
				invoke cur_inl_frame
				t0 = mem64[r0 + defs.InlFrame.mod_sym]
				if t0 ~= 0 then
					t1 = mem32[s_prm + defs.Sym.slot]
					a1 = mem64[r0 + defs.InlFrame.orig_mod]
					if t1 == a1 then
						mem64[stack + frame.mod_sym] = t0
						mem64[stack + frame.orig_mod] = a1
						goto .mod_done
					end
				end
			end
			t0 = mem32[s_prm + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				t1 = mem32[s_prm + defs.Sym.slot]
				mem64[stack + frame.mod_sym] = t1
				a0 = mem64[stack + frame.fn_id]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.d]
				invoke sema.sym_ptr
				t1 = mem32[r0 + defs.Sym.slot]
				mem64[stack + frame.orig_mod] = t1
			else
				t0 = mem64[state + defs.State.inl_depth]
				if t0 ~= 0 then
					invoke cur_inl_frame
					t1 = mem64[r0 + defs.InlFrame.mod_sym]
					mem64[stack + frame.mod_sym] = t1
					t1 = mem64[r0 + defs.InlFrame.orig_mod]
					mem64[stack + frame.orig_mod] = t1
				else
					t1 = 0
					mem64[stack + frame.mod_sym] = t1
					mem64[stack + frame.orig_mod] = t1
				end
			end
		.mod_done:

			addr_stack @a1, frame.scan
			t0 = 0
			mem64[a1] = t0
			mem64[a1 + 8] = t0
			a0 = mem64[stack + frame.fn_id]
			invoke parser.node_ptr
			s_prm = mem32[r0 + defs.AstNode.a]
			a0 = mem32[r0 + defs.AstNode.c]
			addr_stack @a1, frame.scan
			invoke scan_inl_vars

			s_i = 0
			t0 = 1
			mem64[stack + frame.mask] = t0
			while s_arg ~= 0 do
				a0 := s_prm
				invoke parser.node_ptr
				t1 = mem32[r0 + defs.AstNode.d]
				s_prm = mem32[r0 + defs.AstNode.next]
				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = t1:32

				addr_stack @t0, frame.scan
				t0 = mem64[t0] // mut_mask
				t1 = mem64[stack + frame.mask]
				t0 &= t1
				if t0 ~= 0 then
					goto .spill_arg
				end

				a0 := s_arg
				invoke emit_expr.classify_simple_rhs
				if r0 == 1 then
					t0 = 1
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 2 then
					mem64[stack + frame.tmp_v] = r1
					a0 := r1
					invoke emit_slots.get_slot_reg
					if r0 <u codegen.GP_SLOT_LIMIT then
						t0 = 2
						mem64[stack + frame.tmp_k] = t0
						mem64[stack + frame.tmp_v] = r0
					else
						a0 = mem64[stack + frame.tmp_v]
						invoke emit_slots.slot_is_addr_taken
						if r0 ~= 0 then
							goto .spill_arg
						end
						t0 = 4
						mem64[stack + frame.tmp_k] = t0
					end
				elseif r0 == 3 then
					t0 = 2
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				elseif r0 == 4 then
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = r1
				else
				.spill_arg:
					a0 := s_arg
					a1 := s_cur_d
					invoke emit_expr.calc_spill_expr
					if r0 >u s_max then
						s_max := r0
					end
					t0 = 3
					mem64[stack + frame.tmp_k] = t0
					mem64[stack + frame.tmp_v] = s_cur_d
					s_cur_d += 1
					if s_cur_d >u s_max then
						s_max := s_cur_d
					end
				end

				addr_stack @t0, frame.l_kind
				t1 = mem64[stack + frame.tmp_k]
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[stack + frame.tmp_v]
				mem64[t0 + s_i * 8] = t1

				a0 := s_arg
				invoke parser.node_ptr
				s_arg = mem32[r0 + defs.AstNode.next]
				t0 = mem64[stack + frame.mask]
				t0 <<= 1
				mem64[stack + frame.mask] = t0
				s_i += 1
			end

			// Append callee local variables as kind=3 (frame.e<s_cur_d>)
			addr_stack @a0, frame.scan
			s_prm = mem64[a0 + 8] // n_locs
			s_arg = 0
			while s_arg <u s_prm do
				addr_stack @a0, frame.scan
				a0 += 16
				t1 = mem32[a0 + s_arg * 4]
				addr_stack @t0, frame.l_sym
				mem32[t0 + s_i * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = 3
				mem8[t0 + s_i] = t1
				addr_stack @t0, frame.l_val
				mem64[t0 + s_i * 8] = s_cur_d
				s_cur_d += 1
				if s_cur_d >u s_max then
					s_max := s_cur_d
				end
				s_i += 1
				s_arg += 1
			end

			// Push InlFrame onto stack
			t0 = mem64[state + defs.State.inl_depth]
			t1 := t0
			t1 <<= 8
			s_arg := state
			s_arg += defs.State.inl_frames
			s_arg += t1
			t1 = mem64[stack + frame.fn_id]
			mem64[s_arg + defs.InlFrame.fn_id] = t1
			t1 = 0
			mem64[s_arg + defs.InlFrame.ret_lbl] = t1
			t1 = mem64[stack + frame.mod_sym]
			mem64[s_arg + defs.InlFrame.mod_sym] = t1
			t1 = mem64[stack + frame.orig_mod]
			mem64[s_arg + defs.InlFrame.orig_mod] = t1
			mem64[s_arg + defs.InlFrame.var_cnt] = s_i
			t1 = mem64[stack + frame.is_void]
			mem64[s_arg + defs.InlFrame.is_void] = t1

			a0 = 0
			while a0 <u s_i do
				addr_stack @t0, frame.l_sym
				t1 = mem32[t0 + a0 * 4]
				t0 := s_arg
				t0 += defs.InlFrame.sym
				mem32[t0 + a0 * 4] = t1:32
				addr_stack @t0, frame.l_kind
				t1 = mem8[t0 + a0]
				t0 := s_arg
				t0 += defs.InlFrame.kind
				mem8[t0 + a0] = t1
				addr_stack @t0, frame.l_val
				t1 = mem64[t0 + a0 * 8]
				t0 := s_arg
				t0 += defs.InlFrame.val
				mem64[t0 + a0 * 8] = t1
				a0 += 1
			end

			t0 = mem64[state + defs.State.inl_depth]
			t0 += 1
			mem64[state + defs.State.inl_depth] = t0

			t0 = mem64[stack + frame.mode]
			if t0 == defs.INL_EXPR then
				a0 = mem64[stack + frame.fn_id]
				invoke inl_single_ret_expr
				a0 := r0
				a1 := s_cur_d
				invoke emit_expr.calc_spill_expr
			else
				a0 = mem64[stack + frame.fn_id]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.c]
				a1 := s_cur_d
				invoke emit_expr.calc_spill_stmt
			end
			if r0 >u s_max then
				s_max := r0
			end

			t0 = mem64[state + defs.State.inl_depth]
			t0 -= 1
			mem64[state + defs.State.inl_depth] = t0

			r0 = 1
			r1 := s_max
		.done:
		end
		ret
	end

