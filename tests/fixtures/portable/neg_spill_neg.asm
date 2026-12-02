// Negative fixture: negative spill offset on stack base
f:
    do portable
        let v @ abi.arg0
        frame save abi.lr, locals(slot: u64), align 16
            mem64[stack - 8] = v
        end
        ret
    end
