// Negative: unary bitwise NOT must be in-place (d = ~s with s != d is rejected)
f:
    do
        let a @ abi.arg0, b @ abi.arg1
        a = ~b
        ret
    end
