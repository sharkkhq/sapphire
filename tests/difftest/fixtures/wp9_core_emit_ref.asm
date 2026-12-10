if_arch aarch64
    contract record_match_case
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, x6, state
        clobbers  abi.t0, abi.t1, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86
    contract record_match_case
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.t0, abi.t1, flags
        stack_max 0
        stack_net 0
    end
end
align 4
record_match_case:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        if_arch aarch64
            mov @t0, x6
        elseif_arch x86
            mov @t0, qword [rsp + 8]
        end
        mem64[state + sapphire.ST_RMC_LAST_FILE] = t0
        t1 = mem64[state + sapphire.ST_RMC_CALLS]
        t1 += 1
        mem64[state + sapphire.ST_RMC_CALLS] = t1
        t1 = mem64[state + sapphire.ST_MCASE_LEN]
        t0 = mem64[state + sapphire.ST_MCASES]
        if t0 ~= 0 then
            t1 <<= 6
            t0 += t1
            mem64[t0 + sapphire.MC_MID] = a0
            mem64[t0 + sapphire.MC_MOD] = a1
            mem64[t0 + sapphire.MC_SCOPE] = a2
            mem64[t0 + sapphire.MC_IS_ZERO] = a3
            mem64[t0 + sapphire.MC_EXPR] = a4
            mem64[t0 + sapphire.MC_LINE] = a5
            t1 = mem64[state + sapphire.ST_RMC_LAST_FILE]
            mem64[t0 + sapphire.MC_FILE] = t1
            t1 = mem64[state + sapphire.ST_MCASE_LEN]
            t1 += 1
            mem64[state + sapphire.ST_MCASE_LEN] = t1
        end
        ret
    end
