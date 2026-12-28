// tools/defogger/core/analysis.asm — Static analysis engine storage & scanners (mmap/mremap backed)
// Dependencies: std/abi/linux.asm, std/os/linux.asm, std/mem.hydro, defogger/core/pe.asm,
//               defogger/core/offline.asm, defogger/core/decode_hook.asm, defogger/arch/x86/types.asm
// Regions: bss, rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "defogger/core/pe.asm" as pe
import "defogger/core/offline.asm" as offl
import "defogger/core/decode_hook.asm" as dec
import "defogger/arch/x86/types.asm" as xt


struct AVec
	ptr: u64
	len: u64
	cap: u64
end
assert AVec.SIZE == 24

struct StrRec
	va:       u64               // +0
	file_off: u64               // +8
	mod:      u64               // +16
	sec_idx:  u64               // +24
	enc:      u64               // +32 0=ascii, 1=utf16le
	text_off: u64               // +40 offset into arena
	text_len: u64               // +48 bytes in arena
	_pad:     u64               // +56
end
assert StrRec.SIZE == 64

struct StrTmp
	va:       u64
	file_off: u64
	mod:      u64
	sec_idx:  u64
	enc:      u64
	text_ptr: u64
	text_len: u64
end
assert StrTmp.SIZE == 56

struct FuncRec
	va:        u64              // +0
	end_va:    u64              // +8
	name_off:  u64              // +16
	name_len:  u64              // +24
	mod:       u64              // +32
	flags:     u64              // +40 1=entry,2=export,4=elfsym,8=prologue,16=call
	size_hint: u64              // +48
end
assert FuncRec.SIZE == 56
assert FuncRec.name_off == 16

struct XrefRec
	from_va:  u64               // +0
	to_va:    u64               // +8
	mod:      u64               // +16
	sec_idx:  u64               // +24
	file_off: u64               // +32
	kind:     u64               // +40
end
assert XrefRec.SIZE == 48
assert XrefRec.kind == 40

XF_CALL  = 1
XF_JMP   = 2
XF_JCC   = 3
XF_RIP   = 4
XF_IMM   = 5
XF_DISP  = 6
XF_DATA  = 7
XF_IND   = 8

struct BlockRec
	start:       u64            // +0
	end_va:      u64            // +8
	insn_count:  u64            // +16
	term:        u64            // +24
	succ1:       u64            // +32
	succ2:       u64            // +40
	nsucc:       u64            // +48
	table_off:   u64            // +56 arena offset of u64 targets (-1 none)
	table_n:     u64            // +64
	table_va:    u64            // +72
end
assert BlockRec.SIZE == 80
assert BlockRec.term == 24

struct VtableRec
	table_va: u64               // +0
	mod:      u64               // +8
	sec_idx:  u64               // +16
	count:    u64               // +24
	width:    u64               // +32
	file_off: u64               // +40
end
assert VtableRec.SIZE == 48
assert VtableRec.count == 24

BT_RET     = 1
BT_JMP     = 2
BT_JCC     = 3
BT_CALL    = 4
BT_SWITCH  = 5
BT_JMP_IND = 6
BT_END     = 7
BT_INVALID = 8
BT_OTHER   = 9

region rodata, align=8
if_arch x86_64
	s_ph_entry:    byte "<entry>", 0
	s_ph_export:   byte "<export>", 0
	s_ph_sym:      byte "<sym>", 0
	s_ph_prologue: byte "<prologue>", 0
	s_ph_call:     byte "<call>", 0
	s_ph_func:     byte "<func>", 0
end
end

region bss, nobits, align=16
if_arch x86_64
	g_strs:     reserve AVec, align=8
	g_funcs:    reserve AVec, align=8
	g_xrefs:    reserve AVec, align=8
	g_blocks:   reserve AVec, align=8
	g_vtabs:    reserve AVec, align=8
	g_matches:  reserve AVec, align=8
	g_arena:    reserve AVec, align=8
	g_visited:  reserve AVec, align=8
	g_worklist: reserve AVec, align=8
end
end

if_arch x86_64
	contract _vec_reserve
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract _vec_push_raw
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end
	contract _vec_free
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract _arena_append
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract _arena_append_u64
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end
	contract arena_base
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract arena_append
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 104
		stack_net 0
	end
	contract reset
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 160
		stack_net 0
	end
	contract _contains_ci
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end
	contract _contains_ci_utf16
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end
	contract _string_add
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 240
		stack_net 0
	end
	contract str_count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract str_ptr
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract _scan_strings_mod
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 544
		stack_net 0
	end
	contract scan_strings
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 592
		stack_net 0
	end
	contract _is_exec_va
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 176
		stack_net 0
	end
	contract _func_add
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 288
		stack_net 0
	end
	contract _scan_func_end
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 496
		stack_net 0
	end
	contract _func_finalize
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 736
		stack_net 0
	end
	contract _disc_exports
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 336
		stack_net 0
	end
	contract _disc_elf_syms
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 560
		stack_net 0
	end
	contract _disc_scan_sec
		inputs    rdi, rsi, rdx, rcx, r8
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 656
		stack_net 0
	end
	contract _disc_scan_exec
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 896
		stack_net 0
	end
	contract discover_funcs
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1072
		stack_net 0
	end
	contract func_count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract func_ptr
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract find_func_va
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, r8, r9, r10, flags
		stack_max 0
		stack_net 0
	end
	contract _xref_add
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 224
		stack_net 0
	end
	contract _imm_matches
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract _scan_xrefs_mod
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 656
		stack_net 0
	end
	contract scan_xrefs
		inputs    rdi, rsi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 688
		stack_net 0
	end
	contract _scan_calls_mod
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 624
		stack_net 0
	end
	contract scan_all_calls
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 656
		stack_net 0
	end
	contract xref_count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract xref_ptr
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract find_string_targets
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 352
		stack_net 0
	end
	contract match_count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract match_at
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract _vec_contains_u64
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract _worklist_push
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 144
		stack_net 0
	end
	contract cfg_build
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 896
		stack_net 0
	end
	contract cfg_count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract cfg_ptr
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract block_table_target
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract scan_vtables
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 424
		stack_net 0
	end
	contract vtable_count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract vtable_ptr
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract find_string_first
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 700
		stack_net 0
	end
	contract find_imm_first
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 320
		stack_net 0
	end
end

region text
if_arch x86_64
	// ============================================================================
	// Dynamic storage helpers (mmap_anon / mremap, clean munmap)
	// ============================================================================
	_vec_reserve:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, qword [rbx + AVec.cap]
			cmp r12, r13
			jbe .ok
			mov r14, r13
			test r14, r14
			jnz .grow_lp
			mov r14d, 4096
		.grow_lp:
			cmp r14, r12
			jae .rounded
			test r14, r14
			js .fail
			shl r14, 1
			jmp .grow_lp
		.rounded:
			add r14, 4095
			jc .fail
			and r14, -4096
			mov rdi, qword [rbx + AVec.ptr]
			test rdi, rdi
			jnz .do_remap
			mov rdi, r14
			mov esi, sys.PROT_READ | sys.PROT_WRITE
			call linux.mmap_anon
			test rax, rax
			js .fail
			mov qword [rbx + AVec.ptr], rax
			mov qword [rbx + AVec.cap], r14
			mov eax, 1
			jmp .out
		.do_remap:
			mov rsi, qword [rbx + AVec.cap]
			mov rdx, r14
			mov ecx, sys.MREMAP_MAYMOVE
			call linux.mremap
			test rax, rax
			js .fail
			mov qword [rbx + AVec.ptr], rax
			mov qword [rbx + AVec.cap], r14
		.ok:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_vec_push_raw:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov r14, qword [rbx + AVec.len]
			lea r15, [r14 + 1]
			mov rax, r15
			imul rax, r12
			mov r15, rax
			mov rdi, rbx
			mov rsi, r15
			call _vec_reserve
			test eax, eax
			jz .fail
			mov rax, qword [rbx + AVec.ptr]
			mov rcx, r14
			imul rcx, r12
			add rax, rcx
			mov r15, rax
			lea rdx, [r14 + 1]
			mov qword [rbx + AVec.len], rdx
			mov rdi, r15
			mov rsi, r13
			mov rdx, r12
			call mem.copy
			mov rax, r15
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_vec_free:
		frame save rbx, align 16
			mov rbx, rdi
			mov rdi, qword [rbx + AVec.ptr]
			test rdi, rdi
			jz .zero
			mov rsi, qword [rbx + AVec.cap]
			call linux.munmap
		.zero:
			mov qword [rbx + AVec.ptr], 0
			mov qword [rbx + AVec.len], 0
			mov qword [rbx + AVec.cap], 0
		end
		ret

	_arena_append:
		frame save rbx, r12, r13, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, qword [g_arena + AVec.len]
			lea rsi, [r13 + r12]
			lea rdi, [g_arena]
			call _vec_reserve
			test eax, eax
			jz .fail
			mov rdi, qword [g_arena + AVec.ptr]
			add rdi, r13
			mov rsi, rbx
			mov rdx, r12
			call mem.copy
			lea rax, [r13 + r12]
			mov qword [g_arena + AVec.len], rax
			mov rax, r13
			jmp .out
		.fail:
			mov rax, -1
		.out:
		end
		ret

	_arena_append_u64:
		frame save rbx, align 16
			sub rsp, 16
			mov qword [rsp], rdi
			mov rdi, rsp
			mov esi, 8
			call _arena_append
			add rsp, 16
		end
		ret

	arena_base:
		mov rax, qword [g_arena + AVec.ptr]
		ret

	arena_append:
		call _arena_append
		ret

	reset:
		frame save rbx, r12, align 16
			lea rbx, [g_strs]
			xor r12d, r12d
		.lp:
			cmp r12d, 9
			jae .done
			imul rax, r12, AVec.SIZE
			lea rdi, [rbx + rax]
			call _vec_free
			inc r12d
			jmp .lp
		.done:
		end
		ret

		// ============================================================================
		// Strings scanning
		// ============================================================================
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

		// _contains_ci_utf16(hay_utf16=rdi, chars=rsi, filt=rdx, flen=rcx) -> 1/0
	_contains_ci_utf16:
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
		movzx eax, byte [rdi + r10 * 2]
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

		// _string_add(tmp=rdi) -> rax=1/0
	_string_add:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			mov rdi, qword [rbx + StrTmp.text_ptr]
			mov rsi, qword [rbx + StrTmp.text_len]
			call _arena_append
			cmp rax, -1
			je .fail
			mov r12, rax            // text_off
			// build StrRec at rsp? use locals? We'll push 64 bytes on stack
			sub rsp, 80
			xor eax, eax
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rax
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			mov qword [rsp + 48], rax
			mov qword [rsp + 56], rax
			mov rax, qword [rbx + StrTmp.va]
			mov qword [rsp + StrRec.va], rax
			mov rax, qword [rbx + StrTmp.file_off]
			mov qword [rsp + StrRec.file_off], rax
			mov rax, qword [rbx + StrTmp.mod]
			mov qword [rsp + StrRec.mod], rax
			mov rax, qword [rbx + StrTmp.sec_idx]
			mov qword [rsp + StrRec.sec_idx], rax
			mov rax, qword [rbx + StrTmp.enc]
			mov qword [rsp + StrRec.enc], rax
			mov qword [rsp + StrRec.text_off], r12
			mov rax, qword [rbx + StrTmp.text_len]
			mov qword [rsp + StrRec.text_len], rax
			lea rdi, [g_strs]
			mov esi, StrRec.SIZE
			lea rdx, [rsp]
			call _vec_push_raw
			add rsp, 80
			test rax, rax
			jz .fail
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	str_count:
		mov rax, qword [g_strs + AVec.len]
		ret

	str_ptr:
		cmp rdi, qword [g_strs + AVec.len]
		jae .none
		mov rax, qword [g_strs + AVec.ptr]
		test rax, rax
		jz .none
		imul rcx, rdi, StrRec.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

		// _scan_strings_mod(mod=rdi, min_len=rsi, filt=rdx, flen=rcx) -> rax=count added
	_scan_strings_mod:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[256]), align 16
			// [rsp+0..63]=OfflineSec
			// [rsp+64..119]=StrTmp
			// [rsp+120]=sec_count, [rsp+128]=sec_idx, [rsp+136]=raw_ptr,
			// [rsp+144]=raw_len, [rsp+152]=sec_va, [rsp+160]=raw_off,
			// [rsp+168]=i, [rsp+176]=start, [rsp+184]=count_before, [rsp+192]=image_size
			mov rbx, rdi            // mod
			mov r12, rsi            // min_len
			mov r13, rdx            // filt
			mov r14, rcx            // flen
			mov rax, qword [g_strs + AVec.len]
			mov qword [rsp + 184], rax
			mov rdi, rbx
			call offl.section_count
			mov qword [rsp + 120], rax
			mov qword [rsp + 128], 0
		.sec_lp:
			mov rax, qword [rsp + 128]
			cmp rax, qword [rsp + 120]
			jae .sec_done
			mov rdi, rbx
			mov rsi, rax
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.flags]
			test rax, offl.OFLAG_READ
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.raw_len]
			test rax, rax
			jz .sec_nx
			mov rcx, qword [rbx + pe.ModuleEntry.image_size]
			mov qword [rsp + 192], rcx
			mov rdx, qword [rsp + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .len_ok
			mov rax, rcx
		.len_ok:
			mov qword [rsp + 144], rax
			mov qword [rsp + 160], rdx
			mov rax, qword [rsp + offl.OfflineSec.va]
			mov qword [rsp + 152], rax
			mov rax, qword [rbx + pe.ModuleEntry.image_file]
			add rax, rdx
			mov qword [rsp + 136], rax
			// ASCII scan
			mov qword [rsp + 168], 0
		.asc_lp:
			mov rcx, qword [rsp + 168]
			cmp rcx, qword [rsp + 144]
			jae .utf_lp_start
			mov rax, qword [rsp + 136]
			movzx edx, byte [rax + rcx]
			cmp dl, 0x20
			jb .asc_nx
			cmp dl, 0x7e
			ja .asc_nx
			mov qword [rsp + 176], rcx
		.asc_run:
			inc rcx
			cmp rcx, qword [rsp + 144]
			jae .asc_run_end
			mov rax, qword [rsp + 136]
			movzx edx, byte [rax + rcx]
			cmp dl, 0x20
			jb .asc_run_end
			cmp dl, 0x7e
			ja .asc_run_end
			jmp .asc_run
		.asc_run_end:
			mov qword [rsp + 168], rcx
			mov r8, rcx
			sub r8, qword [rsp + 176]       // run len
			cmp r8, r12
			jb .asc_lp
			// filter
			test r14, r14
			jz .asc_add
			mov rax, qword [rsp + 136]
			mov rdi, rax
			add rdi, qword [rsp + 176]
			mov rsi, r8
			mov rdx, r13
			mov rcx, r14
			push r8
			call _contains_ci
			pop r8
			test eax, eax
			jz .asc_lp
		.asc_add:
			mov rax, qword [rsp + 152]
			add rax, qword [rsp + 176]
			mov qword [rsp + 64 + StrTmp.va], rax
			mov rax, qword [rsp + 160]
			add rax, qword [rsp + 176]
			mov qword [rsp + 64 + StrTmp.file_off], rax
			mov qword [rsp + 64 + StrTmp.mod], rbx
			mov rax, qword [rsp + 128]
			mov qword [rsp + 64 + StrTmp.sec_idx], rax
			mov qword [rsp + 64 + StrTmp.enc], 0
			mov rax, qword [rsp + 136]
			add rax, qword [rsp + 176]
			mov qword [rsp + 64 + StrTmp.text_ptr], rax
			mov qword [rsp + 64 + StrTmp.text_len], r8
			lea rdi, [rsp + 64]
			call _string_add
			jmp .asc_lp
		.asc_nx:
			inc qword [rsp + 168]
			jmp .asc_lp

		.utf_lp_start:
			mov qword [rsp + 168], 0
		.utf_lp:
			mov rcx, qword [rsp + 168]
			lea rax, [rcx + 1]
			cmp rax, qword [rsp + 144]
			jae .sec_nx
			mov rax, qword [rsp + 136]
			movzx edx, byte [rax + rcx]
			cmp dl, 0x20
			jb .utf_nx
			cmp dl, 0x7e
			ja .utf_nx
			cmp byte [rax + rcx + 1], 0
			jne .utf_nx
			mov qword [rsp + 176], rcx
		.utf_run:
			add rcx, 2
			lea rax, [rcx + 1]
			cmp rax, qword [rsp + 144]
			jae .utf_run_end
			mov rax, qword [rsp + 136]
			movzx edx, byte [rax + rcx]
			cmp dl, 0x20
			jb .utf_run_end
			cmp dl, 0x7e
			ja .utf_run_end
			cmp byte [rax + rcx + 1], 0
			jne .utf_run_end
			jmp .utf_run
		.utf_run_end:
			mov qword [rsp + 168], rcx
			mov r8, rcx
			sub r8, qword [rsp + 176]
			shr r8, 1                        // char count
			cmp r8, r12
			jb .utf_lp
			test r14, r14
			jz .utf_add
			mov rax, qword [rsp + 136]
			mov rdi, rax
			add rdi, qword [rsp + 176]
			mov rsi, r8
			mov rdx, r13
			mov rcx, r14
			push r8
			call _contains_ci_utf16
			pop r8
			test eax, eax
			jz .utf_lp
		.utf_add:
			mov rax, qword [rsp + 152]
			add rax, qword [rsp + 176]
			mov qword [rsp + 64 + StrTmp.va], rax
			mov rax, qword [rsp + 160]
			add rax, qword [rsp + 176]
			mov qword [rsp + 64 + StrTmp.file_off], rax
			mov qword [rsp + 64 + StrTmp.mod], rbx
			mov rax, qword [rsp + 128]
			mov qword [rsp + 64 + StrTmp.sec_idx], rax
			mov qword [rsp + 64 + StrTmp.enc], 1
			mov rax, qword [rsp + 136]
			add rax, qword [rsp + 176]
			mov qword [rsp + 64 + StrTmp.text_ptr], rax
			shl r8, 1
			mov qword [rsp + 64 + StrTmp.text_len], r8
			lea rdi, [rsp + 64]
			call _string_add
			jmp .utf_lp
		.utf_nx:
			inc qword [rsp + 168]
			jmp .utf_lp
		.sec_nx:
			inc qword [rsp + 128]
			jmp .sec_lp
		.sec_done:
			mov rax, qword [g_strs + AVec.len]
			sub rax, qword [rsp + 184]
		.out:
		end
		ret

		// scan_strings(mod_filter=rdi or 0, min_len=rsi, filt=rdx, flen=rcx) -> rax=count
	scan_strings:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov r14, rcx
			mov r15, qword [g_strs + AVec.len]
			test rbx, rbx
			jz .all
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			mov rcx, r14
			call _scan_strings_mod
			jmp .ret
		.all:
			mov ebx, 0
		.lp:
			call offl.module_num
			cmp rbx, rax
			jae .ret
			mov rdi, rbx
			call offl.module_at
			test rax, rax
			jz .ret
			mov rdi, rax
			mov rsi, r12
			mov rdx, r13
			mov rcx, r14
			call _scan_strings_mod
			inc rbx
			jmp .lp
		.ret:
			mov rax, qword [g_strs + AVec.len]
			sub rax, r15
		end
		ret

		// ============================================================================
		// Function discovery
		// ============================================================================
		// _is_exec_va(mod=rdi, va=rsi) -> 1/0
	_is_exec_va:
		frame save rbx, r12, r13, r14, r15, locals(sec: u8[64]), align 16
			mov rbx, rdi
			mov r12, rsi
			mov rdi, rbx
			call offl.section_count
			mov r13, rax
			xor r14d, r14d
		.lp:
			cmp r14, r13
			jae .no
			mov rdi, rbx
			mov rsi, r14
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .nx
			mov rax, qword [rsp + offl.OfflineSec.flags]
			test rax, offl.OFLAG_EXEC
			jz .nx
			mov rax, qword [rsp + offl.OfflineSec.va]
			cmp r12, rax
			jb .nx
			mov rdx, qword [rsp + offl.OfflineSec.size]
			add rdx, rax
			cmp r12, rdx
			jb .yes
		.nx:
			inc r14
			jmp .lp
		.yes:
			mov eax, 1
			jmp .out
		.no:
			xor eax, eax
		.out:
		end
		ret

		// _func_add(mod=rdi, va=rsi, name_ptr=rdx, name_len=rcx, flags=r8, size_hint=r9) -> rax=1/0
	_func_add:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[128]), align 16
			// slots: [rsp+0..55]=FuncRec temp, [rsp+56]=mod, [rsp+64]=va,
			// [rsp+72]=name_ptr, [rsp+80]=name_len, [rsp+88]=flags, [rsp+96]=size_hint
			mov qword [rsp + 56], rdi
			mov qword [rsp + 64], rsi
			mov qword [rsp + 72], rdx
			mov qword [rsp + 80], rcx
			mov qword [rsp + 88], r8
			mov qword [rsp + 96], r9
			// search existing exact (mod,va)
			mov r10, qword [g_funcs + AVec.ptr]
			test r10, r10
			jz .new
			mov r11, qword [g_funcs + AVec.len]
			xor r12d, r12d
		.srch:
			cmp r12, r11
			jae .new
			imul rax, r12, FuncRec.SIZE
			lea r13, [r10 + rax]
			mov rax, qword [r13 + FuncRec.va]
			cmp rax, qword [rsp + 64]
			jne .srch_nx
			mov rax, qword [r13 + FuncRec.mod]
			cmp rax, qword [rsp + 56]
			jne .srch_nx
			// merge
			mov rax, qword [rsp + 88]
			or qword [r13 + FuncRec.flags], rax
			// if existing placeholder (flags & 7 == 0) and new named, replace name
			mov rax, qword [r13 + FuncRec.flags]
			// note: flags already OR'd; check old via new flags? simpler:
			mov rdx, qword [rsp + 88]
			and rdx, 7
			jz .merge_size
			// only replace if old name length 0 or stored name starts '<'; check via arena
			mov rcx, qword [g_arena + AVec.ptr]
			test rcx, rcx
			jz .replace_name
			add rcx, qword [r13 + FuncRec.name_off]
			cmp byte [rcx], '<'
			jne .merge_size
		.replace_name:
			mov rdi, qword [rsp + 72]
			mov rsi, qword [rsp + 80]
			test rdi, rdi
			jz .merge_size
			call _arena_append
			cmp rax, -1
			je .merge_size
			mov qword [r13 + FuncRec.name_off], rax
			mov rax, qword [rsp + 80]
			mov qword [r13 + FuncRec.name_len], rax
		.merge_size:
			mov rax, qword [r13 + FuncRec.size_hint]
			test rax, rax
			jnz .merged
			mov rax, qword [rsp + 96]
			mov qword [r13 + FuncRec.size_hint], rax
		.merged:
			mov eax, 1
			jmp .out
		.srch_nx:
			inc r12
			jmp .srch
		.new:
			// append name
			mov rdi, qword [rsp + 72]
			mov rsi, qword [rsp + 80]
			test rdi, rdi
			jnz .have_name
			lea rdi, [s_ph_func]
			mov esi, 6
		.have_name:
			mov qword [rsp + 72], rdi
			mov qword [rsp + 80], rsi
			call _arena_append
			cmp rax, -1
			je .fail
			mov r14, rax            // name_off
			xor eax, eax
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rax
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			mov qword [rsp + 48], rax
			mov rax, qword [rsp + 64]
			mov qword [rsp + FuncRec.va], rax
			mov qword [rsp + FuncRec.name_off], r14
			mov rax, qword [rsp + 80]
			mov qword [rsp + FuncRec.name_len], rax
			mov rax, qword [rsp + 56]
			mov qword [rsp + FuncRec.mod], rax
			mov rax, qword [rsp + 88]
			mov qword [rsp + FuncRec.flags], rax
			mov rax, qword [rsp + 96]
			mov qword [rsp + FuncRec.size_hint], rax
			lea rdi, [g_funcs]
			mov esi, FuncRec.SIZE
			lea rdx, [rsp]
			call _vec_push_raw
			test rax, rax
			jz .fail
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// _scan_func_end(mod=rdi, start=rsi, max_end=rdx) -> rax=end after first ret or max_end
	_scan_func_end:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[256]), align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [rsp + 192]
			call offl.va_ptr
			test rax, rax
			jz .max_end
			mov r14, rax
			mov r15, qword [rsp + 192]
			mov rax, r13
			sub rax, r12
			cmp r15, rax
			jbe .av_ok
			mov r15, rax
		.av_ok:
			mov eax, dword [rbx + pe.ModuleEntry.kind]
			mov edx, 64
			cmp eax, pe.MOD_PE32
			je .b32
			cmp eax, pe.MOD_ELF32
			jne .b_ok
		.b32:
			mov edx, 32
		.b_ok:
			mov qword [rsp + 200], rdx
			mov qword [rsp + 208], 0
		.lp:
			mov rax, qword [rsp + 208]
			cmp rax, qword [rsp + 192]
			jae .max_end
			lea rdi, [r14 + rax]
			mov rsi, qword [rsp + 192]
			sub rsi, rax
			mov rdx, r12
			add rdx, rax
			lea rcx, [rsp + 0]
			mov r8d, dword [rsp + 200]
			call dec.decode_structured_bits
			test eax, eax
			jnz .bad
			movzx ecx, byte [rsp + xt.X86Insn.length]
			test ecx, ecx
			jz .bad
			mov rax, qword [rsp + 208]
			add rax, rcx
			mov qword [rsp + 216], rax
			movzx eax, byte [rsp + xt.X86Insn.cf_class]
			cmp eax, xt.CF_RET
			jne .adv
			mov rax, r12
			add rax, qword [rsp + 216]
			cmp rax, r13
			jbe .ret
			jmp .max_end
		.ret:
			jmp .out
		.adv:
			mov rax, qword [rsp + 216]
			mov qword [rsp + 208], rax
			jmp .lp
		.bad:
			inc qword [rsp + 208]
			jmp .lp
		.max_end:
			mov rax, r13
		.out:
		end
		ret

		// _func_finalize() — sort by va and compute end_va
	_func_finalize:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[192]), align 16
			// [rsp+0..55]=key, [rsp+64..127]=sec, [rsp+128]=count
			mov r12, qword [g_funcs + AVec.len]
			mov qword [rsp + 128], r12
			test r12, r12
			jz .done
			// insertion sort
			mov r13d, 1
		.sort_outer:
			cmp r13, r12
			jae .sorted
			mov rax, qword [g_funcs + AVec.ptr]
			mov rcx, r13
			imul rcx, FuncRec.SIZE
			lea rsi, [rax + rcx]
			mov rdi, rsp
			mov edx, 56
			call mem.copy
			mov r14, r13             // j
		.sort_inner:
			test r14, r14
			jz .sort_place
			mov rax, qword [g_funcs + AVec.ptr]
			mov rcx, r14
			dec rcx
			imul rcx, FuncRec.SIZE
			lea r15, [rax + rcx]     // prev ptr
			mov rax, qword [r15 + FuncRec.va]
			cmp rax, qword [rsp + FuncRec.va]
			jbe .sort_place
			// shift prev -> prev+1
			mov rcx, r14
			imul rcx, FuncRec.SIZE
			mov rax, qword [g_funcs + AVec.ptr]
			lea rdi, [rax + rcx]
			mov rsi, r15
			mov edx, 56
			call mem.copy
			dec r14
			jmp .sort_inner
		.sort_place:
			mov rax, qword [g_funcs + AVec.ptr]
			mov rcx, r14
			imul rcx, FuncRec.SIZE
			lea rdi, [rax + rcx]
			mov rsi, rsp
			mov edx, 56
			call mem.copy
			inc r13
			jmp .sort_outer
		.sorted:
			// compute end_va
			xor r13d, r13d
		.end_loop:
			cmp r13, qword [rsp + 128]
			jae .done
			mov rax, qword [g_funcs + AVec.ptr]
			mov rcx, r13
			imul rcx, FuncRec.SIZE
			lea rbx, [rax + rcx]     // rec
			// candidate from next same-module func
			xor r14d, r14d           // cand = 0
			mov r15, r13
			inc r15
		.next_lp:
			cmp r15, qword [rsp + 128]
			jae .next_done
			mov rax, qword [g_funcs + AVec.ptr]
			mov rcx, r15
			imul rcx, FuncRec.SIZE
			lea r8, [rax + rcx]
			mov rax, qword [r8 + FuncRec.mod]
			cmp rax, qword [rbx + FuncRec.mod]
			jne .next_nx
			mov rax, qword [r8 + FuncRec.va]
			cmp rax, qword [rbx + FuncRec.va]
			jbe .next_nx
			mov r14, rax
			jmp .next_done
		.next_nx:
			inc r15
			jmp .next_lp
		.next_done:
			// size_hint
			mov rax, qword [rbx + FuncRec.size_hint]
			test rax, rax
			jz .use_cand
			add rax, qword [rbx + FuncRec.va]
			test r14, r14
			jz .set_end
			cmp rax, r14
			jbe .set_end
		.use_cand:
			mov rax, r14
			test rax, rax
			jnz .set_end
			// fallback: end of containing exec section
			mov rdi, qword [rbx + FuncRec.mod]
			call offl.section_count
			mov r15, rax
			xor r12d, r12d
		.sec_lp:
			cmp r12, r15
			jae .set_end_zero
			mov rdi, qword [rbx + FuncRec.mod]
			mov rsi, r12
			lea rdx, [rsp + 64]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + 64 + offl.OfflineSec.flags]
			test rax, offl.OFLAG_EXEC
			jz .sec_nx
			mov rax, qword [rsp + 64 + offl.OfflineSec.va]
			cmp qword [rbx + FuncRec.va], rax
			jb .sec_nx
			mov rcx, qword [rsp + 64 + offl.OfflineSec.size]
			add rcx, rax
			cmp qword [rbx + FuncRec.va], rcx
			jae .sec_nx
			mov rdx, rcx
			mov rdi, qword [rbx + FuncRec.mod]
			mov rsi, qword [rbx + FuncRec.va]
			call _scan_func_end
			jmp .set_end
		.sec_nx:
			inc r12
			jmp .sec_lp
		.set_end_zero:
			mov rax, qword [rbx + FuncRec.va]
			inc rax
		.set_end:
			cmp rax, qword [rbx + FuncRec.va]
			ja .end_ok
			mov rax, qword [rbx + FuncRec.va]
			inc rax
		.end_ok:
			mov qword [rbx + FuncRec.end_va], rax
			inc r13
			jmp .end_loop
		.done:
		end
		ret

		// _disc_exports(mod=rdi)
	_disc_exports:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi
			mov r12, qword [rbx + pe.ModuleEntry.exports + pe.PeVec.len]
			mov r13, qword [rbx + pe.ModuleEntry.exports + pe.PeVec.ptr]
			xor r14d, r14d
		.lp:
			cmp r14, r12
			jae .done
			imul rax, r14, pe.ExportEntry.SIZE
			lea r15, [r13 + rax]
			mov rsi, qword [r15 + pe.ExportEntry.rva]
			add rsi, qword [rbx + pe.ModuleEntry.base]
			mov rdi, rbx
			call _is_exec_va
			test eax, eax
			jz .nx
			mov rdi, rbx
			mov rsi, qword [r15 + pe.ExportEntry.rva]
			add rsi, qword [rbx + pe.ModuleEntry.base]
			mov rdx, qword [r15 + pe.ExportEntry.name_ptr]
			test rdx, rdx
			jnz .named
			lea rdx, [s_ph_export]
			mov ecx, 8
			jmp .go
		.named:
			mov ecx, dword [r15 + pe.ExportEntry.name_len]
		.go:
			mov r8d, 2
			xor r9d, r9d
			call _func_add
		.nx:
			inc r14
			jmp .lp
		.done:
		end
		ret

		// _disc_elf_syms(mod=rdi)
	_disc_elf_syms:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[224]), align 16
			// [rsp+0..63]=symsec, [rsp+64..127]=strsec, [rsp+128]=sec_idx,
			// [rsp+136]=sec_count, [rsp+144]=symptr, [rsp+152]=symcount,
			// [rsp+160]=strptr, [rsp+168]=strlen, [rsp+176]=i, [rsp+184]=shdr ptr
			mov rbx, rdi
			mov eax, dword [rbx + pe.ModuleEntry.kind]
			cmp eax, pe.MOD_ELF64
			jne .done
			mov rdi, rbx
			call offl.section_count
			mov qword [rsp + 136], rax
			mov qword [rsp + 128], 0
		.sec_lp:
			mov rax, qword [rsp + 128]
			cmp rax, qword [rsp + 136]
			jae .done
			mov rdi, rbx
			mov rsi, rax
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.sh_type]
			cmp rax, 2
			je .is_sym
			cmp rax, 11
			jne .sec_nx
		.is_sym:
			mov rax, qword [rsp + offl.OfflineSec.raw_len]
			cmp rax, 24
			jb .sec_nx
			mov rcx, rax
			xor edx, edx
			mov rax, rcx
			mov ecx, 24
			div rcx
			mov qword [rsp + 152], rax        // symcount
			mov rax, qword [rbx + pe.ModuleEntry.image_file]
			add rax, qword [rsp + offl.OfflineSec.raw_off]
			mov qword [rsp + 144], rax
			// resolve sh_link from ELF shdr
			mov rax, qword [rsp + 128]
			mov ecx, dword [rbx + pe.ModuleEntry.elf_shentsize]
			imul rax, rcx
			add rax, qword [rbx + pe.ModuleEntry.elf_shoff]
			lea rdx, [rax + 64]
			cmp rdx, qword [rbx + pe.ModuleEntry.image_size]
			ja .sec_nx
			mov rcx, qword [rbx + pe.ModuleEntry.image_file]
			add rcx, rax
			mov eax, dword [rcx + 40]         // sh_link
			mov rdi, rbx
			mov rsi, rax
			lea rdx, [rsp + 64]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rbx + pe.ModuleEntry.image_file]
			add rax, qword [rsp + 64 + offl.OfflineSec.raw_off]
			mov qword [rsp + 160], rax
			mov rax, qword [rsp + 64 + offl.OfflineSec.raw_len]
			mov qword [rsp + 168], rax
			mov qword [rsp + 176], 0
		.sym_lp:
			mov rax, qword [rsp + 176]
			cmp rax, qword [rsp + 152]
			jae .sec_nx
			imul rcx, rax, 24
			mov r8, qword [rsp + 144]
			add r8, rcx                        // sym ptr
			movzx eax, byte [r8 + 4]
			and eax, 0xf
			cmp eax, 2                         // STT_FUNC
			jne .sym_nx
			mov r9, qword [r8 + 8]             // st_value
			test r9, r9
			jz .sym_nx
			mov rax, qword [rbx + pe.ModuleEntry.image_base]
			cmp r9, rax
			jb .val_rel
			sub r9, rax
		.val_rel:
			// keep relative
		.val_base:
			add r9, qword [rbx + pe.ModuleEntry.base]
			mov rdi, rbx
			mov rsi, r9
			push r8
			push r9
			call _is_exec_va
			pop r9
			pop r8
			test eax, eax
			jz .sym_nx
			// name
			mov eax, dword [r8 + 0]            // st_name
			cmp rax, qword [rsp + 168]
			jae .sym_noname
			mov rdx, qword [rsp + 160]
			add rdx, rax
			mov rcx, qword [rsp + 168]
			sub rcx, rax
			// clamp at NUL
			xor r10d, r10d
		.nm_scan:
			cmp r10, rcx
			jae .nm_done
			cmp byte [rdx + r10], 0
			je .nm_done
			inc r10
			jmp .nm_scan
		.nm_done:
			mov rcx, r10
			jmp .sym_call
		.sym_noname:
			lea rdx, [s_ph_sym]
			mov ecx, 5
		.sym_call:
			// rdx=name ptr, rcx=name len, r9=va; need sym ptr for st_size
			mov qword [rsp + 192], r9          // save va
			mov rax, qword [rsp + 176]
			imul rax, 24
			add rax, qword [rsp + 144]         // sym ptr
			mov r9, qword [rax + 16]           // st_size
			mov rdi, rbx
			mov rsi, qword [rsp + 192]
			mov r8d, 4
			call _func_add
		.sym_nx:
			inc qword [rsp + 176]
			jmp .sym_lp
		.sec_nx:
			inc qword [rsp + 128]
			jmp .sec_lp
		.done:
		end
		ret

		// Wait: fix above sym_call stack hack by using straightforward reload; cleaned below later.

		// _disc_scan_sec(mod=rdi, sec_va=rsi, ptr=rdx, avail=rcx, bits=r8)
	_disc_scan_sec:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[320]), align 16
			// [rsp+0..191]=X86Insn, [rsp+192]=mod, [rsp+200]=sec_va,
			// [rsp+208]=ptr, [rsp+216]=avail, [rsp+224]=bits, [rsp+232]=i
			mov qword [rsp + 192], rdi
			mov qword [rsp + 200], rsi
			mov qword [rsp + 208], rdx
			mov qword [rsp + 216], rcx
			mov qword [rsp + 224], r8
			// pattern scan
			mov qword [rsp + 232], 0
		.pat_lp:
			mov rcx, qword [rsp + 232]
			cmp rcx, qword [rsp + 216]
			jae .call_start
			mov r8, qword [rsp + 208]
			movzx eax, byte [r8 + rcx]
			cmp al, 0x55
			je .pat_push
			cmp al, 0xf3
			je .pat_endbr
			cmp al, 0x48
			je .pat_sub48
			cmp al, 0x83
			je .pat_sub83
			cmp al, 0x81
			je .pat_sub81
			jmp .pat_nx
		.pat_push:
			// 55 48 89 e5 / 55 48 8b ec (64-bit)
			lea r9, [rcx + 3]
			cmp r9, qword [rsp + 216]
			jae .pat_push32
			cmp byte [r8 + rcx + 1], 0x48
			jne .pat_push32
			movzx r9d, byte [r8 + rcx + 2]
			movzx r10d, byte [r8 + rcx + 3]
			cmp r9d, 0x89
			jne .pat_x64_8b
			cmp r10d, 0xe5
			je .pat_add
			jmp .pat_push32
		.pat_x64_8b:
			cmp r9d, 0x8b
			jne .pat_push32
			cmp r10d, 0xec
			je .pat_add
		.pat_push32:
			// 55 8b ec / 55 89 e5 (32-bit)
			lea r9, [rcx + 2]
			cmp r9, qword [rsp + 216]
			jae .pat_nx
			movzx r9d, byte [r8 + rcx + 1]
			movzx r10d, byte [r8 + rcx + 2]
			cmp r9d, 0x8b
			jne .chk89
			cmp r10d, 0xec
			je .pat_add
		.chk89:
			cmp r9d, 0x89
			jne .pat_nx
			cmp r10d, 0xe5
			je .pat_add
			jmp .pat_nx
		.pat_endbr:
			lea r9, [rcx + 3]
			cmp r9, qword [rsp + 216]
			jae .pat_nx
			cmp byte [r8 + rcx + 1], 0x0f
			jne .pat_nx
			cmp byte [r8 + rcx + 2], 0x1e
			jne .pat_nx
			cmp byte [r8 + rcx + 3], 0xfa
			je .pat_add
			jmp .pat_nx
		.pat_sub48:
			lea r9, [rcx + 3]
			cmp r9, qword [rsp + 216]
			jae .pat_nx
			cmp byte [r8 + rcx + 1], 0x48
			jne .pat_nx
			cmp byte [r8 + rcx + 2], 0x83
			jne .pat_sub48_81
			cmp byte [r8 + rcx + 3], 0xec
			je .pat_add
			jmp .pat_nx
		.pat_sub48_81:
			cmp byte [r8 + rcx + 2], 0x81
			jne .pat_nx
			lea r9, [rcx + 6]
			cmp r9, qword [rsp + 216]
			jae .pat_nx
			cmp byte [r8 + rcx + 3], 0xec
			je .pat_add
			jmp .pat_nx
		.pat_sub83:
			lea r9, [rcx + 2]
			cmp r9, qword [rsp + 216]
			jae .pat_nx
			cmp byte [r8 + rcx + 1], 0xec
			je .pat_add
			jmp .pat_nx
		.pat_sub81:
			lea r9, [rcx + 5]
			cmp r9, qword [rsp + 216]
			jae .pat_nx
			cmp byte [r8 + rcx + 1], 0xec
			je .pat_add
			jmp .pat_nx
		.pat_add:
			mov rdi, qword [rsp + 192]
			mov rsi, qword [rsp + 200]
			add rsi, rcx
			lea rdx, [s_ph_prologue]
			mov ecx, 10
			mov r8d, 8
			xor r9d, r9d
			call _func_add
			mov rcx, qword [rsp + 232]
		.pat_nx:
			inc qword [rsp + 232]
			jmp .pat_lp

		.call_start:
			mov qword [rsp + 232], 0
		.call_lp:
			mov rax, qword [rsp + 232]
			cmp rax, qword [rsp + 216]
			jae .done
			mov rdi, qword [rsp + 208]
			add rdi, rax
			mov rsi, qword [rsp + 216]
			sub rsi, rax
			mov rdx, qword [rsp + 200]
			add rdx, rax
			lea rcx, [rsp + 0]
			mov r8d, dword [rsp + 224]
			call dec.decode_structured_bits
			test eax, eax
			jnz .call_bad
			movzx ecx, byte [rsp + xt.X86Insn.length]
			test ecx, ecx
			jz .call_bad
			movzx eax, byte [rsp + xt.X86Insn.cf_class]
			cmp eax, xt.CF_CALL
			jne .call_adv
			test dword [rsp + xt.X86Insn.prefixes], xt.PFX_HAS_TARGET
			jz .call_adv
			mov rsi, qword [rsp + xt.X86Insn.branch_target]
			mov rdi, qword [rsp + 192]
			push rcx
			call _is_exec_va
			pop rcx
			test eax, eax
			jz .call_adv
			mov rdi, qword [rsp + 192]
			mov rsi, qword [rsp + xt.X86Insn.branch_target]
			lea rdx, [s_ph_call]
			mov ecx, 6
			mov r8d, 16
			xor r9d, r9d
			call _func_add
			mov rcx, qword [rsp + 232]
			// reload length? use saved? We'll recompute from insn still intact
			movzx ecx, byte [rsp + xt.X86Insn.length]
			add qword [rsp + 232], rcx
			jmp .call_lp
		.call_adv:
			movzx ecx, byte [rsp + xt.X86Insn.length]
			add qword [rsp + 232], rcx
			jmp .call_lp
		.call_bad:
			inc qword [rsp + 232]
			jmp .call_lp
		.done:
		end
		ret

		// _disc_scan_exec(mod=rdi)
	_disc_scan_exec:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[192]), align 16
			// [rsp+0..63]=sec; [rsp+64]=sec_idx; [rsp+72]=sec_count;
			// [rsp+80]=raw_len; [rsp+88]=raw_ptr
			mov rbx, rdi
			xor r12d, r12d
			mov eax, dword [rbx + pe.ModuleEntry.kind]
			cmp eax, pe.MOD_PE32
			je .bits32
			cmp eax, pe.MOD_ELF32
			je .bits32
			mov r13d, 64
			jmp .bits_ok
		.bits32:
			mov r13d, 32
		.bits_ok:
			mov rdi, rbx
			call offl.section_count
			mov qword [rsp + 72], rax
			mov qword [rsp + 64], 0
		.sec_lp:
			mov rax, qword [rsp + 64]
			cmp rax, qword [rsp + 72]
			jae .done
			mov rdi, rbx
			mov rsi, rax
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.flags]
			test rax, offl.OFLAG_EXEC
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.raw_len]
			test rax, rax
			jz .sec_nx
			mov rcx, qword [rbx + pe.ModuleEntry.image_size]
			mov rdx, qword [rsp + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .raw_ok
			mov rax, rcx
		.raw_ok:
			mov qword [rsp + 80], rax
			mov rax, qword [rbx + pe.ModuleEntry.image_file]
			add rax, rdx
			mov qword [rsp + 88], rax
			mov rdi, rbx
			mov rsi, qword [rsp + offl.OfflineSec.va]
			mov rdx, qword [rsp + 88]
			mov rcx, qword [rsp + 80]
			mov r8d, r13d
			call _disc_scan_sec
		.sec_nx:
			inc qword [rsp + 64]
			jmp .sec_lp
		.done:
		end
		ret

		// discover_funcs(mod_filter=rdi or 0)
	discover_funcs:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[128]), align 16
			mov rbx, rdi
			mov qword [rsp + 0], 0
			xor r15d, r15d
			test rbx, rbx
			jz .loop_mods
			mov r15d, 1
			mov r12, rbx
			jmp .do_mod
		.loop_mods:
			call offl.module_num
			cmp qword [rsp + 0], rax     // use [rsp+0]=idx
			jae .all_done
			mov rdi, qword [rsp + 0]
			call offl.module_at
			test rax, rax
			jz .all_done
			mov r12, rax
			inc qword [rsp + 0]
			jmp .have_mod
		.do_mod:
			mov qword [rsp + 0], 1
		.have_mod:
			// entry
			mov eax, dword [r12 + pe.ModuleEntry.entry_rva]
			test eax, eax
			jz .no_entry
			mov rsi, qword [r12 + pe.ModuleEntry.base]
			add rsi, rax
			mov rdi, r12
			mov qword [rsp + 8], rsi
			call _is_exec_va
			test eax, eax
			jz .no_entry
			mov rdi, r12
			mov rsi, qword [rsp + 8]
			lea rdx, [s_ph_entry]
			mov ecx, 7
			mov r8d, 1
			xor r9d, r9d
			call _func_add
			// try export name for entry
		.no_entry:
			mov rdi, r12
			call _disc_exports
			mov rdi, r12
			call _disc_elf_syms
			mov rdi, r12
			call _disc_scan_exec
			cmp r15, 1
			jne .loop_mods
		.all_done:
		.finalize:
			call _func_finalize
		end
		ret

	func_count:
		mov rax, qword [g_funcs + AVec.len]
		ret

	func_ptr:
		cmp rdi, qword [g_funcs + AVec.len]
		jae .none
		mov rax, qword [g_funcs + AVec.ptr]
		test rax, rax
		jz .none
		imul rcx, rdi, FuncRec.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

		// find_func_va(va=rdi) -> FuncRec* containing va or 0
	find_func_va:
		mov r8, qword [g_funcs + AVec.ptr]
		test r8, r8
		jz .none
		mov r9, qword [g_funcs + AVec.len]
		xor ecx, ecx
	.lp:
		cmp rcx, r9
		jae .none
		imul rax, rcx, FuncRec.SIZE
		lea r10, [r8 + rax]
		cmp rdi, qword [r10 + FuncRec.va]
		jb .lp_nx
		cmp rdi, qword [r10 + FuncRec.end_va]
		jb .hit
	.lp_nx:
		inc rcx
		jmp .lp
	.hit:
		mov rax, r10
		ret
	.none:
		xor eax, eax
		ret

		// ============================================================================
		// Xref scanning
		// ============================================================================
		// _imm_matches(val=rdi, target=rsi, bits=rdx) -> rax 1/0
	_imm_matches:
		cmp rdi, rsi
		je .yes
		cmp rdx, 32
		je .low32
		// for 64-bit also accept 32-bit immediate equal to low32 target when target fits 32
		mov rax, rsi
		shr rax, 32
		test rax, rax
		jnz .no
	.low32:
		mov rax, rdi
		mov ecx, esi
		cmp eax, ecx
		je .yes
	.no:
		xor eax, eax
		ret
	.yes:
		mov eax, 1
		ret

		// _xref_add(from=rdi, to=rsi, mod=rdx, sec_idx=rcx, file_off=r8, kind=r9) -> rax=1/0
	_xref_add:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[64]), align 16
			// dedupe
			mov r10, qword [g_xrefs + AVec.ptr]
			mov r11, qword [g_xrefs + AVec.len]
			xor r12d, r12d
		.dup:
			cmp r12, r11
			jae .add
			imul rax, r12, XrefRec.SIZE
			add rax, r10
			cmp qword [rax + XrefRec.from_va], rdi
			jne .dup_nx
			cmp qword [rax + XrefRec.to_va], rsi
			jne .dup_nx
			cmp qword [rax + XrefRec.kind], r9
			jne .dup_nx
			cmp qword [rax + XrefRec.mod], rdx
			jne .dup_nx
			mov eax, 1
			jmp .out
		.dup_nx:
			inc r12
			jmp .dup
		.add:
			xor eax, eax
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rax
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			mov qword [rsp + XrefRec.from_va], rdi
			mov qword [rsp + XrefRec.to_va], rsi
			mov qword [rsp + XrefRec.mod], rdx
			mov qword [rsp + XrefRec.sec_idx], rcx
			mov qword [rsp + XrefRec.file_off], r8
			mov qword [rsp + XrefRec.kind], r9
			lea rdi, [g_xrefs]
			mov esi, XrefRec.SIZE
			lea rdx, [rsp]
			call _vec_push_raw
			test rax, rax
			jz .fail
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// _scan_xrefs_mod(mod=rdi, target=rsi)
	_scan_xrefs_mod:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[384]), align 16
			// [rsp+0..191]=insn, [rsp+192..255]=sec, [rsp+256]=mod, [rsp+264]=target,
			// [rsp+272]=sec_idx, [rsp+280]=sec_count, [rsp+288]=bits, [rsp+296]=ptr,
			// [rsp+304]=len, [rsp+312]=i, [rsp+320]=sec_va, [rsp+328]=raw_off
			mov qword [rsp + 256], rdi
			mov qword [rsp + 264], rsi
			mov eax, dword [rdi + pe.ModuleEntry.kind]
			mov edx, 64
			cmp eax, pe.MOD_PE32
			je .b32
			cmp eax, pe.MOD_ELF32
			jne .b_ok
		.b32:
			mov edx, 32
		.b_ok:
			mov qword [rsp + 288], rdx
			mov eax, edx
			xor edx, edx
			mov ecx, 8
			div ecx
			mov qword [rsp + 336], rax   // ptr width = bits/8
			mov rdi, qword [rsp + 256]
			call offl.section_count
			mov qword [rsp + 280], rax
			mov qword [rsp + 272], 0
		.sec_lp:
			mov rax, qword [rsp + 272]
			cmp rax, qword [rsp + 280]
			jae .done
			mov rdi, qword [rsp + 256]
			mov rsi, rax
			lea rdx, [rsp + 192]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + 192 + offl.OfflineSec.raw_len]
			test rax, rax
			jz .sec_nx
			mov rcx, qword [rsp + 256]
			mov rcx, qword [rcx + pe.ModuleEntry.image_size]
			mov rdx, qword [rsp + 192 + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .len_ok
			mov rax, rcx
		.len_ok:
			mov qword [rsp + 304], rax
			mov rcx, qword [rsp + 256]
			mov rax, qword [rcx + pe.ModuleEntry.image_file]
			add rax, rdx
			mov qword [rsp + 296], rax
			mov rax, qword [rsp + 192 + offl.OfflineSec.va]
			mov qword [rsp + 320], rax
			mov rax, qword [rsp + 192 + offl.OfflineSec.raw_off]
			mov qword [rsp + 328], rax
			mov rax, qword [rsp + 192 + offl.OfflineSec.flags]
			test rax, offl.OFLAG_EXEC
			jz .data_scan
			// code scan
			mov qword [rsp + 312], 0
		.code_lp:
			mov rax, qword [rsp + 312]
			cmp rax, qword [rsp + 304]
			jae .sec_nx
			mov rdi, qword [rsp + 296]
			add rdi, rax
			mov rsi, qword [rsp + 304]
			sub rsi, rax
			mov rdx, qword [rsp + 320]
			add rdx, rax
			lea rcx, [rsp + 0]
			mov r8d, dword [rsp + 288]
			call dec.decode_structured_bits
			test eax, eax
			jnz .code_bad
			movzx ecx, byte [rsp + xt.X86Insn.length]
			test ecx, ecx
			jz .code_bad
			// direct branch?
			movzx eax, byte [rsp + xt.X86Insn.cf_class]
			xor r10d, r10d
			cmp eax, xt.CF_CALL
			jne .chk_jmp
			mov r10d, XF_CALL
			jmp .chk_bt
		.chk_jmp:
			cmp eax, xt.CF_JMP
			jne .chk_jcc
			mov r10d, XF_JMP
			jmp .chk_bt
		.chk_jcc:
			cmp eax, xt.CF_JCC
			je .set_jcc
			cmp eax, xt.CF_LOOP
			jne .no_bt
		.set_jcc:
			mov r10d, XF_JCC
		.chk_bt:
			test dword [rsp + xt.X86Insn.prefixes], xt.PFX_HAS_TARGET
			jz .no_bt
			mov rax, qword [rsp + xt.X86Insn.branch_target]
			cmp rax, qword [rsp + 264]
			jne .no_bt
			mov rdi, qword [rsp + xt.X86Insn.address]
			mov rsi, qword [rsp + 264]
			mov rdx, qword [rsp + 256]
			mov rcx, qword [rsp + 272]
			mov r8, qword [rsp + xt.X86Insn.address]
			sub r8, qword [rsp + 320]
			add r8, qword [rsp + 328]
			mov r9, r10
			call _xref_add
		.no_bt:
			// operands
			movzx r12d, byte [rsp + xt.X86Insn.op_count]
			xor r13d, r13d
		.op_lp:
			cmp r13d, r12d
			jae .code_adv
			mov rax, r13
			shl rax, 5
			lea r14, [rsp + xt.X86Insn.operands + rax]
			movzx eax, byte [r14 + xt.X86Operand.kind]
			cmp eax, xt.OP_MEM
			je .op_mem
			cmp eax, xt.OP_IMM
			jne .op_nx
			mov rdi, qword [r14 + xt.X86Operand.imm_or_disp]
			mov rsi, qword [rsp + 264]
			mov rdx, qword [rsp + 288]
			call _imm_matches
			test eax, eax
			jz .op_nx
			lea r9d, [XF_IMM]
			jmp .op_add
		.op_mem:
			movzx eax, byte [r14 + xt.X86Operand.mem_flags]
			test eax, xt.MEM_RIP_REL
			jz .mem_disp
			mov rdi, qword [r14 + xt.X86Operand.rip_target]
			cmp rdi, qword [rsp + 264]
			jne .op_nx
			lea r9d, [XF_RIP]
			jmp .op_add
		.mem_disp:
			test eax, xt.MEM_HAS_DISP
			jz .op_nx
			mov rdi, qword [r14 + xt.X86Operand.imm_or_disp]
			mov rsi, qword [rsp + 264]
			mov rdx, qword [rsp + 288]
			call _imm_matches
			test eax, eax
			jz .op_nx
			lea r9d, [XF_DISP]
		.op_add:
			mov rdi, qword [rsp + xt.X86Insn.address]
			mov rsi, qword [rsp + 264]
			mov rdx, qword [rsp + 256]
			mov rcx, qword [rsp + 272]
			mov r8, qword [rsp + xt.X86Insn.address]
			sub r8, qword [rsp + 320]
			add r8, qword [rsp + 328]
			call _xref_add
		.op_nx:
			inc r13d
			jmp .op_lp

		.data_scan:
			mov rax, qword [rsp + 192 + offl.OfflineSec.flags]
			test rax, offl.OFLAG_EXEC
			jnz .sec_nx
			mov rax, qword [rsp + 304]
			mov rcx, qword [rsp + 336]       // ptr width
			cmp rax, rcx
			jb .sec_nx
			mov qword [rsp + 344], 0         // off
		.dp_lp:
			mov rax, qword [rsp + 344]
			mov rcx, qword [rsp + 336]
			lea rdx, [rax + rcx]
			cmp rdx, qword [rsp + 304]
			ja .sec_nx
			mov r8, qword [rsp + 296]
			add r8, rax
			cmp rcx, 4
			jne .dp_64
			mov eax, dword [r8]
			jmp .dp_val
		.dp_64:
			mov rax, qword [r8]
		.dp_val:
			cmp rax, qword [rsp + 264]
			jne .dp_nx
			mov rax, qword [rsp + 344]
			mov rdi, qword [rsp + 320]
			add rdi, rax
			mov rsi, qword [rsp + 264]
			mov rdx, qword [rsp + 256]
			mov rcx, qword [rsp + 272]
			mov r8, qword [rsp + 328]
			add r8, rax
			mov r9d, XF_DATA
			call _xref_add
		.dp_nx:
			mov rax, qword [rsp + 336]
			add qword [rsp + 344], rax
			jmp .dp_lp

		.code_bad:
			inc qword [rsp + 312]
			jmp .code_lp
		.code_adv:
			movzx ecx, byte [rsp + xt.X86Insn.length]
			add qword [rsp + 312], rcx
			jmp .code_lp
		.sec_nx:
			inc qword [rsp + 272]
			jmp .sec_lp
		.done:
		end
		ret

		// scan_xrefs(target=rdi, mod_filter=rsi)
	scan_xrefs:
		frame save rbx, r12, r13, align 16
			mov rbx, rdi
			mov r12, rsi
			test r12, r12
			jz .all
			mov rdi, r12
			mov rsi, rbx
			call _scan_xrefs_mod
			jmp .done
		.all:
			mov r13d, 0
		.lp:
			call offl.module_num
			cmp r13, rax
			jae .done
			mov rdi, r13
			call offl.module_at
			test rax, rax
			jz .done
			mov rdi, rax
			mov rsi, rbx
			call _scan_xrefs_mod
			inc r13
			jmp .lp
		.done:
		end
		ret

		// _scan_calls_mod(mod=rdi)
	_scan_calls_mod:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[352]), align 16
			// [rsp+0..191]=insn, [rsp+192..255]=sec, [rsp+256]=mod,
			// [rsp+264]=sec_idx, [rsp+272]=sec_count, [rsp+280]=bits,
			// [rsp+288]=ptr, [rsp+296]=len, [rsp+304]=i, [rsp+312]=sec_va, [rsp+320]=raw_off
			mov qword [rsp + 256], rdi
			mov eax, dword [rdi + pe.ModuleEntry.kind]
			mov edx, 64
			cmp eax, pe.MOD_PE32
			je .b32
			cmp eax, pe.MOD_ELF32
			jne .b_ok
		.b32:
			mov edx, 32
		.b_ok:
			mov qword [rsp + 280], rdx
			mov rdi, qword [rsp + 256]
			call offl.section_count
			mov qword [rsp + 272], rax
			mov qword [rsp + 264], 0
		.sec_lp:
			mov rax, qword [rsp + 264]
			cmp rax, qword [rsp + 272]
			jae .done
			mov rdi, qword [rsp + 256]
			mov rsi, rax
			lea rdx, [rsp + 192]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + 192 + offl.OfflineSec.flags]
			test rax, offl.OFLAG_EXEC
			jz .sec_nx
			mov rax, qword [rsp + 192 + offl.OfflineSec.raw_len]
			test rax, rax
			jz .sec_nx
			mov rcx, qword [rsp + 256]
			mov rcx, qword [rcx + pe.ModuleEntry.image_size]
			mov rdx, qword [rsp + 192 + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .len_ok
			mov rax, rcx
		.len_ok:
			mov qword [rsp + 296], rax
			mov rcx, qword [rsp + 256]
			mov rax, qword [rcx + pe.ModuleEntry.image_file]
			add rax, rdx
			mov qword [rsp + 288], rax
			mov rax, qword [rsp + 192 + offl.OfflineSec.va]
			mov qword [rsp + 312], rax
			mov rax, qword [rsp + 192 + offl.OfflineSec.raw_off]
			mov qword [rsp + 320], rax
			mov qword [rsp + 304], 0
		.code_lp:
			mov rax, qword [rsp + 304]
			cmp rax, qword [rsp + 296]
			jae .sec_nx
			mov rdi, qword [rsp + 288]
			add rdi, rax
			mov rsi, qword [rsp + 296]
			sub rsi, rax
			mov rdx, qword [rsp + 312]
			add rdx, rax
			lea rcx, [rsp + 0]
			mov r8d, dword [rsp + 280]
			call dec.decode_structured_bits
			test eax, eax
			jnz .bad
			movzx ecx, byte [rsp + xt.X86Insn.length]
			test ecx, ecx
			jz .bad
			movzx eax, byte [rsp + xt.X86Insn.cf_class]
			cmp eax, xt.CF_CALL
			jne .adv
			test dword [rsp + xt.X86Insn.prefixes], xt.PFX_HAS_TARGET
			jz .ind_call
			mov rdi, qword [rsp + xt.X86Insn.address]
			mov rsi, qword [rsp + xt.X86Insn.branch_target]
			mov rdx, qword [rsp + 256]
			mov rcx, qword [rsp + 264]
			mov r8, qword [rsp + xt.X86Insn.address]
			sub r8, qword [rsp + 312]
			add r8, qword [rsp + 320]
			mov r9d, XF_CALL
			call _xref_add
			jmp .adv
		.ind_call:
			// hint: if memory operand RIP-relative, record target as vtable slot address
			xor r10d, r10d
			movzx r11d, byte [rsp + xt.X86Insn.op_count]
			xor r12d, r12d
		.ind_op:
			cmp r12d, r11d
			jae .ind_add
			mov rax, r12
			shl rax, 5
			lea r14, [rsp + xt.X86Insn.operands + rax]
			cmp byte [r14 + xt.X86Operand.kind], xt.OP_MEM
			jne .ind_nx
			test byte [r14 + xt.X86Operand.mem_flags], xt.MEM_RIP_REL
			jz .ind_nx
			mov r10, qword [r14 + xt.X86Operand.rip_target]
		.ind_nx:
			inc r12d
			jmp .ind_op
		.ind_add:
			mov rdi, qword [rsp + xt.X86Insn.address]
			mov rsi, r10
			mov rdx, qword [rsp + 256]
			mov rcx, qword [rsp + 264]
			mov r8, qword [rsp + xt.X86Insn.address]
			sub r8, qword [rsp + 312]
			add r8, qword [rsp + 320]
			mov r9d, XF_IND
			call _xref_add
		.adv:
			movzx ecx, byte [rsp + xt.X86Insn.length]
			add qword [rsp + 304], rcx
			jmp .code_lp
		.bad:
			inc qword [rsp + 304]
			jmp .code_lp
		.sec_nx:
			inc qword [rsp + 264]
			jmp .sec_lp
		.done:
		end
		ret

		// scan_all_calls(mod_filter=rdi or 0)
	scan_all_calls:
		frame save rbx, r12, align 16
			mov rbx, rdi
			test rbx, rbx
			jz .all
			mov rdi, rbx
			call _scan_calls_mod
			jmp .done
		.all:
			mov r12d, 0
		.lp:
			call offl.module_num
			cmp r12, rax
			jae .done
			mov rdi, r12
			call offl.module_at
			test rax, rax
			jz .done
			mov rdi, rax
			call _scan_calls_mod
			inc r12
			jmp .lp
		.done:
		end
		ret

	xref_count:
		mov rax, qword [g_xrefs + AVec.len]
		ret

	xref_ptr:
		cmp rdi, qword [g_xrefs + AVec.len]
		jae .none
		mov rax, qword [g_xrefs + AVec.ptr]
		test rax, rax
		jz .none
		imul rcx, rdi, XrefRec.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

		// find_string_targets(text=rdi, len=rsi, mod_filter=rdx) -> count
	find_string_targets:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[192]), align 16
			// [rsp+0..63]=sec, [rsp+64]=mod filter, [rsp+72]=mod,
			// [rsp+80]=sec_idx, [rsp+88]=sec_count, [rsp+96]=ptr, [rsp+104]=len,
			// [rsp+112]=i, [rsp+120]=mod_idx, [rsp+128]=text ptr, [rsp+136]=text len
			mov qword [rsp + 128], rdi
			mov qword [rsp + 136], rsi
			mov qword [rsp + 64], rdx
			mov qword [g_matches + AVec.len], 0
			mov qword [rsp + 120], 0
		.mod_lp:
			cmp qword [rsp + 64], 0
			je .enum_mod
			cmp qword [rsp + 120], 0
			jne .done
			mov rax, qword [rsp + 64]
			mov qword [rsp + 72], rax
			jmp .have_mod
		.enum_mod:
			call offl.module_num
			mov rcx, qword [rsp + 120]
			cmp rcx, rax
			jae .done
			mov rdi, rcx
			call offl.module_at
			test rax, rax
			jz .done
			mov qword [rsp + 72], rax
		.have_mod:
			inc qword [rsp + 120]
			mov rdi, qword [rsp + 72]
			call offl.section_count
			mov qword [rsp + 88], rax
			mov qword [rsp + 80], 0
		.sec_lp:
			mov rax, qword [rsp + 80]
			cmp rax, qword [rsp + 88]
			jae .mod_lp
			mov rdi, qword [rsp + 72]
			mov rsi, rax
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.flags]
			test rax, offl.OFLAG_READ
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.raw_len]
			test rax, rax
			jz .sec_nx
			mov rcx, qword [rsp + 72]
			mov rcx, qword [rcx + pe.ModuleEntry.image_size]
			mov rdx, qword [rsp + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .len_ok
			mov rax, rcx
		.len_ok:
			mov qword [rsp + 104], rax
			mov rcx, qword [rsp + 72]
			mov rax, qword [rcx + pe.ModuleEntry.image_file]
			add rax, rdx
			mov qword [rsp + 96], rax
			mov qword [rsp + 112], 0
		.scan_lp:
			mov rax, qword [rsp + 112]
			mov rcx, qword [rsp + 136]
			lea rdx, [rax + rcx]
			cmp rdx, qword [rsp + 104]
			ja .sec_nx
			// compare
			mov rdi, qword [rsp + 96]
			add rdi, rax
			mov rsi, qword [rsp + 128]
			xor ecx, ecx
		.cmp_lp:
			cmp rcx, qword [rsp + 136]
			jae .found
			mov al, byte [rdi + rcx]
			cmp al, byte [rsi + rcx]
			jne .scan_nx
			inc rcx
			jmp .cmp_lp
		.found:
			mov rax, qword [rsp + offl.OfflineSec.va]
			add rax, qword [rsp + 112]
			mov qword [rsp + 144], rax
			lea rdi, [g_matches]
			mov esi, 8
			lea rdx, [rsp + 144]
			call _vec_push_raw
		.scan_nx:
			inc qword [rsp + 112]
			jmp .scan_lp
		.sec_nx:
			inc qword [rsp + 80]
			jmp .sec_lp
		.done:
			mov rax, qword [g_matches + AVec.len]
		end
		ret

	match_count:
		mov rax, qword [g_matches + AVec.len]
		ret

	match_at:
		cmp rdi, qword [g_matches + AVec.len]
		jae .none
		mov rax, qword [g_matches + AVec.ptr]
		test rax, rax
		jz .none
		mov rax, qword [rax + rdi * 8]
		ret
	.none:
		xor eax, eax
		ret

		// ============================================================================
		// CFG / basic blocks
		// ============================================================================
		// _vec_contains_u64(vec=rdi, val=rsi) -> rax 1/0
	_vec_contains_u64:
		mov r8, qword [rdi + AVec.ptr]
		test r8, r8
		jz .no
		mov r9, qword [rdi + AVec.len]
		xor ecx, ecx
	.lp:
		cmp rcx, r9
		jae .no
		cmp qword [r8 + rcx * 8], rsi
		je .yes
		inc rcx
		jmp .lp
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

		// _worklist_push(va=rdi)
	_worklist_push:
		frame save rbx, align 16
			sub rsp, 16
			mov qword [rsp], rdi
			lea rdi, [g_worklist]
			mov esi, 8
			mov rdx, rsp
			call _vec_push_raw
			add rsp, 16
		end
		ret

		// cfg_build(start_va=rdi, func_end=rsi, mod=rdx) -> rax=block count
	cfg_build:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[640]), align 16
			// Layout:
			// [rsp+0..191]=insn
			// [rsp+192..319]=lea_reg[16] u64
			// [rsp+320..383]=sec
			// [rsp+384]=mod, [rsp+392]=func_start, [rsp+400]=func_end,
			// [rsp+408]=bits, [rsp+416]=block_start, [rsp+424]=cur,
			// [rsp+432]=insn_count, [rsp+440]=term, [rsp+448]=succ1,
			// [rsp+456]=succ2, [rsp+464]=nsucc, [rsp+472]=table_va,
			// [rsp+480]=table_n, [rsp+488]=table_width, [rsp+496]=table_off,
			// [rsp+504]=ptr, [rsp+512]=avail, [rsp+520]=sec_va,
			// [rsp+528]=frame_end, [rsp+536]=block_va
			mov qword [rsp + 392], rdi
			mov qword [rsp + 400], rsi
			mov qword [rsp + 384], rdx
			// clear blocks/visited/worklist lengths
			mov qword [g_blocks + AVec.len], 0
			mov qword [g_visited + AVec.len], 0
			mov qword [g_worklist + AVec.len], 0
			// resolve mod/end if needed
			cmp qword [rsp + 384], 0
			jne .have_mod
			mov rdi, qword [rsp + 392]
			call pe.find_module_va
			mov qword [rsp + 384], rax
		.have_mod:
			mov rbx, qword [rsp + 384]
			test rbx, rbx
			jz .fail
			mov eax, dword [rbx + pe.ModuleEntry.kind]
			mov edx, 64
			cmp eax, pe.MOD_PE32
			je .b32
			cmp eax, pe.MOD_ELF32
			jne .b_ok
		.b32:
			mov edx, 32
		.b_ok:
			mov qword [rsp + 408], rdx
			// derive func end if 0 from exec section containing start
			cmp qword [rsp + 400], 0
			jnz .end_have
			mov rdi, rbx
			call offl.section_count
			mov r12, rax
			xor r13d, r13d
		.find_end_lp:
			cmp r13, r12
			jae .end_zero
			mov rdi, rbx
			mov rsi, r13
			lea rdx, [rsp + 320]
			call offl.section_at
			test eax, eax
			jz .find_end_nx
			test qword [rsp + 320 + offl.OfflineSec.flags], offl.OFLAG_EXEC
			jz .find_end_nx
			mov rax, qword [rsp + 320 + offl.OfflineSec.va]
			cmp qword [rsp + 392], rax
			jb .find_end_nx
			mov rcx, qword [rsp + 320 + offl.OfflineSec.size]
			add rcx, rax
			cmp qword [rsp + 392], rcx
			jae .find_end_nx
			mov qword [rsp + 400], rcx
			jmp .end_have
		.find_end_nx:
			inc r13
			jmp .find_end_lp
		.end_zero:
			mov rax, qword [rsp + 392]
			inc rax
			mov qword [rsp + 400], rax
		.end_have:
			// push initial block start
			mov rdi, qword [rsp + 392]
			call _worklist_push

		.work_lp:
			mov rax, qword [g_worklist + AVec.len]
			test rax, rax
			jz .work_done
			dec rax
			mov qword [g_worklist + AVec.len], rax
			mov rcx, qword [g_worklist + AVec.ptr]
			mov rdx, qword [rcx + rax * 8]
			mov qword [rsp + 416], rdx     // block_start
			// visited?
			lea rdi, [g_visited]
			mov rsi, rdx
			call _vec_contains_u64
			test eax, eax
			jnz .work_lp
			// add visited
			lea rdi, [g_visited]
			mov esi, 8
			lea rdx, [rsp + 416]
			call _vec_push_raw
			// init block locals
			mov rax, qword [rsp + 416]
			mov qword [rsp + 424], rax     // cur
			mov qword [rsp + 432], 0       // insn_count
			mov qword [rsp + 440], 0       // term
			mov qword [rsp + 448], 0       // succ1
			mov qword [rsp + 456], 0       // succ2
			mov qword [rsp + 464], 0       // nsucc
			mov qword [rsp + 472], 0       // table_va
			mov qword [rsp + 480], 0       // table_n
			mov qword [rsp + 488], 0       // table_width
			mov qword [rsp + 496], -1      // table_off
			// zero lea_reg[16]
			xor eax, eax
			mov ecx, 16
		.zlea:
			mov rdx, rcx
			dec rdx
			mov qword [rsp + 192 + rdx * 8], rax
			mov rcx, rdx
			jnz .zlea
			// get raw ptr at block start
			mov rdi, rbx
			mov rsi, qword [rsp + 416]
			lea rdx, [rsp + 512]           // avail out
			call offl.va_ptr
			test rax, rax
			jz .block_fail
			mov qword [rsp + 504], rax     // ptr base
			// block loop
		.blk_lp:
			mov rax, qword [rsp + 424]     // cur
			cmp rax, qword [rsp + 400]
			jae .blk_end_range
			// compute offset from block_start
			sub rax, qword [rsp + 416]
			cmp rax, qword [rsp + 512]
			jae .blk_end_range
			mov rcx, qword [rsp + 504]
			add rcx, rax
			mov rdi, rcx
			mov rsi, qword [rsp + 512]
			sub rsi, rax
			mov rdx, qword [rsp + 424]
			lea rcx, [rsp + 0]
			mov r8d, dword [rsp + 408]
			call dec.decode_structured_bits
			test eax, eax
			jnz .blk_invalid
			movzx r14d, byte [rsp + xt.X86Insn.length]
			test r14d, r14d
			jz .blk_invalid
			inc qword [rsp + 432]
			// lea tracking: opcode 0x8d map 1, opcount>=2, op0 reg, op1 mem rip
			cmp byte [rsp + xt.X86Insn.opcode_map], xt.MAP_1B
			jne .no_lea
			cmp byte [rsp + xt.X86Insn.opcode], 0x8d
			jne .no_lea
			cmp byte [rsp + xt.X86Insn.op_count], 2
			jb .no_lea
			cmp byte [rsp + xt.X86Insn.operands + xt.X86Operand.kind], xt.OP_REG
			jne .no_lea
			lea r8, [rsp + xt.X86Insn.operands + xt.X86Operand.SIZE]
			cmp byte [r8 + xt.X86Operand.kind], xt.OP_MEM
			jne .no_lea
			test byte [r8 + xt.X86Operand.mem_flags], xt.MEM_RIP_REL
			jz .no_lea
			movzx eax, byte [rsp + xt.X86Insn.operands + xt.X86Operand.reg_id]
			cmp eax, 16
			jae .no_lea
			mov rdx, qword [r8 + xt.X86Operand.rip_target]
			mov qword [rsp + 192 + rax * 8], rdx
		.no_lea:
			mov rax, qword [rsp + 424]
			lea rdx, [rax + r14]
			mov qword [rsp + 424], rdx     // next
			movzx eax, byte [rsp + xt.X86Insn.cf_class]
			cmp eax, xt.CF_RET
			je .term_ret
			cmp eax, xt.CF_JMP
			je .term_jmp
			cmp eax, xt.CF_JCC
			je .term_jcc
			cmp eax, xt.CF_LOOP
			je .term_jcc
			cmp eax, xt.CF_CALL
			je .term_call
			cmp eax, xt.CF_SYSCALL
			je .term_other
			cmp eax, xt.CF_INT
			je .term_other
			cmp eax, xt.CF_TRAP
			je .term_other
			cmp eax, xt.CF_IRET
			je .term_other
			// continue
			mov rax, qword [rsp + 424]
			cmp rax, qword [rsp + 400]
			jae .blk_end_range
			jmp .blk_lp

		.blk_end_range:
			mov qword [rsp + 440], BT_END
			mov rax, qword [rsp + 424]
			mov qword [rsp + 528], rax
			jmp .blk_emit
		.blk_invalid:
			mov qword [rsp + 440], BT_INVALID
			mov rax, qword [rsp + 424]
			cmp rax, qword [rsp + 416]
			ja .inv_end
			inc rax
		.inv_end:
			mov qword [rsp + 528], rax
			jmp .blk_emit
		.block_fail:
			mov qword [rsp + 440], BT_INVALID
			mov rax, qword [rsp + 416]
			mov qword [rsp + 528], rax
			jmp .blk_emit
		.term_ret:
			mov qword [rsp + 440], BT_RET
			mov rax, qword [rsp + 424]
			mov qword [rsp + 528], rax
			jmp .blk_emit
		.term_jmp:
			mov qword [rsp + 440], BT_JMP
			mov rax, qword [rsp + 424]
			mov qword [rsp + 528], rax
			test dword [rsp + xt.X86Insn.prefixes], xt.PFX_HAS_TARGET
			jz .jmp_indirect
			mov rdx, qword [rsp + xt.X86Insn.branch_target]
			cmp rdx, qword [rsp + 392]
			jb .blk_emit
			cmp rdx, qword [rsp + 400]
			jae .blk_emit
			mov qword [rsp + 448], rdx
			mov qword [rsp + 464], 1
			mov rdi, rdx
			call _worklist_push
			jmp .blk_emit
		.jmp_indirect:
			// scan operands for indexed mem jump table
			movzx r12d, byte [rsp + xt.X86Insn.op_count]
			xor r13d, r13d
		.sw_op_lp:
			cmp r13d, r12d
			jae .sw_no_table
			mov rax, r13
			shl rax, 5
			lea r15, [rsp + xt.X86Insn.operands + rax]
			cmp byte [r15 + xt.X86Operand.kind], xt.OP_MEM
			jne .sw_op_nx
			movzx eax, byte [r15 + xt.X86Operand.mem_index]
			cmp eax, xt.REG_NONE
			je .sw_op_nx
			movzx eax, byte [r15 + xt.X86Operand.mem_scale]
			cmp eax, 4
			je .sw_scale_ok
			cmp eax, 8
			jne .sw_op_nx
		.sw_scale_ok:
			mov qword [rsp + 488], rax     // width
			// resolve table_va
			xor r14d, r14d
			test byte [r15 + xt.X86Operand.mem_flags], xt.MEM_RIP_REL
			jz .sw_not_rip
			mov r14, qword [r15 + xt.X86Operand.rip_target]
			jmp .sw_have_table
		.sw_not_rip:
			movzx eax, byte [r15 + xt.X86Operand.mem_base]
			cmp eax, 16
			jae .sw_abs
			mov r14, qword [rsp + 192 + rax * 8]
			test r14, r14
			jz .sw_abs_try
			test byte [r15 + xt.X86Operand.mem_flags], xt.MEM_HAS_DISP
			jz .sw_have_table
			add r14, qword [r15 + xt.X86Operand.imm_or_disp]
			jmp .sw_have_table
		.sw_abs_try:
			// fallthrough to absolute disp if present
		.sw_abs:
			test byte [r15 + xt.X86Operand.mem_flags], xt.MEM_HAS_DISP
			jz .sw_op_nx
			mov r14, qword [r15 + xt.X86Operand.imm_or_disp]
		.sw_have_table:
			test r14, r14
			jz .sw_op_nx
			mov qword [rsp + 472], r14
			// recover targets
			mov qword [rsp + 480], 0
			mov qword [rsp + 496], -1
			// temp buf on stack [rsp+600..607]
			mov qword [rsp + 536], 0       // idx
			mov r12, qword [g_arena + AVec.len]   // table_off
			mov qword [rsp + 496], r12
		.sw_rec_lp:
			cmp qword [rsp + 536], 4096
			jae .sw_rec_done
			mov rax, qword [rsp + 536]
			imul rax, qword [rsp + 488]
			add rax, qword [rsp + 472]
			mov qword [rsp + 544], rax     // entry VA
			mov rdi, rax
			lea rsi, [rsp + 600]
			mov rdx, qword [rsp + 488]
			call offl.read_va
			cmp rax, qword [rsp + 488]
			jb .sw_rec_done
			mov rax, qword [rsp + 488]
			cmp rax, 4
			jne .sw_rd64
			mov eax, dword [rsp + 600]
			jmp .sw_rd_ok
		.sw_rd64:
			mov rax, qword [rsp + 600]
		.sw_rd_ok:
			// target must be within func [start, end)
			cmp rax, qword [rsp + 392]
			jb .sw_rec_done
			cmp rax, qword [rsp + 400]
			jae .sw_rec_done
			mov qword [rsp + 552], rax
			// append target to arena
			mov rdi, rax
			call _arena_append_u64
			cmp rax, -1
			je .sw_rec_done
			inc qword [rsp + 480]
			// push target to worklist
			mov rdi, qword [rsp + 552]
			call _worklist_push
			inc qword [rsp + 536]
			jmp .sw_rec_lp
		.sw_rec_done:
			cmp qword [rsp + 480], 0
			je .sw_no_table_clear
			mov qword [rsp + 440], BT_SWITCH
			mov rax, qword [rsp + 480]
			mov qword [rsp + 464], rax
			jmp .blk_emit
		.sw_no_table_clear:
			mov qword [rsp + 496], -1
		.sw_no_table:
			mov qword [rsp + 440], BT_JMP_IND
			jmp .blk_emit
		.sw_op_nx:
			inc r13d
			jmp .sw_op_lp
		.term_jcc:
			mov qword [rsp + 440], BT_JCC
			mov rax, qword [rsp + 424]
			mov qword [rsp + 528], rax
			test dword [rsp + xt.X86Insn.prefixes], xt.PFX_HAS_TARGET
			jz .jcc_fall
			mov rdx, qword [rsp + xt.X86Insn.branch_target]
			cmp rdx, qword [rsp + 392]
			jb .jcc_fall
			cmp rdx, qword [rsp + 400]
			jae .jcc_fall
			mov qword [rsp + 448], rdx
			mov qword [rsp + 464], 1
			mov rdi, rdx
			call _worklist_push
		.jcc_fall:
			mov rdx, qword [rsp + 424]
			cmp rdx, qword [rsp + 392]
			jb .blk_emit
			cmp rdx, qword [rsp + 400]
			jae .blk_emit
			cmp qword [rsp + 464], 0
			jne .jcc_fall2
			mov qword [rsp + 448], rdx
			inc qword [rsp + 464]
			jmp .jcc_fall_push
		.jcc_fall2:
			mov qword [rsp + 456], rdx
			mov qword [rsp + 464], 2
		.jcc_fall_push:
			mov rdi, rdx
			call _worklist_push
			jmp .blk_emit
		.term_call:
			mov qword [rsp + 440], BT_CALL
			mov rax, qword [rsp + 424]
			mov qword [rsp + 528], rax
			mov rdx, rax
			cmp rdx, qword [rsp + 392]
			jb .blk_emit
			cmp rdx, qword [rsp + 400]
			jae .blk_emit
			mov qword [rsp + 448], rdx
			mov qword [rsp + 464], 1
			mov rdi, rdx
			call _worklist_push
			jmp .blk_emit
		.term_other:
			mov qword [rsp + 440], BT_OTHER
			mov rax, qword [rsp + 424]
			mov qword [rsp + 528], rax

		.blk_emit:
			// build BlockRec at [rsp+560..639]
			xor eax, eax
			mov qword [rsp + 560], rax
			mov qword [rsp + 568], rax
			mov qword [rsp + 576], rax
			mov qword [rsp + 584], rax
			mov qword [rsp + 592], rax
			mov qword [rsp + 600], rax
			mov qword [rsp + 608], rax
			mov qword [rsp + 616], rax
			mov qword [rsp + 624], rax
			mov qword [rsp + 632], rax
			mov rax, qword [rsp + 416]
			mov qword [rsp + 560 + BlockRec.start], rax
			mov rax, qword [rsp + 528]
			mov qword [rsp + 560 + BlockRec.end_va], rax
			mov rax, qword [rsp + 432]
			mov qword [rsp + 560 + BlockRec.insn_count], rax
			mov rax, qword [rsp + 440]
			mov qword [rsp + 560 + BlockRec.term], rax
			mov rax, qword [rsp + 448]
			mov qword [rsp + 560 + BlockRec.succ1], rax
			mov rax, qword [rsp + 456]
			mov qword [rsp + 560 + BlockRec.succ2], rax
			mov rax, qword [rsp + 464]
			mov qword [rsp + 560 + BlockRec.nsucc], rax
			mov rax, qword [rsp + 496]
			mov qword [rsp + 560 + BlockRec.table_off], rax
			mov rax, qword [rsp + 480]
			mov qword [rsp + 560 + BlockRec.table_n], rax
			mov rax, qword [rsp + 472]
			mov qword [rsp + 560 + BlockRec.table_va], rax
			lea rdi, [g_blocks]
			mov esi, BlockRec.SIZE
			lea rdx, [rsp + 560]
			call _vec_push_raw
			jmp .work_lp

		.work_done:
			// sort blocks ascending by start (insertion sort)
			mov r12, qword [g_blocks + AVec.len]
			mov r13d, 1
		.sort_o:
			cmp r13, r12
			jae .sorted
			mov rax, qword [g_blocks + AVec.ptr]
			mov rcx, r13
			imul rcx, BlockRec.SIZE
			lea rsi, [rax + rcx]
			lea rdi, [rsp + 560]
			mov edx, 80
			call mem.copy
			mov r14, r13
		.sort_i:
			test r14, r14
			jz .sort_p
			mov rax, qword [g_blocks + AVec.ptr]
			mov rcx, r14
			dec rcx
			imul rcx, BlockRec.SIZE
			lea r15, [rax + rcx]
			mov rax, qword [r15 + BlockRec.start]
			cmp rax, qword [rsp + 560 + BlockRec.start]
			jbe .sort_p
			mov rcx, r14
			imul rcx, BlockRec.SIZE
			mov rax, qword [g_blocks + AVec.ptr]
			lea rdi, [rax + rcx]
			mov rsi, r15
			mov edx, 80
			call mem.copy
			dec r14
			jmp .sort_i
		.sort_p:
			mov rax, qword [g_blocks + AVec.ptr]
			mov rcx, r14
			imul rcx, BlockRec.SIZE
			lea rdi, [rax + rcx]
			lea rsi, [rsp + 560]
			mov edx, 80
			call mem.copy
			inc r13
			jmp .sort_o
		.sorted:
			mov rax, qword [g_blocks + AVec.len]
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	cfg_count:
		mov rax, qword [g_blocks + AVec.len]
		ret

	cfg_ptr:
		cmp rdi, qword [g_blocks + AVec.len]
		jae .none
		mov rax, qword [g_blocks + AVec.ptr]
		test rax, rax
		jz .none
		imul rcx, rdi, BlockRec.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

		// block_table_target(block=rdi, idx=rsi) -> rax
	block_table_target:
		mov rax, qword [rdi + BlockRec.table_off]
		mov rcx, rsi
		shl rcx, 3
		add rax, rcx
		add rax, qword [g_arena + AVec.ptr]
		mov rax, qword [rax]
		ret

		// ============================================================================
		// Vtable / code-pointer table recovery
		// ============================================================================
		// scan_vtables(mod_filter=rdi or 0)
	scan_vtables:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[192]), align 16
			// [rsp+0..63]=sec; [rsp+64]=mod filter; [rsp+72]=mod;
			// [rsp+80]=mod_idx; [rsp+88]=sec_idx; [rsp+96]=sec_count;
			// [rsp+104]=ptr; [rsp+112]=len; [rsp+120]=width; [rsp+128]=off;
			// [rsp+136]=start_off; [rsp+144]=count; [rsp+152]=base_va;
			// [rsp+160]=raw_off
			mov qword [rsp + 64], rdi
			mov qword [g_vtabs + AVec.len], 0
			mov qword [rsp + 80], 0
		.mod_lp:
			cmp qword [rsp + 64], 0
			je .enum_mod
			cmp qword [rsp + 80], 0
			jne .done
			mov rax, qword [rsp + 64]
			mov qword [rsp + 72], rax
			jmp .have_mod
		.enum_mod:
			call offl.module_num
			mov rcx, qword [rsp + 80]
			cmp rcx, rax
			jae .done
			mov rdi, rcx
			call offl.module_at
			test rax, rax
			jz .done
			mov qword [rsp + 72], rax
		.have_mod:
			inc qword [rsp + 80]
			mov rbx, qword [rsp + 72]
			mov eax, dword [rbx + pe.ModuleEntry.kind]
			mov edx, 8
			cmp eax, pe.MOD_PE32
			je .w4
			cmp eax, pe.MOD_ELF32
			jne .w_ok
		.w4:
			mov edx, 4
		.w_ok:
			mov qword [rsp + 120], rdx
			mov rdi, rbx
			call offl.section_count
			mov qword [rsp + 96], rax
			mov qword [rsp + 88], 0
		.sec_lp:
			mov rax, qword [rsp + 88]
			cmp rax, qword [rsp + 96]
			jae .mod_lp
			mov rdi, rbx
			mov rsi, rax
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.flags]
			test rax, offl.OFLAG_EXEC
			jnz .sec_nx
			test rax, offl.OFLAG_READ
			jz .sec_nx
			mov rax, qword [rsp + offl.OfflineSec.raw_len]
			cmp rax, qword [rsp + 120]
			jb .sec_nx
			mov rcx, qword [rbx + pe.ModuleEntry.image_size]
			mov rdx, qword [rsp + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .len_ok
			mov rax, rcx
		.len_ok:
			mov qword [rsp + 112], rax
			mov rax, qword [rbx + pe.ModuleEntry.image_file]
			add rax, rdx
			mov qword [rsp + 104], rax
			mov rax, qword [rsp + offl.OfflineSec.va]
			mov qword [rsp + 152], rax
			mov rax, qword [rsp + offl.OfflineSec.raw_off]
			mov qword [rsp + 160], rax
			mov qword [rsp + 128], 0
		.off_lp:
			mov rax, qword [rsp + 128]
			mov rcx, qword [rsp + 120]
			lea rdx, [rax + rcx]
			cmp rdx, qword [rsp + 112]
			ja .sec_nx
			mov r8, qword [rsp + 104]
			add r8, rax
			cmp rcx, 4
			jne .rd64
			mov eax, dword [r8]
			jmp .rd_ok
		.rd64:
			mov rax, qword [r8]
		.rd_ok:
			mov rdi, rbx
			mov rsi, rax
			push rax
			call _is_exec_va
			pop r8
			test eax, eax
			jz .off_nx
			// run start
			mov rax, qword [rsp + 128]
			mov qword [rsp + 136], rax
			mov qword [rsp + 144], 0
		.run_lp:
			mov rax, qword [rsp + 128]
			mov rcx, qword [rsp + 120]
			lea rdx, [rax + rcx]
			cmp rdx, qword [rsp + 112]
			ja .run_done
			mov r8, qword [rsp + 104]
			add r8, rax
			cmp rcx, 4
			jne .run64
			mov eax, dword [r8]
			jmp .run_val
		.run64:
			mov rax, qword [r8]
		.run_val:
			mov qword [rsp + 168], rax
			mov rdi, rbx
			mov rsi, rax
			call _is_exec_va
			test eax, eax
			jz .run_done
			inc qword [rsp + 144]
			mov rax, qword [rsp + 120]
			add qword [rsp + 128], rax
			jmp .run_lp
		.run_done:
			cmp qword [rsp + 144], 2
			jae .run_emit
			mov rax, qword [rsp + 136]
			mov qword [rsp + 128], rax
			jmp .off_nx
		.run_emit:
			// push VtableRec at rsp+... use [rsp+176] temp? need 48 bytes, locals 192; use sub rsp? Let's use push 64 bytes
			sub rsp, 64
			xor eax, eax
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rax
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			mov rax, qword [rsp + 64 + 152]
			add rax, qword [rsp + 64 + 136]
			mov qword [rsp + VtableRec.table_va], rax
			mov rax, rbx
			mov qword [rsp + VtableRec.mod], rax
			mov rax, qword [rsp + 64 + 88]
			mov qword [rsp + VtableRec.sec_idx], rax
			mov rax, qword [rsp + 64 + 144]
			mov qword [rsp + VtableRec.count], rax
			mov rax, qword [rsp + 64 + 120]
			mov qword [rsp + VtableRec.width], rax
			mov rax, qword [rsp + 64 + 160]
			add rax, qword [rsp + 64 + 136]
			mov qword [rsp + VtableRec.file_off], rax
			lea rdi, [g_vtabs]
			mov esi, VtableRec.SIZE
			lea rdx, [rsp]
			call _vec_push_raw
			add rsp, 64
			jmp .off_lp
		.off_nx:
			mov rax, qword [rsp + 120]
			add qword [rsp + 128], rax
			jmp .off_lp
		.sec_nx:
			inc qword [rsp + 88]
			jmp .sec_lp
		.done:
		end
		ret

	vtable_count:
		mov rax, qword [g_vtabs + AVec.len]
		ret

	vtable_ptr:
		cmp rdi, qword [g_vtabs + AVec.len]
		jae .none
		mov rax, qword [g_vtabs + AVec.ptr]
		test rax, rax
		jz .none
		imul rcx, rdi, VtableRec.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

		// find_string_first(text_ptr=rdi, len=rsi) -> rax=first matching string VA or 0
	find_string_first:
		frame save rbx, r12, r13, r14, align 16
			mov r12, rdi
			mov r13, rsi
			call str_count
			mov rbx, rax            // old count
			xor edi, edi            // all modules
			mov esi, 4
			mov rdx, r12
			mov rcx, r13
			call scan_strings
			call str_count
			cmp rax, rbx
			jbe .none
			mov rdi, rbx
			call str_ptr
			test rax, rax
			jz .none
			mov rax, qword [rax + StrRec.va]
			jmp .out
		.none:
			xor eax, eax
		.out:
		end
		ret

		// find_imm_first(val=rdi) -> rax=first matching raw immediate/data VA or 0
	find_imm_first:
		frame save rbx, r12, r13, r14, r15, locals(sec: u8[160]), align 16
			// [rsp+64]=mod_idx, [rsp+72]=mod_count, [rsp+80]=sec_idx, [rsp+88]=sec_count, [rsp+96]=raw_len, [rsp+104]=scan_idx
			mov r12, rdi            // value
			mov r13d, 4
			mov rax, r12
			shr rax, 32
			test rax, rax
			jz .sz_ok
			mov r13d, 8
		.sz_ok:
			mov qword [rsp + 64], 0
			call offl.module_num
			mov qword [rsp + 72], rax
		.mod_lp:
			mov rax, qword [rsp + 64]
			cmp rax, qword [rsp + 72]
			jae .none
			mov rdi, rax
			call offl.module_at
			test rax, rax
			jz .none
			mov r14, rax            // mod
			mov rdi, r14
			call offl.section_count
			mov qword [rsp + 88], rax
			mov qword [rsp + 80], 0
		.sec_lp:
			mov rax, qword [rsp + 80]
			cmp rax, qword [rsp + 88]
			jae .mod_nx
			mov rdi, r14
			mov rsi, rax
			lea rdx, [rsp + 0]
			call offl.section_at
			test eax, eax
			jz .sec_nx
			mov rax, qword [rsp + 0 + offl.OfflineSec.flags]
			test rax, offl.OFLAG_READ
			jz .sec_nx
			mov rax, qword [rsp + 0 + offl.OfflineSec.raw_len]
			mov rcx, qword [r14 + pe.ModuleEntry.image_size]
			mov rdx, qword [rsp + 0 + offl.OfflineSec.raw_off]
			cmp rdx, rcx
			jae .sec_nx
			sub rcx, rdx
			cmp rax, rcx
			jbe .len_ok
			mov rax, rcx
		.len_ok:
			mov qword [rsp + 96], rax
			cmp rax, r13
			jb .sec_nx
			mov r15, qword [r14 + pe.ModuleEntry.image_file]
			add r15, rdx            // raw base ptr
			mov rax, qword [rsp + 0 + offl.OfflineSec.va]
			mov qword [rsp + 112], rax
			mov qword [rsp + 104], 0
		.scan_lp:
			mov rax, qword [rsp + 104]
			lea rcx, [rax + r13]
			cmp rcx, qword [rsp + 96]
			ja .sec_nx
			// compare value little-endian
			mov r8, qword [rsp + 104]
			lea r9, [r15 + r8]
			cmp r13d, 4
			jne .cmp8
			mov eax, dword [r9]
			mov ecx, r12d
			cmp eax, ecx
			je .found
			jmp .scan_nx
		.cmp8:
			mov rax, qword [r9]
			cmp rax, r12
			je .found
		.scan_nx:
			inc qword [rsp + 104]
			jmp .scan_lp
		.found:
			mov rax, qword [rsp + 112]
			add rax, qword [rsp + 104]
			jmp .out
		.sec_nx:
			inc qword [rsp + 80]
			jmp .sec_lp
		.mod_nx:
			inc qword [rsp + 64]
			jmp .mod_lp
		.none:
			xor eax, eax
		.out:
		end
		ret
end
end
