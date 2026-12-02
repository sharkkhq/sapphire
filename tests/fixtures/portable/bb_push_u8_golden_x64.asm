// Handwritten x86-64 golden for bb_push_u8 (SysV AMD64)
bits 64

BB_PTR = 0
BB_LEN = 8

bb_push_u8:
    mov rdx, qword [rdi + BB_PTR]
    mov rcx, qword [rdi + BB_LEN]
    mov byte [rdx + rcx], sil
    add rcx, 1
    mov qword [rdi + BB_LEN], rcx
    ret
