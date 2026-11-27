// std/str.asm — Layer 1: Freestanding NUL-terminated and span string routines
// Dependencies: none (genuinely freestanding)
// Regions: text

if_arch x86
    bits 64
end

if_arch aarch64
    contract len
        inputs    x0
        outputs   x0
        clobbers  x1, x2, flags
        stack_max 0
        stack_net 0
    end
    contract cmp
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x3, flags
        stack_max 0
        stack_net 0
    end
    contract eq
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x3, flags
        stack_max 0
        stack_net 0
    end
    contract find_byte
        inputs    x0, x1, x2
        outputs   x0, x1
        clobbers  x2..x4, flags
        stack_max 0
        stack_net 0
    end
    contract span_eq
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x5, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract len
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract cmp
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract eq
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract find_byte
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract span_eq
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rdx, rsi, rdi, r8, r9, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    align 4
    // len — compute byte length of NUL-terminated string
    //   Convention : Single value (x0)
    //   Inputs     : x0=cstr
    //   Outputs    : x0=length (bytes before NUL)
    //   Clobbers   : x0..x2, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [cstr, cstr+len]
    //   Preconds   : cstr must be valid and NUL-terminated
    //   Calls      : none (leaf)
    len:
        mov x1, x0
    .lp:
        ldrb w2, [x1]
        cbz w2, .done
        add x1, x1, 1
        b .lp
    .done:
        sub x0, x1, x0
        ret

    // cmp — unsigned byte-wise lexicographical comparison of NUL-terminated strings
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b
    //   Outputs    : x0=<0 if a<b, 0 if a==b, >0 if a>b
    //   Clobbers   : x0..x3, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads a and b up to first mismatch or NUL
    //   Preconds   : a and b must be valid NUL-terminated strings
    //   Calls      : none (leaf)
    cmp:
    .lp:
        ldrb w2, [x0], 1
        ldrb w3, [x1], 1
        cmp w2, w3
        b.ne .diff
        cbnz w2, .lp
        mov x0, 0
        ret
    .diff:
        sub x0, x2, x3
        ret

    // eq — test equality of NUL-terminated strings
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b
    //   Outputs    : x0=1 if equal, 0 otherwise
    //   Clobbers   : x0..x3, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads a and b up to first mismatch or NUL
    //   Preconds   : a and b must be valid NUL-terminated strings
    //   Calls      : none (leaf)
    eq:
    .lp:
        ldrb w2, [x0], 1
        ldrb w3, [x1], 1
        cmp w2, w3
        b.ne .no
        cbnz w2, .lp
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // find_byte — find first occurrence of byte_val in span [ptr, ptr+len)
    //   Convention : Value and success boolean (x0=index, x1=ok; 1=found, 0=not found with x0=0)
    //   Inputs     : x0=ptr, x1=len, x2=byte_val (low 8 bits)
    //   Outputs    : x0=index (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    find_byte:
        and w2, w2, 0xff
        mov x3, 0
    .lp:
        cmp x3, x1
        b.hs .not_found
        ldrb w4, [x0, x3]
        cmp w4, w2
        b.eq .found
        add x3, x3, 1
        b .lp
    .found:
        mov x0, x3
        mov x1, 1
        ret
    .not_found:
        mov x0, 0
        mov x1, 0
        ret

    // span_eq — test byte equality of two length-delimited byte spans
    //   Convention : Single value (x0)
    //   Inputs     : x0=a_ptr, x1=a_len, x2=b_ptr, x3=b_len
    //   Outputs    : x0=1 if equal, 0 otherwise
    //   Clobbers   : x0..x5, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a_ptr, a_ptr+a_len) and [b_ptr, b_ptr+b_len) if lengths match
    //   Preconds   : valid pointers when lengths > 0
    //   Calls      : none (leaf)
    span_eq:
        cmp x1, x3
        b.ne .no
    .w8:
        cmp x1, 8
        b.lo .b1
        ldr x4, [x0], 8
        ldr x5, [x2], 8
        cmp x4, x5
        b.ne .no
        sub x1, x1, 8
        b .w8
    .b1:
        cbz x1, .yes
        ldrb w4, [x0], 1
        ldrb w5, [x2], 1
        cmp w4, w5
        b.ne .no
        sub x1, x1, 1
        b .b1
    .yes:
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

elseif_arch x86_64
    // len — compute byte length of NUL-terminated string
    //   Convention : Single value (rax)
    //   Inputs     : rdi=cstr
    //   Outputs    : rax=length (bytes before NUL)
    //   Clobbers   : rax, rcx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [cstr, cstr+len]
    //   Preconds   : cstr must be valid and NUL-terminated
    //   Calls      : none (leaf)
    len:
        mov rax, rdi
    .lp:
        movzx ecx, byte [rax]
        test ecx, ecx
        jz .done
        add rax, 1
        jmp .lp
    .done:
        sub rax, rdi
        ret

    // cmp — unsigned byte-wise lexicographical comparison of NUL-terminated strings
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b
    //   Outputs    : rax=<0 if a<b, 0 if a==b, >0 if a>b
    //   Clobbers   : rax, rcx, rdi, rsi, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads a and b up to first mismatch or NUL
    //   Preconds   : a and b must be valid NUL-terminated strings
    //   Calls      : none (leaf)
    cmp:
    .lp:
        movzx eax, byte [rdi]
        movzx ecx, byte [rsi]
        cmp eax, ecx
        jne .diff
        test eax, eax
        jz .same
        add rdi, 1
        add rsi, 1
        jmp .lp
    .diff:
        sub rax, rcx
        ret
    .same:
        xor eax, eax
        ret

    // eq — test equality of NUL-terminated strings
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b
    //   Outputs    : rax=1 if equal, 0 otherwise
    //   Clobbers   : rax, rcx, rdi, rsi, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads a and b up to first mismatch or NUL
    //   Preconds   : a and b must be valid NUL-terminated strings
    //   Calls      : none (leaf)
    eq:
    .lp:
        movzx eax, byte [rdi]
        movzx ecx, byte [rsi]
        cmp eax, ecx
        jne .no
        test eax, eax
        jz .yes
        add rdi, 1
        add rsi, 1
        jmp .lp
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // find_byte — find first occurrence of byte_val in span [ptr, ptr+len)
    //   Convention : Value and success boolean (rax=index, rdx=ok; 1=found, 0=not found with rax=0)
    //   Inputs     : rdi=ptr, rsi=len, rdx=byte_val (low 8 bits)
    //   Outputs    : rax=index (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    find_byte:
        movzx r8d, dl
        xor eax, eax
    .lp:
        cmp rax, rsi
        jae .not_found
        movzx ecx, byte [rdi + rax]
        cmp ecx, r8d
        je .found
        add rax, 1
        jmp .lp
    .found:
        mov edx, 1
        ret
    .not_found:
        xor eax, eax
        xor edx, edx
        ret

    // span_eq — test byte equality of two length-delimited byte spans
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a_ptr, rsi=a_len, rdx=b_ptr, rcx=b_len
    //   Outputs    : rax=1 if equal, 0 otherwise
    //   Clobbers   : rax, rdx, rdi, rsi, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a_ptr, a_ptr+a_len) and [b_ptr, b_ptr+b_len) if lengths match
    //   Preconds   : valid pointers when lengths > 0
    //   Calls      : none (leaf)
    span_eq:
        cmp rsi, rcx
        jne .no
    .w8:
        cmp rsi, 8
        jb .b1
        mov r8, qword [rdi]
        mov r9, qword [rdx]
        cmp r8, r9
        jne .no
        add rdi, 8
        add rdx, 8
        sub rsi, 8
        jmp .w8
    .b1:
        test rsi, rsi
        jz .yes
        movzx r8d, byte [rdi]
        movzx r9d, byte [rdx]
        cmp r8d, r9d
        jne .no
        add rdi, 1
        add rdx, 1
        sub rsi, 1
        jmp .b1
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret
else
    assert 0
end
end
