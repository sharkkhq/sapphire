// Negative: 5 in 32-bit is x86-64 imm32-encodable but NOT AArch64 bitmask-encodable
f:
    do
        let a @ abi.arg0
        a:32 &= 5
        ret
    end
