// tools/defogger/core/annot.asm — Persistent user annotations (renames, comments, bookmarks, types)
// Dynamic mmap/mremap-backed tables; module-relative (stem, RVA) with absolute VA fallback.
// Regions: bss, rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/pe.asm" as pe
import "defogger/commands/state.asm" as st


ANNOT_SYM  = 1
ANNOT_CMT  = 2
ANNOT_BMK  = 3
ANNOT_TYPE = 4

struct AnnotVec
	ptr: u64
	len: u64
	cap: u64
end
assert AnnotVec.SIZE == 24

struct AnnotEntry
	kind:     u32               // +0 ANNOT_*
	_pad0:    u32               // +4
	va:       u64               // +8 absolute fallback VA
	rva:      u64               // +16 module-relative VA (0 if none)
	mod_off:  u32               // +24 offset in arena of module stem
	mod_len:  u32               // +28
	text_off: u32               // +32 offset in arena of text
	text_len: u32               // +36
end
assert AnnotEntry.SIZE == 40
assert AnnotEntry.va == 8
assert AnnotEntry.rva == 16
assert AnnotEntry.text_off == 32

struct AnnotState
	ents:  u8[AnnotVec.SIZE]
	arena: u8[AnnotVec.SIZE]
	dirty: u32
	_pad0: u32
end
assert AnnotState.SIZE == 56

region bss, nobits, align=16
if_arch x86_64
	_g_an: reserve AnnotState, align=16
end
end

region rodata, align=8
if_arch x86_64
	s_hdr:        byte "DEFOGGER_ANNOT v1", 10, 0
	s_k_sym:      byte "SYM "
	s_k_cmt:      byte "CMT "
	s_k_bmk:      byte "BMK "
	s_k_type:     byte "TYPE "
	s_nl1:        byte 10
	s_sp1:        byte " "
	s_dash1:      byte "-"
	s_def_pre:    byte "define "
end
end

if_arch x86_64
	contract _vec_reserve
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract _arena_append
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 160
		stack_net 0
	end
	contract arena_base
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract reset
		inputs    none
		outputs   none
		clobbers  rax, flags
		stack_max 0
		stack_net 0
	end
	contract count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract entry_at
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract text_ptr
		inputs    rdi
		outputs   rax
		clobbers  rax, rsi, flags
		stack_max 0
		stack_net 0
	end
	contract mod_ptr
		inputs    rdi
		outputs   rax
		clobbers  rax, rsi, flags
		stack_max 0
		stack_net 0
	end
	contract count_kind
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, r8, r9, r10, flags
		stack_max 0
		stack_net 0
	end
	contract dirty
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract clear_dirty
		inputs    none
		outputs   none
		clobbers  rax, flags
		stack_max 0
		stack_net 0
	end
	contract eff_va
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 192
		stack_net 0
	end
	contract add_raw
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 272
		stack_net 0
	end
	contract add
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 448
		stack_net 0
	end
	contract add_type
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1520
		stack_net 0
	end
	contract find_entry
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 256
		stack_net 0
	end
	contract find_sym_by_name
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, rsi, rdi, r8..r11, flags
		stack_max 240
		stack_net 0
	end
	contract find_bookmark
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract remove_entry
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, r8..r11, flags
		stack_max 8
		stack_net 0
	end
	contract _span_eq_ci
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, r8, r9, r10, flags
		stack_max 0
		stack_net 0
	end
	contract _hex64_into
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract _wr_fd
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, r8..r11, flags
		stack_max 8
		stack_net 0
	end
	contract _line_next
		inputs    rdi, rsi
		outputs   rax, rdx, rcx
		clobbers  rcx, rdi, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract _parse_line
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 512
		stack_net 0
	end
	contract save_file
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1776
		stack_net 0
	end
	contract load_file
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1088
		stack_net 0
	end
end

region text
if_arch x86_64
	arena_base:
		lea rax, [rel _g_an + AnnotState.arena + AnnotVec.ptr]
		mov rax, qword [rax]
		ret

	reset:
		lea rax, [rel _g_an]
		mov qword [rax + AnnotState.ents + AnnotVec.len], 0
		mov qword [rax + AnnotState.arena + AnnotVec.len], 0
		ret

	count:
		lea rax, [rel _g_an]
		mov rax, qword [rax + AnnotState.ents + AnnotVec.len]
		ret

	dirty:
		lea rax, [rel _g_an]
		mov eax, dword [rax + AnnotState.dirty]
		ret

	clear_dirty:
		lea rax, [rel _g_an]
		mov dword [rax + AnnotState.dirty], 0
		ret

	entry_at:
		lea rax, [rel _g_an]
		cmp rdi, qword [rax + AnnotState.ents + AnnotVec.len]
		jae .none
		mov rcx, qword [rax + AnnotState.ents + AnnotVec.ptr]
		test rcx, rcx
		jz .none
		imul rax, rdi, AnnotEntry.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

	text_ptr:
		mov esi, dword [rdi + AnnotEntry.text_off]
		lea rax, [rel _g_an + AnnotState.arena + AnnotVec.ptr]
		mov rax, qword [rax]
		add rax, rsi
		ret

	mod_ptr:
		mov esi, dword [rdi + AnnotEntry.mod_off]
		lea rax, [rel _g_an + AnnotState.arena + AnnotVec.ptr]
		mov rax, qword [rax]
		add rax, rsi
		ret

	count_kind:
		mov r8d, edi
		lea rax, [rel _g_an]
		mov rcx, qword [rax + AnnotState.ents + AnnotVec.ptr]
		mov rdx, qword [rax + AnnotState.ents + AnnotVec.len]
		xor eax, eax
		test rcx, rcx
		jz .done
		xor r9d, r9d
	.lp:
		cmp r9, rdx
		jae .done
		imul r10, r9, AnnotEntry.SIZE
		cmp dword [rcx + r10 + AnnotEntry.kind], r8d
		jne .nx
		inc rax
	.nx:
		inc r9
		jmp .lp
	.done:
		ret

	eff_va:
		frame save rbx, r12, align 16
			mov rbx, rdi
			mov eax, dword [rbx + AnnotEntry.mod_len]
			test eax, eax
			jz .fallback
			mov rdi, rbx
			call mod_ptr
			mov r12, rax
			mov rdi, r12
			mov esi, dword [rbx + AnnotEntry.mod_len]
			call pe.module_find_name
			test rax, rax
			jz .fallback
			mov rax, qword [rax + pe.ModuleEntry.base]
			add rax, qword [rbx + AnnotEntry.rva]
			jmp .out
		.fallback:
			mov rax, qword [rbx + AnnotEntry.va]
		.out:
		end
		ret

	_vec_reserve:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, qword [rbx + AnnotVec.cap]
			cmp r12, r13
			jbe .ok
			mov r14, r13
			test r14, r14
			jnz .grow
			mov r14d, 4096
		.grow:
			cmp r14, r12
			jae .round
			shl r14, 1
			test r14, r14
			js .fail
			jmp .grow
		.round:
			add r14, 4095
			jc .fail
			and r14, -4096
			mov rdi, qword [rbx + AnnotVec.ptr]
			test rdi, rdi
			jnz .remap
			mov rdi, r14
			mov esi, sys.PROT_READ | sys.PROT_WRITE
			call linux.mmap_anon
			test rax, rax
			js .fail
			mov qword [rbx + AnnotVec.ptr], rax
			mov qword [rbx + AnnotVec.cap], r14
			mov eax, 1
			jmp .out
		.remap:
			mov rsi, r13
			mov rdx, r14
			mov ecx, sys.MREMAP_MAYMOVE
			call linux.mremap
			test rax, rax
			js .fail
			mov qword [rbx + AnnotVec.ptr], rax
			mov qword [rbx + AnnotVec.cap], r14
		.ok:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_arena_append:
		frame save rbx, r12, align 16
			mov rbx, rdi
			mov r12, rsi
			lea rdi, [rel _g_an + AnnotState.arena]
			mov rsi, qword [rdi + AnnotVec.len]
			add rsi, r12
			call _vec_reserve
			test eax, eax
			jz .fail
			lea rax, [rel _g_an + AnnotState.arena]
			mov rcx, qword [rax + AnnotVec.len]
			mov r8, qword [rax + AnnotVec.ptr]
			test r12, r12
			jz .done
			lea rdi, [r8 + rcx]
			mov rsi, rbx
			mov rdx, r12
			call mem.copy
			lea rax, [rel _g_an + AnnotState.arena]
			add qword [rax + AnnotVec.len], r12
		.done:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// add_raw(kind=edi, va=rsi, rva=rdx, mod_ptr=rcx, mod_len=r8, text_pair=r9 -> [ptr,len])
	add_raw:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[64]), align 16
			mov r12d, edi
			mov r13, rsi
			mov r14, rdx
			mov qword [rsp + 0], rcx
			mov qword [rsp + 8], r8
			mov r15, r9
			mov rdi, qword [rsp + 0]
			mov rsi, qword [rsp + 8]
			call _arena_append
			test eax, eax
			jz .fail
			lea rax, [rel _g_an]
			mov rax, qword [rax + AnnotState.arena + AnnotVec.len]
			mov rdx, qword [rsp + 8]
			sub rax, rdx
			mov dword [rsp + 16], eax
			mov dword [rsp + 20], edx
			mov rdi, qword [r15 + 0]
			mov rsi, qword [r15 + 8]
			call _arena_append
			test eax, eax
			jz .fail
			lea rax, [rel _g_an]
			mov rax, qword [rax + AnnotState.arena + AnnotVec.len]
			mov rdx, qword [r15 + 8]
			sub rax, rdx
			mov dword [rsp + 24], eax
			mov dword [rsp + 28], edx
			lea rax, [rel _g_an]
			mov rsi, qword [rax + AnnotState.ents + AnnotVec.len]
			inc rsi
			imul rsi, rsi, AnnotEntry.SIZE
			lea rdi, [rel _g_an + AnnotState.ents]
			call _vec_reserve
			test eax, eax
			jz .fail
			lea rax, [rel _g_an]
			mov rdx, qword [rax + AnnotState.ents + AnnotVec.len]
			mov rcx, qword [rax + AnnotState.ents + AnnotVec.ptr]
			imul r8, rdx, AnnotEntry.SIZE
			lea r9, [rcx + r8]
			mov dword [r9 + AnnotEntry.kind], r12d
			mov dword [r9 + AnnotEntry._pad0], 0
			mov qword [r9 + AnnotEntry.va], r13
			mov qword [r9 + AnnotEntry.rva], r14
			mov ecx, dword [rsp + 16]
			mov dword [r9 + AnnotEntry.mod_off], ecx
			mov ecx, dword [rsp + 20]
			mov dword [r9 + AnnotEntry.mod_len], ecx
			mov ecx, dword [rsp + 24]
			mov dword [r9 + AnnotEntry.text_off], ecx
			mov ecx, dword [rsp + 28]
			mov dword [r9 + AnnotEntry.text_len], ecx
			inc qword [rax + AnnotState.ents + AnnotVec.len]
			mov dword [rax + AnnotState.dirty], 1
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// add(kind=edi, va=rsi, text_ptr=rdx, text_len=rcx) -> rax=1/0
	add:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			// [rsp+0..63]=stem buf, [rsp+64]=mod_ptr, [rsp+72]=mod_len,
			// [rsp+80]=rva, [rsp+96..111]=text_pair
			mov r12d, edi
			mov r13, rsi
			mov r14, rdx
			mov r15, rcx
			mov qword [rsp + 64], 0
			mov qword [rsp + 72], 0
			mov qword [rsp + 80], 0
			mov qword [rsp + 96], r14
			mov qword [rsp + 104], r15
			mov rdi, r13
			call pe.find_module_va
			test rax, rax
			jz .no_mod
			mov rbx, rax
			mov rdx, r13
			sub rdx, qword [rbx + pe.ModuleEntry.base]
			mov qword [rsp + 80], rdx
			mov rsi, qword [rbx + pe.ModuleEntry.path]
			mov ecx, dword [rbx + pe.ModuleEntry.path_len]
			xor r8d, r8d
			xor r9d, r9d
		.bn_lp:
			cmp r9, rcx
			jae .bn_done
			mov al, byte [rsi + r9]
			cmp al, '/'
			je .bn_sep
			cmp al, 92
			jne .bn_nx
		.bn_sep:
			lea r8, [r9 + 1]
		.bn_nx:
			inc r9
			jmp .bn_lp
		.bn_done:
			mov r10, rcx
			mov r9, rcx
			cmp r9, r8
			jbe .stem_done
			dec r9
		.stem_scan:
			cmp r9, r8
			jb .stem_done
			cmp byte [rsi + r9], '.'
			jne .stem_prev
			mov r10, r9
			jmp .stem_done
		.stem_prev:
			dec r9
			jmp .stem_scan
		.stem_done:
			mov rdx, r10
			sub rdx, r8
			cmp rdx, 63
			jbe .stem_ok
			mov edx, 63
		.stem_ok:
			test rdx, rdx
			jz .no_mod
			lea rdi, [rsp + 0]
			lea rsi, [rsi + r8]
			mov qword [rsp + 88], rdx
			call mem.copy
			lea rax, [rsp + 0]
			mov qword [rsp + 64], rax
			mov rdx, qword [rsp + 88]
			mov qword [rsp + 72], rdx
			mov rax, qword [rbx + pe.ModuleEntry.base]
			add rax, qword [rsp + 80]
			mov r13, rax
		.no_mod:
			mov edi, r12d
			mov rsi, r13
			call find_entry
			test rax, rax
			jz .append_new
			mov rbx, rax
			mov rdi, r14
			mov rsi, r15
			call _arena_append
			test eax, eax
			jz .fail
			lea rax, [rel _g_an]
			mov rax, qword [rax + AnnotState.arena + AnnotVec.len]
			mov rdx, r15
			sub rax, rdx
			mov dword [rbx + AnnotEntry.text_off], eax
			mov dword [rbx + AnnotEntry.text_len], edx
			mov qword [rbx + AnnotEntry.va], r13
			mov rax, qword [rsp + 80]
			mov qword [rbx + AnnotEntry.rva], rax
			cmp qword [rsp + 72], 0
			je .upd_ok
			mov rdi, qword [rsp + 64]
			mov rsi, qword [rsp + 72]
			call _arena_append
			test eax, eax
			jz .fail
			lea rax, [rel _g_an]
			mov rax, qword [rax + AnnotState.arena + AnnotVec.len]
			mov rdx, qword [rsp + 72]
			sub rax, rdx
			mov dword [rbx + AnnotEntry.mod_off], eax
			mov dword [rbx + AnnotEntry.mod_len], edx
		.upd_ok:
			lea rax, [rel _g_an]
			mov dword [rax + AnnotState.dirty], 1
			mov eax, 1
			jmp .out
		.append_new:
			mov edi, r12d
			mov rsi, r13
			mov rdx, qword [rsp + 80]
			mov rcx, qword [rsp + 64]
			mov r8, qword [rsp + 72]
			lea r9, [rsp + 96]
			call add_raw
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// add_type(name_ptr=rdi, name_len=rsi, body_ptr=rdx, body_len=rcx) -> rax=1/0
	add_type:
		frame save rbx, r12, r13, r14, locals(buf: u8[1024]), align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov r14, rcx
			mov eax, 7
			add rax, r12
			add rax, 1
			add rax, r14
			cmp rax, 1000
			ja .fail
			// prefix "define "
			lea rdi, [rsp + 0]
			lea rsi, [s_def_pre]
			mov edx, 7
			call mem.copy
			// name
			lea rdi, [rsp + 7]
			mov rsi, rbx
			mov rdx, r12
			call mem.copy
			// space
			lea r8, [rsp + 7]
			add r8, r12
			mov byte [r8], ' '
			// body
			lea rdi, [rsp + 8]
			add rdi, r12
			mov rsi, r13
			mov rdx, r14
			call mem.copy
			// total len
			mov edx, 7
			add rdx, r12
			add rdx, 1
			add rdx, r14
			mov edi, ANNOT_TYPE
			xor esi, esi
			lea rcx, [rsp + 0]              // wrong order; swap below
			mov r9, rdx
			lea rdx, [rsp + 0]
			mov rcx, r9
			call add
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// find_entry(kind=edi, va=rsi) -> latest matching entry ptr or 0
	find_entry:
		frame save rbx, r12, r13, r14, locals(buf: u8[16]), align 16
			mov r12d, edi
			mov r13, rsi
			lea rax, [rel _g_an]
			mov r14, qword [rax + AnnotState.ents + AnnotVec.len]
			test r14, r14
			jz .none
		.lp:
			dec r14
			mov rdi, r14
			call entry_at
			test rax, rax
			jz .none
			mov rbx, rax
			cmp dword [rbx + AnnotEntry.kind], r12d
			jne .more
			mov rdi, rbx
			call eff_va
			cmp rax, r13
			je .hit
		.more:
			test r14, r14
			jnz .lp
		.none:
			xor eax, eax
			jmp .out
		.hit:
			mov rax, rbx
		.out:
		end
		ret

	_span_eq_ci:
		cmp rsi, rcx
		jne .no
		xor r8d, r8d
	.lp:
		cmp r8, rsi
		jae .yes
		movzx eax, byte [rdi + r8]
		movzx r9d, byte [rdx + r8]
		cmp al, 'A'
		jb .l1
		cmp al, 'Z'
		ja .l1
		add al, 32
	.l1:
		cmp r9b, 'A'
		jb .l2
		cmp r9b, 'Z'
		ja .l2
		add r9b, 32
	.l2:
		cmp al, r9b
		jne .no
		inc r8
		jmp .lp
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

		// find_sym_by_name(name_ptr=rdi, name_len=rsi) -> (rax=va, rdx=ok)
	find_sym_by_name:
		frame save rbx, r12, r13, r14, align 16
			mov r12, rdi
			mov r13, rsi
			lea rax, [rel _g_an]
			mov r14, qword [rax + AnnotState.ents + AnnotVec.len]
			test r14, r14
			jz .not_found
		.lp:
			dec r14
			mov rdi, r14
			call entry_at
			test rax, rax
			jz .not_found
			mov rbx, rax
			cmp dword [rbx + AnnotEntry.kind], ANNOT_SYM
			jne .nx
			mov rdi, rbx
			call text_ptr
			mov rdi, rax
			mov esi, dword [rbx + AnnotEntry.text_len]
			mov rdx, r12
			mov rcx, r13
			call _span_eq_ci
			test eax, eax
			jz .nx
			mov rdi, rbx
			call eff_va
			mov edx, 1
			jmp .out
		.nx:
			test r14, r14
			jnz .lp
		.not_found:
			xor eax, eax
			xor edx, edx
		.out:
		end
		ret

		// find_bookmark(label_ptr=rdi, label_len=rsi) -> entry ptr or 0
	find_bookmark:
		frame save rbx, r12, r13, r14, align 16
			mov r12, rdi
			mov r13, rsi
			lea rax, [rel _g_an]
			mov r14, qword [rax + AnnotState.ents + AnnotVec.len]
			test r14, r14
			jz .none
		.lp:
			dec r14
			mov rdi, r14
			call entry_at
			test rax, rax
			jz .none
			mov rbx, rax
			cmp dword [rbx + AnnotEntry.kind], ANNOT_BMK
			jne .nx
			mov rdi, rbx
			call text_ptr
			mov rdi, rax
			mov esi, dword [rbx + AnnotEntry.text_len]
			mov rdx, r12
			mov rcx, r13
			call _span_eq_ci
			test eax, eax
			jz .nx
			mov rax, rbx
			jmp .out
		.nx:
			test r14, r14
			jnz .lp
		.none:
			xor eax, eax
		.out:
		end
		ret

		// remove_entry(idx=rdi) -> rax=1/0
	remove_entry:
		lea rax, [rel _g_an]
		mov rcx, qword [rax + AnnotState.ents + AnnotVec.len]
		cmp rdi, rcx
		jae .no
		mov rdx, qword [rax + AnnotState.ents + AnnotVec.ptr]
		mov r8, rdi
	.lp:
		lea r9, [r8 + 1]
		cmp r9, rcx
		jae .dec
		imul rsi, r8, AnnotEntry.SIZE
		add rsi, rdx
		imul r10, r9, AnnotEntry.SIZE
		add r10, rdx
		xor r11d, r11d
	.cp:
		cmp r11d, AnnotEntry.SIZE
		jae .nx
		mov al, byte [r10 + r11]
		mov byte [rsi + r11], al
		inc r11d
		jmp .cp
	.nx:
		inc r8
		jmp .lp
	.dec:
		lea rax, [rel _g_an]
		dec qword [rax + AnnotState.ents + AnnotVec.len]
		mov dword [rax + AnnotState.dirty], 1
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

	_hex64_into:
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

	_wr_fd:
		call linux.write_all
		ret

		// save_file(path_ptr=rdi, path_len=rsi) -> rax=1/0
		// Streams each field directly to the fd so text length is unbounded and the
		// stack buffer never overflows regardless of annotation text size.
	save_file:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[544]), align 16
			// [0..511]=path, [512..543]=hex scratch
			cmp rsi, 500
			jae .fail
			mov r12, rdi
			mov r13, rsi
			lea rdi, [rsp + 0]
			mov rsi, r12
			mov rdx, r13
			call mem.copy
			lea rax, [rsp + 0]
			mov byte [rax + r13], 0
			mov rdi, sys.AT_FDCWD
			lea rsi, [rsp + 0]
			mov edx, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC | sys.O_CLOEXEC
			mov ecx, 420
			call linux.openat
			test rax, rax
			js .fail
			mov rbx, rax
			mov rdi, rbx
			lea rsi, [s_hdr]
			mov edx, 18
			call _wr_fd
			xor r14d, r14d
		.lp:
			call count
			cmp r14, rax
			jae .done
			mov rdi, r14
			call entry_at
			test rax, rax
			jz .done
			mov r15, rax
			mov eax, dword [r15 + AnnotEntry.kind]
			cmp eax, ANNOT_SYM
			je .k_sym
			cmp eax, ANNOT_CMT
			je .k_cmt
			cmp eax, ANNOT_BMK
			je .k_bmk
			lea rsi, [s_k_type]
			mov edx, 5
			jmp .k_wr
		.k_sym:
			lea rsi, [s_k_sym]
			mov edx, 4
			jmp .k_wr
		.k_cmt:
			lea rsi, [s_k_cmt]
			mov edx, 4
			jmp .k_wr
		.k_bmk:
			lea rsi, [s_k_bmk]
			mov edx, 4
		.k_wr:
			mov rdi, rbx
			call _wr_fd
			// rva
			lea rdi, [rsp + 512]
			mov rsi, qword [r15 + AnnotEntry.rva]
			call _hex64_into
			mov rdi, rbx
			lea rsi, [rsp + 512]
			mov edx, 18
			call _wr_fd
			mov rdi, rbx
			lea rsi, [s_sp1]
			mov edx, 1
			call _wr_fd
			// va
			mov rdi, r15
			call eff_va
			mov rsi, rax
			lea rdi, [rsp + 512]
			call _hex64_into
			mov rdi, rbx
			lea rsi, [rsp + 512]
			mov edx, 18
			call _wr_fd
			mov rdi, rbx
			lea rsi, [s_sp1]
			mov edx, 1
			call _wr_fd
			// module stem
			cmp dword [r15 + AnnotEntry.mod_len], 0
			je .no_stem
			mov rdi, r15
			call mod_ptr
			mov rsi, rax
			mov edx, dword [r15 + AnnotEntry.mod_len]
			mov rdi, rbx
			call _wr_fd
			jmp .stem_sp
		.no_stem:
			mov rdi, rbx
			lea rsi, [s_dash1]
			mov edx, 1
			call _wr_fd
		.stem_sp:
			mov rdi, rbx
			lea rsi, [s_sp1]
			mov edx, 1
			call _wr_fd
			// text
			mov rdi, r15
			call text_ptr
			mov rsi, rax
			mov edx, dword [r15 + AnnotEntry.text_len]
			mov rdi, rbx
			call _wr_fd
			// newline
			mov rdi, rbx
			lea rsi, [s_nl1]
			mov edx, 1
			call _wr_fd
			inc r14
			jmp .lp
		.done:
			mov rdi, rbx
			call linux.close
			call clear_dirty
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_line_next:
		mov rax, rdi
		mov r8, rdi
	.scan:
		cmp r8, rsi
		jae .eol
		cmp byte [r8], 10
		je .eol
		inc r8
		jmp .scan
	.eol:
		mov rcx, r8
		sub rcx, rax
		mov r9, r8
		cmp r9, rsi
		jae .done
		inc r9
	.done:
		mov rdx, rcx
		mov rcx, r9
		ret

		// _parse_line(line_ptr=rdi, line_len=rsi) -> rax=added count (0/1)
	_parse_line:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
			mov rbx, rdi
			lea r12, [rdi + rsi]
			cmp rbx, r12
			jae .none
			mov al, byte [r12 - 1]
			cmp al, 13
			jne .trim_lead
			dec r12
		.trim_lead:
			cmp rbx, r12
			jae .none
			mov al, byte [rbx]
			cmp al, ' '
			je .tl_nx
			cmp al, 9
			je .tl_nx
			jmp .have_start
		.tl_nx:
			inc rbx
			jmp .trim_lead
		.have_start:
			mov rcx, r12
			sub rcx, rbx
			cmp rcx, 5
			jb .none
			mov al, byte [rbx]
			cmp al, 'S'
			je .k_sym
			cmp al, 'C'
			je .k_cmt
			cmp al, 'B'
			je .k_bmk
			cmp al, 'T'
			je .k_type
			jmp .none
		.k_sym:
			cmp byte [rbx + 1], 'Y'
			jne .none
			cmp byte [rbx + 2], 'M'
			jne .none
			cmp byte [rbx + 3], ' '
			jne .none
			mov qword [rsp + 0], ANNOT_SYM
			add rbx, 4
			jmp .parse_fields
		.k_cmt:
			cmp byte [rbx + 1], 'M'
			jne .none
			cmp byte [rbx + 2], 'T'
			jne .none
			cmp byte [rbx + 3], ' '
			jne .none
			mov qword [rsp + 0], ANNOT_CMT
			add rbx, 4
			jmp .parse_fields
		.k_bmk:
			cmp byte [rbx + 1], 'M'
			jne .none
			cmp byte [rbx + 2], 'K'
			jne .none
			cmp byte [rbx + 3], ' '
			jne .none
			mov qword [rsp + 0], ANNOT_BMK
			add rbx, 4
			jmp .parse_fields
		.k_type:
			cmp byte [rbx + 1], 'Y'
			jne .none
			cmp byte [rbx + 2], 'P'
			jne .none
			cmp byte [rbx + 3], 'E'
			jne .none
			cmp byte [rbx + 4], ' '
			jne .none
			mov qword [rsp + 0], ANNOT_TYPE
			add rbx, 5
		.parse_fields:
			cmp rbx, r12
			jae .none
			cmp byte [rbx], ' '
			jne .f1
			inc rbx
			jmp .parse_fields
		.f1:
			mov r13, rbx
		.f1_s:
			cmp rbx, r12
			jae .none
			cmp byte [rbx], ' '
			je .f1_e
			inc rbx
			jmp .f1_s
		.f1_e:
			mov rdi, r13
			mov rsi, rbx
			sub rsi, r13
			call clip.parse_u64
			test rdx, rdx
			jz .none
			mov qword [rsp + 8], rax
			inc rbx
			mov r13, rbx
		.f2_s:
			cmp rbx, r12
			jae .none
			cmp byte [rbx], ' '
			je .f2_e
			inc rbx
			jmp .f2_s
		.f2_e:
			mov rdi, r13
			mov rsi, rbx
			sub rsi, r13
			call clip.parse_u64
			test rdx, rdx
			jz .none
			mov qword [rsp + 16], rax
			inc rbx
			mov r13, rbx
		.f3_s:
			cmp rbx, r12
			jae .none
			cmp byte [rbx], ' '
			je .f3_e
			inc rbx
			jmp .f3_s
		.f3_e:
			mov r14, rbx
			sub r14, r13
			cmp byte [r13], '-'
			jne .mod_have
			cmp r14, 1
			jne .mod_have
			xor r13d, r13d
			xor r14d, r14d
		.mod_have:
			inc rbx
			cmp rbx, r12
			jae .none
			mov r15, r12
			sub r15, rbx
			mov qword [rsp + 32], rbx
			mov qword [rsp + 40], r15
			mov edi, dword [rsp + 0]
			mov rsi, qword [rsp + 16]
			mov rdx, qword [rsp + 8]
			mov rcx, r13
			mov r8, r14
			lea r9, [rsp + 32]
			call add_raw
			jmp .out
		.none:
			xor eax, eax
		.out:
		end
		ret

		// load_file(path_ptr=rdi, path_len=rsi) -> rax=entries added or 0
	load_file:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[520]), align 16
			mov r12, rdi
			mov r13, rsi
			cmp r13, 500
			jae .fail
			lea rdi, [rsp + 0]
			mov rsi, r12
			mov rdx, r13
			call mem.copy
			lea rax, [rsp + 0]
			mov byte [rax + r13], 0
			lea rdi, [rsp + 0]
			lea rsi, [st.g_script_buf]
			mov edx, 65535
			call io.read_file
			test rdx, rdx
			jz .fail
			test rax, rax
			jz .fail
			lea r13, [st.g_script_buf]
			lea r14, [r13 + rax]
			xor r15d, r15d
		.line_lp:
			cmp r13, r14
			jae .done
			mov rdi, r13
			mov rsi, r14
			call _line_next
			mov r13, rcx
			mov rdi, rax
			mov rsi, rdx
			cmp rsi, 7
			jb .maybe_parse
			cmp byte [rdi], 'D'
			jne .maybe_parse
			cmp byte [rdi + 1], 'E'
			jne .maybe_parse
			cmp byte [rdi + 2], 'F'
			jne .maybe_parse
			jmp .line_lp
		.maybe_parse:
			call _parse_line
			add r15, rax
			jmp .line_lp
		.done:
			call clear_dirty
			mov rax, r15
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret
end
end
