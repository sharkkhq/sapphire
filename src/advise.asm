// Kyogre Advisor Backend (portable assembly)
// Implements:
//   - Machine-checkable routine contracts (AArch64 & x86-64: GP, FP/SIMD, flags, stack_max, stack_net, noreturn)
//   - Explicit CPU feature tier verification (direct + transitive cross-region)
//   - Core proven optimization rules (zero-branch, branch-to-next, redundant-move,
//     zero-idiom, smaller-immediate, test-immediate-zero, multiply-add, address-arithmetic)
//   - Comment suppression (`// advise:ignore <rule>`) and CLI `--hide <rule>` / `--contracts` / `--explain`

AO_SIZE2 = 2 * a64_enc.AO_SIZE

// ---- Flag Bitmasks ----
XF_CF  = 1
XF_PF  = 2
XF_AF  = 4
XF_ZF  = 8
XF_SF  = 16
XF_OF  = 32
XF_ALL = 63

AF_N   = 1
AF_Z   = 2
AF_C   = 4
AF_V   = 8
AF_ALL = 15

XREG_ALL = 0xFFFF
AREG_ALL = 0xFFFFFFFF

// ---- Per-Statement CFG Record (88 bytes) ----
CF_SUCC0     = 0
CF_SUCC1     = 8
CF_INBR      = 16
CF_RFLAGS    = 24
CF_KFLAGS    = 32
CF_RREGS     = 40
CF_WREGS     = 48
CF_META      = 56   // bit0=escapes, bit1=uncond_br, bit2=cond_br, bit3=call, bit4=ret
CF_BRTGT     = 64   // branch target Expr*
CF_LIVE_F    = 72   // lo32=live_in_f, hi32=live_out_f
CF_LIVE_R    = 80   // lo32=reg_live_in, hi32=reg_live_out
CF_SIZE      = 88

CFM_ESCAPES  = 1
CFM_UNCOND   = 2
CFM_COND     = 4
CFM_CALL     = 8
CFM_RET      = 16

// ---- ContractState Layout (864 bytes) ----
CS_VISITED = 0
CS_SDEPTH  = 8
CS_MREGS   = 16
CS_MVECS   = 24
CS_MFLAGS  = 32
CS_NSLOTS  = 40
CS_SLOTS   = 48     // 32 slots * 16B (off, reg_num)
CS_VAL_GP  = 560
CS_PRES_GP = 568
CS_UNSP_GP = 576
CS_VAL_VEC = 584
CS_PRES_VEC = 592
CS_UNSP_VEC = 600
CS_REG_SYM = 608     // 32 slots * 8B: 0=unknown, 1=null(0), >=2=(sym_idx+2)
CS_SIZE    = 864

// ---- AdviseFinding Layout (64 bytes) ----
FD_RULE = 0
FD_FILE = 8
FD_LINE = 16
FD_MSG  = 24
FD_ACT  = 32
FD_CAN  = 40
FD_EVS  = 48
FD_CS   = 56
FD_SIZE = 64

// ---- AdviseCtx Layout (104 bytes) ----
AC_ORIG_BIN   = 0
AC_SYM2STMT   = 8
AC_CFG        = 16
AC_CFG_CONV   = 24
AC_FINDINGS   = 32
AC_FIND_LEN   = 40
AC_CT_HDR     = 48  // 1 if "# Kyogre Contract Verification\n" already emitted
AC_CT_PROVEN  = 56
AC_CT_VIOL    = 64
AC_CT_UNPROV  = 72
AC_EDITS      = 80
AC_EDIT_LEN   = 88
AC_EDIT_CAP   = 96
AC_SIZE       = 104

// ============================================================================
// Portable Contracts (38 self-contained routines; eval_pure_i64, eval_pure_u32
// and run_advise call uncontracted expr.eval / advise_contracts.check_contracts
// and are proven standalone against contracted stubs on both ABIs)
// ============================================================================

contract sb_begin
    inputs    state
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract sb_ch
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract sb_cstr
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract sb_u64
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract sb_i64
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 144
    stack_net 0
end

contract sb_end
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract str_has_prefix
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract is_rule_hidden
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract comment_ignores_rule
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract is_suppressed_at
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract x64_reg64_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract x64_reg32_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract x64_reg16_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract x64_reg8_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract x64_reg_name
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract sb_a64_reg
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract sb_reg_mask
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract sb_target_expr
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract resolve_expr_to_label_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract push_finding_rec
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract x86_reg_bit
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract x86_op_read_regs
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 64
    stack_net 0
end

contract x86_cc_read_flags
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end

contract a64_reg_bit
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract a64_op_read_regs
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 64
    stack_net 0
end

contract a64_cond_read_flags
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract analyze_a64_cfg_entry
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end

contract analyze_x86_cfg_entry
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end

contract build_cfg
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end

contract find_single_entry_prev_insn
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract x86_insn_req_features
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract expand_cpu_features
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract first_missing_feat_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract stmt_direct_target_sym
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 320
    stack_net 0
end

contract check_region_features
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 576
    stack_net 0
end

contract cmp_cstr_lex
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract sort_findings
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract eval_pure_i64
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract eval_pure_u32
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract check_alias_clobber
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
contract run_advise
    inputs    state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

// ============================================================================
// Arena String Builder Helpers (build null-terminated strings directly in arena)
// ============================================================================

align 4
// sb_begin() -> ret0 = start_ptr
sb_begin:
    do
        let res @ abi.ret0
        res = mem64[state + kyogre.ST_ARENA_CUR]
        ret
    end

// sb_ch(arg0=byte)
sb_ch:
    do
        let chr @ abi.arg0, cur @ abi.arg1, lim @ abi.arg2
        cur = mem64[state + kyogre.ST_ARENA_CUR]
        lim = mem64[state + kyogre.ST_ARENA_END]
        if cur <s lim then
            mem8[cur] = chr
            cur += 1
            mem64[state + kyogre.ST_ARENA_CUR] = cur
        end
        ret
    end

// sb_cstr(arg0=str)
sb_cstr:
    do
        let s @ abi.arg0, cur @ abi.arg1, lim @ abi.arg2, chr @ abi.arg3
        if s ~= 0 then
            cur = mem64[state + kyogre.ST_ARENA_CUR]
            lim = mem64[state + kyogre.ST_ARENA_END]
            chr = mem8[s]
            while chr ~= 0 do
                if cur >=s lim then
                    break
                end
                mem8[cur] = chr
                cur += 1
                s += 1
                chr = mem8[s]
            end
            mem64[state + kyogre.ST_ARENA_CUR] = cur
        end
        ret
    end

// sb_u64(arg0=val)
sb_u64:
    do
        let val @ abi.arg0, a0 @ abi.arg0
        let ten @ abi.arg3
        let q @ abi.t0, r @ abi.t1
        let ptr @ abi.s0, cnt @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[32]), align 16
            if val == 0 then
                a0 = '0'
                invoke sb_ch
            else
                addr_stack @ptr, frame.buf
                ptr += 32
                cnt = 0
                ten = 10
                while val ~= 0 do
                    if_arch aarch64
                        udiv @q, @val, @ten
                        msub @r, @q, @ten, @val
                    elseif_arch x86
                        mov rax, @val
                        xor edx, edx
                        div @ten
                        mov @q, rax
                        mov @r, rdx
                    end
                    r += '0'
                    ptr -= 1
                    mem8[ptr] = r
                    cnt += 1
                    val = q
                end
                while cnt ~= 0 do
                    a0 = mem8[ptr]
                    ptr += 1
                    invoke sb_ch
                    cnt -= 1
                end
            end
        end
        ret
    end

// sb_i64(arg0=signed val)
sb_i64:
    do
        let a0 @ abi.arg0
        let v @ abi.s0
        frame save abi.lr, abi.s0, align 16
            v = a0
            if v <s 0 then
                a0 = '-'
                invoke sb_ch
                v = -v
            end
            a0 = v
            invoke sb_u64
        end
        ret
    end

// sb_end(arg0=start_ptr) -> ret0=start_ptr (terminates with 0 and 8-aligns arena_cur)
sb_end:
    do
        let start @ abi.arg0, res @ abi.ret0
        let cur @ abi.arg1, lim @ abi.arg2, z @ abi.arg3
        cur = mem64[state + kyogre.ST_ARENA_CUR]
        lim = mem64[state + kyogre.ST_ARENA_END]
        if cur <s lim then
            z = 0
            mem8[cur] = z
            cur += 1
        end
        cur += 7
        cur &= -8
        mem64[state + kyogre.ST_ARENA_CUR] = cur
        res := start
        ret
    end

// ============================================================================
// String & Prefix Utilities
// ============================================================================

align 4
// str_has_prefix(arg0=str, arg1=prefix) -> ret0=1/0
str_has_prefix:
    do
        let s @ abi.arg0, pfx @ abi.arg1
        let c1 @ abi.arg2, c2 @ abi.arg3, res @ abi.ret0
        c1 = mem8[pfx]
        while c1 ~= 0 do
            c2 = mem8[s]
            if c1 ~= c2 then
                res = 0
                ret
            end
            pfx += 1
            s += 1
            c1 = mem8[pfx]
        end
        res = 1
        ret
    end

// ============================================================================
// Hiding & Comment Suppression
// ============================================================================

align 4
// is_rule_hidden(arg0=rule_id) -> ret0=1/0
is_rule_hidden:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let rule @ abi.s0, arr @ abi.s1, cnt @ abi.s2, idx @ abi.s3, found @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            rule = a0
            found = 0
            arr = mem64[state + kyogre.ST_ADV_HIDES]
            cnt = mem64[state + kyogre.ST_ADV_HIDE_LEN]
            if arr ~= 0 then
                idx = 0
                while idx <s cnt do
                    a0 = mem64[arr + idx * 8]
                    a1 = rule
                    invoke sys.streq
                    if r0 ~= 0 then
                        found = 1
                        break
                    end
                    idx += 1
                end
            end
            r0 = found
        end
        ret
    end

align 4
// comment_ignores_rule(arg0=comment_text, arg1=rule_id) -> ret0=1/0
comment_ignores_rule:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let chr @ abi.arg2, k @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
        let p @ abi.s0, rule @ abi.s1, rlen @ abi.s2, tok @ abi.s3, found @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            p = a0
            rule = a1
            found = 0
            if p ~= 0 then
                if rule ~= 0 then
                    chr = mem8[p]
                    while chr ~= 0 do
                        if chr == ' ' then
                            p += 1
                        else
                            if chr == 9 then
                                p += 1
                            else
                                if chr == 13 then
                                    p += 1
                                else
                                    break
                                end
                            end
                        end
                        chr = mem8[p]
                    end
                    a0 = p
                    addr.near @a1, d_s_adv_ign
                    invoke str_has_prefix
                    if r0 ~= 0 then
                        p += 13
                        chr = mem8[p]
                        if chr == ' ' then
                            k = 1
                        else
                            if chr == 9 then
                                k = 1
                            else
                                k = 0
                            end
                        end
                        if k ~= 0 then
                            a0 = rule
                            invoke sys.strlen
                            rlen = r0
                            chr = mem8[p]
                            while chr ~= 0 do
                                if chr == 10 then
                                    break
                                end
                                if chr == ' ' then
                                    p += 1
                                else
                                    if chr == 9 then
                                        p += 1
                                    else
                                        if chr == ',' then
                                            p += 1
                                        else
                                            if chr == 13 then
                                                p += 1
                                            else
                                                tok = p
                                                while chr ~= 0 do
                                                    if chr == ' ' then
                                                        break
                                                    end
                                                    if chr == 9 then
                                                        break
                                                    end
                                                    if chr == ',' then
                                                        break
                                                    end
                                                    if chr == 13 then
                                                        break
                                                    end
                                                    if chr == 10 then
                                                        break
                                                    end
                                                    p += 1
                                                    chr = mem8[p]
                                                end
                                                k = p
                                                k -= tok
                                                if k == rlen then
                                                    k = 0
                                                    while k <s rlen do
                                                        c1 = mem8[tok + k]
                                                        c2 = mem8[rule + k]
                                                        if c1 ~= c2 then
                                                            break
                                                        end
                                                        k += 1
                                                    end
                                                    if k == rlen then
                                                        found = 1
                                                        break
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                                chr = mem8[p]
                            end
                        end
                    end
                end
            end
            r0 = found
        end
        ret
    end
d_s_adv_ign: byte "advise:ignore", 0

align 4
// is_suppressed_at(arg0=file, arg1=line, arg2=rule_id) -> ret0=1/0
is_suppressed_at:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let ent @ abi.arg3, t0 @ abi.t0
        let file @ abi.s0, line @ abi.s1, rule @ abi.s2, idx @ abi.s3, cnt @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arr: u64, ent_sp: u64, found: u64), align 16
            file = a0
            line = a1
            rule = a2
            t0 = 0
            mem64[stack + frame.found] = t0
            if file ~= 0 then
                t0 = mem64[state + kyogre.ST_ADV_IGNORES]
                cnt = mem64[state + kyogre.ST_ADV_IGNORE_LEN]
                if t0 ~= 0 then
                    mem64[stack + frame.arr] = t0
                    idx = 0
                    while idx <s cnt do
                        ent = idx
                        t0 = kyogre.AI_IGN_SIZE
                        ent *= t0
                        t0 = mem64[stack + frame.arr]
                        ent += t0
                        t0 = mem64[ent + kyogre.AI_IGN_LINE]
                        if t0 == line then
                            mem64[stack + frame.ent_sp] = ent
                            a0 = mem64[ent + kyogre.AI_IGN_FILE]
                            a1 = file
                            invoke sys.streq
                            if r0 ~= 0 then
                                ent = mem64[stack + frame.ent_sp]
                                a0 = mem64[ent + kyogre.AI_IGN_TEXT]
                                a1 = rule
                                invoke comment_ignores_rule
                                if r0 ~= 0 then
                                    t0 = 1
                                    mem64[stack + frame.found] = t0
                                    break
                                end
                            end
                        end
                        idx += 1
                    end
                end
            end
            r0 = mem64[stack + frame.found]
        end
        ret
    end

// ============================================================================
// Register Naming & Formatting Helpers
// ============================================================================

align 4
// x64_reg64_name(arg0=rnum) -> ret0=cstr
x64_reg64_name:
    do
        let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
        if rnum >=u 16 then
            addr.near @res, s_qmark
            ret
        end
        addr.near @tbl, x64_r64_tbl
        res = mem64[tbl + rnum * 8]
        ret
    end

// x64_reg32_name(arg0=rnum) -> ret0=cstr
x64_reg32_name:
    do
        let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
        if rnum >=u 16 then
            addr.near @res, s_qmark
            ret
        end
        addr.near @tbl, x64_r32_tbl
        res = mem64[tbl + rnum * 8]
        ret
    end

// x64_reg16_name(arg0=rnum) -> ret0=cstr
x64_reg16_name:
    do
        let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
        if rnum >=u 16 then
            addr.near @res, s_qmark
            ret
        end
        addr.near @tbl, x64_r16_tbl
        res = mem64[tbl + rnum * 8]
        ret
    end

// x64_reg8_name(arg0=rnum) -> ret0=cstr
x64_reg8_name:
    do
        let rnum @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
        if rnum >=u 16 then
            addr.near @res, s_qmark
            ret
        end
        addr.near @tbl, x64_r8_tbl
        res = mem64[tbl + rnum * 8]
        ret
    end

// x64_reg_name(arg0=cls, arg1=num) -> ret0=cstr
x64_reg_name:
    do
        let cls @ abi.arg0, num @ abi.arg1, tbl @ abi.arg2, res @ abi.ret0
        if cls == x86_enc.XR_GP64 then
            cls = num
            tail_invoke x64_reg64_name
        end
        if cls == x86_enc.XR_GP32 then
            cls = num
            tail_invoke x64_reg32_name
        end
        if cls == x86_enc.XR_GP16 then
            cls = num
            tail_invoke x64_reg16_name
        end
        if cls == x86_enc.XR_GP8 then
            cls = num
            tail_invoke x64_reg8_name
        end
        if cls == x86_enc.XR_GP8H then
            num -= 4
            if num <u 4 then
                addr.near @tbl, x64_r8h_tbl
                res = mem64[tbl + num * 8]
                ret
            end
        end
        addr.near @res, s_qmark
        ret
    end

align 8
x64_r64_tbl:
    qword d_xn_rax, d_xn_rcx, d_xn_rdx, d_xn_rbx, d_xn_rsp, d_xn_rbp, d_xn_rsi, d_xn_rdi
    qword d_xn_r8,  d_xn_r9,  d_xn_r10, d_xn_r11, d_xn_r12, d_xn_r13, d_xn_r14, d_xn_r15
x64_r32_tbl:
    qword d_xn_eax, d_xn_ecx, d_xn_edx, d_xn_ebx, d_xn_esp, d_xn_ebp, d_xn_esi, d_xn_edi
    qword d_xn_r8d, d_xn_r9d, d_xn_r10d,d_xn_r11d,d_xn_r12d,d_xn_r13d,d_xn_r14d,d_xn_r15d
x64_r16_tbl:
    qword d_xn_ax,  d_xn_cx,  d_xn_dx,  d_xn_bx,  d_xn_sp,  d_xn_bp,  d_xn_si,  d_xn_di
    qword d_xn_r8w, d_xn_r9w, d_xn_r10w,d_xn_r11w,d_xn_r12w,d_xn_r13w,d_xn_r14w,d_xn_r15w
x64_r8_tbl:
    qword d_xn_al,  d_xn_cl,  d_xn_dl,  d_xn_bl,  d_xn_spl, d_xn_bpl, d_xn_sil, d_xn_dil
    qword d_xn_r8b, d_xn_r9b, d_xn_r10b,d_xn_r11b,d_xn_r12b,d_xn_r13b,d_xn_r14b,d_xn_r15b
x64_r8h_tbl:
    qword d_xn_ah,  d_xn_ch,  d_xn_dh,  d_xn_bh

d_xn_rax: byte "rax",0
d_xn_rcx: byte "rcx",0
d_xn_rdx: byte "rdx",0
d_xn_rbx: byte "rbx",0
d_xn_rsp: byte "rsp",0
d_xn_rbp: byte "rbp",0
d_xn_rsi: byte "rsi",0
d_xn_rdi: byte "rdi",0
d_xn_r8:  byte "r8",0
d_xn_r9:  byte "r9",0
d_xn_r10: byte "r10",0
d_xn_r11: byte "r11",0
d_xn_r12: byte "r12",0
d_xn_r13: byte "r13",0
d_xn_r14: byte "r14",0
d_xn_r15: byte "r15",0
d_xn_eax: byte "eax",0
d_xn_ecx: byte "ecx",0
d_xn_edx: byte "edx",0
d_xn_ebx: byte "ebx",0
d_xn_esp: byte "esp",0
d_xn_ebp: byte "ebp",0
d_xn_esi: byte "esi",0
d_xn_edi: byte "edi",0
d_xn_r8d: byte "r8d",0
d_xn_r9d: byte "r9d",0
d_xn_r10d: byte "r10d",0
d_xn_r11d: byte "r11d",0
d_xn_r12d: byte "r12d",0
d_xn_r13d: byte "r13d",0
d_xn_r14d: byte "r14d",0
d_xn_r15d: byte "r15d",0
d_xn_ax:  byte "ax",0
d_xn_cx:  byte "cx",0
d_xn_dx:  byte "dx",0
d_xn_bx:  byte "bx",0
d_xn_sp:  byte "sp",0
d_xn_bp:  byte "bp",0
d_xn_si:  byte "si",0
d_xn_di:  byte "di",0
d_xn_r8w: byte "r8w",0
d_xn_r9w: byte "r9w",0
d_xn_r10w: byte "r10w",0
d_xn_r11w: byte "r11w",0
d_xn_r12w: byte "r12w",0
d_xn_r13w: byte "r13w",0
d_xn_r14w: byte "r14w",0
d_xn_r15w: byte "r15w",0
d_xn_al:  byte "al",0
d_xn_cl:  byte "cl",0
d_xn_dl:  byte "dl",0
d_xn_bl:  byte "bl",0
d_xn_spl: byte "spl",0
d_xn_bpl: byte "bpl",0
d_xn_sil: byte "sil",0
d_xn_dil: byte "dil",0
d_xn_r8b: byte "r8b",0
d_xn_r9b: byte "r9b",0
d_xn_r10b: byte "r10b",0
d_xn_r11b: byte "r11b",0
d_xn_r12b: byte "r12b",0
d_xn_r13b: byte "r13b",0
d_xn_r14b: byte "r14b",0
d_xn_r15b: byte "r15b",0
d_xn_ah:  byte "ah",0
d_xn_ch:  byte "ch",0
d_xn_dh:  byte "dh",0
d_xn_bh:  byte "bh",0
s_qmark: byte "?", 0

align 4
// sb_a64_reg(arg0=cls, arg1=num) — appends AArch64 register name to arena sb
sb_a64_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let cls @ abi.s0, num @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            cls = a0
            num = a1
            if cls == a64_enc.RCLS_SP then
                addr.near @a0, d_s_sp
                invoke sb_cstr
            else
                if cls == a64_enc.RCLS_WSP then
                    addr.near @a0, d_s_wsp
                    invoke sb_cstr
                else
                    if cls == a64_enc.RCLS_X then
                        if num == 31 then
                            addr.near @a0, d_s_xzr
                            invoke sb_cstr
                        else
                            a0 = 'x'
                            invoke sb_ch
                            a0 = num
                            invoke sb_u64
                        end
                    else
                        if cls == a64_enc.RCLS_W then
                            if num == 31 then
                                addr.near @a0, d_s_wzr
                                invoke sb_cstr
                            else
                                a0 = 'w'
                                invoke sb_ch
                                a0 = num
                                invoke sb_u64
                            end
                        else
                            a0 = '?'
                            invoke sb_ch
                        end
                    end
                end
            end
        end
        ret
    end
d_s_sp:  byte "sp", 0
d_s_wsp: byte "wsp", 0
d_s_xzr: byte "xzr", 0
d_s_wzr: byte "wzr", 0

align 4
// sb_reg_mask(arg0=gp_mask, arg1=vec_mask, arg2=flags_bool) — appends comma-separated register list or "none"
sb_reg_mask:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let tmp @ abi.t0
        let mask @ abi.s0, first @ abi.s1, arch @ abi.s2, r @ abi.s3, max_r @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vec_m: u64, flg: u64), align 16
            mask = a0
            mem64[stack + frame.vec_m] = a1
            mem64[stack + frame.flg] = a2
            first = 1
            arch = mem64[state + kyogre.ST_ARCH]
            if arch == kyogre.ARCH_AARCH64 then
                max_r = 31
            else
                max_r = 16
            end
            r = 0
            while r <s max_r do
                tmp = mask
                tmp &= 1
                if tmp ~= 0 then
                    if first == 0 then
                        addr.near @a0, s_cma
                        invoke sb_cstr
                    end
                    first = 0
                    if arch == kyogre.ARCH_AARCH64 then
                        a0 = 'x'
                        invoke sb_ch
                        a0 = r
                        invoke sb_u64
                    else
                        a0 = r
                        invoke x64_reg64_name
                        a0 := r0
                        invoke sb_cstr
                    end
                end
                mask >>= 1
                r += 1
            end
            mask = mem64[stack + frame.vec_m]
            if arch == kyogre.ARCH_AARCH64 then
                max_r = 32
            else
                max_r = 16
            end
            r = 0
            while r <s max_r do
                tmp = mask
                tmp &= 1
                if tmp ~= 0 then
                    if first == 0 then
                        addr.near @a0, s_cma
                        invoke sb_cstr
                    end
                    first = 0
                    if arch == kyogre.ARCH_AARCH64 then
                        a0 = 'v'
                        invoke sb_ch
                        a0 = r
                        invoke sb_u64
                    else
                        addr.near @a0, d_s_xmm
                        invoke sb_cstr
                        a0 = r
                        invoke sb_u64
                    end
                end
                mask >>= 1
                r += 1
            end
            tmp = mem64[stack + frame.flg]
            if tmp ~= 0 then
                if first == 0 then
                    addr.near @a0, s_cma
                    invoke sb_cstr
                end
                first = 0
                addr.near @a0, d_s_flags
                invoke sb_cstr
            end
            if first ~= 0 then
                addr.near @a0, d_s_none
                invoke sb_cstr
            end
        end
        ret
    end
s_cma:   byte ", ", 0
d_s_xmm:   byte "xmm", 0
d_s_flags: byte "flags", 0
d_s_none:  byte "none", 0

align 4
// sb_target_expr(arg0=Expr*) — appends human-readable branch target name
sb_target_expr:
    do
        let a0 @ abi.arg0, kind @ abi.arg1
        let ex @ abi.s0
        frame save abi.lr, abi.s0, align 16
            ex = a0
            if ex == 0 then
                addr.near @a0, d_s_tgt
                invoke sb_cstr
            else
                kind = mem64[ex + kyogre.EX_KIND]
                if kind == kyogre.EXPR_SYM then
                    a0 = mem64[ex + kyogre.EX_B]
                    invoke sb_cstr
                else
                    if kind == kyogre.EXPR_LOCAL then
                        a0 = mem64[ex + kyogre.EX_B]
                        invoke sb_cstr
                    else
                        if kind == kyogre.EXPR_QUAL then
                            a0 = mem64[ex + kyogre.EX_A]
                            invoke sb_cstr
                            a0 = '.'
                            invoke sb_ch
                            a0 = mem64[ex + kyogre.EX_B]
                            invoke sb_cstr
                        else
                            if kind == kyogre.EXPR_PRIV_SYM then
                                addr.near @a0, d_s_dotL
                                invoke sb_cstr
                                a0 = mem64[ex + kyogre.EX_LO]
                                invoke sb_u64
                            else
                                addr.near @a0, d_s_tgt
                                invoke sb_cstr
                            end
                        end
                    end
                end
            end
        end
        ret
    end
d_s_tgt:  byte "<target>", 0
d_s_dotL: byte ".L", 0

// ============================================================================
// Symbol Resolution & Pure Constant Evaluation Helpers
// ============================================================================

align 4
// resolve_expr_to_label_sym(arg0=Stmt*, arg1=Expr*) -> ret0=sym_idx or -1
resolve_expr_to_label_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        let st @ abi.s0, ex @ abi.s1, kind @ abi.s2, sid @ abi.s3, res @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            st = a0
            ex = a1
            res = -1
            if ex ~= 0 then
                kind = mem64[ex + kyogre.EX_KIND]
                if kind == kyogre.EXPR_PRIV_SYM then
                    sid = mem64[ex + kyogre.EX_LO]
                    t0 = mem64[state + kyogre.ST_SYM_LEN]
                    if sid >=s 0 then
                        if sid <s t0 then
                            a0 = sid
                            invoke core.sym_ptr
                            t0 = mem64[r0 + kyogre.SM_KIND]
                            if t0 == kyogre.SYM_PRIVATE_LABEL then
                                res = sid
                            end
                        end
                    end
                else
                    if kind == kyogre.EXPR_SYM then
                        a0 = mem64[st + kyogre.SN_MOD]
                        a1 = mem64[ex + kyogre.EX_B]
                        invoke core.find_ordinary_sym
                        if r0 >=s 0 then
                            a0 := r0
                            invoke core.resolve_alias_sym
                            if r0 >=s 0 then
                                sid = r0
                                a0 := r0
                                invoke core.sym_ptr
                                t0 = mem64[r0 + kyogre.SM_KIND]
                                if t0 == 0 then
                                    res = sid
                                end
                            end
                        end
                    else
                        if kind == kyogre.EXPR_LOCAL then
                            a0 = mem64[st + kyogre.SN_SCOPE]
                            a1 = mem64[ex + kyogre.EX_B]
                            invoke core.find_local_sym
                            if r0 >=s 0 then
                                sid = r0
                                a0 := r0
                                invoke core.sym_ptr
                                t0 = mem64[r0 + kyogre.SM_KIND]
                                if t0 == kyogre.SYM_LOCAL_LABEL then
                                    res = sid
                                end
                            end
                        else
                            if kind == kyogre.EXPR_QUAL then
                                a0 = mem64[ex + kyogre.EX_A]
                                invoke core.find_mod_by_name
                                if r0 >=s 0 then
                                    a0 := r0
                                    a1 = mem64[ex + kyogre.EX_B]
                                    invoke core.find_ordinary_sym
                                    if r0 >=s 0 then
                                        a0 := r0
                                        invoke core.resolve_alias_sym
                                        if r0 >=s 0 then
                                            sid = r0
                                            a0 := r0
                                            invoke core.sym_ptr
                                            t0 = mem64[r0 + kyogre.SM_KIND]
                                            if t0 == 0 then
                                                res = sid
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = res
        end
        ret
    end

align 4
// eval_pure_i64(arg0=Stmt*, arg1=Expr*) -> ret0=i64_val, ret1=ok(1/0)
eval_pure_i64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ev_lo @ abi.ret0, ev_hi @ abi.arg1, ev_fl @ abi.arg2
        let res_val @ abi.ret0, res_ok @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let st @ abi.s0, ex @ abi.s1, saved_err @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            st = a0
            ex = a1
            if ex == 0 then
                res_val = 0
                res_ok = 0
            else
                t0 = mem64[st + kyogre.SN_MOD]
                mem64[state + kyogre.ST_CUR_MOD] = t0
                t0 = mem64[st + kyogre.SN_SCOPE]
                mem64[state + kyogre.ST_CUR_SCOPE] = t0
                t0 = mem64[st + kyogre.SN_OFFSET]
                t1 = mem64[state + kyogre.ST_ORG]
                t0 += t1
                mem64[state + kyogre.ST_CUR_DOLLAR] = t0
                t0 = mem64[st + kyogre.SN_FRAME_ID]
                mem64[state + kyogre.ST_EVAL_FRAME] = t0
                t0 = 0
                mem64[state + kyogre.ST_ALLOW_UNRES] = t0
                mem64[state + kyogre.ST_HAD_UNRES] = t0
                saved_err = mem64[state + kyogre.ST_ERR_COUNT]
                a0 = ex
                invoke expr.eval
                // Restore err_count (advisor queries must not poison global err_count)
                mem64[state + kyogre.ST_ERR_COUNT] = saved_err
                t0 = ev_fl
                t0 &= kyogre.EVF_UNRES | kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
                if t0 ~= 0 then
                    res_val = 0
                    res_ok = 0
                else
                    t0 = mem64[state + kyogre.ST_HAD_UNRES]
                    if t0 ~= 0 then
                        res_val = 0
                        res_ok = 0
                    else
                        t0 = ev_lo
                        t0 >>>= 63
                        if ev_hi ~= t0 then
                            res_val = 0
                            res_ok = 0
                        else
                            res_ok = 1
                        end
                    end
                end
            end
        end
        ret
    end

// eval_pure_u32(arg0=Stmt*, arg1=Expr*) -> ret0=u64_val, ret1=ok(1/0) (fits unsigned 32-bit, nonneg)
eval_pure_u32:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ev_lo @ abi.ret0, ev_hi @ abi.arg1, ev_fl @ abi.arg2
        let res_val @ abi.ret0, res_ok @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let st @ abi.s0, ex @ abi.s1, saved_err @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            st = a0
            ex = a1
            if ex == 0 then
                res_val = 0
                res_ok = 0
            else
                t0 = mem64[st + kyogre.SN_MOD]
                mem64[state + kyogre.ST_CUR_MOD] = t0
                t0 = mem64[st + kyogre.SN_SCOPE]
                mem64[state + kyogre.ST_CUR_SCOPE] = t0
                t0 = mem64[st + kyogre.SN_OFFSET]
                t1 = mem64[state + kyogre.ST_ORG]
                t0 += t1
                mem64[state + kyogre.ST_CUR_DOLLAR] = t0
                t0 = mem64[st + kyogre.SN_FRAME_ID]
                mem64[state + kyogre.ST_EVAL_FRAME] = t0
                t0 = 0
                mem64[state + kyogre.ST_ALLOW_UNRES] = t0
                mem64[state + kyogre.ST_HAD_UNRES] = t0
                saved_err = mem64[state + kyogre.ST_ERR_COUNT]
                a0 = ex
                invoke expr.eval
                mem64[state + kyogre.ST_ERR_COUNT] = saved_err
                t0 = ev_fl
                t0 &= kyogre.EVF_UNRES | kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
                if t0 ~= 0 then
                    res_val = 0
                    res_ok = 0
                else
                    t0 = mem64[state + kyogre.ST_HAD_UNRES]
                    if t0 ~= 0 then
                        res_val = 0
                        res_ok = 0
                    else
                        if ev_hi ~= 0 then
                            res_val = 0
                            res_ok = 0
                        else
                            t0 = ev_lo
                            t0 >>= 32
                            if t0 ~= 0 then
                                res_val = 0
                                res_ok = 0
                            else
                                res_ok = 1
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ============================================================================
// Finding Push Helpers
// ============================================================================

align 4
// push_finding_rec(arg0=AdviseCtx*, arg1=AdviseFinding*) — portable 2-arg record push
push_finding_rec:
    do
        let ac @ abi.arg0, rec @ abi.arg1
        let len @ abi.arg2, dst @ abi.arg3, val @ abi.arg4
        len = mem64[ac + AC_FIND_LEN]
        if len <s 1024 then
            dst = len
            dst <<= 6
            val = mem64[ac + AC_FINDINGS]
            dst += val
            val = mem64[rec + FD_RULE]
            mem64[dst + FD_RULE] = val
            val = mem64[rec + FD_FILE]
            mem64[dst + FD_FILE] = val
            val = mem64[rec + FD_LINE]
            mem64[dst + FD_LINE] = val
            val = mem64[rec + FD_MSG]
            mem64[dst + FD_MSG] = val
            val = mem64[rec + FD_ACT]
            mem64[dst + FD_ACT] = val
            val = mem64[rec + FD_CAN]
            mem64[dst + FD_CAN] = val
            val = mem64[rec + FD_EVS]
            mem64[dst + FD_EVS] = val
            val = mem64[rec + FD_CS]
            mem64[dst + FD_CS] = val
            len += 1
            mem64[ac + AC_FIND_LEN] = len
        end
        ret
    end

// ============================================================================
// x86 & AArch64 Register Bit & Condition Helpers
// ============================================================================

align 4
d_bit32_tbl:
    dword 1<<0,  1<<1,  1<<2,  1<<3,  1<<4,  1<<5,  1<<6,  1<<7
    dword 1<<8,  1<<9,  1<<10, 1<<11, 1<<12, 1<<13, 1<<14, 1<<15
    dword 1<<16, 1<<17, 1<<18, 1<<19, 1<<20, 1<<21, 1<<22, 1<<23
    dword 1<<24, 1<<25, 1<<26, 1<<27, 1<<28, 1<<29, 1<<30, 1<<31

align 4
// x86_reg_bit(arg0=cls, arg1=num) -> ret0=bitmask
x86_reg_bit:
    do
        let cls @ abi.arg0, num @ abi.arg1, tbl @ abi.arg2, res @ abi.ret0
        if cls == x86_enc.XR_GP8H then
            num -= 4
            if num <u 4 then
                addr.near @tbl, d_bit32_tbl
                res = mem32[tbl + num * 4]
                ret
            end
            res = 0
            ret
        end
        if cls == x86_enc.XR_GP64 then
            if num <u 16 then
                addr.near @tbl, d_bit32_tbl
                res = mem32[tbl + num * 4]
                ret
            end
            res = 0
            ret
        end
        if cls == x86_enc.XR_GP32 then
            if num <u 16 then
                addr.near @tbl, d_bit32_tbl
                res = mem32[tbl + num * 4]
                ret
            end
            res = 0
            ret
        end
        if cls == x86_enc.XR_GP16 then
            if num <u 16 then
                addr.near @tbl, d_bit32_tbl
                res = mem32[tbl + num * 4]
                ret
            end
            res = 0
            ret
        end
        if cls == x86_enc.XR_GP8 then
            if num <u 16 then
                addr.near @tbl, d_bit32_tbl
                res = mem32[tbl + num * 4]
                ret
            end
        end
        res = 0
        ret
    end

// x86_op_read_regs(arg0=X86Op*) -> ret0=mask
x86_op_read_regs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, kind @ abi.arg2, r0 @ abi.ret0
        let op @ abi.s0, m @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            op = a0
            kind = mem64[op + x86_enc.XO_KIND]
            if kind == x86_enc.XOP_REG then
                a0 = mem64[op + x86_enc.XO_RCLS]
                a1 = mem64[op + x86_enc.XO_RNUM]
                invoke x86_reg_bit
            else
                if kind == x86_enc.XOP_MEM then
                    a0 = mem64[op + x86_enc.XO_BASE_CLS]
                    a1 = mem64[op + x86_enc.XO_BASE_NUM]
                    invoke x86_reg_bit
                    m = r0
                    a0 = mem64[op + x86_enc.XO_IDX_CLS]
                    a1 = mem64[op + x86_enc.XO_IDX_NUM]
                    invoke x86_reg_bit
                    r0 |= m
                else
                    r0 = 0
                end
            end
        end
        ret
    end

// x86_cc_read_flags(arg0=cc_str) -> ret0=XF_* mask (0 if not cc)
x86_cc_read_flags:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s @ abi.s0, tbl @ abi.s1, res @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s = a0
            res = 0
            addr.near @tbl, d_xcc_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                a0 = s
                invoke sys.streq
                if r0 ~= 0 then
                    res = mem64[tbl + 8]
                    break
                end
                tbl += 16
                a1 = mem64[tbl]
            end
            r0 = res
        end
        ret
    end

align 8
d_xcc_tbl:
    qword d_cc_z,   XF_ZF
    qword d_cc_e,   XF_ZF
    qword d_cc_nz,  XF_ZF
    qword d_cc_ne,  XF_ZF
    qword d_cc_c,   XF_CF
    qword d_cc_b,   XF_CF
    qword d_cc_nae, XF_CF
    qword d_cc_nc,  XF_CF
    qword d_cc_ae,  XF_CF
    qword d_cc_nb,  XF_CF
    qword d_cc_s,   XF_SF
    qword d_cc_ns,  XF_SF
    qword d_cc_o,   XF_OF
    qword d_cc_no,  XF_OF
    qword d_cc_p,   XF_PF
    qword d_cc_pe,  XF_PF
    qword d_cc_np,  XF_PF
    qword d_cc_po,  XF_PF
    qword d_cc_be,  XF_CF | XF_ZF
    qword d_cc_na,  XF_CF | XF_ZF
    qword d_cc_a,   XF_CF | XF_ZF
    qword d_cc_nbe, XF_CF | XF_ZF
    qword d_cc_l,   XF_SF | XF_OF
    qword d_cc_nge, XF_SF | XF_OF
    qword d_cc_ge,  XF_SF | XF_OF
    qword d_cc_nl,  XF_SF | XF_OF
    qword d_cc_le,  XF_ZF | XF_SF | XF_OF
    qword d_cc_ng,  XF_ZF | XF_SF | XF_OF
    qword d_cc_g,   XF_ZF | XF_SF | XF_OF
    qword d_cc_nle, XF_ZF | XF_SF | XF_OF
    qword 0, 0

d_cc_z:   byte "z",0
d_cc_e:   byte "e",0
d_cc_nz:  byte "nz",0
d_cc_ne:  byte "ne",0
d_cc_c:   byte "c",0
d_cc_b:   byte "b",0
d_cc_nae: byte "nae",0
d_cc_nc:  byte "nc",0
d_cc_ae:  byte "ae",0
d_cc_nb:  byte "nb",0
d_cc_s:   byte "s",0
d_cc_ns:  byte "ns",0
d_cc_o:   byte "o",0
d_cc_no:  byte "no",0
d_cc_p:   byte "p",0
d_cc_pe:  byte "pe",0
d_cc_np:  byte "np",0
d_cc_po:  byte "po",0
d_cc_be:  byte "be",0
d_cc_na:  byte "na",0
d_cc_a:   byte "a",0
d_cc_nbe: byte "nbe",0
d_cc_l:   byte "l",0
d_cc_nge: byte "nge",0
d_cc_ge:  byte "ge",0
d_cc_nl:  byte "nl",0
d_cc_le:  byte "le",0
d_cc_ng:  byte "ng",0
d_cc_g:   byte "g",0
d_cc_nle: byte "nle",0

align 4
// a64_reg_bit(arg0=cls, arg1=num) -> ret0=bitmask
a64_reg_bit:
    do
        let cls @ abi.arg0, num @ abi.arg1, tbl @ abi.arg2, res @ abi.ret0
        if cls == a64_enc.RCLS_SP then
            movi @res, 1 << 31
            ret
        end
        if cls == a64_enc.RCLS_WSP then
            movi @res, 1 << 31
            ret
        end
        if cls == a64_enc.RCLS_X then
            if num <u 31 then
                addr.near @tbl, d_bit32_tbl
                res = mem32[tbl + num * 4]
                ret
            end
            res = 0
            ret
        end
        if cls == a64_enc.RCLS_W then
            if num <u 31 then
                addr.near @tbl, d_bit32_tbl
                res = mem32[tbl + num * 4]
                ret
            end
        end
        res = 0
        ret
    end

// a64_op_read_regs(arg0=A64Op*) -> ret0=mask
a64_op_read_regs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, kind @ abi.arg2, tbl @ abi.arg3, r0 @ abi.ret0
        let op @ abi.s0, m @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            op = a0
            kind = mem64[op + a64_enc.AO_KIND]
            if kind == a64_enc.AOP_REG then
                a0 = mem64[op + a64_enc.AO_A]
                a1 = mem64[op + a64_enc.AO_B]
                invoke a64_reg_bit
            else
                if kind == a64_enc.AOP_MEM then
                    a1 = mem64[op + a64_enc.AO_B]
                    if a1 == 31 then
                        movi @m, 1 << 31
                    else
                        if a1 <u 31 then
                            addr.near @tbl, d_bit32_tbl
                            m = mem32[tbl + a1 * 4]
                        else
                            m = 0
                        end
                    end
                    kind = mem64[op + a64_enc.AO_A]
                    if kind == a64_enc.AMEM_REG then
                        a1 = mem64[op + a64_enc.AO_D]
                        if a1 <u 31 then
                            addr.near @tbl, d_bit32_tbl
                            kind = mem32[tbl + a1 * 4]
                            m |= kind
                        end
                    end
                    r0 = m
                else
                    r0 = 0
                end
            end
        end
        ret
    end

// a64_cond_read_flags(arg0=cond 0..15) -> ret0=AF_*
a64_cond_read_flags:
    do
        let cond @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
        if cond >=u 16 then
            res = AF_ALL
            ret
        end
        addr.near @tbl, d_acrf_tbl
        res = mem8[tbl + cond]
        ret
    end
d_acrf_tbl:
    byte AF_Z, AF_Z, AF_C, AF_C, AF_N, AF_N, AF_V, AF_V
    byte AF_C | AF_Z, AF_C | AF_Z, AF_N | AF_V, AF_N | AF_V
    byte AF_Z | AF_N | AF_V, AF_Z | AF_N | AF_V, 0, 0

// ============================================================================
// CFG Builder & Backward Flag/GPR Liveness
// ============================================================================

align 4
// analyze_a64_cfg_entry(arg0=A64Insn*, arg1=CfgRec*)
analyze_a64_cfg_entry:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg2, u1 @ abi.arg3
        let rec @ abi.s0, mnem @ abi.s1, nops @ abi.s2, ops @ abi.s3, idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: u64, mode: u64), align 16
            rec = a1
            nops = 0
            ops = 0
            // mode: 0=done, 1=esc, 2=set_esc_rf, 3=store_all, 4=rd_op0_rest
            t0 = 0
            mem64[stack + frame.mode] = t0
            if a0 == 0 then
                t0 = 1
                mem64[stack + frame.mode] = t0
            else
                mnem = mem64[a0 + a64_enc.AI_MNEM]
                if mnem == 0 then
                    t0 = 1
                    mem64[stack + frame.mode] = t0
                else
                    nops = mem64[a0 + a64_enc.AI_NOPS]
                    ops = a0
                    ops += a64_enc.AI_OPS

                    // ret
                    a0 = mnem
                    addr.near @a1, m_ret
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = CFM_ESCAPES | CFM_RET
                        mem64[rec + CF_META] = t0
                        t0 = 2
                        mem64[stack + frame.mode] = t0
                    else
                        // bl
                        a0 = mnem
                        addr.near @a1, m_bl
                        invoke sys.streq
                        if r0 ~= 0 then
                            t0 = CFM_ESCAPES | CFM_CALL
                            mem64[rec + CF_META] = t0
                            if nops == 1 then
                                t0 = mem64[ops + a64_enc.AO_KIND]
                                if t0 == a64_enc.AOP_IMM then
                                    t0 = mem64[ops + a64_enc.AO_E]
                                    mem64[rec + CF_BRTGT] = t0
                                end
                            end
                            t0 = 2
                            mem64[stack + frame.mode] = t0
                        else
                            // b
                            a0 = mnem
                            addr.near @a1, m_b
                            invoke sys.streq
                            if r0 ~= 0 then
                                if nops == 1 then
                                    t0 = mem64[ops + a64_enc.AO_KIND]
                                    if t0 == a64_enc.AOP_IMM then
                                        t0 = CFM_UNCOND
                                        mem64[rec + CF_META] = t0
                                        t0 = mem64[ops + a64_enc.AO_E]
                                        mem64[rec + CF_BRTGT] = t0
                                    else
                                        t0 = 1
                                        mem64[stack + frame.mode] = t0
                                    end
                                else
                                    t0 = 1
                                    mem64[stack + frame.mode] = t0
                                end
                            else
                                // b.<cc>
                                u0 = mem8[mnem]
                                u1 = mem8[mnem + 1]
                                if u0 == 'b' then
                                    if u1 == '.' then
                                        t0 = 1
                                    else
                                        t0 = 0
                                    end
                                else
                                    t0 = 0
                                end
                                if t0 ~= 0 then
                                    if nops == 1 then
                                        t0 = mem64[ops + a64_enc.AO_KIND]
                                        if t0 == a64_enc.AOP_IMM then
                                            a0 = mnem
                                            a0 += 2
                                            invoke a64_enc.parse_cond
                                            if r0 >=s 0 then
                                                a0 := r0
                                                invoke a64_cond_read_flags
                                                mem64[rec + CF_RFLAGS] = r0
                                                t0 = CFM_COND
                                                mem64[rec + CF_META] = t0
                                                t0 = mem64[ops + a64_enc.AO_E]
                                                mem64[rec + CF_BRTGT] = t0
                                            else
                                                t0 = 1
                                                mem64[stack + frame.mode] = t0
                                            end
                                        else
                                            t0 = 1
                                            mem64[stack + frame.mode] = t0
                                        end
                                    else
                                        t0 = 1
                                        mem64[stack + frame.mode] = t0
                                    end
                                else
                                    // cbz / cbnz
                                    a0 = mnem
                                    addr.near @a1, m_cbz
                                    invoke sys.streq
                                    if r0 == 0 then
                                        a0 = mnem
                                        addr.near @a1, m_cbnz
                                        invoke sys.streq
                                    end
                                    if r0 ~= 0 then
                                        if nops == 2 then
                                            t0 = ops
                                            t0 += a64_enc.AO_SIZE
                                            t1 = mem64[t0 + a64_enc.AO_KIND]
                                            if t1 == a64_enc.AOP_IMM then
                                                t1 = mem64[t0 + a64_enc.AO_E]
                                                mem64[rec + CF_BRTGT] = t1
                                                a0 = ops
                                                invoke a64_op_read_regs
                                                mem64[rec + CF_RREGS] = r0
                                                t0 = CFM_COND
                                                mem64[rec + CF_META] = t0
                                            else
                                                t0 = 1
                                                mem64[stack + frame.mode] = t0
                                            end
                                        else
                                            t0 = 1
                                            mem64[stack + frame.mode] = t0
                                        end
                                    else
                                        // tbz / tbnz
                                        a0 = mnem
                                        addr.near @a1, m_tbz
                                        invoke sys.streq
                                        if r0 == 0 then
                                            a0 = mnem
                                            addr.near @a1, m_tbnz
                                            invoke sys.streq
                                        end
                                        if r0 ~= 0 then
                                            if nops == 3 then
                                                t0 = ops
                                                t0 += AO_SIZE2
                                                t1 = mem64[t0 + a64_enc.AO_KIND]
                                                if t1 == a64_enc.AOP_IMM then
                                                    t1 = mem64[t0 + a64_enc.AO_E]
                                                    mem64[rec + CF_BRTGT] = t1
                                                    a0 = ops
                                                    invoke a64_op_read_regs
                                                    mem64[rec + CF_RREGS] = r0
                                                    t0 = CFM_COND
                                                    mem64[rec + CF_META] = t0
                                                else
                                                    t0 = 1
                                                    mem64[stack + frame.mode] = t0
                                                end
                                            else
                                                t0 = 1
                                                mem64[stack + frame.mode] = t0
                                            end
                                        else
                                            // cmp / cmn / tst
                                            a0 = mnem
                                            addr.near @a1, m_cmp
                                            invoke sys.streq
                                            if r0 == 0 then
                                                a0 = mnem
                                                addr.near @a1, m_cmn
                                                invoke sys.streq
                                            end
                                            if r0 == 0 then
                                                a0 = mnem
                                                addr.near @a1, m_tst
                                                invoke sys.streq
                                            end
                                            if r0 ~= 0 then
                                                t0 = AF_ALL
                                                mem64[rec + CF_KFLAGS] = t0
                                                t0 = 3
                                                mem64[stack + frame.mode] = t0
                                            else
                                                // adds / subs / ands / bics / negs
                                                addr.near @idx, d_aa_falu_tbl
                                                t0 = 0
                                                a1 = mem64[idx]
                                                while a1 ~= 0 do
                                                    a0 = mnem
                                                    invoke sys.streq
                                                    if r0 ~= 0 then
                                                        t0 = 1
                                                        break
                                                    end
                                                    idx += 8
                                                    a1 = mem64[idx]
                                                end
                                                if t0 ~= 0 then
                                                    t0 = AF_ALL
                                                    mem64[rec + CF_KFLAGS] = t0
                                                    t0 = 4
                                                    mem64[stack + frame.mode] = t0
                                                else
                                                    // csel / csinc / ...
                                                    addr.near @idx, d_aa_csel_tbl
                                                    t0 = 0
                                                    a1 = mem64[idx]
                                                    while a1 ~= 0 do
                                                        a0 = mnem
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            t0 = 1
                                                            break
                                                        end
                                                        idx += 8
                                                        a1 = mem64[idx]
                                                    end
                                                    if t0 ~= 0 then
                                                        if nops == 0 then
                                                            t0 = 1
                                                            mem64[stack + frame.mode] = t0
                                                        else
                                                            t0 = nops
                                                            t0 -= 1
                                                            t1 = a64_enc.AO_SIZE
                                                            t0 *= t1
                                                            t0 += ops
                                                            t1 = mem64[t0 + a64_enc.AO_KIND]
                                                            if t1 == a64_enc.AOP_COND then
                                                                a0 = mem64[t0 + a64_enc.AO_A]
                                                                invoke a64_cond_read_flags
                                                                mem64[rec + CF_RFLAGS] = r0
                                                                t0 = 4
                                                                mem64[stack + frame.mode] = t0
                                                            else
                                                                t0 = 1
                                                                mem64[stack + frame.mode] = t0
                                                            end
                                                        end
                                                    else
                                                        // movk
                                                        a0 = mnem
                                                        addr.near @a1, d_m_movk
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            if nops ~= 0 then
                                                                a0 = ops
                                                                invoke a64_op_read_regs
                                                                mem64[rec + CF_RREGS] = r0
                                                            end
                                                        else
                                                            // ldp
                                                            a0 = mnem
                                                            addr.near @a1, m_ldp
                                                            invoke sys.streq
                                                            if r0 ~= 0 then
                                                                if nops >=s 3 then
                                                                    a0 = ops
                                                                    invoke a64_op_read_regs
                                                                    idx = r0
                                                                    a0 = ops
                                                                    a0 += a64_enc.AO_SIZE
                                                                    invoke a64_op_read_regs
                                                                    r0 |= idx
                                                                    mem64[rec + CF_WREGS] = r0
                                                                    a0 = ops
                                                                    a0 += AO_SIZE2
                                                                    invoke a64_op_read_regs
                                                                    mem64[rec + CF_RREGS] = r0
                                                                end
                                                            else
                                                                // stp / str / strb / strh / stur
                                                                addr.near @idx, d_aa_store_tbl
                                                                t0 = 0
                                                                a1 = mem64[idx]
                                                                while a1 ~= 0 do
                                                                    a0 = mnem
                                                                    invoke sys.streq
                                                                    if r0 ~= 0 then
                                                                        t0 = 1
                                                                        break
                                                                    end
                                                                    idx += 8
                                                                    a1 = mem64[idx]
                                                                end
                                                                if t0 ~= 0 then
                                                                    t0 = 3
                                                                    mem64[stack + frame.mode] = t0
                                                                else
                                                                    // nop
                                                                    a0 = mnem
                                                                    addr.near @a1, m_nop
                                                                    invoke sys.streq
                                                                    if r0 == 0 then
                                                                        // pure flag-preserving ALU / loads
                                                                        addr.near @idx, d_aa_pure_tbl
                                                                        t0 = 0
                                                                        a1 = mem64[idx]
                                                                        while a1 ~= 0 do
                                                                            a0 = mnem
                                                                            invoke sys.streq
                                                                            if r0 ~= 0 then
                                                                                t0 = 1
                                                                                break
                                                                            end
                                                                            idx += 8
                                                                            a1 = mem64[idx]
                                                                        end
                                                                        if t0 ~= 0 then
                                                                            t0 = 4
                                                                            mem64[stack + frame.mode] = t0
                                                                        else
                                                                            t0 = 1
                                                                            mem64[stack + frame.mode] = t0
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
                                end
                            end
                        end
                    end
                end
            end

            t0 = mem64[stack + frame.mode]
            if t0 == 3 then
                // store_all / cmp: read all ops
                t0 = 0
                mem64[stack + frame.acc] = t0
                idx = 0
                while idx <s nops do
                    a0 = idx
                    t1 = a64_enc.AO_SIZE
                    a0 *= t1
                    a0 += ops
                    invoke a64_op_read_regs
                    t0 = mem64[stack + frame.acc]
                    t0 |= r0
                    mem64[stack + frame.acc] = t0
                    idx += 1
                end
                t0 = mem64[stack + frame.acc]
                mem64[rec + CF_RREGS] = t0
            else
                if t0 == 4 then
                    // rd_op0_rest: write op0, read ops[1..nops-1]
                    if nops ~= 0 then
                        a0 = ops
                        invoke a64_op_read_regs
                        mem64[rec + CF_WREGS] = r0
                        t0 = 0
                        mem64[stack + frame.acc] = t0
                        idx = 1
                        while idx <s nops do
                            a0 = idx
                            t1 = a64_enc.AO_SIZE
                            a0 *= t1
                            a0 += ops
                            invoke a64_op_read_regs
                            t0 = mem64[stack + frame.acc]
                            t0 |= r0
                            mem64[stack + frame.acc] = t0
                            idx += 1
                        end
                        t0 = mem64[stack + frame.acc]
                        mem64[rec + CF_RREGS] = t0
                    end
                else
                    if t0 == 1 then
                        t1 = CFM_ESCAPES
                        mem64[rec + CF_META] = t1
                    end
                    if t0 ~= 0 then
                        // mode 1 or 2: set_esc_rf
                        t1 = AF_ALL
                        mem64[rec + CF_RFLAGS] = t1
                        movi @t1, AREG_ALL
                        mem64[rec + CF_RREGS] = t1
                    end
                end
            end
        end
        ret
    end

align 8
d_aa_falu_tbl:
    qword m_adds, m_subs, m_ands, m_bics, m_negs, 0
d_aa_csel_tbl:
    qword d_m_csel, d_m_csinc, d_m_csinv, d_m_csneg, d_m_cset, d_m_csetm
    qword d_m_cinc, d_m_cinv, d_m_cneg, 0
d_aa_store_tbl:
    qword m_stp, m_str, m_strb, m_strh, m_stur, 0
d_aa_pure_tbl:
    qword m_add, m_sub, m_and, d_m_orr, d_m_eor, d_m_bic, d_m_orn, d_m_eon
    qword d_m_mvn, d_m_neg, m_mov, d_m_movz, d_m_movn, d_m_adr, d_m_adrp
    qword d_m_lsl, d_m_lsr, d_m_asr, d_m_ror, m_mul, d_m_mneg, d_m_madd, d_m_msub
    qword d_m_udiv, d_m_sdiv, d_m_rbit, d_m_rev, d_m_rev16, d_m_rev32, d_m_clz, d_m_cls
    qword d_m_sxtb, d_m_sxth, d_m_sxtw, d_m_uxtb, d_m_uxth
    qword m_ldr, m_ldrb, m_ldrh, d_m_ldrsb, d_m_ldrsh, m_ldrsw, m_ldur
    qword 0

m_ret:   byte "ret",0
m_bl:    byte "bl",0
m_b:     byte "b",0
m_cbz:   byte "cbz",0
m_cbnz:  byte "cbnz",0
m_tbz:   byte "tbz",0
m_tbnz:  byte "tbnz",0
m_cmp:   byte "cmp",0
m_cmn:   byte "cmn",0
m_tst:   byte "tst",0
m_adds:  byte "adds",0
m_subs:  byte "subs",0
m_ands:  byte "ands",0
m_bics:  byte "bics",0
m_negs:  byte "negs",0
d_m_csel:  byte "csel",0
d_m_csinc: byte "csinc",0
d_m_csinv: byte "csinv",0
d_m_csneg: byte "csneg",0
d_m_cset:  byte "cset",0
d_m_csetm: byte "csetm",0
d_m_cinc:  byte "cinc",0
d_m_cinv:  byte "cinv",0
d_m_cneg:  byte "cneg",0
d_m_movk:  byte "movk",0
m_ldp:   byte "ldp",0
m_stp:   byte "stp",0
m_str:   byte "str",0
m_strb:  byte "strb",0
m_strh:  byte "strh",0
m_stur:  byte "stur",0
m_nop:   byte "nop",0
m_add:   byte "add",0
m_sub:   byte "sub",0
m_and:   byte "and",0
d_m_orr:   byte "orr",0
d_m_eor:   byte "eor",0
d_m_bic:   byte "bic",0
d_m_orn:   byte "orn",0
d_m_eon:   byte "eon",0
d_m_mvn:   byte "mvn",0
d_m_neg:   byte "neg",0
m_mov:   byte "mov",0
d_m_movz:  byte "movz",0
d_m_movn:  byte "movn",0
d_m_adr:   byte "adr",0
d_m_adrp:  byte "adrp",0
d_m_lsl:   byte "lsl",0
d_m_lsr:   byte "lsr",0
d_m_asr:   byte "asr",0
d_m_ror:   byte "ror",0
m_mul:   byte "mul",0
d_m_mneg:  byte "mneg",0
d_m_madd:  byte "madd",0
d_m_msub:  byte "msub",0
d_m_udiv:  byte "udiv",0
d_m_sdiv:  byte "sdiv",0
d_m_rbit:  byte "rbit",0
d_m_rev:   byte "rev",0
d_m_rev16: byte "rev16",0
d_m_rev32: byte "rev32",0
d_m_clz:   byte "clz",0
d_m_cls:   byte "cls",0
d_m_sxtb:  byte "sxtb",0
d_m_sxth:  byte "sxth",0
d_m_sxtw:  byte "sxtw",0
d_m_uxtb:  byte "uxtb",0
d_m_uxth:  byte "uxth",0
m_ldr:   byte "ldr",0
m_ldrb:  byte "ldrb",0
m_ldrh:  byte "ldrh",0
d_m_ldrsb: byte "ldrsb",0
d_m_ldrsh: byte "ldrsh",0
m_ldrsw: byte "ldrsw",0
m_ldur:  byte "ldur",0

align 4
// analyze_x86_cfg_entry(arg0=X86Insn*, arg1=CfgRec*)
analyze_x86_cfg_entry:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg2, u1 @ abi.arg3
        let rec @ abi.s0, mnem @ abi.s1, nops @ abi.s2, ops @ abi.s3, aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mode: u64), align 16
            rec = a1
            nops = 0
            ops = 0
            // mode: 0=done, 1=esc, 2=set_esc_rf, 3=kill_all_read_2
            t0 = 0
            mem64[stack + frame.mode] = t0
            if a0 == 0 then
                t0 = 1
                mem64[stack + frame.mode] = t0
            else
                mnem = mem64[a0 + x86_enc.XI_MNEM]
                if mnem == 0 then
                    t0 = 1
                    mem64[stack + frame.mode] = t0
                else
                    nops = mem64[a0 + x86_enc.XI_NOPS]
                    ops = a0
                    ops += x86_enc.XI_OPS

                    // ret
                    a0 = mnem
                    addr.near @a1, m_ret
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = CFM_ESCAPES | CFM_RET
                        mem64[rec + CF_META] = t0
                        t0 = 2
                        mem64[stack + frame.mode] = t0
                    else
                        // call
                        a0 = mnem
                        addr.near @a1, xm_call
                        invoke sys.streq
                        if r0 ~= 0 then
                            t0 = CFM_ESCAPES | CFM_CALL
                            mem64[rec + CF_META] = t0
                            if nops == 1 then
                                t0 = mem64[ops + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_IMM then
                                    t0 = mem64[ops + x86_enc.XO_BASE_CLS]
                                    mem64[rec + CF_BRTGT] = t0
                                end
                            end
                            t0 = 2
                            mem64[stack + frame.mode] = t0
                        else
                            // jmp
                            a0 = mnem
                            addr.near @a1, xm_jmp
                            invoke sys.streq
                            if r0 ~= 0 then
                                if nops == 1 then
                                    t0 = mem64[ops + x86_enc.XO_KIND]
                                    if t0 == x86_enc.XOP_IMM then
                                        t0 = CFM_UNCOND
                                        mem64[rec + CF_META] = t0
                                        t0 = mem64[ops + x86_enc.XO_BASE_CLS]
                                        mem64[rec + CF_BRTGT] = t0
                                    else
                                        t0 = 1
                                        mem64[stack + frame.mode] = t0
                                    end
                                else
                                    t0 = 1
                                    mem64[stack + frame.mode] = t0
                                end
                            else
                                // j<cc>
                                aux = 0
                                u0 = mem8[mnem]
                                if u0 == 'j' then
                                    if nops == 1 then
                                        t0 = mem64[ops + x86_enc.XO_KIND]
                                        if t0 == x86_enc.XOP_IMM then
                                            a0 = mnem
                                            a0 += 1
                                            invoke x86_cc_read_flags
                                            if r0 ~= 0 then
                                                mem64[rec + CF_RFLAGS] = r0
                                                t0 = CFM_COND
                                                mem64[rec + CF_META] = t0
                                                t0 = mem64[ops + x86_enc.XO_BASE_CLS]
                                                mem64[rec + CF_BRTGT] = t0
                                                aux = 1
                                            end
                                        end
                                    end
                                end
                                if aux == 0 then
                                    // set<cc>
                                    a0 = mnem
                                    addr.near @a1, xm_set
                                    invoke str_has_prefix
                                    if r0 ~= 0 then
                                        a0 = mnem
                                        a0 += 3
                                        invoke x86_cc_read_flags
                                        if r0 ~= 0 then
                                            mem64[rec + CF_RFLAGS] = r0
                                            if nops ~= 0 then
                                                a0 = ops
                                                invoke x86_op_read_regs
                                                mem64[rec + CF_RREGS] = r0
                                            end
                                            aux = 1
                                        end
                                    end
                                end
                                if aux == 0 then
                                    // cmov<cc>
                                    a0 = mnem
                                    addr.near @a1, xm_cmov
                                    invoke str_has_prefix
                                    if r0 ~= 0 then
                                        a0 = mnem
                                        a0 += 4
                                        invoke x86_cc_read_flags
                                        if r0 ~= 0 then
                                            mem64[rec + CF_RFLAGS] = r0
                                            if nops == 2 then
                                                a0 = ops
                                                invoke x86_op_read_regs
                                                aux = r0
                                                a0 = ops
                                                a0 += x86_enc.XO_SIZE
                                                invoke x86_op_read_regs
                                                r0 |= aux
                                                mem64[rec + CF_RREGS] = r0
                                            end
                                            aux = 1
                                        end
                                    end
                                end
                                if aux == 0 then
                                    // mov / movzx / movsx / movsxd / lea
                                    addr.near @aux, d_ax_mov_tbl
                                    t0 = 0
                                    a1 = mem64[aux]
                                    while a1 ~= 0 do
                                        a0 = mnem
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = 1
                                            break
                                        end
                                        aux += 8
                                        a1 = mem64[aux]
                                    end
                                    if t0 ~= 0 then
                                        if nops == 2 then
                                            a0 = ops
                                            a0 += x86_enc.XO_SIZE
                                            invoke x86_op_read_regs
                                            aux = r0
                                            t0 = mem64[ops + x86_enc.XO_KIND]
                                            if t0 == x86_enc.XOP_REG then
                                                a0 = mem64[ops + x86_enc.XO_RCLS]
                                                a1 = mem64[ops + x86_enc.XO_RNUM]
                                                if a0 == x86_enc.XR_GP64 then
                                                    invoke x86_reg_bit
                                                    mem64[rec + CF_WREGS] = r0
                                                    mem64[rec + CF_RREGS] = aux
                                                else
                                                    if a0 == x86_enc.XR_GP32 then
                                                        invoke x86_reg_bit
                                                        mem64[rec + CF_WREGS] = r0
                                                        mem64[rec + CF_RREGS] = aux
                                                    else
                                                        invoke x86_reg_bit
                                                        aux |= r0
                                                        mem64[rec + CF_RREGS] = aux
                                                    end
                                                end
                                            else
                                                a0 = ops
                                                invoke x86_op_read_regs
                                                aux |= r0
                                                mem64[rec + CF_RREGS] = aux
                                            end
                                        end
                                        aux = 1
                                    else
                                        aux = 0
                                    end
                                end
                                if aux == 0 then
                                    // push
                                    a0 = mnem
                                    addr.near @a1, xm_push
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        aux = 1 << 4
                                        if nops ~= 0 then
                                            a0 = ops
                                            invoke x86_op_read_regs
                                            aux |= r0
                                        end
                                        mem64[rec + CF_RREGS] = aux
                                        aux = 1
                                    end
                                end
                                if aux == 0 then
                                    // pop
                                    a0 = mnem
                                    addr.near @a1, xm_pop
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        t0 = 1 << 4
                                        mem64[rec + CF_RREGS] = t0
                                        if nops ~= 0 then
                                            t0 = mem64[ops + x86_enc.XO_KIND]
                                            if t0 == x86_enc.XOP_REG then
                                                a0 = mem64[ops + x86_enc.XO_RCLS]
                                                a1 = mem64[ops + x86_enc.XO_RNUM]
                                                invoke x86_reg_bit
                                                mem64[rec + CF_WREGS] = r0
                                            end
                                        end
                                        aux = 1
                                    end
                                end
                                if aux == 0 then
                                    // nop
                                    a0 = mnem
                                    addr.near @a1, m_nop
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        aux = 1
                                    end
                                end
                                if aux == 0 then
                                    // cmp / test / add / sub / and / or
                                    addr.near @aux, d_ax_alu_tbl
                                    t0 = 0
                                    a1 = mem64[aux]
                                    while a1 ~= 0 do
                                        a0 = mnem
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = 1
                                            break
                                        end
                                        aux += 8
                                        a1 = mem64[aux]
                                    end
                                    if t0 ~= 0 then
                                        t0 = 3
                                        mem64[stack + frame.mode] = t0
                                        aux = 1
                                    else
                                        aux = 0
                                    end
                                end
                                if aux == 0 then
                                    // xor (with self-xor zero-idiom)
                                    a0 = mnem
                                    addr.near @a1, d_xm_xor
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        t0 = 3
                                        if nops == 2 then
                                            u0 = mem64[ops + x86_enc.XO_KIND]
                                            if u0 == x86_enc.XOP_REG then
                                                t1 = ops
                                                t1 += x86_enc.XO_SIZE
                                                u0 = mem64[t1 + x86_enc.XO_KIND]
                                                if u0 == x86_enc.XOP_REG then
                                                    u0 = mem64[ops + x86_enc.XO_RCLS]
                                                    u1 = mem64[t1 + x86_enc.XO_RCLS]
                                                    if u0 == u1 then
                                                        a0 = mem64[ops + x86_enc.XO_RNUM]
                                                        a1 = mem64[t1 + x86_enc.XO_RNUM]
                                                        if a0 == a1 then
                                                            if u0 == x86_enc.XR_GP32 then
                                                                t0 = 0
                                                            else
                                                                if u0 == x86_enc.XR_GP64 then
                                                                    t0 = 0
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                        if t0 == 0 then
                                            t1 = XF_ALL
                                            mem64[rec + CF_KFLAGS] = t1
                                        else
                                            mem64[stack + frame.mode] = t0
                                        end
                                        aux = 1
                                    end
                                end
                                if aux == 0 then
                                    // inc / dec
                                    a0 = mnem
                                    addr.near @a1, d_xm_inc
                                    invoke sys.streq
                                    if r0 == 0 then
                                        a0 = mnem
                                        addr.near @a1, d_xm_dec
                                        invoke sys.streq
                                    end
                                    if r0 ~= 0 then
                                        t0 = XF_PF | XF_AF | XF_ZF | XF_SF | XF_OF
                                        mem64[rec + CF_KFLAGS] = t0
                                        if nops ~= 0 then
                                            a0 = ops
                                            invoke x86_op_read_regs
                                            mem64[rec + CF_RREGS] = r0
                                        end
                                    else
                                        t0 = 1
                                        mem64[stack + frame.mode] = t0
                                    end
                                end
                            end
                        end
                    end
                end
            end

            t0 = mem64[stack + frame.mode]
            if t0 == 3 then
                t1 = XF_ALL
                mem64[rec + CF_KFLAGS] = t1
                if nops == 2 then
                    a0 = ops
                    invoke x86_op_read_regs
                    aux = r0
                    a0 = ops
                    a0 += x86_enc.XO_SIZE
                    invoke x86_op_read_regs
                    r0 |= aux
                    mem64[rec + CF_RREGS] = r0
                end
            else
                if t0 == 1 then
                    t1 = CFM_ESCAPES
                    mem64[rec + CF_META] = t1
                end
                if t0 ~= 0 then
                    t1 = XF_ALL
                    mem64[rec + CF_RFLAGS] = t1
                    t1 = XREG_ALL
                    mem64[rec + CF_RREGS] = t1
                end
            end
        end
        ret
    end

align 8
d_ax_mov_tbl:
    qword m_mov, xm_movzx, xm_movsx, xm_movsxd, xm_lea, 0
d_ax_alu_tbl:
    qword m_cmp, xm_test, m_add, m_sub, m_and, d_xm_or, 0

xm_call:   byte "call",0
xm_jmp:    byte "jmp",0
xm_set:    byte "set",0
xm_cmov:   byte "cmov",0
xm_movzx:  byte "movzx",0
xm_movsx:  byte "movsx",0
xm_movsxd: byte "movsxd",0
xm_lea:    byte "lea",0
xm_push:   byte "push",0
xm_pop:    byte "pop",0
xm_test:   byte "test",0
d_xm_or:     byte "or",0
d_xm_xor:    byte "xor",0
d_xm_inc:    byte "inc",0
d_xm_dec:    byte "dec",0

align 4
// build_cfg(arg0=AdviseCtx*)
build_cfg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let u0 @ abi.arg2, u1 @ abi.arg3, u2 @ abi.arg4, u3 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym_len: u64, s2s: u64, arch: u64, all_f: u64, all_r: u64, rec_sp: u64, st_sp: u64, iter: u64, out_f: u64, out_r: u64), align 16
            ctx = a0
            stmt_len = mem64[state + kyogre.ST_STMT_LEN]
            t0 = mem64[state + kyogre.ST_SYM_LEN]
            mem64[stack + frame.sym_len] = t0

            // Allocate sym_to_stmt[sym_len + 1]
            a0 = t0
            a0 += 1
            a0 <<= 3
            invoke sys.alloc
            aux = r0
            mem64[stack + frame.s2s] = aux
            mem64[ctx + AC_SYM2STMT] = aux
            t0 = mem64[stack + frame.sym_len]
            t1 = -1
            idx = 0
            while idx <s t0 do
                mem64[aux + idx * 8] = t1
                idx += 1
            end

            idx = 0
            while idx <s stmt_len do
                a0 = idx
                invoke core.stmt_ptr
                t0 = mem64[r0 + kyogre.SN_KIND]
                if t0 == 0 then
                    t0 = mem64[r0 + kyogre.SN_ARG1]
                    t1 = mem64[stack + frame.sym_len]
                    if t0 >=s 0 then
                        if t0 <s t1 then
                            mem64[aux + t0 * 8] = idx
                        end
                    end
                end
                idx += 1
            end

            // Allocate cfg[stmt_len + 1]
            a0 = stmt_len
            a0 += 1
            t0 = CF_SIZE
            a0 *= t0
            invoke sys.alloc
            cfg = r0
            mem64[ctx + AC_CFG] = cfg

            t0 = mem64[state + kyogre.ST_ARCH]
            mem64[stack + frame.arch] = t0
            if t0 == kyogre.ARCH_AARCH64 then
                t1 = AF_ALL
                mem64[stack + frame.all_f] = t1
                movi @t1, AREG_ALL
                mem64[stack + frame.all_r] = t1
            else
                t1 = XF_ALL
                mem64[stack + frame.all_f] = t1
                t1 = XREG_ALL
                mem64[stack + frame.all_r] = t1
            end

            // Pass 1: initialize CFG entries & edges
            idx = 0
            while idx <s stmt_len do
                t0 = idx
                t1 = CF_SIZE
                t0 *= t1
                t0 += cfg
                mem64[stack + frame.rec_sp] = t0
                t1 = -1
                mem64[t0 + CF_SUCC0] = t1
                mem64[t0 + CF_SUCC1] = t1

                a0 = idx
                invoke core.stmt_ptr
                mem64[stack + frame.st_sp] = r0
                t0 = mem64[r0 + kyogre.SN_KIND]
                if t0 == 0 then
                    // STMT_LABEL -> fallthrough
                    u0 = 1
                else
                    if t0 == kyogre.STMT_ANCHOR then
                        u0 = 1
                    else
                        if t0 == kyogre.STMT_INSN then
                            a0 = mem64[r0 + kyogre.SN_ARG1]
                            a1 = mem64[stack + frame.rec_sp]
                            t1 = mem64[stack + frame.arch]
                            if t1 == kyogre.ARCH_AARCH64 then
                                invoke analyze_a64_cfg_entry
                            else
                                invoke analyze_x86_cfg_entry
                            end
                            t0 = mem64[stack + frame.rec_sp]
                            t1 = mem64[t0 + CF_META]
                            u1 = t1
                            u1 &= CFM_ESCAPES
                            if u1 ~= 0 then
                                u0 = 0
                            else
                                u1 = t1
                                u1 &= CFM_UNCOND
                                if u1 ~= 0 then
                                    u0 = 2
                                else
                                    u1 = t1
                                    u1 &= CFM_COND
                                    if u1 ~= 0 then
                                        u0 = 3
                                    else
                                        u0 = 1
                                    end
                                end
                            end
                        else
                            // non-insn -> escapes
                            t0 = mem64[stack + frame.rec_sp]
                            t1 = CFM_ESCAPES
                            mem64[t0 + CF_META] = t1
                            t1 = mem64[stack + frame.all_f]
                            mem64[t0 + CF_RFLAGS] = t1
                            t1 = mem64[stack + frame.all_r]
                            mem64[t0 + CF_RREGS] = t1
                            u0 = 0
                        end
                    end
                end

                if u0 == 1 then
                    // fallthrough
                    t1 = idx
                    t1 += 1
                    if t1 <s stmt_len then
                        t0 = mem64[stack + frame.rec_sp]
                        mem64[t0 + CF_SUCC0] = t1
                    end
                else
                    if u0 == 2 then
                        // uncond branch
                        a0 = mem64[stack + frame.st_sp]
                        t0 = mem64[stack + frame.rec_sp]
                        a1 = mem64[t0 + CF_BRTGT]
                        invoke resolve_expr_to_label_sym
                        u1 = 1
                        if r0 >=s 0 then
                            t1 = mem64[aux + r0 * 8]
                            if t1 >=s 0 then
                                t0 = mem64[stack + frame.rec_sp]
                                mem64[t0 + CF_SUCC0] = t1
                                u2 = t1
                                u3 = CF_SIZE
                                u2 *= u3
                                u2 += cfg
                                u3 = mem64[u2 + CF_INBR]
                                u3 += 1
                                mem64[u2 + CF_INBR] = u3
                                u1 = 0
                            end
                        end
                        if u1 ~= 0 then
                            t0 = mem64[stack + frame.rec_sp]
                            t1 = CFM_ESCAPES
                            mem64[t0 + CF_META] = t1
                            t1 = mem64[stack + frame.all_f]
                            mem64[t0 + CF_RFLAGS] = t1
                            t1 = mem64[stack + frame.all_r]
                            mem64[t0 + CF_RREGS] = t1
                        end
                    else
                        if u0 == 3 then
                            // cond branch
                            t1 = idx
                            t1 += 1
                            if t1 <s stmt_len then
                                t0 = mem64[stack + frame.rec_sp]
                                mem64[t0 + CF_SUCC0] = t1
                            end
                            a0 = mem64[stack + frame.st_sp]
                            t0 = mem64[stack + frame.rec_sp]
                            a1 = mem64[t0 + CF_BRTGT]
                            invoke resolve_expr_to_label_sym
                            u1 = 1
                            if r0 >=s 0 then
                                t1 = mem64[aux + r0 * 8]
                                if t1 >=s 0 then
                                    t0 = mem64[stack + frame.rec_sp]
                                    mem64[t0 + CF_SUCC1] = t1
                                    u2 = t1
                                    u3 = CF_SIZE
                                    u2 *= u3
                                    u2 += cfg
                                    u3 = mem64[u2 + CF_INBR]
                                    u3 += 1
                                    mem64[u2 + CF_INBR] = u3
                                    u1 = 0
                                end
                            end
                            if u1 ~= 0 then
                                t0 = mem64[stack + frame.rec_sp]
                                t1 = CFM_ESCAPES
                                mem64[t0 + CF_META] = t1
                                t1 = mem64[stack + frame.all_f]
                                mem64[t0 + CF_RFLAGS] = t1
                                t1 = mem64[stack + frame.all_r]
                                mem64[t0 + CF_RREGS] = t1
                            end
                        end
                    end
                end
                idx += 1
            end

            // Pass 2: backward flag/GPR liveness fixed point (max 128 iterations)
            t0 = 0
            mem64[stack + frame.iter] = t0
            aux = 1
            while aux ~= 0 do
                t0 = mem64[stack + frame.iter]
                if t0 >=s 128 then
                    break
                end
                t0 += 1
                mem64[stack + frame.iter] = t0
                aux = 0
                idx = stmt_len
                while idx ~= 0 do
                    idx -= 1
                    t0 = idx
                    t1 = CF_SIZE
                    t0 *= t1
                    t0 += cfg
                    mem64[stack + frame.rec_sp] = t0
                    a0 = idx
                    invoke core.stmt_ptr
                    t1 = mem64[r0 + kyogre.SN_KIND]
                    t0 = mem64[stack + frame.rec_sp]
                    if t1 == 0 then
                        u0 = 1
                    else
                        if t1 == kyogre.STMT_ANCHOR then
                            u0 = 1
                        else
                            if t1 == kyogre.STMT_INSN then
                                u1 = mem64[t0 + CF_META]
                                u2 = u1
                                u2 &= CFM_ESCAPES
                                if u2 ~= 0 then
                                    u0 = 2
                                else
                                    u0 = 0
                                end
                            else
                                u0 = 2
                            end
                        end
                    end

                    if u0 == 0 then
                        // normal insn
                        u2 = mem64[t0 + CF_SUCC0]
                        if u2 >=s 0 then
                            u3 = CF_SIZE
                            u2 *= u3
                            u2 += cfg
                            u3 = mem32[u2 + CF_LIVE_F]
                            mem64[stack + frame.out_f] = u3
                            u3 = mem32[u2 + CF_LIVE_R]
                            mem64[stack + frame.out_r] = u3
                        else
                            u3 = mem64[stack + frame.all_f]
                            mem64[stack + frame.out_f] = u3
                            u3 = mem64[stack + frame.all_r]
                            mem64[stack + frame.out_r] = u3
                        end
                        u2 = mem64[t0 + CF_META]
                        u2 &= CFM_COND
                        if u2 ~= 0 then
                            u2 = mem64[t0 + CF_SUCC1]
                            if u2 >=s 0 then
                                u3 = CF_SIZE
                                u2 *= u3
                                u2 += cfg
                                u3 = mem32[u2 + CF_LIVE_F]
                                t1 = mem64[stack + frame.out_f]
                                t1 |= u3
                                mem64[stack + frame.out_f] = t1
                                u3 = mem32[u2 + CF_LIVE_R]
                                t1 = mem64[stack + frame.out_r]
                                t1 |= u3
                                mem64[stack + frame.out_r] = t1
                            else
                                u3 = mem64[stack + frame.all_f]
                                t1 = mem64[stack + frame.out_f]
                                t1 |= u3
                                mem64[stack + frame.out_f] = t1
                                u3 = mem64[stack + frame.all_r]
                                t1 = mem64[stack + frame.out_r]
                                t1 |= u3
                                mem64[stack + frame.out_r] = t1
                            end
                        end
                        // in_f = rflags | (out_f & ~kflags)
                        u2 = mem64[t0 + CF_KFLAGS]
                        u2 = ~u2
                        u3 = mem64[stack + frame.out_f]
                        u2 &= u3
                        u3 = mem64[t0 + CF_RFLAGS]
                        u2 |= u3
                        // in_r = rregs | (out_r & ~wregs)
                        u3 = mem64[t0 + CF_WREGS]
                        u3 = ~u3
                        t1 = mem64[stack + frame.out_r]
                        u3 &= t1
                        t1 = mem64[t0 + CF_RREGS]
                        u3 |= t1
                    else
                        if u0 == 1 then
                            // passthru label / anchor
                            u2 = mem64[t0 + CF_SUCC0]
                            if u2 >=s 0 then
                                u3 = CF_SIZE
                                u2 *= u3
                                u2 += cfg
                                u3 = mem32[u2 + CF_LIVE_F]
                                mem64[stack + frame.out_f] = u3
                                u2 = mem32[u2 + CF_LIVE_R]
                                mem64[stack + frame.out_r] = u2
                                u2 = u3
                                u3 = mem64[stack + frame.out_r]
                            else
                                u2 = mem64[stack + frame.all_f]
                                mem64[stack + frame.out_f] = u2
                                u3 = mem64[stack + frame.all_r]
                                mem64[stack + frame.out_r] = u3
                            end
                        else
                            // escapes
                            u2 = mem64[stack + frame.all_f]
                            mem64[stack + frame.out_f] = u2
                            u3 = mem64[stack + frame.all_r]
                            mem64[stack + frame.out_r] = u3
                        end
                    end

                    // Pack: live_f = in_f | (out_f << 32), live_r = in_r | (out_r << 32)
                    t1 = mem64[stack + frame.out_f]
                    t1 <<= 32
                    u2 |= t1
                    t1 = mem64[stack + frame.out_r]
                    t1 <<= 32
                    u3 |= t1
                    t1 = mem64[t0 + CF_LIVE_F]
                    if t1 ~= u2 then
                        mem64[t0 + CF_LIVE_F] = u2
                        mem64[t0 + CF_LIVE_R] = u3
                        aux = 1
                    else
                        t1 = mem64[t0 + CF_LIVE_R]
                        if t1 ~= u3 then
                            mem64[t0 + CF_LIVE_F] = u2
                            mem64[t0 + CF_LIVE_R] = u3
                            aux = 1
                        end
                    end
                end
            end

            if aux == 0 then
                t0 = 1
            else
                t0 = 0
            end
            mem64[ctx + AC_CFG_CONV] = t0
        end
        ret
    end

align 4
// find_single_entry_prev_insn(arg0=ctx, arg1=idx) -> ret0=prev_idx or -1
find_single_entry_prev_insn:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, idx @ abi.s1, cfg @ abi.s2, st @ abi.s3, res @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            idx = a1
            res = -1
            if idx ~= 0 then
                cfg = mem64[ctx + AC_CFG]
                t0 = idx
                t1 = CF_SIZE
                t0 *= t1
                t0 += cfg
                t1 = mem64[t0 + CF_INBR]
                if t1 == 0 then
                    while idx ~= 0 do
                        idx -= 1
                        a0 = idx
                        invoke core.stmt_ptr
                        st = r0
                        t0 = mem64[st + kyogre.SN_KIND]
                        if t0 == kyogre.STMT_ANCHOR then
                            t0 = idx
                            t1 = CF_SIZE
                            t0 *= t1
                            t0 += cfg
                            t1 = mem64[t0 + CF_INBR]
                            if t1 ~= 0 then
                                break
                            end
                        else
                            if t0 == 0 then
                                a0 = mem64[st + kyogre.SN_ARG1]
                                if a0 <s 0 then
                                    break
                                end
                                invoke core.sym_ptr
                                t0 = mem64[r0 + kyogre.SM_KIND]
                                if t0 ~= kyogre.SYM_PRIVATE_LABEL then
                                    break
                                end
                                t0 = idx
                                t1 = CF_SIZE
                                t0 *= t1
                                t0 += cfg
                                t1 = mem64[t0 + CF_INBR]
                                if t1 ~= 0 then
                                    break
                                end
                            else
                                if t0 == kyogre.STMT_INSN then
                                    t0 = idx
                                    t1 = CF_SIZE
                                    t0 *= t1
                                    t0 += cfg
                                    t1 = mem64[t0 + CF_META]
                                    t1 &= CFM_UNCOND | CFM_ESCAPES
                                    if t1 == 0 then
                                        res = idx
                                    end
                                end
                                break
                            end
                        end
                    end
                end
            end
            r0 = res
        end
        ret
    end

// ============================================================================
// Region CPU Feature Verification (Direct + Transitive)
// ============================================================================

align 4
// x86_insn_req_features(arg0=X86Insn*) -> ret0=CPU_FEAT_* mask
x86_insn_req_features:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let u0 @ abi.arg2, u1 @ abi.arg3, u2 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let mnem @ abi.s0, has_ymm @ abi.s1, tbl @ abi.s2, res @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            res = 0
            mnem = mem64[a0 + x86_enc.XI_MNEM]
            if mnem ~= 0 then
                has_ymm = 0
                u0 = mem64[a0 + x86_enc.XI_NOPS]
                u1 = a0
                u1 += x86_enc.XI_OPS
                u2 = 0
                while u2 <s u0 do
                    t0 = u2
                    t1 = x86_enc.XO_SIZE
                    t0 *= t1
                    t0 += u1
                    t1 = mem64[t0 + x86_enc.XO_KIND]
                    if t1 == x86_enc.XOP_REG then
                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                        if t1 == x86_enc.XR_YMM then
                            has_ymm = 1
                            break
                        end
                    end
                    u2 += 1
                end

                // FMA3
                addr.near @tbl, d_fma_pfx_tbl
                a1 = mem64[tbl]
                while a1 ~= 0 do
                    a0 = mnem
                    invoke str_has_prefix
                    if r0 ~= 0 then
                        res = kyogre.CPU_FEAT_FMA3 | kyogre.CPU_FEAT_AVX
                        break
                    end
                    tbl += 8
                    a1 = mem64[tbl]
                end

                // AVX2
                if res == 0 then
                    a0 = mnem
                    addr.near @a1, d_fp_vpbc
                    invoke str_has_prefix
                    if r0 ~= 0 then
                        res = kyogre.CPU_FEAT_AVX2
                    end
                end
                if res == 0 then
                    addr.near @tbl, d_avx2_tbl
                    a1 = mem64[tbl]
                    while a1 ~= 0 do
                        a0 = mnem
                        invoke sys.streq
                        if r0 ~= 0 then
                            res = kyogre.CPU_FEAT_AVX2
                            break
                        end
                        tbl += 8
                        a1 = mem64[tbl]
                    end
                end
                if res == 0 then
                    if has_ymm ~= 0 then
                        a0 = mnem
                        addr.near @a1, d_fp_vp
                        invoke str_has_prefix
                        if r0 ~= 0 then
                            res = kyogre.CPU_FEAT_AVX2
                        end
                    end
                end

                // AVX
                if res == 0 then
                    t0 = mem8[mnem]
                    if t0 == 'v' then
                        res = kyogre.CPU_FEAT_AVX
                    end
                end

                // SHA-NI
                if res == 0 then
                    a0 = mnem
                    addr.near @a1, d_fp_sha256
                    invoke str_has_prefix
                    if r0 ~= 0 then
                        res = kyogre.CPU_FEAT_SHANI
                    end
                end

                // SSE4.1
                if res == 0 then
                    addr.near @tbl, d_s41_pfx_tbl
                    a1 = mem64[tbl]
                    while a1 ~= 0 do
                        a0 = mnem
                        invoke str_has_prefix
                        if r0 ~= 0 then
                            res = kyogre.CPU_FEAT_SSE41
                            break
                        end
                        tbl += 8
                        a1 = mem64[tbl]
                    end
                end
                if res == 0 then
                    addr.near @tbl, d_s41_tbl
                    a1 = mem64[tbl]
                    while a1 ~= 0 do
                        a0 = mnem
                        invoke sys.streq
                        if r0 ~= 0 then
                            res = kyogre.CPU_FEAT_SSE41
                            break
                        end
                        tbl += 8
                        a1 = mem64[tbl]
                    end
                end
            end
            r0 = res
        end
        ret
    end

align 8
d_fma_pfx_tbl:
    qword d_fp_vfmadd, d_fp_vfmsub, d_fp_vfnmadd, d_fp_vfnmsub, 0
d_s41_pfx_tbl:
    qword d_fp_pblend, d_fp_blend, d_fp_round, 0
d_avx2_tbl:
    qword d_f_vpermq, d_f_vpermd, d_f_vperm2i128, d_f_vinserti128, d_f_vextracti128, 0
d_s41_tbl:
    qword d_f_pmulld, d_f_pcmpeqq, d_f_pcmpgtq, d_f_ptest, d_f_packusdw
    qword d_f_dpps, d_f_dppd, d_f_pminsb, d_f_pminsd, d_f_pminuw, d_f_pminud
    qword d_f_pmaxsb, d_f_pmaxsd, d_f_pmaxuw, d_f_pmaxud, 0

d_fp_vfmadd:     byte "vfmadd",0
d_fp_vfmsub:     byte "vfmsub",0
d_fp_vfnmadd:    byte "vfnmadd",0
d_fp_vfnmsub:    byte "vfnmsub",0
d_fp_sha256:     byte "sha256",0
d_fp_vpbc:       byte "vpbroadcast",0
d_fp_vp:         byte "vp",0
d_fp_pblend:     byte "pblend",0
d_fp_blend:      byte "blend",0
d_fp_round:      byte "round",0
d_f_vpermq:      byte "vpermq",0
d_f_vpermd:      byte "vpermd",0
d_f_vperm2i128:  byte "vperm2i128",0
d_f_vinserti128: byte "vinserti128",0
d_f_vextracti128: byte "vextracti128",0
d_f_pmulld:      byte "pmulld",0
d_f_pcmpeqq:     byte "pcmpeqq",0
d_f_pcmpgtq:     byte "pcmpgtq",0
d_f_ptest:       byte "ptest",0
d_f_packusdw:    byte "packusdw",0
d_f_dpps:        byte "dpps",0
d_f_dppd:        byte "dppd",0
d_f_pminsb:      byte "pminsb",0
d_f_pminsd:      byte "pminsd",0
d_f_pminuw:      byte "pminuw",0
d_f_pminud:      byte "pminud",0
d_f_pmaxsb:      byte "pmaxsb",0
d_f_pmaxsd:      byte "pmaxsd",0
d_f_pmaxuw:      byte "pmaxuw",0
d_f_pmaxud:      byte "pmaxud",0

align 4
// expand_cpu_features(arg0=mask) -> ret0=expanded
expand_cpu_features:
    do
        let m @ abi.arg0, t @ abi.arg1, res @ abi.ret0
        t = m
        t &= kyogre.CPU_FEAT_AVX2
        if t ~= 0 then
            m |= kyogre.CPU_FEAT_AVX | kyogre.CPU_FEAT_SSE41 | kyogre.CPU_FEAT_SSE2
        end
        t = m
        t &= kyogre.CPU_FEAT_AVX
        if t ~= 0 then
            m |= kyogre.CPU_FEAT_SSE41 | kyogre.CPU_FEAT_SSE2
        end
        t = m
        t &= kyogre.CPU_FEAT_SSE41
        if t ~= 0 then
            m |= kyogre.CPU_FEAT_SSE2
        end
        res := m
        ret
    end

// first_missing_feat_name(arg0=missing_mask) -> ret0=cstr
first_missing_feat_name:
    do
        let m @ abi.arg0, t @ abi.arg1, res @ abi.ret0
        t = m
        t &= kyogre.CPU_FEAT_SHANI
        if t ~= 0 then
            addr.near @res, core_decl.kf_shani
            ret
        end
        t = m
        t &= kyogre.CPU_FEAT_FMA3
        if t ~= 0 then
            addr.near @res, core_decl.kf_fma3
            ret
        end
        t = m
        t &= kyogre.CPU_FEAT_AVX2
        if t ~= 0 then
            addr.near @res, core_decl.kf_avx2
            ret
        end
        t = m
        t &= kyogre.CPU_FEAT_AVX
        if t ~= 0 then
            addr.near @res, core_decl.kf_avx
            ret
        end
        t = m
        t &= kyogre.CPU_FEAT_SSE41
        if t ~= 0 then
            addr.near @res, core_decl.kf_sse41
            ret
        end
        t = m
        t &= kyogre.CPU_FEAT_SSE2
        if t ~= 0 then
            addr.near @res, core_decl.kf_sse2
            ret
        end
        t = m
        t &= kyogre.CPU_FEAT_ASIMD
        if t ~= 0 then
            addr.near @res, core_decl.kf_asimd
            ret
        end
        addr.near @res, d_s_unk_f
        ret
    end
d_s_unk_f: byte "unknown", 0

align 4
// stmt_direct_target_sym(arg0=Stmt*) -> ret0=sym_idx or -1
stmt_direct_target_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let st @ abi.s0, ins @ abi.s1, mnem @ abi.s2, res @ abi.s3, op_idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            st = a0
            res = -1
            t0 = mem64[st + kyogre.SN_KIND]
            if t0 == kyogre.STMT_INSN then
                ins = mem64[st + kyogre.SN_ARG1]
                if ins ~= 0 then
                    t0 = mem64[state + kyogre.ST_ARCH]
                    if t0 == kyogre.ARCH_AARCH64 then
                        mnem = mem64[ins + a64_enc.AI_MNEM]
                        if mnem ~= 0 then
                            op_idx = -1
                            a0 = mnem
                            addr.near @a1, m_bl
                            invoke sys.streq
                            if r0 ~= 0 then
                                op_idx = 0
                            end
                            if op_idx <s 0 then
                                a0 = mnem
                                addr.near @a1, m_b
                                invoke sys.streq
                                if r0 ~= 0 then
                                    op_idx = 0
                                end
                            end
                            if op_idx <s 0 then
                                t0 = mem8[mnem]
                                if t0 == 'b' then
                                    t1 = mem8[mnem + 1]
                                    if t1 == '.' then
                                        op_idx = 0
                                    end
                                end
                            end
                            if op_idx <s 0 then
                                a0 = mnem
                                addr.near @a1, m_cbz
                                invoke sys.streq
                                if r0 ~= 0 then
                                    op_idx = 1
                                end
                            end
                            if op_idx <s 0 then
                                a0 = mnem
                                addr.near @a1, m_cbnz
                                invoke sys.streq
                                if r0 ~= 0 then
                                    op_idx = 1
                                end
                            end
                            if op_idx <s 0 then
                                a0 = mnem
                                addr.near @a1, m_tbz
                                invoke sys.streq
                                if r0 ~= 0 then
                                    op_idx = 2
                                end
                            end
                            if op_idx <s 0 then
                                a0 = mnem
                                addr.near @a1, m_tbnz
                                invoke sys.streq
                                if r0 ~= 0 then
                                    op_idx = 2
                                end
                            end
                            if op_idx >=s 0 then
                                t0 = mem64[ins + a64_enc.AI_NOPS]
                                if op_idx <s t0 then
                                    t0 = op_idx
                                    t1 = a64_enc.AO_SIZE
                                    t0 *= t1
                                    t0 += ins
                                    t0 += a64_enc.AI_OPS
                                    t1 = mem64[t0 + a64_enc.AO_KIND]
                                    if t1 == a64_enc.AOP_IMM then
                                        a0 = st
                                        a1 = mem64[t0 + a64_enc.AO_E]
                                        invoke resolve_expr_to_label_sym
                                        res = r0
                                    end
                                end
                            end
                        end
                    else
                        // x86
                        mnem = mem64[ins + x86_enc.XI_MNEM]
                        if mnem ~= 0 then
                            t0 = mem64[ins + x86_enc.XI_NOPS]
                            if t0 == 1 then
                                t0 = ins
                                t0 += x86_enc.XI_OPS
                                t1 = mem64[t0 + x86_enc.XO_KIND]
                                if t1 == x86_enc.XOP_IMM then
                                    t0 = mem8[mnem]
                                    if t0 == 'j' then
                                        op_idx = 1
                                    else
                                        a0 = mnem
                                        addr.near @a1, xm_call
                                        invoke sys.streq
                                        op_idx = r0
                                    end
                                    if op_idx ~= 0 then
                                        t0 = ins
                                        t0 += x86_enc.XI_OPS
                                        a0 = st
                                        a1 = mem64[t0 + x86_enc.XO_BASE_CLS]
                                        invoke resolve_expr_to_label_sym
                                        res = r0
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = res
        end
        ret
    end

align 4
// check_region_features(arg0=AdviseCtx*)
check_region_features:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, reg_len @ abi.s1, stmt_len @ abi.s2, eff_req @ abi.s3, idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arch: u64, chg: u64, ridx: u64, st_sp: u64, reg_sp: u64, avail: u64, miss: u64, aux: u64, aux2: u64, sbp: u64, emitted: u64, fd: u8[64]), align 16
            ctx = a0
            addr.near @a0, d_r_cpuf
            invoke is_rule_hidden
            if r0 == 0 then
                reg_len = mem64[state + kyogre.ST_REG_LEN]
                if reg_len ~= 0 then
                    stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                    t0 = mem64[state + kyogre.ST_ARCH]
                    mem64[stack + frame.arch] = t0

                    // Allocate eff_req[reg_len]
                    a0 = reg_len
                    a0 <<= 3
                    invoke sys.alloc
                    eff_req = r0
                    idx = 0
                    while idx <s reg_len do
                        a0 = idx
                        invoke core.reg_ptr
                        t0 = mem64[r0 + kyogre.RG_REQS]
                        mem64[eff_req + idx * 8] = t0
                        idx += 1
                    end

                    // Direct x86 instruction features per region
                    t0 = mem64[stack + frame.arch]
                    if t0 == 0 then
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            t0 = mem64[r0 + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[r0 + kyogre.SN_SRC_REG]
                                if t0 >=s 0 then
                                    if t0 <s reg_len then
                                        mem64[stack + frame.ridx] = t0
                                        a0 = mem64[r0 + kyogre.SN_ARG1]
                                        if a0 ~= 0 then
                                            invoke x86_insn_req_features
                                            t0 = mem64[stack + frame.ridx]
                                            t1 = mem64[eff_req + t0 * 8]
                                            t1 |= r0
                                            mem64[eff_req + t0 * 8] = t1
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    end

                    // Transitive closure over direct calls/branches across regions
                    t0 = 1
                    mem64[stack + frame.chg] = t0
                    while t0 ~= 0 do
                        t0 = 0
                        mem64[stack + frame.chg] = t0
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            t0 = mem64[r0 + kyogre.SN_SRC_REG]
                            if t0 >=s 0 then
                                if t0 <s reg_len then
                                    mem64[stack + frame.ridx] = t0
                                    a0 := r0
                                    invoke stmt_direct_target_sym
                                    if r0 >=s 0 then
                                        a0 := r0
                                        invoke core.sym_ptr
                                        t1 = mem64[r0 + kyogre.SM_REG_IDX]
                                        if t1 >=s 0 then
                                            if t1 <s reg_len then
                                                t0 = mem64[stack + frame.ridx]
                                                u0 = mem64[eff_req + t0 * 8]
                                                t1 = mem64[eff_req + t1 * 8]
                                                t1 |= u0
                                                if t1 ~= u0 then
                                                    mem64[eff_req + t0 * 8] = t1
                                                    t1 = 1
                                                    mem64[stack + frame.chg] = t1
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                        t0 = mem64[stack + frame.chg]
                    end

                    // Scan statements in regions with REG_ATTR_HAS_REQUIRES
                    idx = 0
                    while idx <s stmt_len do
                        a0 = idx
                        invoke core.stmt_ptr
                        mem64[stack + frame.st_sp] = r0
                        t0 = mem64[r0 + kyogre.SN_KIND]
                        if t0 == kyogre.STMT_INSN then
                            t0 = mem64[r0 + kyogre.SN_SRC_REG]
                            if t0 >=s 0 then
                                if t0 <s reg_len then
                                    mem64[stack + frame.ridx] = t0
                                    a0 = t0
                                    invoke core.reg_ptr
                                    mem64[stack + frame.reg_sp] = r0
                                    t0 = mem64[r0 + kyogre.RG_ATTRS]
                                    t0 &= kyogre.REG_ATTR_HAS_REQUIRES
                                    if t0 ~= 0 then
                                        t1 = mem64[stack + frame.st_sp]
                                        a0 = mem64[t1 + kyogre.SN_FILE]
                                        a1 = mem64[t1 + kyogre.SN_LINE]
                                        addr.near @a2, d_r_cpuf
                                        invoke is_suppressed_at
                                        if r0 == 0 then
                                            t0 = mem64[stack + frame.reg_sp]
                                            a0 = mem64[t0 + kyogre.RG_REQS]
                                            invoke expand_cpu_features
                                            mem64[stack + frame.avail] = r0

                                            // 1. Direct x86 instruction check
                                            t0 = 0
                                            mem64[stack + frame.emitted] = t0
                                            t0 = mem64[stack + frame.arch]
                                            if t0 == 0 then
                                                t1 = mem64[stack + frame.st_sp]
                                                a0 = mem64[t1 + kyogre.SN_ARG1]
                                                if a0 ~= 0 then
                                                    invoke x86_insn_req_features
                                                    t0 = mem64[stack + frame.avail]
                                                    t0 = ~t0
                                                    r0 &= t0
                                                    if r0 ~= 0 then
                                                        a0 := r0
                                                        invoke first_missing_feat_name
                                                        mem64[stack + frame.miss] = r0
                                                        t1 = mem64[stack + frame.st_sp]
                                                        t0 = mem64[t1 + kyogre.SN_ARG1]
                                                        t0 = mem64[t0 + x86_enc.XI_MNEM]
                                                        mem64[stack + frame.aux] = t0
                                                        invoke sb_begin
                                                        mem64[stack + frame.sbp] = r0
                                                        addr.near @a0, d_s_cf_d1
                                                        invoke sb_cstr
                                                        a0 = mem64[stack + frame.aux]
                                                        invoke sb_cstr
                                                        addr.near @a0, d_s_cf_d2
                                                        invoke sb_cstr
                                                        a0 = mem64[stack + frame.miss]
                                                        invoke sb_cstr
                                                        addr.near @a0, d_s_cf_d3
                                                        invoke sb_cstr
                                                        t0 = mem64[stack + frame.reg_sp]
                                                        a0 = mem64[t0 + kyogre.RG_NAME]
                                                        invoke sb_cstr
                                                        a0 = '\''
                                                        invoke sb_ch
                                                        a0 = mem64[stack + frame.sbp]
                                                        invoke sb_end
                                                        addr_stack @a1, frame.fd
                                                        addr.near @t0, d_r_cpuf
                                                        mem64[a1 + FD_RULE] = t0
                                                        t1 = mem64[stack + frame.st_sp]
                                                        t0 = mem64[t1 + kyogre.SN_FILE]
                                                        mem64[a1 + FD_FILE] = t0
                                                        t0 = mem64[t1 + kyogre.SN_LINE]
                                                        mem64[a1 + FD_LINE] = t0
                                                        mem64[a1 + FD_MSG] = r0
                                                        t0 = mem64[stack + frame.aux]
                                                        mem64[a1 + FD_ACT] = t0
                                                        addr.near @t0, d_s_cf_dcan
                                                        mem64[a1 + FD_CAN] = t0
                                                        addr.near @t0, d_s_cf_devs
                                                        mem64[a1 + FD_EVS] = t0
                                                        addr.near @t0, d_s_cf_dcs
                                                        mem64[a1 + FD_CS] = t0
                                                        a0 = ctx
                                                        invoke push_finding_rec
                                                        t0 = 1
                                                        mem64[stack + frame.emitted] = t0
                                                    end
                                                end
                                            end

                                            // 2. Transitive direct call/branch check
                                            t0 = mem64[stack + frame.emitted]
                                            if t0 == 0 then
                                                a0 = mem64[stack + frame.st_sp]
                                                invoke stmt_direct_target_sym
                                                if r0 >=s 0 then
                                                    a0 := r0
                                                    invoke core.sym_ptr
                                                    mem64[stack + frame.aux] = r0
                                                    t0 = mem64[r0 + kyogre.SM_REG_IDX]
                                                    if t0 >=s 0 then
                                                        if t0 <s reg_len then
                                                            t1 = mem64[stack + frame.ridx]
                                                            if t0 ~= t1 then
                                                                mem64[stack + frame.aux2] = t0
                                                                t1 = mem64[eff_req + t0 * 8]
                                                                u0 = mem64[stack + frame.avail]
                                                                u0 = ~u0
                                                                t1 &= u0
                                                                if t1 ~= 0 then
                                                                    a0 = t1
                                                                    invoke first_missing_feat_name
                                                                    mem64[stack + frame.miss] = r0
                                                                    a0 = mem64[stack + frame.aux2]
                                                                    invoke core.reg_ptr
                                                                    mem64[stack + frame.aux2] = r0
                                                                    t0 = mem64[stack + frame.aux]
                                                                    t0 = mem64[t0 + kyogre.SM_NAME]
                                                                    mem64[stack + frame.aux] = t0
                                                                    invoke sb_begin
                                                                    mem64[stack + frame.sbp] = r0
                                                                    addr.near @a0, d_s_cf_t1
                                                                    invoke sb_cstr
                                                                    a0 = mem64[stack + frame.aux]
                                                                    invoke sb_cstr
                                                                    addr.near @a0, d_s_cf_t2
                                                                    invoke sb_cstr
                                                                    t0 = mem64[stack + frame.aux2]
                                                                    a0 = mem64[t0 + kyogre.RG_NAME]
                                                                    invoke sb_cstr
                                                                    addr.near @a0, d_s_cf_t3
                                                                    invoke sb_cstr
                                                                    a0 = mem64[stack + frame.miss]
                                                                    invoke sb_cstr
                                                                    addr.near @a0, d_s_cf_d3
                                                                    invoke sb_cstr
                                                                    t0 = mem64[stack + frame.reg_sp]
                                                                    a0 = mem64[t0 + kyogre.RG_NAME]
                                                                    invoke sb_cstr
                                                                    a0 = '\''
                                                                    invoke sb_ch
                                                                    a0 = mem64[stack + frame.sbp]
                                                                    invoke sb_end
                                                                    addr_stack @a1, frame.fd
                                                                    addr.near @t0, d_r_cpuf
                                                                    mem64[a1 + FD_RULE] = t0
                                                                    t1 = mem64[stack + frame.st_sp]
                                                                    t0 = mem64[t1 + kyogre.SN_FILE]
                                                                    mem64[a1 + FD_FILE] = t0
                                                                    t0 = mem64[t1 + kyogre.SN_LINE]
                                                                    mem64[a1 + FD_LINE] = t0
                                                                    mem64[a1 + FD_MSG] = r0
                                                                    t0 = mem64[stack + frame.aux]
                                                                    mem64[a1 + FD_ACT] = t0
                                                                    addr.near @t0, d_s_cf_tcan
                                                                    mem64[a1 + FD_CAN] = t0
                                                                    addr.near @t0, d_s_cf_tevs
                                                                    mem64[a1 + FD_EVS] = t0
                                                                    addr.near @t0, d_s_cf_tcs
                                                                    mem64[a1 + FD_CS] = t0
                                                                    a0 = ctx
                                                                    invoke push_finding_rec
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
                        end
                        idx += 1
                    end
                end
            end

            // ---- 3b. --no-simd verification (#34) ----
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_NO_SIMD
            if t0 ~= 0 then
                stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                reg_len = mem64[state + kyogre.ST_REG_LEN]
                t0 = mem64[state + kyogre.ST_ARCH]
                mem64[stack + frame.arch] = t0
                idx = 0
                while idx <s stmt_len do
                    a0 = idx
                    invoke core.stmt_ptr
                    mem64[stack + frame.st_sp] = r0
                    t0 = mem64[r0 + kyogre.SN_KIND]
                    if t0 == kyogre.STMT_INSN then
                        // Check region `allow_simd` opt-in
                        t1 = 0
                        t0 = mem64[r0 + kyogre.SN_SRC_REG]
                        if t0 >=s 0 then
                            if t0 <s reg_len then
                                a0 = t0
                                invoke core.reg_ptr
                                t0 = mem64[r0 + kyogre.RG_ATTRS]
                                t0 &= kyogre.REG_ATTR_ALLOW_SIMD
                                if t0 ~= 0 then
                                    t1 = 1
                                end
                            end
                        end
                        if t1 == 0 then
                            t0 = 0
                            mem64[stack + frame.emitted] = t0       // hit flag
                            t1 = mem64[stack + frame.st_sp]
                            t0 = mem64[stack + frame.arch]
                            if t0 == 0 then
                                // x86-64: check vector/FP/x87/MMX/k operands + implicit FP/SIMD-state mnemonics
                                eff_req = mem64[t1 + kyogre.SN_ARG1]
                                if eff_req ~= 0 then
                                    t0 = mem64[eff_req + x86_enc.XI_MNEM]
                                    mem64[stack + frame.aux] = t0
                                    a1 = mem64[eff_req + x86_enc.XI_NOPS]
                                    a2 = 0
                                    while a2 <s a1 do
                                        t0 = a2
                                        movi @t1, x86_enc.XO_SIZE
                                        t0 *= t1
                                        t0 += eff_req
                                        t0 += x86_enc.XI_OPS
                                        t1 = mem64[t0 + x86_enc.XO_KIND]
                                        if t1 == x86_enc.XOP_REG then
                                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                                            if t1 == x86_enc.XR_XMM then
                                                t0 = 1
                                                mem64[stack + frame.emitted] = t0
                                                break
                                            end
                                            if t1 >=u x86_enc.XR_YMM then
                                                t0 = 1
                                                mem64[stack + frame.emitted] = t0
                                                break
                                            end
                                        end
                                        a2 += 1
                                    end
                                    t0 = mem64[stack + frame.emitted]
                                    if t0 == 0 then
                                        addr.near @eff_req, d_ns_x86_tbl
                                        a1 = mem64[eff_req]
                                        while a1 ~= 0 do
                                            a0 = mem64[stack + frame.aux]
                                            invoke sys.streq
                                            if r0 ~= 0 then
                                                t0 = 1
                                                mem64[stack + frame.emitted] = t0
                                                break
                                            end
                                            eff_req += 8
                                            a1 = mem64[eff_req]
                                        end
                                    end
                                end
                            else
                                // AArch64: check B/H/S/D/Q/V regs, AOP_VLIST, AOP_FIMM, and FPCR/FPSR sysregs
                                eff_req = mem64[t1 + kyogre.SN_ARG1]
                                if eff_req ~= 0 then
                                    t0 = mem64[eff_req + a64_enc.AI_MNEM]
                                    mem64[stack + frame.aux] = t0
                                    a1 = mem64[eff_req + a64_enc.AI_NOPS]
                                    a2 = 0
                                    while a2 <s a1 do
                                        t0 = a2
                                        movi @t1, a64_enc.AO_SIZE
                                        t0 *= t1
                                        t0 += eff_req
                                        t0 += a64_enc.AI_OPS
                                        t1 = mem64[t0 + a64_enc.AO_KIND]
                                        if t1 == a64_enc.AOP_FIMM then
                                            t0 = 1
                                            mem64[stack + frame.emitted] = t0
                                            break
                                        end
                                        if t1 == a64_enc.AOP_VLIST then
                                            t0 = 1
                                            mem64[stack + frame.emitted] = t0
                                            break
                                        end
                                        if t1 == a64_enc.AOP_REG then
                                            t1 = mem64[t0 + a64_enc.AO_A]
                                            if t1 >=u a64_enc.RCLS_B then
                                                t0 = 1
                                                mem64[stack + frame.emitted] = t0
                                                break
                                            end
                                            if t1 == a64_enc.RCLS_SYS then
                                                t1 = mem64[t0 + a64_enc.AO_B]
                                                movi @u0, 0x5a20            // FPCR
                                                if t1 == u0 then
                                                    t0 = 1
                                                    mem64[stack + frame.emitted] = t0
                                                    break
                                                end
                                                movi @u0, 0x5a21            // FPSR
                                                if t1 == u0 then
                                                    t0 = 1
                                                    mem64[stack + frame.emitted] = t0
                                                    break
                                                end
                                            end
                                        end
                                        a2 += 1
                                    end
                                end
                            end
                            t0 = mem64[stack + frame.emitted]
                            if t0 ~= 0 then
                                t1 = mem64[stack + frame.st_sp]
                                a0 = mem64[t1 + kyogre.SN_FILE]
                                a1 = mem64[t1 + kyogre.SN_LINE]
                                addr.near @a2, d_r_nosimd
                                invoke is_suppressed_at
                                if r0 == 0 then
                                    invoke sb_begin
                                    mem64[stack + frame.sbp] = r0
                                    addr.near @a0, d_s_ns_m1
                                    invoke sb_cstr
                                    a0 = mem64[stack + frame.aux]
                                    invoke sb_cstr
                                    addr.near @a0, d_s_ns_m2
                                    invoke sb_cstr
                                    a0 = mem64[stack + frame.sbp]
                                    invoke sb_end
                                    addr_stack @a1, frame.fd
                                    addr.near @t0, d_r_nosimd
                                    mem64[a1 + FD_RULE] = t0
                                    t1 = mem64[stack + frame.st_sp]
                                    t0 = mem64[t1 + kyogre.SN_FILE]
                                    mem64[a1 + FD_FILE] = t0
                                    t0 = mem64[t1 + kyogre.SN_LINE]
                                    mem64[a1 + FD_LINE] = t0
                                    mem64[a1 + FD_MSG] = r0
                                    t0 = mem64[stack + frame.aux]
                                    mem64[a1 + FD_ACT] = t0
                                    addr.near @t0, d_s_ns_can
                                    mem64[a1 + FD_CAN] = t0
                                    addr.near @t0, d_s_ns_evs
                                    mem64[a1 + FD_EVS] = t0
                                    addr.near @t0, d_s_ns_cs
                                    mem64[a1 + FD_CS] = t0
                                    a0 = ctx
                                    invoke push_finding_rec
                                end
                            end
                        end
                    end
                    idx += 1
                end
            end

            // ---- 3c. Whole-image / native-arm pin register enforcement (#34) ----
            addr.near @a0, d_r_pinclob
            invoke is_rule_hidden
            if r0 == 0 then
                t0 = mem64[state + kyogre.ST_ABI]
                t1 = mem64[state + kyogre.ST_PIN_LEN]
                if t0 ~= 0 then
                    if t1 ~= 0 then
                        // Build bitmask of active pinned physical GP registers in frame.avail
                        a0 = 0
                        mem64[stack + frame.avail] = a0
                        eff_req = mem64[state + kyogre.ST_PINS]
                        idx = 0
                        while idx <s t1 do
                            a0 = idx
                            a0 <<= 6                    // * core_abi.PIN_SIZE (64)
                            a0 += eff_req
                            invoke core_abi.pin_active_reg
                            if r0 >=s 0 then
                                if r0 <s 32 then
                                    addr.near @a2, d_bit32_tbl
                                    a1 = mem32[a2 + r0 * 4]
                                    a0 = mem64[stack + frame.avail]
                                    a0 |= a1
                                    mem64[stack + frame.avail] = a0
                                end
                            end
                            idx += 1
                            t1 = mem64[state + kyogre.ST_PIN_LEN]
                        end
                        t0 = mem64[stack + frame.avail]
                        if t0 ~= 0 then
                            stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                            t0 = mem64[state + kyogre.ST_ARCH]
                            mem64[stack + frame.arch] = t0
                            idx = 0
                            while idx <s stmt_len do
                                a0 = idx
                                invoke core.stmt_ptr
                                mem64[stack + frame.st_sp] = r0
                                t0 = mem64[r0 + kyogre.SN_KIND]
                                if t0 == kyogre.STMT_INSN then
                                    // Check raw instructions (SN_SUGAR == 0) AND portable native-arm instructions (SN_SUGAR == 3)
                                    t1 = mem64[r0 + kyogre.SN_SUGAR]
                                    a0 = 0
                                    if t1 == 0 then
                                        a0 = 1
                                    elseif t1 == 3 then
                                        a0 = 1
                                    end
                                    if a0 ~= 0 then
                                        t0 = 0
                                        mem64[stack + frame.emitted] = t0   // wmask
                                        t1 = mem64[stack + frame.st_sp]
                                        t0 = mem64[stack + frame.arch]
                                        if t0 == 0 then
                                            // x86-64 written GP mask
                                            eff_req = mem64[t1 + kyogre.SN_ARG1]
                                            if eff_req ~= 0 then
                                                a0 = mem64[eff_req + x86_enc.XI_MNEM]
                                                mem64[stack + frame.aux] = a0
                                                // Skip j* branches and no-dst mnemonics
                                                t0 = mem8[a0]
                                                if t0 ~= 'j' then
                                                    addr.near @reg_len, d_pc_x86_nodst
                                                    a1 = mem64[reg_len]
                                                    t1 = 0
                                                    while a1 ~= 0 do
                                                        a0 = mem64[stack + frame.aux]
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            t1 = 1
                                                            break
                                                        end
                                                        reg_len += 8
                                                        a1 = mem64[reg_len]
                                                    end
                                                    if t1 == 0 then
                                                        t0 = mem64[eff_req + x86_enc.XI_NOPS]
                                                        if t0 >=s 1 then
                                                            a2 = eff_req
                                                            a2 += x86_enc.XI_OPS
                                                            t1 = mem64[a2 + x86_enc.XO_KIND]
                                                            if t1 == x86_enc.XOP_REG then
                                                                a0 = mem64[a2 + x86_enc.XO_RCLS]
                                                                a1 = mem64[a2 + x86_enc.XO_RNUM]
                                                                invoke x86_reg_bit
                                                                t1 = mem64[stack + frame.emitted]
                                                                t1 |= r0
                                                                mem64[stack + frame.emitted] = t1
                                                            end
                                                        end
                                                        // xchg / xadd also write op1!
                                                        t0 = mem64[eff_req + x86_enc.XI_NOPS]
                                                        if t0 >=s 2 then
                                                            a0 = mem64[stack + frame.aux]
                                                            addr.near @a1, d_pc_xchg
                                                            invoke sys.streq
                                                            if r0 == 0 then
                                                                a0 = mem64[stack + frame.aux]
                                                                addr.near @a1, d_pc_xadd
                                                                invoke sys.streq
                                                            end
                                                            if r0 ~= 0 then
                                                                a2 = eff_req
                                                                a2 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                                                                t1 = mem64[a2 + x86_enc.XO_KIND]
                                                                if t1 == x86_enc.XOP_REG then
                                                                    a0 = mem64[a2 + x86_enc.XO_RCLS]
                                                                    a1 = mem64[a2 + x86_enc.XO_RNUM]
                                                                    invoke x86_reg_bit
                                                                    t1 = mem64[stack + frame.emitted]
                                                                    t1 |= r0
                                                                    mem64[stack + frame.emitted] = t1
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        else
                                            // AArch64 written GP mask (including pre/post-index address writeback & ldp op1!)
                                            eff_req = mem64[t1 + kyogre.SN_ARG1]
                                            if eff_req ~= 0 then
                                                a0 = mem64[eff_req + a64_enc.AI_MNEM]
                                                mem64[stack + frame.aux] = a0
                                                // 1. Check ALL operands for AMEM_PRE / AMEM_POST / AMEM_POST_REG writeback on base reg!
                                                a1 = mem64[eff_req + a64_enc.AI_NOPS]
                                                a2 = 0
                                                while a2 <s a1 do
                                                    t0 = a2
                                                    movi @t1, a64_enc.AO_SIZE
                                                    t0 *= t1
                                                    t0 += eff_req
                                                    t0 += a64_enc.AI_OPS
                                                    t1 = mem64[t0 + a64_enc.AO_KIND]
                                                    if t1 == a64_enc.AOP_MEM then
                                                        t1 = mem64[t0 + a64_enc.AO_A]
                                                        if t1 == a64_enc.AMEM_PRE then
                                                            goto .pc_a64_wb
                                                        elseif t1 == a64_enc.AMEM_POST then
                                                            goto .pc_a64_wb
                                                        elseif t1 == a64_enc.AMEM_POST_REG then
                                                        .pc_a64_wb:
                                                            t1 = mem64[t0 + a64_enc.AO_B]
                                                            if t1 <u 31 then
                                                                addr.near @u0, d_bit32_tbl
                                                                t0 = mem32[u0 + t1 * 4]
                                                                t1 = mem64[stack + frame.emitted]
                                                                t1 |= t0
                                                                mem64[stack + frame.emitted] = t1
                                                            end
                                                        end
                                                    end
                                                    a2 += 1
                                                end
                                                // 2. Skip b.* and no-dst mnemonics
                                                a0 = mem64[stack + frame.aux]
                                                t0 = mem8[a0]
                                                t1 = 0
                                                if t0 == 'b' then
                                                    t0 = mem8[a0 + 1]
                                                    if t0 == '.' then
                                                        t1 = 1
                                                    end
                                                end
                                                if t1 == 0 then
                                                    addr.near @reg_len, d_pc_a64_nodst
                                                    a1 = mem64[reg_len]
                                                    while a1 ~= 0 do
                                                        a0 = mem64[stack + frame.aux]
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            t1 = 1
                                                            break
                                                        end
                                                        reg_len += 8
                                                        a1 = mem64[reg_len]
                                                    end
                                                end
                                                if t1 == 0 then
                                                    t0 = mem64[eff_req + a64_enc.AI_NOPS]
                                                    if t0 >=s 1 then
                                                        a2 = eff_req
                                                        a2 += a64_enc.AI_OPS
                                                        t1 = mem64[a2 + a64_enc.AO_KIND]
                                                        if t1 == a64_enc.AOP_REG then
                                                            t1 = mem64[a2 + a64_enc.AO_A]
                                                            if t1 == a64_enc.RCLS_X then
                                                                goto .pc_a64_o0
                                                            elseif t1 == a64_enc.RCLS_W then
                                                            .pc_a64_o0:
                                                                t1 = mem64[a2 + a64_enc.AO_B]
                                                                if t1 <u 31 then
                                                                    addr.near @u0, d_bit32_tbl
                                                                    t0 = mem32[u0 + t1 * 4]
                                                                    t1 = mem64[stack + frame.emitted]
                                                                    t1 |= t0
                                                                    mem64[stack + frame.emitted] = t1
                                                                end
                                                            end
                                                        end
                                                    end
                                                    // ldp / ldnp / ldpsw / ldxp / ldaxp also write op1!
                                                    t0 = mem64[eff_req + a64_enc.AI_NOPS]
                                                    if t0 >=s 2 then
                                                        addr.near @reg_len, d_pc_a64_dst2
                                                        a1 = mem64[reg_len]
                                                        while a1 ~= 0 do
                                                            a0 = mem64[stack + frame.aux]
                                                            invoke sys.streq
                                                            if r0 ~= 0 then
                                                                a2 = eff_req
                                                                a2 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                                                                t1 = mem64[a2 + a64_enc.AO_KIND]
                                                                if t1 == a64_enc.AOP_REG then
                                                                    t1 = mem64[a2 + a64_enc.AO_A]
                                                                    if t1 == a64_enc.RCLS_X then
                                                                        goto .pc_a64_o1
                                                                    elseif t1 == a64_enc.RCLS_W then
                                                                    .pc_a64_o1:
                                                                        t1 = mem64[a2 + a64_enc.AO_B]
                                                                        if t1 <u 31 then
                                                                            addr.near @u0, d_bit32_tbl
                                                                            t0 = mem32[u0 + t1 * 4]
                                                                            t1 = mem64[stack + frame.emitted]
                                                                            t1 |= t0
                                                                            mem64[stack + frame.emitted] = t1
                                                                        end
                                                                    end
                                                                end
                                                                break
                                                            end
                                                            reg_len += 8
                                                            a1 = mem64[reg_len]
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                        t0 = mem64[stack + frame.emitted]
                                        t1 = mem64[stack + frame.avail]
                                        t0 &= t1
                                        if t0 ~= 0 then
                                            t1 = mem64[stack + frame.st_sp]
                                            a0 = mem64[t1 + kyogre.SN_FILE]
                                            a1 = mem64[t1 + kyogre.SN_LINE]
                                            addr.near @a2, d_r_pinclob
                                            invoke is_suppressed_at
                                            if r0 == 0 then
                                                invoke sb_begin
                                                mem64[stack + frame.sbp] = r0
                                                addr.near @a0, d_s_pc_m1
                                                invoke sb_cstr
                                                a0 = mem64[stack + frame.aux]
                                                invoke sb_cstr
                                                addr.near @a0, d_s_pc_m2
                                                invoke sb_cstr
                                                a0 = mem64[stack + frame.sbp]
                                                invoke sb_end
                                                addr_stack @a1, frame.fd
                                                addr.near @t0, d_r_pinclob
                                                mem64[a1 + FD_RULE] = t0
                                                t1 = mem64[stack + frame.st_sp]
                                                t0 = mem64[t1 + kyogre.SN_FILE]
                                                mem64[a1 + FD_FILE] = t0
                                                t0 = mem64[t1 + kyogre.SN_LINE]
                                                mem64[a1 + FD_LINE] = t0
                                                mem64[a1 + FD_MSG] = r0
                                                t0 = mem64[stack + frame.aux]
                                                mem64[a1 + FD_ACT] = t0
                                                addr.near @t0, d_s_pc_can
                                                mem64[a1 + FD_CAN] = t0
                                                addr.near @t0, d_s_pc_evs
                                                mem64[a1 + FD_EVS] = t0
                                                addr.near @t0, d_s_pc_cs
                                                mem64[a1 + FD_CS] = t0
                                                a0 = ctx
                                                invoke push_finding_rec
                                            end
                                        end
                                    end
                                end
                                idx += 1
                            end
                        end
                    end
                end
            end
        end
        ret
    end

d_r_pinclob: byte "pin-clobber", 0
d_s_pc_m1:   byte "instruction '", 0
d_s_pc_m2:   byte "' writes to a pinned physical register (use `// advise:ignore pin-clobber` if intentional)", 0
d_s_pc_can:  byte "use a different scratch register or annotate intentional initialization with `// advise:ignore pin-clobber`", 0
d_s_pc_evs:  byte "unannotated write to register reserved by a `pin` declaration for the active ABI", 0
d_s_pc_cs:   byte "correctness (prevents silent corruption of global/per-CPU pinned register)", 0

align 4
// check_alias_clobber(arg0=AdviseCtx*)
// Emits [alias-clobber] findings recorded by ext.asm for cross-target `let` alias collisions.
check_alias_clobber:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, arr @ abi.s1, cnt @ abi.s2, idx @ abi.s3, rec @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fd: u64[8], sbp: u64), align 16
            ctx = a0
            addr.near @a0, d_r_alclob
            invoke is_rule_hidden
            if r0 ~= 0 then
                goto .cac_done
            end
            arr = mem64[state + kyogre.ST_AL_CLOBS]
            cnt = mem64[state + kyogre.ST_AL_CLOB_LEN]
            if arr == 0 then
                goto .cac_done
            end
            idx = 0
            while idx <s cnt do
                rec = kyogre.ALC_SIZE
                rec *= idx
                rec += arr
                a0 = mem64[rec + kyogre.ALC_FILE]
                a1 = mem64[rec + kyogre.ALC_LINE]
                addr.near @a2, d_r_alclob
                invoke is_suppressed_at
                if r0 == 0 then
                    invoke sb_begin
                    mem64[stack + frame.sbp] = r0
                    addr.near @a0, d_s_ac_m1
                    invoke sb_cstr
                    a0 = mem64[rec + kyogre.ALC_RD]
                    invoke sb_cstr
                    addr.near @a0, d_s_ac_m2
                    invoke sb_cstr
                    t0 = mem64[rec + kyogre.ALC_SLOT]
                    if t0 == 0 then
                        addr.near @a0, d_s_ac_s0
                    elseif t0 == 1 then
                        addr.near @a0, d_s_ac_s1
                    else
                        addr.near @a0, d_s_ac_s2
                    end
                    invoke sb_cstr
                    addr.near @a0, d_s_ac_m3
                    invoke sb_cstr
                    a0 = mem64[rec + kyogre.ALC_WR]
                    invoke sb_cstr
                    addr.near @a0, d_s_ac_m4
                    invoke sb_cstr
                    a0 = mem64[rec + kyogre.ALC_WLINE]
                    invoke sb_u64
                    addr.near @a0, d_s_ac_m5
                    invoke sb_cstr
                    a0 = mem64[stack + frame.sbp]
                    invoke sb_end
                    addr_stack @a1, frame.fd
                    addr.near @t0, d_r_alclob
                    mem64[a1 + FD_RULE] = t0
                    t0 = mem64[rec + kyogre.ALC_FILE]
                    mem64[a1 + FD_FILE] = t0
                    t0 = mem64[rec + kyogre.ALC_LINE]
                    mem64[a1 + FD_LINE] = t0
                    mem64[a1 + FD_MSG] = r0
                    t0 = mem64[rec + kyogre.ALC_RD]
                    mem64[a1 + FD_ACT] = t0
                    addr.near @t0, d_s_ac_can
                    mem64[a1 + FD_CAN] = t0
                    addr.near @t0, d_s_ac_evs
                    mem64[a1 + FD_EVS] = t0
                    addr.near @t0, d_s_ac_cs
                    mem64[a1 + FD_CS] = t0
                    a0 = ctx
                    invoke push_finding_rec
                end
                idx += 1
            end
        .cac_done:
        end
        ret
    end

d_r_alclob: byte "alias-clobber", 0
d_s_ac_m1:  byte "read of portable `let` alias '", 0
d_s_ac_m2:  byte "' may read a value overwritten on ", 0
d_s_ac_s0:  byte "aapcs64 (x0)", 0
d_s_ac_s1:  byte "aapcs64 (x1)", 0
d_s_ac_s2:  byte "sysv_x64 (rdx)", 0
d_s_ac_m3:  byte " via cross-target alias '", 0
d_s_ac_m4:  byte "' (line ", 0
d_s_ac_m5:  byte ")", 0
d_s_ac_can: byte "use a non-aliasing scratch/temp register or save the value before writing the conflicting alias", 0
d_s_ac_evs: byte "distinct `let` aliases map to the same physical register on the active ABI but different registers on the counterpart portable ABI", 0
d_s_ac_cs:  byte "correctness (prevents silent cross-architecture register corruption)", 0
d_pc_xchg:   byte "xchg", 0
d_pc_xadd:   byte "xadd", 0
align 8
d_pc_x86_nodst:
    qword .px_cmp, .px_test, .px_push, .px_call, .px_ret, .px_iret, .px_iretq, .px_iretd, .px_iretw
    qword .px_sysret, .px_sysretq, .px_syscall, .px_hlt, .px_ud2, .px_out, .px_bt, .px_nop
    qword .px_pause, .px_lfence, .px_mfence, .px_sfence, .px_clflush, .px_int, .px_int3, 0
.px_cmp:     byte "cmp", 0
.px_test:    byte "test", 0
.px_push:    byte "push", 0
.px_call:    byte "call", 0
.px_ret:     byte "ret", 0
.px_iret:    byte "iret", 0
.px_iretq:   byte "iretq", 0
.px_iretd:   byte "iretd", 0
.px_iretw:   byte "iretw", 0
.px_sysret:  byte "sysret", 0
.px_sysretq: byte "sysretq", 0
.px_syscall: byte "syscall", 0
.px_hlt:     byte "hlt", 0
.px_ud2:     byte "ud2", 0
.px_out:     byte "out", 0
.px_bt:      byte "bt", 0
.px_nop:     byte "nop", 0
.px_pause:   byte "pause", 0
.px_lfence:  byte "lfence", 0
.px_mfence:  byte "mfence", 0
.px_sfence:  byte "sfence", 0
.px_clflush: byte "clflush", 0
.px_int:     byte "int", 0
.px_int3:    byte "int3", 0
align 8
d_pc_a64_nodst:
    qword .pa_cmp, .pa_cmn, .pa_tst, .pa_ccmp, .pa_ccmn
    qword .pa_str, .pa_strb, .pa_strh, .pa_stur, .pa_sturb, .pa_sturh
    qword .pa_stp, .pa_stnp, .pa_stlr, .pa_stlrb, .pa_stlrh, .pa_prfm
    qword .pa_cbz, .pa_cbnz, .pa_tbz, .pa_tbnz, .pa_b, .pa_bl, .pa_br, .pa_blr
    qword .pa_ret, .pa_svc, .pa_hvc, .pa_smc, .pa_eret, .pa_eretaa, .pa_eretab
    qword .pa_hlt, .pa_brk, .pa_nop, .pa_dmb, .pa_dsb, .pa_isb, .pa_msr
    qword .pa_ic, .pa_dc, .pa_tlbi, .pa_at, 0
.pa_cmp:    byte "cmp", 0
.pa_cmn:    byte "cmn", 0
.pa_tst:    byte "tst", 0
.pa_ccmp:   byte "ccmp", 0
.pa_ccmn:   byte "ccmn", 0
.pa_str:    byte "str", 0
.pa_strb:   byte "strb", 0
.pa_strh:   byte "strh", 0
.pa_stur:   byte "stur", 0
.pa_sturb:  byte "sturb", 0
.pa_sturh:  byte "sturh", 0
.pa_stp:    byte "stp", 0
.pa_stnp:   byte "stnp", 0
.pa_stlr:   byte "stlr", 0
.pa_stlrb:  byte "stlrb", 0
.pa_stlrh:  byte "stlrh", 0
.pa_prfm:   byte "prfm", 0
.pa_cbz:    byte "cbz", 0
.pa_cbnz:   byte "cbnz", 0
.pa_tbz:    byte "tbz", 0
.pa_tbnz:   byte "tbnz", 0
.pa_b:      byte "b", 0
.pa_bl:     byte "bl", 0
.pa_br:     byte "br", 0
.pa_blr:    byte "blr", 0
.pa_ret:    byte "ret", 0
.pa_svc:    byte "svc", 0
.pa_hvc:    byte "hvc", 0
.pa_smc:    byte "smc", 0
.pa_eret:   byte "eret", 0
.pa_eretaa: byte "eretaa", 0
.pa_eretab: byte "eretab", 0
.pa_hlt:    byte "hlt", 0
.pa_brk:    byte "brk", 0
.pa_nop:    byte "nop", 0
.pa_dmb:    byte "dmb", 0
.pa_dsb:    byte "dsb", 0
.pa_isb:    byte "isb", 0
.pa_msr:    byte "msr", 0
.pa_ic:     byte "ic", 0
.pa_dc:     byte "dc", 0
.pa_tlbi:   byte "tlbi", 0
.pa_at:     byte "at", 0
align 8
d_pc_a64_dst2:
    qword .pd_ldp, .pd_ldnp, .pd_ldpsw, .pd_ldxp, .pd_ldaxp, 0
.pd_ldp:   byte "ldp", 0
.pd_ldnp:  byte "ldnp", 0
.pd_ldpsw: byte "ldpsw", 0
.pd_ldxp:  byte "ldxp", 0
.pd_ldaxp: byte "ldaxp", 0

d_r_nosimd: byte "no-simd", 0
d_s_ns_m1:  byte "FP/SIMD instruction '", 0
d_s_ns_m2:  byte "' is forbidden under --no-simd (annotate with `// advise:ignore no-simd` or place in a `region ..., allow_simd`)", 0
d_s_ns_can: byte "remove FP/SIMD usage or move to an explicit `region ..., allow_simd` context-switch block", 0
d_s_ns_evs: byte "instruction accesses FP/SIMD/x87/vector state while --no-simd is active", 0
d_s_ns_cs:  byte "kernel/freestanding safety (prevents #NM/#UD and corrupting caller FPU state)", 0
align 8
d_ns_x86_tbl:
    qword .ns_emms, .ns_femms, .ns_vzu, .ns_vza, .ns_ldmx, .ns_stmx, .ns_vldmx, .ns_vstmx
    qword .ns_fxs, .ns_fxs64, .ns_fxr, .ns_fxr64, .ns_xs, .ns_xs64, .ns_xso, .ns_xso64
    qword .ns_xsc, .ns_xsc64, .ns_xss, .ns_xss64, .ns_xr, .ns_xr64, .ns_xrs, .ns_xrs64
    qword .ns_fninit, .ns_finit, .ns_fnclex, .ns_fclex, .ns_fwait, .ns_wait
    qword .ns_fldcw, .ns_fstcw, .ns_fnstcw, .ns_fstsw, .ns_fnstsw
    qword .ns_fldenv, .ns_fstenv, .ns_fnstenv, .ns_fsave, .ns_fnsave, .ns_frstor
    qword .ns_fld, .ns_fst, .ns_fstp, .ns_fild, .ns_fist, .ns_fistp, .ns_fisttp, 0
.ns_emms:    byte "emms", 0
.ns_femms:   byte "femms", 0
.ns_vzu:     byte "vzeroupper", 0
.ns_vza:     byte "vzeroall", 0
.ns_ldmx:    byte "ldmxcsr", 0
.ns_stmx:    byte "stmxcsr", 0
.ns_vldmx:   byte "vldmxcsr", 0
.ns_vstmx:   byte "vstmxcsr", 0
.ns_fxs:     byte "fxsave", 0
.ns_fxs64:   byte "fxsave64", 0
.ns_fxr:     byte "fxrstor", 0
.ns_fxr64:   byte "fxrstor64", 0
.ns_xs:      byte "xsave", 0
.ns_xs64:    byte "xsave64", 0
.ns_xso:     byte "xsaveopt", 0
.ns_xso64:   byte "xsaveopt64", 0
.ns_xsc:     byte "xsavec", 0
.ns_xsc64:   byte "xsavec64", 0
.ns_xss:     byte "xsaves", 0
.ns_xss64:   byte "xsaves64", 0
.ns_xr:      byte "xrstor", 0
.ns_xr64:    byte "xrstor64", 0
.ns_xrs:     byte "xrstors", 0
.ns_xrs64:   byte "xrstors64", 0
.ns_fninit:  byte "fninit", 0
.ns_finit:   byte "finit", 0
.ns_fnclex:  byte "fnclex", 0
.ns_fclex:   byte "fclex", 0
.ns_fwait:   byte "fwait", 0
.ns_wait:    byte "wait", 0
.ns_fldcw:   byte "fldcw", 0
.ns_fstcw:   byte "fstcw", 0
.ns_fnstcw:  byte "fnstcw", 0
.ns_fstsw:   byte "fstsw", 0
.ns_fnstsw:  byte "fnstsw", 0
.ns_fldenv:  byte "fldenv", 0
.ns_fstenv:  byte "fstenv", 0
.ns_fnstenv: byte "fnstenv", 0
.ns_fsave:   byte "fsave", 0
.ns_fnsave:  byte "fnsave", 0
.ns_frstor:  byte "frstor", 0
.ns_fld:     byte "fld", 0
.ns_fst:     byte "fst", 0
.ns_fstp:    byte "fstp", 0
.ns_fild:    byte "fild", 0
.ns_fist:    byte "fist", 0
.ns_fistp:   byte "fistp", 0
.ns_fisttp:  byte "fisttp", 0

d_r_cpuf:    byte "cpu-feature-mismatch", 0
d_s_cf_d1:   byte "instruction '", 0
d_s_cf_d2:   byte "' requires CPU feature '", 0
d_s_cf_d3:   byte "', which is not declared in region '", 0
d_s_cf_dcan: byte "move instruction to a region declaring the required feature or add it to `requires=`", 0
d_s_cf_devs: byte "enclosing region has explicit `requires=` without the required CPU extension", 0
d_s_cf_dcs:  byte "correctness (prevents #UD on CPUs without the extension)", 0
d_s_cf_t1:   byte "call/branch to '", 0
d_s_cf_t2:   byte "' (region '", 0
d_s_cf_t3:   byte "') transitively requires CPU feature '", 0
d_s_cf_tcan: byte "guard dispatch outside `requires=` baseline regions, add the feature to `requires=`, or annotate with `// advise:ignore cpu-feature-mismatch`", 0
d_s_cf_tevs: byte "callee region transitively requires a CPU extension absent from caller region's `requires=`", 0
d_s_cf_tcs:  byte "correctness (prevents #UD via unguarded cross-tier call)", 0

align 4
cmp_cstr_lex:
    do
        let a @ abi.arg0, b @ abi.arg1, c1 @ abi.arg2, c2 @ abi.arg3, res @ abi.ret0
        if a == 0 then
            if b == 0 then
                res = 0
            else
                res = -1
            end
            ret
        end
        if b == 0 then
            res = 1
            ret
        end
        repeat
            c1 = mem8[a]
            a += 1
            c2 = mem8[b]
            b += 1
            if c1 ~= c2 then
                c1 -= c2
                res := c1
                ret
            end
        until c1 == 0
        res = 0
        ret
    end

// sort_findings(arg0=AdviseCtx*) — deterministic insertion sort by (file, line, rule_id)
align 4
sort_findings:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg2, u1 @ abi.arg3
        let arr @ abi.s0, flen @ abi.s1, i @ abi.s2, j @ abi.s3, prev_p @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: u8[64]), align 16
            arr = mem64[a0 + AC_FINDINGS]
            flen = mem64[a0 + AC_FIND_LEN]
            if flen >=s 2 then
                i = 1
                while i <s flen do
                    // Copy findings[i] into tmp
                    t0 = i
                    t0 <<= 6
                    t0 += arr
                    addr_stack @t1, frame.tmp
                    u0 = 0
                    while u0 <s 8 do
                        u1 = mem64[t0 + u0 * 8]
                        mem64[t1 + u0 * 8] = u1
                        u0 += 1
                    end
                    j = i
                    while j ~= 0 do
                        t0 = j
                        t0 -= 1
                        t0 <<= 6
                        prev_p = arr
                        prev_p += t0
                        addr_stack @a1, frame.tmp
                        a0 = mem64[prev_p + FD_FILE]
                        a1 = mem64[a1 + FD_FILE]
                        invoke cmp_cstr_lex
                        if r0 <s 0 then
                            break
                        end
                        if r0 == 0 then
                            addr_stack @t1, frame.tmp
                            u0 = mem64[prev_p + FD_LINE]
                            u1 = mem64[t1 + FD_LINE]
                            if u0 <s u1 then
                                break
                            end
                            if u0 == u1 then
                                a0 = mem64[prev_p + FD_RULE]
                                a1 = mem64[t1 + FD_RULE]
                                invoke cmp_cstr_lex
                                if r0 <=s 0 then
                                    break
                                end
                            end
                        end
                        // Shift findings[j-1] -> findings[j]
                        t0 = j
                        t0 <<= 6
                        t0 += arr
                        u0 = 0
                        while u0 <s 8 do
                            u1 = mem64[prev_p + u0 * 8]
                            mem64[t0 + u0 * 8] = u1
                            u0 += 1
                        end
                        j -= 1
                    end
                    // Insert tmp at findings[j]
                    t0 = j
                    t0 <<= 6
                    t0 += arr
                    addr_stack @t1, frame.tmp
                    u0 = 0
                    while u0 <s 8 do
                        u1 = mem64[t1 + u0 * 8]
                        mem64[t0 + u0 * 8] = u1
                        u0 += 1
                    end
                    i += 1
                end
            end
        end
        ret
    end

// ============================================================================
// Top-Level Entry: run_advise()
// ============================================================================

align 4
run_advise:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg1
        let ctx @ abi.s0, arr @ abi.s1, flen @ abi.s2, idx @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(adv_flags: u64, fname: u64, run_proven: u64, run_lint: u64, run_fmt: u64, pin_only: u64), align 16
            // Allocate AdviseCtx on arena and Finding[1024]
            a0 = AC_SIZE
            invoke sys.alloc
            ctx = r0
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[ctx + AC_ORIG_BIN] = t0
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0

            movi @a0, 1024 * FD_SIZE
            invoke sys.alloc
            mem64[ctx + AC_FINDINGS] = r0

            // Compute mode flags: run_proven, run_lint, run_fmt, pin_only
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            mem64[stack + frame.adv_flags] = t0
            t1 = 0
            mem64[stack + frame.run_proven] = t1
            mem64[stack + frame.run_lint] = t1
            mem64[stack + frame.run_fmt] = t1
            mem64[stack + frame.pin_only] = t1

            t1 = t0
            t1 &= kyogre.ADVF_STRICT
            if t1 ~= 0 then
                // `kyogre check`: proven + contracts always; lint only if --lint (or --pin-safe -> pin_only); fmt only if --fmt
                t1 = 1
                mem64[stack + frame.run_proven] = t1
                t1 = t0
                t1 &= kyogre.ADVF_LINT
                if t1 ~= 0 then
                    t1 = 1
                    mem64[stack + frame.run_lint] = t1
                else
                    t1 = t0
                    t1 &= kyogre.ADVF_PIN_SAFE
                    if t1 ~= 0 then
                        t1 = 1
                        mem64[stack + frame.run_lint] = t1
                        mem64[stack + frame.pin_only] = t1
                    end
                end
                t1 = t0
                t1 &= kyogre.ADVF_FMT
                if t1 ~= 0 then
                    t1 = 1
                    mem64[stack + frame.run_fmt] = t1
                end
            else
                // `kyogre advise`:
                // - neither --lint nor --fmt: proven + lint + fmt
                // - --fmt alone: only fmt
                // - --lint alone: only lint
                // - both --lint and --fmt: lint + fmt
                movi @u0, kyogre.ADVF_LINT | kyogre.ADVF_FMT
                t1 = t0
                t1 &= u0
                if t1 == 0 then
                    t1 = 1
                    mem64[stack + frame.run_proven] = t1
                    mem64[stack + frame.run_lint] = t1
                    mem64[stack + frame.run_fmt] = t1
                else
                    t1 = t0
                    t1 &= kyogre.ADVF_LINT
                    if t1 ~= 0 then
                        t1 = 1
                        mem64[stack + frame.run_lint] = t1
                    end
                    t1 = t0
                    t1 &= kyogre.ADVF_FMT
                    if t1 ~= 0 then
                        t1 = 1
                        mem64[stack + frame.run_fmt] = t1
                    end
                end
            end

            // Respect --no-lint and --no-fmt overrides
            t1 = t0
            t1 &= kyogre.ADVF_NO_LINT
            if t1 ~= 0 then
                t1 = 0
                mem64[stack + frame.run_lint] = t1
            end
            t1 = t0
            t1 &= kyogre.ADVF_NO_FMT
            if t1 ~= 0 then
                t1 = 0
                mem64[stack + frame.run_fmt] = t1
            end

            // 1-4. CFG, contracts, CPU features, alias clobbers, proven & intent rules
            t0 = mem64[stack + frame.run_proven]
            t1 = mem64[stack + frame.adv_flags]
            t1 &= kyogre.ADVF_CONTRACTS
            t0 |= t1
            if t0 ~= 0 then
                a0 = ctx
                invoke build_cfg

                a0 = ctx
                invoke advise_contracts.check_contracts
            end

            t0 = mem64[stack + frame.run_proven]
            if t0 ~= 0 then
                a0 = ctx
                invoke check_region_features
                a0 = ctx
                invoke check_alias_clobber

                a0 = ctx
                invoke advise_rules.check_repeat_zero_test
                a0 = ctx
                invoke advise_rules.check_zero_branch
                a0 = ctx
                invoke advise_rules.check_branch_to_next
                a0 = ctx
                invoke advise_rules.check_redundant_move
                a0 = ctx
                invoke advise_rules.check_multiply_add
                a0 = ctx
                invoke advise_rules.check_address_arithmetic
                a0 = ctx
                invoke advise_rules.check_constant_materialization
                a0 = ctx
                invoke advise_rules.check_direct_match_dispatch
                a0 = ctx
                invoke advise_rules.check_x86_proven_rules

                a0 = ctx
                invoke advise_rules.check_flag_source
                a0 = ctx
                invoke advise_intent.check_paired_memory
                a0 = ctx
                invoke advise_intent.check_indexed_memory
                a0 = ctx
                invoke advise_intent.check_tail_call
                a0 = ctx
                invoke advise_intent.check_leaf_frame
                a0 = ctx
                invoke advise_intent.check_loop_backedge
                a0 = ctx
                invoke advise_intent.check_accumulator_chain
                a0 = ctx
                invoke advise_intent.check_vectorization
            end

            // 4b1. Style & idiom linter (--lint / default advise / --pin-safe)
            t0 = mem64[stack + frame.run_lint]
            if t0 ~= 0 then
                a0 = ctx
                u0 = mem64[stack + frame.pin_only]
                invoke advise_lint.run_lint
            end

            // 4b2. Formatting check & composed actuation (edits -> optional format -> actuate ONCE)
            a0 = ctx
            u0 = mem64[stack + frame.run_fmt]
            invoke advise_fmt.check_and_format

            // 4c. Deterministic ordering by (file, line, rule_id)
            a0 = ctx
            invoke sort_findings

            // 5. Format findings into ST_OUT_BUF
            arr = mem64[ctx + AC_FINDINGS]
            flen = mem64[ctx + AC_FIND_LEN]
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            mem64[stack + frame.adv_flags] = t0
            idx = 0
            while idx <s flen do
                if idx ~= 0 then
                    a0 = 10
                    invoke sys.out_push_byte
                end
                cur = idx
                cur <<= 6
                cur += arr
                t0 = mem64[cur + FD_FILE]
                if t0 == 0 then
                    addr.near @t0, d_s_in_def
                end
                mem64[stack + frame.fname] = t0
                a0 = t0
                invoke sys.out_cstr
                a0 = ':'
                invoke sys.out_push_byte
                a0 = mem64[cur + FD_LINE]
                invoke sys.out_dec
                addr.near @a0, d_s_c1_lb
                invoke sys.out_cstr
                a0 = mem64[cur + FD_RULE]
                invoke sys.out_cstr
                addr.near @a0, d_s_rb_nl
                invoke sys.out_cstr
                a0 = mem64[cur + FD_MSG]
                invoke sys.out_cstr
                a0 = 10
                invoke sys.out_push_byte

                t0 = mem64[stack + frame.adv_flags]
                t0 &= kyogre.ADVF_EXPLAIN
                if t0 ~= 0 then
                    addr.near @a0, d_s_ex_span
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.fname]
                    invoke sys.out_cstr
                    a0 = ':'
                    invoke sys.out_push_byte
                    a0 = mem64[cur + FD_LINE]
                    invoke sys.out_dec
                    addr.near @a0, d_s_ex_c1nl
                    invoke sys.out_cstr
                    addr.near @a0, d_s_ex_act
                    invoke sys.out_cstr
                    a0 = mem64[cur + FD_ACT]
                    invoke sys.out_cstr
                    a0 = 10
                    invoke sys.out_push_byte
                    addr.near @a0, d_s_ex_can
                    invoke sys.out_cstr
                    a0 = mem64[cur + FD_CAN]
                    invoke sys.out_cstr
                    a0 = 10
                    invoke sys.out_push_byte
                    addr.near @a0, d_s_ex_evs
                    invoke sys.out_cstr
                    a0 = mem64[cur + FD_EVS]
                    invoke sys.out_cstr
                    a0 = 10
                    invoke sys.out_push_byte
                    addr.near @a0, d_s_ex_cs
                    invoke sys.out_cstr
                    a0 = mem64[cur + FD_CS]
                    invoke sys.out_cstr
                    a0 = 10
                    invoke sys.out_push_byte
                end
                idx += 1
            end

            r0 = 0
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_STRICT
            if t0 ~= 0 then
                addr.near @a0, d_s_sum_pre
                invoke sys.out_cstr
                a0 = mem64[ctx + AC_CT_PROVEN]
                invoke sys.out_dec
                addr.near @a0, d_s_sum_prov
                invoke sys.out_cstr
                a0 = mem64[ctx + AC_CT_VIOL]
                invoke sys.out_dec
                addr.near @a0, d_s_sum_viol
                invoke sys.out_cstr
                a0 = mem64[ctx + AC_CT_UNPROV]
                invoke sys.out_dec
                addr.near @a0, d_s_sum_unpr
                invoke sys.out_cstr
                a0 = mem64[ctx + AC_FIND_LEN]
                invoke sys.out_dec
                addr.near @a0, d_s_sum_find
                invoke sys.out_cstr
                t0 = mem64[ctx + AC_CT_VIOL]
                t1 = mem64[ctx + AC_CT_UNPROV]
                t0 |= t1
                u0 = mem64[ctx + AC_FIND_LEN]
                t0 |= u0
                if t0 ~= 0 then
                    r0 = 1
                else
                    r0 = 0
                end
            end
        end
        ret
    end

d_s_in_def:   byte "<input>", 0
d_s_c1_lb:    byte ":1 [", 0
d_s_rb_nl:    byte "]\n", 0
d_s_ex_span:  byte "  span: ", 0
d_s_ex_c1nl:  byte ":1\n", 0
d_s_ex_act:   byte "  actual: ", 0
d_s_ex_can:   byte "  candidate: ", 0
d_s_ex_evs:   byte "  evidence: ", 0
d_s_ex_cs:    byte "  cost scope: ", 0
d_s_sum_pre:  byte "# check summary: ", 0
d_s_sum_prov: byte " proven, ", 0
d_s_sum_viol: byte " violated, ", 0
d_s_sum_unpr: byte " unproven, ", 0
d_s_sum_find: byte " findings\n", 0
