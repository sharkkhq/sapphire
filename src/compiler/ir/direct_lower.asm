// src/compiler/ir/direct_lower.asm — Direct Hydro AST -> Sapphire In-Memory Lowering Driver
// Compiles .hydro roots and imports in-process with stop_after_sema=1 and lowers
// declarations, types, contracts, data, shaders, and functions directly into
// Sapphire's ST_* tables with atomic rollback on error.

include once "src/state.asm" as st

// Atomic rollback snapshot of Sapphire compilation state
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
	data_len:        u64 // org_blocked (slot reused)
	err_count:       u64
	mod_aliases_saved: u64
	reserved:        u64
	plan_len:        u64
	frag_len: u64
	log_len: u64
	hits: u64
	misses: u64
	lowered: u64
	encoded: u64
	rebuilt: u64
	reused: u64
	parallel_lowered: u64
	incbin_len: u64
end
assert DirectRollbackSnap.SIZE == 216

struct DirectString, layout=c
	next: u64
	bytes: u64
	length: u64
	label: u64
end
assert DirectString.SIZE == 32

// Shared lowering context passed across direct_lower/direct_stmt/direct_expr/direct_shader
struct DirectCtx, layout=c
	ir_scratch: u64 // IrFunc storage reused after record_plan copies the function summary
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
	cond_buf:    u64 // persistent CondFrame[64] buffer for top-level asm [=[ ... ]=]
	cond_len:    u64 // persistent conditional stack depth
	cond_skip:   u64 // persistent inactive skip depth
	plans:       u64 // Plans* from plan_functions, or 0
	object_root: u64
	image_present: u64
end
assert DirectCtx.SIZE == 144

// Function bodies planned by isolated workers, in declaration traversal order.
// lower_func consumes entries monotonically and replays successful blobs.
struct Plans, layout=c
	context: ptr
	nodes: ptr
	count: u64
	capacity: u64
	cursor: u64
	codes: ptr
	buffers: ptr
	lengths: ptr
end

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
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _rollback_alias
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _grow_arena_array
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract lower_hydro_module
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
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
// _grow_arena_array(a0=old_ptr, a1=old_len, a2=stride, a3=required) -> (r0=new_ptr, r1=new_cap)
// Grows sys.alloc-backed compiler arrays without assuming a storage slab header.
_grow_arena_array:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let old_p @ abi.s0, old_len @ abi.s1, stride @ abi.s2, new_cap @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			old_p = a0
			old_len = a1
			stride = a2
			new_cap = old_len
			new_cap <<= 1
			if new_cap <u 64 then
				new_cap = 64
			end
			if new_cap <u a3 then
				new_cap = a3
			end
			a0 = new_cap
			a0 *= stride
			invoke sys.alloc
			if old_p ~= 0 then
				if old_len ~= 0 then
					a1 = old_p
					a2 = old_len
					a2 *= stride
					a3 = r0
					while a2 >=u 8 do
						t0 = mem64[a1]
						mem64[a3] = t0
						a1 += 8
						a3 += 8
						a2 -= 8
					end
					while a2 ~= 0 do
						t0 = mem8[a1]
						mem8[a3] = t0
						a1 += 1
						a3 += 1
						a2 -= 1
					end
				end
			end
			r1 = new_cap
		end
		ret
	end

// Sweep half-open definition/use intervals, independently per register class.
contract _live_peaks
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_live_peaks:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let graph @ abi.s0, plan @ abi.s1, events @ abi.s2, index @ abi.s3, value @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			graph = a0
			plan = a1
			a0 = mem32[graph + ir_builder.IrFunc.inst_len]
			a0 += 1
			tmp = 12
			a0 *= tmp
			invoke sys.alloc
			events = r0
			value = mem64[graph + ir_builder.IrFunc.vals]
			index = mem32[graph + ir_builder.IrFunc.val_len]
			while index ~= 0 do
				a1 = mem32[value + ir_builder.IrVal.last_use]
				a1 = sext32(a1)
				if a1 >=s 0 then
					a0 = mem32[value + ir_builder.IrVal.def_inst]
					a0 = sext32(a0)
					if a0 <s 0 then
						a0 = 0
					end
					a1 += 1
					tmp = 12
					a0 *= tmp
					a1 *= tmp
					a2 = mem8[value + ir_builder.IrVal.reg_class]
					a2 -= 1
					a2 <<= 2
					a2 += events
					tmp = mem32[a2 + a0]
					tmp += 1
					mem32[a2 + a0] = tmp
					tmp = mem32[a2 + a1]
					tmp -= 1
					mem32[a2 + a1] = tmp
				end
				value += ir_builder.IrVal.SIZE
				index -= 1
			end
			plan += ir_builder.IrRegPlan.max_live_gp
			value = 0
			while value <u 12 do
				index = mem32[graph + ir_builder.IrFunc.inst_len]
				a0 = events
				a0 += value
				a1 = 0
				other = 0
				while index ~= 0 do
					tmp = mem32[a0]
					tmp = sext32(tmp)
					a1 += tmp
					if a1 >u other then
						other = a1
					end
					a0 += 12
					index -= 1
				end
				mem32[plan + value] = other
				value += 4
			end
		end
		ret
	end

_slot_op: byte "local", 0
_temp_op: byte "expression", 0

contract _new_plan
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_new_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0, other @ abi.t1
		let cost @ abi.s0
		frame save abi.lr, abi.s0, align 16
			cost = mem64[state + sapphire.ST_IR_PLAN_LEN]
			tmp = mem64[state + sapphire.ST_IR_PLAN_CAP]
			if cost >=u tmp then
				a0 = mem64[state + sapphire.ST_IR_PLANS]
				a1 = cost
				a2 = ir_builder.IrPlannedCost.SIZE
				a3 = cost
				a3 += 1
				invoke _grow_arena_array
				mem64[state + sapphire.ST_IR_PLANS] = r0
				mem64[state + sapphire.ST_IR_PLAN_CAP] = r1
			end
			tmp = cost
			tmp += 1
			mem64[state + sapphire.ST_IR_PLAN_LEN] = tmp
			tmp = ir_builder.IrPlannedCost.SIZE
			cost *= tmp
			r0 = mem64[state + sapphire.ST_IR_PLANS]
			r0 += cost
			tmp = 0
			other = 0
			while tmp <u ir_builder.IrPlannedCost.SIZE do
				mem64[r0 + tmp] = other
				tmp += 8
			end
		end
		ret
	end

// Finish graph-dependent work before emission. Only the selected spill's
// metadata and slot homes outlive the worker-local IR.
contract summarize_plan
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
summarize_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, graph @ abi.s1, plan @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			f = a0
			graph = mem64[f + direct_expr.Function.ir]
			plan = mem64[f + direct_expr.Function.plan]
			tmp = mem32[graph + ir_builder.IrFunc.flags]
			tmp &= ir_builder.IRFF_ALLOCATED
			mem64[f + direct_expr.Function.allocated] = tmp
			if tmp == 0 then
				a0 = graph
				a1 = plan
				invoke _live_peaks
			end
			tmp = mem32[plan + ir_builder.IrRegPlan.spill_reason]
			if tmp == ir_builder.IrSpillReason.NONE then
				a1 = mem64[f + direct_expr.Function.spill_index]
				if a1 >=s 0 then
					mem32[plan + ir_builder.IrRegPlan.spill_val_id] = a1
					a1 <<= 6
					other = mem64[graph + ir_builder.IrFunc.vals]
					a1 += other
					other = mem64[a1 + ir_builder.IrVal.name_ptr]
					mem64[plan + ir_builder.IrRegPlan.spill_name] = other
					other = mem32[a1 + ir_builder.IrVal.origin_idx]
					mem32[plan + ir_builder.IrRegPlan.spill_origin_idx] = other
					other = mem32[a1 + ir_builder.IrVal.flags]
					mem64[f + direct_expr.Function.spill_flags] = other
				end
			end
			tmp = mem32[plan + ir_builder.IrRegPlan.spill_origin_idx]
			other = mem32[graph + ir_builder.IrFunc.origin_len]
			if tmp <u other then
				tmp <<= 5
				other = mem64[graph + ir_builder.IrFunc.origins]
				tmp += other
				other = mem64[tmp + ir_builder.IrOrigin.file]
				mem64[f + direct_expr.Function.spill_file] = other
				other = mem64[tmp + ir_builder.IrOrigin.line]
				mem64[f + direct_expr.Function.spill_line] = other
			else
				tmp = 0
				mem64[f + direct_expr.Function.spill_file] = tmp
				mem64[f + direct_expr.Function.spill_line] = tmp
			end
		end
		ret
	end

contract record_plan
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
record_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0, other @ abi.t1
		let f @ abi.s0, plan @ abi.s2, cost @ abi.s3, name @ abi.s4
		frame save abi.lr, abi.s0, abi.s2, abi.s3, abi.s4, align 16
			f = a0
			name = a1
			plan = mem64[f + direct_expr.Function.plan]
			tmp = mem64[f + direct_expr.Function.allocated]
			if tmp == 0 then
				tmp = mem64[f + direct_expr.Function.spills]
				mem32[plan + ir_builder.IrRegPlan.spill_count] = tmp
			end
			tmp = mem32[plan + ir_builder.IrRegPlan.spill_reason]
			if tmp == ir_builder.IrSpillReason.NONE then
				tmp = mem32[plan + ir_builder.IrRegPlan.spill_count]
				a1 = mem64[f + direct_expr.Function.spill_index]
				if a1 >=s 0 then
					addr.near @other, _slot_op
					mem64[plan + ir_builder.IrRegPlan.spill_op] = other
					a2 = ir_builder.IrSpillReason.LIVE_PRESSURE
					other = mem64[f + direct_expr.Function.spill_flags]
					other &= ir_builder.IRVF_ADDR_TAKEN
					if other ~= 0 then
						a2 = ir_builder.IrSpillReason.ADDRESS_TAKEN
					elseif tmp == 0 then
						a2 = ir_builder.IrSpillReason.FRAME_LOCALS
					else
						other = mem64[f + direct_expr.Function.calls]
						if other ~= 0 then
							a2 = ir_builder.IrSpillReason.CALL_CLOBBER
						end
						other = mem64[f + direct_expr.Function.assembly]
						if other ~= 0 then
							a2 = ir_builder.IrSpillReason.EXACT_BARRIER
						end
					end
					mem32[plan + ir_builder.IrRegPlan.spill_reason] = a2
				elseif tmp ~= 0 then
					addr.near @other, _temp_op
					mem64[plan + ir_builder.IrRegPlan.spill_op] = other
					tmp = ir_builder.IrSpillReason.LIVE_PRESSURE
					mem32[plan + ir_builder.IrRegPlan.spill_reason] = tmp
				end
			end
			invoke _new_plan
			cost = r0
			mem64[cost + ir_builder.IrPlannedCost.sym_name] = name
			tmp = mem64[f + direct_expr.Function.context]
			tmp = mem64[tmp + DirectCtx.mod_idx]
			mem64[cost + ir_builder.IrPlannedCost.mod_idx] = tmp
			tmp = mem32[plan + ir_builder.IrRegPlan.frame_bytes]
			mem64[cost + ir_builder.IrPlannedCost.planned_stack] = tmp
			tmp = mem32[plan + ir_builder.IrRegPlan.spill_count]
			mem64[cost + ir_builder.IrPlannedCost.planned_spills] = tmp
			tmp = mem64[f + direct_expr.Function.emitted_call]
			mem64[cost + ir_builder.IrPlannedCost.planned_calls] = tmp
			a1 = ir_builder.IrRegPlan.saved_gp_mask
			a2 = 0
			while a1 <=u ir_builder.IrRegPlan.saved_vec_mask do
				tmp = mem64[plan + a1]
				while tmp ~= 0 do
					other = tmp
					other -= 1
					tmp &= other
					a2 += 1
				end
				a1 += 8
			end
			mem64[cost + ir_builder.IrPlannedCost.planned_saves] = a2
			tmp = mem32[plan + ir_builder.IrRegPlan.max_live_gp]
			mem16[cost + ir_builder.IrPlannedCost.max_live_gp] = tmp:32
			tmp = mem32[plan + ir_builder.IrRegPlan.max_live_fp]
			mem16[cost + ir_builder.IrPlannedCost.max_live_fp] = tmp:32
			tmp = mem32[plan + ir_builder.IrRegPlan.max_live_vec]
			mem16[cost + ir_builder.IrPlannedCost.max_live_vec] = tmp:32
			tmp = mem64[plan + ir_builder.IrRegPlan.live_summary_mask]
			mem64[cost + ir_builder.IrPlannedCost.live_summary] = tmp
			tmp = mem32[plan + ir_builder.IrRegPlan.spill_reason]
			mem32[cost + ir_builder.IrPlannedCost.spill_reason] = tmp
			if tmp ~= 0 then
				tmp = mem64[plan + ir_builder.IrRegPlan.spill_name]
				mem64[cost + ir_builder.IrPlannedCost.spill_val_name] = tmp
				tmp = mem64[plan + ir_builder.IrRegPlan.spill_op]
				mem64[cost + ir_builder.IrPlannedCost.spill_op] = tmp
				tmp = mem64[f + direct_expr.Function.spill_file]
				mem64[cost + ir_builder.IrPlannedCost.spill_file] = tmp
				tmp = mem64[f + direct_expr.Function.spill_line]
				mem32[cost + ir_builder.IrPlannedCost.spill_line] = tmp
			end
		end
		ret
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
		t0 = mem64[state + sapphire.ST_IR_PLAN_LEN]
		mem64[snap + DirectRollbackSnap.plan_len] = t0
		t0 = mem64[state + sapphire.ST_FRAG_CAP_LEN]
		mem64[snap + DirectRollbackSnap.frag_len] = t0
		t0 = mem64[state + sapphire.ST_CACHE_FN_LOG_LEN]
		mem64[snap + DirectRollbackSnap.log_len] = t0
		t0 = mem64[state + sapphire.ST_CACHE_FRAG_HITS]
		mem64[snap + DirectRollbackSnap.hits] = t0
		t0 = mem64[state + sapphire.ST_CACHE_FRAG_MISSES]
		mem64[snap + DirectRollbackSnap.misses] = t0
		t0 = mem64[state + sapphire.ST_CACHE_LOWERED_FNS]
		mem64[snap + DirectRollbackSnap.lowered] = t0
		t0 = mem64[state + sapphire.ST_PARALLEL_LOWERED_FNS]
		mem64[snap + DirectRollbackSnap.parallel_lowered] = t0
		t0 = mem64[state + sapphire.ST_INCBIN_LEN]
		mem64[snap + DirectRollbackSnap.incbin_len] = t0
		t0 = mem64[state + sapphire.ST_CACHE_ENCODED_FNS]
		mem64[snap + DirectRollbackSnap.encoded] = t0
		t0 = mem64[state + sapphire.ST_CACHE_REBUILT_FNS]
		mem64[snap + DirectRollbackSnap.rebuilt] = t0
		t0 = mem64[state + sapphire.ST_CACHE_REUSED_FNS]
		mem64[snap + DirectRollbackSnap.reused] = t0
		t0 = mem64[state + sapphire.ST_SHADER_LEN]
		mem64[snap + DirectRollbackSnap.shader_len] = t0
		t0 = mem64[state + sapphire.ST_ERR_COUNT]
		mem64[snap + DirectRollbackSnap.err_count] = t0
		t0 = mem64[state + sapphire.ST_ORG_BLOCKED]
		mem64[snap + DirectRollbackSnap.data_len] = t0
		ret
	end

align 4
// rollback_snapshot(arg0=DirectRollbackSnap*)
rollback_snapshot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let saved @ abi.s0, index @ abi.s1, table @ abi.s2, mask @ abi.s3, entry @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alias: u64, owner: u64), align 16
			saved = a0
			t0 = mem64[a0 + DirectRollbackSnap.mod_len]
			mem64[state + sapphire.ST_MOD_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.mod_iface_len]
			mem64[state + sapphire.ST_MOD_IFACE_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.sym_len]
			mem64[state + sapphire.ST_SYM_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.data_len]
			mem64[state + sapphire.ST_ORG_BLOCKED] = t0
			t0 = mem64[a0 + DirectRollbackSnap.stmt_len]
			mem64[state + sapphire.ST_STMT_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.reg_len]
			mem64[state + sapphire.ST_REG_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.act_reg]
			mem64[state + sapphire.ST_ACT_REG] = t0
			if t0 >=s 0 then
				t1 = mem64[state + sapphire.ST_REG_LEN]
				if t0 <u t1 then
					t1 = t0
					a1 = sapphire.RG_SIZE
					t1 *= a1
					a1 = mem64[state + sapphire.ST_REGIONS]
					t1 += a1
					t0 = mem64[a0 + DirectRollbackSnap.act_reg_stmts]
					mem64[t1 + sapphire.RG_STMT_LEN] = t0
				end
			end
			t0 = mem64[a0 + DirectRollbackSnap.contract_len]
			mem64[state + sapphire.ST_CONTRACT_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.prove_clause_len]
			mem64[state + sapphire.ST_PROVE_CLAUSE_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.prove_annot_len]
			mem64[state + sapphire.ST_PROVE_ANNOT_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.plan_len]
			mem64[state + sapphire.ST_IR_PLAN_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.frag_len]
			mem64[state + sapphire.ST_FRAG_CAP_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.log_len]
			mem64[state + sapphire.ST_CACHE_FN_LOG_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.hits]
			mem64[state + sapphire.ST_CACHE_FRAG_HITS] = t0
			t0 = mem64[a0 + DirectRollbackSnap.misses]
			mem64[state + sapphire.ST_CACHE_FRAG_MISSES] = t0
			t0 = mem64[a0 + DirectRollbackSnap.lowered]
			mem64[state + sapphire.ST_CACHE_LOWERED_FNS] = t0
			t0 = mem64[a0 + DirectRollbackSnap.parallel_lowered]
			mem64[state + sapphire.ST_PARALLEL_LOWERED_FNS] = t0
			t0 = mem64[a0 + DirectRollbackSnap.incbin_len]
			mem64[state + sapphire.ST_INCBIN_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.encoded]
			mem64[state + sapphire.ST_CACHE_ENCODED_FNS] = t0
			t0 = mem64[a0 + DirectRollbackSnap.rebuilt]
			mem64[state + sapphire.ST_CACHE_REBUILT_FNS] = t0
			t0 = mem64[a0 + DirectRollbackSnap.reused]
			mem64[state + sapphire.ST_CACHE_REUSED_FNS] = t0
			t0 = mem64[a0 + DirectRollbackSnap.frame_len]
			mem64[state + sapphire.ST_FRAMES_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.shader_len]
			mem64[state + sapphire.ST_SHADER_LEN] = t0
			t0 = mem64[a0 + DirectRollbackSnap.reserved]
			if t0 >=s 0 then
				t1 = mem64[state + sapphire.ST_MOD_LEN]
				if t0 <u t1 then
					t1 = sapphire.MOD_SIZE
					t0 *= t1
					t1 = mem64[state + sapphire.ST_MODS]
					t0 += t1
					t1 = mem64[a0 + DirectRollbackSnap.mod_aliases_saved]
					mem64[t0 + sapphire.MOD_ALIASES] = t1
				end
			end
			// Clear and reindex committed symbols. Local labels have a separate owner/key space.
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				index = 0
				while index <u 2 do
					if index == 0 then
						table = mem64[state + sapphire.ST_SYM_HT]
						mask = mem64[state + sapphire.ST_SYM_HT_MASK]
					else
						table = mem64[state + sapphire.ST_LOC_HT]
						mask = mem64[state + sapphire.ST_LOC_HT_MASK]
					end
					if table ~= 0 then
						a0 = 0
						t0 = mask
						t0 += 1
						while a0 <u t0 do
							t1 = 0
							mem32[table + a0 * 4] = t1:32
							a0 += 1
						end
					end
					t0 = 0
					if index == 0 then
						mem64[state + sapphire.ST_SYM_HT_CNT] = t0
					else
						mem64[state + sapphire.ST_LOC_HT_CNT] = t0
					end
					index += 1
				end
				index = 0
				t0 = mem64[saved + DirectRollbackSnap.sym_len]
				while index <u t0 do
					a0 = index
					invoke core.sym_ptr
					entry = r0
					t0 = mem64[entry + sapphire.SM_KIND]
					if t0 ~= sapphire.SYM_PRIVATE_LABEL then
						a1 = mem64[entry + sapphire.SM_NAME]
						if a1 ~= 0 then
							if t0 == sapphire.SYM_LOCAL_LABEL then
								a0 = mem64[entry + sapphire.SM_PARENT]
								table = mem64[state + sapphire.ST_LOC_HT]
								mask = mem64[state + sapphire.ST_LOC_HT_MASK]
								t0 = mem64[state + sapphire.ST_LOC_HT_CNT]
								t0 += 1
								mem64[state + sapphire.ST_LOC_HT_CNT] = t0
							else
								a0 = mem64[entry + sapphire.SM_MOD]
								table = mem64[state + sapphire.ST_SYM_HT]
								mask = mem64[state + sapphire.ST_SYM_HT_MASK]
								t0 = mem64[state + sapphire.ST_SYM_HT_CNT]
								t0 += 1
								mem64[state + sapphire.ST_SYM_HT_CNT] = t0
							end
							invoke core.sym_hash
							a0 := r0
							a0 &= mask
							t1:32 = mem32[table + a0 * 4]
							while t1 ~= 0 do
								a0 += 1
								a0 &= mask
								t1:32 = mem32[table + a0 * 4]
							end
							t0 = index
							t0 += 1
							mem32[table + a0 * 4] = t0:32
						end
					end
					index += 1
					t0 = mem64[saved + DirectRollbackSnap.sym_len]
				end
				// Rebuild alias keys from committed module chains and unit names.
				table = mem64[state + sapphire.ST_MOD_ALIAS_HT]
				if table ~= 0 then
					mask = mem64[state + sapphire.ST_MOD_ALIAS_MASK]
					a0 = 0
					t0 = mask
					t0 += 1
					while a0 <u t0 do
						a1 = 0
						a2 = a0
						a2 <<= 4
						mem64[table + a2] = a1
						a2 += 8
						mem64[table + a2] = a1
						a0 += 1
					end
					t0 = 0
					mem64[state + sapphire.ST_MOD_ALIAS_CNT] = t0
					index = 0
					t0 = mem64[saved + DirectRollbackSnap.mod_len]
					while index <u t0 do
						a0 = index
						invoke core.mod_ptr
						entry = r0
						mem64[stack + frame.owner] = index
						t0 = mem64[entry + sapphire.MOD_ALIASES]
						mem64[stack + frame.alias] = t0
						while t0 ~= 0 do
							a0 = t0
							t0 = mem64[a0 + sapphire.MA_NEXT]
							mem64[stack + frame.alias] = t0
							a1 = mem64[a0 + sapphire.MA_NAME]
							a2 = mem64[a0 + sapphire.MA_TARGET]
							a0 = mem64[stack + frame.owner]
							invoke _rollback_alias
							t0 = mem64[stack + frame.alias]
						end
						t0 = mem64[entry + sapphire.MOD_FLAGS]
						t0 &= sapphire.MODF_UNIT
						if t0 ~= 0 then
							movi @a0, core.UNIT_NAME_KEY
							a0 -= 1
							a1 = mem64[entry + sapphire.MOD_NAME]
							a2 = index
							invoke _rollback_alias
						end
						index += 1
						t0 = mem64[saved + DirectRollbackSnap.mod_len]
					end
				end
				// The contract table is indexed by contract index, not by symbol id.
				table = mem64[state + sapphire.ST_CT_HT]
				if table ~= 0 then
					mask = mem64[state + sapphire.ST_CT_HT_MASK]
					a0 = 0
					t0 = mask
					t0 += 1
					while a0 <u t0 do
						t1 = 0
						mem32[table + a0 * 4] = t1:32
						a0 += 1
					end
					index = 0
					t0 = mem64[saved + DirectRollbackSnap.contract_len]
					while index <u t0 do
						a0 = index
						invoke core_abi.ct_ht_insert
						index += 1
						t0 = mem64[saved + DirectRollbackSnap.contract_len]
					end
				end
			end
		end
		ret
	end

// Insert an alias key without changing the committed module chain.
_rollback_alias:
	do
		let owner @ abi.arg0, name @ abi.arg1, target @ abi.arg2, hash @ abi.arg3, slot @ abi.t0, tmp @ abi.t1
		movi @hash, 0x811c9dc5
		movi @tmp, 0x01000193
		hash:32 ~= owner:32
		hash:32 *= tmp:32
		slot = name
		tmp:32 = mem8[slot]
		while tmp ~= 0 do
			hash:32 ~= tmp:32
			movi @tmp, 0x01000193
			hash:32 *= tmp:32
			slot += 1
			tmp:32 = mem8[slot]
		end
		tmp = mem64[state + sapphire.ST_MOD_ALIAS_MASK]
		hash &= tmp
		tmp = mem64[state + sapphire.ST_MOD_ALIAS_HT]
		slot = hash
		slot <<= 4
		slot += tmp
		slot:32 = mem32[slot]
		while slot ~= 0 do
			hash += 1
			slot = mem64[state + sapphire.ST_MOD_ALIAS_MASK]
			hash &= slot
			slot = hash
			slot <<= 4
			slot += tmp
			slot:32 = mem32[slot]
		end
		slot = hash
		slot <<= 4
		slot += tmp
		owner += 1
		mem32[slot] = owner:32
		mem32[slot + 4] = target:32
		mem64[slot + 8] = name
		tmp = mem64[state + sapphire.ST_MOD_ALIAS_CNT]
		tmp += 1
		mem64[state + sapphire.ST_MOD_ALIAS_CNT] = tmp
		ret
	end

align 4
// lower_hydro_module(arg0=canon_path, arg1=inc_file, arg2=inc_line, arg3=caller_mid_and_bname_ctx, arg4=root_image_flag_out) -> (ret0=1/0, ret1=mod_idx/-1)
lower_hydro_module:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, file @ abi.s1, line @ abi.s2, caller @ abi.s3, workspace @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(req: u8[104], res: u8[88], ctx: DirectCtx, snap: DirectRollbackSnap, saved: u64, vectors: u8[256], err: u64, mid: u64, src_ptr: u64, src_cap: u64, image_out: u64), align 16
			path = a0
			file = a1
			line = a2
			caller = a3
			mem64[stack + frame.image_out] = a4
			workspace = 0
			t0 = 0
			mem64[stack + frame.src_ptr] = t0
			mem64[stack + frame.src_cap] = t0
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			addr_stack @a0, frame.snap
			invoke take_snapshot
			t0 = -1
			mem64[state + sapphire.ST_ACT_REG] = t0
			mem64[stack + frame.mid] = t0
			mem64[stack + frame.snap + DirectRollbackSnap.reserved] = t0
			if caller ~= 0 then
				t0 = mem64[caller]
				mem64[stack + frame.snap + DirectRollbackSnap.reserved] = t0
				a0 = t0
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_ALIASES]
				mem64[stack + frame.snap + DirectRollbackSnap.mod_aliases_saved] = t0
			end
			a0 = path
			a1 = 1
			invoke sys.read_file_ex
			if r0 == 0 then
				a0 = path
				a1 = 1
				if caller ~= 0 then
					a0 = file
					a1 = line
				end
				addr.near @a2, _dl_read
				invoke sys.diag_err
				goto .fail
			end
			mem64[stack + frame.req + defs.HydroCompileReq.src_ptr] = r0
			mem64[stack + frame.src_ptr] = r0
			mem64[stack + frame.src_cap] = a3
			mem64[stack + frame.req + defs.HydroCompileReq.src_len] = r1
			a0 = state
			invoke hsys.workspace_init
			workspace = r0
			if workspace == 0 then
				a0 = path
				a1 = 1
				if caller ~= 0 then
					a0 = file
					a1 = line
				end
				addr.near @a2, _dl_workspace
				invoke sys.diag_err
				goto .fail
			end
			mem64[stack + frame.req + defs.HydroCompileReq.src_path] = path
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 >u sapphire.ABI_DARWIN_X64 then
				t0 = sapphire.ABI_NONE
			end
			addr.near @a0, _hydro_abis
			t0 = mem8[a0 + t0]
			mem64[stack + frame.req + defs.HydroCompileReq.target_abi] = t0
			t0 = defs.CMD_COMPILE
			mem64[stack + frame.req + defs.HydroCompileReq.cmd_mode] = t0
			t0 = 1
			mem64[stack + frame.req + defs.HydroCompileReq.reproducible] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.embedded_mode] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.diag_suppressed] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.stop_after_sema] = t0
			t0 = 0
			mem64[stack + frame.req + defs.HydroCompileReq.parent_depth] = t0
			t0 = mem64[state + sapphire.ST_STD_DIR]
			mem64[stack + frame.req + defs.HydroCompileReq.std_dir] = t0
			t0 = mem64[state + sapphire.ST_INC_DIRS]
			mem64[stack + frame.req + defs.HydroCompileReq.inc_dirs] = t0
			t0 = mem64[state + sapphire.ST_INC_LEN]
			mem64[stack + frame.req + defs.HydroCompileReq.inc_len] = t0
			if_arch aarch64
				mov x28, @workspace // advise:ignore pin-clobber
			elseif_arch x86
				movdqu oword [rsp + frame.vectors], xmm0
				movdqu oword [rsp + frame.vectors + 16], xmm1
				movdqu oword [rsp + frame.vectors + 32], xmm2
				movdqu oword [rsp + frame.vectors + 48], xmm3
				movdqu oword [rsp + frame.vectors + 64], xmm4
				movdqu oword [rsp + frame.vectors + 80], xmm5
				movdqu oword [rsp + frame.vectors + 96], xmm6
				movdqu oword [rsp + frame.vectors + 112], xmm7
				movdqu oword [rsp + frame.vectors + 128], xmm8
				movdqu oword [rsp + frame.vectors + 144], xmm9
				movdqu oword [rsp + frame.vectors + 160], xmm10
				movdqu oword [rsp + frame.vectors + 176], xmm11
				movdqu oword [rsp + frame.vectors + 192], xmm12
				movdqu oword [rsp + frame.vectors + 208], xmm13
				movdqu oword [rsp + frame.vectors + 224], xmm14
				movdqu oword [rsp + frame.vectors + 240], xmm15
				mov r15, @workspace // advise:ignore pin-clobber
			end
			t0 = mem8[path]
			if t0 ~= '/' then
				invoke hsys.parent_depth
				mem64[stack + frame.req + defs.HydroCompileReq.parent_depth] = r0
			end
			addr_stack @a0, frame.req
			addr_stack @a1, frame.res
			invoke hydro_fe.compile_module
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
				movdqu xmm0, oword [rsp + frame.vectors]
				movdqu xmm1, oword [rsp + frame.vectors + 16]
				movdqu xmm2, oword [rsp + frame.vectors + 32]
				movdqu xmm3, oword [rsp + frame.vectors + 48]
				movdqu xmm4, oword [rsp + frame.vectors + 64]
				movdqu xmm5, oword [rsp + frame.vectors + 80]
				movdqu xmm6, oword [rsp + frame.vectors + 96]
				movdqu xmm7, oword [rsp + frame.vectors + 112]
				movdqu xmm8, oword [rsp + frame.vectors + 128]
				movdqu xmm9, oword [rsp + frame.vectors + 144]
				movdqu xmm10, oword [rsp + frame.vectors + 160]
				movdqu xmm11, oword [rsp + frame.vectors + 176]
				movdqu xmm12, oword [rsp + frame.vectors + 192]
				movdqu xmm13, oword [rsp + frame.vectors + 208]
				movdqu xmm14, oword [rsp + frame.vectors + 224]
				movdqu xmm15, oword [rsp + frame.vectors + 240]
			end
			t0 = mem64[stack + frame.res + defs.HydroCompileRes.ok]
			if t0 == 0 then
				a0 = mem64[stack + frame.res + defs.HydroCompileRes.err_file]
				if a0 == 0 then
					a0 = path
				end
				invoke sys.strlen
				a1 = r0
				a0 = mem64[stack + frame.res + defs.HydroCompileRes.err_file]
				if a0 == 0 then
					a0 = path
				end
				invoke copy_bytes
				mem64[stack + frame.err] = r0
				a0 = mem64[stack + frame.res + defs.HydroCompileRes.err_msg]
				if a0 == 0 then
					addr.near @a0, _dl_frontend
				end
				invoke sys.strlen
				a1 = r0
				a0 = mem64[stack + frame.res + defs.HydroCompileRes.err_msg]
				if a0 == 0 then
					addr.near @a0, _dl_frontend
				end
				invoke copy_bytes
				a2 = r0
				a0 = mem64[stack + frame.err]
				a1 = mem64[stack + frame.res + defs.HydroCompileRes.err_line]
				invoke sys.diag_err
				goto .rollback
			end
			mem64[stack + frame.ctx + DirectCtx.hydro_state] = workspace
			mem64[stack + frame.ctx + DirectCtx.src_path] = path
			t0 = mem64[stack + frame.res + defs.HydroCompileRes.root_node]
			mem64[stack + frame.ctx + DirectCtx.root_node] = t0
			t0 = 0
			mem64[stack + frame.ctx + DirectCtx.ir_scratch] = t0
			mem64[stack + frame.ctx + DirectCtx.str_pool_id] = t0
			mem64[stack + frame.ctx + DirectCtx.flags] = t0
			mem64[stack + frame.ctx + DirectCtx.ext_ctx] = t0
			mem64[stack + frame.ctx + DirectCtx.cond_buf] = t0
			mem64[stack + frame.ctx + DirectCtx.cond_len] = t0
			mem64[stack + frame.ctx + DirectCtx.cond_skip] = t0
			mem64[stack + frame.ctx + DirectCtx.plans] = t0
			if caller == 0 then
				t1 = mem64[state + sapphire.ST_OUT_FMT]
				if t1 == sapphire.FMT_OBJECT then
					t0 = 1
				end
			end
			mem64[stack + frame.ctx + DirectCtx.object_root] = t0
			t0 = 0
			mem64[stack + frame.ctx + DirectCtx.image_present] = t0
			t0 = -1
			mem64[stack + frame.ctx + DirectCtx.scope_id] = t0
			mem64[stack + frame.ctx + DirectCtx.cur_ct_idx] = t0
			a0 = path
			a1 = caller
			invoke create_module
			if r0 <s 0 then
				t0 = mem64[state + sapphire.ST_ERR_COUNT]
				t1 = mem64[stack + frame.snap + DirectRollbackSnap.err_count]
				if t0 == t1 then
					a0 = path
					a1 = 1
					if caller ~= 0 then
						a0 = file
						a1 = line
					end
					addr.near @a2, _dl_module
					invoke sys.diag_err
				end
				goto .rollback
			end
			mem64[stack + frame.mid] = r0
			mem64[stack + frame.ctx + DirectCtx.mod_idx] = r0
			a0 := r0
			a1 = path
			invoke mod_iface.create_for_mod
			mem64[stack + frame.ctx + DirectCtx.mod_iface] = r0
			addr_stack @a0, frame.ctx
			invoke mod_iface.populate_from_hydro
			if r0 == 0 then
				goto .rollback
			end
			addr_stack @a0, frame.ctx
			invoke plan_functions
			addr_stack @a0, frame.ctx
			invoke lower_declarations
			if r0 == 0 then
				goto .rollback
			end
			if caller == 0 then
				addr_stack @a0, frame.ctx
				invoke _image_root
				if r0 == 0 then
					goto .rollback
				end
				t0 = mem64[stack + frame.ctx + DirectCtx.image_present]
				t1 = mem64[stack + frame.image_out]
				if t1 ~= 0 then
					mem64[t1] = t0
				end
			end
			if caller ~= 0 then
				// Mark all regions created for this imported .hydro module as RG_FROM_IMP = 1
				t0 = mem64[stack + frame.snap + DirectRollbackSnap.reg_len]
				mem64[stack + frame.err] = t0
				.mark_imp_reg:
				t0 = mem64[stack + frame.err]
				t1 = mem64[state + sapphire.ST_REG_LEN]
				if t0 <u t1 then
					a0 = t0
					invoke core.reg_ptr
					t1 = mem64[r0 + sapphire.RG_MOD]
					a1 = mem64[stack + frame.mid]
					if t1 == a1 then
						t1 = 1
						mem64[r0 + sapphire.RG_FROM_IMP] = t1
					end
					t0 = mem64[stack + frame.err]
					t0 += 1
					mem64[stack + frame.err] = t0
					goto .mark_imp_reg
				end
			end
			t0 = mem64[stack + frame.ctx + DirectCtx.cond_len]
			if t0 ~= 0 then
				t0 -= 1
				a0 = core.CF_SIZE
				a0 *= t0
				a1 = mem64[stack + frame.ctx + DirectCtx.cond_buf]
				a0 += a1
				a1 = mem64[a0 + core.CF_LINE]
				a0 = mem64[stack + frame.ctx + DirectCtx.src_path]
				addr.near @a2, core._m_cond_eof
				invoke sys.diag_err
				goto .rollback
			end
			a0 = mem64[stack + frame.mid]
			invoke core.mod_ptr
			t0 = 0
			mem64[r0 + sapphire.MOD_IN_STACK] = t0
			t0 = mem64[state + sapphire.ST_DIRECT_HYDRO_MODS]
			t0 += 1
			mem64[state + sapphire.ST_DIRECT_HYDRO_MODS] = t0
			r0 = 1
			r1 = mem64[stack + frame.mid]
			goto .done
		.rollback:
			a0 = mem64[stack + frame.mid]
			if a0 >=s 0 then
				t0 = mem64[stack + frame.snap + DirectRollbackSnap.mod_len]
				if a0 >=u t0 then
					t0 = mem64[state + sapphire.ST_MOD_LEN]
					if a0 <u t0 then
						invoke core.mod_ptr
						t0 = 0
						mem64[r0 + sapphire.MOD_IN_STACK] = t0
					end
				end
			end
			addr_stack @a0, frame.snap
			invoke rollback_snapshot
		.fail:
			r0 = 0
			r1 = -1
		.done:
			mem64[stack + frame.err] = r0
			mem64[stack + frame.saved] = r1
			t0 = mem64[stack + frame.snap + DirectRollbackSnap.act_reg]
			mem64[state + sapphire.ST_ACT_REG] = t0
			if workspace ~= 0 then
				a0 = workspace
				invoke hsys.workspace_destroy
			end
			a1 = mem64[stack + frame.src_cap]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.src_ptr]
				invoke sys.munmap_anon
			end
			r0 = mem64[stack + frame.err]
			r1 = mem64[stack + frame.saved]
		end
		ret
	end

align 4
// lower_hydro_root(arg0=canon_path) -> (ret0=1/0, ret1=mod_idx/-1)
lower_hydro_root:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let path @ abi.s0
		frame save abi.lr, abi.s0, locals(pia: u8[64], mid: u64, has_image: u64), align 16
			path = a0
			t0 = 0
			mem64[stack + frame.has_image] = t0
			a1 = path
			a2 = 0
			a3 = 0
			addr_stack @a4, frame.has_image
			invoke lower_hydro_module
			if r0 == 0 then
				goto .done
			end
			mem64[stack + frame.mid] = r1
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 == sapphire.FMT_OBJECT then
				addr.near @a0, _dl_image
				invoke linkplan.place_object
				r1 = mem64[stack + frame.mid]
				goto .done
			end
			t0 = mem64[stack + frame.has_image]
			if t0 ~= 0 then
				r0 = 1
				r1 = mem64[stack + frame.mid]
				goto .done
			end
			a0 = mem64[stack + frame.mid]
			addr.near @a1, _dl_main
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				r0 = 1
				r1 = mem64[stack + frame.mid]
				goto .done
			end
			a0 = path
			addr.near @a1, _dl_host
			invoke core_decl.resolve_inc_path
			mem64[stack + frame.pia] = r0
			mem64[stack + frame.pia + 8] = path
			t0 = 0
			mem64[stack + frame.pia + 16] = t0
			t0 = 64
			mem64[stack + frame.pia + 24] = t0
			t0 = 0
			mem64[stack + frame.pia + 32] = t0
			addr.near @a0, _dl_host_alias
			mem64[stack + frame.pia + 40] = a0
			t0 = 1
			mem64[stack + frame.pia + 48] = t0
			mem64[stack + frame.pia + 56] = t0
			addr_stack @a0, frame.pia
			invoke core.parse_include_ex
			if r0 == 0 then
				goto .done
			end
			a0 = mem64[stack + frame.mid]
			a1 := r1
			invoke root_entry
		.done:
		end
		ret
	end

_hydro_abis: byte defs.ABI_PORTABLE, defs.ABI_SYSV_X64, defs.ABI_WIN64_X64, defs.ABI_AAPCS64, defs.ABI_WIN64_A64, defs.ABI_DARWIN_A64, defs.ABI_DARWIN_X64
_dl_read: byte "failed to read hydro source", 0
_dl_workspace: byte "could not create Hydro workspace", 0
_dl_frontend: byte "hydro compilation failed", 0
_dl_comma: byte ", ", 0
_dl_region: byte "function must be declared inside a region", 0
_dl_alias: byte "unknown module alias in emit", 0
_dl_emit: byte "unknown region in emit", 0
_dl_import: byte "failed to lower hydro import", 0
_dl_module: byte "could not register hydro module", 0
_dl_host: byte "std/host_exe.asm", 0
_dl_host_alias: byte "host", 0

alias equal_bytes = mod_iface.equal_bytes

contract copy_bytes
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
copy_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let source @ abi.s0, length @ abi.s1, output @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			source = a0
			length = a1
			a0 = length
			a0 += 1
			invoke sys.alloc
			output = r0
			a0 = 0
			while a0 <u length do
				t0 = mem8[source + a0]
				mem8[output + a0] = t0
				a0 += 1
			end
			t0 = 0
			mem8[output + length] = t0
			r0 = output
		end
		ret
	end

contract hydro_node
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
hydro_node:
	do
		let ctx @ abi.arg0, id @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		if id == 0 then
			r0 = 0
			ret
		end
		ctx = mem64[ctx + DirectCtx.hydro_state]
		ctx = mem64[ctx + defs.State.nodes]
		t0 = id
		t0 >>= defs.NODE_PAGE_SHIFT
		ctx = mem64[ctx + t0 * 8]
		id &= defs.NODE_PAGE_MASK
		id <<= 6
		r0 := ctx
		r0 += id
		ret
	end

contract hydro_sym
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
hydro_sym:
	do
		let ctx @ abi.arg0, id @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		if id == 0 then
			r0 = 0
			ret
		end
		ctx = mem64[ctx + DirectCtx.hydro_state]
		ctx = mem64[ctx + defs.State.syms]
		t0 = id
		t0 >>= defs.SYM_PAGE_SHIFT
		ctx = mem64[ctx + t0 * 8]
		id &= defs.SYM_PAGE_MASK
		id <<= 6
		r0 := ctx
		r0 += id
		ret
	end

contract hydro_type
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
hydro_type:
	do
		let ctx @ abi.arg0, id @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		ctx = mem64[ctx + DirectCtx.hydro_state]
		ctx = mem64[ctx + defs.State.types]
		t0 = id
		t0 >>= defs.TYPE_PAGE_SHIFT
		ctx = mem64[ctx + t0 * 8]
		id &= defs.TYPE_PAGE_MASK
		id <<= 5
		r0 := ctx
		r0 += id
		ret
	end

contract create_module
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
create_module:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, caller @ abi.s1, mid @ abi.s2, name @ abi.s3, alias_name @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			path = a0
			caller = a1
			name = 0
			if caller ~= 0 then
				name = mem64[caller + 8]
			end
			if name == 0 then
				a0 = path
				invoke sys.path_module_name
				name = r0
			end
			alias_name = name
			a0 = name
			a1 = path
			invoke core.alloc_unique_mod_name
			name = r0
			mid = mem64[state + sapphire.ST_MOD_LEN]
			t0 = mem64[state + sapphire.ST_MOD_CAP]
			if mid >=u t0 then
				a0 = mem64[state + sapphire.ST_MODS]
				a1 = mid
				a2 = sapphire.MOD_SIZE
				a3 = mid
				a3 += 1
				invoke _grow_arena_array
				mem64[state + sapphire.ST_MODS] = r0
				mem64[state + sapphire.ST_MOD_CAP] = r1
			end
			t0 = mid
			t0 += 1
			mem64[state + sapphire.ST_MOD_LEN] = t0
			a0 = mid
			invoke core.mod_ptr
			mem64[r0 + sapphire.MOD_PATH] = path
			mem64[r0 + sapphire.MOD_NORM] = path
			mem64[r0 + sapphire.MOD_NAME] = name
			t0 = 0
			mem64[r0 + sapphire.MOD_SRC] = t0
			mem64[r0 + sapphire.MOD_ALIASES] = t0
			t0 = 1
			mem64[r0 + sapphire.MOD_IN_STACK] = t0
			t0 = 0
			mem64[r0 + sapphire.MOD_FLAGS] = t0
			if caller == 0 then
				t0 = sapphire.MODF_UNIT
				mem64[r0 + sapphire.MOD_FLAGS] = t0
				a0 = mid
				invoke core.index_unit_mod_name
			else
				a0 = mem64[caller]
				a1 = alias_name
				a2 = mid
				invoke core.bind_mod_alias
				if r0 == 0 then
					mid = -1
				end
			end
			r0 = mid
		end
		ret
	end

contract shader_uses_function
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract shader_decl_uses
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract shader_node_uses
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
// shader_uses_function(ctx, target_sym) -> 1 if a shader calls this helper, directly or transitively.
shader_uses_function:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, target @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = a0
			target = a1
			if target == 0 then
				r0 = 0
				goto .done
			end
			t0 = mem64[ctx + DirectCtx.hydro_state]
			a1 = mem64[t0 + defs.State.root_node]
			a0 = ctx
			invoke hydro_node
			a1 = mem32[r0 + defs.AstNode.a]
			a0 = ctx
			a2 = target
			invoke shader_decl_uses
		.done:
		end
		ret
	end

align 4
shader_decl_uses:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, node @ abi.s1, target @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(current: u64), align 16
			ctx = a0
			node = a1
			target = a2
			while node ~= 0 do
				a0 = ctx
				a1 = node
				invoke hydro_node
				mem64[stack + frame.current] = r0
				t0 = mem32[r0 + defs.AstNode.kind]
				if t0 == defs.NK_SHADER_DECL then
					a1 = mem32[r0 + defs.AstNode.b]
					a0 = ctx
					a2 = target
					invoke shader_node_uses
					if r0 ~= 0 then
						goto .done
					end
				elseif t0 == defs.NK_REGION_DECL then
					goto .children
				elseif t0 == defs.NK_NAMESPACE then
				.children:
					t0 = mem64[stack + frame.current]
					a1 = mem32[t0 + defs.AstNode.a]
					a0 = ctx
					a2 = target
					invoke shader_decl_uses
					if r0 ~= 0 then
						goto .done
					end
				elseif t0 == defs.NK_CONST_IF then
					t0 = mem64[stack + frame.current]
					a1 = mem64[t0 + defs.AstNode.val]
					if a1 == 1 then
						a1 = mem32[t0 + defs.AstNode.b]
					elseif a1 == 2 then
						a1 = mem32[t0 + defs.AstNode.c]
					else
						a1 = 0
					end
					a0 = ctx
					a2 = target
					invoke shader_decl_uses
					if r0 ~= 0 then
						goto .done
					end
				end
				t0 = mem64[stack + frame.current]
				node = mem32[t0 + defs.AstNode.next]
			end
			r0 = 0
		.done:
		end
		ret
	end

align 4
shader_node_uses:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, node @ abi.s1, target @ abi.s2, kind @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(current: u64), align 16
			ctx = a0
			node = a1
			target = a2
			while node ~= 0 do
				a0 = ctx
				a1 = node
				invoke hydro_node
				mem64[stack + frame.current] = r0
				kind = mem32[r0 + defs.AstNode.kind]
				if kind == defs.NK_CALL then
					t0 = mem32[r0 + defs.AstNode.d]
					if t0 == target then
						r0 = 1
						goto .done
					end
					a1 = mem64[r0 + defs.AstNode.val]
					if a1 ~= 0 then
						a0 = ctx
						a2 = target
						invoke shader_node_uses
						if r0 ~= 0 then
							goto .done
						end
					end
				end
				t0 = mem64[stack + frame.current]
				if kind == defs.NK_FLOAT_LIT then
					goto .next
				end
				a1 = mem32[t0 + defs.AstNode.a]
				if a1 ~= 0 then
					a0 = ctx
					a2 = target
					invoke shader_node_uses
					if r0 ~= 0 then
						goto .done
					end
				end
				t0 = mem64[stack + frame.current]
				a1 = mem32[t0 + defs.AstNode.b]
				if a1 ~= 0 then
					a0 = ctx
					a2 = target
					invoke shader_node_uses
					if r0 ~= 0 then
						goto .done
					end
				end
				if kind == defs.NK_CALL then
					goto .next
				elseif kind == defs.NK_METHOD_CALL then
					goto .next
				end
				t0 = mem64[stack + frame.current]
				a1 = mem32[t0 + defs.AstNode.c]
				if a1 ~= 0 then
					a0 = ctx
					a2 = target
					invoke shader_node_uses
					if r0 ~= 0 then
						goto .done
					end
				end
			.next:
				t0 = mem64[stack + frame.current]
				node = mem32[t0 + defs.AstNode.next]
			end
			r0 = 0
		.done:
		end
		ret
	end

contract parse_handwritten_asm_slice
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
parse_handwritten_asm_slice:
	do
		let a4 @ abi.arg4
		a4 = 0
		tail_invoke _parse_handwritten_asm_impl
	end

contract parse_handwritten_asm_top
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
parse_handwritten_asm_top:
	do
		let a0 @ abi.arg0, a4 @ abi.arg4
		a4 = a0
		a4 += DirectCtx.cond_buf
		tail_invoke _parse_handwritten_asm_impl
	end

contract _parse_handwritten_asm_impl
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_parse_handwritten_asm_impl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, source @ abi.s1, length @ abi.s2, line @ abi.s3, cond_state @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(first_annotation: u64, first_prove: u64), align 16
			t0 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
			mem64[stack + frame.first_annotation] = t0
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			mem64[stack + frame.first_prove] = t0
			ctx = a0
			source = a1
			length = a2
			line = a3
			cond_state = a4
			a0 = mem64[ctx + DirectCtx.src_path]
			a1 = source
			a2 = length
			invoke lexer.lex_source
			t0 = r0
			a3 = r1
			a2 = t0
			if line >u 1 then
				a0 = 0
				while a0 <u a3 do
					a1 = a0
					t0 = sapphire.TK_SIZE
					a1 *= t0
					a1 += a2
					t0 = mem64[a1 + sapphire.TK_LINE]
					t0 += line
					t0 -= 1
					mem64[a1 + sapphire.TK_LINE] = t0
					a0 += 1
				end
				// The lexer records advisor annotations separately from tokens.
				a0 = mem64[stack + frame.first_annotation]
				a4 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
				while a0 <u a4 do
					a1 = sapphire.AI_IGN_SIZE
					a1 *= a0
					t0 = mem64[state + sapphire.ST_ADV_IGNORES]
					a1 += t0
					t0 = mem64[a1 + sapphire.AI_IGN_LINE]
					t0 += line
					t0 -= 1
					mem64[a1 + sapphire.AI_IGN_LINE] = t0
					a0 += 1
				end
				// Shift prove annotations recorded by lex_source by line - 1.
				a0 = mem64[stack + frame.first_prove]
				a4 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
				while a0 <u a4 do
					a1 = sapphire.PAN_SIZE
					a1 *= a0
					t0 = mem64[state + sapphire.ST_PROVE_ANNOTS]
					a1 += t0
					t0 = mem64[a1 + sapphire.PAN_LINE]
					t0 += line
					t0 -= 1
					mem64[a1 + sapphire.PAN_LINE] = t0
					a0 += 1
				end
			end
			a0 = mem64[ctx + DirectCtx.mod_idx]
			a1 = 64
			a4 = cond_state
			if cond_state ~= 0 then
				a5 = core.PFT_MODE_SLICE
			else
				a5 = 0
			end
			t0 = sapphire.SRC_ORIGIN_HANDWRITTEN
			mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = t0
			invoke core.parse_file_tokens
			t0 = sapphire.SRC_ORIGIN_DIRECT_TYPED
			mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = t0
			r0 = 1
		end
		ret
	end

_clean: byte "clean_fragment", 0
_uncached: byte "not_cacheable", 0
_disabled: byte "cache_disabled", 0

contract _estimate_fn_work
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_estimate_fn_work:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let context @ abi.s0, work @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			context = a0
			invoke hydro_node
			a1 = mem32[r0 + defs.AstNode.c]
			a0 = context
			invoke hydro_node
			a1 = mem32[r0 + defs.AstNode.a]
			work = 1
			while a1 ~= 0 do
				a0 = context
				invoke hydro_node
				work += 1
				a1 = mem32[r0 + defs.AstNode.next]
			end
			r0 = work
		end
		ret
	end

contract _fragment_edges
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_fragment_edges:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0
		let context @ abi.s0, line @ abi.s1, entry @ abi.s2, left @ abi.s3, data @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			context = a1
			line = a2
			entry = mem64[a0 + st.LoadedFrag.fixups]
			left = mem64[a0 + st.LoadedFrag.fixup_len]
			while left ~= 0 do
				a0 = sapphire.DI_SIZE
				invoke sys.alloc
				data = r0
				t0 = 0
				mem64[data + sapphire.DI_KIND] = t0
				mem64[data + sapphire.DI_LINE] = line
				a0 = sapphire.EXPR_SYM
				a1 = line
				a2 = mem64[context + DirectCtx.src_path]
				invoke expr.make_node
				t0 = mem64[entry + st.FragFixup.sym_name]
				mem64[r0 + sapphire.EX_B] = t0
				mem64[data + sapphire.DI_PTR] = r0
				a0 = sapphire.STMT_DATA
				a1 = mem64[context + DirectCtx.src_path]
				a2 = line
				a3 = mem64[entry + st.FragFixup.sym_mod]
				a4 = mem64[context + DirectCtx.scope_id]
				a5 = 64
				invoke core.add_stmt
				t0 = 0
				mem64[r0 + sapphire.SN_ARG1] = t0
				mem64[r0 + sapphire.SN_ARG2] = data
				t0 = 1
				mem64[r0 + sapphire.SN_ARG3] = t0
				entry += st.FragFixup.SIZE
				left -= 1
			end
		end
		ret
	end

contract _reuse
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_reuse:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let context @ abi.s0, line @ abi.s1, frag @ abi.s2, name @ abi.s3, scope @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(label_args: u64[7], errors: u64), align 16
			context = a0
			line = a1
			frag = a2
			name = a3
			scope = mem64[context + DirectCtx.ext_ctx]
			scope = mem64[scope + ext.EC_SCOPE_PTR]
			t0 = mem64[frag + st.LoadedFrag.align_pow2]
			if t0 >u 1 then
				a0 = sapphire.STMT_ALIGN
				a1 = mem64[context + DirectCtx.src_path]
				a2 = line
				a3 = mem64[context + DirectCtx.mod_idx]
				a4 = mem64[scope]
				a5 = 64
				invoke core.add_stmt
				t0 = mem64[frag + st.LoadedFrag.align_pow2]
				mem64[r0 + sapphire.SN_ARG1] = t0
				t0 = mem64[frag + st.LoadedFrag.align_fill]
				mem64[r0 + sapphire.SN_ARG2] = t0
			end
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			mem64[stack + frame.errors] = t0
			addr_stack @a0, frame.label_args
			mem64[a0 + core.DULA_NAME] = name
			t0 = 0
			mem64[a0 + core.DULA_IS_LOCAL] = t0
			t0 = mem64[context + DirectCtx.mod_idx]
			mem64[a0 + core.DULA_MOD] = t0
			mem64[a0 + core.DULA_SCOPE_PTR] = scope
			t0 = 64
			mem64[a0 + core.DULA_BITS] = t0
			t0 = mem64[context + DirectCtx.src_path]
			mem64[a0 + core.DULA_FILE] = t0
			mem64[a0 + core.DULA_LINE] = line
			invoke core.define_user_label
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			t1 = mem64[stack + frame.errors]
			if t0 ~= t1 then
				r0 = 0
				goto .done
			end
			a0 = sapphire.STMT_FRAG
			a1 = mem64[context + DirectCtx.src_path]
			a2 = line
			a3 = mem64[context + DirectCtx.mod_idx]
			a4 = mem64[scope]
			mem64[context + DirectCtx.scope_id] = a4
			a5 = 64
			invoke core.add_stmt
			mem64[r0 + sapphire.SN_ARG1] = frag
			t0 = mem64[frag + st.LoadedFrag.code_len]
			mem64[r0 + sapphire.SN_SIZE_B] = t0
			// Expose symbolic edges to the existing region planner and chunk GC.
			// Zero-width data is reference-only and does not enter the image.
			a0 = frag
			a1 = context
			a2 = line
			invoke _fragment_edges
			invoke _new_plan
			mem64[r0 + ir_builder.IrPlannedCost.sym_name] = name
			t0 = mem64[context + DirectCtx.mod_idx]
			mem64[r0 + ir_builder.IrPlannedCost.mod_idx] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_stack]
			mem64[r0 + ir_builder.IrPlannedCost.planned_stack] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_spills]
			mem64[r0 + ir_builder.IrPlannedCost.planned_spills] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_calls]
			mem64[r0 + ir_builder.IrPlannedCost.planned_calls] = t0
			t0 = mem64[frag + st.LoadedFrag.cost_flags]
			mem16[r0 + ir_builder.IrPlannedCost.flags] = t0:32
			t0 >>= 16
			mem64[r0 + ir_builder.IrPlannedCost.planned_saves] = t0
			t0 = mem64[state + sapphire.ST_CACHE_FRAG_HITS]
			t0 += 1
			mem64[state + sapphire.ST_CACHE_FRAG_HITS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_REUSED_FNS]
			t0 += 1
			mem64[state + sapphire.ST_CACHE_REUSED_FNS] = t0
			a0 = name
			a1 = mem64[context + DirectCtx.mod_idx]
			a2 = sapphire.CFN_ACT_REUSED
			addr.near @a3, _clean
			invoke frag_cache.record_fn_event
			r0 = 1
			.done:
		end
		ret
	end

contract _lower_or_reuse
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_lower_or_reuse:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let context @ abi.s0, index @ abi.s1, capture @ abi.s2, node @ abi.s3, slot @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(value: st.FragCapture, body: direct_expr.Function, pool: u64), align 16
			context = a0
			index = a1
			invoke hydro_node
			node = r0
			addr_stack @capture, frame.value
			t0 = 0
			t1 = 0
			while t0 <u st.FragCapture.SIZE do
				mem64[capture + t0] = t1
				t0 += 8
			end
			a0 = context
			a1 = mem32[node + defs.AstNode.d]
			mem64[context + DirectCtx.cur_fn_sym] = a1
			invoke hydro_sym
			a1 = r0
			addr_stack @a0, frame.body
			t0 = mem64[context + DirectCtx.hydro_state]
			mem64[a0 + direct_expr.Function.hydro] = t0
			invoke direct_expr.function_name
			mem64[capture + st.FragCapture.sym_name] = r0
			t0 = mem64[context + DirectCtx.mod_idx]
			mem64[capture + st.FragCapture.mod_idx] = t0
			t0 = 1
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				t0 = 4
			end
			mem64[capture + st.FragCapture.align_pow2] = t0
			addr.near @t0, _uncached
			mem64[capture + st.FragCapture.reason] = t0
			t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
			t0 &= sapphire.CACHEF_DISABLED
			if t0 ~= 0 then
				addr.near @t0, _disabled
				mem64[capture + st.FragCapture.reason] = t0
				goto .skip
			end
			a0 = context
			a1 = index
			a2 = capture
			invoke frag_cache.compute_fn_identities
			if r0 == 0 then
				goto .skip
			end
			// CFG analysis, machine inlining and object output need the operand graph.
			t0 = mem64[state + sapphire.ST_COLLECT_ADV]
			t1 = mem64[state + sapphire.ST_SHOW_EXPAND]
			t0 |= t1
			t1 = mem64[state + sapphire.ST_LIST_PATH]
			t0 |= t1
			if t0 ~= 0 then
				goto .skip
			end
			t0 = mem64[state + sapphire.ST_OPT_LEVEL]
			if t0 >=u sapphire.OPT_LVL_MAX then
				goto .skip
			end
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 == sapphire.FMT_OBJECT then
				goto .skip
			end
			t0 = 1
			mem64[capture + st.FragCapture.cacheable] = t0
			a0 = capture
			invoke frag_cache.try_load_frag
			if r0 ~= 0 then
				a2 = r0
				a0 = context
				a1 = mem32[node + defs.AstNode.line]
				a3 = mem64[capture + st.FragCapture.sym_name]
				invoke _reuse
				goto .done
			end
			goto .miss
			.skip:
			t0 = 0
			mem64[capture + st.FragCapture.cacheable] = t0
			.miss:
			t0 = mem64[state + sapphire.ST_CACHE_FRAG_MISSES]
			t0 += 1
			mem64[state + sapphire.ST_CACHE_FRAG_MISSES] = t0
			t0 = mem64[state + sapphire.ST_CACHE_LOWERED_FNS]
			t0 += 1
			mem64[state + sapphire.ST_CACHE_LOWERED_FNS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_ENCODED_FNS]
			t0 += 1
			mem64[state + sapphire.ST_CACHE_ENCODED_FNS] = t0
			t0 = mem64[state + sapphire.ST_CACHE_REBUILT_FNS]
			t0 += 1
			mem64[state + sapphire.ST_CACHE_REBUILT_FNS] = t0
			a0 = mem64[capture + st.FragCapture.sym_name]
			a1 = mem64[capture + st.FragCapture.mod_idx]
			a2 = sapphire.CFN_ACT_LOWERED
			a3 = mem64[capture + st.FragCapture.reason]
			invoke frag_cache.record_fn_event
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				a0 = sapphire.STMT_ALIGN
				a1 = mem64[context + DirectCtx.src_path]
				a2 = mem32[node + defs.AstNode.line]
				a3 = mem64[context + DirectCtx.mod_idx]
				a4 = mem64[context + DirectCtx.scope_id]
				a5 = 64
				invoke core.add_stmt
				t0 = 4
				mem64[r0 + sapphire.SN_ARG1] = t0
				t0 = 0
				mem64[r0 + sapphire.SN_ARG2] = t0
			end
			invoke core.cur_stmt_count
			mem64[capture + st.FragCapture.start_stmt] = r0
			t0 = mem64[state + sapphire.ST_IR_PLAN_LEN]
			mem64[capture + st.FragCapture.plan_idx] = t0
			t0 = mem64[context + DirectCtx.str_pool_id]
			mem64[stack + frame.pool] = t0
			a0 = context
			a1 = index
			invoke direct_stmt.lower_func
			if r0 == 0 then
				goto .done
			end
			invoke core.cur_stmt_count
			mem64[capture + st.FragCapture.end_stmt] = r0
			t0 = mem64[context + DirectCtx.scope_id]
			mem64[capture + st.FragCapture.fn_sym_idx] = t0
			// A loaded body cannot recreate separately emitted string literals.
			t0 = mem64[context + DirectCtx.str_pool_id]
			t1 = mem64[stack + frame.pool]
			if t0 ~= t1 then
				t0 = 0
				mem64[capture + st.FragCapture.cacheable] = t0
			end
			// No span consumer: neither cache publication nor parallel encoding.
			t0 = mem64[state + sapphire.ST_JOBS]
			if t0 <=u 1 then
				t0 = mem64[capture + st.FragCapture.cacheable]
				if t0 == 0 then
					r0 = 1
					goto .done
				end
			end
			slot = mem64[state + sapphire.ST_FRAG_CAP_LEN]
			t0 = mem64[state + sapphire.ST_FRAG_CAP_CAP]
			if slot >=u t0 then
				a0 = mem64[state + sapphire.ST_FRAG_CAPS]
				a1 = slot
				a2 = st.FragCapture.SIZE
				a3 = slot
				a3 += 1
				invoke _grow_arena_array
				mem64[state + sapphire.ST_FRAG_CAPS] = r0
				mem64[state + sapphire.ST_FRAG_CAP_CAP] = r1
			end
			a0 = mem64[capture + st.FragCapture.start_stmt]
			invoke core.cur_stmt_ptr
			node = r0
			a0 = context
			a1 = index
			invoke _estimate_fn_work
			mem64[node + sapphire.SN_ARG3] = r0
			t0 = slot
			t0 += 1
			mem64[node + sapphire.SN_ARG2] = t0
			mem64[state + sapphire.ST_FRAG_CAP_LEN] = t0
			t0 = st.FragCapture.SIZE
			slot *= t0
			t0 = mem64[state + sapphire.ST_FRAG_CAPS]
			slot += t0
			t0 = 0
			while t0 <u st.FragCapture.SIZE do
				t1 = mem64[capture + t0]
				mem64[slot + t0] = t1
				t0 += 8
			end
			r0 = 1
			.done:
		end
		ret
	end

// Region indices are not image indices. Match the surviving entry label after
// region expansion and relaxation, then pass only immutable spans to workers.
struct FnSpan, layout=c
	capture: ptr
	first: ptr
	limit: ptr
	length: u64
	bytes: ptr
	fragment: ptr
end

contract _encode_fn
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_encode_fn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let item @ abi.s0, limit @ abi.s1, span @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			// Each reused worker reports only this span's diagnostics.
			t0 = 0
			mem64[state + sapphire.ST_ERR_COUNT] = t0
			mem64[state + sapphire.ST_LAST_ERR_MSG] = t0
			span = FnSpan.SIZE
			span *= a0
			span += a1
			item = mem64[span + FnSpan.first]
			limit = mem64[span + FnSpan.limit]
			while item <u limit do
				t0 = mem32[item + sapphire.SN_KIND]
				if t0 == sapphire.STMT_INSN then
					t0 = smem32[item + sapphire.SN_FRAME_ID]
					mem64[state + sapphire.ST_EVAL_FRAME] = t0
					t0 = mem64[item + sapphire.SN_SRC_REG]
					mem64[state + sapphire.ST_EVAL_REGION] = t0
					a0 = item
					t0 = mem64[state + sapphire.ST_ARCH]
					if t0 == sapphire.ARCH_AARCH64 then
						invoke a64_enc.encode_stmt
					else
						a1 = 1
						invoke x86_enc.encode_stmt
					end
				elseif t0 ~= sapphire.STMT_LABEL then
					if t0 ~= sapphire.STMT_ANCHOR then
						goto .serial
					end
				end
				item += sapphire.SN_SIZE
			end
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			t1 = mem64[span + FnSpan.length]
			if t0 ~= t1 then
				goto .serial
			end
			r0 = mem64[state + sapphire.ST_ERR_COUNT]
			goto .done
			.serial:
			r0 = -1
			.done:
		end
		ret
	end

contract schedule_functions
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
schedule_functions:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let spans @ abi.s0, count @ abi.s1, item @ abi.s2, cursor @ abi.s3, weights @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(jobs: u64[5], quiet: u64, last: ptr, errors: u64), align 16
			spans = 0
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 == 0 then
				goto .done
			end
			count = mem64[state + sapphire.ST_FRAG_CAP_LEN]
			if count == 0 then
				goto .done
			end
			t0 = mem64[state + sapphire.ST_OPT_LEVEL]
			if t0 >=u sapphire.OPT_LVL_MAX then
				goto .done
			end
			a0 = FnSpan.SIZE
			a0 *= count
			a0 += FnSpan.SIZE
			invoke sys.alloc
			spans = r0
			cursor = r0
			a0 = count
			a0 <<= 5
			invoke sys.alloc
			weights = r0
			count <<= 3
			r0 += count
			addr_stack @a3, frame.jobs
			mem64[a3 + parallel.Jobs.codes] = r0
			r0 += count
			mem64[a3 + parallel.Jobs.buffers] = r0
			r0 += count
			mem64[a3 + parallel.Jobs.lengths] = r0
			count = 0
			item = mem64[state + sapphire.ST_STMTS]
			a5 = mem64[state + sapphire.ST_STMT_LEN]
			t0 = sapphire.SN_SIZE
			a5 *= t0
			a5 += item
			while item <u a5 do
				t0 = mem32[item + sapphire.SN_KIND]
				if t0 ~= sapphire.STMT_LABEL then
					goto .next
				end
				a0 = mem64[item + sapphire.SN_ARG2]
				a0 -= 1
				t0 = mem64[state + sapphire.ST_FRAG_CAP_LEN]
				if a0 >=u t0 then
					goto .next
				end
				if count >=u t0 then
					break
				end
				t0 = st.FragCapture.SIZE
				a0 *= t0
				t0 = mem64[state + sapphire.ST_FRAG_CAPS]
				a0 += t0
				t0 = mem64[a0 + st.FragCapture.fn_sym_idx]
				t1 = mem64[item + sapphire.SN_ARG1]
				if t0 ~= t1 then
					goto .next
				end
				a1 = mem64[a0 + st.FragCapture.end_stmt]
				t0 = mem64[a0 + st.FragCapture.start_stmt]
				a1 -= t0
				t0 = mem64[item + sapphire.SN_ARG3]
				t0 += a1
				mem64[weights + count * 8] = t0
				t0 = sapphire.SN_SIZE
				a1 *= t0
				a1 += item
				if a1 >u a5 then
					goto .next
				end
				mem64[cursor + FnSpan.capture] = a0
				mem64[cursor + FnSpan.first] = item
				mem64[cursor + FnSpan.limit] = a1
				a2 = a1
				a2 -= sapphire.SN_SIZE
				t0 = mem64[a2 + sapphire.SN_OFFSET]
				t1 = mem64[a2 + sapphire.SN_SIZE_B]
				t0 += t1
				t1 = mem64[item + sapphire.SN_OFFSET]
				t0 -= t1
				mem64[cursor + FnSpan.length] = t0
				t0 = 0
				mem64[cursor + FnSpan.bytes] = t0
				mem64[cursor + FnSpan.fragment] = t0
				cursor += FnSpan.SIZE
				count += 1
				item = a1
				continue
				.next:
				item += sapphire.SN_SIZE
			end
			t0 = 0
			mem64[cursor + FnSpan.first] = t0
			if count <u 2 then
				goto .done
			end
			a1 = mem64[state + sapphire.ST_JOBS]
			if a1 <=u 1 then
				goto .done
			end
			// A second fork batch for final encoding costs more than it saves
			// after parallel planning. Keep the spans for fragment publication.
			t0 = mem64[state + sapphire.ST_PARALLEL_LOWERED_FNS]
			if t0 ~= 0 then
				goto .done
			end
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			mem64[stack + frame.errors] = t0
			t0 = mem64[state + sapphire.ST_DIAG_QUIET]
			mem64[stack + frame.quiet] = t0
			t0 = mem64[state + sapphire.ST_LAST_ERR_MSG]
			mem64[stack + frame.last] = t0
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			addr_stack @a3, frame.jobs
			addr.near @t0, _encode_fn
			mem64[a3 + parallel.Jobs.worker] = t0
			mem64[a3 + parallel.Jobs.context] = spans
			a0 = count
			a2 = mem64[state + sapphire.ST_CACHE_FLAGS]
			a4 = weights
			a5 = 32
			invoke parallel.run_jobs_weighted
			t0 = mem64[stack + frame.quiet]
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			t0 = mem64[stack + frame.last]
			mem64[state + sapphire.ST_LAST_ERR_MSG] = t0
			t0 = mem64[stack + frame.errors]
			mem64[state + sapphire.ST_ERR_COUNT] = t0
			t0 = 0
			mem64[state + sapphire.ST_EVAL_FRAME] = t0
			cursor = spans
			item = 0
			a0 = mem64[stack + frame.jobs + parallel.Jobs.codes]
			a1 = mem64[stack + frame.jobs + parallel.Jobs.buffers]
			while item <u count do
				t0 = mem64[a0 + item * 8]
				if t0 == 0 then
					t0 = mem64[a1 + item * 8]
					mem64[cursor + FnSpan.bytes] = t0
				end
				item += 1
				cursor += FnSpan.SIZE
			end
			.done:
			r0 = spans
		end
		ret
	end

contract _collect_functions
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// _collect_functions(arg0=DirectCtx*, arg1=declaration root, arg2=Plans*)
// Mirrors lower_declarations nesting. Bodies skipped there leave unused plans.
_collect_functions:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, plans @ abi.s1, node @ abi.s2, item @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			plans = a2
			invoke hydro_node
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
			while node ~= 0 do
				a0 = ctx
				a1 = node
				invoke hydro_node
				item = r0
				t0 = mem32[item + defs.AstNode.kind]
				if t0 == defs.NK_FUNC_DECL then
					t0 = mem32[item + defs.AstNode.c]
					if t0 ~= 0 then
						t0 = mem64[plans + Plans.count]
						t1 = mem64[plans + Plans.capacity]
						if t0 == t1 then
							a0 = mem64[plans + Plans.nodes]
							a1 = t0
							a2 = 8
							a3 = t0
							a3 += 1
							invoke _grow_arena_array
							mem64[plans + Plans.nodes] = r0
							mem64[plans + Plans.capacity] = r1
							t0 = mem64[plans + Plans.count]
						end
						t1 = mem64[plans + Plans.nodes]
						mem64[t1 + t0 * 8] = node
						t0 += 1
						mem64[plans + Plans.count] = t0
					end
				elseif t0 == defs.NK_REGION_DECL then
					goto .nested
				elseif t0 == defs.NK_NAMESPACE then
					goto .nested
				elseif t0 == defs.NK_CONST_IF then
					.nested:
					a0 = ctx
					a1 = node
					a2 = plans
					invoke _collect_functions
				end
				node = mem32[item + defs.AstNode.next]
			end
		end
		ret
	end

// Estimate launch cost in top-level statements plus one unit per function.
PLAN_MIN_WORK = 4096

contract plan_functions
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// plan_functions(arg0=DirectCtx*)
// Workers build, verify and allocate each body from the same frontend state.
// Failed or undispatched jobs are planned again by the parent in source order.
plan_functions:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, plans @ abi.s1, count @ abi.s2, weights @ abi.s3, index @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(jobs: u64[5], quiet: u64, last: ptr, errors: u64), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 == 0 then
				goto .done
			end
			t0 = mem64[state + sapphire.ST_JOBS]
			if t0 <=u 1 then
				goto .done
			end
			a0 = Plans.SIZE
			invoke sys.alloc
			plans = r0
			t0 = 0
			t1 = 0
			while t0 <u Plans.SIZE do
				mem64[plans + t0] = t1
				t0 += 8
			end
			mem64[plans + Plans.context] = ctx
			a0 = ctx
			a1 = mem64[ctx + DirectCtx.root_node]
			a2 = plans
			invoke _collect_functions
			count = mem64[plans + Plans.count]
			if count <u 2 then
				goto .done
			end
			a0 = count
			a0 <<= 5
			invoke sys.alloc
			weights = r0
			t0 = count
			t0 <<= 3
			r0 += t0
			mem64[plans + Plans.codes] = r0
			mem64[stack + frame.jobs + parallel.Jobs.codes] = r0
			r0 += t0
			mem64[plans + Plans.buffers] = r0
			mem64[stack + frame.jobs + parallel.Jobs.buffers] = r0
			r0 += t0
			mem64[plans + Plans.lengths] = r0
			mem64[stack + frame.jobs + parallel.Jobs.lengths] = r0
			index = 0
			while index <u count do
				t0 = mem64[plans + Plans.nodes]
				a1 = mem64[t0 + index * 8]
				a0 = ctx
				invoke _estimate_fn_work
				mem64[weights + index * 8] = r0
				index += 1
			end
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			mem64[stack + frame.errors] = t0
			t0 = mem64[state + sapphire.ST_DIAG_QUIET]
			mem64[stack + frame.quiet] = t0
			t0 = mem64[state + sapphire.ST_LAST_ERR_MSG]
			mem64[stack + frame.last] = t0
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			addr_stack @a3, frame.jobs
			addr.near @t0, direct_stmt.plan_job
			mem64[a3 + parallel.Jobs.worker] = t0
			mem64[a3 + parallel.Jobs.context] = plans
			a0 = count
			a1 = mem64[state + sapphire.ST_JOBS]
			a2 = mem64[state + sapphire.ST_CACHE_FLAGS]
			a4 = weights
			a5 = PLAN_MIN_WORK
			invoke parallel.run_jobs_weighted
			t0 = mem64[stack + frame.quiet]
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			t0 = mem64[stack + frame.last]
			mem64[state + sapphire.ST_LAST_ERR_MSG] = t0
			t0 = mem64[stack + frame.errors]
			mem64[state + sapphire.ST_ERR_COUNT] = t0
			mem64[ctx + DirectCtx.plans] = plans
			.done:
		end
		ret
	end

contract lower_declarations
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
lower_declarations:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, node @ abi.s1, kind @ abi.s2, machine @ abi.s3, saved @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ext: u8[232], scope: u64, err: u64, args: u8[64], current: u64, region: u64, old_ext: u64), align 16
			ctx = a0
			saved = mem64[state + sapphire.ST_CUR_MOD]
			t0 = mem64[ctx + DirectCtx.mod_idx]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			mem64[stack + frame.err] = t0
			t0 = mem64[ctx + DirectCtx.ext_ctx]
			mem64[stack + frame.old_ext] = t0
			addr_stack @machine, frame.ext
			mem64[ctx + DirectCtx.ext_ctx] = machine
			t0 = mem64[ctx + DirectCtx.mod_idx]
			mem64[machine + ext.EC_MOD] = t0
			t0 = mem64[ctx + DirectCtx.src_path]
			mem64[machine + ext.EC_FILE] = t0
			t0 = 64
			mem64[machine + ext.EC_BITS] = t0
			t0 = -1
			mem64[stack + frame.scope] = t0
			addr_stack @t0, frame.scope
			mem64[machine + ext.EC_SCOPE_PTR] = t0
			t0 = 1
			mem64[machine + ext.EC_PORTABLE] = t0
			t0 = 0
			mem64[machine + ext.EC_W32] = t0
			mem64[machine + ext.EC_ALIAS_REFS] = t0
			mem64[machine + ext.EC_ALIAS_FIRST] = t0
			mem64[machine + ext.EC_ALIAS_LEN] = t0
			mem64[machine + ext.EC_LOOP_LEN] = t0
			mem64[machine + ext.EC_MARK_LEN] = t0
			mem64[machine + ext.EC_LAST_TERM] = t0
			t0 = mem64[ctx + DirectCtx.root_node]
			a0 = ctx
			a1 = t0
			invoke hydro_node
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
				goto .ok
			end
			mem64[stack + frame.current] = node
			a0 = ctx
			a1 = node
			invoke hydro_node
			node = r0
			kind = mem32[node + defs.AstNode.kind]
			if kind ~= defs.NK_RAW_ASM then
				t0 = mem64[ctx + DirectCtx.cond_len]
				if t0 ~= 0 then
					t0 -= 1
					t1 = core.CF_SIZE
					t0 *= t1
					t1 = mem64[ctx + DirectCtx.cond_buf]
					t0 += t1
					t0 = mem64[t0 + core.CF_CACT]
					if t0 == 0 then
						goto .next
					end
				end
			end
			if kind == defs.NK_MOD_VERSION then
				a0 = mem64[ctx + DirectCtx.mod_idx]
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_FLAGS]
				t0 &= sapphire.MODF_UNIT
				t0 |= sapphire.MODF_HAS_VER
				// Hydro packs major first (with has_ver in bit 48); Module.flags stores major in bits 16..31.
				t1 = mem64[node + defs.AstNode.val]
				a1 = t1
				a1 >>= 32
				a1 &= 0xffff
				a1 <<= 16
				t0 |= a1
				a1 = t1
				a1 >>= 16
				a1 &= 0xffff
				a1 <<= 32
				t0 |= a1
				t1 <<= 48
				t0 |= t1
				mem64[r0 + sapphire.MOD_FLAGS] = t0
			elseif kind == defs.NK_IMPORT_DECL then
				a0 = mem64[node + defs.AstNode.ptr]
				a1 = mem64[node + defs.AstNode.len]
				invoke copy_bytes
				mem64[stack + frame.args] = r0
				a1 = r0
				a0 = mem64[ctx + DirectCtx.src_path]
				invoke core_decl.resolve_inc_path
				mem64[stack + frame.args] = r0
				t0 = mem64[ctx + DirectCtx.src_path]
				mem64[stack + frame.args + 8] = t0
				t0 = mem32[node + defs.AstNode.line]
				mem64[stack + frame.args + 16] = t0
				t0 = 64
				mem64[stack + frame.args + 24] = t0
				t0 = 0
				mem64[stack + frame.args + 32] = t0
				t0 = mem32[node + defs.AstNode.a]
				if t0 ~= 0 then
					a0 = ctx
					a1 = t0
					invoke hydro_node
					a1 = mem64[r0 + defs.AstNode.len]
					a0 = mem64[r0 + defs.AstNode.ptr]
					invoke copy_bytes
				end
				mem64[stack + frame.args + 40] = r0
				t0 = 1
				mem64[stack + frame.args + 48] = t0
				mem64[stack + frame.args + 56] = t0
				addr_stack @a0, frame.args
				invoke core.parse_include_ex
				if r0 == 0 then
					t0 = mem64[state + sapphire.ST_ERR_COUNT]
					t1 = mem64[stack + frame.err]
					if t0 == t1 then
						a0 = mem64[ctx + DirectCtx.src_path]
						a1 = mem32[node + defs.AstNode.line]
						addr.near @a2, _dl_import
						invoke sys.diag_err
					end
					goto .bad
				end
				// Re-export aliases for `export from` (op==1) and `export import` (op==0)
				t0 = mem32[node + defs.AstNode.flags]
				t0 &= defs.NFLG_EXPORT
				if t0 ~= 0 then
					a0 = mem64[ctx + DirectCtx.mod_idx]
					a1 = mem64[stack + frame.args + 40]
					invoke core.find_mod_alias
					if r0 >=s 0 then
						t0 = mem32[node + defs.AstNode.op]
						if t0 == 1 then
							t0 = mem32[node + defs.AstNode.b]
							mem64[stack + frame.args + 8] = t0 // cur item nid
						.reexp_loop:
							t0 = mem64[stack + frame.args + 8]
							if t0 ~= 0 then
								a0 = ctx
								a1 = t0
								invoke hydro_node
								mem64[stack + frame.args + 16] = r0 // item AstNode*
								t1 = mem32[r0 + defs.AstNode.next]
								mem64[stack + frame.args + 8] = t1
								a1 = mem32[r0 + defs.AstNode.d]
								if a1 ~= 0 then
									a0 = ctx
									a2 = mem64[stack + frame.args + 40]
									a3 = 0
									a4 = mem64[stack + frame.args + 16]
									invoke _lower_reexport_member
								end
								goto .reexp_loop
							end
						else
							a1 = mem32[node + defs.AstNode.d]
							if a1 ~= 0 then
								a0 = ctx
								a2 = mem64[stack + frame.args + 40]
								a3 = 1
								a4 = node
								invoke _lower_reexport_member
							end
						end
					end
				end
			elseif kind == defs.NK_CONST_DECL then
				a0 = mem64[node + defs.AstNode.ptr]
				a1 = mem64[node + defs.AstNode.len]
				invoke copy_bytes
				mem64[stack + frame.args] = r0
				t0 = mem32[node + defs.AstNode.op]
				if t0 ~= 0 then
					// The Hydro arena is released before Sapphire lays out the image.
					a0 = mem64[node + defs.AstNode.val]
					a1 = mem32[node + defs.AstNode.c]
					invoke copy_bytes
					a2 = r0
					a0 = ctx
					a1 = mem64[stack + frame.args]
					a3 = mem32[node + defs.AstNode.c]
					a4 = 1
					a5 = 16
					invoke rodata_data
					goto .next
				end
				a0 = ctx
				a1 = mem32[node + defs.AstNode.d]
				invoke hydro_sym
				t0 = mem64[r0 + defs.Sym.val]
				mem64[stack + frame.args + 8] = t0
				t0 = mem32[r0 + defs.Sym.type_id]
				mem64[stack + frame.args + 16] = t0
				a0 = sapphire.SYM_CONST
				a1 = mem64[stack + frame.args]
				a2 = mem64[ctx + DirectCtx.mod_idx]
				a3 = -1
				a4 = mem64[ctx + DirectCtx.src_path]
				a5 = mem32[node + defs.AstNode.line]
				invoke core.add_sym
				a0 := r0
				invoke core.sym_ptr
				mem64[stack + frame.args] = r0
				a0 = mem64[stack + frame.args + 8]
				a1 = 0
				t0 = mem64[stack + frame.args + 16]
				if t0 == defs.TY_ID_ISIZE then
					t0 = defs.TY_ID_I64
				end
				if t0 >=u defs.TY_ID_I8 then
					if t0 <=u defs.TY_ID_I64 then
						if a0 <s 0 then
							a1 = -1
						end
					end
				end
				a2 = mem32[node + defs.AstNode.line]
				a3 = mem64[ctx + DirectCtx.src_path]
				invoke expr.make_int
				t0 = mem64[stack + frame.args]
				mem64[t0 + sapphire.SM_ADDR] = r0
			elseif kind == defs.NK_STRUCT_DECL then
				a0 = ctx
				a1 = node
				invoke lower_layout
			elseif kind == defs.NK_ENUM_DECL then
				a0 = ctx
				a1 = node
				invoke lower_layout
			elseif kind == defs.NK_REGION_ALIGN then
				t0 = mem64[state + sapphire.ST_ACT_REG]
				if t0 >=s 0 then
					a0 = sapphire.STMT_ALIGN
					a1 = mem64[ctx + DirectCtx.src_path]
					a2 = mem32[node + defs.AstNode.line]
					a3 = mem64[ctx + DirectCtx.mod_idx]
					a4 = mem64[ctx + DirectCtx.scope_id]
					a5 = 64
					invoke core.add_stmt
					t0 = mem64[node + defs.AstNode.val]
					mem64[r0 + sapphire.SN_ARG1] = t0
					t0 = 0
					mem64[r0 + sapphire.SN_ARG2] = t0
				end
			elseif kind == defs.NK_PIN_DECL then
				a0 = ctx
				a1 = node
				invoke lower_pin
			elseif kind == defs.NK_IMAGE then
				a0 = mem64[ctx + DirectCtx.mod_idx]
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_FLAGS]
				t0 &= sapphire.MODF_UNIT
				if t0 == 0 then
					a0 = mem64[ctx + DirectCtx.src_path]
					a1 = mem32[node + defs.AstNode.line]
					addr.near @a2, _dl_image_root_only
					invoke sys.diag_err
					goto .bad
				end
			elseif kind == defs.NK_RAW_ASM then
				a0 = ctx
				a1 = mem64[node + defs.AstNode.ptr]
				a2 = mem64[node + defs.AstNode.len]
				a3 = mem32[node + defs.AstNode.line]
				invoke parse_handwritten_asm_top
				if r0 == 0 then
					goto .bad
				end
			elseif kind == defs.NK_FUNC_DECL then
				t0 = mem32[node + defs.AstNode.c]
				if t0 == 0 then
					t0 = mem32[node + defs.AstNode.flags]
					t0 &= defs.NFLG_EXTERN_ASM
					if t0 == 0 then
						a0 = ctx
						a1 = node
						invoke lower_contract
						t0 = mem32[node + defs.AstNode.flags]
						t0 &= defs.NFLG_EMBED
						if t0 ~= 0 then
							a0 = ctx
							a1 = node
							invoke _lower_embed
							if r0 == 0 then
								goto .bad
							end
							goto .next
						end
						t0 = mem32[node + defs.AstNode.flags]
						t0 &= defs.NFLG_EXTERN_C
						if t0 ~= 0 then
							a0 = mem64[node + defs.AstNode.ptr]
							a1 = mem64[node + defs.AstNode.len]
							invoke copy_bytes
							mem64[stack + frame.args + 8] = r0
							a1 := r0
							a0 = mem64[ctx + DirectCtx.mod_idx]
							invoke core.find_ordinary_sym
							if r0 >=s 0 then
								a0 = mem64[ctx + DirectCtx.src_path]
								a1 = mem32[node + defs.AstNode.line]
								addr.near @a2, _dl_duplicate
								invoke sys.diag_err
								goto .bad
							end
							t0 = mem64[state + sapphire.ST_ACT_REG]
							mem64[stack + frame.args] = t0
							a0 = sapphire.SYM_EXTERN
							a1 = mem64[stack + frame.args + 8]
							a2 = mem64[ctx + DirectCtx.mod_idx]
							a3 = -1
							mem64[state + sapphire.ST_ACT_REG] = a3
							a4 = mem64[ctx + DirectCtx.src_path]
							a5 = mem32[node + defs.AstNode.line]
							invoke core.add_sym
							a0 := r0
							invoke core.sym_ptr
							t0 = C_FUNCTION_META
							mem64[r0 + sapphire.SM_OBJ_META] = t0
							t0 = mem64[stack + frame.args]
							mem64[state + sapphire.ST_ACT_REG] = t0
						end
					end
					goto .next
				end
				t0 = mem64[state + sapphire.ST_ACT_REG]
				if t0 <s 0 then
					a0 = ctx
					a1 = mem32[node + defs.AstNode.d]
					invoke shader_uses_function
					if r0 ~= 0 then
						goto .next
					end
					a0 = mem64[ctx + DirectCtx.src_path]
					a1 = mem32[node + defs.AstNode.line]
					addr.near @a2, _dl_region
					invoke sys.diag_err
					goto .bad
				end
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					a0 = t0
					invoke core.reg_ptr
					t1 = mem64[r0 + sapphire.RG_ALIGN]
					if t1 <u 4 then
						t1 = 4
						mem64[r0 + sapphire.RG_ALIGN] = t1
					end
				end
				a0 = ctx
				a1 = node
				invoke lower_contract
				a0 = ctx
				a1 = mem64[stack + frame.current]
				invoke _lower_or_reuse
				if r0 == 0 then
					goto .bad
				end
				// Imports remain local: an assembly root may publish its own wrapper.
				t1 = mem64[ctx + DirectCtx.object_root]
				if t1 == 0 then
					goto .next
				end
				t0 = mem32[node + defs.AstNode.flags]
				t0 &= defs.NFLG_EXPORT_C
				if t0 ~= 0 then
					a0 = mem64[ctx + DirectCtx.scope_id]
					invoke core.sym_ptr
					t0 = C_FUNCTION_META | 1
					mem64[r0 + sapphire.SM_OBJ_META] = t0
					a2 = mem64[r0 + sapphire.SM_NAME]
					a1 = mem64[ctx + DirectCtx.mod_idx]
					a0 = ctx
					a3 = mem32[node + defs.AstNode.line]
					invoke _link_root
					if r0 == 0 then
						goto .bad
					end
					a0 = mem64[state + sapphire.ST_ACT_REG]
					invoke core.reg_ptr
					t0 = mem64[r0 + sapphire.RG_HAS_ATTRS]
					if t0 == 0 then
						t0 = sapphire.REG_ATTR_EXEC | sapphire.REG_ATTR_ALLOC
						mem64[r0 + sapphire.RG_ATTRS] = t0
						t0 = 1
						mem64[r0 + sapphire.RG_HAS_ATTRS] = t0
					end
				end
			elseif kind == defs.NK_SHADER_DECL then
				a0 = ctx
				a1 = mem64[stack + frame.current]
				invoke direct_shader.lower_shader_decl
				if r0 == 0 then
					goto .bad
				end
			elseif kind == defs.NK_SHADER_EMIT then
				a0 = ctx
				a1 = mem64[stack + frame.current]
				invoke direct_shader.lower_shader_emit
				if r0 == 0 then
					goto .bad
				end
			elseif kind == defs.NK_REGION_DECL then
				a0 = mem64[node + defs.AstNode.ptr]
				a1 = mem64[node + defs.AstNode.len]
				invoke copy_bytes
				a1 = r0
				a0 = mem64[ctx + DirectCtx.mod_idx]
				invoke core_decl.find_or_create_region
				t0 = mem64[state + sapphire.ST_ACT_REG]
				mem64[stack + frame.region] = t0
				mem64[state + sapphire.ST_ACT_REG] = r0
				a0 := r0
				invoke core.reg_ptr
				t0 = mem64[node + defs.AstNode.val]
				t1 = mem64[r0 + sapphire.RG_ALIGN]
				if t0 >u t1 then
					mem64[r0 + sapphire.RG_ALIGN] = t0
				end
				t0 = mem32[node + defs.AstNode.b]
				if t0 ~= 0 then
					a2 := r0
					a0 = ctx
					a1 = node
					invoke _region_features
					if r0 == 0 then
						goto .bad
					end
				end
				t0 = mem32[node + defs.AstNode.op]
				t1 = t0
				t1 &= defs.REG_ATTR_ALLOW_SIMD
				if t1 ~= 0 then
					t0 -= defs.REG_ATTR_ALLOW_SIMD
					t0 |= sapphire.REG_ATTR_ALLOW_SIMD
				end
				t1 = mem64[r0 + sapphire.RG_REQS]
				if t1 ~= 0 then
					t0 |= sapphire.REG_ATTR_HAS_REQUIRES
				end
				if t0 ~= 0 then
					t1 = mem64[r0 + sapphire.RG_HAS_ATTRS]
					if t1 == 0 then
						mem64[r0 + sapphire.RG_ATTRS] = t0
						t1 = 1
						mem64[r0 + sapphire.RG_HAS_ATTRS] = t1
					else
						t1 = mem64[r0 + sapphire.RG_ATTRS]
						t1 |= t0
						mem64[r0 + sapphire.RG_ATTRS] = t1
					end
				end
				t0 = mem64[ctx + DirectCtx.root_node]
				mem64[stack + frame.args] = t0
				t0 = mem64[stack + frame.current]
				mem64[ctx + DirectCtx.root_node] = t0
				a0 = ctx
				invoke lower_declarations
				t0 = mem64[stack + frame.args]
				mem64[ctx + DirectCtx.root_node] = t0
				t0 = mem64[stack + frame.region]
				mem64[state + sapphire.ST_ACT_REG] = t0
				if r0 == 0 then
					goto .bad
				end
			elseif kind == defs.NK_NAMESPACE then
				t0 = mem64[ctx + DirectCtx.root_node]
				mem64[stack + frame.args] = t0
				t0 = mem64[stack + frame.current]
				mem64[ctx + DirectCtx.root_node] = t0
				a0 = ctx
				invoke lower_declarations
				t0 = mem64[stack + frame.args]
				mem64[ctx + DirectCtx.root_node] = t0
				if r0 == 0 then
					goto .bad
				end
			elseif kind == defs.NK_CONST_IF then
				t0 = mem64[node + defs.AstNode.val]
				if t0 == 1 then
					t0 = mem32[node + defs.AstNode.b]
				elseif t0 == 2 then
					t0 = mem32[node + defs.AstNode.c]
				else
					t0 = 0
				end
				if t0 ~= 0 then
					t0 = mem64[ctx + DirectCtx.root_node]
					mem64[stack + frame.args + 8] = t0
					t0 = mem64[stack + frame.current]
					mem64[ctx + DirectCtx.root_node] = t0
					a0 = ctx
					invoke lower_declarations
					t0 = mem64[stack + frame.args + 8]
					mem64[ctx + DirectCtx.root_node] = t0
					if r0 == 0 then
						goto .bad
					end
				end
			elseif kind == defs.NK_EMIT_DECL then
				t0 = mem32[node + defs.AstNode.op]
				if t0 ~= defs.PLACE_REGION then
					t1 = mem64[state + sapphire.ST_ACT_REG]
					if t1 >=s 0 then
						goto .bad_root
					end
					if t0 == defs.LINK_C_ALIAS then
						t1 = mem64[ctx + DirectCtx.object_root]
						if t1 == 0 then
							goto .bad_root
						end
					end
					a0 = mem64[ctx + DirectCtx.mod_idx]
					invoke core.mod_ptr
					t0 = mem64[r0 + sapphire.MOD_FLAGS]
					t0 &= sapphire.MODF_UNIT
					if t0 == 0 then
					.bad_root:
						a0 = mem64[ctx + DirectCtx.src_path]
						a1 = mem32[node + defs.AstNode.line]
						addr.near @a2, _dl_bad_root
						invoke sys.diag_err
						goto .bad
					end
				end
				t0 = mem64[ctx + DirectCtx.mod_idx]
				mem64[stack + frame.args] = t0
				t0 = mem32[node + defs.AstNode.a]
				if t0 ~= 0 then
					a0 = ctx
					a1 = t0
					invoke hydro_node
					a1 = mem64[r0 + defs.AstNode.len]
					a0 = mem64[r0 + defs.AstNode.ptr]
					invoke copy_bytes
					mem64[stack + frame.args + 8] = r0
					a0 = mem64[node + defs.AstNode.ptr]
					a1 = mem64[node + defs.AstNode.len]
					invoke copy_bytes
					mem64[stack + frame.args + 16] = r0
					a1 = r0
					a0 = mem64[ctx + DirectCtx.mod_idx]
					invoke core.find_mod_alias
					if r0 <s 0 then
						a0 = mem64[ctx + DirectCtx.src_path]
						a1 = mem32[node + defs.AstNode.line]
						addr.near @a2, _dl_alias
						invoke sys.diag_err
						goto .bad
					end
					mem64[stack + frame.args] = r0
				else
					a0 = mem64[node + defs.AstNode.ptr]
					a1 = mem64[node + defs.AstNode.len]
					invoke copy_bytes
					mem64[stack + frame.args + 8] = r0
				end
				t0 = mem32[node + defs.AstNode.op]
				if t0 ~= defs.PLACE_REGION then
					if t0 == defs.LINK_C_ALIAS then
						a0 = ctx
						a1 = mem32[node + defs.AstNode.b]
						invoke hydro_node
						a1 = mem64[r0 + defs.AstNode.len]
						a0 = mem64[r0 + defs.AstNode.ptr]
						invoke copy_bytes
						mem64[stack + frame.args + 24] = r0
						a1 := r0
						a0 = mem64[ctx + DirectCtx.mod_idx]
						invoke core.find_ordinary_sym
						if r0 >=s 0 then
							a0 = mem64[ctx + DirectCtx.src_path]
							a1 = mem32[node + defs.AstNode.line]
							addr.near @a2, _dl_duplicate
							invoke sys.diag_err
							goto .bad
						end
						a0 = ctx
						a1 = mem64[stack + frame.args + 24]
						a2 = mem64[stack + frame.args + 16]
						a3 = mem64[stack + frame.args + 8]
						a4 = node
						invoke _import_alias
						t0 = C_FUNCTION_META | 1
						mem64[r0 + sapphire.SM_OBJ_META] = t0
						t0 = mem64[ctx + DirectCtx.mod_idx]
						mem64[stack + frame.args] = t0
						t0 = mem64[stack + frame.args + 24]
						mem64[stack + frame.args + 8] = t0
					end
					a0 = ctx
					a1 = mem64[stack + frame.args]
					a2 = mem64[stack + frame.args + 8]
					a3 = mem32[node + defs.AstNode.line]
					invoke _link_root
					if r0 == 0 then
						goto .bad
					end
					goto .next
				end
				a0 = mem64[stack + frame.args]
				a1 = mem64[stack + frame.args + 8]
				invoke core_decl.find_region
				if r0 <s 0 then
					a0 = mem64[ctx + DirectCtx.src_path]
					a1 = mem32[node + defs.AstNode.line]
					addr.near @a2, _dl_emit
					invoke sys.diag_err
					goto .bad
				end
				a0 := r0
				t0 = mem64[state + sapphire.ST_ACT_REG]
				if t0 >=s 0 then
					// Defer parameterless region emits inside imported (non-root) regions
					// until the enclosing region itself is emitted (matching core.asm:parse_emit),
					// so unemitted facades never steal shared regions.
					mem64[stack + frame.args + 16] = a0
					a0 = mem64[ctx + DirectCtx.mod_idx]
					invoke core.mod_ptr
					t0 = mem64[r0 + sapphire.MOD_FLAGS]
					t0 &= sapphire.MODF_UNIT
					if t0 == 0 then
						invoke core.mark_org_blocked
						a0 = sapphire.STMT_EMIT_REG
						a1 = mem64[ctx + DirectCtx.src_path]
						a2 = mem32[node + defs.AstNode.line]
						a3 = mem64[ctx + DirectCtx.mod_idx]
						a4 = mem64[ctx + DirectCtx.scope_id]
						a5 = 64
						invoke core.add_stmt
						t0 = mem64[stack + frame.args + 16]
						mem64[r0 + sapphire.SN_ARG1] = t0
						goto .next
					end
					a0 = mem64[stack + frame.args + 16]
				end
				t0 = mem64[ctx + DirectCtx.object_root]
				if t0 ~= 0 then
					t0 = mem64[state + sapphire.ST_ACT_REG]
					if t0 <s 0 then
						invoke core.reg_ptr
						t0 = 1
						mem64[r0 + sapphire.RG_EMITTED] = t0
						goto .next
					end
				end
				invoke core_decl.emit_region_into_current
			end
		.next:
			t0 = mem32[node + defs.AstNode.next]
			node = t0
			goto .loop
		.ok:
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			t1 = mem64[stack + frame.err]
			if t0 ~= t1 then
				goto .bad
			end
			r0 = 1
			goto .done
		.bad:
			r0 = 0
		.done:
			t0 = mem64[stack + frame.old_ext]
			mem64[ctx + DirectCtx.ext_ctx] = t0
			mem64[state + sapphire.ST_CUR_MOD] = saved
		end
		ret
	end

_dl_bad_root: byte "composition requires a top-level root (C aliases require --emit obj)", 0
_dl_duplicate: byte "duplicate C export name", 0

contract _import_alias
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_import_alias:
	do
		let a0 @ abi.arg0, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, result @ abi.ret0
		let owner @ abi.s0, member @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			owner := a2
			member := a3
			a5 = mem32[a4 + defs.AstNode.line]
			a4 = mem64[a0 + DirectCtx.src_path]
			a2 = mem64[a0 + DirectCtx.mod_idx]
			a3 = -1
			a0 = sapphire.SYM_ALIAS
			invoke core.add_sym
			a0 := result
			invoke core.sym_ptr
			mem64[result + sapphire.SM_ADDR] = owner
			mem64[result + sapphire.SM_CACHE_LO] = member
		end
		ret
	end

contract _join_dunder
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_join_dunder:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lhs @ abi.s0, rhs @ abi.s1, llen @ abi.s2, rlen @ abi.s3, out @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			lhs := a0
			rhs := a1
			a0 := lhs
			invoke sys.strlen
			llen := r0
			a0 := rhs
			invoke sys.strlen
			rlen := r0
			a0 := llen
			a0 += rlen
			a0 += 3
			invoke sys.alloc
			out := r0
			t0 = 0
			while t0 <u llen do
				t1:32 = mem8[lhs + t0]
				mem8[out + t0] = t1:32
				t0 += 1
			end
			t1 = '_'
			mem8[out + llen] = t1:32
			t0 := llen
			t0 += 1
			mem8[out + t0] = t1:32
			t0 += 1
			a1 = 0
			while a1 <u rlen do
				t1:32 = mem8[rhs + a1]
				mem8[out + t0] = t1:32
				t0 += 1
				a1 += 1
			end
			t1 = 0
			mem8[out + t0] = t1:32
			r0 := out
		end
		ret
	end

contract _lower_reexport_member
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_lower_reexport_member:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, sym @ abi.s1, owner @ abi.s2, named @ abi.s3, next_id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lnode: u64, kind: u64, tgt: u64, cid: u64), align 16
			ctx := a0
			owner := a2
			named := a3
			mem64[stack + frame.lnode] = a4
			a0 := ctx
			invoke hydro_sym
			sym := r0
			t0:32 = mem32[sym + defs.Sym.kind]
			mem64[stack + frame.kind] = t0
			if t0 == defs.SYMK_TYPE_ALIAS then
				goto .done
			end
			if t0 ~= defs.SYMK_MODULE then
				a0 = mem64[sym + defs.Sym.name_ptr]
				a1 = mem64[sym + defs.Sym.name_len]
				invoke copy_bytes
				mem64[stack + frame.tgt] = r0
				a1 := r0
				if named ~= 0 then
					a0 := owner
					invoke _join_dunder
					a1 := r0
				end
				a0 := ctx
				a2 := owner
				a3 = mem64[stack + frame.tgt]
				a4 = mem64[stack + frame.lnode]
				invoke _import_alias
				t0 = mem64[stack + frame.kind]
				if t0 ~= defs.SYMK_STRUCT then
					if t0 ~= defs.SYMK_ENUM then
						goto .done
					end
				end
			end
			next_id = mem64[sym + defs.Sym.val]
			while next_id ~= 0 do
				mem64[stack + frame.cid] = next_id
				a0 := ctx
				a1 := next_id
				invoke hydro_sym
				next_id = mem32[r0 + defs.Sym.next_field]
				t0 = mem64[stack + frame.kind]
				if t0 == defs.SYMK_MODULE then
					a0 := ctx
					a1 = mem64[stack + frame.cid]
					a2 := owner
					a3 := named
					a4 = mem64[stack + frame.lnode]
					invoke _lower_reexport_member
				else
					t0:32 = mem32[r0 + defs.Sym.kind]
					if t0 == defs.SYMK_METHOD then
						a1 = mem64[r0 + defs.Sym.name_len]
						a0 = mem64[r0 + defs.Sym.name_ptr]
						invoke copy_bytes
						a1 := r0
						a0 = mem64[stack + frame.tgt]
						invoke _join_dunder
						mem64[stack + frame.cid] = r0
						a1 := r0
						if named ~= 0 then
							a0 := owner
							invoke _join_dunder
							a1 := r0
						end
						a0 := ctx
						a2 := owner
						a3 = mem64[stack + frame.cid]
						a4 = mem64[stack + frame.lnode]
						invoke _import_alias
					end
				end
			end
		.done:
		end
		ret
	end

contract _region_features
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_region_features:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, mask @ abi.t0
		let context @ abi.s0, node @ abi.s1, record @ abi.s2, next_id @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			context := a0
			node := a1
			record := a2
			next_id = mem32[node + defs.AstNode.b]
			while next_id ~= 0 do
				a0 := context
				a1 := next_id
				invoke hydro_node
				next_id = mem32[result + defs.AstNode.next]
				a1 = mem64[result + defs.AstNode.len]
				a0 = mem64[result + defs.AstNode.ptr]
				invoke copy_bytes
				a0 := result
				invoke core_decl.region_feature
				if result <=s 0 then
					addr.near @a2, core_decl.m_ra_feat
					if result <s 0 then
						addr.near @a2, core_decl.m_ra_arch
					end
					a0 = mem64[context + DirectCtx.src_path]
					a1 = mem32[node + defs.AstNode.line]
					invoke sys.diag_err
					result = 0
					goto .done
				end
				mask = mem64[record + sapphire.RG_REQS]
				mask |= result
				mem64[record + sapphire.RG_REQS] = mask
			end
			result := record
		.done:
		end
		ret
	end

contract _link_root
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_link_root:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, result @ abi.ret0
		let file @ abi.s0, owner @ abi.s1, name @ abi.s2, line @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			file = mem64[a0 + DirectCtx.src_path]
			owner := a1
			name := a2
			line := a3
			addr.near @a0, _dl_image
			a1 := file
			a2 := line
			invoke linkplan.get_or_create_plan
			a0 := result
			a1 := owner
			a2 := name
			a3 := file
			a4 := line
			invoke linkplan.add_plan_root
		end
		ret
	end

contract lower_layout
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
lower_layout:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, node @ abi.s1, field @ abi.s2, name @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(args: u8[56], suffix: u64), align 16
			ctx = a0
			node = a1
			a0 = mem64[node + defs.AstNode.ptr]
			a1 = mem64[node + defs.AstNode.len]
			invoke copy_bytes
			name = r0
			t0 = mem64[ctx + DirectCtx.mod_idx]
			mem64[stack + frame.args] = t0
			t0 = -1
			mem64[stack + frame.args + 8] = t0
			t0 = mem64[ctx + DirectCtx.src_path]
			mem64[stack + frame.args + 40] = t0
			t0 = mem32[node + defs.AstNode.line]
			mem64[stack + frame.args + 48] = t0
			t0 = 0
			mem64[stack + frame.args + 32] = t0
			t0 = mem32[node + defs.AstNode.kind]
			if t0 == defs.NK_STRUCT_DECL then
				a0 = ctx
				a1 = mem32[node + defs.AstNode.d]
				invoke hydro_sym
				a1 = mem32[r0 + defs.Sym.type_id]
				a0 = ctx
				invoke hydro_type
				field = r0
				addr.near @t0, _dl_size
				mem64[stack + frame.suffix] = t0
				t0 = mem32[field + defs.TypeDesc.size]
				mem64[stack + frame.args + 24] = t0
				a0 = name
				a1 = mem64[stack + frame.suffix]
				a2 = 0
				invoke layout_name
				mem64[stack + frame.args + 16] = r0
				addr_stack @a0, frame.args
				invoke core_decl.add_const_int
				addr.near @t0, _dl_align
				mem64[stack + frame.suffix] = t0
				t0 = mem32[field + defs.TypeDesc.align]
				mem64[stack + frame.args + 24] = t0
				a0 = name
				a1 = mem64[stack + frame.suffix]
				a2 = 0
				invoke layout_name
				mem64[stack + frame.args + 16] = r0
				addr_stack @a0, frame.args
				invoke core_decl.add_const_int
				field = mem32[node + defs.AstNode.a]
			else
				field = mem32[node + defs.AstNode.b]
			end
		.loop:
			if field == 0 then
				goto .done
			end
			a0 = ctx
			a1 = field
			invoke hydro_node
			field = r0
			a0 = mem64[field + defs.AstNode.ptr]
			a1 = mem64[field + defs.AstNode.len]
			invoke copy_bytes
			mem64[stack + frame.suffix] = r0
			a1 = r0
			a0 = name
			a2 = 0
			invoke layout_name
			mem64[stack + frame.args + 16] = r0
			t0 = mem64[field + defs.AstNode.val]
			mem64[stack + frame.args + 24] = t0
			addr_stack @a0, frame.args
			invoke core_decl.add_const_int
			t0 = mem32[node + defs.AstNode.kind]
			if t0 == defs.NK_ENUM_DECL then
				// Retain the flattened spelling used by explicit assembly exports.
				a0 = name
				a1 = mem64[stack + frame.suffix]
				a2 = 1
				invoke layout_name
				mem64[stack + frame.args + 16] = r0
				addr_stack @a0, frame.args
				invoke core_decl.add_const_int
			end
			field = mem32[field + defs.AstNode.next]
			goto .loop
		.done:
			r0 = 1
		end
		ret
	end
_dl_size: byte "SIZE", 0
_dl_align: byte "ALIGN", 0

contract layout_name
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
layout_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let name @ abi.s0, suffix @ abi.s1, pos @ abi.s2, separator @ abi.s3, out @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(length: u64), align 16
			name = a0
			suffix = a1
			separator = a2
			invoke sys.strlen
			pos = r0
			a0 = suffix
			invoke sys.strlen
			t0 = r0
			a0 = pos
			a0 += t0
			a0 += 3
			invoke sys.alloc
			out = r0
			a0 = 0
			while a0 <u pos do
				t0 = mem8[name + a0]
				mem8[out + a0] = t0
				a0 += 1
			end
			t0 = '.'
			if separator ~= 0 then
				t0 = '_'
				mem8[out + pos] = t0
				pos += 1
			end
			mem8[out + pos] = t0
			pos += 1
			a0 = 0
		.loop:
			t0 = mem8[suffix + a0]
			mem8[out + pos] = t0
			if t0 == 0 then
				goto .done
			end
			pos += 1
			a0 += 1
			goto .loop
		.done:
			r0 = out
		end
		ret
	end

contract lower_pin
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
lower_pin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, node @ abi.s1, rec @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64, toks: u64, count: u64), align 16
			ctx = a0
			node = a1
			t0 = mem32[node + defs.AstNode.b]
			if t0 ~= 0 then
				a0 = ctx
				a1 = t0
				invoke hydro_node
				mem64[stack + frame.toks] = r0
				a1 = mem64[r0 + defs.AstNode.ptr]
				a2 = mem64[r0 + defs.AstNode.len]
				a0 = mem64[ctx + DirectCtx.src_path]
				invoke lexer.lex_source
				mem64[stack + frame.toks] = r0
				mem64[stack + frame.count] = r1
				a0 = r1
				a0 += 2
				t0 = sapphire.TK_SIZE
				a0 *= t0
				invoke sys.alloc
				rec = r0
				a0 = mem64[node + defs.AstNode.ptr]
				a1 = mem64[node + defs.AstNode.len]
				invoke copy_bytes
				mem64[rec + sapphire.TK_TEXT] = r0
				t0 = sapphire.TOK_IDENT
				mem64[rec + sapphire.TK_KIND] = t0
				t0 = mem32[node + defs.AstNode.line]
				mem64[rec + sapphire.TK_LINE] = t0
				t0 = sapphire.TOK_AT
				mem64[rec + sapphire.TK_SIZE + sapphire.TK_KIND] = t0
				t0 = mem32[node + defs.AstNode.line]
				mem64[rec + sapphire.TK_SIZE + sapphire.TK_LINE] = t0
				a0 = 0
				t0 = mem64[stack + frame.count]
				while a0 <u t0 do
					a1 = a0
					t0 = sapphire.TK_SIZE
					a1 *= t0
					a2 = mem64[stack + frame.toks]
					a1 += a2
					a2 = rec
					a2 += 80
					t0 = a0
					t1 = sapphire.TK_SIZE
					t0 *= t1
					a2 += t0
					t0 = 0
					while t0 <u sapphire.TK_SIZE do
						t1 = mem64[a1 + t0]
						mem64[a2 + t0] = t1
						t0 += 8
					end
					a0 += 1
					t0 = mem64[stack + frame.count]
				end
				t0 = 0
				mem64[stack + frame.pos] = t0
				a0 = rec
				a1 = mem64[stack + frame.count]
				a1 += 2
				addr_stack @a2, frame.pos
				a3 = mem64[ctx + DirectCtx.src_path]
				a4 = mem32[node + defs.AstNode.line]
				invoke core_abi.parse_pin_decl
				goto .done
			end
			t0 = mem64[state + sapphire.ST_PINS]
			if t0 == 0 then
				a0 = core_abi.MAX_PINS * core_abi.PIN_SIZE
				invoke sys.alloc
				mem64[state + sapphire.ST_PINS] = r0
			end
			t0 = mem64[state + sapphire.ST_PIN_LEN]
			t1 = core_abi.PIN_SIZE
			t0 *= t1
			rec = mem64[state + sapphire.ST_PINS]
			rec += t0
			a0 = mem64[node + defs.AstNode.ptr]
			a1 = mem64[node + defs.AstNode.len]
			invoke copy_bytes
			mem64[rec + core_abi.PIN_NAME] = r0
			t0 = mem32[node + defs.AstNode.line]
			mem64[rec + core_abi.PIN_LINE] = t0
			a0 = 1
			while a0 <=u sapphire.ABI_COUNT do
				t0 = 15
				if a0 == sapphire.ABI_AAPCS64 then
					t0 = 28
				elseif a0 == sapphire.ABI_WIN64_A64 then
					t0 = 28
				elseif a0 == sapphire.ABI_DARWIN_A64 then
					t0 = 28
				end
				a1 = a0
				a1 -= 1
				a1 <<= 3
				a1 += core_abi.PIN_REGS
				mem64[rec + a1] = t0
				a0 += 1
			end
			t0 = mem64[state + sapphire.ST_PIN_LEN]
			t0 += 1
			mem64[state + sapphire.ST_PIN_LEN] = t0
		.done:
			r0 = 1
		end
		ret
	end

contract contract_clobbers
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// contract_clobbers(arg0=DirectCtx*, arg1=function AstNode*) -> (ret0=GP mask, ret1=vector mask)
// Workers derive the same register clobbers that lower_contract records.
contract_clobbers:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let symbol_flags @ abi.s0
		frame save abi.lr, abi.s0, align 16
			a1 = mem32[a1 + defs.AstNode.d]
			invoke hydro_sym
			symbol_flags = mem32[r0 + defs.Sym.flags]
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_VOLATILE_GP]
			r1 = 0
			t1 = symbol_flags
			t1 &= defs.SFLG_FP_CLOBBERS
			if t1 ~= 0 then
				r1 = mem64[r0 + sapphire.AP_VOLATILE_VEC]
				t1 = mem64[r0 + sapphire.AP_ARCH]
				if t1 == sapphire.ARCH_X86 then
					t1 = mem64[r0 + sapphire.AP_WORD]
					if t1 == 4 then
						movi @t1, 0x000000FF00000000
					else
						movi @t1, 0x0000FFFF00000000
					end
					r1 |= t1
				end
			else
				t1 = symbol_flags
				t1 &= defs.SFLG_WIDE_CLOBBERS
				if t1 == 0 then
					t1 = mem64[state + sapphire.ST_ARCH]
					if t1 == sapphire.ARCH_AARCH64 then
						// Match the scalar export ABI: x0..x5, x9, x10.
						t0 = 0x63f
					end
				end
			end
			r0 = t0
		end
		ret
	end

C_FUNCTION_META = (sapphire.SYM_BIND_GLOBAL << 1) | (sapphire.SYM_TYPE_FUNC << 4) | 64

// The outgoing footprint includes Win64 home space, but never the return PC.
contract c_stack_args
	inputs abi.arg0, abi.arg1, state
	clobbers abi.t0, abi.t1, flags
	stack_net 0
end
align 4
c_stack_args:
	do
		let ct @ abi.arg0, count @ abi.arg1, tmp @ abi.t0, words @ abi.t1
		words := count
		tmp = mem64[state + sapphire.ST_ABI]
		if tmp == sapphire.ABI_WIN64_X64 then
			if words <u 4 then
				words = 4
			end
		else
			tmp = mem64[state + sapphire.ST_ARCH]
			if tmp == sapphire.ARCH_AARCH64 then
				ret
			end
			if words <=u 6 then
				ret
			end
			words -= 6
		end
		words <<= 3
		mem64[ct + sapphire.CT_STACK_ARGS] = words
		tmp = mem64[ct + sapphire.CT_FLAGS]
		tmp |= sapphire.CT_FLG_HAS_ARGS
		mem64[ct + sapphire.CT_FLAGS] = tmp
		ret
	end

contract lower_contract
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
lower_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, fn @ abi.s1, ct @ abi.s2, idx @ abi.s3, clause @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, body: direct_expr.Function), align 16
			ctx = a0
			fn = a1
			idx = mem64[state + sapphire.ST_CONTRACT_LEN]
			t0 = mem64[state + sapphire.ST_CONTRACT_CAP]
			if idx >=u t0 then
				a0 = mem64[state + sapphire.ST_CONTRACTS]
				a1 = idx
				a2 = sapphire.CT_SIZE
				a3 = idx
				a3 += 1
				invoke _grow_arena_array
				mem64[state + sapphire.ST_CONTRACTS] = r0
				mem64[state + sapphire.ST_CONTRACT_CAP] = r1
			end
			t0 = idx
			a0 = sapphire.CT_SIZE
			t0 *= a0
			ct = mem64[state + sapphire.ST_CONTRACTS]
			ct += t0
			a0 = 0
			t0 = 0
			while a0 <u sapphire.CT_SIZE do
				mem64[ct + a0] = t0
				a0 += 8
			end
			t0 = mem64[ctx + DirectCtx.mod_idx]
			mem64[ct + sapphire.CT_MOD] = t0
			t0 = mem32[fn + defs.AstNode.d]
			if t0 ~= 0 then
				a0 = ctx
				a1 = t0
				invoke hydro_sym
				a1 = r0
				addr_stack @a0, frame.body
				t0 = mem64[ctx + DirectCtx.hydro_state]
				mem64[a0 + direct_expr.Function.hydro] = t0
				invoke direct_expr.function_name
			else
				a0 = mem64[fn + defs.AstNode.ptr]
				a1 = mem64[fn + defs.AstNode.len]
				invoke copy_bytes
			end
			mem64[ct + sapphire.CT_NAME] = r0
			t0 = mem64[ctx + DirectCtx.src_path]
			mem64[ct + sapphire.CT_FILE] = t0
			t0 = mem32[fn + defs.AstNode.line]
			mem64[ct + sapphire.CT_LINE] = t0
			t0 = sapphire.CT_FLG_CLOB_FLAGS
			t0 |= sapphire.CT_FLG_HAS_SNET
			t1 = mem32[fn + defs.AstNode.flags]
			t1 &= defs.NFLG_EXTERN_C
			if t1 ~= 0 then
				t0 |= sapphire.CT_FLG_CALLBACK
			end
			mem64[ct + sapphire.CT_FLAGS] = t0
			t0 = idx
			t0 += 1
			mem64[state + sapphire.ST_CONTRACT_LEN] = t0
			mem64[ctx + DirectCtx.cur_ct_idx] = idx
			a0 = idx
			invoke core_abi.ct_ht_insert
			a0 = ctx
			a1 = fn
			invoke contract_clobbers
			mem64[ct + sapphire.CT_CLOB_MASK] = r0
			mem64[ct + sapphire.CT_CLOB_VEC] = r1
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_ROLES]
			t0 += r0
			mem64[stack + frame.saved] = t0
			a0 = ctx
			a1 = mem32[fn + defs.AstNode.d]
			invoke hydro_sym
			a1 = mem64[r0 + defs.Sym.val]
			t0 = mem32[fn + defs.AstNode.flags]
			t0 &= defs.NFLG_EXTERN_C | defs.NFLG_EXPORT_C
			if t0 ~= 0 then
				a0 = ct
				invoke c_stack_args
			elseif a1 >u 6 then
				a1 = 6
			end
			t0 = a1
			a0 = mem64[stack + frame.saved]
			a1 = 0
			while a1 <u t0 do
				t1 = mem8[a0 + a1]
				if t1 <u 32 then
					a2 = 1
					a2 <<= t1
					a3 = mem64[ct + sapphire.CT_IN_MASK]
					a3 |= a2
					mem64[ct + sapphire.CT_IN_MASK] = a3
				end
				a1 += 1
			end
			a0 = ctx
			a1 = mem32[fn + defs.AstNode.d]
			invoke hydro_sym
			t0 = mem32[r0 + defs.Sym.type_id]
			a2 = t0
			if t0 ~= defs.TY_ID_VOID then
				a0 = mem64[stack + frame.saved]
				t1 = mem8[a0 + sapphire.AR_RETURNS]
				a1 = 1
				a1 <<= t1
				mem64[ct + sapphire.CT_OUT_MASK] = a1
			end
			t1 = mem32[fn + defs.AstNode.op]
			if t1 ~= 0 then
				goto .second_return
			end
			if a2 == defs.TY_SPAN then
				goto .second_return
			end
			if a2 == defs.TY_CONST_SPAN then
			.second_return:
				a0 = mem64[stack + frame.saved]
				t1 = mem8[a0 + sapphire.AR_RETURNS + 1]
				a1 = 1
				a1 <<= t1
				t0 = mem64[ct + sapphire.CT_OUT_MASK]
				t0 |= a1
				mem64[ct + sapphire.CT_OUT_MASK] = t0
			end
			clause = mem32[fn + defs.AstNode.c]
			if clause ~= 0 then
				a0 = ctx
				a1 = clause
				invoke hydro_node
				clause = mem32[r0 + defs.AstNode.a]
			end
		.loop:
			if clause == 0 then
				goto .done
			end
			a0 = ctx
			a1 = clause
			invoke hydro_node
			clause = r0
			t0 = mem32[clause + defs.AstNode.kind]
			if t0 ~= defs.NK_FN_CONTRACT then
				goto .done
			end
			t0 = mem32[clause + defs.AstNode.op]
			if t0 == defs.FNC_STACK_MAX then
				t1 = mem64[ct + sapphire.CT_FLAGS]
				t1 |= sapphire.CT_FLG_HAS_SMAX
				mem64[ct + sapphire.CT_FLAGS] = t1
				t1 = mem64[clause + defs.AstNode.val]
				mem64[ct + sapphire.CT_STACK_MAX] = t1
			elseif t0 == defs.FNC_SPILLS then
				t1 = mem64[ct + sapphire.CT_FLAGS]
				t1 |= sapphire.CT_FLG_HAS_SPILLS
				mem64[ct + sapphire.CT_FLAGS] = t1
				t1 = mem64[clause + defs.AstNode.val]
				mem64[ct + sapphire.CT_SPILLS_MAX] = t1
			elseif t0 == defs.FNC_CALLS_NONE then
				t1 = mem64[ct + sapphire.CT_FLAGS]
				t1 |= sapphire.CT_FLG_CALLS_NONE
				mem64[ct + sapphire.CT_FLAGS] = t1
			elseif t0 == defs.FNC_ALLOCS_NONE then
				t1 = mem64[ct + sapphire.CT_FLAGS]
				t1 |= sapphire.CT_FLG_ALLOCS_NONE
				mem64[ct + sapphire.CT_FLAGS] = t1
			elseif t0 == defs.FNC_SYSCALLS_NONE then
				t1 = mem64[ct + sapphire.CT_FLAGS]
				t1 |= sapphire.CT_FLG_SYSCALLS_NONE
				mem64[ct + sapphire.CT_FLAGS] = t1
			elseif t0 == defs.FNC_TRUSTED then
				t1 = mem64[ct + sapphire.CT_FLAGS]
				t1 |= sapphire.CT_FLG_TRUSTED
				mem64[ct + sapphire.CT_FLAGS] = t1
			else
				a0 = ctx
				a1 = idx
				a2 = clause
				a3 = fn
				invoke add_prove
			end
			clause = mem32[clause + defs.AstNode.next]
			goto .loop
		.done:
			a0 = mem64[ctx + DirectCtx.mod_idx]
			invoke mod_iface.find_by_mod
			if r0 ~= 0 then
				a0 := r0
				a1 = mem64[ct + sapphire.CT_NAME]
				a2 = mem64[fn + defs.AstNode.len]
				invoke mod_iface.find_sym
				if r0 ~= 0 then
					mem64[r0 + mod_iface.ModIfaceSym.contract_idx] = idx
				end
			end
			r0 = idx
		end
		ret
	end

contract add_prove
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
add_prove:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, idx @ abi.s1, clause @ abi.s2, fn @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, text: u64, mode: u64), align 16
			ctx = a0
			idx = a1
			clause = a2
			fn = a3
			kind = mem32[clause + defs.AstNode.op]
			t0 = 0
			if kind == defs.FNC_REQUIRES then
				t0 = sapphire.PC_REQUIRES
			elseif kind == defs.FNC_ENSURES then
				t0 = sapphire.PC_ENSURES
			elseif kind == defs.FNC_READS then
				t0 = sapphire.PC_READS
			elseif kind == defs.FNC_WRITES then
				t0 = sapphire.PC_WRITES
			elseif kind == defs.FNC_DISJOINT then
				t0 = sapphire.PC_DISJOINT
			end
			if t0 == 0 then
				r0 = 1
				goto .done
			end
			kind = t0
			t0 = 0
			if kind == sapphire.PC_ENSURES then
				t0 = 2
			end
			mem64[stack + frame.mode] = t0
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			t0 = mem64[ctx + DirectCtx.hydro_state]
			if_arch aarch64
				mov x28, @t0 // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, @t0 // advise:ignore pin-clobber
			end
			t0 = 0
			mem64[state + defs.State.out_len] = t0
			a0 = mem32[clause + defs.AstNode.a]
			a1 = fn
			a2 = mem64[stack + frame.mode]
			if kind == sapphire.PC_READS then
				goto .range
			elseif kind == sapphire.PC_WRITES then
			.range:
				t0 = mem32[clause + defs.AstNode.b]
				if t0 == 0 then
					invoke codegen.emit_spec_range
				else
					invoke codegen.emit_spec_expr
					addr.near @a0, _dl_comma
					invoke hsys.out_cstr
					a0 = mem32[clause + defs.AstNode.b]
					a1 = fn
					a2 = 0
					invoke codegen.emit_spec_expr
				end
			elseif kind == sapphire.PC_DISJOINT then
				invoke codegen.emit_spec_expr
				addr.near @a0, _dl_comma
				invoke hsys.out_cstr
				a0 = mem32[clause + defs.AstNode.b]
				a1 = fn
				a2 = 0
				invoke codegen.emit_spec_expr
				addr.near @a0, _dl_comma
				invoke hsys.out_cstr
				a0 = mem32[clause + defs.AstNode.c]
				a1 = fn
				a2 = 0
				invoke codegen.emit_spec_expr
				addr.near @a0, _dl_comma
				invoke hsys.out_cstr
				a0 = mem32[clause + defs.AstNode.d]
				a1 = fn
				a2 = 0
				invoke codegen.emit_spec_expr
			else
				invoke codegen.emit_spec_expr
			end
			t0 = mem64[state + defs.State.out_buf]
			mem64[stack + frame.text] = t0
			t0 = mem64[state + defs.State.out_len]
			mem64[stack + frame.mode] = t0
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
			end
			a0 = mem64[stack + frame.text]
			a1 = mem64[stack + frame.mode]
			invoke copy_bytes
			mem64[stack + frame.text] = r0
			t0 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			a1 = mem64[state + sapphire.ST_PROVE_CLAUSE_CAP]
			if t0 >=u a1 then
				a0 = mem64[state + sapphire.ST_PROVE_CLAUSES]
				a1 = t0
				a2 = sapphire.PCL_SIZE
				a3 = t0
				a3 += 1
				invoke _grow_arena_array
				mem64[state + sapphire.ST_PROVE_CLAUSES] = r0
				mem64[state + sapphire.ST_PROVE_CLAUSE_CAP] = r1
			end
			t0 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			a0 = t0
			a1 = sapphire.PCL_SIZE
			a0 *= a1
			a1 = mem64[state + sapphire.ST_PROVE_CLAUSES]
			a0 += a1
			mem64[a0 + sapphire.PCL_CT_IDX] = idx
			mem64[a0 + sapphire.PCL_KIND] = kind
			t1 = mem64[ctx + DirectCtx.src_path]
			mem64[a0 + sapphire.PCL_FILE] = t1
			t1 = mem32[clause + defs.AstNode.line]
			mem64[a0 + sapphire.PCL_LINE] = t1
			t1 = mem64[stack + frame.text]
			mem64[a0 + sapphire.PCL_TEXT] = t1
			t1 = mem64[ctx + DirectCtx.mod_idx]
			mem64[a0 + sapphire.PCL_MOD] = t1
			t0 += 1
			mem64[state + sapphire.ST_PROVE_CLAUSE_LEN] = t0
			r0 = 1
		.done:
		end
		ret
	end

// Each accessor and its payload form a separate link-plan edge.
contract _embed_region
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_embed_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, result @ abi.ret0, t0 @ abi.t0
		let context @ abi.s0, name @ abi.s1, alignment @ abi.s2, line @ abi.s3, label @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(args: u64[7], attrs: u64), align 16
			mem64[stack + frame.attrs] = a5
			context := a0
			name := a1
			alignment := a2
			line := a3
			label := a4
			a0 = mem64[context + DirectCtx.mod_idx]
			invoke core_decl.find_or_create_region
			mem64[state + sapphire.ST_ACT_REG] = result
			a0 := result
			invoke core.reg_ptr
			mem64[result + sapphire.RG_ALIGN] = alignment
			t0 = 1
			mem64[result + sapphire.RG_HAS_ATTRS] = t0
			t0 = mem64[stack + frame.attrs]
			mem64[result + sapphire.RG_ATTRS] = t0
			addr_stack @a0, frame.args
			mem64[a0 + core.DULA_NAME] = label
			t0 = 0
			mem64[a0 + core.DULA_IS_LOCAL] = t0
			t0 = mem64[context + DirectCtx.mod_idx]
			mem64[a0 + core.DULA_MOD] = t0
			t0 = mem64[context + DirectCtx.ext_ctx]
			t0 = mem64[t0 + ext.EC_SCOPE_PTR]
			mem64[a0 + core.DULA_SCOPE_PTR] = t0
			t0 = 64
			mem64[a0 + core.DULA_BITS] = t0
			t0 = mem64[context + DirectCtx.src_path]
			mem64[a0 + core.DULA_FILE] = t0
			mem64[a0 + core.DULA_LINE] = line
			invoke core.define_user_label
			t0 = mem64[context + DirectCtx.ext_ctx]
			t0 = mem64[t0 + ext.EC_SCOPE_PTR]
			result = mem64[t0]
		end
		ret
	end

contract _lower_embed
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_lower_embed:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, result @ abi.ret0, t0 @ abi.t0
		let context @ abi.s0, name @ abi.s1, data @ abi.s2, line @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, scope: u64, length: u64, fn: direct_expr.Function), align 16
			context := a0
			path := a1
			t0 = mem64[state + sapphire.ST_ACT_REG]
			mem64[stack + frame.saved] = t0
			line = mem32[path + defs.AstNode.line]
			a0 = mem64[path + defs.AstNode.ptr]
			a1 = mem64[path + defs.AstNode.len]
			invoke copy_bytes
			name := result
			a0 := context
			a1 = mem64[path + defs.AstNode.val]
			invoke hydro_node
			path := result
			addr.near @a0, _asset_prefix
			a1 := name
			a2 = 1
			invoke layout_name
			data := result
			a0 := context
			a1 := data
			a2 = mem64[path + defs.AstNode.val]
			a3 := line
			a4 := data
			a5 = sapphire.REG_ATTR_ALLOC
			invoke _embed_region
			mem64[stack + frame.scope] = result
			a0 = mem64[path + defs.AstNode.ptr]
			a1 = mem64[path + defs.AstNode.len]
			invoke copy_bytes
			path := result
			a0 = mem64[context + DirectCtx.src_path]
			invoke sys.path_dirname
			a0 := result
			a1 := path
			invoke sys.path_join
			a0 := result
			a1 = mem64[context + DirectCtx.src_path]
			a2 := line
			a3 = mem64[context + DirectCtx.mod_idx]
			a4 = mem64[stack + frame.scope]
			invoke core.emit_incbin
			if result <s 0 then
				result = 0
				goto .done
			end
			mem64[stack + frame.length] = result
			addr.near @a0, _access_prefix
			a1 := name
			a2 = 1
			invoke layout_name
			a1 := result
			a0 := context
			a2 = 4
			a3 := line
			a4 := name
			a5 = sapphire.REG_ATTR_ALLOC | sapphire.REG_ATTR_EXEC
			invoke _embed_region
			mem64[context + DirectCtx.scope_id] = result
			t0 = mem64[context + DirectCtx.ext_ctx]
			mem64[stack + frame.fn + direct_expr.Function.machine] = t0
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			name = mem64[result + sapphire.AP_ROLES]
			name += result
			a0 = sapphire.EXPR_SYM
			a1 := line
			a2 = mem64[context + DirectCtx.src_path]
			invoke expr.make_node
			mem64[result + sapphire.EX_B] = data
			a1 := result
			addr_stack @a0, frame.fn
			a2 = mem8[name + sapphire.AR_RETURNS]
			a3 := line
			invoke direct_expr.symbol_address
			if result == 0 then
				goto .done
			end
			addr_stack @a0, frame.fn
			a1 = mem8[name + sapphire.AR_RETURNS + 1]
			a2 = mem64[stack + frame.length]
			a3 := line
			invoke direct_expr.immediate
			a0 = mem64[context + DirectCtx.ext_ctx]
			a1 := line
			invoke ext.emit_ret
			result = 1
		.done:
			t0 = mem64[stack + frame.saved]
			mem64[state + sapphire.ST_ACT_REG] = t0
		end
		ret
	end
_asset_prefix: byte "_asset", 0
_access_prefix: byte "_access", 0

contract emit_rodata_u64_table
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
emit_rodata_u64_table:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, label @ abi.s1, entries @ abi.s2, count @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			label = a1
			entries = a2
			count = a3
			a0 = ctx
			a1 = label
			a2 = entries
			a3 = count
			let alignment @ abi.arg5
			a4 = 8
			alignment = 1
			invoke rodata_data
			r0 = 1
		end
		ret
	end
_dl_rodata: byte "rodata", 0

contract intern_str_lit
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
intern_str_lit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, data @ abi.s1, length @ abi.s2, entry @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(label: u8[64], value: u64), align 16
			ctx = a0
			data = a1
			length = a2
			entry = mem64[ctx + DirectCtx.flags]
			while entry ~= 0 do
				t0 = mem64[entry + DirectString.length]
				if t0 == length then
					a0 = data
					a1 = mem64[entry + DirectString.bytes]
					a2 = length
					invoke equal_bytes
					if r0 ~= 0 then
						r0 = mem64[entry + DirectString.label]
						goto .done
					end
				end
				entry = mem64[entry + DirectString.next]
			end
			addr_stack @a0, frame.label
			a1 = 0
			a2 = 63
			addr.near @a3, _dl_string
			invoke sys.buf_append_cstr
			a1 = r0
			addr_stack @a0, frame.label
			a2 = 63
			a3 = mem64[ctx + DirectCtx.str_pool_id]
			t0 = a3
			t0 += 1
			mem64[ctx + DirectCtx.str_pool_id] = t0
			invoke sys.buf_append_u64
			a1 = r0
			addr_stack @a0, frame.label
			invoke copy_bytes
			mem64[stack + frame.value] = r0
			a0 = data
			a1 = length
			invoke copy_bytes
			data = r0
			a0 = DirectString.SIZE
			invoke sys.alloc
			entry = r0
			t0 = mem64[ctx + DirectCtx.flags]
			mem64[entry + DirectString.next] = t0
			mem64[entry + DirectString.bytes] = data
			mem64[entry + DirectString.length] = length
			t0 = mem64[stack + frame.value]
			mem64[entry + DirectString.label] = t0
			mem64[ctx + DirectCtx.flags] = entry
			a0 = ctx
			a1 = mem64[stack + frame.value]
			a2 = data
			a3 = length
			let alignment @ abi.arg5
			a4 = 1
			alignment = 1
			invoke rodata_data
			r0 = mem64[stack + frame.value]
		.done:
		end
		ret
	end
_dl_string: byte "__hydro_str_", 0

contract emit_prove_annot
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
emit_prove_annot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, kind @ abi.s1, line @ abi.s2, text @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			kind = a1
			line = a2
			text = a3
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			a1 = mem64[state + sapphire.ST_PROVE_ANNOT_CAP]
			if t0 >=u a1 then
				a0 = mem64[state + sapphire.ST_PROVE_ANNOTS]
				a1 = t0
				a2 = sapphire.PAN_SIZE
				a3 = t0
				a3 += 1
				invoke _grow_arena_array
				mem64[state + sapphire.ST_PROVE_ANNOTS] = r0
				mem64[state + sapphire.ST_PROVE_ANNOT_CAP] = r1
			end
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			a0 = t0
			a1 = sapphire.PAN_SIZE
			a0 *= a1
			a1 = mem64[state + sapphire.ST_PROVE_ANNOTS]
			a0 += a1
			t0 = mem64[ctx + DirectCtx.src_path]
			mem64[a0 + sapphire.PAN_FILE] = t0
			mem64[a0 + sapphire.PAN_LINE] = line
			mem64[a0 + sapphire.PAN_KIND] = kind
			mem64[a0 + sapphire.PAN_TEXT] = text
			t0 = 0
			mem64[a0 + sapphire.PAN_SIZE - 8] = t0
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			t0 += 1
			mem64[state + sapphire.ST_PROVE_ANNOT_LEN] = t0
			r0 = 1
		end
		ret
	end

contract rodata_data
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
rodata_data:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, label @ abi.s1, data @ abi.s2, count @ abi.s3, width @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved: u64, item: u64, index: u64), align 16
			ctx = a0
			label = a1
			data = a2
			count = a3
			width = a4
			mem64[stack + frame.index] = a5
			t0 = mem64[state + sapphire.ST_ACT_REG]
			mem64[stack + frame.saved] = t0
			a0 = mem64[ctx + DirectCtx.mod_idx]
			addr.near @a1, _dl_rodata
			invoke core_decl.find_or_create_region
			mem64[state + sapphire.ST_ACT_REG] = r0
			t0 = mem64[stack + frame.index]
			if t0 >u 1 then
				a0 = sapphire.STMT_ALIGN
				a1 = mem64[ctx + DirectCtx.src_path]
				a2 = 1
				a3 = mem64[ctx + DirectCtx.mod_idx]
				a4 = -1
				a5 = 64
				invoke core.add_stmt
				t0 = mem64[stack + frame.index]
				mem64[r0 + sapphire.SN_ARG1] = t0
			end
			a0 = sapphire.SYM_LABEL
			a1 = label
			a2 = mem64[ctx + DirectCtx.mod_idx]
			a3 = -1
			a4 = mem64[ctx + DirectCtx.src_path]
			a5 = 1
			invoke core.add_sym
			mem64[stack + frame.index] = r0
			a0 = sapphire.STMT_LABEL
			a1 = mem64[ctx + DirectCtx.src_path]
			a2 = 1
			a3 = mem64[ctx + DirectCtx.mod_idx]
			a4 = mem64[stack + frame.index]
			a5 = 64
			invoke core.add_stmt
			t0 = mem64[stack + frame.index]
			mem64[r0 + sapphire.SN_ARG1] = t0
			a0 = count
			if width == 1 then
				a0 = sapphire.DI_SIZE
			else
				a1 = sapphire.DI_SIZE
				a0 *= a1
			end
			invoke sys.alloc
			mem64[stack + frame.item] = r0
			t0 = 0
			mem64[stack + frame.index] = t0
			if width == 1 then
				t0 = 1
				mem64[r0 + sapphire.DI_KIND] = t0
				mem64[r0 + sapphire.DI_LINE] = t0
				mem64[r0 + sapphire.DI_PTR] = data
				mem64[r0 + sapphire.DI_LEN] = count
			else
			.loop:
				t0 = mem64[stack + frame.index]
				if t0 >=u count then
					goto .data
				end
				a0 = mem64[data + t0 * 8]
				a1 = 0
				a2 = 1
				a3 = mem64[ctx + DirectCtx.src_path]
				invoke expr.make_int
				mem64[stack + frame.item + 8] = r0
				a0 = mem64[stack + frame.index]
				a1 = sapphire.DI_SIZE
				a0 *= a1
				a1 = mem64[stack + frame.item]
				a0 += a1
				t0 = 0
				mem64[a0 + sapphire.DI_KIND] = t0
				t0 = 1
				mem64[a0 + sapphire.DI_LINE] = t0
				t0 = mem64[stack + frame.item + 8]
				mem64[a0 + sapphire.DI_PTR] = t0
				t0 = mem64[stack + frame.index]
				t0 += 1
				mem64[stack + frame.index] = t0
				goto .loop
			.data:
			end
			if width == 1 then
				t0 = 1
			else
				t0 = count
			end
			mem64[stack + frame.index] = t0
			a0 = sapphire.STMT_DATA
			a1 = mem64[ctx + DirectCtx.src_path]
			a2 = 1
			a3 = mem64[ctx + DirectCtx.mod_idx]
			a4 = -1
			a5 = 64
			invoke core.add_stmt
			mem64[r0 + sapphire.SN_ARG1] = width
			t0 = mem64[stack + frame.item]
			mem64[r0 + sapphire.SN_ARG2] = t0
			t0 = mem64[stack + frame.index]
			mem64[r0 + sapphire.SN_ARG3] = t0
			t0 = mem64[stack + frame.saved]
			mem64[state + sapphire.ST_ACT_REG] = t0
			r0 = 1
		end
		ret
	end

contract _image_root
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_root:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, node @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx := a0
			a1 = mem64[ctx + DirectCtx.root_node]
			invoke hydro_node
			node = mem32[result + defs.AstNode.a]
			while node ~= 0 do
				a0 := ctx
				a1 := node
				invoke hydro_node
				t0 = mem32[result + defs.AstNode.kind]
				if t0 == defs.NK_IMAGE then
					a0 := ctx
					a1 := node
					invoke _lower_image
					if result == 0 then
						goto .done
					end
				end
				a0 := ctx
				a1 := node
				invoke hydro_node
				node = mem32[result + defs.AstNode.next]
			end
			result = 1
		.done:
		end
		ret
	end

contract _image_field
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_field:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, node @ abi.s1, kind @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx := a0
			node := a1
			kind := a2
			while node ~= 0 do
				a0 := ctx
				a1 := node
				invoke hydro_node
				t0 = mem32[result + defs.AstNode.op]
				if t0 == kind then
					result = mem32[result + defs.AstNode.a]
					goto .done
				end
				node = mem32[result + defs.AstNode.next]
			end
			result = 0
		.done:
		end
		ret
	end

contract _image_ref
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_ref:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, result @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let ctx @ abi.s0, node @ abi.s1, owner @ abi.s2, is_region @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(name: u64, line: u64), align 16
			ctx := a0
			node := a1
			is_region := a2
			mem64[stack + frame.line] = a3
			owner = mem64[ctx + DirectCtx.mod_idx]
			if node == 0 then
				goto .missing
			end
			a0 := ctx
			a1 := node
			invoke hydro_node
			node := result
			t0 = mem32[node + defs.AstNode.line]
			mem64[stack + frame.line] = t0
			t0 = mem32[node + defs.AstNode.a]
			if t0 ~= 0 then
				a0 = mem64[node + defs.AstNode.ptr]
				a1 = mem64[node + defs.AstNode.len]
				invoke copy_bytes
				a1 := result
				a0 := owner
				invoke core.find_mod_alias
				if result <s 0 then
					goto .missing
				end
				owner := result
				a0 := ctx
				a1 = mem32[node + defs.AstNode.a]
				invoke hydro_node
				node := result
			end
			a0 = mem64[node + defs.AstNode.ptr]
			a1 = mem64[node + defs.AstNode.len]
			invoke copy_bytes
			mem64[stack + frame.name] = result
			a1 := result
			a0 := owner
			if is_region ~= 0 then
				invoke core_decl.find_region
			else
				invoke core.find_ordinary_sym
			end
			if result <s 0 then
				goto .missing
			end
			if is_region == 0 then
				a0 := result
				invoke core.resolve_alias_sym
				if result <s 0 then
					goto .missing
				end
				node := result
				a0 := node
				invoke core.sym_ptr
				owner = mem64[result + sapphire.SM_MOD]
				result := node
			end
			r1 := owner
			goto .done
		.missing:
			a0 = mem64[ctx + DirectCtx.src_path]
			a1 = mem64[stack + frame.line]
			addr.near @a2, _dl_image_ref
			invoke sys.diag_err
			result = -1
			r1 = -1
		.done:
		end
		ret
	end

contract _image_label
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, result @ abi.ret0
		let mid @ abi.s0, name @ abi.s1, placed @ abi.s2, sid @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			mid := a0
			name := a1
			placed := a2
			a0 := mid
			invoke core.mod_ptr
			a4 = mem64[result + sapphire.MOD_PATH]
			a0 = sapphire.SYM_LABEL
			a1 := name
			a2 := mid
			a3 = -1
			a5 = 1
			invoke core.add_sym
			sid := result
			if placed ~= 0 then
				a1 := sid
				a0 := mid
				invoke root_label
			end
			result := sid
		end
		ret
	end

contract _image_align
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_align:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, result @ abi.ret0, t0 @ abi.t0
		let mid @ abi.s0, path @ abi.s1, alignment @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			mid := a0
			path := a1
			alignment := a2
			a0 = sapphire.STMT_ALIGN
			a1 := path
			a2 = 1
			a3 := mid
			a4 = -1
			a5 = 64
			invoke core.add_stmt
			mem64[result + sapphire.SN_ARG1] = alignment
			t0 = 0
			mem64[result + sapphire.SN_ARG2] = t0
		end
		ret
	end

contract _image_param
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_param:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, result @ abi.ret0
		let reg @ abi.s0, name @ abi.s1, value @ abi.s2, owner @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			reg := a0
			name := a1
			value := a2
			owner := a3
			path := a4
			a0 := value
			a1 = 1
			a2 := path
			invoke expr.make_priv_sym
			a2 := result
			a0 := reg
			a1 := name
			a3 := owner
			invoke root_param
		end
		ret
	end

contract _image_size
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_size:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, result @ abi.ret0
		let reg @ abi.s0, name @ abi.s1, first @ abi.s2, last @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lhs: u64, owner: u64), align 16
			reg := a0
			name := a1
			first := a2
			last := a3
			path := a4
			mem64[stack + frame.owner] = a5
			a0 := last
			a1 = 1
			a2 := path
			invoke expr.make_priv_sym
			mem64[stack + frame.lhs] = result
			a0 := first
			a1 = 1
			a2 := path
			invoke expr.make_priv_sym
			first := result
			a0 = sapphire.EXPR_BINARY
			a1 = 1
			a2 := path
			invoke expr.make_node
			last := result
			a0 = sapphire.TOK_MINUS
			mem32[last + sapphire.EX_OP] = a0:32
			mem64[last + sapphire.EX_B] = first
			a0 = mem64[stack + frame.lhs]
			mem64[last + sapphire.EX_A] = a0
			a2 := last
			a0 := reg
			a1 := name
			a3 = mem64[stack + frame.owner]
			invoke root_param
		end
		ret
	end

contract _image_order
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_image_order:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let first @ abi.s0, last @ abi.s1, reg @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			first := a0
			last := a1
			reg := a2
			a0 := first
			invoke core.sym_ptr
			t0 = mem64[result + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_LABEL then
				goto .bad
			end
			t0 = mem64[result + sapphire.SM_REG_IDX]
			if t0 ~= reg then
				goto .bad
			end
			first = mem64[result + sapphire.SM_ORDER]
			a0 := last
			invoke core.sym_ptr
			t0 = mem64[result + sapphire.SM_KIND]
			if t0 ~= sapphire.SYM_LABEL then
				goto .bad
			end
			t0 = mem64[result + sapphire.SM_REG_IDX]
			if t0 ~= reg then
				goto .bad
			end
			last = mem64[result + sapphire.SM_ORDER]
			if first >u last then
				goto .bad
			end
			result = 1
			goto .done
		.bad:
			result = 0
		.done:
		end
		ret
	end

contract _lower_image
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_lower_image:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, result @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, node @ abi.s1, mid @ abi.s2, host @ abi.s3, reg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pia: u8[64], labels: u64[8], fields: u64[8], path: u64, alignment: u64, page: u64, entry: u64, owner: u64, imports: u64, index: u64, line: u64), align 16
			ctx := a0
			mid = mem64[ctx + DirectCtx.mod_idx]
			a0 := ctx
			invoke hydro_node
			node := result
			t0 = mem32[node + defs.AstNode.line]
			mem64[stack + frame.line] = t0
			t0 = -1
			mem64[stack + frame.imports] = t0
			t0 = mem64[ctx + DirectCtx.image_present]
			if t0 ~= 0 then
				goto .duplicate
			end
			t0 = mem32[node + defs.AstNode.a]
			if t0 == 0 then
				goto .bad
			end
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 ~= sapphire.FMT_RAW then
				goto .flat
			end
			a0 := mid
			invoke core.mod_ptr
			t0 = mem64[result + sapphire.MOD_PATH]
			mem64[stack + frame.path] = t0
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_DARWIN_A64 then
				movi @t0, 16384
			else
				movi @t0, 4096
			end
			mem64[stack + frame.page] = t0
			mem64[stack + frame.alignment] = t0
			a0 := ctx
			a1 = mem32[node + defs.AstNode.a]
			a2 = defs.IMAGE_ALIGN
			invoke _image_field
			if result ~= 0 then
				a1 := result
				a0 := ctx
				invoke hydro_node
				t0 = mem64[result + defs.AstNode.val]
				t1 = mem64[stack + frame.page]
				t1 -= 1
				t1 &= t0
				if t1 ~= 0 then
					goto .align
				end
				t1 = mem64[stack + frame.page]
				if t0 <u t1 then
					goto .align
				end
				movi @t1, 0x400000
				if t0 >u t1 then
					goto .align
				end
				mem64[stack + frame.alignment] = t0
			end
			a0 = 1
		.loop_fields:
			if a0 >u 7 then
				goto .fields_done
			end
			mem64[stack + frame.index] = a0
			if a0 ~= defs.IMAGE_ALIGN then
				a2 := a0
				a0 := ctx
				a1 = mem32[node + defs.AstNode.a]
				invoke _image_field
				t0 = mem64[stack + frame.index]
				addr_stack @t1, frame.fields
				mem64[t1 + t0 * 8] = result
			end
			a0 = mem64[stack + frame.index]
			a0 += 1
			goto .loop_fields
		.fields_done:
			a0 = mem64[stack + frame.fields + defs.IMAGE_ENTRY * 8]
			if a0 == 0 then
				goto .bad
			end
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_WIN64_X64 then
				goto .platform_refs
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				goto .platform_refs
			end
			t0 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_START * 8]
			t1 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_END * 8]
			t0 |= t1
			t1 = mem64[stack + frame.fields + defs.IMAGE_IAT_START * 8]
			t0 |= t1
			t1 = mem64[stack + frame.fields + defs.IMAGE_IAT_END * 8]
			t0 |= t1
			if t0 ~= 0 then
				goto .nonwindows
			end
		.platform_refs:
			a0 := ctx
			a1 = mem64[stack + frame.fields + defs.IMAGE_ENTRY * 8]
			a2 = 0
			a3 = mem64[stack + frame.line]
			invoke _image_ref
			if result <s 0 then
				goto .bad
			end
			mem64[stack + frame.entry] = result
			mem64[stack + frame.owner] = r1
			a0 := result
			invoke core.sym_ptr
			t0 = mem64[result + sapphire.SM_REG_IDX]
			if t0 <s 0 then
				goto .entry
			end
			a0 := t0
			invoke core.reg_ptr
			a0 := result
			invoke linkplan.classify_region
			if result ~= sapphire.LINK_CLS_TEXT then
				goto .entry
			end
			a0 = mem64[stack + frame.fields + defs.IMAGE_IMPORTS * 8]
			if a0 ~= 0 then
				a1 := a0
				a0 := ctx
				a2 = 1
				a3 = mem64[stack + frame.line]
				invoke _image_ref
				if result <s 0 then
					goto .bad
				end
				mem64[stack + frame.imports] = result
				a0 := result
				invoke core.reg_ptr
				t0 = mem64[result + sapphire.RG_ATTRS]
				movi @t1, sapphire.REG_ATTR_EXEC | sapphire.REG_ATTR_WRITE | sapphire.REG_ATTR_NOBITS | sapphire.REG_ATTR_ADDRESS
				t0 &= t1
				if t0 ~= 0 then
					goto .imports
				end
			end
			t0 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_START * 8]
			t1 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_END * 8]
			t0 |= t1
			t1 = mem64[stack + frame.fields + defs.IMAGE_IAT_START * 8]
			t0 |= t1
			t1 = mem64[stack + frame.fields + defs.IMAGE_IAT_END * 8]
			t0 |= t1
			if t0 ~= 0 then
				t1 = mem64[stack + frame.imports]
				if t1 <s 0 then
					goto .no_imports
				end
			end
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_WIN64_X64 then
				goto .windows
			end
			if t0 == sapphire.ABI_WIN64_A64 then
			.windows:
				t0 = mem64[stack + frame.imports]
				if t0 >=s 0 then
					a0 = defs.IMAGE_IMPORT_START
				.loop_refs:
					if a0 >u defs.IMAGE_IAT_END then
						goto .refs_done
					end
					mem64[stack + frame.index] = a0
					addr_stack @t0, frame.fields
					a1 = mem64[t0 + a0 * 8]
					if a1 == 0 then
						goto .refs
					end
					a0 := ctx
					a2 = 0
					a3 = mem64[stack + frame.line]
					invoke _image_ref
					if result <s 0 then
						goto .bad
					end
					t1 := result
					a0 = mem64[stack + frame.index]
					addr_stack @t0, frame.fields
					mem64[t0 + a0 * 8] = t1
					a0 += 1
					goto .loop_refs
				.refs_done:
					a0 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_START * 8]
					a1 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_END * 8]
					a2 = mem64[stack + frame.imports]
					invoke _image_order
					if result == 0 then
						goto .order
					end
					a0 = mem64[stack + frame.fields + defs.IMAGE_IAT_START * 8]
					a1 = mem64[stack + frame.fields + defs.IMAGE_IAT_END * 8]
					a2 = mem64[stack + frame.imports]
					invoke _image_order
					if result == 0 then
						goto .order
					end
				end
			end
			a0 = mem64[stack + frame.path]
			addr.near @a1, _dl_host
			invoke core_decl.resolve_inc_path
			mem64[stack + frame.pia] = result
			t0 = mem64[stack + frame.path]
			mem64[stack + frame.pia + 8] = t0
			t0 = 0
			mem64[stack + frame.pia + 16] = t0
			mem64[stack + frame.pia + 32] = t0
			t0 = 64
			mem64[stack + frame.pia + 24] = t0
			addr.near @t0, _dl_host_alias
			mem64[stack + frame.pia + 40] = t0
			t0 = 1
			mem64[stack + frame.pia + 48] = t0
			mem64[stack + frame.pia + 56] = t0
			addr_stack @a0, frame.pia
			invoke core.parse_include_ex
			if result == 0 then
				goto .bad
			end
			host := r1
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_DARWIN_A64 then
				movi @t0, 0x100000000
			elseif t0 == sapphire.ABI_DARWIN_X64 then
				movi @t0, 0x100000000
			elseif t0 == sapphire.ABI_WIN64_X64 then
				t0 = 0
			elseif t0 == sapphire.ABI_WIN64_A64 then
				t0 = 0
			else
				movi @t0, 0x400000
			end
			mem64[state + sapphire.ST_ORG] = t0
			t0 = 1
			mem64[state + sapphire.ST_HAS_ORG] = t0
			addr.near @a0, _dl_image
			a1 = mem64[stack + frame.path]
			a2 = mem64[stack + frame.line]
			invoke linkplan.get_or_create_plan
			// The entry symbol itself is already resolved; add it by name to keep link reports.
			a0 := result
			a1 = mem64[stack + frame.owner]
			a3 = mem64[stack + frame.path]
			a4 = mem64[stack + frame.line]
			mem64[stack + frame.index] = a0
			a0 = mem64[stack + frame.entry]
			invoke core.sym_ptr
			a2 = mem64[result + sapphire.SM_NAME]
			a1 = mem64[stack + frame.owner]
			a0 = mem64[stack + frame.index]
			invoke linkplan.add_plan_root
			if result == 0 then
				goto .bad
			end
			a0 = 1
		.loop_labels:
			if a0 >=u 8 then
				goto .labels_done
			end
			mem64[stack + frame.index] = a0
			if a0 == 1 then
				addr.near @a1, _dl_image_text_start
			elseif a0 == 2 then
				addr.near @a1, _dl_text_end
			elseif a0 == 3 then
				addr.near @a1, _dl_image_rodata_start
			elseif a0 == 4 then
				addr.near @a1, _dl_image_rodata_end
			elseif a0 == 5 then
				addr.near @a1, _dl_data_start
			elseif a0 == 6 then
				addr.near @a1, _dl_data_end
			else
				addr.near @a1, _dl_mem_end
			end
			a0 := mid
			a2 = 0
			invoke _image_label
			t1 := result
			a0 = mem64[stack + frame.index]
			addr_stack @t0, frame.labels
			mem64[t0 + a0 * 8] = t1
			a0 += 1
			goto .loop_labels
		.labels_done:
			a0 := mid
			a1 = mem64[stack + frame.labels + 8]
			invoke root_label
			a0 := host
			addr.near @a1, _dl_image_header
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_WIN64_X64 then
				addr.near @a1, _dl_header
			elseif t0 == sapphire.ABI_WIN64_A64 then
				addr.near @a1, _dl_header
			elseif t0 == sapphire.ABI_DARWIN_X64 then
				addr.near @a1, _dl_header
			elseif t0 == sapphire.ABI_DARWIN_A64 then
				addr.near @a1, _dl_header
			end
			invoke core_decl.find_region
			reg := result
			a0 := host
			addr.near @a1, _dl_start
			invoke core.find_ordinary_sym
			a2 := result
			a0 := reg
			addr.near @a1, _dl_entry
			a3 := host
			a4 = mem64[stack + frame.path]
			invoke _image_param
			a0 = 0
		.loop_params:
			if a0 >=u 5 then
				goto .params_done
			end
			mem64[stack + frame.index] = a0
			if a0 == 0 then
				addr.near @a1, _dl_text_end
				a2 = mem64[stack + frame.labels + 16]
			elseif a0 == 1 then
				addr.near @a1, _dl_image_rodata_end
				a2 = mem64[stack + frame.labels + 32]
			elseif a0 == 2 then
				addr.near @a1, _dl_data_start
				a2 = mem64[stack + frame.labels + 40]
			elseif a0 == 3 then
				addr.near @a1, _dl_data_end
				a2 = mem64[stack + frame.labels + 48]
			else
				addr.near @a1, _dl_mem_end
				a2 = mem64[stack + frame.labels + 56]
			end
			a0 := reg
			a3 := mid
			a4 = mem64[stack + frame.path]
			invoke _image_param
			a0 = mem64[stack + frame.index]
			a0 += 1
			goto .loop_params
		.params_done:
			a0 = mem64[stack + frame.alignment]
			a1 = 0
			a2 = 1
			a3 = mem64[stack + frame.path]
			invoke expr.make_int
			a2 := result
			a0 := reg
			addr.near @a1, _dl_image_page
			a3 := mid
			invoke root_param
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_WIN64_X64 then
				goto .win_params
			end
			if t0 == sapphire.ABI_WIN64_A64 then
			.win_params:
				a0 := reg
				addr.near @a1, _dl_image_rdata_start
				a2 = mem64[stack + frame.labels + 24]
				a3 := mid
				a4 = mem64[stack + frame.path]
				invoke _image_param
				a0 := reg
				addr.near @a1, _dl_image_rdata_end
				a2 = mem64[stack + frame.labels + 32]
				a3 := mid
				a4 = mem64[stack + frame.path]
				invoke _image_param
				t0 = mem64[stack + frame.imports]
				if t0 >=s 0 then
					a0 := reg
					addr.near @a1, _dl_image_import_rva
					a2 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_START * 8]
					a3 := mid
					a4 = mem64[stack + frame.path]
					invoke _image_param
					a0 := reg
					addr.near @a1, _dl_image_iat_rva
					a2 = mem64[stack + frame.fields + defs.IMAGE_IAT_START * 8]
					a3 := mid
					a4 = mem64[stack + frame.path]
					invoke _image_param
					a0 := reg
					addr.near @a1, _dl_image_import_size
					a2 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_START * 8]
					a3 = mem64[stack + frame.fields + defs.IMAGE_IMPORT_END * 8]
					a4 = mem64[stack + frame.path]
					a5 := mid
					invoke _image_size
					a0 := reg
					addr.near @a1, _dl_image_iat_size
					a2 = mem64[stack + frame.fields + defs.IMAGE_IAT_START * 8]
					a3 = mem64[stack + frame.fields + defs.IMAGE_IAT_END * 8]
					a4 = mem64[stack + frame.path]
					a5 := mid
					invoke _image_size
				end
			end
			a0 := reg
			invoke core_decl.emit_region_into_current
			a0 := host
			addr.near @a1, _dl_start_main
			invoke core_decl.find_region
			reg := result
			a0 := reg
			addr.near @a1, _dl_entry_fn
			a2 = mem64[stack + frame.entry]
			a3 = mem64[stack + frame.owner]
			a4 = mem64[stack + frame.path]
			invoke _image_param
			a0 := reg
			invoke core_decl.emit_region_into_current
			addr.near @a0, _dl_image
			addr.near @a1, _dl_text
			a2 = mem64[stack + frame.path]
			a3 = mem64[stack + frame.line]
			invoke linkplan.emit_plan_section
			a0 := mid
			a1 = mem64[stack + frame.labels + 16]
			invoke root_label
			a0 := mid
			a1 = mem64[stack + frame.path]
			a2 = mem64[stack + frame.alignment]
			invoke _image_align
			a0 := mid
			a1 = mem64[stack + frame.labels + 24]
			invoke root_label
			addr.near @a0, _dl_image
			addr.near @a1, _dl_rodata
			a2 = mem64[stack + frame.path]
			a3 = mem64[stack + frame.line]
			invoke linkplan.emit_plan_section
			t0 = mem64[stack + frame.imports]
			if t0 >=s 0 then
				a0 := t0
				invoke core_decl.emit_region_into_current
			else
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 == sapphire.ABI_WIN64_X64 then
					goto .footer
				end
				if t0 == sapphire.ABI_WIN64_A64 then
				.footer:
					a0 := host
					addr.near @a1, _dl_footer
					invoke core_decl.find_region
					a0 := result
					invoke core_decl.emit_region_into_current
				end
			end
			a0 := mid
			a1 = mem64[stack + frame.labels + 32]
			invoke root_label
			a0 := mid
			a1 = mem64[stack + frame.path]
			a2 = mem64[stack + frame.alignment]
			invoke _image_align
			a0 := mid
			a1 = mem64[stack + frame.labels + 40]
			invoke root_label
			addr.near @a0, _dl_image
			addr.near @a1, _dl_data
			a2 = mem64[stack + frame.path]
			a3 = mem64[stack + frame.line]
			invoke linkplan.emit_plan_section
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_WIN64_X64 then
				goto .pe_raw
			end
			if t0 == sapphire.ABI_WIN64_A64 then
			.pe_raw:
				a0 := mid
				a1 = mem64[stack + frame.path]
				movi @a2, 0x200
				invoke _image_align
			end
			a0 := mid
			a1 = mem64[stack + frame.labels + 48]
			invoke root_label
			addr.near @a0, _dl_image
			addr.near @a1, _dl_bss
			a2 = mem64[stack + frame.path]
			a3 = mem64[stack + frame.line]
			invoke linkplan.emit_plan_section
			a0 := mid
			a1 = mem64[stack + frame.labels + 56]
			invoke root_label
			t0 = 1
			mem64[ctx + DirectCtx.image_present] = t0
			result = 1
			goto .done
		.duplicate:
			addr.near @a2, _dl_image_dup
			goto .error
		.flat:
			addr.near @a2, _dl_image_flat
			goto .error
		.align:
			addr.near @a2, _dl_image_align
			goto .error
		.refs:
			addr.near @a2, _dl_image_dirs
			goto .error
		.no_imports:
			addr.near @a2, _dl_image_no_imports
			goto .error
		.nonwindows:
			addr.near @a2, _dl_image_nonwindows
			goto .error
		.order:
			addr.near @a2, _dl_image_order
			goto .error
		.entry:
			addr.near @a2, _dl_image_entry
			goto .error
		.imports:
			addr.near @a2, _dl_image_import_attrs
		.error:
			a0 = mem64[ctx + DirectCtx.src_path]
			a1 = mem64[stack + frame.line]
			invoke sys.diag_err
		.bad:
			result = 0
		.done:
		end
		ret
	end

_dl_image_text_start: byte "text_start", 0
_dl_image_rodata_start: byte "rodata_start", 0
_dl_image_rodata_end: byte "rodata_end", 0
_dl_image_header: byte "header_custom", 0
_dl_image_page: byte "page_align", 0
_dl_image_rdata_start: byte "rdata_start", 0
_dl_image_rdata_end: byte "rdata_end", 0
_dl_image_import_rva: byte "import_rva", 0
_dl_image_import_size: byte "import_size", 0
_dl_image_iat_rva: byte "iat_rva", 0
_dl_image_iat_size: byte "iat_size", 0
_dl_image_ref: byte "unresolved image symbol or region", 0
_dl_image_dup: byte "duplicate image declaration", 0
_dl_image_flat: byte "image placement requires flat executable output", 0
_dl_image_align: byte "image alignment must be a positive power of two, a multiple of the platform page size, and at most 0x400000", 0
_dl_image_dirs: byte "Windows image imports require import_start, import_end, iat_start and iat_end", 0
_dl_image_no_imports: byte "image directory references require imports", 0
_dl_image_nonwindows: byte "image directory references are only supported on Windows", 0
_dl_image_order: byte "image directory endpoints must be labels in the imports region with end >= start", 0
_dl_image_entry: byte "image entry must reference executable code", 0
_dl_image_root_only: byte "image placement is only allowed in the root module", 0
_dl_image_import_attrs: byte "image imports must be read-only file-backed data", 0

contract root_entry
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
root_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let mid @ abi.s0, host @ abi.s1, plan @ abi.s2, regid @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(path: u64, labels: u64[4], index: u64, name: u64), align 16
			mid = a0
			host = a1
			a0 = mid
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_PATH]
			mem64[stack + frame.path] = t0
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_DARWIN_A64 then
				movi @t0, 0x100000000
			elseif t0 == sapphire.ABI_DARWIN_X64 then
				movi @t0, 0x100000000
			elseif t0 == sapphire.ABI_WIN64_X64 then
				t0 = 0
			elseif t0 == sapphire.ABI_WIN64_A64 then
				t0 = 0
			else
				movi @t0, 0x400000
			end
			mem64[state + sapphire.ST_ORG] = t0
			t0 = 1
			mem64[state + sapphire.ST_HAS_ORG] = t0
			addr.near @a0, _dl_image
			a1 = mem64[stack + frame.path]
			a2 = 1
			invoke linkplan.get_or_create_plan
			plan = r0
			a0 = plan
			a1 = mid
			addr.near @a2, _dl_main
			a3 = mem64[stack + frame.path]
			a4 = 1
			invoke linkplan.add_plan_root
			if r0 == 0 then
				goto .bad
			end
			a0 = host
			addr.near @a1, _dl_header
			invoke core_decl.find_region
			regid = r0
			a0 = host
			addr.near @a1, _dl_start
			invoke core.find_ordinary_sym
			a0 := r0
			a1 = 1
			a2 = mem64[stack + frame.path]
			invoke expr.make_priv_sym
			t0 = r0
			a0 = regid
			addr.near @a1, _dl_entry
			a2 = t0
			a3 = mid
			invoke root_param
			a0 = 0
		.loop_labels:
			if a0 >=u 4 then
				goto .labels_done
			end
			mem64[stack + frame.index] = a0
			if a0 == 0 then
				addr.near @a1, _dl_text_end
			elseif a0 == 1 then
				addr.near @a1, _dl_data_start
			elseif a0 == 2 then
				addr.near @a1, _dl_data_end
			else
				addr.near @a1, _dl_mem_end
			end
			a0 = sapphire.SYM_LABEL
			a2 = mid
			a3 = -1
			a4 = mem64[stack + frame.path]
			a5 = 1
			invoke core.add_sym
			mem64[stack + frame.name] = r0
			a0 = mem64[stack + frame.index]
			t0 = mem64[stack + frame.name]
			addr_stack @a1, frame.labels
			mem64[a1 + a0 * 8] = t0
			a0 += 1
			goto .loop_labels
		.labels_done:
			a0 = 0
		.loop_params:
			if a0 >=u 4 then
				goto .params_done
			end
			mem64[stack + frame.index] = a0
			if a0 == 0 then
				addr.near @a1, _dl_text_end
			elseif a0 == 1 then
				addr.near @a1, _dl_data_start
			elseif a0 == 2 then
				addr.near @a1, _dl_data_end
			else
				addr.near @a1, _dl_mem_end
			end
			mem64[stack + frame.name] = a1
			addr_stack @a1, frame.labels
			a0 = mem64[a1 + a0 * 8]
			a1 = 1
			a2 = mem64[stack + frame.path]
			invoke expr.make_priv_sym
			t0 = r0
			a0 = regid
			a1 = mem64[stack + frame.name]
			a2 = t0
			a3 = mid
			invoke root_param
			a0 = mem64[stack + frame.index]
			a0 += 1
			goto .loop_params
		.params_done:
			a0 = regid
			invoke core_decl.emit_region_into_current
			a0 = host
			addr.near @a1, _dl_start_main
			invoke core_decl.find_region
			regid = r0
			a0 = mid
			addr.near @a1, _dl_main
			invoke core.find_ordinary_sym
			a0 := r0
			a1 = 1
			a2 = mem64[stack + frame.path]
			invoke expr.make_priv_sym
			t0 = r0
			a0 = regid
			addr.near @a1, _dl_entry_fn
			a2 = t0
			a3 = mid
			invoke root_param
			a0 = regid
			invoke core_decl.emit_region_into_current
			addr.near @a0, _dl_image
			addr.near @a1, _dl_text
			a2 = mem64[stack + frame.path]
			a3 = 1
			invoke linkplan.emit_plan_section
			addr.near @a0, _dl_image
			addr.near @a1, _dl_rodata
			a2 = mem64[stack + frame.path]
			a3 = 1
			invoke linkplan.emit_plan_section
			a0 = mid
			a1 = mem64[stack + frame.labels]
			invoke root_label
			a0 = sapphire.STMT_ALIGN
			a1 = mem64[stack + frame.path]
			a2 = 1
			a3 = mid
			a4 = -1
			a5 = 64
			invoke core.add_stmt
			movi @t0, 4096
			a1 = mem64[state + sapphire.ST_ABI]
			if a1 == sapphire.ABI_DARWIN_A64 then
				movi @t0, 16384
			end
			mem64[r0 + sapphire.SN_ARG1] = t0
			t0 = 0
			mem64[r0 + sapphire.SN_ARG2] = t0
			a0 = mid
			a1 = mem64[stack + frame.labels + 8]
			invoke root_label
			addr.near @a0, _dl_image
			addr.near @a1, _dl_data
			a2 = mem64[stack + frame.path]
			a3 = 1
			invoke linkplan.emit_plan_section
			a0 = mid
			a1 = mem64[stack + frame.labels + 16]
			invoke root_label
			addr.near @a0, _dl_image
			addr.near @a1, _dl_bss
			a2 = mem64[stack + frame.path]
			a3 = 1
			invoke linkplan.emit_plan_section
			a0 = mid
			a1 = mem64[stack + frame.labels + 24]
			invoke root_label
			a0 = host
			addr.near @a1, _dl_footer
			invoke core_decl.find_region
			a0 := r0
			invoke core_decl.emit_region_into_current
			r0 = 1
			r1 = mid
			goto .done
		.bad:
			r0 = 0
			r1 = -1
		.done:
		end
		ret
	end
_dl_image: byte "image", 0
_dl_main: byte "main", 0
_dl_header: byte "header", 0
_dl_start: byte "_start", 0
_dl_start_main: byte "start_main", 0
_dl_entry: byte "entry", 0
_dl_entry_fn: byte "entry_fn", 0
_dl_text_end: byte "text_end", 0
_dl_data_start: byte "data_start", 0
_dl_data_end: byte "data_end", 0
_dl_mem_end: byte "mem_end", 0
_dl_text: byte "text", 0
_dl_data: byte "data", 0
_dl_bss: byte "bss", 0
_dl_footer: byte "footer", 0

contract root_param
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
root_param:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let name @ abi.s0, value @ abi.s1, mod @ abi.s2, regid @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			regid = a0
			name = a1
			value = a2
			mod = a3
			a0 = regid
			invoke core.reg_ptr
			regid = r0
			t0 = mem64[regid + sapphire.RG_PARAMS]
			t1 = mem64[regid + sapphire.RG_PARAM_LEN]
			while t1 ~= 0 do
				a0 = mem64[t0 + sapphire.RP_NAME]
				a1 = name
				invoke sys.streq
				if r0 ~= 0 then
					mem64[t0 + sapphire.RP_ARG] = value
					mem64[t0 + sapphire.RP_ARG_MOD] = mod
					t1 = -1
					mem64[t0 + sapphire.RP_ARG_SCOPE] = t1
					mem64[t0 + sapphire.RP_ARG_REGION] = t1
					goto .done
				end
				t0 += sapphire.RP_SIZE
				t1 -= 1
			end
		.done:
		end
		ret
	end

contract root_label
	inputs abi.arg0, abi.arg1, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
root_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0
		let mid @ abi.s0, sid @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			mid = a0
			sid = a1
			a0 = mid
			invoke core.mod_ptr
			a1 = mem64[r0 + sapphire.MOD_PATH]
			a0 = sapphire.STMT_LABEL
			a2 = 1
			a3 = mid
			a4 = sid
			a5 = 64
			invoke core.add_stmt
			mem64[r0 + sapphire.SN_ARG1] = sid
		end
		ret
	end
