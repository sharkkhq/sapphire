// Handwritten x86-64 golden for tail_invoke (SysV AMD64)
bits 64

add_leaf:
    add rsi, rdi
    mov rax, rsi
    ret

tail_add:
    jmp add_leaf
