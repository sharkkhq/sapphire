// Native x86-64 golden for strlen (30 bytes, per docs/portable-assembly.md)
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
    mov rax, rsi
    ret
