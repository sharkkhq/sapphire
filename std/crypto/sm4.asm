// std/crypto/sm4.asm — Layer 1: ISO/IEC 18033-3 / GB/T 32907 SM4 Block Cipher (128-bit key & block)
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

KEY_SIZE   = 16
BLOCK_SIZE = 16

struct Sm4Key, layout=c
	rk: u32[32]
end
assert Sm4Key.SIZE == 128
assert Sm4Key.rk == 0

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *Sm4Key, key16: *const u8)
contract init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function encrypt_block(k: *const Sm4Key, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 592
	stack_net 0
end

// hydro: function decrypt_block(k: *const Sm4Key, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 592
	stack_net 0
end

contract _load_be32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_be32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _bp_gf16_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _bp_gf256_inv
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _tau
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

contract _crypt_dir
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 592
	stack_net 0
end

// ============================================================================
// Read-Only Constants (System Parameters FK & Round Constants CK — no S-box!)
// ============================================================================

region rodata, align=16
_fk:
	dword 0xa3b1bac6, 0x56aa3350, 0x677d9197, 0xb27022dc

_ck:
	dword 0x00070e15, 0x1c232a31, 0x383f464d, 0x545b6269
	dword 0x70777e85, 0x8c939aa1, 0xa8afb6bd, 0xc4cbd2d9
	dword 0xe0e7eef5, 0xfc030a11, 0x181f262d, 0x343b4249
	dword 0x50575e65, 0x6c737a81, 0x888f969d, 0xa4abb2b9
	dword 0xc0c7ced5, 0xdce3eaf1, 0xf8ff060d, 0x141b2229
	dword 0x30373e45, 0x4c535a61, 0x686f767d, 0x848b9299
	dword 0xa0a7aeb5, 0xbcc3cad1, 0xd8dfe6ed, 0xf4fb0209
	dword 0x10171e25, 0x2c333a41, 0x484f565d, 0x646b7279
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

_load_be32:
	do
		let src @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		t0 = mem8[src + 0]
		t0:32 <<= 24
		t1 = mem8[src + 1]
		t1:32 <<= 16
		t0:32 |= t1:32
		t1 = mem8[src + 2]
		t1:32 <<= 8
		t0:32 |= t1:32
		t1 = mem8[src + 3]
		t0:32 |= t1:32
		rv:32 := t0:32
		ret
	end

_store_be32:
	do
		let dst @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0

		t0:32 := val:32
		t0:32 >>= 24
		mem8[dst + 0] = t0
		t0:32 := val:32
		t0:32 >>= 16
		mem8[dst + 1] = t0
		t0:32 := val:32
		t0:32 >>= 8
		mem8[dst + 2] = t0
		mem8[dst + 3] = val
		ret
	end

// ---- Internal: _bp_gf16_mul(a_p: *const u64, b_p: *const u64, out_p: *u64) ----
// Constant-time bitsliced GF(2^4) normal-basis multiply (zero tables, zero locals).
_bp_gf16_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let pa @ abi.s0, pb @ abi.s1, po @ abi.s2, tw1 @ abi.s3, tw0 @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pa := a0
			pb := a1
			po := a2

			// (a_h ^ a_l) * (b_h ^ b_l) * W^2
			a0 = mem64[pa + 24]
			t0 = mem64[pa + 8]
			a0 ^= t0
			a1 = mem64[pa + 16]
			t0 = mem64[pa + 0]
			a1 ^= t0
			a2 = mem64[pb + 24]
			t0 = mem64[pb + 8]
			a2 ^= t0
			a3 = mem64[pb + 16]
			t0 = mem64[pb + 0]
			a3 ^= t0

			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a1 &= a3
			a1 ^= t0

			// mul_W2(a0, a1) = (a1, a0 ^ a1)
			tw1 = a1
			tw0 = a0
			tw0 ^= a1

			// a_h * b_h ^ tw -> out[3..2]
			a0 = mem64[pa + 24]
			a1 = mem64[pa + 16]
			a2 = mem64[pb + 24]
			a3 = mem64[pb + 16]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a0 ^= tw1
			mem64[po + 24] = a0
			a1 &= a3
			a1 ^= t0
			a1 ^= tw0
			mem64[po + 16] = a1

			// a_l * b_l ^ tw -> out[1..0]
			a0 = mem64[pa + 8]
			a1 = mem64[pa + 0]
			a2 = mem64[pb + 8]
			a3 = mem64[pb + 0]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a0 ^= tw1
			mem64[po + 8] = a0
			a1 &= a3
			a1 ^= t0
			a1 ^= tw0
			mem64[po + 0] = a1
		end
		ret
	end

// ---- Internal: _bp_gf256_inv(planes: *u64) ----
// Constant-time bitsliced Boyar-Peralta / Canright GF(((2^2)^2)^2) normal-basis inverter.
// Operates in-place on 8 u64 bit-planes (planes[0..7]); zeros all stack locals before return.
_bp_gf256_inv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let pl_p @ abi.s0, orig_p @ abi.s1, prod_p @ abi.s2, d_p @ abi.s3, sv @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig: u64[8], prod: u64[4], d: u64[4]), align 16
			pl_p := a0
			addr_stack @orig_p, frame.orig
			addr_stack @prod_p, frame.prod
			addr_stack @d_p, frame.d

			// Copy planes[0..7] -> orig[0..7] (al = orig[0..3], ah = orig[4..7])
			a0 = 0
			while a0 <u 64 do
				t0 = mem64[pl_p + a0]
				mem64[orig_p + a0] = t0
				a0 += 8
			end

			// prod = ah * al
			a0 = orig_p
			a0 += 32
			a1 = orig_p
			a2 = prod_p
			invoke _bp_gf16_mul

			// s = ah ^ al; prod ^= s^2 * nu (nu = (0,0,0,1))
			a0 = mem64[orig_p + 32]
			t0 = mem64[orig_p + 0]
			a0 ^= t0
			a1 = mem64[orig_p + 40]
			t0 = mem64[orig_p + 8]
			a1 ^= t0
			a2 = mem64[orig_p + 48]
			t0 = mem64[orig_p + 16]
			a2 ^= t0
			a3 = mem64[orig_p + 56]
			t0 = mem64[orig_p + 24]
			a3 ^= t0

			// prod[0] ^= s0
			t0 = mem64[prod_p + 0]
			t0 ^= a0
			mem64[prod_p + 0] = t0
			// prod[1] ^= s1 ^ s0
			t0 = mem64[prod_p + 8]
			t0 ^= a1
			t0 ^= a0
			mem64[prod_p + 8] = t0
			// prod[2] ^= s3 ^ s1
			t0 = mem64[prod_p + 16]
			t0 ^= a3
			t0 ^= a1
			mem64[prod_p + 16] = t0
			// prod[3] ^= s2 ^ s0
			t0 = mem64[prod_p + 24]
			t0 ^= a2
			t0 ^= a0
			mem64[prod_p + 24] = t0

			// d = gf16_inv(prod)
			a0 = mem64[prod_p + 24]
			a1 = mem64[prod_p + 16]
			a2 = mem64[prod_p + 8]
			a3 = mem64[prod_p + 0]

			// tw1 = p3 ^ p1 -> sv; tw0 = (p2 ^ p0) ^ tw1 -> d[0]
			t0 = a0
			t0 ^= a2
			sv = t0
			t1 = a1
			t1 ^= a3
			t1 ^= sv
			mem64[d_p + 0] = t1

			// (hl1, hl0) = gf4_mul(p3, p2, p1, p0)
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a1 &= a3
			a1 ^= t0

			// d1 = hl0 ^ tw0 -> d[0]; d0 = hl1 ^ tw1 -> sv
			t0 = mem64[d_p + 0]
			a1 ^= t0
			mem64[d_p + 0] = a1
			a0 ^= sv
			sv = a0

			// (d[3], d[2]) = gf4_mul(d1, d0, p1, p0)
			a0 = mem64[d_p + 0]
			a1 = sv
			a2 = mem64[prod_p + 8]
			a3 = mem64[prod_p + 0]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			mem64[d_p + 24] = a0
			a1 &= a3
			a1 ^= t0
			mem64[d_p + 16] = a1

			// (d[1], d[0]) = gf4_mul(d1, d0, p3, p2)
			a0 = mem64[d_p + 0]
			a1 = sv
			a2 = mem64[prod_p + 24]
			a3 = mem64[prod_p + 16]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			mem64[d_p + 8] = a0
			a1 &= a3
			a1 ^= t0
			mem64[d_p + 0] = a1

			// planes[4..7] = d * al
			a0 = d_p
			a1 = orig_p
			a2 = pl_p
			a2 += 32
			invoke _bp_gf16_mul

			// planes[0..3] = d * ah
			a0 = d_p
			a1 = orig_p
			a1 += 32
			a2 = pl_p
			invoke _bp_gf16_mul

			// Zero all stack locals (orig, prod, d)
			t0 = 0
			a0 = 0
			while a0 <u 64 do
				mem64[orig_p + a0] = t0
				a0 += 8
			end
			a0 = 0
			while a0 <u 32 do
				mem64[prod_p + a0] = t0
				mem64[d_p + a0] = t0
				a0 += 8
			end
		end
		ret
	end

// ---- Internal: _tau(w: u32) -> u32 ----
// 100% constant-time bitsliced 4-byte SM4 S-box using Boyar-Peralta GF(2^8) inverter.
_tau:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0
		let w_s @ abi.s0, p_ptr @ abi.s1, q_ptr @ abi.s2, idx @ abi.s3, msk @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p: u64[8], q: u64[8]), align 16
			w_s:32 := a0:32
			addr_stack @p_ptr, frame.p
			addr_stack @q_ptr, frame.q

			// Zero bit-planes p[0..7]
			t0 = 0
			idx = 0
			while idx <u 64 do
				mem64[p_ptr + idx] = t0
				idx += 8
			end

			// Bitslice 4 bytes of w_s (byte 0 = LSB .. byte 3 = MSB) into p[0..7]
			// Push byte 3, 2, 1, 0 so byte 0 ends up in bit 0 and byte 3 in bit 3
			idx = 0
			while idx <u 4 do
				// Extract top byte of w_s (MSB-first: b3, b2, b1, b0)
				a1:32 = w_s:32
				a1:32 >>= 24
				w_s:32 <<= 8

				t0 = mem64[p_ptr + 0]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 0] = t0
				a1 >>= 1

				t0 = mem64[p_ptr + 8]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 8] = t0
				a1 >>= 1

				t0 = mem64[p_ptr + 16]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 16] = t0
				a1 >>= 1

				t0 = mem64[p_ptr + 24]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 24] = t0
				a1 >>= 1

				t0 = mem64[p_ptr + 32]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 32] = t0
				a1 >>= 1

				t0 = mem64[p_ptr + 40]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 40] = t0
				a1 >>= 1

				t0 = mem64[p_ptr + 48]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 48] = t0
				a1 >>= 1

				t0 = mem64[p_ptr + 56]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem64[p_ptr + 56] = t0

				idx += 1
			end

			// Top linear transform U_sm4 ^ 0x0b: p[0..7] -> q[0..7]
			msk = 0xf
			// q[0] = p[0] ^ p[2] ^ p[4] ^ p[7] ^ 0xf
			t0 = mem64[p_ptr + 0]
			t1 = mem64[p_ptr + 16]
			t0 ^= t1
			t1 = mem64[p_ptr + 32]
			t0 ^= t1
			t1 = mem64[p_ptr + 56]
			t0 ^= t1
			t0 ^= msk
			mem64[q_ptr + 0] = t0

			// q[1] = p[3] ^ p[5] ^ p[7] ^ 0xf
			t0 = mem64[p_ptr + 24]
			t1 = mem64[p_ptr + 40]
			t0 ^= t1
			t1 = mem64[p_ptr + 56]
			t0 ^= t1
			t0 ^= msk
			mem64[q_ptr + 8] = t0

			// q[2] = p[1] ^ p[3] ^ p[7]
			t0 = mem64[p_ptr + 8]
			t1 = mem64[p_ptr + 24]
			t0 ^= t1
			t1 = mem64[p_ptr + 56]
			t0 ^= t1
			mem64[q_ptr + 16] = t0

			// q[3] = p[2] ^ p[3] ^ p[4] ^ p[5] ^ 0xf
			t0 = mem64[p_ptr + 16]
			t1 = mem64[p_ptr + 24]
			t0 ^= t1
			t1 = mem64[p_ptr + 32]
			t0 ^= t1
			t1 = mem64[p_ptr + 40]
			t0 ^= t1
			t0 ^= msk
			mem64[q_ptr + 24] = t0

			// q[4] = p[1] ^ p[2] ^ p[6]
			t0 = mem64[p_ptr + 8]
			t1 = mem64[p_ptr + 16]
			t0 ^= t1
			t1 = mem64[p_ptr + 48]
			t0 ^= t1
			mem64[q_ptr + 32] = t0

			// q[5] = p[2] ^ p[6]
			t0 = mem64[p_ptr + 16]
			t1 = mem64[p_ptr + 48]
			t0 ^= t1
			mem64[q_ptr + 40] = t0

			// q[6] = p[0] ^ p[2] ^ p[3] ^ p[4] ^ p[6] ^ p[7]
			t0 = mem64[p_ptr + 0]
			t1 = mem64[p_ptr + 16]
			t0 ^= t1
			t1 = mem64[p_ptr + 24]
			t0 ^= t1
			t1 = mem64[p_ptr + 32]
			t0 ^= t1
			t1 = mem64[p_ptr + 48]
			t0 ^= t1
			t1 = mem64[p_ptr + 56]
			t0 ^= t1
			mem64[q_ptr + 48] = t0

			// q[7] = p[0] ^ p[1] ^ p[3] ^ p[5]
			t0 = mem64[p_ptr + 0]
			t1 = mem64[p_ptr + 8]
			t0 ^= t1
			t1 = mem64[p_ptr + 24]
			t0 ^= t1
			t1 = mem64[p_ptr + 40]
			t0 ^= t1
			mem64[q_ptr + 56] = t0

			// GF(2^8) normal-basis inversion in-place on q[0..7]
			a0 = q_ptr
			invoke _bp_gf256_inv

			// Bottom linear transform B_sm4 ^ 0xd3: q[0..7] -> p[0..7]
			// p[0] = q[3] ^ q[4] ^ q[7] ^ 0xf
			t0 = mem64[q_ptr + 24]
			t1 = mem64[q_ptr + 32]
			t0 ^= t1
			t1 = mem64[q_ptr + 56]
			t0 ^= t1
			t0 ^= msk
			mem64[p_ptr + 0] = t0

			// p[1] = q[0] ^ q[1] ^ q[2] ^ q[3] ^ q[4] ^ q[5] ^ q[7] ^ 0xf
			t0 = mem64[q_ptr + 0]
			t1 = mem64[q_ptr + 8]
			t0 ^= t1
			t1 = mem64[q_ptr + 16]
			t0 ^= t1
			t1 = mem64[q_ptr + 24]
			t0 ^= t1
			t1 = mem64[q_ptr + 32]
			t0 ^= t1
			t1 = mem64[q_ptr + 40]
			t0 ^= t1
			t1 = mem64[q_ptr + 56]
			t0 ^= t1
			t0 ^= msk
			mem64[p_ptr + 8] = t0

			// p[2] = q[0] ^ q[1] ^ q[3] ^ q[5]
			t0 = mem64[q_ptr + 0]
			t1 = mem64[q_ptr + 8]
			t0 ^= t1
			t1 = mem64[q_ptr + 24]
			t0 ^= t1
			t1 = mem64[q_ptr + 40]
			t0 ^= t1
			mem64[p_ptr + 16] = t0

			// p[3] = q[2]
			t0 = mem64[q_ptr + 16]
			mem64[p_ptr + 24] = t0

			// p[4] = q[3] ^ q[4] ^ q[5] ^ q[7] ^ 0xf
			t0 = mem64[q_ptr + 24]
			t1 = mem64[q_ptr + 32]
			t0 ^= t1
			t1 = mem64[q_ptr + 40]
			t0 ^= t1
			t1 = mem64[q_ptr + 56]
			t0 ^= t1
			t0 ^= msk
			mem64[p_ptr + 32] = t0

			// p[5] = q[0] ^ q[1] ^ q[3] ^ q[7]
			t0 = mem64[q_ptr + 0]
			t1 = mem64[q_ptr + 8]
			t0 ^= t1
			t1 = mem64[q_ptr + 24]
			t0 ^= t1
			t1 = mem64[q_ptr + 56]
			t0 ^= t1
			mem64[p_ptr + 40] = t0

			// p[6] = q[0] ^ q[1] ^ q[2] ^ q[3] ^ q[4] ^ q[5] ^ q[6] ^ 0xf
			t0 = mem64[q_ptr + 0]
			t1 = mem64[q_ptr + 8]
			t0 ^= t1
			t1 = mem64[q_ptr + 16]
			t0 ^= t1
			t1 = mem64[q_ptr + 24]
			t0 ^= t1
			t1 = mem64[q_ptr + 32]
			t0 ^= t1
			t1 = mem64[q_ptr + 40]
			t0 ^= t1
			t1 = mem64[q_ptr + 48]
			t0 ^= t1
			t0 ^= msk
			mem64[p_ptr + 48] = t0

			// p[7] = q[1] ^ 0xf
			t0 = mem64[q_ptr + 8]
			t0 ^= msk
			mem64[p_ptr + 56] = t0

			// Un-bitslice 4 bytes from p[0..7] (bit 0 = byte 0 .. bit 3 = byte 3) -> w_s
			w_s = 0
			idx = 0
			while idx <u 4 do
				a1 = 0

				t0 = mem64[p_ptr + 56]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 56] = t0

				t0 = mem64[p_ptr + 48]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 48] = t0

				t0 = mem64[p_ptr + 40]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 40] = t0

				t0 = mem64[p_ptr + 32]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 32] = t0

				t0 = mem64[p_ptr + 24]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 24] = t0

				t0 = mem64[p_ptr + 16]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 16] = t0

				t0 = mem64[p_ptr + 8]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 8] = t0

				t0 = mem64[p_ptr + 0]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem64[p_ptr + 0] = t0

				// Place byte idx into w_s (byte 0 = LSB, byte 3 = MSB)
				// Rotate w_s right by 8 and insert a1 at MSB (bits 24..31)
				w_s:32 >>= 8
				a1:32 <<= 24
				w_s:32 |= a1:32

				idx += 1
			end

			// Zero all stack locals (p, q)
			t0 = 0
			idx = 0
			while idx <u 64 do
				mem64[p_ptr + idx] = t0
				mem64[q_ptr + idx] = t0
				idx += 8
			end

			rv:32 := w_s:32
		end
		ret
	end

init:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1
		let rk_p @ abi.s0, sbox @ abi.s1, ckp @ abi.s2, idx @ abi.s3, nw @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(k0: u32, k1: u32, k2: u32, k3: u32), align 16
			rk_p = in_k
			sbox = in_key
			addr @ckp, _fk

			a0 = sbox
			invoke _load_be32
			t1 = mem32[ckp + 0]
			rv:32 ~= t1:32
			mem32[stack + frame.k0] = rv:32

			a0 = sbox
			a0 += 4
			invoke _load_be32
			t1 = mem32[ckp + 4]
			rv:32 ~= t1:32
			mem32[stack + frame.k1] = rv:32

			a0 = sbox
			a0 += 8
			invoke _load_be32
			t1 = mem32[ckp + 8]
			rv:32 ~= t1:32
			mem32[stack + frame.k2] = rv:32

			a0 = sbox
			a0 += 12
			invoke _load_be32
			t1 = mem32[ckp + 12]
			rv:32 ~= t1:32
			mem32[stack + frame.k3] = rv:32

			addr @ckp, _ck
			idx = 0
			while idx <u 32 do
				t0 = mem32[stack + frame.k1]
				t1 = mem32[stack + frame.k2]
				t0:32 ~= t1:32
				t1 = mem32[stack + frame.k3]
				t0:32 ~= t1:32
				t1 = mem32[ckp + idx * 4]
				t0:32 ~= t1:32

				a0:32 := t0:32
				invoke _tau
				nw:32 := rv:32

				// L'(B) = B ^ rotl32(B, 13) ^ rotl32(B, 23)
				t0:32 := nw:32
				t1:32 := nw:32
				t0:32 <<= 13
				t1:32 >>= 19
				t0:32 |= t1:32

				t1:32 := nw:32
				t1:32 <<= 23
				nw:32 ~= t0:32
				nw:32 ~= t1:32

				t0:32 := rv:32
				t0:32 >>= 9
				nw:32 ~= t0:32

				t0 = mem32[stack + frame.k0]
				nw:32 ~= t0:32

				mem32[rk_p + idx * 4] = nw:32

				t0 = mem32[stack + frame.k1]
				mem32[stack + frame.k0] = t0:32
				t0 = mem32[stack + frame.k2]
				mem32[stack + frame.k1] = t0:32
				t0 = mem32[stack + frame.k3]
				mem32[stack + frame.k2] = t0:32
				mem32[stack + frame.k3] = nw:32

				idx += 1
			end

			// Zero all stack locals (k0..k3)
			t0 = 0
			mem32[stack + frame.k0] = t0:32
			mem32[stack + frame.k1] = t0:32
			mem32[stack + frame.k2] = t0:32
			mem32[stack + frame.k3] = t0:32
		end
		ret
	end

_crypt_dir:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2, in_dir @ abi.arg3
		let rk_p @ abi.s0, sbox @ abi.s1, idx @ abi.s2, nw @ abi.s3, bb @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(w0: u32, w1: u32, w2: u32, w3: u32, out_p: u64, dir: u64), align 16
			rk_p = in_k
			sbox = in_src
			mem64[stack + frame.out_p] = in_dst
			mem64[stack + frame.dir] = in_dir

			// Inline big-endian 32-bit loads of w0..w3
			t0 = mem8[sbox + 0]
			t0:32 <<= 24
			t1 = mem8[sbox + 1]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[sbox + 2]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[sbox + 3]
			t0:32 |= t1:32
			mem32[stack + frame.w0] = t0:32

			t0 = mem8[sbox + 4]
			t0:32 <<= 24
			t1 = mem8[sbox + 5]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[sbox + 6]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[sbox + 7]
			t0:32 |= t1:32
			mem32[stack + frame.w1] = t0:32

			t0 = mem8[sbox + 8]
			t0:32 <<= 24
			t1 = mem8[sbox + 9]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[sbox + 10]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[sbox + 11]
			t0:32 |= t1:32
			mem32[stack + frame.w2] = t0:32

			t0 = mem8[sbox + 12]
			t0:32 <<= 24
			t1 = mem8[sbox + 13]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[sbox + 14]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[sbox + 15]
			t0:32 |= t1:32
			mem32[stack + frame.w3] = t0:32

			idx = 0
			while idx <u 32 do
				t0 = mem32[stack + frame.w1]
				t1 = mem32[stack + frame.w2]
				t0:32 ~= t1:32
				t1 = mem32[stack + frame.w3]
				t0:32 ~= t1:32

				t1 = mem64[stack + frame.dir]
				if t1 ~= 0 then
					t1 = 31
					t1 -= idx
				else
					t1 = idx
				end
				t1 = mem32[rk_p + t1 * 4]
				t0:32 ~= t1:32

				a0:32 := t0:32
				invoke _tau
				bb:32 := rv:32
				nw:32 := bb:32

				// L(B) = B ^ rotl32(B, 2) ^ rotl32(B, 10) ^ rotl32(B, 18) ^ rotl32(B, 24)
				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 2
				t1:32 >>= 30
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 10
				t1:32 >>= 22
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 18
				t1:32 >>= 14
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 24
				t1:32 >>= 8
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0 = mem32[stack + frame.w0]
				nw:32 ~= t0:32

				t0 = mem32[stack + frame.w1]
				mem32[stack + frame.w0] = t0:32
				t0 = mem32[stack + frame.w2]
				mem32[stack + frame.w1] = t0:32
				t0 = mem32[stack + frame.w3]
				mem32[stack + frame.w2] = t0:32
				mem32[stack + frame.w3] = nw:32

				idx += 1
			end

			sbox = mem64[stack + frame.out_p]

			a0 = sbox
			a1 = mem32[stack + frame.w3]
			invoke _store_be32

			a0 = sbox
			a0 += 4
			a1 = mem32[stack + frame.w2]
			invoke _store_be32

			a0 = sbox
			a0 += 8
			a1 = mem32[stack + frame.w1]
			invoke _store_be32

			a0 = sbox
			a0 += 12
			a1 = mem32[stack + frame.w0]
			invoke _store_be32

			// Zero all stack locals (w0..w3, out_p, dir)
			t0 = 0
			mem32[stack + frame.w0] = t0:32
			mem32[stack + frame.w1] = t0:32
			mem32[stack + frame.w2] = t0:32
			mem32[stack + frame.w3] = t0:32
			mem64[stack + frame.out_p] = t0
			mem64[stack + frame.dir] = t0
		end
		ret
	end

encrypt_block:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke _crypt_dir
	end

decrypt_block:
	do
		let a3 @ abi.arg3
		a3 = 1
		tail_invoke _crypt_dir
	end
end
