// Negative: forward-referenced logical immediate not encodable on x86-64
f:
    do portable
        let x @ abi.arg0
        x &= fwdref_defs.BAD_LOG_X64
        ret
    end
include "fwdref_defs.asm"
