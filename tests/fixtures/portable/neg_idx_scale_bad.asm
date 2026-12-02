// Negative fixture: invalid index scale (scale != 1 and scale != access_bytes)
f:
    do portable
        let base @ abi.arg0, idx @ abi.arg1, val @ abi.arg2
        mem8[base + idx * 2] = val
        ret
    end
