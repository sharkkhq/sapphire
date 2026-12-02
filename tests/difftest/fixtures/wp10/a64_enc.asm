// WP10 stub for module a64_enc
contract encode_stmt
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
align 4
encode_stmt:
    do portable
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            movi @a0, 0xd503201f
            invoke sys.out_push_u32
        end
        ret
    end
