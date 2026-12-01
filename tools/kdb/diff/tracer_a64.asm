// tools/kdb/diff/tracer_a64.asm — Layer 2: AArch64 RSP Single-Step KTR v1 Tracer
// Consumes tools/kdb/target/rsp/* read-only to connect to `qemu-aarch64 -g <port>`,
// single-step until target exit or max_steps, and emit KTR v1 KTR_CHUNK_REG_IMAGE chunks
// containing KtrRegSnapA64 snapshots (280 bytes each).
// Zero hidden globals: caller supplies TracerA64Work*.
// Dependencies: target/rsp/*, trace/format.asm, diff/types.asm, diff/ktr_mini.asm, std/mem.asm
// Regions: text

import "std/mem.asm" as mem
import "../target/rsp/types.asm" as t
import "../target/rsp/client.asm" as rcli
import "../target/rsp/transport_linux.asm" as tr
import "../trace/format.asm" as kfmt
import "../replay/schema.asm" as rsc
import "../arch/a64/types.asm" as a64t
import "../arch/a64/decode.asm" as a64d
import "types.asm" as dt
import "ktr_mini.asm" as kmini
import "slice.asm" as slc

if_arch x86
    bits 64
end

TR_A64_BATCH     = 64           // 64 * 280 = 17920 bytes per chunk
TR_A64_DELTA_CAP = 8192

struct TracerA64Work
    vt:         u8[t.RspTransport.SIZE]
    lt:         u8[tr.LinuxTransport.SIZE]
    rsp:        u8[t.RspCtx.SIZE]
    stop:       u8[t.RspStopReply.SIZE]
    rx_buf:     u8[8192]
    pkt_buf:    u8[8192]
    tx_buf:     u8[8192]
    regs_raw:   u8[4096]
    regs_avail: u8[512]
    writer:     u8[kmini.KtrMiniWriter.SIZE]
    batch:      u8[TR_A64_BATCH * dt.KtrRegSnapA64.SIZE]
    code_batch: u8[TR_A64_BATCH * dt.KtrStepCode.SIZE]
    delta_buf:  u8[TR_A64_DELTA_CAP]
    dctx:       u8[a64t.A64DecodeCtx.SIZE]
    insn:       u8[a64t.A64Insn.SIZE]
    sinfo:      u8[slc.SliceInsnInfo.SIZE]
    old_mem:    u8[16]
    new_mem:    u8[16]
end

if_arch x86_64
    contract trace_record_a64
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// trace_record_a64(rdi=TracerA64Work*, rsi=port, rdx=out_ktr_path, rcx=max_steps) -> rax=steps_or_neg
trace_record_a64:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72
    // [rsp+0]  out_ktr_path
    // [rsp+8]  max_steps
    // [rsp+16] steps_recorded
    // [rsp+24] batch_cnt
    // [rsp+32] delta_pos (starts at KdbrDeltaChunkHdr.SIZE = 32)
    // [rsp+40] batch_first_step
    // [rsp+48] pending_kind (u32), [rsp+52] step_exited (u32)
    // [rsp+56] pending_ea
    // [rsp+64] pending_len (u32), [rsp+68] pending_sysno (u32)

    mov rbx, rdi                // TracerA64Work*
    mov r12, rsi                // port
    mov qword [rsp + 0], rdx
    mov qword [rsp + 8], rcx
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov qword [rsp + 32], rsc.KdbrDeltaChunkHdr.SIZE
    mov qword [rsp + 40], 0
    mov dword [rsp + 52], 0

    // Setup Linux TCP transport to 127.0.0.1:<port>
    lea rdi, [rbx + TracerA64Work.vt]
    call tr.init_vtable

    lea rdi, [rbx + TracerA64Work.lt]
    mov rsi, r12
    call tr.connect_tcp_loopback
    test rax, rax
    js .err_conn

    // Init RspCtx + buffers
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.vt]
    lea rdx, [rbx + TracerA64Work.lt]
    call rcli.rsp_init

    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.rx_buf]
    mov edx, 8192
    lea rcx, [rbx + TracerA64Work.pkt_buf]
    mov r8d, 8192
    call rcli.rsp_set_rx_pkt

    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.tx_buf]
    mov edx, 8192
    call rcli.rsp_set_tx

    // Handshake with qemu-aarch64
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.stop]
    call rcli.rsp_handshake
    test rax, rax
    js .err_proto

    // Create output KTR file (source_id = 2 for aarch64)
    lea rdi, [rbx + TracerA64Work.writer]
    mov rsi, qword [rsp + 0]
    mov edx, 2
    call kmini.ktr_mini_create
    test rax, rax
    js .err_io

    // ---- Single-Step Loop ----
.step_lp:
    mov rax, qword [rsp + 16]
    cmp rax, qword [rsp + 8]
    jae .flush_end

    // Read all AArch64 registers via RSP 'g' packet
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.regs_raw]
    mov edx, 4096
    lea rcx, [rbx + TracerA64Work.regs_avail]
    call rcli.rsp_read_all_regs
    test rax, rax
    js .flush_end
    // Need at least 268 bytes (x0..x30 = 248B, sp = 8B, pc = 8B, cpsr = 4B)
    cmp rax, 268
    jb .flush_end

    // Populate KtrRegSnapA64 at work->batch[batch_cnt]
    mov rax, qword [rsp + 24]
    imul rax, dt.KtrRegSnapA64.SIZE
    lea r14, [rbx + TracerA64Work.batch]
    add r14, rax

    mov dword [r14 + dt.KtrRegSnapA64.magic], dt.KTR_REG_A64_MAGIC
    mov dword [r14 + dt.KtrRegSnapA64.flags], 0
    mov rax, qword [rbx + TracerA64Work.regs_raw + 256]   // pc
    mov qword [r14 + dt.KtrRegSnapA64.pc], rax
    mov rax, qword [rbx + TracerA64Work.regs_raw + 248]   // sp
    mov qword [r14 + dt.KtrRegSnapA64.sp], rax
    mov eax, dword [rbx + TracerA64Work.regs_raw + 264]   // cpsr (u32 -> u64)
    mov qword [r14 + dt.KtrRegSnapA64.cpsr], rax

    lea rdi, [r14 + dt.KtrRegSnapA64.x]
    lea rsi, [rbx + TracerA64Work.regs_raw]
    mov edx, 248
    call mem.copy

    // Capture 4-byte A64 instruction at pc into code_batch[batch_cnt] and decode for pre-step memory tracking
    mov dword [rsp + 48], 0     // pending_kind = 0
    mov qword [rsp + 56], 0     // pending_ea
    mov dword [rsp + 64], 0     // pending_len
    mov dword [rsp + 68], 0     // pending_sysno

    mov rax, qword [rsp + 24]
    imul rax, dt.KtrStepCode.SIZE
    lea r15, [rbx + TracerA64Work.code_batch]
    add r15, rax
    mov rdi, r15
    mov esi, dt.KtrStepCode.SIZE
    call mem.zero

    mov rax, qword [rsp + 16]
    mov qword [r15 + dt.KtrStepCode.step_idx], rax
    mov rax, qword [r14 + dt.KtrRegSnapA64.pc]
    mov qword [r15 + dt.KtrStepCode.pc], rax

    lea rdi, [rbx + TracerA64Work.rsp]
    mov rsi, rax
    mov edx, 4
    lea rcx, [r15 + dt.KtrStepCode.bytes]
    call rcli.rsp_read_mem
    cmp rax, 4
    jne .a64_code_fail
    mov byte [r15 + dt.KtrStepCode.insn_len], 4

    // Decode A64 instruction
    lea rdi, [rbx + TracerA64Work.dctx]
    lea rcx, [r15 + dt.KtrStepCode.bytes]
    mov qword [rdi + a64t.A64DecodeCtx.bytes], rcx
    mov qword [rdi + a64t.A64DecodeCtx.avail], 4
    mov rcx, qword [r14 + dt.KtrRegSnapA64.pc]
    mov qword [rdi + a64t.A64DecodeCtx.address], rcx
    mov qword [rdi + a64t.A64DecodeCtx.features], 0
    lea rsi, [rbx + TracerA64Work.insn]
    call a64d.a64_decode
    cmp byte [rbx + TracerA64Work.insn + a64t.A64Insn.status], a64t.A64_OK
    jne .a64_code_fail

    // Check SVC syscall
    cmp byte [rbx + TracerA64Work.insn + a64t.A64Insn.cf_class], a64t.CF_SVC
    jne .a64_chk_memw
    mov rax, qword [r14 + dt.KtrRegSnapA64.x + 8*8] // x8 = sysno
    cmp rax, 64                 // write
    je .a64_pre_done
    cmp rax, 93                 // exit
    je .a64_pre_done
    cmp rax, 94                 // exit_group
    je .a64_pre_done
    mov dword [rsp + 48], 2     // unk_syscall
    mov dword [rsp + 68], eax
    jmp .a64_pre_done

.a64_chk_memw:
    lea rdi, [rbx + TracerA64Work.insn]
    mov rsi, r14
    lea rdx, [rbx + TracerA64Work.sinfo]
    call slc.a64_analyze_insn
    mov eax, dword [rbx + TracerA64Work.sinfo + slc.SliceInsnInfo.mem_write_len]
    test eax, eax
    jz .a64_pre_done
    cmp eax, 16
    jbe .a64_mw_lenok
    mov eax, 16
.a64_mw_lenok:
    mov r13, qword [rbx + TracerA64Work.sinfo + slc.SliceInsnInfo.mem_write_ea]
    mov qword [rsp + 56], r13
    mov dword [rsp + 64], eax
    lea rdi, [rbx + TracerA64Work.rsp]
    mov rsi, r13
    mov edx, eax
    lea rcx, [rbx + TracerA64Work.old_mem]
    call rcli.rsp_read_mem
    mov ecx, dword [rsp + 64]
    cmp rax, rcx
    jne .a64_mw_unrd
    mov dword [rsp + 48], 1     // mem_write
    jmp .a64_pre_done
.a64_mw_unrd:
    mov dword [rsp + 48], 4     // unk_unreadable
    jmp .a64_pre_done
.a64_code_fail:
    mov dword [rsp + 48], 3     // unk_decode

.a64_pre_done:
    // Execute single step now so we can read post-step memory for DELTA_MEM
    mov dword [rsp + 52], 0
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.stop]
    call rcli.rsp_step
    test rax, rax
    js .a64_mark_exited
    mov eax, dword [rbx + TracerA64Work.stop + t.RspStopReply.kind]
    cmp eax, t.RSP_STOP_EXITED
    je .a64_mark_exited
    cmp eax, t.RSP_STOP_TERMINATED
    jne .a64_rec_delta
.a64_mark_exited:
    mov dword [rsp + 52], 1

.a64_rec_delta:
    mov r13, qword [rsp + 32]   // delta_pos
    lea rax, [r13 + 128]
    cmp rax, TR_A64_DELTA_CAP
    ja .a64_skip_delta
    lea r15, [rbx + TracerA64Work.delta_buf + r13]
    mov rdi, r15
    mov esi, rsc.KdbrStepHdr.SIZE
    call mem.zero
    mov rax, qword [rsp + 16]
    mov qword [r15 + rsc.KdbrStepHdr.step_idx], rax
    mov qword [r15 + rsc.KdbrStepHdr.seq], rax
    mov rax, qword [r14 + dt.KtrRegSnapA64.pc]
    mov qword [r15 + rsc.KdbrStepHdr.pc], rax
    mov dword [r15 + rsc.KdbrStepHdr.flags], rsc.STEP_FL_RETIRED
    mov byte [r15 + rsc.KdbrStepHdr.insn_len], 4
    movzx eax, byte [rbx + TracerA64Work.insn + a64t.A64Insn.cf_class]
    mov byte [r15 + rsc.KdbrStepHdr.cf_class], al
    add r13, rsc.KdbrStepHdr.SIZE

    mov eax, dword [rsp + 48]
    test eax, eax
    jz .a64_delta_done
    cmp eax, 1
    jne .a64_emit_unk
    cmp dword [rsp + 52], 0
    jne .a64_emit_unk

    // Read post-step memory at pending_ea
    lea rdi, [rbx + TracerA64Work.rsp]
    mov rsi, qword [rsp + 56]
    mov edx, dword [rsp + 64]
    lea rcx, [rbx + TracerA64Work.new_mem]
    call rcli.rsp_read_mem
    mov ecx, dword [rsp + 64]
    cmp rax, rcx
    jne .a64_emit_unk

    mov word [r15 + rsc.KdbrStepHdr.delta_count], 1
    lea r15, [rbx + TracerA64Work.delta_buf + r13]
    mov word [r15 + rsc.KdbrDeltaHdr.kind], rsc.DELTA_MEM
    mov word [r15 + rsc.KdbrDeltaHdr.flags], 0
    mov eax, dword [rsp + 64]
    lea ecx, [eax + eax + rsc.KdbrDeltaMemHdr.SIZE]
    mov dword [r15 + rsc.KdbrDeltaHdr.payload_bytes], ecx
    add r13, rsc.KdbrDeltaHdr.SIZE
    lea r15, [rbx + TracerA64Work.delta_buf + r13]
    mov rcx, qword [rsp + 56]
    mov qword [r15 + rsc.KdbrDeltaMemHdr.addr], rcx
    mov dword [r15 + rsc.KdbrDeltaMemHdr.len], eax
    mov dword [r15 + rsc.KdbrDeltaMemHdr.mem_flags], 0
    add r13, rsc.KdbrDeltaMemHdr.SIZE
    lea rdi, [rbx + TracerA64Work.delta_buf + r13]
    lea rsi, [rbx + TracerA64Work.old_mem]
    mov edx, dword [rsp + 64]
    call mem.copy
    mov eax, dword [rsp + 64]
    add r13, rax
    lea rdi, [rbx + TracerA64Work.delta_buf + r13]
    lea rsi, [rbx + TracerA64Work.new_mem]
    mov edx, eax
    call mem.copy
    mov eax, dword [rsp + 64]
    add r13, rax
    jmp .a64_delta_done

.a64_emit_unk:
    or dword [r15 + rsc.KdbrStepHdr.flags], rsc.STEP_FL_UNKNOWN_MEM
    mov word [r15 + rsc.KdbrStepHdr.delta_count], 1
    lea r15, [rbx + TracerA64Work.delta_buf + r13]
    mov word [r15 + rsc.KdbrDeltaHdr.kind], rsc.DELTA_MEM_UNKNOWN
    mov word [r15 + rsc.KdbrDeltaHdr.flags], 0
    mov dword [r15 + rsc.KdbrDeltaHdr.payload_bytes], rsc.KdbrDeltaMemUnknown.SIZE
    add r13, rsc.KdbrDeltaHdr.SIZE
    lea r15, [rbx + TracerA64Work.delta_buf + r13]
    mov rax, qword [rsp + 56]
    mov qword [r15 + rsc.KdbrDeltaMemUnknown.addr], rax
    mov eax, dword [rsp + 64]
    mov qword [r15 + rsc.KdbrDeltaMemUnknown.len], rax
    mov eax, dword [rsp + 48]
    mov dword [r15 + rsc.KdbrDeltaMemUnknown.reason], eax
    mov eax, dword [rsp + 68]
    mov dword [r15 + rsc.KdbrDeltaMemUnknown.syscall_nr], eax
    add r13, rsc.KdbrDeltaMemUnknown.SIZE

.a64_delta_done:
    mov qword [rsp + 32], r13
.a64_skip_delta:
    inc qword [rsp + 16]
    inc qword [rsp + 24]
    cmp dword [rsp + 52], 0
    jne .flush_end
    cmp qword [rsp + 24], TR_A64_BATCH
    jb .step_lp

    // Flush REG_IMAGE + CODE + BLOB ("KDRD") chunks
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [rbx + TracerA64Work.batch]
    mov ecx, TR_A64_BATCH * dt.KtrRegSnapA64.SIZE
    mov r8d, TR_A64_BATCH
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io

    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_CODE
    lea rdx, [rbx + TracerA64Work.code_batch]
    mov ecx, TR_A64_BATCH * dt.KtrStepCode.SIZE
    mov r8d, TR_A64_BATCH
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io

    lea r15, [rbx + TracerA64Work.delta_buf]
    mov dword [r15 + rsc.KdbrDeltaChunkHdr.magic], rsc.KDBR_DELTA_MAGIC
    mov word  [r15 + rsc.KdbrDeltaChunkHdr.version], rsc.KDBR_DELTA_VERSION
    mov word  [r15 + rsc.KdbrDeltaChunkHdr.flags], 0
    mov dword [r15 + rsc.KdbrDeltaChunkHdr.step_count], TR_A64_BATCH
    mov dword [r15 + rsc.KdbrDeltaChunkHdr.reserved], 0
    mov rax, qword [rsp + 40]
    mov qword [r15 + rsc.KdbrDeltaChunkHdr.first_step], rax
    mov rax, qword [rsp + 16]
    dec rax
    mov qword [r15 + rsc.KdbrDeltaChunkHdr.last_step], rax
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_BLOB
    mov rdx, r15
    mov rcx, qword [rsp + 32]
    mov r8d, TR_A64_BATCH
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io

    mov qword [rsp + 24], 0
    mov qword [rsp + 32], rsc.KdbrDeltaChunkHdr.SIZE
    mov rax, qword [rsp + 16]
    mov qword [rsp + 40], rax
    jmp .step_lp

.flush_end:
    mov r8, qword [rsp + 24]
    test r8, r8
    jz .done_ok
    mov rcx, r8
    imul rcx, dt.KtrRegSnapA64.SIZE
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [rbx + TracerA64Work.batch]
    call kmini.ktr_mini_write_chunk

    mov r8, qword [rsp + 24]
    mov rcx, r8
    imul rcx, dt.KtrStepCode.SIZE
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_CODE
    lea rdx, [rbx + TracerA64Work.code_batch]
    call kmini.ktr_mini_write_chunk

    mov r8, qword [rsp + 24]
    lea r15, [rbx + TracerA64Work.delta_buf]
    mov dword [r15 + rsc.KdbrDeltaChunkHdr.magic], rsc.KDBR_DELTA_MAGIC
    mov word  [r15 + rsc.KdbrDeltaChunkHdr.version], rsc.KDBR_DELTA_VERSION
    mov word  [r15 + rsc.KdbrDeltaChunkHdr.flags], 0
    mov dword [r15 + rsc.KdbrDeltaChunkHdr.step_count], r8d
    mov dword [r15 + rsc.KdbrDeltaChunkHdr.reserved], 0
    mov rax, qword [rsp + 40]
    mov qword [r15 + rsc.KdbrDeltaChunkHdr.first_step], rax
    mov rax, qword [rsp + 16]
    dec rax
    mov qword [r15 + rsc.KdbrDeltaChunkHdr.last_step], rax
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_BLOB
    mov rdx, r15
    mov rcx, qword [rsp + 32]
    call kmini.ktr_mini_write_chunk

.done_ok:
    lea rdi, [rbx + TracerA64Work.writer]
    call kmini.ktr_mini_close
    mov rax, qword [rsp + 16]
    jmp .ret

.err_conn:
    mov rax, -4
    jmp .ret
.err_proto:
    mov rax, -5
    jmp .ret
.err_io:
    mov rax, -6
.ret:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
