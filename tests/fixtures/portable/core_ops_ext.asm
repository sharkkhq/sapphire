// Extended portable core operations fixture (WP0-ops)
// Exercises: logical immediates (&=, |=, ~=, 64-bit & :32), low-half *=,
// unary in-place (-d, ~d, 64-bit & :32), arithmetic right shift (>>>=, 64-bit & :32),
// and register sign/zero extensions (sext8/16/32, zext8/16, 64-bit & :32).

MASK64 = 0x3f

contract core_ops_ext
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

core_ops_ext:
    do portable
        let a @ abi.arg0, b @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
        let out @ abi.ret0

        // Logical immediates (64-bit)
        a &= 0xff
        a &= ~7
        a &= 0xfffffffffffffff8
        a |= 0x80
        a ~= 0x7fffffff
        a &= MASK64

        // Logical immediates (32-bit)
        b:32 &= 0x80000000
        b:32 |= 0xffff0000
        b:32 ~= ~7
        b:32 &= 0x0f0f0f0f

        // Low-half multiply (64-bit and 32-bit)
        a *= b
        a:32 *= b:32
        a = a * b

        // Unary in-place negate and bitwise NOT (64-bit and 32-bit)
        a = -a
        a:32 = -a:32
        b = ~b
        b:32 = ~b:32

        // Arithmetic right shift (64-bit and 32-bit)
        a >>>= 1
        a >>>= 63
        b:32 >>>= 1
        b:32 >>>= 31

        // Sign and zero extensions (64-bit and 32-bit)
        t0 = sext8(a)
        t1 = sext16(b)
        t0 = sext32(t1)
        t0:32 = sext8(a)
        t1:32 = sext16(b)
        t0 = zext8(a)
        t1 = zext16(b)
        t0:32 = zext8(a)
        t1:32 = zext16(b)

        t0 += t1
        out = t0
        ret
    end
