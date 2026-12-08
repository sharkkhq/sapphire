// tools/defogger/trace/writer.asm — Layer 2: Streaming crash-safe KTR v1 writer
// Dependencies: event.asm, format.asm, io.asm, crc.asm, codecs.asm (zero OS calls)
// Regions: text

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/io.asm" as io
import "defogger/trace/crc.asm" as crc
import "defogger/trace/codecs.asm" as codecs

if_arch x86
    bits 64
end

struct KtrWriterCfg
    io_vtable:     u64
    io_ctx:        u64
    ev_buf:        u64
    enc_buf:       u64
    enc_cap:       u64
    session_id_lo: u64
    session_id_hi: u64
    ev_cap:        u32
    codec_mode:    u32
end
assert KtrWriterCfg.SIZE == 64

struct KtrWriter
    io_vtable:      u64
    io_ctx:         u64
    ev_buf:         u64
    ev_cap:         u32
    ev_count:       u32
    enc_buf:        u64
    enc_cap:        u64
    next_chunk_id:  u64
    bytes_written:  u64
    events_written: u64
    codec_mode:     u32
    source_id:      u32
    clock_id:       u32
    clock_epoch:    u32
    first_seq:      u64
    last_seq:       u64
    tick_min:       u64
    tick_max:       u64
    reserved:       u64
end
assert KtrWriter.SIZE == 128

if_arch x86_64
    contract ktr_writer_init
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract ktr_writer_flush
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4608
        stack_net 0
    end
    contract ktr_writer_append_event
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4672
        stack_net 0
    end
    contract ktr_writer_write_meta
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4736
        stack_net 0
    end
    contract ktr_writer_finish
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4672
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // ktr_writer_init(rdi=KtrWriter*, rsi=KtrWriterCfg*) -> rax=KTR_OK or err
    ktr_writer_init:
        push rbx
        push r12
        sub rsp, 144                    // 128B KtrFileHeader + 16B align
        mov rbx, rdi                    // KtrWriter*
        mov r12, rsi                    // KtrWriterCfg*

        // Zero KtrWriter (128 bytes = 16 qwords)
        xor eax, eax
        mov ecx, 16
        mov rdi, rbx
    .wi_zero_w:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .wi_zero_w

        // Populate KtrWriter from KtrWriterCfg
        mov rax, qword [r12 + KtrWriterCfg.io_vtable]
        mov qword [rbx + KtrWriter.io_vtable], rax
        mov rax, qword [r12 + KtrWriterCfg.io_ctx]
        mov qword [rbx + KtrWriter.io_ctx], rax
        mov rax, qword [r12 + KtrWriterCfg.ev_buf]
        mov qword [rbx + KtrWriter.ev_buf], rax
        mov eax, dword [r12 + KtrWriterCfg.ev_cap]
        mov dword [rbx + KtrWriter.ev_cap], eax
        mov rax, qword [r12 + KtrWriterCfg.enc_buf]
        mov qword [rbx + KtrWriter.enc_buf], rax
        mov rax, qword [r12 + KtrWriterCfg.enc_cap]
        mov qword [rbx + KtrWriter.enc_cap], rax
        mov eax, dword [r12 + KtrWriterCfg.codec_mode]
        mov dword [rbx + KtrWriter.codec_mode], eax

        // Zero 128-byte KtrFileHeader on stack [rsp..rsp+128)
        xor eax, eax
        mov ecx, 16
        mov rdi, rsp
    .wi_zero_h:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .wi_zero_h

        // Populate KtrFileHeader
        mov dword [rsp + fmt.KtrFileHeader.magic], fmt.KTR_FILE_MAGIC
        mov word  [rsp + fmt.KtrFileHeader.version_major], fmt.KTR_VERSION_MAJOR
        mov word  [rsp + fmt.KtrFileHeader.version_minor], fmt.KTR_VERSION_MINOR
        mov dword [rsp + fmt.KtrFileHeader.header_bytes], fmt.KtrFileHeader.SIZE
        mov dword [rsp + fmt.KtrFileHeader.compat_flags], 0
        mov dword [rsp + fmt.KtrFileHeader.schema_version], ev.KTR_EVENT_SCHEMA_V1
        mov eax, dword [r12 + KtrWriterCfg.codec_mode]
        mov dword [rsp + fmt.KtrFileHeader.default_codec], eax
        mov rax, qword [r12 + KtrWriterCfg.session_id_lo]
        mov qword [rsp + fmt.KtrFileHeader.session_id_lo], rax
        mov rax, qword [r12 + KtrWriterCfg.session_id_hi]
        mov qword [rsp + fmt.KtrFileHeader.session_id_hi], rax
        mov qword [rsp + fmt.KtrFileHeader.manifest_offset], 0
        mov eax, dword [r12 + KtrWriterCfg.ev_cap]
        mov dword [rsp + fmt.KtrFileHeader.chunk_target], eax
        mov dword [rsp + fmt.KtrFileHeader.header_crc32c], 0

        // Compute header CRC32C over 128 bytes
        xor edi, edi
        mov rsi, rsp
        mov edx, fmt.KtrFileHeader.SIZE
        call crc.crc32c
        mov dword [rsp + fmt.KtrFileHeader.header_crc32c], eax

        // Write 128-byte file header via io_vtable->write_append
        mov rax, qword [rbx + KtrWriter.io_vtable]
        mov rdi, qword [rbx + KtrWriter.io_ctx]
        mov rsi, rsp
        mov edx, fmt.KtrFileHeader.SIZE
        call qword [rax + io.KtrIoVtable.write_append]  // advise:contract io.ktr_io_write_append
        cmp rax, fmt.KtrFileHeader.SIZE
        jne .wi_io_err

        mov qword [rbx + KtrWriter.bytes_written], fmt.KtrFileHeader.SIZE
        xor eax, eax
        jmp .wi_ret
    .wi_io_err:
        mov rax, fmt.KTR_ERR_IO
    .wi_ret:
        add rsp, 144
        pop r12
        pop rbx
        ret

    // ktr_writer_flush(rdi=KtrWriter*) -> rax=KTR_OK or err
    ktr_writer_flush:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov rbx, rdi

        mov r12d, dword [rbx + KtrWriter.ev_count]
        test r12d, r12d
        jz .wf_ok

        // Ensure enc_cap >= 96 + 24 + 8
        mov r13, qword [rbx + KtrWriter.enc_buf]
        mov r8, qword [rbx + KtrWriter.enc_cap]
        cmp r8, fmt.KtrChunkHeader.SIZE + fmt.KtrChunkTrailer.SIZE + 8
        jb .wf_buf_small
        sub r8, fmt.KtrChunkHeader.SIZE + fmt.KtrChunkTrailer.SIZE + 8

        // Encode events into [enc_buf + 96 ..)
        mov rdi, qword [rbx + KtrWriter.ev_buf]
        mov rsi, r12
        mov edx, dword [rbx + KtrWriter.codec_mode]
        lea rcx, [r13 + fmt.KtrChunkHeader.SIZE]
        call codecs.columns_encode
        test rax, rax
        js .wf_ret
        mov r14, rax                    // stored_bytes

        // Compute payload_crc32c
        xor edi, edi
        lea rsi, [r13 + fmt.KtrChunkHeader.SIZE]
        mov rdx, r14
        call crc.crc32c
        mov r15d, eax                   // payload_crc32c

        // Zero-pad payload to 8-byte alignment
        lea rcx, [r14 + 7]
        and rcx, -8                     // aligned_stored
        mov rdx, r14
    .wf_pad:
        cmp rdx, rcx
        jae .wf_pad_done
        mov byte [r13 + fmt.KtrChunkHeader.SIZE + rdx], 0
        inc rdx
        jmp .wf_pad
    .wf_pad_done:
        mov qword [rsp + 0], rcx        // save aligned_stored

        // Fill 96-byte KtrChunkHeader at [r13 + 0]
        mov dword [r13 + fmt.KtrChunkHeader.magic], fmt.KTR_CHUNK_MAGIC
        mov word  [r13 + fmt.KtrChunkHeader.header_bytes], fmt.KtrChunkHeader.SIZE
        mov word  [r13 + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        mov eax, dword [rbx + KtrWriter.codec_mode]
        mov word  [r13 + fmt.KtrChunkHeader.codec], ax
        mov word  [r13 + fmt.KtrChunkHeader.flags], fmt.KTR_CFLAG_HAS_TRAILER
        mov dword [r13 + fmt.KtrChunkHeader.schema_id], ev.KTR_EVENT_SCHEMA_V1
        mov eax, dword [rbx + KtrWriter.source_id]
        mov dword [r13 + fmt.KtrChunkHeader.source_id], eax
        mov eax, dword [rbx + KtrWriter.clock_id]
        mov dword [r13 + fmt.KtrChunkHeader.clock_id], eax
        mov eax, dword [rbx + KtrWriter.clock_epoch]
        mov dword [r13 + fmt.KtrChunkHeader.clock_epoch], eax
        mov dword [r13 + fmt.KtrChunkHeader.item_count], r12d
        mov rax, qword [rbx + KtrWriter.first_seq]
        mov qword [r13 + fmt.KtrChunkHeader.first_seq], rax
        mov rax, qword [rbx + KtrWriter.last_seq]
        mov qword [r13 + fmt.KtrChunkHeader.last_seq], rax
        mov rax, qword [rbx + KtrWriter.tick_min]
        mov qword [r13 + fmt.KtrChunkHeader.tick_min], rax
        mov rax, qword [rbx + KtrWriter.tick_max]
        mov qword [r13 + fmt.KtrChunkHeader.tick_max], rax
        mov qword [r13 + fmt.KtrChunkHeader.stored_bytes], r14
        mov rax, r12
        shl rax, 6                      // raw_bytes = ev_count * 64
        mov qword [r13 + fmt.KtrChunkHeader.raw_bytes], rax
        mov dword [r13 + fmt.KtrChunkHeader.payload_crc32c], r15d
        mov dword [r13 + fmt.KtrChunkHeader.header_crc32c], 0
        mov rax, qword [rbx + KtrWriter.next_chunk_id]
        mov qword [r13 + fmt.KtrChunkHeader.chunk_id], rax

        // Compute header_crc32c over 96 bytes
        xor edi, edi
        mov rsi, r13
        mov edx, fmt.KtrChunkHeader.SIZE
        call crc.crc32c
        mov dword [r13 + fmt.KtrChunkHeader.header_crc32c], eax

        // Fill 24-byte KtrChunkTrailer at [r13 + 96 + aligned_stored]
        mov rcx, qword [rsp + 0]        // aligned_stored
        lea r8, [r13 + fmt.KtrChunkHeader.SIZE + rcx]
        lea r9, [rcx + fmt.KtrChunkHeader.SIZE + fmt.KtrChunkTrailer.SIZE]  // total_chunk_bytes
        mov dword [r8 + fmt.KtrChunkTrailer.trailer_magic], fmt.KTR_TRAILER_MAGIC
        mov dword [r8 + fmt.KtrChunkTrailer.payload_crc32c], r15d
        mov rax, qword [rbx + KtrWriter.next_chunk_id]
        mov qword [r8 + fmt.KtrChunkTrailer.chunk_id], rax
        mov qword [r8 + fmt.KtrChunkTrailer.total_chunk_bytes], r9
        mov qword [rsp + 8], r9         // save total_chunk_bytes

        // Single write_append for entire self-validating chunk
        mov rax, qword [rbx + KtrWriter.io_vtable]
        mov rdi, qword [rbx + KtrWriter.io_ctx]
        mov rsi, r13
        mov rdx, r9
        call qword [rax + io.KtrIoVtable.write_append]  // advise:contract io.ktr_io_write_append
        cmp rax, qword [rsp + 8]
        jne .wf_io_err

        // Update writer state
        inc qword [rbx + KtrWriter.next_chunk_id]
        mov rax, qword [rsp + 8]
        add qword [rbx + KtrWriter.bytes_written], rax
        add qword [rbx + KtrWriter.events_written], r12
        mov dword [rbx + KtrWriter.ev_count], 0
    .wf_ok:
        xor eax, eax
        jmp .wf_ret
    .wf_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        jmp .wf_ret
    .wf_io_err:
        mov rax, fmt.KTR_ERR_IO
    .wf_ret:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ktr_writer_append_event(rdi=KtrWriter*, rsi=KtrEvent*) -> rax=KTR_OK or err
    ktr_writer_append_event:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi

        mov eax, dword [rbx + KtrWriter.ev_count]
        test eax, eax
        jz .wa_first

        // Flush if source_id changed so chunks stay homogeneous per source
        mov ecx, dword [r12 + ev.KtrEvent.source_id]
        cmp ecx, dword [rbx + KtrWriter.source_id]
        je .wa_update_bounds
        mov rdi, rbx
        call ktr_writer_flush
        test rax, rax
        js .wa_ret

    .wa_first:
        mov eax, dword [r12 + ev.KtrEvent.source_id]
        mov dword [rbx + KtrWriter.source_id], eax
        mov rax, qword [r12 + ev.KtrEvent.source_seq]
        mov qword [rbx + KtrWriter.first_seq], rax
        mov qword [rbx + KtrWriter.last_seq], rax
        mov rax, qword [r12 + ev.KtrEvent.local_tick]
        mov qword [rbx + KtrWriter.tick_min], rax
        mov qword [rbx + KtrWriter.tick_max], rax
        jmp .wa_copy

    .wa_update_bounds:
        mov rax, qword [r12 + ev.KtrEvent.source_seq]
        cmp rax, qword [rbx + KtrWriter.first_seq]
        jae .wa_chk_seq_max
        mov qword [rbx + KtrWriter.first_seq], rax
    .wa_chk_seq_max:
        cmp rax, qword [rbx + KtrWriter.last_seq]
        jbe .wa_chk_tick_min
        mov qword [rbx + KtrWriter.last_seq], rax
    .wa_chk_tick_min:
        mov rax, qword [r12 + ev.KtrEvent.local_tick]
        cmp rax, qword [rbx + KtrWriter.tick_min]
        jae .wa_chk_tick_max
        mov qword [rbx + KtrWriter.tick_min], rax
    .wa_chk_tick_max:
        cmp rax, qword [rbx + KtrWriter.tick_max]
        jbe .wa_copy
        mov qword [rbx + KtrWriter.tick_max], rax

    .wa_copy:
        mov eax, dword [rbx + KtrWriter.ev_count]
        mov rdx, rax
        shl rdx, 6                      // ev_count * 64
        add rdx, qword [rbx + KtrWriter.ev_buf]
        // Copy 64-byte KtrEvent (8 qwords)
        mov rcx, qword [r12 + 0]
        mov qword [rdx + 0], rcx
        mov rcx, qword [r12 + 8]
        mov qword [rdx + 8], rcx
        mov rcx, qword [r12 + 16]
        mov qword [rdx + 16], rcx
        mov rcx, qword [r12 + 24]
        mov qword [rdx + 24], rcx
        mov rcx, qword [r12 + 32]
        mov qword [rdx + 32], rcx
        mov rcx, qword [r12 + 40]
        mov qword [rdx + 40], rcx
        mov rcx, qword [r12 + 48]
        mov qword [rdx + 48], rcx
        mov rcx, qword [r12 + 56]
        mov qword [rdx + 56], rcx

        inc eax
        mov dword [rbx + KtrWriter.ev_count], eax
        cmp eax, dword [rbx + KtrWriter.ev_cap]
        jb .wa_ok

        mov rdi, rbx
        call ktr_writer_flush
        jmp .wa_ret
    .wa_ok:
        xor eax, eax
    .wa_ret:
        pop r12
        pop rbx
        ret

    // ktr_writer_write_meta(rdi=KtrWriter*, rsi=chunk_kind, rdx=source_id, rcx=payload_ptr, r8=payload_len) -> rax=KTR_OK or err
    ktr_writer_write_meta:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32
        mov rbx, rdi                    // KtrWriter*
        mov qword [rsp + 0], rsi        // chunk_kind
        mov qword [rsp + 8], rdx        // source_id
        mov r12, rcx                    // payload_ptr
        mov r14, r8                     // payload_len

        // Flush any buffered events first
        mov rdi, rbx
        call ktr_writer_flush
        test rax, rax
        js .wm_ret

        // Check enc_cap >= 96 + aligned(payload_len) + 24
        lea rcx, [r14 + 7]
        and rcx, -8                     // aligned_stored
        lea r9, [rcx + fmt.KtrChunkHeader.SIZE + fmt.KtrChunkTrailer.SIZE]
        cmp r9, qword [rbx + KtrWriter.enc_cap]
        ja .wm_buf_small
        mov qword [rsp + 16], rcx       // aligned_stored
        mov qword [rsp + 24], r9        // total_chunk_bytes

        mov r13, qword [rbx + KtrWriter.enc_buf]
        // Copy payload into [r13 + 96]
        xor eax, eax
    .wm_copy:
        cmp rax, r14
        jae .wm_pad
        mov dl, byte [r12 + rax]
        mov byte [r13 + fmt.KtrChunkHeader.SIZE + rax], dl
        inc rax
        jmp .wm_copy
    .wm_pad:
        mov rcx, qword [rsp + 16]
    .wm_pad_loop:
        cmp rax, rcx
        jae .wm_crc
        mov byte [r13 + fmt.KtrChunkHeader.SIZE + rax], 0
        inc rax
        jmp .wm_pad_loop
    .wm_crc:
        xor edi, edi
        lea rsi, [r13 + fmt.KtrChunkHeader.SIZE]
        mov rdx, r14
        call crc.crc32c
        mov r15d, eax                   // payload_crc32c

        // Fill 96B KtrChunkHeader
        mov dword [r13 + fmt.KtrChunkHeader.magic], fmt.KTR_CHUNK_MAGIC
        mov word  [r13 + fmt.KtrChunkHeader.header_bytes], fmt.KtrChunkHeader.SIZE
        mov eax, dword [rsp + 0]
        mov word  [r13 + fmt.KtrChunkHeader.kind], ax
        mov word  [r13 + fmt.KtrChunkHeader.codec], fmt.KTR_CODEC_RAW
        mov word  [r13 + fmt.KtrChunkHeader.flags], fmt.KTR_CFLAG_HAS_TRAILER
        mov dword [r13 + fmt.KtrChunkHeader.schema_id], ev.KTR_EVENT_SCHEMA_V1
        mov eax, dword [rsp + 8]
        mov dword [r13 + fmt.KtrChunkHeader.source_id], eax
        mov eax, dword [rbx + KtrWriter.clock_id]
        mov dword [r13 + fmt.KtrChunkHeader.clock_id], eax
        mov eax, dword [rbx + KtrWriter.clock_epoch]
        mov dword [r13 + fmt.KtrChunkHeader.clock_epoch], eax
        mov dword [r13 + fmt.KtrChunkHeader.item_count], 1
        mov qword [r13 + fmt.KtrChunkHeader.first_seq], 0
        mov qword [r13 + fmt.KtrChunkHeader.last_seq], 0
        mov qword [r13 + fmt.KtrChunkHeader.tick_min], 0
        mov qword [r13 + fmt.KtrChunkHeader.tick_max], 0
        mov qword [r13 + fmt.KtrChunkHeader.stored_bytes], r14
        mov qword [r13 + fmt.KtrChunkHeader.raw_bytes], r14
        mov dword [r13 + fmt.KtrChunkHeader.payload_crc32c], r15d
        mov dword [r13 + fmt.KtrChunkHeader.header_crc32c], 0
        mov rax, qword [rbx + KtrWriter.next_chunk_id]
        mov qword [r13 + fmt.KtrChunkHeader.chunk_id], rax

        xor edi, edi
        mov rsi, r13
        mov edx, fmt.KtrChunkHeader.SIZE
        call crc.crc32c
        mov dword [r13 + fmt.KtrChunkHeader.header_crc32c], eax

        // Fill 24B KtrChunkTrailer
        mov rcx, qword [rsp + 16]
        lea r8, [r13 + fmt.KtrChunkHeader.SIZE + rcx]
        mov r9, qword [rsp + 24]
        mov dword [r8 + fmt.KtrChunkTrailer.trailer_magic], fmt.KTR_TRAILER_MAGIC
        mov dword [r8 + fmt.KtrChunkTrailer.payload_crc32c], r15d
        mov rax, qword [rbx + KtrWriter.next_chunk_id]
        mov qword [r8 + fmt.KtrChunkTrailer.chunk_id], rax
        mov qword [r8 + fmt.KtrChunkTrailer.total_chunk_bytes], r9

        // Write
        mov rax, qword [rbx + KtrWriter.io_vtable]
        mov rdi, qword [rbx + KtrWriter.io_ctx]
        mov rsi, r13
        mov rdx, r9
        call qword [rax + io.KtrIoVtable.write_append]  // advise:contract io.ktr_io_write_append
        cmp rax, qword [rsp + 24]
        jne .wm_io_err

        inc qword [rbx + KtrWriter.next_chunk_id]
        mov rax, qword [rsp + 24]
        add qword [rbx + KtrWriter.bytes_written], rax
        xor eax, eax
        jmp .wm_ret
    .wm_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        jmp .wm_ret
    .wm_io_err:
        mov rax, fmt.KTR_ERR_IO
    .wm_ret:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ktr_writer_finish(rdi=KtrWriter*) -> rax=KTR_OK or err
    ktr_writer_finish:
        push rbx
        mov rbx, rdi
        call ktr_writer_flush
        test rax, rax
        js .wfin_ret
        mov rax, qword [rbx + KtrWriter.io_vtable]
        mov rdi, qword [rbx + KtrWriter.io_ctx]
        call qword [rax + io.KtrIoVtable.sync]  // advise:contract io.ktr_io_sync
        test rax, rax
        js .wfin_io_err
        xor eax, eax
        jmp .wfin_ret
    .wfin_io_err:
        mov rax, fmt.KTR_ERR_IO
    .wfin_ret:
        pop rbx
        ret
end
end
