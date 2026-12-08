// Kyogre Advisor — Machine-Checkable Routine Contract Verifier (portable assembly)

// ============================================================================
// Internal Parameter Records & Shared Context Layouts
// ============================================================================

// PrintContractLineArgs (56 bytes, module-private)
struct PrintContractLineArgs
    ctx:    u64
    status: u64
    mod:    u64
    sym:    u64
    file:   u64
    line:   u64
    detail: u64
end
assert PrintContractLineArgs.SIZE == 56
PCLA_CTX    = PrintContractLineArgs.ctx
PCLA_STATUS = PrintContractLineArgs.status
PCLA_MOD    = PrintContractLineArgs.mod
PCLA_SYM    = PrintContractLineArgs.sym
PCLA_FILE   = PrintContractLineArgs.file
PCLA_LINE   = PrintContractLineArgs.line
PCLA_DETAIL = PrintContractLineArgs.detail
PCLA_SIZE   = PrintContractLineArgs.SIZE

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

// ContractCheckCtx (1248 bytes, stack-allocated in check_contracts)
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
    _pad:           u64         // 16-byte stack frame alignment padding
end
assert ContractCheckCtx.SIZE == 1248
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
CCC_SIZE           = ContractCheckCtx.SIZE

// Step helper return codes
CC_ACT_PROP = 0                 // propagate cur state
CC_ACT_RET  = 1                 // do_ret then propagate
CC_ACT_TAIL = 2                 // tail_call (CCC_TAIL_CALLEE) then maybe do_ret, propagate
CC_ACT_JT   = 3                 // try_jumptable then next wl item
CC_ACT_WL   = 4                 // next wl item without propagate
CC_ACT_NEXT = 5                 // not handled by this helper, continue to next

AO_SIZE_2   = 2 * a64_enc.AO_SIZE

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
    stack_max 160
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
    inputs    abi.arg0, abi.arg1
    clobbers  abi.volatile_gp, flags
    stack_max 160
    stack_net 0
end

contract cc_apply_call_effects
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract cc_do_ret
    inputs    abi.arg0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract cc_propagate
    inputs    abi.arg0
    clobbers  abi.volatile_gp, flags
    stack_max 224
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
    inputs    abi.arg0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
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
    stack_max 1536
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
            ct_arr = mem64[state + kyogre.ST_CONTRACTS]
            ct_len = mem64[state + kyogre.ST_CONTRACT_LEN]
            r0 = 0
            if ct_arr ~= 0 then
                idx = 0
                while idx <s ct_len do
                    t0 = kyogre.CT_SIZE
                    t1 = idx
                    t1 *= t0
                    t1 += ct_arr
                    t0 = mem64[t1 + kyogre.CT_MOD]
                    if t0 == mod_idx then
                        mem64[stack + frame.cur_ct] = t1
                        a0 = mem64[t1 + kyogre.CT_NAME]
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
            t1 = kyogre.CT_SIZE
            ct = t0
            ct *= t1
            ct += ct_arr
            t0 = mem64[ct + kyogre.CT_MOD]
            if t0 == mod then
                p1 = mem64[ct + kyogre.CT_NAME]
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
            ign_arr = mem64[state + kyogre.ST_ADV_IGNORES]
            ign_len = mem64[state + kyogre.ST_ADV_IGNORE_LEN]
            if ign_arr == 0 then
                r0 = 0
                goto .faa_done
            end
            idx = 0
            while idx <s ign_len do
                t0 = kyogre.AI_IGN_SIZE
                rec = idx
                rec *= t0
                rec += ign_arr
                t0 = mem64[rec + kyogre.AI_IGN_LINE]
                t1 = mem64[stack + frame.line]
                if t0 == t1 then
                    a0 = mem64[rec + kyogre.AI_IGN_FILE]
                    a1 = mem64[stack + frame.file]
                    invoke sys.streq
                    if r0 ~= 0 then
                        txt = mem64[rec + kyogre.AI_IGN_TEXT]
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
            file = mem64[t0 + kyogre.SN_FILE]
            line = mem64[t0 + kyogre.SN_LINE]
            if file == 0 then
                r0 = 0
                goto .tsr_done
            end
            a0 = mem64[state + kyogre.ST_ADV_IGNORES]
            if a0 == 0 then
                r0 = 0
                goto .tsr_done
            end
            mem64[stack + frame.arr] = a0
            a1 = mem64[state + kyogre.ST_ADV_IGNORE_LEN]
            mem64[stack + frame.cnt] = a1
            idx = 0
            while idx >=s 0 do
                t0 = mem64[stack + frame.cnt]
                if idx >=s t0 then
                    break
                end
                a2 = idx
                t0 = kyogre.AI_IGN_SIZE
                a2 *= t0
                t1 = mem64[stack + frame.arr]
                a2 += t1
                t0 = mem64[a2 + kyogre.AI_IGN_LINE]
                if t0 == line then
                    txt = mem64[a2 + kyogre.AI_IGN_TEXT]
                    a0 = mem64[a2 + kyogre.AI_IGN_FILE]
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
            t0 = mem64[t0 + kyogre.CT_FLAGS]
            t0 &= kyogre.CT_FLG_RAW_ENTRY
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
            mem64[ccc + CCC_CUR + advise.CS_NSLOTS] = t0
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
            arr = mem64[state + kyogre.ST_CB_FIELDS]
            if arr == 0 then
                movi @a0, 512 * kyogre.CBF_SIZE
                invoke sys.alloc
                arr = r0
                mem64[state + kyogre.ST_CB_FIELDS] = arr
            end
            t0 = mem64[state + kyogre.ST_CB_FIELD_LEN]
            if t0 >=s 512 then
                goto .mrc_done
            end
            t1 = kyogre.CBF_SIZE
            a4 = t0
            a4 *= t1
            a4 += arr
            t1 = mem64[stack + frame.mod_idx]
            mem64[a4 + kyogre.CBF_MOD] = t1
            t1 = mem64[stack + frame.sname]
            mem64[a4 + kyogre.CBF_SNAME] = t1
            t1 = mem64[stack + frame.fname]
            mem64[a4 + kyogre.CBF_FNAME] = t1
            t1 = mem64[stack + frame.off]
            mem64[a4 + kyogre.CBF_OFF] = t1
            t1 = mem64[stack + frame.file]
            mem64[a4 + kyogre.CBF_FILE] = t1
            t1 = mem64[stack + frame.line]
            mem64[a4 + kyogre.CBF_LINE] = t1
            mem64[a4 + kyogre.CBF_TEXT] = cb_txt
            t0 += 1
            mem64[state + kyogre.ST_CB_FIELD_LEN] = t0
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
        a2 = mem64[fn_ct + kyogre.CT_IN_MASK]
        a3 = mem64[cb_ct + kyogre.CT_IN_MASK]
        a3 = ~a3
        a2 &= a3
        if a2 ~= 0 then
            goto .csc_no
        end
        a2 = mem64[fn_ct + kyogre.CT_IN_VEC]
        a3 = mem64[cb_ct + kyogre.CT_IN_VEC]
        a3 = ~a3
        a2 &= a3
        if a2 ~= 0 then
            goto .csc_no
        end
        // 2. Outputs: (cb.out & ~fn.out) == 0
        a2 = mem64[fn_ct + kyogre.CT_OUT_MASK]
        a3 = mem64[cb_ct + kyogre.CT_OUT_MASK]
        t0 = a2
        t0 = ~t0
        t0 &= a3
        if t0 ~= 0 then
            goto .csc_no
        end
        a4 = mem64[fn_ct + kyogre.CT_OUT_VEC]
        a5 = mem64[cb_ct + kyogre.CT_OUT_VEC]
        t0 = a4
        t0 = ~t0
        t0 &= a5
        if t0 ~= 0 then
            goto .csc_no
        end
        // 3. Clobbers+outputs: ((fn.out|fn.clob) & ~(cb.out|cb.clob)) == 0
        t0 = mem64[fn_ct + kyogre.CT_CLOB_MASK]
        t0 |= a2
        t1 = mem64[cb_ct + kyogre.CT_CLOB_MASK]
        t1 |= a3
        t1 = ~t1
        t0 &= t1
        if t0 ~= 0 then
            goto .csc_no
        end
        t0 = mem64[fn_ct + kyogre.CT_CLOB_VEC]
        t0 |= a4
        t1 = mem64[cb_ct + kyogre.CT_CLOB_VEC]
        t1 |= a5
        t1 = ~t1
        t0 &= t1
        if t0 ~= 0 then
            goto .csc_no
        end
        t0 = mem64[fn_ct + kyogre.CT_FLAGS]
        t1 = mem64[cb_ct + kyogre.CT_FLAGS]
        a2 = t0
        a2 &= kyogre.CT_FLG_CLOB_FLAGS
        if a2 ~= 0 then
            a3 = t1
            a3 &= kyogre.CT_FLG_CLOB_FLAGS
            if a3 == 0 then
                goto .csc_no
            end
        end
        // 4. stack_max & stack_net
        a3 = t1
        a3 &= kyogre.CT_FLG_HAS_SMAX
        if a3 ~= 0 then
            a2 = t0
            a2 &= kyogre.CT_FLG_HAS_SMAX
            if a2 == 0 then
                goto .csc_no
            end
            a4 = mem64[fn_ct + kyogre.CT_STACK_MAX]
            a5 = mem64[cb_ct + kyogre.CT_STACK_MAX]
            if a4 >u a5 then
                goto .csc_no
            end
        end
        a3 = t1
        a3 &= kyogre.CT_FLG_HAS_SNET
        if a3 ~= 0 then
            a2 = t0
            a2 &= kyogre.CT_FLG_HAS_SNET
            if a2 == 0 then
                goto .csc_no
            end
            a4 = mem64[fn_ct + kyogre.CT_STACK_NET]
            a5 = mem64[cb_ct + kyogre.CT_STACK_NET]
            if a4 ~= a5 then
                goto .csc_no
            end
        end
        // 5. noreturn
        a3 = t1
        a3 &= kyogre.CT_FLG_NORETURN
        if a3 ~= 0 then
            a2 = t0
            a2 &= kyogre.CT_FLG_NORETURN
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
            arr = mem64[state + kyogre.ST_CB_FIELDS]
            len = mem64[state + kyogre.ST_CB_FIELD_LEN]
            r0 = 0
            if arr ~= 0 then
                idx = 0
                while idx <s len do
                    t0 = kyogre.CBF_SIZE
                    t1 = idx
                    t1 *= t0
                    t1 += arr
                    t0 = mem64[t1 + kyogre.CBF_MOD]
                    if t0 == mod_idx then
                        mem64[stack + frame.rec] = t1
                        a0 = mem64[t1 + kyogre.CBF_FNAME]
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
            t0 = mem64[state + kyogre.ST_CB_FIELD_LEN]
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
                    t0 = mem64[cur + kyogre.EX_KIND]
                    match t0
                    when kyogre.EXPR_QUAL then
                        a0 = mem64[stmt + kyogre.SN_MOD]
                        a1 = mem64[cur + kyogre.EX_A]
                        invoke core.find_mod_in_scope
                        if r0 >=s 0 then
                            a0 := r0
                            a1 = mem64[cur + kyogre.EX_B]
                            invoke lookup_cb_field
                        else
                            a0 = mem64[cur + kyogre.EX_A]
                            a1 = mem64[cur + kyogre.EX_B]
                            invoke sys.str_join_dot
                            a1 = r0
                            a0 = mem64[stmt + kyogre.SN_MOD]
                            invoke lookup_cb_field
                        end
                        if r0 ~= 0 then
                            goto .fcfe_done
                        end
                    when kyogre.EXPR_SYM then
                        a0 = mem64[stmt + kyogre.SN_MOD]
                        a1 = mem64[cur + kyogre.EX_B]
                        invoke lookup_cb_field
                        if r0 ~= 0 then
                            goto .fcfe_done
                        end
                    when kyogre.EXPR_BINARY then
                        t1 = mem64[cur + kyogre.EX_OP]
                        if t1 == '+' then
                            // Push EX_B first so EX_A is popped and visited first
                            if top <s 31 then
                                t0 = mem64[cur + kyogre.EX_B]
                                mem64[stk_base + top * 8] = t0
                                top += 1
                                t0 = mem64[cur + kyogre.EX_A]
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
            a0 = mem64[cbf + kyogre.CBF_TEXT]
            a1 = mem64[cbf + kyogre.CBF_MOD]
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
        nslots = mem64[cst + advise.CS_NSLOTS]
        slots = cst
        slots += advise.CS_SLOTS
        idx = 0
        while idx <s nslots do
            off = idx
            off <<= 4
            t0 = mem64[slots + off]
            if t0 == foff then
                nslots -= 1
                mem64[cst + advise.CS_NSLOTS] = nslots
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
// cstate_save_slot(arg0=ContractState*, arg1=frame_off, arg2=reg_num)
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
            invoke cstate_invalidate_slot
            if rnum <s 0 then
                goto .css_done
            end
            if rnum >=s 100 then
                cnt = rnum
                cnt -= 100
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
                if rnum >=s 32 then
                    goto .css_done
                end
                cnt = rnum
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
            t0 = mem64[cst + advise.CS_NSLOTS]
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
            mem64[cst + advise.CS_NSLOTS] = t0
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
        nslots = mem64[cst + advise.CS_NSLOTS]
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
                        cnt -= 100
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
// cstate_copy(arg0=dst, arg1=src) — copies advise.CS_SIZE (864 = 27 * 32) bytes
cstate_copy:
    do
        let dst @ abi.arg0, src @ abi.arg1, rem @ abi.arg2, t0 @ abi.t0
        rem = advise.CS_SIZE
        while rem ~= 0 do
            t0 = mem64[src]
            mem64[dst] = t0
            t0 = mem64[src + 8]
            mem64[dst + 8] = t0
            t0 = mem64[src + 16]
            mem64[dst + 16] = t0
            t0 = mem64[src + 24]
            mem64[dst + 24] = t0
            src += 32
            dst += 32
            rem -= 32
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
        let cnt @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
        let cst @ abi.s0, ins @ abi.s1, nops @ abi.s2, idx @ abi.s3, acc @ abi.s4
        assert_distinct cnt, t0
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            cst = a0
            ins = a1
            nops = mem64[ins + a64_enc.AI_NOPS]
            idx = 1             // destination operand 0 is not read for ordinary forms
            acc = 0
            while idx <s nops do
                t0 = a64_enc.AO_SIZE
                t1 = idx
                t1 *= t0
                t1 += ins
                t1 += a64_enc.AI_OPS
                t0 = mem64[t1 + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_REG then
                    t0 = mem64[t1 + a64_enc.AO_A]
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
                end
                idx += 1
            end
            r0 = acc
        end
        ret
    end

align 4
// check_unsp_x86_reads(arg0=state, arg1=Insn*) -> ret0=unspecified GPRs read
// Deferred contract in src/ (calls uncontracted advise.x86_reg_bit)
check_unsp_x86_reads:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let cst @ abi.s0, ins @ abi.s1, nops @ abi.s2, idx @ abi.s3, acc @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op_ptr: u64), align 16
            cst = a0
            ins = a1
            nops = mem64[ins + x86_enc.XI_NOPS]
            // xor r32/r64, same_r32/r64 is a zero-idiom (does not read prior register value)
            if nops == 2 then
                a0 = mem64[ins + x86_enc.XI_MNEM]
                addr.near @a1, advise.d_xm_xor
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = ins
                    t0 += x86_enc.XI_OPS
                    t1 = t0
                    t1 += x86_enc.XO_SIZE
                    a0 = mem64[t0 + x86_enc.XO_KIND]
                    a1 = mem64[t1 + x86_enc.XO_KIND]
                    if a0 == x86_enc.XOP_REG then
                        if a1 == x86_enc.XOP_REG then
                            a0 = mem64[t0 + x86_enc.XO_RCLS]
                            a1 = mem64[t1 + x86_enc.XO_RCLS]
                            if a0 == a1 then
                                t0 = mem64[t0 + x86_enc.XO_RNUM]
                                t1 = mem64[t1 + x86_enc.XO_RNUM]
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
            idx = 1
            acc = 0
            while idx <s nops do
                t0 = x86_enc.XO_SIZE
                t1 = idx
                t1 *= t0
                t1 += ins
                t1 += x86_enc.XI_OPS
                t0 = mem64[t1 + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    a0 = mem64[t1 + x86_enc.XO_RCLS]
                    a1 = mem64[t1 + x86_enc.XO_RNUM]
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
                    a0 = mem64[t1 + x86_enc.XO_IDX_CLS]
                    if a0 ~= 0 then
                        a1 = mem64[t1 + x86_enc.XO_IDX_NUM]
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
            t0 = mem64[ct + kyogre.CT_IN_MASK]
            t1 = mem64[cst + advise.CS_VAL_GP]
            t1 = ~t1
            miss_gp = t0
            miss_gp &= t1

            t0 = mem64[ct + kyogre.CT_IN_VEC]
            t1 = mem64[cst + advise.CS_VAL_VEC]
            t1 = ~t1
            miss_vec = t0
            miss_vec &= t1

            a1 = mem64[ct + kyogre.CT_CLOB_MASK]
            t0 = mem64[ct + kyogre.CT_OUT_MASK]
            t0 = ~t0
            a1 &= t0
            a2 = mem64[ct + kyogre.CT_CLOB_VEC]
            t0 = mem64[ct + kyogre.CT_OUT_VEC]
            t0 = ~t0
            a2 &= t0
            a0 = cst
            invoke cstate_clobber

            a0 = cst
            a1 = mem64[ct + kyogre.CT_OUT_MASK]
            a2 = mem64[ct + kyogre.CT_OUT_VEC]
            invoke cstate_define

            a0 = cst
            a1 = mem64[ct + kyogre.CT_OUT_MASK]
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
            // Union MREGS, MVECS, MFLAGS
            t0 = mem64[dst + advise.CS_MREGS]
            t1 = mem64[src + advise.CS_MREGS]
            a2 = t0
            a2 |= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_MREGS] = a2
                changed = 1
            end
            t0 = mem64[dst + advise.CS_MVECS]
            t1 = mem64[src + advise.CS_MVECS]
            a2 = t0
            a2 |= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_MVECS] = a2
                changed = 1
            end
            t0 = mem64[dst + advise.CS_MFLAGS]
            t1 = mem64[src + advise.CS_MFLAGS]
            a2 = t0
            a2 |= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_MFLAGS] = a2
                changed = 1
            end
            // Intersect VAL_GP, PRES_GP, VAL_VEC, PRES_VEC
            t0 = mem64[dst + advise.CS_VAL_GP]
            t1 = mem64[src + advise.CS_VAL_GP]
            a2 = t0
            a2 &= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_VAL_GP] = a2
                changed = 1
            end
            t0 = mem64[dst + advise.CS_PRES_GP]
            t1 = mem64[src + advise.CS_PRES_GP]
            a2 = t0
            a2 &= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_PRES_GP] = a2
                changed = 1
            end
            t0 = mem64[dst + advise.CS_VAL_VEC]
            t1 = mem64[src + advise.CS_VAL_VEC]
            a2 = t0
            a2 &= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_VAL_VEC] = a2
                changed = 1
            end
            t0 = mem64[dst + advise.CS_PRES_VEC]
            t1 = mem64[src + advise.CS_PRES_VEC]
            a2 = t0
            a2 &= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_PRES_VEC] = a2
                changed = 1
            end
            // Union UNSP_GP, UNSP_VEC
            t0 = mem64[dst + advise.CS_UNSP_GP]
            t1 = mem64[src + advise.CS_UNSP_GP]
            a2 = t0
            a2 |= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_UNSP_GP] = a2
                changed = 1
            end
            t0 = mem64[dst + advise.CS_UNSP_VEC]
            t1 = mem64[src + advise.CS_UNSP_VEC]
            a2 = t0
            a2 |= t1
            if a2 ~= t0 then
                mem64[dst + advise.CS_UNSP_VEC] = a2
                changed = 1
            end
            // Intersect dst->slots with src->slots
            old_ns = mem64[dst + advise.CS_NSLOTS]
            t0 = mem64[src + advise.CS_NSLOTS]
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
            mem64[dst + advise.CS_NSLOTS] = out_ns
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
        let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
        let args @ abi.s0, ctx @ abi.s1, status @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            args = a0
            ctx = mem64[args + PCLA_CTX]
            status = mem64[args + PCLA_STATUS]
            addr.near @t0, s_st_prov
            if status == t0 then
                t1 = mem64[ctx + advise.AC_CT_PROVEN]
                t1 += 1
                mem64[ctx + advise.AC_CT_PROVEN] = t1
            else
                addr.near @t0, s_st_viol
                if status == t0 then
                    t1 = mem64[ctx + advise.AC_CT_VIOL]
                    t1 += 1
                    mem64[ctx + advise.AC_CT_VIOL] = t1
                else
                    addr.near @t0, s_st_unpr
                    if status == t0 then
                        t1 = mem64[ctx + advise.AC_CT_UNPROV]
                        t1 += 1
                        mem64[ctx + advise.AC_CT_UNPROV] = t1
                    end
                end
            end
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_CONTRACTS
            if t0 == 0 then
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

d_s_ct_hdr: byte "# Kyogre Contract Verification\n", 0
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
            t0 = mem64[r0 + kyogre.SM_KIND]
            if t0 ~= 0 then
                r0 = 2
                goto .vcs_done
            end
            a1 = mem64[r0 + kyogre.SM_NAME]
            a0 = mem64[r0 + kyogre.SM_MOD]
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
                t0 = mem64[r0 + kyogre.SM_KIND]
                if t0 ~= 0 then
                    r0 = 2
                    goto .vdi_done
                end
                a1 = mem64[r0 + kyogre.SM_NAME]
                a0 = mem64[r0 + kyogre.SM_MOD]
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
            arr = mem64[state + kyogre.ST_CB_FIELDS]
            t0 = mem64[state + kyogre.ST_CB_FIELD_LEN]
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
                    t0 = kyogre.CBF_SIZE
                    t1 = idx
                    t1 *= t0
                    t1 += arr
                    t0 = mem64[t1 + kyogre.CBF_MOD]
                    if t0 == mod_idx then
                        t0 = mem64[t1 + kyogre.CBF_OFF]
                        if t0 == off then
                            mem64[stack + frame.rec] = t1
                            a0 = mem64[t1 + kyogre.CBF_SNAME]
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
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf1: u8[128], buf2: u8[128], pcla: u8[56], pfa: u8[72], stmt_len: u64, smod: u64, sname: u64, boff: u64, chk_cnt: u64, dst: u64, esz: u64, items: u64, icnt: u64, iidx: u64, cb_ct: u64, rep_mod: u64, rep_sym: u64), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_STMT_LEN]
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
                t0 = mem64[st + kyogre.SN_KIND]
                if t0 == kyogre.STMT_LABEL then
                    a0 = mem64[st + kyogre.SN_FILE]
                    a1 = mem64[st + kyogre.SN_LINE]
                    addr.near @a2, d_s_adv_vt_kw
                    a3 = 13
                    invoke find_adv_annot_at
                    if r0 == 0 then
                        goto .ccv_nx
                    end
                    a0 := r0
                    a1 = mem64[st + kyogre.SN_MOD]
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
                        t0 = mem64[r0 + kyogre.SN_KIND]
                        if t0 ~= kyogre.STMT_DATA then
                            goto .ccv_vt_rep
                        end
                        mem64[stack + frame.dst] = r0
                        t0 = mem64[r0 + kyogre.SN_ARG1]
                        mem64[stack + frame.esz] = t0
                        t0 = mem64[r0 + kyogre.SN_ARG2]
                        mem64[stack + frame.items] = t0
                        t0 = mem64[r0 + kyogre.SN_ARG3]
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
                                t1 = kyogre.DI_SIZE
                                t0 *= t1
                                t1 = mem64[stack + frame.items]
                                t0 += t1
                                t1 = mem64[t0 + kyogre.DI_KIND]
                                if t1 ~= 0 then
                                    if status ~= 1 then
                                        status = 2
                                    end
                                else
                                    a0 = mem64[stack + frame.dst]
                                    a1 = mem64[t0 + kyogre.DI_PTR]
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
                    a0 = mem64[st + kyogre.SN_ARG1]
                    invoke core.sym_ptr
                    t0 = mem64[r0 + kyogre.SM_NAME]
                    mem64[stack + frame.rep_sym] = t0
                    a0 = mem64[st + kyogre.SN_MOD]
                    invoke core.mod_ptr
                    t0 = mem64[r0 + kyogre.MOD_NAME]
                    mem64[stack + frame.rep_mod] = t0
                    goto .ccv_emit
                elseif t0 == kyogre.STMT_DATA then
                    a0 = mem64[st + kyogre.SN_FILE]
                    a1 = mem64[st + kyogre.SN_LINE]
                    addr.near @a2, d_s_adv_cb_kw
                    a3 = 15
                    invoke find_adv_annot_at
                    if r0 == 0 then
                        goto .ccv_nx
                    end
                    a0 := r0
                    a1 = mem64[st + kyogre.SN_MOD]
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
                    t0 = mem64[st + kyogre.SN_ARG2]
                    mem64[stack + frame.items] = t0
                    t0 = mem64[st + kyogre.SN_ARG3]
                    mem64[stack + frame.icnt] = t0
                    status = 0
                    cur = 0
                    .wlp_8:
                        t0 = mem64[stack + frame.icnt]
                        if cur >=s t0 then
                            goto .ccv_cd_rep
                        end
                        t0 = kyogre.DI_SIZE
                        t1 = cur
                        t1 *= t0
                        t0 = mem64[stack + frame.items]
                        t1 += t0
                        t0 = mem64[t1 + kyogre.DI_KIND]
                        if t0 ~= 0 then
                            if status ~= 1 then
                                status = 2
                            end
                        else
                            a0 = st
                            a1 = mem64[t1 + kyogre.DI_PTR]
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
                    a0 = mem64[st + kyogre.SN_MOD]
                    invoke core.mod_ptr
                    t0 = mem64[r0 + kyogre.MOD_NAME]
                    mem64[stack + frame.rep_mod] = t0
                    addr.near @t0, d_s_cb_data_nm
                    mem64[stack + frame.rep_sym] = t0
                .ccv_emit:
                    // Emit print_contract_line & finding according to status (0=ok, 1=viol, 2=unp)
                    mem64[stack + frame.pcla + PCLA_CTX] = ctx
                    t0 = mem64[stack + frame.rep_mod]
                    mem64[stack + frame.pcla + PCLA_MOD] = t0
                    t0 = mem64[stack + frame.rep_sym]
                    mem64[stack + frame.pcla + PCLA_SYM] = t0
                    t0 = mem64[st + kyogre.SN_FILE]
                    mem64[stack + frame.pcla + PCLA_FILE] = t0
                    t0 = mem64[st + kyogre.SN_LINE]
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
                            t0 = mem64[st + kyogre.SN_FILE]
                            mem64[stack + frame.pfa + PFA_FILE] = t0
                            t0 = mem64[st + kyogre.SN_LINE]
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
                            t0 = mem64[st + kyogre.SN_FILE]
                            mem64[stack + frame.pfa + PFA_FILE] = t0
                            t0 = mem64[st + kyogre.SN_LINE]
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
        let ccc @ abi.s0, tgt @ abi.s1, first_v @ abi.s2, chg @ abi.s3
        assert_distinct t0, r1
        assert_distinct t1, r1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ccc = a0
            tgt = a1
            t0 = advise.CS_SIZE
            a0 = tgt
            a0 *= t0
            t1 = mem64[ccc + CCC_STATES]
            a0 += t1
            t0 = mem64[a0 + advise.CS_VISITED]
            t1 = mem64[ccc + CCC_CUR + advise.CS_VISITED]
            if t0 ~= t1 then
                first_v = 1
            else
                first_v = 0
            end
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
            // Merge CCC_CUR_CLOB (masked by CCC_CUR.CS_UNSP_GP) into CCC_CLOB_STATES[tgt]
            a2 = tgt
            a2 <<= 9
            t0 = mem64[ccc + CCC_CLOB_STATES]
            a2 += t0
            a3 = mem64[ccc + CCC_CUR_CLOB]
            a4 = mem64[ccc + CCC_CUR + advise.CS_UNSP_GP]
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
                if first_v ~= 0 then
                    mem64[a2] = a0
                    mem64[a2 + 8] = a1
                else
                    if a0 ~= 0 then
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
            if chg ~= 0 then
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
//   mode 4 = direct tail call (val_err=1, skips HAS_SNET, checks CLOB_FLAGS & sdepth<0)
cc_apply_call_effects:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ccc @ abi.s0, ct @ abi.s1, mode @ abi.s2, flg @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ccc = a0
            ct = a1
            mode = a2
            a0 = ccc
            a0 += CCC_CUR
            a1 = ct
            invoke apply_callee_state
            r0 |= r1
            if r0 ~= 0 then
                t1 = mem64[ccc + CCC_VAL_ERR]
                if t1 == 0 then
                    if mode == 4 then
                        t0 = 1
                    else
                        t0 = 2
                    end
                    mem64[ccc + CCC_VAL_ERR] = t0
                end
            end
            // Update CCC_CUR_CLOB for callee clobbers (st, callee_name) and outputs (0, 0)
            a0 = mem64[ct + kyogre.CT_CLOB_MASK]
            a1 = mem64[ct + kyogre.CT_OUT_MASK]
            t0 = a1
            t0 = ~t0
            a0 &= t0
            a2 = mem64[ccc + CCC_CUR_CLOB]
            a3 = mem64[ccc + CCC_ST]
            a4 = mem64[ct + kyogre.CT_NAME]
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
            t0 = mem64[ct + kyogre.CT_OUT_MASK]
            t1 = mem64[ct + kyogre.CT_CLOB_MASK]
            t0 |= t1
            t1 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
            t1 |= t0
            mem64[ccc + CCC_CUR + advise.CS_MREGS] = t1

            t0 = mem64[ct + kyogre.CT_OUT_VEC]
            t1 = mem64[ct + kyogre.CT_CLOB_VEC]
            t0 |= t1
            t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
            t1 |= t0
            mem64[ccc + CCC_CUR + advise.CS_MVECS] = t1

            flg = mem64[ct + kyogre.CT_FLAGS]
            // CLOB_FLAGS checked for modes 0, 1, 4 (not mech modes 2, 3)
            if mode ~= 2 then
                if mode ~= 3 then
                    t0 = flg
                    t0 &= kyogre.CT_FLG_CLOB_FLAGS
                    if t0 ~= 0 then
                        t1 = 1
                        mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t1
                    end
                end
            end
            // HAS_SMAX
            t0 = flg
            t0 &= kyogre.CT_FLG_HAS_SMAX
            if t0 ~= 0 then
                t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                // Modes 0, 1, 4 skip smax if sdepth < 0 (except raw_entry clamps negative sdepth to 0!)
                if mode ~= 2 then
                    if mode ~= 3 then
                        if t0 <s 0 then
                            t1 = mem64[ccc + CCC_CD]
                            t1 = mem64[t1 + kyogre.CT_FLAGS]
                            t1 &= kyogre.CT_FLG_RAW_ENTRY
                            if t1 == 0 then
                                goto .cace_snet
                            end
                            t0 = 0
                        end
                    end
                end
                t1 = mem64[ct + kyogre.CT_STACK_MAX]
                t0 += t1
                if mode == 1 then
                    t0 += 8
                elseif mode == 3 then
                    t0 += 8
                end
                t1 = mem64[ccc + CCC_PEAK_STACK]
                if t0 >u t1 then
                    mem64[ccc + CCC_PEAK_STACK] = t0
                end
            end
        .cace_snet:
            // HAS_SNET (all modes except tail mode 4)
            if mode ~= 4 then
                t0 = flg
                t0 &= kyogre.CT_FLG_HAS_SNET
                if t0 ~= 0 then
                    t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                    t1 = mem64[ct + kyogre.CT_STACK_NET]
                    t0 += t1
                    mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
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
        t0 = mem64[cd + kyogre.CT_OUT_MASK]
        t1 = mem64[ccc + CCC_CUR + advise.CS_VAL_GP]
        t1 = ~t1
        t0 &= t1
        a2 = mem64[cd + kyogre.CT_OUT_VEC]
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

        t0 = mem64[cd + kyogre.CT_FLAGS]
        t0 &= kyogre.CT_FLG_NORETURN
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
        ret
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
                t0 = mem64[t0 + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_RAW_ENTRY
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
                t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                t0 |= 1
                mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
                t0 = mem64[ccc + CCC_CD]
                t0 = mem64[t0 + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_NORETURN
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
                mc = mem64[st + kyogre.SN_MECH_CALL]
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
                mc = mem64[st + kyogre.SN_MECH_CALL]
                if mc ~= 0 then
                    goto .cac_mech
                end
                a0 = mem64[st + kyogre.SN_FILE]
                a1 = mem64[st + kyogre.SN_LINE]
                a2 = mem64[st + kyogre.SN_MOD]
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
                t0 = mem64[t1 + a64_enc.AO_KIND]
                if t0 ~= a64_enc.AOP_IMM then
                    goto .cac_uncon
                end
                a0 = st
                a1 = mem64[t1 + a64_enc.AO_E]
                invoke advise.resolve_expr_to_label_sym
                if r0 <s 0 then
                    goto .cac_uncon
                end
                a0 := r0
                invoke core.sym_ptr
                a2 = mem64[r0 + kyogre.SM_NAME]
                a1 = mem64[r0 + kyogre.SM_MOD]
                a0 = ccc
                invoke cc_find_contract_for_sym
                if r0 == 0 then
                    goto .cac_uncon
                end
            .cac_bl_have_ct:
                mc = r0
                a0 = ccc
                a1 = mc
                a2 = 0
                invoke cc_apply_call_effects
                t0 = mem64[mc + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_NORETURN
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
                t0 = mem64[t1 + a64_enc.AO_KIND]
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
                    t0 = mem64[r0 + kyogre.SM_KIND]
                    if t0 == 0 then
                        a2 = mem64[r0 + kyogre.SM_NAME]
                        a1 = mem64[r0 + kyogre.SM_MOD]
                        a0 = ccc
                        invoke cc_find_contract_for_sym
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
            t1 = mem64[t0 + a64_enc.AO_KIND]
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
            a0 := r0
            invoke core.sym_ptr
            a2 = mem64[r0 + kyogre.SM_NAME]
            a1 = mem64[r0 + kyogre.SM_MOD]
            a0 = ccc
            invoke cc_find_contract_for_sym
            if r0 == 0 then
                goto .cac_uncon
            end
            mnem = r0           // reuse mnem for callee ct
            a0 = ccc
            a1 = mnem
            a2 = 2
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
                t0 = mem64[mnem + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_NORETURN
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
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off: u64, mmode: u64, s0_off: u64, s1_off: u64, r0v: u64, r1v: u64, step: u64, rcls: u64, rest: u64, tmp: u64), align 16
            ccc = a0
            st = mem64[ccc + CCC_ST]
            mnem = mem64[ccc + CCC_MNEM]
            ops = mem64[ccc + CCC_OPS]

            // 1. stp
            a0 = mnem
            addr.near @a1, advise.m_stp
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_NOPS]
                if t0 ~= 3 then
                    r0 = CC_ACT_NEXT
                    goto .cam_done
                end
                t1 = ops
                t1 += AO_SIZE_2
                t0 = mem64[t1 + a64_enc.AO_KIND]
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
                t0 = mem64[t1 + a64_enc.AO_A]
                mem64[stack + frame.mmode] = t0
                t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                if t0 == a64_enc.AMEM_PRE then
                    t1 -= r0
                    mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                    r0 = 0
                end
                t1 -= r0        // slot0_off = eff_depth - off
                mem64[stack + frame.s0_off] = t1
                // Decode r0v, r1v, step (8 or 16)
                t0 = -1
                mem64[stack + frame.r0v] = t0
                mem64[stack + frame.r1v] = t0
                t0 = 8
                mem64[stack + frame.step] = t0
                t0 = mem64[ops + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_REG then
                    t0 = mem64[ops + a64_enc.AO_A]
                    t1 = mem64[ops + a64_enc.AO_B]
                    match t0
                    when a64_enc.RCLS_X then
                        if t1 <s 31 then
                            mem64[stack + frame.r0v] = t1
                        end
                    when a64_enc.RCLS_D then
                        t1 += 100
                        mem64[stack + frame.r0v] = t1
                    when a64_enc.RCLS_Q then
                        t1 += 100
                        mem64[stack + frame.r0v] = t1
                        t0 = 16
                        mem64[stack + frame.step] = t0
                    end
                end
                reg_k = ops
                reg_k += a64_enc.AO_SIZE
                t0 = mem64[reg_k + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_REG then
                    t0 = mem64[reg_k + a64_enc.AO_A]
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
                        t1 += 100
                        mem64[stack + frame.r1v] = t1
                        t0 = 16
                        mem64[stack + frame.step] = t0
                    end
                end
                a0 = ccc
                a0 += CCC_CUR
                a1 = mem64[stack + frame.s0_off]
                a2 = mem64[stack + frame.r0v]
                invoke cstate_save_slot
                a0 = ccc
                a0 += CCC_CUR
                a1 = mem64[stack + frame.s0_off]
                t0 = mem64[stack + frame.step]
                a1 -= t0
                a2 = mem64[stack + frame.r1v]
                invoke cstate_save_slot
                t0 = mem64[stack + frame.mmode]
                if t0 == a64_enc.AMEM_POST then
                    t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                    t0 = mem64[stack + frame.off]
                    t1 -= t0
                    mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                end
                r0 = CC_ACT_PROP
                goto .cam_done
            end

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
                t0 = mem64[t1 + a64_enc.AO_KIND]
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
                t0 = mem64[t1 + a64_enc.AO_A]
                mem64[stack + frame.mmode] = t0
                t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                if t0 == a64_enc.AMEM_PRE then
                    t1 -= r0
                    mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                    r0 = 0
                elseif t0 == a64_enc.AMEM_POST then
                    r0 = 0
                end
                t1 -= r0        // base_slot_off
                mem64[stack + frame.s0_off] = t1
                t0 = 8
                t1 = mem64[ops + a64_enc.AO_KIND]
                if t1 == a64_enc.AOP_REG then
                    t1 = mem64[ops + a64_enc.AO_A]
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
                    t0 = mem64[t1 + a64_enc.AO_KIND]
                    if t0 == a64_enc.AOP_REG then
                        t0 = mem64[t1 + a64_enc.AO_A]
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
                            a2 += 100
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
                    t1 -= t0
                    mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                end
                r0 = CC_ACT_PROP
                goto .cam_done
            end

            // 3. str / strb / strh / stur
            a0 = mnem
            addr.near @a1, advise.m_str
            invoke sys.streq
            if r0 ~= 0 then
                goto .cam_is_str
            end
            a0 = mnem
            addr.near @a1, advise.m_strb
            invoke sys.streq
            if r0 ~= 0 then
                goto .cam_is_str
            end
            a0 = mnem
            addr.near @a1, advise.m_strh
            invoke sys.streq
            if r0 ~= 0 then
                goto .cam_is_str
            end
            a0 = mnem
            addr.near @a1, advise.m_stur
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
                t0 = mem64[reg_k + a64_enc.AO_KIND]
                if t0 ~= a64_enc.AOP_MEM then
                    r0 = CC_ACT_NEXT
                    goto .cam_done
                end
                t0 = mem64[reg_k + a64_enc.AO_B]
                if t0 == 31 then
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
                    t0 = mem64[reg_k + a64_enc.AO_A]
                    mem64[stack + frame.mmode] = t0
                    t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                    if t0 == a64_enc.AMEM_PRE then
                        t1 -= r0
                        mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                        r0 = 0
                    end
                    t1 -= r0
                    mem64[stack + frame.s0_off] = t1
                    a0 = mnem
                    addr.near @a1, advise.m_str
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[ops + a64_enc.AO_KIND]
                        if t0 == a64_enc.AOP_REG then
                            t0 = mem64[ops + a64_enc.AO_A]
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
                                a2 += 100
                                invoke cstate_save_slot
                                goto .cam_str_post
                            end
                        end
                    end
                    a0 = ccc
                    a0 += CCC_CUR
                    a1 = mem64[stack + frame.s0_off]
                    invoke cstate_invalidate_slot
                .cam_str_post:
                    t0 = mem64[stack + frame.mmode]
                    if t0 == a64_enc.AMEM_POST then
                        t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                        t0 = mem64[stack + frame.off]
                        t1 -= t0
                        mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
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
                        t0 = mem64[ops + a64_enc.AO_KIND]
                        if t0 == a64_enc.AOP_REG then
                            t0 = mem64[ops + a64_enc.AO_A]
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
                t0 = mem64[reg_k + a64_enc.AO_A]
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
                end
                r0 = CC_ACT_PROP
                goto .cam_done
            end

            // 4. ldr / ldrb / ldrh / ldrsw / ldur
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
                t0 = mem64[reg_k + a64_enc.AO_KIND]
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
                t0 = mem64[ops + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_REG then
                    t0 = mem64[ops + a64_enc.AO_A]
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
                    t0 = mem64[reg_k + a64_enc.AO_A]
                    mem64[stack + frame.mmode] = t0
                    t1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                    if t0 == a64_enc.AMEM_PRE then
                        t1 -= r0
                        mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                        r0 = 0
                    elseif t0 == a64_enc.AMEM_POST then
                        r0 = 0
                    end
                    t1 -= r0
                    mem64[stack + frame.s0_off] = t1
                    a0 = mnem
                    addr.near @a1, advise.m_ldr
                    invoke sys.streq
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
                                    goto .cam_ldr_rv
                                end
                                if t1 == a64_enc.RCLS_Q then
                                .cam_ldr_rv:
                                    a0 = ccc
                                    a0 += CCC_CUR
                                    a1 = mem64[stack + frame.s0_off]
                                    a2 = t0
                                    a2 += 100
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
                        t1 -= t0
                        mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                    end
                else
                    t1 = mem64[reg_k + a64_enc.AO_A]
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
                    end
                end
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

            // 5. ld1 / st1
            a0 = mnem
            addr.near @a1, d_cm_ld1
            invoke sys.streq
            if r0 ~= 0 then
                goto .cam_ldst1
            end
            a0 = mnem
            addr.near @a1, d_cm_st1
            invoke sys.streq
            if r0 ~= 0 then
            .cam_ldst1:
                t0 = mem64[ccc + CCC_NOPS]
                if t0 ~= 2 then
                    r0 = CC_ACT_NEXT
                    goto .cam_done
                end
                t0 = mem64[ops + a64_enc.AO_KIND]
                if t0 ~= a64_enc.AOP_VLIST then
                    r0 = CC_ACT_NEXT
                    goto .cam_done
                end
                a0 = mnem
                addr.near @a1, d_cm_ld1
                invoke sys.streq
                if r0 ~= 0 then
                    a1 = mem64[ops + a64_enc.AO_A]      // first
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
                t0 = mem64[reg_k + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_MEM then
                    t0 = mem64[reg_k + a64_enc.AO_A]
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
            t0 = mem64[ops + a64_enc.AO_KIND]
            if t0 ~= a64_enc.AOP_REG then
                r0 = CC_ACT_NEXT
                goto .cam_done
            end
            t0 = mem64[ops + a64_enc.AO_A]
            if t0 ~= a64_enc.RCLS_SP then
                r0 = CC_ACT_NEXT
                goto .cam_done
            end
            t1 = ops
            t1 += a64_enc.AO_SIZE
            t0 = mem64[t1 + a64_enc.AO_KIND]
            if t0 ~= a64_enc.AOP_REG then
                goto .cam_dynsp
            end
            t0 = mem64[t1 + a64_enc.AO_A]
            if t0 ~= a64_enc.RCLS_SP then
                // Allow `add/sub sp, x0..x30, #imm` with explicit `// advise:stack-reset [N]` in raw_entry/naked
                if t0 == a64_enc.RCLS_X then
                    t0 = mem64[t1 + a64_enc.AO_B]
                    if t0 <s 31 then
                        t1 = ops
                        t1 += AO_SIZE_2
                        t0 = mem64[t1 + a64_enc.AO_KIND]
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
            t0 = mem64[t1 + a64_enc.AO_KIND]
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
            if r0 ~= 0 then
                t1 += t0
            else
                t1 -= t0
            end
            mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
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

            // Flag-setting AArch64 instructions
            addr.near @ptr, d_ca_flg_tbl
            .wlp_9:
                a1 = mem64[ptr]
                if a1 == 0 then
                    goto .cag_nodst
                end
                ptr += 8
                a0 = mnem
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
                    goto .cag_nodst
                end
                goto .wlp_9

        .cag_nodst:
            addr.near @ptr, d_ca_nodst_tbl
            .wlp_10:
                a1 = mem64[ptr]
                if a1 == 0 then
                    goto .cag_do_dst
                end
                ptr += 8
                a0 = mnem
                invoke sys.streq
                if r0 ~= 0 then
                    goto .cag_pair
                end
                goto .wlp_10

        .cag_do_dst:
            t0 = mem64[ccc + CCC_NOPS]
            if t0 == 0 then
                goto .cag_pair
            end
            t0 = mem64[ops + a64_enc.AO_KIND]
            if t0 ~= a64_enc.AOP_REG then
                goto .cag_pair
            end
            t0 = mem64[ops + a64_enc.AO_A]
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
                        t0 = mem64[t1 + a64_enc.AO_KIND]
                        if t0 == a64_enc.AOP_REG then
                            t0 = mem64[t1 + a64_enc.AO_A]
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
                            t0 = mem64[ptr + a64_enc.AO_KIND]
                            if t0 == a64_enc.AOP_REG then
                                t0 = mem64[ptr + a64_enc.AO_A]
                                if t0 == a64_enc.RCLS_X then
                                    t0 = mem64[ptr + a64_enc.AO_B]
                                    t1 = mem64[stack + frame.dst_reg]
                                    if t0 == t1 then
                                        ptr += a64_enc.AO_SIZE
                                        t0 = mem64[ptr + a64_enc.AO_KIND]
                                        if t0 == a64_enc.AOP_IMM then
                                            a1 = mem64[ptr + a64_enc.AO_E]
                                            t0 = mem64[a1 + kyogre.EX_KIND]
                                            if t0 == kyogre.EXPR_RELOC then
                                                t1 = mem64[a1 + kyogre.EX_OP]
                                                if t1 == kyogre.RELOC_OP_LO12 then
                                                    a1 = mem64[a1 + kyogre.EX_A]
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
                                            elseif t0 == kyogre.EXPR_BINARY then
                                                t1 = mem64[a1 + kyogre.EX_OP]
                                                if t1 == kyogre.TOK_AMP then
                                                    a1 = mem64[a1 + kyogre.EX_A]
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
                    t0 = mem64[ptr + a64_enc.AO_KIND]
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
                    t0 = mem64[ptr + a64_enc.AO_KIND]
                    if t0 == a64_enc.AOP_REG then
                        t0 = mem64[ptr + a64_enc.AO_A]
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
            // Non-SP stp/ldp/ldnp pre/post base update & 2nd loaded reg
            a0 = mnem
            addr.near @a1, advise.m_stp
            invoke sys.streq
            if r0 ~= 0 then
                goto .cag_pc_wb
            end
            a0 = mnem
            addr.near @a1, advise.m_ldp
            invoke sys.streq
            if r0 ~= 0 then
                goto .cag_pc_ld
            end
            a0 = mnem
            addr.near @a1, d_cm_ldnp
            invoke sys.streq
            if r0 == 0 then
                goto .cag_done
            end
        .cag_pc_ld:
            t0 = mem64[ccc + CCC_NOPS]
            if t0 >=s 2 then
                ptr = ops
                ptr += a64_enc.AO_SIZE
                t0 = mem64[ptr + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_REG then
                    t0 = mem64[ptr + a64_enc.AO_A]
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
                t0 = mem64[ptr + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_MEM then
                    t0 = mem64[ptr + a64_enc.AO_A]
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
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, mc @ abi.s3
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
                t0 = mem64[t0 + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_RAW_ENTRY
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
                t0 = mem64[t0 + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_RAW_ENTRY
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
                t0 = mem64[ccc + CCC_CD]
                t0 = mem64[t0 + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_NORETURN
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
                mc = mem64[st + kyogre.SN_MECH_CALL]
                if mc ~= 0 then
                    goto .cxc_mech_call
                end
                t0 = mem64[ccc + CCC_NOPS]
                if t0 ~= 1 then
                    goto .cxc_call_indir
                end
                t1 = mem64[ccc + CCC_OPS]
                t0 = mem64[t1 + x86_enc.XO_KIND]
                if t0 ~= x86_enc.XOP_IMM then
                    goto .cxc_call_indir
                end
                a0 = st
                a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
                invoke advise.resolve_expr_to_label_sym
                if r0 <s 0 then
                    goto .cxc_uncon
                end
                a0 := r0
                invoke core.sym_ptr
                a2 = mem64[r0 + kyogre.SM_NAME]
                a1 = mem64[r0 + kyogre.SM_MOD]
                a0 = ccc
                invoke cc_find_contract_for_sym
                if r0 == 0 then
                    goto .cxc_uncon
                end
                goto .cxc_call_have_ct
            .cxc_call_indir:
                a0 = mem64[st + kyogre.SN_FILE]
                a1 = mem64[st + kyogre.SN_LINE]
                a2 = mem64[st + kyogre.SN_MOD]
                invoke find_call_contract_at
                if r0 == 0 then
                    goto .cxc_indir
                end
            .cxc_call_have_ct:
                mc = r0
                a0 = ccc
                a1 = mc
                a2 = 1          // x86 call (+8 smax)
                invoke cc_apply_call_effects
                t0 = mem64[mc + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_NORETURN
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
                mc = mem64[st + kyogre.SN_MECH_CALL]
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
                t0 = mem64[t1 + x86_enc.XO_KIND]
                if t0 ~= x86_enc.XOP_IMM then
                    r0 = CC_ACT_JT
                    goto .cxc_done
                end
                a0 = st
                a1 = mem64[t1 + x86_enc.XO_BASE_CLS]
                invoke advise.resolve_expr_to_label_sym
                if r0 <s 0 then
                    goto .cxc_unres
                end
                mc = r0         // tsid
                t0 = mem64[ccc + CCC_SYM_IDX]
                if mc ~= t0 then
                    a0 = mc
                    invoke core.sym_ptr
                    t0 = mem64[r0 + kyogre.SM_KIND]
                    if t0 == 0 then
                        a2 = mem64[r0 + kyogre.SM_NAME]
                        a1 = mem64[r0 + kyogre.SM_MOD]
                        a0 = ccc
                        invoke cc_find_contract_for_sym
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

            // 5. j<cc>
            t0 = mem8[mnem]
            if t0 == 'j' then
                a0 = mnem
                a0 += 1
                invoke advise.x86_cc_read_flags
                if r0 ~= 0 then
                    t0 = mem64[ccc + CCC_NOPS]
                    if t0 ~= 1 then
                        goto .cxc_unres
                    end
                    t1 = mem64[ccc + CCC_OPS]
                    t0 = mem64[t1 + x86_enc.XO_KIND]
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
            a0 := r0
            invoke core.sym_ptr
            a2 = mem64[r0 + kyogre.SM_NAME]
            a1 = mem64[r0 + kyogre.SM_MOD]
            a0 = ccc
            invoke cc_find_contract_for_sym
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
                a2 = 2          // mech tail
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
                t0 = mem64[mnem + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_NORETURN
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
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, op1 @ abi.s4
        assert_distinct cnt, t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_xmm: u64, tmp: u64), align 16
            ccc = a0
            st = mem64[ccc + CCC_ST]
            mnem = mem64[ccc + CCC_MNEM]
            ops = mem64[ccc + CCC_OPS]

            // 1. push
            a0 = mnem
            addr.near @a1, advise.xm_push
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_NOPS]
                if t0 ~= 1 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                t0 += 8
                mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
                t1 = mem64[ops + x86_enc.XO_KIND]
                if t1 == x86_enc.XOP_REG then
                    t1 = mem64[ops + x86_enc.XO_RCLS]
                    if t1 == x86_enc.XR_GP64 then
                        a2 = mem64[ops + x86_enc.XO_RNUM]
                        if a2 ~= 4 then
                            a0 = ccc
                            a0 += CCC_CUR
                            a1 = t0
                            invoke cstate_save_slot
                        end
                    end
                end
                r0 = CC_ACT_PROP
                goto .cxm_done
            end

            // 2. pop
            a0 = mnem
            addr.near @a1, advise.xm_pop
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_NOPS]
                if t0 ~= 1 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = mem64[ops + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t0 = mem64[ops + x86_enc.XO_RCLS]
                    if t0 == x86_enc.XR_GP64 then
                        cnt = mem64[ops + x86_enc.XO_RNUM]
                        if cnt == 4 then
                            goto .cxm_dynsp
                        end
                        mem64[stack + frame.tmp] = cnt
                        a0 = ccc
                        a0 += CCC_CUR
                        a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                        a2 = cnt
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
                            a0 = ccc
                            a0 += CCC_CUR
                            a1 = t0
                            a2 = 0
                            invoke cstate_define
                        end
                    end
                end
                t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                t0 -= 8
                mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
                r0 = CC_ACT_PROP
                goto .cxm_done
            end

            // 2b. pushfq/pushf/pushfd/pushfw and popfq/popf/popfd/popfw (0-operand flags stack ops)
            t0 = mem64[ccc + CCC_NOPS]
            if t0 == 0 then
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
                            t0 = mem64[st + kyogre.SN_BITS]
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
                                t0 = mem64[st + kyogre.SN_BITS]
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
                        // pushf*: sdepth += delta, invalidate any saved slot overlapping [old_sd, new_sd), preserve CS_MFLAGS
                        a1 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                        a2 = a1
                        a2 += cnt
                        mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = a2
                        a0 = ccc
                        a0 += CCC_CUR
                        t0 = mem64[a0 + advise.CS_NSLOTS]
                        cnt = 0
                        while cnt <s t0 do
                            op1 = cnt
                            op1 <<= 4
                            op1 += a0
                            op1 += advise.CS_SLOTS
                            t1 = mem64[op1]             // slot_off (covers [slot_off - 8, slot_off))
                            if t1 >s a1 then
                                t1 -= 8
                                if t1 <s a2 then
                                    t0 -= 1
                                    mem64[a0 + advise.CS_NSLOTS] = t0
                                    t1 = t0
                                    t1 <<= 4
                                    t1 += a0
                                    t1 += advise.CS_SLOTS
                                    mem64[stack + frame.tmp] = cnt
                                    cnt = mem64[t1]
                                    mem64[op1] = cnt
                                    cnt = mem64[t1 + 8]
                                    mem64[op1 + 8] = cnt
                                    cnt = mem64[stack + frame.tmp]
                                    continue
                                end
                            end
                            cnt += 1
                        end
                    else
                        // popf*: sdepth -= delta, clobbers flags
                        t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                        t0 -= cnt
                        mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t0
                        t0 = 1
                        mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
                    end
                    r0 = CC_ACT_PROP
                    goto .cxm_done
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
                t0 = mem64[ops + x86_enc.XO_KIND]
                if t0 ~= x86_enc.XOP_REG then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = mem64[ops + x86_enc.XO_RCLS]
                if t0 ~= x86_enc.XR_GP64 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = mem64[ops + x86_enc.XO_RNUM]
                if t0 ~= 4 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = 1
                mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
                op1 = ops
                op1 += x86_enc.XO_SIZE
                t0 = mem64[op1 + x86_enc.XO_KIND]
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
                if r0 ~= 0 then
                    t1 += t0
                else
                    t1 -= t0
                end
                mem64[ccc + CCC_CUR + advise.CS_SDEPTH] = t1
                r0 = CC_ACT_PROP
                goto .cxm_done
            end

            // 4. Special instructions: movsb, stosb, cpuid, xgetbv, div/idiv/1-op mul, xchg
            a0 = mnem
            addr.near @a1, d_xm_movsb
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                t0 |= (1 << 6) | (1 << 7)
                t1 = mem64[ccc + CCC_INS]
                t1 = mem64[t1 + x86_enc.XI_REP]
                if t1 ~= 0 then
                    t0 |= 1 << 1
                end
                mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
                r0 = CC_ACT_PROP
                goto .cxm_done
            end
            a0 = mnem
            addr.near @a1, d_xm_stosb
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                t0 |= 1 << 7
                t1 = mem64[ccc + CCC_INS]
                t1 = mem64[t1 + x86_enc.XI_REP]
                if t1 ~= 0 then
                    t0 |= 1 << 1
                end
                mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
                r0 = CC_ACT_PROP
                goto .cxm_done
            end
            a0 = mnem
            addr.near @a1, d_xm_cpuid
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                t0 |= 15
                mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
                r0 = CC_ACT_PROP
                goto .cxm_done
            end
            a0 = mnem
            addr.near @a1, d_xm_xgetbv
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                t0 |= 1
                t0 |= 4
                mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
                r0 = CC_ACT_PROP
                goto .cxm_done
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
                    r0 = CC_ACT_PROP
                    goto .cxm_done
                end
            end
            a0 = mnem
            addr.near @a1, d_xm_xchg
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[ccc + CCC_NOPS]
                if t0 ~= 2 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = mem64[ops + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    a0 = mem64[ops + x86_enc.XO_RCLS]
                    a1 = mem64[ops + x86_enc.XO_RNUM]
                    invoke advise.x86_reg_bit
                    t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                    t0 |= r0
                    mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
                end
                op1 = ops
                op1 += x86_enc.XO_SIZE
                t0 = mem64[op1 + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    a0 = mem64[op1 + x86_enc.XO_RCLS]
                    a1 = mem64[op1 + x86_enc.XO_RNUM]
                    invoke advise.x86_reg_bit
                    t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                    t0 |= r0
                    mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
                end
                r0 = CC_ACT_PROP
                goto .cxm_done
            end

            // 5. mov / movdqu / movdqa / movups / movaps (callback store check + rsp spill/restore)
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
            a0 = mnem
            addr.near @a1, d_xm_movdqu
            invoke sys.streq
            if r0 ~= 0 then
                goto .cxm_mr_go
            end
            a0 = mnem
            addr.near @a1, d_xm_movdqa
            invoke sys.streq
            if r0 ~= 0 then
                goto .cxm_mr_go
            end
            a0 = mnem
            addr.near @a1, d_xm_movups
            invoke sys.streq
            if r0 ~= 0 then
                goto .cxm_mr_go
            end
            a0 = mnem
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
            t0 = mem64[ops + x86_enc.XO_KIND]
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
                            t0 = mem64[op1 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_REG then
                                t0 = mem64[op1 + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_GP64 then
                                    t1 = mem64[op1 + x86_enc.XO_RNUM]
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
                // Check [rsp + disp] spill
                t0 = mem64[ops + x86_enc.XO_BASE_CLS]
                if t0 ~= x86_enc.XR_GP64 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = mem64[ops + x86_enc.XO_BASE_NUM]
                if t0 ~= 4 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
                t0 = mem64[ops + x86_enc.XO_IDX_CLS]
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
                t0 = mem64[op1 + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t0 = mem64[stack + frame.is_xmm]
                    t1 = mem64[op1 + x86_enc.XO_RCLS]
                    if t0 == 0 then
                        if t1 == x86_enc.XR_GP64 then
                            a2 = mem64[op1 + x86_enc.XO_RNUM]
                            a0 = ccc
                            a0 += CCC_CUR
                            invoke cstate_save_slot
                            r0 = CC_ACT_PROP
                            goto .cxm_done
                        end
                    else
                        if t1 == x86_enc.XR_XMM then
                            a2 = mem64[op1 + x86_enc.XO_RNUM]
                            a2 += 100
                            a0 = ccc
                            a0 += CCC_CUR
                            invoke cstate_save_slot
                            r0 = CC_ACT_PROP
                            goto .cxm_done
                        end
                    end
                end
                a0 = ccc
                a0 += CCC_CUR
                invoke cstate_invalidate_slot
                r0 = CC_ACT_PROP
                goto .cxm_done
            end
            // Load from [rsp + disp]
            if t0 ~= x86_enc.XOP_REG then
                r0 = CC_ACT_NEXT
                goto .cxm_done
            end
            t0 = mem64[stack + frame.is_xmm]
            t1 = mem64[ops + x86_enc.XO_RCLS]
            if t0 == 0 then
                if t1 ~= x86_enc.XR_GP64 then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
            else
                if t1 ~= x86_enc.XR_XMM then
                    r0 = CC_ACT_NEXT
                    goto .cxm_done
                end
            end
            t0 = mem64[op1 + x86_enc.XO_KIND]
            if t0 ~= x86_enc.XOP_MEM then
                r0 = CC_ACT_NEXT
                goto .cxm_done
            end
            t0 = mem64[op1 + x86_enc.XO_BASE_CLS]
            if t0 ~= x86_enc.XR_GP64 then
                r0 = CC_ACT_NEXT
                goto .cxm_done
            end
            t0 = mem64[op1 + x86_enc.XO_BASE_NUM]
            if t0 ~= 4 then
                r0 = CC_ACT_NEXT
                goto .cxm_done
            end
            t0 = mem64[op1 + x86_enc.XO_IDX_CLS]
            if t0 ~= 0 then
                r0 = CC_ACT_NEXT
                goto .cxm_done
            end
            t0 = mem64[ops + x86_enc.XO_RNUM]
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
                a2 += 100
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
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, cnt @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ccc @ abi.s0, st @ abi.s1, mnem @ abi.s2, ops @ abi.s3, ptr @ abi.s4
        assert_distinct cnt, t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ccc = a0
            st = mem64[ccc + CCC_ST]
            mnem = mem64[ccc + CCC_MNEM]
            ops = mem64[ccc + CCC_OPS]

            // Detect SIMD (mnem[0] == 'v' or any op is XMM/YMM)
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
                t0 = mem64[t1 + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t0 = mem64[t1 + x86_enc.XO_RCLS]
                    if t0 == x86_enc.XR_XMM then
                        goto .cxg_simd
                    end
                    if t0 == x86_enc.XR_YMM then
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
            t0 = mem64[ops + x86_enc.XO_KIND]
            if t0 ~= x86_enc.XOP_REG then
                goto .cxg_done
            end
            a0 = mem64[ops + x86_enc.XO_RCLS]
            a1 = mem64[ops + x86_enc.XO_RNUM]
            if a0 == x86_enc.XR_XMM then
                goto .cxg_s_mv
            end
            if a0 == x86_enc.XR_YMM then
            .cxg_s_mv:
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
                goto .cxg_done
            end
            invoke advise.x86_reg_bit
            t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
            t0 |= r0
            mem64[ccc + CCC_CUR + advise.CS_MREGS] = t0
            a1 = r0
            a2 = 0
            a0 = ccc
            a0 += CCC_CUR
            invoke cstate_define
            goto .cxg_done

        .cxg_gp:
            // writes_flags unless mov/movzx/movsx/movsxd/lea/nop/bswap/cmov*/set*
            a0 = mnem
            addr.near @a1, advise.xm_cmov
            invoke advise.str_has_prefix
            if r0 ~= 0 then
                goto .cxg_gp_dst
            end
            a0 = mnem
            addr.near @a1, advise.xm_set
            invoke advise.str_has_prefix
            if r0 ~= 0 then
                goto .cxg_gp_dst
            end
            addr.near @ptr, d_cx_noflg_tbl
            .wlp_11:
                a1 = mem64[ptr]
                if a1 == 0 then
                    t0 = 1
                    mem64[ccc + CCC_CUR + advise.CS_MFLAGS] = t0
                    goto .cxg_gp_dst
                end
                ptr += 8
                a0 = mnem
                invoke sys.streq
                if r0 ~= 0 then
                    goto .cxg_gp_dst
                end
                goto .wlp_11

        .cxg_gp_dst:
            addr.near @ptr, d_cx_nodst_tbl
            .wlp_12:
                a1 = mem64[ptr]
                if a1 == 0 then
                    goto .cxg_do_dst
                end
                ptr += 8
                a0 = mnem
                invoke sys.streq
                if r0 ~= 0 then
                    goto .cxg_done
                end
                goto .wlp_12

        .cxg_do_dst:
            t0 = mem64[ccc + CCC_NOPS]
            if t0 == 0 then
                goto .cxg_done
            end
            t0 = mem64[ops + x86_enc.XO_KIND]
            if t0 ~= x86_enc.XOP_REG then
                goto .cxg_done
            end
            a0 = mem64[ops + x86_enc.XO_RCLS]
            a1 = mem64[ops + x86_enc.XO_RNUM]
            invoke advise.x86_reg_bit
            if r0 == 1 << 4 then
                // Allow 64-bit `mov rsp, r64(!=rsp)/m64` and `lea rsp, [non-rsp]` with `// advise:stack-reset [N]`
                t0 = mem64[ccc + CCC_NOPS]
                if t0 == 2 then
                    t0 = mem64[ops + x86_enc.XO_RCLS]
                    if t0 == x86_enc.XR_GP64 then
                        ptr = ops
                        ptr += x86_enc.XO_SIZE
                        a0 = mnem
                        addr.near @a1, advise.m_mov
                        invoke sys.streq
                        if r0 ~= 0 then
                            t0 = mem64[ptr + x86_enc.XO_KIND]
                            t1 = 0
                            if t0 == x86_enc.XOP_MEM then
                                t1 = 1
                            elseif t0 == x86_enc.XOP_REG then
                                t0 = mem64[ptr + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_GP64 then
                                    t0 = mem64[ptr + x86_enc.XO_RNUM]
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
                                t0 = mem64[ptr + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_MEM then
                                    t1 = 1
                                    t0 = mem64[ptr + x86_enc.XO_BASE_CLS]
                                    if t0 == x86_enc.XR_GP64 then
                                        t0 = mem64[ptr + x86_enc.XO_BASE_NUM]
                                        if t0 == 4 then
                                            t1 = 0
                                        end
                                    end
                                    t0 = mem64[ptr + x86_enc.XO_IDX_CLS]
                                    if t0 == x86_enc.XR_GP64 then
                                        t0 = mem64[ptr + x86_enc.XO_IDX_NUM]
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
            invoke cstate_define

            // Update CS_REG_SYM[dst] for lea r,[sym], mov r,sym/0/r2, xor r,r; else clear
            t0 = mem64[ops + x86_enc.XO_RNUM]
            t1 = ccc
            t1 += CCC_CUR + advise.CS_REG_SYM
            a0 = 0
            mem64[t1 + t0 * 8] = a0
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
                t0 = mem64[ptr + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_MEM then
                    t0 = mem64[ptr + x86_enc.XO_BASE_CLS]
                    if t0 == 0 then
                        t0 = mem64[ptr + x86_enc.XO_IDX_CLS]
                        if t0 == 0 then
                            a0 = st
                            a1 = mem64[ptr + x86_enc.XO_DISP]
                            invoke advise.resolve_expr_to_label_sym
                            if r0 >=s 0 then
                                r0 += 2
                                t0 = mem64[ops + x86_enc.XO_RNUM]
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
                t0 = mem64[ptr + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t0 = mem64[ptr + x86_enc.XO_RCLS]
                    if t0 == x86_enc.XR_GP64 then
                        t0 = mem64[ptr + x86_enc.XO_RNUM]
                        t1 = ccc
                        t1 += CCC_CUR + advise.CS_REG_SYM
                        a0 = mem64[t1 + t0 * 8]
                        t0 = mem64[ops + x86_enc.XO_RNUM]
                        mem64[t1 + t0 * 8] = a0
                    end
                elseif t0 == x86_enc.XOP_IMM then
                    a0 = st
                    a1 = mem64[ptr + x86_enc.XO_BASE_CLS]
                    invoke advise.resolve_expr_to_label_sym
                    if r0 >=s 0 then
                        r0 += 2
                        t0 = mem64[ops + x86_enc.XO_RNUM]
                        t1 = ccc
                        t1 += CCC_CUR + advise.CS_REG_SYM
                        mem64[t1 + t0 * 8] = r0
                    else
                        a0 = st
                        a1 = mem64[ptr + x86_enc.XO_BASE_CLS]
                        invoke advise.eval_pure_i64
                        if r1 ~= 0 then
                            if r0 == 0 then
                                t0 = mem64[ops + x86_enc.XO_RNUM]
                                t1 = ccc
                                t1 += CCC_CUR + advise.CS_REG_SYM
                                a0 = 1
                                mem64[t1 + t0 * 8] = a0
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
                t0 = mem64[ptr + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t0 = mem64[ops + x86_enc.XO_RNUM]
                    t1 = mem64[ptr + x86_enc.XO_RNUM]
                    if t0 == t1 then
                        t1 = ccc
                        t1 += CCC_CUR + advise.CS_REG_SYM
                        a0 = 1
                        mem64[t1 + t0 * 8] = a0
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
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf1: u8[128], buf2: u8[128], tbl_si: u64, entry_reg: u64, total: u64, dst: u64, icnt: u64, regp: u64), align 16
            ccc = a0
            st = mem64[ccc + CCC_ST]
            t0 = 0
            mem64[ccc + CCC_FALLS_THRU] = t0
            a0 = mem64[st + kyogre.SN_FILE]
            a1 = mem64[st + kyogre.SN_LINE]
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
            a1 = mem64[st + kyogre.SN_MOD]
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
            t0 = mem64[r0 + kyogre.SM_KIND]
            if t0 ~= 0 then
                goto .cjt_bad
            end
            t0 = mem64[r0 + kyogre.SM_ADDR_DEF]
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
            t0 = mem64[r0 + kyogre.SN_SRC_REG]
            if t0 >=s 0 then
                a0 = t0
                invoke core.reg_ptr
                mem64[stack + frame.regp] = r0
                t0 = mem64[r0 + kyogre.RG_HAS_ATTRS]
                if t0 ~= 0 then
                    t1 = mem64[r0 + kyogre.RG_ATTRS]
                    t1 &= kyogre.REG_ATTR_WRITE
                    if t1 ~= 0 then
                        goto .cjt_bad
                    end
                end
                t0 = mem64[stack + frame.regp]
                a0 = mem64[t0 + kyogre.RG_NAME]
                addr.near @a1, d_s_reg_data
                invoke sys.streq
                if r0 ~= 0 then
                    goto .cjt_bad
                end
                t0 = mem64[stack + frame.regp]
                a0 = mem64[t0 + kyogre.RG_NAME]
                addr.near @a1, d_s_reg_bss
                invoke sys.streq
                if r0 ~= 0 then
                    goto .cjt_bad
                end
            end
            // Entry region
            a0 = mem64[ccc + CCC_ENTRY_IDX]
            invoke core.stmt_ptr
            t0 = mem64[r0 + kyogre.SN_SRC_REG]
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
                t0 = mem64[r0 + kyogre.SN_KIND]
                if t0 ~= kyogre.STMT_DATA then
                    goto .cjt_v_done
                end
                mem64[stack + frame.dst] = r0
                items = mem64[r0 + kyogre.SN_ARG2]
                t0 = mem64[r0 + kyogre.SN_ARG3]
                mem64[stack + frame.icnt] = t0
                idx = 0
                .wlp_14:
                    t0 = mem64[stack + frame.icnt]
                    if idx >=s t0 then
                        goto .cjt_v_dnx
                    end
                    t0 = kyogre.DI_SIZE
                    t1 = idx
                    t1 *= t0
                    t1 += items
                    t0 = mem64[t1 + kyogre.DI_KIND]
                    if t0 ~= 0 then
                        goto .cjt_bad
                    end
                    a0 = mem64[stack + frame.dst]
                    a1 = mem64[t1 + kyogre.DI_PTR]
                    invoke advise.resolve_expr_to_label_sym
                    if r0 <s 0 then
                        goto .cjt_bad
                    end
                    mem64[stack + frame.regp] = r0      // reuse regp for tgt_sym
                    a0 := r0
                    invoke core.sym_ptr
                    t0 = mem64[r0 + kyogre.SM_KIND]
                    if t0 ~= 0 then
                        goto .cjt_bad
                    end
                    t0 = mem64[r0 + kyogre.SM_MOD]
                    t1 = mem64[ccc + CCC_CD]
                    t1 = mem64[t1 + kyogre.CT_MOD]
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
                    t0 = mem64[r0 + kyogre.SN_SRC_REG]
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
                t0 = mem64[r0 + kyogre.SN_KIND]
                if t0 ~= kyogre.STMT_DATA then
                    goto .cjt_done
                end
                mem64[stack + frame.dst] = r0
                items = mem64[r0 + kyogre.SN_ARG2]
                t0 = mem64[r0 + kyogre.SN_ARG3]
                mem64[stack + frame.icnt] = t0
                idx = 0
                .wlp_16:
                    t0 = mem64[stack + frame.icnt]
                    if idx >=s t0 then
                        goto .cjt_p_dnx
                    end
                    t0 = kyogre.DI_SIZE
                    t1 = idx
                    t1 *= t0
                    t1 += items
                    a0 = mem64[stack + frame.dst]
                    a1 = mem64[t1 + kyogre.DI_PTR]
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
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ccc @ abi.s0, cd @ abi.s1, sb @ abi.s2, det @ abi.s3, mod_nm @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcla: u8[56], pfa: u8[72], perm_r: u64, perm_v: u64, bad_r: u64, bad_v: u64, bad_f: u64, bad_sm: u64, msg: u64, act: u64, can: u64), align 16
            ccc = a0
            cd = mem64[ccc + CCC_CD]

            // Step limit check
            t0 = mem64[ccc + CCC_STEPS]
            movi @t1, 32768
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
            t0 = mem64[cd + kyogre.CT_FLAGS]
            t0 &= kyogre.CT_FLG_NORETURN
            if t0 ~= 0 then
                t0 = mem64[ccc + CCC_SAW_RET]
                if t0 == 0 then
                    a0 = mem64[ccc + CCC_STATES]
                    a1 = mem64[ccc + CCC_STMT_LEN]
                    a2 = 0
                    a3 = mem64[ccc + CCC_CI]
                    a3 += 1
                    sb = mem64[ccc + CCC_ACT_REGS]
                    det = mem64[ccc + CCC_ACT_VECS]
                    mod_nm = mem64[ccc + CCC_ACT_FLAGS]
                    while a2 <s a1 do
                        t0 = advise.CS_SIZE
                        t1 = a2
                        t1 *= t0
                        t1 += a0
                        t0 = mem64[t1 + advise.CS_VISITED]
                        if t0 == a3 then
                            t0 = mem64[t1 + advise.CS_MREGS]
                            sb |= t0
                            t0 = mem64[t1 + advise.CS_MVECS]
                            det |= t0
                            t0 = mem64[t1 + advise.CS_MFLAGS]
                            mod_nm |= t0
                        end
                        a2 += 1
                    end
                    mem64[ccc + CCC_ACT_REGS] = sb
                    mem64[ccc + CCC_ACT_VECS] = det
                    mem64[ccc + CCC_ACT_FLAGS] = mod_nm
                end
            end

            // Compute permitted masks & violations
            t0 = mem64[cd + kyogre.CT_OUT_MASK]
            t1 = mem64[cd + kyogre.CT_CLOB_MASK]
            t0 |= t1
            mem64[stack + frame.perm_r] = t0
            t0 = ~t0
            t1 = mem64[ccc + CCC_ACT_REGS]
            t1 &= t0
            mem64[stack + frame.bad_r] = t1

            t0 = mem64[cd + kyogre.CT_OUT_VEC]
            t1 = mem64[cd + kyogre.CT_CLOB_VEC]
            t0 |= t1
            mem64[stack + frame.perm_v] = t0
            t0 = ~t0
            t1 = mem64[ccc + CCC_ACT_VECS]
            t1 &= t0
            mem64[stack + frame.bad_v] = t1

            a0 = mem64[cd + kyogre.CT_FLAGS]
            t0 = a0
            t0 &= kyogre.CT_FLG_CLOB_FLAGS
            if t0 ~= 0 then
                t1 = 0
            else
                t1 = mem64[ccc + CCC_ACT_FLAGS]
            end
            mem64[stack + frame.bad_f] = t1

            t1 = 0
            t0 = a0
            t0 &= kyogre.CT_FLG_HAS_SMAX
            if t0 ~= 0 then
                a1 = mem64[ccc + CCC_PEAK_STACK]
                a2 = mem64[cd + kyogre.CT_STACK_MAX]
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
            t0 = mem64[cd + kyogre.CT_FLAGS]
            t0 &= kyogre.CT_FLG_NORETURN
            if t0 == 0 then
                t0 = mem64[ccc + CCC_SAW_RET]
                if t0 == 0 then
                    goto .cer_unproven
                end
            end

            // PROVEN
            invoke advise.sb_begin
            sb = r0
            addr.near @a0, d_s_ct_p1
            invoke advise.sb_cstr
            a0 = mem64[ccc + CCC_ACT_REGS]
            a1 = mem64[ccc + CCC_ACT_VECS]
            a2 = mem64[ccc + CCC_ACT_FLAGS]
            invoke advise.sb_reg_mask
            addr.near @a0, d_s_ct_p2
            invoke advise.sb_cstr
            a0 = mem64[stack + frame.perm_r]
            a1 = mem64[stack + frame.perm_v]
            a2 = mem64[cd + kyogre.CT_FLAGS]
            a2 &= kyogre.CT_FLG_CLOB_FLAGS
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
            a0 = mem64[cd + kyogre.CT_MOD]
            invoke core.mod_ptr
            mod_nm = mem64[r0 + kyogre.MOD_NAME]
            t0 = mem64[ccc + CCC_CTX]
            mem64[stack + frame.pcla + PCLA_CTX] = t0
            addr.near @t0, s_st_prov
            mem64[stack + frame.pcla + PCLA_STATUS] = t0
            mem64[stack + frame.pcla + PCLA_MOD] = mod_nm
            t0 = mem64[cd + kyogre.CT_NAME]
            mem64[stack + frame.pcla + PCLA_SYM] = t0
            t0 = mem64[cd + kyogre.CT_FILE]
            mem64[stack + frame.pcla + PCLA_FILE] = t0
            t0 = mem64[cd + kyogre.CT_LINE]
            mem64[stack + frame.pcla + PCLA_LINE] = t0
            mem64[stack + frame.pcla + PCLA_DETAIL] = det
            addr_stack @a0, frame.pcla
            invoke print_contract_line
            goto .cer_done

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
                a0 = mem64[cd + kyogre.CT_STACK_MAX]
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
                        addr.near @a0, d_s_ct_at
                        invoke advise.sb_cstr
                        a0 = mem64[det + kyogre.SN_FILE]
                        if a0 ~= 0 then
                            invoke advise.sb_cstr
                        end
                        a0 = ':'
                        invoke advise.sb_ch
                        a0 = mem64[det + kyogre.SN_LINE]
                        invoke advise.sb_u64
                        // Check if all violating registers share a single unambiguous clobbering callee
                        a0 = mem64[ccc + CCC_READ_VIOL_MASK]
                        a1 = mem64[ccc + CCC_READ_VIOL_IDX]
                        a1 <<= 9
                        t0 = mem64[ccc + CCC_CLOB_STATES]
                        a1 += t0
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
                                        addr.near @a0, d_s_ct_clob1
                                        invoke advise.sb_cstr
                                        a0 = mod_nm
                                        invoke advise.sb_cstr
                                        addr.near @a0, d_s_ct_clob2
                                        invoke advise.sb_cstr
                                        a0 = mem64[det + kyogre.SN_LINE]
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
                else
                    addr.near @a0, d_s_ct_cb_viol
                    invoke advise.sb_cstr
                end
            end
            a0 = sb
            invoke advise.sb_end
            det = r0
            a0 = mem64[cd + kyogre.CT_MOD]
            invoke core.mod_ptr
            mod_nm = mem64[r0 + kyogre.MOD_NAME]
            t0 = mem64[ccc + CCC_CTX]
            mem64[stack + frame.pcla + PCLA_CTX] = t0
            addr.near @t0, s_st_viol
            mem64[stack + frame.pcla + PCLA_STATUS] = t0
            mem64[stack + frame.pcla + PCLA_MOD] = mod_nm
            t0 = mem64[cd + kyogre.CT_NAME]
            mem64[stack + frame.pcla + PCLA_SYM] = t0
            t0 = mem64[cd + kyogre.CT_FILE]
            mem64[stack + frame.pcla + PCLA_FILE] = t0
            t0 = mem64[cd + kyogre.CT_LINE]
            mem64[stack + frame.pcla + PCLA_LINE] = t0
            mem64[stack + frame.pcla + PCLA_DETAIL] = det
            addr_stack @a0, frame.pcla
            invoke print_contract_line

            addr.near @a0, d_r_cviol
            invoke advise.is_rule_hidden
            if r0 ~= 0 then
                goto .cer_done
            end
            a0 = mem64[cd + kyogre.CT_FILE]
            a1 = mem64[cd + kyogre.CT_LINE]
            addr.near @a2, d_r_cviol
            invoke advise.is_suppressed_at
            if r0 ~= 0 then
                goto .cer_done
            end

            invoke advise.sb_begin
            sb = r0
            addr.near @a0, d_s_cv_m1
            invoke advise.sb_cstr
            a0 = mod_nm
            invoke advise.sb_cstr
            a0 = '.'
            invoke advise.sb_ch
            a0 = mem64[cd + kyogre.CT_NAME]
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
            a2 = mem64[cd + kyogre.CT_FLAGS]
            a2 &= kyogre.CT_FLG_CLOB_FLAGS
            invoke advise.sb_reg_mask
            a0 = sb
            invoke advise.sb_end
            mem64[stack + frame.can] = r0

            t0 = mem64[ccc + CCC_CTX]
            mem64[stack + frame.pfa + PFA_CTX] = t0
            addr.near @t0, d_r_cviol
            mem64[stack + frame.pfa + PFA_RULE] = t0
            t0 = mem64[cd + kyogre.CT_FILE]
            mem64[stack + frame.pfa + PFA_FILE] = t0
            t0 = mem64[cd + kyogre.CT_LINE]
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
            goto .cer_done

        .cer_unproven:
            t0 = mem64[ccc + CCC_ANY_UNPROV]
            if t0 ~= 0 then
                det = mem64[ccc + CCC_UNPROV_RSN]
            else
                addr.near @det, d_s_ct_noret
            end
            a0 = mem64[cd + kyogre.CT_MOD]
            invoke core.mod_ptr
            mod_nm = mem64[r0 + kyogre.MOD_NAME]
            t0 = mem64[ccc + CCC_CTX]
            mem64[stack + frame.pcla + PCLA_CTX] = t0
            addr.near @t0, s_st_unpr
            mem64[stack + frame.pcla + PCLA_STATUS] = t0
            mem64[stack + frame.pcla + PCLA_MOD] = mod_nm
            t0 = mem64[cd + kyogre.CT_NAME]
            mem64[stack + frame.pcla + PCLA_SYM] = t0
            t0 = mem64[cd + kyogre.CT_FILE]
            mem64[stack + frame.pcla + PCLA_FILE] = t0
            t0 = mem64[cd + kyogre.CT_LINE]
            mem64[stack + frame.pcla + PCLA_LINE] = t0
            mem64[stack + frame.pcla + PCLA_DETAIL] = det
            addr_stack @a0, frame.pcla
            invoke print_contract_line

            addr.near @a0, d_r_cunpr
            invoke advise.is_rule_hidden
            if r0 ~= 0 then
                goto .cer_done
            end
            a0 = mem64[cd + kyogre.CT_FILE]
            a1 = mem64[cd + kyogre.CT_LINE]
            addr.near @a2, d_r_cunpr
            invoke advise.is_suppressed_at
            if r0 ~= 0 then
                goto .cer_done
            end

            invoke advise.sb_begin
            sb = r0
            addr.near @a0, d_s_cu_m1
            invoke advise.sb_cstr
            a0 = mod_nm
            invoke advise.sb_cstr
            a0 = '.'
            invoke advise.sb_ch
            a0 = mem64[cd + kyogre.CT_NAME]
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
            t0 = mem64[cd + kyogre.CT_FILE]
            mem64[stack + frame.pfa + PFA_FILE] = t0
            t0 = mem64[cd + kyogre.CT_LINE]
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
        .cer_done:
        end
        ret
    end

align 4
// check_contracts(arg0=AdviseCtx*)
// Deferred contract in src/ (calls uncontracted advise.*).
check_contracts:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ccc @ abi.s0, cd @ abi.s1, cur_idx @ abi.s2, st @ abi.s3, sb @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx_buf: u8[1248], pcla: u8[56]), align 16
            addr_stack @ccc, frame.ctx_buf
            mem64[ccc + CCC_CTX] = a0
            t0 = mem64[a0 + advise.AC_SYM2STMT]
            mem64[ccc + CCC_SYM2STMT] = t0
            t0 = mem64[state + kyogre.ST_CONTRACT_LEN]
            mem64[ccc + CCC_CONTRACT_LEN] = t0
            if t0 == 0 then
                goto .cc_done
            end
            t0 = mem64[state + kyogre.ST_CONTRACTS]
            mem64[ccc + CCC_CONTRACTS] = t0
            t0 = mem64[state + kyogre.ST_STMT_LEN]
            mem64[ccc + CCC_STMT_LEN] = t0
            t0 = mem64[state + kyogre.ST_ARCH]
            mem64[ccc + CCC_ARCH] = t0

            // Pre-allocate reusable states[stmt_len+1] and wl[stmt_len*4+16]
            a0 = mem64[ccc + CCC_STMT_LEN]
            a0 += 1
            t0 = advise.CS_SIZE
            a0 *= t0
            invoke sys.alloc
            mem64[ccc + CCC_STATES] = r0

            // Pre-allocate reusable clob_states[stmt_len+1] (512 B each) and cur_clob (512 B)
            a0 = mem64[ccc + CCC_STMT_LEN]
            a0 += 1
            a0 <<= 9
            invoke sys.alloc
            mem64[ccc + CCC_CLOB_STATES] = r0

            a0 = 512
            invoke sys.alloc
            mem64[ccc + CCC_CUR_CLOB] = r0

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
                t1 = kyogre.CT_SIZE
                cd = cur_idx
                cd *= t1
                t1 = mem64[ccc + CCC_CONTRACTS]
                cd += t1
                // FNV-1a 32-bit hash of (CT_MOD, CT_NAME)
                movi @a0, 0x811c9dc5
                movi @t1, 0x01000193
                t0 = mem64[cd + kyogre.CT_MOD]
                a0:32 ~= t0:32
                a0:32 *= t1:32
                a1 = mem64[cd + kyogre.CT_NAME]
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
                t1 = kyogre.CT_SIZE
                t0 *= t1
                t1 = mem64[ccc + CCC_CONTRACTS]
                t0 += t1
                t1 = mem64[t0 + kyogre.CT_MOD]
                a1 = mem64[cd + kyogre.CT_MOD]
                if t1 == a1 then
                    a1 = mem64[t0 + kyogre.CT_NAME]
                    a2 = mem64[cd + kyogre.CT_NAME]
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

            t0 = 0
            mem64[ccc + CCC_CI] = t0
            .wlp_17:
                t0 = mem64[ccc + CCC_CI]
                t1 = mem64[ccc + CCC_CONTRACT_LEN]
                if t0 >=s t1 then
                    goto .cc_done
                end
                t1 = kyogre.CT_SIZE
                cd = t0
                cd *= t1
                t1 = mem64[ccc + CCC_CONTRACTS]
                cd += t1
                mem64[ccc + CCC_CD] = cd

                // Abstract callback signature contracts have no body to verify
                t0 = mem64[cd + kyogre.CT_FLAGS]
                t0 &= kyogre.CT_FLG_CALLBACK
                if t0 ~= 0 then
                    goto .cc_next
                end

                // Look up ordinary symbol (following canonical aliases)
                a0 = mem64[cd + kyogre.CT_MOD]
                a1 = mem64[cd + kyogre.CT_NAME]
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
                t0 = mem64[r0 + kyogre.SM_KIND]
                if t0 ~= 0 then
                    goto .cc_not_placed
                end
                t0 = mem64[r0 + kyogre.SM_ADDR_DEF]
                if t0 == 0 then
                    t1 = mem64[state + kyogre.ST_GC_ENABLED]
                    if t1 ~= 0 then
                        t1 = mem64[r0 + kyogre.SM_MOD]
                        if t1 ~= 0 then
                            goto .cc_next
                        end
                    end
                    t1 = mem64[r0 + kyogre.SM_REG_IDX]
                    if t1 <s 0 then
                        goto .cc_not_placed
                    end
                    a0 = t1
                    invoke core.reg_ptr
                    t0 = mem64[r0 + kyogre.RG_EMITTED]
                    if t0 == 0 then
                        goto .cc_next
                    end
                .cc_not_placed:
                    invoke advise.sb_begin
                    sb = r0
                    addr.near @a0, d_s_ct_unpl1
                    invoke advise.sb_cstr
                    a0 = mem64[cd + kyogre.CT_NAME]
                    invoke advise.sb_cstr
                    addr.near @a0, d_s_ct_unpl2
                    invoke advise.sb_cstr
                    a0 = sb
                    invoke advise.sb_end
                    sb = r0
                    a0 = mem64[cd + kyogre.CT_MOD]
                    invoke core.mod_ptr
                    t0 = mem64[r0 + kyogre.MOD_NAME]
                    mem64[stack + frame.pcla + PCLA_MOD] = t0
                    t0 = mem64[ccc + CCC_CTX]
                    mem64[stack + frame.pcla + PCLA_CTX] = t0
                    addr.near @t0, s_st_unpr
                    mem64[stack + frame.pcla + PCLA_STATUS] = t0
                    t0 = mem64[cd + kyogre.CT_NAME]
                    mem64[stack + frame.pcla + PCLA_SYM] = t0
                    t0 = mem64[cd + kyogre.CT_FILE]
                    mem64[stack + frame.pcla + PCLA_FILE] = t0
                    t0 = mem64[cd + kyogre.CT_LINE]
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

                // Zero single entry states[entry_idx] (CS_SIZE = 864 = 27 * 32)
                t0 = advise.CS_SIZE
                a0 = cur_idx
                a0 *= t0
                t1 = mem64[ccc + CCC_STATES]
                a0 += t1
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

                // Zero single entry clob_states[entry_idx] (512 = 16 * 32 bytes); preserve a0!
                a1 = cur_idx
                a1 <<= 9
                t1 = mem64[ccc + CCC_CLOB_STATES]
                a1 += t1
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
                t1 = mem64[cd + kyogre.CT_IN_MASK]
                mem64[a0 + advise.CS_VAL_GP] = t1
                mem64[a0 + advise.CS_PRES_GP] = t1
                t1 = mem64[cd + kyogre.CT_IN_VEC]
                mem64[a0 + advise.CS_VAL_VEC] = t1
                mem64[a0 + advise.CS_PRES_VEC] = t1

                a0 = mem64[ccc + CCC_WL]
                mem64[a0] = cur_idx
                t0 = 0
                mem64[ccc + CCC_WL_HEAD] = t0
                t1 = 1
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
                mem64[ccc + CCC_VAL_ERR] = t0
                mem64[ccc + CCC_READ_VIOL_IDX] = t0
                mem64[ccc + CCC_READ_VIOL_ST] = t0
                mem64[ccc + CCC_READ_VIOL_MASK] = t0
                mem64[ccc + CCC_UNPROV_STMT] = cur_idx
                t1 = mem64[cd + kyogre.CT_FLAGS]
                t1 &= kyogre.CT_FLG_HAS_SNET
                if t1 ~= 0 then
                    t0 = mem64[cd + kyogre.CT_STACK_NET]
                end
                mem64[ccc + CCC_EXP_NET] = t0

                // ---- Worklist Loop ----
            .cc_wl:
                t0 = mem64[ccc + CCC_WL_HEAD]
                t1 = mem64[ccc + CCC_WL_TAIL]
                if t0 == t1 then
                    goto .cc_wl_done
                end
                t1 = mem64[ccc + CCC_STEPS]
                movi @a0, 32768
                if t1 >=s a0 then
                    goto .cc_wl_done
                end
                t1 += 1
                mem64[ccc + CCC_STEPS] = t1

                a0 = mem64[ccc + CCC_WL]
                cur_idx = mem64[a0 + t0 * 8]
                mem64[ccc + CCC_CUR_IDX] = cur_idx
                t0 += 1
                t1 = mem64[ccc + CCC_WL_CAP]
                if t0 == t1 then
                    t0 = 0
                end
                mem64[ccc + CCC_WL_HEAD] = t0

                // cur = states[cur_idx]
                a0 = ccc
                a0 += CCC_CUR
                t0 = advise.CS_SIZE
                a1 = cur_idx
                a1 *= t0
                t1 = mem64[ccc + CCC_STATES]
                a1 += t1
                invoke cstate_copy
                // cur_clob = clob_states[cur_idx] (512 = 16 * 32 bytes)
                a0 = mem64[ccc + CCC_CUR_CLOB]
                a1 = cur_idx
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
                t0 = mem64[ccc + CCC_CUR + advise.CS_MREGS]
                t1 = mem64[ccc + CCC_CUR + advise.CS_MVECS]
                mem64[ccc + CCC_PRIOR_MREGS] = t0
                mem64[ccc + CCC_PRIOR_MVECS] = t1

                // Update peak_stack
                t0 = mem64[ccc + CCC_CUR + advise.CS_SDEPTH]
                if t0 >=s 0 then
                    t1 = mem64[ccc + CCC_PEAK_STACK]
                    if t0 >u t1 then
                        mem64[ccc + CCC_PEAK_STACK] = t0
                    end
                end

                a0 = cur_idx
                invoke core.stmt_ptr
                st = r0
                mem64[ccc + CCC_ST] = st
                t0 = mem64[st + kyogre.SN_KIND]
                if t0 ~= kyogre.STMT_INSN then
                    if t0 == kyogre.STMT_DATA then
                        goto .cc_fall_data
                    end
                    if t0 == kyogre.STMT_FILL then
                        goto .cc_fall_data
                    end
                    if t0 == kyogre.STMT_PADTO then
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
                    a0 = ccc
                    invoke cc_propagate
                    goto .cc_wl
                end

                t0 = 1
                mem64[ccc + CCC_FALLS_THRU] = t0
                t0 = -1
                mem64[ccc + CCC_BR_TGT] = t0

                t0 = mem64[ccc + CCC_ARCH]
                if t0 == kyogre.ARCH_AARCH64 then
                    // ======== AArch64 Step ========
                    sb = mem64[st + kyogre.SN_ARG1]
                    if sb == 0 then
                        a0 = ccc
                        invoke cc_propagate
                        goto .cc_wl
                    end
                    t0 = mem64[sb + a64_enc.AI_MNEM]
                    if t0 == 0 then
                        a0 = ccc
                        invoke cc_propagate
                        goto .cc_wl
                    end
                    mem64[ccc + CCC_INS] = sb
                    mem64[ccc + CCC_MNEM] = t0
                    t1 = mem64[sb + a64_enc.AI_NOPS]
                    mem64[ccc + CCC_NOPS] = t1
                    t1 = sb
                    t1 += a64_enc.AI_OPS
                    mem64[ccc + CCC_OPS] = t1

                    a0 = t0
                    addr.near @a1, advise.m_stp
                    invoke sys.streq
                    if r0 ~= 0 then
                        goto .ca_after_rd
                    end
                    a0 = mem64[ccc + CCC_MNEM]
                    addr.near @a1, advise.m_str
                    invoke sys.streq
                    if r0 ~= 0 then
                        goto .ca_after_rd
                    end
                    a0 = mem64[ccc + CCC_MNEM]
                    addr.near @a1, advise.m_ldp
                    invoke sys.streq
                    if r0 ~= 0 then
                        goto .ca_after_rd
                    end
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
                        elseif t0 == 1 then
                            t1 = mem64[ccc + CCC_READ_VIOL_ST]
                            if t1 == st then
                                t0 = mem64[ccc + CCC_READ_VIOL_MASK]
                                t0 |= r0
                                mem64[ccc + CCC_READ_VIOL_MASK] = t0
                            end
                        end
                    end
                .ca_after_rd:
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
                else
                    // ======== x86-64 Step ========
                    sb = mem64[st + kyogre.SN_ARG1]
                    if sb == 0 then
                        a0 = ccc
                        invoke cc_propagate
                        goto .cc_wl
                    end
                    t0 = mem64[sb + x86_enc.XI_MNEM]
                    if t0 == 0 then
                        a0 = ccc
                        invoke cc_propagate
                        goto .cc_wl
                    end
                    mem64[ccc + CCC_INS] = sb
                    mem64[ccc + CCC_MNEM] = t0
                    t1 = mem64[sb + x86_enc.XI_NOPS]
                    mem64[ccc + CCC_NOPS] = t1
                    t1 = sb
                    t1 += x86_enc.XI_OPS
                    mem64[ccc + CCC_OPS] = t1

                    a0 = ccc
                    a0 += CCC_CUR
                    a1 = sb
                    invoke check_unsp_x86_reads
                    if r0 ~= 0 then
                        t0 = mem64[ccc + CCC_VAL_ERR]
                        if t0 == 0 then
                            t0 = 1
                            mem64[ccc + CCC_VAL_ERR] = t0
                            mem64[ccc + CCC_READ_VIOL_IDX] = cur_idx
                            mem64[ccc + CCC_READ_VIOL_ST] = st
                            mem64[ccc + CCC_READ_VIOL_MASK] = r0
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
                    t0 = mem64[ccc + CCC_TAIL_CALLEE]
                    t0 = mem64[t0 + kyogre.CT_FLAGS]
                    t0 &= kyogre.CT_FLG_NORETURN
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
                    a0 = ccc
                    invoke cc_propagate
                end
                goto .cc_wl

            .cc_wl_done:
                a0 = ccc
                invoke cc_eval_and_report

            .cc_next:
                t0 = mem64[ccc + CCC_CI]
                t0 += 1
                mem64[ccc + CCC_CI] = t0
                goto .wlp_17

        .cc_done:
            a0 = mem64[ccc + CCC_CTX]
            invoke check_callback_vtables
        end
        ret
    end

align 8
d_ca_flg_tbl:
    qword advise.m_cmp, advise.m_cmn, advise.m_tst, advise.m_adds, advise.m_subs, advise.m_ands, advise.m_negs
    qword d_cm_ccmp, d_cm_fcmp, d_cm_fcmpe, 0
d_ca_nodst_tbl:
    qword advise.m_cmp, advise.m_cmn, advise.m_tst, d_cm_ccmp, d_cm_fcmp, d_cm_fcmpe
    qword advise.m_nop, d_cm_dmb, d_cm_dsb, d_cm_isb, advise.m_stp, d_cm_stnp, 0
d_cx_noflg_tbl:
    qword advise.m_mov, advise.xm_movzx, advise.xm_movsx, advise.xm_movsxd, advise.xm_lea, advise.m_nop, d_xm_bswap, 0
d_cx_nodst_tbl:
    qword advise.m_cmp, advise.xm_test, advise.m_nop, d_xm_cld, d_xm_std, 0

d_cm_svc:   byte "svc",0
d_cm_eret:  byte "eret",0
d_cm_eretaa: byte "eretaa",0
d_cm_eretab: byte "eretab",0
d_cm_adr:   byte "adr",0
d_cm_adrp:  byte "adrp",0
d_cm_br:    byte "br",0
d_cm_blr:   byte "blr",0
d_cm_ld1:   byte "ld1",0
d_cm_st1:   byte "st1",0
d_cm_ccmp:  byte "ccmp",0
d_cm_fcmp:  byte "fcmp",0
d_cm_fcmpe: byte "fcmpe",0
d_cm_dmb:   byte "dmb",0
d_cm_dsb:   byte "dsb",0
d_cm_isb:   byte "isb",0
d_cm_stnp:  byte "stnp",0
d_cm_ldnp:  byte "ldnp",0
d_xm_syscall:    byte "syscall",0
d_xm_iretq:      byte "iretq",0
d_xm_iret:       byte "iret",0
d_xm_iretd:      byte "iretd",0
d_xm_iretw:      byte "iretw",0
d_xm_sysretq:    byte "sysretq",0
d_xm_sysret:     byte "sysret",0
d_xm_movsb:      byte "movsb",0
d_xm_stosb:      byte "stosb",0
d_xm_cpuid:      byte "cpuid",0
d_xm_xgetbv:     byte "xgetbv",0
d_xm_div:        byte "div",0
d_xm_idiv:       byte "idiv",0
d_xm_xchg:       byte "xchg",0
d_xm_movdqu:     byte "movdqu",0
d_xm_movdqa:     byte "movdqa",0
d_xm_movups:     byte "movups",0
d_xm_movaps:     byte "movaps",0
d_xm_ucomiss:    byte "ucomiss",0
d_xm_ucomisd:    byte "ucomisd",0
d_xm_comiss:     byte "comiss",0
d_xm_comisd:     byte "comisd",0
xm_ptest:        byte "ptest",0
d_xm_vzeroall:   byte "vzeroall",0
d_xm_vzeroupper: byte "vzeroupper",0
d_xm_bswap:      byte "bswap",0
d_xm_cld:        byte "cld",0
d_xm_std:        byte "std",0
d_xm_pushfq:     byte "pushfq",0
d_xm_popfq:      byte "popfq",0
d_xm_pushf:      byte "pushf",0
d_xm_popf:       byte "popf",0
d_xm_pushfw:     byte "pushfw",0
d_xm_popfw:      byte "popfw",0
d_xm_pushfd:     byte "pushfd",0
d_xm_popfd:      byte "popfd",0

d_r_cviol:   byte "contract-violation", 0
d_r_cunpr:   byte "contract-unproven", 0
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
d_s_ct_sconf: byte "inconsistent stack depth at control-flow merge", 0
d_s_ct_steps: byte "analysis step limit reached", 0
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
d_s_cv_m2:    byte "`: ", 0
d_s_cv_cs:    byte "contract verification: VIOLATED (0 bytes emitted)", 0
d_s_cu_cs:    byte "contract verification: UNPROVEN (distinct from PROVEN and VIOLATED)", 0
d_s_cu_can:   byte "add contracts to direct callees or simplify dynamic stack/indirect transfers", 0
