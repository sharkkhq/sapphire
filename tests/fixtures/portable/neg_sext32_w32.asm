// Negative: d:32 = sext32(s) is rejected (sext32 writes 64 bits)
f:
    do portable
        let a @ abi.arg0, b @ abi.arg1
        a:32 = sext32(b)
        ret
    end
