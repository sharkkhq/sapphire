// tools/defogger/commands/native.asm — Native ptrace command engine (exec_native_cmd) and native-only command trampolines
// Regions: rodata, text

import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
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
import "defogger/target/linux/session.asm" as session
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/backtrace.asm" as trace
import "defogger/core/pe.asm" as pe
import "defogger/core/annot.asm" as annot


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
NCMD_LOCALS   = 20
NCMD_HBREAK   = 21
NCMD_TBREAK   = 22
NCMD_THBREAK  = 23
NCMD_TRACEPOINT = 24
NCMD_ENABLE   = 25
NCMD_DISABLE  = 26

if_arch x86_64
	contract exec_native_cmd
		inputs    rdi, rsi, rdx, rcx, r8
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10016
		stack_net 0
	end
	contract cmd_run
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_attach
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_ni
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_until
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_finish
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_xregs
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_effects
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_sym
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_jit_sym
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1024
		stack_net 0
	end
	contract _print_sym_json
		inputs    rdi, rsi, rdx, rcx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 144
		stack_net 0
	end
	contract _print_sym_tsv
		inputs    rdi, rsi, rdx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end
	contract cmd_threads
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10064
		stack_net 0
	end
	contract cmd_handle
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract cmd_locals
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
end

region rodata, align=8
c_break:       byte "break", 0
c_contract:    byte "contract", 0
c_locals:      byte "locals", 0
c_pass:        byte "pass", 0
c_nopass:      byte "nopass", 0
s_0x:          byte "0x", 0
s_fin_unknown: byte "cannot determine return address (no frame pointer and not at function entry/ret)\n", 0
s_fin_unread:  byte "cannot determine return address (saved return address unreadable)\n", 0
s_fin_invalid: byte "cannot determine return address (expected executable code following a call)\n", 0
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
s_j_syms:      byte "{\"symbols\":[", 0
s_h_syms_tsv:  byte "addr\tname\n", 0
s_j_sym_pre:   byte "{\"addr\":\"", 0
s_j_sym_name:  byte "\",\"name\":", 0
s_j_sym_name2: byte "{\"name\":", 0
s_j_sym_addr:  byte ",\"addr\":\"", 0
s_j_end_arr:   byte "]}\n", 0
s_tab:         byte 9, 0
s_comma1:      byte 44, 0
s_quote:       byte 34, 0
s_rbrace:      byte 125, 0
s_true_j:      byte "true", 0
s_false_j:     byte "false", 0
s_j_ib:        byte "{\"hw_slots_used\":", 0
s_j_ib_free:   byte ",\"hw_slots_free\":", 0
s_j_ib_arr:    byte ",\"breakpoints\":[", 0
s_j_ib_id:     byte "{\"id\":", 0
s_j_ib_kind:   byte ",\"kind\":", 0
s_j_ib_addr:   byte ",\"addr\":\"", 0
s_j_ib_hits:   byte ",\"hits\":", 0
s_j_ib_en:     byte ",\"enabled\":", 0
s_j_ib_slot:   byte ",\"slot\":", 0
s_j_ib_tp:     byte ",\"tracepoint\":", 0
s_j_ib_os:     byte ",\"oneshot\":", 0
s_h_ib_tsv:    byte "id\tkind\taddr\thits\tslot\tenabled\ttracepoint\n", 0
s_kind_sw:     byte "sw", 0
s_kind_hw:     byte "hw", 0
s_kind_watch:  byte "watch", 0
s_kind_range:  byte "range_watch", 0
s_j_thr:       byte "{\"threads\":[", 0
s_j_thr_id:    byte "{\"id\":", 0
s_j_thr_tid:   byte ",\"tid\":", 0
s_j_thr_rip:   byte ",\"rip\":\"", 0
s_j_thr_cur:   byte ",\"current\":", 0
s_h_thr_tsv:   byte "id\ttid\trip\tcurrent\n", 0
s_ib_sw:       byte " sw ", 0
s_ib_orig:     byte " orig=0x", 0
s_ib_hw:       byte " hw dr", 0
s_ib_hw_dis:   byte " hw disabled", 0
s_ib_watch:    byte " watch dr", 0
s_ib_range:    byte " range_watch ", 0
s_ib_len:      byte " len=", 0
s_ib_hits:     byte " hits=", 0
s_ib_hw_slots: byte "hw slots: ", 0
s_ib_used4:    byte "/4 used\n", 0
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
s_err_hw_slots_full: byte "error: all 4 hardware breakpoint/watchpoint slots (DR0..DR3) are in use — delete or disable one first\nerror: no free hardware debug register slots\n", 0
s_tp_set:      byte "tracepoint ", 0
s_tbreak_set:  byte "tbreak ", 0
s_thbreak_set: byte "thbreak ", 0
s_bp_actions_set: byte "actions set on breakpoint ", 0
s_en_ok:       byte "enabled ", 0
s_dis_ok:      byte "disabled ", 0
s_en_err_slots: byte "error: all 4 hardware breakpoint/watchpoint slots (DR0..DR3) are in use — delete or disable one first\n", 0
s_en_err_io:   byte "error: failed to toggle breakpoint\n", 0
s_ib_disabled: byte " disabled", 0
s_ib_oneshot:  byte " one-shot", 0
s_ib_tp:       byte " tracepoint", 0
s_ib_actions:  byte " actions", 0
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
s_jitsym_loaded: byte "loaded ", 0
s_jitsym_from:   byte " JIT symbols from ", 0
s_jitsym_open:   byte "error: failed to read JIT perf map: ", 0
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
s_err_busy: byte "error: detach the current target first", 10, 0
s_err_attach:  byte "error: attach failed (errno ", 0
s_err_nomatch: byte "error: no process matching: ", 0
s_err_ambiguous: byte "error: multiple processes match; attach by PID", 10, 0
s_matched_pid: byte "matched pid ", 0
s_err_maps:    byte "error: failed to read /proc/<pid>/maps\n", 0
s_err_xregs:   byte "error: failed to read xstate registers\n", 0
s_loc_hdr:      byte "locals ", 0
s_loc_none:     byte "no hydro locals in provenance\n", 0
s_loc_sym_none: byte "no hydro locals for symbol\n", 0
s_loc_ind:      byte "  ", 0
s_loc_q:        byte "?", 0
s_loc_param:    byte " [param]", 0
s_loc_mut:      byte " [mut]", 0
s_loc_prom:     byte " [promoted]", 0
s_loc_at:       byte " @ ", 0
s_loc_sp:       byte "[sp", 0
s_loc_plus:     byte "+", 0
s_loc_rb:       byte "]", 0
s_loc_abis:     byte "abi.s", 0
s_loc_abiarg:   byte "abi.arg", 0
s_loc_eq:       byte " = ", 0
s_loc_unread:   byte " = <unreadable>", 0
tbl_abis_uoff:
	word pt.UserRegsX64.rbx, pt.UserRegsX64.rbp, pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14
tbl_abiarg_uoff:
	word pt.UserRegsX64.rdi, pt.UserRegsX64.rsi, pt.UserRegsX64.rdx, pt.UserRegsX64.rcx, pt.UserRegsX64.r8, pt.UserRegsX64.r9
end

region text, align=16
contract _bp_kind_name
	inputs    rdi
	outputs   rax
	clobbers  flags
	stack_max 0
	stack_net 0
end
_bp_kind_name:
	mov eax, edi
	cmp eax, kapi.BP_SW
	je .sw
	cmp eax, kapi.BP_HW_EXEC
	je .hw
	cmp eax, kapi.BP_PERF_RANGE
	je .rng
	lea rax, [s_kind_watch]
	ret
.sw:
	lea rax, [s_kind_sw]
	ret
.hw:
	lea rax, [s_kind_hw]
	ret
.rng:
	lea rax, [s_kind_range]
	ret

_print_sym_json:
	frame save rbx, r12, r13, r14, align 16
		mov rbx, rdi
		mov r12, rsi
		mov r13, rdx
		mov r14, rcx
		test r14, r14
		jz .nc
		lea rdi, [s_comma1]
		call io.write_cstr
	.nc:
		lea rdi, [s_j_sym_pre]
		call io.write_cstr
		mov rdi, rbx
		call io.write_hex64
		lea rdi, [s_j_sym_name]
		call io.write_cstr
		test r12, r12
		jz .noname
		mov rdi, r12
		mov rsi, r13
		call cmn.json_str
		jmp .close
	.noname:
		sub rsp, 16
		mov byte [rsp], '"'
		mov byte [rsp + 1], '"'
		mov rdi, rsp
		mov esi, 2
		call io.write_str
		add rsp, 16
	.close:
		lea rdi, [s_rbrace]
		call io.write_cstr
	end
	ret

_print_sym_tsv:
	frame save rbx, r12, r13, align 16
		mov rbx, rdi
		mov r12, rsi
		mov r13, rdx
		mov rdi, rbx
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		test r12, r12
		jz .nl
		mov rdi, r12
		mov rsi, r13
		call cmn.tsv_str
	.nl:
		call io.write_nl
	end
	ret

exec_native_cmd:
	frame save rbx, r12, r13, r14, r15, locals(scratch: u8[768]), align 16
		// [rsp+0..63]=locals, [rsp+64..287]=UserRegsX64(216B), [rsp+288..479]=X86Insn(192B), [rsp+480..511]=scratch, [rsp+512..735]=exit_regs(216B)
		mov rbx, rsi                // rest_ptr (args_ptr)
		mov r13, rdx                // line_end (args_end)
		mov r14, rcx                // tok_ptr
		mov r15, r8                 // tok_len
		mov edi, edi
		do native
			let cmd @ rdi
			match cmd
				when NCMD_RUN goto .cmd_run
				when NCMD_ATTACH goto .cmd_attach
				when NCMD_BREAK goto .cmd_break
				when NCMD_INFO goto .cmd_info
				when NCMD_NI goto .cmd_ni
				when NCMD_UNTIL goto .cmd_until
				when NCMD_FINISH goto .cmd_finish
				when NCMD_XREGS goto .cmd_xregs
				when NCMD_MAPS goto .cmd_maps
				when NCMD_EFFECTS goto .cmd_effects
				when NCMD_SYM goto .cmd_sym
				when NCMD_LIST goto .cmd_list
				when NCMD_CONTRACT goto .cmd_contract
				when NCMD_WATCH goto .cmd_watch
				when NCMD_RWATCH goto .cmd_rwatch
				when NCMD_AWATCH goto .cmd_awatch
				when NCMD_THREAD goto .cmd_thread
				when NCMD_HANDLE goto .cmd_handle
				when NCMD_CAPS goto .cmd_caps
				when NCMD_LOCALS goto .cmd_locals
				when NCMD_HBREAK goto .cmd_hbreak
				when NCMD_TBREAK goto .cmd_tbreak
				when NCMD_THBREAK goto .cmd_thbreak
				when NCMD_TRACEPOINT goto .cmd_tracepoint
				when NCMD_ENABLE goto .cmd_enable
				when NCMD_DISABLE goto .cmd_disable
				else
					jmp .done
			end
		end

	.cmd_quit:
		mov dword [st.g_quit_flag], 1
		jmp .done

	.cmd_run:
		// Never replace an attached process implicitly.
		cmp dword [st.g_ctx + kapi.TargetCtx.cleanup_only], 0
		jne .busy
		cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
		je .run_parse
		cmp dword [st.g_ctx + kapi.TargetCtx.attached], 0
		jne .busy
		lea rdi, [st.g_ctx]
		call ptc.kill_target
	.run_parse:
		mov r12, qword [st.g_launch_argv]
		test r12, r12
		jz .run_line
		mov qword [st.g_launch_argv], 0
		jmp .run_vector
	.run_line:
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
		mov r12, r9
	.run_vector:
		// Auto-load / verify .defogger image_hash against executable
		mov rdi, qword [r12]
		call cmn.verify_or_autoload_sidecar
		// Reset breakpoints for new target
		lea rdi, [st.g_ctx]
		lea rsi, [st.g_bps]
		call bpt.init
		// Save launched program path for `contract check` without explicit binary
		mov rsi, qword [r12]
		lea rdi, [st.g_last_prog_path]
		xor ecx, ecx
	.save_prog_lp:
		cmp ecx, 255
		jb .save_prog_byte
		// Do not reuse a truncated path for a later contract run.
		mov byte [rdi], 0
		jmp .save_prog_done
	.save_prog_byte:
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
		mov rsi, qword [r12]
		mov rdx, r12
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
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		call pe.discover_pid
		call cmn.auto_select_abi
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

	.busy:
		lea rdi, [s_err_busy]
		call io.write_cstr
		jmp .done

	.cmd_attach:
		cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
		jne .busy
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .err_usage
		mov qword [rsp + 0], rax
		mov qword [rsp + 8], rdx
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .attach_by_name
		mov qword [rsp + 16], rax
		jmp .attach_go
	.attach_by_name:
		mov rdi, qword [rsp + 0]
		mov rsi, qword [rsp + 8]
		call pe.find_pid_name
		test rax, rax
		jz .attach_no_match
		cmp rdx, 1
		je .attach_unique
		lea rdi, [s_err_ambiguous]
		call io.write_cstr
		jmp .done
	.attach_unique:
		mov qword [rsp + 16], rax
		lea rdi, [s_matched_pid]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		call io.write_dec64
		lea rdi, [cmn.s_sp_lp]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		mov rsi, qword [rsp + 8]
		call io.write_str
		lea rdi, [cmn.s_rparen_nl]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		call pe.print_pid_tree
	.attach_go:
		lea rdi, [st.g_ctx]
		lea rsi, [st.g_bps]
		call bpt.init
		mov rsi, qword [rsp + 16]
		lea rdi, [st.g_ctx]
		call session.attach
		test rax, rax
		js .attach_fail
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		call pe.discover_pid
		call cmn.auto_select_abi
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
	.attach_no_match:
		lea rdi, [s_err_nomatch]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		mov rsi, qword [rsp + 8]
		call io.write_str
		call io.write_nl
		jmp .done
	.attach_fail:
		neg rax
		mov qword [rsp + 24], rax
		lea rdi, [s_err_attach]
		call io.write_cstr
		mov rdi, qword [rsp + 24]
		call io.write_dec64
		lea rdi, [cmn.s_rp]
		call io.write_cstr
		call io.write_nl
		mov rdi, qword [rsp + 24]
		call cmn.print_ptrace_attach_diagnostic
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
		mov dword [rsp + 480], 0
		jmp .bp_common
	.cmd_hbreak:
		mov dword [rsp + 480], 1
		jmp .bp_common
	.cmd_tbreak:
		mov dword [rsp + 480], 2
		jmp .bp_common
	.cmd_thbreak:
		mov dword [rsp + 480], 3
		jmp .bp_common
	.cmd_tracepoint:
		mov dword [rsp + 480], 4
	.bp_common:
		cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
		jne .err_notgt
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .err_usage
		mov rdi, rbx
		mov rsi, r13
		lea rdx, [rsp + 48]
		call cmn.resolve_addr_span
		test rdx, rdx
		jz .err_sym
		mov rbx, qword [rsp + 48]
		mov qword [rsp + 488], rax  // addr
		mov dword [rsp + 504], 0    // auto-notice flag
		mov eax, dword [rsp + 480]
		cmp eax, 1
		je .bp_force_hw
		cmp eax, 3
		je .bp_force_hw
		mov ecx, dword [st.g_bp_mode]
		cmp ecx, kapi.BP_MODE_HW
		je .bp_auto_hw
		cmp ecx, kapi.BP_MODE_SW
		je .bp_use_sw
		call cmn.target_needs_hw_bp
		test eax, eax
		jz .bp_use_sw
		mov dword [rsp + 504], 1
		jmp .bp_auto_hw
	.bp_force_hw:
		mov dword [rsp + 484], 1
		jmp .bp_create_hw
	.bp_auto_hw:
		mov dword [rsp + 484], 1
		jmp .bp_create_hw
	.bp_use_sw:
		mov dword [rsp + 484], 0
		lea rdi, [st.g_ctx]
		mov rsi, qword [rsp + 488]
		call bpt.add_sw
		test rdx, rdx
		jz .err_bp
		mov qword [rsp + 496], rax
		jmp .bp_created
	.bp_create_hw:
		lea rdi, [st.g_ctx]
		mov rsi, qword [rsp + 488]
		call bpt.add_hw
		cmp rdx, 1
		jne .bp_hw_err
		mov qword [rsp + 496], rax
		jmp .bp_created
	.bp_hw_err:
		cmp rdx, 2
		je .bp_err_hw_slots
		jmp .err_hbp
	.bp_created:
		lea rdi, [st.g_ctx]
		mov rsi, qword [rsp + 496]
		call bpt.find_by_id
		test rax, rax
		jz .bp_cleanup_usage
		mov r14, rax                // BpEntry*
		mov eax, dword [rsp + 480]
		mov edx, kapi.OWNER_BREAK
		cmp eax, 1
		je .bp_own_hb
		cmp eax, 3
		je .bp_own_hb
		cmp eax, 4
		je .bp_own_tp
		jmp .bp_own_set
	.bp_own_hb:
		mov edx, kapi.OWNER_HBREAK
		jmp .bp_own_set
	.bp_own_tp:
		mov edx, kapi.OWNER_TRACEPOINT
		mov byte [r14 + kapi.BpEntry.is_tracepoint], 1
	.bp_own_set:
		mov byte [r14 + kapi.BpEntry.owner_type], dl
		cmp eax, 2
		je .bp_oneshot
		cmp eax, 3
		jne .bp_opts
	.bp_oneshot:
		mov byte [r14 + kapi.BpEntry.one_shot], 1
	.bp_opts:
		mov rdi, rbx
		mov rsi, r13
		mov rdx, r14
		call cmn.parse_bp_options
		test rax, rax
		jz .bp_print_setup
		lea rdi, [st.g_ctx]
		mov rsi, qword [rsp + 496]
		call bpt.delete_bp
		jmp .err_usage
	.bp_print_setup:
		cmp dword [rsp + 504], 0
		je .bp_no_notice
		lea rdi, [cmn.s_auto_hw_notice]
		call io.write_cstr
	.bp_no_notice:
		mov eax, dword [rsp + 480]
		cmp eax, 1
		je .bp_p_hb
		cmp eax, 2
		je .bp_p_tb
		cmp eax, 3
		je .bp_p_thb
		cmp eax, 4
		je .bp_p_tp
		lea rdi, [cmn.s_bp_set]
		jmp .bp_p_id
	.bp_p_hb:
		lea rdi, [cmn.s_hbp_set]
		jmp .bp_p_id
	.bp_p_tb:
		lea rdi, [s_tbreak_set]
		jmp .bp_p_id
	.bp_p_thb:
		lea rdi, [s_thbreak_set]
		jmp .bp_p_id
	.bp_p_tp:
		lea rdi, [s_tp_set]
	.bp_p_id:
		call io.write_cstr
		mov rdi, qword [rsp + 496]
		call io.write_dec64
		lea rdi, [cmn.s_at]
		call io.write_cstr
		mov rdi, qword [rsp + 488]
		call cmn.print_addr_sym_prov
		call io.write_nl
		jmp .done
	.bp_cleanup_usage:
		lea rdi, [st.g_ctx]
		mov rsi, qword [rsp + 496]
		call bpt.delete_bp
		jmp .err_usage
	.bp_err_hw_slots:
		lea rdi, [s_err_hw_slots_full]
		call io.write_cstr
		jmp .done

	.cmd_enable:
		mov r12d, 1
		jmp .cmd_en_dis
	.cmd_disable:
		xor r12d, r12d
	.cmd_en_dis:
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
		mov edx, r12d
		call bpt.set_bp_enabled
		cmp rax, 0
		jl .en_err
		jz .err_del
		test r12d, r12d
		jz .en_dis_msg
		lea rdi, [s_en_ok]
		jmp .en_pr
	.en_dis_msg:
		lea rdi, [s_dis_ok]
	.en_pr:
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_dec64
		call io.write_nl
		jmp .done
	.en_err:
		cmp rax, -2
		je .en_err_slots
		lea rdi, [s_en_err_io]
		call io.write_cstr
		jmp .done
	.en_err_slots:
		lea rdi, [s_en_err_slots]
		call io.write_cstr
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
		mov rdi, r14
		mov rsi, r15
		lea rdx, [c_locals]
		call cmn.tok_is
		test rax, rax
		jnz .cmd_locals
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
		cmp dword [st.g_out_fmt], 1
		je .it_json
		cmp dword [st.g_out_fmt], 2
		je .it_tsv
		xor ebx, ebx                // thread slot
		xor r14d, r14d              // 1-based display number
	.it_lp:
		cmp ebx, dword [st.g_ctx + kapi.TargetCtx.thread_slots]
		jae .it_gpu
		mov r15, qword [st.g_ctx + kapi.TargetCtx.threads]
		imul rax, rbx, kapi.ThreadEntry.SIZE
		add r15, rax
		cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_FREE
		je .it_nx
		cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_NEW
		jae .it_nx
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
		call wi.print_threads
		jmp .done
	.it_json:
		lea rdi, [s_j_thr]
		call io.write_cstr
		xor ebx, ebx
		xor r14d, r14d
	.it_jlp:
		cmp ebx, dword [st.g_ctx + kapi.TargetCtx.thread_slots]
		jae .it_jdone
		mov r15, qword [st.g_ctx + kapi.TargetCtx.threads]
		imul rax, rbx, kapi.ThreadEntry.SIZE
		add r15, rax
		cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_FREE
		je .it_jnx
		cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_NEW
		jae .it_jnx
		test r14d, r14d
		jz .it_jnc
		lea rdi, [s_comma1]
		call io.write_cstr
	.it_jnc:
		inc r14d
		lea rdi, [s_j_thr_id]
		call io.write_cstr
		mov rdi, r14
		call io.write_dec64
		lea rdi, [s_j_thr_tid]
		call io.write_cstr
		mov edi, dword [r15 + kapi.ThreadEntry.tid]
		call io.write_dec64
		lea rdi, [s_j_thr_rip]
		call io.write_cstr
		mov rdi, qword [r15 + kapi.ThreadEntry.last_rip]
		call io.write_hex64
		lea rdi, [s_quote]
		call io.write_cstr
		mov eax, dword [r15 + kapi.ThreadEntry.tid]
		cmp eax, dword [st.g_ctx + kapi.TargetCtx.pid]
		jne .it_jnotcur
		lea rdi, [s_j_thr_cur]
		call io.write_cstr
		mov edi, 1
		call cmn.json_bool_val
		jmp .it_jclose
	.it_jnotcur:
		lea rdi, [s_j_thr_cur]
		call io.write_cstr
		xor edi, edi
		call cmn.json_bool_val
	.it_jclose:
		lea rdi, [s_rbrace]
		call io.write_cstr
	.it_jnx:
		inc ebx
		jmp .it_jlp
	.it_jdone:
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .done
	.it_tsv:
		lea rdi, [s_h_thr_tsv]
		call io.write_cstr
		xor ebx, ebx
		xor r14d, r14d
	.it_tlp:
		cmp ebx, dword [st.g_ctx + kapi.TargetCtx.thread_slots]
		jae .done
		mov r15, qword [st.g_ctx + kapi.TargetCtx.threads]
		imul rax, rbx, kapi.ThreadEntry.SIZE
		add r15, rax
		cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_FREE
		je .it_tnx
		cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_NEW
		jae .it_tnx
		inc r14d
		mov rdi, r14
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		mov edi, dword [r15 + kapi.ThreadEntry.tid]
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [r15 + kapi.ThreadEntry.last_rip]
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		mov eax, dword [r15 + kapi.ThreadEntry.tid]
		cmp eax, dword [st.g_ctx + kapi.TargetCtx.pid]
		jne .it_t0
		mov edi, 1
		jmp .it_tp
	.it_t0:
		xor edi, edi
	.it_tp:
		call io.write_dec64
		call io.write_nl
	.it_tnx:
		inc ebx
		jmp .it_tlp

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
		lea rdi, [st.g_ctx]
		call bpt.count_hw_used
		mov qword [rsp + 0], rax
		cmp dword [st.g_out_fmt], 1
		je .ib_json
		cmp dword [st.g_out_fmt], 2
		je .ib_tsv
		lea rdi, [s_ib_hw_slots]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_dec64
		lea rdi, [s_ib_used4]
		call io.write_cstr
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
		do native
			let bp_kind @ rax
			match bp_kind
				when kapi.BP_SW goto .ib_sw
				when kapi.BP_HW_EXEC goto .ib_hw
				when kapi.BP_PERF_RANGE goto .ib_range
			end
		end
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
		cmp byte [r15 + kapi.BpEntry.enabled], 0
		jne .ib_hw_on
		lea rdi, [s_ib_hw_dis]
		call io.write_cstr
		jmp .ib_hw_addr
	.ib_hw_on:
		lea rdi, [s_ib_hw]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
		call io.write_dec64
	.ib_hw_addr:
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		mov rdi, qword [r15 + kapi.BpEntry.addr]
		call cmn.print_addr_sym_prov
	.ib_hits:
		lea rdi, [s_ib_hits]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.hits]
		call io.write_dec64
		cmp byte [r15 + kapi.BpEntry.enabled], 0
		jne .ib_f_oneshot
		lea rdi, [s_ib_disabled]
		call io.write_cstr
	.ib_f_oneshot:
		cmp byte [r15 + kapi.BpEntry.one_shot], 0
		je .ib_f_tp
		lea rdi, [s_ib_oneshot]
		call io.write_cstr
	.ib_f_tp:
		cmp byte [r15 + kapi.BpEntry.is_tracepoint], 0
		je .ib_f_act
		lea rdi, [s_ib_tp]
		call io.write_cstr
	.ib_f_act:
		cmp word [r15 + kapi.BpEntry.action_len], 0
		je .ib_f_nl
		lea rdi, [s_ib_actions]
		call io.write_cstr
	.ib_f_nl:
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
	.ib_json:
		lea rdi, [s_j_ib]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_dec64
		lea rdi, [s_j_ib_free]
		call io.write_cstr
		mov edi, 4
		sub rdi, qword [rsp + 0]
		call io.write_dec64
		lea rdi, [s_j_ib_arr]
		call io.write_cstr
		xor ebx, ebx
		xor r14d, r14d
	.ib_jlp:
		cmp ebx, kapi.MAX_BREAKPOINTS
		jae .ib_jdone
		lea r15, [st.g_bps]
		imul rdx, rbx, kapi.BpEntry.SIZE
		add r15, rdx
		cmp dword [r15 + kapi.BpEntry.kind], 0
		je .ib_jnx
		test r14d, r14d
		jz .ib_jnc
		lea rdi, [s_comma1]
		call io.write_cstr
	.ib_jnc:
		inc r14d
		lea rdi, [s_j_ib_id]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.id]
		call io.write_dec64
		lea rdi, [s_j_ib_kind]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.kind]
		call _bp_kind_name
		mov r12, rax
		mov rdi, rax
		call str.len
		mov rdi, r12
		mov rsi, rax
		call cmn.json_str
		lea rdi, [s_j_ib_addr]
		call io.write_cstr
		mov rdi, qword [r15 + kapi.BpEntry.addr]
		call io.write_hex64
		lea rdi, [s_quote]
		call io.write_cstr
		lea rdi, [s_j_ib_hits]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.hits]
		call io.write_dec64
		lea rdi, [s_j_ib_slot]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
		call io.write_dec64
		lea rdi, [s_j_ib_en]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.enabled]
		call cmn.json_bool_val
		lea rdi, [s_j_ib_tp]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.is_tracepoint]
		call cmn.json_bool_val
		lea rdi, [s_j_ib_os]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.one_shot]
		call cmn.json_bool_val
		lea rdi, [s_rbrace]
		call io.write_cstr
	.ib_jnx:
		inc ebx
		jmp .ib_jlp
	.ib_jdone:
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .done
	.ib_tsv:
		lea rdi, [s_h_ib_tsv]
		call io.write_cstr
		xor ebx, ebx
	.ib_tlp:
		cmp ebx, kapi.MAX_BREAKPOINTS
		jae .done
		lea r15, [st.g_bps]
		imul rdx, rbx, kapi.BpEntry.SIZE
		add r15, rdx
		cmp dword [r15 + kapi.BpEntry.kind], 0
		je .ib_tnx
		mov edi, dword [r15 + kapi.BpEntry.id]
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.kind]
		call _bp_kind_name
		mov rdi, rax
		call io.write_cstr
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [r15 + kapi.BpEntry.addr]
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.hits]
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.enabled]
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.is_tracepoint]
		call io.write_dec64
		call io.write_nl
	.ib_tnx:
		inc ebx
		jmp .ib_tlp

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
		mov r9, rax
		call cmn.target_x86_bits
		mov r8, rax
		lea rdi, [rsp + 480]
		mov rsi, r9
		mov rdx, r14
		lea rcx, [rsp + 288]        // X86Insn
		call dec.decode_structured_bits
		test eax, eax
		jnz .ni_step
		cmp byte [rsp + 288 + t.X86Insn.cf_class], t.CF_CALL
		jne .ni_step
		// Step over CALL via temp SW BP at rip + insn.length
		movzx eax, byte [rsp + 288 + t.X86Insn.length]
		lea rdi, [r14 + rax]
		call cmn.run_to_temp_bp
		test eax, eax
		jz .done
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
		test eax, eax
		jz .done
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
		call cmn.target_x86_bits
		mov r12, rax
		shr r12, 3
		mov r14, qword [rsp + 64 + pt.UserRegsX64.rip]
		// Decode current instruction to check if at RET
		mov rdi, r14
		lea rsi, [rsp + 480]
		mov edx, 15
		call cmn.read_mem_clean
		test rax, rax
		jle .fin_chk_sym
		lea r8, [r12 * 8]
		lea rdi, [rsp + 480]
		mov rsi, rax
		mov rdx, r14
		lea rcx, [rsp + 288]
		call dec.decode_structured_bits
		test eax, eax
		jnz .fin_chk_sym
		cmp byte [rsp + 288 + t.X86Insn.cf_class], t.CF_RET
		je .fin_from_rsp
	.fin_chk_sym:
		mov r15, r14
		sub r15, qword [st.g_load_bias]
		mov qword [rsp + 0], 0       // Frame* (0 = none)
		mov qword [rsp + 8], 0       // frame owning symbol addr
		cmp dword [st.g_dfg_loaded], 0
		je .fin_try_epilogue
		// Static frame metadata only applies inside an active EXP_FRAME range.
		lea rdi, [st.g_dfg_view]
		xor esi, esi
		mov rdx, r15
		call sidecar.frame_for_addr
		test rax, rax
		jz .fin_try_epilogue
		mov qword [rsp + 0], rax
		mov eax, dword [rax + sidecar.FRM_SYM_ID]
		cmp eax, sidecar.DFG_NONE
		je .fin_try_epilogue
		mov rcx, qword [st.g_dfg_view + sidecar.DefoggerView.syms_cnt]
		cmp rax, rcx
		jae .fin_try_epilogue
		imul rax, rax, sidecar.DFG_SYM_SZ
		add rax, qword [st.g_dfg_view + sidecar.DefoggerView.syms_ptr]
		mov rcx, qword [rax + sidecar.SYM_ADDR]
		mov qword [rsp + 8], rcx
		cmp rcx, r15
		je .fin_from_rsp

		// Case A: mid-prologue within the first 64 bytes of the frame symbol.
		mov rdx, r15
		sub rdx, rcx
		cmp rdx, 64
		ja .fin_try_epilogue
		test rdx, rdx
		jz .fin_from_rsp
		mov qword [rsp + 24], rdx   // bytes to read / target offset
		mov rdi, rcx
		add rdi, qword [st.g_load_bias]
		lea rsi, [rsp + 288]
		call cmn.read_mem_clean
		cmp rax, qword [rsp + 24]
		jne .fin_try_epilogue
		xor ecx, ecx                 // off
		xor r8d, r8d                 // prologue delta
		mov r10, qword [rsp + 24]    // target offset
	.fin_pro_lp:
		cmp rcx, r10
		jae .fin_pro_exact
		lea rsi, [rsp + 288]
		add rsi, rcx
		movzx eax, byte [rsi]
		cmp al, 0x50
		jb .fin_pro_chk_41
		cmp al, 0x57
		jbe .fin_pro_push1
	.fin_pro_chk_41:
		cmp r12, 4
		jne .fin_rex
		// i386 has no REX prefix. Count the opcode at index 1 below.
		dec rsi
		dec rcx
		jmp .fin_pro_op
	.fin_rex:
		cmp al, 0x41
		je .fin_pro_41
		jmp .fin_pro_chk_48
	.fin_pro_41:
		lea rdx, [rcx + 2]
		cmp rdx, r10
		ja .fin_try_epilogue
		movzx eax, byte [rsi + 1]
		cmp al, 0x50
		jb .fin_try_epilogue
		cmp al, 0x57
		ja .fin_try_epilogue
		add r8, 8
		add rcx, 2
		jmp .fin_pro_reach
	.fin_pro_push1:
		add r8, r12
		inc rcx
		jmp .fin_pro_reach
	.fin_pro_chk_48:
		cmp al, 0x48
		jne .fin_try_epilogue
	.fin_pro_op:
		lea rdx, [rcx + 3]
		cmp rdx, r10
		ja .fin_try_epilogue
		movzx eax, byte [rsi + 1]
		movzx edx, byte [rsi + 2]
		cmp eax, 0x89
		jne .fin_pro_chk_83
		cmp edx, 0xE5               // mov rbp, rsp
		jne .fin_try_epilogue
		add rcx, 3
		jmp .fin_pro_reach
	.fin_pro_chk_83:
		cmp eax, 0x83
		jne .fin_pro_chk_81
		cmp edx, 0xEC               // sub rsp, imm8
		jne .fin_try_epilogue
		lea rdx, [rcx + 4]
		cmp rdx, r10
		ja .fin_try_epilogue
		movsx rax, byte [rsi + 3]
		add r8, rax
		add rcx, 4
		jmp .fin_pro_reach
	.fin_pro_chk_81:
		cmp eax, 0x81
		jne .fin_try_epilogue
		cmp edx, 0xEC               // sub rsp, imm32
		jne .fin_try_epilogue
		lea rdx, [rcx + 7]
		cmp rdx, r10
		ja .fin_try_epilogue
		movsxd rax, dword [rsi + 3]
		add r8, rax
		add rcx, 7
	.fin_pro_reach:
		cmp rcx, r10
		jb .fin_pro_lp
		ja .fin_try_epilogue
	.fin_pro_exact:
		mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
		add rsi, r8
		jmp .fin_read_ret

		// Case B: straight-line epilogue tail ending in RET (also works outside EXP_FRAME).
	.fin_try_epilogue:
		mov rdi, r14
		lea rsi, [rsp + 288]
		mov edx, 32
		call cmn.read_mem_clean
		test rax, rax
		jle .fin_ep_mismatch
		mov r10, rax                 // available bytes
		xor ecx, ecx                 // idx
		xor r8d, r8d                 // remaining epilogue delta
	.fin_ep_lp:
		cmp rcx, r10
		jae .fin_ep_mismatch
		lea rsi, [rsp + 288]
		add rsi, rcx
		movzx eax, byte [rsi]
		cmp al, 0xC3                // ret
		je .fin_ep_match
		cmp al, 0x58
		jb .fin_ep_chk_41
		cmp al, 0x5F
		jbe .fin_ep_pop1
	.fin_ep_chk_41:
		cmp r12, 4
		jne .fin_ep_rex
		dec rsi
		dec rcx
		jmp .fin_ep_48
	.fin_ep_rex:
		cmp al, 0x41
		je .fin_ep_41
		cmp al, 0x48
		je .fin_ep_48
		jmp .fin_ep_mismatch
	.fin_ep_41:
		lea rdx, [rcx + 2]
		cmp rdx, r10
		ja .fin_ep_mismatch
		movzx eax, byte [rsi + 1]
		cmp al, 0x58
		jb .fin_ep_mismatch
		cmp al, 0x5F
		ja .fin_ep_mismatch
		add r8, 8
		add rcx, 2
		jmp .fin_ep_lp
	.fin_ep_pop1:
		add r8, r12
		inc rcx
		jmp .fin_ep_lp
	.fin_ep_48:
		lea rdx, [rcx + 3]
		cmp rdx, r10
		ja .fin_ep_mismatch
		movzx eax, byte [rsi + 1]
		movzx edx, byte [rsi + 2]
		cmp eax, 0x83
		jne .fin_ep_chk_81
		cmp edx, 0xC4               // add rsp, imm8
		jne .fin_ep_mismatch
		lea rdx, [rcx + 4]
		cmp rdx, r10
		ja .fin_ep_mismatch
		movsx rax, byte [rsi + 3]
		add r8, rax
		add rcx, 4
		jmp .fin_ep_lp
	.fin_ep_chk_81:
		cmp eax, 0x81
		jne .fin_ep_mismatch
		cmp edx, 0xC4               // add rsp, imm32
		jne .fin_ep_mismatch
		lea rdx, [rcx + 7]
		cmp rdx, r10
		ja .fin_ep_mismatch
		movsxd rax, dword [rsi + 3]
		add r8, rax
		add rcx, 7
		jmp .fin_ep_lp
	.fin_ep_match:
		mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
		add rsi, r8
		jmp .fin_read_ret
	.fin_ep_mismatch:
		cmp qword [rsp + 0], 0
		jne .fin_frame_cfa_slot
		cmp dword [st.g_dfg_loaded], 0
		je .fin_map_sym
		jmp .fin_dfg_sym
	.fin_frame_cfa_slot:
		mov rax, qword [rsp + 0]
		jmp .fin_frame_cfa
	.fin_dfg_sym:
		lea rdi, [st.g_dfg_view]
		xor esi, esi
		mov rdx, r15
		call sidecar.find_sym_by_addr
		test rax, rax
		jz .fin_map_sym
		mov qword [rsp + 0], rax    // Symbol*
		mov rcx, qword [rax + sidecar.SYM_ADDR]
		cmp rcx, r15
		je .fin_from_rsp
		mov rdi, rcx
		add rdi, qword [st.g_load_bias]
		jmp .fin_chk_prol
	.fin_map_sym:
		mov rdi, r14
		call trace.map_symbol
		test rax, rax
		jz .fin_unknown
		test rdx, rdx
		jz .fin_from_rsp
		mov rdi, r14
		sub rdi, rdx
		jmp .fin_chk_prol
	.fin_frame_cfa:
		mov rdi, rax
		mov rsi, r12
		call trace.frame_delta
		mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
		add rsi, rax
		jc .fin_unknown
		jmp .fin_read_ret
	.fin_chk_prol:
		// Check if prologue starts with push rbp (0x55)
		lea rsi, [rsp + 480]
		mov edx, 1
		call cmn.read_mem_clean
		cmp rax, 1
		jne .fin_unknown
		cmp byte [rsp + 480], 0x55
		jne .fin_unknown
		// Saved BP must be aligned and at or above SP.
		mov rax, qword [rsp + 64 + pt.UserRegsX64.rbp]
		mov rcx, qword [rsp + 64 + pt.UserRegsX64.rsp]
		lea rdx, [r12 - 1]
		test rax, rdx
		jnz .fin_unknown
		cmp rax, rcx
		jb .fin_unknown
		mov rsi, rax
		add rsi, r12
		jc .fin_unknown
		jmp .fin_read_ret
	.fin_from_rsp:
		mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
	.fin_read_ret:
		cmp r12, 4
		jne .fin_read
		mov eax, esi
		cmp rax, rsi
		jne .fin_unknown
	.fin_read:
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		lea rdx, [rsp + 480]
		mov qword [rdx], 0
		mov rcx, r12
		call tmem.read_mem
		cmp rax, r12
		jne .fin_unreadable
		mov r15, qword [rsp + 480]  // return address
		mov rdi, r15
		mov rsi, r12
		call trace.valid_return
		test eax, eax
		jz .fin_invalid
		mov rdi, r15
		call cmn.run_to_temp_bp
		test eax, eax
		jz .done
		call cmn.print_stop_status
		jmp .done
	.fin_invalid:
		lea rdi, [s_fin_invalid]
		call io.write_cstr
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
		do native
			let elem_sz @ r15
			match elem_sz
				when 1 goto .x_b1
				when 2 goto .x_b2
				when 4 goto .x_b4
			end
		end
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
		do native
			let eff_kind @ rax
			match eff_kind
				when kapi.EFFECT_SW_BP_SET goto .ek_sw_set
				when kapi.EFFECT_SW_BP_RESTORE goto .ek_sw_res
				when kapi.EFFECT_HW_BP_SET goto .ek_hw_set
				when kapi.EFFECT_HW_BP_CLEAR goto .ek_hw_clr
				when kapi.EFFECT_WATCH_SET goto .ek_w_set
				when kapi.EFFECT_WATCH_CLEAR goto .ek_w_clr
			end
		end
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
		mov rdi, r14
		mov rsi, r15
		call clip.parse_u64
		test rdx, rdx
		jnz .sym_by_addr
		mov rdi, r14
		mov rsi, r15
		call cmn.resolve_addr
		test rdx, rdx
		jz .err_sym
		mov qword [rsp + 0], rax
		cmp dword [st.g_out_fmt], 1
		je .sym_name_json
		cmp dword [st.g_out_fmt], 2
		je .sym_name_tsv
		mov rdi, qword [rsp + 0]
		call io.write_hex64
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		mov rdi, r14
		mov rsi, r15
		call io.write_str
		call io.write_nl
		jmp .done
	.sym_name_json:
		lea rdi, [s_j_sym_name2]
		call io.write_cstr
		mov rdi, r14
		mov rsi, r15
		call cmn.json_str
		lea rdi, [s_j_sym_addr]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_hex64
		lea rdi, [s_quote]
		call io.write_cstr
		lea rdi, [s_rbrace]
		call io.write_cstr
		call io.write_nl
		jmp .done
	.sym_name_tsv:
		mov rdi, r14
		mov rsi, r15
		call cmn.tsv_str
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_hex64
		call io.write_nl
		jmp .done
	.sym_by_addr:
		mov qword [rsp + 0], rax
		cmp dword [st.g_out_fmt], 1
		je .sym_addr_json
		cmp dword [st.g_out_fmt], 2
		je .sym_addr_tsv
		mov rdi, rax
		call cmn.print_addr_sym_prov
		call io.write_nl
		jmp .done
	.sym_addr_json:
		mov rdi, qword [rsp + 0]
		call cmn.annot_get_name
		test rax, rax
		jz .sym_addr_json_none
		mov rsi, rax
		mov rdi, qword [rsp + 0]
		xor ecx, ecx
		call _print_sym_json
		call io.write_nl
		jmp .done
	.sym_addr_json_none:
		mov rdi, qword [rsp + 0]
		xor esi, esi
		xor edx, edx
		xor ecx, ecx
		call _print_sym_json
		call io.write_nl
		jmp .done
	.sym_addr_tsv:
		mov rdi, qword [rsp + 0]
		call cmn.annot_get_name
		test rax, rax
		jz .sym_addr_tsv_none
		mov rsi, rax
		mov rdi, qword [rsp + 0]
		call _print_sym_tsv
		jmp .done
	.sym_addr_tsv_none:
		mov rdi, qword [rsp + 0]
		xor esi, esi
		xor edx, edx
		call _print_sym_tsv
		jmp .done
	.sym_list_all:
		cmp dword [st.g_out_fmt], 1
		je .sym_list_json
		cmp dword [st.g_out_fmt], 2
		je .sym_list_tsv
		cmp dword [st.g_dfg_loaded], 0
		je .sym_list_map
		mov r12, qword [st.g_dfg_view + sidecar.DefoggerView.syms_cnt]
		test r12, r12
		jz .sym_list_annots
		xor ebx, ebx
	.sl_klp:
		cmp rbx, r12
		jae .sym_list_annots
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
		mov r12d, dword [st.g_symtab + kapi.SymTable.count]
		test r12d, r12d
		jz .sym_list_annots
		xor ebx, ebx
	.sl_lp:
		cmp ebx, r12d
		jae .sym_list_annots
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
	.sym_list_annots:
		call annot.count
		mov r12, rax
		xor ebx, ebx
		xor r15d, r15d                  // printed annotations
	.sla_lp:
		cmp rbx, r12
		jae .sla_done
		mov rdi, rbx
		call annot.entry_at
		test rax, rax
		jz .sla_done
		mov qword [rsp + 8], rax
		cmp dword [rax + annot.AnnotEntry.kind], annot.ANNOT_SYM
		jne .sla_nx
		mov rdi, rax
		call annot.eff_va
		mov qword [rsp + 16], rax
		mov rdi, qword [rsp + 8]
		call annot.text_ptr
		mov qword [rsp + 24], rax
		mov rax, qword [rsp + 16]
		mov rdi, rax
		call io.write_hex64
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		mov rcx, qword [rsp + 8]
		mov rdi, qword [rsp + 24]
		mov esi, dword [rcx + annot.AnnotEntry.text_len]
		call io.write_str
		call io.write_nl
		inc r15
	.sla_nx:
		inc rbx
		jmp .sla_lp
	.sla_done:
		// if no dfg/map/annotations at all, report none
		test r15, r15
		jnz .done
		cmp dword [st.g_dfg_loaded], 0
		je .sla_chk_map
		cmp qword [st.g_dfg_view + sidecar.DefoggerView.syms_cnt], 0
		jne .done
	.sla_chk_map:
		cmp dword [st.g_symtab + kapi.SymTable.count], 0
		jne .done
		lea rdi, [s_sym_none]
		call io.write_cstr
		jmp .done
	.sym_list_json:
		lea rdi, [s_j_syms]
		call io.write_cstr
		xor r14d, r14d                  // emitted count
		cmp dword [st.g_dfg_loaded], 0
		je .slj_map
		mov r12, qword [st.g_dfg_view + sidecar.DefoggerView.syms_cnt]
		xor ebx, ebx
	.slj_dfg:
		cmp rbx, r12
		jae .slj_map
		mov r15, qword [st.g_dfg_view + sidecar.DefoggerView.syms_ptr]
		imul rdx, rbx, sidecar.DFG_SYM_SZ
		add r15, rdx
		lea rdi, [st.g_dfg_view]
		mov esi, dword [r15 + sidecar.SYM_QUAL_STR]
		call sidecar.get_string
		test rax, rax
		jz .slj_dfg_nx
		mov qword [rsp + 8], rax
		mov rdi, rax
		call str.len
		mov rdx, rax
		mov rdi, qword [r15 + sidecar.SYM_ADDR]
		add rdi, qword [st.g_load_bias]
		mov rsi, qword [rsp + 8]
		mov rcx, r14
		call _print_sym_json
		inc r14
	.slj_dfg_nx:
		inc rbx
		jmp .slj_dfg
	.slj_map:
		mov r12d, dword [st.g_symtab + kapi.SymTable.count]
		xor ebx, ebx
	.slj_mlp:
		cmp ebx, r12d
		jae .slj_ann
		lea r15, [st.g_syms]
		imul rdx, rbx, kapi.SymEntry.SIZE
		add r15, rdx
		mov rdi, qword [r15 + kapi.SymEntry.addr]
		add rdi, qword [st.g_load_bias]
		mov rsi, qword [r15 + kapi.SymEntry.name_ptr]
		mov edx, dword [r15 + kapi.SymEntry.name_len]
		mov rcx, r14
		call _print_sym_json
		inc r14
		inc ebx
		jmp .slj_mlp
	.slj_ann:
		call annot.count
		mov r12, rax
		xor ebx, ebx
	.slj_alp:
		cmp rbx, r12
		jae .slj_end
		mov rdi, rbx
		call annot.entry_at
		test rax, rax
		jz .slj_end
		mov qword [rsp + 8], rax
		cmp dword [rax + annot.AnnotEntry.kind], annot.ANNOT_SYM
		jne .slj_anx
		mov rdi, rax
		call annot.eff_va
		mov qword [rsp + 16], rax
		mov rdi, qword [rsp + 8]
		call annot.text_ptr
		mov qword [rsp + 24], rax
		mov rcx, qword [rsp + 8]
		mov rdi, qword [rsp + 16]
		mov rsi, qword [rsp + 24]
		mov edx, dword [rcx + annot.AnnotEntry.text_len]
		mov rcx, r14
		call _print_sym_json
		inc r14
	.slj_anx:
		inc rbx
		jmp .slj_alp
	.slj_end:
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .done
	.sym_list_tsv:
		lea rdi, [s_h_syms_tsv]
		call io.write_cstr
		cmp dword [st.g_dfg_loaded], 0
		je .slt_map
		mov r12, qword [st.g_dfg_view + sidecar.DefoggerView.syms_cnt]
		xor ebx, ebx
	.slt_dfg:
		cmp rbx, r12
		jae .slt_map
		mov r15, qword [st.g_dfg_view + sidecar.DefoggerView.syms_ptr]
		imul rdx, rbx, sidecar.DFG_SYM_SZ
		add r15, rdx
		lea rdi, [st.g_dfg_view]
		mov esi, dword [r15 + sidecar.SYM_QUAL_STR]
		call sidecar.get_string
		test rax, rax
		jz .slt_dfg_nx
		mov qword [rsp + 8], rax
		mov rdi, rax
		call str.len
		mov rdx, rax
		mov rdi, qword [r15 + sidecar.SYM_ADDR]
		add rdi, qword [st.g_load_bias]
		mov rsi, qword [rsp + 8]
		call _print_sym_tsv
	.slt_dfg_nx:
		inc rbx
		jmp .slt_dfg
	.slt_map:
		mov r12d, dword [st.g_symtab + kapi.SymTable.count]
		xor ebx, ebx
	.slt_mlp:
		cmp ebx, r12d
		jae .slt_ann
		lea r15, [st.g_syms]
		imul rdx, rbx, kapi.SymEntry.SIZE
		add r15, rdx
		mov rdi, qword [r15 + kapi.SymEntry.addr]
		add rdi, qword [st.g_load_bias]
		mov rsi, qword [r15 + kapi.SymEntry.name_ptr]
		mov edx, dword [r15 + kapi.SymEntry.name_len]
		call _print_sym_tsv
		inc ebx
		jmp .slt_mlp
	.slt_ann:
		call annot.count
		mov r12, rax
		xor ebx, ebx
	.slt_alp:
		cmp rbx, r12
		jae .done
		mov rdi, rbx
		call annot.entry_at
		test rax, rax
		jz .done
		mov qword [rsp + 8], rax
		cmp dword [rax + annot.AnnotEntry.kind], annot.ANNOT_SYM
		jne .slt_anx
		mov rdi, rax
		call annot.eff_va
		mov qword [rsp + 16], rax
		mov rdi, qword [rsp + 8]
		call annot.text_ptr
		mov qword [rsp + 24], rax
		mov rcx, qword [rsp + 8]
		mov rdi, qword [rsp + 16]
		mov rsi, qword [rsp + 24]
		mov edx, dword [rcx + annot.AnnotEntry.text_len]
		call _print_sym_tsv
	.slt_anx:
		inc rbx
		jmp .slt_alp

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
		test eax, eax
		jz .cc_aborted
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
		test eax, eax
		jz .cc_aborted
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
		mov rdi, rbx
		mov rsi, r13
		lea rdx, [rsp + 48]
		call cmn.resolve_addr_span
		test rdx, rdx
		jz .err_sym
		mov rbx, qword [rsp + 48]
		mov qword [rsp + 8], rax    // addr
		mov qword [rsp + 16], 8     // default len = 8
		// Optional numeric len token; otherwise leave token for clause parser.
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .wc_add
		mov qword [rsp + 24], rax
		mov qword [rsp + 32], rdx
		mov qword [rsp + 40], rcx
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .wc_add
		mov qword [rsp + 16], rax
		mov rbx, qword [rsp + 40]
	.wc_add:
		lea rdi, [st.g_ctx]
		mov rsi, qword [rsp + 0]    // kind
		mov rdx, qword [rsp + 8]    // addr
		mov rcx, qword [rsp + 16]   // len
		call bpt.add_watch
		test rdx, rdx
		jnz .wc_err
		mov qword [rsp + 24], rax   // bp_id
		lea rdi, [st.g_ctx]
		mov rsi, rax
		call bpt.find_by_id
		test rax, rax
		jz .wc_print
		mov rdi, rbx
		mov rsi, r13
		mov rdx, rax
		call cmn.parse_bp_options
		test rax, rax
		jz .wc_print
		lea rdi, [st.g_ctx]
		mov rsi, qword [rsp + 24]
		call bpt.delete_bp
		jmp .err_usage
	.wc_print:
		lea rdi, [cmn.s_watch_set]
		call io.write_cstr
		mov rdi, qword [rsp + 24]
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
		mov edx, edx
		do native
			let werr @ rdx
			match werr
				when 1 goto .wc_e1
				when 2 goto .wc_e2
				when 3 goto .wc_e3
				when 4 goto .wc_e4
			end
		end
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
		lea rdi, [s_err_hw_slots_full]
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
		cmp ebx, dword [st.g_ctx + kapi.TargetCtx.thread_slots]
		jae .err_thr
		mov rax, qword [st.g_ctx + kapi.TargetCtx.threads]
		imul rcx, rbx, kapi.ThreadEntry.SIZE
		lea r12, [rax + rcx]
		cmp dword [r12 + kapi.ThreadEntry.state], kapi.THREAD_FREE
		je .thr_nx
		cmp dword [r12 + kapi.ThreadEntry.state], kapi.THREAD_NEW
		jae .thr_nx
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
		lea rdi, [st.g_ctx]
		mov rsi, r12
		call ptc.select_thread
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
		mov eax, 1
		mov ecx, r14d
		shl rax, cl
		or qword [st.g_sig_explicit], rax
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
		mov eax, 1
		mov ecx, r14d
		shl rax, cl
		or qword [st.g_sig_explicit], rax
		lea rdi, [s_hdl_sig]
		call io.write_cstr
		mov rdi, r14
		call io.write_dec64
		lea rdi, [s_hdl_pass]
		call io.write_cstr
		jmp .done

	.cmd_locals:
		cmp dword [st.g_dfg_loaded], 0
		je .err_nodfg
		cmp qword [st.g_dfg_view + sidecar.DefoggerView.hydro_locals_cnt], 0
		je .loc_none
		// Optional arg: <sym|addr>; default to current target RIP
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .loc_from_rip
		mov r14, rax
		mov r15, rdx
		// Try numeric address first
		mov rdi, r14
		mov rsi, r15
		call clip.parse_u64
		test rdx, rdx
		jnz .loc_by_addr
		// Name lookup in .defogger SYMBOLS
		cmp r15, 127
		jae .err_usage
		lea rdi, [st.g_dec_buf]
		mov rsi, r14
		mov rdx, r15
		call mem.copy
		lea r8, [st.g_dec_buf]
		mov byte [r8 + r15], 0
		lea rdi, [st.g_dfg_view]
		mov rsi, r8
		call sidecar.find_sym_by_name
		test rax, rax
		jz .err_sym
		jmp .loc_have_sym
	.loc_from_rip:
		cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
		jne .err_notgt
		mov rax, qword [st.g_ctx + kapi.TargetCtx.last_rip]
	.loc_by_addr:
		sub rax, qword [st.g_load_bias]
		lea rdi, [st.g_dfg_view]
		xor esi, esi
		mov rdx, rax
		call sidecar.find_sym_by_addr
		test rax, rax
		jz .err_sym
	.loc_have_sym:
		mov qword [rsp + 40], rax   // Symbol*
		// sym_id = (Symbol* - syms_ptr) / DFG_SYM_SZ
		sub rax, qword [st.g_dfg_view + sidecar.DefoggerView.syms_ptr]
		xor edx, edx
		mov ecx, sidecar.DFG_SYM_SZ
		div rcx
		mov qword [rsp + 0], rax    // sym_id
		lea rdi, [st.g_dfg_view]
		mov rsi, rax
		lea rdx, [rsp + 8]          // &first_idx
		call sidecar.hydro_locals_for_sym
		test rax, rax
		jz .loc_sym_none
		mov qword [rsp + 16], rax   // remaining
		mov rax, qword [rsp + 8]
		mov qword [rsp + 24], rax   // cur_idx
		// Snapshot live GP registers only if target is stopped INSIDE the queried symbol
		mov qword [rsp + 32], 0     // has_live_regs = 0
		cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
		jne .loc_hdr
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		lea rsi, [rsp + 64]
		call ptc.get_regs
		test rax, rax
		js .loc_hdr
		mov rax, qword [rsp + 40]   // Symbol*
		mov rcx, qword [rsp + 64 + pt.UserRegsX64.rip]
		mov rdx, qword [rax + sidecar.SYM_ADDR]
		cmp rcx, rdx
		jb .loc_hdr
		mov rsi, qword [rax + sidecar.SYM_SIZE]
		test rsi, rsi
		jz .loc_live_ok
		add rdx, rsi
		cmp rcx, rdx
		jae .loc_hdr
	.loc_live_ok:
		mov qword [rsp + 32], 1     // has_live_regs = 1
	.loc_hdr:
		lea rdi, [s_loc_hdr]
		call io.write_cstr
		mov rax, qword [rsp + 40]
		lea rdi, [st.g_dfg_view]
		mov esi, dword [rax + sidecar.SYM_QUAL_STR]
		call sidecar.get_string
		test rax, rax
		jnz .loc_hdr_name
		lea rax, [s_loc_q]
	.loc_hdr_name:
		mov rdi, rax
		call io.write_cstr
		lea rdi, [cmn.s_sp_lp]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		call io.write_dec64
		lea rdi, [cmn.s_rp]
		call io.write_cstr
		lea rdi, [cmn.s_colon_nl]
		call io.write_cstr
	.loc_lp:
		cmp qword [rsp + 16], 0
		je .done
		mov rsi, qword [rsp + 24]
		cmp rsi, qword [st.g_dfg_view + sidecar.DefoggerView.hydro_locals_cnt]
		jae .done
		lea rdi, [st.g_dfg_view]
		call sidecar.hydro_local_at
		test rax, rax
		jz .done
		mov r15, rax                // HydroLocal*
		mov eax, dword [r15 + sidecar.HLOC_SYM_ID]
		cmp rax, qword [rsp + 0]
		jne .loc_nx
		dec qword [rsp + 16]
		// Print "  <name>: <type>"
		lea rdi, [s_loc_ind]
		call io.write_cstr
		lea rdi, [st.g_dfg_view]
		mov esi, dword [r15 + sidecar.HLOC_NAME_STR]
		call sidecar.get_string
		test rax, rax
		jnz .loc_pname
		lea rax, [s_loc_q]
	.loc_pname:
		mov rdi, rax
		call io.write_cstr
		lea rdi, [cmn.s_colon_sp]
		call io.write_cstr
		lea rdi, [st.g_dfg_view]
		mov esi, dword [r15 + sidecar.HLOC_TYPE_STR]
		call sidecar.get_string
		test rax, rax
		jnz .loc_ptype
		lea rax, [s_loc_q]
	.loc_ptype:
		mov rdi, rax
		call io.write_cstr
		// Flags: param / mut / promoted
		mov ebx, dword [r15 + sidecar.HLOC_FLAGS]
		test ebx, sidecar.HLOC_FLG_PARAM
		jz .loc_chk_mut
		lea rdi, [s_loc_param]
		call io.write_cstr
	.loc_chk_mut:
		test ebx, sidecar.HLOC_FLG_MUT
		jz .loc_chk_prom
		lea rdi, [s_loc_mut]
		call io.write_cstr
	.loc_chk_prom:
		test ebx, sidecar.HLOC_FLG_PROMOTED
		jz .loc_print_loc
		lea rdi, [s_loc_prom]
		call io.write_cstr
	.loc_print_loc:
		// Location: " @ [sp+off]" | " @ abi.sK" | " @ abi.argK"
		lea rdi, [s_loc_at]
		call io.write_cstr
		movzx eax, word [r15 + sidecar.HLOC_LOC_KIND]
		cmp eax, sidecar.HLOC_KIND_STACK
		je .loc_kind_stack
		cmp eax, sidecar.HLOC_KIND_ABI_REG
		je .loc_kind_abis
		cmp eax, sidecar.HLOC_KIND_ARG_REG
		je .loc_kind_abiarg
		lea rdi, [s_loc_q]
		call io.write_cstr
		jmp .loc_print_src
	.loc_kind_stack:
		lea rdi, [s_loc_sp]
		call io.write_cstr
		mov r14, qword [r15 + sidecar.HLOC_FRAME_OFF]
		test r14, r14
		js .loc_sp_neg
		lea rdi, [s_loc_plus]
		call io.write_cstr
	.loc_sp_neg:
		mov rdi, r14
		call io.write_i64
		lea rdi, [s_loc_rb]
		call io.write_cstr
		jmp .loc_print_src
	.loc_kind_abis:
		lea rdi, [s_loc_abis]
		call io.write_cstr
		movzx edi, word [r15 + sidecar.HLOC_REG_OR_SLOT]
		call io.write_dec64
		jmp .loc_print_src
	.loc_kind_abiarg:
		lea rdi, [s_loc_abiarg]
		call io.write_cstr
		movzx edi, word [r15 + sidecar.HLOC_REG_OR_SLOT]
		call io.write_dec64
	.loc_print_src:
		// Source file:line if present
		mov esi, dword [r15 + sidecar.HLOC_FILE_ID]
		cmp esi, sidecar.DFG_NONE
		je .loc_live_val
		mov ecx, dword [r15 + sidecar.HLOC_DECL_LINE]
		test ecx, ecx
		jz .loc_live_val
		lea rdi, [st.g_dfg_view]
		call sidecar.file_get
		test rax, rax
		jz .loc_live_val
		mov esi, dword [rax + sidecar.FILE_PATH_STR]
		lea rdi, [st.g_dfg_view]
		call sidecar.get_string
		test rax, rax
		jz .loc_live_val
		mov r14, rax
		lea rdi, [cmn.s_sp_lp]
		call io.write_cstr
		mov rdi, r14
		call io.write_cstr
		lea rdi, [cmn.s_colon]
		call io.write_cstr
		mov edi, dword [r15 + sidecar.HLOC_DECL_LINE]
		call io.write_dec64
		lea rdi, [cmn.s_rp]
		call io.write_cstr
	.loc_live_val:
		cmp qword [rsp + 32], 0
		je .loc_nl
		movzx eax, word [r15 + sidecar.HLOC_LOC_KIND]
		test eax, eax
		je .loc_val_stack
		cmp eax, sidecar.HLOC_KIND_ABI_REG
		je .loc_val_abis
		cmp eax, sidecar.HLOC_KIND_ARG_REG
		je .loc_val_abiarg
		jmp .loc_nl
	.loc_val_stack:
		mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
		add rsi, qword [r15 + sidecar.HLOC_FRAME_OFF]
		mov ecx, dword [r15 + sidecar.HLOC_BYTE_SIZE]
		test ecx, ecx
		jz .loc_vs_def
		cmp ecx, 8
		jbe .loc_vs_szok
	.loc_vs_def:
		mov ecx, 8
	.loc_vs_szok:
		mov r14, rcx
		mov qword [rsp + 480], 0
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		lea rdx, [rsp + 480]
		call tmem.read_mem
		cmp rax, r14
		jne .loc_val_unread
		mov r14, qword [rsp + 480]
		jmp .loc_val_pr
	.loc_val_abis:
		movzx eax, word [r15 + sidecar.HLOC_REG_OR_SLOT]
		cmp eax, 5
		jae .loc_nl
		lea rdx, [tbl_abis_uoff]
		movzx ecx, word [rdx + rax * 2]
		mov r14, qword [rsp + 64 + rcx]
		jmp .loc_val_pr
	.loc_val_abiarg:
		movzx eax, word [r15 + sidecar.HLOC_REG_OR_SLOT]
		cmp eax, 6
		jae .loc_nl
		lea rdx, [tbl_abiarg_uoff]
		movzx ecx, word [rdx + rax * 2]
		mov r14, qword [rsp + 64 + rcx]
	.loc_val_pr:
		lea rdi, [s_loc_eq]
		call io.write_cstr
		mov rdi, r14
		call io.write_hex64
		jmp .loc_nl
	.loc_val_unread:
		lea rdi, [s_loc_unread]
		call io.write_cstr
	.loc_nl:
		call io.write_nl
	.loc_nx:
		inc qword [rsp + 24]
		jmp .loc_lp
	.loc_none:
		lea rdi, [s_loc_none]
		call io.write_cstr
		jmp .done
	.loc_sym_none:
		lea rdi, [s_loc_sym_none]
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
	end
	ret

	// ============================================================================
	// Wave 3: Kscript Callbacks, Uniform Target Handlers, & Declarative Command Table
	// ============================================================================

	// ---- Thin Native-Only Command Wrappers ----
_native_trampoline:
	mov r8, rcx
	mov rcx, rdx
	mov rdx, rsi
	mov rsi, rdi
	mov edi, eax
	call exec_native_cmd
	xor eax, eax
	ret

cmd_run:
	mov eax, NCMD_RUN
	jmp _native_trampoline

cmd_attach:
	mov eax, NCMD_ATTACH
	jmp _native_trampoline

cmd_ni:
	mov eax, NCMD_NI
	jmp _native_trampoline

cmd_until:
	mov eax, NCMD_UNTIL
	jmp _native_trampoline

cmd_finish:
	mov eax, NCMD_FINISH
	jmp _native_trampoline

cmd_xregs:
	mov eax, NCMD_XREGS
	jmp _native_trampoline

cmd_effects:
	mov eax, NCMD_EFFECTS
	jmp _native_trampoline

cmd_sym:
	mov eax, NCMD_SYM
	jmp _native_trampoline

cmd_jit_sym:
	frame save rbx, r12, r13, r14, locals(path_buf: u8[320]), align 16
		mov r12, rdi
		mov r13, rsi
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .auto_pid
		cmp rdx, 319
		jae .usage
		mov r14, rdx
		mov rdi, rsp
		mov rsi, rax
		call mem.copy
		mov byte [rsp + r14], 0
		jmp .load_file
	.auto_pid:
		mov edi, dword [st.g_ctx + kapi.TargetCtx.tgid]
		test edi, edi
		jnz .fmt_pid
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		test edi, edi
		jz .no_tgt
	.fmt_pid:
		mov byte [rsp + 0], '/'
		mov byte [rsp + 1], 't'
		mov byte [rsp + 2], 'm'
		mov byte [rsp + 3], 'p'
		mov byte [rsp + 4], '/'
		mov byte [rsp + 5], 'p'
		mov byte [rsp + 6], 'e'
		mov byte [rsp + 7], 'r'
		mov byte [rsp + 8], 'f'
		mov byte [rsp + 9], '-'
		mov rdx, rdi
		lea rdi, [rsp + 10]
		mov esi, 24
		call fmt.u64_dec
		test rdx, rdx
		jz .no_tgt
		lea r8, [rsp + 10 + rax]
		mov byte [r8 + 0], '.'
		mov byte [r8 + 1], 'm'
		mov byte [r8 + 2], 'a'
		mov byte [r8 + 3], 'p'
		mov byte [r8 + 4], 0
	.load_file:
		mov rdi, rsp
		call io.read_file_dyn
		test rdx, rdx
		jz .open_err
		lea rdi, [st.g_symtab]
		mov rsi, rax
		call sym.parse_perf_map
		mov r14, rax
		lea rdi, [s_jitsym_loaded]
		call io.write_cstr
		mov rdi, r14
		call io.write_dec64
		lea rdi, [s_jitsym_from]
		call io.write_cstr
		mov rdi, rsp
		call io.write_cstr
		call io.write_nl
		jmp .ok
	.open_err:
		lea rdi, [s_jitsym_open]
		call io.write_cstr
		mov rdi, rsp
		call io.write_cstr
		call io.write_nl
		jmp .ok
	.no_tgt:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_threads:
	frame save rbx, align 16
		sub rsp, 32
		mov dword [rsp + 0], 0x65726874
		mov dword [rsp + 4], 0x00736461
		lea rsi, [rsp + 0]
		lea rdx, [rsp + 7]
		mov edi, NCMD_INFO
		xor ecx, ecx
		xor r8d, r8d
		call exec_native_cmd
		add rsp, 32
	end
	xor eax, eax
	ret

cmd_handle:
	mov eax, NCMD_HANDLE
	jmp _native_trampoline

cmd_locals:
	mov eax, NCMD_LOCALS
	jmp _native_trampoline

// ============================================================================
// Wave 4 Unified Subsystem Command Handlers
// ============================================================================

end
