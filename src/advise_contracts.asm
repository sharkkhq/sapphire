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
	by_sym: u64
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
	platform: u64
end
assert ContractCheckCtx.SIZE == 1368
CCC_PLATFORM = ContractCheckCtx.platform
CCC_PROFILE = ContractCheckCtx.profile
CCC_X86_GP = ContractCheckCtx.x86_gp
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
CCC_BY_SYM = ContractCheckCtx.by_sym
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
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 112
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

contract cc_enqueue_merge
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract cc_apply_call_effects
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract cc_check_i386_stack_reads
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract cc_check_i386_preserve
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract cc_do_ret
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 352
	stack_net 0
end

contract cc_propagate
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 320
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

contract cc_step_a64_ctrl
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract cc_step_x86_ctrl
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract cc_try_jumptable
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract cc_eval_and_report
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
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

contract sym_matches_only
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract lift_gp_mask_for
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract lift_gp_mask_portable
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract try_build_contract_repair
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract cc_capture_query_state
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract cc_step_a64_mem
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract cc_step_a64_gen
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract cc_step_x86_mem
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end
contract cc_step_x86_gen
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract cc_check_redzone
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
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
					idx = mem64[state + sapphire.ST_CT_HT_MASK]
					movi @a0, 0x811c9dc5
					movi @t1, 0x01000193
					a0:32 ~= mod_idx:32
					a0:32 *= t1:32
					a1 = sym_name
					t0:32 = mem8[a1]
					while t0:32 ~= 0 do
						a0:32 ~= t0:32
						a0:32 *= t1:32
						a1 += 1
						t0:32 = mem8[a1]
					end
					a0 &= idx
					.fcf_htp:
					t0:32 = mem32[ct_len + a0 * 4]
					if t0:32 == 0 then
						r0 = 0
						goto .fcf_done
					end
					t0 -= 1
					t1 = sapphire.CT_SIZE
					t0 *= t1
					t0 += ct_arr
					t1 = mem64[t0 + sapphire.CT_MOD]
					if t1 == mod_idx then
						a1 = mem64[t0 + sapphire.CT_NAME]
						if a1 == sym_name then
							r0 = t0
							goto .fcf_done
						end
						mem64[stack + frame.cur_ct] = t0
						t0 = a0
						a0 = a1
						a1 = sym_name
						invoke sys.streq
						if r0 ~= 0 then
							r0 = mem64[stack + frame.cur_ct]
							goto .fcf_done
						end
						a0 = t0
					end
					a0 += 1
					a0 &= idx
					goto .fcf_htp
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
// find_adv_annot_at(arg0=file, arg1=line, arg2=kw_cstr, arg3=kw_len) -> ret0=arg_cstr or 0
// Searches ST_ADV_IGNORES for `// <kw> <arg>` on (file, line) and returns pointer to <arg>.
find_adv_annot_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ign_arr @ abi.s0, ign_len @ abi.s1, idx @ abi.s2
		let rec @ abi.s3, txt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, line: u64, kw: u64, kw_len: u64), align 16
			mem64[stack + frame.file] = a0
			mem64[stack + frame.line] = a1
			mem64[stack + frame.kw] = a2
			mem64[stack + frame.kw_len] = a3
			if a0 == 0 then
				r0 = 0
				goto .faa_done
			end
			ign_arr = mem64[state + sapphire.ST_ADV_IGNORES]
			ign_len = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
			if ign_arr == 0 then
				r0 = 0
				goto .faa_done
			end
			idx = 0
			while idx <s ign_len do
				t0 = sapphire.AI_IGN_SIZE
				rec = idx
				rec *= t0
				rec += ign_arr
				t0 = mem64[rec + sapphire.AI_IGN_LINE]
				t1 = mem64[stack + frame.line]
				if t0 == t1 then
					a0 = mem64[rec + sapphire.AI_IGN_FILE]
					a1 = mem64[stack + frame.file]
					invoke sys.streq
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
						if t0 == 0 then
							r0 = txt
							goto .faa_done
						elseif t0 == 13 then
							r0 = txt
							goto .faa_done
						end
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
				idx += 1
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
		t0 = mem64[fn_ct + sapphire.CT_ABI]
		t1 = mem64[cb_ct + sapphire.CT_ABI]
		if t0 ~= t1 then
			goto .csc_no
		end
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
				addr.near @a1, advise.m_mul
				invoke sys.streq
				if r0 ~= 0 then
					acc = mem64[cst + advise.CS_UNSP_GP]
					acc &= 1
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
			t0 = mem32[src + advise.CS_NSLOTS]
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
			// Intersect CS_REG_SYM[0..31]
			a2 = dst
			a2 += advise.CS_REG_SYM
			a3 = src
			a3 += advise.CS_REG_SYM
			a0 = 0
			while a0 <s 32 do
				t0 = mem64[a2 + a0 * 8]
				if t0 ~= 0 then
					t1 = mem64[a3 + a0 * 8]
					if t0 ~= t1 then
						t0 = 0
						mem64[a2 + a0 * 8] = t0
						changed = 1
					end
				end
				a0 += 1
			end
			r0 = changed
			r1 = 0
			.csm_done:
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
// check_contracts Modular Helpers (operating on ContractCheckCtx* in arg0)
// ============================================================================
align 4
// cc_enqueue_merge(arg0=ContractCheckCtx*, arg1=target_stmt_idx)
cc_enqueue_merge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, tgt @ abi.s1, first_v @ abi.s2, chg @ abi.s3, slot @ abi.s4
		assert_distinct t0, r1
		assert_distinct t1, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ccc = a0
			tgt = a1
			// Look up target's generation-indexed pool slot: pool_map[tgt] = (slot << 32) | gen
			a2 = mem64[ccc + CCC_POOL_MAP]
			t0 = mem64[ccc + CCC_EDGES]
			t0 += 1
			mem64[ccc + CCC_EDGES] = t0
			a3 = mem64[a2 + tgt * 8]
			t0 = mem64[ccc + CCC_CUR + advise.CS_VISITED]
			t1:32 = a3:32
			if t1:32 ~= t0:32 then
				// First visit to tgt in this contract: allocate next pool slot
				slot = mem64[ccc + CCC_POOL_LEN]
				a4 = mem64[ccc + CCC_POOL_CAP]
				if slot >=s a4 then
					// Grow pool_states & pool_clob by 2x
					a4 <<= 1
					mem64[ccc + CCC_POOL_CAP] = a4
					t0 = advise.CS_SIZE
					a0 = a4
					a0 *= t0
					invoke sys.alloc
					a1 = mem64[ccc + CCC_STATES]
					mem64[ccc + CCC_STATES] = r0
					a2 = slot
					t0 = advise.CS_SIZE
					a2 *= t0
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						t0 = mem64[a1 + 8]
						mem64[a3 + 8] = t0
						t0 = mem64[a1 + 16]
						mem64[a3 + 16] = t0
						t0 = mem64[a1 + 24]
						mem64[a3 + 24] = t0
						a1 += 32
						a3 += 32
						a2 -= 32
					end
					a0 = mem64[ccc + CCC_POOL_CAP]
					a0 <<= 9
					invoke sys.alloc
					a1 = mem64[ccc + CCC_CLOB_STATES]
					mem64[ccc + CCC_CLOB_STATES] = r0
					a2 = slot
					a2 <<= 9
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						t0 = mem64[a1 + 8]
						mem64[a3 + 8] = t0
						t0 = mem64[a1 + 16]
						mem64[a3 + 16] = t0
						t0 = mem64[a1 + 24]
						mem64[a3 + 24] = t0
						a1 += 32
						a3 += 32
						a2 -= 32
					end
				end
				t1 = slot
				t1 += 1
				mem64[ccc + CCC_POOL_LEN] = t1
				t0 = mem64[ccc + CCC_CUR + advise.CS_VISITED]
				t1 = slot
				t1 <<= 32
				t1 |= t0
				a2 = mem64[ccc + CCC_POOL_MAP]
				mem64[a2 + tgt * 8] = t1
				first_v = 1
				t0 = advise.CS_SIZE
				a0 = slot
				a0 *= t0
				t1 = mem64[ccc + CCC_STATES]
				a0 += t1
				a1 = ccc
				a1 += CCC_CUR
				invoke cstate_copy
				chg = 1
			else
				slot = a3
				slot >>= 32
				first_v = 0
				t0 = advise.CS_SIZE
				a0 = slot
				a0 *= t0
				t1 = mem64[ccc + CCC_STATES]
				a0 += t1
				a1 = ccc
				a1 += CCC_CUR
				invoke cstate_merge
				chg = r0
				if r1 ~= 0 then
					t0 = mem64[ccc + CCC_ANY_UNPROV]
					if t0 == 0 then
						t0 = 1
						mem64[ccc + CCC_ANY_UNPROV] = t0
						mem64[ccc + CCC_UNPROV_STMT] = tgt
						addr.near @t0, d_s_ct_sconf
						mem64[ccc + CCC_UNPROV_RSN] = t0
					end
					goto .cem_done
				end
			end
			// Merge CCC_CUR_CLOB (masked by CCC_CUR.CS_UNSP_GP) into CCC_CLOB_STATES[slot]
			a2 = slot
			a2 <<= 9
			t0 = mem64[ccc + CCC_CLOB_STATES]
			a2 += t0
			a4 = mem64[ccc + CCC_CUR + advise.CS_UNSP_GP]
			t0 = mem32[ccc + CCC_CUR + advise.CS_TEMP_UNSP]
			a4 |= t0
			if first_v ~= 0 then
				if a4 == 0 then
					// Fast-zero 512 bytes (16 * 32)
					a5 = 512
					t0 = 0
					while a5 ~= 0 do
						mem64[a2] = t0
						mem64[a2 + 8] = t0
						mem64[a2 + 16] = t0
						mem64[a2 + 24] = t0
						a2 += 32
						a5 -= 32
					end
				else
					a3 = mem64[ccc + CCC_CUR_CLOB]
					a5 = 32
					while a5 ~= 0 do
						t0 = a4
						t0 &= 1
						if t0 ~= 0 then
							a0 = mem64[a3]
							a1 = mem64[a3 + 8]
						else
							a0 = 0
							a1 = 0
						end
						mem64[a2] = a0
						mem64[a2 + 8] = a1
						a2 += 16
						a3 += 16
						a4 >>= 1
						a5 -= 1
					end
				end
			else
				if a4 ~= 0 then
					a3 = mem64[ccc + CCC_CUR_CLOB]
					a5 = 32
					while a4 ~= 0 do
						if a5 == 0 then
							break
						end
						t0 = a4
						t0 &= 1
						if t0 ~= 0 then
							a0 = mem64[a3]
							if a0 ~= 0 then
								a1 = mem64[a3 + 8]
								t0 = mem64[a2]
								if t0 == 0 then
									mem64[a2] = a0
									mem64[a2 + 8] = a1
									chg = 1
								elseif t0 ~= 1 then
									if t0 ~= a0 then
										t0 = 1
										mem64[a2] = t0
										t0 = 0
										mem64[a2 + 8] = t0
										chg = 1
									end
								end
							end
						end
						a2 += 16
						a3 += 16
						a4 >>= 1
						a5 -= 1
					end
				end
			end
			if chg ~= 0 then
				a0 = mem64[ccc + CCC_IN_WL]
				t0:32 = mem8[a0 + tgt]
				if t0:32 == 0 then
					t0 = 1
					mem8[a0 + tgt] = t0
					t0 = mem64[ccc + CCC_WL]
					t1 = mem64[ccc + CCC_WL_TAIL]
					mem64[t0 + t1 * 8] = tgt
					t1 += 1
					t0 = mem64[ccc + CCC_WL_CAP]
					if t1 == t0 then
						t1 = 0
					end
					mem64[ccc + CCC_WL_TAIL] = t1
				end
			end
			.cem_done:
		end
		ret
	end

align 4
// cc_apply_call_effects(arg0=ContractCheckCtx*, arg1=callee_ct, arg2=mode)
//   mode 0 = A64 bl / annotated blr
//   mode 1 = x86 call / annotated indirect call (+8 smax)
//   mode 2 = mech call/tail without +8 (skips CLOB_FLAGS & sdepth<0 check)
//   mode 3 = x86 mech call (+8 smax, skips CLOB_FLAGS & sdepth<0 check)
//   mode 4 = direct tail call (validates empty frame and caller stack_args footprint)
//   mode 5 = mechanical tail call (mode 2 smax/clobber semantics + tail footprint checks)
cc_apply_call_effects:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, ct @ abi.s1, mode @ abi.s2, flg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(caller_args: u64, callee: u64), align 16
			ccc = a0
			ct = a1
			mode = a2
			t0 = mem64[ccc + CCC_CD]
			t1 = mem64[t0 + sapphire.CT_ABI]
			a0 = mem64[ct + sapphire.CT_ABI]
			if a0 == t1 then
				r0 = mem64[ccc + CCC_PROFILE]
			else
				invoke sapphire.abi_profile
			end
			mem64[stack + frame.callee] = r0
			// Direct (mode 4) and mechanical (mode 5) tail calls reuse the
			// caller's incoming stack frame. Reject nonempty frames and
			// callee args/cleanup that exceed the caller's declared stack_args.
			if mode == 4 then
				goto .cace_tail_chk
			end
			if mode ~= 5 then
				goto .cace_after_tail
			end
			.cace_tail_chk:
			t0 = mem64[ccc + CCC_CD]
			t0 = mem64[t0 + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 == 0 then
				t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				if t0 ~= 0 then
					t1 = mem64[ccc + CCC_VAL_ERR]
					if t1 == 0 then
						t1 = 11
						mem64[ccc + CCC_VAL_ERR] = t1
					end
				end
				t0 = mem64[stack + frame.callee]
				t0 = mem64[t0 + sapphire.AP_SHADOW]
				t1 = mem64[ccc + CCC_PROFILE]
				t1 = mem64[t1 + sapphire.AP_SHADOW]
				if t0 >u t1 then
					t0 = 13
					mem64[ccc + CCC_VAL_ERR] = t0
				end
				t0 = 0
				mem64[stack + frame.caller_args] = t0
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					t0 = mem64[ccc + CCC_CD]
					t0 = mem64[t0 + sapphire.CT_STACK_ARGS]
					mem64[stack + frame.caller_args] = t0
				end
				t0 = mem64[ct + sapphire.CT_FLAGS]
				flg = t0
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					t0 = mem64[ct + sapphire.CT_STACK_ARGS]
					t1 = mem64[stack + frame.caller_args]
					if t0 >u t1 then
						t1 = mem64[ccc + CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 12
							mem64[ccc + CCC_VAL_ERR] = t1
						end
					end
				end
				t0 = flg
				t0 &= sapphire.CT_FLG_HAS_SNET
				if t0 ~= 0 then
					t0 = mem64[ct + sapphire.CT_STACK_NET]
					if t0 <s 0 then
						t0 = -t0
						t1 = mem64[stack + frame.caller_args]
						if t0 >u t1 then
							t1 = mem64[ccc + CCC_VAL_ERR]
							if t1 == 0 then
								t1 = 12
								mem64[ccc + CCC_VAL_ERR] = t1
							end
						end
					end
				end
			end
			.cace_after_tail:
			a0 = ccc
			a0 += CCC_CUR
			a1 = ct
			invoke apply_callee_state
			r0 |= r1
			if r0 ~= 0 then
				t1 = mem64[ccc + CCC_VAL_ERR]
				if t1 == 0 then
					t0 = 2
					if mode == 4 then
						t0 = 1
					end
					if mode == 5 then
						t0 = 1
					end
					mem64[ccc + CCC_VAL_ERR] = t0
				end
			end
			// Update CCC_CUR_CLOB for callee clobbers (st, callee_name) and outputs (0, 0)
			a0 = mem64[ct + sapphire.CT_CLOB_MASK]
			a1 = mem64[ct + sapphire.CT_OUT_MASK]
			t0 = a1
			t0 = ~t0
			a0 &= t0
			a2 = mem64[ccc + CCC_CUR_CLOB]
			a3 = mem64[ccc + CCC_ST]
			a4 = mem64[ct + sapphire.CT_NAME]
			a5 = 32
			while a5 ~= 0 do
				t0 = a0
				t0 &= 1
				if t0 ~= 0 then
					mem64[a2] = a3
					mem64[a2 + 8] = a4
				else
					t1 = a1
					t1 &= 1
					if t1 ~= 0 then
						t0 = 0
						mem64[a2] = t0
						mem64[a2 + 8] = t0
					end
				end
				a2 += 16
				a0 >>= 1
				a1 >>= 1
				a5 -= 1
			end
			t0 = mem64[ct + sapphire.CT_OUT_MASK]
			t1 = mem64[ct + sapphire.CT_CLOB_MASK]
			t0 |= t1
			t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
			t1 |= t0
			mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1

			t0 = mem64[ct + sapphire.CT_OUT_VEC]
			t1 = mem64[ct + sapphire.CT_CLOB_VEC]
			t0 |= t1
			t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
			t1 |= t0
			mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1

			flg = mem64[ct + sapphire.CT_FLAGS]
			// CLOB_FLAGS checked for modes 0, 1, 4 (not mech modes 2, 3, 5)
			if mode ~= 2 then
				if mode ~= 3 then
					if mode ~= 5 then
						t0 = flg
						t0 &= sapphire.CT_FLG_CLOB_FLAGS
						if t0 ~= 0 then
							t1 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t1
						end
					end
				end
			end
			// HAS_SMAX. The modeled call-site depth includes the machine return word.
			t0 = flg
			t0 &= sapphire.CT_FLG_HAS_SMAX
			if t0 ~= 0 then
				t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				// Modes 0, 1, 4 reject/skip smax on negative depth (raw_entry clamps to 0); mech modes 2,3,5 keep it
				if mode ~= 2 then
					if mode ~= 3 then
						if mode ~= 5 then
							if t0 <s 0 then
								t1 = mem64[ccc + CCC_CD]
								t1 = mem64[t1 + sapphire.CT_FLAGS]
								t1 &= sapphire.CT_FLG_RAW_ENTRY
								if t1 == 0 then
									goto .cace_snet
								end
								t0 = 0
							end
						end
					end
				end
				t1 = mem64[ct + sapphire.CT_STACK_MAX]
				t0 += t1
				if mode == 1 then
					t1 = mem64[ccc + CCC_ST]
					t1:32 = mem16[t1 + sapphire.SN_BITS]
					t1 >>= 3
					t0 += t1
				elseif mode == 3 then
					t1 = mem64[ccc + CCC_ST]
					t1:32 = mem16[t1 + sapphire.SN_BITS]
					t1 >>= 3
					t0 += t1
				end
				t1 = mem64[ccc + CCC_PEAK_STACK]
				if t0 >u t1 then
					mem64[ccc + CCC_PEAK_STACK] = t0
				end
			end
			.cace_snet:
			// Per-ABI call-site safety checks (skip tail-jumps modes 4/5 and naked/raw_entry callers)
			if mode ~= 4 then
				if mode == 5 then
					goto .cace_after_abi_checks
				end
				t0 = flg
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					t0 = mem64[ct + sapphire.CT_STACK_ARGS]
					a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					if a1 <s t0 then
						t1 = mem64[ccc + CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 6
							mem64[ccc + CCC_VAL_ERR] = t1
						end
					elseif t0 ~= 0 then
						// C callees own their argument words for the duration of the call.
						a0 = ccc
						a0 += CCC_CUR
						a2 = t0
						invoke cstate_invalidate_range
					end
				end
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 == 0 then
					// 1. Win64 external/callback 32-byte shadow space check & slot invalidation
					t1 = mem64[stack + frame.callee]
					a2 = mem64[t1 + sapphire.AP_SHADOW]
					if a2 ~= 0 then
						t0 = flg
						t0 &= sapphire.CT_FLG_CALLBACK
						a0 = mem64[ccc + CCC_PROFILE]
						if t1 ~= a0 then
							t0 = 1
						end
						if t0 ~= 0 then
							a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
							if a1 <s a2 then
								t0 = mem64[ccc + CCC_NOSHADOW_ST]
								if t0 == 0 then
									t0 = mem64[ccc + CCC_ST]
									mem64[ccc + CCC_NOSHADOW_ST] = t0
								end
							end
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_invalidate_range
						end
					end
					// Always check transitions; same-ABI alignment remains an intent rule.
					t0 = mem64[ccc + CCC_UNALIGNED_ST]
					if t0 == 0 then
						t0 = mem64[state + sapphire.ST_ADV_FLAGS]
						t0 &= sapphire.ADVF_INTENT
						a0 = mem64[stack + frame.callee]
						t1 = mem64[ccc + CCC_PROFILE]
						if t1 ~= a0 then
							t0 = 1
						end
						if t0 ~= 0 then
							a2 = mem64[a0 + sapphire.AP_STACK_ALIGN]
							a5 = mem64[a0 + sapphire.AP_WORD]
							a0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
							if mode == 1 then
								a0 += a5
							elseif mode == 3 then
								a0 += a5
							end
							t1 = a2
							t1 -= 1
							a0 &= t1
							t1 = 0
							if a0 ~= 0 then
								t1 = 1
							end
							if t1 ~= 0 then
								a0 = mem64[ct + sapphire.CT_NAME]
								addr.near @a1, d_s_chkstk
								invoke sys.streq
								if r0 == 0 then
									a0 = mem64[ct + sapphire.CT_NAME]
									addr.near @a1, d_s_chkstk_ms
									invoke sys.streq
								end
								if r0 == 0 then
									t0 = mem64[ccc + CCC_ST]
									mem64[ccc + CCC_UNALIGNED_ST] = t0
								end
							end
						end
					end
				end
			end
			.cace_after_abi_checks:
			// A 32-bit call's declared stack_net is applied to the modeled caller depth.
			// The 64-bit return word is already included in smax only; it is balanced by ret.
			// S4: call may clobber any saved slot below current SP
			a0 = ccc
			a0 += CCC_CUR
			a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
			invoke cstate_invalidate_below_sp
			// HAS_SNET (all modes, including tail mode 4)
			t0 = flg
			t0 &= sapphire.CT_FLG_HAS_SNET
			if t0 ~= 0 then
				t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				t1 = mem64[ct + sapphire.CT_STACK_NET]
				a1 = t0
				a1 += t1
				if a1 <s 0 then
					if mode ~= 4 then
						if mode ~= 5 then
							t1 = mem64[ccc + CCC_CD]
							t1 = mem64[t1 + sapphire.CT_FLAGS]
							t1 &= sapphire.CT_FLG_RAW_ENTRY
							if t1 == 0 then
								t1 = mem64[ccc + CCC_VAL_ERR]
								if t1 == 0 then
									t1 = 10
									mem64[ccc + CCC_VAL_ERR] = t1
								end
							end
						end
					end
				end
				mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
				if a1 <s t0 then
					a0 = ccc
					a0 += CCC_CUR
					invoke cstate_invalidate_below_sp
				end
			elseif mode == 4 then
				t0 = flg
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 == 0 then
					t0 = mem64[ccc + CCC_CD]
					t0 = mem64[t0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_HAS_SNET
					if t0 ~= 0 then
						t0 = mem64[ccc + CCC_ANY_UNPROV]
						if t0 == 0 then
							t0 = 1
							mem64[ccc + CCC_ANY_UNPROV] = t0
							t0 = mem64[ccc + CCC_CUR_IDX]
							mem64[ccc + CCC_UNPROV_STMT] = t0
							addr.near @t0, d_s_ct_tail_snet
							mem64[ccc + CCC_UNPROV_RSN] = t0
						end
					end
				end
			end
		end
		ret
	end

align 4
// Check the complete operand interval in bytes relative to entry ESP. The
// return address occupies [0, 4); locals are below it and arguments above.
cc_check_i386_stack_reads:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, op @ abi.s2, idx @ abi.s3, offset @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			op = mem64[ccc + CCC_OPS]
			idx = 0
			.ccis_loop:
			t0 = mem64[ccc + CCC_NOPS]
			if idx >=u t0 then
				goto .ccis_done
			end
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_MEM then
				goto .ccis_next
			end
			t0 = mem64[op + x86_enc.XO_BASE_CLS]
			if t0 ~= x86_enc.XR_GP32 then
				goto .ccis_next
			end
			t0 = mem64[op + x86_enc.XO_BASE_NUM]
			if t0 ~= 4 then
				goto .ccis_next
			end
			a0 = mem64[ccc + CCC_MNEM]
			addr.near @a1, advise.xm_lea
			invoke sys.streq
			if r0 ~= 0 then
				goto .ccis_next
			end
			t0:32 = mem8[op + x86_enc.XO_IDX_CLS]
			if t0 ~= 0 then
				goto .ccis_bad
			end
			offset = 0
			a1 = mem64[op + x86_enc.XO_DISP]
			if a1 ~= 0 then
				a0 = st
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .ccis_bad
				end
				offset = sext32(r0)
			end
			t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
			offset -= t0
			// For POP r/m the CPU advances ESP before evaluating the address.
			if idx == 0 then
				a0 = mem64[ccc + CCC_MNEM]
				addr.near @a1, advise.xm_pop
				invoke sys.streq
				if r0 ~= 0 then
					t0:32 = mem8[op + x86_enc.XO_SZHINT]
					if t0 == 2 then
						offset += 2
					else
						offset += 4
					end
				end
			end
			t1:32 = mem8[op + x86_enc.XO_SZHINT]
			if t1 == 0 then
				// Unqualified scalar MOV uses its register operand's width.
				t1 = 4
				t0 = mem64[ccc + CCC_NOPS]
				if t0 >=u 2 then
					t0 = mem64[ccc + CCC_OPS]
					if idx == 0 then
						t0 += x86_enc.XO_SIZE
					end
					a0:32 = mem8[t0 + x86_enc.XO_KIND]
					if a0 == x86_enc.XOP_REG then
						a0 = smem8[t0 + x86_enc.XO_RCLS]
						match a0
							when x86_enc.XR_GP8, x86_enc.XR_GP8H then
								t1 = 1
							when x86_enc.XR_GP16 then
								t1 = 2
							when x86_enc.XR_GP32 then
								t1 = 4
							else
								goto .ccis_bad
						end
					end
				end
			end
			t1 += offset
			if t1 <=s 0 then
				goto .ccis_next
			end
			t0 = mem64[ccc + CCC_CD]
			t0 = mem64[t0 + sapphire.CT_STACK_ARGS]
			t0 += 4
			if t1 >s t0 then
				goto .ccis_bad
			end
			if idx == 0 then
				a0 = mem64[ccc + CCC_MNEM]
				addr.near @a1, advise.m_cmp
				invoke sys.streq
				if r0 ~= 0 then
					goto .ccis_next
				end
				a0 = mem64[ccc + CCC_MNEM]
				addr.near @a1, advise.xm_test
				invoke sys.streq
				if r0 ~= 0 then
					goto .ccis_next
				end
				a0 = mem64[ccc + CCC_MNEM]
				addr.near @a1, advise.xm_push
				invoke sys.streq
				if r0 == 0 then
					goto .ccis_bad
				end
			end
			.ccis_next:
			op += x86_enc.XO_SIZE
			idx += 1
			goto .ccis_loop
			.ccis_bad:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_stack_args
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			.ccis_done:
		end
		ret
	end

align 4
// cc_check_i386_preserve(arg0=ContractCheckCtx*)
cc_check_i386_preserve:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(ccc_ptr: u64, cd_ptr: u64, has_args: u64), align 16
			mem64[stack + frame.ccc_ptr] = a0
			t0 = mem64[a0 + CCC_CD]
			mem64[stack + frame.cd_ptr] = t0
			t0 = mem64[a0 + CCC_PROFILE]
			t0 = mem64[t0 + sapphire.AP_WORD]
			if t0 == 4 then
				t0 = mem64[stack + frame.cd_ptr]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t1 = t0
				t0 &= sapphire.CT_FLG_HAS_ARGS
				t1 &= sapphire.CT_FLG_INTERNAL
				if t1 ~= 0 then
					t0 = 0
				end
				mem64[stack + frame.has_args] = t0
				t0 = mem64[stack + frame.cd_ptr]
				a0 = mem64[t0 + sapphire.CT_MOD]
				a1 = mem64[t0 + sapphire.CT_NAME]
				invoke advise_lint.is_exported_sym
				t1 = mem64[stack + frame.has_args]
				t1 |= r0
				if t1 ~= 0 then
					a0 = mem64[stack + frame.ccc_ptr]
					t0 = mem64[a0 + CCC_PROFILE]
					t1 = mem64[a0 + CCC_EXP_NET]
					if t1 ~= 0 then
						a1 = mem64[t0 + sapphire.AP_SRET_POP]
						t1 += a1
						if t1 ~= 0 then
							goto .bad_cleanup
						end
						t1 = mem64[a0 + CCC_CD]
						t1 = mem64[t1 + sapphire.CT_STACK_ARGS]
						if t1 <u a1 then
							.bad_cleanup:
							t1 = 7
							mem64[a0 + CCC_VAL_ERR] = t1
						end
					end
					t0 = mem64[t0 + sapphire.AP_SAVED_GP]
					t1 = mem64[a0 + CCC_CUR + advise.CS_PRES_GP]
					t1 = ~t1
					t0 &= t1
					if t0 ~= 0 then
						t1 = mem64[a0 + CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 5
							mem64[a0 + CCC_VAL_ERR] = t1
						end
					end
				end
			end
		end
		ret
	end

align 4
// cc_do_ret(arg0=ContractCheckCtx*)
cc_do_ret:
	do
		let ccc @ abi.arg0, cd @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let a2 @ abi.arg2, a3 @ abi.arg3
		cd = mem64[ccc + CCC_CD]
		t0 = mem64[cd + sapphire.CT_OUT_MASK]
		t1 = mem64[ccc + CCC_CUR + advise.CS_VAL_GP]
		t1 = ~t1
		t0 &= t1
		a2 = mem64[cd + sapphire.CT_OUT_VEC]
		a3 = mem64[ccc + CCC_CUR + advise.CS_VAL_VEC]
		a3 = ~a3
		a2 &= a3
		t0 |= a2
		if t0 ~= 0 then
			t1 = mem64[ccc + CCC_VAL_ERR]
			if t1 == 0 then
				t1 = 3
				mem64[ccc + CCC_VAL_ERR] = t1
			end
		end
		t0 = 1
		mem64[ccc + CCC_SAW_RET] = t0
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

		t0 = mem64[cd + sapphire.CT_FLAGS]
		t0 &= sapphire.CT_FLG_NORETURN
		if t0 ~= 0 then
			t1 = 1
			mem64[ccc + CCC_RET_IN_NR] = t1
		end
		t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
		t1 = mem64[ccc + CCC_EXP_NET]
		if t0 ~= t1 then
			a2 = 1
			mem64[ccc + CCC_NET_MISMATCH] = a2
			mem64[ccc + CCC_ACT_NET] = t0
		else
			a2 = mem64[ccc + CCC_NET_MISMATCH]
			if a2 == 0 then
				mem64[ccc + CCC_ACT_NET] = t0
			end
		end
		t0 = 0
		mem64[ccc + CCC_FALLS_THRU] = t0
		tail_invoke cc_check_i386_preserve
	end

align 4
// cc_propagate(arg0=ContractCheckCtx*)
cc_propagate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0
		frame save abi.lr, abi.s0, align 16
			ccc = a0
			// Any newly modified register is defined unless a callee marked it unspecified.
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

			a0 = ccc
			a0 += CCC_CUR
			invoke cstate_define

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

			t0 = mem64[ccc + CCC_BR_TGT]
			if t0 >=s 0 then
				t1 = mem64[ccc + CCC_STMT_LEN]
				if t0 <s t1 then
					a0 = ccc
					a1 = t0
					invoke cc_enqueue_merge
				end
			end

			t0 = mem64[ccc + CCC_FALLS_THRU]
			if t0 ~= 0 then
				t0 = mem64[ccc + CCC_CUR_IDX]
				t0 += 1
				t1 = mem64[ccc + CCC_STMT_LEN]
				if t0 <s t1 then
					a0 = ccc
					a1 = t0
					invoke cc_enqueue_merge
				else
					t0 = mem64[ccc + CCC_ANY_UNPROV]
					if t0 == 0 then
						t0 = 1
						mem64[ccc + CCC_ANY_UNPROV] = t0
						t0 = mem64[ccc + CCC_CUR_IDX]
						mem64[ccc + CCC_UNPROV_STMT] = t0
						addr.near @t0, d_s_ct_eof
						mem64[ccc + CCC_UNPROV_RSN] = t0
					end
				end
			end
		end
		ret
	end

align 4
// cc_step_a64_ctrl(arg0=ContractCheckCtx*) -> ret0=CC_ACT_*
// Handles AArch64 ret, svc, br, blr, bl, b, conditional branches.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_a64_ctrl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, mc @ abi.s3
		// 0-stack fast first-char rejection before frame save: only ret/eret*/svc/br/blr/bl/b*/cb*/tb* can match
		t1 = mem64[a0 + CCC_MNEM]
		t0:32 = mem8[t1]
		match t0
			when 'r', 'e', 's', 'b', 'c', 't' then
			else
				r0 = CC_ACT_NEXT
				ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			mnem = mem64[ccc + CCC_MNEM]

			// 1. ret
			a0 = mnem
			addr.near @a1, advise.m_ret
			invoke sys.streq
			if r0 ~= 0 then
				r0 = CC_ACT_RET
				goto .cac_done
			end

			// 1b. eret / eretaa / eretab (valid terminator in naked/raw_entry contracts; no-fallthrough otherwise)
			a0 = mnem
			addr.near @a1, d_cm_eret
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_cm_eretaa
				invoke sys.streq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_cm_eretab
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 ~= 0 then
					// Hardware eret restores PSTATE/NZCV from SPSR_ELx!
					t1 = 0
					mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t1
					r0 = CC_ACT_RET
					goto .cac_done
				end
				t1 = 0
				mem64[ccc + CCC_FALLS_THRU] = t1
				t1 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t1
				r0 = CC_ACT_PROP
				goto .cac_done
			end

			// 2. svc
			a0 = mnem
			addr.near @a1, d_cm_svc
			invoke sys.streq
			if r0 ~= 0 then
				a1 = 1
				t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= a1
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
				t0 = mem64[ccc + CCC_PLATFORM]
				if t0 == sapphire.ABI_DARWIN_A64 then
					t0 = 1
					mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
				end
				a0 = ccc
				a0 += CCC_CUR
				invoke cstate_clear_reg_sym
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + CCC_FALLS_THRU] = t1
				end
				r0 = CC_ACT_PROP
				goto .cac_done
			end

			// 3. br
			a0 = mnem
			addr.near @a1, d_cm_br
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cac_mech
				end
				r0 = CC_ACT_JT
				goto .cac_done
			end

			// 4. blr
			a0 = mnem
			addr.near @a1, d_cm_blr
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cac_mech
				end
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				a2 = mem64[st + sapphire.SN_MOD]
				invoke find_call_contract_at
				if r0 == 0 then
					goto .cac_indir
				end
				t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= 1 << 30
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
				goto .cac_bl_have_ct
			end

			// 5. bl
			a0 = mnem
			addr.near @a1, advise.m_bl
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= 1 << 30
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 1 then
					goto .cac_uncon
				end
				t1 = mem64[ccc + CCC_OPS]
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_IMM then
					goto .cac_uncon
				end
				a0 = st
				a1 = mem64[t1 + a64_enc.AO_E]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cac_uncon
				end
				t0 = mem64[ccc + CCC_BY_SYM]
				r0 = mem64[t0 + r0 * 8]
				if r0 == 0 then
					goto .cac_uncon
				end
				.cac_bl_have_ct:
				mc = r0
				a0 = ccc
				a1 = mc
				a2 = 0
				invoke cc_apply_call_effects
				t0 = mem64[mc + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + CCC_FALLS_THRU] = t1
				end
				r0 = CC_ACT_PROP
				goto .cac_done
			end

			// 6. b
			a0 = mnem
			addr.near @a1, advise.m_b
			invoke sys.streq
			if r0 ~= 0 then
				t0 = 0
				mem64[ccc + CCC_FALLS_THRU] = t0
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 1 then
					goto .cac_unres
				end
				t1 = mem64[ccc + CCC_OPS]
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_IMM then
					goto .cac_unres
				end
				a0 = st
				a1 = mem64[t1 + a64_enc.AO_E]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cac_unres
				end
				mc = r0         // tsid
				t0 = mem64[ccc + CCC_SYM_IDX]
				if mc ~= t0 then
					a0 = mc
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 == 0 then
						t0 = mem64[ccc + CCC_BY_SYM]
						r0 = mem64[t0 + mc * 8]
						if r0 ~= 0 then
							mem64[ccc + CCC_TAIL_CALLEE] = r0
							r0 = CC_ACT_TAIL
							goto .cac_done
						end
					end
				end
				t0 = mem64[ccc + CCC_SYM2STMT]
				t1 = mem64[t0 + mc * 8]
				mem64[ccc + CCC_BR_TGT] = t1
				r0 = CC_ACT_PROP
				goto .cac_done
			end

			// 7. Conditional branches (b.*, cbz, cbnz, tbz, tbnz)
			t0 = mem8[mnem]
			if t0 == 'b' then
				t1 = mem8[mnem + 1]
				if t1 == '.' then
					goto .cac_cbr
				end
			end
			a0 = mnem
			addr.near @a1, advise.m_cbz
			invoke sys.streq
			if r0 ~= 0 then
				goto .cac_cbr
			end
			a0 = mnem
			addr.near @a1, advise.m_cbnz
			invoke sys.streq
			if r0 ~= 0 then
				goto .cac_cbr
			end
			a0 = mnem
			addr.near @a1, advise.m_tbz
			invoke sys.streq
			if r0 ~= 0 then
				goto .cac_cbr
			end
			a0 = mnem
			addr.near @a1, advise.m_tbnz
			invoke sys.streq
			if r0 == 0 then
				r0 = CC_ACT_NEXT
				goto .cac_done
			end
			.cac_cbr:
			t0 = mem64[ccc + CCC_NOPS]
			if t0 == 0 then
				goto .cac_unres
			end
			t0 -= 1
			t1 = a64_enc.AO_SIZE
			t0 *= t1
			t1 = mem64[ccc + CCC_OPS]
			t0 += t1
			t1:32 = mem16[t0 + a64_enc.AO_KIND]
			if t1 ~= a64_enc.AOP_IMM then
				goto .cac_unres
			end
			a0 = st
			a1 = mem64[t0 + a64_enc.AO_E]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cac_unres
			end
			t0 = mem64[ccc + CCC_SYM2STMT]
			t1 = mem64[t0 + r0 * 8]
			mem64[ccc + CCC_BR_TGT] = t1
			r0 = CC_ACT_PROP
			goto .cac_done

			.cac_mech:
			a0 = st
			a1 = mem64[mc + 8]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cac_uncon
			end
			t0 = mem64[ccc + CCC_BY_SYM]
			r0 = mem64[t0 + r0 * 8]
			if r0 == 0 then
				goto .cac_uncon
			end
			mnem = r0           // reuse mnem for callee ct
			t0 = mem64[mc]      // 1=call, 2=tail
			a0 = ccc
			a1 = mnem
			if t0 == 1 then
				a2 = 2
			else
				a2 = 5
			end
			invoke cc_apply_call_effects
			t0 = mem64[mc]      // 1=call, 2=tail
			if t0 == 1 then
				t1 = 1
				mem64[ccc + CCC_FALLS_THRU] = t1
				t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t1 |= 1 << 30
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
				r0 = CC_ACT_PROP
			else
				t1 = 0
				mem64[ccc + CCC_FALLS_THRU] = t1
				t0 = mem64[mnem + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					r0 = CC_ACT_PROP
				else
					r0 = CC_ACT_RET
				end
			end
			goto .cac_done

			.cac_indir:
			t0 = 0
			mem64[ccc + CCC_FALLS_THRU] = t0
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_indir
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			goto .cac_done

			.cac_uncon:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_uncon
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			goto .cac_done

			.cac_unres:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_unres
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			.cac_done:
		end
		ret
	end

align 4
// cc_step_a64_mem(arg0=ContractCheckCtx*) -> ret0=CC_ACT_PROP or CC_ACT_NEXT
// Handles AArch64 stp, ldp, str/strb/strh/stur, ldr/ldrb/ldrh/ldrsw/ldur, ld1/st1, add/sub sp.
// Deferred contract in src/ (calls uncontracted advise.eval_pure_i64).
cc_step_a64_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, reg_k @ abi.s4
		assert_distinct cnt, t0
		// 0-stack fast first-char rejection: only st*/sub/ld*/add can match
		t1 = mem64[a0 + CCC_MNEM]
		t0:32 = mem8[t1]
		match t0
			when 's', 'l', 'a' then
			else
				r0 = CC_ACT_NEXT
				ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off: u64, mmode: u64, s0_off: u64, s1_off: u64, r0v: u64, r1v: u64, step: u64, rcls: u64, rest: u64, tmp: u64), align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			mnem = mem64[ccc + CCC_MNEM]
			ops = mem64[ccc + CCC_OPS]

			t0:32 = mem8[mnem]
			if t0:32 == 'a' then
				goto .cam_addsub
			end
			if t0:32 == 'l' then
				goto .cam_ldp
			end

			// 1. stp / stnp
			a0 = mnem
			addr.near @a1, advise.m_stp
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_cm_stnp
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 3 then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				t1 = ops
				t1 += AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				t0 = mem64[t1 + a64_enc.AO_B]
				if t0 ~= 31 then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				a1 = mem64[t1 + a64_enc.AO_E]
				r0 = 0
				if a1 ~= 0 then
					a0 = st
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .cam_ncsp
					end
				end
				mem64[stack + frame.off] = r0
				t1 = ops
				t1 += AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_A]
				mem64[stack + frame.mmode] = t0
				t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				if t0 == a64_enc.AMEM_PRE then
					a1 = t1
					a1 -= r0
					mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += CCC_CUR
						invoke cstate_invalidate_below_sp
					end
					t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					r0 = 0
				end
				t1 -= r0        // slot0_off = eff_depth - off
				mem64[stack + frame.s0_off] = t1
				// Decode r0v, r1v, step (4, 8, or 16)
				t0 = -1
				mem64[stack + frame.r0v] = t0
				mem64[stack + frame.r1v] = t0
				t0 = 8
				mem64[stack + frame.step] = t0
				t0:32 = mem16[ops + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ops + a64_enc.AO_A]
					t1 = mem64[ops + a64_enc.AO_B]
					match t0
						when a64_enc.RCLS_X then
							if t1 <s 31 then
								mem64[stack + frame.r0v] = t1
							end
						when a64_enc.RCLS_W, a64_enc.RCLS_S then
							t0 = 4
							mem64[stack + frame.step] = t0
						when a64_enc.RCLS_D then
							t1 += 100
							mem64[stack + frame.r0v] = t1
						when a64_enc.RCLS_Q then
							t1 += 200
							mem64[stack + frame.r0v] = t1
							t0 = 16
							mem64[stack + frame.step] = t0
					end
				end
				reg_k = ops
				reg_k += a64_enc.AO_SIZE
				t0:32 = mem16[reg_k + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[reg_k + a64_enc.AO_A]
					t1 = mem64[reg_k + a64_enc.AO_B]
					match t0
						when a64_enc.RCLS_X then
							if t1 <s 31 then
								mem64[stack + frame.r1v] = t1
							end
						when a64_enc.RCLS_D then
							t1 += 100
							mem64[stack + frame.r1v] = t1
						when a64_enc.RCLS_Q then
							t1 += 200
							mem64[stack + frame.r1v] = t1
							t0 = 16
							mem64[stack + frame.step] = t0
					end
				end
				a0 = ccc
				a0 += CCC_CUR
				a1 = mem64[stack + frame.s0_off]
				a2 = mem64[stack + frame.step]
				a2 <<= 1
				invoke cstate_invalidate_range
				a2 = mem64[stack + frame.r0v]
				if a2 >=s 0 then
					a0 = ccc
					a0 += CCC_CUR
					a1 = mem64[stack + frame.s0_off]
					invoke cstate_save_slot
				end
				a2 = mem64[stack + frame.r1v]
				if a2 >=s 0 then
					a0 = ccc
					a0 += CCC_CUR
					a1 = mem64[stack + frame.s0_off]
					t0 = mem64[stack + frame.step]
					a1 -= t0
					invoke cstate_save_slot
				end
				t0 = mem64[stack + frame.mmode]
				if t0 == a64_enc.AMEM_POST then
					t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					t0 = mem64[stack + frame.off]
					a1 = t1
					a1 -= t0
					mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += CCC_CUR
						invoke cstate_invalidate_below_sp
					end
				end
				r0 = CC_ACT_PROP
				goto .cam_done
			end

			.cam_ldp:
			// 2. ldp
			a0 = mnem
			addr.near @a1, advise.m_ldp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 3 then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				t1 = ops
				t1 += AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				t0 = mem64[t1 + a64_enc.AO_B]
				if t0 ~= 31 then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				a1 = mem64[t1 + a64_enc.AO_E]
				r0 = 0
				if a1 ~= 0 then
					a0 = st
					invoke advise.eval_pure_i64
					if r1 == 0 then
						goto .cam_ncsp
					end
				end
				mem64[stack + frame.off] = r0
				t1 = ops
				t1 += AO_SIZE_2
				t0:32 = mem16[t1 + a64_enc.AO_A]
				mem64[stack + frame.mmode] = t0
				t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				if t0 == a64_enc.AMEM_PRE then
					a1 = t1
					a1 -= r0
					mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += CCC_CUR
						invoke cstate_invalidate_below_sp
					end
					t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					r0 = 0
				elseif t0 == a64_enc.AMEM_POST then
					r0 = 0
				end
				t1 -= r0        // base_slot_off
				mem64[stack + frame.s0_off] = t1
				t0 = 8
				t1:32 = mem16[ops + a64_enc.AO_KIND]
				if t1 == a64_enc.AOP_REG then
					t1:32 = mem16[ops + a64_enc.AO_A]
					if t1 == a64_enc.RCLS_Q then
						t0 = 16
					end
				end
				mem64[stack + frame.step] = t0
				reg_k = 0
				while reg_k <s 2 do
					t0 = a64_enc.AO_SIZE
					t1 = reg_k
					t1 *= t0
					t1 += ops
					t0:32 = mem16[t1 + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0:32 = mem16[t1 + a64_enc.AO_A]
						cnt = mem64[t1 + a64_enc.AO_B]
						mem64[stack + frame.rcls] = t0
						mem64[stack + frame.tmp] = cnt
						a1 = mem64[stack + frame.step]
						a1 *= reg_k
						t1 = mem64[stack + frame.s0_off]
						t1 -= a1
						mem64[stack + frame.s1_off] = t1
						match t0
							when a64_enc.RCLS_X then
								if cnt <s 31 then
									a0 = ccc
									a0 += CCC_CUR
									a1 = t1
									a2 = cnt
									invoke cstate_try_restore
									if r0 == 0 then
										cnt = mem64[stack + frame.tmp]
										goto .cam_ldp_w
									end
								end
							when a64_enc.RCLS_W then
								.cam_ldp_w:
								if cnt <s 31 then
									t0 = 1
									if_arch aarch64
										lsl @t0, @t0, @cnt
									elseif_arch x86
										shl @t0, cl
									end
									t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
									t1 |= t0
									mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
									t1 = ccc
									t1 += CCC_CUR + advise.CS_REG_SYM
									a0 = 0
									mem64[t1 + cnt * 8] = a0
									a0 = ccc
									a0 += CCC_CUR
									a1 = t0
									a2 = 0
									invoke cstate_define
								end
							when a64_enc.RCLS_D, a64_enc.RCLS_Q then
								a0 = ccc
								a0 += CCC_CUR
								a1 = mem64[stack + frame.s1_off]
								a2 = cnt
								t1 = mem64[stack + frame.rcls]
								if t1 == a64_enc.RCLS_Q then
									a2 += 200
								else
									a2 += 100
								end
								invoke cstate_try_restore
								if r0 == 0 then
									cnt = mem64[stack + frame.tmp]
									t0 = 1
									if_arch aarch64
										lsl @t0, @t0, @cnt
									elseif_arch x86
										shl @t0, cl
									end
									t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
									t1 |= t0
									mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
									a0 = ccc
									a0 += CCC_CUR
									a1 = 0
									a2 = t0
									invoke cstate_define
								end
							when a64_enc.RCLS_S then
								t0 = 1
								if_arch aarch64
									lsl @t0, @t0, @cnt
								elseif_arch x86
									shl @t0, cl
								end
								t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
								t1 |= t0
								mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
						end
					end
					reg_k += 1
				end
				t0 = mem64[stack + frame.mmode]
				if t0 == a64_enc.AMEM_POST then
					t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					t0 = mem64[stack + frame.off]
					a1 = t1
					a1 -= t0
					mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
					if a1 <s t1 then
						a0 = ccc
						a0 += CCC_CUR
						invoke cstate_invalidate_below_sp
					end
				end
				r0 = CC_ACT_PROP
				goto .cam_done
			end

			// 3. str / strb / strh / stur / sturb / sturh / stlr / stlrb / stlrh
			t0 = 0
			mem64[stack + frame.step] = t0          // 0=derive from op0 RCLS, 1=byte, 2=half
			a0 = mnem
			addr.near @a1, advise.m_str
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, advise.m_stur
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, d_cm_stlr
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			t0 = 1
			mem64[stack + frame.step] = t0
			a0 = mnem
			addr.near @a1, advise.m_strb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, d_cm_sturb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, d_cm_stlrb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			t0 = 2
			mem64[stack + frame.step] = t0
			a0 = mnem
			addr.near @a1, advise.m_strh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, d_cm_sturh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_str
			end
			a0 = mnem
			addr.near @a1, d_cm_stlrh
			invoke sys.streq
			if r0 ~= 0 then
				.cam_is_str:
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 2 then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				reg_k = ops
				reg_k += a64_enc.AO_SIZE
				t0:32 = mem16[reg_k + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				t0 = mem64[reg_k + a64_enc.AO_B]
				if t0 == 31 then
					t0:32 = mem16[reg_k + a64_enc.AO_A]
					mem64[stack + frame.mmode] = t0
					if t0 == a64_enc.AMEM_REG then
						t0 = 0
						mem32[ccc + CCC_CUR + advise.CS_NSLOTS] = t0:32
						r0 = CC_ACT_PROP
						goto .cam_done
					end
					if t0 == a64_enc.AMEM_POST_REG then
						t0 = 0
						mem32[ccc + CCC_CUR + advise.CS_NSLOTS] = t0:32
						goto .cam_ncsp
					end
					a1 = mem64[reg_k + a64_enc.AO_E]
					r0 = 0
					if a1 ~= 0 then
						a0 = st
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .cam_ncsp
						end
					end
					mem64[stack + frame.off] = r0
					t0 = mem64[stack + frame.mmode]
					t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					if t0 == a64_enc.AMEM_PRE then
						a1 = t1
						a1 -= r0
						mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_invalidate_below_sp
						end
						t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
						r0 = 0
					end
					t1 -= r0
					mem64[stack + frame.s0_off] = t1
					a0 = mnem
					addr.near @a1, advise.m_str
					invoke sys.streq
					if r0 == 0 then
						a0 = mnem
						addr.near @a1, advise.m_stur
						invoke sys.streq
					end
					if r0 ~= 0 then
						t0:32 = mem16[ops + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[ops + a64_enc.AO_A]
							t1 = mem64[ops + a64_enc.AO_B]
							match t0
								when a64_enc.RCLS_X then
									if t1 <s 31 then
										a0 = ccc
										a0 += CCC_CUR
										a1 = mem64[stack + frame.s0_off]
										a2 = t1
										invoke cstate_save_slot
										goto .cam_str_post
									end
								when a64_enc.RCLS_D then
									a0 = ccc
									a0 += CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t1
									a2 += 100
									invoke cstate_save_slot
									goto .cam_str_post
								when a64_enc.RCLS_Q then
									a0 = ccc
									a0 += CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t1
									a2 += 200
									invoke cstate_save_slot
									goto .cam_str_post
							end
						end
					end
					a2 = mem64[stack + frame.step]
					if a2 == 0 then
						a2 = 8
						t0:32 = mem16[ops + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[ops + a64_enc.AO_A]
							match t0
								when a64_enc.RCLS_Q then
									a2 = 16
								when a64_enc.RCLS_W, a64_enc.RCLS_S then
									a2 = 4
								when a64_enc.RCLS_H then
									a2 = 2
								when a64_enc.RCLS_B then
									a2 = 1
							end
						end
					end
					a0 = ccc
					a0 += CCC_CUR
					a1 = mem64[stack + frame.s0_off]
					invoke cstate_invalidate_range
					.cam_str_post:
					t0 = mem64[stack + frame.mmode]
					if t0 == a64_enc.AMEM_POST then
						t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
						t0 = mem64[stack + frame.off]
						a1 = t1
						a1 -= t0
						mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_invalidate_below_sp
						end
					end
					r0 = CC_ACT_PROP
					goto .cam_done
				end
				// Non-SP store: check callback-typed struct field
				a1 = mem64[reg_k + a64_enc.AO_E]
				if a1 ~= 0 then
					a0 = st
					invoke find_cb_field_for_expr
					if r0 ~= 0 then
						a0 := r0
						a1 = 0
						t0:32 = mem16[ops + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[ops + a64_enc.AO_A]
							if t0 == a64_enc.RCLS_X then
								t1 = mem64[ops + a64_enc.AO_B]
								if t1 == 31 then
									a1 = 1
								else
									t0 = ccc
									t0 += CCC_CUR + advise.CS_REG_SYM
									a1 = mem64[t0 + t1 * 8]
								end
							end
						end
						invoke verify_cb_store
						if r0 == 1 then
							t0 = 4
							mem64[ccc + CCC_VAL_ERR] = t0
						elseif r0 ~= 0 then
							t0 = mem64[ccc + CCC_ANY_UNPROV]
							if t0 == 0 then
								t0 = 1
								mem64[ccc + CCC_ANY_UNPROV] = t0
								t0 = mem64[ccc + CCC_CUR_IDX]
								mem64[ccc + CCC_UNPROV_STMT] = t0
								addr.near @t0, d_s_ct_cb_unp
								mem64[ccc + CCC_UNPROV_RSN] = t0
							end
						end
					end
				end
				t0:32 = mem16[reg_k + a64_enc.AO_A]
				if t0 == a64_enc.AMEM_PRE then
					goto .cam_str_wb
				end
				if t0 == a64_enc.AMEM_POST then
					.cam_str_wb:
					cnt = mem64[reg_k + a64_enc.AO_B]
					t0 = 1
					if_arch aarch64
						lsl @t0, @t0, @cnt
					elseif_arch x86
						shl @t0, cl
					end
					t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
					t1 |= t0
					mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
					t1 = ccc
					t1 += CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1 + cnt * 8] = a0
				end
				r0 = CC_ACT_PROP
				goto .cam_done
			end

			// 4. ldr / ldrb / ldrh / ldrsb / ldrsh / ldrsw / ldur
			a0 = mnem
			addr.near @a1, advise.m_ldr
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldrb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldrh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, d_cm_ldrsb
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, d_cm_ldrsh
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldrsw
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_is_ldr
			end
			a0 = mnem
			addr.near @a1, advise.m_ldur
			invoke sys.streq
			if r0 ~= 0 then
				.cam_is_ldr:
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 2 then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				reg_k = ops
				reg_k += a64_enc.AO_SIZE
				t0:32 = mem16[reg_k + a64_enc.AO_KIND]
				if t0 ~= a64_enc.AOP_MEM then
					r0 = CC_ACT_NEXT
					goto .cam_done
				end
				t0 = -1
				mem64[stack + frame.r0v] = t0       // rn
				mem64[stack + frame.r1v] = t0       // vn
				t0 = 0
				mem64[stack + frame.rcls] = t0
				mem64[stack + frame.rest] = t0
				t0:32 = mem16[ops + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ops + a64_enc.AO_A]
					t1 = mem64[ops + a64_enc.AO_B]
					mem64[stack + frame.rcls] = t0
					match t0
						when a64_enc.RCLS_X, a64_enc.RCLS_W then
							if t1 <s 31 then
								mem64[stack + frame.r0v] = t1
							end
						else
							if t0 >=s a64_enc.RCLS_B then
								if t0 <=s a64_enc.RCLS_Q then
									mem64[stack + frame.r1v] = t1
								end
							end
					end
				end
				t0 = mem64[reg_k + a64_enc.AO_B]
				if t0 == 31 then
					t0:32 = mem16[reg_k + a64_enc.AO_A]
					mem64[stack + frame.mmode] = t0
					if t0 == a64_enc.AMEM_REG then
						goto .cam_ldr_def
					end
					if t0 == a64_enc.AMEM_POST_REG then
						goto .cam_ldr_def
					end
					a1 = mem64[reg_k + a64_enc.AO_E]
					r0 = 0
					if a1 ~= 0 then
						a0 = st
						invoke advise.eval_pure_i64
						if r1 == 0 then
							goto .cam_ncsp
						end
					end
					mem64[stack + frame.off] = r0
					t0 = mem64[stack + frame.mmode]
					t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					if t0 == a64_enc.AMEM_PRE then
						a1 = t1
						a1 -= r0
						mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_invalidate_below_sp
						end
						t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
						r0 = 0
					elseif t0 == a64_enc.AMEM_POST then
						r0 = 0
					end
					t1 -= r0
					mem64[stack + frame.s0_off] = t1
					a0 = mnem
					addr.near @a1, advise.m_ldr
					invoke sys.streq
					if r0 == 0 then
						a0 = mnem
						addr.near @a1, advise.m_ldur
						invoke sys.streq
					end
					if r0 ~= 0 then
						t0 = mem64[stack + frame.r0v]
						t1 = mem64[stack + frame.rcls]
						if t0 >=s 0 then
							if t1 == a64_enc.RCLS_X then
								a0 = ccc
								a0 += CCC_CUR
								a1 = mem64[stack + frame.s0_off]
								a2 = t0
								invoke cstate_try_restore
								mem64[stack + frame.rest] = r0
							end
						else
							t0 = mem64[stack + frame.r1v]
							if t0 >=s 0 then
								if t1 == a64_enc.RCLS_D then
									a0 = ccc
									a0 += CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t0
									a2 += 100
									invoke cstate_try_restore
									mem64[stack + frame.rest] = r0
								elseif t1 == a64_enc.RCLS_Q then
									a0 = ccc
									a0 += CCC_CUR
									a1 = mem64[stack + frame.s0_off]
									a2 = t0
									a2 += 200
									invoke cstate_try_restore
									mem64[stack + frame.rest] = r0
								end
							end
						end
					end
					t0 = mem64[stack + frame.mmode]
					if t0 == a64_enc.AMEM_POST then
						t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
						t0 = mem64[stack + frame.off]
						a1 = t1
						a1 -= t0
						mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
						if a1 <s t1 then
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_invalidate_below_sp
						end
					end
				else
					t1:32 = mem16[reg_k + a64_enc.AO_A]
					if t1 == a64_enc.AMEM_PRE then
						goto .cam_ldr_wb
					end
					if t1 == a64_enc.AMEM_POST then
						.cam_ldr_wb:
						cnt = t0
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
						t1 |= t0
						mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
						t1 = ccc
						t1 += CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + cnt * 8] = a0
					end
				end
				.cam_ldr_def:
				t0 = mem64[stack + frame.rest]
				if t0 == 0 then
					cnt = mem64[stack + frame.r0v]
					if cnt >=s 0 then
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
						t1 |= t0
						mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
						t1 = ccc
						t1 += CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + cnt * 8] = a0
						a0 = ccc
						a0 += CCC_CUR
						a1 = t0
						a2 = 0
						invoke cstate_define
					end
					cnt = mem64[stack + frame.r1v]
					if cnt >=s 0 then
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
						t1 |= t0
						mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
						a0 = ccc
						a0 += CCC_CUR
						a1 = 0
						a2 = t0
						invoke cstate_define
					end
				end
				r0 = CC_ACT_PROP
				goto .cam_done
			end

			// 5. ld1..4 / ld1r..4r / st1..4
			a0 = 0
			t0:32 = mem8[mnem]
			t1:32 = mem8[mnem + 1]
			if t0:32 == 'l' then
				if t1:32 == 'd' then
					a0 = 1
				end
			elseif t0:32 == 's' then
				if t1:32 == 't' then
					a0 = 2
				end
			end
			if a0 ~= 0 then
				t0:32 = mem8[mnem + 2]
				if t0:32 >=u '1' then
					if t0:32 <=u '4' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cam_ldst1
						end
						if a0 == 1 then
							if t1:32 == 'r' then
								t1:32 = mem8[mnem + 4]
								if t1:32 == 0 then
									.cam_ldst1:
									t0 = mem64[ccc + CCC_NOPS]
									if t0 ~= 2 then
										r0 = CC_ACT_NEXT
										goto .cam_done
									end
									t0:32 = mem16[ops + a64_enc.AO_KIND]
									if t0 ~= a64_enc.AOP_VLIST then
										r0 = CC_ACT_NEXT
										goto .cam_done
									end
									t0:32 = mem8[mnem]
									if t0:32 == 'l' then
										a1:32 = mem16[ops + a64_enc.AO_A]      // first
										a2 = mem64[ops + a64_enc.AO_B]      // count
										reg_k = 0                           // acc mask
										while a2 ~= 0 do
											cnt = a1
											cnt &= 31
											t0 = 1
											if_arch aarch64
												lsl @t0, @t0, @cnt
											elseif_arch x86
												shl @t0, cl
											end
											reg_k |= t0
											a1 += 1
											a2 -= 1
										end
										t0 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
										t0 |= reg_k
										mem64[ccc + CCC_CUR + advise.CS_MVECS] = t0
										a0 = ccc
										a0 += CCC_CUR
										a1 = 0
										a2 = reg_k
										invoke cstate_define
									end
									reg_k = ops
									reg_k += a64_enc.AO_SIZE
									t0:32 = mem16[reg_k + a64_enc.AO_KIND]
									if t0 == a64_enc.AOP_MEM then
										t0:32 = mem16[reg_k + a64_enc.AO_A]
										if t0 == a64_enc.AMEM_POST then
											goto .cam_ld1_wb
										end
										if t0 == a64_enc.AMEM_POST_REG then
											.cam_ld1_wb:
											cnt = mem64[reg_k + a64_enc.AO_B]
											if cnt <s 31 then
												t0 = 1
												if_arch aarch64
													lsl @t0, @t0, @cnt
												elseif_arch x86
													shl @t0, cl
												end
												t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
												t1 |= t0
												mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
											end
										end
									end
									r0 = CC_ACT_PROP
									goto .cam_done
								end
							end
						end
					end
				end
			end

			.cam_addsub:
			// 6. add/sub sp, sp, #imm
			a0 = mnem
			addr.near @a1, advise.m_add
			invoke sys.streq
			if r0 ~= 0 then
				goto .cam_spadj
			end
			a0 = mnem
			addr.near @a1, advise.m_sub
			invoke sys.streq
			if r0 == 0 then
				r0 = CC_ACT_NEXT
				goto .cam_done
			end
			.cam_spadj:
			t0 = mem64[ccc + CCC_NOPS]
			if t0 ~= 3 then
				r0 = CC_ACT_NEXT
				goto .cam_done
			end
			t0:32 = mem16[ops + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				r0 = CC_ACT_NEXT
				goto .cam_done
			end
			t0:32 = mem16[ops + a64_enc.AO_A]
			if t0 ~= a64_enc.RCLS_SP then
				r0 = CC_ACT_NEXT
				goto .cam_done
			end
			t1 = ops
			t1 += a64_enc.AO_SIZE
			t0:32 = mem16[t1 + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				goto .cam_dynsp
			end
			t0:32 = mem16[t1 + a64_enc.AO_A]
			if t0 ~= a64_enc.RCLS_SP then
				// Allow `add/sub sp, x0..x30, #imm` with explicit `// advise:stack-reset [N]` in raw_entry/naked
				if t0 == a64_enc.RCLS_X then
					t0 = mem64[t1 + a64_enc.AO_B]
					if t0 <s 31 then
						t1 = ops
						t1 += AO_SIZE_2
						t0:32 = mem16[t1 + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_IMM then
							a0 = st
							a1 = mem64[t1 + a64_enc.AO_E]
							invoke advise.eval_pure_i64
							if r1 ~= 0 then
								a0 = ccc
								invoke try_apply_stack_reset
								if r0 ~= 0 then
									r0 = CC_ACT_PROP
									goto .cam_done
								end
							end
						end
					end
				end
				goto .cam_dynsp
			end
			t1 = ops
			t1 += AO_SIZE_2
			t0:32 = mem16[t1 + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_IMM then
				goto .cam_dynsp
			end
			a0 = st
			a1 = mem64[t1 + a64_enc.AO_E]
			invoke advise.eval_pure_i64
			if r1 == 0 then
				goto .cam_dynsp
			end
			mem64[stack + frame.off] = r0
			a0 = mnem
			addr.near @a1, advise.m_sub
			invoke sys.streq
			t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
			t0 = mem64[stack + frame.off]
			a1 = t1
			if r0 ~= 0 then
				a1 += t0
			else
				a1 -= t0
			end
			mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
			if a1 <s t1 then
				a0 = ccc
				a0 += CCC_CUR
				invoke cstate_invalidate_below_sp
			end
			r0 = CC_ACT_PROP
			goto .cam_done

			.cam_dynsp:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_dynsp
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			goto .cam_done

			.cam_ncsp:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_ncsp
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			.cam_done:
		end
		ret
	end

align 4
// cc_step_a64_gen(arg0=ContractCheckCtx*)
// Handles general AArch64 flag/dst/adr/mov/pair_chk effects.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_a64_gen:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, ptr @ abi.s4
		assert_distinct cnt, t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_reg: u64, tmp_sym: u64), align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			mnem = mem64[ccc + CCC_MNEM]
			ops = mem64[ccc + CCC_OPS]

			// Ultra-hot inline fast-path for ~90% of AArch64 GP ops (bypasses 17+37+19=73 table scans!)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'v' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						elseif t1:32 == 'z' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						elseif t1:32 == 'k' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						end
					end
				end
			elseif t0:32 == 'a' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'd' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'd' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				elseif t1:32 == 'n' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'd' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 's' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'u' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'b' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 'l' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'd' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						elseif t1:32 == 'b' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						elseif t1:32 == 'h' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								goto .cag_do_dst
							end
						end
					end
				elseif t1:32 == 's' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'l' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					elseif t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 'c' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'm' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'p' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cag_done
						end
					end
				end
			elseif t0:32 == 'o' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'r' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			elseif t0:32 == 'e' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cag_do_dst
						end
					end
				end
			end

			// Flag-setting AArch64 instructions (first-char gate: only c/t/a/s/n/b/f can set NZCV)
			match t0
				when 'c', 't', 'a', 's', 'n', 'b', 'f' then
					addr.near @ptr, d_ca_flg_tbl
					.wlp_9:
					a1 = mem64[ptr]
					if a1 == 0 then
						goto .cag_nodst
					end
					addr.near @t0, d_ca_flg_tbl
					a1 += t0
					ptr += 8
					t0:32 = mem8[mnem]
					t1:32 = mem8[a1]
					if t0:32 == t1:32 then
						a0 = mnem
						invoke sys.streq
						if r0 ~= 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cag_nodst
						end
					end
					goto .wlp_9
				else
			end

			.cag_nodst:
			// msr nzcv, Xn modifies NZCV condition flags (and writes no GP reg)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t0:32 = mem8[mnem + 1]
				if t0:32 == 's' then
					a0 = mnem
					addr.near @a1, d_cm_msr
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[ccc + CCC_NOPS]
						if t0 >=s 1 then
							t0:32 = mem16[ops + a64_enc.AO_KIND]
							if t0 == a64_enc.AOP_REG then
								t0:32 = mem16[ops + a64_enc.AO_A]
								if t0 == a64_enc.RCLS_SYS then
									t0 = mem64[ops + a64_enc.AO_B]
									movi @t1, 0x5a10
									if t0 == t1 then
										t0 = 1
										mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
									end
								end
							end
						end
						goto .cag_done
					end
				end
			end
			addr.near @ptr, d_ca_nodst_tbl
			.wlp_10:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cag_lse
			end
			addr.near @t0, d_ca_nodst_tbl
			a1 += t0
			ptr += 8
			t0:32 = mem8[mnem]
			t1:32 = mem8[a1]
			if t0:32 == t1:32 then
				a0 = mnem
				invoke sys.streq
				if r0 ~= 0 then
					goto .cag_pair
				end
			end
			goto .wlp_10

			.cag_lse:
			// LSE atomics: st<op>* (no dst), ld<op>*/swp* (dst=o1), casp* (dst=o0,o1), cas* (dst=o0)
			// Fast first-char gate: only c/s/l can match LSE atomics
			t0:32 = mem8[mnem]
			match t0
				when 'c', 's', 'l' then
				else
					goto .cag_do_dst
			end
			addr.near @ptr, d_ca_lse_tbl
			.cag_lse_lp:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cag_do_dst
			end
			addr.near @t0, d_ca_lse_tbl
			a1 += t0
			a0 = mnem
			repeat
				t0:32 = mem8[a1]
				if t0:32 == 0 then
					goto .cag_lse_pfx
				end
				t1:32 = mem8[a0]
				if t0:32 ~= t1:32 then
					break
				end
				a1 += 1
				a0 += 1
			until t0:32 == 0
			ptr += 16
			goto .cag_lse_lp

			.cag_lse_pfx:
			a2 = mem64[ptr + 8]         // kind: 1=cas, 2=casp, 3=ldop/swp, 4=stop
			if a2 ~= 4 then
				t0:32 = mem8[a0]
				if t0:32 == 'a' then
					a0 += 1
				end
			end
			t0:32 = mem8[a0]
			if t0:32 == 'l' then
				a0 += 1
			end
			if a2 ~= 2 then
				t0:32 = mem8[a0]
				if t0:32 == 'b' then
					a0 += 1
				elseif t0:32 == 'h' then
					a0 += 1
				end
			end
			t0:32 = mem8[a0]
			if t0:32 ~= 0 then
				goto .cag_do_dst
			end
			if a2 == 4 then
				// st<op>*: Rs is read-only, no GP register written
				goto .cag_done
			end
			if a2 == 1 then
				// cas*: o0 (Rs) written -> handled by .cag_do_dst
				goto .cag_do_dst
			end
			// kind 2 (casp*) or kind 3 (ld<op>*/swp*): mark o1 written
			mem64[stack + frame.dst_reg] = a2
			t0 = mem64[ccc + CCC_NOPS]
			if t0 >=s 2 then
				ptr = ops
				ptr += a64_enc.AO_SIZE
				t0:32 = mem16[ptr + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ptr + a64_enc.AO_A]
					cnt = mem64[ptr + a64_enc.AO_B]
					if t0 == a64_enc.RCLS_X then
						goto .cag_lse_o1
					end
					if t0 == a64_enc.RCLS_W then
						.cag_lse_o1:
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
							t1 |= t0
							mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + cnt * 8] = a0
							a0 = ccc
							a0 += CCC_CUR
							a1 = t0
							a2 = 0
							invoke cstate_define
						end
					end
				end
			end
			t0 = mem64[stack + frame.dst_reg]
			if t0 == 3 then
				// ld<op>*/swp*: o0 (Rs) is read-only; done
				goto .cag_done
			end
			// casp*: fall through to .cag_do_dst to also mark o0 (Rs) written

			.cag_do_dst:
			t0 = mem64[ccc + CCC_NOPS]
			if t0 == 0 then
				goto .cag_pair
			end
			t0:32 = mem16[ops + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				goto .cag_pair
			end
			t0:32 = mem16[ops + a64_enc.AO_A]
			cnt = mem64[ops + a64_enc.AO_B]
			if t0 == a64_enc.RCLS_SP then
				// Allow `mov sp, x0..x30` with explicit `// advise:stack-reset [N]` in raw_entry/naked
				t1 = mem64[ccc + CCC_NOPS]
				if t1 == 2 then
					a0 = mnem
					addr.near @a1, advise.m_mov
					invoke sys.streq
					if r0 ~= 0 then
						t1 = ops
						t1 += a64_enc.AO_SIZE
						t0:32 = mem16[t1 + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_REG then
							t0:32 = mem16[t1 + a64_enc.AO_A]
							if t0 == a64_enc.RCLS_X then
								t0 = mem64[t1 + a64_enc.AO_B]
								if t0 <s 31 then
									a0 = ccc
									invoke try_apply_stack_reset
									if r0 ~= 0 then
										goto .cag_done
									end
								end
							end
						end
					end
				end
				goto .cag_dynsp
			end
			if t0 == a64_enc.RCLS_WSP then
				.cag_dynsp:
				t0 = mem64[ccc + CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + CCC_ANY_UNPROV] = t0
					t0 = mem64[ccc + CCC_CUR_IDX]
					mem64[ccc + CCC_UNPROV_STMT] = t0
					addr.near @t0, d_s_ct_dynsp
					mem64[ccc + CCC_UNPROV_RSN] = t0
				end
				goto .cag_done
			end
			if t0 == a64_enc.RCLS_X then
				goto .cag_dst_gp
			end
			if t0 == a64_enc.RCLS_W then
				.cag_dst_gp:
				if cnt >=s 31 then
					goto .cag_pair
				end
				mem64[stack + frame.dst_reg] = cnt
				t0 = 1
				if_arch aarch64
					lsl @t0, @t0, @cnt
				elseif_arch x86
					shl @t0, cl
				end
				t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t1 |= t0
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
				a0 = ccc
				a0 += CCC_CUR
				a1 = t0
				a2 = 0
				invoke cstate_define
				// Update CS_REG_SYM[dst] for adr/adrp/add-lo12/mov, otherwise clear
				t0 = mem64[stack + frame.dst_reg]
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				a2 = mem64[t1 + t0 * 8]                 // save previous CS_REG_SYM[dst]
				a0 = 0
				mem64[t1 + t0 * 8] = a0
				t0 = mem64[ccc + CCC_NOPS]
				if t0 == 3 then
					// Preserve CS_REG_SYM[dst] across `add Xd, Xd, lo12(sym) | ((sym) & 0xfff)` after `adrp Xd, sym`
					if a2 >=u 2 then
						mem64[stack + frame.tmp_sym] = a2
						a0 = mnem
						addr.near @a1, advise.m_add
						invoke sys.streq
						if r0 ~= 0 then
							ptr = ops
							ptr += a64_enc.AO_SIZE
							t0:32 = mem16[ptr + a64_enc.AO_KIND]
							if t0 == a64_enc.AOP_REG then
								t0:32 = mem16[ptr + a64_enc.AO_A]
								if t0 == a64_enc.RCLS_X then
									t0 = mem64[ptr + a64_enc.AO_B]
									t1 = mem64[stack + frame.dst_reg]
									if t0 == t1 then
										ptr += a64_enc.AO_SIZE
										t0:32 = mem16[ptr + a64_enc.AO_KIND]
										if t0 == a64_enc.AOP_IMM then
											a1 = mem64[ptr + a64_enc.AO_E]
											t0:32 = mem32[a1 + sapphire.EX_KIND]
											if t0 == sapphire.EXPR_RELOC then
												t1:32 = mem32[a1 + sapphire.EX_OP]
												if t1 == sapphire.RELOC_OP_LO12 then
													a1 = mem64[a1 + sapphire.EX_A]
													a0 = st
													invoke advise.resolve_expr_to_label_sym
													if r0 >=s 0 then
														r0 += 2
														t1 = mem64[stack + frame.tmp_sym]
														if r0 == t1 then
															t0 = mem64[stack + frame.dst_reg]
															t1 = ccc
															t1 += CCC_CUR + advise.CS_REG_SYM
															mem64[t1 + t0 * 8] = r0
														end
													end
												end
											elseif t0 == sapphire.EXPR_BINARY then
												t1:32 = mem32[a1 + sapphire.EX_OP]
												if t1 == sapphire.TOK_AMP then
													a1 = mem64[a1 + sapphire.EX_A]
													a0 = st
													invoke advise.resolve_expr_to_label_sym
													if r0 >=s 0 then
														r0 += 2
														t1 = mem64[stack + frame.tmp_sym]
														if r0 == t1 then
															t0 = mem64[stack + frame.dst_reg]
															t1 = ccc
															t1 += CCC_CUR + advise.CS_REG_SYM
															mem64[t1 + t0 * 8] = r0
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
					goto .cag_pair
				end
				if t0 ~= 2 then
					goto .cag_pair
				end
				a0 = mnem
				addr.near @a1, d_cm_adr
				invoke sys.streq
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, d_cm_adrp
					invoke sys.streq
				end
				if r0 ~= 0 then
					ptr = ops
					ptr += a64_enc.AO_SIZE
					t0:32 = mem16[ptr + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_IMM then
						a0 = st
						a1 = mem64[ptr + a64_enc.AO_E]
						invoke advise.resolve_expr_to_label_sym
						if r0 >=s 0 then
							r0 += 2
							t0 = mem64[stack + frame.dst_reg]
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							mem64[t1 + t0 * 8] = r0
						end
					end
					goto .cag_pair
				end
				a0 = mnem
				addr.near @a1, advise.m_mov
				invoke sys.streq
				if r0 ~= 0 then
					ptr = ops
					ptr += a64_enc.AO_SIZE
					t0:32 = mem16[ptr + a64_enc.AO_KIND]
					if t0 == a64_enc.AOP_REG then
						t0:32 = mem16[ptr + a64_enc.AO_A]
						if t0 == a64_enc.RCLS_X then
							t0 = mem64[ptr + a64_enc.AO_B]
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							if t0 == 31 then
								a0 = 1
							else
								a0 = mem64[t1 + t0 * 8]
							end
							t0 = mem64[stack + frame.dst_reg]
							mem64[t1 + t0 * 8] = a0
						end
					elseif t0 == a64_enc.AOP_IMM then
						a0 = st
						a1 = mem64[ptr + a64_enc.AO_E]
						invoke advise.eval_pure_i64
						if r1 ~= 0 then
							if r0 == 0 then
								t0 = mem64[stack + frame.dst_reg]
								t1 = ccc
								t1 += CCC_CUR + advise.CS_REG_SYM
								a0 = 1
								mem64[t1 + t0 * 8] = a0
							end
						end
					end
				end
				goto .cag_pair
			end
			if t0 >=s a64_enc.RCLS_B then
				if t0 <=s a64_enc.RCLS_V then
					t0 = 1
					if_arch aarch64
						lsl @t0, @t0, @cnt
					elseif_arch x86
						shl @t0, cl
					end
					t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
					t1 |= t0
					mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
					a0 = ccc
					a0 += CCC_CUR
					a1 = 0
					a2 = t0
					invoke cstate_define
				end
			end

			.cag_pair:
			// Non-SP stp/ldp/ldnp/ldxp/ldaxp/ldpsw pre/post base update & 2nd loaded reg
			a0 = mnem
			addr.near @a1, advise.m_stp
			invoke sys.streq
			if r0 ~= 0 then
				goto .cag_pc_wb
			end
			addr.near @ptr, d_ca_pair_ld_tbl
			.wlp_pair_ld:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cag_done
			end
			addr.near @t0, d_ca_pair_ld_tbl
			a1 += t0
			ptr += 8
			a0 = mnem
			invoke sys.streq
			if r0 ~= 0 then
				goto .cag_pc_ld
			end
			goto .wlp_pair_ld
			.cag_pc_ld:
			t0 = mem64[ccc + CCC_NOPS]
			if t0 >=s 2 then
				ptr = ops
				ptr += a64_enc.AO_SIZE
				t0:32 = mem16[ptr + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					t0:32 = mem16[ptr + a64_enc.AO_A]
					cnt = mem64[ptr + a64_enc.AO_B]
					if t0 == a64_enc.RCLS_X then
						goto .cag_pc_lgp
					end
					if t0 == a64_enc.RCLS_W then
						.cag_pc_lgp:
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
							t1 |= t0
							mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + cnt * 8] = a0
							a0 = ccc
							a0 += CCC_CUR
							a1 = t0
							a2 = 0
							invoke cstate_define
						end
					elseif t0 >=s a64_enc.RCLS_S then
						if t0 <=s a64_enc.RCLS_Q then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
							t1 |= t0
							mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
							a0 = ccc
							a0 += CCC_CUR
							a1 = 0
							a2 = t0
							invoke cstate_define
						end
					end
				end
			end
			.cag_pc_wb:
			t0 = mem64[ccc + CCC_NOPS]
			if t0 == 3 then
				ptr = ops
				ptr += AO_SIZE_2
				t0:32 = mem16[ptr + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_MEM then
					t0:32 = mem16[ptr + a64_enc.AO_A]
					if t0 == a64_enc.AMEM_PRE then
						goto .cag_pc_wb2
					end
					if t0 == a64_enc.AMEM_POST then
						.cag_pc_wb2:
						cnt = mem64[ptr + a64_enc.AO_B]
						if cnt <s 31 then
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
							t1 |= t0
							mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + cnt * 8] = a0
						elseif cnt == 31 then
							a1 = mem64[ptr + a64_enc.AO_E]
							r0 = 0
							if a1 ~= 0 then
								a0 = st
								invoke advise.eval_pure_i64
								if r1 == 0 then
									goto .cag_dynsp
								end
							end
							t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
							a1 = t1
							a1 -= r0
							mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
							if a1 <s t1 then
								a0 = ccc
								a0 += CCC_CUR
								invoke cstate_invalidate_below_sp
							end
						end
					end
				end
			end
			.cag_done:
		end
		ret
	end

align 4
// cc_step_x86_ctrl(arg0=ContractCheckCtx*) -> ret0=CC_ACT_*
// Handles x86 ret, syscall, call, mech_call, jmp, jcc.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_x86_ctrl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, mc @ abi.s3
		// 0-stack fast first-char rejection before frame save: only ret/iret*/sysret*/syscall/call/jmp/j*/loop* can match
		t1 = mem64[a0 + CCC_MNEM]
		t0:32 = mem8[t1]
		match t0
			when 'r', 'i', 's', 'c', 'j', 'l' then
			else
				r0 = CC_ACT_NEXT
				ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			mnem = mem64[ccc + CCC_MNEM]

			// 1. ret (including `ret imm16`)
			a0 = mnem
			addr.near @a1, advise.m_ret
			invoke sys.streq
			if r0 ~= 0 then
				// Require the entry return address at the top of stack before
				// ret imm cleanup, except for intentional raw_entry kernels.
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 == 0 then
					t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					if t0 ~= 0 then
						t1 = mem64[ccc + CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 9
							mem64[ccc + CCC_VAL_ERR] = t1
						end
					end
				end
				t0 = mem64[ccc + CCC_NOPS]
				if t0 == 1 then
					t1 = mem64[ccc + CCC_OPS]
					t0:32 = mem8[t1 + x86_enc.XO_KIND]
					if t0 ~= x86_enc.XOP_IMM then
						goto .cxc_ret_dynsp
					end
					a0 = st
					a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
					invoke advise.eval_pure_i64
					if r1 == 0 then
						.cxc_ret_dynsp:
						t0 = 0
						mem64[ccc + CCC_FALLS_THRU] = t0
						t0 = mem64[ccc + CCC_ANY_UNPROV]
						if t0 == 0 then
							t0 = 1
							mem64[ccc + CCC_ANY_UNPROV] = t0
							t0 = mem64[ccc + CCC_CUR_IDX]
							mem64[ccc + CCC_UNPROV_STMT] = t0
							addr.near @t0, d_s_ct_dynsp
							mem64[ccc + CCC_UNPROV_RSN] = t0
						end
						r0 = CC_ACT_PROP
						goto .cxc_done
					end
					t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					t0 -= r0
					mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
				end
				r0 = CC_ACT_RET
				goto .cxc_done
			end

			// 1b. iretq / iret / iretd / iretw / sysretq / sysret (valid terminators in naked/raw_entry contracts)
			a0 = mnem
			addr.near @a1, d_xm_iretq
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_xm_iret
				invoke sys.streq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_xm_iretd
				invoke sys.streq
			end
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_xm_iretw
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 ~= 0 then
					// Hardware iret* restores RFLAGS from the interrupt frame!
					t1 = 0
					mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t1
					r0 = CC_ACT_RET
					goto .cxc_done
				end
				t1 = 0
				mem64[ccc + CCC_FALLS_THRU] = t1
				t1 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t1
				r0 = CC_ACT_PROP
				goto .cxc_done
			end
			a0 = mnem
			addr.near @a1, d_xm_sysretq
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_xm_sysret
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t1
					r0 = CC_ACT_RET
					goto .cxc_done
				end
				t1 = 0
				mem64[ccc + CCC_FALLS_THRU] = t1
				t1 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t1
				r0 = CC_ACT_PROP
				goto .cxc_done
			end

			// 2. syscall
			a0 = mnem
			addr.near @a1, d_xm_syscall
			invoke sys.streq
			if r0 ~= 0 then
				t0 = (1 << 0) | (1 << 1) | (1 << 11)
				t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t1 |= t0
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
				t0 = 1
				mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
				// rcx and r11 are hardware-clobbered (unspecified); rax is the defined return value
				a0 = ccc
				a0 += CCC_CUR
				a1 = (1 << 1) | (1 << 11)
				a2 = 0
				invoke cstate_clobber
				a0 = mem64[ccc + CCC_CUR_CLOB]
				t0 = 0
				mem64[a0 + 16] = t0
				mem64[a0 + 24] = t0
				mem64[a0 + 176] = t0
				mem64[a0 + 184] = t0
				a0 = ccc
				a0 += CCC_CUR
				a1 = 1
				a2 = 0
				invoke cstate_define
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				t0 = 0
				mem64[t1] = t0
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + CCC_FALLS_THRU] = t1
				end
				r0 = CC_ACT_PROP
				goto .cxc_done
			end

			// 3. call
			a0 = mnem
			addr.near @a1, advise.xm_call
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cxc_mech_call
				end
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 1 then
					goto .cxc_call_indir
				end
				t1 = mem64[ccc + CCC_OPS]
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					goto .cxc_call_indir
				end
				// Direct call to the next instruction address pushes a return
				// address and falls through; the matching pop consumes it.
				a0 = st
				a1 = mem64[ccc + CCC_SYM2STMT]
				a2 = mem64[ccc + CCC_CUR_IDX]
				invoke advise.is_fallthrough_call
				if r0 ~= 0 then
					t1:32 = mem16[st + sapphire.SN_BITS]
					t1 >>= 3
					t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
					t0 += t1
					mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
					a0 = ccc
					a0 += CCC_CUR
					a1 = t0
					a2 = t1
					invoke cstate_invalidate_range
					r0 = CC_ACT_PROP
					goto .cxc_done
				end
				t1 = mem64[ccc + CCC_OPS]
				a0 = st
				a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					// A direct ELF32 PLT call names a linker-bound external.
					// Only accept the exact plt(symbol) shape, never arithmetic,
					// a writable slot or a relocation to a local definition.
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 ~= sapphire.ABI_SYSV_X86 then
						goto .cxc_uncon
					end
					t1 = mem64[ccc + CCC_OPS]
					a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
					if a1 == 0 then
						goto .cxc_uncon
					end
					t0:32 = mem32[a1 + sapphire.EX_KIND]
					if t0 ~= sapphire.EXPR_RELOC then
						goto .cxc_uncon
					end
					t0:32 = mem32[a1 + sapphire.EX_OP]
					if t0 ~= sapphire.RELOC_OP_PLT then
						goto .cxc_uncon
					end
					a1 = mem64[a1 + sapphire.EX_A]
					t0:32 = mem32[a1 + sapphire.EX_KIND]
					if t0 ~= sapphire.EXPR_SYM then
						goto .cxc_uncon
					end
					a1 = mem64[a1 + sapphire.EX_B]
					a0 = mem64[st + sapphire.SN_MOD]
					invoke core.find_ordinary_sym
					if r0 <s 0 then
						goto .cxc_uncon
					end
					mc = r0
					a0 := r0
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 ~= sapphire.SYM_EXTERN then
						goto .cxc_uncon
					end
					r0 = mc
					mc = 1
				end
				.cxc_call_target:
				t0 = mem64[ccc + CCC_BY_SYM]
				r0 = mem64[t0 + r0 * 8]
				if r0 == 0 then
					goto .cxc_uncon
				end
				if mc ~= 0 then
					t0 = mem64[r0 + sapphire.CT_FLAGS]
					t1 = sapphire.CT_FLG_CALLBACK | sapphire.CT_FLG_HAS_ARGS | sapphire.CT_FLG_HAS_SNET
					t0 &= t1
					if t0 ~= t1 then
						goto .cxc_uncon
					end
				end
				goto .cxc_call_have_ct
				.cxc_call_indir:
				// A 64-bit register can carry an exact label from lea or mov.
				// Resolve it like a direct call; an unknown register still permits an annotation.
				t0 = mem64[ccc + CCC_NOPS]
				if t0 == 1 then
					t1 = mem64[ccc + CCC_OPS]
					t0:32 = mem8[t1 + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						t0 = smem8[t1 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP64 then
							t0:32 = mem8[t1 + x86_enc.XO_RNUM]
							if t0 <u 16 then
								t1 = ccc
								t1 += CCC_CUR + advise.CS_REG_SYM
								r0 = mem64[t1 + t0 * 8]
								if r0 == 1 then
									goto .cxc_indir
								end
								if r0 >=s 2 then
									r0 -= 2
									mc = r0
									a0 := r0
									invoke core.sym_ptr
									t0 = mem64[r0 + sapphire.SM_KIND]
									if t0 ~= 0 then
										goto .cxc_uncon
									end
									r0 = mc
									mc = 0
									goto .cxc_call_target
								end
							end
						end
					end
				end
				// Only a proven IAT reference carries implicit call effects. A
				// writable pointer with a coincidentally matching name does not.
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 ~= sapphire.ABI_WIN32_X86 then
					goto .annotated
				end
				t1 = mem64[ccc + CCC_OPS]
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_MEM then
					goto .annotated
				end
				t0 = mem64[t1 + x86_enc.XO_BASE_CLS]
				a1:32 = mem8[t1 + x86_enc.XO_IDX_CLS]
				t0 |= a1
				if t0 ~= 0 then
					goto .annotated
				end
				a1 = mem64[t1 + x86_enc.XO_DISP]
				if a1 == 0 then
					goto .annotated
				end
				t0:32 = mem32[a1 + sapphire.EX_KIND]
				if t0 ~= sapphire.EXPR_SYM then
					goto .annotated
				end
				a1 = mem64[a1 + sapphire.EX_B]
				a0 = mem64[st + sapphire.SN_MOD]
				invoke core.find_ordinary_sym
				a0 := r0
				invoke core.resolve_alias_sym
				if r0 <s 0 then
					goto .annotated
				end
				mc = r0
				a0 := r0
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_EXTERN then
					goto .annotated
				end
				t0 = mem64[ccc + CCC_BY_SYM]
				r0 = mem64[t0 + mc * 8]
				if r0 ~= 0 then
					t0 = mem64[r0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_IAT
					if t0 ~= 0 then
						goto .cxc_call_have_ct
					end
				end
				.annotated:
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				a2 = mem64[st + sapphire.SN_MOD]
				invoke find_call_contract_at
				if r0 == 0 then
					goto .cxc_indir
				end
				.cxc_call_have_ct:
				mc = r0
				a0 = ccc
				a1 = mc
				a2 = 1          // x86 call (+ABI return-word smax)
				invoke cc_apply_call_effects
				t0 = mem64[mc + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					t1 = 0
					mem64[ccc + CCC_FALLS_THRU] = t1
				end
				r0 = CC_ACT_PROP
				goto .cxc_done
			end

			// 4. jmp
			a0 = mnem
			addr.near @a1, advise.xm_jmp
			invoke sys.streq
			if r0 ~= 0 then
				mc = mem64[st + sapphire.SN_MECH_CALL]
				if mc ~= 0 then
					goto .cxc_mech_call
				end
				t0 = 0
				mem64[ccc + CCC_FALLS_THRU] = t0
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 1 then
					r0 = CC_ACT_JT
					goto .cxc_done
				end
				t1 = mem64[ccc + CCC_OPS]
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					if t0 == x86_enc.XOP_REG then
						t0 = smem8[t1 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP64 then
							t0:32 = mem8[t1 + x86_enc.XO_RNUM]
							if t0 <u 16 then
								t1 = ccc
								t1 += CCC_CUR + advise.CS_REG_SYM
								r0 = mem64[t1 + t0 * 8]
								if r0 == 1 then
									goto .cxc_indir
								end
								if r0 >=s 2 then
									r0 -= 2
									goto .cxc_jmp_target
								end
							end
						end
					end
					r0 = CC_ACT_JT
					goto .cxc_done
				end
				a0 = st
				a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cxc_unres
				end
				.cxc_jmp_target:
				mc = r0         // tsid
				t0 = mem64[ccc + CCC_SYM_IDX]
				if mc ~= t0 then
					a0 = mc
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 == 0 then
						t0 = mem64[ccc + CCC_BY_SYM]
						r0 = mem64[t0 + mc * 8]
						if r0 ~= 0 then
							mem64[ccc + CCC_TAIL_CALLEE] = r0
							r0 = CC_ACT_TAIL
							goto .cxc_done
						end
					end
				end
				t0 = mem64[ccc + CCC_SYM2STMT]
				t1 = mem64[t0 + mc * 8]
				mem64[ccc + CCC_BR_TGT] = t1
				r0 = CC_ACT_PROP
				goto .cxc_done
			end

			// 5. j<cc>, jrcxz/jecxz/jcxz, loop/loope/loopz/loopne/loopnz
			t0 = mem8[mnem]
			if t0 == 'j' then
				a0 = mnem
				a0 += 1
				invoke advise.x86_cc_read_flags
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
				a0 = mnem
				addr.near @a1, d_xm_jrcxz
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
				a0 = mnem
				addr.near @a1, d_xm_jecxz
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
				a0 = mnem
				addr.near @a1, d_xm_jcxz
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxc_cbr_tgt
				end
			elseif t0 == 'l' then
				a0 = mnem
				addr.near @a1, d_xm_loop
				invoke sys.streq
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, d_xm_loope
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, d_xm_loopz
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, d_xm_loopne
					invoke sys.streq
				end
				if r0 == 0 then
					a0 = mnem
					addr.near @a1, d_xm_loopnz
					invoke sys.streq
				end
				if r0 ~= 0 then
					t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
					t0 |= 1 << 1
					mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
					t1 = ccc
					t1 += CCC_CUR + advise.CS_REG_SYM
					t0 = 0
					mem64[t1 + 8] = t0
					.cxc_cbr_tgt:
					t0 = mem64[ccc + CCC_NOPS]
					if t0 ~= 1 then
						goto .cxc_unres
					end
					t1 = mem64[ccc + CCC_OPS]
					t0:32 = mem8[t1 + x86_enc.XO_KIND]
					if t0 ~= x86_enc.XOP_IMM then
						goto .cxc_unres
					end
					a0 = st
					a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
					invoke advise.resolve_expr_to_label_sym
					if r0 <s 0 then
						goto .cxc_unres
					end
					t0 = mem64[ccc + CCC_SYM2STMT]
					t1 = mem64[t0 + r0 * 8]
					mem64[ccc + CCC_BR_TGT] = t1
					r0 = CC_ACT_PROP
					goto .cxc_done
				end
			end
			r0 = CC_ACT_NEXT
			goto .cxc_done

			.cxc_mech_call:
			a0 = st
			a1 = mem64[mc + 8]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cxc_uncon
			end
			t0 = mem64[ccc + CCC_BY_SYM]
			r0 = mem64[t0 + r0 * 8]
			if r0 == 0 then
				goto .cxc_uncon
			end
			mnem = r0           // callee ct
			t0 = mem64[mc]      // 1=call, 2=tail
			a0 = ccc
			a1 = mnem
			if t0 == 1 then
				a2 = 3          // x86 mech call (+8 smax)
			else
				a2 = 5          // mech tail
			end
			invoke cc_apply_call_effects
			t0 = mem64[mc]
			if t0 == 1 then
				t1 = 1
				mem64[ccc + CCC_FALLS_THRU] = t1
				r0 = CC_ACT_PROP
			else
				t1 = 0
				mem64[ccc + CCC_FALLS_THRU] = t1
				t0 = mem64[mnem + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_NORETURN
				if t0 ~= 0 then
					r0 = CC_ACT_PROP
				else
					r0 = CC_ACT_RET
				end
			end
			goto .cxc_done

			.cxc_indir:
			t0 = 0
			mem64[ccc + CCC_FALLS_THRU] = t0
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_indir
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			goto .cxc_done

			.cxc_uncon:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_uncon
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			goto .cxc_done

			.cxc_unres:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_unres
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			.cxc_done:
		end
		ret
	end

align 4
// cc_step_x86_mem(arg0=ContractCheckCtx*) -> ret0=CC_ACT_PROP or CC_ACT_NEXT
// Handles x86 push, pop, sub/add rsp, movsb/stosb/cpuid/xgetbv/div/idiv/1-op mul/xchg,
// and mov/movdqu/movdqa/movups/movaps (callback store check + rsp spill/restore).
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_x86_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3, gp @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, op1 @ abi.s4
		assert_distinct cnt, t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_xmm: u64, tmp: u64), align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			mnem = mem64[ccc + CCC_MNEM]
			ops = mem64[ccc + CCC_OPS]

			// Fast first-char rejection & direct jump for plain `mov` (most frequent x86 insn)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'v' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 0
							mem64[stack + frame.is_xmm] = t0
							goto .cxm_mr_go
						end
					end
				end
			else
				match t0
					when 'e' then
						a0 = mnem
						addr.near @a1, d_xm_enter
						invoke sys.streq
						if r0 ~= 0 then
							goto .cxm_frame_pointer
						end
						r0 = CC_ACT_NEXT
						goto .cxm_done
					when 'p', 'c', 'l', 's', 'a', 'x', 'r', 'd', 'i', 'v', 'o' then
					else
						r0 = CC_ACT_NEXT
						goto .cxm_done
				end
			end

			// 1. push (ABI-word default, 2-byte for 16-bit reg/mem)
			a0 = mnem
			addr.near @a1, advise.xm_push
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 1 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				a2 = 8
				t0:32 = mem16[st + sapphire.SN_BITS]
				if t0 == 16 then
					a2 = 2
				elseif t0 == 32 then
					a2 = 4
				end
				t1:32 = mem8[ops + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP16 then
						a2 = 2
					end
				elseif t1 == x86_enc.XOP_MEM then
					t0:32 = mem8[ops + x86_enc.XO_SZHINT]
					if t0 == 2 then
						a2 = 2
					end
				end
				t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				t0 += a2
				mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
				if t1 == x86_enc.XOP_REG then
					t1 = smem8[ops + x86_enc.XO_RCLS]
					gp = mem64[ccc + CCC_X86_GP]
					if t1 == gp then
						t1:32 = mem8[ops + x86_enc.XO_RNUM]
						if t1 ~= 4 then
							a0 = ccc
							a0 += CCC_CUR
							a1 = t0
							a2 = t1
							if gp == x86_enc.XR_GP32 then
								a2 += 32
							end
							invoke cstate_save_slot
							r0 = CC_ACT_PROP
							goto .cxm_done
						end
					end
				end
				a0 = ccc
				a0 += CCC_CUR
				a1 = t0
				invoke cstate_invalidate_range
				r0 = CC_ACT_PROP
				goto .cxm_done
			end

			// 2. pop (ABI-word default, 2-byte for 16-bit reg/mem)
			a0 = mnem
			addr.near @a1, advise.xm_pop
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 1 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				t1:32 = mem16[st + sapphire.SN_BITS]
				t1 >>= 3
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP16 then
						t1 = 2
					end
				elseif t0 == x86_enc.XOP_MEM then
					t0:32 = mem8[ops + x86_enc.XO_SZHINT]
					if t0 == 2 then
						t1 = 2
					end
				end
				mem64[stack + frame.is_xmm] = t1        // reuse is_xmm for pop delta
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					gp = mem64[ccc + CCC_X86_GP]
					if t0 == gp then
						cnt:32 = mem8[ops + x86_enc.XO_RNUM]
						if cnt == 4 then
							goto .cxm_dynsp
						end
						mem64[stack + frame.tmp] = cnt
						a0 = ccc
						a0 += CCC_CUR
						a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
						a2 = cnt
						if gp == x86_enc.XR_GP32 then
							a2 += 32
						end
						invoke cstate_try_restore
						if r0 == 0 then
							cnt = mem64[stack + frame.tmp]
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
							t1 |= t0
							mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + cnt * 8] = a0
							a0 = ccc
							a0 += CCC_CUR
							a1 = t0
							a2 = 0
							invoke cstate_define
						end
						// A temporary save transports the old value, including its
						// undefined state. No register is nested in one expansion.
						t1 = mem32[ccc + CCC_CUR + advise.CS_TEMP_UNSP]
						if t1 ~= 0 then
							cnt = mem64[stack + frame.tmp]
							t0 = 1
							if_arch aarch64
								lsl @t0, @t0, @cnt
							elseif_arch x86
								shl @t0, cl
							end
							t0 &= t1
							t1 ^= t0
							mem32[ccc + CCC_CUR + advise.CS_TEMP_UNSP] = t1:32
							a0 = ccc
							a0 += CCC_CUR
							a1 = t0
							a2 = 0
							invoke cstate_clobber
						end
					elseif t0 == x86_enc.XR_GP16 then
						cnt:32 = mem8[ops + x86_enc.XO_RNUM]
						if cnt == 4 then
							goto .cxm_dynsp
						end
						t0 = 1
						if_arch aarch64
							lsl @t0, @t0, @cnt
						elseif_arch x86
							shl @t0, cl
						end
						t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
						t1 |= t0
						mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
						t1 = ccc
						t1 += CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + cnt * 8] = a0
						a0 = ccc
						a0 += CCC_CUR
						a1 = t0
						a2 = 0
						invoke cstate_define
					end
				end
				t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				t1 = mem64[stack + frame.is_xmm]
				t0 -= t1
				if t0 <s 0 then
					t1 = mem64[ccc + CCC_CD]
					t1 = mem64[t1 + sapphire.CT_FLAGS]
					t1 &= sapphire.CT_FLG_RAW_ENTRY
					if t1 == 0 then
						t1 = mem64[ccc + CCC_VAL_ERR]
						if t1 == 0 then
							t1 = 8
							mem64[ccc + CCC_VAL_ERR] = t1
						end
					end
				end
				mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
				a0 = ccc
				a0 += CCC_CUR
				a1 = t0
				invoke cstate_invalidate_below_sp
				// pop [rsp + disp] writes using post-pop rsp
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_MEM then
					t0 = mem64[ops + x86_enc.XO_BASE_CLS]
					gp = mem64[ccc + CCC_X86_GP]
					if t0 == gp then
						t0 = mem64[ops + x86_enc.XO_BASE_NUM]
						if t0 == 4 then
							t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
							if t0 == 0 then
								a1 = mem64[ops + x86_enc.XO_DISP]
								r0 = 0
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 == 0 then
										r0 = CC_ACT_PROP
										goto .cxm_done
									end
								end
								a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
								a1 -= r0
								a2 = mem64[stack + frame.is_xmm]
								a0 = ccc
								a0 += CCC_CUR
								invoke cstate_invalidate_range
							end
						end
					end
				end
				r0 = CC_ACT_PROP
				goto .cxm_done
			end

			// 2b. 0-operand special ops: pushf*/popf*, cqo/cdq/cwd, cbw/cwde/cdqe, leave, string ops
			t0 = mem64[ccc + CCC_NOPS]
			if t0 == 0 then
				// Implicit writes must also kill register-held call targets.
				addr.near @op1, d_implicit_gp
				.cxm_implicit:
				a1 = mem64[op1]
				if a1 ~= 0 then
					addr.near @a0, d_implicit_gp
					a1 += a0
					a0 = mnem
					invoke sys.streq
					if r0 == 0 then
						op1 += 16
						goto .cxm_implicit
					end
					op1 = mem64[op1 + 8]
					t0 = mem64[ccc + CCC_INS]
					t0:32 = mem8[t0 + x86_enc.XI_REP]
					if t0 ~= 0 then
						op1 |= 1 << 1
					end
					cnt = 0
					goto .cxm_implicit_write
				end
				op1 = 0                     // 0 = pushf*, 1 = popf* (callee-saved across sys.streq)
				a0 = mnem
				addr.near @a1, d_xm_pushfq
				invoke sys.streq
				if r0 ~= 0 then
					cnt = 8
				else
					a0 = mnem
					addr.near @a1, d_xm_popfq
					invoke sys.streq
					if r0 ~= 0 then
						cnt = 8
						op1 = 1
					else
						a0 = mnem
						addr.near @a1, d_xm_pushf
						invoke sys.streq
						if r0 ~= 0 then
							t0:32 = mem16[st + sapphire.SN_BITS]
							if t0 == 16 then
								cnt = 2
							elseif t0 == 32 then
								cnt = 4
							else
								cnt = 8
							end
						else
							a0 = mnem
							addr.near @a1, d_xm_popf
							invoke sys.streq
							if r0 ~= 0 then
								op1 = 1
								t0:32 = mem16[st + sapphire.SN_BITS]
								if t0 == 16 then
									cnt = 2
								elseif t0 == 32 then
									cnt = 4
								else
									cnt = 8
								end
							else
								a0 = mnem
								addr.near @a1, d_xm_pushfw
								invoke sys.streq
								if r0 ~= 0 then
									cnt = 2
								else
									a0 = mnem
									addr.near @a1, d_xm_popfw
									invoke sys.streq
									if r0 ~= 0 then
										cnt = 2
										op1 = 1
									else
										a0 = mnem
										addr.near @a1, d_xm_pushfd
										invoke sys.streq
										if r0 ~= 0 then
											cnt = 4
										else
											a0 = mnem
											addr.near @a1, d_xm_popfd
											invoke sys.streq
											if r0 ~= 0 then
												cnt = 4
												op1 = 1
											else
												cnt = 0
											end
										end
									end
								end
							end
						end
					end
				end
				if cnt ~= 0 then
					if op1 == 0 then
						// pushf*: sdepth += delta, invalidate overlapping slots, preserve CS_MFLAGS
						a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
						a1 += cnt
						mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
						a0 = ccc
						a0 += CCC_CUR
						a2 = cnt
						invoke cstate_invalidate_range
					else
						// popf*: sdepth -= delta, invalidate slots below SP, clobbers flags
						a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
						a1 -= cnt
						if a1 <s 0 then
							t0 = mem64[ccc + CCC_CD]
							t0 = mem64[t0 + sapphire.CT_FLAGS]
							t0 &= sapphire.CT_FLG_RAW_ENTRY
							if t0 == 0 then
								t0 = mem64[ccc + CCC_VAL_ERR]
								if t0 == 0 then
									t0 = 8
									mem64[ccc + CCC_VAL_ERR] = t0
								end
							end
						end
						mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
						t0 = 1
						mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
						a0 = ccc
						a0 += CCC_CUR
						invoke cstate_invalidate_below_sp
					end
					r0 = CC_ACT_PROP
					goto .cxm_done
				end

				// Both enter and leave replace rbp and change the stack frame.
				a0 = mnem
				addr.near @a1, d_xm_leave
				invoke sys.streq
				if r0 ~= 0 then
					.cxm_frame_pointer:
					t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
					t0 |= 1 << 5
					mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
					t1 = ccc
					t1 += CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1 + 40] = a0
					a0 = ccc
					a0 += CCC_CUR
					a1 = 1 << 5
					a2 = 0
					invoke cstate_define
					goto .cxm_dynsp
				end
			end

			// 2c. String ops (0-operand or explicit-memory-operand): movs[bwdq], stos[bwdq], lods[bwdq], scas[bwdq], cmps[bwdq]
			// Guard against SSE2 `movsd`/`cmpsd` with XMM operands (explicit string operands are always XOP_MEM).
			t0 = mem64[ccc + CCC_NOPS]
			t1 = 1
			if t0 ~= 0 then
				a0:32 = mem8[ops + x86_enc.XO_KIND]
				if a0 ~= x86_enc.XOP_MEM then
					t1 = 0
				elseif t0 >=u 2 then
					a0:32 = mem8[ops + x86_enc.XO_SIZE + x86_enc.XO_KIND]
					if a0 ~= x86_enc.XOP_MEM then
						t1 = 0
					end
				end
			end
			if t1 ~= 0 then
				t0:32 = mem8[mnem]
				if t0:32 ~= 0 then
					t0:32 = mem8[mnem + 1]
					if t0:32 ~= 0 then
						t0:32 = mem8[mnem + 2]
						if t0:32 ~= 0 then
							t0:32 = mem8[mnem + 3]
							if t0:32 == 's' then
								t0:32 = mem8[mnem + 4]
								t1 = 0
								if t0:32 == 'b' then
									t1 = 1
								elseif t0:32 == 'w' then
									t1 = 1
								elseif t0:32 == 'd' then
									t1 = 1
								elseif t0:32 == 'q' then
									t1 = 1
								end
								if t1 ~= 0 then
									t0:32 = mem8[mnem + 5]
									if t0:32 == 0 then
										op1 = 0
										cnt = 0
										a0 = mnem
										addr.near @a1, d_xm_p_movs
										invoke advise.str_has_prefix
										if r0 ~= 0 then
											op1 = (1 << 6) | (1 << 7) | (1 << 1)
											cnt = 0
										else
											a0 = mnem
											addr.near @a1, d_xm_p_stos
											invoke advise.str_has_prefix
											if r0 ~= 0 then
												op1 = (1 << 7) | (1 << 1)
												cnt = 0
											else
												a0 = mnem
												addr.near @a1, d_xm_p_lods
												invoke advise.str_has_prefix
												if r0 ~= 0 then
													op1 = (1 << 0) | (1 << 6) | (1 << 1)
													cnt = 0
												else
													a0 = mnem
													addr.near @a1, d_xm_p_scas
													invoke advise.str_has_prefix
													if r0 ~= 0 then
														op1 = (1 << 7) | (1 << 1)
														cnt = 1
													else
														a0 = mnem
														addr.near @a1, d_xm_p_cmps
														invoke advise.str_has_prefix
														if r0 ~= 0 then
															op1 = (1 << 6) | (1 << 7) | (1 << 1)
															cnt = 1
														else
															cnt = 0
														end
													end
												end
											end
										end
										if op1 ~= 0 then
											.cxm_implicit_write:
											t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
											t0 |= op1
											mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
											if cnt ~= 0 then
												t0 = 1
												mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
											end
											a0 = ccc
											a0 += CCC_CUR
											a1 = op1
											invoke cstate_clear_reg_sym
											a0 = ccc
											a0 += CCC_CUR
											a1 = op1
											a2 = 0
											invoke cstate_define
											r0 = CC_ACT_PROP
											goto .cxm_done
										end
									end
								end
							end
						end
					end
				end
			end

			// 3. sub/add rsp, imm
			a0 = mnem
			addr.near @a1, advise.m_sub
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_is_ra
			end
			a0 = mnem
			addr.near @a1, advise.m_add
			invoke sys.streq
			if r0 ~= 0 then
				.cxm_is_ra:
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 2 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				t0 = smem8[ops + x86_enc.XO_RCLS]
				gp = mem64[ccc + CCC_X86_GP]
				if t0 ~= gp then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				t0:32 = mem8[ops + x86_enc.XO_RNUM]
				if t0 ~= 4 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				t0 = 1
				mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
				op1 = ops
				op1 += x86_enc.XO_SIZE
				t0:32 = mem8[op1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					goto .cxm_dynsp
				end
				a0 = st
				a1 = mem64[op1 + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .cxm_dynsp
				end
				mem64[stack + frame.tmp] = r0
				a0 = mnem
				addr.near @a1, advise.m_sub
				invoke sys.streq
				t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				t0 = mem64[stack + frame.tmp]
				a1 = t1
				if r0 ~= 0 then
					a1 += t0
				else
					a1 -= t0
				end
				if a1 <s 0 then
					t0 = mem64[ccc + CCC_CD]
					t0 = mem64[t0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_RAW_ENTRY
					if t0 == 0 then
						t0 = mem64[ccc + CCC_VAL_ERR]
						if t0 == 0 then
							t0 = 8
							mem64[ccc + CCC_VAL_ERR] = t0
						end
					end
				end
				mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a1
				if a1 <s t1 then
					a0 = ccc
					a0 += CCC_CUR
					invoke cstate_invalidate_below_sp
				end
				r0 = CC_ACT_PROP
				goto .cxm_done
			end

			// 4. Special instructions: cpuid, xgetbv, rdmsr/rdtsc/rdpmc/rdtscp, cmpxchg*, div/idiv/1-op mul/imul, xchg/xadd
			a0 = mnem
			addr.near @a1, d_xm_cpuid
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= 15
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				mem64[t1 + 8] = a0
				mem64[t1 + 16] = a0
				mem64[t1 + 24] = a0
				a0 = ccc
				a0 += CCC_CUR
				a1 = 15
				a2 = 0
				invoke cstate_define
				r0 = CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, d_xm_xgetbv
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_ad_noflg
			end
			a0 = mnem
			addr.near @a1, d_xm_rdmsr
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_ad_noflg
			end
			a0 = mnem
			addr.near @a1, d_xm_rdtsc
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_ad_noflg
			end
			a0 = mnem
			addr.near @a1, d_xm_rdpmc
			invoke sys.streq
			if r0 ~= 0 then
				.cxm_ad_noflg:
				t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= 1
				t0 |= 4
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				mem64[t1 + 16] = a0
				a0 = ccc
				a0 += CCC_CUR
				a1 = 5
				a2 = 0
				invoke cstate_define
				r0 = CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, d_xm_rdtscp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= 7
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				mem64[t1 + 8] = a0
				mem64[t1 + 16] = a0
				a0 = ccc
				a0 += CCC_CUR
				a1 = 7
				a2 = 0
				invoke cstate_define
				r0 = CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, d_xm_cmpxchg
			invoke sys.streq
			if r0 ~= 0 then
				op1 = 1
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1] = a0
				t0 = mem64[ccc + CCC_NOPS]
				if t0 >=s 1 then
					t0:32 = mem8[ops + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						a0 = smem8[ops + x86_enc.XO_RCLS]
						a1:32 = mem8[ops + x86_enc.XO_RNUM]
						invoke advise.x86_reg_bit
						op1 |= r0
						t0:32 = mem8[ops + x86_enc.XO_RNUM]
						t1 = smem8[ops + x86_enc.XO_RCLS]
						if t1 == x86_enc.XR_GP8H then
							t0 -= 4
						end
						if t0 <u 16 then
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							a0 = 0
							mem64[t1 + t0 * 8] = a0
						end
					elseif t0 == x86_enc.XOP_MEM then
						t0 = mem64[ops + x86_enc.XO_BASE_CLS]
						gp = mem64[ccc + CCC_X86_GP]
						if t0 == gp then
							t0 = mem64[ops + x86_enc.XO_BASE_NUM]
							if t0 == 4 then
								t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
								if t0 == 0 then
									a1 = mem64[ops + x86_enc.XO_DISP]
									r0 = 0
									if a1 ~= 0 then
										a0 = st
										invoke advise.eval_pure_i64
										if r1 == 0 then
											goto .cxm_cxc_fin
										end
									end
									a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
									a1 -= r0
									a2:32 = mem8[ops + x86_enc.XO_SZHINT]
									if a2 == 0 then
										a2 = 8
									end
									a0 = ccc
									a0 += CCC_CUR
									invoke cstate_invalidate_range
								end
							end
						end
					end
				end
				.cxm_cxc_fin:
				t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t0 |= op1
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
				t0 = 1
				mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
				a0 = ccc
				a0 += CCC_CUR
				a1 = op1
				a2 = 0
				invoke cstate_define
				r0 = CC_ACT_PROP
				goto .cxm_done
			end
			a0 = mnem
			addr.near @a1, d_xm_cmpxchg8b
			invoke sys.streq
			if r0 ~= 0 then
				a2 = 8
				goto .cxm_cxb_mem
			end
			a0 = mnem
			addr.near @a1, d_xm_cmpxchg16b
			invoke sys.streq
			if r0 ~= 0 then
				a2 = 16
				.cxm_cxb_mem:
				mem64[stack + frame.tmp] = a2
				t0 = mem64[ccc + CCC_NOPS]
				if t0 >=s 1 then
					t0:32 = mem8[ops + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_MEM then
						t0 = mem64[ops + x86_enc.XO_BASE_CLS]
						gp = mem64[ccc + CCC_X86_GP]
						if t0 == gp then
							t0 = mem64[ops + x86_enc.XO_BASE_NUM]
							if t0 == 4 then
								t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
								if t0 == 0 then
									a1 = mem64[ops + x86_enc.XO_DISP]
									r0 = 0
									if a1 ~= 0 then
										a0 = st
										invoke advise.eval_pure_i64
										if r1 == 0 then
											goto .cxm_is_div
										end
									end
									a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
									a1 -= r0
									a2 = mem64[stack + frame.tmp]
									a0 = ccc
									a0 += CCC_CUR
									invoke cstate_invalidate_range
								end
							end
						end
					end
				end
				goto .cxm_is_div
			end
			a0 = mnem
			addr.near @a1, d_xm_div
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_is_div
			end
			a0 = mnem
			addr.near @a1, d_xm_idiv
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_is_div
			end
			a0 = mnem
			addr.near @a1, advise.m_mul
			invoke sys.streq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, d_xm_imul
				invoke sys.streq
			end
			if r0 ~= 0 then
				t0 = mem64[ccc + CCC_NOPS]
				if t0 == 1 then
					.cxm_is_div:
					t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
					t0 |= 1
					t0 |= 4
					mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
					t0 = 1
					mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
					t1 = ccc
					t1 += CCC_CUR + advise.CS_REG_SYM
					a0 = 0
					mem64[t1] = a0
					mem64[t1 + 16] = a0
					a0 = ccc
					a0 += CCC_CUR
					a1 = 5
					a2 = 0
					invoke cstate_define
					r0 = CC_ACT_PROP
					goto .cxm_done
				end
			end
			t0 = 0
			mem64[stack + frame.tmp] = t0
			t0 = mem64[ccc + CCC_NOPS]
			if t0 == 3 then
				a0 = mnem
				addr.near @a1, d_xm_mulx
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxm_two_writes
				end
			end
			a0 = mnem
			addr.near @a1, d_xm_xchg
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_xchg_xadd
			end
			t0 = 1
			mem64[stack + frame.tmp] = t0
			a0 = mnem
			addr.near @a1, d_xm_xadd
			invoke sys.streq
			if r0 ~= 0 then
				.cxm_xchg_xadd:
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 2 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				.cxm_two_writes:
				op1 = 0
				t0:32 = mem8[ops + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					a0 = smem8[ops + x86_enc.XO_RCLS]
					a1:32 = mem8[ops + x86_enc.XO_RNUM]
					invoke advise.x86_reg_bit
					op1 |= r0
					t0:32 = mem8[ops + x86_enc.XO_RNUM]
					t1 = smem8[ops + x86_enc.XO_RCLS]
					if t1 == x86_enc.XR_GP8H then
						t0 -= 4
					end
					if t0 <u 16 then
						t1 = ccc
						t1 += CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + t0 * 8] = a0
					end
				elseif t0 == x86_enc.XOP_MEM then
					t0 = mem64[ops + x86_enc.XO_BASE_CLS]
					gp = mem64[ccc + CCC_X86_GP]
					if t0 == gp then
						t0 = mem64[ops + x86_enc.XO_BASE_NUM]
						if t0 == 4 then
							t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
							if t0 == 0 then
								a1 = mem64[ops + x86_enc.XO_DISP]
								r0 = 0
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 == 0 then
										goto .cxm_xa_op1
									end
								end
								a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
								a1 -= r0
								a2:32 = mem8[ops + x86_enc.XO_SZHINT]
								if a2 == 0 then
									a2 = 8
								end
								a0 = ccc
								a0 += CCC_CUR
								invoke cstate_invalidate_range
							end
						end
					end
				end
				.cxm_xa_op1:
				a2 = ops
				a2 += x86_enc.XO_SIZE
				t0:32 = mem8[a2 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					a0 = smem8[a2 + x86_enc.XO_RCLS]
					a1:32 = mem8[a2 + x86_enc.XO_RNUM]
					invoke advise.x86_reg_bit
					op1 |= r0
					a2 = ops
					a2 += x86_enc.XO_SIZE
					t0:32 = mem8[a2 + x86_enc.XO_RNUM]
					t1 = smem8[a2 + x86_enc.XO_RCLS]
					if t1 == x86_enc.XR_GP8H then
						t0 -= 4
					end
					if t0 <u 16 then
						t1 = ccc
						t1 += CCC_CUR + advise.CS_REG_SYM
						a0 = 0
						mem64[t1 + t0 * 8] = a0
					end
				elseif t0 == x86_enc.XOP_MEM then
					t0 = mem64[a2 + x86_enc.XO_BASE_CLS]
					gp = mem64[ccc + CCC_X86_GP]
					if t0 == gp then
						t0 = mem64[a2 + x86_enc.XO_BASE_NUM]
						if t0 == 4 then
							t0:32 = mem8[a2 + x86_enc.XO_IDX_CLS]
							if t0 == 0 then
								mem64[stack + frame.is_xmm] = a2
								a1 = mem64[a2 + x86_enc.XO_DISP]
								r0 = 0
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 == 0 then
										goto .cxm_xa_fin
									end
								end
								a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
								a1 -= r0
								t0 = mem64[stack + frame.is_xmm]
								a2:32 = mem8[t0 + x86_enc.XO_SZHINT]
								if a2 == 0 then
									a2 = 8
								end
								a0 = ccc
								a0 += CCC_CUR
								invoke cstate_invalidate_range
							end
						end
					end
				end
				.cxm_xa_fin:
				if op1 ~= 0 then
					t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
					t0 |= op1
					mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
					a0 = ccc
					a0 += CCC_CUR
					a1 = op1
					a2 = 0
					invoke cstate_define
				end
				t0 = mem64[stack + frame.tmp]
				if t0 ~= 0 then
					t0 = 1
					mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
				end
				r0 = CC_ACT_PROP
				goto .cxm_done
			end

			// 5. mov / [v]movdqu / [v]movdqa / [v]movups / [v]movaps (callback store check + rsp spill/restore)
			t0 = 0
			mem64[stack + frame.is_xmm] = t0
			a0 = mnem
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			t0 = 1
			mem64[stack + frame.is_xmm] = t0
			t1 = mnem
			t0 = mem8[t1]
			if t0 == 'v' then
				t1 += 1
			end
			mem64[stack + frame.tmp] = t1
			a0 = t1
			addr.near @a1, d_xm_movdqu
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			a0 = mem64[stack + frame.tmp]
			addr.near @a1, d_xm_movdqa
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			a0 = mem64[stack + frame.tmp]
			addr.near @a1, d_xm_movups
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxm_mr_go
			end
			a0 = mem64[stack + frame.tmp]
			addr.near @a1, d_xm_movaps
			invoke sys.streq
			if r0 == 0 then
				r0 = CC_ACT_NEXT
				goto .cxm_done
			end
			.cxm_mr_go:
			t0 = mem64[ccc + CCC_NOPS]
			if t0 ~= 2 then
				r0 = CC_ACT_NEXT
				goto .cxm_done
			end
			op1 = ops
			op1 += x86_enc.XO_SIZE
			t0:32 = mem8[ops + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_MEM then
				// Store to memory: check callback-typed struct field if GP mov
				t1 = mem64[stack + frame.is_xmm]
				if t1 == 0 then
					a1 = mem64[ops + x86_enc.XO_DISP]
					if a1 ~= 0 then
						a0 = st
						invoke find_cb_field_for_expr
						if r0 ~= 0 then
							mem64[stack + frame.tmp] = r0       // cbf
							a1 = 0                              // default unknown
							t0:32 = mem8[op1 + x86_enc.XO_KIND]
							if t0 == x86_enc.XOP_REG then
								t0 = smem8[op1 + x86_enc.XO_RCLS]
								gp = mem64[ccc + CCC_X86_GP]
								if t0 == gp then
									t1:32 = mem8[op1 + x86_enc.XO_RNUM]
									t0 = ccc
									t0 += CCC_CUR + advise.CS_REG_SYM
									a1 = mem64[t0 + t1 * 8]
								end
							elseif t0 == x86_enc.XOP_IMM then
								a0 = st
								a1 = mem64[op1 + x86_enc.XO_BASE_CLS]
								invoke advise.resolve_expr_to_label_sym
								if r0 >=s 0 then
									a1 = r0
									a1 += 2
								else
									a0 = st
									a1 = mem64[op1 + x86_enc.XO_BASE_CLS]
									invoke advise.eval_pure_i64
									if r1 ~= 0 then
										if r0 == 0 then
											a1 = 1
										else
											a1 = 0
										end
									else
										a1 = 0
									end
								end
							end
							a0 = mem64[stack + frame.tmp]
							invoke verify_cb_store
							if r0 == 1 then
								t0 = 4
								mem64[ccc + CCC_VAL_ERR] = t0
							elseif r0 ~= 0 then
								t0 = mem64[ccc + CCC_ANY_UNPROV]
								if t0 == 0 then
									t0 = 1
									mem64[ccc + CCC_ANY_UNPROV] = t0
									t0 = mem64[ccc + CCC_CUR_IDX]
									mem64[ccc + CCC_UNPROV_STMT] = t0
									addr.near @t0, d_s_ct_cb_unp
									mem64[ccc + CCC_UNPROV_RSN] = t0
								end
							end
						end
					end
				end
				// Check a full-width stack spill.
				t0 = mem64[ops + x86_enc.XO_BASE_CLS]
				gp = mem64[ccc + CCC_X86_GP]
				if t0 ~= gp then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				t0 = mem64[ops + x86_enc.XO_BASE_NUM]
				if t0 ~= 4 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
				if t0 ~= 0 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
				a1 = mem64[ops + x86_enc.XO_DISP]
				r0 = 0
				if a1 ~= 0 then
					a0 = st
					invoke advise.eval_pure_i64
					if r1 == 0 then
						r0 = CC_ACT_PROP
						goto .cxm_done
					end
				end
				a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				a1 -= r0
				t0:32 = mem8[op1 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = mem64[stack + frame.is_xmm]
					t1 = smem8[op1 + x86_enc.XO_RCLS]
					if t0 == 0 then
						gp = mem64[ccc + CCC_X86_GP]
						if t1 == gp then
							a2:32 = mem8[op1 + x86_enc.XO_RNUM]
							if gp == x86_enc.XR_GP32 then
								a2 += 32
							end
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_save_slot
							r0 = CC_ACT_PROP
							goto .cxm_done
						end
					else
						if t1 == x86_enc.XR_XMM then
							a2:32 = mem8[op1 + x86_enc.XO_RNUM]
							a2 += 200
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_save_slot
							r0 = CC_ACT_PROP
							goto .cxm_done
						end
					end
				end
				// Non-save write to [rsp + disp]: invalidate overlapping saved slots by exact write width
				t0 = mem64[stack + frame.is_xmm]
				if t0 ~= 0 then
					a2 = 16
					t0:32 = mem8[op1 + x86_enc.XO_KIND]
					if t0 == x86_enc.XOP_REG then
						t0 = smem8[op1 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_YMM then
							a2 = 32
						elseif t0 == x86_enc.XR_ZMM then
							a2 = 64
						end
					end
				else
					a2:32 = mem8[ops + x86_enc.XO_SZHINT]
					if a2 == 0 then
						a2 = 8
						t0:32 = mem8[op1 + x86_enc.XO_KIND]
						if t0 == x86_enc.XOP_REG then
							t0 = smem8[op1 + x86_enc.XO_RCLS]
							match t0
								when x86_enc.XR_GP8, x86_enc.XR_GP8H then
									a2 = 1
								when x86_enc.XR_GP16 then
									a2 = 2
								when x86_enc.XR_GP32 then
									a2 = 4
							end
						end
					end
				end
				a0 = ccc
				a0 += CCC_CUR
				invoke cstate_invalidate_range
				r0 = CC_ACT_PROP
				goto .cxm_done
			end
			// Load from [rsp + disp]
			if t0 ~= x86_enc.XOP_REG then
				r0 = CC_ACT_NEXT
				goto .cxm_done
			end
			t0 = mem64[stack + frame.is_xmm]
			t1 = smem8[ops + x86_enc.XO_RCLS]
			if t0 == 0 then
				gp = mem64[ccc + CCC_X86_GP]
				if t1 ~= gp then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
			else
				if t1 ~= x86_enc.XR_XMM then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
			end
			t0:32 = mem8[op1 + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_MEM then
				r0 = CC_ACT_NEXT
				goto .cxm_done
			end
			t0 = mem64[op1 + x86_enc.XO_BASE_CLS]
			gp = mem64[ccc + CCC_X86_GP]
			if t0 ~= gp then
				r0 = CC_ACT_NEXT
				goto .cxm_done
			end
			t0 = mem64[op1 + x86_enc.XO_BASE_NUM]
			if t0 ~= 4 then
				r0 = CC_ACT_NEXT
				goto .cxm_done
			end
			t0:32 = mem8[op1 + x86_enc.XO_IDX_CLS]
			if t0 ~= 0 then
				r0 = CC_ACT_NEXT
				goto .cxm_done
			end
			t0:32 = mem8[ops + x86_enc.XO_RNUM]
			// Never treat `mov rsp, [rsp + disp]` as a saved-register restore; let cc_step_x86_gen handle rsp
			t1 = mem64[stack + frame.is_xmm]
			if t1 == 0 then
				if t0 == 4 then
					r0 = CC_ACT_NEXT
					goto .cxm_done
				end
			end
			mem64[stack + frame.tmp] = t0
			a1 = mem64[op1 + x86_enc.XO_DISP]
			r0 = 0
			if a1 ~= 0 then
				a0 = st
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .cxm_mrl_fail
				end
			end
			a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
			a1 -= r0
			a2 = mem64[stack + frame.tmp]
			t0 = mem64[stack + frame.is_xmm]
			if t0 ~= 0 then
				a2 += 200
			else
				gp = mem64[ccc + CCC_X86_GP]
				if gp == x86_enc.XR_GP32 then
					a2 += 32
				end
			end
			a0 = ccc
			a0 += CCC_CUR
			invoke cstate_try_restore
			if r0 ~= 0 then
				r0 = CC_ACT_PROP
				goto .cxm_done
			end
			.cxm_mrl_fail:
			cnt = mem64[stack + frame.tmp]
			t0 = 1
			if_arch aarch64
				lsl @t0, @t0, @cnt
			elseif_arch x86
				shl @t0, cl
			end
			t1 = mem64[stack + frame.is_xmm]
			if t1 == 0 then
				t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
				t1 |= t0
				mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				a0 = 0
				mem64[t1 + cnt * 8] = a0
				a0 = ccc
				a0 += CCC_CUR
				a1 = t0
				a2 = 0
				invoke cstate_define
			else
				t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
				t1 |= t0
				mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
				a0 = ccc
				a0 += CCC_CUR
				a1 = 0
				a2 = t0
				invoke cstate_define
			end
			r0 = CC_ACT_PROP
			goto .cxm_done

			.cxm_dynsp:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_dynsp
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			r0 = CC_ACT_PROP
			.cxm_done:
		end
		ret
	end

align 4
// cc_step_x86_gen(arg0=ContractCheckCtx*)
// Handles general x86 SIMD and GP flags/dst/reg_sym effects.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_step_x86_gen:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3, gp @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, ptr @ abi.s4
		assert_distinct cnt, t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_sym: u64, valid_gp: u64), align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			mnem = mem64[ccc + CCC_MNEM]
			ops = mem64[ccc + CCC_OPS]

			// Detect SIMD (mnem[0] == 'v' or any op is XMM/YMM/ZMM)
			t0 = mem8[mnem]
			if t0 == 'v' then
				goto .cxg_simd
			end
			a0 = mem64[ccc + CCC_NOPS]
			a1 = 0
			while a1 <s a0 do
				t0 = x86_enc.XO_SIZE
				t1 = a1
				t1 *= t0
				t1 += ops
				t0:32 = mem8[t1 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[t1 + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_XMM then
						goto .cxg_simd
					end
					if t0 == x86_enc.XR_YMM then
						goto .cxg_simd
					end
					if t0 == x86_enc.XR_ZMM then
						goto .cxg_simd
					end
				end
				a1 += 1
			end
			goto .cxg_gp

			.cxg_simd:
			ptr = mnem
			t0 = mem8[mnem]
			if t0 == 'v' then
				ptr += 1
			end
			// Check simd_flags: ucomiss, ucomisd, comiss, comisd, ptest
			a0 = ptr
			addr.near @a1, d_xm_ucomiss
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, d_xm_ucomisd
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, d_xm_comiss
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, d_xm_comisd
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_sflg
			end
			a0 = ptr
			addr.near @a1, xm_ptest
			invoke sys.streq
			if r0 ~= 0 then
				.cxg_sflg:
				t0 = 1
				mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
				goto .cxg_done
			end
			a0 = mnem
			addr.near @a1, d_xm_vzeroall
			invoke sys.streq
			if r0 ~= 0 then
				movi @t0, 0xFFFF
				t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
				t1 |= t0
				mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
				goto .cxg_done
			end
			a0 = mnem
			addr.near @a1, d_xm_vzeroupper
			invoke sys.streq
			if r0 ~= 0 then
				goto .cxg_done
			end
			t0 = mem64[ccc + CCC_NOPS]
			if t0 == 0 then
				goto .cxg_done
			end
			t0:32 = mem8[ops + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_MEM then
				// SIMD store to [sp + disp]: invalidate overlapping saved stack slots
				t0 = mem64[ops + x86_enc.XO_BASE_CLS]
				gp = mem64[ccc + CCC_X86_GP]
				if t0 == gp then
					t0 = mem64[ops + x86_enc.XO_BASE_NUM]
					if t0 == 4 then
						t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
						if t0 == 0 then
							a1 = mem64[ops + x86_enc.XO_DISP]
							r0 = 0
							if a1 ~= 0 then
								a0 = st
								invoke advise.eval_pure_i64
								if r1 == 0 then
									goto .cxg_done
								end
							end
							a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
							a1 -= r0
							a2:32 = mem8[ops + x86_enc.XO_SZHINT]
							if a2 == 0 then
								a2 = 16
								t0 = mem64[ccc + CCC_NOPS]
								if t0 >=s 2 then
									ptr = ops
									ptr += x86_enc.XO_SIZE
									t0:32 = mem8[ptr + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_REG then
										t0 = smem8[ptr + x86_enc.XO_RCLS]
										match t0
											when x86_enc.XR_ZMM then
												a2 = 64
											when x86_enc.XR_YMM then
												a2 = 32
											when x86_enc.XR_XMM then
												a2 = 16
												// Scalar / 64-bit SSE/AVX stores: movsd/movq/movlps/movhps/movlpd/movhpd (8B), movss/movd (4B)
												ptr = mnem
												t0:32 = mem8[ptr]
												if t0:32 == 'v' then
													ptr += 1
												end
												t0:32 = mem8[ptr]
												if t0:32 == 'm' then
													t0:32 = mem8[ptr + 1]
													if t0:32 == 'o' then
														t0:32 = mem8[ptr + 2]
														if t0:32 == 'v' then
															t0:32 = mem8[ptr + 3]
															t1:32 = mem8[ptr + 4]
															if t0:32 == 'q' then
																if t1:32 == 0 then
																	a2 = 8
																end
															elseif t0:32 == 'd' then
																if t1:32 == 0 then
																	a2 = 4
																end
															elseif t0:32 == 's' then
																a0:32 = mem8[ptr + 5]
																if a0:32 == 0 then
																	if t1:32 == 'd' then
																		a2 = 8
																	elseif t1:32 == 's' then
																		a2 = 4
																	end
																end
															elseif t0:32 == 'l' then
																if t1:32 == 'p' then
																	a0:32 = mem8[ptr + 6]
																	if a0:32 == 0 then
																		a2 = 8
																	end
																end
															elseif t0:32 == 'h' then
																if t1:32 == 'p' then
																	a0:32 = mem8[ptr + 6]
																	if a0:32 == 0 then
																		a2 = 8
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
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_invalidate_range
						end
					end
				end
				goto .cxg_done
			end
			if t0 ~= x86_enc.XOP_REG then
				goto .cxg_done
			end
			a0 = smem8[ops + x86_enc.XO_RCLS]
			a1:32 = mem8[ops + x86_enc.XO_RNUM]
			if a0 == x86_enc.XR_XMM then
				goto .cxg_s_mv
			end
			if a0 == x86_enc.XR_YMM then
				goto .cxg_s_mv
			end
			if a0 == x86_enc.XR_ZMM then
				.cxg_s_mv:
				if a1 <u 32 then
					cnt = a1
					t0 = 1
					if_arch aarch64
						lsl @t0, @t0, @cnt
					elseif_arch x86
						shl @t0, cl
					end
					t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
					t1 |= t0
					mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1
					a0 = ccc
					a0 += CCC_CUR
					a1 = 0
					a2 = t0
					invoke cstate_define
				end
				goto .cxg_done
			end
			invoke advise.x86_reg_bit
			t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
			t0 |= r0
			mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
			ptr = r0
			a1 = ptr
			a2 = 0
			a0 = ccc
			a0 += CCC_CUR
			invoke cstate_define
			a0 = ccc
			a0 += CCC_CUR
			a1 = ptr
			invoke cstate_clear_reg_sym
			goto .cxg_done

			.cxg_gp:
			// Ultra-hot inline fast-path for ~90% of x86 GP ops (mov/lea/add/sub/cmp/test/xor/and/or/shl/shr)
			t0:32 = mem8[mnem]
			if t0:32 == 'm' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'v' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'a' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'd' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'd' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				elseif t1:32 == 'n' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'd' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'c' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'm' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'p' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_done
						end
					end
				end
			elseif t0:32 == 't' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'e' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 's' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 't' then
							t1:32 = mem8[mnem + 4]
							if t1:32 == 0 then
								t0 = 1
								mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
								goto .cxg_done
							end
						end
					end
				end
			elseif t0:32 == 's' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'u' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'b' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				elseif t1:32 == 'h' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'l' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					elseif t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'x' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'o' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'r' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							t0 = 1
							mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'l' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'e' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 'a' then
						t1:32 = mem8[mnem + 3]
						if t1:32 == 0 then
							goto .cxg_do_dst
						end
					end
				end
			elseif t0:32 == 'o' then
				t1:32 = mem8[mnem + 1]
				if t1:32 == 'r' then
					t1:32 = mem8[mnem + 2]
					if t1:32 == 0 then
						t0 = 1
						mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
						goto .cxg_do_dst
					end
				end
			end
			// writes_flags unless mov/movzx/movsx/movsxd/lea/nop/bswap/cmov*/set*
			if t0:32 == 'c' then
				a0 = mnem
				addr.near @a1, advise.xm_cmov
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					goto .cxg_gp_dst
				end
			elseif t0:32 == 's' then
				a0 = mnem
				addr.near @a1, advise.xm_set
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					goto .cxg_gp_dst
				end
			end
			addr.near @ptr, d_cx_noflg_tbl
			.wlp_11:
			a1 = mem64[ptr]
			if a1 == 0 then
				t0 = 1
				mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
				goto .cxg_gp_dst
			end
			addr.near @t0, d_cx_noflg_tbl
			a1 += t0
			ptr += 8
			t0:32 = mem8[mnem]
			t1:32 = mem8[a1]
			if t0:32 == t1:32 then
				a0 = mnem
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxg_gp_dst
				end
			end
			goto .wlp_11

			.cxg_gp_dst:
			addr.near @ptr, d_cx_nodst_tbl
			.wlp_12:
			a1 = mem64[ptr]
			if a1 == 0 then
				goto .cxg_do_dst
			end
			addr.near @t0, d_cx_nodst_tbl
			a1 += t0
			ptr += 8
			t0:32 = mem8[mnem]
			t1:32 = mem8[a1]
			if t0:32 == t1:32 then
				a0 = mnem
				invoke sys.streq
				if r0 ~= 0 then
					goto .cxg_done
				end
			end
			goto .wlp_12

			.cxg_do_dst:
			t0 = mem64[ccc + CCC_NOPS]
			if t0 == 0 then
				goto .cxg_done
			end
			t0:32 = mem8[ops + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_MEM then
				// RMW / store to [rsp + disp]: invalidate overlapping saved stack slots
				t0 = mem64[ops + x86_enc.XO_BASE_CLS]
				gp = mem64[ccc + CCC_X86_GP]
				if t0 == gp then
					t0 = mem64[ops + x86_enc.XO_BASE_NUM]
					if t0 == 4 then
						t0:32 = mem8[ops + x86_enc.XO_IDX_CLS]
						if t0 == 0 then
							a1 = mem64[ops + x86_enc.XO_DISP]
							r0 = 0
							if a1 ~= 0 then
								a0 = st
								invoke advise.eval_pure_i64
								if r1 == 0 then
									goto .cxg_done
								end
							end
							a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
							a1 -= r0
							a2:32 = mem8[ops + x86_enc.XO_SZHINT]
							if a2 == 0 then
								a2 = 8
								t0 = mem64[ccc + CCC_NOPS]
								if t0 >=s 2 then
									ptr = ops
									ptr += x86_enc.XO_SIZE
									t0:32 = mem8[ptr + x86_enc.XO_KIND]
									if t0 == x86_enc.XOP_REG then
										t0 = smem8[ptr + x86_enc.XO_RCLS]
										match t0
											when x86_enc.XR_GP8, x86_enc.XR_GP8H then
												a2 = 1
											when x86_enc.XR_GP16 then
												a2 = 2
											when x86_enc.XR_GP32 then
												a2 = 4
										end
									end
								end
							end
							a0 = ccc
							a0 += CCC_CUR
							invoke cstate_invalidate_range
						end
					end
				end
				goto .cxg_done
			end
			if t0 ~= x86_enc.XOP_REG then
				goto .cxg_done
			end
			a0 = smem8[ops + x86_enc.XO_RCLS]
			a1:32 = mem8[ops + x86_enc.XO_RNUM]
			invoke advise.x86_reg_bit
			if r0 == 1 << 4 then
				// A normal x64 call enters with rsp == 8 (mod 16).
				t0 = mem64[ccc + CCC_NOPS]
				if t0 ~= 2 then
					goto .cxg_dynamic
				end
				t0 = smem8[ops + x86_enc.XO_RCLS]
				if t0 ~= x86_enc.XR_GP64 then
					goto .cxg_dynamic
				end
				t0:32 = mem8[ops + x86_enc.XO_SIZE + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_IMM then
					goto .cxg_dynamic
				end
				a0 = mnem
				addr.near @a1, advise.m_and
				invoke sys.streq
				if r0 == 0 then
					goto .cxg_dynamic
				end
				t0 = mem64[ccc + CCC_CD]
				t0 = mem64[t0 + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_RAW_ENTRY
				if t0 ~= 0 then
					goto .cxg_dynamic
				end
				a0 = st
				a1 = mem64[ops + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
				invoke advise.eval_pure_i64
				if r1 == 0 then
					goto .cxg_dynamic
				end
				t0 = -16
				if r0 ~= t0 then
					goto .cxg_dynamic
				end
				t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
				t1 = 8
				t1 -= t0
				t1 &= 15
				t0 += t1
				mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
				goto .cxg_done
				.cxg_dynamic:
				// Allow `mov rsp, r64(!=rsp)/m64` and `lea rsp, [non-rsp]` with `// advise:stack-reset [N]`
				t0 = mem64[ccc + CCC_NOPS]
				if t0 == 2 then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					gp = mem64[ccc + CCC_X86_GP]
					if t0 == gp then
						ptr = ops
						ptr += x86_enc.XO_SIZE
						a0 = mnem
						addr.near @a1, advise.m_mov
						invoke sys.streq
						if r0 ~= 0 then
							t0:32 = mem8[ptr + x86_enc.XO_KIND]
							t1 = 0
							if t0 == x86_enc.XOP_MEM then
								t1 = 1
							elseif t0 == x86_enc.XOP_REG then
								t0 = smem8[ptr + x86_enc.XO_RCLS]
								gp = mem64[ccc + CCC_X86_GP]
								if t0 == gp then
									t0:32 = mem8[ptr + x86_enc.XO_RNUM]
									if t0 ~= 4 then
										t1 = 1
									end
								end
							end
							if t1 ~= 0 then
								a0 = ccc
								invoke try_apply_stack_reset
								if r0 ~= 0 then
									goto .cxg_done
								end
							end
						else
							a0 = mnem
							addr.near @a1, advise.xm_lea
							invoke sys.streq
							if r0 ~= 0 then
								t0:32 = mem8[ptr + x86_enc.XO_KIND]
								if t0 == x86_enc.XOP_MEM then
									t1 = 1
									t0 = mem64[ptr + x86_enc.XO_BASE_CLS]
									if t0 == x86_enc.XR_GP64 then
										t0 = mem64[ptr + x86_enc.XO_BASE_NUM]
										if t0 == 4 then
											t1 = 0
										end
									end
									t0:32 = mem8[ptr + x86_enc.XO_IDX_CLS]
									if t0 == x86_enc.XR_GP64 then
										t0:32 = mem8[ptr + x86_enc.XO_IDX_NUM]
										if t0 == 4 then
											t1 = 0
										end
									end
									if t1 ~= 0 then
										a0 = ccc
										invoke try_apply_stack_reset
										if r0 ~= 0 then
											goto .cxg_done
										end
									end
								end
							end
						end
					end
				end
				t0 = mem64[ccc + CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + CCC_ANY_UNPROV] = t0
					t0 = mem64[ccc + CCC_CUR_IDX]
					mem64[ccc + CCC_UNPROV_STMT] = t0
					addr.near @t0, d_s_ct_dynsp
					mem64[ccc + CCC_UNPROV_RSN] = t0
				end
				goto .cxg_done
			end
			t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
			t0 |= r0
			mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
			a1 = r0
			a2 = 0
			a0 = ccc
			a0 += CCC_CUR
			t0 = mem64[ccc + CCC_CUR + advise.CS_VAL_GP]
			mem64[stack + frame.valid_gp] = t0
			invoke cstate_define

			// Save the old value for mov r64,r64 before clearing the destination.
			// Other writes invalidate the register, including partial-width writes.
			t0:32 = mem8[ops + x86_enc.XO_RNUM]
			t1 = smem8[ops + x86_enc.XO_RCLS]
			if t1 == x86_enc.XR_GP8H then
				t0 -= 4
			end
			a0 = 0
			mem64[stack + frame.old_sym] = a0
			if t0 <u 16 then
				t1 = ccc
				t1 += CCC_CUR + advise.CS_REG_SYM
				a0 = mem64[t1 + t0 * 8]
				mem64[stack + frame.old_sym] = a0
				a0 = 0
				mem64[t1 + t0 * 8] = a0
			end
			t0 = mem64[ccc + CCC_NOPS]
			if t0 ~= 2 then
				goto .cxg_done
			end
			ptr = ops
			ptr += x86_enc.XO_SIZE

			a0 = mnem
			addr.near @a1, advise.xm_lea
			invoke sys.streq
			if r0 ~= 0 then
				t0 = smem8[ops + x86_enc.XO_RCLS]
				if t0 ~= x86_enc.XR_GP64 then
					if t0 ~= x86_enc.XR_GP32 then
						goto .cxg_done
					end
					t0 = mem64[ccc + CCC_X86_GP]
					if t0 ~= x86_enc.XR_GP32 then
						goto .cxg_done
					end
				end
				t0:32 = mem8[ptr + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_MEM then
					t0 = mem64[ptr + x86_enc.XO_BASE_CLS]
					if t0 == 0 then
						t0:32 = mem8[ptr + x86_enc.XO_IDX_CLS]
						if t0 == 0 then
							a0 = st
							a1 = mem64[ptr + x86_enc.XO_DISP]
							invoke advise.resolve_expr_to_label_sym
							if r0 >=s 0 then
								r0 += 2
								t0:32 = mem8[ops + x86_enc.XO_RNUM]
								t1 = ccc
								t1 += CCC_CUR + advise.CS_REG_SYM
								mem64[t1 + t0 * 8] = r0
							end
						end
					end
				end
				goto .cxg_done
			end

			a0 = mnem
			addr.near @a1, advise.m_mov
			invoke sys.streq
			if r0 ~= 0 then
				t0:32 = mem8[ptr + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ptr + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP32 then
						goto .cxg_copy_gp
					end
					if t0 == x86_enc.XR_GP64 then
						.cxg_copy_gp:
						// A copy cannot manufacture a missing call argument.
						t0:32 = mem8[ptr + x86_enc.XO_RNUM]
						addr.near @a0, advise.d_bit32_tbl
						t0:32 = mem32[a0 + t0 * 4]
						t1 = mem64[stack + frame.valid_gp]
						t1 |= 1 << 4
						t0 &= t1
						if t0 == 0 then
							t0:32 = mem8[ops + x86_enc.XO_RNUM]
							t0:32 = mem32[a0 + t0 * 4]
							// Exclude this write from propagation's implicit definitions.
							t1 = mem64[ccc + CCC_PRIOR_MREGS]
							t1 |= t0
							mem64[ccc + CCC_PRIOR_MREGS] = t1
							t0 = ~t0
							t1 = mem64[ccc + CCC_CUR + advise.CS_VAL_GP]
							t1 &= t0
							mem64[ccc + CCC_CUR + advise.CS_VAL_GP] = t1
						end
						t0 = smem8[ops + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP64 then
							t0:32 = mem8[ptr + x86_enc.XO_RNUM]
							t1:32 = mem8[ops + x86_enc.XO_RNUM]
							if t0 == t1 then
								a0 = mem64[stack + frame.old_sym]
							else
								a0 = ccc
								a0 += CCC_CUR + advise.CS_REG_SYM
								a0 = mem64[a0 + t0 * 8]
							end
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							t0:32 = mem8[ops + x86_enc.XO_RNUM]
							mem64[t1 + t0 * 8] = a0
						end
					end
				elseif t0 == x86_enc.XOP_IMM then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP64 then
						goto .cxg_mov_i
					end
					if t0 == x86_enc.XR_GP32 then
						.cxg_mov_i:
						a0 = st
						a1 = mem64[ptr + x86_enc.XO_BASE_CLS]
						invoke advise.resolve_expr_to_label_sym
						if r0 >=s 0 then
							t0 = smem8[ops + x86_enc.XO_RCLS]
							if t0 == x86_enc.XR_GP64 then
								goto .cxg_mov_sym
							end
							t0 = mem64[ccc + CCC_X86_GP]
							if t0 == x86_enc.XR_GP32 then
								.cxg_mov_sym:
								r0 += 2
								t0:32 = mem8[ops + x86_enc.XO_RNUM]
								t1 = ccc
								t1 += CCC_CUR + advise.CS_REG_SYM
								mem64[t1 + t0 * 8] = r0
							end
						else
							a0 = st
							a1 = mem64[ptr + x86_enc.XO_BASE_CLS]
							invoke advise.eval_pure_i64
							if r1 ~= 0 then
								if r0 == 0 then
									t0:32 = mem8[ops + x86_enc.XO_RNUM]
									t1 = ccc
									t1 += CCC_CUR + advise.CS_REG_SYM
									a0 = 1
									mem64[t1 + t0 * 8] = a0
								end
							end
						end
					end
				end
				goto .cxg_done
			end

			a0 = mnem
			addr.near @a1, advise.d_xm_xor
			invoke sys.streq
			if r0 ~= 0 then
				t0:32 = mem8[ptr + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0 = smem8[ops + x86_enc.XO_RCLS]
					if t0 == x86_enc.XR_GP64 then
						goto .cxg_xor_z
					end
					if t0 == x86_enc.XR_GP32 then
						.cxg_xor_z:
						t0:32 = mem8[ops + x86_enc.XO_RNUM]
						t1:32 = mem8[ptr + x86_enc.XO_RNUM]
						if t0 == t1 then
							t1 = ccc
							t1 += CCC_CUR + advise.CS_REG_SYM
							a0 = 1
							mem64[t1 + t0 * 8] = a0
						end
					end
				end
			end
			.cxg_done:
		end
		ret
	end

align 4
// cc_try_jumptable(arg0=ContractCheckCtx*)
// Handles indirect jump-table annotation (`// advise:jumptable [mod.]tbl`).
// Deferred contract in src/ (calls uncontracted advise.resolve_expr_to_label_sym).
cc_try_jumptable:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, cur_si @ abi.s2, items @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf1: u8[128], buf2: u8[128], tbl_si: u64, entry_reg: u64, tbl_reg: u64, total: u64, dst: u64, icnt: u64, regp: u64, expr_p: u64), align 16
			ccc = a0
			st = mem64[ccc + CCC_ST]
			t0 = 0
			mem64[ccc + CCC_FALLS_THRU] = t0
			a0 = mem64[st + sapphire.SN_FILE]
			a1 = mem64[st + sapphire.SN_LINE]
			addr.near @a2, d_s_adv_jt_kw
			a3 = 16
			invoke find_adv_annot_at
			if r0 == 0 then
				// No jumptable annotation -> indirect control transfer unproven
				t0 = mem64[ccc + CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + CCC_ANY_UNPROV] = t0
					t0 = mem64[ccc + CCC_CUR_IDX]
					mem64[ccc + CCC_UNPROV_STMT] = t0
					addr.near @t0, d_s_ct_indir
					mem64[ccc + CCC_UNPROV_RSN] = t0
				end
				goto .cjt_done
			end
			a0 := r0
			a1 = mem64[st + sapphire.SN_MOD]
			addr_stack @a2, frame.buf1
			addr_stack @a3, frame.buf2
			invoke parse_mod_sym_from_text
			if r0 <s 0 then
				goto .cjt_bad
			end
			a0 := r0
			a1 := r1
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				goto .cjt_bad
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				goto .cjt_bad
			end
			cur_si = r0         // tbl_sym
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= 0 then
				goto .cjt_bad
			end
			t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
			if t0 == 0 then
				goto .cjt_bad
			end
			t0 = mem64[ccc + CCC_SYM2STMT]
			t1 = mem64[t0 + cur_si * 8]         // tbl_stmt_idx
			if t1 <s 0 then
				goto .cjt_bad
			end
			mem64[stack + frame.tbl_si] = t1
			// Verify table region is not writable
			a0 = t1
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_SRC_REG]
			mem64[stack + frame.tbl_reg] = t0
			if t0 >=s 0 then
				a0 = t0
				invoke core.reg_ptr
				mem64[stack + frame.regp] = r0
				t0 = mem64[r0 + sapphire.RG_HAS_ATTRS]
				if t0 ~= 0 then
					t1 = mem64[r0 + sapphire.RG_ATTRS]
					t1 &= sapphire.REG_ATTR_WRITE
					if t1 ~= 0 then
						goto .cjt_bad
					end
				end
				t0 = mem64[stack + frame.regp]
				a0 = mem64[t0 + sapphire.RG_NAME]
				addr.near @a1, d_s_reg_data
				invoke sys.streq
				if r0 ~= 0 then
					goto .cjt_bad
				end
				t0 = mem64[stack + frame.regp]
				a0 = mem64[t0 + sapphire.RG_NAME]
				addr.near @a1, d_s_reg_bss
				invoke sys.streq
				if r0 ~= 0 then
					goto .cjt_bad
				end
			end
			// Entry region
			a0 = mem64[ccc + CCC_ENTRY_IDX]
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_SRC_REG]
			mem64[stack + frame.entry_reg] = t0

			// Pass 1: validate every DataItem
			cur_si = mem64[stack + frame.tbl_si]
			cur_si += 1
			t0 = 0
			mem64[stack + frame.total] = t0
			.wlp_13:
			t0 = mem64[ccc + CCC_STMT_LEN]
			if cur_si >=s t0 then
				goto .cjt_v_done
			end
			a0 = cur_si
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_DATA then
				goto .cjt_v_done
			end
			mem64[stack + frame.dst] = r0
			items = mem64[r0 + sapphire.SN_ARG2]
			t0 = mem64[r0 + sapphire.SN_ARG3]
			mem64[stack + frame.icnt] = t0
			idx = 0
			.wlp_14:
			t0 = mem64[stack + frame.icnt]
			if idx >=s t0 then
				goto .cjt_v_dnx
			end
			t0 = sapphire.DI_SIZE
			t1 = idx
			t1 *= t0
			t1 += items
			t0 = mem64[t1 + sapphire.DI_KIND]
			if t0 ~= 0 then
				goto .cjt_bad
			end
			a1 = mem64[t1 + sapphire.DI_PTR]
			if a1 == 0 then
				goto .cjt_bad
			end
			mem64[stack + frame.expr_p] = a1
			t0:32 = mem32[a1 + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_BINARY then
				t0:32 = mem32[a1 + sapphire.EX_OP]
				if t0 ~= sapphire.TOK_MINUS then
					goto .cjt_bad
				end
				// PIC-safe relative entry (target_lbl - base_lbl): validate base_lbl in table's read-only region
				a0 = mem64[stack + frame.dst]
				a1 = mem64[a1 + sapphire.EX_B]
				invoke advise.resolve_expr_to_label_sym
				if r0 <s 0 then
					goto .cjt_bad
				end
				mem64[stack + frame.regp] = r0      // reuse regp for base_sym
				a0 := r0
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
				if t0 == 0 then
					goto .cjt_bad
				end
				t0 = mem64[stack + frame.regp]
				t1 = mem64[ccc + CCC_SYM2STMT]
				a0 = mem64[t1 + t0 * 8]             // base_stmt_idx
				if a0 <s 0 then
					goto .cjt_bad
				end
				t1 = mem64[ccc + CCC_STMT_LEN]
				if a0 >=s t1 then
					goto .cjt_bad
				end
				invoke core.stmt_ptr
				t0 = mem64[r0 + sapphire.SN_SRC_REG]
				t1 = mem64[stack + frame.tbl_reg]
				if t0 ~= t1 then
					goto .cjt_bad
				end
				t0 = mem64[stack + frame.expr_p]
				a1 = mem64[t0 + sapphire.EX_A]
			end
			a0 = mem64[stack + frame.dst]
			invoke advise.resolve_expr_to_label_sym
			if r0 <s 0 then
				goto .cjt_bad
			end
			mem64[stack + frame.regp] = r0      // reuse regp for tgt_sym
			a0 := r0
			invoke core.sym_ptr
			t0 = mem64[r0 + sapphire.SM_KIND]
			if t0 ~= 0 then
				goto .cjt_bad
			end
			t0 = mem64[r0 + sapphire.SM_MOD]
			t1 = mem64[ccc + CCC_CD]
			t1 = mem64[t1 + sapphire.CT_MOD]
			if t0 ~= t1 then
				goto .cjt_bad
			end
			t0 = mem64[stack + frame.regp]
			t1 = mem64[ccc + CCC_SYM2STMT]
			a0 = mem64[t1 + t0 * 8]             // tgt_stmt_idx
			if a0 <s 0 then
				goto .cjt_bad
			end
			t1 = mem64[ccc + CCC_STMT_LEN]
			if a0 >=s t1 then
				goto .cjt_bad
			end
			invoke core.stmt_ptr
			t0 = mem64[r0 + sapphire.SN_SRC_REG]
			t1 = mem64[stack + frame.entry_reg]
			if t0 ~= t1 then
				goto .cjt_bad
			end
			t0 = mem64[stack + frame.total]
			t0 += 1
			mem64[stack + frame.total] = t0
			idx += 1
			goto .wlp_14
			.cjt_v_dnx:
			cur_si += 1
			goto .wlp_13

			.cjt_v_done:
			t0 = mem64[stack + frame.total]
			if t0 == 0 then
				goto .cjt_bad
			end
			// Pass 2: propagate current state to every validated target and enqueue
			cur_si = mem64[stack + frame.tbl_si]
			cur_si += 1
			.wlp_15:
			t0 = mem64[ccc + CCC_STMT_LEN]
			if cur_si >=s t0 then
				goto .cjt_done
			end
			a0 = cur_si
			invoke core.stmt_ptr
			t0:32 = mem32[r0 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_DATA then
				goto .cjt_done
			end
			mem64[stack + frame.dst] = r0
			items = mem64[r0 + sapphire.SN_ARG2]
			t0 = mem64[r0 + sapphire.SN_ARG3]
			mem64[stack + frame.icnt] = t0
			idx = 0
			.wlp_16:
			t0 = mem64[stack + frame.icnt]
			if idx >=s t0 then
				goto .cjt_p_dnx
			end
			t0 = sapphire.DI_SIZE
			t1 = idx
			t1 *= t0
			t1 += items
			a0 = mem64[stack + frame.dst]
			a1 = mem64[t1 + sapphire.DI_PTR]
			t0:32 = mem32[a1 + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_BINARY then
				a1 = mem64[a1 + sapphire.EX_A]
			end
			invoke advise.resolve_expr_to_label_sym
			t0 = mem64[ccc + CCC_SYM2STMT]
			a1 = mem64[t0 + r0 * 8]
			a0 = ccc
			invoke cc_enqueue_merge
			idx += 1
			goto .wlp_16
			.cjt_p_dnx:
			cur_si += 1
			goto .wlp_15

			.cjt_bad:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 == 0 then
				t0 = 1
				mem64[ccc + CCC_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_CUR_IDX]
				mem64[ccc + CCC_UNPROV_STMT] = t0
				addr.near @t0, d_s_ct_jt_bad
				mem64[ccc + CCC_UNPROV_RSN] = t0
			end
			.cjt_done:
		end
		ret
	end

align 4
// cc_eval_and_report(arg0=ContractCheckCtx*)
// Evaluates contract result after worklist completion and emits line + finding.
// Deferred contract in src/ (calls uncontracted advise.*).
cc_eval_and_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, cd @ abi.s1, sb @ abi.s2, det @ abi.s3, mod_nm @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(perm_r: u64, perm_v: u64, bad_r: u64, bad_v: u64, bad_f: u64, bad_sm: u64, msg: u64, act: u64, can: u64, pcla: u8[120], pfa: u8[72]), align 16
			ccc = a0
			cd = mem64[ccc + CCC_CD]
			t0 = 0
			mem64[stack + frame.pcla + PCLA_CAUSE_FILE] = t0
			mem64[stack + frame.pcla + PCLA_CAUSE_LINE] = t0
			mem64[stack + frame.pcla + PCLA_CAUSE_SYM] = t0
			mem64[stack + frame.pcla + PCLA_ACT_CLOB] = t0
			mem64[stack + frame.pcla + PCLA_PEAK_STACK] = t0
			mem64[stack + frame.pcla + PCLA_STACK_NET] = t0
			mem64[stack + frame.pcla + PCLA_HAS_STATS] = t0
			mem64[stack + frame.pcla + PCLA_REPAIR] = t0

			// Step limit check
			t0 = mem64[ccc + CCC_STEPS]
			t1 = mem64[ccc + CCC_STEP_LIMIT]
			if t0 >=s t1 then
				t0 = mem64[ccc + CCC_ANY_UNPROV]
				if t0 == 0 then
					t0 = 1
					mem64[ccc + CCC_ANY_UNPROV] = t0
					addr.near @t0, d_s_ct_steps
					mem64[ccc + CCC_UNPROV_RSN] = t0
				end
			end

			// Accumulate visited states for noreturn routines that never hit ret
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_NORETURN
			if t0 ~= 0 then
				t0 = mem64[ccc + CCC_SAW_RET]
				if t0 == 0 then
					a0 = mem64[ccc + CCC_STATES]
					a1 = mem64[ccc + CCC_POOL_LEN]
					a2 = 0
					sb = mem64[ccc + CCC_ACT_REGS]
					det = mem64[ccc + CCC_ACT_VECS]
					mod_nm = mem64[ccc + CCC_ACT_FLAGS]
					while a2 <s a1 do
						t0 = advise.CS_SIZE
						t1 = a2
						t1 *= t0
						t1 += a0
						t0 = mem64[t1 + advise.CS_MREGS]
						sb |= t0
						t0 = mem64[t1 + advise.CS_MVECS]
						det |= t0
						t0 = mem64[t1 + advise.CS_MFLAGS]
						mod_nm |= t0
						a2 += 1
					end
					mem64[ccc + CCC_ACT_REGS] = sb
					mem64[ccc + CCC_ACT_VECS] = det
					mem64[ccc + CCC_ACT_FLAGS] = mod_nm
				end
			end

			// Compute permitted masks & violations
			t0 = mem64[cd + sapphire.CT_OUT_MASK]
			t1 = mem64[cd + sapphire.CT_CLOB_MASK]
			t0 |= t1
			mem64[stack + frame.perm_r] = t0
			t0 = ~t0
			t1 = mem64[ccc + CCC_ACT_REGS]
			t1 &= t0
			mem64[stack + frame.bad_r] = t1

			t0 = mem64[cd + sapphire.CT_OUT_VEC]
			t1 = mem64[cd + sapphire.CT_CLOB_VEC]
			t0 |= t1
			mem64[stack + frame.perm_v] = t0
			t0 = ~t0
			t1 = mem64[ccc + CCC_ACT_VECS]
			t1 &= t0
			mem64[stack + frame.bad_v] = t1

			a0 = mem64[cd + sapphire.CT_FLAGS]
			t0 = a0
			t0 &= sapphire.CT_FLG_CLOB_FLAGS
			if t0 ~= 0 then
				t1 = 0
			else
				t1 = mem64[ccc + CCC_ACT_FLAGS]
			end
			mem64[stack + frame.bad_f] = t1

			t1 = 0
			t0 = a0
			t0 &= sapphire.CT_FLG_HAS_SMAX
			if t0 ~= 0 then
				a1 = mem64[ccc + CCC_PEAK_STACK]
				a2 = mem64[cd + sapphire.CT_STACK_MAX]
				if a1 >u a2 then
					t1 = 1
				end
			end
			mem64[stack + frame.bad_sm] = t1

			t0 = mem64[stack + frame.bad_r]
			t1 = mem64[stack + frame.bad_v]
			t0 |= t1
			t1 = mem64[stack + frame.bad_f]
			t0 |= t1
			t1 = mem64[stack + frame.bad_sm]
			t0 |= t1
			t1 = mem64[ccc + CCC_NET_MISMATCH]
			t0 |= t1
			t1 = mem64[ccc + CCC_RET_IN_NR]
			t0 |= t1
			t1 = mem64[ccc + CCC_ANY_UNPROV]
			if t1 == 0 then
				t1 = mem64[ccc + CCC_VAL_ERR]
				t0 |= t1
			end
			if t0 ~= 0 then
				goto .cer_violated
			end

			// Check UNPROVEN
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 ~= 0 then
				goto .cer_unproven
			end
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_NORETURN
			if t0 == 0 then
				t0 = mem64[ccc + CCC_SAW_RET]
				if t0 == 0 then
					goto .cer_unproven
				end
			end

			// PROVEN
			invoke advise.sb_begin
			sb = r0
			a0 = mem64[ccc + CCC_ACT_REGS]
			a1 = mem64[ccc + CCC_ACT_VECS]
			a2 = mem64[ccc + CCC_ACT_FLAGS]
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.pcla + PCLA_ACT_CLOB] = r0
			t0 = mem64[ccc + CCC_PEAK_STACK]
			mem64[stack + frame.pcla + PCLA_PEAK_STACK] = t0
			t0 = mem64[ccc + CCC_ACT_NET]
			mem64[stack + frame.pcla + PCLA_STACK_NET] = t0
			t0 = 1
			mem64[stack + frame.pcla + PCLA_HAS_STATS] = t0

			invoke advise.sb_begin
			sb = r0
			addr.near @a0, d_s_ct_p1
			invoke advise.sb_cstr
			a0 = mem64[stack + frame.pcla + PCLA_ACT_CLOB]
			invoke advise.sb_cstr
			addr.near @a0, d_s_ct_p2
			invoke advise.sb_cstr
			a0 = mem64[stack + frame.perm_r]
			a1 = mem64[stack + frame.perm_v]
			a2 = mem64[cd + sapphire.CT_FLAGS]
			a2 &= sapphire.CT_FLG_CLOB_FLAGS
			invoke advise.sb_reg_mask
			addr.near @a0, d_s_ct_p3
			invoke advise.sb_cstr
			a0 = mem64[ccc + CCC_PEAK_STACK]
			invoke advise.sb_u64
			addr.near @a0, d_s_ct_p4
			invoke advise.sb_cstr
			a0 = mem64[ccc + CCC_ACT_NET]
			invoke advise.sb_i64
			a0 = sb
			invoke advise.sb_end
			det = r0
			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			mod_nm = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[ccc + CCC_CTX]
			mem64[stack + frame.pcla + PCLA_CTX] = t0
			addr.near @t0, s_st_prov
			mem64[stack + frame.pcla + PCLA_STATUS] = t0
			mem64[stack + frame.pcla + PCLA_MOD] = mod_nm
			t0 = mem64[cd + sapphire.CT_NAME]
			mem64[stack + frame.pcla + PCLA_SYM] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pcla + PCLA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pcla + PCLA_LINE] = t0
			mem64[stack + frame.pcla + PCLA_DETAIL] = det
			addr_stack @a0, frame.pcla
			invoke print_contract_line

			// Win64 guard-page probe check for own-frame stack allocation >= 4096
			t0 = mem64[ccc + CCC_PLATFORM]
			if t0 == sapphire.ABI_WIN64_X64 then
				goto .cer_w64_chk
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				.cer_w64_chk:
				t0 = mem64[ccc + CCC_OWN_PEAK]
				movi @t1, 4096
				if t0 >=u t1 then
					t0 = mem64[ccc + CCC_SAW_PROBE]
					if t0 == 0 then
						addr.near @a0, d_r_w64_probe
						invoke advise.is_rule_hidden
						if r0 ~= 0 then
							goto .cer_done
						end
						a0 = mem64[cd + sapphire.CT_FILE]
						a1 = mem64[cd + sapphire.CT_LINE]
						addr.near @a2, d_r_w64_probe
						invoke advise.is_suppressed_at
						if r0 ~= 0 then
							goto .cer_done
						end
						invoke advise.sb_begin
						sb = r0
						addr.near @a0, d_s_w64p_1
						invoke advise.sb_cstr
						a0 = mod_nm
						invoke advise.sb_cstr
						a0 = '.'
						invoke advise.sb_ch
						a0 = mem64[cd + sapphire.CT_NAME]
						invoke advise.sb_cstr
						addr.near @a0, d_s_w64p_2
						invoke advise.sb_cstr
						a0 = mem64[ccc + CCC_OWN_PEAK]
						invoke advise.sb_u64
						addr.near @a0, d_s_w64p_3
						invoke advise.sb_cstr
						a0 = sb
						invoke advise.sb_end
						mem64[stack + frame.msg] = r0

						t0 = mem64[ccc + CCC_CTX]
						mem64[stack + frame.pfa + PFA_CTX] = t0
						addr.near @t0, d_r_w64_probe
						mem64[stack + frame.pfa + PFA_RULE] = t0
						t0 = mem64[cd + sapphire.CT_FILE]
						mem64[stack + frame.pfa + PFA_FILE] = t0
						t0 = mem64[cd + sapphire.CT_LINE]
						mem64[stack + frame.pfa + PFA_LINE] = t0
						t0 = mem64[stack + frame.msg]
						mem64[stack + frame.pfa + PFA_MSG] = t0
						addr.near @t0, d_s_w64p_act
						mem64[stack + frame.pfa + PFA_ACT] = t0
						addr.near @t0, d_s_w64p_can
						mem64[stack + frame.pfa + PFA_CAN] = t0
						addr.near @t0, d_s_w64p_evs
						mem64[stack + frame.pfa + PFA_EVS] = t0
						addr.near @t0, d_s_w64p_cs
						mem64[stack + frame.pfa + PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke cc_push_finding
					end
				end
			end

			// Additional 6-ABI safety checks (skip naked/raw_entry kernel stubs)
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 ~= 0 then
				goto .cer_done
			end

			// 3. Win64 external/callback missing 32-byte shadow space
			t1 = mem64[ccc + CCC_NOSHADOW_ST]
			if t1 ~= 0 then
				addr.near @a0, d_r_w64_noshadow
				invoke advise.is_rule_hidden
				if r0 == 0 then
					t1 = mem64[ccc + CCC_NOSHADOW_ST]
					a0 = mem64[t1 + sapphire.SN_FILE]
					a1 = mem64[t1 + sapphire.SN_LINE]
					mem64[stack + frame.pfa + PFA_FILE] = a0
					mem64[stack + frame.pfa + PFA_LINE] = a1
					addr.near @a2, d_r_w64_noshadow
					invoke advise.is_suppressed_at
					if r0 == 0 then
						t0 = mem64[ccc + CCC_CTX]
						mem64[stack + frame.pfa + PFA_CTX] = t0
						addr.near @t0, d_r_w64_noshadow
						mem64[stack + frame.pfa + PFA_RULE] = t0
						addr.near @t0, d_s_ns_msg
						mem64[stack + frame.pfa + PFA_MSG] = t0
						addr.near @t0, d_s_ns_act
						mem64[stack + frame.pfa + PFA_ACT] = t0
						addr.near @t0, d_s_ns_can
						mem64[stack + frame.pfa + PFA_CAN] = t0
						addr.near @t0, d_s_ns_evs
						mem64[stack + frame.pfa + PFA_EVS] = t0
						addr.near @t0, d_s_ns_cs
						mem64[stack + frame.pfa + PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke cc_push_finding
					end
				end
			end

			// 4. Call-site 16-byte stack alignment check
			t1 = mem64[ccc + CCC_UNALIGNED_ST]
			if t1 ~= 0 then
				addr.near @a0, d_r_call_align
				invoke advise.is_rule_hidden
				if r0 == 0 then
					t1 = mem64[ccc + CCC_UNALIGNED_ST]
					a0 = mem64[t1 + sapphire.SN_FILE]
					a1 = mem64[t1 + sapphire.SN_LINE]
					mem64[stack + frame.pfa + PFA_FILE] = a0
					mem64[stack + frame.pfa + PFA_LINE] = a1
					addr.near @a2, d_r_call_align
					invoke advise.is_suppressed_at
					if r0 == 0 then
						t0 = mem64[ccc + CCC_CTX]
						mem64[stack + frame.pfa + PFA_CTX] = t0
						addr.near @t0, d_r_call_align
						mem64[stack + frame.pfa + PFA_RULE] = t0
						addr.near @t0, d_s_ca_msg
						mem64[stack + frame.pfa + PFA_MSG] = t0
						addr.near @t0, d_s_ca_act
						mem64[stack + frame.pfa + PFA_ACT] = t0
						addr.near @t0, d_s_ca_can
						mem64[stack + frame.pfa + PFA_CAN] = t0
						addr.near @t0, d_s_ca_evs
						mem64[stack + frame.pfa + PFA_EVS] = t0
						addr.near @t0, d_s_ca_cs
						mem64[stack + frame.pfa + PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke cc_push_finding
					end
				end
			end
			goto .cer_always_abi

			.cer_violated:
			invoke advise.sb_begin
			sb = r0
			det = 0             // reuse det as has_part
			t0 = mem64[stack + frame.bad_r]
			t1 = mem64[stack + frame.bad_v]
			t0 |= t1
			if t0 ~= 0 then
				addr.near @a0, d_s_ct_vreg1
				invoke advise.sb_cstr
				a0 = mem64[stack + frame.bad_r]
				a1 = mem64[stack + frame.bad_v]
				a2 = 0
				invoke advise.sb_reg_mask
				a0 = ')'
				invoke advise.sb_ch
				det = 1
			end
			t0 = mem64[stack + frame.bad_f]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, d_s_ct_vflg
				invoke advise.sb_cstr
				det = 1
			end
			t0 = mem64[stack + frame.bad_sm]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, d_s_ct_vsm1
				invoke advise.sb_cstr
				a0 = mem64[ccc + CCC_PEAK_STACK]
				invoke advise.sb_u64
				addr.near @a0, d_s_ct_vsm2
				invoke advise.sb_cstr
				a0 = mem64[cd + sapphire.CT_STACK_MAX]
				invoke advise.sb_u64
				det = 1
			end
			t0 = mem64[ccc + CCC_NET_MISMATCH]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, d_s_ct_vsn1
				invoke advise.sb_cstr
				a0 = mem64[ccc + CCC_ACT_NET]
				invoke advise.sb_i64
				addr.near @a0, d_s_ct_vsn2
				invoke advise.sb_cstr
				a0 = mem64[ccc + CCC_EXP_NET]
				invoke advise.sb_i64
				det = 1
			end
			t0 = mem64[ccc + CCC_RET_IN_NR]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, d_s_ct_vnr
				invoke advise.sb_cstr
			end
			t0 = mem64[ccc + CCC_VAL_ERR]
			if t0 ~= 0 then
				if det ~= 0 then
					addr.near @a0, d_s_semi
					invoke advise.sb_cstr
				end
				t0 = mem64[ccc + CCC_VAL_ERR]
				match t0
					when 1 then
						addr.near @a0, d_s_ct_read_unspec
						invoke advise.sb_cstr
						t0 = mem64[ccc + CCC_READ_VIOL_MASK]
						if t0 ~= 0 then
							a0 = ' '
							invoke advise.sb_ch
							a0 = mem64[ccc + CCC_READ_VIOL_MASK]
							a1 = 0
							a2 = 0
							invoke advise.sb_reg_mask
						end
						det = mem64[ccc + CCC_READ_VIOL_ST]
						if det ~= 0 then
							t0 = mem64[det + sapphire.SN_FILE]
							mem64[stack + frame.pcla + PCLA_CAUSE_FILE] = t0
							t0 = mem64[det + sapphire.SN_LINE]
							mem64[stack + frame.pcla + PCLA_CAUSE_LINE] = t0
							addr.near @a0, d_s_ct_at
							invoke advise.sb_cstr
							a0 = mem64[det + sapphire.SN_FILE]
							if a0 ~= 0 then
								invoke advise.sb_cstr
							end
							a0 = ':'
							invoke advise.sb_ch
							a0 = mem64[det + sapphire.SN_LINE]
							invoke advise.sb_u64
							// Check if all violating registers share a single unambiguous clobbering callee
							a0 = mem64[ccc + CCC_READ_VIOL_MASK]
							a1 = mem64[ccc + CCC_VIOL_CLOB]
							det = 0
							mod_nm = 0
							a2 = 1
							a3 = 32
							while a3 ~= 0 do
								t0 = a0
								t0 &= 1
								if t0 ~= 0 then
									t0 = mem64[a1]
									if t0 <=u 1 then
										a2 = 0
										goto .cer_clob_done
									end
									if det == 0 then
										det = t0
										mod_nm = mem64[a1 + 8]
									elseif det ~= t0 then
										a2 = 0
										goto .cer_clob_done
									end
								end
								a0 >>= 1
								a1 += 16
								a3 -= 1
							end
							.cer_clob_done:
							if a2 ~= 0 then
								if det ~= 0 then
									if mod_nm ~= 0 then
										t0:32 = mem8[mod_nm]
										if t0 ~= 0 then
											t0 = mem64[det + sapphire.SN_FILE]
											if t0 ~= 0 then
												mem64[stack + frame.pcla + PCLA_CAUSE_FILE] = t0
											end
											t0 = mem64[det + sapphire.SN_LINE]
											mem64[stack + frame.pcla + PCLA_CAUSE_LINE] = t0
											mem64[stack + frame.pcla + PCLA_CAUSE_SYM] = mod_nm
											addr.near @a0, d_s_ct_clob1
											invoke advise.sb_cstr
											a0 = mod_nm
											invoke advise.sb_cstr
											addr.near @a0, d_s_ct_clob2
											invoke advise.sb_cstr
											a0 = mem64[det + sapphire.SN_LINE]
											invoke advise.sb_u64
											a0 = ')'
											invoke advise.sb_ch
										end
									end
								end
							end
						end
					when 2 then
						addr.near @a0, d_s_ct_call_input
						invoke advise.sb_cstr
					when 3 then
						addr.near @a0, d_s_ct_output_missing
						invoke advise.sb_cstr
					when 7 then
						addr.near @a0, d_s_ct_cleanup
						invoke advise.sb_cstr
					when 6 then
						addr.near @a0, d_s_ct_missing_args
						invoke advise.sb_cstr
					when 5 then
						addr.near @a0, d_s_ct_preserve
						invoke advise.sb_cstr
					when 8 then
						addr.near @a0, d_s_ct_underflow
						invoke advise.sb_cstr
					when 9 then
						addr.near @a0, d_s_ct_ret_stack
						invoke advise.sb_cstr
					when 10 then
						addr.near @a0, d_s_ct_call_underflow
						invoke advise.sb_cstr
					when 11 then
						addr.near @a0, d_s_ct_tail_frame
						invoke advise.sb_cstr
					when 13 then
						addr.near @a0, d_s_ns_msg
						invoke advise.sb_cstr
					when 12 then
						addr.near @a0, d_s_ct_tail_footprint
						invoke advise.sb_cstr
					else
						addr.near @a0, d_s_ct_cb_viol
						invoke advise.sb_cstr
				end
			end
			a0 = sb
			invoke advise.sb_end
			det = r0

			// Format actual clobber mask + stack stats for structured JSON output
			invoke advise.sb_begin
			sb = r0
			a0 = mem64[ccc + CCC_ACT_REGS]
			a1 = mem64[ccc + CCC_ACT_VECS]
			a2 = mem64[ccc + CCC_ACT_FLAGS]
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.pcla + PCLA_ACT_CLOB] = r0
			t0 = mem64[ccc + CCC_PEAK_STACK]
			mem64[stack + frame.pcla + PCLA_PEAK_STACK] = t0
			t0 = mem64[ccc + CCC_ACT_NET]
			mem64[stack + frame.pcla + PCLA_STACK_NET] = t0
			t0 = 1
			mem64[stack + frame.pcla + PCLA_HAS_STATS] = t0

			// Compute safe portable repair suggestion (and FixEdits when --fix-contracts is set)
			a0 = ccc
			a1 = mem64[stack + frame.bad_r]
			a2 = mem64[stack + frame.bad_v]
			a3 = mem64[stack + frame.bad_f]
			a4 = mem64[stack + frame.bad_sm]
			invoke try_build_contract_repair
			mem64[stack + frame.pcla + PCLA_REPAIR] = r0

			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			mod_nm = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[ccc + CCC_CTX]
			mem64[stack + frame.pcla + PCLA_CTX] = t0
			addr.near @t0, s_st_viol
			mem64[stack + frame.pcla + PCLA_STATUS] = t0
			mem64[stack + frame.pcla + PCLA_MOD] = mod_nm
			t0 = mem64[cd + sapphire.CT_NAME]
			mem64[stack + frame.pcla + PCLA_SYM] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pcla + PCLA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pcla + PCLA_LINE] = t0
			mem64[stack + frame.pcla + PCLA_DETAIL] = det
			addr_stack @a0, frame.pcla
			invoke print_contract_line

			addr.near @a0, d_r_cviol
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .cer_always_abi
			end
			a0 = mem64[cd + sapphire.CT_FILE]
			a1 = mem64[cd + sapphire.CT_LINE]
			addr.near @a2, d_r_cviol
			invoke advise.is_suppressed_at
			if r0 ~= 0 then
				goto .cer_always_abi
			end

			invoke advise.sb_begin
			sb = r0
			addr.near @a0, d_s_cv_m1
			invoke advise.sb_cstr
			a0 = mod_nm
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = mem64[cd + sapphire.CT_NAME]
			invoke advise.sb_cstr
			addr.near @a0, d_s_cv_m2
			invoke advise.sb_cstr
			a0 = det
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.msg] = r0

			invoke advise.sb_begin
			sb = r0
			a0 = mem64[ccc + CCC_ACT_REGS]
			a1 = mem64[ccc + CCC_ACT_VECS]
			a2 = mem64[ccc + CCC_ACT_FLAGS]
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.act] = r0

			invoke advise.sb_begin
			sb = r0
			a0 = mem64[stack + frame.perm_r]
			a1 = mem64[stack + frame.perm_v]
			a2 = mem64[cd + sapphire.CT_FLAGS]
			a2 &= sapphire.CT_FLG_CLOB_FLAGS
			invoke advise.sb_reg_mask
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.can] = r0

			t0 = mem64[ccc + CCC_CTX]
			mem64[stack + frame.pfa + PFA_CTX] = t0
			addr.near @t0, d_r_cviol
			mem64[stack + frame.pfa + PFA_RULE] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pfa + PFA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pfa + PFA_LINE] = t0
			t0 = mem64[stack + frame.msg]
			mem64[stack + frame.pfa + PFA_MSG] = t0
			t0 = mem64[stack + frame.act]
			mem64[stack + frame.pfa + PFA_ACT] = t0
			t0 = mem64[stack + frame.can]
			mem64[stack + frame.pfa + PFA_CAN] = t0
			mem64[stack + frame.pfa + PFA_EVS] = det
			addr.near @t0, d_s_cv_cs
			mem64[stack + frame.pfa + PFA_CS] = t0
			addr_stack @a0, frame.pfa
			invoke cc_push_finding
			goto .cer_always_abi

			.cer_unproven:
			t0 = mem64[ccc + CCC_ANY_UNPROV]
			if t0 ~= 0 then
				det = mem64[ccc + CCC_UNPROV_RSN]
				addr.near @t0, d_s_ct_steps
				if det == t0 then
					invoke advise.sb_begin
					sb = r0
					a0 = det
					invoke advise.sb_cstr
					addr.near @a0, d_s_ct_s1
					invoke advise.sb_cstr
					a0 = mem64[ccc + CCC_STEPS]
					invoke advise.sb_u64
					addr.near @a0, d_s_ct_s2
					invoke advise.sb_cstr
					a0 = mem64[ccc + CCC_POOL_LEN]
					invoke advise.sb_u64
					addr.near @a0, d_s_ct_s3
					invoke advise.sb_cstr
					a0 = mem64[ccc + CCC_EDGES]
					invoke advise.sb_u64
					a0 = ')'
					invoke advise.sb_ch
					a0 = sb
					invoke advise.sb_end
					det = r0
				end
			else
				addr.near @det, d_s_ct_noret
			end
			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			mod_nm = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[ccc + CCC_CTX]
			mem64[stack + frame.pcla + PCLA_CTX] = t0
			addr.near @t0, s_st_unpr
			mem64[stack + frame.pcla + PCLA_STATUS] = t0
			mem64[stack + frame.pcla + PCLA_MOD] = mod_nm
			t0 = mem64[cd + sapphire.CT_NAME]
			mem64[stack + frame.pcla + PCLA_SYM] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pcla + PCLA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pcla + PCLA_LINE] = t0
			mem64[stack + frame.pcla + PCLA_DETAIL] = det
			addr_stack @a0, frame.pcla
			invoke print_contract_line

			addr.near @a0, d_r_cunpr
			invoke advise.is_rule_hidden
			if r0 ~= 0 then
				goto .cer_always_abi
			end
			a0 = mem64[cd + sapphire.CT_FILE]
			a1 = mem64[cd + sapphire.CT_LINE]
			addr.near @a2, d_r_cunpr
			invoke advise.is_suppressed_at
			if r0 ~= 0 then
				goto .cer_always_abi
			end

			invoke advise.sb_begin
			sb = r0
			addr.near @a0, d_s_cu_m1
			invoke advise.sb_cstr
			a0 = mod_nm
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = mem64[cd + sapphire.CT_NAME]
			invoke advise.sb_cstr
			addr.near @a0, d_s_cv_m2
			invoke advise.sb_cstr
			a0 = det
			invoke advise.sb_cstr
			a0 = '.'
			invoke advise.sb_ch
			a0 = sb
			invoke advise.sb_end
			mem64[stack + frame.msg] = r0

			t0 = mem64[ccc + CCC_CTX]
			mem64[stack + frame.pfa + PFA_CTX] = t0
			addr.near @t0, d_r_cunpr
			mem64[stack + frame.pfa + PFA_RULE] = t0
			t0 = mem64[cd + sapphire.CT_FILE]
			mem64[stack + frame.pfa + PFA_FILE] = t0
			t0 = mem64[cd + sapphire.CT_LINE]
			mem64[stack + frame.pfa + PFA_LINE] = t0
			t0 = mem64[stack + frame.msg]
			mem64[stack + frame.pfa + PFA_MSG] = t0
			mem64[stack + frame.pfa + PFA_ACT] = det
			addr.near @t0, d_s_cu_can
			mem64[stack + frame.pfa + PFA_CAN] = t0
			mem64[stack + frame.pfa + PFA_EVS] = det
			addr.near @t0, d_s_cu_cs
			mem64[stack + frame.pfa + PFA_CS] = t0
			addr_stack @a0, frame.pfa
			invoke cc_push_finding

			// Always emit fatal ABI safety findings (x18 write & red-zone violation) even if contract was VIOLATED or UNPROVEN
			.cer_always_abi:
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 ~= 0 then
				goto .cer_done
			end

			// 1. Platform register x18 write / clobber declaration on darwin_a64 & win64_a64
			t0 = mem64[ccc + CCC_PLATFORM]
			if t0 == sapphire.ABI_DARWIN_A64 then
				goto .cer_x18_chk
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				.cer_x18_chk:
				t1 = mem64[ccc + CCC_WROTE_X18_ST]
				a0 = mem64[stack + frame.perm_r]
				movi @a1, 1 << 18
				a0 &= a1
				t0 = t1
				t0 |= a0
				if t0 ~= 0 then
					addr.near @a0, d_r_x18
					invoke advise.is_rule_hidden
					if r0 == 0 then
						t1 = mem64[ccc + CCC_WROTE_X18_ST]
						if t1 ~= 0 then
							a0 = mem64[t1 + sapphire.SN_FILE]
							a1 = mem64[t1 + sapphire.SN_LINE]
						else
							a0 = mem64[cd + sapphire.CT_FILE]
							a1 = mem64[cd + sapphire.CT_LINE]
						end
						mem64[stack + frame.pfa + PFA_FILE] = a0
						mem64[stack + frame.pfa + PFA_LINE] = a1
						addr.near @a2, d_r_x18
						invoke advise.is_suppressed_at
						if r0 == 0 then
							t0 = mem64[ccc + CCC_CTX]
							mem64[stack + frame.pfa + PFA_CTX] = t0
							addr.near @t0, d_r_x18
							mem64[stack + frame.pfa + PFA_RULE] = t0
							addr.near @t0, d_s_x18_msg
							mem64[stack + frame.pfa + PFA_MSG] = t0
							addr.near @t0, d_s_x18_act
							mem64[stack + frame.pfa + PFA_ACT] = t0
							addr.near @t0, d_s_x18_can
							mem64[stack + frame.pfa + PFA_CAN] = t0
							addr.near @t0, d_s_x18_evs
							mem64[stack + frame.pfa + PFA_EVS] = t0
							addr.near @t0, d_s_x18_cs
							mem64[stack + frame.pfa + PFA_CS] = t0
							addr_stack @a0, frame.pfa
							invoke cc_push_finding
						end
					end
				end
			end

			// 2. Red-zone violation (access below sp/rsp outside ABI red zone)
			t1 = mem64[ccc + CCC_REDZONE_ST]
			if t1 ~= 0 then
				addr.near @a0, d_r_redzone
				invoke advise.is_rule_hidden
				if r0 == 0 then
					t1 = mem64[ccc + CCC_REDZONE_ST]
					a0 = mem64[t1 + sapphire.SN_FILE]
					a1 = mem64[t1 + sapphire.SN_LINE]
					mem64[stack + frame.pfa + PFA_FILE] = a0
					mem64[stack + frame.pfa + PFA_LINE] = a1
					addr.near @a2, d_r_redzone
					invoke advise.is_suppressed_at
					if r0 == 0 then
						t0 = mem64[ccc + CCC_CTX]
						mem64[stack + frame.pfa + PFA_CTX] = t0
						addr.near @t0, d_r_redzone
						mem64[stack + frame.pfa + PFA_RULE] = t0
						addr.near @t0, d_s_rz_msg
						mem64[stack + frame.pfa + PFA_MSG] = t0
						addr.near @t0, d_s_rz_act
						mem64[stack + frame.pfa + PFA_ACT] = t0
						addr.near @t0, d_s_rz_can
						mem64[stack + frame.pfa + PFA_CAN] = t0
						addr.near @t0, d_s_rz_evs
						mem64[stack + frame.pfa + PFA_EVS] = t0
						addr.near @t0, d_s_rz_cs
						mem64[stack + frame.pfa + PFA_CS] = t0
						addr_stack @a0, frame.pfa
						invoke cc_push_finding
					end
				end
			end

			.cer_done:
		end
		ret
	end

// cc_check_redzone(arg0=ContractCheckCtx*) — detects memory accesses below ABI red zone
align 4
cc_check_redzone:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, st @ abi.s1, ops @ abi.s2, i @ abi.s3, rz_lim @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ccc = a0
			t0 = mem64[ccc + CCC_REDZONE_ST]
			if t0 ~= 0 then
				goto .ccrz_done
			end
			t0 = mem64[ccc + CCC_CD]
			t0 = mem64[t0 + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_RAW_ENTRY
			if t0 ~= 0 then
				goto .ccrz_done
			end
			t0 = mem64[ccc + CCC_PROFILE]
			rz_lim = mem64[t0 + sapphire.AP_RED_ZONE]
			rz_lim = -rz_lim
			t0 = mem64[ccc + CCC_PLATFORM]
			if t0 == sapphire.ABI_WIN64_A64 then
				rz_lim = 0
			elseif t0 == sapphire.ABI_WIN64_X64 then
				rz_lim = 0
			end
			st = mem64[ccc + CCC_ST]
			ops = mem64[ccc + CCC_OPS]
			t0 = mem64[ccc + CCC_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				i = 0
				t1 = mem64[ccc + CCC_NOPS]
				while i <s t1 do
					t0 = i
					a0 = a64_enc.AO_SIZE
					t0 *= a0
					t0 += ops
					a0:32 = mem16[t0 + a64_enc.AO_KIND]
					if a0 == a64_enc.AOP_MEM then
						a0 = mem64[t0 + a64_enc.AO_B]
						if a0 == 31 then
							// Only AMEM_OFF accesses [sp + off] without pre-decrementing sp
							a0:32 = mem16[t0 + a64_enc.AO_A]
							if a0 == a64_enc.AMEM_OFF then
								a1 = mem64[t0 + a64_enc.AO_E]
								if a1 ~= 0 then
									a0 = st
									invoke advise.eval_pure_i64
									if r1 ~= 0 then
										if r0 <s rz_lim then
											mem64[ccc + CCC_REDZONE_ST] = st
											goto .ccrz_done
										end
									end
								end
							end
						end
					end
					i += 1
					t1 = mem64[ccc + CCC_NOPS]
				end
			else
				// x86-64: skip ONLY lea (address calculation, not a memory access); check all real XOP_MEM operands (incl. push/pop/call [rsp-off]!)
				a0 = mem64[ccc + CCC_MNEM]
				addr.near @a1, d_xm_lea
				invoke sys.streq
				if r0 ~= 0 then
					goto .ccrz_done
				end
				// For `pop [rsp + disp]`, hardware increments rsp by 8 BEFORE computing EA -> effective disp = disp + 8
				a0 = mem64[ccc + CCC_MNEM]
				addr.near @a1, advise.xm_pop
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[ccc + CCC_PROFILE]
				t0 = mem64[t0 + sapphire.AP_WORD]
				rz_lim -= t0
				end
				i = 0
				t1 = mem64[ccc + CCC_NOPS]
				while i <s t1 do
					t0 = i
					a0 = x86_enc.XO_SIZE
					t0 *= a0
					t0 += ops
					a0:32 = mem8[t0 + x86_enc.XO_KIND]
					if a0 == x86_enc.XOP_MEM then
						a0 = mem64[t0 + x86_enc.XO_BASE_CLS]
						t1 = mem64[ccc + CCC_X86_GP]
						if a0 == t1 then
							a0 = mem64[t0 + x86_enc.XO_BASE_NUM]
							if a0 == 4 then
								a0:32 = mem8[t0 + x86_enc.XO_IDX_CLS]
								if a0 == 0 then
									a1 = mem64[t0 + x86_enc.XO_DISP]
									if a1 ~= 0 then
										a0 = st
										invoke advise.eval_pure_i64
										if r1 ~= 0 then
											if r0 <s rz_lim then
												mem64[ccc + CCC_REDZONE_ST] = st
												goto .ccrz_done
											end
										end
									end
								end
							end
						end
					end
					i += 1
					t1 = mem64[ccc + CCC_NOPS]
				end
			end
			.ccrz_done:
		end
		ret
	end

align 4
align 4
// sym_matches_only(arg0=mod_name_cstr, arg1=sym_name_cstr) -> ret0=1 if matches any --only entry
sym_matches_only:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let mod_nm @ abi.s0, sym_nm @ abi.s1, idx @ abi.s2, cnt @ abi.s3, pat @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			mod_nm = a0
			sym_nm = a1
			cnt = mem64[state + sapphire.ST_ONLY_LEN]
			idx = 0
			while idx <u cnt do
				t0 = mem64[state + sapphire.ST_ONLY_SYMS]
				pat = mem64[t0 + idx * 8]
				// 1. Direct match against sym_name
				a0 = pat
				a1 = sym_nm
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .smo_ret
				end
				// 2. Qualified match against mod_name.sym_name
				if mod_nm ~= 0 then
					a0 = pat
					a1 = mod_nm
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						a0 = mod_nm
						invoke sys.strlen
						t0 = pat
						t0 += r0
						t1:32 = mem8[t0]
						if t1:32 == '.' then
							a0 = t0
							a0 += 1
							a1 = sym_nm
							invoke sys.streq
							if r0 ~= 0 then
								r0 = 1
								goto .smo_ret
							end
						end
					end
				end
				idx += 1
			end
			r0 = 0
			.smo_ret:
		end
		ret
	end

align 4
// lift_gp_mask_portable(arg0=gp_mask, arg1=flags_bit) -> ret0=cstr (or 0 if non-volatile/non-portable reg present)
lift_gp_mask_portable:
	do
		let target @ abi.arg2
		target = mem64[state + sapphire.ST_ABI]
		tail_invoke lift_gp_mask_for
	end

lift_gp_mask_for:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, target @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let mask @ abi.s0, flg @ abi.s1, sb @ abi.s2, tbl @ abi.s3, any @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vol_m: u64, roles: u64, extra_m: u64), align 16
			mask = a0
			flg = a1
			any = 0

			t0 = target
			if t0 == 0 then
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					t0 = sapphire.ABI_AAPCS64
				else
					t0 = sapphire.ABI_SYSV_X64
				end
			end
			a0 = t0
			invoke sapphire.abi_profile
			t1 = mem64[r0 + sapphire.AP_VOLATILE_GP]
			mem64[stack + frame.vol_m] = t1
			t0 = mem64[r0 + sapphire.AP_ROLES]
			t0 += r0
			mem64[stack + frame.roles] = t0

			// Hard safety check: reject any non-volatile / callee-saved / platform-reserved register
			t0 = mem64[stack + frame.vol_m]
			t0 = ~t0
			t0 &= mask
			if t0 ~= 0 then
				r0 = 0
				goto .lmp_ret
			end

			// Determine which physical registers have a portable spelling by
			// walking the same role map used by the assembler and ABI inspector.
			addr.near @tbl, tbl_lift
			t0 = 0
			.lmp_named:
			t1 = mem64[tbl + 8]
			if t1 ~= 0 then
				t1 = mem64[tbl]
				a0 = mem64[stack + frame.roles]
				t1:32 = mem8[a0 + t1]
				if t1 <u 32 then
					addr.near @a0, advise.d_bit32_tbl
					t1:32 = mem32[a0 + t1 * 4]
					t0 |= t1
				end
				tbl += 16
				goto .lmp_named
			end
			t0 = ~t0
			mem64[stack + frame.extra_m] = t0
			addr.near @tbl, tbl_lift

			if mask == 0 then
				if flg == 0 then
					addr.near @r0, d_s_ct_none
					goto .lmp_ret
				end
			end

			invoke advise.sb_begin
			sb = r0

			if mask ~= 0 then
				// Collapse to abi.volatile_gp if full volatile mask or any extra AArch64 volatile reg is used
				t0 = mem64[stack + frame.vol_m]
				t1 = mem64[stack + frame.extra_m]
				t1 &= mask
				if mask == t0 then
					addr.near @a0, d_s_ct_volgp
					invoke advise.sb_cstr
					any = 1
				elseif t1 ~= 0 then
					addr.near @a0, d_s_ct_volgp
					invoke advise.sb_cstr
					any = 1
				else
					// Popcount: if >= 7 volatile GP bits, prefer canonical abi.volatile_gp
					t0 = mask
					t1 = 0
					while t0 ~= 0 do
						a0 = t0
						a0 &= 1
						t1 += a0
						t0 >>= 1
					end
					if t1 >=u 7 then
						addr.near @a0, d_s_ct_volgp
						invoke advise.sb_cstr
						any = 1
					else
						// Argument names take precedence over aliased return registers.
						.lmp_tbl_lp:
						t0 = mem64[tbl + 8]
						if t0 == 0 then
							goto .lmp_tbl_done
						end
						t0 = mem64[tbl]
						t1 = mem64[stack + frame.roles]
						t0:32 = mem8[t1 + t0]
						if t0 >=u 32 then
							goto .lmp_next
						end
						addr.near @t1, advise.d_bit32_tbl
						t0:32 = mem32[t1 + t0 * 4]
						t1 = mask
						t1 &= t0
						if t1 ~= 0 then
							t1 = t0
							t1 = ~t1
							mask &= t1
							if any ~= 0 then
								addr.near @a0, d_s_ct_comma
								invoke advise.sb_cstr
							end
							a0 = mem64[tbl + 8]
							a0 += tbl
							invoke advise.sb_cstr
							any = 1
						end
						.lmp_next:
						tbl += 16
						goto .lmp_tbl_lp
						.lmp_tbl_done:
					end
				end
			end

			if flg ~= 0 then
				if any ~= 0 then
					addr.near @a0, d_s_ct_comma
					invoke advise.sb_cstr
				end
				addr.near @a0, d_s_ct_flags
				invoke advise.sb_cstr
			end

			a0 = sb
			invoke advise.sb_end
			.lmp_ret:
		end
		ret
	end

align 4
// try_build_contract_repair(arg0=ccc, arg1=bad_r, arg2=bad_v, arg3=bad_f, arg4=bad_sm) -> ret0=repair_cstr_or_0
try_build_contract_repair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, cd @ abi.s1, lifted @ abi.s2, rep_s @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bad_r: u64, bad_f: u64, bad_sm: u64, need_clob: u64, src: u64, slen: u64, pos: u64, lnum: u64, lstart: u64, lend: u64, cstart: u64, found_clob: u64, found_sm: u64, end_line_off: u64, fe: u8[48]), align 16
			ccc = a0
			mem64[stack + frame.bad_r] = a1
			mem64[stack + frame.bad_f] = a3
			mem64[stack + frame.bad_sm] = a4
			cd = mem64[ccc + CCC_CD]

			// Hard safety preconditions: reject any body/ABI/vector/stack_net bug
			if a2 ~= 0 then
				r0 = 0
				goto .tbcr_ret
			end
			t0 = mem64[ccc + CCC_VAL_ERR]
			t1 = mem64[ccc + CCC_NET_MISMATCH]
			t0 |= t1
			t1 = mem64[ccc + CCC_RET_IN_NR]
			t0 |= t1
			t1 = mem64[ccc + CCC_WROTE_X18_ST]
			t0 |= t1
			t1 = mem64[ccc + CCC_REDZONE_ST]
			t0 |= t1
			t1 = mem64[ccc + CCC_NOSHADOW_ST]
			t0 |= t1
			t1 = mem64[ccc + CCC_UNALIGNED_ST]
			t0 |= t1
			if t0 ~= 0 then
				r0 = 0
				goto .tbcr_ret
			end

			t0 = mem64[stack + frame.bad_r]
			t1 = mem64[stack + frame.bad_f]
			t0 |= t1
			mem64[stack + frame.need_clob] = t0
			t1 = mem64[stack + frame.bad_sm]
			t0 |= t1
			if t0 == 0 then
				r0 = 0
				goto .tbcr_ret
			end

			lifted = 0
			t0 = mem64[stack + frame.need_clob]
			if t0 ~= 0 then
				a0 = mem64[cd + sapphire.CT_CLOB_MASK]
				t1 = mem64[stack + frame.bad_r]
				a0 |= t1
				t1 = mem64[cd + sapphire.CT_OUT_MASK]
				t1 = ~t1
				a0 &= t1
				a1 = mem64[cd + sapphire.CT_FLAGS]
				a1 &= sapphire.CT_FLG_CLOB_FLAGS
				t1 = mem64[stack + frame.bad_f]
				a1 |= t1
				a2 = mem64[cd + sapphire.CT_ABI]
				invoke lift_gp_mask_for
				if r0 == 0 then
					goto .tbcr_ret
				end
				lifted = r0
			end

			// Build compact structured repair suggestion string
			invoke advise.sb_begin
			sb = r0
			if lifted ~= 0 then
				addr.near @a0, d_s_rep_clob
				invoke advise.sb_cstr
				a0 = lifted
				invoke advise.sb_cstr
			end
			t0 = mem64[stack + frame.bad_sm]
			if t0 ~= 0 then
				if lifted ~= 0 then
					addr.near @a0, d_s_semi
					invoke advise.sb_cstr
				end
				addr.near @a0, d_s_rep_smax
				invoke advise.sb_cstr
				a0 = mem64[ccc + CCC_PEAK_STACK]
				invoke advise.sb_u64
			end
			a0 = sb
			invoke advise.sb_end
			rep_s = r0

			// If --fix-contracts is enabled, push safe Tier-1 FixEdit(s) onto AdviseCtx
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			movi @t1, sapphire.ADVF_FIX_CONTRACTS
			t0 &= t1
			if t0 == 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			a0 = mem64[cd + sapphire.CT_MOD]
			a1 = mem64[state + sapphire.ST_ADV_FLAGS]
			invoke advise_fix.should_touch_mod
			if r0 == 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			// Refuse weakening contract-repair edits on exported or callback symbols
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_CALLBACK
			if t0 ~= 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			a0 = mem64[cd + sapphire.CT_MOD]
			a1 = mem64[cd + sapphire.CT_NAME]
			invoke advise_lint.is_exported_sym
			if r0 ~= 0 then
				r0 = rep_s
				goto .tbcr_ret
			end

			a0 = mem64[cd + sapphire.CT_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_SRC]
			if t0 == 0 then
				r0 = rep_s
				goto .tbcr_ret
			end
			mem64[stack + frame.src] = t0
			a0 = t0
			invoke sys.strlen
			mem64[stack + frame.slen] = r0

			// Advance to contract declaration line (1-based)
			t0 = 0
			mem64[stack + frame.pos] = t0
			mem64[stack + frame.found_clob] = t0
			mem64[stack + frame.found_sm] = t0
			mem64[stack + frame.end_line_off] = t0
			t0 = 1
			mem64[stack + frame.lnum] = t0

			.tbcr_line_lp:
			a0 = mem64[stack + frame.pos]
			a1 = mem64[stack + frame.slen]
			if a0 >=u a1 then
				goto .tbcr_scan_done
			end
			mem64[stack + frame.lstart] = a0
			t0 = mem64[stack + frame.src]
			while a0 <u a1 do
				t1:32 = mem8[t0 + a0]
				if t1:32 == 10 then
					break
				end
				a0 += 1
			end
			mem64[stack + frame.lend] = a0
			if a0 <u a1 then
				a0 += 1
			end
			mem64[stack + frame.pos] = a0

			t0 = mem64[stack + frame.lnum]
			t1 = mem64[cd + sapphire.CT_LINE]
			if t0 <=u t1 then
				t0 += 1
				mem64[stack + frame.lnum] = t0
				goto .tbcr_line_lp
			end

			// Skip leading whitespace on this line inside contract block
			a0 = mem64[stack + frame.lstart]
			a1 = mem64[stack + frame.lend]
			t0 = mem64[stack + frame.src]
			while a0 <u a1 do
				t1:32 = mem8[t0 + a0]
				if t1:32 == ' ' then
					a0 += 1
				elseif t1:32 == 9 then
					a0 += 1
				else
					break
				end
			end
			mem64[stack + frame.cstart] = a0

			// Check for `end`
			a2 = t0
			a2 += a0
			a3 = a1
			a3 -= a0
			if a3 >=u 3 then
				t1:32 = mem8[a2]
				if t1:32 == 'e' then
					t1:32 = mem8[a2 + 1]
					if t1:32 == 'n' then
						t1:32 = mem8[a2 + 2]
						if t1:32 == 'd' then
							if a3 == 3 then
								t1 = mem64[stack + frame.lstart]
								mem64[stack + frame.end_line_off] = t1
								goto .tbcr_scan_done
							end
							t1:32 = mem8[a2 + 3]
							if t1:32 <=u 32 then
								t1 = mem64[stack + frame.lstart]
								mem64[stack + frame.end_line_off] = t1
								goto .tbcr_scan_done
							end
						end
					end
				end
			end

			// Check for `clobbers` line when lifted != 0
			if lifted ~= 0 then
				t0 = mem64[stack + frame.found_clob]
				if t0 == 0 then
					a0 = mem64[stack + frame.src]
					t0 = mem64[stack + frame.cstart]
					a0 += t0
					addr.near @a1, d_s_kw_clob
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						t0 = mem64[stack + frame.cstart]
						t0 += 8
						a1 = mem64[stack + frame.lend]
						if t0 <u a1 then
							a2 = mem64[stack + frame.src]
							t1:32 = mem8[a2 + t0]
							if t1:32 <=u 32 then
								// Compute code end before trailing `//` comment or CR
								a0 = mem64[stack + frame.cstart]
								while a0 <u a1 do
									t1:32 = mem8[a2 + a0]
									if t1:32 == 13 then
										break
									end
									if t1:32 == '/' then
										t0 = a0
										t0 += 1
										if t0 <u a1 then
											t1:32 = mem8[a2 + t0]
											if t1:32 == '/' then
												break
											end
										end
									end
									a0 += 1
								end
								a3 = mem64[stack + frame.cstart]
								while a0 >u a3 do
									t0 = a0
									t0 -= 1
									t1:32 = mem8[a2 + t0]
									if t1:32 == ' ' then
										a0 = t0
									elseif t1:32 == 9 then
										a0 = t0
									else
										break
									end
								end
								mem64[stack + frame.fe + advise_fix.FE_END_OFF] = a0
								invoke advise.sb_begin
								sb = r0
								addr.near @a0, d_s_rep_clob2
								invoke advise.sb_cstr
								a0 = lifted
								invoke advise.sb_cstr
								a0 = sb
								invoke advise.sb_end
								mem64[stack + frame.fe + advise_fix.FE_REP_PTR] = r0
								a0 := r0
								invoke sys.strlen
								mem64[stack + frame.fe + advise_fix.FE_REP_LEN] = r0
								t0 = mem64[cd + sapphire.CT_FILE]
								mem64[stack + frame.fe + advise_fix.FE_FILE] = t0
								t0 = mem64[stack + frame.cstart]
								mem64[stack + frame.fe + advise_fix.FE_START_OFF] = t0
								t0 = 1
								mem64[stack + frame.fe + advise_fix.FE_TIER] = t0
								mem64[stack + frame.found_clob] = t0
								a0 = mem64[ccc + CCC_CTX]
								addr_stack @a1, frame.fe
								invoke advise_fix.push_edit
							end
						end
					end
				end
			end

			// Check for `stack_max` line when bad_sm != 0
			t0 = mem64[stack + frame.bad_sm]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.found_sm]
				if t0 == 0 then
					a0 = mem64[stack + frame.src]
					t0 = mem64[stack + frame.cstart]
					a0 += t0
					addr.near @a1, d_s_kw_smax
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						t0 = mem64[stack + frame.cstart]
						t0 += 9
						a1 = mem64[stack + frame.lend]
						if t0 <u a1 then
							a2 = mem64[stack + frame.src]
							t1:32 = mem8[a2 + t0]
							if t1:32 <=u 32 then
								a0 = mem64[stack + frame.cstart]
								while a0 <u a1 do
									t1:32 = mem8[a2 + a0]
									if t1:32 == 13 then
										break
									end
									if t1:32 == '/' then
										t0 = a0
										t0 += 1
										if t0 <u a1 then
											t1:32 = mem8[a2 + t0]
											if t1:32 == '/' then
												break
											end
										end
									end
									a0 += 1
								end
								a3 = mem64[stack + frame.cstart]
								while a0 >u a3 do
									t0 = a0
									t0 -= 1
									t1:32 = mem8[a2 + t0]
									if t1:32 == ' ' then
										a0 = t0
									elseif t1:32 == 9 then
										a0 = t0
									else
										break
									end
								end
								mem64[stack + frame.fe + advise_fix.FE_END_OFF] = a0
								invoke advise.sb_begin
								sb = r0
								addr.near @a0, d_s_rep_smax
								invoke advise.sb_cstr
								a0 = mem64[ccc + CCC_PEAK_STACK]
								invoke advise.sb_u64
								a0 = sb
								invoke advise.sb_end
								mem64[stack + frame.fe + advise_fix.FE_REP_PTR] = r0
								a0 := r0
								invoke sys.strlen
								mem64[stack + frame.fe + advise_fix.FE_REP_LEN] = r0
								t0 = mem64[cd + sapphire.CT_FILE]
								mem64[stack + frame.fe + advise_fix.FE_FILE] = t0
								t0 = mem64[stack + frame.cstart]
								mem64[stack + frame.fe + advise_fix.FE_START_OFF] = t0
								t0 = 1
								mem64[stack + frame.fe + advise_fix.FE_TIER] = t0
								mem64[stack + frame.found_sm] = t0
								a0 = mem64[ccc + CCC_CTX]
								addr_stack @a1, frame.fe
								invoke advise_fix.push_edit
							end
						end
					end
				end
			end

			t0 = mem64[stack + frame.lnum]
			t0 += 1
			mem64[stack + frame.lnum] = t0
			goto .tbcr_line_lp

			.tbcr_scan_done:
			// If contract omitted `clobbers` clause completely, insert before `end`
			if lifted ~= 0 then
				t0 = mem64[stack + frame.found_clob]
				if t0 == 0 then
					t1 = mem64[stack + frame.end_line_off]
					if t1 ~= 0 then
						invoke advise.sb_begin
						sb = r0
						a0 = 9
						invoke advise.sb_ch
						addr.near @a0, d_s_rep_clob2
						invoke advise.sb_cstr
						a0 = lifted
						invoke advise.sb_cstr
						a0 = 10
						invoke advise.sb_ch
						a0 = sb
						invoke advise.sb_end
						mem64[stack + frame.fe + advise_fix.FE_REP_PTR] = r0
						a0 := r0
						invoke sys.strlen
						mem64[stack + frame.fe + advise_fix.FE_REP_LEN] = r0
						t0 = mem64[cd + sapphire.CT_FILE]
						mem64[stack + frame.fe + advise_fix.FE_FILE] = t0
						t0 = mem64[stack + frame.end_line_off]
						mem64[stack + frame.fe + advise_fix.FE_START_OFF] = t0
						mem64[stack + frame.fe + advise_fix.FE_END_OFF] = t0
						t0 = 1
						mem64[stack + frame.fe + advise_fix.FE_TIER] = t0
						a0 = mem64[ccc + CCC_CTX]
						addr_stack @a1, frame.fe
						invoke advise_fix.push_edit
					end
				end
			end

			r0 = rep_s
			.tbcr_ret:
		end
		ret
	end

align 4
// cc_capture_query_state(arg0=ContractCheckCtx*) — snapshots converged state for `query state` or `scaffold contract`
cc_capture_query_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, qline @ abi.s1, qout @ abi.s2, best_slot @ abi.s3, best_line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gen: u64, st_idx: u64, st_len: u64, best_fid: u64), align 16
			ccc = a0
			qline = mem64[state + sapphire.ST_QUERY_LINE]
			qout = mem64[state + sapphire.ST_QUERY_OUT]
			if qout == 0 then
				goto .ccqs_ret
			end
			// Mode -1: contract inference summary snapshot
			t0 = -1
			if qline == t0 then
				t0 = 1
				mem64[qout + QSO_FOUND] = t0
				a0 = mem64[ccc + CCC_CD]
				a0 = mem64[a0 + sapphire.CT_MOD]
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_NAME]
				mem64[qout + QSO_MOD] = t0
				a0 = mem64[ccc + CCC_CD]
				t0 = mem64[a0 + sapphire.CT_NAME]
				mem64[qout + QSO_SYM] = t0
				t0 = mem64[ccc + CCC_ACT_REGS]
				mem64[qout + QSO_ACT_REGS] = t0
				t0 = mem64[ccc + CCC_ACT_VECS]
				mem64[qout + QSO_ACT_VECS] = t0
				t0 = mem64[ccc + CCC_ACT_FLAGS]
				mem64[qout + QSO_ACT_FLAGS] = t0
				t0 = mem64[ccc + CCC_PEAK_STACK]
				mem64[qout + QSO_PEAK_STACK] = t0
				t0 = mem64[ccc + CCC_ACT_NET]
				mem64[qout + QSO_ACT_NET] = t0
				t0 = mem64[ccc + CCC_SAW_RET]
				mem64[qout + QSO_SAW_RET] = t0
				t0 = mem64[ccc + CCC_ANY_UNPROV]
				mem64[qout + QSO_ANY_UNPROV] = t0
				t0 = mem64[ccc + CCC_UNPROV_RSN]
				mem64[qout + QSO_UNPROV_RSN] = t0
				goto .ccqs_ret
			end

			// Mode > 0: capture live CCC_CUR + CCC_CUR_CLOB at current statement `st` when root-file line <= qline
			a0 = mem64[ccc + CCC_ST]
			if a0 == 0 then
				goto .ccqs_ret
			end
			t0 = mem64[a0 + sapphire.SN_MOD]
			if t0 ~= 0 then
				goto .ccqs_ret
			end
			best_line = mem64[a0 + sapphire.SN_LINE]
			if best_line == 0 then
				goto .ccqs_ret
			end
			if best_line >u qline then
				goto .ccqs_ret
			end
			t1 = mem64[qout + QSO_LINE]
			if best_line <u t1 then
				goto .ccqs_ret
			end
			// If we already captured this exact line, keep the first (pre-expansion entry) state unless overwritten by a later fixed-point pass on the same stmt_idx
			if best_line == t1 then
				t0 = mem64[qout + QSO_FRAME_ID]
				t1 = mem64[ccc + CCC_CUR_IDX]
				if t0 ~= t1 then
					goto .ccqs_ret
				end
			end

			t0 = 1
			mem64[qout + QSO_FOUND] = t0
			mem64[qout + QSO_LINE] = best_line
			t0 = mem64[ccc + CCC_CUR_IDX]
			mem64[qout + QSO_FRAME_ID] = t0
			a0 = mem64[ccc + CCC_CD]
			a0 = mem64[a0 + sapphire.CT_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_NAME]
			mem64[qout + QSO_MOD] = t0
			a0 = mem64[ccc + CCC_CD]
			t0 = mem64[a0 + sapphire.CT_NAME]
			mem64[qout + QSO_SYM] = t0

			// Copy CCC_CUR (864 bytes)
			a0 = ccc
			a0 += CCC_CUR
			a1 = qout
			a1 += QSO_CSTATE
			a2 = advise.CS_SIZE
			while a2 ~= 0 do
				t0 = mem64[a0]
				mem64[a1] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end

			// Copy CCC_CUR_CLOB (512 bytes)
			a0 = mem64[ccc + CCC_CUR_CLOB]
			a1 = qout
			a1 += QSO_CLOBS
			a2 = 512
			while a2 ~= 0 do
				t0 = mem64[a0]
				mem64[a1] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end
			.ccqs_ret:
		end
		ret
	end

// check_contracts(arg0=AdviseCtx*)
// Deferred contract in src/ (calls uncontracted advise.*).
check_contracts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ccc @ abi.s0, cd @ abi.s1, cur_idx @ abi.s2, st @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx_buf: u8[CCC_SIZE], pcla: u8[120]), align 16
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
			a0 = 0
			invoke core.mod_ptr
			t0 = mem8[r0 + sapphire.MOD_FLAGS]
			t0 >>= 4
			if t0 == 0 then
				t0 = mem64[state + sapphire.ST_ABI]
			end
			mem64[ccc + CCC_PLATFORM] = t0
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

			// Calls and jumps already carry canonical symbol indices. Index the
			// full declaration set before --only filtering, including aliases.
			a0 = mem64[state + sapphire.ST_SYM_LEN]
			a0 <<= 3
			invoke sys.alloc
			mem64[ccc + CCC_BY_SYM] = r0
			sb = r0
			cd = mem64[ccc + CCC_CONTRACTS]
			cur_idx = mem64[ccc + CCC_CONTRACT_LEN]
			while cur_idx ~= 0 do
				a0 = mem64[cd + sapphire.CT_MOD]
				a1 = mem64[cd + sapphire.CT_NAME]
				invoke core.find_ordinary_sym
				if r0 >=s 0 then
					a0 := r0
					invoke core.resolve_alias_sym
					if r0 >=s 0 then
						t0 = mem64[sb + r0 * 8]
						if t0 == 0 then
							mem64[sb + r0 * 8] = cd
						end
					end
				end
				cd += sapphire.CT_SIZE
				cur_idx -= 1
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
			a0 = mem64[cd + sapphire.CT_ABI]
			invoke sapphire.abi_profile
			mem64[ccc + CCC_PROFILE] = r0

			// Abstract callback signature contracts have no body to verify
			t0 = mem64[cd + sapphire.CT_FLAGS]
			t0 &= sapphire.CT_FLG_CALLBACK
			if t0 ~= 0 then
				goto .cc_next
			end

			// Optional --only <sym[,sym...]> scope filter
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
				t1 = mem64[state + sapphire.ST_GC_ENABLED]
				if t1 ~= 0 then
					t1 = mem64[r0 + sapphire.SM_MOD]
					if t1 ~= 0 then
						goto .cc_next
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
				t0 = mem64[ccc + CCC_PLATFORM]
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
					t0 = mem64[ccc + CCC_PLATFORM]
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
				t0 = mem64[ccc + CCC_PLATFORM]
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
			a0 = ccc
			invoke cc_eval_and_report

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
d_xm_enter: byte "enter", 0
align 8
d_implicit_gp:
	qword d_xm_cqo - d_implicit_gp, 4, d_xm_cdq - d_implicit_gp, 4, d_xm_cwd - d_implicit_gp, 4
	qword d_xm_cbw - d_implicit_gp, 1, d_xm_cwde - d_implicit_gp, 1, d_xm_cdqe - d_implicit_gp, 1
	qword .lahf - d_implicit_gp, 1, .xlat - d_implicit_gp, 1, .xlatb - d_implicit_gp, 1
	qword .rdpkru - d_implicit_gp, 5, .rdpru - d_implicit_gp, 5
	qword .insb - d_implicit_gp, 128, .insw - d_implicit_gp, 128, .insd - d_implicit_gp, 128
	qword .outsb - d_implicit_gp, 64, .outsw - d_implicit_gp, 64, .outsd - d_implicit_gp, 64, 0
.lahf: byte "lahf", 0
.xlat: byte "xlat", 0
.xlatb: byte "xlatb", 0
.rdpkru: byte "rdpkru", 0
.rdpru: byte "rdpru", 0
.insb: byte "insb", 0
.insw: byte "insw", 0
.insd: byte "insd", 0
.outsb: byte "outsb", 0
.outsw: byte "outsw", 0
.outsd: byte "outsd", 0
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
d_s_ns_msg:    byte "Win64 call requires 32 bytes of caller-allocated shadow space.", 0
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
