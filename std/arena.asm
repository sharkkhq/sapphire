// std/arena.asm — Layer 1: Freestanding caller-owned linear bump arena
// Dependencies: Layer 0 (std/types.asm)
// Regions: text

import "types.asm" as types

if_arch x86
    bits 64
end

if_arch aarch64
    contract init
        inputs    x0, x1, x2
        outputs   none
        clobbers  x3
        stack_max 0
        stack_net 0
    end
    contract reset
        inputs    x0
        outputs   none
        clobbers  x1
        stack_max 0
        stack_net 0
    end
    contract remaining
        inputs    x0
        outputs   x0
        clobbers  x1, x2
        stack_max 0
        stack_net 0
    end
    contract alloc
        inputs    x0, x1, x2
        outputs   x0, x1
        clobbers  x2..x6, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax
        stack_max 0
        stack_net 0
    end
    contract reset
        inputs    rdi
        outputs   none
        clobbers  rax
        stack_max 0
        stack_net 0
    end
    contract remaining
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract alloc
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    align 4
    // init — initialize caller-owned Arena header over backing buffer [buf, buf+size)
    //   Convention : Single value (void)
    //   Inputs     : x0=arena_ptr, x1=buf_ptr, x2=size
    //   Outputs    : none
    //   Clobbers   : x3
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes Arena at [x0, x0+24)
    //   Preconds   : arena_ptr valid; buf_ptr + size must not wrap 64-bit address space
    //   Calls      : none (leaf)
    init:
        add x3, x1, x2
        str x1, [x0, types.Arena.cur]
        str x3, [x0, types.Arena.endp]
        str x1, [x0, types.Arena.base]
        ret

    // reset — rewind arena cursor to base without touching backing memory
    //   Convention : Single value (void)
    //   Inputs     : x0=arena_ptr
    //   Outputs    : none
    //   Clobbers   : x1
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes Arena at [x0, x0+24)
    //   Preconds   : arena_ptr initialized
    //   Calls      : none (leaf)
    reset:
        ldr x1, [x0, types.Arena.base]
        str x1, [x0, types.Arena.cur]
        ret

    // remaining — return remaining unallocated bytes in arena
    //   Convention : Single value (x0)
    //   Inputs     : x0=arena_ptr
    //   Outputs    : x0=remaining bytes
    //   Clobbers   : x0..x2
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads Arena at [x0, x0+24)
    //   Preconds   : arena_ptr initialized
    //   Calls      : none (leaf)
    remaining:
        ldr x1, [x0, types.Arena.cur]
        ldr x2, [x0, types.Arena.endp]
        sub x0, x2, x1
        ret

    // alloc — allocate size bytes aligned to power-of-two align from arena (never aborts)
    //   Convention : Value and success boolean (x0=ptr, x1=ok; 0/0 on invalid align, overflow, or OOM)
    //   Inputs     : x0=arena_ptr, x1=size, x2=align
    //   Outputs    : x0=allocated ptr (0 on failure), x1=ok (1 or 0)
    //   Clobbers   : x0..x6, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes Arena.cur on success; untouched on failure
    //   Preconds   : arena_ptr initialized; align must be a nonzero power of two
    //   Calls      : none (leaf)
    alloc:
        cbz x2, .fail
        sub x3, x2, 1
        tst x2, x3
        b.ne .fail
        ldr x4, [x0, types.Arena.cur]
        ldr x5, [x0, types.Arena.endp]
        adds x4, x4, x3
        b.cs .fail
        bic x4, x4, x3              // aligned ptr
        adds x6, x4, x1
        b.cs .fail
        cmp x6, x5
        b.hi .fail
        str x6, [x0, types.Arena.cur]
        mov x0, x4
        mov x1, 1
        ret
    .fail:
        mov x0, 0
        mov x1, 0
        ret

elseif_arch x86_64
    // init — initialize caller-owned Arena header over backing buffer [buf, buf+size)
    //   Convention : Single value (void)
    //   Inputs     : rdi=arena_ptr, rsi=buf_ptr, rdx=size
    //   Outputs    : none
    //   Clobbers   : rax
    //   Stack      : 0 bytes (leaf)
    //   Memory     : writes Arena at [rdi, rdi+24)
    //   Preconds   : arena_ptr valid; buf_ptr + size must not wrap 64-bit address space
    //   Calls      : none (leaf)
    init:
        lea rax, [rsi + rdx]
        mov qword [rdi + types.Arena.cur], rsi
        mov qword [rdi + types.Arena.endp], rax
        mov qword [rdi + types.Arena.base], rsi
        ret

    // reset — rewind arena cursor to base without touching backing memory
    //   Convention : Single value (void)
    //   Inputs     : rdi=arena_ptr
    //   Outputs    : none
    //   Clobbers   : rax
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes Arena at [rdi, rdi+24)
    //   Preconds   : arena_ptr initialized
    //   Calls      : none (leaf)
    reset:
        mov rax, qword [rdi + types.Arena.base]
        mov qword [rdi + types.Arena.cur], rax
        ret

    // remaining — return remaining unallocated bytes in arena
    //   Convention : Single value (rax)
    //   Inputs     : rdi=arena_ptr
    //   Outputs    : rax=remaining bytes
    //   Clobbers   : rax, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads Arena at [rdi, rdi+24)
    //   Preconds   : arena_ptr initialized
    //   Calls      : none (leaf)
    remaining:
        mov rax, qword [rdi + types.Arena.endp]
        sub rax, qword [rdi + types.Arena.cur]
        ret

    // alloc — allocate size bytes aligned to power-of-two align from arena (never aborts)
    //   Convention : Value and success boolean (rax=ptr, rdx=ok; 0/0 on invalid align, overflow, or OOM)
    //   Inputs     : rdi=arena_ptr, rsi=size, rdx=align
    //   Outputs    : rax=allocated ptr (0 on failure), rdx=ok (1 or 0)
    //   Clobbers   : rax, rcx, rdx, r8, r9, flags
    //   Stack      : 0 bytes (leaf)
    //   Memory     : reads/writes Arena.cur on success; untouched on failure
    //   Preconds   : arena_ptr initialized; align must be a nonzero power of two
    //   Calls      : none (leaf)
    alloc:
        test rdx, rdx
        jz .fail
        lea rcx, [rdx - 1]
        test rdx, rcx
        jnz .fail
        mov rax, qword [rdi + types.Arena.cur]
        mov r8, qword [rdi + types.Arena.endp]
        add rax, rcx
        jc .fail
        not rcx
        and rax, rcx                // aligned ptr
        mov r9, rax
        add r9, rsi
        jc .fail
        cmp r9, r8
        ja .fail
        mov qword [rdi + types.Arena.cur], r9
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
