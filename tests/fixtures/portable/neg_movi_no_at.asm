// Negative: movi without @alias operand in portable block
bad_movi:
    do
        let x @ abi.arg0
        movi x0, 1
        ret
    end
