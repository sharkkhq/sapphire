// tools/defogger/commands/annot.asm — annotations, output format, and session transcript CLI commands
// Regions: bss, rodata, text

import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "defogger/api/types.asm" as kapi
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/pe.asm" as pe
import "defogger/core/offline.asm" as offl
import "defogger/core/abi.asm" as abi
import "defogger/core/annot.asm" as annot
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/types.asm" as ctypes


FMT_TEXT = 0
FMT_JSON = 1
FMT_TSV  = 2

region bss, nobits, align=16
if_arch x86_64
	g_auto_path:  reserve u8[512], align=16
	g_auto_valid: reserve u32, align=4
end
end

region rodata, align=8
if_arch x86_64
	s_c_save:      byte "save", 0
	s_c_load:      byte "load", 0
	s_c_list:      byte "list", 0
	s_c_clear:     byte "clear", 0
	s_c_add:       byte "add", 0
	s_c_del:       byte "del", 0
	s_c_delete:    byte "delete", 0
	s_c_start:     byte "start", 0
	s_c_stop:      byte "stop", 0
	s_c_status:    byte "status", 0
	s_c_text:      byte "text", 0
	s_c_json:      byte "json", 0
	s_c_tsv:       byte "tsv", 0
	s_hdr:         byte "DEFOGGER_TRANSCRIPT v1", 10, 0
	s_tgt_pfx:     byte "# target: os=linux bitness=", 0
	s_abi_pfx:     byte " abi=", 0
	s_mode_pfx:    byte " mode=", 0
	s_pid_pfx:     byte " pid=", 0
	s_wine_pfx:    byte " wine=", 0
	s_compat_pfx:  byte " compat32=", 0
	s_nl:          byte 10
	s_live:        byte "live", 0
	s_offline:     byte "offline", 0
	s_idle:        byte "idle", 0
	s_mod_pfx:     byte "# module: base=", 0
	s_size_pfx:    byte " size=", 0
	s_modfmt_pfx:  byte " format=", 0
	s_path_pfx:    byte " path=", 0
	s_cmd_pfx:     byte "# CMD: ", 0
	s_scr_pfx:     byte "# script: ", 0
	s_kscr_pfx:    byte "# kscript: ", 0
	s_no_mods:     byte "no modules loaded", 0
	s_syn_mkd:     byte " -> ", 0
	s_renamed:     byte "renamed ", 0
	s_comm_pfx:    byte "commented ", 0
	s_saved:       byte "saved ", 0
	s_annot_word:  byte " annotations to ", 0
	s_loaded:      byte "loaded ", 0
	s_from_word:   byte " annotations from ", 0
	s_bmk_added:   byte "bookmark ", 0
	s_bmk_at:      byte " at ", 0
	s_bmk_del:     byte "deleted bookmark ", 0
	s_bmk_nf:      byte "error: bookmark not found\n", 0
	s_no_bmks:     byte "no bookmarks\n", 0
	s_tr_started:  byte "transcript started: ", 0
	s_tr_stopped:  byte "transcript stopped: ", 0
	s_tr_active:   byte "transcript: active ", 0
	s_tr_off:      byte "transcript: off\n", 0
	s_tr_err:      byte "error: failed to open transcript file\n", 0
	s_err_annot:   byte "error: invalid annot arguments (save|load|list|clear <path>)\n", 0
	s_fmtout_pfx:  byte "fmt: ", 0
	s_err_fmt:     byte "error: unknown format (use text|json|tsv)\n", 0
	s_fmt_json_out: byte "{\"fmt\":\"json\"}", 0
	s_fmt_tsv_out: byte "fmt\ttsv", 0
	s_err_sym:     byte "error: unknown address or symbol\n", 0
	s_dot_notes:   byte ".defogger.notes", 0
	s_dot_notes2:  byte ".notes", 0
	s_c_noan:      byte "no annotations\n", 0
	s_annot_hdr:   byte "annotations: ", 0
	s_annot_sym:   byte " SYM=", 0
	s_annot_cmt:   byte " CMT=", 0
	s_annot_bmk:   byte " BMK=", 0
	s_annot_type:  byte " TYPE=", 0
	s_at:          byte " at ", 0
	s_colon_sp:    byte ": ", 0
	s_sp:          byte " ", 0
	s_lp:          byte " (", 0
	s_rp:          byte ")", 0
	s_plus:        byte "+", 0
	s_slash_x:     byte "x", 0
	s_text:        byte "text", 0
	s_json:        byte "json", 0
	s_tsv:         byte "tsv", 0
	s_k_pe32:      byte "PE32", 0
	s_k_pe32p:     byte "PE32+", 0
	s_k_elf32:     byte "ELF32", 0
	s_k_elf64:     byte "ELF64", 0
	s_k_unk:       byte "unknown", 0
end
end

if_arch x86_64
	contract _tr_put
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 16
		stack_net 0
	end
	contract _tr_cstr
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 24
		stack_net 0
	end
	contract _fmt_hex
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract _tr_hex
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 56
		stack_net 0
	end
	contract _tr_dec
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 144
		stack_net 0
	end
	contract _kind_name
		inputs    rdi
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract _tr_state
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4480
		stack_net 0
	end
	contract transcript_log_cmd
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4512
		stack_net 0
	end
	contract transcript_log_script
		inputs    rdi, rsi, rdx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract transcript_log_kscript
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract transcript_log_cli
		inputs    rdi, rsi, rdx, rcx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end
	contract _apply_types_from
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1744
		stack_net 0
	end
	contract load_notes_file
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1776
		stack_net 0
	end
	contract auto_load_for_open
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2368
		stack_net 0
	end
	contract autosave_on_exit
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1808
		stack_net 0
	end
	contract auto_notes_path
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract cmd_rename
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 928
		stack_net 0
	end
	contract cmd_comment
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 896
		stack_net 0
	end
	contract cmd_bookmark
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 896
		stack_net 0
	end
	contract cmd_annot
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1824
		stack_net 0
	end
	contract cmd_fmt
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 80
		stack_net 0
	end
	contract cmd_transcript
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 5072
		stack_net 0
	end
end

region text
if_arch x86_64
	_tr_put:
		call io.transcript_raw
		ret

	_tr_cstr:
		frame save rbx, align 16
			mov rbx, rdi
			call str.len
			mov rdi, rbx
			mov rsi, rax
			call io.transcript_raw
		end
		ret

	_fmt_hex:
		// dst=rdi, val=rsi -> rax=18 (0x + 16 lowercase hex)
		mov byte [rdi], '0'
		mov byte [rdi + 1], 'x'
		mov ecx, 16
		mov rax, rsi
	.lp:
		mov rdx, rax
		and edx, 0xf
		cmp edx, 10
		jb .dig
		add edx, 'a' - 10
		jmp .st
	.dig:
		add edx, '0'
	.st:
		mov byte [rdi + rcx + 1], dl
		shr rax, 4
		dec ecx
		jnz .lp
		mov eax, 18
		ret

	_tr_hex:
		frame save rbx, align 16
			sub rsp, 32
			mov rbx, rdi
			mov rsi, rdi
			mov rdi, rsp
			call _fmt_hex
			mov rdi, rsp
			mov esi, 18
			call io.transcript_raw
			add rsp, 32
		end
		ret

	_tr_dec:
		frame save rbx, r12, align 16
			sub rsp, 48
			mov r12, rdi
			mov rdi, rsp
			mov esi, 48
			mov rdx, r12
			call fmt.u64_dec
			test rdx, rdx
			jz .done
			mov rdi, rsp
			mov rsi, rax
			call io.transcript_raw
		.done:
			add rsp, 48
		end
		ret

	_kind_name:
		cmp edi, pe.MOD_PE32
		je .pe32
		cmp edi, pe.MOD_PE32P
		je .pe32p
		cmp edi, pe.MOD_ELF32
		je .elf32
		cmp edi, pe.MOD_ELF64
		je .elf64
		lea rax, [s_k_unk]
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

		// write target metadata + loaded modules to transcript
	_tr_state:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[96]), align 16
			// target line
			lea rdi, [s_tgt_pfx]
			call _tr_cstr
			call cmn.target_x86_bits
			mov rdi, rax
			call _tr_dec
			lea rdi, [s_abi_pfx]
			call _tr_cstr
			mov edi, dword [st.g_abi_mode]
			call abi.name
			mov rdi, rax
			call _tr_cstr
			lea rdi, [s_mode_pfx]
			call _tr_cstr
			cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
			je .offline_chk
			lea rdi, [s_live]
			call _tr_cstr
			jmp .mode_done
		.offline_chk:
			call offl.has_images
			test rax, rax
			jz .idle_m
			lea rdi, [s_offline]
			call _tr_cstr
			jmp .mode_done
		.idle_m:
			lea rdi, [s_idle]
			call _tr_cstr
		.mode_done:
			lea rdi, [s_pid_pfx]
			call _tr_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
			call _tr_dec
			lea rdi, [s_wine_pfx]
			call _tr_cstr
			call cmn.target_is_wine
			mov rdi, rax
			call _tr_dec
			lea rdi, [s_compat_pfx]
			call _tr_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.compat32]
			call _tr_dec
			lea rdi, [s_nl]
			mov eax, 1
			mov rsi, rax
			lea rdi, [s_nl]
			call _tr_put
			// modules
			call offl.module_num
			mov r14, rax
			xor r15d, r15d
		.mod_lp:
			cmp r15, r14
			jae .mod_done
			mov rdi, r15
			call offl.module_at
			test rax, rax
			jz .mod_done
			mov rbx, rax
			lea rdi, [s_mod_pfx]
			call _tr_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.base]
			call _tr_hex
			lea rdi, [s_size_pfx]
			call _tr_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.size]
			call _tr_hex
			lea rdi, [s_modfmt_pfx]
			call _tr_cstr
			mov edi, dword [rbx + pe.ModuleEntry.kind]
			call _kind_name
			mov rdi, rax
			call _tr_cstr
			lea rdi, [s_path_pfx]
			call _tr_cstr
			mov rdi, qword [rbx + pe.ModuleEntry.path]
			mov esi, dword [rbx + pe.ModuleEntry.path_len]
			call io.transcript_raw
			lea rdi, [s_nl]
			mov esi, 1
			call _tr_put
			inc r15
			jmp .mod_lp
		.mod_done:
		end
		ret

	transcript_log_cmd:
		frame save rbx, r12, align 16
			call io.transcript_active
			test rax, rax
			jz .done
			mov rbx, rdi
			mov r12, rsi
			lea rdi, [s_cmd_pfx]
			call _tr_cstr
			mov rdi, rbx
			mov rsi, r12
			call io.transcript_raw
			lea rdi, [s_nl]
			mov esi, 1
			call _tr_put
			call _tr_state
		.done:
		end
		ret

		// transcript_log_script(kind_cstr=rdi, path_ptr=rsi, path_len=rdx)
	transcript_log_script:
		frame save rbx, r12, r13, align 16
			call io.transcript_active
			test rax, rax
			jz .done
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov rdi, rbx
			call _tr_cstr
			mov rdi, r12
			mov rsi, r13
			call io.transcript_raw
			lea rdi, [s_nl]
			mov esi, 1
			call _tr_put
		.done:
		end
		ret

	transcript_log_kscript:
		frame save rbx, r12, align 16
			mov rbx, rdi
			mov r12, rsi
			lea rdi, [s_kscr_pfx]
			mov rsi, rbx
			mov rdx, r12
			call transcript_log_script
		end
		ret

	transcript_log_cli:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov r14, rcx
			call io.transcript_active
			test rax, rax
			jz .done
			lea rdi, [s_scr_pfx]
			mov rsi, rbx
			mov rdx, r12
			call transcript_log_script
			mov rdi, r13
			mov rsi, r14
			call io.transcript_raw
			lea rdi, [s_nl]
			mov esi, 1
			call _tr_put
		.done:
		end
		ret

	_apply_types_from:
		frame save rbx, r12, r13, align 16
			mov r12, rdi
		.lp:
			call annot.count
			cmp r12, rax
			jae .done
			mov rdi, r12
			call annot.entry_at
			test rax, rax
			jz .done
			mov rbx, rax
			cmp dword [rbx + annot.AnnotEntry.kind], annot.ANNOT_TYPE
			jne .nx
			mov rdi, rbx
			call annot.text_ptr
			mov rdi, rax
			mov esi, dword [rbx + annot.AnnotEntry.text_len]
			call ctypes.apply_type_command
		.nx:
			inc r12
			jmp .lp
		.done:
		end
		ret

		// load_notes_file(path_ptr=rdi, path_len=rsi) -> rax=entries loaded (0 if none/error)
	load_notes_file:
		frame save rbx, r12, r13, align 16
			mov r12, rdi
			mov r13, rsi
			call annot.count
			mov rbx, rax                    // start index
			mov rdi, r12
			mov rsi, r13
			call annot.load_file
			mov r12, rax                    // loaded count
			test r12, r12
			jz .none
			mov rdi, rbx
			call _apply_types_from
			mov rax, r12
			jmp .out
		.none:
			xor eax, eax
		.out:
		end
		ret

		// auto_load_for_open(path_ptr=rdi, path_len=rsi) -> rax=loaded count
	auto_load_for_open:
		frame save rbx, r12, r13, r14, locals(buf: u8[544]), align 16
			mov r12, rdi
			mov r13, rsi
			// build "<path>.defogger.notes" in buf
			lea rax, [r13 + 18]
			cmp rax, 530
			jae .skip
			lea rdi, [rsp + 0]
			mov rsi, r12
			mov rdx, r13
			call mem.copy
			lea rdi, [rsp + 0]
			add rdi, r13
			lea rsi, [s_dot_notes]
			mov edx, 16
			call mem.copy
			// save auto path
			lea rdi, [rel g_auto_path]
			lea rsi, [rsp + 0]
			mov rdx, r13
			add rdx, 16
			call mem.copy
			lea rax, [rel g_auto_path]
			add rax, r13
			mov byte [rax + 16], 0
			mov dword [rel g_auto_valid], 1
			// try load primary
			lea rdi, [rsp + 0]
			mov rsi, r13
			add rsi, 16
			call load_notes_file
			test rax, rax
			jnz .ok
			// try "<path>.notes"
			lea rax, [r13 + 8]
			cmp rax, 530
			jae .ok
			lea rdi, [rsp + 0]
			mov rsi, r12
			mov rdx, r13
			call mem.copy
			lea rdi, [rsp + 0]
			add rdi, r13
			lea rsi, [s_dot_notes2]
			mov edx, 6
			call mem.copy
			lea rdi, [rel g_auto_path]
			lea rsi, [rsp + 0]
			mov rdx, r13
			add rdx, 6
			call mem.copy
			lea rax, [rel g_auto_path]
			add rax, r13
			mov byte [rax + 6], 0
			lea rdi, [rsp + 0]
			mov rsi, r13
			add rsi, 6
			call load_notes_file
			jmp .ok
		.skip:
			xor eax, eax
		.ok:
		.out:
		end
		ret

	auto_notes_path:
		cmp dword [rel g_auto_valid], 0
		je .none
		lea rax, [rel g_auto_path]
		ret
	.none:
		xor eax, eax
		ret

	autosave_on_exit:
		frame save rbx, r12, align 16
			cmp dword [rel g_auto_valid], 0
			je .done
			call annot.dirty
			test rax, rax
			jz .done
			lea rdi, [rel g_auto_path]
			call str.len
			lea rdi, [rel g_auto_path]
			mov rsi, rax
			call annot.save_file
		.done:
		end
		ret

		// cmd_rename <addr|sym> <new_name>
	cmd_rename:
		frame save rbx, r12, r13, r14, locals(scratch: u8[32]), align 16
			mov r12, rdi
			mov r13, rsi
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rbx, rcx
			mov rdi, rax
			mov rsi, rdx
			call cmn.resolve_addr
			test rdx, rdx
			jz .bad_sym
			mov r14, rax                    // va
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rdx
			// Reject control bytes (< 0x20) in names to prevent notes injection.
			mov r8, qword [rsp + 0]
			mov r9, qword [rsp + 8]
			xor ecx, ecx
		.chk_ctl:
			cmp rcx, r9
			jae .ctl_ok
			cmp byte [r8 + rcx], 0x20
			jb .usage
			inc rcx
			jmp .chk_ctl
		.ctl_ok:
			mov edi, annot.ANNOT_SYM
			mov rsi, r14
			mov rdx, qword [rsp + 0]
			// rcx still token length? clip.next_tok returns rcx=rest, so use saved len
			mov rcx, qword [rsp + 8]
			call annot.add
			test rax, rax
			jz .usage
			lea rdi, [s_renamed]
			call io.write_cstr
			mov rdi, r14
			call io.write_hex64
			lea rdi, [s_syn_mkd]
			call io.write_cstr
			mov rdi, qword [rsp + 0]
			mov rsi, qword [rsp + 8]
			call io.write_str
			call io.write_nl
			jmp .ok
		.bad_sym:
			lea rdi, [s_err_sym]
			call io.write_cstr
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

		// cmd_comment <addr|sym> <text rest of line>
	cmd_comment:
		frame save rbx, r12, r13, r14, r15, align 16
			mov r12, rdi
			mov r13, rsi
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rbx, rcx                    // rest text start
			mov r14, rax
			mov rdi, rax
			mov rsi, rdx
			call cmn.resolve_addr
			test rdx, rdx
			jz .bad_sym
			mov r15, rax                    // va
			// trim leading ws
		.ws:
			cmp rbx, r13
			jae .usage
			mov al, byte [rbx]
			cmp al, ' '
			je .ws_i
			cmp al, 9
			je .ws_i
			jmp .have
		.ws_i:
			inc rbx
			jmp .ws
		.have:
			mov rdx, r13
			sub rdx, rbx
			// trim trailing \r
			test rdx, rdx
			jz .usage
			cmp byte [rbx + rdx - 1], 13
			jne .trim_sp
			dec rdx
		.trim_sp:
			// strip matching surrounding quotes if present
			cmp rdx, 2
			jb .no_quotes
			mov al, byte [rbx]
			cmp al, 34
			je .chk_qclose
			cmp al, 39
			jne .no_quotes
		.chk_qclose:
			cmp byte [rbx + rdx - 1], al
			jne .no_quotes
			inc rbx
			sub rdx, 2
		.no_quotes:
			// store length in r12 (callee-saved), ptr in rbx
			mov r12, rdx
			// Reject control bytes (< 0x20) in comments to prevent notes line injection.
			xor ecx, ecx
		.chk_ctl:
			cmp rcx, r12
			jae .ctl_ok
			cmp byte [rbx + rcx], 0x20
			jb .usage
			inc rcx
			jmp .chk_ctl
		.ctl_ok:
			mov edi, annot.ANNOT_CMT
			mov rsi, r15
			mov rdx, rbx
			mov rcx, r12
			call annot.add
			test rax, rax
			jz .usage
			lea rdi, [s_comm_pfx]
			call io.write_cstr
			mov rdi, r15
			call io.write_hex64
			lea rdi, [s_colon_sp]
			call io.write_cstr
			mov rdi, rbx
			mov rsi, r12
			call io.write_str
			call io.write_nl
			jmp .ok
		.bad_sym:
			lea rdi, [s_err_sym]
			call io.write_cstr
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

		// cmd_bookmark add <addr|sym> <label> | list | del <label>
	cmd_bookmark:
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
			mov rbx, rcx
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_add]
			call cmn.tok_is
			test rax, rax
			jnz .do_add
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_list]
			call cmn.tok_is
			test rax, rax
			jnz .do_list
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_del]
			call cmn.tok_is
			test rax, rax
			jnz .do_del
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_delete]
			call cmn.tok_is
			test rax, rax
			jnz .do_del
			jmp .usage
		.do_add:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rcx                    // rest
			mov rdi, rax
			mov rsi, rdx
			call cmn.resolve_addr
			test rdx, rdx
			jz .bad_sym
			mov r15, rax                    // va
			mov rdi, r14
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r12, rax                    // label ptr
			mov rbx, rdx                    // label len
			// Reject control bytes (< 0x20) in bookmark labels.
			xor ecx, ecx
		.chk_ctl:
			cmp rcx, rbx
			jae .ctl_ok
			cmp byte [r12 + rcx], 0x20
			jb .usage
			inc rcx
			jmp .chk_ctl
		.ctl_ok:
			mov edi, annot.ANNOT_BMK
			mov rsi, r15
			mov rdx, r12
			mov rcx, rbx
			call annot.add
			test rax, rax
			jz .usage
			lea rdi, [s_bmk_added]
			call io.write_cstr
			mov rdi, r12
			mov rsi, rbx
			call io.write_str
			lea rdi, [s_bmk_at]
			call io.write_cstr
			mov rdi, r15
			call io.write_hex64
			call io.write_nl
			jmp .ok
		.do_list:
			xor r14d, r14d
			xor r15d, r15d
		.lst_lp:
			call annot.count
			cmp r14, rax
			jae .lst_done
			mov rdi, r14
			call annot.entry_at
			test rax, rax
			jz .lst_done
			mov rbx, rax
			cmp dword [rbx + annot.AnnotEntry.kind], annot.ANNOT_BMK
			jne .lst_nx
			inc r15
			lea rdi, [s_bmk_added]
			call io.write_cstr
			mov rdi, rbx
			call annot.text_ptr
			mov rdi, rax
			mov esi, dword [rbx + annot.AnnotEntry.text_len]
			call io.write_str
			lea rdi, [s_bmk_at]
			call io.write_cstr
			mov rdi, rbx
			call annot.eff_va
			mov rdi, rax
			call io.write_hex64
			call io.write_nl
		.lst_nx:
			inc r14
			jmp .lst_lp
		.lst_done:
			test r15, r15
			jnz .ok
			lea rdi, [s_no_bmks]
			call io.write_cstr
			jmp .ok
		.do_del:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r12, rax
			mov rbx, rdx
			mov rdi, r12
			mov rsi, rbx
			call annot.find_bookmark
			test rax, rax
			jz .bmk_nf
			// compute index
			mov r14, rax
			call annot.count
			mov r15, rax
			xor ecx, ecx
		.idx_lp:
			cmp rcx, r15
			jae .bmk_nf
			mov rdi, rcx
			push rcx
			call annot.entry_at
			pop rcx
			cmp rax, r14
			je .found_idx
			inc rcx
			jmp .idx_lp
		.found_idx:
			mov rdi, rcx
			call annot.remove_entry
			lea rdi, [s_bmk_del]
			call io.write_cstr
			mov rdi, r12
			mov rsi, rbx
			call io.write_str
			call io.write_nl
			jmp .ok
		.bmk_nf:
			lea rdi, [s_bmk_nf]
			call io.write_cstr
			jmp .ok
		.bad_sym:
			lea rdi, [s_err_sym]
			call io.write_cstr
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

		// cmd_annot save <path> | load <path> | list | clear
	cmd_annot:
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
			mov rbx, rcx
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_save]
			call cmn.tok_is
			test rax, rax
			jnz .do_save
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_load]
			call cmn.tok_is
			test rax, rax
			jnz .do_load
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_list]
			call cmn.tok_is
			test rax, rax
			jnz .do_list
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_clear]
			call cmn.tok_is
			test rax, rax
			jnz .do_clear
			jmp .usage
		.do_save:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			call annot.save_file
			test rax, rax
			jz .save_err
			lea rdi, [s_saved]
			call io.write_cstr
			call annot.count
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_annot_word]
			call io.write_cstr
			mov rdi, r14
			mov rsi, r15
			call io.write_str
			call io.write_nl
			jmp .ok
		.save_err:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
			jmp .ok
		.do_load:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			call load_notes_file
			test rax, rax
			jz .load_fail
			mov rbx, rax
			lea rdi, [s_loaded]
			call io.write_cstr
			mov rdi, rbx
			call io.write_dec64
			lea rdi, [s_from_word]
			call io.write_cstr
			mov rdi, r14
			mov rsi, r15
			call io.write_str
			call io.write_nl
			jmp .ok
		.load_fail:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
			jmp .ok
		.do_list:
			lea rdi, [s_annot_hdr]
			call io.write_cstr
			lea rdi, [s_annot_sym]
			call io.write_cstr
			mov edi, annot.ANNOT_SYM
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_annot_cmt]
			call io.write_cstr
			mov edi, annot.ANNOT_CMT
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_annot_bmk]
			call io.write_cstr
			mov edi, annot.ANNOT_BMK
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_annot_type]
			call io.write_cstr
			mov edi, annot.ANNOT_TYPE
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			call io.write_nl
			jmp .ok
		.do_clear:
			call annot.reset
			lea rdi, [cmn.s_err_usage]
			// don't print error; print cleared? reuse line
			lea rdi, [s_no_bmks]            // placeholder? use no? better print nothing
			jmp .ok
		.usage:
			lea rdi, [s_err_annot]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

	cmd_fmt:
		frame save rbx, r12, align 16
			call clip.next_tok
			test rdx, rdx
			jz .show
			mov rbx, rax
			mov r12, rdx
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [s_c_text]
			call cmn.tok_is
			test rax, rax
			jnz .set_text
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [s_c_json]
			call cmn.tok_is
			test rax, rax
			jnz .set_json
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [s_c_tsv]
			call cmn.tok_is
			test rax, rax
			jnz .set_tsv
			lea rdi, [s_err_fmt]
			call io.write_cstr
			jmp .fdone
		.set_text:
			mov dword [st.g_out_fmt], FMT_TEXT
			jmp .show
		.set_json:
			mov dword [st.g_out_fmt], FMT_JSON
			jmp .show
		.set_tsv:
			mov dword [st.g_out_fmt], FMT_TSV
		.show:
			mov eax, dword [st.g_out_fmt]
			cmp eax, FMT_JSON
			je .pj
			cmp eax, FMT_TSV
			je .pt
			lea rdi, [s_fmtout_pfx]
			call io.write_cstr
			lea rdi, [s_text]
			call io.write_cstr
			call io.write_nl
			jmp .fdone
		.pj:
			lea rdi, [s_fmt_json_out]
			call io.write_cstr
			call io.write_nl
			jmp .fdone
		.pt:
			lea rdi, [s_fmt_tsv_out]
			call io.write_cstr
			call io.write_nl
		.fdone:
			xor eax, eax
		end
		ret

		// cmd_transcript start <file> | stop | status
	cmd_transcript:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[544]), align 16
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
			lea rdx, [s_c_start]
			call cmn.tok_is
			test rax, rax
			jnz .do_start
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_stop]
			call cmn.tok_is
			test rax, rax
			jnz .do_stop
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_status]
			call cmn.tok_is
			test rax, rax
			jnz .do_status
			jmp .usage
		.do_start:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax
			mov r15, rdx
			cmp r15, 500
			jae .tr_err
			// copy path
			lea rdi, [rsp + 0]
			mov rsi, r14
			mov rdx, r15
			call mem.copy
			lea rdi, [rsp + 0]
			mov rsi, r15
			call io.transcript_open
			test rax, rax
			jz .tr_err
			// write header + state
			lea rdi, [s_hdr]
			call _tr_cstr
			call _tr_state
			lea rdi, [s_tr_started]
			call io.write_cstr
			mov rdi, r14
			mov rsi, r15
			call io.write_str
			call io.write_nl
			jmp .ok
		.do_stop:
			call io.transcript_active
			test rax, rax
			jz .show_off
			call io.transcript_close
			lea rdi, [s_tr_stopped]
			call io.write_cstr
			call io.transcript_path
			mov rdi, rax
			call io.write_cstr
			call io.write_nl
			jmp .ok
		.do_status:
			call io.transcript_active
			test rax, rax
			jz .show_off
			lea rdi, [s_tr_active]
			call io.write_cstr
			call io.transcript_path
			mov rdi, rax
			call io.write_cstr
			call io.write_nl
			jmp .ok
		.show_off:
			lea rdi, [s_tr_off]
			call io.write_cstr
			jmp .ok
		.tr_err:
			lea rdi, [s_tr_err]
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
