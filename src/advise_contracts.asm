// Sapphire Advisor — Machine-Checkable Routine Contract Verifier (portable assembly)

// ============================================================================
// Internal Parameter Records & Shared Context Layouts
// ============================================================================

// QueryStateOut (1456 bytes, allocated by query.asm / scaffold.asm and stored in ST_QUERY_OUT)
QSO_FOUND      = 0
QSO_MOD        = 8
QSO_SYM        = 16
QSO_LINE       = 24
QSO_ACT_REGS   = 32
QSO_ACT_VECS   = 40
QSO_ACT_FLAGS  = 48
QSO_PEAK_STACK = 56
QSO_ACT_NET    = 64
QSO_SAW_RET    = 72
QSO_ANY_UNPROV = 80
QSO_UNPROV_RSN = 88
QSO_FRAME_ID   = 96
QSO_CSTATE     = 104     // 864 bytes (ContractState)
QSO_CLOBS      = 968     // 512 bytes (ClobOrigin[32])
QSO_SIZE       = 1480

// PrintContractLineArgs (120 bytes, module-private)
struct PrintContractLineArgs
	ctx:        u64
	status:     u64
	mod:        u64
	sym:        u64
	file:       u64
	line:       u64
	detail:     u64
	cause_file: u64
	cause_line: u64
	cause_sym:  u64
	act_clob:   u64
	peak_stack: u64
	stack_net:  u64
	has_stats:  u64
	repair:     u64
end
assert PrintContractLineArgs.SIZE == 120
PCLA_CTX        = PrintContractLineArgs.ctx
PCLA_STATUS     = PrintContractLineArgs.status
PCLA_MOD        = PrintContractLineArgs.mod
PCLA_SYM        = PrintContractLineArgs.sym
PCLA_FILE       = PrintContractLineArgs.file
PCLA_LINE       = PrintContractLineArgs.line
PCLA_DETAIL     = PrintContractLineArgs.detail
PCLA_CAUSE_FILE = PrintContractLineArgs.cause_file
PCLA_CAUSE_LINE = PrintContractLineArgs.cause_line
PCLA_CAUSE_SYM  = PrintContractLineArgs.cause_sym
PCLA_ACT_CLOB   = PrintContractLineArgs.act_clob
PCLA_PEAK_STACK = PrintContractLineArgs.peak_stack
PCLA_STACK_NET  = PrintContractLineArgs.stack_net
PCLA_HAS_STATS  = PrintContractLineArgs.has_stats
PCLA_REPAIR     = PrintContractLineArgs.repair
PCLA_SIZE       = PrintContractLineArgs.SIZE

// PushFindingArgs (72 bytes, module-private adapter for advise.push_finding)
struct PushFindingArgs
	ctx:  u64
	rule: u64
	file: u64
	line: u64
	msg:  u64
	act:  u64
	can:  u64
	evs:  u64
	cs:   u64
end
assert PushFindingArgs.SIZE == 72
PFA_CTX  = PushFindingArgs.ctx
PFA_RULE = PushFindingArgs.rule
PFA_FILE = PushFindingArgs.file
PFA_LINE = PushFindingArgs.line
PFA_MSG  = PushFindingArgs.msg
PFA_ACT  = PushFindingArgs.act
PFA_CAN  = PushFindingArgs.can
PFA_EVS  = PushFindingArgs.evs
PFA_CS   = PushFindingArgs.cs
PFA_SIZE = PushFindingArgs.SIZE

// ContractCheckCtx (stack-allocated in check_contracts)
assert advise.CS_SIZE == 864
struct ContractCheckCtx
	ctx:            u64         // AdviseCtx*
	contracts:      u64         // ST_CONTRACTS
	contract_len:   u64         // ST_CONTRACT_LEN
	stmt_len:       u64         // ST_STMT_LEN
	arch:           u64         // ST_ARCH
	sym2stmt:       u64         // AC_SYM2STMT
	ci:             u64         // contract index
	cd:             u64         // ContractDecl*
	sym_idx:        u64         // resolved sym_idx
	entry_idx:      u64         // entry_idx
	states:         u64         // ContractState* array
	wl:             u64         // worklist array
	wl_head:        u64
	wl_tail:        u64
	wl_cap:         u64
	act_regs:       u64         // actual_regs
	act_vecs:       u64         // actual_vecs
	act_flags:      u64         // actual_flags
	peak_stack:     u64         // peak_stack
	saw_ret:        u64         // saw_ret
	net_mismatch:   u64         // net_mismatch
	act_net:        u64         // actual_net
	any_unprov:     u64         // any_unproven
	unprov_rsn:     u64         // unproven_reason (cstr)
	ret_in_nr:      u64         // ret_in_noreturn
	steps:          u64         // steps
	falls_thru:     u64         // falls_through
	br_tgt:         u64         // branch_target_idx
	exp_net:        u64         // expected_net
	cur_idx:        u64         // cur_stmt_idx
	unprov_stmt:    u64         // unproven_stmt
	val_err:        u64         // 0=none, 1=read_unspec, 2=call_input, 3=output_missing, 4=cb_viol
	st:             u64         // current Stmt*
	ins:            u64         // current Insn*
	mnem:           u64         // current mnem cstr
	nops:           u64         // current nops
	ops:            u64         // current ops ptr
	prior_mregs:    u64         // prior modified GP mask
	prior_mvecs:    u64         // prior modified vec mask
	tail_callee:    u64         // callee ContractDecl* for tail call
	cur:            u8[864]     // cur ContractState (advise.CS_SIZE = 864 B)
	ct_ht:          u64         // open-addressed (mod_idx, name) hash table (u64* of 1 + ci)
	ct_ht_mask:     u64         // hash table mask (cap - 1)
	clob_states:    u64         // ClobOrigin* array (512 B per stmt: 32 * {st, callee})
	cur_clob:       u64         // current ClobOrigin* (512 B, heap-allocated once)
	read_viol_idx:  u64         // first violating read stmt_idx
	read_viol_st:   u64         // first violating read Stmt* (0 = none)
	read_viol_mask: u64         // violating GPR bitmask (0 = none)
	pool_map:       u64         // u64[stmt_len+1]: (slot << 32) | gen
	pool_len:       u64         // pool slots used by current contract
	pool_cap:       u64         // pool capacity (initial 4096, grows by 2x)
	in_wl:          u64         // u8[stmt_len+1]: 1 while stmt_idx is queued in wl
	viol_clob:      u64         // ClobOrigin* snapshot (512 B) for first read violation
	step_limit:     u64         // effective per-function step budget (default 32768)
	edges:          u64         // modeled CFG edges traversed in current contract
	own_peak:       u64         // own-frame peak stack depth (excludes callee stack_max)
	saw_sp_copy:    u64         // 1 if function copied rsp/sp into a GP register
	saw_probe:      u64         // 1 if function executed a 4096-byte page probe or chkstk
	wrote_x18_st:   u64         // first Stmt* writing platform reg x18 on darwin_a64/win64_a64
	redzone_st:     u64         // first Stmt* accessing below ABI red zone
	noshadow_st:    u64         // first Stmt* calling external/callback on win64_x64 with sdepth < 32
	unaligned_st:   u64         // first Stmt* calling with unaligned 16-byte stack depth
	profile: u64
	x86_gp: u64
	artifacts: u64
	artifact_bad: u64
end
assert ContractCheckCtx.SIZE == 1384
CCC_PROFILE = ContractCheckCtx.profile
CCC_X86_GP = ContractCheckCtx.x86_gp
CCC_ARTIFACTS = ContractCheckCtx.artifacts
CCC_ARTIFACT_BAD = ContractCheckCtx.artifact_bad
CCC_CTX            = ContractCheckCtx.ctx
CCC_CONTRACTS      = ContractCheckCtx.contracts
CCC_CONTRACT_LEN   = ContractCheckCtx.contract_len
CCC_STMT_LEN       = ContractCheckCtx.stmt_len
CCC_ARCH           = ContractCheckCtx.arch
CCC_SYM2STMT       = ContractCheckCtx.sym2stmt
CCC_CI             = ContractCheckCtx.ci
CCC_CD             = ContractCheckCtx.cd
CCC_SYM_IDX        = ContractCheckCtx.sym_idx
CCC_ENTRY_IDX      = ContractCheckCtx.entry_idx
CCC_STATES         = ContractCheckCtx.states
CCC_WL             = ContractCheckCtx.wl
CCC_WL_HEAD        = ContractCheckCtx.wl_head
CCC_WL_TAIL        = ContractCheckCtx.wl_tail
CCC_WL_CAP         = ContractCheckCtx.wl_cap
CCC_ACT_REGS       = ContractCheckCtx.act_regs
CCC_ACT_VECS       = ContractCheckCtx.act_vecs
CCC_ACT_FLAGS      = ContractCheckCtx.act_flags
CCC_PEAK_STACK     = ContractCheckCtx.peak_stack
CCC_SAW_RET        = ContractCheckCtx.saw_ret
CCC_NET_MISMATCH   = ContractCheckCtx.net_mismatch
CCC_ACT_NET        = ContractCheckCtx.act_net
CCC_ANY_UNPROV     = ContractCheckCtx.any_unprov
CCC_UNPROV_RSN     = ContractCheckCtx.unprov_rsn
CCC_RET_IN_NR      = ContractCheckCtx.ret_in_nr
CCC_STEPS          = ContractCheckCtx.steps
CCC_FALLS_THRU     = ContractCheckCtx.falls_thru
CCC_BR_TGT         = ContractCheckCtx.br_tgt
CCC_EXP_NET        = ContractCheckCtx.exp_net
CCC_CUR_IDX        = ContractCheckCtx.cur_idx
CCC_UNPROV_STMT    = ContractCheckCtx.unprov_stmt
CCC_VAL_ERR        = ContractCheckCtx.val_err
CCC_ST             = ContractCheckCtx.st
CCC_INS            = ContractCheckCtx.ins
CCC_MNEM           = ContractCheckCtx.mnem
CCC_NOPS           = ContractCheckCtx.nops
CCC_OPS            = ContractCheckCtx.ops
CCC_PRIOR_MREGS    = ContractCheckCtx.prior_mregs
CCC_PRIOR_MVECS    = ContractCheckCtx.prior_mvecs
CCC_TAIL_CALLEE    = ContractCheckCtx.tail_callee
CCC_CUR            = ContractCheckCtx.cur
CCC_CT_HT          = ContractCheckCtx.ct_ht
CCC_CT_HT_MASK     = ContractCheckCtx.ct_ht_mask
CCC_CLOB_STATES    = ContractCheckCtx.clob_states
CCC_CUR_CLOB       = ContractCheckCtx.cur_clob
CCC_READ_VIOL_IDX  = ContractCheckCtx.read_viol_idx
CCC_READ_VIOL_ST   = ContractCheckCtx.read_viol_st
CCC_READ_VIOL_MASK = ContractCheckCtx.read_viol_mask
CCC_POOL_MAP       = ContractCheckCtx.pool_map
CCC_POOL_LEN       = ContractCheckCtx.pool_len
CCC_POOL_CAP       = ContractCheckCtx.pool_cap
CCC_IN_WL          = ContractCheckCtx.in_wl
CCC_VIOL_CLOB      = ContractCheckCtx.viol_clob
CCC_STEP_LIMIT     = ContractCheckCtx.step_limit
CCC_EDGES          = ContractCheckCtx.edges
CCC_OWN_PEAK       = ContractCheckCtx.own_peak
CCC_SAW_SP_COPY    = ContractCheckCtx.saw_sp_copy
CCC_SAW_PROBE      = ContractCheckCtx.saw_probe
CCC_WROTE_X18_ST   = ContractCheckCtx.wrote_x18_st
CCC_REDZONE_ST     = ContractCheckCtx.redzone_st
CCC_NOSHADOW_ST    = ContractCheckCtx.noshadow_st
CCC_UNALIGNED_ST   = ContractCheckCtx.unaligned_st
CCC_SIZE           = ContractCheckCtx.SIZE

// Step helper return codes
CC_ACT_PROP = 0                 // propagate cur state
CC_ACT_RET  = 1                 // do_ret then propagate
CC_ACT_TAIL = 2                 // tail_call (CCC_TAIL_CALLEE) then maybe do_ret, propagate
CC_ACT_JT   = 3                 // try_jumptable then next wl item
CC_ACT_WL   = 4                 // next wl item without propagate
CC_ACT_NEXT = 5                 // not handled by this helper, continue to next

AO_SIZE_2 = 2 * a64_enc.AO_SIZE

// ============================================================================
// Portable Contracts (26 self-contained routines contracted unconditionally;
// 13 routines calling uncontracted advise.* are deferred in src/ and proven
// standalone against contracted stubs on both ABIs in test_wp20b_advise_contracts.sh)
// ============================================================================

contract find_contract_for_sym
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

contract cc_find_contract_for_sym
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract find_adv_annot_at
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract try_apply_stack_reset
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract parse_mod_sym_from_text
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract find_call_contract_at
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

contract maybe_record_cb_field
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract contract_satisfies_callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract lookup_cb_field
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

contract find_cb_field_for_expr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract resolve_cb_field_contract
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

contract cstate_clear_reg_sym
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstate_invalidate_slot
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstate_invalidate_range
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstate_invalidate_below_sp
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstate_save_slot
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract cstate_try_restore
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstate_copy
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract cstate_define
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cstate_clobber
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract check_unsp_a64_reads
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract apply_callee_state
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract cstate_merge
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract print_contract_line
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _cstr_contains
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _enrich_budget_detail
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract verify_cb_store
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract find_cb_field_at_off
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract check_unsp_x86_reads
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract cc_push_finding
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 96
	stack_net 0
end

contract verify_data_item_against_cb
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract check_callback_vtables
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 1664
	stack_net 0
end

contract check_contracts
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 3584
	stack_net 0
end

// ============================================================================
// Machine-Checkable Contract Verifier (1: u8[1] with src/advise.c)
// ============================================================================

align 4
// find_contract_for_sym(arg0=mod_idx, arg1=sym_name) -> ret0=ContractDecl* or 0
find_contract_for_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let mod_idx @ abi.s0, sym_name @ abi.s1
		let ct_arr @ abi.s2, ct_len @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cur_ct: u64), align 16
			mod_idx = a0
			sym_name = a1
			ct_arr = mem64[state + sapphire.ST_CONTRACTS]
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				ct_len = mem64[state + sapphire.ST_CT_HT]
				if ct_len ~= 0 then
					a0 = mod_idx
					a1 = sym_name
					invoke core_abi.ct_ht_lookup
					goto .fcf_done
				end
			end
			ct_len = mem64[state + sapphire.ST_CONTRACT_LEN]
			r0 = 0
			if ct_arr ~= 0 then
				idx = 0
				while idx <s ct_len do
					t0 = sapphire.CT_SIZE
					t1 = idx
					t1 *= t0
					t1 += ct_arr
					t0 = mem64[t1 + sapphire.CT_MOD]
					if t0 == mod_idx then
						mem64[stack + frame.cur_ct] = t1
						a0 = mem64[t1 + sapphire.CT_NAME]
						a1 = sym_name
						invoke sys.streq
						if r0 ~= 0 then
							r0 = mem64[stack + frame.cur_ct]
							goto .fcf_done
						end
					end
					idx += 1
				end
				r0 = 0
			end
			.fcf_done:
		end
		ret
	end

align 4
// cc_find_contract_for_sym(arg0=ContractCheckCtx*, arg1=mod_idx, arg2=sym_name) -> ret0=ContractDecl* or 0
// O(1) FNV-1a open-addressed lookup in ccc->ct_ht (preserves first-declared match, includes callbacks)
cc_find_contract_for_sym:
	do
		let ccc @ abi.arg0, mod @ abi.arg1, name @ abi.arg2
		let hash @ abi.arg3, ht @ abi.arg4, mask @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ct @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, ct_arr @ abi.s3
		assert_distinct ccc, hash
		assert_distinct mod, hash
		assert_distinct name, hash
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ht = mem64[ccc + CCC_CT_HT]
			if ht == 0 then
				r0 = 0
				goto .cfcs_done
			end
			mask = mem64[ccc + CCC_CT_HT_MASK]
			ct_arr = mem64[ccc + CCC_CONTRACTS]
			movi @hash, 0x811c9dc5
			movi @t1, 0x01000193
			hash:32 ~= mod:32
			hash:32 *= t1:32
			p1 = name
			t0:32 = mem8[p1]
			while t0 ~= 0 do
				hash:32 ~= t0:32
				hash:32 *= t1:32
				p1 += 1
				t0:32 = mem8[p1]
			end
			hash &= mask
			.cfcs_probe:
			t0 = mem64[ht + hash * 8]
			if t0 == 0 then
				r0 = 0
				goto .cfcs_done
			end
			t0 -= 1
			t1 = sapphire.CT_SIZE
			ct = t0
			ct *= t1
			ct += ct_arr
			t0 = mem64[ct + sapphire.CT_MOD]
			if t0 == mod then
				p1 = mem64[ct + sapphire.CT_NAME]
				p2 = name
				.cfcs_eq:
				t0:32 = mem8[p1]
				t1:32 = mem8[p2]
				if t0:32 ~= t1:32 then
					goto .cfcs_nx
				end
				if t0:32 == 0 then
					r0 = ct
					goto .cfcs_done
				end
				p1 += 1
				p2 += 1
				goto .cfcs_eq
			end
			.cfcs_nx:
			hash += 1
			hash &= mask
			goto .cfcs_probe
			.cfcs_done:
		end
		ret
	end

align 4
// find_adv_annot_at(arg0=file, arg1=line, arg2=kw_cstr, arg3=kw_len) -> ret0=arg_cstr or 0
// Searches ST_ADV_IGNORES for `// <kw> <arg>` on (file, line) and returns pointer to <arg>.
find_adv_annot_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ign_len @ abi.s0, rec @ abi.s1, txt @ abi.s2
		// Leaf fast path: 99%+ of calls have no annotation on `line` -> zero stack frame.
		if a0 == 0 then
			r0 = 0
			ret
		end
		t0 = mem64[state + sapphire.ST_ADV_IGNORES]
		if t0 == 0 then
			r0 = 0
			ret
		end
		t1 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
		if t1 <=s 0 then
			r0 = 0
			ret
		end
		.faa_pre:
		a5 = mem64[t0 + sapphire.AI_IGN_LINE]
		if a5 == a1 then
			goto .faa_slow
		end
		t0 += sapphire.AI_IGN_SIZE
		t1 -= 1
		if t1 ~= 0 then
			goto .faa_pre
		end
		r0 = 0
		ret
		.faa_slow:
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(file: u64, line: u64, kw: u64, kw_len: u64), align 16
			mem64[stack + frame.file] = a0
			mem64[stack + frame.line] = a1
			mem64[stack + frame.kw] = a2
			mem64[stack + frame.kw_len] = a3
			rec = t0
			ign_len = t1
			while ign_len ~= 0 do
				t0 = mem64[rec + sapphire.AI_IGN_LINE]
				t1 = mem64[stack + frame.line]
				if t0 == t1 then
					a0 = mem64[rec + sapphire.AI_IGN_FILE]
					a1 = mem64[stack + frame.file]
					if a0 == a1 then
						r0 = 1
					else
						invoke sys.streq
					end
					if r0 ~= 0 then
						txt = mem64[rec + sapphire.AI_IGN_TEXT]
						// Skip leading spaces/tabs
						.wlp_1:
						t0 = mem8[txt]
						if t0 == ' ' then
							txt += 1
						elseif t0 == 9 then
							txt += 1
						else
							goto .faa_chk_kw
						end
						goto .wlp_1
						.faa_chk_kw:
						a4 = mem64[stack + frame.kw]
						a5 = mem64[stack + frame.kw_len]
						t0 = 0
						while t0 <s a5 do
							a1 = mem8[txt + t0]
							a2 = mem8[a4 + t0]
							if a1 ~= a2 then
								goto .faa_nx
							end
							t0 += 1
						end
						txt += a5
						t0 = mem8[txt]
						if t0 ~= ' ' then
							if t0 ~= 9 then
								goto .faa_nx
							end
						end
						.wlp_2:
						t0 = mem8[txt]
						if t0 == ' ' then
							txt += 1
						elseif t0 == 9 then
							txt += 1
						else
							r0 = txt
							goto .faa_done
						end
						goto .wlp_2
					end
				end
				.faa_nx:
				rec += sapphire.AI_IGN_SIZE
				ign_len -= 1
			end
			r0 = 0
			.faa_done:
		end
		ret
	end

align 4
// parse_mod_sym_from_text(arg0=text, arg1=default_mod, arg2=buf1_128, arg3=buf2_128)
//   -> ret0=mod_idx (-1 if bad), ret1=sym_cstr (0 if bad)
parse_mod_sym_from_text:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let txt @ abi.s0, def_mod @ abi.s1, buf1 @ abi.s2, buf2 @ abi.s3
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			txt = a0
			def_mod = a1
			buf1 = a2
			buf2 = a3
			if txt == 0 then
				goto .pms_bad
			end
			.wlp_3:
			t0 = mem8[txt]
			if t0 == ' ' then
				txt += 1
			elseif t0 == 9 then
				txt += 1
			else
				goto .pms_id1_s
			end
			goto .wlp_3
			.pms_id1_s:
			t1 = 0
			.pms_id1:
			if t1 >=s 126 then
				goto .pms_bad
			end
			t0 = mem8[txt]
			if t0 == '_' then
				goto .pms_id1_c
			end
			if t0 <s '0' then
				goto .pms_id1_end
			end
			if t0 <=s '9' then
				goto .pms_id1_c
			end
			if t0 <s 'A' then
				goto .pms_id1_end
			end
			if t0 <=s 'Z' then
				goto .pms_id1_c
			end
			if t0 <s 'a' then
				goto .pms_id1_end
			end
			if t0 >s 'z' then
				goto .pms_id1_end
			end
			.pms_id1_c:
			mem8[buf1 + t1] = t0
			t1 += 1
			txt += 1
			goto .pms_id1
			.pms_id1_end:
			if t1 == 0 then
				goto .pms_bad
			end
			t0 = 0
			mem8[buf1 + t1] = t0
			t0 = mem8[txt]
			if t0 ~= '.' then
				r0 = def_mod
				r1 = buf1
				goto .pms_done
			end
			txt += 1
			t1 = 0
			.pms_id2:
			if t1 >=s 126 then
				goto .pms_bad
			end
			t0 = mem8[txt]
			if t0 == '_' then
				goto .pms_id2_c
			end
			if t0 <s '0' then
				goto .pms_id2_end
			end
			if t0 <=s '9' then
				goto .pms_id2_c
			end
			if t0 <s 'A' then
				goto .pms_id2_end
			end
			if t0 <=s 'Z' then
				goto .pms_id2_c
			end
			if t0 <s 'a' then
				goto .pms_id2_end
			end
			if t0 >s 'z' then
				goto .pms_id2_end
			end
			.pms_id2_c:
			mem8[buf2 + t1] = t0
			t1 += 1
			txt += 1
			goto .pms_id2
			.pms_id2_end:
			if t1 == 0 then
				goto .pms_bad
			end
			t0 = 0
			mem8[buf2 + t1] = t0
			a0 = def_mod
			a1 = buf1
			invoke core.find_mod_in_scope
			if r0 <s 0 then
				goto .pms_bad
			end
			r1 = buf2
			goto .pms_done
			.pms_bad:
			r0 = -1
			r1 = 0
			.pms_done:
		end
		ret
	end

align 4
// find_call_contract_at(arg0=file, arg1=line, arg2=mod_idx) -> ret0=ContractDecl* or 0
find_call_contract_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let mod_idx @ abi.s0
		frame save abi.lr, abi.s0, locals(buf1: u8[128], buf2: u8[128]), align 16
			mod_idx = a2
			addr.near @a2, d_s_adv_ct_kw
			a3 = 15
			invoke find_adv_annot_at
			if r0 == 0 then
				goto .fcc_done
			end
			a0 := r0
			a1 = mod_idx
			addr_stack @a2, frame.buf1
			addr_stack @a3, frame.buf2
			invoke parse_mod_sym_from_text
			if r0 <s 0 then
				r0 = 0
				goto .fcc_done
			end
			a0 := r0
			a1 := r1
			invoke find_contract_for_sym
			.fcc_done:
		end
		ret
	end

d_s_adv_ct_kw: byte "advise:contract", 0
d_s_adv_cb_kw: byte "advise:callback", 0
d_s_adv_vt_kw: byte "advise:vtable", 0
d_s_adv_jt_kw: byte "advise:jumptable", 0
d_s_adv_sr_kw: byte "advise:stack-reset", 0

align 4
// try_apply_stack_reset(arg0=ContractCheckCtx*) -> ret0=1 (handled: reset applied or diagnostic recorded), 0 (no annotation)
// Checks same-line `// advise:stack-reset [N]` on an allowlisted stack-pivot instruction.
// Requires enclosing CT_FLG_RAW_ENTRY (naked/raw_entry); sets CS_SDEPTH = N and clears CS_NSLOTS = 0.
try_apply_stack_reset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, file @ abi.s1, line @ abi.s2, idx @ abi.s3, txt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, arr: u64), align 16
			ccc = a0
			t0 = mem64[ccc + CCC_ST]
			file = mem64[t0 + sapphire.SN_FILE]
			line = mem64[t0 + sapphire.SN_LINE]
			if file == 0 then
				r0 = 0
				goto .tsr_done
			end
			a0 = mem64[state + sapphire.ST_ADV_IGNORES]
			if a0 == 0 then
				r0 = 0
				goto .tsr_done
			end
			mem64[stack + frame.arr] = a0
			a1 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
			mem64[stack + frame.cnt] = a1
			idx = 0
			while idx >=s 0 do
				t0 = mem64[stack + frame.cnt]
				if idx >=s t0 then
					break
				end
				a2 = idx
				t0 = sapphire.AI_IGN_SIZE
				a2 *= t0
				t1 = mem64[stack + frame.arr]
				a2 += t1
				t0 = mem64[a2 + sapphire.AI_IGN_LINE]
				if t0 == line then
					txt = mem64[a2 + sapphire.AI_IGN_TEXT]
					a0 = mem64[a2 + sapphire.AI_IGN_FILE]
					a1 = file
					invoke sys.streq
					if r0 ~= 0 then
						// Skip leading spaces/tabs
						while idx >=s 0 do
							t0 = mem8[txt]
							if t0 == ' ' then
								txt += 1
							elseif t0 == 9 then
								txt += 1
							else
								break
							end
						end
						// Match "advise:stack-reset" (18 bytes)
						addr.near @a4, d_s_adv_sr_kw
						t0 = 0
						a5 = 1
						while t0 <s 18 do
							a1 = mem8[txt + t0]
							a2 = mem8[a4 + t0]
							if a1 ~= a2 then
								a5 = 0
								break
							end
							t0 += 1
						end
						if a5 ~= 0 then
							txt += 18
							t0 = mem8[txt]
							match t0
								when 0, 13, ' ', 9 goto .tsr_match
							end
						end
					end
				end
				idx += 1
			end
			r0 = 0
			goto .tsr_done

			.tsr_match:
			// Skip spaces/tabs after tag
			while idx >=s 0 do
				t0 = mem8[txt]
				if t0 == ' ' then
					txt += 1
				elseif t0 == 9 then
					txt += 1
				else
					break
				end
			end
			// Optional non-negative decimal depth N (default 0)
			a3 = 0                          // parsed depth
			t0 = mem8[txt]
			if t0 ~= 0 then
				if t0 ~= 13 then
					a4 = 0                  // digit count
					movi @a5, 0x10000000
					while idx >=s 0 do
						t0 = mem8[txt]
						if t0 <u '0' then
							break
						end
						if t0 >u '9' then
							break
						end
						t0 -= '0'
						t1 = a3
						a3 <<= 3
						t1 <<= 1
						a3 += t1
						a3 += t0
						if a3 >u a5 then
							goto .tsr_bad
						end
						a4 += 1
						txt += 1
					end
					if a4 == 0 then
						goto .tsr_bad
					end
					// Only trailing spaces/tabs allowed before EOL/CR
					while idx >=s 0 do
						t0 = mem8[txt]
						if t0 == ' ' then
							txt += 1
						elseif t0 == 9 then
							txt += 1
						else
							break
						end
					end
					t0 = mem8[txt]
					if t0 ~= 0 then
						if t0 ~= 13 then
							goto .tsr_bad
						end
					end
				end
			end

			// Require enclosing naked / raw_entry contract
			t0 = mem64[ccc + CCC_CD]
			t0 = mem64[t0 + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 == 0 then
				t1 = mem64[ccc + CCC_ANY_UNPROV]
				if t1 == 0 then
					t1 = 1
					mem64[ccc + CCC_ANY_UNPROV] = t1
					t1 = mem64[ccc + CCC_CUR_IDX]
					mem64[ccc + CCC_UNPROV_STMT] = t1
					addr.near @t1, d_s_ct_sr_raw
					mem64[ccc + CCC_UNPROV_RSN] = t1
				end
				r0 = 1
				goto .tsr_done
			end

			// Valid stack-pivot reset: set CS_SDEPTH = a3, invalidate all saved slots from old stack!
			mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a3
			t0 = 0
			mem32[ccc + CCC_CUR + advise.CS_NSLOTS] = t0:32
			r0 = 1
			goto .tsr_done

			.tsr_bad:
			t1 = mem64[ccc + CCC_ANY_UNPROV]
			if t1 == 0 then
				t1 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t1
				t1 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t1
				addr.near @t1, d_s_ct_sr_bad
				mem64[ccc + CCC_UNPROV_RSN] = t1
			end
			r0 = 1
			.tsr_done:
		end
		ret
	end

align 4
// maybe_record_cb_field(arg0=mod_idx, arg1=sname, arg2=fname, arg3=off, arg4=file, arg5=line)
maybe_record_cb_field:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let cb_txt @ abi.s0, arr @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(mod_idx: u64, sname: u64, fname: u64, off: u64, file: u64, line: u64), align 16
			mem64[stack + frame.mod_idx] = a0
			mem64[stack + frame.sname] = a1
			mem64[stack + frame.fname] = a2
			mem64[stack + frame.off] = a3
			mem64[stack + frame.file] = a4
			mem64[stack + frame.line] = a5

			a0 = a4
			a1 = a5
			addr.near @a2, d_s_adv_cb_kw
			a3 = 15
			invoke find_adv_annot_at
			if r0 == 0 then
				goto .mrc_done
			end
			cb_txt = r0
			arr = mem64[state + sapphire.ST_CB_FIELDS]
			if arr == 0 then
				movi @a0, 512 * sapphire.CBF_SIZE
				invoke sys.alloc
				arr = r0
				mem64[state + sapphire.ST_CB_FIELDS] = arr
			end
			t0 = mem64[state + sapphire.ST_CB_FIELD_LEN]
			if t0 >=s 512 then
				goto .mrc_done
			end
			t1 = sapphire.CBF_SIZE
			a4 = t0
			a4 *= t1
			a4 += arr
			t1 = mem64[stack + frame.mod_idx]
			mem64[a4 + sapphire.CBF_MOD] = t1
			t1 = mem64[stack + frame.sname]
			mem64[a4 + sapphire.CBF_SNAME] = t1
			t1 = mem64[stack + frame.fname]
			mem64[a4 + sapphire.CBF_FNAME] = t1
			t1 = mem64[stack + frame.off]
			mem64[a4 + sapphire.CBF_OFF] = t1
			t1 = mem64[stack + frame.file]
			mem64[a4 + sapphire.CBF_FILE] = t1
			t1 = mem64[stack + frame.line]
			mem64[a4 + sapphire.CBF_LINE] = t1
			mem64[a4 + sapphire.CBF_TEXT] = cb_txt
			t0 += 1
			mem64[state + sapphire.ST_CB_FIELD_LEN] = t0
			.mrc_done:
		end
		ret
	end

align 4
// contract_satisfies_callback(arg0=fn_ct, arg1=cb_ct) -> ret0=1 if sound, 0 if violated
contract_satisfies_callback:
	do
		let fn_ct @ abi.arg0, cb_ct @ abi.arg1, r0 @ abi.ret0
		let a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		assert_distinct fn_ct, cb_ct
		// 1. Inputs: (fn.in & ~cb.in) == 0
		a2 = mem64[fn_ct + sapphire.CT_IN_MASK]
		a3 = mem64[cb_ct + sapphire.CT_IN_MASK]
		a3 = ~a3
		a2 &= a3
		if a2 ~= 0 then
			goto .csc_no
		end
		a2 = mem64[fn_ct + sapphire.CT_IN_VEC]
		a3 = mem64[cb_ct + sapphire.CT_IN_VEC]
		a3 = ~a3
		a2 &= a3
		if a2 ~= 0 then
			goto .csc_no
		end
		// 2. Outputs: (cb.out & ~fn.out) == 0
		a2 = mem64[fn_ct + sapphire.CT_OUT_MASK]
		a3 = mem64[cb_ct + sapphire.CT_OUT_MASK]
		t0 = a2
		t0 = ~t0
		t0 &= a3
		if t0 ~= 0 then
			goto .csc_no
		end
		a4 = mem64[fn_ct + sapphire.CT_OUT_VEC]
		a5 = mem64[cb_ct + sapphire.CT_OUT_VEC]
		t0 = a4
		t0 = ~t0
		t0 &= a5
		if t0 ~= 0 then
			goto .csc_no
		end
		// 3. Clobbers+outputs: ((fn.out|fn.clob) & ~(cb.out|cb.clob)) == 0
		t0 = mem64[fn_ct + sapphire.CT_CLOB_MASK]
		t0 |= a2
		t1 = mem64[cb_ct + sapphire.CT_CLOB_MASK]
		t1 |= a3
		t1 = ~t1
		t0 &= t1
		if t0 ~= 0 then
			goto .csc_no
		end
		t0 = mem64[fn_ct + sapphire.CT_CLOB_VEC]
		t0 |= a4
		t1 = mem64[cb_ct + sapphire.CT_CLOB_VEC]
		t1 |= a5
		t1 = ~t1
		t0 &= t1
		if t0 ~= 0 then
			goto .csc_no
		end
		t0 = mem64[fn_ct + sapphire.CT_FLAGS]
		t1 = mem64[cb_ct + sapphire.CT_FLAGS]
		a2 = t0
		a2 &= sapphire.CT_FLG_CLOB_FLAGS
		if a2 ~= 0 then
			a3 = t1
			a3 &= sapphire.CT_FLG_CLOB_FLAGS
			if a3 == 0 then
				goto .csc_no
			end
		end
		// A callback cannot require arguments the calling site did not promise.
		a2 = t0
		a2 &= sapphire.CT_FLG_HAS_ARGS
		a3 = t1
		a3 &= sapphire.CT_FLG_HAS_ARGS
		if a2 ~= a3 then
			goto .csc_no
		end
		if a2 ~= 0 then
			a2 = mem64[fn_ct + sapphire.CT_STACK_ARGS]
			a3 = mem64[cb_ct + sapphire.CT_STACK_ARGS]
			if a2 >u a3 then
				goto .csc_no
			end
		end
		// 4. stack_max & stack_net
		a3 = t1
		a3 &= sapphire.CT_FLG_HAS_SMAX
		if a3 ~= 0 then
			a2 = t0
			a2 &= sapphire.CT_FLG_HAS_SMAX
			if a2 == 0 then
				goto .csc_no
			end
			a4 = mem64[fn_ct + sapphire.CT_STACK_MAX]
			a5 = mem64[cb_ct + sapphire.CT_STACK_MAX]
			if a4 >u a5 then
				goto .csc_no
			end
		end
		a3 = t1
		a3 &= sapphire.CT_FLG_HAS_SNET
		if a3 ~= 0 then
			a2 = t0
			a2 &= sapphire.CT_FLG_HAS_SNET
			if a2 == 0 then
				goto .csc_no
			end
			a4 = mem64[fn_ct + sapphire.CT_STACK_NET]
			a5 = mem64[cb_ct + sapphire.CT_STACK_NET]
			if a4 ~= a5 then
				goto .csc_no
			end
		end
		// 5. noreturn
		a3 = t1
		a3 &= sapphire.CT_FLG_NORETURN
		if a3 ~= 0 then
			a2 = t0
			a2 &= sapphire.CT_FLG_NORETURN
			if a2 == 0 then
				goto .csc_no
			end
		end
		r0 = 1
		ret
		.csc_no:
		r0 = 0
		ret
	end

align 4
// lookup_cb_field(arg0=mod_idx, arg1=fname_cstr) -> ret0=CbFieldRec* or 0
lookup_cb_field:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let mod_idx @ abi.s0, fname @ abi.s1
		let arr @ abi.s2, len @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rec: u64), align 16
			mod_idx = a0
			fname = a1
			arr = mem64[state + sapphire.ST_CB_FIELDS]
			len = mem64[state + sapphire.ST_CB_FIELD_LEN]
			r0 = 0
			if arr ~= 0 then
				idx = 0
				while idx <s len do
					t0 = sapphire.CBF_SIZE
					t1 = idx
					t1 *= t0
					t1 += arr
					t0 = mem64[t1 + sapphire.CBF_MOD]
					if t0 == mod_idx then
						mem64[stack + frame.rec] = t1
						a0 = mem64[t1 + sapphire.CBF_FNAME]
						a1 = fname
						invoke sys.streq
						if r0 ~= 0 then
							r0 = mem64[stack + frame.rec]
							goto .lcf_done
						end
					end
					idx += 1
				end
				r0 = 0
			end
			.lcf_done:
		end
		ret
	end

align 4
// find_cb_field_for_expr(arg0=stmt, arg1=expr) -> ret0=CbFieldRec* or 0
// Iterative DFS over '+' binary expressions (EX_A before EX_B) so stack usage is statically bounded.
find_cb_field_for_expr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let stmt @ abi.s0, cur @ abi.s1, top @ abi.s2, stk_base @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(stk: u8[256]), align 16
			stmt = a0
			cur = a1
			r0 = 0
			if cur == 0 then
				goto .fcfe_done
			end
			t0 = mem64[state + sapphire.ST_CB_FIELD_LEN]
			if t0 == 0 then
				goto .fcfe_done
			end
			addr_stack @stk_base, frame.stk
			mem64[stk_base] = cur
			top = 1
			while top >s 0 do
				top -= 1
				cur = mem64[stk_base + top * 8]
				if cur ~= 0 then
					t0:32 = mem32[cur + sapphire.EX_KIND]
					match t0
						when sapphire.EXPR_QUAL then
							a0 = mem64[stmt + sapphire.SN_MOD]
							a1 = mem64[cur + sapphire.EX_A]
							invoke core.find_mod_in_scope
							if r0 >=s 0 then
								a0 := r0
								a1 = mem64[cur + sapphire.EX_B]
								invoke lookup_cb_field
							else
								a0 = mem64[cur + sapphire.EX_A]
								a1 = mem64[cur + sapphire.EX_B]
								invoke sys.str_join_dot
								a1 = r0
								a0 = mem64[stmt + sapphire.SN_MOD]
								invoke lookup_cb_field
							end
							if r0 ~= 0 then
								goto .fcfe_done
							end
						when sapphire.EXPR_SYM then
							a0 = mem64[stmt + sapphire.SN_MOD]
							a1 = mem64[cur + sapphire.EX_B]
							invoke lookup_cb_field
							if r0 ~= 0 then
								goto .fcfe_done
							end
						when sapphire.EXPR_BINARY then
							t1:32 = mem32[cur + sapphire.EX_OP]
							if t1 == '+' then
								// Push EX_B first so EX_A is popped and visited first
								if top <s 31 then
									t0 = mem64[cur + sapphire.EX_B]
									mem64[stk_base + top * 8] = t0
									top += 1
									t0 = mem64[cur + sapphire.EX_A]
									mem64[stk_base + top * 8] = t0
									top += 1
								end
							end
					end
				end
			end
			r0 = 0
			.fcfe_done:
		end
		ret
	end

align 4
// resolve_cb_field_contract(arg0=CbFieldRec*) -> ret0=ContractDecl* or 0
resolve_cb_field_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cbf @ abi.s0
		frame save abi.lr, abi.s0, locals(buf1: u8[128], buf2: u8[128]), align 16
			cbf = a0
			a0 = mem64[cbf + sapphire.CBF_TEXT]
			a1 = mem64[cbf + sapphire.CBF_MOD]
			addr_stack @a2, frame.buf1
			addr_stack @a3, frame.buf2
			invoke parse_mod_sym_from_text
			if r0 <s 0 then
				r0 = 0
				goto .rcfc_done
			end
			a0 := r0
			a1 := r1
			invoke find_contract_for_sym
			.rcfc_done:
		end
		ret
	end

align 4
// cstate_clear_reg_sym(arg0=ContractState*, arg1=gp_mask)
cstate_clear_reg_sym:
	do
		let cst @ abi.arg0, mask @ abi.arg1
		let base @ abi.arg2, idx @ abi.arg3, t0 @ abi.t0, z @ abi.t1
		base = cst
		base += advise.CS_REG_SYM
		idx = 0
		z = 0
		while mask ~= 0 do
			t0 = mask
			t0 &= 1
			if t0 ~= 0 then
				mem64[base + idx * 8] = z
			end
			mask >>= 1
			idx += 1
			if idx >=s 32 then
				goto .ccrs_done
			end
		end
		.ccrs_done:
		ret
	end

align 4
// cstate_invalidate_slot(arg0=ContractState*, arg1=frame_off)
cstate_invalidate_slot:
	do
		let cst @ abi.arg0, foff @ abi.arg1
		let nslots @ abi.arg2, slots @ abi.arg3
		let idx @ abi.arg4, off @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		nslots = mem32[cst + advise.CS_NSLOTS]
		slots = cst
		slots += advise.CS_SLOTS
		idx = 0
		while idx <s nslots do
			off = idx
			off <<= 4
			t0 = mem64[slots + off]
			if t0 == foff then
				nslots -= 1
				mem32[cst + advise.CS_NSLOTS] = nslots:32
				t0 = nslots
				t0 <<= 4
				t0 += slots
				t1 = mem64[t0]
				// Copy last slot (2 qwords) into removed position
				off += slots
				mem64[off] = t1
				t1 = mem64[t0 + 8]
				mem64[off + 8] = t1
				ret
			end
			idx += 1
		end
		ret
	end

align 4
// cstate_invalidate_range(arg0=ContractState*, arg1=frame_off, arg2=width)
// Invalidates every saved slot whose (s_off - s_sz, s_off] overlaps (foff - width, foff].
cstate_invalidate_range:
	do
		let cst @ abi.arg0, foff @ abi.arg1, w_lo @ abi.arg2
		let nslots @ abi.arg3, slots @ abi.arg4, idx @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		nslots = mem32[cst + advise.CS_NSLOTS]
		if nslots == 0 then
			ret
		end
		t0 = foff
		t0 -= w_lo
		w_lo = t0
		slots = cst
		slots += advise.CS_SLOTS
		idx = 0
		while idx <s nslots do
			t0 = idx
			t0 <<= 4
			t0 += slots
			t1 = mem64[t0]              // s_hi = slot_off
			if w_lo <s t1 then
				t0 = mem64[t0 + 8]      // s_tag
				if t0 >=s 200 then
					t1 -= 16
				elseif t0 <u 32 then
					t1 -= 8
				elseif t0 <u 64 then
					t1 -= 4
				else
					t1 -= 8
				end
				if t1 <s foff then
					nslots -= 1
					mem32[cst + advise.CS_NSLOTS] = nslots:32
					t0 = nslots
					t0 <<= 4
					t0 += slots
					t1 = idx
					t1 <<= 4
					t1 += slots
					nslots = mem64[t0]
					mem64[t1] = nslots
					nslots = mem64[t0 + 8]
					mem64[t1 + 8] = nslots
					nslots = mem32[cst + advise.CS_NSLOTS]
					continue
				end
			end
			idx += 1
		end
		ret
	end

align 4
// cstate_invalidate_below_sp(arg0=ContractState*, arg1=new_sdepth)
// Invalidates every saved slot with slot_off > new_sdepth (now below SP).
cstate_invalidate_below_sp:
	do
		let cst @ abi.arg0, sd @ abi.arg1
		let nslots @ abi.arg2, slots @ abi.arg3, idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		nslots = mem32[cst + advise.CS_NSLOTS]
		if nslots == 0 then
			ret
		end
		slots = cst
		slots += advise.CS_SLOTS
		idx = 0
		while idx <s nslots do
			t0 = idx
			t0 <<= 4
			t0 += slots
			t1 = mem64[t0]
			if t1 >s sd then
				nslots -= 1
				mem32[cst + advise.CS_NSLOTS] = nslots:32
				t1 = nslots
				t1 <<= 4
				t1 += slots
				nslots = mem64[t1]
				mem64[t0] = nslots
				nslots = mem64[t1 + 8]
				mem64[t0 + 8] = nslots
				nslots = mem32[cst + advise.CS_NSLOTS]
				continue
			end
			idx += 1
		end
		ret
	end

align 4
// cstate_save_slot(arg0=ContractState*, arg1=frame_off, arg2=reg_num)
// reg_num tags: 0..31 = GP (8B), 32..63 = GP (4B), 100..131 = dN (8B), 200..231 = qN/xmmN (16B)
cstate_save_slot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cnt @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let cst @ abi.s0, foff @ abi.s1, rnum @ abi.s2
		assert_distinct cnt, t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			cst = a0
			foff = a1
			rnum = a2
			a2 = 8
			if rnum >=s 200 then
				a2 = 16
			elseif rnum >=u 32 then
				if rnum <u 64 then
					a2 = 4
				end
			end
			invoke cstate_invalidate_range
			if rnum <s 0 then
				goto .css_done
			end
			if rnum >=s 100 then
				cnt = rnum
				if cnt >=s 200 then
					cnt -= 200
				else
					cnt -= 100
				end
				if cnt >=s 32 then
					goto .css_done
				end
				t0 = 1
				if_arch aarch64
					lsl @t0, @t0, @cnt
				elseif_arch x86
					shl @t0, cl
				end
				t1 = mem64[cst + advise.CS_MVECS]
				t1 &= t0
				if t1 ~= 0 then
					goto .css_done
				end
			else
				if rnum >=s 64 then
					goto .css_done
				end
				cnt = rnum
				cnt &= 31
				t0 = 1
				if_arch aarch64
					lsl @t0, @t0, @cnt
				elseif_arch x86
					shl @t0, cl
				end
				t1 = mem64[cst + advise.CS_MREGS]
				t1 &= t0
				if t1 ~= 0 then
					goto .css_done
				end
			end
			t0 = mem32[cst + advise.CS_NSLOTS]
			if t0 >=s 32 then
				goto .css_done
			end
			t1 = t0
			t1 <<= 4
			t1 += cst
			t1 += advise.CS_SLOTS
			mem64[t1] = foff
			mem64[t1 + 8] = rnum
			t0 += 1
			mem32[cst + advise.CS_NSLOTS] = t0:32
			.css_done:
		end
		ret
	end

align 4
// cstate_try_restore(arg0=ContractState*, arg1=frame_off, arg2=reg_num) -> ret0=1/0
cstate_try_restore:
	do
		let cst @ abi.arg0, foff @ abi.arg1, rnum @ abi.arg2
		let cnt @ abi.arg3, nslots @ abi.arg4, idx @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		assert_distinct cnt, t0
		assert_distinct cnt, t1
		assert_distinct cst, cnt
		nslots = mem32[cst + advise.CS_NSLOTS]
		idx = 0
		while idx <s nslots do
			t0 = idx
			t0 <<= 4
			t0 += cst
			t0 += advise.CS_SLOTS
			t1 = mem64[t0]
			if t1 == foff then
				t1 = mem64[t0 + 8]
				if t1 == rnum then
					if rnum >=s 100 then
						cnt = rnum
						if cnt >=s 200 then
							cnt -= 200
						else
							cnt -= 100
						end
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = t0
						t1 = ~t1
						cnt = mem64[cst + advise.CS_MVECS]
						cnt &= t1
						mem64[cst + advise.CS_MVECS] = cnt
						cnt = mem64[cst + advise.CS_VAL_VEC]
						cnt |= t0
						mem64[cst + advise.CS_VAL_VEC] = cnt
						cnt = mem64[cst + advise.CS_PRES_VEC]
						cnt |= t0
						mem64[cst + advise.CS_PRES_VEC] = cnt
						cnt = mem64[cst + advise.CS_UNSP_VEC]
						cnt &= t1
						mem64[cst + advise.CS_UNSP_VEC] = cnt
					else
						cnt = rnum
						cnt &= 31
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = t0
						t1 = ~t1
						cnt = mem64[cst + advise.CS_MREGS]
						cnt &= t1
						mem64[cst + advise.CS_MREGS] = cnt
						cnt = mem64[cst + advise.CS_VAL_GP]
						cnt |= t0
						mem64[cst + advise.CS_VAL_GP] = cnt
						cnt = mem64[cst + advise.CS_PRES_GP]
						cnt |= t0
						mem64[cst + advise.CS_PRES_GP] = cnt
						cnt = mem64[cst + advise.CS_UNSP_GP]
						cnt &= t1
						mem64[cst + advise.CS_UNSP_GP] = cnt
						cnt = cst
						cnt += advise.CS_REG_SYM
						t0 = 0
						t1 = rnum
						t1 &= 31
						mem64[cnt + t1 * 8] = t0
					end
					r0 = 1
					ret
				end
			end
			idx += 1
		end
		r0 = 0
		ret
	end

align 4
// cstate_copy(arg0=dst, arg1=src) — copies live fields of ContractState (skips unused CS_SLOTS[nslots..31])
cstate_copy:
	do
		let dst @ abi.arg0, src @ abi.arg1, rem @ abi.arg2, t0 @ abi.t0
		// Header: CS_VISITED..CS_NSLOTS (0..47, 6 qwords)
		t0 = mem64[src]
		mem64[dst] = t0
		t0 = mem64[src + 8]
		mem64[dst + 8] = t0
		t0 = mem64[src + 16]
		mem64[dst + 16] = t0
		t0 = mem64[src + 24]
		mem64[dst + 24] = t0
		t0 = mem64[src + 32]
		mem64[dst + 32] = t0
		t0 = mem64[src + 40]
		mem64[dst + 40] = t0
		// Value/preserved/unsp masks: CS_VAL_GP..CS_UNSP_VEC (560..607, 6 qwords)
		t0 = mem64[src + 560]
		mem64[dst + 560] = t0
		t0 = mem64[src + 568]
		mem64[dst + 568] = t0
		t0 = mem64[src + 576]
		mem64[dst + 576] = t0
		t0 = mem64[src + 584]
		mem64[dst + 584] = t0
		t0 = mem64[src + 592]
		mem64[dst + 592] = t0
		t0 = mem64[src + 600]
		mem64[dst + 600] = t0
		// CS_REG_SYM[0..31] (608..863, 256 = 4 * 64 bytes)
		src += 608
		dst += 608
		rem = 256
		while rem ~= 0 do
			t0 = mem64[src]
			mem64[dst] = t0
			t0 = mem64[src + 8]
			mem64[dst + 8] = t0
			t0 = mem64[src + 16]
			mem64[dst + 16] = t0
			t0 = mem64[src + 24]
			mem64[dst + 24] = t0
			t0 = mem64[src + 32]
			mem64[dst + 32] = t0
			t0 = mem64[src + 40]
			mem64[dst + 40] = t0
			t0 = mem64[src + 48]
			mem64[dst + 48] = t0
			t0 = mem64[src + 56]
			mem64[dst + 56] = t0
			src += 64
			dst += 64
			rem -= 64
		end
		// Active saved stack slots: CS_SLOTS[0..nslots-1] (48..48+nslots*16)
		src -= 816
		dst -= 816
		rem = mem32[src - 8]
		if rem >u 32 then
			rem = 32
		end
		while rem ~= 0 do
			t0 = mem64[src]
			mem64[dst] = t0
			t0 = mem64[src + 8]
			mem64[dst + 8] = t0
			src += 16
			dst += 16
			rem -= 1
		end
		ret
	end

align 4
// cstate_define(arg0=state, arg1=gp_write_mask, arg2=vec_write_mask)
cstate_define:
	do
		let cst @ abi.arg0, gpm @ abi.arg1, vecm @ abi.arg2
		let inv @ abi.arg3, t0 @ abi.t0
		t0 = mem64[cst + advise.CS_VAL_GP]
		t0 |= gpm
		mem64[cst + advise.CS_VAL_GP] = t0
		inv = gpm
		inv = ~inv
		t0 = mem64[cst + advise.CS_PRES_GP]
		t0 &= inv
		mem64[cst + advise.CS_PRES_GP] = t0
		t0 = mem64[cst + advise.CS_UNSP_GP]
		t0 &= inv
		mem64[cst + advise.CS_UNSP_GP] = t0

		t0 = mem64[cst + advise.CS_VAL_VEC]
		t0 |= vecm
		mem64[cst + advise.CS_VAL_VEC] = t0
		inv = vecm
		inv = ~inv
		t0 = mem64[cst + advise.CS_PRES_VEC]
		t0 &= inv
		mem64[cst + advise.CS_PRES_VEC] = t0
		t0 = mem64[cst + advise.CS_UNSP_VEC]
		t0 &= inv
		mem64[cst + advise.CS_UNSP_VEC] = t0
		ret
	end

align 4
// cstate_clobber(arg0=state, arg1=gp_mask, arg2=vec_mask)
cstate_clobber:
	do
		let cst @ abi.arg0, gpm @ abi.arg1, vecm @ abi.arg2
		let inv @ abi.arg3, t0 @ abi.t0
		inv = gpm
		inv = ~inv
		t0 = mem64[cst + advise.CS_VAL_GP]
		t0 &= inv
		mem64[cst + advise.CS_VAL_GP] = t0
		t0 = mem64[cst + advise.CS_PRES_GP]
		t0 &= inv
		mem64[cst + advise.CS_PRES_GP] = t0
		t0 = mem64[cst + advise.CS_UNSP_GP]
		t0 |= gpm
		mem64[cst + advise.CS_UNSP_GP] = t0

		inv = vecm
		inv = ~inv
		t0 = mem64[cst + advise.CS_VAL_VEC]
		t0 &= inv
		mem64[cst + advise.CS_VAL_VEC] = t0
		t0 = mem64[cst + advise.CS_PRES_VEC]
		t0 &= inv
		mem64[cst + advise.CS_PRES_VEC] = t0
		t0 = mem64[cst + advise.CS_UNSP_VEC]
		t0 |= vecm
		mem64[cst + advise.CS_UNSP_VEC] = t0
		tail_invoke cstate_clear_reg_sym
	end

align 4
// check_unsp_a64_reads(arg0=state, arg1=Insn*) -> ret0=mask of unspecified registers meaningfully read
check_unsp_a64_reads:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let tbl @ abi.arg2, cnt @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
		let skip_idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let cst @ abi.s0, ins @ abi.s1, nops @ abi.s2, idx @ abi.s3, acc @ abi.s4
		assert_distinct cnt, t0
		t0 = mem64[a0 + advise.CS_UNSP_GP]
		if t0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cst = a0
			ins = a1
			nops = mem64[ins + a64_enc.AI_NOPS]
			idx = 1             // destination operand 0 is not read for ordinary forms
			acc = 0
			t0 = mem64[ins + a64_enc.AI_MNEM]
			if t0 ~= 0 then
				// Classify LSE atomics (d_ca_lse_tbl), pair loads (d_ca_pair_ld_tbl), & op0-read forms (d_ca_rd0_tbl)
				addr.near @tbl, d_ca_lse_tbl
				.cur_lse_lp:
				t1 = mem64[tbl]
				if t1 == 0 then
					goto .cur_chk_pair
				end
				addr.near @cnt, d_ca_lse_tbl
				t1 += cnt
				cnt = t0
				repeat
					c1:32 = mem8[t1]
					if c1:32 == 0 then
						goto .cur_lse_pfx
					end
					c2:32 = mem8[cnt]
					if c1:32 ~= c2:32 then
						break
					end
					t1 += 1
					cnt += 1
				until c1:32 == 0
				tbl += 16
				goto .cur_lse_lp

				.cur_lse_pfx:
				t1 = mem64[tbl + 8]
				if t1 ~= 4 then
					c1:32 = mem8[cnt]
					if c1:32 == 'a' then
						cnt += 1
					end
				end
				c1:32 = mem8[cnt]
				if c1:32 == 'l' then
					cnt += 1
				end
				if t1 ~= 2 then
					c1:32 = mem8[cnt]
					if c1:32 == 'b' then
						cnt += 1
					elseif c1:32 == 'h' then
						cnt += 1
					end
				end
				c1:32 = mem8[cnt]
				if c1:32 ~= 0 then
					goto .cur_chk_pair
				end
				idx = 0
				skip_idx = -1
				if t1 == 3 then
					skip_idx = 1
				end
				goto .cur_op_lp

				.cur_chk_pair:
				addr.near @tbl, d_ca_pair_ld_tbl
				.cur_pl_lp:
				t1 = mem64[tbl]
				if t1 == 0 then
					goto .cur_chk_rd0
				end
				addr.near @cnt, d_ca_pair_ld_tbl
				t1 += cnt
				cnt = t0
				repeat
					c1:32 = mem8[t1]
					c2:32 = mem8[cnt]
					if c1:32 ~= c2:32 then
						break
					end
					if c1:32 == 0 then
						idx = 2
						skip_idx = -1
						goto .cur_op_lp
					end
					t1 += 1
					cnt += 1
				until c1:32 == 0
				tbl += 8
				goto .cur_pl_lp

				.cur_chk_rd0:
				addr.near @tbl, d_ca_rd0_tbl
				.cur_rd0_lp:
				t1 = mem64[tbl]
				if t1 == 0 then
					skip_idx = -1
					goto .cur_op_lp
				end
				addr.near @cnt, d_ca_rd0_tbl
				t1 += cnt
				cnt = t0
				repeat
					c1:32 = mem8[t1]
					c2:32 = mem8[cnt]
					if c1:32 ~= c2:32 then
						break
					end
					if c1:32 == 0 then
						idx = 0
						skip_idx = -1
						goto .cur_op_lp
					end
					t1 += 1
					cnt += 1
				until c1:32 == 0
				tbl += 8
				goto .cur_rd0_lp
			end
			skip_idx = -1
			.cur_op_lp:
			while idx <s nops do
				if idx == skip_idx then
					idx += 1
					continue
				end
				t0 = a64_enc.AO_SIZE
				t1 = idx
				t1 *= t0
				t1 += ins
				t1 += a64_enc.AI_OPS
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[t1 + a64_enc.AO_A]
					if t0 == a64_enc.RCLS_X then
						goto .cur_reg
					end
					if t0 == a64_enc.RCLS_W then
						.cur_reg:
						cnt = mem64[t1 + a64_enc.AO_B]
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[cst + advise.CS_UNSP_GP]
							t1 &= t0
							if t1 ~= 0 then
								acc |= t0
							end
						end
					end
				elseif t0 == a64_enc.AOP_MEM then
					tbl = t1
					cnt = mem64[tbl + a64_enc.AO_B]
					if cnt <s 31 then
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[cst + advise.CS_UNSP_GP]
						t1 &= t0
						if t1 ~= 0 then
							acc |= t0
						end
					end
					t0:32 = mem16[tbl + a64_enc.AO_A]
					if t0 == a64_enc.AMEM_REG then
						cnt:32 = mem8[tbl + a64_enc.AO_D]
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[cst + advise.CS_UNSP_GP]
							t1 &= t0
							if t1 ~= 0 then
								acc |= t0
							end
						end
					elseif t0 == a64_enc.AMEM_POST_REG then
						cnt = mem64[tbl + a64_enc.AO_E]
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[cst + advise.CS_UNSP_GP]
							t1 &= t0
							if t1 ~= 0 then
								acc |= t0
							end
						end
					end
				end
				idx += 1
			end
			r0 = acc
		end
		ret
	end

align 4
// check_unsp_x86_reads(arg0=state, arg1=Stmt*) -> ret0=unspecified GPRs read
// Deferred contract in src/ (calls uncontracted advise.x86_reg_bit)
check_unsp_x86_reads:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let cst @ abi.s0, ins @ abi.s1, nops @ abi.s2, idx @ abi.s3, acc @ abi.s4
		t0 = mem64[a0 + advise.CS_UNSP_GP]
		if t0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op_ptr: u64, stmt: u64), align 16
			cst = a0
			mem64[stack + frame.stmt] = a1
			ins = mem64[a1 + sapphire.SN_ARG1]
			nops:32 = mem8[ins + x86_enc.XI_NOPS]
			// xor r32/r64, same_r32/r64 is a zero-idiom (does not read prior register value)
			if nops == 2 then
				a0 = mem64[ins + x86_enc.XI_MNEM]
				t0:32 = mem8[a0]
				if t0:32 == 'x' then
					t0:32 = mem8[a0 + 1]
					if t0:32 == 'o' then
						t0:32 = mem8[a0 + 2]
						if t0:32 == 'r' then
							t0:32 = mem8[a0 + 3]
							if t0:32 == 0 then
								t0 = ins
								t0 += x86_enc.XI_OPS
								t1 = t0
								t1 += x86_enc.XO_SIZE
								a0:32 = mem8[t0 + x86_enc.XO_KIND]
								a1:32 = mem8[t1 + x86_enc.XO_KIND]
								if a0 == x86_enc.XOP_REG then
									if a1 == x86_enc.XOP_REG then
										a0 = smem8[t0 + x86_enc.XO_RCLS]
										a1 = smem8[t1 + x86_enc.XO_RCLS]
										if a0 == a1 then
											t0:32 = mem8[t0 + x86_enc.XO_RNUM]
											t1:32 = mem8[t1 + x86_enc.XO_RNUM]
											if t0 == t1 then
												if a0 == x86_enc.XR_GP32 then
													r0 = 0
													goto .cux_done
												end
												if a0 == x86_enc.XR_GP64 then
													r0 = 0
													goto .cux_done
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
			idx = 0
			acc = 0
			// One-operand MUL also consumes the accumulator, even if it is
			// not named as an operand (e.g. umulh with a factor in RAX).
			if nops == 1 then
				a0 = mem64[ins + x86_enc.XI_MNEM]
				t0:32 = mem8[a0]
				if t0:32 == 'm' then
					addr.near @a1, advise.m_mul
					invoke sys.streq
					if r0 ~= 0 then
						acc = mem64[cst + advise.CS_UNSP_GP]
						acc &= 1
					end
				end
			end
			// Skip op0 ONLY when op0 is XOP_REG and the instruction is pure write-only on op0
			if nops >=s 1 then
				t1 = ins
				t1 += x86_enc.XI_OPS
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					a2 = mem64[ins + x86_enc.XI_MNEM]
					if a2 ~= 0 then
						// Fast path: mov / lea (~50%+ of write-only x86 ops)
						t0:32 = mem8[a2]
						if t0:32 == 'm' then
							t1:32 = mem8[a2 + 1]
							if t1:32 == 'o' then
								t1:32 = mem8[a2 + 2]
								if t1:32 == 'v' then
									t1:32 = mem8[a2 + 3]
									if t1:32 == 0 then
										idx = 1
										goto .cux_op_lp
									end
								end
							end
						elseif t0:32 == 'l' then
							t1:32 = mem8[a2 + 1]
							if t1:32 == 'e' then
								t1:32 = mem8[a2 + 2]
								if t1:32 == 'a' then
									t1:32 = mem8[a2 + 3]
									if t1:32 == 0 then
										idx = 1
										goto .cux_op_lp
									end
								end
							end
						elseif t0:32 == 's' then
							t0:32 = mem8[a2 + 1]
							if t0:32 == 'e' then
								t0:32 = mem8[a2 + 2]
								if t0:32 == 't' then
									idx = 1
									goto .cux_op_lp
								end
							end
						end
						// 3-operand imul dst, src, imm is write-only on dst
						if nops == 3 then
							t0:32 = mem8[a2]
							if t0:32 == 'i' then
								a0 = a2
								addr.near @a1, d_xm_imul
								invoke sys.streq
								if r0 ~= 0 then
									idx = 1
									goto .cux_op_lp
								end
								a2 = mem64[ins + x86_enc.XI_MNEM]
							end
						end
						// Check pure write-only op0 table (with first-byte rejection before compare loop)
						addr.near @a0, d_cx_wo0_tbl
						.cux_wo_lp:
						a1 = mem64[a0]
						if a1 == 0 then
							goto .cux_op_lp
						end
						addr.near @t0, d_cx_wo0_tbl
						a1 += t0
						t0:32 = mem8[a1]
						t1:32 = mem8[a2]
						if t0:32 == t1:32 then
							a3 = a2
							.cux_wo_eq:
							a1 += 1
							a3 += 1
							t0:32 = mem8[a1]
							t1:32 = mem8[a3]
							if t0:32 == t1:32 then
								if t0:32 == 0 then
									idx = 1
									goto .cux_op_lp
								end
								goto .cux_wo_eq
							end
						end
						a0 += 8
						goto .cux_wo_lp
					end
				end
			end
			.cux_op_lp:
			while idx <s nops do
				t0 = x86_enc.XO_SIZE
				t1 = idx
				t1 *= t0
				t1 += ins
				t1 += x86_enc.XI_OPS
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					a0 = smem8[t1 + x86_enc.XO_RCLS]
					a1:32 = mem8[t1 + x86_enc.XO_RNUM]
					invoke advise.x86_reg_bit
					t0 = mem64[cst + advise.CS_UNSP_GP]
					t0 &= r0
					if t0 ~= 0 then
						acc |= r0
					end
				elseif t0 == x86_enc.XOP_MEM then
					mem64[stack + frame.op_ptr] = t1
					a0 = mem64[t1 + x86_enc.XO_BASE_CLS]
					a1 = mem64[t1 + x86_enc.XO_BASE_NUM]
					invoke advise.x86_reg_bit
					t0 = mem64[cst + advise.CS_UNSP_GP]
					t0 &= r0
					if t0 ~= 0 then
						acc |= r0
					end
					t1 = mem64[stack + frame.op_ptr]
					a0:32 = mem8[t1 + x86_enc.XO_IDX_CLS]
					if a0 ~= 0 then
						a1:32 = mem8[t1 + x86_enc.XO_IDX_NUM]
						invoke advise.x86_reg_bit
						t0 = mem64[cst + advise.CS_UNSP_GP]
						t0 &= r0
						if t0 ~= 0 then
							acc |= r0
						end
					end
				end
				idx += 1
			end
			// Only compiler-generated, full-width, balanced saves can move
			// an unspecified value without consuming it. A raw push is a read.
			if acc == 0 then
				goto .cux_read
			end
			t0 = mem64[stack + frame.stmt]
			t0:32 = mem16[t0 + sapphire.SN_SUGAR]
			if t0 ~= 1 then
				goto .cux_read
			end
			a0 = mem64[ins + x86_enc.XI_MNEM]
			addr.near @a1, advise.xm_push
			invoke sys.streq
			if r0 ~= 0 then
				t0:32 = mem8[ins + x86_enc.XI_OPS + x86_enc.XO_KIND]
				t1 = smem8[ins + x86_enc.XI_OPS + x86_enc.XO_RCLS]
				if t0 == x86_enc.XOP_REG then
					if t1 == x86_enc.XR_GP64 then
						t0 = mem32[cst + advise.CS_TEMP_UNSP]
						t0 |= acc
						mem32[cst + advise.CS_TEMP_UNSP] = t0:32
						acc = 0
					end
				end
			end
			.cux_read:
			r0 = acc
			.cux_done:
		end
		ret
	end

align 4
// apply_callee_state(arg0=state, arg1=contract) -> ret0=missing input GP, ret1=missing input vectors
apply_callee_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let cst @ abi.s0, ct @ abi.s1, miss_gp @ abi.s2, miss_vec @ abi.s3
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cst = a0
			ct = a1
			t0 = mem64[ct + sapphire.CT_IN_MASK]
			t1 = mem64[cst + advise.CS_VAL_GP]
			t1 = ~t1
			miss_gp = t0
			miss_gp &= t1

			t0 = mem64[ct + sapphire.CT_IN_VEC]
			t1 = mem64[cst + advise.CS_VAL_VEC]
			t1 = ~t1
			miss_vec = t0
			miss_vec &= t1

			a1 = mem64[ct + sapphire.CT_CLOB_MASK]
			t0 = mem64[ct + sapphire.CT_OUT_MASK]
			t0 = ~t0
			a1 &= t0
			a2 = mem64[ct + sapphire.CT_CLOB_VEC]
			t0 = mem64[ct + sapphire.CT_OUT_VEC]
			t0 = ~t0
			a2 &= t0
			a0 = cst
			invoke cstate_clobber

			a0 = cst
			a1 = mem64[ct + sapphire.CT_OUT_MASK]
			a2 = mem64[ct + sapphire.CT_OUT_VEC]
			invoke cstate_define

			a0 = cst
			a1 = mem64[ct + sapphire.CT_OUT_MASK]
			invoke cstate_clear_reg_sym

			r0 = miss_gp
			r1 = miss_vec
		end
		ret
	end

align 4
// cstate_merge(arg0=dst, arg1=src) -> ret0=changed(1/0), ret1=stack_conflict(1/0)
cstate_merge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, src @ abi.s1, changed @ abi.s2
		let old_ns @ abi.s3, out_ns @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_ns: u64, d_slots: u64, s_slots: u64), align 16
			dst = a0
			src = a1
			t0 = mem64[dst + advise.CS_VISITED]
			t1 = mem64[src + advise.CS_VISITED]
			if t0 ~= t1 then
				invoke cstate_copy
				r0 = 1
				r1 = 0
				goto .csm_done
			end
			t0 = mem64[dst + advise.CS_SDEPTH]
			t1 = mem64[src + advise.CS_SDEPTH]
			if t0 ~= t1 then
				r0 = 0
				r1 = 1
				goto .csm_done
			end
			changed = 0
			// Branchless bitmask merge across all 9 GP/Vec/Flags/Unsp masks (0 branch mispredicts)
			a3 = 0
			t0 = mem64[dst + advise.CS_MREGS]
			t1 = mem64[src + advise.CS_MREGS]
			a2 = t0
			a2 |= t1
			mem64[dst + advise.CS_MREGS] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_MVECS]
			t1 = mem64[src + advise.CS_MVECS]
			a2 = t0
			a2 |= t1
			mem64[dst + advise.CS_MVECS] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_MFLAGS]
			t1 = mem64[src + advise.CS_MFLAGS]
			a2 = t0
			a2 |= t1
			mem64[dst + advise.CS_MFLAGS] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_VAL_GP]
			t1 = mem64[src + advise.CS_VAL_GP]
			a2 = t0
			a2 &= t1
			mem64[dst + advise.CS_VAL_GP] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_PRES_GP]
			t1 = mem64[src + advise.CS_PRES_GP]
			a2 = t0
			a2 &= t1
			mem64[dst + advise.CS_PRES_GP] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_VAL_VEC]
			t1 = mem64[src + advise.CS_VAL_VEC]
			a2 = t0
			a2 &= t1
			mem64[dst + advise.CS_VAL_VEC] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_PRES_VEC]
			t1 = mem64[src + advise.CS_PRES_VEC]
			a2 = t0
			a2 &= t1
			mem64[dst + advise.CS_PRES_VEC] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_UNSP_GP]
			t1 = mem64[src + advise.CS_UNSP_GP]
			a2 = t0
			a2 |= t1
			mem64[dst + advise.CS_UNSP_GP] = a2
			a2 ~= t0
			a3 |= a2
			t0 = mem64[dst + advise.CS_UNSP_VEC]
			t1 = mem64[src + advise.CS_UNSP_VEC]
			a2 = t0
			a2 |= t1
			mem64[dst + advise.CS_UNSP_VEC] = a2
			a2 ~= t0
			a3 |= a2
			if a3 ~= 0 then
				changed = 1
			end
			t0 = mem32[dst + advise.CS_TEMP_UNSP]
			t1 = mem32[src + advise.CS_TEMP_UNSP]
			t1 |= t0
			if t1 ~= t0 then
				mem32[dst + advise.CS_TEMP_UNSP] = t1:32
				changed = 1
			end
			// Intersect dst->slots with src->slots
			old_ns = mem32[dst + advise.CS_NSLOTS]
			if old_ns ~= 0 then
				t0 = mem32[src + advise.CS_NSLOTS]
				if t0 == 0 then
					mem32[dst + advise.CS_NSLOTS] = t0:32
					changed = 1
				else
					mem64[stack + frame.src_ns] = t0
					t0 = dst
					t0 += advise.CS_SLOTS
					mem64[stack + frame.d_slots] = t0
					t0 = src
					t0 += advise.CS_SLOTS
					mem64[stack + frame.s_slots] = t0
					out_ns = 0
					a0 = 0              // i
					while a0 <s old_ns do
						t0 = a0
						t0 <<= 4
						t1 = mem64[stack + frame.d_slots]
						t0 += t1
						a2 = mem64[t0]          // off_i
						a3 = mem64[t0 + 8]      // reg_i
						a1 = 0                  // j
						a4 = mem64[stack + frame.src_ns]
						while a1 <s a4 do
							t0 = a1
							t0 <<= 4
							t1 = mem64[stack + frame.s_slots]
							t0 += t1
							a5 = mem64[t0]
							if a5 == a2 then
								a5 = mem64[t0 + 8]
								if a5 == a3 then
									t0 = out_ns
									t0 <<= 4
									t1 = mem64[stack + frame.d_slots]
									t0 += t1
									mem64[t0] = a2
									mem64[t0 + 8] = a3
									out_ns += 1
									goto .csm_inx
								end
							end
							a1 += 1
						end
						.csm_inx:
						a0 += 1
					end
					mem32[dst + advise.CS_NSLOTS] = out_ns:32
					if out_ns ~= old_ns then
						changed = 1
					end
				end
			end
			// Intersect CS_REG_SYM[0..31] (4-wide zero-skip)
			a2 = dst
			a2 += advise.CS_REG_SYM
			a3 = src
			a3 += advise.CS_REG_SYM
			a0 = 8
			while a0 ~= 0 do
				a4 = mem64[a2]
				t0 = mem64[a2 + 8]
				a4 |= t0
				t0 = mem64[a2 + 16]
				a4 |= t0
				t0 = mem64[a2 + 24]
				a4 |= t0
				if a4 ~= 0 then
					a1 = 0
					while a1 <s 32 do
						t0 = mem64[a2 + a1]
						if t0 ~= 0 then
							t1 = mem64[a3 + a1]
							if t0 ~= t1 then
								t0 = 0
								mem64[a2 + a1] = t0
								changed = 1
							end
						end
						a1 += 8
					end
				end
				a2 += 32
				a3 += 32
				a0 -= 1
			end
			r0 = changed
			r1 = 0
			.csm_done:
		end
		ret
	end

align 4
// _cstr_contains(arg0=haystack, arg1=needle) -> ret0=1 if needle occurs in haystack
_cstr_contains:
	do
		let hay @ abi.arg0, ndl @ abi.arg1, p @ abi.arg2, q @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if hay == 0 then
			r0 = 0
			ret
		end
		if ndl == 0 then
			r0 = 0
			ret
		end
		t0:32 = mem8[ndl]
		if t0 == 0 then
			r0 = 1
			ret
		end
		.cc_outer:
		t0:32 = mem8[hay]
		if t0 == 0 then
			r0 = 0
			ret
		end
		p = hay
		q = ndl
		.cc_inner:
		t1:32 = mem8[q]
		if t1 == 0 then
			r0 = 1
			ret
		end
		t0:32 = mem8[p]
		if t0 ~= t1 then
			hay += 1
			goto .cc_outer
		end
		p += 1
		q += 1
		goto .cc_inner
	end

align 4
// _enrich_budget_detail(arg0=detail_cstr, arg1=Artifact*) -> ret0=detail_cstr
_enrich_budget_detail:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let det @ abi.s0, af @ abi.s1, plan @ abi.s2, mn @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			det = a0
			af = a1
			if det == 0 then
				r0 = 0
				goto .ebd_done
			end
			if af == 0 then
				r0 = det
				goto .ebd_done
			end
			a0 = det
			addr.near @a1, d_s_art_spills
			invoke _cstr_contains
			if r0 == 0 then
				a0 = det
				addr.near @a1, d_s_ct_vsm2
				invoke _cstr_contains
				if r0 == 0 then
					r0 = det
					goto .ebd_done
				end
			end
			plan = mem64[af + AF_PLAN_PTR]
			mn = mem64[af + AF_FIRST_SPILL_MNEM]
			if plan == 0 then
				if mn == 0 then
					r0 = det
					goto .ebd_done
				end
			end
			invoke advise.sb_begin
			sb = r0
			a0 = det
			invoke advise.sb_cstr
			addr.near @a0, d_s_bd_live
			invoke advise.sb_cstr
			if plan ~= 0 then
				a0:32 = mem16[plan + ir_builder.IrPlannedCost.max_live_gp]
			else
				a0 = 0
			end
			invoke advise.sb_u64
			addr.near @a0, d_s_bd_fp
			invoke advise.sb_cstr
			if plan ~= 0 then
				a0:32 = mem16[plan + ir_builder.IrPlannedCost.max_live_fp]
			else
				a0 = 0
			end
			invoke advise.sb_u64
			addr.near @a0, d_s_bd_vec
			invoke advise.sb_cstr
			if plan ~= 0 then
				a0:32 = mem16[plan + ir_builder.IrPlannedCost.max_live_vec]
			else
				a0 = 0
			end
			invoke advise.sb_u64
			addr.near @a0, d_s_bd_rsn
			invoke advise.sb_cstr
			if plan ~= 0 then
				a0:32 = mem32[plan + ir_builder.IrPlannedCost.spill_reason]
			else
				a0 = 0
			end
			invoke spill_reason_name
			a0 := r0
			invoke advise.sb_cstr
			if plan ~= 0 then
				t0 = mem64[plan + ir_builder.IrPlannedCost.spill_file]
				t1 = mem64[plan + ir_builder.IrPlannedCost.spill_op]
				if t0 ~= 0 then
					addr.near @a0, d_s_bd_src
					invoke advise.sb_cstr
					a0 = mem64[plan + ir_builder.IrPlannedCost.spill_file]
					invoke advise.sb_cstr
					a0 = ':'
					invoke advise.sb_ch
					a0:32 = mem32[plan + ir_builder.IrPlannedCost.spill_line]
					invoke advise.sb_u64
					t1 = mem64[plan + ir_builder.IrPlannedCost.spill_op]
					if t1 ~= 0 then
						a0 = ' '
						invoke advise.sb_ch
						a0 = mem64[plan + ir_builder.IrPlannedCost.spill_op]
						invoke advise.sb_cstr
					end
				elseif t1 ~= 0 then
					addr.near @a0, d_s_bd_src
					invoke advise.sb_cstr
					a0 = mem64[plan + ir_builder.IrPlannedCost.spill_op]
					invoke advise.sb_cstr
				end
			end
			if mn ~= 0 then
				addr.near @a0, d_s_bd_insn
				invoke advise.sb_cstr
				a0 = mn
				invoke advise.sb_cstr
				addr.near @a0, d_s_bd_at
				invoke advise.sb_cstr
				a0 = mem64[af + AF_FIRST_SPILL_OFF]
				invoke advise.sb_u64
			end
			a0 = ']'
			invoke advise.sb_ch
			a0 = sb
			invoke advise.sb_end
			.ebd_done:
		end
		ret
	end

align 4
// print_contract_line(arg0=PrintContractLineArgs*)
print_contract_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let args @ abi.s0, ctx @ abi.s1, status @ abi.s2, st_code @ abi.s3, flgs @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			args = a0
			ctx = mem64[args + PCLA_CTX]
			status = mem64[args + PCLA_STATUS]
			st_code = 0
			addr.near @t0, s_st_prov
			if status == t0 then
				t1 = mem64[ctx + advise.AC_CT_PROVEN]
				t1 += 1
				mem64[ctx + advise.AC_CT_PROVEN] = t1
				st_code = 0
			else
				addr.near @t0, s_st_viol
				if status == t0 then
					t1 = mem64[ctx + advise.AC_CT_VIOL]
					t1 += 1
					mem64[ctx + advise.AC_CT_VIOL] = t1
					st_code = 1
					t0 = mem64[state + sapphire.ST_QUERY_LINE]
					t1 = -3
					if t0 == t1 then
						a0 = mem64[args + PCLA_DETAIL]
						a1 = mem64[state + sapphire.ST_QUERY_OUT]
						invoke _enrich_budget_detail
						mem64[args + PCLA_DETAIL] = r0
					end
				else
					addr.near @t0, s_st_unpr
					if status == t0 then
						t1 = mem64[ctx + advise.AC_CT_UNPROV]
						t1 += 1
						mem64[ctx + advise.AC_CT_UNPROV] = t1
						st_code = 2
					end
				end
			end
			flgs = mem64[state + sapphire.ST_ADV_FLAGS]
			if st_code == 0 then
				t0 = flgs
				t0 &= sapphire.ADVF_CONTRACTS
				if t0 == 0 then
					goto .pcl_done
				end
				movi @t1, sapphire.ADVF_FAILURES_ONLY
				t0 = flgs
				t0 &= t1
				if t0 ~= 0 then
					goto .pcl_done
				end
			else
				t0 = flgs
				t0 &= sapphire.ADVF_CONTRACTS
				if t0 == 0 then
					movi @t1, sapphire.ADVF_JSON
					t0 = flgs
					t0 &= t1
					if t0 == 0 then
						goto .pcl_done
					end
					t0 = flgs
					t0 &= sapphire.ADVF_STRICT
					if t0 == 0 then
						goto .pcl_done
					end
				end
			end
			movi @t1, sapphire.ADVF_JSON
			t0 = flgs
			t0 &= t1
			if t0 ~= 0 then
				// Record structured contract item for JSON emission (unbounded doubling array)
				a1 = mem64[ctx + advise.AC_CT_LEN]
				a2 = mem64[ctx + advise.AC_CT_CAP]
				if a1 >=u a2 then
					if a2 == 0 then
						a2 = 32
					else
						a2 <<= 1
					end
					a0 = a2
					a0 <<= 7
					mem64[ctx + advise.AC_CT_CAP] = a2
					invoke sys.alloc
					a1 = mem64[ctx + advise.AC_CT_ITEMS]
					a2 = mem64[ctx + advise.AC_CT_LEN]
					a2 <<= 7
					a3 = r0
					t0 = 0
					while t0 <u a2 do
						t1 = mem64[a1 + t0]
						mem64[a3 + t0] = t1
						t0 += 8
					end
					mem64[ctx + advise.AC_CT_ITEMS] = r0
				end
				a1 = mem64[ctx + advise.AC_CT_LEN]
				t0 = a1
				t0 <<= 7
				a2 = mem64[ctx + advise.AC_CT_ITEMS]
				a2 += t0
				mem64[a2 + advise.CTI_STATUS] = st_code
				t0 = mem64[args + PCLA_MOD]
				mem64[a2 + advise.CTI_MOD] = t0
				t0 = mem64[args + PCLA_SYM]
				mem64[a2 + advise.CTI_SYM] = t0
				t0 = mem64[args + PCLA_FILE]
				mem64[a2 + advise.CTI_FILE] = t0
				t0 = mem64[args + PCLA_LINE]
				mem64[a2 + advise.CTI_LINE] = t0
				t0 = mem64[args + PCLA_DETAIL]
				mem64[a2 + advise.CTI_DETAIL] = t0
				t0 = mem64[args + PCLA_CAUSE_FILE]
				mem64[a2 + advise.CTI_CAUSE_FILE] = t0
				t0 = mem64[args + PCLA_CAUSE_LINE]
				mem64[a2 + advise.CTI_CAUSE_LINE] = t0
				t0 = mem64[args + PCLA_CAUSE_SYM]
				mem64[a2 + advise.CTI_CAUSE_SYM] = t0
				t0 = mem64[args + PCLA_ACT_CLOB]
				mem64[a2 + advise.CTI_ACT_CLOB] = t0
				t0 = mem64[args + PCLA_PEAK_STACK]
				mem64[a2 + advise.CTI_PEAK_STACK] = t0
				t0 = mem64[args + PCLA_STACK_NET]
				mem64[a2 + advise.CTI_STACK_NET] = t0
				t0 = mem64[args + PCLA_HAS_STATS]
				mem64[a2 + advise.CTI_HAS_STATS] = t0
				t0 = mem64[args + PCLA_REPAIR]
				mem64[a2 + advise.CTI_REPAIR] = t0
				a1 += 1
				mem64[ctx + advise.AC_CT_LEN] = a1
				goto .pcl_done
			end
			t0 = mem64[ctx + advise.AC_CT_HDR]
			if t0 == 0 then
				t0 = 1
				mem64[ctx + advise.AC_CT_HDR] = t0
				addr.near @a0, d_s_ct_hdr
				invoke sys.out_cstr
			end
			a0 = status
			invoke sys.out_cstr
			a0 = mem64[args + PCLA_MOD]
			invoke sys.out_cstr
			a0 = '.'
			invoke sys.out_push_byte
			a0 = mem64[args + PCLA_SYM]
			invoke sys.out_cstr
			addr.near @a0, d_s_lp
			invoke sys.out_cstr
			a0 = mem64[args + PCLA_FILE]
			invoke sys.out_cstr
			a0 = ':'
			invoke sys.out_push_byte
			a0 = mem64[args + PCLA_LINE]
			invoke sys.out_dec
			addr.near @a0, d_s_rp_em
			invoke sys.out_cstr
			a0 = mem64[args + PCLA_DETAIL]
			invoke sys.out_cstr
			a0 = 10
			invoke sys.out_push_byte
			.pcl_done:
		end
		ret
	end

d_s_ct_hdr: byte "# Sapphire Contract Verification\n", 0
d_s_artifact: byte "artifact contract violated: ", 0
d_s_art_calls: byte " calls none", 0
d_s_art_syscalls: byte " syscalls none", 0
d_s_art_allocs: byte " allocations none", 0
d_s_art_spills: byte " spills budget", 0
d_s_bd_live: byte " [live=gp:", 0
d_s_bd_fp:   byte "/fp:", 0
d_s_bd_vec:  byte "/vec:", 0
d_s_bd_rsn:  byte " reason=", 0
d_s_bd_src:  byte " source=", 0
d_s_bd_insn: byte " insn=", 0
d_s_bd_at:   byte " @ +", 0
s_st_prov:  byte "[PROVEN  ] ", 0
s_st_viol:  byte "[VIOLATED] ", 0
s_st_unpr:  byte "[UNPROVEN] ", 0
d_s_lp:     byte " (", 0
d_s_rp_em:  byte ") ", 0xe2, 0x80, 0x94, " ", 0

align 4
// verify_cb_store(arg0=CbFieldRec*, arg1=reg_sym_val) -> ret0=0(ok) / 1(violated) / 2(unproven)
verify_cb_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0
		let cbf @ abi.s0, sval @ abi.s1, cb_ct @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			cbf = a0
			sval = a1
			if sval == 1 then
				r0 = 0
				goto .vcs_done
			end
			if sval == 0 then
				r0 = 2
				goto .vcs_done
			end
			a0 = cbf
			invoke resolve_cb_field_contract
			if r0 == 0 then
				r0 = 2
				goto .vcs_done
			end
			cb_ct = r0
			a0 = sval
			a0 -= 2
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= 0 then
				r0 = 2
				goto .vcs_done
			end
			a1 = mem64[r0 + sapphire.SM_NAME]
			a0 = mem64[r0 + sapphire.SM_MOD]
			invoke find_contract_for_sym
			if r0 == 0 then
				r0 = 2
				goto .vcs_done
			end
			a0 := r0
			a1 = cb_ct
			invoke contract_satisfies_callback
			if r0 == 0 then
				r0 = 1
			else
				r0 = 0
			end
			.vcs_done:
		end
		ret
	end

align 4
// verify_data_item_against_cb(arg0=stmt, arg1=expr, arg2=cb_ct) -> ret0=0(ok)/1(viol)/2(unproven)
// Deferred contract in src/ (calls uncontracted advise.resolve_expr_to_label_sym, advise.eval_pure_i64)
verify_data_item_against_cb:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0
		let stmt @ abi.s0, expr @ abi.s1, cb_ct @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			stmt = a0
			expr = a1
			cb_ct = a2
			if cb_ct == 0 then
				r0 = 2
				goto .vdi_done
			end
			invoke advise.resolve_expr_to_label_sym
			if r0 >=s 0 then
				a0 := r0
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 ~= 0 then
					r0 = 2
					goto .vdi_done
				end
				a1 = mem64[r0 + sapphire.SM_NAME]
				a0 = mem64[r0 + sapphire.SM_MOD]
				invoke find_contract_for_sym
				if r0 == 0 then
					r0 = 2
					goto .vdi_done
				end
				a0 := r0
				a1 = cb_ct
				invoke contract_satisfies_callback
				if r0 == 0 then
					r0 = 1
				else
					r0 = 0
				end
				goto .vdi_done
			end
			a0 = stmt
			a1 = expr
			invoke advise.eval_pure_i64
			if r1 == 0 then
				r0 = 2
			elseif r0 ~= 0 then
				r0 = 2
			else
				r0 = 0
			end
			.vdi_done:
		end
		ret
	end

align 4
// find_cb_field_at_off(arg0=mod_idx, arg1=sname, arg2=off) -> ret0=CbFieldRec* or 0
find_cb_field_at_off:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let mod_idx @ abi.s0, sname @ abi.s1, off @ abi.s2
		let arr @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(len: u64, rec: u64), align 16
			mod_idx = a0
			sname = a1
			off = a2
			arr = mem64[state + sapphire.ST_CB_FIELDS]
			t0 = mem64[state + sapphire.ST_CB_FIELD_LEN]
			mem64[stack + frame.len] = t0
			r0 = 0
			if arr ~= 0 then
				idx = 0
				.wlp_4:
				t0 = mem64[stack + frame.len]
				if idx >=s t0 then
					r0 = 0
					goto .fco_done
				end
				t0 = sapphire.CBF_SIZE
				t1 = idx
				t1 *= t0
				t1 += arr
				t0 = mem64[t1 + sapphire.CBF_MOD]
				if t0 == mod_idx then
					t0 = mem64[t1 + sapphire.CBF_OFF]
					if t0 == off then
						mem64[stack + frame.rec] = t1
						a0 = mem64[t1 + sapphire.CBF_SNAME]
						a1 = sname
						invoke sys.streq
						if r0 ~= 0 then
							r0 = mem64[stack + frame.rec]
							goto .fco_done
						end
					end
				end
				idx += 1
				goto .wlp_4
			end
			.fco_done:
		end
		ret
	end

align 4
// cc_push_finding(arg0=PushFindingArgs*)
// Tail-calls advise.push_finding_rec(pfa->ctx, &pfa->rule).
cc_push_finding:
	do
		let pfa @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1
		a1 = pfa
		a1 += 8
		a0 = mem64[pfa + PFA_CTX]
		tail_invoke advise.push_finding_rec
	end

align 4
// check_callback_vtables(arg0=AdviseCtx*)
// Verifies static vtable labels (`// advise:vtable [mod.]StructName`) and
// callback-annotated data statements (`// advise:callback [mod.]cb_contract`).
// Deferred contract in src/ (calls uncontracted advise.*).
check_callback_vtables:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, sidx @ abi.s1, st @ abi.s2, status @ abi.s3, cur @ abi.s4
		t0 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
		if t0 == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stmt_len: u64, smod: u64, sname: u64, boff: u64, chk_cnt: u64, dst: u64, esz: u64, items: u64, icnt: u64, iidx: u64, cb_ct: u64, rep_mod: u64, rep_sym: u64, buf1: u8[128], buf2: u8[128], pcla: u8[120], pfa: u8[72]), align 16
			ctx = a0
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[stack + frame.stmt_len] = t0
			sidx = 0
			.wlp_5:
			t0 = mem64[stack + frame.stmt_len]
			if sidx >=s t0 then
				goto .ccv_done
			end
			a0 = sidx
			invoke core.stmt_ptr
			st = r0
			t0:32 = mem32[st + sapphire.SN_KIND]
			if t0 == sapphire.STMT_LABEL then
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				addr.near @a2, d_s_adv_vt_kw
				a3 = 13
				invoke find_adv_annot_at
				if r0 == 0 then
					goto .ccv_nx
				end
				a0 := r0
				a1 = mem64[st + sapphire.SN_MOD]
				addr_stack @a2, frame.buf1
				addr_stack @a3, frame.buf2
				invoke parse_mod_sym_from_text
				if r0 <s 0 then
					goto .ccv_nx
				end
				mem64[stack + frame.smod] = r0
				mem64[stack + frame.sname] = r1
				cur = sidx
				cur += 1
				t0 = 0
				mem64[stack + frame.boff] = t0
				status = 0
				mem64[stack + frame.chk_cnt] = t0
				.wlp_6:
				t0 = mem64[stack + frame.stmt_len]
				if cur >=s t0 then
					goto .ccv_vt_rep
				end
				a0 = cur
				invoke core.stmt_ptr
				t0:32 = mem32[r0 + sapphire.SN_KIND]
				if t0 ~= sapphire.STMT_DATA then
					goto .ccv_vt_rep
				end
				mem64[stack + frame.dst] = r0
				t0 = mem64[r0 + sapphire.SN_ARG1]
				mem64[stack + frame.esz] = t0
				t0 = mem64[r0 + sapphire.SN_ARG2]
				mem64[stack + frame.items] = t0
				t0 = mem64[r0 + sapphire.SN_ARG3]
				mem64[stack + frame.icnt] = t0
				t0 = 0
				mem64[stack + frame.iidx] = t0
				.wlp_7:
				t0 = mem64[stack + frame.iidx]
				t1 = mem64[stack + frame.icnt]
				if t0 >=s t1 then
					goto .ccv_vt_dnx
				end
				a0 = mem64[stack + frame.smod]
				a1 = mem64[stack + frame.sname]
				a2 = mem64[stack + frame.boff]
				invoke find_cb_field_at_off
				if r0 ~= 0 then
					t0 = mem64[stack + frame.chk_cnt]
					t0 += 1
					mem64[stack + frame.chk_cnt] = t0
					a0 := r0
					invoke resolve_cb_field_contract
					a2 = r0
					t0 = mem64[stack + frame.iidx]
					t1 = sapphire.DI_SIZE
					t0 *= t1
					t1 = mem64[stack + frame.items]
					t0 += t1
					t1 = mem64[t0 + sapphire.DI_KIND]
					if t1 ~= 0 then
						if status ~= 1 then
							status = 2
						end
					else
						a0 = mem64[stack + frame.dst]
						a1 = mem64[t0 + sapphire.DI_PTR]
						invoke verify_data_item_against_cb
						if r0 == 1 then
							status = 1
						elseif r0 ~= 0 then
							if status ~= 1 then
								status = 2
							end
						end
					end
				end
				t0 = mem64[stack + frame.boff]
				t1 = mem64[stack + frame.esz]
				t0 += t1
				mem64[stack + frame.boff] = t0
				t0 = mem64[stack + frame.iidx]
				t0 += 1
				mem64[stack + frame.iidx] = t0
				goto .wlp_7
				.ccv_vt_dnx:
				cur += 1
				goto .wlp_6
				.ccv_vt_rep:
				t0 = mem64[stack + frame.chk_cnt]
				if t0 == 0 then
					status = 2
				end
				a0 = mem64[st + sapphire.SN_ARG1]
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_NAME]
				mem64[stack + frame.rep_sym] = t0
				a0 = mem64[st + sapphire.SN_MOD]
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_NAME]
				mem64[stack + frame.rep_mod] = t0
				goto .ccv_emit
			elseif t0 == sapphire.STMT_DATA then
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				addr.near @a2, d_s_adv_cb_kw
				a3 = 15
				invoke find_adv_annot_at
				if r0 == 0 then
					goto .ccv_nx
				end
				a0 := r0
				a1 = mem64[st + sapphire.SN_MOD]
				addr_stack @a2, frame.buf1
				addr_stack @a3, frame.buf2
				invoke parse_mod_sym_from_text
				if r0 <s 0 then
					goto .ccv_nx
				end
				a0 := r0
				a1 := r1
				invoke find_contract_for_sym
				mem64[stack + frame.cb_ct] = r0
				t0 = mem64[st + sapphire.SN_ARG2]
				mem64[stack + frame.items] = t0
				t0 = mem64[st + sapphire.SN_ARG3]
				mem64[stack + frame.icnt] = t0
				status = 0
				cur = 0
				.wlp_8:
				t0 = mem64[stack + frame.icnt]
				if cur >=s t0 then
					goto .ccv_cd_rep
				end
				t0 = sapphire.DI_SIZE
				t1 = cur
				t1 *= t0
				t0 = mem64[stack + frame.items]
				t1 += t0
				t0 = mem64[t1 + sapphire.DI_KIND]
				if t0 ~= 0 then
					if status ~= 1 then
						status = 2
					end
				else
					a0 = st
					a1 = mem64[t1 + sapphire.DI_PTR]
					a2 = mem64[stack + frame.cb_ct]
					invoke verify_data_item_against_cb
					if r0 == 1 then
						status = 1
					elseif r0 ~= 0 then
						if status ~= 1 then
							status = 2
						end
					end
				end
				cur += 1
				goto .wlp_8
				.ccv_cd_rep:
				a0 = mem64[st + sapphire.SN_MOD]
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_NAME]
				mem64[stack + frame.rep_mod] = t0
				addr.near @t0, d_s_cb_data_nm
				mem64[stack + frame.rep_sym] = t0
				.ccv_emit:
				// Emit print_contract_line & finding according to status (0=ok, 1=viol, 2=unp)
				t0 = 0
				mem64[stack + frame.pcla + PCLA_CAUSE_FILE] = t0
				mem64[stack + frame.pcla + PCLA_CAUSE_LINE] = t0
				mem64[stack + frame.pcla + PCLA_CAUSE_SYM] = t0
				mem64[stack + frame.pcla + PCLA_ACT_CLOB] = t0
				mem64[stack + frame.pcla + PCLA_PEAK_STACK] = t0
				mem64[stack + frame.pcla + PCLA_STACK_NET] = t0
				mem64[stack + frame.pcla + PCLA_HAS_STATS] = t0
				mem64[stack + frame.pcla + PCLA_REPAIR] = t0
				mem64[stack + frame.pcla + PCLA_CTX] = ctx
				t0 = mem64[stack + frame.rep_mod]
				mem64[stack + frame.pcla + PCLA_MOD] = t0
				t0 = mem64[stack + frame.rep_sym]
				mem64[stack + frame.pcla + PCLA_SYM] = t0
				t0 = mem64[st + sapphire.SN_FILE]
				mem64[stack + frame.pcla + PCLA_FILE] = t0
				t0 = mem64[st + sapphire.SN_LINE]
				mem64[stack + frame.pcla + PCLA_LINE] = t0
				if status == 0 then
					addr.near @t0, s_st_prov
					mem64[stack + frame.pcla + PCLA_STATUS] = t0
					addr.near @t0, d_s_cb_vt_ok
					mem64[stack + frame.pcla + PCLA_DETAIL] = t0
					addr_stack @a0, frame.pcla
					invoke print_contract_line
				elseif status == 1 then
					addr.near @t0, s_st_viol
					mem64[stack + frame.pcla + PCLA_STATUS] = t0
					addr.near @t0, d_s_cb_vt_viol
					mem64[stack + frame.pcla + PCLA_DETAIL] = t0
					addr_stack @a0, frame.pcla
					invoke print_contract_line
					addr.near @a0, d_r_cviol
					invoke advise.is_rule_hidden
					if r0 == 0 then
						mem64[stack + frame.pfa + PFA_CTX] = ctx
						addr.near @t0, d_r_cviol
						mem64[stack + frame.pfa + PFA_RULE] = t0
						t0 = mem64[st + sapphire.SN_FILE]
						mem64[stack + frame.pfa + PFA_FILE] = t0
						t0 = mem64[st + sapphire.SN_LINE]
						mem64[stack + frame.pfa + PFA_LINE] = t0
						addr.near @t0, d_s_cb_vt_viol
						mem64[stack + frame.pfa + PFA_MSG] = t0
						mem64[stack + frame.pfa + PFA_ACT] = t0
						mem64[stack + frame.pfa + PFA_CAN] = t0
						mem64[stack + frame.pfa + PFA_EVS] = t0
						addr.near @t0, d_s_cv_cs
						mem64[stack + frame.pfa + PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke cc_push_finding
					end
				else
					addr.near @t0, s_st_unpr
					mem64[stack + frame.pcla + PCLA_STATUS] = t0
					addr.near @t0, d_s_cb_vt_unp
					mem64[stack + frame.pcla + PCLA_DETAIL] = t0
					addr_stack @a0, frame.pcla
					invoke print_contract_line
					addr.near @a0, d_r_cunpr
					invoke advise.is_rule_hidden
					if r0 == 0 then
						mem64[stack + frame.pfa + PFA_CTX] = ctx
						addr.near @t0, d_r_cunpr
						mem64[stack + frame.pfa + PFA_RULE] = t0
						t0 = mem64[st + sapphire.SN_FILE]
						mem64[stack + frame.pfa + PFA_FILE] = t0
						t0 = mem64[st + sapphire.SN_LINE]
						mem64[stack + frame.pfa + PFA_LINE] = t0
						addr.near @t0, d_s_cb_vt_unp
						mem64[stack + frame.pfa + PFA_MSG] = t0
						mem64[stack + frame.pfa + PFA_ACT] = t0
						addr.near @t0, d_s_cu_can
						mem64[stack + frame.pfa + PFA_CAN] = t0
						addr.near @t0, d_s_cb_vt_unp
						mem64[stack + frame.pfa + PFA_EVS] = t0
						addr.near @t0, d_s_cu_cs
						mem64[stack + frame.pfa + PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke cc_push_finding
					end
				end
			end
			.ccv_nx:
			sidx += 1
			goto .wlp_5
			.ccv_done:
		end
		ret
	end

// ============================================================================
// check_contracts Modular Helpers (split into src/compiler/verify/)
// ============================================================================

include once "compiler/verify/contracts_flow.asm" as contracts_flow
alias cc_enqueue_merge = contracts_flow.cc_enqueue_merge
alias cc_apply_call_effects = contracts_flow.cc_apply_call_effects
alias cc_check_i386_stack_reads = contracts_flow.cc_check_i386_stack_reads
alias cc_check_i386_preserve = contracts_flow.cc_check_i386_preserve
alias cc_do_ret = contracts_flow.cc_do_ret
alias cc_propagate = contracts_flow.cc_propagate

include once "compiler/verify/contracts_step_a64.asm" as contracts_step_a64
alias cc_step_a64_ctrl = contracts_step_a64.cc_step_a64_ctrl
alias cc_step_a64_mem = contracts_step_a64.cc_step_a64_mem
alias cc_step_a64_gen = contracts_step_a64.cc_step_a64_gen

include once "compiler/verify/contracts_step_x86.asm" as contracts_step_x86
alias cc_step_x86_ctrl = contracts_step_x86.cc_step_x86_ctrl
alias cc_step_x86_mem = contracts_step_x86.cc_step_x86_mem
alias cc_step_x86_gen = contracts_step_x86.cc_step_x86_gen

include once "compiler/verify/contracts_artifacts.asm" as contracts_artifacts
alias artifact_for = contracts_artifacts.artifact_for
alias artifact_violated = contracts_artifacts.artifact_violated
alias measure_artifacts = contracts_artifacts.measure
alias AF_BYTES = contracts_artifacts.AF_BYTES
alias AF_SAVES = contracts_artifacts.AF_SAVES
alias AF_SPILLS = contracts_artifacts.AF_SPILLS
alias AF_CALLS = contracts_artifacts.AF_CALLS
alias AF_SYSCALLS = contracts_artifacts.AF_SYSCALLS
alias AF_ALLOCS = contracts_artifacts.AF_ALLOCS
alias AF_FIRST_SPILL_OFF = contracts_artifacts.AF_FIRST_SPILL_OFF
alias AF_FIRST_SPILL_MNEM = contracts_artifacts.AF_FIRST_SPILL_MNEM
alias AF_PLAN_PTR = contracts_artifacts.AF_PLAN_PTR
alias AF_PLAN_MISMATCH = contracts_artifacts.AF_PLAN_MISMATCH
alias spill_reason_name = contracts_artifacts.spill_reason_name

include once "compiler/verify/contracts_report.asm" as contracts_report
alias cc_try_jumptable = contracts_report.cc_try_jumptable
alias cc_eval_and_report = contracts_report.cc_eval_and_report
alias cc_check_redzone = contracts_report.cc_check_redzone
alias sym_matches_only = contracts_report.sym_matches_only
alias lift_gp_mask_portable = contracts_report.lift_gp_mask_portable
alias try_build_contract_repair = contracts_report.try_build_contract_repair
alias cc_capture_query_state = contracts_report.cc_capture_query_state

check_contracts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, cd @ abi.s1, cur_idx @ abi.s2, st @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx_buf: u8[CCC_SIZE], pcla: u8[120], sv_qout: u64, sv_qline: u64, cur_af: u64), align 16
			addr_stack @ccc, frame.ctx_buf
			mem64[ccc + CCC_CTX] = a0
			t0 = mem64[a0 + advise.AC_SYM2STMT]
			mem64[ccc + CCC_SYM2STMT] = t0
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			mem64[ccc + CCC_CONTRACT_LEN] = t0
			if t0 == 0 then
				goto .cc_done
			end
			t0 = mem64[state + sapphire.ST_CONTRACTS]
			mem64[ccc + CCC_CONTRACTS] = t0
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			mem64[ccc + CCC_STMT_LEN] = t0
			t0 = mem64[state + sapphire.ST_ARCH]
			mem64[ccc + CCC_ARCH] = t0
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			mem64[ccc + CCC_PROFILE] = r0
			t0 = mem64[state + sapphire.ST_CONTRACT_STEPS]
			if t0 == 0 then
				movi @t0, 32768
			end
			mem64[ccc + CCC_STEP_LIMIT] = t0

			// Pre-allocate generation-indexed per-contract pool (8 B/stmt map + growable 4096-slot pool)
			a0 = mem64[ccc + CCC_STMT_LEN]
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			mem64[ccc + CCC_POOL_MAP] = r0

			a0 = mem64[ccc + CCC_STMT_LEN]
			a0 += 1
			invoke sys.alloc
			mem64[ccc + CCC_IN_WL] = r0

			movi @t0, 4096
			mem64[ccc + CCC_POOL_CAP] = t0
			t0 = 0
			mem64[ccc + CCC_POOL_LEN] = t0

			movi @a0, 4096 * advise.CS_SIZE
			invoke sys.alloc
			mem64[ccc + CCC_STATES] = r0

			movi @a0, 4096 * 512
			invoke sys.alloc
			mem64[ccc + CCC_CLOB_STATES] = r0

			a0 = 512
			invoke sys.alloc
			mem64[ccc + CCC_CUR_CLOB] = r0

			a0 = 512
			invoke sys.alloc
			mem64[ccc + CCC_VIOL_CLOB] = r0

			t0 = mem64[ccc + CCC_STMT_LEN]
			t0 <<= 2
			t0 += 16
			mem64[ccc + CCC_WL_CAP] = t0
			a0 = t0
			a0 <<= 3
			invoke sys.alloc
			mem64[ccc + CCC_WL] = r0

			// Build open-addressed (mod_idx, name) hash table for O(1) contract lookup
			a0 = 256
			t1 = mem64[ccc + CCC_CONTRACT_LEN]
			t1 <<= 1
			while a0 <u t1 do
				a0 <<= 1
			end
			t0 = a0
			t0 -= 1
			mem64[ccc + CCC_CT_HT_MASK] = t0
			a0 <<= 3
			invoke sys.alloc
			mem64[ccc + CCC_CT_HT] = r0
			st = r0                     // ht base
			sb = mem64[ccc + CCC_CT_HT_MASK]
			cur_idx = 0
			.cc_ht_ins:
			t0 = mem64[ccc + CCC_CONTRACT_LEN]
			if cur_idx >=s t0 then
				goto .cc_ht_done
			end
			t1 = sapphire.CT_SIZE
			cd = cur_idx
			cd *= t1
			t1 = mem64[ccc + CCC_CONTRACTS]
			cd += t1
			// FNV-1a 32-bit hash of (CT_MOD, CT_NAME)
			movi @a0, 0x811c9dc5
			movi @t1, 0x01000193
			t0 = mem64[cd + sapphire.CT_MOD]
			a0:32 ~= t0:32
			a0:32 *= t1:32
			a1 = mem64[cd + sapphire.CT_NAME]
			t0:32 = mem8[a1]
			while t0 ~= 0 do
				a0:32 ~= t0:32
				a0:32 *= t1:32
				a1 += 1
				t0:32 = mem8[a1]
			end
			a0 &= sb                // slot = hash & mask
			.cc_ht_probe:
			t0 = mem64[st + a0 * 8]
			if t0 == 0 then
				t0 = cur_idx
				t0 += 1
				mem64[st + a0 * 8] = t0
				goto .cc_ht_next
			end
			// Preserve first-declared match for duplicate (CT_MOD, CT_NAME)
			t0 -= 1
			t1 = sapphire.CT_SIZE
			t0 *= t1
			t1 = mem64[ccc + CCC_CONTRACTS]
			t0 += t1
			t1 = mem64[t0 + sapphire.CT_MOD]
			a1 = mem64[cd + sapphire.CT_MOD]
			if t1 == a1 then
				a1 = mem64[t0 + sapphire.CT_NAME]
				a2 = mem64[cd + sapphire.CT_NAME]
				.cc_ht_eq:
				t0:32 = mem8[a1]
				t1:32 = mem8[a2]
				if t0:32 ~= t1:32 then
					goto .cc_ht_step
				end
				if t0:32 == 0 then
					goto .cc_ht_next
				end
				a1 += 1
				a2 += 1
				goto .cc_ht_eq
			end
			.cc_ht_step:
			a0 += 1
			a0 &= sb
			goto .cc_ht_probe
			.cc_ht_next:
			cur_idx += 1
			goto .cc_ht_ins
			.cc_ht_done:
			invoke contracts_artifacts.measure
			mem64[ccc + CCC_ARTIFACTS] = r0
			t0 = mem64[state + sapphire.ST_QUERY_LINE]
			t1 = -2
			if t0 == t1 then
				t1 = mem64[state + sapphire.ST_QUERY_OUT]
				if t1 ~= 0 then
					mem64[t1] = r0
				end
			end

			t0 = 0
			mem64[ccc + CCC_CI] = t0
			.wlp_17:
			t0 = mem64[ccc + CCC_CI]
			t1 = mem64[ccc + CCC_CONTRACT_LEN]
			if t0 >=s t1 then
				goto .cc_done
			end
			t1 = sapphire.CT_SIZE
			cd = t0
			cd *= t1
			t1 = mem64[ccc + CCC_CONTRACTS]
			cd += t1
			mem64[ccc + CCC_CD] = cd

			// Abstract callback signature contracts have no body to verify
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_CALLBACK
			if t0 ~= 0 then
				goto .cc_next
			end

			// Optional --only <sym[,sym...]> scope filter (ct_ht remains full for sound interprocedural calls)
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			if t0 ~= 0 then
				a0 = mem64[cd + sapphire.CT_MOD]
				invoke core.mod_ptr
				a0 = mem64[r0 + sapphire.MOD_NAME]
				a1 = mem64[cd + sapphire.CT_NAME]
				invoke sym_matches_only
				if r0 == 0 then
					goto .cc_next
				end
			end

			// Look up ordinary symbol (following canonical aliases)
			a0 = mem64[cd + sapphire.CT_MOD]
			a1 = mem64[cd + sapphire.CT_NAME]
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				goto .cc_not_placed
			end
			a0 := r0
			invoke core.resolve_alias_sym
			mem64[ccc + CCC_SYM_IDX] = r0
			if r0 <s 0 then
				goto .cc_not_placed
			end
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= 0 then
				goto .cc_not_placed
			end
			t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
			if t0 == 0 then
				t1 = mem64[state + sapphire.ST_GC_PRUNED]
				if t1 ~= 0 then
					t1 = mem64[r0 + sapphire.SM_MOD]
					if t1 ~= 0 then
						a0 := t1
						invoke core.mod_ptr
						t1 = mem64[r0 + sapphire.MOD_FLAGS]
						t1 &= sapphire.MODF_UNIT
						if t1 == 0 then
							goto .cc_next
						end
						a0 = mem64[ccc + CCC_SYM_IDX]
						invoke core.sym_ptr
					end
				end
				t1 = mem64[r0 + sapphire.SM_REG_IDX]
				if t1 <s 0 then
					goto .cc_not_placed
				end
				a0 = t1
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 == 0 then
					goto .cc_next
				end
				.cc_not_placed:
				invoke advise.sb_begin
				sb = r0
				addr.near @a0, d_s_ct_unpl1
				invoke advise.sb_cstr
				a0 = mem64[cd + sapphire.CT_NAME]
				invoke advise.sb_cstr
				addr.near @a0, d_s_ct_unpl2
				invoke advise.sb_cstr
				a0 = sb
				invoke advise.sb_end
				sb = r0
				a0 = mem64[cd + sapphire.CT_MOD]
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_NAME]
				mem64[stack + frame.pcla + PCLA_MOD] = t0
				t0 = 0
				mem64[stack + frame.pcla + PCLA_CAUSE_FILE] = t0
				mem64[stack + frame.pcla + PCLA_CAUSE_LINE] = t0
				mem64[stack + frame.pcla + PCLA_CAUSE_SYM] = t0
				mem64[stack + frame.pcla + PCLA_ACT_CLOB] = t0
				mem64[stack + frame.pcla + PCLA_PEAK_STACK] = t0
				mem64[stack + frame.pcla + PCLA_STACK_NET] = t0
				mem64[stack + frame.pcla + PCLA_HAS_STATS] = t0
				mem64[stack + frame.pcla + PCLA_REPAIR] = t0
				t0 = mem64[ccc + CCC_CTX]
				mem64[stack + frame.pcla + PCLA_CTX] = t0
				addr.near @t0, s_st_unpr
				mem64[stack + frame.pcla + PCLA_STATUS] = t0
				t0 = mem64[cd + sapphire.CT_NAME]
				mem64[stack + frame.pcla + PCLA_SYM] = t0
				t0 = mem64[cd + sapphire.CT_FILE]
				mem64[stack + frame.pcla + PCLA_FILE] = t0
				t0 = mem64[cd + sapphire.CT_LINE]
				mem64[stack + frame.pcla + PCLA_LINE] = t0
				mem64[stack + frame.pcla + PCLA_DETAIL] = sb
				addr_stack @a0, frame.pcla
				invoke print_contract_line
				goto .cc_next
			end

			// Placed: fetch entry_idx
			t0 = mem64[ccc + CCC_SYM_IDX]
			t1 = mem64[ccc + CCC_SYM2STMT]
			cur_idx = mem64[t1 + t0 * 8]
			if cur_idx <s 0 then
				goto .cc_next
			end
			mem64[ccc + CCC_ENTRY_IDX] = cur_idx

			// Bind entry_idx to pool slot 0 for generation ci + 1
			t0 = 1
			mem64[ccc + CCC_POOL_LEN] = t0
			t0 = mem64[ccc + CCC_CI]
			t0 += 1
			t1 = mem64[ccc + CCC_POOL_MAP]
			mem64[t1 + cur_idx * 8] = t0

			// Zero pool_states[0] (CS_SIZE = 864 = 27 * 32)
			a0 = mem64[ccc + CCC_STATES]
			a1 = a0
			a2 = advise.CS_SIZE
			t0 = 0
			while a2 ~= 0 do
				mem64[a1] = t0
				mem64[a1 + 8] = t0
				mem64[a1 + 16] = t0
				mem64[a1 + 24] = t0
				a1 += 32
				a2 -= 32
			end

			// Zero pool_clob[0] (512 = 16 * 32 bytes); preserve a0!
			a1 = mem64[ccc + CCC_CLOB_STATES]
			a2 = 512
			t0 = 0
			while a2 ~= 0 do
				mem64[a1] = t0
				mem64[a1 + 8] = t0
				mem64[a1 + 16] = t0
				mem64[a1 + 24] = t0
				a1 += 32
				a2 -= 32
			end

			// Mark states[entry_idx].visited = ci + 1; seed inputs; push on wl
			t0 = mem64[ccc + CCC_CI]
			t0 += 1
			mem64[a0 + advise.CS_VISITED] = t0
			t1 = mem64[cd + sapphire.CT_IN_MASK]
			mem64[a0 + advise.CS_VAL_GP] = t1
			mem64[a0 + advise.CS_PRES_GP] = t1
			t1 = mem64[ccc + CCC_PROFILE]
			t0 = mem64[t1 + sapphire.AP_WORD]
			if t0 == 4 then
				t1 = mem64[t1 + sapphire.AP_SAVED_GP]
				t0 = mem64[a0 + advise.CS_PRES_GP]
				t0 |= t1
				mem64[a0 + advise.CS_PRES_GP] = t0
			end
			t1 = mem64[cd + sapphire.CT_IN_VEC]
			mem64[a0 + advise.CS_VAL_VEC] = t1
			mem64[a0 + advise.CS_PRES_VEC] = t1

			a0 = mem64[ccc + CCC_WL]
			mem64[a0] = cur_idx
			a0 = mem64[ccc + CCC_IN_WL]
			t1 = 1
			mem8[a0 + cur_idx] = t1
			t0 = 0
			mem64[ccc + CCC_WL_HEAD] = t0
			mem64[ccc + CCC_WL_TAIL] = t1
			mem64[ccc + CCC_ACT_REGS] = t0
			mem64[ccc + CCC_ACT_VECS] = t0
			mem64[ccc + CCC_ACT_FLAGS] = t0
			mem64[ccc + CCC_PEAK_STACK] = t0
			mem64[ccc + CCC_SAW_RET] = t0
			mem64[ccc + CCC_NET_MISMATCH] = t0
			mem64[ccc + CCC_ACT_NET] = t0
			mem64[ccc + CCC_ANY_UNPROV] = t0
			addr.near @t1, d_s_empty
			mem64[ccc + CCC_UNPROV_RSN] = t1
			mem64[ccc + CCC_RET_IN_NR] = t0
			mem64[ccc + CCC_STEPS] = t0
			mem64[ccc + CCC_EDGES] = t0
			mem64[ccc + CCC_OWN_PEAK] = t0
			mem64[ccc + CCC_SAW_SP_COPY] = t0
			mem64[ccc + CCC_SAW_PROBE] = t0
			mem64[ccc + CCC_WROTE_X18_ST] = t0
			mem64[ccc + CCC_REDZONE_ST] = t0
			mem64[ccc + CCC_NOSHADOW_ST] = t0
			mem64[ccc + CCC_UNALIGNED_ST] = t0
			mem64[ccc + CCC_VAL_ERR] = t0
			mem64[ccc + CCC_READ_VIOL_IDX] = t0
			mem64[ccc + CCC_READ_VIOL_ST] = t0
			mem64[ccc + CCC_READ_VIOL_MASK] = t0
			mem64[ccc + CCC_UNPROV_STMT] = cur_idx
			t1 = mem64[cd + sapphire.CT_FLAGS]
			t1 &= sapphire.CT_FLG_HAS_SNET
			if t1 ~= 0 then
				t0 = mem64[cd + sapphire.CT_STACK_NET]
			end
			mem64[ccc + CCC_EXP_NET] = t0

			// ---- Worklist Loop ----
			.cc_wl:
			t0 = mem64[ccc + CCC_WL_HEAD]
			t1 = mem64[ccc + CCC_WL_TAIL]
			if t0 == t1 then
				goto .cc_wl_done
			end
			a0 = mem64[ccc + CCC_WL]
			cur_idx = mem64[a0 + t0 * 8]
			t0 += 1
			t1 = mem64[ccc + CCC_WL_CAP]
			if t0 == t1 then
				t0 = 0
			end
			mem64[ccc + CCC_WL_HEAD] = t0
			a0 = mem64[ccc + CCC_IN_WL]
			t0 = 0
			mem8[a0 + cur_idx] = t0

			// cur = pool_states[slot]; cur_clob = pool_clob[slot]
			t0 = mem64[ccc + CCC_POOL_MAP]
			sb = mem64[t0 + cur_idx * 8]
			sb >>= 32                   // pool slot for cur_idx
			a0 = ccc
			a0 += CCC_CUR
			t0 = advise.CS_SIZE
			a1 = sb
			a1 *= t0
			t1 = mem64[ccc + CCC_STATES]
			a1 += t1
			invoke cstate_copy
			// Keep call-site evidence while a scratch register is saved.
			t0 = mem64[ccc + CCC_CUR + advise.CS_UNSP_GP]
			t1 = mem32[ccc + CCC_CUR + advise.CS_TEMP_UNSP]
			t0 |= t1
			if t0 ~= 0 then
				a0 = mem64[ccc + CCC_CUR_CLOB]
				a1 = sb
				a1 <<= 9
				t1 = mem64[ccc + CCC_CLOB_STATES]
				a1 += t1
				a2 = 512
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a0] = t0
					t0 = mem64[a1 + 8]
					mem64[a0 + 8] = t0
					t0 = mem64[a1 + 16]
					mem64[a0 + 16] = t0
					t0 = mem64[a1 + 24]
					mem64[a0 + 24] = t0
					a0 += 32
					a1 += 32
					a2 -= 32
				end
			end

			.cc_step_cur:
			t1 = mem64[ccc + CCC_STEPS]
			a0 = mem64[ccc + CCC_STEP_LIMIT]
			if t1 >=s a0 then
				goto .cc_wl_done
			end
			t1 += 1
			mem64[ccc + CCC_STEPS] = t1
			mem64[ccc + CCC_CUR_IDX] = cur_idx

			t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
			t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
			mem64[ccc + CCC_PRIOR_MREGS] = t0
			mem64[ccc + CCC_PRIOR_MVECS] = t1

			// Update peak_stack & own_peak
			t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
			if t0 >=s 0 then
				t1 = mem64[ccc + CCC_PEAK_STACK]
				if t0 >u t1 then
					mem64[ccc + CCC_PEAK_STACK] = t0
				end
				t1 = mem64[ccc + CCC_OWN_PEAK]
				if t0 >u t1 then
					mem64[ccc + CCC_OWN_PEAK] = t0
				end
			end

			a0 = cur_idx
			invoke core.stmt_ptr
			st = r0
			mem64[ccc + CCC_ST] = st
			t0 = mem64[state + sapphire.ST_QUERY_LINE]
			if t0 >s 0 then
				a0 = ccc
				invoke cc_capture_query_state
			end
			t0:32 = mem32[st + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				if t0 == sapphire.STMT_DATA then
					goto .cc_fall_data
				end
				if t0 == sapphire.STMT_FILL then
					goto .cc_fall_data
				end
				if t0 == sapphire.STMT_PADTO then
					.cc_fall_data:
					t0 = mem64[ccc + CCC_ANY_UNPROV]
					if t0 == 0 then
						t0 = 1
						mem64[ccc + CCC_ANY_UNPROV] = t0
						mem64[ccc + CCC_UNPROV_STMT] = cur_idx
						addr.near @t0, d_s_ct_data
						mem64[ccc + CCC_UNPROV_RSN] = t0
					end
					goto .cc_wl
				end
				t0 = 1
				mem64[ccc + CCC_FALLS_THRU] = t0
				t0 = -1
				mem64[ccc + CCC_BR_TGT] = t0
				goto .cc_try_inplace
			end

			t0 = 1
			mem64[ccc + CCC_FALLS_THRU] = t0
			t0 = -1
			mem64[ccc + CCC_BR_TGT] = t0

			t0 = mem64[ccc + CCC_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				// ======== AArch64 Step ========
				sb = mem64[st + sapphire.SN_ARG1]
				if sb == 0 then
					goto .cc_try_inplace
				end
				t0 = mem64[sb + a64_enc.AI_MNEM]
				if t0 == 0 then
					goto .cc_try_inplace
				end
				mem64[ccc + CCC_INS] = sb
				mem64[ccc + CCC_MNEM] = t0
				t1 = mem64[sb + a64_enc.AI_NOPS]
				mem64[ccc + CCC_NOPS] = t1
				t1 = sb
				t1 += a64_enc.AI_OPS
				mem64[ccc + CCC_OPS] = t1

				// Win64 ARM64 4 KiB page-probe / chkstk detector
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 == sapphire.ABI_WIN64_A64 then
					t0 = mem64[ccc + CCC_SAW_PROBE]
					if t0 == 0 then
						t1 = mem64[ccc + CCC_NOPS]
						if t1 == 2 then
							a0 = mem64[ccc + CCC_MNEM]
							addr.near @a1, advise.m_mov
							invoke sys.streq
							if r0 ~= 0 then
								a0 = mem64[ccc + CCC_OPS]
								a0 += a64_enc.AO_SIZE
								t0:32 = mem16[a0 + a64_enc.AO_KIND]
								if t0 == a64_enc.AOP_REG then
									t0:32 = mem16[a0 + a64_enc.AO_A]
									if t0 == a64_enc.RCLS_SP then
										t0 = 1
										mem64[ccc + CCC_SAW_SP_COPY] = t0
									end
								end
							else
								a0 = mem64[ccc + CCC_MNEM]
								addr.near @a1, advise.m_ldr
								invoke sys.streq
								if r0 ~= 0 then
									a0 = mem64[ccc + CCC_OPS]
									t0:32 = mem16[a0 + a64_enc.AO_KIND]
									if t0 == a64_enc.AOP_REG then
										t0:32 = mem16[a0 + a64_enc.AO_A]
										if t0 == a64_enc.RCLS_X then
											t0 = mem64[a0 + a64_enc.AO_B]
											if t0 == 31 then
												a0 += a64_enc.AO_SIZE
												t0:32 = mem16[a0 + a64_enc.AO_KIND]
												if t0 == a64_enc.AOP_MEM then
													t0 = mem64[a0 + a64_enc.AO_B]
													if t0 == 31 then
														t0 = 1
														mem64[ccc + CCC_SAW_PROBE] = t0
													end
												end
											end
										end
									end
								end
							end
						elseif t1 == 3 then
							a0 = mem64[ccc + CCC_MNEM]
							addr.near @a1, advise.m_add
							invoke sys.streq
							if r0 ~= 0 then
								a0 = mem64[ccc + CCC_OPS]
								a0 += a64_enc.AO_SIZE
								t0:32 = mem16[a0 + a64_enc.AO_KIND]
								if t0 == a64_enc.AOP_REG then
									t0:32 = mem16[a0 + a64_enc.AO_A]
									if t0 == a64_enc.RCLS_SP then
										t0 = 1
										mem64[ccc + CCC_SAW_SP_COPY] = t0
									end
								end
							else
								t0 = mem64[ccc + CCC_SAW_SP_COPY]
								if t0 ~= 0 then
									a0 = mem64[ccc + CCC_MNEM]
									addr.near @a1, advise.m_sub
									invoke sys.streq
									if r0 ~= 0 then
										a0 = mem64[ccc + CCC_OPS]
										a0 += AO_SIZE_2
										t0:32 = mem16[a0 + a64_enc.AO_KIND]
										if t0 == a64_enc.AOP_IMM then
											a1 = mem64[a0 + a64_enc.AO_E]
											a0 = st
											invoke advise.eval_pure_i64
											if r1 ~= 0 then
												movi @t0, 4096
												if r0 == t0 then
													t0 = 1
													mem64[ccc + CCC_SAW_PROBE] = t0
												end
											end
										end
									end
								end
							end
						elseif t1 == 1 then
							a0 = mem64[ccc + CCC_MNEM]
							addr.near @a1, advise.m_bl
							invoke sys.streq
							if r0 ~= 0 then
								a0 = mem64[ccc + CCC_OPS]
								t0:32 = mem16[a0 + a64_enc.AO_KIND]
								if t0 == a64_enc.AOP_IMM then
									a0 = mem64[a0 + a64_enc.AO_E]
									if a0 ~= 0 then
										t0:32 = mem32[a0 + sapphire.EX_KIND]
										if t0 == sapphire.EXPR_SYM then
											a0 = mem64[a0 + sapphire.EX_B]
											addr.near @a1, d_s_chkstk
											invoke sys.streq
											if r0 ~= 0 then
												t0 = 1
												mem64[ccc + CCC_SAW_PROBE] = t0
											end
										end
									end
								end
							end
						end
					end
				end

				a0 = ccc
				invoke cc_check_redzone

				a0 = ccc
				a0 += CCC_CUR
				a1 = sb
				invoke check_unsp_a64_reads
				if r0 ~= 0 then
					t0 = mem64[ccc + CCC_VAL_ERR]
					if t0 == 0 then
						t0 = 1
						mem64[ccc + CCC_VAL_ERR] = t0
						mem64[ccc + CCC_READ_VIOL_IDX] = cur_idx
						mem64[ccc + CCC_READ_VIOL_ST] = st
						mem64[ccc + CCC_READ_VIOL_MASK] = r0
						a0 = mem64[ccc + CCC_VIOL_CLOB]
						a1 = mem64[ccc + CCC_CUR_CLOB]
						a2 = 512
						while a2 ~= 0 do
							t0 = mem64[a1]
							mem64[a0] = t0
							t0 = mem64[a1 + 8]
							mem64[a0 + 8] = t0
							t0 = mem64[a1 + 16]
							mem64[a0 + 16] = t0
							t0 = mem64[a1 + 24]
							mem64[a0 + 24] = t0
							a0 += 32
							a1 += 32
							a2 -= 32
						end
					elseif t0 == 1 then
						t1 = mem64[ccc + CCC_READ_VIOL_ST]
						if t1 == st then
							t0 = mem64[ccc + CCC_READ_VIOL_MASK]
							t0 |= r0
							mem64[ccc + CCC_READ_VIOL_MASK] = t0
						end
					end
				end
				a0 = ccc
				invoke cc_step_a64_ctrl
				if r0 == CC_ACT_NEXT then
					a0 = ccc
					invoke cc_step_a64_mem
					if r0 == CC_ACT_NEXT then
						a0 = ccc
						invoke cc_step_a64_gen
						r0 = CC_ACT_PROP
					end
				end
				// Platform register x18 write detector on darwin_a64 / win64_a64 (even if later restored!)
				t0 = mem64[ccc + CCC_WROTE_X18_ST]
				if t0 == 0 then
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_DARWIN_A64 then
						goto .cc_chk_x18
					elseif t0 == sapphire.ABI_WIN64_A64 then
						.cc_chk_x18:
						t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
						movi @t1, 1 << 18
						t0 &= t1
						if t0 ~= 0 then
							mem64[ccc + CCC_WROTE_X18_ST] = st
						end
					end
				end
			else
				// ======== x86-64 Step ========
				sb = mem64[st + sapphire.SN_ARG1]
				if sb == 0 then
					goto .cc_try_inplace
				end
				t0 = mem64[sb + x86_enc.XI_MNEM]
				if t0 == 0 then
					goto .cc_try_inplace
				end
				mem64[ccc + CCC_INS] = sb
				mem64[ccc + CCC_MNEM] = t0
				t1:32 = mem8[sb + x86_enc.XI_NOPS]
				mem64[ccc + CCC_NOPS] = t1
				t1 = sb
				t1 += x86_enc.XI_OPS
				mem64[ccc + CCC_OPS] = t1

				t0:32 = mem16[st + sapphire.SN_BITS]
				t1 = x86_enc.XR_GP64
				if t0 == 32 then
					t1 = x86_enc.XR_GP32
				end
				mem64[ccc + CCC_X86_GP] = t1
				t0 = mem64[ccc + CCC_PROFILE]
				t0 = mem64[t0 + sapphire.AP_WORD]
				if t0 == 4 then
					a0 = ccc
					invoke cc_check_i386_stack_reads
				end

				// Win64 x86-64 4 KiB page-probe / chkstk detector
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 == sapphire.ABI_WIN64_X64 then
					t0 = mem64[ccc + CCC_SAW_PROBE]
					if t0 == 0 then
						t1 = mem64[ccc + CCC_NOPS]
						if t1 == 2 then
							a0 = mem64[ccc + CCC_MNEM]
							addr.near @a1, advise.m_mov
							invoke sys.streq
							if r0 ~= 0 then
								a0 = mem64[ccc + CCC_OPS]
								a0 += x86_enc.XO_SIZE
								t0:32 = mem8[a0 + x86_enc.XO_KIND]
								if t0 == x86_enc.XOP_REG then
									t0 = smem8[a0 + x86_enc.XO_RCLS]
									if t0 == x86_enc.XR_GP64 then
										t0:32 = mem8[a0 + x86_enc.XO_RNUM]
										if t0 == 4 then
											t0 = 1
											mem64[ccc + CCC_SAW_SP_COPY] = t0
										end
									end
								end
							else
								a0 = mem64[ccc + CCC_MNEM]
								addr.near @a1, d_xm_lea
								invoke sys.streq
								if r0 ~= 0 then
									a0 = mem64[ccc + CCC_OPS]
									a0 += x86_enc.XO_SIZE
									t0:32 = mem8[a0 + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_MEM then
										t0 = mem64[a0 + x86_enc.XO_BASE_CLS]
										if t0 == x86_enc.XR_GP64 then
											t0 = mem64[a0 + x86_enc.XO_BASE_NUM]
											if t0 == 4 then
												t0 = 1
												mem64[ccc + CCC_SAW_SP_COPY] = t0
											end
										end
									end
								else
									t0 = mem64[ccc + CCC_SAW_SP_COPY]
									if t0 ~= 0 then
										a0 = mem64[ccc + CCC_MNEM]
										addr.near @a1, advise.m_sub
										invoke sys.streq
										if r0 ~= 0 then
											a0 = mem64[ccc + CCC_OPS]
											t0:32 = mem8[a0 + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_REG then
												t0 = smem8[a0 + x86_enc.XO_RCLS]
												if t0 == x86_enc.XR_GP64 then
													t0:32 = mem8[a0 + x86_enc.XO_RNUM]
													if t0 ~= 4 then
														a0 += x86_enc.XO_SIZE
														t0:32 = mem8[a0 + x86_enc.XO_KIND]
														if t0 == x86_enc.XOP_IMM then
															a1 = mem64[a0 + x86_enc.XO_BASE_CLS]
															a0 = st
															invoke advise.eval_pure_i64
															if r1 ~= 0 then
																movi @t0, 4096
																if r0 == t0 then
																	t0 = 1
																	mem64[ccc + CCC_SAW_PROBE] = t0
																end
															end
														end
													end
												end
											end
										end
									end
									t0 = mem64[ccc + CCC_SAW_PROBE]
									if t0 == 0 then
										a0 = mem64[ccc + CCC_MNEM]
										addr.near @a1, advise.xm_test
										invoke sys.streq
										if r0 ~= 0 then
											a0 = mem64[ccc + CCC_OPS]
											t0:32 = mem8[a0 + x86_enc.XO_KIND]
											if t0 == x86_enc.XOP_MEM then
												t0 = mem64[a0 + x86_enc.XO_BASE_CLS]
												if t0 == x86_enc.XR_GP64 then
													t0 = mem64[a0 + x86_enc.XO_BASE_NUM]
													if t0 == 4 then
														t0 = 1
														mem64[ccc + CCC_SAW_PROBE] = t0
													end
												end
											end
										end
									end
								end
							end
						elseif t1 == 1 then
							a0 = mem64[ccc + CCC_MNEM]
							addr.near @a1, d_xm_call
							invoke sys.streq
							if r0 ~= 0 then
								a0 = mem64[ccc + CCC_OPS]
								t0:32 = mem8[a0 + x86_enc.XO_KIND]
								if t0 == x86_enc.XOP_IMM then
									a0 = mem64[a0 + x86_enc.XO_BASE_CLS]
									if a0 ~= 0 then
										t0:32 = mem32[a0 + sapphire.EX_KIND]
										if t0 == sapphire.EXPR_SYM then
											a0 = mem64[a0 + sapphire.EX_B]
											addr.near @a1, d_s_chkstk
											invoke sys.streq
											if r0 == 0 then
												a0 = mem64[ccc + CCC_OPS]
												a0 = mem64[a0 + x86_enc.XO_BASE_CLS]
												a0 = mem64[a0 + sapphire.EX_B]
												addr.near @a1, d_s_chkstk_ms
												invoke sys.streq
											end
											if r0 ~= 0 then
												t0 = 1
												mem64[ccc + CCC_SAW_PROBE] = t0
											end
										end
									end
								end
							end
						end
					end
				end

				a0 = ccc
				invoke cc_check_redzone

				a0 = ccc
				a0 += CCC_CUR
				a1 = st
				invoke check_unsp_x86_reads
				if r0 ~= 0 then
					t0 = mem64[ccc + CCC_VAL_ERR]
					if t0 == 0 then
						t0 = 1
						mem64[ccc + CCC_VAL_ERR] = t0
						mem64[ccc + CCC_READ_VIOL_IDX] = cur_idx
						mem64[ccc + CCC_READ_VIOL_ST] = st
						mem64[ccc + CCC_READ_VIOL_MASK] = r0
						a0 = mem64[ccc + CCC_VIOL_CLOB]
						a1 = mem64[ccc + CCC_CUR_CLOB]
						a2 = 512
						while a2 ~= 0 do
							t0 = mem64[a1]
							mem64[a0] = t0
							t0 = mem64[a1 + 8]
							mem64[a0 + 8] = t0
							t0 = mem64[a1 + 16]
							mem64[a0 + 16] = t0
							t0 = mem64[a1 + 24]
							mem64[a0 + 24] = t0
							a0 += 32
							a1 += 32
							a2 -= 32
						end
					elseif t0 == 1 then
						t1 = mem64[ccc + CCC_READ_VIOL_ST]
						if t1 == st then
							t0 = mem64[ccc + CCC_READ_VIOL_MASK]
							t0 |= r0
							mem64[ccc + CCC_READ_VIOL_MASK] = t0
						end
					end
				end
				a0 = ccc
				invoke cc_step_x86_ctrl
				if r0 == CC_ACT_NEXT then
					a0 = ccc
					invoke cc_step_x86_mem
					if r0 == CC_ACT_NEXT then
						a0 = ccc
						invoke cc_step_x86_gen
						r0 = CC_ACT_PROP
					end
				end
			end

			// For noreturn contracts, accumulate post-step state (so terminal syscall/svc/call clobbers are recorded)
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_NORETURN
			if t0 ~= 0 then
				t0 = mem64[ccc + CCC_ACT_REGS]
				t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= t1
				mem64[ccc + CCC_ACT_REGS] = t0
				t0 = mem64[ccc + CCC_ACT_VECS]
				t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
				t0 |= t1
				mem64[ccc + CCC_ACT_VECS] = t0
				t0 = mem64[ccc + CCC_ACT_FLAGS]
				t1 = mem64[ccc + CCC_CUR + advise.CS_MFLAGS]
				t0 |= t1
				mem64[ccc + CCC_ACT_FLAGS] = t0
				t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				if t0 >=s 0 then
					t1 = mem64[ccc + CCC_PEAK_STACK]
					if t0 >u t1 then
						mem64[ccc + CCC_PEAK_STACK] = t0
					end
					t1 = mem64[ccc + CCC_OWN_PEAK]
					if t0 >u t1 then
						mem64[ccc + CCC_OWN_PEAK] = t0
					end
				end
			end

			// Dispatch step action
			match r0
				when CC_ACT_RET then
					a0 = ccc
					invoke cc_do_ret
					a0 = ccc
					invoke cc_propagate
				when CC_ACT_TAIL then
					a0 = ccc
					a1 = mem64[ccc + CCC_TAIL_CALLEE]
					a2 = 4
					invoke cc_apply_call_effects
					t0 = mem64[cd + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_NORETURN
					if t0 ~= 0 then
						t0 = mem64[ccc + CCC_ACT_REGS]
						t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
						t0 |= t1
						mem64[ccc + CCC_ACT_REGS] = t0
						t0 = mem64[ccc + CCC_ACT_VECS]
						t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
						t0 |= t1
						mem64[ccc + CCC_ACT_VECS] = t0
						t0 = mem64[ccc + CCC_ACT_FLAGS]
						t1 = mem64[ccc + CCC_CUR + advise.CS_MFLAGS]
						t0 |= t1
						mem64[ccc + CCC_ACT_FLAGS] = t0
					end
					t0 = mem64[ccc + CCC_TAIL_CALLEE]
					t0 = mem64[t0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_NORETURN
					if t0 == 0 then
						a0 = ccc
						invoke cc_do_ret
					end
					a0 = ccc
					invoke cc_propagate
				when CC_ACT_JT then
					a0 = ccc
					invoke cc_try_jumptable
				when CC_ACT_PROP then
					.cc_try_inplace:
					t0 = mem64[ccc + CCC_FALLS_THRU]
					if t0 ~= 0 then
						t0 = mem64[ccc + CCC_BR_TGT]
						if t0 <s 0 then
							a1 = cur_idx
							a1 += 1
							t1 = mem64[ccc + CCC_STMT_LEN]
							if a1 <s t1 then
								t0 = mem64[ccc + CCC_POOL_MAP]
								t0 = mem64[t0 + a1 * 8]
								t1 = mem64[ccc + CCC_CUR + advise.CS_VISITED]
								if t0:32 ~= t1:32 then
									a0 = a1
									invoke core.stmt_ptr
									t0:32 = mem32[r0 + sapphire.SN_KIND]
									if t0 ~= sapphire.STMT_LABEL then
										a1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
										t0 = mem64[ccc + CCC_PRIOR_MREGS]
										t0 = ~t0
										a1 &= t0
										t0 = mem64[ccc + CCC_CUR + advise.CS_UNSP_GP]
										t0 = ~t0
										a1 &= t0

										a2 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
										t0 = mem64[ccc + CCC_PRIOR_MVECS]
										t0 = ~t0
										a2 &= t0
										t0 = mem64[ccc + CCC_CUR + advise.CS_UNSP_VEC]
										t0 = ~t0
										a2 &= t0

										t0 = a1
										t0 |= a2
										if t0 ~= 0 then
											a0 = ccc
											a0 += CCC_CUR
											invoke cstate_define
										end

										t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
										if t0 >=s 0 then
											t1 = mem64[ccc + CCC_PEAK_STACK]
											if t0 >u t1 then
												mem64[ccc + CCC_PEAK_STACK] = t0
											end
											t1 = mem64[ccc + CCC_OWN_PEAK]
											if t0 >u t1 then
												mem64[ccc + CCC_OWN_PEAK] = t0
											end
										end

										t0 = mem64[ccc + CCC_EDGES]
										t0 += 1
										mem64[ccc + CCC_EDGES] = t0
										cur_idx += 1
										goto .cc_step_cur
									end
								end
							end
						end
					end
					a0 = ccc
					invoke cc_propagate
			end
			goto .cc_wl

			.cc_wl_done:
			// Clear any remaining in_wl entries if worklist exited early at step limit
			t0 = mem64[ccc + CCC_WL_HEAD]
			t1 = mem64[ccc + CCC_WL_TAIL]
			if t0 ~= t1 then
				a0 = mem64[ccc + CCC_WL]
				a1 = mem64[ccc + CCC_IN_WL]
				a2 = mem64[ccc + CCC_WL_CAP]
				while t0 ~= t1 do
					sb = mem64[a0 + t0 * 8]
					cur_idx = 0
					mem8[a1 + sb] = cur_idx
					t0 += 1
					if t0 == a2 then
						t0 = 0
					end
				end
			end
			t0 = mem64[state + sapphire.ST_QUERY_LINE]
			t1 = -1
			if t0 == t1 then
				a0 = ccc
				invoke cc_capture_query_state
				goto .cc_next
			end
			a0 = mem64[ccc + CCC_ARTIFACTS]
			a1 = cd
			invoke artifact_for
			mem64[stack + frame.cur_af] = r0
			a1 := r0
			a0 = cd
			invoke artifact_violated
			mem64[ccc + CCC_ARTIFACT_BAD] = r0
			if r0 ~= 0 then
				t0 = 13
				mem64[ccc + CCC_VAL_ERR] = t0
			end
			t0 = mem64[state + sapphire.ST_QUERY_OUT]
			mem64[stack + frame.sv_qout] = t0
			t0 = mem64[state + sapphire.ST_QUERY_LINE]
			mem64[stack + frame.sv_qline] = t0
			t0 = mem64[stack + frame.cur_af]
			mem64[state + sapphire.ST_QUERY_OUT] = t0
			t0 = -3
			mem64[state + sapphire.ST_QUERY_LINE] = t0
			a0 = ccc
			invoke cc_eval_and_report
			t0 = mem64[stack + frame.sv_qout]
			mem64[state + sapphire.ST_QUERY_OUT] = t0
			t0 = mem64[stack + frame.sv_qline]
			mem64[state + sapphire.ST_QUERY_LINE] = t0

			.cc_next:
			t0 = mem64[ccc + CCC_CI]
			t0 += 1
			mem64[ccc + CCC_CI] = t0
			goto .wlp_17

			.cc_done:
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			if t0 == 0 then
				a0 = mem64[ccc + CCC_CTX]
				invoke check_callback_vtables
			end
		end
		ret
	end

align 8
d_ca_flg_tbl:
	qword advise.m_cmp - d_ca_flg_tbl, advise.m_cmn - d_ca_flg_tbl, advise.m_tst - d_ca_flg_tbl, advise.m_adds - d_ca_flg_tbl, advise.m_subs - d_ca_flg_tbl, advise.m_ands - d_ca_flg_tbl, advise.m_negs - d_ca_flg_tbl
	qword d_cm_ccmp - d_ca_flg_tbl, d_cm_ccmn - d_ca_flg_tbl, d_cm_adcs - d_ca_flg_tbl, d_cm_sbcs - d_ca_flg_tbl, d_cm_bics - d_ca_flg_tbl, d_cm_fcmp - d_ca_flg_tbl, d_cm_fcmpe - d_ca_flg_tbl
	qword d_cm_fccmp - d_ca_flg_tbl, d_cm_fccmpe - d_ca_flg_tbl, d_cm_ngcs - d_ca_flg_tbl, 0
d_ca_nodst_tbl:
	qword advise.m_cmp - d_ca_nodst_tbl, advise.m_cmn - d_ca_nodst_tbl, advise.m_tst - d_ca_nodst_tbl, d_cm_ccmp - d_ca_nodst_tbl, d_cm_ccmn - d_ca_nodst_tbl, d_cm_fcmp - d_ca_nodst_tbl, d_cm_fcmpe - d_ca_nodst_tbl
	qword d_cm_fccmp - d_ca_nodst_tbl, d_cm_fccmpe - d_ca_nodst_tbl
	qword advise.m_nop - d_ca_nodst_tbl, d_cm_dmb - d_ca_nodst_tbl, d_cm_dsb - d_ca_nodst_tbl, d_cm_isb - d_ca_nodst_tbl, advise.m_stp - d_ca_nodst_tbl, d_cm_stnp - d_ca_nodst_tbl
	qword d_cm_msr - d_ca_nodst_tbl, d_cm_dc - d_ca_nodst_tbl, d_cm_ic - d_ca_nodst_tbl, d_cm_at - d_ca_nodst_tbl, d_cm_tlbi - d_ca_nodst_tbl, d_cm_prfm - d_ca_nodst_tbl, d_cm_prfum - d_ca_nodst_tbl
	qword d_cm_stlr - d_ca_nodst_tbl, d_cm_stlrb - d_ca_nodst_tbl, d_cm_stlrh - d_ca_nodst_tbl, d_cm_sturb - d_ca_nodst_tbl, d_cm_sturh - d_ca_nodst_tbl, d_cm_sttr - d_ca_nodst_tbl, d_cm_sttrb - d_ca_nodst_tbl, d_cm_sttrh - d_ca_nodst_tbl
	qword d_cm_clrex - d_ca_nodst_tbl, d_cm_yield - d_ca_nodst_tbl, d_cm_wfe - d_ca_nodst_tbl, d_cm_wfi - d_ca_nodst_tbl, d_cm_sev - d_ca_nodst_tbl, d_cm_sevl - d_ca_nodst_tbl, d_cm_sys - d_ca_nodst_tbl, 0
d_ca_pair_ld_tbl:
	qword advise.m_ldp - d_ca_pair_ld_tbl, d_cm_ldnp - d_ca_pair_ld_tbl, d_cm_ldxp - d_ca_pair_ld_tbl, d_cm_ldaxp - d_ca_pair_ld_tbl, d_cm_ldpsw - d_ca_pair_ld_tbl, 0
d_ca_rd0_tbl:
	qword advise.m_cmp - d_ca_rd0_tbl, advise.m_cmn - d_ca_rd0_tbl, advise.m_tst - d_ca_rd0_tbl, d_cm_ccmp - d_ca_rd0_tbl, d_cm_ccmn - d_ca_rd0_tbl
	qword advise.m_cbz - d_ca_rd0_tbl, advise.m_cbnz - d_ca_rd0_tbl, advise.m_tbz - d_ca_rd0_tbl, advise.m_tbnz - d_ca_rd0_tbl, d_cm_br - d_ca_rd0_tbl, d_cm_blr - d_ca_rd0_tbl
	qword advise.m_str - d_ca_rd0_tbl, advise.m_strb - d_ca_rd0_tbl, advise.m_strh - d_ca_rd0_tbl, advise.m_stur - d_ca_rd0_tbl, d_cm_sturb - d_ca_rd0_tbl, d_cm_sturh - d_ca_rd0_tbl
	qword d_cm_stlr - d_ca_rd0_tbl, d_cm_stlrb - d_ca_rd0_tbl, d_cm_stlrh - d_ca_rd0_tbl, d_cm_sttr - d_ca_rd0_tbl, d_cm_sttrb - d_ca_rd0_tbl, d_cm_sttrh - d_ca_rd0_tbl
	qword advise.m_stp - d_ca_rd0_tbl, d_cm_stnp - d_ca_rd0_tbl, 0
d_cx_wo0_tbl:
	qword advise.m_mov - d_cx_wo0_tbl, advise.xm_lea - d_cx_wo0_tbl, advise.xm_movzx - d_cx_wo0_tbl, advise.xm_movsx - d_cx_wo0_tbl, advise.xm_movsxd - d_cx_wo0_tbl, advise.xm_pop - d_cx_wo0_tbl
	qword d_xm_bsf - d_cx_wo0_tbl, d_xm_bsr - d_cx_wo0_tbl, d_xm_lzcnt - d_cx_wo0_tbl, d_xm_tzcnt - d_cx_wo0_tbl, d_xm_popcnt - d_cx_wo0_tbl
	qword d_xm_movd - d_cx_wo0_tbl, d_xm_movq - d_cx_wo0_tbl, d_xm_vmovd - d_cx_wo0_tbl, d_xm_vmovq - d_cx_wo0_tbl
	qword d_xm_pmovmskb - d_cx_wo0_tbl, d_xm_vpmovmskb - d_cx_wo0_tbl, d_xm_movmskps - d_cx_wo0_tbl, d_xm_movmskpd - d_cx_wo0_tbl, d_xm_vmovmskps - d_cx_wo0_tbl, d_xm_vmovmskpd - d_cx_wo0_tbl
	qword d_xm_cvtss2si - d_cx_wo0_tbl, d_xm_cvtsd2si - d_cx_wo0_tbl, d_xm_cvttss2si - d_cx_wo0_tbl, d_xm_cvttsd2si - d_cx_wo0_tbl
	qword d_xm_vcvtss2si - d_cx_wo0_tbl, d_xm_vcvtsd2si - d_cx_wo0_tbl, d_xm_vcvttss2si - d_cx_wo0_tbl, d_xm_vcvttsd2si - d_cx_wo0_tbl
	qword d_xm_in - d_cx_wo0_tbl, d_xm_rdrand - d_cx_wo0_tbl, d_xm_rdseed - d_cx_wo0_tbl, d_xm_rdpid - d_cx_wo0_tbl
	qword d_xm_andn - d_cx_wo0_tbl, d_xm_bextr - d_cx_wo0_tbl, d_xm_bzhi - d_cx_wo0_tbl, d_xm_mulx - d_cx_wo0_tbl, d_xm_pdep - d_cx_wo0_tbl, d_xm_pext - d_cx_wo0_tbl
	qword d_xm_rorx - d_cx_wo0_tbl, d_xm_sarx - d_cx_wo0_tbl, d_xm_shlx - d_cx_wo0_tbl, d_xm_shrx - d_cx_wo0_tbl, d_xm_movbe - d_cx_wo0_tbl
	qword d_xm_pextrb - d_cx_wo0_tbl, d_xm_pextrw - d_cx_wo0_tbl, d_xm_pextrd - d_cx_wo0_tbl, d_xm_pextrq - d_cx_wo0_tbl
	qword d_xm_vpextrb - d_cx_wo0_tbl, d_xm_vpextrw - d_cx_wo0_tbl, d_xm_vpextrd - d_cx_wo0_tbl, d_xm_vpextrq - d_cx_wo0_tbl, 0
d_ca_lse_tbl:
	qword d_cm_casp - d_ca_lse_tbl,   2
	qword d_cm_cas - d_ca_lse_tbl,    1
	qword d_cm_swp - d_ca_lse_tbl,    3
	qword d_cm_ldadd - d_ca_lse_tbl,  3
	qword d_cm_ldclr - d_ca_lse_tbl,  3
	qword d_cm_ldeor - d_ca_lse_tbl,  3
	qword d_cm_ldset - d_ca_lse_tbl,  3
	qword d_cm_ldsmax - d_ca_lse_tbl, 3
	qword d_cm_ldsmin - d_ca_lse_tbl, 3
	qword d_cm_ldumax - d_ca_lse_tbl, 3
	qword d_cm_ldumin - d_ca_lse_tbl, 3
	qword d_cm_stadd - d_ca_lse_tbl,  4
	qword d_cm_stclr - d_ca_lse_tbl,  4
	qword d_cm_steor - d_ca_lse_tbl,  4
	qword d_cm_stset - d_ca_lse_tbl,  4
	qword d_cm_stsmax - d_ca_lse_tbl, 4
	qword d_cm_stsmin - d_ca_lse_tbl, 4
	qword d_cm_stumax - d_ca_lse_tbl, 4
	qword d_cm_stumin - d_ca_lse_tbl, 4
	qword 0, 0
d_cx_noflg_tbl:
	qword advise.m_mov - d_cx_noflg_tbl, advise.xm_movzx - d_cx_noflg_tbl, advise.xm_movsx - d_cx_noflg_tbl, advise.xm_movsxd - d_cx_noflg_tbl, advise.xm_lea - d_cx_noflg_tbl, advise.m_nop - d_cx_noflg_tbl, d_xm_bswap - d_cx_noflg_tbl
	qword d_xm_sfence - d_cx_noflg_tbl, d_xm_lfence - d_cx_noflg_tbl, d_xm_mfence - d_cx_noflg_tbl, d_xm_pause - d_cx_noflg_tbl
	qword d_xm_clflush - d_cx_noflg_tbl, d_xm_clflushopt - d_cx_noflg_tbl, d_xm_clwb - d_cx_noflg_tbl, d_xm_wbinvd - d_cx_noflg_tbl, d_xm_invd - d_cx_noflg_tbl, d_xm_wbnoinvd - d_cx_noflg_tbl, d_xm_invlpg - d_cx_noflg_tbl, d_xm_invpcid - d_cx_noflg_tbl
	qword d_xm_prefetchnta - d_cx_noflg_tbl, d_xm_prefetcht0 - d_cx_noflg_tbl, d_xm_prefetcht1 - d_cx_noflg_tbl, d_xm_prefetcht2 - d_cx_noflg_tbl, d_xm_prefetchw - d_cx_noflg_tbl
	qword d_xm_wrmsr - d_cx_noflg_tbl, d_xm_xsetbv - d_cx_noflg_tbl
	qword d_xm_xsave - d_cx_noflg_tbl, d_xm_xsave64 - d_cx_noflg_tbl, d_xm_xsaveopt - d_cx_noflg_tbl, d_xm_xsaveopt64 - d_cx_noflg_tbl, d_xm_xsavec - d_cx_noflg_tbl, d_xm_xsavec64 - d_cx_noflg_tbl, d_xm_xsaves - d_cx_noflg_tbl, d_xm_xsaves64 - d_cx_noflg_tbl
	qword d_xm_xrstor - d_cx_noflg_tbl, d_xm_xrstor64 - d_cx_noflg_tbl, d_xm_xrstors - d_cx_noflg_tbl, d_xm_xrstors64 - d_cx_noflg_tbl
	qword d_xm_fxsave - d_cx_noflg_tbl, d_xm_fxsave64 - d_cx_noflg_tbl, d_xm_fxrstor - d_cx_noflg_tbl, d_xm_fxrstor64 - d_cx_noflg_tbl
	qword d_xm_movnti - d_cx_noflg_tbl, d_xm_crc32 - d_cx_noflg_tbl, d_xm_in - d_cx_noflg_tbl, d_xm_out - d_cx_noflg_tbl, 0
d_cx_nodst_tbl:
	qword advise.m_cmp - d_cx_nodst_tbl, advise.xm_test - d_cx_nodst_tbl, advise.m_nop - d_cx_nodst_tbl, d_xm_cld - d_cx_nodst_tbl, d_xm_std - d_cx_nodst_tbl
	qword d_xm_out - d_cx_nodst_tbl, d_xm_invpcid - d_cx_nodst_tbl, d_xm_bt - d_cx_nodst_tbl, 0

d_cm_svc:    byte "svc",0
d_cm_eret:   byte "eret",0
d_cm_eretaa: byte "eretaa",0
d_cm_eretab: byte "eretab",0
d_cm_adr:    byte "adr",0
d_cm_adrp:   byte "adrp",0
d_cm_br:     byte "br",0
d_cm_blr:    byte "blr",0
d_cm_ld1:    byte "ld1",0
d_cm_st1:    byte "st1",0
d_cm_ccmp:   byte "ccmp",0
d_cm_ccmn:   byte "ccmn",0
d_cm_adcs:   byte "adcs",0
d_cm_sbcs:   byte "sbcs",0
d_cm_bics:   byte "bics",0
d_cm_fcmp:   byte "fcmp",0
d_cm_fcmpe:  byte "fcmpe",0
d_cm_fccmp:  byte "fccmp",0
d_cm_fccmpe: byte "fccmpe",0
d_cm_ngcs:   byte "ngcs",0
d_cm_ldrsb:  byte "ldrsb",0
d_cm_ldrsh:  byte "ldrsh",0
d_cm_dmb:    byte "dmb",0
d_cm_dsb:    byte "dsb",0
d_cm_isb:    byte "isb",0
d_cm_stnp:   byte "stnp",0
d_cm_ldnp:   byte "ldnp",0
d_cm_ldxp:   byte "ldxp",0
d_cm_ldaxp:  byte "ldaxp",0
d_cm_ldpsw:  byte "ldpsw",0
d_cm_msr:    byte "msr",0
d_cm_dc:     byte "dc",0
d_cm_ic:     byte "ic",0
d_cm_at:     byte "at",0
d_cm_tlbi:   byte "tlbi",0
d_cm_prfm:   byte "prfm",0
d_cm_prfum:  byte "prfum",0
d_cm_stlr:   byte "stlr",0
d_cm_stlrb:  byte "stlrb",0
d_cm_stlrh:  byte "stlrh",0
d_cm_sturb:  byte "sturb",0
d_cm_sturh:  byte "sturh",0
d_cm_sttr:   byte "sttr",0
d_cm_sttrb:  byte "sttrb",0
d_cm_sttrh:  byte "sttrh",0
d_cm_clrex:  byte "clrex",0
d_cm_yield:  byte "yield",0
d_cm_wfe:    byte "wfe",0
d_cm_wfi:    byte "wfi",0
d_cm_sev:    byte "sev",0
d_cm_sevl:   byte "sevl",0
d_cm_sys:    byte "sys",0
d_cm_casp:   byte "casp",0
d_cm_cas:    byte "cas",0
d_cm_swp:    byte "swp",0
d_cm_ldadd:  byte "ldadd",0
d_cm_ldclr:  byte "ldclr",0
d_cm_ldeor:  byte "ldeor",0
d_cm_ldset:  byte "ldset",0
d_cm_ldsmax: byte "ldsmax",0
d_cm_ldsmin: byte "ldsmin",0
d_cm_ldumax: byte "ldumax",0
d_cm_ldumin: byte "ldumin",0
d_cm_stadd:  byte "stadd",0
d_cm_stclr:  byte "stclr",0
d_cm_steor:  byte "steor",0
d_cm_stset:  byte "stset",0
d_cm_stsmax: byte "stsmax",0
d_cm_stsmin: byte "stsmin",0
d_cm_stumax: byte "stumax",0
d_cm_stumin: byte "stumin",0
d_xm_syscall:     byte "syscall",0
d_xm_iretq:       byte "iretq",0
d_xm_iret:        byte "iret",0
d_xm_iretd:       byte "iretd",0
d_xm_iretw:       byte "iretw",0
d_xm_sysretq:     byte "sysretq",0
d_xm_sysret:      byte "sysret",0
d_xm_movsb:       byte "movsb",0
d_xm_stosb:       byte "stosb",0
d_xm_cpuid:       byte "cpuid",0
d_xm_xgetbv:      byte "xgetbv",0
d_xm_rdmsr:       byte "rdmsr",0
d_xm_rdtsc:       byte "rdtsc",0
d_xm_rdpmc:       byte "rdpmc",0
d_xm_rdtscp:      byte "rdtscp",0
d_xm_cmpxchg:     byte "cmpxchg",0
d_xm_cmpxchg8b:   byte "cmpxchg8b",0
d_xm_cmpxchg16b:  byte "cmpxchg16b",0
d_xm_div:         byte "div",0
d_xm_idiv:        byte "idiv",0
d_xm_xchg:        byte "xchg",0
d_xm_xadd:        byte "xadd",0
d_xm_movdqu:      byte "movdqu",0
d_xm_movdqa:      byte "movdqa",0
d_xm_movups:      byte "movups",0
d_xm_movaps:      byte "movaps",0
d_xm_ucomiss:     byte "ucomiss",0
d_xm_ucomisd:     byte "ucomisd",0
d_xm_comiss:      byte "comiss",0
d_xm_comisd:      byte "comisd",0
xm_ptest:         byte "ptest",0
d_xm_vzeroall:    byte "vzeroall",0
d_xm_vzeroupper:  byte "vzeroupper",0
d_xm_bswap:       byte "bswap",0
d_xm_cld:         byte "cld",0
d_xm_std:         byte "std",0
d_xm_pushfq:      byte "pushfq",0
d_xm_popfq:       byte "popfq",0
d_xm_pushf:       byte "pushf",0
d_xm_popf:        byte "popf",0
d_xm_pushfw:      byte "pushfw",0
d_xm_popfw:       byte "popfw",0
d_xm_pushfd:      byte "pushfd",0
d_xm_popfd:       byte "popfd",0
d_xm_sfence:      byte "sfence",0
d_xm_lfence:      byte "lfence",0
d_xm_mfence:      byte "mfence",0
d_xm_pause:       byte "pause",0
d_xm_clflush:     byte "clflush",0
d_xm_clflushopt:  byte "clflushopt",0
d_xm_clwb:        byte "clwb",0
d_xm_wbinvd:      byte "wbinvd",0
d_xm_invd:        byte "invd",0
d_xm_wbnoinvd:    byte "wbnoinvd",0
d_xm_invlpg:      byte "invlpg",0
d_xm_invpcid:     byte "invpcid",0
d_xm_prefetchnta: byte "prefetchnta",0
d_xm_prefetcht0:  byte "prefetcht0",0
d_xm_prefetcht1:  byte "prefetcht1",0
d_xm_prefetcht2:  byte "prefetcht2",0
d_xm_prefetchw:   byte "prefetchw",0
d_xm_wrmsr:       byte "wrmsr",0
d_xm_xsetbv:      byte "xsetbv",0
d_xm_xsave:       byte "xsave",0
d_xm_xsave64:     byte "xsave64",0
d_xm_xsaveopt:    byte "xsaveopt",0
d_xm_xsaveopt64:  byte "xsaveopt64",0
d_xm_xsavec:      byte "xsavec",0
d_xm_xsavec64:    byte "xsavec64",0
d_xm_xsaves:      byte "xsaves",0
d_xm_xsaves64:    byte "xsaves64",0
d_xm_xrstor:      byte "xrstor",0
d_xm_xrstor64:    byte "xrstor64",0
d_xm_xrstors:     byte "xrstors",0
d_xm_xrstors64:   byte "xrstors64",0
d_xm_fxsave:      byte "fxsave",0
d_xm_fxsave64:    byte "fxsave64",0
d_xm_fxrstor:     byte "fxrstor",0
d_xm_fxrstor64:   byte "fxrstor64",0
d_xm_movnti:      byte "movnti",0
d_xm_crc32:       byte "crc32",0
d_xm_in:          byte "in",0
d_xm_out:         byte "out",0
d_xm_bt:          byte "bt",0
d_xm_jrcxz:       byte "jrcxz",0
d_xm_jecxz:       byte "jecxz",0
d_xm_jcxz:        byte "jcxz",0
d_xm_loop:        byte "loop",0
d_xm_loope:       byte "loope",0
d_xm_loopz:       byte "loopz",0
d_xm_loopne:      byte "loopne",0
d_xm_loopnz:      byte "loopnz",0
d_xm_cqo:         byte "cqo",0
d_xm_cdq:         byte "cdq",0
d_xm_cwd:         byte "cwd",0
d_xm_cbw:         byte "cbw",0
d_xm_cwde:        byte "cwde",0
d_xm_cdqe:        byte "cdqe",0
d_xm_leave:       byte "leave",0
d_xm_imul:        byte "imul",0
d_xm_p_movs:      byte "movs",0
d_xm_p_stos:      byte "stos",0
d_xm_p_lods:      byte "lods",0
d_xm_p_scas:      byte "scas",0
d_xm_p_cmps:      byte "cmps",0
d_xm_bsf:         byte "bsf",0
d_xm_bsr:         byte "bsr",0
d_xm_lzcnt:       byte "lzcnt",0
d_xm_tzcnt:       byte "tzcnt",0
d_xm_popcnt:      byte "popcnt",0
d_xm_movd:        byte "movd",0
d_xm_movq:        byte "movq",0
d_xm_vmovd:       byte "vmovd",0
d_xm_vmovq:       byte "vmovq",0
d_xm_pmovmskb:    byte "pmovmskb",0
d_xm_vpmovmskb:   byte "vpmovmskb",0
d_xm_movmskps:    byte "movmskps",0
d_xm_movmskpd:    byte "movmskpd",0
d_xm_vmovmskps:   byte "vmovmskps",0
d_xm_vmovmskpd:   byte "vmovmskpd",0
d_xm_cvtss2si:    byte "cvtss2si",0
d_xm_cvtsd2si:    byte "cvtsd2si",0
d_xm_cvttss2si:   byte "cvttss2si",0
d_xm_cvttsd2si:   byte "cvttsd2si",0
d_xm_vcvtss2si:   byte "vcvtss2si",0
d_xm_vcvtsd2si:   byte "vcvtsd2si",0
d_xm_vcvttss2si:  byte "vcvttss2si",0
d_xm_vcvttsd2si:  byte "vcvttsd2si",0
d_xm_rdrand:      byte "rdrand",0
d_xm_rdseed:      byte "rdseed",0
d_xm_rdpid:       byte "rdpid",0
d_xm_andn:        byte "andn",0
d_xm_bextr:       byte "bextr",0
d_xm_bzhi:        byte "bzhi",0
d_xm_mulx:        byte "mulx",0
d_xm_pdep:        byte "pdep",0
d_xm_pext:        byte "pext",0
d_xm_rorx:        byte "rorx",0
d_xm_sarx:        byte "sarx",0
d_xm_shlx:        byte "shlx",0
d_xm_shrx:        byte "shrx",0
d_xm_movbe:       byte "movbe",0
d_xm_pextrb:      byte "pextrb",0
d_xm_pextrw:      byte "pextrw",0
d_xm_pextrd:      byte "pextrd",0
d_xm_pextrq:      byte "pextrq",0
d_xm_vpextrb:     byte "vpextrb",0
d_xm_vpextrw:     byte "vpextrw",0
d_xm_vpextrd:     byte "vpextrd",0
d_xm_vpextrq:     byte "vpextrq",0

d_r_cviol:   byte "contract-violation", 0
d_r_cunpr:   byte "contract-unproven", 0
d_r_w64_probe: byte "win64-stack-probe-missing", 0
d_xm_lea:      byte "lea", 0
d_xm_call:     byte "call", 0
d_s_chkstk:    byte "__chkstk", 0
d_s_chkstk_ms: byte "___chkstk_ms", 0
d_s_w64p_1:    byte "Function `", 0
d_s_w64p_2:    byte "` allocates ", 0
d_s_w64p_3:    byte " own stack bytes on Win64 (>= 4096) without a 4096-byte guard-page probe loop.", 0
d_s_w64p_act:  byte "unprobed Win64 stack frame >= 4096 bytes", 0
d_s_w64p_can:  byte "probe every 4096-byte page downward before subtracting rsp/sp", 0
d_s_w64p_evs:  byte "Windows stack guard page requires touching each 4 KiB page in order", 0
d_s_w64p_cs:   byte "Win64 ABI safety (prevents silent STATUS_STACK_OVERFLOW)", 0
d_r_x18:       byte "platform-reg-x18", 0
d_s_x18_msg:   byte "Writes or declares clobber on platform-reserved register `x18` (`darwin_a64`/`win64_a64` OS TLS/TEB register).", 0
d_s_x18_act:   byte "modification or clobber declaration of x18/w18", 0
d_s_x18_can:   byte "never write x18/w18 on darwin_a64 or win64_a64 (TEB reads via [x18, #off] are permitted on win64_a64)", 0
d_s_x18_evs:   byte "x18 is OS-reserved for TLS/TEB; async signals/SEH observe corrupted x18 even if saved/restored", 0
d_s_x18_cs:    byte "ABI safety (prevents macOS/Windows ARM64 crash)", 0
d_r_redzone:   byte "red-zone-violation", 0
d_s_rz_msg:    byte "Memory access below stack pointer exceeds this ABI's red zone (abi.RED_ZONE).", 0
d_s_rz_act:    byte "SP/RSP-relative memory access below ABI red zone", 0
d_s_rz_can:    byte "allocate stack space (sub rsp/sp or frame locals) before accessing below SP", 0
d_s_rz_evs:    byte "async signals, interrupts, or SEH overwrite memory below the ABI red zone", 0
d_s_rz_cs:     byte "ABI safety (prevents async stack corruption)", 0
d_r_w64_noshadow: byte "win64-missing-shadow-space", 0
d_s_ns_msg:    byte "External/callback call on `win64_x64` without 32 bytes of caller-allocated shadow space (stack depth < 32).", 0
d_s_ns_act:    byte "Win64 external/callback call with < 32 bytes allocated", 0
d_s_ns_can:    byte "allocate >= 32 bytes of shadow space (e.g. `frame ... align 16` with `invoke` or `sub rsp, 40`)", 0
d_s_ns_evs:    byte "Win64 ABI permits callees to spill rcx/rdx/r8/r9 into [rsp+8..32] above return address", 0
d_s_ns_cs:     byte "Win64 ABI safety (prevents caller stack corruption)", 0
d_r_call_align: byte "call-stack-unaligned", 0
d_s_ca_msg:    byte "Stack pointer does not satisfy abi.STACK_ALIGN at call site (account for the return address on x86).", 0
d_s_ca_act:    byte "misaligned stack pointer at call instruction", 0
d_s_ca_can:    byte "align the stack to abi.STACK_ALIGN before the call", 0
d_s_ca_evs:    byte "call-site alignment is part of the target ABI", 0
d_s_ca_cs:     byte "ABI safety (prevents aligned-SIMD crash in callee)", 0
d_s_empty:   byte "", 0
d_s_semi:    byte "; ", 0
d_s_ct_unpl1: byte "contract target label '", 0
d_s_ct_unpl2: byte "' is not placed in the assembled image", 0
d_s_ct_data:  byte "control flow falls into non-instruction data/padding", 0
d_s_ct_indir: byte "indirect control transfer cannot be statically verified", 0
d_s_ct_uncon: byte "calls uncontracted routine", 0
d_s_ct_unres: byte "unresolvable branch target", 0
d_s_ct_dynsp: byte "dynamic stack pointer adjustment", 0
d_s_ct_sr_raw: byte "stack-reset requires naked/raw_entry contract", 0
d_s_ct_sr_bad: byte "malformed advise:stack-reset annotation", 0
d_s_ct_ncsp:  byte "non-constant stack offset", 0
d_s_ct_stack_args: byte "stack-relative access exceeds declared stack_args footprint", 0
d_s_ct_sconf: byte "inconsistent stack depth at control-flow merge", 0
d_s_ct_eof:   byte "control falls off end of program", 0
d_s_ct_tail_snet: byte "tail callee lacks stack_net declaration", 0
d_s_ct_steps: byte "analysis step limit reached", 0
d_s_ct_s1:    byte " (steps=", 0
d_s_ct_s2:    byte ", blocks=", 0
d_s_ct_s3:    byte ", edges=", 0
d_s_ct_noret: byte "no reachable `ret` observed along modeled paths", 0
d_s_ct_p1:    byte "actual clobbers {", 0
d_s_ct_p2:    byte "} subset of permitted {", 0
d_s_ct_p3:    byte "}; stack peak=", 0
d_s_ct_p4:    byte ", net=", 0
d_s_ct_vreg1: byte "unpermitted register clobber (", 0
d_s_ct_vflg:  byte "unpermitted flags clobber", 0
d_s_ct_vsm1:  byte "peak stack ", 0
d_s_ct_vsm2:  byte " exceeds stack_max ", 0
d_s_ct_vsn1:  byte "net stack displacement ", 0
d_s_ct_vsn2:  byte " != expected ", 0
d_s_ct_vnr:   byte "noreturn routine reaches `ret`", 0
d_s_ct_read_unspec: byte "meaningful read of undefined or unspecified register", 0
d_s_ct_at:    byte " at ", 0
d_s_ct_clob1: byte " (clobbered by ", 0
d_s_ct_clob2: byte " at line ", 0
d_s_ct_call_input: byte "call reads an unavailable contract input", 0
d_s_ct_output_missing: byte "contract output lacks a defined or preserved value on return", 0
d_s_ct_cleanup: byte "stack_net violates i386 C argument cleanup (check abi.SRET_POP)", 0
d_s_ct_missing_args: byte "caller has fewer stack argument bytes than required by stack_args", 0
d_s_ct_preserve: byte "callee-saved GP register is not preserved at the i386 C boundary", 0
d_s_ct_underflow: byte "stack pointer moves past the entry return address", 0
d_s_ct_ret_stack: byte "ret requires the entry return address at the top of the stack", 0
d_s_ct_call_underflow: byte "callee cleanup makes stack depth negative", 0
d_s_ct_tail_frame: byte "tail call requires an empty stack frame", 0
d_s_ct_tail_footprint: byte "tail call stack footprint exceeds caller stack_args", 0
d_s_ct_cb_viol: byte "callback contract mismatch when populating callback slot", 0
d_s_ct_cb_unp:  byte "untyped or uncontracted callback stored into callback slot", 0
d_s_ct_jt_bad:  byte "jump table missing, writable, empty, or contains non-local target", 0
d_s_cb_vt_ok:   byte "callback vtable entries satisfy declared callback contracts", 0
d_s_cb_vt_viol: byte "callback vtable entry violates declared callback contract", 0
d_s_cb_vt_unp:  byte "callback vtable entry is uncontracted or untyped", 0
d_s_cb_data_nm: byte "callback_data", 0
d_s_reg_data:   byte "data", 0
d_s_reg_bss:    byte "bss", 0
d_s_cv_m1:    byte "Contract VIOLATED for `", 0
d_s_cu_m1:    byte "Contract UNPROVEN for `", 0
d_s_ct_none:  byte "none", 0
d_s_ct_volgp: byte "abi.volatile_gp", 0
d_s_ct_comma: byte ", ", 0
d_s_ct_flags: byte "flags", 0
d_s_kw_clob:  byte "clobbers", 0
d_s_kw_smax:  byte "stack_max", 0
d_s_rep_clob: byte "clobbers ", 0
d_s_rep_clob2: byte "clobbers  ", 0
d_s_rep_smax: byte "stack_max ", 0
d_s_r_arg0:   byte "abi.arg0", 0
d_s_r_arg1:   byte "abi.arg1", 0
d_s_r_arg2:   byte "abi.arg2", 0
d_s_r_arg3:   byte "abi.arg3", 0
d_s_r_arg4:   byte "abi.arg4", 0
d_s_r_arg5:   byte "abi.arg5", 0
d_s_r_ret0:   byte "abi.ret0", 0
d_s_r_ret1:   byte "abi.ret1", 0
d_s_r_t0:     byte "abi.t0", 0
d_s_r_t1:     byte "abi.t1", 0
align 8
tbl_lift:
	qword sapphire.AR_ARGUMENTS + 0, d_s_r_arg0 - (tbl_lift + 0)
	qword sapphire.AR_ARGUMENTS + 1, d_s_r_arg1 - (tbl_lift + 16)
	qword sapphire.AR_ARGUMENTS + 2, d_s_r_arg2 - (tbl_lift + 32)
	qword sapphire.AR_ARGUMENTS + 3, d_s_r_arg3 - (tbl_lift + 48)
	qword sapphire.AR_ARGUMENTS + 4, d_s_r_arg4 - (tbl_lift + 64)
	qword sapphire.AR_ARGUMENTS + 5, d_s_r_arg5 - (tbl_lift + 80)
	qword sapphire.AR_RETURNS + 0, d_s_r_ret0 - (tbl_lift + 96)
	qword sapphire.AR_RETURNS + 1, d_s_r_ret1 - (tbl_lift + 112)
	qword sapphire.AR_TEMPORARIES + 0, d_s_r_t0 - (tbl_lift + 128)
	qword sapphire.AR_TEMPORARIES + 1, d_s_r_t1 - (tbl_lift + 144)
	qword 0, 0
d_s_cv_m2:    byte "`: ", 0
d_s_cv_cs:    byte "contract verification: VIOLATED (0 bytes emitted)", 0
d_s_cu_cs:    byte "contract verification: UNPROVEN (distinct from PROVEN and VIOLATED)", 0
d_s_cu_can:   byte "add contracts to direct callees or simplify dynamic stack/indirect transfers", 0
