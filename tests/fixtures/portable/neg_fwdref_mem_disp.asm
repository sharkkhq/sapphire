// Negative: forward-referenced memory displacement out of AArch64 encodable range
f:
    do portable
        let p @ abi.arg0, v @ abi.ret0
        v = mem8[p + fwdref_defs.BAD_DISP]
        ret
    end
include "fwdref_defs.asm"
