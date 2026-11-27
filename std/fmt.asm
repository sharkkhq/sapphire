// std/fmt.asm — Layer 1: Freestanding integer formatting and parsing
// Dependencies: none (genuinely freestanding)
// Regions: text

U64_MAX_DIV10 = 1844674407370955161
U64_MAX_MOD10 = 5
I64_MAX_U64   = 0x7fffffffffffffff
I64_MIN_MAG   = 0x8000000000000000

if_arch x86
    bits 64
end

if_arch aarch64
    contract u64_dec
        inputs    x0, x1, x2
        outputs   x0, x1
        clobbers  x2..x7, flags
        stack_max 32
        stack_net 0
    end
    contract i64_dec
        inputs    x0, x1, x2
        outputs   x0, x1
        clobbers  x2..x8, flags
        stack_max 32
        stack_net 0
    end
    contract u64_hex
        inputs    x0, x1, x2
        outputs   x0, x1
        clobbers  x2..x7, flags
        stack_max 32
        stack_net 0
    end
    contract parse_u64
        inputs    x0, x1
        outputs   x0, x1
        clobbers  x2..x6, flags
        stack_max 0
        stack_net 0
    end
    contract parse_i64
        inputs    x0, x1
        outputs   x0, x1
        clobbers  x2..x8, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract u64_dec
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract i64_dec
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract u64_hex
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract parse_u64
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract parse_i64
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8, r10, r11, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    align 4
    // u64_dec — format unsigned 64-bit integer as ASCII decimal into caller buffer (no NUL)
    //   Convention : Value and success boolean (x0=written_len, x1=ok; 0/0 if cap too small)
    //   Inputs     : x0=buf, x1=cap, x2=val
    //   Outputs    : x0=bytes written (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x7, flags
    //   Stack      : 32 bytes (16-byte aligned scratch)
    //   Memory     : writes [buf, buf+len) on success; untouched on failure
    //   Preconds   : valid buf when cap > 0
    //   Calls      : none (leaf)
    u64_dec:
        sub sp, sp, 32
        add x3, sp, 32              // scratch end
        mov x4, x3                  // write cursor (backwards)
        mov x5, 10
    .gen:
        udiv x6, x2, x5
        msub x7, x6, x5, x2
        add x7, x7, '0'
        strb w7, [x4, -1]!
        mov x2, x6
        cbnz x2, .gen
        sub x6, x3, x4              // len
        cmp x6, x1
        b.hi .fail
        mov x7, x6
    .cpy:
        ldrb w5, [x4], 1
        strb w5, [x0], 1
        sub x7, x7, 1
        cbnz x7, .cpy
        add sp, sp, 32
        mov x0, x6
        mov x1, 1
        ret
    .fail:
        add sp, sp, 32
        mov x0, 0
        mov x1, 0
        ret

    // i64_dec — format signed 64-bit integer as ASCII decimal (handles INT64_MIN, no NUL)
    //   Convention : Value and success boolean (x0=written_len, x1=ok; 0/0 if cap too small)
    //   Inputs     : x0=buf, x1=cap, x2=val (signed i64)
    //   Outputs    : x0=bytes written (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x7, flags
    //   Stack      : 32 bytes (16-byte aligned scratch)
    //   Memory     : writes [buf, buf+len) on success; untouched on failure
    //   Preconds   : valid buf when cap > 0
    //   Calls      : none (leaf)
    i64_dec:
        sub sp, sp, 32
        add x3, sp, 32
        mov x4, x3
        mov x5, 10
        cmp x2, 0
        b.ge .pos
        neg x2, x2                  // INT64_MIN wraps to 0x8000000000000000 (exact unsigned magnitude)
        mov x8, 1                   // is_neg = 1
        b .gen
    .pos:
        mov x8, 0
    .gen:
        udiv x6, x2, x5
        msub x7, x6, x5, x2
        add x7, x7, '0'
        strb w7, [x4, -1]!
        mov x2, x6
        cbnz x2, .gen
        cbz x8, .len_chk
        mov w7, '-'
        strb w7, [x4, -1]!
    .len_chk:
        sub x6, x3, x4              // len
        cmp x6, x1
        b.hi .fail
        mov x7, x6
    .cpy:
        ldrb w5, [x4], 1
        strb w5, [x0], 1
        sub x7, x7, 1
        cbnz x7, .cpy
        add sp, sp, 32
        mov x0, x6
        mov x1, 1
        ret
    .fail:
        add sp, sp, 32
        mov x0, 0
        mov x1, 0
        ret

    // u64_hex — format unsigned 64-bit integer as lowercase ASCII hexadecimal (no prefix/NUL)
    //   Convention : Value and success boolean (x0=written_len, x1=ok; 0/0 if cap too small)
    //   Inputs     : x0=buf, x1=cap, x2=val
    //   Outputs    : x0=bytes written (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x7, flags
    //   Stack      : 32 bytes (16-byte aligned scratch)
    //   Memory     : writes [buf, buf+len) on success; untouched on failure
    //   Preconds   : valid buf when cap > 0
    //   Calls      : none (leaf)
    u64_hex:
        sub sp, sp, 32
        add x3, sp, 32
        mov x4, x3
    .gen:
        and x5, x2, 0xf
        cmp x5, 10
        b.lo .dig
        add x5, x5, 'a' - 10
        b .put
    .dig:
        add x5, x5, '0'
    .put:
        strb w5, [x4, -1]!
        lsr x2, x2, 4
        cbnz x2, .gen
        sub x6, x3, x4
        cmp x6, x1
        b.hi .fail
        mov x7, x6
    .cpy:
        ldrb w5, [x4], 1
        strb w5, [x0], 1
        sub x7, x7, 1
        cbnz x7, .cpy
        add sp, sp, 32
        mov x0, x6
        mov x1, 1
        ret
    .fail:
        add sp, sp, 32
        mov x0, 0
        mov x1, 0
        ret

    // parse_u64 — parse unsigned ASCII decimal span [ptr, ptr+len) with overflow checking
    //   Convention : Value and success boolean (x0=val, x1=ok; 0/0 on empty, non-digit, or overflow)
    //   Inputs     : x0=ptr, x1=len
    //   Outputs    : x0=parsed u64 (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x7, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    parse_u64:
        cbz x1, .fail
        mov x2, 0                   // acc
        mov x3, 10
        movz x6, 0x9999
        movk x6, 0x9999, lsl 16
        movk x6, 0x9999, lsl 32
        movk x6, 0x1999, lsl 48     // U64_MAX_DIV10
    .lp:
        ldrb w4, [x0], 1
        sub w4, w4, '0'
        cmp w4, 9
        b.hi .fail
        cmp x2, x6
        b.hi .fail
        b.lo .ok_mul
        cmp w4, U64_MAX_MOD10
        b.hi .fail
    .ok_mul:
        madd x2, x2, x3, x4
        sub x1, x1, 1
        cbnz x1, .lp
        mov x0, x2
        mov x1, 1
        ret
    .fail:
        mov x0, 0
        mov x1, 0
        ret

    // parse_i64 — parse signed ASCII decimal span [ptr, ptr+len) with exact INT64_MIN/MAX checks
    //   Convention : Value and success boolean (x0=val, x1=ok; 0/0 on invalid syntax or overflow)
    //   Inputs     : x0=ptr, x1=len
    //   Outputs    : x0=parsed i64 (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x8, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    parse_i64:
        cbz x1, .fail
        mov x7, 0                   // is_neg = 0
        ldrb w4, [x0]
        cmp w4, '-'
        b.ne .chk_plus
        mov x7, 1
        add x0, x0, 1
        sub x1, x1, 1
        b .chk_empty
    .chk_plus:
        cmp w4, '+'
        b.ne .chk_empty
        add x0, x0, 1
        sub x1, x1, 1
    .chk_empty:
        cbz x1, .fail
        mov x2, 0                   // acc
        mov x3, 10
        movz x6, 0x9999
        movk x6, 0x9999, lsl 16
        movk x6, 0x9999, lsl 32
        movk x6, 0x1999, lsl 48     // U64_MAX_DIV10
    .lp:
        ldrb w4, [x0], 1
        sub w4, w4, '0'
        cmp w4, 9
        b.hi .fail
        cmp x2, x6
        b.hi .fail
        b.lo .ok_mul
        cmp w4, U64_MAX_MOD10
        b.hi .fail
    .ok_mul:
        madd x2, x2, x3, x4
        sub x1, x1, 1
        cbnz x1, .lp
        cbnz x7, .chk_neg
        mov x8, I64_MAX_U64
        cmp x2, x8
        b.hi .fail
        mov x0, x2
        mov x1, 1
        ret
    .chk_neg:
        mov x8, I64_MIN_MAG
        cmp x2, x8
        b.hi .fail
        neg x0, x2
        mov x1, 1
        ret
    .fail:
        mov x0, 0
        mov x1, 0
        ret

elseif_arch x86_64
    // u64_dec — format unsigned 64-bit integer as ASCII decimal into caller buffer (no NUL)
    //   Convention : Value and success boolean (rax=written_len, rdx=ok; 0/0 if cap too small)
    //   Inputs     : rdi=buf, rsi=cap, rdx=val
    //   Outputs    : rax=bytes written (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, rdi, r8..r11, flags
    //   Stack      : 32 bytes scratch
    //   Memory     : writes [buf, buf+len) on success; untouched on failure
    //   Preconds   : valid buf when cap > 0
    //   Calls      : none (leaf)
    u64_dec:
        sub rsp, 32
        lea r8, [rsp + 32]          // scratch end
        mov r9, r8                  // cursor
        mov rax, rdx
        mov r10d, 10
    .gen:
        xor edx, edx
        div r10
        add dl, '0'
        sub r9, 1
        mov byte [r9], dl
        test rax, rax
        jnz .gen
        mov rcx, r8
        sub rcx, r9                 // len
        cmp rcx, rsi
        ja .fail
        mov r11, rcx
    .cpy:
        movzx eax, byte [r9]
        mov byte [rdi], al
        add r9, 1
        add rdi, 1
        sub r11, 1
        jnz .cpy
        add rsp, 32
        mov rax, rcx
        mov edx, 1
        ret
    .fail:
        add rsp, 32
        xor eax, eax
        xor edx, edx
        ret

    // i64_dec — format signed 64-bit integer as ASCII decimal (handles INT64_MIN, no NUL)
    //   Convention : Value and success boolean (rax=written_len, rdx=ok; 0/0 if cap too small)
    //   Inputs     : rdi=buf, rsi=cap, rdx=val (signed i64)
    //   Outputs    : rax=bytes written (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, rdi, r8..r11, flags
    //   Stack      : 32 bytes scratch
    //   Memory     : writes [buf, buf+len) on success; untouched on failure
    //   Preconds   : valid buf when cap > 0
    //   Calls      : none (leaf)
    i64_dec:
        sub rsp, 32
        lea r8, [rsp + 32]
        mov r9, r8
        mov rax, rdx
        xor r11d, r11d              // is_neg = 0
        test rax, rax
        jns .gen_init
        neg rax
        mov r11d, 1
    .gen_init:
        mov r10d, 10
    .gen:
        xor edx, edx
        div r10
        add dl, '0'
        sub r9, 1
        mov byte [r9], dl
        test rax, rax
        jnz .gen
        test r11d, r11d
        jz .len_chk
        sub r9, 1
        mov byte [r9], '-'
    .len_chk:
        mov rcx, r8
        sub rcx, r9                 // len
        cmp rcx, rsi
        ja .fail
        mov r11, rcx
    .cpy:
        movzx eax, byte [r9]
        mov byte [rdi], al
        add r9, 1
        add rdi, 1
        sub r11, 1
        jnz .cpy
        add rsp, 32
        mov rax, rcx
        mov edx, 1
        ret
    .fail:
        add rsp, 32
        xor eax, eax
        xor edx, edx
        ret

    // u64_hex — format unsigned 64-bit integer as lowercase ASCII hexadecimal (no prefix/NUL)
    //   Convention : Value and success boolean (rax=written_len, rdx=ok; 0/0 if cap too small)
    //   Inputs     : rdi=buf, rsi=cap, rdx=val
    //   Outputs    : rax=bytes written (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, rdi, r8..r11, flags
    //   Stack      : 32 bytes scratch
    //   Memory     : writes [buf, buf+len) on success; untouched on failure
    //   Preconds   : valid buf when cap > 0
    //   Calls      : none (leaf)
    u64_hex:
        sub rsp, 32
        lea r8, [rsp + 32]
        mov r9, r8
        mov rax, rdx
    .gen:
        mov rcx, rax
        and ecx, 0xf
        cmp ecx, 10
        jb .dig
        add ecx, 'a' - 10
        jmp .put
    .dig:
        add ecx, '0'
    .put:
        sub r9, 1
        mov byte [r9], cl
        shr rax, 4
        test rax, rax
        jnz .gen
        mov rcx, r8
        sub rcx, r9
        cmp rcx, rsi
        ja .fail
        mov r11, rcx
    .cpy:
        movzx eax, byte [r9]
        mov byte [rdi], al
        add r9, 1
        add rdi, 1
        sub r11, 1
        jnz .cpy
        add rsp, 32
        mov rax, rcx
        mov edx, 1
        ret
    .fail:
        add rsp, 32
        xor eax, eax
        xor edx, edx
        ret

    // parse_u64 — parse unsigned ASCII decimal span [ptr, ptr+len) with overflow checking
    //   Convention : Value and success boolean (rax=val, rdx=ok; 0/0 on empty, non-digit, or overflow)
    //   Inputs     : rdi=ptr, rsi=len
    //   Outputs    : rax=parsed u64 (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, rdi, rsi, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    parse_u64:
        test rsi, rsi
        jz .fail
        xor eax, eax                // acc
        mov r8, U64_MAX_DIV10
    .lp:
        movzx ecx, byte [rdi]
        sub ecx, '0'
        cmp ecx, 9
        ja .fail
        cmp rax, r8
        ja .fail
        jb .ok_mul
        cmp ecx, U64_MAX_MOD10
        ja .fail
    .ok_mul:
        lea rax, [rax + rax*4]
        lea rax, [rcx + rax*2]
        add rdi, 1
        sub rsi, 1
        jnz .lp
        mov edx, 1
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        ret

    // parse_i64 — parse signed ASCII decimal span [ptr, ptr+len) with exact INT64_MIN/MAX checks
    //   Convention : Value and success boolean (rax=val, rdx=ok; 0/0 on invalid syntax or overflow)
    //   Inputs     : rdi=ptr, rsi=len
    //   Outputs    : rax=parsed i64 (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, rdi, rsi, r8..r11, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads [ptr, ptr+len)
    //   Preconds   : valid ptr when len > 0
    //   Calls      : none (leaf)
    parse_i64:
        test rsi, rsi
        jz .fail
        xor r10d, r10d              // is_neg = 0
        movzx ecx, byte [rdi]
        cmp ecx, '-'
        jne .chk_plus
        mov r10d, 1
        add rdi, 1
        sub rsi, 1
        jmp .chk_empty
    .chk_plus:
        cmp ecx, '+'
        jne .chk_empty
        add rdi, 1
        sub rsi, 1
    .chk_empty:
        test rsi, rsi
        jz .fail
        xor eax, eax                // acc
        mov r8, U64_MAX_DIV10
    .lp:
        movzx ecx, byte [rdi]
        sub ecx, '0'
        cmp ecx, 9
        ja .fail
        cmp rax, r8
        ja .fail
        jb .ok_mul
        cmp ecx, U64_MAX_MOD10
        ja .fail
    .ok_mul:
        lea rax, [rax + rax*4]
        lea rax, [rcx + rax*2]
        add rdi, 1
        sub rsi, 1
        jnz .lp
        test r10d, r10d
        jnz .chk_neg
        mov r11, I64_MAX_U64
        cmp rax, r11
        ja .fail
        mov edx, 1
        ret
    .chk_neg:
        mov r11, I64_MIN_MAG
        cmp rax, r11
        ja .fail
        neg rax
        mov edx, 1
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        ret
else
    assert 0
end
end
