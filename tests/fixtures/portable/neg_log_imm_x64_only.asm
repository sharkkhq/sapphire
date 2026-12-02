// Negative: 5 is x86-64 imm32-encodable but NOT AArch64 bitmask-encodable
f:
    do portable
        let a @ abi.arg0
        a &= 5
        ret
    end
