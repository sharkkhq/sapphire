contract record_match_case
    inputs    abi.arg0, state
    clobbers  abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
record_match_case:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[a0 + sapphire.MC_FILE]
        mem64[state + sapphire.ST_RMC_LAST_FILE] = t0
        t1 = mem64[state + sapphire.ST_RMC_CALLS]
        t1 += 1
        mem64[state + sapphire.ST_RMC_CALLS] = t1
        t1 = mem64[state + sapphire.ST_MCASE_LEN]
        t0 = mem64[state + sapphire.ST_MCASES]
        if t0 ~= 0 then
            t1 <<= 6
            t0 += t1
            a1 = mem64[a0 + sapphire.MC_MID]
            mem64[t0 + sapphire.MC_MID] = a1
            a1 = mem64[a0 + sapphire.MC_MOD]
            mem64[t0 + sapphire.MC_MOD] = a1
            a1 = mem64[a0 + sapphire.MC_SCOPE]
            mem64[t0 + sapphire.MC_SCOPE] = a1
            a1 = mem64[a0 + sapphire.MC_IS_ZERO]
            mem64[t0 + sapphire.MC_IS_ZERO] = a1
            a1 = mem64[a0 + sapphire.MC_EXPR]
            mem64[t0 + sapphire.MC_EXPR] = a1
            a1 = mem64[a0 + sapphire.MC_LINE]
            mem64[t0 + sapphire.MC_LINE] = a1
            a1 = mem64[a0 + sapphire.MC_FILE]
            mem64[t0 + sapphire.MC_FILE] = a1
            t1 = mem64[state + sapphire.ST_MCASE_LEN]
            t1 += 1
            mem64[state + sapphire.ST_MCASE_LEN] = t1
        end
        ret
    end
