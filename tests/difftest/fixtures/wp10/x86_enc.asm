// WP10 stub for module x86_enc
XI_NOPS = 28
XI_OPS = 32
XO_BASE_CLS = 8
XO_KIND = 18
XO_DISP = 32
XO_SIZE = 40
XOP_MEM = 2
XOP_IMM = 3
XOP_FAR_PTR = 4

// encode_stmt(arg0=stmt, arg1=emit_mode) -> (ret0=size, arg1=ok, arg2=needs_widen)
contract encode_stmt
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
align 4
encode_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        frame save abi.lr, align 16
            if a1 ~= 0 then
                a0 = 0x90
                invoke sys.out_push_byte
            end
            r0 = 1
            a1 = 1
            a2 = 0
        end
        ret
    end
