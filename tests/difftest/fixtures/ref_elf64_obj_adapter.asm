// Reference AArch64 wrapper appended to tests/difftest/ref/elf64_obj_a64.asm
align 4
ref_push_sym:
    stp x29, x30, [sp, -16]!
    mov x9, x1
    ldr x1, [x9, 0]     // PSA_NAME
    ldr x2, [x9, 8]     // PSA_INFO
    ldr x3, [x9, 16]    // PSA_OTHER
    ldr x4, [x9, 24]    // PSA_SHNDX
    ldr x5, [x9, 32]    // PSA_VALUE
    ldr x6, [x9, 40]    // PSA_SIZE
    bl push_sym
    ldp x29, x30, [sp], 16
    ret
