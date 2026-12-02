// Negative: bare flags.z in portable block
bad_flags:
    do portable
        let x @ abi.arg0
        if flags.z then
            x += 1
        end
        ret
    end
