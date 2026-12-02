// Minimal WP11 core_decl mock
DBA_MOD     = 0
DBA_SCOPE   = 8
DBA_BITS    = 16
DBA_TOKS    = 24
DBA_NTOKS   = 32
DBA_POS_PTR = 40
DBA_FILE    = 48
DBA_KW_LINE = 56
DBA_SIZE    = 64

RAA_MOD       = 0
RAA_SCOPE     = 8
RAA_LHS       = 16
RAA_OP        = 24
RAA_RHS       = 32
RAA_LINE      = 40
RAA_FILE      = 48
RAA_NO_DOLLAR = 56
RAA_SIZE      = 64

BRPA_TOKS    = 0
BRPA_NTOKS   = 8
BRPA_POS_PTR = 16
BRPA_FILE    = 24
BRPA_RID     = 32
BRPA_MOD     = 40
BRPA_SCOPE   = 48
BRPA_SIZE    = 56

find_cli_define:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        frame save abi.lr, align 16
            addr.near @a1, _cd_cli
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 77
                a1 = 0
                a2 = 1
            else
                r0 = 0
                a1 = 0
                a2 = 0
            end
        end
        ret
    end
_cd_cli: byte "CLI_X", 0
align 4

is_end_closed_opener:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

eval_arch_cond:
eval_abi_cond:
eval_gpu_cond:
eval_const_cond:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        // Advance past 1 token and return 1
        t0 = mem64[a2]
        if t0 <s a1 then
            t0 += 1
            mem64[a2] = t0
        end
        r0 = 1
        ret
    end

resolve_inc_path:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        r0 = a1
        r1 = a1
        ret
    end

parse_reserve_type:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        t0 = mem64[a2]
        if t0 <s a1 then
            t0 += 1
            mem64[a2] = t0
        end
        r0 = 8
        a1 = 8
        a2 = 1
        ret
    end

parse_region_params:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end

parse_region_attrs:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        r0 = 1
        a1 = 0
        a2 = 0
        a3 = 0
        a4 = 0
        a5 = 0
        ret
    end

find_or_create_region:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

find_region:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

bind_region_params:
    do portable
        let r0 @ abi.ret0
        r0 = 1
        ret
    end

emit_region_into_current:
record_assert:
parse_struct_decl:
parse_enum_decl:
    do portable
        ret
    end

is_cmp_op:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
