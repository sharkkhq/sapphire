// std/mem.asm — Layer 1: Freestanding memory operations
// Dependencies: none (genuinely freestanding)
// Regions: text

module_version 1, 0, 0

if_abi none
	if_arch aarch64
		contract copy
			inputs    x0, x1, x2
			outputs   x0
			clobbers  x1..x5, flags
			stack_max 0
			stack_net 0
		end
		contract move
			inputs    x0, x1, x2
			outputs   x0
			clobbers  x1..x5, flags
			stack_max 0
			stack_net 0
		end
		contract set
			inputs    x0, x1, x2
			outputs   x0
			clobbers  x1..x5, flags
			stack_max 0
			stack_net 0
		end
		contract zero
			inputs    x0, x1
			outputs   x0
			clobbers  x1..x4, flags
			stack_max 0
			stack_net 0
		end
		contract cmp
			inputs    x0, x1, x2
			outputs   x0
			clobbers  x1..x4, flags
			stack_max 0
			stack_net 0
		end
		contract eq
			inputs    x0, x1, x2
			outputs   x0
			clobbers  x1..x4, flags
			stack_max 0
			stack_net 0
		end
		contract ct_eq
			inputs    x0, x1, x2
			outputs   x0
			clobbers  x1..x5, flags
			stack_max 0
			stack_net 0
		end
		contract secure_zero
			inputs    x0, x1
			outputs   none
			clobbers  x0, x1
			stack_max 0
			stack_net 0
		end
	elseif_arch x86_64
		contract copy
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, flags
			stack_max 0
			stack_net 0
		end
		contract move
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, flags
			stack_max 0
			stack_net 0
		end
		contract set
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdi, r8
			stack_max 0
			stack_net 0
		end
		contract zero
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdi, r8, flags
			stack_max 0
			stack_net 0
		end
		contract cmp
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, flags
			stack_max 0
			stack_net 0
		end
		contract eq
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, flags
			stack_max 0
			stack_net 0
		end
		contract ct_eq
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, flags
			stack_max 0
			stack_net 0
		end
		contract secure_zero
			inputs    rdi, rsi
			outputs   none
			clobbers  rdi, rsi, flags
			stack_max 0
			stack_net 0
		end
	end
else
	// hydro: function copy(dst: *u8, src: *const u8, len: usize): *u8
	contract copy
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function move(dst: *u8, src: *const u8, len: usize): *u8
	contract move
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function set(dst: *u8, val: u8, len: usize): *u8
	contract set
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function zero(dst: *u8, len: usize): *u8
	contract zero
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function cmp(a: *const u8, b: *const u8, len: usize): i64
	contract cmp
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function eq(a: *const u8, b: *const u8, len: usize): bool
	contract eq
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function ct_eq(a: *const u8, b: *const u8, len: usize): bool
	contract ct_eq
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function secure_zero(dst: *u8, len: usize)
	contract secure_zero
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.arg0, abi.arg1, abi.t0, flags
		stack_max 0
		stack_net 0
	end
end

region text
if_abi none
	if_arch aarch64
		align 4
		copy:
			mov x3, x0
			mov x4, x0
		.w8:
			cmp x2, 8
			b.lo .b1
			ldr x5, [x1], 8
			str x5, [x4], 8
			sub x2, x2, 8
			b .w8
		.b1:
			cbz x2, .done
			ldrb w5, [x1], 1
			strb w5, [x4], 1
			sub x2, x2, 1
			b .b1
		.done:
			mov x0, x3
			ret

		move:
			mov x3, x0
			cmp x0, x1
			b.eq .done
			cbz x2, .done
			cmp x0, x1
			b.ls .fwd
			sub x4, x0, x1
			cmp x4, x2
			b.hs .fwd
			add x4, x0, x2
			add x1, x1, x2
		.bw8:
			cmp x2, 8
			b.lo .bw1
			sub x1, x1, 8
			sub x4, x4, 8
			ldr x5, [x1]
			str x5, [x4]
			sub x2, x2, 8
			b .bw8
		.bw1:
			cbz x2, .done
			sub x1, x1, 1
			sub x4, x4, 1
			ldrb w5, [x1]
			strb w5, [x4]
			sub x2, x2, 1
			b .bw1
		.fwd:
			mov x4, x0
		.fw8:
			cmp x2, 8
			b.lo .fw1
			ldr x5, [x1], 8
			str x5, [x4], 8
			sub x2, x2, 8
			b .fw8
		.fw1:
			cbz x2, .done
			ldrb w5, [x1], 1
			strb w5, [x4], 1
			sub x2, x2, 1
			b .fw1
		.done:
			mov x0, x3
			ret

		set:
			mov x3, x0
			mov x4, x0
			and x1, x1, 0xff
			orr x5, x1, x1, lsl 8
			orr x5, x5, x5, lsl 16
			orr x5, x5, x5, lsl 32
		.w8:
			cmp x2, 8
			b.lo .b1
			str x5, [x4], 8
			sub x2, x2, 8
			b .w8
		.b1:
			cbz x2, .done
			strb w1, [x4], 1
			sub x2, x2, 1
			b .b1
		.done:
			mov x0, x3
			ret

		zero:
			mov x3, x0
			mov x4, x0
		.w8:
			cmp x1, 8
			b.lo .b1
			str xzr, [x4], 8
			sub x1, x1, 8
			b .w8
		.b1:
			cbz x1, .done
			strb wzr, [x4], 1
			sub x1, x1, 1
			b .b1
		.done:
			mov x0, x3
			ret

		cmp:
		.lp:
			cbz x2, .same
			ldrb w3, [x0], 1
			ldrb w4, [x1], 1
			cmp w3, w4
			b.ne .diff
			sub x2, x2, 1
			b .lp
		.diff:
			sub x0, x3, x4
			ret
		.same:
			mov x0, 0
			ret

		eq:
		.w8:
			cmp x2, 8
			b.lo .b1
			ldr x3, [x0], 8
			ldr x4, [x1], 8
			cmp x3, x4
			b.ne .no
			sub x2, x2, 8
			b .w8
		.b1:
			cbz x2, .yes
			ldrb w3, [x0], 1
			ldrb w4, [x1], 1
			cmp w3, w4
			b.ne .no
			sub x2, x2, 1
			b .b1
		.yes:
			mov x0, 1
			ret
		.no:
			mov x0, 0
			ret

		ct_eq:
			mov w5, 0
		.lp:
			cbz x2, .done
			ldrb w3, [x0], 1
			ldrb w4, [x1], 1
			eor w3, w3, w4
			orr w5, w5, w3
			sub x2, x2, 1
			b .lp
		.done:
			mov w3, 0
			mov w4, 0
			cmp w5, 0
			cset x0, eq
			mov w5, 0
			cmp w0, 0
			ret

		secure_zero:
		.lp:
			cbz x1, .done
			strb wzr, [x0], 1
			sub x1, x1, 1
			b .lp
		.done:
			ret

		elseif_arch x86_64
		copy:
			mov rax, rdi
			cmp rdx, 64
			ja .mid_or_lg
			cmp rdx, 8
			jb .lt8
			cmp rdx, 16
			jbe .le16
		.w16:
			mov rcx, qword [rsi]
			mov qword [rdi], rcx
			mov rcx, qword [rsi + 8]
			mov qword [rdi + 8], rcx
			add rsi, 16
			add rdi, 16
			sub rdx, 16
			cmp rdx, 16
			ja .w16
			cmp rdx, 8
			jae .le16
			mov rcx, qword [rsi + rdx - 8]
			mov qword [rdi + rdx - 8], rcx
			ret
		.le16:
			mov rcx, qword [rsi]
			mov qword [rdi], rcx
			mov rcx, qword [rsi + rdx - 8]
			mov qword [rdi + rdx - 8], rcx
			ret
		.lt8:
			cmp rdx, 4
			jb .lt4
			mov ecx, dword [rsi]
			mov dword [rdi], ecx
			mov ecx, dword [rsi + rdx - 4]
			mov dword [rdi + rdx - 4], ecx
			ret
		.lt4:
			test rdx, rdx
			jz .done
			movzx ecx, byte [rsi]
			mov byte [rdi], cl
			cmp rdx, 2
			jb .done
			movzx ecx, word [rsi + rdx - 2]
			mov word [rdi + rdx - 2], cx
		.done:
			ret
		.mid_or_lg:
			cmp rdx, 65536
			ja .lg32
			mov rcx, rdx
			rep movsb
			ret
		.lg32:
			cmp rdx, 32
			jb .lg_tail
			mov rcx, qword [rsi]
			mov qword [rdi], rcx
			mov rcx, qword [rsi + 8]
			mov qword [rdi + 8], rcx
			mov rcx, qword [rsi + 16]
			mov qword [rdi + 16], rcx
			mov rcx, qword [rsi + 24]
			mov qword [rdi + 24], rcx
			add rsi, 32
			add rdi, 32
			sub rdx, 32
			jmp .lg32
		.lg_tail:
			mov rcx, rdx
			rep movsb
			ret

		move:
			mov rax, rdi
			cmp rdi, rsi
			je .done
			test rdx, rdx
			jz .done
			cmp rdi, rsi
			jbe .fwd
			mov rcx, rdi
			sub rcx, rsi
			cmp rcx, rdx
			jae .fwd
			add rdi, rdx
			add rsi, rdx
		.bw8:
			cmp rdx, 8
			jb .bw1
			sub rsi, 8
			sub rdi, 8
			mov rcx, qword [rsi]
			mov qword [rdi], rcx
			sub rdx, 8
			jmp .bw8
		.bw1:
			test rdx, rdx
			jz .done
			sub rsi, 1
			sub rdi, 1
			mov cl, byte [rsi]
			mov byte [rdi], cl
			sub rdx, 1
			jmp .bw1
		.fwd:
			mov rcx, rdx
			rep movsb
		.done:
			ret

		set:
			mov r8, rdi
			mov eax, esi
			mov rcx, rdx
			rep stosb
			mov rax, r8
			ret

		zero:
			mov r8, rdi
			xor eax, eax
			mov rcx, rsi
			rep stosb
			mov rax, r8
			ret

		cmp:
		.lp:
			test rdx, rdx
			jz .same
			movzx eax, byte [rdi]
			movzx ecx, byte [rsi]
			cmp eax, ecx
			jne .diff
			add rdi, 1
			add rsi, 1
			sub rdx, 1
			jmp .lp
		.diff:
			sub rax, rcx
			ret
		.same:
			xor eax, eax
			ret

		eq:
		.w8:
			cmp rdx, 8
			jb .b1
			mov rax, qword [rdi]
			mov rcx, qword [rsi]
			cmp rax, rcx
			jne .no
			add rdi, 8
			add rsi, 8
			sub rdx, 8
			jmp .w8
		.b1:
			test rdx, rdx
			jz .yes
			movzx eax, byte [rdi]
			movzx ecx, byte [rsi]
			cmp eax, ecx
			jne .no
			add rdi, 1
			add rsi, 1
			sub rdx, 1
			jmp .b1
		.yes:
			mov eax, 1
			ret
		.no:
			xor eax, eax
			ret

		ct_eq:
			xor r8d, r8d
		.lp:
			test rdx, rdx
			jz .done
			movzx eax, byte [rdi]
			movzx ecx, byte [rsi]
			xor eax, ecx
			or r8d, eax
			add rdi, 1
			add rsi, 1
			sub rdx, 1
			jmp .lp
		.done:
			xor ecx, ecx
			xor eax, eax
			test r8d, r8d
			sete al
			xor r8d, r8d
			ret

		secure_zero:
		.lp:
			test rsi, rsi
			jz .done
			mov byte [rdi], 0
			add rdi, 1
			sub rsi, 1
			jmp .lp
		.done:
			ret
		else
			assert 0
	end
else
	align 16
	copy:
		do
			let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2
			let cur @ abi.arg3, orig @ abi.t0, tmp @ abi.t1, r @ abi.ret0
			orig = dst
			cur = dst
			while len >=u 8 do
				tmp = mem64[src]
				mem64[cur] = tmp
				src += 8
				cur += 8
				len -= 8
			end
			while len >u 0 do
				tmp = mem8[src]
				mem8[cur] = tmp
				src += 1
				cur += 1
				len -= 1
			end
			r := orig
			ret
		end

	move:
		do
			let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2
			let cur @ abi.arg3, orig @ abi.t0, tmp @ abi.t1, r @ abi.ret0
			orig = dst
			if dst == src then
				r := orig
				ret
			end
			if len == 0 then
				r := orig
				ret
			end
			if dst >u src then
				tmp = dst
				tmp -= src
				if tmp <u len then
					cur = dst
					cur += len
					src += len
					while len >=u 8 do
						src -= 8
						cur -= 8
						tmp = mem64[src]
						mem64[cur] = tmp
						len -= 8
					end
					while len >u 0 do
						src -= 1
						cur -= 1
						tmp = mem8[src]
						mem8[cur] = tmp
						len -= 1
					end
					r := orig
					ret
				end
			end
			cur = dst
			while len >=u 8 do
				tmp = mem64[src]
				mem64[cur] = tmp
				src += 8
				cur += 8
				len -= 8
			end
			while len >u 0 do
				tmp = mem8[src]
				mem8[cur] = tmp
				src += 1
				cur += 1
				len -= 1
			end
			r := orig
			ret
		end

	set:
		do
			let dst @ abi.arg0, bval @ abi.arg1, len @ abi.arg2
			let cur @ abi.arg3, orig @ abi.t0, w @ abi.t1, r @ abi.ret0
			orig = dst
			cur = dst
			bval &= 0xff
			movi @w, 0x0101010101010101
			w *= bval
			while len >=u 8 do
				mem64[cur] = w
				cur += 8
				len -= 8
			end
			while len >u 0 do
				mem8[cur] = bval
				cur += 1
				len -= 1
			end
			r := orig
			ret
		end

	zero:
		do
			let dst @ abi.arg0, len @ abi.arg1
			let cur @ abi.arg2, orig @ abi.arg3, z @ abi.t0, r @ abi.ret0
			orig = dst
			cur = dst
			z = 0
			while len >=u 8 do
				mem64[cur] = z
				cur += 8
				len -= 8
			end
			while len >u 0 do
				mem8[cur] = z
				cur += 1
				len -= 1
			end
			r := orig
			ret
		end

	cmp:
		do
			let a @ abi.arg0, b @ abi.arg1, len @ abi.arg2
			let va @ abi.t0, vb @ abi.t1, r @ abi.ret0
			while len >u 0 do
				va = mem8[a]
				vb = mem8[b]
				if va ~= vb then
					va -= vb
					r := va
					ret
				end
				a += 1
				b += 1
				len -= 1
			end
			r = 0
			ret
		end

	eq:
		do
			let a @ abi.arg0, b @ abi.arg1, len @ abi.arg2
			let va @ abi.t0, vb @ abi.t1, r @ abi.ret0
			while len >=u 8 do
				va = mem64[a]
				vb = mem64[b]
				if va ~= vb then
					r = 0
					ret
				end
				a += 8
				b += 8
				len -= 8
			end
			while len >u 0 do
				va = mem8[a]
				vb = mem8[b]
				if va ~= vb then
					r = 0
					ret
				end
				a += 1
				b += 1
				len -= 1
			end
			r = 1
			ret
		end

	ct_eq:
		do
			let a @ abi.arg0, b @ abi.arg1, len @ abi.arg2
			let acc @ abi.arg3, va @ abi.t0, vb @ abi.t1, r @ abi.ret0
			acc = 0
			while len >u 0 do
				va = mem8[a]
				vb = mem8[b]
				va ~= vb
				acc |= va
				a += 1
				b += 1
				len -= 1
			end
			va = 0
			vb = 0
			if_arch x86_64
				xor eax, eax
				test @acc:32, @acc:32
				sete al
			elseif_arch aarch64
				cmp @acc:32, 0
				cset @r, eq
			end
			acc = 0
			ret
		end

	secure_zero:
		do
			let dst @ abi.arg0, len @ abi.arg1, z @ abi.t0
			z = 0
			while len >u 0 do
				mem8[dst] = z
				dst += 1
				len -= 1
			end
			ret
		end
end
end
