pin_demo:
    ldr x0, [x28, 8]
    ldr w9, [x28]
    cbz x28, .done
    add x0, x0, x0
    str w9, [x28, 16]
.done:
    add x0, x0, x28
    eor w9, w9, w28
    add x0, x0, x9
    ret
