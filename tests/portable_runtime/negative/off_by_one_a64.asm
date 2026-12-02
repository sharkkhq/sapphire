// Deliberately broken AArch64 strlen: returns len + 1 (off-by-one)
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
    add x0, x1, 1
    ret
