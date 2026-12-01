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
import "types.asm" as dt
import "ktr_mini.asm" as kmini

if_arch x86
    bits 64
end

TR_A64_BATCH = 64               // 64 * 280 = 17920 bytes per chunk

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
    sub rsp, 40
    // [rsp+0]  out_ktr_path
    // [rsp+8]  max_steps
    // [rsp+16] steps_recorded
    // [rsp+24] batch_cnt

    mov rbx, rdi                // TracerA64Work*
    mov r12, rsi                // port
    mov qword [rsp + 0], rdx
    mov qword [rsp + 8], rcx
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0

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

    inc qword [rsp + 16]
    inc qword [rsp + 24]
    cmp qword [rsp + 24], TR_A64_BATCH
    jb .do_step

    // Flush batch
    lea rdi, [rbx + TracerA64Work.writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [rbx + TracerA64Work.batch]
    mov ecx, TR_A64_BATCH * dt.KtrRegSnapA64.SIZE
    mov r8d, TR_A64_BATCH
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io
    mov qword [rsp + 24], 0

.do_step:
    lea rdi, [rbx + TracerA64Work.rsp]
    lea rsi, [rbx + TracerA64Work.stop]
    call rcli.rsp_step
    test rax, rax
    js .flush_end
    mov eax, dword [rbx + TracerA64Work.stop + t.RspStopReply.kind]
    cmp eax, t.RSP_STOP_EXITED
    je .flush_end
    cmp eax, t.RSP_STOP_TERMINATED
    je .flush_end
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
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
