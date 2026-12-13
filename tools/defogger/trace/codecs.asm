// tools/defogger/trace/codecs.asm — Layer 1: KTR v1 columnar batch codecs (RAW, RLE, zigzag+LEB128 delta)
// Dependencies: tools/defogger/api/event.asm, tools/defogger/trace/format.asm (zero OS calls)
// Regions: rodata, text

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/lz4.asm" as lz4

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
        stack_max 4384
        stack_net 0
    end
    contract columns_decode
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract columns_seek_u64_col
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r9..r11, flags
        stack_max 8
        stack_net 0
    end
    contract columns_decode_one_col
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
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
        sub rsp, 80
        // Local stack frame:
        // [rsp+0]  = events ptr
        // [rsp+8]  = count
        // [rsp+16] = codec_mode
        // [rsp+24] = out_buf base
        // [rsp+32] = out_cap
        // [rsp+40] = cur_off
        // [rsp+48] = col_idx
        // [rsp+56] = col_start_off
        // [rsp+64] = skip_count
        // [rsp+72] = ev_idx / scratch
        mov qword [rsp + 0], rdi
        mov qword [rsp + 8], rsi
        mov qword [rsp + 16], rdx
        mov qword [rsp + 24], rcx
        mov qword [rsp + 32], r8

        test rdx, rdx
        je .ce_raw_all
        cmp rdx, fmt.KTR_CODEC_LZ4
        je .ce_lz4
        cmp rdx, fmt.KTR_CODEC_COLUMNAR
        ja .ce_bad_codec

        // Compute skip_count = (count + 127) >> 7 (0 when count == 0)
        xor eax, eax
        test rsi, rsi
        jz .ce_have_sc
        lea rax, [rsi + fmt.KTR_DEFAULT_SKIP_STRIDE - 1]
        shr rax, 7
    .ce_have_sc:
        mov qword [rsp + 64], rax

        // Columnar header: 16B KtrColBatchHdr + 10*16B KtrColDesc + skip_count*64B KtrColSkipEntry
        mov r9, rax
        shl r9, 6                       // skip_count * 64
        add r9, fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE
        cmp r8, r9
        jb .ce_buf_small

        // Write KtrColBatchHdr
        mov dword [rcx + fmt.KtrColBatchHdr.num_events], esi
        mov word  [rcx + fmt.KtrColBatchHdr.num_cols], fmt.KTR_NUM_COLS
        mov word  [rcx + fmt.KtrColBatchHdr.restart_stride], fmt.KTR_DEFAULT_SKIP_STRIDE
        xor edx, edx
        test rax, rax
        jz .ce_no_skip_flg
        mov edx, fmt.KTR_BATCH_HAS_SKIP | fmt.KTR_BATCH_HAS_SKIP_META
        cmp qword [rsp + 16], fmt.KTR_CODEC_COLUMNAR
        jne .ce_no_skip_flg
        or edx, fmt.KTR_BATCH_BLOCK_INTERLEAVED
    .ce_no_skip_flg:
        mov dword [rcx + fmt.KtrColBatchHdr.flags], edx
        mov dword [rcx + fmt.KtrColBatchHdr.skip_count], eax
        mov qword [rsp + 40], r9
        mov qword [rsp + 48], 0

        // Populate skip_table[s].first_seq, first_tick, kind_mask, write_bloom
        test rax, rax
        jz .ce_col_loop
        lea r10, [rcx + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE]
        mov r11, rdi                    // events[s * 128]
        mov r12, rax                    // remaining skip entries
        mov r13, qword [rsp + 8]        // remaining total events
    .ce_init_skip:
        mov rdx, qword [r11 + ev.KtrEvent.source_seq]
        mov qword [r10 + fmt.KtrColSkipEntry.first_seq], rdx
        mov rdx, qword [r11 + ev.KtrEvent.local_tick]
        mov qword [r10 + fmt.KtrColSkipEntry.first_tick], rdx
        mov r14d, fmt.KTR_DEFAULT_SKIP_STRIDE
        cmp r13, r14
        cmovb r14, r13                  // blk_cnt = min(128, remaining)
        sub r13, r14
        xor ebx, ebx                    // kind_mask
        xor ebp, ebp                    // write_bloom
        mov r15, r11                    // cur event ptr
        mov r9, r14                     // loop counter
    .ce_sk_ev:
        movzx ecx, word [r15 + ev.KtrEvent.kind]
        cmp ecx, 32
        jae .ce_sk_chk_wr
        mov eax, 1
        shl eax, cl
        or ebx, eax
    .ce_sk_chk_wr:
        cmp ecx, ev.EVT_MEM_ACCESS
        jne .ce_sk_ev_nx
        test word [r15 + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
        jz .ce_sk_ev_nx
        mov rax, qword [r15 + ev.KtrEvent.addr]
        mov edx, dword [r15 + ev.KtrEvent.aux]
        test edx, edx
        jnz .ce_sk_hsz
        mov edx, 1
    .ce_sk_hsz:
        cmp edx, 256
        ja .ce_sk_bloom_all
        lea r8, [rax + rdx - 1]         // last byte
        and rax, -8                     // first 8-byte word
        and r8, -8                      // last 8-byte word
    .ce_sk_wlp:
        mov rcx, rax
        shr rcx, 3
        mov rdx, rax
        shr rdx, 9
        xor rcx, rdx
        and ecx, 31
        mov edx, 1
        shl edx, cl
        or ebp, edx
        cmp rax, r8
        jae .ce_sk_ev_nx
        add rax, 8
        jmp .ce_sk_wlp
    .ce_sk_bloom_all:
        mov ebp, 0xffffffff
    .ce_sk_ev_nx:
        add r15, ev.KtrEvent.SIZE
        dec r9
        jnz .ce_sk_ev
        mov dword [r10 + fmt.KtrColSkipEntry.kind_mask], ebx
        mov dword [r10 + fmt.KtrColSkipEntry.write_bloom], ebp
        add r10, fmt.KtrColSkipEntry.SIZE
        add r11, fmt.KTR_DEFAULT_SKIP_STRIDE * ev.KtrEvent.SIZE
        dec r12
        jnz .ce_init_skip

        // For v1.2 KTR_CODEC_COLUMNAR, emit block-interleaved layout (all 10 cols of each 128-ev block contiguous)
        cmp qword [rsp + 16], fmt.KTR_CODEC_COLUMNAR
        je .ce_interleaved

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
        xor r14d, r14d
        jmp .ce_use_codec
    .ce_chk_vd:
        cmp rax, fmt.KTR_CODEC_VARINT_DELTA
        jne .ce_use_codec
        cmp r14d, fmt.KTR_CODEC_VARINT_DELTA
        je .ce_use_codec
        xor r14d, r14d

    .ce_use_codec:
        mov rax, qword [rsp + 40]
        mov qword [rsp + 56], rax       // col_start_off

        // raw_bytes = count * width_bytes -> rbp
        mov rbp, qword [rsp + 8]
        imul rbp, r13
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

    // ---- Try RLE (width 2 or 4), breaking runs at 128-event skip boundaries ----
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
        mov qword [rsp + 72], 0         // ev_idx = 0
    .ce_rle_run:
        test r11, r11
        jz .ce_rle_ok
        // Record skip offset if (ev_idx & 127) == 0
        mov rax, qword [rsp + 72]
        test eax, fmt.KTR_DEFAULT_SKIP_STRIDE - 1
        jnz .ce_rle_no_sk
        shr rax, 7
        shl rax, 6                      // skip_idx * 64
        add rax, r9
        mov rdx, r15
        sub rdx, qword [rsp + 56]       // relative offset in col stream
        mov dword [rax + rbx * 4 + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE + fmt.KtrColSkipEntry.col_off], edx
    .ce_rle_no_sk:
        // Compute max run length in current 128-event skip block: blk_rem = 128 - (ev_idx & 127)
        mov rax, qword [rsp + 72]
        and eax, fmt.KTR_DEFAULT_SKIP_STRIDE - 1
        mov edi, fmt.KTR_DEFAULT_SKIP_STRIDE
        sub rdi, rax                    // blk_rem (>= 1)
        // Read current value into rcx
        cmp r13d, 2
        je .ce_rle_ld2
        mov ecx, dword [r10]
        jmp .ce_rle_cnt
    .ce_rle_ld2:
        movzx ecx, word [r10]
    .ce_rle_cnt:
        mov edx, 1
        add r10, ev.KtrEvent.SIZE
        dec r11
        dec rdi
    .ce_rle_same:
        test r11, r11
        jz .ce_rle_emit
        test rdi, rdi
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
        dec rdi
        jmp .ce_rle_same
    .ce_rle_emit:
        add qword [rsp + 72], rdx       // ev_idx += run_len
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
        xor r14d, r14d
        jmp .ce_write_raw

    // ---- Try VARINT_DELTA (width 8), restarting raw u64 at every 128-event skip boundary ----
    .ce_try_vdelta:
        mov r15, qword [rsp + 40]       // write cursor offset
        mov r9, qword [rsp + 24]        // out_buf
        mov r8, qword [rsp + 32]        // out_cap
        mov rax, qword [rsp + 56]
        add rax, rbp                    // col_start_off + raw_bytes
        cmp rax, r8
        cmova rax, r8
        mov r8, rax                     // cap = min(out_cap, col_start + raw_bytes)

        mov r10, qword [rsp + 0]
        add r10, r12                    // &events[0].field
        mov r11, qword [rsp + 8]        // count
        mov qword [rsp + 72], 0         // ev_idx = 0
        xor ecx, ecx                    // prev
    .ce_vd_loop:
        test r11, r11
        jz .ce_vd_ok
        mov rax, qword [rsp + 72]
        test eax, fmt.KTR_DEFAULT_SKIP_STRIDE - 1
        jnz .ce_vd_delta
        // Skip boundary: record col_off and emit raw 8-byte base value
        shr rax, 7
        shl rax, 6
        add rax, r9
        mov rdx, r15
        sub rdx, qword [rsp + 56]
        mov dword [rax + rbx * 4 + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE + fmt.KtrColSkipEntry.col_off], edx
        lea rax, [r15 + 8]
        cmp rax, r8
        ja .ce_vd_fallback
        mov rcx, qword [r10]            // prev = val[ev_idx]
        mov qword [r9 + r15], rcx
        add r15, 8
        add r10, ev.KtrEvent.SIZE
        inc qword [rsp + 72]
        dec r11
        jmp .ce_vd_loop
    .ce_vd_delta:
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
        inc qword [rsp + 72]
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
        xor r14d, r14d

    // ---- Write RAW column (and fill linear skip_table col_off entries) ----
    .ce_write_raw:
        mov r15, qword [rsp + 56]       // rewind to col_start_off
        lea rax, [r15 + rbp]
        cmp rax, qword [rsp + 32]
        ja .ce_buf_small
        // Fill skip_table[s].col_off[rbx] = (s * 128) * width_bytes
        mov rcx, qword [rsp + 64]       // skip_count
        test rcx, rcx
        jz .ce_raw_copy_start
        mov r9, qword [rsp + 24]
        lea r9, [r9 + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE]
        xor edx, edx                    // cur_rel_off = 0
        mov eax, fmt.KTR_DEFAULT_SKIP_STRIDE
        imul rax, r13                   // step = 128 * width_bytes
    .ce_raw_sk:
        mov dword [r9 + fmt.KtrColSkipEntry.col_off + rbx * 4], edx
        add rdx, rax
        add r9, fmt.KtrColSkipEntry.SIZE
        dec rcx
        jnz .ce_raw_sk
    .ce_raw_copy_start:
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

        inc qword [rsp + 48]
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

    // ---- v1.2 Block-Interleaved Columnar Encoder (contiguous ~2.5 KiB per 128-event block) ----
    .ce_interleaved:
        // Initialize KtrColDesc[0..9] with pref_codec
        mov r9, qword [rsp + 24]        // out_buf
        xor ebx, ebx
    .cei_init_desc:
        cmp ebx, fmt.KTR_NUM_COLS
        jae .cei_blk_start
        lea rax, [rel ktr_col_spec]
        movzx r13d, word [rax + rbx * 8 + 2]    // width
        movzx r14d, word [rax + rbx * 8 + 4]    // pref_codec
        mov rdx, rbx
        shl rdx, 4
        add rdx, fmt.KtrColBatchHdr.SIZE
        mov word  [r9 + rdx + fmt.KtrColDesc.col_id], bx
        mov word  [r9 + rdx + fmt.KtrColDesc.col_codec], r14w
        mov dword [r9 + rdx + fmt.KtrColDesc.col_offset], 0
        mov dword [r9 + rdx + fmt.KtrColDesc.col_stored_bytes], 0
        mov rax, qword [rsp + 8]
        imul rax, r13
        mov dword [r9 + rdx + fmt.KtrColDesc.col_raw_bytes], eax
        inc ebx
        jmp .cei_init_desc

    .cei_blk_start:
        mov qword [rsp + 72], 0         // cur_blk = 0
    .cei_blk_lp:
        mov rax, qword [rsp + 72]
        cmp rax, qword [rsp + 64]       // skip_count
        jae .ce_done

        // blk_cnt = min(128, total_count - cur_blk * 128)
        mov rcx, rax
        shl rcx, 7
        mov rdx, qword [rsp + 8]
        sub rdx, rcx
        mov r8d, fmt.KTR_DEFAULT_SKIP_STRIDE
        cmp rdx, r8
        cmova rdx, r8
        mov qword [rsp + 56], rdx       // blk_cnt (1..128)

        mov qword [rsp + 48], 0         // col_id = 0
    .cei_col_lp:
        mov rbx, qword [rsp + 48]
        cmp rbx, fmt.KTR_NUM_COLS
        jae .cei_blk_nx

        lea rax, [rel ktr_col_spec]
        movzx r12d, word [rax + rbx * 8 + 0]    // field_off
        movzx r13d, word [rax + rbx * 8 + 2]    // width
        movzx r14d, word [rax + rbx * 8 + 4]    // pref_codec

        // Record start offset in skip_table[cur_blk].col_off[col_id]
        mov r15, qword [rsp + 40]       // cur_out_off
        mov rbp, qword [rsp + 56]       // blk_cnt
        imul rbp, r13                   // raw_bytes = blk_cnt * width

        // r10 = &events[cur_blk * 128].field
        mov r10, qword [rsp + 72]
        shl r10, 7
        shl r10, 6                      // cur_blk * 128 * 64
        add r10, qword [rsp + 0]
        add r10, r12
        mov r11, qword [rsp + 56]       // remaining = blk_cnt
        mov r9, qword [rsp + 24]        // out_buf

        // Effective cap for compressed attempt: min(out_cap, cur_out_off + raw_bytes)
        lea r8, [r15 + rbp]
        cmp r8, qword [rsp + 32]
        cmova r8, qword [rsp + 32]

        cmp r14d, fmt.KTR_CODEC_RLE
        je .cei_try_rle
        cmp r14d, fmt.KTR_CODEC_VARINT_DELTA
        je .cei_try_vd
        jmp .cei_raw

    .cei_try_rle:
        mov rdi, r15                    // write cursor
    .cei_rle_lp:
        test r11, r11
        jz .cei_rle_ok
        cmp r13d, 2
        je .cei_rle_l2
        mov ecx, dword [r10]
        jmp .cei_rle_c
    .cei_rle_l2:
        movzx ecx, word [r10]
    .cei_rle_c:
        mov edx, 1
        add r10, ev.KtrEvent.SIZE
        dec r11
    .cei_rle_same:
        test r11, r11
        jz .cei_rle_emit
        cmp r13d, 2
        je .cei_rle_cmp2
        cmp ecx, dword [r10]
        jne .cei_rle_emit
        jmp .cei_rle_adv
    .cei_rle_cmp2:
        movzx eax, word [r10]
        cmp eax, ecx
        jne .cei_rle_emit
    .cei_rle_adv:
        inc edx
        add r10, ev.KtrEvent.SIZE
        dec r11
        jmp .cei_rle_same
    .cei_rle_emit:
        push rcx
        push rdi
        mov rdi, rdx                    // val = run_len
        mov rsi, qword [rsp]
        mov rdx, r8
        sub rdx, rsi                    // cap
        add rsi, r9                     // out_ptr
        call uleb128_encode
        pop rdi
        pop rcx
        test rax, rax
        jle .cei_raw
        add rdi, rax
        lea rax, [rdi + r13]
        cmp rax, r8
        ja .cei_raw
        cmp r13d, 2
        je .cei_rle_w2
        mov dword [r9 + rdi], ecx
        add rdi, 4
        jmp .cei_rle_lp
    .cei_rle_w2:
        mov word [r9 + rdi], cx
        add rdi, 2
        jmp .cei_rle_lp
    .cei_rle_ok:
        // Accept RLE if strictly smaller than raw_bytes
        mov rax, rdi
        sub rax, r15
        cmp rax, rbp
        jae .cei_raw
        mov qword [rsp + 40], rdi
        xor edx, edx                    // bit31 = 0 (compressed)
        jmp .cei_rec_off

    .cei_try_vd:
        lea rax, [r15 + 8]
        cmp rax, r8
        ja .cei_raw
        mov rax, qword [r10]
        mov qword [r9 + r15], rax
        mov rcx, rax                    // prev
        lea rdi, [r15 + 8]              // write cursor
        add r10, ev.KtrEvent.SIZE
        dec r11
    .cei_vd_lp:
        test r11, r11
        jz .cei_vd_ok
        mov rax, qword [r10]
        mov rdx, rax
        sub rdx, rcx
        mov rcx, rax
        push rcx
        push rdi
        mov rdi, rdx
        call zigzag_encode
        mov rdi, rax                    // val
        mov rsi, qword [rsp]
        mov rdx, r8
        sub rdx, rsi                    // cap
        add rsi, r9                     // out_ptr
        call uleb128_encode
        pop rdi
        pop rcx
        test rax, rax
        jle .cei_raw
        add rdi, rax
        add r10, ev.KtrEvent.SIZE
        dec r11
        jmp .cei_vd_lp
    .cei_vd_ok:
        mov rax, rdi
        sub rax, r15
        cmp rax, rbp
        jae .cei_raw
        mov qword [rsp + 40], rdi
        xor edx, edx                    // bit31 = 0 (compressed)
        jmp .cei_rec_off

    .cei_raw:
        lea rax, [r15 + rbp]
        cmp rax, qword [rsp + 32]
        ja .ce_buf_small
        mov r10, qword [rsp + 72]
        shl r10, 13                     // cur_blk * 128 * 64
        add r10, qword [rsp + 0]
        add r10, r12
        mov r11, qword [rsp + 56]       // blk_cnt
        lea rdi, [r9 + r15]
        cmp r13d, 2
        je .cei_raw2
        cmp r13d, 4
        je .cei_raw4
    .cei_raw8:
        mov rax, qword [r10]
        mov qword [rdi], rax
        add rdi, 8
        add r10, ev.KtrEvent.SIZE
        dec r11
        jnz .cei_raw8
        jmp .cei_raw_done
    .cei_raw4:
        mov eax, dword [r10]
        mov dword [rdi], eax
        add rdi, 4
        add r10, ev.KtrEvent.SIZE
        dec r11
        jnz .cei_raw4
        jmp .cei_raw_done
    .cei_raw2:
        movzx eax, word [r10]
        mov word [rdi], ax
        add rdi, 2
        add r10, ev.KtrEvent.SIZE
        dec r11
        jnz .cei_raw2
    .cei_raw_done:
        add r15, rbp
        mov qword [rsp + 40], r15
        sub r15, rbp
        mov edx, 0x80000000             // bit31 = 1 (RAW fallback for this block+col)

    .cei_rec_off:
        // If single-block chunk (skip_count == 1), also populate KtrColDesc[rbx] for v1.0 compat
        cmp qword [rsp + 64], 1
        jne .cei_rec_skip
        mov rax, rbx
        shl rax, 4
        add rax, fmt.KtrColBatchHdr.SIZE
        mov dword [r9 + rax + fmt.KtrColDesc.col_offset], r15d
        mov rcx, qword [rsp + 40]
        sub rcx, r15
        mov dword [r9 + rax + fmt.KtrColDesc.col_stored_bytes], ecx
        test edx, edx
        jz .cei_rec_skip
        mov word [r9 + rax + fmt.KtrColDesc.col_codec], 0
    .cei_rec_skip:
        mov rax, qword [rsp + 72]       // cur_blk
        shl rax, 6
        add rax, r9
        or edx, r15d
        mov dword [rax + rbx * 4 + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE + fmt.KtrColSkipEntry.col_off], edx
        inc qword [rsp + 48]
        jmp .cei_col_lp

    .cei_blk_nx:
        inc qword [rsp + 72]
        jmp .cei_blk_lp
    .ce_lz4:
        cmp r8, 4
        jb .ce_buf_small
        mov dword [rcx], esi            // num_events
        mov rdi, qword [rsp + 0]
        mov rsi, qword [rsp + 8]
        shl rsi, 6                      // count * 64
        lea rdx, [rcx + 4]
        lea rcx, [r8 - 4]
        call lz4.lz4_compress_block
        test rax, rax
        js .ce_ret
        add rax, 4
        jmp .ce_ret
    .ce_bad_codec:
        mov rax, fmt.KTR_ERR_BAD_CODEC
        jmp .ce_ret
    .ce_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
    .ce_ret:
        add rsp, 80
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
        sub rsp, 80
        // [rsp+0]  = in_buf
        // [rsp+8]  = in_len
        // [rsp+16] = source_id
        // [rsp+24] = out_events
        // [rsp+32] = num_events
        // [rsp+40] = col_idx
        // [rsp+48] = batch_flags
        // [rsp+56] = restart_stride
        mov qword [rsp + 0], rdi
        mov qword [rsp + 8], rsi
        mov qword [rsp + 16], rcx
        mov qword [rsp + 24], r8

        test rdx, rdx
        je .cd_raw_all
        cmp rdx, fmt.KTR_CODEC_LZ4
        je .cd_lz4
        cmp rdx, fmt.KTR_CODEC_COLUMNAR
        ja .cd_bad_codec

        // Validate columnar header size
        mov eax, fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE
        cmp rsi, rax
        jb .cd_truncated

        mov eax, dword [rdi + fmt.KtrColBatchHdr.num_events]
        cmp rax, r9
        ja .cd_buf_small
        movzx edx, word [rdi + fmt.KtrColBatchHdr.num_cols]
        cmp edx, fmt.KTR_NUM_COLS
        jne .cd_invalid
        mov qword [rsp + 32], rax
        mov edx, dword [rdi + fmt.KtrColBatchHdr.flags]
        mov qword [rsp + 48], rdx
        movzx edx, word [rdi + fmt.KtrColBatchHdr.restart_stride]
        mov qword [rsp + 56], rdx
        test qword [rsp + 48], fmt.KTR_BATCH_HAS_SKIP
        jz .cd_skip_ok
        test rdx, rdx
        jz .cd_invalid
    .cd_skip_ok:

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

        // v1.2 Block-interleaved decode path
        test qword [rsp + 48], fmt.KTR_BATCH_BLOCK_INTERLEAVED
        jnz .cd_interleaved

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
        imul rax, r13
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
        test qword [rsp + 48], fmt.KTR_BATCH_HAS_SKIP
        jnz .cd_vd_skip_mode
        // v1.0 mode: single raw u64 base + (N-1) deltas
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

    .cd_vd_skip_mode:
        // v1.1 mode: restart raw u64 base every restart_stride events
        xor esi, esi                    // blk_rem = 0 (triggers raw u64 base read)
        xor r8d, r8d
    .cd_vds_loop:
        test r11, r11
        jz .cd_next_col
        test esi, esi
        jnz .cd_vds_delta
        lea rax, [r10 + 8]
        cmp rax, r15
        ja .cd_truncated
        mov r8, qword [r10]
        add r10, 8
        mov qword [rbp], r8
        add rbp, ev.KtrEvent.SIZE
        mov rsi, qword [rsp + 56]       // restart_stride
        dec rsi
        dec r11
        jmp .cd_vds_loop
    .cd_vds_delta:
        xor eax, eax
        xor ecx, ecx
    .cd_vds_uleb:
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
        jz .cd_vds_uz
        add ecx, 7
        jmp .cd_vds_uleb
    .cd_vds_uz:
        mov rdx, rax
        shr rax, 1
        and rdx, 1
        neg rdx
        xor rax, rdx
        add r8, rax
        mov qword [rbp], r8
        add rbp, ev.KtrEvent.SIZE
        dec rsi
        dec r11
        jmp .cd_vds_loop

    .cd_next_col:
        inc qword [rsp + 40]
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

    .cd_interleaved:
        // Decode skip_count blocks x 10 columns via columns_decode_one_col
        mov r9, qword [rsp + 0]         // in_buf
        mov eax, dword [r9 + fmt.KtrColBatchHdr.skip_count]
        test eax, eax
        jz .cd_done
        mov qword [rsp + 64], rax       // skip_count
        mov qword [rsp + 40], 0         // cur_blk = 0
    .cdi_blk_lp:
        mov r12, qword [rsp + 40]
        cmp r12, qword [rsp + 64]
        jae .cd_done
        // blk_cnt = min(restart_stride, total_events - cur_blk * restart_stride)
        mov r13, r12
        imul r13, qword [rsp + 56]      // first_ev
        mov r14, qword [rsp + 32]
        sub r14, r13
        cmp r14, qword [rsp + 56]
        cmova r14, qword [rsp + 56]     // blk_cnt
        shl r13, 6
        add r13, qword [rsp + 24]       // &out_events[first_ev]
        xor ebx, ebx                    // col_id = 0
    .cdi_col_lp:
        cmp ebx, fmt.KTR_NUM_COLS
        jae .cdi_blk_nx
        mov r9, qword [rsp + 0]         // in_buf
        mov rax, r12
        shl rax, 6
        lea r10, [r9 + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE + rax]
        mov edi, dword [r10 + fmt.KtrColSkipEntry.col_off + rbx * 4]
        mov ecx, edi
        shr ecx, 31                     // is_raw bit
        and edi, 0x7fffffff             // start_off
        cmp ebx, fmt.KTR_NUM_COLS - 1
        jae .cdi_last_col
        mov esi, dword [r10 + fmt.KtrColSkipEntry.col_off + rbx * 4 + 4]
        and esi, 0x7fffffff
        jmp .cdi_have_end
    .cdi_last_col:
        lea rax, [r12 + 1]
        cmp rax, qword [rsp + 64]
        jae .cdi_last_blk
        mov esi, dword [r10 + fmt.KtrColSkipEntry.SIZE + fmt.KtrColSkipEntry.col_off]
        and esi, 0x7fffffff
        jmp .cdi_have_end
    .cdi_last_blk:
        mov rsi, qword [rsp + 8]        // in_len
    .cdi_have_end:
        cmp rsi, qword [rsp + 8]
        ja .cd_truncated
        sub rsi, rdi                    // slice_len
        jbe .cd_invalid
        test ecx, ecx
        jnz .cdi_use_raw
        mov rax, rbx
        shl rax, 4
        movzx ecx, word [r9 + fmt.KtrColBatchHdr.SIZE + rax + fmt.KtrColDesc.col_codec]
        jmp .cdi_call
    .cdi_use_raw:
        xor ecx, ecx
    .cdi_call:
        add rdi, r9                     // slice_ptr
        mov rdx, rbx                    // col_id
        mov r8, r13                     // out_events_blk
        mov r9, r14                     // blk_cnt
        call columns_decode_one_col
        test rax, rax
        js .cd_ret
        inc ebx
        jmp .cdi_col_lp
    .cdi_blk_nx:
        inc qword [rsp + 40]
        jmp .cdi_blk_lp
    .cd_lz4:
        cmp rsi, 4
        jb .cd_truncated
        mov eax, dword [rdi]            // num_events
        cmp rax, r9
        ja .cd_buf_small
        mov qword [rsp + 32], rax
        mov rcx, rax
        shl rcx, 6                      // dst_cap = num_events * 64
        add rdi, 4
        sub rsi, 4
        mov rdx, r8                     // out_events
        call lz4.lz4_decompress_block
        test rax, rax
        js .cd_ret
        mov rcx, qword [rsp + 32]
        shl rcx, 6
        cmp rax, rcx
        jne .cd_invalid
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
        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // columns_seek_u64_col(rdi=slice_ptr, rsi=slice_len, rdx=col_codec, rcx=blk_count, r8=target_val)
    //   -> rax = first index in [0..blk_count) where val >= target_val, or -1 if none / error
    columns_seek_u64_col:
        test rcx, rcx
        jz .csu_none
        lea r11, [rdi + rsi]            // slice_end
        test edx, edx                   // KTR_CODEC_RAW == 0
        jz .csu_raw
        cmp edx, fmt.KTR_CODEC_VARINT_DELTA
        jne .csu_none

        // VARINT_DELTA block: starts with raw 8-byte u64 base
        lea rax, [rdi + 8]
        cmp rax, r11
        ja .csu_none
        mov r10, qword [rdi]            // cur_val = base
        add rdi, 8
        cmp r10, r8
        jae .csu_found0
        mov rsi, rcx                    // rsi = blk_count
        mov r9d, 1                      // idx = 1
    .csu_vd_loop:
        cmp r9, rsi
        jae .csu_none
        xor eax, eax
        xor ecx, ecx                    // shift = 0
    .csu_vd_uleb:
        cmp rdi, r11
        jae .csu_none
        cmp ecx, 64
        jae .csu_none
        movzx edx, byte [rdi]
        inc rdi
        push rdx
        and edx, 0x7f
        shl rdx, cl
        or rax, rdx
        pop rdx
        test dl, 0x80
        jz .csu_vd_uz
        add ecx, 7
        jmp .csu_vd_uleb
    .csu_vd_uz:
        mov rdx, rax
        shr rax, 1
        and rdx, 1
        neg rdx
        xor rax, rdx
        add r10, rax
        cmp r10, r8
        jae .csu_found
        inc r9
        jmp .csu_vd_loop

    .csu_raw:
        mov rax, rcx
        shl rax, 3
        cmp rsi, rax
        jb .csu_none
        xor r9d, r9d
    .csu_raw_loop:
        cmp r9, rcx
        jae .csu_none
        cmp qword [rdi + r9 * 8], r8
        jae .csu_found
        inc r9
        jmp .csu_raw_loop

    .csu_found0:
        xor eax, eax
        ret
    .csu_found:
        mov rax, r9
        ret
    .csu_none:
        mov rax, -1
        ret

    // columns_decode_one_col(rdi=slice_ptr, rsi=slice_len, rdx=col_id, rcx=col_codec, r8=out_events, r9=blk_cnt)
    //   -> rax = 0 or negative KTR_ERR_*
    // Decodes a single skip-block column slice (<= 128 events) into out_events[0..blk_cnt).
    columns_decode_one_col:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        test r9, r9
        jz .cd1_ok
        cmp rdx, fmt.KTR_NUM_COLS
        jae .cd1_invalid

        lea rax, [rel ktr_col_spec]
        movzx r12d, word [rax + rdx * 8 + 0]    // field_off
        movzx r13d, word [rax + rdx * 8 + 2]    // width_bytes
        mov r14, rdi                            // cur_in
        lea r15, [rdi + rsi]                    // end_in
        mov rbx, r8                             // out_events
        mov rbp, r9                             // blk_cnt

        test ecx, ecx
        jz .cd1_raw
        cmp ecx, fmt.KTR_CODEC_RLE
        je .cd1_rle
        cmp ecx, fmt.KTR_CODEC_VARINT_DELTA
        je .cd1_vd
        mov rax, fmt.KTR_ERR_BAD_CODEC
        jmp .cd1_ret

    .cd1_raw:
        mov rax, rbp
        imul rax, r13
        cmp rsi, rax
        jb .cd1_trunc
        xor r8d, r8d
    .cd1_raw_lp:
        cmp r8, rbp
        jae .cd1_ok
        mov r9, r8
        shl r9, 6
        add r9, rbx
        cmp r13, 2
        je .cd1_r2
        cmp r13, 4
        je .cd1_r4
        mov rax, qword [r14]
        mov qword [r9 + r12], rax
        add r14, 8
        inc r8
        jmp .cd1_raw_lp
    .cd1_r2:
        movzx eax, word [r14]
        mov word [r9 + r12], ax
        add r14, 2
        inc r8
        jmp .cd1_raw_lp
    .cd1_r4:
        mov eax, dword [r14]
        mov dword [r9 + r12], eax
        add r14, 4
        inc r8
        jmp .cd1_raw_lp

    .cd1_rle:
        xor r11d, r11d                  // out_idx
    .cd1_rle_lp:
        cmp r11, rbp
        jae .cd1_ok
        mov rdi, r14
        mov rsi, r15
        call uleb128_decode
        test rdx, rdx
        jz .cd1_trunc
        mov r14, rdx                    // next_ptr
        mov r10, rax                    // run_len
        test r10, r10
        jz .cd1_invalid
        lea rax, [r11 + r10]
        cmp rax, rbp
        ja .cd1_invalid
        lea rax, [r14 + r13]
        cmp rax, r15
        ja .cd1_trunc
        cmp r13, 2
        je .cd1_rle2
        mov eax, dword [r14]
        add r14, 4
    .cd1_rle4_f:
        mov r9, r11
        shl r9, 6
        add r9, rbx
        mov dword [r9 + r12], eax
        inc r11
        dec r10
        jnz .cd1_rle4_f
        jmp .cd1_rle_lp
    .cd1_rle2:
        movzx eax, word [r14]
        add r14, 2
    .cd1_rle2_f:
        mov r9, r11
        shl r9, 6
        add r9, rbx
        mov word [r9 + r12], ax
        inc r11
        dec r10
        jnz .cd1_rle2_f
        jmp .cd1_rle_lp

    .cd1_vd:
        lea rax, [r14 + 8]
        cmp rax, r15
        ja .cd1_trunc
        mov r10, qword [r14]            // cur_val = base
        add r14, 8
        mov qword [rbx + r12], r10
        mov r11d, 1                     // out_idx
    .cd1_vd_lp:
        cmp r11, rbp
        jae .cd1_ok
        mov rdi, r14
        mov rsi, r15
        call uleb128_decode
        test rdx, rdx
        jz .cd1_trunc
        mov r14, rdx                    // next_ptr
        mov rdi, rax
        call zigzag_decode
        add r10, rax
        mov r9, r11
        shl r9, 6
        add r9, rbx
        mov qword [r9 + r12], r10
        inc r11
        jmp .cd1_vd_lp

    .cd1_ok:
        xor eax, eax
        jmp .cd1_ret
    .cd1_trunc:
        mov rax, fmt.KTR_ERR_TRUNCATED
        jmp .cd1_ret
    .cd1_invalid:
        mov rax, fmt.KTR_ERR_INVALID
    .cd1_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
