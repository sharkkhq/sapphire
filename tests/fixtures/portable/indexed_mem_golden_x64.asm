// Handwritten x86-64 golden for indexed_mem (SysV AMD64)
bits 64

indexed_mem:
    mov byte [rdi + rsi], dl
    mov word [rdi + rsi * 2], dx
    mov dword [rdi + rsi * 4], edx
    mov qword [rdi + rsi * 8], rdx
    mov qword [rdi + 16], rdx
    movzx ecx, byte [rdi + rsi]
    movzx r10d, word [rdi + rsi * 2]
    mov ecx, dword [rdi + rsi * 4]
    mov r10, qword [rdi + rsi * 8]
    mov rax, r10
    ret
