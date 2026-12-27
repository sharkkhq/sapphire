// WP10 stub for module a64_enc
AI_NOPS = 24
AI_OPS = 32
AO_KIND = 0
AO_A = 6
AO_E = 24
AO_SIZE = 40
AOP_IMM = 2
AOP_MEM = 3
AMEM_POST = 2

contract encode_stmt
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
align 4
encode_stmt:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            movi @a0, 0xd503201f
            invoke sys.out_push_u32
        end
        ret
    end
