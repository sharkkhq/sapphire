// Golden AArch64 expansion for core_ops_ext.asm (--abi aapcs64)
// a=x0, b=x1, t0=x9, t1=x10, out=x0
core_ops_ext:
    and x0, x0, 0xff
    and x0, x0, -8
    and x0, x0, -8
    orr x0, x0, 0x80
    eor x0, x0, 0x7fffffff
    and x0, x0, 0x3f

    and w1, w1, -0x80000000
    orr w1, w1, -0x10000
    eor w1, w1, -8
    and w1, w1, 0x0f0f0f0f

    mul x0, x0, x1
    mul w0, w0, w1
    mul x0, x0, x1

    neg x0, x0
    neg w0, w0
    mvn x1, x1
    mvn w1, w1

    asr x0, x0, 1
    asr x0, x0, 63
    asr w1, w1, 1
    asr w1, w1, 31

    sxtb x9, w0
    sxth x10, w1
    sxtw x9, w10
    sxtb w9, w0
    sxth w10, w1
    uxtb w9, w0
    uxth w10, w1
    uxtb w9, w0
    uxth w10, w1

    add x9, x9, x10
    mov x0, x9
    ret
