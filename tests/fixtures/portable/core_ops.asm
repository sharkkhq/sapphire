// Comprehensive milestone-1 portable operations fixture
// Exercises: moves, d=k (-65536..65535), destructive 2-op ALU (+=, -=, &=, |=, ~=),
// 0..4095 literals, constant shifts (1..63 and :32 1..31), :32 views,
// mem8/16/32/64 loads/stores, smem8/16/32 loads, [base], [base+const], [base+idx], [base+idx*S],
// structured if/elseif/else, while, repeat..until with value guards, if_abi native arm, ret.

core_ops:
    do portable
        let a @ abi.arg0, b @ abi.arg1, c @ abi.arg2, d @ abi.arg3
        let t @ abi.t0, res @ abi.ret0

        // Moves & d = k range boundaries
        t = a
        t = 0
        t = 65535
        t = -65536
        t:32 = 42
        t:32 = b:32

        // Destructive 2-op ALU & 0..4095 literal policy
        t += b
        t -= c
        t &= d
        t |= a
        t ~= b
        t += 4095
        t -= 0
        t:32 += c:32
        t:32 += 123

        // Constant shifts 1..width-1
        t <<= 1
        t >>= 63
        t:32 <<= 1
        t:32 >>= 31

        // Memory loads/stores & addressing forms
        c = mem8[a]
        c = mem16[a + 2]
        c = mem32[a + 4]
        c = mem64[a + 8]
        c = smem8[a + 1]
        c = smem16[a + 2]
        c = smem32[a + 4]
        c = mem32[a + b]
        c = mem64[a + b * 8]
        mem8[a] = c
        mem16[a + 2] = c:32
        mem32[a + 4] = c:32
        mem64[a + b * 8] = c

        // Structured control flow with value guards (64-bit and :32)
        if t <u 100 then
            t += 1
        elseif t:32 == 0 then
            t += 2
        else
            t -= 1
        end

        while b >u 0 do
            b -= 1
        end

        repeat
            t += 1
        until t >=s c

        // if_abi native arm with @alias
        if_abi aapcs64
            eor @t, @t, @t
        elseif_abi sysv_x64
            xor @t, @t
        end

        res = t
        ret
    end
