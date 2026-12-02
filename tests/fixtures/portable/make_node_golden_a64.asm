// Handwritten AArch64 golden for make_node (ported from src/expr.asm:4-19)

EX_KIND = 0
EX_LINE = 8
EX_FILE = 56
EX_SIZE = 64

make_node:
    sub sp, sp, 32
    stp x30, x19, [sp, 8]
    str x20, [sp, 24]
    mov x19, x0
    mov x20, x1
    str x2, [sp]
    mov x0, EX_SIZE
    bl alloc_node
    ldr x2, [sp]
    str x19, [x0, EX_KIND]
    str x20, [x0, EX_LINE]
    str x2, [x0, EX_FILE]
    ldr x20, [sp, 24]
    ldp x30, x19, [sp, 8]
    add sp, sp, 32
    ret

alloc_node:
    adr x0, node_pool
    ret

align 8
node_pool:
    fill 64, 0
