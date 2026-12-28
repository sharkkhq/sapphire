// tools/defogger/commands/common.asm — Shared CLI helpers, provenance/address resolution, stop reporting, and Kscript callbacks
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "std/crypto/sha256.hydro" as sha
import "defogger/api/types.asm" as kapi
import "defogger/arch/x86/types.asm" as t
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/platform/linux/io.asm" as io
import "defogger/core/symmap.asm" as sym
import "defogger/core/abi.asm" as abi
import "defogger/core/pe.asm" as pe
import "defogger/core/offline.asm" as offl
import "defogger/core/provenance.asm" as prov
import "defogger/core/decode_hook.asm" as dec
import "defogger/core/annot.asm" as annot
import "defogger/core/analysis.asm" as anal
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/trace_actions.asm" as tact
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/dispatch.asm" as disp
import "defogger/script/types.asm" as ks
import "defogger/target/common/kscript_bridge.asm" as ksb
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/commands/state.asm" as st


if_arch x86_64
	contract path_matches_suffix
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
		stack_max 48
		stack_net 0
	end
	contract dfg_find_file_id
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract resolve_file_line
		inputs    rdi, rsi, rdx
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 160
		stack_net 0
	end
	contract free_sidecar_buf
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 16
		stack_net 0
	end
	contract verify_or_autoload_sidecar
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4928
		stack_net 0
	end
	contract print_gp_mask
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 88
		stack_net 0
	end
	contract print_file_lines
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 800
		stack_net 0
	end
	contract strip_reg_prefix
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract read_target_reg
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 512
		stack_net 0
	end
	contract _resolve_addr_atom
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 704
		stack_net 0
	end
	contract _resolve_addr_expr
		inputs    rdi, rsi, rdx
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 800
		stack_net 0
	end
	contract refresh_load_bias
		inputs none
		outputs none
		clobbers abi.volatile_gp, flags
		stack_max 4416
		stack_net 0
	end
	contract resolve_addr
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 848
		stack_net 0
	end
	contract resolve_addr_span
		inputs    rdi, rsi, rdx
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 848
		stack_net 0
	end
	contract print_addr_sym_prov
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 304
		stack_net 0
	end
	contract read_mem_clean
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract read_va
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 448
		stack_net 0
	end
	contract print_insn_at
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 560
		stack_net 0
	end
	contract run_to_temp_bp
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 6456
		stack_net 0
	end
	contract parse_gp_reg
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract parse_cond_clause
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end
	contract parse_sig_num
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract print_stop_status
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4608
		stack_net 0
	end
	contract tok_is
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
		stack_max 32
		stack_net 0
	end
	contract ks_cb_resolve_sym
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 856
		stack_net 0
	end
	contract ks_cb_emit
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract ks_cb_cmd
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1920
		stack_net 0
	end
	contract ks_cb_builtin
		callback
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 4320
			stack_net 0
		end
		contract ks_exec_line_cb
			callback
				inputs    rdi, rsi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 6560
				stack_net 0
			end
			contract ks_native_bp_eval
				inputs    rdi, rsi
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 1408
				stack_net 0
			end
			contract print_ks_val
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 80
				stack_net 0
			end
			contract run_kscript_file
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 4792
				stack_net 0
			end
			contract is_native_target
				inputs    none
				outputs   rax
				clobbers  rcx, flags
				stack_max 0
				stack_net 0
			end
			contract report_remote_stop
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 2560
				stack_net 0
			end
			contract print_arch_name
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 48
				stack_net 0
			end
			contract print_sym_if_exact
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 304
				stack_net 0
			end
			contract print_dfg_loc_inline
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 160
				stack_net 0
			end
			contract tokenize_to_cstr_argv
				inputs    rdi, rsi, rdx, rcx, r8, r9
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 64
				stack_net 0
			end
			contract target_x86_bits
				inputs    none
				outputs   rax
				clobbers  rax, flags
				stack_max 0
				stack_net 0
			end
			contract auto_select_abi
				inputs    none
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
				stack_max 64
				stack_net 0
			end
			contract print_abi_hint
				inputs    rdi, rsi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 176
				stack_net 0
			end
			contract print_ptrace_attach_diagnostic
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 224
				stack_net 0
			end
			contract read_pe_va
				inputs    rdi, rsi, rdx
				outputs   rax
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 96
				stack_net 0
			end
			contract parse_bp_options
				inputs    rdi, rsi, rdx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 272
				stack_net 0
			end
			contract copy_action_text
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 64
				stack_net 0
			end
			contract target_needs_hw_bp
				inputs    none
				outputs   rax
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 4384
				stack_net 0
			end
			contract _ci_find_substr
				inputs    rdi, rsi, rdx
				outputs   rax
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 48
				stack_net 0
			end
			contract _file_has_wine
				inputs    rdi
				outputs   rax
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 4224
				stack_net 0
			end
			contract _build_proc_pid_path
				inputs    rdi, rsi, rdx
				outputs   rax
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 96
				stack_net 0
			end
			contract target_is_wine
				inputs    none
				outputs   rax
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 4336
				stack_net 0
			end
			contract annot_get_name
				inputs    rdi
				outputs   rax, rdx
				clobbers  rcx, rsi, rdi, r8..r11, flags
				stack_max 272
				stack_net 0
			end
			contract annot_get_comment
				inputs    rdi
				outputs   rax, rdx
				clobbers  rcx, rsi, rdi, r8..r11, flags
				stack_max 272
				stack_net 0
			end
			contract out_is_json
				inputs    none
				outputs   rax
				clobbers  flags
				stack_max 0
				stack_net 0
			end
			contract out_is_tsv
				inputs    none
				outputs   rax
				clobbers  flags
				stack_max 0
				stack_net 0
			end
			contract out_is_text
				inputs    none
				outputs   rax
				clobbers  flags
				stack_max 0
				stack_net 0
			end
			contract json_str
				inputs    rdi, rsi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 96
				stack_net 0
			end
			contract json_kv_str
				inputs    rdi, rsi, rdx, rcx
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 144
				stack_net 0
			end
			contract tsv_str
				inputs    rdi, rsi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 80
				stack_net 0
			end
			contract tsv_num
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 136
				stack_net 0
			end
			contract tsv_hex
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 72
				stack_net 0
			end
			contract json_hex_val
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 80
				stack_net 0
			end
			contract json_num_val
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 136
				stack_net 0
			end
			contract json_bool_val
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 48
				stack_net 0
			end
			contract tsv_sep
				inputs    rdi
				outputs   none
				clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 56
				stack_net 0
			end
		end

		region rodata, align=8
		c_check:       byte "check", 0
		c_threads:     byte "threads", 0
		c_if:          byte "if", 0
		s_sig_int:     byte "SIGINT", 0
		s_sig_trap:    byte "SIGTRAP", 0
		s_sig_usr1:    byte "SIGUSR1", 0
		s_sig_segv:    byte "SIGSEGV", 0
		s_sig_usr2:    byte "SIGUSR2", 0
		s_sig_alrm:    byte "SIGALRM", 0
		s_sig_term:    byte "SIGTERM", 0
		s_sp:          byte " ", 0
		s_hash:        byte "#", 0
		s_colon:       byte ":", 0
		s_colon_nl:    byte ":\n", 0
		s_colon_sp:    byte ": ", 0
		s_semi_sp:     byte "; ", 0
		s_branch_arrow: byte "  ; -> ", 0
		s_comma_sp:    byte ", ", 0
		s_none_word:   byte "none", 0
		s_flags_word:  byte "flags", 0
		s_err_dfg_hash: byte "error: defogger image_hash mismatch (refusing sidecar)\n", 0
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
		s_slash:       byte "/", 0
		s_sp_lp:       byte " (", 0
		s_an_comment:  byte "  ; ", 0
		s_plus:        byte "+", 0
		s_rp:          byte ")", 0
		s_sp_lb:       byte " [", 0
		s_rb:          byte "]", 0
		s_bar:         byte " | ", 0
		s_at:          byte " at ", 0
		s_mark_cur:    byte "=> ", 0
		s_mark_sp:     byte "   ", 0
		s_detached:    byte "detached\n", 0
		s_killed_ok:   byte "killed\n", 0
		s_bp_set:      byte "breakpoint ", 0
		s_hbp_set:     byte "hbreak ", 0
		s_bp_del:      byte "deleted breakpoint ", 0
		s_no_bps:      byte "no breakpoints\n", 0
		s_watch_set:   byte "watchpoint ", 0
		s_hit_watch:   byte "hit watchpoint ", 0
		s_exec_inv:    byte " (all breakpoints invalidated)\n", 0
		s_thr_sw:      byte "switched to thread ", 0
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
		s_src_pfx:     byte "src: ", 0
		s_warn_src_hash1: byte "warning: source content_hash mismatch for ", 0
		s_warn_src_hash2: byte " (refusing to show stale/wrong source)\n", 0
		s_bytes_pfx:   byte "bytes: ", 0
		s_partial_1:   byte "partial read: ", 0
		s_partial_2:   byte " bytes (unmapped/inaccessible at ", 0
		s_err_script:  byte "error: failed to read script\n", 0
		s_err_usage:   byte "error: invalid arguments\n", 0
		s_err_notgt:   byte "error: no stopped target\n", 0
		s_err_sym:     byte "error: unknown address or symbol\n", 0
		s_err_bp:      byte "error: failed to set software breakpoint\n", 0
		s_err_hbp:     byte "error: failed to set hardware breakpoint (DR0-DR3 full or ptrace error)\n", 0
		s_err_del:     byte "error: breakpoint not found\n", 0
		s_err_mem:     byte "error: memory read failed (unmapped/inaccessible)\n", 0
		s_rparen_nl:   byte ")\n", 0
		s_arch_x16:    byte "x86-16", 0
		s_arch_x32:    byte "x86-32", 0
		s_arch_x64:    byte "x86-64", 0
		s_arch_a64:    byte "aarch64", 0
		s_arch_unk:    byte "unknown", 0
		s_unavail:     byte "<unavailable>", 0
		s_j_esc_q:     byte 92, 34, 0
		s_j_esc_bs:    byte 92, 92, 0
		s_j_esc_n:     byte 92, 110, 0
		s_j_esc_r:     byte 92, 114, 0
		s_j_esc_t:     byte 92, 116, 0
		s_j_esc_u:     byte 92, 117, 0
		s_comma1:      byte 44, 0
		s_colon_q:     byte 34, 58, 34, 0
		s_ks_true:     byte "true", 0
		s_ks_false:    byte "false", 0
		s_ks_err:      byte "kscript error: ", 0
		s_ks_assert_fail: byte "ASSERT FAIL\n", 0
		s_ks_assert_inc:  byte "ASSERT INCONCLUSIVE (unknown)\n", 0
		s_ks_assert_pass: byte "kscript ok (assertions passed: ", 0
		s_blk_kscript: byte "kscript"
		s_blk_ks:      byte "ks"
		s_blk_source:  byte "source"
		s_blk_script:  byte "script"
		s_blk_eval:    byte "eval"
		s_blk_assert:  byte "assert"
		s_blk_cond:    byte "cond"
		align 8
		exec_blocked_ptrs:
			qword s_blk_kscript, s_blk_ks, s_blk_source
			qword s_blk_script, s_blk_eval, s_blk_assert, s_blk_cond
		exec_blocked_lens:
			byte 7, 2, 6, 6, 4, 6, 4
		EXEC_BLOCKED_COUNT = 7
		s_sp2:         byte "  ", 0
		s_stopped_sig: byte "stopped by signal ", 0
		s_arrow_pc:    byte "=> ", 0
		s_abi_hint_pfx: byte "  ; ", 0
		s_hint_rets:   byte "thiscall ret", 0
		s_hint_retst:  byte "stdcall ret", 0
		s_hint_retf:   byte "fastcall ret", 0
		s_hint_retc:   byte "cdecl ret", 0
		s_hint_retw:   byte "win64 ret", 0
		s_hint_pops:   byte " 0x", 0
		s_hint_pop1:   byte ": callee pops ", 0
		s_hint_pop2:   byte " bytes (esp += ", 0
		s_hint_pop2w:  byte ")", 0
		s_hint_ret0s:  byte ": no stack args (esp += 4)", 0
		s_hint_ret0t:  byte ": no stack args (esp += 4)", 0
		s_hint_ret0f:  byte ": no stack args (esp += 4)", 0
		s_hint_ret0c:  byte " (caller cleans stack)", 0
		s_hint_ret0w:  byte " (caller cleans stack; shadow rsp+0x20)", 0
		s_hint_ind:    byte "indirect/vtable call", 0
		s_hint_this:   byte " (thiscall: this=ecx)", 0
		s_hint_stackc: byte " (stack args at [esp+4..])", 0
		s_hint_fast:   byte " (fastcall: arg0=ecx arg1=edx)", 0
		s_hint_win:    byte " (win64: this=rcx; arg1=rdx)", 0
		s_diag_esrch:  byte "hint: ESRCH - target process does not exist (exited or wrong PID)\n", 0
		s_diag_perm:   byte "hint: ptrace attach denied (EPERM/EACCES)\n", 0
		s_diag_yama:   byte "  /proc/sys/kernel/yama/ptrace_scope=", 0
		s_diag_y1:     byte " (restricted: only descendants or CAP_SYS_PTRACE may attach)\n", 0
		s_diag_y2:     byte " (admin-only attach: requires CAP_SYS_PTRACE/root)\n", 0
		s_kw_if:       byte "if", 0
		s_kw_once:     byte "once", 0
		s_kw_stop_after: byte "stop-after", 0
		s_kw_fmt:      byte "fmt", 0
		s_kw_out:      byte "out", 0
		s_kw_do:       byte "do", 0
		s_kw_text:     byte "text", 0
		s_kw_tsv:      byte "tsv", 0
		s_kw_json:     byte "json", 0
		s_kw_stdout:   byte "stdout", 0
		s_kw_dash:     byte "-", 0
		s_wine_sub:    byte "wine", 0
		s_ntdll_sub:   byte "ntdll.dll", 0
		s_proc_prefix: byte "/proc/", 0
		s_suffix_cmdline: byte "/cmdline", 0
		s_suffix_maps: byte "/maps", 0
		s_auto_hw_notice: byte "[auto] Wine/compat32 target detected: using hardware breakpoint\n", 0
		s_diag_y3:     byte " (attach disabled by Yama)\n", 0
		s_diag_y0:     byte " (unrestricted; check uid/capabilities)\n", 0
		s_diag_yu:     byte " (unavailable; check uid/capabilities)\n", 0
		s_diag_fix1:   byte "  fix: launch under defogger so the target is a traced child: defogger -- <cmd> [args] (or run <cmd>);\n", 0
		s_diag_fix2:   byte "       temporary: sudo sysctl kernel.yama.ptrace_scope=0; or grant CAP_SYS_PTRACE;\n", 0
		s_diag_fix3:   byte "  note: Wine guest processes inherit ptrace permissions when spawned by defogger -- wine <exe>.\n", 0
		s_diag_path:   byte "/proc/sys/kernel/yama/ptrace_scope", 0
		s_diag_generr: byte "hint: attach failed; verify PID, permissions, and Yama ptrace_scope (defogger -- <cmd> avoids attach)\n", 0
		end

		region text, align=16
		// ---- Helper: path_matches_suffix(full_cstr=rdi, query_ptr=rsi, query_len=rdx) -> rax=(1/0) ----
		path_matches_suffix:
			frame save rbx, r12, r13, align 16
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
			end
			ret

			// ---- Helper: dfg_find_file_id(file_ptr=rdi, file_len=rsi) -> (rax=file_id, rdx=ok) ----
		dfg_find_file_id:
			frame save rbx, r12, r13, r14, align 16
				mov r12, rdi
				mov r13, rsi
				mov r14, qword [st.g_dfg_view + sidecar.DefoggerView.files_cnt]
				xor ebx, ebx
			.kff_lp:
				cmp rbx, r14
				jae .kff_no
				mov rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_ptr]
				imul rcx, rbx, sidecar.DFG_FILE_SZ
				mov esi, dword [rax + rcx]  // path_str
				lea rdi, [st.g_dfg_view]
				call sidecar.get_string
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
			end
			ret

			// ---- Helper: resolve_file_line(file_ptr=rdi, file_len=rsi, line_num=rdx) -> (rax=va, rdx=ok) ----
		resolve_file_line:
			frame save rbx, r12, r13, locals(buf: u8[32]), align 16
				mov rbx, rdi                // file_ptr
				mov r12, rsi                // file_len
				mov r13, rdx                // line_num

				cmp dword [st.g_dfg_loaded], 0
				je .rfl_list
				mov rdi, rbx
				mov rsi, r12
				call dfg_find_file_id
				test rdx, rdx
				jz .rfl_no
				lea rdi, [st.g_dfg_view]
				mov rsi, rax                // file_id
				mov rdx, r13                // line
				mov rcx, rsp                // out_u64[1]
				mov r8d, 1
				call sidecar.line_to_addrs
				test rax, rax
				jz .rfl_no
				mov rax, qword [rsp]
				add rax, qword [st.g_load_bias]
				mov edx, 1
				jmp .rfl_out

			.rfl_list:
				// Fallback: scan g_provs for matching file suffix + line_num
				xor ecx, ecx
			.rfl_llp:
				cmp ecx, dword [st.g_provtab + kapi.ProvTable.count]
				jae .rfl_no
				mov rax, qword [st.g_provtab + kapi.ProvTable.entries]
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
				add rax, qword [st.g_load_bias]
				mov edx, 1
				jmp .rfl_out
			.rfl_lnx:
				inc ecx
				jmp .rfl_llp
			.rfl_no:
				xor eax, eax
				xor edx, edx
			.rfl_out:
			end
			ret

			// ---- Helper: free_sidecar_buf() ----
			// Unmaps a previously loaded dynamic sidecar mapping and zeroes pointer/len.
		free_sidecar_buf:
			mov rdi, qword [st.g_dfg_ptr]
			test rdi, rdi
			jz .zero
			mov rsi, qword [st.g_dfg_len]
			test rsi, rsi
			jz .zero
			sub rsp, 8
			call linux.munmap
			add rsp, 8
		.zero:
			mov qword [st.g_dfg_ptr], 0
			mov qword [st.g_dfg_len], 0
			ret

			// ---- Helper: verify_or_autoload_sidecar(prog_cstr=rdi) ----
			// If -g was not explicitly passed, tries to auto-load <prog>.sidecar.
			// If any .defogger is loaded, verifies its SHA-256 image_hash against <prog>.
		verify_or_autoload_sidecar:
			frame save rbx, locals(buf: u8[48]), align 16
				// [rsp+0..31]=sha256 digest
				mov rbx, rdi                // prog_cstr

				cmp dword [st.g_dfg_explicit], 0
				jne .chk_hash

				// Auto-load <prog>.defogger if present
				mov dword [st.g_dfg_loaded], 0
				mov dword [st.g_dfg_verified], 0
				call free_sidecar_buf
				mov rdi, rbx
				call str.len
				cmp rax, 4000
				jae .done
				push rax
				lea rdi, [st.g_path_buf]
				mov rsi, rbx
				mov rdx, rax
				call mem.copy
				pop rax
				lea rcx, [st.g_path_buf]
				mov byte [rcx + rax + 0], '.'
				mov byte [rcx + rax + 1], 'd'
				mov byte [rcx + rax + 2], 'e'
				mov byte [rcx + rax + 3], 'f'
				mov byte [rcx + rax + 4], 'o'
				mov byte [rcx + rax + 5], 'g'
				mov byte [rcx + rax + 6], 'g'
				mov byte [rcx + rax + 7], 'e'
				mov byte [rcx + rax + 8], 'r'
				mov byte [rcx + rax + 9], 0
				mov rdi, rcx
				call io.read_file_dyn
				test rdx, rdx
				jnz .parse_dfg

				// Fallback: if <prog> is a EXE1 binary with a DBG0 external map basename, auto-load <dir>/<dbg0_name>
				mov rdi, rbx
				lea rsi, [st.g_gpu_img_buf]
				mov edx, 262144
				call io.read_file
				test rdx, rdx
				jz .done
				cmp rax, 64
				jb .done
				lea r8, [st.g_gpu_img_buf]
				cmp dword [r8], 0x31455845          // "EXE1"
				jne .done
				movzx r9d, byte [r8 + 7]            // seg_count
				movzx r10d, byte [r8 + 8]           // ext_count
				cmp r9d, 8
				ja .done
				cmp r10d, 8
				ja .done
				shl r9, 5
				add r9, 64                          // ext table offset
				mov r11, r10
				shl r11, 4
				add r11, r9
				cmp r11, rax
				ja .done
				xor ecx, ecx
			.exe_ext_lp:
				cmp rcx, r10
				jae .done
				mov r11, rcx
				shl r11, 4
				add r11, r9
				cmp dword [r8 + r11], 0x30474244    // "DBG0"
				je .exe_dbg0_hit
				inc rcx
				jmp .exe_ext_lp
			.exe_dbg0_hit:
				mov edi, dword [r8 + r11 + 8]       // file_off
				mov esi, dword [r8 + r11 + 12]      // size
				cmp esi, 40
				jb .done
				lea rcx, [rdi + rsi]
				cmp rcx, rax
				ja .done
				movzx edx, word [r8 + rdi + 32]     // name_len
				test edx, edx
				jz .done
				cmp edx, 256
				ja .done
				lea rcx, [rdx + 40]
				cmp rcx, rsi
				ja .done
				// Reject path separators in DBG0 basename
				lea r9, [r8 + rdi + 40]
				xor ecx, ecx
			.exe_chk_nm:
				cmp rcx, rdx
				jae .exe_build_path
				cmp byte [r9 + rcx], '/'
				je .done
				inc rcx
				jmp .exe_chk_nm
			.exe_build_path:
				// Copy dirname(rbx) + '/' (if any) into g_path_buf, then append DBG0 basename
				mov qword [rsp + 32], rdi           // save dbg0_off across str.len
				mov qword [rsp + 40], rdx           // save name_len across str.len
				mov rdi, rbx
				call str.len
				mov r9, qword [rsp + 32]
				mov r10, qword [rsp + 40]
				mov rcx, rax
			.exe_find_slash:
				test rcx, rcx
				jz .exe_no_dir
				dec rcx
				cmp byte [rbx + rcx], '/'
				jne .exe_find_slash
				inc rcx                             // include trailing '/'
				jmp .exe_have_dir
			.exe_no_dir:
				xor ecx, ecx
			.exe_have_dir:
				lea rax, [rcx + r10 + 1]
				cmp rax, 4096
				jae .done
				lea rdi, [st.g_path_buf]
				xor esi, esi
			.exe_cp_dir:
				cmp rsi, rcx
				jae .exe_cp_nm
				mov al, byte [rbx + rsi]
				mov byte [rdi + rsi], al
				inc rsi
				jmp .exe_cp_dir
			.exe_cp_nm:
				lea r8, [st.g_gpu_img_buf]
				lea r8, [r8 + r9 + 40]
				xor esi, esi
			.exe_cp_nm_lp:
				cmp rsi, r10
				jae .exe_cp_done
				mov al, byte [r8 + rsi]
				mov byte [rdi + rcx], al
				inc rcx
				inc rsi
				jmp .exe_cp_nm_lp
			.exe_cp_done:
				mov byte [rdi + rcx], 0
				call io.read_file_dyn
				test rdx, rdx
				jz .done

			.parse_dfg:
				mov qword [st.g_dfg_ptr], rax
				mov qword [st.g_dfg_len], rdx
				lea rdi, [st.g_dfg_view]
				mov rsi, rax
				call sidecar.parse
				test rax, rax
				jnz .dfg_parse_fail
				mov dword [st.g_dfg_loaded], 1
				lea rdi, [st.g_srcpath]
				lea rsi, [st.g_path_buf]
				call prov.srcpath_set_sidecar_path

			.chk_hash:
				cmp dword [st.g_dfg_loaded], 0
				je .done
				mov rdi, rbx
				mov rsi, rsp                // 32-byte digest out
				call io.sha256_file
				test rax, rax
				jz .hash_mismatch
				mov rdi, rsp
				mov rsi, qword [st.g_dfg_ptr]
				add rsi, sidecar.HDR_IMAGE_HASH
				mov edx, 32
				call mem.eq
				test rax, rax
				jz .hash_mismatch
				mov dword [st.g_dfg_verified], 1
				// Auto-index .defogger GPU shader content hashes from target binary
				mov eax, dword [st.g_dfg_loaded]
				mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
				cmp qword [st.g_dfg_view + sidecar.DefoggerView.shaders_cnt], 0
				je .done
				mov rdi, rbx
				lea rsi, [st.g_gpu_img_buf]
				mov edx, 262144
				call io.read_file
				test rdx, rdx
				jz .done
				mov rcx, rax
				lea rdi, [st.g_gpu_ent]
				lea rsi, [st.g_dfg_view]
				lea rdx, [st.g_gpu_img_buf]
				call gent.index_dfg_image
				jmp .done

			.hash_mismatch:
				mov dword [st.g_dfg_loaded], 0
				mov dword [st.g_dfg_verified], 0
				call free_sidecar_buf
				lea rdi, [s_err_dfg_hash]
				call io.write_cstr
				jmp .done
			.dfg_parse_fail:
				call free_sidecar_buf
			.done:
			end
			ret

			// ---- Helper: print_gp_mask(gp_mask=rdi, flags_bit=rsi) ----
			// Prints comma-separated x86-64 GP register names (+ optional "flags"), or "none".
		print_gp_mask:
			frame save rbx, r12, r13, r14, align 16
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
			end
			ret

			// ---- Helper: print_file_lines(dfg_file_ptr=rdi, target_line=rsi, single_only=rdx) -> rax=ok(1/0) ----
			// Resolves recorded path via g_srcpath (-d/dir dirs, .defogger dir, CWD), verifies SHA-256
			// content_hash against DFGR FILES entry before printing. Refuses stale/wrong source with
			// an explicit warning on hash mismatch.
		print_file_lines:
			frame save rbx, r12, r13, r14, r15, locals(buf: u8[80]), align 16
				// [rsp+0]=lo_line, [rsp+8]=hi_line, [rsp+16]=single_only,
				// [rsp+24]=dfg_file_ptr, [rsp+32]=rec_path, [rsp+40]=saw_mismatch,
				// [rsp+48..79]=sha256_digest(32)
				mov qword [rsp + 24], rdi   // dfg_file_ptr
				mov r12, rsi                // target_line
				mov qword [rsp + 16], rdx
				mov qword [rsp + 40], 0     // saw_mismatch = 0

				// Resolve recorded path string from DFGR FILES entry
				mov esi, dword [rdi + sidecar.FILE_PATH_STR]
				lea rdi, [st.g_dfg_view]
				call sidecar.get_string
				test rax, rax
				jz .pfl_fail
				mov qword [rsp + 32], rax   // rec_path

				// Probe candidate paths in search order; verify SHA-256 content_hash before accepting
				xor ebx, ebx                // cand_idx = 0
			.pfl_cand_lp:
				lea rdi, [st.g_srcpath]
				mov rsi, qword [rsp + 32]
				mov rdx, rbx
				lea rcx, [st.g_src_cand_buf]
				mov r8d, 512
				call prov.srcpath_format_candidate
				test rax, rax
				jz .pfl_no_match
				lea rdi, [st.g_src_cand_buf]
				lea rsi, [st.g_src_buf]
				mov edx, 262144
				call io.read_file
				test rdx, rdx
				jz .pfl_cand_nx
				mov r14, rax                // bytes_read
				// Compute SHA-256 of loaded source bytes
				lea rdi, [st.g_src_buf]
				mov rsi, r14
				lea rdx, [rsp + 48]
				call sha.hash
				// Compare against DFGR FILES content_hash (32 bytes)
				lea rdi, [rsp + 48]
				mov rsi, qword [rsp + 24]
				add rsi, sidecar.FILE_HASH
				mov edx, 32
				call mem.eq
				test rax, rax
				jnz .pfl_verified
				// Hash mismatch: record first mismatched path and keep checking remaining dirs
				cmp qword [rsp + 40], 0
				jne .pfl_cand_nx
				mov qword [rsp + 40], 1
				lea rdi, [st.g_src_mis_buf]
				lea rsi, [st.g_src_cand_buf]
				mov edx, 512
				call mem.copy
			.pfl_cand_nx:
				inc rbx
				jmp .pfl_cand_lp

			.pfl_no_match:
				cmp qword [rsp + 40], 0
				je .pfl_fail
				lea rdi, [s_warn_src_hash1]
				call io.write_cstr
				lea rdi, [st.g_src_mis_buf]
				call io.write_cstr
				lea rdi, [s_warn_src_hash2]
				call io.write_cstr
				mov eax, 1
				jmp .pfl_out

			.pfl_verified:
				lea r13, [st.g_src_buf]        // cur
				add r14, r13                // end = g_src_buf + bytes_read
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
			end
			ret

			// ---- Helper: strip_reg_prefix(ptr=rdi, len=rsi) -> (rax=inner_ptr, rdx=inner_len) ----
			// Accepts canonical register spellings: rax, $rax, %rax, reg.rax
		strip_reg_prefix:
			test rsi, rsi
			jz .none
			movzx eax, byte [rdi]
			cmp al, '$'
			je .one
			cmp al, '%'
			je .one
			cmp rsi, 4
			jb .none
			cmp byte [rdi], 'r'
			jne .none
			cmp byte [rdi + 1], 'e'
			jne .none
			cmp byte [rdi + 2], 'g'
			jne .none
			cmp byte [rdi + 3], '.'
			jne .none
			lea rax, [rdi + 4]
			lea rdx, [rsi - 4]
			ret
		.one:
			lea rax, [rdi + 1]
			lea rdx, [rsi - 1]
			ret
		.none:
			mov rax, rdi
			mov rdx, rsi
			ret

			// ---- Helper: read_target_reg(ptr=rdi, len=rsi, out_val=rdx) -> rax=ok(1/0) ----
			// Reads a live register by name through the common TargetDesc dispatch.
		read_target_reg:
			frame save rbx, r12, r13, locals(desc: u8[64]), align 16
				mov rbx, rdx                // out_val*
				mov r12, rdi
				mov r13, rsi
				mov rdi, r12
				mov rsi, r13
				call strip_reg_prefix
				test rdx, rdx
				jz .fail
				cmp rdx, 63
				ja .fail
				mov r12, rax                // inner name ptr
				mov r13, rdx                // inner name len
				lea rdi, [st.g_target]
				mov rsi, rsp
				call disp.describe
				test rax, rax
				js .fail
				mov rdi, rsp
				mov rsi, r12
				mov rdx, r13
				call disp.find_reg_by_name
				test rax, rax
				js .fail
				mov rsi, rax
				lea rdi, [st.g_target]
				mov rdx, rbx
				call disp.read_reg
				test rax, rax
				js .fail
				mov eax, 1
				jmp .out
			.fail:
				xor eax, eax
			.out:
			end
			ret

			// ---- Helper: _resolve_addr_atom(tok=rdi, len=rsi) -> (rax=va, rdx=ok) ----
			// Priority: literal -> explicit-prefixed register ($/%/reg.) -> PE/file:line/symbol ->
			// annotation -> bare register fallback. Bare register names never shadow symbols.
		_resolve_addr_atom:
			frame save rbx, r12, locals(buf: u8[144], val: u64), align 16
				mov rbx, rdi
				mov r12, rsi
				test r12, r12
				jz .fail

				// 1. Hex/dec literal
				mov rdi, rbx
				mov rsi, r12
				call clip.parse_u64
				test rdx, rdx
				jnz .ok

				// 1a. Explicitly prefixed register: $rax, %rax, reg.rax
				mov rdi, rbx
				mov rsi, r12
				call strip_reg_prefix
				cmp rax, rbx
				jne .explicit_reg
				cmp rdx, r12
				jne .explicit_reg
				jmp .try_pe_expr
			.explicit_reg:
				mov rdi, rbx
				mov rsi, r12
				lea rdx, [rsp + 144]
				call read_target_reg
				test rax, rax
				jz .try_pe_expr
				mov rax, qword [rsp + 144]
				mov edx, 1
				jmp .ok

				// 1b. PE module expression: @module, @module+0xRVA, @module!export, module!export
			.try_pe_expr:
				cmp byte [rbx], '@'
				je .pe_go
				xor ecx, ecx
			.pe_bang_scan:
				cmp rcx, r12
				jae .try_file_line
				cmp byte [rbx + rcx], '!'
				je .pe_go
				inc rcx
				jmp .pe_bang_scan
			.pe_go:
				mov rdi, rbx
				mov rsi, r12
				call pe.resolve_expr
				test rdx, rdx
				jnz .ok

			.try_file_line:
				// 2. file:line
				mov rdi, rbx
				mov rsi, r12
				call clip.parse_file_line
				test r8, r8
				jz .try_dfg_sym
				mov rdi, rax
				mov rsi, rdx
				mov rdx, rcx
				call resolve_file_line
				test rdx, rdx
				jnz .ok

			.try_dfg_sym:
				cmp dword [st.g_dfg_loaded], 0
				je .try_map_sym
				cmp r12, 127
				jae .try_map_sym
				mov rdi, rsp
				mov rsi, rbx
				mov rdx, r12
				call mem.copy
				mov byte [rsp + r12], 0
				lea rdi, [st.g_dfg_view]
				mov rsi, rsp
				call sidecar.find_sym_by_name
				test rax, rax
				jz .try_map_sym
				mov rax, qword [rax + sidecar.SYM_ADDR]
				add rax, qword [st.g_load_bias]
				mov edx, 1
				jmp .ok

			.try_map_sym:
				lea rdi, [st.g_symtab]
				mov rsi, rbx
				mov rdx, r12
				call sym.find_by_name
				test rdx, rdx
				jnz .map_found
				// persistent annotation renames
				mov rdi, rbx
				mov rsi, r12
				call annot.find_sym_by_name
				test rdx, rdx
				jnz .ok

				// 3. Bare register fallback (only after symbols/annotations fail)
				mov rdi, rbx
				mov rsi, r12
				lea rdx, [rsp + 144]
				call read_target_reg
				test rax, rax
				jz .fail
				mov rax, qword [rsp + 144]
				mov edx, 1
				jmp .ok
			.fail:
				xor eax, eax
				xor edx, edx
				jmp .ok
			.map_found:
				add rax, qword [st.g_load_bias]
			.ok:
			end
			ret

			// ---- Helper: _resolve_addr_expr(cur=rdi, end=rsi, out_next=rdx) -> (rax=va, rdx=ok) ----
			// Parses atoms separated by + or - strictly left-associatively across attached
			// operators ($r12-8+12) and whitespace tokens ($r12 - 8 + 12).
		_resolve_addr_expr:
			frame save rbx, r12, r13, r14, r15, locals(v_acc: u64, v_pend: u64, v_have: u64, v_tptr: u64, v_tlen: u64, v_after: u64), align 16
				mov r12, rsi                // end
				mov r13, rdx                // out_next*
				mov r14, rdi                // scan ptr
				mov qword [rsp + 0], 0      // acc
				mov qword [rsp + 8], 0      // pending op (0/'+'/'-')
				mov qword [rsp + 16], 0     // have_acc
			.next_tok:
				mov rdi, r14
				mov rsi, r12
				call clip.next_tok
				test rdx, rdx
				jz .no_more_tokens
				mov qword [rsp + 24], rax   // token ptr
				mov qword [rsp + 32], rdx   // token len
				mov qword [rsp + 40], rcx   // after token
				// If we have an accumulated value and no pending operator, a new
				// token must start with '+/-' or the expression stops here.
				cmp qword [rsp + 16], 0
				je .tok_go
				cmp qword [rsp + 8], 0
				jne .tok_go
				movzx eax, byte [rax]
				cmp al, '+'
				je .tok_go
				cmp al, '-'
				je .tok_go
				jmp .stop_before_tok
			.tok_go:
				mov r15, qword [rsp + 24]
				movzx eax, byte [r15]
				cmp al, '+'
				je .split_token
				cmp al, '-'
				je .split_token
				// Whole-token atom first preserves PE @mod+off, file:line, symbols
				mov rdi, r15
				mov rsi, qword [rsp + 32]
				call _resolve_addr_atom
				test rdx, rdx
				jz .split_token
				cmp qword [rsp + 16], 0
				jne .whole_apply
				mov qword [rsp + 0], rax
				mov qword [rsp + 16], 1
				jmp .tok_done
			.whole_apply:
				mov rcx, qword [rsp + 8]
				cmp cl, '+'
				je .whole_add
				cmp cl, '-'
				jne .stop_before_tok
				sub qword [rsp + 0], rax
				jmp .whole_clear
			.whole_add:
				add qword [rsp + 0], rax
			.whole_clear:
				mov qword [rsp + 8], 0
			.tok_done:
				mov r14, qword [rsp + 40]
				jmp .next_tok

			.split_token:
				mov r15, qword [rsp + 24]   // pos
				mov rbx, r15
				add rbx, qword [rsp + 32]   // token end
			.split_lp:
				cmp r15, rbx
				jae .split_done
				movzx eax, byte [r15]
				cmp al, '+'
				je .split_op
				cmp al, '-'
				je .split_op
				mov rcx, r15
			.scan_atom:
				cmp rcx, rbx
				jae .atom_end
				movzx eax, byte [rcx]
				cmp al, '+'
				je .atom_end
				cmp al, '-'
				je .atom_end
				inc rcx
				jmp .scan_atom
			.atom_end:
				mov r14, rcx            // atom end (preserved across call)
				mov rsi, rcx
				sub rsi, r15
				mov rdi, r15
				call _resolve_addr_atom
				test rdx, rdx
				jz .fail
				cmp qword [rsp + 16], 0
				jne .split_apply
				mov qword [rsp + 0], rax
				mov qword [rsp + 16], 1
				jmp .split_atom_next
			.split_apply:
				mov rcx, qword [rsp + 8]
				cmp cl, '+'
				je .split_add
				cmp cl, '-'
				jne .fail
				sub qword [rsp + 0], rax
				jmp .split_atom_clear
			.split_add:
				add qword [rsp + 0], rax
			.split_atom_clear:
				mov qword [rsp + 8], 0
			.split_atom_next:
				mov r15, r14
				jmp .split_lp
			.split_op:
				cmp qword [rsp + 8], 0
				jne .fail
				cmp qword [rsp + 16], 0
				je .fail
				mov byte [rsp + 8], al
				inc r15
				jmp .split_lp
			.split_done:
				mov r14, qword [rsp + 40]
				jmp .next_tok

			.no_more_tokens:
				cmp qword [rsp + 8], 0
				jne .fail
				cmp qword [rsp + 16], 0
				je .fail
				test r13, r13
				jz .end_ok
				mov qword [r13], r12
			.end_ok:
				mov rax, qword [rsp + 0]
				mov edx, 1
				jmp .out
			.stop_before_tok:
				test r13, r13
				jz .stop_ok
				mov rax, qword [rsp + 24]
				mov qword [r13], rax
			.stop_ok:
				mov rax, qword [rsp + 0]
				mov edx, 1
				jmp .out
			.fail:
				test r13, r13
				jz .fail_ret
				mov qword [r13], 0
			.fail_ret:
				xor eax, eax
				xor edx, edx
			.out:
			end
			ret

		// nm reports linked addresses for ET_EXEC and relative addresses for
		// PIE. Use the mapped executable's ELF type for either target width.
		refresh_load_bias:
			frame save rbx, locals(header: u8[20]), align 16
				mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
				xor esi, esi
				call io.compute_load_bias
				mov rbx, rax
				test rax, rax
				jz .commit
				cmp dword [st.g_dfg_loaded], 0
				je .elf
				sub rbx, qword [st.g_dfg_view + sidecar.DefoggerView.image_org]
				jmp .commit
			.elf:
				mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
				mov rsi, rbx
				mov rdx, rsp
				mov ecx, 20
				call tmem.read_mem
				cmp rax, 20
				jne .fixed
				cmp dword [rsp], 0x464c457f
				jne .fixed
				cmp word [rsp + 16], 3 // ET_DYN
				je .commit
			.fixed:
				xor ebx, ebx
			.commit:
				mov qword [st.g_load_bias], rbx
			end
			ret

			// ---- Helper: resolve_addr(tok=rdi, len=rsi) -> (rax=va, rdx=ok) ----
		resolve_addr:
			frame save rbx, r12, locals(next: u64), align 16
				mov rbx, rdi
				lea r12, [rdi + rsi]
				mov rsi, r12
				lea rdx, [rsp]
				call _resolve_addr_expr
				test rdx, rdx
				jz .out
				cmp qword [rsp], r12
				je .out
				xor eax, eax
				xor edx, edx
			.out:
			end
			ret

			// ---- Helper: resolve_addr_span(cur=rdi, end=rsi, out_next=rdx) -> (rax=va, rdx=ok) ----
		resolve_addr_span:
			jmp _resolve_addr_expr

			// ---- Helper: print_addr_sym_prov(addr=rdi) ----
			// Prints "0x<va>" + optional " (<sym>+0x<off>)" + optional " [<file>:<line>]"
		print_addr_sym_prov:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi                // va
				call io.write_hex64
				// persistent annotation name/comment override
				mov rdi, rbx
				call annot_get_name
				test rax, rax
				jz .an_try_comment
				push rax
				push rdx
				lea rdi, [s_sp_lp]
				call io.write_cstr
				pop rsi
				pop rdi
				call io.write_str
				lea rdi, [s_rp]
				call io.write_cstr
			.an_try_comment:
				mov rdi, rbx
				call annot_get_comment
				test rax, rax
				jz .an_done
				mov r12, rax
				mov r13, rdx
				lea rdi, [s_an_comment]
				call io.write_cstr
				mov rdi, r12
				mov rsi, r13
				call io.write_str
			.an_done:
				mov rdi, rbx
				call pe.write_va_sym
				test rax, rax
				jnz .done
				mov r13, rbx
				sub r13, qword [st.g_load_bias] // link_addr

				cmp dword [st.g_dfg_loaded], 0
				je .map_sym

				// .defogger symbol lookup
				lea rdi, [st.g_dfg_view]
				xor esi, esi
				mov rdx, r13
				call sidecar.find_sym_by_addr
				test rax, rax
				jz .dfg_prov
				mov r12, rax                // Symbol*
				mov esi, dword [r12 + sidecar.SYM_QUAL_STR]
				lea rdi, [st.g_dfg_view]
				call sidecar.get_string
				test rax, rax
				jz .dfg_prov
				push rax
				lea rdi, [s_sp_lp]
				call io.write_cstr
				pop rdi
				call io.write_cstr
				mov rax, r13
				sub rax, qword [r12 + sidecar.SYM_ADDR]
				test rax, rax
				jz .dfg_sym_cl
				push rax
				lea rdi, [s_plus]
				call io.write_cstr
				pop rdi
				call io.write_hex64
			.dfg_sym_cl:
				lea rdi, [s_rp]
				call io.write_cstr

			.dfg_prov:
				lea rdi, [st.g_dfg_view]
				xor esi, esi
				mov rdx, r13
				call sidecar.addr_to_range
				test rax, rax
				jz .done
				mov r12, rax                // Range*
				mov eax, dword [r12 + sidecar.RNG_FILE_ID]
				cmp eax, sidecar.DFG_NONE
				je .done
				cmp rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_cnt]
				jae .done
				mov ecx, dword [r12 + sidecar.RNG_LINE]
				test ecx, ecx
				jz .done
				imul rax, rax, sidecar.DFG_FILE_SZ
				add rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_ptr]
				mov esi, dword [rax]        // path_str
				lea rdi, [st.g_dfg_view]
				call sidecar.get_string
				test rax, rax
				jz .done
				push rax
				lea rdi, [s_sp_lb]
				call io.write_cstr
				pop rdi
				call io.write_cstr
				lea rdi, [s_colon]
				call io.write_cstr
				mov edi, dword [r12 + sidecar.RNG_LINE]
				call io.write_dec64
				lea rdi, [s_rb]
				call io.write_cstr
				jmp .done

			.map_sym:
				// Fallback: --map symbol lookup
				lea rdi, [st.g_symtab]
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
				lea rdi, [st.g_provtab]
				mov rsi, r13
				call prov.lookup_addr
				test rdx, rdx
				jz .done
				lea rdi, [st.g_provtab]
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
			end
			ret

			// ---- Helper: read_mem_clean(addr=rdi, buf=rsi, len=rdx) -> rax=got_bytes ----
			// Reads target memory and overlays orig_byte for any active SW breakpoints in range.
		read_mem_clean:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi                // addr
				mov r12, rsi                // buf
				mov rcx, rdx                // len
				mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
				mov rsi, rbx
				mov rdx, r12
				call tmem.read_mem
				test rax, rax
				jle .done
				mov r13, rax                // got
				// Overlay active SW BP orig_bytes
				xor ecx, ecx
				lea r8, [st.g_bps]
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
			end
			ret

			// ---- Helper: print_insn_at(addr=rdi, marker=rsi) -> rax=insn_len_or_0 ----
			// Reads up to 15 clean bytes, decodes with x86_decode, prints "=> 0x<addr>: <insn>" + branch target.
		print_insn_at:
			frame save rbx, r12, r13, locals(buf: u8[224]), align 16
				// [rsp+0..191]=X86Insn(192B), [rsp+192..207]=bytes(16B)
				mov rbx, rdi                // addr
				mov r12, rsi                // marker (1="=> ", 0="   ")

				mov rdi, rbx
				lea rsi, [rsp + 192]
				mov edx, 15
				call read_mem_clean
				test rax, rax
				jle .fail

				mov r9, rax
				call target_x86_bits
				mov r8, rax
				lea rdi, [rsp + 192]
				mov rsi, r9
				mov rdx, rbx
				mov rcx, rsp
				call dec.decode_structured_bits

				mov rdi, rsp
				lea rsi, [st.g_dec_buf]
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
				lea rdi, [st.g_dec_buf]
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
				mov rdi, rsp
				mov rsi, rbx
				call print_abi_hint
				call io.write_nl

				xor eax, eax
				cmp byte [rsp + t.X86Insn.status], t.X86_OK
				jne .out
				movzx eax, byte [rsp + t.X86Insn.length]
				jmp .out
			.fail:
				xor eax, eax
			.out:
			end
			ret

			// ---- Helper: run_to_temp_bp(addr=rdi) ----
			// Returns 1 if continue was requested, 0 on installation failure.
		run_to_temp_bp:
			frame save rbx, r12, locals(trap_byte: u8), align 16
				mov rbx, rdi                // target addr
				xor r12d, r12d              // temp_bp_id = 0

				// Check if an owned SW BP already exists at target addr
				lea rdi, [st.g_ctx]
				mov rsi, rbx
				call bpt.find_sw_by_addr
				test rax, rax
				jz .install
				// A disabled, conditional or auto-continuing breakpoint cannot
				// stand in for a temporary stop. Leave the user's entry intact.
				cmp byte [rax + kapi.BpEntry.enabled], 1
				jne .err
				cmp byte [rax + kapi.BpEntry.cond_kind], kapi.COND_NONE
				jne .err
				cmp byte [rax + kapi.BpEntry.is_tracepoint], 0
				jne .err
				cmp word [rax + kapi.BpEntry.action_len], 0
				jne .err
				jmp .verify

			.install:
				lea rdi, [st.g_ctx]
				mov rsi, rbx
				call bpt.add_sw
				cmp rdx, 1
				jne .err
				test eax, eax
				jz .err
				mov r12, rax                // temp_bp_id
			.verify:
				// Raw memory, without the original-byte overlay used for disassembly.
				mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
				mov rsi, rbx
				mov rdx, rsp
				mov ecx, 1
				call tmem.read_mem
				cmp rax, 1
				jne .rollback
				cmp byte [rsp], 0xcc
				jne .rollback
				lea rdi, [st.g_ctx]
				call ptc.cont
				// Clean up temp BP if target is still stopped
				test r12, r12
				jz .resumed
				cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
				jne .resumed
				// If we stopped at our temp BP, convert stop_reason to STOP_STEP
				mov eax, dword [st.g_ctx + kapi.TargetCtx.stopped_sw_bp]
				cmp eax, r12d
				jne .del_only
				mov dword [st.g_ctx + kapi.TargetCtx.stop_reason], kapi.STOP_STEP
			.del_only:
				lea rdi, [st.g_ctx]
				mov rsi, r12
				call bpt.delete_bp
			.resumed:
				mov eax, 1
				jmp .done
			.rollback:
				test r12, r12
				jz .err
				lea rdi, [st.g_ctx]
				mov rsi, r12
				call bpt.delete_bp
			.err:
				lea rdi, [s_err_bp]
				call io.write_cstr
				xor eax, eax
			.done:
			end
			ret

			// ---- Helper: parse_gp_reg(ptr=rdi, len=rsi) -> (rax=reg_idx_0_15, rdx=ok) ----
		parse_gp_reg:
			frame save rbx, r12, r13, align 16
				mov r12, rdi
				mov r13, rsi
				mov rdi, r12
				mov rsi, r13
				call strip_reg_prefix
				test rdx, rdx
				jz .pgr_no
				mov r12, rax
				mov r13, rdx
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
				jmp .pgr_out
			.pgr_no:
				xor eax, eax
				xor edx, edx
			.pgr_out:
			end
			ret

			// ---- Helper: parse_cond_clause(cur=rdi, end=rsi, bp_entry=rdx) -> rax=(0=none, 1=ok, -1=err) ----
			// Parses optional "if <reg> <op> <imm>" and populates bp_entry->cond_*
		parse_cond_clause:
			frame save rbx, r12, r13, r14, r15, align 16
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
				do native
					let op_ch @ rcx
					match op_ch
						when '=' goto .pcc_eq
						when '!' goto .pcc_ne
						when '<' goto .pcc_le
						when '>' goto .pcc_ge
						else
							jmp .pcc_err
					end
				end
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
			end
			ret

			// ---- Helper: parse_sig_num(ptr=rdi, len=rsi) -> (rax=sig_1_63, rdx=ok) ----
		parse_sig_num:
			frame save rbx, r12, align 16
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
			end
			ret

			// ---- Helper: parse_bp_options(cur=rdi, end=rsi, entry=rdx) -> rax (0 ok, -1 err) ----
			// Parses optional breakpoint/tracepoint/watch clauses: if <cond> | once | stop-after N |
			// fmt text|tsv|json | out <path> | do "<actions>".
		parse_bp_options:
			frame save rbx, r12, r13, r14, r15, locals(buf: u8[64]), align 16
				mov r12, rdi            // cur
				mov r13, rsi            // end
				mov r14, rdx            // entry
			.lp:
				cmp r12, r13
				jae .ok
				mov rdi, r12
				mov rsi, r13
				call clip.next_tok
				test rdx, rdx
				jz .ok
				mov r15, rax            // tok ptr
				mov qword [rsp + 0], rdx // tok len
				mov rbx, rcx            // next cur
				// if?
				mov rdi, r15
				mov rsi, qword [rsp + 0]
				lea rdx, [s_kw_if]
				call tok_is
				test rax, rax
				jnz .kw_if
				mov rdi, r15
				mov rsi, qword [rsp + 0]
				lea rdx, [s_kw_once]
				call tok_is
				test rax, rax
				jnz .kw_once
				mov rdi, r15
				mov rsi, qword [rsp + 0]
				lea rdx, [s_kw_stop_after]
				call tok_is
				test rax, rax
				jnz .kw_stop_after
				mov rdi, r15
				mov rsi, qword [rsp + 0]
				lea rdx, [s_kw_fmt]
				call tok_is
				test rax, rax
				jnz .kw_fmt
				mov rdi, r15
				mov rsi, qword [rsp + 0]
				lea rdx, [s_kw_out]
				call tok_is
				test rax, rax
				jnz .kw_out
				mov rdi, r15
				mov rsi, qword [rsp + 0]
				lea rdx, [s_kw_do]
				call tok_is
				test rax, rax
				jnz .kw_do
				jmp .err

			.kw_if:
				// <reg> <op> <imm>
				mov rdi, rbx
				mov rsi, r13
				call clip.next_tok
				test rdx, rdx
				jz .err
				mov rbx, rcx
				mov rdi, rax
				mov rsi, rdx
				call parse_gp_reg
				test rdx, rdx
				jz .err
				mov qword [rsp + 8], rax // reg idx
				mov rdi, rbx
				mov rsi, r13
				call clip.next_tok
				test rdx, rdx
				jz .err
				mov rbx, rcx
				xor r15d, r15d
				cmp rdx, 1
				je .if_op1
				cmp rdx, 2
				jne .err
				movzx ecx, byte [rax]
				movzx r8d, byte [rax + 1]
				cmp r8b, '='
				jne .err
				cmp cl, '='
				je .if_eq
				cmp cl, '!'
				je .if_ne
				cmp cl, '<'
				je .if_le
				cmp cl, '>'
				je .if_ge
				jmp .err
			.if_op1:
				movzx ecx, byte [rax]
				cmp cl, '<'
				je .if_lt
				cmp cl, '>'
				je .if_gt
				jmp .err
			.if_eq:
				mov r15d, kapi.COND_OP_EQ
				jmp .if_imm
			.if_ne:
				mov r15d, kapi.COND_OP_NE
				jmp .if_imm
			.if_lt:
				mov r15d, kapi.COND_OP_LT
				jmp .if_imm
			.if_le:
				mov r15d, kapi.COND_OP_LE
				jmp .if_imm
			.if_gt:
				mov r15d, kapi.COND_OP_GT
				jmp .if_imm
			.if_ge:
				mov r15d, kapi.COND_OP_GE
			.if_imm:
				mov rdi, rbx
				mov rsi, r13
				call clip.next_tok
				test rdx, rdx
				jz .err
				mov r12, rcx
				mov rdi, rax
				mov rsi, rdx
				call clip.parse_u64
				test rdx, rdx
				jz .err
				mov byte [r14 + kapi.BpEntry.cond_kind], kapi.COND_REG_CMP
				mov rcx, qword [rsp + 8]
				mov byte [r14 + kapi.BpEntry.cond_reg], cl
				mov byte [r14 + kapi.BpEntry.cond_op], r15b
				mov qword [r14 + kapi.BpEntry.cond_imm], rax
				jmp .lp

			.kw_once:
				mov byte [r14 + kapi.BpEntry.one_shot], 1
				mov r12, rbx
				jmp .lp

			.kw_stop_after:
				mov rdi, rbx
				mov rsi, r13
				call clip.next_tok
				test rdx, rdx
				jz .err
				mov r12, rcx
				mov rdi, rax
				mov rsi, rdx
				call clip.parse_u64
				test rdx, rdx
				jz .err
				mov dword [r14 + kapi.BpEntry.stop_after_n], eax
				jmp .lp

			.kw_fmt:
				mov rdi, rbx
				mov rsi, r13
				call clip.next_tok
				test rdx, rdx
				jz .err
				mov r12, rcx
				mov qword [rsp + 16], rax
				mov qword [rsp + 24], rdx
				mov rdi, rax
				mov rsi, rdx
				lea rdx, [s_kw_text]
				call tok_is
				test rax, rax
				jnz .fmt_text
				mov rdi, qword [rsp + 16]
				mov rsi, qword [rsp + 24]
				lea rdx, [s_kw_tsv]
				call tok_is
				test rax, rax
				jnz .fmt_tsv
				mov rdi, qword [rsp + 16]
				mov rsi, qword [rsp + 24]
				lea rdx, [s_kw_json]
				call tok_is
				test rax, rax
				jnz .fmt_json
				jmp .err
			.fmt_text:
				mov byte [r14 + kapi.BpEntry.log_fmt], kapi.LOG_FMT_TEXT
				jmp .lp
			.fmt_tsv:
				mov byte [r14 + kapi.BpEntry.log_fmt], kapi.LOG_FMT_TSV
				jmp .lp
			.fmt_json:
				mov byte [r14 + kapi.BpEntry.log_fmt], kapi.LOG_FMT_JSON
				jmp .lp

			.kw_out:
				mov rdi, rbx
				mov rsi, r13
				call clip.next_tok
				test rdx, rdx
				jz .err
				mov r12, rcx
				mov qword [rsp + 16], rax
				mov qword [rsp + 24], rdx
				cmp rdx, 255
				jae .err
				// copy path
				lea rdi, [r14 + kapi.BpEntry.out_path]
				mov rsi, qword [rsp + 16]
				mov rdx, qword [rsp + 24]
				xor ecx, ecx
			.out_cp:
				cmp rcx, rdx
				jae .out_cp_done
				mov al, byte [rsi + rcx]
				mov byte [rdi + rcx], al
				inc rcx
				jmp .out_cp
			.out_cp_done:
				mov byte [rdi + rcx], 0
				// prepare/truncate unless stdout sentinel
				mov rdi, qword [rsp + 16]
				mov rsi, qword [rsp + 24]
				lea rdx, [s_kw_stdout]
				call tok_is
				test rax, rax
				jnz .lp
				mov rdi, qword [rsp + 16]
				mov rsi, qword [rsp + 24]
				lea rdx, [s_kw_dash]
				call tok_is
				test rax, rax
				jnz .lp
				lea rdi, [r14 + kapi.BpEntry.out_path]
				call tact.prepare_file
				jmp .lp

			.kw_do:
				mov rdi, rbx
				mov rsi, r13
				lea rdx, [r14 + kapi.BpEntry.action_buf]
				mov ecx, 1024
				call copy_action_text
				cmp rax, -1
				je .err
				mov word [r14 + kapi.BpEntry.action_len], ax
				mov r12, r13
				jmp .lp

			.ok:
				xor eax, eax
				jmp .out
			.err:
				mov rax, -1
			.out:
			end
			ret

			// ---- Helper: copy_action_text(cur=rdi, end=rsi, out=rdx, cap=rcx) -> rax=len or -1 ----
		copy_action_text:
			frame save rbx, r12, r13, r14, r15, align 16
				mov r12, rdi            // cur
				mov r13, rsi            // end
				mov r14, rdx            // out
				mov r15, rcx            // cap
			.sk:
				cmp r12, r13
				jae .fail
				movzx eax, byte [r12]
				cmp al, ' '
				je .sk_i
				cmp al, 9
				je .sk_i
				cmp al, 10
				je .sk_i
				cmp al, 13
				je .sk_i
				jmp .have
			.sk_i:
				inc r12
				jmp .sk
			.have:
				mov rbx, r12            // start
				cmp byte [r12], '"'
				jne .unquoted
				// quoted: start after quote, scan to closing quote
				inc r12
				mov rbx, r12
			.q_scan:
				cmp r12, r13
				jae .q_end
				cmp byte [r12], '"'
				je .q_found
				inc r12
				jmp .q_scan
			.q_found:
				mov rcx, r12
				sub rcx, rbx
				jmp .copy
			.q_end:
				mov rcx, r12
				sub rcx, rbx
				jmp .copy
			.unquoted:
				mov r12, r13
			.trim_r:
				cmp r12, rbx
				jbe .u_done
				movzx eax, byte [r12 - 1]
				cmp al, ' '
				je .tr_i
				cmp al, 9
				je .tr_i
				cmp al, 10
				je .tr_i
				cmp al, 13
				je .tr_i
				jmp .u_done
			.tr_i:
				dec r12
				jmp .trim_r
			.u_done:
				mov rcx, r12
				sub rcx, rbx
			.copy:
				test r15, r15
				jz .fail
				mov rax, r15
				dec rax                 // cap-1
				cmp rcx, rax
				jbe .len_ok
				mov rcx, rax
			.len_ok:
				xor edx, edx
			.cp:
				cmp rdx, rcx
				jae .cp_done
				mov al, byte [rbx + rdx]
				mov byte [r14 + rdx], al
				inc rdx
				jmp .cp
			.cp_done:
				mov byte [r14 + rdx], 0
				mov rax, rcx
				jmp .out
			.fail:
				mov rax, -1
			.out:
			end
			ret

			// ---- Helper: _ci_find_substr(hay=rdi, haylen=rsi, needle=rdx) -> rax=1/0 ----
		_ci_find_substr:
			frame save rbx, r12, r13, r14, r15, align 16
				mov r12, rdi
				mov r13, rsi
				mov r14, rdx
				// needle len
				xor r15d, r15d
			.nlen:
				cmp byte [r14 + r15], 0
				je .nlen_done
				inc r15
				jmp .nlen
			.nlen_done:
				test r15, r15
				jz .no
				xor ebx, ebx            // pos
			.pos_lp:
				lea rax, [rbx + r15]
				cmp rax, r13
				ja .no
				lea r8, [r12 + rbx]
				xor ecx, ecx
			.cmp_lp:
				cmp rcx, r15
				jae .yes
				movzx eax, byte [r8 + rcx]
				cmp al, 'A'
				jb .a_low
				cmp al, 'Z'
				ja .a_low
				add al, 32
			.a_low:
				movzx edx, byte [r14 + rcx]
				cmp al, dl
				jne .next_pos
				inc rcx
				jmp .cmp_lp
			.next_pos:
				inc rbx
				jmp .pos_lp
			.yes:
				mov eax, 1
				jmp .out
			.no:
				xor eax, eax
			.out:
			end
			ret

			// ---- Helper: _build_proc_pid_path(dst=rdi, pid=rsi, suffix=rdx) -> rax=1/0 ----
		_build_proc_pid_path:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi            // dst
				mov r12, rsi            // pid
				mov r13, rdx            // suffix
				// "/proc/"
				lea r8, [s_proc_prefix]
				xor ecx, ecx
			.pre:
				cmp ecx, 6
				jae .pid
				mov al, byte [r8 + rcx]
				mov byte [rbx + rcx], al
				inc rcx
				jmp .pre
			.pid:
				lea rdi, [rbx + 6]
				mov esi, 24
				mov rdx, r12
				call fmt.u64_dec
				test rdx, rdx
				jz .fail
				lea r8, [rbx + 6 + rax]
				xor ecx, ecx
			.suf:
				mov al, byte [r13 + rcx]
				mov byte [r8 + rcx], al
				test al, al
				jz .ok
				inc rcx
				jmp .suf
			.ok:
				mov eax, 1
				jmp .out
			.fail:
				xor eax, eax
			.out:
			end
			ret

			// ---- Helper: _file_has_wine(path=rdi) -> rax=1/0 ----
		_file_has_wine:
			frame save rbx, r12, r13, locals(buf: u8[4144]), align 16
				mov r12, rdi
				mov rdi, sys.AT_FDCWD
				mov rsi, r12
				mov edx, sys.O_RDONLY | sys.O_CLOEXEC
				xor ecx, ecx
				call linux.openat
				test rax, rax
				js .no
				mov rbx, rax            // fd
				xor r13d, r13d          // carry len
			.lp:
				mov rdi, rbx
				lea rsi, [rsp + r13]
				mov edx, 4096
				call linux.read
				test rax, rax
				jle .close_no
				add r13, rax
				lea rdi, [rsp]
				mov rsi, r13
				lea rdx, [s_wine_sub]
				call _ci_find_substr
				test eax, eax
				jnz .close_yes
				lea rdi, [rsp]
				mov rsi, r13
				lea rdx, [s_ntdll_sub]
				call _ci_find_substr
				test eax, eax
				jnz .close_yes
				// keep last min(15, total) bytes as overlap
				mov rcx, r13
				cmp rcx, 15
				jbe .ov_ok
				mov ecx, 15
			.ov_ok:
				test rcx, rcx
				jz .ov_zero
				mov r8, r13
				sub r8, rcx
				lea r9, [rsp + r8]
				xor edx, edx
			.ov_cp:
				cmp rdx, rcx
				jae .ov_done
				mov al, byte [r9 + rdx]
				mov byte [rsp + rdx], al
				inc rdx
				jmp .ov_cp
			.ov_done:
				mov r13, rcx
				jmp .lp
			.ov_zero:
				xor r13d, r13d
				jmp .lp
			.close_yes:
				mov rdi, rbx
				call linux.close
				mov eax, 1
				jmp .out
			.close_no:
				mov rdi, rbx
				call linux.close
			.no:
				xor eax, eax
			.out:
			end
			ret

			// ---- Helper: target_needs_hw_bp() -> rax=1 if Wine/compat32/PE target ----
		target_needs_hw_bp:
			frame save rbx, r12, r13, locals(buf: u8[80]), align 16
				cmp dword [st.g_ctx + kapi.TargetCtx.compat32], 0
				jne .yes
				call pe.dominant_kind
				test eax, eax
				jnz .yes
				mov r12d, dword [st.g_ctx + kapi.TargetCtx.pid]
				test r12d, r12d
				jnz .pid_ok
				mov r12d, dword [st.g_ctx + kapi.TargetCtx.tgid]
			.pid_ok:
				test r12d, r12d
				jz .no
				lea rdi, [rsp]
				mov esi, r12d
				lea rdx, [s_suffix_cmdline]
				call _build_proc_pid_path
				test eax, eax
				jz .try_maps
				lea rdi, [rsp]
				call _file_has_wine
				test eax, eax
				jnz .yes
			.try_maps:
				lea rdi, [rsp]
				mov esi, r12d
				lea rdx, [s_suffix_maps]
				call _build_proc_pid_path
				test eax, eax
				jz .no
				lea rdi, [rsp]
				call _file_has_wine
				test eax, eax
				jnz .yes
			.no:
				xor eax, eax
				jmp .out
			.yes:
				mov eax, 1
			.out:
			end
			ret

			// ---- Helper: target_is_wine() -> rax=1 if live target cmdline/maps mention wine/ntdll ----
		target_is_wine:
			frame save rbx, r12, r13, locals(buf: u8[80]), align 16
				mov r12d, dword [st.g_ctx + kapi.TargetCtx.pid]
				test r12d, r12d
				jnz .pid_ok
				mov r12d, dword [st.g_ctx + kapi.TargetCtx.tgid]
			.pid_ok:
				test r12d, r12d
				jz .no
				lea rdi, [rsp]
				mov esi, r12d
				lea rdx, [s_suffix_cmdline]
				call _build_proc_pid_path
				test eax, eax
				jz .try_maps
				lea rdi, [rsp]
				call _file_has_wine
				test eax, eax
				jnz .yes
			.try_maps:
				lea rdi, [rsp]
				mov esi, r12d
				lea rdx, [s_suffix_maps]
				call _build_proc_pid_path
				test eax, eax
				jz .no
				lea rdi, [rsp]
				call _file_has_wine
				test eax, eax
				jnz .yes
			.no:
				xor eax, eax
				jmp .out
			.yes:
				mov eax, 1
			.out:
			end
			ret

			// ---- Helper: print_stop_status() ----
		print_stop_status:
			mov eax, dword [st.g_ctx + kapi.TargetCtx.stop_reason]
			do native
				let stop_reason @ rax
				match stop_reason
					when kapi.STOP_EXITED goto .exited
					when kapi.STOP_KILLED goto .killed
					when kapi.STOP_SW_BP goto .sw_bp
					when kapi.STOP_HW_BP goto .hw_bp
					when kapi.STOP_WATCH goto .watch
					when kapi.STOP_STEP goto .step
					when kapi.STOP_APP_TRAP goto .app_trap
					when kapi.STOP_SIGNAL goto .sig
					when kapi.STOP_CLONE_REFUSED goto .clone
					when kapi.STOP_EXEC goto .ev_exec
				end
			end
		// Generic stop / interrupt
			lea rdi, [s_stopped_at]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			call io.write_nl
			jmp .show_insn

		.exited:
			lea rdi, [s_exited]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.stop_sig]
			call io.write_dec64
			call io.write_nl
			ret

		.killed:
			lea rdi, [s_killed]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.stop_sig]
			call io.write_dec64
			call io.write_nl
			ret

		.sw_bp:
			lea rdi, [s_hit_bp]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.stopped_sw_bp]
			call io.write_dec64
			lea rdi, [s_at]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			call io.write_nl
			jmp .show_insn

		.hw_bp:
			push rbx
			mov ebx, dword [st.g_ctx + kapi.TargetCtx.stopped_hw_bp]
			lea rdi, [st.g_ctx]
			mov esi, ebx
			call bpt.find_by_id
			lea rdi, [s_hit_hbp]
			test rax, rax
			jz .hw_go
			cmp byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_BREAK
			jne .hw_go
			lea rdi, [s_hit_bp]
		.hw_go:
			call io.write_cstr
			mov edi, ebx
			call io.write_dec64
			lea rdi, [s_at]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			call io.write_nl
			pop rbx
			jmp .show_insn

		.watch:
			lea rdi, [s_hit_watch]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.stopped_hw_bp]
			call io.write_dec64
			lea rdi, [s_at]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			call io.write_nl
			jmp .show_insn

		.step:
			lea rdi, [s_step_at]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			call io.write_nl
			jmp .show_insn

		.app_trap:
			lea rdi, [s_app_trap]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			call io.write_nl
			jmp .show_insn

		.sig:
			lea rdi, [s_sig_stop]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.stop_sig]
			call io.write_dec64
			lea rdi, [s_at]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			call io.write_nl
			jmp .show_insn

		.ev_exec:
			// Recompute load bias for the new image after exec
			call refresh_load_bias
			lea rdi, [s_exec_stop]
			call io.write_cstr
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			call print_addr_sym_prov
			lea rdi, [s_exec_inv]
			call io.write_cstr
			jmp .show_insn

		.clone:
			lea rdi, [s_clone_refuse]
			call io.write_cstr
			ret

		.show_insn:
			cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
			jne .si_ret
			mov rdi, qword [st.g_ctx + kapi.TargetCtx.last_rip]
			mov esi, 1
			call print_insn_at
		.si_ret:
			ret

			// ---- Helper: target_x86_bits() -> rax=32 or 64 for active target/ABI decode mode ----
		target_x86_bits:
			cmp dword [st.g_ctx + kapi.TargetCtx.compat32], 0
			jne .b32
			mov eax, dword [st.g_abi_mode]
			cmp eax, kapi.ABI_CDECL
			jb .b64
			cmp eax, kapi.ABI_FASTCALL
			ja .b64
		.b32:
			mov eax, 32
			ret
		.b64:
			mov eax, 64
			ret

			// ---- Helper: auto_select_abi() — choose default ABI from compat32/PE bitness unless explicit ----
		auto_select_abi:
			frame save rbx, align 16
				cmp dword [st.g_abi_explicit], 0
				jne .sync
				mov ebx, dword [st.g_ctx + kapi.TargetCtx.compat32]
				call pe.dominant_kind
				mov rdi, rbx
				mov rsi, rax
				call abi.default_for
				mov dword [st.g_abi_mode], eax
			.sync:
				mov eax, dword [st.g_abi_mode]
				mov dword [st.g_ctx + kapi.TargetCtx.abi_mode], eax
			end
			ret

			// ---- Helper: read_va(va=rdi, out=rsi, len=rdx) -> rax=bytes read ----
			// Unified bounded memory read: live stopped target via disp.read_mem (tmem), else offline PE/ELF image.
		read_va:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi
				mov r12, rsi
				mov r13, rdx
				test r13, r13
				jz .zero
				lea rdi, [st.g_target]
				mov rsi, rbx
				mov rdx, r12
				mov rcx, r13
				call disp.read_mem
				test rax, rax
				jg .out
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r13
				call offl.read_va
				jmp .out
			.zero:
				xor eax, eax
			.out:
			end
			ret

			// ---- Helper: read_pe_va(va=rdi, out= rsi, len=rdx) -> rax=bytes read from PE image (0 if none) ----
		read_pe_va:
			frame save rbx, r12, r13, r14, align 16
				mov rbx, rdi
				mov r12, rsi
				mov r13, rdx
				call pe.find_module_va
				test rax, rax
				jz .fail
				mov r14, rax
				mov rdi, r14
				mov rsi, qword [r14 + pe.ModuleEntry.image_file]
				test rsi, rsi
				jz .fail
				mov rax, rbx
				sub rax, qword [r14 + pe.ModuleEntry.base]
				test rax, rax
				js .fail
				mov rdi, r14
				mov rsi, rax
				call pe.rva_to_off
				cmp rax, -1
				je .fail
				mov rcx, qword [r14 + pe.ModuleEntry.image_size]
				cmp rax, rcx
				jae .fail
				sub rcx, rax
				cmp r13, rcx
				jbe .len_ok
				mov r13, rcx
			.len_ok:
				mov rdi, r12
				mov rsi, qword [r14 + pe.ModuleEntry.image_file]
				add rsi, rax
				mov rdx, r13
				call mem.copy
				mov rax, r13
				jmp .out
			.fail:
				xor eax, eax
			.out:
			end
			ret

			// ---- Helper: print_abi_hint(insn=rdi, addr=rsi) — annotate ret N / indirect vtable calls ----
		print_abi_hint:
			frame save rbx, r12, r13, r14, align 16
				mov rbx, rdi            // X86Insn*
				mov r12d, dword [st.g_abi_mode]
				test r12d, r12d
				je .out
				movzx eax, byte [rbx + t.X86Insn.status]
				test eax, eax
				jnz .out
				movzx eax, byte [rbx + t.X86Insn.cf_class]
				cmp eax, t.CF_RET
				je .do_ret
				cmp eax, t.CF_CALL
				je .do_call
				jmp .out
			.do_ret:
				xor r13d, r13d
				cmp byte [rbx + t.X86Insn.op_count], 0
				je .ret_have_imm
				cmp byte [rbx + t.X86Insn.operands + t.X86Operand.kind], t.OP_IMM
				jne .ret_have_imm
				mov r13d, dword [rbx + t.X86Insn.operands + t.X86Operand.imm_or_disp]
			.ret_have_imm:
				lea rdi, [s_abi_hint_pfx]
				call io.write_cstr
				cmp r12d, kapi.ABI_WIN64
				je .ret_win64
				cmp r12d, kapi.ABI_CDECL
				je .ret_cdecl
				cmp r12d, kapi.ABI_FASTCALL
				je .ret_fast
				cmp r12d, kapi.ABI_STDCALL
				je .ret_std
				// thiscall
				lea rdi, [s_hint_rets]
				call io.write_cstr
				mov r14d, 1
				jmp .ret_x86_cleanup
			.ret_std:
				lea rdi, [s_hint_retst]
				call io.write_cstr
				mov r14d, 1
				jmp .ret_x86_cleanup
			.ret_fast:
				lea rdi, [s_hint_retf]
				call io.write_cstr
				mov r14d, 1
			.ret_x86_cleanup:
				test r13d, r13d
				jz .ret_noargs
				lea rdi, [s_hint_pops]
				call io.write_cstr
				mov edi, r13d
				call io.write_hex32
				lea rdi, [s_hint_pop1]
				call io.write_cstr
				mov rdi, r13
				call io.write_dec64
				lea rdi, [s_hint_pop2]
				call io.write_cstr
				mov edi, r13d
				add edi, 4
				call io.write_hex32x
				lea rdi, [s_hint_pop2w]
				call io.write_cstr
				jmp .out
			.ret_noargs:
				test r14d, r14d
				jz .ret_noargs_cdecl
				cmp r12d, kapi.ABI_THISCALL
				je .ret_noargs_this
				lea rdi, [s_hint_ret0s]
				call io.write_cstr
				jmp .out
			.ret_noargs_this:
				lea rdi, [s_hint_ret0t]
				call io.write_cstr
				jmp .out
			.ret_noargs_cdecl:
				lea rdi, [s_hint_ret0f]
				call io.write_cstr
				jmp .out
			.ret_cdecl:
				lea rdi, [s_hint_retc]
				call io.write_cstr
				test r13d, r13d
				jz .ret_cdecl0
				lea rdi, [s_hint_pops]
				call io.write_cstr
				mov edi, r13d
				call io.write_hex32
				lea rdi, [s_hint_pop1]
				call io.write_cstr
				mov rdi, r13
				call io.write_dec64
				lea rdi, [s_hint_pop2]
				call io.write_cstr
				mov edi, r13d
				add edi, 4
				call io.write_hex32x
				lea rdi, [s_hint_pop2w]
				call io.write_cstr
				jmp .out
			.ret_cdecl0:
				lea rdi, [s_hint_ret0c]
				call io.write_cstr
				jmp .out
			.ret_win64:
				lea rdi, [s_hint_retw]
				call io.write_cstr
				test r13d, r13d
				jz .ret_win0
				lea rdi, [s_hint_pops]
				call io.write_cstr
				mov edi, r13d
				call io.write_hex32
				lea rdi, [s_hint_pop1]
				call io.write_cstr
				mov rdi, r13
				call io.write_dec64
				lea rdi, [s_hint_pop2w]
				call io.write_cstr
				jmp .out
			.ret_win0:
				lea rdi, [s_hint_ret0w]
				call io.write_cstr
				jmp .out
			.do_call:
				cmp byte [rbx + t.X86Insn.op_count], 0
				je .out
				cmp byte [rbx + t.X86Insn.operands + t.X86Operand.kind], t.OP_MEM
				jne .out
				movzx eax, byte [rbx + t.X86Insn.operands + t.X86Operand.mem_base]
				cmp eax, 16
				jae .out
				lea rdi, [s_abi_hint_pfx]
				call io.write_cstr
				lea rdi, [s_hint_ind]
				call io.write_cstr
				cmp r12d, kapi.ABI_THISCALL
				je .call_this
				cmp r12d, kapi.ABI_FASTCALL
				je .call_fast
				cmp r12d, kapi.ABI_WIN64
				je .call_win
				lea rdi, [s_hint_stackc]
				call io.write_cstr
				jmp .out
			.call_this:
				lea rdi, [s_hint_this]
				call io.write_cstr
				jmp .out
			.call_fast:
				lea rdi, [s_hint_fast]
				call io.write_cstr
				jmp .out
			.call_win:
				lea rdi, [s_hint_win]
				call io.write_cstr
			.out:
			end
			ret

			// ---- Helper: print_ptrace_attach_diagnostic(errno=rdi) ----
		print_ptrace_attach_diagnostic:
			frame save rbx, r12, r13, locals(buf: u8[64]), align 16
				mov rbx, rdi
				cmp rbx, sys.ESRCH
				jne .chk_perm
				lea rdi, [s_diag_esrch]
				call io.write_cstr
				jmp .out
			.chk_perm:
				cmp rbx, sys.EPERM
				je .perm
				cmp rbx, sys.EACCES
				je .perm
				lea rdi, [s_diag_generr]
				call io.write_cstr
				jmp .out
			.perm:
				lea rdi, [s_diag_perm]
				call io.write_cstr
				lea rdi, [s_diag_path]
				lea rsi, [rsp]
				mov edx, 63
				call io.read_file
				test rdx, rdx
				jz .yama_unknown
				test rax, rax
				jz .yama_unknown
				mov r12b, byte [rsp]
				lea rdi, [s_diag_yama]
				call io.write_cstr
				sub r12b, '0'
				cmp r12b, 3
				ja .yama_tail_unknown
				movzx edi, r12b
				call io.write_dec64
				cmp r12b, 0
				je .y0
				cmp r12b, 1
				je .y1
				cmp r12b, 2
				je .y2
				lea rdi, [s_diag_y3]
				call io.write_cstr
				jmp .fix
			.y0:
				lea rdi, [s_diag_y0]
				call io.write_cstr
				jmp .fix
			.y1:
				lea rdi, [s_diag_y1]
				call io.write_cstr
				jmp .fix
			.y2:
				lea rdi, [s_diag_y2]
				call io.write_cstr
				jmp .fix
			.yama_unknown:
				lea rdi, [s_diag_yama]
				call io.write_cstr
			.yama_tail_unknown:
				lea rdi, [s_diag_yu]
				call io.write_cstr
			.fix:
				lea rdi, [s_diag_fix1]
				call io.write_cstr
				lea rdi, [s_diag_fix2]
				call io.write_cstr
				lea rdi, [s_diag_fix3]
				call io.write_cstr
			.out:
			end
			ret

			// ---- Helper: tok_is(tok_ptr=rdi, tok_len=rsi, lit_cstr=rdx) -> rax=(1/0) ----
		tok_is:
			frame save rbx, r12, r13, align 16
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
			end
			ret

			// annot_get_name(va=rdi) -> (rax=ptr, rdx=len) or (0,0)
		annot_get_name:
			frame save rbx, align 16
				mov rsi, rdi
				mov edi, annot.ANNOT_SYM
				call annot.find_entry
				test rax, rax
				jz .none
				mov rbx, rax
				mov rdi, rbx
				call annot.text_ptr
				mov edx, dword [rbx + annot.AnnotEntry.text_len]
				jmp .out
			.none:
				xor eax, eax
				xor edx, edx
			.out:
			end
			ret

			// annot_get_comment(va=rdi) -> (rax=ptr, rdx=len) or (0,0)
		annot_get_comment:
			frame save rbx, align 16
				mov rsi, rdi
				mov edi, annot.ANNOT_CMT
				call annot.find_entry
				test rax, rax
				jz .none
				mov rbx, rax
				mov rdi, rbx
				call annot.text_ptr
				mov edx, dword [rbx + annot.AnnotEntry.text_len]
				jmp .out
			.none:
				xor eax, eax
				xor edx, edx
			.out:
			end
			ret

			// ---- Output format helpers (text/json/tsv) ----
		out_is_json:
			xor eax, eax
			cmp dword [st.g_out_fmt], 1
			sete al
			ret

		out_is_tsv:
			xor eax, eax
			cmp dword [st.g_out_fmt], 2
			sete al
			ret

		out_is_text:
			xor eax, eax
			cmp dword [st.g_out_fmt], 0
			sete al
			ret

			// json_str(ptr=rdi, len=rsi): writes a quoted, fully escaped JSON string to stdout/transcript
		json_str:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi
				mov r12, rsi
				sub rsp, 16
				mov byte [rsp], '"'
				mov rdi, rsp
				mov esi, 1
				call io.write_str
				add rsp, 16
				xor r13d, r13d
			.lp:
				cmp r13, r12
				jae .close
				movzx eax, byte [rbx + r13]
				cmp al, '"'
				je .esc_q
				cmp al, 92
				je .esc_bs
				cmp al, 10
				je .esc_n
				cmp al, 13
				je .esc_r
				cmp al, 9
				je .esc_t
				cmp al, 0x20
				jb .esc_u
				sub rsp, 16
				mov byte [rsp], al
				mov rdi, rsp
				mov esi, 1
				call io.write_str
				add rsp, 16
				jmp .nx
			.esc_q:
				lea rdi, [s_j_esc_q]
				call io.write_cstr
				jmp .nx
			.esc_bs:
				lea rdi, [s_j_esc_bs]
				call io.write_cstr
				jmp .nx
			.esc_n:
				lea rdi, [s_j_esc_n]
				call io.write_cstr
				jmp .nx
			.esc_r:
				lea rdi, [s_j_esc_r]
				call io.write_cstr
				jmp .nx
			.esc_t:
				lea rdi, [s_j_esc_t]
				call io.write_cstr
				jmp .nx
			.esc_u:
				lea rdi, [s_j_esc_u]
				call io.write_cstr
				movzx eax, byte [rbx + r13]
				sub rsp, 16
				mov ecx, eax
				shr ecx, 4
				and ecx, 0xf
				cmp ecx, 10
				jb .u0d
				add ecx, 'a' - 10
				jmp .u0s
			.u0d:
				add ecx, '0'
			.u0s:
				mov byte [rsp + 0], '0'
				mov byte [rsp + 1], '0'
				mov byte [rsp + 2], cl
				and eax, 0xf
				cmp eax, 10
				jb .u1d
				add eax, 'a' - 10
				jmp .u1s
			.u1d:
				add eax, '0'
			.u1s:
				mov byte [rsp + 3], al
				mov rdi, rsp
				mov esi, 4
				call io.write_str
				add rsp, 16
			.nx:
				inc r13
				jmp .lp
			.close:
				sub rsp, 16
				mov byte [rsp], '"'
				mov rdi, rsp
				mov esi, 1
				call io.write_str
				add rsp, 16
			end
			ret

			// json_kv_str(key_cstr=rdi, ptr=rsi, len=rdx, first=rcx)
		json_kv_str:
			frame save rbx, r12, r13, r14, align 16
				mov rbx, rdi
				mov r12, rsi
				mov r13, rdx
				mov r14, rcx
				test r14, r14
				jnz .nocomma
				lea rdi, [s_comma1]
				call io.write_cstr
			.nocomma:
				sub rsp, 16
				mov byte [rsp], '"'
				mov rdi, rsp
				mov esi, 1
				call io.write_str
				add rsp, 16
				mov rdi, rbx
				call io.write_cstr
				lea rdi, [s_colon_q]
				call io.write_cstr
				mov rdi, r12
				mov rsi, r13
				call json_str
			end
			ret

			// tsv_str(ptr=rdi, len=rsi): writes bytes replacing tab/newline/nul with spaces
		tsv_str:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi
				mov r12, rsi
				xor r13d, r13d
			.lp:
				cmp r13, r12
				jae .done
				movzx eax, byte [rbx + r13]
				cmp al, 9
				je .sp
				cmp al, 10
				je .sp
				cmp al, 13
				je .sp
				cmp al, 0
				jne .ok
			.sp:
				mov al, ' '
			.ok:
				sub rsp, 16
				mov byte [rsp], al
				mov rdi, rsp
				mov esi, 1
				call io.write_str
				add rsp, 16
				inc r13
				jmp .lp
			.done:
			end
			ret

		tsv_num:
			call io.write_dec64
			ret

		tsv_hex:
			call io.write_hex64
			ret

		json_hex_val:
			frame save rbx, align 16
				mov rbx, rdi
				sub rsp, 16
				mov byte [rsp], '"'
				mov rdi, rsp
				mov esi, 1
				call io.write_str
				add rsp, 16
				mov rdi, rbx
				call io.write_hex64
				sub rsp, 16
				mov byte [rsp], '"'
				mov rdi, rsp
				mov esi, 1
				call io.write_str
				add rsp, 16
			end
			ret

		json_num_val:
			call io.write_dec64
			ret

		json_bool_val:
			test rdi, rdi
			jz .false
			lea rdi, [s_ks_true]
			call io.write_cstr
			ret
		.false:
			lea rdi, [s_ks_false]
			call io.write_cstr
			ret

			// tsv_sep(first=rdi): writes a tab if first == 0
		tsv_sep:
			test rdi, rdi
			jnz .none
			sub rsp, 16
			mov byte [rsp], 9
			mov rdi, rsp
			mov esi, 1
			call io.write_str
			add rsp, 16
		.none:
			ret

			// ---- Kscript Host Callbacks ----
		ks_cb_resolve_sym:
			call resolve_addr
			ret

		ks_cb_emit:
			call io.write_str
			ret

			// ---- Kscript Host Builtin Callback ----
			// ks_cb_builtin(ctx=rdi, builtin_id=rsi, args_ptr=rdx, argc=rcx, out_val=r8) -> rax=0 or <0
		ks_cb_builtin:
			frame save rbx, r12, r13, r14, r15, locals(buf: u8[544]), align 16
				mov rbx, rdx                    // args_ptr
				mov r15d, esi                   // builtin_id (callee-saved)
				mov r13, rcx                    // argc
				mov r14, r8                     // out_val
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
				mov dword [r14 + ks.KsVal.aux], ks.KS_UNK_GENERIC
				mov qword [r14 + ks.KsVal.val], 0
				mov eax, r15d
				cmp eax, ks.KS_BLT_MOD_COUNT
				je .b_mod_count
				cmp eax, ks.KS_BLT_MOD_BASE
				je .b_mod_base
				cmp eax, ks.KS_BLT_MOD_SIZE
				je .b_mod_size
				cmp eax, ks.KS_BLT_EXPORT_VA
				je .b_export_va
				cmp eax, ks.KS_BLT_SYM_VA
				je .b_sym_va
				cmp eax, ks.KS_BLT_XREF_COUNT
				je .b_xref_count
				cmp eax, ks.KS_BLT_FUNC_COUNT
				je .b_func_count
				cmp eax, ks.KS_BLT_FIND_STR
				je .b_find_str
				cmp eax, ks.KS_BLT_FIND_IMM
				je .b_find_imm
				cmp eax, ks.KS_BLT_MEM_U32
				je .b_mem_u32
				cmp eax, ks.KS_BLT_MEM_U64
				je .b_mem_u64
				cmp eax, ks.KS_BLT_FILE_WRITE
				je .b_file_write
				cmp eax, ks.KS_BLT_FILE_APPEND
				je .b_file_append
				cmp eax, ks.KS_BLT_EXEC_CMD
				je .b_exec_cmd
				jmp .out
			.b_mod_count:
				call offl.module_num
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_mod_base:
				test r13, r13
				jz .out
				cmp dword [rbx + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .set_zero_addr
				cmp qword [rbx + ks.KsVal.val], 0
				je .set_zero_addr
				mov rdi, qword [rbx + 8]
				mov esi, dword [rbx + 4]
				call pe.module_find_name
				test rax, rax
				jz .set_zero_addr
				mov rax, qword [rax + pe.ModuleEntry.base]
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_ADDR
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_mod_size:
				test r13, r13
				jz .out
				cmp dword [rbx + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .set_zero_u64
				cmp qword [rbx + ks.KsVal.val], 0
				je .set_zero_u64
				mov rdi, qword [rbx + 8]
				mov esi, dword [rbx + 4]
				call pe.module_find_name
				test rax, rax
				jz .set_zero_u64
				mov rax, qword [rax + pe.ModuleEntry.size]
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.set_zero_addr:
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_ADDR
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], 0
				jmp .out
			.set_zero_u64:
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], 0
				jmp .out
			.b_export_va:
				cmp r13, 2
				jb .out
				cmp dword [rbx + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .set_zero_addr
				cmp dword [rbx + 16 + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .set_zero_addr
				cmp qword [rbx + ks.KsVal.val], 0
				je .set_zero_addr
				cmp qword [rbx + 16 + ks.KsVal.val], 0
				je .set_zero_addr
				mov rdi, qword [rbx + 8]
				mov esi, dword [rbx + 4]
				call pe.module_find_name
				test rax, rax
				jz .set_zero_addr
				mov r12, rax                    // ModuleEntry*
				// optional on-demand PE parse
				cmp dword [r12 + pe.ModuleEntry.pe_loaded], 0
				jne .exp_parsed
				mov rax, r12
				sub rax, qword [pe._g_pe + pe.PeVec.ptr]
				xor edx, edx
				mov ecx, pe.ModuleEntry.SIZE
				div rcx
				mov rdi, rax
				call pe.module_load_pe
			.exp_parsed:
				mov rdi, r12
				mov rsi, qword [rbx + 24]
				mov edx, dword [rbx + 20]
				call pe.module_find_export
				test rax, rax
				jz .set_zero_addr
				mov edx, dword [rax + pe.ExportEntry.rva]
				mov rax, qword [r12 + pe.ModuleEntry.base]
				add rax, rdx
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_ADDR
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_sym_va:
				test r13, r13
				jz .out
				cmp dword [rbx + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .set_zero_addr
				cmp qword [rbx + ks.KsVal.val], 0
				je .set_zero_addr
				mov rdi, qword [rbx + 8]
				mov esi, dword [rbx + 4]
				call resolve_addr
				test rdx, rdx
				jz .set_zero_addr
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_ADDR
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_xref_count:
				test r13, r13
				jz .out
				mov eax, dword [rbx + ks.KsVal.tag]
				cmp eax, ks.KS_VAL_U64
				je .xref_tag_ok
				cmp eax, ks.KS_VAL_I64
				je .xref_tag_ok
				cmp eax, ks.KS_VAL_U8
				je .xref_tag_ok
				cmp eax, ks.KS_VAL_U16
				je .xref_tag_ok
				cmp eax, ks.KS_VAL_U32
				je .xref_tag_ok
				cmp eax, ks.KS_VAL_ADDR
				je .xref_tag_ok
				jmp .set_zero_u64
			.xref_tag_ok:
				mov r12, qword [rbx + 8]
				call anal.reset
				xor edi, edi
				call anal.discover_funcs
				mov rdi, r12
				xor esi, esi
				call anal.scan_xrefs
				call anal.xref_count
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_func_count:
				call anal.func_count
				test rax, rax
				jnz .fc_have
				xor edi, edi
				call anal.discover_funcs
				call anal.func_count
			.fc_have:
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_find_str:
				test r13, r13
				jz .out
				cmp dword [rbx + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .set_zero_addr
				cmp qword [rbx + ks.KsVal.val], 0
				je .set_zero_addr
				mov rdi, qword [rbx + 8]
				mov esi, dword [rbx + 4]
				call anal.find_string_first
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_ADDR
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_find_imm:
				test r13, r13
				jz .out
				mov eax, dword [rbx + ks.KsVal.tag]
				cmp eax, ks.KS_VAL_U64
				je .fimm_tag_ok
				cmp eax, ks.KS_VAL_I64
				je .fimm_tag_ok
				cmp eax, ks.KS_VAL_U8
				je .fimm_tag_ok
				cmp eax, ks.KS_VAL_U16
				je .fimm_tag_ok
				cmp eax, ks.KS_VAL_U32
				je .fimm_tag_ok
				cmp eax, ks.KS_VAL_ADDR
				je .fimm_tag_ok
				jmp .set_zero_addr
			.fimm_tag_ok:
				mov rdi, qword [rbx + 8]
				call anal.find_imm_first
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_ADDR
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_mem_u32:
				test r13, r13
				jz .out
				mov eax, dword [rbx + ks.KsVal.tag]
				cmp eax, ks.KS_VAL_U64
				je .mu32_tag_ok
				cmp eax, ks.KS_VAL_I64
				je .mu32_tag_ok
				cmp eax, ks.KS_VAL_U8
				je .mu32_tag_ok
				cmp eax, ks.KS_VAL_U16
				je .mu32_tag_ok
				cmp eax, ks.KS_VAL_U32
				je .mu32_tag_ok
				cmp eax, ks.KS_VAL_ADDR
				je .mu32_tag_ok
				jmp .out
			.mu32_tag_ok:
				mov r12, qword [rbx + 8]
				mov rdi, r12
				lea rsi, [rsp + 0]
				mov edx, 4
				call read_va
				cmp rax, 4
				jne .out
				mov eax, dword [rsp + 0]
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U32
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_mem_u64:
				test r13, r13
				jz .out
				mov eax, dword [rbx + ks.KsVal.tag]
				cmp eax, ks.KS_VAL_U64
				je .mu64_tag_ok
				cmp eax, ks.KS_VAL_I64
				je .mu64_tag_ok
				cmp eax, ks.KS_VAL_U8
				je .mu64_tag_ok
				cmp eax, ks.KS_VAL_U16
				je .mu64_tag_ok
				cmp eax, ks.KS_VAL_U32
				je .mu64_tag_ok
				cmp eax, ks.KS_VAL_ADDR
				je .mu64_tag_ok
				jmp .out
			.mu64_tag_ok:
				mov r12, qword [rbx + 8]
				mov rdi, r12
				lea rsi, [rsp + 0]
				mov edx, 8
				call read_va
				cmp rax, 8
				jne .out
				mov rax, qword [rsp + 0]
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.b_file_write:
				mov r12d, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC | sys.O_CLOEXEC
				jmp .file_common
			.b_file_append:
				mov r12d, sys.O_WRONLY | sys.O_CREAT | sys.O_APPEND | sys.O_CLOEXEC
			.file_common:
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], 0
				cmp r13, 2
				jb .out
				cmp dword [rbx + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .out
				cmp dword [rbx + 16 + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .out
				cmp qword [rbx + ks.KsVal.val], 0
				je .out
				cmp qword [rbx + 16 + ks.KsVal.val], 0
				je .out
				mov eax, dword [rbx + 4]        // path len
				cmp eax, 500
				jae .out
				lea rdi, [rsp + 0]
				mov rsi, qword [rbx + 8]
				mov edx, dword [rbx + 4]
				call mem.copy
				mov edx, dword [rbx + 4]
				lea rax, [rsp + 0]
				mov byte [rax + rdx], 0
				mov rdi, sys.AT_FDCWD
				lea rsi, [rsp + 0]
				mov edx, r12d
				mov ecx, 420
				call linux.openat
				test rax, rax
				js .out
				mov r12, rax                    // fd
				mov rdi, r12
				mov rsi, qword [rbx + 24]
				mov edx, dword [rbx + 20]
				mov qword [rsp + 512], rdx
				call linux.write_all
				test rax, rax
				js .file_close_zero
				mov rdi, r12
				call linux.close
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov rax, qword [rsp + 512]
				mov qword [r14 + ks.KsVal.val], rax
				jmp .out
			.file_close_zero:
				mov rdi, r12
				call linux.close
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], 0
				jmp .out
			.b_exec_cmd:
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], 0
				test r13, r13
				jz .out
				cmp dword [rel st.g_exec_cmd_depth], 0
				jne .out
				cmp dword [rbx + ks.KsVal.tag], ks.KS_VAL_BYTES
				jne .out
				mov r12, qword [rbx + ks.KsVal.val]
				mov edx, dword [rbx + ks.KsVal.aux]
				test edx, edx
				jz .out
				test r12, r12
				jz .out
				mov rcx, r12                    // scan trimmed command
				mov esi, edx                    // remaining len
			.exec_ws:
				test esi, esi
				jz .out
				movzx eax, byte [rcx]
				cmp al, ' '
				je .exec_ws_nx
				cmp al, 9
				je .exec_ws_nx
				jmp .exec_trimmed
			.exec_ws_nx:
				inc rcx
				dec esi
				jmp .exec_ws
			.exec_trimmed:
				lea r8, [exec_blocked_ptrs]
				xor r9d, r9d
			.exec_blk_lp:
				cmp r9d, EXEC_BLOCKED_COUNT
				jae .exec_allowed
				lea r10, [exec_blocked_lens]
				movzx r10d, byte [r10 + r9]
				cmp rsi, r10
				jb .exec_blk_nx
				mov r11, qword [r8 + r9 * 8]
				xor edi, edi
			.exec_blk_cmp:
				cmp rdi, r10
				jae .exec_blocked
				movzx eax, byte [rcx + rdi]
				cmp al, 'A'
				jb .exec_l_ok
				cmp al, 'Z'
				ja .exec_l_ok
				add al, 32
			.exec_l_ok:
				movzx edx, byte [r11 + rdi]
				cmp al, dl
				jne .exec_blk_nx
				inc rdi
				jmp .exec_blk_cmp
			.exec_blk_nx:
				inc r9d
				jmp .exec_blk_lp
			.exec_blocked:
				jmp .out
			.exec_allowed:
				mov rax, qword [st.g_exec_line_hook]
				test rax, rax
				jz .out
				inc dword [rel st.g_exec_cmd_depth]
				mov rdi, r12
				mov esi, dword [rbx + ks.KsVal.aux]
				call rax // advise:contract ks_exec_line_cb
				dec dword [rel st.g_exec_cmd_depth]
				mov dword [r14 + ks.KsVal.tag], ks.KS_VAL_U64
				mov dword [r14 + ks.KsVal.aux], 0
				mov qword [r14 + ks.KsVal.val], 0
			.out:
				xor eax, eax
			end
			ret

		ks_cb_cmd:
			frame save rbx, r12, r13, locals(buf: u8[64]), align 16
				// [rsp+0..47]=TargetStopInfo, [rsp+48]=bp_id
				mov ebx, edi                    // cmd_id
				mov r12, rsi                    // args_ptr (KsVal*)
				mov r13, rdx                    // arg_count

				do native
					let cmd_id @ rbx
					match cmd_id
						when ks.KS_CMD_PRINT goto .kcmd_print
						when ks.KS_CMD_STEP goto .kcmd_step
						when ks.KS_CMD_CONTINUE goto .kcmd_cont
						when ks.KS_CMD_BREAK goto .kcmd_break
					end
				end
			xor eax, eax
			jmp .kcmd_out

			.kcmd_print:
				test r13, r13
				jz .kcmd_ok
				mov rdi, r12
				call print_ks_val
				call io.write_nl
				jmp .kcmd_ok

			.kcmd_step:
				lea rdi, [st.g_target]
				mov rsi, rsp
				call disp.step
				test rax, rax
				js .kcmd_err
				jmp .kcmd_ok

			.kcmd_cont:
				lea rdi, [st.g_target]
				mov rsi, rsp
				call disp.resume
				test rax, rax
				js .kcmd_err
				jmp .kcmd_ok

			.kcmd_break:
				test r13, r13
				jz .kcmd_ok
				mov eax, dword [r12 + ks.KsVal.tag]
				cmp eax, ks.KS_VAL_ADDR
				je .kcmd_b_addr
				cmp eax, ks.KS_VAL_U64
				je .kcmd_b_addr
				jmp .kcmd_ok
			.kcmd_b_addr:
				lea rdi, [st.g_target]
				mov esi, kapi.BP_SW
				mov rdx, qword [r12 + ks.KsVal.val]
				lea rcx, [rsp + 48]
				call disp.break_set
				test rax, rax
				js .kcmd_err
			.kcmd_ok:
				xor eax, eax
				jmp .kcmd_out
			.kcmd_err:
				mov rax, ks.KS_ERR_HOST
			.kcmd_out:
			end
			ret

			// Native ptrace breakpoint Kscript condition callback:
			// ks_native_bp_eval(bp_id=rdi, regs_ptr=rsi) -> rax (1=hit, 0=skip)
		ks_native_bp_eval:
			mov rdx, rsi
			mov esi, edi
			lea rdi, [st.g_ks_host]
			call ksb.eval_bp_cond
			ret

			// ---- Helper: print_ks_val(val=rdi) ----
		print_ks_val:
			frame save rbx, align 16
				mov rbx, rdi
				mov eax, dword [rbx + ks.KsVal.tag]
				do native
					let val_tag @ rax
					match val_tag
						when ks.KS_VAL_UNKNOWN goto .unk
						when ks.KS_VAL_BOOL goto .bool
						when ks.KS_VAL_BYTES goto .bytes
						when ks.KS_VAL_ADDR goto .addr
					end
				end
			// Integer (u8/u16/u32/u64/i64)
			mov rdi, qword [rbx + ks.KsVal.val]
			call io.write_hex64
			jmp .done
			.addr:
				mov rdi, qword [rbx + ks.KsVal.val]
				call io.write_hex64
				jmp .done
			.bool:
				cmp qword [rbx + ks.KsVal.val], 0
				je .b_false
				lea rdi, [s_ks_true]
				call io.write_cstr
				jmp .done
			.b_false:
				lea rdi, [s_ks_false]
				call io.write_cstr
				jmp .done
			.bytes:
				mov rdi, qword [rbx + ks.KsVal.val]
				mov esi, dword [rbx + ks.KsVal.aux]
				call io.write_str
				jmp .done
			.unk:
				lea rdi, [s_unavail]
				call io.write_cstr
			.done:
			end
			ret

			// ---- Helper: run_kscript_file(path_cstr=rdi) ----
		run_kscript_file:
			frame save rbx, locals(buf: u8[96]), align 16
				// [rsp+0..63]=KsResult, [rsp+64..87]=KsError
				lea rsi, [st.g_script_buf]
				mov edx, 65535
				call io.read_file
				test rdx, rdx
				jz .err_rd
				lea rdi, [st.g_ks_host]
				lea rsi, [st.g_script_buf]
				mov rdx, rax
				mov rcx, rsp
				lea r8, [rsp + 64]
				call ksb.run_script
				mov rbx, rax
				movsxd rax, eax
				do native
					let ks_rc @ rax
					match ks_rc
						when 0 goto .ok
						when ks.KS_ERR_ASSERT_FAIL goto .afail
						when ks.KS_ERR_INCONCLUSIVE goto .ainc
					end
				end
			lea rdi, [s_ks_err]
			call io.write_cstr
			movsxd rdi, ebx
			neg rdi
			call io.write_dec64
			call io.write_nl
			mov dword [st.g_exit_code], 1
			jmp .out
			.afail:
				lea rdi, [s_ks_assert_fail]
				call io.write_cstr
				mov dword [st.g_exit_code], 1
				jmp .out
			.ainc:
				lea rdi, [s_ks_assert_inc]
				call io.write_cstr
				mov dword [st.g_exit_code], 2
				jmp .out
			.ok:
				mov eax, dword [rsp + ks.KsResult.assert_passed]
				test eax, eax
				jz .out
				lea rdi, [s_ks_assert_pass]
				call io.write_cstr
				mov edi, dword [rsp + ks.KsResult.assert_passed]
				call io.write_dec64
				lea rdi, [s_rparen_nl]
				call io.write_cstr
				jmp .out
			.err_rd:
				lea rdi, [s_err_script]
				call io.write_cstr
				mov dword [st.g_exit_code], 1
			.out:
			end
			ret

			// ---- Helper: is_native_target() -> rax (1 if native, 0 if remote) ----
		is_native_target:
			lea rcx, [st.g_native_ops]
			xor eax, eax
			cmp qword [st.g_target + ct.TargetHandle.ops], rcx
			sete al
			ret

			// ---- Helper: report_remote_stop(stop_info=rdi) ----
		report_remote_stop:
			frame save rbx, r12, locals(buf: u8[96]), align 16
				// [rsp+0..63]=TargetDesc, [rsp+64..79]=insn_bytes
				mov rbx, rdi                    // TargetStopInfo*
				mov eax, dword [rbx + ct.TargetStopInfo.reason]
				do native
					let stop_reason @ rax
					match stop_reason
						when kapi.STOP_EXITED goto .r_exited
						when kapi.STOP_KILLED goto .r_killed
						when kapi.STOP_SW_BP goto .r_bp
						when kapi.STOP_HW_BP goto .r_hbp
						when kapi.STOP_WATCH goto .r_watch
						when kapi.STOP_STEP goto .r_step
					end
				end
			// Generic signal/halt stop
			lea rdi, [s_stopped_sig]
			call io.write_cstr
			mov edi, dword [rbx + ct.TargetStopInfo.signal]
			call io.write_dec64
			lea rdi, [s_at]
			call io.write_cstr
			mov rdi, qword [rbx + ct.TargetStopInfo.pc]
			call io.write_hex64
			call io.write_nl
			jmp .show_insn

			.r_exited:
				lea rdi, [s_exited]
				call io.write_cstr
				mov edi, dword [rbx + ct.TargetStopInfo.signal]
				call io.write_dec64
				call io.write_nl
				jmp .out

			.r_killed:
				lea rdi, [s_killed]
				call io.write_cstr
				mov edi, dword [rbx + ct.TargetStopInfo.signal]
				call io.write_dec64
				call io.write_nl
				jmp .out

			.r_bp:
				lea rdi, [s_hit_bp]
				call io.write_cstr
				mov edi, dword [rbx + ct.TargetStopInfo.bp_id]
				call io.write_dec64
				lea rdi, [s_at]
				call io.write_cstr
				mov rdi, qword [rbx + ct.TargetStopInfo.pc]
				call io.write_hex64
				call io.write_nl
				jmp .show_insn

			.r_hbp:
				lea rdi, [s_hit_hbp]
				call io.write_cstr
				mov edi, dword [rbx + ct.TargetStopInfo.bp_id]
				call io.write_dec64
				lea rdi, [s_at]
				call io.write_cstr
				mov rdi, qword [rbx + ct.TargetStopInfo.pc]
				call io.write_hex64
				call io.write_nl
				jmp .show_insn

			.r_watch:
				lea rdi, [s_hit_watch]
				call io.write_cstr
				mov edi, dword [rbx + ct.TargetStopInfo.bp_id]
				call io.write_dec64
				lea rdi, [s_at]
				call io.write_cstr
				mov rdi, qword [rbx + ct.TargetStopInfo.pc]
				call io.write_hex64
				call io.write_nl
				jmp .show_insn

			.r_step:
				lea rdi, [s_step_at]
				call io.write_cstr
				mov rdi, qword [rbx + ct.TargetStopInfo.pc]
				call io.write_hex64
				call io.write_nl

			.show_insn:
				lea rdi, [st.g_target]
				mov rsi, rsp
				call disp.describe
				test rax, rax
				js .out
				mov r12, qword [rbx + ct.TargetStopInfo.pc]
				lea rdi, [st.g_target]
				mov rsi, r12
				lea rdx, [rsp + 64]
				mov ecx, 16
				call disp.read_mem
				test rax, rax
				jle .out
				mov edi, dword [rsp + ct.TargetDesc.arch]
				lea rsi, [rsp + 64]
				mov rdx, rax
				mov rcx, r12
				lea r8, [st.g_dec_buf]
				mov r9d, 255
				call dec.decode_insn_isa
				test rax, rax
				jz .out
				push rax
				lea rdi, [s_arrow_pc]
				call io.write_cstr
				mov rdi, r12
				call io.write_hex64
				lea rdi, [s_colon_sp]
				call io.write_cstr
				pop rsi
				lea rdi, [st.g_dec_buf]
				call io.write_str
				call io.write_nl
			.out:
			end
			ret

			// ---- Helper: print_arch_name(arch=rdi) ----
		print_arch_name:
			mov eax, edi
			do native
				let arch_id @ rax
				match arch_id
					when ct.TARCH_X86_16 goto .a16
					when ct.TARCH_X86_32 goto .a32
					when ct.TARCH_X86_64 goto .a64x
					when ct.TARCH_AARCH64 goto .aa64
				end
			end
			lea rdi, [s_arch_unk]
			call io.write_cstr
			ret
		.a16:
			lea rdi, [s_arch_x16]
			call io.write_cstr
			ret
		.a32:
			lea rdi, [s_arch_x32]
			call io.write_cstr
			ret
		.a64x:
			lea rdi, [s_arch_x64]
			call io.write_cstr
			ret
		.aa64:
			lea rdi, [s_arch_a64]
			call io.write_cstr
			ret

			// ---- Declarative Command Handlers (signature: args_ptr=rdi, args_end=rsi, tok_ptr=rdx, tok_len=rcx -> rax=0) ----

			// ---- Helper: print_sym_if_exact(va=rdi) ----
		print_sym_if_exact:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi
				mov rdi, rbx
				call annot_get_name
				test rax, rax
				jz .try_comment_only
				mov r12, rax
				mov r13, rdx
				mov rdi, r12
				mov rsi, r13
				call io.write_str
				lea rdi, [s_colon]
				call io.write_cstr
			.try_comment_only:
				mov rdi, rbx
				call annot_get_comment
				test rax, rax
				jz .chk_name_written
				mov r12, rax
				mov r13, rdx
				lea rdi, [s_an_comment]
				call io.write_cstr
				mov rdi, r12
				mov rsi, r13
				call io.write_str
			.chk_name_written:
				mov rdi, rbx
				call annot_get_name
				test rax, rax
				jz .fallback_sym
				call io.write_nl
				jmp .done
			.fallback_sym:
				cmp dword [st.g_dfg_loaded], 0
				je .try_sym
				mov rdx, rbx
				sub rdx, qword [st.g_load_bias]
				lea rdi, [st.g_dfg_view]
				xor esi, esi
				call sidecar.find_sym_by_addr
				test rax, rax
				jz .try_sym
				mov rcx, rbx
				sub rcx, qword [st.g_load_bias]
				cmp qword [rax + sidecar.SYM_ADDR], rcx
				jne .try_sym
				mov esi, dword [rax + sidecar.SYM_QUAL_STR]
				lea rdi, [st.g_dfg_view]
				call sidecar.get_string
				test rax, rax
				jz .try_sym
				mov rdi, rax
				call io.write_cstr
				lea rdi, [s_colon_nl]
				call io.write_cstr
				jmp .done
			.try_sym:
				lea rdi, [st.g_symtab]
				mov rsi, rbx
				call sym.find_by_addr
				test rax, rax
				jz .done
				test rdx, rdx
				jnz .done
				mov rdi, qword [rax + kapi.SymEntry.name_ptr]
				mov esi, dword [rax + kapi.SymEntry.name_len]
				call io.write_str
				lea rdi, [s_colon_nl]
				call io.write_cstr
			.done:
			end
			ret

			// ---- Helper: print_dfg_loc_inline(va=rdi) ----
		print_dfg_loc_inline:
			frame save rbx, r12, align 16
				mov rdx, rdi
				sub rdx, qword [st.g_load_bias]
				lea rdi, [st.g_dfg_view]
				xor esi, esi
				call sidecar.addr_to_range
				test rax, rax
				jz .out
				mov r12, rax
				mov eax, dword [r12 + sidecar.RNG_FILE_ID]
				cmp eax, sidecar.DFG_NONE
				je .out
				cmp rax, qword [st.g_dfg_view + sidecar.DefoggerView.files_cnt]
				jae .out
				mov ebx, dword [r12 + sidecar.RNG_LINE]
				test ebx, ebx
				jz .out
				imul rcx, rax, sidecar.DFG_FILE_SZ
				add rcx, qword [st.g_dfg_view + sidecar.DefoggerView.files_ptr]
				mov esi, dword [rcx]
				lea rdi, [st.g_dfg_view]
				call sidecar.get_string
				test rax, rax
				jz .out
				push rax
				lea rdi, [s_semi_sp]
				call io.write_cstr
				pop rdi
				call io.write_cstr
				lea rdi, [s_colon]
				call io.write_cstr
				mov edi, ebx
				call io.write_dec64
			.out:
			end
			ret

			// tokenize_to_cstr_argv(args_ptr=rdi, args_end=rsi, out_argv=rdx, max_argv=rcx, str_buf=r8, str_cap=r9) -> rax=argc
		tokenize_to_cstr_argv:
			frame save rbx, r12, r13, r14, r15, align 16
				mov r12, rdi                    // cur
				mov r13, rsi                    // end
				mov r14, rdx                    // out_argv
				mov r15, rcx                    // max_argv
				mov rbx, r8                     // str_buf
				xor r10d, r10d                  // argc = 0
				xor r11d, r11d                  // str_pos = 0
			.ta_lp:
				cmp r10, r15
				jae .ta_done
				mov rdi, r12
				mov rsi, r13
				call clip.next_tok              // rax=tok_ptr, rdx=tok_len, rcx=rest
				test rdx, rdx
				jz .ta_done
				mov r12, rcx
				lea r8, [r11 + rdx + 1]
				cmp r8, r9
				ja .ta_done
				lea r8, [rbx + r11]
				mov qword [r14 + r10*8], r8
				xor ecx, ecx
			.ta_cp:
				cmp rcx, rdx
				jae .ta_nul
				mov sil, byte [rax + rcx]
				mov byte [r8 + rcx], sil
				inc rcx
				jmp .ta_cp
			.ta_nul:
				mov byte [r8 + rdx], 0
				lea r11, [r11 + rdx + 1]
				inc r10
				jmp .ta_lp
			.ta_done:
				mov qword [r14 + r10*8], 0
				mov rax, r10
			end
			ret

		end
