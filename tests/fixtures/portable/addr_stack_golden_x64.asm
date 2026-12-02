// Handwritten x86-64 golden for addr_stack (SysV AMD64)
bits 64

addr_stack_demo:
    sub rsp, 40
    lea r10, [rsp]
    lea r11, [rsp + 8]
    mov qword [r10], rdi
    mov qword [r11], rdi
    lea r10, [rsp + 16]
    mov qword [r10], rdi
    mov rax, qword [r11]
    mov r10, qword [r10]
    add rax, r10
    add rsp, 40
    ret
