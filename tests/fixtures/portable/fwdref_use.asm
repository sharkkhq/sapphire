// Uses constants from fwdref_defs in every checked portable operand kind
fwdref_demo:
    do portable
        let a @ abi.arg0, b @ abi.arg1, t @ abi.t0, r @ abi.ret0
        // ALU immediates (imm8 + imm32 + chained forward constant)
        a += fwdref_defs.ALU_SM
        a -= fwdref_defs.ALU_LG
        a += fwdref_defs.ALU_CHAIN
        // Guard compare immediates
        if a == fwdref_defs.CMP_SM then
            a += fwdref_defs.ALU_SM
        end
        if a <u fwdref_defs.CMP_LG then
            a -= fwdref_defs.ALU_SM
        end
        // d = k immediates (64-bit positive, negative, and :32)
        t = fwdref_defs.MOV_POS
        a += t
        t = fwdref_defs.MOV_NEG
        a += t
        t:32 = fwdref_defs.MOV_POS
        // Logical immediates (64-bit and :32 with unsigned-32 -> signed-8 normalization)
        a &= fwdref_defs.LOG64_MASK
        a |= fwdref_defs.LOG64_BYTE
        a ~= fwdref_defs.LOG64_BYTE
        a:32 &= fwdref_defs.LOG32_MASK
        // Constant shifts (64-bit & :32; count 1 exercises x86 D1 form)
        a <<= fwdref_defs.SH_ONE
        a >>= fwdref_defs.SH_63
        a >>>= fwdref_defs.SH_ONE
        a:32 <<= fwdref_defs.SH_ONE
        a:32 >>= fwdref_defs.SH_31
        a:32 >>>= fwdref_defs.SH_31
        // Memory displacements (disp8 & disp32 on x86; scaled on AArch64)
        t = mem64[b + fwdref_defs.DISP_SM]
        a += t
        t = mem64[b + fwdref_defs.DISP_LG]
        a += t
        // Frame stack spill & addr_stack with forward-referenced offset
        frame locals(buf: u8[16]), align 16
            mem64[stack + frame.buf + fwdref_defs.STK_OFF] = a
            t = mem64[stack + frame.buf + fwdref_defs.STK_OFF]
            addr_stack @b, frame.buf + fwdref_defs.STK_OFF
            a = mem64[b]
        end
        r = a
        ret
    end
