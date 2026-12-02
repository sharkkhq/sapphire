// Negative: k=0 is not an AArch64 bitmask immediate
f:
    do portable
        let a @ abi.arg0
        a &= 0
        ret
    end
