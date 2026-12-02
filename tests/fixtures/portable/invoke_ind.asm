// WP0-A: invoke_ind @r and tail_invoke_ind @r (with addr.near code address)
// Exact expansions:
//   AArch64: adr Xr, label; blr Xr / br Xr
//   x86-64:  lea r, [rel label]; call r / jmp r

contract add_leaf
    inputs abi.arg0, abi.arg1
    outputs abi.ret0
    clobbers abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract call_ind_demo
    inputs abi.arg0, abi.arg1
    outputs abi.ret0
    clobbers abi.arg1, abi.t0, flags
    stack_max 16
    stack_net 0
end

contract tail_ind_demo
    inputs abi.arg0, abi.arg1
    outputs abi.ret0
    clobbers abi.arg1, abi.t0, flags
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

call_ind_demo:
    do portable
        let fn @ abi.t0
        frame save abi.lr, align 16
            addr.near @fn, add_leaf
            invoke_ind @fn
        end
        ret
    end

tail_ind_demo:
    do portable
        let fn @ abi.t0
        addr.near @fn, add_leaf
        tail_invoke_ind @fn
    end
