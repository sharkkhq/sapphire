// Negative: unresolvable forward-referenced symbol in portable block
f:
    do
        let x @ abi.arg0
        x += fwdref_defs.DOES_NOT_EXIST
        ret
    end
include "fwdref_defs.asm"
