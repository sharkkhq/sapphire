// Negative: immediate on RHS of `:=`
f:
    do
        let a0 @ abi.arg0
        a0 := 1
        ret
    end
