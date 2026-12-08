// tools/defogger/commands/native.asm — Native ptrace command engine (exec_native_cmd) and native-only command trampolines
// Regions: rodata, text

import "std/mem.asm" as mem
import "defogger/api/types.asm" as kapi
import "defogger/arch/x86/types.asm" as t
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/io.asm" as io
import "defogger/core/effects.asm" as eff
import "defogger/core/symmap.asm" as sym
import "defogger/core/provenance.asm" as prov
import "defogger/core/decode_hook.asm" as dec
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/xstate.asm" as xst
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn

if_arch x86
    bits 64
end

NCMD_RUN      = 1
NCMD_ATTACH   = 2
NCMD_BREAK    = 3
NCMD_INFO     = 4
NCMD_NI       = 5
NCMD_UNTIL    = 6
NCMD_FINISH   = 7
NCMD_XREGS    = 8
NCMD_MAPS     = 9
NCMD_EFFECTS  = 10
NCMD_SYM      = 11
NCMD_LIST     = 12
NCMD_CONTRACT = 13
NCMD_WATCH    = 14
NCMD_RWATCH   = 15
NCMD_AWATCH   = 16
NCMD_THREAD   = 17
NCMD_HANDLE   = 18
NCMD_CAPS     = 19

if_arch x86_64
    contract exec_native_cmd
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6144
        stack_net 0
    end
    contract cmd_run
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_attach
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_ni
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_until
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_finish
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_xregs
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_effects
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_sym
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
    contract cmd_handle
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6400
        stack_net 0
    end
end

region rodata, align=8
c_break:       byte "break", 0
c_contract:    byte "contract", 0
c_pass:        byte "pass", 0
c_nopass:      byte "nopass", 0
s_0x:          byte "0x", 0
s_fin_unknown: byte "cannot determine return address (no frame pointer and not at function entry/ret)\n", 0
s_fin_unread:  byte "cannot determine return address (saved return address unreadable)\n", 0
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
s_err_nodfg:  byte "error: no .defogger provenance loaded\n", 0
s_err_noct:    byte "error: no contract found for symbol\n", 0
tbl_gp_uoff:
    word pt.UserRegsX64.rax, pt.UserRegsX64.rcx, pt.UserRegsX64.rdx, pt.UserRegsX64.rbx
    word pt.UserRegsX64.rsp, pt.UserRegsX64.rbp, pt.UserRegsX64.rsi, pt.UserRegsX64.rdi
    word pt.UserRegsX64.r8,  pt.UserRegsX64.r9,  pt.UserRegsX64.r10, pt.UserRegsX64.r11
    word pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14, pt.UserRegsX64.r15
s_launched:    byte "launched pid ", 0
s_attached:    byte "attached pid ", 0
s_ib_sw:       byte " sw ", 0
s_ib_orig:     byte " orig=0x", 0
s_ib_hw:       byte " hw dr", 0
s_ib_watch:    byte " watch dr", 0
s_ib_range:    byte " range_watch ", 0
s_ib_len:      byte " len=", 0
s_ib_hits:     byte " hits=", 0
s_thr_cur:     byte "* ", 0
s_thr_sp:      byte "  ", 0
s_thr_tid:     byte " tid=", 0
s_thr_rip:     byte " rip=", 0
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
s_pc:          byte "pc: ", 0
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
    byte "defogger M0 commands: run <prog> [args], attach <pid>, detach, kill,\n"
    byte "  break|b <addr|sym>, hbreak|hb <addr|sym>, delete|d <id>, info break|bl,\n"
    byte "  continue|c, si [n], regs, xregs, x/<n>[bhwg][x] <addr|sym>, maps,\n"
    byte "  caps, effects, sym [name|addr], where, list [addr|sym], u [addr|sym], quit\n", 0
s_err_run:     byte "error: launch failed (errno ", 0
s_err_attach:  byte "error: attach failed (errno ", 0
s_err_maps:    byte "error: failed to read /proc/<pid>/maps\n", 0
s_err_xregs:   byte "error: failed to read xstate registers\n", 0
end

region text, align=16
exec_native_cmd:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 768                // [rsp+0..63]=locals, [rsp+64..287]=UserRegsX64(216B), [rsp+288..479]=X86Insn(192B), [rsp+480..511]=scratch, [rsp+512..735]=exit_regs(216B)
    mov rbx, rsi                // rest_ptr (args_ptr)
    mov r13, rdx                // line_end (args_end)
    mov r14, rcx                // tok_ptr
    mov r15, r8                 // tok_len
    cmp edi, NCMD_RUN
    je .cmd_run
    cmp edi, NCMD_ATTACH
    je .cmd_attach
    cmp edi, NCMD_BREAK
    je .cmd_break
    cmp edi, NCMD_INFO
    je .cmd_info
    cmp edi, NCMD_NI
    je .cmd_ni
    cmp edi, NCMD_UNTIL
    je .cmd_until
    cmp edi, NCMD_FINISH
    je .cmd_finish
    cmp edi, NCMD_XREGS
    je .cmd_xregs
    cmp edi, NCMD_MAPS
    je .cmd_maps
    cmp edi, NCMD_EFFECTS
    je .cmd_effects
    cmp edi, NCMD_SYM
    je .cmd_sym
    cmp edi, NCMD_LIST
    je .cmd_list
    cmp edi, NCMD_CONTRACT
    je .cmd_contract
    cmp edi, NCMD_WATCH
    je .cmd_watch
    cmp edi, NCMD_RWATCH
    je .cmd_rwatch
    cmp edi, NCMD_AWATCH
    je .cmd_awatch
    cmp edi, NCMD_THREAD
    je .cmd_thread
    cmp edi, NCMD_HANDLE
    je .cmd_handle
    cmp edi, NCMD_CAPS
    je .cmd_caps
    jmp .done

.cmd_quit:
    mov dword [st.g_quit_flag], 1
    jmp .done

.cmd_run:
    // If target active, kill first
    cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
    je .run_parse
    lea rdi, [st.g_ctx]
    call ptc.kill_target
.run_parse:
    // Copy tokens into g_run_strbuf and build g_run_argv[]
    lea r8, [st.g_run_strbuf]
    lea r9, [st.g_run_argv]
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
    lea r9, [st.g_run_argv]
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
    lea r9, [st.g_run_argv]
    mov qword [r9 + r10 * 8], 0
    // Auto-load / verify .defogger image_hash against executable
    mov rdi, qword [st.g_run_argv]
    call cmn.verify_or_autoload_sidecar
    // Reset breakpoints for new target
    lea rdi, [st.g_ctx]
    lea rsi, [st.g_bps]
    call bpt.init
    // Save launched program path for `contract check` without explicit binary
    mov rsi, qword [st.g_run_argv]
    lea rdi, [st.g_last_prog_path]
    xor ecx, ecx
.save_prog_lp:
    cmp ecx, 255
    jae .save_prog_done
    mov al, byte [rsi + rcx]
    mov byte [rdi + rcx], al
    test al, al
    jz .save_prog_done
    inc ecx
    jmp .save_prog_lp
.save_prog_done:
    mov byte [rdi + 255], 0
    // Launch!
    lea rdi, [st.g_ctx]
    mov rsi, qword [st.g_run_argv]
    lea rdx, [st.g_run_argv]
    call ptc.launch
    test rax, rax
    js .run_fail
    // Compute ASLR/PIE load bias from /proc/<pid>/maps
    mov esi, 0x400000
    cmp dword [st.g_dfg_loaded], 0
    je .run_bias
    mov rsi, qword [st.g_dfg_view + sidecar.DefoggerView.image_org]
.run_bias:
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    call io.compute_load_bias
    mov qword [st.g_load_bias], rax
    lea rdi, [s_launched]
    call io.write_cstr
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    call cmn.print_addr_sym_prov
    call io.write_nl
    mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call cmn.print_insn_at
    jmp .done
.run_fail:
    neg rax
    push rax
    lea rdi, [s_err_run]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [cmn.s_rp]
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
    lea rdi, [st.g_ctx]
    lea rsi, [st.g_bps]
    call bpt.init
    pop rsi
    lea rdi, [st.g_ctx]
    call ptc.attach
    test rax, rax
    js .attach_fail
    lea rdi, [s_attached]
    call io.write_cstr
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    call cmn.print_addr_sym_prov
    call io.write_nl
    mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call cmn.print_insn_at
    jmp .done
.attach_fail:
    neg rax
    push rax
    lea rdi, [s_err_attach]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [cmn.s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done

.cmd_detach:
    cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    lea rdi, [st.g_ctx]
    call ptc.detach
    lea rdi, [cmn.s_detached]
    call io.write_cstr
    jmp .done

.cmd_kill:
    cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    lea rdi, [st.g_ctx]
    call ptc.kill_target
    lea rdi, [cmn.s_killed_ok]
    call io.write_cstr
    jmp .done

.cmd_break:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 0], rax
    lea rdi, [st.g_ctx]
    mov rsi, rax
    call bpt.add_sw
    test rdx, rdx
    jz .err_bp
    mov qword [rsp + 8], rax    // bp_id
    // Check optional "if <reg> <op> <imm>" condition
    lea rdi, [st.g_ctx]
    mov rsi, rax
    call bpt.find_by_id
    test rax, rax
    jz .br_pr
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rax
    call cmn.parse_cond_clause
    test rax, rax
    jns .br_pr
    // Bad condition syntax -> delete newly added BP and report usage error
    lea rdi, [st.g_ctx]
    mov rsi, qword [rsp + 8]
    call bpt.delete_bp
    jmp .err_usage
.br_pr:
    lea rdi, [cmn.s_bp_set]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call cmn.print_addr_sym_prov
    call io.write_nl
    jmp .done

.cmd_hbreak:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 0], rax
    lea rdi, [st.g_ctx]
    mov rsi, rax
    call bpt.add_hw
    test rdx, rdx
    jz .err_hbp
    mov qword [rsp + 8], rax    // bp_id
    lea rdi, [st.g_ctx]
    mov rsi, rax
    call bpt.find_by_id
    test rax, rax
    jz .hbr_pr
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rax
    call cmn.parse_cond_clause
    test rax, rax
    jns .hbr_pr
    lea rdi, [st.g_ctx]
    mov rsi, qword [rsp + 8]
    call bpt.delete_bp
    jmp .err_usage
.hbr_pr:
    lea rdi, [cmn.s_hbp_set]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call cmn.print_addr_sym_prov
    call io.write_nl
    jmp .done

.cmd_delete:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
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
    lea rdi, [st.g_ctx]
    mov rsi, rax
    call bpt.delete_bp
    test rax, rax
    jz .err_del
    lea rdi, [cmn.s_bp_del]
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
    call cmn.tok_is
    test rax, rax
    jnz .cmd_info_break
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_contract]
    call cmn.tok_is
    test rax, rax
    jnz .cmd_info_contract
    mov rdi, r14
    mov rsi, r15
    lea rdx, [cmn.c_threads]
    call cmn.tok_is
    test rax, rax
    jnz .cmd_info_threads
    jmp .err_usage

.cmd_info_threads:
    mov eax, dword [st.g_dfg_loaded]
    mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
    jne .it_cpu
    cmp dword [st.g_gpu_ent + gent.GpuEntityTable.wave_count], 0
    je .err_notgt
    jmp .it_gpu
.it_cpu:
    xor ebx, ebx                // idx 0..MAX_THREADS-1
    xor r14d, r14d              // 1-based display number
.it_lp:
    cmp ebx, kapi.MAX_THREADS
    jae .it_gpu
    lea r15, [st.g_threads]
    imul rax, rbx, kapi.ThreadEntry.SIZE
    add r15, rax
    cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_FREE
    je .it_nx
    inc r14d
    cmp dword [st.g_gpu_ent + gent.GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
    je .it_nocur
    mov eax, dword [r15 + kapi.ThreadEntry.tid]
    cmp eax, dword [st.g_ctx + kapi.TargetCtx.pid]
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
    call cmn.print_addr_sym_prov
    call io.write_nl
.it_nx:
    inc ebx
    jmp .it_lp
.it_gpu:
    lea rdi, [st.g_wave_ctx]
    call wi.wave_print_threads
    jmp .done

.cmd_info_contract:
    cmp dword [st.g_dfg_loaded], 0
    je .err_nodfg
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    cmp rdx, 127
    jae .err_usage
    mov r14, rax
    mov r15, rdx
    lea rdi, [st.g_dec_buf]
    mov rsi, r14
    mov rdx, r15
    call mem.copy
    lea r8, [st.g_dec_buf]
    mov byte [r8 + r15], 0
    lea rdi, [st.g_dfg_view]
    mov rsi, r8
    call sidecar.contract_by_name
    test rax, rax
    jz .err_nocontract
    mov rbx, rax                // Contract*
    lea rdi, [s_ct_hdr]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    lea rdi, [cmn.s_colon_nl]
    call io.write_cstr
    // inputs
    lea rdi, [s_ct_in]
    call io.write_cstr
    mov rdi, qword [rbx + sidecar.CT_IN_GP]
    xor esi, esi
    call cmn.print_gp_mask
    call io.write_nl
    // outputs
    lea rdi, [s_ct_out]
    call io.write_cstr
    mov rdi, qword [rbx + sidecar.CT_OUT_GP]
    xor esi, esi
    call cmn.print_gp_mask
    call io.write_nl
    // clobbers
    lea rdi, [s_ct_clob]
    call io.write_cstr
    mov rdi, qword [rbx + sidecar.CT_CLOB_GP]
    mov esi, dword [rbx + sidecar.CT_FLAGS]
    and esi, 1                  // bit 0 = CLOB_FLAGS
    call cmn.print_gp_mask
    call io.write_nl
    // stack_max
    lea rdi, [s_ct_smax]
    call io.write_cstr
    mov eax, dword [rbx + sidecar.CT_FLAGS]
    bt eax, 1                   // HAS_STACK_MAX
    jnc .ic_smax_unspec
    mov rdi, qword [rbx + sidecar.CT_STACK_MAX]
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
    mov eax, dword [rbx + sidecar.CT_FLAGS]
    bt eax, 2                   // HAS_STACK_NET
    jnc .ic_snet_unspec
    mov rdi, qword [rbx + sidecar.CT_STACK_NET]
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
    lea r15, [st.g_bps]
    imul rdx, rbx, kapi.BpEntry.SIZE
    add r15, rdx
    mov eax, dword [r15 + kapi.BpEntry.kind]
    test eax, eax
    jz .ib_next
    inc r14d
    lea rdi, [cmn.s_hash]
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
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call cmn.print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.watch_len]
    call io.write_dec64
    jmp .ib_hits
.ib_range:
    lea rdi, [s_ib_range]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call cmn.print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.watch_len]
    call io.write_dec64
    jmp .ib_hits
.ib_sw:
    lea rdi, [s_ib_sw]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call cmn.print_addr_sym_prov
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
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call cmn.print_addr_sym_prov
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
    lea rdi, [cmn.s_no_bps]
    call io.write_cstr
    jmp .done

.cmd_cont:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    lea rdi, [st.g_ctx]
    call ptc.cont
    call cmn.print_stop_status
    jmp .done

.cmd_si:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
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
    lea rdi, [st.g_ctx]
    call ptc.step_one
    dec qword [rsp + 0]
    jz .si_done
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    je .si_lp
.si_done:
    call cmn.print_stop_status
    jmp .done

.cmd_ni:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 15
    call cmn.read_mem_clean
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
    call cmn.run_to_temp_bp
    call cmn.print_stop_status
    jmp .done
.ni_step:
    lea rdi, [st.g_ctx]
    call ptc.step_one
    call cmn.print_stop_status
    jmp .done

.cmd_until:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .err_sym
    mov rdi, rax
    call cmn.run_to_temp_bp
    call cmn.print_stop_status
    jmp .done

.cmd_finish:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 64]         // UserRegsX64
    call ptc.get_regs
    test rax, rax
    js .fin_unknown
    mov r14, qword [rsp + 64 + pt.UserRegsX64.rip]
    // Decode current instruction to check if at RET
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 15
    call cmn.read_mem_clean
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
    // Check if at exact symbol entry (offset == 0) via .defogger or --map
    mov r15, r14
    sub r15, qword [st.g_load_bias]
    cmp dword [st.g_dfg_loaded], 0
    je .fin_map_sym
    lea rdi, [st.g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .fin_map_sym
    mov rcx, qword [rax + sidecar.SYM_ADDR]
    cmp rcx, r15
    je .fin_from_rsp
    add rcx, qword [st.g_load_bias]
    mov rdi, rcx
    jmp .fin_chk_prol
.fin_map_sym:
    lea rdi, [st.g_symtab]
    mov rsi, r15
    call sym.find_by_addr
    test rax, rax
    jz .fin_unknown
    test rdx, rdx
    jz .fin_from_rsp
    mov rdi, qword [rax + kapi.SymEntry.addr]
    add rdi, qword [st.g_load_bias]
.fin_chk_prol:
    // Check if prologue starts with push rbp (0x55)
    lea rsi, [rsp + 480]
    mov edx, 1
    call cmn.read_mem_clean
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
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    lea rdx, [rsp + 480]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .fin_unreadable
    mov r15, qword [rsp + 480]  // return address
    // Verify return address is readable
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    mov rsi, r15
    lea rdx, [rsp + 488]
    mov ecx, 1
    call tmem.read_mem
    cmp rax, 1
    jne .fin_unreadable
    mov rdi, r15
    call cmn.run_to_temp_bp
    call cmn.print_stop_status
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
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    call ptc.print_regs
    jmp .done

.cmd_xregs:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    lea rsi, [st.g_xstate_buf]
    mov edx, 4096
    call xst.fetch_xstate
    test rax, rax
    js .err_xregs
    lea rdi, [st.g_xlayout]
    lea rsi, [st.g_xstate_buf]
    mov rdx, rax
    call xst.print_xstate
    jmp .done
.err_xregs:
    lea rdi, [s_err_xregs]
    call io.write_cstr
    jmp .done

.cmd_x:
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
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
    call cmn.resolve_addr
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
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    mov rsi, qword [rsp + 16]
    lea rdx, [st.g_mem_buf]
    call tmem.read_mem
    test rax, rax
    js .x_fault
    mov qword [rsp + 32], rax   // got_bytes
    // Print header: "0x<addr>:"
    mov rdi, qword [rsp + 16]
    call io.write_hex64
    lea rdi, [cmn.s_colon_sp]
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
    lea rdi, [cmn.s_sp]
    call io.write_cstr
.x_no_sp:
    lea r8, [st.g_mem_buf]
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
    lea r8, [st.g_mem_buf]
    mov edi, dword [r8 + r14]
    call io.write_hex32
    jmp .x_next
.x_b2:
    lea rdi, [s_0x]
    call io.write_cstr
    lea r8, [st.g_mem_buf]
    movzx edi, byte [r8 + r14 + 1]
    call io.write_hex8
    lea r8, [st.g_mem_buf]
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
    lea rdi, [cmn.s_partial_1]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_dec64
    lea rdi, [cmn.s_slash]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [cmn.s_partial_2]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    add rdi, qword [rsp + 32]
    call io.write_hex64
    call io.write_nl
    jmp .done
.x_fault:
    lea rdi, [cmn.s_err_mem]
    call io.write_cstr
    jmp .done

.cmd_maps:
    cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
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
    mov rdi, qword [st.g_xlayout + kapi.XstateLayout.xcr0_enabled]
    call io.write_hex64
    lea rdi, [s_caps_xsz]
    call io.write_cstr
    mov edi, dword [st.g_xlayout + kapi.XstateLayout.std_size]
    call io.write_dec64
    lea rdi, [cmn.s_rp]
    call io.write_cstr
    call io.write_nl
    lea rdi, [s_caps_tail]
    call io.write_cstr
    cmp dword [st.g_ctx + kapi.TargetCtx.amd_bpext], 0
    je .caps_nobpext
    lea rdi, [s_caps_bpext_yes]
    jmp .caps_pr_bpext
.caps_nobpext:
    lea rdi, [s_caps_bpext_no]
.caps_pr_bpext:
    call io.write_cstr
    jmp .done

.cmd_effects:
    mov eax, dword [st.g_ledger + kapi.EffectLedger.count]
    test eax, eax
    jz .eff_empty
    xor ebx, ebx
.eff_lp:
    cmp ebx, dword [st.g_ledger + kapi.EffectLedger.count]
    jae .done
    lea rdi, [st.g_ledger]
    mov esi, ebx
    call eff.get
    test rdx, rdx
    jz .done
    mov r15, rax
    lea rdi, [cmn.s_hash]
    call io.write_cstr
    mov edi, dword [r15 + kapi.EffectEntry.seq]
    call io.write_dec64
    lea rdi, [cmn.s_sp]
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
    // Name lookup (unified .defogger / --map via resolve_addr)
    mov rdi, r14
    mov rsi, r15
    call cmn.resolve_addr
    test rdx, rdx
    jz .err_sym
    mov rdi, rax
    call io.write_hex64
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    call io.write_nl
    jmp .done
.sym_by_addr:
    mov rdi, rax
    call cmn.print_addr_sym_prov
    call io.write_nl
    jmp .done
.sym_list_all:
    cmp dword [st.g_dfg_loaded], 0
    je .sym_list_map
    mov r14, qword [st.g_dfg_view + sidecar.DefoggerView.syms_cnt]
    test r14, r14
    jz .sym_none
    xor ebx, ebx
.sl_klp:
    cmp rbx, r14
    jae .done
    mov r15, qword [st.g_dfg_view + sidecar.DefoggerView.syms_ptr]
    imul rdx, rbx, sidecar.DFG_SYM_SZ
    add r15, rdx
    mov rdi, qword [r15 + sidecar.SYM_ADDR]
    add rdi, qword [st.g_load_bias]
    call io.write_hex64
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    lea rdi, [st.g_dfg_view]
    mov esi, dword [r15 + sidecar.SYM_QUAL_STR]
    call sidecar.get_string
    test rax, rax
    jz .sl_knx
    mov rdi, rax
    call io.write_cstr
.sl_knx:
    call io.write_nl
    inc rbx
    jmp .sl_klp
.sym_list_map:
    mov r14d, dword [st.g_symtab + kapi.SymTable.count]
    test r14d, r14d
    jz .sym_none
    xor ebx, ebx
.sl_lp:
    cmp ebx, r14d
    jae .done
    lea r15, [st.g_syms]
    imul rdx, rbx, kapi.SymEntry.SIZE
    add r15, rdx
    mov rdi, qword [r15 + kapi.SymEntry.addr]
    add rdi, qword [st.g_load_bias]
    call io.write_hex64
    lea rdi, [cmn.s_sp]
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
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    lea rdi, [s_pc]
    call io.write_cstr
    mov rdi, r14
    call cmn.print_addr_sym_prov
    call io.write_nl
    // Print source line if available (.defogger or --list)
    mov r15, r14
    sub r15, qword [st.g_load_bias]
    cmp dword [st.g_dfg_loaded], 0
    je .where_list
    lea rdi, [st.g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.addr_to_range
    test rax, rax
    jz .where_bytes
    mov rbx, rax
    mov eax, dword [rbx + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .where_bytes
    cmp rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .where_bytes
    mov ecx, dword [rbx + sidecar.RNG_LINE]
    test ecx, ecx
    jz .where_bytes
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov rdi, rax
    mov esi, dword [rbx + sidecar.RNG_LINE]
    mov edx, 1                  // single line
    call cmn.print_file_lines
    jmp .where_bytes
.where_list:
    lea rdi, [st.g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .where_bytes
    lea rdi, [st.g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rdx, rdx
    jz .where_bytes
    mov r15, rax
    lea rdi, [cmn.s_src_pfx]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.src_len]
    call io.write_str
    call io.write_nl
.where_bytes:
    // Show decoded instruction + raw bytes at PC
    mov rdi, r14
    mov esi, 1
    call cmn.print_insn_at
    mov rdi, r14
    lea rsi, [st.g_mem_buf]
    mov edx, 16
    call cmn.read_mem_clean
    test rax, rax
    jle .done
    lea rdi, [st.g_mem_buf]
    mov rsi, rax
    lea rdx, [st.g_dec_buf]
    mov ecx, 255
    call dec.format_raw_bytes
    push rax
    lea rdi, [cmn.s_bytes_pfx]
    call io.write_cstr
    lea rdi, [st.g_dec_buf]
    pop rsi
    call io.write_str
    call io.write_nl
    jmp .done

.cmd_list:
    // Optional arg: file:line OR addr/sym; default to last_rip
    mov r14, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .list_lookup
    mov r14, rax                // tok
    mov r15, rdx                // len
    // Check file:line first if .defogger is loaded
    cmp dword [st.g_dfg_loaded], 0
    je .list_resolve_any
    mov rdi, r14
    mov rsi, r15
    call clip.parse_file_line
    test r8, r8
    jz .list_resolve_any
    // Direct file:line listing from .defogger FILES + disk
    mov qword [rsp + 0], rcx    // line_num
    mov rdi, rax
    mov rsi, rdx
    call cmn.dfg_find_file_id
    test rdx, rdx
    jz .list_none
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov rdi, rax
    mov rsi, qword [rsp + 0]
    xor edx, edx                // window mode
    call cmn.print_file_lines
    test rax, rax
    jnz .done
    jmp .list_none
.list_resolve_any:
    mov rdi, r14
    mov rsi, r15
    call cmn.resolve_addr
    test rdx, rdx
    jz .err_sym
    mov r14, rax
.list_lookup:
    mov r15, r14
    sub r15, qword [st.g_load_bias]
    cmp dword [st.g_dfg_loaded], 0
    je .list_provtab
    lea rdi, [st.g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.addr_to_range
    test rax, rax
    jz .list_none
    mov rbx, rax
    mov eax, dword [rbx + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .list_none
    cmp rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .list_none
    mov ecx, dword [rbx + sidecar.RNG_LINE]
    test ecx, ecx
    jz .list_none
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov rdi, rax
    mov esi, dword [rbx + sidecar.RNG_LINE]
    xor edx, edx
    call cmn.print_file_lines
    test rax, rax
    jnz .done
    jmp .list_none
.list_provtab:
    lea rdi, [st.g_provtab]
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
    mov eax, dword [st.g_provtab + kapi.ProvTable.count]
    cmp r14, rax
    jbe .ls_lp
    mov r14, rax
.ls_lp:
    cmp rbx, r14
    jae .done
    lea rdi, [st.g_provtab]
    mov rsi, rbx
    call prov.get_entry
    test rdx, rdx
    jz .done
    mov r12, rax
    // Marker "=>" if current entry
    cmp rbx, r15
    jne .ls_nomark
    lea rdi, [cmn.s_mark_cur]
    jmp .ls_pmark
.ls_nomark:
    lea rdi, [cmn.s_mark_sp]
.ls_pmark:
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.addr]
    call io.write_hex64
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r12 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [cmn.s_colon]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ProvEntry.line_num]
    call io.write_dec64
    lea rdi, [cmn.s_bar]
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
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [st.g_ctx + kapi.TargetCtx.last_rip]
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
    call cmn.resolve_addr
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
    sub r15, qword [st.g_load_bias]
    cmp dword [st.g_dfg_loaded], 0
    je .disas_map_sym
    lea rdi, [st.g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .disas_dfg_prov
    cmp qword [rax + sidecar.SYM_ADDR], r15
    jne .disas_dfg_prov
    mov esi, dword [rax + sidecar.SYM_QUAL_STR]
    lea rdi, [st.g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .disas_dfg_prov
    mov rdi, rax
    call io.write_cstr
    lea rdi, [cmn.s_colon_nl]
    call io.write_cstr
.disas_dfg_prov:
    lea rdi, [st.g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.addr_to_range
    test rax, rax
    jz .disas_insn
    mov r15, rax
    mov eax, dword [r15 + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .disas_insn
    mov ecx, dword [r15 + sidecar.RNG_LINE]
    test ecx, ecx
    jz .disas_insn
    cmp rcx, qword [rsp + 8]
    jne .disas_kpr_src
    cmp rax, qword [rsp + 16]
    je .disas_insn
.disas_kpr_src:
    mov qword [rsp + 8], rcx
    mov qword [rsp + 16], rax
    cmp rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .disas_insn
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rax]
    lea rdi, [st.g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .disas_insn
    push rax
    lea rdi, [cmn.s_semi_sp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    lea rdi, [cmn.s_colon]
    call io.write_cstr
    mov edi, dword [r15 + sidecar.RNG_LINE]
    call io.write_dec64
    call io.write_nl
    jmp .disas_insn
.disas_map_sym:
    lea rdi, [st.g_symtab]
    mov rsi, r15
    call sym.find_by_addr
    test rax, rax
    jz .disas_prov
    test rdx, rdx
    jnz .disas_prov
    mov rdi, qword [rax + kapi.SymEntry.name_ptr]
    mov esi, dword [rax + kapi.SymEntry.name_len]
    call io.write_str
    lea rdi, [cmn.s_colon_nl]
    call io.write_cstr
.disas_prov:
    // Print source annotation when file:line changes
    lea rdi, [st.g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .disas_insn
    lea rdi, [st.g_provtab]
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
    lea rdi, [cmn.s_semi_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [cmn.s_colon]
    call io.write_cstr
    mov edi, dword [r15 + kapi.ProvEntry.line_num]
    call io.write_dec64
    cmp dword [r15 + kapi.ProvEntry.src_len], 0
    je .disas_src_nl
    lea rdi, [cmn.s_bar]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.src_len]
    call io.write_str
.disas_src_nl:
    call io.write_nl
.disas_insn:
    xor esi, esi
    cmp r14, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    jne .disas_call
    mov esi, 1
.disas_call:
    mov rdi, r14
    call cmn.print_insn_at
    test rax, rax
    jnz .disas_adv
    // Check if memory unreadable -> stop
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 1
    call cmn.read_mem_clean
    test rax, rax
    jle .done
    mov eax, 1
.disas_adv:
    add r14, rax
    dec qword [rsp + 0]
    jmp .disas_lp

.cmd_contract:
    // contract check <sym>
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    cmp dword [st.g_dfg_loaded], 0
    je .err_nodfg
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [cmn.c_check]
    call cmn.tok_is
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
    lea rdi, [st.g_dec_buf]
    mov rsi, rax
    call mem.copy
    mov rdx, qword [rsp + 8]
    lea r8, [st.g_dec_buf]
    mov byte [r8 + rdx], 0
    // Look up symbol and contract in .defogger
    lea rdi, [st.g_dfg_view]
    mov rsi, r8
    call sidecar.find_sym_by_name
    test rax, rax
    jz .err_sym
    mov r14, rax                // Symbol*
    lea rdi, [st.g_dfg_view]
    mov rsi, r14
    call sidecar.contract_by_sym
    test rax, rax
    jnz .cc_have_ct
    lea rdi, [st.g_dfg_view]
    lea rsi, [st.g_dec_buf]
    call sidecar.contract_by_name
    test rax, rax
    jz .err_nocontract
.cc_have_ct:
    mov qword [rsp + 16], rax   // Contract*
    mov r15, qword [r14 + sidecar.SYM_ADDR]
    add r15, qword [st.g_load_bias] // entry_va
    // Run to entry_va if not already there
    cmp r15, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    je .cc_at_entry
    mov rdi, r15
    call cmn.run_to_temp_bp
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .cc_aborted
    cmp r15, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    jne .cc_aborted
.cc_at_entry:
    // Snapshot entry registers into [rsp+64..279]
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 64]
    call ptc.get_regs
    test rax, rax
    js .cc_aborted
    // Read return address at [entry_rsp]
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
    lea rdx, [rsp + 480]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .fin_unreadable
    mov r15, qword [rsp + 480]  // ret_addr
    // Run to ret_addr via temp BP
    mov rdi, r15
    call cmn.run_to_temp_bp
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .cc_aborted
    cmp r15, qword [st.g_ctx + kapi.TargetCtx.last_rip]
    jne .cc_aborted
    // Snapshot exit registers into [rsp+512..727]
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 512]
    call ptc.get_regs
    test rax, rax
    js .cc_aborted

    // Compare preserved GP registers (not in outputs | clobbers | rsp)
    mov rbx, qword [rsp + 16]   // Contract*
    mov r14, qword [rbx + sidecar.CT_OUT_GP]
    or r14, qword [rbx + sidecar.CT_CLOB_GP]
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
    lea rax, [cmn.tbl_gp_names]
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
    lea rdi, [cmn.s_rp]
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
    mov eax, dword [rbx + sidecar.CT_FLAGS]
    bt eax, 2                   // HAS_STACK_NET
    jnc .cc_summary
    mov r9, qword [rbx + sidecar.CT_STACK_NET]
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
    lea rdi, [cmn.s_rp]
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
    lea rdi, [cmn.s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done
.cc_fail:
    lea rdi, [s_cc_fail]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [cmn.s_sp_lp]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [s_cc_fail2]
    call io.write_cstr
    jmp .done
.cc_aborted:
    lea rdi, [s_cc_abort]
    call io.write_cstr
    call cmn.print_stop_status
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
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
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
    lea rdi, [st.g_ctx]
    mov rsi, qword [rsp + 0]    // kind
    mov rdx, qword [rsp + 8]    // addr
    mov rcx, qword [rsp + 16]   // len
    call bpt.add_watch
    test rdx, rdx
    jnz .wc_err
    push rax
    lea rdi, [cmn.s_watch_set]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call cmn.print_addr_sym_prov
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
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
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
    lea rax, [st.g_threads]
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
    mov dword [st.g_ctx + kapi.TargetCtx.pid], eax
    mov rcx, qword [r12 + kapi.ThreadEntry.last_rip]
    mov qword [st.g_ctx + kapi.TargetCtx.last_rip], rcx
    lea rdi, [cmn.s_thr_sw]
    call io.write_cstr
    mov edi, r15d
    call io.write_dec64
    lea rdi, [s_thr_tid]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ThreadEntry.tid]
    call io.write_dec64
    lea rdi, [cmn.s_at]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ThreadEntry.last_rip]
    call cmn.print_addr_sym_prov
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
    call cmn.parse_sig_num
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
    call cmn.tok_is
    test rax, rax
    jnz .hdl_pass
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [c_nopass]
    call cmn.tok_is
    test rax, rax
    jz .err_usage
    lea rax, [st.g_sig_policy]
    mov byte [rax + r14], 1
    lea rdi, [s_hdl_sig]
    call io.write_cstr
    mov rdi, r14
    call io.write_dec64
    lea rdi, [s_hdl_nopass]
    call io.write_cstr
    jmp .done
.hdl_pass:
    lea rax, [st.g_sig_policy]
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
    lea rdi, [cmn.s_err_usage]
    call io.write_cstr
    jmp .done
.err_notgt:
    lea rdi, [cmn.s_err_notgt]
    call io.write_cstr
    jmp .done
.err_sym:
    lea rdi, [cmn.s_err_sym]
    call io.write_cstr
    jmp .done
.err_bp:
    lea rdi, [cmn.s_err_bp]
    call io.write_cstr
    jmp .done
.err_hbp:
    lea rdi, [cmn.s_err_hbp]
    call io.write_cstr
    jmp .done
.err_del:
    lea rdi, [cmn.s_err_del]
    call io.write_cstr
    jmp .done
.err_nodfg:
    lea rdi, [s_err_nodfg]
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

// ============================================================================
// Wave 3: Kscript Callbacks, Uniform Target Handlers, & Declarative Command Table
// ============================================================================

// ---- Thin Native-Only Command Wrappers ----
cmd_run:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_RUN
    call exec_native_cmd
    xor eax, eax
    ret

cmd_attach:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_ATTACH
    call exec_native_cmd
    xor eax, eax
    ret

cmd_ni:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_NI
    call exec_native_cmd
    xor eax, eax
    ret

cmd_until:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_UNTIL
    call exec_native_cmd
    xor eax, eax
    ret

cmd_finish:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_FINISH
    call exec_native_cmd
    xor eax, eax
    ret

cmd_xregs:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_XREGS
    call exec_native_cmd
    xor eax, eax
    ret

cmd_effects:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_EFFECTS
    call exec_native_cmd
    xor eax, eax
    ret

cmd_sym:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_SYM
    call exec_native_cmd
    xor eax, eax
    ret

cmd_handle:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_HANDLE
    call exec_native_cmd
    xor eax, eax
    ret

// ============================================================================
// Wave 4 Unified Subsystem Command Handlers
// ============================================================================

end
