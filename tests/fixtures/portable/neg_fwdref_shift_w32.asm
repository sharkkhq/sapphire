// Negative: forward-referenced 32-bit shift count 32 rejected in portable block
f:
    do portable
        let x @ abi.arg0
        x:32 >>>= fwdref_defs.BAD_SH_32
        ret
    end
include "fwdref_defs.asm"
