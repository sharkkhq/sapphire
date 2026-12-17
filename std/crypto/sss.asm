// std/crypto/sss.asm — Layer 1: Shamir's Secret Sharing over GF(2^8) (AES poly 0x11B)
// Dependencies: none (zero OS, zero syscalls, zero heap, 0 bytes on import, --no-simd, pin-safe)
// Constant-time GF(2^8) multiply & Fermat a^254 inverse — zero secret-dependent table lookups.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Parameter Structs (C layout)
// ============================================================================

struct SssSplitParams, layout=c
	secret:     u64             // +0   *const u8
	secret_len: u64             // +8   usize
	shares_out: u64             // +16  *u8 (size >= num_shares * (1 + secret_len))
	threshold:  u32             // +24  u32 (2 <= threshold <= num_shares <= 255)
	num_shares: u32             // +28  u32 (2 <= num_shares <= 255)
	rand_bytes: u64             // +32  *const u8 ((threshold - 1) * secret_len random bytes)
	rand_len:   u64             // +40  usize
end
assert SssSplitParams.SIZE == 48
assert SssSplitParams.secret == 0
assert SssSplitParams.secret_len == 8
assert SssSplitParams.shares_out == 16
assert SssSplitParams.threshold == 24
assert SssSplitParams.num_shares == 28
assert SssSplitParams.rand_bytes == 32
assert SssSplitParams.rand_len == 40

struct SssCombineParams, layout=c
	shares:     u64             // +0   *const u8 (num_shares * (1 + secret_len) bytes)
	num_shares: u32             // +8   u32 (2 <= num_shares <= 255)
	_pad:       u32             // +12  u32
	secret_len: u64             // +16  usize
	secret_out: u64             // +24  *u8 (size >= secret_len)
end
assert SssCombineParams.SIZE == 32
assert SssCombineParams.shares == 0
assert SssCombineParams.num_shares == 8
assert SssCombineParams.secret_len == 16
assert SssCombineParams.secret_out == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function split(p: *const SssSplitParams): bool
contract split
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function combine(p: *const SssCombineParams): bool
contract combine
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract _gf256_mul
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _gf256_inv
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _gf256_mul(a: u8, b: u8): u8
// Constant-time GF(2^8) multiplication modulo x^8 + x^4 + x^3 + x + 1 (0x11B).
align 16
_gf256_mul:
	do
		let a @ abi.arg0, b @ abi.arg1
		let prod @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		a &= 0xff
		b &= 0xff
		prod = 0
		cnt = 8
		repeat
			// mask = -(b & 1)
			t0 = b
			t0 &= 1
			t1 = 0
			t1 -= t0
			t0 = a
			t0 &= t1
			prod ^= t0

			// hmask = -((a >> 7) & 1)
			t0 = a
			t0 >>= 7
			t0 &= 1
			t1 = 0
			t1 -= t0
			a <<= 1
			a &= 0xff
			t0 = 0x1b
			t0 &= t1
			a ^= t0

			b >>= 1
			cnt -= 1
		until cnt == 0

		res = prod
		ret
	end

// _gf256_inv(a: u8): u8
// Constant-time GF(2^8) multiplicative inverse via Fermat's Little Theorem: a^254.
align 16
_gf256_inv:
	do
		let a_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let cur @ abi.s0, acc @ abi.s1, cnt @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			// cur = a^2, acc = a^2
			a0 := a_in
			a1 = a_in
			invoke _gf256_mul
			cur = res
			acc = res

			// Multiply by a^4, a^8, a^16, a^32, a^64, a^128
			cnt = 6
			repeat
				a0 = cur
				a1 = cur
				invoke _gf256_mul
				cur = res

				a0 = acc
				a1 = cur
				invoke _gf256_mul
				acc = res

				cnt -= 1
			until cnt == 0

			res = acc
		end
		ret
	end

// split(p: *const SssSplitParams): bool
align 16
split:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let params @ abi.s0, s_idx @ abi.s1, b_idx @ abi.s2, d_idx @ abi.s3, acc @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, thresh: u64, nshares: u64, stride: u64, share_p: u64, x_val: u64), align 16
			params = p_in

			// Validate pointers & dimensions
			t0 = mem64[params + SssSplitParams.secret]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + SssSplitParams.shares_out]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + SssSplitParams.rand_bytes]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + SssSplitParams.secret_len]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			// Guard secret_len against overflow when multiplied by 255
			t1 = t0
			t1 >>= 56
			if t1 ~= 0 then
				res = 0
				goto .fail
			end
			mem64[stack + frame.slen] = t0
			t0 += 1
			mem64[stack + frame.stride] = t0

			t0 = mem32[params + SssSplitParams.threshold]
			t1 = mem32[params + SssSplitParams.num_shares]
			if t0 <u 2 then
				res = 0
				goto .fail
			end
			if t1 <u t0 then
				res = 0
				goto .fail
			end
			if t1 >u 255 then
				res = 0
				goto .fail
			end
			mem64[stack + frame.thresh] = t0
			mem64[stack + frame.nshares] = t1

			// Validate rand_len >= (threshold - 1) * secret_len
			t0 -= 1
			t1 = mem64[stack + frame.slen]
			t0 *= t1
			t1 = mem64[params + SssSplitParams.rand_len]
			if t1 <u t0 then
				res = 0
				goto .fail
			end

			// Generate each share s_idx = 0 .. num_shares - 1 (x = s_idx + 1)
			s_idx = 0
			t1 = mem64[stack + frame.nshares]
			while s_idx <u t1 do
				t0 = s_idx
				t0 += 1
				mem64[stack + frame.x_val] = t0

				// share_p = shares_out + s_idx * stride
				t1 = mem64[stack + frame.stride]
				a0 = s_idx
				a0 *= t1
				t1 = mem64[params + SssSplitParams.shares_out]
				a0 += t1
				mem64[stack + frame.share_p] = a0
				mem8[a0] = t0

				// Evaluate polynomial for each secret byte b_idx = 0 .. secret_len - 1
				b_idx = 0
				t1 = mem64[stack + frame.slen]
				while b_idx <u t1 do
					acc = 0
					d_idx = mem64[stack + frame.thresh]
					d_idx -= 1
					while d_idx >u 0 do
						// acc = gf256_mul(acc, x) ^ rand_bytes[(d_idx - 1) * slen + b_idx]
						a0 = acc
						a1 = mem64[stack + frame.x_val]
						invoke _gf256_mul

						t0 = d_idx
						t0 -= 1
						t1 = mem64[stack + frame.slen]
						t0 *= t1
						t0 += b_idx
						t1 = mem64[params + SssSplitParams.rand_bytes]
						t0 = mem8[t1 + t0]
						acc = res
						acc ^= t0

						d_idx -= 1
					end

					// Final Horner step: acc = gf256_mul(acc, x) ^ secret[b_idx]
					a0 = acc
					a1 = mem64[stack + frame.x_val]
					invoke _gf256_mul
					t1 = mem64[params + SssSplitParams.secret]
					t0 = mem8[t1 + b_idx]
					acc = res
					acc ^= t0

					t1 = mem64[stack + frame.share_p]
					t0 = b_idx
					t0 += 1
					mem8[t1 + t0] = acc

					b_idx += 1
					t1 = mem64[stack + frame.slen]
				end

				s_idx += 1
				t1 = mem64[stack + frame.nshares]
			end

			res = 1
			.fail:
		end
		ret
	end

// combine(p: *const SssCombineParams): bool
align 16
combine:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let params @ abi.s0, i_idx @ abi.s1, j_idx @ abi.s2, num_v @ abi.s3, den_v @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lag: u8[256], slen: u64, nshares: u64, stride: u64, xi_v: u64), align 16
			params = p_in

			// Validate pointers & dimensions
			t0 = mem64[params + SssCombineParams.shares]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + SssCombineParams.secret_out]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + SssCombineParams.secret_len]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			t1 = t0
			t1 >>= 56
			if t1 ~= 0 then
				res = 0
				goto .fail
			end
			mem64[stack + frame.slen] = t0
			t0 += 1
			mem64[stack + frame.stride] = t0

			t0 = mem32[params + SssCombineParams.num_shares]
			if t0 <u 2 then
				res = 0
				goto .fail
			end
			if t0 >u 255 then
				res = 0
				goto .fail
			end
			mem64[stack + frame.nshares] = t0

			// Validate all x-coordinates are non-zero and pairwise distinct
			i_idx = 0
			t1 = mem64[stack + frame.nshares]
			while i_idx <u t1 do
				t0 = mem64[stack + frame.stride]
				a0 = i_idx
				a0 *= t0
				t0 = mem64[params + SssCombineParams.shares]
				num_v = mem8[t0 + a0]
				if num_v == 0 then
					res = 0
					goto .fail
				end

				j_idx = i_idx
				j_idx += 1
				while j_idx <u t1 do
					t0 = mem64[stack + frame.stride]
					a0 = j_idx
					a0 *= t0
					t0 = mem64[params + SssCombineParams.shares]
					den_v = mem8[t0 + a0]
					if den_v == num_v then
						res = 0
						goto .fail
					end
					j_idx += 1
				end

				i_idx += 1
			end

			// Precompute Lagrange basis coefficients L_i(0) = prod_{j!=i} x_j / (x_j ^ x_i)
			i_idx = 0
			t1 = mem64[stack + frame.nshares]
			while i_idx <u t1 do
				t0 = mem64[stack + frame.stride]
				a0 = i_idx
				a0 *= t0
				t0 = mem64[params + SssCombineParams.shares]
				t0 = mem8[t0 + a0]
				mem64[stack + frame.xi_v] = t0

				num_v = 1
				den_v = 1
				j_idx = 0
				while j_idx <u t1 do
					if j_idx ~= i_idx then
						t0 = mem64[stack + frame.stride]
						a0 = j_idx
						a0 *= t0
						t0 = mem64[params + SssCombineParams.shares]
						a1 = mem8[t0 + a0]
						// num_v *= x_j
						a0 = num_v
						invoke _gf256_mul
						num_v = res

						// den_v *= (x_j ^ x_i)
						t0 = mem64[stack + frame.stride]
						a0 = j_idx
						a0 *= t0
						t0 = mem64[params + SssCombineParams.shares]
						a1 = mem8[t0 + a0]
						t0 = mem64[stack + frame.xi_v]
						a1 ^= t0
						a0 = den_v
						invoke _gf256_mul
						den_v = res
					end
					j_idx += 1
					t1 = mem64[stack + frame.nshares]
				end

				// lag[i_idx] = num_v * gf256_inv(den_v)
				a0 = den_v
				invoke _gf256_inv
				a1 = res
				a0 = num_v
				invoke _gf256_mul
				addr_stack @t0, frame.lag
				mem8[t0 + i_idx] = res

				i_idx += 1
				t1 = mem64[stack + frame.nshares]
			end

			// Reconstruct each secret byte b = 0 .. secret_len - 1
			i_idx = 0
			t1 = mem64[stack + frame.slen]
			while i_idx <u t1 do
				num_v = 0
				j_idx = 0
				den_v = mem64[stack + frame.nshares]
				while j_idx <u den_v do
					// y_j = shares[j_idx * stride + 1 + i_idx]
					t0 = mem64[stack + frame.stride]
					a0 = j_idx
					a0 *= t0
					a0 += i_idx
					a0 += 1
					t0 = mem64[params + SssCombineParams.shares]
					a0 = mem8[t0 + a0]

					addr_stack @t0, frame.lag
					a1 = mem8[t0 + j_idx]
					invoke _gf256_mul
					num_v ^= res

					j_idx += 1
				end

				t0 = mem64[params + SssCombineParams.secret_out]
				mem8[t0 + i_idx] = num_v

				i_idx += 1
				t1 = mem64[stack + frame.slen]
			end

			// Zero lag[256]
			addr_stack @t0, frame.lag
			i_idx = 0
			t1 = 0
			while i_idx <u 256 do
				mem64[t0 + i_idx] = t1
				i_idx += 8
			end

			res = 1
			.fail:
		end
		ret
	end

end
