// Handwritten AArch64 golden for addr_stack

addr_stack_demo:
    sub sp, sp, 32
    add x9, sp, 0
    add x10, sp, 8
    str x0, [x9]
    str x0, [x10]
    add x9, sp, 16
    str x0, [x9]
    ldr x0, [x10]
    ldr x9, [x9]
    add x0, x0, x9
    add sp, sp, 32
    ret
