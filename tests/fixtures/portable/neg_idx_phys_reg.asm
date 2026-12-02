// Negative fixture: physical register used as index in portable indexed store
f:
    do portable
        let base @ abi.arg0, val @ abi.arg1
        mem8[base + x3] = val
        ret
    end
