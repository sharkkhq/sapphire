// Negative: unavailable role abi.arg6 (SysV has only arg0..arg5)
bad_role:
    do portable
        let extra @ abi.arg6
        ret
    end
