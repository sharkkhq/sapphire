// tools/defogger/commands/types.asm — type registry, typed examine (x <Type>, xt) commands
// Regions: bss, rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/pe.asm" as pe
import "defogger/core/types_reg.asm" as treg
import "defogger/core/annot.asm" as annot
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn


struct DecCtx
	indent:   u64
	be:       u64
	name_ptr: u64
	name_len: u64
	off:      u64
end
assert DecCtx.SIZE == 40

struct DecJob
	kind:      u64              // 0=struct-fields,1=field,2=close,3=array-elem
	type_ptr:  u64
	base_addr: u64
	spec_ptr:  u64
	spec_len:  u64
	name_ptr:  u64
	name_len:  u64
	off:       u64
	indent:    u64
	be:        u64
	k:         u64
	depth:     u64
end
assert DecJob.SIZE == 96
assert DecJob.k == 80
assert DecJob.depth == 88

struct DecQueue
	ptr: u64
	len: u64
	cap: u64
end
assert DecQueue.SIZE == 24

region bss, nobits, align=16
if_arch x86_64
	_g_decq: reserve DecQueue, align=16
end
end

region rodata, align=8
if_arch x86_64
	s_c_define:    byte "define", 0
	s_c_list:      byte "list", 0
	s_c_show:      byte "show", 0
	s_c_clear:     byte "clear", 0
	s_c_loadside:  byte "load-sidecar", 0
	s_w_packed:    byte "packed", 0
	s_w_be:        byte "be", 0
	s_define_pfx:  byte "type define ", 0
	s_struct_pfx:  byte "struct ", 0
	s_err_badfield:byte "error: invalid struct field specification\n", 0
	s_err_notype:  byte "error: unknown type\n", 0
	s_err_sidecar: byte "error: failed to read type sidecar\n", 0
	s_no_types:    byte "no types defined\n", 0
	s_defined:     byte "defined type ", 0
	s_size_eq:     byte " size=", 0
	s_fields_eq:   byte " fields=", 0
	s_align_eq:    byte " align=", 0
	s_type_pfx2:   byte "type ", 0
	s_off_eq:      byte "  +0x", 0
	s_off_sp:      byte " off=0x", 0
	s_sz_eq:       byte " size=", 0
	s_ty_eq:       byte " type=", 0
	s_fld_eq:      byte " field=", 0
	s_packed_tok:  byte " packed", 0
	s_be_tok:      byte " be", 0
	s_colon_sp:    byte ": ", 0
	s_arrow:       byte " -> ", 0
	s_eq_sp:       byte " = ", 0
	s_open_brace:  byte " {", 0
	s_close_brace: byte "}", 0
	s_dotdot:      byte "...", 0
	s_bracket_l:   byte " = [", 0
	s_comma_sp:    byte ", ", 0
	s_at_sp:       byte " @ ", 0
	s_cstr_inline: byte "cstr_inline", 0
	s_n_u8: byte "u8", 0
	s_n_i8: byte "i8", 0
	s_n_u16: byte "u16", 0
	s_n_i16: byte "i16", 0
	s_n_u32: byte "u32", 0
	s_n_i32: byte "i32", 0
	s_n_u64: byte "u64", 0
	s_n_i64: byte "i64", 0
	s_n_f32: byte "f32", 0
	s_n_f64: byte "f64", 0
	s_n_ptr32: byte "ptr32", 0
	s_n_ptr64: byte "ptr64", 0
	s_n_ptr: byte "ptr", 0
	s_n_cstr: byte "cstr", 0
	s_n_wstr: byte "wstr", 0
	s_cleared: byte "type registry cleared\n", 0
	s_sidecar_ok: byte "loaded types from sidecar\n", 0
	s_unmapped: byte "<unmapped>", 0
	s_unknown_scalar: byte "?", 0
	s_colon: byte ":", 0
	s_space2: byte "  ", 0
	s_lpar: byte " (", 0
	s_rpar: byte ")", 0
	s_lbracket: byte "[", 0
	s_rbracket: byte "]", 0
	s_job_at:   byte " @ 0x", 0
	s_max_depth:byte "<max-depth>", 0
end
end

if_arch x86_64
	contract _is_delim_byte
		inputs    rdi
		outputs   rax
		clobbers  rax, flags
		stack_max 0
		stack_net 0
	end
	contract _scan_flag_word
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract _do_define
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1664
		stack_net 0
	end
	contract load_sidecar_types
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2432
		stack_net 0
	end
	contract apply_type_command
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1712
		stack_net 0
	end
	contract cmd_type
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2688
		stack_net 0
	end
	contract _print_hex_n
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 88
		stack_net 0
	end
	contract _print_indent
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 80
		stack_net 0
	end
	contract _print_quoted_ascii
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 608
		stack_net 0
	end
	contract _print_quoted_utf16
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 608
		stack_net 0
	end
	contract _spec_eq
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract _parse_dec_span
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, r8, flags
		stack_max 0
		stack_net 0
	end
	contract _read_val
		inputs    rdi, rsi, rdx
		outputs   rax, rdx
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 512
		stack_net 0
	end
	contract _print_preview_cstr
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 800
		stack_net 0
	end
	contract _print_preview_wstr
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 928
		stack_net 0
	end
	contract _print_scalar
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1072
		stack_net 0
	end
	contract _print_field_pre
		inputs    rdi, rsi, rdx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end
	contract print_quoted_ascii
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 616
		stack_net 0
	end
	contract print_quoted_utf16
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 616
		stack_net 0
	end
	contract print_hex_n
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract _decq_reserve
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract _decq_push
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 144
		stack_net 0
	end
	contract _decq_pop
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 144
		stack_net 0
	end
	contract _drain_decode_queue
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1632
		stack_net 0
	end
	contract decode_type_def
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1904
		stack_net 0
	end
	contract decode_type_name
		inputs    rdi, rsi, rdx, rcx, r8
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1952
		stack_net 0
	end
	contract cmd_xt
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2048
		stack_net 0
	end
	contract cmd_x_plain
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2056
		stack_net 0
	end
end

region text
if_arch x86_64
	_is_delim_byte:
		mov eax, edi
		cmp al, ' '
		je .yes
		cmp al, 9
		je .yes
		cmp al, 10
		je .yes
		cmp al, 13
		je .yes
		cmp al, '{'
		je .yes
		cmp al, '}'
		je .yes
		cmp al, ';'
		je .yes
		cmp al, ','
		je .yes
		cmp al, ':'
		je .yes
		xor eax, eax
		ret
	.yes:
		mov eax, 1
		ret

	_scan_flag_word:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi            // start
			mov r12, rsi            // end
			mov r13, rdx            // word
			mov r14, rcx            // wlen
			mov r15, rdi            // pos
		.lp:
			cmp r15, r12
			jae .no
			cmp r15, rbx
			je .lbound_ok
			movzx edi, byte [r15 - 1]
			call _is_delim_byte
			test eax, eax
			jz .nx
		.lbound_ok:
			lea r8, [r15 + r14]
			cmp r8, r12
			ja .nx
			xor r9d, r9d
		.cmp:
			cmp r9, r14
			jae .after
			mov al, byte [r15 + r9]
			cmp al, byte [r13 + r9]
			jne .nx
			inc r9
			jmp .cmp
		.after:
			cmp r8, r12
			jae .yes
			movzx edi, byte [r8]
			call _is_delim_byte
			test eax, eax
			jnz .yes
		.nx:
			inc r15
			jmp .lp
		.yes:
			mov eax, 1
			jmp .out
		.no:
			xor eax, eax
		.out:
		end
		ret

		// _do_define(name_ptr=rdi, name_len=rsi, range_start=rdx, range_end=rcx) -> TypeDef* or 0
	_do_define:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[128]), align 16
			// [rsp+0]=name_ptr,[8]=name_len,[16]=name addr len/ptr for add_field:
			// [16]=fname_ptr,[24]=fname_len,[32]=spec_ptr,[40]=spec_len
			mov qword [rsp + 0], rdi
			mov qword [rsp + 8], rsi
			mov r12, rdx            // range start
			mov r13, rcx            // range end
			// flags
			xor r14d, r14d
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_w_packed]
			mov ecx, 6
			call _scan_flag_word
			test eax, eax
			jz .no_pk
			or r14d, treg.TFLAG_PACKED
		.no_pk:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_w_be]
			mov ecx, 2
			call _scan_flag_word
			test eax, eax
			jz .no_be
			or r14d, treg.TFLAG_BE
		.no_be:
			mov rdi, qword [rsp + 0]
			mov rsi, qword [rsp + 8]
			mov rdx, r14
			call treg.define_begin
			test rax, rax
			jz .fail
			mov r15, rax            // TypeDef*
		.field_lp:
			cmp r12, r13
			jae .ok
			movzx edi, byte [r12]
			cmp dil, '}'
			je .ok
			call _is_delim_byte
			test eax, eax
			jnz .skip_delim
			// field name until ':' or delimiter
			mov rbx, r12            // name start
		.name_lp:
			cmp r12, r13
			jae .name_done
			movzx edi, byte [r12]
			cmp dil, ':'
			je .name_done
			call _is_delim_byte
			test eax, eax
			jnz .name_done
			inc r12
			jmp .name_lp
		.name_done:
			mov rax, r12
			sub rax, rbx            // name len
			test rax, rax
			jz .skip_one
			// skip standalone packed/be flag tokens inside/after field list
			cmp rax, 6
			jne .chk_be_flag
			mov rdi, rbx
			mov esi, 6
			lea rdx, [s_w_packed]
			call _spec_eq
			test eax, eax
			jnz .skip_flag_word
		.chk_be_flag:
			mov rax, r12
			sub rax, rbx
			cmp rax, 2
			jne .not_flag_word
			mov rdi, rbx
			mov esi, 2
			lea rdx, [s_w_be]
			call _spec_eq
			test eax, eax
			jnz .skip_flag_word
		.not_flag_word:
			mov rax, r12
			sub rax, rbx
			mov qword [rsp + 24], rax
			// skip spaces
		.ws1:
			cmp r12, r13
			jae .bad_field
			cmp byte [r12], ' '
			je .ws1_inc
			cmp byte [r12], 9
			je .ws1_inc
			jmp .ws1_done
		.ws1_inc:
			inc r12
			jmp .ws1
		.ws1_done:
			cmp byte [r12], ':'
			jne .bad_field
			inc r12
		.ws2:
			cmp r12, r13
			jae .bad_field
			cmp byte [r12], ' '
			je .ws2_inc
			cmp byte [r12], 9
			je .ws2_inc
			jmp .ws2_done
		.ws2_inc:
			inc r12
			jmp .ws2
		.ws2_done:
			mov rcx, r12            // spec start
		.spec_lp:
			cmp r12, r13
			jae .spec_done
			movzx edi, byte [r12]
			call _is_delim_byte
			test eax, eax
			jnz .spec_done
			inc r12
			jmp .spec_lp
		.spec_done:
			mov rdx, r12
			sub rdx, rcx            // spec len
			test rdx, rdx
			jz .bad_field
			mov qword [rsp + 16], rbx
			mov qword [rsp + 32], rcx
			mov qword [rsp + 40], rdx
			mov rdi, r15
			mov rsi, qword [rsp + 16]
			mov rdx, qword [rsp + 24]
			mov rcx, qword [rsp + 32]
			mov r8, qword [rsp + 40]
			call treg.define_add_field
			test eax, eax
			jz .bad_field
			jmp .field_lp
		.skip_flag_word:
			jmp .field_lp
		.skip_delim:
			inc r12
			jmp .field_lp
		.skip_one:
			inc r12
			jmp .field_lp
		.bad_field:
			lea rdi, [s_err_badfield]
			call io.write_cstr
			xor eax, eax
			jmp .out
		.ok:
			mov rdi, r15
			call treg.define_finish
			cmp rax, -1
			je .fail
			mov rax, r15
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// apply_type_command(text_ptr=rdi, len=rsi) -> rax=TypeDef* or 0
		// Accepts "define Name { ... }" (also "struct Name { ... }").
	apply_type_command:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			lea r12, [rdi + rsi]
			// skip optional "define " or "struct "
			cmp rsi, 7
			jb .try_struct
			cmp byte [rbx], 'd'
			jne .try_struct
			cmp byte [rbx + 6], ' '
			jne .try_struct
			add rbx, 7
			jmp .skip_sp
		.try_struct:
			cmp rsi, 7
			jb .skip_sp
			cmp byte [rbx], 's'
			jne .skip_sp
			cmp byte [rbx + 6], ' '
			jne .skip_sp
			add rbx, 7
		.skip_sp:
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], ' '
			jne .name_start
			inc rbx
			jmp .skip_sp
		.name_start:
			mov r13, rbx
		.name_lp:
			cmp rbx, r12
			jae .have_name
			cmp byte [rbx], ' '
			je .have_name
			cmp byte [rbx], 9
			je .have_name
			inc rbx
			jmp .name_lp
		.have_name:
			mov r14, rbx
			sub r14, r13
			test r14, r14
			jz .fail
			// skip spaces before body
		.sp2:
			cmp rbx, r12
			jae .fail
			cmp byte [rbx], ' '
			jne .call_def
			inc rbx
			jmp .sp2
		.call_def:
			mov rdi, r13
			mov rsi, r14
			mov rdx, rbx
			mov rcx, r12
			call _do_define
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	load_sidecar_types:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[640]), align 16
			// [rsp+0..255]=path cstr (max 255)
			cmp rsi, 255
			jae .fail
			xor ecx, ecx
		.cp:
			cmp rcx, rsi
			jae .cp_dn
			mov al, byte [rdi + rcx]
			mov byte [rsp + rcx], al
			inc rcx
			jmp .cp
		.cp_dn:
			mov byte [rsp + rcx], 0
			lea rdi, [rsp]
			lea rsi, [st.g_script_buf]
			mov edx, 65535
			call io.read_file
			test rdx, rdx
			jz .fail
			lea r12, [st.g_script_buf]
			lea r13, [r12 + rax]
		.line_lp:
			cmp r12, r13
			jae .done
			mov r14, r12
		.eol:
			cmp r12, r13
			jae .eol_found
			cmp byte [r12], 10
			je .eol_found
			inc r12
			jmp .eol
		.eol_found:
			mov r15, r12
			cmp r12, r13
			jae .line_behind
			inc r12
		.line_behind:
			mov rdi, r14
		.trim_lp:
			cmp rdi, r15
			jae .line_lp
			cmp byte [rdi], ' '
			je .trim_nx
			cmp byte [rdi], 9
			je .trim_nx
			jmp .trim_done
		.trim_nx:
			inc rdi
			jmp .trim_lp
		.trim_done:
			mov rax, r15
			sub rax, rdi
			cmp rax, 12
			jb .chk_struct
			mov rsi, rdi
			lea rdx, [s_define_pfx]
			xor ecx, ecx
		.pfx_lp:
			cmp ecx, 12
			jae .do_def_line
			mov al, byte [rsi + rcx]
			cmp al, byte [rdx + rcx]
			jne .chk_struct
			inc ecx
			jmp .pfx_lp
		.chk_struct:
			mov rax, r15
			sub rax, rdi
			cmp rax, 7
			jb .line_lp
			mov rsi, rdi
			lea rdx, [s_struct_pfx]
			xor ecx, ecx
		.pfx_lp2:
			cmp ecx, 7
			jae .do_def_struct
			mov al, byte [rsi + rcx]
			cmp al, byte [rdx + rcx]
			jne .line_lp
			inc ecx
			jmp .pfx_lp2
		.do_def_line:
			add rdi, 12
			jmp .name_parse
		.do_def_struct:
			add rdi, 7
		.name_parse:
		.ns1:
			cmp rdi, r15
			jae .line_lp
			cmp byte [rdi], ' '
			je .ns1_i
			cmp byte [rdi], 9
			je .ns1_i
			jmp .ns1_d
		.ns1_i:
			inc rdi
			jmp .ns1
		.ns1_d:
			mov rbx, rdi
		.ns2:
			cmp rdi, r15
			jae .ns2_d
			movzx eax, byte [rdi]
			cmp al, ' '
			je .ns2_d
			cmp al, 9
			je .ns2_d
			cmp al, '{'
			je .ns2_d
			inc rdi
			jmp .ns2
		.ns2_d:
			mov rsi, rdi
			sub rsi, rbx
			test rsi, rsi
			jz .line_lp
			mov rdx, rdi
			mov rdi, rbx
			mov rcx, r15
			call _do_define
			jmp .line_lp
		.done:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	cmd_type:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[160]), align 16
			mov r12, rdi            // args_ptr
			mov r13, rsi            // args_end
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r14, rax            // subcmd ptr
			mov r15, rdx            // subcmd len
			mov rbx, rcx            // rest
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_define]
			call cmn.tok_is
			test rax, rax
			jnz .do_define
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_list]
			call cmn.tok_is
			test rax, rax
			jnz .do_list
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_show]
			call cmn.tok_is
			test rax, rax
			jnz .do_show
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_clear]
			call cmn.tok_is
			test rax, rax
			jnz .do_clear
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_c_loadside]
			call cmn.tok_is
			test rax, rax
			jnz .do_sidecar
			jmp .usage

		.do_define:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rdx
			mov qword [rsp + 16], rcx
			mov rdi, rax
			mov rsi, rdx
			mov rdx, rcx
			mov rcx, r13
			call _do_define
			test rax, rax
			jz .usage
			mov r14, rax
			// record TYPE annotation (definition text) for persistence
			mov rdx, qword [rsp + 16]       // body rest ptr
			mov rcx, r13
			sub rcx, rdx                    // body len
			jbe .no_rec_type
			// trim leading spaces
		.rt_ws:
			test rcx, rcx
			jz .no_rec_type
			cmp byte [rdx], ' '
			jne .rt_go
			inc rdx
			dec rcx
			jmp .rt_ws
		.rt_go:
			mov rdi, qword [rsp + 0]
			mov rsi, qword [rsp + 8]
			call annot.add_type
		.no_rec_type:
			lea rdi, [s_defined]
			call io.write_cstr
			mov rdi, qword [rsp + 0]
			mov rsi, qword [rsp + 8]
			call io.write_str
			lea rdi, [s_size_eq]
			call io.write_cstr
			mov rdi, qword [r14 + treg.TypeDef.size]
			call io.write_dec64
			lea rdi, [s_fields_eq]
			call io.write_cstr
			mov rdi, qword [r14 + treg.TypeDef.field_count]
			call io.write_dec64
			lea rdi, [s_align_eq]
			call io.write_cstr
			mov rdi, qword [r14 + treg.TypeDef.align]
			call io.write_dec64
			call io.write_nl
			jmp .ok

		.do_list:
			call treg.type_count
			test rax, rax
			jnz .list_have
			lea rdi, [s_no_types]
			call io.write_cstr
			jmp .ok
		.list_have:
			mov r14, rax            // count
			xor r15d, r15d
		.list_lp:
			cmp r15, r14
			jae .ok
			mov rdi, r15
			call treg.type_at
			mov rbx, rax            // TypeDef*
			lea rdi, [s_type_pfx2]
			call io.write_cstr
			mov rdx, qword [rbx + treg.TypeDef.name_off]
			call treg.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + treg.TypeDef.name_len]
			call io.write_str
			lea rdi, [s_size_eq]
			call io.write_cstr
			mov rdi, qword [rbx + treg.TypeDef.size]
			call io.write_dec64
			lea rdi, [s_fields_eq]
			call io.write_cstr
			mov rdi, qword [rbx + treg.TypeDef.field_count]
			call io.write_dec64
			lea rdi, [s_align_eq]
			call io.write_cstr
			mov rdi, qword [rbx + treg.TypeDef.align]
			call io.write_dec64
			test qword [rbx + treg.TypeDef.flags], treg.TFLAG_PACKED
			jz .list_no_pk
			lea rdi, [s_packed_tok]
			call io.write_cstr
		.list_no_pk:
			test qword [rbx + treg.TypeDef.flags], treg.TFLAG_BE
			jz .list_no_be
			lea rdi, [s_be_tok]
			call io.write_cstr
		.list_no_be:
			call io.write_nl
			inc r15
			jmp .list_lp

		.do_show:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rdi, rax
			mov rsi, rdx
			call treg.find
			test rax, rax
			jz .notype
			mov r14, rax            // TypeDef*
			lea rdi, [s_type_pfx2]
			call io.write_cstr
			mov rdx, qword [r14 + treg.TypeDef.name_off]
			call treg.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [r14 + treg.TypeDef.name_len]
			call io.write_str
			lea rdi, [s_size_eq]
			call io.write_cstr
			mov rdi, qword [r14 + treg.TypeDef.size]
			call io.write_dec64
			lea rdi, [s_align_eq]
			call io.write_cstr
			mov rdi, qword [r14 + treg.TypeDef.align]
			call io.write_dec64
			lea rdi, [s_fields_eq]
			call io.write_cstr
			mov rdi, qword [r14 + treg.TypeDef.field_count]
			call io.write_dec64
			call io.write_nl
			xor r15d, r15d
		.show_lp:
			cmp r15, qword [r14 + treg.TypeDef.field_count]
			jae .ok
			mov rdi, r14
			mov rsi, r15
			call treg.field_at
			mov rbx, rax            // TypeField*
			lea rdi, [s_off_sp]
			call io.write_cstr
			mov rdi, qword [rbx + treg.TypeField.offset]
			call io.write_hex32
			lea rdi, [s_sz_eq]
			call io.write_cstr
			mov rdi, qword [rbx + treg.TypeField.size]
			call io.write_dec64
			lea rdi, [s_ty_eq]
			call io.write_cstr
			mov rdx, qword [rbx + treg.TypeField.type_off]
			call treg.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + treg.TypeField.type_len]
			call io.write_str
			lea rdi, [s_fld_eq]
			call io.write_cstr
			mov rdx, qword [rbx + treg.TypeField.name_off]
			call treg.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + treg.TypeField.name_len]
			call io.write_str
			call io.write_nl
			inc r15
			jmp .show_lp

		.do_clear:
			call treg.reset
			lea rdi, [s_cleared]
			call io.write_cstr
			jmp .ok

		.do_sidecar:
			mov rdi, rbx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rdi, rax
			mov rsi, rdx
			call load_sidecar_types
			test rax, rax
			jz .sidecar_err
			lea rdi, [s_sidecar_ok]
			call io.write_cstr
			jmp .ok
		.sidecar_err:
			lea rdi, [s_err_sidecar]
			call io.write_cstr
			jmp .ok
		.notype:
			lea rdi, [s_err_notype]
			call io.write_cstr
			jmp .ok
		.usage:
			lea rdi, [cmn.s_err_usage]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret

		// _print_hex_n(value=rdi, digits=rsi) — "0x" + exactly digits lowercase hex chars
	_print_hex_n:
		sub rsp, 48
		mov byte [rsp], '0'
		mov byte [rsp + 1], 'x'
		xor r8d, r8d            // output index
		mov r9, rsi             // digits
	.lp:
		cmp r8, r9
		jae .done
		mov rax, r9
		dec rax
		sub rax, r8
		shl rax, 2              // shift bits
		mov rcx, rax
		mov rax, rdi
		shr rax, cl
		and eax, 0xf
		cmp eax, 10
		jb .dig
		add eax, 'a' - 10
		jmp .st
	.dig:
		add eax, '0'
	.st:
		mov byte [rsp + 2 + r8], al
		inc r8
		jmp .lp
	.done:
		lea rdi, [rsp]
		lea rsi, [r9 + 2]
		call io.write_str
		add rsp, 48
		ret

		// _print_indent(count=rdi) — print count spaces
	_print_indent:
		frame save rbx, r12, align 16
			mov rbx, rdi
		.lp:
			test rbx, rbx
			je .done
			cmp rbx, 2
			jb .one
			lea rdi, [s_space2]
			mov esi, 2
			call io.write_str
			sub rbx, 2
			jmp .lp
		.one:
			sub rsp, 16
			mov byte [rsp], ' '
			mov rdi, rsp
			mov esi, 1
			call io.write_str
			add rsp, 16
		.done:
		end
		ret

		// _print_quoted_ascii(buf=rdi, len=rsi)
	_print_quoted_ascii:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[512]), align 16
			mov r12, rdi            // src
			mov r13, rsi            // len
			xor r14d, r14d          // out pos
			mov byte [rsp], '"'
			mov r14d, 1
			xor r15d, r15d          // i
		.lp:
			cmp r15, r13
			jae .end
			movzx eax, byte [r12 + r15]
			cmp al, 0x20
			jb .ctrl
			cmp al, 0x7e
			ja .ctrl
			cmp al, '"'
			je .esc
			cmp al, '\\'
			je .esc
			jmp .emit
		.esc:
			cmp r14, 496
			jb .esc_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.esc_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			jmp .emit
		.ctrl:
			cmp al, 10
			je .esc_add
			cmp al, 9
			je .esc_tab
			cmp r14, 496
			jb .hex_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.hex_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			mov byte [rsp + r14], 'x'
			inc r14
			push rax
			shr eax, 4
			and eax, 0xf
			cmp eax, 10
			jb .h1d
			add eax, 'a' - 10
			jmp .h1s
		.h1d:
			add eax, '0'
		.h1s:
			mov byte [rsp + r14], al
			inc r14
			pop rax
			and eax, 0xf
			cmp eax, 10
			jb .h2d
			add eax, 'a' - 10
			jmp .h2s
		.h2d:
			add eax, '0'
		.h2s:
			mov byte [rsp + r14], al
			inc r14
			inc r15
			jmp .lp
		.esc_add:
			cmp r14, 496
			jb .esc_add_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.esc_add_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			mov byte [rsp + r14], 'n'
			inc r14
			inc r15
			jmp .lp
		.esc_tab:
			cmp r14, 496
			jb .esc_tab_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.esc_tab_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			mov byte [rsp + r14], 't'
			inc r14
			inc r15
			jmp .lp
		.emit:
			cmp r14, 496
			jb .emit_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.emit_ok:
			mov byte [rsp + r14], al
			inc r14
			inc r15
			jmp .lp
		.end:
			cmp r14, 496
			jb .end_ok
			lea rdi, [rsp]
			mov rsi, r14
			call io.write_str
			xor r14d, r14d
		.end_ok:
			mov byte [rsp + r14], '"'
			inc r14
			lea rdi, [rsp]
			mov rsi, r14
			call io.write_str
		end
		ret

		// _print_quoted_utf16(buf=rdi, byte_len=rsi)
	_print_quoted_utf16:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[512]), align 16
			mov r12, rdi
			mov r13, rsi
			mov byte [rsp], '"'
			mov r14d, 1
			xor r15d, r15d
		.lp:
			lea rax, [r15 + 1]
			cmp rax, r13
			jae .end
			movzx eax, word [r12 + r15]
			add r15, 2
			test eax, eax
			jz .end
			cmp eax, 0x20
			jb .nonprint
			cmp eax, 0x7e
			ja .nonprint
			cmp al, '"'
			je .esc
			cmp al, '\\'
			je .esc
			jmp .emit
		.esc:
			cmp r14, 496
			jb .esc_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.esc_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			jmp .emit
		.nonprint:
			cmp eax, 10
			je .nl
			cmp eax, 9
			je .tab
			// emit \uXXXX with a..f hex nibbles
			cmp r14, 496
			jb .u_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.u_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			mov byte [rsp + r14], 'u'
			inc r14
			mov ecx, 12
		.u_nib:
			mov rdx, rax
			shr rdx, cl
			and edx, 0xf
			cmp edx, 10
			jb .u_dig
			add edx, 'a' - 10
			jmp .u_st
		.u_dig:
			add edx, '0'
		.u_st:
			mov byte [rsp + r14], dl
			inc r14
			sub ecx, 4
			jns .u_nib
			jmp .lp
		.nl:
			cmp r14, 496
			jb .nl_ok
			lea rdi, [rsp]
			mov rsi, r14
			call io.write_str
			xor r14d, r14d
		.nl_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			mov byte [rsp + r14], 'n'
			inc r14
			jmp .lp
		.tab:
			cmp r14, 496
			jb .tab_ok
			lea rdi, [rsp]
			mov rsi, r14
			call io.write_str
			xor r14d, r14d
		.tab_ok:
			mov byte [rsp + r14], '\\'
			inc r14
			mov byte [rsp + r14], 't'
			inc r14
			jmp .lp
		.emit:
			cmp r14, 496
			jb .emit_ok
			push rax
			mov rdi, rsp
			add rdi, 8
			mov esi, r14d
			call io.write_str
			pop rax
			xor r14d, r14d
		.emit_ok:
			mov byte [rsp + r14], al
			inc r14
			jmp .lp
		.end:
			cmp r14, 496
			jb .end_ok
			lea rdi, [rsp]
			mov rsi, r14
			call io.write_str
			xor r14d, r14d
		.end_ok:
			mov byte [rsp + r14], '"'
			inc r14
			lea rdi, [rsp]
			mov rsi, r14
			call io.write_str
		end
		ret

		// _spec_eq(ptr=rdi, len=rsi, cstr=rdx) -> 1/0
	_spec_eq:
		xor ecx, ecx
	.lp:
		cmp rcx, rsi
		jae .end
		movzx eax, byte [rdx + rcx]
		test al, al
		jz .no
		cmp al, byte [rdi + rcx]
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

		// _parse_dec_span(ptr=rdi, len=rsi) -> (rax=val, rdx=ok)
	_parse_dec_span:
		test rsi, rsi
		jz .fail
		xor eax, eax
		xor ecx, ecx
	.lp:
		cmp rcx, rsi
		jae .ok
		movzx r8d, byte [rdi + rcx]
		cmp r8b, '0'
		jb .fail
		cmp r8b, '9'
		ja .fail
		mov edx, 10
		mul rdx
		test rdx, rdx
		jnz .fail
		sub r8b, '0'
		add rax, r8
		jc .fail
		inc rcx
		jmp .lp
	.ok:
		mov edx, 1
		ret
	.fail:
		xor eax, eax
		xor edx, edx
		ret

		// _read_val(addr=rdi, width=rsi, be=rdx) -> (rax=value, rdx=ok)
	_read_val:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi            // addr
			mov r12, rsi            // width
			mov r13, rdx            // be
			sub rsp, 16             // aligned? frame already; dynamic sub 16 keeps alignment
			mov rdi, rbx
			mov rsi, rsp
			mov rdx, r12
			call cmn.read_va
			cmp rax, r12
			jb .fail
			xor eax, eax
			xor ecx, ecx
			test r13, r13
			jnz .be_lp
			// little endian: bytes from high to low
			mov r8, r12
		.le_lp:
			test r8, r8
			jz .done
			dec r8
			shl rax, 8
			movzx r9d, byte [rsp + r8]
			or rax, r9
			jmp .le_lp
		.be_lp:
			cmp rcx, r12
			jae .done
			shl rax, 8
			movzx r9d, byte [rsp + rcx]
			or rax, r9
			inc rcx
			jmp .be_lp
		.done:
			mov edx, 1
			add rsp, 16
			jmp .out
		.fail:
			xor eax, eax
			xor edx, edx
			add rsp, 16
		.out:
		end
		ret

		// _print_preview_cstr(ptr=rdi) — if readable printable text, print ' -> "..."'
	_print_preview_cstr:
		frame save rbx, r12, r13, locals(buf: u8[160]), align 16
			mov rbx, rdi
			test rbx, rbx
			jz .done
			mov rdi, rbx
			lea rsi, [rsp]
			mov edx, 128
			call cmn.read_va
			test rax, rax
			jle .done
			mov r12, rax            // got
			// require first byte printable
			movzx eax, byte [rsp]
			cmp al, 0x20
			jb .done
			cmp al, 0x7e
			ja .done
			// find NUL or len
			xor r13d, r13d
		.scan:
			cmp r13, r12
			jae .trunc
			cmp byte [rsp + r13], 0
			je .found
			inc r13
			jmp .scan
		.found:
			lea rdi, [s_arrow]
			call io.write_cstr
			lea rdi, [rsp]
			mov rsi, r13
			call _print_quoted_ascii
			jmp .done
		.trunc:
			lea rdi, [s_arrow]
			call io.write_cstr
			lea rdi, [rsp]
			mov rsi, r13
			call _print_quoted_ascii
			lea rdi, [s_dotdot]
			call io.write_cstr
		.done:
		end
		ret

		// _print_preview_wstr(ptr=rdi)
	_print_preview_wstr:
		frame save rbx, r12, r13, locals(buf: u8[288]), align 16
			mov rbx, rdi
			test rbx, rbx
			jz .done
			mov rdi, rbx
			lea rsi, [rsp]
			mov edx, 256
			call cmn.read_va
			test rax, rax
			jle .done
			mov r12, rax
			movzx eax, word [rsp]
			cmp eax, 0x20
			jb .done
			cmp eax, 0x7e
			ja .done
			xor r13d, r13d
		.scan:
			lea rax, [r13 + 1]
			cmp rax, r12
			jae .trunc
			cmp word [rsp + r13], 0
			je .found
			add r13, 2
			jmp .scan
		.found:
			lea rdi, [s_arrow]
			call io.write_cstr
			lea rdi, [rsp]
			mov rsi, r13
			call _print_quoted_utf16
			jmp .done
		.trunc:
			lea rdi, [s_arrow]
			call io.write_cstr
			lea rdi, [rsp]
			mov rsi, r13
			call _print_quoted_utf16
			lea rdi, [s_dotdot]
			call io.write_cstr
		.done:
		end
		ret

		// _print_scalar(ctx=rdi, spec= rsi, slen=rdx, addr=rcx)
	_print_scalar:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[96]), align 16
			mov rbx, rdi            // ctx
			mov r12, rsi            // spec
			mov r13, rdx            // slen
			mov r14, rcx            // addr
			mov r15, qword [rbx + DecCtx.be]
			// integers: u8 i8 u16 i16 u32 i32 u64 i64
		.chk_u8:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_u8]
			call _spec_eq
			test eax, eax
			jz .chk_i8
			mov r15d, 1
			jmp .int8_unsigned
		.chk_i8:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_i8]
			call _spec_eq
			test eax, eax
			jz .chk_u16
			mov r15d, 1
			jmp .int8_signed
		.chk_u16:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_u16]
			call _spec_eq
			test eax, eax
			jz .chk_i16
			mov r15d, 2
			jmp .int16_unsigned
		.chk_i16:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_i16]
			call _spec_eq
			test eax, eax
			jz .chk_u32
			mov r15d, 2
			jmp .int16_signed
		.chk_u32:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_u32]
			call _spec_eq
			test eax, eax
			jz .chk_i32
			mov r15d, 4
			jmp .int32_unsigned
		.chk_i32:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_i32]
			call _spec_eq
			test eax, eax
			jz .chk_u64
			mov r15d, 4
			jmp .int32_signed
		.chk_u64:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_u64]
			call _spec_eq
			test eax, eax
			jz .chk_i64
			mov r15d, 8
			jmp .int64_unsigned
		.chk_i64:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_i64]
			call _spec_eq
			test eax, eax
			jz .chk_f32
			mov r15d, 8
			jmp .int64_signed
		.chk_f32:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_f32]
			call _spec_eq
			test eax, eax
			jz .chk_f64
			mov r15d, 4
			jmp .float4
		.chk_f64:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_f64]
			call _spec_eq
			test eax, eax
			jz .chk_ptr32
			mov r15d, 8
			jmp .float8
		.chk_ptr32:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_ptr32]
			call _spec_eq
			test eax, eax
			jz .chk_ptr64
			mov r15d, 4
			jmp .pointer
		.chk_ptr64:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_ptr64]
			call _spec_eq
			test eax, eax
			jz .chk_ptr
			mov r15d, 8
			jmp .pointer
		.chk_ptr:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_ptr]
			call _spec_eq
			test eax, eax
			jz .chk_cstr
			call treg.ptr_size
			mov r15, rax
			jmp .pointer
		.chk_cstr:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_cstr]
			call _spec_eq
			test eax, eax
			jz .chk_wstr
			call treg.ptr_size
			mov r15, rax
			jmp .cstr
		.chk_wstr:
			mov rdi, r12
			mov rsi, r13
			lea rdx, [s_n_wstr]
			call _spec_eq
			test eax, eax
			jz .unknown
			call treg.ptr_size
			mov r15, rax
			jmp .wstr

		.int8_unsigned:
			mov rdi, r14
			mov esi, 1
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 2
			call _print_hex_n
			jmp .done
		.int8_signed:
			mov rdi, r14
			mov esi, 1
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			movzx edi, al
			mov esi, 2
			call _print_hex_n
			// decimal signed
			lea rdi, [s_lpar]
			call io.write_cstr
			mov rdi, r14
			mov esi, 1
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			movsx rdi, al
			call io.write_i64
			lea rdi, [s_rpar]
			call io.write_cstr
			jmp .done
		.int16_unsigned:
			mov rdi, r14
			mov esi, 2
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 4
			call _print_hex_n
			jmp .done
		.int16_signed:
			mov rdi, r14
			mov esi, 2
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 4
			call _print_hex_n
			lea rdi, [s_lpar]
			call io.write_cstr
			mov rdi, r14
			mov esi, 2
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			movsx rdi, ax
			call io.write_i64
			lea rdi, [s_rpar]
			call io.write_cstr
			jmp .done
		.int32_unsigned:
			mov rdi, r14
			mov esi, 4
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 8
			call _print_hex_n
			jmp .done
		.int32_signed:
			mov rdi, r14
			mov esi, 4
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 8
			call _print_hex_n
			lea rdi, [s_lpar]
			call io.write_cstr
			mov rdi, r14
			mov esi, 4
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			movsxd rdi, eax
			call io.write_i64
			lea rdi, [s_rpar]
			call io.write_cstr
			jmp .done
		.int64_unsigned:
			mov rdi, r14
			mov esi, 8
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 16
			call _print_hex_n
			jmp .done
		.int64_signed:
			mov rdi, r14
			mov esi, 8
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 16
			call _print_hex_n
			lea rdi, [s_lpar]
			call io.write_cstr
			mov rdi, r14
			mov esi, 8
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			mov rdi, rax
			call io.write_i64
			lea rdi, [s_rpar]
			call io.write_cstr
			jmp .done
		.float4:
			mov rdi, r14
			mov esi, 4
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 8
			call _print_hex_n
			jmp .done
		.float8:
			mov rdi, r14
			mov esi, 8
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov rdi, rax
			mov esi, 16
			call _print_hex_n
			jmp .done
		.pointer:
			mov rdi, r14
			mov rsi, r15
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov r15, rax
			test r15, r15
			jz .ptr_zero
			mov rdi, r15
			mov esi, 16
			mov rax, r15
			shr rax, 32
			test rax, rax
			jnz .ptr_do
			mov esi, 8
			jmp .ptr_do
		.ptr_zero:
			mov edi, 0
			mov esi, 16
		.ptr_do:
			call _print_hex_n
			test r15, r15
			jz .done
			mov rdi, r15
			call pe.write_va_sym
			mov rdi, r15
			call _print_preview_cstr
			jmp .done
		.cstr:
			mov rdi, r14
			mov rsi, r15
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov r15, rax
			mov rdi, r15
			mov esi, 16
			call _print_hex_n
			test r15, r15
			jz .done
			mov rdi, r15
			call _print_preview_cstr
			jmp .done
		.wstr:
			mov rdi, r14
			mov rsi, r15
			mov rdx, qword [rbx + DecCtx.be]
			call _read_val
			test rdx, rdx
			jz .unmapped
			mov r15, rax
			mov rdi, r15
			mov esi, 16
			call _print_hex_n
			test r15, r15
			jz .done
			mov rdi, r15
			call _print_preview_wstr
			jmp .done
		.unmapped:
			lea rdi, [s_unmapped]
			call io.write_cstr
			jmp .done
		.unknown:
			lea rdi, [s_unknown_scalar]
			call io.write_cstr
		.done:
			xor eax, eax
		end
		ret

		// _print_field_pre(ctx=rdi, spec=rsi, slen=rdx)
	_print_field_pre:
		frame save rbx, r12, r13, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov rdi, qword [rbx + DecCtx.indent]
			call _print_indent
			lea rdi, [s_off_eq]
			call io.write_cstr
			mov rdi, qword [rbx + DecCtx.off]
			cmp rdi, 255
			ja .wide_off
			call io.write_hex8
			jmp .off_done
		.wide_off:
			call io.write_hex32
		.off_done:
			lea rdi, [s_colon_sp]
			call io.write_cstr
			mov rdi, qword [rbx + DecCtx.name_ptr]
			mov rsi, qword [rbx + DecCtx.name_len]
			call io.write_str
			lea rdi, [s_colon_sp]
			call io.write_cstr
			mov rdi, r12
			mov rsi, r13
			call io.write_str
		end
		ret

		// public wrappers for shared escaped string printing
	print_quoted_ascii:
		call _print_quoted_ascii
		ret
	print_quoted_utf16:
		call _print_quoted_utf16
		ret
	print_hex_n:
		call _print_hex_n
		ret

		// ============================================================================
		// Iterative type decoder (explicit DecJob work stack; no recursion)
		// ============================================================================
	_decq_reserve:
		frame save rbx, r12, r13, r14, align 16
			mov r12, rdi            // need bytes
			mov r13, qword [_g_decq + DecQueue.cap]
			cmp r12, r13
			jbe .ok
			mov r14, r13
			test r14, r14
			jnz .grow
			mov r14d, 4096
		.grow:
			cmp r14, r12
			jae .round
			test r14, r14
			js .fail
			shl r14, 1
			jmp .grow
		.round:
			add r14, 4095
			jc .fail
			and r14, -4096
			mov rdi, qword [_g_decq + DecQueue.ptr]
			test rdi, rdi
			jnz .remap
			mov rdi, r14
			mov esi, sys.PROT_READ | sys.PROT_WRITE
			call linux.mmap_anon
			test rax, rax
			js .fail
			mov qword [_g_decq + DecQueue.ptr], rax
			mov qword [_g_decq + DecQueue.cap], r14
			mov eax, 1
			jmp .out
		.remap:
			mov rsi, qword [_g_decq + DecQueue.cap]
			mov rdx, r14
			mov ecx, sys.MREMAP_MAYMOVE
			call linux.mremap
			test rax, rax
			js .fail
			mov qword [_g_decq + DecQueue.ptr], rax
			mov qword [_g_decq + DecQueue.cap], r14
		.ok:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// _decq_push(job=rdi) -> rax=1/0
	_decq_push:
		frame save rbx, r12, r13, align 16
			mov rbx, rdi
			mov r12, qword [_g_decq + DecQueue.len]
			lea rax, [r12 + 1]
			imul rax, DecJob.SIZE
			mov rdi, rax
			call _decq_reserve
			test eax, eax
			jz .fail
			mov rax, qword [_g_decq + DecQueue.ptr]
			mov rcx, r12
			imul rcx, DecJob.SIZE
			add rax, rcx
			mov r13, rax
			mov rdi, r13
			mov rsi, rbx
			mov edx, DecJob.SIZE
			call mem.copy
			inc r12
			mov qword [_g_decq + DecQueue.len], r12
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// _decq_pop(out=rdi) -> rax=1/0
	_decq_pop:
		frame save rbx, r12, align 16
			mov rbx, rdi
			mov r12, qword [_g_decq + DecQueue.len]
			test r12, r12
			jz .fail
			dec r12
			mov qword [_g_decq + DecQueue.len], r12
			mov rax, qword [_g_decq + DecQueue.ptr]
			mov rcx, r12
			imul rcx, DecJob.SIZE
			add rax, rcx
			mov rdi, rbx
			mov rsi, rax
			mov edx, DecJob.SIZE
			call mem.copy
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_drain_decode_queue:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[512]), align 16
			// [rsp+0..95]=current job, [rsp+96..191]=push job, [rsp+192..231]=DecCtx,
			// [rsp+232..] scratch slots
		.loop:
			lea rdi, [rsp + 0]
			call _decq_pop
			test eax, eax
			jz .done
			mov rax, qword [rsp + DecJob.kind]
			test rax, rax
			je .kind_struct
			cmp rax, 1
			je .kind_field
			cmp rax, 2
			je .kind_close
			cmp rax, 3
			je .kind_elem
			jmp .loop

		.kind_struct:
			mov rbx, qword [rsp + DecJob.type_ptr]
			mov r12, qword [rsp + DecJob.base_addr]
			mov r13, qword [rsp + DecJob.indent]
			mov r14, qword [rsp + DecJob.be]
			test qword [rbx + treg.TypeDef.flags], treg.TFLAG_BE
			jz .ks_be_ok
			mov r14d, 1
		.ks_be_ok:
			mov r15, qword [rbx + treg.TypeDef.field_count]
		.ks_lp:
			test r15, r15
			jz .loop
			dec r15
			mov rdi, rbx
			mov rsi, r15
			call treg.field_at
			mov qword [rsp + 232], rax      // field ptr
			// build push job at rsp+96
			xor eax, eax
			mov qword [rsp + 96 + 0], rax
			mov qword [rsp + 96 + 8], rax
			mov qword [rsp + 96 + 16], rax
			mov qword [rsp + 96 + 24], rax
			mov qword [rsp + 96 + 32], rax
			mov qword [rsp + 96 + 40], rax
			mov qword [rsp + 96 + 48], rax
			mov qword [rsp + 96 + 56], rax
			mov qword [rsp + 96 + 64], rax
			mov qword [rsp + 96 + 72], rax
			mov qword [rsp + 96 + 80], rax
			mov qword [rsp + 96 + 88], rax
			mov qword [rsp + 96 + DecJob.kind], 1
			mov rcx, qword [rsp + 232]
			mov rdx, qword [rcx + treg.TypeField.type_off]
			call treg.arena_base
			add rax, rdx
			mov qword [rsp + 96 + DecJob.spec_ptr], rax
			mov rcx, qword [rsp + 232]
			mov rax, qword [rcx + treg.TypeField.type_len]
			mov qword [rsp + 96 + DecJob.spec_len], rax
			mov rdx, qword [rcx + treg.TypeField.name_off]
			call treg.arena_base
			add rax, rdx
			mov qword [rsp + 96 + DecJob.name_ptr], rax
			mov rcx, qword [rsp + 232]
			mov rax, qword [rcx + treg.TypeField.name_len]
			mov qword [rsp + 96 + DecJob.name_len], rax
			mov rax, qword [rcx + treg.TypeField.offset]
			mov qword [rsp + 96 + DecJob.off], rax
			add rax, r12
			mov qword [rsp + 96 + DecJob.base_addr], rax
			mov qword [rsp + 96 + DecJob.indent], r13
			mov qword [rsp + 96 + DecJob.be], r14
			mov rax, qword [rsp + DecJob.depth]
			mov qword [rsp + 96 + DecJob.depth], rax
			lea rdi, [rsp + 96]
			call _decq_push
			jmp .ks_lp

		.kind_close:
			mov rdi, qword [rsp + DecJob.indent]
			call _print_indent
			lea rdi, [s_close_brace]
			call io.write_cstr
			call io.write_nl
			jmp .loop

		.kind_elem:
			// [k] @ 0xaddr:
			mov rdi, qword [rsp + DecJob.indent]
			call _print_indent
			lea rdi, [s_lbracket]
			call io.write_cstr
			mov rdi, qword [rsp + DecJob.k]
			call io.write_dec64
			lea rdi, [s_rbracket]
			call io.write_cstr
			lea rdi, [s_job_at]
			call io.write_cstr
			mov rdi, qword [rsp + DecJob.base_addr]
			call io.write_hex64
			lea rdi, [s_colon]
			call io.write_cstr
			call io.write_nl
			// push struct-fields job
			xor eax, eax
			mov qword [rsp + 96 + 0], rax
			mov qword [rsp + 96 + 8], rax
			mov qword [rsp + 96 + 16], rax
			mov qword [rsp + 96 + 24], rax
			mov qword [rsp + 96 + 32], rax
			mov qword [rsp + 96 + 40], rax
			mov qword [rsp + 96 + 48], rax
			mov qword [rsp + 96 + 56], rax
			mov qword [rsp + 96 + 64], rax
			mov qword [rsp + 96 + 72], rax
			mov qword [rsp + 96 + 80], rax
			mov qword [rsp + 96 + 88], rax
			mov qword [rsp + 96 + DecJob.kind], 0
			mov rax, qword [rsp + DecJob.type_ptr]
			mov qword [rsp + 96 + DecJob.type_ptr], rax
			mov rax, qword [rsp + DecJob.base_addr]
			mov qword [rsp + 96 + DecJob.base_addr], rax
			mov rax, qword [rsp + DecJob.indent]
			mov qword [rsp + 96 + DecJob.indent], rax
			mov rax, qword [rsp + DecJob.be]
			mov qword [rsp + 96 + DecJob.be], rax
			mov rax, qword [rsp + DecJob.depth]
			mov qword [rsp + 96 + DecJob.depth], rax
			lea rdi, [rsp + 96]
			call _decq_push
			jmp .loop

		.kind_field:
			// load job fields
			mov r12, qword [rsp + DecJob.spec_ptr]
			mov r13, qword [rsp + DecJob.spec_len]
			// build ctx at rsp+192
			mov rax, qword [rsp + DecJob.indent]
			mov qword [rsp + 192 + DecCtx.indent], rax
			mov rax, qword [rsp + DecJob.be]
			mov qword [rsp + 192 + DecCtx.be], rax
			mov rax, qword [rsp + DecJob.name_ptr]
			mov qword [rsp + 192 + DecCtx.name_ptr], rax
			mov rax, qword [rsp + DecJob.name_len]
			mov qword [rsp + 192 + DecCtx.name_len], rax
			mov rax, qword [rsp + DecJob.off]
			mov qword [rsp + 192 + DecCtx.off], rax
			// cstr_inline?
			cmp r13, 13
			jb .kf_chk_array
			mov rdi, r12
			mov esi, 11
			lea rdx, [s_cstr_inline]
			call _spec_eq
			test eax, eax
			jz .kf_chk_array
			cmp byte [r12 + 11], '['
			jne .kf_chk_array
			cmp byte [r12 + r13 - 1], ']'
			jne .kf_chk_array
			lea rdi, [r12 + 12]
			lea rsi, [r13 - 13]
			call _parse_dec_span
			test rdx, rdx
			jz .kf_chk_array
			mov r15, rax
			test r15, r15
			jz .kf_chk_array
			lea rdi, [rsp + 192]
			mov rsi, r12
			mov rdx, r13
			call _print_field_pre
			lea rdi, [s_eq_sp]
			call io.write_cstr
			mov rcx, r15
			cmp rcx, 160
			jbe .ci_len
			mov ecx, 160
		.ci_len:
			mov qword [rsp + 232], rcx
			mov rdi, qword [rsp + DecJob.base_addr]
			lea rsi, [rsp + 240]
			mov rdx, rcx
			call cmn.read_va
			test rax, rax
			jle .ci_unmapped
			mov r14, rax
			xor ecx, ecx
		.ci_scan:
			cmp rcx, r14
			jae .ci_print
			cmp byte [rsp + 240 + rcx], 0
			je .ci_found
			inc rcx
			jmp .ci_scan
		.ci_found:
			mov r14, rcx
		.ci_print:
			lea rdi, [rsp + 240]
			mov rsi, r14
			call _print_quoted_ascii
			cmp r14, 160
			jb .ci_nl
			cmp r15, 160
			jbe .ci_nl
			lea rdi, [s_dotdot]
			call io.write_cstr
		.ci_nl:
			call io.write_nl
			jmp .loop
		.ci_unmapped:
			lea rdi, [s_unmapped]
			call io.write_cstr
			call io.write_nl
			jmp .loop

		.kf_chk_array:
			cmp r13, 4
			jb .kf_chk_user
			cmp byte [r12 + r13 - 1], ']'
			jne .kf_chk_user
			mov rcx, r13
			dec rcx
		.ka_fb:
			test rcx, rcx
			jz .kf_chk_user
			dec rcx
			cmp byte [r12 + rcx], '['
			je .ka_found
			jmp .ka_fb
		.ka_found:
			test rcx, rcx
			jz .kf_chk_user
			mov qword [rsp + 232], rcx      // base len
			lea rdi, [r12 + rcx + 1]
			mov rsi, r13
			sub rsi, rcx
			sub rsi, 2
			test rsi, rsi
			jz .kf_chk_user
			call _parse_dec_span
			test rdx, rdx
			jz .kf_chk_user
			mov qword [rsp + 240], rax      // N
			test rax, rax
			jz .kf_chk_user
			mov rdi, r12
			mov rsi, qword [rsp + 232]
			call treg.find
			test rax, rax
			jz .ka_scalar
			mov r15, rax                    // base TypeDef
			mov rax, qword [rsp + DecJob.depth]
			inc rax
			mov qword [rsp + 264], rax
			// print header
			lea rdi, [rsp + 192]
			mov rsi, r12
			mov rdx, r13
			call _print_field_pre
			cmp qword [rsp + 264], 64
			jb .ka_not_max
			lea rdi, [s_eq_sp]
			call io.write_cstr
			lea rdi, [s_max_depth]
			call io.write_cstr
			call io.write_nl
			jmp .loop
		.ka_not_max:
			lea rdi, [s_open_brace]
			call io.write_cstr
			call io.write_nl
			// push close job first
			xor eax, eax
			mov qword [rsp + 96 + 0], rax
			mov qword [rsp + 96 + 8], rax
			mov qword [rsp + 96 + 16], rax
			mov qword [rsp + 96 + 24], rax
			mov qword [rsp + 96 + 32], rax
			mov qword [rsp + 96 + 40], rax
			mov qword [rsp + 96 + 48], rax
			mov qword [rsp + 96 + 56], rax
			mov qword [rsp + 96 + 64], rax
			mov qword [rsp + 96 + 72], rax
			mov qword [rsp + 96 + 80], rax
			mov qword [rsp + 96 + 88], rax
			mov qword [rsp + 96 + DecJob.kind], 2
			mov rax, qword [rsp + 264]
			mov qword [rsp + 96 + DecJob.depth], rax
			mov rax, qword [rsp + 192 + DecCtx.indent]
			add rax, 2
			mov qword [rsp + 96 + DecJob.indent], rax
			lea rdi, [rsp + 96]
			call _decq_push
			// push elem jobs reverse
			mov r14, qword [rsp + 240]      // counter k = N
		.ka_push_lp:
			test r14, r14
			jz .loop
			dec r14
			xor eax, eax
			mov qword [rsp + 96 + 0], rax
			mov qword [rsp + 96 + 8], rax
			mov qword [rsp + 96 + 16], rax
			mov qword [rsp + 96 + 24], rax
			mov qword [rsp + 96 + 32], rax
			mov qword [rsp + 96 + 40], rax
			mov qword [rsp + 96 + 48], rax
			mov qword [rsp + 96 + 56], rax
			mov qword [rsp + 96 + 64], rax
			mov qword [rsp + 96 + 72], rax
			mov qword [rsp + 96 + 80], rax
			mov qword [rsp + 96 + 88], rax
			mov qword [rsp + 96 + DecJob.kind], 3
			mov qword [rsp + 96 + DecJob.type_ptr], r15
			mov rax, r14
			imul rax, qword [r15 + treg.TypeDef.size]
			add rax, qword [rsp + DecJob.base_addr]
			mov qword [rsp + 96 + DecJob.base_addr], rax
			mov rax, qword [rsp + 192 + DecCtx.indent]
			add rax, 2
			mov qword [rsp + 96 + DecJob.indent], rax
			mov rax, qword [rsp + 192 + DecCtx.be]
			mov qword [rsp + 96 + DecJob.be], rax
			mov rax, qword [rsp + 264]
			mov qword [rsp + 96 + DecJob.depth], rax
			mov qword [rsp + 96 + DecJob.k], r14
			lea rdi, [rsp + 96]
			call _decq_push
			jmp .ka_push_lp

		.ka_scalar:
			mov rdi, r12
			mov rsi, qword [rsp + 232]
			call treg.size_of_spec
			test rax, rax
			jnz .ka_es_ok
			mov eax, 1
		.ka_es_ok:
			mov qword [rsp + 248], rax
			lea rdi, [rsp + 192]
			mov rsi, r12
			mov rdx, r13
			call _print_field_pre
			lea rdi, [s_bracket_l]
			call io.write_cstr
			mov qword [rsp + 256], 0
		.ka_sc_lp:
			mov rcx, qword [rsp + 256]
			cmp rcx, qword [rsp + 240]
			jae .ka_sc_done
			test rcx, rcx
			jz .ka_sc_nc
			lea rdi, [s_comma_sp]
			call io.write_cstr
		.ka_sc_nc:
			mov rax, qword [rsp + 256]
			imul rax, qword [rsp + 248]
			add rax, qword [rsp + DecJob.base_addr]
			lea rdi, [rsp + 192]
			mov rsi, r12
			mov rdx, qword [rsp + 232]
			mov rcx, rax
			call _print_scalar
			inc qword [rsp + 256]
			jmp .ka_sc_lp
		.ka_sc_done:
			lea rdi, [s_rbracket]
			call io.write_cstr
			call io.write_nl
			jmp .loop

		.kf_chk_user:
			mov rdi, r12
			mov rsi, r13
			call treg.find
			test rax, rax
			jz .kf_scalar
			mov r15, rax
			mov rax, qword [rsp + DecJob.depth]
			inc rax
			mov qword [rsp + 264], rax
			lea rdi, [rsp + 192]
			mov rsi, r12
			mov rdx, r13
			call _print_field_pre
			cmp qword [rsp + 264], 64
			jb .kf_user_ok
			lea rdi, [s_eq_sp]
			call io.write_cstr
			lea rdi, [s_max_depth]
			call io.write_cstr
			call io.write_nl
			jmp .loop
		.kf_user_ok:
			lea rdi, [s_open_brace]
			call io.write_cstr
			call io.write_nl
			// close job
			xor eax, eax
			mov qword [rsp + 96 + 0], rax
			mov qword [rsp + 96 + 8], rax
			mov qword [rsp + 96 + 16], rax
			mov qword [rsp + 96 + 24], rax
			mov qword [rsp + 96 + 32], rax
			mov qword [rsp + 96 + 40], rax
			mov qword [rsp + 96 + 48], rax
			mov qword [rsp + 96 + 56], rax
			mov qword [rsp + 96 + 64], rax
			mov qword [rsp + 96 + 72], rax
			mov qword [rsp + 96 + 80], rax
			mov qword [rsp + 96 + 88], rax
			mov qword [rsp + 96 + DecJob.kind], 2
			mov rax, qword [rsp + 264]
			mov qword [rsp + 96 + DecJob.depth], rax
			mov rax, qword [rsp + 192 + DecCtx.indent]
			add rax, 2
			mov qword [rsp + 96 + DecJob.indent], rax
			lea rdi, [rsp + 96]
			call _decq_push
			// struct-fields job
			xor eax, eax
			mov qword [rsp + 96 + 0], rax
			mov qword [rsp + 96 + 8], rax
			mov qword [rsp + 96 + 16], rax
			mov qword [rsp + 96 + 24], rax
			mov qword [rsp + 96 + 32], rax
			mov qword [rsp + 96 + 40], rax
			mov qword [rsp + 96 + 48], rax
			mov qword [rsp + 96 + 56], rax
			mov qword [rsp + 96 + 64], rax
			mov qword [rsp + 96 + 72], rax
			mov qword [rsp + 96 + 80], rax
			mov qword [rsp + 96 + 88], rax
			mov qword [rsp + 96 + DecJob.kind], 0
			mov qword [rsp + 96 + DecJob.type_ptr], r15
			mov rax, qword [rsp + DecJob.base_addr]
			mov qword [rsp + 96 + DecJob.base_addr], rax
			mov rax, qword [rsp + 192 + DecCtx.indent]
			add rax, 2
			mov qword [rsp + 96 + DecJob.indent], rax
			mov rax, qword [rsp + 192 + DecCtx.be]
			mov qword [rsp + 96 + DecJob.be], rax
			mov rax, qword [rsp + 264]
			mov qword [rsp + 96 + DecJob.depth], rax
			lea rdi, [rsp + 96]
			call _decq_push
			jmp .loop

		.kf_scalar:
			lea rdi, [rsp + 192]
			mov rsi, r12
			mov rdx, r13
			call _print_field_pre
			lea rdi, [s_eq_sp]
			call io.write_cstr
			lea rdi, [rsp + 192]
			mov rsi, r12
			mov rdx, r13
			mov rcx, qword [rsp + DecJob.base_addr]
			call _print_scalar
			call io.write_nl
			jmp .loop
		.done:
		end
		ret

		// decode_type_def(type=rdi, addr=rsi, count=rdx, indent=rcx) -> rax=count decoded
	decode_type_def:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[128]), align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov r14, rcx
			test r13, r13
			jnz .cnt_ok
			mov r13d, 1
		.cnt_ok:
			xor r15d, r15d
		.lp:
			cmp r15, r13
			jae .done
			mov rax, r15
			imul rax, qword [rbx + treg.TypeDef.size]
			add rax, r12
			mov qword [rsp + 48], rax
			mov rdi, r14
			call _print_indent
			mov rdi, qword [rsp + 48]
			call io.write_hex64
			sub rsp, 16
			mov byte [rsp], ' '
			mov rdi, rsp
			mov esi, 1
			call io.write_str
			add rsp, 16
			mov rdx, qword [rbx + treg.TypeDef.name_off]
			call treg.arena_base
			add rax, rdx
			mov rdi, rax
			mov rsi, qword [rbx + treg.TypeDef.name_len]
			call io.write_str
			lea rdi, [s_colon]
			call io.write_cstr
			call io.write_nl
			// enqueue struct-fields job
			mov qword [_g_decq + DecQueue.len], 0
			xor eax, eax
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rax
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			mov qword [rsp + 56], rax
			mov qword [rsp + 64], rax
			mov qword [rsp + 72], rax
			mov qword [rsp + 80], rax
			mov qword [rsp + 88], rax
			mov qword [rsp + DecJob.kind], 0
			mov qword [rsp + DecJob.type_ptr], rbx
			mov rax, qword [rsp + 48]
			mov qword [rsp + DecJob.base_addr], rax
			lea rax, [r14 + 2]
			mov qword [rsp + DecJob.indent], rax
			mov qword [rsp + DecJob.be], 0
			lea rdi, [rsp]
			call _decq_push
			call _drain_decode_queue
			inc r15
			jmp .lp
		.done:
			mov rax, r13
		end
		ret

		// decode_type_name(name_ptr=rdi, name_len=rsi, addr=rdx, count=rcx, indent=r8) -> rax
	decode_type_name:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdx
			mov r12, rcx
			mov r13, r8
			call treg.find
			test rax, rax
			jz .none
			mov rdi, rax
			mov rsi, rbx
			mov rdx, r12
			mov rcx, r13
			call decode_type_def
			jmp .out
		.none:
			lea rdi, [s_err_notype]
			call io.write_cstr
			xor eax, eax
		.out:
		end
		ret

	cmd_xt:
		frame save rbx, r12, r13, locals(buf: u8[64]), align 16
			mov r12, rdi            // args_ptr
			mov r13, rsi            // args_end
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rbx, rax            // type name ptr
			mov qword [rsp + 0], rdx
			mov rdi, rcx
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov qword [rsp + 8], rcx
			mov rdi, rax
			mov rsi, rdx
			call cmn.resolve_addr
			test rdx, rdx
			jz .bad_sym
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], 1
			mov rdi, qword [rsp + 8]
			mov rsi, r13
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
			mov qword [rsp + 24], rax
		.go:
			mov rdi, rbx
			mov rsi, qword [rsp + 0]
			mov rdx, qword [rsp + 16]
			mov rcx, qword [rsp + 24]
			xor r8d, r8d
			call decode_type_name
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

	cmd_x_plain:
		call cmd_xt
		ret
end
end
