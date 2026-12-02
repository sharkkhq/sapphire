// Negative: arithmetic right shift count 0 is rejected in portable block
f:
    do portable
        let a @ abi.arg0
        a >>>= 0
        ret
    end
