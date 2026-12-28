// tools/defogger/diff/ktr_mini.asm — Layer 1: Minimal KTR v1 File & Chunk Writer (no alias conflicts)
// Emits standard KTR v1 headers, CRC32C-verified KTR_CHUNK_REG_IMAGE chunks, and 24B trailers.
// Dependencies: trace/format.asm (as kfmt), trace/crc.asm (as kcrc), std/os/linux.asm, std/mem.hydro
// Regions: text

import "defogger/trace/format.asm" as kfmt
import "defogger/trace/crc.asm" as kcrc
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem

if_arch x86
    bits 64
end

struct KtrMiniWriter
    fd:          i64    // +0
    next_cid:    u64    // +8
    total_items: u64    // +16
    source_id:   u32    // +24
    pad0:        u32    // +28
end
assert KtrMiniWriter.SIZE == 32

if_arch x86_64
    contract ktr_mini_create
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract ktr_mini_write_chunk
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract ktr_mini_close
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdi, r11, flags
        stack_max 16
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// ktr_mini_create(rdi=KtrMiniWriter*, rsi=path_cstr, rdx=source_id) -> rax=0_ok_or_-1
ktr_mini_create:
    push rbx
    push r12
    sub rsp, 144                // 128B KtrFileHeader + align

    mov rbx, rdi                // writer*
    mov r12, rdx                // source_id

    // Open O_WRONLY | O_CREAT | O_TRUNC = 0x241, mode 0o644 (0x1A4) via openat(AT_FDCWD, path, flags, mode)
    mov rdi, sys.AT_FDCWD
    // rsi = path_cstr
    mov edx, 0x241
    mov ecx, 0x1A4
    call linux.openat
    test rax, rax
    js .kmc_err

    mov qword [rbx + KtrMiniWriter.fd], rax
    mov qword [rbx + KtrMiniWriter.next_cid], 0
    mov qword [rbx + KtrMiniWriter.total_items], 0
    mov dword [rbx + KtrMiniWriter.source_id], r12d
    mov dword [rbx + KtrMiniWriter.pad0], 0

    // Build 128B KtrFileHeader
    mov rdi, rsp
    mov esi, kfmt.KtrFileHeader.SIZE
    call mem.zero

    mov dword [rsp + kfmt.KtrFileHeader.magic], kfmt.KTR_FILE_MAGIC
    mov word  [rsp + kfmt.KtrFileHeader.version_major], kfmt.KTR_VERSION_MAJOR
    mov word  [rsp + kfmt.KtrFileHeader.version_minor], kfmt.KTR_VERSION_MINOR
    mov dword [rsp + kfmt.KtrFileHeader.header_bytes], kfmt.KtrFileHeader.SIZE
    mov dword [rsp + kfmt.KtrFileHeader.schema_version], 1
    mov dword [rsp + kfmt.KtrFileHeader.default_codec], kfmt.KTR_CODEC_RAW
    mov dword [rsp + kfmt.KtrFileHeader.chunk_target], 64

    // Compute header CRC32C
    xor edi, edi
    mov rsi, rsp
    mov edx, kfmt.KtrFileHeader.SIZE
    call kcrc.crc32c
    mov dword [rsp + kfmt.KtrFileHeader.header_crc32c], eax

    mov rdi, qword [rbx + KtrMiniWriter.fd]
    mov rsi, rsp
    mov edx, kfmt.KtrFileHeader.SIZE
    call linux.write_all
    test rax, rax
    js .kmc_close_err

    xor eax, eax
    jmp .kmc_ret

.kmc_close_err:
    mov rdi, qword [rbx + KtrMiniWriter.fd]
    call linux.close
.kmc_err:
    mov rax, -1
.kmc_ret:
    add rsp, 144
    pop r12
    pop rbx
    ret

// ktr_mini_write_chunk(rdi=KtrMiniWriter*, rsi=chunk_kind, rdx=payload_ptr, rcx=payload_len, r8=item_count) -> rax=0_ok_or_-1
ktr_mini_write_chunk:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 160                // [rsp+0..95] KtrChunkHeader, [rsp+96..119] KtrChunkTrailer, [rsp+120..127] zero_pad

    mov rbx, rdi                // writer*
    mov r12, rsi                // kind
    mov r13, rdx                // payload_ptr
    mov r14, rcx                // payload_len
    mov r15, r8                 // item_count

    // Zero header + trailer + pad
    mov rdi, rsp
    mov esi, 128
    call mem.zero

    // Compute payload CRC32C
    xor edi, edi
    mov rsi, r13
    mov rdx, r14
    call kcrc.crc32c
    mov dword [rsp + kfmt.KtrChunkHeader.payload_crc32c], eax
    mov dword [rsp + 96 + kfmt.KtrChunkTrailer.payload_crc32c], eax

    // Populate KtrChunkHeader
    mov dword [rsp + kfmt.KtrChunkHeader.magic], kfmt.KTR_CHUNK_MAGIC
    mov word  [rsp + kfmt.KtrChunkHeader.header_bytes], kfmt.KtrChunkHeader.SIZE
    mov word  [rsp + kfmt.KtrChunkHeader.kind], r12w
    mov word  [rsp + kfmt.KtrChunkHeader.codec], kfmt.KTR_CODEC_RAW
    mov word  [rsp + kfmt.KtrChunkHeader.flags], kfmt.KTR_CFLAG_HAS_TRAILER
    mov dword [rsp + kfmt.KtrChunkHeader.schema_id], 1
    mov eax, dword [rbx + KtrMiniWriter.source_id]
    mov dword [rsp + kfmt.KtrChunkHeader.source_id], eax
    mov dword [rsp + kfmt.KtrChunkHeader.item_count], r15d
    mov rax, qword [rbx + KtrMiniWriter.total_items]
    mov qword [rsp + kfmt.KtrChunkHeader.first_seq], rax
    add rax, r15
    mov qword [rbx + KtrMiniWriter.total_items], rax
    mov qword [rsp + kfmt.KtrChunkHeader.last_seq], rax
    mov qword [rsp + kfmt.KtrChunkHeader.stored_bytes], r14
    mov qword [rsp + kfmt.KtrChunkHeader.raw_bytes], r14
    mov rax, qword [rbx + KtrMiniWriter.next_cid]
    mov qword [rsp + kfmt.KtrChunkHeader.chunk_id], rax
    mov qword [rsp + 96 + kfmt.KtrChunkTrailer.chunk_id], rax
    inc qword [rbx + KtrMiniWriter.next_cid]

    // Header CRC32C
    xor edi, edi
    mov rsi, rsp
    mov edx, kfmt.KtrChunkHeader.SIZE
    call kcrc.crc32c
    mov dword [rsp + kfmt.KtrChunkHeader.header_crc32c], eax

    // Trailer
    mov dword [rsp + 96 + kfmt.KtrChunkTrailer.trailer_magic], kfmt.KTR_TRAILER_MAGIC
    lea rax, [r14 + 7]
    and rax, -8                 // aligned_payload
    lea rcx, [rax + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    mov qword [rsp + 96 + kfmt.KtrChunkTrailer.total_chunk_bytes], rcx

    // Write header (96B)
    mov rdi, qword [rbx + KtrMiniWriter.fd]
    mov rsi, rsp
    mov edx, kfmt.KtrChunkHeader.SIZE
    call linux.write_all
    test rax, rax
    js .kmw_err

    // Write payload
    test r14, r14
    jz .kmw_tr
    mov rdi, qword [rbx + KtrMiniWriter.fd]
    mov rsi, r13
    mov rdx, r14
    call linux.write_all
    test rax, rax
    js .kmw_err

    // Write alignment padding if needed
    mov rax, r14
    and rax, 7
    jz .kmw_tr
    mov edx, 8
    sub rdx, rax
    mov rdi, qword [rbx + KtrMiniWriter.fd]
    lea rsi, [rsp + 120]
    call linux.write_all
    test rax, rax
    js .kmw_err

.kmw_tr:
    // Write 24B trailer
    mov rdi, qword [rbx + KtrMiniWriter.fd]
    lea rsi, [rsp + 96]
    mov edx, kfmt.KtrChunkTrailer.SIZE
    call linux.write_all
    test rax, rax
    js .kmw_err

    xor eax, eax
    jmp .kmw_ret

.kmw_err:
    mov rax, -1
.kmw_ret:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ktr_mini_close(rdi=KtrMiniWriter*)
ktr_mini_close:
    mov rdi, qword [rdi + KtrMiniWriter.fd]
    call linux.close
    ret

end
end
