// Negative: physical register on LHS of `:=`
f:
    do
        let a0 @ abi.arg0
        x0 := a0
        ret
    end
