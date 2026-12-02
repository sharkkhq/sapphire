// WP10 stub for module x86_dis
contract disasm_one
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
align 4
disasm_one:
    do portable
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            addr.near @a0, .s_nop
            invoke sys.out_cstr
        end
        ret
    end
.s_nop: byte "nop", 0
