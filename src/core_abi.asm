// Kyogre Assembler Core — Contracts, ABI Register Roles/Constants & PE32+ dll_import

// ============================================================================
// Parameter Records (>6-arg internal routines) & Pin Record Layout
// ============================================================================

// parse_contract_reg_list(args: ContractRegListArgs*) -> flags_seen
CRLA_ALLOW_FLAGS = 0
CRLA_TOKS        = 8
CRLA_NTOKS       = 16
CRLA_POS_PTR     = 24
CRLA_FILE        = 32
CRLA_LINE        = 40
CRLA_GP_PTR      = 48
CRLA_VEC_PTR     = 56
CRLA_SIZE        = 64

// parse_contract_decl(args: ContractDeclArgs*)
CDA_MOD          = 0
CDA_SCOPE        = 8
CDA_TOKS         = 16
CDA_NTOKS        = 24
CDA_POS_PTR      = 32
CDA_FILE         = 40
CDA_LINE         = 48
CDA_SIZE         = 56

// parse_dll_import(args: DllImportArgs*)
DIA_MOD          = 0
DIA_SCOPE        = 8
DIA_BITS         = 16
DIA_TOKS         = 24
DIA_NTOKS        = 32
DIA_POS_PTR      = 40
DIA_FILE         = 48
DIA_KW_LINE      = 56
DIA_SIZE         = 64

PIN_NAME = 0
PIN_REGS = 8        // 6 x u64 indexed by (abi - 1) * 8, -1 if unmapped
PIN_LINE = 56
PIN_SIZE = 64
MAX_PINS = 32

// ============================================================================
// Contracts (self-contained routines; full 17/17 proven in wp9_abi_portable.asm)
// ============================================================================

contract abi_lookup_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract gpu_lookup_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract abi_resolve_role
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract abi_resolve_role_for
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract abi_canon_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract abi_phys_reg_name
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract pin_buf_app
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract pin_find
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract pin_find_by_reg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract pin_active_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end

if_arch aarch64
    contract err_pin_unmapped
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract err_pin_unmapped_for
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end

    contract err_pin_reserved
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract err_pin_reserved_for
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 544
        stack_net 0
    end

    contract err_pin_alias_conflict
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end

    contract parse_contract_reg_list
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract parse_contract_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract parse_dll_import
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 2048
        stack_net 0
    end

    contract parse_pin_decl
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
elseif_arch x86
    contract err_pin_unmapped
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract err_pin_unmapped_for
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end

    contract err_pin_reserved
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract err_pin_reserved_for
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 544
        stack_net 0
    end

    contract err_pin_alias_conflict
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end

    contract parse_contract_reg_list
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract parse_contract_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract parse_dll_import
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 2048
        stack_net 0
    end

    contract parse_pin_decl
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
end

contract parse_contract_reg_num
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

// ============================================================================
// Machine-Checkable Contract Declaration Parser (0-byte advisory directive)
// ============================================================================

align 4
// parse_contract_reg_num(arg0=name) -> (ret0=ok(1/0), arg1=reg_num, arg2=is_vec(1/0))
parse_contract_reg_num:
    do portable
        let name @ abi.arg0
        let ok @ abi.ret0
        let rnum_in @ abi.ret1
        let out_num @ abi.arg1
        let out_vec @ abi.arg2
        let arch @ abi.t0
        let rcls @ abi.t1
        assert_distinct ok, out_num
        assert_distinct ok, out_vec
        assert_distinct out_num, out_vec

        frame save abi.lr, align 16
            arch = mem64[state + kyogre.ST_ARCH]
            if arch == kyogre.ARCH_AARCH64 then
                invoke a64_enc.parse_reg
                rcls = ok
                out_num := rnum_in
                if rcls == a64_enc.RCLS_X then
                    if out_num <s 31 then
                        ok = 1
                        out_vec = 0
                        goto .pcr_ret
                    end
                    goto .pcr_fail
                end
                if rcls == a64_enc.RCLS_W then
                    if out_num <s 31 then
                        ok = 1
                        out_vec = 0
                        goto .pcr_ret
                    end
                    goto .pcr_fail
                end
                if rcls >=s a64_enc.RCLS_B then
                    if rcls <=s a64_enc.RCLS_V then
                        if out_num <s 32 then
                            ok = 1
                            out_vec = 1
                            goto .pcr_ret
                        end
                    end
                end
                goto .pcr_fail
            end

            invoke x86_enc.parse_reg
            rcls = ok
            out_num := rnum_in
            if rcls == x86_enc.XR_GP8 then
                goto .pcr_x_gp
            end
            if rcls == x86_enc.XR_GP16 then
                goto .pcr_x_gp
            end
            if rcls == x86_enc.XR_GP32 then
                goto .pcr_x_gp
            end
            if rcls == x86_enc.XR_GP64 then
                goto .pcr_x_gp
            end
            if rcls == x86_enc.XR_XMM then
                goto .pcr_x_vec
            end
            if rcls ~= x86_enc.XR_YMM then
                goto .pcr_fail
            end
        .pcr_x_vec:
            if out_num >=s 16 then
                goto .pcr_fail
            end
            ok = 1
            out_vec = 1
            goto .pcr_ret
        .pcr_x_gp:
            if out_num >=s 16 then
                goto .pcr_fail
            end
            ok = 1
            out_vec = 0
            goto .pcr_ret
        .pcr_fail:
            ok = 0
            out_num = 0
            out_vec = 0
        .pcr_ret:
        end
        ret
    end

align 4
// parse_contract_reg_list(arg0=ContractRegListArgs*) -> ret0=flags_seen(0/1)
parse_contract_reg_list:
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
        let toks @ abi.s1
        let pos_ptr @ abi.s2
        let flags_seen @ abi.s3
        let tok_txt @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct r0, a3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r0_num: u64, v0_flg: u64), align 16
            args = a0
            toks = mem64[args + CRLA_TOKS]
            pos_ptr = mem64[args + CRLA_POS_PTR]
            flags_seen = 0

            // Check initial token / 'none'
            t0 = mem64[pos_ptr]
            t1 = mem64[args + CRLA_NTOKS]
            if t0 >=s t1 then
                goto .pcrl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .pcrl_err
            end
            tok_txt = mem64[r0 + kyogre.TK_TEXT]
            a0 = tok_txt
            addr.near @a1, pc_none
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[pos_ptr]
                t0 += 1
                mem64[pos_ptr] = t0
                goto .pcrl_ret
            end

        .pcrl_loop:
            t0 = mem64[pos_ptr]
            t1 = mem64[args + CRLA_NTOKS]
            if t0 >=s t1 then
                goto .pcrl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .pcrl_err
            end
            tok_txt = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            t0 = mem64[args + CRLA_ALLOW_FLAGS]
            if t0 ~= 0 then
                a0 = tok_txt
                addr.near @a1, pc_flags
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    flags_seen = 1
                    goto .pcrl_comma
                end
            end

            // Check abi.<role>
            a0 = tok_txt
            addr.near @a1, pc_abi_ns
            invoke sys.streq
            if r0 == 0 then
                goto .pcrl_phys
            end
            t0 = mem64[pos_ptr]
            t1 = t0
            t1 += 1
            a4 = mem64[args + CRLA_NTOKS]
            if t1 >=s a4 then
                goto .pcrl_phys
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_DOT then
                goto .pcrl_phys
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .pcrl_err
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[pos_ptr]
            t0 += 2
            mem64[pos_ptr] = t0
            invoke abi_resolve_role
            if r0 == 0 then
                goto .pcrl_err
            end
            if r0 == 4 then
                // abi.lr no-op on x86-64
                goto .pcrl_comma
            end
            if r0 == 3 then
                // mask: a1=gp_mask, a2=vec_mask, a3=flags_bit
                t0 = mem64[args + CRLA_GP_PTR]
                t1 = mem64[t0]
                t1 |= a1
                mem64[t0] = t1
                t0 = mem64[args + CRLA_VEC_PTR]
                t1 = mem64[t0]
                t1 |= a2
                mem64[t0] = t1
                if a3 ~= 0 then
                    t0 = mem64[args + CRLA_ALLOW_FLAGS]
                    if t0 ~= 0 then
                        flags_seen = 1
                    end
                end
                goto .pcrl_comma
            end
            // Single GP (r0==1) or Vec (r0==2) register in a1
            a3 = a1
            if_arch aarch64
                mov @t0, 1
                lsl @t0, @t0, @a3
            elseif_arch x86
                mov @t0, 1
                shl @t0, cl
            end
            if r0 == 2 then
                a4 = mem64[args + CRLA_VEC_PTR]
            else
                a4 = mem64[args + CRLA_GP_PTR]
            end
            t1 = mem64[a4]
            t1 |= t0
            mem64[a4] = t1
            goto .pcrl_comma

        .pcrl_phys:
            // Check declared pin name first
            a0 = tok_txt
            invoke pin_find
            if r0 ~= 0 then
                a0 := r0
                invoke pin_active_reg
                if r0 <s 0 then
                    a0 = mem64[args + CRLA_FILE]
                    a1 = mem64[args + CRLA_LINE]
                    a2 = tok_txt
                    invoke err_pin_unmapped
                    goto .pcrl_ret
                end
                a3 = r0
                if_arch aarch64
                    mov @t0, 1
                    lsl @t0, @t0, @a3
                elseif_arch x86
                    mov @t0, 1
                    shl @t0, cl
                end
                a4 = mem64[args + CRLA_GP_PTR]
                t1 = mem64[a4]
                t1 |= t0
                mem64[a4] = t1
                goto .pcrl_comma
            end

            // Physical register or register range (r0..r1)
            a0 = tok_txt
            invoke parse_contract_reg_num
            if r0 == 0 then
                goto .pcrl_err
            end
            mem64[stack + frame.r0_num] = a1
            mem64[stack + frame.v0_flg] = a2

            // Check optional range: TOK_DOT + TOK_DOT_IDENT
            t0 = mem64[pos_ptr]
            t1 = t0
            t1 += 1
            a4 = mem64[args + CRLA_NTOKS]
            if t1 >=s a4 then
                goto .pcrl_single
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_DOT then
                goto .pcrl_single
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_DOT_IDENT then
                goto .pcrl_single
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            a0 += 1
            invoke parse_contract_reg_num
            if r0 == 0 then
                goto .pcrl_err
            end
            t0 = mem64[stack + frame.r0_num]
            t1 = mem64[stack + frame.v0_flg]
            if a2 ~= t1 then
                goto .pcrl_err
            end
            if a1 <s t0 then
                goto .pcrl_err
            end
            a4 = mem64[pos_ptr]
            a4 += 2
            mem64[pos_ptr] = a4

            // Set bits r0..r1 (t0..a1)
            if t1 ~= 0 then
                a4 = mem64[args + CRLA_VEC_PTR]
            else
                a4 = mem64[args + CRLA_GP_PTR]
            end
            a5 = mem64[a4]
            a3 = t0
            while a3 <=s a1 do
                if_arch aarch64
                    mov @t0, 1
                    lsl @t0, @t0, @a3
                elseif_arch x86
                    mov @t0, 1
                    shl @t0, cl
                end
                a5 |= t0
                a3 += 1
            end
            mem64[a4] = a5
            goto .pcrl_comma

        .pcrl_single:
            a3 = mem64[stack + frame.r0_num]
            t1 = mem64[stack + frame.v0_flg]
            if_arch aarch64
                mov @t0, 1
                lsl @t0, @t0, @a3
            elseif_arch x86
                mov @t0, 1
                shl @t0, cl
            end
            if t1 ~= 0 then
                a4 = mem64[args + CRLA_VEC_PTR]
            else
                a4 = mem64[args + CRLA_GP_PTR]
            end
            t1 = mem64[a4]
            t1 |= t0
            mem64[a4] = t1

        .pcrl_comma:
            t0 = mem64[pos_ptr]
            t1 = mem64[args + CRLA_NTOKS]
            if t0 >=s t1 then
                goto .pcrl_ret
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COMMA then
                goto .pcrl_ret
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            goto .pcrl_loop

        .pcrl_err:
            a0 = mem64[args + CRLA_FILE]
            a1 = mem64[args + CRLA_LINE]
            addr.near @a2, m_pc_reg
            invoke sys.diag_err
        .pcrl_ret:
            r0 = flags_seen
        end
        ret
    end

align 4
// parse_contract_decl(arg0=ContractDeclArgs*)
parse_contract_decl:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let args @ abi.s0
        let toks @ abi.s1
        let pos_ptr @ abi.s2
        let cur_tok @ abi.s3
        let ct @ abi.s4
        assert_distinct r0, a2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(decl_line: u64, routine_name: u64, crla: u64[8]), align 16
            args = a0
            toks = mem64[args + CDA_TOKS]
            pos_ptr = mem64[args + CDA_POS_PTR]

            // Expect routine label name
            t0 = mem64[pos_ptr]
            t1 = mem64[args + CDA_NTOKS]
            if t0 >=s t1 then
                goto .pcd_bad_name
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .pcd_bad_name
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.routine_name] = t0
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.decl_line] = t0
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            a0 = toks
            a1 = mem64[args + CDA_NTOKS]
            a2 = pos_ptr
            a3 = mem64[args + CDA_FILE]
            invoke core.expect_eol

            // Allocate ContractDecl slot in ST_CONTRACTS
            t1 = mem64[state + kyogre.ST_CONTRACTS]
            if t1 == 0 then
                movi @a0, 2048 * kyogre.CT_SIZE
                invoke sys.alloc
                t1 = r0
                mem64[state + kyogre.ST_CONTRACTS] = t1
            end
            t0 = mem64[state + kyogre.ST_CONTRACT_LEN]
            if t0 >=s 2048 then
                a0 = toks
                a1 = mem64[args + CDA_NTOKS]
                a2 = pos_ptr
                invoke core.skip_eol
                goto .pcd_ret
            end
            a0 = kyogre.CT_SIZE
            ct = t0
            ct *= a0
            ct += t1
            t0 = mem64[args + CDA_MOD]
            mem64[ct + kyogre.CT_MOD] = t0
            t0 = mem64[stack + frame.routine_name]
            mem64[ct + kyogre.CT_NAME] = t0
            t0 = mem64[args + CDA_FILE]
            mem64[ct + kyogre.CT_FILE] = t0
            t0 = mem64[stack + frame.decl_line]
            mem64[ct + kyogre.CT_LINE] = t0

        .pcd_lp:
            t0 = mem64[pos_ptr]
            t1 = mem64[args + CDA_NTOKS]
            if t0 >=s t1 then
                goto .pcd_eof
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            cur_tok = r0
            t1 = mem64[cur_tok + kyogre.TK_KIND]
            if t1 == 0 then
                goto .pcd_eof
            end
            if t1 == kyogre.TOK_NEWLINE then
                t0 = mem64[pos_ptr]
                t0 += 1
                mem64[pos_ptr] = t0
                goto .pcd_lp
            end
            if t1 ~= kyogre.TOK_IDENT then
                goto .pcd_bad_clause
            end

            // Check 'end'
            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_end
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[pos_ptr]
                t0 += 1
                mem64[pos_ptr] = t0
                a0 = toks
                a1 = mem64[args + CDA_NTOKS]
                a2 = pos_ptr
                a3 = mem64[args + CDA_FILE]
                invoke core.expect_eol
                t0 = mem64[state + kyogre.ST_CONTRACT_LEN]
                t0 += 1
                mem64[state + kyogre.ST_CONTRACT_LEN] = t0
                goto .pcd_ret
            end

            // Advance past clause keyword
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_inputs
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 0
                mem64[stack + frame.crla + CRLA_ALLOW_FLAGS] = t0
                mem64[stack + frame.crla + CRLA_TOKS] = toks
                t0 = mem64[args + CDA_NTOKS]
                mem64[stack + frame.crla + CRLA_NTOKS] = t0
                mem64[stack + frame.crla + CRLA_POS_PTR] = pos_ptr
                t0 = mem64[args + CDA_FILE]
                mem64[stack + frame.crla + CRLA_FILE] = t0
                t0 = mem64[cur_tok + kyogre.TK_LINE]
                mem64[stack + frame.crla + CRLA_LINE] = t0
                t0 = ct
                t0 += kyogre.CT_IN_MASK
                mem64[stack + frame.crla + CRLA_GP_PTR] = t0
                t0 = ct
                t0 += kyogre.CT_IN_VEC
                mem64[stack + frame.crla + CRLA_VEC_PTR] = t0
                addr_stack @a0, frame.crla
                invoke parse_contract_reg_list
                goto .pcd_eol
            end

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_outputs
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 0
                mem64[stack + frame.crla + CRLA_ALLOW_FLAGS] = t0
                mem64[stack + frame.crla + CRLA_TOKS] = toks
                t0 = mem64[args + CDA_NTOKS]
                mem64[stack + frame.crla + CRLA_NTOKS] = t0
                mem64[stack + frame.crla + CRLA_POS_PTR] = pos_ptr
                t0 = mem64[args + CDA_FILE]
                mem64[stack + frame.crla + CRLA_FILE] = t0
                t0 = mem64[cur_tok + kyogre.TK_LINE]
                mem64[stack + frame.crla + CRLA_LINE] = t0
                t0 = ct
                t0 += kyogre.CT_OUT_MASK
                mem64[stack + frame.crla + CRLA_GP_PTR] = t0
                t0 = ct
                t0 += kyogre.CT_OUT_VEC
                mem64[stack + frame.crla + CRLA_VEC_PTR] = t0
                addr_stack @a0, frame.crla
                invoke parse_contract_reg_list
                goto .pcd_eol
            end

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_clobbers
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 1
                mem64[stack + frame.crla + CRLA_ALLOW_FLAGS] = t0
                mem64[stack + frame.crla + CRLA_TOKS] = toks
                t0 = mem64[args + CDA_NTOKS]
                mem64[stack + frame.crla + CRLA_NTOKS] = t0
                mem64[stack + frame.crla + CRLA_POS_PTR] = pos_ptr
                t0 = mem64[args + CDA_FILE]
                mem64[stack + frame.crla + CRLA_FILE] = t0
                t0 = mem64[cur_tok + kyogre.TK_LINE]
                mem64[stack + frame.crla + CRLA_LINE] = t0
                t0 = ct
                t0 += kyogre.CT_CLOB_MASK
                mem64[stack + frame.crla + CRLA_GP_PTR] = t0
                t0 = ct
                t0 += kyogre.CT_CLOB_VEC
                mem64[stack + frame.crla + CRLA_VEC_PTR] = t0
                addr_stack @a0, frame.crla
                invoke parse_contract_reg_list
                if r0 ~= 0 then
                    t0 = mem64[ct + kyogre.CT_FLAGS]
                    t0 |= kyogre.CT_FLG_CLOB_FLAGS
                    mem64[ct + kyogre.CT_FLAGS] = t0
                end
                goto .pcd_eol
            end

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_stack_max
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = toks
                a1 = mem64[args + CDA_NTOKS]
                a2 = pos_ptr
                a3 = mem64[args + CDA_FILE]
                invoke expr.parse
                if r0 ~= 0 then
                    a0 := r0
                    a1 = mem64[args + CDA_MOD]
                    a2 = mem64[args + CDA_SCOPE]
                    invoke core.eval_layout_int
                    if a2 ~= 0 then
                        mem64[ct + kyogre.CT_STACK_MAX] = r0
                        t0 = mem64[ct + kyogre.CT_FLAGS]
                        t0 |= kyogre.CT_FLG_HAS_SMAX
                        mem64[ct + kyogre.CT_FLAGS] = t0
                    end
                end
                goto .pcd_eol
            end

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_stack_net
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = toks
                a1 = mem64[args + CDA_NTOKS]
                a2 = pos_ptr
                a3 = mem64[args + CDA_FILE]
                invoke expr.parse
                if r0 ~= 0 then
                    a0 := r0
                    a1 = mem64[args + CDA_MOD]
                    a2 = mem64[args + CDA_SCOPE]
                    invoke core.eval_layout_int
                    if a2 ~= 0 then
                        mem64[ct + kyogre.CT_STACK_NET] = r0
                        t0 = mem64[ct + kyogre.CT_FLAGS]
                        t0 |= kyogre.CT_FLG_HAS_SNET
                        mem64[ct + kyogre.CT_FLAGS] = t0
                    end
                end
                goto .pcd_eol
            end

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_noreturn
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[ct + kyogre.CT_FLAGS]
                t0 |= kyogre.CT_FLG_NORETURN
                mem64[ct + kyogre.CT_FLAGS] = t0
                goto .pcd_eol
            end

            a0 = mem64[cur_tok + kyogre.TK_TEXT]
            addr.near @a1, .pc_callback
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[ct + kyogre.CT_FLAGS]
                t0 |= kyogre.CT_FLG_CALLBACK
                mem64[ct + kyogre.CT_FLAGS] = t0
                goto .pcd_eol
            end

        .pcd_bad_clause:
            a0 = mem64[args + CDA_FILE]
            a1 = mem64[cur_tok + kyogre.TK_LINE]
            addr.near @a2, .m_pc_clause
            invoke sys.diag_err
            a0 = toks
            a1 = mem64[args + CDA_NTOKS]
            a2 = pos_ptr
            invoke core.skip_eol
            goto .pcd_lp

        .pcd_eol:
            a0 = toks
            a1 = mem64[args + CDA_NTOKS]
            a2 = pos_ptr
            a3 = mem64[args + CDA_FILE]
            invoke core.expect_eol
            goto .pcd_lp

        .pcd_bad_name:
            a0 = mem64[args + CDA_FILE]
            a1 = mem64[args + CDA_LINE]
            addr.near @a2, .m_pc_name
            invoke sys.diag_err
            a0 = toks
            a1 = mem64[args + CDA_NTOKS]
            a2 = pos_ptr
            invoke core.skip_eol
            goto .pcd_ret

        .pcd_eof:
            a0 = mem64[args + CDA_FILE]
            a1 = mem64[args + CDA_LINE]
            addr.near @a2, .m_pc_eof
            invoke sys.diag_err

        .pcd_ret:
        end
        ret
    end

.pc_end:       byte "end", 0
.pc_inputs:    byte "inputs", 0
.pc_outputs:   byte "outputs", 0
.pc_clobbers:  byte "clobbers", 0
.pc_stack_max: byte "stack_max", 0
.pc_stack_net: byte "stack_net", 0
.pc_noreturn:  byte "noreturn", 0
.pc_callback:  byte "callback", 0
.m_pc_name:    byte "expected routine label name after 'contract'", 0
.m_pc_clause:  byte "unknown clause in 'contract' block", 0
.m_pc_eof:     byte "unterminated 'contract' block before EOF", 0
pc_none:       byte "none", 0
pc_flags:      byte "flags", 0
pc_abi_ns:     byte "abi", 0
m_pc_reg:      byte "invalid register or register range in contract clause", 0

align 4
// abi_lookup_const(arg0=member_name) -> (ret0=val, ret1=found(1/0))
// Purely assembly-time ABI profile constants (0 bytes emitted).
abi_lookup_const:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let member @ abi.s0
        let cur_abi @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            member = a0
            cur_abi = mem64[state + kyogre.ST_ABI]
            if cur_abi == 0 then
                r0 = 0
                r1 = 0
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_shadow
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    r0 = 32
                else
                    r0 = 0
                end
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_salign
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 16
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_ptrsz
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 8
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_longsz
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    r0 = 4
                else
                    if cur_abi == kyogre.ABI_WIN64_A64 then
                        r0 = 4
                    else
                        r0 = 8
                    end
                end
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_intargs
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    r0 = 4
                else
                    if cur_abi == kyogre.ABI_SYSV_X64 then
                        r0 = 6
                    else
                        if cur_abi == kyogre.ABI_DARWIN_X64 then
                            r0 = 6
                        else
                            r0 = 8
                        end
                    end
                end
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_fpargs
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    r0 = 4
                else
                    r0 = 8
                end
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_redzone
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    r0 = 128
                else
                    if cur_abi == kyogre.ABI_DARWIN_X64 then
                        r0 = 128
                    else
                        if cur_abi == kyogre.ABI_DARWIN_A64 then
                            r0 = 128
                        else
                            r0 = 0
                        end
                    end
                end
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_iswin
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    r0 = 1
                else
                    if cur_abi == kyogre.ABI_WIN64_A64 then
                        r0 = 1
                    else
                        r0 = 0
                    end
                end
                r1 = 1
                goto .alc_ret
            end

            a0 = member
            addr.near @a1, .ac_islp64
            invoke sys.strcaseeq
            if r0 ~= 0 then
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    r0 = 0
                else
                    if cur_abi == kyogre.ABI_WIN64_A64 then
                        r0 = 0
                    else
                        r0 = 1
                    end
                end
                r1 = 1
                goto .alc_ret
            end

            r0 = 0
            r1 = 0
        .alc_ret:
        end
        ret
    end
.ac_shadow:  byte "SHADOW_SIZE", 0
.ac_salign:  byte "STACK_ALIGN", 0
.ac_ptrsz:   byte "PTR_SIZE", 0
.ac_longsz:  byte "LONG_SIZE", 0
.ac_intargs: byte "INT_ARGS", 0
.ac_fpargs:  byte "FP_ARGS", 0
.ac_redzone: byte "RED_ZONE", 0
.ac_iswin:   byte "IS_WINDOWS", 0
.ac_islp64:  byte "IS_LP64", 0

align 4
// gpu_lookup_const(arg0=member_name) -> (ret0=val, ret1=found(1/0))
// Assembly-time GPU target constants (0 bytes emitted).
gpu_lookup_const:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let t0 @ abi.t0
        let t1 @ abi.t1
        let base @ abi.arg4
        let idx @ abi.arg5
        let member @ abi.s0
        let cur_gpu @ abi.s1
        let tbl @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            member = a0
            cur_gpu = mem64[state + kyogre.ST_GPU]
            if cur_gpu == 0 then
                goto .glc_no
            end
            addr.near @tbl, .glc_tbl
        .glc_lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                goto .glc_no
            end
            a0 = member
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .glc_hit
            end
            tbl += 16
            goto .glc_lp
        .glc_hit:
            t0 = mem64[tbl + 8]         // kind 0..10
            if t0 == 10 then
                r0 = cur_gpu
                r1 = 1
                goto .glc_ret
            end
            if t0 == 5 then
                r0 = 1024
                r1 = 1
                goto .glc_ret
            end
            if t0 == 7 then
                if cur_gpu == kyogre.GPU_AMD_RDNA2 then
                    r0 = 1
                else
                    if cur_gpu == kyogre.GPU_AMD_RDNA3 then
                        r0 = 1
                    else
                        r0 = 0
                    end
                end
                r1 = 1
                goto .glc_ret
            end
            if t0 == 8 then
                if cur_gpu == kyogre.GPU_ADRENO_A7XX then
                    r0 = 1
                else
                    r0 = 0
                end
                r1 = 1
                goto .glc_ret
            end
            if t0 == 9 then
                if cur_gpu == kyogre.GPU_SPIRV10 then
                    r0 = 1
                else
                    r0 = 0
                end
                r1 = 1
                goto .glc_ret
            end
            // Per-GPU numeric tables indexed by (cur_gpu - 1) in 0..4
            idx = cur_gpu
            idx -= 1
            t1 = 20
            t0 *= t1
            addr.near @base, .glc_vals
            base += t0
            r0:32 = mem32[base + idx * 4]
            r1 = 1
            goto .glc_ret
        .glc_no:
            r0 = 0
            r1 = 0
        .glc_ret:
        end
        ret
    end
.gc_shal:   byte "SHADER_ALIGN", 0
.gc_tpal:   byte "TEX_PITCH_ALIGN", 0
.gc_dal:    byte "DEPTH_ALIGN", 0
.gc_bal:    byte "MIN_BUF_ALIGN", 0
.gc_wave:   byte "WAVE_SIZE", 0
.gc_wg:     byte "MAX_WG_SIZE", 0
.gc_tslot:  byte "TEX_SLOT_BYTES", 0
.gc_isamd:  byte "IS_AMD", 0
.gc_isadr:  byte "IS_ADRENO", 0
.gc_isspv:  byte "IS_SPIRV", 0
.gc_tid:    byte "TARGET_ID", 0
align 8
.glc_tbl:
    qword .gc_shal, 0, .gc_tpal, 1, .gc_dal, 2, .gc_bal, 3
    qword .gc_wave, 4, .gc_wg, 5, .gc_tslot, 6
    qword .gc_isamd, 7, .gc_isadr, 8, .gc_isspv, 9, .gc_tid, 10, 0, 0
align 4
.glc_vals:
    // a7xx, rdna2, rdna3, spirv10, shader_ir
    dword 128, 256, 256, 4, 4               // 0: SHADER_ALIGN
    dword 64, 256, 256, 4, 4                // 1: TEX_PITCH_ALIGN
    dword 4096, 65536, 65536, 4096, 4096    // 2: DEPTH_ALIGN
    dword 4, 256, 256, 16, 4                // 3: MIN_BUF_ALIGN
    dword 64, 32, 32, 32, 32                // 4: WAVE_SIZE
    dword 1024, 1024, 1024, 1024, 1024      // 5: MAX_WG_SIZE
    dword 80, 48, 48, 0, 0                  // 6: TEX_SLOT_BYTES

align 4
// abi_resolve_role_for(arg0=abi, arg1=role_name) -> (ret0=kind, arg1=val1, arg2=val2, arg3=flags_bit)
abi_resolve_role_for:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, s_saved @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_saved = mem64[state + kyogre.ST_ABI]
            mem64[state + kyogre.ST_ABI] = a0
            a0 = a1
            invoke abi_resolve_role
            mem64[state + kyogre.ST_ABI] = s_saved
        end
        ret
    end

align 4
// abi_resolve_role(arg0=role_name) -> (ret0=kind(0=err,1=gp,2=vec,3=mask,4=lr_noop), arg1=val1, arg2=val2, arg3=flags_bit)
abi_resolve_role:
    do portable
        let a0 @ abi.arg0
        let kind @ abi.ret0
        let val1 @ abi.arg1
        let val2 @ abi.arg2
        let flgs @ abi.arg3
        let chr @ abi.t0
        let idx @ abi.t1
        let tbl @ abi.arg4
        let role @ abi.s0
        let cur_abi @ abi.s1
        assert_distinct kind, val1
        assert_distinct kind, val2
        assert_distinct kind, flgs
        assert_distinct val1, val2
        assert_distinct val1, flgs
        assert_distinct val2, flgs

        frame save abi.lr, abi.s0, abi.s1, align 16
            role = a0
            cur_abi = mem64[state + kyogre.ST_ABI]
            if cur_abi == 0 then
                goto .arr_err
            end

            // Special named masks / lr
            a0 = role
            addr.near @val1, .ar_vol
            invoke sys.strcaseeq
            if kind ~= 0 then
                kind = 3
                flgs = 1
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    val1 = 0x0F07
                    val2 = 0x003F
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    val1 = 0x0FC7
                    val2 = 0xFFFF
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    val1 = 0x0FC7
                    val2 = 0xFFFF
                    goto .arr_ret
                end
                movi @val1, 0x3FFFF
                movi @val2, 0xFFFF00FF
                goto .arr_ret
            end

            a0 = role
            addr.near @val1, .ar_vol_gp
            invoke sys.strcaseeq
            if kind ~= 0 then
                kind = 3
                val2 = 0
                flgs = 1
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    val1 = 0x0F07
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    val1 = 0x0FC7
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    val1 = 0x0FC7
                    goto .arr_ret
                end
                movi @val1, 0x3FFFF
                goto .arr_ret
            end

            a0 = role
            addr.near @val1, .ar_cs_gp
            invoke sys.strcaseeq
            if kind ~= 0 then
                kind = 3
                val2 = 0
                flgs = 0
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    val1 = 0xF0E8
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    val1 = 0xF028
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    val1 = 0xF028
                    goto .arr_ret
                end
                movi @val1, 0x1FF80000
                goto .arr_ret
            end

            a0 = role
            addr.near @val1, .ar_cs_vec
            invoke sys.strcaseeq
            if kind ~= 0 then
                kind = 3
                val1 = 0
                flgs = 0
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    val2 = 0xFFC0
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    val2 = 0
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    val2 = 0
                    goto .arr_ret
                end
                val2 = 0xFF00
                goto .arr_ret
            end

            a0 = role
            addr.near @val1, .ar_lr
            invoke sys.strcaseeq
            if kind ~= 0 then
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    goto .arr_lr_noop
                end
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    goto .arr_lr_noop
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    goto .arr_lr_noop
                end
                kind = 1
                val1 = 30
                val2 = 0
                flgs = 0
                goto .arr_ret
            .arr_lr_noop:
                kind = 4
                val1 = 0
                val2 = 0
                flgs = 0
                goto .arr_ret
            end

            // arg0..arg7
            chr:32 = mem8[role + 0]
            chr:32 |= 32
            if chr:32 == 'a' then
                chr:32 = mem8[role + 1]
                chr:32 |= 32
                if chr:32 ~= 'r' then
                    goto .arr_err
                end
                chr:32 = mem8[role + 2]
                chr:32 |= 32
                if chr:32 ~= 'g' then
                    goto .arr_err
                end
                idx:32 = mem8[role + 3]
                idx:32 -= '0'
                if idx:32 >u 7 then
                    goto .arr_err
                end
                chr:32 = mem8[role + 4]
                if chr:32 ~= 0 then
                    goto .arr_err
                end
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    if idx >=u 4 then
                        goto .arr_err
                    end
                    addr.near @tbl, .tbl_arg_w64
                    val1:32 = mem8[tbl + idx]
                    kind = 1
                    val2 = 0
                    flgs = 0
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    goto .arr_arg_sysv
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    goto .arr_arg_sysv
                end
                kind = 1
                val1 = idx
                val2 = 0
                flgs = 0
                goto .arr_ret
            .arr_arg_sysv:
                if idx >=u 6 then
                    goto .arr_err
                end
                addr.near @tbl, .tbl_arg_sysv
                val1:32 = mem8[tbl + idx]
                kind = 1
                val2 = 0
                flgs = 0
                goto .arr_ret
            end

            // ret0, ret1
            if chr:32 == 'r' then
                chr:32 = mem8[role + 1]
                chr:32 |= 32
                if chr:32 ~= 'e' then
                    goto .arr_err
                end
                chr:32 = mem8[role + 2]
                chr:32 |= 32
                if chr:32 ~= 't' then
                    goto .arr_err
                end
                idx:32 = mem8[role + 3]
                idx:32 -= '0'
                if idx:32 >u 1 then
                    goto .arr_err
                end
                chr:32 = mem8[role + 4]
                if chr:32 ~= 0 then
                    goto .arr_err
                end
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    if idx ~= 0 then
                        goto .arr_err
                    end
                    kind = 1
                    val1 = 0
                    val2 = 0
                    flgs = 0
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    goto .arr_ret_sysv
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    goto .arr_ret_sysv
                end
                kind = 1
                val1 = idx
                val2 = 0
                flgs = 0
                goto .arr_ret
            .arr_ret_sysv:
                kind = 1
                if idx == 0 then
                    val1 = 0
                else
                    val1 = 2
                end
                val2 = 0
                flgs = 0
                goto .arr_ret
            end

            // farg0..farg7, fret0..fret1, fs0..fs9
            if chr:32 == 'f' then
                chr:32 = mem8[role + 1]
                chr:32 |= 32
                if chr:32 == 'a' then
                    chr:32 = mem8[role + 2]
                    chr:32 |= 32
                    if chr:32 ~= 'r' then
                        goto .arr_err
                    end
                    chr:32 = mem8[role + 3]
                    chr:32 |= 32
                    if chr:32 ~= 'g' then
                        goto .arr_err
                    end
                    idx:32 = mem8[role + 4]
                    idx:32 -= '0'
                    if idx:32 >u 7 then
                        goto .arr_err
                    end
                    chr:32 = mem8[role + 5]
                    if chr:32 ~= 0 then
                        goto .arr_err
                    end
                    if cur_abi == kyogre.ABI_WIN64_X64 then
                        if idx >=u 4 then
                            goto .arr_err
                        end
                    end
                    kind = 2
                    val1 = idx
                    val2 = 0
                    flgs = 0
                    goto .arr_ret
                end
                if chr:32 == 'r' then
                    chr:32 = mem8[role + 2]
                    chr:32 |= 32
                    if chr:32 ~= 'e' then
                        goto .arr_err
                    end
                    chr:32 = mem8[role + 3]
                    chr:32 |= 32
                    if chr:32 ~= 't' then
                        goto .arr_err
                    end
                    idx:32 = mem8[role + 4]
                    idx:32 -= '0'
                    if idx:32 >u 1 then
                        goto .arr_err
                    end
                    chr:32 = mem8[role + 5]
                    if chr:32 ~= 0 then
                        goto .arr_err
                    end
                    if cur_abi == kyogre.ABI_WIN64_X64 then
                        if idx ~= 0 then
                            goto .arr_err
                        end
                    end
                    kind = 2
                    val1 = idx
                    val2 = 0
                    flgs = 0
                    goto .arr_ret
                end
                if chr:32 == 's' then
                    idx:32 = mem8[role + 2]
                    idx:32 -= '0'
                    if idx:32 >u 9 then
                        goto .arr_err
                    end
                    chr:32 = mem8[role + 3]
                    if chr:32 ~= 0 then
                        goto .arr_err
                    end
                    if cur_abi == kyogre.ABI_WIN64_X64 then
                        val1 = idx
                        val1 += 6
                        kind = 2
                        val2 = 0
                        flgs = 0
                        goto .arr_ret
                    end
                    if cur_abi == kyogre.ABI_SYSV_X64 then
                        goto .arr_err
                    end
                    if cur_abi == kyogre.ABI_DARWIN_X64 then
                        goto .arr_err
                    end
                    if idx >=u 8 then
                        goto .arr_err
                    end
                    val1 = idx
                    val1 += 8
                    kind = 2
                    val2 = 0
                    flgs = 0
                    goto .arr_ret
                end
                goto .arr_err
            end

            // s0..s9 (callee-saved GP)
            if chr:32 == 's' then
                idx:32 = mem8[role + 1]
                idx:32 -= '0'
                if idx:32 >u 9 then
                    goto .arr_err
                end
                chr:32 = mem8[role + 2]
                if chr:32 ~= 0 then
                    goto .arr_err
                end
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    if idx >=u 8 then
                        goto .arr_err
                    end
                    addr.near @tbl, .tbl_s_w64
                    val1:32 = mem8[tbl + idx]
                    kind = 1
                    val2 = 0
                    flgs = 0
                    goto .arr_ret
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    goto .arr_s_sysv
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    goto .arr_s_sysv
                end
                val1 = idx
                val1 += 19
                kind = 1
                val2 = 0
                flgs = 0
                goto .arr_ret
            .arr_s_sysv:
                if idx >=u 6 then
                    goto .arr_err
                end
                addr.near @tbl, .tbl_s_sysv
                val1:32 = mem8[tbl + idx]
                kind = 1
                val2 = 0
                flgs = 0
                goto .arr_ret
            end

            // t0, t1 (dedicated scratch GP outside arg/ret regs)
            if chr:32 == 't' then
                idx:32 = mem8[role + 1]
                idx:32 -= '0'
                if idx:32 >u 1 then
                    goto .arr_err
                end
                chr:32 = mem8[role + 2]
                if chr:32 ~= 0 then
                    goto .arr_err
                end
                if cur_abi == kyogre.ABI_SYSV_X64 then
                    goto .arr_t_x64
                end
                if cur_abi == kyogre.ABI_WIN64_X64 then
                    goto .arr_t_x64
                end
                if cur_abi == kyogre.ABI_DARWIN_X64 then
                    goto .arr_t_x64
                end
                val1 = idx
                val1 += 9
                kind = 1
                val2 = 0
                flgs = 0
                goto .arr_ret
            .arr_t_x64:
                val1 = idx
                val1 += 10
                kind = 1
                val2 = 0
                flgs = 0
                goto .arr_ret
            end

        .arr_err:
            kind = 0
            val1 = 0
            val2 = 0
            flgs = 0
        .arr_ret:
        end
        ret
    end

.ar_vol:      byte "volatile", 0
.ar_vol_gp:   byte "volatile_gp", 0
.ar_cs_gp:    byte "callee_saved_gp", 0
.ar_cs_vec:   byte "callee_saved_vec", 0
.ar_lr:       byte "lr", 0
.tbl_arg_sysv: byte 7, 6, 2, 1, 8, 9
.tbl_arg_w64:  byte 1, 2, 8, 9
.tbl_s_sysv:   byte 3, 5, 12, 13, 14, 15
.tbl_s_w64:    byte 3, 5, 7, 6, 12, 13, 14, 15

align 4
// parse_dll_import(arg0=DllImportArgs*)
// Declares 0-byte PE32+ import regions: <pfx>_iat, <pfx>_idt, <pfx>_rdata + iat_<fn> labels.
parse_dll_import:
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
        let args @ abi.s0
        let cur @ abi.s1
        let prefix @ abi.s2
        let fn_names @ abi.s3
        let idx @ abi.s4
        assert_distinct a3, r0
        assert_distinct a2, a3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dll_name: u64, n_fns: u64, buf_start: u64, cur_tok: u64, fn_txt: u64), align 16
            args = a0

            // Expect: <prefix>, "<DLL>"
            cur = mem64[args + DIA_POS_PTR]
            t0 = mem64[cur]
            t1 = mem64[args + DIA_NTOKS]
            if t0 >=s t1 then
                goto .pdi_err_hdr
            end
            a0 = mem64[args + DIA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .pdi_err_hdr
            end
            prefix = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[cur]
            t0 += 1
            mem64[cur] = t0
            t1 = mem64[args + DIA_NTOKS]
            if t0 >=s t1 then
                goto .pdi_err_hdr
            end
            a0 = mem64[args + DIA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COMMA then
                goto .pdi_err_hdr
            end
            t0 = mem64[cur]
            t0 += 1
            mem64[cur] = t0
            t1 = mem64[args + DIA_NTOKS]
            if t0 >=s t1 then
                goto .pdi_err_hdr
            end
            a0 = mem64[args + DIA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_STRING then
                goto .pdi_err_hdr
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.dll_name] = t0
            t0 = mem64[cur]
            t0 += 1
            mem64[cur] = t0
            a0 = mem64[args + DIA_TOKS]
            a1 = mem64[args + DIA_NTOKS]
            a2 = cur
            a3 = mem64[args + DIA_FILE]
            invoke core.expect_eol

            // Allocate fn_names[256] array
            a0 = 256 * 8
            invoke sys.alloc
            fn_names = r0
            idx = 0                     // n_fns = 0

        .pdi_lp:
            t0 = mem64[cur]
            t1 = mem64[args + DIA_NTOKS]
            if t0 >=s t1 then
                goto .pdi_err_eof
            end
            a0 = mem64[args + DIA_TOKS]
            a1 = t0
            invoke lexer.tok_ptr
            mem64[stack + frame.cur_tok] = r0
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == 0 then
                goto .pdi_err_eof
            end
            if t1 == kyogre.TOK_NEWLINE then
                t0 = mem64[cur]
                t0 += 1
                mem64[cur] = t0
                goto .pdi_lp
            end
            if t1 ~= kyogre.TOK_IDENT then
                goto .pdi_err_item
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.fn_txt] = t0
            a0 = t0
            addr.near @a1, .pdi_s_end
            invoke sys.streq
            if r0 ~= 0 then
                goto .pdi_close
            end
            if idx >=s 256 then
                goto .pdi_err_item
            end
            t0 = mem64[stack + frame.fn_txt]
            mem64[fn_names + idx * 8] = t0
            idx += 1
            t0 = mem64[cur]
            t0 += 1
            mem64[cur] = t0
            a0 = mem64[args + DIA_TOKS]
            a1 = mem64[args + DIA_NTOKS]
            a2 = cur
            a3 = mem64[args + DIA_FILE]
            invoke core.expect_eol
            goto .pdi_lp

        .pdi_close:
            mem64[stack + frame.n_fns] = idx
            t0 = mem64[cur]
            t0 += 1
            mem64[cur] = t0
            a0 = mem64[args + DIA_TOKS]
            a1 = mem64[args + DIA_NTOKS]
            a2 = cur
            a3 = mem64[args + DIA_FILE]
            invoke core.expect_eol

            // Synthesize exact PE32+ regions (<pfx>_iat, <pfx>_idt, <pfx>_rdata) into a 32 KiB arena buffer
            a0 = 32768
            invoke sys.alloc
            mem64[stack + frame.buf_start] = r0
            cur = r0                    // reuse cur as output buffer cursor

            // region <pfx>_iat, align=8\n<pfx>_iat_start:\n
            a0 = cur
            addr.near @a1, .pdi_reg_iat
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_iat_hdr
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_iat_st
            invoke frames.buf_cstr
            cur = r0

            // iat_<fn>: qword __hn_<pfx>_<fn>\n
            idx = 0
            t1 = mem64[stack + frame.n_fns]
            while idx <s t1 do
                a0 = cur
                addr.near @a1, .pdi_iat_pfx
                invoke frames.buf_cstr
                a0 := r0
                a1 = mem64[fn_names + idx * 8]
                invoke frames.buf_cstr
                a0 := r0
                addr.near @a1, .pdi_iat_mid
                invoke frames.buf_cstr
                a0 := r0
                a1 = prefix
                invoke frames.buf_cstr
                t0:32 = '_'
                mem8[r0] = t0:32
                a0 := r0
                a0 += 1
                a1 = mem64[fn_names + idx * 8]
                invoke frames.buf_cstr
                t0:32 = '\n'
                mem8[r0] = t0:32
                cur = r0
                cur += 1
                idx += 1
                t1 = mem64[stack + frame.n_fns]
            end
            a0 = cur
            addr.near @a1, .pdi_q0_end
            invoke frames.buf_cstr

            // region <pfx>_idt, align=4\n dword __ilt_<pfx>, 0, 0, __dll_<pfx>, <pfx>_iat_start\nend\n
            a0 := r0
            addr.near @a1, .pdi_reg_idt
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_idt_hdr
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_idt_mid
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_cm_sp
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_idt_end
            invoke frames.buf_cstr

            // region <pfx>_rdata, align=8\n__ilt_<pfx>:\n
            a0 := r0
            addr.near @a1, .pdi_reg_rd
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_rd_hdr
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_col_nl
            invoke frames.buf_cstr
            cur = r0

            // ILT qwords
            idx = 0
            t1 = mem64[stack + frame.n_fns]
            while idx <s t1 do
                a0 = cur
                addr.near @a1, .pdi_qw_hn
                invoke frames.buf_cstr
                a0 := r0
                a1 = prefix
                invoke frames.buf_cstr
                t0:32 = '_'
                mem8[r0] = t0:32
                a0 := r0
                a0 += 1
                a1 = mem64[fn_names + idx * 8]
                invoke frames.buf_cstr
                t0:32 = '\n'
                mem8[r0] = t0:32
                cur = r0
                cur += 1
                idx += 1
                t1 = mem64[stack + frame.n_fns]
            end
            a0 = cur
            addr.near @a1, .pdi_q0_dll
            invoke frames.buf_cstr
            a0 := r0
            a1 = prefix
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_cstr_q
            invoke frames.buf_cstr
            a0 := r0
            a1 = mem64[stack + frame.dll_name]
            invoke frames.buf_cstr
            a0 := r0
            addr.near @a1, .pdi_q_nl
            invoke frames.buf_cstr
            cur = r0

            // Hint/Name entries: align 2\n__hn_<pfx>_<fn>: word 0\n cstr "<fn>"\n
            idx = 0
            t1 = mem64[stack + frame.n_fns]
            while idx <s t1 do
                a0 = cur
                addr.near @a1, .pdi_hn_pfx
                invoke frames.buf_cstr
                a0 := r0
                a1 = prefix
                invoke frames.buf_cstr
                t0:32 = '_'
                mem8[r0] = t0:32
                a0 := r0
                a0 += 1
                a1 = mem64[fn_names + idx * 8]
                invoke frames.buf_cstr
                a0 := r0
                addr.near @a1, .pdi_hn_mid
                invoke frames.buf_cstr
                a0 := r0
                a1 = mem64[fn_names + idx * 8]
                invoke frames.buf_cstr
                a0 := r0
                addr.near @a1, .pdi_q_nl
                invoke frames.buf_cstr
                cur = r0
                idx += 1
                t1 = mem64[stack + frame.n_fns]
            end
            a0 = cur
            addr.near @a1, .pdi_end_nl
            invoke frames.buf_cstr
            t0:32 = 0
            mem8[r0] = t0:32
            a1 = mem64[stack + frame.buf_start]
            a2 = r0
            a2 -= a1                    // buf_len
            a0 = mem64[args + DIA_FILE]
            invoke lexer.lex_source
            // Parse generated tokens into current module with is_import=1
            a3 = r1                     // ntoks (saved before overwriting a2)
            a2 = r0                     // toks
            a0 = mem64[args + DIA_MOD]
            a1 = mem64[args + DIA_BITS]
            a4 = 0                      // is_root = 0
            a5 = 1                      // is_import = 1
            invoke core.parse_file_tokens
            goto .pdi_ret

        .pdi_err_hdr:
            a0 = mem64[args + DIA_FILE]
            a1 = mem64[args + DIA_KW_LINE]
            addr.near @a2, .m_pdi_hdr
            invoke sys.diag_err
            a0 = mem64[args + DIA_TOKS]
            a1 = mem64[args + DIA_NTOKS]
            a2 = cur
            invoke core.skip_eol
            goto .pdi_ret

        .pdi_err_item:
            a0 = mem64[args + DIA_FILE]
            t0 = mem64[stack + frame.cur_tok]
            a1 = mem64[t0 + kyogre.TK_LINE]
            addr.near @a2, .m_pdi_item
            invoke sys.diag_err
            a0 = mem64[args + DIA_TOKS]
            a1 = mem64[args + DIA_NTOKS]
            a2 = cur
            invoke core.skip_eol
            goto .pdi_lp

        .pdi_err_eof:
            a0 = mem64[args + DIA_FILE]
            a1 = mem64[args + DIA_KW_LINE]
            addr.near @a2, .m_pdi_eof
            invoke sys.diag_err

        .pdi_ret:
        end
        ret
    end
.pdi_s_end:   byte "end", 0
.pdi_reg_iat: byte "region ", 0
.pdi_iat_hdr: byte "_iat, align=8\n", 0
.pdi_iat_st:  byte "_iat_start:\n", 0
.pdi_iat_pfx: byte "iat_", 0
.pdi_iat_mid: byte ": qword __hn_", 0
.pdi_q0_end:  byte "qword 0\nend\n", 0
.pdi_reg_idt: byte "region ", 0
.pdi_idt_hdr: byte "_idt, align=4\ndword __ilt_", 0
.pdi_idt_mid: byte ", 0, 0, __dll_", 0
.pdi_cm_sp:   byte ", ", 0
.pdi_idt_end: byte "_iat_start\nend\n", 0
.pdi_reg_rd:  byte "region ", 0
.pdi_rd_hdr:  byte "_rdata, align=8\n__ilt_", 0
.pdi_col_nl:  byte ":\n", 0
.pdi_qw_hn:   byte "qword __hn_", 0
.pdi_q0_dll:  byte "qword 0\n__dll_", 0
.pdi_cstr_q:  byte ": cstr \"", 0
.pdi_q_nl:    byte "\"\n", 0
.pdi_hn_pfx:  byte "align 2\n__hn_", 0
.pdi_hn_mid:  byte ": word 0\ncstr \"", 0
.pdi_end_nl:  byte "end\n", 0
.m_pdi_hdr:   byte "malformed 'dll_import' (expected: dll_import <prefix>, \"<DLL>\")", 0
.m_pdi_item:  byte "expected function identifier inside 'dll_import' block", 0
.m_pdi_eof:   byte "unterminated 'dll_import' block before EOF", 0

// ============================================================================
// Portable Global Register Pins (`pin <name> @ <profile>:<reg>, ...`)
// ============================================================================

align 4
// abi_canon_name(arg0=abi) -> ret0=cstr
abi_canon_name:
    do portable
        let cur_abi @ abi.arg0
        let idx @ abi.arg1
        let tbl @ abi.arg2
        let res @ abi.ret0
        if cur_abi >=s 1 then
            if cur_abi <=s 6 then
                idx = cur_abi
                idx -= 1
                addr.near @tbl, .acn_tbl
                res = mem64[tbl + idx * 8]
                ret
            end
        end
        addr.near @res, .acn_s_none
        ret
    end
.acn_s_none: byte "none", 0
.acn_s_1:    byte "sysv_x64", 0
.acn_s_2:    byte "win64_x64", 0
.acn_s_3:    byte "aapcs64", 0
.acn_s_4:    byte "win64_a64", 0
.acn_s_5:    byte "darwin_a64", 0
.acn_s_6:    byte "darwin_x64", 0
align 8
.acn_tbl:
    qword .acn_s_1, .acn_s_2, .acn_s_3, .acn_s_4, .acn_s_5, .acn_s_6

align 4
// abi_phys_reg_name(arg0=abi, arg1=reg_num) -> ret0=cstr
abi_phys_reg_name:
    do portable
        let cur_abi @ abi.arg0
        let rnum @ abi.arg1
        let tbl @ abi.arg2
        let res @ abi.ret0
        if cur_abi == kyogre.ABI_SYSV_X64 then
            goto .aprn_x64
        end
        if cur_abi == kyogre.ABI_WIN64_X64 then
            goto .aprn_x64
        end
        if cur_abi == kyogre.ABI_DARWIN_X64 then
            goto .aprn_x64
        end
        if rnum >=s 0 then
            if rnum <s 31 then
                addr.near @tbl, .aprn_a64_tbl
                res = mem64[tbl + rnum * 8]
                ret
            end
        end
        addr.near @res, .aprn_s_q
        ret
    .aprn_x64:
        if rnum >=s 0 then
            if rnum <s 16 then
                addr.near @tbl, .aprn_x64_tbl
                res = mem64[tbl + rnum * 8]
                ret
            end
        end
        addr.near @res, .aprn_s_q
        ret
    end
.aprn_s_q: byte "?", 0
.xr0:  byte "rax", 0
.xr1:  byte "rcx", 0
.xr2:  byte "rdx", 0
.xr3:  byte "rbx", 0
.xr4:  byte "rsp", 0
.xr5:  byte "rbp", 0
.xr6:  byte "rsi", 0
.xr7:  byte "rdi", 0
.xr8:  byte "r8", 0
.xr9:  byte "r9", 0
.xr10: byte "r10", 0
.xr11: byte "r11", 0
.xr12: byte "r12", 0
.xr13: byte "r13", 0
.xr14: byte "r14", 0
.xr15: byte "r15", 0
.ar0:  byte "x0", 0
.ar1:  byte "x1", 0
.ar2:  byte "x2", 0
.ar3:  byte "x3", 0
.ar4:  byte "x4", 0
.ar5:  byte "x5", 0
.ar6:  byte "x6", 0
.ar7:  byte "x7", 0
.ar8:  byte "x8", 0
.ar9:  byte "x9", 0
.ar10: byte "x10", 0
.ar11: byte "x11", 0
.ar12: byte "x12", 0
.ar13: byte "x13", 0
.ar14: byte "x14", 0
.ar15: byte "x15", 0
.ar16: byte "x16", 0
.ar17: byte "x17", 0
.ar18: byte "x18", 0
.ar19: byte "x19", 0
.ar20: byte "x20", 0
.ar21: byte "x21", 0
.ar22: byte "x22", 0
.ar23: byte "x23", 0
.ar24: byte "x24", 0
.ar25: byte "x25", 0
.ar26: byte "x26", 0
.ar27: byte "x27", 0
.ar28: byte "x28", 0
.ar29: byte "x29", 0
.ar30: byte "x30", 0
align 8
.aprn_x64_tbl:
    qword .xr0, .xr1, .xr2, .xr3, .xr4, .xr5, .xr6, .xr7
    qword .xr8, .xr9, .xr10, .xr11, .xr12, .xr13, .xr14, .xr15
.aprn_a64_tbl:
    qword .ar0, .ar1, .ar2, .ar3, .ar4, .ar5, .ar6, .ar7
    qword .ar8, .ar9, .ar10, .ar11, .ar12, .ar13, .ar14, .ar15
    qword .ar16, .ar17, .ar18, .ar19, .ar20, .ar21, .ar22, .ar23
    qword .ar24, .ar25, .ar26, .ar27, .ar28, .ar29, .ar30

align 4
// pin_buf_app(arg0=cur, arg1=end, arg2=cstr) -> ret0=new_cur
pin_buf_app:
    do portable
        let cur @ abi.arg0
        let endp @ abi.arg1
        let src @ abi.arg2
        let chr @ abi.arg3
        let res @ abi.ret0
        if src ~= 0 then
            while cur <s endp do
                chr:32 = mem8[src]
                if chr:32 == 0 then
                    goto .pba_done
                end
                mem8[cur] = chr:32
                cur += 1
                src += 1
            end
        end
    .pba_done:
        chr:32 = 0
        mem8[cur] = chr:32
        res := cur
        ret
    end

align 4
// pin_find(arg0=name) -> ret0=PinRec* or 0
pin_find:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let off @ abi.t0
        let name @ abi.s0
        let pins @ abi.s1
        let plen @ abi.s2
        let idx @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            name = a0
            pins = mem64[state + kyogre.ST_PINS]
            plen = mem64[state + kyogre.ST_PIN_LEN]
            if pins == 0 then
                r0 = 0
                goto .pf_ret
            end
            idx = 0
            while idx <s plen do
                off = idx
                off <<= 6
                off += pins
                a0 = mem64[off + PIN_NAME]
                a1 = name
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = idx
                    r0 <<= 6
                    r0 += pins
                    goto .pf_ret
                end
                idx += 1
            end
            r0 = 0
        .pf_ret:
        end
        ret
    end

align 4
// pin_find_by_reg(arg0=abi, arg1=reg_num) -> ret0=PinRec* or 0
pin_find_by_reg:
    do portable
        let cur_abi @ abi.arg0
        let rnum @ abi.arg1
        let pins @ abi.arg2
        let plen @ abi.arg3
        let reg_off @ abi.arg4
        let idx @ abi.arg5
        let rec @ abi.t0
        let val @ abi.t1
        let res @ abi.ret0

        if cur_abi <s 1 then
            res = 0
            ret
        end
        if cur_abi >s 6 then
            res = 0
            ret
        end
        if rnum <s 0 then
            res = 0
            ret
        end
        pins = mem64[state + kyogre.ST_PINS]
        plen = mem64[state + kyogre.ST_PIN_LEN]
        if pins == 0 then
            res = 0
            ret
        end
        reg_off = cur_abi
        reg_off -= 1
        reg_off <<= 3
        reg_off += PIN_REGS
        idx = 0
        while idx <s plen do
            rec = idx
            rec <<= 6
            rec += pins
            val = mem64[rec + reg_off]
            if val == rnum then
                res = rec
                ret
            end
            idx += 1
        end
        res = 0
        ret
    end

align 4
// pin_active_reg(arg0=PinRec*) -> ret0=reg_num or -1
pin_active_reg:
    do portable
        let rec @ abi.arg0
        let cur_abi @ abi.arg1
        let res @ abi.ret0
        if rec == 0 then
            res = -1
            ret
        end
        cur_abi = mem64[state + kyogre.ST_ABI]
        if cur_abi <s 1 then
            res = -1
            ret
        end
        if cur_abi >s 6 then
            res = -1
            ret
        end
        cur_abi -= 1
        cur_abi <<= 3
        cur_abi += PIN_REGS
        res = mem64[rec + cur_abi]
        ret
    end

align 4
// err_pin_unmapped(arg0=file, arg1=line, arg2=pin_name)
err_pin_unmapped:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let r0 @ abi.ret0
        let file @ abi.s0
        let line @ abi.s1
        let pname @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(msg: u8[192]), align 16
            file = a0
            line = a1
            pname = a2
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epu_1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 188
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epu_2
            invoke pin_buf_app
            pname = r0
            a0 = mem64[state + kyogre.ST_ABI]
            invoke abi_canon_name
            a2 = r0
            a0 = pname
            addr_stack @a1, frame.msg + 188
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epu_3
            invoke pin_buf_app
            a0 = file
            a1 = line
            addr_stack @a2, frame.msg
            invoke sys.diag_err
        end
        ret
    end
.epu_1: byte "pin '", 0
.epu_2: byte "' has no binding for active ABI '", 0
.epu_3: byte "'", 0

align 4
// err_pin_unmapped_for(arg0=file, arg1=line, arg2=pin_name, arg3=abi)
err_pin_unmapped_for:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0
        let file @ abi.s0, line @ abi.s1, pname @ abi.s2, target_abi @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(msg: u8[192]), align 16
            file = a0
            line = a1
            pname = a2
            target_abi = a3
            t0 = mem64[state + kyogre.ST_ABI]
            if target_abi == t0 then
                invoke err_pin_unmapped
            else
                addr_stack @a0, frame.msg
                addr_stack @a1, frame.msg + 188
                addr.near @a2, .f_1
                invoke pin_buf_app
                a0 := r0
                addr_stack @a1, frame.msg + 188
                a2 = pname
                invoke pin_buf_app
                a0 := r0
                addr_stack @a1, frame.msg + 188
                addr.near @a2, .f_2
                invoke pin_buf_app
                pname = r0
                a0 = target_abi
                invoke abi_canon_name
                a2 = r0
                a0 = pname
                addr_stack @a1, frame.msg + 188
                invoke pin_buf_app
                a0 := r0
                addr_stack @a1, frame.msg + 188
                addr.near @a2, .f_3
                invoke pin_buf_app
                a0 = file
                a1 = line
                addr_stack @a2, frame.msg
                invoke sys.diag_err
            end
        end
        ret
    end
.f_1: byte "pin '", 0
.f_2: byte "' has no binding for portable ABI '", 0
.f_3: byte "'", 0

align 4
// err_pin_reserved(arg0=file, arg1=line, arg2=reg_num, arg3=role_or_0, arg4=pin_name)
err_pin_reserved:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let r0 @ abi.ret0
        let file @ abi.s0
        let line @ abi.s1
        let rnum @ abi.s2
        let role @ abi.s3
        let pname @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(msg: u8[192], cur_p: u64), align 16
            file = a0
            line = a1
            rnum = a2
            role = a3
            pname = a4
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epr_1
            invoke pin_buf_app
            mem64[stack + frame.cur_p] = r0
            a0 = mem64[state + kyogre.ST_ABI]
            a1 = rnum
            invoke abi_phys_reg_name
            a2 = r0
            a0 = mem64[stack + frame.cur_p]
            addr_stack @a1, frame.msg + 188
            invoke pin_buf_app
            mem64[stack + frame.cur_p] = r0
            if role ~= 0 then
                a0 := r0
                addr_stack @a1, frame.msg + 188
                addr.near @a2, .epr_role1
                invoke pin_buf_app
                a0 := r0
                addr_stack @a1, frame.msg + 188
                a2 = role
                invoke pin_buf_app
                a0 := r0
                addr_stack @a1, frame.msg + 188
                addr.near @a2, .epr_role2
                invoke pin_buf_app
                mem64[stack + frame.cur_p] = r0
            end
            a0 = mem64[stack + frame.cur_p]
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epr_2
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 188
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epr_3
            invoke pin_buf_app
            mem64[stack + frame.cur_p] = r0
            a0 = mem64[state + kyogre.ST_ABI]
            invoke abi_canon_name
            a2 = r0
            a0 = mem64[stack + frame.cur_p]
            addr_stack @a1, frame.msg + 188
            invoke pin_buf_app
            a0 = file
            a1 = line
            addr_stack @a2, frame.msg
            invoke sys.diag_err
        end
        ret
    end
.epr_1:     byte "register ", 0
.epr_role1: byte " (abi.", 0
.epr_role2: byte ")", 0
.epr_2:     byte " is reserved by pin '", 0
.epr_3:     byte "' on ", 0

align 4
// err_pin_reserved_for(arg0=file, arg1=line, arg2=reg_num, arg3=role_or_0, arg4=pin_name, arg5=abi)
err_pin_reserved_for:
    do portable
        let a5 @ abi.arg5, s_saved @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_saved = mem64[state + kyogre.ST_ABI]
            mem64[state + kyogre.ST_ABI] = a5
            invoke err_pin_reserved
            mem64[state + kyogre.ST_ABI] = s_saved
        end
        ret
    end

align 4
// err_pin_alias_conflict(arg0=file, arg1=line, arg2=name)
err_pin_alias_conflict:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let r0 @ abi.ret0
        let file @ abi.s0
        let line @ abi.s1
        let pname @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(msg: u8[192]), align 16
            file = a0
            line = a1
            pname = a2
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epac_1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 188
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 188
            addr.near @a2, .epac_2
            invoke pin_buf_app
            a0 = file
            a1 = line
            addr_stack @a2, frame.msg
            invoke sys.diag_err
        end
        ret
    end
.epac_1: byte "alias '", 0
.epac_2: byte "' conflicts with pinned register", 0

align 4
// parse_pin_decl(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=kw_line)
parse_pin_decl:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let t0 @ abi.t0
        let t1 @ abi.t1
        let toks @ abi.s0
        let ntoks @ abi.s1
        let pos_ptr @ abi.s2
        let file @ abi.s3
        let pname @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_regs: u64[6], kw_line: u64, pline: u64, count: u64, prof_s: u64, prof_line: u64, prof: u64, reg_s: u64, cur_p: u64, msg: u8[192]), align 16
            toks = a0
            ntoks = a1
            pos_ptr = a2
            file = a3
            mem64[stack + frame.kw_line] = a4

            // Reject inside a region block
            t0 = mem64[state + kyogre.ST_ACT_REG]
            if t0 >=s 0 then
                goto .ppd_err_reg
            end

            // Expect pin name (TOK_IDENT)
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .ppd_err_name_miss
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .ppd_err_name_miss
            end
            pname = mem64[r0 + kyogre.TK_TEXT]
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.pline] = t1
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            // Validate pin name: not directive, not ext keyword, not any-arch reg, not stack/frame
            a0 = pname
            invoke core.is_directive
            if r0 ~= 0 then
                goto .ppd_err_bad_name
            end
            a0 = pname
            invoke ext.ext_is_syntax_word
            if r0 ~= 0 then
                goto .ppd_err_bad_name
            end
            a0 = pname
            invoke ext.ext_is_any_arch_reg
            if r0 ~= 0 then
                goto .ppd_err_bad_name
            end
            a0 = pname
            addr.near @a1, .ppd_s_stack
            invoke sys.streq
            if r0 ~= 0 then
                goto .ppd_err_bad_name
            end
            a0 = pname
            addr.near @a1, .ppd_s_frame
            invoke sys.streq
            if r0 ~= 0 then
                goto .ppd_err_bad_name
            end

            // Check duplicate pin name
            a0 = pname
            invoke pin_find
            if r0 ~= 0 then
                goto .ppd_err_dup_name
            end

            // Expect '@'
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .ppd_err_at
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_AT then
                goto .ppd_err_at
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            // Init tmp_regs[0..5] = -1, count = 0
            t0 = -1
            mem64[stack + frame.tmp_regs + 0] = t0
            mem64[stack + frame.tmp_regs + 8] = t0
            mem64[stack + frame.tmp_regs + 16] = t0
            mem64[stack + frame.tmp_regs + 24] = t0
            mem64[stack + frame.tmp_regs + 32] = t0
            mem64[stack + frame.tmp_regs + 40] = t0
            t0 = 0
            mem64[stack + frame.count] = t0

        .ppd_entry_lp:
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .ppd_err_expect_pair
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .ppd_err_expect_pair
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.prof_s] = t0
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.prof_line] = t1
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            // Lookup concrete ABI profile (1..6)
            a0 = mem64[stack + frame.prof_s]
            invoke kyogre.lookup_abi_tag
            if r0 <s 1 then
                goto .ppd_err_prof
            end
            if r0 >s 6 then
                goto .ppd_err_prof
            end
            mem64[stack + frame.prof] = r0

            // Check duplicate profile in this pin
            t0 = r0
            t0 -= 1
            addr_stack @t1, frame.tmp_regs
            a0 = mem64[t1 + t0 * 8]
            if a0 >=s 0 then
                goto .ppd_err_dup_prof
            end

            // Expect ':'
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .ppd_err_colon
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COLON then
                goto .ppd_err_colon
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            // Expect register ident
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .ppd_err_reg_miss
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .ppd_err_reg_miss
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.reg_s] = t0
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.prof_line] = t1
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            // Parse 64-bit GP reg for profile's architecture and check callee_saved_gp mask
            t0 = mem64[stack + frame.prof]
            if t0 == kyogre.ABI_SYSV_X64 then
                goto .ppd_reg_x64
            end
            if t0 == kyogre.ABI_WIN64_X64 then
                goto .ppd_reg_x64
            end
            if t0 == kyogre.ABI_DARWIN_X64 then
                goto .ppd_reg_x64
            end
            // AArch64: x19..x28 (mask 0x1FF80000)
            a0 = mem64[stack + frame.reg_s]
            invoke a64_enc.parse_reg
            if r0 ~= a64_enc.RCLS_X then
                goto .ppd_err_not_pres
            end
            if r1 >=s 31 then
                goto .ppd_err_not_pres
            end
            a3 = r1
            movi @t1, 0x1FF80000
            goto .ppd_chk_mask

        .ppd_reg_x64:
            a0 = mem64[stack + frame.reg_s]
            invoke x86_enc.parse_reg
            if r0 ~= x86_enc.XR_GP64 then
                goto .ppd_err_not_pres
            end
            a3 = r1
            t0 = mem64[stack + frame.prof]
            if t0 == kyogre.ABI_WIN64_X64 then
                t1 = 0xF0E8
            else
                t1 = 0xF028
            end

        .ppd_chk_mask:
            // a3 = rnum, t1 = callee_saved_gp mask
            if_arch aarch64
                mov @t0, 1
                lsl @t0, @t0, @a3
            elseif_arch x86
                mov @t0, 1
                shl @t0, cl
            end
            t0 &= t1
            if t0 == 0 then
                goto .ppd_err_not_pres
            end
            mem64[stack + frame.reg_s] = a3     // reuse reg_s slot for rnum

            // Check if another pin already pinned (prof, rnum)
            a0 = mem64[stack + frame.prof]
            a1 = a3
            invoke pin_find_by_reg
            if r0 ~= 0 then
                goto .ppd_err_dup_reg
            end

            // Store tmp_regs[prof - 1] = rnum
            t0 = mem64[stack + frame.prof]
            t0 -= 1
            addr_stack @t1, frame.tmp_regs
            a0 = mem64[stack + frame.reg_s]
            mem64[t1 + t0 * 8] = a0
            t0 = mem64[stack + frame.count]
            t0 += 1
            mem64[stack + frame.count] = t0

            // Check comma for next entry
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .ppd_commit
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COMMA then
                goto .ppd_commit
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            goto .ppd_entry_lp

        .ppd_commit:
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            invoke core.expect_eol

            t0 = mem64[state + kyogre.ST_PINS]
            if t0 == 0 then
                a0 = MAX_PINS * PIN_SIZE
                invoke sys.alloc
                t0 = r0
                mem64[state + kyogre.ST_PINS] = t0
            end
            t1 = mem64[state + kyogre.ST_PIN_LEN]
            if t1 >=s MAX_PINS then
                goto .ppd_ret
            end
            a0 = t1
            a0 <<= 6
            a0 += t0
            mem64[a0 + PIN_NAME] = pname
            a1 = mem64[stack + frame.tmp_regs + 0]
            mem64[a0 + PIN_REGS + 0] = a1
            a1 = mem64[stack + frame.tmp_regs + 8]
            mem64[a0 + PIN_REGS + 8] = a1
            a1 = mem64[stack + frame.tmp_regs + 16]
            mem64[a0 + PIN_REGS + 16] = a1
            a1 = mem64[stack + frame.tmp_regs + 24]
            mem64[a0 + PIN_REGS + 24] = a1
            a1 = mem64[stack + frame.tmp_regs + 32]
            mem64[a0 + PIN_REGS + 32] = a1
            a1 = mem64[stack + frame.tmp_regs + 40]
            mem64[a0 + PIN_REGS + 40] = a1
            a1 = mem64[stack + frame.pline]
            mem64[a0 + PIN_LINE] = a1
            t1 += 1
            mem64[state + kyogre.ST_PIN_LEN] = t1
            goto .ppd_ret

        .ppd_err_reg:
            a0 = file
            a1 = mem64[stack + frame.kw_line]
            addr.near @a2, .m_ppd_reg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_name_miss:
            a0 = file
            a1 = mem64[stack + frame.kw_line]
            addr.near @a2, .m_ppd_name
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_bad_name:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_badn1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_q
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.pline]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_dup_name:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_dupn1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_q
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.pline]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_at:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_at1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_q
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.pline]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_expect_pair:
            a0 = file
            a1 = mem64[stack + frame.pline]
            addr.near @a2, .m_ppd_pair
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_prof:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_prof1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = mem64[stack + frame.prof_s]
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_prof2
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.prof_line]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_dup_prof:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_dupp1
            invoke pin_buf_app
            mem64[stack + frame.cur_p] = r0
            a0 = mem64[stack + frame.prof]
            invoke abi_canon_name
            a2 = r0
            a0 = mem64[stack + frame.cur_p]
            addr_stack @a1, frame.msg + 184
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_dupp2
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_q
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.prof_line]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_colon:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_col1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = mem64[stack + frame.prof_s]
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_prof2
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.prof_line]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_reg_miss:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_rmis1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = mem64[stack + frame.prof_s]
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_rmis2
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.prof_line]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_not_pres:
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_np1
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = mem64[stack + frame.reg_s]
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_np2
            invoke pin_buf_app
            mem64[stack + frame.cur_p] = r0
            a0 = mem64[stack + frame.prof]
            invoke abi_canon_name
            a2 = r0
            a0 = mem64[stack + frame.cur_p]
            addr_stack @a1, frame.msg + 184
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_q
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.prof_line]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
            goto .ppd_skip
        .ppd_err_dup_reg:
            // r0 = existing PinRec*
            pname = mem64[r0 + PIN_NAME]
            addr_stack @a0, frame.msg
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_np1
            invoke pin_buf_app
            mem64[stack + frame.cur_p] = r0
            a0 = mem64[stack + frame.prof]
            a1 = mem64[stack + frame.reg_s]
            invoke abi_phys_reg_name
            a2 = r0
            a0 = mem64[stack + frame.cur_p]
            addr_stack @a1, frame.msg + 184
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_dupr2
            invoke pin_buf_app
            mem64[stack + frame.cur_p] = r0
            a0 = mem64[stack + frame.prof]
            invoke abi_canon_name
            a2 = r0
            a0 = mem64[stack + frame.cur_p]
            addr_stack @a1, frame.msg + 184
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_dupr3
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            a2 = pname
            invoke pin_buf_app
            a0 := r0
            addr_stack @a1, frame.msg + 184
            addr.near @a2, .m_ppd_q
            invoke pin_buf_app
            a0 = file
            a1 = mem64[stack + frame.prof_line]
            addr_stack @a2, frame.msg
            invoke sys.diag_err
        .ppd_skip:
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            invoke core.skip_eol
        .ppd_ret:
        end
        ret
    end

.ppd_s_stack: byte "stack", 0
.ppd_s_frame: byte "frame", 0
.m_ppd_reg:   byte "'pin' is not allowed inside a 'region' block", 0
.m_ppd_name:  byte "expected pin name after 'pin'", 0
.m_ppd_badn1: byte "invalid pin name '", 0
.m_ppd_dupn1: byte "duplicate pin name '", 0
.m_ppd_at1:   byte "expected '@' after pin name '", 0
.m_ppd_pair:  byte "expected '<profile>:<reg>' in 'pin'", 0
.m_ppd_prof1: byte "unknown ABI profile '", 0
.m_ppd_prof2: byte "' in 'pin'", 0
.m_ppd_dupp1: byte "duplicate profile '", 0
.m_ppd_dupp2: byte "' in 'pin ", 0
.m_ppd_col1:  byte "expected ':' after profile '", 0
.m_ppd_rmis1: byte "expected register name after '", 0
.m_ppd_rmis2: byte ":' in 'pin'", 0
.m_ppd_np1:   byte "register '", 0
.m_ppd_np2:   byte "' is not a preserved GP register for profile '", 0
.m_ppd_dupr2: byte "' on '", 0
.m_ppd_dupr3: byte "' is already pinned by '", 0
.m_ppd_q:     byte "'", 0
