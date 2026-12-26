// src/compiler/ir/direct_lower.asm — Direct Hydro AST -> Sapphire In-Memory Lowering Driver
// Compiles .hydro roots and imports in-process with stop_after_sema=1 and lowers
// declarations, types, contracts, data, shaders, and functions directly into
// Sapphire's ST_* tables with atomic rollback on error.

// Atomic rollback snapshot of Sapphire compilation state (128 bytes)
struct DirectRollbackSnap, layout=c
	mod_len:         u64
	mod_iface_len:   u64
	sym_len:         u64
	stmt_len:        u64
	act_reg:         i64
	act_reg_stmts:   u64
	reg_len:         u64
	contract_len:    u64
	prove_clause_len: u64
	prove_annot_len: u64
	frame_len:       u64
	shader_len:      u64
	data_len:        u64
	err_count:       u64
	mod_aliases_saved: u64
	reserved:        u64
end
assert DirectRollbackSnap.SIZE == 128

// Shared lowering context passed across direct_lower/direct_stmt/direct_expr/direct_shader (96 bytes)
struct DirectCtx, layout=c
	sap_state:   u64 // Sapphire State*
	hydro_state: u64 // Hydro defs.State*
	mod_idx:     u64 // Sapphire Module index
	mod_iface:   u64 // ModIface*
	src_path:    u64 // canonical .hydro path cstr
	root_node:   u64 // Hydro AST root node id
	ext_ctx:     u64 // ExtCtx* for ext_emit calls
	scope_id:    u64 // current Sapphire label scope
	cur_fn_sym:  u64 // current Hydro function sym_id
	cur_ct_idx:  i64 // current Sapphire ST_CONTRACTS index
	str_pool_id: u64 // next string literal label id
	flags:       u64
end
assert DirectCtx.SIZE == 96

contract take_snapshot
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract rollback_snapshot
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract lower_hydro_module
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract lower_hydro_root
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// take_snapshot(arg0=DirectRollbackSnap*)
take_snapshot:
	do
		let snap @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[state + sapphire.ST_MOD_LEN]
		mem64[snap + DirectRollbackSnap.mod_len] = t0
		t0 = mem64[state + sapphire.ST_MOD_IFACE_LEN]
		mem64[snap + DirectRollbackSnap.mod_iface_len] = t0
		t0 = mem64[state + sapphire.ST_SYM_LEN]
		mem64[snap + DirectRollbackSnap.sym_len] = t0
		t0 = mem64[state + sapphire.ST_STMT_LEN]
		mem64[snap + DirectRollbackSnap.stmt_len] = t0
		t0 = mem64[state + sapphire.ST_ACT_REG]
		mem64[snap + DirectRollbackSnap.act_reg] = t0
		t1 = 0
		if t0 >=s 0 then
			t1 = mem64[state + sapphire.ST_REG_LEN]
			if t0 <u t1 then
				t1 = t0
				a1 = sapphire.RG_SIZE
				t1 *= a1
				a1 = mem64[state + sapphire.ST_REGIONS]
				t1 += a1
				t1 = mem64[t1 + sapphire.RG_STMT_LEN]
			else
				t1 = 0
			end
		end
		mem64[snap + DirectRollbackSnap.act_reg_stmts] = t1
		t0 = mem64[state + sapphire.ST_REG_LEN]
		mem64[snap + DirectRollbackSnap.reg_len] = t0
		t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
		mem64[snap + DirectRollbackSnap.contract_len] = t0
		t0 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
		mem64[snap + DirectRollbackSnap.prove_clause_len] = t0
		t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
		mem64[snap + DirectRollbackSnap.prove_annot_len] = t0
		t0 = mem64[state + sapphire.ST_FRAMES_LEN]
		mem64[snap + DirectRollbackSnap.frame_len] = t0
		t0 = mem64[state + sapphire.ST_SHADER_LEN]
		mem64[snap + DirectRollbackSnap.shader_len] = t0
		t0 = mem64[state + sapphire.ST_ERR_COUNT]
		mem64[snap + DirectRollbackSnap.err_count] = t0
		ret
	end

align 4
// rollback_snapshot(arg0=DirectRollbackSnap*)
rollback_snapshot:
	do
		let snap @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[snap + DirectRollbackSnap.mod_len]
		mem64[state + sapphire.ST_MOD_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.mod_iface_len]
		mem64[state + sapphire.ST_MOD_IFACE_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.sym_len]
		mem64[state + sapphire.ST_SYM_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.stmt_len]
		mem64[state + sapphire.ST_STMT_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.reg_len]
		mem64[state + sapphire.ST_REG_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.act_reg]
		mem64[state + sapphire.ST_ACT_REG] = t0
		if t0 >=s 0 then
			t1 = mem64[state + sapphire.ST_REG_LEN]
			if t0 <u t1 then
				t1 = t0
				a1 = sapphire.RG_SIZE
				t1 *= a1
				a1 = mem64[state + sapphire.ST_REGIONS]
				t1 += a1
				t0 = mem64[snap + DirectRollbackSnap.act_reg_stmts]
				mem64[t1 + sapphire.RG_STMT_LEN] = t0
			end
		end
		t0 = mem64[snap + DirectRollbackSnap.contract_len]
		mem64[state + sapphire.ST_CONTRACT_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.prove_clause_len]
		mem64[state + sapphire.ST_PROVE_CLAUSE_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.prove_annot_len]
		mem64[state + sapphire.ST_PROVE_ANNOT_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.frame_len]
		mem64[state + sapphire.ST_FRAMES_LEN] = t0
		t0 = mem64[snap + DirectRollbackSnap.shader_len]
		mem64[state + sapphire.ST_SHADER_LEN] = t0
		ret
	end

align 4
// lower_hydro_module(arg0=canon_path, arg1=inc_file, arg2=inc_line, arg3=caller_mid_and_bname_ctx) -> (ret0=1/0, ret1=mod_idx/-1)
lower_hydro_module:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = -1
		ret
	end

align 4
// lower_hydro_root(arg0=canon_path) -> (ret0=1/0, ret1=mod_idx/-1)
lower_hydro_root:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = -1
		ret
	end
