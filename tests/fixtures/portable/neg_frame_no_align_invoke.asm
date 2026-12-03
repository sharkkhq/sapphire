// Negative fixture: invoke inside portable frame without align 16
leaf:
    do
        ret
    end

f:
    do
        frame save abi.lr
            invoke leaf
        end
        ret
    end
