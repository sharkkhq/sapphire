// std/crypto/blake3.asm — Layer 1: Dual-Arch Official BLAKE3 Merkle-Tree Cryptographic Hash & XOF
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Full BLAKE3 specification: arbitrary streaming input sizes (0..2^64 bytes via 54-entry CV stack),
// Merkle-tree parent merging, and arbitrary-length XOF output.
// Supports both x86-64 (SysV AMD64) and AArch64 (AAPCS64, preserves x18).
// All routines are contract-verified by kyogre advise --contracts.

// ============================================================================
// Layer 0: Shared BLAKE3 Constants & Context Struct (dual-arch)
// ============================================================================
BLAKE3_OUT_LEN   = 32
BLAKE3_BLOCK_LEN = 64
BLAKE3_CHUNK_LEN = 1024

B3_CHUNK_START   = 1
B3_CHUNK_END     = 2
B3_PARENT        = 4
B3_ROOT          = 8

struct Blake3Ctx
    cv:         u32[8]          // +0..31     current chunk chaining value
    chunk_ctr:  u64             // +32..39    current chunk counter (0, 1, ...)
    buf:        u8[64]          // +40..103   partial 64-byte block buffer
    buf_len:    u8              // +104       bytes in buf (0..64)
    blocks_c:   u8              // +105       blocks compressed in current chunk (0..16)
    cv_stack_n: u8              // +106       number of 32B CVs on cv_stack (0..54)
    flags:      u8              // +107       domain flags
    key:        u32[8]          // +108..139  IV (or 32B key)
    cv_stack:   u32[432]        // +140..1867 54 x 32B Merkle tree CV stack
    pad0:       u32             // +1868..1871
end
assert Blake3Ctx.SIZE == 1872

// ============================================================================
// x86-64 Implementation
// ============================================================================
if_arch x86_64
bits 64

contract blake3_g
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract blake3_compress
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract blake3_init
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, r8, flags
    stack_max 0
    stack_net 0
end

contract blake3_update
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract blake3_final
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 576
    stack_net 0
end

contract blake3_hash
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2560
    stack_net 0
end

region text, align=16

align 16
b3_iv:
    dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

// Pre-expanded BLAKE3 message schedule across all 7 rounds (7 x 16 = 112 bytes)
align 16
b3_sched:
    byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
    byte  2,  6,  3, 10,  7,  0,  4, 13,  1, 11, 12,  5,  9, 14, 15,  8
    byte  3,  4, 10, 12, 13,  2,  7, 14,  6,  5,  9,  0, 11, 15,  8,  1
    byte 10,  7, 12,  9, 14,  3, 13, 15,  4,  0, 11,  2,  5,  8,  1,  6
    byte 12, 13,  9, 11, 15, 10, 14,  8,  7,  2,  5,  3,  0,  1,  6,  4
    byte  9, 14, 11,  5,  8, 12, 15,  1, 13,  3,  0, 10,  2,  6,  4,  7
    byte 11, 15,  5,  0,  1,  9,  8,  6, 14, 10,  2, 12,  3,  4,  7, 13

// blake3_g(rdi=&v[a], rsi=&v[b], rdx=&v[c], rcx=&v[d], r8d=mx, r9d=my)
// Rotations (16, 12, 8, 7) on 32-bit words.
align 16
blake3_g:
    mov eax, [rdi]              // a
    mov r10d, [rsi]             // b
    mov r11d, [rdx]             // c
    add eax, r10d
    add eax, r8d
    mov r8d, [rcx]              // d
    xor r8d, eax
    ror r8d, 16
    add r11d, r8d
    xor r10d, r11d
    ror r10d, 12
    add eax, r10d
    add eax, r9d
    xor r8d, eax
    ror r8d, 8
    add r11d, r8d
    xor r10d, r11d
    ror r10d, 7
    mov [rdi], eax
    mov [rsi], r10d
    mov [rdx], r11d
    mov [rcx], r8d
    ret

// blake3_compress(rdi=u32[8]* cv, rsi=u8[64]* blk, edx=blk_len, rcx=counter64, r8d=flags, r9=u32[16]* out16)
align 16
blake3_compress:
    frame save rbx, r12, r13, r14, r15, locals(v: u32[16], cv_p: u64, out_p: u64), align 16
        mov [rsp + frame.cv_p], rdi
        mov [rsp + frame.out_p], r9
        mov r12, rsi                // m (u32[16] LE)
        lea r13, [rsp + frame.v]

        // v[0..7] = cv[0..7], v[8..11] = IV[0..3]
        xor eax, eax
    .init_v:
        mov r10d, [rdi + rax * 4]
        mov [r13 + rax * 4], r10d
        add eax, 1
        cmp eax, 8
        jb .init_v
        lea r10, [rel b3_iv]
        mov eax, [r10 + 0]
        mov [r13 + 32], eax
        mov eax, [r10 + 4]
        mov [r13 + 36], eax
        mov eax, [r10 + 8]
        mov [r13 + 40], eax
        mov eax, [r10 + 12]
        mov [r13 + 44], eax

        // v[12] = lo32(counter), v[13] = hi32(counter), v[14] = blk_len, v[15] = flags
        mov [r13 + 48], ecx
        shr rcx, 32
        mov [r13 + 52], ecx
        mov [r13 + 56], edx
        mov [r13 + 60], r8d

        // 7 rounds
        xor r14d, r14d
    .rnd_lp:
        mov eax, r14d
        shl eax, 4
        lea r15, [rel b3_sched]
        add r15, rax

        // Columns: (0,4,8,12), (1,5,9,13), (2,6,10,14), (3,7,11,15)
        movzx eax, byte [r15 + 0]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 1]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 0*4]
        lea rsi, [r13 + 4*4]
        lea rdx, [r13 + 8*4]
        lea rcx, [r13 + 12*4]
        call blake3_g

        movzx eax, byte [r15 + 2]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 3]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 1*4]
        lea rsi, [r13 + 5*4]
        lea rdx, [r13 + 9*4]
        lea rcx, [r13 + 13*4]
        call blake3_g

        movzx eax, byte [r15 + 4]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 5]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 2*4]
        lea rsi, [r13 + 6*4]
        lea rdx, [r13 + 10*4]
        lea rcx, [r13 + 14*4]
        call blake3_g

        movzx eax, byte [r15 + 6]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 7]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 3*4]
        lea rsi, [r13 + 7*4]
        lea rdx, [r13 + 11*4]
        lea rcx, [r13 + 15*4]
        call blake3_g

        // Diagonals: (0,5,10,15), (1,6,11,12), (2,7,8,13), (3,4,9,14)
        movzx eax, byte [r15 + 8]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 9]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 0*4]
        lea rsi, [r13 + 5*4]
        lea rdx, [r13 + 10*4]
        lea rcx, [r13 + 15*4]
        call blake3_g

        movzx eax, byte [r15 + 10]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 11]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 1*4]
        lea rsi, [r13 + 6*4]
        lea rdx, [r13 + 11*4]
        lea rcx, [r13 + 12*4]
        call blake3_g

        movzx eax, byte [r15 + 12]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 13]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 2*4]
        lea rsi, [r13 + 7*4]
        lea rdx, [r13 + 8*4]
        lea rcx, [r13 + 13*4]
        call blake3_g

        movzx eax, byte [r15 + 14]
        mov r8d, [r12 + rax * 4]
        movzx eax, byte [r15 + 15]
        mov r9d, [r12 + rax * 4]
        lea rdi, [r13 + 3*4]
        lea rsi, [r13 + 4*4]
        lea rdx, [r13 + 9*4]
        lea rcx, [r13 + 14*4]
        call blake3_g

        add r14d, 1
        cmp r14d, 7
        jb .rnd_lp

        // Output 16 u32s: out[i] = v[i] ^ v[i+8], out[i+8] = v[i+8] ^ cv[i]
        mov rdi, [rsp + frame.cv_p]
        mov r9,  [rsp + frame.out_p]
        xor ecx, ecx
    .out_lp:
        mov eax, [r13 + rcx * 4]
        mov edx, [r13 + 32 + rcx * 4]
        xor eax, edx
        mov [r9 + rcx * 4], eax
        xor edx, [rdi + rcx * 4]
        mov [r9 + 32 + rcx * 4], edx
        add ecx, 1
        cmp ecx, 8
        jb .out_lp
    end
    ret

// blake3_init(rdi=Blake3Ctx*)
align 16
blake3_init:
    lea r8, [rel b3_iv]
    xor ecx, ecx
.lp:
    mov eax, [r8 + rcx * 4]
    mov [rdi + rcx * 4], eax
    mov [rdi + Blake3Ctx.key + rcx * 4], eax
    add ecx, 1
    cmp ecx, 8
    jb .lp
    xor eax, eax
    mov [rdi + Blake3Ctx.chunk_ctr], rax
    mov [rdi + Blake3Ctx.buf_len], eax // clears buf_len, blocks_c, cv_stack_n, flags!
    ret

// blake3_update(rdi=Blake3Ctx*, rsi=const u8* data, rdx=len)
align 16
blake3_update:
    frame save rbx, r12, r13, r14, r15, locals(out16: u32[16], pblk: u8[64], new_cv: u32[8]), align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi                // ctx
        mov r12, rsi                // data
        mov r13, rdx                // rem
    .lp:
        test r13, r13
        jz .done

        // If current chunk is full (blocks_c == 15 && buf_len == 64), finalize chunk & merge into cv_stack!
        movzx eax, byte [rbx + Blake3Ctx.blocks_c]
        movzx ecx, byte [rbx + Blake3Ctx.buf_len]
        cmp eax, 15
        jne .chk_blk
        cmp ecx, 64
        jne .chk_blk

        // Compress final 16th block of chunk with B3_CHUNK_END
        mov rdi, rbx
        lea rsi, [rbx + Blake3Ctx.buf]
        mov edx, 64
        mov rcx, [rbx + Blake3Ctx.chunk_ctr]
        movzx r8d, byte [rbx + Blake3Ctx.flags]
        or r8d, B3_CHUNK_END
        lea r9, [rsp + frame.out16]
        call blake3_compress

        // Copy out16[0..7] -> new_cv[0..7]
        xor ecx, ecx
    .cp_ncv:
        mov eax, [rsp + frame.out16 + rcx * 4]
        mov [rsp + frame.new_cv + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .cp_ncv

        // Increment chunk_ctr (total_chunks = chunk_ctr + 1), merge while (total_chunks & 1) == 0!
        mov r14, [rbx + Blake3Ctx.chunk_ctr]
        add r14, 1
        mov [rbx + Blake3Ctx.chunk_ctr], r14
    .merge_lp:
        test r14, 1
        jnz .push_cv
        // Pop top CV from cv_stack into pblk[0..31], new_cv into pblk[32..63]
        movzx eax, byte [rbx + Blake3Ctx.cv_stack_n]
        sub eax, 1
        mov [rbx + Blake3Ctx.cv_stack_n], al
        shl eax, 5
        lea r15, [rbx + Blake3Ctx.cv_stack]
        add r15, rax
        xor ecx, ecx
    .mk_pb:
        mov eax, [r15 + rcx * 4]
        mov [rsp + frame.pblk + rcx * 4], eax
        mov eax, [rsp + frame.new_cv + rcx * 4]
        mov [rsp + frame.pblk + 32 + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .mk_pb

        lea rdi, [rbx + Blake3Ctx.key]
        lea rsi, [rsp + frame.pblk]
        mov edx, 64
        xor ecx, ecx
        movzx r8d, byte [rbx + Blake3Ctx.flags]
        or r8d, B3_PARENT
        lea r9, [rsp + frame.out16]
        call blake3_compress
        xor ecx, ecx
    .cp_pcv:
        mov eax, [rsp + frame.out16 + rcx * 4]
        mov [rsp + frame.new_cv + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .cp_pcv
        shr r14, 1
        jmp .merge_lp

    .push_cv:
        movzx eax, byte [rbx + Blake3Ctx.cv_stack_n]
        mov edx, eax
        add edx, 1
        mov [rbx + Blake3Ctx.cv_stack_n], dl
        shl eax, 5
        lea r15, [rbx + Blake3Ctx.cv_stack]
        add r15, rax
        xor ecx, ecx
    .st_cv:
        mov eax, [rsp + frame.new_cv + rcx * 4]
        mov [r15 + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .st_cv

        // Reset current chunk state to key, buf_len=0, blocks_c=0
        xor ecx, ecx
    .rst_c:
        mov eax, [rbx + Blake3Ctx.key + rcx * 4]
        mov [rbx + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .rst_c
        mov byte [rbx + Blake3Ctx.buf_len], 0
        mov byte [rbx + Blake3Ctx.blocks_c], 0
        jmp .fill_buf

    .chk_blk:
        // If current block buf is full (64 bytes, and blocks_c < 15), compress it now!
        cmp ecx, 64
        jb .fill_buf
        movzx r8d, byte [rbx + Blake3Ctx.flags]
        test eax, eax
        jnz .nb_flg
        or r8d, B3_CHUNK_START
    .nb_flg:
        mov rdi, rbx
        lea rsi, [rbx + Blake3Ctx.buf]
        mov edx, 64
        mov rcx, [rbx + Blake3Ctx.chunk_ctr]
        lea r9, [rsp + frame.out16]
        call blake3_compress
        xor ecx, ecx
    .up_cv:
        mov eax, [rsp + frame.out16 + rcx * 4]
        mov [rbx + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .up_cv
        add byte [rbx + Blake3Ctx.blocks_c], 1
        mov byte [rbx + Blake3Ctx.buf_len], 0

    .fill_buf:
        movzx ecx, byte [rbx + Blake3Ctx.buf_len]
        mov eax, 64
        sub eax, ecx
        cmp rax, r13
        jbe .cp_go
        mov rax, r13
    .cp_go:
        xor r8, r8
    .cp_lp:
        cmp r8, rax
        jae .cp_dn
        mov dl, [r12 + r8]
        lea r9, [rcx + r8]
        mov [rbx + Blake3Ctx.buf + r9], dl
        add r8, 1
        jmp .cp_lp
    .cp_dn:
        add ecx, eax
        mov [rbx + Blake3Ctx.buf_len], cl
        add r12, rax
        sub r13, rax
        jmp .lp
    .done:
    end
    ret

// blake3_final(rdi=Blake3Ctx*, rsi=u8* out, rdx=out_len)
// Supports arbitrary XOF output length! Does not corrupt ctx if called once.
align 16
blake3_final:
    frame save rbx, r12, r13, r14, r15, locals(out16: u32[16], rblk: u8[64], rcv: u32[8], rlen: u32, rflg: u32, xof_c: u64), align 16
        test rdx, rdx
        jz .done
        mov rbx, rdi                // ctx
        mov r12, rsi                // out cursor
        mov r13, rdx                // out rem

        // Copy & zero-pad final chunk block into rblk[64]
        movzx r14d, byte [rbx + Blake3Ctx.buf_len]
        xor ecx, ecx
    .cp_rb:
        cmp ecx, 64
        jae .set_root
        xor eax, eax
        cmp ecx, r14d
        jae .st_rb
        mov al, [rbx + Blake3Ctx.buf + rcx]
    .st_rb:
        mov [rsp + frame.rblk + rcx], al
        add ecx, 1
        jmp .cp_rb

    .set_root:
        // Copy ctx->cv -> rcv
        xor ecx, ecx
    .cp_rcv:
        mov eax, [rbx + rcx * 4]
        mov [rsp + frame.rcv + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .cp_rcv

        // Chunk block flags: flags | CHUNK_END | (blocks_c==0 ? CHUNK_START : 0)
        movzx eax, byte [rbx + Blake3Ctx.flags]
        or eax, B3_CHUNK_END
        cmp byte [rbx + Blake3Ctx.blocks_c], 0
        jne .chk_tree
        or eax, B3_CHUNK_START
    .chk_tree:
        mov [rsp + frame.rlen], r14d
        mov [rsp + frame.rflg], eax

        movzx r15d, byte [rbx + Blake3Ctx.cv_stack_n]
        test r15d, r15d
        jz .emit_xof                // Single-chunk message: rcv/rblk/rlen/rflg IS the root!

        // Multi-chunk message: compress final chunk first -> out16[0..7]
        lea rdi, [rsp + frame.rcv]
        lea rsi, [rsp + frame.rblk]
        mov edx, [rsp + frame.rlen]
        mov rcx, [rbx + Blake3Ctx.chunk_ctr]
        mov r8d, [rsp + frame.rflg]
        lea r9, [rsp + frame.out16]
        call blake3_compress

        // Pop cv_stack entries from top down; last pop forms the root node!
    .pop_lp:
        sub r15d, 1
        mov eax, r15d
        shl eax, 5
        lea rdi, [rbx + Blake3Ctx.cv_stack]
        add rdi, rax
        // rblk = popped_left_cv || right_cv (from out16[0..7])
        xor ecx, ecx
    .mk_rb:
        mov eax, [rdi + rcx * 4]
        mov [rsp + frame.rblk + rcx * 4], eax
        mov eax, [rsp + frame.out16 + rcx * 4]
        mov [rsp + frame.rblk + 32 + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .mk_rb

        // Root CV for parent nodes is ctx->key
        xor ecx, ecx
    .cp_k:
        mov eax, [rbx + Blake3Ctx.key + rcx * 4]
        mov [rsp + frame.rcv + rcx * 4], eax
        add ecx, 1
        cmp ecx, 8
        jb .cp_k
        mov dword [rsp + frame.rlen], 64
        movzx eax, byte [rbx + Blake3Ctx.flags]
        or eax, B3_PARENT
        mov [rsp + frame.rflg], eax

        test r15d, r15d
        jz .emit_xof                // Stack empty -> this parent node IS the root!

        lea rdi, [rsp + frame.rcv]
        lea rsi, [rsp + frame.rblk]
        mov edx, 64
        xor ecx, ecx
        mov r8d, [rsp + frame.rflg]
        lea r9, [rsp + frame.out16]
        call blake3_compress
        jmp .pop_lp

    .emit_xof:
        // Root XOF output loop (counter = 0, 1, 2, ... producing 64 bytes/block)
        mov qword [rsp + frame.xof_c], 0
    .xof_lp:
        test r13, r13
        jz .done
        lea rdi, [rsp + frame.rcv]
        lea rsi, [rsp + frame.rblk]
        mov edx, [rsp + frame.rlen]
        mov rcx, [rsp + frame.xof_c]
        mov r8d, [rsp + frame.rflg]
        or r8d, B3_ROOT
        lea r9, [rsp + frame.out16]
        call blake3_compress

        mov rax, r13
        cmp rax, 64
        jbe .cp_x
        mov eax, 64
    .cp_x:
        xor ecx, ecx
    .xlp:
        cmp rcx, rax
        jae .xadv
        mov dl, [rsp + frame.out16 + rcx]
        mov [r12 + rcx], dl
        add rcx, 1
        jmp .xlp
    .xadv:
        add r12, rax
        sub r13, rax
        add qword [rsp + frame.xof_c], 1
        jmp .xof_lp
    .done:
    end
    ret

// blake3_hash(rdi=data, rsi=len, rdx=out, rcx=out_len)
align 16
blake3_hash:
    frame save rbx, r12, r13, r14, locals(ctx: Blake3Ctx), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov r14, rcx
        lea rdi, [rsp + frame.ctx]
        call blake3_init
        lea rdi, [rsp + frame.ctx]
        mov rsi, rbx
        mov rdx, r12
        call blake3_update
        lea rdi, [rsp + frame.ctx]
        mov rsi, r13
        mov rdx, r14
        call blake3_final
    end
    ret

end
end

// ============================================================================
// AArch64 Implementation (AAPCS64, preserves x18)
// ============================================================================
if_arch aarch64

contract blake3_g
    inputs    x0, x1, x2, x3, x4, x5
    outputs   none
    clobbers  x6..x9
    stack_max 0
    stack_net 0
end

contract blake3_compress
    inputs    x0, x1, x2, x3, x4, x5
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 256
    stack_net 0
end

contract blake3_init
    inputs    x0
    outputs   none
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end

contract blake3_update
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 544
    stack_net 0
end

contract blake3_final
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 576
    stack_net 0
end

contract blake3_hash
    inputs    x0, x1, x2, x3
    outputs   none
    clobbers  x0..x17, x30, flags
    stack_max 2560
    stack_net 0
end

region text, align=16

align 16
b3_iv_a64:
    dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

align 16
b3_sched_a64:
    byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
    byte  2,  6,  3, 10,  7,  0,  4, 13,  1, 11, 12,  5,  9, 14, 15,  8
    byte  3,  4, 10, 12, 13,  2,  7, 14,  6,  5,  9,  0, 11, 15,  8,  1
    byte 10,  7, 12,  9, 14,  3, 13, 15,  4,  0, 11,  2,  5,  8,  1,  6
    byte 12, 13,  9, 11, 15, 10, 14,  8,  7,  2,  5,  3,  0,  1,  6,  4
    byte  9, 14, 11,  5,  8, 12, 15,  1, 13,  3,  0, 10,  2,  6,  4,  7
    byte 11, 15,  5,  0,  1,  9,  8,  6, 14, 10,  2, 12,  3,  4,  7, 13

// blake3_g(x0=&v[a], x1=&v[b], x2=&v[c], x3=&v[d], w4=mx, w5=my)
align 4
blake3_g:
    ldr w6, [x0]
    ldr w7, [x1]
    ldr w8, [x2]
    ldr w9, [x3]
    add w6, w6, w7
    add w6, w6, w4
    eor w9, w9, w6
    ror w9, w9, 16
    add w8, w8, w9
    eor w7, w7, w8
    ror w7, w7, 12
    add w6, w6, w7
    add w6, w6, w5
    eor w9, w9, w6
    ror w9, w9, 8
    add w8, w8, w9
    eor w7, w7, w8
    ror w7, w7, 7
    str w6, [x0]
    str w7, [x1]
    str w8, [x2]
    str w9, [x3]
    ret

// blake3_compress(x0=cv, x1=blk64, w2=blk_len, x3=ctr64, w4=flags, x5=out16)
align 4
blake3_compress:
    frame save x19..x24, x30, locals(v: u32[16]), align 16
        mov x19, x0                 // cv
        mov x20, x1                 // m
        mov x21, x5                 // out16
        add x22, sp, frame.v

        mov x6, 0
    .iv:
        ldr w7, [x19, x6, lsl 2]
        str w7, [x22, x6, lsl 2]
        add x6, x6, 1
        cmp x6, 8
        b.lo .iv
        adr x6, b3_iv_a64
        ldp w7, w8, [x6, 0]
        stp w7, w8, [x22, 32]
        ldp w7, w8, [x6, 8]
        stp w7, w8, [x22, 40]
        str w3, [x22, 48]
        lsr x7, x3, 32
        str w7, [x22, 52]
        str w2, [x22, 56]
        str w4, [x22, 60]

        mov w23, 0
    .rlp:
        adr x24, b3_sched_a64
        add x24, x24, x23, lsl 4

        ldrb w6, [x24, 0]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 1]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 0
        add x1, x22, 16
        add x2, x22, 32
        add x3, x22, 48
        bl blake3_g

        ldrb w6, [x24, 2]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 3]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 4
        add x1, x22, 20
        add x2, x22, 36
        add x3, x22, 52
        bl blake3_g

        ldrb w6, [x24, 4]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 5]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 8
        add x1, x22, 24
        add x2, x22, 40
        add x3, x22, 56
        bl blake3_g

        ldrb w6, [x24, 6]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 7]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 12
        add x1, x22, 28
        add x2, x22, 44
        add x3, x22, 60
        bl blake3_g

        ldrb w6, [x24, 8]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 9]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 0
        add x1, x22, 20
        add x2, x22, 40
        add x3, x22, 60
        bl blake3_g

        ldrb w6, [x24, 10]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 11]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 4
        add x1, x22, 24
        add x2, x22, 44
        add x3, x22, 48
        bl blake3_g

        ldrb w6, [x24, 12]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 13]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 8
        add x1, x22, 28
        add x2, x22, 32
        add x3, x22, 52
        bl blake3_g

        ldrb w6, [x24, 14]
        ldr w4, [x20, x6, lsl 2]
        ldrb w6, [x24, 15]
        ldr w5, [x20, x6, lsl 2]
        add x0, x22, 12
        add x1, x22, 16
        add x2, x22, 36
        add x3, x22, 56
        bl blake3_g

        add w23, w23, 1
        cmp w23, 7
        b.lo .rlp

        mov x6, 0
    .olp:
        ldr w7, [x22, x6, lsl 2]
        add x8, x6, 8
        ldr w9, [x22, x8, lsl 2]
        eor w7, w7, w9
        str w7, [x21, x6, lsl 2]
        ldr w10, [x19, x6, lsl 2]
        eor w9, w9, w10
        str w9, [x21, x8, lsl 2]
        add x6, x6, 1
        cmp x6, 8
        b.lo .olp
    end
    ret

// blake3_init(x0=ctx)
align 4
blake3_init:
    adr x1, b3_iv_a64
    mov x2, 0
.lp:
    ldr w3, [x1, x2, lsl 2]
    str w3, [x0, x2, lsl 2]
    add x2, x2, 1
    cmp x2, 8
    b.lo .lp
    add x2, x0, Blake3Ctx.key
    mov x3, 0
.lp2:
    ldr w1, [x0, x3, lsl 2]
    str w1, [x2, x3, lsl 2]
    add x3, x3, 1
    cmp x3, 8
    b.lo .lp2
    str xzr, [x0, Blake3Ctx.chunk_ctr]
    str wzr, [x0, Blake3Ctx.buf_len]
    ret

// blake3_update(x0=ctx, x1=data, x2=len)
align 4
blake3_update:
    frame save x19..x24, x30, locals(out16: u32[16], pblk: u8[64], new_cv: u32[8]), align 16
        cbz x2, .done
        mov x19, x0
        mov x20, x1
        mov x21, x2
    .lp:
        cbz x21, .done
        ldrb w4, [x19, Blake3Ctx.blocks_c]
        ldrb w5, [x19, Blake3Ctx.buf_len]
        cmp w4, 15
        b.ne .chk_blk
        cmp w5, 64
        b.ne .chk_blk

        mov x0, x19
        add x1, x19, Blake3Ctx.buf
        mov w2, 64
        ldr x3, [x19, Blake3Ctx.chunk_ctr]
        ldrb w4, [x19, Blake3Ctx.flags]
        orr w4, w4, B3_CHUNK_END
        add x5, sp, frame.out16
        bl blake3_compress

        add x6, sp, frame.out16
        add x7, sp, frame.new_cv
        mov x8, 0
    .cp_nc:
        ldr w9, [x6, x8, lsl 2]
        str w9, [x7, x8, lsl 2]
        add x8, x8, 1
        cmp x8, 8
        b.lo .cp_nc

        ldr x22, [x19, Blake3Ctx.chunk_ctr]
        add x22, x22, 1
        str x22, [x19, Blake3Ctx.chunk_ctr]
    .ml:
        tst x22, 1
        b.ne .pcv
        ldrb w6, [x19, Blake3Ctx.cv_stack_n]
        sub w6, w6, 1
        strb w6, [x19, Blake3Ctx.cv_stack_n]
        add x23, x19, Blake3Ctx.cv_stack
        add x23, x23, x6, lsl 5
        add x7, sp, frame.pblk
        add x8, sp, frame.new_cv
        mov x9, 0
    .mpb:
        ldr w10, [x23, x9, lsl 2]
        str w10, [x7, x9, lsl 2]
        ldr w10, [x8, x9, lsl 2]
        add x11, x9, 8
        str w10, [x7, x11, lsl 2]
        add x9, x9, 1
        cmp x9, 8
        b.lo .mpb

        add x0, x19, Blake3Ctx.key
        add x1, sp, frame.pblk
        mov w2, 64
        mov x3, 0
        ldrb w4, [x19, Blake3Ctx.flags]
        orr w4, w4, B3_PARENT
        add x5, sp, frame.out16
        bl blake3_compress

        add x6, sp, frame.out16
        add x7, sp, frame.new_cv
        mov x8, 0
    .cpc:
        ldr w9, [x6, x8, lsl 2]
        str w9, [x7, x8, lsl 2]
        add x8, x8, 1
        cmp x8, 8
        b.lo .cpc
        lsr x22, x22, 1
        b .ml

    .pcv:
        ldrb w6, [x19, Blake3Ctx.cv_stack_n]
        add w7, w6, 1
        strb w7, [x19, Blake3Ctx.cv_stack_n]
        add x23, x19, Blake3Ctx.cv_stack
        add x23, x23, x6, lsl 5
        add x8, sp, frame.new_cv
        mov x9, 0
    .scv:
        ldr w10, [x8, x9, lsl 2]
        str w10, [x23, x9, lsl 2]
        add x9, x9, 1
        cmp x9, 8
        b.lo .scv

        add x6, x19, Blake3Ctx.key
        mov x7, 0
    .rstc:
        ldr w8, [x6, x7, lsl 2]
        str w8, [x19, x7, lsl 2]
        add x7, x7, 1
        cmp x7, 8
        b.lo .rstc
        strb wzr, [x19, Blake3Ctx.buf_len]
        strb wzr, [x19, Blake3Ctx.blocks_c]
        b .fill

    .chk_blk:
        cmp w5, 64
        b.lo .fill
        ldrb w6, [x19, Blake3Ctx.flags]
        cbnz w4, .nbf
        orr w6, w6, B3_CHUNK_START
    .nbf:
        mov x0, x19
        add x1, x19, Blake3Ctx.buf
        mov w2, 64
        ldr x3, [x19, Blake3Ctx.chunk_ctr]
        mov w4, w6
        add x5, sp, frame.out16
        bl blake3_compress
        add x6, sp, frame.out16
        mov x7, 0
    .ucv:
        ldr w8, [x6, x7, lsl 2]
        str w8, [x19, x7, lsl 2]
        add x7, x7, 1
        cmp x7, 8
        b.lo .ucv
        ldrb w8, [x19, Blake3Ctx.blocks_c]
        add w8, w8, 1
        strb w8, [x19, Blake3Ctx.blocks_c]
        strb wzr, [x19, Blake3Ctx.buf_len]

    .fill:
        ldrb w5, [x19, Blake3Ctx.buf_len]
        mov x6, 64
        sub x6, x6, x5
        cmp x21, x6
        csel x6, x21, x6, lo
        add x7, x19, Blake3Ctx.buf
        add x7, x7, x5
        mov x8, 0
    .cpl:
        cmp x8, x6
        b.hs .cpd
        ldrb w9, [x20, x8]
        strb w9, [x7, x8]
        add x8, x8, 1
        b .cpl
    .cpd:
        add w5, w5, w6
        strb w5, [x19, Blake3Ctx.buf_len]
        add x20, x20, x6
        sub x21, x21, x6
        b .lp
    .done:
    end
    ret

// blake3_final(x0=ctx, x1=out, x2=out_len)
align 4
blake3_final:
    frame save x19..x25, x30, locals(out16: u32[16], rblk: u8[64], rcv: u32[8]), align 16
        cbz x2, .done
        mov x19, x0
        mov x20, x1
        mov x21, x2

        ldrb w22, [x19, Blake3Ctx.buf_len]  // rlen
        add x4, x19, Blake3Ctx.buf
        add x5, sp, frame.rblk
        mov x6, 0
    .crb:
        cmp x6, 64
        b.hs .crcv
        mov w7, 0
        cmp x6, x22
        b.hs .srb
        ldrb w7, [x4, x6]
    .srb:
        strb w7, [x5, x6]
        add x6, x6, 1
        b .crb
    .crcv:
        add x5, sp, frame.rcv
        mov x6, 0
    .crcvl:
        ldr w7, [x19, x6, lsl 2]
        str w7, [x5, x6, lsl 2]
        add x6, x6, 1
        cmp x6, 8
        b.lo .crcvl

        ldrb w23, [x19, Blake3Ctx.flags]    // rflg
        orr w23, w23, B3_CHUNK_END
        ldrb w4, [x19, Blake3Ctx.blocks_c]
        cbnz w4, .ct
        orr w23, w23, B3_CHUNK_START
    .ct:
        ldrb w24, [x19, Blake3Ctx.cv_stack_n]
        cbz w24, .xof

        add x0, sp, frame.rcv
        add x1, sp, frame.rblk
        mov w2, w22
        ldr x3, [x19, Blake3Ctx.chunk_ctr]
        mov w4, w23
        add x5, sp, frame.out16
        bl blake3_compress

    .plp:
        sub w24, w24, 1
        add x4, x19, Blake3Ctx.cv_stack
        add x4, x4, x24, lsl 5
        add x5, sp, frame.rblk
        add x6, sp, frame.out16
        mov x7, 0
    .mrb:
        ldr w8, [x4, x7, lsl 2]
        str w8, [x5, x7, lsl 2]
        ldr w8, [x6, x7, lsl 2]
        add x9, x7, 8
        str w8, [x5, x9, lsl 2]
        add x7, x7, 1
        cmp x7, 8
        b.lo .mrb

        add x4, x19, Blake3Ctx.key
        add x5, sp, frame.rcv
        mov x7, 0
    .ck:
        ldr w8, [x4, x7, lsl 2]
        str w8, [x5, x7, lsl 2]
        add x7, x7, 1
        cmp x7, 8
        b.lo .ck
        mov w22, 64
        ldrb w23, [x19, Blake3Ctx.flags]
        orr w23, w23, B3_PARENT

        cbz w24, .xof
        add x0, sp, frame.rcv
        add x1, sp, frame.rblk
        mov w2, 64
        mov x3, 0
        mov w4, w23
        add x5, sp, frame.out16
        bl blake3_compress
        b .plp

    .xof:
        mov x25, 0                  // xof_ctr
    .xlp:
        cbz x21, .done
        add x0, sp, frame.rcv
        add x1, sp, frame.rblk
        mov w2, w22
        mov x3, x25
        orr w4, w23, B3_ROOT
        add x5, sp, frame.out16
        bl blake3_compress

        mov x6, 64
        cmp x21, x6
        csel x6, x21, x6, lo
        add x7, sp, frame.out16
        mov x8, 0
    .xc:
        cmp x8, x6
        b.hs .xa
        ldrb w9, [x7, x8]
        strb w9, [x20, x8]
        add x8, x8, 1
        b .xc
    .xa:
        add x20, x20, x6
        sub x21, x21, x6
        add x25, x25, 1
        b .xlp
    .done:
    end
    ret

// blake3_hash(x0=data, x1=len, x2=out, x3=out_len)
align 4
blake3_hash:
    frame save x19..x22, x30, locals(ctx: Blake3Ctx), align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
        mov x22, x3
        add x0, sp, frame.ctx
        bl blake3_init
        add x0, sp, frame.ctx
        mov x1, x19
        mov x2, x20
        bl blake3_update
        add x0, sp, frame.ctx
        mov x1, x21
        mov x2, x22
        bl blake3_final
    end
    ret

end
end
