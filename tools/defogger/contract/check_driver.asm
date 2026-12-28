// tools/defogger/contract/kdbcheck.asm — Standalone Runtime Contract Validation Driver (`kdbcheck`)
// Usage:
//   kdbcheck live [--sym <name>] [--poison <bytes>] <file.defogger> <binary> [args...]
//   kdbcheck offline [--sym <name>] <file.defogger> <trace.ktr> [binary]
// Exit codes: 0=OBSERVED_OK (0 violations, 0 inconclusive), 1=VIOLATION, 2=INCONCLUSIVE, 3=error
// Pure freestanding Sapphire x86-64 assembly.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/str.hydro" as str
import "std/mem.hydro" as mem
import "std/fmt.hydro" as fmt
import "std/crypto/sha256.hydro" as sha
import "defogger/api/types.asm" as kapi
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/tables.asm" as tbl
import "defogger/arch/x86/decode.asm" as x86dec
import "defogger/arch/x86/format.asm" as x86fmt
import "defogger/arch/a64/tables.asm" as a64tbl
import "defogger/arch/a64/decode.asm" as a64dec
import "defogger/arch/a64/format.asm" as a64fmt
import "defogger/core/decode_hook.asm" as dec
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/crc.asm" as kcrc
import "defogger/replay/delta_codec.asm" as dcod
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/core/effects.asm" as eff
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/xstate.asm" as xs
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/linux/trace_actions.asm" as tact
import "defogger/target/rsp/types.asm" as rspt
import "defogger/target/rsp/proto.asm" as rspp
import "defogger/target/rsp/xml.asm" as rspx
import "defogger/target/rsp/client.asm" as rcli
import "defogger/target/rsp/transport_linux.asm" as rsptr
import "defogger/target/kdp/proto.asm" as kproto
import "defogger/target/kdp/codec.asm" as kcodec
import "defogger/target/kdp/transport_unix.asm" as kxport
import "defogger/target/kdp/client.asm" as kcli
import "defogger/target/common/types.asm" as ctgt
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/common/adapter_rsp.asm" as rspad
import "defogger/target/common/adapter_kdp.asm" as kdpad
import "defogger/contract/types.asm" as ct
import "defogger/contract/engine.asm" as eng
import "defogger/contract/report.asm" as rep
import "defogger/contract/live.asm" as live
import "defogger/contract/live_common.asm" as clive
import "defogger/contract/offline.asm" as off
import "defogger/contract/cmd_table.asm" as ctbl

DFG_MAX_SIZE = 1048576
BIN_MAX_SIZE  = 1048576

contract parse_u64_dec
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract cstr_eq
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  rax, rbx, rcx, rdx, rsi, rdi, rbp, r8..r15, flags
    stack_max 7184
    stack_net 0
    noreturn
end

// ---- W^X ELF64 Executable Header ----
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// cstr_eq(rdi=a, rsi=b) -> rax=1 if equal else 0
cstr_eq:
    xor ecx, ecx
.eq_lp:
    movzx eax, byte [rdi + rcx]
    movzx edx, byte [rsi + rcx]
    cmp eax, edx
    jne .eq_no
    test eax, eax
    jz .eq_yes
    inc rcx
    jmp .eq_lp
.eq_yes:
    mov eax, 1
    ret
.eq_no:
    xor eax, eax
    ret

// parse_u64_dec(rdi=cstr) -> rax=u64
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
    // [rsp+0]  mode (0=live, 1=offline)
    // [rsp+8]  sym_filter_cstr (or 0)
    // [rsp+16] poison_bytes
    // [rsp+24] argi

    cmp r12, 4
    jb .usage

    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 512   // default live poison window = 512B

    mov rdi, qword [r13 + 8]
    lea rsi, [s_live]
    call cstr_eq
    test eax, eax
    jnz .mode_live

    mov rdi, qword [r13 + 8]
    lea rsi, [s_live_rsp]
    call cstr_eq
    test eax, eax
    jnz .mode_live_rsp

    mov rdi, qword [r13 + 8]
    lea rsi, [s_live_kdp]
    call cstr_eq
    test eax, eax
    jnz .mode_live_kdp

    mov rdi, qword [r13 + 8]
    lea rsi, [s_offline]
    call cstr_eq
    test eax, eax
    jz .usage
    mov qword [rsp + 0], 1      // offline
    jmp .parse_opts

.mode_live_rsp:
    mov qword [rsp + 0], 2      // live-rsp (common target interface over RSP)
    jmp .parse_opts

.mode_live_kdp:
    mov qword [rsp + 0], 3      // live-kdp (common target interface over KDP bare-metal)
    jmp .parse_opts

.mode_live:
    mov qword [rsp + 0], 0      // live

.parse_opts:
    mov qword [rsp + 24], 2     // argi = 2
.opt_lp:
    mov rbx, qword [rsp + 24]
    cmp rbx, r12
    jae .usage
    mov rdi, qword [r13 + rbx * 8]
    lea rsi, [s_opt_sym]
    call cstr_eq
    test eax, eax
    jnz .opt_sym

    mov rbx, qword [rsp + 24]
    mov rdi, qword [r13 + rbx * 8]
    lea rsi, [s_opt_psn]
    call cstr_eq
    test eax, eax
    jz .opts_done

    mov rbx, qword [rsp + 24]
    inc rbx
    cmp rbx, r12
    jae .usage
    mov rdi, qword [r13 + rbx * 8]
    call parse_u64_dec
    mov qword [rsp + 16], rax
    inc rbx
    mov qword [rsp + 24], rbx
    jmp .opt_lp

.opt_sym:
    mov rbx, qword [rsp + 24]
    inc rbx
    cmp rbx, r12
    jae .usage
    mov rax, qword [r13 + rbx * 8]
    mov qword [rsp + 8], rax
    inc rbx
    mov qword [rsp + 24], rbx
    jmp .opt_lp

.opts_done:
    mov rbx, qword [rsp + 24]
    lea rax, [rbx + 2]
    cmp rax, r12
    ja .usage

    // Load & parse .defogger
    mov rdi, qword [r13 + rbx * 8]
    lea rsi, [g_dfg_buf]
    mov edx, DFG_MAX_SIZE
    call io.read_file
    test rdx, rdx
    jz .err_dfg

    lea rdi, [g_dfg_view]
    lea rsi, [g_dfg_buf]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .err_dfg

    // Initialize ContractOpts
    lea rdi, [g_opts]
    mov esi, ct.ContractOpts.SIZE
    call mem.zero
    mov rax, qword [rsp + 16]
    mov qword [g_opts + ct.ContractOpts.poison_bytes], rax
    mov dword [g_opts + ct.ContractOpts.filter_sym], sidecar.DFG_NONE

    // Optional --sym filter
    mov rsi, qword [rsp + 8]
    test rsi, rsi
    jz .init_eng
    lea rdi, [g_dfg_view]
    call sidecar.find_sym_by_name
    test rax, rax
    jz .err_sym
    sub rax, qword [g_dfg_view + sidecar.DefoggerView.syms_ptr]
    xor edx, edx
    mov ecx, sidecar.DFG_SYM_SZ
    div rcx
    mov dword [g_opts + ct.ContractOpts.filter_sym], eax

.init_eng:
    lea rdi, [g_engine]
    lea rsi, [g_dfg_view]
    lea rdx, [g_acts]
    mov ecx, ct.MAX_ACTIVATIONS
    lea r8, [g_finds]
    mov r9d, ct.MAX_FINDINGS
    call eng.init

    mov rbx, qword [rsp + 24]
    inc rbx
    cmp qword [rsp + 0], 1
    je .run_offline
    cmp qword [rsp + 0], 2
    je .run_live_rsp
    cmp qword [rsp + 0], 3
    je .run_live_kdp

    // ---- Live mode (native Linux ptrace, multi-threaded) ----
    lea rax, [g_live_work]
    mov qword [g_opts + ct.ContractOpts.work_buf], rax
    lea rdi, [g_engine]
    lea rsi, [g_dfg_view]
    mov rdx, qword [r13 + rbx * 8]
    lea rcx, [r13 + rbx * 8]
    lea r8, [g_opts]
    call live.run
    test rax, rax
    js .err_run
    jmp .report_and_exit

.run_live_rsp:
    // live-rsp <defogger> <spec> (e.g. 127.0.0.1:26000, 26000, or unix:/path)
    mov rsi, qword [r13 + rbx * 8] // spec_cstr
    xor edx, edx
.rlr_len:
    cmp byte [rsi + rdx], 0
    je .rlr_conn
    inc rdx
    jmp .rlr_len
.rlr_conn:
    push rsi
    push rdx
    lea rdi, [g_rsp_ops]
    call rspad.rsp_init_ops
    pop rdx
    pop rsi
    lea rdi, [g_rsp_ad]
    call rspad.rsp_connect_remote
    test rax, rax
    js .err_run

    lea rax, [g_rsp_ops]
    mov qword [g_tgt_handle + ctgt.TargetHandle.ops], rax
    lea rax, [g_rsp_ad]
    mov qword [g_tgt_handle + ctgt.TargetHandle.self], rax

    lea rdi, [g_engine]
    lea rsi, [g_dfg_view]
    lea rdx, [g_tgt_handle]
    lea rcx, [g_opts]
    lea r8, [g_clive_work]
    call clive.run
    test rax, rax
    js .err_run
    jmp .report_and_exit

.run_live_kdp:
    // live-kdp <defogger> <unix_sock_path>
    mov rsi, qword [r13 + rbx * 8] // unix_sock_cstr
    push rsi
    lea rdi, [g_kdp_ops]
    call kdpad.kdp_init_ops
    pop rsi
    lea rdi, [g_kdp_ad]
    call kdpad.kdp_connect_unix
    test rax, rax
    js .err_run

    lea rax, [g_kdp_ops]
    mov qword [g_tgt_handle + ctgt.TargetHandle.ops], rax
    lea rax, [g_kdp_ad]
    mov qword [g_tgt_handle + ctgt.TargetHandle.self], rax

    lea rdi, [g_engine]
    lea rsi, [g_dfg_view]
    lea rdx, [g_tgt_handle]
    lea rcx, [g_opts]
    lea r8, [g_clive_work]
    call clive.run
    test rax, rax
    js .err_run
    jmp .report_and_exit

.run_offline:
    lea rax, [g_off_ktr_buf]
    mov qword [g_opts + ct.ContractOpts.work_buf], rax
    xor ecx, ecx
    xor r8d, r8d
    lea rax, [rbx + 1]
    cmp rax, r12
    jae .off_go
    push rbx
    mov rdi, qword [r13 + rax * 8]
    lea rsi, [g_bin_buf]
    mov edx, BIN_MAX_SIZE
    call io.read_file
    pop rbx
    test rdx, rdx
    jz .off_no_bin
    lea rcx, [g_bin_buf]
    mov r8, rax
    jmp .off_go
.off_no_bin:
    xor ecx, ecx
    xor r8d, r8d
.off_go:
    lea rdi, [g_engine]
    lea rsi, [g_dfg_view]
    mov rdx, qword [r13 + rbx * 8]
    lea r9, [g_opts]
    call off.run
    test rax, rax
    js .err_run

.report_and_exit:
    lea rdi, [g_engine]
    call rep.print_report

    cmp qword [g_engine + ct.ContractEngine.stats + ct.ContractStats.violations], 0
    jne .exit_viol
    cmp qword [g_engine + ct.ContractEngine.stats + ct.ContractStats.inconclusive], 0
    jne .exit_inc
    xor edi, edi
    call linux.exit

.exit_viol:
    mov edi, 1
    call linux.exit

.exit_inc:
    mov edi, 2
    call linux.exit

.usage:
    lea rdi, [s_usage]
    call io.write_cstr
    mov edi, 3
    call linux.exit

.err_dfg:
    lea rdi, [s_err_dfg]
    call io.write_cstr
    mov edi, 3
    call linux.exit

.err_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    mov edi, 3
    call linux.exit

.err_run:
    lea rdi, [s_err_run]
    call io.write_cstr
    mov edi, 3
    call linux.exit

// ---- Emit imported code & read-only data ----
emit linux.text
emit linux.ipc
emit linux.net
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit tbl.rodata
emit x86dec.text
emit x86fmt.rodata
emit x86fmt.text
emit a64tbl.rodata
emit a64dec.text
emit a64fmt.rodata
emit a64fmt.text
emit dec.text
emit sidecar.text
emit kcrc.text
emit kcrc.rodata
emit dcod.text
emit psys.text
emit io.text
emit eff.text
emit tmem.text
emit bpt.text
emit xs.text
emit ptc.text
emit clip.text
emit tact.text
emit tact.rodata
emit rspp.text
emit rspx.text
emit rspx.rodata
emit rcli.text
emit rcli.rodata
emit rsptr.text
emit disp.text
emit rspad.text
emit rspad.rodata
emit kcodec.text
emit kxport.text
emit kcli.text
emit kdpad.text
emit kdpad.rodata
emit eng.text
emit rep.text
emit rep.rodata
emit live.text
emit clive.text
emit clive.rodata
emit off.text
emit ctbl.rodata

s_usage:
    byte "usage: defogger-check live [--sym <name>] [--poison <bytes>] <defogger> <binary> [args...]\n"
    byte "       defogger-check live-rsp [--sym <name>] [--poison <bytes>] <defogger> <host:port|port|unix:/path>\n"
    byte "       defogger-check live-kdp [--sym <name>] [--poison <bytes>] <defogger> <unix_sock>\n"
    byte "       defogger-check offline [--sym <name>] <defogger> <trace.ktr> [binary]\n", 0
s_live:      byte "live", 0
s_live_rsp:  byte "live-rsp", 0
s_live_kdp:  byte "live-kdp", 0
s_offline:   byte "offline", 0
s_opt_sym:   byte "--sym", 0
s_opt_psn:   byte "--poison", 0
s_err_dfg:  byte "defogger-check: failed to read or parse .defogger\n", 0
s_err_sym:   byte "defogger-check: symbol not found in .defogger\n", 0
s_err_run:   byte "defogger-check: execution/trace error\n", 0

align 4096
text_end:
rw_start:
    qword 0
file_end:
emit io.bss
    emit kcrc.bss
emit tact.bss
crc_bss_end:

region bss, address=crc_bss_end
    g_live_work:   reserve live.LiveWork, align=16
    g_clive_work:  reserve clive.CommonLiveWork, align=16
    g_rsp_ad:      reserve rspad.RspAdapter, align=16
    g_rsp_ops:     reserve ctgt.TargetOps, align=8
    g_kdp_ad:      reserve kdpad.KdpAdapter, align=16
    g_kdp_ops:     reserve ctgt.TargetOps, align=8
    g_tgt_handle:  reserve ctgt.TargetHandle, align=8
    g_off_ktr_buf: reserve u8[off.OFF_KTR_MAX], align=16
    g_dfg_buf:    reserve u8[DFG_MAX_SIZE], align=16
    g_bin_buf:     reserve u8[BIN_MAX_SIZE], align=16
    g_dfg_view:   reserve sidecar.DefoggerView, align=8
    g_engine:      reserve ct.ContractEngine, align=8
    g_acts:        reserve ct.ContractActivation[ct.MAX_ACTIVATIONS], align=16
    g_finds:       reserve ct.ContractFinding[ct.MAX_FINDINGS], align=8
    g_opts:        reserve ct.ContractOpts, align=8
    bss_end:       reserve u8[1], align=1
end
