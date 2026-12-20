// std/math/math.asm — Layer 1: Freestanding integer, alignment, and bit operations
// Dependencies: none (genuinely freestanding)
// Regions: text

module_version 1, 0, 0

if_abi none
	if_arch aarch64
		contract is_pow2
			inputs    x0
			outputs   x0
			clobbers  x1, flags
			stack_max 0
			stack_net 0
			ensures   x0 == if(old(x0) != 0 && (old(x0) & (old(x0) - 1)) == 0, 1, 0)
		end
		contract min_u64
			inputs    x0, x1
			outputs   x0
			clobbers  flags
			stack_max 0
			stack_net 0
			ensures   x0 == if(old(x0) <u old(x1), old(x0), old(x1))
		end
		contract max_u64
			inputs    x0, x1
			outputs   x0
			clobbers  flags
			stack_max 0
			stack_net 0
			ensures   x0 == if(old(x0) >u old(x1), old(x0), old(x1))
		end
		contract clz_u64
			inputs    x0
			outputs   x0
			clobbers  none
			stack_max 0
			stack_net 0
			ensures   x0 == clz64(old(x0))
		end
		contract ctz_u64
			inputs    x0
			outputs   x0
			clobbers  none
			stack_max 0
			stack_net 0
			ensures   x0 == ctz64(old(x0))
		end
		contract clz_u32
			inputs    x0
			outputs   x0
			clobbers  none
			stack_max 0
			stack_net 0
			ensures   x0 == clz64(zext32(old(x0))) - 32
		end
		contract ctz_u32
			inputs    x0
			outputs   x0
			clobbers  none
			stack_max 0
			stack_net 0
			ensures   x0 == if(zext32(old(x0)) == 0, 32, ctz64(zext32(old(x0))))
		end
		contract align_down
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2, flags
			stack_max 0
			stack_net 0
			ensures   x1 == if(old(x1) != 0 && (old(x1) & (old(x1) - 1)) == 0, 1, 0)
			ensures   x0 == if(old(x1) != 0 && (old(x1) & (old(x1) - 1)) == 0, old(x0) & ~(old(x1) - 1), 0)
		end
		contract align_up
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2, flags
			stack_max 0
			stack_net 0
			ensures   x1 == if(old(x1) != 0 && (old(x1) & (old(x1) - 1)) == 0 && no_uadd_ovf(old(x0), old(x1) - 1), 1, 0)
			ensures   x0 == if(old(x1) != 0 && (old(x1) & (old(x1) - 1)) == 0 && no_uadd_ovf(old(x0), old(x1) - 1), (old(x0) + old(x1) - 1) & ~(old(x1) - 1), 0)
		end
	elseif_arch x86_64
		contract is_pow2
			inputs    rdi
			outputs   rax
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
			ensures   rax == if(old(rdi) != 0 && (old(rdi) & (old(rdi) - 1)) == 0, 1, 0)
		end
		contract min_u64
			inputs    rdi, rsi
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
			ensures   rax == if(old(rdi) <u old(rsi), old(rdi), old(rsi))
		end
		contract max_u64
			inputs    rdi, rsi
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
			ensures   rax == if(old(rdi) >u old(rsi), old(rdi), old(rsi))
		end
		contract clz_u64
			inputs    rdi
			outputs   rax
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
			ensures   rax == clz64(old(rdi))
		end
		contract ctz_u64
			inputs    rdi
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
			ensures   rax == ctz64(old(rdi))
		end
		contract clz_u32
			inputs    rdi
			outputs   rax
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
			ensures   rax == clz64(zext32(old(rdi))) - 32
		end
		contract ctz_u32
			inputs    rdi
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
			ensures   rax == if(zext32(old(rdi)) == 0, 32, ctz64(zext32(old(rdi))))
		end
		contract align_down
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
			ensures   rdx == if(old(rsi) != 0 && (old(rsi) & (old(rsi) - 1)) == 0, 1, 0)
			ensures   rax == if(old(rsi) != 0 && (old(rsi) & (old(rsi) - 1)) == 0, old(rdi) & ~(old(rsi) - 1), 0)
		end
		contract align_up
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
			ensures   rdx == if(old(rsi) != 0 && (old(rsi) & (old(rsi) - 1)) == 0 && no_uadd_ovf(old(rdi), old(rsi) - 1), 1, 0)
			ensures   rax == if(old(rsi) != 0 && (old(rsi) & (old(rsi) - 1)) == 0 && no_uadd_ovf(old(rdi), old(rsi) - 1), (old(rdi) + old(rsi) - 1) & ~(old(rsi) - 1), 0)
		end
	end
else
	// hydro: function is_pow2(val: u64): bool
	contract is_pow2
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
		ensures   abi.ret0 == if(old(abi.arg0) != 0 && (old(abi.arg0) & (old(abi.arg0) - 1)) == 0, 1, 0)
	end
	// hydro: function min_u64(a: u64, b: u64): u64
	contract min_u64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
		ensures   abi.ret0 == if(old(abi.arg0) <u old(abi.arg1), old(abi.arg0), old(abi.arg1))
	end
	// hydro: function max_u64(a: u64, b: u64): u64
	contract max_u64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
		ensures   abi.ret0 == if(old(abi.arg0) >u old(abi.arg1), old(abi.arg0), old(abi.arg1))
	end
	// hydro: function clz_u64(val: u64): u64
	contract clz_u64
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
		ensures   abi.ret0 == clz64(old(abi.arg0))
	end
	// hydro: function ctz_u64(val: u64): u64
	contract ctz_u64
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
		ensures   abi.ret0 == ctz64(old(abi.arg0))
	end
	// hydro: function clz_u32(val: u32): u32
	contract clz_u32
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, flags
		stack_max 0
		stack_net 0
		ensures   abi.ret0 == clz64(zext32(old(abi.arg0))) - 32
	end
	// hydro: function ctz_u32(val: u32): u32
	contract ctz_u32
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, flags
		stack_max 0
		stack_net 0
		ensures   abi.ret0 == if(zext32(old(abi.arg0)) == 0, 32, ctz64(zext32(old(abi.arg0))))
	end
	// hydro: function align_down(val: u64, align: u64): (u64, bool)
	contract align_down
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
		ensures   abi.ret1 == if(old(abi.arg1) != 0 && (old(abi.arg1) & (old(abi.arg1) - 1)) == 0, 1, 0)
		ensures   abi.ret0 == if(old(abi.arg1) != 0 && (old(abi.arg1) & (old(abi.arg1) - 1)) == 0, old(abi.arg0) & ~(old(abi.arg1) - 1), 0)
	end
	// hydro: function align_up(val: u64, align: u64): (u64, bool)
	contract align_up
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
		ensures   abi.ret1 == if(old(abi.arg1) != 0 && (old(abi.arg1) & (old(abi.arg1) - 1)) == 0 && no_uadd_ovf(old(abi.arg0), old(abi.arg1) - 1), 1, 0)
		ensures   abi.ret0 == if(old(abi.arg1) != 0 && (old(abi.arg1) & (old(abi.arg1) - 1)) == 0 && no_uadd_ovf(old(abi.arg0), old(abi.arg1) - 1), (old(abi.arg0) + old(abi.arg1) - 1) & ~(old(abi.arg1) - 1), 0)
	end
end

region text
if_abi none
	if_arch aarch64
		align 4
		is_pow2:
			cbz x0, .no
			sub x1, x0, 1
			tst x0, x1
			cset x0, eq
			ret
		.no:
			ret

		min_u64:
			cmp x0, x1
			csel x0, x0, x1, lo
			ret

		max_u64:
			cmp x0, x1
			csel x0, x0, x1, hi
			ret

		clz_u64:
			clz x0, x0
			ret

		ctz_u64:
			rbit x0, x0
			clz x0, x0
			ret

		clz_u32:
			clz w0, w0
			ret

		ctz_u32:
			rbit w0, w0
			clz w0, w0
			ret

		align_down:
			cbz x1, .fail
			sub x2, x1, 1
			tst x1, x2
			b.ne .fail
			bic x0, x0, x2
			mov x1, 1
			ret
		.fail:
			mov x0, 0
			mov x1, 0
			ret

		align_up:
			cbz x1, .fail
			sub x2, x1, 1
			tst x1, x2
			b.ne .fail
			adds x0, x0, x2
			b.cs .fail
			bic x0, x0, x2
			mov x1, 1
			ret
		.fail:
			mov x0, 0
			mov x1, 0
			ret

		elseif_arch x86_64
		is_pow2:
			xor eax, eax
			test rdi, rdi
			jz .done
			lea rcx, [rdi - 1]
			test rdi, rcx
			sete al
		.done:
			ret

		min_u64:
			mov rax, rdi
			cmp rdi, rsi
			cmova rax, rsi
			ret

		max_u64:
			mov rax, rdi
			cmp rdi, rsi
			cmovb rax, rsi
			ret

		clz_u64:
			test rdi, rdi
			jz .zero
			bsr rcx, rdi
			mov eax, 63
			sub rax, rcx
			ret
		.zero:
			mov eax, 64
			ret

		ctz_u64:
			test rdi, rdi
			jz .zero
			bsf rax, rdi
			ret
		.zero:
			mov eax, 64
			ret

		clz_u32:
			test edi, edi
			jz .zero
			bsr ecx, edi
			mov eax, 31
			sub eax, ecx
			ret
		.zero:
			mov eax, 32
			ret

		ctz_u32:
			test edi, edi
			jz .zero
			bsf eax, edi
			ret
		.zero:
			mov eax, 32
			ret

		align_down:
			test rsi, rsi
			jz .fail
			lea rcx, [rsi - 1]
			test rsi, rcx
			jnz .fail
			not rcx
			mov rax, rdi
			and rax, rcx
			mov edx, 1
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

		align_up:
			test rsi, rsi
			jz .fail
			lea rcx, [rsi - 1]
			test rsi, rcx
			jnz .fail
			mov rax, rdi
			add rax, rcx
			jc .fail
			not rcx
			and rax, rcx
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
	is_pow2:
		do
			let v @ abi.arg0, t @ abi.t0, r @ abi.ret0
			if v == 0 then
				r = 0
				ret
			end
			t = v
			t -= 1
			t &= v
			if t == 0 then
				r = 1
			else
				r = 0
			end
			ret
		end

	min_u64:
		do
			let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
			if a <u b then
				r := a
			else
				r := b
			end
			ret
		end

	max_u64:
		do
			let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
			if a >u b then
				r := a
			else
				r := b
			end
			ret
		end

	clz_u64:
		do
			let v @ abi.arg0, t @ abi.t0, r @ abi.ret0
			if v == 0 then
				r = 64
				ret
			end
			if_arch aarch64
				clz @r, @v
			elseif_arch x86_64
				bsr @t, @v
				mov @r, 63
				sub @r, @t
			end
			ret
		end

	ctz_u64:
		do
			let v @ abi.arg0, r @ abi.ret0
			if v == 0 then
				r = 64
				ret
			end
			if_arch aarch64
				rbit @r, @v
				clz @r, @r
			elseif_arch x86_64
				bsf @r, @v
			end
			ret
		end

	clz_u32:
		do
			let v @ abi.arg0, t @ abi.t0, r @ abi.ret0
			v:32 = v:32
			if v == 0 then
				r = 32
				ret
			end
			if_arch aarch64
				clz @r, @v
				sub @r, @r, 32
			elseif_arch x86_64
				bsr @t, @v
				mov @r, 31
				sub @r, @t
			end
			ret
		end

	ctz_u32:
		do
			let v @ abi.arg0, r @ abi.ret0
			v:32 = v:32
			if v == 0 then
				r = 32
				ret
			end
			if_arch aarch64
				rbit @r, @v
				clz @r, @r
			elseif_arch x86_64
				bsf @r, @v
			end
			ret
		end

	align_down:
		do
			let val @ abi.arg0, alignment @ abi.arg1
			let mask @ abi.t0, tmp @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			if alignment == 0 then
				r0 = 0
				r1 = 0
				ret
			end
			mask = alignment
			mask -= 1
			tmp = alignment
			tmp &= mask
			if tmp ~= 0 then
				r0 = 0
				r1 = 0
				ret
			end
			mask = ~mask
			tmp = val
			tmp &= mask
			r0 := tmp
			r1 = 1
			ret
		end

	align_up:
		do
			let val @ abi.arg0, alignment @ abi.arg1
			let mask @ abi.t0, tmp @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			if alignment == 0 then
				r0 = 0
				r1 = 0
				ret
			end
			mask = alignment
			mask -= 1
			tmp = alignment
			tmp &= mask
			if tmp ~= 0 then
				r0 = 0
				r1 = 0
				ret
			end
			tmp = val
			tmp += mask
			if tmp <u val then
				r0 = 0
				r1 = 0
				ret
			end
			mask = ~mask
			tmp &= mask
			r0 := tmp
			r1 = 1
			ret
		end
end
end
