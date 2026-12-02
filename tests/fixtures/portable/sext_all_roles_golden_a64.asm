// Golden AArch64 for sext_all_roles.asm (--abi aapcs64)
sext_all_roles:
    sxtb x9, w0
    sxtb x9, w1
    sxtb x9, w2
    sxtb x9, w3
    sxtb x9, w4
    sxtb x9, w5
    sxtb x9, w0
    sxtb x9, w1
    sxtb x9, w9
    sxtb x9, w10
    sxtb x9, w19
    sxtb x9, w20
    sxtb x9, w21
    sxtb x9, w22
    sxtb x9, w23
    sxtb x9, w24

    sxth x10, w0
    sxth x10, w1
    sxth x10, w20
    sxth x10, w4
    sxth x10, w21
    sxth x10, w24

    sxtw x10, w0
    sxtw x10, w1
    sxtw x10, w20
    sxtw x10, w24

    uxtb w0, w0
    uxtb w0, w1
    uxtb w0, w20
    uxtb w0, w24

    ret
