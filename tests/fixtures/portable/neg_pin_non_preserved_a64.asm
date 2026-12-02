// Negative: non-preserved AArch64 register in pin
pin bad @ aapcs64:x0, sysv_x64:r15
f:
    do portable
        ret
    end
