// Negative: forward-referenced stack spill offset outside active frame locals
f:
    do portable
        let x @ abi.arg0
        frame locals(buf: u8[16]), align 16
            mem64[stack + frame.buf + fwdref_defs.BAD_STK] = x
        end
        ret
    end
include "fwdref_defs.asm"
