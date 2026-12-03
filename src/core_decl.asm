// Kyogre Assembler Core — Conditionals, Structs, Enums, Asserts, Regions & Includes

// ============================================================================
// Parameter Records (>6-arg routines)
// ============================================================================

// add_const_int(args: AddConstIntArgs*)
ACIA_MOD         = 0
ACIA_SCOPE       = 8
ACIA_NAME        = 16
ACIA_LO          = 24
ACIA_HI          = 32
ACIA_FILE        = 40
ACIA_LINE        = 48
ACIA_SIZE        = 56

// parse_struct_decl / parse_enum_decl(args: DeclBlockArgs*)
DBA_MOD          = 0
DBA_SCOPE        = 8
DBA_BITS         = 16
DBA_TOKS         = 24
DBA_NTOKS        = 32
DBA_POS_PTR      = 40
DBA_FILE         = 48
DBA_KW_LINE      = 56
DBA_SIZE         = 64

// record_assert(args: RecordAssertArgs*)
RAA_MOD          = 0
RAA_SCOPE        = 8
RAA_LHS          = 16
RAA_OP           = 24
RAA_RHS          = 32
RAA_LINE         = 40
RAA_FILE         = 48
RAA_NO_DOLLAR    = 56
RAA_SIZE         = 64

// bind_region_params(args: BindRegionParamsArgs*) -> ok(1/0)
BRPA_TOKS        = 0
BRPA_NTOKS       = 8
BRPA_POS_PTR     = 16
BRPA_FILE        = 24
BRPA_RID         = 32
BRPA_MOD         = 40
BRPA_SCOPE       = 48
BRPA_SIZE        = 56

// ============================================================================
// Contracts (20 self-contained routines; full 27/27 proven in test_wp9_contracts.sh)
// ============================================================================

contract add_inc_dir
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract find_cli_define
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract make_tag_variant_path
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract make_gpu_abi_combo_path
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end

contract build_variant_cands
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract match_ns_prefix
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

contract is_cmp_op
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract eval_cmp_i128
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract is_end_closed_opener
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract lookup_prim_type
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract find_region
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 96
    stack_net 0
end

contract record_assert
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

if_arch aarch64
    contract probe_dir_variants
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract resolve_inc_path
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end

    contract eval_arch_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract eval_abi_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract eval_gpu_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract bind_region_params
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract parse_region_params
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract find_or_create_region
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
        stack_max 160
        stack_net 0
    end

    contract add_const_int
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract emit_region_into_current
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract eval_const_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract parse_enum_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract validate_asserts
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract parse_reserve_type
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract parse_region_attrs
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract parse_struct_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
elseif_arch x86
    contract probe_dir_variants
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract resolve_inc_path
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end

    contract eval_arch_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract eval_abi_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract eval_gpu_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract bind_region_params
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract parse_region_params
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract find_or_create_region
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
        stack_max 160
        stack_net 0
    end

    contract add_const_int
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract emit_region_into_current
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract eval_const_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract parse_enum_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract validate_asserts
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract parse_reserve_type
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract parse_region_attrs
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract parse_struct_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
end

contract add_cli_define
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

align 4
// ---- Phase 1 & 2 Helpers (-I, -D, conditionals, struct, enum, assert) ----

// add_inc_dir(arg0=dir_cstr)
add_inc_dir:
    do portable
        let a0 @ abi.arg0
        let r0 @ abi.ret0
        let arr @ abi.t0
        let cnt @ abi.t1
        let dir @ abi.s0

        frame save abi.lr, abi.s0, align 16
            dir = a0
            arr = mem64[state + kyogre.ST_INC_DIRS]
            if arr == 0 then
                a0 = 64 * 8
                invoke sys.alloc
                arr = r0
                mem64[state + kyogre.ST_INC_DIRS] = arr
            end
            cnt = mem64[state + kyogre.ST_INC_LEN]
            if cnt <s 64 then
                mem64[arr + cnt * 8] = dir
                cnt += 1
                mem64[state + kyogre.ST_INC_LEN] = cnt
            end
        end
        ret
    end

align 4
// add_cli_define(arg0=spec "NAME" or "NAME=VAL") -> ret0=1/0
add_cli_define:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let t0 @ abi.t0
        let t1 @ abi.t1
        let cur @ abi.arg2
        let chr @ abi.arg3
        let spec @ abi.s0
        let eq_p @ abi.s1
        let name @ abi.s2
        let val_lo @ abi.s3
        let val_hi @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nlen: u64, defs: u64, dlen: u64, idx: u64, ent: u64), align 16
            spec = a0
            eq_p = 0
            cur = spec
        .acd_find_eq:
            chr:32 = mem8[cur]
            if chr:32 == 0 then
                goto .acd_eq_done
            end
            if chr:32 == '=' then
                eq_p = cur
                goto .acd_eq_done
            end
            cur += 1
            goto .acd_find_eq
        .acd_eq_done:
            if eq_p == 0 then
                name = spec
                val_lo = 1
                val_hi = 0
            else
                t0 = eq_p
                t0 -= spec
                if t0 == 0 then
                    goto .acd_fail
                end
                mem64[stack + frame.nlen] = t0
                a0 = t0
                a0 += 1
                invoke sys.alloc
                name = r0
                cur = name
                t1 = spec
                t0 = mem64[stack + frame.nlen]
                while t0 ~= 0 do
                    chr:32 = mem8[t1]
                    mem8[cur] = chr:32
                    t1 += 1
                    cur += 1
                    t0 -= 1
                end
                chr:32 = 0
                mem8[cur] = chr:32
                a0 = eq_p
                a0 += 1
                invoke sys.parse_i64
                if r1 == 0 then
                    goto .acd_fail
                end
                val_lo = r0
                val_hi = val_lo
                val_hi >>>= 63
            end

            a0 = name
            invoke sys.is_valid_ident
            if r0 == 0 then
                goto .acd_fail
            end
            a0 = name
            invoke core.is_reserved
            if r0 ~= 0 then
                goto .acd_fail
            end

            t0 = mem64[state + kyogre.ST_CLI_DEFS]
            if t0 == 0 then
                a0 = 128 * 24
                invoke sys.alloc
                t0 = r0
                mem64[state + kyogre.ST_CLI_DEFS] = t0
            end
            mem64[stack + frame.defs] = t0
            t1 = mem64[state + kyogre.ST_CLI_DEF_LEN]
            mem64[stack + frame.dlen] = t1
            t0 = 0
            mem64[stack + frame.idx] = t0

        .acd_upd_lp:
            t0 = mem64[stack + frame.idx]
            t1 = mem64[stack + frame.dlen]
            if t0 >=s t1 then
                goto .acd_append
            end
            cur = 24
            t0 *= cur
            t1 = mem64[stack + frame.defs]
            t0 += t1
            mem64[stack + frame.ent] = t0
            a0 = mem64[t0]
            a1 = name
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.ent]
                mem64[t0 + 8] = val_lo
                mem64[t0 + 16] = val_hi
                r0 = 1
                goto .acd_ret
            end
            t0 = mem64[stack + frame.idx]
            t0 += 1
            mem64[stack + frame.idx] = t0
            goto .acd_upd_lp

        .acd_append:
            t1 = mem64[stack + frame.dlen]
            if t1 >=s 128 then
                goto .acd_fail
            end
            cur = 24
            t0 = t1
            t0 *= cur
            chr = mem64[stack + frame.defs]
            t0 += chr
            mem64[t0] = name
            mem64[t0 + 8] = val_lo
            mem64[t0 + 16] = val_hi
            t1 += 1
            mem64[state + kyogre.ST_CLI_DEF_LEN] = t1
            r0 = 1
            goto .acd_ret

        .acd_fail:
            r0 = 0
        .acd_ret:
        end
        ret
    end

align 4
// find_cli_define(arg0=name) -> (ret0=lo, arg1=hi, arg2=found(1/0))
find_cli_define:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let out_hi @ abi.arg1
        let out_ok @ abi.arg2
        let t0 @ abi.t0
        let t1 @ abi.t1
        let name @ abi.s0
        let defs @ abi.s1
        let dlen @ abi.s2
        let idx @ abi.s3
        let ent @ abi.s4
        assert_distinct r0, out_hi
        assert_distinct r0, out_ok
        assert_distinct out_hi, out_ok

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            name = a0
            defs = mem64[state + kyogre.ST_CLI_DEFS]
            dlen = mem64[state + kyogre.ST_CLI_DEF_LEN]
            idx = 0
            while idx <s dlen do
                t0 = 24
                ent = idx
                ent *= t0
                ent += defs
                a0 = mem64[ent]
                a1 = name
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = mem64[ent + 8]
                    out_hi = mem64[ent + 16]
                    out_ok = 1
                    goto .fcd_ret
                end
                idx += 1
            end
            r0 = 0
            out_hi = 0
            out_ok = 0
        .fcd_ret:
        end
        ret
    end

align 4
// make_tag_variant_path(arg0=path, arg1=tag4_cstr("_abi"|"_gpu"), arg2=val_cstr) -> ret0=variant_path or 0
make_tag_variant_path:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let path @ abi.s0
        let val_s @ abi.s1
        let base_p @ abi.s2
        let end_p @ abi.s3
        let split_p @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tag4: u64, val_len: u64), align 16
            path = a0
            mem64[stack + frame.tag4] = a1
            val_s = a2
            if val_s == 0 then
                goto .mav_none
            end

            // Find basename start (base_p) and end (end_p)
            base_p = path
            end_p = path
        .mav_sl:
            t0:32 = mem8[end_p]
            if t0:32 == 0 then
                goto .mav_sl_done
            end
            if t0:32 == '/' then
                base_p = end_p
                base_p += 1
            end
            end_p += 1
            goto .mav_sl
        .mav_sl_done:
            // Reject if basename already contains "_abi" or "_gpu"
            split_p = base_p
        .mav_chk:
            t0 = split_p
            t0 += 4
            if t0 >u end_p then
                goto .mav_chk_ok
            end
            t1:32 = mem8[split_p + 0]
            if t1:32 == '_' then
                t1:32 = mem8[split_p + 1]
                t1:32 |= 32
                if t1:32 == 'a' then
                    t1:32 = mem8[split_p + 2]
                    t1:32 |= 32
                    if t1:32 == 'b' then
                        t1:32 = mem8[split_p + 3]
                        t1:32 |= 32
                        if t1:32 == 'i' then
                            goto .mav_none
                        end
                    end
                else
                    if t1:32 == 'g' then
                        t1:32 = mem8[split_p + 2]
                        t1:32 |= 32
                        if t1:32 == 'p' then
                            t1:32 = mem8[split_p + 3]
                            t1:32 |= 32
                            if t1:32 == 'u' then
                                goto .mav_none
                            end
                        end
                    end
                end
            end
            split_p += 1
            goto .mav_chk
        .mav_chk_ok:
            // Find last '.' in basename (strictly after basename start) -> split_p
            split_p = end_p
            t0 = base_p
            while t0 <s end_p do
                t1:32 = mem8[t0]
                if t1:32 == '.' then
                    if t0 ~= base_p then
                        split_p = t0
                    end
                end
                t0 += 1
            end

            a0 = val_s
            invoke sys.strlen
            t0 = r0
            mem64[stack + frame.val_len] = t0
            a0 = end_p
            a0 -= path
            a0 += t0
            a0 += 5
            invoke sys.alloc
            // r0 = dst; save in base_p (no longer needed)
            base_p = r0

            // Copy [path .. split_p)
            a2 = split_p
            a2 -= path
            a3 = 0
            while a3 <s a2 do
                t0:32 = mem8[path + a3]
                mem8[base_p + a3] = t0:32
                a3 += 1
            end
            a5 = base_p
            a5 += a2                    // out cursor

            // Copy 4-byte tag
            a4 = mem64[stack + frame.tag4]
            t0:32 = mem8[a4 + 0]
            mem8[a5] = t0:32
            a5 += 1
            t0:32 = mem8[a4 + 1]
            mem8[a5] = t0:32
            a5 += 1
            t0:32 = mem8[a4 + 2]
            mem8[a5] = t0:32
            a5 += 1
            t0:32 = mem8[a4 + 3]
            mem8[a5] = t0:32
            a5 += 1

            // Copy val_s
            a4 = mem64[stack + frame.val_len]
            a3 = 0
            while a3 <s a4 do
                t0:32 = mem8[val_s + a3]
                mem8[a5] = t0:32
                a5 += 1
                a3 += 1
            end

            // Copy [split_p .. end_p)
            a3 = split_p
            while a3 <s end_p do
                t0:32 = mem8[a3]
                mem8[a5] = t0:32
                a3 += 1
                a5 += 1
            end
            t0:32 = 0
            mem8[a5] = t0:32
            r0 = base_p
            goto .mav_ret
        .mav_none:
            r0 = 0
        .mav_ret:
        end
        ret
    end
s_tag_abi: byte "_abi", 0
s_tag_gpu: byte "_gpu", 0

align 4
// make_gpu_abi_combo_path(arg0=rel, arg1=gpu_name, arg2=abi_name) -> ret0=combo_path or 0
make_gpu_abi_combo_path:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let r0 @ abi.ret0
        let cur @ abi.t0
        let chr @ abi.t1
        let src @ abi.arg3
        let rel @ abi.s0
        let gpu_s @ abi.s1
        let abi_s @ abi.s2
        let buf @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            rel = a0
            gpu_s = a1
            abi_s = a2
            if gpu_s == 0 then
                r0 = 0
                goto .mgc_ret
            end
            if abi_s == 0 then
                r0 = 0
                goto .mgc_ret
            end
            a0 = gpu_s
            invoke sys.strlen
            buf = r0
            a0 = abi_s
            invoke sys.strlen
            a0 := r0
            a0 += buf
            a0 += 6
            invoke sys.alloc
            buf = r0                    // "<gpu>_abi<abi>"
            cur = buf
            src = gpu_s
        .mgc_c1:
            chr:32 = mem8[src]
            if chr:32 == 0 then
                goto .mgc_c1_d
            end
            mem8[cur] = chr:32
            src += 1
            cur += 1
            goto .mgc_c1
        .mgc_c1_d:
            addr.near @src, s_tag_abi
        .mgc_c2:
            chr:32 = mem8[src]
            if chr:32 == 0 then
                goto .mgc_c2_d
            end
            mem8[cur] = chr:32
            src += 1
            cur += 1
            goto .mgc_c2
        .mgc_c2_d:
            src = abi_s
        .mgc_c3:
            chr:32 = mem8[src]
            if chr:32 == 0 then
                goto .mgc_c3_d
            end
            mem8[cur] = chr:32
            src += 1
            cur += 1
            goto .mgc_c3
        .mgc_c3_d:
            chr:32 = 0
            mem8[cur] = chr:32

            a0 = rel
            addr.near @a1, s_tag_gpu
            a2 = buf
            invoke make_tag_variant_path
        .mgc_ret:
        end
        ret
    end

align 4
// probe_dir_variants(arg0=dir_or_0, arg1=cands_ptr(4x ptr)) -> (ret0=found_path or 0, ret1=is_variant(0/1))
probe_dir_variants:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let dir @ abi.s0
        let cands @ abi.s1
        let idx @ abi.s2
        let cand @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            dir = a0
            cands = a1
            idx = 0
            while idx <s 4 do
                a1 = mem64[cands + idx * 8]
                if a1 ~= 0 then
                    if dir ~= 0 then
                        a0 = dir
                        invoke sys.path_join
                        cand = r0
                    else
                        cand = a1
                    end
                    a0 = cand
                    invoke sys.read_file
                    if r0 ~= 0 then
                        r0 = cand
                        if idx <s 3 then
                            r1 = 1
                        else
                            r1 = 0
                        end
                        goto .pdv_ret
                    end
                end
                idx += 1
            end
            r0 = 0
            r1 = 0
        .pdv_ret:
        end
        ret
    end

align 4
// build_variant_cands(arg0=rel, arg1=cands_ptr(4x u64))
build_variant_cands:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let rel @ abi.s0
        let cands @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            rel = a0
            cands = a1
            t0 = 0
            mem64[cands + 0] = t0
            mem64[cands + 8] = t0
            mem64[cands + 16] = t0
            mem64[cands + 24] = rel

            a1 = mem64[state + kyogre.ST_GPU_NAME]
            a2 = mem64[state + kyogre.ST_ABI_NAME]
            if a1 ~= 0 then
                if a2 ~= 0 then
                    a0 = rel
                    invoke make_gpu_abi_combo_path
                    mem64[cands + 0] = r0
                end
                a0 = rel
                addr.near @a1, s_tag_gpu
                a2 = mem64[state + kyogre.ST_GPU_NAME]
                invoke make_tag_variant_path
                mem64[cands + 8] = r0
            end
            a2 = mem64[state + kyogre.ST_ABI_NAME]
            if a2 ~= 0 then
                a0 = rel
                addr.near @a1, s_tag_abi
                invoke make_tag_variant_path
                mem64[cands + 16] = r0
            end
        end
        ret
    end

align 4
// match_ns_prefix(arg0=rel) -> (ret0=base_dir_or_0, ret1=sub_rel_or_flag)
// Returns (base_dir, sub_rel) on std/ or <pkg>/ match, (0, -1) on dotdot escape, (0, 0) otherwise.
match_ns_prefix:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let t0 @ abi.t0
        let rel @ abi.s0
        let cur @ abi.s1
        let sub @ abi.s2
        let pkg_dir @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            rel = a0
            t0:32 = mem8[rel]
            if t0:32 == 's' then
                t0:32 = mem8[rel + 1]
                if t0:32 == 't' then
                    t0:32 = mem8[rel + 2]
                    if t0:32 == 'd' then
                        t0:32 = mem8[rel + 3]
                        if t0:32 == '/' then
                            sub = rel
                            sub += 4
                            a0 = sub
                            invoke toml.has_dotdot
                            if r0 ~= 0 then
                                r0 = 0
                                r1 = -1
                                goto .mnp_ret
                            end
                            r0 = mem64[state + kyogre.ST_STD_DIR]
                            if r0 ~= 0 then
                                r1 = sub
                                goto .mnp_ret
                            end
                            r0 = 0
                            r1 = 0
                            goto .mnp_ret
                        end
                    end
                end
            end

            t0:32 = mem8[rel]
            if t0:32 == 0 then
                goto .mnp_none
            end
            if t0:32 == '.' then
                goto .mnp_none
            end
            if t0:32 == '/' then
                goto .mnp_none
            end

            cur = rel
            cur += 1
        .mnp_scan:
            t0:32 = mem8[cur]
            if t0:32 == 0 then
                goto .mnp_none
            end
            if t0:32 == '/' then
                goto .mnp_slash
            end
            cur += 1
            goto .mnp_scan

        .mnp_slash:
            a0 = rel
            a1 = cur
            a1 -= rel
            invoke toml.find_pkg
            if r0 ~= 0 then
                pkg_dir = r0
                sub = cur
                sub += 1
                a0 = sub
                invoke toml.has_dotdot
                if r0 ~= 0 then
                    r0 = 0
                    r1 = -1
                    goto .mnp_ret
                end
                r0 = pkg_dir
                r1 = sub
                goto .mnp_ret
            end

        .mnp_none:
            r0 = 0
            r1 = 0
        .mnp_ret:
        end
        ret
    end

align 4
// resolve_inc_path(arg0=cur_file, arg1=rel) -> (ret0=resolved_path, ret1=logical_path_or_0)
resolve_inc_path:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let t0 @ abi.t0
        let cur_file @ abi.s0
        let rel @ abi.s1
        let cur_dir @ abi.s2
        let inc_len @ abi.s3
        let idx @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cands: u64[4]), align 16
            cur_file = a0
            rel = a1

            // 1. Absolute path
            t0:32 = mem8[rel]
            if t0:32 == '/' then
                a0 = rel
                addr_stack @a1, frame.cands
                invoke build_variant_cands
                a0 = 0
                addr_stack @a1, frame.cands
                invoke probe_dir_variants
                if r0 == 0 then
                    r0 = rel
                    r1 = 0
                    goto .rip_ret
                end
                goto .rip_found
            end

            // 2. Namespaced path: std/... or <pkg>/...
            a0 = rel
            invoke match_ns_prefix
            t0 = -1
            if r1 == t0 then
                r0 = rel
                r1 = 0
                goto .rip_ret
            end
            if r0 ~= 0 then
                cur_dir = r0
                inc_len = r1
                a0 = inc_len
                addr_stack @a1, frame.cands
                invoke build_variant_cands
                a0 = cur_dir
                addr_stack @a1, frame.cands
                invoke probe_dir_variants
                if r0 ~= 0 then
                    goto .rip_found
                end
                a0 = cur_dir
                a1 = inc_len
                invoke sys.path_join
                r1 = 0
                goto .rip_ret
            end

            // 3. Ordinary relative path: cur_dir -> -I dirs -> proj_root
            a0 = rel
            addr_stack @a1, frame.cands
            invoke build_variant_cands

            a0 = cur_file
            invoke sys.path_dirname
            cur_dir = r0
            a0 = cur_dir
            addr_stack @a1, frame.cands
            invoke probe_dir_variants
            if r0 ~= 0 then
                goto .rip_found
            end

            // Search -I dirs
            inc_len = mem64[state + kyogre.ST_INC_LEN]
            idx = 0
            while idx <s inc_len do
                t0 = mem64[state + kyogre.ST_INC_DIRS]
                a0 = mem64[t0 + idx * 8]
                addr_stack @a1, frame.cands
                invoke probe_dir_variants
                if r0 ~= 0 then
                    goto .rip_found
                end
                idx += 1
            end

            // Fallback: project root (if discovered)
            a0 = mem64[state + kyogre.ST_PROJ_ROOT]
            if a0 ~= 0 then
                addr_stack @a1, frame.cands
                invoke probe_dir_variants
                if r0 ~= 0 then
                    goto .rip_found
                end
            end

            a0 = cur_dir
            a1 = rel
            invoke sys.path_join
            r1 = 0
            goto .rip_ret

        .rip_found:
            if r1 ~= 0 then
                r1 = rel
            else
                r1 = 0
            end
        .rip_ret:
        end
        ret
    end

align 4
// is_cmp_op(arg0=tok_kind) -> ret0=1/0
is_cmp_op:
    do portable
        let kind @ abi.arg0
        let res @ abi.ret0
        if kind == kyogre.TOK_EQEQ then
            res = 1
            ret
        end
        if kind == kyogre.TOK_NEQ then
            res = 1
            ret
        end
        if kind == kyogre.TOK_LT then
            res = 1
            ret
        end
        if kind == kyogre.TOK_LE then
            res = 1
            ret
        end
        if kind == kyogre.TOK_GT then
            res = 1
            ret
        end
        if kind == kyogre.TOK_GE then
            res = 1
            ret
        end
        res = 0
        ret
    end

align 4
// eval_cmp_i128(arg0=a.lo, arg1=a.hi, arg2=op, arg3=b.lo, arg4=b.hi) -> ret0=1/0
eval_cmp_i128:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let r0 @ abi.ret0
        let op @ abi.s0

        frame save abi.lr, abi.s0, align 16
            op = a2
            a2 = a3
            a3 = a4
            invoke sys.i128_cmp
            if op == kyogre.TOK_EQEQ then
                if r0 == 0 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .eci_ret
            end
            if op == kyogre.TOK_NEQ then
                if r0 ~= 0 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .eci_ret
            end
            if op == kyogre.TOK_LT then
                if r0 <s 0 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .eci_ret
            end
            if op == kyogre.TOK_LE then
                if r0 <=s 0 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .eci_ret
            end
            if op == kyogre.TOK_GT then
                if r0 >s 0 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .eci_ret
            end
            if r0 >=s 0 then
                r0 = 1
            else
                r0 = 0
            end
        .eci_ret:
        end
        ret
    end

align 4
// eval_arch_cond(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=cur_bits, arg5=line) -> ret0=1/0
eval_arch_cond:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let txt @ abi.s0
        let arch @ abi.s1
        let file @ abi.s2
        let cur_bits @ abi.s3
        let line @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos_p: u64), align 16
            file = a3
            cur_bits = a4
            line = a5
            mem64[stack + frame.pos_p] = a2
            t0 = mem64[a2]
            if t0 >=s a1 then
                goto .eac_arch_bad
            end
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .eac_arch_bad
            end
            txt = mem64[r0 + kyogre.TK_TEXT]
            t1 = mem64[stack + frame.pos_p]
            t0 = mem64[t1]
            t0 += 1
            mem64[t1] = t0

            arch = mem64[state + kyogre.ST_ARCH]
            a0 = txt
            addr.near @a1, .ar_x86
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if arch == kyogre.ARCH_X86 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .eac_arch_ret
            end
            a0 = txt
            addr.near @a1, .ar_x86_16
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if arch == kyogre.ARCH_X86 then
                    if cur_bits == 16 then
                        r0 = 1
                        goto .eac_arch_ret
                    end
                end
                r0 = 0
                goto .eac_arch_ret
            end
            a0 = txt
            addr.near @a1, .ar_x86_32
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if arch == kyogre.ARCH_X86 then
                    if cur_bits == 32 then
                        r0 = 1
                        goto .eac_arch_ret
                    end
                end
                r0 = 0
                goto .eac_arch_ret
            end
            a0 = txt
            addr.near @a1, .ar_x86_64
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .eac_m_x64
            end
            a0 = txt
            addr.near @a1, .ar_amd64
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .eac_m_x64
            end
            a0 = txt
            addr.near @a1, .ar_a64
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .eac_m_a64
            end
            a0 = txt
            addr.near @a1, .ar_arm64
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .eac_m_a64
            end
        .eac_arch_bad:
            a0 = file
            a1 = line
            addr.near @a2, .m_bad_arch_c
            invoke sys.diag_err
            r0 = 0
            goto .eac_arch_ret
        .eac_m_x64:
            if arch == kyogre.ARCH_X86 then
                if cur_bits == 64 then
                    r0 = 1
                    goto .eac_arch_ret
                end
            end
            r0 = 0
            goto .eac_arch_ret
        .eac_m_a64:
            if arch == kyogre.ARCH_AARCH64 then
                r0 = 1
            else
                r0 = 0
            end
        .eac_arch_ret:
        end
        ret
    end
.ar_x86:      byte "x86", 0
.ar_x86_16:   byte "x86_16", 0
.ar_x86_32:   byte "x86_32", 0
.ar_x86_64:   byte "x86_64", 0
.ar_amd64:    byte "amd64", 0
.ar_a64:      byte "aarch64", 0
.ar_arm64:    byte "arm64", 0
.m_bad_arch_c: byte "unknown target in if_arch/elseif_arch", 0

align 4
// eval_abi_cond(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=line) -> ret0=1/0
eval_abi_cond:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let file @ abi.s0
        let line @ abi.s1
        let pos_p @ abi.s2
        let cur_abi @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            file = a3
            line = a4
            pos_p = a2
            t0 = mem64[pos_p]
            if t0 >=s a1 then
                goto .eac_bad
            end
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .eac_bad
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            invoke kyogre.lookup_abi_tag
            if r0 <s 0 then
                goto .eac_bad
            end
            cur_abi = mem64[state + kyogre.ST_ABI]
            if r0 <=s 6 then
                if cur_abi == r0 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .eac_ret
            end
            // Family bitmasks indexed by (tag - 10)
            t0 = r0
            t0 -= 10
            addr.near @a1, .eac_fam_masks
            t1:32 = mem8[a1 + t0]
            a3 = cur_abi
            if_arch aarch64
                mov @t0:32, 1
                lsl @t0:32, @t0:32, @a3:32
            elseif_arch x86
                mov @t0:32, 1
                shl @t0:32, cl
            end
            t1:32 &= t0:32
            if t1:32 ~= 0 then
                r0 = 1
            else
                r0 = 0
            end
            goto .eac_ret
        .eac_bad:
            a0 = file
            a1 = line
            addr.near @a2, .m_bad_abi_c
            invoke sys.diag_err
            r0 = 0
        .eac_ret:
        end
        ret
    end
.eac_fam_masks:
    byte (1<<1)|(1<<3), (1<<2)|(1<<4), (1<<5)|(1<<6), (1<<1)|(1<<3)|(1<<5)|(1<<6), (1<<2)|(1<<4)
.m_bad_abi_c:    byte "unknown ABI target in if_abi/elseif_abi", 0

align 4
// eval_gpu_cond(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=line) -> ret0=1/0
eval_gpu_cond:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let file @ abi.s0
        let line @ abi.s1
        let pos_p @ abi.s2
        let cur_gpu @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            file = a3
            line = a4
            pos_p = a2
            t0 = mem64[pos_p]
            if t0 >=s a1 then
                goto .egc_bad
            end
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .egc_bad
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            invoke kyogre.lookup_gpu_tag
            if r0 <s 0 then
                goto .egc_bad
            end
            cur_gpu = mem64[state + kyogre.ST_GPU]
            if r0 <=s 5 then
                if cur_gpu == r0 then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .egc_ret
            end
            // 10 = amd/rdna (GPU_AMD_RDNA2 | GPU_AMD_RDNA3)
            if cur_gpu == kyogre.GPU_AMD_RDNA2 then
                r0 = 1
                goto .egc_ret
            end
            if cur_gpu == kyogre.GPU_AMD_RDNA3 then
                r0 = 1
            else
                r0 = 0
            end
            goto .egc_ret
        .egc_bad:
            a0 = file
            a1 = line
            addr.near @a2, .m_bad_gpu_c
            invoke sys.diag_err
            r0 = 0
        .egc_ret:
        end
        ret
    end
.m_bad_gpu_c:    byte "unknown GPU target in if_gpu/elseif_gpu", 0

align 4
// eval_const_cond(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=mod_idx, arg5=cur_scope) -> ret0=1/0
eval_const_cond:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let toks @ abi.s0
        let ntoks @ abi.s1
        let pos_p @ abi.s2
        let lhs_lo @ abi.s3
        let lhs_hi @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, mod_idx: u64, scope: u64, cmp_op: u64), align 16
            toks = a0
            ntoks = a1
            pos_p = a2
            mem64[stack + frame.file] = a3
            mem64[stack + frame.mod_idx] = a4
            mem64[stack + frame.scope] = a5

            invoke expr.parse
            if r0 == 0 then
                goto .ecc_fail
            end
            a0 := r0
            a1 = mem64[stack + frame.mod_idx]
            a2 = mem64[stack + frame.scope]
            invoke core.eval_layout_int
            if a2 == 0 then
                goto .ecc_fail
            end
            lhs_lo = r0
            lhs_hi = a1

            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .ecc_truthy
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            mem64[stack + frame.cmp_op] = t0
            a0 = t0
            invoke is_cmp_op
            if r0 == 0 then
                goto .ecc_truthy
            end

            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = toks
            a1 = ntoks
            a2 = pos_p
            a3 = mem64[stack + frame.file]
            invoke expr.parse
            if r0 == 0 then
                goto .ecc_fail
            end
            a0 := r0
            a1 = mem64[stack + frame.mod_idx]
            a2 = mem64[stack + frame.scope]
            invoke core.eval_layout_int
            if a2 == 0 then
                goto .ecc_fail
            end
            a3 = r0                     // rhs.lo
            a4 = a1                     // rhs.hi
            a2 = mem64[stack + frame.cmp_op]
            a0 = lhs_lo
            a1 = lhs_hi
            invoke eval_cmp_i128
            goto .ecc_ret

        .ecc_truthy:
            t0 = lhs_lo
            t0 |= lhs_hi
            if t0 ~= 0 then
                r0 = 1
            else
                r0 = 0
            end
            goto .ecc_ret
        .ecc_fail:
            r0 = 0
        .ecc_ret:
        end
        ret
    end

align 4
// is_end_closed_opener(arg0=word, arg1=next_is_eol) -> ret0=1/0
is_end_closed_opener:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let wstr @ abi.s0
        let next_eol @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            wstr = a0
            next_eol = a1
            if next_eol ~= 0 then
                addr.near @a1, .op_do
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = 1
                    goto .ieco_ret
                end
            end
            a0 = wstr
            addr.near @a1, .op_struct
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_enum
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_region
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_contract
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_frame
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_shader
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_dll_imp
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_if
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_while
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            a0 = wstr
            addr.near @a1, .op_match
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 1
                goto .ieco_ret
            end
            r0 = 0
        .ieco_ret:
        end
        ret
    end
.op_do:     byte "do", 0
.op_struct: byte "struct", 0
.op_enum:   byte "enum", 0
.op_region:   byte "region", 0
.op_contract: byte "contract", 0
.op_frame:    byte "frame", 0
.op_shader:   byte "shader", 0
.op_dll_imp:  byte "dll_import", 0
.op_if:       byte "if", 0
.op_while:  byte "while", 0
.op_match:  byte "match", 0

align 4
// add_const_int(arg0=AddConstIntArgs*)
add_const_int:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let args @ abi.s0
        let ex @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            args = a0
            a0 = mem64[args + ACIA_MOD]
            a1 = mem64[args + ACIA_NAME]
            invoke core.find_ordinary_sym
            if r0 >=s 0 then
                a0 = mem64[args + ACIA_FILE]
                a1 = mem64[args + ACIA_LINE]
                addr.near @a2, .m_dup_ci
                invoke sys.diag_err
                goto .aci_ret
            end
            a0 = mem64[args + ACIA_LO]
            a1 = mem64[args + ACIA_HI]
            a2 = mem64[args + ACIA_LINE]
            a3 = mem64[args + ACIA_FILE]
            invoke expr.make_int
            ex = r0

            a0 = kyogre.SYM_CONST
            a1 = mem64[args + ACIA_NAME]
            a2 = mem64[args + ACIA_MOD]
            a3 = mem64[args + ACIA_SCOPE]
            a4 = mem64[args + ACIA_FILE]
            a5 = mem64[args + ACIA_LINE]
            invoke core.add_sym
            a0 := r0
            invoke core.sym_ptr
            mem64[r0 + kyogre.SM_ADDR] = ex
            t0 = -1
            mem64[r0 + kyogre.SM_ADDR_DEF] = t0
        .aci_ret:
        end
        ret
    end
.m_dup_ci: byte "duplicate struct/enum constant name in module", 0

align 4
// lookup_prim_type(arg0=type_name, arg1=cur_bits) -> ret0=size (1/2/4/8, or 0 if not primitive)
lookup_prim_type:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let name @ abi.s0
        let cur_bits @ abi.s1
        let tbl @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            name = a0
            cur_bits = a1
            addr.near @tbl, .lpt_tbl
        .lpt_lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                r0 = 0
                goto .lpt_ret
            end
            a0 = name
            invoke sys.streq
            if r0 ~= 0 then
                r0 = mem64[tbl + 8]
                if r0 <s 16 then
                    goto .lpt_ret
                end
                if r0 ~= 16 then
                    // 17: c_long / c_ulong -> 4 on LLP64
                    t0 = mem64[state + kyogre.ST_ABI]
                    if t0 == kyogre.ABI_WIN64_X64 then
                        r0 = 4
                        goto .lpt_ret
                    end
                    if t0 == kyogre.ABI_WIN64_A64 then
                        r0 = 4
                        goto .lpt_ret
                    end
                end
                r0 = cur_bits
                r0 >>= 3
                if r0 == 0 then
                    r0 = 8
                end
                goto .lpt_ret
            end
            tbl += 16
            goto .lpt_lp
        .lpt_ret:
        end
        ret
    end
.pt_u8:     byte "u8", 0
.pt_i8:     byte "i8", 0
.pt_u16:    byte "u16", 0
.pt_i16:    byte "i16", 0
.pt_u32:    byte "u32", 0
.pt_i32:    byte "i32", 0
.pt_f32:    byte "f32", 0
.pt_u64:    byte "u64", 0
.pt_i64:    byte "i64", 0
.pt_f64:    byte "f64", 0
.pt_ptr:    byte "ptr", 0
.pt_usize:  byte "usize", 0
.pt_isize:  byte "isize", 0
.pt_clong:  byte "c_long", 0
.pt_culong: byte "c_ulong", 0
align 8
.lpt_tbl:
    qword .pt_u8, 1, .pt_i8, 1, .pt_u16, 2, .pt_i16, 2
    qword .pt_u32, 4, .pt_i32, 4, .pt_f32, 4
    qword .pt_u64, 8, .pt_i64, 8, .pt_f64, 8
    qword .pt_ptr, 16, .pt_usize, 16, .pt_isize, 16
    qword .pt_clong, 17, .pt_culong, 17, 0, 0

align 4
// parse_struct_decl(arg0=DeclBlockArgs*)
parse_struct_decl:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let args @ abi.s0
        let pos_p @ abi.s1
        let sname @ abi.s2
        let off @ abi.s3
        let cur_tok @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_c: u64, max_al: u64, fld_al: u64, tmp_s: u64, tmod: u64, elem_sz: u64, arr_cnt: u64, fld_bytes: u64, acia: u64[7]), align 16
            args = a0
            pos_p = mem64[args + DBA_POS_PTR]
            t0 = 0
            mem64[stack + frame.is_c] = t0
            t0 = 1
            mem64[stack + frame.max_al] = t0
            mem64[stack + frame.fld_al] = t0

            t0 = mem64[pos_p]
            t1 = mem64[args + DBA_NTOKS]
            if t0 >=s t1 then
                goto .psd_err_hdr
            end
            a0 = mem64[args + DBA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .psd_err_hdr
            end
            sname = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = sname
            invoke core.is_reserved
            if r0 ~= 0 then
                goto .psd_err_hdr
            end
            a0 = mem64[args + DBA_MOD]
            a1 = sname
            invoke core.find_mod_in_scope
            if r0 >=s 0 then
                goto .psd_err_hdr
            end

            // Optional `, packed` or `, layout=c|abi|packed`
            t0 = mem64[pos_p]
            t1 = mem64[args + DBA_NTOKS]
            if t0 <s t1 then
                a0 = mem64[args + DBA_TOKS]
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_COMMA then
                    t0 = mem64[pos_p]
                    t0 += 1
                    mem64[pos_p] = t0
                    t1 = mem64[args + DBA_NTOKS]
                    if t0 >=s t1 then
                        goto .psd_err_hdr
                    end
                    a0 = mem64[args + DBA_TOKS]
                    a1 = t0
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 ~= kyogre.TOK_IDENT then
                        goto .psd_err_hdr
                    end
                    t0 = mem64[r0 + kyogre.TK_TEXT]
                    mem64[stack + frame.tmp_s] = t0
                    t1 = mem64[pos_p]
                    t1 += 1
                    mem64[pos_p] = t1
                    a0 = t0
                    addr.near @a1, .s_packed
                    invoke sys.strcaseeq
                    if r0 == 0 then
                        a0 = mem64[stack + frame.tmp_s]
                        addr.near @a1, .s_layout
                        invoke sys.strcaseeq
                        if r0 == 0 then
                            goto .psd_err_hdr
                        end
                        t0 = mem64[pos_p]
                        t1 = mem64[args + DBA_NTOKS]
                        if t0 >=s t1 then
                            goto .psd_err_hdr
                        end
                        a0 = mem64[args + DBA_TOKS]
                        a1 = t0
                        invoke lexer.tok_ptr
                        t1 = mem64[r0 + kyogre.TK_KIND]
                        if t1 ~= kyogre.TOK_EQ then
                            goto .psd_err_hdr
                        end
                        t0 = mem64[pos_p]
                        t0 += 1
                        mem64[pos_p] = t0
                        t1 = mem64[args + DBA_NTOKS]
                        if t0 >=s t1 then
                            goto .psd_err_hdr
                        end
                        a0 = mem64[args + DBA_TOKS]
                        a1 = t0
                        invoke lexer.tok_ptr
                        t1 = mem64[r0 + kyogre.TK_KIND]
                        if t1 ~= kyogre.TOK_IDENT then
                            goto .psd_err_hdr
                        end
                        t0 = mem64[r0 + kyogre.TK_TEXT]
                        mem64[stack + frame.tmp_s] = t0
                        t1 = mem64[pos_p]
                        t1 += 1
                        mem64[pos_p] = t1
                        a0 = t0
                        addr.near @a1, .s_lay_c
                        invoke sys.strcaseeq
                        if r0 ~= 0 then
                            t0 = 1
                            mem64[stack + frame.is_c] = t0
                        else
                            a0 = mem64[stack + frame.tmp_s]
                            addr.near @a1, .s_lay_abi
                            invoke sys.strcaseeq
                            if r0 ~= 0 then
                                t0 = 1
                                mem64[stack + frame.is_c] = t0
                            else
                                a0 = mem64[stack + frame.tmp_s]
                                addr.near @a1, .s_packed
                                invoke sys.strcaseeq
                                if r0 == 0 then
                                    goto .psd_err_hdr
                                end
                            end
                        end
                    end
                end
            end

            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol

            off = 0
        .st_lp:
            t0 = mem64[pos_p]
            t1 = mem64[args + DBA_NTOKS]
            if t0 >=s t1 then
                goto .psd_err_eof
            end
            a0 = mem64[args + DBA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            cur_tok = r0
            t1 = mem64[cur_tok + kyogre.TK_KIND]
            if t1 == kyogre.TOK_EOF then
                goto .psd_err_eof
            end
            if t1 == kyogre.TOK_NEWLINE then
                t0 = mem64[pos_p]
                t0 += 1
                mem64[pos_p] = t0
                goto .st_lp
            end
            if t1 ~= kyogre.TOK_IDENT then
                goto .psd_err_field
            end

            // Check `end`
            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .s_end
            invoke sys.streq
            if r0 ~= 0 then
                goto .st_done
            end

            // Check `pad <expr>` or `align <expr>` (when next tok != ':')
            t0 = mem64[pos_p]
            t0 += 1
            t1 = mem64[args + DBA_NTOKS]
            if t0 <s t1 then
                a0 = mem64[args + DBA_TOKS]
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_COLON then
                    goto .st_field
                end
            end

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .s_pad
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .st_pad
            end
            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .s_align
            invoke sys.strcaseeq
            if r0 == 0 then
                goto .psd_err_field
            end

            // align <pow2>
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .st_skip
            end
            a0 := r0
            a1 = mem64[args + DBA_MOD]
            a2 = mem64[args + DBA_SCOPE]
            invoke core.eval_layout_int
            if a2 == 0 then
                goto .st_eol
            end
            if a1 ~= 0 then
                goto .psd_err_al
            end
            if r0 == 0 then
                goto .psd_err_al
            end
            t0 = r0
            t0 -= 1
            t1 = r0
            t1 &= t0
            if t1 ~= 0 then
                goto .psd_err_al
            end
            off += t0
            t0 = ~t0
            off &= t0
            t1 = mem64[stack + frame.max_al]
            if r0 >u t1 then
                mem64[stack + frame.max_al] = r0
            end
            goto .st_eol
        .psd_err_al:
            a0 = mem64[args + DBA_FILE]
            a1 = mem64[cur_tok + kyogre.TK_LINE]
            addr.near @a2, .m_st_al
            invoke sys.diag_err
            goto .st_eol

        .st_pad:
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .st_skip
            end
            a0 := r0
            a1 = mem64[args + DBA_MOD]
            a2 = mem64[args + DBA_SCOPE]
            invoke core.eval_layout_int
            if a2 == 0 then
                goto .st_eol
            end
            if a1 ~= 0 then
                a0 = mem64[args + DBA_FILE]
                a1 = mem64[cur_tok + kyogre.TK_LINE]
                addr.near @a2, .m_st_pad
                invoke sys.diag_err
                goto .st_eol
            end
            off += r0
            goto .st_eol

        .st_field:
            // Consume field_name + ':'
            t0 = mem64[pos_p]
            t0 += 2
            mem64[pos_p] = t0
            t1 = mem64[args + DBA_NTOKS]
            if t0 >=s t1 then
                goto .psd_err_field
            end
            a0 = mem64[args + DBA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .psd_err_field
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.tmp_s] = t0
            t1 = mem64[pos_p]
            t1 += 1
            mem64[pos_p] = t1

            // Primitive types
            a0 = t0
            a1 = mem64[args + DBA_BITS]
            invoke lookup_prim_type
            if r0 ~= 0 then
                mem64[stack + frame.elem_sz] = r0
                mem64[stack + frame.fld_al] = r0
                goto .chk_arr
            end

            // Nested struct type: Type or mod.Type
            t0 = mem64[args + DBA_MOD]
            mem64[stack + frame.tmod] = t0
            t0 = mem64[pos_p]
            t1 = t0
            t1 += 1
            a4 = mem64[args + DBA_NTOKS]
            if t1 <s a4 then
                a0 = mem64[args + DBA_TOKS]
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_DOT then
                    t0 = mem64[pos_p]
                    t0 += 1
                    a0 = mem64[args + DBA_TOKS]
                    a1 = t0
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 == kyogre.TOK_IDENT then
                        a4 = mem64[r0 + kyogre.TK_TEXT]
                        t0 = mem64[pos_p]
                        t0 += 2
                        mem64[pos_p] = t0
                        a0 = mem64[args + DBA_MOD]
                        a1 = mem64[stack + frame.tmp_s]
                        mem64[stack + frame.tmp_s] = a4
                        invoke core.find_mod_in_scope
                        if r0 <s 0 then
                            goto .psd_err_type
                        end
                        mem64[stack + frame.tmod] = r0
                    end
                end
            end

            a0 = mem64[stack + frame.tmp_s]
            addr.near @a1, .s_SIZE
            invoke sys.str_join_dot
            a1 = r0
            a0 = mem64[stack + frame.tmod]
            invoke core.find_ordinary_sym
            if r0 <s 0 then
                goto .psd_err_type
            end
            a0 := r0
            invoke core.sym_ptr
            t0 = mem64[r0 + kyogre.SM_KIND]
            if t0 ~= kyogre.SYM_CONST then
                goto .psd_err_type
            end
            a0 = mem64[r0 + kyogre.SM_ADDR]
            a1 = mem64[stack + frame.tmod]
            a2 = -1
            invoke core.eval_layout_int
            if a2 == 0 then
                goto .st_skip
            end
            if a1 ~= 0 then
                goto .psd_err_type
            end
            mem64[stack + frame.elem_sz] = r0
            // Optional Type.ALIGN lookup (default 1)
            t0 = 1
            mem64[stack + frame.fld_al] = t0
            a0 = mem64[stack + frame.tmp_s]
            addr.near @a1, .s_ALIGN
            invoke sys.str_join_dot
            a1 = r0
            a0 = mem64[stack + frame.tmod]
            invoke core.find_ordinary_sym
            if r0 >=s 0 then
                a0 := r0
                invoke core.sym_ptr
                t0 = mem64[r0 + kyogre.SM_KIND]
                if t0 == kyogre.SYM_CONST then
                    a0 = mem64[r0 + kyogre.SM_ADDR]
                    a1 = mem64[stack + frame.tmod]
                    a2 = -1
                    invoke core.eval_layout_int
                    if a2 ~= 0 then
                        if a1 == 0 then
                            if r0 ~= 0 then
                                mem64[stack + frame.fld_al] = r0
                            end
                        end
                    end
                end
            end

        .chk_arr:
            t0 = 1
            mem64[stack + frame.arr_cnt] = t0
            t0 = mem64[pos_p]
            t1 = mem64[args + DBA_NTOKS]
            if t0 <s t1 then
                a0 = mem64[args + DBA_TOKS]
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_LBRACKET then
                    t0 = mem64[pos_p]
                    t0 += 1
                    mem64[pos_p] = t0
                    a0 = mem64[args + DBA_TOKS]
                    a1 = mem64[args + DBA_NTOKS]
                    a2 = pos_p
                    a3 = mem64[args + DBA_FILE]
                    invoke expr.parse
                    if r0 == 0 then
                        goto .st_skip
                    end
                    a0 := r0
                    a1 = mem64[args + DBA_MOD]
                    a2 = mem64[args + DBA_SCOPE]
                    invoke core.eval_layout_int
                    if a2 == 0 then
                        goto .st_skip
                    end
                    if a1 ~= 0 then
                        goto .psd_err_field
                    end
                    mem64[stack + frame.arr_cnt] = r0
                    t0 = mem64[pos_p]
                    t1 = mem64[args + DBA_NTOKS]
                    if t0 >=s t1 then
                        goto .psd_err_field
                    end
                    a0 = mem64[args + DBA_TOKS]
                    a1 = t0
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 ~= kyogre.TOK_RBRACKET then
                        goto .psd_err_field
                    end
                    t0 = mem64[pos_p]
                    t0 += 1
                    mem64[pos_p] = t0
                end
            end

            // Apply natural field alignment when layout=c / layout=abi
            t0 = mem64[stack + frame.is_c]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.fld_al]
                t0 = t1
                t0 -= 1
                off += t0
                t0 = ~t0
                off &= t0
                a4 = mem64[stack + frame.max_al]
                if t1 >u a4 then
                    mem64[stack + frame.max_al] = t1
                end
            end

            t0 = mem64[stack + frame.elem_sz]
            t1 = mem64[stack + frame.arr_cnt]
            t0 *= t1
            mem64[stack + frame.fld_bytes] = t0
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol

            a0 = sname
            a1 = mem64[cur_tok + kyogre.TK_TEXT]
            invoke sys.str_join_dot
            mem64[stack + frame.tmp_s] = r0

            t0 = mem64[args + DBA_MOD]
            mem64[stack + frame.acia + ACIA_MOD] = t0
            t0 = mem64[args + DBA_SCOPE]
            mem64[stack + frame.acia + ACIA_SCOPE] = t0
            mem64[stack + frame.acia + ACIA_NAME] = r0
            mem64[stack + frame.acia + ACIA_LO] = off
            t0 = 0
            mem64[stack + frame.acia + ACIA_HI] = t0
            t0 = mem64[args + DBA_FILE]
            mem64[stack + frame.acia + ACIA_FILE] = t0
            t0 = mem64[cur_tok + kyogre.TK_LINE]
            mem64[stack + frame.acia + ACIA_LINE] = t0
            addr_stack @a0, frame.acia
            invoke add_const_int

            t0 = mem64[state + kyogre.ST_COLLECT_ADV]
            if t0 ~= 0 then
                a0 = mem64[args + DBA_MOD]
                a1 = sname
                a2 = mem64[stack + frame.tmp_s]
                a3 = off
                a4 = mem64[args + DBA_FILE]
                a5 = mem64[cur_tok + kyogre.TK_LINE]
                invoke advise_contracts.maybe_record_cb_field
            end
            t0 = mem64[stack + frame.fld_bytes]
            off += t0
            goto .st_lp

        .st_eol:
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol
            goto .st_lp

        .st_done:
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol

            // Tail-pad struct size to max_align when layout=c / layout=abi
            t0 = mem64[stack + frame.is_c]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.max_al]
                t1 -= 1
                off += t1
                t1 = ~t1
                off &= t1
            end

            a0 = sname
            addr.near @a1, .s_SIZE
            invoke sys.str_join_dot
            t0 = mem64[args + DBA_MOD]
            mem64[stack + frame.acia + ACIA_MOD] = t0
            t0 = mem64[args + DBA_SCOPE]
            mem64[stack + frame.acia + ACIA_SCOPE] = t0
            mem64[stack + frame.acia + ACIA_NAME] = r0
            mem64[stack + frame.acia + ACIA_LO] = off
            t0 = 0
            mem64[stack + frame.acia + ACIA_HI] = t0
            t0 = mem64[args + DBA_FILE]
            mem64[stack + frame.acia + ACIA_FILE] = t0
            t0 = mem64[args + DBA_KW_LINE]
            mem64[stack + frame.acia + ACIA_LINE] = t0
            addr_stack @a0, frame.acia
            invoke add_const_int

            a0 = sname
            addr.near @a1, .s_ALIGN
            invoke sys.str_join_dot
            t0 = mem64[args + DBA_MOD]
            mem64[stack + frame.acia + ACIA_MOD] = t0
            t0 = mem64[args + DBA_SCOPE]
            mem64[stack + frame.acia + ACIA_SCOPE] = t0
            mem64[stack + frame.acia + ACIA_NAME] = r0
            t0 = mem64[stack + frame.max_al]
            mem64[stack + frame.acia + ACIA_LO] = t0
            t0 = 0
            mem64[stack + frame.acia + ACIA_HI] = t0
            t0 = mem64[args + DBA_FILE]
            mem64[stack + frame.acia + ACIA_FILE] = t0
            t0 = mem64[args + DBA_KW_LINE]
            mem64[stack + frame.acia + ACIA_LINE] = t0
            addr_stack @a0, frame.acia
            invoke add_const_int
            goto .psd_ret

        .psd_err_type:
            a0 = mem64[args + DBA_FILE]
            a1 = mem64[cur_tok + kyogre.TK_LINE]
            addr.near @a2, .m_st_type
            invoke sys.diag_err
            goto .st_skip
        .psd_err_field:
            a0 = mem64[args + DBA_FILE]
            a1 = mem64[cur_tok + kyogre.TK_LINE]
            addr.near @a2, .m_st_fld
            invoke sys.diag_err
        .st_skip:
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            invoke core.skip_eol
            goto .st_lp
        .psd_err_hdr:
            a0 = mem64[args + DBA_FILE]
            a1 = mem64[args + DBA_KW_LINE]
            addr.near @a2, .m_st_hdr
            invoke sys.diag_err
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            invoke core.skip_eol
            goto .psd_ret
        .psd_err_eof:
            a0 = mem64[args + DBA_FILE]
            a1 = mem64[args + DBA_KW_LINE]
            addr.near @a2, .m_st_eof
            invoke sys.diag_err
        .psd_ret:
        end
        ret
    end
.s_end:    byte "end", 0
.s_pad:    byte "pad", 0
.s_align:  byte "align", 0
.s_SIZE:   byte "SIZE", 0
.s_ALIGN:  byte "ALIGN", 0
.s_packed: byte "packed", 0
.s_layout: byte "layout", 0
.s_lay_c:  byte "c", 0
.s_lay_abi: byte "abi", 0
.m_st_hdr:  byte "malformed or reserved struct name", 0
.m_st_fld:  byte "malformed field inside struct", 0
.m_st_type: byte "unknown field type inside struct", 0
.m_st_pad:  byte "invalid pad count inside struct", 0
.m_st_al:   byte "align inside struct requires a positive power of two", 0
.m_st_eof:  byte "unterminated struct before EOF", 0

align 4
// parse_enum_decl(arg0=DeclBlockArgs*)
parse_enum_decl:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let args @ abi.s0
        let pos_p @ abi.s1
        let ename @ abi.s2
        let next_lo @ abi.s3
        let next_hi @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, cur_tok: u64, acia: u64[7]), align 16
            args = a0
            pos_p = mem64[args + DBA_POS_PTR]

            t0 = mem64[pos_p]
            t1 = mem64[args + DBA_NTOKS]
            if t0 >=s t1 then
                goto .ped_err_hdr
            end
            a0 = mem64[args + DBA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .ped_err_hdr
            end
            ename = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = ename
            invoke core.is_reserved
            if r0 ~= 0 then
                goto .ped_err_hdr
            end
            a0 = mem64[args + DBA_MOD]
            a1 = ename
            invoke core.find_mod_in_scope
            if r0 >=s 0 then
                goto .ped_err_hdr
            end
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol

            next_lo = 0
            next_hi = 0
            t0 = 0
            mem64[stack + frame.cnt] = t0
        .en_lp:
            t0 = mem64[pos_p]
            t1 = mem64[args + DBA_NTOKS]
            if t0 >=s t1 then
                goto .ped_err_eof
            end
            a0 = mem64[args + DBA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            mem64[stack + frame.cur_tok] = r0
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_EOF then
                goto .ped_err_eof
            end
            if t1 == kyogre.TOK_NEWLINE then
                t0 = mem64[pos_p]
                t0 += 1
                mem64[pos_p] = t0
                goto .en_lp
            end
            if t1 ~= kyogre.TOK_IDENT then
                goto .ped_err_item
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            addr.near @a1, .e_end
            invoke sys.streq
            if r0 ~= 0 then
                goto .en_done
            end

            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            t1 = mem64[args + DBA_NTOKS]
            if t0 <s t1 then
                a0 = mem64[args + DBA_TOKS]
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_EQ then
                    t0 = mem64[pos_p]
                    t0 += 1
                    mem64[pos_p] = t0
                    a0 = mem64[args + DBA_TOKS]
                    a1 = mem64[args + DBA_NTOKS]
                    a2 = pos_p
                    a3 = mem64[args + DBA_FILE]
                    invoke expr.parse
                    if r0 == 0 then
                        goto .en_skip
                    end
                    a0 := r0
                    a1 = mem64[args + DBA_MOD]
                    a2 = mem64[args + DBA_SCOPE]
                    invoke core.eval_layout_int
                    if a2 == 0 then
                        goto .en_eol
                    end
                    next_lo = r0
                    next_hi = a1
                end
            end

            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol
            a0 = ename
            t0 = mem64[stack + frame.cur_tok]
            a1 = mem64[t0 + kyogre.TK_TEXT]
            invoke sys.str_join_dot

            t0 = mem64[args + DBA_MOD]
            mem64[stack + frame.acia + ACIA_MOD] = t0
            t0 = mem64[args + DBA_SCOPE]
            mem64[stack + frame.acia + ACIA_SCOPE] = t0
            mem64[stack + frame.acia + ACIA_NAME] = r0
            mem64[stack + frame.acia + ACIA_LO] = next_lo
            mem64[stack + frame.acia + ACIA_HI] = next_hi
            t0 = mem64[args + DBA_FILE]
            mem64[stack + frame.acia + ACIA_FILE] = t0
            t0 = mem64[stack + frame.cur_tok]
            t1 = mem64[t0 + kyogre.TK_LINE]
            mem64[stack + frame.acia + ACIA_LINE] = t1
            addr_stack @a0, frame.acia
            invoke add_const_int

            // 128-bit increment (next_lo, next_hi) += 1
            next_lo += 1
            if next_lo == 0 then
                next_hi += 1
            end
            t0 = mem64[stack + frame.cnt]
            t0 += 1
            mem64[stack + frame.cnt] = t0
            goto .en_lp

        .en_eol:
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol
            goto .en_lp

        .en_done:
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + DBA_FILE]
            invoke core.expect_eol
            a0 = ename
            addr.near @a1, .e_COUNT
            invoke sys.str_join_dot

            t0 = mem64[args + DBA_MOD]
            mem64[stack + frame.acia + ACIA_MOD] = t0
            t0 = mem64[args + DBA_SCOPE]
            mem64[stack + frame.acia + ACIA_SCOPE] = t0
            mem64[stack + frame.acia + ACIA_NAME] = r0
            t0 = mem64[stack + frame.cnt]
            mem64[stack + frame.acia + ACIA_LO] = t0
            t0 = 0
            mem64[stack + frame.acia + ACIA_HI] = t0
            t0 = mem64[args + DBA_FILE]
            mem64[stack + frame.acia + ACIA_FILE] = t0
            t0 = mem64[args + DBA_KW_LINE]
            mem64[stack + frame.acia + ACIA_LINE] = t0
            addr_stack @a0, frame.acia
            invoke add_const_int
            goto .ped_ret

        .ped_err_item:
            a0 = mem64[args + DBA_FILE]
            t0 = mem64[stack + frame.cur_tok]
            a1 = mem64[t0 + kyogre.TK_LINE]
            addr.near @a2, .m_en_item
            invoke sys.diag_err
        .en_skip:
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            invoke core.skip_eol
            goto .en_lp
        .ped_err_hdr:
            a0 = mem64[args + DBA_FILE]
            a1 = mem64[args + DBA_KW_LINE]
            addr.near @a2, .m_en_hdr
            invoke sys.diag_err
            a0 = mem64[args + DBA_TOKS]
            a1 = mem64[args + DBA_NTOKS]
            a2 = pos_p
            invoke core.skip_eol
            goto .ped_ret
        .ped_err_eof:
            a0 = mem64[args + DBA_FILE]
            a1 = mem64[args + DBA_KW_LINE]
            addr.near @a2, .m_en_eof
            invoke sys.diag_err
        .ped_ret:
        end
        ret
    end
.e_end:     byte "end", 0
.e_COUNT:   byte "COUNT", 0
.m_en_hdr:  byte "malformed or reserved enum name", 0
.m_en_item: byte "malformed entry inside enum", 0
.m_en_eof:  byte "unterminated enum before EOF", 0

align 4
// record_assert(arg0=RecordAssertArgs*)
record_assert:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let args @ abi.s0
        let reg @ abi.s1
        let ncap @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            args = a0
            a0 = mem64[state + kyogre.ST_ACT_REG]
            if a0 >=s 0 then
                invoke core.reg_ptr
                reg = r0
                t0 = mem64[reg + kyogre.RG_ASRT_LEN]
                t1 = mem64[reg + kyogre.RG_ASRT_CAP]
                if t0 >=s t1 then
                    if t1 == 0 then
                        ncap = 32
                    else
                        ncap = t1
                        ncap <<= 1
                    end
                    a0 = ncap
                    a0 <<= 6
                    invoke sys.alloc
                    a1 = mem64[reg + kyogre.RG_ASSERTS]
                    a2 = mem64[reg + kyogre.RG_ASRT_LEN]
                    a2 <<= 6
                    a3 = r0
                    while a2 ~= 0 do
                        t0 = mem64[a1]
                        mem64[a3] = t0
                        a1 += 8
                        a3 += 8
                        a2 -= 8
                    end
                    mem64[reg + kyogre.RG_ASSERTS] = r0
                    mem64[reg + kyogre.RG_ASRT_CAP] = ncap
                end
                t0 = mem64[reg + kyogre.RG_ASRT_LEN]
                a4 = mem64[reg + kyogre.RG_ASSERTS]
                t1 = t0
                t1 <<= 6
                a4 += t1
                a5 = mem64[args + RAA_NO_DOLLAR]
                if a5 ~= 0 then
                    a5 = -1
                else
                    a5 = mem64[reg + kyogre.RG_STMT_LEN]
                end
                mem64[a4 + kyogre.AS_STMT] = a5
                t0 += 1
                mem64[reg + kyogre.RG_ASRT_LEN] = t0
            else
                t0 = mem64[state + kyogre.ST_ASSERT_LEN]
                t1 = mem64[state + kyogre.ST_ASSERT_CAP]
                if t0 >=s t1 then
                    if t1 == 0 then
                        ncap = 32
                    else
                        ncap = t1
                        ncap <<= 1
                    end
                    a0 = ncap
                    a0 <<= 6
                    invoke sys.alloc
                    a1 = mem64[state + kyogre.ST_ASSERTS]
                    a2 = mem64[state + kyogre.ST_ASSERT_LEN]
                    a2 <<= 6
                    a3 = r0
                    while a2 ~= 0 do
                        t0 = mem64[a1]
                        mem64[a3] = t0
                        a1 += 8
                        a3 += 8
                        a2 -= 8
                    end
                    mem64[state + kyogre.ST_ASSERTS] = r0
                    mem64[state + kyogre.ST_ASSERT_CAP] = ncap
                end
                t0 = mem64[state + kyogre.ST_ASSERT_LEN]
                a4 = mem64[state + kyogre.ST_ASSERTS]
                t1 = t0
                t1 <<= 6
                a4 += t1
                a5 = mem64[args + RAA_NO_DOLLAR]
                if a5 ~= 0 then
                    a5 = -1
                else
                    a5 = mem64[state + kyogre.ST_STMT_LEN]
                end
                mem64[a4 + kyogre.AS_STMT] = a5
                t0 += 1
                mem64[state + kyogre.ST_ASSERT_LEN] = t0
            end

            t0 = mem64[args + RAA_MOD]
            mem64[a4 + kyogre.AS_MOD] = t0
            t0 = mem64[args + RAA_SCOPE]
            mem64[a4 + kyogre.AS_SCOPE] = t0
            t0 = mem64[args + RAA_LHS]
            mem64[a4 + kyogre.AS_LHS] = t0
            t0 = mem64[args + RAA_OP]
            mem64[a4 + kyogre.AS_OP] = t0
            t0 = mem64[args + RAA_RHS]
            mem64[a4 + kyogre.AS_RHS] = t0
            t0 = mem64[args + RAA_LINE]
            mem64[a4 + kyogre.AS_LINE] = t0
            t0 = mem64[args + RAA_FILE]
            mem64[a4 + kyogre.AS_FILE] = t0
        end
        ret
    end

align 4
// validate_asserts()
validate_asserts:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let alen @ abi.s0
        let arr @ abi.s1
        let idx @ abi.s2
        let cur @ abi.s3
        let lhs_lo @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lhs_hi: u64, op: u64), align 16
            alen = mem64[state + kyogre.ST_ASSERT_LEN]
            if alen == 0 then
                goto .va_ret
            end
            arr = mem64[state + kyogre.ST_ASSERTS]
            idx = 0
            while idx <s alen do
                cur = idx
                cur <<= 6
                cur += arr
                t0 = mem64[cur + kyogre.AS_MOD]
                mem64[state + kyogre.ST_CUR_MOD] = t0
                t0 = mem64[cur + kyogre.AS_SCOPE]
                mem64[state + kyogre.ST_CUR_SCOPE] = t0
                t0 = mem64[cur + kyogre.AS_FILE]
                mem64[state + kyogre.ST_CUR_FILE] = t0
                a0 = mem64[cur + kyogre.AS_STMT]
                if a0 <s 0 then
                    t0 = 1
                    mem64[state + kyogre.ST_DOLLAR_INV] = t0
                    t0 = 0
                    mem64[state + kyogre.ST_EVAL_FRAME] = t0
                else
                    t0 = 0
                    mem64[state + kyogre.ST_DOLLAR_INV] = t0
                    t1 = mem64[state + kyogre.ST_STMT_LEN]
                    if a0 >=s t1 then
                        t0 = mem64[state + kyogre.ST_ORG]
                        t1 = mem64[state + kyogre.ST_OUT_LEN]
                        t0 += t1
                        mem64[state + kyogre.ST_CUR_DOLLAR] = t0
                        t0 = 0
                        mem64[state + kyogre.ST_EVAL_FRAME] = t0
                    else
                        invoke core.stmt_ptr
                        t0 = mem64[state + kyogre.ST_ORG]
                        t1 = mem64[r0 + kyogre.SN_OFFSET]
                        t0 += t1
                        mem64[state + kyogre.ST_CUR_DOLLAR] = t0
                        t1 = mem64[r0 + kyogre.SN_FRAME_ID]
                        mem64[state + kyogre.ST_EVAL_FRAME] = t1
                    end
                end

                a0 = mem64[cur + kyogre.AS_LHS]
                invoke expr.eval
                if a3 ~= 0 then
                    lhs_lo = r0
                    mem64[stack + frame.lhs_hi] = a1
                    t0 = mem64[cur + kyogre.AS_OP]
                    mem64[stack + frame.op] = t0
                    if t0 == 0 then
                        t1 = lhs_lo
                        t1 |= a1
                        if t1 == 0 then
                            a0 = mem64[cur + kyogre.AS_FILE]
                            a1 = mem64[cur + kyogre.AS_LINE]
                            addr.near @a2, .m_asrt_fail
                            invoke sys.diag_err
                        end
                    else
                        a0 = mem64[cur + kyogre.AS_RHS]
                        invoke expr.eval
                        if a3 ~= 0 then
                            a3 = r0
                            a4 = a1
                            a0 = lhs_lo
                            a1 = mem64[stack + frame.lhs_hi]
                            a2 = mem64[stack + frame.op]
                            invoke eval_cmp_i128
                            if r0 == 0 then
                                a0 = mem64[cur + kyogre.AS_FILE]
                                a1 = mem64[cur + kyogre.AS_LINE]
                                addr.near @a2, .m_asrt_fail
                                invoke sys.diag_err
                            end
                        end
                    end
                end
                t0 = 0
                mem64[state + kyogre.ST_DOLLAR_INV] = t0
                idx += 1
            end
        .va_ret:
        end
        ret
    end
.m_asrt_fail: byte "assertion failed", 0

align 4
// ---- Region Lookup & Emission Helpers ----
// find_region(arg0=mod_idx, arg1=name) -> ret0=rid or -1
find_region:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let mod_idx @ abi.s0
        let name @ abi.s1
        let idx @ abi.s2
        let rlen @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            mod_idx = a0
            name = a1
            idx = 0
            rlen = mem64[state + kyogre.ST_REG_LEN]
            while idx <s rlen do
                a0 = idx
                invoke core.reg_ptr
                t0 = mem64[r0 + kyogre.RG_MOD]
                if t0 == mod_idx then
                    a1 = mem64[r0 + kyogre.RG_NAME]
                    a0 = name
                    invoke sys.streq
                    if r0 ~= 0 then
                        r0 = idx
                        goto .fr_ret
                    end
                end
                idx += 1
            end
            r0 = -1
        .fr_ret:
        end
        ret
    end

align 4
// find_or_create_region(arg0=mod_idx, arg1=name) -> ret0=rid
find_or_create_region:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let mod_idx @ abi.s0
        let name @ abi.s1
        let rid @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            mod_idx = a0
            name = a1
            invoke find_region
            if r0 >=s 0 then
                goto .foc_ret
            end
            rid = mem64[state + kyogre.ST_REG_LEN]
            if rid >=s core.REG_MAX then
                addr.near @a0, core.s_lim_reg_max
                invoke core.fatal_limit
            end
            t0 = rid
            t0 += 1
            mem64[state + kyogre.ST_REG_LEN] = t0
            a0 = rid
            invoke core.reg_ptr
            mem64[r0 + kyogre.RG_MOD] = mod_idx
            mem64[r0 + kyogre.RG_NAME] = name
            t0 = 1
            mem64[r0 + kyogre.RG_ALIGN] = t0
            r0 = rid
        .foc_ret:
        end
        ret
    end

align 4
// emit_region_into_current(arg0=rid)
emit_region_into_current:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let t0 @ abi.t0
        let t1 @ abi.t1
        let reg @ abi.s0
        let base_cnt @ abi.s1
        let arr @ abi.s2
        let idx @ abi.s3
        let src @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rid: u64, al_val: u64, cnt_len: u64, dst_st: u64, new_idx: u64, sym_idx: u64, raa: u64[8]), align 16
            mem64[stack + frame.rid] = a0
            invoke core.reg_ptr
            reg = r0
            t0 = 1
            mem64[reg + kyogre.RG_EMITTED] = t0
            invoke core.mark_org_blocked

            // Honor region align=N on emit
            t0 = mem64[reg + kyogre.RG_ALIGN]
            if t0 >u 1 then
                t1 = mem64[reg + kyogre.RG_STMT_LEN]
                if t1 ~= 0 then
                    mem64[stack + frame.al_val] = t0
                    a0 = mem64[state + kyogre.ST_ACT_REG]
                    if a0 >=s 0 then
                        invoke core.reg_ptr
                        t0 = mem64[stack + frame.al_val]
                        t1 = mem64[r0 + kyogre.RG_ALIGN]
                        if t0 >u t1 then
                            mem64[r0 + kyogre.RG_ALIGN] = t0
                        end
                    end
                    src = mem64[reg + kyogre.RG_STMTS]
                    a0 = kyogre.STMT_ALIGN
                    a1 = mem64[src + kyogre.SN_FILE]
                    a2 = mem64[src + kyogre.SN_LINE]
                    a3 = mem64[src + kyogre.SN_MOD]
                    a4 = -1
                    a5 = mem64[src + kyogre.SN_BITS]
                    invoke core.add_stmt
                    t0 = mem64[stack + frame.al_val]
                    mem64[r0 + kyogre.SN_ARG1] = t0
                    t0 = 0
                    mem64[r0 + kyogre.SN_ARG2] = t0
                    t1 = mem64[state + kyogre.ST_ACT_REG]
                    if t1 <s 0 then
                        t0 = mem64[stack + frame.rid]
                        mem64[r0 + kyogre.SN_SRC_REG] = t0
                    end
                end
            end

            invoke core.cur_stmt_count
            base_cnt = r0

            // Splice r->stmts[0..stmt_len)
            arr = mem64[reg + kyogre.RG_STMTS]
            t0 = mem64[reg + kyogre.RG_STMT_LEN]
            mem64[stack + frame.cnt_len] = t0
            idx = 0
        .es_lp:
            t0 = mem64[stack + frame.cnt_len]
            if idx >=s t0 then
                goto .es_done
            end
            t1 = kyogre.SN_SIZE
            src = idx
            src *= t1
            src += arr
            a0 = mem64[src + kyogre.SN_KIND]
            a1 = mem64[src + kyogre.SN_FILE]
            a2 = mem64[src + kyogre.SN_LINE]
            a3 = mem64[src + kyogre.SN_MOD]
            a4 = mem64[src + kyogre.SN_SCOPE]
            a5 = mem64[src + kyogre.SN_BITS]
            invoke core.add_stmt
            mem64[stack + frame.dst_st] = r0
            mem64[stack + frame.new_idx] = r1
            t0 = mem64[src + kyogre.SN_OFFSET]
            mem64[r0 + kyogre.SN_OFFSET] = t0
            t0 = mem64[src + kyogre.SN_SIZE_B]
            mem64[r0 + kyogre.SN_SIZE_B] = t0
            t0 = mem64[src + kyogre.SN_ARG1]
            mem64[r0 + kyogre.SN_ARG1] = t0
            mem64[stack + frame.sym_idx] = t0
            t0 = mem64[src + kyogre.SN_ARG2]
            mem64[r0 + kyogre.SN_ARG2] = t0
            t0 = mem64[src + kyogre.SN_ARG3]
            mem64[r0 + kyogre.SN_ARG3] = t0
            t0 = mem64[src + kyogre.SN_SRC_REG]
            mem64[r0 + kyogre.SN_SRC_REG] = t0
            t0 = mem64[src + kyogre.SN_FRAME_ID]
            mem64[r0 + kyogre.SN_FRAME_ID] = t0
            t0 = mem64[src + kyogre.SN_SUGAR]
            mem64[r0 + kyogre.SN_SUGAR] = t0
            t0 = mem64[src + kyogre.SN_MECH_CALL]
            mem64[r0 + kyogre.SN_MECH_CALL] = t0

            a0 = mem64[src + kyogre.SN_EXP_ID]
            a1 = mem64[state + kyogre.ST_CUR_EXP]
            invoke debug_info.clone_exp_under
            t0 = mem64[stack + frame.dst_st]
            mem64[t0 + kyogre.SN_EXP_ID] = r0

            t0 = mem64[src + kyogre.SN_KIND]
            if t0 == 0 then
                goto .es_upd_sym
            end
            if t0 ~= kyogre.STMT_ANCHOR then
                goto .es_nx
            end
        .es_upd_sym:
            a0 = mem64[stack + frame.sym_idx]
            if a0 <s 0 then
                goto .es_nx
            end
            invoke core.sym_ptr
            t1 = mem64[state + kyogre.ST_ACT_REG]
            if t1 >=s 0 then
                mem64[r0 + kyogre.SM_REG_IDX] = t1
            end
            t0 = mem64[src + kyogre.SN_KIND]
            if t0 == kyogre.STMT_ANCHOR then
                t1 = mem64[stack + frame.new_idx]
                mem64[r0 + kyogre.SM_ADDR_DEF] = t1
            end
        .es_nx:
            idx += 1
            goto .es_lp
        .es_done:
            t0 = 0
            mem64[reg + kyogre.RG_STMT_LEN] = t0

            // Splice r->asserts[0..asrt_len)
            arr = mem64[reg + kyogre.RG_ASSERTS]
            t0 = mem64[reg + kyogre.RG_ASRT_LEN]
            mem64[stack + frame.cnt_len] = t0
            idx = 0
        .ea_lp:
            t0 = mem64[stack + frame.cnt_len]
            if idx >=s t0 then
                goto .ea_done
            end
            src = idx
            src <<= 6
            src += arr
            t0 = mem64[src + kyogre.AS_MOD]
            mem64[stack + frame.raa + RAA_MOD] = t0
            t0 = mem64[src + kyogre.AS_SCOPE]
            mem64[stack + frame.raa + RAA_SCOPE] = t0
            t0 = mem64[src + kyogre.AS_LHS]
            mem64[stack + frame.raa + RAA_LHS] = t0
            t0 = mem64[src + kyogre.AS_OP]
            mem64[stack + frame.raa + RAA_OP] = t0
            t0 = mem64[src + kyogre.AS_RHS]
            mem64[stack + frame.raa + RAA_RHS] = t0
            t0 = mem64[src + kyogre.AS_LINE]
            mem64[stack + frame.raa + RAA_LINE] = t0
            t0 = mem64[src + kyogre.AS_FILE]
            mem64[stack + frame.raa + RAA_FILE] = t0
            t0 = 0
            mem64[stack + frame.raa + RAA_NO_DOLLAR] = t0
            addr_stack @a0, frame.raa
            invoke record_assert

            t0 = mem64[src + kyogre.AS_STMT]
            if t0 >=s 0 then
                t0 += base_cnt
            end
            mem64[stack + frame.al_val] = t0
            a0 = mem64[state + kyogre.ST_ACT_REG]
            if a0 >=s 0 then
                invoke core.reg_ptr
                t1 = mem64[r0 + kyogre.RG_ASRT_LEN]
                t1 -= 1
                t1 <<= 6
                a1 = mem64[r0 + kyogre.RG_ASSERTS]
                a1 += t1
                t0 = mem64[stack + frame.al_val]
                mem64[a1 + kyogre.AS_STMT] = t0
            else
                t1 = mem64[state + kyogre.ST_ASSERT_LEN]
                t1 -= 1
                t1 <<= 6
                a1 = mem64[state + kyogre.ST_ASSERTS]
                a1 += t1
                t0 = mem64[stack + frame.al_val]
                mem64[a1 + kyogre.AS_STMT] = t0
            end
            idx += 1
            goto .ea_lp
        .ea_done:
            t0 = 0
            mem64[reg + kyogre.RG_ASRT_LEN] = t0

            // Splice r->mcases[0..mcase_len)
            arr = mem64[reg + kyogre.RG_MCASES]
            t0 = mem64[reg + kyogre.RG_MCASE_LEN]
            mem64[stack + frame.cnt_len] = t0
            idx = 0
        .em_lp:
            t0 = mem64[stack + frame.cnt_len]
            if idx >=s t0 then
                goto .em_done
            end
            src = idx
            src <<= 6
            src += arr
            a0 = src
            invoke core_emit.record_match_case

            t0 = mem64[src + kyogre.MC_STMT_IDX]
            t0 += base_cnt
            mem64[stack + frame.al_val] = t0
            a0 = mem64[state + kyogre.ST_ACT_REG]
            if a0 >=s 0 then
                invoke core.reg_ptr
                t1 = mem64[r0 + kyogre.RG_MCASE_LEN]
                t1 -= 1
                t1 <<= 6
                a1 = mem64[r0 + kyogre.RG_MCASES]
                a1 += t1
                t0 = mem64[stack + frame.al_val]
                mem64[a1 + kyogre.MC_STMT_IDX] = t0
            else
                t1 = mem64[state + kyogre.ST_MCASE_LEN]
                t1 -= 1
                t1 <<= 6
                a1 = mem64[state + kyogre.ST_MCASES]
                a1 += t1
                t0 = mem64[stack + frame.al_val]
                mem64[a1 + kyogre.MC_STMT_IDX] = t0
            end
            idx += 1
            goto .em_lp
        .em_done:
            t0 = 0
            mem64[reg + kyogre.RG_MCASE_LEN] = t0

            // Splice r->marms[0..marm_len) with +base_cnt rebasing
            arr = mem64[reg + kyogre.RG_MARMS]
            t0 = mem64[reg + kyogre.RG_MARM_LEN]
            mem64[stack + frame.cnt_len] = t0
            if arr == 0 then
                goto .em_marm_done
            end
            if t0 == 0 then
                goto .em_marm_done
            end
            idx = 0
        .em_marm_lp:
            t0 = mem64[stack + frame.cnt_len]
            if idx >=s t0 then
                goto .em_marm_done
            end
            src = idx
            src <<= 6
            src += arr
            a0 = mem64[state + kyogre.ST_ACT_REG]
            if a0 >=s 0 then
                invoke core.reg_ptr
                mem64[stack + frame.dst_st] = r0
                t0 = mem64[r0 + kyogre.RG_MARMS]
                if t0 == 0 then
                    movi @a0, 1024 * kyogre.MAM_SIZE
                    invoke sys.alloc
                    t1 = mem64[stack + frame.dst_st]
                    mem64[t1 + kyogre.RG_MARMS] = r0
                    t0 = r0
                end
                t1 = mem64[stack + frame.dst_st]
                a1 = mem64[t1 + kyogre.RG_MARM_LEN]
                if a1 >=s 1024 then
                    goto .em_marm_nx
                end
                a2 = a1
                a2 += 1
                mem64[t1 + kyogre.RG_MARM_LEN] = a2
            else
                t0 = mem64[state + kyogre.ST_MARMS]
                if t0 == 0 then
                    movi @a0, 1024 * kyogre.MAM_SIZE
                    invoke sys.alloc
                    mem64[state + kyogre.ST_MARMS] = r0
                    t0 = r0
                end
                a1 = mem64[state + kyogre.ST_MARM_LEN]
                if a1 >=s 1024 then
                    goto .em_marm_nx
                end
                a2 = a1
                a2 += 1
                mem64[state + kyogre.ST_MARM_LEN] = a2
            end
            a1 <<= 6
            t0 += a1
            t1 = mem64[src + kyogre.MAM_FILE]
            mem64[t0 + kyogre.MAM_FILE] = t1
            t1 = mem64[src + kyogre.MAM_LINE]
            mem64[t0 + kyogre.MAM_LINE] = t1
            t1 = mem64[src + kyogre.MAM_CMP_START]
            t1 += base_cnt
            mem64[t0 + kyogre.MAM_CMP_START] = t1
            t1 = mem64[src + kyogre.MAM_BODY_START]
            t1 += base_cnt
            mem64[t0 + kyogre.MAM_BODY_START] = t1
            t1 = mem64[src + kyogre.MAM_BODY_END]
            t1 += base_cnt
            mem64[t0 + kyogre.MAM_BODY_END] = t1
            t1 = mem64[src + kyogre.MAM_HAS_EXIT]
            mem64[t0 + kyogre.MAM_HAS_EXIT] = t1
            a2 = mem64[src + kyogre.MAM_EXIT_IDX]
            if t1 ~= 0 then
                a2 += base_cnt
            end
            mem64[t0 + kyogre.MAM_EXIT_IDX] = a2
            t1 = mem64[src + kyogre.MAM_MOD]
            mem64[t0 + kyogre.MAM_MOD] = t1
        .em_marm_nx:
            idx += 1
            goto .em_marm_lp
        .em_marm_done:
            t0 = 0
            mem64[reg + kyogre.RG_MARM_LEN] = t0
        end
        ret
    end

align 4
// parse_reserve_type(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=mod) -> (ret0=size, arg1=align, arg2=ok)
parse_reserve_type:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let toks @ abi.s0
        let ntoks @ abi.s1
        let pos_p @ abi.s2
        let elem_sz @ abi.s3
        let elem_al @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, mod_idx: u64, tname: u64, tmod: u64), align 16
            toks = a0
            ntoks = a1
            pos_p = a2
            mem64[stack + frame.file] = a3
            mem64[stack + frame.mod_idx] = a4

            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .prt_fail
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .prt_fail
            end
            t1 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.tname] = t1
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0

            a0 = t1
            a1 = 64
            invoke lookup_prim_type
            if r0 ~= 0 then
                elem_sz = r0
                elem_al = r0
                goto .prt_array
            end

            t0 = mem64[stack + frame.mod_idx]
            mem64[stack + frame.tmod] = t0
            t0 = mem64[pos_p]
            t1 = t0
            t1 += 1
            if t1 <s ntoks then
                a0 = toks
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_DOT then
                    t0 = mem64[pos_p]
                    t0 += 1
                    a0 = toks
                    a1 = t0
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 ~= kyogre.TOK_IDENT then
                        goto .prt_fail
                    end
                    t1 = mem64[r0 + kyogre.TK_TEXT]
                    a0 = mem64[stack + frame.mod_idx]
                    a1 = mem64[stack + frame.tname]
                    mem64[stack + frame.tname] = t1
                    invoke core.find_mod_in_scope
                    mem64[stack + frame.tmod] = r0
                    t0 = mem64[pos_p]
                    t0 += 2
                    mem64[pos_p] = t0
                end
            end

            a0 = mem64[stack + frame.tname]
            addr.near @a1, .prt_s_size
            invoke sys.str_join_dot
            a1 = r0
            a0 = mem64[stack + frame.tmod]
            invoke core.find_ordinary_sym
            if r0 <s 0 then
                goto .prt_fail
            end
            a0 := r0
            invoke core.sym_ptr
            t0 = mem64[r0 + kyogre.SM_KIND]
            if t0 ~= kyogre.SYM_CONST then
                goto .prt_fail
            end
            a0 = mem64[r0 + kyogre.SM_ADDR]
            invoke expr.eval
            if a3 == 0 then
                goto .prt_fail
            end
            elem_sz = r0
            elem_al = 8

        .prt_array:
            t0 = 1
            t1 = mem64[pos_p]
            if t1 <s ntoks then
                a0 = toks
                a1 = t1
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_LBRACKET then
                    t0 = mem64[pos_p]
                    t0 += 1
                    mem64[pos_p] = t0
                    a0 = toks
                    a1 = ntoks
                    a2 = pos_p
                    a3 = mem64[stack + frame.file]
                    invoke expr.parse
                    if r0 == 0 then
                        goto .prt_fail
                    end
                    a0 := r0
                    a1 = mem64[stack + frame.mod_idx]
                    a2 = 0
                    invoke core.eval_layout_int
                    if a2 == 0 then
                        goto .prt_fail
                    end
                    if a1 ~= 0 then
                        goto .prt_fail
                    end
                    if r0 == 0 then
                        goto .prt_fail
                    end
                    mem64[stack + frame.tname] = r0     // reuse tname slot for arr_cnt
                    t1 = mem64[pos_p]
                    a0 = toks
                    a1 = t1
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 ~= kyogre.TOK_RBRACKET then
                        goto .prt_fail
                    end
                    t0 = mem64[pos_p]
                    t0 += 1
                    mem64[pos_p] = t0
                    t0 = mem64[stack + frame.tname]
                else
                    t0 = 1
                end
            end

            r0 = elem_sz
            r0 *= t0
            a1 = elem_al
            a2 = 1
            goto .prt_ret
        .prt_fail:
            r0 = 0
            a1 = 1
            a2 = 0
        .prt_ret:
        end
        ret
    end
.prt_s_size: byte "SIZE", 0

align 4
// bind_region_params(arg0=BindRegionParamsArgs*) -> ret0=ok(1/0)
bind_region_params:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let args @ abi.s0
        let pos_p @ abi.s1
        let pname @ abi.s2
        let arg_ex @ abi.s3
        let params @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(plen: u64, idx: u64), align 16
            args = a0
            pos_p = mem64[args + BRPA_POS_PTR]
            t0 = mem64[pos_p]
            t1 = mem64[args + BRPA_NTOKS]
            if t0 >=s t1 then
                goto .brp_no_args
            end
            a0 = mem64[args + BRPA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_LPAREN then
                goto .brp_no_args
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0

        .brp_loop:
            t0 = mem64[pos_p]
            t1 = mem64[args + BRPA_NTOKS]
            if t0 >=s t1 then
                goto .brp_err
            end
            a0 = mem64[args + BRPA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_RPAREN then
                t0 = mem64[pos_p]
                t0 += 1
                mem64[pos_p] = t0
                goto .brp_no_args
            end
            if t1 ~= kyogre.TOK_IDENT then
                goto .brp_err
            end
            pname = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = mem64[args + BRPA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_EQ then
                goto .brp_err
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = mem64[args + BRPA_TOKS]
            a1 = mem64[args + BRPA_NTOKS]
            a2 = pos_p
            a3 = mem64[args + BRPA_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .brp_err
            end
            arg_ex = r0

            a0 = mem64[args + BRPA_RID]
            invoke core.reg_ptr
            params = mem64[r0 + kyogre.RG_PARAMS]
            t0 = mem64[r0 + kyogre.RG_PARAM_LEN]
            mem64[stack + frame.plen] = t0
            t0 = 0
            mem64[stack + frame.idx] = t0
        .brp_find:
            t0 = mem64[stack + frame.idx]
            t1 = mem64[stack + frame.plen]
            if t0 >=s t1 then
                goto .brp_err
            end
            t1 = kyogre.RP_SIZE
            t0 *= t1
            t0 += params
            a0 = mem64[t0 + kyogre.RP_NAME]
            a1 = pname
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.idx]
                t1 = kyogre.RP_SIZE
                t0 *= t1
                t0 += params
                t1 = mem64[t0 + kyogre.RP_ARG]
                if t1 ~= 0 then
                    goto .brp_err
                end
                mem64[t0 + kyogre.RP_ARG] = arg_ex
                t1 = mem64[args + BRPA_MOD]
                mem64[t0 + kyogre.RP_ARG_MOD] = t1
                t1 = mem64[args + BRPA_SCOPE]
                mem64[t0 + kyogre.RP_ARG_SCOPE] = t1
                t1 = mem64[state + kyogre.ST_ACT_REG]
                mem64[t0 + kyogre.RP_ARG_REGION] = t1
                goto .brp_next
            end
            t0 = mem64[stack + frame.idx]
            t0 += 1
            mem64[stack + frame.idx] = t0
            goto .brp_find

        .brp_next:
            t0 = mem64[pos_p]
            t1 = mem64[args + BRPA_NTOKS]
            if t0 >=s t1 then
                goto .brp_err
            end
            a0 = mem64[args + BRPA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_RPAREN then
                goto .brp_loop
            end
            if t1 ~= kyogre.TOK_COMMA then
                goto .brp_err
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            goto .brp_loop

        .brp_no_args:
            a0 = mem64[args + BRPA_RID]
            invoke core.reg_ptr
            params = mem64[r0 + kyogre.RG_PARAMS]
            t1 = mem64[r0 + kyogre.RG_PARAM_LEN]
            t0 = 0
            while t0 <s t1 do
                a2 = kyogre.RP_SIZE
                a3 = t0
                a3 *= a2
                a3 += params
                a0 = mem64[a3 + kyogre.RP_ARG]
                if a0 == 0 then
                    a0 = mem64[a3 + kyogre.RP_DEFAULT]
                    if a0 == 0 then
                        goto .brp_err
                    end
                end
                t0 += 1
            end
            r0 = 1
            goto .brp_ret

        .brp_err:
            a0 = mem64[args + BRPA_FILE]
            a1 = 1
            addr.near @a2, .m_brp
            invoke sys.diag_err
            r0 = 0
        .brp_ret:
        end
        ret
    end
.m_brp: byte "invalid or incomplete region emit arguments", 0

align 4
// parse_region_params(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file) -> (ret0=params, ret1=count)
parse_region_params:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let t0 @ abi.t0
        let t1 @ abi.t1
        let toks @ abi.s0
        let ntoks @ abi.s1
        let pos_p @ abi.s2
        let params @ abi.s3
        let cnt @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, pname: u64, dup_i: u64), align 16
            toks = a0
            ntoks = a1
            pos_p = a2
            mem64[stack + frame.file] = a3

            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                r0 = 0
                r1 = 0
                goto .prp_ret
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_LPAREN then
                r0 = 0
                r1 = 0
                goto .prp_ret
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = 14336
            invoke sys.alloc
            params = r0
            cnt = 0

        .prp_loop:
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .prp_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_RPAREN then
                t0 = mem64[pos_p]
                t0 += 1
                mem64[pos_p] = t0
                r0 = params
                r1 = cnt
                goto .prp_ret
            end
            if t1 ~= kyogre.TOK_IDENT then
                goto .prp_err
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.pname] = t0
            if cnt >=s 256 then
                goto .prp_err
            end

            t0 = 0
            mem64[stack + frame.dup_i] = t0
        .prp_dup_lp:
            t0 = mem64[stack + frame.dup_i]
            if t0 >=s cnt then
                goto .prp_dup_done
            end
            t1 = kyogre.RP_SIZE
            t0 *= t1
            t0 += params
            a0 = mem64[t0 + kyogre.RP_NAME]
            a1 = mem64[stack + frame.pname]
            invoke sys.streq
            if r0 ~= 0 then
                goto .prp_err
            end
            t0 = mem64[stack + frame.dup_i]
            t0 += 1
            mem64[stack + frame.dup_i] = t0
            goto .prp_dup_lp
        .prp_dup_done:
            t1 = kyogre.RP_SIZE
            t0 = cnt
            t0 *= t1
            t0 += params
            t1 = mem64[stack + frame.pname]
            mem64[t0 + kyogre.RP_NAME] = t1
            t1 = 0
            mem64[t0 + kyogre.RP_DEFAULT] = t1
            mem64[t0 + kyogre.RP_ARG] = t1
            mem64[t0 + kyogre.RP_EVAL] = t1
            t1 = -1
            mem64[t0 + kyogre.RP_ARG_MOD] = t1
            mem64[t0 + kyogre.RP_ARG_SCOPE] = t1
            mem64[t0 + kyogre.RP_ARG_REGION] = t1

            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            if t0 >=s ntoks then
                goto .prp_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_EQ then
                t0 = mem64[pos_p]
                t0 += 1
                mem64[pos_p] = t0
                a0 = toks
                a1 = ntoks
                a2 = pos_p
                a3 = mem64[stack + frame.file]
                invoke expr.parse
                if r0 == 0 then
                    goto .prp_err
                end
                t1 = kyogre.RP_SIZE
                t0 = cnt
                t0 *= t1
                t0 += params
                mem64[t0 + kyogre.RP_DEFAULT] = r0
            end

            cnt += 1
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .prp_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_RPAREN then
                goto .prp_loop
            end
            if t1 ~= kyogre.TOK_COMMA then
                goto .prp_err
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            goto .prp_loop

        .prp_err:
            a0 = mem64[stack + frame.file]
            a1 = 1
            addr.near @a2, .m_prp
            invoke sys.diag_err
            r0 = 0
            r1 = 0
        .prp_ret:
        end
        ret
    end
.m_prp: byte "invalid parameter list in 'region'", 0

align 4
// ---- Region Attributes (align=N, requires=feat1+feat2, alloc/write/exec/nobits, address=expr) ----
// parse_region_attrs(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=mod_idx, arg5=cur_scope)
//   -> (ret0=ok, arg1=reqs_mask, arg2=align_val, arg3=has_attrs, arg4=elf_attrs, arg5=addr_expr)
parse_region_attrs:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let toks @ abi.s0
        let ntoks @ abi.s1
        let pos_p @ abi.s2
        let reqs @ abi.s3
        let al_val @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct r0, a3
        assert_distinct r0, a4
        assert_distinct r0, a5
        assert_distinct a1, a2
        assert_distinct a1, a3
        assert_distinct a1, a4
        assert_distinct a1, a5
        assert_distinct a2, a3
        assert_distinct a2, a4
        assert_distinct a2, a5
        assert_distinct a3, a4
        assert_distinct a3, a5
        assert_distinct a4, a5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, mod_idx: u64, scope: u64, has_attrs: u64, elf_attrs: u64, addr_ex: u64, attr_s: u64, attr_ln: u64), align 16
            toks = a0
            ntoks = a1
            pos_p = a2
            mem64[stack + frame.file] = a3
            mem64[stack + frame.mod_idx] = a4
            mem64[stack + frame.scope] = a5
            reqs = 0
            al_val = 1
            t0 = 0
            mem64[stack + frame.has_attrs] = t0
            mem64[stack + frame.elf_attrs] = t0
            mem64[stack + frame.addr_ex] = t0

        .pra_loop:
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .pra_ok
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COMMA then
                goto .pra_ok
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            if t0 >=s ntoks then
                goto .pra_err_attr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .pra_err_attr
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.attr_s] = t0
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.attr_ln] = t1
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            t0 = 1
            mem64[stack + frame.has_attrs] = t0

            // Check 'requires'
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, .ka_requires
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .pra_requires
            end

            // Check 'align'
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, .ka_align
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .pra_align
            end

            // Check 'address'
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, .ka_address
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .pra_address
            end

            // Check ELF attributes (alloc/write/exec/nobits)
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, .ka_alloc
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t1 = kyogre.REG_ATTR_ALLOC
                goto .pra_elf_bit
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, .ka_write
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t1 = kyogre.REG_ATTR_WRITE
                goto .pra_elf_bit
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, .ka_exec
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t1 = kyogre.REG_ATTR_EXEC
                goto .pra_elf_bit
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, .ka_nobits
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.elf_attrs]
                t0 |= kyogre.REG_ATTR_NOBITS
                mem64[stack + frame.elf_attrs] = t0
                goto .pra_loop
            end
            goto .pra_err_attr

        .pra_elf_bit:
            t0 = mem64[state + kyogre.ST_OUT_FMT]
            if t0 ~= kyogre.FMT_ELF64_OBJ then
                a0 = mem64[stack + frame.file]
                a1 = mem64[stack + frame.attr_ln]
                addr.near @a2, .m_ra_elf
                invoke sys.diag_err
                goto .pra_fail
            end
            t0 = mem64[stack + frame.elf_attrs]
            t0 |= t1
            mem64[stack + frame.elf_attrs] = t0
            goto .pra_loop

        .pra_requires:
            t0 = mem64[stack + frame.elf_attrs]
            t0 |= kyogre.REG_ATTR_HAS_REQUIRES
            mem64[stack + frame.elf_attrs] = t0
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .pra_err_req
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_EQ then
                goto .pra_err_req
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0

        .pra_req_item:
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .pra_err_req
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .pra_err_req
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.attr_s] = t0
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.attr_ln] = t1
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0

            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, kf_asimd
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 ~= kyogre.ARCH_AARCH64 then
                    goto .pra_err_arch
                end
                reqs |= kyogre.CPU_FEAT_ASIMD
                goto .pra_req_more
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, kf_sse2
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 ~= kyogre.ARCH_X86 then
                    goto .pra_err_arch
                end
                reqs |= kyogre.CPU_FEAT_SSE2
                goto .pra_req_more
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, kf_sse41
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 ~= kyogre.ARCH_X86 then
                    goto .pra_err_arch
                end
                reqs |= kyogre.CPU_FEAT_SSE41
                goto .pra_req_more
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, kf_avx
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 ~= kyogre.ARCH_X86 then
                    goto .pra_err_arch
                end
                reqs |= kyogre.CPU_FEAT_AVX
                goto .pra_req_more
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, kf_avx2
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 ~= kyogre.ARCH_X86 then
                    goto .pra_err_arch
                end
                reqs |= kyogre.CPU_FEAT_AVX2
                goto .pra_req_more
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, kf_fma3
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 ~= kyogre.ARCH_X86 then
                    goto .pra_err_arch
                end
                reqs |= kyogre.CPU_FEAT_FMA3
                goto .pra_req_more
            end
            a0 = mem64[stack + frame.attr_s]
            addr.near @a1, kf_shani
            invoke sys.strcaseeq
            if r0 == 0 then
                a0 = mem64[stack + frame.file]
                a1 = mem64[stack + frame.attr_ln]
                addr.near @a2, .m_ra_feat
                invoke sys.diag_err
                goto .pra_fail
            end
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_X86 then
                goto .pra_err_arch
            end
            reqs |= kyogre.CPU_FEAT_SHANI

        .pra_req_more:
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .pra_loop
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_PLUS then
                goto .pra_loop
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            goto .pra_req_item

        .pra_align:
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .pra_err_align
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_EQ then
                goto .pra_err_align
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = toks
            a1 = ntoks
            a2 = pos_p
            a3 = mem64[stack + frame.file]
            invoke expr.parse
            if r0 == 0 then
                goto .pra_fail
            end
            a0 := r0
            a1 = mem64[stack + frame.mod_idx]
            a2 = mem64[stack + frame.scope]
            invoke core.eval_layout_int
            if a2 == 0 then
                goto .pra_fail
            end
            if a1 ~= 0 then
                goto .pra_err_align
            end
            if r0 == 0 then
                goto .pra_err_align
            end
            t0 = r0
            t0 -= 1
            t1 = r0
            t1 &= t0
            if t1 ~= 0 then
                goto .pra_err_align
            end
            al_val = r0
            goto .pra_loop

        .pra_address:
            t0 = mem64[state + kyogre.ST_OUT_FMT]
            if t0 == kyogre.FMT_ELF64_OBJ then
                a0 = mem64[stack + frame.file]
                a1 = 1
                addr.near @a2, .m_ra_addr_obj
                invoke sys.diag_err
                goto .pra_fail
            end
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .pra_err_attr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_EQ then
                goto .pra_err_attr
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            a0 = toks
            a1 = ntoks
            a2 = pos_p
            a3 = mem64[stack + frame.file]
            invoke expr.parse
            if r0 == 0 then
                goto .pra_fail
            end
            mem64[stack + frame.addr_ex] = r0
            t0 = mem64[stack + frame.elf_attrs]
            t0 |= kyogre.REG_ATTR_ADDRESS
            mem64[stack + frame.elf_attrs] = t0
            goto .pra_loop

        .pra_ok:
            r0 = 1
            a1 = reqs
            a2 = al_val
            a3 = mem64[stack + frame.has_attrs]
            a4 = mem64[stack + frame.elf_attrs]
            a5 = mem64[stack + frame.addr_ex]
            goto .pra_ret

        .pra_err_arch:
            a0 = mem64[stack + frame.file]
            a1 = mem64[stack + frame.attr_ln]
            addr.near @a2, .m_ra_arch
            invoke sys.diag_err
            goto .pra_fail
        .pra_err_req:
            a0 = mem64[stack + frame.file]
            a1 = 1
            addr.near @a2, .m_ra_feat
            invoke sys.diag_err
            goto .pra_fail
        .pra_err_align:
            a0 = mem64[stack + frame.file]
            a1 = 1
            addr.near @a2, .m_ra_align
            invoke sys.diag_err
            goto .pra_fail
        .pra_err_attr:
            a0 = mem64[stack + frame.file]
            a1 = 1
            addr.near @a2, .m_ra_attr
            invoke sys.diag_err
        .pra_fail:
            r0 = 0
            a1 = 0
            a2 = 1
            a3 = 0
            a4 = 0
            a5 = 0
        .pra_ret:
        end
        ret
    end

.ka_requires: byte "requires", 0
.ka_align:    byte "align", 0
.ka_address:  byte "address", 0
.ka_alloc:    byte "alloc", 0
.ka_write:    byte "write", 0
.ka_exec:     byte "exec", 0
.ka_nobits:   byte "nobits", 0
.m_ra_elf:    byte "region attributes (alloc/write/exec) cannot be represented in flat-binary output", 0
.m_ra_arch:   byte "CPU feature in 'requires=' is not valid for target architecture", 0
.m_ra_feat:   byte "unknown or invalid CPU feature in 'requires='", 0
.m_ra_align:  byte "'region' align must be a positive power of two", 0
.m_ra_addr_obj: byte "address regions are for raw address spaces; use a 'nobits' region for elf64-obj", 0
.m_ra_attr:   byte "unknown region attribute", 0
kf_asimd:     byte "asimd", 0
kf_sse2:      byte "sse2", 0
kf_sse41:     byte "sse41", 0
kf_avx:       byte "avx", 0
kf_avx2:      byte "avx2", 0
kf_fma3:      byte "fma3", 0
kf_shani:     byte "shani", 0
