// Negative fixture: misaligned frame (align 8 instead of align 16)
f:
    do portable
        frame save abi.lr, align 8
        end
        ret
    end
