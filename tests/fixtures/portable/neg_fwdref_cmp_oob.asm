// Negative: forward-referenced guard compare immediate out of 0..4095 range
f:
    do portable
        let x @ abi.arg0
        if x == fwdref_defs.BAD_ALU then
            x += 1
        end
        ret
    end
include "fwdref_defs.asm"
