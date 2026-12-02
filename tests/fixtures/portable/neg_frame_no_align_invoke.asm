// Negative fixture: invoke inside portable frame without align 16
leaf:
    do portable
        ret
    end

f:
    do portable
        frame save abi.lr
            invoke leaf
        end
        ret
    end
