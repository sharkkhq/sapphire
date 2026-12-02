// Negative: forward-referenced addr_stack offset outside active frame locals
f:
    do portable
        let p @ abi.t0
        frame locals(buf: u8[16]), align 16
            addr_stack @p, frame.buf + fwdref_defs.BAD_STK
        end
        ret
    end
include "fwdref_defs.asm"
