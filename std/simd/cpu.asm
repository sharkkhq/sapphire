// std/simd/cpu.asm — Layer 1: Explicit CPU SIMD capability probe (never auto-dispatches)
// Specification: std/simd/SPEC.md
// Dependencies: none (genuinely freestanding; uses only integer GP + CPUID/XGETBV)
// Regions: text (baseline integer — no SIMD instructions executed)

if_arch x86
    bits 64
end

// Feature bitmask bits returned by features() and decode_x86_features()
FEAT_BASELINE = 1           // AArch64 ASIMD (NEON) or x86-64 SSE2
FEAT_SSE41    = 2           // x86-64 SSE4.1
FEAT_AVX      = 4           // x86-64 AVX (with OS XMM+YMM state enabled via XGETBV)
FEAT_AVX2     = 8           // x86-64 AVX2 (independent of FMA3; with OS XMM+YMM state)
FEAT_FMA3     = 16          // x86-64 FMA3 (independent of AVX2; with OS XMM+YMM state)
FEAT_SHA_NI   = 32          // x86-64 SHA Extensions (CPUID.7.0:EBX[29], with SSE4.1)
FEAT_AES_NI   = 64          // x86-64 AES-NI (CPUID.1:ECX[25])
FEAT_BMI2     = 128         // x86-64 BMI2 (CPUID.7.0:EBX[8])

if_arch aarch64
    contract features
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract has_avx2
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract has_fma3
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract has_avx2_fma
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract has_sha_ni
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract decode_x86_features
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x4..x6, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract features
        outputs   rax
        clobbers  rcx, rdx, r8..r10, flags
        stack_max 8
        stack_net 0
    end
    contract has_avx2
        outputs   rax
        clobbers  rcx, rdx, r8..r10, flags
        stack_max 8
        stack_net 0
    end
    contract has_fma3
        outputs   rax
        clobbers  rcx, rdx, r8..r10, flags
        stack_max 8
        stack_net 0
    end
    contract has_avx2_fma
        outputs   rax
        clobbers  rcx, rdx, r8..r10, flags
        stack_max 8
        stack_net 0
    end
    contract has_sha_ni
        outputs   rax
        clobbers  rcx, rdx, r8..r10, flags
        stack_max 8
        stack_net 0
    end
    contract decode_x86_features
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    align 4
    // features — report hardware SIMD capability bitmask (never dispatches)
    //   Convention : Single value (x0)
    //   Inputs     : none
    //   Outputs    : x0=FEAT_BASELINE (ARMv8-A ASIMD/NEON is architecturally mandatory)
    //   Clobbers   : none
    //   Stack      : 0 bytes (leaf, reentrant)
    //   Memory     : none
    //   Calls      : none (leaf)
    features:
        mov x0, FEAT_BASELINE
        ret

    // has_avx2 — return 1 if x86-64 AVX2 + OS YMM state available, else 0
    //   Convention : Single value (x0)
    //   Outputs    : x0=0 on AArch64
    //   Clobbers   : none
    //   Stack      : 0 bytes (leaf, reentrant)
    has_avx2:
        mov x0, 0
        ret

    // has_fma3 — return 1 if x86-64 FMA3 + OS YMM state available, else 0
    //   Convention : Single value (x0)
    //   Outputs    : x0=0 on AArch64
    //   Clobbers   : none
    //   Stack      : 0 bytes (leaf, reentrant)
    has_fma3:
        mov x0, 0
        ret

    // has_avx2_fma — return 1 if x86-64 AVX2 and FMA3 + OS YMM state available, else 0
    //   Convention : Single value (x0)
    //   Outputs    : x0=0 on AArch64
    //   Clobbers   : none
    //   Stack      : 0 bytes (leaf, reentrant)
    has_avx2_fma:
        mov x0, 0
        ret

    // has_sha_ni — return 1 if x86-64 SHA-NI + SSE4.1 available, else 0
    has_sha_ni:
        mov x0, 0
        ret

    // decode_x86_features — pure decoder for x86-64 CPUID/XGETBV feature bits
    //   Convention : Single value (x0)
    //   Inputs     : x0=max_leaf, x1=leaf1_ecx, x2=leaf7_ebx, x3=xcr0_eax
    //   Outputs    : x0=FEAT_* bitmask (AVX2 and FMA3 decoded independently)
    //   Clobbers   : x4, x5, flags
    //   Stack      : 0 bytes (leaf, reentrant)
    //   Memory     : none
    decode_x86_features:
        mov x4, FEAT_BASELINE
        cmp w0, 1
        b.lo .done
        tbz w1, 19, .chk_avx            // bit 19: SSE4.1
        orr x4, x4, FEAT_SSE41
    .chk_avx:
        // Require OSXSAVE (bit 27) AND AVX (bit 28)
        movz w5, 0x1800, lsl 16
        and w6, w1, w5
        cmp w6, w5
        b.ne .done
        // Require OS XMM (bit 1) + YMM (bit 2) enabled in XCR0
        and w5, w3, 6
        cmp w5, 6
        b.ne .done
        orr x4, x4, FEAT_AVX
        tbz w1, 12, .chk_leaf7          // bit 12: FMA3 (independent of AVX2)
        orr x4, x4, FEAT_FMA3
    .chk_leaf7:
        cmp w0, 7
        b.lo .done
        tbz w2, 5, .done                // bit 5: AVX2 (independent of FMA3)
        orr x4, x4, FEAT_AVX2
    .done:
        mov x0, x4
        ret

elseif_arch x86_64
    // features — probe x86-64 SIMD capability bitmask via CPUID + XGETBV (never dispatches)
    //   Convention : Single value (rax)
    //   Inputs     : none
    //   Outputs    : rax=FEAT_* bitmask (AVX2 and FMA3 reported independently)
    //   Clobbers   : rax, rcx, rdx, r8..r10, flags (rbx preserved)
    //   Stack      : 8 bytes max, 0 net (leaf, reentrant)
    //   Memory     : 8-byte stack save/restore of rbx
    //   Calls      : none (leaf)
    features:
        push rbx
        mov r8d, FEAT_BASELINE
        xor eax, eax
        cpuid
        mov r9d, eax
        cmp r9d, 1
        jb .done

        mov eax, 1
        xor ecx, ecx
        cpuid
        mov r10d, ecx
        test r10d, 0x00080000           // bit 19: SSE4.1
        jz .chk_avx
        or r8d, FEAT_SSE41
    .chk_avx:
        mov eax, r10d
        and eax, 0x18000000             // OSXSAVE (27) + AVX (28)
        cmp eax, 0x18000000
        jne .done
        xor ecx, ecx
        xgetbv
        and eax, 6                      // XMM (1) + YMM (2)
        cmp eax, 6
        jne .done
        or r8d, FEAT_AVX
        test r10d, 0x00001000           // bit 12: FMA3 (independent of AVX2)
        jz .chk_leaf7
        or r8d, FEAT_FMA3
    .chk_leaf7:
        cmp r9d, 7
        jb .done
        mov eax, 7
        xor ecx, ecx
        cpuid
        test ebx, 0x00000020            // bit 5: AVX2 (independent of FMA3)
        jz .done
        or r8d, FEAT_AVX2
    .done:
        mov eax, r8d
        pop rbx
        ret

    // has_avx2 — return 1 if CPU + OS support AVX2 (does NOT require FMA3), else 0
    //   Convention : Single value (rax)
    //   Clobbers   : rax, rcx, rdx, r8..r10, flags (rbx preserved)
    //   Stack      : 8 bytes max, 0 net (leaf, reentrant)
    has_avx2:
        push rbx
        xor r8d, r8d
        xor eax, eax
        cpuid
        mov r9d, eax
        cmp r9d, 7
        jb .done
        mov eax, 1
        xor ecx, ecx
        cpuid
        mov r10d, ecx
        mov eax, r10d
        and eax, 0x18000000
        cmp eax, 0x18000000
        jne .done
        xor ecx, ecx
        xgetbv
        and eax, 6
        cmp eax, 6
        jne .done
        mov eax, 7
        xor ecx, ecx
        cpuid
        test ebx, 0x00000020
        jz .done
        mov r8d, 1
    .done:
        mov eax, r8d
        pop rbx
        ret

    // has_fma3 — return 1 if CPU + OS support FMA3 (does NOT require AVX2), else 0
    //   Convention : Single value (rax)
    //   Clobbers   : rax, rcx, rdx, r8..r10, flags (rbx preserved)
    //   Stack      : 8 bytes max, 0 net (leaf, reentrant)
    has_fma3:
        push rbx
        xor r8d, r8d
        xor eax, eax
        cpuid
        mov r9d, eax
        cmp r9d, 1
        jb .done
        mov eax, 1
        xor ecx, ecx
        cpuid
        mov r10d, ecx
        mov eax, r10d
        and eax, 0x18001000             // FMA3 (12) + OSXSAVE (27) + AVX (28)
        cmp eax, 0x18001000
        jne .done
        xor ecx, ecx
        xgetbv
        and eax, 6
        cmp eax, 6
        jne .done
        mov r8d, 1
    .done:
        mov eax, r8d
        pop rbx
        ret

    // has_avx2_fma — return 1 if CPU + OS support both AVX2 and FMA3, else 0
    //   Convention : Single value (rax)
    //   Clobbers   : rax, rcx, rdx, r8..r10, flags (rbx preserved)
    //   Stack      : 8 bytes max, 0 net (leaf, reentrant)
    has_avx2_fma:
        push rbx
        xor r8d, r8d
        xor eax, eax
        cpuid
        mov r9d, eax
        cmp r9d, 7
        jb .done
        mov eax, 1
        xor ecx, ecx
        cpuid
        mov r10d, ecx
        mov eax, r10d
        and eax, 0x18001000
        cmp eax, 0x18001000
        jne .done
        xor ecx, ecx
        xgetbv
        and eax, 6
        cmp eax, 6
        jne .done
        mov eax, 7
        xor ecx, ecx
        cpuid
        test ebx, 0x00000020
        jz .done
        mov r8d, 1
    .done:
        mov eax, r8d
        pop rbx
        ret

    // has_sha_ni — return 1 if CPU supports SHA-NI + SSE4.1 (no AVX required), else 0
    //   Convention : Single value (rax)
    //   Clobbers   : rax, rcx, rdx, r8..r10, flags (rbx preserved)
    //   Stack      : 8 bytes max, 0 net (leaf, reentrant)
    has_sha_ni:
        push rbx
        xor r8d, r8d
        xor eax, eax
        cpuid
        mov r9d, eax
        cmp r9d, 7
        jb .done
        mov eax, 1
        xor ecx, ecx
        cpuid
        test ecx, 0x00080000            // SSE4.1 (needed for palignr/pblendw/pshufb)
        jz .done
        mov eax, 7
        xor ecx, ecx
        cpuid
        test ebx, 0x20000000            // bit 29: SHA Extensions (SHA-NI)
        jz .done
        mov r8d, 1
    .done:
        mov eax, r8d
        pop rbx
        ret

    // decode_x86_features — pure decoder for x86-64 CPUID/XGETBV feature bits
    //   Convention : Single value (rax)
    //   Inputs     : rdi=max_leaf, rsi=leaf1_ecx, rdx=leaf7_ebx, rcx=xcr0_eax
    //   Outputs    : rax=FEAT_* bitmask (AVX2 and FMA3 decoded independently)
    //   Clobbers   : r8, flags
    //   Stack      : 0 bytes (leaf, reentrant)
    //   Memory     : none
    decode_x86_features:
        mov eax, FEAT_BASELINE
        cmp edi, 1
        jb .done
        test esi, 0x00080000            // bit 19: SSE4.1
        jz .chk_avx
        or eax, FEAT_SSE41
    .chk_avx:
        mov r8d, esi
        and r8d, 0x18000000             // OSXSAVE (27) + AVX (28)
        cmp r8d, 0x18000000
        jne .done
        mov r8d, ecx
        and r8d, 6                      // XMM (1) + YMM (2)
        cmp r8d, 6
        jne .done
        or eax, FEAT_AVX
        test esi, 0x00001000            // bit 12: FMA3
        jz .chk_leaf7
        or eax, FEAT_FMA3
    .chk_leaf7:
        cmp edi, 7
        jb .done
        test edx, 0x00000020            // bit 5: AVX2
        jz .done
        or eax, FEAT_AVX2
    .done:
        ret
else
    assert 0
end
end
