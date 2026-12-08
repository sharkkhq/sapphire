// tools/defogger/capture/perf_driver.asm — Standalone freestanding x86-64 `defogger-perf` CLI driver
// Subcommands: stat, record, report, export, commands, --help
// Built with: ./kyogre build --target sysv_x64 tools/defogger/capture/perf_driver.asm -o defogger-perf

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as sfmt
import "std/crypto/sha256.asm" as sha
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/io.asm" as tio
import "defogger/trace/crc.asm" as crc
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as wr
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/linux_io.asm" as lio
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/tables.asm" as tbl
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/capture/perf/out.asm" as pout

import "defogger/capture/perf/abi.asm" as pabi
import "defogger/capture/perf/sys.asm" as pfsys
import "defogger/capture/perf/ring.asm" as pring
import "defogger/capture/perf/ktr_emit.asm" as pkemit
import "defogger/capture/perf/report.asm" as prep
import "defogger/capture/perf/commands.asm" as pcmds
import "defogger/export/perfetto.asm" as pexp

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

contract drv_write_all
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract drv_export_flush
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract drv_export_write
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract drv_print_stat
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract drv_print_uncore
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract drv_attach_thread_rings
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract drv_drain_all_rings
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5312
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
    stack_max 6272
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

// Robust write loop: drv_write_all(rdi=fd, rsi=buf, rdx=len) -> rax=0 or -1
// Handles short writes and retries on -EINTR (-4).
drv_write_all:
    mov r8, rdi
    mov r9, rsi
    mov r10, rdx
.wa_lp:
    test r10, r10
    jz .wa_ok
    mov rdi, r8
    mov rsi, r9
    mov rdx, r10
    mov eax, pabi.SYS_WRITE
    syscall
    cmp rax, -4                         // -EINTR
    je .wa_lp
    test rax, rax
    jle .wa_err
    add r9, rax
    sub r10, rax
    jmp .wa_lp
.wa_ok:
    xor eax, eax
    ret
.wa_err:
    mov rax, -1
    ret

// Flush 64 KiB export write buffer: drv_export_flush(rdi=ExportFileCtx*) -> rax=0 or -1
drv_export_flush:
    mov rax, qword [g_exp_buf_len]
    test rax, rax
    jz .ef_ok
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rax
    mov qword [g_exp_buf_len], 0
    mov rdi, qword [rbx]                // fd
    lea rsi, [g_exp_buf]
    mov rdx, r12
    call drv_write_all
    test rax, rax
    jnz .ef_err
    add qword [rbx + 8], r12
    xor eax, eax
    add rsp, 8
    pop r12
    pop rbx
    ret
.ef_err:
    mov rax, -1
    add rsp, 8
    pop r12
    pop rbx
    ret
.ef_ok:
    xor eax, eax
    ret

// Export file write callback: drv_export_write(rdi=ExportFileCtx*, rsi=buf, rdx=len) -> rax=0 or -1
// ExportFileCtx = { i64 fd; u64 bytes_written; }
// Buffers up to 64 KiB in g_exp_buf before issuing SYS_WRITE.
drv_export_write:
    test rdx, rdx
    jz .ew_zero
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rax, qword [g_exp_buf_len]
    mov ecx, 65536
    sub rcx, rax                        // free space in g_exp_buf
    cmp r13, rcx
    jbe .ew_append

    // Does not fit: flush buffered bytes first
    mov rdi, rbx
    call drv_export_flush
    test rax, rax
    jnz .ew_err

    // If incoming payload >= 64 KiB, write directly without double-copying
    cmp r13, 65536
    jb .ew_append
    mov rdi, qword [rbx]                // fd
    mov rsi, r12
    mov rdx, r13
    call drv_write_all
    test rax, rax
    jnz .ew_err
    add qword [rbx + 8], r13
    jmp .ew_ok

.ew_append:
    mov rax, qword [g_exp_buf_len]
    lea rdi, [g_exp_buf]
    add rdi, rax
    mov rsi, r12
    mov rdx, r13
    call mem.copy
    add qword [g_exp_buf_len], r13

.ew_ok:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.ew_err:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret
.ew_zero:
    xor eax, eax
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
    test r8, r8
    jz .ps_br
    lea rdi, [s_st_ipc]
    call pout.out_cstr
    mov r8, qword [rbx + pabi.PerfCounterSlot.scaled_value]     // cycles
    mov rax, qword [rbx + 64 + pabi.PerfCounterSlot.scaled_value] // instructions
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
    test r8, r8
    jz .ps_done
    lea rdi, [s_st_bmr]
    call pout.out_cstr
    mov r8, qword [rbx + pabi.PerfCounterSlot.scaled_value]
    mov rax, qword [rbx + 64 + pabi.PerfCounterSlot.scaled_value] // branch-misses (slot 3)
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

// drv_print_uncore(rdi=PerfUncoreInfo*)
drv_print_uncore:
    push rbx
    sub rsp, 16
    mov rbx, rdi
    lea rdi, [s_unc_hdr]
    call pout.out_cstr
    mov eax, dword [rbx + pabi.PerfUncoreInfo.l3_type]
    cmp eax, 0
    jle .pu_l3_abs
    mov rdi, rax
    call pout.out_dec64
    jmp .pu_df_lbl
.pu_l3_abs:
    lea rdi, [s_unc_absent]
    call pout.out_cstr
.pu_df_lbl:
    lea rdi, [s_unc_df]
    call pout.out_cstr
    mov eax, dword [rbx + pabi.PerfUncoreInfo.df_type]
    cmp eax, 0
    jle .pu_df_abs
    mov rdi, rax
    call pout.out_dec64
    jmp .pu_un_lbl
.pu_df_abs:
    lea rdi, [s_unc_absent]
    call pout.out_cstr
.pu_un_lbl:
    lea rdi, [s_unc_gen]
    call pout.out_cstr
    mov eax, dword [rbx + pabi.PerfUncoreInfo.uncore_type]
    cmp eax, 0
    jle .pu_un_abs
    mov rdi, rax
    call pout.out_dec64
    jmp .pu_nl
.pu_un_abs:
    lea rdi, [s_unc_absent]
    call pout.out_cstr
.pu_nl:
    call pout.out_nl
    add rsp, 16
    pop rbx
    ret

// drv_attach_thread_rings(rdi=tid, rsi=period, rdx=flags, rcx=ibs_op_type, r8=ibs_fet_type) -> rax=slot_idx or -1
drv_attach_thread_rings:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 160                        // [rsp..rsp+128): PerfEventAttr, [rsp+128]: flags, [rsp+136]: ibs_op_type, [rsp+144]: ibs_fet_type

    mov r12, rdi                        // tid
    mov r13, rsi                        // period
    mov qword [rsp + 128], rdx          // flags
    mov qword [rsp + 136], rcx          // ibs_op_type
    mov qword [rsp + 144], r8           // ibs_fet_type

    // Check if tid already attached
    mov ecx, dword [g_thread_count]
    lea r9, [g_tids]
    xor eax, eax
.at_dedup:
    cmp eax, ecx
    jae .at_alloc
    cmp dword [r9 + rax * 4], r12d
    je .at_ret
    inc eax
    jmp .at_dedup

.at_alloc:
    cmp ecx, pabi.PERF_MAX_THREADS
    jae .at_full
    mov r14d, ecx                       // slot = g_thread_count
    mov dword [r9 + r14 * 4], r12d
    inc dword [g_thread_count]

    // Ring offset = slot * PerfRing.SIZE (88)
    imul r15, r14, pabi.PerfRing.SIZE

    // 1. PMC+LBR ring
    mov rdi, rsp
    mov rsi, r13
    mov edx, 1
    test qword [rsp + 128], 2
    jz .at_lbr_on
    xor edx, edx
.at_lbr_on:
    call pring.perf_build_lbr_attr
    lea rdi, [g_rings_pmc]
    add rdi, r15
    mov rsi, rsp
    mov rdx, r12
    mov ecx, 64                         // 256 KiB ring
    mov r8d, pabi.SRC_PERF_PMC
    call pring.perf_ring_open
    lea rdi, [g_rings_pmc]
    add rdi, r15
    call pring.perf_ring_enable

    // 2. IBS Op & Fetch rings (if not --no-ibs)
    lea rax, [g_rings_ibs_op]
    mov dword [rax + r15 + pabi.PerfRing.active], 0
    lea rax, [g_rings_ibs_fet]
    mov dword [rax + r15 + pabi.PerfRing.active], 0
    test qword [rsp + 128], 1
    jnz .at_ok

    mov rax, qword [rsp + 136]
    cmp rax, 0
    jle .at_try_fet
    mov rdi, rsp
    mov rsi, rax
    mov rdx, r13
    call pring.perf_build_ibs_op_attr
    lea rdi, [g_rings_ibs_op]
    add rdi, r15
    mov rsi, rsp
    mov rdx, r12
    mov ecx, 64
    mov r8d, pabi.SRC_PERF_IBS_OP
    call pring.perf_ring_open
    lea rdi, [g_rings_ibs_op]
    add rdi, r15
    call pring.perf_ring_enable

.at_try_fet:
    mov rax, qword [rsp + 144]
    cmp rax, 0
    jle .at_ok
    mov rdi, rsp
    mov rsi, rax
    mov rdx, r13
    shl rdx, 1
    call pring.perf_build_ibs_fetch_attr
    lea rdi, [g_rings_ibs_fet]
    add rdi, r15
    mov rsi, rsp
    mov rdx, r12
    mov ecx, 32
    mov r8d, pabi.SRC_PERF_IBS_FETCH
    call pring.perf_ring_open
    lea rdi, [g_rings_ibs_fet]
    add rdi, r15
    call pring.perf_ring_enable

.at_ok:
    mov rax, r14
    jmp .at_ret
.at_full:
    mov rax, -1
.at_ret:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// drv_drain_all_rings()
drv_drain_all_rings:
    push rbx
    push r12
    sub rsp, 8
    xor ebx, ebx
.da_lp:
    cmp ebx, dword [g_thread_count]
    jae .da_done
    imul r12, rbx, pabi.PerfRing.SIZE

    lea rdi, [g_rings_pmc]
    add rdi, r12
    lea rsi, [pkemit.perf_ktr_on_pmc_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    lea rdi, [g_rings_ibs_op]
    add rdi, r12
    lea rsi, [pkemit.perf_ktr_on_ibs_op_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    lea rdi, [g_rings_ibs_fet]
    add rdi, r12
    lea rsi, [pkemit.perf_ktr_on_ibs_fetch_record]
    lea rdx, [g_emit_ctx]
    lea rcx, [g_ring_scratch]
    mov r8d, 8192
    call pring.perf_ring_drain

    inc ebx
    jmp .da_lp
.da_done:
    add rsp, 8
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
    call pfsys.perf_spawn_stopped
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
    call pfsys.sys_ptrace

    // Wait for child completion
    mov rdi, r15
    lea rsi, [rsp + 32]
    xor edx, edx
    xor ecx, ecx
    call pfsys.sys_wait4

    lea rdi, [g_stat_grp]
    call pring.perf_stat_disable
    lea rdi, [g_stat_grp]
    call pring.perf_stat_read_group
    lea rdi, [g_stat_grp]
    call drv_print_stat

    // Probe uncore PMUs (never fail if absent)
    lea rdi, [g_uncore_info]
    call pring.perf_probe_uncore
    lea rdi, [g_uncore_info]
    call drv_print_uncore
    lea rdi, [g_uncore_info]
    call pring.perf_uncore_close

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
    mov rax, 0x5045524630303031
    mov qword [rsp + 40 + wr.KtrWriterCfg.session_id_lo], rax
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
    call pfsys.sys_clock_monotonic_ns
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
    sub rsp, 680                        // [rsp+0..128): PerfEventAttr, [rsp+128..192): KtrWriterCfg,
                                        // [rsp+192..576): pollfd[48] (8B each), [rsp+576]: envp,
                                        // [rsp+584]: out_ktr, [rsp+592]: period, [rsp+600]: flags,
                                        // [rsp+608]: prog_idx, [rsp+616]: wstatus, [rsp+624]: ibs_op_type,
                                        // [rsp+632]: ibs_fet_type, [rsp+640]: new_tid/map_end, [rsp+648]: main_exited

    mov r12, rdi                        // argc
    mov r13, rsi                        // argv
    mov qword [rsp + 576], rdx          // envp
    mov qword [rsp + 584], 0            // out_ktr
    mov qword [rsp + 592], 100000       // default period = 100,000 cycles
    mov qword [rsp + 600], 0            // flags
    mov qword [rsp + 608], 0            // prog_idx
    mov qword [rsp + 624], -1           // ibs_op_type
    mov qword [rsp + 632], -1           // ibs_fet_type
    mov qword [rsp + 648], 0            // main_exited = 0
    mov dword [g_thread_count], 0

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

    mov qword [rsp + 608], rbx
    jmp .cr_start

.cr_set_o:
    inc rbx
    cmp rbx, r12
    jae .cr_bad_args
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 584], rax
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
    mov qword [rsp + 592], rax
    inc rbx
    jmp .cr_opt
.cr_set_no_ibs:
    or qword [rsp + 600], 1
    inc rbx
    jmp .cr_opt
.cr_set_no_lbr:
    or qword [rsp + 600], 2
    inc rbx
    jmp .cr_opt
.cr_found_dd:
    inc rbx
    cmp rbx, r12
    jae .cr_bad_args
    mov qword [rsp + 608], rbx

.cr_start:
    cmp qword [rsp + 584], 0
    je .cr_bad_args

    // Open KTR output file
    mov rdi, qword [rsp + 584]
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
    mov rax, 0x5045524652454331
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_lo], rax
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

    // Discover IBS PMU types once (if enabled)
    test qword [rsp + 600], 1
    jnz .cr_probe_unc
    lea rdi, [pring.perf_sysfs_ibs_op]
    call pfsys.perf_discover_pmu_type
    mov qword [rsp + 624], rax
    lea rdi, [pring.perf_sysfs_ibs_fetch]
    call pfsys.perf_discover_pmu_type
    mov qword [rsp + 632], rax

.cr_probe_unc:
    lea rdi, [g_uncore_info]
    call pring.perf_probe_uncore
    lea rdi, [g_uncore_info]
    call pring.perf_uncore_close

    // Spawn child paused at entry
    mov rax, qword [rsp + 608]
    mov rdi, qword [r13 + rax * 8]
    lea rsi, [r13 + rax * 8]
    mov rdx, qword [rsp + 576]
    call pfsys.perf_spawn_stopped
    test rax, rax
    js .cr_spawn_err
    mov r15, rax                        // child_pid

    // Capture PIE/ASLR executable load base from /proc/<pid>/maps and emit into KTR
    mov qword [rsp + 640], 0
    mov rdi, r15
    lea rsi, [rsp + 640]
    call pfsys.perf_read_exec_load_base
    test rax, rax
    jz .cr_open_stat
    lea rdi, [g_emit_ctx]
    mov rsi, r15
    mov rdx, rax                        // load_base
    mov rcx, qword [rsp + 640]          // map_end
    call pkemit.perf_ktr_emit_load_bias

.cr_open_stat:
    // Open core counting group (with inherit=1 for multi-thread aggregation)
    lea rdi, [g_stat_grp]
    mov rsi, r15
    mov edx, 1                          // core_only_4
    call pring.perf_stat_open_group

    lea rdi, [g_stat_grp]
    call pring.perf_stat_enable

    // Attach sampling rings for main thread (slot 0)
    mov rdi, r15
    mov rsi, qword [rsp + 592]
    mov rdx, qword [rsp + 600]
    mov rcx, qword [rsp + 624]
    mov r8, qword [rsp + 632]
    call drv_attach_thread_rings

    // Enable PTRACE_O_TRACECLONE so new threads get per-thread rings (0 stops on non-cloning code)
    mov edi, pabi.PTRACE_SETOPTIONS
    mov rsi, r15
    xor edx, edx
    mov ecx, pabi.PTRACE_O_TRACECLONE
    call pfsys.sys_ptrace

    // Record start timestamp and resume child at native speed
    call pfsys.sys_clock_monotonic_ns
    mov rbp, rax                        // t_start_ns

    mov edi, pabi.PTRACE_CONT
    mov rsi, r15
    xor edx, edx
    xor ecx, ecx
    call pfsys.sys_ptrace

.cr_poll_lp:
    // Build pollfd array at [rsp+192] across all attached threads
    xor ebx, ebx                        // nfds
    xor ecx, ecx                        // tidx
.cr_pf_lp:
    cmp ecx, dword [g_thread_count]
    jae .cr_do_poll
    imul rax, rcx, pabi.PerfRing.SIZE
    lea r8, [g_rings_pmc]
    cmp dword [r8 + rax + pabi.PerfRing.active], 0
    je .cr_pf_op
    mov edx, dword [r8 + rax + pabi.PerfRing.fd]
    mov dword [rsp + 192 + rbx * 8], edx
    mov word  [rsp + 192 + rbx * 8 + 4], 1      // POLLIN
    mov word  [rsp + 192 + rbx * 8 + 6], 0
    inc ebx
.cr_pf_op:
    lea r8, [g_rings_ibs_op]
    cmp dword [r8 + rax + pabi.PerfRing.active], 0
    je .cr_pf_fet
    mov edx, dword [r8 + rax + pabi.PerfRing.fd]
    mov dword [rsp + 192 + rbx * 8], edx
    mov word  [rsp + 192 + rbx * 8 + 4], 1
    mov word  [rsp + 192 + rbx * 8 + 6], 0
    inc ebx
.cr_pf_fet:
    lea r8, [g_rings_ibs_fet]
    cmp dword [r8 + rax + pabi.PerfRing.active], 0
    je .cr_pf_next
    mov edx, dword [r8 + rax + pabi.PerfRing.fd]
    mov dword [rsp + 192 + rbx * 8], edx
    mov word  [rsp + 192 + rbx * 8 + 4], 1
    mov word  [rsp + 192 + rbx * 8 + 6], 0
    inc ebx
.cr_pf_next:
    inc ecx
    jmp .cr_pf_lp

.cr_do_poll:
    test ebx, ebx
    jz .cr_wait_lp
    lea rdi, [rsp + 192]
    mov rsi, rbx
    mov edx, 5
    call pfsys.sys_poll

    call drv_drain_all_rings

.cr_wait_lp:
    // Non-blocking reap/handle all ptrace events across all threads
    mov rdi, -1
    lea rsi, [rsp + 616]
    mov edx, pabi.WNOHANG | pabi.WAIT_WALL
    xor ecx, ecx
    call pfsys.sys_wait4
    test rax, rax
    jz .cr_wait_none
    js .cr_all_done                     // -ECHILD: all threads exited

    mov r14, rax                        // tid that changed state
    mov eax, dword [rsp + 616]          // wstatus
    mov edx, eax
    and edx, 0x7f
    cmp edx, 0x7f
    jne .cr_tid_exited

    // Stopped: check ptrace event (wstatus >> 16)
    mov ecx, eax
    shr ecx, 16
    cmp ecx, pabi.PTRACE_EVENT_CLONE
    je .cr_ev_clone

    // Signal stop
    mov ecx, eax
    shr ecx, 8
    and ecx, 0xff                       // stop_sig
    cmp ecx, pabi.SIGSTOP
    je .cr_chk_new_tid
    cmp ecx, pabi.SIGTRAP
    je .cr_suppress_sig
    // Forward real signal
    mov edi, pabi.PTRACE_CONT
    mov rsi, r14
    xor edx, edx
    // rcx = sig
    call pfsys.sys_ptrace
    jmp .cr_wait_lp

.cr_chk_new_tid:
    // Initial SIGSTOP on newly cloned thread: ensure rings are attached, suppress SIGSTOP
    mov rdi, r14
    mov rsi, qword [rsp + 592]
    mov rdx, qword [rsp + 600]
    mov rcx, qword [rsp + 624]
    mov r8, qword [rsp + 632]
    call drv_attach_thread_rings
.cr_suppress_sig:
    mov edi, pabi.PTRACE_CONT
    mov rsi, r14
    xor edx, edx
    xor ecx, ecx
    call pfsys.sys_ptrace
    jmp .cr_wait_lp

.cr_ev_clone:
    // PTRACE_EVENT_CLONE: fetch new_tid via PTRACE_GETEVENTMSG and attach rings
    mov qword [rsp + 640], 0
    mov edi, pabi.PTRACE_GETEVENTMSG
    mov rsi, r14
    xor edx, edx
    lea rcx, [rsp + 640]
    call pfsys.sys_ptrace
    mov rdi, qword [rsp + 640]
    test rdi, rdi
    jz .cr_clone_cont
    mov rsi, qword [rsp + 592]
    mov rdx, qword [rsp + 600]
    mov rcx, qword [rsp + 624]
    mov r8, qword [rsp + 632]
    call drv_attach_thread_rings
.cr_clone_cont:
    mov edi, pabi.PTRACE_CONT
    mov rsi, r14
    xor edx, edx
    xor ecx, ecx
    call pfsys.sys_ptrace
    jmp .cr_wait_lp

.cr_tid_exited:
    cmp r14, r15
    jne .cr_wait_lp
    mov qword [rsp + 648], 1
    jmp .cr_wait_lp

.cr_wait_none:
    cmp qword [rsp + 648], 0
    je .cr_poll_lp

.cr_all_done:
    // Disable all rings & counters
    xor ebx, ebx
.cr_dis_lp:
    cmp ebx, dword [g_thread_count]
    jae .cr_dis_stat
    imul r12, rbx, pabi.PerfRing.SIZE
    lea rdi, [g_rings_pmc]
    add rdi, r12
    call pring.perf_ring_disable
    lea rdi, [g_rings_ibs_op]
    add rdi, r12
    call pring.perf_ring_disable
    lea rdi, [g_rings_ibs_fet]
    add rdi, r12
    call pring.perf_ring_disable
    inc ebx
    jmp .cr_dis_lp

.cr_dis_stat:
    lea rdi, [g_stat_grp]
    call pring.perf_stat_disable

    // Final drain of all thread rings
    call drv_drain_all_rings

    // Read & emit counting group + final clock cal pair
    lea rdi, [g_stat_grp]
    call pring.perf_stat_read_group
    call pfsys.sys_clock_monotonic_ns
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

    // Close all perf rings and stat group
    xor ebx, ebx
.cr_cls_lp:
    cmp ebx, dword [g_thread_count]
    jae .cr_cls_stat
    imul r12, rbx, pabi.PerfRing.SIZE
    lea rdi, [g_rings_pmc]
    add rdi, r12
    call pring.perf_ring_close
    lea rdi, [g_rings_ibs_op]
    add rdi, r12
    call pring.perf_ring_close
    lea rdi, [g_rings_ibs_fet]
    add rdi, r12
    call pring.perf_ring_close
    inc ebx
    jmp .cr_cls_lp

.cr_cls_stat:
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
    lea rdi, [s_rec_threads]
    call pout.out_cstr
    mov edi, dword [g_thread_count]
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
    add rsp, 680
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
    sub rsp, 40                         // [rsp+0]: ktr_path, [rsp+8]: dfg_path, [rsp+16]: bin_path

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
    lea rsi, [s_opt_dfg]
    call drv_streq
    test rax, rax
    jnz .rp_set_dfg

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
.rp_set_dfg:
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

    // Optional .defogger load
    mov rdi, qword [rsp + 8]
    test rdi, rdi
    jz .rp_chk_bin
    lea rsi, [g_dfg_buf]
    mov edx, 524288
    call pout.out_read_file
    test rax, rax
    js .rp_chk_bin
    lea rdi, [g_dfg_view]
    lea rsi, [g_dfg_buf]
    // rdx already holds file bytes read
    call sidecar.parse
    test rax, rax
    jnz .rp_chk_bin
    lea rax, [g_dfg_view]
    mov qword [g_rep_state + prep.PerfReportState.dfg_view], rax
    mov rax, qword [g_dfg_view + sidecar.DefoggerView.image_org]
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
    mov qword [g_exp_buf_len], 0        // reset 64 KiB export write buffer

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
    test r14, r14
    js .ex_close
    lea rdi, [rsp + 24]
    call drv_export_flush
    test rax, rax
    jz .ex_close
    mov r14, rax                        // propagate flush error (<0)
.ex_close:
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
emit str.text
emit sfmt.text
emit sha.text
emit linux.text
emit linux.ipc
emit psys.text
emit io.text
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit rdr.text
emit lio.text
emit sidecar.text
emit x86d.text
emit x86f.text
emit pout.text
emit pfsys.text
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
s_opt_dfg:      byte "--defogger", 0
s_opt_bin:       byte "--bin", 0
s_opt_fmt:       byte "--format", 0
s_fmt_json:      byte "json", 0

s_help_hdr:      byte "defogger-perf — pure-assembly AMD Zen 4 performance capture, attribution & export\nUsage:\n", 0
s_indent:        byte "  ", 0
s_indent2:       byte "    ", 0
s_stat_hdr:      byte "=== defogger-perf stat (AMD Family 19h Zen 4 PMCs) ===\n", 0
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
s_rec_done:      byte "defogger-perf record: pmc_samples=", 0
s_rec_lbr:       byte " lbr_entries=", 0
s_rec_ibs_op:    byte " ibs_op=", 0
s_rec_ibs_fet:   byte " ibs_fetch=", 0
s_rec_lost:      byte " lost=", 0
s_rec_threads:   byte " threads=", 0
s_rec_ms:        byte " wall_ms=", 0
s_unc_hdr:       byte "Uncore PMUs: amd_l3=", 0
s_unc_df:        byte " amd_df=", 0
s_unc_gen:       byte " amd_uncore=", 0
s_unc_absent:    byte "absent", 0
s_exp_done:      byte "defogger-perf export: events=", 0
s_exp_bytes:     byte " bytes=", 0
s_err_args:      byte "defogger-perf: invalid arguments (run `defogger-perf --help`)\n", 0
s_err_io:        byte "defogger-perf: I/O or KTR format error\n", 0
s_err_spawn:     byte "defogger-perf: failed to spawn target program\n", 0

align 4096
text_end:

// ---- Writable Data / BSS (page-aligned for W^X) ----
rw_start:
    qword 0
file_end:
    emit crc.bss
crc_bss_end:

region bss, address=crc_bss_end
    g_stat_grp:      reserve pabi.PerfStatGroup, align=8
    g_uncore_info:   reserve pabi.PerfUncoreInfo, align=8
    g_thread_count:  reserve u32, align=4
    g_tids:          reserve u32[16], align=4
    g_rings_pmc:     reserve u8[1408], align=8     // 16 * 88
    g_rings_ibs_op:  reserve u8[1408], align=8     // 16 * 88
    g_rings_ibs_fet: reserve u8[1408], align=8     // 16 * 88
    g_ktr_file:     reserve lio.KtrLinuxFile, align=8
    g_ktr_writer:   reserve wr.KtrWriter, align=8
    g_ktr_reader:   reserve rdr.KtrReader, align=8
    g_emit_ctx:     reserve pkemit.PerfKtrEmitCtx, align=8
    g_dfg_view:    reserve sidecar.DefoggerView, align=8
    g_rep_state:    reserve prep.PerfReportState, align=8
    g_ring_scratch: reserve u8[8192], align=16
    g_ev_buf:       reserve u8[65536], align=16
    g_enc_buf:      reserve u8[262144], align=16
    g_dfg_buf:     reserve u8[524288], align=16
    g_bin_buf:      reserve u8[524288], align=16
    g_exp_buf:      reserve u8[65536], align=16
    g_exp_buf_len:  reserve u64, align=8
    bss_end:        reserve u8[1], align=1
end
