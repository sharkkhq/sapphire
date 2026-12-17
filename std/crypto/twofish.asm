// std/crypto/twofish.asm — Layer 1: Schneier Twofish Block Cipher (128/192/256-bit keys)
// Constant-time: zero secret-dependent branches, zero secret-indexed memory lookups,
// register-only nibble-packed q0/q1 permutations, and zeroed stack locals on return.
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: rodata, text

module_version 1, 0, 0

// ---- Constants ----
BLOCK_SIZE = 16
KEY_SIZE_128 = 16
KEY_SIZE_192 = 24
KEY_SIZE_256 = 32

// ---- Twofish Expanded Key Schedule (184 bytes, C layout) ----
struct TwofishKey, layout=c
	k_words: u32 // +0     2 (128-bit), 3 (192-bit), or 4 (256-bit)
	pad0: u32 // +4     alignment padding
	rk: u32[40] // +8     40 round/whitening subkeys K0..K39
	s_vec: u32[4] // +168   reversed RS key vector S_{k-1}..S_0
end
assert TwofishKey.SIZE == 184
assert TwofishKey.k_words == 0
assert TwofishKey.rk == 8
assert TwofishKey.s_vec == 168

// ============================================================================
// Contracts
// ============================================================================

contract _gf_mul
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _q_perm
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _h_func
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function init(k: *TwofishKey, key: *const u8, key_len: usize): bool
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function encrypt_block(k: *const TwofishKey, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function decrypt_block(k: *const TwofishKey, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// ============================================================================
// Read-Only Public Matrices (RS & MDS — indexed only by public loop counters)
// ============================================================================

region rodata, align=16

_tf_rs:
	byte 0x01, 0xa4, 0x55, 0x87, 0x5a, 0x58, 0xdb, 0x9e
	byte 0xa4, 0x56, 0x82, 0xf3, 0x1e, 0xc6, 0x68, 0xe5
	byte 0x02, 0xa1, 0xfc, 0xc1, 0x47, 0xae, 0x3d, 0x19
	byte 0xa4, 0x55, 0x87, 0x5a, 0x58, 0xdb, 0x9e, 0x03

_tf_mds:
	byte 0x01, 0xef, 0x5b, 0x5b
	byte 0x5b, 0xef, 0xef, 0x01
	byte 0xef, 0x5b, 0x01, 0xef
	byte 0xef, 0x01, 0xef, 0x5b

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Internal: _gf_mul(a: u8, b: u8, poly_low8: u8): u8 (branchless constant-time)
align 4
_gf_mul:
	do
		let a_in @ abi.arg0, b_in @ abi.arg1, poly @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, acc @ abi.t1, cnt @ abi.arg3
		a_in &= 0xff
		b_in &= 0xff
		poly &= 0xff
		acc = 0
		cnt = 8
		while cnt ~= 0 do
			// acc ^= a_in & (0 - (b_in & 1))
			t0 := b_in
			t0 &= 1
			t0 = -t0
			t0 &= a_in
			acc ^= t0
			// a_in = ((a_in << 1) & 0xff) ^ (poly & (0 - ((a_in >> 7) & 1)))
			t0 := a_in
			t0 >>= 7
			t0 &= 1
			t0 = -t0
			t0 &= poly
			a_in <<= 1
			a_in &= 0xff
			a_in ^= t0
			b_in >>= 1
			cnt -= 1
		end
		rv := acc
		ret
	end

// Internal: _q_perm(x: u8, sel: u64): u8 (sel=0 -> q0, sel=1 -> q1)
// Register-only 4x4-bit nibble-packed permutation (zero memory accesses).
align 4
_q_perm:
	do
		let x_in @ abi.arg0, sel @ abi.arg1
		let a @ abi.arg2, b @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		a := x_in
		a >>= 4
		a &= 0xf
		b := x_in
		b &= 0xf

		// Round 1: a1 = a ^ b; b1 = a ^ ror4(b, 1) ^ ((a << 3) & 0xf)
		t0 := b
		t0 >>= 1
		t1 := b
		t1 <<= 3
		t0 |= t1
		t1 := a
		t1 <<= 3
		t0 ^= t1
		t0 ^= a
		t0 &= 0xf
		a ^= b
		b := t0

		// Nibble tables t0, t1 packed into 64-bit immediates
		// Extract a2 = (T0 >> (a * 4)) & 0xf via 4-bit CT barrel shift
		if sel == 0 then
			movi @t0, 0x4ace95b023f6d718
		else
			movi @t0, 0x5ca04913e67fdb82
		end
		x_in := a
		x_in >>= 3
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 32
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := a
		x_in >>= 2
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 16
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := a
		x_in >>= 1
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 8
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := a
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 4
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		a := t0
		a &= 0xf

		// Extract b2 = (T1 >> (b * 4)) & 0xf via 4-bit CT barrel shift
		if sel == 0 then
			movi @t0, 0xd9076a4f53218bce
		else
			movi @t0, 0x809f5ad673c4b2e1
		end
		x_in := b
		x_in >>= 3
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 32
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := b
		x_in >>= 2
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 16
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := b
		x_in >>= 1
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 8
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := b
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 4
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		b := t0
		b &= 0xf

		// Round 2: a3 = a2 ^ b2; b3 = a2 ^ ror4(b2, 1) ^ ((a2 << 3) & 0xf)
		t0 := b
		t0 >>= 1
		t1 := b
		t1 <<= 3
		t0 |= t1
		t1 := a
		t1 <<= 3
		t0 ^= t1
		t0 ^= a
		t0 &= 0xf
		a ^= b
		b := t0

		// Extract a4 = (T2 >> (a * 4)) & 0xf via 4-bit CT barrel shift
		if sel == 0 then
			movi @t0, 0x17423f8c09d6e5ab
		else
			movi @t0, 0xf3b28de0a96157c4
		end
		x_in := a
		x_in >>= 3
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 32
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := a
		x_in >>= 2
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 16
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := a
		x_in >>= 1
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 8
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := a
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 4
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		a := t0
		a &= 0xf

		// Extract b4 = (T3 >> (b * 4)) & 0xf via 4-bit CT barrel shift
		if sel == 0 then
			movi @t0, 0xac5803b9e6214f7d
		else
			movi @t0, 0xa802f746ed3c159b
		end
		x_in := b
		x_in >>= 3
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 32
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := b
		x_in >>= 2
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 16
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := b
		x_in >>= 1
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 8
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		x_in := b
		x_in &= 1
		x_in = -x_in
		t1 := t0
		t1 >>= 4
		t1 ^= t0
		t1 &= x_in
		t0 ^= t1
		t0 &= 0xf

		t0 <<= 4
		t0 |= a
		rv := t0
		ret
	end

// Internal: _h_func(x: u32, L: *const u32, k_words: u64): u32
// Also computes g(X) = h(X, S, k_words) on the fly with zero secret-indexed lookups.
align 4
_h_func:
	do
		let x_in @ abi.arg0, l_in @ abi.arg1, k_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let l_s @ abi.s0, k_s @ abi.s1, acc_s @ abi.s2, col_s @ abi.s3, row_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(yb: u8[8]), align 16
			l_s := l_in
			k_s := k_in

			// Unpack x into yb[0..3]
			t0 := x_in
			t0 &= 0xff
			mem8[stack + frame.yb + 0] = t0
			t0 := x_in
			t0 >>= 8
			t0 &= 0xff
			mem8[stack + frame.yb + 1] = t0
			t0 := x_in
			t0 >>= 16
			t0 &= 0xff
			mem8[stack + frame.yb + 2] = t0
			t0 := x_in
			t0 >>= 24
			t0 &= 0xff
			mem8[stack + frame.yb + 3] = t0

			if k_s == 4 then
				a0 = mem8[stack + frame.yb + 0]
				a1 = 1
				invoke _q_perm
				t1 = mem8[l_s + 12]
				rv ^= t1
				mem8[stack + frame.yb + 0] = rv

				a0 = mem8[stack + frame.yb + 1]
				a1 = 0
				invoke _q_perm
				t1 = mem8[l_s + 13]
				rv ^= t1
				mem8[stack + frame.yb + 1] = rv

				a0 = mem8[stack + frame.yb + 2]
				a1 = 0
				invoke _q_perm
				t1 = mem8[l_s + 14]
				rv ^= t1
				mem8[stack + frame.yb + 2] = rv

				a0 = mem8[stack + frame.yb + 3]
				a1 = 1
				invoke _q_perm
				t1 = mem8[l_s + 15]
				rv ^= t1
				mem8[stack + frame.yb + 3] = rv
			end

			if k_s >=u 3 then
				a0 = mem8[stack + frame.yb + 0]
				a1 = 1
				invoke _q_perm
				t1 = mem8[l_s + 8]
				rv ^= t1
				mem8[stack + frame.yb + 0] = rv

				a0 = mem8[stack + frame.yb + 1]
				a1 = 1
				invoke _q_perm
				t1 = mem8[l_s + 9]
				rv ^= t1
				mem8[stack + frame.yb + 1] = rv

				a0 = mem8[stack + frame.yb + 2]
				a1 = 0
				invoke _q_perm
				t1 = mem8[l_s + 10]
				rv ^= t1
				mem8[stack + frame.yb + 2] = rv

				a0 = mem8[stack + frame.yb + 3]
				a1 = 0
				invoke _q_perm
				t1 = mem8[l_s + 11]
				rv ^= t1
				mem8[stack + frame.yb + 3] = rv
			end

			// Stage 2 & 1 & final q-box
			// y0 = q1[q0[q0[y0] ^ L1_0] ^ L0_0]
			a0 = mem8[stack + frame.yb + 0]
			a1 = 0
			invoke _q_perm
			t1 = mem8[l_s + 4]
			a0 := rv
			a0 ^= t1
			a1 = 0
			invoke _q_perm
			t1 = mem8[l_s + 0]
			a0 := rv
			a0 ^= t1
			a1 = 1
			invoke _q_perm
			mem8[stack + frame.yb + 0] = rv

			// y1 = q0[q0[q1[y1] ^ L1_1] ^ L0_1]
			a0 = mem8[stack + frame.yb + 1]
			a1 = 1
			invoke _q_perm
			t1 = mem8[l_s + 5]
			a0 := rv
			a0 ^= t1
			a1 = 0
			invoke _q_perm
			t1 = mem8[l_s + 1]
			a0 := rv
			a0 ^= t1
			a1 = 0
			invoke _q_perm
			mem8[stack + frame.yb + 1] = rv

			// y2 = q1[q1[q0[y2] ^ L1_2] ^ L0_2]
			a0 = mem8[stack + frame.yb + 2]
			a1 = 0
			invoke _q_perm
			t1 = mem8[l_s + 6]
			a0 := rv
			a0 ^= t1
			a1 = 1
			invoke _q_perm
			t1 = mem8[l_s + 2]
			a0 := rv
			a0 ^= t1
			a1 = 1
			invoke _q_perm
			mem8[stack + frame.yb + 2] = rv

			// y3 = q0[q1[q1[y3] ^ L1_3] ^ L0_3]
			a0 = mem8[stack + frame.yb + 3]
			a1 = 1
			invoke _q_perm
			t1 = mem8[l_s + 7]
			a0 := rv
			a0 ^= t1
			a1 = 1
			invoke _q_perm
			t1 = mem8[l_s + 3]
			a0 := rv
			a0 ^= t1
			a1 = 0
			invoke _q_perm
			mem8[stack + frame.yb + 3] = rv

			// Branchless MDS matrix multiply (reuse l_s for _tf_mds pointer)
			addr.near @l_s, _tf_mds
			acc_s = 0
			col_s = 0
			while col_s <u 4 do
				addr_stack @t0, frame.yb
				k_s = mem8[t0 + col_s]
				row_s = 0
				while row_s <u 4 do
					t0 := row_s
					t0 <<= 2
					t0 += col_s
					a0 = mem8[l_s + t0]
					a1 := k_s
					a2 = 0x69
					invoke _gf_mul
					// Shift byte into position (row_s * 8; row_s is public 0..3)
					if row_s == 1 then
						rv <<= 8
					end
					if row_s == 2 then
						rv <<= 16
					end
					if row_s == 3 then
						rv <<= 24
					end
					acc_s ^= rv
					row_s += 1
				end
				col_s += 1
			end

			// Zero stack locals before return
			t0 = 0
			mem64[stack + frame.yb] = t0
			rv := acc_s
		end
		ret
	end

// Initialize Twofish key schedule (16, 24, or 32 bytes)
align 4
init:
	do
		let ks_in @ abi.arg0, key_in @ abi.arg1, klen_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ks @ abi.s0, key_s @ abi.s1, kw @ abi.s2, i_s @ abi.s3, j_s @ abi.s4
		if ks_in == 0 then
			rv = 0
			ret
		end
		if key_in == 0 then
			rv = 0
			ret
		end
		if klen_in ~= 16 then
			if klen_in ~= 24 then
				if klen_in ~= 32 then
					rv = 0
					ret
				end
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(me: u32[4], mo: u32[4], row_v: u64, acc_v: u64, a_v: u64), align 16
			ks := ks_in
			key_s := key_in
			kw := klen_in
			kw >>= 3
			mem32[ks + TwofishKey.k_words] = kw:32
			t0 = 0
			mem32[ks + 4] = t0:32
			mem64[ks + TwofishKey.s_vec + 0] = t0
			mem64[ks + TwofishKey.s_vec + 8] = t0
			mem64[stack + frame.me + 0] = t0
			mem64[stack + frame.me + 8] = t0
			mem64[stack + frame.mo + 0] = t0
			mem64[stack + frame.mo + 8] = t0

			// Split key into Me (even 32-bit words) and Mo (odd 32-bit words)
			i_s = 0
			while i_s <u kw do
				t0 := i_s
				t0 <<= 3
				t1 = mem32[key_s + t0]
				addr_stack @a0, frame.me
				a1 := i_s
				a1 <<= 2
				mem32[a0 + a1] = t1:32

				t0 += 4
				t1 = mem32[key_s + t0]
				addr_stack @a0, frame.mo
				mem32[a0 + a1] = t1:32
				i_s += 1
			end

			// Compute S vector via RS matrix directly into TwofishKey.s_vec (reverse order)
			i_s = 0
			while i_s <u kw do
				t0 = 0
				mem64[stack + frame.row_v] = t0
				while t0 <u 4 do
					t1 = 0
					mem64[stack + frame.acc_v] = t1
					j_s = 0
					while j_s <u 8 do
						// RS[row][col] * key[8*i + col] in GF(2^8, 0x14d)
						addr.near @a0, _tf_rs
						t0 = mem64[stack + frame.row_v]
						t0 <<= 3
						t0 += j_s
						a0 = mem8[a0 + t0]

						t1 := i_s
						t1 <<= 3
						t1 += j_s
						a1 = mem8[key_s + t1]

						a2 = 0x4d
						invoke _gf_mul

						t1 = mem64[stack + frame.acc_v]
						t1 ^= rv
						mem64[stack + frame.acc_v] = t1
						j_s += 1
					end

					// Store byte into ks.s_vec[(kw - 1 - i_s)*4 + row]
					t0 := kw
					t0 -= 1
					t0 -= i_s
					t0 <<= 2
					t1 = mem64[stack + frame.row_v]
					t0 += t1
					t0 += TwofishKey.s_vec
					t1 = mem64[stack + frame.acc_v]
					mem8[ks + t0] = t1

					t0 = mem64[stack + frame.row_v]
					t0 += 1
					mem64[stack + frame.row_v] = t0
				end
				i_s += 1
			end

			// Generate 40 subkeys K0..K39
			i_s = 0
			while i_s <u 20 do
				// A = h(2*i * 0x01010101, Me, kw)
				a0 := i_s
				a0 <<= 1
				movi @t0, 0x01010101
				a0:32 *= t0:32
				addr_stack @a1, frame.me
				a2 := kw
				invoke _h_func
				mem64[stack + frame.a_v] = rv

				// B = rol32(h((2*i + 1) * 0x01010101, Mo, kw), 8)
				a0 := i_s
				a0 <<= 1
				a0 += 1
				movi @t0, 0x01010101
				a0:32 *= t0:32
				addr_stack @a1, frame.mo
				a2 := kw
				invoke _h_func
				t0:32 := rv:32
				t1:32 := rv:32
				t0:32 <<= 8
				t1:32 >>= 24
				t0:32 |= t1:32

				// K[2i] = (A + B) mod 2^32
				a0 = mem64[stack + frame.a_v]
				a1:32 := a0:32
				a1:32 += t0:32
				j_s := i_s
				j_s <<= 3
				j_s += TwofishKey.rk
				mem32[ks + j_s] = a1:32

				// K[2i+1] = rol32((A + 2*B) mod 2^32, 9)
				a1:32 := t0:32
				a1:32 <<= 1
				a1:32 += a0:32
				t1:32 := a1:32
				a1:32 <<= 9
				t1:32 >>= 23
				a1:32 |= t1:32
				j_s += 4
				mem32[ks + j_s] = a1:32

				i_s += 1
			end

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.me + 0] = t0
			mem64[stack + frame.me + 8] = t0
			mem64[stack + frame.mo + 0] = t0
			mem64[stack + frame.mo + 8] = t0
			mem64[stack + frame.row_v] = t0
			mem64[stack + frame.acc_v] = t0
			mem64[stack + frame.a_v] = t0

			rv = 1
		end
		ret
	end

// Encrypt single 16-byte block: encrypt_block(k, in16, out16)
align 4
encrypt_block:
	do
		let ks_in @ abi.arg0, in_p @ abi.arg1, out_p @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ks @ abi.s0, r_0 @ abi.s1, r_1 @ abi.s2, r_2 @ abi.s3, r_3 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_s: u64, rnd: u64, t0_v: u64, f0: u64), align 16
			ks := ks_in
			mem64[stack + frame.out_s] = out_p

			// Load + input whitening (K0..K3)
			r_0 = mem32[in_p + 0]
			t0 = mem32[ks + TwofishKey.rk + 0]
			r_0:32 ^= t0:32
			r_1 = mem32[in_p + 4]
			t0 = mem32[ks + TwofishKey.rk + 4]
			r_1:32 ^= t0:32
			r_2 = mem32[in_p + 8]
			t0 = mem32[ks + TwofishKey.rk + 8]
			r_2:32 ^= t0:32
			r_3 = mem32[in_p + 12]
			t0 = mem32[ks + TwofishKey.rk + 12]
			r_3:32 ^= t0:32

			t0 = 0
			mem64[stack + frame.rnd] = t0
			while t0 <u 16 do
				// T0 = g(r_0) = h(r_0, s_vec, k_words)
				a0:32 := r_0:32
				a1 := ks
				a1 += TwofishKey.s_vec
				a2 = mem32[ks + TwofishKey.k_words]
				invoke _h_func
				mem64[stack + frame.t0_v] = rv

				// T1 = g(rol32(r_1, 8)) = h(rol32(r_1, 8), s_vec, k_words)
				a0:32 := r_1:32
				t1:32 := r_1:32
				a0:32 <<= 8
				t1:32 >>= 24
				a0:32 |= t1:32
				a1 := ks
				a1 += TwofishKey.s_vec
				a2 = mem32[ks + TwofishKey.k_words]
				invoke _h_func
				a1:32 := rv:32
				a0 = mem64[stack + frame.t0_v]

				// F0 = T0 + T1 + K[2r+8], F1 = T0 + 2*T1 + K[2r+9]
				t0 = mem64[stack + frame.rnd]
				t1 := t0
				t1 <<= 3
				t1 += TwofishKey.rk + 32
				a3 = mem32[ks + t1]
				a3:32 += a0:32
				a3:32 += a1:32
				mem64[stack + frame.f0] = a3

				t1 += 4
				a3 = mem32[ks + t1]
				a3:32 += a0:32
				a1:32 <<= 1
				a3:32 += a1:32

				// r_2 = ror32(r_2 ^ F0, 1)
				a0 = mem64[stack + frame.f0]
				r_2:32 ^= a0:32
				t1:32 := r_2:32
				r_2:32 >>= 1
				t1:32 <<= 31
				r_2:32 |= t1:32

				// r_3 = rol32(r_3, 1) ^ F1
				t1:32 := r_3:32
				r_3:32 <<= 1
				t1:32 >>= 31
				r_3:32 |= t1:32
				r_3:32 ^= a3:32

				// Swap (r_0, r_1) <-> (r_2, r_3)
				t1 := r_0
				r_0 := r_2
				r_2 := t1
				t1 := r_1
				r_1 := r_3
				r_3 := t1

				t0 = mem64[stack + frame.rnd]
				t0 += 1
				mem64[stack + frame.rnd] = t0
			end

			// Undo last swap + output whitening (K4..K7)
			a3 = mem64[stack + frame.out_s]

			t0 = mem32[ks + TwofishKey.rk + 16]
			r_2:32 ^= t0:32
			mem32[a3 + 0] = r_2:32

			t0 = mem32[ks + TwofishKey.rk + 20]
			r_3:32 ^= t0:32
			mem32[a3 + 4] = r_3:32

			t0 = mem32[ks + TwofishKey.rk + 24]
			r_0:32 ^= t0:32
			mem32[a3 + 8] = r_0:32

			t0 = mem32[ks + TwofishKey.rk + 28]
			r_1:32 ^= t0:32
			mem32[a3 + 12] = r_1:32

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.out_s] = t0
			mem64[stack + frame.rnd] = t0
			mem64[stack + frame.t0_v] = t0
			mem64[stack + frame.f0] = t0
		end
		ret
	end

// Decrypt single 16-byte block: decrypt_block(k, in16, out16)
align 4
decrypt_block:
	do
		let ks_in @ abi.arg0, in_p @ abi.arg1, out_p @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ks @ abi.s0, r_0 @ abi.s1, r_1 @ abi.s2, r_2 @ abi.s3, r_3 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_s: u64, rnd: u64, t0_v: u64, f0: u64), align 16
			ks := ks_in
			mem64[stack + frame.out_s] = out_p

			// Load + input whitening (K4..K7)
			r_0 = mem32[in_p + 0]
			t0 = mem32[ks + TwofishKey.rk + 16]
			r_0:32 ^= t0:32
			r_1 = mem32[in_p + 4]
			t0 = mem32[ks + TwofishKey.rk + 20]
			r_1:32 ^= t0:32
			r_2 = mem32[in_p + 8]
			t0 = mem32[ks + TwofishKey.rk + 24]
			r_2:32 ^= t0:32
			r_3 = mem32[in_p + 12]
			t0 = mem32[ks + TwofishKey.rk + 28]
			r_3:32 ^= t0:32

			t0 = 16
			mem64[stack + frame.rnd] = t0
			while t0 ~= 0 do
				t0 -= 1
				mem64[stack + frame.rnd] = t0

				// T0 = g(r_0) = h(r_0, s_vec, k_words)
				a0:32 := r_0:32
				a1 := ks
				a1 += TwofishKey.s_vec
				a2 = mem32[ks + TwofishKey.k_words]
				invoke _h_func
				mem64[stack + frame.t0_v] = rv

				// T1 = g(rol32(r_1, 8)) = h(rol32(r_1, 8), s_vec, k_words)
				a0:32 := r_1:32
				t1:32 := r_1:32
				a0:32 <<= 8
				t1:32 >>= 24
				a0:32 |= t1:32
				a1 := ks
				a1 += TwofishKey.s_vec
				a2 = mem32[ks + TwofishKey.k_words]
				invoke _h_func
				a1:32 := rv:32
				a0 = mem64[stack + frame.t0_v]

				// F0 = T0 + T1 + K[2r+8], F1 = T0 + 2*T1 + K[2r+9]
				t0 = mem64[stack + frame.rnd]
				t1 := t0
				t1 <<= 3
				t1 += TwofishKey.rk + 32
				a3 = mem32[ks + t1]
				a3:32 += a0:32
				a3:32 += a1:32
				mem64[stack + frame.f0] = a3

				t1 += 4
				a3 = mem32[ks + t1]
				a3:32 += a0:32
				a1:32 <<= 1
				a3:32 += a1:32

				// r_2 = rol32(r_2, 1) ^ F0
				t1:32 := r_2:32
				r_2:32 <<= 1
				t1:32 >>= 31
				r_2:32 |= t1:32
				a0 = mem64[stack + frame.f0]
				r_2:32 ^= a0:32

				// r_3 = ror32(r_3 ^ F1, 1)
				r_3:32 ^= a3:32
				t1:32 := r_3:32
				r_3:32 >>= 1
				t1:32 <<= 31
				r_3:32 |= t1:32

				// Swap (r_0, r_1) <-> (r_2, r_3)
				t1 := r_0
				r_0 := r_2
				r_2 := t1
				t1 := r_1
				r_1 := r_3
				r_3 := t1

				t0 = mem64[stack + frame.rnd]
			end

			// Undo last swap + output whitening (K0..K3)
			a3 = mem64[stack + frame.out_s]

			t0 = mem32[ks + TwofishKey.rk + 0]
			r_2:32 ^= t0:32
			mem32[a3 + 0] = r_2:32

			t0 = mem32[ks + TwofishKey.rk + 4]
			r_3:32 ^= t0:32
			mem32[a3 + 4] = r_3:32

			t0 = mem32[ks + TwofishKey.rk + 8]
			r_0:32 ^= t0:32
			mem32[a3 + 8] = r_0:32

			t0 = mem32[ks + TwofishKey.rk + 12]
			r_1:32 ^= t0:32
			mem32[a3 + 12] = r_1:32

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.out_s] = t0
			mem64[stack + frame.rnd] = t0
			mem64[stack + frame.t0_v] = t0
			mem64[stack + frame.f0] = t0
		end
		ret
	end

end
