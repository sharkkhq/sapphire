// Handwritten AArch64 golden for invoke_ind

add_leaf:
    add x1, x1, x0
    mov x0, x1
    ret

call_ind_demo:
    sub sp, sp, 16
    str x30, [sp]
    adr x9, add_leaf
    blr x9
    ldr x30, [sp]
    add sp, sp, 16
    ret

tail_ind_demo:
    adr x9, add_leaf
    br x9
