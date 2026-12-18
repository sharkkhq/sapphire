// tools/defogger/commands/analysis.asm — Offline image open + static analysis CLI commands
// Regions: rodata, text

import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/pe.asm" as pe
import "defogger/core/offline.asm" as offl
import "defogger/core/analysis.asm" as anal
import "defogger/core/types_reg.asm" as treg
import "defogger/commands/common.asm" as cmn
import "defogger/commands/types.asm" as ctypes
import "defogger/commands/replay.asm" as cmd_rep


region rodata, align=8
if_arch x86_64
	s_k_pe32:   byte "PE32", 0
	s_k_pe32p:  byte "PE32+", 0
	s_k_elf32:  byte "ELF32", 0
	s_k_elf64:  byte "ELF64", 0
	s_k_unknown:byte "unknown", 0
	s_loaded:   byte "loaded: base=", 0
	s_vend:     byte " vend=", 0
	s_size:     byte " size=", 0
	s_kind_eq:  byte " kind=", 0
	s_path_eq:  byte " path=", 0
	s_open_err: byte "error: failed to load image\n", 0
	s_no_imgs:  byte "error: no image loaded (use 'open <path>')\n", 0
	s_c_load:   byte "load", 0
	s_c_info:   byte "info", 0
	s_c_clear:  byte "clear", 0
	s_c_status: byte "status", 0
	s_cleared:  byte "analysis storage cleared\n", 0
	s_info_pfx: byte "strings=", 0
	s_info_funcs: byte " funcs=", 0
	s_info_xrefs: byte " xrefs=", 0
	s_info_blocks: byte " blocks=", 0
	s_info_vtabs: byte " vtables=", 0
	s_va_eq:    byte "va=", 0
	s_off_eq:   byte " off=", 0
	s_sec_eq:   byte " section=", 0
	s_enc_eq:   byte " enc=", 0
	s_enc_ascii:byte "ascii", 0
	s_enc_utf16:byte "utf16le", 0
	s_match:    byte "match ", 0
	s_sym_eq:   byte " sym=", 0
	s_no_match: byte "no matches\n", 0
	s_no_strs:  byte "no strings found\n", 0
	s_qmark:    byte "?", 0
	s_func_pfx: byte "func ", 0
	s_dots:     byte "..", 0
	s_lb:       byte " [", 0
	s_rb:       byte "]", 0
	s_flag_entry: byte "entry", 0
	s_flag_export:byte "export", 0
	s_flag_sym: byte "elfsym", 0
	s_flag_pro: byte "prologue", 0
	s_flag_call:byte "call", 0
	s_no_funcs: byte "no functions discovered\n", 0
	s_xref_hdr: byte "xref ", 0
	s_from_eq:  byte "from=", 0
	s_arrow:    byte " -> ", 0
	s_to_eq:    byte "to=", 0
	s_kind_eq2: byte " kind=", 0
	s_fo_eq:    byte " file_off=", 0
	s_k_call:   byte "call", 0
	s_k_jmp:    byte "jmp", 0
	s_k_jcc:    byte "jcc", 0
	s_k_rip:    byte "rip", 0
	s_k_imm:    byte "imm", 0
	s_k_disp:   byte "disp", 0
	s_k_data:   byte "data", 0
	s_k_ind:    byte "indirect", 0
	s_k_unk:    byte "unknown", 0
	s_str_hdr:  byte "string ", 0
	s_str_sp:   byte " ", 0
	s_no_stargets: byte "no matching string found\n", 0
	s_caller_pfx: byte "caller ", 0
	s_caller_to:  byte " calls ", 0
	s_hint_pfx:   byte "data-hint ", 0
	s_vtable_hint:byte " (vtable/data pointer hint)", 0
	s_no_callers: byte "no callers\n", 0
	s_callees_hdr:byte "callees of ", 0
	s_callee_pfx: byte "  callee ", 0
	s_indirect_pfx:byte "  indirect-call ", 0
	s_slot_eq:   byte " slot=", 0
	s_no_func:   byte "error: no function found at address\n", 0
	s_calls_pfx: byte "  call ", 0
	s_no_calls:  byte "  (no direct calls)", 0
	s_cfg_hdr:  byte "cfg ", 0
	s_lp:       byte " [", 0
	s_rp:       byte ")", 0
	s_block:    byte "block ", 0
	s_insns_eq: byte " insns=", 0
	s_term_eq:  byte " term=", 0
	s_succ_eq:  byte " succ=", 0
	s_table_eq: byte " table=", 0
	s_targets_eq:byte " targets=", 0
	s_t_ret:    byte "ret", 0
	s_t_jmp:    byte "jmp", 0
	s_t_jcc:    byte "jcc", 0
	s_t_call:   byte "call", 0
	s_t_switch: byte "switch", 0
	s_t_jmpind: byte "jmp-indirect", 0
	s_t_end:    byte "fallthrough", 0
	s_t_invalid:byte "invalid", 0
	s_t_other:  byte "other", 0
	s_comma:    byte ",", 0
	s_empty_tbl:byte " (empty)", 0
	s_vt_hdr:   byte "vtable ", 0
	s_vt_count: byte " count=", 0
	s_vt_width: byte " width=", 0
	s_vt_ent:   byte "  [", 0
	s_vt_ent2:  byte "] ", 0
	s_vt_none:  byte "no vtables found\n", 0
	s_sidecar_suf: byte ".types", 0
	s_two_sp:   byte "  ", 0
	s_colon_sp: byte ": ", 0
end
end

if_arch x86_64
	contract _kind_name
		inputs    rdi
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract _print_mod_loaded
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end
	contract _print_sec_name
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 176
		stack_net 0
	end
	contract _contains_ci
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end
	contract _take_text_or_tok
		inputs    rdi, rsi
		outputs   rax, rdx, rcx
		clobbers  rcx, rdi, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract _xref_kind_name
		inputs    rdi
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract _term_name
		inputs    rdi
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract _nibble_val
		inputs    rdi
		outputs   rax
		clobbers  rax, flags
		stack_max 0
		stack_net 0
	end
	contract _resolve_mod_token
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 120
		stack_net 0
	end
	contract _open_do_load
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 824
		stack_net 0
	end
	contract cmd_open
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 3072
		stack_net 0
	end
	contract cmd_elf
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 968
		stack_net 0
	end
	contract cmd_strings
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 936
		stack_net 0
	end
	contract _print_str_rec
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 760
		stack_net 0
	end
	contract _hex_token_bytes
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract _find_pattern_in_mod
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 416
		stack_net 0
	end
	contract _find_scan_all
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 464
		stack_net 0
	end
	contract cmd_find_bytes
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract cmd_find_imm
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract cmd_find_string
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract cmd_funcs
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract _print_xref_line
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 304
		stack_net 0
	end
	contract cmd_xref
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1280
		stack_net 0
	end
	contract cmd_callers
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract cmd_callees
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract cmd_callgraph
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract cmd_cfg
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1280
		stack_net 0
	end
	contract cmd_vtables
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1248
		stack_net 0
	end
	contract cmd_analysis
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 256
		stack_net 0
	end
end

region text
if_arch x86_64
	_kind_name:
		cmp edi, pe.MOD_PE32
		je .pe32
		cmp edi, pe.MOD_PE32P
		je .pe32p
		cmp edi, pe.MOD_ELF32
		je .elf32
		cmp edi, pe.MOD_ELF64
		je .elf64
		lea rax, [s_k_unknown]
		ret
	.pe32:
		lea rax, [s_k_pe32]
		ret
	.pe32p:
		lea rax, [s_k_pe32p]
		ret
	.elf32:
		lea rax, [s_k_elf32]
		ret
	.elf64:
		lea rax, [s_k_elf64]
		ret

	_print_mod_loaded:
		frame save rbx, align 16
			mov rbx, rdi
			lea rdi, [s_loaded]
			call io.write_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.base]
			call io.write_hex64
			lea rdi, [s_vend]
			call io.write_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.vend]
			call io.write_hex64
			lea rdi, [s_size]
			call io.write_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.size]
			call io.write_hex64
			lea rdi, [s_kind_eq]
			call io.write_cstr
			mov edi, dword [rbx + pe.ModuleEntry.kind]
			call _kind_name
			mov rdi, rax
			call io.write_cstr
			lea rdi, [s_path_eq]
			call io.write_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.path]
			mov esi, dword [rbx + pe.ModuleEntry.path_len]
			call io.write_str
			call io.write_nl
		end
		ret

		// _print_sec_name(mod=rdi, idx=rsi):
	_print_sec_name:
		frame save rbx, r12, align 16
			sub rsp, 80
			mov rbx, rdi
			mov r12, rsi
			mov rdi, rbx
			mov rsi, r12
			mov rdx, rsp
			call offl.section_at
			test eax, eax
			jz .none
			mov rdi, qword [rsp + offl.OfflineSec.name_ptr]
			mov rsi, qword [rsp + offl.OfflineSec.name_len]
			call io.write_str
			add rsp, 80
			jmp .out
		.none:
			lea rdi, [s_qmark]
			call io.write_cstr
			add rsp, 80
		.out:
		end
		ret

	_contains_ci:
		test rcx, rcx
		jz .yes
		cmp rcx, rsi
		ja .no
		xor r8d, r8d
	.start:
		mov rax, rsi
		sub rax, rcx
		cmp r8, rax
		ja .no
		xor r9d, r9d
	.cmp:
		cmp r9, rcx
		jae .yes
		lea r10, [r8 + r9]
		movzx eax, byte [rdi + r10]
		movzx r11d, byte [rdx + r9]
		cmp al, 'A'
		jb .l1
		cmp al, 'Z'
		ja .l1
		add al, 32
	.l1:
		cmp r11b, 'A'
		jb .l2
		cmp r11b, 'Z'
		ja .l2
		add r11b, 32
	.l2:
		cmp al, r11b
		jne .nx
		inc r9
		jmp .cmp
	.nx:
		inc r8
		jmp .start
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

		// _take_text_or_tok(cur=rdi, end=rsi) -> (rax=ptr, rdx=len, rcx=rest)
	_take_text_or_tok:
		mov rcx, rdi
	.skip:
		cmp rcx, rsi
		jae .empty
		movzx r8d, byte [rcx]
		cmp r8b, ' '
		je .skip_i
		cmp r8b, 9
		je .skip_i
		cmp r8b, 13
		je .skip_i
		jmp .chk_q
	.skip_i:
		inc rcx
		jmp .skip
	.chk_q:
		cmp r8b, '"'
		jne .plain
		inc rcx
		mov rax, rcx
	.q_lp:
		cmp rcx, rsi
		jae .q_end
		cmp byte [rcx], '"'
		je .q_end
		inc rcx
		jmp .q_lp
	.q_end:
		mov rdx, rcx
		sub rdx, rax
		cmp rcx, rsi
		jae .q_done
		inc rcx
	.q_done:
		ret
	.plain:
		mov rdi, rcx
		jmp clip.next_tok
	.empty:
		xor eax, eax
		xor edx, edx
		xor ecx, ecx
		ret

		// _resolve_mod_token(token ptr=rdi, len=rsi) -> ModuleEntry* or 0
	_resolve_mod_token:
		call pe.module_find_name
		ret

		// _open_do_load(path=rdi, path_len=rsi, base=rdx) -> ModuleEntry* or 0
	_open_do_load:
		frame save rbx, r12, r13, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			call pe.load_file
			test rax, rax
			jz .fail
			push rax
			mov rdi, rax
			call _print_mod_loaded
			pop rbx
			// auto-select ABI
			call cmn.auto_select_abi
			// try auto sidecar <path>.types? keep optional simple: skip if no file
			mov rax, rbx
			jmp .out
		.fail:
			lea rdi, [s_open_err]
			call io.write_cstr
			xor eax, eax
		.out:
		end
		ret

	cmd_open:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[512]), align 16
			// save incoming regs for KTR delegation
			mov qword [rsp + 0], rdi
			mov qword [rsp + 8], rsi
			mov qword [rsp + 16], rdx
			mov qword [rsp + 24], rcx
			mov r12, rdi            // args_ptr
			mov r13, rsi            // args_end
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax            // path ptr
			mov r15, rdx            // path len
			// probe first 4 bytes for KTR magic
			mov qword [rsp + 32], rcx    // rest
			// copy path to NUL local at rsp+64 (max 447 bytes + NUL)
			cmp r15, 448
			jae .do_binary
			xor ecx, ecx
		.cp:
			cmp rcx, r15
			jae .cp_dn
			mov al, byte [r14 + rcx]
			mov byte [rsp + 64 + rcx], al
			inc rcx
			jmp .cp
		.cp_dn:
			mov byte [rsp + 64 + rcx], 0
			lea rdi, [rsp + 64]
			lea rsi, [rsp + 40]
			mov edx, 4
			call io.read_file
			test rdx, rdx
			jz .do_binary
			mov eax, dword [rsp + 40]
			cmp eax, 0x3152544b       // "KTR1"
			je .delegate
			cmp eax, 0x5844494b       // "KIDX"
			je .delegate
		.do_binary:
			mov rbx, qword [rsp + 32]    // rest
			mov qword [rsp + 48], 0      // base
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .load_go
			mov rdi, rax
			mov rsi, rdx
			call clip.parse_u64
			test rdx, rdx
			jz .usage
			mov qword [rsp + 48], rax
		.load_go:
			mov rdi, r14
			mov rsi, r15
			mov rdx, qword [rsp + 48]
			call _open_do_load
			test rax, rax
			jz .ok
			// auto-import <path>.types sidecar if present
			cmp r15, 200
			jae .ok
			xor ecx, ecx
		.ts_cp:
			cmp rcx, r15
			jae .ts_dn
			mov al, byte [r14 + rcx]
			mov byte [rsp + 64 + rcx], al
			inc rcx
			jmp .ts_cp
		.ts_dn:
			mov byte [rsp + 64 + rcx], '.'
			mov byte [rsp + 65 + rcx], 't'
			mov byte [rsp + 66 + rcx], 'y'
			mov byte [rsp + 67 + rcx], 'p'
			mov byte [rsp + 68 + rcx], 'e'
			mov byte [rsp + 69 + rcx], 's'
			mov byte [rsp + 70 + rcx], 0
			lea rdi, [rsp + 64]
			lea rsi, [r15 + 6]
			call ctypes.load_sidecar_types
			jmp .ok
		.delegate:
			mov rdi, qword [rsp + 0]
			mov rsi, qword [rsp + 8]
			mov rdx, qword [rsp + 16]
			mov rcx, qword [rsp + 24]
			call cmd_rep.cmd_open
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

	cmd_elf:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[96]), align 16
			mov r12, rdi
			mov r13, rsi
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			mov rbx, rcx
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_load]
			call cmn.tok_is
			test rax, rax
			jnz .do_load
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_info]
			call cmn.tok_is
			test rax, rax
			jnz .do_info
			jmp .usage
		.do_load:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			mov qword [rsp + 0], 0
			mov rdi, rcx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .load_go
			mov rdi, rax
			mov rsi, rdx
			call clip.parse_u64
			test rdx, rdx
			jz .usage
			mov qword [rsp + 0], rax
		.load_go:
			mov rdi, r14
			mov rsi, r15
			mov rdx, qword [rsp + 0]
			call _open_do_load
			jmp .ok
		.do_info:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rdi, rax
			mov rsi, rdx
			call pe.module_find_name
			test rax, rax
			jz .usage
			mov rbx, rax
			lea rdi, [s_kind_eq]
			call io.write_cstr
			mov edi, dword [rbx + pe.ModuleEntry.kind]
			call _kind_name
			mov rdi, rax
			call io.write_cstr
			lea rdi, [s_loaded]
			call io.write_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.base]
			call io.write_hex64
			call io.write_nl
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

		// cmd_strings [module] [min_len] [filter]
	cmd_strings:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			// [rsp+0]=filter ptr, [rsp+8]=filter len, [rsp+16]=min_len,
			// [rsp+24]=mod ptr
			mov r12, rdi
			mov r13, rsi
			mov qword [rsp + 0], 0
			mov qword [rsp + 8], 0
			mov qword [rsp + 16], 4
			mov qword [rsp + 24], 0
			mov qword [rsp + 32], 0      // got_min
		.arg_lp:
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .args_done
			mov r12, rcx
			mov r14, rax
			mov r15, rdx
			// numeric min_len?
			mov rdi, r14
			mov rsi, r15
			call clip.parse_u64
			test rdx, rdx
			jz .try_mod
			cmp qword [rsp + 32], 0
			jne .try_mod
			mov qword [rsp + 16], rax
			mov qword [rsp + 32], 1
			jmp .arg_lp
		.try_mod:
			mov rdi, r14
			mov rsi, r15
			call pe.module_find_name
			test rax, rax
			jz .try_filter
			cmp qword [rsp + 24], 0
			jne .arg_lp
			mov qword [rsp + 24], rax
			jmp .arg_lp
		.try_filter:
			cmp qword [rsp + 0], 0
			jne .arg_lp
			mov qword [rsp + 0], r14
			mov qword [rsp + 8], r15
			jmp .arg_lp
		.args_done:
			call anal.reset
			mov rdi, qword [rsp + 24]
			mov rsi, qword [rsp + 16]
			mov rdx, qword [rsp + 0]
			mov rcx, qword [rsp + 8]
			call anal.scan_strings
			mov r12, rax                 // count
			test r12, r12
			jnz .print
			lea rdi, [s_no_strs]
			call io.write_cstr
			jmp .ok
		.print:
			xor r13d, r13d
		.print_lp:
			cmp r13, r12
			jae .ok
			mov rdi, r13
			call anal.str_ptr
			mov rdi, rax
			call _print_str_rec
			inc r13
			jmp .print_lp
		.ok:
			xor eax, eax
		end
		ret

		// _print_str_rec(rec=rdi):
	_print_str_rec:
		frame save rbx, r12, r13, locals(buf: u8[112]), align 16
			mov rbx, rdi
			lea rdi, [s_va_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.StrRec.va]
			call io.write_hex64
			lea rdi, [s_off_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.StrRec.file_off]
			call io.write_hex64
			lea rdi, [s_sec_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.StrRec.mod]
			mov rsi, qword [rbx + anal.StrRec.sec_idx]
			call _print_sec_name
			lea rdi, [s_enc_eq]
			call io.write_cstr
			cmp qword [rbx + anal.StrRec.enc], 0
			jne .u16
			lea rdi, [s_enc_ascii]
			call io.write_cstr
			jmp .enc_done
		.u16:
			lea rdi, [s_enc_utf16]
			call io.write_cstr
		.enc_done:
			lea rdi, [s_str_sp]
			call io.write_cstr
			call anal.arena_base
			add rax, qword [rbx + anal.StrRec.text_off]
			mov rdi, rax
			mov rsi, qword [rbx + anal.StrRec.text_len]
			cmp qword [rbx + anal.StrRec.enc], 0
			jne .pr_u16
			call ctypes.print_quoted_ascii
			jmp .pr_done
		.pr_u16:
			call ctypes.print_quoted_utf16
		.pr_done:
			call io.write_nl
		end
		ret

		// _hex_token_bytes(ptr=rdi,len=rsi) -> rax=byte count or 0 if not pure hex/odd
	_hex_token_bytes:
		mov r8, rdi
		mov r9, rsi
		cmp r9, 2
		jb .bad
		cmp word [r8], 0x7830        // "0x"
		jne .chk
		add r8, 2
		sub r9, 2
	.chk:
		test r9, r9
		jz .bad
		test r9, 1
		jnz .bad
		xor ecx, ecx
	.lp:
		cmp rcx, r9
		jae .ok
		movzx eax, byte [r8 + rcx]
		cmp al, '0'
		jb .bad
		cmp al, '9'
		jbe .nx
		cmp al, 'a'
		jb .up
		cmp al, 'f'
		jbe .nx
		jmp .bad
	.up:
		cmp al, 'A'
		jb .bad
		cmp al, 'F'
		ja .bad
	.nx:
		inc rcx
		jmp .lp
	.ok:
		mov rax, r9
		shr rax, 1
		ret
	.bad:
		xor eax, eax
		ret

		// _find_pattern_in_mod(mod=rdi, pat=rsi, plen=rdx) -> rax=count
	_find_pattern_in_mod:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[192]), align 16
			// [rsp+0..63]=sec, [rsp+64]=sec_idx,[72]=sec_count,[80]=ptr,
			// [rsp+88]=len,[96]=off,[104]=mod,[112]=pat,[120]=plen,[128]=count
			mov qword [rsp + 104], rdi
			mov qword [rsp + 112], rsi
			mov qword [rsp + 120], rdx
			mov qword [rsp + 128], 0
			mov rdi, qword [rsp + 104]
			call offl.section_count
			mov qword [rsp + 72], rax
			mov qword [rsp + 64], 0
		.sec_lp:
			mov rax, qword [rsp + 64]
			cmp rax, qword [rsp + 72]
			jae .done
			mov rdi, qword [rsp + 104]
			mov rsi, rax
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + 0 + offl.OfflineSec.flags]
			test rax, offl.OFLAG_READ
			jz .sec_nx
			mov rax, qword [rsp + 0 + offl.OfflineSec.raw_len]
			test rax, rax
			jz .sec_nx
			mov rcx, qword [rsp + 104]
			mov rcx, qword [rcx + pe.ModuleEntry.image_size]
			mov rdx, qword [rsp + 0 + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .len_ok
			mov rax, rcx
		.len_ok:
			mov qword [rsp + 88], rax
			mov rcx, qword [rsp + 104]
			mov rax, qword [rcx + pe.ModuleEntry.image_file]
			add rax, rdx
			mov qword [rsp + 80], rax
			mov qword [rsp + 96], 0
		.off_lp:
			mov rax, qword [rsp + 96]
			mov rcx, qword [rsp + 120]
			lea rdx, [rax + rcx]
			cmp rdx, qword [rsp + 88]
			ja .sec_nx
			mov r8, qword [rsp + 80]
			add r8, rax
			mov r9, qword [rsp + 112]
			xor ecx, ecx
		.cmp:
			cmp rcx, qword [rsp + 120]
			jae .found
			mov dl, byte [r8 + rcx]
			cmp dl, byte [r9 + rcx]
			jne .off_nx
			inc rcx
			jmp .cmp
		.found:
			inc qword [rsp + 128]
			lea rdi, [s_match]
			call io.write_cstr
			lea rdi, [s_va_eq]
			call io.write_cstr
			mov rax, qword [rsp + 0 + offl.OfflineSec.va]
			add rax, qword [rsp + 96]
			mov r15, rax
			mov rdi, rax
			call io.write_hex64
			lea rdi, [s_off_eq]
			call io.write_cstr
			mov rdi, qword [rsp + 0 + offl.OfflineSec.raw_off]
			add rdi, qword [rsp + 96]
			call io.write_hex64
			lea rdi, [s_sec_eq]
			call io.write_cstr
			mov rdi, qword [rsp + 104]
			mov rsi, qword [rsp + 64]
			call _print_sec_name
			mov rdi, r15
			call anal.find_func_va
			test rax, rax
			jz .no_sym
			mov qword [rsp + 136], rax
			lea rdi, [s_sym_eq]
			call io.write_cstr
			mov rcx, qword [rsp + 136]
			mov rdx, qword [rcx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rcx, qword [rsp + 136]
			mov rsi, qword [rcx + anal.FuncRec.name_len]
			call io.write_str
		.no_sym:
			call io.write_nl
		.off_nx:
			inc qword [rsp + 96]
			jmp .off_lp
		.sec_nx:
			inc qword [rsp + 64]
			jmp .sec_lp
		.done:
			mov rax, qword [rsp + 128]
		end
		ret

		// _find_scan_all(pat=rdi, plen=rsi, mod_filter=rdx) -> rax=count
	_find_scan_all:
		frame save rbx, r12, r13, r14, r15, align 16
			mov r12, rdi
			mov r13, rsi
			mov r14, rdx
			xor r15d, r15d
			xor ebx, ebx
			test r14, r14
			jz .all
			mov rdi, r14
			mov rsi, r12
			mov rdx, r13
			call _find_pattern_in_mod
			mov r15, rax
			jmp .done
		.all:
			call offl.module_num
			cmp rbx, rax
			jae .done
			mov rdi, rbx
			call offl.module_at
			test rax, rax
			jz .done
			mov rdi, rax
			mov rsi, r12
			mov rdx, r13
			call _find_pattern_in_mod
			add r15, rax
			inc rbx
			jmp .all
		.done:
			test r15, r15
			jnz .ret
			lea rdi, [s_no_match]
			call io.write_cstr
		.ret:
			mov rax, r15
		end
		ret

		// _nibble_val(edi=hex char) -> rax=nibble value
	_nibble_val:
		mov eax, edi
		cmp al, '0'
		jb .fail
		cmp al, '9'
		jbe .dig
		cmp al, 'a'
		jb .up
		cmp al, 'f'
		jbe .lo
		jmp .fail
	.up:
		cmp al, 'A'
		jb .fail
		cmp al, 'F'
		ja .fail
		sub al, 'A' - 10
		movzx eax, al
		ret
	.lo:
		sub al, 'a' - 10
		movzx eax, al
		ret
	.dig:
		sub al, '0'
		movzx eax, al
		ret
	.fail:
		xor eax, eax
		ret

	cmd_find_bytes:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			// [rsp+0]=module token ptr, [rsp+8]=module len, [rsp+16]=byte temp,
			// [rsp+24]=pattern len, [rsp+32]=module ptr, [rsp+40]=hex len
			mov r12, rdi
			mov r13, rsi
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			mov qword [rsp + 24], 0
			mov qword [rsp + 32], 0
			mov qword [rsp + 56], 0
		.tok_lp:
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .tokens_done
			mov r12, rcx
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			call _hex_token_bytes
			test rax, rax
			jz .non_hex
			mov qword [rsp + 40], rax
			// parse bytes ignoring 0x
			mov rbx, r14
			cmp r15, 2
			jb .p_go
			cmp word [rbx], 0x7830
			jne .p_go
			add rbx, 2
			sub r15, 2
		.p_go:
			mov qword [rsp + 48], 0
		.p_lp:
			mov rax, qword [rsp + 48]
			cmp rax, qword [rsp + 40]
			jae .tok_lp
			mov rcx, rax
			shl rcx, 1
			movzx edx, byte [rbx + rcx]
			mov edi, edx
			call _nibble_val
			mov r8d, eax
			mov rcx, qword [rsp + 48]
			shl rcx, 1
			inc rcx
			movzx edx, byte [rbx + rcx]
			mov edi, edx
			call _nibble_val
			shl r8d, 4
			or r8d, eax
			mov byte [rsp + 16], r8b
			lea rdi, [rsp + 16]
			mov esi, 1
			call anal.arena_append
			cmp qword [rsp + 24], 0
			jne .p_nooff
			mov qword [rsp + 56], rax
		.p_nooff:
			inc qword [rsp + 24]
			inc qword [rsp + 48]
			jmp .p_lp
		.non_hex:
			mov rdi, r14
			mov rsi, r15
			call pe.module_find_name
			test rax, rax
			jz .tok_lp
			mov qword [rsp + 32], rax
			jmp .tok_lp
		.tokens_done:
			mov rax, qword [rsp + 24]
			test rax, rax
			jz .usage
			call anal.arena_base
			add rax, qword [rsp + 56]
			mov rdi, rax
			mov rsi, qword [rsp + 24]
			mov rdx, qword [rsp + 32]
			call _find_scan_all
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret
	cmd_find_imm:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			mov r12, rdi
			mov r13, rsi
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rbx, rcx            // rest
			mov rdi, rax
			mov rsi, rdx
			call clip.parse_u64
			test rdx, rdx
			jz .usage
			mov r14, rax            // value
			mov qword [rsp + 0], 0  // module ptr
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .have_mod
			mov rdi, rax
			mov rsi, rdx
			call pe.module_find_name
			mov qword [rsp + 0], rax
		.have_mod:
			mov rax, r14
			shr rax, 32
			test rax, rax
			jnz .w8
			mov qword [rsp + 8], 4
			mov dword [rsp + 16], r14d
			jmp .go
		.w8:
			mov qword [rsp + 8], 8
			mov qword [rsp + 16], r14
		.go:
			lea rdi, [rsp + 16]
			mov rsi, qword [rsp + 8]
			call anal.arena_append
			mov qword [rsp + 24], rax
			call anal.arena_base
			add rax, qword [rsp + 24]
			mov rdi, rax
			mov rsi, qword [rsp + 8]
			mov rdx, qword [rsp + 0]
			call _find_scan_all
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

	cmd_find_string:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			mov r12, rdi
			mov r13, rsi
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			mov rdi, r12
			mov rsi, r13
			call _take_text_or_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			mov rbx, rcx            // rest
			mov qword [rsp + 0], 0
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .have_mod
			mov rdi, rax
			mov rsi, rdx
			call pe.module_find_name
			mov qword [rsp + 0], rax
		.have_mod:
			mov rdi, r14
			mov rsi, r15
			call anal.arena_append
			mov qword [rsp + 8], rax
			call anal.arena_base
			add rax, qword [rsp + 8]
			mov rdi, rax
			mov rsi, r15
			mov rdx, qword [rsp + 0]
			call _find_scan_all
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

	cmd_funcs:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			// [rsp+0]=filter ptr,[8]=filter len,[16]=mod ptr
			mov r12, rdi
			mov r13, rsi
			mov qword [rsp + 0], 0
			mov qword [rsp + 8], 0
			mov qword [rsp + 16], 0
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .args_done
			mov r12, rcx
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			call pe.module_find_name
			test rax, rax
			jz .as_filter
			mov qword [rsp + 16], rax
			jmp .second
		.as_filter:
			mov qword [rsp + 0], r14
			mov qword [rsp + 8], r15
		.second:
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .args_done
			mov r14, rax
			mov r15, rdx
			// if mod not set maybe token treated as module? try module else filter
			mov rdi, qword [rsp + 16]
			test rdi, rdi
			jnz .set_filter2
			mov rdi, r14
			mov rsi, r15
			call pe.module_find_name
			test rax, rax
			jz .set_filter2
			mov qword [rsp + 16], rax
			jmp .args_done
		.set_filter2:
			mov qword [rsp + 0], r14
			mov qword [rsp + 8], r15
		.args_done:
			call anal.reset
			mov rdi, qword [rsp + 16]
			call anal.discover_funcs
			call anal.func_count
			mov r12, rax
			test r12, r12
			jnz .have
			lea rdi, [s_no_funcs]
			call io.write_cstr
			jmp .ok
		.have:
			xor r13d, r13d
			xor r14d, r14d // printed
		.lp:
			cmp r13, r12
			jae .done_print
			mov rdi, r13
			call anal.func_ptr
			mov rbx, rax
			// filter by module
			mov rax, qword [rsp + 16]
			test rax, rax
			jz .mod_ok
			cmp qword [rbx + anal.FuncRec.mod], rax
			jne .nx
		.mod_ok:
			// rename/name filter
			mov rcx, qword [rsp + 8]
			test rcx, rcx
			jz .print
			mov rdx, qword [rbx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + anal.FuncRec.name_len]
			mov rdx, qword [rsp + 0]
			mov rcx, qword [rsp + 8]
			call _contains_ci
			test eax, eax
			jz .nx
		.print:
			inc r14
			lea rdi, [s_func_pfx]
			call io.write_cstr
			mov rdi, qword [rbx + anal.FuncRec.va]
			call io.write_hex64
			lea rdi, [s_dots]
			call io.write_cstr
			mov rdi, qword [rbx + anal.FuncRec.end_va]
			call io.write_hex64
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rdx, qword [rbx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + anal.FuncRec.name_len]
			call io.write_str
			lea rdi, [s_lb]
			call io.write_cstr
			mov rax, qword [rbx + anal.FuncRec.flags]
			test rax, 1
			jz .f1
			lea rdi, [s_flag_entry]
			call io.write_cstr
			lea rdi, [s_comma]
			call io.write_cstr
		.f1:
			mov rax, qword [rbx + anal.FuncRec.flags]
			test rax, 2
			jz .f2
			lea rdi, [s_flag_export]
			call io.write_cstr
			lea rdi, [s_comma]
			call io.write_cstr
		.f2:
			mov rax, qword [rbx + anal.FuncRec.flags]
			test rax, 4
			jz .f3
			lea rdi, [s_flag_sym]
			call io.write_cstr
			lea rdi, [s_comma]
			call io.write_cstr
		.f3:
			mov rax, qword [rbx + anal.FuncRec.flags]
			test rax, 8
			jz .f4
			lea rdi, [s_flag_pro]
			call io.write_cstr
			lea rdi, [s_comma]
			call io.write_cstr
		.f4:
			mov rax, qword [rbx + anal.FuncRec.flags]
			test rax, 16
			jz .f5
			lea rdi, [s_flag_call]
			call io.write_cstr
			lea rdi, [s_comma]
			call io.write_cstr
		.f5:
			lea rdi, [s_rb]
			call io.write_cstr
			call io.write_nl
		.nx:
			inc r13
			jmp .lp
		.done_print:
			test r14, r14
			jnz .ok
			lea rdi, [s_no_funcs]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

		// _print_xref_line(xref=rdi)
	_print_xref_line:
		frame save rbx, r12, r13, locals(buf: u8[96]), align 16
			mov rbx, rdi
			lea rdi, [s_from_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.from_va]
			call io.write_hex64
			lea rdi, [s_arrow]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.to_va]
			call io.write_hex64
			lea rdi, [s_kind_eq2]
			call io.write_cstr
			mov edi, dword [rbx + anal.XrefRec.kind]
			call _xref_kind_name
			mov rdi, rax
			call io.write_cstr
			lea rdi, [s_sec_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.mod]
			test rdi, rdi
			jz .nosec
			mov rsi, qword [rbx + anal.XrefRec.sec_idx]
			call _print_sec_name
			jmp .sec_done
		.nosec:
			lea rdi, [s_qmark]
			call io.write_cstr
		.sec_done:
			lea rdi, [s_fo_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.file_off]
			call io.write_hex64
			// func name at from if any
			mov rdi, qword [rbx + anal.XrefRec.from_va]
			call anal.find_func_va
			test rax, rax
			jz .no_fn
			mov qword [rsp + 0], rax
			lea rdi, [s_sym_eq]
			call io.write_cstr
			mov rcx, qword [rsp + 0]
			mov rdx, qword [rcx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rcx, qword [rsp + 0]
			mov rsi, qword [rcx + anal.FuncRec.name_len]
			call io.write_str
		.no_fn:
			call io.write_nl
		end
		ret

	_xref_kind_name:
		cmp edi, anal.XF_CALL
		je .kcall
		cmp edi, anal.XF_JMP
		je .kjmp
		cmp edi, anal.XF_JCC
		je .kjcc
		cmp edi, anal.XF_RIP
		je .krip
		cmp edi, anal.XF_IMM
		je .kimm
		cmp edi, anal.XF_DISP
		je .kdisp
		cmp edi, anal.XF_DATA
		je .kdata
		cmp edi, anal.XF_IND
		je .kind
		lea rax, [s_k_unk]
		ret
	.kcall: lea rax, [s_k_call]
	ret
	.kjmp: lea rax, [s_k_jmp]
	ret
	.kjcc: lea rax, [s_k_jcc]
	ret
	.krip: lea rax, [s_k_rip]
	ret
	.kimm: lea rax, [s_k_imm]
	ret
	.kdisp: lea rax, [s_k_disp]
	ret
	.kdata: lea rax, [s_k_data]
	ret
	.kind: lea rax, [s_k_ind]
	ret

	// cmd_xref <addr|symbol|"string"> [module]
	cmd_xref:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[160]), align 16
			// [rsp+0]=module ptr, [rsp+8]=target, [rsp+16]=is_string,
			// [rsp+24]=text ptr, [rsp+32]=text len
			mov r12, rdi
			mov r13, rsi
			mov qword [rsp + 0], 0
			mov qword [rsp + 16], 0
			// check quoted first token using raw args
			mov rdi, r12
			mov rsi, r13
			call _take_text_or_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			mov rbx, rcx            // rest
			// determine if quoted: scan backwards from r14? if original starts with quote easier compare first nonspace char:
			// take_text_or_tok returns ptr inside quotes; detect by checking rdx? simpler: check args first nonspace char
			mov rcx, r12
		.skip_l:
			cmp rcx, r13
			jae .not_q
			movzx eax, byte [rcx]
			cmp al, ' '
			je .skip_i
			cmp al, 9
			je .skip_i
			jmp .chk_byte
		.skip_i:
			inc rcx
			jmp .skip_l
		.chk_byte:
			cmp al, '"'
			jne .not_q
			mov qword [rsp + 16], 1
			mov qword [rsp + 24], r14
			mov qword [rsp + 32], r15
			jmp .parse_mod
		.not_q:
			mov rdi, r14
			mov rsi, r15
			call cmn.resolve_addr
			test rdx, rdx
			jz .bad_sym
			mov qword [rsp + 8], rax
		.parse_mod:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .go
			mov rdi, rax
			mov rsi, rdx
			call pe.module_find_name
			mov qword [rsp + 0], rax
		.go:
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			cmp qword [rsp + 16], 0
			jne .by_string
			mov rdi, qword [rsp + 8]
			mov rsi, qword [rsp + 0]
			call anal.scan_xrefs
			lea rdi, [s_xref_hdr]
			call io.write_cstr
			mov rdi, qword [rsp + 8]
			call io.write_hex64
			lea rdi, [s_colon_sp]
			call io.write_cstr
			call io.write_nl
			call anal.xref_count
			mov r12, rax
			test r12, r12
			jnz .print_x
			lea rdi, [s_no_match]
			call io.write_cstr
			jmp .ok
		.print_x:
			xor r13d, r13d
		.px_lp:
			cmp r13, r12
			jae .ok
			mov rdi, r13
			call anal.xref_ptr
			mov rdi, rax
			call _print_xref_line
			inc r13
			jmp .px_lp

		.by_string:
			mov rdi, qword [rsp + 24]
			mov rsi, qword [rsp + 32]
			mov rdx, qword [rsp + 0]
			call anal.find_string_targets
			mov r12, rax
			test r12, r12
			jnz .str_have
			lea rdi, [s_no_stargets]
			call io.write_cstr
			jmp .ok
		.str_have:
			xor r13d, r13d
		.str_lp:
			cmp r13, r12
			jae .ok
			mov rdi, r13
			call anal.match_at
			mov qword [rsp + 8], rax       // target VA
			call anal.xref_count
			mov qword [rsp + 40], rax      // before
			mov rdi, qword [rsp + 8]
			mov rsi, qword [rsp + 0]
			call anal.scan_xrefs
			// header
			lea rdi, [s_str_hdr]
			call io.write_cstr
			mov rdi, qword [rsp + 8]
			call io.write_hex64
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rdi, qword [rsp + 24]
			mov rsi, qword [rsp + 32]
			call ctypes.print_quoted_ascii
			lea rdi, [s_colon_sp]
			call io.write_cstr
			call io.write_nl
			call anal.xref_count
			mov r14, rax
			mov r15, qword [rsp + 40]
		.sref_lp:
			cmp r15, r14
			jae .str_nx
			mov rdi, r15
			call anal.xref_ptr
			mov rdi, rax
			call _print_xref_line
			inc r15
			jmp .sref_lp
		.str_nx:
			inc r13
			jmp .str_lp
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

	cmd_callers:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			mov r12, rdi
			mov r13, rsi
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
			mov r14, rax
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			mov rdi, r14
			xor esi, esi
			call anal.scan_xrefs
			call anal.xref_count
			mov r12, rax
			xor r13d, r13d
			xor r15d, r15d
		.lp:
			cmp r13, r12
			jae .done
			mov rdi, r13
			call anal.xref_ptr
			mov rbx, rax
			mov rax, qword [rbx + anal.XrefRec.kind]
			cmp rax, anal.XF_CALL
			je .is_call
			cmp rax, anal.XF_DATA
			jne .nx
			// data/vtable hint
			inc r15
			lea rdi, [s_hint_pfx]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.from_va]
			call io.write_hex64
			lea rdi, [s_arrow]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.to_va]
			call io.write_hex64
			lea rdi, [s_vtable_hint]
			call io.write_cstr
			call io.write_nl
			jmp .nx
		.is_call:
			inc r15
			lea rdi, [s_caller_pfx]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.from_va]
			call io.write_hex64
			lea rdi, [s_caller_to]
			call io.write_cstr
			mov rdi, qword [rbx + anal.XrefRec.to_va]
			call io.write_hex64
			call io.write_nl
		.nx:
			inc r13
			jmp .lp
		.done:
			test r15, r15
			jnz .ok
			lea rdi, [s_no_callers]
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

	cmd_callees:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			mov r12, rdi
			mov r13, rsi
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
			mov r14, rax
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			mov rdi, r14
			call anal.find_func_va
			test rax, rax
			jz .nofunc
			mov rbx, rax            // FuncRec*
			// header
			lea rdi, [s_callees_hdr]
			call io.write_cstr
			mov rdi, qword [rbx + anal.FuncRec.va]
			call io.write_hex64
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rdx, qword [rbx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + anal.FuncRec.name_len]
			call io.write_str
			lea rdi, [s_colon_sp]
			call io.write_cstr
			call io.write_nl
			// scan all calls in module
			mov rdi, qword [rbx + anal.FuncRec.mod]
			call anal.scan_all_calls
			call anal.xref_count
			mov r12, rax
			xor r13d, r13d
		.lp:
			cmp r13, r12
			jae .ok
			mov rdi, r13
			call anal.xref_ptr
			mov r15, rax
			mov rax, qword [r15 + anal.XrefRec.kind]
			cmp rax, anal.XF_CALL
			je .chk_from
			cmp rax, anal.XF_IND
			jne .nx
		.chk_from:
			mov rax, qword [r15 + anal.XrefRec.from_va]
			cmp rax, qword [rbx + anal.FuncRec.va]
			jb .nx
			cmp rax, qword [rbx + anal.FuncRec.end_va]
			jae .nx
			mov rax, qword [r15 + anal.XrefRec.kind]
			cmp rax, anal.XF_IND
			je .ind
			lea rdi, [s_callee_pfx]
			call io.write_cstr
			mov rdi, qword [r15 + anal.XrefRec.to_va]
			call io.write_hex64
			mov rdi, qword [r15 + anal.XrefRec.to_va]
			call anal.find_func_va
			test rax, rax
			jz .c_nofn
			mov qword [rsp + 0], rax
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rcx, qword [rsp + 0]
			mov rdx, qword [rcx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rcx, qword [rsp + 0]
			mov rsi, qword [rcx + anal.FuncRec.name_len]
			call io.write_str
		.c_nofn:
			call io.write_nl
			jmp .nx
		.ind:
			lea rdi, [s_indirect_pfx]
			call io.write_cstr
			mov rdi, qword [r15 + anal.XrefRec.from_va]
			call io.write_hex64
			lea rdi, [s_slot_eq]
			call io.write_cstr
			mov rdi, qword [r15 + anal.XrefRec.to_va]
			call io.write_hex64
			call io.write_nl
		.nx:
			inc r13
			jmp .lp
		.nofunc:
			lea rdi, [s_no_func]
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

	cmd_callgraph:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			// [rsp+0]=mod ptr, [rsp+8]=filter ptr,[16]=filter len
			mov r12, rdi
			mov r13, rsi
			mov qword [rsp + 0], 0
			mov qword [rsp + 8], 0
			mov qword [rsp + 16], 0
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .args_done
			mov r12, rcx
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			call pe.module_find_name
			test rax, rax
			jz .filt
			mov qword [rsp + 0], rax
			jmp .second
		.filt:
			mov qword [rsp + 8], r14
			mov qword [rsp + 16], r15
		.second:
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .args_done
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rdx
		.args_done:
			call anal.reset
			mov rdi, qword [rsp + 0]
			call anal.discover_funcs
			mov rdi, qword [rsp + 0]
			call anal.scan_all_calls
			call anal.func_count
			mov qword [rsp + 32], rax
			xor r13d, r13d
		.flp:
			cmp r13, qword [rsp + 32]
			jae .ok
			mov rdi, r13
			call anal.func_ptr
			mov rbx, rax            // FuncRec
			// module filter
			mov rax, qword [rsp + 0]
			test rax, rax
			jz .fmod_ok
			cmp qword [rbx + anal.FuncRec.mod], rax
			jne .fnx
		.fmod_ok:
			// name filter
			mov rcx, qword [rsp + 16]
			test rcx, rcx
			jz .fprint
			mov rdx, qword [rbx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + anal.FuncRec.name_len]
			mov rdx, qword [rsp + 8]
			mov rcx, qword [rsp + 16]
			call _contains_ci
			test eax, eax
			jz .fnx
		.fprint:
			mov rdi, qword [rbx + anal.FuncRec.va]
			call io.write_hex64
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rdx, qword [rbx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + anal.FuncRec.name_len]
			call io.write_str
			lea rdi, [s_colon_sp]
			call io.write_cstr
			call io.write_nl
			// iterate xrefs
			call anal.xref_count
			mov r14, rax
			xor r15d, r15d
		.xlp:
			cmp r15, r14
			jae .fnx
			mov rdi, r15
			call anal.xref_ptr
			mov r12, rax            // xref; careful r12 held func count! use stack
			// We clobbered r12! save func count elsewhere? Let's use rbx/r13; we'll fix by using local slot.
			mov rax, qword [r12 + anal.XrefRec.kind]
			cmp rax, anal.XF_CALL
			je .xchk
			cmp rax, anal.XF_IND
			jne .xnx
		.xchk:
			mov rax, qword [r12 + anal.XrefRec.from_va]
			cmp rax, qword [rbx + anal.FuncRec.va]
			jb .xnx
			cmp rax, qword [rbx + anal.FuncRec.end_va]
			jae .xnx
			mov rax, qword [r12 + anal.XrefRec.kind]
			cmp rax, anal.XF_IND
			je .xind
			lea rdi, [s_calls_pfx]
			call io.write_cstr
			mov rdi, qword [r12 + anal.XrefRec.to_va]
			call io.write_hex64
			mov rdi, qword [r12 + anal.XrefRec.to_va]
			call anal.find_func_va
			test rax, rax
			jz .xf_nl
			mov qword [rsp + 24], rax
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rcx, qword [rsp + 24]
			mov rdx, qword [rcx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rcx, qword [rsp + 24]
			mov rsi, qword [rcx + anal.FuncRec.name_len]
			call io.write_str
		.xf_nl:
			call io.write_nl
			jmp .xnx
		.xind:
			lea rdi, [s_indirect_pfx]
			call io.write_cstr
			mov rdi, qword [r12 + anal.XrefRec.from_va]
			call io.write_hex64
			lea rdi, [s_slot_eq]
			call io.write_cstr
			mov rdi, qword [r12 + anal.XrefRec.to_va]
			call io.write_hex64
			call io.write_nl
		.xnx:
			inc r15
			jmp .xlp
		.fnx:
			inc r13
			jmp .flp
		.ok:
			xor eax, eax
		end
		ret

	cmd_cfg:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[160]), align 16
			mov r12, rdi
			mov r13, rsi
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
			mov r14, rax
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			mov rdi, r14
			call anal.find_func_va
			test rax, rax
			jz .no_func
			mov rbx, rax            // FuncRec
			mov rdi, qword [rbx + anal.FuncRec.va]
			mov rsi, qword [rbx + anal.FuncRec.end_va]
			mov rdx, qword [rbx + anal.FuncRec.mod]
			call anal.cfg_build
			// header
			lea rdi, [s_cfg_hdr]
			call io.write_cstr
			mov rdi, qword [rbx + anal.FuncRec.va]
			call io.write_hex64
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rdx, qword [rbx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + anal.FuncRec.name_len]
			call io.write_str
			lea rdi, [s_lp]
			call io.write_cstr
			mov rdi, qword [rbx + anal.FuncRec.va]
			call io.write_hex64
			lea rdi, [s_dots]
			call io.write_cstr
			mov rdi, qword [rbx + anal.FuncRec.end_va]
			call io.write_hex64
			lea rdi, [s_rp]
			call io.write_cstr
			lea rdi, [s_colon_sp]
			call io.write_cstr
			call io.write_nl
			jmp .print_blocks
		.no_func:
			// build from target itself
			mov rdi, r14
			xor esi, esi
			xor edx, edx
			call anal.cfg_build
			lea rdi, [s_cfg_hdr]
			call io.write_cstr
			mov rdi, r14
			call io.write_hex64
			lea rdi, [s_colon_sp]
			call io.write_cstr
			call io.write_nl
		.print_blocks:
			call anal.cfg_count
			mov r12, rax
			xor r13d, r13d
		.blp:
			cmp r13, r12
			jae .ok
			mov rdi, r13
			call anal.cfg_ptr
			mov rbx, rax
			lea rdi, [s_block]
			call io.write_cstr
			mov rdi, qword [rbx + anal.BlockRec.start]
			call io.write_hex64
			lea rdi, [s_dots]
			call io.write_cstr
			mov rdi, qword [rbx + anal.BlockRec.end_va]
			call io.write_hex64
			lea rdi, [s_insns_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.BlockRec.insn_count]
			call io.write_dec64
			lea rdi, [s_term_eq]
			call io.write_cstr
			mov edi, dword [rbx + anal.BlockRec.term]
			call _term_name
			mov rdi, rax
			call io.write_cstr
			lea rdi, [s_succ_eq]
			call io.write_cstr
			// print succ list
			mov r14, qword [rbx + anal.BlockRec.nsucc]
			test r14, r14
			jnz .has_succ
			lea rdi, [s_empty_tbl]
			call io.write_cstr
			jmp .succ_done
		.has_succ:
			cmp qword [rbx + anal.BlockRec.term], anal.BT_SWITCH
			je .switch_succ
			mov rdi, qword [rbx + anal.BlockRec.succ1]
			call io.write_hex64
			cmp r14, 2
			jb .succ_done
			lea rdi, [s_comma]
			call io.write_cstr
			mov rdi, qword [rbx + anal.BlockRec.succ2]
			call io.write_hex64
			jmp .succ_done
		.switch_succ:
			xor r15d, r15d
		.sw_lp:
			cmp r15, r14
			jae .succ_done
			test r15, r15
			jz .sw_noc
			lea rdi, [s_comma]
			call io.write_cstr
		.sw_noc:
			mov rdi, rbx
			mov rsi, r15
			call anal.block_table_target
			mov rdi, rax
			call io.write_hex64
			inc r15
			jmp .sw_lp
		.succ_done:
			cmp qword [rbx + anal.BlockRec.term], anal.BT_SWITCH
			jne .bl_nl
			lea rdi, [s_table_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.BlockRec.table_va]
			call io.write_hex64
			lea rdi, [s_targets_eq]
			call io.write_cstr
			mov r14, qword [rbx + anal.BlockRec.table_n]
			xor r15d, r15d
		.tgt_lp:
			cmp r15, r14
			jae .bl_nl
			test r15, r15
			jz .tgt_noc
			lea rdi, [s_comma]
			call io.write_cstr
		.tgt_noc:
			mov rdi, rbx
			mov rsi, r15
			call anal.block_table_target
			mov rdi, rax
			call io.write_hex64
			inc r15
			jmp .tgt_lp
		.bl_nl:
			call io.write_nl
			inc r13
			jmp .blp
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

	_term_name:
		cmp edi, anal.BT_RET
		je .ret
		cmp edi, anal.BT_JMP
		je .jmp
		cmp edi, anal.BT_JCC
		je .jcc
		cmp edi, anal.BT_CALL
		je .call
		cmp edi, anal.BT_SWITCH
		je .sw
		cmp edi, anal.BT_JMP_IND
		je .jind
		cmp edi, anal.BT_END
		je .endn
		cmp edi, anal.BT_INVALID
		je .inv
		lea rax, [s_t_other]
		ret
	.ret: lea rax, [s_t_ret]
	ret
	.jmp: lea rax, [s_t_jmp]
	ret
	.jcc: lea rax, [s_t_jcc]
	ret
	.call: lea rax, [s_t_call]
	ret
	.sw: lea rax, [s_t_switch]
	ret
	.jind: lea rax, [s_t_jmpind]
	ret
	.endn: lea rax, [s_t_end]
	ret
	.inv: lea rax, [s_t_invalid]
	ret

	cmd_vtables:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			// [rsp+0]=mod ptr
			mov r12, rdi
			mov r13, rsi
			mov qword [rsp + 0], 0
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .go
			mov rdi, rax
			mov rsi, rdx
			call pe.module_find_name
			mov qword [rsp + 0], rax
		.go:
			call anal.reset
			xor edi, edi
			call anal.discover_funcs
			mov rdi, qword [rsp + 0]
			call anal.scan_vtables
			call anal.vtable_count
			mov r12, rax
			test r12, r12
			jnz .have
			lea rdi, [s_vt_none]
			call io.write_cstr
			jmp .ok
		.have:
			xor r13d, r13d
		.vlp:
			cmp r13, r12
			jae .ok
			mov rdi, r13
			call anal.vtable_ptr
			mov rbx, rax
			lea rdi, [s_vt_hdr]
			call io.write_cstr
			mov rdi, qword [rbx + anal.VtableRec.table_va]
			call io.write_hex64
			lea rdi, [s_vt_count]
			call io.write_cstr
			mov rdi, qword [rbx + anal.VtableRec.count]
			call io.write_dec64
			lea rdi, [s_vt_width]
			call io.write_cstr
			mov rdi, qword [rbx + anal.VtableRec.width]
			call io.write_dec64
			lea rdi, [s_sec_eq]
			call io.write_cstr
			mov rdi, qword [rbx + anal.VtableRec.mod]
			mov rsi, qword [rbx + anal.VtableRec.sec_idx]
			call _print_sec_name
			call io.write_nl
			xor r14d, r14d
			mov r15, qword [rbx + anal.VtableRec.count]
		.ent_lp:
			cmp r14, r15
			jae .vlp_nx
			mov rax, qword [rbx + anal.VtableRec.file_off]
			mov rcx, qword [rbx + anal.VtableRec.width]
			imul rcx, r14
			add rax, rcx
			mov rdx, qword [rbx + anal.VtableRec.mod]
			mov rdx, qword [rdx + pe.ModuleEntry.image_file]
			add rdx, rax
			mov rax, qword [rbx + anal.VtableRec.width]
			cmp rax, 4
			jne .ent64
			mov eax, dword [rdx]
			jmp .ent_val
		.ent64:
			mov rax, qword [rdx]
		.ent_val:
			mov qword [rsp + 8], rax
			lea rdi, [s_vt_ent]
			call io.write_cstr
			mov rdi, r14
			call io.write_dec64
			lea rdi, [s_vt_ent2]
			call io.write_cstr
			mov rdi, qword [rsp + 8]
			call io.write_hex64
			mov rdi, qword [rsp + 8]
			call anal.find_func_va
			test rax, rax
			jz .ent_nl
			mov qword [rsp + 16], rax
			lea rdi, [s_str_sp]
			call io.write_cstr
			mov rcx, qword [rsp + 16]
			mov rdx, qword [rcx + anal.FuncRec.name_off]
			call anal.arena_base
			add rax, rdx
			mov rdi, rax
			mov rcx, qword [rsp + 16]
			mov rsi, qword [rcx + anal.FuncRec.name_len]
			call io.write_str
		.ent_nl:
			call io.write_nl
			inc r14
			jmp .ent_lp
		.vlp_nx:
			inc r13
			jmp .vlp
		.ok:
			xor eax, eax
		end
		ret

	cmd_analysis:
		frame save rbx, r12, r13, r14, r15, align 16
			mov r12, rdi
			mov r13, rsi
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_clear]
			call cmn.tok_is
			test rax, rax
			jnz .do_clear
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_status]
			call cmn.tok_is
			test rax, rax
			jz .usage
			// status
			lea rdi, [s_info_pfx]
			call io.write_cstr
			call anal.str_count
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_info_funcs]
			call io.write_cstr
			call anal.func_count
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_info_xrefs]
			call io.write_cstr
			call anal.xref_count
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_info_blocks]
			call io.write_cstr
			call anal.cfg_count
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_info_vtabs]
			call io.write_cstr
			call anal.vtable_count
			mov rdi, rax
			call io.write_dec64
			call io.write_nl
			jmp .ok
		.do_clear:
			call anal.reset
			call treg.reset
			lea rdi, [s_cleared]
			call io.write_cstr
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret
end
end
