// Negative: d = k outside -65536..65535
bad_movk:
    do portable
        let x @ abi.arg0
        x = 65536
        ret
    end
