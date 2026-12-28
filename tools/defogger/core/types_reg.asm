// tools/defogger/core/types_reg.asm — Dynamic user-defined struct/type registry (mmap/mremap backed)
// Dependencies: std/abi/linux.asm, std/os/linux.asm, std/mem.hydro, defogger/core/pe.asm,
//               defogger/api/types.asm, defogger/commands/state.asm
// Regions: bss, rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "defogger/core/pe.asm" as pe
import "defogger/api/types.asm" as kapi
import "defogger/commands/state.asm" as st


struct TypeVec
	ptr: u64
	len: u64
	cap: u64
end
assert TypeVec.SIZE == 24

struct TypeDef
	name_off:   u64             // +0  offset into string arena
	name_len:   u64             // +8
	flags:      u64             // +16 bit0=packed, bit1=big-endian
	field_start:u64             // +24 index into fields vector
	field_count:u64             // +32
	size:       u64             // +40
	align:      u64             // +48
end
assert TypeDef.SIZE == 56
assert TypeDef.size == 40
assert TypeDef.align == 48

struct TypeField
	name_off:  u64              // +0
	name_len:  u64              // +8
	type_off:  u64              // +16 spec string in arena
	type_len:  u64              // +24
	offset:    u64              // +32 byte offset in struct
	size:      u64              // +40 byte size
end
assert TypeField.SIZE == 48
assert TypeField.offset == 32
assert TypeField.size == 40

struct TypeState
	types:  u8[TypeVec.SIZE]    // +0
	fields: u8[TypeVec.SIZE]    // +24
	arena:  u8[TypeVec.SIZE]    // +48
end
assert TypeState.SIZE == 72

TFLAG_PACKED = 1
TFLAG_BE     = 2

region bss, nobits, align=16
if_arch x86_64
	_g_tr: reserve TypeState, align=16
end
end

region rodata, align=8
if_arch x86_64
	s_u8:   byte "u8", 0
	s_i8:   byte "i8", 0
	s_u16:  byte "u16", 0
	s_i16:  byte "i16", 0
	s_u32:  byte "u32", 0
	s_i32:  byte "i32", 0
	s_f32:  byte "f32", 0
	s_u64:  byte "u64", 0
	s_i64:  byte "i64", 0
	s_f64:  byte "f64", 0
	s_ptr32:byte "ptr32", 0
	s_ptr64:byte "ptr64", 0
	s_ptr:  byte "ptr", 0
	s_cstr: byte "cstr", 0
	s_wstr: byte "wstr", 0
	s_cstr_inline: byte "cstr_inline", 0
	align 8
	// { name_ptr, size } ; size 0 = auto pointer width
	tbl_scalars:
		qword s_u8, 1
		qword s_i8, 1
		qword s_u16, 2
		qword s_i16, 2
		qword s_u32, 4
		qword s_i32, 4
		qword s_f32, 4
		qword s_u64, 8
		qword s_i64, 8
		qword s_f64, 8
		qword s_ptr32, 4
		qword s_ptr64, 8
		qword s_ptr, 0
		qword s_cstr, 0
		qword s_wstr, 0
		SCALAR_COUNT = 15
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
	contract _arena_append
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end
	contract _vec_push_raw
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end
	contract _span_eq_cstr
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract _parse_dec
		inputs    rdi, rsi
		outputs   rax, rdx
		clobbers  rcx, r8, flags
		stack_max 0
		stack_net 0
	end
	contract ptr_size
		inputs    none
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 56
		stack_net 0
	end
	contract _spec_size_align
		inputs    rdi, rsi
		outputs   rax, rdx, rcx
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 752
		stack_net 0
	end
	contract _spec_base_find
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end
	contract _type_reaches
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1280
		stack_net 0
	end
	contract size_of_spec
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 760
		stack_net 0
	end
	contract reset
		inputs    none
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end
	contract find
		inputs    rdi, rsi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract define_begin
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 272
		stack_net 0
	end
	contract define_add_field
		inputs    rdi, rsi, rdx, rcx, r8
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1472
		stack_net 0
	end
	contract define_finish
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, r8, flags
		stack_max 0
		stack_net 0
	end
	contract type_count
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract type_at
		inputs    rdi
		outputs   rax
		clobbers  rcx, flags
		stack_max 0
		stack_net 0
	end
	contract field_at
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, flags
		stack_max 0
		stack_net 0
	end
	contract arena_base
		inputs    none
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
end

region text
if_arch x86_64
	// _vec_reserve(vec=rdi, need_bytes=rsi) -> rax=1/0
	_vec_reserve:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, qword [rbx + TypeVec.cap]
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
			mov rdi, qword [rbx + TypeVec.ptr]
			test rdi, rdi
			jnz .do_remap
			mov rdi, r14
			mov esi, sys.PROT_READ | sys.PROT_WRITE
			call linux.mmap_anon
			test rax, rax
			js .fail
			mov qword [rbx + TypeVec.ptr], rax
			mov qword [rbx + TypeVec.cap], r14
			mov eax, 1
			jmp .out
		.do_remap:
			mov rsi, qword [rbx + TypeVec.cap]
			mov rdx, r14
			mov ecx, sys.MREMAP_MAYMOVE
			call linux.mremap
			test rax, rax
			js .fail
			mov qword [rbx + TypeVec.ptr], rax
			mov qword [rbx + TypeVec.cap], r14
		.ok:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// _arena_append(data=rdi, len=rsi) -> rax=offset or -1
	_arena_append:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			mov r12, rsi
			lea rax, [_g_tr + TypeState.arena]
			mov r13, qword [rax + TypeVec.len]      // old len
			lea rsi, [r13 + r12]
			mov rdi, rax
			call _vec_reserve
			test eax, eax
			jz .fail
			lea rax, [_g_tr + TypeState.arena]
			mov rdi, qword [rax + TypeVec.ptr]
			add rdi, r13
			mov rsi, rbx
			mov rdx, r12
			call mem.copy
			lea rax, [_g_tr + TypeState.arena]
			lea rcx, [r13 + r12]
			mov qword [rax + TypeVec.len], rcx
			mov rax, r13
			jmp .out
		.fail:
			mov rax, -1
		.out:
		end
		ret

		// _vec_push_raw(vec=rdi, elem_size=rsi, src=rdx) -> rax=new element ptr or 0
	_vec_push_raw:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov r14, qword [rbx + TypeVec.len]
			lea r15, [r14 + 1]
			imul r15, r12
			mov rdi, rbx
			mov rsi, r15
			call _vec_reserve
			test eax, eax
			jz .fail
			mov rax, qword [rbx + TypeVec.ptr]
			mov rcx, r14
			imul rcx, r12
			add rax, rcx
			mov r15, rax
			lea rdx, [r14 + 1]
			mov qword [rbx + TypeVec.len], rdx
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

		// _span_eq_cstr(ptr=rdi, len=rsi, cstr=rdx) -> rax=1/0
	_span_eq_cstr:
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

		// _parse_dec(ptr=rdi, len=rsi) -> (rax=val, rdx=ok)
	_parse_dec:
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

		// ptr_size() -> rax=4 or 8
	ptr_size:
		cmp dword [st.g_ctx + kapi.TargetCtx.compat32], 0
		jne .p4
		mov eax, dword [st.g_abi_mode]
		cmp eax, kapi.ABI_CDECL
		jb .chk_mod
		cmp eax, kapi.ABI_FASTCALL
		jbe .p4
	.chk_mod:
		call pe.dominant_kind
		cmp eax, pe.MOD_PE32
		je .p4
		cmp eax, pe.MOD_ELF32
		je .p4
		mov eax, 8
		ret
	.p4:
		mov eax, 4
		ret

		// _spec_size_align(ptr=rdi, len=rsi) -> (rax=size, rdx=align, rcx=ok)
		// Iterative (no recursion): peels array suffixes then resolves scalar/user base.
	_spec_size_align:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[64]), align 16
			mov rbx, rdi            // spec ptr
			mov r12, rsi            // current spec len
			mov r13d, 1             // element count multiplier
			test r12, r12
			jz .fail
		.peel:
			cmp r12, 4
			jb .base
			cmp byte [rbx + r12 - 1], ']'
			jne .base
			mov r14, r12
			dec r14
		.fb_lp:
			test r14, r14
			jz .base
			dec r14
			cmp byte [rbx + r14], '['
			je .found_br
			jmp .fb_lp
		.found_br:
			test r14, r14
			jz .base
			// cstr_inline[N]?
			cmp r14, 11
			jne .arr_mul
			mov rdi, rbx
			mov esi, 11
			lea rdx, [s_cstr_inline]
			call _span_eq_cstr
			test eax, eax
			jz .arr_mul
			lea rdi, [rbx + 12]
			mov rsi, r12
			sub rsi, 13
			call _parse_dec
			test rdx, rdx
			jz .fail
			mov rcx, rax
			mov rax, r13
			mul rcx
			test rdx, rdx
			jnz .fail
			mov edx, 1
			mov ecx, 1
			jmp .out
		.arr_mul:
			lea rdi, [rbx + r14 + 1]
			mov rsi, r12
			sub rsi, r14
			sub rsi, 2
			test rsi, rsi
			jz .fail
			mov qword [rsp + 0], r14
			call _parse_dec
			mov r14, qword [rsp + 0]
			test rdx, rdx
			jz .fail
			mov rcx, rax
			mov rax, r13
			mul rcx
			test rdx, rdx
			jnz .fail
			mov r13, rax
			mov r12, r14
			test r12, r12
			jz .fail
			jmp .peel
		.base:
			// builtins
			xor r14d, r14d
		.sc_lp:
			cmp r14d, SCALAR_COUNT
			jae .chk_user
			lea rax, [tbl_scalars]
			mov rcx, r14
			shl rcx, 4
			mov rdx, qword [rax + rcx]
			mov rdi, rbx
			mov rsi, r12
			call _span_eq_cstr
			test eax, eax
			jz .sc_nx
			lea rax, [tbl_scalars]
			mov rcx, r14
			shl rcx, 4
			mov rax, qword [rax + rcx + 8]
			test rax, rax
			jnz .sc_fixed
			call ptr_size
		.sc_fixed:
			mov r15, rax            // base element size
			mov rcx, rax
			mov rax, r13
			mul rcx
			test rdx, rdx
			jnz .fail
			mov rdx, r15            // alignment = base size
			mov ecx, 1
			jmp .out
		.sc_nx:
			inc r14d
			jmp .sc_lp
		.chk_user:
			mov rdi, rbx
			mov rsi, r12
			call find
			test rax, rax
			jz .fail
			mov r15, qword [rax + TypeDef.align]
			mov rcx, qword [rax + TypeDef.size]
			mov rax, r13
			mul rcx
			test rdx, rdx
			jnz .fail
			mov rdx, r15
			mov ecx, 1
			jmp .out
		.fail:
			xor eax, eax
			xor edx, edx
			xor ecx, ecx
		.out:
		end
		ret

		// size_of_spec(ptr=rdi, len=rsi) -> rax=size (0 on fail)
	size_of_spec:
		call _spec_size_align
		test rcx, rcx
		jz .zero
		ret
	.zero:
		xor eax, eax
		ret

		// reset() — munmap all dynamic registry storage
	reset:
		frame save rbx, r12, align 16
			lea rbx, [_g_tr]
			xor r12d, r12d
		.lp:
			cmp r12d, 3
			jae .done
			imul rax, r12, TypeVec.SIZE
			lea rcx, [rbx + rax]
			mov rdi, qword [rcx + TypeVec.ptr]
			test rdi, rdi
			jz .z
			mov rsi, qword [rcx + TypeVec.cap]
			call linux.munmap
		.z:
			imul rax, r12, TypeVec.SIZE
			lea rcx, [rbx + rax]
			mov qword [rcx + TypeVec.ptr], 0
			mov qword [rcx + TypeVec.len], 0
			mov qword [rcx + TypeVec.cap], 0
			inc r12d
			jmp .lp
		.done:
		end
		ret

		// find(name_ptr=rdi, name_len=rsi) -> TypeDef* or 0
	find:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, qword [_g_tr + TypeState.types + TypeVec.ptr]
			test r13, r13
			jz .none
			mov r14, qword [_g_tr + TypeState.types + TypeVec.len]
			xor r15d, r15d
		.lp:
			cmp r15, r14
			jae .none
			imul rax, r15, TypeDef.SIZE
			lea r8, [r13 + rax]
			cmp qword [r8 + TypeDef.name_len], r12
			jne .nx
			mov rcx, qword [_g_tr + TypeState.arena + TypeVec.ptr]
			add rcx, qword [r8 + TypeDef.name_off]
			xor edx, edx
		.cmp:
			cmp rdx, r12
			jae .hit
			mov al, byte [rcx + rdx]
			cmp al, byte [rbx + rdx]
			jne .nx
			inc rdx
			jmp .cmp
		.hit:
			mov rax, r8
			jmp .out
		.nx:
			inc r15
			jmp .lp
		.none:
			xor eax, eax
		.out:
		end
		ret

		// _spec_base_find(ptr=rdi, len=rsi) -> TypeDef* or 0 (strips array suffixes)
	_spec_base_find:
		frame save rbx, r12, align 16
			mov rbx, rdi
			mov r12, rsi
		.peel:
			cmp r12, 4
			jb .lookup
			cmp byte [rbx + r12 - 1], ']'
			jne .lookup
			mov rcx, r12
			dec rcx
		.fb:
			test rcx, rcx
			jz .none
			dec rcx
			cmp byte [rbx + rcx], '['
			je .found
			jmp .fb
		.found:
			test rcx, rcx
			jz .none
			mov r12, rcx
			jmp .peel
		.lookup:
			test r12, r12
			jz .none
			mov rdi, rbx
			mov rsi, r12
			call find
			jmp .out
		.none:
			xor eax, eax
		.out:
		end
		ret

		// _type_reaches(start=rdi, target=rsi) -> rax=1 if start==target or start transitively embeds target
	_type_reaches:
		frame save rbx, r12, r13, r14, r15, locals(q: u64[128], tail: u64), align 16
			mov r12, rdi
			mov r13, rsi
			cmp r12, r13
			je .yes
			mov qword [rsp + 1024], 1
			mov qword [rsp + 0], r12
			xor r14d, r14d
		.lp:
			mov rcx, qword [rsp + 1024]
			cmp r14, rcx
			jae .no
			mov r15, qword [rsp + r14 * 8]
			inc r14
			xor ebx, ebx
		.f_lp:
			cmp rbx, qword [r15 + TypeDef.field_count]
			jae .lp
			mov rdi, r15
			mov rsi, rbx
			call field_at
			test rax, rax
			jz .lp
			mov rcx, qword [rax + TypeField.type_off]
			mov rdx, qword [rax + TypeField.type_len]
			call arena_base
			lea rdi, [rax + rcx]
			mov rsi, rdx
			call _spec_base_find
			test rax, rax
			jz .f_nx
			cmp rax, r13
			je .yes
			xor ecx, ecx
		.seen:
			cmp rcx, qword [rsp + 1024]
			jae .push
			cmp qword [rsp + rcx * 8], rax
			je .f_nx
			inc rcx
			jmp .seen
		.push:
			mov rcx, qword [rsp + 1024]
			cmp rcx, 128
			jae .yes
			mov qword [rsp + rcx * 8], rax
			inc rcx
			mov qword [rsp + 1024], rcx
		.f_nx:
			inc rbx
			jmp .f_lp
		.yes:
			mov eax, 1
			jmp .out
		.no:
			xor eax, eax
		.out:
		end
		ret

		// define_begin(name_ptr=rdi, name_len=rsi, flags=rdx) -> TypeDef*
	define_begin:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[112]), align 16
			mov rbx, rdi            // name ptr
			mov r12, rsi            // name len
			mov r13, rdx            // flags
			mov rdi, rbx
			mov rsi, r12
			call find
			test rax, rax
			jz .new
			mov r14, rax            // existing
			mov qword [r14 + TypeDef.flags], r13
			mov rax, qword [_g_tr + TypeState.fields + TypeVec.len]
			mov qword [r14 + TypeDef.field_start], rax
			mov qword [r14 + TypeDef.field_count], 0
			mov qword [r14 + TypeDef.size], 0
			mov qword [r14 + TypeDef.align], 1
			mov rax, r14
			jmp .out
		.new:
			mov rdi, rbx
			mov rsi, r12
			call _arena_append
			cmp rax, -1
			je .fail
			mov r14, rax            // name_off
			// zero local TypeDef at rsp+0..55
			xor eax, eax
			mov qword [rsp + 0], rax
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rax
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			mov qword [rsp + 48], rax
			mov qword [rsp + TypeDef.name_off], r14
			mov qword [rsp + TypeDef.name_len], r12
			mov qword [rsp + TypeDef.flags], r13
			mov rax, qword [_g_tr + TypeState.fields + TypeVec.len]
			mov qword [rsp + TypeDef.field_start], rax
			mov qword [rsp + TypeDef.align], 1
			lea rdi, [_g_tr + TypeState.types]
			mov esi, TypeDef.SIZE
			lea rdx, [rsp]
			call _vec_push_raw
			test rax, rax
			jz .fail
			mov r14, rax
			mov rax, r14
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// define_add_field(type=rdi, fname=rsi, flen=rdx, spec=rcx, slen=r8) -> rax=1/0
	define_add_field:
		frame save rbx, r12, r13, r14, r15, locals(scratch: u8[128]), align 16
			// [rsp+0..47]=TypeField (48B); [rsp+48]=fname; [rsp+56]=flen;
			// [rsp+64]=spec; [rsp+72]=slen; [rsp+80]=type ptr
			mov qword [rsp + 80], rdi
			mov qword [rsp + 48], rsi
			mov qword [rsp + 56], rdx
			mov qword [rsp + 64], rcx
			mov qword [rsp + 72], r8
			mov rbx, qword [rsp + 80]   // type ptr
			mov rdi, rcx
			mov rsi, r8
			call _spec_base_find
			test rax, rax
			jz .dep_ok
			cmp rax, rbx
			je .fail
			cmp qword [rax + TypeDef.size], 0
			je .fail
			mov rdi, rax
			mov rsi, rbx
			call _type_reaches
			test rax, rax
			jnz .fail
		.dep_ok:
			mov rdi, qword [rsp + 64]
			mov rsi, qword [rsp + 72]
			call _spec_size_align
			test rcx, rcx
			jz .fail
			mov r12, rax            // field size
			mov r13, rdx            // field align
			mov r14, qword [rbx + TypeDef.size]
			test qword [rbx + TypeDef.flags], TFLAG_PACKED
			jnz .offset_ok
			// align_up(r14, r13) (r13 power of 2? sizes 1/2/4/8 typically; support general)
			mov rax, r14
			xor edx, edx
			div r13
			test rdx, rdx
			jz .offset_ok
			mov rax, r13
			sub rax, rdx
			add r14, rax
			jc .fail
		.offset_ok:
			// append fname
			mov rdi, qword [rsp + 48]
			mov rsi, qword [rsp + 56]
			call _arena_append
			cmp rax, -1
			je .fail
			mov r15, rax            // name_off
			// append spec
			mov rdi, qword [rsp + 64]
			mov rsi, qword [rsp + 72]
			call _arena_append
			cmp rax, -1
			je .fail
			// build field record at rsp+0..47
			mov qword [rsp + TypeField.name_off], r15
			mov rcx, qword [rsp + 56]
			mov qword [rsp + TypeField.name_len], rcx
			mov qword [rsp + TypeField.type_off], rax
			mov rcx, qword [rsp + 72]
			mov qword [rsp + TypeField.type_len], rcx
			mov qword [rsp + TypeField.offset], r14
			mov qword [rsp + TypeField.size], r12
			lea rdi, [_g_tr + TypeState.fields]
			mov esi, TypeField.SIZE
			lea rdx, [rsp]
			call _vec_push_raw
			test rax, rax
			jz .fail
			inc qword [rbx + TypeDef.field_count]
			mov rax, r14
			add rax, r12
			jc .fail
			mov qword [rbx + TypeDef.size], rax
			mov rax, qword [rbx + TypeDef.align]
			cmp r13, rax
			jbe .align_ok
			mov qword [rbx + TypeDef.align], r13
		.align_ok:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

		// define_finish(type=rdi) -> rax =>
	define_finish:
		mov r8, qword [rdi + TypeDef.size]
		mov rax, r8
		test qword [rdi + TypeDef.flags], TFLAG_PACKED
		jnz .done
		mov rcx, qword [rdi + TypeDef.align]
		cmp rcx, 1
		jbe .done
		xor edx, edx
		div rcx
		test rdx, rdx
		jz .done
		sub rcx, rdx
		add r8, rcx
		jc .overflow
		mov qword [rdi + TypeDef.size], r8
		mov rax, r8
	.done:
		ret
	.overflow:
		mov qword [rdi + TypeDef.size], 0
		mov rax, -1
		ret

	type_count:
		mov rax, qword [_g_tr + TypeState.types + TypeVec.len]
		ret

	type_at:
		cmp rdi, qword [_g_tr + TypeState.types + TypeVec.len]
		jae .none
		mov rax, qword [_g_tr + TypeState.types + TypeVec.ptr]
		test rax, rax
		jz .none
		imul rcx, rdi, TypeDef.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

		// field_at(type=rdi, idx=rsi) -> rax=TypeField* or 0
	field_at:
		cmp rsi, qword [rdi + TypeDef.field_count]
		jae .none
		mov rax, qword [_g_tr + TypeState.fields + TypeVec.ptr]
		test rax, rax
		jz .none
		mov rcx, qword [rdi + TypeDef.field_start]
		add rcx, rsi
		imul rcx, TypeField.SIZE
		add rax, rcx
		ret
	.none:
		xor eax, eax
		ret

	arena_base:
		mov rax, qword [_g_tr + TypeState.arena + TypeVec.ptr]
		ret
end
end
