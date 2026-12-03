contract buf_cstr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
buf_cstr:
    do portable
        let dst @ abi.arg0, src @ abi.arg1, chr @ abi.arg2, res @ abi.ret0
    .lp:
        chr:32 = mem8[src]
        if chr:32 == 0 then
            goto .done
        end
        mem8[dst] = chr:32
        src += 1
        dst += 1
        goto .lp
    .done:
        mem8[dst] = chr:32
        if_abi sysv_x64
            mov @res, @dst
        elseif_abi aapcs64
        end
        ret
    end
