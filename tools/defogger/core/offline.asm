// tools/defogger/core/offline.asm — Offline PE32/PE32+/ELF64 section model and bounded image reader
// Dependencies: std/mem.hydro, defogger/core/pe.asm
// Regions: text (no owned state; section/segment views live in pe.ModuleEntry)

import "std/mem.hydro" as mem
import "defogger/core/pe.asm" as pe


// Section descriptor (64 bytes)
struct OfflineSec
	name_ptr: u64               // +0
	name_len: u64               // +8
	va:       u64               // +16  runtime VA of section start
	size:     u64               // +24  virtual size in bytes
	raw_off:  u64               // +32  file offset of raw bytes
	raw_len:  u64               // +40  raw readable bytes
	flags:    u64               // +48  bit0=exec, bit1=write, bit2=read/alloc
	sh_type:  u64               // +56  ELF sh_type (0 for PE)
end
assert OfflineSec.SIZE == 64
assert OfflineSec.va == 16
assert OfflineSec.raw_off == 32
assert OfflineSec.flags == 48

OFLAG_EXEC  = 1
OFLAG_WRITE = 2
OFLAG_READ  = 4

if_arch x86_64
	contract section_count
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, flags
		stack_max 0
		stack_net 0
	end
	contract _trim_name_len
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, flags
		stack_max 0
		stack_net 0
	end
	contract section_at
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract va_ptr
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 176
		stack_net 0
	end
	contract read_va
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 208
		stack_net 0
	end
	contract has_images
		inputs    none
		outputs   rax
		clobbers  rax, rcx, flags
		stack_max 0
		stack_net 0
	end
	contract module_at
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract module_num
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
end

region rodata, align=8
if_arch x86_64
	s_sec_text:   byte ".text", 0
	s_sec_data:   byte ".data", 0
	s_sec_rodata: byte ".rodata", 0
	s_sec_load:   byte ".load", 0
end
end

region text
if_arch x86_64
	// module_num() -> count of loaded modules
	module_num:
		mov rax, qword [pe._g_pe + pe.PeVec.len]
		ret

		// module_at(index=rdi) -> ModuleEntry* or 0
	module_at:
		mov rcx, qword [pe._g_pe + pe.PeVec.len]
		cmp rdi, rcx
		jae .none
		mov rax, qword [pe._g_pe + pe.PeVec.ptr]
		test rax, rax
		jz .none
		imul rcx, rdi, pe.ModuleEntry.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

		// has_images() -> rax=1 if at least one module loaded
	has_images:
		xor eax, eax
		cmp qword [pe._g_pe + pe.PeVec.len], 0
		setne al
		ret

		// section_count(mod=rdi) -> rax
	section_count:
		mov eax, dword [rdi + pe.ModuleEntry.kind]
		cmp eax, pe.MOD_PE32
		je .pe
		cmp eax, pe.MOD_PE32P
		je .pe
		cmp eax, pe.MOD_ELF64
		je .elf
		xor eax, eax
		ret
	.pe:
		mov eax, dword [rdi + pe.ModuleEntry.num_sections]
		ret
	.elf:
		mov eax, dword [rdi + pe.ModuleEntry.elf_shnum]
		test eax, eax
		jnz .elf_ret
		mov eax, dword [rdi + pe.ModuleEntry.elf_phnum]
	.elf_ret:
		ret

		// _trim_name_len(ptr=rdi, max=rsi) -> rax
	_trim_name_len:
		xor eax, eax
	.lp:
		cmp rax, rsi
		jae .done
		cmp byte [rdi + rax], 0
		je .done
		inc rax
		jmp .lp
	.done:
		ret

		// section_at(mod=rdi, idx=rsi, out=rdx) -> rax=1/0
	section_at:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi            // mod
			mov r12, rsi            // idx
			mov r13, rdx            // out
			// zero out 64 bytes
			xor eax, eax
			mov qword [r13 + 0], rax
			mov qword [r13 + 8], rax
			mov qword [r13 + 16], rax
			mov qword [r13 + 24], rax
			mov qword [r13 + 32], rax
			mov qword [r13 + 40], rax
			mov qword [r13 + 48], rax
			mov qword [r13 + 56], rax
			mov r14, qword [rbx + pe.ModuleEntry.image_file]
			test r14, r14
			jz .fail
			mov r15, qword [rbx + pe.ModuleEntry.image_size]
			mov eax, dword [rbx + pe.ModuleEntry.kind]
			cmp eax, pe.MOD_PE32
			je .pe_sec
			cmp eax, pe.MOD_PE32P
			je .pe_sec
			cmp eax, pe.MOD_ELF64
			je .elf_sec
			jmp .fail

		.pe_sec:
			mov eax, dword [rbx + pe.ModuleEntry.num_sections]
			cmp r12, rax
			jae .fail
			mov rax, qword [rbx + pe.ModuleEntry.sec_off]
			imul rcx, r12, 40
			jo .fail
			add rax, rcx
			jc .fail
			cmp rax, r15
			ja .fail
			mov rdx, r15
			sub rdx, rax
			cmp rdx, 40
			jb .fail
			lea r8, [r14 + rax]     // section header ptr
			mov qword [r13 + OfflineSec.name_ptr], r8
			mov rdi, r8
			mov esi, 8
			call _trim_name_len
			mov qword [r13 + OfflineSec.name_len], rax
			// VirtualSize +8, VirtualAddress +12
			mov eax, dword [r8 + 12]
			add rax, qword [rbx + pe.ModuleEntry.base]
			mov qword [r13 + OfflineSec.va], rax
			mov eax, dword [r8 + 8]           // vsize
			mov ecx, dword [r8 + 16]          // raw size
			cmp rax, rcx
			jae .sz_ok
			mov eax, ecx
		.sz_ok:
			mov qword [r13 + OfflineSec.size], rax
			mov eax, dword [r8 + 20]          // raw ptr
			mov qword [r13 + OfflineSec.raw_off], rax
			mov ecx, dword [r8 + 16]          // raw size
			cmp rax, r15
			jae .raw_zero
			mov rdx, r15
			sub rdx, rax
			cmp rcx, rdx
			jbe .raw_ok
			mov rcx, rdx
		.raw_zero:
			test rax, rax
			jnz .raw_done
			// raw_off == 0 with raw_size > 0 still handled above; clamp
		.raw_ok:
			mov qword [r13 + OfflineSec.raw_len], rcx
		.raw_done:
			mov eax, dword [r8 + 36]          // Characteristics
			xor ecx, ecx
			test eax, 0x20000000
			jz .pe_not_exec
			or ecx, OFLAG_EXEC | OFLAG_READ
		.pe_not_exec:
			test eax, 0x40000000
			jz .pe_not_read
			or ecx, OFLAG_READ
		.pe_not_read:
			test eax, 0x80000000
			jz .pe_not_write
			or ecx, OFLAG_WRITE
		.pe_not_write:
			mov qword [r13 + OfflineSec.flags], rcx
			mov qword [r13 + OfflineSec.sh_type], 0
			mov eax, 1
			jmp .out

		.elf_sec:
			mov eax, dword [rbx + pe.ModuleEntry.elf_shnum]
			test eax, eax
			jz .elf_ph_sec
			cmp r12, rax
			jae .fail
			mov r8, qword [rbx + pe.ModuleEntry.elf_shoff]
			mov ecx, dword [rbx + pe.ModuleEntry.elf_shentsize]
			cmp ecx, 64
			jb .fail
			mov rax, r12
			imul rax, rcx
			jo .fail
			add r8, rax
			jc .fail
			cmp r8, r15
			ja .fail
			mov rdx, r15
			sub rdx, r8
			cmp rdx, 64
			jb .fail
			lea r9, [r14 + r8]      // shdr ptr
			mov eax, dword [r9 + 0]           // sh_name
			mov r10d, dword [r9 + 4]          // sh_type
			mov qword [r13 + OfflineSec.sh_type], r10
			mov r11, qword [r9 + 16]          // sh_addr
			mov rdx, qword [rbx + pe.ModuleEntry.image_base]
			cmp r11, rdx
			jb .elf_va_zero
			sub r11, rdx
			add r11, qword [rbx + pe.ModuleEntry.base]
			jmp .elf_va_set
		.elf_va_zero:
			xor r11d, r11d
		.elf_va_set:
			mov qword [r13 + OfflineSec.va], r11
			mov r11, qword [r9 + 32]          // sh_size
			mov qword [r13 + OfflineSec.size], r11
			mov rsi, qword [r9 + 24]          // sh_offset
			mov qword [r13 + OfflineSec.raw_off], rsi
			// SHT_NOBITS = 8 => raw_len 0
			cmp r10d, 8
			je .elf_raw_zero
			cmp rsi, r15
			jae .elf_raw_zero
			mov rdx, r15
			sub rdx, rsi
			cmp r11, rdx
			jbe .elf_raw_ok
			mov r11, rdx
		.elf_raw_ok:
			mov qword [r13 + OfflineSec.raw_len], r11
			jmp .elf_flags
		.elf_raw_zero:
			mov qword [r13 + OfflineSec.raw_len], 0
		.elf_flags:
			mov r11, qword [r9 + 8]           // sh_flags
			xor ecx, ecx
			test r11, 4                       // SHF_EXECINSTR
			jz .elf_ne
			or ecx, OFLAG_EXEC
		.elf_ne:
			test r11, 2                       // SHF_ALLOC
			jz .elf_na
			or ecx, OFLAG_READ
		.elf_na:
			test r11, 1                       // SHF_WRITE
			jz .elf_nw
			or ecx, OFLAG_WRITE
		.elf_nw:
			mov qword [r13 + OfflineSec.flags], rcx
			// Resolve section name via shstrtab
			mov ecx, dword [rbx + pe.ModuleEntry.elf_shstrndx]
			mov edx, dword [rbx + pe.ModuleEntry.elf_shnum]
			cmp rcx, rdx
			jae .elf_ok
			mov r8, qword [rbx + pe.ModuleEntry.elf_shoff]
			mov edx, dword [rbx + pe.ModuleEntry.elf_shentsize]
			cmp edx, 64
			jb .elf_ok
			imul rcx, rdx
			jo .elf_ok
			add r8, rcx
			jc .elf_ok
			cmp r8, r15
			ja .elf_ok
			mov rdx, r15
			sub rdx, r8
			cmp rdx, 64
			jb .elf_ok
			lea r9, [r14 + r8]
			mov r10, qword [r9 + 24]          // strtab sh_offset
			mov r11, qword [r9 + 32]          // strtab sh_size
			// reload sh_name from original shdr via recompute
			mov rsi, qword [rbx + pe.ModuleEntry.elf_shoff]
			mov edx, dword [rbx + pe.ModuleEntry.elf_shentsize]
			mov rcx, r12
			imul rcx, rdx
			jo .elf_ok
			add rsi, rcx
			jc .elf_ok
			cmp rsi, r15
			ja .elf_ok
			mov rdx, r15
			sub rdx, rsi
			cmp rdx, 64
			jb .elf_ok
			lea r9, [r14 + rsi]
			mov eax, dword [r9 + 0]           // sh_name
			cmp rax, r11
			jae .elf_ok
			cmp r10, r15
			jae .elf_ok
			mov rcx, r15
			sub rcx, r10
			cmp r11, rcx
			ja .elf_ok
			lea rdx, [r10 + rax]
			add rdx, r14
			mov qword [r13 + OfflineSec.name_ptr], rdx
			mov rsi, r11
			sub rsi, rax
			mov rdi, rdx
			call _trim_name_len
			mov qword [r13 + OfflineSec.name_len], rax
			jmp .elf_ok
		.elf_ph_sec:
			mov eax, dword [rbx + pe.ModuleEntry.elf_phnum]
			cmp r12, rax
			jae .fail
			mov ecx, dword [rbx + pe.ModuleEntry.elf_phentsize]
			cmp ecx, 56
			jb .fail
			mov rdx, r12
			imul rdx, rcx
			jo .fail
			mov rax, qword [rbx + pe.ModuleEntry.elf_phoff]
			add rax, rdx
			jc .fail
			cmp rax, r15
			ja .fail
			mov rdx, r15
			sub rdx, rax
			cmp rdx, 56
			jb .fail
			lea r9, [r14 + rax]           // phdr ptr
			cmp dword [r9 + 0], 1         // PT_LOAD
			jne .fail
			mov r10, qword [r9 + 16]      // p_vaddr
			mov rdx, qword [rbx + pe.ModuleEntry.image_base]
			cmp r10, rdx
			jb .ph_va_zero
			sub r10, rdx
			add r10, qword [rbx + pe.ModuleEntry.base]
			jmp .ph_va_set
		.ph_va_zero:
			xor r10d, r10d
		.ph_va_set:
			mov qword [r13 + OfflineSec.va], r10
			mov r10, qword [r9 + 40]      // p_memsz
			mov qword [r13 + OfflineSec.size], r10
			mov r10, qword [r9 + 8]       // p_offset
			mov qword [r13 + OfflineSec.raw_off], r10
			mov r11, qword [r9 + 32]      // p_filesz
			cmp r10, r15
			jae .ph_raw_zero
			mov rdx, r15
			sub rdx, r10
			cmp r11, rdx
			jbe .ph_raw_ok
			mov r11, rdx
		.ph_raw_ok:
			mov qword [r13 + OfflineSec.raw_len], r11
			jmp .ph_flags
		.ph_raw_zero:
			mov qword [r13 + OfflineSec.raw_len], 0
		.ph_flags:
			mov ecx, dword [r9 + 4]       // p_flags PF_X=1,PF_W=2,PF_R=4
			and ecx, 7
			// ensure exec also reads, and data/rodata reads
			test ecx, 1
			jz .ph_no_x
			or ecx, OFLAG_READ
		.ph_no_x:
			mov qword [r13 + OfflineSec.flags], rcx
			mov qword [r13 + OfflineSec.sh_type], 1
			// synthetic name by flags
			lea rax, [s_sec_load]
			mov edx, 5
			test ecx, OFLAG_EXEC
			jz .ph_name_nd
			lea rax, [s_sec_text]
			mov edx, 5
			jmp .ph_name_set
		.ph_name_nd:
			test ecx, OFLAG_WRITE
			jz .ph_name_set
			lea rax, [s_sec_data]
			mov edx, 5
		.ph_name_set:
			mov qword [r13 + OfflineSec.name_ptr], rax
			mov qword [r13 + OfflineSec.name_len], rdx
			mov eax, 1
			jmp .out
		.elf_ok:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// va_ptr(mod=rdi, va=rsi, out_avail=rdx) -> rax=raw ptr into image_file or 0
	va_ptr:
		frame save rbx, r12, r13, r14, r15, locals(sec: u8[64]), align 16
			mov rbx, rdi            // mod
			mov r12, rsi            // va
			mov r13, rdx            // out_avail
			mov qword [r13], 0
			mov rdi, rbx
			call section_count
			mov r14, rax
			xor r15d, r15d
		.lp:
			cmp r15, r14
			jae .none
			mov rdi, rbx
			mov rsi, r15
			lea rdx, [rsp + 0]
			call section_at
			test eax, eax
			jz .nx
			mov rax, qword [rsp + OfflineSec.va]
			cmp r12, rax
			jb .nx
			mov rcx, qword [rsp + OfflineSec.size]
			add rcx, rax
			cmp r12, rcx
			jae .nx
			sub r12, rax                    // delta
			cmp r12, qword [rsp + OfflineSec.raw_len]
			jae .none
			mov rax, qword [rsp + OfflineSec.raw_len]
			sub rax, r12
			// clamp by image_size
			mov rcx, qword [rsp + OfflineSec.raw_off]
			add rcx, r12
			mov rdx, qword [rbx + pe.ModuleEntry.image_size]
			cmp rcx, rdx
			jae .none
			sub rdx, rcx
			cmp rax, rdx
			jbe .av_ok
			mov rax, rdx
		.av_ok:
			mov qword [r13], rax
			mov rax, qword [rbx + pe.ModuleEntry.image_file]
			add rax, rcx
			jmp .out
		.nx:
			inc r15
			jmp .lp
		.none:
			xor eax, eax
		.out:
		end
		ret

		// read_va(va=rdi, out=rsi, len=rdx) -> rax=bytes read (bounded; zero-fills BSS)
	read_va:
		frame save rbx, r12, r13, r14, r15, locals(sec: u8[96]), align 16
			mov rbx, rdi            // base va
			mov r12, rsi            // out
			mov r13, rdx            // len
			xor r14d, r14d          // total
			test r13, r13
			jz .done
			mov rdi, rbx
			call pe.find_module_va
			test rax, rax
			jz .done
			mov r15, rax            // mod
		.chunk_lp:
			cmp r14, r13
			jae .done
			lea rax, [rbx + r14]    // cur va
			mov qword [rsp + 64], rax
			mov qword [rsp + 72], 0
		.sec_lp:
			mov rdi, r15
			mov rsi, qword [rsp + 72]
			lea rdx, [rsp + 0]
			call section_at
			test eax, eax
			jz .no_section
			mov rax, qword [rsp + OfflineSec.va]
			mov rcx, qword [rsp + 64]
			cmp rcx, rax
			jb .sec_nx
			mov rdx, qword [rsp + OfflineSec.size]
			add rdx, rax
			cmp rcx, rdx
			jae .sec_nx
			// found: delta = cur - va
			sub rcx, rax
			mov r8, qword [rsp + OfflineSec.size]
			sub r8, rcx             // avail virtual
			mov r9, r13
			sub r9, r14             // remaining req
			cmp r8, r9
			jbe .len_set
			mov r8, r9
		.len_set:
			// raw bytes available from delta
			mov rax, qword [rsp + OfflineSec.raw_len]
			cmp rcx, rax
			jae .zero_all
			sub rax, rcx            // raw avail
			mov r9, r8
			cmp rax, r9
			jbe .raw_len_ok
			mov rax, r9
		.raw_len_ok:
			// clamp by image_size
			mov rdx, qword [rsp + OfflineSec.raw_off]
			add rdx, rcx            // file off
			mov r10, qword [r15 + pe.ModuleEntry.image_size]
			cmp rdx, r10
			jae .zero_all
			sub r10, rdx
			cmp rax, r10
			jbe .raw_copy
			mov rax, r10
		.raw_copy:
			// copy rax bytes from image_file+rdx to out+total
			test rax, rax
			jz .zero_after
			push rax
			push r8
			mov rsi, qword [r15 + pe.ModuleEntry.image_file]
			add rsi, rdx
			lea rdi, [r12 + r14]
			mov rdx, rax
			call mem.copy
			pop r8
			pop rax
			add r14, rax
			sub r8, rax
			jmp .zero_after
		.zero_all:
			// r8 = total len to zero-fill
			xor eax, eax
		.zero_after:
			// zero fill r8 bytes at out+total, then total += r8
			test r8, r8
			jz .chunk_done
			lea rdi, [r12 + r14]
			mov rsi, r8
		.zlp:
			test rsi, rsi
			je .zdone
			mov byte [rdi], 0
			inc rdi
			dec rsi
			jmp .zlp
		.zdone:
			add r14, r8
			jmp .chunk_done
		.sec_nx:
			inc qword [rsp + 72]
			jmp .sec_lp
		.no_section:
			// PE header fallback: module header region maps at file offset rva
			mov eax, dword [r15 + pe.ModuleEntry.kind]
			cmp eax, pe.MOD_PE32
			je .hdr_try
			cmp eax, pe.MOD_PE32P
			jne .done
		.hdr_try:
			mov rax, qword [rsp + 64]
			sub rax, qword [r15 + pe.ModuleEntry.base]   // rva
			mov ecx, dword [r15 + pe.ModuleEntry.size_of_headers]
			cmp rax, rcx
			jae .done
			mov ecx, dword [r15 + pe.ModuleEntry.size_of_headers]
			sub rcx, rax                     // avail
			mov r9, r13
			sub r9, r14
			cmp rcx, r9
			jbe .hdr_len
			mov rcx, r9
		.hdr_len:
			mov rdx, qword [r15 + pe.ModuleEntry.image_size]
			cmp rax, rdx
			jae .done
			sub rdx, rax
			cmp rcx, rdx
			jbe .hdr_len2
			mov rcx, rdx
		.hdr_len2:
			test rcx, rcx
			jz .done
			lea rdi, [r12 + r14]
			mov rsi, qword [r15 + pe.ModuleEntry.image_file]
			add rsi, rax
			mov rdx, rcx
			push rcx
			call mem.copy
			pop rcx
			add r14, rcx
		.chunk_done:
			jmp .chunk_lp
		.done:
			mov rax, r14
		.out:
		end
		ret
end
end
