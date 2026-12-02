// Negative: out-of-range memory displacement on AArch64 (never silently re-encoded)
bad_disp:
    do portable
        let p @ abi.arg0, v @ abi.arg1
        v = mem8[p + 5000]
        ret
    end
