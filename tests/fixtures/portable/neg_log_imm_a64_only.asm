// Negative: 0x80000000 in 64-bit is AArch64 bitmask-encodable but NOT x86-64 sign-extended imm32
f:
    do portable
        let a @ abi.arg0
        a &= 0x80000000
        ret
    end
