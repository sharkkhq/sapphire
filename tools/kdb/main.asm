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

import "api/types.asm" as kapi
import "tools/kdb/arch/x86/types.asm" as t
import "tools/kdb/arch/x86/tables.asm" as tbl
import "tools/kdb/arch/x86/decode.asm" as x86d
import "tools/kdb/arch/x86/format.asm" as x86f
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

    // Parse CLI arguments: -m <map>, -l <list>, -x <script>, -ex <cmd>
    mov ebx, 1
.arg_lp:
    cmp rbx, r12
    jae .args_done
    mov r15, qword [r13 + rbx * 8]  // argv[i]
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
    stack_max 2048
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

// ---- Helper: resolve_addr(tok=rdi, len=rsi) -> (rax=addr, rdx=ok) ----
// Tries hex/dec first; if that fails, looks up symbol in g_symtab
contract resolve_addr
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
resolve_addr:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call clip.parse_u64
    test rdx, rdx
    jnz .ok
    lea rdi, [g_symtab]
    mov rsi, rbx
    mov rdx, r12
    call sym.find_by_name
.ok:
    pop r12
    pop rbx
    ret

// ---- Helper: print_addr_sym_prov(addr=rdi) ----
// Prints "0x<addr>" + optional " (<sym>+0x<off>)" + optional " [<file>:<line>]"
contract print_addr_sym_prov
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
print_addr_sym_prov:
    push rbx
    push r12
    mov rbx, rdi
    call io.write_hex64

    // Symbol lookup
    lea rdi, [g_symtab]
    mov rsi, rbx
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
    mov rsi, rbx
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
    stack_max 640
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

// ---- Helper: print_stop_status() ----
contract print_stop_status
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 576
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
    lea rdi, [s_exec_stop]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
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
    stack_max 1984
    stack_net 0
end
exec_line:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 512                // [rsp+0..63]=locals, [rsp+64..287]=UserRegsX64(216B), [rsp+288..479]=X86Insn(192B), [rsp+480..511]=scratch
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
    push rax
    lea rdi, [s_bp_set]
    call io.write_cstr
    pop rdi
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
    push rax
    lea rdi, [s_hbp_set]
    call io.write_cstr
    pop rdi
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
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [c_break]
    call tok_is
    test rax, rax
    jnz .cmd_info_break
    jmp .err_usage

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
    cmp dword [r15 + kapi.BpEntry.kind], kapi.BP_SW
    jne .ib_hw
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
    cmp eax, t.X86_OK
    jne .ni_step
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
    cmp eax, t.X86_OK
    jne .fin_chk_sym
    cmp byte [rsp + 288 + t.X86Insn.cf_class], t.CF_RET
    je .fin_from_rsp
.fin_chk_sym:
    // Check if at exact symbol entry (offset == 0)
    lea rdi, [g_symtab]
    mov rsi, r14
    call sym.find_by_addr
    test rax, rax
    jz .fin_unknown
    test rdx, rdx
    jz .fin_from_rsp
    // Enclosing symbol found at rax->addr; check if prologue starts with push rbp (0x55)
    mov rdi, qword [rax + kapi.SymEntry.addr]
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
    lea rdi, [s_ek_rip]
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
    // Name lookup
    lea rdi, [g_symtab]
    mov rsi, r14
    mov rdx, r15
    call sym.find_by_name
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
    // Print source line if available
    lea rdi, [g_provtab]
    mov rsi, r14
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
    // Optional addr/sym arg; default to last_rip
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .list_lookup
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov r14, rax
.list_lookup:
    lea rdi, [g_provtab]
    mov rsi, r14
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
    lea rdi, [g_symtab]
    mov rsi, r14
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
    mov rsi, r14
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
.done:
    add rsp, 512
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
emit linux.text
emit psys.text
emit io.text
emit eff.text
emit sym.text
emit prov.text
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
s_ib_hits:     byte " hits=", 0
s_no_bps:      byte "no breakpoints\n", 0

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
    byte "multithread: unavailable (M0 single-thread only)\n"
    byte "watchpoints: unavailable (M1)\n"
    byte "privileged_regs: unavailable (user-mode ptrace)\n"
    byte "disasm: available (native x86 16/32/64 decoder)\n", 0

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
    bss_end:         reserve u8[1], align=1
end
