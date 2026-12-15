// std/crypto/rsa.asm — Layer 1: Dual-Arch Freestanding Arbitrary-Exponent RSA Modexp (512..4096-bit)
// Computes big-endian base^exp mod mod_n using CIOS Montgomery multiplication and constant-time Montgomery ladder.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero hidden mutable globals).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28).

module_version 1, 0, 0

MIN_MOD_BYTES = 64
MAX_MOD_BYTES = 512
MAX_EXP_BYTES = 512
MAX_LIMBS = 64

struct ModexpParams, layout=c
	out:      u64
	base:     u64
	base_len: u64
	exp:      u64
	exp_len:  u64
	mod_n:    u64
	mod_len:  u64
end
assert ModexpParams.SIZE == 56
assert ModexpParams.out == 0
assert ModexpParams.base == 8
assert ModexpParams.base_len == 16
assert ModexpParams.exp == 24
assert ModexpParams.exp_len == 32
assert ModexpParams.mod_n == 40
assert ModexpParams.mod_len == 48

struct _MontMulParams, layout=c
	dst:    u64
	a:      u64
	b:      u64
	n:      u64
	k:      u64
	n0_inv: u64
end
assert _MontMulParams.SIZE == 48
assert _MontMulParams.dst == 0
assert _MontMulParams.a == 8
assert _MontMulParams.b == 16
assert _MontMulParams.n == 24
assert _MontMulParams.k == 32
assert _MontMulParams.n0_inv == 40

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function modexp(params: *const ModexpParams): bool
contract modexp
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3712
	stack_net 0
end

contract _be_to_limbs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _limbs_to_be
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _limbs_ge
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _limbs_sub
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _dbl_mod
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _add1_mod
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _cswap
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _mont_n0_inv
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _mont_mul
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// _be_to_limbs(dst: *u64, src: *const u8, byte_len: usize, k: usize)
align 16
_be_to_limbs:
	do
		let dst @ abi.arg0, src @ abi.arg1, pos @ abi.arg2, k @ abi.arg3
		let limb @ abi.s2, chunk @ abi.s3, acc @ abi.t0, bv @ abi.t1
		let j @ abi.s0, base @ abi.s1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			limb = 0
			while limb <u k do
				chunk = 8
				if pos <u chunk then
					chunk = pos
				end
				pos -= chunk
				base = src
				base += pos
				acc = 0
				j = 0
				while j <u chunk do
					acc <<= 8
					bv = mem8[base + j]
					acc |= bv
					j += 1
				end
				mem64[dst + limb * 8] = acc
				limb += 1
			end
		end
		ret
	end

// _limbs_to_be(dst: *u8, src: *const u64, byte_len: usize, k: usize)
align 16
_limbs_to_be:
	do
		let dst @ abi.arg0, src @ abi.arg1, pos @ abi.arg2, k @ abi.arg3
		let limb @ abi.s0, chunk @ abi.s1, val @ abi.t0, j @ abi.t1

		frame save abi.s0, abi.s1, align 16
			limb = 0
			while pos >u 0 do
				if limb <u k then
					val = mem64[src + limb * 8]
				else
					val = 0
				end
				chunk = 8
				if pos <u chunk then
					chunk = pos
				end
				j = 0
				while j <u chunk do
					pos -= 1
					mem8[dst + pos] = val
					val >>= 8
					j += 1
				end
				limb += 1
			end
		end
		ret
	end

// _limbs_ge(a: *const u64, b: *const u64, k: usize) -> u64 (1 if a >= b, 0 if a < b)
align 16
_limbs_ge:
	do
		let pa @ abi.arg0, pb @ abi.arg1, idx @ abi.arg2
		let va @ abi.t0, vb @ abi.t1, rv @ abi.ret0
		while idx >u 0 do
			idx -= 1
			va = mem64[pa + idx * 8]
			vb = mem64[pb + idx * 8]
			if va >u vb then
				rv = 1
				ret
			end
			if va <u vb then
				rv = 0
				ret
			end
		end
		rv = 1
		ret
	end

// _limbs_sub(dst: *u64, a: *const u64, b: *const u64, k: usize)
align 16
_limbs_sub:
	do
		let dst @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, k @ abi.arg3
		let idx @ abi.s3, borrow @ abi.s4, va @ abi.t0, vb @ abi.t1
		let diff1 @ abi.s0, brw1 @ abi.s1, diff2 @ abi.s2

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			borrow = 0
			idx = 0
			while idx <u k do
				va = mem64[pa + idx * 8]
				vb = mem64[pb + idx * 8]
				diff1 = va
				diff1 -= vb
				brw1 = 0
				if va <u vb then
					brw1 = 1
				end
				diff2 = diff1
				diff2 -= borrow
				if diff1 <u borrow then
					brw1 |= 1
				end
				mem64[dst + idx * 8] = diff2
				borrow = brw1
				idx += 1
			end
		end
		ret
	end

// _dbl_mod(x: *u64, n: *const u64, k: usize)
// Computes x = (2 * x) mod n in-place (precondition: x < n).
align 16
_dbl_mod:
	do
		let x_in @ abi.arg0, n_in @ abi.arg1, k_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let x_p @ abi.s0, n_p @ abi.s1, k_v @ abi.s2, carry @ abi.s3
		let idx @ abi.arg3, val @ abi.t0, ncarry @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			x_p = x_in
			n_p = n_in
			k_v = k_in

			carry = 0
			idx = 0
			while idx <u k_v do
				val = mem64[x_p + idx * 8]
				ncarry = val
				ncarry >>= 63
				val <<= 1
				val |= carry
				mem64[x_p + idx * 8] = val
				carry = ncarry
				idx += 1
			end

			if carry ~= 0 then
				a0 = x_p
				a1 = x_p
				a2 = n_p
				a3 = k_v
				invoke _limbs_sub
			else
				a0 = x_p
				a1 = n_p
				a2 = k_v
				invoke _limbs_ge
				if rv ~= 0 then
					a0 = x_p
					a1 = x_p
					a2 = n_p
					a3 = k_v
					invoke _limbs_sub
				end
			end
		end
		ret
	end

// _add1_mod(x: *u64, n: *const u64, k: usize)
// Computes x = (x + 1) mod n in-place (precondition: x < n).
align 16
_add1_mod:
	do
		let x_in @ abi.arg0, n_in @ abi.arg1, k_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let x_p @ abi.s0, n_p @ abi.s1, k_v @ abi.s2, carry @ abi.s3
		let idx @ abi.arg3, val @ abi.t0, nval @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			x_p = x_in
			n_p = n_in
			k_v = k_in

			carry = 1
			idx = 0
			while idx <u k_v do
				val = mem64[x_p + idx * 8]
				nval = val
				nval += carry
				carry = 0
				if nval <u val then
					carry = 1
				end
				mem64[x_p + idx * 8] = nval
				idx += 1
			end

			if carry ~= 0 then
				a0 = x_p
				a1 = x_p
				a2 = n_p
				a3 = k_v
				invoke _limbs_sub
			else
				a0 = x_p
				a1 = n_p
				a2 = k_v
				invoke _limbs_ge
				if rv ~= 0 then
					a0 = x_p
					a1 = x_p
					a2 = n_p
					a3 = k_v
					invoke _limbs_sub
				end
			end
		end
		ret
	end

// _cswap(a: *u64, b: *u64, k: usize, swap_bit: u64)
// Constant-time conditional swap of k limbs when swap_bit == 1 (swap_bit must be 0 or 1).
align 16
_cswap:
	do
		let pa @ abi.arg0, pb @ abi.arg1, k @ abi.arg2, mask @ abi.arg3
		let va @ abi.t0, vb @ abi.t1
		mask = -mask
		while k >u 0 do
			k -= 1
			va = mem64[pa + k * 8]
			vb = mem64[pb + k * 8]
			va ~= vb
			va &= mask
			vb ~= va
			mem64[pb + k * 8] = vb
			vb = mem64[pa + k * 8]
			vb ~= va
			mem64[pa + k * 8] = vb
		end
		ret
	end

// _mont_n0_inv(n0: u64) -> u64 (-n0^(-1) mod 2^64)
align 16
_mont_n0_inv:
	do
		let n0 @ abi.arg0, inv @ abi.arg1, cnt @ abi.arg2, tmp @ abi.t0
		let rv @ abi.ret0
		inv = 1
		cnt = 0
		while cnt <u 6 do
			tmp = n0
			tmp *= inv
			tmp = -tmp
			tmp += 2
			inv *= tmp
			cnt += 1
		end
		inv = -inv
		rv = inv
		ret
	end

// _mont_mul(params: *const _MontMulParams)
// Pin-safe CIOS Montgomery multiplication: dst = a * b * R^(-1) mod n (dst may alias a or b).
align 16
_mont_mul:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0

		let t_p @ abi.s0, carry @ abi.s1, k_reg @ abi.s2
		let mul_v @ abi.s3, ptr_v @ abi.s4

		// Inner-loop temporaries (avoid abi.arg2/rdx, abi.ret0/rax, and abi.s5 for pin-safety)
		let j_idx @ abi.arg0, y_val @ abi.arg1, tmp @ abi.arg2, t_val @ abi.arg3
		let lo @ abi.t0, hi @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(t: u64[66], dst_p: u64, a_p: u64, b_p: u64, n_p: u64, n0_v: u64, i_idx: u64), align 16
			lo = mem64[p_in + _MontMulParams.dst]
			mem64[stack + frame.dst_p] = lo
			lo = mem64[p_in + _MontMulParams.a]
			mem64[stack + frame.a_p] = lo
			lo = mem64[p_in + _MontMulParams.b]
			mem64[stack + frame.b_p] = lo
			lo = mem64[p_in + _MontMulParams.n]
			mem64[stack + frame.n_p] = lo
			lo = mem64[p_in + _MontMulParams.n0_inv]
			mem64[stack + frame.n0_v] = lo
			k_reg = mem64[p_in + _MontMulParams.k]
			addr_stack @t_p, frame.t

			// Zero t[0..k+1]
			tmp = k_reg
			tmp += 2
			j_idx = 0
			lo = 0
			while j_idx <u tmp do
				mem64[t_p + j_idx * 8] = lo
				j_idx += 1
			end

			// Outer CIOS loop: i = 0 .. k-1
			lo = 0
			mem64[stack + frame.i_idx] = lo
			while lo <u k_reg do
				// Step A: t = t + a[i] * b
				ptr_v = mem64[stack + frame.a_p]
				mul_v = mem64[ptr_v + lo * 8]
				ptr_v = mem64[stack + frame.b_p]
				carry = 0
				j_idx = 0
				while j_idx <u k_reg do
					y_val = mem64[ptr_v + j_idx * 8]
					t_val = mem64[t_p + j_idx * 8]
					if_arch aarch64
						mul @lo, @mul_v, @y_val
						umulh @hi, @mul_v, @y_val
						adds @lo, @lo, @t_val
						adc @hi, @hi, xzr
						adds @lo, @lo, @carry
						adc @hi, @hi, xzr
					elseif_arch x86
						mov rax, @mul_v
						mul @y_val
						add rax, @t_val
						adc rdx, 0
						add rax, @carry
						adc rdx, 0
						mov @lo, rax
						mov @hi, rdx
					end
					mem64[t_p + j_idx * 8] = lo
					carry = hi
					j_idx += 1
				end

				// Propagate carry into t[k] and t[k+1]
				t_val = mem64[t_p + k_reg * 8]
				lo = t_val
				lo += carry
				hi = 0
				if lo <u t_val then
					hi = 1
				end
				mem64[t_p + k_reg * 8] = lo
				tmp = k_reg
				tmp += 1
				mem64[t_p + tmp * 8] = hi

				// Step B: m = t[0] * n0_inv mod 2^64, t = (t + m * n) / 2^64
				mul_v = mem64[t_p]
				tmp = mem64[stack + frame.n0_v]
				mul_v *= tmp
				ptr_v = mem64[stack + frame.n_p]

				// j = 0: low limb cancels to 0, keep carry
				y_val = mem64[ptr_v]
				t_val = mem64[t_p]
				if_arch aarch64
					mul @lo, @mul_v, @y_val
					umulh @hi, @mul_v, @y_val
					adds @lo, @lo, @t_val
					adc @hi, @hi, xzr
				elseif_arch x86
					mov rax, @mul_v
					mul @y_val
					add rax, @t_val
					adc rdx, 0
					mov @hi, rdx
				end
				carry = hi

				// j = 1 .. k-1
				j_idx = 1
				while j_idx <u k_reg do
					y_val = mem64[ptr_v + j_idx * 8]
					t_val = mem64[t_p + j_idx * 8]
					if_arch aarch64
						mul @lo, @mul_v, @y_val
						umulh @hi, @mul_v, @y_val
						adds @lo, @lo, @t_val
						adc @hi, @hi, xzr
						adds @lo, @lo, @carry
						adc @hi, @hi, xzr
					elseif_arch x86
						mov rax, @mul_v
						mul @y_val
						add rax, @t_val
						adc rdx, 0
						add rax, @carry
						adc rdx, 0
						mov @lo, rax
						mov @hi, rdx
					end
					tmp = j_idx
					tmp -= 1
					mem64[t_p + tmp * 8] = lo
					carry = hi
					j_idx += 1
				end

				// Propagate carry into t[k-1] and t[k]
				t_val = mem64[t_p + k_reg * 8]
				lo = t_val
				lo += carry
				hi = 0
				if lo <u t_val then
					hi = 1
				end
				tmp = k_reg
				tmp -= 1
				mem64[t_p + tmp * 8] = lo

				tmp = k_reg
				tmp += 1
				t_val = mem64[t_p + tmp * 8]
				t_val += hi
				mem64[t_p + k_reg * 8] = t_val

				lo = mem64[stack + frame.i_idx]
				lo += 1
				mem64[stack + frame.i_idx] = lo
			end

			// Final conditional subtraction: if t[k] != 0 || t[0..k-1] >= n then dst = t - n else dst = t
			t_val = mem64[t_p + k_reg * 8]
			if t_val ~= 0 then
				a0 = mem64[stack + frame.dst_p]
				a1 = t_p
				a2 = mem64[stack + frame.n_p]
				a3 = k_reg
				invoke _limbs_sub
			else
				a0 = t_p
				a1 = mem64[stack + frame.n_p]
				a2 = k_reg
				invoke _limbs_ge
				if rv ~= 0 then
					a0 = mem64[stack + frame.dst_p]
					a1 = t_p
					a2 = mem64[stack + frame.n_p]
					a3 = k_reg
					invoke _limbs_sub
				else
					ptr_v = mem64[stack + frame.dst_p]
					j_idx = 0
					while j_idx <u k_reg do
						lo = mem64[t_p + j_idx * 8]
						mem64[ptr_v + j_idx * 8] = lo
						j_idx += 1
					end
				end
			end
		end
		ret
	end

// ============================================================================
// Public: modexp(params: *const ModexpParams) -> bool
// ============================================================================
align 16
modexp:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let n_p @ abi.s0, r0_p @ abi.s1, r1_p @ abi.s2, k_v @ abi.s3, idx @ abi.s4

		// Validate parameter pointer and fields
		if p_in == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + ModexpParams.out]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + ModexpParams.exp]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + ModexpParams.mod_n]
		if t0 == 0 then
			rv = 0
			ret
		end
		t1 = mem64[p_in + ModexpParams.base_len]
		if t1 >u MAX_MOD_BYTES then
			rv = 0
			ret
		end
		if t1 >u 0 then
			t0 = mem64[p_in + ModexpParams.base]
			if t0 == 0 then
				rv = 0
				ret
			end
		end
		t0 = mem64[p_in + ModexpParams.exp_len]
		if t0 == 0 then
			rv = 0
			ret
		end
		if t0 >u MAX_EXP_BYTES then
			rv = 0
			ret
		end
		t0 = mem64[p_in + ModexpParams.mod_len]
		if t0 <u MIN_MOD_BYTES then
			rv = 0
			ret
		end
		if t0 >u MAX_MOD_BYTES then
			rv = 0
			ret
		end
		// Modulus must be odd: (mod_n[mod_len - 1] & 1) == 1
		t1 = mem64[p_in + ModexpParams.mod_n]
		t0 -= 1
		t0 = mem8[t1 + t0]
		t0 &= 1
		if t0 == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n_limbs: u64[64], r0_limbs: u64[64], r1_limbs: u64[64], r2_limbs: u64[64], mp: u8[48], params_p: u64, n0_inv: u64, cur_byte: u64, bit_cnt: u64, bit_val: u64), align 16
			mem64[stack + frame.params_p] = p_in
			addr_stack @n_p, frame.n_limbs
			addr_stack @r0_p, frame.r0_limbs
			addr_stack @r1_p, frame.r1_limbs

			// k = (mod_len + 7) >> 3
			k_v = mem64[p_in + ModexpParams.mod_len]
			k_v += 7
			k_v >>= 3

			// 1. Load modulus N into n_limbs[0..k-1]
			t0 = mem64[stack + frame.params_p]
			a0 = n_p
			a1 = mem64[t0 + ModexpParams.mod_n]
			a2 = mem64[t0 + ModexpParams.mod_len]
			a3 = k_v
			invoke _be_to_limbs

			// Edge case: if N == 1, result is 0
			t0 = mem64[n_p]
			t1 = 1
			if t0 == 1 then
				idx = 1
				while idx <u k_v do
					t0 = mem64[n_p + idx * 8]
					if t0 ~= 0 then
						t1 = 0
						break
					end
					idx += 1
				end
			else
				t1 = 0
			end
			if t1 ~= 0 then
				t0 = mem64[stack + frame.params_p]
				a0 = mem64[t0 + ModexpParams.out]
				a1 = mem64[t0 + ModexpParams.mod_len]
				idx = 0
				t1 = 0
				while idx <u a1 do
					mem8[a0 + idx] = t1
					idx += 1
				end
				rv = 1
				goto .cleanup
			end

			// 2. Compute n0_inv = -n[0]^(-1) mod 2^64
			a0 = mem64[n_p]
			invoke _mont_n0_inv
			mem64[stack + frame.n0_inv] = rv
			addr_stack @a1, frame.mp
			mem64[a1 + _MontMulParams.n] = n_p
			mem64[a1 + _MontMulParams.k] = k_v
			mem64[a1 + _MontMulParams.n0_inv] = rv

			// 3. Compute r0 = R mod N = 2^(64*k) mod N
			idx = 0
			t0 = 0
			while idx <u k_v do
				mem64[r0_p + idx * 8] = t0
				idx += 1
			end
			t0 = 1
			mem64[r0_p] = t0

			idx = k_v
			idx <<= 6
			while idx >u 0 do
				a0 = r0_p
				a1 = n_p
				a2 = k_v
				invoke _dbl_mod
				idx -= 1
			end

			// 4. Compute r2 = R^2 mod N by doubling R mod N another 64*k times
			addr_stack @a0, frame.r2_limbs
			idx = 0
			while idx <u k_v do
				t0 = mem64[r0_p + idx * 8]
				mem64[a0 + idx * 8] = t0
				idx += 1
			end
			idx = k_v
			idx <<= 6
			while idx >u 0 do
				addr_stack @a0, frame.r2_limbs
				a1 = n_p
				a2 = k_v
				invoke _dbl_mod
				idx -= 1
			end

			// 5. Reduce base mod N into r1_limbs[0..k-1]
			idx = 0
			t0 = 0
			while idx <u k_v do
				mem64[r1_p + idx * 8] = t0
				idx += 1
			end

			t0 = mem64[stack + frame.params_p]
			t1 = mem64[t0 + ModexpParams.base_len]
			a2 = mem64[t0 + ModexpParams.mod_len]
			if t1 == 0 then
				// base == 0 -> r1_limbs is already 0
			elseif t1 <=u a2 then
				// Fast path: load directly and reduce if base >= N
				a0 = r1_p
				a1 = mem64[t0 + ModexpParams.base]
				a2 = t1
				a3 = k_v
				invoke _be_to_limbs

				a0 = r1_p
				a1 = n_p
				a2 = k_v
				invoke _limbs_ge
				if rv ~= 0 then
					// Fall back to exact bit-by-bit reduction for base >= N
					idx = 0
					t0 = 0
					while idx <u k_v do
						mem64[r1_p + idx * 8] = t0
						idx += 1
					end
					goto .reduce_base_bits
				end
			else
				.reduce_base_bits:
				// Bit-by-bit reduction of arbitrary-length big-endian base mod N
				idx = 0
				t0 = mem64[stack + frame.params_p]
				t1 = mem64[t0 + ModexpParams.base_len]
				while idx <u t1 do
					t0 = mem64[stack + frame.params_p]
					t0 = mem64[t0 + ModexpParams.base]
					t0 = mem8[t0 + idx]
					mem64[stack + frame.cur_byte] = t0
					t1 = 8
					mem64[stack + frame.bit_cnt] = t1
					while t1 >u 0 do
						t1 -= 1
						mem64[stack + frame.bit_cnt] = t1

						a0 = r1_p
						a1 = n_p
						a2 = k_v
						invoke _dbl_mod

						t0 = mem64[stack + frame.cur_byte]
						t1 = t0
						t1 >>= 7
						t1 &= 1
						t0 <<= 1
						mem64[stack + frame.cur_byte] = t0
						if t1 ~= 0 then
							a0 = r1_p
							a1 = n_p
							a2 = k_v
							invoke _add1_mod
						end
						t1 = mem64[stack + frame.bit_cnt]
					end
					idx += 1
					t0 = mem64[stack + frame.params_p]
					t1 = mem64[t0 + ModexpParams.base_len]
				end
			end

			// 6. Convert reduced base r1 into Montgomery domain: r1 = mont_mul(r1, R^2)
			addr_stack @a0, frame.mp
			mem64[a0 + _MontMulParams.dst] = r1_p
			mem64[a0 + _MontMulParams.a] = r1_p
			addr_stack @a2, frame.r2_limbs
			mem64[a0 + _MontMulParams.b] = a2
			invoke _mont_mul

			// 7. Constant-time Montgomery ladder over all bits of exp (MSB -> LSB)
			// Invariant: r0 = base^prefix * R mod N, r1 = base^(prefix+1) * R mod N
			idx = 0
			t0 = mem64[stack + frame.params_p]
			t1 = mem64[t0 + ModexpParams.exp_len]
			while idx <u t1 do
				t0 = mem64[stack + frame.params_p]
				t0 = mem64[t0 + ModexpParams.exp]
				t0 = mem8[t0 + idx]
				mem64[stack + frame.cur_byte] = t0
				t1 = 8
				mem64[stack + frame.bit_cnt] = t1
				while t1 >u 0 do
					t1 -= 1
					mem64[stack + frame.bit_cnt] = t1

					t0 = mem64[stack + frame.cur_byte]
					t1 = t0
					t1 >>= 7
					t1 &= 1
					mem64[stack + frame.bit_val] = t1
					t0 <<= 1
					mem64[stack + frame.cur_byte] = t0

					// cswap(r0, r1, k, bit)
					a0 = r0_p
					a1 = r1_p
					a2 = k_v
					a3 = t1
					invoke _cswap

					// r1 = mont_mul(r0, r1)
					addr_stack @a0, frame.mp
					mem64[a0 + _MontMulParams.dst] = r1_p
					mem64[a0 + _MontMulParams.a] = r0_p
					mem64[a0 + _MontMulParams.b] = r1_p
					invoke _mont_mul

					// r0 = mont_mul(r0, r0)
					addr_stack @a0, frame.mp
					mem64[a0 + _MontMulParams.dst] = r0_p
					mem64[a0 + _MontMulParams.a] = r0_p
					mem64[a0 + _MontMulParams.b] = r0_p
					invoke _mont_mul

					// cswap(r0, r1, k, bit)
					a0 = r0_p
					a1 = r1_p
					a2 = k_v
					a3 = mem64[stack + frame.bit_val]
					invoke _cswap

					t1 = mem64[stack + frame.bit_cnt]
				end
				idx += 1
				t0 = mem64[stack + frame.params_p]
				t1 = mem64[t0 + ModexpParams.exp_len]
			end

			// 8. Convert r0 out of Montgomery domain: r0 = mont_mul(r0, 1)
			addr_stack @a2, frame.r2_limbs
			idx = 0
			t0 = 0
			while idx <u k_v do
				mem64[a2 + idx * 8] = t0
				idx += 1
			end
			t0 = 1
			mem64[a2] = t0

			addr_stack @a0, frame.mp
			mem64[a0 + _MontMulParams.dst] = r0_p
			mem64[a0 + _MontMulParams.a] = r0_p
			// a2 already points to r2_limbs (= 1)
			mem64[a0 + _MontMulParams.b] = a2
			invoke _mont_mul

			// 9. Serialize r0 as big-endian mod_len bytes into out
			t0 = mem64[stack + frame.params_p]
			a0 = mem64[t0 + ModexpParams.out]
			a1 = r0_p
			a2 = mem64[t0 + ModexpParams.mod_len]
			a3 = k_v
			invoke _limbs_to_be

			rv = 1

			.cleanup:
			// Scrub stack limb buffers
			addr_stack @a2, frame.r2_limbs
			idx = 0
			t0 = 0
			while idx <u k_v do
				mem64[n_p + idx * 8] = t0
				mem64[r0_p + idx * 8] = t0
				mem64[r1_p + idx * 8] = t0
				mem64[a2 + idx * 8] = t0
				idx += 1
			end
		end
		ret
	end

end
