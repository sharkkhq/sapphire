// Golden x86-64 expansion for core_ops_ext.asm (--abi sysv_x64)
// a=rdi, b=rsi, t0=r10, t1=r11, out=rax
bits 64
core_ops_ext:
    and rdi, 0xff
    and rdi, -8
    and rdi, -8
    or rdi, 0x80
    xor rdi, 0x7fffffff
    and rdi, 0x3f

    and esi, -0x80000000
    or esi, -0x10000
    xor esi, -8
    and esi, 0x0f0f0f0f

    imul rdi, rsi
    imul edi, esi
    imul rdi, rsi

    neg rdi
    neg edi
    not rsi
    not esi

    sar rdi, 1
    sar rdi, 63
    sar esi, 1
    sar esi, 31

    movsx r10, dil
    movsx r11, si
    movsxd r10, r11d
    movsx r10d, dil
    movsx r11d, si
    movzx r10d, dil
    movzx r11d, si
    movzx r10d, dil
    movzx r11d, si

    add r10, r11
    mov rax, r10
    ret
