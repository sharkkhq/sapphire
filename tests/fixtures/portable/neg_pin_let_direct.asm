// Negative: let binding directly to a pinned register name
pin state @ sysv_x64:r15, aapcs64:x28
f:
    do portable
        let x @ state
        ret
    end
