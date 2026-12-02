// Handwritten x86-64 golden for invoke_ind (SysV AMD64)
bits 64

add_leaf:
    add rsi, rdi
    mov rax, rsi
    ret

call_ind_demo:
    sub rsp, 8
    lea r10, [rel add_leaf]
    call r10
    add rsp, 8
    ret

tail_ind_demo:
    lea r10, [rel add_leaf]
    jmp r10
