// tools/defogger/commands/core.asm — Core target, execution, session, info, thread, source, and TUI commands
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/fmt.hydro" as fmt
import "std/mem.hydro" as mem
import "defogger/api/types.asm" as kapi
import "defogger/platform/linux/io.asm" as io
import "defogger/core/provenance.asm" as prov
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/cmd_table.asm" as cmdt
import "defogger/core/pe.asm" as pe
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/rsp/types.asm" as rt
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/common/adapter_rsp.asm" as arsp
import "defogger/target/common/adapter_kdp.asm" as akdp
import "defogger/script/types.asm" as ks
import "defogger/target/common/kscript_bridge.asm" as ksb
import "defogger/capture/audit.asm" as aud
import "defogger/replay/reverse.asm" as rev
import "defogger/replay/controller.asm" as ctrl
import "defogger/ui/term.asm" as term
import "defogger/ui/term_linux.asm" as tlin
import "defogger/ui/model.asm" as mdl
import "defogger/ui/tui.asm" as tui
import "defogger/ui/model_live.asm" as mlive
import "defogger/target/kfd/hazard.asm" as kfdhaz
import "defogger/target/kfd/client.asm" as kfdcli
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/native.asm" as nat
import "defogger/commands/replay.asm" as cmd_rep


if_arch x86_64
	contract cmd_quit
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 256
		stack_net 0
	end
	contract cmd_help
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end
	contract cmd_target
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2176
		stack_net 0
	end
	contract cmd_cont
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 6488
		stack_net 0
	end
	contract cmd_si
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 6736
		stack_net 0
	end
	contract cmd_caps
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10112
		stack_net 0
	end
	contract cmd_info
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10224
		stack_net 0
	end
	contract cmd_thread
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10048
		stack_net 0
	end
	contract cmd_detach
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1920
		stack_net 0
	end
	contract cmd_kill
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1920
		stack_net 0
	end
	contract cmd_eval
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4792
		stack_net 0
	end
	contract cmd_assert
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4808
		stack_net 0
	end
	contract cmd_maps
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10024
		stack_net 0
	end
	contract _hex_span
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, r8, flags
		stack_max 0
		stack_net 0
	end
	contract cmd_list
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10048
		stack_net 0
	end
	contract cmd_dir
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 80
		stack_net 0
	end
	contract cmd_tui
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 8192
		stack_net 0
	end
end

region rodata, align=8
s_kill_haz_pfx: byte "kill: HAZARD: ", 0
s_kill_haz_see: byte "kill: see ", 0
s_kill_haz_ref: byte "kill: refused while KFD DBG_TRAP is attached; run 'gpu detach' first", 10, 0
s_dir_clear_arg:  byte "-clear", 0
s_dir_cleared:    byte "source search directories cleared\n", 0
s_dir_added:      byte "source dir: ", 0
s_dir_full:       byte "error: source search path full or invalid\n", 0
s_dir_hdr:        byte "source search path:\n", 0
s_dir_indent:     byte "  ", 0
s_dir_dfg_pfx:   byte "  (defogger) ", 0
s_dir_cwd:        byte "  (cwd) .\n", 0
s_err_conn:    byte "error: failed to connect to remote target\n", 0
c_native:      byte "native", 0
c_remote:      byte "remote", 0
c_kdp:         byte "kdp", 0
s_help_hdr:    byte "defogger commands:\n", 0
s_tgt_hdr:     byte "target: ", 0
s_tgt_native_ok: byte "native-linux-x86_64\n", 0
s_tgt_arch:    byte " (arch=", 0
s_tgt_regs:    byte ", regs=", 0
s_assert_ok:   byte "ASSERT PASS\n", 0
s_star_sp:     byte "* ", 0
s_tid_eq:      byte "tid=", 0
s_hits_eq:     byte " hits=", 0
s_thr_wave_sw:   byte "switched to wave W", 0
s_thr_wave_pc:   byte " at ", 0
s_err_bad_wave:  byte "thread: invalid wave id", 10, 0
c_nonstop:        byte "nonstop", 0
c_mode:           byte "mode", 0
s_nonstop_ok:     byte "QNonStop updated", 10, 0
s_mode_ok:        byte "x86 decode mode updated", 10, 0
s_dash:           byte "-", 0
s_sp_open:        byte " [", 0
s_mm_ram:         byte "RAM]", 0
s_mm_rom:         byte "ROM]", 0
s_mm_flash:       byte "FLASH]", 0
s_maps_none:      byte "(no remote memory map)", 10, 0
s_j_maps:         byte "{\"maps\":[", 0
s_j_maps_start:   byte "{\"start\":\"", 0
s_j_maps_end:     byte 34,44,34,101,110,100,34,58,34,0
s_j_maps_perms:   byte ",\"perms\":", 0
s_j_maps_off:     byte ",\"offset\":\"", 0
s_j_maps_path:    byte ",\"path\":", 0
s_h_maps_tsv:     byte "start\tend\tperms\toffset\tpath\n", 0
s_j_end_arr:      byte "]}\n", 0
s_comma1:         byte 44, 0
s_quote:          byte 34, 0
s_rbrace:         byte 125, 0
s_tab:            byte 9, 0
s_hex_digits:     byte "0123456789abcdef"
s_err_cap:        byte "error: target lacks required capability\n", 0
s_proc_path:      byte "/proc/", 0
s_maps_suf:       byte "/maps", 0
s_off_zero:       byte "0x0000000000000000", 0
s_perm_rx:        byte "r-x", 0
s_emaps:          byte "error: failed to read /proc/<pid>/maps\n", 0
end

region text, align=16
// _hex_span(ptr=rdi,len=rsi) -> rax=value (0 on bad)
_hex_span:
	xor eax, eax
	xor ecx, ecx
.lp:
	cmp rcx, rsi
	jae .done
	movzx edx, byte [rdi + rcx]
	cmp dl, '0'
	jb .done
	cmp dl, '9'
	jbe .dig
	cmp dl, 'a'
	jb .up
	cmp dl, 'f'
	ja .done
	sub dl, 'a' - 10
	jmp .acc
.up:
	cmp dl, 'A'
	jb .done
	cmp dl, 'F'
	ja .done
	sub dl, 'A' - 10
	jmp .acc
.dig:
	sub dl, '0'
.acc:
	shl rax, 4
	or rax, rdx
	inc rcx
	jmp .lp
.done:
	ret

cmd_quit:
	// MCP consumes the quit flag and keeps the server resident.
	lea rdi, [st.g_ctx]
	call ptc.detach_attached
	test rax, rax
	js .retry
	mov dword [st.g_quit_flag], 1
	xor eax, eax
.retry:
	ret

cmd_help:
	frame save rbx, r12, r13, r14, align 16
		lea rdi, [s_help_hdr]
		call io.write_cstr
		xor ebx, ebx
	.tbl_lp:
		cmp ebx, dword [st.g_cmd_reg + cmdt.CmdRegistry.table_cnt]
		jae .done
		mov rax, qword [st.g_cmd_reg + cmdt.CmdRegistry.tables_ptr]
		imul rcx, rbx, cmdt.CmdTableRef.SIZE
		mov r12, qword [rax + rcx + cmdt.CmdTableRef.descs]
		mov r13, qword [rax + rcx + cmdt.CmdTableRef.count]
		xor r14d, r14d
	.ent_lp:
		cmp r14, r13
		jae .tbl_nx
		imul rcx, r14, cmdt.CmdDesc.SIZE
		lea rdi, [r12 + rcx]
		lea rsi, [st.g_dec_buf]
		mov edx, 255
		call cmdt.format_help_line
		lea rdi, [st.g_dec_buf]
		mov rsi, rax
		call io.write_str
		inc r14
		jmp .ent_lp
	.tbl_nx:
		inc ebx
		jmp .tbl_lp
	.done:
		xor eax, eax
	end
	ret

cmd_target:
	frame save rbx, r12, r13, locals(buf: u8[336]), align 16
		// [rsp+0..63]=TargetDesc, [rsp+64..319]=path_buf
		mov r12, rdi                    // args_ptr
		mov r13, rsi                    // args_end

		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov rbx, rcx                    // after subcmd
		push rax
		push rdx

		// "native"
		mov rdi, rax
		mov rsi, rdx
		lea rdx, [c_native]
		call cmn.tok_is
		test rax, rax
		jnz .t_native

		// "remote"
		mov rdi, qword [rsp + 8]
		mov rsi, qword [rsp + 0]
		lea rdx, [c_remote]
		call cmn.tok_is
		test rax, rax
		jnz .t_remote

		// "kdp"
		mov rdi, qword [rsp + 8]
		mov rsi, qword [rsp + 0]
		lea rdx, [c_kdp]
		call cmn.tok_is
		test rax, rax
		jnz .t_kdp

		// "nonstop" (on|off) — RSP QNonStop control
		mov rdi, qword [rsp + 8]
		mov rsi, qword [rsp + 0]
		lea rdx, [c_nonstop]
		call cmn.tok_is
		test rax, rax
		jnz .t_nonstop

		// "mode" (16|32|64|auto) — RSP x86 decode mode override
		mov rdi, qword [rsp + 8]
		mov rsi, qword [rsp + 0]
		lea rdx, [c_mode]
		call cmn.tok_is
		test rax, rax
		jnz .t_mode

		add rsp, 16
		jmp .usage

	.t_nonstop:
		add rsp, 16
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		xor esi, esi
		cmp rdx, 2
		jne .tns_chk1
		cmp byte [rax], 'o'
		jne .tns_chk1
		cmp byte [rax + 1], 'n'
		jne .tns_chk1
		mov esi, 1
		jmp .tns_go
	.tns_chk1:
		cmp rdx, 1
		jne .tns_go
		cmp byte [rax], '1'
		jne .tns_go
		mov esi, 1
	.tns_go:
		lea rdi, [st.g_rsp_ad]
		call arsp.rsp_adapter_set_nonstop
		test rax, rax
		js .conn_fail
		lea rdi, [s_nonstop_ok]
		call io.write_cstr
		jmp .ok

	.t_mode:
		add rsp, 16
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		xor esi, esi                    // 0 = auto
		cmp rdx, 2
		jne .tm_go
		cmp byte [rax], '1'
		jne .tm_32
		cmp byte [rax + 1], '6'
		jne .tm_go
		mov esi, ct.TARCH_X86_16
		jmp .tm_go
	.tm_32:
		cmp byte [rax], '3'
		jne .tm_64
		cmp byte [rax + 1], '2'
		jne .tm_go
		mov esi, ct.TARCH_X86_32
		jmp .tm_go
	.tm_64:
		cmp byte [rax], '6'
		jne .tm_go
		cmp byte [rax + 1], '4'
		jne .tm_go
		mov esi, ct.TARCH_X86_64
	.tm_go:
		lea rdi, [st.g_rsp_ad]
		call arsp.rsp_set_arch_override
		lea rdi, [st.g_rsp_ad]
		call arsp.rsp_refresh_x86_mode
		lea rdi, [s_mode_ok]
		call io.write_cstr
		jmp .ok

	.t_native:
		add rsp, 16
		lea rax, [st.g_native_ops]
		mov qword [st.g_target + ct.TargetHandle.ops], rax
		lea rax, [st.g_ctx]
		mov qword [st.g_target + ct.TargetHandle.self], rax
		lea rdi, [s_tgt_hdr]
		call io.write_cstr
		lea rdi, [s_tgt_native_ok]
		call io.write_cstr
		jmp .ok

	.t_remote:
		add rsp, 16
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		lea rdi, [st.g_rsp_ad]
		mov rsi, rax
		call arsp.rsp_connect_remote
		test rax, rax
		js .conn_fail
		lea rax, [st.g_rsp_ops]
		mov qword [st.g_target + ct.TargetHandle.ops], rax
		lea rax, [st.g_rsp_ad]
		mov qword [st.g_target + ct.TargetHandle.self], rax
		jmp .print_desc

	.t_kdp:
		add rsp, 16
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		// Strip optional "unix:" prefix
		cmp rdx, 6
		jb .kdp_cp
		cmp byte [rax + 0], 'u'
		jne .kdp_cp
		cmp byte [rax + 1], 'n'
		jne .kdp_cp
		cmp byte [rax + 2], 'i'
		jne .kdp_cp
		cmp byte [rax + 3], 'x'
		jne .kdp_cp
		cmp byte [rax + 4], ':'
		jne .kdp_cp
		add rax, 5
		sub rdx, 5
	.kdp_cp:
		cmp rdx, 255
		jae .usage
		xor ecx, ecx
	.kdp_cplp:
		cmp rcx, rdx
		jae .kdp_cpdn
		movzx r8d, byte [rax + rcx]
		mov byte [rsp + 64 + rcx], r8b
		inc rcx
		jmp .kdp_cplp
	.kdp_cpdn:
		mov byte [rsp + 64 + rcx], 0
		lea rdi, [st.g_kdp_ad]
		lea rsi, [rsp + 64]
		call akdp.kdp_connect_unix
		test rax, rax
		js .conn_fail
		lea rax, [st.g_kdp_ops]
		mov qword [st.g_target + ct.TargetHandle.ops], rax
		lea rax, [st.g_kdp_ad]
		mov qword [st.g_target + ct.TargetHandle.self], rax

	.print_desc:
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.describe
		lea rdi, [s_tgt_hdr]
		call io.write_cstr
		mov rdi, qword [rsp + ct.TargetDesc.name_ptr]
		call io.write_cstr
		lea rdi, [s_tgt_arch]
		call io.write_cstr
		mov edi, dword [rsp + ct.TargetDesc.arch]
		call cmn.print_arch_name
		lea rdi, [s_tgt_regs]
		call io.write_cstr
		mov edi, dword [rsp + ct.TargetDesc.reg_count]
		call io.write_dec64
		lea rdi, [cmn.s_rparen_nl]
		call io.write_cstr
		jmp .ok

	.conn_fail:
		lea rdi, [s_err_conn]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_cont:
	frame locals(stop_info: u8[56]), align 16
		// [rsp+0..47]=TargetStopInfo
		call cmn.is_native_target
		test eax, eax
		jz .remote
		lea rdi, [st.g_ctx]
		call ptc.cont
		call cmn.print_stop_status
		jmp .ok
	.remote:
	.rem_lp:
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.resume
		test rax, rax
		js .io_err
		// Check Kscript condition if stopped at a remote BP
		mov esi, dword [rsp + ct.TargetStopInfo.bp_id]
		test esi, esi
		jz .rem_rep
		lea rdi, [st.g_ks_host]
		xor edx, edx
		call ksb.eval_bp_cond
		test eax, eax
		jz .rem_lp
	.rem_rep:
		mov rdi, rsp
		call cmn.report_remote_stop
		jmp .ok
	.io_err:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_si:
	frame save rbx, locals(stop_info: u8[56]), align 16
		// [rsp+0..47]=TargetStopInfo
		mov ebx, 1
		call clip.next_tok
		test rdx, rdx
		jz .go
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .go
		test rax, rax
		jz .go
		mov rbx, rax
	.go:
		call cmn.is_native_target
		test eax, eax
		jz .rem_lp
	.nat_lp:
		cmp dword [st.g_live_rec_active], 0
		je .nat_plain
		call cmd_rep._live_rec_step
		cmp qword [st.g_audit_arena + aud.AuditState.delta_len], aud.AUDIT_DELTA_FLUSH
		jb .nat_after_step
		push rax
		lea rdi, [st.g_audit_arena]
		call aud.audit_flush_deltas
		pop rax
		jmp .nat_after_step
	.nat_plain:
		lea rdi, [st.g_ctx]
		call ptc.step_one
	.nat_after_step:
		dec rbx
		jz .nat_rep
		cmp eax, kapi.STOP_STEP
		je .nat_lp
	.nat_rep:
		call cmn.print_stop_status
		jmp .ok
	.rem_lp:
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.step
		test rax, rax
		js .ok
		dec rbx
		jz .rem_rep
		cmp dword [rsp + ct.TargetStopInfo.reason], kapi.STOP_STEP
		je .rem_lp
	.rem_rep:
		mov rdi, rsp
		call cmn.report_remote_stop
	.ok:
		xor eax, eax
	end
	ret

cmd_caps:
	frame locals(desc: u8[72]), align 16
		// [rsp+0..63]=TargetDesc
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.describe
		lea rdi, [s_tgt_hdr]
		call io.write_cstr
		mov rdi, qword [rsp + ct.TargetDesc.name_ptr]
		call io.write_cstr
		lea rdi, [s_tgt_arch]
		call io.write_cstr
		mov edi, dword [rsp + ct.TargetDesc.arch]
		call cmn.print_arch_name
		lea rdi, [s_tgt_regs]
		call io.write_cstr
		mov edi, dword [rsp + ct.TargetDesc.reg_count]
		call io.write_dec64
		lea rdi, [cmn.s_rparen_nl]
		call io.write_cstr

		cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_NATIVE
		jne .caps_done
		mov edi, 19
		xor esi, esi
		xor edx, edx
		xor ecx, ecx
		xor r8d, r8d
		call nat.exec_native_cmd
	.caps_done:
		xor eax, eax
	end
	ret

cmd_info:
	frame save rbx, r12, r13, r14, locals(buf: u8[160]), align 16
		// [rsp+0..127]=tids[32], [rsp+128]=cur_tid
		mov r12, rdi
		mov r13, rsi
		mov r14, rdx
		mov rbx, rcx
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_INFO
		mov rsi, r12
		mov rdx, r13
		mov rcx, r14
		mov r8, rbx
		call nat.exec_native_cmd
		jmp .ok

	.remote:
		// Check "info threads" vs "info break" (or "bl")
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .rem_bps
		mov rdi, rax
		mov rsi, rdx
		lea rdx, [cmn.c_threads]
		call cmn.tok_is
		test rax, rax
		jnz .rem_threads

	.rem_bps:
		// Choose bps array based on active backend
		lea rdi, [st.g_rsp_ops]
		lea r12, [st.g_rsp_ad + arsp.RspAdapter.bps]
		cmp qword [st.g_target + ct.TargetHandle.ops], rdi
		je .bp_scan
		lea r12, [st.g_kdp_ad + akdp.KdpAdapter.bps]
	.bp_scan:
		xor ebx, ebx
		xor r14d, r14d                  // found count
	.bp_lp:
		cmp ebx, ct.TMAX_REMOTE_BPS
		jae .bp_done
		imul rax, rbx, ct.RemoteBpEntry.SIZE
		lea r13, [r12 + rax]
		cmp dword [r13 + ct.RemoteBpEntry.id], 0
		je .bp_nx
		inc r14d
		lea rdi, [cmn.s_hash]
		call io.write_cstr
		mov edi, dword [r13 + ct.RemoteBpEntry.id]
		call io.write_dec64
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		mov rdi, qword [r13 + ct.RemoteBpEntry.addr]
		call io.write_hex64
		lea rdi, [s_hits_eq]
		call io.write_cstr
		mov edi, dword [r13 + ct.RemoteBpEntry.hits]
		call io.write_dec64
		call io.write_nl
	.bp_nx:
		inc ebx
		jmp .bp_lp
	.bp_done:
		test r14d, r14d
		jnz .ok
		lea rdi, [cmn.s_no_bps]
		call io.write_cstr
		jmp .ok

	.rem_threads:
		lea rdi, [st.g_target]
		mov rsi, rsp
		mov edx, 32
		lea rcx, [rsp + 128]
		call disp.threads_list
		test rax, rax
		jle .ok
		mov r14, rax
		xor ebx, ebx
	.tlp:
		cmp rbx, r14
		jae .ok
		mov eax, dword [rsp + rbx * 4]
		cmp eax, dword [rsp + 128]
		jne .t_sp
		lea rdi, [s_star_sp]
		call io.write_cstr
		jmp .t_id
	.t_sp:
		lea rdi, [cmn.s_sp2]
		call io.write_cstr
	.t_id:
		lea rdi, [s_tid_eq]
		call io.write_cstr
		mov edi, dword [rsp + rbx * 4]
		call io.write_dec64
		call io.write_nl
		inc rbx
		jmp .tlp

	.ok:
		xor eax, eax
	end
	ret

cmd_thread:
	frame save rbx, r12, r13, align 16
		mov r12, rdi
		mov r13, rsi
		// Check if argument selects a GPU wave: w<N>, W<N>, or >= 0x80000000
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .thr_cpu_disp
		mov bl, byte [rax]
		cmp bl, 'w'
		je .thr_wave_pfx
		cmp bl, 'W'
		je .thr_wave_pfx
		// Check numeric >= TENTITY_WAVE_ID_BASE
		push rax
		push rdx
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		mov rcx, rax
		pop r8
		pop r9
		test rdx, rdx
		jz .thr_cpu_disp
		mov eax, ct.TENTITY_WAVE_ID_BASE
		cmp rcx, rax
		jb .thr_cpu_disp
		sub rcx, rax
		jmp .thr_wave_sel
	.thr_wave_pfx:
		cmp rdx, 2
		jb .thr_cpu_disp
		lea rdi, [rax + 1]
		lea rsi, [rdx - 1]
		call clip.parse_u64
		test rdx, rdx
		jz .thr_cpu_disp
		mov rcx, rax
	.thr_wave_sel:
		lea rdi, [st.g_gpu_ent]
		mov esi, ecx
		call gent.select_wave
		test rax, rax
		jz .thr_bad_wave
		mov rbx, rax
		mov eax, dword [st.g_dfg_loaded]
		mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
		lea rdi, [st.g_wave_ctx]
		mov rsi, rbx
		call wi.auto_associate_shader
		lea rdi, [s_thr_wave_sw]
		call io.write_cstr
		mov edi, dword [rbx + gent.GpuWaveEntity.wave_id]
		call io.write_dec64
		lea rdi, [s_thr_wave_pc]
		call io.write_cstr
		mov rdi, qword [rbx + gent.GpuWaveEntity.pc]
		call io.write_hex64
		call io.write_nl
		jmp .ok
	.thr_bad_wave:
		lea rdi, [s_err_bad_wave]
		call io.write_cstr
		jmp .ok

	.thr_cpu_disp:
		lea rdi, [st.g_gpu_ent]
		call gent.select_cpu
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_THREAD
		mov rsi, r12
		mov rdx, r13
		xor ecx, ecx
		xor r8d, r8d
		call nat.exec_native_cmd
		jmp .ok
	.remote:
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .ok
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .ok
		mov rbx, rax
		lea rdi, [st.g_target]
		mov rsi, rbx
		call disp.thread_select
		test rax, rax
		js .ok
		lea rdi, [cmn.s_thr_sw]
		call io.write_cstr
		mov rdi, rbx
		call io.write_dec64
		call io.write_nl
	.ok:
		xor eax, eax
	end
	ret

cmd_detach:
	lea rdi, [st.g_target]
	call disp.detach
	test rax, rax
	jns .ok
	cmp dword [st.g_ctx + kapi.TargetCtx.cleanup_only], 0
	je .notgt
	ret
.ok:
	lea rdi, [cmn.s_detached]
	call io.write_cstr
	xor eax, eax
	ret
.notgt:
	lea rdi, [cmn.s_err_notgt]
	call io.write_cstr
	xor eax, eax
	ret

cmd_kill:
	frame save rbx, align 16
		lea rdi, [st.g_kfd_sess]
		call kfdcli.check_kill_hazard
		test rax, rax
		jz .kill_ok
		mov rbx, rax
		lea rdi, [rel s_kill_haz_pfx]
		call io.write_cstr
		mov rdi, qword [rbx + kfdhaz.KfdHazardRule.summary_ptr]
		call io.write_cstr
		call io.write_nl
		lea rdi, [rel s_kill_haz_see]
		call io.write_cstr
		mov rdi, qword [rbx + kfdhaz.KfdHazardRule.doc_anchor_ptr]
		call io.write_cstr
		call io.write_nl
		lea rdi, [rel s_kill_haz_ref]
		call io.write_cstr
		xor eax, eax
		jmp .done
	.kill_ok:
		lea rdi, [st.g_target]
		call disp.kill
		test rax, rax
		js .notgt
		lea rdi, [cmn.s_killed_ok]
		call io.write_cstr
		xor eax, eax
		jmp .done
	.notgt:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
		xor eax, eax
	.done:
	end
	ret

cmd_eval:
	frame locals(buf: u8[88]), align 16
		// [rsp+0..63]=KsResult, [rsp+64..87]=KsError
		mov rax, rsi
		sub rax, rdi
		test rax, rax
		jz .usage
		mov rdx, rax
		mov rsi, rdi
		lea rdi, [st.g_ks_host]
		mov rcx, rsp
		lea r8, [rsp + 64]
		call ksb.run_script
		test rax, rax
		js .err
		cmp dword [rsp + ks.KsResult.stack_depth], 0
		je .ok
		lea rdi, [rsp + ks.KsResult.top_val]
		call cmn.print_ks_val
		call io.write_nl
		jmp .ok
	.err:
		push rax
		lea rdi, [cmn.s_ks_err]
		call io.write_cstr
		pop rdi
		neg rdi
		call io.write_dec64
		call io.write_nl
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_assert:
	frame save rbx, r12, locals(buf: u8[88]), align 16
		// [rsp+0..63]=KsResult, [rsp+64..87]=KsError
		// Trim leading spaces
	.sk:
		cmp rdi, rsi
		jae .usage
		cmp byte [rdi], ' '
		je .sk_i
		cmp byte [rdi], 9
		je .sk_i
		jmp .have
	.sk_i:
		inc rdi
		jmp .sk
	.have:
		mov r12, rsi
		sub r12, rdi
		cmp r12, 3900
		jae .usage

		// Build: "assert { <expr> } \"assert\"" in g_ks_tmp_buf
		lea rbx, [st.g_ks_tmp_buf]
		mov dword [rbx + 0], 0x65737361 // "asse"
		mov dword [rbx + 4], 0x7b207472 // "rt {"
		mov byte  [rbx + 8], ' '
		xor ecx, ecx
	.cp:
		cmp rcx, r12
		jae .cp_dn
		movzx eax, byte [rdi + rcx]
		mov byte [rbx + 9 + rcx], al
		inc rcx
		jmp .cp
	.cp_dn:
		lea r8, [rbx + 9 + r12]
		mov byte [r8 + 0], ' '
		mov byte [r8 + 1], '}'
		mov byte [r8 + 2], ' '
		mov byte [r8 + 3], 34           // '"'
		mov byte [r8 + 4], 'a'
		mov byte [r8 + 5], 's'
		mov byte [r8 + 6], 's'
		mov byte [r8 + 7], 'e'
		mov byte [r8 + 8], 'r'
		mov byte [r8 + 9], 't'
		mov byte [r8 + 10], 34          // '"'
		lea rdx, [r12 + 20]

		lea rdi, [st.g_ks_host]
		mov rsi, rbx
		mov rcx, rsp
		lea r8, [rsp + 64]
		call ksb.run_script
		mov rbx, rax
		test eax, eax
		jz .pass
		cmp eax, ks.KS_ERR_ASSERT_FAIL
		je .afail
		cmp eax, ks.KS_ERR_INCONCLUSIVE
		je .ainc
		lea rdi, [cmn.s_ks_err]
		call io.write_cstr
		movsxd rdi, ebx
		neg rdi
		call io.write_dec64
		call io.write_nl
		mov dword [st.g_exit_code], 1
		jmp .ok
	.pass:
		lea rdi, [s_assert_ok]
		call io.write_cstr
		jmp .ok
	.afail:
		lea rdi, [cmn.s_ks_assert_fail]
		call io.write_cstr
		mov dword [st.g_exit_code], 1
		jmp .ok
	.ainc:
		lea rdi, [cmn.s_ks_assert_inc]
		call io.write_cstr
		mov dword [st.g_exit_code], 2
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_maps:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[640]), align 16
		// RSP/KDP capability gating preserved
		lea rax, [st.g_native_ops]
		cmp qword [st.g_target + ct.TargetHandle.ops], rax
		je .native_maps
		lea rdi, [st.g_target]
		call disp.caps
		mov ecx, ct.TCAP_MAPS
		test rax, rcx
		jnz .rsp_maps_entry
		lea rdi, [s_err_cap]
		call io.write_cstr
		jmp .ok
	.rsp_maps_entry:
		lea rdx, [st.g_rsp_ad + arsp.RspAdapter.memmap + rt.RspMemMap.count]
		// fall through to existing rsp path below via jmp
		jmp .rsp_maps
	.native_maps:
		cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
		jne .native_live
		// offline / idle
		cmp dword [st.g_out_fmt], 0
		je .text_maps_none
		// offline modules as maps entries
		mov r12, qword [pe._g_pe + pe.PeVec.len]
		cmp dword [st.g_out_fmt], 1
		je .off_json
		lea rdi, [s_h_maps_tsv]
		call io.write_cstr
		xor r13d, r13d
	.off_tlp:
		cmp r13, r12
		jae .ok
		mov rax, qword [pe._g_pe + pe.PeVec.ptr]
		imul rdx, r13, pe.ModuleEntry.SIZE
		lea r14, [rax + rdx]
		mov rdi, qword [r14 + pe.ModuleEntry.base]
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [r14 + pe.ModuleEntry.vend]
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		lea rdi, [s_perm_rx]
		call io.write_cstr
		lea rdi, [s_tab]
		call io.write_cstr
		lea rdi, [s_off_zero]
		call io.write_cstr
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [r14 + pe.ModuleEntry.path]
		mov esi, dword [r14 + pe.ModuleEntry.path_len]
		call cmn.tsv_str
		call io.write_nl
		inc r13
		jmp .off_tlp
	.off_json:
		lea rdi, [s_j_maps]
		call io.write_cstr
		xor r13d, r13d
	.off_jlp:
		cmp r13, r12
		jae .off_jdone
		mov rax, qword [pe._g_pe + pe.PeVec.ptr]
		imul rdx, r13, pe.ModuleEntry.SIZE
		lea r14, [rax + rdx]
		test r13, r13
		jz .off_jnc
		lea rdi, [s_comma1]
		call io.write_cstr
	.off_jnc:
		lea rdi, [s_j_maps_start]
		call io.write_cstr
		mov rdi, qword [r14 + pe.ModuleEntry.base]
		call io.write_hex64
		lea rdi, [s_j_maps_end]
		call io.write_cstr
		mov rdi, qword [r14 + pe.ModuleEntry.vend]
		call io.write_hex64
		lea rdi, [s_quote]
		call io.write_cstr
		lea rdi, [s_j_maps_perms]
		call io.write_cstr
		// perms string "r-x"
		lea rdi, [s_perm_rx]
		mov esi, 3
		call cmn.json_str
		lea rdi, [s_j_maps_off]
		call io.write_cstr
		lea rdi, [s_off_zero]
		call io.write_cstr
		lea rdi, [s_quote]
		call io.write_cstr
		lea rdi, [s_j_maps_path]
		call io.write_cstr
		mov rdi, qword [r14 + pe.ModuleEntry.path]
		mov esi, dword [r14 + pe.ModuleEntry.path_len]
		call cmn.json_str
		lea rdi, [s_rbrace]
		call io.write_cstr
		inc r13
		jmp .off_jlp
	.off_jdone:
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .ok
	.text_maps_none:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
		jmp .ok
	.native_live:
		cmp dword [st.g_out_fmt], 0
		je .native_text
		// build /proc/<pid>/maps in buf
		lea rdi, [rsp + 0]
		lea rsi, [s_proc_path]
		mov edx, 6
		call mem.copy
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		lea rdi, [rsp + 6]
		mov esi, 24
		mov edx, dword [st.g_ctx + kapi.TargetCtx.pid]
		call fmt.u64_dec
		lea r8, [rsp + 6]
		add r8, rax
		lea r9, [s_maps_suf]
		xor ecx, ecx
	.mpath_lp:
		mov al, byte [r9 + rcx]
		mov byte [r8 + rcx], al
		test al, al
		jz .mpath_done
		inc rcx
		jmp .mpath_lp
	.mpath_done:
		lea rdi, [rsp + 0]
		lea rsi, [st.g_list_buf]
		mov edx, 524288
		call io.read_file
		test rdx, rdx
		jz .maps_rd_err
		lea r12, [st.g_list_buf]
		lea r13, [r12 + rax]
		cmp dword [st.g_out_fmt], 1
		je .m_json_open
		lea rdi, [s_h_maps_tsv]
		call io.write_cstr
		jmp .m_line_init
	.m_json_open:
		lea rdi, [s_j_maps]
		call io.write_cstr
		xor r15d, r15d                 // emitted count
	.m_line_init:
		mov r14, r12                   // line start
		xor ebx, ebx                   // json first flag? use [rsp+?]; use r15 for emitted
		xor r15d, r15d
	.m_line_lp:
		cmp r14, r13
		jae .m_done
		mov rbx, r14
	.m_eol:
		cmp rbx, r13
		jae .m_eol_done
		cmp byte [rbx], 10
		je .m_eol_done
		inc rbx
		jmp .m_eol
	.m_eol_done:
		mov rax, rbx
		sub rax, r14
		test rax, rax
		jz .m_next
		// parse fields: range perms offset dev inode path
		// range token until space; find '-'
		mov r8, r14
		mov r9, r14
	.m_rng:
		cmp r9, rbx
		jae .m_next
		cmp byte [r9], ' '
		je .m_rng_end
		cmp byte [r9], '-'
		jne .m_rng_nx
		mov r8, r9
	.m_rng_nx:
		inc r9
		jmp .m_rng
	.m_rng_end:
		// start = _hex_span(r14, r8-r14), end = _hex_span(r8+1, r9-r8-1)
		mov qword [rsp + 640 - 72], r8
		mov rdi, r14
		mov rsi, r8
		sub rsi, r14
		call _hex_span
		mov qword [rsp + 640 - 64], rax   // start
		mov r8, qword [rsp + 640 - 72]
		lea rdi, [r8 + 1]
		mov rsi, r9
		sub rsi, r8
		dec rsi
		call _hex_span
		mov qword [rsp + 640 - 56], rax   // end
		// perms = token after spaces
		inc r9
	.m_sk1:
		cmp r9, rbx
		jae .m_next
		cmp byte [r9], ' '
		jne .m_perms_s
		inc r9
		jmp .m_sk1
	.m_perms_s:
		mov r10, r9
	.m_perms_e:
		cmp r9, rbx
		jae .m_perms_done
		cmp byte [r9], ' '
		je .m_perms_done
		inc r9
		jmp .m_perms_e
	.m_perms_done:
		// offset token
		mov qword [rsp + 640 - 48], r10  // perms ptr
		mov rax, r9
		sub rax, r10
		mov qword [rsp + 640 - 40], rax  // perms len
		inc r9
	.m_sk2:
		cmp r9, rbx
		jae .m_next
		cmp byte [r9], ' '
		jne .m_off_s
		inc r9
		jmp .m_sk2
	.m_off_s:
		mov r10, r9
	.m_off_e:
		cmp r9, rbx
		jae .m_off_done
		cmp byte [r9], ' '
		je .m_off_done
		inc r9
		jmp .m_off_e
	.m_off_done:
		mov qword [rsp + 640 - 32], r10  // off ptr
		mov rax, r9
		sub rax, r10
		mov qword [rsp + 640 - 24], rax  // off len
		// skip dev, inode to path: skip 2 more tokens
		inc r9
		xor ecx, ecx
	.m_skip2:
		cmp ecx, 2
		jae .m_path_s
	.m_s2a:
		cmp r9, rbx
		jae .m_next
		cmp byte [r9], ' '
		jne .m_s2b
		inc ecx
		inc r9
		jmp .m_skip2
	.m_s2b:
		inc r9
		jmp .m_s2a
	.m_path_s:
		cmp r9, rbx
		jae .m_path_empty
	.m_path_sk:
		cmp r9, rbx
		jae .m_path_empty
		cmp byte [r9], ' '
		jne .m_path_go
		inc r9
		jmp .m_path_sk
	.m_path_go:
		mov r10, r9
		mov rax, rbx
		sub rax, r10
		mov qword [rsp + 640 - 16], r10
		mov qword [rsp + 640 - 8], rax
		jmp .m_emit
	.m_path_empty:
		mov qword [rsp + 640 - 16], 0
		mov qword [rsp + 640 - 8], 0
	.m_emit:
		cmp dword [st.g_out_fmt], 1
		je .m_emit_json
		// TSV: start end perms offset path
		mov rdi, qword [rsp + 640 - 64]
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [rsp + 640 - 56]
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [rsp + 640 - 48]
		mov rsi, qword [rsp + 640 - 40]
		call cmn.tsv_str
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [rsp + 640 - 32]
		mov rsi, qword [rsp + 640 - 24]
		call cmn.tsv_str
		lea rdi, [s_tab]
		call io.write_cstr
		cmp qword [rsp + 640 - 8], 0
		je .m_tnl
		mov rdi, qword [rsp + 640 - 16]
		mov rsi, qword [rsp + 640 - 8]
		call cmn.tsv_str
	.m_tnl:
		call io.write_nl
		jmp .m_next
	.m_emit_json:
		test r15, r15
		jz .m_jnc
		lea rdi, [s_comma1]
		call io.write_cstr
	.m_jnc:
		inc r15
		lea rdi, [s_j_maps_start]
		call io.write_cstr
		mov rdi, qword [rsp + 640 - 64]
		call io.write_hex64
		lea rdi, [s_j_maps_end]
		call io.write_cstr
		mov rdi, qword [rsp + 640 - 56]
		call io.write_hex64
		lea rdi, [s_quote]
		call io.write_cstr
		lea rdi, [s_j_maps_perms]
		call io.write_cstr
		mov rdi, qword [rsp + 640 - 48]
		mov rsi, qword [rsp + 640 - 40]
		call cmn.json_str
		lea rdi, [s_j_maps_off]
		call io.write_cstr
		mov rdi, qword [rsp + 640 - 32]
		mov rsi, qword [rsp + 640 - 24]
		call io.write_str
		lea rdi, [s_quote]
		call io.write_cstr
		lea rdi, [s_j_maps_path]
		call io.write_cstr
		cmp qword [rsp + 640 - 8], 0
		je .m_jempty
		mov rdi, qword [rsp + 640 - 16]
		mov rsi, qword [rsp + 640 - 8]
		call cmn.json_str
		jmp .m_jclose
	.m_jempty:
		sub rsp, 16
		mov byte [rsp], '"'
		mov byte [rsp + 1], '"'
		mov rdi, rsp
		mov esi, 2
		call io.write_str
		add rsp, 16
	.m_jclose:
		lea rdi, [s_rbrace]
		call io.write_cstr
	.m_next:
		mov r14, rbx
		cmp r14, r13
		jae .m_done
		inc r14
		jmp .m_line_lp
	.m_done:
		cmp dword [st.g_out_fmt], 1
		jne .ok
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .ok
	.maps_rd_err:
		lea rdi, [s_emaps]
		call io.write_cstr
		jmp .ok
	.native_text:
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		call io.dump_proc_maps
		test rax, rax
		jns .ok
		lea rdi, [s_emaps]
		call io.write_cstr
		jmp .ok
	.rsp_maps:
		// RSP qXfer:memory-map:read regions (RAM / ROM / FLASH)
		mov ebx, dword [st.g_rsp_ad + arsp.RspAdapter.memmap + rt.RspMemMap.count]
		test ebx, ebx
		jz .rsp_maps_none
		xor r12d, r12d
	.rsp_maps_lp:
		cmp r12d, ebx
		jae .rsp_maps_done
		imul rax, r12, rt.RspMemRegion.SIZE
		lea r8, [st.g_rsp_ad + arsp.RspAdapter.mem_regions]
		add r8, rax
		mov rdi, qword [r8 + rt.RspMemRegion.start]
		push r8
		call io.write_hex64
		lea rdi, [s_dash]
		call io.write_cstr
		pop r8
		push r8
		mov rdi, qword [r8 + rt.RspMemRegion.start]
		add rdi, qword [r8 + rt.RspMemRegion.length]
		call io.write_hex64
		lea rdi, [s_sp_open]
		call io.write_cstr
		pop r8
		mov eax, dword [r8 + rt.RspMemRegion.kind]
		cmp eax, rt.RSP_MEM_ROM
		je .mm_rom
		cmp eax, rt.RSP_MEM_FLASH
		je .mm_flash
		lea rdi, [s_mm_ram]
		jmp .mm_pr
	.mm_rom:
		lea rdi, [s_mm_rom]
		jmp .mm_pr
	.mm_flash:
		lea rdi, [s_mm_flash]
	.mm_pr:
		call io.write_cstr
		call io.write_nl
		inc r12d
		jmp .rsp_maps_lp
	.rsp_maps_none:
		lea rdi, [s_maps_none]
		call io.write_cstr
	.rsp_maps_done:
	.ok:
		xor eax, eax
	end
	ret

cmd_list:
	frame save rbx, r12, align 16
		mov r12, rdi
		mov rbx, rsi
		// If GPU wave selected and no explicit arg, list shader source at wave PC
		lea rdi, [st.g_gpu_ent]
		call gent.get_selected_wave
		test rax, rax
		jz .list_cpu
		push rax
		mov rdi, r12
		mov rsi, rbx
		call clip.next_tok
		pop r8
		test rdx, rdx
		jnz .list_cpu
		mov eax, dword [st.g_dfg_loaded]
		mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
		lea rdi, [st.g_wave_ctx]
		mov rsi, r8
		call wi.print_list
		jmp .list_ok
	.list_cpu:
		mov rsi, r12
		mov rdx, rbx
		xor ecx, ecx
		xor r8d, r8d
		mov edi, nat.NCMD_LIST
		call nat.exec_native_cmd
	.list_ok:
		xor eax, eax
	end
	ret

cmd_dir:
	frame save rbx, r12, r13, align 16
		call clip.next_tok
		test rdx, rdx
		jz .cd_show
		mov r12, rax
		mov r13, rdx
		// Check "-clear"
		cmp r13, 6
		jne .cd_add
		mov rdi, r12
		lea rsi, [s_dir_clear_arg]
		mov edx, 6
		call mem.eq
		test rax, rax
		jz .cd_add
		lea rdi, [st.g_srcpath]
		call prov.srcpath_clear
		lea rdi, [s_dir_cleared]
		call io.write_cstr
		jmp .cd_ret
	.cd_add:
		lea rdi, [st.g_srcpath]
		mov rsi, r12
		mov rdx, r13
		call prov.srcpath_add_dir
		test rax, rax
		jz .cd_full
		lea rdi, [s_dir_added]
		call io.write_cstr
		mov rdi, r12
		mov rsi, r13
		call io.write_str
		call io.write_nl
		jmp .cd_ret
	.cd_full:
		lea rdi, [s_dir_full]
		call io.write_cstr
		jmp .cd_ret
	.cd_show:
		lea rdi, [s_dir_hdr]
		call io.write_cstr
		xor ebx, ebx
		mov r12d, dword [st.g_srcpath + prov.SrcSearchPath.count]
	.cd_lp:
		cmp rbx, r12
		jae .cd_dfg
		lea rdi, [s_dir_indent]
		call io.write_cstr
		mov rax, rbx
		shl rax, 8
		lea rdi, [st.g_srcpath + prov.SrcSearchPath.dirs]
		add rdi, rax
		call io.write_cstr
		call io.write_nl
		inc rbx
		jmp .cd_lp
	.cd_dfg:
		cmp byte [st.g_srcpath + prov.SrcSearchPath.sidecar_dir], 0
		je .cd_cwd
		lea rdi, [s_dir_dfg_pfx]
		call io.write_cstr
		lea rdi, [st.g_srcpath + prov.SrcSearchPath.sidecar_dir]
		call io.write_cstr
		call io.write_nl
	.cd_cwd:
		lea rdi, [s_dir_cwd]
		call io.write_cstr
	.cd_ret:
		xor eax, eax
	end
	ret

	// ---- Live TUI Command (`tui`) ----
cmd_tui:
	cmp dword [st.g_mcp_mode], 0
	jz .tui_allowed
	xor eax, eax
	ret
.tui_allowed:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[96]), align 16
		// [rsp+0..47]=TargetStopInfo, [rsp+48]=bp_id, [rsp+56]=cols, [rsp+60]=rows, [rsp+64..87]=KeyEvent

		// Bind LiveModel to active g_target + optional g_dfg_view + optional g_rev_sess KTR/KIDX
		lea rdi, [st.g_live_model]
		lea rsi, [st.g_target]
		xor edx, edx
		cmp dword [st.g_dfg_loaded], 0
		je .tui_nodfg
		lea rdx, [st.g_dfg_view]
	.tui_nodfg:
		xor ecx, ecx
		xor r8d, r8d
		xor r9d, r9d
		cmp dword [st.g_rev_open], 0
		je .tui_noktr
		lea rcx, [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.ktr_reader]
		lea r8, [st.g_rev_sess + ctrl.RevSession.kidx_rdr]
		mov r9, qword [st.g_rev_sess + ctrl.RevSession.ev_buf]
	.tui_noktr:
		call mlive.live_model_init

		lea rdi, [st.g_live_model]
		call mlive.live_model_refresh

		// Init TermGrid using g_work_arena (front: +0..512K, back: +512K..1M, out_buf: +1M..1.5M)
		lea rdi, [st.g_tui_grid]
		lea rsi, [st.g_work_arena]
		lea rdx, [st.g_work_arena + 524288]
		lea rcx, [st.g_tui_dirty]
		mov r8d, 256
		mov r9d, 128
		call term.term_grid_init

		lea rdi, [st.g_tui_app]
		lea rsi, [st.g_tui_grid]
		lea rdx, [mlive.live_model_vtable]
		lea rcx, [st.g_live_model]
		lea r8, [st.g_tui_lod]
		lea r9, [mlive.live_cmd_table]
		call tui.init

		mov rax, qword [st.g_live_model + mlive.LiveModel.cur_pc]
		mov qword [st.g_tui_app + tui.TuiApp.cursor + mdl.UiCursor.cursor_pc], rax
		mov rax, qword [st.g_live_model + mlive.LiveModel.mem_base]
		mov qword [st.g_tui_app + tui.TuiApp.mem_base], rax

		// Enter raw terminal mode
		lea rdi, [st.g_tui_tlin]
		mov esi, sys.STDIN
		mov edx, sys.STDOUT
		call tlin.term_linux_enter

		lea rdi, [st.g_tui_tlin]
		lea rsi, [rsp + 56]
		lea rdx, [rsp + 60]
		call tlin.term_linux_winsize
		lea rdi, [st.g_tui_grid]
		mov esi, dword [rsp + 56]
		mov edx, dword [rsp + 60]
		call term.term_grid_resize

	.tui_draw:
		lea rdi, [st.g_tui_app]
		call tui.render_frame
		lea rdi, [st.g_tui_grid]
		lea rsi, [st.g_work_arena + 1048576]
		mov edx, 524288
		call term.term_diff_flush
		mov edi, sys.STDOUT
		lea rsi, [st.g_work_arena + 1048576]
		mov rdx, rax
		call tlin.term_linux_write_frame

	.tui_lp:
		cmp dword [st.g_tui_app + tui.TuiApp.quit_flag], 0
		jne .tui_exit

		call tlin.term_linux_take_winch
		test eax, eax
		jz .tui_poll
		lea rdi, [st.g_tui_tlin]
		lea rsi, [rsp + 56]
		lea rdx, [rsp + 60]
		call tlin.term_linux_winsize
		lea rdi, [st.g_tui_grid]
		mov esi, dword [rsp + 56]
		mov edx, dword [rsp + 60]
		call term.term_grid_resize
		jmp .tui_draw

	.tui_poll:
		mov edi, sys.STDIN
		lea rsi, [st.g_tui_in_buf]
		mov edx, 256
		mov ecx, 50
		call tlin.term_linux_poll_read
		test rax, rax
		js .tui_exit
		jz .tui_lp

		mov r12, rax
		xor r13d, r13d
		xor r14d, r14d
	.tui_parse:
		cmp r13, r12
		jae .tui_after_in
		lea rdi, [st.g_tui_in_buf]
		add rdi, r13
		mov rsi, r12
		sub rsi, r13
		lea rdx, [rsp + 64]
		call term.term_parse_input
		test rax, rax
		jz .tui_after_in
		add r13, rax

		lea rdi, [st.g_tui_app]
		lea rsi, [rsp + 64]
		call tui.handle_key
		or r14d, eax

		// Execute any deferred live target action requested from TUI ':' command line
		mov eax, dword [st.g_live_model + mlive.LiveModel.pending_action]
		test eax, eax
		jz .tui_chk_q
		mov dword [st.g_live_model + mlive.LiveModel.pending_action], 0
		mov r15, qword [st.g_live_model + mlive.LiveModel.pending_arg]
		do native
			let live_act @ rax
			match live_act
				when mlive.LIVE_ACT_STEP goto .tui_act_step
				when mlive.LIVE_ACT_CONT goto .tui_act_cont
				when mlive.LIVE_ACT_BREAK goto .tui_act_brk
				when mlive.LIVE_ACT_DEL_BP goto .tui_act_del
				when mlive.LIVE_ACT_RSTEP goto .tui_act_rstep
				when mlive.LIVE_ACT_RCONT goto .tui_act_rcont
				when mlive.LIVE_ACT_MEM goto .tui_act_mem
				else
					jmp .tui_chk_q
			end
		end

	.tui_act_step:
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.step
		jmp .tui_ref
	.tui_act_cont:
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.resume
		jmp .tui_ref
	.tui_act_brk:
		lea rdi, [st.g_target]
		mov esi, kapi.BP_SW
		mov rdx, r15
		lea rcx, [rsp + 48]
		call disp.break_set
		jmp .tui_ref
	.tui_act_del:
		lea rdi, [st.g_target]
		mov rsi, r15
		call disp.break_clear
		jmp .tui_ref
	.tui_act_rstep:
		cmp dword [st.g_rev_open], 0
		je .tui_ref
		lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
		call rev.step_backward
		jmp .tui_ref
	.tui_act_rcont:
		cmp dword [st.g_rev_open], 0
		je .tui_ref
		lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
		lea rsi, [rsp + 48]
		lea rdx, [rsp + 52]
		call rev.continue_backward
		jmp .tui_ref
	.tui_act_mem:
		lea rdi, [st.g_live_model]
		mov rsi, r15
		call mlive.live_model_refresh_mem
		mov r14d, 1
		jmp .tui_chk_q

	.tui_ref:
		lea rdi, [st.g_live_model]
		call mlive.live_model_refresh
		mov rax, qword [st.g_live_model + mlive.LiveModel.cur_pc]
		mov qword [st.g_tui_app + tui.TuiApp.cursor + mdl.UiCursor.cursor_pc], rax
		mov r14d, 1

	.tui_chk_q:
		cmp dword [st.g_tui_app + tui.TuiApp.quit_flag], 0
		jne .tui_exit
		jmp .tui_parse

	.tui_after_in:
		test r14d, r14d
		jz .tui_lp
		jmp .tui_draw

	.tui_exit:
		lea rdi, [st.g_tui_tlin]
		call tlin.term_linux_leave
		xor eax, eax
	end
	ret

end
