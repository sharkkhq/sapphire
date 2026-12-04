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
    contract copy_z
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x2..x4, flags
        stack_max 0
        stack_net 0
    end
    contract find_substr
        inputs    x0, x1, x2, x3
        outputs   x0, x1
        clobbers  x4..x9, flags
        stack_max 0
        stack_net 0
    end
    contract eq_ci
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x4, flags
        stack_max 0
        stack_net 0
    end
    contract ends_with_ci
        inputs    x0, x1
        outputs   x0
        clobbers  x2..x5, flags
        stack_max 0
        stack_net 0
    end
    contract contains_ci
        inputs    x0, x1
        outputs   x0
        clobbers  x2..x6, flags
        stack_max 0
        stack_net 0
    end
    contract contains_ci_norm
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x6, flags
        stack_max 0
        stack_net 0
    end
    contract path_join
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x2..x9, flags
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
    contract copy_z
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract find_substr
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rsi, rdi, r8..r10, flags
        stack_max 0
        stack_net 0
    end
    contract eq_ci
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract ends_with_ci
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract contains_ci
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rdi, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract contains_ci_norm
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract path_join
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, r8..r11, flags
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

    // copy_z — bounded NUL-terminated copy (always NUL-terminates when cap > 0)
    //   Convention : Single value (x0)
    //   Inputs     : x0=dst, x1=src, x2=cap
    //   Outputs    : x0=bytes written excluding NUL (0 when cap <= 1)
    //   Clobbers   : x0, x2..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads src up to cap-1 bytes or NUL; writes dst[0..written] when cap > 0
    //   Preconds   : valid dst when cap > 0; valid src when cap > 1; dst == src or non-overlapping
    //   Calls      : none (leaf)
    copy_z:
        cbz x2, .cap0
        sub x2, x2, 1
        mov x3, 0
    .lp:
        cmp x3, x2
        b.hs .term
        ldrb w4, [x1, x3]
        cbz w4, .term
        strb w4, [x0, x3]
        add x3, x3, 1
        b .lp
    .term:
        strb wzr, [x0, x3]
        mov x0, x3
        ret
    .cap0:
        mov x0, 0
        ret

    // find_substr — find first occurrence of needle span in haystack span
    //   Convention : Value and success boolean (x0=index, x1=ok; (0,1) for empty needle, (0,0) on miss)
    //   Inputs     : x0=hay_ptr, x1=hay_len, x2=needle_ptr, x3=needle_len
    //   Outputs    : x0=index (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0, x1, x4..x9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads hay and needle spans when 0 < needle_len <= hay_len
    //   Preconds   : valid pointers when lengths > 0
    //   Calls      : none (leaf)
    find_substr:
        cbz x3, .empty
        cmp x3, x1
        b.hi .no
        sub x4, x1, x3
        mov x5, 0
    .outer:
        cmp x5, x4
        b.hi .no
        add x6, x0, x5
        mov x7, 0
    .inner:
        cmp x7, x3
        b.hs .yes
        ldrb w8, [x6, x7]
        ldrb w9, [x2, x7]
        cmp w8, w9
        b.ne .next
        add x7, x7, 1
        b .inner
    .next:
        add x5, x5, 1
        b .outer
    .yes:
        mov x0, x5
        mov x1, 1
        ret
    .empty:
        mov x0, 0
        mov x1, 1
        ret
    .no:
        mov x0, 0
        mov x1, 0
        ret

    // eq_ci — ASCII case-insensitive equality of NUL-terminated strings
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b
    //   Outputs    : x0=1 if equal (ASCII 'A'..'Z' folded to 'a'..'z'), 0 otherwise
    //   Clobbers   : x0..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads a and b up to first mismatch or NUL
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    eq_ci:
    .lp:
        ldrb w2, [x0], 1
        ldrb w3, [x1], 1
        sub w4, w2, 65
        cmp w4, 25
        b.hi .f1
        add w2, w2, 32
    .f1:
        sub w4, w3, 65
        cmp w4, 25
        b.hi .f2
        add w3, w3, 32
    .f2:
        cmp w2, w3
        b.ne .no
        cbnz w2, .lp
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // ends_with_ci — ASCII case-insensitive suffix test on NUL-terminated strings
    //   Convention : Single value (x0)
    //   Inputs     : x0=s, x1=suffix
    //   Outputs    : x0=1 if s ends with suffix (ASCII case-insensitive), 0 otherwise
    //   Clobbers   : x0, x2..x5, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads s and suffix
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    ends_with_ci:
        mov x2, x0
    .slp:
        ldrb w4, [x2]
        cbz w4, .sdone
        add x2, x2, 1
        b .slp
    .sdone:
        mov x3, x1
    .flp:
        ldrb w4, [x3]
        cbz w4, .fdone
        add x3, x3, 1
        b .flp
    .fdone:
        sub x4, x2, x0
        sub x5, x3, x1
        cmp x4, x5
        b.lo .no
        sub x0, x2, x5
        mov x2, x1
    .cmp:
        ldrb w3, [x0], 1
        ldrb w4, [x2], 1
        sub w5, w3, 65
        cmp w5, 25
        b.hi .f1
        add w3, w3, 32
    .f1:
        sub w5, w4, 65
        cmp w5, 25
        b.hi .f2
        add w4, w4, 32
    .f2:
        cmp w3, w4
        b.ne .no
        cbnz w3, .cmp
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // contains_ci — ASCII case-insensitive substring test on NUL-terminated strings
    //   Convention : Single value (x0)
    //   Inputs     : x0=hay, x1=needle
    //   Outputs    : x0=1 if needle occurs in hay (ASCII case-insensitive), 0 otherwise
    //   Clobbers   : x0, x2..x6, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads hay and needle
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    contains_ci:
        ldrb w2, [x1]
        cbz w2, .yes
    .outer:
        ldrb w2, [x0]
        cbz w2, .no
        mov x2, x0
        mov x3, x1
    .inner:
        ldrb w4, [x3], 1
        cbz w4, .yes
        ldrb w5, [x2], 1
        cbz w5, .no
        sub w6, w4, 65
        cmp w6, 25
        b.hi .f1
        add w4, w4, 32
    .f1:
        sub w6, w5, 65
        cmp w6, 25
        b.hi .f2
        add w5, w5, 32
    .f2:
        cmp w4, w5
        b.eq .inner
        add x0, x0, 1
        b .outer
    .yes:
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // contains_ci_norm — separator-ignoring (' ', '-', '_') ASCII case-insensitive substring test
    //   Convention : Single value (x0)
    //   Inputs     : x0=hay, x1=needle
    //   Outputs    : x0=1 if normalized needle occurs in normalized hay, 0 otherwise
    //   Clobbers   : x0..x6, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads hay and needle
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    contains_ci_norm:
    .nskip0:
        ldrb w4, [x1]
        cbz w4, .yes
        cmp w4, 32
        b.eq .nadv0
        cmp w4, 45
        b.eq .nadv0
        cmp w4, 95
        b.ne .outer
    .nadv0:
        add x1, x1, 1
        b .nskip0
    .outer:
        ldrb w5, [x0]
        cbz w5, .no
        cmp w5, 32
        b.eq .hadv0
        cmp w5, 45
        b.eq .hadv0
        cmp w5, 95
        b.ne .try
    .hadv0:
        add x0, x0, 1
        b .outer
    .try:
        mov x2, x0
        mov x3, x1
    .inner:
    .nsk:
        ldrb w4, [x3], 1
        cbz w4, .yes
        cmp w4, 32
        b.eq .nsk
        cmp w4, 45
        b.eq .nsk
        cmp w4, 95
        b.eq .nsk
    .hsk:
        ldrb w5, [x2], 1
        cbz w5, .no
        cmp w5, 32
        b.eq .hsk
        cmp w5, 45
        b.eq .hsk
        cmp w5, 95
        b.eq .hsk
        sub w6, w4, 65
        cmp w6, 25
        b.hi .f1
        add w4, w4, 32
    .f1:
        sub w6, w5, 65
        cmp w6, 25
        b.hi .f2
        add w5, w5, 32
    .f2:
        cmp w4, w5
        b.eq .inner
        add x0, x0, 1
        b .outer
    .yes:
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // path_join — bounded POSIX path concatenation avoiding duplicate '/' at the join seam
    //   Convention : Single value (x0)
    //   Inputs     : x0=dst, x1=dir, x2=name, x3=cap
    //   Outputs    : x0=written length excluding NUL, or 0 on overflow/empty (writes dst[0]=0 on overflow if cap>0)
    //   Clobbers   : x0, x2..x9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads dir and name; writes dst[0..len] on success or dst[0]=0 on overflow (cap > 0)
    //   Preconds   : valid dir/name when cap > 0; dst == dir or non-overlapping with dir/name
    //   Calls      : none (leaf)
    path_join:
        cbz x3, .cap0
        mov x4, 0
    .dl:
        ldrb w7, [x1, x4]
        cbz w7, .dld
        add x4, x4, 1
        b .dl
    .dld:
        mov x5, 0
    .nl:
        ldrb w7, [x2, x5]
        cbz w7, .nld
        add x5, x5, 1
        b .nl
    .nld:
        mov x6, 0
        cbz x4, .chk
        cbz x5, .chk
        mov x6, 1
    .td:
        cbz x4, .tn
        sub x7, x4, 1
        ldrb w8, [x1, x7]
        cmp w8, 47
        b.ne .tn
        mov x4, x7
        b .td
    .tn:
        cbz x5, .chk
        ldrb w8, [x2]
        cmp w8, 47
        b.ne .chk
        add x2, x2, 1
        sub x5, x5, 1
        b .tn
    .chk:
        sub x7, x3, 1
        cmp x4, x7
        b.hi .ovf
        sub x7, x7, x4
        cmp x6, x7
        b.hi .ovf
        sub x7, x7, x6
        cmp x5, x7
        b.hi .ovf
        mov x7, 0
    .cd:
        cmp x7, x4
        b.hs .csep
        ldrb w8, [x1, x7]
        strb w8, [x0, x7]
        add x7, x7, 1
        b .cd
    .csep:
        cbz x6, .cn0
        mov w8, 47
        strb w8, [x0, x7]
        add x7, x7, 1
    .cn0:
        mov x8, 0
    .cn:
        cmp x8, x5
        b.hs .term
        ldrb w9, [x2, x8]
        strb w9, [x0, x7]
        add x7, x7, 1
        add x8, x8, 1
        b .cn
    .term:
        strb wzr, [x0, x7]
        mov x0, x7
        ret
    .ovf:
        strb wzr, [x0]
    .cap0:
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

    // copy_z — bounded NUL-terminated copy (always NUL-terminates when cap > 0)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=dst, rsi=src, rdx=cap
    //   Outputs    : rax=bytes written excluding NUL (0 when cap <= 1)
    //   Clobbers   : rax, rcx, rdx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads src up to cap-1 bytes or NUL; writes dst[0..written] when cap > 0
    //   Preconds   : valid dst when cap > 0; valid src when cap > 1; dst == src or non-overlapping
    //   Calls      : none (leaf)
    copy_z:
        test rdx, rdx
        jz .cap0
        sub rdx, 1
        xor eax, eax
    .lp:
        cmp rax, rdx
        jae .term
        movzx ecx, byte [rsi + rax]
        test ecx, ecx
        jz .term
        mov byte [rdi + rax], cl
        add rax, 1
        jmp .lp
    .term:
        mov byte [rdi + rax], 0
        ret
    .cap0:
        xor eax, eax
        ret

    // find_substr — find first occurrence of needle span in haystack span
    //   Convention : Value and success boolean (rax=index, rdx=ok; (0,1) for empty needle, (0,0) on miss)
    //   Inputs     : rdi=hay_ptr, rsi=hay_len, rdx=needle_ptr, rcx=needle_len
    //   Outputs    : rax=index (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rdx, rsi, rdi, r8..r10, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads hay and needle spans when 0 < needle_len <= hay_len
    //   Preconds   : valid pointers when lengths > 0
    //   Calls      : none (leaf)
    find_substr:
        test rcx, rcx
        jz .empty
        cmp rcx, rsi
        ja .no
        sub rsi, rcx
        xor eax, eax
    .outer:
        cmp rax, rsi
        ja .no
        xor r8d, r8d
    .inner:
        cmp r8, rcx
        jae .yes
        movzx r9d, byte [rdi + r8]
        movzx r10d, byte [rdx + r8]
        cmp r9d, r10d
        jne .next
        add r8, 1
        jmp .inner
    .next:
        add rdi, 1
        add rax, 1
        jmp .outer
    .yes:
        mov edx, 1
        ret
    .empty:
        xor eax, eax
        mov edx, 1
        ret
    .no:
        xor eax, eax
        xor edx, edx
        ret

    // eq_ci — ASCII case-insensitive equality of NUL-terminated strings
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b
    //   Outputs    : rax=1 if equal (ASCII 'A'..'Z' folded to 'a'..'z'), 0 otherwise
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads a and b up to first mismatch or NUL
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    eq_ci:
    .lp:
        movzx eax, byte [rdi]
        movzx ecx, byte [rsi]
        mov edx, eax
        sub edx, 65
        cmp edx, 25
        ja .f1
        add eax, 32
    .f1:
        mov edx, ecx
        sub edx, 65
        cmp edx, 25
        ja .f2
        add ecx, 32
    .f2:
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

    // ends_with_ci — ASCII case-insensitive suffix test on NUL-terminated strings
    //   Convention : Single value (rax)
    //   Inputs     : rdi=s, rsi=suffix
    //   Outputs    : rax=1 if s ends with suffix (ASCII case-insensitive), 0 otherwise
    //   Clobbers   : rax, rcx, rdx, rsi, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads s and suffix
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    ends_with_ci:
        mov rdx, rdi
    .slp:
        movzx eax, byte [rdx]
        test eax, eax
        jz .sdone
        add rdx, 1
        jmp .slp
    .sdone:
        mov r8, rdx
        sub r8, rdi
        mov rcx, rsi
    .flp:
        movzx eax, byte [rcx]
        test eax, eax
        jz .fdone
        add rcx, 1
        jmp .flp
    .fdone:
        sub rcx, rsi
        cmp r8, rcx
        jb .no
        sub rdx, rcx
    .cmp:
        movzx eax, byte [rdx]
        movzx ecx, byte [rsi]
        mov r8d, eax
        sub r8d, 65
        cmp r8d, 25
        ja .f1
        add eax, 32
    .f1:
        mov r8d, ecx
        sub r8d, 65
        cmp r8d, 25
        ja .f2
        add ecx, 32
    .f2:
        cmp eax, ecx
        jne .no
        test eax, eax
        jz .yes
        add rdx, 1
        add rsi, 1
        jmp .cmp
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // contains_ci — ASCII case-insensitive substring test on NUL-terminated strings
    //   Convention : Single value (rax)
    //   Inputs     : rdi=hay, rsi=needle
    //   Outputs    : rax=1 if needle occurs in hay (ASCII case-insensitive), 0 otherwise
    //   Clobbers   : rax, rcx, rdx, rdi, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads hay and needle
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    contains_ci:
        movzx eax, byte [rsi]
        test eax, eax
        jz .yes
    .outer:
        movzx eax, byte [rdi]
        test eax, eax
        jz .no
        mov rdx, rdi
        mov rcx, rsi
    .inner:
        movzx eax, byte [rcx]
        test eax, eax
        jz .yes
        movzx r8d, byte [rdx]
        test r8d, r8d
        jz .no
        mov r9d, eax
        sub r9d, 65
        cmp r9d, 25
        ja .f1
        add eax, 32
    .f1:
        mov r9d, r8d
        sub r9d, 65
        cmp r9d, 25
        ja .f2
        add r8d, 32
    .f2:
        cmp eax, r8d
        jne .next
        add rdx, 1
        add rcx, 1
        jmp .inner
    .next:
        add rdi, 1
        jmp .outer
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // contains_ci_norm — separator-ignoring (' ', '-', '_') ASCII case-insensitive substring test
    //   Convention : Single value (rax)
    //   Inputs     : rdi=hay, rsi=needle
    //   Outputs    : rax=1 if normalized needle occurs in normalized hay, 0 otherwise
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads hay and needle
    //   Preconds   : valid NUL-terminated strings
    //   Calls      : none (leaf)
    contains_ci_norm:
    .nskip0:
        movzx eax, byte [rsi]
        test eax, eax
        jz .yes
        cmp eax, 32
        je .nadv0
        cmp eax, 45
        je .nadv0
        cmp eax, 95
        jne .outer
    .nadv0:
        add rsi, 1
        jmp .nskip0
    .outer:
        movzx eax, byte [rdi]
        test eax, eax
        jz .no
        cmp eax, 32
        je .hadv0
        cmp eax, 45
        je .hadv0
        cmp eax, 95
        jne .try
    .hadv0:
        add rdi, 1
        jmp .outer
    .try:
        mov rdx, rdi
        mov rcx, rsi
    .inner:
    .nsk:
        movzx eax, byte [rcx]
        add rcx, 1
        test eax, eax
        jz .yes
        cmp eax, 32
        je .nsk
        cmp eax, 45
        je .nsk
        cmp eax, 95
        je .nsk
    .hsk:
        movzx r8d, byte [rdx]
        add rdx, 1
        test r8d, r8d
        jz .no
        cmp r8d, 32
        je .hsk
        cmp r8d, 45
        je .hsk
        cmp r8d, 95
        je .hsk
        mov r9d, eax
        sub r9d, 65
        cmp r9d, 25
        ja .f1
        add eax, 32
    .f1:
        mov r9d, r8d
        sub r9d, 65
        cmp r9d, 25
        ja .f2
        add r8d, 32
    .f2:
        cmp eax, r8d
        je .inner
        add rdi, 1
        jmp .outer
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // path_join — bounded POSIX path concatenation avoiding duplicate '/' at the join seam
    //   Convention : Single value (rax)
    //   Inputs     : rdi=dst, rsi=dir, rdx=name, rcx=cap
    //   Outputs    : rax=written length excluding NUL, or 0 on overflow/empty (writes dst[0]=0 on overflow if cap>0)
    //   Clobbers   : rax, rcx, rdx, r8..r11, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads dir and name; writes dst[0..len] on success or dst[0]=0 on overflow (cap > 0)
    //   Preconds   : valid dir/name when cap > 0; dst == dir or non-overlapping with dir/name
    //   Calls      : none (leaf)
    path_join:
        test rcx, rcx
        jz .cap0
        xor r8d, r8d
    .dl:
        movzx eax, byte [rsi + r8]
        test eax, eax
        jz .dld
        add r8, 1
        jmp .dl
    .dld:
        xor r9d, r9d
    .nl:
        movzx eax, byte [rdx + r9]
        test eax, eax
        jz .nld
        add r9, 1
        jmp .nl
    .nld:
        xor r10d, r10d
        test r8, r8
        jz .chk
        test r9, r9
        jz .chk
        mov r10d, 1
    .td:
        test r8, r8
        jz .tn
        lea r11, [r8 - 1]
        movzx eax, byte [rsi + r11]
        cmp eax, 47
        jne .tn
        mov r8, r11
        jmp .td
    .tn:
        test r9, r9
        jz .chk
        movzx eax, byte [rdx]
        cmp eax, 47
        jne .chk
        add rdx, 1
        sub r9, 1
        jmp .tn
    .chk:
        sub rcx, 1
        cmp r8, rcx
        ja .ovf
        sub rcx, r8
        cmp r10, rcx
        ja .ovf
        sub rcx, r10
        cmp r9, rcx
        ja .ovf
        xor eax, eax
    .cd:
        cmp rax, r8
        jae .csep
        movzx ecx, byte [rsi + rax]
        mov byte [rdi + rax], cl
        add rax, 1
        jmp .cd
    .csep:
        test r10, r10
        jz .cn0
        mov byte [rdi + rax], 47
        add rax, 1
    .cn0:
        xor r11d, r11d
    .cn:
        cmp r11, r9
        jae .term
        movzx ecx, byte [rdx + r11]
        mov byte [rdi + rax], cl
        add rax, 1
        add r11, 1
        jmp .cn
    .term:
        mov byte [rdi + rax], 0
        ret
    .ovf:
        mov byte [rdi], 0
    .cap0:
        xor eax, eax
        ret
else
    assert 0
end
end
