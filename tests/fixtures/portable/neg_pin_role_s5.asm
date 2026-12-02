// Negative on sysv_x64: abi.s5 maps to r15 which is pinned by 'state' (passes on aapcs64 where abi.s5 is x24)
pin state @ sysv_x64:r15, aapcs64:x28
f:
    do portable
        let s @ abi.s5
        s = 1
        ret
    end
