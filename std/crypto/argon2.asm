// std/crypto/argon2.asm — Layer 1: Dual-Arch RFC 9106 Argon2id / Argon2i / Argon2d KDF
// Dependencies: Layer 1 only (std/crypto/blake2b.asm). Zero OS, zero libc, zero hidden heap!
// Caller supplies working memory buffer (>= 4 * lanes * floor(m_cost / (4 * lanes)) * 1024 bytes).
// Supports both x86-64 (SysV AMD64) and AArch64 (AAPCS64, preserves x18).
// All routines are contract-verified by kyogre advise --contracts.

// ============================================================================
// Layer 0: Shared RFC 9106 Constants & Parameter Struct (dual-arch)
// ============================================================================
ARGON2_D       = 0
ARGON2_I       = 1
ARGON2_ID      = 2
ARGON2_VERSION = 0x13
ARGON2_BLOCK_B = 1024

struct Argon2Params
    pwd:        u64             // +0   password bytes
    pwd_len:    u32             // +8
    salt_len:   u32             // +12
    salt:       u64             // +16  salt bytes
    secret:     u64             // +24  optional secret key (0 if secret_len==0)
    secret_len: u32             // +32
    ad_len:     u32             // +36
    ad:         u64             // +40  optional associated data (0 if ad_len==0)
    out:        u64             // +48  output tag buffer
    out_len:    u32             // +56  tag length (>= 4)
    t_cost:     u32             // +60  time cost / passes (>= 1)
    m_cost:     u32             // +64  memory cost in KiB (>= 8 * lanes)
    lanes:      u32             // +68  parallelism p (>= 1)
    type:       u32             // +72  ARGON2_D (0), ARGON2_I (1), ARGON2_ID (2)
    pad0:       u32             // +76
end
assert Argon2Params.SIZE == 80

// ============================================================================
// x86-64 Implementation
// ============================================================================
if_arch x86_64
bits 64

import "blake2b.asm" as b2b

contract argon2_gb
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, r8..r11, flags
    stack_max 8
    stack_net 0
end

contract argon2_p
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract argon2_compress
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2240
    stack_net 0
end

contract argon2_hprime
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1024
    stack_net 0
end

contract argon2_hash
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6144
    stack_net 0
end

contract argon2_p_avx2
    inputs    ymm0, ymm1, ymm2, ymm3, ymm12, ymm13, ymm14
    outputs   ymm0, ymm1, ymm2, ymm3
    clobbers  ymm0..ymm5
    stack_max 0
    stack_net 0
end

contract argon2_compress_avx2
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, r8..r10, ymm0..ymm5, ymm12..ymm14, flags
    stack_max 2144
    stack_net 0
end

contract argon2_hash_avx2
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, ymm12..ymm14, flags
    stack_max 6144
    stack_net 0
end

region text, align=16

// argon2_gb(rdi=&a, rsi=&b, rdx=&c, rcx=&d)
// RFC 9106 Section 3.5 G_B mixing with 2 * lo32(x) * lo32(y) multiplication!
align 16
argon2_gb:
    mov r8,  [rdi]              // a
    mov r9,  [rsi]              // b
    mov r10, [rdx]              // c
    mov r11, [rcx]              // d

    push rdx
    // a = a + b + 2 * lo32(a) * lo32(b)
    mov eax, r8d
    mov edx, r9d
    mul rdx                     // rax = lo32(a) * lo32(b)
    shl rax, 1
    add r8, r9
    add r8, rax
    // d = rotr(d ^ a, 32)
    xor r11, r8
    ror r11, 32
    // c = c + d + 2 * lo32(c) * lo32(d)
    mov eax, r10d
    mov edx, r11d
    mul rdx
    shl rax, 1
    add r10, r11
    add r10, rax
    // b = rotr(b ^ c, 24)
    xor r9, r10
    ror r9, 24
    // a = a + b + 2 * lo32(a) * lo32(b)
    mov eax, r8d
    mov edx, r9d
    mul rdx
    shl rax, 1
    add r8, r9
    add r8, rax
    // d = rotr(d ^ a, 16)
    xor r11, r8
    ror r11, 16
    // c = c + d + 2 * lo32(c) * lo32(d)
    mov eax, r10d
    mov edx, r11d
    mul rdx
    shl rax, 1
    add r10, r11
    add r10, rax
    // b = rotr(b ^ c, 63)
    xor r9, r10
    ror r9, 63
    pop rdx

    mov [rdi], r8
    mov [rsi], r9
    mov [rdx], r10
    mov [rcx], r11
    ret

// argon2_p(rdi=u64* base, rsi=stride_bytes_between_pairs)
// Applies RFC 9106 permutation P to 8 pairs of u64s:
//   pair k (k=0..7) is at (base + k*stride + 0, base + k*stride + 8) -> v[2k], v[2k+1].
//   For a row:    base = &Z[16*row],   stride = 16  (contiguous 16 u64s!)
//   For a column: base = &Z[2*col],    stride = 128 (strided across 8 rows!)
align 16
argon2_p:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // p0
        mov r12, rsi                // stride (16 or 128)
        lea r13, [rbx + r12 * 2]    // p2
        lea r14, [r13 + r12 * 2]    // p4
        lea r15, [r14 + r12 * 2]    // p6

        // Column G_B calls:
        // (0,4,8,12) = (p0+0, p2+0, p4+0, p6+0)
        mov rdi, rbx
        mov rsi, r13
        mov rdx, r14
        mov rcx, r15
        call argon2_gb
        // (1,5,9,13) = (p0+8, p2+8, p4+8, p6+8)
        lea rdi, [rbx + 8]
        lea rsi, [r13 + 8]
        lea rdx, [r14 + 8]
        lea rcx, [r15 + 8]
        call argon2_gb
        // (2,6,10,14) = (p0+s+0, p2+s+0, p4+s+0, p6+s+0)
        lea rdi, [rbx + r12]
        lea rsi, [r13 + r12]
        lea rdx, [r14 + r12]
        lea rcx, [r15 + r12]
        call argon2_gb
        // (3,7,11,15) = (p0+s+8, p2+s+8, p4+s+8, p6+s+8)
        lea rdi, [rbx + r12 + 8]
        lea rsi, [r13 + r12 + 8]
        lea rdx, [r14 + r12 + 8]
        lea rcx, [r15 + r12 + 8]
        call argon2_gb

        // Diagonal G_B calls:
        // (0,5,10,15) = (p0+0, p2+8, p4+s+0, p6+s+8)
        mov rdi, rbx
        lea rsi, [r13 + 8]
        lea rdx, [r14 + r12]
        lea rcx, [r15 + r12 + 8]
        call argon2_gb
        // (1,6,11,12) = (p0+8, p2+s+0, p4+s+8, p6+0)
        lea rdi, [rbx + 8]
        lea rsi, [r13 + r12]
        lea rdx, [r14 + r12 + 8]
        mov rcx, r15
        call argon2_gb
        // (2,7,8,13) = (p0+s+0, p2+s+8, p4+0, p6+8)
        lea rdi, [rbx + r12]
        lea rsi, [r13 + r12 + 8]
        mov rdx, r14
        lea rcx, [r15 + 8]
        call argon2_gb
        // (3,4,9,14) = (p0+s+8, p2+0, p4+8, p6+s+0)
        lea rdi, [rbx + r12 + 8]
        mov rsi, r13
        lea rdx, [r14 + 8]
        lea rcx, [r15 + r12]
        call argon2_gb
    end
    ret

// argon2_compress(rdi=u64[128]* dst, rsi=u64[128]* x_blk, rdx=u64[128]* y_blk, ecx=xor_into_dst)
// Computes G(X, Y) = P_col(P_row(X ^ Y)) ^ (X ^ Y); stores or XORs into dst.
align 16
argon2_compress:
    frame save rbx, r12, r13, r14, locals(r_blk: u64[128], z_blk: u64[128]), align 16
        mov rbx, rdi                // dst
        mov r12d, ecx               // xor_flag
        lea r13, [rsp + frame.r_blk]
        lea r14, [rsp + frame.z_blk]

        // R = X ^ Y, Z = R (128 u64s)
        xor ecx, ecx
    .xr:
        mov rax, [rsi + rcx * 8]
        xor rax, [rdx + rcx * 8]
        mov [r13 + rcx * 8], rax
        mov [r14 + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .xr

        // Apply P to all 8 rows (stride = 16B)
        xor ecx, ecx
    .row_lp:
        mov eax, ecx
        shl eax, 7                  // row * 128 bytes
        lea rdi, [r14 + rax]
        mov esi, 16
        push rcx
        call argon2_p
        pop rcx
        add ecx, 1
        cmp ecx, 8
        jb .row_lp

        // Apply P to all 8 columns (stride = 128B)
        xor ecx, ecx
    .col_lp:
        mov eax, ecx
        shl eax, 4                  // col * 16 bytes
        lea rdi, [r14 + rax]
        mov esi, 128
        push rcx
        call argon2_p
        pop rcx
        add ecx, 1
        cmp ecx, 8
        jb .col_lp

        // dst[i] = (xor_flag ? dst[i] : 0) ^ Z[i] ^ R[i]
        xor ecx, ecx
        test r12d, r12d
        jnz .out_xor
    .out_st:
        mov rax, [r14 + rcx * 8]
        xor rax, [r13 + rcx * 8]
        mov [rbx + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .out_st
        jmp .done
    .out_xor:
        mov rax, [r14 + rcx * 8]
        xor rax, [r13 + rcx * 8]
        xor [rbx + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .out_xor
    .done:
    end
    ret

// argon2_hprime(rdi=u8* out, esi=out_len, rdx=const u8* in, ecx=in_len) -> rax=1/0
// RFC 9106 Section 3.3 variable-length hash H'(in, out_len).
align 16
argon2_hprime:
    frame save rbx, r12, r13, r14, r15, locals(ctx: b2b.Blake2bCtx, vbuf: u8[64], le_tau: u32, pad0: u32), align 16
        test esi, esi
        jz .fail
        mov rbx, rdi                // out cursor
        mov r12d, esi               // rem out_len
        mov r13, rdx                // in
        mov r14d, ecx               // in_len
        mov [rsp + frame.le_tau], esi

        cmp r12d, 64
        ja .long_h
        // Short H': BLAKE2b-tau(LE32(tau) || in)
        lea rdi, [rsp + frame.ctx]
        mov esi, r12d
        xor edx, edx
        xor ecx, ecx
        call b2b.blake2b_init
        test eax, eax
        jz .fail
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.le_tau]
        mov edx, 4
        call b2b.blake2b_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        mov edx, r14d
        call b2b.blake2b_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        call b2b.blake2b_final
        mov eax, 1
        jmp .done

    .long_h:
        // V_1 = BLAKE2b-64(LE32(tau) || in)
        lea rdi, [rsp + frame.ctx]
        mov esi, 64
        xor edx, edx
        xor ecx, ecx
        call b2b.blake2b_init
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.le_tau]
        mov edx, 4
        call b2b.blake2b_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        mov edx, r14d
        call b2b.blake2b_update
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.vbuf]
        call b2b.blake2b_final

        // Emit first 32 bytes of V_1
        xor ecx, ecx
    .cp1:
        mov rax, [rsp + frame.vbuf + rcx * 8]
        mov [rbx + rcx * 8], rax
        add ecx, 1
        cmp ecx, 4
        jb .cp1
        add rbx, 32
        sub r12d, 32

    .lp:
        cmp r12d, 64
        jbe .last_v
        lea rdi, [rsp + frame.vbuf]
        mov esi, 64
        lea rdx, [rsp + frame.vbuf]
        mov ecx, 64
        call b2b.blake2b_hash
        xor ecx, ecx
    .cp_m:
        mov rax, [rsp + frame.vbuf + rcx * 8]
        mov [rbx + rcx * 8], rax
        add ecx, 1
        cmp ecx, 4
        jb .cp_m
        add rbx, 32
        sub r12d, 32
        jmp .lp

    .last_v:
        lea rdi, [rsp + frame.vbuf]
        mov esi, 64
        mov rdx, rbx
        mov ecx, r12d
        call b2b.blake2b_hash
        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// argon2_hash(rdi=Argon2Params*, rsi=u8* work_mem, rdx=work_bytes) -> rax=1 ok / 0 err
// Full RFC 9106 Argon2id / Argon2i / Argon2d (v0x13) password hashing & KDF!
align 16
argon2_hash:
    frame save rbx, r12, r13, r14, r15, locals(ctx: b2b.Blake2bCtx, h0: u8[72], zero_blk: u64[128], inp_blk: u64[128], addr_blk: u64[128], par: u64, mem_b: u64, prev_p: u64, m_prime: u32, lane_len: u32, seg_len: u32, pass_i: u32, slice_i: u32, lane_i: u32, idx_i: u32, addr_ctr: u32, data_indep: u32, tmp32: u32), align 16
        test rdi, rdi
        jz .fail
        test rsi, rsi
        jz .fail
        mov [rsp + frame.par], rdi
        mov [rsp + frame.mem_b], rsi

        // Validate parameters: t>=1, p>=1, m>=8*p, out_len>=4, type<=2
        mov eax, [rdi + Argon2Params.t_cost]
        test eax, eax
        jz .fail
        mov ecx, [rdi + Argon2Params.lanes]
        test ecx, ecx
        jz .fail
        mov r8d, [rdi + Argon2Params.m_cost]
        lea r9d, [ecx * 8]
        cmp r8d, r9d
        jb .fail
        cmp dword [rdi + Argon2Params.out_len], 4
        jb .fail
        cmp dword [rdi + Argon2Params.type], 2
        ja .fail

        // seg_len = m_cost / (4 * lanes); lane_len = 4 * seg_len; m_prime = lane_len * lanes
        lea r9d, [ecx * 4]
        mov eax, r8d
        push rdx
        xor edx, edx
        div r9d                     // eax = seg_len
        pop rdx
        cmp eax, 2
        jb .fail
        mov [rsp + frame.seg_len], eax
        shl eax, 2
        mov [rsp + frame.lane_len], eax
        mov r9d, [rdi + Argon2Params.lanes]
        push rdx
        mul r9d                     // eax = m_prime
        pop rdx
        mov [rsp + frame.m_prime], eax

        // Verify caller work_bytes >= m_prime * 1024
        mov r8d, eax
        shl r8, 10
        cmp rdx, r8
        jb .fail

        // 1. Compute H_0 (64 bytes) via streaming BLAKE2b-64
        mov rbx, rdi                // Argon2Params*
        lea rdi, [rsp + frame.ctx]
        mov esi, 64
        xor edx, edx
        xor ecx, ecx
        call b2b.blake2b_init

        // Feed 6 u32 header words: lanes, out_len, m_cost, t_cost, version(0x13), type
        mov eax, [rbx + Argon2Params.lanes]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.out_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.m_cost]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.t_cost]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov dword [rsp + frame.tmp32], ARGON2_VERSION
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.type]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        // LE32(pwd_len) || pwd
        mov eax, [rbx + Argon2Params.pwd_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.pwd_len]
        test edx, edx
        jz .h0_salt
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.pwd]
        call b2b.blake2b_update

    .h0_salt:
        mov eax, [rbx + Argon2Params.salt_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.salt_len]
        test edx, edx
        jz .h0_sec
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.salt]
        call b2b.blake2b_update

    .h0_sec:
        mov eax, [rbx + Argon2Params.secret_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.secret_len]
        test edx, edx
        jz .h0_ad
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.secret]
        call b2b.blake2b_update

    .h0_ad:
        mov eax, [rbx + Argon2Params.ad_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.ad_len]
        test edx, edx
        jz .h0_fin
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.ad]
        call b2b.blake2b_update

    .h0_fin:
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.h0]
        call b2b.blake2b_final

        // 2. Fill initial blocks B[lane][0] and B[lane][1] for lane = 0..p-1
        xor r12d, r12d
    .init_lane:
        cmp r12d, [rbx + Argon2Params.lanes]
        jae .zero_tmp
        mov eax, r12d
        mov ecx, [rsp + frame.lane_len]
        mul ecx                     // eax = lane * lane_len
        shl rax, 10                 // * 1024 bytes
        add rax, [rsp + frame.mem_b]
        mov r13, rax                // &B[lane][0]

        mov dword [rsp + frame.h0 + 64], 0
        mov [rsp + frame.h0 + 68], r12d
        mov rdi, r13
        mov esi, 1024
        lea rdx, [rsp + frame.h0]
        mov ecx, 72
        call argon2_hprime

        mov dword [rsp + frame.h0 + 64], 1
        mov [rsp + frame.h0 + 68], r12d
        lea rdi, [r13 + 1024]
        mov esi, 1024
        lea rdx, [rsp + frame.h0]
        mov ecx, 72
        call argon2_hprime

        add r12d, 1
        jmp .init_lane

    .zero_tmp:
        // Zero zero_blk[128] once for Argon2i/id address block generation
        xor eax, eax
        xor ecx, ecx
    .zb_lp:
        mov [rsp + frame.zero_blk + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .zb_lp

        // 3. Main RFC 9106 Segment Loop: pass=0..t-1, slice=0..3, lane=0..p-1
        mov dword [rsp + frame.pass_i], 0
    .pass_lp:
        mov eax, [rsp + frame.pass_i]
        cmp eax, [rbx + Argon2Params.t_cost]
        jae .finalize
        mov dword [rsp + frame.slice_i], 0
    .slice_lp:
        cmp dword [rsp + frame.slice_i], 4
        jae .pass_nx
        mov dword [rsp + frame.lane_i], 0
    .lane_lp:
        mov eax, [rsp + frame.lane_i]
        cmp eax, [rbx + Argon2Params.lanes]
        jae .slice_nx

        // Determine data_indep: 1 if Argon2i, OR (Argon2id && pass==0 && slice<2)
        xor eax, eax
        mov ecx, [rbx + Argon2Params.type]
        cmp ecx, ARGON2_I
        je .set_di1
        cmp ecx, ARGON2_ID
        jne .set_di
        cmp dword [rsp + frame.pass_i], 0
        jne .set_di
        cmp dword [rsp + frame.slice_i], 2
        jae .set_di
    .set_di1:
        mov eax, 1
    .set_di:
        mov [rsp + frame.data_indep], eax
        mov dword [rsp + frame.addr_ctr], 0

        // Starting index inside slice: 2 if pass==0 && slice==0, else 0
        xor eax, eax
        cmp dword [rsp + frame.pass_i], 0
        jne .idx_go
        cmp dword [rsp + frame.slice_i], 0
        jne .idx_go
        mov eax, 2
    .idx_go:
        mov [rsp + frame.idx_i], eax

        // If data_indep, prepare inp_blk header [pass, lane, slice, m', t, type]
        cmp dword [rsp + frame.data_indep], 0
        je .idx_lp
        xor eax, eax
        xor ecx, ecx
    .zi_lp:
        mov [rsp + frame.inp_blk + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .zi_lp
        mov eax, [rsp + frame.pass_i]
        mov [rsp + frame.inp_blk + 0], rax
        mov eax, [rsp + frame.lane_i]
        mov [rsp + frame.inp_blk + 8], rax
        mov eax, [rsp + frame.slice_i]
        mov [rsp + frame.inp_blk + 16], rax
        mov eax, [rsp + frame.m_prime]
        mov [rsp + frame.inp_blk + 24], rax
        mov eax, [rbx + Argon2Params.t_cost]
        mov [rsp + frame.inp_blk + 32], rax
        mov eax, [rbx + Argon2Params.type]
        mov [rsp + frame.inp_blk + 40], rax

        // Generate first address block if pass==0 && slice==0 (since idx starts at 2, skipping idx%128==0!)
        cmp dword [rsp + frame.pass_i], 0
        jne .idx_lp
        cmp dword [rsp + frame.slice_i], 0
        jne .idx_lp
        mov dword [rsp + frame.addr_ctr], 1
        mov qword [rsp + frame.inp_blk + 48], 1
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.inp_blk]
        xor ecx, ecx
        call argon2_compress
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.addr_blk]
        xor ecx, ecx
        call argon2_compress

    .idx_lp:
        mov r12d, [rsp + frame.idx_i]
        cmp r12d, [rsp + frame.seg_len]
        jae .lane_nx

        // cur_off = slice * seg_len + idx; prev_off = (cur_off == 0) ? (lane_len - 1) : (cur_off - 1)
        mov eax, [rsp + frame.slice_i]
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        add eax, r12d
        mov r13d, eax               // cur_off
        lea r14d, [eax - 1]
        test eax, eax
        jnz .prev_ok
        mov r14d, [rsp + frame.lane_len]
        sub r14d, 1
    .prev_ok:
        // Compute &B[lane][cur_off] in r15 and &B[lane][prev_off] in rax -> save in r15/r10
        mov eax, [rsp + frame.lane_i]
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        mov ecx, eax                // lane_base_blk
        add eax, r13d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov r15, rax                // &B[lane][cur_off]

        add ecx, r14d
        shl rcx, 10
        add rcx, [rsp + frame.mem_b]
        mov [rsp + frame.prev_p], rcx

        // Obtain pseudo-random (J1=r8d, J2=r9d)
        cmp dword [rsp + frame.data_indep], 0
        je .get_dd
        mov eax, r12d
        and eax, 127
        jnz .read_addr
        // Generate next address block
        add dword [rsp + frame.addr_ctr], 1
        mov eax, [rsp + frame.addr_ctr]
        mov [rsp + frame.inp_blk + 48], rax
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.inp_blk]
        xor ecx, ecx
        call argon2_compress
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.addr_blk]
        xor ecx, ecx
        call argon2_compress
    .read_addr:
        mov eax, r12d
        and eax, 127
        mov rax, [rsp + frame.addr_blk + rax * 8]
        jmp .split_j
    .get_dd:
        mov rax, [rsp + frame.prev_p]
        mov rax, [rax]
    .split_j:
        mov r8d, eax                // J1 = lo32
        shr rax, 32
        mov r9d, eax                // J2 = hi32

        // ref_lane = (pass==0 && slice==0) ? lane : (J2 % lanes)
        cmp dword [rsp + frame.pass_i], 0
        jne .mod_lane
        cmp dword [rsp + frame.slice_i], 0
        jne .mod_lane
        mov r10d, [rsp + frame.lane_i]
        jmp .calc_ref
    .mod_lane:
        mov eax, r9d
        xor edx, edx
        mov ecx, [rbx + Argon2Params.lanes]
        div ecx
        mov r10d, edx               // ref_lane

    .calc_ref:
        // Compute reference area size W (ecx) & start_pos (r11d) per RFC 9106 Section 3.4.2
        cmp dword [rsp + frame.pass_i], 0
        jne .ref_p1
        xor r11d, r11d              // start_pos = 0
        mov eax, [rsp + frame.slice_i]
        mov ecx, [rsp + frame.seg_len]
        mul ecx                     // eax = slice * seg_len
        cmp r10d, [rsp + frame.lane_i]
        jne .ref_p0_diff
        lea ecx, [eax + r12d - 1]   // W = slice*sl + idx - 1
        jmp .map_z
    .ref_p0_diff:
        mov ecx, eax
        test r12d, r12d
        jnz .map_z
        sub ecx, 1                  // W = slice*sl - (idx==0 ? 1 : 0)
        jmp .map_z
    .ref_p1:
        // start_pos = (slice == 3) ? 0 : (slice + 1) * seg_len
        xor r11d, r11d
        mov eax, [rsp + frame.slice_i]
        cmp eax, 3
        je .sp1_ok
        add eax, 1
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        mov r11d, eax
    .sp1_ok:
        mov ecx, [rsp + frame.lane_len]
        sub ecx, [rsp + frame.seg_len]
        cmp r10d, [rsp + frame.lane_i]
        jne .ref_p1_diff
        lea ecx, [ecx + r12d - 1]   // W = q - sl + idx - 1
        jmp .map_z
    .ref_p1_diff:
        test r12d, r12d
        jnz .map_z
        sub ecx, 1                  // W = q - sl - (idx==0 ? 1 : 0)

    .map_z:
        // x = (J1 * J1) >> 32; y = (W * x) >> 32; z = W - 1 - y; ref_idx = (start_pos + z) % q
        mov eax, r8d
        mul rax                     // rax = J1^2 (64-bit)
        shr rax, 32
        mov edx, ecx                // W
        mul rdx
        shr rax, 32                 // y
        sub ecx, 1
        sub ecx, eax                // z = W - 1 - y
        lea eax, [r11d + ecx]       // start_pos + z
        xor edx, edx
        mov ecx, [rsp + frame.lane_len]
        div ecx                     // edx = ref_index
        mov r8d, edx                // save ref_index (mul ecx clobbers edx!)

        // &B[ref_lane][ref_index] -> rdx
        mov eax, r10d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        add eax, r8d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov rdx, rax                // y_blk = &B[ref_lane][ref_index]

        mov rsi, [rsp + frame.prev_p] // x_blk = &B[lane][prev_off]
        mov rdi, r15                // dst   = &B[lane][cur_off]
        xor ecx, ecx
        cmp dword [rsp + frame.pass_i], 0
        setnz cl                    // XOR into dst for pass > 0 (v0x13!)
        call argon2_compress

        add dword [rsp + frame.idx_i], 1
        jmp .idx_lp

    .lane_nx:
        add dword [rsp + frame.lane_i], 1
        jmp .lane_lp
    .slice_nx:
        add dword [rsp + frame.slice_i], 1
        jmp .slice_lp
    .pass_nx:
        add dword [rsp + frame.pass_i], 1
        jmp .pass_lp

    .finalize:
        // 4. C = B[0][q-1] ^ B[1][q-1] ^ ... ^ B[p-1][q-1] into addr_blk
        mov ecx, [rsp + frame.lane_len]
        sub ecx, 1
        mov r12d, ecx               // q - 1
        // Copy B[0][q-1] into addr_blk
        mov eax, r12d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        xor ecx, ecx
    .cp_c:
        mov rdx, [rax + rcx * 8]
        mov [rsp + frame.addr_blk + rcx * 8], rdx
        add ecx, 1
        cmp ecx, 128
        jb .cp_c

        mov r13d, 1                 // lane = 1..p-1
    .xor_lanes:
        cmp r13d, [rbx + Argon2Params.lanes]
        jae .tag_out
        mov eax, r13d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        add eax, r12d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        xor ecx, ecx
    .xl_lp:
        mov rdx, [rax + rcx * 8]
        xor [rsp + frame.addr_blk + rcx * 8], rdx
        add ecx, 1
        cmp ecx, 128
        jb .xl_lp
        add r13d, 1
        jmp .xor_lanes

    .tag_out:
        // Tag = H'(C, out_len)
        mov rdi, [rbx + Argon2Params.out]
        mov esi, [rbx + Argon2Params.out_len]
        lea rdx, [rsp + frame.addr_blk]
        mov ecx, 1024
        call argon2_hprime
        jmp .done

    .fail:
        xor eax, eax
    .done:
    end
    ret

end

// AVX2 4-lane u64 SIMD region for Argon2d/2i/2id (explicitly gate via std/simd/cpu.asm::has_avx2).
// Runs all 4 G_B quarter-rounds in parallel using vpmuludq, vpaddq, vpxor, vpshufb (ror 32/24/16), and vpermq.
region text_avx2, align=32, requires=avx2

align 32
a2_shuf_r32:
    byte 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11, 4,5,6,7,0,1,2,3, 12,13,14,15,8,9,10,11
a2_shuf_r24:
    byte 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10, 3,4,5,6,7,0,1,2, 11,12,13,14,15,8,9,10
a2_shuf_r16:
    byte 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9, 2,3,4,5,6,7,0,1, 10,11,12,13,14,15,8,9

// argon2_p_avx2(ymm0..ymm3 = 4x4 u64 matrix, ymm12..ymm14 = ror32/24/16 masks) -> ymm0..ymm3
align 16
argon2_p_avx2:
    // Column G_B step: (0,4,8,12), (1,5,9,13), (2,6,10,14), (3,7,11,15)
    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13

    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm5, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm5

    // Diagonalize rows 1..3
    vpermq ymm1, ymm1, 0x39
    vpermq ymm2, ymm2, 0x4e
    vpermq ymm3, ymm3, 0x93

    // Diagonal G_B step: (0,5,10,15), (1,6,11,12), (2,7,8,13), (3,4,9,14)
    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm12

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpshufb ymm1, ymm1, ymm13

    vpmuludq ymm4, ymm0, ymm1
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm0, ymm0, ymm1
    vpaddq ymm0, ymm0, ymm4
    vpxor ymm3, ymm3, ymm0
    vpshufb ymm3, ymm3, ymm14

    vpmuludq ymm4, ymm2, ymm3
    vpaddq ymm4, ymm4, ymm4
    vpaddq ymm2, ymm2, ymm3
    vpaddq ymm2, ymm2, ymm4
    vpxor ymm1, ymm1, ymm2
    vpaddq ymm5, ymm1, ymm1
    vpsrlq ymm1, ymm1, 63
    vpxor ymm1, ymm1, ymm5

    // Undiagonalize rows 1..3
    vpermq ymm1, ymm1, 0x93
    vpermq ymm2, ymm2, 0x4e
    vpermq ymm3, ymm3, 0x39
    ret

// argon2_compress_avx2(rdi=dst, rsi=x_blk, rdx=y_blk, ecx=xor_into_dst)
align 16
argon2_compress_avx2:
    frame locals(r_blk: u64[128], z_blk: u64[128]), align 16
        lea r8, [rsp + frame.r_blk]
        lea r9, [rsp + frame.z_blk]

        // 1. R = X ^ Y, Z = R (1024B = 32 x 32B AVX2)
        xor eax, eax
    .xr:
        vmovdqu ymm0, ymmword [rsi + rax]
        vpxor ymm0, ymm0, ymmword [rdx + rax]
        vmovdqu ymmword [r8 + rax], ymm0
        vmovdqu ymmword [r9 + rax], ymm0
        add eax, 32
        cmp eax, 1024
        jb .xr

        vmovdqa ymm12, ymmword [rel a2_shuf_r32]
        vmovdqa ymm13, ymmword [rel a2_shuf_r24]
        vmovdqa ymm14, ymmword [rel a2_shuf_r16]

        // 2. Apply P to all 8 rows (contiguous 128B each!)
        xor eax, eax
    .row_lp:
        lea r10, [r9 + rax]
        vmovdqu ymm0, ymmword [r10 + 0]
        vmovdqu ymm1, ymmword [r10 + 32]
        vmovdqu ymm2, ymmword [r10 + 64]
        vmovdqu ymm3, ymmword [r10 + 96]
        call argon2_p_avx2
        vmovdqu ymmword [r10 + 0], ymm0
        vmovdqu ymmword [r10 + 32], ymm1
        vmovdqu ymmword [r10 + 64], ymm2
        vmovdqu ymmword [r10 + 96], ymm3
        add eax, 128
        cmp eax, 1024
        jb .row_lp

        // 3. Apply P to all 8 columns (8 pairs at stride 128B -> 8x 16B xmm loads!)
        xor eax, eax
    .col_lp:
        lea r10, [r9 + rax]
        vmovdqu xmm0, oword [r10 + 0]
        vinserti128 ymm0, ymm0, oword [r10 + 128], 1
        vmovdqu xmm1, oword [r10 + 256]
        vinserti128 ymm1, ymm1, oword [r10 + 384], 1
        vmovdqu xmm2, oword [r10 + 512]
        vinserti128 ymm2, ymm2, oword [r10 + 640], 1
        vmovdqu xmm3, oword [r10 + 768]
        vinserti128 ymm3, ymm3, oword [r10 + 896], 1
        call argon2_p_avx2
        vmovdqu oword [r10 + 0], xmm0
        vextracti128 oword [r10 + 128], ymm0, 1
        vmovdqu oword [r10 + 256], xmm1
        vextracti128 oword [r10 + 384], ymm1, 1
        vmovdqu oword [r10 + 512], xmm2
        vextracti128 oword [r10 + 640], ymm2, 1
        vmovdqu oword [r10 + 768], xmm3
        vextracti128 oword [r10 + 896], ymm3, 1
        add eax, 16
        cmp eax, 128
        jb .col_lp

        // 4. dst = (xor_flag ? dst : 0) ^ Z ^ R (32B AVX2)
        xor eax, eax
        test ecx, ecx
        jnz .out_xor
    .out_st:
        vmovdqu ymm0, ymmword [r9 + rax]
        vpxor ymm0, ymm0, ymmword [r8 + rax]
        vmovdqu ymmword [rdi + rax], ymm0
        add eax, 32
        cmp eax, 1024
        jb .out_st
        jmp .done
    .out_xor:
        vmovdqu ymm0, ymmword [r9 + rax]
        vpxor ymm0, ymm0, ymmword [r8 + rax]
        vpxor ymm0, ymm0, ymmword [rdi + rax]
        vmovdqu ymmword [rdi + rax], ymm0
        add eax, 32
        cmp eax, 1024
        jb .out_xor
    .done:
        vzeroupper
    end
    ret

// argon2_hash_avx2(rdi=Argon2Params*, rsi=u8* work_mem, rdx=work_bytes) -> rax=1 ok / 0 err
align 16
argon2_hash_avx2:
    frame save rbx, r12, r13, r14, r15, locals(ctx: b2b.Blake2bCtx, h0: u8[72], zero_blk: u64[128], inp_blk: u64[128], addr_blk: u64[128], par: u64, mem_b: u64, prev_p: u64, m_prime: u32, lane_len: u32, seg_len: u32, pass_i: u32, slice_i: u32, lane_i: u32, idx_i: u32, addr_ctr: u32, data_indep: u32, tmp32: u32), align 16
        test rdi, rdi
        jz .fail
        test rsi, rsi
        jz .fail
        mov [rsp + frame.par], rdi
        mov [rsp + frame.mem_b], rsi

        mov eax, [rdi + Argon2Params.t_cost]
        test eax, eax
        jz .fail
        mov ecx, [rdi + Argon2Params.lanes]
        test ecx, ecx
        jz .fail
        mov r8d, [rdi + Argon2Params.m_cost]
        lea r9d, [ecx * 8]
        cmp r8d, r9d
        jb .fail
        cmp dword [rdi + Argon2Params.out_len], 4
        jb .fail
        cmp dword [rdi + Argon2Params.type], 2
        ja .fail

        lea r9d, [ecx * 4]
        mov eax, r8d
        push rdx
        xor edx, edx
        div r9d
        pop rdx
        cmp eax, 2
        jb .fail
        mov [rsp + frame.seg_len], eax
        shl eax, 2
        mov [rsp + frame.lane_len], eax
        mov r9d, [rdi + Argon2Params.lanes]
        push rdx
        mul r9d
        pop rdx
        mov [rsp + frame.m_prime], eax

        mov r8d, eax
        shl r8, 10
        cmp rdx, r8
        jb .fail

        mov rbx, rdi
        lea rdi, [rsp + frame.ctx]
        mov esi, 64
        xor edx, edx
        xor ecx, ecx
        call b2b.blake2b_init

        mov eax, [rbx + Argon2Params.lanes]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.out_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.m_cost]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.t_cost]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov dword [rsp + frame.tmp32], ARGON2_VERSION
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.type]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update

        mov eax, [rbx + Argon2Params.pwd_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.pwd_len]
        test edx, edx
        jz .h0_salt
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.pwd]
        call b2b.blake2b_update

    .h0_salt:
        mov eax, [rbx + Argon2Params.salt_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.salt_len]
        test edx, edx
        jz .h0_sec
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.salt]
        call b2b.blake2b_update

    .h0_sec:
        mov eax, [rbx + Argon2Params.secret_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.secret_len]
        test edx, edx
        jz .h0_ad
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.secret]
        call b2b.blake2b_update

    .h0_ad:
        mov eax, [rbx + Argon2Params.ad_len]
        mov [rsp + frame.tmp32], eax
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.tmp32]
        mov edx, 4
        call b2b.blake2b_update
        mov edx, [rbx + Argon2Params.ad_len]
        test edx, edx
        jz .h0_fin
        lea rdi, [rsp + frame.ctx]
        mov rsi, [rbx + Argon2Params.ad]
        call b2b.blake2b_update

    .h0_fin:
        lea rdi, [rsp + frame.ctx]
        lea rsi, [rsp + frame.h0]
        call b2b.blake2b_final

        xor r12d, r12d
    .init_lane:
        cmp r12d, [rbx + Argon2Params.lanes]
        jae .zero_tmp
        mov eax, r12d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov r13, rax

        mov dword [rsp + frame.h0 + 64], 0
        mov [rsp + frame.h0 + 68], r12d
        mov rdi, r13
        mov esi, 1024
        lea rdx, [rsp + frame.h0]
        mov ecx, 72
        call argon2_hprime

        mov dword [rsp + frame.h0 + 64], 1
        mov [rsp + frame.h0 + 68], r12d
        lea rdi, [r13 + 1024]
        mov esi, 1024
        lea rdx, [rsp + frame.h0]
        mov ecx, 72
        call argon2_hprime

        add r12d, 1
        jmp .init_lane

    .zero_tmp:
        xor eax, eax
        xor ecx, ecx
    .zb_lp:
        mov [rsp + frame.zero_blk + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .zb_lp

        mov dword [rsp + frame.pass_i], 0
    .pass_lp:
        mov eax, [rsp + frame.pass_i]
        cmp eax, [rbx + Argon2Params.t_cost]
        jae .finalize
        mov dword [rsp + frame.slice_i], 0
    .slice_lp:
        cmp dword [rsp + frame.slice_i], 4
        jae .pass_nx
        mov dword [rsp + frame.lane_i], 0
    .lane_lp:
        mov eax, [rsp + frame.lane_i]
        cmp eax, [rbx + Argon2Params.lanes]
        jae .slice_nx

        xor eax, eax
        mov ecx, [rbx + Argon2Params.type]
        cmp ecx, ARGON2_I
        je .set_di1
        cmp ecx, ARGON2_ID
        jne .set_di
        cmp dword [rsp + frame.pass_i], 0
        jne .set_di
        cmp dword [rsp + frame.slice_i], 2
        jae .set_di
    .set_di1:
        mov eax, 1
    .set_di:
        mov [rsp + frame.data_indep], eax
        mov dword [rsp + frame.addr_ctr], 0

        xor eax, eax
        cmp dword [rsp + frame.pass_i], 0
        jne .idx_go
        cmp dword [rsp + frame.slice_i], 0
        jne .idx_go
        mov eax, 2
    .idx_go:
        mov [rsp + frame.idx_i], eax

        cmp dword [rsp + frame.data_indep], 0
        je .idx_lp
        xor eax, eax
        xor ecx, ecx
    .zi_lp:
        mov [rsp + frame.inp_blk + rcx * 8], rax
        add ecx, 1
        cmp ecx, 128
        jb .zi_lp
        mov eax, [rsp + frame.pass_i]
        mov [rsp + frame.inp_blk + 0], rax
        mov eax, [rsp + frame.lane_i]
        mov [rsp + frame.inp_blk + 8], rax
        mov eax, [rsp + frame.slice_i]
        mov [rsp + frame.inp_blk + 16], rax
        mov eax, [rsp + frame.m_prime]
        mov [rsp + frame.inp_blk + 24], rax
        mov eax, [rbx + Argon2Params.t_cost]
        mov [rsp + frame.inp_blk + 32], rax
        mov eax, [rbx + Argon2Params.type]
        mov [rsp + frame.inp_blk + 40], rax

        cmp dword [rsp + frame.pass_i], 0
        jne .idx_lp
        cmp dword [rsp + frame.slice_i], 0
        jne .idx_lp
        mov dword [rsp + frame.addr_ctr], 1
        mov qword [rsp + frame.inp_blk + 48], 1
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.inp_blk]
        xor ecx, ecx
        call argon2_compress_avx2
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.addr_blk]
        xor ecx, ecx
        call argon2_compress_avx2

    .idx_lp:
        mov r12d, [rsp + frame.idx_i]
        cmp r12d, [rsp + frame.seg_len]
        jae .lane_nx

        mov eax, [rsp + frame.slice_i]
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        add eax, r12d
        mov r13d, eax
        lea r14d, [eax - 1]
        test eax, eax
        jnz .prev_ok
        mov r14d, [rsp + frame.lane_len]
        sub r14d, 1
    .prev_ok:
        mov eax, [rsp + frame.lane_i]
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        mov ecx, eax
        add eax, r13d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov r15, rax

        add ecx, r14d
        shl rcx, 10
        add rcx, [rsp + frame.mem_b]
        mov [rsp + frame.prev_p], rcx

        cmp dword [rsp + frame.data_indep], 0
        je .get_dd
        mov eax, r12d
        and eax, 127
        jnz .read_addr
        add dword [rsp + frame.addr_ctr], 1
        mov eax, [rsp + frame.addr_ctr]
        mov [rsp + frame.inp_blk + 48], rax
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.inp_blk]
        xor ecx, ecx
        call argon2_compress_avx2
        lea rdi, [rsp + frame.addr_blk]
        lea rsi, [rsp + frame.zero_blk]
        lea rdx, [rsp + frame.addr_blk]
        xor ecx, ecx
        call argon2_compress_avx2
    .read_addr:
        mov eax, r12d
        and eax, 127
        mov rax, [rsp + frame.addr_blk + rax * 8]
        jmp .split_j
    .get_dd:
        mov rax, [rsp + frame.prev_p]
        mov rax, [rax]
    .split_j:
        mov r8d, eax
        shr rax, 32
        mov r9d, eax

        cmp dword [rsp + frame.pass_i], 0
        jne .mod_lane
        cmp dword [rsp + frame.slice_i], 0
        jne .mod_lane
        mov r10d, [rsp + frame.lane_i]
        jmp .calc_ref
    .mod_lane:
        mov eax, r9d
        xor edx, edx
        mov ecx, [rbx + Argon2Params.lanes]
        div ecx
        mov r10d, edx

    .calc_ref:
        cmp dword [rsp + frame.pass_i], 0
        jne .ref_p1
        xor r11d, r11d
        mov eax, [rsp + frame.slice_i]
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        cmp r10d, [rsp + frame.lane_i]
        jne .ref_p0_diff
        lea ecx, [eax + r12d - 1]
        jmp .map_z
    .ref_p0_diff:
        mov ecx, eax
        test r12d, r12d
        jnz .map_z
        sub ecx, 1
        jmp .map_z
    .ref_p1:
        xor r11d, r11d
        mov eax, [rsp + frame.slice_i]
        cmp eax, 3
        je .sp1_ok
        add eax, 1
        mov ecx, [rsp + frame.seg_len]
        mul ecx
        mov r11d, eax
    .sp1_ok:
        mov ecx, [rsp + frame.lane_len]
        sub ecx, [rsp + frame.seg_len]
        cmp r10d, [rsp + frame.lane_i]
        jne .ref_p1_diff
        lea ecx, [ecx + r12d - 1]
        jmp .map_z
    .ref_p1_diff:
        test r12d, r12d
        jnz .map_z
        sub ecx, 1

    .map_z:
        mov eax, r8d
        mul rax
        shr rax, 32
        mov edx, ecx
        mul rdx
        shr rax, 32
        sub ecx, 1
        sub ecx, eax
        lea eax, [r11d + ecx]
        xor edx, edx
        mov ecx, [rsp + frame.lane_len]
        div ecx
        mov r8d, edx

        mov eax, r10d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        add eax, r8d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        mov rdx, rax

        mov rsi, [rsp + frame.prev_p]
        mov rdi, r15
        xor ecx, ecx
        cmp dword [rsp + frame.pass_i], 0
        setnz cl
        call argon2_compress_avx2

        add dword [rsp + frame.idx_i], 1
        jmp .idx_lp

    .lane_nx:
        add dword [rsp + frame.lane_i], 1
        jmp .lane_lp
    .slice_nx:
        add dword [rsp + frame.slice_i], 1
        jmp .slice_lp
    .pass_nx:
        add dword [rsp + frame.pass_i], 1
        jmp .pass_lp

    .finalize:
        mov ecx, [rsp + frame.lane_len]
        sub ecx, 1
        mov r12d, ecx
        mov eax, r12d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        xor ecx, ecx
    .cp_c:
        mov rdx, [rax + rcx * 8]
        mov [rsp + frame.addr_blk + rcx * 8], rdx
        add ecx, 1
        cmp ecx, 128
        jb .cp_c

        mov r13d, 1
    .xor_lanes:
        cmp r13d, [rbx + Argon2Params.lanes]
        jae .tag_out
        mov eax, r13d
        mov ecx, [rsp + frame.lane_len]
        mul ecx
        add eax, r12d
        shl rax, 10
        add rax, [rsp + frame.mem_b]
        xor ecx, ecx
    .xl_lp:
        mov rdx, [rax + rcx * 8]
        xor [rsp + frame.addr_blk + rcx * 8], rdx
        add ecx, 1
        cmp ecx, 128
        jb .xl_lp
        add r13d, 1
        jmp .xor_lanes

    .tag_out:
        mov rdi, [rbx + Argon2Params.out]
        mov esi, [rbx + Argon2Params.out_len]
        lea rdx, [rsp + frame.addr_blk]
        mov ecx, 1024
        call argon2_hprime
        jmp .done

    .fail:
        xor eax, eax
    .done:
    end
    ret

end
end

// ============================================================================
// AArch64 Implementation (AAPCS64, preserves x18)
// ============================================================================
if_arch aarch64

import "blake2b.asm" as b2b

contract argon2_gb
    inputs    x0, x1, x2, x3
    outputs   none
    clobbers  x4..x9
    stack_max 0
    stack_net 0
end

contract argon2_p
    inputs    x0, x1
    outputs   none
    clobbers  x0..x17, x30
    stack_max 64
    stack_net 0
end

contract argon2_compress
    inputs    x0, x1, x2, x3
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 2240
    stack_net 0
end

contract argon2_hprime
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, x30, flags
    stack_max 1088
    stack_net 0
end

contract argon2_hash
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x17, x30, flags
    stack_max 6144
    stack_net 0
end

region text, align=16

// argon2_gb(x0=&a, x1=&b, x2=&c, x3=&d)
align 4
argon2_gb:
    ldr x4, [x0]                // a
    ldr x5, [x1]                // b
    ldr x6, [x2]                // c
    ldr x7, [x3]                // d

    mov w8, w4
    mov w9, w5
    mul x8, x8, x9
    add x4, x4, x5
    add x4, x4, x8, lsl 1
    eor x7, x7, x4
    ror x7, x7, 32

    mov w8, w6
    mov w9, w7
    mul x8, x8, x9
    add x6, x6, x7
    add x6, x6, x8, lsl 1
    eor x5, x5, x6
    ror x5, x5, 24

    mov w8, w4
    mov w9, w5
    mul x8, x8, x9
    add x4, x4, x5
    add x4, x4, x8, lsl 1
    eor x7, x7, x4
    ror x7, x7, 16

    mov w8, w6
    mov w9, w7
    mul x8, x8, x9
    add x6, x6, x7
    add x6, x6, x8, lsl 1
    eor x5, x5, x6
    ror x5, x5, 63

    str x4, [x0]
    str x5, [x1]
    str x6, [x2]
    str x7, [x3]
    ret

// argon2_p(x0=base, x1=stride)
align 4
argon2_p:
    frame save x19..x23, x30, align 16
        mov x19, x0                 // p0
        mov x20, x1                 // stride
        add x21, x19, x20, lsl 1    // p2
        add x22, x21, x20, lsl 1    // p4
        add x23, x22, x20, lsl 1    // p6

        mov x0, x19
        mov x1, x21
        mov x2, x22
        mov x3, x23
        bl argon2_gb

        add x0, x19, 8
        add x1, x21, 8
        add x2, x22, 8
        add x3, x23, 8
        bl argon2_gb

        add x0, x19, x20
        add x1, x21, x20
        add x2, x22, x20
        add x3, x23, x20
        bl argon2_gb

        add x0, x19, x20
        add x0, x0, 8
        add x1, x21, x20
        add x1, x1, 8
        add x2, x22, x20
        add x2, x2, 8
        add x3, x23, x20
        add x3, x3, 8
        bl argon2_gb

        // Diagonals
        mov x0, x19
        add x1, x21, 8
        add x2, x22, x20
        add x3, x23, x20
        add x3, x3, 8
        bl argon2_gb

        add x0, x19, 8
        add x1, x21, x20
        add x2, x22, x20
        add x2, x2, 8
        mov x3, x23
        bl argon2_gb

        add x0, x19, x20
        add x1, x21, x20
        add x1, x1, 8
        mov x2, x22
        add x3, x23, 8
        bl argon2_gb

        add x0, x19, x20
        add x0, x0, 8
        mov x1, x21
        add x2, x22, 8
        add x3, x23, x20
        bl argon2_gb
    end
    ret

// argon2_compress(x0=dst, x1=x_blk, x2=y_blk, w3=xor_flag)
align 4
argon2_compress:
    frame save x19..x23, x30, locals(r_blk: u64[128], z_blk: u64[128]), align 16
        mov x19, x0
        mov w20, w3
        add x21, sp, frame.r_blk
        add x22, sp, frame.z_blk

        mov x4, 0
    .xr:
        ldr x5, [x1, x4, lsl 3]
        ldr x6, [x2, x4, lsl 3]
        eor x5, x5, x6
        str x5, [x21, x4, lsl 3]
        str x5, [x22, x4, lsl 3]
        add x4, x4, 1
        cmp x4, 128
        b.lo .xr

        mov x23, 0
    .rlp:
        add x0, x22, x23, lsl 7
        mov x1, 16
        bl argon2_p
        add x23, x23, 1
        cmp x23, 8
        b.lo .rlp

        mov x23, 0
    .clp:
        add x0, x22, x23, lsl 4
        mov x1, 128
        bl argon2_p
        add x23, x23, 1
        cmp x23, 8
        b.lo .clp

        mov x4, 0
        cbnz w20, .ox
    .os:
        ldr x5, [x22, x4, lsl 3]
        ldr x6, [x21, x4, lsl 3]
        eor x5, x5, x6
        str x5, [x19, x4, lsl 3]
        add x4, x4, 1
        cmp x4, 128
        b.lo .os
        b .done
    .ox:
        ldr x5, [x22, x4, lsl 3]
        ldr x6, [x21, x4, lsl 3]
        ldr x7, [x19, x4, lsl 3]
        eor x5, x5, x6
        eor x7, x7, x5
        str x7, [x19, x4, lsl 3]
        add x4, x4, 1
        cmp x4, 128
        b.lo .ox
    .done:
    end
    ret

// argon2_hprime(x0=out, w1=out_len, x2=in, w3=in_len) -> x0=1/0
align 4
argon2_hprime:
    frame save x19..x22, x30, locals(ctx: b2b.Blake2bCtx, vbuf: u8[64], le_tau: u32, pad0: u32), align 16
        cbz w1, .fail
        mov x19, x0
        mov w20, w1
        mov x21, x2
        mov w22, w3
        str w1, [sp, frame.le_tau]

        cmp w20, 64
        b.hi .lh
        add x0, sp, frame.ctx
        mov w1, w20
        mov x2, 0
        mov w3, 0
        bl b2b.blake2b_init
        cbz x0, .fail
        add x0, sp, frame.ctx
        add x1, sp, frame.le_tau
        mov x2, 4
        bl b2b.blake2b_update
        add x0, sp, frame.ctx
        mov x1, x21
        mov x2, x22
        bl b2b.blake2b_update
        add x0, sp, frame.ctx
        mov x1, x19
        bl b2b.blake2b_final
        mov x0, 1
        b .done

    .lh:
        add x0, sp, frame.ctx
        mov w1, 64
        mov x2, 0
        mov w3, 0
        bl b2b.blake2b_init
        add x0, sp, frame.ctx
        add x1, sp, frame.le_tau
        mov x2, 4
        bl b2b.blake2b_update
        add x0, sp, frame.ctx
        mov x1, x21
        mov x2, x22
        bl b2b.blake2b_update
        add x0, sp, frame.ctx
        add x1, sp, frame.vbuf
        bl b2b.blake2b_final

        add x4, sp, frame.vbuf
        ldp x5, x6, [x4, 0]
        stp x5, x6, [x19, 0]
        ldp x5, x6, [x4, 16]
        stp x5, x6, [x19, 16]
        add x19, x19, 32
        sub w20, w20, 32

    .lp:
        cmp w20, 64
        b.ls .lv
        add x0, sp, frame.vbuf
        mov x1, 64
        add x2, sp, frame.vbuf
        mov w3, 64
        bl b2b.blake2b_hash
        add x4, sp, frame.vbuf
        ldp x5, x6, [x4, 0]
        stp x5, x6, [x19, 0]
        ldp x5, x6, [x4, 16]
        stp x5, x6, [x19, 16]
        add x19, x19, 32
        sub w20, w20, 32
        b .lp

    .lv:
        add x0, sp, frame.vbuf
        mov x1, 64
        mov x2, x19
        mov w3, w20
        bl b2b.blake2b_hash
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// argon2_hash(x0=Argon2Params*, x1=work_mem, x2=work_bytes) -> x0=1/0
align 4
argon2_hash:
    frame save x19..x28, x30, locals(ctx: b2b.Blake2bCtx, h0: u8[72], zero_blk: u64[128], inp_blk: u64[128], addr_blk: u64[128], tmp32: u32, m_prime: u32, lane_len: u32, seg_len: u32, pass_i: u32, slice_i: u32, lane_i: u32, idx_i: u32, addr_ctr: u32, data_indep: u32, pad0: u32), align 16
        cbz x0, .fail
        cbz x1, .fail
        mov x19, x0                 // params
        mov x20, x1                 // work_mem

        ldr w4, [x19, Argon2Params.t_cost]
        cbz w4, .fail
        ldr w5, [x19, Argon2Params.lanes]
        cbz w5, .fail
        ldr w6, [x19, Argon2Params.m_cost]
        cmp w6, w5, lsl 3
        b.lo .fail
        ldr w7, [x19, Argon2Params.out_len]
        cmp w7, 4
        b.lo .fail
        ldr w7, [x19, Argon2Params.type]
        cmp w7, 2
        b.hi .fail

        lsl w8, w5, 2               // 4 * lanes
        udiv w9, w6, w8             // seg_len
        cmp w9, 2
        b.lo .fail
        str w9, [sp, frame.seg_len]
        lsl w10, w9, 2              // lane_len
        str w10, [sp, frame.lane_len]
        mul w11, w10, w5            // m_prime
        str w11, [sp, frame.m_prime]
        lsl x12, x11, 10
        cmp x2, x12
        b.lo .fail

        // 1. Compute H_0
        add x0, sp, frame.ctx
        mov w1, 64
        mov x2, 0
        mov w3, 0
        bl b2b.blake2b_init

        ldr w4, [x19, Argon2Params.lanes]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update

        ldr w4, [x19, Argon2Params.out_len]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update

        ldr w4, [x19, Argon2Params.m_cost]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update

        ldr w4, [x19, Argon2Params.t_cost]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update

        mov w4, ARGON2_VERSION
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update

        ldr w4, [x19, Argon2Params.type]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update

        ldr w4, [x19, Argon2Params.pwd_len]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update
        ldr w2, [x19, Argon2Params.pwd_len]
        cbz w2, .h0_s
        add x0, sp, frame.ctx
        ldr x1, [x19, Argon2Params.pwd]
        bl b2b.blake2b_update
    .h0_s:
        ldr w4, [x19, Argon2Params.salt_len]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update
        ldr w2, [x19, Argon2Params.salt_len]
        cbz w2, .h0_k
        add x0, sp, frame.ctx
        ldr x1, [x19, Argon2Params.salt]
        bl b2b.blake2b_update
    .h0_k:
        ldr w4, [x19, Argon2Params.secret_len]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update
        ldr w2, [x19, Argon2Params.secret_len]
        cbz w2, .h0_a
        add x0, sp, frame.ctx
        ldr x1, [x19, Argon2Params.secret]
        bl b2b.blake2b_update
    .h0_a:
        ldr w4, [x19, Argon2Params.ad_len]
        str w4, [sp, frame.tmp32]
        add x0, sp, frame.ctx
        add x1, sp, frame.tmp32
        mov x2, 4
        bl b2b.blake2b_update
        ldr w2, [x19, Argon2Params.ad_len]
        cbz w2, .h0_f
        add x0, sp, frame.ctx
        ldr x1, [x19, Argon2Params.ad]
        bl b2b.blake2b_update
    .h0_f:
        add x0, sp, frame.ctx
        add x1, sp, frame.h0
        bl b2b.blake2b_final

        // 2. Fill B[lane][0..1]
        mov w21, 0
    .il_lp:
        ldr w4, [x19, Argon2Params.lanes]
        cmp w21, w4
        b.hs .z_blk
        ldr w5, [sp, frame.lane_len]
        mul w5, w21, w5
        add x22, x20, x5, lsl 10
        add x6, sp, frame.h0
        str wzr, [x6, 64]
        str w21, [x6, 68]
        mov x0, x22
        mov w1, 1024
        mov x2, x6
        mov w3, 72
        bl argon2_hprime
        add x6, sp, frame.h0
        mov w4, 1
        str w4, [x6, 64]
        str w21, [x6, 68]
        add x0, x22, 1024
        mov w1, 1024
        mov x2, x6
        mov w3, 72
        bl argon2_hprime
        add w21, w21, 1
        b .il_lp

    .z_blk:
        add x4, sp, frame.zero_blk
        mov x5, 0
    .zb_lp:
        str xzr, [x4, x5, lsl 3]
        add x5, x5, 1
        cmp x5, 128
        b.lo .zb_lp

        // 3. Main segment loop
        str wzr, [sp, frame.pass_i]
    .p_lp:
        ldr w4, [sp, frame.pass_i]
        ldr w5, [x19, Argon2Params.t_cost]
        cmp w4, w5
        b.hs .fin
        str wzr, [sp, frame.slice_i]
    .s_lp:
        ldr w4, [sp, frame.slice_i]
        cmp w4, 4
        b.hs .p_nx
        str wzr, [sp, frame.lane_i]
    .l_lp:
        ldr w4, [sp, frame.lane_i]
        ldr w5, [x19, Argon2Params.lanes]
        cmp w4, w5
        b.hs .s_nx

        mov w6, 0
        ldr w7, [x19, Argon2Params.type]
        cmp w7, ARGON2_I
        b.eq .di1
        cmp w7, ARGON2_ID
        b.ne .di_st
        ldr w8, [sp, frame.pass_i]
        cbnz w8, .di_st
        ldr w8, [sp, frame.slice_i]
        cmp w8, 2
        b.hs .di_st
    .di1:
        mov w6, 1
    .di_st:
        str w6, [sp, frame.data_indep]
        str wzr, [sp, frame.addr_ctr]

        mov w7, 0
        ldr w8, [sp, frame.pass_i]
        cbnz w8, .idx_st
        ldr w8, [sp, frame.slice_i]
        cbnz w8, .idx_st
        mov w7, 2
    .idx_st:
        str w7, [sp, frame.idx_i]

        cbz w6, .i_lp
        add x8, sp, frame.inp_blk
        mov x9, 0
    .zi:
        str xzr, [x8, x9, lsl 3]
        add x9, x9, 1
        cmp x9, 128
        b.lo .zi
        ldr w9, [sp, frame.pass_i]
        str x9, [x8, 0]
        ldr w9, [sp, frame.lane_i]
        str x9, [x8, 8]
        ldr w9, [sp, frame.slice_i]
        str x9, [x8, 16]
        ldr w9, [sp, frame.m_prime]
        str x9, [x8, 24]
        ldr w9, [x19, Argon2Params.t_cost]
        str x9, [x8, 32]
        ldr w9, [x19, Argon2Params.type]
        str x9, [x8, 40]

        ldr w9, [sp, frame.pass_i]
        cbnz w9, .i_lp
        ldr w9, [sp, frame.slice_i]
        cbnz w9, .i_lp
        mov w9, 1
        str w9, [sp, frame.addr_ctr]
        str x9, [x8, 48]
        add x0, sp, frame.addr_blk
        add x1, sp, frame.zero_blk
        add x2, sp, frame.inp_blk
        mov w3, 0
        bl argon2_compress
        add x0, sp, frame.addr_blk
        add x1, sp, frame.zero_blk
        add x2, sp, frame.addr_blk
        mov w3, 0
        bl argon2_compress

    .i_lp:
        ldr w21, [sp, frame.idx_i]
        ldr w4, [sp, frame.seg_len]
        cmp w21, w4
        b.hs .l_nx

        ldr w5, [sp, frame.slice_i]
        madd w22, w5, w4, w21       // cur_off
        sub w23, w22, 1
        cbnz w22, .pv_ok
        ldr w23, [sp, frame.lane_len]
        sub w23, w23, 1
    .pv_ok:
        ldr w6, [sp, frame.lane_i]
        ldr w7, [sp, frame.lane_len]
        mul w6, w6, w7              // lane_base
        add w7, w6, w22
        add x24, x20, x7, lsl 10    // dst = &B[lane][cur_off]
        add w7, w6, w23
        add x25, x20, x7, lsl 10    // prev = &B[lane][prev_off]

        ldr w6, [sp, frame.data_indep]
        cbz w6, .dd_j
        and w7, w21, 127
        cbnz w7, .rd_addr
        ldr w8, [sp, frame.addr_ctr]
        add w8, w8, 1
        str w8, [sp, frame.addr_ctr]
        add x9, sp, frame.inp_blk
        str x8, [x9, 48]
        add x0, sp, frame.addr_blk
        add x1, sp, frame.zero_blk
        add x2, sp, frame.inp_blk
        mov w3, 0
        bl argon2_compress
        add x0, sp, frame.addr_blk
        add x1, sp, frame.zero_blk
        add x2, sp, frame.addr_blk
        mov w3, 0
        bl argon2_compress
    .rd_addr:
        and w7, w21, 127
        add x8, sp, frame.addr_blk
        ldr x8, [x8, x7, lsl 3]
        b .sp_j
    .dd_j:
        ldr x8, [x25, 0]
    .sp_j:
        mov w26, w8                 // J1
        lsr x27, x8, 32             // J2

        // ref_lane
        ldr w4, [sp, frame.pass_i]
        cbnz w4, .ml
        ldr w4, [sp, frame.slice_i]
        cbnz w4, .ml
        ldr w28, [sp, frame.lane_i]
        b .cr
    .ml:
        ldr w5, [x19, Argon2Params.lanes]
        udiv w6, w27, w5
        msub w28, w6, w5, w27       // ref_lane = J2 % p

    .cr:
        ldr w4, [sp, frame.pass_i]
        cbnz w4, .rp1
        mov w5, 0                   // start_pos = 0
        ldr w6, [sp, frame.slice_i]
        ldr w7, [sp, frame.seg_len]
        mul w8, w6, w7
        ldr w9, [sp, frame.lane_i]
        cmp w28, w9
        b.ne .rp0d
        add w8, w8, w21
        sub w8, w8, 1
        b .mz
    .rp0d:
        cbnz w21, .mz
        sub w8, w8, 1
        b .mz
    .rp1:
        mov w5, 0
        ldr w6, [sp, frame.slice_i]
        cmp w6, 3
        b.eq .sp1
        add w6, w6, 1
        ldr w7, [sp, frame.seg_len]
        mul w5, w6, w7
    .sp1:
        ldr w8, [sp, frame.lane_len]
        ldr w7, [sp, frame.seg_len]
        sub w8, w8, w7
        ldr w9, [sp, frame.lane_i]
        cmp w28, w9
        b.ne .rp1d
        add w8, w8, w21
        sub w8, w8, 1
        b .mz
    .rp1d:
        cbnz w21, .mz
        sub w8, w8, 1

    .mz:
        // x = (J1^2)>>32, y = (W*x)>>32, z = W-1-y, ref_idx = (start_pos+z) % q
        mov w9, w26
        mul x9, x9, x9
        lsr x9, x9, 32
        mov w10, w8
        mul x10, x10, x9
        lsr x10, x10, 32
        sub w8, w8, 1
        sub w8, w8, w10
        add w8, w5, w8
        ldr w9, [sp, frame.lane_len]
        udiv w10, w8, w9
        msub w8, w10, w9, w8        // ref_index

        madd w10, w28, w9, w8
        add x2, x20, x10, lsl 10    // y_blk = &B[ref_lane][ref_index]
        mov x0, x24                 // dst
        mov x1, x25                 // x_blk
        ldr w4, [sp, frame.pass_i]
        cmp w4, 0
        cset w3, ne
        bl argon2_compress

        add w21, w21, 1
        str w21, [sp, frame.idx_i]
        b .i_lp

    .l_nx:
        ldr w4, [sp, frame.lane_i]
        add w4, w4, 1
        str w4, [sp, frame.lane_i]
        b .l_lp
    .s_nx:
        ldr w4, [sp, frame.slice_i]
        add w4, w4, 1
        str w4, [sp, frame.slice_i]
        b .s_lp
    .p_nx:
        ldr w4, [sp, frame.pass_i]
        add w4, w4, 1
        str w4, [sp, frame.pass_i]
        b .p_lp

    .fin:
        ldr w21, [sp, frame.lane_len]
        sub w22, w21, 1             // q - 1
        add x4, x20, x22, lsl 10
        add x5, sp, frame.addr_blk
        mov x6, 0
    .cp_c:
        ldr x7, [x4, x6, lsl 3]
        str x7, [x5, x6, lsl 3]
        add x6, x6, 1
        cmp x6, 128
        b.lo .cp_c

        mov w23, 1
    .xl:
        ldr w4, [x19, Argon2Params.lanes]
        cmp w23, w4
        b.hs .tag
        madd w6, w23, w21, w22
        add x4, x20, x6, lsl 10
        mov x6, 0
    .xl_lp:
        ldr x7, [x4, x6, lsl 3]
        ldr x8, [x5, x6, lsl 3]
        eor x8, x8, x7
        str x8, [x5, x6, lsl 3]
        add x6, x6, 1
        cmp x6, 128
        b.lo .xl_lp
        add w23, w23, 1
        b .xl

    .tag:
        ldr x0, [x19, Argon2Params.out]
        ldr w1, [x19, Argon2Params.out_len]
        add x2, sp, frame.addr_blk
        mov w3, 1024
        bl argon2_hprime
        b .done

    .fail:
        mov x0, 0
    .done:
    end
    ret

end
end
