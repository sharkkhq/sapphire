// Negative: tail_invoke inside an open frame block
leaf:
    do
        ret
    end
fn:
    do
        frame save abi.lr, align 16
            tail_invoke leaf
        end
        ret
    end
