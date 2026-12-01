// tools/kdb/capture/perf_driver.asm — Standalone freestanding x86-64 `kdbperf` CLI driver
// Subcommands: stat, record, report, export, commands, --help
// Built with: ./kyogre as --abi sysv_x64 -I . tools/kdb/capture/perf_driver.asm -o kdbperf

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem

import "../api/event.asm" as ev
import "../trace/format.asm" as fmt
import "../trace/io.asm" as io
import "../trace/crc.asm" as crc
import "../trace/lz4.asm" as lz4
import "../trace/codecs.asm" as codecs
import "../trace/writer.asm" as wr
import "../trace/reader.asm" as rdr
import "../trace/linux_io.asm" as lio
import "../provenance/kdbg.asm" as kdbg
import "../arch/x86/types.asm" as t
import "../arch/x86/tables.asm" as tbl
import "../arch/x86/decode.asm" as x86d
import "../arch/x86/format.asm" as x86f
import "perf/out.asm" as pout

import "perf/abi.asm" as pabi
import "perf/sys.asm" as psys
import "perf/ring.asm" as pring
import "perf/ktr_emit.asm" as pkemit
import "perf/report.asm" as prep
import "perf/commands.asm" as pcmds
import "../export/perfetto.asm" as pexp

// ---- W^X ELF64 Executable Header ----
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// ---- Local Contracts ----
contract drv_streq
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract drv_parse_u64
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract drv_export_write
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract drv_print_stat
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract cmd_stat
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5120
    stack_net 0
end

contract cmd_record
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5760
    stack_net 0
end

contract cmd_report
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1280
    stack_net 0
end

contract cmd_export
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1920
    stack_net 0
end

contract cmd_help
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

// ---- Entry Point ----
_start:
    mov r12, qword [rsp]                // argc
    lea r13, [rsp + 8]                  // argv
    lea r14, [r13 + r12 * 8 + 8]        // envp
    and rsp, -16

    cmp r12, 2
    jb .do_help

    mov rbx, qword [r13 + 8]            // argv[1]

    mov rdi, rbx
    lea rsi, [s_arg_stat]
    call drv_streq
    test rax, rax
    jnz .run_stat

    mov rdi, rbx
    lea rsi, [s_arg_record]
    call drv_streq
    test rax, rax
    jnz .run_record

    mov rdi, rbx
    lea rsi, [s_arg_report]
    call drv_streq
    test rax, rax
    jnz .run_report

    mov rdi, rbx
    lea rsi, [s_arg_export]
    call drv_streq
    test rax, rax
    jnz .run_export

.do_help:
    call cmd_help
    xor edi, edi
    mov eax, pabi.SYS_EXIT
    syscall

.run_stat:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    call cmd_stat
    mov edi, eax
    mov eax, pabi.SYS_EXIT
    syscall

.run_record:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    call cmd_record
    mov edi, eax
    mov eax, pabi.SYS_EXIT
    syscall

.run_report:
    mov rdi, r12
    mov rsi, r13
    call cmd_report
    mov edi, eax
    mov eax, pabi.SYS_EXIT
    syscall

.run_export:
    mov rdi, r12
    mov rsi, r13
    call cmd_export
    mov edi, eax
    mov eax, pabi.SYS_EXIT
    syscall

// ---- Helper Routines ----

// drv_streq(rdi=s1, rsi=s2) -> rax=1 if equal else 0
drv_streq:
    xor ecx, ecx
.sq_lp:
    movzx eax, byte [rdi + rcx]
    movzx edx, byte [rsi + rcx]
    cmp eax, edx
    jne .sq_ne
    test eax, eax
    jz .sq_eq
    inc rcx
    jmp .sq_lp
.sq_eq:
    mov eax, 1
    ret
.sq_ne:
    xor eax, eax
    ret

// drv_parse_u64(rdi=cstr) -> rax=value
drv_parse_u64:
    xor eax, eax
    xor ecx, ecx
.pu_lp:
    movzx edx, byte [rdi + rcx]
    cmp edx, '0'
    jb .pu_done
    cmp edx, '9'
    ja .pu_done
    sub edx, '0'
    imul rax, rax, 10
    add rax, rdx
    inc rcx
    jmp .pu_lp
.pu_done:
    ret

// Export file write callback: drv_export_write(rdi=ExportFileCtx*, rsi=buf, rdx=len) -> rax=0 or -1
// ExportFileCtx = { i64 fd; u64 bytes_written; }
drv_export_write:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rdx
    mov rdi, qword [rbx]                // fd
    // rsi = buf, rdx = len
    mov eax, pabi.SYS_WRITE
    syscall
    cmp rax, r12
    jne .ew_err
    add qword [rbx + 8], rax
    xor eax, eax
    add rsp, 8
    pop r12
    pop rbx
    ret
.ew_err:
    mov rax, -1
    add rsp, 8
    pop r12
    pop rbx
    ret

// drv_print_stat(rdi=PerfStatGroup*)
drv_print_stat:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov r12, rdi

    lea rdi, [s_stat_hdr]
    call pout.out_cstr
    xor r13d, r13d
.ps_lp:
    cmp r13d, dword [r12 + pabi.PerfStatGroup.count]
    jae .ps_ipc
    mov eax, r13d
    shl rax, 6
    lea rbx, [r12 + pabi.PerfStatGroup.slots + rax]
    cmp dword [rbx + pabi.PerfCounterSlot.available], 0
    je .ps_unavail

    lea rax, [prep.rep_cnt_names]
    mov rdi, qword [rax + r13 * 8]
    call pout.out_cstr
    lea rdi, [s_st_raw]
    call pout.out_cstr
    mov rdi, qword [rbx + pabi.PerfCounterSlot.raw_value]
    call pout.out_dec64
    lea rdi, [s_st_en]
    call pout.out_cstr
    mov rdi, qword [rbx + pabi.PerfCounterSlot.time_enabled]
    call pout.out_dec64
    lea rdi, [s_st_rn]
    call pout.out_cstr
    mov rdi, qword [rbx + pabi.PerfCounterSlot.time_running]
    call pout.out_dec64

    cmp dword [rbx + pabi.PerfCounterSlot.multiplexed], 0
    je .ps_ex
    lea rdi, [s_st_scaled]
    call pout.out_cstr
    mov rdi, qword [rbx + pabi.PerfCounterSlot.scaled_value]
    call pout.out_dec64
    lea rdi, [s_st_mux]
    call pout.out_cstr
    jmp .ps_nl
.ps_ex:
    lea rdi, [s_st_exact]
    call pout.out_cstr
.ps_nl:
    call pout.out_nl
    jmp .ps_next

.ps_unavail:
    lea rax, [prep.rep_cnt_names]
    mov rdi, qword [rax + r13 * 8]
    call pout.out_cstr
    lea rdi, [s_st_unavail]
    call pout.out_cstr
    call pout.out_nl
.ps_next:
    inc r13d
    jmp .ps_lp

.ps_ipc:
    // Print IPC estimate & branch mispredict rate
    lea rbx, [r12 + pabi.PerfStatGroup.slots]
    mov r8, qword [rbx + pabi.PerfCounterSlot.scaled_value]     // cycles
    mov r9, qword [rbx + 64 + pabi.PerfCounterSlot.scaled_value] // instructions
    test r8, r8
    jz .ps_br
    lea rdi, [s_st_ipc]
    call pout.out_cstr
    mov rax, r9
    imul rax, rax, 100
    xor edx, edx
    div r8
    xor edx, edx
    mov ecx, 100
    div rcx
    mov r13, rdx
    mov rdi, rax
    call pout.out_dec64
    lea rdi, [s_dot]
    call pout.out_cstr
    cmp r13, 10
    jae .ps_f2
    xor edi, edi
    call pout.out_dec64
.ps_f2:
    mov rdi, r13
    call pout.out_dec64
    call pout.out_nl

.ps_br:
    lea rbx, [r12 + pabi.PerfStatGroup.slots + 128]             // branches (slot 2)
    mov r8, qword [rbx + pabi.PerfCounterSlot.scaled_value]
    mov r9, qword [rbx + 64 + pabi.PerfCounterSlot.scaled_value] // branch-misses (slot 3)
    test r8, r8
    jz .ps_done
    lea rdi, [s_st_bmr]
    call pout.out_cstr
    mov rax, r9
    imul rax, rax, 10000
    xor edx, edx
    div r8
    xor edx, edx
    mov ecx, 100
    div rcx
    mov r13, rdx
    mov rdi, rax
    call pout.out_dec64
    lea rdi, [s_dot]
    call pout.out_cstr
    cmp r13, 10
    jae .ps_bf2
    xor edi, edi
    call pout.out_dec64
.ps_bf2:
    mov rdi, r13
    call pout.out_dec64
    lea rdi, [s_pct]
    call pout.out_cstr
    call pout.out_nl

.ps_done:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

// ---- cmd_help() ----
cmd_help:
    push rbx
    push r12
    sub rsp, 8
    lea rdi, [s_help_hdr]
    call pout.out_cstr
    xor ebx, ebx
    lea r12, [pcmds.perf_cmd_table]
.ch_lp:
    cmp ebx, pcmds.PERF_CMD_COUNT
    jae .ch_done
    lea rdi, [s_indent]
    call pout.out_cstr
    mov rdi, qword [r12 + pcmds.PerfCmdEntry.usage_cstr]
    call pout.out_cstr
    call pout.out_nl
    lea rdi, [s_indent2]
    call pout.out_cstr
    mov rdi, qword [r12 + pcmds.PerfCmdEntry.help_cstr]
    call pout.out_cstr
    call pout.out_nl
    add r12, pcmds.PerfCmdEntry.SIZE
    inc ebx
    jmp .ch_lp
.ch_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

// ---- cmd_stat(rdi=argc, rsi=argv, rdx=envp) -> rax=exit_code ----
cmd_stat:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 104                        // [rsp+0]: envp, [rsp+8]: out_ktr, [rsp+16]: core_only, [rsp+24]: prog_idx, [rsp+32]: wstatus, [rsp+40..104): KtrWriterCfg

    mov r12, rdi                        // argc
    mov r13, rsi                        // argv
    mov qword [rsp + 0], rdx            // envp
    mov qword [rsp + 8], 0              // out_ktr
    mov qword [rsp + 16], 0             // core_only = 0
    mov qword [rsp + 24], 0             // prog_idx = 0

    // Parse options starting at argv[2]
    mov ebx, 2
.cs_opt:
    cmp rbx, r12
    jae .cs_bad_args
    mov r14, qword [r13 + rbx * 8]

    mov rdi, r14
    lea rsi, [s_opt_dashdash]
    call drv_streq
    test rax, rax
    jnz .cs_found_dd

    mov rdi, r14
    lea rsi, [s_opt_core_only]
    call drv_streq
    test rax, rax
    jnz .cs_set_core

    mov rdi, r14
    lea rsi, [s_opt_out]
    call drv_streq
    test rax, rax
    jnz .cs_set_out

    // Non-option argument: treat as program start
    mov qword [rsp + 24], rbx
    jmp .cs_spawn

.cs_set_core:
    mov qword [rsp + 16], 1
    inc rbx
    jmp .cs_opt
.cs_set_out:
    inc rbx
    cmp rbx, r12
    jae .cs_bad_args
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 8], rax
    inc rbx
    jmp .cs_opt
.cs_found_dd:
    inc rbx
    cmp rbx, r12
    jae .cs_bad_args
    mov qword [rsp + 24], rbx

.cs_spawn:
    mov rax, qword [rsp + 24]
    mov rdi, qword [r13 + rax * 8]      // prog path
    lea rsi, [r13 + rax * 8]            // prog argv
    mov rdx, qword [rsp + 0]            // envp
    call psys.perf_spawn_stopped
    test rax, rax
    js .cs_spawn_err
    mov r15, rax                        // child_pid

    lea rdi, [g_stat_grp]
    mov rsi, r15
    mov rdx, qword [rsp + 16]
    call pring.perf_stat_open_group

    lea rdi, [g_stat_grp]
    call pring.perf_stat_enable

    // Detach ptrace so child runs at native speed with 0 ptrace overhead
    mov edi, pabi.PTRACE_DETACH
    mov rsi, r15
    xor edx, edx
    xor ecx, ecx
    call psys.sys_ptrace

    // Wait for child completion
    mov rdi, r15
    lea rsi, [rsp + 32]
    xor edx, edx
    xor ecx, ecx
    call psys.sys_wait4

    lea rdi, [g_stat_grp]
    call pring.perf_stat_disable
    lea rdi, [g_stat_grp]
    call pring.perf_stat_read_group
    lea rdi, [g_stat_grp]
    call drv_print_stat

    // Optional KTR output
    mov rdi, qword [rsp + 8]
    test rdi, rdi
    jz .cs_cleanup
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .cs_cleanup
    mov qword [g_ktr_file + lio.KtrLinuxFile.fd], rax
    mov qword [g_ktr_file + lio.KtrLinuxFile.write_pos], 0

    lea rax, [lio.ktr_linux_io_vtable]
    mov qword [rsp + 40 + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [g_ktr_file]
    mov qword [rsp + 40 + wr.KtrWriterCfg.io_ctx], rax
    lea rax, [g_ev_buf]
    mov qword [rsp + 40 + wr.KtrWriterCfg.ev_buf], rax
    lea rax, [g_enc_buf]
    mov qword [rsp + 40 + wr.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + 40 + wr.KtrWriterCfg.enc_cap], 262144
    mov qword [rsp + 40 + wr.KtrWriterCfg.session_id_lo], 0x5045524630303031
    mov qword [rsp + 40 + wr.KtrWriterCfg.session_id_hi], 1
    mov dword [rsp + 40 + wr.KtrWriterCfg.ev_cap], 1024
    mov dword [rsp + 40 + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

    lea rdi, [g_ktr_writer]
    lea rsi, [rsp + 40]
    call wr.ktr_writer_init
    lea rdi, [g_emit_ctx]
    lea rsi, [g_ktr_writer]
    call pkemit.perf_ktr_init
    lea rdi, [g_emit_ctx]
    call pkemit.perf_ktr_emit_clock_cal
    call psys.sys_clock_monotonic_ns
    mov rcx, rax
    lea rdi, [g_emit_ctx]
    lea rsi, [g_stat_grp]
    mov rdx, r15
    call pkemit.perf_ktr_emit_stat_group
    lea rdi, [g_ktr_writer]
    call wr.ktr_writer_finish
    mov rdi, qword [g_ktr_file + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

.cs_cleanup:
    lea rdi, [g_stat_grp]
    call pring.perf_stat_close_group
    xor eax, eax
    jmp .cs_ret

.cs_bad_args:
    lea rdi, [s_err_args]
    call pout.out_cstr
    mov eax, 1
    jmp .cs_ret
.cs_spawn_err:
    lea rdi, [s_err_spawn]
    call pout.out_cstr
    mov eax, 1
.cs_ret:
    add rsp, 104
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- cmd_record(rdi=argc, rsi=argv, rdx=envp) -> rax=exit_code ----
cmd_record:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 264                        // [rsp+0..128): PerfEventAttr, [rsp+128..192): KtrWriterCfg,
                                        // [rsp+192..216): pollfd[3] (8B each), [rsp+216]: envp,
                                        // [rsp+224]: out_ktr, [rsp+232]: period, [rsp+240]: flags(bit0=no_ibs,bit1=no_lbr),
                                        // [rsp+248]: prog_idx, [rsp+256]: wstatus

    mov r12, rdi                        // argc
    mov r13, rsi                        // argv
    mov qword [rsp + 216], rdx          // envp
    mov qword [rsp + 224], 0            // out_ktr
    mov qword [rsp + 232], 100000       // default period = 100,000 cycles
    mov qword [rsp + 240], 0            // flags
    mov qword [rsp + 248], 0            // prog_idx

    mov ebx, 2
.cr_opt:
    cmp rbx, r12
    jae .cr_bad_args
    mov r14, qword [r13 + rbx * 8]

    mov rdi, r14
    lea rsi, [s_opt_dashdash]
    call drv_streq
    test rax, rax
    jnz .cr_found_dd

    mov rdi, r14
    lea rsi, [s_opt_o]
    call drv_streq
    test rax, rax
    jnz .cr_set_o

    mov rdi, r14
    lea rsi, [s_opt_period]
    call drv_streq
    test rax, rax
    jnz .cr_set_per

    mov rdi, r14
    lea rsi, [s_opt_no_ibs]
    call drv_streq
    test rax, rax
    jnz .cr_set_no_ibs

    mov rdi, r14
    lea rsi, [s_opt_no_lbr]
    call drv_streq
    test rax, rax
    jnz .cr_set_no_lbr

    mov qword [rsp + 248], rbx
    jmp .cr_start

.cr_set_o:
    inc rbx
    cmp rbx, r12
    jae .cr_bad_args
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 224], rax
    inc rbx
    jmp .cr_opt
.cr_set_per:
    inc rbx
    cmp rbx, r12
    jae .cr_bad_args
    mov rdi, qword [r13 + rbx * 8]
    call drv_parse_u64
    cmp rax, 1000
    jae .cr_per_ok
    mov eax, 1000
.cr_per_ok:
    mov qword [rsp + 232], rax
    inc rbx
    jmp .cr_opt
.cr_set_no_ibs:
    or qword [rsp + 240], 1
    inc rbx
    jmp .cr_opt
.cr_set_no_lbr:
    or qword [rsp + 240], 2
    inc rbx
    jmp .cr_opt
.cr_found_dd:
    inc rbx
    cmp rbx, r12
    jae .cr_bad_args
    mov qword [rsp + 248], rbx

.cr_start:
    cmp qword [rsp + 224], 0
    je .cr_bad_args

    // Open KTR output file
    mov rdi, qword [rsp + 224]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .cr_io_err
    mov qword [g_ktr_file + lio.KtrLinuxFile.fd], rax
    mov qword [g_ktr_file + lio.KtrLinuxFile.write_pos], 0

    lea rax, [lio.ktr_linux_io_vtable]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [g_ktr_file]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_ctx], rax
    lea rax, [g_ev_buf]
    mov qword [rsp + 128 + wr.KtrWriterCfg.ev_buf], rax
    lea rax, [g_enc_buf]
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_cap], 262144
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_lo], 0x5045524652454331
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_hi], 1
    mov dword [rsp + 128 + wr.KtrWriterCfg.ev_cap], 1024
    mov dword [rsp + 128 + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

    lea rdi, [g_ktr_writer]
    lea rsi, [rsp + 128]
    call wr.ktr_writer_init
    test rax, rax
    js .cr_io_err

    lea rdi, [g_emit_ctx]
    lea rsi, [g_ktr_writer]
    call pkemit.perf_ktr_init

    // Initial CLOCK_MONOTONIC <-> RDTSC calibration pair
    lea rdi, [g_emit_ctx]
    call pkemit.perf_ktr_emit_clock_cal

    // Spawn child paused at entry
    mov rax, qword [rsp + 248]
    mov rdi, qword [r13 + rax * 8]
    lea rsi, [r13 + rax * 8]
    mov rdx, qword [rsp + 216]
    call psys.perf_spawn_stopped
    test rax, rax
    js .cr_spawn_err
    mov r15, rax                        // child_pid

    // Open core counting group (6 counters -> fits Zen 4 core PMCs cleanly alongside IBS)
    lea rdi, [g_stat_grp]
    mov rsi, r15
    mov edx, 1                          // core_only_6
    call pring.perf_stat_open_group

    // Open PMC+LBR sampling ring
    mov rdi, rsp
    mov rsi, qword [rsp + 232]
    mov edx, 1
    test qword [rsp + 240], 2
    jz .cr_lbr_on
    xor edx, edx
.cr_lbr_on:
    call pring.perf_build_lbr_attr
    lea rdi, [g_ring_pmc]
    mov rsi, rsp
    mov rdx, r15
    mov ecx, 64                         // 256 KiB ring
    mov r8d, pabi.SRC_PERF_PMC
    call pring.perf_ring_open

    // Open IBS Op & IBS Fetch rings if not --no-ibs
    mov dword [g_ring_ibs_op + pabi.PerfRing.active], 0
    mov dword [g_ring_ibs_fet + pabi.PerfRing.active], 0
    test qword [rsp + 240], 1
    jnz .cr_enable_all

    lea rdi, [pring.perf_sysfs_ibs_op]
    call psys.perf_discover_pmu_type
    cmp rax, 0
    jle .cr_try_ibs_fet
    mov rdi, rsp
    mov rsi, rax
    mov rdx, qword [rsp + 232]
    call pring.perf_build_ibs_op_attr
    lea rdi, [g_ring_ibs_op]
    mov rsi, rsp
    mov rdx, r15
    mov ecx, 64                         // 256 KiB ring
    mov r8d, pabi.SRC_PERF_IBS_OP
    call pring.perf_ring_open

.cr_try_ibs_fet:
    lea rdi, [pring.perf_sysfs_ibs_fetch]
    call psys.perf_discover_pmu_type
    cmp rax, 0
    jle .cr_enable_all
    mov rdi, rsp
    mov rsi, rax
    mov rdx, qword [rsp + 232]
    shl rdx, 1                          // fetch period = 2x op period
    call pring.perf_build_ibs_fetch_attr
    lea rdi, [g_ring_ibs_fet]
    mov rsi, rsp
    mov rdx, r15
    mov ecx, 32                         // 128 KiB ring
    mov r8d, pabi.SRC_PERF_IBS_FETCH
    call pring.perf_ring_open

.cr_enable_all:
    lea rdi, [g_stat_grp]
    call pring.perf_stat_enable
    lea rdi, [g_ring_pmc]
    call pring.perf_ring_enable
    lea rdi, [g_ring_ibs_op]
    call pring.perf_ring_enable
    lea rdi, [g_ring_ibs_fet]
    call pring.perf_ring_enable

    // Record start timestamp and detach ptrace so child runs at native speed
    call psys.sys_clock_monotonic_ns
    mov rbp, rax                        // t_start_ns

    mov edi, pabi.PTRACE_DETACH
    mov rsi, r15
    xor edx, edx
    xor ecx, ecx
    call psys.sys_ptrace

    // Build pollfd array at [rsp+192] for active rings
    xor ebx, ebx                        // nfds
    cmp dword [g_ring_pmc + pabi.PerfRing.active], 0
    je .cr_pf1
    mov eax, dword [g_ring_pmc + pabi.PerfRing.fd]
    mov dword [rsp + 192 + rbx * 8], eax
    mov word  [rsp + 192 + rbx * 8 + 4], 1      // POLLIN
    mov word  [rsp + 192 + rbx * 8 + 6], 0
    inc ebx
.cr_pf1:
    cmp dword [g_ring_ibs_op + pabi.PerfRing.active], 0
    je .cr_pf2
    mov eax, dword [g_ring_ibs_op + pabi.PerfRing.fd]
    mov dword [rsp + 192 + rbx * 8], eax
    mov word  [rsp + 192 + rbx * 8 + 4], 1
    mov word  [rsp + 192 + rbx * 8 + 6], 0
    inc ebx
.cr_pf2:
    cmp dword [g_ring_ibs_fet + pabi.PerfRing.active], 0
    je .cr_poll_lp
    mov eax, dword [g_ring_ibs_fet + pabi.PerfRing.fd]
    mov dword [rsp + 192 + rbx * 8], eax
    mov word  [rsp + 192 + rbx * 8 + 4], 1
    mov word  [rsp + 192 + rbx * 8 + 6], 0
    inc ebx

.cr_poll_lp:
    // Poll active rings with 5ms timeout
    test ebx, ebx
    jz .cr_wait_chk
    lea rdi, [rsp + 192]
    mov rsi, rbx
    mov edx, 5
    call psys.sys_poll

    // Drain all active rings
    lea rdi, [g_ring_pmc]
    lea rsi, [pkemit.perf_ktr_on_pmc_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    lea rdi, [g_ring_ibs_op]
    lea rsi, [pkemit.perf_ktr_on_ibs_op_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    lea rdi, [g_ring_ibs_fet]
    lea rsi, [pkemit.perf_ktr_on_ibs_fetch_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

.cr_wait_chk:
    mov rdi, r15
    lea rsi, [rsp + 256]
    mov edx, pabi.WNOHANG
    xor ecx, ecx
    call psys.sys_wait4
    test rax, rax
    jz .cr_poll_lp

    // Child exited: disable all rings & counters
    lea rdi, [g_ring_pmc]
    call pring.perf_ring_disable
    lea rdi, [g_ring_ibs_op]
    call pring.perf_ring_disable
    lea rdi, [g_ring_ibs_fet]
    call pring.perf_ring_disable
    lea rdi, [g_stat_grp]
    call pring.perf_stat_disable

    // Final drain of all rings
    lea rdi, [g_ring_pmc]
    lea rsi, [pkemit.perf_ktr_on_pmc_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    lea rdi, [g_ring_ibs_op]
    lea rsi, [pkemit.perf_ktr_on_ibs_op_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    lea rdi, [g_ring_ibs_fet]
    lea rsi, [pkemit.perf_ktr_on_ibs_fetch_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    // Read & emit counting group + final clock cal pair
    lea rdi, [g_stat_grp]
    call pring.perf_stat_read_group
    call psys.sys_clock_monotonic_ns
    mov r14, rax                        // t_end_ns
    mov rcx, rax
    lea rdi, [g_emit_ctx]
    lea rsi, [g_stat_grp]
    mov rdx, r15
    call pkemit.perf_ktr_emit_stat_group

    lea rdi, [g_emit_ctx]
    call pkemit.perf_ktr_emit_clock_cal

    // Finish KTR file
    lea rdi, [g_ktr_writer]
    call wr.ktr_writer_finish
    mov rdi, qword [g_ktr_file + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    // Close perf rings and stat group
    lea rdi, [g_ring_pmc]
    call pring.perf_ring_close
    lea rdi, [g_ring_ibs_op]
    call pring.perf_ring_close
    lea rdi, [g_ring_ibs_fet]
    call pring.perf_ring_close
    lea rdi, [g_stat_grp]
    call pring.perf_stat_close_group

    // Print capture summary
    lea rdi, [s_rec_done]
    call pout.out_cstr
    mov rdi, qword [g_emit_ctx + pkemit.PerfKtrEmitCtx.pmc_samples]
    call pout.out_dec64
    lea rdi, [s_rec_lbr]
    call pout.out_cstr
    mov rdi, qword [g_emit_ctx + pkemit.PerfKtrEmitCtx.lbr_entries]
    call pout.out_dec64
    lea rdi, [s_rec_ibs_op]
    call pout.out_cstr
    mov rdi, qword [g_emit_ctx + pkemit.PerfKtrEmitCtx.ibs_op_samples]
    call pout.out_dec64
    lea rdi, [s_rec_ibs_fet]
    call pout.out_cstr
    mov rdi, qword [g_emit_ctx + pkemit.PerfKtrEmitCtx.ibs_fet_samples]
    call pout.out_dec64
    lea rdi, [s_rec_lost]
    call pout.out_cstr
    mov rdi, qword [g_emit_ctx + pkemit.PerfKtrEmitCtx.lost_events]
    call pout.out_dec64
    lea rdi, [s_rec_ms]
    call pout.out_cstr
    mov rax, r14
    sub rax, rbp
    xor edx, edx
    mov ecx, 1000000
    div rcx
    mov rdi, rax
    call pout.out_dec64
    call pout.out_nl

    xor eax, eax
    jmp .cr_ret

.cr_bad_args:
    lea rdi, [s_err_args]
    call pout.out_cstr
    mov eax, 1
    jmp .cr_ret
.cr_io_err:
    lea rdi, [s_err_io]
    call pout.out_cstr
    mov eax, 1
    jmp .cr_ret
.cr_spawn_err:
    lea rdi, [s_err_spawn]
    call pout.out_cstr
    mov eax, 1
.cr_ret:
    add rsp, 264
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- cmd_report(rdi=argc, rsi=argv) -> rax=exit_code ----
cmd_report:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 40                         // [rsp+0]: ktr_path, [rsp+8]: kdbg_path, [rsp+16]: bin_path

    mov r12, rdi
    mov r13, rsi
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 0

    mov ebx, 2
.rp_opt:
    cmp rbx, r12
    jae .rp_run
    mov r14, qword [r13 + rbx * 8]

    mov rdi, r14
    lea rsi, [s_opt_i]
    call drv_streq
    test rax, rax
    jnz .rp_set_i

    mov rdi, r14
    lea rsi, [s_opt_kdbg]
    call drv_streq
    test rax, rax
    jnz .rp_set_kdbg

    mov rdi, r14
    lea rsi, [s_opt_bin]
    call drv_streq
    test rax, rax
    jnz .rp_set_bin

    inc rbx
    jmp .rp_opt

.rp_set_i:
    inc rbx
    cmp rbx, r12
    jae .rp_bad
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 0], rax
    inc rbx
    jmp .rp_opt
.rp_set_kdbg:
    inc rbx
    cmp rbx, r12
    jae .rp_bad
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 8], rax
    inc rbx
    jmp .rp_opt
.rp_set_bin:
    inc rbx
    cmp rbx, r12
    jae .rp_bad
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 16], rax
    inc rbx
    jmp .rp_opt

.rp_run:
    mov rdi, qword [rsp + 0]
    test rdi, rdi
    jz .rp_bad

    xor esi, esi                        // O_RDWR (read existing)
    call lio.ktr_linux_open
    test rax, rax
    js .rp_io_err
    mov qword [g_ktr_file + lio.KtrLinuxFile.fd], rax
    mov qword [g_ktr_file + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [g_ktr_reader]
    lea rsi, [lio.ktr_linux_io_vtable]
    lea rdx, [g_ktr_file]
    lea rcx, [g_enc_buf]
    mov r8d, 262144
    call rdr.ktr_reader_open
    test rax, rax
    js .rp_io_err

    // Zero PerfReportState
    lea rdi, [g_rep_state]
    mov esi, prep.PerfReportState.SIZE
    call mem.zero

    // Optional .kdbg load
    mov rdi, qword [rsp + 8]
    test rdi, rdi
    jz .rp_chk_bin
    lea rsi, [g_kdbg_buf]
    mov edx, 524288
    call pout.out_read_file
    test rax, rax
    js .rp_chk_bin
    lea rdi, [g_kdbg_buf]
    mov rsi, rdx                        // file bytes read
    lea rdx, [g_kdbg_view]
    call kdbg.parse
    test rax, rax
    jnz .rp_chk_bin
    lea rax, [g_kdbg_view]
    mov qword [g_rep_state + prep.PerfReportState.kdbg_view], rax
    mov rax, qword [g_kdbg_view + kdbg.KdbgView.image_org]
    mov qword [g_rep_state + prep.PerfReportState.image_org], rax

.rp_chk_bin:
    mov rdi, qword [rsp + 16]
    test rdi, rdi
    jz .rp_do_rep
    lea rsi, [g_bin_buf]
    mov edx, 524288
    call pout.out_read_file
    test rax, rax
    js .rp_do_rep
    lea rax, [g_bin_buf]
    mov qword [g_rep_state + prep.PerfReportState.bin_buf], rax
    mov qword [g_rep_state + prep.PerfReportState.bin_size], rdx

.rp_do_rep:
    lea rdi, [g_rep_state]
    lea rsi, [g_ktr_reader]
    lea rdx, [g_ev_buf]
    mov ecx, 1024
    call prep.perf_report_run

    mov rdi, qword [g_ktr_file + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
    xor eax, eax
    jmp .rp_ret

.rp_bad:
    lea rdi, [s_err_args]
    call pout.out_cstr
    mov eax, 1
    jmp .rp_ret
.rp_io_err:
    lea rdi, [s_err_io]
    call pout.out_cstr
    mov eax, 1
.rp_ret:
    add rsp, 40
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- cmd_export(rdi=argc, rsi=argv) -> rax=exit_code ----
cmd_export:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 56                         // [rsp+0]: in_ktr, [rsp+8]: out_path, [rsp+16]: fmt_json, [rsp+24..40): ExportFileCtx {fd, bytes}

    mov r12, rdi
    mov r13, rsi
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 0             // 0=perfetto, 1=json

    mov ebx, 2
.ex_opt:
    cmp rbx, r12
    jae .ex_run
    mov r14, qword [r13 + rbx * 8]

    mov rdi, r14
    lea rsi, [s_opt_i]
    call drv_streq
    test rax, rax
    jnz .ex_set_i

    mov rdi, r14
    lea rsi, [s_opt_o]
    call drv_streq
    test rax, rax
    jnz .ex_set_o

    mov rdi, r14
    lea rsi, [s_opt_fmt]
    call drv_streq
    test rax, rax
    jnz .ex_set_fmt

    inc rbx
    jmp .ex_opt

.ex_set_i:
    inc rbx
    cmp rbx, r12
    jae .ex_bad
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 0], rax
    inc rbx
    jmp .ex_opt
.ex_set_o:
    inc rbx
    cmp rbx, r12
    jae .ex_bad
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 8], rax
    inc rbx
    jmp .ex_opt
.ex_set_fmt:
    inc rbx
    cmp rbx, r12
    jae .ex_bad
    mov rdi, qword [r13 + rbx * 8]
    lea rsi, [s_fmt_json]
    call drv_streq
    mov qword [rsp + 16], rax
    inc rbx
    jmp .ex_opt

.ex_run:
    cmp qword [rsp + 0], 0
    je .ex_bad
    cmp qword [rsp + 8], 0
    je .ex_bad

    // Open input KTR
    mov rdi, qword [rsp + 0]
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .ex_io_err
    mov qword [g_ktr_file + lio.KtrLinuxFile.fd], rax
    mov qword [g_ktr_file + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [g_ktr_reader]
    lea rsi, [lio.ktr_linux_io_vtable]
    lea rdx, [g_ktr_file]
    lea rcx, [g_enc_buf]
    mov r8d, 262144
    call rdr.ktr_reader_open
    test rax, rax
    js .ex_io_err

    // Open output file
    mov rdi, qword [rsp + 8]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .ex_io_err
    mov qword [rsp + 24], rax           // out_fd
    mov qword [rsp + 32], 0             // bytes_written

    lea rdi, [g_ktr_reader]
    lea rsi, [drv_export_write]
    lea rdx, [rsp + 24]
    lea rcx, [g_ev_buf]
    mov r8d, 1024
    cmp qword [rsp + 16], 0
    jne .ex_do_json
    call pexp.export_ktr_to_perfetto
    jmp .ex_done_exp
.ex_do_json:
    call pexp.export_ktr_to_chrome_json
.ex_done_exp:
    mov r14, rax                        // exported events or <0

    mov rdi, qword [rsp + 24]
    call lio.ktr_linux_close
    mov rdi, qword [g_ktr_file + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    test r14, r14
    js .ex_io_err

    lea rdi, [s_exp_done]
    call pout.out_cstr
    mov rdi, r14
    call pout.out_dec64
    lea rdi, [s_exp_bytes]
    call pout.out_cstr
    mov rdi, qword [rsp + 32]
    call pout.out_dec64
    call pout.out_nl

    xor eax, eax
    jmp .ex_ret

.ex_bad:
    lea rdi, [s_err_args]
    call pout.out_cstr
    mov eax, 1
    jmp .ex_ret
.ex_io_err:
    lea rdi, [s_err_io]
    call pout.out_cstr
    mov eax, 1
.ex_ret:
    add rsp, 56
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Emit Library Code ----
emit mem.text
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit rdr.text
emit lio.text
emit kdbg.text
emit x86d.text
emit x86f.text
emit pout.text
emit psys.text
emit pring.text
emit pkemit.text
emit prep.text
emit pexp.text

// ---- Read-only Data ----
emit crc.rodata
emit codecs.rodata
emit lio.rodata
emit tbl.rodata
emit x86f.rodata
emit pout.rodata
emit pring.rodata
emit prep.rodata
emit pcmds.rodata
emit pexp.rodata

s_arg_stat:      byte "stat", 0
s_arg_record:    byte "record", 0
s_arg_report:    byte "report", 0
s_arg_export:    byte "export", 0
s_opt_dashdash:  byte "--", 0
s_opt_core_only: byte "--core-only", 0
s_opt_out:       byte "--out", 0
s_opt_o:         byte "-o", 0
s_opt_i:         byte "-i", 0
s_opt_period:    byte "--period", 0
s_opt_no_ibs:    byte "--no-ibs", 0
s_opt_no_lbr:    byte "--no-lbr", 0
s_opt_kdbg:      byte "--kdbg", 0
s_opt_bin:       byte "--bin", 0
s_opt_fmt:       byte "--format", 0
s_fmt_json:      byte "json", 0

s_help_hdr:      byte "kdbperf — pure-assembly AMD Zen 4 performance capture, attribution & export\nUsage:\n", 0
s_indent:        byte "  ", 0
s_indent2:       byte "    ", 0
s_stat_hdr:      byte "=== kdbperf stat (AMD Family 19h Zen 4 PMCs) ===\n", 0
s_st_raw:        byte "  raw=", 0
s_st_en:         byte " enabled_ns=", 0
s_st_rn:         byte " running_ns=", 0
s_st_scaled:     byte " scaled=", 0
s_st_mux:        byte " [MULTIPLEXED/SCALED]", 0
s_st_exact:      byte " [EXACT: 100% running]", 0
s_st_unavail:    byte "  <unavailable>", 0
s_st_ipc:        byte "IPC estimate: ", 0
s_st_bmr:        byte "Branch mispredict rate: ", 0
s_dot:           byte ".", 0
s_pct:           byte "%", 0
s_rec_done:      byte "kdbperf record: pmc_samples=", 0
s_rec_lbr:       byte " lbr_entries=", 0
s_rec_ibs_op:    byte " ibs_op=", 0
s_rec_ibs_fet:   byte " ibs_fetch=", 0
s_rec_lost:      byte " lost=", 0
s_rec_ms:        byte " wall_ms=", 0
s_exp_done:      byte "kdbperf export: events=", 0
s_exp_bytes:     byte " bytes=", 0
s_err_args:      byte "kdbperf: invalid arguments (run `kdbperf --help`)\n", 0
s_err_io:        byte "kdbperf: I/O or KTR format error\n", 0
s_err_spawn:     byte "kdbperf: failed to spawn target program\n", 0

align 4096
text_end:

// ---- Writable Data / BSS (page-aligned for W^X) ----
rw_start:
    qword 0
file_end:

region bss, address=file_end
    g_stat_grp:     reserve pabi.PerfStatGroup, align=8
    g_ring_pmc:     reserve pabi.PerfRing, align=8
    g_ring_ibs_op:  reserve pabi.PerfRing, align=8
    g_ring_ibs_fet: reserve pabi.PerfRing, align=8
    g_ktr_file:     reserve lio.KtrLinuxFile, align=8
    g_ktr_writer:   reserve wr.KtrWriter, align=8
    g_ktr_reader:   reserve rdr.KtrReader, align=8
    g_emit_ctx:     reserve pkemit.PerfKtrEmitCtx, align=8
    g_kdbg_view:    reserve kdbg.KdbgView, align=8
    g_rep_state:    reserve prep.PerfReportState, align=8
    g_ring_scratch: reserve u8[8192], align=16
    g_ev_buf:       reserve u8[65536], align=16
    g_enc_buf:      reserve u8[262144], align=16
    g_kdbg_buf:     reserve u8[524288], align=16
    g_bin_buf:      reserve u8[524288], align=16
    bss_end:        reserve u8[1], align=1
end
