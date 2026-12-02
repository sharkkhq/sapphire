// Negative: forward-referenced d = k immediate out of -65536..65535 range
f:
    do portable
        let x @ abi.arg0
        x = fwdref_defs.BAD_MOV
        ret
    end
include "fwdref_defs.asm"
