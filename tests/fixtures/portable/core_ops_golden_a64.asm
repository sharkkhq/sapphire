// Handwritten AArch64 golden for core_ops.asm
core_ops:
    mov x9, x0
    mov x9, 0
    mov x9, 65535
    mov x9, -65536
    mov w9, 42
    mov w9, w1

    add x9, x9, x1
    sub x9, x9, x2
    and x9, x9, x3
    orr x9, x9, x0
    eor x9, x9, x1
    add x9, x9, 4095
    sub x9, x9, 0
    add w9, w9, w2
    add w9, w9, 123

    lsl x9, x9, 1
    lsr x9, x9, 63
    lsl w9, w9, 1
    lsr w9, w9, 31

    ldrb w2, [x0]
    ldrh w2, [x0, 2]
    ldr w2, [x0, 4]
    ldr x2, [x0, 8]
    ldrsb x2, [x0, 1]
    ldrsh x2, [x0, 2]
    ldrsw x2, [x0, 4]
    ldr w2, [x0, x1]
    ldr x2, [x0, x1, lsl 3]
    strb w2, [x0]
    strh w2, [x0, 2]
    str w2, [x0, 4]
    str x2, [x0, x1, lsl 3]

    cmp x9, 100
    b.hs .elif
    add x9, x9, 1
    b .endif
.elif:
    cbnz w9, .else
    add x9, x9, 2
    b .endif
.else:
    sub x9, x9, 1
.endif:

.wtop:
    cmp x1, 0
    b.ls .wend
    sub x1, x1, 1
    b .wtop
.wend:

.rtop:
    add x9, x9, 1
    cmp x9, x2
    b.lt .rtop

    eor x9, x9, x9
    mov x0, x9
    ret
