// std/math.asm — Layer 1: Freestanding integer, alignment, and bit operations
// Dependencies: none (genuinely freestanding)
// Regions: text

if_arch x86
    bits 64
end

if_arch aarch64
    contract is_pow2
        inputs    x0
        outputs   x0
        clobbers  x1, flags
        stack_max 0
        stack_net 0
    end
    contract min_u64
        inputs    x0, x1
        outputs   x0
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract max_u64
        inputs    x0, x1
        outputs   x0
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract clz_u64
        inputs    x0
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract ctz_u64
        inputs    x0
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract align_down
        inputs    x0, x1
        outputs   x0, x1
        clobbers  x2, flags
        stack_max 0
        stack_net 0
    end
    contract align_up
        inputs    x0, x1
        outputs   x0, x1
        clobbers  x2, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract is_pow2
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract min_u64
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract max_u64
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract clz_u64
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract ctz_u64
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract align_down
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract align_up
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    align 4
    // hydro: function is_pow2(val: u64): bool
    // is_pow2 — test whether val is a nonzero power of two
    //   Convention : Single value (x0)
    //   Inputs     : x0=val
    //   Outputs    : x0=1 if power of two, 0 otherwise
    //   Clobbers   : x0, x1, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    is_pow2:
        cbz x0, .no
        sub x1, x0, 1
        tst x0, x1
        cset x0, eq
        ret
    .no:
        ret

    // hydro: function min_u64(a: u64, b: u64): u64
    // min_u64 — unsigned 64-bit minimum
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b
    //   Outputs    : x0=min(a, b)
    //   Clobbers   : x0, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    min_u64:
        cmp x0, x1
        csel x0, x0, x1, lo
        ret

    // hydro: function max_u64(a: u64, b: u64): u64
    // max_u64 — unsigned 64-bit maximum
    //   Convention : Single value (x0)
    //   Inputs     : x0=a, x1=b
    //   Outputs    : x0=max(a, b)
    //   Clobbers   : x0, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    max_u64:
        cmp x0, x1
        csel x0, x0, x1, hi
        ret

    // hydro: function clz_u64(val: u64): u64
    // clz_u64 — count leading zero bits in 64-bit value (64 if val == 0)
    //   Convention : Single value (x0)
    //   Inputs     : x0=val
    //   Outputs    : x0=0..64
    //   Clobbers   : x0
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    clz_u64:
        clz x0, x0
        ret

    // hydro: function ctz_u64(val: u64): u64
    // ctz_u64 — count trailing zero bits in 64-bit value (64 if val == 0)
    //   Convention : Single value (x0)
    //   Inputs     : x0=val
    //   Outputs    : x0=0..64
    //   Clobbers   : x0
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    ctz_u64:
        rbit x0, x0
        clz x0, x0
        ret

    // hydro: function align_down(val: u64, align: u64): (u64, bool)
    // align_down — round val down to power-of-two boundary align
    //   Convention : Value and success boolean (x0=aligned, x1=ok; 0/0 if align invalid)
    //   Inputs     : x0=val, x1=align
    //   Outputs    : x0=aligned (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x2, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : align must be a nonzero power of two (otherwise returns 0, 0)
    //   Calls      : none (leaf)
    align_down:
        cbz x1, .fail
        sub x2, x1, 1
        tst x1, x2
        b.ne .fail
        bic x0, x0, x2
        mov x1, 1
        ret
    .fail:
        mov x0, 0
        mov x1, 0
        ret

    // hydro: function align_up(val: u64, align: u64): (u64, bool)
    // align_up — round val up to power-of-two boundary align, checking overflow
    //   Convention : Value and success boolean (x0=aligned, x1=ok; 0/0 on invalid align or overflow)
    //   Inputs     : x0=val, x1=align
    //   Outputs    : x0=aligned (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x2, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : align must be a nonzero power of two; fails on 64-bit unsigned overflow
    //   Calls      : none (leaf)
    align_up:
        cbz x1, .fail
        sub x2, x1, 1
        tst x1, x2
        b.ne .fail
        adds x0, x0, x2
        b.cs .fail
        bic x0, x0, x2
        mov x1, 1
        ret
    .fail:
        mov x0, 0
        mov x1, 0
        ret

elseif_arch x86_64
    // is_pow2 — test whether val is a nonzero power of two
    //   Convention : Single value (rax)
    //   Inputs     : rdi=val
    //   Outputs    : rax=1 if power of two, 0 otherwise
    //   Clobbers   : rax, rcx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    is_pow2:
        xor eax, eax
        test rdi, rdi
        jz .done
        lea rcx, [rdi - 1]
        test rdi, rcx
        sete al
    .done:
        ret

    // min_u64 — unsigned 64-bit minimum
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b
    //   Outputs    : rax=min(a, b)
    //   Clobbers   : rax, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    min_u64:
        mov rax, rdi
        cmp rdi, rsi
        cmova rax, rsi
        ret

    // max_u64 — unsigned 64-bit maximum
    //   Convention : Single value (rax)
    //   Inputs     : rdi=a, rsi=b
    //   Outputs    : rax=max(a, b)
    //   Clobbers   : rax, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    max_u64:
        mov rax, rdi
        cmp rdi, rsi
        cmovb rax, rsi
        ret

    // clz_u64 — count leading zero bits in 64-bit value (64 if val == 0)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=val
    //   Outputs    : rax=0..64
    //   Clobbers   : rax, rcx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    clz_u64:
        test rdi, rdi
        jz .zero
        bsr rcx, rdi
        mov eax, 63
        sub rax, rcx
        ret
    .zero:
        mov eax, 64
        ret

    // ctz_u64 — count trailing zero bits in 64-bit value (64 if val == 0)
    //   Convention : Single value (rax)
    //   Inputs     : rdi=val
    //   Outputs    : rax=0..64
    //   Clobbers   : rax, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : none
    //   Calls      : none (leaf)
    ctz_u64:
        test rdi, rdi
        jz .zero
        bsf rax, rdi
        ret
    .zero:
        mov eax, 64
        ret

    // align_down — round val down to power-of-two boundary align
    //   Convention : Value and success boolean (rax=aligned, rdx=ok; 0/0 if align invalid)
    //   Inputs     : rdi=val, rsi=align
    //   Outputs    : rax=aligned (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : align must be a nonzero power of two (otherwise returns 0, 0)
    //   Calls      : none (leaf)
    align_down:
        test rsi, rsi
        jz .fail
        lea rcx, [rsi - 1]
        test rsi, rcx
        jnz .fail
        not rcx
        mov rax, rdi
        and rax, rcx
        mov edx, 1
        ret
    .fail:
        xor eax, eax
        xor edx, edx
        ret

    // align_up — round val up to power-of-two boundary align, checking overflow
    //   Convention : Value and success boolean (rax=aligned, rdx=ok; 0/0 on invalid align or overflow)
    //   Inputs     : rdi=val, rsi=align
    //   Outputs    : rax=aligned (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : none
    //   Preconds   : align must be a nonzero power of two; fails on 64-bit unsigned overflow
    //   Calls      : none (leaf)
    align_up:
        test rsi, rsi
        jz .fail
        lea rcx, [rsi - 1]
        test rsi, rcx
        jnz .fail
        mov rax, rdi
        add rax, rcx
        jc .fail
        not rcx
        and rax, rcx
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
