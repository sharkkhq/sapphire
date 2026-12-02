// Handwritten AArch64 golden for tests/fixtures/portable/copy_elide.asm
elide_basic:
    // r0 := a0 elided (x0 == x0)
    // a0 := r0 elided (x0 == x0)
    mov x1, x0
    // state := state elided (x28 == x28)
    mov x1, x28
    ret

elide_w32:
    mov w1, w0
    mov w0, w0
    mov w0, w0
    ret

elide_frame:
    sub sp, sp, 16
    str x30, [sp]
    bl elide_basic
    // a0 := r0 elided (x0 == x0)
    bl elide_basic
    ldr x30, [sp]
    add sp, sp, 16
    ret
