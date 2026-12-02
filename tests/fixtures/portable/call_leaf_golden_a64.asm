// Handwritten AArch64 golden for call_leaf

add_leaf:
    add x1, x1, x0
    mov x0, x1
    ret

call_leaf:
    sub sp, sp, 16
    str x30, [sp]
    bl add_leaf
    ldr x30, [sp]
    add sp, sp, 16
    ret
