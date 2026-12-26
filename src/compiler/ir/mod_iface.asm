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

align 4
// find_by_mod(arg0=mod_idx) -> ret0=ModIface* or 0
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
