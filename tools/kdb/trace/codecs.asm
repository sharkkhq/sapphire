// tools/kdb/trace/codecs.asm — Layer 1: KTR v1 columnar batch codecs (RAW, RLE, zigzag+LEB128 delta)
// Dependencies: tools/kdb/api/event.asm, tools/kdb/trace/format.asm (zero OS calls)
// Regions: rodata, text

import "../api/event.asm" as ev
import "format.asm" as fmt

if_arch x86
    bits 64
end

if_arch x86_64
    contract uleb128_encode
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract uleb128_decode
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, r8, r9, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract zigzag_encode
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract zigzag_decode
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract columns_encode
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 168
        stack_net 0
    end
    contract columns_decode
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
end

// Column specification table: 10 entries x 8 bytes = (field_off:u16, width_bytes:u16, pref_codec:u16, pad:u16)
region rodata, align=8
ktr_col_spec:
    word ev.KtrEvent.kind,          2, fmt.KTR_CODEC_RLE,          0
    word ev.KtrEvent.evidence_flags,2, fmt.KTR_CODEC_RLE,          0
    word ev.KtrEvent.source_seq,    8, fmt.KTR_CODEC_VARINT_DELTA, 0
    word ev.KtrEvent.local_tick,    8, fmt.KTR_CODEC_VARINT_DELTA, 0
    word ev.KtrEvent.actor_id,      4, fmt.KTR_CODEC_RLE,          0
    word ev.KtrEvent.addr_space_id, 4, fmt.KTR_CODEC_RLE,          0
    word ev.KtrEvent.pc,            8, fmt.KTR_CODEC_VARINT_DELTA, 0
    word ev.KtrEvent.addr,          8, fmt.KTR_CODEC_VARINT_DELTA, 0
    word ev.KtrEvent.value,         8, fmt.KTR_CODEC_VARINT_DELTA, 0
    word ev.KtrEvent.aux,           8, fmt.KTR_CODEC_VARINT_DELTA, 0
end

region text, align=16
if_arch x86_64
    // uleb128_encode(rdi=val, rsi=out_ptr, rdx=out_cap) -> rax=bytes_written or KTR_ERR_BUF_SMALL
    uleb128_encode:
        xor eax, eax
    .enc_loop:
        cmp rax, rdx
        jae .enc_overflow
        mov rcx, rdi
        and cl, 0x7f
        shr rdi, 7
        test rdi, rdi
        jz .enc_last
        or cl, 0x80
        mov byte [rsi + rax], cl
        inc rax
        jmp .enc_loop
    .enc_last:
        mov byte [rsi + rax], cl
        inc rax
        ret
    .enc_overflow:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        ret

    // uleb128_decode(rdi=in_ptr, rsi=in_end) -> rax=val, rdx=next_ptr (0 on error)
    uleb128_decode:
        xor eax, eax
        xor ecx, ecx
    .dec_loop:
        cmp rdi, rsi
        jae .dec_fail
        cmp ecx, 64
        jae .dec_fail
        movzx r8d, byte [rdi]
        inc rdi
        mov r9, r8
        and r9, 0x7f
        shl r9, cl
        or rax, r9
        test r8b, 0x80
        jz .dec_ok
        add ecx, 7
        jmp .dec_loop
    .dec_ok:
        mov rdx, rdi
        ret
    .dec_fail:
        xor eax, eax
        xor edx, edx
        ret

    // zigzag_encode(rdi=i64) -> rax=u64
    zigzag_encode:
        mov rax, rdi
        mov rcx, rdi
        shl rax, 1
        sar rcx, 63
        xor rax, rcx
        ret

    // zigzag_decode(rdi=u64) -> rax=i64
    zigzag_decode:
        mov rax, rdi
        mov rcx, rdi
        shr rax, 1
        and rcx, 1
        neg rcx
        xor rax, rcx
        ret

    // columns_encode(rdi=events, rsi=count, rdx=codec_mode, rcx=out_buf, r8=out_cap) -> rax=stored_bytes or err
    columns_encode:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 64
        // Local stack frame:
        // [rsp+0]  = events ptr
        // [rsp+8]  = count
        // [rsp+16] = codec_mode
        // [rsp+24] = out_buf base
        // [rsp+32] = out_cap
        // [rsp+40] = cur_off
        // [rsp+48] = col_idx
        // [rsp+56] = col_start_off
        mov qword [rsp + 0], rdi
        mov qword [rsp + 8], rsi
        mov qword [rsp + 16], rdx
        mov qword [rsp + 24], rcx
        mov qword [rsp + 32], r8

        cmp rdx, fmt.KTR_CODEC_RAW
        je .ce_raw_all
        cmp rdx, fmt.KTR_CODEC_COLUMNAR
        ja .ce_bad_codec

        // Columnar header: 16B KtrColBatchHdr + 10*16B KtrColDesc = 176 bytes
        mov rax, fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE
        cmp r8, rax
        jb .ce_buf_small

        // Write KtrColBatchHdr
        mov dword [rcx + fmt.KtrColBatchHdr.num_events], esi
        mov word  [rcx + fmt.KtrColBatchHdr.num_cols], fmt.KTR_NUM_COLS
        mov word  [rcx + fmt.KtrColBatchHdr.restart_stride], 256
        mov dword [rcx + fmt.KtrColBatchHdr.flags], 0
        mov dword [rcx + fmt.KtrColBatchHdr.reserved], 0
        mov qword [rsp + 40], rax
        mov qword [rsp + 48], 0

    .ce_col_loop:
        mov rbx, qword [rsp + 48]
        cmp rbx, fmt.KTR_NUM_COLS
        jae .ce_done

        // Load col spec: r12=field_off, r13=width_bytes, r14=pref_codec
        lea rax, [rel ktr_col_spec]
        movzx r12d, word [rax + rbx * 8 + 0]
        movzx r13d, word [rax + rbx * 8 + 2]
        movzx r14d, word [rax + rbx * 8 + 4]

        // Filter preferred codec by requested codec_mode
        mov rax, qword [rsp + 16]
        cmp rax, fmt.KTR_CODEC_RLE
        jne .ce_chk_vd
        cmp r14d, fmt.KTR_CODEC_RLE
        je .ce_use_codec
        mov r14d, fmt.KTR_CODEC_RAW
        jmp .ce_use_codec
    .ce_chk_vd:
        cmp rax, fmt.KTR_CODEC_VARINT_DELTA
        jne .ce_use_codec
        cmp r14d, fmt.KTR_CODEC_VARINT_DELTA
        je .ce_use_codec
        mov r14d, fmt.KTR_CODEC_RAW

    .ce_use_codec:
        mov rax, qword [rsp + 40]
        mov qword [rsp + 56], rax       // col_start_off

        // raw_bytes = count * width_bytes -> rbp
        mov rax, qword [rsp + 8]
        mul r13
        mov rbp, rax
        test rbp, rbp
        jz .ce_col_empty

        cmp r14d, fmt.KTR_CODEC_RLE
        je .ce_try_rle
        cmp r14d, fmt.KTR_CODEC_VARINT_DELTA
        je .ce_try_vdelta
        jmp .ce_write_raw

    .ce_col_empty:
        xor r14d, r14d                  // RAW, 0 bytes
        xor r15d, r15d
        jmp .ce_record_desc

    // ---- Try RLE (width 2 or 4) ----
    .ce_try_rle:
        mov r15, qword [rsp + 40]       // write cursor offset
        mov r10, qword [rsp + 0]        // events base
        add r10, r12                    // &events[0].field
        mov r11, qword [rsp + 8]        // remaining events
        mov r9, qword [rsp + 24]        // out_buf
        mov r8, qword [rsp + 32]        // out_cap
        // Limit RLE output to raw_bytes so we bail early & fall back to RAW if larger
        mov rax, qword [rsp + 56]
        add rax, rbp                    // max_rle_end = col_start_off + raw_bytes
        cmp rax, r8
        cmova rax, r8
        mov r8, rax                     // effective cap for RLE attempt
    .ce_rle_run:
        test r11, r11
        jz .ce_rle_ok
        // Read current value into rcx
        cmp r13d, 2
        je .ce_rle_ld2
        mov ecx, dword [r10]
        jmp .ce_rle_cnt
    .ce_rle_ld2:
        movzx ecx, word [r10]
    .ce_rle_cnt:
        mov rdx, 1
        add r10, ev.KtrEvent.SIZE
        dec r11
    .ce_rle_same:
        test r11, r11
        jz .ce_rle_emit
        cmp r13d, 2
        je .ce_rle_cmp2
        cmp ecx, dword [r10]
        jne .ce_rle_emit
        jmp .ce_rle_adv
    .ce_rle_cmp2:
        movzx eax, word [r10]
        cmp ecx, eax
        jne .ce_rle_emit
    .ce_rle_adv:
        inc rdx
        add r10, ev.KtrEvent.SIZE
        dec r11
        jmp .ce_rle_same
    .ce_rle_emit:
        // Encode run_len (rdx) as ULEB128 into [r9 + r15 .. r8)
        mov rdi, rdx
        lea rsi, [r9 + r15]
        mov rdx, r8
        sub rdx, r15
        jbe .ce_rle_fallback
        push rcx
        push r8
        push r9
        push r10
        push r11
        call uleb128_encode
        pop r11
        pop r10
        pop r9
        pop r8
        pop rcx
        test rax, rax
        js .ce_rle_fallback
        add r15, rax
        // Check room for value (r13 bytes)
        lea rax, [r15 + r13]
        cmp rax, r8
        ja .ce_rle_fallback
        cmp r13d, 2
        je .ce_rle_st2
        mov dword [r9 + r15], ecx
        add r15, 4
        jmp .ce_rle_run
    .ce_rle_st2:
        mov word [r9 + r15], cx
        add r15, 2
        jmp .ce_rle_run
    .ce_rle_ok:
        mov rax, r15
        sub rax, qword [rsp + 56]
        cmp rax, rbp
        jae .ce_rle_fallback
        mov qword [rsp + 40], r15
        mov r15, rax                    // stored_bytes
        jmp .ce_record_desc
    .ce_rle_fallback:
        mov r14d, fmt.KTR_CODEC_RAW
        jmp .ce_write_raw

    // ---- Try VARINT_DELTA (width 8) ----
    .ce_try_vdelta:
        mov r15, qword [rsp + 40]       // write cursor offset
        mov r9, qword [rsp + 24]        // out_buf
        mov r8, qword [rsp + 32]        // out_cap
        mov rax, qword [rsp + 56]
        add rax, rbp                    // col_start_off + raw_bytes
        cmp rax, r8
        cmova rax, r8
        mov r8, rax                     // cap = min(out_cap, col_start + raw_bytes)

        lea rax, [r15 + 8]
        cmp rax, r8
        ja .ce_vd_fallback

        mov r10, qword [rsp + 0]
        add r10, r12                    // &events[0].field
        mov r11, qword [rsp + 8]        // count
        mov rcx, qword [r10]            // prev = val[0]
        mov qword [r9 + r15], rcx
        add r15, 8
        add r10, ev.KtrEvent.SIZE
        dec r11
    .ce_vd_loop:
        test r11, r11
        jz .ce_vd_ok
        mov rax, qword [r10]            // cur
        mov rdi, rax
        sub rdi, rcx                    // delta = cur - prev
        mov rcx, rax                    // prev = cur
        // Inline zigzag: (rdi << 1) ^ (rdi >> 63)
        mov rdx, rdi
        shl rdi, 1
        sar rdx, 63
        xor rdi, rdx
        // Inline ULEB128 write into [r9 + r15 .. r8)
    .ce_vd_uleb:
        cmp r15, r8
        jae .ce_vd_fallback
        mov al, dil
        and al, 0x7f
        shr rdi, 7
        test rdi, rdi
        jz .ce_vd_uleb_last
        or al, 0x80
        mov byte [r9 + r15], al
        inc r15
        jmp .ce_vd_uleb
    .ce_vd_uleb_last:
        mov byte [r9 + r15], al
        inc r15
        add r10, ev.KtrEvent.SIZE
        dec r11
        jmp .ce_vd_loop
    .ce_vd_ok:
        mov rax, r15
        sub rax, qword [rsp + 56]
        cmp rax, rbp
        jae .ce_vd_fallback
        mov qword [rsp + 40], r15
        mov r15, rax                    // stored_bytes
        jmp .ce_record_desc
    .ce_vd_fallback:
        mov r14d, fmt.KTR_CODEC_RAW

    // ---- Write RAW column ----
    .ce_write_raw:
        mov r15, qword [rsp + 56]       // rewind to col_start_off
        lea rax, [r15 + rbp]
        cmp rax, qword [rsp + 32]
        ja .ce_buf_small
        mov r9, qword [rsp + 24]
        add r9, r15                     // dst
        mov r10, qword [rsp + 0]
        add r10, r12                    // src
        mov r11, qword [rsp + 8]        // count
        cmp r13d, 2
        je .ce_raw_2
        cmp r13d, 4
        je .ce_raw_4
    .ce_raw_8:
        mov rax, qword [r10]
        mov qword [r9], rax
        add r9, 8
        add r10, ev.KtrEvent.SIZE
        dec r11
        jnz .ce_raw_8
        jmp .ce_raw_done
    .ce_raw_4:
        mov eax, dword [r10]
        mov dword [r9], eax
        add r9, 4
        add r10, ev.KtrEvent.SIZE
        dec r11
        jnz .ce_raw_4
        jmp .ce_raw_done
    .ce_raw_2:
        movzx eax, word [r10]
        mov word [r9], ax
        add r9, 2
        add r10, ev.KtrEvent.SIZE
        dec r11
        jnz .ce_raw_2
    .ce_raw_done:
        mov rax, qword [rsp + 56]
        add rax, rbp
        mov qword [rsp + 40], rax
        mov r15, rbp                    // stored_bytes = raw_bytes

    .ce_record_desc:
        // Write KtrColDesc[rbx] at out_buf + 16 + rbx*16
        mov r9, qword [rsp + 24]
        mov rax, rbx
        shl rax, 4
        add rax, fmt.KtrColBatchHdr.SIZE
        mov word  [r9 + rax + fmt.KtrColDesc.col_id], bx
        mov word  [r9 + rax + fmt.KtrColDesc.col_codec], r14w
        mov edx, dword [rsp + 56]
        mov dword [r9 + rax + fmt.KtrColDesc.col_offset], edx
        mov dword [r9 + rax + fmt.KtrColDesc.col_stored_bytes], r15d
        mov dword [r9 + rax + fmt.KtrColDesc.col_raw_bytes], ebp

        add qword [rsp + 48], 1
        jmp .ce_col_loop

    // ---- Whole-chunk RAW codec (codec_mode == 0) ----
    .ce_raw_all:
        mov rax, rsi
        shl rax, 6                      // count * 64
        cmp rax, r8
        ja .ce_buf_small
        test rax, rax
        jz .ce_ret
        mov r9, rax
        mov r10, rcx                    // dst
        mov r11, rdi                    // src
        shr r9, 3                       // qwords
    .ce_ra_copy:
        mov rdx, qword [r11]
        mov qword [r10], rdx
        add r11, 8
        add r10, 8
        dec r9
        jnz .ce_ra_copy
        jmp .ce_ret

    .ce_done:
        mov rax, qword [rsp + 40]
        jmp .ce_ret
    .ce_bad_codec:
        mov rax, fmt.KTR_ERR_BAD_CODEC
        jmp .ce_ret
    .ce_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
    .ce_ret:
        add rsp, 64
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // columns_decode(rdi=in_buf, rsi=in_len, rdx=codec_mode, rcx=source_id, r8=out_events, r9=max_events) -> rax=count or err
    columns_decode:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 64
        // [rsp+0]  = in_buf
        // [rsp+8]  = in_len
        // [rsp+16] = source_id
        // [rsp+24] = out_events
        // [rsp+32] = num_events
        // [rsp+40] = col_idx
        mov qword [rsp + 0], rdi
        mov qword [rsp + 8], rsi
        mov qword [rsp + 16], rcx
        mov qword [rsp + 24], r8

        cmp rdx, fmt.KTR_CODEC_RAW
        je .cd_raw_all
        cmp rdx, fmt.KTR_CODEC_COLUMNAR
        ja .cd_bad_codec

        // Validate columnar header size
        mov rax, fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE
        cmp rsi, rax
        jb .cd_truncated

        mov eax, dword [rdi + fmt.KtrColBatchHdr.num_events]
        cmp rax, r9
        ja .cd_buf_small
        movzx edx, word [rdi + fmt.KtrColBatchHdr.num_cols]
        cmp edx, fmt.KTR_NUM_COLS
        jne .cd_invalid
        mov qword [rsp + 32], rax

        // Populate source_id in every output event
        test rax, rax
        jz .cd_done
        mov r10, r8
        mov r11, rax
        mov edx, ecx
    .cd_fill_src:
        mov dword [r10 + ev.KtrEvent.source_id], edx
        add r10, ev.KtrEvent.SIZE
        dec r11
        jnz .cd_fill_src

        mov qword [rsp + 40], 0
    .cd_col_loop:
        mov rbx, qword [rsp + 40]
        cmp rbx, fmt.KTR_NUM_COLS
        jae .cd_done

        // Read KtrColDesc[rbx]
        mov r9, qword [rsp + 0]
        mov rax, rbx
        shl rax, 4
        add rax, fmt.KtrColBatchHdr.SIZE
        movzx r14d, word [r9 + rax + fmt.KtrColDesc.col_codec]
        mov edx, dword [r9 + rax + fmt.KtrColDesc.col_offset]
        mov ecx, dword [r9 + rax + fmt.KtrColDesc.col_stored_bytes]

        // Bounds check: col_offset + col_stored_bytes <= in_len
        lea r15, [rdx + rcx]
        cmp r15, qword [rsp + 8]
        ja .cd_truncated

        // Load col spec: r12=field_off, r13=width_bytes
        lea rax, [rel ktr_col_spec]
        movzx r12d, word [rax + rbx * 8 + 0]
        movzx r13d, word [rax + rbx * 8 + 2]

        lea r10, [r9 + rdx]             // src ptr
        lea r15, [r10 + rcx]            // src end
        mov rbp, qword [rsp + 24]
        add rbp, r12                    // &out_events[0].field
        mov r11, qword [rsp + 32]       // remaining events

        cmp r14d, fmt.KTR_CODEC_RAW
        je .cd_dec_raw
        cmp r14d, fmt.KTR_CODEC_RLE
        je .cd_dec_rle
        cmp r14d, fmt.KTR_CODEC_VARINT_DELTA
        je .cd_dec_vdelta
        jmp .cd_bad_codec

    .cd_dec_raw:
        mov rax, r11
        mul r13
        cmp rcx, rax
        jb .cd_truncated
        cmp r13d, 2
        je .cd_raw_2
        cmp r13d, 4
        je .cd_raw_4
    .cd_raw_8:
        mov rax, qword [r10]
        mov qword [rbp], rax
        add r10, 8
        add rbp, ev.KtrEvent.SIZE
        dec r11
        jnz .cd_raw_8
        jmp .cd_next_col
    .cd_raw_4:
        mov eax, dword [r10]
        mov dword [rbp], eax
        add r10, 4
        add rbp, ev.KtrEvent.SIZE
        dec r11
        jnz .cd_raw_4
        jmp .cd_next_col
    .cd_raw_2:
        movzx eax, word [r10]
        mov word [rbp], ax
        add r10, 2
        add rbp, ev.KtrEvent.SIZE
        dec r11
        jnz .cd_raw_2
        jmp .cd_next_col

    .cd_dec_rle:
        test r11, r11
        jz .cd_next_col
        mov rdi, r10
        mov rsi, r15
        call uleb128_decode
        test rdx, rdx
        jz .cd_truncated
        mov r10, rdx                    // next src ptr
        mov rcx, rax                    // run_len
        test rcx, rcx
        jz .cd_invalid
        cmp rcx, r11
        ja .cd_invalid
        lea rax, [r10 + r13]
        cmp rax, r15
        ja .cd_truncated
        cmp r13d, 2
        je .cd_rle_2
        mov eax, dword [r10]
        add r10, 4
        sub r11, rcx
    .cd_rle_fill4:
        mov dword [rbp], eax
        add rbp, ev.KtrEvent.SIZE
        dec rcx
        jnz .cd_rle_fill4
        jmp .cd_dec_rle
    .cd_rle_2:
        movzx eax, word [r10]
        add r10, 2
        sub r11, rcx
    .cd_rle_fill2:
        mov word [rbp], ax
        add rbp, ev.KtrEvent.SIZE
        dec rcx
        jnz .cd_rle_fill2
        jmp .cd_dec_rle

    .cd_dec_vdelta:
        cmp r13d, 8
        jne .cd_invalid
        lea rax, [r10 + 8]
        cmp rax, r15
        ja .cd_truncated
        mov r8, qword [r10]             // prev = first value
        add r10, 8
        mov qword [rbp], r8
        add rbp, ev.KtrEvent.SIZE
        dec r11
    .cd_vd_loop:
        test r11, r11
        jz .cd_next_col
        // Inline ULEB128 decode from [r10 .. r15)
        xor eax, eax
        xor ecx, ecx
    .cd_vd_uleb:
        cmp r10, r15
        jae .cd_truncated
        cmp ecx, 64
        jae .cd_invalid
        movzx edx, byte [r10]
        inc r10
        mov r9, rdx
        and r9, 0x7f
        shl r9, cl
        or rax, r9
        test dl, 0x80
        jz .cd_vd_uz
        add ecx, 7
        jmp .cd_vd_uleb
    .cd_vd_uz:
        // Inline zigzag decode: (rax >> 1) ^ -(rax & 1)
        mov rdx, rax
        shr rax, 1
        and rdx, 1
        neg rdx
        xor rax, rdx
        add r8, rax
        mov qword [rbp], r8
        add rbp, ev.KtrEvent.SIZE
        dec r11
        jmp .cd_vd_loop

    .cd_next_col:
        add qword [rsp + 40], 1
        jmp .cd_col_loop

    // ---- Whole-chunk RAW decode ----
    .cd_raw_all:
        test rsi, 63
        jnz .cd_truncated
        mov rax, rsi
        shr rax, 6
        cmp rax, r9
        ja .cd_buf_small
        test rax, rax
        jz .cd_ret
        mov r10, r8
        mov r11, rdi
        mov rcx, rsi
        shr rcx, 3
    .cd_ra_copy:
        mov rdx, qword [r11]
        mov qword [r10], rdx
        add r11, 8
        add r10, 8
        dec rcx
        jnz .cd_ra_copy
        jmp .cd_ret

    .cd_done:
        mov rax, qword [rsp + 32]
        jmp .cd_ret
    .cd_bad_codec:
        mov rax, fmt.KTR_ERR_BAD_CODEC
        jmp .cd_ret
    .cd_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        jmp .cd_ret
    .cd_truncated:
        mov rax, fmt.KTR_ERR_TRUNCATED
        jmp .cd_ret
    .cd_invalid:
        mov rax, fmt.KTR_ERR_INVALID
    .cd_ret:
        add rsp, 64
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
