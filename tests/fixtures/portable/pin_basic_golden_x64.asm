bits 64
pin_demo:
    mov rax, qword [r15 + 8]
    mov r10d, dword [r15]
    test r15, r15
    jz .done
    add rax, rsi
    mov dword [r15 + 16], r10d
.done:
    add rax, r15
    xor r10d, r15d
    add rax, r10
    ret
