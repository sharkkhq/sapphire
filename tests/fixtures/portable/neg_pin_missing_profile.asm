// Negative: pin without active profile errors at first use (passes on aapcs64, fails on sysv_x64)
pin state @ aapcs64:x28
f:
    do portable
        let res @ abi.ret0
        res = mem64[state]
        ret
    end
