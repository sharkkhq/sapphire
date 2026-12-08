// tools/defogger/replay/native.asm — Standalone pure-assembly driver `kdbrr` for rr-style native record/replay
// Build: ./kyogre build --target sysv_x64 --prune tools/defogger/replay/native.asm -o kdbrr
// Usage:
//   kdbrr record <trace_dir> [--] <prog> [args...]
//   kdbrr replay <trace_dir> [--to <event>]
//   kdbrr check  <trace_dir>

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as sfmt
import "std/crypto/sha256.asm" as sha
import "defogger/api/event.asm" as ev
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/memory.asm" as tmem
import "defogger/platform/linux/sys.asm" as psys
import "defogger/trace/io.asm" as io
import "defogger/trace/crc.asm" as crc
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as wr
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/linux_io.asm" as lio
import "defogger/replay/native/abi.asm" as abi
import "defogger/replay/native/sys.asm" as rsys
import "defogger/platform/linux/io.asm" as pio
import "defogger/replay/native/mem.asm" as rmem
import "defogger/replay/native/perf.asm" as perf
import "defogger/replay/native/syscalls.asm" as sc
import "defogger/replay/native/iouring.asm" as iour
import "defogger/replay/native/trace_io.asm" as tio
import "defogger/replay/native/record.asm" as rec
import "defogger/replay/native/replay.asm" as rep

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// ---- Read-only data ----
emit crc.rodata
emit codecs.rodata
emit lio.rodata
emit rmem.rodata
emit sc.rodata
emit tio.rodata
emit rec.rodata
emit rep.rodata

s_cmd_record:   byte "record", 0
s_cmd_replay:   byte "replay", 0
s_cmd_check:    byte "check", 0
s_flag_to:      byte "--to", 0
s_dashdash:     byte "--", 0
s_usage:        byte "Usage:\n  defogger-rr record <trace_dir> [--] <prog> [args...]\n  defogger-rr replay <trace_dir> [--to <event>]\n  defogger-rr check  <trace_dir>\n", 0

// ---- Emit library code ----
emit linux.text
emit mem.text
emit str.text
emit sfmt.text
emit sha.text
emit psys.text
emit pio.text
emit tmem.text
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit rdr.text
emit lio.text
emit rsys.text
emit rmem.text
emit perf.text
emit sc.text
emit iour.text
emit tio.text
emit rec.text
emit rep.text

contract parse_u64
    inputs    rdi
    outputs   rax, rdx
    clobbers  rcx, r8, flags
    stack_max 0
    stack_net 0
end

align 16
// parse_u64(cstr=rdi) -> (rax=val, rdx=1 if ok else 0)
parse_u64:
    xor eax, eax
    xor edx, edx
    movzx ecx, byte [rdi]
    test cl, cl
    jz .pu_fail
    xor r8d, r8d
.pu_loop:
    movzx ecx, byte [rdi + r8]
    test cl, cl
    jz .pu_ok
    sub cl, '0'
    cmp cl, 9
    ja .pu_fail
    imul rax, rax, 10
    movzx ecx, cl
    add rax, rcx
    inc r8
    jmp .pu_loop
.pu_ok:
    mov edx, 1
    ret
.pu_fail:
    xor eax, eax
    xor edx, edx
    ret

align 16
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    and rsp, -16                    // 16-byte align stack

    cmp r12, 3
    jb .usage

    // Dispatch subcommand argv[1]
    mov rdi, qword [r13 + 8]
    lea rsi, [rel s_cmd_record]
    call str.eq
    test rax, rax
    jnz .do_record

    mov rdi, qword [r13 + 8]
    lea rsi, [rel s_cmd_replay]
    call str.eq
    test rax, rax
    jnz .do_replay

    mov rdi, qword [r13 + 8]
    lea rsi, [rel s_cmd_check]
    call str.eq
    test rax, rax
    jnz .do_check
    jmp .usage

.do_record:
    // kdbrr record <trace_dir> [--] <prog> [args...]
    cmp r12, 4
    jb .usage
    mov r14, qword [r13 + 16]       // trace_dir
    mov r15d, 3                     // index of prog in argv
    mov rdi, qword [r13 + 24]
    lea rsi, [rel s_dashdash]
    call str.eq
    test rax, rax
    jz .rec_have_prog
    mov r15d, 4
    cmp r12, 5
    jb .usage
.rec_have_prog:
    // Wire up BSS buffers in g_rec_state
    lea rbx, [rel g_rec_state]
    lea rax, [rel g_ev_buf]
    mov qword [rbx + rec.RrRecState.ev_buf], rax
    lea rax, [rel g_enc_buf]
    mov qword [rbx + rec.RrRecState.enc_buf], rax
    lea rax, [rel g_mem_buf]
    mov qword [rbx + rec.RrRecState.mem_buf], rax
    lea rax, [rel g_pack_buf]
    mov qword [rbx + rec.RrRecState.pack_buf], rax

    mov rdi, rbx                    // state
    mov rsi, r14                    // trace_dir
    lea rdx, [r13 + r15 * 8]        // prog_argv
    mov rcx, r12
    sub rcx, r15                    // prog_argc
    call rec.rr_record
    mov rdi, rax
    call rsys.exit_group

.do_replay:
    // kdbrr replay <trace_dir> [--to <N>]
    mov r14, qword [r13 + 16]       // trace_dir
    mov r15, -1                     // stop_at_ev = -1 (full replay)
    cmp r12, 3
    je .rep_run
    cmp r12, 5
    jne .usage
    mov rdi, qword [r13 + 24]
    lea rsi, [rel s_flag_to]
    call str.eq
    test rax, rax
    jz .usage
    mov rdi, qword [r13 + 32]
    call parse_u64
    test rdx, rdx
    jz .usage
    mov r15, rax
.rep_run:
    lea rbx, [rel g_rep_state]
    lea rax, [rel g_enc_buf]
    mov qword [rbx + rep.RrRepState.scratch_buf], rax
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call rep.rr_replay
    mov rdi, rax
    call rsys.exit_group

.do_check:
    // kdbrr check <trace_dir>
    mov r14, qword [r13 + 16]
    lea rbx, [rel g_rep_state]
    lea rax, [rel g_enc_buf]
    mov qword [rbx + rep.RrRepState.scratch_buf], rax
    mov rdi, rbx
    mov rsi, r14
    call rep.rr_check
    mov rdi, rax
    call rsys.exit_group

.usage:
    lea rdi, [rel s_usage]
    call pio.write_cstr
    mov edi, 1
    call rsys.exit_group

text_end:

align 4096
rw_start:
file_end:
    emit crc.bss
crc_bss_end:

// ---- BSS (zero-initialized, 0 bytes on disk) ----
region bss, address=crc_bss_end
    g_rec_state:    reserve u8[rec.RrRecState.SIZE], align=16
    g_rep_state:    reserve u8[rep.RrRepState.SIZE], align=16
    g_ev_buf:       reserve u8[rec.RR_EV_CAP * 64], align=16
    g_enc_buf:      reserve u8[rec.RR_ENC_CAP], align=16
    g_mem_buf:      reserve u8[rec.RR_MEM_CAP], align=16
    g_pack_buf:     reserve u8[rec.RR_PACK_CAP], align=16
    mem_end:        reserve u8[1], align=1
end
