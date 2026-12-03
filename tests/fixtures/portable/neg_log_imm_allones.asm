// Negative: k=-1 (all-ones) is not an AArch64 bitmask immediate
f:
    do
        let a @ abi.arg0
        a |= -1
        ret
    end
