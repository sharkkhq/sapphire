// tools/hydro/interop_reexp.asm — Explicit re-exports, nested module namespaces, and private-name diagnostics
// Included once inside tools/hydro/interop.asm (shares `interop` namespace).

struct PrivSym, layout=c
	mod_sym:  u64
	name_ptr: u64
	name_len: u64
	line:     u64
	src_path: u64
	next:     u64
end
assert PrivSym.SIZE == 48

struct AsmExpMod, layout=c
	name_ptr: u64
	name_len: u64
	next:     u64
end
assert AsmExpMod.SIZE == 24

contract record_priv_sym
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract lookup_priv_sym
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract clone_priv_syms
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract diag_reexp_missing
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract diag_reexp_private
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract diag_reexp_collision
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract build_mod_prefix
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract lookup_mod_member_nested
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract clone_one_sym
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract clone_mod_tree
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract reexp_append_member_aliases
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract make_reexp_raw_asm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract attach_asm_export_modules
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

// ---- String Constants ----
s_reexp_dunder:     byte "__", 0
s_reexp_alias_pfx:  byte "alias ", 0
s_reexp_eq_sp:      byte " = ", 0
s_reexp_dot:        byte ".", 0
s_reexp_nl:         byte "\n", 0
s_reexp_exp_mod:    byte "// hydro: export module ", 0
s_reexp_miss1:      byte "re-exported symbol '", 0
s_reexp_miss2:      byte "' not found in '", 0
s_reexp_priv1:      byte "cannot re-export private symbol '", 0
s_reexp_priv2:      byte "' (declared at ", 0
s_reexp_priv3:      byte ")", 0
s_reexp_col1:       byte "re-export collision for symbol '", 0
s_reexp_col2:       byte "' (previously declared at line ", 0

// ---- Private Symbol Tracking ----

// record_priv_sym(mod_sym: arg0, name_ptr: arg1, name_len: arg2, line: arg3, src_path: arg4)
align 4
record_priv_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_mod @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_line @ abi.s3, s_src @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_mod := a0
			s_ptr := a1
			s_len := a2
			s_line := a3
			s_src := a4
			a0 = PrivSym.SIZE
			invoke sys.alloc
			if r0 ~= 0 then
				mem64[r0 + PrivSym.mod_sym] = s_mod
				mem64[r0 + PrivSym.name_ptr] = s_ptr
				mem64[r0 + PrivSym.name_len] = s_len
				mem64[r0 + PrivSym.line] = s_line
				mem64[r0 + PrivSym.src_path] = s_src
				t0 = mem64[state + defs.State.priv_mods]
				mem64[r0 + PrivSym.next] = t0
				mem64[state + defs.State.priv_mods] = r0
			end
		end
		ret
	end

// lookup_priv_sym(mod_sym: arg0, name_ptr: arg1, name_len: arg2) -> (line: ret0, src_path: ret1) [0 if not found]
align 4
lookup_priv_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_mod @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_cur @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_mod := a0
			s_ptr := a1
			s_len := a2
			s_cur = mem64[state + defs.State.priv_mods]
			while s_cur ~= 0 do
				t0 = mem64[s_cur + PrivSym.mod_sym]
				if t0 == s_mod then
					a0 := s_ptr
					a1 := s_len
					a2 = mem64[s_cur + PrivSym.name_ptr]
					a3 = mem64[s_cur + PrivSym.name_len]
					invoke sys.streq_slice
					if r0 ~= 0 then
						r0 = mem64[s_cur + PrivSym.line]
						if r0 == 0 then
							r0 = 1
						end
						r1 = mem64[s_cur + PrivSym.src_path]
						goto .ret
					end
				end
				s_cur = mem64[s_cur + PrivSym.next]
			end
			r0 = 0
			r1 = 0
		.ret:
		end
		ret
	end

// clone_priv_syms(src_mod: arg0, dst_mod: arg1)
align 4
clone_priv_syms:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0
		let s_src @ abi.s0, s_dst @ abi.s1, s_cur @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_src := a0
			s_dst := a1
			s_cur = mem64[state + defs.State.priv_mods]
			while s_cur ~= 0 do
				t0 = mem64[s_cur + PrivSym.mod_sym]
				if t0 == s_src then
					a0 := s_dst
					a1 = mem64[s_cur + PrivSym.name_ptr]
					a2 = mem64[s_cur + PrivSym.name_len]
					a3 = mem64[s_cur + PrivSym.line]
					a4 = mem64[s_cur + PrivSym.src_path]
					invoke record_priv_sym
				end
				s_cur = mem64[s_cur + PrivSym.next]
			end
		end
		ret
	end

// ---- Re-Export Diagnostics ----

// diag_reexp_missing(line: arg0, name_ptr: arg1, name_len: arg2, mod_path_ptr: arg3, mod_path_len: arg4)
align 4
diag_reexp_missing:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let s_line @ abi.s0, s_nptr @ abi.s1, s_nlen @ abi.s2, s_pptr @ abi.s3, s_plen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, ebuf: u8[768]), align 16
			s_line := a0
			s_nptr := a1
			s_nlen := a2
			s_pptr := a3
			s_plen := a4
			addr_stack @a0, frame.ebuf
			a1 = 0
			a2 = 760
			addr.near @a3, s_reexp_miss1
			invoke interop.buf_app_cstr
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			a3 := s_nptr
			a4 := s_nlen
			invoke interop.buf_app_slice
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			addr.near @a3, s_reexp_miss2
			invoke interop.buf_app_cstr
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			a3 := s_pptr
			a4 := s_plen
			invoke interop.buf_app_slice
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			addr.near @a3, interop_pkg.s_pkg_quote_end
			invoke interop.buf_app_cstr
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			invoke interop_pkg.format_imp_chain
			a0 := s_line
			addr_stack @a1, frame.ebuf
			invoke sys.diag_err
		end
		ret
	end

// diag_reexp_private(line: arg0, name_ptr: arg1, name_len: arg2, decl_line: arg3, decl_path_cstr: arg4)
align 4
diag_reexp_private:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let s_line @ abi.s0, s_nptr @ abi.s1, s_nlen @ abi.s2, s_dline @ abi.s3, s_dpath @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, ebuf: u8[768]), align 16
			s_line := a0
			s_nptr := a1
			s_nlen := a2
			s_dline := a3
			s_dpath := a4
			addr_stack @a0, frame.ebuf
			a1 = 0
			a2 = 760
			addr.near @a3, s_reexp_priv1
			invoke interop.buf_app_cstr
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			a3 := s_nptr
			a4 := s_nlen
			invoke interop.buf_app_slice
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			addr.near @a3, s_reexp_priv2
			invoke interop.buf_app_cstr
			mem64[stack + frame.pos] = r0
			if s_dpath ~= 0 then
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.pos]
				a2 = 760
				a3 := s_dpath
				invoke interop.buf_app_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.pos]
				a2 = 760
				addr.near @a3, interop_pkg.s_pkg_colon
				invoke interop.buf_app_cstr
				mem64[stack + frame.pos] = r0
			end
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			a3 := s_dline
			invoke interop.buf_app_u16
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			addr.near @a3, s_reexp_priv3
			invoke interop.buf_app_cstr
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			invoke interop_pkg.format_imp_chain
			a0 := s_line
			addr_stack @a1, frame.ebuf
			invoke sys.diag_err
		end
		ret
	end

// diag_reexp_collision(line: arg0, name_ptr: arg1, name_len: arg2, prev_line: arg3)
align 4
diag_reexp_collision:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let s_line @ abi.s0, s_nptr @ abi.s1, s_nlen @ abi.s2, s_pline @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pos: u64, ebuf: u8[768]), align 16
			s_line := a0
			s_nptr := a1
			s_nlen := a2
			s_pline := a3
			addr_stack @a0, frame.ebuf
			a1 = 0
			a2 = 760
			addr.near @a3, s_reexp_col1
			invoke interop.buf_app_cstr
			mem64[stack + frame.pos] = r0
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			a3 := s_nptr
			a4 := s_nlen
			invoke interop.buf_app_slice
			mem64[stack + frame.pos] = r0
			if s_pline ~= 0 then
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.pos]
				a2 = 760
				addr.near @a3, s_reexp_col2
				invoke interop.buf_app_cstr
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.pos]
				a2 = 760
				a3 := s_pline
				invoke interop.buf_app_u16
				mem64[stack + frame.pos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.pos]
				a2 = 760
				addr.near @a3, s_reexp_priv3
				invoke interop.buf_app_cstr
				mem64[stack + frame.pos] = r0
			else
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.pos]
				a2 = 760
				addr.near @a3, interop_pkg.s_pkg_quote_end
				invoke interop.buf_app_cstr
				mem64[stack + frame.pos] = r0
			end
			addr_stack @a0, frame.ebuf
			a1 = mem64[stack + frame.pos]
			a2 = 760
			invoke interop_pkg.format_imp_chain
			a0 := s_line
			addr_stack @a1, frame.ebuf
			invoke sys.diag_err
		end
		ret
	end

// ---- Prefix-Aware Nested Module Lookup ----

// build_mod_prefix(mod_sym: arg0, out_buf: arg1, cap: arg2) -> len: ret0
// For root SYMK_MODULE (slot == 0), returns 0.
// For nested SYMK_MODULE (e.g. ui.layout.grid), writes "layout__grid__" into out_buf.
align 4
build_mod_prefix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_cap @ abi.s1, s_cnt @ abi.s2, s_pos @ abi.s3, s_cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chain: u64[32]), align 16
			s_cur := a0
			s_buf := a1
			s_cap := a2
			s_cnt = 0
			while s_cur ~= 0 do
				a0 := s_cur
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 ~= defs.SYMK_MODULE then
					break
				end
				t0:32 = mem32[r0 + defs.Sym.slot]
				if t0 == 0 then
					break
				end
				if s_cnt >=u 32 then
					break
				end
				addr_stack @t1, frame.chain
				a1 := s_cnt
				a1 <<= 3
				mem64[t1 + a1] = r0
				s_cnt += 1
				s_cur := t0
			end
			s_pos = 0
			while s_cnt >u 0 do
				s_cnt -= 1
				addr_stack @t1, frame.chain
				a1 := s_cnt
				a1 <<= 3
				s_cur = mem64[t1 + a1]
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[s_cur + defs.Sym.name_ptr]
				a4 = mem64[s_cur + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_dunder
				invoke interop.buf_app_cstr
				s_pos := r0
			end
			r0 := s_pos
		end
		ret
	end

// lookup_mod_member_nested(mod_sym: arg0, name_ptr: arg1, name_len: arg2) -> sym_id: ret0
align 4
lookup_mod_member_nested:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_ptr @ abi.s0, s_len @ abi.s1, s_cur @ abi.s2, s_sp @ abi.s3, s_flen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mod_id: u64, fbuf: u8[512]), align 16
			mem64[stack + frame.mod_id] = a0
			s_ptr := a1
			s_len := a2

			addr_stack @a1, frame.fbuf
			a2 = 500
			invoke build_mod_prefix
			s_flen := r0
			if s_flen >u 0 then
				addr_stack @a0, frame.fbuf
				a1 := s_flen
				a2 = 500
				a3 := s_ptr
				a4 := s_len
				invoke interop.buf_app_slice
				s_flen := r0
			end

			a0 = mem64[stack + frame.mod_id]
			invoke sema.sym_ptr
			s_cur = mem64[r0 + defs.Sym.val]
		.loop:
			if s_cur == 0 then
				r0 = 0
				goto .ret
			end
			a0 := s_cur
			invoke sema.sym_ptr
			s_sp := r0
			t0:32 = mem32[s_sp + defs.Sym.kind]
			if t0 == defs.SYMK_MODULE then
				a0 := s_ptr
				a1 := s_len
			elseif s_flen >u 0 then
				addr_stack @a0, frame.fbuf
				a1 := s_flen
			else
				a0 := s_ptr
				a1 := s_len
			end
			a2 = mem64[s_sp + defs.Sym.name_ptr]
			a3 = mem64[s_sp + defs.Sym.name_len]
			invoke sys.streq_slice
			if r0 ~= 0 then
				r0 := s_cur
				goto .ret
			end
			s_cur:32 = mem32[s_sp + defs.Sym.next_field]
			goto .loop
		.ret:
		end
		ret
	end

// ---- Recursive Member Cloning (Preserves Canonical TypeDesc IDs & Emits Root-Aliased Names) ----

// clone_one_sym(src_sym_id: arg0, dst_root_mod: arg1, dst_container_mod: arg2, pfx_ptr: arg3, pfx_len: arg4, opts: arg5) -> new_sym_id: ret0
// opts: bit 0 = is_root, bit 1 = is_reexport (marks funcs SFLG_NOINLINE), (opts >> 8) = line
align 4
clone_one_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_sp @ abi.s0, s_root @ abi.s1, s_cont @ abi.s2, s_new @ abi.s3, s_np @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pfx_ptr: u64, pfx_len: u64, opts: u64, nptr: u64, nlen: u64, mcur: u64, cur_sym: u64), align 16
			s_root := a1
			s_cont := a2
			mem64[stack + frame.pfx_ptr] = a3
			mem64[stack + frame.pfx_len] = a4
			mem64[stack + frame.opts] = a5

			invoke sema.sym_ptr
			s_sp := r0
			t0:32 = mem32[s_sp + defs.Sym.kind]
			if t0 == defs.SYMK_MODULE then
				// Nested SYMK_MODULE: keep its own unprefixed name and slot = dst_container_mod
				a0 = defs.SYMK_MODULE
				movi @a1, interop.INTEROP_SCOPE_CLOSED
				a2 = mem64[s_sp + defs.Sym.name_ptr]
				a3 = mem64[s_sp + defs.Sym.name_len]
				a4 = mem64[stack + frame.opts]
				a4 >>= 8
				invoke sema.alloc_sym
				s_new := r0
				if s_new == 0 then
					r0 = 0
					goto .ret
				end
				a0 := s_new
				invoke sema.sym_ptr
				s_np := r0
				mem32[s_np + defs.Sym.slot] = s_cont:32
				t0:32 = mem32[s_sp + defs.Sym.flags]
				mem32[s_np + defs.Sym.flags] = t0:32
				t0 = 0
				mem64[s_np + defs.Sym.val] = t0
				// Prepend s_new onto dst_container_mod.val
				a0 := s_cont
				invoke sema.sym_ptr
				t0 = mem64[r0 + defs.Sym.val]
				mem32[s_np + defs.Sym.next_field] = t0:32
				mem64[r0 + defs.Sym.val] = s_new

				// Recursively clone children of src_sym onto s_new (same pfx_ptr/pfx_len!)
				t0 = mem64[s_sp + defs.Sym.val]
				mem64[stack + frame.mcur] = t0
			.sub_loop:
				t0 = mem64[stack + frame.mcur]
				if t0 == 0 then
					r0 := s_new
					goto .ret
				end
				mem64[stack + frame.cur_sym] = t0
				a0 := t0
				invoke sema.sym_ptr
				t1:32 = mem32[r0 + defs.Sym.next_field]
				mem64[stack + frame.mcur] = t1
				a0 = mem64[stack + frame.cur_sym]
				a1 := s_root
				a2 := s_new
				a3 = mem64[stack + frame.pfx_ptr]
				a4 = mem64[stack + frame.pfx_len]
				a5 = mem64[stack + frame.opts]
				invoke clone_one_sym
				goto .sub_loop
			end

			// Leaf member: build name = <pfx> + <src_name>
			t0 = mem64[stack + frame.pfx_len]
			if t0 >u 0 then
				t1 = mem64[s_sp + defs.Sym.name_len]
				a0 := t0
				a0 += t1
				mem64[stack + frame.nlen] = a0
				a0 += 1
				invoke sys.alloc
				if r0 == 0 then
					r0 = 0
					goto .ret
				end
				mem64[stack + frame.nptr] = r0
				a0 := r0
				a1 = mem64[stack + frame.pfx_ptr]
				a2 = mem64[stack + frame.pfx_len]
				invoke interop.copy_bytes
				a0 := r0
				a1 = mem64[s_sp + defs.Sym.name_ptr]
				a2 = mem64[s_sp + defs.Sym.name_len]
				invoke interop.copy_bytes
				t0 = 0
				mem8[r0] = t0
			else
				t0 = mem64[s_sp + defs.Sym.name_ptr]
				mem64[stack + frame.nptr] = t0
				t0 = mem64[s_sp + defs.Sym.name_len]
				mem64[stack + frame.nlen] = t0
			end

			a0:32 = mem32[s_sp + defs.Sym.kind]
			movi @a1, interop.INTEROP_SCOPE_CLOSED
			a2 = mem64[stack + frame.nptr]
			a3 = mem64[stack + frame.nlen]
			a4 = mem64[stack + frame.opts]
			a4 >>= 8
			invoke sema.alloc_sym
			s_new := r0
			if s_new == 0 then
				r0 = 0
				goto .ret
			end
			a0 := s_new
			invoke sema.sym_ptr
			s_np := r0
			t0:32 = mem32[s_sp + defs.Sym.type_id]
			mem32[s_np + defs.Sym.type_id] = t0:32
			t0:32 = mem32[s_sp + defs.Sym.ret2_type_id]
			mem32[s_np + defs.Sym.ret2_type_id] = t0:32
			t0:32 = mem32[s_sp + defs.Sym.flags]
			t1 = mem64[stack + frame.opts]
			t1 &= 2
			if t1 ~= 0 then
				a0:32 = mem32[s_sp + defs.Sym.kind]
				if a0 == defs.SYMK_IMPORT_FUNC then
					movi @a1, defs.SFLG_NOINLINE
					t0 |= a1
				end
			end
			mem32[s_np + defs.Sym.flags] = t0:32
			// Leaf slot ALWAYS points to dst_root_mod so emit_expr.sym_name prints <root>.<pfx><name>
			mem32[s_np + defs.Sym.slot] = s_root:32
			t0:32 = mem32[s_sp + defs.Sym.node_id]
			mem32[s_np + defs.Sym.node_id] = t0:32
			t0 = mem64[s_sp + defs.Sym.val]
			mem64[s_np + defs.Sym.val] = t0
			t0 = mem64[s_sp + defs.Sym.aux]
			mem64[s_np + defs.Sym.aux] = t0

			// Prepend s_new onto dst_container_mod.val
			a0 := s_cont
			invoke sema.sym_ptr
			t0 = mem64[r0 + defs.Sym.val]
			mem32[s_np + defs.Sym.next_field] = t0:32
			mem64[r0 + defs.Sym.val] = s_new

			// If is_root, bind canonical TypeDesc.sym_id & attached methods if not already owned by a root module
			t0 = mem64[stack + frame.opts]
			t0 &= 1
			if t0 ~= 0 then
				t0:32 = mem32[s_sp + defs.Sym.kind]
				if t0 == defs.SYMK_STRUCT then
					goto .rebind_ty
				elseif t0 == defs.SYMK_ENUM then
				.rebind_ty:
					a0:32 = mem32[s_sp + defs.Sym.type_id]
					if a0 ~= 0 then
						invoke sema.type_ptr
						mem64[stack + frame.mcur] = r0
						a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
						if a0 ~= 0 then
							invoke sema.sym_ptr
							a0:32 = mem32[r0 + defs.Sym.slot]
							if a0 ~= 0 then
								invoke sema.sym_ptr
								t0:32 = mem32[r0 + defs.Sym.flags]
								movi @t1, defs.SFLG_ROOT_MOD
								t0 &= t1
								if t0 ~= 0 then
									goto .rebind_done
								end
							end
						end
						r0 = mem64[stack + frame.mcur]
						mem32[r0 + defs.TypeDesc.sym_id] = s_new:32
					end
					t0 = mem64[s_sp + defs.Sym.val]
					mem64[stack + frame.mcur] = t0
				.rb_mloop:
					t0 = mem64[stack + frame.mcur]
					if t0 ~= 0 then
						a0 := t0
						invoke sema.sym_ptr
						mem32[r0 + defs.Sym.slot] = s_new:32
						t0:32 = mem32[r0 + defs.Sym.next_field]
						mem64[stack + frame.mcur] = t0
						goto .rb_mloop
					end
				.rebind_done:
				end
			end
			r0 := s_new
		.ret:
		end
		ret
	end

// clone_mod_tree(src_mod: arg0, dst_root_mod: arg1, dst_container_mod: arg2, pfx_ptr: arg3, pfx_len: arg4, opts: arg5)
align 4
clone_mod_tree:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_cur @ abi.s0, s_root @ abi.s1, s_cont @ abi.s2, s_pptr @ abi.s3, s_plen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(opts: u64), align 16
			s_root := a1
			s_cont := a2
			s_pptr := a3
			s_plen := a4
			mem64[stack + frame.opts] = a5
			invoke sema.sym_ptr
			s_cur = mem64[r0 + defs.Sym.val]
			while s_cur ~= 0 do
				a0 := s_cur
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.next_field]
				a0 := s_cur
				s_cur := t0
				a1 := s_root
				a2 := s_cont
				a3 := s_pptr
				a4 := s_plen
				a5 = mem64[stack + frame.opts]
				invoke clone_one_sym
			end
		end
		ret
	end

// ---- Sapphire `alias` Raw ASM Generation for Re-Exports ----

// reexp_append_member_aliases(buf: arg0, pos: arg1, cap: arg2, sym_id: arg3, pub_pfx_ptr: arg4, imp_alias_sym: arg5) -> new_pos: ret0
// pub_pfx_ptr is a NUL-terminated C string ("" for unprefixed `export from`, "<alias>__" for `export import`).
align 4
reexp_append_member_aliases:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_pos @ abi.s1, s_cap @ abi.s2, s_sp @ abi.s3, s_imp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pfx: u64, imp_sym: u64, mcur: u64, msp: u64, cur_sym: u64), align 16
			s_buf := a0
			s_pos := a1
			s_cap := a2
			mem64[stack + frame.pfx] = a4
			mem64[stack + frame.imp_sym] = a5

			a0 := a5
			invoke sema.sym_ptr
			s_imp := r0

			a0 := a3
			invoke sema.sym_ptr
			s_sp := r0
			t0:32 = mem32[s_sp + defs.Sym.kind]

			if t0 == defs.SYMK_MODULE then
				// Emit `// hydro: export module <pfx><mod.name>\n`
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_exp_mod
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[stack + frame.pfx]
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[s_sp + defs.Sym.name_ptr]
				a4 = mem64[s_sp + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_nl
				invoke interop.buf_app_cstr
				s_pos := r0

				t0 = mem64[s_sp + defs.Sym.val]
				mem64[stack + frame.mcur] = t0
			.mod_loop:
				t0 = mem64[stack + frame.mcur]
				if t0 == 0 then
					r0 := s_pos
					goto .ret
				end
				mem64[stack + frame.cur_sym] = t0
				a0 := t0
				invoke sema.sym_ptr
				t1:32 = mem32[r0 + defs.Sym.next_field]
				mem64[stack + frame.mcur] = t1
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[stack + frame.cur_sym]
				a4 = mem64[stack + frame.pfx]
				a5 = mem64[stack + frame.imp_sym]
				invoke reexp_append_member_aliases
				s_pos := r0
				goto .mod_loop
			end

			// Skip SYMK_TYPE_ALIAS (Hydro-only transparent alias, no Sapphire label)
			if t0 == defs.SYMK_TYPE_ALIAS then
				r0 := s_pos
				goto .ret
			end

			// Emit `alias <pfx><sym.name> = <imp_alias>.<sym.name>\n`
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			addr.near @a3, s_reexp_alias_pfx
			invoke interop.buf_app_cstr
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			a3 = mem64[stack + frame.pfx]
			invoke interop.buf_app_cstr
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			a3 = mem64[s_sp + defs.Sym.name_ptr]
			a4 = mem64[s_sp + defs.Sym.name_len]
			invoke interop.buf_app_slice
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			addr.near @a3, s_reexp_eq_sp
			invoke interop.buf_app_cstr
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			a3 = mem64[s_imp + defs.Sym.name_ptr]
			a4 = mem64[s_imp + defs.Sym.name_len]
			invoke interop.buf_app_slice
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			addr.near @a3, s_reexp_dot
			invoke interop.buf_app_cstr
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			a3 = mem64[s_sp + defs.Sym.name_ptr]
			a4 = mem64[s_sp + defs.Sym.name_len]
			invoke interop.buf_app_slice
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			addr.near @a3, s_reexp_nl
			invoke interop.buf_app_cstr
			s_pos := r0

			// If struct or enum, also alias every exported method attached on sym.val
			t0:32 = mem32[s_sp + defs.Sym.kind]
			if t0 == defs.SYMK_STRUCT then
				goto .do_methods
			elseif t0 == defs.SYMK_ENUM then
			.do_methods:
				t0 = mem64[s_sp + defs.Sym.val]
				mem64[stack + frame.mcur] = t0
			.meth_loop:
				t0 = mem64[stack + frame.mcur]
				if t0 == 0 then
					goto .done
				end
				a0 := t0
				invoke sema.sym_ptr
				mem64[stack + frame.msp] = r0
				t1:32 = mem32[r0 + defs.Sym.next_field]
				mem64[stack + frame.mcur] = t1
				t1:32 = mem32[r0 + defs.Sym.kind]
				if t1 ~= defs.SYMK_METHOD then
					goto .meth_loop
				end

				// alias <pfx><Type>__<method> = <imp_alias>.<Type>__<method>\n
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_alias_pfx
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[stack + frame.pfx]
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[s_sp + defs.Sym.name_ptr]
				a4 = mem64[s_sp + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_dunder
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				t0 = mem64[stack + frame.msp]
				a3 = mem64[t0 + defs.Sym.name_ptr]
				a4 = mem64[t0 + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_eq_sp
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[s_imp + defs.Sym.name_ptr]
				a4 = mem64[s_imp + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_dot
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[s_sp + defs.Sym.name_ptr]
				a4 = mem64[s_sp + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_dunder
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				t0 = mem64[stack + frame.msp]
				a3 = mem64[t0 + defs.Sym.name_ptr]
				a4 = mem64[t0 + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_nl
				invoke interop.buf_app_cstr
				s_pos := r0
				goto .meth_loop
			end

		.done:
			r0 := s_pos
		.ret:
		end
		ret
	end

// make_reexp_raw_asm(mod_sym: arg0, item_list_or_0: arg1, line: arg2, is_export_import: arg3, unused: arg4) -> raw_nid: ret0
align 4
make_reexp_raw_asm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_items @ abi.s1, s_buf @ abi.s2, s_pos @ abi.s3, s_cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, is_exp_imp: u64, mcur: u64, cur_sym: u64, pfx_buf: u8[256]), align 16
			s_mod := a0
			s_items := a1
			mem64[stack + frame.line] = a2
			mem64[stack + frame.is_exp_imp] = a3

			// Allocate 64 KiB scratch buffer from arena for emitted alias declarations
			movi @s_cap, 65536
			a0 := s_cap
			invoke sys.alloc
			s_buf := r0
			if s_buf == 0 then
				r0 = 0
				goto .ret
			end
			s_pos = 0
			s_cap -= 16

			t0 = mem64[stack + frame.is_exp_imp]
			if t0 ~= 0 then
				// export import "..." as <alias>:
				// 1. Emit `// hydro: export module <alias>\n`
				// 2. Build pfx = "<alias>__"
				// 3. Emit alias for every member of s_mod
				a0 := s_mod
				invoke sema.sym_ptr
				mem64[stack + frame.mcur] = r0

				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_exp_mod
				invoke interop.buf_app_cstr
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				t0 = mem64[stack + frame.mcur]
				a3 = mem64[t0 + defs.Sym.name_ptr]
				a4 = mem64[t0 + defs.Sym.name_len]
				invoke interop.buf_app_slice
				s_pos := r0
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr.near @a3, s_reexp_nl
				invoke interop.buf_app_cstr
				s_pos := r0

				addr_stack @a0, frame.pfx_buf
				a1 = 0
				a2 = 240
				t0 = mem64[stack + frame.mcur]
				a3 = mem64[t0 + defs.Sym.name_ptr]
				a4 = mem64[t0 + defs.Sym.name_len]
				invoke interop.buf_app_slice
				a1 := r0
				addr_stack @a0, frame.pfx_buf
				a2 = 240
				addr.near @a3, s_reexp_dunder
				invoke interop.buf_app_cstr

				t0 = mem64[stack + frame.mcur]
				t0 = mem64[t0 + defs.Sym.val]
				mem64[stack + frame.mcur] = t0
			.ei_loop:
				t0 = mem64[stack + frame.mcur]
				if t0 == 0 then
					goto .mk_node
				end
				mem64[stack + frame.cur_sym] = t0
				a0 := t0
				invoke sema.sym_ptr
				t1:32 = mem32[r0 + defs.Sym.next_field]
				mem64[stack + frame.mcur] = t1
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[stack + frame.cur_sym]
				addr_stack @a4, frame.pfx_buf
				a5 := s_mod
				invoke reexp_append_member_aliases
				s_pos := r0
				goto .ei_loop
			end

			// export from "..." { Name1, Name2, ... }
			addr_stack @a0, frame.pfx_buf
			t0 = 0
			mem8[a0] = t0
		.ef_loop:
			if s_items == 0 then
				goto .mk_node
			end
			a0 := s_items
			invoke parser.node_ptr
			t0:32 = mem32[r0 + defs.AstNode.next]
			s_items := t0
			a3:32 = mem32[r0 + defs.AstNode.d]
			if a3 ~= 0 then
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				addr_stack @a4, frame.pfx_buf
				a5 := s_mod
				invoke reexp_append_member_aliases
				s_pos := r0
			end
			goto .ef_loop

		.mk_node:
			if s_pos == 0 then
				r0 = 0
				goto .ret
			end
			// Strip trailing '\n' because emit_post appends a newline after NK_RAW_ASM
			t0 := s_pos
			t0 -= 1
			t1 = mem8[s_buf + t0]
			if t1 == 10 then
				s_pos := t0
			end
			a0 = defs.NK_RAW_ASM
			a1 = mem64[stack + frame.line]
			invoke parser.alloc_node
			if r0 ~= 0 then
				mem64[stack + frame.mcur] = r0
				a0 := r0
				invoke parser.node_ptr
				mem64[r0 + defs.AstNode.ptr] = s_buf
				mem64[r0 + defs.AstNode.len] = s_pos
				r0 = mem64[stack + frame.mcur]
			end
		.ret:
		end
		ret
	end

// ---- Reconstruct Nested SYMK_MODULEs from `// hydro: export module <path>` in Compiled .asm ----

// attach_asm_export_modules(mod_sym: arg0, exp_mod_head: arg1)
align 4
attach_asm_export_modules:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_cur @ abi.s1, s_cont @ abi.s2, s_pptr @ abi.s3, s_plen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seg_start: u64, seg_len: u64, scan: u64, mcur: u64, cur_sym: u64, pbuf: u8[512]), align 16
			s_mod := a0
			s_cur := a1
		.em_loop:
			if s_cur == 0 then
				goto .ret
			end
			s_pptr = mem64[s_cur + AsmExpMod.name_ptr]
			s_plen = mem64[s_cur + AsmExpMod.name_len]

			// Walk segments split by "__" creating/finding nested SYMK_MODULEs under s_mod
			s_cont := s_mod
			t0 = 0
			mem64[stack + frame.scan] = t0
		.seg_loop:
			t0 = mem64[stack + frame.scan]
			if t0 >=u s_plen then
				goto .seg_done
			end
			mem64[stack + frame.seg_start] = t0
			while t0 <u s_plen do
				a0 = mem8[s_pptr + t0]
				if a0 == '_' then
					t1 := t0
					t1 += 1
					if t1 <u s_plen then
						a0 = mem8[s_pptr + t1]
						if a0 == '_' then
							break
						end
					end
				end
				t0 += 1
			end
			t1 = mem64[stack + frame.seg_start]
			a0 := t0
			a0 -= t1
			mem64[stack + frame.seg_len] = a0
			if t0 <u s_plen then
				t0 += 2
			end
			mem64[stack + frame.scan] = t0

			// Find or create SYMK_MODULE for this segment in s_cont
			a0 := s_cont
			a1 := s_pptr
			a1 += t1
			a2 = mem64[stack + frame.seg_len]
			invoke lookup_mod_member_nested
			if r0 ~= 0 then
				mem64[stack + frame.cur_sym] = r0
				a0 := r0
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 == defs.SYMK_MODULE then
					s_cont = mem64[stack + frame.cur_sym]
					goto .seg_loop
				end
			end
			// Create new nested SYMK_MODULE
			a0 = defs.SYMK_MODULE
			movi @a1, interop.INTEROP_SCOPE_CLOSED
			t1 = mem64[stack + frame.seg_start]
			a2 := s_pptr
			a2 += t1
			a3 = mem64[stack + frame.seg_len]
			a4 = 1
			invoke sema.alloc_sym
			if r0 == 0 then
				goto .next_em
			end
			mem64[stack + frame.mcur] = r0
			a0 := r0
			invoke sema.sym_ptr
			mem32[r0 + defs.Sym.slot] = s_cont:32
			t0 = 0
			mem64[r0 + defs.Sym.val] = t0
			// Prepend onto s_cont.val
			a0 := s_cont
			invoke sema.sym_ptr
			t0 = mem64[r0 + defs.Sym.val]
			mem64[stack + frame.cur_sym] = t0
			t1 = mem64[stack + frame.mcur]
			a0 := t1
			invoke sema.sym_ptr
			t0 = mem64[stack + frame.cur_sym]
			mem32[r0 + defs.Sym.next_field] = t0:32
			a0 := s_cont
			invoke sema.sym_ptr
			t1 = mem64[stack + frame.mcur]
			mem64[r0 + defs.Sym.val] = t1
			s_cont := t1
			goto .seg_loop

		.seg_done:
			// Populate s_cont with cloned members from s_mod matching "<s_pptr>__"
			addr_stack @a0, frame.pbuf
			a1 = 0
			a2 = 500
			a3 := s_pptr
			a4 := s_plen
			invoke interop.buf_app_slice
			a1 := r0
			addr_stack @a0, frame.pbuf
			a2 = 500
			addr.near @a3, s_reexp_dunder
			invoke interop.buf_app_cstr
			mem64[stack + frame.seg_len] = r0

			a0 := s_mod
			invoke sema.sym_ptr
			t0 = mem64[r0 + defs.Sym.val]
			mem64[stack + frame.mcur] = t0
		.pop_loop:
			t0 = mem64[stack + frame.mcur]
			if t0 == 0 then
				goto .next_em
			end
			mem64[stack + frame.cur_sym] = t0
			a0 := t0
			invoke sema.sym_ptr
			t1:32 = mem32[r0 + defs.Sym.next_field]
			mem64[stack + frame.mcur] = t1
			t1:32 = mem32[r0 + defs.Sym.kind]
			if t1 == defs.SYMK_MODULE then
				goto .pop_loop
			end
			// Check if member name starts with "<s_pptr>__"
			a1 = mem64[r0 + defs.Sym.name_len]
			a2 = mem64[stack + frame.seg_len]
			if a1 <=u a2 then
				goto .pop_loop
			end
			a0 = mem64[r0 + defs.Sym.name_ptr]
			a1 := a2
			addr_stack @a2, frame.pbuf
			a3 = mem64[stack + frame.seg_len]
			invoke sys.streq_slice
			if r0 == 0 then
				goto .pop_loop
			end
			// Clone this leaf member into s_cont (with slot = s_mod, same full name!)
			a0 = mem64[stack + frame.cur_sym]
			a1 := s_mod
			a2 := s_cont
			a3 = 0
			a4 = 0
			a5 = 1
			invoke clone_one_sym
			goto .pop_loop

		.next_em:
			s_cur = mem64[s_cur + AsmExpMod.next]
			goto .em_loop
		.ret:
		end
		ret
	end

contract scan_asm_export_modules
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

// scan_asm_export_modules(buf: arg0, len: arg1, mod_sym: arg2)
align 4
scan_asm_export_modules:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_p @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_head @ abi.s3, s_eol @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nptr: u64, nlen: u64), align 16
			s_p := a0
			s_end := a0
			s_end += a1
			s_mod := a2
			s_head = 0
		.loop:
			if s_p >=u s_end then
				goto .done
			end
			s_eol := s_p
			while s_eol <u s_end do
				t0 = mem8[s_eol]
				if t0 == 10 then
					break
				end
				s_eol += 1
			end
			// Check if line starts with "// hydro: export module " (24 bytes)
			t0 := s_eol
			t0 -= s_p
			if t0 >u 24 then
				a0 := s_p
				a1 = 24
				addr.near @a2, s_reexp_exp_mod
				invoke sys.streq_cstr
				if r0 ~= 0 then
					a0 := s_p
					a0 += 24
					t1 := s_eol
					while t1 >u a0 do
						t0 := t1
						t0 -= 1
						a1 = mem8[t0]
						if a1 ~= ' ' then
							if a1 ~= 9 then
								if a1 ~= 13 then
									break
								end
							end
						end
						t1 -= 1
					end
					t1 -= a0
					if t1 >u 0 then
						mem64[stack + frame.nptr] = a0
						mem64[stack + frame.nlen] = t1
						a0 = AsmExpMod.SIZE
						invoke sys.alloc
						if r0 ~= 0 then
							t0 = mem64[stack + frame.nptr]
							mem64[r0 + AsmExpMod.name_ptr] = t0
							t0 = mem64[stack + frame.nlen]
							mem64[r0 + AsmExpMod.name_len] = t0
							mem64[r0 + AsmExpMod.next] = s_head
							s_head := r0
						end
					end
				end
			end
			s_p := s_eol
			if s_p <u s_end then
				s_p += 1
			end
			goto .loop
		.done:
			if s_head ~= 0 then
				a0 := s_mod
				a1 := s_head
				invoke attach_asm_export_modules
			end
		end
		ret
	end
