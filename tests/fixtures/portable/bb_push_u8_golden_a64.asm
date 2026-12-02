// Handwritten AArch64 golden for bb_push_u8 (matches src/elf64_obj.asm:107-113 byte-for-byte)

BB_PTR = 0
BB_LEN = 8

bb_push_u8:
    ldr x2, [x0, BB_PTR]
    ldr x3, [x0, BB_LEN]
    strb w1, [x2, x3]
    add x3, x3, 1
    str x3, [x0, BB_LEN]
    ret
