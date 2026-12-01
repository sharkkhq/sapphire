// tools/kdb/diff/tracer_a64.asm — Standalone AArch64 RSP Single-Step KTR v1 Tracer (`kdbtrace_a64`)
// Consumes tools/kdb/target/rsp/* read-only to connect to `qemu-aarch64 -g <port>`,
// single-step until target exit or max_steps, and emit KTR v1 KTR_CHUNK_REG_IMAGE chunks
// containing KtrRegSnapA64 snapshots (280 bytes each).
// Usage: kdbtrace_a64 <port> <out.ktr> [max_steps]
// Pure freestanding Kyogre x86-64 assembly.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "../target/rsp/types.asm" as t
import "../target/rsp/proto.asm" as proto
import "../target/rsp/client.asm" as rcli
import "../target/rsp/transport_linux.asm" as tr
import "../trace/format.asm" as kfmt
import "../trace/crc.asm" as kcrc
import "types.asm" as dt
import "ktr_mini.asm" as kmini

TR_A64_BATCH = 64               // 64 * 280 = 17920 bytes per chunk

contract parse_u64_dec
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  rax, rbx, rcx, rdx, rsi, rdi, rbp, r8..r15, flags
    stack_max 2048
    stack_net 0
    noreturn
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

parse_u64_dec:
    xor eax, eax
    xor ecx, ecx
.pd_lp:
    movzx edx, byte [rdi + rcx]
    sub edx, '0'
    cmp edx, 9
    ja .pd_done
    imul rax, rax, 10
    add rax, rdx
    inc rcx
    jmp .pd_lp
.pd_done:
    ret

_start:
    mov r12, qword [rsp]        // argc
    lea r13, [rsp + 8]          // argv
    sub rsp, 64
    // [rsp+0]  port
    // [rsp+8]  out_ktr_path
    // [rsp+16] max_steps
    // [rsp+24] steps_recorded
    // [rsp+32] batch_cnt

    cmp r12, 3
    jb .err_usage

    mov rdi, qword [r13 + 8]
    call parse_u64_dec
    mov qword [rsp + 0], rax
    mov rax, qword [r13 + 16]
    mov qword [rsp + 8], rax
    mov qword [rsp + 16], 50000
    cmp r12, 4
    jb .init_rsp
    mov rdi, qword [r13 + 24]
    call parse_u64_dec
    test rax, rax
    jz .init_rsp
    mov qword [rsp + 16], rax

.init_rsp:
    mov qword [rsp + 24], 0
    mov qword [rsp + 32], 0

    // Setup Linux TCP transport to 127.0.0.1:<port>
    lea rdi, [g_vt]
    call tr.init_vtable

    lea rdi, [g_lt]
    mov rsi, qword [rsp + 0]
    call tr.connect_tcp_loopback
    test rax, rax
    js .err_conn

    // Init RspCtx + buffers
    lea rdi, [g_rsp]
    lea rsi, [g_vt]
    lea rdx, [g_lt]
    call rcli.rsp_init

    lea rdi, [g_rsp]
    lea rsi, [g_rx_buf]
    mov edx, 8192
    lea rcx, [g_pkt_buf]
    mov r8d, 8192
    call rcli.rsp_set_rx_pkt

    lea rdi, [g_rsp]
    lea rsi, [g_tx_buf]
    mov edx, 8192
    call rcli.rsp_set_tx

    // Handshake with qemu-aarch64
    lea rdi, [g_rsp]
    lea rsi, [g_stop]
    call rcli.rsp_handshake
    test rax, rax
    js .err_proto

    // Create output KTR file (source_id = 2 for aarch64)
    lea rdi, [g_writer]
    mov rsi, qword [rsp + 8]
    mov edx, 2
    call kmini.ktr_mini_create
    test rax, rax
    js .err_io

    // ---- Single-Step Loop ----
.step_lp:
    mov rax, qword [rsp + 24]
    cmp rax, qword [rsp + 16]
    jae .flush_end

    // Read all AArch64 registers via RSP 'g' packet
    lea rdi, [g_rsp]
    lea rsi, [g_regs_raw]
    mov edx, 4096
    lea rcx, [g_regs_avail]
    call rcli.rsp_read_all_regs
    test rax, rax
    js .flush_end
    // Need at least 268 bytes (x0..x30 = 248B, sp = 8B, pc = 8B, cpsr = 4B)
    cmp rax, 268
    jb .flush_end

    // Populate KtrRegSnapA64 at g_batch[batch_cnt]
    mov rax, qword [rsp + 32]
    imul rax, dt.KtrRegSnapA64.SIZE
    lea r14, [g_batch]
    add r14, rax

    mov dword [r14 + dt.KtrRegSnapA64.magic], dt.KTR_REG_A64_MAGIC
    mov dword [r14 + dt.KtrRegSnapA64.flags], 0
    mov rax, qword [g_regs_raw + 256]   // pc
    mov qword [r14 + dt.KtrRegSnapA64.pc], rax
    mov rax, qword [g_regs_raw + 248]   // sp
    mov qword [r14 + dt.KtrRegSnapA64.sp], rax
    mov eax, dword [g_regs_raw + 264]   // cpsr (u32 -> u64)
    mov qword [r14 + dt.KtrRegSnapA64.cpsr], rax

    lea rdi, [r14 + dt.KtrRegSnapA64.x]
    lea rsi, [g_regs_raw]
    mov edx, 248
    call mem.copy

    inc qword [rsp + 24]
    inc qword [rsp + 32]
    cmp qword [rsp + 32], TR_A64_BATCH
    jb .do_step

    // Flush batch
    lea rdi, [g_writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [g_batch]
    mov ecx, TR_A64_BATCH * dt.KtrRegSnapA64.SIZE
    mov r8d, TR_A64_BATCH
    call kmini.ktr_mini_write_chunk
    test rax, rax
    js .err_io
    mov qword [rsp + 32], 0

.do_step:
    lea rdi, [g_rsp]
    lea rsi, [g_stop]
    call rcli.rsp_step
    test rax, rax
    js .flush_end
    mov eax, dword [g_stop + t.RspStopReply.kind]
    cmp eax, t.RSP_STOP_EXITED
    je .flush_end
    cmp eax, t.RSP_STOP_TERMINATED
    je .flush_end
    jmp .step_lp

.flush_end:
    mov r8, qword [rsp + 32]
    test r8, r8
    jz .done_ok
    mov rcx, r8
    imul rcx, dt.KtrRegSnapA64.SIZE
    lea rdi, [g_writer]
    mov esi, kfmt.KTR_CHUNK_REG_IMAGE
    lea rdx, [g_batch]
    call kmini.ktr_mini_write_chunk

.done_ok:
    lea rdi, [g_writer]
    call kmini.ktr_mini_close
    xor edi, edi
    call linux.exit

.err_usage:
    mov edi, 3
    call linux.exit
.err_conn:
    mov edi, 4
    call linux.exit
.err_proto:
    mov edi, 5
    call linux.exit
.err_io:
    mov edi, 6
    call linux.exit

emit linux.text
emit linux.ipc
emit linux.net
emit mem.text
emit str.text
emit proto.text
emit rcli.text
emit rcli.rodata
emit tr.text
emit kcrc.text
emit kcrc.rodata
emit kmini.text

align 4096
text_end:
rw_start:
    qword 0
file_end:

region bss, address=file_end
    g_vt:         reserve t.RspTransport, align=8
    g_lt:         reserve tr.LinuxTransport, align=8
    g_rsp:        reserve t.RspCtx, align=16
    g_stop:       reserve t.RspStopReply, align=8
    g_rx_buf:     reserve u8[8192], align=16
    g_pkt_buf:    reserve u8[8192], align=16
    g_tx_buf:     reserve u8[8192], align=16
    g_regs_raw:   reserve u8[4096], align=16
    g_regs_avail: reserve u8[512], align=16
    g_writer:     reserve kmini.KtrMiniWriter, align=8
    g_batch:      reserve dt.KtrRegSnapA64[TR_A64_BATCH], align=16
    bss_end:      reserve u8[1], align=1
end
