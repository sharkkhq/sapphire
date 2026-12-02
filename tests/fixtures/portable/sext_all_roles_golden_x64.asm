// Golden x86-64 for sext_all_roles.asm (--abi sysv_x64)
bits 64
sext_all_roles:
    movsx r10, dil
    movsx r10, sil
    movsx r10, dl
    movsx r10, cl
    movsx r10, r8b
    movsx r10, r9b
    movsx r10, al
    movsx r10, dl
    movsx r10, r10b
    movsx r10, r11b
    movsx r10, bl
    movsx r10, bpl
    movsx r10, r12b
    movsx r10, r13b
    movsx r10, r14b
    movsx r10, r15b

    movsx r11, di
    movsx r11, si
    movsx r11, bp
    movsx r11, r8w
    movsx r11, r12w
    movsx r11, r15w

    movsxd r11, edi
    movsxd r11, esi
    movsxd r11, ebp
    movsxd r11, r15d

    movzx eax, dil
    movzx eax, sil
    movzx eax, bpl
    movzx eax, r15b

    ret
