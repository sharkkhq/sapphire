// Differential-test routines exercising all WP0-ops portable core operations
// (logical immediates, low-half multiply, unary -/~, arithmetic right shift >>>=,
// and register sign/zero extensions sext8/16/32, zext8/16, both 64-bit and :32).

contract op_log_imm
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, flags
    stack_max 0
    stack_net 0
end

op_log_imm:
    do portable
        let a @ abi.arg0, b @ abi.arg1, out @ abi.ret0
        a &= ~7
        a |= 0x80
        a ~= 0x7fffffff
        b:32 &= 0x800000ff
        b:32 |= 0x0f0f0f0f
        b:32 ~= ~7
        a ~= b
        out = a
        ret
    end

contract op_mul
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

op_mul:
    do portable
        let a @ abi.arg0, b @ abi.arg1, t @ abi.t0, out @ abi.ret0
        t = a
        t *= b
        a:32 *= b:32
        t += a
        out = t
        ret
    end

contract op_unary
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

op_unary:
    do portable
        let a @ abi.arg0, b @ abi.arg1, t @ abi.t0, out @ abi.ret0
        t = a
        t = -t
        a:32 = -a:32
        b = ~b
        t ~= b
        b:32 = ~b:32
        t += a
        t += b
        out = t
        ret
    end

contract op_asr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

op_asr:
    do portable
        let a @ abi.arg0, b @ abi.arg1, t @ abi.t0, out @ abi.ret0
        t = a
        t >>>= 1
        a >>>= 63
        b:32 >>>= 5
        t += a
        t ~= b
        out = t
        ret
    end

contract op_extend
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

op_extend:
    do portable
        let a @ abi.arg0, b @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, out @ abi.ret0
        t0 = sext8(a)
        t1 = sext16(b)
        t0 += t1
        t1 = sext32(a)
        t0 += t1
        t1:32 = sext8(b)
        t0 ~= t1
        t1:32 = sext16(a)
        t0 += t1
        t1 = zext8(a)
        t0 += t1
        t1 = zext16(b)
        t0 += t1
        out = t0
        ret
    end
