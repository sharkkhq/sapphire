// Handwritten x86-64 golden for tests/fixtures/portable/copy_elide.asm
bits 64
elide_basic:
    mov rax, rdi
    mov rdi, rax
    mov rsi, rdi
    // state := state elided (r15 == r15)
    mov rsi, r15
    ret

elide_w32:
    mov esi, edi
    mov eax, edi
    mov eax, eax
    ret

elide_frame:
    sub rsp, 8
    call elide_basic
    mov rdi, rax
    call elide_basic
    add rsp, 8
    ret
