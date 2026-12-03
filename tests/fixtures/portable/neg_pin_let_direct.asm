// Negative: let binding directly to a pinned register name
pin state @ sysv_x64:r15, aapcs64:x28
f:
    do
        let x @ state
        ret
    end
