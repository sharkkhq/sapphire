// Negative: 32-bit shift count 32 rejected in portable profile (must be 1..31)
bad_sh32:
    do portable
        let x @ abi.arg0
        x:32 >>= 32
        ret
    end
