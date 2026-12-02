// Milestone 2: minimal non-leaf frame save abi.lr, align 16 around invoke leaf
// Verifies the exact sol-v2 expansion:
//   AArch64: sub sp, sp, 16; str x30, [sp]; bl leaf; ldr x30, [sp]; add sp, sp, 16; ret
//   x86-64:  sub rsp, 8; call leaf; add rsp, 8; ret

contract add_leaf
    inputs abi.arg0, abi.arg1
    outputs abi.ret0
    clobbers abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract call_leaf
    inputs abi.arg0, abi.arg1
    outputs abi.ret0
    clobbers abi.arg1, flags
    stack_max 16
    stack_net 0
end

add_leaf:
    do portable
        let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
        b += a
        res = b
        ret
    end

call_leaf:
    do portable
        frame save abi.lr, align 16
            invoke add_leaf
        end
        ret
    end
