// Deliberately broken x86-64 strlen: returns len + 1 (off-by-one)
bits 64
strlen:
    mov rsi, rdi
    movzx edx, byte [rsi]
    test rdx, rdx
    jz .done
.loop:
    add rsi, 1
    movzx edx, byte [rsi]
    test rdx, rdx
    jnz .loop
.done:
    sub rsi, rdi
    lea rax, [rsi + 1]
    ret
