// Negative: `:=` outside `do portable` (in ordinary `do ... end`)
f:
    do native
        let a @ abi.arg0, b @ abi.arg1
        a := b
        ret
    end
