// assert_distinct: pin on x19 vs abi.s0 (collides on aapcs64, distinct on sysv_x64)
pin state @ aapcs64:x19, sysv_x64:r15

f:
    do portable
        assert_distinct state, abi.s0
        ret
    end
