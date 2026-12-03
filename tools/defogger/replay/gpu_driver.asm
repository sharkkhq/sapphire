// tools/defogger/replay/gpu_driver.asm — Standalone freestanding x86-64 `defogger-gpurep` CLI driver
// Built with: ./kyogre build --target sysv_x64 tools/defogger/replay/gpu_driver.asm -o defogger-gpurep
// Supports: plan, replay, goto submit, diff-replay, diff-cap.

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
import "tools/defogger/trace/crc.asm" as crc
import "tools/defogger/trace/format.asm" as kfmt
import "tools/defogger/trace/io.asm" as kio_if
import "tools/defogger/trace/lz4.asm" as lz4
import "tools/defogger/trace/codecs.asm" as codecs
import "tools/defogger/trace/reader.asm" as krd
import "tools/defogger/trace/linux_io.asm" as lio
import "tools/defogger/desc/schema.asm" as khd
import "tools/defogger/desc/lookup.asm" as klook
import "tools/defogger/provenance/sidecar.asm" as sidecar
import "tools/defogger/diff/types.asm" as dt
import "tools/defogger/diff/align.asm" as aln
import "tools/defogger/diff/gpu_diff.asm" as gdiff
import "tools/defogger/diff/gpu_bufdiff.asm" as gbd
import "tools/defogger/replay/gpu/schema.asm" as rsch
import "tools/defogger/replay/gpu/plan.asm" as gplan
import "tools/defogger/replay/gpu/extract.asm" as gext
import "tools/defogger/replay/gpu/exec.asm" as gexec
import "tools/defogger/replay/gpu/commands.asm" as grcmd

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    and rsp, -16

    cmp r12, 2
    jb .exit_usage

    // Initialize GpuRepCliCtx
    lea rdi, [g_gr_ctx]
    lea rax, [g_gr_plan_a]
    mov qword [rdi + grcmd.GpuRepCliCtx.plan_a], rax
    lea rax, [g_gr_plan_b]
    mov qword [rdi + grcmd.GpuRepCliCtx.plan_b], rax
    lea rax, [g_gr_ib_a]
    mov qword [rdi + grcmd.GpuRepCliCtx.ib_pool_a], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.ib_pool_a_cap], 262144
    lea rax, [g_gr_bo_a]
    mov qword [rdi + grcmd.GpuRepCliCtx.bo_pool_a], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.bo_pool_a_cap], 1048576
    lea rax, [g_gr_ib_b]
    mov qword [rdi + grcmd.GpuRepCliCtx.ib_pool_b], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.ib_pool_b_cap], 262144
    lea rax, [g_gr_bo_b]
    mov qword [rdi + grcmd.GpuRepCliCtx.bo_pool_b], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.bo_pool_b_cap], 1048576
    lea rax, [g_gr_ktr_sc]
    mov qword [rdi + grcmd.GpuRepCliCtx.ktr_scratch], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.ktr_scratch_cap], 16384
    lea rax, [g_gr_khd]
    mov qword [rdi + grcmd.GpuRepCliCtx.khd_buf], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.khd_cap], 262144
    lea rax, [g_gr_dfg]
    mov qword [rdi + grcmd.GpuRepCliCtx.dfg_buf], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.dfg_cap], 1048576
    lea rax, [g_gr_aux_a]
    mov qword [rdi + grcmd.GpuRepCliCtx.aux_buf_a], rax
    lea rax, [g_gr_aux_b]
    mov qword [rdi + grcmd.GpuRepCliCtx.aux_buf_b], rax
    mov qword [rdi + grcmd.GpuRepCliCtx.aux_cap], 262144
    lea rax, [g_gr_pkts]
    mov qword [rdi + grcmd.GpuRepCliCtx.pkt_buf], rax

    lea rsi, [r12 - 1]
    lea rdx, [r13 + 8]
    call grcmd.gpurep_try_dispatch_argv
    cmp rax, -1
    je .exit_usage
    mov edi, eax
    call linux.exit

.exit_usage:
    mov edi, 2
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
emit krd.text
emit lio.text
emit klook.text
emit sidecar.text
emit aln.text
emit gdiff.text
emit gbd.text
emit gplan.text
emit gext.text
emit gexec.text
emit grcmd.text

align 8
emit crc.rodata
emit codecs.rodata
emit lio.rodata
emit gdiff.rodata
emit gexec.rodata
emit grcmd.rodata
text_end:

// ---- Writable Data & BSS ----
align 4096
rw_start:
    qword 0
file_end:
    emit crc.bss
crc_bss_end:
region bss, address=crc_bss_end
    g_gr_ctx:    reserve grcmd.GpuRepCliCtx, align=8
    g_gr_plan_a: reserve rsch.GpuReplayPlan, align=16
    g_gr_plan_b: reserve rsch.GpuReplayPlan, align=16
    g_gr_ib_a:   reserve u8[262144], align=16
    g_gr_bo_a:   reserve u8[1048576], align=16
    g_gr_ib_b:   reserve u8[262144], align=16
    g_gr_bo_b:   reserve u8[1048576], align=16
    g_gr_ktr_sc: reserve u8[16384], align=16
    g_gr_khd:    reserve u8[262144], align=16
    g_gr_dfg:   reserve u8[1048576], align=16
    g_gr_aux_a:  reserve u8[262144], align=16
    g_gr_aux_b:  reserve u8[262144], align=16
    g_gr_pkts:   reserve dt.GpuDiffPacket[1024], align=16
    bss_end:     reserve u8[1], align=1
end
