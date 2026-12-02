// Negative: forward-referenced shift count 0 rejected in portable block
f:
    do portable
        let x @ abi.arg0
        x <<= fwdref_defs.BAD_SH_ZERO
        ret
    end
include "fwdref_defs.asm"
