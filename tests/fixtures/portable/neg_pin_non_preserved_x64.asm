// Negative: non-preserved x86-64 register in pin
pin bad @ aapcs64:x28, sysv_x64:rax
f:
    do portable
        ret
    end
