// Negative fixture: non-portable ABI role (abi.s6) in portable frame save
f:
    do portable
        frame save abi.s6, align 16
        end
        ret
    end
