bits 64
read_state_field:
    mov rax, qword [r15 + 16]
    add rax, r15
    ret
