// std/mem.asm — Layer 1: Freestanding memory operations
// Dependencies: none (genuinely freestanding)
// Regions: text

if_arch x86
    bits 64
end

if_arch aarch64
    contract copy
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x5, flags
        stack_max 0
        stack_net 0
    end
    contract set
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x5, flags
        stack_max 0
        stack_net 0
    end
    contract zero
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x4, flags
        stack_max 0
        stack_net 0
    end
    contract cmp
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x4, flags
        stack_max 0
        stack_net 0
    end
    contract eq
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x4, flags
        stack_max 0
        stack_net 0
    end
    contract ct_eq
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x5, flags
        stack_max 0
        stack_net 0
    end
    contract secure_zero
        inputs    x0, x1
        outputs   none
        clobbers  x0, x1
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract copy
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract set
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdi, r8
        stack_max 0
        stack_net 0
    end
    contract zero
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract cmp
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract eq
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract ct_eq
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract secure_zero
        inputs    rdi, rsi
        outputs   none
        clobbers  rdi, rsi, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    align 4
    // copy — copy len bytes from non-overlapping [src, src+len) to [dst, dst+len)
    //   Convention : Single value (x0)
    //   Inputs     : x0=dst, x1=src, x2=len
    //   Outputs    : x0=dst
    //   Clobbers   : x1..x5, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [src, src+len), writes [dst, dst+len)
    //   Preconds   : ranges must not overlap; valid pointers when len > 0
    //   Calls      : none (leaf)
    copy:
        mov x3, x0
        mov x4, x0
    .w8:
        cmp x2, 8
        b.lo .b1
        ldr x5, [x1], 8
        str x5, [x4], 8
        sub x2, x2, 8
        b .w8
    .b1:
        cbz x2, .done
        ldrb w5, [x1], 1
        strb w5, [x4], 1
        sub x2, x2, 1
        b .b1
    .done:
        mov x0, x3
        ret

    // set — fill [dst, dst+len) with low 8 bits of byte_val
    //   Convention : Single value (x0)
    //   Inputs     : x0=dst, x1=byte_val, x2=len
    //   Outputs    : x0=dst
    //   Clobbers   : x1..x5, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [dst, dst+len)
    //   Preconds   : valid dst when len > 0
    //   Calls      : none (leaf)
    set:
        mov x3, x0
        mov x4, x0
        and x1, x1, 0xff
        orr x5, x1, x1, lsl 8
        orr x5, x5, x5, lsl 16
        orr x5, x5, x5, lsl 32
    .w8:
        cmp x2, 8
        b.lo .b1
        str x5, [x4], 8
        sub x2, x2, 8
        b .w8
    .b1:
        cbz x2, .done
        strb w1, [x4], 1
        sub x2, x2, 1
        b .b1
    .done:
        mov x0, x3
        ret

    // zero — zero-fill [dst, dst+len)
    //   Convention : Single value (x0)
    //   Inputs     : x0=dst, x1=len
    //   Outputs    : x0=dst
    //   Clobbers   : x1..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [dst, dst+len)
    //   Preconds   : valid dst when len > 0
    //   Calls      : none (leaf)
    zero:
        mov x3, x0
        mov x4, x0
    .w8:
        cmp x1, 8
        b.lo .b1
        str xzr, [x4], 8
        sub x1, x1, 8
        b .w8
    .b1:
        cbz x1, .done
        strb wzr, [x4], 1
        sub x1, x1, 1
        b .b1
    .done:
        mov x0, x3
        ret

    // cmp — unsigned byte-wise lexicographical comparison of [a, a+len) and [b, b+len)
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b, x2=len
    //   Outputs    : x0=<0 if a<b, 0 if a==b, >0 if a>b (signed i64 difference of first differing bytes)
    //   Clobbers   : x0..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a, a+len), [b, b+len)
    //   Preconds   : valid pointers when len > 0
    //   Calls      : none (leaf)
    cmp:
    .lp:
        cbz x2, .same
        ldrb w3, [x0], 1
        ldrb w4, [x1], 1
        cmp w3, w4
        b.ne .diff
        sub x2, x2, 1
        b .lp
    .diff:
        sub x0, x3, x4
        ret
    .same:
        mov x0, 0
        ret

    // eq — test byte equality of [a, a+len) and [b, b+len)
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b, x2=len
    //   Outputs    : x0=1 if equal, 0 otherwise
    //   Clobbers   : x0..x4, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a, a+len), [b, b+len)
    //   Preconds   : valid pointers when len > 0
    //   Calls      : none (leaf)
    eq:
    .w8:
        cmp x2, 8
        b.lo .b1
        ldr x3, [x0], 8
        ldr x4, [x1], 8
        cmp x3, x4
        b.ne .no
        sub x2, x2, 8
        b .w8
    .b1:
        cbz x2, .yes
        ldrb w3, [x0], 1
        ldrb w4, [x1], 1
        cmp w3, w4
        b.ne .no
        sub x2, x2, 1
        b .b1
    .yes:
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // ct_eq — constant-time byte equality of [a, a+len) and [b, b+len)
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b, x2=len
    //   Outputs    : x0=1 if equal, 0 otherwise
    //   Clobbers   : x0..x5, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a, a+len), [b, b+len) (linear, no early exit)
    //   Preconds   : valid pointers when len > 0
    //   Calls      : none (leaf)
    ct_eq:
        mov w5, 0
    .lp:
        cbz x2, .done
        ldrb w3, [x0], 1
        ldrb w4, [x1], 1
        eor w3, w3, w4
        orr w5, w5, w3
        sub x2, x2, 1
        b .lp
    .done:
        mov w3, 0
        mov w4, 0
        cmp w5, 0
        cset x0, eq
        mov w5, 0
        cmp w0, 0
        ret

    // secure_zero — guaranteed byte-wise zero-fill of [dst, dst+len)
    //   Convention : Void (none)
    //   Inputs     : x0=dst, x1=len
    //   Outputs    : none
    //   Clobbers   : x0, x1
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [dst, dst+len)
    //   Preconds   : valid dst when len > 0
    //   Calls      : none (leaf)
    secure_zero:
    .lp:
        cbz x1, .done
        strb wzr, [x0], 1
        sub x1, x1, 1
        b .lp
    .done:
        ret

elseif_arch x86_64
    // copy — copy len bytes from non-overlapping [src, src+len) to [dst, dst+len)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=dst, rsi=src, rdx=len
    //   Outputs    : rax=dst
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [src, src+len), writes [dst, dst+len)
    //   Preconds   : DF==0 (SysV AMD64); ranges must not overlap; valid pointers when len > 0
    //   Calls      : none (leaf)
    copy:
        mov rax, rdi
        cmp rdx, 64
        ja .mid_or_lg
        // Fast <=64B GP path (avoids rep movsb microcode startup penalty)
        cmp rdx, 8
        jb .lt8
        cmp rdx, 16
        jbe .le16
    .w16:
        mov rcx, qword [rsi]
        mov qword [rdi], rcx
        mov rcx, qword [rsi + 8]
        mov qword [rdi + 8], rcx
        add rsi, 16
        add rdi, 16
        sub rdx, 16
        cmp rdx, 16
        ja .w16
        cmp rdx, 8
        jae .le16
        mov rcx, qword [rsi + rdx - 8]
        mov qword [rdi + rdx - 8], rcx
        ret
    .le16:
        mov rcx, qword [rsi]
        mov qword [rdi], rcx
        mov rcx, qword [rsi + rdx - 8]
        mov qword [rdi + rdx - 8], rcx
        ret
    .lt8:
        cmp rdx, 4
        jb .lt4
        mov ecx, dword [rsi]
        mov dword [rdi], ecx
        mov ecx, dword [rsi + rdx - 4]
        mov dword [rdi + rdx - 4], ecx
        ret
    .lt4:
        test rdx, rdx
        jz .done
        movzx ecx, byte [rsi]
        mov byte [rdi], cl
        cmp rdx, 2
        jb .done
        movzx ecx, word [rsi + rdx - 2]
        mov word [rdi + rdx - 2], cx
    .done:
        ret
    .mid_or_lg:
        cmp rdx, 65536
        ja .lg32
        // L1/L2 ERMS sweet spot (65..65536 B)
        mov rcx, rdx
        rep movsb
        ret
    .lg32:
        // >64 KiB: 32B-unrolled GP copy (avoids Zen 4 ERMS L3/DRAM dropoff)
        cmp rdx, 32
        jb .lg_tail
        mov rcx, qword [rsi]
        mov qword [rdi], rcx
        mov rcx, qword [rsi + 8]
        mov qword [rdi + 8], rcx
        mov rcx, qword [rsi + 16]
        mov qword [rdi + 16], rcx
        mov rcx, qword [rsi + 24]
        mov qword [rdi + 24], rcx
        add rsi, 32
        add rdi, 32
        sub rdx, 32
        jmp .lg32
    .lg_tail:
        mov rcx, rdx
        rep movsb
        ret

    // set — fill [dst, dst+len) with low 8 bits of byte_val
    //   Convention : Single value (rax)
    //   Inputs     : rdi=dst, rsi=byte_val, rdx=len
    //   Outputs    : rax=dst
    //   Clobbers   : rax, rcx, rdi, r8
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [dst, dst+len)
    //   Preconds   : DF==0 (SysV AMD64); valid dst when len > 0
    //   Calls      : none (leaf)
    set:
        mov r8, rdi
        mov eax, esi
        mov rcx, rdx
        rep stosb
        mov rax, r8
        ret

    // zero — zero-fill [dst, dst+len)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=dst, rsi=len
    //   Outputs    : rax=dst
    //   Clobbers   : rax, rcx, rdi, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [dst, dst+len)
    //   Preconds   : DF==0 (SysV AMD64); valid dst when len > 0
    //   Calls      : none (leaf)
    zero:
        mov r8, rdi
        xor eax, eax
        mov rcx, rsi
        rep stosb
        mov rax, r8
        ret

    // cmp — unsigned byte-wise lexicographical comparison of [a, a+len) and [b, b+len)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b, rdx=len
    //   Outputs    : rax=<0 if a<b, 0 if a==b, >0 if a>b
    //   Clobbers   : rax, rcx, rdx, rdi, rsi, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a, a+len), [b, b+len)
    //   Preconds   : valid pointers when len > 0
    //   Calls      : none (leaf)
    cmp:
    .lp:
        test rdx, rdx
        jz .same
        movzx eax, byte [rdi]
        movzx ecx, byte [rsi]
        cmp eax, ecx
        jne .diff
        add rdi, 1
        add rsi, 1
        sub rdx, 1
        jmp .lp
    .diff:
        sub rax, rcx
        ret
    .same:
        xor eax, eax
        ret

    // eq — test byte equality of [a, a+len) and [b, b+len)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b, rdx=len
    //   Outputs    : rax=1 if equal, 0 otherwise
    //   Clobbers   : rax, rcx, rdx, rdi, rsi, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a, a+len), [b, b+len)
    //   Preconds   : valid pointers when len > 0
    //   Calls      : none (leaf)
    eq:
    .w8:
        cmp rdx, 8
        jb .b1
        mov rax, qword [rdi]
        mov rcx, qword [rsi]
        cmp rax, rcx
        jne .no
        add rdi, 8
        add rsi, 8
        sub rdx, 8
        jmp .w8
    .b1:
        test rdx, rdx
        jz .yes
        movzx eax, byte [rdi]
        movzx ecx, byte [rsi]
        cmp eax, ecx
        jne .no
        add rdi, 1
        add rsi, 1
        sub rdx, 1
        jmp .b1
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // ct_eq — constant-time byte equality of [a, a+len) and [b, b+len)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b, rdx=len
    //   Outputs    : rax=1 if equal, 0 otherwise
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, r8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [a, a+len), [b, b+len) (linear, no early exit)
    //   Preconds   : valid pointers when len > 0
    //   Calls      : none (leaf)
    ct_eq:
        xor r8d, r8d
    .lp:
        test rdx, rdx
        jz .done
        movzx eax, byte [rdi]
        movzx ecx, byte [rsi]
        xor eax, ecx
        or r8d, eax
        add rdi, 1
        add rsi, 1
        sub rdx, 1
        jmp .lp
    .done:
        xor ecx, ecx
        xor eax, eax
        test r8d, r8d
        sete al
        xor r8d, r8d
        ret

    // secure_zero — guaranteed byte-wise zero-fill of [dst, dst+len)
    //   Convention : Void (none)
    //   Inputs     : rdi=dst, rsi=len
    //   Outputs    : none
    //   Clobbers   : rdi, rsi, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes [dst, dst+len)
    //   Preconds   : valid dst when len > 0
    //   Calls      : none (leaf)
    secure_zero:
    .lp:
        test rsi, rsi
        jz .done
        mov byte [rdi], 0
        add rdi, 1
        sub rsi, 1
        jmp .lp
    .done:
        ret
else
    assert 0
end
end
