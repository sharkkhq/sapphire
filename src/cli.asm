// Clean-cut verb-first CLI parser for Kyogre

// Verb IDs (also bitmasks for option-verb compatibility)
VERB_NONE   = 0
VERB_BUILD  = 1
VERB_CHECK  = 2
VERB_ADVISE = 4
VERB_DISASM = 8
VERB_EXPAND = 16
VERB_HELP   = 32

VB_ALL      = 31    // BUILD | CHECK | ADVISE | DISASM | EXPAND
VB_ASM      = 23    // BUILD | CHECK | ADVISE | EXPAND
VB_OUT      = 25    // BUILD | DISASM | EXPAND
VB_REMAP    = 17    // BUILD | EXPAND
VB_ADV      = 6     // CHECK | ADVISE

// Parse result codes
PARSE_OK    = 0
PARSE_HELP  = 1
PARSE_ERR   = 2

// Option IDs: 1..16 are boolean flags; 17..32 take a value
OPT_NONE      = 0
OPT_HELP      = 1
OPT_PRUNE     = 2
OPT_NO_PRUNE  = 3
OPT_CONTRACTS = 4
OPT_EXPLAIN   = 5
OPT_INTENT    = 6
OPT_NO_SIMD   = 7
OPT_LINT      = 8
OPT_FMT       = 9
OPT_FIX       = 10
OPT_UNSAFE    = 11
OPT_DIFF      = 12
OPT_ALL_FILES = 13
OPT_PIN_SAFE  = 14
OPT_NO_LINT   = 15
OPT_NO_FMT    = 16
OPT_FIRST_VAL = 17
OPT_TARGET    = 17
OPT_GPU       = 18
OPT_EMIT      = 19
OPT_STD       = 20
OPT_INCLUDE   = 21
OPT_DEFINE    = 22
OPT_OUTPUT    = 23
OPT_DEFOGGER  = 24
OPT_MAP       = 25
OPT_LIST      = 26
OPT_DEPS      = 27
OPT_REMAP     = 28
OPT_HIDE      = 29
OPT_FORMAT    = 30
OPT_BITS      = 31
OPT_ORG       = 32

// Option descriptor flags
OF_VAL   = 1
OF_GLUED = 2

// Parsed CLI configuration (104 bytes)
struct CliCfg
    in_path:       u64
    out_path:      u64
    bits_explicit: u64
    verb:          u64
    ntargets:      u64
    targets:       u64[8]
end
assert CliCfg.SIZE == 104

CFG_IN       = CliCfg.in_path
CFG_OUT      = CliCfg.out_path
CFG_BITS_EXP = CliCfg.bits_explicit
CFG_VERB     = CliCfg.verb
CFG_NTARGETS = CliCfg.ntargets
CFG_TARGETS  = CliCfg.targets
CFG_SIZE     = CliCfg.SIZE

// ============================================================================
// Contracts
// ============================================================================

contract print_usage
    inputs    abi.arg0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
    stack_max 128
    stack_net 0
end
contract apply_asm_val_opt
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
contract apply_extra_val_opt
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
contract parse_verb_args
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 640
    stack_net 0
end

contract parse_verb
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 64
    stack_net 0
end

contract match_long_opt
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract parse_target
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract parse_target_list
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract parse_gpu
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract add_adv_hide
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract lookup_opt
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 80
    stack_net 0
end

// ============================================================================
// Implementations
// ============================================================================

align 4
// print_usage(arg0=fd)
print_usage:
    do
        let a1 @ abi.arg1
        frame save abi.lr, align 16
            addr.near @a1, msg_usage
            invoke sys.write_cstr
        end
        ret
    end

align 4
// parse_verb(arg0=str) -> ret0=VERB_* (VERB_NONE if unknown)
parse_verb:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let s_in @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_in = a0
            addr.near @tbl, verb_tbl
            repeat
                a1 = mem64[tbl]
                if a1 == 0 then
                    res = VERB_NONE
                    break
                end
                a0 = s_in
                invoke sys.streq
                if res ~= 0 then
                    res = mem64[tbl + 8]
                    break
                end
                tbl += 16
            until tbl == 0
        end
        ret
    end

align 4
// match_long_opt(arg0=arg, arg1=name) -> ret0=0 (no match), 1 (exact), 2 ('=' match, ret1=val_ptr)
match_long_opt:
    do
        let arg @ abi.arg0, name @ abi.arg1
        let p_arg @ abi.arg3, p_name @ abi.arg4, idx @ abi.arg5
        let ca @ abi.t0, cn @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        p_arg = arg
        p_name = name
        idx = 0
        r0 = 0
        r1 = 0
        repeat
            cn:32 = mem8[p_name + idx]
            if cn:32 == 0 then
                break
            end
            ca:32 = mem8[p_arg + idx]
            if ca:32 ~= cn:32 then
                ret
            end
            idx += 1
        until cn:32 == 0
        ca:32 = mem8[p_arg + idx]
        if ca:32 == 0 then
            r0 = 1
            ret
        end
        if ca:32 == '=' then
            r0 = 2
            r1 = p_arg
            r1 += idx
            r1 += 1
        end
        ret
    end

align 4
// parse_target(arg0=str) -> ret0=canonical_name_cstr (non-zero) or 0 (invalid)
parse_target:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
        let s_in @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_in = a0
            addr.near @tbl, target_tbl
            repeat
                a1 = mem64[tbl]
                if a1 == 0 then
                    res = 0
                    break
                end
                a0 = s_in
                invoke sys.streq
                if res ~= 0 then
                    t0 = mem64[tbl + 8]
                    mem64[state + kyogre.ST_ARCH] = t0
                    t0 = mem64[tbl + 16]
                    mem64[state + kyogre.ST_ABI] = t0
                    t0 = mem64[tbl + 24]
                    mem64[state + kyogre.ST_ABI_NAME] = t0
                    res = mem64[tbl]
                    break
                end
                tbl += 32
            until tbl == 0
        end
        ret
    end

align 4
// parse_target_list(arg0=str, arg1=cfg) -> ret0=1 (ok) / 0 (invalid)
parse_target_list:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let p @ abi.s0, cfg @ abi.s1, cnt @ abi.s2, seg_len @ abi.s3, chr @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tok: u8[32]), align 16
            p = a0
            cfg = a1
            cnt = 0
        .ptl_next:
            seg_len = 0
            addr_stack @a0, frame.tok
            repeat
                chr = mem8[p]
                if chr == 0 then
                    break
                end
                if chr == ',' then
                    break
                end
                if seg_len >=s 31 then
                    r0 = 0
                    goto .ptl_ret
                end
                mem8[a0 + seg_len] = chr
                seg_len += 1
                p += 1
            until chr == 0
            if seg_len == 0 then
                r0 = 0
                goto .ptl_ret
            end
            if cnt >=s 8 then
                r0 = 0
                goto .ptl_ret
            end
            t0 = 0
            mem8[a0 + seg_len] = t0
            invoke parse_target
            if r0 == 0 then
                goto .ptl_ret
            end
            // Reject duplicate canonical targets
            t0 = 0
            while t0 <s cnt do
                t1 = t0
                t1 <<= 3
                t1 += CFG_TARGETS
                t1 = mem64[cfg + t1]
                if t1 == r0 then
                    r0 = 0
                    goto .ptl_ret
                end
                t0 += 1
            end
            t1 = cnt
            t1 <<= 3
            t1 += CFG_TARGETS
            mem64[cfg + t1] = r0
            cnt += 1
            if chr == ',' then
                p += 1
                goto .ptl_next
            end
            mem64[cfg + CFG_NTARGETS] = cnt
            // Leave active state configured to targets[0]
            a0 = mem64[cfg + CFG_TARGETS]
            invoke parse_target
            r0 = 1
        .ptl_ret:
        end
        ret
    end

align 4
// parse_gpu(arg0=str) -> ret0=1 (ok) / 0 (invalid)
parse_gpu:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
        let s_in @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_in = a0
            addr.near @tbl, gpu_tbl
            repeat
                a1 = mem64[tbl]
                if a1 == 0 then
                    res = 0
                    break
                end
                a0 = s_in
                invoke sys.streq
                if res ~= 0 then
                    t0 = mem64[tbl + 8]
                    mem64[state + kyogre.ST_GPU] = t0
                    t0 = mem64[tbl]
                    mem64[state + kyogre.ST_GPU_NAME] = t0
                    res = 1
                    break
                end
                tbl += 16
            until tbl == 0
        end
        ret
    end

align 4
// add_adv_hide(arg0=rule_cstr)
add_adv_hide:
    do
        let a0 @ abi.arg0, arr @ abi.arg1, cnt @ abi.arg2, r0 @ abi.ret0
        let rule @ abi.s0
        frame save abi.lr, abi.s0, align 16
            rule = a0
            arr = mem64[state + kyogre.ST_ADV_HIDES]
            if arr == 0 then
                a0 = 64 * 8
                invoke sys.alloc
                arr = r0
                mem64[state + kyogre.ST_ADV_HIDES] = arr
            end
            cnt = mem64[state + kyogre.ST_ADV_HIDE_LEN]
            if cnt <s 64 then
                mem64[arr + cnt * 8] = rule
                cnt += 1
                mem64[state + kyogre.ST_ADV_HIDE_LEN] = cnt
            end
        end
        ret
    end

align 4
// lookup_opt(arg0=arg, arg1=verb_bit) -> ret0=opt_id (0=unknown, -1=bool with '='), ret1=inline_val_or_0
lookup_opt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let arg @ abi.s0, vbit @ abi.s1, tbl @ abi.s2, sch @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            arg = a0
            vbit = a1
            addr.near @tbl, opt_tbl
            r0 = 0
            r1 = 0
            t0:32 = mem8[arg + 1]
            if t0:32 == '-' then
                // Long option: --name or --name=val
                t0 = mem64[tbl]
                while t0 ~= 0 do
                    t1 = mem64[tbl + 32]
                    t1 &= vbit
                    if t1 ~= 0 then
                        a0 = arg
                        a1 = mem64[tbl + 16]
                        invoke match_long_opt
                        if r0 == 1 then
                            r0 = mem64[tbl]
                            r1 = 0
                            break
                        end
                        if r0 == 2 then
                            t0 = mem64[tbl + 24]
                            t0 &= OF_VAL
                            if t0 == 0 then
                                r0 = -1
                                r1 = 0
                            else
                                r0 = mem64[tbl]
                            end
                            break
                        end
                    end
                    tbl += 40
                    t0 = mem64[tbl]
                end
            else
                // Short option: -X (or -Xval if OF_GLUED)
                sch = t0
                if sch ~= 0 then
                    t0 = mem64[tbl]
                    while t0 ~= 0 do
                        t1 = mem64[tbl + 32]
                        t1 &= vbit
                        if t1 ~= 0 then
                            t1 = mem64[tbl + 8]
                            if t1 == sch then
                                t0:32 = mem8[arg + 2]
                                if t0:32 == 0 then
                                    r0 = mem64[tbl]
                                    r1 = 0
                                else
                                    t1 = mem64[tbl + 24]
                                    t1 &= OF_GLUED
                                    if t1 ~= 0 then
                                        r0 = mem64[tbl]
                                        r1 = arg
                                        r1 += 2
                                    end
                                end
                                break
                            end
                        end
                        tbl += 40
                        t0 = mem64[tbl]
                    end
                end
            end
        end
        ret
    end

align 4
// apply_asm_val_opt(arg0=opt_id, arg1=val, arg2=cfg) -> ret0=PARSE_OK|PARSE_ERR
// Handles OPT_TARGET..OPT_OUTPUT (7..13)
apply_asm_val_opt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        let oid @ abi.s0, val @ abi.s1, cfg @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            oid = a0
            val = a1
            cfg = a2
            match oid
            when OPT_TARGET then
                t0 = mem64[cfg + CFG_VERB]
                if t0 == VERB_CHECK then
                    a0 = val
                    a1 = cfg
                    invoke parse_target_list
                else
                    a0 = val
                    invoke parse_target
                end
                if r0 == 0 then
                    a0 = 2
                    addr.near @a1, msg_bad_target
                    invoke sys.write_cstr
                    r0 = PARSE_ERR
                else
                    r0 = PARSE_OK
                end
            when OPT_GPU then
                a0 = val
                invoke parse_gpu
                if r0 == 0 then
                    a0 = 2
                    addr.near @a1, msg_bad_gpu
                    invoke sys.write_cstr
                    r0 = PARSE_ERR
                else
                    r0 = PARSE_OK
                end
            when OPT_EMIT then
                a0 = val
                addr.near @a1, str_emit_bin
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    mem64[state + kyogre.ST_OUT_FMT] = t0
                    r0 = PARSE_OK
                else
                    a0 = val
                    addr.near @a1, str_emit_obj
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = kyogre.FMT_ELF64_OBJ
                        mem64[state + kyogre.ST_OUT_FMT] = t0
                        r0 = PARSE_OK
                    else
                        a0 = val
                        addr.near @a1, str_emit_gex
                        invoke sys.streq
                        if r0 ~= 0 then
                            t0 = kyogre.FMT_GEX
                            mem64[state + kyogre.ST_OUT_FMT] = t0
                            r0 = PARSE_OK
                        else
                            a0 = 2
                            addr.near @a1, msg_bad_emit
                            invoke sys.write_cstr
                            r0 = PARSE_ERR
                        end
                    end
                end
            when OPT_STD then
                mem64[state + kyogre.ST_STD_DIR] = val
                r0 = PARSE_OK
            when OPT_INCLUDE then
                a0 = val
                invoke core_decl.add_inc_dir
                r0 = PARSE_OK
            when OPT_DEFINE then
                a0 = val
                invoke core_decl.add_cli_define
                if r0 == 0 then
                    a0 = 2
                    addr.near @a1, msg_bad_opt
                    invoke sys.write_cstr
                    r0 = PARSE_ERR
                else
                    r0 = PARSE_OK
                end
            else
                // OPT_OUTPUT
                mem64[cfg + CFG_OUT] = val
                r0 = PARSE_OK
            end
        end
        ret
    end

align 4
// apply_extra_val_opt(arg0=opt_id, arg1=val, arg2=cfg) -> ret0=PARSE_OK|PARSE_ERR
// Handles OPT_DEFOGGER..OPT_ORG (14..22)
apply_extra_val_opt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let oid @ abi.s0, val @ abi.s1, cfg @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            oid = a0
            val = a1
            cfg = a2
            match oid
            when OPT_DEFOGGER then
                mem64[state + kyogre.ST_DEFOGGER_PATH] = val
                r0 = PARSE_OK
            when OPT_MAP then
                mem64[state + kyogre.ST_MAP_PATH] = val
                r0 = PARSE_OK
            when OPT_LIST then
                mem64[state + kyogre.ST_LIST_PATH] = val
                r0 = PARSE_OK
            when OPT_DEPS then
                mem64[state + kyogre.ST_DEP_PATH] = val
                r0 = PARSE_OK
            when OPT_REMAP then
                a0 = val
                invoke debug_info.add_path_prefix_map
                if r0 == 0 then
                    a0 = 2
                    addr.near @a1, msg_bad_opt
                    invoke sys.write_cstr
                    r0 = PARSE_ERR
                else
                    r0 = PARSE_OK
                end
            when OPT_HIDE then
                a0 = val
                invoke add_adv_hide
                r0 = PARSE_OK
            when OPT_FORMAT then
                a0 = val
                addr.near @a1, str_fmt_listing
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    mem64[state + kyogre.ST_DIS_SRC] = t0
                    r0 = PARSE_OK
                else
                    a0 = val
                    addr.near @a1, str_fmt_asm
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 1
                        mem64[state + kyogre.ST_DIS_SRC] = t0
                        r0 = PARSE_OK
                    else
                        a0 = 2
                        addr.near @a1, msg_bad_format
                        invoke sys.write_cstr
                        r0 = PARSE_ERR
                    end
                end
            when OPT_BITS then
                a0 = val
                invoke sys.parse_u64
                if r1 == 0 then
                    a0 = 2
                    addr.near @a1, msg_bad_bits
                    invoke sys.write_cstr
                    r0 = PARSE_ERR
                else
                    match r0
                    when 16, 32, 64 then
                        mem64[state + kyogre.ST_DIS_BITS] = r0
                        t0 = 1
                        mem64[cfg + CFG_BITS_EXP] = t0
                        r0 = PARSE_OK
                    else
                        a0 = 2
                        addr.near @a1, msg_bad_bits
                        invoke sys.write_cstr
                        r0 = PARSE_ERR
                    end
                end
            else
                // OPT_ORG
                a0 = val
                invoke sys.parse_u64
                if r1 == 0 then
                    a0 = 2
                    addr.near @a1, msg_bad_opt
                    invoke sys.write_cstr
                    r0 = PARSE_ERR
                else
                    mem64[state + kyogre.ST_ORG] = r0
                    r0 = PARSE_OK
                end
            end
        end
        ret
    end

align 4
// parse_verb_args(arg0=verb_bit, arg1=argc, arg2=argv, arg3=cfg) -> ret0=PARSE_OK|PARSE_HELP|PARSE_ERR
parse_verb_args:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let vbit @ abi.s0, argc @ abi.s1, argv @ abi.s2, cfg @ abi.s3, idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(after_dd: u64, cur_arg: u64), align 16
            vbit = a0
            argc = a1
            argv = a2
            cfg = a3

            t0 = 0
            mem64[cfg + CFG_IN] = t0
            mem64[cfg + CFG_OUT] = t0
            mem64[cfg + CFG_BITS_EXP] = t0
            mem64[cfg + CFG_VERB] = vbit
            mem64[stack + frame.after_dd] = t0

            match vbit
            when VERB_DISASM then
                t0 = 64
                mem64[state + kyogre.ST_DIS_BITS] = t0
                t0 = 0
                mem64[state + kyogre.ST_DIS_SRC] = t0
                mem64[state + kyogre.ST_ORG] = t0
            when VERB_CHECK then
                t0 = 1
                mem64[state + kyogre.ST_COLLECT_ADV] = t0
                t0 = kyogre.ADVF_STRICT
                mem64[state + kyogre.ST_ADV_FLAGS] = t0
            when VERB_ADVISE then
                t0 = 1
                mem64[state + kyogre.ST_COLLECT_ADV] = t0
            when VERB_EXPAND then
                t0 = 1
                mem64[state + kyogre.ST_SHOW_EXPAND] = t0
            end

            idx = 2
        .pva_loop:
            if idx >=s argc then
                goto .pva_done
            end
            t0 = mem64[argv + idx * 8]
            mem64[stack + frame.cur_arg] = t0

            t1 = mem64[stack + frame.after_dd]
            if t1 == 0 then
                t1:32 = mem8[t0]
                if t1:32 == '-' then
                    t1:32 = mem8[t0 + 1]
                    if t1:32 == '-' then
                        t1:32 = mem8[t0 + 2]
                        if t1:32 == 0 then
                            t0 = 1
                            mem64[stack + frame.after_dd] = t0
                            idx += 1
                            goto .pva_loop
                        end
                    end
                    a0 = t0
                    a1 = vbit
                    invoke lookup_opt
                    if r0 <=s 0 then
                        a0 = 2
                        addr.near @a1, msg_bad_opt
                        invoke sys.write_cstr
                        r0 = PARSE_ERR
                        goto .pva_ret
                    end
                    if r0 == OPT_HELP then
                        r0 = PARSE_HELP
                        goto .pva_ret
                    end
                    if r0 <s OPT_FIRST_VAL then
                        match r0
                        when OPT_PRUNE then
                            t0 = 1
                            mem64[state + kyogre.ST_GC_ENABLED] = t0
                        when OPT_NO_PRUNE then
                            t0 = 0
                            mem64[state + kyogre.ST_GC_ENABLED] = t0
                        when OPT_CONTRACTS then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_CONTRACTS
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_EXPLAIN then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_EXPLAIN
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_NO_SIMD then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_NO_SIMD
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_LINT then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_LINT
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_FMT then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_FMT
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_FIX then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_FIX
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_UNSAFE then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_UNSAFE
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_DIFF then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_DIFF
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_ALL_FILES then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_ALL_FILES
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_PIN_SAFE then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_PIN_SAFE
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_NO_LINT then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_NO_LINT
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        when OPT_NO_FMT then
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_NO_FMT
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        else
                            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                            t0 |= kyogre.ADVF_INTENT
                            mem64[state + kyogre.ST_ADV_FLAGS] = t0
                        end
                        idx += 1
                        goto .pva_loop
                    end
                    // Value option
                    a0 := r0
                    a1 := r1
                    if a1 == 0 then
                        idx += 1
                        if idx >=s argc then
                            a0 = 2
                            addr.near @a1, msg_bad_opt
                            invoke sys.write_cstr
                            r0 = PARSE_ERR
                            goto .pva_ret
                        end
                        a1 = mem64[argv + idx * 8]
                    end
                    a2 = cfg
                    if a0 <=s OPT_OUTPUT then
                        invoke apply_asm_val_opt
                    else
                        invoke apply_extra_val_opt
                    end
                    if r0 ~= PARSE_OK then
                        goto .pva_ret
                    end
                    idx += 1
                    goto .pva_loop
                end
            end

            // Positional input argument
            t1 = mem64[cfg + CFG_IN]
            if t1 ~= 0 then
                a0 = 2
                addr.near @a1, msg_extra_pos
                invoke sys.write_cstr
                r0 = PARSE_ERR
                goto .pva_ret
            end
            t0 = mem64[stack + frame.cur_arg]
            mem64[cfg + CFG_IN] = t0
            idx += 1
            goto .pva_loop

        .pva_done:
            t0 = mem64[cfg + CFG_IN]
            if t0 == 0 then
                a0 = 2
                addr.near @a1, msg_missing_in
                invoke sys.write_cstr
                r0 = PARSE_ERR
                goto .pva_ret
            end
            if vbit == VERB_DISASM then
                t0 = mem64[cfg + CFG_BITS_EXP]
                if t0 ~= 0 then
                    t1 = mem64[state + kyogre.ST_ARCH]
                    if t1 == kyogre.ARCH_AARCH64 then
                        a0 = 2
                        addr.near @a1, msg_bits_a64
                        invoke sys.write_cstr
                        r0 = PARSE_ERR
                        goto .pva_ret
                    end
                end
            end
            if vbit == VERB_EXPAND then
                t0 = mem64[cfg + CFG_OUT]
                mem64[state + kyogre.ST_EXPAND_OUT] = t0
            end
            r0 = PARSE_OK

        .pva_ret:
        end
        ret
    end

// ============================================================================
// CLI String & Descriptor Tables
// ============================================================================

str_v_build:    byte "build", 0
str_v_check:    byte "check", 0
str_v_advise:   byte "advise", 0
str_v_disasm1:  byte "disassemble", 0
str_v_disasm2:  byte "disasm", 0
str_v_expand:   byte "expand", 0
str_v_h:        byte "-h", 0
str_v_help:     byte "--help", 0

str_o_help:     byte "--help", 0
str_o_target:   byte "--target", 0
str_o_gpu:      byte "--gpu", 0
str_o_emit:     byte "--emit", 0
str_o_prune:    byte "--prune", 0
str_o_noprune:  byte "--no-prune", 0
str_o_std:      byte "--std", 0
str_o_include:  byte "--include", 0
str_o_define:   byte "--define", 0
str_o_output:   byte "--output", 0
str_o_defogger: byte "--defogger", 0
str_o_map:      byte "--map", 0
str_o_list:     byte "--list", 0
str_o_deps:     byte "--deps", 0
str_o_remap:    byte "--remap-path", 0
str_o_contracts: byte "--contracts", 0
str_o_nosimd:    byte "--no-simd", 0
str_o_explain:   byte "--explain", 0
str_o_intent:    byte "--intent", 0
str_o_lint:      byte "--lint", 0
str_o_fmt:       byte "--fmt", 0
str_o_fix:       byte "--fix", 0
str_o_unsafe:    byte "--unsafe", 0
str_o_diff:      byte "--diff", 0
str_o_all_files: byte "--all-files", 0
str_o_pin_safe:  byte "--pin-safe", 0
str_o_no_lint:   byte "--no-lint", 0
str_o_no_fmt:    byte "--no-fmt", 0
str_o_hide:      byte "--hide", 0
str_o_format:   byte "--format", 0
str_o_bits:     byte "--bits", 0
str_o_org:      byte "--org", 0

str_tgt_x86:        byte "x86", 0
str_tgt_aarch64:    byte "aarch64", 0
str_tgt_sysv_x64:   byte "sysv_x64", 0
str_tgt_win64_x64:  byte "win64_x64", 0
str_tgt_darwin_x64: byte "darwin_x64", 0
str_tgt_aapcs64:    byte "aapcs64", 0
str_tgt_win64_a64:  byte "win64_a64", 0
str_tgt_darwin_a64: byte "darwin_a64", 0

str_gpu_a7xx:   byte "adreno_a7xx", 0
str_gpu_rdna2:  byte "amd_rdna2", 0
str_gpu_rdna3:  byte "amd_rdna3", 0
str_gpu_spv:    byte "spirv10", 0
str_gpu_ir:     byte "shader_ir", 0
str_gpu_msl:    byte "apple_msl", 0

str_emit_bin:    byte "bin", 0
str_emit_obj:    byte "obj", 0
str_emit_gex:    byte "gex", 0
str_fmt_listing: byte "listing", 0
str_fmt_asm:     byte "asm", 0

msg_usage:
    byte "Kyogre Assembly Toolchain\n"
    byte "Usage:\n"
    byte "  kyogre build [options] <input.asm>\n"
    byte "  kyogre check [options] <input.asm>\n"
    byte "  kyogre advise [options] <input.asm>\n"
    byte "  kyogre disassemble|disasm [options] <input.bin>\n"
    byte "  kyogre expand [options] <input.asm>\n"
    byte "\nCommon options:\n"
    byte "  -h, --help                  Show this help and exit\n"
    byte "  -t, --target <TARGET>       x86|aarch64|sysv_x64|win64_x64|darwin_x64|aapcs64|win64_a64|darwin_a64\n"
    byte "\nAssembly options (build, check, advise, expand):\n"
    byte "  -G, --gpu <GPU>             adreno_a7xx|amd_rdna2|amd_rdna3|spirv10|shader_ir|apple_msl\n"
    byte "  -e, --emit <bin|obj>        Output format (default: bin)\n"
    byte "  -p, --prune                 Enable dead-code pruning\n"
    byte "  -P, --no-prune              Disable dead-code pruning (default)\n"
    byte "  -S, --std <DIR>             Override std library directory\n"
    byte "  -I, --include <DIR>         Add include search directory (repeatable)\n"
    byte "  -D, --define <NAME[=INT]>   Define preprocessor symbol (repeatable)\n"
    byte "\nBuild options:\n"
    byte "  -o, --output <FILE>         Output file (default: a.bin or a.o)\n"
    byte "  -g, --defogger <FILE>       Write defogger provenance sidecar\n"
    byte "  -m, --map <FILE>            Write symbol map ('-' for stdout)\n"
    byte "  -l, --list <FILE>           Write disassembly listing ('-' for stdout)\n"
    byte "  -d, --deps <FILE>           Write Makefile dependency file\n"
    byte "  -r, --remap-path <OLD=NEW>  Remap source path prefix (repeatable)\n"
    byte "\nCheck / Advise options:\n"
    byte "  -c, --contracts             Print full contract verification table\n"
    byte "  -x, --explain               Print detailed finding explanations\n"
    byte "  -i, --intent                Print intent analysis (advise only)\n"
    byte "      --lint                  Run style & hygiene linter\n"
    byte "      --fmt                   Check or apply canonical single-tab formatting\n"
    byte "      --pin-safe              Enforce pin-register safety (r15/x28)\n"
    byte "      --no-lint, --no-fmt     Disable linter or formatter checks\n"
    byte "      --fix                   Apply safe fixes / formatting in place (advise only)\n"
    byte "      --unsafe                Allow Tier-2 fixes with --fix (advise only)\n"
    byte "      --diff                  Preview fixes / formatting as unified diff (advise only)\n"
    byte "      --all-files             Also apply fixes/formatting to imported local files (advise only)\n"
    byte "  -H, --hide <RULE>           Hide advisory rule (repeatable)\n"
    byte "\nExpand options:\n"
    byte "  -o, --output <FILE>         Output file (default: stdout, '-' for stdout)\n"
    byte "  -r, --remap-path <OLD=NEW>  Remap source path prefix (repeatable)\n"
    byte "\nDisassemble options:\n"
    byte "  -o, --output <FILE>         Output file (default: stdout)\n"
    byte "  -f, --format <listing|asm>  Output format (default: listing)\n"
    byte "  -b, --bits <16|32|64>       x86 bitness (default: 64; x86 targets only)\n"
    byte "  -O, --org <ADDR>            Base origin address (default: 0)\n", 0

msg_missing_in: byte "error: missing input file\n", 0
msg_extra_pos:  byte "error: unexpected extra positional argument\n", 0
msg_bad_opt:    byte "error: invalid option or missing option argument\n", 0
msg_bad_target: byte "error: unknown target (expected x86, aarch64, sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, or darwin_a64)\n", 0
msg_bad_gpu:    byte "error: unknown GPU target (expected adreno_a7xx, amd_rdna2, amd_rdna3, spirv10, shader_ir, or apple_msl)\n", 0
msg_bad_emit:   byte "error: invalid emit format (expected 'bin', 'obj', or 'gex')\n", 0
msg_bad_format: byte "error: invalid disassemble format (expected 'listing' or 'asm')\n", 0
msg_bad_bits:   byte "error: invalid bits value (expected 16, 32, or 64)\n", 0
msg_bits_a64:   byte "error: --bits is only valid for x86 targets\n", 0

align 8
verb_tbl:
    qword str_v_build,   VERB_BUILD
    qword str_v_check,   VERB_CHECK
    qword str_v_advise,  VERB_ADVISE
    qword str_v_disasm1, VERB_DISASM
    qword str_v_disasm2, VERB_DISASM
    qword str_v_expand,  VERB_EXPAND
    qword str_v_h,       VERB_HELP
    qword str_v_help,    VERB_HELP
    qword 0, 0

target_tbl:
    qword str_tgt_x86,        kyogre.ARCH_X86,     kyogre.ABI_NONE,       0
    qword str_tgt_aarch64,    kyogre.ARCH_AARCH64, kyogre.ABI_NONE,       0
    qword str_tgt_sysv_x64,   kyogre.ARCH_X86,     kyogre.ABI_SYSV_X64,   str_tgt_sysv_x64
    qword str_tgt_win64_x64,  kyogre.ARCH_X86,     kyogre.ABI_WIN64_X64,  str_tgt_win64_x64
    qword str_tgt_darwin_x64, kyogre.ARCH_X86,     kyogre.ABI_DARWIN_X64, str_tgt_darwin_x64
    qword str_tgt_aapcs64,    kyogre.ARCH_AARCH64, kyogre.ABI_AAPCS64,    str_tgt_aapcs64
    qword str_tgt_win64_a64,  kyogre.ARCH_AARCH64, kyogre.ABI_WIN64_A64,  str_tgt_win64_a64
    qword str_tgt_darwin_a64, kyogre.ARCH_AARCH64, kyogre.ABI_DARWIN_A64, str_tgt_darwin_a64
    qword 0, 0, 0, 0

gpu_tbl:
    qword str_gpu_a7xx,  kyogre.GPU_ADRENO_A7XX
    qword str_gpu_rdna2, kyogre.GPU_AMD_RDNA2
    qword str_gpu_rdna3, kyogre.GPU_AMD_RDNA3
    qword str_gpu_spv,   kyogre.GPU_SPIRV10
    qword str_gpu_ir,    kyogre.GPU_SHADER_IR
    qword str_gpu_msl,   kyogre.GPU_APPLE_MSL
    qword 0, 0

// Option table: (opt_id, short_ch, long_ptr, flags, verbs_mask) - 40 bytes per entry
opt_tbl:
    qword OPT_HELP,      'h', str_o_help,      0,               VB_ALL
    qword OPT_TARGET,    't', str_o_target,    OF_VAL,          VB_ALL
    qword OPT_GPU,       'G', str_o_gpu,       OF_VAL,          VB_ASM
    qword OPT_EMIT,      'e', str_o_emit,      OF_VAL,          VB_ASM
    qword OPT_PRUNE,     'p', str_o_prune,     0,               VB_ASM
    qword OPT_NO_PRUNE,  'P', str_o_noprune,   0,               VB_ASM
    qword OPT_STD,       'S', str_o_std,       OF_VAL,          VB_ASM
    qword OPT_INCLUDE,   'I', str_o_include,   OF_VAL|OF_GLUED, VB_ASM
    qword OPT_DEFINE,    'D', str_o_define,    OF_VAL|OF_GLUED, VB_ASM
    qword OPT_OUTPUT,    'o', str_o_output,    OF_VAL,          VB_OUT
    qword OPT_DEFOGGER,  'g', str_o_defogger,  OF_VAL,          VERB_BUILD
    qword OPT_MAP,       'm', str_o_map,       OF_VAL,          VERB_BUILD
    qword OPT_LIST,      'l', str_o_list,      OF_VAL,          VERB_BUILD
    qword OPT_DEPS,      'd', str_o_deps,      OF_VAL,          VERB_BUILD
    qword OPT_REMAP,     'r', str_o_remap,     OF_VAL,          VB_REMAP
    qword OPT_CONTRACTS, 'c', str_o_contracts, 0,               VB_ADV
    qword OPT_NO_SIMD,   0,   str_o_nosimd,    0,               VB_ADV
    qword OPT_EXPLAIN,   'x', str_o_explain,   0,               VB_ADV
    qword OPT_INTENT,    'i', str_o_intent,    0,               VERB_ADVISE
    qword OPT_LINT,      0,   str_o_lint,      0,               VB_ADV
    qword OPT_FMT,       0,   str_o_fmt,       0,               VB_ADV
    qword OPT_PIN_SAFE,  0,   str_o_pin_safe,  0,               VB_ADV
    qword OPT_NO_LINT,   0,   str_o_no_lint,   0,               VB_ADV
    qword OPT_NO_FMT,    0,   str_o_no_fmt,    0,               VB_ADV
    qword OPT_FIX,       0,   str_o_fix,       0,               VERB_ADVISE
    qword OPT_UNSAFE,    0,   str_o_unsafe,    0,               VERB_ADVISE
    qword OPT_DIFF,      0,   str_o_diff,      0,               VERB_ADVISE
    qword OPT_ALL_FILES, 0,   str_o_all_files, 0,               VERB_ADVISE
    qword OPT_HIDE,      'H', str_o_hide,      OF_VAL,          VB_ADV
    qword OPT_FORMAT,    'f', str_o_format,    OF_VAL,          VERB_DISASM
    qword OPT_BITS,      'b', str_o_bits,      OF_VAL,          VERB_DISASM
    qword OPT_ORG,       'O', str_o_org,       OF_VAL,          VERB_DISASM
    qword 0, 0, 0, 0, 0

align 4
