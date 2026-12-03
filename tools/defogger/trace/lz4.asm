// tools/defogger/trace/lz4.asm — Layer 1: Pure-assembly deterministic LZ4 block codec
// Dependencies: tools/defogger/trace/format.asm (zero OS calls, zero global state)
// Regions: text

import "format.asm" as fmt

if_arch x86
    bits 64
end

LZ4_HASH_BITS = 10
LZ4_HASH_SIZE = 1 << LZ4_HASH_BITS          // 1024 entries * 4B = 4096B on stack
LZ4_HASH_MASK = LZ4_HASH_SIZE - 1
LZ4_MIN_MATCH = 4
LZ4_LAST_LITS = 5
LZ4_MFLIMIT   = 12

if_arch x86_64
    contract lz4_compress_block
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4224
        stack_net 0
    end
    contract lz4_decompress_block
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // lz4_compress_block(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax=compressed_len or KTR_ERR_BUF_SMALL
    // Standard LZ4 block format, deterministic, 4 KiB stack hash table.
    lz4_compress_block:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 4152                   // [rsp+0..4095]=hash_tbl[1024] u32, [rsp+4096..4151]=locals
        // Locals:
        // [rsp+4096] = src_base
        // [rsp+4104] = src_len
        // [rsp+4112] = dst_base
        // [rsp+4120] = dst_end
        // [rsp+4128] = match_limit (src_len - 5)
        // [rsp+4136] = mflimit (src_len - 12)
        // [rsp+4144] = anchor (offset in src)
        mov qword [rsp + 4096], rdi
        mov qword [rsp + 4104], rsi
        mov qword [rsp + 4112], rdx
        lea rax, [rdx + rcx]
        mov qword [rsp + 4120], rax     // dst_end
        mov qword [rsp + 4144], 0       // anchor = 0

        // Empty input -> 0 bytes output
        test rsi, rsi
        jz .lc_empty

        mov r14, rdx                    // op = dst_base

        // If src_len < MFLIMIT (12), emit all as last literals
        cmp rsi, LZ4_MFLIMIT
        jb .lc_last_literals

        lea rax, [rsi - LZ4_LAST_LITS]
        mov qword [rsp + 4128], rax     // match_limit = src_len - 5
        lea rax, [rsi - LZ4_MFLIMIT]
        mov qword [rsp + 4136], rax     // mflimit = src_len - 12

        // Zero 4096-byte hash table (512 qwords)
        xor eax, eax
        mov ecx, 512
        mov r8, rsp
    .lc_zhash:
        mov qword [r8], rax
        add r8, 8
        dec ecx
        jnz .lc_zhash

        // Insert position 0 into hash table; start scanning at ip = 1
        mov r12, rdi                    // src_base
        mov eax, dword [r12]
        imul eax, eax, 0x9e3779b1
        shr eax, 32 - LZ4_HASH_BITS
        mov dword [rsp + rax * 4], 0

        mov r13d, 1                     // ip = 1 (offset in src)
    .lc_loop:
        cmp r13, qword [rsp + 4136]
        ja .lc_last_literals

        // Hash 4 bytes at src[ip]
        mov eax, dword [r12 + r13]
        mov r8d, eax
        imul r8d, r8d, 0x9e3779b1
        shr r8d, 32 - LZ4_HASH_BITS
        mov r9d, dword [rsp + r8 * 4]   // ref = hash_tbl[h]
        mov dword [rsp + r8 * 4], r13d  // hash_tbl[h] = ip

        // Check offset: 1 <= ip - ref <= 65535 and dword[src+ref] == dword[src+ip]
        mov r10, r13
        sub r10, r9                     // offset = ip - ref
        jz .lc_next_ip
        cmp r10, 65535
        ja .lc_next_ip
        cmp eax, dword [r12 + r9]
        jne .lc_next_ip

        // Found match! Extend match length starting at 4 up to match_limit
        mov r11d, LZ4_MIN_MATCH         // mlen = 4
        mov rcx, qword [rsp + 4128]     // match_limit
    .lc_ext:
        lea rax, [r13 + r11]
        cmp rax, rcx
        jae .lc_emit_seq
        lea rdx, [r9 + r11]
        movzx ebx, byte [r12 + rax]
        cmp bl, byte [r12 + rdx]
        jne .lc_emit_seq
        inc r11
        jmp .lc_ext

    .lc_next_ip:
        inc r13
        jmp .lc_loop

    .lc_emit_seq:
        // r10 = offset (1..65535), r11 = mlen (>= 4)
        // lit_len = ip - anchor
        mov rbx, r13
        sub rbx, qword [rsp + 4144]     // lit_len
        mov r15, qword [rsp + 4120]     // dst_end

        // Write token placeholder at [r14]
        cmp r14, r15
        jae .lc_overflow
        mov rbp, r14                    // token_ptr
        inc r14

        // Encode lit_len high nibble + extra bytes
        cmp rbx, 15
        jae .lc_lit_ge15
        mov eax, ebx
        shl eax, 4
        mov byte [rbp], al
        jmp .lc_copy_lits
    .lc_lit_ge15:
        mov byte [rbp], 0xf0
        lea rcx, [rbx - 15]
    .lc_lit_ext:
        cmp r14, r15
        jae .lc_overflow
        cmp rcx, 255
        jb .lc_lit_ext_last
        mov byte [r14], 255
        inc r14
        sub rcx, 255
        jmp .lc_lit_ext
    .lc_lit_ext_last:
        mov byte [r14], cl
        inc r14

    .lc_copy_lits:
        lea rax, [r14 + rbx]
        cmp rax, r15
        ja .lc_overflow
        test rbx, rbx
        jz .lc_emit_off
        mov r8, r12
        add r8, qword [rsp + 4144]      // src + anchor
        mov rcx, rbx
    .lc_cl_lp:
        mov al, byte [r8]
        mov byte [r14], al
        inc r8
        inc r14
        dec rcx
        jnz .lc_cl_lp

    .lc_emit_off:
        lea rax, [r14 + 2]
        cmp rax, r15
        ja .lc_overflow
        mov word [r14], r10w
        add r14, 2

        // Encode match_len - 4 low nibble + extra bytes
        lea rcx, [r11 - LZ4_MIN_MATCH]
        cmp rcx, 15
        jae .lc_ml_ge15
        or byte [rbp], cl
        jmp .lc_seq_done
    .lc_ml_ge15:
        or byte [rbp], 0x0f
        sub rcx, 15
    .lc_ml_ext:
        cmp r14, r15
        jae .lc_overflow
        cmp rcx, 255
        jb .lc_ml_ext_last
        mov byte [r14], 255
        inc r14
        sub rcx, 255
        jmp .lc_ml_ext
    .lc_ml_ext_last:
        mov byte [r14], cl
        inc r14

    .lc_seq_done:
        add r13, r11                    // ip += mlen
        mov qword [rsp + 4144], r13     // anchor = ip
        jmp .lc_loop

    .lc_last_literals:
        // Emit remaining bytes [anchor .. src_len) as final literals-only sequence
        mov rbx, qword [rsp + 4104]
        sub rbx, qword [rsp + 4144]     // last_lit_len
        mov r15, qword [rsp + 4120]     // dst_end
        cmp r14, r15
        jae .lc_overflow
        cmp rbx, 15
        jae .lc_ll_ge15
        mov eax, ebx
        shl eax, 4
        mov byte [r14], al
        inc r14
        jmp .lc_ll_copy
    .lc_ll_ge15:
        mov byte [r14], 0xf0
        inc r14
        lea rcx, [rbx - 15]
    .lc_ll_ext:
        cmp r14, r15
        jae .lc_overflow
        cmp rcx, 255
        jb .lc_ll_ext_last
        mov byte [r14], 255
        inc r14
        sub rcx, 255
        jmp .lc_ll_ext
    .lc_ll_ext_last:
        mov byte [r14], cl
        inc r14
    .lc_ll_copy:
        lea rax, [r14 + rbx]
        cmp rax, r15
        ja .lc_overflow
        test rbx, rbx
        jz .lc_ok
        mov r8, qword [rsp + 4096]
        add r8, qword [rsp + 4144]
        mov rcx, rbx
    .lc_ll_lp:
        mov al, byte [r8]
        mov byte [r14], al
        inc r8
        inc r14
        dec rcx
        jnz .lc_ll_lp
    .lc_ok:
        mov rax, r14
        sub rax, qword [rsp + 4112]
        jmp .lc_ret
    .lc_empty:
        xor eax, eax
        jmp .lc_ret
    .lc_overflow:
        mov rax, fmt.KTR_ERR_BUF_SMALL
    .lc_ret:
        add rsp, 4152
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // lz4_decompress_block(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax=decompressed_len or err
    lz4_decompress_block:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15

        test rsi, rsi
        jz .ld_empty

        mov r12, rdi                    // ip
        lea r13, [rdi + rsi]            // iend
        mov r14, rdx                    // op
        lea r15, [rdx + rcx]            // oend
        mov rbp, rdx                    // dst_base

    .ld_loop:
        cmp r12, r13
        jae .ld_done

        // Read token
        movzx ebx, byte [r12]
        inc r12
        mov eax, ebx
        shr eax, 4                      // lit_len = token >> 4
        cmp eax, 15
        jne .ld_lit_copy
    .ld_lit_ext:
        cmp r12, r13
        jae .ld_trunc
        movzx ecx, byte [r12]
        inc r12
        add rax, rcx
        cmp ecx, 255
        je .ld_lit_ext

    .ld_lit_copy:
        // Bounds check input & output
        mov r8, r13
        sub r8, r12
        cmp rax, r8
        ja .ld_trunc
        mov r8, r15
        sub r8, r14
        cmp rax, r8
        ja .ld_buf_small
        test rax, rax
        jz .ld_after_lit
        mov rcx, rax
    .ld_lc_lp:
        mov r8b, byte [r12]
        mov byte [r14], r8b
        inc r12
        inc r14
        dec rcx
        jnz .ld_lc_lp

    .ld_after_lit:
        // If input exhausted after literals, this was the final sequence -> done!
        cmp r12, r13
        jae .ld_done

        // Read 2-byte little-endian match offset
        lea rax, [r12 + 2]
        cmp rax, r13
        ja .ld_trunc
        movzx r9d, word [r12]
        add r12, 2
        test r9d, r9d
        jz .ld_invalid
        mov r8, r14
        sub r8, rbp                     // produced so far
        cmp r9, r8
        ja .ld_invalid

        // Decode match length = (token & 15) + 4 + extra
        mov eax, ebx
        and eax, 0x0f
        cmp eax, 15
        jne .ld_ml_add4
    .ld_ml_ext:
        cmp r12, r13
        jae .ld_trunc
        movzx ecx, byte [r12]
        inc r12
        add rax, rcx
        cmp ecx, 255
        je .ld_ml_ext
    .ld_ml_add4:
        add rax, LZ4_MIN_MATCH

        // Bounds check output for match copy
        mov r8, r15
        sub r8, r14
        cmp rax, r8
        ja .ld_buf_small

        // Copy match bytes from [r14 - r9] to [r14] (handles overlap safely byte-by-byte)
        mov r10, r14
        sub r10, r9
        mov rcx, rax
    .ld_mc_lp:
        mov r8b, byte [r10]
        mov byte [r14], r8b
        inc r10
        inc r14
        dec rcx
        jnz .ld_mc_lp
        jmp .ld_loop

    .ld_done:
        mov rax, r14
        sub rax, rbp
        jmp .ld_ret
    .ld_empty:
        xor eax, eax
        jmp .ld_ret
    .ld_trunc:
        mov rax, fmt.KTR_ERR_TRUNCATED
        jmp .ld_ret
    .ld_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        jmp .ld_ret
    .ld_invalid:
        mov rax, fmt.KTR_ERR_INVALID
    .ld_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
