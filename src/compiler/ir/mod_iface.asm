// src/compiler/ir/mod_iface.asm — Unified Typed Module Interface
// Holds types, layouts, constants, exports, calling conventions, clobbers,
// effects, contracts, and source spans derived directly from declarations.
// Pure portable Sapphire assembly (6-ABI pin-safe).

// ModIfaceSym kind constants
MIF_SYM_CONST   = 1
MIF_SYM_TYPE    = 2
MIF_SYM_FUNC    = 3
MIF_SYM_STRUCT  = 4
MIF_SYM_ENUM    = 5
MIF_SYM_SHADER  = 6
MIF_SYM_PIN     = 7

// ModIfaceSym flags
MIF_FLG_EXPORT  = 1
MIF_FLG_C_ABI   = 2
MIF_FLG_UNION   = 4
MIF_FLG_DISTINCT = 8
MIF_FLG_TRUSTED = 16
MIF_FLG_CALLS_NONE = 32
MIF_FLG_ALLOCS_NONE = 64
MIF_FLG_SYSCALLS_NONE = 128

// Unified per-module interface record (64 bytes)
struct ModIface, layout=c
	mod_idx:      u64
	src_path:     u64
	syms_ptr:     u64 // *ModIfaceSym
	sym_len:      u64
	sym_cap:      u64
	fields_ptr:   u64 // *ModIfaceField
	field_len:    u64
	field_cap:    u64
end
assert ModIface.SIZE == 64

// Unified symbol / declaration record (96 bytes)
struct ModIfaceSym, layout=c
	name_ptr:     u64
	name_len:     u64
	kind:         u64 // MIF_SYM_*
	flags:        u64 // MIF_FLG_*
	src_file:     u64
	src_line:     u64
	size_bytes:   u64 // struct/type size or const value
	align_bytes:  u64 // struct/type align or param count
	first_field:  u64 // index into ModIface.fields_ptr
	field_count:  u64
	contract_idx: i64 // index into ST_CONTRACTS (-1 if none)
	sig_ptr:      u64 // optional canonical signature string
end
assert ModIfaceSym.SIZE == 96

// Unified struct/enum field record (48 bytes)
struct ModIfaceField, layout=c
	name_ptr:   u64
	name_len:   u64
	offset_val: u64 // byte offset or enum variant value
	size_bytes: u64
	type_id:    u64
	src_line:   u64
end
assert ModIfaceField.SIZE == 48

contract find_by_mod
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract create_for_mod
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract add_sym
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract add_field
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract find_sym
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract populate_from_hydro
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
// add_sym(arg0=ModIface*, arg1=ModIfaceSym*) -> sym_idx
add_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let rec @ abi.s0, value @ abi.s1, index @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			rec = a0
			value = a1
			index = mem64[rec + ModIface.sym_len]
			t0 = mem64[rec + ModIface.sym_cap]
			if index >=u t0 then
				a0 = mem64[rec + ModIface.syms_ptr]
				a1 = index
				a2 = ModIfaceSym.SIZE
				if t0 == 0 then
					a3 = 16
				else
					a3 = t0
					a3 <<= 1
				end
				invoke storage.grow_array
				mem64[rec + ModIface.syms_ptr] = r0
				mem64[rec + ModIface.sym_cap] = r1
			end
			a0 = mem64[rec + ModIface.syms_ptr]
			a1 = index
			t0 = ModIfaceSym.SIZE
			a1 *= t0
			a0 += a1
			a1 = 0
			while a1 <u ModIfaceSym.SIZE do
				t0 = mem64[value + a1]
				mem64[a0 + a1] = t0
				a1 += 8
			end
			t0 = index
			t0 += 1
			mem64[rec + ModIface.sym_len] = t0
			r0 = index
		end
		ret
	end

align 4
// add_field(arg0=ModIface*, arg1=ModIfaceField*) -> field_idx
add_field:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let rec @ abi.s0, value @ abi.s1, index @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			rec = a0
			value = a1
			index = mem64[rec + ModIface.field_len]
			t0 = mem64[rec + ModIface.field_cap]
			if index >=u t0 then
				a0 = mem64[rec + ModIface.fields_ptr]
				a1 = index
				a2 = ModIfaceField.SIZE
				if t0 == 0 then
					a3 = 16
				else
					a3 = t0
					a3 <<= 1
				end
				invoke storage.grow_array
				mem64[rec + ModIface.fields_ptr] = r0
				mem64[rec + ModIface.field_cap] = r1
			end
			a0 = mem64[rec + ModIface.fields_ptr]
			a1 = index
			t0 = ModIfaceField.SIZE
			a1 *= t0
			a0 += a1
			a1 = 0
			while a1 <u ModIfaceField.SIZE do
				t0 = mem64[value + a1]
				mem64[a0 + a1] = t0
				a1 += 8
			end
			t0 = index
			t0 += 1
			mem64[rec + ModIface.field_len] = t0
			r0 = index
		end
		ret
	end

align 4
// find_sym(arg0=ModIface*, arg1=name_ptr, arg2=name_len) -> ModIfaceSym* or 0
find_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let rec @ abi.s0, name @ abi.s1, length @ abi.s2, index @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			rec = a0
			name = a1
			length = a2
			index = 0
			a0 = mem64[rec + ModIface.sym_len]
			while index <u a0 do
				t0 = index
				a1 = ModIfaceSym.SIZE
				t0 *= a1
				a1 = mem64[rec + ModIface.syms_ptr]
				t0 += a1
				a0 = mem64[t0 + ModIfaceSym.name_len]
				if a0 == length then
					a0 = name
					a1 = mem64[t0 + ModIfaceSym.name_ptr]
					a2 = length
					invoke direct_lower.equal_bytes
					if r0 ~= 0 then
						r0 = index
						a1 = ModIfaceSym.SIZE
						r0 *= a1
						a1 = mem64[rec + ModIface.syms_ptr]
						r0 += a1
						goto .found
					end
				end
				index += 1
			a0 = mem64[rec + ModIface.sym_len]
			end
			r0 = 0
		.found:
		end
		ret
	end

align 4
// populate_from_hydro(arg0=DirectCtx*) -> 1/0
populate_from_hydro:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, node @ abi.s1, symbol @ abi.s2, type @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym: u8[ModIfaceSym.SIZE], field: u8[ModIfaceField.SIZE], head: u64, first: u64, count: u64, current: u64), align 16
			ctx = a0
			node = mem64[ctx + direct_lower.DirectCtx.root_node]
			a0 = ctx
			a1 = node
			invoke direct_lower.hydro_node
			node = mem32[r0 + defs.AstNode.a]
			t0 = mem32[r0 + defs.AstNode.kind]
			if t0 == defs.NK_CONST_IF then
				t0 = mem64[r0 + defs.AstNode.val]
				if t0 == 1 then
					node = mem32[r0 + defs.AstNode.b]
				elseif t0 == 2 then
					node = mem32[r0 + defs.AstNode.c]
				else
					node = 0
				end
			end
		.loop:
			if node == 0 then
				r0 = 1
				goto .done
			end
			mem64[stack + frame.current] = node
			a0 = ctx
			a1 = node
			invoke direct_lower.hydro_node
			node = r0
			kind = mem32[node + defs.AstNode.kind]
			if kind == defs.NK_NAMESPACE then
				goto .recurse
			elseif kind == defs.NK_REGION_DECL then
				goto .recurse
			elseif kind == defs.NK_CONST_IF then
				goto .recurse
			end
			goto .normal
		.recurse:
				t0 = mem64[ctx + direct_lower.DirectCtx.root_node]
				mem64[stack + frame.head] = t0
				t0 = mem64[stack + frame.current]
				mem64[ctx + direct_lower.DirectCtx.root_node] = t0
				a0 = ctx
				invoke populate_from_hydro
				t0 = mem64[stack + frame.head]
				mem64[ctx + direct_lower.DirectCtx.root_node] = t0
				goto .next
		.normal:
			t0 = 0
			if kind == defs.NK_CONST_DECL then
				t0 = MIF_SYM_CONST
			elseif kind == defs.NK_STRUCT_DECL then
				t0 = MIF_SYM_STRUCT
			elseif kind == defs.NK_ENUM_DECL then
				t0 = MIF_SYM_ENUM
			elseif kind == defs.NK_FUNC_DECL then
				t0 = MIF_SYM_FUNC
			elseif kind == defs.NK_TYPE_ALIAS then
				t0 = MIF_SYM_TYPE
			elseif kind == defs.NK_PIN_DECL then
				t0 = MIF_SYM_PIN
			elseif kind == defs.NK_SHADER_DECL then
				t0 = MIF_SYM_SHADER
			end
			if t0 ~= 0 then
				addr_stack @a0, frame.sym
				a1 = 0
				t1 = 0
				while a1 <u ModIfaceSym.SIZE do
					mem64[a0 + a1] = t1
					a1 += 8
				end
				mem64[stack + frame.sym + ModIfaceSym.kind] = t0
				t0 = -1
				mem64[stack + frame.sym + ModIfaceSym.contract_idx] = t0
				a0 = mem64[node + defs.AstNode.ptr]
				a1 = mem64[node + defs.AstNode.len]
				if a1 ~= 0 then
					invoke direct_lower.copy_bytes
				else
					r0 = 0
				end
				mem64[stack + frame.sym + ModIfaceSym.name_ptr] = r0
				t0 = mem64[node + defs.AstNode.len]
				mem64[stack + frame.sym + ModIfaceSym.name_len] = t0
				t0 = mem64[ctx + direct_lower.DirectCtx.src_path]
				mem64[stack + frame.sym + ModIfaceSym.src_file] = t0
				t0 = mem32[node + defs.AstNode.line]
				mem64[stack + frame.sym + ModIfaceSym.src_line] = t0
				t0 = mem32[node + defs.AstNode.flags]
				t1 = 0
				a0 = t0
				a0 &= defs.NFLG_EXPORT
				if a0 ~= 0 then
					t1 |= MIF_FLG_EXPORT
				end
				a0 = t0
				a0 &= defs.NFLG_EXPORT_C
				if a0 ~= 0 then
					t1 |= MIF_FLG_C_ABI
				end
				a0 = t0
				a0 &= defs.NFLG_UNION
				if a0 ~= 0 then
					t1 |= MIF_FLG_UNION
				end
				a0 = t0
				a0 &= defs.NFLG_DISTINCT
				if a0 ~= 0 then
					t1 |= MIF_FLG_DISTINCT
				end
				if kind == defs.NK_FUNC_DECL then
					a0 = mem32[node + defs.AstNode.c]
					if a0 ~= 0 then
						mem64[stack + frame.head] = t1
						a1 = a0
						a0 = ctx
						invoke direct_lower.hydro_node
						a0 = mem32[r0 + defs.AstNode.a]
						while a0 ~= 0 do
							a1 = a0
							a0 = ctx
							invoke direct_lower.hydro_node
							mem64[stack + frame.current] = r0
							t0 = mem32[r0 + defs.AstNode.kind]
							if t0 ~= defs.NK_FN_CONTRACT then
								break
							end
							t0 = mem32[r0 + defs.AstNode.op]
							t1 = mem64[stack + frame.head]
							if t0 == defs.FNC_CALLS_NONE then
								t1 |= MIF_FLG_CALLS_NONE
							elseif t0 == defs.FNC_ALLOCS_NONE then
								t1 |= MIF_FLG_ALLOCS_NONE
							elseif t0 == defs.FNC_SYSCALLS_NONE then
								t1 |= MIF_FLG_SYSCALLS_NONE
							elseif t0 == defs.FNC_TRUSTED then
								t1 |= MIF_FLG_TRUSTED
							end
							mem64[stack + frame.head] = t1
							t0 = mem64[stack + frame.current]
							a0 = mem32[t0 + defs.AstNode.next]
						end
						t1 = mem64[stack + frame.head]
					end
				end
				mem64[stack + frame.sym + ModIfaceSym.flags] = t1
				type = 0
				a0 = ctx
				a1 = mem32[node + defs.AstNode.d]
				invoke direct_lower.hydro_sym
				symbol = r0
				if symbol ~= 0 then
					a0 = ctx
					a1 = mem32[symbol + defs.Sym.type_id]
					invoke direct_lower.hydro_type
					type = r0
					if type ~= 0 then
						t0 = mem32[type + defs.TypeDesc.size]
						mem64[stack + frame.sym + ModIfaceSym.size_bytes] = t0
						t0 = mem32[type + defs.TypeDesc.align]
						mem64[stack + frame.sym + ModIfaceSym.align_bytes] = t0
					end
					if kind == defs.NK_CONST_DECL then
						t0 = mem64[symbol + defs.Sym.val]
						mem64[stack + frame.sym + ModIfaceSym.size_bytes] = t0
					elseif kind == defs.NK_FUNC_DECL then
						t0 = mem64[symbol + defs.Sym.val]
						mem64[stack + frame.sym + ModIfaceSym.align_bytes] = t0
					end
				end
				t0 = 0
				mem64[stack + frame.head] = t0
				mem64[stack + frame.count] = t0
				if kind == defs.NK_STRUCT_DECL then
					if type ~= 0 then
						t0 = mem32[type + defs.TypeDesc.elem]
						mem64[stack + frame.head] = t0
					end
				elseif kind == defs.NK_ENUM_DECL then
					if type ~= 0 then
						t0 = mem32[type + defs.TypeDesc.elem]
						mem64[stack + frame.head] = t0
					end
				end
				t0 = mem64[ctx + direct_lower.DirectCtx.mod_iface]
				t0 = mem64[t0 + ModIface.field_len]
				mem64[stack + frame.first] = t0
				mem64[stack + frame.sym + ModIfaceSym.first_field] = t0
			.loop_field:
				t0 = mem64[stack + frame.head]
				if t0 == 0 then
					goto .fields_done
				end
				a0 = ctx
				a1 = t0
				invoke direct_lower.hydro_sym
				symbol = r0
				if symbol == 0 then
					goto .fields_done
				end
				addr_stack @a0, frame.field
				a1 = 0
				t1 = 0
				while a1 <u ModIfaceField.SIZE do
					mem64[a0 + a1] = t1
					a1 += 8
				end
				t0 = mem32[symbol + defs.Sym.next_field]
				mem64[stack + frame.head] = t0
				a0 = mem64[symbol + defs.Sym.name_ptr]
				a1 = mem64[symbol + defs.Sym.name_len]
				invoke direct_lower.copy_bytes
				mem64[stack + frame.field + ModIfaceField.name_ptr] = r0
				t0 = mem64[symbol + defs.Sym.name_len]
				mem64[stack + frame.field + ModIfaceField.name_len] = t0
				t0 = mem32[symbol + defs.Sym.slot]
				if kind == defs.NK_ENUM_DECL then
					t0 = mem64[symbol + defs.Sym.val]
				end
				mem64[stack + frame.field + ModIfaceField.offset_val] = t0
				t0 = mem64[symbol + defs.Sym.aux]
				mem64[stack + frame.field + ModIfaceField.size_bytes] = t0
				t0 = mem32[symbol + defs.Sym.type_id]
				mem64[stack + frame.field + ModIfaceField.type_id] = t0
				t0 = mem32[symbol + defs.Sym.node_id]
				if t0 ~= 0 then
					a0 = ctx
					a1 = t0
					invoke direct_lower.hydro_node
					if r0 == 0 then
						t0 = 0
					else
						t0 = mem32[r0 + defs.AstNode.line]
					end
				else
					t0 = 0
				end
				mem64[stack + frame.field + ModIfaceField.src_line] = t0
				a0 = mem64[ctx + direct_lower.DirectCtx.mod_iface]
				addr_stack @a1, frame.field
				invoke add_field
				t0 = mem64[stack + frame.count]
				t0 += 1
				mem64[stack + frame.count] = t0
				goto .loop_field
			.fields_done:
				t0 = mem64[stack + frame.count]
				mem64[stack + frame.sym + ModIfaceSym.field_count] = t0
				a0 = mem64[ctx + direct_lower.DirectCtx.mod_iface]
				addr_stack @a1, frame.sym
				invoke add_sym
			end
		.next:
			t0 = mem32[node + defs.AstNode.next]
			node = t0
			goto .loop
		.done:
		end
		ret
	end

find_by_mod:
	do
		let a0 @ abi.arg0, i @ abi.arg1, cur @ abi.arg2, mid @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		mid := a0
		t0 = mem64[state + sapphire.ST_MOD_IFACES]
		if t0 == 0 then
			r0 = 0
			ret
		end
		t1 = mem64[state + sapphire.ST_MOD_IFACE_LEN]
		i = 0
		while i <u t1 do
			r0 = i
			r0 <<= 6 // * ModIface.SIZE (64)
			r0 += t0
			cur = mem64[r0 + ModIface.mod_idx]
			if cur == mid then
				ret
			end
			i += 1
		end
		r0 = 0
		ret
	end

align 4
// create_for_mod(arg0=mod_idx, arg1=src_path) -> ret0=ModIface*
create_for_mod:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, newp @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mid @ abi.s0, spath @ abi.s1, cap @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			mid := a0
			spath := a1
			t0 = mem64[state + sapphire.ST_MOD_IFACE_LEN]
			cap = mem64[state + sapphire.ST_MOD_IFACE_CAP]
			if t0 >=u cap then
				if cap == 0 then
					cap = 16
				else
					cap <<= 1
				end
				a0 = cap
				a0 <<= 6
				invoke sys.alloc
				newp := r0
				t1 = mem64[state + sapphire.ST_MOD_IFACES]
				if t1 ~= 0 then
					a0 = mem64[state + sapphire.ST_MOD_IFACE_LEN]
					a0 <<= 6
					a1 = 0
					while a1 <u a0 do
						t0 = mem64[t1 + a1]
						mem64[newp + a1] = t0
						a1 += 8
					end
				end
				mem64[state + sapphire.ST_MOD_IFACES] = newp
				mem64[state + sapphire.ST_MOD_IFACE_CAP] = cap
			end
			t0 = mem64[state + sapphire.ST_MOD_IFACE_LEN]
			t1 = t0
			t1 += 1
			mem64[state + sapphire.ST_MOD_IFACE_LEN] = t1
			r0 = t0
			r0 <<= 6
			t1 = mem64[state + sapphire.ST_MOD_IFACES]
			r0 += t1
			mem64[r0 + ModIface.mod_idx] = mid
			mem64[r0 + ModIface.src_path] = spath
			t0 = 0
			mem64[r0 + ModIface.syms_ptr] = t0
			mem64[r0 + ModIface.sym_len] = t0
			mem64[r0 + ModIface.sym_cap] = t0
			mem64[r0 + ModIface.fields_ptr] = t0
			mem64[r0 + ModIface.field_len] = t0
			mem64[r0 + ModIface.field_cap] = t0
		end
		ret
	end
