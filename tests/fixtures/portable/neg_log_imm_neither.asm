// Negative: 0x123456789 is neither x86-64 imm32 nor AArch64 bitmask-encodable
f:
    do portable
        let a @ abi.arg0
        a ~= 0x123456789
        ret
    end
