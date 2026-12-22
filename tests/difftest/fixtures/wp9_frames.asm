contract buf_cstr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
buf_cstr:
    do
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

contract buf_u64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end
align 4
buf_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        frame locals(dig: u8[32])
            a3 = a0
            r0 = a1
            addr_stack @a4, frame.dig
            a4 += 32
            a5 = a4
            t0 = 10
            repeat
                if_arch aarch64
                    udiv @t1, @r0, @t0
                    msub @r1, @t1, @t0, @r0
                    mov @r0, @t1
                elseif_arch x86
                    xor edx, edx
                    div @t0
                end
                r1 += '0'
                a4 -= 1
                mem8[a4] = r1
            until r0 == 0
            while a4 <u a5 do
                t0 = mem8[a4]
                mem8[a3] = t0
                a4 += 1
                a3 += 1
            end
            t0 = 0
            mem8[a3] = t0
            r0 = a3
        end
        ret
    end
