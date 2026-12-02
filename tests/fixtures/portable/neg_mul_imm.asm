// Negative: multiply only accepts register operand (not immediate)
f:
    do portable
        let a @ abi.arg0
        a *= 3
        ret
    end
