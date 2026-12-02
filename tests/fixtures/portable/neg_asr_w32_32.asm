// Negative: 32-bit arithmetic right shift count 32 is rejected in portable block
f:
    do portable
        let a @ abi.arg0
        a:32 >>>= 32
        ret
    end
