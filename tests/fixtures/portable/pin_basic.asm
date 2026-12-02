// Portable pin fixture: read/write/memory base/guard/:32 + @state/@state:32 native arm + contract
pin state @ sysv_x64:r15, aapcs64:x28

contract pin_demo
    inputs state, abi.arg0
    outputs abi.ret0
    clobbers abi.t0, flags
    stack_max 0
    stack_net 0
end

pin_demo:
    do portable
        let idx @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
        assert_distinct state, idx
        res = mem64[state + 8]
        tmp = mem32[state]
        if state ~= 0 then
            res += idx
            mem32[state + 16] = tmp:32
        end
        if_arch aarch64
            add @res, @res, @state
            eor @tmp:32, @tmp:32, @state:32
        elseif_arch x86
            add @res, @state
            xor @tmp:32, @state:32
        end
        res += tmp
        ret
    end
