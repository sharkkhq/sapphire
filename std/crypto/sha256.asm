// std/crypto/sha256.asm — Layer 1: Dual-Arch FIPS 180-4 SHA-256, RFC 4231 HMAC-SHA256 & RFC 5869 HKDF-SHA256
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Supports both x86-64 (SysV AMD64) and AArch64 (AAPCS64, preserves x18).
// All routines are contract-verified by kyogre advise --contracts.

// ============================================================================
// Layer 0: Shared Constants & Context Struct (dual-arch)
// ============================================================================
SHA256_DIGEST_SIZE = 32
SHA256_BLOCK_SIZE  = 64

struct Sha256Ctx
    state:   u32[8]             // +0..31   h0..h7
    total:   u64                // +32..39  total message bytes hashed
    buf_len: u32                // +40..43  buffered bytes (0..63)
    pad0:    u32                // +44..47
    buf:     u8[64]             // +48..111 partial 64-byte block
end
assert Sha256Ctx.SIZE == 112

// ============================================================================
// x86-64 Implementation
// ============================================================================
if_arch x86_64
bits 64

contract sha256_init
    inputs    rdi
    outputs   none
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end

contract sha256_compress
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract sha256_update
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 416
    stack_net 0
end

contract sha256_final
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 416
    stack_net 0
end

contract sha256_hash
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 576
    stack_net 0
end

contract hmac_sha256
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 928
    stack_net 0
end

contract hkdf_sha256_extract
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 992
    stack_net 0
end

contract hkdf_sha256_expand
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1360
    stack_net 0
end

contract sha256_compress_blocks_shani
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rsi, rdx, r8, xmm0..xmm11, flags
    stack_max 0
    stack_net 0
end

contract sha256_update_shani
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm11, flags
    stack_max 64
    stack_net 0
end

contract sha256_hash_shani
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm11, flags
    stack_max 576
    stack_net 0
end

region text, align=16

align 16
sha256_k:
    dword 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    dword 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    dword 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    dword 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    dword 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    dword 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    dword 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    dword 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

// sha256_init(rdi=Sha256Ctx*)
align 16
sha256_init:
    mov dword [rdi + 0],  0x6a09e667
    mov dword [rdi + 4],  0xbb67ae85
    mov dword [rdi + 8],  0x3c6ef372
    mov dword [rdi + 12], 0xa54ff53a
    mov dword [rdi + 16], 0x510e527f
    mov dword [rdi + 20], 0x9b05688c
    mov dword [rdi + 24], 0x1f83d9ab
    mov dword [rdi + 28], 0x5be0cd19
    xor eax, eax
    mov [rdi + Sha256Ctx.total], rax
    mov [rdi + Sha256Ctx.buf_len], eax
    ret

// sha256_compress(rdi=u32[8]* state, rsi=u8[64]* block)
align 16
sha256_compress:
    frame save rbx, r12, r13, r14, r15, locals(w: u32[64], st_p: u64, pad0: u64), align 16
        mov [rsp + frame.st_p], rdi

        // 1. Load 16 big-endian u32 words into w[0..15]
        xor ecx, ecx
    .ld_w:
        mov eax, [rsi + rcx * 4]
        bswap eax
        mov [rsp + frame.w + rcx * 4], eax
        add ecx, 1
        cmp ecx, 16
        jb .ld_w

        // 2. Message schedule expansion w[16..63]
        // s0 = rotr(w[i-15], 7) ^ rotr(w[i-15], 18) ^ (w[i-15] >> 3)
        // s1 = rotr(w[i-2], 17) ^ rotr(w[i-2], 19)  ^ (w[i-2] >> 10)
        // w[i] = w[i-16] + s0 + w[i-7] + s1
        mov ecx, 16
    .exp_w:
        mov eax, [rsp + frame.w + rcx * 4 - 60]  // w[i-15]
        mov edx, eax
        mov r8d, eax
        ror eax, 7
        ror edx, 18
        shr r8d, 3
        xor eax, edx
        xor eax, r8d                             // s0
        add eax, [rsp + frame.w + rcx * 4 - 64]  // + w[i-16]
        add eax, [rsp + frame.w + rcx * 4 - 28]  // + w[i-7]

        mov edx, [rsp + frame.w + rcx * 4 - 8]   // w[i-2]
        mov r8d, edx
        mov r9d, edx
        ror edx, 17
        ror r8d, 19
        shr r9d, 10
        xor edx, r8d
        xor edx, r9d                             // s1
        add eax, edx
        mov [rsp + frame.w + rcx * 4], eax
        add ecx, 1
        cmp ecx, 64
        jb .exp_w

        // 3. Load working variables a..h into registers:
        //    r8d=a, r9d=b, r10d=c, r11d=d, r12d=e, r13d=f, r14d=g, r15d=h
        mov r8d,  [rdi + 0]
        mov r9d,  [rdi + 4]
        mov r10d, [rdi + 8]
        mov r11d, [rdi + 12]
        mov r12d, [rdi + 16]
        mov r13d, [rdi + 20]
        mov r14d, [rdi + 24]
        mov r15d, [rdi + 28]

        lea rbx, [rel sha256_k]
        xor ecx, ecx
    .rnd_lp:
        // S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
        mov eax, r12d
        mov edx, r12d
        mov esi, r12d
        ror eax, 6
        ror edx, 11
        ror esi, 25
        xor eax, edx
        xor eax, esi
        // ch = (e & f) ^ (~e & g) = g ^ (e & (f ^ g))
        mov edx, r13d
        xor edx, r14d
        and edx, r12d
        xor edx, r14d
        // temp1 = h + S1 + ch + K[i] + w[i]
        add eax, r15d
        add eax, edx
        add eax, [rbx + rcx * 4]
        add eax, [rsp + frame.w + rcx * 4]       // eax = temp1

        // S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
        mov edx, r8d
        mov esi, r8d
        mov edi, r8d
        ror edx, 2
        ror esi, 13
        ror edi, 22
        xor edx, esi
        xor edx, edi
        // maj = (a & b) ^ (a & c) ^ (b & c) = (a & b) | (c & (a | b))
        mov esi, r8d
        or  esi, r9d
        and esi, r10d
        mov edi, r8d
        and edi, r9d
        or  esi, edi
        add edx, esi                             // edx = temp2 = S0 + maj

        // Rotate state: h=g, g=f, f=e, e=d+temp1, d=c, c=b, b=a, a=temp1+temp2
        mov r15d, r14d
        mov r14d, r13d
        mov r13d, r12d
        lea r12d, [r11d + eax]
        mov r11d, r10d
        mov r10d, r9d
        mov r9d,  r8d
        lea r8d,  [eax + edx]

        add ecx, 1
        cmp ecx, 64
        jb .rnd_lp

        // 4. Add back into state[0..7]
        mov rdi, [rsp + frame.st_p]
        add [rdi + 0],  r8d
        add [rdi + 4],  r9d
        add [rdi + 8],  r10d
        add [rdi + 12], r11d
        add [rdi + 16], r12d
        add [rdi + 20], r13d
        add [rdi + 24], r14d
        add [rdi + 28], r15d
    end
    ret

// sha256_update(rdi=Sha256Ctx*, rsi=const u8* data, rdx=len)
align 16
sha256_update:
    frame save rbx, r12, r13, align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi                // ctx
        mov r12, rsi                // data
        mov r13, rdx                // rem
        add [rbx + Sha256Ctx.total], r13

        // Fill partial buffer if buf_len > 0
        mov ecx, [rbx + Sha256Ctx.buf_len]
        test ecx, ecx
        jz .full_blks
    .fill_lp:
        test r13, r13
        jz .store_blen
        mov al, [r12]
        mov [rbx + Sha256Ctx.buf + rcx], al
        add r12, 1
        sub r13, 1
        add ecx, 1
        cmp ecx, 64
        jb .fill_lp
        mov dword [rbx + Sha256Ctx.buf_len], 0
        mov rdi, rbx
        lea rsi, [rbx + Sha256Ctx.buf]
        call sha256_compress
        jmp .full_blks
    .store_blen:
        mov [rbx + Sha256Ctx.buf_len], ecx
        jmp .done

    .full_blks:
        cmp r13, 64
        jb .tail
        mov rdi, rbx
        mov rsi, r12
        call sha256_compress
        add r12, 64
        sub r13, 64
        jmp .full_blks

    .tail:
        test r13, r13
        jz .done
        xor ecx, ecx
    .tail_lp:
        mov al, [r12 + rcx]
        mov [rbx + Sha256Ctx.buf + rcx], al
        add ecx, 1
        cmp rcx, r13
        jb .tail_lp
        mov [rbx + Sha256Ctx.buf_len], r13d
    .done:
    end
    ret

// sha256_final(rdi=Sha256Ctx*, rsi=u8[32]* out)
align 16
sha256_final:
    frame save rbx, r12, align 16
        mov rbx, rdi                // ctx
        mov r12, rsi                // out32

        mov ecx, [rbx + Sha256Ctx.buf_len]
        mov byte [rbx + Sha256Ctx.buf + rcx], 0x80
        add ecx, 1
        cmp ecx, 56
        jbe .pad_z
    .pad_hi:
        cmp ecx, 64
        jae .comp_hi
        mov byte [rbx + Sha256Ctx.buf + rcx], 0
        add ecx, 1
        jmp .pad_hi
    .comp_hi:
        mov rdi, rbx
        lea rsi, [rbx + Sha256Ctx.buf]
        call sha256_compress
        xor ecx, ecx
    .pad_z:
        cmp ecx, 56
        jae .put_len
        mov byte [rbx + Sha256Ctx.buf + rcx], 0
        add ecx, 1
        jmp .pad_z
    .put_len:
        mov rax, [rbx + Sha256Ctx.total]
        shl rax, 3                  // bit length
        bswap rax
        mov [rbx + Sha256Ctx.buf + 56], rax
        mov rdi, rbx
        lea rsi, [rbx + Sha256Ctx.buf]
        call sha256_compress

        // Output 8 big-endian u32 words
        xor ecx, ecx
    .out_lp:
        mov eax, [rbx + rcx * 4]
        bswap eax
        mov [r12 + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .out_lp
    end
    ret

// sha256_hash(rdi=data, rsi=len, rdx=u8[32]* out)
align 16
sha256_hash:
    frame save rbx, r12, r13, locals(ctx: Sha256Ctx), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.ctx]
        call sha256_init
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call sha256_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        call sha256_final
    end
    ret

// hmac_sha256(rdi=key, rsi=key_len, rdx=msg, rcx=msg_len, r8=u8[32]* out)
// RFC 4231 HMAC-SHA256 (handles arbitrary key lengths including > 64 bytes).
align 16
hmac_sha256:
    frame save rbx, r12, r13, r14, r15, locals(ctx: Sha256Ctx, kblk: u8[64], ipad: u8[64], inner: u8[32]), align 16
        mov rbx, rdi                // key
        mov r12, rsi                // key_len
        mov r13, rdx                // msg
        mov r14, rcx                // msg_len
        mov r15, r8                 // out32

        // Zero kblk[64]
        xor eax, eax
        xor ecx, ecx
    .zk:
        mov [rsp + frame.kblk + rcx * 8], rax
        add ecx, 1
        cmp ecx, 8
        jb .zk

        cmp r12, 64
        ja .hash_key
        // Copy key_len bytes directly into kblk
        xor ecx, ecx
    .ck:
        cmp rcx, r12
        jae .build_pads
        mov al, [rbx + rcx]
        mov [rsp + frame.kblk + rcx], al
        add rcx, 1
        jmp .ck
    .hash_key:
        mov rdi, rbx
        mov rsi, r12
        lea rdx, [rsp + frame.kblk]
        call sha256_hash

    .build_pads:
        // Inner hash: SHA256((kblk ^ 0x36) || msg)
        xor ecx, ecx
    .mk_ip:
        mov al, [rsp + frame.kblk + rcx]
        xor al, 0x36
        mov [rsp + frame.ipad + rcx], al
        add ecx, 1
        cmp ecx, 64
        jb .mk_ip

        lea rdi, [rsp + frame.ctx]
        call sha256_init
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.ipad]
        mov edx, 64
        call sha256_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        mov rdx, r14
        call sha256_update
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.inner]
        call sha256_final

        // Outer hash: SHA256((kblk ^ 0x5c) || inner)
        xor ecx, ecx
    .mk_op:
        mov al, [rsp + frame.kblk + rcx]
        xor al, 0x5c
        mov [rsp + frame.ipad + rcx], al
        add ecx, 1
        cmp ecx, 64
        jb .mk_op

        lea rdi, [rsp + frame.ctx]
        call sha256_init
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.ipad]
        mov edx, 64
        call sha256_update
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.inner]
        mov edx, 32
        call sha256_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r15
        call sha256_final
    end
    ret

// hkdf_sha256_extract(rdi=salt, rsi=salt_len, rdx=ikm, rcx=ikm_len, r8=u8[32]* prk_out)
// RFC 5869 Section 2.2: PRK = HMAC-SHA256(salt (or 32 zero bytes if salt_len==0), IKM)
align 16
hkdf_sha256_extract:
    frame locals(zsalt: u8[32]), align 16
        test rsi, rsi
        jnz .go
        xor eax, eax
        mov [rsp + frame.zsalt + 0], rax
        mov [rsp + frame.zsalt + 8], rax
        mov [rsp + frame.zsalt + 16], rax
        mov [rsp + frame.zsalt + 24], rax
        lea rdi, [rsp + frame.zsalt]
        mov esi, 32
    .go:
        call hmac_sha256
    end
    ret

// hkdf_sha256_expand(rdi=u8[32]* prk, rsi=info, rdx=info_len, rcx=okm_out, r8=okm_len) -> rax=1 ok / 0 err
// RFC 5869 Section 2.3: supports okm_len <= 255*32 (8160 bytes) and info_len <= 256.
align 16
hkdf_sha256_expand:
    frame save rbx, r12, r13, r14, r15, locals(t_prev: u8[32], msg: u8[304], rem: u64, ctr: u32, pad0: u32), align 16
        cmp r8, 8160
        ja .fail
        cmp rdx, 256
        ja .fail
        mov rbx, rdi                // prk
        mov r12, rsi                // info
        mov r13, rdx                // info_len
        mov r14, rcx                // okm cursor
        mov [rsp + frame.rem], r8
        mov dword [rsp + frame.ctr], 1
    .lp:
        mov rax, [rsp + frame.rem]
        test rax, rax
        jz .ok
        lea r15, [rsp + frame.msg]
        xor ecx, ecx                // msg_len = 0
        cmp dword [rsp + frame.ctr], 1
        je .add_info
        // Prepend T(i-1) (32 bytes)
        xor eax, eax
    .cp_t:
        mov r9, [rsp + frame.t_prev + rax * 8]
        mov [r15 + rax * 8], r9
        add eax, 1
        cmp eax, 4
        jb .cp_t
        mov ecx, 32
    .add_info:
        xor eax, eax
    .cp_i:
        cmp rax, r13
        jae .add_ctr
        mov dl, [r12 + rax]
        mov [r15 + rcx], dl
        add rcx, 1
        add rax, 1
        jmp .cp_i
    .add_ctr:
        mov eax, [rsp + frame.ctr]
        mov [r15 + rcx], al
        add rcx, 1

        mov rdi, rbx
        mov esi, 32
        mov rdx, r15
        lea r8, [rsp + frame.t_prev]
        call hmac_sha256

        // Copy min(32, rem) bytes from t_prev to okm
        mov r9, [rsp + frame.rem]
        cmp r9, 32
        jbe .cp_okm
        mov r9d, 32
    .cp_okm:
        xor ecx, ecx
    .okm_lp:
        cmp rcx, r9
        jae .adv
        mov al, [rsp + frame.t_prev + rcx]
        mov [r14 + rcx], al
        add rcx, 1
        jmp .okm_lp
    .adv:
        add r14, r9
        sub [rsp + frame.rem], r9
        add dword [rsp + frame.ctr], 1
        jmp .lp
    .ok:
        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

end

// Hardware-accelerated x86-64 SHA-NI region (explicitly gate via std/simd/cpu.asm::has_sha_ni).
// Processes arbitrary block counts keeping state in XMM5/XMM6 across the entire loop (~2.5+ GiB/s on Zen 4).
region text_shani, align=16, requires=sse41+shani

align 16
sha256_bswap_mask:
    byte 3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12

// sha256_compress_blocks_shani(rdi=Sha256Ctx*, rsi=const u8* blocks, rdx=num_blocks)
align 16
sha256_compress_blocks_shani:
    test rdx, rdx
    jz .done
    lea r8, [rel sha256_k]
    movdqa xmm11, oword [rel sha256_bswap_mask]

    // Load h[0..7] -> STATE0 (xmm5 = {f,e,b,a}), STATE1 (xmm6 = {h,g,d,c})
    movdqu xmm5, oword [rdi]
    movdqu xmm6, oword [rdi + 16]
    pshufd xmm5, xmm5, 0xb1
    pshufd xmm6, xmm6, 0x1b
    movdqa xmm7, xmm5
    palignr xmm5, xmm6, 8
    pblendw xmm6, xmm7, 0xf0

.blk_lp:
    movdqa xmm9, xmm5               // ABEF_SAVE
    movdqa xmm10, xmm6              // CDGH_SAVE

    // Rounds 0..3
    movdqu xmm1, oword [rsi + 0]
    pshufb xmm1, xmm11
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 0]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    // Rounds 4..7
    movdqu xmm2, oword [rsi + 16]
    pshufb xmm2, xmm11
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 16]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm1, xmm2

    // Rounds 8..11
    movdqu xmm3, oword [rsi + 32]
    pshufb xmm3, xmm11
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 32]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm2, xmm3

    // Rounds 12..15
    movdqu xmm4, oword [rsi + 48]
    pshufb xmm4, xmm11
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 48]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm4
    palignr xmm8, xmm3, 4
    paddd xmm1, xmm8
    sha256msg2 xmm1, xmm4
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm3, xmm4

    // Rounds 16..19
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 64]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm1
    palignr xmm8, xmm4, 4
    paddd xmm2, xmm8
    sha256msg2 xmm2, xmm1
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm4, xmm1

    // Rounds 20..23
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 80]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm2
    palignr xmm8, xmm1, 4
    paddd xmm3, xmm8
    sha256msg2 xmm3, xmm2
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm1, xmm2

    // Rounds 24..27
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 96]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm3
    palignr xmm8, xmm2, 4
    paddd xmm4, xmm8
    sha256msg2 xmm4, xmm3
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm2, xmm3

    // Rounds 28..31
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 112]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm4
    palignr xmm8, xmm3, 4
    paddd xmm1, xmm8
    sha256msg2 xmm1, xmm4
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm3, xmm4

    // Rounds 32..35
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 128]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm1
    palignr xmm8, xmm4, 4
    paddd xmm2, xmm8
    sha256msg2 xmm2, xmm1
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm4, xmm1

    // Rounds 36..39
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 144]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm2
    palignr xmm8, xmm1, 4
    paddd xmm3, xmm8
    sha256msg2 xmm3, xmm2
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm1, xmm2

    // Rounds 40..43
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 160]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm3
    palignr xmm8, xmm2, 4
    paddd xmm4, xmm8
    sha256msg2 xmm4, xmm3
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm2, xmm3

    // Rounds 44..47
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 176]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm4
    palignr xmm8, xmm3, 4
    paddd xmm1, xmm8
    sha256msg2 xmm1, xmm4
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm3, xmm4

    // Rounds 48..51
    movdqa xmm0, xmm1
    paddd xmm0, oword [r8 + 192]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm1
    palignr xmm8, xmm4, 4
    paddd xmm2, xmm8
    sha256msg2 xmm2, xmm1
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6
    sha256msg1 xmm4, xmm1

    // Rounds 52..55
    movdqa xmm0, xmm2
    paddd xmm0, oword [r8 + 208]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm2
    palignr xmm8, xmm1, 4
    paddd xmm3, xmm8
    sha256msg2 xmm3, xmm2
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    // Rounds 56..59
    movdqa xmm0, xmm3
    paddd xmm0, oword [r8 + 224]
    sha256rnds2 xmm6, xmm5
    movdqa xmm8, xmm3
    palignr xmm8, xmm2, 4
    paddd xmm4, xmm8
    sha256msg2 xmm4, xmm3
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    // Rounds 60..63
    movdqa xmm0, xmm4
    paddd xmm0, oword [r8 + 240]
    sha256rnds2 xmm6, xmm5
    pshufd xmm0, xmm0, 0x0e
    sha256rnds2 xmm5, xmm6

    paddd xmm5, xmm9
    paddd xmm6, xmm10
    add rsi, 64
    sub rdx, 1
    jnz .blk_lp

    // Un-shuffle back to h[0..7] = {a,b,c,d}, {e,f,g,h}
    pshufd xmm5, xmm5, 0x1b
    pshufd xmm6, xmm6, 0xb1
    movdqa xmm7, xmm5
    pblendw xmm5, xmm6, 0xf0
    palignr xmm6, xmm7, 8
    movdqu oword [rdi], xmm5
    movdqu oword [rdi + 16], xmm6
.done:
    ret

// sha256_update_shani(rdi=Sha256Ctx*, rsi=const u8* data, rdx=len)
align 16
sha256_update_shani:
    frame save rbx, r12, r13, align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        add [rbx + Sha256Ctx.total], r13

        mov ecx, [rbx + Sha256Ctx.buf_len]
        test ecx, ecx
        jz .full_blks
    .fill_lp:
        test r13, r13
        jz .store_blen
        mov al, [r12]
        mov [rbx + Sha256Ctx.buf + rcx], al
        add r12, 1
        sub r13, 1
        add ecx, 1
        cmp ecx, 64
        jb .fill_lp
        mov dword [rbx + Sha256Ctx.buf_len], 0
        mov rdi, rbx
        lea rsi, [rbx + Sha256Ctx.buf]
        mov edx, 1
        call sha256_compress_blocks_shani
        jmp .full_blks
    .store_blen:
        mov [rbx + Sha256Ctx.buf_len], ecx
        jmp .done

    .full_blks:
        mov rdx, r13
        shr rdx, 6
        test rdx, rdx
        jz .tail
        mov rdi, rbx
        mov rsi, r12
        call sha256_compress_blocks_shani
        mov rax, r13
        and rax, -64
        add r12, rax
        and r13d, 63

    .tail:
        test r13, r13
        jz .done
        xor ecx, ecx
    .tail_lp:
        mov al, [r12 + rcx]
        mov [rbx + Sha256Ctx.buf + rcx], al
        add ecx, 1
        cmp rcx, r13
        jb .tail_lp
        mov [rbx + Sha256Ctx.buf_len], r13d
    .done:
    end
    ret

// sha256_hash_shani(rdi=data, rsi=len, rdx=u8[32]* out)
align 16
sha256_hash_shani:
    frame save rbx, r12, r13, locals(ctx: Sha256Ctx), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.ctx]
        call sha256_init
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call sha256_update_shani
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        call sha256_final
    end
    ret

end
end

// ============================================================================
// AArch64 Implementation (AAPCS64, preserves x18)
// ============================================================================
if_arch aarch64

contract sha256_init
    inputs    x0
    outputs   none
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract sha256_compress
    inputs    x0, x1
    outputs   none
    clobbers  x2..x17, flags
    stack_max 384
    stack_net 0
end

contract sha256_update
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 448
    stack_net 0
end

contract sha256_final
    inputs    x0, x1
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 448
    stack_net 0
end

contract sha256_hash
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 608
    stack_net 0
end

contract hmac_sha256
    inputs    x0, x1, x2, x3, x4
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 960
    stack_net 0
end

contract hkdf_sha256_extract
    inputs    x0, x1, x2, x3, x4
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 1024
    stack_net 0
end

contract hkdf_sha256_expand
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x17, x30, flags
    stack_max 1408
    stack_net 0
end

region text, align=16

align 16
sha256_k_a64:
    dword 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    dword 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    dword 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    dword 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    dword 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    dword 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    dword 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    dword 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

align 4
sha256_iv_a64:
    dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

// sha256_init(x0=Sha256Ctx*)
align 4
sha256_init:
    adr x1, sha256_iv_a64
    ldr x2, [x1, 0]
    str x2, [x0, 0]
    ldr x2, [x1, 8]
    str x2, [x0, 8]
    ldr x2, [x1, 16]
    str x2, [x0, 16]
    ldr x2, [x1, 24]
    str x2, [x0, 24]
    str xzr, [x0, Sha256Ctx.total]
    str wzr, [x0, Sha256Ctx.buf_len]
    ret

// sha256_compress(x0=u32[8]* state, x1=u8[64]* block)
align 4
sha256_compress:
    frame save x19..x28, locals(w: u32[64]), align 16
        add x2, sp, frame.w
        mov x3, 0
    .ld_w:
        ldr w4, [x1, x3, lsl 2]
        rev w4, w4
        str w4, [x2, x3, lsl 2]
        add x3, x3, 1
        cmp x3, 16
        b.lo .ld_w

        // Message schedule w[16..63]
        mov x3, 16
    .exp_w:
        sub x4, x3, 15
        ldr w5, [x2, x4, lsl 2]
        ror w6, w5, 7
        ror w7, w5, 18
        eor w6, w6, w7
        eor w6, w6, w5, lsr 3       // s0

        sub x4, x3, 2
        ldr w5, [x2, x4, lsl 2]
        ror w7, w5, 17
        ror w9, w5, 19
        eor w7, w7, w9
        eor w7, w7, w5, lsr 10      // s1

        sub x4, x3, 16
        ldr w9, [x2, x4, lsl 2]
        sub x4, x3, 7
        ldr w10, [x2, x4, lsl 2]
        add w9, w9, w6
        add w9, w9, w10
        add w9, w9, w7
        str w9, [x2, x3, lsl 2]
        add x3, x3, 1
        cmp x3, 64
        b.lo .exp_w

        // Load a..h into w19..w26
        ldp w19, w20, [x0, 0]
        ldp w21, w22, [x0, 8]
        ldp w23, w24, [x0, 16]
        ldp w25, w26, [x0, 24]

        adr x27, sha256_k_a64
        mov x3, 0
    .rnd_lp:
        // S1 = ror(e,6) ^ ror(e,11) ^ ror(e,25)
        ror w4, w23, 6
        ror w5, w23, 11
        ror w6, w23, 25
        eor w4, w4, w5
        eor w4, w4, w6
        // ch = g ^ (e & (f ^ g))
        eor w5, w24, w25
        and w5, w5, w23
        eor w5, w5, w25
        // temp1 = h + S1 + ch + K[i] + w[i]
        ldr w6, [x27, x3, lsl 2]
        ldr w7, [x2, x3, lsl 2]
        add w4, w4, w26
        add w4, w4, w5
        add w4, w4, w6
        add w4, w4, w7              // w4 = temp1

        // S0 = ror(a,2) ^ ror(a,13) ^ ror(a,22)
        ror w5, w19, 2
        ror w6, w19, 13
        ror w7, w19, 22
        eor w5, w5, w6
        eor w5, w5, w7
        // maj = (a & b) | (c & (a | b))
        orr w6, w19, w20
        and w6, w6, w21
        and w7, w19, w20
        orr w6, w6, w7
        add w5, w5, w6              // w5 = temp2

        mov w26, w25
        mov w25, w24
        mov w24, w23
        add w23, w22, w4
        mov w22, w21
        mov w21, w20
        mov w20, w19
        add w19, w4, w5

        add x3, x3, 1
        cmp x3, 64
        b.lo .rnd_lp

        ldp w4, w5, [x0, 0]
        add w4, w4, w19
        add w5, w5, w20
        stp w4, w5, [x0, 0]
        ldp w4, w5, [x0, 8]
        add w4, w4, w21
        add w5, w5, w22
        stp w4, w5, [x0, 8]
        ldp w4, w5, [x0, 16]
        add w4, w4, w23
        add w5, w5, w24
        stp w4, w5, [x0, 16]
        ldp w4, w5, [x0, 24]
        add w4, w4, w25
        add w5, w5, w26
        stp w4, w5, [x0, 24]
    end
    ret

// sha256_update(x0=Sha256Ctx*, x1=data, x2=len)
align 4
sha256_update:
    frame save x19..x22, x30, align 16
        cbz x2, .done
        mov x19, x0                 // ctx
        mov x20, x1                 // data
        mov x21, x2                 // rem
        ldr x3, [x19, Sha256Ctx.total]
        add x3, x3, x21
        str x3, [x19, Sha256Ctx.total]

        ldr w22, [x19, Sha256Ctx.buf_len]
        cbz w22, .full_blks
        add x4, x19, Sha256Ctx.buf
    .fill_lp:
        cbz x21, .st_blen
        ldrb w5, [x20], 1
        strb w5, [x4, x22]
        sub x21, x21, 1
        add w22, w22, 1
        cmp w22, 64
        b.lo .fill_lp
        str wzr, [x19, Sha256Ctx.buf_len]
        mov x0, x19
        add x1, x19, Sha256Ctx.buf
        bl sha256_compress
        b .full_blks
    .st_blen:
        str w22, [x19, Sha256Ctx.buf_len]
        b .done

    .full_blks:
        cmp x21, 64
        b.lo .tail
        mov x0, x19
        mov x1, x20
        bl sha256_compress
        add x20, x20, 64
        sub x21, x21, 64
        b .full_blks

    .tail:
        cbz x21, .done
        add x4, x19, Sha256Ctx.buf
        mov x3, 0
    .tail_lp:
        ldrb w5, [x20, x3]
        strb w5, [x4, x3]
        add x3, x3, 1
        cmp x3, x21
        b.lo .tail_lp
        str w21, [x19, Sha256Ctx.buf_len]
    .done:
    end
    ret

// sha256_final(x0=Sha256Ctx*, x1=u8[32]* out)
align 4
sha256_final:
    frame save x19..x21, x30, align 16
        mov x19, x0
        mov x20, x1
        add x21, x19, Sha256Ctx.buf
        ldr w3, [x19, Sha256Ctx.buf_len]
        mov w4, 0x80
        strb w4, [x21, x3]
        add w3, w3, 1
        cmp w3, 56
        b.ls .pad_z
    .pad_hi:
        cmp w3, 64
        b.hs .comp_hi
        strb wzr, [x21, x3]
        add w3, w3, 1
        b .pad_hi
    .comp_hi:
        mov x0, x19
        mov x1, x21
        bl sha256_compress
        mov w3, 0
    .pad_z:
        cmp w3, 56
        b.hs .put_len
        strb wzr, [x21, x3]
        add w3, w3, 1
        b .pad_z
    .put_len:
        ldr x4, [x19, Sha256Ctx.total]
        lsl x4, x4, 3
        rev x4, x4
        str x4, [x21, 56]
        mov x0, x19
        mov x1, x21
        bl sha256_compress

        mov x3, 0
    .out_lp:
        ldr w4, [x19, x3, lsl 2]
        rev w4, w4
        str w4, [x20, x3, lsl 2]
        add x3, x3, 1
        cmp x3, 8
        b.lo .out_lp
    end
    ret

// sha256_hash(x0=data, x1=len, x2=out32)
align 4
sha256_hash:
    frame save x19..x21, x30, locals(ctx: Sha256Ctx), align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
        add x0, sp, frame.ctx
        bl sha256_init
        add x0, sp, frame.ctx
        mov x1, x19
        mov x2, x20
        bl sha256_update
        add x0, sp, frame.ctx
        mov x1, x21
        bl sha256_final
    end
    ret

// hmac_sha256(x0=key, x1=key_len, x2=msg, x3=msg_len, x4=out32)
align 4
hmac_sha256:
    frame save x19..x24, x30, locals(ctx: Sha256Ctx, kblk: u8[64], ipad: u8[64], inner: u8[32]), align 16
        mov x19, x0                 // key
        mov x20, x1                 // key_len
        mov x21, x2                 // msg
        mov x22, x3                 // msg_len
        mov x23, x4                 // out32

        add x5, sp, frame.kblk
        mov x6, 0
    .zk:
        str xzr, [x5, x6, lsl 3]
        add x6, x6, 1
        cmp x6, 8
        b.lo .zk

        cmp x20, 64
        b.hi .hash_k
        mov x6, 0
    .ck:
        cmp x6, x20
        b.hs .pads
        ldrb w7, [x19, x6]
        strb w7, [x5, x6]
        add x6, x6, 1
        b .ck
    .hash_k:
        mov x0, x19
        mov x1, x20
        add x2, sp, frame.kblk
        bl sha256_hash

    .pads:
        add x5, sp, frame.kblk
        add x6, sp, frame.ipad
        mov x7, 0
        mov w10, 0x36
    .mk_ip:
        ldrb w9, [x5, x7]
        eor w9, w9, w10
        strb w9, [x6, x7]
        add x7, x7, 1
        cmp x7, 64
        b.lo .mk_ip

        add x0, sp, frame.ctx
        bl sha256_init
        add x0, sp, frame.ctx
        add x1, sp, frame.ipad
        mov x2, 64
        bl sha256_update
        add x0, sp, frame.ctx
        mov x1, x21
        mov x2, x22
        bl sha256_update
        add x0, sp, frame.ctx
        add x1, sp, frame.inner
        bl sha256_final

        add x5, sp, frame.kblk
        add x6, sp, frame.ipad
        mov x7, 0
        mov w10, 0x5c
    .mk_op:
        ldrb w9, [x5, x7]
        eor w9, w9, w10
        strb w9, [x6, x7]
        add x7, x7, 1
        cmp x7, 64
        b.lo .mk_op

        add x0, sp, frame.ctx
        bl sha256_init
        add x0, sp, frame.ctx
        add x1, sp, frame.ipad
        mov x2, 64
        bl sha256_update
        add x0, sp, frame.ctx
        add x1, sp, frame.inner
        mov x2, 32
        bl sha256_update
        add x0, sp, frame.ctx
        mov x1, x23
        bl sha256_final
    end
    ret

// hkdf_sha256_extract(x0=salt, x1=salt_len, x2=ikm, x3=ikm_len, x4=prk32)
align 4
hkdf_sha256_extract:
    frame save x30, locals(zsalt: u8[32]), align 16
        cbnz x1, .go
        add x0, sp, frame.zsalt
        stp xzr, xzr, [x0, 0]
        stp xzr, xzr, [x0, 16]
        mov x1, 32
    .go:
        bl hmac_sha256
    end
    ret

// hkdf_sha256_expand(x0=prk32, x1=info, x2=info_len, x3=okm, x4=okm_len) -> x0=1 ok / 0 err
align 4
hkdf_sha256_expand:
    frame save x19..x25, x30, locals(t_prev: u8[32], msg: u8[304]), align 16
        movi x5, 8160
        cmp x4, x5
        b.hi .fail
        cmp x2, 256
        b.hi .fail
        mov x19, x0                 // prk
        mov x20, x1                 // info
        mov x21, x2                 // info_len
        mov x22, x3                 // okm cursor
        mov x23, x4                 // rem
        mov w24, 1                  // ctr
    .lp:
        cbz x23, .ok
        add x25, sp, frame.msg
        mov x5, 0                   // msg_len
        cmp w24, 1
        b.eq .add_info
        add x6, sp, frame.t_prev
        ldp x7, x9, [x6, 0]
        stp x7, x9, [x25, 0]
        ldp x7, x9, [x6, 16]
        stp x7, x9, [x25, 16]
        mov x5, 32
    .add_info:
        mov x6, 0
    .cp_i:
        cmp x6, x21
        b.hs .add_ctr
        ldrb w7, [x20, x6]
        strb w7, [x25, x5]
        add x5, x5, 1
        add x6, x6, 1
        b .cp_i
    .add_ctr:
        strb w24, [x25, x5]
        add x5, x5, 1

        mov x0, x19
        mov x1, 32
        mov x2, x25
        mov x3, x5
        add x4, sp, frame.t_prev
        bl hmac_sha256

        mov x6, 32
        cmp x23, x6
        csel x6, x23, x6, lo        // take = min(rem, 32)
        add x7, sp, frame.t_prev
        mov x9, 0
    .cp_o:
        cmp x9, x6
        b.hs .adv
        ldrb w10, [x7, x9]
        strb w10, [x22, x9]
        add x9, x9, 1
        b .cp_o
    .adv:
        add x22, x22, x6
        sub x23, x23, x6
        add w24, w24, 1
        b .lp
    .ok:
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

end
end
