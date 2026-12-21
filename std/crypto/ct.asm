// std/crypto/ct.asm — Layer 1: Freestanding Constant-Time Cryptographic Primitives
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// ZERO secret-dependent branches or secret-dependent memory-index lookups.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// prove: secret_mem abi.arg0, abi.arg1
// hydro: function eq(a: *const u8, b: *const u8, len: usize): bool
contract eq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg2)
	requires  no_uadd_ovf(abi.arg1, abi.arg2)
	reads     abi.arg0, abi.arg2
	reads     abi.arg1, abi.arg2
	ensures   abi.ret0 <=u 1
end

// prove: secret abi.arg0, abi.arg1
// hydro: function eq_u64(a: u64, b: u64): u64
contract eq_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) == old(abi.arg1), 1, 0)
end

// prove: secret abi.arg0, abi.arg1
// hydro: function lt_u64(a: u64, b: u64): u64
contract lt_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) <u old(abi.arg1), 1, 0)
end

// prove: secret abi.arg0
// hydro: function mask_nonzero(x: u64): u64
contract mask_nonzero
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) != 0, 0xffffffffffffffff, 0)
end

// prove: secret abi.arg0, abi.arg1, abi.arg2
// hydro: function select_u64(mask: u64, a: u64, b: u64): u64
contract select_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) == 0, old(abi.arg2), if(old(abi.arg0) == 0xffffffffffffffff, old(abi.arg1), (old(abi.arg1) & old(abi.arg0)) | (old(abi.arg2) & ~old(abi.arg0))))
end

// prove: secret_mem abi.arg0, abi.arg1
// prove: secret abi.arg3
// hydro: function cmov(dst: *u8, src: *const u8, len: usize, cond: u64)
contract cmov
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg2)
	requires  no_uadd_ovf(abi.arg1, abi.arg2)
	writes    abi.arg0, abi.arg2
	reads     abi.arg1, abi.arg2
end

// prove: secret_mem abi.arg0
// hydro: function memzero(dst: *u8, len: usize)
contract memzero
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg1)
	writes    abi.arg0, abi.arg1
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

eq:
	do
		let a @ abi.arg0, b @ abi.arg1, len @ abi.arg2
		let diff @ abi.s0
		let ba @ abi.t0, bb @ abi.t1, i @ abi.arg3
		let res @ abi.ret0

		if len == 0 then
			res = 1
			ret
		end
		if a == 0 then
			res = 0
			ret
		end
		if b == 0 then
			res = 0
			ret
		end

		frame save abi.s0, align 16
			diff = 0
			i = 0
			// prove: invariant abi.arg3 <=u old(abi.arg2)
			// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1) && abi.arg2 == old(abi.arg2)
			// prove: decreases old(abi.arg2) - abi.arg3
			while i <u len do
				ba = mem8[a + i]
				bb = mem8[b + i]
				ba ^= bb
				diff |= ba
				i += 1
			end

			res = 0
			res -= diff
			res |= diff
			res >>= 63
			res ^= 1
		end
		ret
	end

eq_u64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let x @ abi.t0, neg @ abi.t1
		let res @ abi.ret0

		x := a
		x ^= b
		neg = 0
		neg -= x
		x |= neg
		x >>= 63
		x ^= 1
		res := x
		ret
	end

lt_u64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let diff @ abi.t0, nota @ abi.t1, xab @ abi.arg2, term1 @ abi.arg3
		let res @ abi.ret0

		// unsigned a < b: ((~a & b) | (~(a ^ b) & (a - b))) >> 63
		diff := a
		diff -= b
		nota = -1
		xab := a
		xab ^= b
		xab ^= nota
		xab &= diff
		nota ^= a
		term1 := nota
		term1 &= b
		term1 |= xab
		term1 >>= 63
		res := term1
		ret
	end

mask_nonzero:
	do
		let x @ abi.arg0
		let neg @ abi.t0, res @ abi.ret0

		neg = 0
		neg -= x
		neg |= x
		neg >>= 63
		res = 0
		res -= neg
		ret
	end

select_u64:
	do
		let mask @ abi.arg0, a @ abi.arg1, b @ abi.arg2
		let tmp @ abi.t0, res @ abi.ret0

		tmp := a
		tmp ^= b
		tmp &= mask
		tmp ^= b
		res := tmp
		ret
	end

cmov:
	do
		let dst_in @ abi.arg0, src_in @ abi.arg1, len_in @ abi.arg2, cond_in @ abi.arg3
		let mask @ abi.s0
		let i @ abi.arg3, d @ abi.t0, s @ abi.t1

		if len_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end
		if src_in == 0 then
			ret
		end

		frame save abi.s0, align 16
			// mask = (cond != 0) ? ~0 : 0 (branchless)
			d = 0
			d -= cond_in
			d |= cond_in
			d >>= 63
			mask = 0
			mask -= d

			i = 0
			// prove: invariant abi.arg3 <=u old(abi.arg2)
			// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1) && abi.arg2 == old(abi.arg2)
			// prove: decreases old(abi.arg2) - abi.arg3
			while i <u len_in do
				d = mem8[dst_in + i]
				s = mem8[src_in + i]
				s ^= d
				s &= mask
				d ^= s
				mem8[dst_in + i] = d
				i += 1
			end
		end
		ret
	end

memzero:
	do
		let dst @ abi.arg0, len @ abi.arg1
		let i @ abi.t0, zero @ abi.t1

		if dst == 0 then
			ret
		end
		if len == 0 then
			ret
		end

		zero = 0
		i = 0
		// prove: invariant abi.t0 <=u old(abi.arg1)
		// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1)
		// prove: decreases old(abi.arg1) - abi.t0
		while i <u len do
			mem8[dst + i] = zero
			i += 1
		end
		ret
	end

end
