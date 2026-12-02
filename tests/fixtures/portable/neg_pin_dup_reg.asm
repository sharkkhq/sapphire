// Negative: two pins on the same register
pin a @ aapcs64:x28, sysv_x64:r15
pin b @ aapcs64:x27, sysv_x64:r15
f:
    do portable
        ret
    end
