// tools/defogger/replay/reverse.asm — Exact reverse-debugging state reconstruction engine over KTR v1
// Pure Kyogre x86-64 assembly. Zero OS calls (all I/O via KtrIoVtable).
// Dependencies: std/mem.asm, tools/defogger/api/event.asm, tools/defogger/target/linux/abi/ptrace_x64.asm,
//               tools/defogger/trace/{format,io,crc,reader,index}.asm, tools/defogger/replay/schema.asm
// Regions: text

import "std/mem.asm" as mem
import "tools/defogger/api/event.asm" as ev
import "tools/defogger/target/linux/abi/ptrace_x64.asm" as pt
import "tools/defogger/trace/format.asm" as fmt
import "tools/defogger/trace/io.asm" as io
import "tools/defogger/trace/crc.asm" as crc
import "tools/defogger/trace/lz4.asm" as lz4
import "tools/defogger/trace/reader.asm" as rdr
import "tools/defogger/trace/index.asm" as kidx
import "tools/defogger/replay/schema.asm" as sch
import "tools/defogger/replay/delta_codec.asm" as dcod

if_arch x86
    bits 64
end

REV_BP_NONE         = 0
REV_BP_EXEC         = 1
REV_BP_WATCH        = 2

REV_HIT_BP          = 1
REV_HIT_WATCH       = 2
REV_HIT_FAULT       = 3

REV_MAX_KF_PAGES    = 8192          // total page-image records across all keyframes
REV_MAX_LIVE_PAGES  = 256           // live reconstructed pages in RAM (256 * 4096 = 1 MiB)
REV_BLOB_CACHE_CAP  = 327680        // 320 KiB cached delta blob buffer

struct RevKeyframe
    step_idx:       u64             // +0
    epoch:          u64             // +8
    reg_chunk_off:  u64             // +16 file offset of KTR_CHUNK_REG_IMAGE
    first_page_idx: u32             // +24 index into kf_pages[]
    page_count:     u32             // +28
end
assert RevKeyframe.SIZE == 32

struct RevKfPage
    page_addr:  u64                 // +0
    chunk_off:  u64                 // +8  file offset of KTR_CHUNK_PAGE_IMAGE
    epoch:      u64                 // +16
    page_flags: u32                 // +24 SNAP_PAGE_FULL / SNAP_PAGE_ZERO
    reserved:   u32                 // +28
end
assert RevKfPage.SIZE == 32

struct RevBlobLoc
    blob_off:   u64                 // +0  file offset of KTR_CHUNK_BLOB
    first_step: u64                 // +8  first step_idx in blob
    last_step:  u64                 // +16 last step_idx in blob (inclusive)
end
assert RevBlobLoc.SIZE == 24

struct RevUnknownRange
    addr:       u64                 // +0
    len:        u64                 // +8
    added_step: u64                 // +16
    reason:     u32                 // +24
    active:     u32                 // +28
end
assert RevUnknownRange.SIZE == 32

struct RevBp
    kind:       u32                 // +0  REV_BP_*
    id:         u32                 // +4
    addr:       u64                 // +8
    len:        u64                 // +16 (for watchpoints)
end
assert RevBp.SIZE == 24

struct RevCtx
    // Reader & arenas
    ktr_reader:     u8[96]          // +0   KtrReader
    exact:          u32             // +96  1 = exactness verified, 0 = refused
    inexact_err:    i32             // +100 REV_ERR_* reason if exact == 0
    total_steps:    u64             // +104 total step transitions (valid states: 0..total_steps)
    cur_step:       u64             // +112 current logical step position
    insn_ev_count:  u64             // +120 EVT_CPU_INSN events seen during open
    kf_count:       u32             // +128 number of keyframes
    kf_page_count:  u32             // +132 total RevKfPage entries
    live_page_cnt:  u32             // +136 number of pages in cur_pages[]
    xstate_size:    u32             // +140 active xstate byte length
    unk_count:      u32             // +144 number of unknown ranges
    bp_count:       u32             // +148 number of registered breakpoints/watchpoints
    cached_blob_off: u64            // +152 file offset of currently cached delta blob (0=none)
    cached_blob_len: u64            // +160 payload byte length of cached delta blob
    // Pointers into caller-provided work_buf (>= 4 MiB)
    kf_table:       u64             // +168 RevKeyframe[4096] (128 KiB)
    kf_pages:       u64             // +176 RevKfPage[8192] (256 KiB)
    blob_table:     u64             // +184 RevBlobLoc[16384] (384 KiB)
    blob_cache:     u64             // +192 u8[327680] (320 KiB, decompressed blob)
    scratch_buf:    u64             // +200 u8[327680] (320 KiB, for KtrReader / LZ4 input)
    live_page_addrs: u64            // +208 u64[256] (2 KiB)
    live_page_data: u64             // +216 u8[256 * 4096] (1 MiB)
    cur_xstate:     u64             // +224 u8[4096]
    unk_ranges:     u64             // +232 RevUnknownRange[128] (4 KiB)
    bps:            u64             // +240 RevBp[32] (768B)
    cur_regs:       u8[216]         // +248 UserRegsX64
    last_stop_kind: u32             // +464
    last_stop_code: u32             // +468
    last_stop_val0: u64             // +472
    blob_step_offs: u64             // +480 u32[16384] (64 KiB, step offsets in cached blob)
    cached_first_step: u64          // +488
    blob_count:     u32             // +496
    cached_step_cnt: u32            // +500
    target_src_id:  u32             // +504 default KDBR_SRC_AUDIT (1)
    thread_count:   u32             // +508 unique audit streams seen
end
assert RevCtx.SIZE == 512

if_arch x86_64
    contract _rev_read_raw_chunk
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract _rev_load_blob
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract _rev_find_step_hdr
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 416
        stack_net 0
    end
    contract _rev_find_or_add_page
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rsi, rdi, r8, r9, flags
        stack_max 32
        stack_net 0
    end
    contract _rev_write_mem_bytes
        inputs    rdi, rsi, rdx, rcx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _rev_restore_keyframe
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 352
        stack_net 0
    end
    contract _rev_apply_step
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 568
        stack_net 0
    end
    contract rev_open
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 704
        stack_net 0
    end
    contract rev_goto
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
    contract rev_step_forward
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
    contract rev_step_backward
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
    contract rev_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract rev_add_bp
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract rev_continue_backward
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 768
        stack_net 0
    end
    contract rev_last_write
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 768
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // _rev_read_raw_chunk(rdi=RevCtx*, rsi=chunk_off, rdx=out_buf, rcx=out_cap) -> rax=stored_bytes or neg_err
    _rev_read_raw_chunk:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 112                    // 96B KtrChunkHeader + 16B pad
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov r14, rcx

        mov rax, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_vtable]
        mov rdi, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_ctx]
        mov rsi, r12
        mov rdx, rsp
        mov ecx, fmt.KtrChunkHeader.SIZE
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, fmt.KtrChunkHeader.SIZE
        jne .rrc_io

        mov r8, qword [rsp + fmt.KtrChunkHeader.stored_bytes]
        cmp r8, r14
        ja .rrc_inval
        test r8, r8
        jz .rrc_zero

        mov rax, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_vtable]
        mov rdi, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_ctx]
        lea rsi, [r12 + fmt.KtrChunkHeader.SIZE]
        mov rdx, r13
        mov rcx, r8
        push r8
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        pop r8
        cmp rax, r8
        jne .rrc_io

        // Verify payload CRC32C against header
        push r8
        xor edi, edi
        mov rsi, r13
        mov rdx, r8
        call crc.crc32c
        pop r8
        cmp eax, dword [rsp + fmt.KtrChunkHeader.payload_crc32c]
        jne .rrc_corrupt
        mov rax, r8
        jmp .rrc_ret
    .rrc_zero:
        xor eax, eax
        jmp .rrc_ret
    .rrc_corrupt:
        mov rax, sch.REV_ERR_CORRUPT
        jmp .rrc_ret
    .rrc_inval:
        mov rax, sch.REV_ERR_INVALID
        jmp .rrc_ret
    .rrc_io:
        mov rax, sch.REV_ERR_IO
    .rrc_ret:
        add rsp, 112
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _rev_load_blob(rdi=RevCtx*, rsi=blob_off) -> rax=REV_OK or neg_err
    // Loads delta blob into blob_cache (decompressing LZ4 if KDBR_DELTA_FL_LZ4 is set)
    // and populates blob_step_offs[] using shared version-tagged dcod.kdbr_dec_* (v2 + legacy v1).
    _rev_load_blob:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 72                     // [rsp+0..31]=KdbrDecStep, [rsp+32..63]=KdbrDecDelta
        mov rbx, rdi
        mov r12, rsi
        cmp qword [rbx + RevCtx.cached_blob_off], r12
        je .lb_hit

        // Read raw chunk payload into scratch_buf first
        mov qword [rbx + RevCtx.cached_blob_off], r12   // stash blob_off (cleared on .lb_bad)
        mov rdi, rbx
        mov rsi, r12
        mov rdx, qword [rbx + RevCtx.scratch_buf]
        mov ecx, REV_BLOB_CACHE_CAP
        call _rev_read_raw_chunk
        test rax, rax
        js .lb_ret
        mov r13, rax                    // raw stored_bytes
        cmp r13, sch.KdbrDeltaChunkHdr.SIZE
        jb .lb_bad

        mov r14, qword [rbx + RevCtx.scratch_buf]
        mov r15, qword [rbx + RevCtx.blob_cache]

        // Copy 32-byte KdbrDeltaChunkHdr to blob_cache
        mov rcx, qword [r14 + 0]
        mov qword [r15 + 0], rcx
        mov rcx, qword [r14 + 8]
        mov qword [r15 + 8], rcx
        mov rcx, qword [r14 + 16]
        mov qword [r15 + 16], rcx
        mov rcx, qword [r14 + 24]
        mov qword [r15 + 24], rcx

        test word [r14 + sch.KdbrDeltaChunkHdr.flags], sch.KDBR_DELTA_FL_LZ4
        jz .lb_uncomp

        // Decompress [r14+32 .. r14+r13) into [r15+32 ..]
        lea rdi, [r14 + sch.KdbrDeltaChunkHdr.SIZE]
        lea rsi, [r13 - sch.KdbrDeltaChunkHdr.SIZE]
        lea rdx, [r15 + sch.KdbrDeltaChunkHdr.SIZE]
        mov ecx, REV_BLOB_CACHE_CAP - sch.KdbrDeltaChunkHdr.SIZE
        call lz4.lz4_decompress_block
        test rax, rax
        js .lb_bad
        lea r13, [rax + sch.KdbrDeltaChunkHdr.SIZE]
        jmp .lb_index_steps

    .lb_uncomp:
        // Copy uncompressed body [r14+32 .. r14+r13) -> [r15+32 ..]
        lea rdi, [r15 + sch.KdbrDeltaChunkHdr.SIZE]
        lea rsi, [r14 + sch.KdbrDeltaChunkHdr.SIZE]
        lea rdx, [r13 - sch.KdbrDeltaChunkHdr.SIZE]
        call mem.copy

    .lb_index_steps:
        // Walk steps using shared version-tagged dcod.kdbr_dec_step_hdr / kdbr_dec_delta (v2 + v1)
        mov eax, dword [r15 + sch.KdbrDeltaChunkHdr.step_count]
        cmp eax, sch.KDBR_MAX_BLOB_STEPS
        ja .lb_bad
        mov dword [rsp + 64], eax       // step_count
        movzx eax, word [r15 + sch.KdbrDeltaChunkHdr.version]
        mov dword [rsp + 68], eax       // version
        lea rbp, [r15 + sch.KdbrDeltaChunkHdr.SIZE]     // cur_ptr
        lea r14, [r15 + r13]                            // end_ptr
        xor r12d, r12d                                  // i = 0
    .lb_idx_lp:
        cmp r12d, dword [rsp + 64]
        jae .lb_idx_done
        // Record offset (cur_ptr - r15)
        mov rax, rbp
        sub rax, r15
        mov r8, qword [rbx + RevCtx.blob_step_offs]
        mov dword [r8 + r12 * 4], eax

        mov rdi, rbp
        mov rsi, r14
        mov edx, dword [rsp + 68]
        mov rcx, r12
        add rcx, qword [r15 + sch.KdbrDeltaChunkHdr.first_step]
        lea r8, [rsp + 0]               // KdbrDecStep*
        call dcod.kdbr_dec_step_hdr
        test rax, rax
        jz .lb_bad
        mov rbp, rax                    // body_ptr
        // Fast advance for v2 (next_step_ptr != 0)
        mov rax, qword [rsp + dcod.KdbrDecStep.next_step_ptr]
        test rax, rax
        jz .lb_idx_v1_skip
        mov rbp, rax
        inc r12d
        jmp .lb_idx_lp
    .lb_idx_v1_skip:
        mov ecx, dword [rsp + dcod.KdbrDecStep.delta_count]
    .lb_idx_v1_lp:
        test ecx, ecx
        jz .lb_idx_v1_done
        push rcx
        mov rdi, rbp
        mov rsi, r14
        mov edx, dword [rsp + 68 + 8]
        lea rcx, [rsp + 32 + 8]         // KdbrDecDelta*
        call dcod.kdbr_dec_delta
        pop rcx
        test rax, rax
        jz .lb_bad
        mov rbp, rax
        dec ecx
        jmp .lb_idx_v1_lp
    .lb_idx_v1_done:
        inc r12d
        jmp .lb_idx_lp
    .lb_idx_done:
        mov qword [rbx + RevCtx.cached_blob_len], r13
        mov rax, qword [r15 + sch.KdbrDeltaChunkHdr.first_step]
        mov qword [rbx + RevCtx.cached_first_step], rax
        mov eax, dword [rsp + 64]
        mov dword [rbx + RevCtx.cached_step_cnt], eax
        xor eax, eax
        jmp .lb_ret
    .lb_hit:
        xor eax, eax
        jmp .lb_ret
    .lb_bad:
        mov qword [rbx + RevCtx.cached_blob_off], 0
        mov rax, sch.REV_ERR_CORRUPT
    .lb_ret:
        add rsp, 72
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // _rev_find_step_hdr(rdi=RevCtx*, rsi=step_idx) -> rax=KdbrStepHdrV2* (in blob_cache) or 0
    _rev_find_step_hdr:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi

        // Fast path: check currently cached blob
        cmp qword [rbx + RevCtx.cached_blob_off], 0
        je .fs_bsearch
        mov rax, r12
        sub rax, qword [rbx + RevCtx.cached_first_step]
        mov ecx, dword [rbx + RevCtx.cached_step_cnt]
        cmp rax, rcx
        jb .fs_cached_ok

    .fs_bsearch:
        // Binary search blob_table[0..blob_count-1] for first_step <= r12 <= last_step
        xor eax, eax                    // lo = 0
        mov edx, dword [rbx + RevCtx.blob_count]
        test edx, edx
        jz .fs_none
        dec edx                         // hi = blob_count - 1
        mov r8, qword [rbx + RevCtx.blob_table]
    .fs_bs_lp:
        cmp eax, edx
        ja .fs_none
        lea ecx, [eax + edx]
        shr ecx, 1                      // mid
        imul r9, rcx, RevBlobLoc.SIZE
        cmp r12, qword [r8 + r9 + RevBlobLoc.first_step]
        jb .fs_go_lo
        cmp r12, qword [r8 + r9 + RevBlobLoc.last_step]
        ja .fs_go_hi
        // Found blob mid! Load it.
        mov rsi, qword [r8 + r9 + RevBlobLoc.blob_off]
        mov rdi, rbx
        call _rev_load_blob
        test rax, rax
        js .fs_none
        mov rax, r12
        sub rax, qword [rbx + RevCtx.cached_first_step]
        jmp .fs_cached_ok
    .fs_go_lo:
        test ecx, ecx
        jz .fs_none
        lea edx, [ecx - 1]
        jmp .fs_bs_lp
    .fs_go_hi:
        lea eax, [ecx + 1]
        jmp .fs_bs_lp

    .fs_cached_ok:
        mov r8, qword [rbx + RevCtx.blob_step_offs]
        mov eax, dword [r8 + rax * 4]
        add rax, qword [rbx + RevCtx.blob_cache]
        pop r12
        pop rbx
        ret
    .fs_none:
        xor eax, eax
        pop r12
        pop rbx
        ret

    // _rev_find_or_add_page(rdi=RevCtx*, rsi=page_addr, rdx=create_if_missing) -> rax=page_data_ptr or 0
    _rev_find_or_add_page:
        push rbx
        push r12
        mov rbx, rdi
        mov r8, qword [rbx + RevCtx.live_page_addrs]
        mov ecx, dword [rbx + RevCtx.live_page_cnt]
        xor eax, eax
    .fp_loop:
        cmp eax, ecx
        jae .fp_miss
        cmp qword [r8 + rax * 8], rsi
        je .fp_found
        inc eax
        jmp .fp_loop
    .fp_found:
        shl rax, 12                     // * 4096
        add rax, qword [rbx + RevCtx.live_page_data]
        pop r12
        pop rbx
        ret
    .fp_miss:
        test rdx, rdx
        jz .fp_null
        cmp ecx, REV_MAX_LIVE_PAGES
        jae .fp_null
        mov qword [r8 + rcx * 8], rsi
        mov r12, rcx
        inc ecx
        mov dword [rbx + RevCtx.live_page_cnt], ecx
        shl r12, 12
        add r12, qword [rbx + RevCtx.live_page_data]
        mov rdi, r12
        mov esi, sch.KDBR_PAGE_SIZE
        call mem.zero
        mov rax, r12
        pop r12
        pop rbx
        ret
    .fp_null:
        xor eax, eax
        pop r12
        pop rbx
        ret

    // _rev_write_mem_bytes(rdi=RevCtx*, rsi=addr, rdx=src_ptr, rcx=len)
    _rev_write_mem_bytes:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov r12, rsi                    // addr
        mov r13, rdx                    // src
        mov r14, rcx                    // remaining
    .wm_loop:
        test r14, r14
        jz .wm_done
        mov rsi, r12
        and rsi, -4096
        mov rdi, rbx
        mov edx, 1                      // create_if_missing = 1
        call _rev_find_or_add_page
        test rax, rax
        jz .wm_done
        mov r8, r12
        and r8, 4095                    // offset in page
        mov r9d, 4096
        sub r9, r8                      // space left in page
        cmp r9, r14
        jbe .wm_copy
        mov r9, r14
    .wm_copy:
        lea r10, [rax + r8]
        xor r11d, r11d
    .wm_b:
        cmp r11, r9
        jae .wm_adv
        mov al, byte [r13 + r11]
        mov byte [r10 + r11], al
        inc r11
        jmp .wm_b
    .wm_adv:
        add r12, r9
        add r13, r9
        sub r14, r9
        jmp .wm_loop
    .wm_done:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _rev_restore_keyframe(rdi=RevCtx*, rsi=kf_idx) -> rax=REV_OK or neg_err
    _rev_restore_keyframe:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48                     // [rsp+0]=cur_kf_page, [rsp+8]=dest_ptr, [rsp+16]=target_kf_idx, [rsp+24]=e, [rsp+32]=target_kf_ptr
        mov rbx, rdi
        mov qword [rsp + 16], rsi
        mov r12, rsi
        shl r12, 5                      // * RevKeyframe.SIZE (32)
        add r12, qword [rbx + RevCtx.kf_table]
        mov qword [rsp + 32], r12

        // Read KTR_CHUNK_REG_IMAGE into scratch_buf
        mov rdi, rbx
        mov rsi, qword [r12 + RevKeyframe.reg_chunk_off]
        mov rdx, qword [rbx + RevCtx.scratch_buf]
        mov ecx, REV_BLOB_CACHE_CAP
        call _rev_read_raw_chunk
        test rax, rax
        js .rk_ret
        cmp rax, 56 + pt.UserRegsX64.SIZE
        jb .rk_inexact

        mov r13, qword [rbx + RevCtx.scratch_buf]
        // Restore UserRegsX64 from offset +56
        lea rdi, [rbx + RevCtx.cur_regs]
        lea rsi, [r13 + 56]
        mov edx, pt.UserRegsX64.SIZE
        call mem.copy

        // Restore xstate if present
        mov r14d, dword [r13 + 40 + sch.KdbrRegSnapExt.xstate_bytes]
        cmp r14d, sch.KDBR_MAX_XSTATE_BYTES
        jbe .rk_xs_ok
        mov r14d, sch.KDBR_MAX_XSTATE_BYTES
    .rk_xs_ok:
        mov dword [rbx + RevCtx.xstate_size], r14d
        test r14d, r14d
        jz .rk_pages
        mov rdi, qword [rbx + RevCtx.cur_xstate]
        lea rsi, [r13 + 56 + pt.UserRegsX64.SIZE]
        mov edx, r14d
        call mem.copy

    .rk_pages:
        // Reset live pages and unknown ranges
        mov dword [rbx + RevCtx.live_page_cnt], 0
        mov dword [rbx + RevCtx.unk_count], 0

        // Overlay dirty page snapshots from epoch 0 .. target_kf_idx
        mov qword [rsp + 24], 0         // e = 0
    .rk_eloop:
        mov rax, qword [rsp + 24]
        cmp rax, qword [rsp + 16]
        ja .rk_done
        shl rax, 5
        add rax, qword [rbx + RevCtx.kf_table]
        mov r13d, dword [rax + RevKeyframe.first_page_idx]
        mov r14d, dword [rax + RevKeyframe.page_count]
        xor r15d, r15d
    .rk_ploop:
        cmp r15d, r14d
        jae .rk_enext
        lea rax, [r13 + r15]
        shl rax, 5                      // * RevKfPage.SIZE
        add rax, qword [rbx + RevCtx.kf_pages]
        mov qword [rsp + 0], rax
        mov rsi, qword [rax + RevKfPage.page_addr]
        mov rdi, rbx
        mov edx, 1
        call _rev_find_or_add_page
        test rax, rax
        jz .rk_pnext
        mov qword [rsp + 8], rax        // dest page ptr
        mov rcx, qword [rsp + 0]
        cmp dword [rcx + RevKfPage.page_flags], ev.SNAP_PAGE_ZERO
        je .rk_zero_page
        // Read full 4096B page image into scratch_buf
        mov rdi, rbx
        mov rsi, qword [rcx + RevKfPage.chunk_off]
        mov rdx, qword [rbx + RevCtx.scratch_buf]
        mov ecx, ev.KtrSnapshotPageHdr.SIZE + sch.KDBR_PAGE_SIZE
        call _rev_read_raw_chunk
        cmp rax, ev.KtrSnapshotPageHdr.SIZE + sch.KDBR_PAGE_SIZE
        jne .rk_inexact
        mov rdi, qword [rsp + 8]
        mov rsi, qword [rbx + RevCtx.scratch_buf]
        add rsi, ev.KtrSnapshotPageHdr.SIZE
        mov edx, sch.KDBR_PAGE_SIZE
        call mem.copy
        jmp .rk_pnext
    .rk_zero_page:
        mov rdi, qword [rsp + 8]
        mov esi, sch.KDBR_PAGE_SIZE
        call mem.zero
    .rk_pnext:
        inc r15d
        jmp .rk_ploop
    .rk_enext:
        inc qword [rsp + 24]
        jmp .rk_eloop

    .rk_done:
        mov r12, qword [rsp + 32]
        mov rax, qword [r12 + RevKeyframe.step_idx]
        mov qword [rbx + RevCtx.cur_step], rax
        xor eax, eax
        jmp .rk_ret
    .rk_inexact:
        mov rax, sch.REV_ERR_INEXACT
    .rk_ret:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _rev_apply_step(rdi=RevCtx*, rsi=step_idx, rdx=direction: 0=fwd, 1=bwd) -> rax=REV_OK or neg_err
    _rev_apply_step:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 96                     // [rsp+0]=dir, [rsp+8]=blob_end, [rsp+16]=version, [rsp+32..63]=KdbrDecStep, [rsp+64..95]=KdbrDecDelta
        mov rbx, rdi
        mov r12, rsi                    // step_idx
        mov qword [rsp + 0], rdx        // dir (0=fwd, 1=bwd)

        mov rdi, rbx
        mov rsi, r12
        call _rev_find_step_hdr
        test rax, rax
        jz .as_inexact

        mov r8, qword [rbx + RevCtx.blob_cache]
        mov r9, r8
        add r9, qword [rbx + RevCtx.cached_blob_len]
        mov qword [rsp + 8], r9         // blob_end
        movzx edx, word [r8 + sch.KdbrDeltaChunkHdr.version]
        mov qword [rsp + 16], rdx       // version

        // Decode step header via shared version-tagged codec (v2 + legacy v1)
        mov rdi, rax
        mov rsi, r9
        // rdx = version
        mov rcx, r12
        lea r8, [rsp + 32]              // KdbrDecStep*
        call dcod.kdbr_dec_step_hdr
        test rax, rax
        jz .as_inexact
        mov rbp, rax                    // body_ptr
        mov r14d, dword [rsp + 32 + dcod.KdbrDecStep.delta_count]
        xor r15d, r15d

    .as_dloop:
        cmp r15d, r14d
        jae .as_ok
        mov rdi, rbp
        mov rsi, qword [rsp + 8]
        mov rdx, qword [rsp + 16]
        lea rcx, [rsp + 64]             // KdbrDecDelta*
        call dcod.kdbr_dec_delta
        test rax, rax
        jz .as_inexact
        mov rbp, rax                    // advance rbp to next delta

        mov eax, dword [rsp + 64 + dcod.KdbrDecDelta.kind]
        mov r13, qword [rsp + 64 + dcod.KdbrDecDelta.payload_ptr]

        cmp eax, sch.DELTA_REG_GP
        je .as_reg_gp_xor
        cmp eax, sch.DELTA_MEM
        je .as_mem
        cmp eax, sch.DELTA_XSTATE
        je .as_xstate
        cmp eax, sch.DELTA_MEM_UNKNOWN
        je .as_unk
        cmp eax, sch.DELTA_STOP_EVENT
        je .as_stop
        jmp .as_dnext

    .as_reg_gp_xor:
        mov eax, dword [rsp + 64 + dcod.KdbrDecDelta.reg_idx]
        cmp eax, 27
        jae .as_inexact
        mov r8, qword [rsp + 64 + dcod.KdbrDecDelta.xor_val]
        xor qword [rbx + RevCtx.cur_regs + rax * 8], r8
        jmp .as_dnext

    .as_mem:
        mov rsi, qword [r13 + sch.KdbrDeltaMemHdr.addr]
        mov ecx, dword [r13 + sch.KdbrDeltaMemHdr.len]
        test dword [r13 + sch.KdbrDeltaMemHdr.mem_flags], sch.DMEM_ZERO_PAGE
        jnz .as_mem_zpage
        lea rdx, [r13 + sch.KdbrDeltaMemHdr.SIZE]
        cmp qword [rsp + 0], 0
        jne .as_mem_bwd
        // Forward: use new_bytes at +len
        add rdx, rcx
        mov rdi, rbx
        call _rev_write_mem_bytes
        jmp .as_dnext
    .as_mem_zpage:
        // Anonymous zero page: ensure page exists in live_pages (zero-initialized)
        and rsi, -4096
        mov rdi, rbx
        mov edx, 1
        call _rev_find_or_add_page
        jmp .as_dnext
    .as_mem_bwd:
        // Backward: if DMEM_OLD_UNKNOWN, mark range unknown; else restore old_bytes
        test dword [r13 + sch.KdbrDeltaMemHdr.mem_flags], sch.DMEM_OLD_UNKNOWN
        jnz .as_mem_unk_bwd
        mov rdi, rbx
        call _rev_write_mem_bytes
        jmp .as_dnext
    .as_mem_unk_bwd:
        mov eax, dword [rbx + RevCtx.unk_count]
        cmp eax, sch.KDBR_MAX_UNKNOWN_RANGES
        jae .as_dnext
        shl rax, 5
        add rax, qword [rbx + RevCtx.unk_ranges]
        mov qword [rax + RevUnknownRange.addr], rsi
        mov qword [rax + RevUnknownRange.len], rcx
        mov qword [rax + RevUnknownRange.added_step], r12
        mov dword [rax + RevUnknownRange.reason], sch.UNK_UNREADABLE
        mov dword [rax + RevUnknownRange.active], 1
        inc dword [rbx + RevCtx.unk_count]
        jmp .as_dnext

    .as_xstate:
        mov eax, dword [r13 + sch.KdbrDeltaXstateHdr.offset]
        mov ecx, dword [r13 + sch.KdbrDeltaXstateHdr.len]
        lea r8d, [eax + ecx]
        cmp r8d, sch.KDBR_MAX_XSTATE_BYTES
        ja .as_dnext
        mov rdi, qword [rbx + RevCtx.cur_xstate]
        add rdi, rax
        lea rsi, [r13 + sch.KdbrDeltaXstateHdr.SIZE]
        cmp qword [rsp + 0], 0
        jne .as_xs_do
        add rsi, rcx                    // forward: new_bytes
    .as_xs_do:
        mov edx, ecx
        call mem.copy
        jmp .as_dnext

    .as_unk:
        cmp qword [rsp + 0], 0
        jne .as_unk_bwd
        mov eax, dword [rbx + RevCtx.unk_count]
        cmp eax, sch.KDBR_MAX_UNKNOWN_RANGES
        jae .as_dnext
        shl rax, 5
        add rax, qword [rbx + RevCtx.unk_ranges]
        mov rcx, qword [r13 + sch.KdbrDeltaMemUnknown.addr]
        mov qword [rax + RevUnknownRange.addr], rcx
        mov rcx, qword [r13 + sch.KdbrDeltaMemUnknown.len]
        mov qword [rax + RevUnknownRange.len], rcx
        mov qword [rax + RevUnknownRange.added_step], r12
        mov ecx, dword [r13 + sch.KdbrDeltaMemUnknown.reason]
        mov dword [rax + RevUnknownRange.reason], ecx
        mov dword [rax + RevUnknownRange.active], 1
        inc dword [rbx + RevCtx.unk_count]
        jmp .as_dnext
    .as_unk_bwd:
        // Deactivate unknown ranges added at r12
        mov ecx, dword [rbx + RevCtx.unk_count]
        xor eax, eax
        mov r8, qword [rbx + RevCtx.unk_ranges]
    .as_ub_loop:
        cmp eax, ecx
        jae .as_dnext
        mov r9, rax
        shl r9, 5
        cmp qword [r8 + r9 + RevUnknownRange.added_step], r12
        jne .as_ub_next
        mov dword [r8 + r9 + RevUnknownRange.active], 0
    .as_ub_next:
        inc eax
        jmp .as_ub_loop

    .as_stop:
        mov eax, dword [r13 + sch.KdbrDeltaStop.stop_kind]
        mov dword [rbx + RevCtx.last_stop_kind], eax
        mov eax, dword [r13 + sch.KdbrDeltaStop.code]
        mov dword [rbx + RevCtx.last_stop_code], eax
        mov rax, qword [r13 + sch.KdbrDeltaStop.val0]
        mov qword [rbx + RevCtx.last_stop_val0], rax

    .as_dnext:
        inc r15d
        jmp .as_dloop

    .as_ok:
        cmp qword [rsp + 0], 0
        jne .as_dec
        inc qword [rbx + RevCtx.cur_step]
        xor eax, eax
        jmp .as_ret
    .as_dec:
        dec qword [rbx + RevCtx.cur_step]
        xor eax, eax
        jmp .as_ret
    .as_inexact:
        mov dword [rbx + RevCtx.exact], 0
        mov dword [rbx + RevCtx.inexact_err], sch.REV_ERR_INEXACT
        mov rax, sch.REV_ERR_INEXACT
    .as_ret:
        add rsp, 96
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // rev_open(rdi=RevCtx*, rsi=io_vtable, rdx=io_ctx, rcx=work_buf, r8=work_cap) -> rax=REV_OK or neg_err
    rev_open:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        // [rsp+0..95]   KtrChunkHeader
        // [rsp+96..111] valid_end_off, chunk_off
        // [rsp+112..127] io_vtable, io_ctx
        sub rsp, 128
        mov rbx, rdi
        mov qword [rsp + 112], rsi
        mov qword [rsp + 120], rdx

        // Require work_cap >= 4 MiB (4194304)
        cmp r8, 4194304
        jb .ro_inval

        // Zero RevCtx
        mov rdi, rbx
        mov esi, RevCtx.SIZE
        push rcx
        call mem.zero
        pop rcx

        // Partition work_buf (4 MiB — supports >50M steps via chunk-level blob index!):
        //   +0        kf_table (4096 * 32B = 131072B)
        //   +131072   kf_pages (8192 * 32B = 262144B)
        //   +393216   blob_table (16384 * 24B = 393216B)
        //   +786432   blob_step_offs (16384 * 4B = 65536B)
        //   +851968   blob_cache (327680B)
        //   +1179648  scratch_buf (327680B)
        //   +1507328  live_page_addrs (2048B)
        //   +1509376  live_page_data (1048576B = 256 * 4096B)
        //   +2557952  cur_xstate (4096B)
        //   +2562048  unk_ranges (4096B)
        //   +2566144  bps (768B)
        mov qword [rbx + RevCtx.kf_table], rcx
        lea rax, [rcx + 131072]
        mov qword [rbx + RevCtx.kf_pages], rax
        lea rax, [rcx + 393216]
        mov qword [rbx + RevCtx.blob_table], rax
        lea rax, [rcx + 786432]
        mov qword [rbx + RevCtx.blob_step_offs], rax
        lea rax, [rcx + 851968]
        mov qword [rbx + RevCtx.blob_cache], rax
        lea rax, [rcx + 1179648]
        mov qword [rbx + RevCtx.scratch_buf], rax
        lea rax, [rcx + 1507328]
        mov qword [rbx + RevCtx.live_page_addrs], rax
        lea rax, [rcx + 1509376]
        mov qword [rbx + RevCtx.live_page_data], rax
        lea rax, [rcx + 2557952]
        mov qword [rbx + RevCtx.cur_xstate], rax
        lea rax, [rcx + 2562048]
        mov qword [rbx + RevCtx.unk_ranges], rax
        lea rax, [rcx + 2566144]
        mov qword [rbx + RevCtx.bps], rax
        mov dword [rbx + RevCtx.target_src_id], sch.KDBR_SRC_AUDIT

        // Open KtrReader
        lea rdi, [rbx + RevCtx.ktr_reader]
        mov rsi, qword [rsp + 112]
        mov rdx, qword [rsp + 120]
        mov rcx, qword [rbx + RevCtx.scratch_buf]
        mov r8d, REV_BLOB_CACHE_CAP
        call rdr.ktr_reader_open
        test rax, rax
        js .ro_corrupt

        // Validate ALL chunks without truncating: any torn/corrupt chunk => exactness REFUSED!
        lea rdi, [rbx + RevCtx.ktr_reader]
        xor esi, esi                    // do_truncate = 0
        call rdr.ktr_reader_validate_and_recover
        test rax, rax
        js .ro_corrupt
        mov rax, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.valid_end_off]
        cmp rax, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.file_size]
        jne .ro_corrupt
        mov qword [rsp + 96], rax       // valid_end_off

        // Assume exact until proven otherwise
        mov dword [rbx + RevCtx.exact], 1
        mov dword [rbx + RevCtx.inexact_err], 0

        // Walk all chunks from offset 128 to valid_end_off
        mov r12d, fmt.KtrFileHeader.SIZE
    .ro_chunk_loop:
        cmp r12, qword [rsp + 96]
        jae .ro_scan_done

        // Read 96-byte KtrChunkHeader
        mov rax, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_vtable]
        mov rdi, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_ctx]
        mov rsi, r12
        mov rdx, rsp
        mov ecx, fmt.KtrChunkHeader.SIZE
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, fmt.KtrChunkHeader.SIZE
        jne .ro_corrupt

        movzx eax, word [rsp + fmt.KtrChunkHeader.kind]
        cmp eax, fmt.KTR_CHUNK_LOSS
        je .ro_loss_seen
        cmp eax, fmt.KTR_CHUNK_REG_IMAGE
        je .ro_reg_chunk
        cmp eax, fmt.KTR_CHUNK_PAGE_IMAGE
        je .ro_page_chunk
        cmp eax, fmt.KTR_CHUNK_BLOB
        je .ro_blob_chunk
        cmp eax, fmt.KTR_CHUNK_EVENT_COLUMNS
        je .ro_ev_chunk
        jmp .ro_chunk_next

    .ro_loss_seen:
        mov dword [rbx + RevCtx.exact], 0
        mov dword [rbx + RevCtx.inexact_err], sch.REV_ERR_INEXACT
        jmp .ro_chunk_next

    .ro_reg_chunk:
        // Filter by target_src_id (multi-thread traces have separate per-thread streams)
        mov eax, dword [rsp + fmt.KtrChunkHeader.source_id]
        cmp eax, dword [rbx + RevCtx.target_src_id]
        jne .ro_chunk_next
        // Read 40B KtrSnapshotRegHdr from payload
        mov rax, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_vtable]
        mov rdi, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_ctx]
        lea rsi, [r12 + fmt.KtrChunkHeader.SIZE]
        mov rdx, qword [rbx + RevCtx.scratch_buf]
        mov ecx, ev.KtrSnapshotRegHdr.SIZE
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, ev.KtrSnapshotRegHdr.SIZE
        jne .ro_corrupt
        mov ecx, dword [rbx + RevCtx.kf_count]
        cmp ecx, sch.KDBR_MAX_KEYFRAMES
        jae .ro_chunk_next
        mov r13, rcx
        shl r13, 5
        add r13, qword [rbx + RevCtx.kf_table]
        mov r14, qword [rbx + RevCtx.scratch_buf]
        mov rax, qword [r14 + ev.KtrSnapshotRegHdr.local_tick]
        mov qword [r13 + RevKeyframe.step_idx], rax
        mov rax, qword [r14 + ev.KtrSnapshotRegHdr.snapshot_epoch]
        mov qword [r13 + RevKeyframe.epoch], rax
        mov qword [r13 + RevKeyframe.reg_chunk_off], r12
        mov eax, dword [rbx + RevCtx.kf_page_count]
        mov dword [r13 + RevKeyframe.first_page_idx], eax
        mov dword [r13 + RevKeyframe.page_count], 0
        inc dword [rbx + RevCtx.kf_count]
        jmp .ro_chunk_next

    .ro_page_chunk:
        mov eax, dword [rsp + fmt.KtrChunkHeader.source_id]
        cmp eax, dword [rbx + RevCtx.target_src_id]
        jne .ro_chunk_next
        // Read 32B KtrSnapshotPageHdr from payload
        mov rax, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_vtable]
        mov rdi, qword [rbx + RevCtx.ktr_reader + rdr.KtrReader.io_ctx]
        lea rsi, [r12 + fmt.KtrChunkHeader.SIZE]
        mov rdx, qword [rbx + RevCtx.scratch_buf]
        mov ecx, ev.KtrSnapshotPageHdr.SIZE
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.ktr_io_read_at
        cmp rax, ev.KtrSnapshotPageHdr.SIZE
        jne .ro_corrupt
        mov ecx, dword [rbx + RevCtx.kf_page_count]
        cmp ecx, REV_MAX_KF_PAGES
        jae .ro_chunk_next
        mov r13, rcx
        shl r13, 5
        add r13, qword [rbx + RevCtx.kf_pages]
        mov r14, qword [rbx + RevCtx.scratch_buf]
        mov rax, qword [r14 + ev.KtrSnapshotPageHdr.page_addr]
        mov qword [r13 + RevKfPage.page_addr], rax
        mov qword [r13 + RevKfPage.chunk_off], r12
        mov rax, qword [r14 + ev.KtrSnapshotPageHdr.snapshot_epoch]
        mov qword [r13 + RevKfPage.epoch], rax
        mov eax, dword [r14 + ev.KtrSnapshotPageHdr.page_flags]
        mov dword [r13 + RevKfPage.page_flags], eax
        inc dword [rbx + RevCtx.kf_page_count]
        // Link to latest keyframe if epoch matches
        mov eax, dword [rbx + RevCtx.kf_count]
        test eax, eax
        jz .ro_chunk_next
        dec eax
        shl rax, 5
        add rax, qword [rbx + RevCtx.kf_table]
        mov rcx, qword [r13 + RevKfPage.epoch]
        cmp qword [rax + RevKeyframe.epoch], rcx
        jne .ro_chunk_next
        inc dword [rax + RevKeyframe.page_count]
        jmp .ro_chunk_next

    .ro_blob_chunk:
        // Filter by target_src_id
        mov eax, dword [rsp + fmt.KtrChunkHeader.source_id]
        cmp eax, dword [rbx + RevCtx.target_src_id]
        jne .ro_chunk_next
        // Load & validate blob (decompresses LZ4 and indexes step offsets)
        mov rdi, rbx
        mov rsi, r12
        call _rev_load_blob
        test rax, rax
        js .ro_corrupt
        mov r13, qword [rbx + RevCtx.blob_cache]
        mov r14, qword [rbx + RevCtx.cached_blob_len]
        cmp r14, sch.KdbrDeltaChunkHdr.SIZE
        jb .ro_chunk_next
        cmp dword [r13 + sch.KdbrDeltaChunkHdr.magic], sch.KDBR_DELTA_MAGIC
        jne .ro_chunk_next

        // Verify strict contiguous step range: first_step == total_steps
        mov rax, qword [r13 + sch.KdbrDeltaChunkHdr.first_step]
        cmp rax, qword [rbx + RevCtx.total_steps]
        jne .ro_inexact_mark
        mov r15d, dword [r13 + sch.KdbrDeltaChunkHdr.step_count]
        test r15d, r15d
        jz .ro_chunk_next
        mov ecx, dword [rbx + RevCtx.blob_count]
        cmp ecx, sch.KDBR_MAX_BLOBS
        jae .ro_inexact_mark
        imul r9, rcx, RevBlobLoc.SIZE
        add r9, qword [rbx + RevCtx.blob_table]
        mov qword [r9 + RevBlobLoc.blob_off], r12
        mov qword [r9 + RevBlobLoc.first_step], rax
        mov rdx, qword [r13 + sch.KdbrDeltaChunkHdr.last_step]
        mov qword [r9 + RevBlobLoc.last_step], rdx
        inc dword [rbx + RevCtx.blob_count]
        add qword [rbx + RevCtx.total_steps], r15
        jmp .ro_chunk_next

    .ro_ev_chunk:
        // Filter by target_src_id
        mov eax, dword [rsp + fmt.KtrChunkHeader.source_id]
        cmp eax, dword [rbx + RevCtx.target_src_id]
        jne .ro_chunk_next
        // Decode event chunk into blob_cache (320 KiB >= 1024*64B) to count EVT_CPU_INSN
        lea rdi, [rbx + RevCtx.ktr_reader]
        mov rsi, r12
        xor edx, edx
        mov rcx, qword [rbx + RevCtx.blob_cache]
        mov r8d, 4096
        call rdr.ktr_reader_read_chunk_at
        mov qword [rbx + RevCtx.cached_blob_off], 0     // invalidate blob_cache
        test rax, rax
        js .ro_corrupt
        mov r13, qword [rbx + RevCtx.blob_cache]
        xor ecx, ecx
    .ro_ev_cnt:
        cmp rcx, rax
        jae .ro_chunk_next
        mov rdx, rcx
        shl rdx, 6
        cmp word [r13 + rdx + ev.KtrEvent.kind], ev.EVT_CPU_INSN
        jne .ro_ev_next
        inc qword [rbx + RevCtx.insn_ev_count]
    .ro_ev_next:
        inc rcx
        jmp .ro_ev_cnt

    .ro_inexact_mark:
        mov dword [rbx + RevCtx.exact], 0
        mov dword [rbx + RevCtx.inexact_err], sch.REV_ERR_INEXACT

    .ro_chunk_next:
        mov rax, qword [rsp + fmt.KtrChunkHeader.stored_bytes]
        add rax, 7
        and rax, -8
        lea r12, [r12 + rax + fmt.KtrChunkHeader.SIZE + fmt.KtrChunkTrailer.SIZE]
        jmp .ro_chunk_loop

    .ro_scan_done:
        // Exactness check: must have >= 1 keyframe at step 0, and delta steps == insn_ev_count!
        cmp dword [rbx + RevCtx.exact], 0
        je .ro_refuse_inexact
        cmp dword [rbx + RevCtx.kf_count], 0
        je .ro_refuse_inexact
        mov rax, qword [rbx + RevCtx.total_steps]
        cmp rax, qword [rbx + RevCtx.insn_ev_count]
        jne .ro_refuse_inexact

        // Load initial keyframe 0
        mov rdi, rbx
        xor esi, esi
        call _rev_restore_keyframe
        test rax, rax
        js .ro_refuse_inexact
        xor eax, eax
        jmp .ro_ret

    .ro_refuse_inexact:
        mov dword [rbx + RevCtx.exact], 0
        mov dword [rbx + RevCtx.inexact_err], sch.REV_ERR_INEXACT
        mov rax, sch.REV_ERR_INEXACT
        jmp .ro_ret
    .ro_corrupt:
        mov dword [rbx + RevCtx.exact], 0
        mov dword [rbx + RevCtx.inexact_err], sch.REV_ERR_CORRUPT
        mov rax, sch.REV_ERR_CORRUPT
        jmp .ro_ret
    .ro_inval:
        mov rax, sch.REV_ERR_INVALID
    .ro_ret:
        add rsp, 128
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // rev_goto(rdi=RevCtx*, rsi=target_step) -> rax=REV_OK or neg_err
    rev_goto:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov r12, rsi

        cmp dword [rbx + RevCtx.exact], 0
        je .gt_inexact
        cmp r12, qword [rbx + RevCtx.total_steps]
        ja .gt_bounds
        cmp r12, qword [rbx + RevCtx.cur_step]
        je .gt_ok

        // Find nearest keyframe with kf.step_idx <= target_step
        xor r13d, r13d                  // best_kf_idx = 0
        xor ecx, ecx
        mov edx, dword [rbx + RevCtx.kf_count]
        mov r8, qword [rbx + RevCtx.kf_table]
    .gt_find_kf:
        cmp ecx, edx
        jae .gt_kf_found
        mov rax, rcx
        shl rax, 5
        cmp qword [r8 + rax + RevKeyframe.step_idx], r12
        ja .gt_kf_found
        mov r13d, ecx
        inc ecx
        jmp .gt_find_kf

    .gt_kf_found:
        mov rax, r13
        shl rax, 5
        mov r14, qword [r8 + rax + RevKeyframe.step_idx]    // kf_step
        mov r9, r12
        sub r9, r14                     // dist_from_kf = target - kf_step

        mov r10, qword [rbx + RevCtx.cur_step]
        cmp r10, r12
        ja .gt_chk_bwd
        // cur_step < target_step: compare (target - cur) vs dist_from_kf
        mov rax, r12
        sub rax, r10
        cmp rax, r9
        jbe .gt_walk_fwd
        jmp .gt_use_kf
    .gt_chk_bwd:
        // cur_step > target_step: compare (cur - target) vs dist_from_kf
        mov rax, r10
        sub rax, r12
        cmp rax, r9
        jbe .gt_walk_bwd

    .gt_use_kf:
        mov rdi, rbx
        mov rsi, r13
        call _rev_restore_keyframe
        test rax, rax
        js .gt_ret

    .gt_walk_fwd:
        mov rsi, qword [rbx + RevCtx.cur_step]
        cmp rsi, r12
        jae .gt_ok
        mov rdi, rbx
        xor edx, edx                    // dir = 0 (fwd)
        call _rev_apply_step
        test rax, rax
        js .gt_ret
        jmp .gt_walk_fwd

    .gt_walk_bwd:
        mov rsi, qword [rbx + RevCtx.cur_step]
        cmp rsi, r12
        jbe .gt_ok
        dec rsi
        mov rdi, rbx
        mov edx, 1                      // dir = 1 (bwd)
        call _rev_apply_step
        test rax, rax
        js .gt_ret
        jmp .gt_walk_bwd

    .gt_ok:
        xor eax, eax
        jmp .gt_ret
    .gt_inexact:
        movsxd rax, dword [rbx + RevCtx.inexact_err]
        test rax, rax
        js .gt_ret
        mov rax, sch.REV_ERR_INEXACT
        jmp .gt_ret
    .gt_bounds:
        mov rax, sch.REV_ERR_BOUNDS
    .gt_ret:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rev_step_forward(rdi=RevCtx*) -> rax=REV_OK or neg_err
    rev_step_forward:
        mov rsi, qword [rdi + RevCtx.cur_step]
        inc rsi
        jmp rev_goto

    // rev_step_backward(rdi=RevCtx*) -> rax=REV_OK or neg_err
    rev_step_backward:
        mov rsi, qword [rdi + RevCtx.cur_step]
        test rsi, rsi
        jz .sb_bounds
        dec rsi
        jmp rev_goto
    .sb_bounds:
        mov rax, sch.REV_ERR_BOUNDS
        ret

    // rev_read_mem(rdi=RevCtx*, rsi=addr, rdx=out_buf, rcx=len) -> rax=REV_OK or neg_err
    rev_read_mem:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov r12, rsi                    // addr
        mov r13, rdx                    // out_buf
        mov r14, rcx                    // len

        cmp dword [rbx + RevCtx.exact], 0
        je .rm_inexact

        // Check active unknown ranges for overlap with [addr, addr + len)
        mov eax, dword [rbx + RevCtx.unk_count]
        mov r8, qword [rbx + RevCtx.unk_ranges]
        lea r9, [r12 + r14]             // req_end
        xor r10d, r10d
    .rm_unk_chk:
        cmp r10d, eax
        jae .rm_read_loop
        mov r11, r10
        shl r11, 5
        cmp dword [r8 + r11 + RevUnknownRange.active], 0
        je .rm_unk_next
        mov rcx, qword [r8 + r11 + RevUnknownRange.addr]
        mov rdx, qword [r8 + r11 + RevUnknownRange.len]
        cmp rdx, -1
        je .rm_unknown                  // whole-address-space unknown!
        add rdx, rcx                    // unk_end
        cmp r9, rcx
        jbe .rm_unk_next
        cmp r12, rdx
        jae .rm_unk_next
        jmp .rm_unknown
    .rm_unk_next:
        inc r10d
        jmp .rm_unk_chk

    .rm_read_loop:
        test r14, r14
        jz .rm_ok
        mov rsi, r12
        and rsi, -4096
        mov rdi, rbx
        xor edx, edx                    // create_if_missing = 0!
        call _rev_find_or_add_page
        test rax, rax
        jz .rm_unknown                  // uncaptured page -> unknown, never fabricated zeros!
        mov r8, r12
        and r8, 4095
        mov r9d, 4096
        sub r9, r8
        cmp r9, r14
        jbe .rm_cpy
        mov r9, r14
    .rm_cpy:
        lea r10, [rax + r8]
        xor r11d, r11d
    .rm_b:
        cmp r11, r9
        jae .rm_adv
        mov al, byte [r10 + r11]
        mov byte [r13 + r11], al
        inc r11
        jmp .rm_b
    .rm_adv:
        add r12, r9
        add r13, r9
        sub r14, r9
        jmp .rm_read_loop

    .rm_ok:
        xor eax, eax
        jmp .rm_ret
    .rm_inexact:
        mov rax, sch.REV_ERR_INEXACT
        jmp .rm_ret
    .rm_unknown:
        mov rax, sch.REV_ERR_UNKNOWN_MEM
    .rm_ret:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rev_add_bp(rdi=RevCtx*, rsi=kind, rdx=addr, rcx=len) -> rax=bp_id or neg_err
    rev_add_bp:
        mov eax, dword [rdi + RevCtx.bp_count]
        cmp eax, sch.KDBR_MAX_REV_BPS
        jae .ab_full
        mov r8, rax
        imul r8, r8, RevBp.SIZE
        add r8, qword [rdi + RevCtx.bps]
        inc eax
        mov dword [rdi + RevCtx.bp_count], eax
        mov dword [r8 + RevBp.kind], esi
        mov dword [r8 + RevBp.id], eax
        mov qword [r8 + RevBp.addr], rdx
        mov qword [r8 + RevBp.len], rcx
        ret
    .ab_full:
        mov rax, sch.REV_ERR_INVALID
        ret

    // rev_continue_backward(rdi=RevCtx*, rsi=out_reason_u32*, rdx=out_id_u32*) -> rax=REV_OK or REV_ERR_NOT_FOUND
    rev_continue_backward:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 104                    // [rsp+0]=out_reason, [rsp+8]=out_id, [rsp+16]=blob_end, [rsp+24]=version, [rsp+32..63]=KdbrDecStep, [rsp+64..95]=KdbrDecDelta
        mov rbx, rdi
        mov qword [rsp + 0], rsi
        mov qword [rsp + 8], rdx

        cmp dword [rbx + RevCtx.exact], 0
        je .cb_inexact
        mov r12, qword [rbx + RevCtx.cur_step]
        test r12, r12
        jz .cb_not_found
        dec r12                         // start scanning at cur_step - 1 down to 0

    .cb_scan:
        mov rdi, rbx
        mov rsi, r12
        call _rev_find_step_hdr
        test rax, rax
        jz .cb_prev_step

        mov r8, qword [rbx + RevCtx.blob_cache]
        mov r9, r8
        add r9, qword [rbx + RevCtx.cached_blob_len]
        mov qword [rsp + 16], r9        // blob_end
        movzx edx, word [r8 + sch.KdbrDeltaChunkHdr.version]
        mov qword [rsp + 24], rdx       // version

        mov rdi, rax
        mov rsi, r9
        mov rcx, r12
        lea r8, [rsp + 32]              // KdbrDecStep*
        call dcod.kdbr_dec_step_hdr
        test rax, rax
        jz .cb_prev_step
        mov rbp, rax                    // body_ptr

        // 1. Check fault step
        test dword [rsp + 32 + dcod.KdbrDecStep.flags], sch.STEP_FL_FAULT
        jnz .cb_hit_fault

        // 2. Check exec breakpoints against step PC
        mov r14, qword [rsp + 32 + dcod.KdbrDecStep.pc]
        mov ecx, dword [rbx + RevCtx.bp_count]
        mov r8, qword [rbx + RevCtx.bps]
        xor eax, eax
    .cb_bp_loop:
        cmp eax, ecx
        jae .cb_chk_watch
        mov r9, rax
        imul r9, r9, RevBp.SIZE
        cmp dword [r8 + r9 + RevBp.kind], REV_BP_EXEC
        jne .cb_bp_next
        cmp qword [r8 + r9 + RevBp.addr], r14
        je .cb_hit_bp
    .cb_bp_next:
        inc eax
        jmp .cb_bp_loop

    .cb_chk_watch:
        // 3. If any watchpoint is registered, inspect step's DELTA_MEM entries
        xor eax, eax
        xor edx, edx
    .cb_has_wp:
        cmp eax, ecx
        jae .cb_wp_dec
        mov r9, rax
        imul r9, r9, RevBp.SIZE
        cmp dword [r8 + r9 + RevBp.kind], REV_BP_WATCH
        jne .cb_hwp_n
        mov edx, 1
    .cb_hwp_n:
        inc eax
        jmp .cb_has_wp
    .cb_wp_dec:
        test edx, edx
        jz .cb_prev_step

        mov r14d, dword [rsp + 32 + dcod.KdbrDecStep.delta_count]
        xor r15d, r15d
    .cb_w_dloop:
        cmp r15d, r14d
        jae .cb_prev_step
        mov rdi, rbp
        mov rsi, qword [rsp + 16]
        mov rdx, qword [rsp + 24]
        lea rcx, [rsp + 64]             // KdbrDecDelta*
        call dcod.kdbr_dec_delta
        test rax, rax
        jz .cb_prev_step
        mov rbp, rax
        cmp dword [rsp + 64 + dcod.KdbrDecDelta.kind], sch.DELTA_MEM
        jne .cb_w_dnext
        mov r13, qword [rsp + 64 + dcod.KdbrDecDelta.payload_ptr]
        mov r10, qword [r13 + sch.KdbrDeltaMemHdr.addr]
        mov r11d, dword [r13 + sch.KdbrDeltaMemHdr.len]
        add r11, r10                    // write_end
        // Compare against all watchpoints
        mov edx, dword [rbx + RevCtx.bp_count]
        mov r8, qword [rbx + RevCtx.bps]
        xor eax, eax
    .cb_wp_chk:
        cmp eax, edx
        jae .cb_w_dnext
        mov r9, rax
        imul r9, r9, RevBp.SIZE
        cmp dword [r8 + r9 + RevBp.kind], REV_BP_WATCH
        jne .cb_wp_n
        mov rsi, qword [r8 + r9 + RevBp.addr]
        mov rdi, qword [r8 + r9 + RevBp.len]
        test rdi, rdi
        jnz .cb_wp_l
        mov edi, 1
    .cb_wp_l:
        add rdi, rsi                    // wp_end
        cmp r11, rsi
        jbe .cb_wp_n
        cmp r10, rdi
        jae .cb_wp_n
        // Watchpoint hit at step r12!
        mov eax, dword [r8 + r9 + RevBp.id]
        mov qword [rsp + 16], rax
        jmp .cb_hit_watch
    .cb_wp_n:
        inc eax
        jmp .cb_wp_chk
    .cb_w_dnext:
        inc r15d
        jmp .cb_w_dloop

    .cb_prev_step:
        test r12, r12
        jz .cb_not_found
        dec r12
        jmp .cb_scan

    .cb_hit_bp:
        mov eax, dword [r8 + r9 + RevBp.id]
        mov rcx, qword [rsp + 0]
        test rcx, rcx
        jz .cb_hb2
        mov dword [rcx], REV_HIT_BP
    .cb_hb2:
        mov rcx, qword [rsp + 8]
        test rcx, rcx
        jz .cb_goto_hit
        mov dword [rcx], eax
        jmp .cb_goto_hit

    .cb_hit_watch:
        mov eax, dword [rsp + 16]
        mov rcx, qword [rsp + 0]
        test rcx, rcx
        jz .cb_hw2
        mov dword [rcx], REV_HIT_WATCH
    .cb_hw2:
        mov rcx, qword [rsp + 8]
        test rcx, rcx
        jz .cb_goto_hit
        mov dword [rcx], eax
        jmp .cb_goto_hit

    .cb_hit_fault:
        mov rcx, qword [rsp + 0]
        test rcx, rcx
        jz .cb_hf2
        mov dword [rcx], REV_HIT_FAULT
    .cb_hf2:
        mov rcx, qword [rsp + 8]
        test rcx, rcx
        jz .cb_goto_hit
        mov dword [rcx], 0

    .cb_goto_hit:
        mov rdi, rbx
        mov rsi, r12
        call rev_goto
        jmp .cb_ret

    .cb_inexact:
        mov rax, sch.REV_ERR_INEXACT
        jmp .cb_ret
    .cb_not_found:
        mov rax, sch.REV_ERR_NOT_FOUND
    .cb_ret:
        add rsp, 104
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // rev_last_write(rdi=RevCtx*, rsi=KidxReader*, rdx=addr, rcx=ev_buf, r8=out_event_64, r9=out_step_u64*) -> rax=REV_OK or err
    // Uses KIDX kidx_last_write before cur_step!
    rev_last_write:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 64                     // [rsp+0..31]=KidxLastWriteReq, [rsp+32..47]=KidxPos
        mov rbx, rdi                    // RevCtx*
        mov r12, rsi                    // KidxReader*
        mov r13, r8                     // out_event_64
        mov r14, r9                     // out_step_u64*

        cmp dword [rbx + RevCtx.exact], 0
        je .lw_inexact

        // Determine (before_chunk, before_ev) corresponding to cur_step via kidx_seek_time(cur_step)
        mov eax, dword [r12 + kidx.KidxReader.chunk_count]
        mov qword [rsp + 32 + kidx.KidxPos.chunk_id], rax
        mov qword [rsp + 32 + kidx.KidxPos.ev_idx], 0
        mov r8, qword [rbx + RevCtx.cur_step]
        cmp r8, qword [rbx + RevCtx.total_steps]
        jae .lw_do_query
        // Seek first event with local_tick >= cur_step
        push rdx
        push rcx
        mov rdi, r12
        lea rsi, [rbx + RevCtx.ktr_reader]
        mov rdx, r8
        // rcx already ev_buf
        xor r8d, r8d
        lea r9, [rsp + 32 + 16]
        call kidx.kidx_seek_time
        pop rcx
        pop rdx

    .lw_do_query:
        mov dword [rsp + 0 + kidx.KidxLastWriteReq.addr_space], ev.ADDR_SPACE_CPU_VIRT
        mov dword [rsp + 0 + kidx.KidxLastWriteReq.reserved], 0
        mov qword [rsp + 0 + kidx.KidxLastWriteReq.target_addr], rdx
        mov rax, qword [rsp + 32 + kidx.KidxPos.chunk_id]
        mov qword [rsp + 0 + kidx.KidxLastWriteReq.before_chunk], rax
        mov rax, qword [rsp + 32 + kidx.KidxPos.ev_idx]
        mov qword [rsp + 0 + kidx.KidxLastWriteReq.before_ev], rax

        mov rdi, r12
        lea rsi, [rbx + RevCtx.ktr_reader]
        lea rdx, [rsp + 0]
        // rcx = ev_buf
        mov r8, r13
        lea r9, [rsp + 32]
        call kidx.kidx_last_write
        test rax, rax
        js .lw_nf

        test r14, r14
        jz .lw_ok
        mov rax, qword [r13 + ev.KtrEvent.aux]
        shr rax, 32
        mov qword [r14], rax
    .lw_ok:
        xor eax, eax
        jmp .lw_ret
    .lw_inexact:
        mov rax, sch.REV_ERR_INEXACT
        jmp .lw_ret
    .lw_nf:
        mov rax, sch.REV_ERR_NOT_FOUND
    .lw_ret:
        add rsp, 64
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
