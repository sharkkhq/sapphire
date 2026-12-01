// tools/kdb/main.asm — kdb native x86-64 freestanding debugger (M0 ptrace vertical slice)
// Pure Kyogre assembly, W^X ELF64 executable, zero libc / zero PT_INTERP / zero DT_NEEDED.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha

import "api/types.asm" as kapi
import "tools/kdb/arch/x86/types.asm" as t
import "tools/kdb/arch/x86/tables.asm" as tbl
import "tools/kdb/arch/x86/decode.asm" as x86d
import "tools/kdb/arch/x86/format.asm" as x86f
import "tools/kdb/provenance/kdbg.asm" as kdbg
import "target/linux/abi/ptrace_x64.asm" as pt
import "platform/linux/sys.asm" as psys
import "platform/linux/io.asm" as io
import "core/effects.asm" as eff
import "core/symmap.asm" as sym
import "core/provenance.asm" as prov
import "core/decode_hook.asm" as dec
import "core/cli_parse.asm" as clip
import "target/linux/memory.asm" as tmem
import "target/linux/breakpoints.asm" as bpt
import "target/linux/xstate.asm" as xst
import "target/linux/ptrace.asm" as ptc

// ---- W^X ELF64 Executable Header ----
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// ---- Entry Point ----
_start:
    // Save argc, argv, envp from Linux initial stack
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    lea r14, [r13 + r12 * 8 + 8]    // envp
    and rsp, -16

    // Initialize subsystems
    lea rdi, [g_ctx]
    mov esi, kapi.TargetCtx.SIZE
    call mem.zero
    mov qword [g_ctx + kapi.TargetCtx.envp], r14

    lea rdi, [g_ledger]
    lea rsi, [g_effects]
    mov edx, kapi.MAX_EFFECTS
    call eff.init
    lea rax, [g_ledger]
    mov qword [g_ctx + kapi.TargetCtx.ledger], rax

    lea rdi, [g_ctx]
    lea rsi, [g_bps]
    call bpt.init

    lea rdi, [g_xlayout]
    call xst.discover_layout
    lea rax, [g_xlayout]
    mov qword [g_ctx + kapi.TargetCtx.xlayout], rax

    call xst.detect_amd_bpext
    mov dword [g_ctx + kapi.TargetCtx.amd_bpext], eax

    lea rdi, [g_threads]
    mov esi, kapi.MAX_THREADS * kapi.ThreadEntry.SIZE
    call mem.zero
    lea rax, [g_threads]
    mov qword [g_ctx + kapi.TargetCtx.threads], rax

    lea rdi, [g_range_fds]
    mov esi, kapi.MAX_RANGE_FDS * kapi.RangeFdEntry.SIZE
    call mem.zero
    lea rax, [g_range_fds]
    mov qword [g_ctx + kapi.TargetCtx.range_fds], rax

    lea rdi, [g_sig_policy]
    mov esi, 64
    call mem.zero
    lea rax, [g_sig_policy]
    mov qword [g_ctx + kapi.TargetCtx.sig_policy], rax

    lea rdi, [g_symtab]
    lea rsi, [g_syms]
    mov edx, kapi.MAX_SYMBOLS
    call sym.init

    lea rdi, [g_provtab]
    lea rsi, [g_provs]
    mov edx, kapi.MAX_PROV_ENTRIES
    call prov.init

    mov dword [g_batch_cnt], 0
    mov dword [g_quit_flag], 0
    mov dword [g_kdbg_loaded], 0
    mov dword [g_kdbg_explicit], 0
    mov dword [g_kdbg_verified], 0
    mov qword [g_load_bias], 0

    // Parse CLI arguments: -g <kdbg>, -m <map>, -l <list>, -x <script>, -ex <cmd>
    mov ebx, 1
.arg_lp:
    cmp rbx, r12
    jae .args_done
    mov r15, qword [r13 + rbx * 8]  // argv[i]
    // Check "-g"
    mov rdi, r15
    lea rsi, [s_opt_g]
    call str.eq
    test rax, rax
    jnz .opt_g
    // Check "-m"
    mov rdi, r15
    lea rsi, [s_opt_m]
    call str.eq
    test rax, rax
    jnz .opt_m
    // Check "-l"
    mov rdi, r15
    lea rsi, [s_opt_l]
    call str.eq
    test rax, rax
    jnz .opt_l
    // Check "-x"
    mov rdi, r15
    lea rsi, [s_opt_x]
    call str.eq
    test rax, rax
    jnz .opt_x
    // Check "-ex"
    mov rdi, r15
    lea rsi, [s_opt_ex]
    call str.eq
    test rax, rax
    jnz .opt_ex
    // Unknown flag
    lea rdi, [s_err_arg]
    call io.write_cstr
    mov rdi, r15
    call io.write_cstr
    call io.write_nl
    mov edi, 2
    call linux.exit

.opt_g:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov rdi, qword [r13 + rbx * 8]
    lea rsi, [g_kdbg_buf]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .err_load_file
    lea rdi, [g_kdbg_view]
    lea rsi, [g_kdbg_buf]
    mov rdx, rax
    call kdbg.parse
    test rax, rax
    jnz .err_kdbg_parse
    mov dword [g_kdbg_loaded], 1
    mov dword [g_kdbg_explicit], 1
    mov dword [g_kdbg_verified], 0
    inc rbx
    jmp .arg_lp

.opt_m:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov rdi, qword [r13 + rbx * 8]
    lea rsi, [g_map_buf]
    mov edx, 262144
    call io.read_file
    test rdx, rdx
    jz .err_load_file
    lea rdi, [g_symtab]
    lea rsi, [g_map_buf]
    mov rdx, rax
    call sym.parse
    inc rbx
    jmp .arg_lp

.opt_l:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov rdi, qword [r13 + rbx * 8]
    lea rsi, [g_list_buf]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .err_load_file
    lea rdi, [g_provtab]
    lea rsi, [g_list_buf]
    mov rdx, rax
    call prov.parse_listing
    inc rbx
    jmp .arg_lp

.opt_x:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov eax, dword [g_batch_cnt]
    cmp eax, 80
    jae .arg_next
    mov rdx, qword [r13 + rbx * 8]
    lea rcx, [g_batch_ops]
    mov byte [rcx + rax], 2
    lea rcx, [g_batch_ptrs]
    mov qword [rcx + rax * 8], rdx
    inc eax
    mov dword [g_batch_cnt], eax
    jmp .arg_next

.opt_ex:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov eax, dword [g_batch_cnt]
    cmp eax, 80
    jae .arg_next
    mov rdx, qword [r13 + rbx * 8]
    lea rcx, [g_batch_ops]
    mov byte [rcx + rax], 1
    lea rcx, [g_batch_ptrs]
    mov qword [rcx + rax * 8], rdx
    inc eax
    mov dword [g_batch_cnt], eax
.arg_next:
    inc rbx
    jmp .arg_lp

.arg_missing:
    lea rdi, [s_err_missing]
    call io.write_cstr
    mov edi, 2
    call linux.exit

.err_load_file:
    lea rdi, [s_err_open]
    call io.write_cstr
    mov rdi, qword [r13 + rbx * 8]
    call io.write_cstr
    call io.write_nl
    mov edi, 1
    call linux.exit

.err_kdbg_parse:
    lea rdi, [s_err_kdbg_bad]
    call io.write_cstr
    mov edi, 1
    call linux.exit

.args_done:
    // If batch commands/scripts were queued, run them in order and exit
    mov eax, dword [g_batch_cnt]
    test eax, eax
    jz .repl_loop

    xor ebx, ebx
.batch_lp:
    cmp ebx, dword [g_batch_cnt]
    jae .exit_ok
    cmp dword [g_quit_flag], 0
    jne .exit_ok
    lea rcx, [g_batch_ops]
    movzx eax, byte [rcx + rbx]
    lea rcx, [g_batch_ptrs]
    mov rdi, qword [rcx + rbx * 8]
    cmp eax, 1
    je .run_ex
    // kind == 2: script file
    call run_script_file
    jmp .batch_next
.run_ex:
    mov r15, rdi
    call str.len
    mov rdi, r15
    mov rsi, rax
    call exec_line
.batch_next:
    inc ebx
    jmp .batch_lp

    // Stdin line-oriented REPL
.repl_loop:
    cmp dword [g_quit_flag], 0
    jne .exit_ok
    lea rdi, [g_line_buf]
    mov esi, 4095
    call read_stdin_line
    test rdx, rdx
    jz .exit_ok
    lea rdi, [g_line_buf]
    mov rsi, rax
    call exec_line
    jmp .repl_loop

.exit_ok:
    xor edi, edi
    call linux.exit

// ---- Helper: read_stdin_line(buf=rdi, cap=rsi) -> (rax=len, rdx=got_line) ----
contract read_stdin_line
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end
read_stdin_line:
    push rbx
    push r12
    push r13
    mov rbx, rdi            // buf
    mov r12, rsi            // cap
    xor r13d, r13d          // pos = 0
.lp:
    cmp r13, r12
    jae .got
    mov edi, sys.STDIN
    lea rsi, [rbx + r13]
    mov edx, 1
    call linux.read
    test rax, rax
    js .eof
    jz .eof
    movzx eax, byte [rbx + r13]
    cmp al, 10
    je .got
    inc r13
    jmp .lp
.eof:
    test r13, r13
    jnz .got
    xor eax, eax
    xor edx, edx
    pop r13
    pop r12
    pop rbx
    ret
.got:
    mov byte [rbx + r13], 0
    mov rax, r13
    mov edx, 1
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: run_script_file(path=rdi) ----
contract run_script_file
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
run_script_file:
    push rbx
    push r12
    push r13
    lea rsi, [g_script_buf]
    mov edx, 65535
    call io.read_file
    test rdx, rdx
    jz .err
    lea r12, [g_script_buf]
    lea r13, [r12 + rax]
.lp:
    cmp r12, r13
    jae .done
    cmp dword [g_quit_flag], 0
    jne .done
    mov rbx, r12
.eol:
    cmp rbx, r13
    jae .got_ln
    cmp byte [rbx], 10
    je .got_ln
    inc rbx
    jmp .eol
.got_ln:
    mov rdi, r12
    mov rsi, rbx
    sub rsi, r12
    call exec_line
    mov r12, rbx
    cmp r12, r13
    jae .done
    inc r12
    jmp .lp
.err:
    lea rdi, [s_err_script]
    call io.write_cstr
.done:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: path_matches_suffix(full_cstr=rdi, query_ptr=rsi, query_len=rdx) -> rax=(1/0) ----
contract path_matches_suffix
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 48
    stack_net 0
end
path_matches_suffix:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // full_cstr
    mov r12, rsi                // query_ptr
    mov r13, rdx                // query_len
    call str.len
    cmp rax, r13
    jb .pms_no
    je .pms_cmp
    // Check char immediately before suffix is '/'
    mov rcx, rax
    sub rcx, r13
    cmp byte [rbx + rcx - 1], '/'
    jne .pms_no
    add rbx, rcx
.pms_cmp:
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str.span_eq
    jmp .pms_out
.pms_no:
    xor eax, eax
.pms_out:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: kdbg_find_file_id(file_ptr=rdi, file_len=rsi) -> (rax=file_id, rdx=ok) ----
contract kdbg_find_file_id
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
kdbg_find_file_id:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    mov r14, qword [g_kdbg_view + kdbg.KdbgView.files_cnt]
    xor ebx, ebx
.kff_lp:
    cmp rbx, r14
    jae .kff_no
    mov rax, qword [g_kdbg_view + kdbg.KdbgView.files_ptr]
    imul rcx, rbx, kdbg.KDBG_FILE_SZ
    mov esi, dword [rax + rcx]  // path_str
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .kff_nx
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call path_matches_suffix
    test rax, rax
    jnz .kff_yes
.kff_nx:
    inc rbx
    jmp .kff_lp
.kff_yes:
    mov rax, rbx
    mov edx, 1
    jmp .kff_out
.kff_no:
    xor eax, eax
    xor edx, edx
.kff_out:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: resolve_file_line(file_ptr=rdi, file_len=rsi, line_num=rdx) -> (rax=va, rdx=ok) ----
contract resolve_file_line
    inputs    rdi, rsi, rdx
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end
resolve_file_line:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi                // file_ptr
    mov r12, rsi                // file_len
    mov r13, rdx                // line_num

    cmp dword [g_kdbg_loaded], 0
    je .rfl_list
    mov rdi, rbx
    mov rsi, r12
    call kdbg_find_file_id
    test rdx, rdx
    jz .rfl_no
    lea rdi, [g_kdbg_view]
    mov rsi, rax                // file_id
    mov rdx, r13                // line
    mov rcx, rsp                // out_u64[1]
    mov r8d, 1
    call kdbg.line_to_addrs
    test rax, rax
    jz .rfl_no
    mov rax, qword [rsp]
    add rax, qword [g_load_bias]
    mov edx, 1
    jmp .rfl_out

.rfl_list:
    // Fallback: scan g_provs for matching file suffix + line_num
    xor ecx, ecx
.rfl_llp:
    cmp ecx, dword [g_provtab + kapi.ProvTable.count]
    jae .rfl_no
    mov rax, qword [g_provtab + kapi.ProvTable.entries]
    imul rdx, rcx, kapi.ProvEntry.SIZE
    add rax, rdx
    mov edx, dword [rax + kapi.ProvEntry.line_num]
    cmp rdx, r13
    jne .rfl_lnx
    // Match file span suffix
    mov r8, qword [rax + kapi.ProvEntry.file_ptr]
    mov r9d, dword [rax + kapi.ProvEntry.file_len]
    cmp r9, r12
    jb .rfl_lnx
    je .rfl_lcmp
    mov r10, r9
    sub r10, r12
    cmp byte [r8 + r10 - 1], '/'
    jne .rfl_lnx
    add r8, r10
.rfl_lcmp:
    push rcx
    push rax
    mov rdi, r8
    mov rsi, r12
    mov rdx, rbx
    mov rcx, r12
    call str.span_eq
    pop r8                      // entry*
    pop rcx
    test rax, rax
    jz .rfl_lnx
    mov rax, qword [r8 + kapi.ProvEntry.addr]
    add rax, qword [g_load_bias]
    mov edx, 1
    jmp .rfl_out
.rfl_lnx:
    inc ecx
    jmp .rfl_llp
.rfl_no:
    xor eax, eax
    xor edx, edx
.rfl_out:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: verify_or_autoload_kdbg(prog_cstr=rdi) ----
// If -g was not explicitly passed, tries to auto-load <prog>.kdbg.
// If any .kdbg is loaded, verifies its SHA-256 image_hash against <prog>.
contract verify_or_autoload_kdbg
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4928
    stack_net 0
end
verify_or_autoload_kdbg:
    push rbx
    sub rsp, 48                 // [rsp+0..31]=sha256 digest
    mov rbx, rdi                // prog_cstr

    cmp dword [g_kdbg_explicit], 0
    jne .chk_hash

    // Auto-load <prog>.kdbg if present
    mov dword [g_kdbg_loaded], 0
    mov dword [g_kdbg_verified], 0
    mov rdi, rbx
    call str.len
    cmp rax, 4000
    jae .done
    push rax
    lea rdi, [g_path_buf]
    mov rsi, rbx
    mov rdx, rax
    call mem.copy
    pop rax
    lea rcx, [g_path_buf]
    mov byte [rcx + rax + 0], '.'
    mov byte [rcx + rax + 1], 'k'
    mov byte [rcx + rax + 2], 'd'
    mov byte [rcx + rax + 3], 'b'
    mov byte [rcx + rax + 4], 'g'
    mov byte [rcx + rax + 5], 0
    mov rdi, rcx
    lea rsi, [g_kdbg_buf]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .done
    lea rdi, [g_kdbg_view]
    lea rsi, [g_kdbg_buf]
    mov rdx, rax
    call kdbg.parse
    test rax, rax
    jnz .done
    mov dword [g_kdbg_loaded], 1

.chk_hash:
    cmp dword [g_kdbg_loaded], 0
    je .done
    mov rdi, rbx
    mov rsi, rsp                // 32-byte digest out
    call io.sha256_file
    test rax, rax
    jz .hash_mismatch
    mov rdi, rsp
    lea rsi, [g_kdbg_buf + kdbg.HDR_IMAGE_HASH]
    mov edx, 32
    call mem.eq
    test rax, rax
    jz .hash_mismatch
    mov dword [g_kdbg_verified], 1
    jmp .done

.hash_mismatch:
    mov dword [g_kdbg_loaded], 0
    mov dword [g_kdbg_verified], 0
    lea rdi, [s_err_kdbg_hash]
    call io.write_cstr
.done:
    add rsp, 48
    pop rbx
    ret

// ---- Helper: print_gp_mask(gp_mask=rdi, flags_bit=rsi) ----
// Prints comma-separated x86-64 GP register names (+ optional "flags"), or "none".
contract print_gp_mask
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
print_gp_mask:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi                // gp_mask
    mov r13, rsi                // flags_bit
    xor r14d, r14d              // printed_any = 0
    xor ebx, ebx                // r = 0..15
.pgm_lp:
    cmp ebx, 16
    jae .pgm_fl
    bt r12, rbx
    jnc .pgm_nx
    test r14d, r14d
    jz .pgm_nc
    lea rdi, [s_comma_sp]
    call io.write_cstr
.pgm_nc:
    mov r14d, 1
    lea rax, [tbl_gp_names]
    mov rdi, qword [rax + rbx * 8]
    call io.write_cstr
.pgm_nx:
    inc ebx
    jmp .pgm_lp
.pgm_fl:
    test r13, r13
    jz .pgm_end
    test r14d, r14d
    jz .pgm_fl_nc
    lea rdi, [s_comma_sp]
    call io.write_cstr
.pgm_fl_nc:
    mov r14d, 1
    lea rdi, [s_flags_word]
    call io.write_cstr
.pgm_end:
    test r14d, r14d
    jnz .pgm_ret
    lea rdi, [s_none_word]
    call io.write_cstr
.pgm_ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: print_file_lines(path_cstr=rdi, target_line=rsi, single_only=rdx) -> rax=ok(1/0) ----
// Reads source file into g_src_buf and prints either single line ("src: ...") or window [line-3..line+3].
contract print_file_lines
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end
print_file_lines:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 // [rsp+0]=lo_line, [rsp+8]=hi_line, [rsp+16]=single_only
    mov r12, rsi                // target_line
    mov qword [rsp + 16], rdx

    lea rsi, [g_src_buf]
    mov edx, 262144
    call io.read_file
    test rdx, rdx
    jz .pfl_fail

    lea r13, [g_src_buf]        // cur
    lea r14, [r13 + rax]        // end
    // Compute [lo_line, hi_line]
    cmp qword [rsp + 16], 0
    jne .pfl_single
    mov rax, r12
    cmp rax, 3
    jbe .pfl_lo1
    sub rax, 3
    jmp .pfl_hi
.pfl_lo1:
    mov eax, 1
.pfl_hi:
    mov qword [rsp + 0], rax
    lea rax, [r12 + 3]
    mov qword [rsp + 8], rax
    jmp .pfl_scan
.pfl_single:
    mov qword [rsp + 0], r12
    mov qword [rsp + 8], r12

.pfl_scan:
    mov r15d, 1                 // cur_line = 1
.pfl_lp:
    cmp r13, r14
    jae .pfl_ok
    cmp r15, qword [rsp + 8]
    ja .pfl_ok
    mov rbx, r13
.pfl_eol:
    cmp rbx, r14
    jae .pfl_got
    cmp byte [rbx], 10
    je .pfl_got
    inc rbx
    jmp .pfl_eol
.pfl_got:
    cmp r15, qword [rsp + 0]
    jb .pfl_next
    // Strip trailing \r
    mov rcx, rbx
    cmp rcx, r13
    jbe .pfl_pr
    cmp byte [rcx - 1], 13
    jne .pfl_pr
    dec rcx
.pfl_pr:
    sub rcx, r13                // line_len
    push rcx
    cmp qword [rsp + 24], 0     // single_only? (shifted +8 by push rcx)
    jne .pfl_pr_s
    cmp r15, r12
    jne .pfl_nomk
    lea rdi, [s_mark_cur]
    jmp .pfl_mk
.pfl_nomk:
    lea rdi, [s_mark_sp]
.pfl_mk:
    call io.write_cstr
    mov rdi, r15
    call io.write_dec64
    lea rdi, [s_bar]
    call io.write_cstr
    jmp .pfl_pr_txt
.pfl_pr_s:
    lea rdi, [s_src_pfx]
    call io.write_cstr
.pfl_pr_txt:
    mov rdi, r13
    pop rsi
    call io.write_str
    call io.write_nl
.pfl_next:
    mov r13, rbx
    cmp r13, r14
    jae .pfl_ok
    inc r13
    inc r15
    jmp .pfl_lp
.pfl_ok:
    mov eax, 1
    jmp .pfl_out
.pfl_fail:
    xor eax, eax
.pfl_out:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: resolve_addr(tok=rdi, len=rsi) -> (rax=va, rdx=ok) ----
// Tries hex/dec -> file:line -> .kdbg symbol -> --map symbol (adds g_load_bias for symbols)
contract resolve_addr
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end
resolve_addr:
    push rbx
    push r12
    sub rsp, 144                // NUL-terminated copy buffer for kdbg.find_sym_by_name
    mov rbx, rdi
    mov r12, rsi

    // 1. Hex/dec literal
    call clip.parse_u64
    test rdx, rdx
    jnz .ok

    // 2. file:line
    mov rdi, rbx
    mov rsi, r12
    call clip.parse_file_line
    test r8, r8
    jz .try_kdbg_sym
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rcx
    call resolve_file_line
    test rdx, rdx
    jnz .ok

.try_kdbg_sym:
    cmp dword [g_kdbg_loaded], 0
    je .try_map_sym
    cmp r12, 127
    jae .try_map_sym
    mov rdi, rsp
    mov rsi, rbx
    mov rdx, r12
    call mem.copy
    mov byte [rsp + r12], 0
    lea rdi, [g_kdbg_view]
    mov rsi, rsp
    call kdbg.find_sym_by_name
    test rax, rax
    jz .try_map_sym
    mov rax, qword [rax + kdbg.SYM_ADDR]
    add rax, qword [g_load_bias]
    mov edx, 1
    jmp .ok

.try_map_sym:
    lea rdi, [g_symtab]
    mov rsi, rbx
    mov rdx, r12
    call sym.find_by_name
    test rdx, rdx
    jz .ok
    add rax, qword [g_load_bias]
.ok:
    add rsp, 144
    pop r12
    pop rbx
    ret

// ---- Helper: print_addr_sym_prov(addr=rdi) ----
// Prints "0x<va>" + optional " (<sym>+0x<off>)" + optional " [<file>:<line>]"
contract print_addr_sym_prov
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
print_addr_sym_prov:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // va
    call io.write_hex64
    mov r13, rbx
    sub r13, qword [g_load_bias] // link_addr

    cmp dword [g_kdbg_loaded], 0
    je .map_sym

    // .kdbg symbol lookup
    lea rdi, [g_kdbg_view]
    xor esi, esi
    mov rdx, r13
    call kdbg.find_sym_by_addr
    test rax, rax
    jz .kdbg_prov
    mov r12, rax                // Symbol*
    mov esi, dword [r12 + kdbg.SYM_QUAL_STR]
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .kdbg_prov
    push rax
    lea rdi, [s_sp_lp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    mov rax, r13
    sub rax, qword [r12 + kdbg.SYM_ADDR]
    test rax, rax
    jz .kdbg_sym_cl
    push rax
    lea rdi, [s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64
.kdbg_sym_cl:
    lea rdi, [s_rp]
    call io.write_cstr

.kdbg_prov:
    lea rdi, [g_kdbg_view]
    xor esi, esi
    mov rdx, r13
    call kdbg.addr_to_range
    test rax, rax
    jz .done
    mov r12, rax                // Range*
    mov eax, dword [r12 + kdbg.RNG_FILE_ID]
    cmp eax, kdbg.KDBG_NONE
    je .done
    cmp rax, qword [g_kdbg_view + kdbg.KdbgView.files_cnt]
    jae .done
    mov ecx, dword [r12 + kdbg.RNG_LINE]
    test ecx, ecx
    jz .done
    imul rax, rax, kdbg.KDBG_FILE_SZ
    add rax, qword [g_kdbg_view + kdbg.KdbgView.files_ptr]
    mov esi, dword [rax]        // path_str
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .done
    push rax
    lea rdi, [s_sp_lb]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r12 + kdbg.RNG_LINE]
    call io.write_dec64
    lea rdi, [s_rb]
    call io.write_cstr
    jmp .done

.map_sym:
    // Fallback: --map symbol lookup
    lea rdi, [g_symtab]
    mov rsi, r13
    call sym.find_by_addr
    test rax, rax
    jz .chk_prov
    mov r12, rax
    push rdx
    lea rdi, [s_sp_lp]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.SymEntry.name_ptr]
    mov esi, dword [r12 + kapi.SymEntry.name_len]
    call io.write_str
    pop rdx
    test rdx, rdx
    jz .sym_close
    push rdx
    lea rdi, [s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64
.sym_close:
    lea rdi, [s_rp]
    call io.write_cstr

.chk_prov:
    lea rdi, [g_provtab]
    mov rsi, r13
    call prov.lookup_addr
    test rdx, rdx
    jz .done
    lea rdi, [g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rdx, rdx
    jz .done
    mov r12, rax
    lea rdi, [s_sp_lb]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r12 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ProvEntry.line_num]
    call io.write_dec64
    lea rdi, [s_rb]
    call io.write_cstr

.done:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: read_mem_clean(addr=rdi, buf=rsi, len=rdx) -> rax=got_bytes ----
// Reads target memory and overlays orig_byte for any active SW breakpoints in range.
contract read_mem_clean
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
read_mem_clean:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // addr
    mov r12, rsi                // buf
    mov rcx, rdx                // len
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, rbx
    mov rdx, r12
    call tmem.read_mem
    test rax, rax
    jle .done
    mov r13, rax                // got
    // Overlay active SW BP orig_bytes
    xor ecx, ecx
    lea r8, [g_bps]
.bp_lp:
    cmp ecx, kapi.MAX_BREAKPOINTS
    jae .bp_done
    imul r9, rcx, kapi.BpEntry.SIZE
    lea r10, [r8 + r9]
    cmp dword [r10 + kapi.BpEntry.kind], kapi.BP_SW
    jne .bp_nx
    cmp byte [r10 + kapi.BpEntry.enabled], 0
    je .bp_nx
    mov r11, qword [r10 + kapi.BpEntry.addr]
    sub r11, rbx
    cmp r11, r13
    jae .bp_nx
    movzx edx, byte [r10 + kapi.BpEntry.orig_byte]
    mov byte [r12 + r11], dl
.bp_nx:
    inc ecx
    jmp .bp_lp
.bp_done:
    mov rax, r13
.done:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: print_insn_at(addr=rdi, marker=rsi) -> rax=insn_len_or_0 ----
// Reads up to 15 clean bytes, decodes with x86_decode, prints "=> 0x<addr>: <insn>" + branch target.
contract print_insn_at
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end
print_insn_at:
    push rbx
    push r12
    push r13
    sub rsp, 224                // [rsp+0..191]=X86Insn(192B), [rsp+192..207]=bytes(16B)
    mov rbx, rdi                // addr
    mov r12, rsi                // marker (1="=> ", 0="   ")

    mov rdi, rbx
    lea rsi, [rsp + 192]
    mov edx, 15
    call read_mem_clean
    test rax, rax
    jle .fail

    lea rdi, [rsp + 192]
    mov rsi, rax
    mov rdx, rbx
    mov rcx, rsp
    call dec.decode_structured

    mov rdi, rsp
    lea rsi, [g_dec_buf]
    mov edx, 255
    call dec.format_insn
    mov r13, rax                // formatted_len

    test r12, r12
    jz .no_mk
    lea rdi, [s_mark_cur]
    jmp .pr_mk
.no_mk:
    lea rdi, [s_mark_sp]
.pr_mk:
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    lea rdi, [s_colon_sp]
    call io.write_cstr
    lea rdi, [g_dec_buf]
    mov rsi, r13
    call io.write_str

    // Branch target annotation if direct target present
    mov eax, dword [rsp + t.X86Insn.prefixes]
    bt eax, 12                  // PFX_HAS_TARGET = 0x1000 (bit 12)
    jnc .no_tgt
    lea rdi, [s_branch_arrow]
    call io.write_cstr
    mov rdi, qword [rsp + t.X86Insn.branch_target]
    call print_addr_sym_prov
.no_tgt:
    call io.write_nl

    xor eax, eax
    cmp byte [rsp + t.X86Insn.status], t.X86_OK
    jne .out
    movzx eax, byte [rsp + t.X86Insn.length]
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 224
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: run_to_temp_bp(addr=rdi) ----
// Plants a temporary SW BP at addr (if none exists), continues, and removes the temp BP.
contract run_to_temp_bp
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1408
    stack_net 0
end
run_to_temp_bp:
    push rbx
    push r12
    mov rbx, rdi                // target addr
    xor r12d, r12d              // temp_bp_id = 0

    // Check if an owned SW BP already exists at target addr
    lea rdi, [g_ctx]
    mov rsi, rbx
    call bpt.find_sw_by_addr
    test rax, rax
    jnz .do_cont

    lea rdi, [g_ctx]
    mov rsi, rbx
    call bpt.add_sw
    test rdx, rdx
    jz .err
    mov r12, rax                // temp_bp_id
.do_cont:
    lea rdi, [g_ctx]
    call ptc.cont
    // Clean up temp BP if target is still stopped
    test r12, r12
    jz .done
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .done
    // If we stopped at our temp BP, convert stop_reason to STOP_STEP
    mov eax, dword [g_ctx + kapi.TargetCtx.stopped_sw_bp]
    cmp eax, r12d
    jne .del_only
    mov dword [g_ctx + kapi.TargetCtx.stop_reason], kapi.STOP_STEP
.del_only:
    lea rdi, [g_ctx]
    mov rsi, r12
    call bpt.delete_bp
    jmp .done
.err:
    lea rdi, [s_err_bp]
    call io.write_cstr
.done:
    pop r12
    pop rbx
    ret

// ---- Helper: parse_gp_reg(ptr=rdi, len=rsi) -> (rax=reg_idx_0_15, rdx=ok) ----
contract parse_gp_reg
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
parse_gp_reg:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
.pgr_lp:
    cmp ebx, 16
    jae .pgr_no
    lea rax, [tbl_gp_names]
    mov rdx, qword [rax + rbx * 8]
    mov rdi, r12
    mov rsi, r13
    call tok_is
    test rax, rax
    jnz .pgr_yes
    inc ebx
    jmp .pgr_lp
.pgr_yes:
    mov eax, ebx
    mov edx, 1
    pop r13
    pop r12
    pop rbx
    ret
.pgr_no:
    xor eax, eax
    xor edx, edx
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: parse_cond_clause(cur=rdi, end=rsi, bp_entry=rdx) -> rax=(0=none, 1=ok, -1=err) ----
// Parses optional "if <reg> <op> <imm>" and populates bp_entry->cond_*
contract parse_cond_clause
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
parse_cond_clause:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // cur
    mov r12, rsi                // end
    mov r13, rdx                // bp_entry

    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_none
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [c_if]
    call tok_is
    test rax, rax
    jz .pcc_err

    // <reg>
    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_err
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call parse_gp_reg
    test rdx, rdx
    jz .pcc_err
    mov r14, rax                // reg_idx

    // <op>: ==, !=, <, <=, >, >=
    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_err
    mov rbx, rcx
    xor r15d, r15d
    cmp rdx, 1
    je .pcc_op1
    cmp rdx, 2
    jne .pcc_err
    movzx ecx, byte [rax]
    movzx r8d, byte [rax + 1]
    cmp r8b, '='
    jne .pcc_err
    cmp cl, '='
    je .pcc_eq
    cmp cl, '!'
    je .pcc_ne
    cmp cl, '<'
    je .pcc_le
    cmp cl, '>'
    je .pcc_ge
    jmp .pcc_err
.pcc_op1:
    movzx ecx, byte [rax]
    cmp cl, '<'
    je .pcc_lt
    cmp cl, '>'
    je .pcc_gt
    jmp .pcc_err
.pcc_eq:
    mov r15d, kapi.COND_OP_EQ
    jmp .pcc_imm
.pcc_ne:
    mov r15d, kapi.COND_OP_NE
    jmp .pcc_imm
.pcc_lt:
    mov r15d, kapi.COND_OP_LT
    jmp .pcc_imm
.pcc_le:
    mov r15d, kapi.COND_OP_LE
    jmp .pcc_imm
.pcc_gt:
    mov r15d, kapi.COND_OP_GT
    jmp .pcc_imm
.pcc_ge:
    mov r15d, kapi.COND_OP_GE

.pcc_imm:
    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_err
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .pcc_err

    mov byte [r13 + kapi.BpEntry.cond_kind], kapi.COND_REG_CMP
    mov byte [r13 + kapi.BpEntry.cond_reg], r14b
    mov byte [r13 + kapi.BpEntry.cond_op], r15b
    mov qword [r13 + kapi.BpEntry.cond_imm], rax
    mov eax, 1
    jmp .pcc_out
.pcc_none:
    xor eax, eax
    jmp .pcc_out
.pcc_err:
    mov rax, -1
.pcc_out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: parse_sig_num(ptr=rdi, len=rsi) -> (rax=sig_1_63, rdx=ok) ----
contract parse_sig_num
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
parse_sig_num:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call clip.parse_u64
    test rdx, rdx
    jz .psn_name
    test rax, rax
    jz .psn_no
    cmp rax, 64
    jae .psn_no
    mov edx, 1
    jmp .psn_out
.psn_name:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_int]
    call tok_is
    test rax, rax
    jnz .psn_2
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_trap]
    call tok_is
    test rax, rax
    jnz .psn_5
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_usr1]
    call tok_is
    test rax, rax
    jnz .psn_10
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_segv]
    call tok_is
    test rax, rax
    jnz .psn_11
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_usr2]
    call tok_is
    test rax, rax
    jnz .psn_12
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_alrm]
    call tok_is
    test rax, rax
    jnz .psn_14
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_term]
    call tok_is
    test rax, rax
    jnz .psn_15
.psn_no:
    xor eax, eax
    xor edx, edx
    jmp .psn_out
.psn_2:
    mov eax, 2
    mov edx, 1
    jmp .psn_out
.psn_5:
    mov eax, 5
    mov edx, 1
    jmp .psn_out
.psn_10:
    mov eax, 10
    mov edx, 1
    jmp .psn_out
.psn_11:
    mov eax, 11
    mov edx, 1
    jmp .psn_out
.psn_12:
    mov eax, 12
    mov edx, 1
    jmp .psn_out
.psn_14:
    mov eax, 14
    mov edx, 1
    jmp .psn_out
.psn_15:
    mov eax, 15
    mov edx, 1
.psn_out:
    pop r12
    pop rbx
    ret

// ---- Helper: print_stop_status() ----
contract print_stop_status
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4608
    stack_net 0
end
print_stop_status:
    mov eax, dword [g_ctx + kapi.TargetCtx.stop_reason]
    cmp eax, kapi.STOP_EXITED
    je .exited
    cmp eax, kapi.STOP_KILLED
    je .killed
    cmp eax, kapi.STOP_SW_BP
    je .sw_bp
    cmp eax, kapi.STOP_HW_BP
    je .hw_bp
    cmp eax, kapi.STOP_WATCH
    je .watch
    cmp eax, kapi.STOP_STEP
    je .step
    cmp eax, kapi.STOP_APP_TRAP
    je .app_trap
    cmp eax, kapi.STOP_SIGNAL
    je .sig
    cmp eax, kapi.STOP_CLONE_REFUSED
    je .clone
    cmp eax, kapi.STOP_EXEC
    je .ev_exec
    // Generic stop / interrupt
    lea rdi, [s_stopped_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.exited:
    lea rdi, [s_exited]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stop_sig]
    call io.write_dec64
    call io.write_nl
    ret

.killed:
    lea rdi, [s_killed]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stop_sig]
    call io.write_dec64
    call io.write_nl
    ret

.sw_bp:
    lea rdi, [s_hit_bp]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stopped_sw_bp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.hw_bp:
    lea rdi, [s_hit_hbp]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stopped_hw_bp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.watch:
    lea rdi, [s_hit_watch]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stopped_hw_bp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.step:
    lea rdi, [s_step_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.app_trap:
    lea rdi, [s_app_trap]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.sig:
    lea rdi, [s_sig_stop]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stop_sig]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.ev_exec:
    // Recompute load bias for the new image after exec
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov esi, 0x400000
    call io.compute_load_bias
    mov qword [g_load_bias], rax
    lea rdi, [s_exec_stop]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    lea rdi, [s_exec_inv]
    call io.write_cstr
    jmp .show_insn

.clone:
    lea rdi, [s_clone_refuse]
    call io.write_cstr
    ret

.show_insn:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .si_ret
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call print_insn_at
.si_ret:
    ret

// ---- Helper: tok_is(tok_ptr=rdi, tok_len=rsi, lit_cstr=rdx) -> rax=(1/0) ----
contract tok_is
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 32
    stack_net 0
end
tok_is:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, r13
    call str.len
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, rax
    call str.span_eq
    pop r13
    pop r12
    pop rbx
    ret

// ---- Command Dispatcher: exec_line(ptr=rdi, len=rsi) ----
contract exec_line
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6144
    stack_net 0
end
exec_line:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 768                // [rsp+0..63]=locals, [rsp+64..287]=UserRegsX64(216B), [rsp+288..479]=X86Insn(192B), [rsp+480..511]=scratch, [rsp+512..735]=exit_regs(216B)
    mov r12, rdi                // line_start
    lea r13, [rdi + rsi]        // line_end

    // Get command token
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .done
    mov r14, rax                // cmd_ptr
    mov r15, rdx                // cmd_len
    mov rbx, rcx                // rest_ptr

    // Ignore '#' comments
    cmp byte [r14], '#'
    je .done

    // Check x/... prefix first
    cmp r15, 3
    jb .not_x
    cmp byte [r14], 'x'
    jne .not_x
    cmp byte [r14 + 1], '/'
    je .cmd_x
.not_x:

    // quit / q
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_quit]
    call tok_is
    test rax, rax
    jnz .cmd_quit
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_q]
    call tok_is
    test rax, rax
    jnz .cmd_quit

    // run / r
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_run]
    call tok_is
    test rax, rax
    jnz .cmd_run
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_r]
    call tok_is
    test rax, rax
    jnz .cmd_run

    // attach
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_attach]
    call tok_is
    test rax, rax
    jnz .cmd_attach

    // detach
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_detach]
    call tok_is
    test rax, rax
    jnz .cmd_detach

    // kill
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_kill]
    call tok_is
    test rax, rax
    jnz .cmd_kill

    // break / b
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_break]
    call tok_is
    test rax, rax
    jnz .cmd_break
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_b]
    call tok_is
    test rax, rax
    jnz .cmd_break

    // hbreak / hb
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_hbreak]
    call tok_is
    test rax, rax
    jnz .cmd_hbreak
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_hb]
    call tok_is
    test rax, rax
    jnz .cmd_hbreak

    // delete / d / bd
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_delete]
    call tok_is
    test rax, rax
    jnz .cmd_delete
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_d]
    call tok_is
    test rax, rax
    jnz .cmd_delete
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_bd]
    call tok_is
    test rax, rax
    jnz .cmd_delete

    // info (info break) / bl
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_info]
    call tok_is
    test rax, rax
    jnz .cmd_info
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_bl]
    call tok_is
    test rax, rax
    jnz .cmd_info_break

    // continue / c
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_continue]
    call tok_is
    test rax, rax
    jnz .cmd_cont
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_c]
    call tok_is
    test rax, rax
    jnz .cmd_cont

    // si
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_si]
    call tok_is
    test rax, rax
    jnz .cmd_si

    // ni
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_ni]
    call tok_is
    test rax, rax
    jnz .cmd_ni

    // finish / fin
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_finish]
    call tok_is
    test rax, rax
    jnz .cmd_finish
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_fin]
    call tok_is
    test rax, rax
    jnz .cmd_finish

    // until
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_until]
    call tok_is
    test rax, rax
    jnz .cmd_until

    // regs
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_regs]
    call tok_is
    test rax, rax
    jnz .cmd_regs

    // xregs
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_xregs]
    call tok_is
    test rax, rax
    jnz .cmd_xregs

    // maps
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_maps]
    call tok_is
    test rax, rax
    jnz .cmd_maps

    // caps
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_caps]
    call tok_is
    test rax, rax
    jnz .cmd_caps

    // effects
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_effects]
    call tok_is
    test rax, rax
    jnz .cmd_effects

    // sym
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_sym]
    call tok_is
    test rax, rax
    jnz .cmd_sym

    // where
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_where]
    call tok_is
    test rax, rax
    jnz .cmd_where

    // list / src
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_list]
    call tok_is
    test rax, rax
    jnz .cmd_list
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_src]
    call tok_is
    test rax, rax
    jnz .cmd_list

    // disas / u (disassemble via native x86 decoder)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_disas]
    call tok_is
    test rax, rax
    jnz .cmd_disas
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_u]
    call tok_is
    test rax, rax
    jnz .cmd_disas

    // contract (contract check <sym>)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_contract]
    call tok_is
    test rax, rax
    jnz .cmd_contract

    // watch / rwatch / awatch
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_watch]
    call tok_is
    test rax, rax
    jnz .cmd_watch
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_rwatch]
    call tok_is
    test rax, rax
    jnz .cmd_rwatch
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_awatch]
    call tok_is
    test rax, rax
    jnz .cmd_awatch

    // thread
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_thread]
    call tok_is
    test rax, rax
    jnz .cmd_thread

    // handle
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_handle]
    call tok_is
    test rax, rax
    jnz .cmd_handle

    // help
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_help]
    call tok_is
    test rax, rax
    jnz .cmd_help

    // Unknown command
    lea rdi, [s_err_cmd]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    call io.write_nl
    jmp .done

.cmd_quit:
    mov dword [g_quit_flag], 1
    jmp .done

.cmd_run:
    // If target active, kill first
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .run_parse
    lea rdi, [g_ctx]
    call ptc.kill_target
.run_parse:
    // Copy tokens into g_run_strbuf and build g_run_argv[]
    lea r8, [g_run_strbuf]
    lea r9, [g_run_argv]
    xor r10d, r10d              // argc = 0
    mov qword [rsp + 0], r8     // cur_dst
    mov qword [rsp + 8], r10    // argc
.run_tok_lp:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .run_tok_done
    mov rbx, rcx                // next_cur
    mov r10, qword [rsp + 8]
    cmp r10, 30
    jae .run_tok_done
    mov r8, qword [rsp + 0]
    lea r9, [g_run_argv]
    mov qword [r9 + r10 * 8], r8
    // Copy token bytes
    mov rdi, r8
    mov rsi, rax
    push rdx
    call mem.copy
    pop rdx
    mov r8, qword [rsp + 0]
    add r8, rdx
    mov byte [r8], 0
    inc r8
    mov qword [rsp + 0], r8
    inc qword [rsp + 8]
    jmp .run_tok_lp
.run_tok_done:
    mov r10, qword [rsp + 8]
    test r10, r10
    jz .err_usage
    lea r9, [g_run_argv]
    mov qword [r9 + r10 * 8], 0
    // Auto-load / verify .kdbg image_hash against executable
    mov rdi, qword [g_run_argv]
    call verify_or_autoload_kdbg
    // Reset breakpoints for new target
    lea rdi, [g_ctx]
    lea rsi, [g_bps]
    call bpt.init
    // Launch!
    lea rdi, [g_ctx]
    mov rsi, qword [g_run_argv]
    lea rdx, [g_run_argv]
    call ptc.launch
    test rax, rax
    js .run_fail
    // Compute ASLR/PIE load bias from /proc/<pid>/maps
    mov esi, 0x400000
    cmp dword [g_kdbg_loaded], 0
    je .run_bias
    mov rsi, qword [g_kdbg_view + kdbg.KdbgView.image_org]
.run_bias:
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.compute_load_bias
    mov qword [g_load_bias], rax
    lea rdi, [s_launched]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call print_insn_at
    jmp .done
.run_fail:
    neg rax
    push rax
    lea rdi, [s_err_run]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done

.cmd_attach:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    push rax
    lea rdi, [g_ctx]
    lea rsi, [g_bps]
    call bpt.init
    pop rsi
    lea rdi, [g_ctx]
    call ptc.attach
    test rax, rax
    js .attach_fail
    lea rdi, [s_attached]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call print_insn_at
    jmp .done
.attach_fail:
    neg rax
    push rax
    lea rdi, [s_err_attach]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done

.cmd_detach:
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    lea rdi, [g_ctx]
    call ptc.detach
    lea rdi, [s_detached]
    call io.write_cstr
    jmp .done

.cmd_kill:
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    lea rdi, [g_ctx]
    call ptc.kill_target
    lea rdi, [s_killed_ok]
    call io.write_cstr
    jmp .done

.cmd_break:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 0], rax
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.add_sw
    test rdx, rdx
    jz .err_bp
    mov qword [rsp + 8], rax    // bp_id
    // Check optional "if <reg> <op> <imm>" condition
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.find_by_id
    test rax, rax
    jz .br_pr
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rax
    call parse_cond_clause
    test rax, rax
    jns .br_pr
    // Bad condition syntax -> delete newly added BP and report usage error
    lea rdi, [g_ctx]
    mov rsi, qword [rsp + 8]
    call bpt.delete_bp
    jmp .err_usage
.br_pr:
    lea rdi, [s_bp_set]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call print_addr_sym_prov
    call io.write_nl
    jmp .done

.cmd_hbreak:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 0], rax
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.add_hw
    test rdx, rdx
    jz .err_hbp
    mov qword [rsp + 8], rax    // bp_id
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.find_by_id
    test rax, rax
    jz .hbr_pr
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rax
    call parse_cond_clause
    test rax, rax
    jns .hbr_pr
    lea rdi, [g_ctx]
    mov rsi, qword [rsp + 8]
    call bpt.delete_bp
    jmp .err_usage
.hbr_pr:
    lea rdi, [s_hbp_set]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call print_addr_sym_prov
    call io.write_nl
    jmp .done

.cmd_delete:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    mov qword [rsp + 0], rax
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.delete_bp
    test rax, rax
    jz .err_del
    lea rdi, [s_bp_del]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call io.write_dec64
    call io.write_nl
    jmp .done

.cmd_info:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .cmd_info_break
    mov rbx, rcx
    mov r14, rax
    mov r15, rdx
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_break]
    call tok_is
    test rax, rax
    jnz .cmd_info_break
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_contract]
    call tok_is
    test rax, rax
    jnz .cmd_info_contract
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_threads]
    call tok_is
    test rax, rax
    jnz .cmd_info_threads
    jmp .err_usage

.cmd_info_threads:
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    xor ebx, ebx                // idx 0..MAX_THREADS-1
    xor r14d, r14d              // 1-based display number
.it_lp:
    cmp ebx, kapi.MAX_THREADS
    jae .done
    lea r15, [g_threads]
    imul rax, rbx, kapi.ThreadEntry.SIZE
    add r15, rax
    cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_FREE
    je .it_nx
    inc r14d
    mov eax, dword [r15 + kapi.ThreadEntry.tid]
    cmp eax, dword [g_ctx + kapi.TargetCtx.pid]
    jne .it_nocur
    lea rdi, [s_thr_cur]
    jmp .it_pmk
.it_nocur:
    lea rdi, [s_thr_sp]
.it_pmk:
    call io.write_cstr
    mov edi, r14d
    call io.write_dec64
    lea rdi, [s_thr_tid]
    call io.write_cstr
    mov edi, dword [r15 + kapi.ThreadEntry.tid]
    call io.write_dec64
    lea rdi, [s_thr_rip]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ThreadEntry.last_rip]
    call print_addr_sym_prov
    call io.write_nl
.it_nx:
    inc ebx
    jmp .it_lp

.cmd_info_contract:
    cmp dword [g_kdbg_loaded], 0
    je .err_nokdbg
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    cmp rdx, 127
    jae .err_usage
    mov r14, rax
    mov r15, rdx
    lea rdi, [g_dec_buf]
    mov rsi, r14
    mov rdx, r15
    call mem.copy
    lea r8, [g_dec_buf]
    mov byte [r8 + r15], 0
    lea rdi, [g_kdbg_view]
    mov rsi, r8
    call kdbg.contract_by_name
    test rax, rax
    jz .err_nocontract
    mov rbx, rax                // Contract*
    lea rdi, [s_ct_hdr]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    lea rdi, [s_colon_nl]
    call io.write_cstr
    // inputs
    lea rdi, [s_ct_in]
    call io.write_cstr
    mov rdi, qword [rbx + kdbg.CT_IN_GP]
    xor esi, esi
    call print_gp_mask
    call io.write_nl
    // outputs
    lea rdi, [s_ct_out]
    call io.write_cstr
    mov rdi, qword [rbx + kdbg.CT_OUT_GP]
    xor esi, esi
    call print_gp_mask
    call io.write_nl
    // clobbers
    lea rdi, [s_ct_clob]
    call io.write_cstr
    mov rdi, qword [rbx + kdbg.CT_CLOB_GP]
    mov esi, dword [rbx + kdbg.CT_FLAGS]
    and esi, 1                  // bit 0 = CLOB_FLAGS
    call print_gp_mask
    call io.write_nl
    // stack_max
    lea rdi, [s_ct_smax]
    call io.write_cstr
    mov eax, dword [rbx + kdbg.CT_FLAGS]
    bt eax, 1                   // HAS_STACK_MAX
    jnc .ic_smax_unspec
    mov rdi, qword [rbx + kdbg.CT_STACK_MAX]
    call io.write_i64
    call io.write_nl
    jmp .ic_snet
.ic_smax_unspec:
    lea rdi, [s_unspec_nl]
    call io.write_cstr
.ic_snet:
    // stack_net
    lea rdi, [s_ct_snet]
    call io.write_cstr
    mov eax, dword [rbx + kdbg.CT_FLAGS]
    bt eax, 2                   // HAS_STACK_NET
    jnc .ic_snet_unspec
    mov rdi, qword [rbx + kdbg.CT_STACK_NET]
    call io.write_i64
    call io.write_nl
    jmp .done
.ic_snet_unspec:
    lea rdi, [s_unspec_nl]
    call io.write_cstr
    jmp .done

.cmd_info_break:
    xor ebx, ebx                // idx
    xor r14d, r14d              // count printed
.ib_lp:
    cmp ebx, kapi.MAX_BREAKPOINTS
    jae .ib_done
    lea r15, [g_bps]
    imul rdx, rbx, kapi.BpEntry.SIZE
    add r15, rdx
    mov eax, dword [r15 + kapi.BpEntry.kind]
    test eax, eax
    jz .ib_next
    inc r14d
    lea rdi, [s_hash]
    call io.write_cstr
    mov edi, dword [r15 + kapi.BpEntry.id]
    call io.write_dec64
    mov eax, dword [r15 + kapi.BpEntry.kind]
    cmp eax, kapi.BP_SW
    je .ib_sw
    cmp eax, kapi.BP_HW_EXEC
    je .ib_hw
    cmp eax, kapi.BP_PERF_RANGE
    je .ib_range
    // DR0-3 watchpoint
    lea rdi, [s_ib_watch]
    call io.write_cstr
    movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.watch_len]
    call io.write_dec64
    jmp .ib_hits
.ib_range:
    lea rdi, [s_ib_range]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.watch_len]
    call io.write_dec64
    jmp .ib_hits
.ib_sw:
    lea rdi, [s_ib_sw]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
    lea rdi, [s_ib_orig]
    call io.write_cstr
    movzx edi, byte [r15 + kapi.BpEntry.orig_byte]
    call io.write_hex8
    jmp .ib_hits
.ib_hw:
    lea rdi, [s_ib_hw]
    call io.write_cstr
    movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
.ib_hits:
    lea rdi, [s_ib_hits]
    call io.write_cstr
    mov edi, dword [r15 + kapi.BpEntry.hits]
    call io.write_dec64
    call io.write_nl
.ib_next:
    inc ebx
    jmp .ib_lp
.ib_done:
    test r14d, r14d
    jnz .done
    lea rdi, [s_no_bps]
    call io.write_cstr
    jmp .done

.cmd_cont:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    lea rdi, [g_ctx]
    call ptc.cont
    call print_stop_status
    jmp .done

.cmd_si:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov qword [rsp + 0], 1      // default count = 1
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .si_lp
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    test rax, rax
    jz .done
    mov qword [rsp + 0], rax
.si_lp:
    lea rdi, [g_ctx]
    call ptc.step_one
    dec qword [rsp + 0]
    jz .si_done
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    je .si_lp
.si_done:
    call print_stop_status
    jmp .done

.cmd_ni:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 15
    call read_mem_clean
    test rax, rax
    jle .ni_step
    lea rdi, [rsp + 480]
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rsp + 288]        // X86Insn
    call dec.decode_structured
    test eax, eax
    jnz .ni_step
    cmp byte [rsp + 288 + t.X86Insn.cf_class], t.CF_CALL
    jne .ni_step
    // Step over CALL via temp SW BP at rip + insn.length
    movzx eax, byte [rsp + 288 + t.X86Insn.length]
    lea rdi, [r14 + rax]
    call run_to_temp_bp
    call print_stop_status
    jmp .done
.ni_step:
    lea rdi, [g_ctx]
    call ptc.step_one
    call print_stop_status
    jmp .done

.cmd_until:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov rdi, rax
    call run_to_temp_bp
    call print_stop_status
    jmp .done

.cmd_finish:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 64]         // UserRegsX64
    call ptc.get_regs
    test rax, rax
    js .fin_unknown
    mov r14, qword [rsp + 64 + pt.UserRegsX64.rip]
    // Decode current instruction to check if at RET
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 15
    call read_mem_clean
    test rax, rax
    jle .fin_chk_sym
    lea rdi, [rsp + 480]
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rsp + 288]
    call dec.decode_structured
    test eax, eax
    jnz .fin_chk_sym
    cmp byte [rsp + 288 + t.X86Insn.cf_class], t.CF_RET
    je .fin_from_rsp
.fin_chk_sym:
    // Check if at exact symbol entry (offset == 0) via .kdbg or --map
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_kdbg_loaded], 0
    je .fin_map_sym
    lea rdi, [g_kdbg_view]
    xor esi, esi
    mov rdx, r15
    call kdbg.find_sym_by_addr
    test rax, rax
    jz .fin_map_sym
    mov rcx, qword [rax + kdbg.SYM_ADDR]
    cmp rcx, r15
    je .fin_from_rsp
    add rcx, qword [g_load_bias]
    mov rdi, rcx
    jmp .fin_chk_prol
.fin_map_sym:
    lea rdi, [g_symtab]
    mov rsi, r15
    call sym.find_by_addr
    test rax, rax
    jz .fin_unknown
    test rdx, rdx
    jz .fin_from_rsp
    mov rdi, qword [rax + kapi.SymEntry.addr]
    add rdi, qword [g_load_bias]
.fin_chk_prol:
    // Check if prologue starts with push rbp (0x55)
    lea rsi, [rsp + 480]
    mov edx, 1
    call read_mem_clean
    cmp rax, 1
    jne .fin_unknown
    cmp byte [rsp + 480], 0x55
    jne .fin_unknown
    // Validate rbp >= rsp, rbp - rsp < 65536, 8-byte aligned
    mov rax, qword [rsp + 64 + pt.UserRegsX64.rbp]
    mov rcx, qword [rsp + 64 + pt.UserRegsX64.rsp]
    test al, 7
    jnz .fin_unknown
    cmp rax, rcx
    jb .fin_unknown
    mov rdx, rax
    sub rdx, rcx
    cmp rdx, 65536
    jae .fin_unknown
    lea rsi, [rax + 8]          // &saved_rip at [rbp+8]
    jmp .fin_read_ret
.fin_from_rsp:
    mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
.fin_read_ret:
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rdx, [rsp + 480]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .fin_unreadable
    mov r15, qword [rsp + 480]  // return address
    // Verify return address is readable
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, r15
    lea rdx, [rsp + 488]
    mov ecx, 1
    call tmem.read_mem
    cmp rax, 1
    jne .fin_unreadable
    mov rdi, r15
    call run_to_temp_bp
    call print_stop_status
    jmp .done
.fin_unknown:
    lea rdi, [s_fin_unknown]
    call io.write_cstr
    jmp .done
.fin_unreadable:
    lea rdi, [s_fin_unread]
    call io.write_cstr
    jmp .done

.cmd_regs:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call ptc.print_regs
    jmp .done

.cmd_xregs:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [g_xstate_buf]
    mov edx, 4096
    call xst.fetch_xstate
    test rax, rax
    js .err_xregs
    lea rdi, [g_xlayout]
    lea rsi, [g_xstate_buf]
    mov rdx, rax
    call xst.print_xstate
    jmp .done
.err_xregs:
    lea rdi, [s_err_xregs]
    call io.write_cstr
    jmp .done

.cmd_x:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    // Parse x/<n>[bhwg][x]
    lea rdi, [r14 + 2]
    lea rsi, [r15 - 2]
    call clip.parse_x_spec
    test rcx, rcx
    jz .err_usage
    mov qword [rsp + 0], rax    // count
    mov qword [rsp + 8], rdx    // elem_size
    // Parse address/sym
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 16], rax   // target_addr
    // req_bytes = count * elem_size (clamp to 4096)
    mov rcx, qword [rsp + 0]
    imul rcx, qword [rsp + 8]
    cmp rcx, 4096
    jbe .x_req_ok
    mov ecx, 4096
.x_req_ok:
    mov qword [rsp + 24], rcx   // req_bytes
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, qword [rsp + 16]
    lea rdx, [g_mem_buf]
    call tmem.read_mem
    test rax, rax
    js .x_fault
    mov qword [rsp + 32], rax   // got_bytes
    // Print header: "0x<addr>:"
    mov rdi, qword [rsp + 16]
    call io.write_hex64
    lea rdi, [s_colon_sp]
    call io.write_cstr
    // Print elements up to got_bytes / elem_size
    xor r14d, r14d              // byte offset
    mov r15, qword [rsp + 8]    // elem_size
.x_pr_lp:
    lea rax, [r14 + r15]
    cmp rax, qword [rsp + 32]
    ja .x_pr_end
    test r14, r14
    jz .x_no_sp
    lea rdi, [s_sp]
    call io.write_cstr
.x_no_sp:
    lea r8, [g_mem_buf]
    cmp r15, 1
    je .x_b1
    cmp r15, 2
    je .x_b2
    cmp r15, 4
    je .x_b4
    // 8 bytes
    mov rdi, qword [r8 + r14]
    call io.write_hex64
    jmp .x_next
.x_b4:
    lea rdi, [s_0x]
    call io.write_cstr
    lea r8, [g_mem_buf]
    mov edi, dword [r8 + r14]
    call io.write_hex32
    jmp .x_next
.x_b2:
    lea rdi, [s_0x]
    call io.write_cstr
    lea r8, [g_mem_buf]
    movzx edi, byte [r8 + r14 + 1]
    call io.write_hex8
    lea r8, [g_mem_buf]
    movzx edi, byte [r8 + r14]
    call io.write_hex8
    jmp .x_next
.x_b1:
    movzx edi, byte [r8 + r14]
    call io.write_hex8
.x_next:
    add r14, r15
    jmp .x_pr_lp
.x_pr_end:
    call io.write_nl
    // Partial-read reporting!
    mov rax, qword [rsp + 32]
    cmp rax, qword [rsp + 24]
    jae .done
    lea rdi, [s_partial_1]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_dec64
    lea rdi, [s_slash]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [s_partial_2]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    add rdi, qword [rsp + 32]
    call io.write_hex64
    call io.write_nl
    jmp .done
.x_fault:
    lea rdi, [s_err_mem]
    call io.write_cstr
    jmp .done

.cmd_maps:
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.dump_proc_maps
    test rax, rax
    jns .done
    lea rdi, [s_err_maps]
    call io.write_cstr
    jmp .done

.cmd_caps:
    lea rdi, [s_caps_hdr]
    call io.write_cstr
    lea rdi, [s_caps_xcr0]
    call io.write_cstr
    mov rdi, qword [g_xlayout + kapi.XstateLayout.xcr0_enabled]
    call io.write_hex64
    lea rdi, [s_caps_xsz]
    call io.write_cstr
    mov edi, dword [g_xlayout + kapi.XstateLayout.std_size]
    call io.write_dec64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    lea rdi, [s_caps_tail]
    call io.write_cstr
    cmp dword [g_ctx + kapi.TargetCtx.amd_bpext], 0
    je .caps_nobpext
    lea rdi, [s_caps_bpext_yes]
    jmp .caps_pr_bpext
.caps_nobpext:
    lea rdi, [s_caps_bpext_no]
.caps_pr_bpext:
    call io.write_cstr
    jmp .done

.cmd_effects:
    mov eax, dword [g_ledger + kapi.EffectLedger.count]
    test eax, eax
    jz .eff_empty
    xor ebx, ebx
.eff_lp:
    cmp ebx, dword [g_ledger + kapi.EffectLedger.count]
    jae .done
    lea rdi, [g_ledger]
    mov esi, ebx
    call eff.get
    test rdx, rdx
    jz .done
    mov r15, rax
    lea rdi, [s_hash]
    call io.write_cstr
    mov edi, dword [r15 + kapi.EffectEntry.seq]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr
    mov eax, dword [r15 + kapi.EffectEntry.kind]
    cmp eax, kapi.EFFECT_SW_BP_SET
    je .ek_sw_set
    cmp eax, kapi.EFFECT_SW_BP_RESTORE
    je .ek_sw_res
    cmp eax, kapi.EFFECT_HW_BP_SET
    je .ek_hw_set
    cmp eax, kapi.EFFECT_HW_BP_CLEAR
    je .ek_hw_clr
    cmp eax, kapi.EFFECT_WATCH_SET
    je .ek_w_set
    cmp eax, kapi.EFFECT_WATCH_CLEAR
    je .ek_w_clr
    lea rdi, [s_ek_rip]
    jmp .ek_pr
.ek_w_set:
    lea rdi, [s_ek_w_set]
    jmp .ek_pr
.ek_w_clr:
    lea rdi, [s_ek_w_clr]
    jmp .ek_pr
.ek_sw_set:
    lea rdi, [s_ek_sw_set]
    jmp .ek_pr
.ek_sw_res:
    lea rdi, [s_ek_sw_res]
    jmp .ek_pr
.ek_hw_set:
    lea rdi, [s_ek_hw_set]
    jmp .ek_pr
.ek_hw_clr:
    lea rdi, [s_ek_hw_clr]
.ek_pr:
    call io.write_cstr
    lea rdi, [s_ef_addr]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.EffectEntry.addr]
    call io.write_hex64
    lea rdi, [s_ef_old]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.EffectEntry.old_val]
    call io.write_hex64
    lea rdi, [s_ef_new]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.EffectEntry.new_val]
    call io.write_hex64
    call io.write_nl
    inc ebx
    jmp .eff_lp
.eff_empty:
    lea rdi, [s_eff_none]
    call io.write_cstr
    jmp .done

.cmd_sym:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .sym_list_all
    mov r14, rax
    mov r15, rdx
    // Try numeric first -> addr lookup
    mov rdi, r14
    mov rsi, r15
    call clip.parse_u64
    test rdx, rdx
    jnz .sym_by_addr
    // Name lookup (unified .kdbg / --map via resolve_addr)
    mov rdi, r14
    mov rsi, r15
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov rdi, rax
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    call io.write_nl
    jmp .done
.sym_by_addr:
    mov rdi, rax
    call print_addr_sym_prov
    call io.write_nl
    jmp .done
.sym_list_all:
    cmp dword [g_kdbg_loaded], 0
    je .sym_list_map
    mov r14, qword [g_kdbg_view + kdbg.KdbgView.syms_cnt]
    test r14, r14
    jz .sym_none
    xor ebx, ebx
.sl_klp:
    cmp rbx, r14
    jae .done
    mov r15, qword [g_kdbg_view + kdbg.KdbgView.syms_ptr]
    imul rdx, rbx, kdbg.KDBG_SYM_SZ
    add r15, rdx
    mov rdi, qword [r15 + kdbg.SYM_ADDR]
    add rdi, qword [g_load_bias]
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    lea rdi, [g_kdbg_view]
    mov esi, dword [r15 + kdbg.SYM_QUAL_STR]
    call kdbg.get_string
    test rax, rax
    jz .sl_knx
    mov rdi, rax
    call io.write_cstr
.sl_knx:
    call io.write_nl
    inc rbx
    jmp .sl_klp
.sym_list_map:
    mov r14d, dword [g_symtab + kapi.SymTable.count]
    test r14d, r14d
    jz .sym_none
    xor ebx, ebx
.sl_lp:
    cmp ebx, r14d
    jae .done
    lea r15, [g_syms]
    imul rdx, rbx, kapi.SymEntry.SIZE
    add r15, rdx
    mov rdi, qword [r15 + kapi.SymEntry.addr]
    add rdi, qword [g_load_bias]
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.SymEntry.name_ptr]
    mov esi, dword [r15 + kapi.SymEntry.name_len]
    call io.write_str
    call io.write_nl
    inc ebx
    jmp .sl_lp
.sym_none:
    lea rdi, [s_sym_none]
    call io.write_cstr
    jmp .done

.cmd_where:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    lea rdi, [s_pc]
    call io.write_cstr
    mov rdi, r14
    call print_addr_sym_prov
    call io.write_nl
    // Print source line if available (.kdbg or --list)
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_kdbg_loaded], 0
    je .where_list
    lea rdi, [g_kdbg_view]
    xor esi, esi
    mov rdx, r15
    call kdbg.addr_to_range
    test rax, rax
    jz .where_bytes
    mov rbx, rax
    mov eax, dword [rbx + kdbg.RNG_FILE_ID]
    cmp eax, kdbg.KDBG_NONE
    je .where_bytes
    cmp rax, qword [g_kdbg_view + kdbg.KdbgView.files_cnt]
    jae .where_bytes
    mov ecx, dword [rbx + kdbg.RNG_LINE]
    test ecx, ecx
    jz .where_bytes
    imul rax, rax, kdbg.KDBG_FILE_SZ
    add rax, qword [g_kdbg_view + kdbg.KdbgView.files_ptr]
    mov esi, dword [rax]
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .where_bytes
    mov rdi, rax
    mov esi, dword [rbx + kdbg.RNG_LINE]
    mov edx, 1                  // single line
    call print_file_lines
    jmp .where_bytes
.where_list:
    lea rdi, [g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .where_bytes
    lea rdi, [g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rdx, rdx
    jz .where_bytes
    mov r15, rax
    lea rdi, [s_src_pfx]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.src_len]
    call io.write_str
    call io.write_nl
.where_bytes:
    // Show decoded instruction + raw bytes at PC
    mov rdi, r14
    mov esi, 1
    call print_insn_at
    mov rdi, r14
    lea rsi, [g_mem_buf]
    mov edx, 16
    call read_mem_clean
    test rax, rax
    jle .done
    lea rdi, [g_mem_buf]
    mov rsi, rax
    lea rdx, [g_dec_buf]
    mov ecx, 255
    call dec.format_raw_bytes
    push rax
    lea rdi, [s_bytes_pfx]
    call io.write_cstr
    lea rdi, [g_dec_buf]
    pop rsi
    call io.write_str
    call io.write_nl
    jmp .done

.cmd_list:
    // Optional arg: file:line OR addr/sym; default to last_rip
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .list_lookup
    mov r14, rax                // tok
    mov r15, rdx                // len
    // Check file:line first if .kdbg is loaded
    cmp dword [g_kdbg_loaded], 0
    je .list_resolve_any
    mov rdi, r14
    mov rsi, r15
    call clip.parse_file_line
    test r8, r8
    jz .list_resolve_any
    // Direct file:line listing from .kdbg FILES + disk
    mov qword [rsp + 0], rcx    // line_num
    mov rdi, rax
    mov rsi, rdx
    call kdbg_find_file_id
    test rdx, rdx
    jz .list_none
    imul rax, rax, kdbg.KDBG_FILE_SZ
    add rax, qword [g_kdbg_view + kdbg.KdbgView.files_ptr]
    mov esi, dword [rax]
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .list_none
    mov rdi, rax
    mov rsi, qword [rsp + 0]
    xor edx, edx                // window mode
    call print_file_lines
    test rax, rax
    jnz .done
    jmp .list_none
.list_resolve_any:
    mov rdi, r14
    mov rsi, r15
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov r14, rax
.list_lookup:
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_kdbg_loaded], 0
    je .list_provtab
    lea rdi, [g_kdbg_view]
    xor esi, esi
    mov rdx, r15
    call kdbg.addr_to_range
    test rax, rax
    jz .list_none
    mov rbx, rax
    mov eax, dword [rbx + kdbg.RNG_FILE_ID]
    cmp eax, kdbg.KDBG_NONE
    je .list_none
    cmp rax, qword [g_kdbg_view + kdbg.KdbgView.files_cnt]
    jae .list_none
    mov ecx, dword [rbx + kdbg.RNG_LINE]
    test ecx, ecx
    jz .list_none
    imul rax, rax, kdbg.KDBG_FILE_SZ
    add rax, qword [g_kdbg_view + kdbg.KdbgView.files_ptr]
    mov esi, dword [rax]
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .list_none
    mov rdi, rax
    mov esi, dword [rbx + kdbg.RNG_LINE]
    xor edx, edx
    call print_file_lines
    test rax, rax
    jnz .done
    jmp .list_none
.list_provtab:
    lea rdi, [g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .list_none
    // Show [max(0, idx-3) .. min(count-1, idx+3)]
    mov r15, rax                // center idx
    mov rbx, rax
    cmp rbx, 3
    jb .ls_zero
    sub rbx, 3
    jmp .ls_end_calc
.ls_zero:
    xor ebx, ebx
.ls_end_calc:
    lea r14, [r15 + 4]
    mov eax, dword [g_provtab + kapi.ProvTable.count]
    cmp r14, rax
    jbe .ls_lp
    mov r14, rax
.ls_lp:
    cmp rbx, r14
    jae .done
    lea rdi, [g_provtab]
    mov rsi, rbx
    call prov.get_entry
    test rdx, rdx
    jz .done
    mov r12, rax
    // Marker "=>" if current entry
    cmp rbx, r15
    jne .ls_nomark
    lea rdi, [s_mark_cur]
    jmp .ls_pmark
.ls_nomark:
    lea rdi, [s_mark_sp]
.ls_pmark:
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.addr]
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r12 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ProvEntry.line_num]
    call io.write_dec64
    lea rdi, [s_bar]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r12 + kapi.ProvEntry.src_len]
    call io.write_str
    call io.write_nl
    inc rbx
    jmp .ls_lp
.list_none:
    lea rdi, [s_list_none]
    call io.write_cstr
    jmp .done

.cmd_disas:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov qword [rsp + 0], 10     // default count = 10
    mov qword [rsp + 8], 0      // last printed source line_num
    mov qword [rsp + 16], 0     // last printed source file_ptr
    // Optional arg 1: addr/sym
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_lp
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov r14, rax
    // Optional arg 2: count
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_lp
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    test rax, rax
    jz .done
    cmp rax, 128
    jbe .disas_cnt_ok
    mov eax, 128
.disas_cnt_ok:
    mov qword [rsp + 0], rax
.disas_lp:
    cmp qword [rsp + 0], 0
    je .done
    // Print symbol label header if exact match at r14
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_kdbg_loaded], 0
    je .disas_map_sym
    lea rdi, [g_kdbg_view]
    xor esi, esi
    mov rdx, r15
    call kdbg.find_sym_by_addr
    test rax, rax
    jz .disas_kdbg_prov
    cmp qword [rax + kdbg.SYM_ADDR], r15
    jne .disas_kdbg_prov
    mov esi, dword [rax + kdbg.SYM_QUAL_STR]
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .disas_kdbg_prov
    mov rdi, rax
    call io.write_cstr
    lea rdi, [s_colon_nl]
    call io.write_cstr
.disas_kdbg_prov:
    lea rdi, [g_kdbg_view]
    xor esi, esi
    mov rdx, r15
    call kdbg.addr_to_range
    test rax, rax
    jz .disas_insn
    mov r15, rax
    mov eax, dword [r15 + kdbg.RNG_FILE_ID]
    cmp eax, kdbg.KDBG_NONE
    je .disas_insn
    mov ecx, dword [r15 + kdbg.RNG_LINE]
    test ecx, ecx
    jz .disas_insn
    cmp rcx, qword [rsp + 8]
    jne .disas_kpr_src
    cmp rax, qword [rsp + 16]
    je .disas_insn
.disas_kpr_src:
    mov qword [rsp + 8], rcx
    mov qword [rsp + 16], rax
    cmp rax, qword [g_kdbg_view + kdbg.KdbgView.files_cnt]
    jae .disas_insn
    imul rax, rax, kdbg.KDBG_FILE_SZ
    add rax, qword [g_kdbg_view + kdbg.KdbgView.files_ptr]
    mov esi, dword [rax]
    lea rdi, [g_kdbg_view]
    call kdbg.get_string
    test rax, rax
    jz .disas_insn
    push rax
    lea rdi, [s_semi_sp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r15 + kdbg.RNG_LINE]
    call io.write_dec64
    call io.write_nl
    jmp .disas_insn
.disas_map_sym:
    lea rdi, [g_symtab]
    mov rsi, r15
    call sym.find_by_addr
    test rax, rax
    jz .disas_prov
    test rdx, rdx
    jnz .disas_prov
    mov rdi, qword [rax + kapi.SymEntry.name_ptr]
    mov esi, dword [rax + kapi.SymEntry.name_len]
    call io.write_str
    lea rdi, [s_colon_nl]
    call io.write_cstr
.disas_prov:
    // Print source annotation when file:line changes
    lea rdi, [g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .disas_insn
    lea rdi, [g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rdx, rdx
    jz .disas_insn
    mov r15, rax
    // Only annotate if prov.addr == r14 or line changed
    mov eax, dword [r15 + kapi.ProvEntry.line_num]
    cmp rax, qword [rsp + 8]
    jne .disas_pr_src
    mov rcx, qword [r15 + kapi.ProvEntry.file_ptr]
    cmp rcx, qword [rsp + 16]
    je .disas_insn
.disas_pr_src:
    mov qword [rsp + 8], rax
    mov rcx, qword [r15 + kapi.ProvEntry.file_ptr]
    mov qword [rsp + 16], rcx
    lea rdi, [s_semi_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r15 + kapi.ProvEntry.line_num]
    call io.write_dec64
    cmp dword [r15 + kapi.ProvEntry.src_len], 0
    je .disas_src_nl
    lea rdi, [s_bar]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.src_len]
    call io.write_str
.disas_src_nl:
    call io.write_nl
.disas_insn:
    xor esi, esi
    cmp r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    jne .disas_call
    mov esi, 1
.disas_call:
    mov rdi, r14
    call print_insn_at
    test rax, rax
    jnz .disas_adv
    // Check if memory unreadable -> stop
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 1
    call read_mem_clean
    test rax, rax
    jle .done
    mov eax, 1
.disas_adv:
    add r14, rax
    dec qword [rsp + 0]
    jmp .disas_lp

.cmd_contract:
    // contract check <sym>
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    cmp dword [g_kdbg_loaded], 0
    je .err_nokdbg
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [c_check]
    call tok_is
    test rax, rax
    jz .err_usage
    // Parse <sym>
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    cmp rdx, 127
    jae .err_usage
    mov qword [rsp + 0], rax    // sym_ptr
    mov qword [rsp + 8], rdx    // sym_len
    lea rdi, [g_dec_buf]
    mov rsi, rax
    call mem.copy
    mov rdx, qword [rsp + 8]
    lea r8, [g_dec_buf]
    mov byte [r8 + rdx], 0
    // Look up symbol and contract in .kdbg
    lea rdi, [g_kdbg_view]
    mov rsi, r8
    call kdbg.find_sym_by_name
    test rax, rax
    jz .err_sym
    mov r14, rax                // Symbol*
    lea rdi, [g_kdbg_view]
    mov rsi, r14
    call kdbg.contract_by_sym
    test rax, rax
    jnz .cc_have_ct
    lea rdi, [g_kdbg_view]
    lea rsi, [g_dec_buf]
    call kdbg.contract_by_name
    test rax, rax
    jz .err_nocontract
.cc_have_ct:
    mov qword [rsp + 16], rax   // Contract*
    mov r15, qword [r14 + kdbg.SYM_ADDR]
    add r15, qword [g_load_bias] // entry_va
    // Run to entry_va if not already there
    cmp r15, qword [g_ctx + kapi.TargetCtx.last_rip]
    je .cc_at_entry
    mov rdi, r15
    call run_to_temp_bp
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .cc_aborted
    cmp r15, qword [g_ctx + kapi.TargetCtx.last_rip]
    jne .cc_aborted
.cc_at_entry:
    // Snapshot entry registers into [rsp+64..279]
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 64]
    call ptc.get_regs
    test rax, rax
    js .cc_aborted
    // Read return address at [entry_rsp]
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
    lea rdx, [rsp + 480]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .fin_unreadable
    mov r15, qword [rsp + 480]  // ret_addr
    // Run to ret_addr via temp BP
    mov rdi, r15
    call run_to_temp_bp
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .cc_aborted
    cmp r15, qword [g_ctx + kapi.TargetCtx.last_rip]
    jne .cc_aborted
    // Snapshot exit registers into [rsp+512..727]
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 512]
    call ptc.get_regs
    test rax, rax
    js .cc_aborted

    // Compare preserved GP registers (not in outputs | clobbers | rsp)
    mov rbx, qword [rsp + 16]   // Contract*
    mov r14, qword [rbx + kdbg.CT_OUT_GP]
    or r14, qword [rbx + kdbg.CT_CLOB_GP]
    bts r14, 4                  // exclude rsp (checked via stack_net)
    mov qword [rsp + 24], 0     // violations = 0
    xor r15d, r15d              // r = 0..15
.cc_reg_lp:
    cmp r15d, 16
    jae .cc_chk_rsp
    bt r14, r15
    jc .cc_reg_nx
    lea rax, [tbl_gp_uoff]
    movzx ecx, word [rax + r15 * 2]
    mov r8, qword [rsp + 64 + rcx]   // entry_val
    mov r9, qword [rsp + 512 + rcx]  // exit_val
    cmp r8, r9
    je .cc_reg_nx
    // Violation!
    inc qword [rsp + 24]
    mov qword [rsp + 32], r8
    mov qword [rsp + 40], r9
    lea rdi, [s_cc_viol]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_cc_clob]
    call io.write_cstr
    lea rax, [tbl_gp_names]
    mov rdi, qword [rax + r15 * 8]
    call io.write_cstr
    lea rdi, [s_cc_ent]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_hex64
    lea rdi, [s_cc_ext]
    call io.write_cstr
    mov rdi, qword [rsp + 40]
    call io.write_hex64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
.cc_reg_nx:
    inc r15d
    jmp .cc_reg_lp

.cc_chk_rsp:
    // actual_stack_net = exit_rsp - (entry_rsp + 8)
    mov r8, qword [rsp + 512 + pt.UserRegsX64.rsp]
    mov r9, qword [rsp + 64 + pt.UserRegsX64.rsp]
    add r9, 8
    sub r8, r9                  // actual_stack_net
    mov qword [rsp + 32], r8
    mov rbx, qword [rsp + 16]
    mov eax, dword [rbx + kdbg.CT_FLAGS]
    bt eax, 2                   // HAS_STACK_NET
    jnc .cc_summary
    mov r9, qword [rbx + kdbg.CT_STACK_NET]
    cmp r8, r9
    je .cc_summary
    inc qword [rsp + 24]
    mov qword [rsp + 40], r9
    lea rdi, [s_cc_viol]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_cc_snet]
    call io.write_cstr
    mov rdi, qword [rsp + 40]
    call io.write_i64
    lea rdi, [s_cc_act]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_i64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl

.cc_summary:
    cmp qword [rsp + 24], 0
    jne .cc_fail
    lea rdi, [s_cc_pass]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_cc_pass2]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_i64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done
.cc_fail:
    lea rdi, [s_cc_fail]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_sp_lp]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [s_cc_fail2]
    call io.write_cstr
    jmp .done
.cc_aborted:
    lea rdi, [s_cc_abort]
    call io.write_cstr
    call print_stop_status
    jmp .done

.cmd_watch:
    mov qword [rsp + 0], kapi.BP_HW_WATCH
    jmp .cmd_watch_common
.cmd_rwatch:
    mov qword [rsp + 0], kapi.BP_HW_RWATCH
    jmp .cmd_watch_common
.cmd_awatch:
    mov qword [rsp + 0], kapi.BP_HW_AWATCH
.cmd_watch_common:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 8], rax    // addr
    mov qword [rsp + 16], 8     // default len = 8
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .wc_add
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    mov qword [rsp + 16], rax
.wc_add:
    lea rdi, [g_ctx]
    mov rsi, qword [rsp + 0]    // kind
    mov rdx, qword [rsp + 8]    // addr
    mov rcx, qword [rsp + 16]   // len
    call bpt.add_watch
    test rdx, rdx
    jnz .wc_err
    push rax
    lea rdi, [s_watch_set]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    call io.write_dec64
    call io.write_nl
    jmp .done
.wc_err:
    cmp edx, 1
    je .wc_e1
    cmp edx, 2
    je .wc_e2
    cmp edx, 3
    je .wc_e3
    cmp edx, 4
    je .wc_e4
    lea rdi, [s_err_w_sys]
    call io.write_cstr
    jmp .done
.wc_e1:
    lea rdi, [s_err_w_len]
    call io.write_cstr
    jmp .done
.wc_e2:
    lea rdi, [s_err_w_align]
    call io.write_cstr
    jmp .done
.wc_e3:
    lea rdi, [s_err_w_slots]
    call io.write_cstr
    jmp .done
.wc_e4:
    lea rdi, [s_err_w_bpext]
    call io.write_cstr
    jmp .done

.cmd_thread:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    test rax, rax
    jz .err_thr
    mov r14, rax                // requested 1-based index (or TID)
    xor ebx, ebx
    xor r15d, r15d              // 1-based live counter
.thr_lp:
    cmp ebx, kapi.MAX_THREADS
    jae .err_thr
    lea rax, [g_threads]
    imul rcx, rbx, kapi.ThreadEntry.SIZE
    lea r12, [rax + rcx]
    cmp dword [r12 + kapi.ThreadEntry.state], kapi.THREAD_FREE
    je .thr_nx
    inc r15d
    cmp r15, r14
    je .thr_sel
    mov eax, dword [r12 + kapi.ThreadEntry.tid]
    cmp rax, r14
    je .thr_sel
.thr_nx:
    inc ebx
    jmp .thr_lp
.thr_sel:
    mov eax, dword [r12 + kapi.ThreadEntry.tid]
    mov dword [g_ctx + kapi.TargetCtx.pid], eax
    mov rcx, qword [r12 + kapi.ThreadEntry.last_rip]
    mov qword [g_ctx + kapi.TargetCtx.last_rip], rcx
    lea rdi, [s_thr_sw]
    call io.write_cstr
    mov edi, r15d
    call io.write_dec64
    lea rdi, [s_thr_tid]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ThreadEntry.tid]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ThreadEntry.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .done
.err_thr:
    lea rdi, [s_err_thr]
    call io.write_cstr
    jmp .done

.cmd_handle:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call parse_sig_num
    test rdx, rdx
    jz .err_usage
    mov r14, rax                // sig 1..63
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rax
    mov r15, rdx
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [c_pass]
    call tok_is
    test rax, rax
    jnz .hdl_pass
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [c_nopass]
    call tok_is
    test rax, rax
    jz .err_usage
    lea rax, [g_sig_policy]
    mov byte [rax + r14], 1
    lea rdi, [s_hdl_sig]
    call io.write_cstr
    mov rdi, r14
    call io.write_dec64
    lea rdi, [s_hdl_nopass]
    call io.write_cstr
    jmp .done
.hdl_pass:
    lea rax, [g_sig_policy]
    mov byte [rax + r14], 0
    lea rdi, [s_hdl_sig]
    call io.write_cstr
    mov rdi, r14
    call io.write_dec64
    lea rdi, [s_hdl_pass]
    call io.write_cstr
    jmp .done

.cmd_help:
    lea rdi, [s_help]
    call io.write_cstr
    jmp .done

.err_usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
    jmp .done
.err_notgt:
    lea rdi, [s_err_notgt]
    call io.write_cstr
    jmp .done
.err_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    jmp .done
.err_bp:
    lea rdi, [s_err_bp]
    call io.write_cstr
    jmp .done
.err_hbp:
    lea rdi, [s_err_hbp]
    call io.write_cstr
    jmp .done
.err_del:
    lea rdi, [s_err_del]
    call io.write_cstr
    jmp .done
.err_nokdbg:
    lea rdi, [s_err_nokdbg]
    call io.write_cstr
    jmp .done
.err_nocontract:
    lea rdi, [s_err_noct]
    call io.write_cstr
.done:
    add rsp, 768
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Emitted Module Code Regions ----
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit psys.text
emit io.text
emit eff.text
emit sym.text
emit prov.text
emit kdbg.text
emit x86d.text
emit x86f.text
emit dec.text
emit clip.text
emit tmem.text
emit bpt.text
emit xst.text
emit ptc.text

// ---- Emitted Module Read-Only Data Regions ----
emit x86f.rodata
emit tbl.rodata

// ---- Read-Only Strings ----
s_opt_g:       byte "-g", 0
s_opt_m:       byte "-m", 0
s_opt_l:       byte "-l", 0
s_opt_x:       byte "-x", 0
s_opt_ex:      byte "-ex", 0

c_quit:        byte "quit", 0
c_q:           byte "q", 0
c_run:         byte "run", 0
c_r:           byte "r", 0
c_attach:      byte "attach", 0
c_detach:      byte "detach", 0
c_kill:        byte "kill", 0
c_break:       byte "break", 0
c_b:           byte "b", 0
c_hbreak:      byte "hbreak", 0
c_hb:          byte "hb", 0
c_delete:      byte "delete", 0
c_d:           byte "d", 0
c_bd:          byte "bd", 0
c_info:        byte "info", 0
c_bl:          byte "bl", 0
c_continue:    byte "continue", 0
c_c:           byte "c", 0
c_si:          byte "si", 0
c_ni:          byte "ni", 0
c_finish:      byte "finish", 0
c_fin:         byte "fin", 0
c_until:       byte "until", 0
c_disas:       byte "disas", 0
c_contract:    byte "contract", 0
c_check:       byte "check", 0
c_watch:       byte "watch", 0
c_rwatch:      byte "rwatch", 0
c_awatch:      byte "awatch", 0
c_thread:      byte "thread", 0
c_threads:     byte "threads", 0
c_handle:      byte "handle", 0
c_pass:        byte "pass", 0
c_nopass:      byte "nopass", 0
c_if:          byte "if", 0

s_sig_int:     byte "SIGINT", 0
s_sig_trap:    byte "SIGTRAP", 0
s_sig_usr1:    byte "SIGUSR1", 0
s_sig_segv:    byte "SIGSEGV", 0
s_sig_usr2:    byte "SIGUSR2", 0
s_sig_alrm:    byte "SIGALRM", 0
s_sig_term:    byte "SIGTERM", 0
c_regs:        byte "regs", 0
c_xregs:       byte "xregs", 0
c_maps:        byte "maps", 0
c_caps:        byte "caps", 0
c_effects:     byte "effects", 0
c_sym:         byte "sym", 0
c_where:       byte "where", 0
c_list:        byte "list", 0
c_src:         byte "src", 0
c_u:           byte "u", 0
c_help:        byte "help", 0

s_sp:          byte " ", 0
s_0x:          byte "0x", 0
s_hash:        byte "#", 0
s_colon:       byte ":", 0
s_colon_nl:    byte ":\n", 0
s_colon_sp:    byte ": ", 0
s_semi_sp:     byte "; ", 0
s_branch_arrow: byte "  ; -> ", 0
s_fin_unknown: byte "cannot determine return address (no frame pointer and not at function entry/ret)\n", 0
s_fin_unread:  byte "cannot determine return address (saved return address unreadable)\n", 0
s_comma_sp:    byte ", ", 0
s_none_word:   byte "none", 0
s_flags_word:  byte "flags", 0
s_unspec_nl:   byte "unspecified\n", 0
s_ct_hdr:      byte "contract ", 0
s_ct_in:       byte "  inputs:    ", 0
s_ct_out:      byte "  outputs:   ", 0
s_ct_clob:     byte "  clobbers:  ", 0
s_ct_smax:     byte "  stack_max: ", 0
s_ct_snet:     byte "  stack_net: ", 0
s_cc_viol:     byte "VIOLATION: ", 0
s_cc_clob:     byte " clobbered ", 0
s_cc_ent:      byte " (entry=", 0
s_cc_ext:      byte " exit=", 0
s_cc_snet:     byte " stack_net mismatch (expected=", 0
s_cc_act:      byte " actual=", 0
s_cc_pass:     byte "CONTRACT PASS: ", 0
s_cc_pass2:    byte " (preserved GP regs ok, stack_net=", 0
s_cc_fail:     byte "CONTRACT FAIL: ", 0
s_cc_fail2:    byte " violation(s))\n", 0
s_cc_abort:    byte "contract check aborted (target stopped unexpectedly)\n", 0
s_err_kdbg_bad: byte "error: invalid or malformed .kdbg file\n", 0
s_err_kdbg_hash: byte "error: kdbg image_hash mismatch (refusing sidecar)\n", 0
s_err_nokdbg:  byte "error: no .kdbg provenance loaded\n", 0
s_err_noct:    byte "error: no contract found for symbol\n", 0

// ---- GP Register Tables (x86-64 ModRM index 0..15) ----
s_rn_rax: byte "rax", 0
s_rn_rcx: byte "rcx", 0
s_rn_rdx: byte "rdx", 0
s_rn_rbx: byte "rbx", 0
s_rn_rsp: byte "rsp", 0
s_rn_rbp: byte "rbp", 0
s_rn_rsi: byte "rsi", 0
s_rn_rdi: byte "rdi", 0
s_rn_r8:  byte "r8", 0
s_rn_r9:  byte "r9", 0
s_rn_r10: byte "r10", 0
s_rn_r11: byte "r11", 0
s_rn_r12: byte "r12", 0
s_rn_r13: byte "r13", 0
s_rn_r14: byte "r14", 0
s_rn_r15: byte "r15", 0

align 8
tbl_gp_names:
    qword s_rn_rax, s_rn_rcx, s_rn_rdx, s_rn_rbx
    qword s_rn_rsp, s_rn_rbp, s_rn_rsi, s_rn_rdi
    qword s_rn_r8,  s_rn_r9,  s_rn_r10, s_rn_r11
    qword s_rn_r12, s_rn_r13, s_rn_r14, s_rn_r15

tbl_gp_uoff:
    word pt.UserRegsX64.rax, pt.UserRegsX64.rcx, pt.UserRegsX64.rdx, pt.UserRegsX64.rbx
    word pt.UserRegsX64.rsp, pt.UserRegsX64.rbp, pt.UserRegsX64.rsi, pt.UserRegsX64.rdi
    word pt.UserRegsX64.r8,  pt.UserRegsX64.r9,  pt.UserRegsX64.r10, pt.UserRegsX64.r11
    word pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14, pt.UserRegsX64.r15
s_slash:       byte "/", 0
s_sp_lp:       byte " (", 0
s_plus:        byte "+", 0
s_rp:          byte ")", 0
s_sp_lb:       byte " [", 0
s_rb:          byte "]", 0
s_bar:         byte " | ", 0
s_at:          byte " at ", 0
s_mark_cur:    byte "=> ", 0
s_mark_sp:     byte "   ", 0

s_launched:    byte "launched pid ", 0
s_attached:    byte "attached pid ", 0
s_detached:    byte "detached\n", 0
s_killed_ok:   byte "killed\n", 0
s_bp_set:      byte "breakpoint ", 0
s_hbp_set:     byte "hbreak ", 0
s_bp_del:      byte "deleted breakpoint ", 0
s_ib_sw:       byte " sw ", 0
s_ib_orig:     byte " orig=0x", 0
s_ib_hw:       byte " hw dr", 0
s_ib_watch:    byte " watch dr", 0
s_ib_range:    byte " range_watch ", 0
s_ib_len:      byte " len=", 0
s_ib_hits:     byte " hits=", 0
s_no_bps:      byte "no breakpoints\n", 0
s_watch_set:   byte "watchpoint ", 0
s_hit_watch:   byte "hit watchpoint ", 0
s_exec_inv:    byte " (all breakpoints invalidated)\n", 0
s_thr_cur:     byte "* ", 0
s_thr_sp:      byte "  ", 0
s_thr_tid:     byte " tid=", 0
s_thr_rip:     byte " rip=", 0
s_thr_sw:      byte "switched to thread ", 0
s_hdl_sig:     byte "signal ", 0
s_hdl_pass:    byte ": pass\n", 0
s_hdl_nopass:  byte ": nopass\n", 0
s_ek_w_set:    byte "watch_set", 0
s_ek_w_clr:    byte "watch_clear", 0
s_err_thr:     byte "error: thread not found\n", 0
s_err_w_len:   byte "error: invalid watchpoint length (use 1/2/4/8 or power-of-2 range)\n", 0
s_err_w_align: byte "error: watchpoint address must be naturally aligned to length\n", 0
s_err_w_slots: byte "error: no free hardware debug register slots (DR0-DR3 all in use)\n", 0
s_err_w_bpext: byte "error: range watchpoints (len > 8) require AMD bpext capability\n", 0
s_err_w_sys:   byte "error: failed to install watchpoint (ptrace/perf error)\n", 0

s_stopped_at:  byte "stopped at ", 0
s_exited:      byte "exited with code ", 0
s_killed:      byte "killed by signal ", 0
s_hit_bp:      byte "hit breakpoint ", 0
s_hit_hbp:     byte "hit hbreak ", 0
s_step_at:     byte "stepped to ", 0
s_app_trap:    byte "stopped by signal 5 (SIGTRAP, application) at ", 0
s_sig_stop:    byte "stopped by signal ", 0
s_exec_stop:   byte "stopped (exec) at ", 0
s_clone_refuse: byte "error: multithreaded target detected (PTRACE_EVENT_CLONE); unsupported in M0\n", 0

s_pc:          byte "pc: ", 0
s_src_pfx:     byte "src: ", 0
s_bytes_pfx:   byte "bytes: ", 0
s_partial_1:   byte "partial read: ", 0
s_partial_2:   byte " bytes (unmapped/inaccessible at ", 0

s_ek_sw_set:   byte "sw_bp_set", 0
s_ek_sw_res:   byte "sw_bp_restore", 0
s_ek_hw_set:   byte "hw_bp_set", 0
s_ek_hw_clr:   byte "hw_bp_clear", 0
s_ek_rip:      byte "rip_rewind", 0
s_ef_addr:     byte " addr=", 0
s_ef_old:      byte " old=", 0
s_ef_new:      byte " new=", 0
s_eff_none:    byte "no target mutations recorded\n", 0
s_sym_none:    byte "no symbols loaded\n", 0
s_list_none:   byte "no provenance available for address\n", 0

s_caps_hdr:
    byte "backend: linux-ptrace (x86_64)\n"
    byte "sw_breakpoints: available (INT3)\n"
    byte "hw_breakpoints: available (DR0-DR3, 4 slots)\n"
    byte "single_step: available (PTRACE_SINGLESTEP)\n"
    byte "gp_regs: available (NT_PRSTATUS)\n"
    byte "xstate_regs: available (NT_X86_XSTATE, ", 0
s_caps_xcr0:   byte "xcr0=", 0
s_caps_xsz:    byte " size=", 0
s_caps_tail:
    byte "memory_read: available (process_vm_readv + PTRACE_PEEKTEXT)\n"
    byte "maps: available (/proc/<pid>/maps)\n"
    byte "multithread: available (PTRACE_O_TRACECLONE, all-stop)\n"
    byte "watchpoints: available (DR0-DR3 len 1/2/4/8)\n"
    byte "privileged_regs: unavailable (user-mode ptrace)\n"
    byte "disasm: available (native x86 16/32/64 decoder)\n", 0
s_caps_bpext_yes:
    byte "amd_range_watch: available (CPUID 0x80000001:ECX[26] bpext via perf)\n", 0
s_caps_bpext_no:
    byte "amd_range_watch: unavailable (no AMD bpext)\n", 0

s_help:
    byte "kdb M0 commands: run <prog> [args], attach <pid>, detach, kill,\n"
    byte "  break|b <addr|sym>, hbreak|hb <addr|sym>, delete|d <id>, info break|bl,\n"
    byte "  continue|c, si [n], regs, xregs, x/<n>[bhwg][x] <addr|sym>, maps,\n"
    byte "  caps, effects, sym [name|addr], where, list [addr|sym], u [addr|sym], quit\n", 0

s_err_arg:     byte "error: unknown option: ", 0
s_err_missing: byte "error: missing option argument\n", 0
s_err_open:    byte "error: failed to read file: ", 0
s_err_script:  byte "error: failed to read script\n", 0
s_err_cmd:     byte "error: unknown command: ", 0
s_err_usage:   byte "error: invalid arguments\n", 0
s_err_notgt:   byte "error: no stopped target\n", 0
s_err_sym:     byte "error: unknown address or symbol\n", 0
s_err_bp:      byte "error: failed to set software breakpoint\n", 0
s_err_hbp:     byte "error: failed to set hardware breakpoint (DR0-DR3 full or ptrace error)\n", 0
s_err_del:     byte "error: breakpoint not found\n", 0
s_err_run:     byte "error: launch failed (errno ", 0
s_err_attach:  byte "error: attach failed (errno ", 0
s_err_mem:     byte "error: memory read failed (unmapped/inaccessible)\n", 0
s_err_maps:    byte "error: failed to read /proc/<pid>/maps\n", 0
s_err_xregs:   byte "error: failed to read xstate registers\n", 0

align 4096
text_end:

// ---- Read-Write Data + Zero-Initialized BSS (non-executable) ----
rw_start:
    qword 0
file_end:

region bss, address=file_end
    g_ctx:           reserve kapi.TargetCtx, align=8
    g_ledger:        reserve kapi.EffectLedger, align=8
    g_effects:       reserve kapi.EffectEntry[kapi.MAX_EFFECTS], align=8
    g_bps:           reserve kapi.BpEntry[kapi.MAX_BREAKPOINTS], align=8
    g_threads:       reserve kapi.ThreadEntry[kapi.MAX_THREADS], align=8
    g_range_fds:     reserve kapi.RangeFdEntry[kapi.MAX_RANGE_FDS], align=8
    g_sig_policy:    reserve u8[64], align=8
    g_xlayout:       reserve kapi.XstateLayout, align=8
    g_xstate_buf:    reserve u8[4096], align=64
    g_symtab:        reserve kapi.SymTable, align=8
    g_syms:          reserve kapi.SymEntry[kapi.MAX_SYMBOLS], align=8
    g_provtab:       reserve kapi.ProvTable, align=8
    g_provs:         reserve kapi.ProvEntry[kapi.MAX_PROV_ENTRIES], align=8
    g_map_buf:       reserve u8[262144], align=16
    g_list_buf:      reserve u8[524288], align=16
    g_script_buf:    reserve u8[65536], align=16
    g_line_buf:      reserve u8[4096], align=16
    g_mem_buf:       reserve u8[4096], align=16
    g_dec_buf:       reserve u8[256], align=16
    g_run_argv:      reserve u64[32], align=8
    g_run_strbuf:    reserve u8[4096], align=16
    g_batch_ops:     reserve u8[80], align=8
    g_batch_ptrs:    reserve u64[80], align=8
    g_batch_cnt:     reserve u32, align=4
    g_quit_flag:     reserve u32, align=4
    g_kdbg_loaded:   reserve u32, align=4
    g_kdbg_explicit: reserve u32, align=4
    g_kdbg_verified: reserve u32, align=4
    g_load_bias:     reserve u64, align=8
    g_kdbg_view:     reserve kdbg.KdbgView, align=8
    g_kdbg_buf:      reserve u8[524288], align=16
    g_src_buf:       reserve u8[262144], align=16
    g_path_buf:      reserve u8[4096], align=16
    bss_end:         reserve u8[1], align=1
end
