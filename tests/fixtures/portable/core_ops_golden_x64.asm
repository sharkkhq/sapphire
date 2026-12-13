// Handwritten x86-64 golden for core_ops.asm
bits 64
core_ops:
    mov r10, rdi
    mov r10d, 0
    mov r10d, 65535
    mov r10, -65536
    mov r10d, 42
    mov r10d, esi

    add r10, rsi
    sub r10, rdx
    and r10, rcx
    or r10, rdi
    xor r10, rsi
    add r10, 4095
    sub r10, 0
    add r10d, edx
    add r10d, 123

    shl r10, 1
    shr r10, 63
    shl r10d, 1
    shr r10d, 31

    movzx edx, byte [rdi]
    movzx edx, word [rdi + 2]
    mov edx, dword [rdi + 4]
    mov rdx, qword [rdi + 8]
    movsx rdx, byte [rdi + 1]
    movsx rdx, word [rdi + 2]
    movsxd rdx, dword [rdi + 4]
    mov edx, dword [rdi + rsi]
    mov rdx, qword [rdi + rsi * 8]
    mov byte [rdi], dl
    mov word [rdi + 2], dx
    mov dword [rdi + 4], edx
    mov qword [rdi + rsi * 8], rdx

    cmp r10, 100
    jae .elif
    add r10, 1
    jmp .endif
.elif:
    test r10d, r10d
    jnz .else
    add r10, 2
    jmp .endif
.else:
    sub r10, 1
.endif:

.wtop:
    cmp rsi, 0
    jbe .wend
    sub rsi, 1
    jmp .wtop
.wend:

.rtop:
    add r10, 1
    cmp r10, rdx
    jl .rtop

    xor r10, r10
    mov rax, r10
    ret
