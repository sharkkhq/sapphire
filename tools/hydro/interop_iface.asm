// tools/hydro/interop_iface.asm — Per-compilation reuse of imported module interfaces.
//
// An embedded host (Sapphire direct lowering) compiles many root modules in one
// compilation, each in a fresh workspace that used to re-read, lex, parse and
// check every transitive import. The host owns one cache State per compilation.
// Before a workspace parses its root, its top-level imports are loaded into the
// cache exactly as a root would load them, and the cache tables become the
// prefix of the workspace tables, so every Sym/Type/Node ID stays valid.
//
// Adopted modules are IFACE_PENDING. When the workspace's own import order first
// reaches one, iface_reach replays what a first load would have bound: the
// importing alias takes over the canonical member list, private symbol records
// and owner slots, and the module's recorded sub-imports are reached in load
// order. Later hits clone from that alias as before. Any diagnostic while
// loading into the cache disables it, so the workspace reports it itself.
//
// A replay cannot reproduce a load the cache skipped silently, so reuse is also
// disabled after an .asm import cycle, and whenever an edge path is deep enough
// that a workspace reaching a warmed module late could trip MAX_IMPORT_DEPTH.
// A module's height is one more than the tallest of its child edges.

contract iface_begin
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract iface_end
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract iface_edge
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract iface_reach
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

if_abi sysv_x64
	contract iface_fill
		inputs    abi.arg0, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
	contract iface_prepare
		inputs    state
		clobbers  abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract iface_fill
		inputs    abi.arg0, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
	contract iface_prepare
		inputs    state
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
end

contract _iface_copy
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _iface_meta_at
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_add_edge
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_height
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_owner_kind
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _iface_root_rebind
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_own
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_fill_one
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_copy_pages
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_dup
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract _iface_adopt
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

s_iface_from: byte "from", 0
align 4

// _iface_copy(dst: arg0, src: arg1, bytes: arg2) — bytes is a multiple of 8.
align 4
_iface_copy:
	do
		let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		while len >=u 32 do
			t0 = mem64[src]
			t1 = mem64[src + 8]
			mem64[dst] = t0
			mem64[dst + 8] = t1
			t0 = mem64[src + 16]
			t1 = mem64[src + 24]
			mem64[dst + 16] = t0
			mem64[dst + 24] = t1
			dst += 32
			src += 32
			len -= 32
		end
		while len ~= 0 do
			t0 = mem64[src]
			mem64[dst] = t0
			dst += 8
			src += 8
			len -= 8
		end
		ret
	end

// _iface_meta_at(cidx: arg0, 1-based) -> IfaceMeta*: ret0 (0 on allocation failure)
align 4
_iface_meta_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let s_idx @ abi.s0, s_cap @ abi.s1, s_new @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_idx := a0
			s_cap = mem64[state + defs.State.iface_meta_cap]
			if s_idx >u s_cap then
				if s_cap == 0 then
					s_cap = 64
				end
				while s_cap <u s_idx do
					s_cap <<= 1
				end
				a0 := s_cap
				a0 <<= 5
				invoke hsys.alloc
				if r0 == 0 then
					goto .ret
				end
				s_new := r0
				a0 := s_new
				a1 = mem64[state + defs.State.iface_meta]
				a2 = mem64[state + defs.State.iface_meta_cap]
				a2 <<= 5
				invoke _iface_copy
				mem64[state + defs.State.iface_meta] = s_new
				mem64[state + defs.State.iface_meta_cap] = s_cap
			end
			r0 = mem64[state + defs.State.iface_meta]
			t0 := s_idx
			t0 -= 1
			t0 <<= 5
			r0 += t0
		.ret:
		end
		ret
	end

// _iface_add_edge(importer: arg0 (1-based, 0 = top level), child: arg1 (0-based), alias: arg2, child height: arg3)
align 4
_iface_add_edge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let s_imp @ abi.s0, s_child @ abi.s1, s_alias @ abi.s2, s_edge @ abi.s3, s_height @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				goto .ret
			end
			s_imp := a0
			s_child := a1
			s_alias := a2
			s_height := a3
			a0 = defs.IfaceEdge.SIZE
			invoke hsys.alloc
			if r0 == 0 then
				goto .off
			end
			s_edge := r0
			t0 = 0
			mem64[s_edge + defs.IfaceEdge.next] = t0
			mem64[s_edge + defs.IfaceEdge.alias] = s_alias
			mem64[s_edge + defs.IfaceEdge.child] = s_child
			mem64[s_edge + defs.IfaceEdge.height] = s_height
			a0 := s_imp
			invoke _iface_meta_at
			if r0 == 0 then
				goto .off
			end
			t0 = mem64[r0 + defs.IfaceMeta.tail]
			if t0 == 0 then
				mem64[r0 + defs.IfaceMeta.edges] = s_edge
			else
				mem64[t0 + defs.IfaceEdge.next] = s_edge
			end
			mem64[r0 + defs.IfaceMeta.tail] = s_edge
			goto .ret
		// A lost edge would make a later replay skip a load.
		.off:
			t0 = 1
			mem64[state + defs.State.iface_disabled] = t0
		.ret:
		end
		ret
	end

// _iface_height(cidx: arg0, 1-based) -> longest replay path from this module, in modules: ret0
align 4
_iface_height:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			invoke _iface_meta_at
			if r0 == 0 then
				r0 = defs.MAX_IMPORT_DEPTH
				goto .ret
			end
			t0 = mem64[r0 + defs.IfaceMeta.edges]
			r0 = 0
			while t0 ~= 0 do
				t1 = mem64[t0 + defs.IfaceEdge.height]
				if t1 >u r0 then
					r0 := t1
				end
				t0 = mem64[t0 + defs.IfaceEdge.next]
			end
			r0 += 1
		.ret:
		end
		ret
	end

// iface_begin(cidx: arg0) -> previous iface_cur_idx: ret0
// Called when a module load registers its 1-based cache entry.
align 4
iface_begin:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let s_idx @ abi.s0, s_prev @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_idx := a0
			s_prev = mem64[state + defs.State.iface_cur_idx]
			mem64[state + defs.State.iface_cur_idx] = s_idx
			t0 = mem64[state + defs.State.iface_building]
			if t0 ~= 0 then
				a0 := s_idx
				invoke _iface_meta_at
				if r0 ~= 0 then
					t0 = mem64[state + defs.State.sym_cnt]
					mem64[r0 + defs.IfaceMeta.sym_lo] = t0
				end
			end
			r0 := s_prev
		end
		ret
	end

// iface_end(cidx: arg0, prev: arg1, alias: arg2) — closes the load opened by iface_begin.
align 4
iface_end:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let s_idx @ abi.s0, s_prev @ abi.s1, s_alias @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_idx := a0
			s_prev := a1
			s_alias := a2
			mem64[state + defs.State.iface_cur_idx] = s_prev
			t0 = mem64[state + defs.State.iface_building]
			if t0 ~= 0 then
				a0 := s_idx
				invoke _iface_meta_at
				if r0 ~= 0 then
					t0 = mem64[state + defs.State.sym_cnt]
					mem64[r0 + defs.IfaceMeta.sym_hi] = t0
				end
				a0 := s_idx
				invoke _iface_height
				if r0 >=u defs.MAX_IMPORT_DEPTH then
					t0 = 1
					mem64[state + defs.State.iface_disabled] = t0
				end
				a3 := r0
				a0 := s_prev
				a1 := s_idx
				a1 -= 1
				a2 := s_alias
				invoke _iface_add_edge
			end
		end
		ret
	end

// iface_edge(entry: arg0, alias: arg1) — records a cache hit by the module being loaded.
align 4
iface_edge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let s_child @ abi.s0, s_alias @ abi.s1
		t0 = mem64[state + defs.State.iface_building]
		if t0 == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_alias := a1
			t0 = mem64[state + defs.State.mod_cache]
			s_child := a0
			s_child -= t0
			s_child >>= 6
			a0 := s_child
			a0 += 1
			invoke _iface_height
			a3 := r0
			a0 = mem64[state + defs.State.iface_cur_idx]
			a1 := s_child
			a2 := s_alias
			invoke _iface_add_edge
		end
		ret
	end

// _iface_owner_kind(kind: arg0) -> 1 when Sym.slot names the owning module: ret0
align 4
_iface_owner_kind:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 := a0
		r0 = 1
		if t0 == defs.SYMK_CONST then
			ret
		elseif t0 == defs.SYMK_STRUCT then
			ret
		elseif t0 == defs.SYMK_FUNC then
			ret
		elseif t0 == defs.SYMK_MODULE then
			ret
		elseif t0 == defs.SYMK_IMPORT_FUNC then
			ret
		elseif t0 == defs.SYMK_ENUM then
			ret
		elseif t0 == defs.SYMK_SHADER then
			ret
		elseif t0 == defs.SYMK_TYPE_ALIAS then
			ret
		end
		r0 = 0
		ret
	end

// _iface_root_rebind(alias: arg0) — the owner rebinding a root-level .asm load
// performs while resolving alias members (resolve_one_alias). Members are
// prepended as they resolve, so they are visited oldest first.
align 4
_iface_root_rebind:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_alias @ abi.s0, s_cnt @ abi.s1, s_buf @ abi.s2, s_mem @ abi.s3, s_cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_alias := a0
			invoke sema.sym_ptr
			s_mem = mem64[r0 + defs.Sym.val]
			s_cnt = 0
			while s_mem ~= 0 do
				s_cnt += 1
				a0 := s_mem
				invoke sema.sym_ptr
				s_mem:32 = mem32[r0 + defs.Sym.next_field]
			end
			if s_cnt == 0 then
				goto .ret
			end
			a0 := s_cnt
			a0 <<= 3
			invoke hsys.alloc
			if r0 == 0 then
				goto .ret
			end
			s_buf := r0
			a0 := s_alias
			invoke sema.sym_ptr
			s_mem = mem64[r0 + defs.Sym.val]
			s_cur = 0
			while s_mem ~= 0 do
				t0 := s_cur
				t0 <<= 3
				mem64[s_buf + t0] = s_mem
				s_cur += 1
				a0 := s_mem
				invoke sema.sym_ptr
				s_mem:32 = mem32[r0 + defs.Sym.next_field]
			end
			while s_cnt ~= 0 do
				s_cnt -= 1
				t0 := s_cnt
				t0 <<= 3
				s_mem = mem64[s_buf + t0]
				a0 := s_mem
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 ~= defs.SYMK_STRUCT then
					if t0 ~= defs.SYMK_ENUM then
						continue
					end
				end
				a0:32 = mem32[r0 + defs.Sym.type_id]
				if a0 == 0 then
					continue
				end
				invoke sema.type_ptr
				s_cur := r0
				a0:32 = mem32[s_cur + defs.TypeDesc.sym_id]
				if a0 ~= 0 then
					invoke sema.sym_ptr
					a0:32 = mem32[r0 + defs.Sym.slot]
					if a0 ~= 0 then
						invoke sema.sym_ptr
						t0:32 = mem32[r0 + defs.Sym.flags]
						movi @t1, defs.SFLG_ROOT_MOD
						t0 &= t1
						if t0 ~= 0 then
							continue
						end
					end
				end
				mem32[s_cur + defs.TypeDesc.sym_id] = s_mem:32
				a0 := s_mem
				invoke sema.sym_ptr
				s_cur = mem64[r0 + defs.Sym.val]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke sema.sym_ptr
					mem32[r0 + defs.Sym.slot] = s_mem:32
					s_cur:32 = mem32[r0 + defs.Sym.next_field]
				end
			end
		.ret:
		end
		ret
	end

// iface_reach(entry: arg0, alias: arg1) — the workspace's first load of an adopted
// module through `alias`: alias becomes its canonical identity, as a cache miss
// would have made it, then its recorded sub-imports are reached in load order.
align 4
iface_reach:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ent @ abi.s0, s_alias @ abi.s1, s_old @ abi.s2, s_cur @ abi.s3, s_end @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(edge: u64, kind: u64, val: u64, aux: u64), align 16
			s_ent := a0
			s_alias := a1
			t0 = 0
			mem64[s_ent + defs.ModCacheEntry.in_prog] = t0
			s_old = mem64[s_ent + defs.ModCacheEntry.mod_sym]
			mem64[s_ent + defs.ModCacheEntry.mod_sym] = s_alias
			t0 = mem64[s_ent + defs.ModCacheEntry.kind]
			mem64[stack + frame.kind] = t0
			// IfaceMeta is 32 bytes per 64-byte ModCacheEntry.
			t0 = mem64[state + defs.State.mod_cache]
			t1 := s_ent
			t1 -= t0
			t1 >>= 1
			t0 = mem64[state + defs.State.iface_meta]
			t0 += t1
			t1 = mem64[t0 + defs.IfaceMeta.edges]
			mem64[stack + frame.edge] = t1
			if s_old ~= s_alias then
				s_cur = mem64[t0 + defs.IfaceMeta.sym_lo]
				s_end = mem64[t0 + defs.IfaceMeta.sym_hi]
				a0 := s_old
				invoke sema.sym_ptr
				t0 = mem64[r0 + defs.Sym.val]
				mem64[stack + frame.val] = t0
				t0 = mem64[r0 + defs.Sym.aux]
				mem64[stack + frame.aux] = t0
				a0 := s_alias
				invoke sema.sym_ptr
				t0 = mem64[stack + frame.val]
				mem64[r0 + defs.Sym.val] = t0
				t0 = mem64[stack + frame.aux]
				mem64[r0 + defs.Sym.aux] = t0
				while s_cur <u s_end do
					a0 := s_cur
					s_cur += 1
					invoke sema.sym_ptr
					t0:32 = mem32[r0 + defs.Sym.slot]
					if t0 == s_old then
						a1 := r0
						a0:32 = mem32[r0 + defs.Sym.kind]
						invoke _iface_owner_kind
						if r0 ~= 0 then
							mem32[a1 + defs.Sym.slot] = s_alias:32
						end
					end
				end
				a0 := s_old
				a1 := s_alias
				invoke interop_reexp.clone_priv_syms
			end
			t0 = mem64[stack + frame.edge]
			while t0 ~= 0 do
				t1 = mem64[t0 + defs.IfaceEdge.next]
				mem64[stack + frame.edge] = t1
				a1 = mem64[t0 + defs.IfaceEdge.alias]
				t1 = mem64[t0 + defs.IfaceEdge.child]
				t1 <<= 6
				a0 = mem64[state + defs.State.mod_cache]
				a0 += t1
				t1 = mem64[a0 + defs.ModCacheEntry.in_prog]
				if t1 == defs.IFACE_PENDING then
					invoke iface_reach
				end
				t0 = mem64[stack + frame.edge]
			end
			t0 = mem64[stack + frame.kind]
			if t0 == defs.MOD_KIND_ASM then
				a0 := s_alias
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.flags]
				movi @t1, defs.SFLG_ROOT_MOD
				t0 &= t1
				if t0 ~= 0 then
					a0 := s_alias
					invoke _iface_root_rebind
				end
			end
		end
		ret
	end

// _iface_own(ptr: arg0, len: arg1) -> NUL-terminated copy in the current arena: ret0
align 4
_iface_own:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let s_ptr @ abi.s0, s_len @ abi.s1, s_dst @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_ptr := a0
			s_len := a1
			a0 := s_len
			a0 += 1
			invoke hsys.alloc
			if r0 == 0 then
				goto .ret
			end
			s_dst := r0
			a0 := s_dst
			a1 := s_ptr
			a2 := s_len
			invoke interop.copy_bytes
			r0 := s_dst
		.ret:
		end
		ret
	end

// _iface_fill_one(path_ptr: arg0, path_len: arg1, line: arg2) -> keep going: ret0
// Loads one top-level import of the workspace root into the cache (state = cache).
align 4
_iface_fill_one:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_ptr @ abi.s0, s_len @ abi.s1, s_line @ abi.s2, s_rp @ abi.s3, s_rl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alias: u64), align 16
			s_len := a1
			s_line := a2
			invoke _iface_own
			if r0 == 0 then
				goto .check
			end
			s_ptr := r0
			a0 := s_ptr
			a1 := s_len
			a2 := s_line
			invoke interop.resolve_import_path
			s_rp := r0
			s_rl := r1
			if s_rp == 0 then
				goto .check
			end
			a0 := s_rp
			a1 := s_rl
			invoke interop.lookup_mod_cache
			if r0 ~= 0 then
				goto .check
			end
			a0 = defs.SYMK_MODULE
			movi @a1, interop.INTEROP_SCOPE_CLOSED
			a2 := s_ptr
			a3 := s_len
			a4 := s_line
			invoke sema.alloc_sym
			if r0 == 0 then
				goto .check
			end
			mem64[stack + frame.alias] = r0
			if s_rl >=u 6 then
				a0 := s_rp
				a0 += s_rl
				a0 -= 6
				a1 = 6
				addr.near @a2, interop.s_hydro_ext
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					a0 := s_rp
					a1 := s_rl
					a2 = mem64[stack + frame.alias]
					a3 := s_line
					invoke interop.load_hydro_import
					goto .check
				end
			end
			a0 := s_rp
			a1 := s_rl
			a2 = mem64[stack + frame.alias]
			a3 := s_line
			invoke interop.load_asm_import
		.check:
			r0 = 1
			t0 = mem64[state + defs.State.err_cnt]
			if t0 ~= 0 then
				r0 = 0
			end
			t0 = mem64[state + defs.State.fatal_err]
			if t0 ~= 0 then
				r0 = 0
			end
			t0 = mem64[state + defs.State.iface_disabled]
			if t0 ~= 0 then
				r0 = 0
			end
		end
		ret
	end

// iface_fill(workspace: arg0) -> cache usable: ret0
// Runs with state = cache. Loads every `import "..."` / `export from "..."` path of
// the workspace's tokenized root the way the root itself would resolve it.
align 4
iface_fill:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ws @ abi.s0, s_tok @ abi.s1, s_cnt @ abi.s2, s_i @ abi.s3, has_import @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ws := a0
			has_import = 0
			r0 = 0
			t0 = mem64[state + defs.State.iface_disabled]
			if t0 ~= 0 then
				goto .ret
			end
			t0 = mem64[state + defs.State.iface_cfg_set]
			if t0 == 0 then
				t0 = mem64[s_ws + defs.State.target_abi]
				mem64[state + defs.State.target_abi] = t0
				t0 = mem64[s_ws + defs.State.std_dir]
				mem64[state + defs.State.std_dir] = t0
				t0 = mem64[s_ws + defs.State.inc_dirs]
				mem64[state + defs.State.inc_dirs] = t0
				t0 = mem64[s_ws + defs.State.inc_len]
				mem64[state + defs.State.inc_len] = t0
				t0 = mem64[s_ws + defs.State.parent_depth]
				mem64[state + defs.State.parent_depth] = t0
				t0 = mem64[s_ws + defs.State.reproducible]
				mem64[state + defs.State.reproducible] = t0
				t0 = mem64[s_ws + defs.State.cmd_mode]
				mem64[state + defs.State.cmd_mode] = t0
				invoke sema.init_types
				t0 = 1
				mem64[state + defs.State.iface_cfg_set] = t0
			else
				t0 = mem64[s_ws + defs.State.target_abi]
				t1 = mem64[state + defs.State.target_abi]
				if t0 ~= t1 then
					goto .ret
				end
				t0 = mem64[s_ws + defs.State.std_dir]
				t1 = mem64[state + defs.State.std_dir]
				if t0 ~= t1 then
					goto .ret
				end
				t0 = mem64[s_ws + defs.State.inc_dirs]
				t1 = mem64[state + defs.State.inc_dirs]
				if t0 ~= t1 then
					goto .ret
				end
				t0 = mem64[s_ws + defs.State.inc_len]
				t1 = mem64[state + defs.State.inc_len]
				if t0 ~= t1 then
					goto .ret
				end
				t0 = mem64[s_ws + defs.State.parent_depth]
				t1 = mem64[state + defs.State.parent_depth]
				if t0 ~= t1 then
					goto .ret
				end
				t0 = mem64[s_ws + defs.State.reproducible]
				t1 = mem64[state + defs.State.reproducible]
				if t0 ~= t1 then
					goto .ret
				end
				t0 = mem64[s_ws + defs.State.cmd_mode]
				t1 = mem64[state + defs.State.cmd_mode]
				if t0 ~= t1 then
					goto .ret
				end
			end
			// The cache imports on the root's behalf, from the root's directory. Its
			// resolver keys outlive the workspace, so they point at cache-owned copies.
			a0 = mem64[s_ws + defs.State.src_path]
			invoke hsys.strlen
			a1 := r0
			a0 = mem64[s_ws + defs.State.src_path]
			invoke _iface_own
			if r0 == 0 then
				goto .off
			end
			mem64[state + defs.State.src_path] = r0
			t0 = 0
			mem64[state + defs.State.import_depth] = t0
			mem64[state + defs.State.imp_chain] = t0
			mem64[state + defs.State.iface_cur_idx] = t0
			mem64[state + defs.State.root_node] = t0
			mem64[state + defs.State.pin_head] = t0
			mem64[state + defs.State.cur_scope] = t0
			s_tok = mem64[s_ws + defs.State.toks]
			s_cnt = mem64[s_ws + defs.State.tok_cnt]
			s_i = 0
			while s_i <u s_cnt do
				t0 := s_i
				t0 <<= 6
				t0 += s_tok
				s_i += 1
				t1:32 = mem32[t0 + defs.Token.kind]
				if t1 ~= defs.TK_KW then
					continue
				end
				t1:32 = mem32[t0 + defs.Token.sub]
				if t1 == defs.KW_IMPORT then
					if s_i >=u s_cnt then
						continue
					end
					a0 := t0
					a0 += defs.Token.SIZE
				elseif t1 == defs.KW_EXPORT then
					t1 := s_i
					t1 += 1
					if t1 >=u s_cnt then
						continue
					end
					a3 := t0
					a3 += defs.Token.SIZE
					t1:32 = mem32[a3 + defs.Token.kind]
					if t1 ~= defs.TK_IDENT then
						continue
					end
					t1:32 = mem32[a3 + defs.Token.len]
					if t1 ~= 4 then
						continue
					end
					a0 = mem64[a3 + defs.Token.ptr]
					a1 = 4
					addr.near @a2, s_iface_from
					invoke hsys.streq_cstr
					if r0 == 0 then
						continue
					end
					t0 := s_i
					t0 <<= 6
					t0 += s_tok
					a0 := t0
					a0 += defs.Token.SIZE
				else
					continue
				end
				t1:32 = mem32[a0 + defs.Token.kind]
				if t1 ~= defs.TK_STR then
					continue
				end
				a1:32 = mem32[a0 + defs.Token.len]
				a2:32 = mem32[a0 + defs.Token.line]
				a0 = mem64[a0 + defs.Token.ptr]
				invoke _iface_fill_one
				if r0 == 0 then
					goto .off
				end
				has_import = 1
			end
			// A leaf needs no copy of earlier workspaces' interface tables.
			r0 = has_import
			goto .ret
		.off:
			t0 = 1
			mem64[state + defs.State.iface_disabled] = t0
			r0 = 0
		.ret:
		end
		ret
	end

// _iface_copy_pages(cache: arg0, field: arg1, per_page: arg2, entry_bytes: arg3) -> ok: ret0
// Copies one paged table (dir, cnt, cap, page_cap at field..field+24) into state.
align 4
_iface_copy_pages:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_src @ abi.s0, s_per @ abi.s1, s_esz @ abi.s2, s_dir @ abi.s3, s_page @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(field: u64, cnt: u64, left: u64, dcap: u64), align 16
			s_src := a0
			s_src += a1
			mem64[stack + frame.field] = a1
			s_per := a2
			s_esz := a3
			t0 = mem64[s_src + 8]
			mem64[stack + frame.cnt] = t0
			mem64[stack + frame.left] = t0
			t0 = mem64[s_src + 24]
			mem64[stack + frame.dcap] = t0
			a0 := t0
			a0 <<= 3
			invoke hsys.alloc
			if r0 == 0 then
				goto .ret
			end
			s_dir := r0
			s_page = 0
		.page:
			t0 = mem64[stack + frame.left]
			if t0 ~= 0 then
				a0 := s_per
				a0 *= s_esz
				invoke hsys.alloc
				if r0 == 0 then
					goto .ret
				end
				t0 := s_page
				t0 <<= 3
				mem64[s_dir + t0] = r0
				a0 := r0
				a1 = mem64[s_src]
				a1 = mem64[a1 + t0]
				t0 = mem64[stack + frame.left]
				t1 := s_per
				if t0 <u t1 then
					t1 := t0
				end
				t0 -= t1
				mem64[stack + frame.left] = t0
				a2 := t1
				a2 *= s_esz
				invoke _iface_copy
				s_page += 1
				goto .page
			end
			t0 = mem64[stack + frame.field]
			t0 += state
			mem64[t0] = s_dir
			t1 = mem64[stack + frame.cnt]
			mem64[t0 + 8] = t1
			t1 := s_page
			t1 *= s_per
			mem64[t0 + 16] = t1
			t1 = mem64[stack + frame.dcap]
			mem64[t0 + 24] = t1
			r0 = 1
		.ret:
		end
		ret
	end

// _iface_dup(src: arg0, bytes: arg1) -> copy: ret0, ok: ret1
// A null src yields a null copy that is still ok; ok is 0 only when allocation fails.
align 4
_iface_dup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_len @ abi.s1, s_dst @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_src := a0
			s_len := a1
			r0 = 0
			r1 = 1
			if s_src == 0 then
				goto .ret
			end
			a0 := s_len
			invoke hsys.alloc
			if r0 == 0 then
				r1 = 0
				goto .ret
			end
			s_dst := r0
			a0 := s_dst
			a1 := s_src
			a2 := s_len
			invoke _iface_copy
			r0 := s_dst
			r1 = 1
		.ret:
		end
		ret
	end

// _iface_adopt(cache: arg0) -> ok: ret0 — seeds the workspace tables with a private copy of the cache.
align 4
_iface_adopt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_img @ abi.s0, s_cur @ abi.s1, s_end @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_img := a0
			a1 = defs.State.nodes
			movi @a2, defs.NODE_PAGE_CNT
			a3 = defs.AstNode.SIZE
			invoke _iface_copy_pages
			if r0 == 0 then
				goto .fail
			end
			a0 := s_img
			a1 = defs.State.types
			movi @a2, defs.TYPE_PAGE_CNT
			a3 = defs.TypeDesc.SIZE
			invoke _iface_copy_pages
			if r0 == 0 then
				goto .fail
			end
			a0 := s_img
			a1 = defs.State.syms
			movi @a2, defs.SYM_PAGE_CNT
			a3 = defs.Sym.SIZE
			invoke _iface_copy_pages
			if r0 == 0 then
				goto .fail
			end
			// Each hash table and the module table is copied with its own size; a
			// table the cache never allocated stays unallocated and empty.
			a0 = mem64[s_img + defs.State.type_ht_ptr]
			a1 = mem64[s_img + defs.State.type_ht_cap]
			a1 <<= 2
			invoke _iface_dup
			if r1 == 0 then
				goto .fail
			end
			mem64[state + defs.State.type_ht_ptr] = r0
			t0 = mem64[s_img + defs.State.type_ht_cap]
			t1 = mem64[s_img + defs.State.type_ht_cnt]
			if r0 == 0 then
				t0 = 0
				t1 = 0
			end
			mem64[state + defs.State.type_ht_cap] = t0
			mem64[state + defs.State.type_ht_cnt] = t1
			t0 = mem64[s_img + defs.State.ty_const_u8_ptr]
			mem64[state + defs.State.ty_const_u8_ptr] = t0
			a0 = mem64[s_img + defs.State.mod_cache]
			a1 = mem64[s_img + defs.State.mod_cache_cap]
			a1 <<= 6
			invoke _iface_dup
			if r1 == 0 then
				goto .fail
			end
			mem64[state + defs.State.mod_cache] = r0
			t0 = mem64[s_img + defs.State.mod_cache_cap]
			s_end = mem64[s_img + defs.State.mod_cache_cnt]
			if r0 == 0 then
				t0 = 0
				s_end = 0
			end
			mem64[state + defs.State.mod_cache_cap] = t0
			mem64[state + defs.State.mod_cache_cnt] = s_end
			s_end <<= 6
			s_end += r0
			s_cur := r0
			t0 = defs.IFACE_PENDING
			while s_cur <u s_end do
				mem64[s_cur + defs.ModCacheEntry.in_prog] = t0
				s_cur += defs.ModCacheEntry.SIZE
			end
			a0 = mem64[s_img + defs.State.mod_ht_ptr]
			a1 = mem64[s_img + defs.State.mod_ht_cap]
			a1 <<= 2
			invoke _iface_dup
			if r1 == 0 then
				goto .fail
			end
			mem64[state + defs.State.mod_ht_ptr] = r0
			t0 = mem64[s_img + defs.State.mod_ht_cap]
			if r0 == 0 then
				t0 = 0
			end
			mem64[state + defs.State.mod_ht_cap] = t0
			a0 = mem64[s_img + defs.State.imp_cache_ptr]
			a1 = mem64[s_img + defs.State.imp_cache_cap]
			a1 <<= 6
			invoke _iface_dup
			if r1 == 0 then
				goto .fail
			end
			mem64[state + defs.State.imp_cache_ptr] = r0
			t0 = mem64[s_img + defs.State.imp_cache_cap]
			t1 = mem64[s_img + defs.State.imp_cache_cnt]
			if r0 == 0 then
				t0 = 0
				t1 = 0
			end
			mem64[state + defs.State.imp_cache_cap] = t0
			mem64[state + defs.State.imp_cache_cnt] = t1
			t0 = mem64[s_img + defs.State.priv_mods]
			mem64[state + defs.State.priv_mods] = t0
			t0 = mem64[s_img + defs.State.pkg_manifests]
			mem64[state + defs.State.pkg_manifests] = t0
			t0 = mem64[s_img + defs.State.iface_meta]
			mem64[state + defs.State.iface_meta] = t0
			t0 = 1
			mem64[state + defs.State.iface_adopted] = t0
			t0 = mem64[state + defs.State.fatal_err]
			if t0 ~= 0 then
				goto .fail
			end
			r0 = 1
			goto .ret
		.fail:
			t0 = mem64[state + defs.State.err_cnt]
			t0 += 1
			mem64[state + defs.State.err_cnt] = t0
			r0 = 0
		.ret:
		end
		ret
	end

// iface_prepare() — after the workspace root is tokenized and before it is parsed.
align 4
iface_prepare:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = mem64[state + defs.State.iface_image]
			if a0 == 0 then
				goto .ret
			end
			a1 := state
			addr.near @a2, iface_fill
			invoke hsys.iface_fill_in
			if r0 ~= 0 then
				a0 = mem64[state + defs.State.iface_image]
				invoke _iface_adopt
			end
		.ret:
		end
		ret
	end
