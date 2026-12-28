// Sapphire Formal Verification Engine (`sapphire prove`)
// CFG construction, linear-size SSA path-merging, QF_ABV VC generation,
// memory/arithmetic safety proofs, Z3 discharge & concrete counterexample extraction.
// 100% portable across sysv_x64, aapcs64, and darwin_a64; zero artificial limits or caps.

PST_PROVEN     = 0
PST_VIOLATED   = 1
PST_UNPROVEN   = 2
PST_BOUNDED_OK = 3
PST_TRUSTED    = 4
PST_EXCLUDED   = 5

// Internal matrix framing; does not opt ordinary --prove into verified-only checks.
PROVEF_MATRIX = 64

VCK_ENSURES   = 1
VCK_ASSERT    = 2
VCK_MEM_RD    = 3
VCK_MEM_WR    = 4
VCK_ARITH_DIV = 5
VCK_ARITH_OVF = 6
VCK_INV_INIT  = 7
VCK_INV_STEP  = 8
VCK_DECREASES = 9
VCK_CALL_REQ  = 10
VCK_TRANSLATION = 11

SOLVE_UNSAT   = 0
SOLVE_SAT     = 1
SOLVE_UNKNOWN = 2
SOLVE_TIMEOUT = 3
SOLVE_DISAGREE = 4

solver_disagreement: byte "solver disagreement: embedded vs external", 0
json_solver: byte ",\"solver\":", 0
text_solver: byte " (solver: ", 0
solver_static: byte "static", 0
zero_witness: byte "all inputs = 0", 0
solver_missing: byte "unavailable", 0
align 4

struct RegionSpec
	base: u64
	len:  u64
	line: u64
end
assert RegionSpec.SIZE == 24

struct DisjSpec
	b1:   u64
	l1:   u64
	b2:   u64
	l2:   u64
	line: u64
end
assert DisjSpec.SIZE == 40

struct VcRec
	bool_id: u64
	line:    u64
	kind:    u64
	file:    u64
	clause: u64
	stmt: u64
	predicate: u64 // Residual ensures expression, then its direct term.
end
assert VcRec.SIZE == 56

struct InEdge
	pc_id:   u64
	regs:    u64[32]
	flg_z:   u64
	flg_n:   u64
	flg_c:   u64
	flg_v:   u64
	mem_ver: u64
	stmt: u64
end
assert InEdge.SIZE == 312

struct AnnotBind
	kind: u64
	expr: u64
	file: u64
	line: u64
end
assert AnnotBind.SIZE == 32

struct CfgNode
	stmt_idx:     u64
	succ0:        u64
	succ1:        u64
	color:        u64
	is_hdr:       u64
	is_back0:     u64
	is_back1:     u64
	in_edges:     u64
	in_len:       u64
	in_cap:       u64
	annots:       u64
	annot_len:    u64
	annot_cap:    u64
	inv_arr:      u64     // VExpr** for loop header invariants
	inv_len:      u64
	inv_cap:      u64
	inv_lines:    u64     // ProveAnnot**
	inv_l_cap:    u64
	dec_expr:     u64     // VExpr* for loop header decreases measure
	dec_line:     u64
	dec_start_id: u64     // SSA t_<id> snapshot at loop header
	mod_regs:     u64     // bitmask of GP regs written in loop body
	mod_mem:      u64     // 1 if loop body writes memory or calls
	next_edges:   u64     // InEdge* staging list for --bmc iteration unrolling
	next_len:     u64
	next_cap:     u64
end
assert CfgNode.SIZE == 208

struct ProveCtx
	cfg:          u64     // CliCfg*
	actx:         u64     // AdviseCtx*
	sym2stmt:     u64     // AC_SYM2STMT
	solver_path:  u64     // resolved solver path (or 0 if --emit-smt only)
	timeout_ms:   u64
	ct_idx:       u64     // current contract index
	cd:           u64     // current ContractDecl*
	arch:         u64
	abi:          u64
	nregs:        u64     // 16 (x86-64) or 32 (AArch64)
	sp_reg:       u64     // 4 (x86-64) or 31 (AArch64)
	req_arr:      u64     // VExpr**
	req_len:      u64
	req_cap:      u64
	ens_arr:      u64     // VExpr**
	ens_len:      u64
	ens_cap:      u64
	ens_lines:    u64     // ProveClause**
	rd_arr:       u64     // RegionSpec*
	rd_len:       u64
	rd_cap:       u64
	wr_arr:       u64     // RegionSpec*
	wr_len:       u64
	wr_cap:       u64
	dj_arr:       u64     // DisjSpec*
	dj_len:       u64
	dj_cap:       u64
	stmt2node:    u64     // i64[stmt_len]: local node_id or -1
	nodes:        u64     // CfgNode*
	node_len:     u64
	node_cap:     u64
	topo:         u64     // u64* topological node_ids
	topo_len:     u64
	has_loop:     u64     // 1 if any backedge detected
	loop_line:    u64     // line of first loop header
	vcs:          u64     // VcRec*
	vc_len:       u64
	vc_cap:       u64
	exits:        u64     // InEdge* (all ret states)
	exit_len:     u64
	exit_cap:     u64
	assumes:      u64     // bound assumptions and trusted calls
	detail:       u64     // failure/unproven reason C string
	cex:          u64     // concrete counterexample C string (or 0)
	fail_line:    u64     // line of failing VC (or 0)
	n_proven:     u64
	n_violated:   u64
	n_unproven:   u64
	n_bounded:    u64
	is_json:      u64
	json_first:   u64
	solver_proc:  u8[sys.SP_SIZE]
	n_trusted: u64
	obligation: u64
	fail_file: u64
	image: u64
	image_len: u64
	reference: u64
	has_calls: u64
	source_key: u64
	source_lines: u64
	source_count: u64
	solver_id: u64
	current_stmt: u64
	fail_offset: u64
	fail_insn: u64
	binary: u64
	backend: u64
	solver_digest_ready: u64
	solver_digest: u8[32]
end
assert ProveCtx.SIZE == 624

// ============================================================================
// Contracts (100% dual-ABI verified on sysv_x64, aapcs64, darwin_a64)
// ============================================================================

contract _pc_push_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _pc_push_vc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _pc_push_edge
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _pc_push_next_edge
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _pc_insn_write_mask
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_prep_loops
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_emit_backedge_vcs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_handle_call
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_bind_annots
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_ct_reaches
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_push_exit
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _pc_emit_and_pc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _pc_merge_node
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _pc_resolve_br_target
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_classify_stmt
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_build_cfg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_gather_clauses
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_emit_in_range_w
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_emit_mem_vcs
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _pc_parse_z3_status
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract _pc_run_solver
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract _pc_run_z3
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract _pc_extract_cex
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
if_abi sysv_x64
	contract _pc_prove_one
		inputs    abi.arg0, abi.arg1, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract _pc_prove_one
		inputs    abi.arg0, abi.arg1, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
end
contract _pc_only_matches
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
if_abi sysv_x64
	contract _pc_prove_target
		inputs    abi.arg0, abi.arg1, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract _pc_prove_target
		inputs    abi.arg0, abi.arg1, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
end
if_abi sysv_x64
	contract _pc_cache_key
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
		outputs abi.ret0
		clobbers abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract _pc_cache_key
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
end
if_abi sysv_x64
	contract run_prove_cmd
		inputs    abi.arg0, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract run_prove_cmd
		inputs    abi.arg0, state
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
end

// ============================================================================
// Dynamic Growable Array Helpers (Zero Caps)
// ============================================================================

align 4
// _pc_push_u64(arg0=&arr, arg1=&len, arg2=&cap, arg3=val)
_pc_push_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pa @ abi.s0, pl @ abi.s1, pc @ abi.s2, val @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			pa = a0
			pl = a1
			pc = a2
			val = a3
			a1 = mem64[pa]
			t0 = mem64[pl]
			a2 = mem64[pc]
			if a1 == 0 then
				a2 = 16
				mem64[pc] = a2
				a0 = a2
				a0 <<= 3
				invoke sys.alloc
				a1 = r0
				mem64[pa] = a1
				t0 = mem64[pl]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[pc] = a2
				a0 = a2
				a0 <<= 3
				invoke sys.alloc
				a1 = mem64[pa]
				a2 = mem64[pl]
				a3 = r0
				t1 = 0
				while t1 <u a2 do
					t0 = mem64[a1 + t1 * 8]
					mem64[a3 + t1 * 8] = t0
					t1 += 1
				end
				a1 = r0
				mem64[pa] = a1
				t0 = mem64[pl]
			end
			mem64[a1 + t0 * 8] = val
			t0 += 1
			mem64[pl] = t0
		end
		ret
	end

align 4
// _pc_push_vc(arg0=ProveCtx*, arg1=bool_id, arg2=line, arg3=kind, arg4=file)
_pc_push_vc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let pctx @ abi.s0, bid @ abi.s1, ln @ abi.s2, kd @ abi.s3, fl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pctx = a0
			bid = a1
			ln = a2
			kd = a3
			fl = a4
			a1 = mem64[pctx + ProveCtx.vcs]
			t0 = mem64[pctx + ProveCtx.vc_len]
			a2 = mem64[pctx + ProveCtx.vc_cap]
			if a1 == 0 then
				a2 = 32
				mem64[pctx + ProveCtx.vc_cap] = a2
				a0 = VcRec.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[pctx + ProveCtx.vcs] = a1
				t0 = mem64[pctx + ProveCtx.vc_len]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[pctx + ProveCtx.vc_cap] = a2
				a0 = VcRec.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[pctx + ProveCtx.vcs]
				a2 = mem64[pctx + ProveCtx.vc_len]
				a3 = VcRec.SIZE
				a2 *= a3
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				a1 = r0
				mem64[pctx + ProveCtx.vcs] = a1
				t0 = mem64[pctx + ProveCtx.vc_len]
			end
			a0 = VcRec.SIZE
			a0 *= t0
			a0 += a1
			mem64[a0 + VcRec.bool_id] = bid
			mem64[a0 + VcRec.line] = ln
			mem64[a0 + VcRec.kind] = kd
			mem64[a0 + VcRec.file] = fl
			a2 = 0
			mem64[a0 + VcRec.clause] = a2
			mem64[a0 + VcRec.predicate] = a2
			a2 = mem64[pctx + ProveCtx.current_stmt]
			mem64[a0 + VcRec.stmt] = a2
			r0 := a0
			t0 += 1
			mem64[pctx + ProveCtx.vc_len] = t0
		end
		ret
	end

align 4
contract _pc_annotation_vc
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
_pc_annotation_vc:
	do
		let an @ abi.arg2, file @ abi.arg4, vc @ abi.ret0, text @ abi.s0
		frame save abi.lr, abi.s0, align 16
			text = mem64[an + sapphire.PAN_TEXT]
			file = mem64[an + sapphire.PAN_FILE]
			an = mem64[an + sapphire.PAN_LINE]
			invoke _pc_push_vc
			mem64[vc + VcRec.clause] = text
		end
		ret
	end

align 4
// _pc_push_edge(arg0=CfgNode*, arg1=IsaState*, arg2=pc_id)
_pc_push_edge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let nd @ abi.s0, is @ abi.s1, pcid @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			nd = a0
			is = a1
			pcid = a2
			a1 = mem64[nd + CfgNode.in_edges]
			t0 = mem64[nd + CfgNode.in_len]
			a2 = mem64[nd + CfgNode.in_cap]
			if a1 == 0 then
				a2 = 4
				mem64[nd + CfgNode.in_cap] = a2
				a0 = InEdge.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[nd + CfgNode.in_edges] = a1
				t0 = mem64[nd + CfgNode.in_len]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[nd + CfgNode.in_cap] = a2
				a0 = InEdge.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[nd + CfgNode.in_edges]
				a2 = mem64[nd + CfgNode.in_len]
				a3 = InEdge.SIZE
				a2 *= a3
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				a1 = r0
				mem64[nd + CfgNode.in_edges] = a1
				t0 = mem64[nd + CfgNode.in_len]
			end
			a0 = InEdge.SIZE
			a0 *= t0
			a0 += a1
			mem64[a0 + InEdge.pc_id] = pcid
			// Copy 32 regs + 4 flags + mem_ver = 37 qwords (296 bytes) from IsaState[0..295]
			a0 += 8
			a2 = 0
			while a2 <u 296 do
				t1 = mem64[is + a2]
				mem64[a0 + a2] = t1
				a2 += 8
			end
			t0 += 1
			mem64[nd + CfgNode.in_len] = t0
		end
		ret
	end

align 4
// _pc_push_exit(arg0=ProveCtx*, arg1=IsaState*, arg2=pc_id)
_pc_push_exit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, is @ abi.s1, pcid @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			pctx = a0
			is = a1
			pcid = a2
			a1 = mem64[pctx + ProveCtx.exits]
			t0 = mem64[pctx + ProveCtx.exit_len]
			a2 = mem64[pctx + ProveCtx.exit_cap]
			if a1 == 0 then
				a2 = 8
				mem64[pctx + ProveCtx.exit_cap] = a2
				a0 = InEdge.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[pctx + ProveCtx.exits] = a1
				t0 = mem64[pctx + ProveCtx.exit_len]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[pctx + ProveCtx.exit_cap] = a2
				a0 = InEdge.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[pctx + ProveCtx.exits]
				a2 = mem64[pctx + ProveCtx.exit_len]
				a3 = InEdge.SIZE
				a2 *= a3
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				a1 = r0
				mem64[pctx + ProveCtx.exits] = a1
				t0 = mem64[pctx + ProveCtx.exit_len]
			end
			a0 = InEdge.SIZE
			a0 *= t0
			a0 += a1
			mem64[a0 + InEdge.pc_id] = pcid
			t1 = mem64[pctx + ProveCtx.current_stmt]
			mem64[a0 + InEdge.stmt] = t1
			a0 += 8
			a2 = 0
			while a2 <u 296 do
				t1 = mem64[is + a2]
				mem64[a0 + a2] = t1
				a2 += 8
			end
			t0 += 1
			mem64[pctx + ProveCtx.exit_len] = t0
		end
		ret
	end

// ============================================================================
// SSA Path-Condition & Phi-Merge Helpers
// ============================================================================

align 4
// _pc_emit_and_pc(arg0=IsaState*, arg1=pc_id(0=true), arg2=br_id, arg3=negate(0/1)) -> ret0=fresh pc_<id>
_pc_emit_and_pc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let is @ abi.s0, pcid @ abi.s1, brid @ abi.s2, negf @ abi.s3, nid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u64), align 16
			is = a0
			pcid = a1
			brid = a2
			negf = a3
			a0 = mem64[is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = a0
			a0 = is
			addr.near @a1, .pap_pfx
			invoke verify_isa._def_bool_open
			nid = r0
			if pcid ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pap_and
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = pcid
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			if negf ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pap_not
				invoke verify_expr.sb_puts
			else
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pap_br
				invoke verify_expr.sb_puts
			end
			a0 = mem64[stack + frame.sb]
			a1 = brid
			invoke verify_expr.sb_put_u64
			if negf ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			if pcid ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke verify_isa._def_close
			r0 = nid
		end
		ret
	end
.pap_pfx: byte "pc_", 0
.pap_and: byte "(and pc_", 0
.pap_not: byte "(not br_", 0
.pap_br:  byte "br_", 0

// Extend only the continuation. Earlier VCs retain their original path IDs.
align 4
contract _pc_assume
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
_pc_assume:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let is @ abi.s0, pred @ abi.s1, env @ abi.s2, sb @ abi.s3, prior @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			is = a0
			pred = a1
			env = a2
			sb = mem64[is + verify_isa.IsaState.sb_defs]
			prior = mem64[is + verify_isa.IsaState.path_cond]
			addr.near @a1, .assume_prefix
			invoke verify_isa._def_bool_open
			mem64[is + verify_isa.IsaState.path_cond] = r0
			if prior ~= 0 then
				a0 = sb
				addr.near @a1, .assume_and
				invoke verify_expr.sb_puts
				a0 = sb
				a1 = prior
				invoke verify_expr.sb_put_u64
				a0 = sb
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			a0 = sb
			a1 = pred
			a2 = env
			invoke verify_expr.emit_smt_bool
			if prior ~= 0 then
				a0 = sb
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke verify_isa._def_close
		end
		ret
	end
.assume_prefix: byte "pc_", 0
.assume_and: byte "(and pc_", 0

align 4
// _pc_merge_node(arg0=ProveCtx*, arg1=CfgNode*, arg2=IsaState*)
// Merges incoming edges of `node` into `is` using linear-size (ite pc_ei ...) phi definitions.
_pc_merge_node:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, nd @ abi.s1, is @ abi.s2, n_in @ abi.s3, ri @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(edges: u64, sb: u64, ei: u64, v0: u64, diff: u64, nver: u64, off: u64), align 16
			pctx = a0
			nd = a1
			is = a2
			n_in = mem64[nd + CfgNode.in_len]
			if n_in == 0 then
				goto .pmn_ret
			end
			a0 = mem64[nd + CfgNode.in_edges]
			mem64[stack + frame.edges] = a0
			t0 = mem64[is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = t0

			// Fast path: single incoming edge -> direct copy, zero ite!
			if n_in == 1 then
				t0 = mem64[a0 + InEdge.pc_id]
				mem64[is + verify_isa.IsaState.path_cond] = t0
				a0 += 8
				t1 = 0
				while t1 <u 296 do
					t0 = mem64[a0 + t1]
					mem64[is + t1] = t0
					t1 += 8
				end
				goto .pmn_ret
			end

			// Multi-edge join: pc_join = (or pc_e0 pc_e1 ...) (or 0 if any incoming pc_id == 0!)
			t0 = 0
			mem64[stack + frame.diff] = t0
			t1 = 0
			while t1 <u n_in do
				a0 = InEdge.SIZE
				a0 *= t1
				a1 = mem64[stack + frame.edges]
				a0 += a1
				a1 = mem64[a0 + InEdge.pc_id]
				if a1 == 0 then
					t0 = 1
					mem64[stack + frame.diff] = t0
					break
				end
				t1 += 1
			end
			t0 = mem64[stack + frame.diff]
			if t0 ~= 0 then
				t0 = 0
				mem64[is + verify_isa.IsaState.path_cond] = t0
			else
				a0 = is
				addr.near @a1, .pmn_pc
				invoke verify_isa._def_bool_open
				mem64[is + verify_isa.IsaState.path_cond] = r0
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pmn_or
				invoke verify_expr.sb_puts
				t1 = 0
				mem64[stack + frame.ei] = t1
				while t1 <u n_in do
					a0 = InEdge.SIZE
					a0 *= t1
					a1 = mem64[stack + frame.edges]
					a0 += a1
					t0 = mem64[a0 + InEdge.pc_id]
					mem64[stack + frame.v0] = t0
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .pmn_sp_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = mem64[stack + frame.v0]
					invoke verify_expr.sb_put_u64
					t1 = mem64[stack + frame.ei]
					t1 += 1
					mem64[stack + frame.ei] = t1
				end
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
				a0 = is
				invoke verify_isa._def_close
			end

			// Merge 32 GP registers (only emit ite when SSA versions differ!)
			ri = 0
			.pmn_reg_lp:
			t0 = mem64[pctx + ProveCtx.nregs]
			if ri >=u t0 then
				goto .pmn_flags
			end
			a0 = mem64[stack + frame.edges]
			a0 += 8
			t0 = mem64[a0 + ri * 8]
			mem64[stack + frame.v0] = t0
			t1 = 0
			mem64[stack + frame.diff] = t1
			a1 = 1
			while a1 <u n_in do
				a2 = InEdge.SIZE
				a2 *= a1
				a2 += a0
				t1 = mem64[a2 + ri * 8]
				if t1 ~= t0 then
					t1 = 1
					mem64[stack + frame.diff] = t1
					break
				end
				a1 += 1
			end
			t1 = mem64[stack + frame.diff]
			if t1 == 0 then
				mem64[is + ri * 8] = t0
			else
				a0 = is
				invoke verify_isa._fresh_id
				mem64[stack + frame.nver] = r0
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pmn_def
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = ri
				a2 = mem64[stack + frame.nver]
				invoke verify_expr.sb_put_reg_ssa
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pmn_bv64
				invoke verify_expr.sb_puts
				// Emit nested (ite pc_ei r_vi ...) for i = 0 .. n_in - 2, then r_v_{n_in-1}
				t1 = 0
				mem64[stack + frame.ei] = t1
				.pmn_rite_lp:
				t1 = mem64[stack + frame.ei]
				t0 = n_in
				t0 -= 1
				if t1 >=u t0 then
					goto .pmn_rite_last
				end
				a0 = InEdge.SIZE
				a0 *= t1
				a1 = mem64[stack + frame.edges]
				a0 += a1
				t0 = mem64[a0 + InEdge.pc_id]
				mem64[stack + frame.off] = t0
				a0 += 8
				t0 = mem64[a0 + ri * 8]
				mem64[stack + frame.v0] = t0
				t0 = mem64[stack + frame.off]
				a0 = mem64[stack + frame.sb]
				if t0 == 0 then
					addr.near @a1, .pmn_ite_t
					invoke verify_expr.sb_puts
				else
					addr.near @a1, .pmn_ite_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = mem64[stack + frame.off]
					invoke verify_expr.sb_put_u64
					a0 = mem64[stack + frame.sb]
					a1 = ' '
					invoke verify_expr.sb_putc
				end
				a0 = mem64[stack + frame.sb]
				a1 = ri
				a2 = mem64[stack + frame.v0]
				invoke verify_expr.sb_put_reg_ssa
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				t1 = mem64[stack + frame.ei]
				t1 += 1
				mem64[stack + frame.ei] = t1
				goto .pmn_rite_lp
				.pmn_rite_last:
				a0 = InEdge.SIZE
				a0 *= t0
				a1 = mem64[stack + frame.edges]
				a0 += a1
				a0 += 8
				a2 = mem64[a0 + ri * 8]
				a0 = mem64[stack + frame.sb]
				a1 = ri
				invoke verify_expr.sb_put_reg_ssa
				t1 = n_in
				t1 -= 1
				mem64[stack + frame.ei] = t1
				while t1 >u 0 do
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
					t1 = mem64[stack + frame.ei]
					t1 -= 1
					mem64[stack + frame.ei] = t1
				end
				a0 = is
				invoke verify_isa._def_close
				t0 = mem64[stack + frame.nver]
				mem64[is + ri * 8] = t0
			end
			ri += 1
			goto .pmn_reg_lp

			.pmn_flags:
			// Merge 4 flags (ri = 0..3 -> offset 256, 264, 272, 280 in IsaState, +8 in InEdge)
			ri = 0
			.pmn_flg_lp:
			if ri >=u 4 then
				goto .pmn_mem
			end
			t0 = ri
			t0 <<= 3
			t0 += 256
			mem64[stack + frame.off] = t0
			a0 = mem64[stack + frame.edges]
			a0 += 8
			t1 = mem64[a0 + t0]
			mem64[stack + frame.v0] = t1
			a2 = 0
			a1 = 1
			while a1 <u n_in do
				t0 = InEdge.SIZE
				t0 *= a1
				t0 += a0
				a2 = mem64[stack + frame.off]
				t0 = mem64[t0 + a2]
				if t0 ~= t1 then
					a2 = 1
					break
				end
				a2 = 0
				a1 += 1
			end
			if a2 == 0 then
				t0 = mem64[stack + frame.off]
				mem64[is + t0] = t1
			else
				a0 = is
				match ri
					when 0 then
						addr.near @a1, .pmn_fz
					when 1 then
						addr.near @a1, .pmn_fn
					when 2 then
						addr.near @a1, .pmn_fc
					else
						addr.near @a1, .pmn_fv
				end
				invoke verify_isa._def_bool_open
				mem64[stack + frame.nver] = r0
				t1 = 0
				mem64[stack + frame.ei] = t1
				.pmn_fite_lp:
				t1 = mem64[stack + frame.ei]
				t0 = n_in
				t0 -= 1
				if t1 >=u t0 then
					goto .pmn_fite_last
				end
				a0 = InEdge.SIZE
				a0 *= t1
				a1 = mem64[stack + frame.edges]
				a0 += a1
				t0 = mem64[a0 + InEdge.pc_id]
				mem64[stack + frame.diff] = t0
				a0 += 8
				a2 = mem64[stack + frame.off]
				t0 = mem64[a0 + a2]
				mem64[stack + frame.v0] = t0
				t0 = mem64[stack + frame.diff]
				a0 = mem64[stack + frame.sb]
				if t0 == 0 then
					addr.near @a1, .pmn_ite_t
					invoke verify_expr.sb_puts
				else
					addr.near @a1, .pmn_ite_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = mem64[stack + frame.diff]
					invoke verify_expr.sb_put_u64
					a0 = mem64[stack + frame.sb]
					a1 = ' '
					invoke verify_expr.sb_putc
				end
				a0 = mem64[stack + frame.sb]
				match ri
					when 0 then
						addr.near @a1, .pmn_fz
					when 1 then
						addr.near @a1, .pmn_fn
					when 2 then
						addr.near @a1, .pmn_fc
					else
						addr.near @a1, .pmn_fv
				end
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.v0]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				t1 = mem64[stack + frame.ei]
				t1 += 1
				mem64[stack + frame.ei] = t1
				goto .pmn_fite_lp
				.pmn_fite_last:
				a0 = InEdge.SIZE
				a0 *= t0
				a1 = mem64[stack + frame.edges]
				a0 += a1
				a0 += 8
				a2 = mem64[stack + frame.off]
				t0 = mem64[a0 + a2]
				mem64[stack + frame.v0] = t0
				a0 = mem64[stack + frame.sb]
				match ri
					when 0 then
						addr.near @a1, .pmn_fz
					when 1 then
						addr.near @a1, .pmn_fn
					when 2 then
						addr.near @a1, .pmn_fc
					else
						addr.near @a1, .pmn_fv
				end
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.v0]
				invoke verify_expr.sb_put_u64
				t1 = n_in
				t1 -= 1
				mem64[stack + frame.ei] = t1
				while t1 >u 0 do
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
					t1 = mem64[stack + frame.ei]
					t1 -= 1
					mem64[stack + frame.ei] = t1
				end
				a0 = is
				invoke verify_isa._def_close
				t0 = mem64[stack + frame.off]
				t1 = mem64[stack + frame.nver]
				mem64[is + t0] = t1
			end
			ri += 1
			goto .pmn_flg_lp

			.pmn_mem:
			// Merge memory array mem_<ver>
			a0 = mem64[stack + frame.edges]
			t0 = mem64[a0 + InEdge.mem_ver]
			mem64[stack + frame.v0] = t0
			a2 = 0
			a1 = 1
			while a1 <u n_in do
				t1 = InEdge.SIZE
				t1 *= a1
				t1 += a0
				t1 = mem64[t1 + InEdge.mem_ver]
				if t1 ~= t0 then
					a2 = 1
					break
				end
				a1 += 1
			end
			if a2 == 0 then
				mem64[is + verify_isa.IsaState.mem_ver] = t0
			else
				a0 = is
				invoke verify_isa._fresh_id
				mem64[stack + frame.nver] = r0
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pmn_def
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.nver]
				invoke verify_expr.sb_put_mem_ssa
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .pmn_arr
				invoke verify_expr.sb_puts
				t1 = 0
				mem64[stack + frame.ei] = t1
				.pmn_mite_lp:
				t1 = mem64[stack + frame.ei]
				t0 = n_in
				t0 -= 1
				if t1 >=u t0 then
					goto .pmn_mite_last
				end
				a0 = InEdge.SIZE
				a0 *= t1
				a1 = mem64[stack + frame.edges]
				a0 += a1
				t0 = mem64[a0 + InEdge.mem_ver]
				mem64[stack + frame.v0] = t0
				t0 = mem64[a0 + InEdge.pc_id]
				mem64[stack + frame.diff] = t0
				a0 = mem64[stack + frame.sb]
				if t0 == 0 then
					addr.near @a1, .pmn_ite_t
					invoke verify_expr.sb_puts
				else
					addr.near @a1, .pmn_ite_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = mem64[stack + frame.diff]
					invoke verify_expr.sb_put_u64
					a0 = mem64[stack + frame.sb]
					a1 = ' '
					invoke verify_expr.sb_putc
				end
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.v0]
				invoke verify_expr.sb_put_mem_ssa
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				t1 = mem64[stack + frame.ei]
				t1 += 1
				mem64[stack + frame.ei] = t1
				goto .pmn_mite_lp
				.pmn_mite_last:
				a0 = InEdge.SIZE
				a0 *= t0
				a1 = mem64[stack + frame.edges]
				a0 += a1
				a1 = mem64[a0 + InEdge.mem_ver]
				a0 = mem64[stack + frame.sb]
				invoke verify_expr.sb_put_mem_ssa
				t1 = n_in
				t1 -= 1
				mem64[stack + frame.ei] = t1
				while t1 >u 0 do
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
					t1 = mem64[stack + frame.ei]
					t1 -= 1
					mem64[stack + frame.ei] = t1
				end
				a0 = is
				invoke verify_isa._def_close
				t0 = mem64[stack + frame.nver]
				mem64[is + verify_isa.IsaState.mem_ver] = t0
			end
			.pmn_ret:
		end
		ret
	end
.pmn_pc:     byte "pc_", 0
.pmn_or:     byte "(or", 0
.pmn_sp_pc:  byte " pc_", 0
.pmn_def:    byte "(define-fun ", 0
.pmn_bv64:   byte " () (_ BitVec 64) ", 0
.pmn_arr:    byte " () (Array (_ BitVec 64) (_ BitVec 8)) ", 0
.pmn_ite_t:  byte "(ite true ", 0
.pmn_ite_pc: byte "(ite pc_", 0
.pmn_fz:     byte "fz_", 0
.pmn_fn:     byte "fn_", 0
.pmn_fc:     byte "fc_", 0
.pmn_fv:     byte "fv_", 0

// ============================================================================
// CFG Discovery & Backedge Detection (Iterative 3-Color DFS, Zero Caps)
// ============================================================================

align 4
// _pc_resolve_br_target(arg0=ProveCtx*, arg1=Stmt*) -> ret0=target_stmt_idx or -1
_pc_resolve_br_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, st @ abi.s1, ins @ abi.s2, mnem @ abi.s3, ops @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pctx = a0
			st = a1
			ins = mem64[st + sapphire.SN_ARG1]
			if ins == 0 then
				r0 = -1
				goto .rbt_ret
			end
			t0 = mem64[pctx + ProveCtx.arch]
			if t0 == sapphire.ARCH_AARCH64 then
				mnem = mem64[ins + a64_enc.AI_MNEM]
				t1 = mem64[ins + a64_enc.AI_NOPS]
				if t1 == 0 then
					r0 = -1
					goto .rbt_ret
				end
				// Target operand is last operand (op0 for b/bl/b.cc, op1 for cbz/cbnz, op2 for tbz/tbnz)
				t1 -= 1
				ops = a64_enc.AO_SIZE
				ops *= t1
				ops += ins
				ops += a64_enc.AI_OPS
				t0:32 = mem16[ops + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_IMM then
					r0 = -1
					goto .rbt_ret
				end
				a1 = mem64[ops + a64_enc.AO_E]
			else
				t1:32 = mem8[ins + x86_enc.XI_NOPS]
				if t1 ~= 1 then
					r0 = -1
					goto .rbt_ret
				end
				ops = ins
				ops += x86_enc.XI_OPS
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					r0 = -1
					goto .rbt_ret
				end
				a1 = mem64[ops + x86_enc.XO_BASE_CLS]
			end
			t0 = mem64[pctx + ProveCtx.image]
			if t0 ~= 0 then
				a0 = st
				invoke verify_equiv.machine_target
				goto .rbt_ret
			end
			a0 = st
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				r0 = -1
				goto .rbt_ret
			end
			t0 = mem64[pctx + ProveCtx.sym2stmt]
			r0 = mem64[t0 + r0 * 8]
			.rbt_ret:
		end
		ret
	end

align 4
// _pc_classify_stmt(arg0=ProveCtx*, arg1=stmt_idx) -> ret0=kind(STEP_*), ret1=succ0_stmt(-1), arg3=succ1_stmt(-1)
_pc_classify_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, sidx @ abi.s1, st @ abi.s2, mnem @ abi.s3, nxt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pctx = a0
			sidx = a1
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			nxt = sidx
			nxt += 1
			if nxt >=u t0 then
				nxt = -1
			end
			a0 = sidx
			invoke core.stmt_ptr
			st = r0
			t0 = mem64[pctx + ProveCtx.image]
			if t0 ~= 0 then
				a0 = pctx
				a1 = st
				invoke verify_equiv.decode_stmt
				if r0 == 0 then
					r0 = verify_isa.STEP_UNSUP
					r1 = -1
					a3 = -1
					goto .cs_ret
				end
			end
			t0:32 = mem32[st + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				r0 = verify_isa.STEP_NEXT
				r1 = nxt
				a3 = -1
				goto .cs_ret
			end
			t1 = mem64[st + sapphire.SN_ARG1]
			if t1 == 0 then
				r0 = verify_isa.STEP_NEXT
				r1 = nxt
				a3 = -1
				goto .cs_ret
			end
			t0 = mem64[pctx + ProveCtx.arch]
			if t0 == sapphire.ARCH_AARCH64 then
				mnem = mem64[t1 + a64_enc.AI_MNEM]
				a0 = mnem
				addr.near @a1, .cs_ret_s
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = verify_isa.STEP_RET
					r1 = -1
					a3 = -1
					goto .cs_ret
				end
				a0 = mnem
				addr.near @a1, .cs_b
				invoke sys.strcaseeq
				if r0 ~= 0 then
					a0 = pctx
					a1 = st
					invoke _pc_resolve_br_target
					r1 = r0
					r0 = verify_isa.STEP_JMP
					a3 = -1
					goto .cs_ret
				end
				a0 = mnem
				addr.near @a1, .cs_bl
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = verify_isa.STEP_CALL
					r1 = nxt
					a3 = -1
					goto .cs_ret
				end
				a0 = mnem
				addr.near @a1, .cs_br
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = verify_isa.STEP_JMP
					r1 = -1
					a3 = -1
					goto .cs_ret
				end
				a0 = mnem
				addr.near @a1, .cs_blr
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = verify_isa.STEP_CALL
					r1 = nxt
					a3 = -1
					goto .cs_ret
				end
				a0 = mnem
				addr.near @a1, .cs_bdot
				invoke advise.str_has_prefix
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, .cs_cbz
					invoke sys.strcaseeq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, .cs_cbnz
					invoke sys.strcaseeq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, .cs_tbz
					invoke sys.strcaseeq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, .cs_tbnz
					invoke sys.strcaseeq
				end
				if r0 ~= 0 then
					a0 = pctx
					a1 = st
					invoke _pc_resolve_br_target
					a3 = r0
					r0 = verify_isa.STEP_JCC
					r1 = nxt
					goto .cs_ret
				end
			else
				mnem = mem64[t1 + x86_enc.XI_MNEM]
				a0 = mnem
				addr.near @a1, .cs_ret_s
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = verify_isa.STEP_RET
					r1 = -1
					a3 = -1
					goto .cs_ret
				end
				a0 = mnem
				addr.near @a1, .cs_jmp
				invoke sys.strcaseeq
				if r0 ~= 0 then
					a0 = pctx
					a1 = st
					invoke _pc_resolve_br_target
					r1 = r0
					r0 = verify_isa.STEP_JMP
					a3 = -1
					goto .cs_ret
				end
				a0 = mnem
				addr.near @a1, .cs_call
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = verify_isa.STEP_CALL
					r1 = nxt
					a3 = -1
					goto .cs_ret
				end
				t0:32 = mem8[mnem]
				if t0:32 == 'j' then
					a0 = mnem
					a0 += 1
					invoke verify_isa._x64_cond_code
					if r0 >=s 0 then
						a0 = pctx
						a1 = st
						invoke _pc_resolve_br_target
						a3 = r0
						r0 = verify_isa.STEP_JCC
						r1 = nxt
						goto .cs_ret
					end
				elseif t0:32 == 'J' then
					a0 = mnem
					a0 += 1
					invoke verify_isa._x64_cond_code
					if r0 >=s 0 then
						a0 = pctx
						a1 = st
						invoke _pc_resolve_br_target
						a3 = r0
						r0 = verify_isa.STEP_JCC
						r1 = nxt
						goto .cs_ret
					end
				end
				a0 = mnem
				addr.near @a1, .cs_jecxz
				invoke sys.strcaseeq
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, .cs_jrcxz
					invoke sys.strcaseeq
				end
				if r0 ~= 0 then
					a0 = pctx
					a1 = st
					invoke _pc_resolve_br_target
					a3 = r0
					r0 = verify_isa.STEP_JCC
					r1 = nxt
					goto .cs_ret
				end
			end
			r0 = verify_isa.STEP_NEXT
			r1 = nxt
			a3 = -1
			.cs_ret:
		end
		ret
	end
.cs_ret_s: byte "ret", 0
.cs_b:     byte "b", 0
.cs_bl:    byte "bl", 0
.cs_bdot:  byte "b.", 0
.cs_cbz:   byte "cbz", 0
.cs_cbnz:  byte "cbnz", 0
.cs_tbz:   byte "tbz", 0
.cs_tbnz:  byte "tbnz", 0
.cs_jmp:   byte "jmp", 0
.cs_call:  byte "call", 0
.cs_br:    byte "br", 0
.cs_blr:   byte "blr", 0
.cs_jecxz: byte "jecxz", 0
.cs_jrcxz: byte "jrcxz", 0

align 4
// _pc_build_cfg(arg0=ProveCtx*, arg1=entry_stmt_idx) -> ret0=ok(1/0)
// Iterative 3-color DFS discovering reachable CfgNodes, backedges, and topological order.
_pc_build_cfg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, entry @ abi.s1, dfs @ abi.s2, dlen @ abi.s3, dcap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cur_nid: u64, st_idx: u64, s0_st: u64, s1_st: u64, s0_id: u64, s1_id: u64, post: u64, post_len: u64, post_cap: u64, phase: u64), align 16
			pctx = a0
			entry = a1

			// Allocate stmt2node[stmt_len] initialized to -1
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			a0 = t0
			a0 <<= 3
			invoke sys.alloc
			mem64[pctx + ProveCtx.stmt2node] = r0
			a1 = 0
			t1 = -1
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			while a1 <u t0 do
				mem64[r0 + a1 * 8] = t1
				a1 += 1
			end

			t0 = 0
			mem64[pctx + ProveCtx.node_len] = t0
			mem64[pctx + ProveCtx.topo_len] = t0
			mem64[pctx + ProveCtx.has_loop] = t0
			mem64[pctx + ProveCtx.loop_line] = t0
			mem64[stack + frame.post] = t0
			mem64[stack + frame.post_len] = t0
			mem64[stack + frame.post_cap] = t0

			// Initial nodes array (cap 64, grows by 2x)
			a2 = 64
			mem64[pctx + ProveCtx.node_cap] = a2
			a0 = CfgNode.SIZE
			a0 *= a2
			invoke sys.alloc
			mem64[pctx + ProveCtx.nodes] = r0

			// Create entry node (node 0)
			a1 = mem64[pctx + ProveCtx.stmt2node]
			t0 = 0
			mem64[a1 + entry * 8] = t0
			mem64[r0 + CfgNode.stmt_idx] = entry
			t1 = -1
			mem64[r0 + CfgNode.succ0] = t1
			mem64[r0 + CfgNode.succ1] = t1
			t0 = 1
			mem64[pctx + ProveCtx.node_len] = t0

			// Iterative DFS stack: pairs of (node_id, phase: 0=enter, 1=after_s0, 2=after_s1) = 16B/frame
			dcap = 64
			a0 = dcap
			a0 <<= 4
			invoke sys.alloc
			dfs = r0
			t0 = 0
			mem64[dfs] = t0
			mem64[dfs + 8] = t0
			dlen = 1

			.bc_dfs_lp:
			if dlen == 0 then
				goto .bc_dfs_done
			end
			t0 = dlen
			t0 -= 1
			t0 <<= 4
			a0 = mem64[dfs + t0]
			mem64[stack + frame.cur_nid] = a0
			t1 = t0
			t1 += 8
			a1 = mem64[dfs + t1]
			mem64[stack + frame.phase] = a1

			a2 = CfgNode.SIZE
			a2 *= a0
			a3 = mem64[pctx + ProveCtx.nodes]
			a2 += a3

			if a1 == 0 then
				// Enter node: if already black/gray skip, else mark gray & discover succ0/succ1
				t0 = mem64[a2 + CfgNode.color]
				if t0 ~= 0 then
					dlen -= 1
					goto .bc_dfs_lp
				end
				t0 = 1
				mem64[a2 + CfgNode.color] = t0
				t1 = mem64[a2 + CfgNode.stmt_idx]
				mem64[stack + frame.st_idx] = t1
				a0 = pctx
				a1 = t1
				invoke _pc_classify_stmt
				mem64[stack + frame.s0_st] = r1
				mem64[stack + frame.s1_st] = a3

				t0 = mem64[pctx + ProveCtx.image]
				if t0 ~= 0 then
					if r0 ~= verify_isa.STEP_RET then
						if r1 <s 0 then
							goto .bc_bad_machine
						end
					end
					if r0 == verify_isa.STEP_CALL then
						.bc_bad_machine:
						a0 = mem64[stack + frame.st_idx]
						invoke core.stmt_ptr
						mem64[pctx + ProveCtx.current_stmt] = r0
						t0 = mem64[r0 + sapphire.SN_LINE]
						mem64[pctx + ProveCtx.fail_line] = t0
						t0 = mem64[r0 + sapphire.SN_FILE]
						mem64[pctx + ProveCtx.fail_file] = t0
						addr.near @t0, .m_cfg_machine
						mem64[pctx + ProveCtx.detail] = t0
						r0 = 0
						goto .bc_ret
					end
				end
				// Fail closed on unresolved indirect jump/branch (STEP_JMP or STEP_JCC with target == -1)
				// Under --check-ct, let STEP_JMP indirect jumps enter the CFG so verify_ct can check target taint!
				if r0 == verify_isa.STEP_JMP then
					if r1 <s 0 then
						t0 = mem64[pctx + ProveCtx.cfg]
						t0 = mem64[t0 + cli.CFG_PROVE_FLAGS]
						t0 &= sapphire.PROVEF_CHECK_CT
						if t0 == 0 then
							addr.near @t0, .m_cfg_indir
							mem64[pctx + ProveCtx.detail] = t0
							r0 = 0
							goto .bc_ret
						end
					end
				elseif r0 == verify_isa.STEP_JCC then
					if a3 <s 0 then
						addr.near @t0, .m_cfg_indir
						mem64[pctx + ProveCtx.detail] = t0
						r0 = 0
						goto .bc_ret
					end
				end

				// Intern succ0 node if s0_st >= 0
				t0 = mem64[stack + frame.s0_st]
				if t0 >=s 0 then
					a1 = mem64[pctx + ProveCtx.stmt2node]
					t1 = mem64[a1 + t0 * 8]
					if t1 <s 0 then
						// Allocate new CfgNode (grow nodes if needed)
						a2 = mem64[pctx + ProveCtx.node_len]
						a3 = mem64[pctx + ProveCtx.node_cap]
						if a2 >=u a3 then
							a3 <<= 1
							mem64[pctx + ProveCtx.node_cap] = a3
							a0 = CfgNode.SIZE
							a0 *= a3
							invoke sys.alloc
							a1 = mem64[pctx + ProveCtx.nodes]
							a2 = mem64[pctx + ProveCtx.node_len]
							a3 = CfgNode.SIZE
							a2 *= a3
							a3 = r0
							while a2 ~= 0 do
								t0 = mem64[a1]
								mem64[a3] = t0
								a1 += 8
								a3 += 8
								a2 -= 8
							end
							mem64[pctx + ProveCtx.nodes] = r0
						end
						t1 = mem64[pctx + ProveCtx.node_len]
						t0 = mem64[stack + frame.s0_st]
						a1 = mem64[pctx + ProveCtx.stmt2node]
						mem64[a1 + t0 * 8] = t1
						a0 = CfgNode.SIZE
						a0 *= t1
						a2 = mem64[pctx + ProveCtx.nodes]
						a0 += a2
						mem64[a0 + CfgNode.stmt_idx] = t0
						t0 = -1
						mem64[a0 + CfgNode.succ0] = t0
						mem64[a0 + CfgNode.succ1] = t0
						t0 = t1
						t0 += 1
						mem64[pctx + ProveCtx.node_len] = t0
					end
					mem64[stack + frame.s0_id] = t1
					a0 = CfgNode.SIZE
					t0 = mem64[stack + frame.cur_nid]
					a0 *= t0
					a2 = mem64[pctx + ProveCtx.nodes]
					a0 += a2
					mem64[a0 + CfgNode.succ0] = t1
				else
					t0 = -1
					mem64[stack + frame.s0_id] = t0
				end

				// Intern succ1 node if s1_st >= 0
				t0 = mem64[stack + frame.s1_st]
				if t0 >=s 0 then
					a1 = mem64[pctx + ProveCtx.stmt2node]
					t1 = mem64[a1 + t0 * 8]
					if t1 <s 0 then
						a2 = mem64[pctx + ProveCtx.node_len]
						a3 = mem64[pctx + ProveCtx.node_cap]
						if a2 >=u a3 then
							a3 <<= 1
							mem64[pctx + ProveCtx.node_cap] = a3
							a0 = CfgNode.SIZE
							a0 *= a3
							invoke sys.alloc
							a1 = mem64[pctx + ProveCtx.nodes]
							a2 = mem64[pctx + ProveCtx.node_len]
							a3 = CfgNode.SIZE
							a2 *= a3
							a3 = r0
							while a2 ~= 0 do
								t0 = mem64[a1]
								mem64[a3] = t0
								a1 += 8
								a3 += 8
								a2 -= 8
							end
							mem64[pctx + ProveCtx.nodes] = r0
						end
						t1 = mem64[pctx + ProveCtx.node_len]
						t0 = mem64[stack + frame.s1_st]
						a1 = mem64[pctx + ProveCtx.stmt2node]
						mem64[a1 + t0 * 8] = t1
						a0 = CfgNode.SIZE
						a0 *= t1
						a2 = mem64[pctx + ProveCtx.nodes]
						a0 += a2
						mem64[a0 + CfgNode.stmt_idx] = t0
						t0 = -1
						mem64[a0 + CfgNode.succ0] = t0
						mem64[a0 + CfgNode.succ1] = t0
						t0 = t1
						t0 += 1
						mem64[pctx + ProveCtx.node_len] = t0
					end
					mem64[stack + frame.s1_id] = t1
					a0 = CfgNode.SIZE
					t0 = mem64[stack + frame.cur_nid]
					a0 *= t0
					a2 = mem64[pctx + ProveCtx.nodes]
					a0 += a2
					mem64[a0 + CfgNode.succ1] = t1
				else
					t0 = -1
					mem64[stack + frame.s1_id] = t0
				end

				// Advance phase to 1
				t0 = dlen
				t0 -= 1
				t0 <<= 4
				t0 += 8
				t1 = 1
				mem64[dfs + t0] = t1

				// Visit succ0
				t1 = mem64[stack + frame.s0_id]
				if t1 >=s 0 then
					a0 = CfgNode.SIZE
					a0 *= t1
					a2 = mem64[pctx + ProveCtx.nodes]
					a0 += a2
					t0 = mem64[a0 + CfgNode.color]
					if t0 == 1 then
						// Backedge!
						t0 = 1
						mem64[a0 + CfgNode.is_hdr] = t0
						mem64[pctx + ProveCtx.has_loop] = t0
						a1 = mem64[a0 + CfgNode.stmt_idx]
						a0 = a1
						invoke core.stmt_ptr
						t0 = mem64[r0 + sapphire.SN_LINE]
						t1 = mem64[pctx + ProveCtx.loop_line]
						if t1 == 0 then
							mem64[pctx + ProveCtx.loop_line] = t0
						end
						a0 = CfgNode.SIZE
						t0 = mem64[stack + frame.cur_nid]
					a0 *= t0
						a2 = mem64[pctx + ProveCtx.nodes]
						a0 += a2
						t0 = 1
						mem64[a0 + CfgNode.is_back0] = t0
					elseif t0 == 0 then
						// Push (t1, 0) onto dfs stack (grow if needed)
						if dlen >=u dcap then
							dcap <<= 1
							a0 = dcap
							a0 <<= 4
							invoke sys.alloc
							a1 = r0
							a2 = 0
							a3 = dlen
							a3 <<= 1
							while a2 <u a3 do
								t0 = mem64[dfs + a2 * 8]
								mem64[a1 + a2 * 8] = t0
								a2 += 1
							end
							dfs = a1
						end
						t0 = dlen
						t0 <<= 4
						t1 = mem64[stack + frame.s0_id]
						mem64[dfs + t0] = t1
						t1 = 0
						t0 += 8
						mem64[dfs + t0] = t1
						dlen += 1
					end
				end
				goto .bc_dfs_lp
			elseif a1 == 1 then
				// Advance phase to 2, then visit succ1
				t0 = dlen
				t0 -= 1
				t0 <<= 4
				t0 += 8
				t1 = 2
				mem64[dfs + t0] = t1
				t1 = mem64[a2 + CfgNode.succ1]
				mem64[stack + frame.s1_id] = t1
				if t1 >=s 0 then
					a0 = CfgNode.SIZE
					a0 *= t1
					a3 = mem64[pctx + ProveCtx.nodes]
					a0 += a3
					t0 = mem64[a0 + CfgNode.color]
					if t0 == 1 then
						t0 = 1
						mem64[a0 + CfgNode.is_hdr] = t0
						mem64[pctx + ProveCtx.has_loop] = t0
						a0 = mem64[a0 + CfgNode.stmt_idx]
						invoke core.stmt_ptr
						t0 = mem64[r0 + sapphire.SN_LINE]
						t1 = mem64[pctx + ProveCtx.loop_line]
						if t1 == 0 then
							mem64[pctx + ProveCtx.loop_line] = t0
						end
						a0 = CfgNode.SIZE
						t0 = mem64[stack + frame.cur_nid]
					a0 *= t0
						a3 = mem64[pctx + ProveCtx.nodes]
						a0 += a3
						t0 = 1
						mem64[a0 + CfgNode.is_back1] = t0
					elseif t0 == 0 then
						if dlen >=u dcap then
							dcap <<= 1
							a0 = dcap
							a0 <<= 4
							invoke sys.alloc
							a1 = r0
							a2 = 0
							a3 = dlen
							a3 <<= 1
							while a2 <u a3 do
								t0 = mem64[dfs + a2 * 8]
								mem64[a1 + a2 * 8] = t0
								a2 += 1
							end
							dfs = a1
						end
						t0 = dlen
						t0 <<= 4
						t1 = mem64[stack + frame.s1_id]
						mem64[dfs + t0] = t1
						t1 = 0
						t0 += 8
						mem64[dfs + t0] = t1
						dlen += 1
					end
				end
				goto .bc_dfs_lp
			else
				// Finish node: mark black, push to post-order, pop dfs
				t0 = 2
				mem64[a2 + CfgNode.color] = t0
				addr_stack @a0, frame.post
				addr_stack @a1, frame.post_len
				addr_stack @a2, frame.post_cap
				a3 = mem64[stack + frame.cur_nid]
				invoke _pc_push_u64
				dlen -= 1
				goto .bc_dfs_lp
			end

			.bc_dfs_done:
			// Reverse post-order -> topological order in pctx->topo
			t0 = mem64[stack + frame.post_len]
			mem64[pctx + ProveCtx.topo_len] = t0
			a0 = t0
			a0 <<= 3
			if a0 == 0 then
				a0 = 8
			end
			invoke sys.alloc
			mem64[pctx + ProveCtx.topo] = r0
			a1 = mem64[stack + frame.post]
			t0 = mem64[stack + frame.post_len]
			a2 = 0
			while a2 <u t0 do
				t1 = t0
				t1 -= 1
				t1 -= a2
				a3 = mem64[a1 + t1 * 8]
				mem64[r0 + a2 * 8] = a3
				a2 += 1
			end
			r0 = 1
			.bc_ret:
		end
		ret
	end
.m_cfg_machine: byte "unsupported machine instruction, call or control flow", 0
.m_cfg_indir: byte "unresolved indirect branch or jump target", 0

// ============================================================================
// Clause Gathering & Parsing
// ============================================================================

align 4
// _pc_gather_clauses(arg0=ProveCtx*) -> ret0=ok(1/0; 0 on parse error, detail/fail_line set)
_pc_gather_clauses:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, idx @ abi.s1, crec @ abi.s2, c_end @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(err_p: u64, pair: u64[2], quad: u64[4], lines_cap: u64, lines_len: u64), align 16
			pctx = a0
			t0 = 0
			mem64[pctx + ProveCtx.req_len] = t0
			mem64[pctx + ProveCtx.ens_len] = t0
			mem64[pctx + ProveCtx.rd_len] = t0
			mem64[pctx + ProveCtx.wr_len] = t0
			mem64[pctx + ProveCtx.dj_len] = t0
			mem64[stack + frame.lines_cap] = t0
			mem64[stack + frame.lines_len] = t0
			mem64[pctx + ProveCtx.ens_lines] = t0

			c_end = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			idx = 0
			.gc_lp:
			if idx >=u c_end then
				r0 = 1
				goto .gc_ret
			end
			crec = sapphire.PCL_SIZE
			crec *= idx
			t0 = mem64[state + sapphire.ST_PROVE_CLAUSES]
			crec += t0
			t0 = mem64[crec + sapphire.PCL_CT_IDX]
			t1 = mem64[pctx + ProveCtx.ct_idx]
			if t0 ~= t1 then
				idx += 1
				goto .gc_lp
			end
			kind = mem64[crec + sapphire.PCL_KIND]
			if kind == sapphire.PC_REQUIRES then
				a0 = mem64[crec + sapphire.PCL_TEXT]
				a1 = mem64[crec + sapphire.PCL_MOD]
				addr_stack @a2, frame.err_p
				invoke verify_expr.parse_pred
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					t0 = mem64[crec + sapphire.PCL_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = 0
					goto .gc_ret
				end
				a3 = r0
				a0 = pctx
				a0 += ProveCtx.req_arr
				a1 = pctx
				a1 += ProveCtx.req_len
				a2 = pctx
				a2 += ProveCtx.req_cap
				invoke _pc_push_u64
			elseif kind == sapphire.PC_ENSURES then
				a0 = mem64[crec + sapphire.PCL_TEXT]
				a1 = mem64[crec + sapphire.PCL_MOD]
				addr_stack @a2, frame.err_p
				invoke verify_expr.parse_pred
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					t0 = mem64[crec + sapphire.PCL_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = 0
					goto .gc_ret
				end
				a3 = r0
				a0 = pctx
				a0 += ProveCtx.ens_arr
				a1 = pctx
				a1 += ProveCtx.ens_len
				a2 = pctx
				a2 += ProveCtx.ens_cap
				invoke _pc_push_u64
				a0 = pctx
				a0 += ProveCtx.ens_lines
				addr_stack @a1, frame.lines_len
				addr_stack @a2, frame.lines_cap
				a3 = crec
				invoke _pc_push_u64
			elseif kind == sapphire.PC_READS then
				a0 = mem64[crec + sapphire.PCL_TEXT]
				a1 = mem64[crec + sapphire.PCL_MOD]
				addr_stack @a2, frame.pair
				addr_stack @a3, frame.err_p
				invoke verify_expr.parse_region_pair
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					t0 = mem64[crec + sapphire.PCL_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = 0
					goto .gc_ret
				end
				// Grow rd_arr
				a1 = mem64[pctx + ProveCtx.rd_arr]
				t0 = mem64[pctx + ProveCtx.rd_len]
				a2 = mem64[pctx + ProveCtx.rd_cap]
				if a1 == 0 then
					a2 = 8
					mem64[pctx + ProveCtx.rd_cap] = a2
					a0 = RegionSpec.SIZE
					a0 *= a2
					invoke sys.alloc
					a1 = r0
					mem64[pctx + ProveCtx.rd_arr] = a1
					t0 = mem64[pctx + ProveCtx.rd_len]
				elseif t0 >=u a2 then
					a2 <<= 1
					mem64[pctx + ProveCtx.rd_cap] = a2
					a0 = RegionSpec.SIZE
					a0 *= a2
					invoke sys.alloc
					a1 = mem64[pctx + ProveCtx.rd_arr]
					a2 = mem64[pctx + ProveCtx.rd_len]
					a3 = RegionSpec.SIZE
					a2 *= a3
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						a1 += 8
						a3 += 8
						a2 -= 8
					end
					a1 = r0
					mem64[pctx + ProveCtx.rd_arr] = a1
					t0 = mem64[pctx + ProveCtx.rd_len]
				end
				a0 = RegionSpec.SIZE
				a0 *= t0
				a0 += a1
				t1 = mem64[stack + frame.pair]
				mem64[a0 + RegionSpec.base] = t1
				t1 = mem64[stack + frame.pair + 8]
				mem64[a0 + RegionSpec.len] = t1
				t1 = mem64[crec + sapphire.PCL_LINE]
				mem64[a0 + RegionSpec.line] = t1
				t0 += 1
				mem64[pctx + ProveCtx.rd_len] = t0
			elseif kind == sapphire.PC_WRITES then
				a0 = mem64[crec + sapphire.PCL_TEXT]
				a1 = mem64[crec + sapphire.PCL_MOD]
				addr_stack @a2, frame.pair
				addr_stack @a3, frame.err_p
				invoke verify_expr.parse_region_pair
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					t0 = mem64[crec + sapphire.PCL_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = 0
					goto .gc_ret
				end
				a1 = mem64[pctx + ProveCtx.wr_arr]
				t0 = mem64[pctx + ProveCtx.wr_len]
				a2 = mem64[pctx + ProveCtx.wr_cap]
				if a1 == 0 then
					a2 = 8
					mem64[pctx + ProveCtx.wr_cap] = a2
					a0 = RegionSpec.SIZE
					a0 *= a2
					invoke sys.alloc
					a1 = r0
					mem64[pctx + ProveCtx.wr_arr] = a1
					t0 = mem64[pctx + ProveCtx.wr_len]
				elseif t0 >=u a2 then
					a2 <<= 1
					mem64[pctx + ProveCtx.wr_cap] = a2
					a0 = RegionSpec.SIZE
					a0 *= a2
					invoke sys.alloc
					a1 = mem64[pctx + ProveCtx.wr_arr]
					a2 = mem64[pctx + ProveCtx.wr_len]
					a3 = RegionSpec.SIZE
					a2 *= a3
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						a1 += 8
						a3 += 8
						a2 -= 8
					end
					a1 = r0
					mem64[pctx + ProveCtx.wr_arr] = a1
					t0 = mem64[pctx + ProveCtx.wr_len]
				end
				a0 = RegionSpec.SIZE
				a0 *= t0
				a0 += a1
				t1 = mem64[stack + frame.pair]
				mem64[a0 + RegionSpec.base] = t1
				t1 = mem64[stack + frame.pair + 8]
				mem64[a0 + RegionSpec.len] = t1
				t1 = mem64[crec + sapphire.PCL_LINE]
				mem64[a0 + RegionSpec.line] = t1
				t0 += 1
				mem64[pctx + ProveCtx.wr_len] = t0
			elseif kind == sapphire.PC_DISJOINT then
				a0 = mem64[crec + sapphire.PCL_TEXT]
				a1 = mem64[crec + sapphire.PCL_MOD]
				addr_stack @a2, frame.quad
				addr_stack @a3, frame.err_p
				invoke verify_expr.parse_disjoint_quad
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					t0 = mem64[crec + sapphire.PCL_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = 0
					goto .gc_ret
				end
				a1 = mem64[pctx + ProveCtx.dj_arr]
				t0 = mem64[pctx + ProveCtx.dj_len]
				a2 = mem64[pctx + ProveCtx.dj_cap]
				if a1 == 0 then
					a2 = 8
					mem64[pctx + ProveCtx.dj_cap] = a2
					a0 = DisjSpec.SIZE
					a0 *= a2
					invoke sys.alloc
					a1 = r0
					mem64[pctx + ProveCtx.dj_arr] = a1
					t0 = mem64[pctx + ProveCtx.dj_len]
				elseif t0 >=u a2 then
					a2 <<= 1
					mem64[pctx + ProveCtx.dj_cap] = a2
					a0 = DisjSpec.SIZE
					a0 *= a2
					invoke sys.alloc
					a1 = mem64[pctx + ProveCtx.dj_arr]
					a2 = mem64[pctx + ProveCtx.dj_len]
					a3 = DisjSpec.SIZE
					a2 *= a3
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						a1 += 8
						a3 += 8
						a2 -= 8
					end
					a1 = r0
					mem64[pctx + ProveCtx.dj_arr] = a1
					t0 = mem64[pctx + ProveCtx.dj_len]
				end
				a0 = DisjSpec.SIZE
				a0 *= t0
				a0 += a1
				t1 = mem64[stack + frame.quad]
				mem64[a0 + DisjSpec.b1] = t1
				t1 = mem64[stack + frame.quad + 8]
				mem64[a0 + DisjSpec.l1] = t1
				t1 = mem64[stack + frame.quad + 16]
				mem64[a0 + DisjSpec.b2] = t1
				t1 = mem64[stack + frame.quad + 24]
				mem64[a0 + DisjSpec.l2] = t1
				t1 = mem64[crec + sapphire.PCL_LINE]
				mem64[a0 + DisjSpec.line] = t1
				t0 += 1
				mem64[pctx + ProveCtx.dj_len] = t0
			end
			idx += 1
			goto .gc_lp
			.gc_ret:
		end
		ret
	end

// ============================================================================
// Memory-Bounds VC Emission
// ============================================================================

align 4
// _pc_emit_in_range_w(arg0=sb*, arg1=addr_id, arg2=width, arg3=base_expr, arg4=len_expr, arg5=EmitEnv*)
// Emits: (let ((_b <base>) (_l <len>)) (and (bvuge (bvadd t_<addr> <W>) t_<addr>) (bvuge t_<addr> _b) (bvule (bvadd t_<addr> <W>) (bvadd _b _l))))
_pc_emit_in_range_w:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let sb @ abi.s0, aid @ abi.s1, wd @ abi.s2, bex @ abi.s3, lex @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(env: u64), align 16
			sb = a0
			aid = a1
			wd = a2
			bex = a3
			lex = a4
			mem64[stack + frame.env] = a5

			a0 = sb
			addr.near @a1, .irw_1
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = bex
			a2 = mem64[stack + frame.env]
			invoke verify_expr.emit_smt_bv64
			a0 = sb
			addr.near @a1, .irw_2
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = lex
			a2 = mem64[stack + frame.env]
			invoke verify_expr.emit_smt_bv64
			a0 = sb
			addr.near @a1, .irw_3
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = aid
			invoke verify_isa._put_tmp
			a0 = sb
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = sb
			a1 = wd
			invoke verify_expr.sb_put_hex64
			a0 = sb
			addr.near @a1, .irw_4
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = aid
			invoke verify_isa._put_tmp
			a0 = sb
			addr.near @a1, .irw_5
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = aid
			invoke verify_isa._put_tmp
			a0 = sb
			addr.near @a1, .irw_6
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = aid
			invoke verify_isa._put_tmp
			a0 = sb
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = sb
			a1 = wd
			invoke verify_expr.sb_put_hex64
			a0 = sb
			addr.near @a1, .irw_7
			invoke verify_expr.sb_puts
		end
		ret
	end
.irw_1: byte "(let ((_b ", 0
.irw_2: byte ") (_l ", 0
.irw_3: byte ")) (and (bvuge (bvadd _b _l) _b) (bvuge (bvadd ", 0
.irw_4: byte ") ", 0
.irw_5: byte ") (bvuge ", 0
.irw_6: byte " _b) (bvule (bvadd ", 0
.irw_7: byte ") (bvadd _b _l))))", 0

align 4
// _pc_emit_mem_vcs(arg0=ProveCtx*, arg1=IsaState*, arg2=entry_env*)
_pc_emit_mem_vcs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, is @ abi.s1, env @ abi.s2, mi @ abi.s3, ma @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u64, vcid: u64, ri: u64, ncand: u64, isw: u64, pcid: u64), align 16
			pctx = a0
			is = a1
			env = a2
			t0 = mem64[is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = t0
			mi = 0
			.emv_lp:
			t0 = mem64[is + verify_isa.IsaState.mem_acc_len]
			if mi >=u t0 then
				goto .emv_ret
			end
			ma = verify_isa.MemAcc.SIZE
			ma *= mi
			t0 = mem64[is + verify_isa.IsaState.mem_accs]
			ma += t0
			// Stack-relative accesses are already bounded by ABI stack_max/stack_net contract proof
			t0 = mem64[ma + verify_isa.MemAcc.is_stack_rel]
			if t0 ~= 0 then
				mi += 1
				goto .emv_lp
			end
			t0 = mem64[ma + verify_isa.MemAcc.is_write]
			mem64[stack + frame.isw] = t0
			t1 = mem64[ma + verify_isa.MemAcc.path_cond]
			mem64[stack + frame.pcid] = t1

			// Count permitted regions: writes only for write; reads + writes for read
			a0 = mem64[pctx + ProveCtx.wr_len]
			if t0 == 0 then
				t1 = mem64[pctx + ProveCtx.rd_len]
				a0 += t1
			end
			mem64[stack + frame.ncand] = a0

			a0 = is
			addr.near @a1, .emv_vc
			invoke verify_isa._def_bool_open
			mem64[stack + frame.vcid] = r0

			t0 = mem64[stack + frame.pcid]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .emv_imp
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.pcid]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end

			t0 = mem64[stack + frame.ncand]
			if t0 == 0 then
				// Undeclared non-stack memory access -> must be unreachable (false)!
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .emv_false
				invoke verify_expr.sb_puts
			else
				if t0 >u 1 then
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .emv_or
					invoke verify_expr.sb_puts
				end
				// Emit writes regions
				t1 = 0
				mem64[stack + frame.ri] = t1
				.emv_wlp:
				t1 = mem64[stack + frame.ri]
				t0 = mem64[pctx + ProveCtx.wr_len]
				if t1 >=u t0 then
					goto .emv_rd
				end
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				t1 = mem64[stack + frame.ri]
				a3 = RegionSpec.SIZE
				a3 *= t1
				a4 = mem64[pctx + ProveCtx.wr_arr]
				a3 += a4
				a0 = mem64[stack + frame.sb]
				a1 = mem64[ma + verify_isa.MemAcc.addr_id]
				a2 = mem64[ma + verify_isa.MemAcc.width]
				a4 = mem64[a3 + RegionSpec.len]
				a3 = mem64[a3 + RegionSpec.base]
				a5 = env
				invoke _pc_emit_in_range_w
				t1 = mem64[stack + frame.ri]
				t1 += 1
				mem64[stack + frame.ri] = t1
				goto .emv_wlp

				.emv_rd:
				t0 = mem64[stack + frame.isw]
				if t0 == 0 then
					t1 = 0
					mem64[stack + frame.ri] = t1
					.emv_rlp:
					t1 = mem64[stack + frame.ri]
					t0 = mem64[pctx + ProveCtx.rd_len]
					if t1 >=u t0 then
						goto .emv_cl_or
					end
					a0 = mem64[stack + frame.sb]
					a1 = ' '
					invoke verify_expr.sb_putc
					t1 = mem64[stack + frame.ri]
					a3 = RegionSpec.SIZE
					a3 *= t1
					a4 = mem64[pctx + ProveCtx.rd_arr]
					a3 += a4
					a0 = mem64[stack + frame.sb]
					a1 = mem64[ma + verify_isa.MemAcc.addr_id]
					a2 = mem64[ma + verify_isa.MemAcc.width]
					a4 = mem64[a3 + RegionSpec.len]
					a3 = mem64[a3 + RegionSpec.base]
					a5 = env
					invoke _pc_emit_in_range_w
					t1 = mem64[stack + frame.ri]
					t1 += 1
					mem64[stack + frame.ri] = t1
					goto .emv_rlp
				end

				.emv_cl_or:
				t0 = mem64[stack + frame.ncand]
				if t0 >u 1 then
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
				end
			end

			t0 = mem64[stack + frame.pcid]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke verify_isa._def_close

			a0 = pctx
			a1 = mem64[stack + frame.vcid]
			a2 = mem64[ma + verify_isa.MemAcc.line]
			t0 = mem64[stack + frame.isw]
			if t0 ~= 0 then
				a3 = VCK_MEM_WR
			else
				a3 = VCK_MEM_RD
			end
			t1 = mem64[pctx + ProveCtx.cd]
			a4 = mem64[t1 + sapphire.CT_FILE]
			invoke _pc_push_vc
			t0 = mem64[ma + verify_isa.MemAcc.stmt]
			mem64[r0 + VcRec.stmt] = t0

			mi += 1
			goto .emv_lp
			.emv_ret:
		end
		ret
	end
.emv_vc:    byte "vc_", 0
.emv_imp:   byte "(=> pc_", 0
.emv_false: byte "false", 0
.emv_or:    byte "(or", 0

// ============================================================================
// Z3 Solver Driver & Counterexample Extractor
// ============================================================================

align 4
contract resolve_solver
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
resolve_solver:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, solver @ abi.s0
		frame save abi.lr, abi.s0, align 16
			solver = a0
			if solver == 0 then
				solver = mem64[state + sapphire.ST_TOOLS_UNOWN]
			end
			if solver == 0 then
				invoke unown_solver.is_available
				if r0 ~= 0 then
					invoke unown_solver.identity
					mem64[state + sapphire.ST_SOLVER_ID] = r0
					goto .resolved
				end
				a0 = 0
				invoke sys.find_solver
				solver = r0
			end
			if solver ~= 0 then
				mem64[state + sapphire.ST_SOLVER_ID] = solver
				a0 = solver
				invoke sys.file_exists
				if r0 ~= 0 then
					r0 = solver
				end
			else
				addr.near @r0, solver_missing
				mem64[state + sapphire.ST_SOLVER_ID] = r0
				r0 = 0
			end
			.resolved:
		end
		ret
	end

align 4
// _pc_parse_z3_status(arg0=out_buf, arg1=out_len) -> ret0=SOLVE_UNSAT|SOLVE_SAT|SOLVE_UNKNOWN
_pc_parse_z3_status:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ptr @ abi.s0, len @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ptr = a0
			len = a1
			// Skip leading whitespace
			while len >u 0 do
				t0:32 = mem8[ptr]
				if t0:32 ~= ' ' then
					if t0:32 ~= 10 then
						if t0:32 ~= 13 then
							if t0:32 ~= 9 then
								break
							end
						end
					end
				end
				ptr += 1
				len -= 1
			end
			if len >=u 5 then
				t0:32 = mem8[ptr]
				if t0:32 == 'u' then
					t0:32 = mem8[ptr + 1]
					if t0:32 == 'n' then
						t0:32 = mem8[ptr + 2]
						if t0:32 == 's' then
							t0:32 = mem8[ptr + 3]
							if t0:32 == 'a' then
								t0:32 = mem8[ptr + 4]
								if t0:32 == 't' then
									if len == 5 then
										r0 = SOLVE_UNSAT
										goto .pzs_ret
									end
									ptr += 5
									len -= 5
									while len ~= 0 do
										t1:32 = mem8[ptr]
										if t1:32 ~= 32 then
											if t1:32 ~= 9 then
												if t1:32 ~= 10 then
													if t1:32 ~= 13 then
														r0 = SOLVE_UNKNOWN
														goto .pzs_ret
													end
												end
											end
										end
										ptr += 1
										len -= 1
									end
									r0 = SOLVE_UNSAT
									goto .pzs_ret
								end
							end
						end
					end
				end
			end
			if len >=u 3 then
				t0:32 = mem8[ptr]
				if t0:32 == 's' then
					t0:32 = mem8[ptr + 1]
					if t0:32 == 'a' then
						t0:32 = mem8[ptr + 2]
						if t0:32 == 't' then
							if len == 3 then
								r0 = SOLVE_SAT
								goto .pzs_ret
							end
							t1:32 = mem8[ptr + 3]
							if t1:32 <=u 32 then
								r0 = SOLVE_SAT
								goto .pzs_ret
							end
						end
					end
				end
			end
			r0 = SOLVE_UNKNOWN
			.pzs_ret:
		end
		ret
	end

align 4
// _pc_run_solver(arg0=SolverProc*_or_0, arg1=solver_path, arg2=smt_ptr, arg3=smt_len, arg4=timeout_ms, arg5=out_buf_ptr_or_0) -> ret0=SOLVE_*
_pc_run_solver:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let proc @ abi.s0, solver @ abi.s1, script @ abi.s2, length @ abi.s3, answer @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(timeout: u64, output: u64, model: u64, model_len: u64, embedded: u64), align 16
			proc = a0
			solver = a1
			script = a2
			length = a3
			mem64[stack + frame.timeout] = a4
			mem64[stack + frame.output] = a5
			invoke unown_solver.identity
			mem64[stack + frame.embedded] = r0
			if solver == 0 then
				goto .unknown
			end
			t0 = mem64[state + sapphire.ST_CROSS_CHECK]
			if t0 == 0 then
				if solver ~= r0 then
					goto .primary
				end
			end
			invoke unown_solver.is_available
			if r0 == 0 then
				goto .unknown
			end
			t0 = 0
			mem64[stack + frame.model] = t0
			mem64[stack + frame.model_len] = t0
			a0 = script
			a1 = length
			a2 = mem64[state + sapphire.ST_SOLVER_BUDGET]
			addr_stack @a3, frame.model
			addr_stack @a4, frame.model_len
			invoke unown_solver.solve_qf_abv_script
			answer = r0
			a1 = mem64[state + sapphire.ST_CROSS_CHECK]
			if a1 ~= 0 then
				// Independent process, never reuse a stream belonging to a different path.
				a0 = 0
				a2 = script
				a3 = length
				a4 = mem64[stack + frame.timeout]
				a5 = 0
				invoke _pc_run_external
				if r0 >u SOLVE_SAT then
					goto .done
				end
				if answer >u SOLVE_SAT then
					r0 = answer
					goto .done
				end
				if answer ~= r0 then
					goto .disagree
				end
			end
			t0 = mem64[stack + frame.embedded]
			if t0 == solver then
				t0 = mem64[stack + frame.output]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.model]
					mem64[t0] = t1
				end
				r0 = answer
				goto .done
			end
			.primary:
			a0 = proc
			a1 = solver
			a2 = script
			a3 = length
			a4 = mem64[stack + frame.timeout]
			a5 = mem64[stack + frame.output]
			invoke _pc_run_external
			t0 = mem64[state + sapphire.ST_CROSS_CHECK]
			if t0 ~= 0 then
				if r0 <=u SOLVE_SAT then
					if answer ~= r0 then
						.disagree:
						r0 = SOLVE_DISAGREE
					end
				end
			end
			goto .done
			.unknown:
			r0 = SOLVE_UNKNOWN
			.done:
		end
		ret
	end

contract _pc_run_external
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// Only the capability probe may select batch mode. Never retry a failed proof.
_pc_run_external:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sproc @ abi.s0, spath @ abi.s1, obp @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(spa: u8[sys.SPA_SIZE], argv: u64[4], obuf: u64, olen: u64, q_len: u64, q_tmo: u64), align 16
			sproc := a0
			spath := a1
			obp := a5
			mem64[stack + frame.q_len] = a3
			mem64[stack + frame.q_tmo] = a4
			mem64[stack + frame.argv] = spath
			addr.near @t0, .rz_smt2
			mem64[stack + frame.argv + 8] = t0
			addr.near @t0, .rz_in
			mem64[stack + frame.argv + 16] = t0
			t0 = 0
			mem64[stack + frame.argv + 24] = t0
			mem64[stack + frame.obuf] = t0
			mem64[stack + frame.olen] = t0

			addr_stack @t0, frame.spa
			mem64[t0 + sys.SPA_EXE] = spath
			addr_stack @a0, frame.argv
			mem64[t0 + sys.SPA_ARGV] = a0
			mem64[t0 + sys.SPA_IN_BUF] = a2
			mem64[t0 + sys.SPA_IN_LEN] = a3
			addr_stack @a0, frame.obuf
			mem64[t0 + sys.SPA_OUT_BUF] = a0
			addr_stack @a0, frame.olen
			mem64[t0 + sys.SPA_OUT_LEN] = a0
			mem64[t0 + sys.SPA_TIMEOUT] = a4

			if sproc ~= 0 then
				// SP_PID == -2 marks a batch-EOF solver (does not flush `(echo ...)` without stdin EOF).
				// Re-probe if solver path changed; otherwise skip persistent coprocess directly.
				t0 = mem64[sproc + sys.SP_PID]
				t1 = -2
				if t0 == t1 then
					a0 = mem64[sproc + sys.SP_EXE]
					if a0 == spath then
						goto .rs_oneshot
					end
					if a0 ~= 0 then
						a1 := spath
						invoke sys.streq
						if r0 ~= 0 then
							goto .rs_oneshot
						end
					end
					t0 = -1
					mem64[sproc + sys.SP_PID] = t0
				end
				if t0 <s 0 then
					// One-time 250ms streaming probe: empty query sends `(reset)(echo "__SAPPHIRE_END__")`.
					// Streaming solvers answer in ~2ms; batch-EOF solvers mark SP_PID = -2 cleanly.
					addr_stack @t0, frame.spa
					t1 = 0
					mem64[t0 + sys.SPA_IN_LEN] = t1
					movi @t1, 250
					mem64[t0 + sys.SPA_TIMEOUT] = t1
					a0 := sproc
					addr_stack @a1, frame.spa
					invoke sys.solver_proc_query
					addr_stack @t0, frame.spa
					t1 = mem64[stack + frame.q_len]
					mem64[t0 + sys.SPA_IN_LEN] = t1
					t1 = mem64[stack + frame.q_tmo]
					mem64[t0 + sys.SPA_TIMEOUT] = t1
					t1 = 0
					mem64[stack + frame.obuf] = t1
					mem64[stack + frame.olen] = t1
					if r0 ~= 0 then
						t1 = -2
						mem64[sproc + sys.SP_PID] = t1
						mem64[sproc + sys.SP_EXE] = spath
						goto .rs_oneshot
					end
				end
				a0 := sproc
				addr_stack @a1, frame.spa
				invoke sys.solver_proc_query
				if r0 == 0 then
					goto .rs_parse
				end
				goto .rs_failed
			end

			.rs_oneshot:
			addr_stack @a0, frame.spa
			invoke sys.spawn_pipe
			if r0 ~= 0 then
				.rs_failed:
				t0 = -2
				if r0 == t0 then
					r0 = SOLVE_TIMEOUT
				else
					r0 = SOLVE_UNKNOWN
				end
				goto .rs_ret
			end
			.rs_parse:
			if obp ~= 0 then
				t0 = mem64[stack + frame.obuf]
				mem64[obp] = t0
			end
			a0 = mem64[stack + frame.obuf]
			a1 = mem64[stack + frame.olen]
			invoke _pc_parse_z3_status
			.rs_ret:
		end
		ret
	end
.rz_smt2: byte "-smt2", 0
.rz_in:   byte "-in", 0

align 4
// _pc_run_z3(arg0=solver_path, arg1=smt_ptr, arg2=smt_len, arg3=timeout_ms, arg4=out_buf_ptr_or_0) -> ret0=SOLVE_*
_pc_run_z3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		a5 := a4
		a4 := a3
		a3 := a2
		a2 := a1
		a1 := a0
		a0 = 0
		tail_invoke _pc_run_solver
	end

align 4
// _pc_extract_cex(arg0=ProveCtx*, arg1=base_sb*, arg2=base_len, arg3=fail_vc_bool_id) -> (cex_cstr or 0, solver status)
// Appends `(assert (not vc_<id>)) (check-sat) (get-value (r<k>_0 ...))` and formats input values cleanly!
_pc_extract_cex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let r1 @ abi.ret1
		let pctx @ abi.s0, sb @ abi.s1, blen @ abi.s2, vid @ abi.s3, ri @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_mask: u64, obuf: u64, out_sb: u8[verify_expr.StrBuf.SIZE], p: u64, first: u64), align 16
			pctx = a0
			sb = a1
			blen = a2
			vid = a3
			t0 = mem64[pctx + ProveCtx.cd]
			t1 = mem64[t0 + sapphire.CT_IN_MASK]
			if t1 == 0 then
				t1 = 1
			end
			mem64[stack + frame.in_mask] = t1

			// Truncate base_sb back to base_len and append single-VC check + get-value
			mem64[sb + verify_expr.StrBuf.len] = blen
			a0 = sb
			addr.near @a1, .ec_asrt1
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = vid
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .ec_asrt2
			invoke verify_expr.sb_puts

			ri = 0
			while ri <u 32 do
				t0 = mem64[stack + frame.in_mask]
				t1 = 1
				// Check bit ri via loop-safe shift
				a1 = ri
				while a1 >u 0 do
					t0 >>= 1
					a1 -= 1
				end
				t0 &= 1
				if t0 ~= 0 then
					a0 = sb
					a1 = ' '
					invoke verify_expr.sb_putc
					a0 = sb
					a1 = ri
					a2 = 0
					invoke verify_expr.sb_put_reg_ssa
				end
				ri += 1
			end
			a0 = sb
			addr.near @a1, .ec_asrt3
			invoke verify_expr.sb_puts

			t0 = 0
			mem64[stack + frame.obuf] = t0
			a0 := pctx
			a0 += ProveCtx.solver_proc
			a1 = mem64[pctx + ProveCtx.solver_path]
			a2 = mem64[sb + verify_expr.StrBuf.data]
			a3 = mem64[sb + verify_expr.StrBuf.len]
			a4 = mem64[pctx + ProveCtx.timeout_ms]
			addr_stack @a5, frame.obuf
			invoke _pc_run_solver
			if r0 ~= SOLVE_SAT then
				r1 = r0
				r0 = 0
				goto .ec_ret
			end
			a0 = mem64[stack + frame.obuf]
			if a0 == 0 then
				goto .ec_invalid
			end
			// Parse `((r7_0 #x0000000000000001) (r6_0 #x...))` into clean `r7=0x..., r6=0x...`
			mem64[stack + frame.p] = a0
			addr_stack @a0, frame.out_sb
			a1 = 128
			invoke verify_expr.sb_init
			t0 = 1
			mem64[stack + frame.first] = t0

			.ec_scan:
			a0 = mem64[stack + frame.p]
			t0:32 = mem8[a0]
			if t0:32 == 0 then
				goto .ec_done
			end
			// Look for `(r<digits>_0 #x<16 hex>)`
			if t0:32 == '(' then
				t1:32 = mem8[a0 + 1]
				if t1:32 == 'r' then
					a1 = a0
					a1 += 2
					t0:32 = mem8[a1]
					if t0:32 >=u '0' then
						if t0:32 <=u '9' then
							// Found `(r<num>_0 #x<hex>)`!
							t0 = mem64[stack + frame.first]
							if t0 == 0 then
								addr_stack @a0, frame.out_sb
								addr.near @a1, .ec_sep
								invoke verify_expr.sb_puts
							end
							t0 = 0
							mem64[stack + frame.first] = t0
							addr_stack @a0, frame.out_sb
							a1 = 'r'
							invoke verify_expr.sb_putc
							a0 = mem64[stack + frame.p]
							a0 += 2
							mem64[stack + frame.p] = a0
							.ec_rn:
							a0 = mem64[stack + frame.p]
							t0:32 = mem8[a0]
							if t0:32 == 0 then
								goto .ec_invalid
							end
							if t0:32 == '_' then
								goto .ec_find_hx
							end
							if t0:32 == ' ' then
								goto .ec_find_hx
							end
							if t0:32 <u '0' then
								goto .ec_invalid
							elseif t0:32 >u '9' then
								goto .ec_invalid
							end
							a1 = t0
							addr_stack @a0, frame.out_sb
							invoke verify_expr.sb_putc
							a0 = mem64[stack + frame.p]
							a0 += 1
							mem64[stack + frame.p] = a0
							goto .ec_rn
							.ec_find_hx:
							addr_stack @a0, frame.out_sb
							addr.near @a1, .ec_eq0x
							invoke verify_expr.sb_puts
							// Advance to `#x`
							.ec_sk:
							a0 = mem64[stack + frame.p]
							t0:32 = mem8[a0]
							if t0:32 == 0 then
								goto .ec_invalid
							end
							if t0:32 == '#' then
								t1:32 = mem8[a0 + 1]
								if t1:32 == 'x' then
									a0 += 2
									mem64[stack + frame.p] = a0
									ri = 0
									goto .ec_hx
								end
							end
							a0 += 1
							mem64[stack + frame.p] = a0
							goto .ec_sk
							.ec_hx:
							a0 = mem64[stack + frame.p]
							t0:32 = mem8[a0]
							if ri == 16 then
								if t0:32 == ')' then
									goto .ec_next
								end
								goto .ec_invalid
							end
							if t0:32 <u '0' then
								goto .ec_invalid
							end
							if t0:32 >u '9' then
								t1 = t0
								t1 |= 32
								t1 -= 'a'
								if t1 >u 5 then
									goto .ec_invalid
								end
							end
							ri += 1
							a1 = t0
							addr_stack @a0, frame.out_sb
							invoke verify_expr.sb_putc
							a0 = mem64[stack + frame.p]
							a0 += 1
							mem64[stack + frame.p] = a0
							goto .ec_hx
						end
					end
				end
			end
			.ec_next:
			a0 = mem64[stack + frame.p]
			a0 += 1
			mem64[stack + frame.p] = a0
			goto .ec_scan

			.ec_done:
			t0 = mem64[stack + frame.out_sb + verify_expr.StrBuf.len]
			if t0 == 0 then
				.ec_invalid:
				r0 = 0
				r1 = SOLVE_UNKNOWN
			else
				r0 = mem64[stack + frame.out_sb + verify_expr.StrBuf.data]
				r1 = SOLVE_SAT
			end
			.ec_ret:
		end
		ret
	end
.ec_asrt1: byte "(assert (not vc_", 0
.ec_asrt2: byte "))\n(check-sat)\n(get-value (", 0
.ec_asrt3: byte "))\n", 0
.ec_sep:   byte ", ", 0
.ec_eq0x:  byte "=0x", 0

// ============================================================================
// Milestone 4: Inductive Loops, Honest --bmc, & Modular Interprocedural Calls
// ============================================================================

align 4
// _pc_push_next_edge(arg0=CfgNode*, arg1=IsaState*, arg2=pc_id)
// Stages an incoming edge for the next --bmc iteration (uncapped dynamic array).
_pc_push_next_edge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let nd @ abi.s0, is @ abi.s1, pcid @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			nd = a0
			is = a1
			pcid = a2
			a1 = mem64[nd + CfgNode.next_edges]
			t0 = mem64[nd + CfgNode.next_len]
			a2 = mem64[nd + CfgNode.next_cap]
			if a1 == 0 then
				a2 = 4
				mem64[nd + CfgNode.next_cap] = a2
				a0 = InEdge.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[nd + CfgNode.next_edges] = a1
				t0 = mem64[nd + CfgNode.next_len]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[nd + CfgNode.next_cap] = a2
				a0 = InEdge.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[nd + CfgNode.next_edges]
				a2 = mem64[nd + CfgNode.next_len]
				a3 = InEdge.SIZE
				a2 *= a3
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				a1 = r0
				mem64[nd + CfgNode.next_edges] = a1
				t0 = mem64[nd + CfgNode.next_len]
			end
			a0 = InEdge.SIZE
			a0 *= t0
			a0 += a1
			mem64[a0 + InEdge.pc_id] = pcid
			a0 += 8
			a2 = 0
			while a2 <u 296 do
				t1 = mem64[is + a2]
				mem64[a0 + a2] = t1
				a2 += 8
			end
			t0 += 1
			mem64[nd + CfgNode.next_len] = t0
		end
		ret
	end

align 4
// _pc_insn_write_mask(arg0=ProveCtx*, arg1=Stmt*) -> ret0=gp_write_mask, ret1=writes_mem(0/1)
// Sound over-approximation of GP registers and memory modified by a statement inside a loop body.
_pc_insn_write_mask:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, st @ abi.s1, ins @ abi.s2, mnem @ abi.s3, mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wmem: u64, ops: u64, nops: u64), align 16
			pctx = a0
			st = a1
			mask = 0
			t0 = 0
			mem64[stack + frame.wmem] = t0

			t0:32 = mem32[st + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				r0 = 0
				r1 = 0
				goto .iwm_ret
			end
			ins = mem64[st + sapphire.SN_ARG1]
			if ins == 0 then
				r0 = 0
				r1 = 0
				goto .iwm_ret
			end

			t0 = mem64[pctx + ProveCtx.arch]
			if t0 == sapphire.ARCH_AARCH64 then
				mnem = mem64[ins + a64_enc.AI_MNEM]
				t0 = mem64[ins + a64_enc.AI_NOPS]
				mem64[stack + frame.nops] = t0
				t1 = ins
				t1 += a64_enc.AI_OPS
				mem64[stack + frame.ops] = t1

				// bl -> callee outputs | clobbers | x30, writes_mem = 1
				a0 = mnem
				addr.near @a1, .iwm_bl
				invoke sys.strcaseeq
				if r0 ~= 0 then
					movi @mask, 0xffffffff
					t0 = 1
					mem64[stack + frame.wmem] = t0
					goto .iwm_done
				end
				// Branches / cmp / cmn / tst / nop / ret -> no GP write (except ret doesn't write)
				a0 = mnem
				addr.near @a1, .iwm_cmp
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_cmn
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_tst
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_b
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_bdot
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_cbz
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_cbnz
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_tbz
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end
				a0 = mnem
				addr.near @a1, .iwm_tbnz
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .iwm_done
				end

				// Stores: str/stur/strb/strh/stp write memory (+ base writeback if PRE/POST)
				a0 = mnem
				addr.near @a1, .iwm_st
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					t0 = 1
					mem64[stack + frame.wmem] = t0
					goto .iwm_a64_wb
				end

				// ldp writes op0 and op1 (+ base writeback)
				a0 = mnem
				addr.near @a1, .iwm_ldp
				invoke sys.strcaseeq
				if r0 ~= 0 then
					a2 = mem64[stack + frame.ops]
					t0:32 = mem16[a2 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t1 = mem64[a2 + a64_enc.AO_B]
						if t1 <u 31 then
							a0 = 1
							while t1 >u 0 do
								a0 <<= 1
								t1 -= 1
							end
							mask |= a0
						end
					end
					a2 += a64_enc.AO_SIZE
					t0:32 = mem16[a2 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t1 = mem64[a2 + a64_enc.AO_B]
						if t1 <u 31 then
							a0 = 1
							while t1 >u 0 do
								a0 <<= 1
								t1 -= 1
							end
							mask |= a0
						end
					end
					goto .iwm_a64_wb
				end

				// All other A64 instructions write op0 if AOP_REG
				t0 = mem64[stack + frame.nops]
				if t0 >=u 1 then
					a2 = mem64[stack + frame.ops]
					t0:32 = mem16[a2 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0:32 = mem16[a2 + a64_enc.AO_A]
						t1 = mem64[a2 + a64_enc.AO_B]
						if t0 == a64_enc.RCLS_SP then
							t1 = 31
							a0 = 1
							a0 <<= 31
							mask |= a0
						elseif t0 == a64_enc.RCLS_WSP then
							a0 = 1
							a0 <<= 31
							mask |= a0
						elseif t1 <u 31 then
							a0 = 1
							while t1 >u 0 do
								a0 <<= 1
								t1 -= 1
							end
							mask |= a0
						end
					end
				end

				.iwm_a64_wb:
				// Check any AOP_MEM operand for AMEM_PRE / AMEM_POST base writeback
				a1 = 0
				t0 = mem64[stack + frame.nops]
				while a1 <u t0 do
					a2 = a64_enc.AO_SIZE
					a2 *= a1
					t1 = mem64[stack + frame.ops]
					a2 += t1
					t1:32 = mem16[a2 + a64_enc.AO_KIND]
					if t1 == a64_enc.AOP_MEM then
						t1:32 = mem16[a2 + a64_enc.AO_A]
						if t1 == a64_enc.AMEM_PRE then
							t1 = mem64[a2 + a64_enc.AO_B]
							a0 = 1
							while t1 >u 0 do
								a0 <<= 1
								t1 -= 1
							end
							mask |= a0
						elseif t1 == a64_enc.AMEM_POST then
							t1 = mem64[a2 + a64_enc.AO_B]
							a0 = 1
							while t1 >u 0 do
								a0 <<= 1
								t1 -= 1
							end
							mask |= a0
						end
					end
					a1 += 1
				end
				goto .iwm_done
			end

			// x86-64 write mask
			mnem = mem64[ins + x86_enc.XI_MNEM]
			t0:32 = mem8[ins + x86_enc.XI_NOPS]
			mem64[stack + frame.nops] = t0
			t1 = ins
			t1 += x86_enc.XI_OPS
			mem64[stack + frame.ops] = t1

			a0 = mnem
			addr.near @a1, .iwm_call
			invoke sys.strcaseeq
			if r0 ~= 0 then
				movi @mask, 0xffff
				t0 = 1
				mem64[stack + frame.wmem] = t0
				goto .iwm_done
			end
			a0 = mnem
			addr.near @a1, .iwm_cmp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .iwm_done
			end
			a0 = mnem
			addr.near @a1, .iwm_test
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .iwm_done
			end
			t0:32 = mem8[mnem]
			if t0:32 == 'j' then
				goto .iwm_done
			end
			if t0:32 == 'J' then
				goto .iwm_done
			end
			a0 = mnem
			addr.near @a1, .iwm_nop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .iwm_done
			end

			a0 = mnem
			addr.near @a1, .iwm_push
			invoke sys.strcaseeq
			if r0 ~= 0 then
				mask |= 16               // rsp (reg 4)
				t0 = 1
				mem64[stack + frame.wmem] = t0
				goto .iwm_done
			end
			a0 = mnem
			addr.near @a1, .iwm_pop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				mask |= 16               // rsp (reg 4)
			end
			a0 = mnem
			addr.near @a1, .iwm_div
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .iwm_idiv
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				movi @t0, 5
				mask |= t0               // rax(0) | rdx(2)
				goto .iwm_done
			end
			a0 = mnem
			addr.near @a1, .iwm_cqo
			invoke sys.strcaseeq
			if r0 ~= 0 then
				mask |= 4                // rdx(2)
				goto .iwm_done
			end

			// Otherwise op0 is destination (reg or mem)
			t0 = mem64[stack + frame.nops]
			if t0 >=u 1 then
				a2 = mem64[stack + frame.ops]
				t0:32 = mem8[a2 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t1:32 = mem8[a2 + x86_enc.XO_RNUM]
					t0 = smem8[a2 + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP8H then
						t1 -= 4
					end
					if t1 <u 16 then
						a0 = 1
						while t1 >u 0 do
							a0 <<= 1
							t1 -= 1
						end
						mask |= a0
					end
				elseif t0 == x86_enc.XOP_MEM then
					t0 = 1
					mem64[stack + frame.wmem] = t0
				end
			end

			.iwm_done:
			r0 = mask
			r1 = mem64[stack + frame.wmem]
			.iwm_ret:
		end
		ret
	end
.iwm_bl:   byte "bl", 0
.iwm_cmp:  byte "cmp", 0
.iwm_cmn:  byte "cmn", 0
.iwm_tst:  byte "tst", 0
.iwm_b:    byte "b", 0
.iwm_bdot: byte "b.", 0
.iwm_cbz:  byte "cbz", 0
.iwm_cbnz: byte "cbnz", 0
.iwm_tbz:  byte "tbz", 0
.iwm_tbnz: byte "tbnz", 0
.iwm_st:   byte "st", 0
.iwm_ldp:  byte "ldp", 0
.iwm_call: byte "call", 0
.iwm_test: byte "test", 0
.iwm_nop:  byte "nop", 0
.iwm_push: byte "push", 0
.iwm_pop:  byte "pop", 0
.iwm_div:  byte "div", 0
.iwm_idiv: byte "idiv", 0
.iwm_cqo:  byte "cqo", 0

align 4
// _pc_prep_loops(arg0=ProveCtx*) -> ret0: 0=acyclic, 1=inductive, 2=bmc, -1=unannotated(fail-closed), -2=parse_err
_pc_prep_loops:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, hi @ abi.s1, hnd @ abi.s2, ai @ abi.s3, an @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h_file: u64, h_line: u64, err_p: u64, all_inv: u64, vis: u64, q: u64, qh: u64, qt: u64, inv_l_len: u64, used_an: u64, chk_i: u64, blocked: u64), align 16
			pctx = a0
			t0 = mem64[pctx + ProveCtx.has_loop]
			if t0 == 0 then
				r0 = 0
				goto .pl_ret
			end

			t0 = 1
			mem64[stack + frame.all_inv] = t0
			a0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.used_an] = r0

			// For every loop header node `hi`, bind // prove: invariant & decreases and compute natural loop body mod_set!
			hi = 0
			.pl_hlp:
			t0 = mem64[pctx + ProveCtx.node_len]
			if hi >=u t0 then
				goto .pl_done_hdrs
			end
			hnd = CfgNode.SIZE
			hnd *= hi
			t0 = mem64[pctx + ProveCtx.nodes]
			hnd += t0
			t0 = mem64[hnd + CfgNode.is_hdr]
			if t0 == 0 then
				hi += 1
				goto .pl_hlp
			end

			a0 = mem64[hnd + CfgNode.stmt_idx]
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_FILE]
			mem64[stack + frame.h_file] = t0
			t0 = mem64[r0 + sapphire.SN_LINE]
			mem64[stack + frame.h_line] = t0
			t0 = 0
			mem64[stack + frame.inv_l_len] = t0

			// Scan ST_PROVE_ANNOTS for PA_INVARIANT / PA_DECREASES immediately preceding this loop header
			// (unconsumed, same file, annot.line <= h_line + 1, and ZERO intervening CFG statements!)
			ai = 0
			.pl_alp:
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			if ai >=u t0 then
				goto .pl_adone
			end
			a0 = mem64[stack + frame.used_an]
			t0:32 = mem8[a0 + ai]
			if t0:32 ~= 0 then
				ai += 1
				goto .pl_alp
			end
			an = sapphire.PAN_SIZE
			an *= ai
			t0 = mem64[state + sapphire.ST_PROVE_ANNOTS]
			an += t0
			t0 = mem64[an + sapphire.PAN_KIND]
			if t0 ~= sapphire.PA_INVARIANT then
				if t0 ~= sapphire.PA_DECREASES then
					ai += 1
					goto .pl_alp
				end
			end
			t0 = mem64[an + sapphire.PAN_LINE]
			t1 = mem64[stack + frame.h_line]
			a2 = t1
			a2 += 1
			if t0 >u a2 then
				ai += 1
				goto .pl_alp
			end
			a0 = mem64[an + sapphire.PAN_FILE]
			a1 = mem64[stack + frame.h_file]
			invoke sys.streq
			if r0 == 0 then
				ai += 1
				goto .pl_alp
			end
			// Reject if ANY CFG statement (instruction or label) lies strictly between annot.line and h_line!
			t0 = 0
			mem64[stack + frame.blocked] = t0
			mem64[stack + frame.chk_i] = t0
			.pl_blk_lp:
			t0 = mem64[stack + frame.chk_i]
			t1 = mem64[pctx + ProveCtx.node_len]
			if t0 >=u t1 then
				goto .pl_blk_dn
			end
			a0 = CfgNode.SIZE
			a0 *= t0
			a1 = mem64[pctx + ProveCtx.nodes]
			a0 += a1
			a0 = mem64[a0 + CfgNode.stmt_idx]
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_LINE]
			a1 = mem64[an + sapphire.PAN_LINE]
			a2 = mem64[stack + frame.h_line]
			if t0 >=u a1 then
				if t0 <u a2 then
					a0 = mem64[r0 + sapphire.SN_FILE]
					a1 = mem64[stack + frame.h_file]
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.blocked] = t0
						goto .pl_blk_dn
					end
				end
			end
			t0 = mem64[stack + frame.chk_i]
			t0 += 1
			mem64[stack + frame.chk_i] = t0
			goto .pl_blk_lp
			.pl_blk_dn:
			t0 = mem64[stack + frame.blocked]
			if t0 ~= 0 then
				ai += 1
				goto .pl_alp
			end
			// Mark annotation consumed so no second loop can steal it!
			a0 = mem64[stack + frame.used_an]
			t0 = 1
			mem8[a0 + ai] = t0

			// Parse predicate expression!
			a0 = mem64[an + sapphire.PAN_TEXT]
			a1 = mem64[pctx + ProveCtx.cd]
			a1 = mem64[a1 + sapphire.CT_MOD]
			addr_stack @a2, frame.err_p
			invoke verify_expr.parse_pred
			if r0 == 0 then
				t0 = mem64[stack + frame.err_p]
				mem64[pctx + ProveCtx.detail] = t0
				t0 = mem64[an + sapphire.PAN_LINE]
				mem64[pctx + ProveCtx.fail_line] = t0
				r0 = -2
				goto .pl_ret
			end
			t0 = mem64[an + sapphire.PAN_KIND]
			if t0 == sapphire.PA_INVARIANT then
				a3 = r0
				a0 = hnd
				a0 += CfgNode.inv_arr
				a1 = hnd
				a1 += CfgNode.inv_len
				a2 = hnd
				a2 += CfgNode.inv_cap
				invoke _pc_push_u64
				a0 = hnd
				a0 += CfgNode.inv_lines
				addr_stack @a1, frame.inv_l_len
				a2 = hnd
				a2 += CfgNode.inv_l_cap
				a3 = an
				invoke _pc_push_u64
			else
				mem64[hnd + CfgNode.dec_expr] = r0
				mem64[hnd + CfgNode.dec_line] = an
			end
			ai += 1
			goto .pl_alp

			.pl_adone:
			t0 = mem64[hnd + CfgNode.inv_len]
			if t0 == 0 then
				t0 = 0
				mem64[stack + frame.all_inv] = t0
				t1 = mem64[stack + frame.h_line]
				mem64[pctx + ProveCtx.loop_line] = t1
				hi += 1
				goto .pl_hlp
			end

			// Compute exact natural loop body B(hi) via reverse-BFS from all backedge sources targeting `hi`!
			t0 = mem64[pctx + ProveCtx.node_len]
			a0 = t0
			invoke sys.alloc
			mem64[stack + frame.vis] = r0
			a0 = mem64[pctx + ProveCtx.node_len]
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.q] = r0
			t0 = 0
			mem64[stack + frame.qh] = t0
			mem64[stack + frame.qt] = t0

			// Mark header `hi` in B(hi)
			a0 = mem64[stack + frame.vis]
			t0 = 1
			mem8[a0 + hi] = t0
			// Seed queue with every node `u` having a backedge to `hi`
			ai = 0
			.pl_seed_lp:
			t0 = mem64[pctx + ProveCtx.node_len]
			if ai >=u t0 then
				goto .pl_bfs_lp
			end
			an = CfgNode.SIZE
			an *= ai
			t0 = mem64[pctx + ProveCtx.nodes]
			an += t0
			a2 = 0
			t0 = mem64[an + CfgNode.is_back0]
			if t0 ~= 0 then
				t1 = mem64[an + CfgNode.succ0]
				if t1 == hi then
					a2 = 1
				end
			end
			t0 = mem64[an + CfgNode.is_back1]
			if t0 ~= 0 then
				t1 = mem64[an + CfgNode.succ1]
				if t1 == hi then
					a2 = 1
				end
			end
			if a2 ~= 0 then
				a0 = mem64[stack + frame.vis]
				t0:32 = mem8[a0 + ai]
				if t0:32 == 0 then
					t0 = 1
					mem8[a0 + ai] = t0
					a1 = mem64[stack + frame.q]
					t1 = mem64[stack + frame.qt]
					mem64[a1 + t1 * 8] = ai
					t1 += 1
					mem64[stack + frame.qt] = t1
				end
			end
			ai += 1
			goto .pl_seed_lp

			.pl_bfs_lp:
			t0 = mem64[stack + frame.qh]
			t1 = mem64[stack + frame.qt]
			if t0 >=u t1 then
				goto .pl_mod_scan
			end
			a1 = mem64[stack + frame.q]
			a2 = mem64[a1 + t0 * 8]       // popped node `v`
			t0 += 1
			mem64[stack + frame.qh] = t0
			// Find all predecessors `u` with non-backedge `u -> v`
			ai = 0
			.pl_pred_lp:
			t0 = mem64[pctx + ProveCtx.node_len]
			if ai >=u t0 then
				goto .pl_bfs_lp
			end
			a0 = mem64[stack + frame.vis]
			t0:32 = mem8[a0 + ai]
			if t0:32 ~= 0 then
				ai += 1
				goto .pl_pred_lp
			end
			an = CfgNode.SIZE
			an *= ai
			t0 = mem64[pctx + ProveCtx.nodes]
			an += t0
			a3 = 0
			t0 = mem64[an + CfgNode.succ0]
			if t0 == a2 then
				a3 = 1
			end
			t0 = mem64[an + CfgNode.succ1]
			if t0 == a2 then
				a3 = 1
			end
			if a3 ~= 0 then
				t0 = 1
				mem8[a0 + ai] = t0
				a1 = mem64[stack + frame.q]
				t1 = mem64[stack + frame.qt]
				mem64[a1 + t1 * 8] = ai
				t1 += 1
				mem64[stack + frame.qt] = t1
			end
			ai += 1
			goto .pl_pred_lp

			.pl_mod_scan:
			// Accumulate write masks of all nodes in B(hi)
			t0 = 0
			mem64[hnd + CfgNode.mod_regs] = t0
			mem64[hnd + CfgNode.mod_mem] = t0
			ai = 0
			.pl_ms_lp:
			t0 = mem64[pctx + ProveCtx.node_len]
			if ai >=u t0 then
				hi += 1
				goto .pl_hlp
			end
			a0 = mem64[stack + frame.vis]
			t0:32 = mem8[a0 + ai]
			if t0:32 ~= 0 then
				an = CfgNode.SIZE
				an *= ai
				t0 = mem64[pctx + ProveCtx.nodes]
				an += t0
				a0 = mem64[an + CfgNode.stmt_idx]
				invoke core.stmt_ptr
				a1 = r0
				a0 = pctx
				invoke _pc_insn_write_mask
				t0 = mem64[hnd + CfgNode.mod_regs]
				t0 |= r0
				mem64[hnd + CfgNode.mod_regs] = t0
				t1 = mem64[hnd + CfgNode.mod_mem]
				t1 |= r1
				mem64[hnd + CfgNode.mod_mem] = t1
			end
			ai += 1
			goto .pl_ms_lp

			.pl_done_hdrs:
			t0 = mem64[stack + frame.all_inv]
			if t0 ~= 0 then
				r0 = 1
				goto .pl_ret
			end
			// Some loop lacks invariant: allow ONLY if user explicitly requested --bmc <k>
			a0 = mem64[pctx + ProveCtx.cfg]
			t0 = mem64[a0 + cli.CFG_BMC_K]
			if t0 ~= 0 then
				r0 = 2
				goto .pl_ret
			end
			r0 = -1
			.pl_ret:
		end
		ret
	end

align 4
// _pc_emit_backedge_vcs(arg0=ProveCtx*, arg1=IsaState*, arg2=hdr_node*, arg3=edge_pc_id, arg4=old_regs_ptr)
// Emits inductive consecution (VCK_INV_STEP) and optional termination (VCK_DECREASES) VCs on a loop backedge!
_pc_emit_backedge_vcs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, is @ abi.s1, hnd @ abi.s2, pcid @ abi.s3, ii @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(env: u8[verify_expr.EmitEnv.SIZE], sb: u64, vcid: u64), align 16
			pctx = a0
			is = a1
			hnd = a2
			pcid = a3
			t0 = mem64[is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = t0

			addr_stack @a0, frame.env
			mem64[a0 + verify_expr.EmitEnv.cur_regs] = is
			mem64[a0 + verify_expr.EmitEnv.old_regs] = a4
			t0 = mem64[is + verify_isa.IsaState.mem_ver]
			mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
			t0 = 0
			mem64[a0 + verify_expr.EmitEnv.old_mem] = t0

			// 1. Consecution: edge_pc ==> inv_i(back_state, old_state)
			ii = 0
			.ebv_lp:
			t0 = mem64[hnd + CfgNode.inv_len]
			if ii >=u t0 then
				goto .ebv_dec
			end
			a0 = is
			addr.near @a1, .ebv_vc
			invoke verify_isa._def_bool_open
			mem64[stack + frame.vcid] = r0
			if pcid ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ebv_imp
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = pcid
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			a1 = mem64[hnd + CfgNode.inv_arr]
			a1 = mem64[a1 + ii * 8]
			a0 = mem64[stack + frame.sb]
			addr_stack @a2, frame.env
			invoke verify_expr.emit_smt_bool
			if pcid ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke verify_isa._def_close
			a2 = mem64[hnd + CfgNode.inv_lines]
			a2 = mem64[a2 + ii * 8]
			a0 = pctx
			a1 = mem64[stack + frame.vcid]
			a3 = VCK_INV_STEP
			invoke _pc_annotation_vc
			ii += 1
			goto .ebv_lp

			// 2. Termination: edge_pc ==> (bvult decreases(back_state) t_<dec_start_id>)
			.ebv_dec:
			t0 = mem64[hnd + CfgNode.dec_expr]
			if t0 == 0 then
				goto .ebv_ret
			end
			a0 = is
			addr.near @a1, .ebv_vc
			invoke verify_isa._def_bool_open
			mem64[stack + frame.vcid] = r0
			if pcid ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ebv_imp
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = pcid
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ebv_bvult
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[hnd + CfgNode.dec_expr]
			addr_stack @a2, frame.env
			invoke verify_expr.emit_smt_bv64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[hnd + CfgNode.dec_start_id]
			invoke verify_isa._put_tmp
			a0 = mem64[stack + frame.sb]
			a1 = ')'
			invoke verify_expr.sb_putc
			if pcid ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke verify_isa._def_close
			a0 = pctx
			a1 = mem64[stack + frame.vcid]
			a2 = mem64[hnd + CfgNode.dec_line]
			a3 = VCK_DECREASES
			invoke _pc_annotation_vc

			.ebv_ret:
		end
		ret
	end
.ebv_vc:    byte "vc_", 0
.ebv_imp:   byte "(=> pc_", 0
.ebv_bvult: byte "(bvult ", 0

align 4
// _pc_bind_annots(arg0=ProveCtx*)
// Attaches every PA_ASSERT / PA_ASSUME within the routine's (file, [min_line, max_line]) span
// to the earliest CfgNode with st.line >= pan.line (supporting both standalone & trailing lines!).
_pc_bind_annots:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, ai @ abi.s1, an @ abi.s2, best_nd @ abi.s3, best_ln @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r_file: u64, min_ln: u64, max_ln: u64, ni: u64, nd: u64, st_ln: u64), align 16
			pctx = a0
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			if t0 == 0 then
				goto .ba_ret
			end
			t0 = mem64[pctx + ProveCtx.node_len]
			if t0 == 0 then
				goto .ba_ret
			end

			// Compute routine file & [min_line, max_line] from all reachable CfgNodes
			a0 = mem64[pctx + ProveCtx.nodes]
			a0 = mem64[a0 + CfgNode.stmt_idx]
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_FILE]
			mem64[stack + frame.r_file] = t0
			t0 = mem64[r0 + sapphire.SN_LINE]
			mem64[stack + frame.min_ln] = t0
			mem64[stack + frame.max_ln] = t0

			t0 = 1
			mem64[stack + frame.ni] = t0
			.ba_span_lp:
			t0 = mem64[stack + frame.ni]
			t1 = mem64[pctx + ProveCtx.node_len]
			if t0 >=u t1 then
				goto .ba_span_dn
			end
			a0 = CfgNode.SIZE
			a0 *= t0
			a1 = mem64[pctx + ProveCtx.nodes]
			a0 += a1
			a0 = mem64[a0 + CfgNode.stmt_idx]
			invoke core.stmt_ptr
			t1 = mem64[r0 + sapphire.SN_LINE]
			mem64[stack + frame.st_ln] = t1
			a0 = mem64[r0 + sapphire.SN_FILE]
			a1 = mem64[stack + frame.r_file]
			invoke sys.streq
			if r0 ~= 0 then
				t1 = mem64[stack + frame.st_ln]
				t0 = mem64[stack + frame.min_ln]
				if t1 <u t0 then
					mem64[stack + frame.min_ln] = t1
				end
				t0 = mem64[stack + frame.max_ln]
				if t1 >u t0 then
					mem64[stack + frame.max_ln] = t1
				end
			end
			t0 = mem64[stack + frame.ni]
			t0 += 1
			mem64[stack + frame.ni] = t0
			goto .ba_span_lp
			.ba_span_dn:

			// Bind each PA_ASSERT / PA_ASSUME in [min_ln, max_ln] to earliest CfgNode with st.line >= pan.line
			ai = 0
			.ba_an_lp:
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			if ai >=u t0 then
				goto .ba_ret
			end
			an = sapphire.PAN_SIZE
			an *= ai
			t0 = mem64[state + sapphire.ST_PROVE_ANNOTS]
			an += t0
			t0 = mem64[an + sapphire.PAN_KIND]
			if t0 ~= sapphire.PA_ASSERT then
				if t0 ~= sapphire.PA_ASSUME then
					ai += 1
					goto .ba_an_lp
				end
			end
			t0 = mem64[an + sapphire.PAN_LINE]
			t1 = mem64[stack + frame.min_ln]
			if t0 <u t1 then
				ai += 1
				goto .ba_an_lp
			end
			t1 = mem64[stack + frame.max_ln]
			if t0 >u t1 then
				ai += 1
				goto .ba_an_lp
			end
			a0 = mem64[an + sapphire.PAN_FILE]
			a1 = mem64[stack + frame.r_file]
			invoke sys.streq
			if r0 == 0 then
				ai += 1
				goto .ba_an_lp
			end

			// Find CfgNode in same file with smallest st.line >= pan.line (preferring STMT_INSN on ties)
			best_nd = 0
			best_ln = -1
			t0 = 0
			mem64[stack + frame.ni] = t0
			.ba_find_lp:
			t0 = mem64[stack + frame.ni]
			t1 = mem64[pctx + ProveCtx.node_len]
			if t0 >=u t1 then
				goto .ba_find_dn
			end
			a0 = CfgNode.SIZE
			a0 *= t0
			a1 = mem64[pctx + ProveCtx.nodes]
			a0 += a1
			mem64[stack + frame.nd] = a0
			a0 = mem64[a0 + CfgNode.stmt_idx]
			invoke core.stmt_ptr
			t1 = mem64[r0 + sapphire.SN_LINE]
			mem64[stack + frame.st_ln] = t1
			a2 = mem64[an + sapphire.PAN_LINE]
			if t1 >=u a2 then
				if t1 <u best_ln then
					a0 = mem64[r0 + sapphire.SN_FILE]
					a1 = mem64[stack + frame.r_file]
					invoke sys.streq
					if r0 ~= 0 then
						best_ln = mem64[stack + frame.st_ln]
						best_nd = mem64[stack + frame.nd]
					end
				end
			end
			t0 = mem64[stack + frame.ni]
			t0 += 1
			mem64[stack + frame.ni] = t0
			goto .ba_find_lp

			.ba_find_dn:
			if best_nd ~= 0 then
				// Count each annotation once, even when BMC revisits its node.
				t0 = mem64[an + sapphire.PAN_KIND]
				if t0 == sapphire.PA_ASSUME then
					t0 = mem64[pctx + ProveCtx.assumes]
					t0 += 1
					mem64[pctx + ProveCtx.assumes] = t0
				end
				a0 = best_nd
				a0 += CfgNode.annots
				a1 = best_nd
				a1 += CfgNode.annot_len
				a2 = best_nd
				a2 += CfgNode.annot_cap
				a3 = an
				invoke _pc_push_u64
			end
			ai += 1
			goto .ba_an_lp

			.ba_ret:
		end
		ret
	end

align 4
// _pc_ct_reaches(arg0=ProveCtx*, arg1=start_ci, arg2=target_ci) -> ret0=1 if start_ci can transitively call target_ci
// Sound call-graph cycle detector rejecting direct and mutual recursion (uncapped BFS).
_pc_ct_reaches:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, tgt @ abi.s1, vis @ abi.s2, q @ abi.s3, cur_ci @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nct: u64, qh: u64, qt: u64, sidx: u64, end_st: u64, st: u64, c_ci: u64), align 16
			pctx = a0
			cur_ci = a1
			tgt = a2
			if cur_ci == tgt then
				r0 = 1
				goto .cr_ret
			end
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			mem64[stack + frame.nct] = t0
			if t0 == 0 then
				r0 = 0
				goto .cr_ret
			end
			a0 = t0
			invoke sys.alloc
			vis = r0
			a0 = mem64[stack + frame.nct]
			a0 <<= 3
			invoke sys.alloc
			q = r0
			t0 = 1
			mem8[vis + cur_ci] = t0
			mem64[q] = cur_ci
			t0 = 0
			mem64[stack + frame.qh] = t0
			t0 = 1
			mem64[stack + frame.qt] = t0

			.cr_bfs:
			t0 = mem64[stack + frame.qh]
			t1 = mem64[stack + frame.qt]
			if t0 >=u t1 then
				r0 = 0
				goto .cr_ret
			end
			cur_ci = mem64[q + t0 * 8]
			t0 += 1
			mem64[stack + frame.qh] = t0

			// Locate entry statement of cur_ci and scan forward until next non-local label or ret/end
			a0 = sapphire.CT_SIZE
			a0 *= cur_ci
			t0 = mem64[state + sapphire.ST_CONTRACTS]
			a0 += t0
			a1 = mem64[a0 + sapphire.CT_NAME]
			a0 = mem64[a0 + sapphire.CT_MOD]
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				goto .cr_bfs
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .cr_bfs
			end
			t0 = mem64[pctx + ProveCtx.sym2stmt]
			t0 = mem64[t0 + r0 * 8]
			if t0 <s 0 then
				goto .cr_bfs
			end
			t0 += 1
			mem64[stack + frame.sidx] = t0
			t1 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.end_st] = t1

			.cr_scan:
			t0 = mem64[stack + frame.sidx]
			t1 = mem64[stack + frame.end_st]
			if t0 >=u t1 then
				goto .cr_bfs
			end
			a0 = t0
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 == sapphire.STMT_LABEL then
				// Stop at next top-level routine label (SYM_LABEL, not local/private)
				a0 = mem64[r0 + sapphire.SN_ARG1]
				invoke core.sym_ptr
				t1 = mem64[r0 + sapphire.SM_KIND]
				if t1 == sapphire.SYM_LABEL then
					goto .cr_bfs
				end
			elseif t0 == sapphire.STMT_INSN then
				a0 = pctx
				a1 = mem64[stack + frame.sidx]
				invoke _pc_classify_stmt
				if r0 == verify_isa.STEP_CALL then
					a2 = mem64[stack + frame.st]
					a0 = mem64[a2 + sapphire.SN_ARG1]
					if a0 ~= 0 then
						t0 = mem64[pctx + ProveCtx.arch]
						if t0 == sapphire.ARCH_AARCH64 then
							t1 = mem64[a0 + a64_enc.AI_NOPS]
							if t1 == 1 then
								a0 += a64_enc.AI_OPS
								t1:32 = mem16[a0 + a64_enc.AO_KIND]
								if t1 == a64_enc.AOP_IMM then
									a1 = mem64[a0 + a64_enc.AO_E]
									a0 = a2
									invoke advise.resolve_expr_to_label_sym
									goto .cr_got_sym
								end
							end
						else
							t1:32 = mem8[a0 + x86_enc.XI_NOPS]
							if t1 == 1 then
								a0 += x86_enc.XI_OPS
								t1:32 = mem8[a0 + x86_enc.XO_KIND]
								if t1 == x86_enc.XOP_IMM then
									a1 = mem64[a0 + x86_enc.XO_BASE_CLS]
									a0 = a2
									invoke advise.resolve_expr_to_label_sym
									goto .cr_got_sym
								end
							end
						end
					end
					goto .cr_snext
					.cr_got_sym:
					if r0 >=s 0 then
						a0 := r0
						invoke core.sym_ptr
						a1 = mem64[r0 + sapphire.SM_NAME]
						a0 = mem64[r0 + sapphire.SM_MOD]
						invoke advise_contracts.find_contract_for_sym
						if r0 ~= 0 then
							t0 = r0
							t1 = mem64[state + sapphire.ST_CONTRACTS]
							t0 -= t1
							t1 = sapphire.CT_SIZE
							if_arch aarch64
								udiv @a2, @t0, @t1
							elseif_arch x86
								mov rax, @t0
								xor edx, edx
								div @t1
								mov @a2, rax
							end
							if a2 == tgt then
								r0 = 1
								goto .cr_ret
							end
							t0:32 = mem8[vis + a2]
							if t0:32 == 0 then
								t0 = 1
								mem8[vis + a2] = t0
								t1 = mem64[stack + frame.qt]
								mem64[q + t1 * 8] = a2
								t1 += 1
								mem64[stack + frame.qt] = t1
							end
						end
					end
				end
			end
			.cr_snext:
			t0 = mem64[stack + frame.sidx]
			t0 += 1
			mem64[stack + frame.sidx] = t0
			goto .cr_scan

			.cr_ret:
		end
		ret
	end

align 4
// _pc_handle_call(arg0=ProveCtx*, arg1=IsaState*, arg2=Stmt*) -> ret0: 1=ok, 2=noreturn, 0=unproven, -1=spec_err
// Modular Hoare call rule: prove callee requires/disjoint, havoc outputs|clobbers|mem, assume callee ensures!
_pc_handle_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, is @ abi.s1, st @ abi.s2, c_ct @ abi.s3, c_ci @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pre_regs: u64[32], pre_mem: u64, env: u8[verify_expr.EmitEnv.SIZE], caller_env: u8[verify_expr.EmitEnv.SIZE], old_zeros: u64[32], sb: u64, err_p: u64, ci: u64, cl_p: u64, vcid: u64, ri: u64, quad: u64[4], mod_m: u64, is_wr_cl: u64, ncand: u64), align 16
			pctx = a0
			is = a1
			st = a2
			t0 = mem64[is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = t0

			// Resolve direct call target symbol
			a0 = mem64[st + sapphire.SN_ARG1]
			if a0 == 0 then
				goto .hc_uncon
			end
			t0 = mem64[pctx + ProveCtx.arch]
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = mem64[a0 + a64_enc.AI_NOPS]
				if t1 ~= 1 then
					goto .hc_uncon
				end
				a0 += a64_enc.AI_OPS
				t1:32 = mem16[a0 + a64_enc.AO_KIND]
				if t1 ~= a64_enc.AOP_IMM then
					goto .hc_uncon
				end
				a1 = mem64[a0 + a64_enc.AO_E]
			else
				t1:32 = mem8[a0 + x86_enc.XI_NOPS]
				if t1 ~= 1 then
					goto .hc_uncon
				end
				a0 += x86_enc.XI_OPS
				t1:32 = mem8[a0 + x86_enc.XO_KIND]
				if t1 ~= x86_enc.XOP_IMM then
					goto .hc_uncon
				end
				a1 = mem64[a0 + x86_enc.XO_BASE_CLS]
			end
			a0 = st
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .hc_uncon
			end
			a0 := r0
			invoke core.sym_ptr
			a1 = mem64[r0 + sapphire.SM_NAME]
			a0 = mem64[r0 + sapphire.SM_MOD]
			invoke advise_contracts.find_contract_for_sym
			if r0 == 0 then
				goto .hc_uncon
			end
			c_ct = r0
			t0 = mem64[c_ct + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_TRUSTED
			if t0 ~= 0 then
				t0 = mem64[pctx + ProveCtx.assumes]
				t0 += 1
				mem64[pctx + ProveCtx.assumes] = t0
			end
			// Compute callee contract index c_ci = (c_ct - ST_CONTRACTS) / CT_SIZE
			t0 = c_ct
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 -= t1
			t1 = sapphire.CT_SIZE
			if_arch aarch64
				udiv @c_ci, @t0, @t1
			elseif_arch x86
				mov rax, @t0
				xor edx, edx
				div @t1
				mov @c_ci, rax
			end

			// Reject direct and mutual recursion (prevents circular self-proofs!)
			a0 = pctx
			a1 = c_ci
			a2 = mem64[pctx + ProveCtx.ct_idx]
			invoke _pc_ct_reaches
			if r0 ~= 0 then
				addr.near @t0, .m_hc_recur
				mem64[pctx + ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + ProveCtx.fail_line] = t0
				r0 = 0
				goto .hc_ret
			end

			// Snapshot pre-call registers & memory
			addr_stack @a0, frame.pre_regs
			t0 = 0
			while t0 <u 256 do
				t1 = mem64[is + t0]
				mem64[a0 + t0] = t1
				t0 += 8
			end
			t0 = mem64[is + verify_isa.IsaState.mem_ver]
			mem64[stack + frame.pre_mem] = t0

			// 1. Prove callee's `requires` and `disjoint` VCs in pre-call state!
			addr_stack @a0, frame.env
			addr_stack @t0, frame.pre_regs
			mem64[a0 + verify_expr.EmitEnv.cur_regs] = t0
			mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
			t0 = mem64[stack + frame.pre_mem]
			mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
			mem64[a0 + verify_expr.EmitEnv.old_mem] = t0

			t0 = 0
			mem64[stack + frame.ci] = t0
			.hc_req_lp:
			t0 = mem64[stack + frame.ci]
			t1 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			if t0 >=u t1 then
				goto .hc_havoc
			end
			a2 = sapphire.PCL_SIZE
			a2 *= t0
			a3 = mem64[state + sapphire.ST_PROVE_CLAUSES]
			a2 += a3
			t0 = mem64[a2 + sapphire.PCL_CT_IDX]
			if t0 ~= c_ci then
				t0 = mem64[stack + frame.ci]
				t0 += 1
				mem64[stack + frame.ci] = t0
				goto .hc_req_lp
			end
			mem64[stack + frame.cl_p] = a2
			t1 = mem64[a2 + sapphire.PCL_KIND]
			if t1 == sapphire.PC_REQUIRES then
				a0 = mem64[a2 + sapphire.PCL_TEXT]
				a1 = mem64[a2 + sapphire.PCL_MOD]
				addr_stack @a2, frame.err_p
				invoke verify_expr.parse_pred
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = -1
					goto .hc_ret
				end
				mem64[stack + frame.err_p] = r0
				a0 := r0
				a1 = 0
				invoke verify_expr.try_discharge_vexpr_static
				if r0 == 1 then
					goto .hc_req_next
				end
				a0 = is
				addr.near @a1, .hc_vc
				invoke verify_isa._def_bool_open
				mem64[stack + frame.vcid] = r0
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .hc_imp
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = mem64[is + verify_isa.IsaState.path_cond]
					invoke verify_expr.sb_put_u64
					a0 = mem64[stack + frame.sb]
					a1 = ' '
					invoke verify_expr.sb_putc
				end
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.err_p]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bool
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
				end
				a0 = is
				invoke verify_isa._def_close
				a0 = pctx
				a1 = mem64[stack + frame.vcid]
				a2 = mem64[st + sapphire.SN_LINE]
				a3 = VCK_CALL_REQ
				a4 = mem64[st + sapphire.SN_FILE]
				invoke _pc_push_vc
				goto .hc_clause
			elseif t1 == sapphire.PC_DISJOINT then
				a0 = mem64[a2 + sapphire.PCL_TEXT]
				a1 = mem64[a2 + sapphire.PCL_MOD]
				addr_stack @a2, frame.quad
				addr_stack @a3, frame.err_p
				invoke verify_expr.parse_disjoint_quad
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					t0 = mem64[st + sapphire.SN_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = -1
					goto .hc_ret
				end
				a0 = is
				addr.near @a1, .hc_vc
				invoke verify_isa._def_bool_open
				mem64[stack + frame.vcid] = r0
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .hc_imp
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = mem64[is + verify_isa.IsaState.path_cond]
					invoke verify_expr.sb_put_u64
					a0 = mem64[stack + frame.sb]
					a1 = ' '
					invoke verify_expr.sb_putc
				end
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_dj1
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.quad]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_dj2
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.quad + 8]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_dj3
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.quad + 16]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_dj4
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.quad + 24]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_dj5
				invoke verify_expr.sb_puts
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
				end
				a0 = is
				invoke verify_isa._def_close
				a0 = pctx
				a1 = mem64[stack + frame.vcid]
				a2 = mem64[st + sapphire.SN_LINE]
				a3 = VCK_CALL_REQ
				a4 = mem64[st + sapphire.SN_FILE]
				invoke _pc_push_vc
				goto .hc_clause
			elseif t1 == sapphire.PC_WRITES then
				// Under --check-mem: prove callee writes[cb, cl] is contained in caller writes!
				t0 = mem64[is + verify_isa.IsaState.check_mem]
				if t0 ~= 0 then
					t0 = 1
					mem64[stack + frame.is_wr_cl] = t0
					goto .hc_chk_reg
				end
			elseif t1 == sapphire.PC_READS then
				// Under --check-mem: prove callee reads[cb, cl] is contained in caller reads|writes!
				t0 = mem64[is + verify_isa.IsaState.check_mem]
				if t0 ~= 0 then
					t0 = 0
					mem64[stack + frame.is_wr_cl] = t0
					goto .hc_chk_reg
				end
			end
			goto .hc_req_next

			.hc_chk_reg:
			a2 = mem64[stack + frame.cl_p]
			a0 = mem64[a2 + sapphire.PCL_TEXT]
			a1 = mem64[a2 + sapphire.PCL_MOD]
			addr_stack @a2, frame.quad
			addr_stack @a3, frame.err_p
			invoke verify_expr.parse_region_pair
			if r0 == 0 then
				t0 = mem64[stack + frame.err_p]
				mem64[pctx + ProveCtx.detail] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[pctx + ProveCtx.fail_line] = t0
				r0 = -1
				goto .hc_ret
			end
			// Zero old_zeros[32] and build caller_env for caller's reads/writes specs!
			addr_stack @a0, frame.old_zeros
			t0 = 0
			t1 = 0
			while t0 <u 256 do
				mem64[a0 + t0] = t1
				t0 += 8
			end
			addr_stack @a1, frame.caller_env
			mem64[a1 + verify_expr.EmitEnv.cur_regs] = a0
			mem64[a1 + verify_expr.EmitEnv.old_regs] = a0
			mem64[a1 + verify_expr.EmitEnv.cur_mem] = t1
			mem64[a1 + verify_expr.EmitEnv.old_mem] = t1

			a0 = mem64[pctx + ProveCtx.wr_len]
			t0 = mem64[stack + frame.is_wr_cl]
			if t0 == 0 then
				t1 = mem64[pctx + ProveCtx.rd_len]
				a0 += t1
			end
			mem64[stack + frame.ncand] = a0

			a0 = is
			addr.near @a1, .hc_vc
			invoke verify_isa._def_bool_open
			mem64[stack + frame.vcid] = r0
			t0 = mem64[is + verify_isa.IsaState.path_cond]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_imp
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[is + verify_isa.IsaState.path_cond]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			// (let ((_cb <callee_base>) (_cl <callee_len>)) (or (= _cl #x0) (and (bvuge (bvadd _cb _cl) _cb) <in caller regions>)))
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .hc_rg1
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.quad]
			addr_stack @a2, frame.env
			invoke verify_expr.emit_smt_bv64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .hc_rg2
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.quad + 8]
			addr_stack @a2, frame.env
			invoke verify_expr.emit_smt_bv64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .hc_rg3
			invoke verify_expr.sb_puts
			t0 = mem64[stack + frame.ncand]
			if t0 == 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_rg_f
				invoke verify_expr.sb_puts
			else
				if t0 >u 1 then
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .hc_rg_or
					invoke verify_expr.sb_puts
				end
				// Emit containment in each caller writes region
				t0 = 0
				mem64[stack + frame.ri] = t0
				.hc_cw_lp:
				t0 = mem64[stack + frame.ri]
				t1 = mem64[pctx + ProveCtx.wr_len]
				if t0 >=u t1 then
					goto .hc_cr_chk
				end
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_rg_c1
				invoke verify_expr.sb_puts
				t0 = mem64[stack + frame.ri]
				a2 = RegionSpec.SIZE
				a2 *= t0
				t1 = mem64[pctx + ProveCtx.wr_arr]
				a2 += t1
				a1 = mem64[a2 + RegionSpec.base]
				a0 = mem64[stack + frame.sb]
				addr_stack @a2, frame.caller_env
				invoke verify_expr.emit_smt_bv64
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_rg_c2
				invoke verify_expr.sb_puts
				t0 = mem64[stack + frame.ri]
				a2 = RegionSpec.SIZE
				a2 *= t0
				t1 = mem64[pctx + ProveCtx.wr_arr]
				a2 += t1
				a1 = mem64[a2 + RegionSpec.len]
				a0 = mem64[stack + frame.sb]
				addr_stack @a2, frame.caller_env
				invoke verify_expr.emit_smt_bv64
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_rg_c3
				invoke verify_expr.sb_puts
				t0 = mem64[stack + frame.ri]
				t0 += 1
				mem64[stack + frame.ri] = t0
				goto .hc_cw_lp

				.hc_cr_chk:
				t0 = mem64[stack + frame.is_wr_cl]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ri] = t0
					.hc_cr_lp:
					t0 = mem64[stack + frame.ri]
					t1 = mem64[pctx + ProveCtx.rd_len]
					if t0 >=u t1 then
						goto .hc_rg_cor
					end
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .hc_rg_c1
					invoke verify_expr.sb_puts
					t0 = mem64[stack + frame.ri]
					a2 = RegionSpec.SIZE
					a2 *= t0
					t1 = mem64[pctx + ProveCtx.rd_arr]
					a2 += t1
					a1 = mem64[a2 + RegionSpec.base]
					a0 = mem64[stack + frame.sb]
					addr_stack @a2, frame.caller_env
					invoke verify_expr.emit_smt_bv64
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .hc_rg_c2
					invoke verify_expr.sb_puts
					t0 = mem64[stack + frame.ri]
					a2 = RegionSpec.SIZE
					a2 *= t0
					t1 = mem64[pctx + ProveCtx.rd_arr]
					a2 += t1
					a1 = mem64[a2 + RegionSpec.len]
					a0 = mem64[stack + frame.sb]
					addr_stack @a2, frame.caller_env
					invoke verify_expr.emit_smt_bv64
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .hc_rg_c3
					invoke verify_expr.sb_puts
					t0 = mem64[stack + frame.ri]
					t0 += 1
					mem64[stack + frame.ri] = t0
					goto .hc_cr_lp
				end

				.hc_rg_cor:
				t0 = mem64[stack + frame.ncand]
				if t0 >u 1 then
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
				end
			end
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .hc_rg_end
			invoke verify_expr.sb_puts
			t0 = mem64[is + verify_isa.IsaState.path_cond]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke verify_isa._def_close
			a0 = pctx
			a1 = mem64[stack + frame.vcid]
			a2 = mem64[st + sapphire.SN_LINE]
			t0 = mem64[stack + frame.is_wr_cl]
			if t0 ~= 0 then
				a3 = VCK_MEM_WR
			else
				a3 = VCK_MEM_RD
			end
			a4 = mem64[st + sapphire.SN_FILE]
			invoke _pc_push_vc
			.hc_clause:
			t1 = mem64[stack + frame.cl_p]
			t1 = mem64[t1 + sapphire.PCL_TEXT]
			mem64[r0 + VcRec.clause] = t1

			.hc_req_next:
			t0 = mem64[stack + frame.ci]
			t0 += 1
			mem64[stack + frame.ci] = t0
			goto .hc_req_lp

			// 2. Soundly havoc callee outputs | clobbers (+ x30 on A64 bl) + flags + memory!
			.hc_havoc:
			t0 = mem64[c_ct + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_NORETURN
			if t0 ~= 0 then
				r0 = 2
				goto .hc_ret
			end
			t0 = mem64[c_ct + sapphire.CT_OUT_MASK]
			t1 = mem64[c_ct + sapphire.CT_CLOB_MASK]
			t0 |= t1
			t1 = mem64[pctx + ProveCtx.arch]
			if t1 == sapphire.ARCH_AARCH64 then
				movi @a1, 1 << 30
				t0 |= a1
			end
			mem64[stack + frame.mod_m] = t0
			t0 = 0
			mem64[stack + frame.ri] = t0
			.hc_hr_lp:
			t0 = mem64[stack + frame.ri]
			t1 = mem64[pctx + ProveCtx.nregs]
			if t0 >=u t1 then
				goto .hc_hflg
			end
			a0 = mem64[stack + frame.mod_m]
			a1 = t0
			while a1 >u 0 do
				a0 >>= 1
				a1 -= 1
			end
			a0 &= 1
			if a0 ~= 0 then
				a0 = is
				invoke verify_isa._fresh_id
				mem64[stack + frame.vcid] = r0
				t0 = mem64[stack + frame.ri]
				mem64[is + t0 * 8] = r0
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_dreg1
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.ri]
				a2 = mem64[stack + frame.vcid]
				invoke verify_expr.sb_put_reg_ssa
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .hc_dreg2
				invoke verify_expr.sb_puts
			end
			t0 = mem64[stack + frame.ri]
			t0 += 1
			mem64[stack + frame.ri] = t0
			goto .hc_hr_lp

			.hc_hflg:
			t0 = mem64[c_ct + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_CLOB_FLAGS
			if t0 ~= 0 then
				a0 = is
				invoke verify_isa._havoc_flags
			end
			// Soundly havoc memory (fresh mem_<id>) so caller never assumes memory purity of callees!
			a0 = is
			invoke verify_isa._fresh_id
			mem64[stack + frame.vcid] = r0
			mem64[is + verify_isa.IsaState.mem_ver] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .hc_dmem1
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.vcid]
			invoke verify_expr.sb_put_mem_ssa
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .hc_dmem2
			invoke verify_expr.sb_puts

			// 3. Assume callee's `ensures` (with cur=post_is and old=pre_regs/pre_mem)!
			addr_stack @a0, frame.env
			mem64[a0 + verify_expr.EmitEnv.cur_regs] = is
			addr_stack @t0, frame.pre_regs
			mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
			t0 = mem64[is + verify_isa.IsaState.mem_ver]
			mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
			t0 = mem64[stack + frame.pre_mem]
			mem64[a0 + verify_expr.EmitEnv.old_mem] = t0

			t0 = 0
			mem64[stack + frame.ci] = t0
			.hc_ens_lp:
			t0 = mem64[stack + frame.ci]
			t1 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			if t0 >=u t1 then
				r0 = 1
				goto .hc_ret
			end
			a2 = sapphire.PCL_SIZE
			a2 *= t0
			a3 = mem64[state + sapphire.ST_PROVE_CLAUSES]
			a2 += a3
			t0 = mem64[a2 + sapphire.PCL_CT_IDX]
			if t0 == c_ci then
				t1 = mem64[a2 + sapphire.PCL_KIND]
				if t1 == sapphire.PC_ENSURES then
					a0 = mem64[a2 + sapphire.PCL_TEXT]
					a1 = mem64[a2 + sapphire.PCL_MOD]
					addr_stack @a2, frame.err_p
					invoke verify_expr.parse_pred
					if r0 == 0 then
						t0 = mem64[stack + frame.err_p]
						mem64[pctx + ProveCtx.detail] = t0
						t0 = mem64[st + sapphire.SN_LINE]
						mem64[pctx + ProveCtx.fail_line] = t0
						r0 = -1
						goto .hc_ret
					end
					mem64[stack + frame.err_p] = r0
					a1 = mem64[stack + frame.err_p]
					a0 = is
					addr_stack @a2, frame.env
					invoke _pc_assume
				end
			end
			t0 = mem64[stack + frame.ci]
			t0 += 1
			mem64[stack + frame.ci] = t0
			goto .hc_ens_lp

			.hc_uncon:
			addr.near @t0, .m_hc_uncon
			mem64[pctx + ProveCtx.detail] = t0
			t0 = mem64[st + sapphire.SN_LINE]
			mem64[pctx + ProveCtx.fail_line] = t0
			r0 = 0
			.hc_ret:
		end
		ret
	end
.hc_vc:      byte "vc_", 0
.hc_imp:     byte "(=> pc_", 0
.hc_dreg1:   byte "(declare-const ", 0
.hc_dreg2:   byte " (_ BitVec 64))\n", 0
.hc_dmem1:   byte "(declare-const ", 0
.hc_dmem2:   byte " (Array (_ BitVec 64) (_ BitVec 8)))\n", 0
.hc_dj1:     byte "(let ((_b1 ", 0
.hc_dj2:     byte ") (_l1 ", 0
.hc_dj3:     byte ") (_b2 ", 0
.hc_dj4:     byte ") (_l2 ", 0
.hc_dj5:     byte ")) (let ((_e1 (bvadd _b1 _l1)) (_e2 (bvadd _b2 _l2))) (and (bvuge _e1 _b1) (bvuge _e2 _b2) (or (= _l1 #x0000000000000000) (= _l2 #x0000000000000000) (bvule _e1 _b2) (bvule _e2 _b1)))))", 0
.m_hc_uncon: byte "call to uncontracted or indirect callee", 0
.m_hc_recur: byte "recursive call requires well-founded termination proof", 0
.hc_rg1:     byte "(let ((_cb ", 0
.hc_rg2:     byte ") (_cl ", 0
.hc_rg3:     byte ")) (or (= _cl #x0000000000000000) (and (bvuge (bvadd _cb _cl) _cb) ", 0
.hc_rg_f:    byte "false", 0
.hc_rg_or:   byte "(or", 0
.hc_rg_c1:   byte " (let ((_pb ", 0
.hc_rg_c2:   byte ") (_pl ", 0
.hc_rg_c3:   byte ")) (and (bvuge (bvadd _pb _pl) _pb) (bvuge _cb _pb) (bvule (bvadd _cb _cl) (bvadd _pb _pl))))", 0
.hc_rg_end:  byte ")))", 0

// ============================================================================
// Core Per-Routine Prover
// ============================================================================

align 4
contract _pc_fast
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
// A false consequent alone is not a counterexample on an infeasible path.
_pc_fast:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let regs @ abi.arg3
		let pctx @ abi.s0, path @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			pctx = a0
			path = a2
			a0 = a1
			a1 = regs
			invoke verify_expr.try_discharge_vexpr_static
			if r0 == 0 then
				t0 = mem64[pctx + ProveCtx.req_len]
				t0 |= path
				t1 = mem64[pctx + ProveCtx.dj_len]
				t0 |= t1
				t1 = mem64[pctx + ProveCtx.assumes]
				t0 |= t1
				t1 = mem64[pctx + ProveCtx.has_loop]
				t0 |= t1
				t1 = mem64[pctx + ProveCtx.has_calls]
				t0 |= t1
				if t0 ~= 0 then
					r0 = -1
				end
			end
		end
		ret
	end

align 4
contract _pc_direct_witness
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
// Unreferenced inputs are free; complete only those with zero. Never use
// a default for an input whose term could not be evaluated in the model.
_pc_direct_witness:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, a2 @ abi.arg2, t0 @ abi.t0
		let session @ abi.s0, terms @ abi.s1, mask @ abi.s2, reg @ abi.s3, value @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			session = a0
			terms = a1
			terms += verify_expr.DirectEnv.terms
			mask = mem64[a2 + sapphire.CT_IN_MASK]
			if mask == 0 then
				addr.near @r0, zero_witness
				goto .done
			end
			reg = 0
			mem64[state + sapphire.ST_OUT_LEN] = reg
			while mask ~= 0 do
				t0 = mask
				t0 &= 1
				if t0 ~= 0 then
					value = 0
					a1 = mem64[terms + reg * 8]
					if a1 ~= 0 then
						a1 -= 1
						a0 = session
						invoke unown_solver.eval_bv64
						if r1 == 0 then
							r0 = 0
							goto .done
						end
						value = r0
					end
					t0 = mem64[state + sapphire.ST_OUT_LEN]
					if t0 ~= 0 then
						addr.near @a0, .separator
						invoke sys.out_cstr
					end
					a0 = 'r'
					invoke sys.out_push_byte
					a0 = reg
					invoke sys.out_dec
					addr.near @a0, .equal_hex
					invoke sys.out_cstr
					a0 = value
					a1 = 16
					invoke sys.out_hex_pad
				end
				reg += 1
				mask >>= 1
			end
			a0 = mem64[state + sapphire.ST_OUT_BUF]
			a1 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.strndup
			.done:
		end
		ret
	end
.separator: byte ", ", 0
.equal_hex: byte "=0x", 0

align 4
contract _pc_direct_contract
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
// Only an unconditional, pure contract may omit the SSA definitions.
// The entire query is requires(entry) AND NOT ensures(exit).
_pc_direct_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pc @ abi.s0, session @ abi.s1, goal @ abi.s2, idx @ abi.s3, env @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(view: u8[verify_expr.DirectEnv.SIZE], fail_idx: u64), align 16
			pc = a0
			mem64[stack + frame.fail_idx] = a2
			addr_stack @env, frame.view
			mem64[env + verify_expr.DirectEnv.old_regs] = a1
			t0 = mem64[state + sapphire.ST_CROSS_CHECK]
			t1 = mem64[pc + ProveCtx.has_loop]
			t0 |= t1
			t1 = mem64[pc + ProveCtx.has_calls]
			t0 |= t1
			t1 = mem64[pc + ProveCtx.assumes]
			t0 |= t1
			t1 = mem64[pc + ProveCtx.dj_len]
			t0 |= t1
			if t0 ~= 0 then
				goto .script
			end
			t0 = mem64[pc + ProveCtx.exit_len]
			if t0 ~= 1 then
				goto .script
			end
			t0 = mem64[pc + ProveCtx.exits]
			t1 = mem64[t0 + InEdge.pc_id]
			if t1 ~= 0 then
				goto .script
			end
			idx = 0
			t0 = mem64[pc + ProveCtx.vcs]
			t1 = mem64[pc + ProveCtx.vc_len]
			while idx <u t1 do
				a0 = mem64[t0 + VcRec.kind]
				if a0 ~= VCK_ENSURES then
					goto .script
				end
				t0 += VcRec.SIZE
				idx += 1
			end
			invoke unown_solver.identity
			t0 = mem64[pc + ProveCtx.solver_path]
			if r0 ~= t0 then
				goto .script
			end
			a0 = mem64[state + sapphire.ST_SOLVER_BUDGET]
			invoke unown_solver.session_create
			session = r0
			if session == 0 then
				goto .script
			end
			t0 = mem64[pc + ProveCtx.exits]
			t0 += InEdge.regs
			mem64[env + verify_expr.DirectEnv.cur_regs] = t0
			idx = verify_expr.DirectEnv.terms
			t0 = 0
			while idx <u verify_expr.DirectEnv.SIZE do
				mem64[env + idx] = t0
				idx += 8
			end
			idx = 0
			.post:
			t0 = mem64[pc + ProveCtx.vc_len]
			if idx >=u t0 then
				goto .negate
			end
			a0 = session
			a1 = mem64[pc + ProveCtx.vcs]
			t0 = VcRec.SIZE
			t0 *= idx
			a1 += t0
			a1 = mem64[a1 + VcRec.predicate]
			a2 = env
			invoke verify_expr.lower_vexpr_bool
			movi @t0, verify_expr.NO_TERM
			if r0 == t0 then
				goto .unsupported
			end
			t0 = VcRec.SIZE
			t0 *= idx
			t1 = mem64[pc + ProveCtx.vcs]
			t0 += t1
			mem64[t0 + VcRec.predicate] = r0
			if idx ~= 0 then
				a2 = r0
				a0 = session
				a1 = goal
				invoke unown_solver.mk_and2
				movi @t0, verify_expr.NO_TERM
				if r0 == t0 then
					goto .unsupported
				end
			end
			goal = r0
			idx += 1
			goto .post
			.negate:
			a0 = session
			a1 = goal
			invoke unown_solver.mk_not
			goal = r0
			t0 = mem64[env + verify_expr.DirectEnv.old_regs]
			mem64[env + verify_expr.DirectEnv.cur_regs] = t0
			idx = 0
			.pre:
			movi @t0, verify_expr.NO_TERM
			if goal == t0 then
				goto .unsupported
			end
			t0 = mem64[pc + ProveCtx.req_len]
			if idx >=u t0 then
				goto .solve
			end
			a0 = session
			a1 = mem64[pc + ProveCtx.req_arr]
			a1 = mem64[a1 + idx * 8]
			a2 = env
			invoke verify_expr.lower_vexpr_bool
			movi @t0, verify_expr.NO_TERM
			if r0 == t0 then
				goto .unsupported
			end
			a2 = r0
			a0 = session
			a1 = goal
			invoke unown_solver.mk_and2
			goal = r0
			idx += 1
			goto .pre
			.solve:
			a0 = session
			a1 = goal
			invoke unown_solver.assert_term
			if r0 == 0 then
				goal = SOLVE_UNKNOWN
				goto .release
			end
			a0 = session
			invoke unown_solver.check_sat
			goal = r0
			if goal ~= SOLVE_SAT then
				goto .release
			end
			goal = SOLVE_UNKNOWN
			idx = 0
			.find_false:
			t0 = mem64[pc + ProveCtx.vc_len]
			if idx >=u t0 then
				goto .release
			end
			a0 = session
			a1 = mem64[pc + ProveCtx.vcs]
			t0 = VcRec.SIZE
			t0 *= idx
			a1 += t0
			a1 = mem64[a1 + VcRec.predicate]
			invoke unown_solver.eval_bool
			let ok @ abi.ret1
			if ok == 0 then
				goto .release
			end
			if r0 ~= 0 then
				idx += 1
				goto .find_false
			end
			a0 = session
			a1 = env
			a2 = mem64[pc + ProveCtx.cd]
			invoke _pc_direct_witness
			if r0 == 0 then
				goto .release
			end
			mem64[pc + ProveCtx.cex] = r0
			t0 = mem64[stack + frame.fail_idx]
			mem64[t0] = idx
			goal = SOLVE_SAT
			goto .release
			.unsupported:
			goal = -1
			.release:
			a0 = session
			invoke unown_solver.session_destroy
			r0 = goal
			goto .done
			.script:
			r0 = -1
			.done:
		end
		ret
	end

align 4
// _pc_cache_key(pctx, smt, len, key32) -> 1; stable semantic and contract identity.
_pc_cache_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, key @ abi.s1, idx @ abi.s2, item @ abi.s3, text @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hash: u8[blake3.Blake3Ctx.SIZE], config: u8[72]), align 16
			pctx = a0
			key = a3
			mem64[stack + frame.config] = a1
			mem64[stack + frame.config + 8] = a2
			addr_stack @a0, frame.hash
			invoke blake3.init
			movi @t0, sapphire.SAPPHIRE_VER_MAJOR | (sapphire.SAPPHIRE_VER_MINOR << 16) | (sapphire.SAPPHIRE_VER_PATCH << 32)
			mem64[stack + frame.config + 16] = t0
			t0 = mem64[state + sapphire.ST_ABI]
			mem64[stack + frame.config + 24] = t0
			t0 = mem64[state + sapphire.ST_OPT_LEVEL]
			mem64[stack + frame.config + 32] = t0
			t0 = 1
			mem64[stack + frame.config + 40] = t0
			t0 = mem64[pctx + ProveCtx.cfg]
			t0 = mem64[t0 + cli.CFG_PROVE_FLAGS]
			mem64[stack + frame.config + 48] = t0
			t0 = mem64[pctx + ProveCtx.cfg]
			t0 = mem64[t0 + cli.CFG_BMC_K]
			mem64[stack + frame.config + 56] = t0
			addr_stack @a0, frame.hash
			addr_stack @a1, frame.config
			a1 += 16
			t0 = mem64[state + sapphire.ST_SOLVER_BUDGET]
			mem64[stack + frame.config + 64] = t0
			a2 = 56
			invoke blake3.update
			text = mem64[pctx + ProveCtx.solver_id]
			if text ~= 0 then
				a0 = text
				invoke sys.strlen
				t0 := r0
				addr_stack @a0, frame.hash
				a1 = text
				a2 = t0
				invoke blake3.update
				// Share the executable digest across obligations in this proof run.
				t0 = mem64[pctx + ProveCtx.solver_digest_ready]
				if t0 == 0 then
					invoke unown_solver.identity
					if text ~= r0 then
						a0 = text
						a1 = pctx
						a1 += ProveCtx.solver_digest
						invoke cache._dependency
						mem64[pctx + ProveCtx.solver_digest_ready] = r0
					end
				end
				t0 = mem64[pctx + ProveCtx.solver_digest_ready]
				if t0 ~= 0 then
					addr_stack @a0, frame.hash
					a1 = pctx
					a1 += ProveCtx.solver_digest
					a2 = 32
					invoke blake3.update
				end
			end
			addr_stack @a0, frame.hash
			a1 = mem64[stack + frame.config]
			a2 = mem64[stack + frame.config + 8]
			invoke blake3.update
			// Bind evidence to reachable instructions, not unrelated image bytes.
			idx = 0
			text = mem64[pctx + ProveCtx.nodes]
			.ck_code:
			t0 = mem64[pctx + ProveCtx.node_len]
			if idx >=u t0 then
				goto .ck_code_done
			end
			a0 = mem64[text + CfgNode.stmt_idx]
			invoke core.stmt_ptr
			item = mem64[r0 + sapphire.SN_OFFSET]
			a2 = mem64[r0 + sapphire.SN_SIZE_B]
			t0 = mem64[pctx + ProveCtx.image_len]
			if item >u t0 then
				goto .ck_invalid
			end
			t0 -= item
			if a2 >u t0 then
				goto .ck_invalid
			end
			t0 = mem64[state + sapphire.ST_ORG]
			t0 += item
			mem64[stack + frame.config] = t0
			mem64[stack + frame.config + 8] = a2
			addr_stack @a0, frame.hash
			addr_stack @a1, frame.config
			a2 = 16
			invoke blake3.update
			addr_stack @a0, frame.hash
			a1 = mem64[pctx + ProveCtx.binary]
			a1 += item
			a2 = mem64[stack + frame.config + 8]
			invoke blake3.update
			idx += 1
			text += CfgNode.SIZE
			goto .ck_code
			.ck_code_done:
			idx = 0
			.ck_contract:
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if idx >=u t0 then
				goto .ck_clauses
			end
			a0 = idx
			movi @a1, sapphire.CT_SIZE
			a0 *= a1
			item = mem64[state + sapphire.ST_CONTRACTS]
			item += a0
			text = mem64[item + sapphire.CT_NAME]
			if text ~= 0 then
				a0 = text
				invoke sys.strlen
				t0 := r0
				addr_stack @a0, frame.hash
				a1 = text
				a2 = t0
				invoke blake3.update
			end
			addr_stack @a0, frame.hash
			a1 = item
			a1 += sapphire.CT_IN_MASK
			a2 = 64
			invoke blake3.update
			idx += 1
			goto .ck_contract
			.ck_clauses:
			idx = 0
			.ck_clause:
			t0 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			if idx >=u t0 then
				goto .ck_annots
			end
			a0 = idx
			movi @a1, sapphire.PCL_SIZE
			a0 *= a1
			item = mem64[state + sapphire.ST_PROVE_CLAUSES]
			item += a0
			t0 = mem64[item + sapphire.PCL_KIND]
			mem64[stack + frame.config] = t0
			addr_stack @a0, frame.hash
			addr_stack @a1, frame.config
			a2 = 8
			invoke blake3.update
			text = mem64[item + sapphire.PCL_TEXT]
			if text ~= 0 then
				a0 = text
				invoke sys.strlen
				t0 := r0
				addr_stack @a0, frame.hash
				a1 = text
				a2 = t0
				invoke blake3.update
			end
			idx += 1
			goto .ck_clause
			.ck_annots:
			idx = 0
			.ck_annot:
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			if idx >=u t0 then
				goto .ck_done
			end
			a0 = idx
			movi @a1, sapphire.PAN_SIZE
			a0 *= a1
			item = mem64[state + sapphire.ST_PROVE_ANNOTS]
			item += a0
			t0 = mem64[item + sapphire.PAN_KIND]
			mem64[stack + frame.config] = t0
			addr_stack @a0, frame.hash
			addr_stack @a1, frame.config
			a2 = 8
			invoke blake3.update
			text = mem64[item + sapphire.PAN_TEXT]
			if text ~= 0 then
				a0 = text
				invoke sys.strlen
				t0 := r0
				addr_stack @a0, frame.hash
				a1 = text
				a2 = t0
				invoke blake3.update
			end
			idx += 1
			goto .ck_annot
			.ck_done:
			addr_stack @a0, frame.hash
			a1 = key
			a2 = 32
			invoke blake3.finish
			r0 = 1
			goto .ck_return
			.ck_invalid:
			r0 = 0
			.ck_return:
		end
		ret
	end

_pc_hit: byte "proof_cache_hit", 0
_pc_fresh: byte "reproved", 0
align 4
// _pc_prove_one(arg0=ProveCtx*, arg1=contract_idx) -> ret0=PST_*
_pc_prove_one:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pctx @ abi.s0, cd @ abi.s1, is @ abi.s2, sb @ abi.s3, ti @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_buf: u8[verify_isa.IsaState.SIZE], smt_sb: u8[verify_expr.StrBuf.SIZE], env: u8[verify_expr.EmitEnv.SIZE], old_regs: u64[32], entry_st: u64, base_len: u64, nd: u64, st: u64, ai: u64, err_p: u64, pcid: u64, vcid: u64, ei: u64, fail_idx: u64, loop_mode: u64, pass_i: u64, max_pass: u64, ri: u64, clause: u64, key: u8[32], evidence: u64, witness: u64, cached: u64), align 16
			pctx = a0
			mem64[pctx + ProveCtx.ct_idx] = a1
			t0 = sapphire.CT_SIZE
			t0 *= a1
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			cd = t0
			cd += t1
			mem64[pctx + ProveCtx.cd] = cd

			t0 = 0
			mem64[pctx + ProveCtx.vc_len] = t0
			mem64[pctx + ProveCtx.exit_len] = t0
			mem64[pctx + ProveCtx.assumes] = t0
			mem64[pctx + ProveCtx.detail] = t0
			mem64[pctx + ProveCtx.cex] = t0
			mem64[pctx + ProveCtx.fail_line] = t0
			mem64[pctx + ProveCtx.obligation] = t0
			mem64[pctx + ProveCtx.reference] = t0
			mem64[pctx + ProveCtx.has_calls] = t0
			mem64[pctx + ProveCtx.current_stmt] = t0
			mem64[pctx + ProveCtx.fail_offset] = t0
			mem64[pctx + ProveCtx.fail_insn] = t0
			addr.near @t1, solver_static
			mem64[pctx + ProveCtx.solver_id] = t1
			mem64[state + sapphire.ST_SOLVER_ID] = t1
			mem64[stack + frame.cached] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[pctx + ProveCtx.fail_file] = t0
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_TRUSTED
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
				if t0 == 0 then
					goto .po_trusted
				end
				goto .po_entry
			end

			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_CALLBACK
			if t0 ~= 0 then
				addr.near @t0, .m_callback
				mem64[pctx + ProveCtx.detail] = t0
				r0 = PST_EXCLUDED
				goto .po_ret
			end

			// Gather & parse contract formal clauses
			a0 = pctx
			invoke _pc_gather_clauses
			if r0 == 0 then
				r0 = PST_VIOLATED
				goto .po_ret
			end

			.po_entry:
			// Resolve routine entry statement (following aliases)
			a0 = mem64[cd + sapphire.CT_MOD]
			a1 = mem64[cd + sapphire.CT_NAME]
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				addr.near @t0, .m_po_nosym
				mem64[pctx + ProveCtx.detail] = t0
				r0 = PST_UNPROVEN
				goto .po_ret
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				addr.near @t0, .m_po_nosym
				mem64[pctx + ProveCtx.detail] = t0
				r0 = PST_UNPROVEN
				goto .po_ret
			end
			t0 = mem64[pctx + ProveCtx.sym2stmt]
			t0 = mem64[t0 + r0 * 8]
			if t0 <s 0 then
				addr.near @t0, .m_po_nosym
				mem64[pctx + ProveCtx.detail] = t0
				r0 = PST_UNPROVEN
				goto .po_ret
			end
			mem64[stack + frame.entry_st] = t0

			// Build CFG & detect loops
			a0 = pctx
			a1 = t0
			invoke _pc_build_cfg
			if r0 == 0 then
				r0 = PST_UNPROVEN
				goto .po_ret
			end

			a0 = pctx
			invoke _pc_bind_annots
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_TRUSTED
			if t0 ~= 0 then
				.po_trusted:
				addr.near @t0, .m_trusted
				mem64[pctx + ProveCtx.detail] = t0
				r0 = PST_TRUSTED
				goto .po_ret
			end
			t0 = mem64[pctx + ProveCtx.image]
			if t0 ~= 0 then
				t0 = mem64[pctx + ProveCtx.has_loop]
				t1 = mem64[cd + sapphire.CT_OUT_VEC]
				t0 |= t1
				if t0 ~= 0 then
					goto .po_unsupported
				end
				goto .po_acyclic
			end

			// Constant-Time Non-Interference verification (--check-ct)
			t0 = mem64[pctx + ProveCtx.cfg]
			t0 = mem64[t0 + cli.CFG_PROVE_FLAGS]
			t0 &= sapphire.PROVEF_CHECK_CT
			if t0 ~= 0 then
				a0 = pctx
				invoke verify_ct.verify_ct_routine
				if r0 ~= PST_PROVEN then
					goto .po_ret
				end
				// If no SMT obligations exist (ensures/reads/writes/--check-mem/--check-arith/PA_ASSERT), CT proof alone completes!
				t0 = mem64[pctx + ProveCtx.cfg]
				t0 = mem64[t0 + cli.CFG_PROVE_FLAGS]
				t0 &= sapphire.PROVEF_CHECK_MEM | sapphire.PROVEF_CHECK_ARITH
				t1 = mem64[pctx + ProveCtx.ens_len]
				t0 |= t1
				t1 = mem64[pctx + ProveCtx.rd_len]
				t0 |= t1
				t1 = mem64[pctx + ProveCtx.wr_len]
				t0 |= t1
				if t0 == 0 then
					// Also check if any CfgNode has a bound PA_ASSERT
					ti = 0
					t1 = mem64[pctx + ProveCtx.node_len]
					while ti <u t1 do
						a0 = CfgNode.SIZE
						a0 *= ti
						a1 = mem64[pctx + ProveCtx.nodes]
						a0 += a1
						a2 = mem64[a0 + CfgNode.annot_len]
						if a2 ~= 0 then
							t0 = 1
							break
						end
						ti += 1
					end
				end
				if t0 == 0 then
					r0 = PST_PROVEN
					goto .po_ret
				end
			end

			.po_acyclic:
			// Prepare loops: 0=acyclic, 1=inductive, 2=bmc, -1=unannotated(fail-closed), -2=parse_err
			a0 = pctx
			invoke _pc_prep_loops
			mem64[stack + frame.loop_mode] = r0
			t0 = -1
			if r0 == t0 then
				addr.near @t0, .m_po_loop
				mem64[pctx + ProveCtx.detail] = t0
				t1 = mem64[pctx + ProveCtx.loop_line]
				mem64[pctx + ProveCtx.fail_line] = t1
				r0 = PST_UNPROVEN
				goto .po_ret
			end
			t0 = -2
			if r0 == t0 then
				r0 = PST_VIOLATED
				goto .po_ret
			end
			t0 = 0
			if r0 == 2 then
				a0 = mem64[pctx + ProveCtx.cfg]
				t0 = mem64[a0 + cli.CFG_BMC_K]
			end
			mem64[stack + frame.max_pass] = t0

			// Initialize StrBuf and zeroed IsaState + old_regs[32]
			addr_stack @sb, frame.smt_sb
			a0 = sb
			movi @a1, 4096
			invoke verify_expr.sb_init

			addr_stack @is, frame.is_buf
			t0 = 0
			t1 = 0
			while t0 <u verify_isa.IsaState.SIZE do
				mem64[is + t0] = t1
				t0 += 8
			end
			t0 = 1
			mem64[is + verify_isa.IsaState.next_id] = t0
			mem64[is + verify_isa.IsaState.sb_defs] = sb
			t0 = mem64[pctx + ProveCtx.arch]
			mem64[is + verify_isa.IsaState.arch] = t0
			t1 = mem64[pctx + ProveCtx.cfg]
			t0 = mem64[t1 + cli.CFG_PROVE_FLAGS]
			a0 = t0
			a0 &= sapphire.PROVEF_CHECK_MEM
			if a0 == 0 then
				// Also auto-enable memory-bounds checking if routine declares reads or writes!
				a1 = mem64[pctx + ProveCtx.rd_len]
				a2 = mem64[pctx + ProveCtx.wr_len]
				a1 |= a2
				if a1 ~= 0 then
					a0 = 1
				end
			else
				a0 = 1
			end
			mem64[is + verify_isa.IsaState.check_mem] = a0
			a0 = t0
			a0 &= sapphire.PROVEF_CHECK_ARITH
			t1 = mem64[pctx + ProveCtx.image]
			a0 |= t1
			if a0 ~= 0 then
				a0 = 1
			end
			mem64[is + verify_isa.IsaState.check_arith] = a0

			addr_stack @a0, frame.old_regs
			t0 = 0
			t1 = 0
			while t0 <u 256 do
				mem64[a0 + t0] = t1
				t0 += 8
			end

			// Emit SMT-LIB2 header & symbolic initial state (r0_0..rN_0, flags, mem_0)
			a0 = sb
			addr.near @a1, .po_hdr
			invoke verify_expr.sb_puts
			ti = 0
			.po_dreg_lp:
			t0 = mem64[pctx + ProveCtx.nregs]
			if ti >=u t0 then
				goto .po_dreg_dn
			end
				a0 = sb
				addr.near @a1, .po_dreg1
				invoke verify_expr.sb_puts
				a0 = sb
				a1 = ti
				a2 = 0
				invoke verify_expr.sb_put_reg_ssa
				a0 = sb
				addr.near @a1, .po_dreg2
				invoke verify_expr.sb_puts
				ti += 1
			goto .po_dreg_lp
			.po_dreg_dn:
			a0 = sb
			addr.near @a1, .po_dflgs
			invoke verify_expr.sb_puts

			// Entry EmitEnv (cur == old == 0)
			addr_stack @a0, frame.env
			addr_stack @t0, frame.old_regs
			mem64[a0 + verify_expr.EmitEnv.cur_regs] = t0
			mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
			t0 = 0
			mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
			mem64[a0 + verify_expr.EmitEnv.old_mem] = t0

			// Assert routine `requires` preconditions
			ti = 0
			.po_req_lp:
			t0 = mem64[pctx + ProveCtx.req_len]
			if ti >=u t0 then
				goto .po_req_dn
			end
				a0 = sb
				addr.near @a1, .po_asrt_o
				invoke verify_expr.sb_puts
				a1 = mem64[pctx + ProveCtx.req_arr]
				a1 = mem64[a1 + ti * 8]
				a0 = sb
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bool
				a0 = sb
				addr.near @a1, .po_asrt_c
				invoke verify_expr.sb_puts
				ti += 1
			goto .po_req_lp
			.po_req_dn:

			// Assert `disjoint` preconditions
			ti = 0
			.po_dj_lp:
			t0 = mem64[pctx + ProveCtx.dj_len]
			if ti >=u t0 then
				goto .po_dj_dn
			end
				// Emit exact disjoint(b1, l1, b2, l2)
				mem64[stack + frame.nd] = ti
				a0 = sb
				addr.near @a1, .po_dj1
				invoke verify_expr.sb_puts
				a2 = DisjSpec.SIZE
				t1 = mem64[stack + frame.nd]
				a2 *= t1
				t0 = mem64[pctx + ProveCtx.dj_arr]
				a2 += t0
				a0 = sb
				a1 = mem64[a2 + DisjSpec.b1]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = sb
				addr.near @a1, .po_dj2
				invoke verify_expr.sb_puts
				a2 = DisjSpec.SIZE
				t1 = mem64[stack + frame.nd]
				a2 *= t1
				t0 = mem64[pctx + ProveCtx.dj_arr]
				a2 += t0
				a0 = sb
				a1 = mem64[a2 + DisjSpec.l1]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = sb
				addr.near @a1, .po_dj3
				invoke verify_expr.sb_puts
				a2 = DisjSpec.SIZE
				t1 = mem64[stack + frame.nd]
				a2 *= t1
				t0 = mem64[pctx + ProveCtx.dj_arr]
				a2 += t0
				a0 = sb
				a1 = mem64[a2 + DisjSpec.b2]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = sb
				addr.near @a1, .po_dj4
				invoke verify_expr.sb_puts
				a2 = DisjSpec.SIZE
				t1 = mem64[stack + frame.nd]
				a2 *= t1
				t0 = mem64[pctx + ProveCtx.dj_arr]
				a2 += t0
				a0 = sb
				a1 = mem64[a2 + DisjSpec.l2]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bv64
				a0 = sb
				addr.near @a1, .po_dj5
				invoke verify_expr.sb_puts
				ti = mem64[stack + frame.nd]
				ti += 1
			goto .po_dj_lp
			.po_dj_dn:
			t0 = mem64[pctx + ProveCtx.image]
			if t0 ~= 0 then
				a0 = pctx
				a1 = is
				a2 = mem64[stack + frame.entry_st]
				invoke verify_equiv.reference
				if r0 == 0 then
					.po_unsupported:
					t0 = mem64[pctx + ProveCtx.detail]
					if t0 == 0 then
						addr.near @t0, .m_source
						mem64[pctx + ProveCtx.detail] = t0
					end
					r0 = PST_UNPROVEN
					goto .po_ret
				end
			end

			// Seed entry node (node 0) with initial IsaState & pc_id=0 (true)
			a0 = mem64[pctx + ProveCtx.nodes]
			a1 = is
			a2 = 0
			invoke _pc_push_edge

			// Outer pass loop: 1 pass for acyclic/inductive; (bmc_k + 1) passes for --bmc <k>
			t0 = 0
			mem64[stack + frame.pass_i] = t0
			.po_pass_lp:
			// Walk topological DAG order
			ti = 0
			.po_topo_lp:
			t0 = mem64[pctx + ProveCtx.topo_len]
			if ti >=u t0 then
				goto .po_pass_next
			end
			a0 = mem64[pctx + ProveCtx.topo]
			a0 = mem64[a0 + ti * 8]
			a1 = CfgNode.SIZE
			a1 *= a0
			a2 = mem64[pctx + ProveCtx.nodes]
			a1 += a2
			mem64[stack + frame.nd] = a1

			// Skip unreachable node (no incoming edges in this pass)
			t0 = mem64[a1 + CfgNode.in_len]
			if t0 == 0 then
				goto .po_topo_next
			end

			// Merge incoming edges into `is`
			a0 = pctx
			a2 = is
			invoke _pc_merge_node

			// Sound Inductive Floyd-Hoare Loop Header (initiation VC -> havoc mod_set -> assume inv -> snapshot decreases)
			t0 = mem64[stack + frame.loop_mode]
			if t0 == 1 then
				a1 = mem64[stack + frame.nd]
				t1 = mem64[a1 + CfgNode.is_hdr]
				if t1 ~= 0 then
					// 1. Initiation VCs: pc_entry ==> inv_i(entry_state, old_state)
					addr_stack @a0, frame.env
					mem64[a0 + verify_expr.EmitEnv.cur_regs] = is
					addr_stack @t0, frame.old_regs
					mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
					t0 = mem64[is + verify_isa.IsaState.mem_ver]
					mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
					t0 = 0
					mem64[a0 + verify_expr.EmitEnv.old_mem] = t0
					mem64[stack + frame.ri] = t0
					.po_init_lp:
					t0 = mem64[stack + frame.ri]
					a1 = mem64[stack + frame.nd]
					t1 = mem64[a1 + CfgNode.inv_len]
					if t0 >=u t1 then
						goto .po_havoc_lp_s
					end
					a0 = is
					addr.near @a1, .po_vc_pfx
					invoke verify_isa._def_bool_open
					mem64[stack + frame.vcid] = r0
					t0 = mem64[is + verify_isa.IsaState.path_cond]
					if t0 ~= 0 then
						a0 = sb
						addr.near @a1, .po_imp_pc
						invoke verify_expr.sb_puts
						a0 = sb
						a1 = mem64[is + verify_isa.IsaState.path_cond]
						invoke verify_expr.sb_put_u64
						a0 = sb
						a1 = ' '
						invoke verify_expr.sb_putc
					end
					a1 = mem64[stack + frame.nd]
					a1 = mem64[a1 + CfgNode.inv_arr]
					t0 = mem64[stack + frame.ri]
					a1 = mem64[a1 + t0 * 8]
					a0 = sb
					addr_stack @a2, frame.env
					invoke verify_expr.emit_smt_bool
					t0 = mem64[is + verify_isa.IsaState.path_cond]
					if t0 ~= 0 then
						a0 = sb
						a1 = ')'
						invoke verify_expr.sb_putc
					end
					a0 = is
					invoke verify_isa._def_close
					a1 = mem64[stack + frame.nd]
					a2 = mem64[a1 + CfgNode.inv_lines]
					t0 = mem64[stack + frame.ri]
					a2 = mem64[a2 + t0 * 8]
					a0 = pctx
					a1 = mem64[stack + frame.vcid]
					a3 = VCK_INV_INIT
					invoke _pc_annotation_vc
					t0 = mem64[stack + frame.ri]
					t0 += 1
					mem64[stack + frame.ri] = t0
					goto .po_init_lp

					// 2. Havoc loop-modified GP registers, flags, and (if mod_mem) memory
					.po_havoc_lp_s:
					t0 = 0
					mem64[stack + frame.ri] = t0
					.po_havoc_rlp:
					t0 = mem64[stack + frame.ri]
					t1 = mem64[pctx + ProveCtx.nregs]
					if t0 >=u t1 then
						goto .po_havoc_flg
					end
					a1 = mem64[stack + frame.nd]
					a0 = mem64[a1 + CfgNode.mod_regs]
					a2 = t0
					while a2 >u 0 do
						a0 >>= 1
						a2 -= 1
					end
					a0 &= 1
					if a0 ~= 0 then
						a0 = is
						invoke verify_isa._fresh_id
						mem64[stack + frame.vcid] = r0
						t0 = mem64[stack + frame.ri]
						mem64[is + t0 * 8] = r0
						a0 = sb
						addr.near @a1, .po_dreg1
						invoke verify_expr.sb_puts
						a0 = sb
						a1 = mem64[stack + frame.ri]
						a2 = mem64[stack + frame.vcid]
						invoke verify_expr.sb_put_reg_ssa
						a0 = sb
						addr.near @a1, .po_dreg2
						invoke verify_expr.sb_puts
					end
					t0 = mem64[stack + frame.ri]
					t0 += 1
					mem64[stack + frame.ri] = t0
					goto .po_havoc_rlp

					.po_havoc_flg:
					a0 = is
					invoke verify_isa._havoc_flags
					a1 = mem64[stack + frame.nd]
					t0 = mem64[a1 + CfgNode.mod_mem]
					if t0 ~= 0 then
						a0 = is
						invoke verify_isa._fresh_id
						mem64[stack + frame.vcid] = r0
						mem64[is + verify_isa.IsaState.mem_ver] = r0
						a0 = sb
						addr.near @a1, .po_dmem1
						invoke verify_expr.sb_puts
						a0 = sb
						a1 = mem64[stack + frame.vcid]
						invoke verify_expr.sb_put_mem_ssa
						a0 = sb
						addr.near @a1, .po_dmem2
						invoke verify_expr.sb_puts
					end

					// 3. Assume loop invariants at havoc state
					addr_stack @a0, frame.env
					mem64[a0 + verify_expr.EmitEnv.cur_regs] = is
					addr_stack @t0, frame.old_regs
					mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
					t0 = mem64[is + verify_isa.IsaState.mem_ver]
					mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
					t0 = 0
					mem64[a0 + verify_expr.EmitEnv.old_mem] = t0
					mem64[stack + frame.ri] = t0
					.po_asinv_lp:
					t0 = mem64[stack + frame.ri]
					a1 = mem64[stack + frame.nd]
					t1 = mem64[a1 + CfgNode.inv_len]
					if t0 >=u t1 then
						goto .po_dec_snap
					end
					a1 = mem64[stack + frame.nd]
					a1 = mem64[a1 + CfgNode.inv_arr]
					t0 = mem64[stack + frame.ri]
					a1 = mem64[a1 + t0 * 8]
					a0 = is
					addr_stack @a2, frame.env
					invoke _pc_assume
					t0 = mem64[stack + frame.ri]
					t0 += 1
					mem64[stack + frame.ri] = t0
					goto .po_asinv_lp

					// 4. Snapshot decreases measure if present
					.po_dec_snap:
					a1 = mem64[stack + frame.nd]
					t0 = mem64[a1 + CfgNode.dec_expr]
					if t0 ~= 0 then
						a0 = is
						invoke verify_isa._def_tmp_open
						a1 = mem64[stack + frame.nd]
						mem64[a1 + CfgNode.dec_start_id] = r0
						a0 = sb
						a1 = mem64[a1 + CfgNode.dec_expr]
						addr_stack @a2, frame.env
						invoke verify_expr.emit_smt_bv64
						a0 = is
						invoke verify_isa._def_close
					end
				end
			end

			a1 = mem64[stack + frame.nd]
			a0 = mem64[a1 + CfgNode.stmt_idx]
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			mem64[pctx + ProveCtx.current_stmt] = r0

			// Apply all `// prove: assert` / `// prove: assume` annotations bound to this CfgNode
			t0 = 0
			mem64[stack + frame.ai] = t0
			// Count assumptions but never use them to hide machine divergence.
			t0 = mem64[pctx + ProveCtx.image]
			if t0 ~= 0 then
				goto .po_an_done
			end
			.po_an_lp:
			a1 = mem64[stack + frame.nd]
			t0 = mem64[stack + frame.ai]
			t1 = mem64[a1 + CfgNode.annot_len]
			if t0 >=u t1 then
				goto .po_an_done
			end
			a2 = mem64[a1 + CfgNode.annots]
			a2 = mem64[a2 + t0 * 8]
			t0 = mem64[a2 + sapphire.PAN_KIND]
			if t0 == sapphire.PA_ASSERT then
				mem64[stack + frame.clause] = a2
				a0 = mem64[a2 + sapphire.PAN_TEXT]
				a1 = mem64[cd + sapphire.CT_MOD]
				addr_stack @a2, frame.err_p
				invoke verify_expr.parse_pred
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					a0 = mem64[stack + frame.st]
					t0 = mem64[a0 + sapphire.SN_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = PST_VIOLATED
					goto .po_ret
				end
				mem64[stack + frame.err_p] = r0
				a1 := r0
				a0 = pctx
				a2 = mem64[is + verify_isa.IsaState.path_cond]
				a3 = is
				invoke _pc_fast
				if r0 == 1 then
					goto .po_an_next
				elseif r0 == 0 then
					a2 = mem64[stack + frame.clause]
					t0 = mem64[a2 + sapphire.PAN_FILE]
					mem64[pctx + ProveCtx.fail_file] = t0
					t0 = mem64[a2 + sapphire.PAN_TEXT]
					t1 = mem64[a2 + sapphire.PAN_LINE]
					addr.near @a1, .m_vc_asrt
					goto .po_false
				end
				// Update env to current `is` state
				addr_stack @a0, frame.env
				mem64[a0 + verify_expr.EmitEnv.cur_regs] = is
				addr_stack @t0, frame.old_regs
				mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
				t0 = mem64[is + verify_isa.IsaState.mem_ver]
				mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
				t0 = 0
				mem64[a0 + verify_expr.EmitEnv.old_mem] = t0
				a0 = is
				addr.near @a1, .po_vc_pfx
				invoke verify_isa._def_bool_open
				mem64[stack + frame.vcid] = r0
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				if t0 ~= 0 then
					a0 = sb
					addr.near @a1, .po_imp_pc
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + verify_isa.IsaState.path_cond]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ' '
					invoke verify_expr.sb_putc
				end
				a0 = sb
				a1 = mem64[stack + frame.err_p]
				addr_stack @a2, frame.env
				invoke verify_expr.emit_smt_bool
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				if t0 ~= 0 then
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				end
				a0 = is
				invoke verify_isa._def_close
				a0 = pctx
				a1 = mem64[stack + frame.vcid]
				a2 = mem64[stack + frame.clause]
				a3 = VCK_ASSERT
				invoke _pc_annotation_vc
			elseif t0 == sapphire.PA_ASSUME then
				a0 = mem64[a2 + sapphire.PAN_TEXT]
				a1 = mem64[cd + sapphire.CT_MOD]
				addr_stack @a2, frame.err_p
				invoke verify_expr.parse_pred
				if r0 == 0 then
					t0 = mem64[stack + frame.err_p]
					mem64[pctx + ProveCtx.detail] = t0
					a0 = mem64[stack + frame.st]
					t0 = mem64[a0 + sapphire.SN_LINE]
					mem64[pctx + ProveCtx.fail_line] = t0
					r0 = PST_VIOLATED
					goto .po_ret
				end
				mem64[stack + frame.err_p] = r0
				addr_stack @a0, frame.env
				mem64[a0 + verify_expr.EmitEnv.cur_regs] = is
				addr_stack @t0, frame.old_regs
				mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
				t0 = mem64[is + verify_isa.IsaState.mem_ver]
				mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
				t0 = 0
				mem64[a0 + verify_expr.EmitEnv.old_mem] = t0
				a1 = mem64[stack + frame.err_p]
				a0 = is
				addr_stack @a2, frame.env
				invoke _pc_assume
			end
			.po_an_next:
			t0 = mem64[stack + frame.ai]
			t0 += 1
			mem64[stack + frame.ai] = t0
			goto .po_an_lp

			.po_an_done:
			// Execute instruction semantics
			a0 = is
			a1 = mem64[stack + frame.st]
			invoke verify_isa.step_insn
			if r0 == verify_isa.STEP_UNSUP then
				t0 = mem64[is + verify_isa.IsaState.err_msg]
				mem64[pctx + ProveCtx.detail] = t0
				a0 = mem64[stack + frame.st]
				t0 = mem64[a0 + sapphire.SN_LINE]
				mem64[pctx + ProveCtx.fail_line] = t0
				r0 = PST_UNPROVEN
				goto .po_ret
			end
			if r0 == verify_isa.STEP_CALL then
				t0 = 1
				mem64[pctx + ProveCtx.has_calls] = t0
				a0 = pctx
				a1 = is
				a2 = mem64[stack + frame.st]
				invoke _pc_handle_call
				if r0 == 0 then
					r0 = PST_UNPROVEN
					goto .po_ret
				end
				t0 = -1
				if r0 == t0 then
					r0 = PST_VIOLATED
					goto .po_ret
				end
				if r0 == 2 then
					// noreturn callee: no fallthrough edge
					goto .po_topo_next
				end
				// Fall through to succ0 below!
				a1 = mem64[stack + frame.nd]
				t1 = mem64[a1 + CfgNode.succ0]
				if t1 >=s 0 then
					a0 = CfgNode.SIZE
					a0 *= t1
					t0 = mem64[pctx + ProveCtx.nodes]
					a0 += t0
					a1 = is
					a2 = mem64[is + verify_isa.IsaState.path_cond]
					invoke _pc_push_edge
				end
				goto .po_topo_next
			end
			if r0 == verify_isa.STEP_RET then
				a0 = pctx
				a1 = is
				a2 = mem64[is + verify_isa.IsaState.path_cond]
				invoke _pc_push_exit
				goto .po_topo_next
			end
			if r0 == verify_isa.STEP_JCC then
				// Propagate taken (br_cond) -> succ1, fallthrough (!br_cond) -> succ0 (handling backedges!)
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				mem64[stack + frame.pcid] = t0
				a1 = mem64[stack + frame.nd]
				t1 = mem64[a1 + CfgNode.succ1]
				if t1 >=s 0 then
					a0 = is
					a1 = mem64[stack + frame.pcid]
					a2 = mem64[is + verify_isa.IsaState.br_cond_id]
					a3 = 0
					invoke _pc_emit_and_pc
					mem64[stack + frame.vcid] = r0
					a1 = mem64[stack + frame.nd]
					t1 = mem64[a1 + CfgNode.succ1]
					a0 = CfgNode.SIZE
					a0 *= t1
					t0 = mem64[pctx + ProveCtx.nodes]
					a0 += t0
					t0 = mem64[a1 + CfgNode.is_back1]
					if t0 ~= 0 then
						t1 = mem64[stack + frame.loop_mode]
						if t1 == 1 then
							a2 = a0
							a0 = pctx
							a1 = is
							a3 = mem64[stack + frame.vcid]
							addr_stack @a4, frame.old_regs
							invoke _pc_emit_backedge_vcs
						elseif t1 == 2 then
							t0 = mem64[stack + frame.pass_i]
							t1 = mem64[stack + frame.max_pass]
							if t0 <u t1 then
								a1 = is
								a2 = mem64[stack + frame.vcid]
								invoke _pc_push_next_edge
							end
						end
					else
						a1 = is
						a2 = mem64[stack + frame.vcid]
						invoke _pc_push_edge
					end
				end
				a1 = mem64[stack + frame.nd]
				t1 = mem64[a1 + CfgNode.succ0]
				if t1 >=s 0 then
					a0 = is
					a1 = mem64[stack + frame.pcid]
					a2 = mem64[is + verify_isa.IsaState.br_cond_id]
					a3 = 1
					invoke _pc_emit_and_pc
					mem64[stack + frame.vcid] = r0
					a1 = mem64[stack + frame.nd]
					t1 = mem64[a1 + CfgNode.succ0]
					a0 = CfgNode.SIZE
					a0 *= t1
					t0 = mem64[pctx + ProveCtx.nodes]
					a0 += t0
					t0 = mem64[a1 + CfgNode.is_back0]
					if t0 ~= 0 then
						t1 = mem64[stack + frame.loop_mode]
						if t1 == 1 then
							a2 = a0
							a0 = pctx
							a1 = is
							a3 = mem64[stack + frame.vcid]
							addr_stack @a4, frame.old_regs
							invoke _pc_emit_backedge_vcs
						elseif t1 == 2 then
							t0 = mem64[stack + frame.pass_i]
							t1 = mem64[stack + frame.max_pass]
							if t0 <u t1 then
								a1 = is
								a2 = mem64[stack + frame.vcid]
								invoke _pc_push_next_edge
							end
						end
					else
						a1 = is
						a2 = mem64[stack + frame.vcid]
						invoke _pc_push_edge
					end
				end
				goto .po_topo_next
			end
			// STEP_NEXT or STEP_JMP -> propagate to succ0 (handling backedges!)
			a1 = mem64[stack + frame.nd]
			t1 = mem64[a1 + CfgNode.succ0]
			if t1 >=s 0 then
				a0 = CfgNode.SIZE
				a0 *= t1
				t0 = mem64[pctx + ProveCtx.nodes]
				a0 += t0
				t0 = mem64[a1 + CfgNode.is_back0]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.loop_mode]
					if t1 == 1 then
						a2 = a0
						a0 = pctx
						a1 = is
						a3 = mem64[is + verify_isa.IsaState.path_cond]
						addr_stack @a4, frame.old_regs
						invoke _pc_emit_backedge_vcs
					elseif t1 == 2 then
						t0 = mem64[stack + frame.pass_i]
						t1 = mem64[stack + frame.max_pass]
						if t0 <u t1 then
							a1 = is
							a2 = mem64[is + verify_isa.IsaState.path_cond]
							invoke _pc_push_next_edge
						end
					end
				else
					a1 = is
					a2 = mem64[is + verify_isa.IsaState.path_cond]
					invoke _pc_push_edge
				end
			end

			.po_topo_next:
			ti += 1
			goto .po_topo_lp

			.po_pass_next:
			t0 = mem64[stack + frame.pass_i]
			t1 = mem64[stack + frame.max_pass]
			if t0 <u t1 then
				t0 += 1
				mem64[stack + frame.pass_i] = t0
				// Swap next_edges -> in_edges across all CFG nodes for the next --bmc iteration
				ti = 0
				.po_swp_lp:
				t0 = mem64[pctx + ProveCtx.node_len]
				if ti >=u t0 then
					goto .po_pass_lp
				end
				a0 = CfgNode.SIZE
				a0 *= ti
				t1 = mem64[pctx + ProveCtx.nodes]
				a0 += t1
				t0 = mem64[a0 + CfgNode.next_edges]
				mem64[a0 + CfgNode.in_edges] = t0
				t0 = mem64[a0 + CfgNode.next_len]
				mem64[a0 + CfgNode.in_len] = t0
				t0 = mem64[a0 + CfgNode.next_cap]
				mem64[a0 + CfgNode.in_cap] = t0
				t0 = 0
				mem64[a0 + CfgNode.next_edges] = t0
				mem64[a0 + CfgNode.next_len] = t0
				mem64[a0 + CfgNode.next_cap] = t0
				ti += 1
				goto .po_swp_lp
			end

			.po_topo_done:
			// Emit safety VCs FIRST (ArithVCs & MemAcc bounds) so Pass 2 reports root-cause traps before downstream ensures!
			ti = 0
			.po_avc_lp:
			t0 = mem64[is + verify_isa.IsaState.arith_vc_len]
			if ti >=u t0 then
				goto .po_avc_dn
			end
				a2 = verify_isa.ArithVc.SIZE
				a2 *= ti
				t0 = mem64[is + verify_isa.IsaState.arith_vcs]
				a2 += t0
				mem64[stack + frame.nd] = a2
				a0 = is
				addr.near @a1, .po_vc_pfx
				invoke verify_isa._def_bool_open
				mem64[stack + frame.vcid] = r0
				a2 = mem64[stack + frame.nd]
				t0 = mem64[a2 + verify_isa.ArithVc.path_cond]
				if t0 ~= 0 then
					a0 = sb
					addr.near @a1, .po_imp_pc
					invoke verify_expr.sb_puts
					a2 = mem64[stack + frame.nd]
					a0 = sb
					a1 = mem64[a2 + verify_isa.ArithVc.path_cond]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ' '
					invoke verify_expr.sb_putc
				end
				a0 = sb
				addr.near @a1, .po_avc_p
				invoke verify_expr.sb_puts
				a2 = mem64[stack + frame.nd]
				a0 = sb
				a1 = mem64[a2 + verify_isa.ArithVc.vc_id]
				invoke verify_expr.sb_put_u64
				a2 = mem64[stack + frame.nd]
				t0 = mem64[a2 + verify_isa.ArithVc.path_cond]
				if t0 ~= 0 then
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				end
				a0 = is
				invoke verify_isa._def_close
				a2 = mem64[stack + frame.nd]
				t1 = mem64[a2 + verify_isa.ArithVc.kind]
				if t1 == 2 then
					a3 = VCK_ARITH_OVF
				else
					a3 = VCK_ARITH_DIV
				end
				a0 = pctx
				a1 = mem64[stack + frame.vcid]
				a2 = mem64[a2 + verify_isa.ArithVc.line]
				a4 = mem64[cd + sapphire.CT_FILE]
				invoke _pc_push_vc
				t0 = mem64[stack + frame.nd]
				t0 = mem64[t0 + verify_isa.ArithVc.stmt]
				mem64[r0 + VcRec.stmt] = t0
				ti += 1
			goto .po_avc_lp
			.po_avc_dn:

			// Emit MemAcc bounds VCs (using entry_env for reads/writes expressions!)
			t0 = mem64[is + verify_isa.IsaState.check_mem]
			if t0 ~= 0 then
				addr_stack @a2, frame.env
				addr_stack @t0, frame.old_regs
				mem64[a2 + verify_expr.EmitEnv.cur_regs] = t0
				mem64[a2 + verify_expr.EmitEnv.old_regs] = t0
				t0 = 0
				mem64[a2 + verify_expr.EmitEnv.cur_mem] = t0
				mem64[a2 + verify_expr.EmitEnv.old_mem] = t0
				a0 = pctx
				a1 = is
				invoke _pc_emit_mem_vcs
			end

			t0 = mem64[pctx + ProveCtx.reference]
			if t0 ~= 0 then
				t0 = mem64[pctx + ProveCtx.exit_len]
				if t0 == 0 then
					goto .po_unsupported
				end
				a0 = pctx
				a1 = is
				addr_stack @a2, frame.env
				invoke verify_equiv.compare_exits
				goto .po_ex_done
			end
			// Emit `ensures` VCs for every return exit!
			t0 = 0
			mem64[stack + frame.ei] = t0
			.po_ex_lp:
			t0 = mem64[stack + frame.ei]
			t1 = mem64[pctx + ProveCtx.exit_len]
			if t0 >=u t1 then
				goto .po_ex_done
			end
			a2 = InEdge.SIZE
			a2 *= t0
			a3 = mem64[pctx + ProveCtx.exits]
			a2 += a3
			mem64[stack + frame.nd] = a2
			t0 = mem64[a2 + InEdge.stmt]
			mem64[pctx + ProveCtx.current_stmt] = t0
			// Configure env with exit regs/mem and entry old_regs/0
			addr_stack @a0, frame.env
			a1 = a2
			a1 += 8
			mem64[a0 + verify_expr.EmitEnv.cur_regs] = a1
			addr_stack @t0, frame.old_regs
			mem64[a0 + verify_expr.EmitEnv.old_regs] = t0
			t0 = mem64[a2 + InEdge.mem_ver]
			mem64[a0 + verify_expr.EmitEnv.cur_mem] = t0
			t0 = 0
			mem64[a0 + verify_expr.EmitEnv.old_mem] = t0

			ti = 0
			.po_ens_lp:
			t0 = mem64[pctx + ProveCtx.ens_len]
			if ti >=u t0 then
				goto .po_ex_next
			end
			a0 = pctx
			a1 = mem64[pctx + ProveCtx.ens_arr]
			a1 = mem64[a1 + ti * 8]
			a2 = mem64[stack + frame.nd]
			a2 = mem64[a2 + InEdge.pc_id]
			a3 = mem64[stack + frame.env + verify_expr.EmitEnv.cur_regs]
			invoke _pc_fast
			if r0 == 1 then
				goto .po_ens_next
			elseif r0 == 0 then
				a2 = mem64[pctx + ProveCtx.ens_lines]
				a2 = mem64[a2 + ti * 8]
				t0 = mem64[a2 + sapphire.PCL_FILE]
				mem64[pctx + ProveCtx.fail_file] = t0
				t0 = mem64[a2 + sapphire.PCL_TEXT]
				t1 = mem64[a2 + sapphire.PCL_LINE]
				addr.near @a1, .m_vc_ens
				.po_false:
				mem64[pctx + ProveCtx.obligation] = t0
				mem64[pctx + ProveCtx.fail_line] = t1
				mem64[pctx + ProveCtx.detail] = a1
				addr.near @t0, zero_witness
				mem64[pctx + ProveCtx.cex] = t0
				r0 = PST_VIOLATED
				goto .po_ret
			end
			a0 = is
			addr.near @a1, .po_vc_pfx
			invoke verify_isa._def_bool_open
			mem64[stack + frame.vcid] = r0
			a2 = mem64[stack + frame.nd]
			t0 = mem64[a2 + InEdge.pc_id]
			if t0 ~= 0 then
				a0 = sb
				addr.near @a1, .po_imp_pc
				invoke verify_expr.sb_puts
				a2 = mem64[stack + frame.nd]
				a0 = sb
				a1 = mem64[a2 + InEdge.pc_id]
				invoke verify_expr.sb_put_u64
				a0 = sb
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			a1 = mem64[pctx + ProveCtx.ens_arr]
			a1 = mem64[a1 + ti * 8]
			a0 = sb
			addr_stack @a2, frame.env
			invoke verify_expr.emit_smt_bool
			a2 = mem64[stack + frame.nd]
			t0 = mem64[a2 + InEdge.pc_id]
			if t0 ~= 0 then
				a0 = sb
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke verify_isa._def_close
			a2 = mem64[pctx + ProveCtx.ens_lines]
			a2 = mem64[a2 + ti * 8]
			a0 = pctx
			a1 = mem64[stack + frame.vcid]
			mem64[stack + frame.clause] = a2
			a4 = mem64[a2 + sapphire.PCL_FILE]
			a2 = mem64[a2 + sapphire.PCL_LINE]
			a3 = VCK_ENSURES
			invoke _pc_push_vc
			t1 = mem64[stack + frame.clause]
			t1 = mem64[t1 + sapphire.PCL_TEXT]
			mem64[r0 + VcRec.clause] = t1
			t1 = mem64[pctx + ProveCtx.ens_arr]
			t1 = mem64[t1 + ti * 8]
			mem64[r0 + VcRec.predicate] = t1
			.po_ens_next:
			ti += 1
			goto .po_ens_lp

			.po_ex_next:
			t0 = mem64[stack + frame.ei]
			t0 += 1
			mem64[stack + frame.ei] = t0
			goto .po_ex_lp

			.po_ex_done:

			// If zero VCs were generated, routine trivially satisfies its empty formal obligations!
			t0 = mem64[pctx + ProveCtx.vc_len]
			if t0 == 0 then
				goto .po_success
			end

			// Save base SMT-LIB2 length (before appending check-sat)
			t0 = mem64[sb + verify_expr.StrBuf.len]
			mem64[stack + frame.base_len] = t0

			// Append combined VC assertion: (assert (not (and vc_0 vc_1 ...))) (check-sat)
			a0 = sb
			addr.near @a1, .po_chk_o
			invoke verify_expr.sb_puts
			ti = 0
			.po_chk_lp:
			t0 = mem64[pctx + ProveCtx.vc_len]
			if ti >=u t0 then
				goto .po_chk_dn
			end
				a2 = VcRec.SIZE
				a2 *= ti
				t0 = mem64[pctx + ProveCtx.vcs]
				a2 += t0
				t1 = mem64[a2 + VcRec.bool_id]
				mem64[stack + frame.vcid] = t1
				a0 = sb
				addr.near @a1, .po_sp_vc
				invoke verify_expr.sb_puts
				a0 = sb
				a1 = mem64[stack + frame.vcid]
				invoke verify_expr.sb_put_u64
				ti += 1
			goto .po_chk_lp
			.po_chk_dn:
			a0 = sb
			addr.near @a1, .po_chk_c
			invoke verify_expr.sb_puts

			// Optional --emit-smt output
			t0 = mem64[pctx + ProveCtx.cfg]
			a1 = mem64[t0 + cli.CFG_EMIT_SMT]
			if a1 ~= 0 then
				t1:32 = mem8[a1]
				if t1:32 == '-' then
					t1:32 = mem8[a1 + 1]
					if t1:32 == 0 then
						a0 = 1
						a1 = mem64[sb + verify_expr.StrBuf.data]
						a2 = mem64[sb + verify_expr.StrBuf.len]
						invoke sys.write_fd
					end
				end
			end

			t0 = mem64[pctx + ProveCtx.backend]
			mem64[pctx + ProveCtx.solver_id] = t0
			mem64[state + sapphire.ST_SOLVER_ID] = t0
			// Check solver availability
			a0 = mem64[pctx + ProveCtx.solver_path]
			if a0 == 0 then
				addr.near @t0, .m_po_noslv
				mem64[pctx + ProveCtx.detail] = t0
				r0 = PST_UNPROVEN
				goto .po_ret
			end

			t0 = mem64[state + sapphire.ST_CACHE_FLAGS]
			t0 &= sapphire.CACHEF_DISABLED
			t1 = mem64[state + sapphire.ST_CROSS_CHECK]
			t0 |= t1
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_EXE then
					a0 = pctx
					a1 = mem64[sb + verify_expr.StrBuf.data]
					a2 = mem64[sb + verify_expr.StrBuf.len]
					addr_stack @a3, frame.key
					invoke _pc_cache_key
					if r0 == 0 then
						goto .po_fresh
					end
					addr_stack @a0, frame.key
					addr_stack @a1, frame.evidence
					addr_stack @a2, frame.witness
					invoke cache.proof_lookup
					if r0 ~= 0 then
						// A cached witness has no VC index or statement provenance.
						t0 = mem64[stack + frame.evidence]
						if t0 ~= PST_PROVEN then
							if t0 ~= PST_BOUNDED_OK then
								goto .po_reprove
							end
						end
						a0 = mem64[cd + sapphire.CT_NAME]
						a1 = mem64[cd + sapphire.CT_MOD]
						a2 = sapphire.CFN_ACT_PROOF_HIT
						addr.near @a3, _pc_hit
						invoke frag_cache.record_fn_event
						t0 = mem64[state + sapphire.ST_CACHE_PROOF_HITS]
						t0 += 1
						mem64[state + sapphire.ST_CACHE_PROOF_HITS] = t0
						r0 = mem64[stack + frame.evidence]
						goto .po_ret
					end
					.po_reprove:
					t0 = 1
					mem64[stack + frame.cached] = t0
				end
			end
			.po_fresh:
			t0 = mem64[state + sapphire.ST_CACHE_REPROVED]
			t0 += 1
			mem64[state + sapphire.ST_CACHE_REPROVED] = t0
			a0 = mem64[cd + sapphire.CT_NAME]
			a1 = mem64[cd + sapphire.CT_MOD]
			a2 = sapphire.CFN_ACT_REPROVED
			addr.near @a3, _pc_fresh
			invoke frag_cache.record_fn_event
			a0 = pctx
			addr_stack @a1, frame.old_regs
			addr_stack @a2, frame.fail_idx
			invoke _pc_direct_contract
			if r0 == SOLVE_SAT then
				goto .po_loc_done
			elseif r0 >=s 0 then
				goto .po_checked
			end
			// Pass 1: combined solver check.
			a0 := pctx
			a0 += ProveCtx.solver_proc
			a1 = mem64[pctx + ProveCtx.solver_path]
			a2 = mem64[sb + verify_expr.StrBuf.data]
			a3 = mem64[sb + verify_expr.StrBuf.len]
			a4 = mem64[pctx + ProveCtx.timeout_ms]
			a5 = 0
			invoke _pc_run_solver
			.po_checked:
			if r0 == SOLVE_UNSAT then
				.po_success:
				t0 = mem64[stack + frame.loop_mode]
				if t0 == 2 then
					r0 = PST_BOUNDED_OK
				else
					r0 = PST_PROVEN
				end
				goto .po_ret
			end
			if r0 ~= SOLVE_SAT then
				.po_solver_error:
				if r0 == SOLVE_DISAGREE then
					addr.near @t0, solver_disagreement
					mem64[pctx + ProveCtx.detail] = t0
					r0 = PST_VIOLATED
					goto .po_ret
				end
				addr.near @t0, .m_po_unk
				if r0 == SOLVE_TIMEOUT then
					addr.near @t0, .m_po_timeout
				end
				mem64[pctx + ProveCtx.detail] = t0
				r0 = PST_UNPROVEN
				goto .po_ret
			end

			// Pass 2: Localize exact failing VC and extract concrete counterexample!
			t0 = 0
			mem64[stack + frame.fail_idx] = t0
			ti = 0
			.po_loc_lp:
			t0 = mem64[pctx + ProveCtx.vc_len]
			if ti >=u t0 then
				r0 = SOLVE_UNKNOWN
				goto .po_solver_error
			end
			a2 = VcRec.SIZE
			a2 *= ti
			t0 = mem64[pctx + ProveCtx.vcs]
			a2 += t0
			t1 = mem64[a2 + VcRec.bool_id]
			mem64[stack + frame.vcid] = t1
			t1 = mem64[stack + frame.base_len]
			mem64[sb + verify_expr.StrBuf.len] = t1
			a0 = sb
			addr.near @a1, .po_loc1
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.vcid]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .po_loc2
			invoke verify_expr.sb_puts
			a0 := pctx
			a0 += ProveCtx.solver_proc
			a1 = mem64[pctx + ProveCtx.solver_path]
			a2 = mem64[sb + verify_expr.StrBuf.data]
			a3 = mem64[sb + verify_expr.StrBuf.len]
			a4 = mem64[pctx + ProveCtx.timeout_ms]
			a5 = 0
			invoke _pc_run_solver
			if r0 == SOLVE_SAT then
				mem64[stack + frame.fail_idx] = ti
				goto .po_loc_done
			end
			if r0 ~= SOLVE_UNSAT then
				goto .po_solver_error
			end
			ti += 1
			goto .po_loc_lp

			.po_loc_done:
			ti = mem64[stack + frame.fail_idx]
			a2 = VcRec.SIZE
			a2 *= ti
			t0 = mem64[pctx + ProveCtx.vcs]
			a2 += t0
			t0 = mem64[a2 + VcRec.stmt]
			mem64[pctx + ProveCtx.current_stmt] = t0
			t0 = mem64[a2 + VcRec.clause]
			mem64[pctx + ProveCtx.obligation] = t0
			t0 = mem64[a2 + VcRec.file]
			if t0 ~= 0 then
				mem64[pctx + ProveCtx.fail_file] = t0
			end
			t0 = mem64[a2 + VcRec.line]
			mem64[pctx + ProveCtx.fail_line] = t0
			t1 = mem64[a2 + VcRec.kind]
			match t1
				when VCK_ENSURES then
					addr.near @t0, .m_vc_ens
				when VCK_ASSERT then
					addr.near @t0, .m_vc_asrt
				when VCK_MEM_RD then
					addr.near @t0, .m_vc_mrd
				when VCK_MEM_WR then
					addr.near @t0, .m_vc_mwr
				when VCK_ARITH_DIV then
					addr.near @t0, .m_vc_div
				when VCK_ARITH_OVF then
					addr.near @t0, .m_vc_ovf
				when VCK_INV_INIT then
					addr.near @t0, .m_vc_inv_i
				when VCK_INV_STEP then
					addr.near @t0, .m_vc_inv_s
				when VCK_DECREASES then
					addr.near @t0, .m_vc_dec
				when VCK_TRANSLATION then
					addr.near @t0, .m_translation
				when VCK_CALL_REQ then
					addr.near @t0, .m_vc_creq
				else
					addr.near @t0, .m_vc_gen
			end
			mem64[pctx + ProveCtx.detail] = t0

			t0 = mem64[pctx + ProveCtx.cex]
			if t0 ~= 0 then
				r0 = PST_VIOLATED
				goto .po_ret
			end
			// Extract concrete counterexample model
			t0 = VcRec.SIZE
			t0 *= ti
			t1 = mem64[pctx + ProveCtx.vcs]
			t0 += t1
			a3 = mem64[t0 + VcRec.bool_id]
			a0 = pctx
			a1 = sb
			a2 = mem64[stack + frame.base_len]
			invoke _pc_extract_cex
			if r0 == 0 then
				r0 = r1
				goto .po_solver_error
			end
			mem64[pctx + ProveCtx.cex] = r0
			r0 = PST_VIOLATED

			.po_ret:
			t0 = mem64[stack + frame.cached]
			if t0 ~= 0 then
				if r0 ~= PST_UNPROVEN then
					if r0 ~= PST_VIOLATED then
						mem64[stack + frame.evidence] = r0
						addr_stack @a0, frame.key
						a1 = mem64[stack + frame.evidence]
						a2 = 0
						a3 = 0
						invoke cache.proof_store
						r0 = mem64[stack + frame.evidence]
					end
				end
			end
		end
		ret
	end
.po_hdr:      byte "(set-logic QF_ABV)\n", 0
.po_dreg1:    byte "(declare-const ", 0
.po_dreg2:    byte " (_ BitVec 64))\n", 0
.po_dmem1:    byte "(declare-const ", 0
.po_dmem2:    byte " (Array (_ BitVec 64) (_ BitVec 8)))\n", 0
.po_dflgs:    byte "(declare-const fz_0 Bool)\n(declare-const fn_0 Bool)\n(declare-const fc_0 Bool)\n(declare-const fv_0 Bool)\n(declare-const mem_0 (Array (_ BitVec 64) (_ BitVec 8)))\n", 0
.po_asrt_o:   byte "(assert ", 0
.po_asrt_c:   byte ")\n", 0
.po_dj1:      byte "(assert (let ((_b1 ", 0
.po_dj2:      byte ") (_l1 ", 0
.po_dj3:      byte ") (_b2 ", 0
.po_dj4:      byte ") (_l2 ", 0
.po_dj5:      byte ")) (let ((_e1 (bvadd _b1 _l1)) (_e2 (bvadd _b2 _l2))) (and (bvuge _e1 _b1) (bvuge _e2 _b2) (or (= _l1 #x0000000000000000) (= _l2 #x0000000000000000) (bvule _e1 _b2) (bvule _e2 _b1))))))\n", 0
.po_nw1:      byte "(assert (let ((_b ", 0
.po_nw2:      byte ") (_l ", 0
.po_nw3:      byte ")) (bvuge (bvadd _b _l) _b)))\n", 0
.po_vc_pfx:   byte "vc_", 0
.po_imp_pc:   byte "(=> pc_", 0
.po_avc_p:    byte "avc_", 0
.po_chk_o:    byte "(assert (not (and", 0
.po_sp_vc:    byte " vc_", 0
.po_chk_c:    byte ")))\n(check-sat)\n", 0
.po_loc1:     byte "(assert (not vc_", 0
.po_loc2:     byte "))\n(check-sat)\n", 0
.m_po_nosym:  byte "routine label not found", 0
.m_po_loop:   byte "unannotated loop requires // prove: invariant or --bmc <k>", 0
.m_po_call:   byte "interprocedural call proof requires callee contract support", 0
.m_source: byte "unsupported portable source or loop for translation validation", 0
.m_translation: byte "source and machine results differ", 0
.m_callback: byte "callback signature has no body", 0
.m_trusted: byte "explicit trusted assumption", 0
.m_po_noslv: byte "solver unavailable; pass --solver <path>", 0
.m_po_timeout: byte "solver timeout", 0
.m_po_unk: byte "solver error", 0
.m_vc_ens:    byte "ensures postcondition violated", 0
.m_vc_asrt:   byte "inline // prove: assert violated", 0
.m_vc_mrd:    byte "memory read out of declared reads/writes bounds", 0
.m_vc_mwr:    byte "memory write out of declared writes bounds", 0
.m_vc_div:    byte "division by zero possible", 0
.m_vc_ovf:    byte "division quotient overflow (#DE) possible", 0
.m_vc_inv_i:  byte "loop invariant fails on entry (initiation)", 0
.m_vc_inv_s:  byte "loop invariant not preserved on backedge (consecution)", 0
.m_vc_dec:    byte "loop termination measure (decreases) does not strictly decrease", 0
.m_vc_creq:   byte "callee requires precondition violated at callsite", 0
.m_vc_gen:    byte "verification condition violated", 0

// ============================================================================
// Target Driver & CLI Entrypoint (`sapphire prove`)
// ============================================================================

align 4
// _pc_only_matches(arg0=sym_name) -> ret0=1 if no --only filter or sym matches
_pc_only_matches:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let sym @ abi.s0, i @ abi.s1, n @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sym = a0
			n = mem64[state + sapphire.ST_ONLY_LEN]
			if n == 0 then
				r0 = 1
				goto .om_ret
			end
			i = 0
			while i <u n do
				t0 = mem64[state + sapphire.ST_ONLY_SYMS]
				a1 = mem64[t0 + i * 8]
				a0 = sym
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .om_ret
				end
				i += 1
			end
			r0 = 0
			.om_ret:
		end
		ret
	end

align 4
contract _pc_replay_inputs
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
// Keep the full 64-bit values as strings, even for JSON consumers using doubles.
_pc_replay_inputs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mask @ abi.s0, cursor @ abi.s1, reg @ abi.s2, first @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cursor = mem64[a0 + ProveCtx.cex]
			t0 = mem64[a0 + ProveCtx.cd]
			mask = mem64[t0 + sapphire.CT_IN_MASK]
			addr.near @a0, .inputs
			invoke sys.out_cstr
			first = 1
			reg = 0
			addr.near @t0, zero_witness
			if cursor == t0 then
				while mask ~= 0 do
					t0 = mask
					t0 &= 1
					if t0 ~= 0 then
						if first == 0 then
							addr.near @a0, .comma
							invoke sys.out_cstr
						end
						first = 0
						addr.near @a0, .reg
						invoke sys.out_cstr
						a0 = reg
						invoke sys.out_dec
						addr.near @a0, .zero
						invoke sys.out_cstr
					end
					reg += 1
					mask >>= 1
				end
			else
				// _pc_extract_cex emits comma-separated rN=0x<16 hex digits>.
				.next:
				reg = cursor
				.scan:
				t0:32 = mem8[cursor]
				if t0 == 0 then
					goto .done
				elseif t0 ~= '=' then
					cursor += 1
					goto .scan
				end
				if first == 0 then
					addr.near @a0, .comma
					invoke sys.out_cstr
				end
				first = 0
				a0 = reg
				a1 = cursor
				a1 -= reg
				invoke sys.strndup
				a0 := r0
				invoke sys.out_json_cstr
				addr.near @a0, .colon
				invoke sys.out_cstr
				cursor += 1
				a0 = cursor
				a1 = 18
				invoke sys.strndup
				a0 := r0
				invoke sys.out_json_cstr
				cursor += 18
				t0:32 = mem8[cursor]
				if t0 == ',' then
					cursor += 2
					goto .next
				end
			end
			.done:
			addr.near @a0, .close
			invoke sys.out_cstr
		end
		ret
	end
.inputs: byte ",\"inputs\":{", 0
.reg: byte "\"r", 0
.zero: byte "\":\"0x0000000000000000\"", 0
.comma: byte ",", 0
.colon: byte ":", 0
.close: byte "}", 0

align 4
// _pc_prove_target(arg0=CliCfg*, arg1=in_path) -> ret0=exit_code (0=ok, 1=fail)
_pc_prove_target:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, pctx @ abi.s1, ci @ abi.s2, cd @ abi.s3, pst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pctx_buf: u8[ProveCtx.SIZE], in_p: u64, actx: u64, has_form: u64, j: u64, abi_failed: u64, replay: u64, start: u64), align 16
			cfg = a0
			mem64[stack + frame.in_p] = a1

			// Assemble input file with full bodies (disable lexer --only skipping so mutual-recursion detection sees all callees!)
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			mem64[stack + frame.j] = t0
			t1 = 0
			mem64[state + sapphire.ST_ONLY_LEN] = t1
			a0 = a1
			invoke core_emit.assemble_file
			t0 = mem64[stack + frame.j]
			mem64[state + sapphire.ST_ONLY_LEN] = t0
			if r0 == 0 then
				t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
				t0 &= PROVEF_MATRIX
				if t0 ~= 0 then
					t0 = mem64[cfg + cli.CFG_FLAGS]
					t0 &= cli.CFGF_JSON
					if t0 ~= 0 then
						a0 = 1
						addr.near @a1, .pt_j_failed
						invoke sys.write_cstr
					end
				end
				r0 = 1
				goto .pt_ret
			end

			addr_stack @pctx, frame.pctx_buf
			t0 = 0
			t1 = 0
			while t0 <u ProveCtx.SIZE do
				mem64[pctx + t0] = t1
				t0 += 8
			end
			// Diagnostics and both disassemblers reuse ST_OUT_BUF.
			a0 = mem64[state + sapphire.ST_OUT_BUF]
			a1 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[pctx + ProveCtx.image_len] = a1
			invoke sys.strndup
			mem64[pctx + ProveCtx.binary] = r0
			t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
			t0 &= sapphire.PROVEF_TRANS_VAL
			if t0 ~= 0 then
				mem64[pctx + ProveCtx.image] = r0
			end

			// Prerequisite: build CFG & run ABI/stack contract prover silently first
			a0 = advise.AC_SIZE
			invoke sys.alloc
			mem64[stack + frame.actx] = r0
			a0 = 1024
			a0 <<= 6
			invoke sys.alloc
			a1 = mem64[stack + frame.actx]
			mem64[a1 + advise.AC_FINDINGS] = r0
			movi @t0, 1024
			mem64[a1 + advise.AC_FIND_CAP] = t0

			a0 = a1
			invoke advise.build_cfg

			// Run ABI contract check quietly to verify ABI soundness prerequisite
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			mem64[stack + frame.j] = t0
			movi @t1, sapphire.ADVF_STRICT | sapphire.ADVF_FAILURES_ONLY | sapphire.ADVF_JSON
			mem64[state + sapphire.ST_ADV_FLAGS] = t1
			a0 = mem64[stack + frame.actx]
			invoke advise_contracts.check_contracts
			t0 = mem64[stack + frame.j]
			mem64[state + sapphire.ST_ADV_FLAGS] = t0

			// Initialize solver and ABI context.
			a0 := pctx
			a0 += ProveCtx.solver_proc
			invoke sys.solver_proc_init
			mem64[pctx + ProveCtx.cfg] = cfg
			t0 = mem64[stack + frame.actx]
			mem64[pctx + ProveCtx.actx] = t0
			t1 = mem64[t0 + advise.AC_SYM2STMT]
			mem64[pctx + ProveCtx.sym2stmt] = t1
			t0 = mem64[state + sapphire.ST_ARCH]
			mem64[pctx + ProveCtx.arch] = t0
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = 32
				mem64[pctx + ProveCtx.nregs] = t1
				t1 = 31
				mem64[pctx + ProveCtx.sp_reg] = t1
			else
				t1 = 16
				mem64[pctx + ProveCtx.nregs] = t1
				t1 = 4
				mem64[pctx + ProveCtx.sp_reg] = t1
			end
			t0 = mem64[state + sapphire.ST_ABI]
			mem64[pctx + ProveCtx.abi] = t0
			t0 = mem64[cfg + cli.CFG_TIMEOUT]
			mem64[pctx + ProveCtx.timeout_ms] = t0
			a0 = mem64[cfg + cli.CFG_SOLVER]
			invoke resolve_solver
			mem64[pctx + ProveCtx.solver_path] = r0
			t0 = mem64[state + sapphire.ST_SOLVER_ID]
			mem64[pctx + ProveCtx.backend] = t0

			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_JSON
			if t0 ~= 0 then
				t1 = 1
				mem64[pctx + ProveCtx.is_json] = t1
				mem64[pctx + ProveCtx.json_first] = t1
				a0 = 1
				addr.near @a1, .pt_j_open
				invoke sys.write_cstr
				a0 = mem64[state + sapphire.ST_ABI_NAME]
				if a0 == 0 then
					addr.near @a0, .pt_unk_abi
				end
				a1 = a0
				a0 = 1
				invoke sys.write_cstr
				a0 = 1
				t0 = mem64[pctx + ProveCtx.image]
				if t0 ~= 0 then
					addr.near @a1, .pt_j_translation
				else
					addr.near @a1, .pt_j_arr
				end
				invoke sys.write_cstr
			else
				t0 = mem64[pctx + ProveCtx.image]
				if t0 ~= 0 then
					a0 = 1
					addr.near @a1, .pt_translation
					invoke sys.write_cstr
				end
			end

			// The ABI gate blocks proof, but not reporting explicit boundaries.
			a0 = mem64[stack + frame.actx]
			t0 = mem64[a0 + advise.AC_CT_VIOL]
			t1 = mem64[a0 + advise.AC_CT_UNPROV]
			t0 |= t1
			if t0 ~= 0 then
				t1 = mem64[a0 + advise.AC_CT_VIOL]
				mem64[pctx + ProveCtx.n_violated] = t1
				t1 = mem64[a0 + advise.AC_CT_UNPROV]
				mem64[pctx + ProveCtx.n_unproven] = t1
			end
			mem64[stack + frame.abi_failed] = t0
			ci = 0
			goto .pt_ct_lp

			// Emit remaining prerequisite failures after explicit boundaries.
			.pt_abi:
			ci = -1
			t0 = 0
			mem64[stack + frame.j] = t0
			.pt_abi_next:
			a0 = mem64[stack + frame.actx]
			t0 = mem64[stack + frame.j]
			t1 = mem64[a0 + advise.AC_CT_LEN]
			if t0 <u t1 then
				a1 = advise.CTI_SIZE
				a1 *= t0
				t0 += 1
				mem64[stack + frame.j] = t0
				t1 = mem64[a0 + advise.AC_CT_ITEMS]
				a1 += t1
				pst = mem64[a1 + advise.CTI_STATUS]
				if pst <s 0 then
					goto .pt_abi_next
				end
				t0 = 0
				mem64[pctx + ProveCtx.assumes] = t0
				.pt_abi_item:
				t0 = 0
				mem64[pctx + ProveCtx.fail_offset] = t0
				mem64[pctx + ProveCtx.fail_insn] = t0
				mem64[pctx + ProveCtx.cex] = t0
				mem64[pctx + ProveCtx.obligation] = t0
				addr.near @t0, solver_static
				mem64[pctx + ProveCtx.solver_id] = t0
				cd = mem64[a1 + advise.CTI_SYM]
				t0 = mem64[a1 + advise.CTI_DETAIL]
				mem64[pctx + ProveCtx.detail] = t0
				t0 = mem64[a1 + advise.CTI_FILE]
				mem64[pctx + ProveCtx.fail_file] = t0
				t0 = mem64[a1 + advise.CTI_LINE]
				mem64[pctx + ProveCtx.fail_line] = t0
				goto .pt_print
			end
			goto .pt_summary
			.pt_ct_lp:
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if ci >=u t0 then
				goto .pt_abi
			end
			cd = sapphire.CT_SIZE
			cd *= ci
			t0 = mem64[state + sapphire.ST_CONTRACTS]
			cd += t0
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_TRUSTED
			if t0 == 0 then
				t0 = mem64[cd + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_CALLBACK
				if t0 ~= 0 then
					t1 = mem64[cfg + cli.CFG_PROVE_FLAGS]
					t1 &= sapphire.PROVEF_PROFILE_VERIFIED
					if t1 == 0 then
						goto .pt_skip
					end
				else
					t1 = mem64[stack + frame.abi_failed]
					if t1 ~= 0 then
						goto .pt_skip
					end
				end
			end
			a0 = mem64[cd + sapphire.CT_NAME]
			invoke _pc_only_matches
			if r0 == 0 then
				.pt_skip:
				ci += 1
				goto .pt_ct_lp
			end

			// Check if routine has formal clauses, or global --check-mem / --check-arith, or explicit --only, or inline // prove: annots
			t0 = 0
			mem64[stack + frame.has_form] = t0
			t1 = mem64[cfg + cli.CFG_PROVE_FLAGS]
			t1 &= sapphire.PROVEF_CHECK_MEM | sapphire.PROVEF_CHECK_ARITH | sapphire.PROVEF_CHECK_CT | sapphire.PROVEF_PROFILE_VERIFIED | sapphire.PROVEF_TRANS_VAL
			a0 = mem64[cd + sapphire.CT_FLAGS]
			a0 &= sapphire.CT_FLG_TRUSTED
			t1 |= a0
			if t1 ~= 0 then
				t0 = 1
				mem64[stack + frame.has_form] = t0
			end
			t1 = mem64[state + sapphire.ST_ONLY_LEN]
			if t1 ~= 0 then
				t0 = 1
				mem64[stack + frame.has_form] = t0
			end
			t1 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			if t1 ~= 0 then
				t0 = 1
				mem64[stack + frame.has_form] = t0
			end
			if t0 == 0 then
				a1 = 0
				t1 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
				while a1 <u t1 do
					a2 = sapphire.PCL_SIZE
					a2 *= a1
					a0 = mem64[state + sapphire.ST_PROVE_CLAUSES]
					a2 += a0
					a0 = mem64[a2 + sapphire.PCL_CT_IDX]
					if a0 == ci then
						t0 = 1
						mem64[stack + frame.has_form] = t0
						break
					end
					a1 += 1
				end
			end
			t0 = mem64[stack + frame.has_form]
			if t0 == 0 then
				ci += 1
				goto .pt_ct_lp
			end

			a0 = pctx
			a1 = ci
			invoke _pc_prove_one
			pst = r0
			// A prerequisite failure owns the verdict and is already counted.
			t0 = mem64[stack + frame.abi_failed]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.actx]
				a1 = mem64[a0 + advise.AC_CT_ITEMS]
				a2 = mem64[a0 + advise.AC_CT_LEN]
				while a2 ~= 0 do
					t0 = mem64[a1 + advise.CTI_SYM]
					t1 = mem64[cd + sapphire.CT_NAME]
					if t0 == t1 then
						t0 = mem64[a1 + advise.CTI_FILE]
						t1 = mem64[cd + sapphire.CT_FILE]
						if t0 == t1 then
							t0 = mem64[a1 + advise.CTI_LINE]
							t1 = mem64[cd + sapphire.CT_LINE]
							if t0 == t1 then
								pst = mem64[a1 + advise.CTI_STATUS]
								t0 = -1
								mem64[a1 + advise.CTI_STATUS] = t0
								goto .pt_abi_item
							end
						end
					end
					a1 += advise.CTI_SIZE
					a2 -= 1
				end
			end
			if pst == PST_EXCLUDED then
				goto .pt_report
			end

			if pst == PST_TRUSTED then
				t0 = mem64[pctx + ProveCtx.n_trusted]
				t0 += 1
				mem64[pctx + ProveCtx.n_trusted] = t0
			elseif pst == PST_PROVEN then
				t0 = mem64[pctx + ProveCtx.n_proven]
				t0 += 1
				mem64[pctx + ProveCtx.n_proven] = t0
			elseif pst == PST_VIOLATED then
				t0 = mem64[pctx + ProveCtx.n_violated]
				t0 += 1
				mem64[pctx + ProveCtx.n_violated] = t0
			elseif pst == PST_BOUNDED_OK then
				t0 = mem64[pctx + ProveCtx.n_bounded]
				t0 += 1
				mem64[pctx + ProveCtx.n_bounded] = t0
			else
				t0 = mem64[pctx + ProveCtx.n_unproven]
				t0 += 1
				mem64[pctx + ProveCtx.n_unproven] = t0
			end

			if pst == PST_VIOLATED then
				t0 = mem64[pctx + ProveCtx.obligation]
				if t0 == 0 then
					t0 = mem64[pctx + ProveCtx.detail]
					mem64[pctx + ProveCtx.obligation] = t0
				end
			end
			.pt_report:
			if pst == PST_VIOLATED then
				goto .pt_location
			elseif pst == PST_UNPROVEN then
				.pt_location:
				a1 = mem64[pctx + ProveCtx.current_stmt]
				if a1 ~= 0 then
					t0 = mem64[a1 + sapphire.SN_OFFSET]
					mem64[pctx + ProveCtx.fail_offset] = t0
					a0 = pctx
					invoke verify_equiv.disassemble_stmt
					if r0 ~= 0 then
						a0 = mem64[state + sapphire.ST_OUT_BUF]
						a1 = mem64[state + sapphire.ST_OUT_LEN]
						invoke sys.strndup
						mem64[pctx + ProveCtx.fail_insn] = r0
					end
				end
			end
			t0 = mem64[pctx + ProveCtx.fail_line]
			if t0 == 0 then
				t0 = mem64[cd + sapphire.CT_LINE]
				mem64[pctx + ProveCtx.fail_line] = t0
			end
			cd = mem64[cd + sapphire.CT_NAME]
			.pt_print:
			// Serialize the same evidence for replay, independent of display mode.
			t0 = mem64[pctx + ProveCtx.is_json]
			t1 = 0
			if pst == PST_VIOLATED then
				a0 = mem64[pctx + ProveCtx.cex]
				if a0 ~= 0 then
					t1 = mem64[state + sapphire.ST_EMIT_VAPOR]
					t0 |= t1
				end
			end
			mem64[stack + frame.replay] = t1
			if t0 ~= 0 then
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				t1 = mem64[pctx + ProveCtx.json_first]
				if t1 == 0 then
					addr.near @a0, .pt_comma
					invoke sys.out_cstr
				end
				t1 = 0
				mem64[pctx + ProveCtx.json_first] = t1
				t0 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.start] = t0
				addr.near @a0, .pt_j_sym
				invoke sys.out_cstr
				a0 = cd
				invoke sys.out_json_cstr
				addr.near @a0, .pt_j_st
				invoke sys.out_cstr
				if pst == PST_PROVEN then
					addr.near @a0, .pt_st_pr
				elseif pst == PST_VIOLATED then
					addr.near @a0, .pt_st_vi
				elseif pst == PST_BOUNDED_OK then
					addr.near @a0, .pt_st_bd
				elseif pst == PST_EXCLUDED then
					addr.near @a0, .pt_st_ex
				elseif pst == PST_TRUSTED then
					addr.near @a0, .pt_st_tr
				else
					addr.near @a0, .pt_st_un
				end
				invoke sys.out_cstr
				addr.near @a0, .pt_j_boundary
				invoke sys.out_cstr
				if pst == PST_PROVEN then
					t0 = mem64[pctx + ProveCtx.assumes]
					if t0 ~= 0 then
						addr.near @a0, .pt_assumed
					else
						addr.near @a0, .pt_complete
					end
				elseif pst == PST_BOUNDED_OK then
					addr.near @a0, .pt_bounded
				elseif pst == PST_TRUSTED then
					addr.near @a0, .pt_st_tr
				elseif pst == PST_VIOLATED then
					addr.near @a0, .pt_st_vi
				else
					addr.near @a0, .pt_st_un
				end
				invoke sys.out_cstr
				addr.near @a0, .pt_j_ass
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.assumes]
				invoke sys.out_dec
				addr.near @a0, .pt_j_bound
				invoke sys.out_cstr
				a0 = mem64[cfg + cli.CFG_BMC_K]
				invoke sys.out_dec
				addr.near @a0, json_solver
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.solver_id]
				invoke sys.out_json_cstr
				addr.near @a0, .pt_j_target
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_ABI_NAME]
				if a0 == 0 then
					addr.near @a0, .pt_unk_abi
				end
				invoke sys.out_json_cstr
				addr.near @a0, .pt_j_file
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.fail_file]
				invoke sys.out_json_cstr
				addr.near @a0, .pt_j_line
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.fail_line]
				invoke sys.out_dec
				t1 = mem64[pctx + ProveCtx.fail_insn]
				if t1 ~= 0 then
					addr.near @a0, .pt_j_offset
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.fail_offset]
					invoke sys.out_dec
					addr.near @a0, .pt_j_insn
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.fail_insn]
					invoke sys.out_json_cstr
				end
				t1 = mem64[pctx + ProveCtx.obligation]
				if t1 ~= 0 then
					addr.near @a0, .pt_j_req
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.obligation]
					invoke sys.out_json_cstr
				end
				t1 = mem64[pctx + ProveCtx.detail]
				if t1 ~= 0 then
					addr.near @a0, .pt_j_det
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.detail]
					invoke sys.out_json_cstr
				end
				t1 = mem64[pctx + ProveCtx.cex]
				if t1 ~= 0 then
					addr.near @a0, .pt_j_witness
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.cex]
					invoke sys.out_json_cstr
					a0 = pctx
					invoke _pc_replay_inputs
					addr.near @a0, .pt_j_cex
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.cex]
					invoke sys.out_json_cstr
				end
				addr.near @a0, .pt_rb
				invoke sys.out_cstr
				a0 = mem64[stack + frame.replay]
				if a0 ~= 0 then
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					a2 = mem64[state + sapphire.ST_OUT_LEN]
					t0 = mem64[stack + frame.start]
					a1 += t0
					a2 -= t0
					invoke sys.write_file
					if r0 ~= 0 then
						a0 = 2
						addr.near @a1, .pt_replay_error
						invoke sys.write_cstr
					end
					t0 = mem64[pctx + ProveCtx.is_json]
					if t0 == 0 then
						goto .pt_text
					end
				end
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_fd
			else
				.pt_text:
				a0 = 1
				if pst == PST_PROVEN then
					addr.near @a1, .pt_tag_pr
				elseif pst == PST_VIOLATED then
					addr.near @a1, .pt_tag_vi
				elseif pst == PST_BOUNDED_OK then
					addr.near @a1, .pt_tag_bd
				elseif pst == PST_TRUSTED then
					addr.near @a1, .pt_tag_tr
				elseif pst == PST_EXCLUDED then
					addr.near @a1, .pt_tag_ex
				else
					addr.near @a1, .pt_tag_un
				end
				invoke sys.write_cstr
				a0 = 1
				a1 = cd
				invoke sys.write_cstr
				a0 = 1
				addr.near @a1, .pt_lp
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[pctx + ProveCtx.fail_file]
				invoke sys.write_cstr
				a0 = 1
				addr.near @a1, .pt_col
				invoke sys.write_cstr
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				a0 = mem64[pctx + ProveCtx.fail_line]
				invoke sys.out_dec
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_fd
				a0 = 1
				addr.near @a1, .pt_rp
				invoke sys.write_cstr
				t0 = mem64[pctx + ProveCtx.assumes]
				if t0 ~= 0 then
					a0 = 1
					addr.near @a1, .pt_ass_1
					invoke sys.write_cstr
					t0 = 0
					mem64[state + sapphire.ST_OUT_LEN] = t0
					a0 = mem64[pctx + ProveCtx.assumes]
					invoke sys.out_dec
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					a2 = mem64[state + sapphire.ST_OUT_LEN]
					invoke sys.write_fd
					a0 = 1
					addr.near @a1, .pt_rp
					invoke sys.write_cstr
				end
				a0 = 1
				addr.near @a1, text_solver
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[pctx + ProveCtx.solver_id]
				invoke sys.write_cstr
				a0 = 1
				addr.near @a1, .pt_rp
				invoke sys.write_cstr
				t0 = mem64[pctx + ProveCtx.fail_insn]
				if t0 ~= 0 then
					t0 = 0
					mem64[state + sapphire.ST_OUT_LEN] = t0
					addr.near @a0, .pt_provenance
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.fail_offset]
					invoke sys.out_hex
					addr.near @a0, .pt_lp
					invoke sys.out_cstr
					a0 = mem64[pctx + ProveCtx.fail_insn]
					invoke sys.out_cstr
					addr.near @a0, .pt_rp
					invoke sys.out_cstr
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					a2 = mem64[state + sapphire.ST_OUT_LEN]
					invoke sys.write_fd
				end
				t0 = mem64[pctx + ProveCtx.detail]
				if t0 ~= 0 then
					a0 = 1
					addr.near @a1, .pt_dash
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[pctx + ProveCtx.detail]
					invoke sys.write_cstr
				end
				t0 = mem64[pctx + ProveCtx.obligation]
				if t0 ~= 0 then
					a0 = 1
					addr.near @a1, .pt_required
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[pctx + ProveCtx.obligation]
					invoke sys.write_cstr
				end
				t0 = mem64[pctx + ProveCtx.cex]
				if t0 ~= 0 then
					a0 = 1
					addr.near @a1, .pt_witness
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[pctx + ProveCtx.cex]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .pt_cex_p
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[pctx + ProveCtx.cex]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .pt_rb_sq
					invoke sys.write_cstr
				end
				a0 = 1
				addr.near @a1, .pt_nl
				invoke sys.write_cstr
			end

			if ci <s 0 then
				goto .pt_abi_next
			end
			ci += 1
			goto .pt_ct_lp

			.pt_summary:
			a0 := pctx
			a0 += ProveCtx.solver_proc
			a1 = 0
			invoke sys.solver_proc_close
			// One verdict for both JSON and the process exit status.
			pst = 1
			t0 = mem64[pctx + ProveCtx.n_violated]
			t1 = mem64[pctx + ProveCtx.n_unproven]
			t0 |= t1
			if t0 == 0 then
				t0 = mem64[pctx + ProveCtx.n_proven]
				t1 = mem64[pctx + ProveCtx.n_bounded]
				t0 |= t1
				t1 = mem64[pctx + ProveCtx.n_trusted]
				t0 |= t1
				if t0 == 0 then
					a0 = 2
					addr.near @a1, .pt_empty
					invoke sys.write_cstr
				else
					pst = 0
				end
			end
			t0 = mem64[pctx + ProveCtx.is_json]
			if t0 ~= 0 then
				a0 = 1
				addr.near @a1, .pt_j_sum1
				invoke sys.write_cstr
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				a0 = mem64[pctx + ProveCtx.n_proven]
				invoke sys.out_dec
				addr.near @a0, .pt_j_sum2
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_violated]
				invoke sys.out_dec
				addr.near @a0, .pt_j_sum3
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_unproven]
				invoke sys.out_dec
				addr.near @a0, .pt_j_sum4
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_bounded]
				invoke sys.out_dec
				addr.near @a0, .pt_j_tr
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_trusted]
				invoke sys.out_dec
				t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
				t0 &= PROVEF_MATRIX
				if t0 ~= 0 then
					addr.near @a0, .pt_rb
					invoke sys.out_cstr
				else
					addr.near @a0, .pt_j_sum5
					invoke sys.out_cstr
					if pst == 0 then
						addr.near @a0, .pt_true
					else
						addr.near @a0, .pt_false
					end
					invoke sys.out_cstr
				end
				addr.near @a0, .pt_j_end
				invoke sys.out_cstr
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_fd
			else
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				addr.near @a0, .pt_sum1
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_proven]
				invoke sys.out_dec
				addr.near @a0, .pt_sum2
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_violated]
				invoke sys.out_dec
				addr.near @a0, .pt_sum3
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_unproven]
				invoke sys.out_dec
				addr.near @a0, .pt_sum4
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_bounded]
				invoke sys.out_dec
				addr.near @a0, .pt_sum_bd
				invoke sys.out_cstr
				a0 = mem64[pctx + ProveCtx.n_trusted]
				invoke sys.out_dec
				addr.near @a0, .pt_sum5
				invoke sys.out_cstr
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_fd
			end

			r0 = pst
			.pt_ret:
		end
		ret
	end
.pt_empty: byte "error: no proofs matched selection\n", 0
.pt_tag_pr:  byte "[PROVEN  ] ", 0
.pt_tag_vi:  byte "[VIOLATED] ", 0
.pt_tag_un:  byte "[UNPROVEN] ", 0
.pt_tag_bd:  byte "[BOUNDED ] ", 0
.pt_lp:      byte " (", 0
.pt_col:     byte ":", 0
.pt_rp:      byte ")", 0
.pt_ass_1:   byte " (assumes=", 0
.pt_dash:    byte " -- ", 0
.pt_required: byte "\n  required: ", 0
.pt_witness: byte "\n  witness: ", 0
.pt_j_offset: byte ",\"fail_offset\":", 0
.pt_j_insn: byte ",\"fail_insn\":", 0
.pt_j_target: byte ",\"target\":", 0
.pt_j_bound: byte ",\"bound\":", 0
.pt_provenance: byte "\n  provenance: +", 0
.pt_replay_error: byte "error: cannot write VAPOR replay\n", 0
.pt_j_req: byte ",\"obligation\":", 0
.pt_j_file: byte ",\"file\":", 0
.pt_j_line: byte ",\"line\":", 0
.pt_j_witness: byte ",\"witness\":", 0
.pt_cex_p:   byte " [counterexample: ", 0
.pt_rb_sq:   byte "]", 0
.pt_nl:      byte "\n", 0
.pt_sum1:    byte "# prove summary: ", 0
.pt_sum2:    byte " proven, ", 0
.pt_sum3:    byte " violated, ", 0
.pt_sum4:    byte " unproven, ", 0
.pt_sum_bd: byte " bounded, ", 0
.pt_sum5: byte " trusted\n", 0
.pt_tag_ex: byte "[EXCLUDED] ", 0
.pt_st_ex: byte "excluded", 0
.pt_tag_tr: byte "[TRUSTED ] ", 0
.pt_st_tr: byte "trusted", 0
.pt_j_tr: byte ",\"trusted\":", 0
.pt_j_boundary: byte "\",\"boundary\":\"", 0
.pt_complete: byte "complete", 0
.pt_assumed: byte "assumed", 0
.pt_bounded: byte "bounded", 0
.pt_j_failed: byte "null", 0
.pt_j_open:  byte "{\"target\":\"", 0
.pt_unk_abi: byte "unknown", 0
.pt_translation: byte "# translation validation\n", 0
.pt_j_translation: byte "\",\"mode\":\"trans-val\",\"routines\":[", 0
.pt_j_arr:   byte "\",\"routines\":[", 0
.pt_comma:   byte ",", 0
.pt_j_sym:   byte "{\"symbol\":", 0
.pt_j_st:    byte ",\"status\":\"", 0
.pt_st_pr:   byte "proven", 0
.pt_st_vi:   byte "violated", 0
.pt_st_un:   byte "unproven", 0
.pt_st_bd:   byte "bounded_ok", 0
.pt_j_ass:   byte "\",\"assumes\":", 0
.pt_j_det:   byte ",\"detail\":", 0
.pt_j_cex:   byte ",\"counterexample\":", 0
.pt_q:       byte "\"", 0
.pt_rb:      byte "}", 0
.pt_j_sum1:  byte "],\"summary\":{\"proven\":", 0
.pt_j_sum2:  byte ",\"violated\":", 0
.pt_j_sum3:  byte ",\"unproven\":", 0
.pt_j_sum4:  byte ",\"bounded\":", 0
.pt_j_sum5:  byte "},\"ok\":", 0
.pt_true:    byte "true", 0
.pt_false:   byte "false", 0
.pt_j_end:   byte "}\n", 0

align 4
// run_prove_cmd(arg0=CliCfg*) -> ret0=exit_code
run_prove_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, in_p @ abi.s1, ntgts @ abi.s2, ti @ abi.s3, rc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(snap: u64), align 16
			cfg = a0
			in_p = mem64[cfg + cli.CFG_IN]
			if in_p == 0 then
				a0 = 2
				addr.near @a1, .rpc_noin
				invoke sys.write_cstr
				r0 = 2
				goto .rpc_ret
			end

			// The SMT execution model still uses 64-bit stack addresses. Validate
			// the complete target set before either single- or multi-ABI proofs.
			ntgts = mem64[cfg + cli.CFG_NTARGETS]
			ti = 0
			while ti <u ntgts do
				t0 = cfg
				t0 += cli.CFG_TARGETS
				a0 = mem64[t0 + ti * 8]
				invoke sapphire.lookup_abi_tag
				a0 := r0
				invoke sapphire.abi_profile
				t0 = mem64[r0 + sapphire.AP_WORD]
				if t0 ~= 8 then
					a0 = 2
					addr.near @a1, .rpc_width
					invoke sys.write_cstr
					r0 = 2
					goto .rpc_ret
				end
				ti += 1
			end

			t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
			t1 = t0
			t1 &= sapphire.PROVEF_PROFILE_VERIFIED
			if t1 ~= 0 then
				t0 &= sapphire.PROVEF_EQUIV
				t1 = mem64[cfg + cli.CFG_OPT_EQUIV]
				t0 |= t1
				if t0 ~= 0 then
					a0 = 2
					addr.near @a1, .rpc_conflict
					invoke sys.write_cstr
					r0 = 2
					goto .rpc_ret
				end
			end

			// Dispatch --equiv (cross-ABI equivalence) or --opt-equiv (optimizer translation validation)
			t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
			t0 &= sapphire.PROVEF_EQUIV
			if t0 ~= 0 then
				a0 = cfg
				invoke verify_equiv.run_equiv_cmd
				goto .rpc_ret
			end
			t0 = mem64[cfg + cli.CFG_OPT_EQUIV]
			if t0 ~= 0 then
				a0 = cfg
				invoke verify_equiv.run_opt_equiv_cmd
				goto .rpc_ret
			end

			invoke toml.discover_and_load
			if r0 == 0 then
				r0 = 1
				goto .rpc_ret
			end
			invoke toml.discover_std

			t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
			t1 = t0
			t1 &= sapphire.PROVEF_TRANS_VAL
			if t1 ~= 0 then
				if ntgts == 0 then
					t1 = mem64[state + sapphire.ST_ABI]
					if t1 == sapphire.ABI_NONE then
						addr.near @a0, verify_equiv.ve_host_target
						invoke cli.parse_target
						t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
					end
				end
				// check routes both --prove and --trans-val through CFGF_PROVE.
				t1 = mem64[cfg + cli.CFG_VERB]
				if t1 == cli.VERB_CHECK then
					t1 = cli.CFGF_PROVE
					rc = mem64[cfg + cli.CFG_FLAGS]
					t1 &= rc
				else
					t1 = t0
					t1 &= sapphire.PROVEF_PROFILE_VERIFIED
				end
				if t1 ~= 0 then
					t0 |= PROVEF_MATRIX
					// Isolate the first matrix, retaining stdin and the original target scope.
					rc = t0
					ti = mem64[cfg + cli.CFG_FLAGS]
					ti &= cli.CFGF_JSON
					if ti ~= 0 then
						a0 = 1
						addr.near @a1, .rpc_proof
						invoke sys.write_cstr
						t0 = rc
					end
					t0 ^= sapphire.PROVEF_TRANS_VAL
					mem64[cfg + cli.CFG_PROVE_FLAGS] = t0
					t0:32 = mem8[in_p]
					if t0:32 == '-' then
						t0:32 = mem8[in_p + 1]
						if t0:32 == 0 then
							a0 = in_p
							invoke sys.read_file
						end
					end
					a0 = state
					a1 = sapphire.ST_SIZE
					invoke sys.strndup
					mem64[stack + frame.snap] = r0
					t0 = 0
					mem64[state + sapphire.ST_SLAB_HEAD] = t0
					mem64[state + sapphire.ST_ARENA_CUR] = t0
					mem64[state + sapphire.ST_ARENA_END] = t0
					a0 = cfg
					invoke prove_targets
					mem64[cfg + cli.CFG_PROVE_FLAGS] = rc
					rc = r0
					if ti ~= 0 then
						a0 = 1
						addr.near @a1, .rpc_translation
						invoke sys.write_cstr
					end
					invoke storage.release_compilation
					a0 = mem64[stack + frame.snap]
					t0 = mem64[state + sapphire.ST_OUT_MMAP]
					mem64[a0 + sapphire.ST_OUT_MMAP] = t0
					mem64[a0 + sapphire.ST_OUT_BUF] = t0
					t0 = mem64[state + sapphire.ST_OUT_CAP]
					mem64[a0 + sapphire.ST_OUT_CAP] = t0
					t0 = 0
					while t0 <u sapphire.ST_SIZE do
						t1 = mem64[a0 + t0]
						mem64[state + t0] = t1
						t0 += 8
					end
				else
					ti = 0
					rc = 0
				end
				a0 = cfg
				invoke verify_equiv.run_trans_val_cmd
				rc |= r0
				t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
				t0 &= ~PROVEF_MATRIX
				mem64[cfg + cli.CFG_PROVE_FLAGS] = t0
				if ti ~= 0 then
					a0 = 1
					addr.near @a1, .rpc_fail
					if rc == 0 then
						addr.near @a1, .rpc_ok
					end
					invoke sys.write_cstr
				end
				r0 = rc
			else
				a0 = cfg
				invoke prove_targets
			end
			.rpc_ret:
		end
		ret
	end
.rpc_noin: byte "error: missing input file\n", 0
.rpc_proof: byte "{\"proof\":[", 0
.rpc_translation: byte "],\"translation\":[", 0
.rpc_ok: byte "],\"ok\":true}\n", 0
.rpc_fail: byte "],\"ok\":false}\n", 0
.rpc_conflict: byte "error: --profile verified cannot be combined with --equiv or --opt-equiv\n", 0
.rpc_width: byte "error: --prove requires a 64-bit ABI; use check --contracts for i386\n", 0

align 4
if_abi sysv_x64
	contract prove_targets
		inputs abi.arg0, state
		outputs abi.ret0
		clobbers abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract prove_targets
		inputs abi.arg0, state
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
end
prove_targets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, in_p @ abi.s1, ntgts @ abi.s2, ti @ abi.s3, rc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(snap: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64), align 16
			cfg = a0
			in_p = mem64[cfg + cli.CFG_IN]
			ntgts = mem64[cfg + cli.CFG_NTARGETS]
			if ntgts <=s 1 then
				a0 = cfg
				a1 = in_p
				invoke _pc_prove_target
				goto .rpc_ret
			end

			// Multi-target prove matrix (snapshot State cleanly per target)
			invoke sys.getcwd
			t0:32 = mem8[in_p]
			if t0:32 == '-' then
				t0:32 = mem8[in_p + 1]
				if t0:32 == 0 then
					a0 = in_p
					invoke sys.read_file
				end
			end
			a0 = sapphire.ST_SIZE
			invoke sys.alloc
			mem64[stack + frame.snap] = r0
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[state + t0]
				mem64[r0 + t0] = t1
				t0 += 8
			end

			rc = 0
			ti = 0
			.rpc_lp:
			if ti >=s ntgts then
				r0 = rc
				goto .rpc_ret
			end
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			t1 = mem64[state + sapphire.ST_OUT_MMAP]
			if t0 == t1 then
				mem64[stack + frame.sv_obuf] = t0
				t0 = mem64[state + sapphire.ST_OUT_CAP]
				mem64[stack + frame.sv_ocap] = t0
			else
				mem64[stack + frame.sv_obuf] = t1
				t0 = 0
				mem64[stack + frame.sv_ocap] = t0
			end
			mem64[stack + frame.sv_ommap] = t1
			a1 = mem64[stack + frame.snap]
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[a1 + t0]
				mem64[state + t0] = t1
				t0 += 8
			end
			t0 = mem64[stack + frame.sv_obuf]
			mem64[state + sapphire.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.sv_ocap]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_OUT_CAP] = t0
			end
			t0 = mem64[stack + frame.sv_ommap]
			mem64[state + sapphire.ST_OUT_MMAP] = t0
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[state + sapphire.ST_SLAB_HEAD] = t0
			mem64[state + sapphire.ST_ARENA_CUR] = t0
			mem64[state + sapphire.ST_ARENA_END] = t0

			t0 = ti
			t0 <<= 3
			t0 += cli.CFG_TARGETS
			a0 = mem64[cfg + t0]
			invoke cli.parse_target

			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_JSON
			if t0 == 0 then
				a0 = 1
				addr.near @a1, .rpc_thdr
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[state + sapphire.ST_ABI_NAME]
				invoke sys.write_cstr
				a0 = 1
				addr.near @a1, .rpc_nl
				invoke sys.write_cstr
			elseif ti ~= 0 then
				t0 = mem64[cfg + cli.CFG_PROVE_FLAGS]
				t0 &= PROVEF_MATRIX
				if t0 ~= 0 then
					a0 = 1
					addr.near @a1, .rpc_comma
					invoke sys.write_cstr
				end
			end

			a0 = cfg
			a1 = in_p
			invoke _pc_prove_target
			if r0 ~= 0 then
				rc = 1
			end
			invoke storage.release_compilation
			ti += 1
			goto .rpc_lp

			.rpc_ret:
		end
		ret
	end
.rpc_comma: byte ",", 0
.rpc_thdr: byte "# target: ", 0
.rpc_nl:   byte "\n", 0
align 4
