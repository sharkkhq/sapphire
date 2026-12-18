// tools/defogger/target/linux/trace_actions.asm — Breakpoint/tracepoint action parser & runtime
// Supports log regs/args/str/bytes/mem/ret, continue/stop, text/tsv/json output.
// Regions: rodata, bss, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "defogger/api/types.asm" as kapi
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/memory.asm" as tmem
import "defogger/core/cli_parse.asm" as clip


ACT_DECIDE_NONE = 0
ACT_DECIDE_STOP = 1
ACT_DECIDE_CONT = 2

OUT_CAP = 8192
REG_COUNT = 36
ARGS_MAX = 32

if_arch x86_64
	contract set_log_fmt
		inputs    rdi
		outputs   none
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract get_log_fmt
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract set_log_path
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 80
		stack_net 0
	end
	contract get_log_path
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract prepare_file
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end
	contract run_actions
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 768
		stack_net 0
	end
	contract _out_reset
		inputs    none
		outputs   none
		clobbers  rax, flags
		stack_max 0
		stack_net 0
	end
	contract _out_putc
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, flags
		stack_max 0
		stack_net 0
	end
	contract _out_span
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8, flags
		stack_max 32
		stack_net 0
	end
	contract _out_puts
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8, flags
		stack_max 32
		stack_net 0
	end
	contract _out_dec
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, flags
		stack_max 88
		stack_net 0
	end
	contract _out_hex
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, flags
		stack_max 128
		stack_net 0
	end
	contract _out_hex_plain
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, flags
		stack_max 104
		stack_net 0
	end
	contract _out_quoted
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 144
		stack_net 0
	end
	contract _begin_field
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, flags
		stack_max 16
		stack_net 0
	end
	contract _field_key
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8, flags
		stack_max 48
		stack_net 0
	end
	contract _emit_hex_field
		inputs    rdi, rsi, rdx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 152
		stack_net 0
	end
	contract _lookup_reg
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end
	contract _reg_value
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, r8, flags
		stack_max 0
		stack_net 0
	end
	contract _load_le
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract _read_target_val
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 72
		stack_net 0
	end
	contract eval_expr
		inputs    rdi, rsi, rdx
		outputs   rax, rdx
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 192
		stack_net 0
	end
	contract _span_eq_cstr
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, r8, flags
		stack_max 0
		stack_net 0
	end
	contract _next_word
		inputs    rdi, rsi
		outputs   rax, rdx, rcx
		clobbers  r8, flags
		stack_max 0
		stack_net 0
	end
	contract _get_arg
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 136
		stack_net 0
	end
	contract _emit_arg_field
		inputs    rdi, rsi, rdx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 184
		stack_net 0
	end
	contract _exec_clause
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 512
		stack_net 0
	end
	contract _is_stdout_name
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, r8, flags
		stack_max 0
		stack_net 0
	end
end

region bss, nobits, align=16
if_arch x86_64
	g_out_len:        reserve u64, align=8
	g_field_any:      reserve u32, align=4
	g_out_fmt:        reserve u32, align=4
	g_out_fd:         reserve i32, align=4
	g_decision:       reserve u32, align=4
	g_log_fmt_cfg:    reserve u32, align=4
	g_tmp_key:        reserve u8[32], align=8
	g_act_ctx:        reserve u64, align=8
	g_act_entry:      reserve u64, align=8
	g_act_tid:        reserve u64, align=8
	g_act_regs:       reserve u64, align=8
	g_log_path_cfg:   reserve u8[256], align=16
	g_out_buf:        reserve u8[OUT_CAP], align=16
	g_mem_buf:        reserve u8[1024], align=16
end
end

region rodata, align=8
if_arch x86_64
	s_r_rax:    byte "rax", 0
	s_r_rbx:    byte "rbx", 0
	s_r_rcx:    byte "rcx", 0
	s_r_rdx:    byte "rdx", 0
	s_r_rsi:    byte "rsi", 0
	s_r_rdi:    byte "rdi", 0
	s_r_rbp:    byte "rbp", 0
	s_r_rsp:    byte "rsp", 0
	s_r_r8:     byte "r8", 0
	s_r_r9:     byte "r9", 0
	s_r_r10:    byte "r10", 0
	s_r_r11:    byte "r11", 0
	s_r_r12:    byte "r12", 0
	s_r_r13:    byte "r13", 0
	s_r_r14:    byte "r14", 0
	s_r_r15:    byte "r15", 0
	s_r_rip:    byte "rip", 0
	s_r_rflags: byte "rflags", 0
	s_r_eax:    byte "eax", 0
	s_r_ebx:    byte "ebx", 0
	s_r_ecx:    byte "ecx", 0
	s_r_edx:    byte "edx", 0
	s_r_esi:    byte "esi", 0
	s_r_edi:    byte "edi", 0
	s_r_ebp:    byte "ebp", 0
	s_r_esp:    byte "esp", 0
	s_r_eip:    byte "eip", 0
	s_r_eflags: byte "eflags", 0
	s_r_r8d:    byte "r8d", 0
	s_r_r9d:    byte "r9d", 0
	s_r_r10d:   byte "r10d", 0
	s_r_r11d:   byte "r11d", 0
	s_r_r12d:   byte "r12d", 0
	s_r_r13d:   byte "r13d", 0
	s_r_r14d:   byte "r14d", 0
	s_r_r15d:   byte "r15d", 0

	s_s_stdout:      byte "stdout", 0
	s_s_dash:        byte "-", 0
	s_k_tp_id:       byte "tp_id", 0
	s_k_hit:         byte "hit", 0
	s_k_tid:         byte "tid", 0
	s_k_pc:          byte "pc", 0
	s_k_kind:        byte "kind", 0
	s_k_old:         byte "old", 0
	s_k_new:         byte "new", 0
	s_k_args:        byte "args", 0
	s_k_arg:         byte "arg", 0
	s_k_str:         byte "str", 0
	s_k_bytes:       byte "bytes", 0
	s_k_mem:         byte "mem", 0
	s_k_mem_type:    byte "mem_type", 0
	s_k_ret:         byte "ret", 0
	s_v_tracepoint:  byte "tracepoint", 0
	s_v_breakpoint:  byte "breakpoint", 0
	s_v_watchpoint:  byte "watchpoint", 0
	s_v_continue:    byte "continue", 0
	s_v_stop:        byte "stop", 0
	s_v_log:         byte "log", 0
	s_v_regs:        byte "regs", 0
	s_v_args:        byte "args", 0
	s_v_str:         byte "str", 0
	s_v_bytes:       byte "bytes", 0
	s_v_mem:         byte "mem", 0
	s_v_ret:         byte "ret", 0
	s_v_u8:          byte "u8", 0
	s_v_u16:         byte "u16", 0
	s_v_u32:         byte "u32", 0
	s_v_u64:         byte "u64", 0
	s_unread:        byte "<unreadable>", 0

	align 8
	tbl_reg_names:
		qword s_r_rax, s_r_rbx, s_r_rcx, s_r_rdx, s_r_rsi, s_r_rdi, s_r_rbp, s_r_rsp
		qword s_r_r8, s_r_r9, s_r_r10, s_r_r11, s_r_r12, s_r_r13, s_r_r14, s_r_r15
		qword s_r_rip, s_r_rflags
		qword s_r_eax, s_r_ebx, s_r_ecx, s_r_edx, s_r_esi, s_r_edi, s_r_ebp, s_r_esp
		qword s_r_eip, s_r_eflags
		qword s_r_r8d, s_r_r9d, s_r_r10d, s_r_r11d, s_r_r12d, s_r_r13d, s_r_r14d, s_r_r15d
	tbl_reg_offs:
		word pt.UserRegsX64.rax, pt.UserRegsX64.rbx, pt.UserRegsX64.rcx, pt.UserRegsX64.rdx
		word pt.UserRegsX64.rsi, pt.UserRegsX64.rdi, pt.UserRegsX64.rbp, pt.UserRegsX64.rsp
		word pt.UserRegsX64.r8, pt.UserRegsX64.r9, pt.UserRegsX64.r10, pt.UserRegsX64.r11
		word pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14, pt.UserRegsX64.r15
		word pt.UserRegsX64.rip, pt.UserRegsX64.eflags
		word pt.UserRegsX64.rax, pt.UserRegsX64.rbx, pt.UserRegsX64.rcx, pt.UserRegsX64.rdx
		word pt.UserRegsX64.rsi, pt.UserRegsX64.rdi, pt.UserRegsX64.rbp, pt.UserRegsX64.rsp
		word pt.UserRegsX64.rip, pt.UserRegsX64.eflags
		word pt.UserRegsX64.r8, pt.UserRegsX64.r9, pt.UserRegsX64.r10, pt.UserRegsX64.r11
		word pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14, pt.UserRegsX64.r15
	tbl_reg_is32:
		byte 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0, 0,0
		byte 1,1,1,1,1,1,1,1, 1,1
		byte 1,1,1,1,1,1,1,1
	tbl_sysv_offs_args:
		word pt.UserRegsX64.rdi, pt.UserRegsX64.rsi, pt.UserRegsX64.rdx
		word pt.UserRegsX64.rcx, pt.UserRegsX64.r8, pt.UserRegsX64.r9
	tbl_win64_offs_args:
		word pt.UserRegsX64.rcx, pt.UserRegsX64.rdx, pt.UserRegsX64.r8, pt.UserRegsX64.r9
end
end

region text, align=16
if_arch x86_64
	set_log_fmt:
		mov dword [g_log_fmt_cfg], edi
		ret

	get_log_fmt:
		mov eax, dword [g_log_fmt_cfg]
		ret

	set_log_path:
		push rbx
		push r12
		mov r12, rdi
		mov rbx, rsi
		test rbx, rbx
		jz .clear
		// stdout sentinel?
		mov rdi, r12
		mov rsi, rbx
		lea rdx, [s_s_stdout]
		call _span_eq_cstr
		test eax, eax
		jnz .clear
		mov rdi, r12
		mov rsi, rbx
		lea rdx, [s_s_dash]
		call _span_eq_cstr
		test eax, eax
		jnz .clear
		cmp rbx, 255
		jbe .len_ok
		mov ebx, 255
	.len_ok:
		lea rdi, [g_log_path_cfg]
		mov rsi, r12
		mov rdx, rbx
		xor ecx, ecx
	.cp:
		cmp rcx, rdx
		jae .cp_done
		mov al, byte [rsi + rcx]
		mov byte [rdi + rcx], al
		inc rcx
		jmp .cp
	.cp_done:
		mov byte [rdi + rcx], 0
		lea rdi, [g_log_path_cfg]
		call prepare_file
		mov eax, 1
		jmp .out
	.clear:
		mov byte [g_log_path_cfg], 0
		mov eax, 1
	.out:
		pop r12
		pop rbx
		ret

	get_log_path:
		lea rax, [g_log_path_cfg]
		ret

	prepare_file:
		push rbx
		mov rbx, rdi
		mov rdi, sys.AT_FDCWD
		mov rsi, rbx
		mov edx, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC | sys.O_CLOEXEC
		mov ecx, 0x1a4
		call linux.openat
		test rax, rax
		js .fail
		mov rdi, rax
		call linux.close
		mov eax, 1
		pop rbx
		ret
	.fail:
		xor eax, eax
		pop rbx
		ret

	_is_stdout_name:
		lea r8, [s_s_stdout]
		xor ecx, ecx
	.lp1:
		movzx eax, byte [rdi + rcx]
		movzx edx, byte [r8 + rcx]
		cmp al, dl
		jne .chk_dash
		inc rcx
		test dl, dl
		jz .yes
		jmp .lp1
	.chk_dash:
		cmp byte [rdi], '-'
		jne .no
		cmp byte [rdi + 1], 0
		jne .no
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

	_out_reset:
		mov qword [g_out_len], 0
		ret

	_out_putc:
		mov rax, qword [g_out_len]
		cmp rax, OUT_CAP
		jae .full
		lea rcx, [g_out_buf]
		mov byte [rcx + rax], dil
		inc rax
		mov qword [g_out_len], rax
	.full:
		ret

	_out_span:
		push rbx
		push r12
		push r13
		mov rbx, rdi
		mov r12, rsi
		xor r13d, r13d
	.lp:
		cmp r13, r12
		jae .done
		movzx edi, byte [rbx + r13]
		call _out_putc
		inc r13
		jmp .lp
	.done:
		pop r13
		pop r12
		pop rbx
		ret

	_out_puts:
		push rbx
		push r12
		mov rbx, rdi
		xor r12d, r12d
	.lp:
		movzx edi, byte [rbx + r12]
		test dil, dil
		jz .done
		call _out_putc
		inc r12
		jmp .lp
	.done:
		pop r12
		pop rbx
		ret

	_out_dec:
		sub rsp, 48
		mov rax, rdi
		lea r8, [rsp + 48]
		xor ecx, ecx
		test rax, rax
		jnz .lp
		dec r8
		mov byte [r8], '0'
		inc ecx
		jmp .emit
	.lp:
		xor edx, edx
		mov r9d, 10
		div r9
		add dl, '0'
		dec r8
		mov byte [r8], dl
		inc ecx
		test rax, rax
		jnz .lp
	.emit:
		mov rdi, r8
		mov rsi, rcx
		call _out_span
		add rsp, 48
		ret

	_out_hex_plain:
		sub rsp, 64
		mov rax, rdi
		mov r8, rsi
		lea r9, [rsp + 32]
		mov rcx, r8
	.lp:
		test rcx, rcx
		jz .emit
		dec rcx
		mov rdx, rax
		and edx, 0xf
		cmp edx, 10
		jb .dig
		add edx, 'a' - 10
		jmp .st
	.dig:
		add edx, '0'
	.st:
		mov byte [r9 + rcx], dl
		shr rax, 4
		jmp .lp
	.emit:
		mov rdi, r9
		mov rsi, r8
		call _out_span
		add rsp, 64
		ret

		// _out_hex(value=rdi, width=rsi) -> "0x" + lowercase hex digits
	_out_hex:
		push rbx
		push r12
		mov rbx, rdi
		mov r12, rsi
		mov edi, '0'
		call _out_putc
		mov edi, 'x'
		call _out_putc
		mov rdi, rbx
		mov rsi, r12
		call _out_hex_plain
		pop r12
		pop rbx
		ret

		// _out_quoted(ptr=rdi, len=rsi) -> writes "..." with JSON-safe escaping
	_out_quoted:
		push rbx
		push r12
		push r13
		push r14
		mov rbx, rdi
		mov r12, rsi
		xor r13d, r13d
		mov edi, '"'
		call _out_putc
	.lp:
		cmp r13, r12
		jae .close
		movzx r14d, byte [rbx + r13]
		cmp r14b, '"'
		je .esc_quote
		cmp r14b, '\\'
		je .esc_bslash
		cmp r14b, 10
		je .esc_nl
		cmp r14b, 13
		je .esc_cr
		cmp r14b, 9
		je .esc_tab
		cmp r14b, 0x20
		jb .esc_hex
		cmp r14b, 0x7f
		jae .esc_hex
		mov edi, r14d
		call _out_putc
		jmp .nx
	.esc_quote:
		mov edi, '\\'
		call _out_putc
		mov edi, '"'
		call _out_putc
		jmp .nx
	.esc_bslash:
		mov edi, '\\'
		call _out_putc
		mov edi, '\\'
		call _out_putc
		jmp .nx
	.esc_nl:
		mov edi, '\\'
		call _out_putc
		mov edi, 'n'
		call _out_putc
		jmp .nx
	.esc_cr:
		mov edi, '\\'
		call _out_putc
		mov edi, 'r'
		call _out_putc
		jmp .nx
	.esc_tab:
		mov edi, '\\'
		call _out_putc
		mov edi, 't'
		call _out_putc
		jmp .nx
	.esc_hex:
		mov edi, '\\'
		call _out_putc
		mov edi, 'u'
		call _out_putc
		mov edi, '0'
		call _out_putc
		mov edi, '0'
		call _out_putc
		mov rdi, r14
		mov esi, 2
		call _out_hex_plain
	.nx:
		inc r13
		jmp .lp
	.close:
		mov edi, '"'
		call _out_putc
		pop r14
		pop r13
		pop r12
		pop rbx
		ret

	_begin_field:
		cmp dword [g_field_any], 0
		je .first
		mov eax, dword [g_out_fmt]
		cmp eax, kapi.LOG_FMT_JSON
		je .sep_comma
		cmp eax, kapi.LOG_FMT_TSV
		je .sep_tab
		mov edi, ' '
		call _out_putc
		jmp .mk
	.sep_comma:
		mov edi, ','
		call _out_putc
		jmp .mk
	.sep_tab:
		mov edi, 9
		call _out_putc
	.mk:
	.first:
		mov dword [g_field_any], 1
		ret

	_field_key:
		push rbx
		mov rbx, rdi
		call _begin_field
		cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
		jne .plain
		mov edi, '"'
		call _out_putc
		mov rdi, rbx
		call _out_puts
		mov edi, '"'
		call _out_putc
		mov edi, ':'
		call _out_putc
		pop rbx
		ret
	.plain:
		mov rdi, rbx
		call _out_puts
		mov edi, '='
		call _out_putc
		pop rbx
		ret

	_emit_hex_field:
		// rdi=key cstr, rsi=value, rdx=width
		push rbx
		push r12
		mov rbx, rsi
		mov r12, rdx
		call _field_key
		cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
		jne .plain
		mov edi, '"'
		call _out_putc
		mov rdi, rbx
		mov rsi, r12
		call _out_hex
		mov edi, '"'
		call _out_putc
		pop r12
		pop rbx
		ret
	.plain:
		mov rdi, rbx
		mov rsi, r12
		call _out_hex
		pop r12
		pop rbx
		ret

	_span_eq_cstr:
		// rdi=ptr, rsi=len, rdx=cstr -> rax 1/0
		xor ecx, ecx
	.lp:
		cmp rcx, rsi
		jae .end
		movzx r8d, byte [rdx + rcx]
		test r8b, r8b
		jz .no
		cmp byte [rdi + rcx], r8b
		jne .no
		inc rcx
		jmp .lp
	.end:
		cmp byte [rdx + rcx], 0
		jne .no
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

	_next_word:
		mov rcx, rdi
	.sk:
		cmp rcx, rsi
		jae .empty
		movzx r8d, byte [rcx]
		cmp r8b, ' '
		je .sk_i
		cmp r8b, 9
		je .sk_i
		cmp r8b, 10
		je .sk_i
		cmp r8b, 13
		je .sk_i
		jmp .start
	.sk_i:
		inc rcx
		jmp .sk
	.start:
		mov rax, rcx
	.scan:
		cmp rcx, rsi
		jae .done
		movzx r8d, byte [rcx]
		cmp r8b, ' '
		je .done
		cmp r8b, 9
		je .done
		cmp r8b, 10
		je .done
		cmp r8b, 13
		je .done
		inc rcx
		jmp .scan
	.done:
		mov rdx, rcx
		sub rdx, rax
		ret
	.empty:
		xor eax, eax
		xor edx, edx
		ret

	_lookup_reg:
		push rbx
		push r12
		push r13
		push r14
		push r15
		mov r12, rdi            // span ptr
		mov r13, rsi            // span len
		xor r14d, r14d          // idx
	.lp:
		cmp r14d, REG_COUNT
		jae .none
		lea rax, [tbl_reg_names]
		mov r15, qword [rax + r14 * 8]
		// compare cstr against span case-insensitively
		xor ecx, ecx
	.chk:
		cmp rcx, r13
		jae .end
		movzx eax, byte [r15 + rcx]
		test al, al
		jz .nx
		movzx edx, byte [r12 + rcx]
		cmp al, 'A'
		jb .al_low
		cmp al, 'Z'
		ja .al_low
		add al, 32
	.al_low:
		cmp dl, 'A'
		jb .dl_low
		cmp dl, 'Z'
		ja .dl_low
		add dl, 32
	.dl_low:
		cmp al, dl
		jne .nx
		inc rcx
		jmp .chk
	.end:
		cmp byte [r15 + rcx], 0
		jne .nx
		mov eax, r14d
		jmp .out
	.nx:
		inc r14d
		jmp .lp
	.none:
		mov rax, -1
	.out:
		pop r15
		pop r14
		pop r13
		pop r12
		pop rbx
		ret

	_reg_value:
		lea rcx, [tbl_reg_offs]
		movzx eax, word [rcx + rdi * 2]
		mov rax, qword [rsi + rax]
		lea rcx, [tbl_reg_is32]
		cmp byte [rcx + rdi], 0
		je .done
		mov eax, eax
	.done:
		ret

	_load_le:
		// ptr=rdi, len=rsi -> rax
		xor eax, eax
		xor r8d, r8d
	.lp:
		cmp r8, rsi
		jae .done
		movzx r9d, byte [rdi + r8]
		mov ecx, r8d
		shl ecx, 3
		shl r9, cl
		or rax, r9
		inc r8
		jmp .lp
	.done:
		ret

	_read_target_val:
		// addr=rdi, size=rsi -> (rax=val, rdx=ok)
		push rbx
		push r12
		mov rbx, rdi
		mov r12, rsi
		mov rax, qword [g_act_ctx]
		test rax, rax
		jz .fail
		mov edi, dword [rax + kapi.TargetCtx.pid]
		mov rsi, rbx
		lea rdx, [g_mem_buf]
		mov rcx, r12
		call tmem.read_mem
		cmp rax, r12
		jb .fail
		lea rdi, [g_mem_buf]
		mov rsi, r12
		call _load_le
		mov edx, 1
		pop r12
		pop rbx
		ret
	.fail:
		xor eax, eax
		xor edx, edx
		pop r12
		pop rbx
		ret

	eval_expr:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[64]), align 16
			mov r12, rdi            // ptr
			mov r13, rsi            // len
			mov r14, rdx            // regs
			test r13, r13
			jz .fail
			cmp r13, 3
			jb .try_num
			cmp byte [r12], '['
			jne .try_num
			cmp byte [r12 + r13 - 1], ']'
			jne .try_num
			// inner span [ptr+1, len-2]
			lea rbx, [r12 + 1]
			lea r15, [r13 - 2]
			// find reg name end: '+' '-' ']'
			xor ecx, ecx
		.find_re:
			cmp rcx, r15
			jae .re_end
			movzx eax, byte [rbx + rcx]
			cmp al, '+'
			je .re_end
			cmp al, '-'
			je .re_end
		.re_next:
			inc rcx
			jmp .find_re
		.re_end:
			test rcx, rcx
			jz .fail
			mov qword [rsp + 0], rcx // reg name len
			mov rdi, rbx
			mov rsi, rcx
			call _lookup_reg
			cmp rax, -1
			je .fail
			mov rdi, rax
			mov rsi, r14
			call _reg_value
			mov qword [rsp + 8], rax // base
			mov rcx, qword [rsp + 0]
			cmp rcx, r15
			jae .deref
			movzx eax, byte [rbx + rcx]
			mov qword [rsp + 16], rax // sign char
			inc rcx
			mov qword [rsp + 0], rcx // off start
			test rcx, rcx
			// parse offset digits until end of inner
			lea r8, [rbx + rcx]
			mov r9, r15
			sub r9, rcx
			test r9, r9
			jz .fail
			// parse with clip.parse_u64
			mov rdi, r8
			mov rsi, r9
			call clip.parse_u64
			test rdx, rdx
			jz .fail
			mov rcx, qword [rsp + 8]
			mov r8, qword [rsp + 16]
			cmp r8, '-'
			je .sub_off
			add rcx, rax
			jmp .have_addr
		.sub_off:
			sub rcx, rax
		.have_addr:
			mov qword [rsp + 8], rcx
		.deref:
			// pointer width 4 if compat32 target, else 8
			mov rax, qword [g_act_ctx]
			mov r15d, 8
			test rax, rax
			jz .do_deref
			cmp dword [rax + kapi.TargetCtx.compat32], 0
			je .do_deref
			mov r15d, 4
		.do_deref:
			mov rdi, qword [rsp + 8]
			mov rsi, r15
			call _read_target_val
			test rdx, rdx
			jz .fail
			mov edx, 1
			jmp .out
		.try_num:
			mov rdi, r12
			mov rsi, r13
			call clip.parse_u64
			test rdx, rdx
			jz .try_reg
			mov edx, 1
			jmp .out
		.try_reg:
			mov rdi, r12
			mov rsi, r13
			call _lookup_reg
			cmp rax, -1
			je .fail
			mov rdi, rax
			mov rsi, r14
			call _reg_value
			mov edx, 1
			jmp .out
		.fail:
			xor eax, eax
			xor edx, edx
		.out:
		end
		ret

	_get_arg:
		frame save rbx, r12, r13, locals(buf: u8[32]), align 16
			// abi=rdi (u32), idx=rsi, regs=rdx -> rax=value
			mov ebx, edi
			mov r12, rsi
			mov r13, rdx
			mov eax, ebx
			test eax, eax
			je .abi_sysv
			cmp eax, kapi.ABI_WIN64
			je .abi_win64
			cmp eax, kapi.ABI_THISCALL
			je .abi_this
			cmp eax, kapi.ABI_FASTCALL
			je .abi_fast
			// CDECL/STDCALL
			mov rsi, r12
			shl rsi, 2
			add rsi, 4
			add rsi, qword [r13 + pt.UserRegsX64.rsp]
			mov rdi, rsi
			mov esi, 4
			call _read_target_val
			jmp .out
		.abi_sysv:
			cmp r12, 6
			jae .sysv_stack
			lea rax, [tbl_sysv_offs_args]
			movzx ebx, word [rax + r12 * 2]
			mov rax, qword [r13 + rbx]
			jmp .out
		.sysv_stack:
			lea rsi, [r12 - 6]
			shl rsi, 3
			add rsi, 8
			add rsi, qword [r13 + pt.UserRegsX64.rsp]
			mov rdi, rsi
			mov esi, 8
			call _read_target_val
			jmp .out
		.abi_win64:
			cmp r12, 4
			jae .win_stack
			lea rax, [tbl_win64_offs_args]
			movzx ebx, word [rax + r12 * 2]
			mov rax, qword [r13 + rbx]
			jmp .out
		.win_stack:
			lea rsi, [r12 - 4]
			shl rsi, 3
			add rsi, 40
			add rsi, qword [r13 + pt.UserRegsX64.rsp]
			mov rdi, rsi
			mov esi, 8
			call _read_target_val
			jmp .out
		.abi_this:
			test r12, r12
			jnz .this_stack
			mov rax, qword [r13 + pt.UserRegsX64.rcx]
			mov eax, eax
			jmp .out
		.this_stack:
			mov rsi, r12
			dec rsi
			shl rsi, 2
			add rsi, 4
			add rsi, qword [r13 + pt.UserRegsX64.rsp]
			mov rdi, rsi
			mov esi, 4
			call _read_target_val
			jmp .out
		.abi_fast:
			test r12, r12
			jz .fast0
			cmp r12, 1
			jne .fast_stack
			mov rax, qword [r13 + pt.UserRegsX64.rdx]
			mov eax, eax
			jmp .out
		.fast0:
			mov rax, qword [r13 + pt.UserRegsX64.rcx]
			mov eax, eax
			jmp .out
		.fast_stack:
			lea rsi, [r12 - 2]
			shl rsi, 2
			add rsi, 4
			add rsi, qword [r13 + pt.UserRegsX64.rsp]
			mov rdi, rsi
			mov esi, 4
			call _read_target_val
		.out:
		end
		ret

	_emit_arg_field:
		// idx=rdi, val=rsi, width=rdx
		push rbx
		push r12
		push r13
		mov rbx, rsi
		mov r12, rdx
		lea r8, [g_tmp_key]
		mov byte [r8], 'a'
		mov byte [r8 + 1], 'r'
		mov byte [r8 + 2], 'g'
		lea r9, [r8 + 3]
		mov rax, rdi
		sub rsp, 32
		lea r10, [rsp + 32]
		xor ecx, ecx
		test rax, rax
		jnz .lp
		dec r10
		mov byte [r10], '0'
		inc ecx
		jmp .cp
	.lp:
		xor edx, edx
		mov r11d, 10
		div r11
		add dl, '0'
		dec r10
		mov byte [r10], dl
		inc ecx
		test rax, rax
		jnz .lp
	.cp:
		xor edx, edx
	.cp_lp:
		cmp rdx, rcx
		jae .done_cp
		mov al, byte [r10 + rdx]
		mov byte [r9 + rdx], al
		inc rdx
		jmp .cp_lp
	.done_cp:
		mov byte [r9 + rdx], 0
		add rsp, 32
		lea rdi, [g_tmp_key]
		mov rsi, rbx
		mov rdx, r12
		call _emit_hex_field
		pop r13
		pop r12
		pop rbx
		ret

	_exec_clause:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[160]), align 16
			// [rsp+0..127]=scratch, [rsp+128]=decision? use globals
			mov r12, rdi            // ptr
			mov r13, rsi            // len
			// trim leading spaces/tabs/newlines
		.trim_l:
			test r13, r13
			je .done
			movzx eax, byte [r12]
			cmp al, ' '
			je .tl_i
			cmp al, 9
			je .tl_i
			cmp al, 10
			je .tl_i
			cmp al, 13
			je .tl_i
			jmp .trim_r
		.tl_i:
			inc r12
			dec r13
			jmp .trim_l
		.trim_r:
			test r13, r13
			je .done
			movzx eax, byte [r12 + r13 - 1]
			cmp al, ' '
			je .tr_i
			cmp al, 9
			je .tr_i
			cmp al, 10
			je .tr_i
			cmp al, 13
			je .tr_i
			jmp .parse
		.tr_i:
			dec r13
			jmp .trim_r
		.parse:
			// first word
			mov rdi, r12
			lea rsi, [r12 + r13]
			call _next_word
			mov r14, rax            // word ptr
			mov r15, rdx            // word len
			mov rbx, rcx            // next
			test r15, r15
			jz .done
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_continue]
			call _span_eq_cstr
			test eax, eax
			jnz .act_continue
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_stop]
			call _span_eq_cstr
			test eax, eax
			jnz .act_stop
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_log]
			call _span_eq_cstr
			test eax, eax
			jz .done
			// second word: regs/args/str/bytes/mem/ret
			lea rcx, [r12 + r13]
			mov rdi, rbx
			mov rsi, rcx
			call _next_word
			mov r14, rax
			mov r15, rdx
			mov rbx, rcx
			test r15, r15
			jz .done
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_regs]
			call _span_eq_cstr
			test eax, eax
			jnz .log_regs
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_args]
			call _span_eq_cstr
			test eax, eax
			jnz .log_args
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_str]
			call _span_eq_cstr
			test eax, eax
			jnz .log_str
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_bytes]
			call _span_eq_cstr
			test eax, eax
			jnz .log_bytes
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_mem]
			call _span_eq_cstr
			test eax, eax
			jnz .log_mem
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_v_ret]
			call _span_eq_cstr
			test eax, eax
			jnz .log_ret
			jmp .done

		.act_continue:
			mov dword [g_decision], ACT_DECIDE_CONT
			jmp .done
		.act_stop:
			mov dword [g_decision], ACT_DECIDE_STOP
			jmp .done

		.log_regs:
			// if remainder empty -> all regs
			lea rcx, [r12 + r13]
			mov qword [rsp + 0], rcx // clause end
			mov rdi, rbx
			mov rsi, rcx
			call _next_word
			test rdx, rdx
			jnz .regs_subset
			// all regs
			mov rax, qword [g_act_regs]
			mov r15d, 18
			xor r14d, r14d
			cmp qword [rax + pt.UserRegsX64.cs], 0x23
			jne .all_loop
			mov r15d, 10
			mov r14d, 18
		.all_loop:
			test r15d, r15d
			jz .done
			lea rax, [tbl_reg_names]
			mov rax, qword [rax + r14 * 8]
			mov qword [rsp + 8], rax // key
			mov rdi, r14
			mov rsi, qword [g_act_regs]
			call _reg_value
			mov rsi, rax
			mov rdi, qword [rsp + 8]
			mov edx, 16
			lea rax, [tbl_reg_is32]
			cmp byte [rax + r14], 0
			je .all_w
			mov edx, 8
		.all_w:
			call _emit_hex_field
			inc r14d
			dec r15d
			jmp .all_loop

		.regs_subset:
			// parse comma/space separated names in rbx .. [rsp+0]
			mov r12, rbx
			mov r13, qword [rsp + 0]
		.rs_skip:
			cmp r12, r13
			jae .done
			movzx eax, byte [r12]
			cmp al, ' '
			je .rs_sk_i
			cmp al, 9
			je .rs_sk_i
			cmp al, ','
			je .rs_sk_i
			jmp .rs_tok
		.rs_sk_i:
			inc r12
			jmp .rs_skip
		.rs_tok:
			mov r14, r12
		.rs_scan:
			cmp r12, r13
			jae .rs_end
			movzx eax, byte [r12]
			cmp al, ' '
			je .rs_end
			cmp al, 9
			je .rs_end
			cmp al, ','
			je .rs_end
			inc r12
			jmp .rs_scan
		.rs_end:
			mov rdi, r14
			mov rsi, r12
			sub rsi, r14
			call _lookup_reg
			cmp rax, -1
			je .rs_skip
			mov r14, rax            // reg idx
			lea rax, [tbl_reg_names]
			mov rax, qword [rax + r14 * 8]
			mov qword [rsp + 8], rax
			mov rdi, r14
			mov rsi, qword [g_act_regs]
			call _reg_value
			mov rsi, rax
			mov rdi, qword [rsp + 8]
			mov edx, 16
			lea rax, [tbl_reg_is32]
			cmp byte [rax + r14], 0
			je .rs_w
			mov edx, 8
		.rs_w:
			call _emit_hex_field
			jmp .rs_skip

		.log_args:
			// optional N
			lea rsi, [r12 + r13]
			mov rdi, rbx
			call _next_word
			mov qword [rsp + 0], 4
			test rdx, rdx
			jz .args_have
			mov rdi, rax
			mov rsi, rdx
			call clip.parse_u64
			test rdx, rdx
			jz .args_have
			cmp rax, ARGS_MAX
			jbe .args_n_ok
			mov eax, ARGS_MAX
		.args_n_ok:
			mov qword [rsp + 0], rax
		.args_have:
			// determine width and is32
			mov rax, qword [g_act_ctx]
			xor ebx, ebx
			test rax, rax
			jz .args_abi_ok
			mov ebx, dword [rax + kapi.TargetCtx.abi_mode]
		.args_abi_ok:
			mov r12d, 16            // width
			mov rax, qword [g_act_regs]
			cmp qword [rax + pt.UserRegsX64.cs], 0x23
			je .args_w32
			cmp ebx, kapi.ABI_CDECL
			jb .args_w_ok
			cmp ebx, kapi.ABI_FASTCALL
			ja .args_w_ok
		.args_w32:
			mov r12d, 8
		.args_w_ok:
			// JSON array wrapper
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			jne .args_fields
			lea rdi, [s_k_args]
			call _field_key
			mov edi, '['
			call _out_putc
			xor r13d, r13d          // i
		.args_jarr:
			cmp r13, qword [rsp + 0]
			jae .args_jarr_end
			test r13, r13
			jz .args_jsep_ok
			mov edi, ','
			call _out_putc
		.args_jsep_ok:
			mov rdi, rbx
			mov rsi, r13
			mov rdx, qword [g_act_regs]
			call _get_arg
			mov qword [rsp + 8], rax
			mov edi, '"'
			call _out_putc
			mov rdi, qword [rsp + 8]
			mov rsi, r12
			call _out_hex
			mov edi, '"'
			call _out_putc
			inc r13
			jmp .args_jarr
		.args_jarr_end:
			mov edi, ']'
			call _out_putc
		.args_fields:
			xor r13d, r13d
		.args_lp:
			cmp r13, qword [rsp + 0]
			jae .done
			mov rdi, rbx
			mov rsi, r13
			mov rdx, qword [g_act_regs]
			call _get_arg
			mov qword [rsp + 8], rax
			mov rdi, r13
			mov rsi, qword [rsp + 8]
			mov rdx, r12
			call _emit_arg_field
			inc r13
			jmp .args_lp

		.log_str:
			// expr word
			lea rsi, [r12 + r13]
			mov rdi, rbx
			call _next_word
			test rdx, rdx
			jz .done
			mov qword [rsp + 16], rax   // expr ptr
			mov qword [rsp + 24], rdx   // expr len
			mov qword [rsp + 32], rcx   // next after expr
			// optional max
			mov qword [rsp + 40], 128
			lea rsi, [r12 + r13]
			mov rdi, qword [rsp + 32]
			call _next_word
			test rdx, rdx
			jz .str_go
			mov rdi, rax
			mov rsi, rdx
			call clip.parse_u64
			test rdx, rdx
			jz .str_go
			test rax, rax
			jz .str_go
			cmp rax, 512
			jbe .str_m_ok
			mov eax, 512
		.str_m_ok:
			mov qword [rsp + 40], rax
		.str_go:
			mov rdi, qword [rsp + 16]
			mov rsi, qword [rsp + 24]
			mov rdx, qword [g_act_regs]
			call eval_expr
			test rdx, rdx
			jz .str_unread
			mov rbx, rax            // addr
			mov rax, qword [g_act_ctx]
			mov edi, dword [rax + kapi.TargetCtx.pid]
			mov rsi, rbx
			lea rdx, [g_mem_buf]
			mov rcx, qword [rsp + 40]
			call tmem.read_mem
			test rax, rax
			jle .str_unread
			// find NUL within got
			mov rcx, rax
			lea rdi, [g_mem_buf]
			xor edx, edx
		.str_nul:
			cmp rdx, rcx
			jae .str_len_ok
			cmp byte [rdi + rdx], 0
			je .str_len_found
			inc rdx
			jmp .str_nul
		.str_len_found:
			mov rcx, rdx
		.str_len_ok:
			mov qword [rsp + 48], rcx
			lea rdi, [s_k_str]
			call _field_key
			lea rdi, [g_mem_buf]
			mov rsi, qword [rsp + 48]
			call _out_quoted
			jmp .done
		.str_unread:
			lea rdi, [s_k_str]
			call _field_key
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			je .str_unread_j
			lea rdi, [s_unread]
			call _out_puts
			jmp .done
		.str_unread_j:
			lea rdi, [s_unread]
			mov esi, 12
			call _out_quoted
			jmp .done

		.log_bytes:
			lea rsi, [r12 + r13]
			mov rdi, rbx
			call _next_word
			test rdx, rdx
			jz .done
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rdx
			mov qword [rsp + 32], rcx
			// len word (default 16)
			mov qword [rsp + 40], 16
			lea rsi, [r12 + r13]
			mov rdi, qword [rsp + 32]
			call _next_word
			test rdx, rdx
			jz .bytes_go
			mov rdi, rax
			mov rsi, rdx
			call clip.parse_u64
			test rdx, rdx
			jz .bytes_go
			test rax, rax
			jz .bytes_go
			cmp rax, 256
			jbe .bytes_l_ok
			mov eax, 256
		.bytes_l_ok:
			mov qword [rsp + 40], rax
		.bytes_go:
			mov rdi, qword [rsp + 16]
			mov rsi, qword [rsp + 24]
			mov rdx, qword [g_act_regs]
			call eval_expr
			test rdx, rdx
			jz .bytes_unread
			mov rbx, rax
			mov rax, qword [g_act_ctx]
			mov edi, dword [rax + kapi.TargetCtx.pid]
			mov rsi, rbx
			lea rdx, [g_mem_buf]
			mov rcx, qword [rsp + 40]
			call tmem.read_mem
			test rax, rax
			jle .bytes_unread
			mov qword [rsp + 48], rax
			lea rdi, [s_k_bytes]
			call _field_key
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			jne .bytes_emit
			mov edi, '"'
			call _out_putc
		.bytes_emit:
			xor r13d, r13d
		.bytes_lp:
			cmp r13, qword [rsp + 48]
			jae .bytes_end
			test r13, r13
			jz .bytes_nosp
			mov edi, ' '
			call _out_putc
		.bytes_nosp:
			lea rax, [g_mem_buf]
			movzx edi, byte [rax + r13]
			mov esi, 2
			call _out_hex_plain
			inc r13
			jmp .bytes_lp
		.bytes_end:
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			jne .done
			mov edi, '"'
			call _out_putc
			jmp .done
		.bytes_unread:
			lea rdi, [s_k_bytes]
			call _field_key
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			je .bytes_unread_j
			lea rdi, [s_unread]
			call _out_puts
			jmp .done
		.bytes_unread_j:
			lea rdi, [s_unread]
			mov esi, 12
			call _out_quoted
			jmp .done

		.log_mem:
			lea rsi, [r12 + r13]
			mov rdi, rbx
			call _next_word
			test rdx, rdx
			jz .done
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rdx
			mov qword [rsp + 32], rcx
			// optional type
			mov qword [rsp + 40], 8 // size default u64
			mov qword [rsp + 48], 16 // width
			mov qword [rsp + 56], 0  // type ptr
			lea rsi, [r12 + r13]
			mov rdi, qword [rsp + 32]
			call _next_word
			test rdx, rdx
			jz .mem_go
			mov qword [rsp + 56], rax
			mov qword [rsp + 64], rdx
			mov rdi, rax
			mov rsi, rdx
			lea rdx, [s_v_u8]
			call _span_eq_cstr
			test eax, eax
			jnz .mem_u8
			mov rdi, qword [rsp + 56]
			mov rsi, qword [rsp + 64]
			lea rdx, [s_v_u16]
			call _span_eq_cstr
			test eax, eax
			jnz .mem_u16
			mov rdi, qword [rsp + 56]
			mov rsi, qword [rsp + 64]
			lea rdx, [s_v_u32]
			call _span_eq_cstr
			test eax, eax
			jnz .mem_u32
			jmp .mem_go
		.mem_u8:
			mov qword [rsp + 40], 1
			mov qword [rsp + 48], 2
			jmp .mem_go
		.mem_u16:
			mov qword [rsp + 40], 2
			mov qword [rsp + 48], 4
			jmp .mem_go
		.mem_u32:
			mov qword [rsp + 40], 4
			mov qword [rsp + 48], 8
		.mem_go:
			mov rdi, qword [rsp + 16]
			mov rsi, qword [rsp + 24]
			mov rdx, qword [g_act_regs]
			call eval_expr
			test rdx, rdx
			jz .mem_unread
			mov rdi, rax
			mov rsi, qword [rsp + 40]
			call _read_target_val
			test rdx, rdx
			jz .mem_unread
			mov rsi, rax
			lea rdi, [s_k_mem]
			mov rdx, qword [rsp + 48]
			call _emit_hex_field
			jmp .done
		.mem_unread:
			lea rdi, [s_k_mem]
			call _field_key
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			je .mem_unread_j
			lea rdi, [s_unread]
			call _out_puts
			jmp .done
		.mem_unread_j:
			lea rdi, [s_unread]
			mov esi, 12
			call _out_quoted
			jmp .done

		.log_ret:
			mov rax, qword [g_act_regs]
			mov rsi, qword [rax + pt.UserRegsX64.rax]
			mov edx, 16
			cmp qword [rax + pt.UserRegsX64.cs], 0x23
			jne .ret_w
			mov edx, 8
		.ret_w:
			lea rdi, [s_k_ret]
			call _emit_hex_field
		.done:
		end
		ret

	run_actions:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			// [rsp+0]=old, [rsp+8]=new, [rsp+16]=iswatch, [rsp+24]=kind
			// ctx=rdi, entry=rsi, tid=rdx, regs=rcx
			mov qword [g_act_ctx], rdi
			mov qword [g_act_entry], rsi
			mov qword [g_act_tid], rdx
			mov qword [g_act_regs], rcx
			mov rbx, rsi
			mov r12, rcx
			// resolve format
			movzx eax, byte [rbx + kapi.BpEntry.log_fmt]
			test eax, eax
			jnz .fmt_ok
			mov eax, dword [g_log_fmt_cfg]
			test eax, eax
			jnz .fmt_ok
			mov eax, kapi.LOG_FMT_TEXT
		.fmt_ok:
			mov dword [g_out_fmt], eax
			call _out_reset
			mov dword [g_field_any], 0
			mov dword [g_decision], ACT_DECIDE_NONE
			// compute watch old/new
			mov dword [rsp + 16], 0
			mov eax, dword [rbx + kapi.BpEntry.kind]
			mov dword [rsp + 24], eax
			cmp eax, kapi.BP_HW_WATCH
			jb .no_watch
			cmp eax, kapi.BP_PERF_RANGE
			ja .no_watch
			mov dword [rsp + 16], 1
			mov r13, qword [rbx + kapi.BpEntry.watch_prev]
			mov qword [rsp + 0], r13
			// read size
			mov r14, qword [rbx + kapi.BpEntry.watch_len]
			cmp eax, kapi.BP_PERF_RANGE
			jne .w_len_ok
			mov r14d, 8
		.w_len_ok:
			test r14, r14
			jnz .w_len_nz
			mov r14d, 1
		.w_len_nz:
			cmp r14, 8
			jbe .w_len_cap
			mov r14d, 8
		.w_len_cap:
			mov rax, qword [rbx + kapi.BpEntry.addr]
			mov rdi, rax
			mov rsi, r14
			call _read_target_val
			test rdx, rdx
			jz .w_no_read
			mov qword [rsp + 8], rax
			mov qword [rbx + kapi.BpEntry.watch_prev], rax
			jmp .no_watch
		.w_no_read:
			mov qword [rsp + 8], 0
		.no_watch:
			// prefix
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			jne .pfx_text
			mov edi, '{'
			call _out_putc
			// tp_id
			lea rdi, [s_k_tp_id]
			call _field_key
			mov edi, dword [rbx + kapi.BpEntry.id]
			call _out_dec
			lea rdi, [s_k_hit]
			call _field_key
			mov edi, dword [rbx + kapi.BpEntry.hits]
			call _out_dec
			lea rdi, [s_k_tid]
			call _field_key
			mov rdi, qword [g_act_tid]
			call _out_dec
			// kind
			lea rdi, [s_k_kind]
			call _field_key
			mov edi, '"'
			call _out_putc
			cmp dword [rsp + 16], 0
			jne .pfx_j_watch_k
			cmp byte [rbx + kapi.BpEntry.is_tracepoint], 0
			jne .pfx_j_tp_k
			lea rdi, [s_v_breakpoint]
			jmp .pfx_j_k_go
		.pfx_j_tp_k:
			lea rdi, [s_v_tracepoint]
			jmp .pfx_j_k_go
		.pfx_j_watch_k:
			lea rdi, [s_v_watchpoint]
		.pfx_j_k_go:
			call _out_puts
			mov edi, '"'
			call _out_putc
			// pc
			lea rdi, [s_k_pc]
			call _field_key
			mov edi, '"'
			call _out_putc
			mov rdi, qword [r12 + pt.UserRegsX64.rip]
			mov esi, 16
			call _out_hex
			mov edi, '"'
			call _out_putc
			cmp dword [rsp + 16], 0
			je .pfx_j_done
			lea rdi, [s_k_old]
			call _field_key
			mov edi, '"'
			call _out_putc
			mov rdi, qword [rsp + 0]
			mov esi, 16
			call _out_hex
			mov edi, '"'
			call _out_putc
			lea rdi, [s_k_new]
			call _field_key
			mov edi, '"'
			call _out_putc
			mov rdi, qword [rsp + 8]
			mov esi, 16
			call _out_hex
			mov edi, '"'
			call _out_putc
		.pfx_j_done:
			jmp .prefix_done
		.pfx_text:
			lea rdi, [s_k_tp_id]
			call _field_key
			mov edi, dword [rbx + kapi.BpEntry.id]
			call _out_dec
			lea rdi, [s_k_hit]
			call _field_key
			mov edi, dword [rbx + kapi.BpEntry.hits]
			call _out_dec
			lea rdi, [s_k_tid]
			call _field_key
			mov rdi, qword [g_act_tid]
			call _out_dec
			lea rdi, [s_k_pc]
			call _field_key
			mov rdi, qword [r12 + pt.UserRegsX64.rip]
			mov esi, 16
			call _out_hex
			cmp dword [rsp + 16], 0
			je .prefix_done
			lea rdi, [s_k_old]
			call _field_key
			mov rdi, qword [rsp + 0]
			mov esi, 16
			call _out_hex
			lea rdi, [s_k_new]
			call _field_key
			mov rdi, qword [rsp + 8]
			mov esi, 16
			call _out_hex
		.prefix_done:
			// iterate action clauses split by ';'
			lea r12, [rbx + kapi.BpEntry.action_buf]
			movzx r13d, word [rbx + kapi.BpEntry.action_len]
			lea r13, [r12 + r13]
			mov r14, r12            // clause start
		.cl_lp:
			cmp r14, r13
			jae .cl_done
			mov r15, r14
		.semi_scan:
			cmp r15, r13
			jae .semi_found
			cmp byte [r15], ';'
			je .semi_found
			inc r15
			jmp .semi_scan
		.semi_found:
			mov rdi, r14
			mov rsi, r15
			sub rsi, r14
			call _exec_clause
			lea r14, [r15 + 1]
			jmp .cl_lp
		.cl_done:
			// finalize
			cmp dword [g_out_fmt], kapi.LOG_FMT_JSON
			jne .fin_nl
			mov edi, '}'
			call _out_putc
		.fin_nl:
			mov edi, 10
			call _out_putc
			// choose fd/path
			mov qword [rsp + 32], 1
			mov qword [rsp + 40], 0
			lea rax, [rbx + kapi.BpEntry.out_path]
			cmp byte [rax], 0
			jne .have_path
			lea rax, [g_log_path_cfg]
			cmp byte [rax], 0
			je .write_it
		.have_path:
			mov qword [rsp + 40], rax
			mov rdi, rax
			// stdout sentinel?
			call _is_stdout_name
			test eax, eax
			jnz .write_it
			mov rdi, sys.AT_FDCWD
			mov rsi, qword [rsp + 40]
			mov edx, sys.O_WRONLY | sys.O_CREAT | sys.O_APPEND | sys.O_CLOEXEC
			mov ecx, 0x1a4
			call linux.openat
			test rax, rax
			js .write_std_fallback
			mov qword [rsp + 32], rax
		.write_it:
			mov edi, dword [rsp + 32]
			lea rsi, [g_out_buf]
			mov rdx, qword [g_out_len]
			call linux.write_all
			cmp qword [rsp + 32], 1
			je .done
			mov rdi, qword [rsp + 32]
			call linux.close
			jmp .done
		.write_std_fallback:
			mov edi, 1
			lea rsi, [g_out_buf]
			mov rdx, qword [g_out_len]
			call linux.write_all
		.done:
			mov eax, dword [g_decision]
		end
		ret
end
end
