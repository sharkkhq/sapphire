// Handwritten AArch64 golden for indexed_mem

indexed_mem:
    strb w2, [x0, x1]
    strh w2, [x0, x1, lsl 1]
    str w2, [x0, x1, lsl 2]
    str x2, [x0, x1, lsl 3]
    str x2, [x0, 16]
    ldrb w3, [x0, x1]
    ldrh w9, [x0, x1, lsl 1]
    ldr w3, [x0, x1, lsl 2]
    ldr x9, [x0, x1, lsl 3]
    mov x0, x9
    ret
