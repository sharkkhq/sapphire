// Deliberately broken x86-64 strlen: reads 1 byte past NUL (must SIGSEGV on PROT_NONE guard page)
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
    movzx edx, byte [rsi + 1]
    sub rsi, rdi
    mov rax, rsi
    ret
