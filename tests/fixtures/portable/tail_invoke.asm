// WP0-A: tail_invoke label (outside frame, contracted PROVEN)
// Exact expansions:
//   AArch64: b label
//   x86-64:  jmp label

contract add_leaf
    inputs abi.arg0, abi.arg1
    outputs abi.ret0
    clobbers abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract tail_add
    inputs abi.arg0, abi.arg1
    outputs abi.ret0
    clobbers abi.arg1, flags
    stack_max 0
    stack_net 0
end

add_leaf:
    do portable
        let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
        b += a
        res = b
        ret
    end

tail_add:
    do portable
        tail_invoke add_leaf
    end
