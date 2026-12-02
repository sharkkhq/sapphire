// Handwritten AArch64 golden for addr_near

target_fn:
    mov x0, 7
    ret

addr_near_demo:
    adr x9, data_buf
    adr x10, target_fn
    adr x0, .local_data
    ret
.local_data:
    byte "ok", 0
align 8
data_buf:
    qword 0x1122334455667788
