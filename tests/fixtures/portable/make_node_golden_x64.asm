// Handwritten x86-64 golden for make_node (SysV AMD64)
bits 64

EX_KIND = 0
EX_LINE = 8
EX_FILE = 56
EX_SIZE = 64

make_node:
    push rbx
    push rbp
    sub rsp, 24
    mov rbx, rdi
    mov rbp, rsi
    mov qword [rsp], rdx
    mov edi, EX_SIZE
    call alloc_node
    mov rdx, qword [rsp]
    mov qword [rax + EX_KIND], rbx
    mov qword [rax + EX_LINE], rbp
    mov qword [rax + EX_FILE], rdx
    add rsp, 24
    pop rbp
    pop rbx
    ret

alloc_node:
    lea rax, [rel node_pool]
    ret

align 8
node_pool:
    fill 64, 0
