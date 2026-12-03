// Minimal contracted lexer.tok_ptr stub for WP18b unit difftest specs
contract tok_ptr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

align 4
tok_ptr:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
        t0 = 40
        a1 *= t0
        a0 += a1
        if_abi sysv_x64
            mov @r0, @a0
        elseif_abi aapcs64
        end
        ret
    end
