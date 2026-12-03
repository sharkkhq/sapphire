// Negative: `:32 :=` outside `do portable` (in ordinary `do ... end`)
f:
    do native
        let a @ abi.arg0, b @ abi.arg1
        a:32 := b:32
        ret
    end
