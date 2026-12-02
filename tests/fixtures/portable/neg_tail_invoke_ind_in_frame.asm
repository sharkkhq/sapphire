// Negative: tail_invoke_ind inside an open frame block
fn:
    do portable
        let target @ abi.arg0
        frame save abi.lr, align 16
            tail_invoke_ind @target
        end
        ret
    end
