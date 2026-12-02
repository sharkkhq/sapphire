// Negative: forward-referenced ALU immediate out of 0..4095 range
f:
    do portable
        let x @ abi.arg0
        x += fwdref_defs.BAD_ALU
        ret
    end
include "fwdref_defs.asm"
