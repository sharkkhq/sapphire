// Negative: physical register on RHS of `:=`
f:
    do
        let a0 @ abi.arg0
        a0 := x0
        ret
    end
