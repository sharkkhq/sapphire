// tools/kdb/trace/reader.asm — Layer 2: Validating KTR v1 reader & torn-tail recovery
// Dependencies: event.asm, format.asm, io.asm, crc.asm, codecs.asm (zero OS calls)
// Regions: text

import "../api/event.asm" as ev
import "format.asm" as fmt
import "io.asm" as io
import "crc.asm" as crc
import "codecs.asm" as codecs

if_arch x86
    bits 64
end

struct KtrReader
    io_vtable:     u64
    io_ctx:        u64
    scratch_buf:   u64
    scratch_cap:   u64
    file_size:     u64
    cur_offset:    u64
    valid_end_off: u64
    valid_chunks:  u64
    hdr_crc32c:    u32
    default_codec: u32
    chunk_target:  u32
    version_major: u16
    version_minor: u16
    session_id_lo: u64
    session_id_hi: u64
end
assert KtrReader.SIZE == 96

if_arch x86_64
    contract ktr_reader_open
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract ktr_reader_validate_chunk_at
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract ktr_reader_validate_and_recover
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract ktr_reader_read_chunk_at
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract ktr_reader_next_chunk
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract ktr_reader_seek_chunk_u64
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // ktr_reader_open(rdi=KtrReader*, rsi=io_vtable, rdx=io_ctx, rcx=scratch_buf, r8=scratch_cap) -> rax=KTR_OK or err
    ktr_reader_open:
        push rbx
        push r12
        sub rsp, 144                    // 128B KtrFileHeader + 16B align
        mov rbx, rdi

        // Zero KtrReader (96B = 12 qwords)
        xor eax, eax
        mov r9d, 12
        mov r10, rbx
    .ro_zero:
        mov qword [r10], rax
        add r10, 8
        dec r9d
        jnz .ro_zero

        mov qword [rbx + KtrReader.io_vtable], rsi
        mov qword [rbx + KtrReader.io_ctx], rdx
        mov qword [rbx + KtrReader.scratch_buf], rcx
        mov qword [rbx + KtrReader.scratch_cap], r8

        // Query file size
        mov rdi, rdx
        call qword [rsi + io.KtrIoVtable.size]  // advise:contract io.ktr_io_size
        test rax, rax
        js .ro_io_err
        cmp rax, fmt.KtrFileHeader.SIZE
        jb .ro_truncated
        mov qword [rbx + KtrReader.file_size], rax

        // Read 128-byte KtrFileHeader at offset 0
        mov rax, qword [rbx + KtrReader.io_vtable]
        mov rdi, qword [rbx + KtrReader.io_ctx]
        xor esi, esi
        mov rdx, rsp
        mov ecx, fmt.KtrFileHeader.SIZE
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, fmt.KtrFileHeader.SIZE
        jne .ro_io_err

        // Validate magic, version, header_bytes, schema_version
        cmp dword [rsp + fmt.KtrFileHeader.magic], fmt.KTR_FILE_MAGIC
        jne .ro_bad_magic
        cmp word [rsp + fmt.KtrFileHeader.version_major], fmt.KTR_VERSION_MAJOR
        jne .ro_bad_ver
        cmp word [rsp + fmt.KtrFileHeader.version_minor], fmt.KTR_VERSION_MINOR
        ja .ro_bad_ver
        cmp dword [rsp + fmt.KtrFileHeader.header_bytes], fmt.KtrFileHeader.SIZE
        jne .ro_bad_ver
        cmp dword [rsp + fmt.KtrFileHeader.schema_version], ev.KTR_EVENT_SCHEMA_V1
        jne .ro_bad_ver

        // Validate header_crc32c
        mov r12d, dword [rsp + fmt.KtrFileHeader.header_crc32c]
        mov dword [rsp + fmt.KtrFileHeader.header_crc32c], 0
        xor edi, edi
        mov rsi, rsp
        mov edx, fmt.KtrFileHeader.SIZE
        call crc.crc32c
        cmp eax, r12d
        jne .ro_bad_crc

        // Populate KtrReader fields
        mov qword [rbx + KtrReader.cur_offset], fmt.KtrFileHeader.SIZE
        mov qword [rbx + KtrReader.valid_end_off], fmt.KtrFileHeader.SIZE
        mov qword [rbx + KtrReader.valid_chunks], 0
        mov dword [rbx + KtrReader.hdr_crc32c], r12d
        mov eax, dword [rsp + fmt.KtrFileHeader.default_codec]
        mov dword [rbx + KtrReader.default_codec], eax
        mov eax, dword [rsp + fmt.KtrFileHeader.chunk_target]
        mov dword [rbx + KtrReader.chunk_target], eax
        movzx eax, word [rsp + fmt.KtrFileHeader.version_major]
        mov word [rbx + KtrReader.version_major], ax
        movzx eax, word [rsp + fmt.KtrFileHeader.version_minor]
        mov word [rbx + KtrReader.version_minor], ax
        mov rax, qword [rsp + fmt.KtrFileHeader.session_id_lo]
        mov qword [rbx + KtrReader.session_id_lo], rax
        mov rax, qword [rsp + fmt.KtrFileHeader.session_id_hi]
        mov qword [rbx + KtrReader.session_id_hi], rax

        xor eax, eax
        jmp .ro_ret
    .ro_io_err:
        mov rax, fmt.KTR_ERR_IO
        jmp .ro_ret
    .ro_truncated:
        mov rax, fmt.KTR_ERR_TRUNCATED
        jmp .ro_ret
    .ro_bad_magic:
        mov rax, fmt.KTR_ERR_BAD_MAGIC
        jmp .ro_ret
    .ro_bad_ver:
        mov rax, fmt.KTR_ERR_BAD_VERSION
        jmp .ro_ret
    .ro_bad_crc:
        mov rax, fmt.KTR_ERR_BAD_CRC
    .ro_ret:
        add rsp, 144
        pop r12
        pop rbx
        ret

    // ktr_reader_validate_chunk_at(rdi=KtrReader*, rsi=file_offset, rdx=out_hdr_96_or_null) -> rax=total_chunk_bytes or err
    // Side effect on success: raw stored payload is left in r->scratch_buf[0..stored_bytes).
    ktr_reader_validate_chunk_at:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 112                    // 96B KtrChunkHeader + 16B local
        mov rbx, rdi                    // KtrReader*
        mov r12, rsi                    // file_offset
        mov r13, rdx                    // out_hdr_96

        // Check header fits in file_size
        lea rax, [r12 + fmt.KtrChunkHeader.SIZE]
        cmp rax, r12
        jb .vc_truncated
        cmp rax, qword [rbx + KtrReader.file_size]
        ja .vc_truncated

        // Read 96-byte KtrChunkHeader
        mov rax, qword [rbx + KtrReader.io_vtable]
        mov rdi, qword [rbx + KtrReader.io_ctx]
        mov rsi, r12
        mov rdx, rsp
        mov ecx, fmt.KtrChunkHeader.SIZE
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, fmt.KtrChunkHeader.SIZE
        jne .vc_io_err

        // Check magic and header_bytes
        cmp dword [rsp + fmt.KtrChunkHeader.magic], fmt.KTR_CHUNK_MAGIC
        jne .vc_bad_magic
        cmp word [rsp + fmt.KtrChunkHeader.header_bytes], fmt.KtrChunkHeader.SIZE
        jne .vc_bad_ver

        // Validate header_crc32c
        mov r14d, dword [rsp + fmt.KtrChunkHeader.header_crc32c]
        mov dword [rsp + fmt.KtrChunkHeader.header_crc32c], 0
        xor edi, edi
        mov rsi, rsp
        mov edx, fmt.KtrChunkHeader.SIZE
        call crc.crc32c
        cmp eax, r14d
        jne .vc_bad_crc
        mov dword [rsp + fmt.KtrChunkHeader.header_crc32c], r14d

        // Compute aligned_stored and total_chunk_bytes with overflow checks
        mov r14, qword [rsp + fmt.KtrChunkHeader.stored_bytes]
        mov rcx, r14
        add rcx, 7
        jc .vc_truncated
        and rcx, -8                     // aligned_stored
        mov r15, rcx
        add r15, fmt.KtrChunkTrailer.SIZE           // body_and_trailer
        jc .vc_truncated
        cmp r15, qword [rbx + KtrReader.scratch_cap]
        ja .vc_buf_small

        mov rax, r15
        add rax, fmt.KtrChunkHeader.SIZE            // total_chunk_bytes
        jc .vc_truncated
        mov qword [rsp + 96], rcx       // save aligned_stored
        mov qword [rsp + 104], rax      // save total_chunk_bytes

        add rax, r12
        jc .vc_truncated
        cmp rax, qword [rbx + KtrReader.file_size]
        ja .vc_truncated

        // Read payload + pad + 24B trailer into r->scratch_buf
        mov rax, qword [rbx + KtrReader.io_vtable]
        mov rdi, qword [rbx + KtrReader.io_ctx]
        lea rsi, [r12 + fmt.KtrChunkHeader.SIZE]
        mov rdx, qword [rbx + KtrReader.scratch_buf]
        mov rcx, r15
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, r15
        jne .vc_io_err

        // Validate payload_crc32c
        xor edi, edi
        mov rsi, qword [rbx + KtrReader.scratch_buf]
        mov rdx, r14                    // stored_bytes
        call crc.crc32c
        cmp eax, dword [rsp + fmt.KtrChunkHeader.payload_crc32c]
        jne .vc_bad_crc

        // Validate 24-byte KtrChunkTrailer at scratch_buf + aligned_stored
        mov r8, qword [rbx + KtrReader.scratch_buf]
        add r8, qword [rsp + 96]
        cmp dword [r8 + fmt.KtrChunkTrailer.trailer_magic], fmt.KTR_TRAILER_MAGIC
        jne .vc_bad_crc
        mov eax, dword [rsp + fmt.KtrChunkHeader.payload_crc32c]
        cmp eax, dword [r8 + fmt.KtrChunkTrailer.payload_crc32c]
        jne .vc_bad_crc
        mov rax, qword [rsp + fmt.KtrChunkHeader.chunk_id]
        cmp rax, qword [r8 + fmt.KtrChunkTrailer.chunk_id]
        jne .vc_bad_crc
        mov rax, qword [rsp + 104]      // total_chunk_bytes
        cmp rax, qword [r8 + fmt.KtrChunkTrailer.total_chunk_bytes]
        jne .vc_bad_crc

        // Copy 96B header to out_hdr_96 if non-null
        test r13, r13
        jz .vc_ok
        mov ecx, 12
        mov rdi, r13
        mov rsi, rsp
    .vc_copy_hdr:
        mov rdx, qword [rsi]
        mov qword [rdi], rdx
        add rsi, 8
        add rdi, 8
        dec ecx
        jnz .vc_copy_hdr

    .vc_ok:
        mov rax, qword [rsp + 104]      // return total_chunk_bytes
        jmp .vc_ret
    .vc_io_err:
        mov rax, fmt.KTR_ERR_IO
        jmp .vc_ret
    .vc_truncated:
        mov rax, fmt.KTR_ERR_TRUNCATED
        jmp .vc_ret
    .vc_bad_magic:
        mov rax, fmt.KTR_ERR_BAD_MAGIC
        jmp .vc_ret
    .vc_bad_ver:
        mov rax, fmt.KTR_ERR_BAD_VERSION
        jmp .vc_ret
    .vc_bad_crc:
        mov rax, fmt.KTR_ERR_BAD_CRC
        jmp .vc_ret
    .vc_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
    .vc_ret:
        add rsp, 112
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ktr_reader_validate_and_recover(rdi=KtrReader*, rsi=do_truncate) -> rax=valid_chunks, rdx=valid_end_off
    ktr_reader_validate_and_recover:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov r12, rsi                    // do_truncate
        mov r13d, fmt.KtrFileHeader.SIZE // cur_off
        xor r14d, r14d                  // valid_chunks

    .vr_loop:
        cmp r13, qword [rbx + KtrReader.file_size]
        jae .vr_done
        mov rdi, rbx
        mov rsi, r13
        xor edx, edx
        call ktr_reader_validate_chunk_at
        test rax, rax
        jle .vr_done
        add r13, rax
        inc r14
        jmp .vr_loop

    .vr_done:
        mov qword [rbx + KtrReader.valid_chunks], r14
        mov qword [rbx + KtrReader.valid_end_off], r13
        mov qword [rbx + KtrReader.cur_offset], fmt.KtrFileHeader.SIZE

        test r12, r12
        jz .vr_ret
        cmp r13, qword [rbx + KtrReader.file_size]
        jae .vr_ret
        // Truncate torn tail via io_vtable->truncate
        mov rax, qword [rbx + KtrReader.io_vtable]
        mov rcx, qword [rax + io.KtrIoVtable.truncate]  // advise:contract io.ktr_io_truncate
        test rcx, rcx
        jz .vr_ret
        mov rdi, qword [rbx + KtrReader.io_ctx]
        mov rsi, r13
        call rcx  // advise:contract io.ktr_io_truncate
        test rax, rax
        js .vr_ret
        mov qword [rbx + KtrReader.file_size], r13

    .vr_ret:
        mov rax, r14
        mov rdx, r13
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ktr_reader_read_chunk_at(rdi=KtrReader*, rsi=file_offset, rdx=out_hdr_96, rcx=out_events, r8=max_events) -> rax=count_or_bytes or err
    ktr_reader_read_chunk_at:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 104                    // 96B temp hdr if out_hdr_96==0 + 8B align
        mov rbx, rdi
        mov r12, rdx                    // out_hdr_96
        test r12, r12
        jnz .rc_have_hdr
        mov r12, rsp
    .rc_have_hdr:
        mov r13, rcx                    // out_events
        mov r14, r8                     // max_events

        mov rdi, rbx
        mov rdx, r12
        call ktr_reader_validate_chunk_at
        test rax, rax
        js .rc_ret

        cmp word [r12 + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .rc_meta
        test r13, r13
        jz .rc_meta

        // Decode columnar event batch
        mov rdi, qword [rbx + KtrReader.scratch_buf]
        mov rsi, qword [r12 + fmt.KtrChunkHeader.stored_bytes]
        movzx edx, word [r12 + fmt.KtrChunkHeader.codec]
        mov ecx, dword [r12 + fmt.KtrChunkHeader.source_id]
        mov r8, r13
        mov r9, r14
        call codecs.columns_decode
        jmp .rc_ret

    .rc_meta:
        mov rax, qword [r12 + fmt.KtrChunkHeader.stored_bytes]
    .rc_ret:
        add rsp, 104
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ktr_reader_next_chunk(rdi=KtrReader*, rsi=out_hdr_96, rdx=out_events, rcx=max_events) -> rax=count_or_bytes or KTR_ERR_EOF/err
    ktr_reader_next_chunk:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 104
        mov rbx, rdi
        mov r12, rsi
        test r12, r12
        jnz .nc_have_hdr
        mov r12, rsp
    .nc_have_hdr:
        mov r13, rdx
        mov r14, rcx

        mov rsi, qword [rbx + KtrReader.cur_offset]
        cmp rsi, qword [rbx + KtrReader.file_size]
        jae .nc_eof

        mov rdi, rbx
        mov rdx, r12
        call ktr_reader_validate_chunk_at
        test rax, rax
        js .nc_ret

        add qword [rbx + KtrReader.cur_offset], rax

        cmp word [r12 + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .nc_meta
        test r13, r13
        jz .nc_meta

        mov rdi, qword [rbx + KtrReader.scratch_buf]
        mov rsi, qword [r12 + fmt.KtrChunkHeader.stored_bytes]
        movzx edx, word [r12 + fmt.KtrChunkHeader.codec]
        mov ecx, dword [r12 + fmt.KtrChunkHeader.source_id]
        mov r8, r13
        mov r9, r14
        call codecs.columns_decode
        jmp .nc_ret

    .nc_meta:
        mov rax, qword [r12 + fmt.KtrChunkHeader.stored_bytes]
        jmp .nc_ret
    .nc_eof:
        mov rax, fmt.KTR_ERR_EOF
    .nc_ret:
        add rsp, 104
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ktr_reader_seek_chunk_u64(rdi=KtrReader*, rsi=file_offset, rdx=col_id (SEQ=2 or TICK=3), rcx=target_val)
    //   -> rax = ev_idx in chunk (>=0), KTR_ERR_NOT_FOUND (-8), or KTR_ERR_BAD_CODEC (-6, caller falls back to full decode)
    ktr_reader_seek_chunk_u64:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48
        // [rsp+0]  = file_offset
        // [rsp+8]  = col_id (2=SEQ, 3=TICK)
        // [rsp+16] = target_val
        // [rsp+24] = initial_read_bytes
        // [rsp+32] = skip_count
        // [rsp+40] = restart_stride
        mov rbx, rdi                    // KtrReader*
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], rdx
        mov qword [rsp + 16], rcx

        // Read up to 4096 bytes starting at file_offset into scratch_buf
        mov r12, qword [rbx + KtrReader.file_size]
        sub r12, rsi
        jbe .sk_fallback
        mov r13d, 4096
        cmp r12, r13
        cmova r12, r13
        cmp r12, qword [rbx + KtrReader.scratch_cap]
        ja .sk_fallback
        cmp r12, fmt.KtrChunkHeader.SIZE + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE
        jb .sk_fallback

        mov rax, qword [rbx + KtrReader.io_vtable]
        mov rdi, qword [rbx + KtrReader.io_ctx]
        mov rdx, qword [rbx + KtrReader.scratch_buf]
        mov rcx, r12
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, r12
        jne .sk_fallback
        mov qword [rsp + 24], r12

        mov rbp, qword [rbx + KtrReader.scratch_buf]
        cmp dword [rbp + fmt.KtrChunkHeader.magic], fmt.KTR_CHUNK_MAGIC
        jne .sk_fallback
        cmp word [rbp + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .sk_fallback
        movzx eax, word [rbp + fmt.KtrChunkHeader.codec]
        test eax, eax                   // RAW chunk has no skip table
        jz .sk_fallback
        cmp eax, fmt.KTR_CODEC_COLUMNAR
        ja .sk_fallback

        // Inspect KtrColBatchHdr at rbp + 96
        lea r14, [rbp + fmt.KtrChunkHeader.SIZE]
        test dword [r14 + fmt.KtrColBatchHdr.flags], fmt.KTR_BATCH_HAS_SKIP
        jz .sk_fallback
        mov eax, dword [r14 + fmt.KtrColBatchHdr.skip_count]
        test eax, eax
        jz .sk_fallback
        movzx ecx, word [r14 + fmt.KtrColBatchHdr.restart_stride]
        test ecx, ecx
        jz .sk_fallback
        mov qword [rsp + 32], rax       // skip_count
        mov qword [rsp + 40], rcx       // restart_stride

        // Ensure entire skip table fits in buffer; if > 4096, read the rest
        mov rdx, rax
        shl rdx, 6                      // skip_count * 64
        add rdx, fmt.KtrChunkHeader.SIZE + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE
        cmp rdx, qword [rsp + 24]
        jbe .sk_have_table
        cmp rdx, qword [rbx + KtrReader.scratch_cap]
        ja .sk_fallback
        // Read remaining bytes [initial_read .. rdx)
        mov r13, rdx
        sub r13, qword [rsp + 24]       // extra_len
        mov rax, qword [rbx + KtrReader.io_vtable]
        mov rdi, qword [rbx + KtrReader.io_ctx]
        mov rsi, qword [rsp + 0]
        add rsi, qword [rsp + 24]
        mov rdx, rbp
        add rdx, qword [rsp + 24]
        mov rcx, r13
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, r13
        jne .sk_fallback
        add qword [rsp + 24], r13

    .sk_have_table:
        // Binary search skip_table[0..skip_count) for first_ge (first s with key >= target_val)
        lea r15, [r14 + fmt.KtrColBatchHdr.SIZE + fmt.KTR_NUM_COLS * fmt.KtrColDesc.SIZE]
        mov r8, qword [rsp + 16]        // target_val
        xor r9d, r9d                    // lo = 0
        mov r10, qword [rsp + 32]       // hi = skip_count
        mov rax, qword [rsp + 8]        // col_id: 2=SEQ (off 0), 3=TICK (off 8)
        xor r11d, r11d
        cmp eax, fmt.KTR_COL_TICK
        jne .sk_bs_loop
        mov r11d, fmt.KtrColSkipEntry.first_tick
    .sk_bs_loop:
        cmp r9, r10
        jae .sk_bs_done
        mov rcx, r9
        add rcx, r10
        shr rcx, 1                      // mid
        mov rdx, rcx
        shl rdx, 6
        add rdx, r11
        cmp qword [r15 + rdx], r8
        jb .sk_bs_right
        mov r10, rcx
        jmp .sk_bs_loop
    .sk_bs_right:
        lea r9, [rcx + 1]
        jmp .sk_bs_loop
    .sk_bs_done:
        // first_ge = r9
        test r9, r9
        jnz .sk_check_prev
        // Event 0 already >= target_val!
        xor eax, eax
        jmp .sk_ret

    .sk_check_prev:
        // Decode block blk = first_ge - 1
        lea r12, [r9 - 1]               // blk
        mov rcx, qword [rsp + 8]        // col_id
        // Get col_desc[col_id]: codec, col_offset, col_stored_bytes
        mov rax, rcx
        shl rax, 4
        add rax, fmt.KtrColBatchHdr.SIZE
        movzx r13d, word [r14 + rax + fmt.KtrColDesc.col_codec]
        mov r10d, dword [r14 + rax + fmt.KtrColDesc.col_offset]
        mov r11d, dword [r14 + rax + fmt.KtrColDesc.col_stored_bytes]

        // blk_off = skip_table[blk].col_off[col_id]
        mov rax, r12
        shl rax, 6
        add rax, r15
        mov edi, dword [rax + rcx * 4 + fmt.KtrColSkipEntry.col_off]
        // blk_end = (blk + 1 < skip_count) ? skip_table[blk + 1].col_off[col_id] : col_stored_bytes
        cmp r9, qword [rsp + 32]
        jae .sk_end_is_col
        mov rax, r9
        shl rax, 6
        add rax, r15
        mov esi, dword [rax + rcx * 4 + fmt.KtrColSkipEntry.col_off]
        jmp .sk_have_span
    .sk_end_is_col:
        mov esi, r11d
    .sk_have_span:
        sub rsi, rdi                    // slice_len = blk_end - blk_off
        jbe .sk_try_next_blk
        // Absolute offset within chunk = 96 + col_offset + blk_off
        lea rdx, [r10 + rdi + fmt.KtrChunkHeader.SIZE]
        // Compute blk_count = min(restart_stride, num_events - blk * restart_stride)
        mov eax, dword [r14 + fmt.KtrColBatchHdr.num_events]
        mov rcx, r12
        imul rcx, qword [rsp + 40]
        sub rax, rcx
        cmp rax, qword [rsp + 40]
        cmova rax, qword [rsp + 40]
        mov r11, rax                    // blk_count

        // Check if [rdx .. rdx + rsi) is already inside scratch_buf[0 .. initial_read_bytes)
        lea rax, [rdx + rsi]
        cmp rax, qword [rsp + 24]
        ja .sk_read_slice
        lea rdi, [rbp + rdx]
        jmp .sk_run_seek

    .sk_read_slice:
        cmp rsi, qword [rbx + KtrReader.scratch_cap]
        ja .sk_fallback
        push r9
        push r11
        push rsi
        mov rax, qword [rbx + KtrReader.io_vtable]
        mov rdi, qword [rbx + KtrReader.io_ctx]
        mov rsi, qword [rsp + 24 + 0]   // file_offset
        add rsi, rdx                    // file_offset + 96 + col_off + blk_off
        mov rdx, rbp                    // scratch_buf
        mov rcx, qword [rsp + 0]        // slice_len
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        pop rsi
        pop r11
        pop r9
        cmp rax, rsi
        jne .sk_fallback
        mov rdi, rbp

    .sk_run_seek:
        // columns_seek_u64_col(rdi=slice_ptr, rsi=slice_len, rdx=col_codec, rcx=blk_count, r8=target_val)
        mov rdx, r13
        mov rcx, r11
        mov r8, qword [rsp + 16]
        push r9
        call codecs.columns_seek_u64_col
        pop r9
        test rax, rax
        js .sk_try_next_blk
        // Found at blk * restart_stride + rax!
        imul r12, qword [rsp + 40]
        add rax, r12
        jmp .sk_ret

    .sk_try_next_blk:
        // All events in blk were < target_val; answer is first_ge * restart_stride if first_ge < skip_count
        cmp r9, qword [rsp + 32]
        jae .sk_not_found
        mov rax, r9
        imul rax, qword [rsp + 40]
        jmp .sk_ret

    .sk_not_found:
        mov rax, fmt.KTR_ERR_NOT_FOUND
        jmp .sk_ret
    .sk_fallback:
        mov rax, fmt.KTR_ERR_BAD_CODEC
    .sk_ret:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
