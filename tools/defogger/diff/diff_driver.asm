// tools/defogger/diff/kdbdiff.asm — Standalone Differential Debugging Driver (`kdbdiff`)
// Usage:
//   kdbdiff record-x64 <out.ktr> <binary> [args...]
//   kdbdiff record-a64 <port> <out.ktr> [max_steps]
//   kdbdiff trace <defogger_a> <trace_a.ktr> <defogger_b> <trace_b.ktr>
//   kdbdiff gpu <amd_pm4.khd> <rdna2.bin> <rdna3.bin>
// Exit codes: 0=no divergence (or record ok), 1=divergence, 2=transient divergence (reconverged), 3=error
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
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/crc.asm" as kcrc
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/core/effects.asm" as eff
import "defogger/arch/x86/tables.asm" as x86tbl
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/arch/a64/tables.asm" as a64tbl
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/arch/a64/format.asm" as a64f
import "defogger/core/decode_hook.asm" as dec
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
import "defogger/contract/types.asm" as ct
import "defogger/replay/delta_codec.asm" as dcod
import "defogger/diff/types.asm" as dt
import "defogger/diff/ktr_mini.asm" as kmini
import "defogger/diff/tracer_x64.asm" as tx64
import "defogger/diff/tracer_a64.asm" as ta64
import "defogger/diff/align.asm" as aln
import "defogger/diff/slice.asm" as slc
import "defogger/diff/gpu_diff.asm" as gdiff
import "defogger/diff/cmd_table.asm" as dctbl

DFG_BUF_CAP   = 524288
KTR_BUF_CAP    = 2097152
KHD_BUF_CAP    = 524288
STREAM_BUF_CAP = 65536

contract cstr_eq
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract parse_u64_dec
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract print_diff_report
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract seed_mask_for_anchor
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract print_root_cause
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  rax, rbx, rcx, rdx, rsi, rdi, rbp, r8..r15, flags
    stack_max 6840
    stack_net 0
    noreturn
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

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

// print_diff_report(rdi=DiffResult*, rsi=DiffEvent[])
print_diff_report:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                // res*
    mov r12, rsi                // events*

    xor r13d, r13d
.pdr_lp:
    cmp r13d, dword [rbx + dt.DiffResult.events_cnt]
    jae .pdr_sum
    imul r14, r13, dt.DiffEvent.SIZE
    add r14, r12                // ev*

    mov eax, dword [r14 + dt.DiffEvent.kind]
    cmp eax, dt.DIFF_EVT_FIRST_DIVERGENCE
    je .pdr_div
    cmp eax, dt.DIFF_EVT_RECONVERGED
    je .pdr_rec
    jmp .pdr_nx

.pdr_div:
    lea rdi, [s_div_hdr]
    call io.write_cstr
    mov rax, qword [r14 + dt.DiffEvent.sym_name_a]
    test rax, rax
    jz .pdr_div_nosym
    mov rdi, rax
    call io.write_cstr
    jmp .pdr_div_ln
.pdr_div_nosym:
    lea rdi, [s_anon]
    call io.write_cstr
.pdr_div_ln:
    lea rdi, [s_line_a]
    call io.write_cstr
    mov edi, dword [r14 + dt.DiffEvent.line_a]
    call io.write_dec64
    lea rdi, [s_line_b]
    call io.write_cstr
    mov edi, dword [r14 + dt.DiffEvent.line_b]
    call io.write_dec64
    lea rdi, [s_pc_a]
    call io.write_cstr
    mov rdi, qword [r14 + dt.DiffEvent.pc_a]
    call io.write_hex64
    lea rdi, [s_pc_b]
    call io.write_cstr
    mov rdi, qword [r14 + dt.DiffEvent.pc_b]
    call io.write_hex64
    lea rdi, [s_val_a]
    call io.write_cstr
    mov rdi, qword [r14 + dt.DiffEvent.val_a]
    call io.write_hex64
    lea rdi, [s_val_b]
    call io.write_cstr
    mov rdi, qword [r14 + dt.DiffEvent.val_b]
    call io.write_hex64
    lea rdi, [s_last_ag]
    call io.write_cstr
    mov edi, dword [r14 + dt.DiffEvent.last_agreed_line]
    call io.write_dec64
    call io.write_nl
    jmp .pdr_nx

.pdr_rec:
    lea rdi, [s_rec_hdr]
    call io.write_cstr
    mov rax, qword [r14 + dt.DiffEvent.sym_name_a]
    test rax, rax
    jz .pdr_rec_nosym
    mov rdi, rax
    call io.write_cstr
    jmp .pdr_rec_ln
.pdr_rec_nosym:
    lea rdi, [s_anon]
    call io.write_cstr
.pdr_rec_ln:
    lea rdi, [s_line_a]
    call io.write_cstr
    mov edi, dword [r14 + dt.DiffEvent.line_a]
    call io.write_dec64
    lea rdi, [s_val_eq]
    call io.write_cstr
    mov rdi, qword [r14 + dt.DiffEvent.val_a]
    call io.write_hex64
    call io.write_nl

.pdr_nx:
    inc r13d
    jmp .pdr_lp

.pdr_sum:
    cmp dword [rbx + dt.DiffResult.diverged], 0
    jne .pdr_sum_line
    lea rdi, [s_no_div]
    call io.write_cstr
.pdr_sum_line:
    lea rdi, [s_sum_a]
    call io.write_cstr
    mov edi, dword [rbx + dt.DiffResult.anchors_a]
    call io.write_dec64
    lea rdi, [s_sum_b]
    call io.write_cstr
    mov edi, dword [rbx + dt.DiffResult.anchors_b]
    call io.write_dec64
    lea rdi, [s_sum_al]
    call io.write_cstr
    mov edi, dword [rbx + dt.DiffResult.aligned_cnt]
    call io.write_dec64
    lea rdi, [s_sum_ag]
    call io.write_cstr
    mov edi, dword [rbx + dt.DiffResult.agreed_cnt]
    call io.write_dec64
    lea rdi, [s_sum_dv]
    call io.write_cstr
    mov edi, dword [rbx + dt.DiffResult.diverged]
    call io.write_dec64
    lea rdi, [s_sum_rc]
    call io.write_cstr
    mov edi, dword [rbx + dt.DiffResult.reconverged]
    call io.write_dec64
    call io.write_nl

    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// seed_mask_for_anchor(edi=arch, esi=anchor_kind, edx=val_idx) -> rax=reg_bitmask
seed_mask_for_anchor:
    cmp edi, dt.DIFF_ARCH_AARCH64
    je .sm_a64
    // x86-64: canonical GP indices 0=rax, 1=rcx, 2=rdx, 6=rsi, 7=rdi
    cmp esi, dt.ANCHOR_CONTRACT_ENTRY
    je .sm_x64_in
    // EXIT / default: slot 0 = rax (0), slot 1 = rdx (2)
    cmp edx, 1
    je .sm_x64_rdx
    mov eax, 1                  // bit 0 = rax
    ret
.sm_x64_rdx:
    mov eax, 4                  // bit 2 = rdx
    ret
.sm_x64_in:
    cmp edx, 0
    je .sm_x64_rdi
    cmp edx, 1
    je .sm_x64_rsi
    cmp edx, 2
    je .sm_x64_rdx
    mov eax, 2                  // bit 1 = rcx
    ret
.sm_x64_rdi:
    mov eax, 128                // bit 7 = rdi
    ret
.sm_x64_rsi:
    mov eax, 64                 // bit 6 = rsi
    ret
.sm_a64:
    // AArch64: inputs x0..x3, outputs x0..x1 -> bit = val_idx
    mov ecx, edx
    cmp ecx, 4
    jb .sm_a64_ok
    xor ecx, ecx
.sm_a64_ok:
    mov eax, 1
    shl rax, cl
    ret

// print_root_cause(rdi=SliceRootCause*)
print_root_cause:
    push rbx
    mov rbx, rdi
    cmp dword [rbx + dt.SliceRootCause.incomplete], 0
    jne .prc_inc
    cmp dword [rbx + dt.SliceRootCause.found], 0
    je .prc_done

    lea rdi, [s_rc_hdr]
    call io.write_cstr
    mov rax, qword [rbx + dt.SliceRootCause.sym_name_a]
    test rax, rax
    jnz .prc_sym
    mov rax, qword [rbx + dt.SliceRootCause.sym_name_b]
    test rax, rax
    jnz .prc_sym
    lea rax, [s_anon]
.prc_sym:
    mov rdi, rax
    call io.write_cstr
    lea rdi, [s_line_a]
    call io.write_cstr
    mov edi, dword [rbx + dt.SliceRootCause.line_a]
    call io.write_dec64
    lea rdi, [s_line_b]
    call io.write_cstr
    mov edi, dword [rbx + dt.SliceRootCause.line_b]
    call io.write_dec64
    lea rdi, [s_pc_a]
    call io.write_cstr
    mov rdi, qword [rbx + dt.SliceRootCause.pc_a]
    call io.write_hex64
    lea rdi, [s_pc_b]
    call io.write_cstr
    mov rdi, qword [rbx + dt.SliceRootCause.pc_b]
    call io.write_hex64
    lea rdi, [s_val_a]
    call io.write_cstr
    mov rdi, qword [rbx + dt.SliceRootCause.val_a]
    call io.write_hex64
    lea rdi, [s_val_b]
    call io.write_cstr
    mov rdi, qword [rbx + dt.SliceRootCause.val_b]
    call io.write_hex64
    lea rdi, [s_rc_slen]
    call io.write_cstr
    mov edi, dword [rbx + dt.SliceRootCause.slice_len_a]
    call io.write_dec64
    lea rdi, [s_rc_slen_b]
    call io.write_cstr
    mov edi, dword [rbx + dt.SliceRootCause.slice_len_b]
    call io.write_dec64
    call io.write_nl
    jmp .prc_done

.prc_inc:
    lea rdi, [s_slc_inc]
    call io.write_cstr
    mov edi, dword [rbx + dt.SliceRootCause.incomplete_side]
    call io.write_dec64
    lea rdi, [s_slc_rsn]
    call io.write_cstr
    mov eax, dword [rbx + dt.SliceRootCause.incomplete_reason]
    cmp eax, dt.SLICE_INC_NO_CODE
    je .prc_r_nocode
    cmp eax, dt.SLICE_INC_NO_DELTAS
    je .prc_r_nodelta
    cmp eax, dt.SLICE_INC_UNK_MEM
    je .prc_r_unkmem
    cmp eax, dt.SLICE_INC_DECODE
    je .prc_r_decode
    lea rdi, [s_rsn_ovf]
    jmp .prc_r_pr
.prc_r_nocode:
    lea rdi, [s_rsn_nocode]
    jmp .prc_r_pr
.prc_r_nodelta:
    lea rdi, [s_rsn_nodelta]
    jmp .prc_r_pr
.prc_r_unkmem:
    lea rdi, [s_rsn_unkmem]
    jmp .prc_r_pr
.prc_r_decode:
    lea rdi, [s_rsn_decode]
.prc_r_pr:
    call io.write_cstr
    call io.write_nl

.prc_done:
    pop rbx
    ret

_start:
    mov r12, qword [rsp]        // argc
    lea r13, [rsp + 8]          // argv
    sub rsp, 64

    cmp r12, 2
    jb .usage

    // Subcommand dispatch
    mov rdi, qword [r13 + 8]
    lea rsi, [s_cmd_rx64]
    call cstr_eq
    test eax, eax
    jnz .do_record_x64

    mov rdi, qword [r13 + 8]
    lea rsi, [s_cmd_ra64]
    call cstr_eq
    test eax, eax
    jnz .do_record_a64

    mov rdi, qword [r13 + 8]
    lea rsi, [s_cmd_trace]
    call cstr_eq
    test eax, eax
    jnz .do_trace

    mov rdi, qword [r13 + 8]
    lea rsi, [s_cmd_gpu]
    call cstr_eq
    test eax, eax
    jnz .do_gpu
    jmp .usage

    // ---- record-x64 <out.ktr> <binary> [args...] ----
.do_record_x64:
    cmp r12, 4
    jb .usage
    lea rdi, [g_tx64_work]
    mov rsi, qword [r13 + 16]   // out.ktr
    mov rdx, qword [r13 + 24]   // binary
    lea rcx, [r13 + 24]         // child_argv
    mov r8d, 50000
    call tx64.trace_record_x64
    test rax, rax
    js .err_io
    push rax
    lea rdi, [s_rec_ok]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    call io.write_nl
    xor edi, edi
    call linux.exit

    // ---- record-a64 <port> <out.ktr> [max_steps] ----
.do_record_a64:
    cmp r12, 4
    jb .usage
    mov rdi, qword [r13 + 16]   // port
    call parse_u64_dec
    mov qword [rsp + 0], rax
    mov qword [rsp + 8], 50000
    cmp r12, 5
    jb .ra64_go
    mov rdi, qword [r13 + 32]   // max_steps
    call parse_u64_dec
    test rax, rax
    jz .ra64_go
    mov qword [rsp + 8], rax
.ra64_go:
    lea rdi, [g_ta64_work]
    mov rsi, qword [rsp + 0]    // port
    mov rdx, qword [r13 + 24]   // out.ktr
    mov rcx, qword [rsp + 8]    // max_steps
    call ta64.trace_record_a64
    test rax, rax
    js .err_io
    push rax
    lea rdi, [s_rec_a64_ok]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    call io.write_nl
    xor edi, edi
    call linux.exit

    // ---- trace <defogger_a> <trace_a.ktr> <defogger_b> <trace_b.ktr> ----
.do_trace:
    cmp r12, 6
    jb .usage

    // Load & parse dfg_a
    mov rdi, qword [r13 + 16]
    lea rsi, [g_dfg_a]
    mov edx, DFG_BUF_CAP
    call io.read_file
    test rdx, rdx
    jz .err_io
    lea rdi, [g_view_a]
    lea rsi, [g_dfg_a]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .err_io

    // Load trace_a
    mov rdi, qword [r13 + 24]
    lea rsi, [g_ktr_a]
    mov edx, KTR_BUF_CAP
    call io.read_file
    test rdx, rdx
    jz .err_io
    mov qword [rsp + 0], rax    // ktr_a_len

    // Load & parse dfg_b
    mov rdi, qword [r13 + 32]
    lea rsi, [g_dfg_b]
    mov edx, DFG_BUF_CAP
    call io.read_file
    test rdx, rdx
    jz .err_io
    lea rdi, [g_view_b]
    lea rsi, [g_dfg_b]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .err_io

    // Load trace_b
    mov rdi, qword [r13 + 40]
    lea rsi, [g_ktr_b]
    mov edx, KTR_BUF_CAP
    call io.read_file
    test rdx, rdx
    jz .err_io
    mov qword [rsp + 8], rax    // ktr_b_len

    // Extract anchors A
    lea rdi, [g_view_a]
    lea rsi, [g_ktr_a]
    mov rdx, qword [rsp + 0]
    lea rcx, [g_anc_a]
    mov r8d, dt.DIFF_MAX_ANCHORS
    xor r9d, r9d
    call aln.diff_extract_anchors
    test rax, rax
    js .err_io
    mov qword [rsp + 16], rax   // cnt_a

    // Extract anchors B
    lea rdi, [g_view_b]
    lea rsi, [g_ktr_b]
    mov rdx, qword [rsp + 8]
    lea rcx, [g_anc_b]
    mov r8d, dt.DIFF_MAX_ANCHORS
    xor r9d, r9d
    call aln.diff_extract_anchors
    test rax, rax
    js .err_io
    mov qword [rsp + 24], rax   // cnt_b

    // Align & compare
    lea rdi, [g_anc_a]
    mov rsi, qword [rsp + 16]
    lea rdx, [g_anc_b]
    mov rcx, qword [rsp + 24]
    lea r8, [g_events]
    lea r9, [g_result]
    call aln.diff_compare

    lea rdi, [g_result]
    lea rsi, [g_events]
    call print_diff_report

    cmp dword [g_result + dt.DiffResult.diverged], 0
    je .exit_0

    // Backward dynamic data-dependence slicing from the first observed divergence on BOTH sides
    cmp dword [g_result + dt.DiffResult.events_cnt], 0
    je .skip_slice
    lea rbx, [g_events]
    cmp dword [rbx + dt.DiffEvent.kind], dt.DIFF_EVT_FIRST_DIVERGENCE
    jne .skip_slice

    // Slice side A
    mov eax, dword [rbx + dt.DiffEvent.idx_a]
    imul rax, dt.DiffAnchor.SIZE
    lea r14, [g_anc_a]
    add r14, rax
    mov edi, dword [r14 + dt.DiffAnchor.arch]
    mov esi, dword [rbx + dt.DiffEvent.anchor_kind]
    mov edx, dword [rbx + dt.DiffEvent.val_idx]
    call seed_mask_for_anchor

    lea r15, [g_slc_in]
    lea rcx, [g_view_a]
    mov qword [r15 + dt.SliceSideIn.dfg_view], rcx
    lea rcx, [g_ktr_a]
    mov qword [r15 + dt.SliceSideIn.ktr_buf], rcx
    mov rcx, qword [rsp + 0]
    mov qword [r15 + dt.SliceSideIn.ktr_len], rcx
    lea rcx, [g_slc_work_a]
    mov qword [r15 + dt.SliceSideIn.work], rcx
    mov rcx, qword [r14 + dt.DiffAnchor.seq]
    test rcx, rcx
    jz .slc_a_seq0
    dec rcx                     // anchor.seq is 1-based; convert to 0-based step index
.slc_a_seq0:
    mov qword [r15 + dt.SliceSideIn.start_step], rcx
    mov qword [r15 + dt.SliceSideIn.seed_regs], rax
    mov ecx, dword [r14 + dt.DiffAnchor.arch]
    mov dword [r15 + dt.SliceSideIn.arch], ecx
    mov dword [r15 + dt.SliceSideIn.pad0], 0
    mov qword [r15 + dt.SliceSideIn.load_bias], 0
    mov rdi, r15
    lea rsi, [g_slc_out_a]
    call slc.diff_slice_trace

    // Slice side B
    mov eax, dword [rbx + dt.DiffEvent.idx_b]
    imul rax, dt.DiffAnchor.SIZE
    lea r14, [g_anc_b]
    add r14, rax
    mov edi, dword [r14 + dt.DiffAnchor.arch]
    mov esi, dword [rbx + dt.DiffEvent.anchor_kind]
    mov edx, dword [rbx + dt.DiffEvent.val_idx]
    call seed_mask_for_anchor

    lea r15, [g_slc_in]
    lea rcx, [g_view_b]
    mov qword [r15 + dt.SliceSideIn.dfg_view], rcx
    lea rcx, [g_ktr_b]
    mov qword [r15 + dt.SliceSideIn.ktr_buf], rcx
    mov rcx, qword [rsp + 8]
    mov qword [r15 + dt.SliceSideIn.ktr_len], rcx
    lea rcx, [g_slc_work_b]
    mov qword [r15 + dt.SliceSideIn.work], rcx
    mov rcx, qword [r14 + dt.DiffAnchor.seq]
    test rcx, rcx
    jz .slc_b_seq0
    dec rcx                     // anchor.seq is 1-based; convert to 0-based step index
.slc_b_seq0:
    mov qword [r15 + dt.SliceSideIn.start_step], rcx
    mov qword [r15 + dt.SliceSideIn.seed_regs], rax
    mov ecx, dword [r14 + dt.DiffAnchor.arch]
    mov dword [r15 + dt.SliceSideIn.arch], ecx
    mov dword [r15 + dt.SliceSideIn.pad0], 0
    mov qword [r15 + dt.SliceSideIn.load_bias], 0
    mov rdi, r15
    lea rsi, [g_slc_out_b]
    call slc.diff_slice_trace

    // Align slices by provenance & report earliest root cause (or slice incomplete)
    lea rdi, [g_slc_out_a]
    lea rsi, [g_slc_out_b]
    lea rdx, [g_root_cause]
    call slc.diff_slice_root_cause

    lea rdi, [g_root_cause]
    call print_root_cause

.skip_slice:
    cmp dword [g_result + dt.DiffResult.reconverged], 0
    jne .exit_2
    mov edi, 1
    call linux.exit

    // ---- gpu <amd_pm4.khd> <rdna2.bin> <rdna3.bin> ----
.do_gpu:
    cmp r12, 5
    jb .usage

    // Load & validate KHD
    mov rdi, qword [r13 + 16]
    lea rsi, [g_khd_buf]
    mov edx, KHD_BUF_CAP
    call io.read_file
    test rdx, rdx
    jz .err_io
    lea rdi, [g_khd_buf]
    mov rsi, rax
    call klook.validate
    cmp eax, khd.OK
    jne .err_io

    // Load rdna2 stream
    mov rdi, qword [r13 + 24]
    lea rsi, [g_str_r2]
    mov edx, STREAM_BUF_CAP
    call io.read_file
    test rdx, rdx
    jz .err_io
    mov qword [rsp + 0], rax

    // Load rdna3 stream
    mov rdi, qword [r13 + 32]
    lea rsi, [g_str_r3]
    mov edx, STREAM_BUF_CAP
    call io.read_file
    test rdx, rdx
    jz .err_io
    mov qword [rsp + 8], rax

    // Parse RDNA2 (KHD_GEN_AMD_GFX103)
    lea rdi, [g_khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    lea rdx, [g_str_r2]
    mov rcx, qword [rsp + 0]
    lea r8, [g_pkts_r2]
    mov r9d, dt.GPU_MAX_PKTS
    call gdiff.gpu_parse_stream
    mov qword [rsp + 16], rax

    // Parse RDNA3 (KHD_GEN_AMD_GFX11)
    lea rdi, [g_khd_buf]
    mov esi, khd.GEN_AMD_GFX11
    lea rdx, [g_str_r3]
    mov rcx, qword [rsp + 8]
    lea r8, [g_pkts_r3]
    mov r9d, dt.GPU_MAX_PKTS
    call gdiff.gpu_parse_stream
    mov qword [rsp + 24], rax

    // Diff semantic streams
    lea rdi, [g_khd_buf]
    lea rsi, [g_pkts_r2]
    mov rdx, qword [rsp + 16]
    lea rcx, [g_pkts_r3]
    mov r8, qword [rsp + 24]
    xor r9d, r9d
    call gdiff.gpu_diff_streams
    test rax, rax
    jz .exit_0
    mov edi, 1
    call linux.exit

.exit_0:
    xor edi, edi
    call linux.exit
.exit_2:
    mov edi, 2
    call linux.exit
.usage:
    lea rdi, [s_usage]
    call io.write_cstr
    mov edi, 3
    call linux.exit
.err_io:
    lea rdi, [s_err_io]
    call io.write_cstr
    mov edi, 3
    call linux.exit

emit linux.text
emit linux.ipc
emit linux.net
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit sidecar.text
emit kcrc.text
emit kcrc.rodata
emit klook.text
emit psys.text
emit io.text
emit eff.text
emit x86tbl.rodata
emit x86d.text
emit x86f.rodata
emit x86f.text
emit a64tbl.rodata
emit a64d.text
emit a64f.rodata
emit a64f.text
emit dec.text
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
emit kmini.text
emit dcod.text
emit tx64.text
emit ta64.text
emit aln.text
emit slc.text
emit gdiff.text
emit gdiff.rodata
emit dctbl.rodata

s_usage:
    byte "usage: defogger-diff record-x64 <out.ktr> <binary> [args...]\n"
    byte "       defogger-diff record-a64 <port> <out.ktr> [max_steps]\n"
    byte "       defogger-diff trace <defogger_a> <trace_a.ktr> <defogger_b> <trace_b.ktr>\n"
    byte "       defogger-diff gpu <amd_pm4.khd> <rdna2.bin> <rdna3.bin>\n", 0
s_cmd_rx64:  byte "record-x64", 0
s_cmd_ra64:  byte "record-a64", 0
s_cmd_trace: byte "trace", 0
s_cmd_gpu:   byte "gpu", 0
s_err_io:    byte "defogger-diff: I/O or format parse error\n", 0
s_rec_ok:    byte "recorded x86-64 trace steps=", 0
s_rec_a64_ok: byte "recorded aarch64 trace steps=", 0
s_div_hdr:   byte "[FIRST_DIVERGENCE] sym=", 0
s_rec_hdr:   byte "[RECONVERGED] sym=", 0
s_anon:      byte "<line>", 0
s_line_a:    byte " line_a=", 0
s_line_b:    byte " line_b=", 0
s_pc_a:      byte " pc_a=", 0
s_pc_b:      byte " pc_b=", 0
s_val_a:     byte " val_a=", 0
s_val_b:     byte " val_b=", 0
s_val_eq:    byte " val=", 0
s_last_ag:   byte " last_agreed_line=", 0
s_no_div:    byte "[NO_DIVERGENCE] executions agreed at all aligned anchors\n", 0
s_sum_a:     byte "diff summary: anchors_a=", 0
s_sum_b:     byte " anchors_b=", 0
s_sum_al:    byte " aligned=", 0
s_sum_ag:    byte " agreed=", 0
s_sum_dv:    byte " diverged=", 0
s_sum_rc:    byte " reconverged=", 0
s_rc_hdr:    byte "[ROOT_CAUSE] sym=", 0
s_rc_slen:   byte " slice_a=", 0
s_rc_slen_b: byte " slice_b=", 0
s_slc_inc:   byte "[SLICE_INCOMPLETE] side=", 0
s_slc_rsn:   byte " reason=", 0
s_rsn_nocode:  byte "missing-code", 0
s_rsn_nodelta: byte "missing-deltas", 0
s_rsn_unkmem:  byte "unknown-mem-delta", 0
s_rsn_decode:  byte "decode-error", 0
s_rsn_ovf:     byte "slice-overflow", 0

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
    g_tx64_work: reserve tx64.TracerX64Work, align=16
    g_ta64_work: reserve ta64.TracerA64Work, align=16
    g_dfg_a:    reserve u8[DFG_BUF_CAP], align=16
    g_dfg_b:    reserve u8[DFG_BUF_CAP], align=16
    g_view_a:    reserve sidecar.DefoggerView, align=8
    g_view_b:    reserve sidecar.DefoggerView, align=8
    g_ktr_a:     reserve u8[KTR_BUF_CAP], align=16
    g_ktr_b:     reserve u8[KTR_BUF_CAP], align=16
    g_anc_a:     reserve dt.DiffAnchor[dt.DIFF_MAX_ANCHORS], align=16
    g_anc_b:     reserve dt.DiffAnchor[dt.DIFF_MAX_ANCHORS], align=16
    g_events:    reserve dt.DiffEvent[dt.DIFF_MAX_EVENTS], align=8
    g_result:    reserve dt.DiffResult, align=8
    g_khd_buf:   reserve u8[KHD_BUF_CAP], align=16
    g_str_r2:    reserve u8[STREAM_BUF_CAP], align=16
    g_str_r3:    reserve u8[STREAM_BUF_CAP], align=16
    g_pkts_r2:    reserve dt.GpuDiffPacket[dt.GPU_MAX_PKTS], align=16
    g_pkts_r3:    reserve dt.GpuDiffPacket[dt.GPU_MAX_PKTS], align=16
    g_slc_work_a: reserve dt.SliceWork, align=16
    g_slc_work_b: reserve dt.SliceWork, align=16
    g_slc_in:     reserve dt.SliceSideIn, align=8
    g_slc_out_a:  reserve dt.SliceTraceOut, align=8
    g_slc_out_b:  reserve dt.SliceTraceOut, align=8
    g_root_cause: reserve dt.SliceRootCause, align=8
    bss_end:      reserve u8[1], align=1
end
