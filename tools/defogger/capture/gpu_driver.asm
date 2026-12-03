// tools/defogger/capture/gpu_driver.asm — Standalone freestanding x86-64 `defogger-gpu` CLI driver
// Built with: ./kyogre build --target sysv_x64 tools/defogger/capture/gpu_driver.asm -o defogger-gpu
// Supports: capture on|off|run|replay, submits, ib <n> [view], timeline, bo <va>.
// Also supports multiple chained commands separated by ";" on argv for single-process testing.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha

import "tools/defogger/api/event.asm" as ev
import "tools/defogger/platform/linux/sys.asm" as psys
import "tools/defogger/platform/linux/io.asm" as io
import "tools/defogger/target/linux/abi/ptrace_x64.asm" as pt
import "tools/defogger/trace/crc.asm" as crc
import "tools/defogger/trace/format.asm" as kfmt
import "tools/defogger/trace/io.asm" as kio_if
import "tools/defogger/trace/lz4.asm" as lz4
import "tools/defogger/trace/codecs.asm" as codecs
import "tools/defogger/trace/writer.asm" as wr
import "tools/defogger/trace/linux_io.asm" as lio
import "tools/defogger/desc/schema.asm" as khd
import "tools/defogger/desc/lookup.asm" as klook
import "tools/defogger/decode/pm4.asm" as pm4
import "tools/defogger/target/linux/drm_abi.asm" as dabi
import "tools/defogger/capture/gpu/state.asm" as gst
import "tools/defogger/capture/gpu/ktr_emit.asm" as gktr
import "tools/defogger/capture/gpu/msm.asm" as msm
import "tools/defogger/capture/gpu/dxg.asm" as dxgcap
import "tools/defogger/target/linux/drm_trace.asm" as dtr
import "tools/defogger/capture/gpu/format.asm" as gfmt
import "tools/defogger/capture/gpu/commands.asm" as gcmds

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    lea r14, [r13 + r12 * 8 + 8]    // envp
    and rsp, -16

    // Initialize GpuCapSession & GpuCliCtx
    lea rdi, [g_gpu_sess]
    lea rsi, [g_gpu_ib_pool]
    mov edx, 262144
    lea rcx, [g_gpu_bo_pool]
    mov r8d, 262144
    call gst.gpu_state_init

    lea rdi, [g_gpu_hooks]
    call dtr.drm_init_amdgpu_hooks
    lea rax, [g_gpu_hooks]
    mov qword [g_gpu_sess + gst.GpuCapSession.hooks], rax

    lea rdi, [g_gpu_cli]
    lea rax, [g_gpu_sess]
    mov qword [rdi + gcmds.GpuCliCtx.session], rax
    mov qword [rdi + gcmds.GpuCliCtx.envp], r14
    lea rax, [g_gpu_out_buf]
    mov qword [rdi + gcmds.GpuCliCtx.out_buf], rax
    mov qword [rdi + gcmds.GpuCliCtx.out_cap], 262144
    lea rax, [g_gpu_khd_buf]
    mov qword [rdi + gcmds.GpuCliCtx.khd_buf], rax
    mov qword [rdi + gcmds.GpuCliCtx.khd_cap], 262144
    lea rax, [g_gpu_tr_buf]
    mov qword [rdi + gcmds.GpuCliCtx.tr_buf], rax
    mov qword [rdi + gcmds.GpuCliCtx.tr_cap], 262144
    lea rax, [g_gpu_ktr_w]
    mov qword [rdi + gcmds.GpuCliCtx.ktr_writer], rax
    lea rax, [g_gpu_ktr_f]
    mov qword [rdi + gcmds.GpuCliCtx.ktr_file], rax
    lea rax, [g_gpu_ktr_ev]
    mov qword [rdi + gcmds.GpuCliCtx.ktr_ev_buf], rax
    lea rax, [g_gpu_ktr_enc]
    mov qword [rdi + gcmds.GpuCliCtx.ktr_enc_buf], rax
    mov qword [rdi + gcmds.GpuCliCtx.ktr_enc_cap], 16384
    mov dword [rdi + gcmds.GpuCliCtx.ktr_open], 0

    // Dispatch one or more commands separated by ";" in argv[1..]
    cmp r12, 2
    jb .exit_usage
    mov ebx, 1                      // start idx
    xor r15d, r15d                  // last rc
.cmd_lp:
    cmp rbx, r12
    jae .exit_rc
    // Find end of this command segment (next ";" or r12)
    mov r8, rbx
.seg_scan:
    cmp r8, r12
    jae .seg_run
    mov rdi, qword [r13 + r8*8]
    lea rsi, [s_semi]
    push r8
    call str.eq
    pop r8
    test rax, rax
    jnz .seg_run
    inc r8
    jmp .seg_scan
.seg_run:
    mov rsi, r8
    sub rsi, rbx                    // seg_argc
    test rsi, rsi
    jz .seg_skip
    // Copy segment pointers into g_seg_argv + NULL terminator
    xor ecx, ecx
.cp_arg:
    cmp rcx, rsi
    jae .cp_done
    cmp rcx, 62
    jae .cp_done
    lea rax, [rbx + rcx]
    mov rdx, qword [r13 + rax*8]
    mov qword [abs g_seg_argv + rcx*8], rdx
    inc rcx
    jmp .cp_arg
.cp_done:
    mov qword [abs g_seg_argv + rcx*8], 0
    push r8
    lea rdi, [g_gpu_cli]
    mov rsi, rcx
    lea rdx, [g_seg_argv]
    call gcmds.gpu_dispatch_argv
    pop r8
    mov r15d, eax
    test eax, eax
    jnz .exit_rc
.seg_skip:
    lea rbx, [r8 + 1]
    jmp .cmd_lp

.exit_usage:
    mov r15d, 2
.exit_rc:
    mov edi, r15d
    call linux.exit

// ---- Emitted Code Regions ----
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit psys.text
emit io.text
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit lio.text
emit klook.text
emit pm4.text
emit gst.text
emit gktr.text
emit msm.text
emit dxgcap.text
emit dtr.text
emit gfmt.text
emit gcmds.text

align 8
s_semi: byte ";", 0
emit crc.rodata
emit codecs.rodata
emit lio.rodata
emit dtr.rodata
emit gfmt.rodata
emit gcmds.rodata
text_end:

// ---- Writable Data & BSS ----
align 4096
rw_start:
    qword 0
file_end:
    emit crc.bss
crc_bss_end:
region bss, address=crc_bss_end
    g_seg_argv:    reserve u64[64], align=8
    g_gpu_hooks:   reserve dabi.GpuDriverHooks, align=8
    g_gpu_cli:     reserve gcmds.GpuCliCtx, align=8
    g_gpu_ktr_w:   reserve wr.KtrWriter, align=8
    g_gpu_ktr_f:   reserve lio.KtrLinuxFile, align=8
    g_gpu_ktr_ev:  reserve ev.KtrEvent[64], align=16
    g_gpu_ktr_enc: reserve u8[16384], align=16
    g_gpu_sess:    reserve gst.GpuCapSession, align=16
    g_gpu_ib_pool: reserve u8[262144], align=16
    g_gpu_bo_pool: reserve u8[262144], align=16
    g_gpu_out_buf: reserve u8[262144], align=16
    g_gpu_khd_buf: reserve u8[262144], align=16
    g_gpu_tr_buf:  reserve u8[262144], align=16
    bss_end:       reserve u8[1], align=1
end
