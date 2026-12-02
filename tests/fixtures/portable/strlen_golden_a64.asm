// Handwritten native AArch64 golden for strlen (9 instructions, 36 bytes)
strlen:
    mov x1, x0
    ldrb w2, [x1]
    cbz x2, .done
.loop:
    add x1, x1, 1
    ldrb w2, [x1]
    cbnz x2, .loop
.done:
    sub x1, x1, x0
    mov x0, x1
    ret
