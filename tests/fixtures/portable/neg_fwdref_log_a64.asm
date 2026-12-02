// Negative: forward-referenced logical immediate not encodable on AArch64
f:
    do portable
        let x @ abi.arg0
        x &= fwdref_defs.BAD_LOG_A64
        ret
    end
include "fwdref_defs.asm"
