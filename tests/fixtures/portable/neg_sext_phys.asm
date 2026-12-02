// Negative: physical register inside sext8(...) is rejected in portable block
f:
    do portable
        let a @ abi.arg0
        a = sext8(rdi)
        ret
    end
