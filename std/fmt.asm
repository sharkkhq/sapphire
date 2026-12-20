// std/fmt.asm — Layer 1: Freestanding integer formatting and parsing
// Dependencies: none (genuinely freestanding)
// Regions: text

module_version 1, 0, 0

U64_MAX_DIV10 = 1844674407370955161
U64_MAX_MOD10 = 5
I64_MAX_U64   = 0x7fffffffffffffff
I64_MIN_MAG   = 0x8000000000000000

if_abi none
	if_arch aarch64
		contract u64_dec
			inputs    x0, x1, x2
			outputs   x0, x1
			clobbers  x2..x7, flags
			stack_max 32
			stack_net 0
		end
		contract i64_dec
			inputs    x0, x1, x2
			outputs   x0, x1
			clobbers  x2..x8, flags
			stack_max 32
			stack_net 0
		end
		contract u64_hex
			inputs    x0, x1, x2
			outputs   x0, x1
			clobbers  x2..x7, flags
			stack_max 32
			stack_net 0
		end
		contract parse_u64
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x6, flags
			stack_max 0
			stack_net 0
		end
		contract parse_i64
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x8, flags
			stack_max 0
			stack_net 0
		end
	elseif_arch x86_64
		contract u64_dec
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, rdi, r8..r11, flags
			stack_max 32
			stack_net 0
		end
		contract i64_dec
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, rdi, r8..r11, flags
			stack_max 32
			stack_net 0
		end
		contract u64_hex
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, rdi, r8..r11, flags
			stack_max 32
			stack_net 0
		end
		contract parse_u64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8, flags
			stack_max 0
			stack_net 0
		end
		contract parse_i64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8, r10, r11, flags
			stack_max 0
			stack_net 0
		end
	end
else
	// hydro: function u64_dec(dst: *u8, cap: usize, val: u64): (usize, bool)
	contract u64_dec
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end
	// hydro: function i64_dec(dst: *u8, cap: usize, val: i64): (usize, bool)
	contract i64_dec
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 80
		stack_net 0
	end
	// hydro: function u64_hex(dst: *u8, cap: usize, val: u64): (usize, bool)
	contract u64_hex
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end
	// hydro: function parse_u64(src: *const u8, len: usize): (u64, bool)
	contract parse_u64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function parse_i64(src: *const u8, len: usize): (i64, bool)
	contract parse_i64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 32
		stack_net 0
	end
end

region text
if_abi none
	if_arch aarch64
		align 4
		u64_dec:
			sub sp, sp, 32
			add x3, sp, 32
			mov x4, x3
			mov x5, 10
		.gen:
			udiv x6, x2, x5
			msub x7, x6, x5, x2
			add x7, x7, '0'
			strb w7, [x4, -1]!
			mov x2, x6
			cbnz x2, .gen
			sub x6, x3, x4
			cmp x6, x1
			b.hi .fail
			mov x7, x6
		.cpy:
			ldrb w5, [x4], 1
			strb w5, [x0], 1
			sub x7, x7, 1
			cbnz x7, .cpy
			add sp, sp, 32
			mov x0, x6
			mov x1, 1
			ret
		.fail:
			add sp, sp, 32
			mov x0, 0
			mov x1, 0
			ret

		i64_dec:
			sub sp, sp, 32
			add x3, sp, 32
			mov x4, x3
			mov x5, 10
			cmp x2, 0
			b.ge .pos
			neg x2, x2
			mov x8, 1
			b .gen
		.pos:
			mov x8, 0
		.gen:
			udiv x6, x2, x5
			msub x7, x6, x5, x2
			add x7, x7, '0'
			strb w7, [x4, -1]!
			mov x2, x6
			cbnz x2, .gen
			cbz x8, .len_chk
			mov w7, '-'
			strb w7, [x4, -1]!
		.len_chk:
			sub x6, x3, x4
			cmp x6, x1
			b.hi .fail
			mov x7, x6
		.cpy:
			ldrb w5, [x4], 1
			strb w5, [x0], 1
			sub x7, x7, 1
			cbnz x7, .cpy
			add sp, sp, 32
			mov x0, x6
			mov x1, 1
			ret
		.fail:
			add sp, sp, 32
			mov x0, 0
			mov x1, 0
			ret

		u64_hex:
			sub sp, sp, 32
			add x3, sp, 32
			mov x4, x3
		.gen:
			and x5, x2, 0xf
			cmp x5, 10
			b.lo .dig
			add x5, x5, 'a' - 10
			b .put
		.dig:
			add x5, x5, '0'
		.put:
			strb w5, [x4, -1]!
			lsr x2, x2, 4
			cbnz x2, .gen
			sub x6, x3, x4
			cmp x6, x1
			b.hi .fail
			mov x7, x6
		.cpy:
			ldrb w5, [x4], 1
			strb w5, [x0], 1
			sub x7, x7, 1
			cbnz x7, .cpy
			add sp, sp, 32
			mov x0, x6
			mov x1, 1
			ret
		.fail:
			add sp, sp, 32
			mov x0, 0
			mov x1, 0
			ret

		parse_u64:
			cbz x1, .fail
			mov x2, 0
			mov x3, 10
			movz x6, 0x9999
			movk x6, 0x9999, lsl 16
			movk x6, 0x9999, lsl 32
			movk x6, 0x1999, lsl 48
		.lp:
			ldrb w4, [x0], 1
			sub w4, w4, '0'
			cmp w4, 9
			b.hi .fail
			cmp x2, x6
			b.hi .fail
			b.lo .ok_mul
			cmp w4, U64_MAX_MOD10
			b.hi .fail
		.ok_mul:
			madd x2, x2, x3, x4
			sub x1, x1, 1
			cbnz x1, .lp
			mov x0, x2
			mov x1, 1
			ret
		.fail:
			mov x0, 0
			mov x1, 0
			ret

		parse_i64:
			cbz x1, .fail
			mov x7, 0
			ldrb w4, [x0]
			cmp w4, '-'
			b.ne .chk_plus
			mov x7, 1
			add x0, x0, 1
			sub x1, x1, 1
			b .chk_empty
		.chk_plus:
			cmp w4, '+'
			b.ne .chk_empty
			add x0, x0, 1
			sub x1, x1, 1
		.chk_empty:
			cbz x1, .fail
			mov x2, 0
			mov x3, 10
			movz x6, 0x9999
			movk x6, 0x9999, lsl 16
			movk x6, 0x9999, lsl 32
			movk x6, 0x1999, lsl 48
		.lp:
			ldrb w4, [x0], 1
			sub w4, w4, '0'
			cmp w4, 9
			b.hi .fail
			cmp x2, x6
			b.hi .fail
			b.lo .ok_mul
			cmp w4, U64_MAX_MOD10
			b.hi .fail
		.ok_mul:
			madd x2, x2, x3, x4
			sub x1, x1, 1
			cbnz x1, .lp
			cbnz x7, .chk_neg
			mov x8, I64_MAX_U64
			cmp x2, x8
			b.hi .fail
			mov x0, x2
			mov x1, 1
			ret
		.chk_neg:
			mov x8, I64_MIN_MAG
			cmp x2, x8
			b.hi .fail
			neg x0, x2
			mov x1, 1
			ret
		.fail:
			mov x0, 0
			mov x1, 0
			ret

		elseif_arch x86_64
		u64_dec:
			sub rsp, 32
			lea r8, [rsp + 32]
			mov r9, r8
			mov rax, rdx
			mov r10d, 10
		.gen:
			xor edx, edx
			div r10
			add dl, '0'
			sub r9, 1
			mov byte [r9], dl
			test rax, rax
			jnz .gen
			mov rcx, r8
			sub rcx, r9
			cmp rcx, rsi
			ja .fail
			mov r11, rcx
		.cpy:
			movzx eax, byte [r9]
			mov byte [rdi], al
			add r9, 1
			add rdi, 1
			sub r11, 1
			jnz .cpy
			add rsp, 32
			mov rax, rcx
			mov edx, 1
			ret
		.fail:
			add rsp, 32
			xor eax, eax
			xor edx, edx
			ret

		i64_dec:
			sub rsp, 32
			lea r8, [rsp + 32]
			mov r9, r8
			mov rax, rdx
			xor r11d, r11d
			test rax, rax
			jns .gen_init
			neg rax
			mov r11d, 1
		.gen_init:
			mov r10d, 10
		.gen:
			xor edx, edx
			div r10
			add dl, '0'
			sub r9, 1
			mov byte [r9], dl
			test rax, rax
			jnz .gen
			test r11d, r11d
			jz .len_chk
			sub r9, 1
			mov byte [r9], '-'
		.len_chk:
			mov rcx, r8
			sub rcx, r9
			cmp rcx, rsi
			ja .fail
			mov r11, rcx
		.cpy:
			movzx eax, byte [r9]
			mov byte [rdi], al
			add r9, 1
			add rdi, 1
			sub r11, 1
			jnz .cpy
			add rsp, 32
			mov rax, rcx
			mov edx, 1
			ret
		.fail:
			add rsp, 32
			xor eax, eax
			xor edx, edx
			ret

		u64_hex:
			sub rsp, 32
			lea r8, [rsp + 32]
			mov r9, r8
			mov rax, rdx
		.gen:
			mov rcx, rax
			and ecx, 0xf
			cmp ecx, 10
			jb .dig
			add ecx, 'a' - 10
			jmp .put
		.dig:
			add ecx, '0'
		.put:
			sub r9, 1
			mov byte [r9], cl
			shr rax, 4
			test rax, rax
			jnz .gen
			mov rcx, r8
			sub rcx, r9
			cmp rcx, rsi
			ja .fail
			mov r11, rcx
		.cpy:
			movzx eax, byte [r9]
			mov byte [rdi], al
			add r9, 1
			add rdi, 1
			sub r11, 1
			jnz .cpy
			add rsp, 32
			mov rax, rcx
			mov edx, 1
			ret
		.fail:
			add rsp, 32
			xor eax, eax
			xor edx, edx
			ret

		parse_u64:
			test rsi, rsi
			jz .fail
			xor eax, eax
			mov r8, U64_MAX_DIV10
		.lp:
			movzx ecx, byte [rdi]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			cmp rax, r8
			ja .fail
			jb .ok_mul
			cmp ecx, U64_MAX_MOD10
			ja .fail
		.ok_mul:
			lea rax, [rax + rax*4]
			lea rax, [rcx + rax*2]
			add rdi, 1
			sub rsi, 1
			jnz .lp
			mov edx, 1
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

		parse_i64:
			test rsi, rsi
			jz .fail
			xor r10d, r10d
			movzx ecx, byte [rdi]
			cmp ecx, '-'
			jne .chk_plus
			mov r10d, 1
			add rdi, 1
			sub rsi, 1
			jmp .chk_empty
		.chk_plus:
			cmp ecx, '+'
			jne .chk_empty
			add rdi, 1
			sub rsi, 1
		.chk_empty:
			test rsi, rsi
			jz .fail
			xor eax, eax
			mov r8, U64_MAX_DIV10
		.lp:
			movzx ecx, byte [rdi]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			cmp rax, r8
			ja .fail
			jb .ok_mul
			cmp ecx, U64_MAX_MOD10
			ja .fail
		.ok_mul:
			lea rax, [rax + rax*4]
			lea rax, [rcx + rax*2]
			add rdi, 1
			sub rsi, 1
			jnz .lp
			test r10d, r10d
			jnz .chk_neg
			mov r11, I64_MAX_U64
			cmp rax, r11
			ja .fail
			mov edx, 1
			ret
		.chk_neg:
			mov r11, I64_MIN_MAG
			cmp rax, r11
			ja .fail
			neg rax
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
	u64_dec:
		do
			let a0 @ abi.arg0, q @ abi.arg1, val @ abi.arg2, lut @ abi.arg3
			let cur @ abi.t0, hundred @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			frame locals(scratch: u8[32], buf_save: u64, cap_save: u64), align 16
				mem64[stack + frame.buf_save] = a0
				mem64[stack + frame.cap_save] = q
				addr_stack @cur, frame.scratch
				cur += 32
				addr @lut, _digit_pairs
				hundred = 100
				while val >=u 100 do
					if_arch aarch64
						udiv @q, @val, @hundred
						msub @a0, @q, @hundred, @val
						mov @val, @q
					elseif_arch x86_64
						mov rax, @val
						xor edx, edx
						div @hundred
						mov @a0, rdx
						mov @val, rax
					end
					a0 <<= 1
					a0 += lut
					a0 = mem16[a0]
					cur -= 2
					mem16[cur] = a0
				end
				if val >=u 10 then
					a0 := val
					a0 <<= 1
					a0 += lut
					a0 = mem16[a0]
					cur -= 2
					mem16[cur] = a0
				else
					val += '0'
					cur -= 1
					mem8[cur] = val
				end
				addr_stack @hundred, frame.scratch
				hundred += 32
				hundred -= cur
				q = mem64[stack + frame.cap_save]
				if hundred >u q then
					r0 = 0
					r1 = 0
					goto .done
				end
				a0 = mem64[stack + frame.buf_save]
				val = 0
				while val <u hundred do
					q = mem8[cur + val]
					mem8[a0 + val] = q
					val += 1
				end
				r0 := hundred
				r1 = 1
				.done:
			end
			ret
		end

	i64_dec:
		do
			let a0 @ abi.arg0, q @ abi.arg1, val @ abi.arg2, lut @ abi.arg3
			let cur @ abi.t0, hundred @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			frame locals(scratch: u8[32], buf_save: u64, cap_save: u64, is_neg: u64), align 16
				mem64[stack + frame.buf_save] = a0
				mem64[stack + frame.cap_save] = q
				a0 = 0
				if val <s 0 then
					val = -val
					a0 = 1
				end
				mem64[stack + frame.is_neg] = a0
				addr_stack @cur, frame.scratch
				cur += 32
				addr @lut, _digit_pairs
				hundred = 100
				while val >=u 100 do
					if_arch aarch64
						udiv @q, @val, @hundred
						msub @a0, @q, @hundred, @val
						mov @val, @q
					elseif_arch x86_64
						mov rax, @val
						xor edx, edx
						div @hundred
						mov @a0, rdx
						mov @val, rax
					end
					a0 <<= 1
					a0 += lut
					a0 = mem16[a0]
					cur -= 2
					mem16[cur] = a0
				end
				if val >=u 10 then
					a0 := val
					a0 <<= 1
					a0 += lut
					a0 = mem16[a0]
					cur -= 2
					mem16[cur] = a0
				else
					val += '0'
					cur -= 1
					mem8[cur] = val
				end
				a0 = mem64[stack + frame.is_neg]
				if a0 ~= 0 then
					a0 = '-'
					cur -= 1
					mem8[cur] = a0
				end
				addr_stack @hundred, frame.scratch
				hundred += 32
				hundred -= cur
				q = mem64[stack + frame.cap_save]
				if hundred >u q then
					r0 = 0
					r1 = 0
					goto .done
				end
				a0 = mem64[stack + frame.buf_save]
				val = 0
				while val <u hundred do
					q = mem8[cur + val]
					mem8[a0 + val] = q
					val += 1
				end
				r0 := hundred
				r1 = 1
				.done:
			end
			ret
		end

	u64_hex:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, val @ abi.arg2, dig @ abi.arg3
			let cur @ abi.t0, out_len @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			frame locals(scratch: u8[32], buf_save: u64, cap_save: u64), align 16
				mem64[stack + frame.buf_save] = a0
				mem64[stack + frame.cap_save] = a1
				addr_stack @cur, frame.scratch
				cur += 32
				repeat
					dig = val
					dig &= 15
					if dig <u 10 then
						dig += '0'
					else
						dig += 87
					end
					cur -= 1
					mem8[cur] = dig
					val >>= 4
				until val == 0
				addr_stack @out_len, frame.scratch
				out_len += 32
				out_len -= cur
				a1 = mem64[stack + frame.cap_save]
				if out_len >u a1 then
					r0 = 0
					r1 = 0
					goto .done
				end
				a0 = mem64[stack + frame.buf_save]
				val = 0
				while val <u out_len do
					dig = mem8[cur + val]
					mem8[a0 + val] = dig
					val += 1
				end
				r0 := out_len
				r1 = 1
				.done:
			end
			ret
		end

	parse_u64:
		do
			let p @ abi.arg0, len @ abi.arg1, acc @ abi.arg2, d @ abi.arg3
			let lim @ abi.t0, tmp @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			if len == 0 then
				r0 = 0
				r1 = 0
				ret
			end
			acc = 0
			movi @lim, U64_MAX_DIV10
			while len >u 0 do
				d = mem8[p]
				d -= '0'
				if d >u 9 then
					r0 = 0
					r1 = 0
					ret
				end
				if acc >u lim then
					r0 = 0
					r1 = 0
					ret
				end
				if acc == lim then
					if d >u U64_MAX_MOD10 then
						r0 = 0
						r1 = 0
						ret
					end
				end
				tmp = acc
				tmp <<= 2
				acc += tmp
				acc <<= 1
				acc += d
				p += 1
				len -= 1
			end
			r0 := acc
			r1 = 1
			ret
		end

	parse_i64:
		do
			let p @ abi.arg0, len @ abi.arg1, acc @ abi.arg2, d @ abi.arg3
			let lim @ abi.t0, tmp @ abi.t1
			let is_neg @ abi.s0
			let r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.s0, align 16
				if len == 0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				is_neg = 0
				d = mem8[p]
				if d == '-' then
					is_neg = 1
					p += 1
					len -= 1
				elseif d == '+' then
					p += 1
					len -= 1
				end
				if len == 0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				acc = 0
				movi @lim, U64_MAX_DIV10
				while len >u 0 do
					d = mem8[p]
					d -= '0'
					if d >u 9 then
						r0 = 0
						r1 = 0
						goto .done
					end
					if acc >u lim then
						r0 = 0
						r1 = 0
						goto .done
					end
					if acc == lim then
						if d >u U64_MAX_MOD10 then
							r0 = 0
							r1 = 0
							goto .done
						end
					end
					tmp = acc
					tmp <<= 2
					acc += tmp
					acc <<= 1
					acc += d
					p += 1
					len -= 1
				end
				if is_neg == 0 then
					movi @lim, I64_MAX_U64
					if acc >u lim then
						r0 = 0
						r1 = 0
						goto .done
					end
					r0 := acc
					r1 = 1
				else
					movi @lim, I64_MIN_MAG
					if acc >u lim then
						r0 = 0
						r1 = 0
						goto .done
					end
					acc = -acc
					r0 := acc
					r1 = 1
				end
				.done:
			end
			ret
		end
end

align 4
_digit_pairs:
	byte "0001020304050607080910111213141516171819"
	byte "2021222324252627282930313233343536373839"
	byte "4041424344454647484950515253545556575859"
	byte "6061626364656667686970717273747576777879"
	byte "8081828384858687888990919293949596979899"
end
