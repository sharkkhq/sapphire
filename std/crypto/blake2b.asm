// std/crypto/blake2b.asm — Layer 1: Dual-Arch RFC 7693 BLAKE2b Cryptographic Hash & Keyed MAC
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Supports variable digest length (1..64 bytes) and optional key (0..64 bytes).
// Supports both x86-64 (SysV AMD64) and AArch64 (AAPCS64, preserves x18).
// All routines are contract-verified by kyogre advise --contracts.

// ============================================================================
// Layer 0: Shared Constants & Context Struct (dual-arch)
// ============================================================================
BLAKE2B_BLOCK_SIZE = 128
BLAKE2B_MAX_DIGEST = 64

struct Blake2bCtx
    h:       u64[8]             // +0..63    chaining state
    t0:      u64                // +64..71   low 64-bit byte counter
    t1:      u64                // +72..79   high 64-bit byte counter
    buf_len: u32                // +80..83   buffered bytes (0..128)
    out_len: u32                // +84..87   output digest length (1..64)
    buf:     u8[128]            // +88..215  128-byte input block buffer
end
assert Blake2bCtx.SIZE == 216

// ============================================================================
// x86-64 Implementation
// ============================================================================
if_arch x86_64
bits 64

contract blake2b_g
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract blake2b_compress
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract blake2b_init
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract blake2b_update
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract blake2b_final
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract blake2b_hash
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 640
    stack_net 0
end

contract blake2b_mac
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 640
    stack_net 0
end

contract blake2b_compress_avx2
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, r8..r11, ymm0..ymm14, flags
    stack_max 0
    stack_net 0
end

contract blake2b_update_avx2
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm14, flags
    stack_max 64
    stack_net 0
end

contract blake2b_final_avx2
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm14, flags
    stack_max 48
    stack_net 0
end

contract blake2b_hash_avx2
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm14, flags
    stack_max 640
    stack_net 0
end

region text, align=16

align 16
b2b_iv:
    qword 0x6a09e667f3bcc908, 0xbb67ae8584caa73b
    qword 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1
    qword 0x510e527fade682d1, 0x9b05688c2b3e6c1f
    qword 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179

align 16
b2b_sigma:
    byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
    byte 14, 10,  4,  8,  9, 15, 13,  6,  1, 12,  0,  2, 11,  7,  5,  3
    byte 11,  8, 12,  0,  5,  2, 15, 13, 10, 14,  3,  6,  7,  1,  9,  4
    byte  7,  9,  3,  1, 13, 12, 11, 14,  2,  6,  5, 10,  4,  0, 15,  8
    byte  9,  0,  5,  7,  2,  4, 10, 15, 14,  1, 11, 12,  6,  8,  3, 13
    byte  2, 12,  6, 10,  0, 11,  8,  3,  4, 13,  7,  5, 15, 14,  1,  9
    byte 12,  5,  1, 15, 14, 13,  4, 10,  0,  7,  6,  3,  9,  2,  8, 11
    byte 13, 11,  7, 14, 12,  1,  3,  9,  5,  0, 15,  4,  8,  6,  2, 10
    byte  6, 15, 14,  9, 11,  3,  0,  8, 12,  2, 13,  7,  1,  4, 10,  5
    byte 10,  2,  8,  4,  7,  6,  1,  5, 15, 11,  9, 14,  3, 12, 13,  0

// blake2b_g(rdi=&v[a], rsi=&v[b], rdx=&v[c], rcx=&v[d], r8=x, r9=y)
// RFC 7693 Section 3.1 G mixing function with rotations (32, 24, 16, 63).
align 16
blake2b_g:
    mov rax, [rdi]              // a
    mov r10, [rsi]              // b
    mov r11, [rdx]              // c
    add rax, r10
    add rax, r8                 // a = a + b + x
    mov r8, [rcx]               // d
    xor r8, rax
    ror r8, 32                  // d = rotr(d ^ a, 32)
    add r11, r8                 // c = c + d
    xor r10, r11
    ror r10, 24                 // b = rotr(b ^ c, 24)
    add rax, r10
    add rax, r9                 // a = a + b + y
    xor r8, rax
    ror r8, 16                  // d = rotr(d ^ a, 16)
    add r11, r8                 // c = c + d
    xor r10, r11
    ror r10, 63                 // b = rotr(b ^ c, 63)
    mov [rdi], rax
    mov [rsi], r10
    mov [rdx], r11
    mov [rcx], r8
    ret

// blake2b_compress(rdi=Blake2bCtx*, rsi=const u8[128]* block, edx=is_last)
align 16
blake2b_compress:
    frame save rbx, r12, r13, r14, r15, locals(v: u64[16]), align 16
        mov rbx, rdi                // ctx
        mov r12, rsi                // m (u64[16] little-endian)
        lea r13, [rsp + frame.v]

        // v[0..7] = h[0..7], v[8..15] = IV[0..7]
        lea r14, [rel b2b_iv]
        xor ecx, ecx
    .init_v:
        mov rax, [rbx + rcx * 8]
        mov [r13 + rcx * 8], rax
        mov rax, [r14 + rcx * 8]
        mov [r13 + 64 + rcx * 8], rax
        add ecx, 1
        cmp ecx, 8
        jb .init_v

        // v[12] ^= t0, v[13] ^= t1, if is_last: v[14] = ~v[14]
        mov rax, [rbx + Blake2bCtx.t0]
        xor [r13 + 12 * 8], rax
        mov rax, [rbx + Blake2bCtx.t1]
        xor [r13 + 13 * 8], rax
        test edx, edx
        jz .rounds
        mov rax, [r13 + 14 * 8]
        not rax
        mov [r13 + 14 * 8], rax

    .rounds:
        xor r14d, r14d              // round r = 0..11
    .rnd_lp:
        // s = &b2b_sigma[(r % 10) * 16]
        mov eax, r14d
        cmp eax, 10
        jb .s_ok
        sub eax, 10
    .s_ok:
        shl eax, 4
        lea r15, [rel b2b_sigma]
        add r15, rax

        // 4 column steps: (0,4,8,12), (1,5,9,13), (2,6,10,14), (3,7,11,15)
        movzx eax, byte [r15 + 0]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 1]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 0*8]
        lea rsi, [r13 + 4*8]
        lea rdx, [r13 + 8*8]
        lea rcx, [r13 + 12*8]
        call blake2b_g

        movzx eax, byte [r15 + 2]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 3]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 1*8]
        lea rsi, [r13 + 5*8]
        lea rdx, [r13 + 9*8]
        lea rcx, [r13 + 13*8]
        call blake2b_g

        movzx eax, byte [r15 + 4]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 5]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 2*8]
        lea rsi, [r13 + 6*8]
        lea rdx, [r13 + 10*8]
        lea rcx, [r13 + 14*8]
        call blake2b_g

        movzx eax, byte [r15 + 6]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 7]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 3*8]
        lea rsi, [r13 + 7*8]
        lea rdx, [r13 + 11*8]
        lea rcx, [r13 + 15*8]
        call blake2b_g

        // 4 diagonal steps: (0,5,10,15), (1,6,11,12), (2,7,8,13), (3,4,9,14)
        movzx eax, byte [r15 + 8]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 9]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 0*8]
        lea rsi, [r13 + 5*8]
        lea rdx, [r13 + 10*8]
        lea rcx, [r13 + 15*8]
        call blake2b_g

        movzx eax, byte [r15 + 10]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 11]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 1*8]
        lea rsi, [r13 + 6*8]
        lea rdx, [r13 + 11*8]
        lea rcx, [r13 + 12*8]
        call blake2b_g

        movzx eax, byte [r15 + 12]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 13]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 2*8]
        lea rsi, [r13 + 7*8]
        lea rdx, [r13 + 8*8]
        lea rcx, [r13 + 13*8]
        call blake2b_g

        movzx eax, byte [r15 + 14]
        mov r8, [r12 + rax * 8]
        movzx eax, byte [r15 + 15]
        mov r9, [r12 + rax * 8]
        lea rdi, [r13 + 3*8]
        lea rsi, [r13 + 4*8]
        lea rdx, [r13 + 9*8]
        lea rcx, [r13 + 14*8]
        call blake2b_g

        add r14d, 1
        cmp r14d, 12
        jb .rnd_lp

        // h[i] ^= v[i] ^ v[i+8]
        xor ecx, ecx
    .fin_h:
        mov rax, [r13 + rcx * 8]
        xor rax, [r13 + 64 + rcx * 8]
        xor [rbx + rcx * 8], rax
        add ecx, 1
        cmp ecx, 8
        jb .fin_h
    end
    ret

// blake2b_init(rdi=Blake2bCtx*, esi=out_len(1..64), rdx=key_or_0, ecx=key_len(0..64)) -> rax=1 ok / 0 err
align 16
blake2b_init:
    frame save rbx, r12, r13, align 16
        test rdi, rdi
        jz .bad
        test esi, esi
        jz .bad
        cmp esi, 64
        ja .bad
        cmp ecx, 64
        ja .bad
        mov rbx, rdi
        mov r12, rdx
        mov r13d, ecx

        lea r8, [rel b2b_iv]
        xor eax, eax
    .cp_iv:
        mov r9, [r8 + rax * 8]
        mov [rbx + rax * 8], r9
        add eax, 1
        cmp eax, 8
        jb .cp_iv

        // Parameter block word 0: 0x01010000 ^ (key_len << 8) ^ out_len
        mov eax, r13d
        shl eax, 8
        or eax, esi
        or eax, 0x01010000
        xor [rbx + 0], rax

        xor eax, eax
        mov [rbx + Blake2bCtx.t0], rax
        mov [rbx + Blake2bCtx.t1], rax
        mov [rbx + Blake2bCtx.buf_len], eax
        mov [rbx + Blake2bCtx.out_len], esi

        // If keyed: load key padded with zeros to 128B into buf (buf_len = 128, lazy compress!)
        test r13d, r13d
        jz .ok
        xor ecx, ecx
    .zk:
        mov [rbx + Blake2bCtx.buf + rcx * 8], rax
        add ecx, 1
        cmp ecx, 16
        jb .zk
        xor ecx, ecx
    .ck:
        cmp ecx, r13d
        jae .set_klen
        mov al, [r12 + rcx]
        mov [rbx + Blake2bCtx.buf + rcx], al
        add ecx, 1
        jmp .ck
    .set_klen:
        mov dword [rbx + Blake2bCtx.buf_len], 128
    .ok:
        mov eax, 1
        jmp .done
    .bad:
        xor eax, eax
    .done:
    end
    ret

// blake2b_update(rdi=Blake2bCtx*, rsi=const u8* data, rdx=len)
// Lazy compression invariant: if buf_len == 128 and more bytes arrive, flush buf FIRST!
align 16
blake2b_update:
    frame save rbx, r12, r13, align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
    .lp:
        test r13, r13
        jz .done
        mov ecx, [rbx + Blake2bCtx.buf_len]
        cmp ecx, 128
        jb .fill
        // Flush full 128B block (not final because r13 > 0!)
        add qword [rbx + Blake2bCtx.t0], 128
        adc qword [rbx + Blake2bCtx.t1], 0
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        xor edx, edx
        call blake2b_compress
        mov dword [rbx + Blake2bCtx.buf_len], 0
        xor ecx, ecx
    .fill:
        // Copy min(r13, 128 - ecx) bytes into buf[ecx..]
        mov eax, 128
        sub eax, ecx
        cmp rax, r13
        jbe .cp_go
        mov rax, r13
    .cp_go:
        xor r8, r8
    .cp_lp:
        cmp r8, rax
        jae .cp_done
        mov dl, [r12 + r8]
        lea r9, [rcx + r8]
        mov [rbx + Blake2bCtx.buf + r9], dl
        add r8, 1
        jmp .cp_lp
    .cp_done:
        add ecx, eax
        mov [rbx + Blake2bCtx.buf_len], ecx
        add r12, rax
        sub r13, rax
        jmp .lp
    .done:
    end
    ret

// blake2b_final(rdi=Blake2bCtx*, rsi=u8* out)
align 16
blake2b_final:
    frame save rbx, r12, align 16
        mov rbx, rdi
        mov r12, rsi
        mov ecx, [rbx + Blake2bCtx.buf_len]
        add [rbx + Blake2bCtx.t0], rcx
        adc qword [rbx + Blake2bCtx.t1], 0
    .pad:
        cmp ecx, 128
        jae .comp
        mov byte [rbx + Blake2bCtx.buf + rcx], 0
        add ecx, 1
        jmp .pad
    .comp:
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        mov edx, 1                  // is_last = 1
        call blake2b_compress

        mov edx, [rbx + Blake2bCtx.out_len]
        xor ecx, ecx
    .out_lp:
        cmp ecx, edx
        jae .done
        mov al, [rbx + rcx]
        mov [r12 + rcx], al
        add ecx, 1
        jmp .out_lp
    .done:
    end
    ret

// blake2b_hash(rdi=data, rsi=len, rdx=out, ecx=out_len) -> rax=1 ok / 0 err
align 16
blake2b_hash:
    frame save rbx, r12, r13, locals(ctx: Blake2bCtx), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.ctx]
        mov esi, ecx
        xor edx, edx
        xor ecx, ecx
        call blake2b_init
        test eax, eax
        jz .done
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call blake2b_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        call blake2b_final
        mov eax, 1
    .done:
    end
    ret

// blake2b_mac(rdi=key, esi=key_len, rdx=data, rcx=len, r8=out, r9d=out_len) -> rax=1 ok / 0 err
align 16
blake2b_mac:
    frame save rbx, r12, r13, locals(ctx: Blake2bCtx), align 16
        mov rbx, rdx                // data
        mov r12, rcx                // len
        mov r13, r8                 // out
        mov rdx, rdi                // key
        mov ecx, esi                // key_len
        lea rdi, [rsp + frame.ctx]
        mov esi, r9d                // out_len
        call blake2b_init
        test eax, eax
        jz .done
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call blake2b_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        call blake2b_final
        mov eax, 1
    .done:
    end
    ret

end

// AVX2 4-lane u64 SIMD region for BLAKE2b (explicitly gate via std/simd/cpu.asm::has_avx2).
// Keeps all 16 u64 state words in ymm0..ymm3, uses 1-cycle vpshufb for ror 32/24/16 and vpermq for diagonalization.
region text_avx2, align=32, requires=avx2

align 32
b2b_shuf_r32:
    byte 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11, 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11
b2b_shuf_r24:
    byte 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10, 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10
b2b_shuf_r16:
    byte 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9, 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9

// blake2b_compress_avx2(rdi=Blake2bCtx*, rsi=const u8[128]* block, edx=is_last)
align 16
blake2b_compress_avx2:
    vmovdqu ymm0, ymmword [rdi + 0]         // row0 = h[0..3]
    vmovdqu ymm1, ymmword [rdi + 32]        // row1 = h[4..7]
    vmovdqu ymm2, ymmword [rel b2b_iv + 0]  // row2 = IV[0..3]
    vmovdqu ymm3, ymmword [rel b2b_iv + 32] // row3 = IV[4..7]

    // XOR [t0, t1, (is_last ? ~0 : 0), 0] into row3 (ymm3)
    vmovdqu xmm4, oword [rdi + Blake2bCtx.t0]
    xor eax, eax
    test edx, edx
    jz .no_last
    mov rax, -1
.no_last:
    vmovq xmm5, rax
    vinserti128 ymm4, ymm4, xmm5, 1
    vpxor ymm3, ymm3, ymm4

    vmovdqa ymm12, ymmword [rel b2b_shuf_r32]
    vmovdqa ymm13, ymmword [rel b2b_shuf_r24]
    vmovdqa ymm14, ymmword [rel b2b_shuf_r16]

    // Preload message block m[0..15] in L1; loop 12 rounds
    xor ecx, ecx                            // round = 0..11
    lea r10, [rel b2b_sigma]
.rnd_lp:
    mov eax, ecx
    cmp eax, 10
    jb .s_ok
    sub eax, 10
.s_ok:
    shl eax, 4
    lea r11, [r10 + rax]                    // &sigma[r%10][0]

    // ---- Column step: gather mx = [m[s0], m[s2], m[s4], m[s6]], my = [m[s1], m[s3], m[s5], m[s7]] ----
    movzx eax, byte [r11 + 0]
    vmovq xmm4, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 2]
    vpinsrq xmm4, xmm4, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 4]
    vmovq xmm6, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 6]
    vpinsrq xmm6, xmm6, qword [rsi + rax * 8], 1
    vinserti128 ymm4, ymm4, xmm6, 1         // ymm4 = mx

    movzx eax, byte [r11 + 1]
    vmovq xmm5, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 3]
    vpinsrq xmm5, xmm5, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 5]
    vmovq xmm7, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 7]
    vpinsrq xmm7, xmm7, qword [rsi + rax * 8], 1
    vinserti128 ymm5, ymm5, xmm7, 1         // ymm5 = my

    // G_vec(ymm0, ymm1, ymm2, ymm3, ymm4, ymm5)
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12               // ror 32
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13               // ror 24
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm5
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14               // ror 16
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm6, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm6                  // ror 63

    // Diagonalize rows 1, 2, 3
    vpermq ymm1, ymm1, 0x39                 // [5, 6, 7, 4]
    vpermq ymm2, ymm2, 0x4e                 // [10, 11, 8, 9]
    vpermq ymm3, ymm3, 0x93                 // [15, 12, 13, 14]

    // ---- Diagonal step: gather mx = [m[s8], m[s10], m[s12], m[s14]], my = [m[s9], m[s11], m[s13], m[s15]] ----
    movzx eax, byte [r11 + 8]
    vmovq xmm4, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 10]
    vpinsrq xmm4, xmm4, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 12]
    vmovq xmm6, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 14]
    vpinsrq xmm6, xmm6, qword [rsi + rax * 8], 1
    vinserti128 ymm4, ymm4, xmm6, 1

    movzx eax, byte [r11 + 9]
    vmovq xmm5, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 11]
    vpinsrq xmm5, xmm5, qword [rsi + rax * 8], 1
    movzx eax, byte [r11 + 13]
    vmovq xmm7, qword [rsi + rax * 8]
    movzx eax, byte [r11 + 15]
    vpinsrq xmm7, xmm7, qword [rsi + rax * 8], 1
    vinserti128 ymm5, ymm5, xmm7, 1

    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm5
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14
    vpaddq ymm2, ymm2, ymm3
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm6, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm6

    // Undiagonalize rows 1, 2, 3
    vpermq ymm1, ymm1, 0x93
    vpermq ymm2, ymm2, 0x4e
    vpermq ymm3, ymm3, 0x39

    add ecx, 1
    cmp ecx, 12
    jb .rnd_lp

    // h[0..3] ^= v[0..3] ^ v[8..11], h[4..7] ^= v[4..7] ^ v[12..15]
    vpxor ymm0, ymm0, ymm2
    vpxor ymm1, ymm1, ymm3
    vpxor ymm0, ymm0, ymmword [rdi + 0]
    vpxor ymm1, ymm1, ymmword [rdi + 32]
    vmovdqu ymmword [rdi + 0], ymm0
    vmovdqu ymmword [rdi + 32], ymm1
    vzeroupper
    ret

// blake2b_update_avx2(rdi=Blake2bCtx*, rsi=const u8* data, rdx=len)
// Zero-copy direct block streaming whenever ctx.buf is empty and rem > 128!
align 16
blake2b_update_avx2:
    frame save rbx, r12, r13, align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx

        // If partial buffer exists, flush or fill it
        mov ecx, [rbx + Blake2bCtx.buf_len]
        test ecx, ecx
        jz .fast_blocks
        cmp ecx, 128
        jne .fill_partial
        add qword [rbx + Blake2bCtx.t0], 128
        adc qword [rbx + Blake2bCtx.t1], 0
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        xor edx, edx
        call blake2b_compress_avx2
        mov dword [rbx + Blake2bCtx.buf_len], 0
        jmp .fast_blocks
    .fill_partial:
        mov eax, 128
        sub eax, ecx
        cmp rax, r13
        jbe .fp_go
        mov rax, r13
    .fp_go:
        xor r8d, r8d
    .fp_lp:
        cmp r8, rax
        jae .fp_done
        mov dl, [r12 + r8]
        lea r9, [rcx + r8]
        mov [rbx + Blake2bCtx.buf + r9], dl
        add r8, 1
        jmp .fp_lp
    .fp_done:
        add ecx, eax
        mov [rbx + Blake2bCtx.buf_len], ecx
        add r12, rax
        sub r13, rax
        test r13, r13
        jz .done
        // buf is now full (128) and more bytes follow -> compress it
        add qword [rbx + Blake2bCtx.t0], 128
        adc qword [rbx + Blake2bCtx.t1], 0
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        xor edx, edx
        call blake2b_compress_avx2
        mov dword [rbx + Blake2bCtx.buf_len], 0

    .fast_blocks:
        // Stream directly from [r12] while strictly > 128 bytes remain (keep last 1..128B for final!)
        cmp r13, 128
        jbe .tail
        add qword [rbx + Blake2bCtx.t0], 128
        adc qword [rbx + Blake2bCtx.t1], 0
        mov rdi, rbx
        mov rsi, r12
        xor edx, edx
        call blake2b_compress_avx2
        add r12, 128
        sub r13, 128
        jmp .fast_blocks

    .tail:
        // Copy remaining 1..128 bytes into ctx.buf
        xor ecx, ecx
    .tl_lp:
        cmp rcx, r13
        jae .tl_done
        mov al, [r12 + rcx]
        mov [rbx + Blake2bCtx.buf + rcx], al
        add rcx, 1
        jmp .tl_lp
    .tl_done:
        mov [rbx + Blake2bCtx.buf_len], r13d
    .done:
    end
    ret

// blake2b_final_avx2(rdi=Blake2bCtx*, rsi=u8* out)
align 16
blake2b_final_avx2:
    frame save rbx, r12, align 16
        mov rbx, rdi
        mov r12, rsi
        mov ecx, [rbx + Blake2bCtx.buf_len]
        add [rbx + Blake2bCtx.t0], rcx
        adc qword [rbx + Blake2bCtx.t1], 0
    .pad:
        cmp ecx, 128
        jae .comp
        mov byte [rbx + Blake2bCtx.buf + rcx], 0
        add ecx, 1
        jmp .pad
    .comp:
        mov rdi, rbx
        lea rsi, [rbx + Blake2bCtx.buf]
        mov edx, 1
        call blake2b_compress_avx2
        mov edx, [rbx + Blake2bCtx.out_len]
        xor ecx, ecx
    .out_lp:
        cmp ecx, edx
        jae .done
        mov al, [rbx + rcx]
        mov [r12 + rcx], al
        add ecx, 1
        jmp .out_lp
    .done:
    end
    ret

// blake2b_hash_avx2(rdi=data, rsi=len, rdx=out, ecx=out_len) -> rax=1 ok / 0 err
align 16
blake2b_hash_avx2:
    frame save rbx, r12, r13, locals(ctx: Blake2bCtx), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.ctx]
        mov esi, ecx
        xor edx, edx
        xor ecx, ecx
        call blake2b_init
        test eax, eax
        jz .done
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call blake2b_update_avx2
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        call blake2b_final_avx2
        mov eax, 1
    .done:
    end
    ret

end
end

// ============================================================================
// AArch64 Implementation (AAPCS64, preserves x18)
// ============================================================================
if_arch aarch64

contract blake2b_g
    inputs    x0, x1, x2, x3, x4, x5
    outputs   none
    clobbers  x6..x9
    stack_max 0
    stack_net 0
end

contract blake2b_compress
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 256
    stack_net 0
end

contract blake2b_init
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 0
    stack_net 0
end

contract blake2b_update
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 352
    stack_net 0
end

contract blake2b_final
    inputs    x0, x1
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 352
    stack_net 0
end

contract blake2b_hash
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, x30, flags
    stack_max 640
    stack_net 0
end

contract blake2b_mac
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x17, x30, flags
    stack_max 640
    stack_net 0
end

region text, align=16

align 16
b2b_iv_a64:
    qword 0x6a09e667f3bcc908, 0xbb67ae8584caa73b
    qword 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1
    qword 0x510e527fade682d1, 0x9b05688c2b3e6c1f
    qword 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179

align 16
b2b_sigma_a64:
    byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
    byte 14, 10,  4,  8,  9, 15, 13,  6,  1, 12,  0,  2, 11,  7,  5,  3
    byte 11,  8, 12,  0,  5,  2, 15, 13, 10, 14,  3,  6,  7,  1,  9,  4
    byte  7,  9,  3,  1, 13, 12, 11, 14,  2,  6,  5, 10,  4,  0, 15,  8
    byte  9,  0,  5,  7,  2,  4, 10, 15, 14,  1, 11, 12,  6,  8,  3, 13
    byte  2, 12,  6, 10,  0, 11,  8,  3,  4, 13,  7,  5, 15, 14,  1,  9
    byte 12,  5,  1, 15, 14, 13,  4, 10,  0,  7,  6,  3,  9,  2,  8, 11
    byte 13, 11,  7, 14, 12,  1,  3,  9,  5,  0, 15,  4,  8,  6,  2, 10
    byte  6, 15, 14,  9, 11,  3,  0,  8, 12,  2, 13,  7,  1,  4, 10,  5
    byte 10,  2,  8,  4,  7,  6,  1,  5, 15, 11,  9, 14,  3, 12, 13,  0

// blake2b_g(x0=&v[a], x1=&v[b], x2=&v[c], x3=&v[d], x4=x, x5=y)
align 4
blake2b_g:
    ldr x6, [x0]
    ldr x7, [x1]
    ldr x8, [x2]
    ldr x9, [x3]
    add x6, x6, x7
    add x6, x6, x4
    eor x9, x9, x6
    ror x9, x9, 32
    add x8, x8, x9
    eor x7, x7, x8
    ror x7, x7, 24
    add x6, x6, x7
    add x6, x6, x5
    eor x9, x9, x6
    ror x9, x9, 16
    add x8, x8, x9
    eor x7, x7, x8
    ror x7, x7, 63
    str x6, [x0]
    str x7, [x1]
    str x8, [x2]
    str x9, [x3]
    ret

// blake2b_compress(x0=Blake2bCtx*, x1=block128, w2=is_last)
align 4
blake2b_compress:
    frame save x19..x24, x30, locals(v: u64[16]), align 16
        mov x19, x0                 // ctx
        mov x20, x1                 // m (u64[16])
        add x21, sp, frame.v
        adr x4, b2b_iv_a64
        mov x5, 0
    .iv_lp:
        ldr x6, [x19, x5, lsl 3]
        str x6, [x21, x5, lsl 3]
        ldr x6, [x4, x5, lsl 3]
        add x7, x5, 8
        str x6, [x21, x7, lsl 3]
        add x5, x5, 1
        cmp x5, 8
        b.lo .iv_lp

        ldr x6, [x19, Blake2bCtx.t0]
        ldr x7, [x21, 96]
        eor x7, x7, x6
        str x7, [x21, 96]
        ldr x6, [x19, Blake2bCtx.t1]
        ldr x7, [x21, 104]
        eor x7, x7, x6
        str x7, [x21, 104]
        cbz w2, .rnds
        ldr x7, [x21, 112]
        mvn x7, x7
        str x7, [x21, 112]

    .rnds:
        mov w22, 0                  // r = 0..11
    .rnd_lp:
        mov w4, w22
        cmp w4, 10
        b.lo .s_ok
        sub w4, w4, 10
    .s_ok:
        adr x23, b2b_sigma_a64
        add x23, x23, x4, lsl 4

        // Column steps
        ldrb w6, [x23, 0]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 1]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 0
        add x1, x21, 32
        add x2, x21, 64
        add x3, x21, 96
        bl blake2b_g

        ldrb w6, [x23, 2]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 3]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 8
        add x1, x21, 40
        add x2, x21, 72
        add x3, x21, 104
        bl blake2b_g

        ldrb w6, [x23, 4]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 5]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 16
        add x1, x21, 48
        add x2, x21, 80
        add x3, x21, 112
        bl blake2b_g

        ldrb w6, [x23, 6]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 7]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 24
        add x1, x21, 56
        add x2, x21, 88
        add x3, x21, 120
        bl blake2b_g

        // Diagonal steps
        ldrb w6, [x23, 8]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 9]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 0
        add x1, x21, 40
        add x2, x21, 80
        add x3, x21, 120
        bl blake2b_g

        ldrb w6, [x23, 10]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 11]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 8
        add x1, x21, 48
        add x2, x21, 88
        add x3, x21, 96
        bl blake2b_g

        ldrb w6, [x23, 12]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 13]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 16
        add x1, x21, 56
        add x2, x21, 64
        add x3, x21, 104
        bl blake2b_g

        ldrb w6, [x23, 14]
        ldr x4, [x20, x6, lsl 3]
        ldrb w6, [x23, 15]
        ldr x5, [x20, x6, lsl 3]
        add x0, x21, 24
        add x1, x21, 32
        add x2, x21, 72
        add x3, x21, 112
        bl blake2b_g

        add w22, w22, 1
        cmp w22, 12
        b.lo .rnd_lp

        mov x5, 0
    .fin_h:
        ldr x6, [x21, x5, lsl 3]
        add x7, x5, 8
        ldr x8, [x21, x7, lsl 3]
        ldr x9, [x19, x5, lsl 3]
        eor x6, x6, x8
        eor x9, x9, x6
        str x9, [x19, x5, lsl 3]
        add x5, x5, 1
        cmp x5, 8
        b.lo .fin_h
    end
    ret

// blake2b_init(x0=ctx, w1=out_len, x2=key_or_0, w3=key_len) -> x0=1/0
align 4
blake2b_init:
    cbz x0, .bad
    cbz w1, .bad
    cmp w1, 64
    b.hi .bad
    cmp w3, 64
    b.hi .bad
    adr x4, b2b_iv_a64
    mov x5, 0
.cp_iv:
    ldr x6, [x4, x5, lsl 3]
    str x6, [x0, x5, lsl 3]
    add x5, x5, 1
    cmp x5, 8
    b.lo .cp_iv

    movi w6, 0x01010000
    orr w6, w6, w1
    orr w6, w6, w3, lsl 8
    ldr x7, [x0, 0]
    eor x7, x7, x6
    str x7, [x0, 0]

    str xzr, [x0, Blake2bCtx.t0]
    str xzr, [x0, Blake2bCtx.t1]
    str wzr, [x0, Blake2bCtx.buf_len]
    str w1,  [x0, Blake2bCtx.out_len]

    cbz w3, .ok
    add x8, x0, Blake2bCtx.buf
    mov x5, 0
.zk:
    str xzr, [x8, x5, lsl 3]
    add x5, x5, 1
    cmp x5, 16
    b.lo .zk
    mov x5, 0
.ck:
    cmp x5, x3
    b.hs .set_kl
    ldrb w9, [x2, x5]
    strb w9, [x8, x5]
    add x5, x5, 1
    b .ck
.set_kl:
    mov w9, 128
    str w9, [x0, Blake2bCtx.buf_len]
.ok:
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

// blake2b_update(x0=ctx, x1=data, x2=len)
align 4
blake2b_update:
    frame save x19..x22, x30, align 16
        cbz x2, .done
        mov x19, x0
        mov x20, x1
        mov x21, x2
    .lp:
        cbz x21, .done
        ldr w22, [x19, Blake2bCtx.buf_len]
        cmp w22, 128
        b.lo .fill
        ldr x3, [x19, Blake2bCtx.t0]
        ldr x4, [x19, Blake2bCtx.t1]
        adds x3, x3, 128
        adc x4, x4, xzr
        str x3, [x19, Blake2bCtx.t0]
        str x4, [x19, Blake2bCtx.t1]
        mov x0, x19
        add x1, x19, Blake2bCtx.buf
        mov w2, 0
        bl blake2b_compress
        str wzr, [x19, Blake2bCtx.buf_len]
        mov w22, 0
    .fill:
        mov x3, 128
        sub x3, x3, x22
        cmp x21, x3
        csel x3, x21, x3, lo
        add x4, x19, Blake2bCtx.buf
        add x4, x4, x22
        mov x5, 0
    .cp_lp:
        cmp x5, x3
        b.hs .cp_done
        ldrb w6, [x20, x5]
        strb w6, [x4, x5]
        add x5, x5, 1
        b .cp_lp
    .cp_done:
        add w22, w22, w3
        str w22, [x19, Blake2bCtx.buf_len]
        add x20, x20, x3
        sub x21, x21, x3
        b .lp
    .done:
    end
    ret

// blake2b_final(x0=ctx, x1=out)
align 4
blake2b_final:
    frame save x19..x20, x30, align 16
        mov x19, x0
        mov x20, x1
        ldr w3, [x19, Blake2bCtx.buf_len]
        ldr x4, [x19, Blake2bCtx.t0]
        ldr x5, [x19, Blake2bCtx.t1]
        adds x4, x4, x3
        adc x5, x5, xzr
        str x4, [x19, Blake2bCtx.t0]
        str x5, [x19, Blake2bCtx.t1]
        add x6, x19, Blake2bCtx.buf
    .pad:
        cmp w3, 128
        b.hs .comp
        strb wzr, [x6, x3]
        add w3, w3, 1
        b .pad
    .comp:
        mov x0, x19
        mov x1, x6
        mov w2, 1
        bl blake2b_compress

        ldr w4, [x19, Blake2bCtx.out_len]
        mov x3, 0
    .out_lp:
        cmp x3, x4
        b.hs .done
        ldrb w5, [x19, x3]
        strb w5, [x20, x3]
        add x3, x3, 1
        b .out_lp
    .done:
    end
    ret

// blake2b_hash(x0=data, x1=len, x2=out, w3=out_len) -> x0=1/0
align 4
blake2b_hash:
    frame save x19..x21, x30, locals(ctx: Blake2bCtx), align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
        add x0, sp, frame.ctx
        mov w1, w3
        mov x2, 0
        mov w3, 0
        bl blake2b_init
        cbz x0, .done
        add x0, sp, frame.ctx
        mov x1, x19
        mov x2, x20
        bl blake2b_update
        add x0, sp, frame.ctx
        mov x1, x21
        bl blake2b_final
        mov x0, 1
    .done:
    end
    ret

// blake2b_mac(x0=key, w1=key_len, x2=data, x3=len, x4=out, w5=out_len) -> x0=1/0
align 4
blake2b_mac:
    frame save x19..x21, x30, locals(ctx: Blake2bCtx), align 16
        mov x19, x2
        mov x20, x3
        mov x21, x4
        mov x2, x0
        mov w3, w1
        add x0, sp, frame.ctx
        mov w1, w5
        bl blake2b_init
        cbz x0, .done
        add x0, sp, frame.ctx
        mov x1, x19
        mov x2, x20
        bl blake2b_update
        add x0, sp, frame.ctx
        mov x1, x21
        bl blake2b_final
        mov x0, 1
    .done:
    end
    ret

end
end
