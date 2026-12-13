// Handwritten x86-64 golden for addr_near (SysV AMD64)
bits 64

target_fn:
    mov eax, 7
    ret

addr_near_demo:
    lea r10, [rel data_buf]
    lea r11, [rel target_fn]
    lea rax, [rel .local_data]
    ret
.local_data:
    byte "ok", 0
align 8
data_buf:
    qword 0x1122334455667788
