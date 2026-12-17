// std/crypto/scrypt.asm — Layer 1: RFC 7914 scrypt Password-Based Key Derivation Function
// Dependencies: std/crypto/pbkdf2.asm (which imports sha256.asm, sha512.asm)
// Self-contained Salsa20/8 block core. Caller-owned work buffer; zero artificial cap on N/r/p.
// Zero OS, zero syscalls, zero heap, 0 bytes on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.
// Regions: rodata, text

module_version 1, 0, 0

import "std/crypto/pbkdf2.asm" as pbkdf2

// ============================================================================
// Parameter Struct (C layout)
// ============================================================================

struct ScryptParams, layout=c
	password:     u64           // +0   *const u8
	password_len: u64           // +8   usize
	salt:         u64           // +16  *const u8
	salt_len:     u64           // +24  usize
	n_cost:       u64           // +32  u64 (power of 2 >= 2)
	r:            u32           // +40  u32 (>= 1)
	p:            u32           // +44  u32 (>= 1)
	out:          u64           // +48  *u8
	out_len:      u64           // +56  usize
	work:         u64           // +64  *u8 (caller scratch >= work_size(n_cost, r, p))
	work_len:     u64           // +72  usize
end
assert ScryptParams.SIZE == 80
assert ScryptParams.password == 0
assert ScryptParams.password_len == 8
assert ScryptParams.salt == 16
assert ScryptParams.salt_len == 24
assert ScryptParams.n_cost == 32
assert ScryptParams.r == 40
assert ScryptParams.p == 44
assert ScryptParams.out == 48
assert ScryptParams.out_len == 56
assert ScryptParams.work == 64
assert ScryptParams.work_len == 72

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function work_size(n_cost: u64, r: u32, p: u32): u64
contract work_size
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function derive(params: *const ScryptParams): bool
contract derive
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1664
	stack_net 0
end

contract _salsa20_8
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _blockmix
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Read-Only Constants Region (Salsa20/8 Quarter-Round Index Schedule)
// ============================================================================

region rodata, align=16

_salsa_qr_idx:
	// 4 column quarter-rounds + 4 row quarter-rounds: (i0, i1, i2, i3)
	byte 0, 4, 8, 12
	byte 5, 9, 13, 1
	byte 10, 14, 2, 6
	byte 15, 3, 7, 11
	byte 0, 1, 2, 3
	byte 5, 6, 7, 4
	byte 10, 11, 8, 9
	byte 15, 12, 13, 14
	assert $ - _salsa_qr_idx == 32

end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// work_size(n_cost: u64, r: u32, p: u32): u64
// Returns 128 * r * (p + n_cost + 2) + 64, or 0 on invalid parameters / overflow.
align 16
work_size:
	do
		let n_v @ abi.arg0, r_v @ abi.arg1, p_v @ abi.arg2
		let mask32 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		// Zero-extend r and p to 64 bits
		mask32 = 1
		mask32 <<= 32
		mask32 -= 1
		r_v &= mask32
		p_v &= mask32

		// Validate n_cost >= 2 and power of 2
		if n_v <u 2 then
			res = 0
			ret
		end
		t0 = n_v
		t0 -= 1
		t0 &= n_v
		if t0 ~= 0 then
			res = 0
			ret
		end
		if r_v == 0 then
			res = 0
			ret
		end
		if p_v == 0 then
			res = 0
			ret
		end

		// RFC 7914: p * 128 * r <= (2^32 - 1) * 32  =>  r * p <= 0x3FFFFFFF
		t0 = r_v
		t0 *= p_v
		t1 = 1
		t1 <<= 30
		t1 -= 1
		if t0 >u t1 then
			res = 0
			ret
		end

		// Guard n_cost < 2^56 so sum = n_cost + p + 2 and sum << 7 never overflow
		t0 = n_v
		t0 >>= 56
		if t0 ~= 0 then
			res = 0
			ret
		end

		// sum128 = (n_cost + p + 2) << 7
		t0 = n_v
		t0 += p_v
		t0 += 2
		t1 = t0
		t1 >>= 57
		if t1 ~= 0 then
			res = 0
			ret
		end
		t0 <<= 7

		// Exact 64-bit overflow-checked multiplication: r_v * t0 + 64
		// hi = t0 >> 32, lo = t0 & 0xFFFFFFFF
		t1 = t0
		t1 >>= 32
		t1 *= r_v
		p_v = t1
		p_v >>= 32
		if p_v ~= 0 then
			res = 0
			ret
		end
		t1 <<= 32

		t0 &= mask32
		t0 *= r_v
		t1 += t0
		if t1 <u t0 then
			res = 0
			ret
		end
		t1 += 64
		if t1 <u 64 then
			res = 0
			ret
		end

		res = t1
		ret
	end

// _salsa20_8(blk64: *u8) — RFC 7914 Section 3 Salsa20/8 Core in-place on 64-byte block
align 16
_salsa20_8:
	do
		let blk_in @ abi.arg0
		let blk @ abi.s0, z_p @ abi.s1, tbl @ abi.s2, dr @ abi.s3, qr @ abi.s4
		let i0 @ abi.arg0, i1 @ abi.arg1, i2 @ abi.arg2, i3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(z: u32[16]), align 16
			blk = blk_in
			addr_stack @z_p, frame.z
			addr.near @tbl, _salsa_qr_idx

			// Copy 16 little-endian u32 words from blk to z
			i0 = 0
			while i0 <u 16 do
				t0 = mem32[blk + i0 * 4]
				mem32[z_p + i0 * 4] = t0
				i0 += 1
			end

			// 4 double-rounds (8 rounds total)
			dr = 0
			while dr <u 4 do
				qr = 0
				while qr <u 8 do
					t0 = qr
					t0 <<= 2
					t0 += tbl
					i0 = mem8[t0]
					i1 = mem8[t0 + 1]
					i2 = mem8[t0 + 2]
					i3 = mem8[t0 + 3]

					// z[i1] ^= rotl32(z[i0] + z[i3], 7)
					t0 = mem32[z_p + i0 * 4]
					t1 = mem32[z_p + i3 * 4]
					t0 += t1
					t0 <<= 32
					t0 >>= 32
					t1 = t0
					t0 <<= 7
					t1 >>= 25
					t0 |= t1
					t1 = mem32[z_p + i1 * 4]
					t1 ^= t0
					mem32[z_p + i1 * 4] = t1

					// z[i2] ^= rotl32(z[i1] + z[i0], 9)
					t0 = mem32[z_p + i1 * 4]
					t1 = mem32[z_p + i0 * 4]
					t0 += t1
					t0 <<= 32
					t0 >>= 32
					t1 = t0
					t0 <<= 9
					t1 >>= 23
					t0 |= t1
					t1 = mem32[z_p + i2 * 4]
					t1 ^= t0
					mem32[z_p + i2 * 4] = t1

					// z[i3] ^= rotl32(z[i2] + z[i1], 13)
					t0 = mem32[z_p + i2 * 4]
					t1 = mem32[z_p + i1 * 4]
					t0 += t1
					t0 <<= 32
					t0 >>= 32
					t1 = t0
					t0 <<= 13
					t1 >>= 19
					t0 |= t1
					t1 = mem32[z_p + i3 * 4]
					t1 ^= t0
					mem32[z_p + i3 * 4] = t1

					// z[i0] ^= rotl32(z[i3] + z[i2], 18)
					t0 = mem32[z_p + i3 * 4]
					t1 = mem32[z_p + i2 * 4]
					t0 += t1
					t0 <<= 32
					t0 >>= 32
					t1 = t0
					t0 <<= 18
					t1 >>= 14
					t0 |= t1
					t1 = mem32[z_p + i0 * 4]
					t1 ^= t0
					mem32[z_p + i0 * 4] = t1

					qr += 1
				end
				dr += 1
			end

			// Add back original block words (mod 2^32)
			i0 = 0
			while i0 <u 16 do
				t0 = mem32[blk + i0 * 4]
				t1 = mem32[z_p + i0 * 4]
				t0 += t1
				mem32[blk + i0 * 4] = t0
				i0 += 1
			end
		end
		ret
	end

// _blockmix(b_in: *const u8, y_out: *u8, r: u64, t64: *u8)
// RFC 7914 Section 4 scryptBlockMix
align 16
_blockmix:
	do
		let bin_in @ abi.arg0, yout_in @ abi.arg1, r_in @ abi.arg2, t64_in @ abi.arg3
		let a0 @ abi.arg0
		let b_in @ abi.s0, y_out @ abi.s1, r_v @ abi.s2, t64 @ abi.s3, idx @ abi.s4
		let p0 @ abi.arg1, p1 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			b_in = bin_in
			y_out = yout_in
			r_v = r_in
			t64 = t64_in

			// T = B[2*r - 1]
			p0 = r_v
			p0 <<= 1
			p0 -= 1
			p0 <<= 6
			p0 += b_in
			t0 = 0
			while t0 <u 64 do
				t1 = mem64[p0 + t0]
				mem64[t64 + t0] = t1
				t0 += 8
			end

			// For idx = 0 .. 2*r - 1
			idx = 0
			p1 = r_v
			p1 <<= 1
			while idx <u p1 do
				// T ^= B[idx]
				p0 = idx
				p0 <<= 6
				p0 += b_in
				t0 = 0
				while t0 <u 64 do
					t1 = mem64[t64 + t0]
					a0 = mem64[p0 + t0]
					t1 ^= a0
					mem64[t64 + t0] = t1
					t0 += 8
				end

				// T = Salsa20/8(T)
				a0 = t64
				invoke _salsa20_8

				// Store T into Y_out: even -> Y[idx/2], odd -> Y[r + idx/2]
				p0 = idx
				p0 >>= 1
				t0 = idx
				t0 &= 1
				if t0 ~= 0 then
					p0 += r_v
				end
				p0 <<= 6
				p0 += y_out
				t0 = 0
				while t0 <u 64 do
					t1 = mem64[t64 + t0]
					mem64[p0 + t0] = t1
					t0 += 8
				end

				idx += 1
				p1 = r_v
				p1 <<= 1
			end
		end
		ret
	end

// derive(params: *const ScryptParams): bool
align 16
derive:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let params @ abi.s0, b_base @ abi.s1, v_base @ abi.s2, x_p @ abi.s3, y_p @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pb: pbkdf2.Pbkdf2Params, n_s: u64, r_s: u64, p_s: u64, blk_sz: u64, t64_p: u64, p_idx: u64, k_idx: u64, b_cur: u64), align 16
			params = p_in

			// Basic pointer / length checks
			t0 = mem64[params + ScryptParams.out]
			t1 = mem64[params + ScryptParams.out_len]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			if t1 == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + ScryptParams.work]
			if t0 == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + ScryptParams.password]
			t1 = mem64[params + ScryptParams.password_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = 0
					goto .fail
				end
			end
			t0 = mem64[params + ScryptParams.salt]
			t1 = mem64[params + ScryptParams.salt_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = 0
					goto .fail
				end
			end

			// Load and validate N, r, p via work_size(N, r, p)
			a0 = mem64[params + ScryptParams.n_cost]
			a1 = mem32[params + ScryptParams.r]
			a2 = mem32[params + ScryptParams.p]
			mem64[stack + frame.n_s] = a0
			mem64[stack + frame.r_s] = a1
			mem64[stack + frame.p_s] = a2
			invoke work_size
			if res == 0 then
				res = 0
				goto .fail
			end
			t0 = mem64[params + ScryptParams.work_len]
			if t0 <u res then
				res = 0
				goto .fail
			end

			// Compute buffer partitions inside caller's work buffer:
			// blk_sz = 128 * r
			// B  = work (size p * blk_sz)
			// V  = B + p * blk_sz (size N * blk_sz)
			// X  = V + N * blk_sz (size blk_sz)
			// Y  = X + blk_sz (size blk_sz)
			// T  = Y + blk_sz (size 64)
			t0 = mem64[stack + frame.r_s]
			t0 <<= 7
			mem64[stack + frame.blk_sz] = t0

			b_base = mem64[params + ScryptParams.work]
			t1 = mem64[stack + frame.p_s]
			t1 *= t0
			v_base = b_base
			v_base += t1

			t1 = mem64[stack + frame.n_s]
			t1 *= t0
			x_p = v_base
			x_p += t1

			y_p = x_p
			y_p += t0

			t1 = y_p
			t1 += t0
			mem64[stack + frame.t64_p] = t1

			// Step 1: B = PBKDF2-HMAC-SHA256(Password, Salt, c=1, dkLen = p * 128 * r)
			addr_stack @a0, frame.pb
			t0 = mem64[params + ScryptParams.password]
			mem64[a0 + pbkdf2.Pbkdf2Params.password] = t0
			t0 = mem64[params + ScryptParams.password_len]
			mem64[a0 + pbkdf2.Pbkdf2Params.password_len] = t0
			t0 = mem64[params + ScryptParams.salt]
			mem64[a0 + pbkdf2.Pbkdf2Params.salt] = t0
			t0 = mem64[params + ScryptParams.salt_len]
			mem64[a0 + pbkdf2.Pbkdf2Params.salt_len] = t0
			t0 = 1
			mem32[a0 + pbkdf2.Pbkdf2Params.iterations] = t0
			t0 = 0
			mem32[a0 + pbkdf2.Pbkdf2Params._pad] = t0
			mem64[a0 + pbkdf2.Pbkdf2Params.out] = b_base
			t0 = mem64[stack + frame.p_s]
			t1 = mem64[stack + frame.blk_sz]
			t0 *= t1
			mem64[a0 + pbkdf2.Pbkdf2Params.out_len] = t0
			invoke pbkdf2.derive_sha256
			if res == 0 then
				res = 0
				goto .fail
			end

			// Step 2: For p_idx = 0 .. p - 1: SMix(B[p_idx], r, N, V, X, Y, T)
			t0 = 0
			mem64[stack + frame.p_idx] = t0
			t1 = mem64[stack + frame.p_s]
			while t0 <u t1 do
				// b_cur = b_base + p_idx * blk_sz
				t1 = mem64[stack + frame.blk_sz]
				t0 *= t1
				t0 += b_base
				mem64[stack + frame.b_cur] = t0

				// Copy B[p_idx] -> X
				a0 = 0
				while a0 <u t1 do
					a1 = mem64[t0 + a0]
					mem64[x_p + a0] = a1
					a0 += 8
				end

				// First SMix loop: k = 0 .. N - 1
				t0 = 0
				mem64[stack + frame.k_idx] = t0
				t1 = mem64[stack + frame.n_s]
				while t0 <u t1 do
					// Copy X -> V[k]
					t1 = mem64[stack + frame.blk_sz]
					a2 = t0
					a2 *= t1
					a2 += v_base
					a0 = 0
					while a0 <u t1 do
						a1 = mem64[x_p + a0]
						mem64[a2 + a0] = a1
						a0 += 8
					end

					// Y = BlockMix(X)
					a0 = x_p
					a1 = y_p
					a2 = mem64[stack + frame.r_s]
					a3 = mem64[stack + frame.t64_p]
					invoke _blockmix

					// Swap X and Y pointers
					t0 = x_p
					x_p = y_p
					y_p = t0

					t0 = mem64[stack + frame.k_idx]
					t0 += 1
					mem64[stack + frame.k_idx] = t0
					t1 = mem64[stack + frame.n_s]
				end

				// Second SMix loop: k = 0 .. N - 1
				t0 = 0
				mem64[stack + frame.k_idx] = t0
				t1 = mem64[stack + frame.n_s]
				while t0 <u t1 do
					// j = Integerify(X) mod N = mem64[x_p + blk_sz - 64] & (N - 1)
					a2 = mem64[stack + frame.blk_sz]
					a0 = a2
					a0 -= 64
					a0 = mem64[x_p + a0]
					t1 -= 1
					a0 &= t1

					// X ^= V[j]
					a0 *= a2
					a0 += v_base
					t0 = 0
					while t0 <u a2 do
						a1 = mem64[x_p + t0]
						a3 = mem64[a0 + t0]
						a1 ^= a3
						mem64[x_p + t0] = a1
						t0 += 8
					end

					// Y = BlockMix(X)
					a0 = x_p
					a1 = y_p
					a2 = mem64[stack + frame.r_s]
					a3 = mem64[stack + frame.t64_p]
					invoke _blockmix

					// Swap X and Y pointers
					t0 = x_p
					x_p = y_p
					y_p = t0

					t0 = mem64[stack + frame.k_idx]
					t0 += 1
					mem64[stack + frame.k_idx] = t0
					t1 = mem64[stack + frame.n_s]
				end

				// Copy X -> B[p_idx]
				t0 = mem64[stack + frame.b_cur]
				t1 = mem64[stack + frame.blk_sz]
				a0 = 0
				while a0 <u t1 do
					a1 = mem64[x_p + a0]
					mem64[t0 + a0] = a1
					a0 += 8
				end

				t0 = mem64[stack + frame.p_idx]
				t0 += 1
				mem64[stack + frame.p_idx] = t0
				t1 = mem64[stack + frame.p_s]
			end

			// Step 3: DK = PBKDF2-HMAC-SHA256(Password, B, c=1, dkLen = out_len)
			addr_stack @a0, frame.pb
			t0 = mem64[params + ScryptParams.password]
			mem64[a0 + pbkdf2.Pbkdf2Params.password] = t0
			t0 = mem64[params + ScryptParams.password_len]
			mem64[a0 + pbkdf2.Pbkdf2Params.password_len] = t0
			mem64[a0 + pbkdf2.Pbkdf2Params.salt] = b_base
			t0 = mem64[stack + frame.p_s]
			t1 = mem64[stack + frame.blk_sz]
			t0 *= t1
			mem64[a0 + pbkdf2.Pbkdf2Params.salt_len] = t0
			t0 = 1
			mem32[a0 + pbkdf2.Pbkdf2Params.iterations] = t0
			t0 = 0
			mem32[a0 + pbkdf2.Pbkdf2Params._pad] = t0
			t0 = mem64[params + ScryptParams.out]
			mem64[a0 + pbkdf2.Pbkdf2Params.out] = t0
			t0 = mem64[params + ScryptParams.out_len]
			mem64[a0 + pbkdf2.Pbkdf2Params.out_len] = t0
			invoke pbkdf2.derive_sha256

			// Zero B, X, Y, T scratch buffers (keep res in a0? Save res across zeroing!)
			a2 = res
			t0 = 0
			t1 = mem64[stack + frame.p_s]
			a0 = mem64[stack + frame.blk_sz]
			t1 *= a0
			a1 = 0
			while t0 <u t1 do
				mem64[b_base + t0] = a1
				t0 += 8
			end
			t0 = 0
			while t0 <u a0 do
				mem64[x_p + t0] = a1
				mem64[y_p + t0] = a1
				t0 += 8
			end
			a0 = mem64[stack + frame.t64_p]
			t0 = 0
			while t0 <u 64 do
				mem64[a0 + t0] = a1
				t0 += 8
			end
			res = a2
		.fail:
		end
		ret
	end

end
