// Negative fixture: nested frame block inside do portable
f:
    do portable
        frame save abi.lr, align 16
            frame save abi.s0, align 16
            end
        end
        ret
    end
