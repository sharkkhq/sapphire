// Negative: multiply only accepts register operand (not immediate)
f:
    do
        let a @ abi.arg0
        a *= 3
        ret
    end
