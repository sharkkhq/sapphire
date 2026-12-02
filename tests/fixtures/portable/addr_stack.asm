// WP0-A: addr_stack @d, frame.<slot> (+ optional constant)
// Exact expansions:
//   AArch64: add Xd, sp, off
//   x86-64:  lea d, [rsp + off]

contract addr_stack_demo
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

addr_stack_demo:
    do portable
        let v @ abi.arg0, p0 @ abi.t0, p1 @ abi.t1, res @ abi.ret0
        frame locals(buf: u8[16], tail: u64), align 16
            addr_stack @p0, frame.buf
            addr_stack @p1, frame.buf + 8
            mem64[p0] = v
            mem64[p1] = v
            addr_stack @p0, frame.tail
            mem64[p0] = v
            res = mem64[p1]
            p0 = mem64[p0]
            res += p0
        end
        ret
    end
