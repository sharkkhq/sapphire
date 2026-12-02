// WP0-A: addr.near @d, sym (data symbol, code symbol, local label)
// Exact expansions:
//   AArch64: adr Xd, sym
//   x86-64:  lea d, [rel sym]

contract target_fn
    outputs abi.ret0
    stack_max 0
    stack_net 0
end

contract addr_near_demo
    outputs abi.ret0
    clobbers abi.t0, abi.t1
    stack_max 0
    stack_net 0
end

target_fn:
    do portable
        let res @ abi.ret0
        res = 7
        ret
    end

addr_near_demo:
    do portable
        let p0 @ abi.t0, p1 @ abi.t1, res @ abi.ret0
        addr.near @p0, data_buf
        addr.near @p1, target_fn
        addr.near @res, .local_data
        ret
    end
.local_data:
    byte "ok", 0
align 8
data_buf:
    qword 0x1122334455667788
