// std/alloc/arena.asm — Layer 1: Freestanding caller-owned linear bump arena
// Dependencies: Layer 0 (std/types.asm)
// Regions: text

module_version 1, 0, 0

import "std/types.asm" as types

if_abi none
	if_arch aarch64
		contract init
			inputs    x0, x1, x2
			outputs   none
			clobbers  x3
			stack_max 0
			stack_net 0
		end
		contract reset
			inputs    x0
			outputs   none
			clobbers  x1
			stack_max 0
			stack_net 0
		end
		contract remaining
			inputs    x0
			outputs   x0
			clobbers  x1, x2
			stack_max 0
			stack_net 0
		end
		contract alloc
			inputs    x0, x1, x2
			outputs   x0, x1
			clobbers  x2..x6, flags
			stack_max 0
			stack_net 0
		end
		contract mark
			inputs    x0
			outputs   x0
			clobbers  x1, x2
			stack_max 0
			stack_net 0
		end
		contract rewind
			inputs    x0, x1
			outputs   none
			clobbers  x2, x3, flags
			stack_max 0
			stack_net 0
		end
		contract alloc_zeroed
			inputs    x0, x1, x2
			outputs   x0
			clobbers  x1..x6, flags
			stack_max 0
			stack_net 0
		end
	elseif_arch x86_64
		contract init
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax
			stack_max 0
			stack_net 0
		end
		contract reset
			inputs    rdi
			outputs   none
			clobbers  rax
			stack_max 0
			stack_net 0
		end
		contract remaining
			inputs    rdi
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
		end
		contract alloc
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, flags
			stack_max 0
			stack_net 0
		end
		contract mark
			inputs    rdi
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
		end
		contract rewind
			inputs    rdi, rsi
			outputs   none
			clobbers  rax, rcx, flags
			stack_max 0
			stack_net 0
		end
		contract alloc_zeroed
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rdi, r8, r9, flags
			stack_max 0
			stack_net 0
		end
	end
else
	// hydro: function init(a: *Arena, buf: *u8, size: usize)
	contract init
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function reset(a: *Arena)
	contract reset
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0
		stack_max 0
		stack_net 0
	end
	// hydro: function remaining(a: *const Arena): usize
	contract remaining
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function alloc(a: *Arena, size: usize, align: usize): (*u8, bool)
	contract alloc
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function mark(a: *const Arena): usize
	contract mark
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function rewind(a: *Arena, saved_mark: usize)
	contract rewind
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function alloc_zeroed(a: *Arena, size: usize, align: usize): *u8
	contract alloc_zeroed
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
end

region text
if_abi none
	if_arch aarch64
		align 4
		init:
			add x3, x1, x2
			str x1, [x0, types.Arena.cur]
			str x3, [x0, types.Arena.endp]
			str x1, [x0, types.Arena.base]
			ret

		reset:
			ldr x1, [x0, types.Arena.base]
			str x1, [x0, types.Arena.cur]
			ret

		remaining:
			ldr x1, [x0, types.Arena.cur]
			ldr x2, [x0, types.Arena.endp]
			sub x0, x2, x1
			ret

		alloc:
			cbz x2, .fail
			sub x3, x2, 1
			tst x2, x3
			b.ne .fail
			ldr x4, [x0, types.Arena.cur]
			ldr x5, [x0, types.Arena.endp]
			adds x4, x4, x3
			b.cs .fail
			bic x4, x4, x3
			adds x6, x4, x1
			b.cs .fail
			cmp x6, x5
			b.hi .fail
			str x6, [x0, types.Arena.cur]
			mov x0, x4
			mov x1, 1
			ret
		.fail:
			mov x0, 0
			mov x1, 0
			ret

		mark:
			ldr x1, [x0, types.Arena.cur]
			ldr x2, [x0, types.Arena.base]
			sub x0, x1, x2
			ret

		rewind:
			ldr x2, [x0, types.Arena.base]
			ldr x3, [x0, types.Arena.cur]
			sub x3, x3, x2
			cmp x1, x3
			b.hi .done
			add x2, x2, x1
			str x2, [x0, types.Arena.cur]
		.done:
			ret

		alloc_zeroed:
			cbz x2, .zfail
			sub x3, x2, 1
			tst x2, x3
			b.ne .zfail
			ldr x4, [x0, types.Arena.cur]
			ldr x5, [x0, types.Arena.endp]
			adds x4, x4, x3
			b.cs .zfail
			bic x4, x4, x3
			adds x6, x4, x1
			b.cs .zfail
			cmp x6, x5
			b.hi .zfail
			str x6, [x0, types.Arena.cur]
			mov x0, x4
			mov x5, x4
		.zw8:
			cmp x1, 8
			b.lo .zw1
			str xzr, [x5], 8
			sub x1, x1, 8
			b .zw8
		.zw1:
			cbz x1, .zdone
			strb wzr, [x5], 1
			sub x1, x1, 1
			b .zw1
		.zdone:
			ret
		.zfail:
			mov x0, 0
			ret

		elseif_arch x86_64
		init:
			lea rax, [rsi + rdx]
			mov qword [rdi + types.Arena.cur], rsi
			mov qword [rdi + types.Arena.endp], rax
			mov qword [rdi + types.Arena.base], rsi
			ret

		reset:
			mov rax, qword [rdi + types.Arena.base]
			mov qword [rdi + types.Arena.cur], rax
			ret

		remaining:
			mov rax, qword [rdi + types.Arena.endp]
			sub rax, qword [rdi + types.Arena.cur]
			ret

		alloc:
			test rdx, rdx
			jz .fail
			lea rcx, [rdx - 1]
			test rdx, rcx
			jnz .fail
			mov rax, qword [rdi + types.Arena.cur]
			mov r8, qword [rdi + types.Arena.endp]
			add rax, rcx
			jc .fail
			not rcx
			and rax, rcx
			mov r9, rax
			add r9, rsi
			jc .fail
			cmp r9, r8
			ja .fail
			mov qword [rdi + types.Arena.cur], r9
			mov edx, 1
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

		mark:
			mov rax, qword [rdi + types.Arena.cur]
			sub rax, qword [rdi + types.Arena.base]
			ret

		rewind:
			mov rax, qword [rdi + types.Arena.base]
			mov rcx, qword [rdi + types.Arena.cur]
			sub rcx, rax
			cmp rsi, rcx
			ja .done
			add rax, rsi
			mov qword [rdi + types.Arena.cur], rax
		.done:
			ret

		alloc_zeroed:
			test rdx, rdx
			jz .zfail
			lea rcx, [rdx - 1]
			test rdx, rcx
			jnz .zfail
			mov rax, qword [rdi + types.Arena.cur]
			mov r8, qword [rdi + types.Arena.endp]
			add rax, rcx
			jc .zfail
			not rcx
			and rax, rcx
			mov r9, rax
			add r9, rsi
			jc .zfail
			cmp r9, r8
			ja .zfail
			mov qword [rdi + types.Arena.cur], r9
			mov r8, rax
			mov rdi, rax
			xor eax, eax
			mov rcx, rsi
			rep stosb
			mov rax, r8
			ret
		.zfail:
			xor eax, eax
			ret
		else
			assert 0
	end
else
	align 16
	init:
		do
			let a @ abi.arg0, buf @ abi.arg1, size @ abi.arg2
			let endp @ abi.t0
			endp = buf
			endp += size
			mem64[a + types.Arena.cur] = buf
			mem64[a + types.Arena.endp] = endp
			mem64[a + types.Arena.base] = buf
			ret
		end

	reset:
		do
			let a @ abi.arg0, base @ abi.t0
			base = mem64[a + types.Arena.base]
			mem64[a + types.Arena.cur] = base
			ret
		end

	remaining:
		do
			let a @ abi.arg0, r @ abi.ret0, cur @ abi.t0
			cur = mem64[a + types.Arena.cur]
			r = mem64[a + types.Arena.endp]
			r -= cur
			ret
		end

	alloc:
		do
			let a @ abi.arg0, size @ abi.arg1, alignment @ abi.arg2, mask @ abi.arg3
			let cur @ abi.t0, next @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			if alignment == 0 then
				r0 = 0
				r1 = 0
				ret
			end
			mask = alignment
			mask -= 1
			cur = alignment
			cur &= mask
			if cur ~= 0 then
				r0 = 0
				r1 = 0
				ret
			end
			cur = mem64[a + types.Arena.cur]
			next = cur
			next += mask
			if next <u cur then
				r0 = 0
				r1 = 0
				ret
			end
			mask = ~mask
			cur = next
			cur &= mask
			next = cur
			next += size
			if next <u cur then
				r0 = 0
				r1 = 0
				ret
			end
			mask = mem64[a + types.Arena.endp]
			if next >u mask then
				r0 = 0
				r1 = 0
				ret
			end
			mem64[a + types.Arena.cur] = next
			r0 := cur
			r1 = 1
			ret
		end

	mark:
		do
			let a @ abi.arg0, r @ abi.ret0, base @ abi.t0
			base = mem64[a + types.Arena.base]
			r = mem64[a + types.Arena.cur]
			r -= base
			ret
		end

	rewind:
		do
			let a @ abi.arg0, saved @ abi.arg1
			let base @ abi.t0, used @ abi.t1
			base = mem64[a + types.Arena.base]
			used = mem64[a + types.Arena.cur]
			used -= base
			if saved <=u used then
				base += saved
				mem64[a + types.Arena.cur] = base
			end
			ret
		end

	alloc_zeroed:
		do
			let a @ abi.arg0, size @ abi.arg1, alignment @ abi.arg2, mask @ abi.arg3
			let cur @ abi.t0, next @ abi.t1
			let r0 @ abi.ret0
			if alignment == 0 then
				r0 = 0
				ret
			end
			mask = alignment
			mask -= 1
			cur = alignment
			cur &= mask
			if cur ~= 0 then
				r0 = 0
				ret
			end
			cur = mem64[a + types.Arena.cur]
			next = cur
			next += mask
			if next <u cur then
				r0 = 0
				ret
			end
			mask = ~mask
			cur = next
			cur &= mask
			next = cur
			next += size
			if next <u cur then
				r0 = 0
				ret
			end
			mask = mem64[a + types.Arena.endp]
			if next >u mask then
				r0 = 0
				ret
			end
			mem64[a + types.Arena.cur] = next
			// Zero [cur, cur + size); preserve cur in a (abi.arg0)
			a = cur
			mask = cur
			next = 0
			while size >=u 8 do
				mem64[mask] = next
				mask += 8
				size -= 8
			end
			while size >u 0 do
				mem8[mask] = next
				mask += 1
				size -= 1
			end
			r0 := a
			ret
		end
end
end
