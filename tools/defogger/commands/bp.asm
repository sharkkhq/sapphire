// tools/defogger/commands/bp.asm — Breakpoint, hardware breakpoint, watchpoint, delete, and condition commands
// Regions: rodata, text

import "std/str.hydro" as str
import "defogger/api/types.asm" as kapi
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/trace_actions.asm" as tact
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/common/kscript_bridge.asm" as ksb
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/native.asm" as nat


if_arch x86_64
	contract cmd_break
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10064
		stack_net 0
	end
	contract cmd_hbreak
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10064
		stack_net 0
	end
	contract cmd_watch_impl
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10080
		stack_net 0
	end
	contract cmd_watch
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10088
		stack_net 0
	end
	contract cmd_rwatch
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10088
		stack_net 0
	end
	contract cmd_awatch
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10088
		stack_net 0
	end
	contract cmd_delete
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1920
		stack_net 0
	end
	contract cmd_cond
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2712
		stack_net 0
	end
	contract cmd_tbreak
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10088
		stack_net 0
	end
	contract cmd_thbreak
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10088
		stack_net 0
	end
	contract cmd_tracepoint
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10088
		stack_net 0
	end
	contract cmd_enable
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10048
		stack_net 0
	end
	contract cmd_disable
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 10048
		stack_net 0
	end
	contract cmd_bp
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4096
		stack_net 0
	end
	contract cmd_preset
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end
end

region rodata, align=8
s_cond_ok:     byte "condition set on breakpoint ", 0
s_cond_jit:    byte " (kscript, native jit)\n", 0
s_cond_ksp:    byte " (kscript, ksp1)\n", 0
s_len_eq:      byte " (len ", 0
s_err_watch_slots: byte "error: failed to set watchpoint\n", 0
s_bp_mode_pfx: byte "bp mode: ", 0
s_preset_pfx:  byte "preset: ", 0
s_mode_auto:   byte "auto", 0
s_mode_hw:     byte "hw", 0
s_mode_sw:     byte "sw", 0
s_preset_linux: byte "linux", 0
s_preset_wine: byte "wine", 0
s_err_mode:    byte "error: invalid breakpoint mode (use auto|hw|sw)\n", 0
s_err_preset:  byte "error: invalid preset (use linux|wine)\n", 0
s_bp_actions_ok: byte "actions set on breakpoint ", 0
s_log_pfx:     byte "trace log: ", 0
s_log_stdout:  byte "stdout", 0
s_log_fmt_eq:  byte " fmt=", 0
s_log_text:    byte "text", 0
s_log_tsv:     byte "tsv", 0
s_log_json:    byte "json", 0
s_hw_slots_pfx: byte "hw slots: ", 0
s_hw_slots_suf: byte "/4 used\n", 0
s_bp_st_pfx:   byte "#", 0
s_bp_st_hits:  byte " hits=", 0
s_bp_st_hw:    byte " hw dr", 0
s_bp_st_watch: byte " watch", 0
s_bp_st_sw:    byte " sw", 0
s_bp_st_dis:   byte " disabled", 0
s_bp_st_tp:    byte " tracepoint", 0
s_bp_status_pfx: byte "bindings:\n", 0
c_mode_bp:     byte "mode", 0
c_status_bp:   byte "status", 0
c_actions_bp:  byte "actions", 0
c_log_bp:      byte "log", 0
tbl_wine_sigs: byte 4, 7, 8, 10, 11, 12
s_j_bp_pr:    byte "{\"bp_mode\":", 0
s_j_bp_pre:   byte ",\"exception_preset\":", 0
s_j_bp_hwu:   byte ",\"hw_slots_used\":", 0
s_j_bp_hwf:   byte ",\"hw_slots_free\":", 0
s_j_bp_arr:   byte ",\"bindings\":[", 0
s_j_bp_id:    byte "{\"id\":", 0
s_j_bp_kind:  byte ",\"kind\":", 0
s_j_bp_hits:  byte ",\"hits\":", 0
s_j_bp_slot:  byte ",\"slot\":", 0
s_j_bp_en:    byte ",\"enabled\":", 0
s_j_bp_tp:    byte ",\"tracepoint\":", 0
s_j_end_arr:  byte "]}\n", 0
s_comma1:     byte 44, 0
s_quote:      byte 34, 0
s_rbrace:     byte 125, 0
s_tab:        byte 9, 0
s_h_bp_tsv:   byte "bp_mode\texception_preset\thw_slots_used\thw_slots_free\n", 0
s_kb_sw:      byte "sw", 0
s_kb_hw:      byte "hw", 0
s_kb_watch:   byte "watch", 0
end

region text, align=16
cmd_break:
	frame save rbx, r12, r13, locals(bp_id: u8[16]), align 16
		mov r12, rdi
		mov r13, rsi
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_BREAK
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
		jz .usage
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov rbx, rax
		lea rdi, [st.g_target]
		mov esi, kapi.BP_SW
		mov rdx, rbx
		mov rcx, rsp
		call disp.break_set
		test rax, rax
		js .bp_err
		lea rdi, [cmn.s_bp_set]
		call io.write_cstr
		mov edi, dword [rsp]
		call io.write_dec64
		lea rdi, [cmn.s_at]
		call io.write_cstr
		mov rdi, rbx
		call io.write_hex64
		call io.write_nl
		jmp .ok
	.bp_err:
		lea rdi, [cmn.s_err_bp]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_hbreak:
	frame save rbx, r12, r13, locals(bp_id: u8[16]), align 16
		mov r12, rdi
		mov r13, rsi
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_HBREAK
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
		jz .usage
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov rbx, rax
		lea rdi, [st.g_target]
		mov esi, kapi.BP_HW_EXEC
		mov rdx, rbx
		mov rcx, rsp
		call disp.break_set
		test rax, rax
		js .hbp_err
		lea rdi, [cmn.s_hbp_set]
		call io.write_cstr
		mov edi, dword [rsp]
		call io.write_dec64
		lea rdi, [cmn.s_at]
		call io.write_cstr
		mov rdi, rbx
		call io.write_hex64
		call io.write_nl
		jmp .ok
	.hbp_err:
		lea rdi, [cmn.s_err_hbp]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_watch_impl:
	frame save rbx, r12, r13, r14, locals(buf: u8[16]), align 16
		mov r12, rdi                    // args_ptr
		mov r13, rsi                    // args_end
		mov r14d, edx                   // kapi.BP_HW_WATCH/RWATCH/AWATCH
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_WATCH
		cmp r14d, kapi.BP_HW_WATCH
		je .nat_go
		mov edi, nat.NCMD_RWATCH
		cmp r14d, kapi.BP_HW_RWATCH
		je .nat_go
		mov edi, nat.NCMD_AWATCH
	.nat_go:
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
		jz .usage
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov rbx, rax                    // addr
		// Optional len (default 8)
		mov qword [rsp + 8], 8
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .set_wp
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .usage
		mov qword [rsp + 8], rax
	.set_wp:
		lea rdi, [st.g_target]
		mov esi, r14d
		mov rdx, rbx
		mov rcx, qword [rsp + 8]
		mov r8, rsp
		call disp.watch_set
		test rax, rax
		js .wp_err
		lea rdi, [cmn.s_watch_set]
		call io.write_cstr
		mov edi, dword [rsp]
		call io.write_dec64
		lea rdi, [cmn.s_at]
		call io.write_cstr
		mov rdi, rbx
		call io.write_hex64
		lea rdi, [s_len_eq]
		call io.write_cstr
		mov rdi, qword [rsp + 8]
		call io.write_dec64
		lea rdi, [cmn.s_rparen_nl]
		call io.write_cstr
		jmp .ok
	.wp_err:
		lea rdi, [s_err_watch_slots]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_watch:
	mov edx, kapi.BP_HW_WATCH
	call cmd_watch_impl
	ret

cmd_rwatch:
	mov edx, kapi.BP_HW_RWATCH
	call cmd_watch_impl
	ret

cmd_awatch:
	mov edx, kapi.BP_HW_AWATCH
	call cmd_watch_impl
	ret

cmd_delete:
	frame save rbx, align 16
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .usage
		mov rbx, rax
		lea rdi, [st.g_target]
		mov rsi, rbx
		call disp.break_clear
		test rax, rax
		js .not_found
		lea rdi, [st.g_ks_host]
		mov esi, ebx
		call ksb.clear_bp_cond
		lea rdi, [cmn.s_bp_del]
		call io.write_cstr
		mov rdi, rbx
		call io.write_dec64
		call io.write_nl
		jmp .ok
	.not_found:
		lea rdi, [cmn.s_err_del]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_cond:
	frame save rbx, r12, r13, r14, align 16
		mov r12, rdi                    // args_ptr
		mov r13, rsi                    // args_end

		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r12, rcx                    // after bp_id
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .usage
		mov rbx, rax                    // bp_id

		// Skip leading spaces before kscript expression
	.sk:
		cmp r12, r13
		jae .usage
		cmp byte [r12], ' '
		je .sk_i
		cmp byte [r12], 9
		je .sk_i
		jmp .have_expr
	.sk_i:
		inc r12
		jmp .sk
	.have_expr:
		mov r14, r13
		sub r14, r12                    // expr_len
		test r14, r14
		jz .usage

		call cmn.is_native_target
		mov r8d, eax                    // is_native
		test r8d, r8d
		jz .compile_cond
		// Verify native breakpoint exists
		lea rdi, [st.g_ctx]
		mov rsi, rbx
		call bpt.find_by_id
		test rax, rax
		jz .not_found
		cmp byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
		je .not_found
		mov byte [rax + kapi.BpEntry.cond_kind], kapi.COND_KSCRIPT
		mov r8d, 1

	.compile_cond:
		push r8
		lea rdi, [st.g_ks_host]
		mov esi, ebx
		mov rdx, r12
		mov rcx, r14
		call ksb.set_bp_cond
		pop r14                         // is_native in callee-saved r14
		test rax, rax
		js .comp_err
		lea rdi, [s_cond_ok]
		call io.write_cstr
		mov rdi, rbx
		call io.write_dec64
		test r14d, r14d
		jz .c_ksp
		lea rdi, [s_cond_jit]
		call io.write_cstr
		jmp .ok
	.c_ksp:
		lea rdi, [s_cond_ksp]
		call io.write_cstr
		jmp .ok
	.comp_err:
		push rax
		lea rdi, [cmn.s_ks_err]
		call io.write_cstr
		pop rdi
		neg rdi
		call io.write_dec64
		call io.write_nl
		jmp .ok
	.not_found:
		lea rdi, [cmn.s_err_del]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_tbreak:
	frame save r12, r13, align 16
		mov r12, rdi
		mov r13, rsi
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_TBREAK
		mov rsi, r12
		mov rdx, r13
		xor ecx, ecx
		xor r8d, r8d
		call nat.exec_native_cmd
		jmp .ok
	.remote:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_thbreak:
	frame save r12, r13, align 16
		mov r12, rdi
		mov r13, rsi
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_THBREAK
		mov rsi, r12
		mov rdx, r13
		xor ecx, ecx
		xor r8d, r8d
		call nat.exec_native_cmd
		jmp .ok
	.remote:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_tracepoint:
	frame save r12, r13, align 16
		mov r12, rdi
		mov r13, rsi
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_TRACEPOINT
		mov rsi, r12
		mov rdx, r13
		xor ecx, ecx
		xor r8d, r8d
		call nat.exec_native_cmd
		jmp .ok
	.remote:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_enable:
	frame save r12, r13, align 16
		mov r12, rdi
		mov r13, rsi
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_ENABLE
		mov rsi, r12
		mov rdx, r13
		xor ecx, ecx
		xor r8d, r8d
		call nat.exec_native_cmd
		jmp .ok
	.remote:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_disable:
	frame save r12, r13, align 16
		mov r12, rdi
		mov r13, rsi
		call cmn.is_native_target
		test eax, eax
		jz .remote
		mov edi, nat.NCMD_DISABLE
		mov rsi, r12
		mov rdx, r13
		xor ecx, ecx
		xor r8d, r8d
		call nat.exec_native_cmd
		jmp .ok
	.remote:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_bp:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[32]), align 16
		mov r12, rdi            // args_ptr
		mov r13, rsi            // args_end
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r14, rax
		mov r15, rdx
		mov rbx, rcx            // rest after subcommand
		mov rdi, r14
		mov rsi, r15
		lea rdx, [c_mode_bp]
		call cmn.tok_is
		test rax, rax
		jnz .sub_mode
		mov rdi, r14
		mov rsi, r15
		lea rdx, [c_status_bp]
		call cmn.tok_is
		test rax, rax
		jnz .sub_status
		mov rdi, r14
		mov rsi, r15
		lea rdx, [c_actions_bp]
		call cmn.tok_is
		test rax, rax
		jnz .sub_actions
		mov rdi, r14
		mov rsi, r15
		lea rdx, [c_log_bp]
		call cmn.tok_is
		test rax, rax
		jnz .sub_log
		jmp .usage

	.sub_mode:
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .mode_show
		mov r14, rax
		mov r15, rdx
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_mode_auto]
		call cmn.tok_is
		test rax, rax
		jnz .mode_set_auto
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_mode_hw]
		call cmn.tok_is
		test rax, rax
		jnz .mode_set_hw
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_mode_sw]
		call cmn.tok_is
		test rax, rax
		jnz .mode_set_sw
		lea rdi, [s_err_mode]
		call io.write_cstr
		jmp .ok
	.mode_set_auto:
		mov dword [st.g_bp_mode], kapi.BP_MODE_AUTO
		jmp .mode_show
	.mode_set_hw:
		mov dword [st.g_bp_mode], kapi.BP_MODE_HW
		jmp .mode_show
	.mode_set_sw:
		mov dword [st.g_bp_mode], kapi.BP_MODE_SW
	.mode_show:
		lea rdi, [s_bp_mode_pfx]
		call io.write_cstr
		mov eax, dword [st.g_bp_mode]
		cmp eax, kapi.BP_MODE_HW
		je .ms_hw
		cmp eax, kapi.BP_MODE_SW
		je .ms_sw
		lea rdi, [s_mode_auto]
		jmp .ms_pr
	.ms_hw:
		lea rdi, [s_mode_hw]
		jmp .ms_pr
	.ms_sw:
		lea rdi, [s_mode_sw]
	.ms_pr:
		call io.write_cstr
		call io.write_nl
		jmp .ok

	.sub_status:
		cmp dword [st.g_out_fmt], 1
		je .st_json
		cmp dword [st.g_out_fmt], 2
		je .st_tsv
		lea rdi, [s_bp_mode_pfx]
		call io.write_cstr
		mov eax, dword [st.g_bp_mode]
		cmp eax, kapi.BP_MODE_HW
		je .st_m_hw
		cmp eax, kapi.BP_MODE_SW
		je .st_m_sw
		lea rdi, [s_mode_auto]
		jmp .st_m_pr
	.st_m_hw:
		lea rdi, [s_mode_hw]
		jmp .st_m_pr
	.st_m_sw:
		lea rdi, [s_mode_sw]
	.st_m_pr:
		call io.write_cstr
		call io.write_nl
		lea rdi, [s_preset_pfx]
		call io.write_cstr
		cmp dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
		je .st_p_wine
		lea rdi, [s_preset_linux]
		jmp .st_p_pr
	.st_p_wine:
		lea rdi, [s_preset_wine]
	.st_p_pr:
		call io.write_cstr
		call io.write_nl
		lea rdi, [st.g_ctx]
		call bpt.count_hw_used
		mov qword [rsp + 0], rax
		lea rdi, [s_hw_slots_pfx]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_dec64
		lea rdi, [s_hw_slots_suf]
		call io.write_cstr
		lea rdi, [s_bp_status_pfx]
		call io.write_cstr
		xor ebx, ebx
	.st_lp:
		cmp ebx, kapi.MAX_BREAKPOINTS
		jae .ok
		lea r15, [st.g_bps]
		imul rax, rbx, kapi.BpEntry.SIZE
		add r15, rax
		cmp dword [r15 + kapi.BpEntry.kind], kapi.BP_FREE
		je .st_nx
		lea rdi, [s_bp_st_pfx]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.id]
		call io.write_dec64
		mov eax, dword [r15 + kapi.BpEntry.kind]
		cmp eax, kapi.BP_HW_EXEC
		je .st_k_hw
		cmp eax, kapi.BP_HW_WATCH
		jb .st_k_sw
		lea rdi, [s_bp_st_watch]
		call io.write_cstr
		jmp .st_k_hits
	.st_k_hw:
		lea rdi, [s_bp_st_hw]
		call io.write_cstr
		cmp byte [r15 + kapi.BpEntry.enabled], 0
		je .st_k_hits
		movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
		call io.write_dec64
		jmp .st_k_hits
	.st_k_sw:
		lea rdi, [s_bp_st_sw]
		call io.write_cstr
	.st_k_hits:
		lea rdi, [s_bp_st_hits]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.hits]
		call io.write_dec64
		cmp byte [r15 + kapi.BpEntry.enabled], 0
		jne .st_f_tp
		lea rdi, [s_bp_st_dis]
		call io.write_cstr
	.st_f_tp:
		cmp byte [r15 + kapi.BpEntry.is_tracepoint], 0
		je .st_f_nl
		lea rdi, [s_bp_st_tp]
		call io.write_cstr
	.st_f_nl:
		call io.write_nl
	.st_nx:
		inc ebx
		jmp .st_lp
	.st_json:
		lea rdi, [s_j_bp_pr]
		call io.write_cstr
		mov eax, dword [st.g_bp_mode]
		cmp eax, kapi.BP_MODE_HW
		je .stj_mhw
		cmp eax, kapi.BP_MODE_SW
		je .stj_msw
		lea rbx, [s_mode_auto]
		jmp .stj_mgo
	.stj_mhw:
		lea rbx, [s_mode_hw]
		jmp .stj_mgo
	.stj_msw:
		lea rbx, [s_mode_sw]
	.stj_mgo:
		mov rdi, rbx
		call str.len
		mov rsi, rax
		mov rdi, rbx
		call cmn.json_str
		lea rdi, [s_j_bp_pre]
		call io.write_cstr
		cmp dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
		je .stj_pw
		lea rbx, [s_preset_linux]
		jmp .stj_pgo
	.stj_pw:
		lea rbx, [s_preset_wine]
	.stj_pgo:
		mov rdi, rbx
		call str.len
		mov rsi, rax
		mov rdi, rbx
		call cmn.json_str
		lea rdi, [st.g_ctx]
		call bpt.count_hw_used
		mov qword [rsp + 0], rax
		lea rdi, [s_j_bp_hwu]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_dec64
		lea rdi, [s_j_bp_hwf]
		call io.write_cstr
		mov edi, 4
		sub rdi, qword [rsp + 0]
		call io.write_dec64
		lea rdi, [s_j_bp_arr]
		call io.write_cstr
		mov qword [rsp + 8], 0
		xor r14d, r14d
	.stj_lp:
		mov rbx, qword [rsp + 8]
		cmp rbx, kapi.MAX_BREAKPOINTS
		jae .stj_done
		lea r15, [st.g_bps]
		imul rax, rbx, kapi.BpEntry.SIZE
		add r15, rax
		cmp dword [r15 + kapi.BpEntry.kind], kapi.BP_FREE
		je .stj_nx
		test r14d, r14d
		jz .stj_nc
		lea rdi, [s_comma1]
		call io.write_cstr
	.stj_nc:
		inc r14d
		lea rdi, [s_j_bp_id]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.id]
		call io.write_dec64
		lea rdi, [s_j_bp_kind]
		call io.write_cstr
		mov eax, dword [r15 + kapi.BpEntry.kind]
		cmp eax, kapi.BP_HW_EXEC
		je .stj_khw
		cmp eax, kapi.BP_SW
		je .stj_ksw
		lea rbx, [s_kb_watch]
		jmp .stj_kgo
	.stj_khw:
		lea rbx, [s_kb_hw]
		jmp .stj_kgo
	.stj_ksw:
		lea rbx, [s_kb_sw]
	.stj_kgo:
		mov rdi, rbx
		call str.len
		mov rsi, rax
		mov rdi, rbx
		call cmn.json_str
		lea rdi, [s_j_bp_hits]
		call io.write_cstr
		mov edi, dword [r15 + kapi.BpEntry.hits]
		call io.write_dec64
		lea rdi, [s_j_bp_slot]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
		call io.write_dec64
		lea rdi, [s_j_bp_en]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.enabled]
		call cmn.json_bool_val
		lea rdi, [s_j_bp_tp]
		call io.write_cstr
		movzx edi, byte [r15 + kapi.BpEntry.is_tracepoint]
		call cmn.json_bool_val
		lea rdi, [s_rbrace]
		call io.write_cstr
	.stj_nx:
		inc qword [rsp + 8]
		jmp .stj_lp
	.stj_done:
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .ok
	.st_tsv:
		lea rdi, [s_h_bp_tsv]
		call io.write_cstr
		mov eax, dword [st.g_bp_mode]
		cmp eax, kapi.BP_MODE_HW
		je .stt_mhw
		cmp eax, kapi.BP_MODE_SW
		je .stt_msw
		lea rdi, [s_mode_auto]
		jmp .stt_mgo
	.stt_mhw:
		lea rdi, [s_mode_hw]
		jmp .stt_mgo
	.stt_msw:
		lea rdi, [s_mode_sw]
	.stt_mgo:
		call io.write_cstr
		lea rdi, [s_tab]
		call io.write_cstr
		cmp dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
		je .stt_pw
		lea rdi, [s_preset_linux]
		jmp .stt_pgo
	.stt_pw:
		lea rdi, [s_preset_wine]
	.stt_pgo:
		call io.write_cstr
		lea rdi, [s_tab]
		call io.write_cstr
		lea rdi, [st.g_ctx]
		call bpt.count_hw_used
		mov qword [rsp + 0], rax
		mov rdi, rax
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		mov edi, 4
		sub rdi, qword [rsp + 0]
		call io.write_dec64
		call io.write_nl
		jmp .ok

	.sub_actions:
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov qword [rsp + 8], rcx
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .usage
		mov qword [rsp + 0], rax
		mov rbx, qword [rsp + 8]
		lea rdi, [st.g_ctx]
		mov rsi, rax
		call bpt.find_by_id
		test rax, rax
		jz .err_not_found
		cmp byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
		je .err_not_found
		mov r15, rax
		mov rdi, rbx
		mov rsi, r13
		lea rdx, [r15 + kapi.BpEntry.action_buf]
		mov ecx, 1024
		call cmn.copy_action_text
		cmp rax, -1
		je .usage
		mov word [r15 + kapi.BpEntry.action_len], ax
		lea rdi, [s_bp_actions_ok]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_dec64
		call io.write_nl
		jmp .ok

	.sub_log:
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .log_show
		mov r14, rax
		mov r15, rdx
		mov rbx, rcx
		// fmt-only form ("bp log json")
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_log_text]
		call cmn.tok_is
		test rax, rax
		jnz .log_fmt_text_only
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_log_tsv]
		call cmn.tok_is
		test rax, rax
		jnz .log_fmt_tsv_only
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_log_json]
		call cmn.tok_is
		test rax, rax
		jnz .log_fmt_json_only
		// path + optional fmt
		mov rdi, r14
		mov rsi, r15
		call tact.set_log_path
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .log_show
		mov r14, rax
		mov r15, rdx
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_log_text]
		call cmn.tok_is
		test rax, rax
		jnz .log_fmt_text_only
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_log_tsv]
		call cmn.tok_is
		test rax, rax
		jnz .log_fmt_tsv_only
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_log_json]
		call cmn.tok_is
		test rax, rax
		jnz .log_fmt_json_only
		jmp .usage
	.log_fmt_text_only:
		mov edi, kapi.LOG_FMT_TEXT
		call tact.set_log_fmt
		jmp .log_show
	.log_fmt_tsv_only:
		mov edi, kapi.LOG_FMT_TSV
		call tact.set_log_fmt
		jmp .log_show
	.log_fmt_json_only:
		mov edi, kapi.LOG_FMT_JSON
		call tact.set_log_fmt
	.log_show:
		lea rdi, [s_log_pfx]
		call io.write_cstr
		call tact.get_log_path
		mov r15, rax
		cmp byte [r15], 0
		je .log_show_stdout
		mov rdi, r15
		call io.write_cstr
		jmp .log_show_fmt
	.log_show_stdout:
		lea rdi, [s_log_stdout]
		call io.write_cstr
	.log_show_fmt:
		lea rdi, [s_log_fmt_eq]
		call io.write_cstr
		call tact.get_log_fmt
		cmp eax, kapi.LOG_FMT_JSON
		je .log_sh_json
		cmp eax, kapi.LOG_FMT_TSV
		je .log_sh_tsv
		lea rdi, [s_log_text]
		jmp .log_sh_pr
	.log_sh_json:
		lea rdi, [s_log_json]
		jmp .log_sh_pr
	.log_sh_tsv:
		lea rdi, [s_log_tsv]
	.log_sh_pr:
		call io.write_cstr
		call io.write_nl
		jmp .ok

	.err_not_found:
		lea rdi, [cmn.s_err_del]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_preset:
	frame save rbx, r12, r13, r14, r15, align 16
		mov r12, rdi
		mov r13, rsi
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .show
		mov r14, rax
		mov r15, rdx
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_preset_wine]
		call cmn.tok_is
		test rax, rax
		jnz .set_wine
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_preset_linux]
		call cmn.tok_is
		test rax, rax
		jnz .set_linux
		lea rdi, [s_err_preset]
		call io.write_cstr
		jmp .ok
	.set_wine:
		mov dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
		mov dword [st.g_bp_mode], kapi.BP_MODE_HW
		xor ebx, ebx
	.wine_lp:
		cmp ebx, 6
		jae .show
		lea rax, [tbl_wine_sigs]
		movzx ecx, byte [rax + rbx]
		mov eax, 1
		shl rax, cl
		test qword [st.g_sig_explicit], rax
		jnz .wine_nx
		lea rdx, [st.g_sig_policy]
		mov byte [rdx + rcx], kapi.SIG_POLICY_PASSTHROUGH
	.wine_nx:
		inc ebx
		jmp .wine_lp
	.set_linux:
		mov dword [st.g_exc_preset], kapi.EXC_PRESET_LINUX
		mov dword [st.g_bp_mode], kapi.BP_MODE_AUTO
		xor ecx, ecx
		lea rdx, [st.g_sig_policy]
	.lin_lp:
		cmp ecx, 64
		jae .lin_done
		mov byte [rdx + rcx], 0
		inc ecx
		jmp .lin_lp
	.lin_done:
		mov qword [st.g_sig_explicit], 0
	.show:
		lea rdi, [s_preset_pfx]
		call io.write_cstr
		cmp dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
		je .sh_wine
		lea rdi, [s_preset_linux]
		jmp .sh_p_pr
	.sh_wine:
		lea rdi, [s_preset_wine]
	.sh_p_pr:
		call io.write_cstr
		call io.write_nl
		lea rdi, [s_bp_mode_pfx]
		call io.write_cstr
		mov eax, dword [st.g_bp_mode]
		cmp eax, kapi.BP_MODE_HW
		je .sh_m_hw
		cmp eax, kapi.BP_MODE_SW
		je .sh_m_sw
		lea rdi, [s_mode_auto]
		jmp .sh_m_pr
	.sh_m_hw:
		lea rdi, [s_mode_hw]
		jmp .sh_m_pr
	.sh_m_sw:
		lea rdi, [s_mode_sw]
	.sh_m_pr:
		call io.write_cstr
		call io.write_nl
	.ok:
		xor eax, eax
	end
	ret

end
