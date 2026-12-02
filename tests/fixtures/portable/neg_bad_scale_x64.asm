// Negative: mem64[p + i * 2] violates portable scale policy (must be 1 or 8) on both targets
bad_scale:
    do portable
        let p @ abi.arg0, i @ abi.arg1, v @ abi.arg2
        v = mem64[p + i * 2]
        ret
    end
