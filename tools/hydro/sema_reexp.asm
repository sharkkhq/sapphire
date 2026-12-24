// tools/hydro/sema_reexp.asm — Multi-level module qualifier resolution and re-export semantic validation
// Included once inside tools/hydro/sema.asm (shares `sema` namespace).

contract resolve_mod_chain
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract check_prior_reexp_collision
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract process_import_reexport
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

// resolve_mod_chain(expr_nid: arg0) -> sym_id: ret0
// Resolves arbitrary-depth qualifier chains (NK_IDENT / NK_FIELD) to SYMK_MODULE, SYMK_NAMESPACE,
// SYMK_STRUCT, SYMK_ENUM, or SYMK_TYPE_ALIAS. Returns 0 if expr_nid is not a qualifier chain.
align 4
resolve_mod_chain:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let s_np @ abi.s0, s_base @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = 0
				goto .ret
			end
			invoke parser.node_ptr
			s_np := r0
			t0:32 = mem32[s_np + defs.AstNode.kind]
			if t0 == defs.NK_IDENT then
				a0 = mem64[s_np + defs.AstNode.ptr]
				a1 = mem64[s_np + defs.AstNode.len]
				invoke sema.lookup_sym
				if r0 == 0 then
					goto .ret
				end
				s_base := r0
				a0 := r0
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 == defs.SYMK_MODULE then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_NAMESPACE then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_STRUCT then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_ENUM then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_TYPE_ALIAS then
					r0 := s_base
					goto .ret
				end
				r0 = 0
				goto .ret
			end
			if t0 == defs.NK_FIELD then
				a0:32 = mem32[s_np + defs.AstNode.a]
				invoke resolve_mod_chain
				if r0 == 0 then
					goto .ret
				end
				s_base := r0
				a0 := r0
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 ~= defs.SYMK_MODULE then
					if t0 ~= defs.SYMK_NAMESPACE then
						r0 = 0
						goto .ret
					end
				end
				a0 := s_base
				a1 = mem64[s_np + defs.AstNode.ptr]
				a2 = mem64[s_np + defs.AstNode.len]
				invoke interop.lookup_mod_member
				if r0 == 0 then
					goto .ret
				end
				s_base := r0
				a0 := r0
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 == defs.SYMK_MODULE then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_NAMESPACE then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_STRUCT then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_ENUM then
					r0 := s_base
					goto .ret
				elseif t0 == defs.SYMK_TYPE_ALIAS then
					r0 := s_base
					goto .ret
				end
			end
			r0 = 0
		.ret:
		end
		ret
	end

// check_prior_reexp_collision(cur_imp_nid: arg0, cur_item_nid: arg1, name_ptr: arg2, name_len: arg3) -> prev_line: ret0
align 4
check_prior_reexp_collision:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_stop_imp @ abi.s0, s_stop_it @ abi.s1, s_nptr @ abi.s2, s_nlen @ abi.s3, s_cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(it: u64, np: u64), align 16
			s_stop_imp := a0
			s_stop_it := a1
			s_nptr := a2
			s_nlen := a3

			a0 = mem64[state + defs.State.root_node]
			if a0 == 0 then
				r0 = 0
				goto .ret
			end
			invoke parser.node_ptr
			s_cur:32 = mem32[r0 + defs.AstNode.a]
		.decl_loop:
			if s_cur == 0 then
				r0 = 0
				goto .ret
			end
			a0 := s_cur
			invoke parser.node_ptr
			mem64[stack + frame.np] = r0
			t0:32 = mem32[r0 + defs.AstNode.kind]
			if t0 == defs.NK_IMPORT_DECL then
				t0:32 = mem32[r0 + defs.AstNode.op]
				if t0 == 1 then
					t0:32 = mem32[r0 + defs.AstNode.b]
					mem64[stack + frame.it] = t0
				.it_loop:
					t0 = mem64[stack + frame.it]
					if t0 == 0 then
						goto .next_decl
					end
					if s_cur == s_stop_imp then
						if t0 == s_stop_it then
							r0 = 0
							goto .ret
						end
					end
					a0 := t0
					invoke parser.node_ptr
					t1 := r0
					t0:32 = mem32[t1 + defs.AstNode.next]
					mem64[stack + frame.it] = t0
					t0:32 = mem32[t1 + defs.AstNode.line]
					mem64[stack + frame.np] = t0
					a2 = mem64[t1 + defs.AstNode.ptr]
					a3 = mem64[t1 + defs.AstNode.len]
					a0 := s_nptr
					a1 := s_nlen
					invoke sys.streq_slice
					if r0 ~= 0 then
						r0 = mem64[stack + frame.np]
						if r0 == 0 then
							r0 = 1
						end
						goto .ret
					end
					goto .it_loop
				end
			end
		.next_decl:
			if s_cur == s_stop_imp then
				r0 = 0
				goto .ret
			end
			a0 := s_cur
			invoke parser.node_ptr
			s_cur:32 = mem32[r0 + defs.AstNode.next]
			goto .decl_loop
		.ret:
		end
		ret
	end

// process_import_reexport(imp_nid: arg0, mod_sym: arg1)
// Validates `export from` items (missing/private/collision) and splices generated Sapphire `alias` NK_RAW_ASM
// for both `export from` and `export import` when compiling the root unit (import_depth == 0).
align 4
process_import_reexport:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_imp @ abi.s0, s_mod @ abi.s1, s_np @ abi.s2, s_it @ abi.s3, s_inp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_sym: u64), align 16
			s_imp := a0
			s_mod := a1
			invoke parser.node_ptr
			s_np := r0
			t0:32 = mem32[s_np + defs.AstNode.flags]
			t0 &= defs.NFLG_EXPORT
			if t0 == 0 then
				goto .ret
			end

			t0:32 = mem32[s_np + defs.AstNode.op]
			if t0 == 1 then
				// export from "<path>" { Name1, Name2, ... }
				s_it:32 = mem32[s_np + defs.AstNode.b]
			.ef_loop:
				if s_it == 0 then
					goto .ef_done
				end
				a0 := s_it
				invoke parser.node_ptr
				s_inp := r0
				a0 := s_mod
				a1 = mem64[s_inp + defs.AstNode.ptr]
				a2 = mem64[s_inp + defs.AstNode.len]
				invoke interop.lookup_mod_member
				if r0 == 0 then
					// Distinguish private vs missing symbol
					a0 := s_mod
					a1 = mem64[s_inp + defs.AstNode.ptr]
					a2 = mem64[s_inp + defs.AstNode.len]
					invoke interop_reexp.lookup_priv_sym
					if r0 ~= 0 then
						a3 := r0
						a4 := r1
						a0:32 = mem32[s_inp + defs.AstNode.line]
						a1 = mem64[s_inp + defs.AstNode.ptr]
						a2 = mem64[s_inp + defs.AstNode.len]
						invoke interop_reexp.diag_reexp_private
					else
						a0:32 = mem32[s_inp + defs.AstNode.line]
						a1 = mem64[s_inp + defs.AstNode.ptr]
						a2 = mem64[s_inp + defs.AstNode.len]
						a3 = mem64[s_np + defs.AstNode.ptr]
						a4 = mem64[s_np + defs.AstNode.len]
						invoke interop_reexp.diag_reexp_missing
					end
					goto .ef_next
				end
				mem64[stack + frame.src_sym] = r0

				// Check collision against local top-level declarations / imports
				a0 = mem64[s_inp + defs.AstNode.ptr]
				a1 = mem64[s_inp + defs.AstNode.len]
				a2 = 0
				invoke sema.lookup_sym_in_scope
				if r0 ~= 0 then
					a0 := r0
					invoke sema.sym_ptr
					a0:32 = mem32[r0 + defs.Sym.node_id]
					a3 = 0
					if a0 ~= 0 then
						invoke parser.node_ptr
						a3:32 = mem32[r0 + defs.AstNode.line]
					end
					a0:32 = mem32[s_inp + defs.AstNode.line]
					a1 = mem64[s_inp + defs.AstNode.ptr]
					a2 = mem64[s_inp + defs.AstNode.len]
					invoke interop_reexp.diag_reexp_collision
					goto .ef_next
				end

				// Check collision against earlier `export from` items in this module
				a0 := s_imp
				a1 := s_it
				a2 = mem64[s_inp + defs.AstNode.ptr]
				a3 = mem64[s_inp + defs.AstNode.len]
				invoke check_prior_reexp_collision
				if r0 ~= 0 then
					a3 := r0
					a0:32 = mem32[s_inp + defs.AstNode.line]
					a1 = mem64[s_inp + defs.AstNode.ptr]
					a2 = mem64[s_inp + defs.AstNode.len]
					invoke interop_reexp.diag_reexp_collision
					goto .ef_next
				end

				t0 = mem64[stack + frame.src_sym]
				mem32[s_inp + defs.AstNode.d] = t0:32
			.ef_next:
				s_it:32 = mem32[s_inp + defs.AstNode.next]
				goto .ef_loop

			.ef_done:
				t0 = mem64[state + defs.State.import_depth]
				if t0 == 0 then
					a0 := s_mod
					a1:32 = mem32[s_np + defs.AstNode.b]
					a2:32 = mem32[s_np + defs.AstNode.line]
					a3 = 0
					a4 = 0
					invoke interop_reexp.make_reexp_raw_asm
					if r0 ~= 0 then
						s_it := r0
						a0 := s_it
						invoke parser.node_ptr
						t0:32 = mem32[s_np + defs.AstNode.next]
						mem32[r0 + defs.AstNode.next] = t0:32
						mem32[s_np + defs.AstNode.next] = s_it:32
					end
				end
				goto .ret
			end

			// export import "<path>" as <alias>
			t0 = mem64[state + defs.State.import_depth]
			if t0 == 0 then
				a0 := s_mod
				a1 = 0
				a2:32 = mem32[s_np + defs.AstNode.line]
				a3 = 1
				a4 = 0
				invoke interop_reexp.make_reexp_raw_asm
				if r0 ~= 0 then
					s_it := r0
					a0 := s_it
					invoke parser.node_ptr
					t0:32 = mem32[s_np + defs.AstNode.next]
					mem32[r0 + defs.AstNode.next] = t0:32
					mem32[s_np + defs.AstNode.next] = s_it:32
				end
			end
		.ret:
		end
		ret
	end
