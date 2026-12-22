// Native Linux call stacks. Keep the maps snapshot alive for borrowed path slices.
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "defogger/api/types.asm" as kapi
import "defogger/arch/x86/types.asm" as x86t
import "defogger/core/decode_hook.asm" as dec
import "defogger/core/pe.asm" as pe
import "defogger/core/symmap.asm" as sym
import "defogger/platform/linux/io.asm" as io
import "defogger/provenance/sidecar.asm" as dfg
import "defogger/commands/common.asm" as cmn
import "defogger/commands/state.asm" as st
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/linux/memory.asm" as tmem

struct Mapping
	start: u64
	limit: u64
	offset: u64
	path: ptr
	length: u64
end
assert Mapping.SIZE == 40

struct Walk
	maps: ptr
	maps_size: u64
	code: ptr
	code_size: u64
	count: u64
	limit: u64
	width: u64
	index: u64
	metadata_slot: u64
	previous_word: u64
	chunk_end: ptr
	mapping: ptr
	bp_slot: u64
	registers: u8[pt.UserRegsX64.SIZE]
end

contract frame_delta
	inputs rdi, rsi
	outputs rax
	clobbers rcx, rdx, flags
	stack_max 0
	stack_net 0
end
contract map_symbol
	inputs rdi
	outputs rax, rdx
	clobbers rcx, rsi, rdi, r8..r11, flags
	stack_max 64
	stack_net 0
end
contract _snapshot
	inputs rdi
	outputs none
	clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 256
	stack_net 0
end
contract _lookup
	inputs rdi, rsi
	outputs rax
	clobbers rcx, rdx, r8, flags
	stack_max 0
	stack_net 0
end
contract _release
	inputs rdi
	outputs none
	clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 64
	stack_net 0
end
contract valid_return
	inputs rdi, rsi
	outputs rax
	clobbers rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 1536
	stack_net 0
end
contract _after_call
	inputs rdi, rsi, rdx
	outputs rax
	clobbers rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 1024
	stack_net 0
end
contract _show
	inputs rdi, rsi, rdx, rcx, r8
	outputs none
	clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 512
	stack_net 0
end
contract cmd_backtrace
	inputs rdi, rsi, rdx, rcx
	outputs rax
	clobbers rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 5600
	stack_net 0
end

region rodata
name: byte "backtrace", 0
short_name: byte "bt", 0
help: byte "Show native call stack (stack scans marked [guess])", 0
_number: byte "#", 0
_guess: byte " [guess]", 0
_anonymous: byte "[anonymous]", 0
_error: byte "backtrace: cannot read stopped native target or stack mapping\n", 0
end

region text
// Sapphire frames save one target word per GP register, then allocate locals.
frame_delta:
	mov eax, dword [rdi + dfg.FRM_SIZE]
	mov rdx, qword [rdi + dfg.FRM_GP_MASK]
.next:
	test rdx, rdx
	jz .done
	lea rcx, [rdx - 1]
	and rdx, rcx
	add rax, rsi
	jmp .next
.done:
	ret

	// Runtime maps (including JIT) and image-relative maps can coexist. Choose
	// the closest preceding symbol; callers use PC - offset for the live address.
map_symbol:
	frame save rbx, r12, r13, align 16
		mov rbx, rdi
		lea rdi, [st.g_symtab]
		mov rsi, rbx
		call sym.find_by_addr
		cmp qword [st.g_load_bias], 0
		je .done
		mov r12, rax
		mov r13, rdx
		lea rdi, [st.g_symtab]
		mov rsi, rbx
		sub rsi, qword [st.g_load_bias]
		call sym.find_by_addr
		test r12, r12
		jz .done
		test rax, rax
		jz .runtime
		cmp rdx, r13
		jb .done
	.runtime:
		mov rax, r12
		mov rdx, r13
	.done:
	end
	ret

	// Collect just executable ranges, in kernel order, and the end of the SP mapping.
_snapshot:
	frame save rbx, r12, r13, r14, locals(path: u8[48]), align 16
		mov rbx, rdi
		mov qword [rbx + Walk.maps], 0
		mov qword [rbx + Walk.code], 0
		mov qword [rbx + Walk.count], 0
		mov qword [rbx + Walk.limit], 0
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		lea rsi, [pe._s_maps]
		mov rdx, rsp
		call pe._build_proc_path
		test eax, eax
		jz .done
		mov rdi, rsp
		call pe._read_dynamic
		test rax, rax
		jz .done
		mov qword [rbx + Walk.maps], rax
		mov qword [rbx + Walk.maps_size], rcx
		mov r12, rax
		lea r13, [rax + rdx]
		mov edi, Mapping.SIZE
	.count_lines:
		cmp byte [rax], 10
		jne .advance
		add rdi, Mapping.SIZE
	.advance:
		inc rax
		cmp rax, r13
		jb .count_lines
		mov qword [rbx + Walk.code_size], rdi
		mov esi, sys.PROT_READ | sys.PROT_WRITE
		call linux.mmap_anon
		test rax, rax
		js .done
		mov qword [rbx + Walk.code], rax
		mov r14, rax
	.line:
		mov rdi, r12
	.end_line:
		cmp r12, r13
		jae .parse
		cmp byte [r12], 10
		je .parse
		inc r12
		jmp .end_line
	.parse:
		mov rsi, r12
		mov rdx, r14
		call pe.parse_mapping
		test eax, eax
		jz .next
		mov rax, qword [rbx + Walk.registers + pt.UserRegsX64.rsp]
		cmp rax, qword [r14 + Mapping.start]
		jb .code
		cmp rax, qword [r14 + Mapping.limit]
		jae .code
		mov rax, qword [r14 + Mapping.limit]
		mov qword [rbx + Walk.limit], rax
	.code:
		shr edx, 16
		cmp dl, 'x'
		jne .next
		inc qword [rbx + Walk.count]
		add r14, Mapping.SIZE
	.next:
		inc r12
		cmp r12, r13
		jb .line
	.done:
	end
	ret

_release:
	frame save rbx, align 16
		mov rbx, rdi
		mov rdi, qword [rbx + Walk.code]
		test rdi, rdi
		jz .maps
		mov rsi, qword [rbx + Walk.code_size]
		call linux.munmap
	.maps:
		mov rdi, qword [rbx + Walk.maps]
		test rdi, rdi
		jz .done
		mov rsi, qword [rbx + Walk.maps_size]
		call linux.munmap
	.done:
	end
	ret

	// (return PC, target word size) -> 1 only for mapped code following a CALL.
	// A known frame layout identifies the slot, not the integrity of its contents.
valid_return:
	frame save rbx, r12, locals(walk: u8[Walk.SIZE]), align 16
		mov rbx, rdi
		mov qword [rsp + Walk.width], rsi
		mov qword [rsp + Walk.registers + pt.UserRegsX64.rsp], 0
		mov rdi, rsp
		call _snapshot
		xor r12d, r12d
		mov rdi, rsp
		mov rsi, rbx
		call _lookup
		test rax, rax
		jz .done
		mov rdx, rax
		call _after_call
		mov r12, rax
	.done:
		mov rdi, rsp
		call _release
		mov rax, r12
	end
	ret

	// rdi=Walk, rsi=PC -> executable mapping or zero.
_lookup:
	xor ecx, ecx
	mov rdx, qword [rdi + Walk.count]
.search:
	cmp rcx, rdx
	jae .missing
	lea r8, [rcx + rdx]
	shr r8, 1
	imul rax, r8, Mapping.SIZE
	add rax, qword [rdi + Walk.code]
	cmp rsi, qword [rax + Mapping.start]
	jb .lower
	cmp rsi, qword [rax + Mapping.limit]
	jb .found
	lea rcx, [r8 + 1]
	jmp .search
.lower:
	mov rdx, r8
	jmp .search
.missing:
	xor eax, eax
.found:
	ret

	// Is there a possible x86 CALL ending exactly at this PC? Variable-length
	// instructions make even an exact suffix match only heuristic evidence.
_after_call:
	frame save rbx, r12, r13, r14, locals(bytes: u8[16], instruction: u8[192]), align 16
		mov rbx, rdi
		mov r12, rsi
		mov r13, rsi
		sub r13, qword [rdx + Mapping.start]
		cmp r13, 15
		jbe .read
		mov r13d, 15
	.read:
		cmp r13, 2
		jb .no
		mov rdi, r12
		sub rdi, r13
		mov rsi, rsp
		mov rdx, r13
		call cmn.read_mem_clean
		cmp rax, r13
		jne .no
		mov r14, rsp
	.next:
		mov rdi, r14
		mov rsi, r13
		mov rdx, r12
		sub rdx, r13
		lea rcx, [rsp + 16]
		mov r8, qword [rbx + Walk.width]
		shl r8, 3
		call dec.decode_structured_bits
		test eax, eax
		jnz .shorter
		cmp byte [rsp + 16 + x86t.X86Insn.cf_class], x86t.CF_CALL
		jne .shorter
		cmp byte [rsp + 16 + x86t.X86Insn.length], r13b
		jne .shorter
		// Only near calls save one return word. For a direct call also
		// require the decoded destination to belong to executable code.
		cmp byte [rsp + 16 + x86t.X86Insn.opcode], 0xe8
		je .direct
		cmp byte [rsp + 16 + x86t.X86Insn.opcode], 0xff
		jne .shorter
		mov al, byte [rsp + 16 + x86t.X86Insn.modrm]
		and al, 0x38
		cmp al, 0x10
		je .yes
		jmp .shorter
	.direct:
		mov rdi, rbx
		mov rsi, qword [rsp + 16 + x86t.X86Insn.branch_target]
		cmp qword [rbx + Walk.width], 4
		jne .destination
		mov esi, esi
	.destination:
		call _lookup
		test rax, rax
		jnz .yes
	.shorter:
		dec r13
		cmp r13, 2
		jb .no
		inc r14
		jmp .next
	.no:
		xor eax, eax
		jmp .done
	.yes:
		mov eax, 1
	.done:
	end
	ret

	// (walk, pc, mapping, guessed, caller_sp). Restrict nearest-symbol matches
	// to the same executable mapping so shared libraries keep their own names.
_show:
	frame save rbx, r12, r13, r14, locals(caller_sp: u64), align 16
		mov rbx, rdi
		mov r12, rsi
		mov r13, rdx
		mov r14, rcx
		mov qword [rsp], r8
		// A guessed caller does not establish its SP. Preserve any pending
		// metadata slot from the last independently located frame.
		test r14, r14
		jz .trusted
		mov qword [rsp], 0
		jmp .header
	.trusted:
		mov qword [rbx + Walk.metadata_slot], 0
	.header:
		lea rdi, [_number]
		call io.write_cstr
		mov rdi, qword [rbx + Walk.index]
		inc qword [rbx + Walk.index]
		call io.write_dec64
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		mov rdi, r12
		call io.write_hex64
		test r14, r14
		jz .symbol
		lea rdi, [_guess]
		call io.write_cstr
	.symbol:
		test r13, r13
		jz .done
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		mov r14, r12
		sub r14, qword [r13 + Mapping.start]
		cmp dword [st.g_dfg_loaded], 0
		je .map_symbol
		cmp qword [rsp], 0
		jz .sidecar
		lea rdi, [st.g_dfg_view]
		xor esi, esi
		mov rdx, r12
		sub rdx, qword [st.g_load_bias]
		call dfg.frame_for_addr
		test rax, rax
		jz .sidecar
		mov rdi, rax
		mov rsi, qword [rbx + Walk.width]
		call frame_delta
		add rax, qword [rsp]
		mov qword [rbx + Walk.metadata_slot], rax
	.sidecar:
		lea rdi, [st.g_dfg_view]
		xor esi, esi
		mov rdx, r12
		sub rdx, qword [st.g_load_bias]
		call dfg.find_sym_by_addr
		test rax, rax
		jz .map_symbol
		mov rcx, r12
		sub rcx, qword [st.g_load_bias]
		sub rcx, qword [rax + dfg.SYM_ADDR]
		cmp rcx, r14
		ja .map_symbol
		mov qword [rsp], rcx
		mov esi, dword [rax + dfg.SYM_QUAL_STR]
		lea rdi, [st.g_dfg_view]
		call dfg.get_string
		test rax, rax
		jz .map_symbol
		mov r12, qword [rsp]
		mov rdi, rax
		call io.write_cstr
		jmp .offset
	.map_symbol:
		mov rdi, r12
		call map_symbol
		test rax, rax
		jz .module
		cmp rdx, r14
		ja .module
		mov r12, rdx
		mov rdi, qword [rax + kapi.SymEntry.name_ptr]
		mov esi, dword [rax + kapi.SymEntry.name_len]
		call io.write_str
		jmp .offset
	.module:
		mov r12, r14
		add r12, qword [r13 + Mapping.offset]
		mov rdi, qword [r13 + Mapping.path]
		mov rsi, qword [r13 + Mapping.length]
		test rsi, rsi
		jnz .basename
		lea rdi, [_anonymous]
		call io.write_cstr
		jmp .offset
	.basename:
		mov rcx, rsi
	.seek:
		cmp byte [rdi + rcx - 1], '/'
		je .write
		dec rcx
		jnz .seek
	.write:
		add rdi, rcx
		sub rsi, rcx
		call io.write_str
	.offset:
		lea rdi, [cmn.s_plus]
		call io.write_cstr
		mov rdi, r12
		call io.write_hex64
	.done:
		call io.write_nl
	end
	ret

	// Visit slots once, in increasing order, including gaps between frame records.
	// The containing VMA bounds both corrupt BP chains and frameless scans.
cmd_backtrace:
	frame save rbx, r12, r13, r14, locals(page: u8[4096], walk: u8[Walk.SIZE]), align 16
		lea rbx, [rsp + 4096]
		mov qword [rbx + Walk.index], 0
		mov qword [rbx + Walk.previous_word], 0
		cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
		jne .no_target
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		lea rsi, [rbx + Walk.registers]
		call ptc.get_regs
		test rax, rax
		js .no_target
		call cmn.target_x86_bits
		shr rax, 3
		mov qword [rbx + Walk.width], rax
		mov r12, qword [rbx + Walk.registers + pt.UserRegsX64.rsp]
		mov r13, qword [rbx + Walk.registers + pt.UserRegsX64.rbp]
		cmp r13, r12
		jae .snapshot
		xor r13d, r13d
	.snapshot:
		mov rdi, rbx
		call _snapshot
		mov rdi, rbx
		mov rsi, qword [rbx + Walk.registers + pt.UserRegsX64.rip]
		call _lookup
		mov rdx, rax
		xor ecx, ecx
		mov r8, r12
		call _show
		cmp qword [rbx + Walk.limit], 0
		je .error
	.read:
		mov rcx, qword [rbx + Walk.limit]
		sub rcx, r12
		cmp rcx, qword [rbx + Walk.width]
		jb .cleanup
		cmp rcx, 4096
		jbe .chunk
		mov ecx, 4096
	.chunk:
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		mov rsi, r12
		mov rdx, rsp
		call tmem.read_mem
		cmp rax, qword [rbx + Walk.width]
		jl .error
		add rax, rsp
		mov qword [rbx + Walk.chunk_end], rax
		mov r14, rsp
	.slot:
		mov rsi, qword [rbx + Walk.previous_word]
		mov eax, dword [r14]
		cmp qword [rbx + Walk.width], 4
		je .word
		mov rax, qword [r14]
	.word:
		mov qword [rbx + Walk.previous_word], rax
		mov qword [rbx + Walk.bp_slot], 0
		mov rcx, r12
		sub rcx, qword [rbx + Walk.width]
		cmp rcx, r13
		jne .candidate
		mov qword [rbx + Walk.bp_slot], 1
		mov r13, rsi
		cmp r13, r12
		ja .candidate
		xor r13d, r13d
	.candidate:
		test rax, rax
		jz .advance
		mov rdi, rbx
		mov rsi, rax
		call _lookup
		test rax, rax
		jz .advance
		mov qword [rbx + Walk.mapping], rax
		cmp r12, qword [rbx + Walk.metadata_slot]
		je .known
		mov rdx, rax
		call _after_call
		// CALL alone is a scan guess. A BP record alone is also a guess.
		cmp qword [rbx + Walk.bp_slot], 0
		jne .record
		test eax, eax
		jz .advance
		jmp .guess
	.record:
		test eax, eax
		jnz .known
	.guess:
		mov ecx, 1
		jmp .print
	.known:
		xor ecx, ecx
	.print:
		mov rdi, rbx
		mov rsi, qword [rbx + Walk.previous_word]
		mov rdx, qword [rbx + Walk.mapping]
		mov r8, qword [rbx + Walk.width]
		add r8, r12
		call _show
	.advance:
		add r12, qword [rbx + Walk.width]
		add r14, qword [rbx + Walk.width]
		mov rax, qword [rbx + Walk.chunk_end]
		sub rax, r14
		cmp rax, qword [rbx + Walk.width]
		jae .slot
		jmp .read
	.error:
		lea rdi, [_error]
		call io.write_cstr
	.cleanup:
		mov rdi, rbx
		call _release
		jmp .done
	.no_target:
		lea rdi, [_error]
		call io.write_cstr
	.done:
		xor eax, eax
	end
	ret
end
