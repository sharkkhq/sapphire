// Deliberately broken AArch64 strlen: reads 1 byte past NUL (must SIGSEGV on PROT_NONE guard page)
strlen:
    mov x1, x0
    ldrb w2, [x1]
    cbz x2, .done
.loop:
    add x1, x1, 1
    ldrb w2, [x1]
    cbnz x2, .loop
.done:
    ldrb w2, [x1, 1]
    sub x1, x1, x0
    mov x0, x1
    ret
