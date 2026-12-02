// Negative: invoke_ind inside portable frame without align 16
fn:
    do portable
        let target @ abi.arg0
        frame save abi.lr
            invoke_ind @target
        end
        ret
    end
