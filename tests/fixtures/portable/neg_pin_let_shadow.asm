// Negative: let alias name shadowing a pin name
pin state @ sysv_x64:r15, aapcs64:x28
f:
    do portable
        let state @ abi.s0
        ret
    end
