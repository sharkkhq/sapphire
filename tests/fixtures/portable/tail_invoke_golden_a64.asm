// Handwritten AArch64 golden for tail_invoke

add_leaf:
    add x1, x1, x0
    mov x0, x1
    ret

tail_add:
    b add_leaf
