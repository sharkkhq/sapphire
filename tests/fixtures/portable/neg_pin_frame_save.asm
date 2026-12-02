// Negative on sysv_x64: frame save abi.s5 collides with pinned r15 (passes on aapcs64)
pin state @ sysv_x64:r15, aapcs64:x28
f:
    do portable
        frame save abi.s5, align 16
        end
        ret
    end
