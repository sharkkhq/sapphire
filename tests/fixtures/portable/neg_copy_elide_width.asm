// Negative: mismatched width on `:=`
f:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        a0:32 := r0
        ret
    end
