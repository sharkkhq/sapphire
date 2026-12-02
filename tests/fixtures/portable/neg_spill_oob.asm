// Negative fixture: spill offset outside active frame locals
f:
    do portable
        let v @ abi.arg0
        frame save abi.lr, locals(slot: u64), align 16
            mem64[stack + frame.slot + 8] = v
        end
        ret
    end
