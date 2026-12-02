// Negative: shift count 0 rejected in portable profile (must be 1..width-1)
bad_sh0:
    do portable
        let x @ abi.arg0
        x <<= 0
        ret
    end
