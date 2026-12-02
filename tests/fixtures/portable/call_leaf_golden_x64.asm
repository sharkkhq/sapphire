// Handwritten x86-64 golden for call_leaf (SysV AMD64)
bits 64

add_leaf:
    add rsi, rdi
    mov rax, rsi
    ret

call_leaf:
    sub rsp, 8
    call add_leaf
    add rsp, 8
    ret
