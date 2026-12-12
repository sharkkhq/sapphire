// std/arena.asm — Layer 1: Freestanding caller-owned linear bump arena
// Dependencies: Layer 0 (std/types.asm)
// Regions: text

module_version 1, 0, 0

import "types.asm" as types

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
	end
else
	contract init
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	contract reset
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0
		stack_max 0
		stack_net 0
	end
	contract remaining
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	contract alloc
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg3, abi.t0, abi.t1, flags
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
end
end
