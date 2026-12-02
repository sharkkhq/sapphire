// Negative: tail_invoke inside an open frame block
leaf:
    do portable
        ret
    end
fn:
    do portable
        frame save abi.lr, align 16
            tail_invoke leaf
        end
        ret
    end
