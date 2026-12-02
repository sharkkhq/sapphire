// Negative: 0x100000001 does not fit 32-bit width (neither target)
f:
    do portable
        let a @ abi.arg0
        a:32 |= 0x100000001
        ret
    end
