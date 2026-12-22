// WP10 stub for module core (100% contracted portable)
MOD_MAX    = 4
MOD_INITIAL = MOD_MAX
SYM_MAX    = 8
STMT_MAX   = 8
REG_MAX    = 4
SYM_HT_CAP = 8

contract mod_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
mod_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = sapphire.MOD_SIZE
        if_abi sysv_x64
            mov @r0, @a0
        elseif_abi aapcs64
        end
        r0 *= t0
        t0 = mem64[state + sapphire.ST_MODS]
        r0 += t0
        ret
    end

contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
sym_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = sapphire.SM_SIZE
        if_abi sysv_x64
            mov @r0, @a0
        elseif_abi aapcs64
        end
        r0 *= t0
        t0 = mem64[state + sapphire.ST_SYMS]
        r0 += t0
        ret
    end

contract stmt_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
stmt_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = sapphire.SN_SIZE
        if_abi sysv_x64
            mov @r0, @a0
        elseif_abi aapcs64
        end
        r0 *= t0
        t0 = mem64[state + sapphire.ST_STMTS]
        r0 += t0
        ret
    end

contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
reg_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = sapphire.RG_SIZE
        if_abi sysv_x64
            mov @r0, @a0
        elseif_abi aapcs64
        end
        r0 *= t0
        t0 = mem64[state + sapphire.ST_REGIONS]
        r0 += t0
        ret
    end

contract find_ordinary_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract parse_file_tokens
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
align 4
parse_file_tokens:
    do
        ret
    end
align 4
find_ordinary_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let mod_v @ abi.s0, name_v @ abi.s1, idx @ abi.s2, len @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            mod_v = a0
            name_v = a1
            idx = 0
            len = mem64[state + sapphire.ST_SYM_LEN]
        .fos_lp:
            if idx >=s len then
                r0 = -1
                goto .fos_ret
            end
            a0 = idx
            invoke sym_ptr
            t0 = mem64[r0 + sapphire.SM_MOD]
            if t0 == mod_v then
                a0 = mem64[r0 + sapphire.SM_NAME]
                a1 = name_v
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = idx
                    goto .fos_ret
                end
            end
            idx += 1
            goto .fos_lp
        .fos_ret:
        end
        ret
    end

contract resolve_alias_sym
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, flags
    stack_max 32
    stack_net 0
end
align 4
resolve_alias_sym:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        frame save abi.lr, align 16
            invoke sym_ptr
            r0 = mem64[r0 + sapphire.SM_ADDR]
        end
        ret
    end

contract reset_const_caches
    inputs    state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
reset_const_caches:
    do
        ret
    end

contract layout_address_regions
    inputs    state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
layout_address_regions:
    do
        let r0 @ abi.ret0
        r0 = 1
        ret
    end

contract parse_include
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
parse_include:
    do
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        // Populate 2 simple statements (LABEL + FILL 4 bytes of 0xAA) if ST_STMT_LEN == 0
        t0 = mem64[state + sapphire.ST_STMTS]
        // Stmt 0: STMT_LABEL (sym 0)
        t1 = sapphire.STMT_LABEL
        mem64[t0 + sapphire.SN_KIND] = t1
        t1 = 0
        mem64[t0 + sapphire.SN_ARG1] = t1
        t1 = -1
        mem64[t0 + sapphire.SN_SRC_REG] = t1
        // Stmt 1: STMT_FILL (count=4, byte=0xaa)
        t0 += sapphire.SN_SIZE
        t1 = sapphire.STMT_FILL
        mem64[t0 + sapphire.SN_KIND] = t1
        t1 = 4
        mem64[t0 + sapphire.SN_ARG1] = t1
        t1 = 0xaa
        mem64[t0 + sapphire.SN_ARG2] = t1
        t1 = -1
        mem64[t0 + sapphire.SN_SRC_REG] = t1
        t1 = 2
        mem64[state + sapphire.ST_STMT_LEN] = t1
        t1 = 1
        mem64[state + sapphire.ST_SYM_LEN] = t1
        r0 = 1
        ret
    end

contract emit_obj_reloc
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
emit_obj_reloc:
    do
        let t0 @ abi.t0
        t0 = mem64[state + sapphire.ST_TST_CALLS]
        t0 += 1
        mem64[state + sapphire.ST_TST_CALLS] = t0
        ret
    end
