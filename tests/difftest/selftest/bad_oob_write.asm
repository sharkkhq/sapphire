// Self-test negative fixture: writes mem8[buf + idx] = val (triggers guard page when idx >= len)
bad_oob_write:
    do portable
        let buf @ abi.arg0, idx @ abi.arg1, val @ abi.arg2
        mem8[buf + idx] = val
        ret
    end
