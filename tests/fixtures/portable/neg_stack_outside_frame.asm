// Negative fixture: stack memory base used outside a frame block
f:
    do
        let v @ abi.arg0
        mem64[stack + 0] = v
        ret
    end
