// std/crypto/secp256k1.asm — Layer 1: Dual-Arch Constant-Time secp256k1 ECDH, ECDSA & BIP-340 Schnorr
// Dependencies: Layer 1 only (sha256.asm, ct.asm).
// Zero OS dependencies, zero syscalls, zero heap, zero globals. Emits 0 bytes on import.
// Field & scalar arithmetic: unified 4x64-bit CIOS Montgomery engine (mod p and mod n).
// Point arithmetic: Renes-Costello-Batina (2015) complete projective formulas for a = 0, b = 7.
// Constant-time Montgomery ladder scalar multiplication with stack secret scrubbing.

module_version 1, 0, 0

import "std/crypto/sha256.asm" as s256
import "std/crypto/ct.asm" as ct

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================
SECP_SCALAR_SIZE = 32
SECP_PUBKEY_UNCOMP_SIZE = 65
SECP_PUBKEY_COMP_SIZE = 33
SECP_XONLY_SIZE = 32
SECP_SHARED_SIZE = 32
SECP_SIG_SIZE = 64

// Montgomery inverse constants: (-M^{-1}) mod 2^64
SECP_P_M0INV = 0xd838091dd2253531
SECP_N_M0INV = 0x4b0dff665588b13f

// 256-bit unsigned integer (4 x 64-bit little-endian limbs)
struct U256, layout=c
	v: u64[4]
end
assert U256.SIZE == 32
assert U256.v == 0

// Projective point (X : Y : Z) in Montgomery domain mod p (infinity = (0 : R : 0))
struct SecpPoint, layout=c
	x: U256
	y: U256
	z: U256
end
assert SecpPoint.SIZE == 96
assert SecpPoint.x == 0
assert SecpPoint.y == 32
assert SecpPoint.z == 64

// BIP-340 Schnorr signing parameter record (40 bytes, C layout)
struct SchnorrSignParams, layout=c
	sig64: u64
	msg: u64
	msg_len: u64
	priv32: u64
	aux32: u64
end
assert SchnorrSignParams.SIZE == 40
assert SchnorrSignParams.sig64 == 0
assert SchnorrSignParams.msg == 8
assert SchnorrSignParams.msg_len == 16
assert SchnorrSignParams.priv32 == 24
assert SchnorrSignParams.aux32 == 32

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public secp256k1 ECDH, ECDSA & BIP-340 Schnorr API ----

// hydro: function pubkey(pub65: *u8, priv32: *const u8): bool
contract pubkey
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end

// hydro: function pubkey_compressed(pub33: *u8, priv32: *const u8): bool
contract pubkey_compressed
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end

// hydro: function shared_secret(shared32: *u8, priv32: *const u8, peer_pub: *const u8, peer_len: usize): bool
contract shared_secret
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end

// hydro: function sign_k(sig64: *u8, hash32: *const u8, priv32: *const u8, k32: *const u8): bool
contract sign_k
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1760
	stack_net 0
end

// hydro: function verify(pub: *const u8, pub_len: usize, hash32: *const u8, sig64: *const u8): bool
contract verify
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1920
	stack_net 0
end

// hydro: function schnorr_pubkey(xonly32: *u8, priv32: *const u8): bool
contract schnorr_pubkey
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end

// hydro: function schnorr_sign(p: *const SchnorrSignParams): bool
contract schnorr_sign
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2240
	stack_net 0
end

// hydro: function schnorr_verify(xonly32: *const u8, msg: *const u8, msg_len: usize, sig64: *const u8): bool
contract schnorr_verify
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2240
	stack_net 0
end

// ---- Internal 256-bit, Montgomery & Point Arithmetic Contracts ----

contract _u256_zero
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

contract _u256_copy
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

contract _u256_from_be
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

contract _u256_to_be
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

contract _u256_is_zero
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u256_cmp_lt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u256_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u256_reduce_once
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _u256_mod_add
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _u256_mod_sub
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _u256_mod_neg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _u256_mont_mul
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _u256_mont_pow
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _u256_cswap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _point_cswap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _point_set_inf
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _point_load_gen
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

contract _point_add
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract _point_double
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract _point_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract _point_to_affine
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract _lift_x
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract _point_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

contract _tagged_hash_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// ============================================================================
// Read-Only Constants (region rodata)
// ============================================================================

region rodata, align=8

// Prime modulus p = 2^256 - 2^32 - 977
// Montgomery context layout at _secp_p / _secp_n (104 contiguous bytes):
//   +0..+31:   mod (4 x u64)
//   +32..+63:  mont_one (R mod M, 4 x u64)
//   +64..+71:  m0inv (-M[0]^-1 mod 2^64)
//   +72..+103: r2 (R^2 mod M, 4 x u64)
// Kept unlabeled internally so dead-code pruning treats each block atomically.
_secp_p:
	qword 0xfffffffefffffc2f, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
	qword 0x00000001000003d1, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
	qword SECP_P_M0INV
	qword 0x000007a2000e90a1, 0x0000000000000001, 0x0000000000000000, 0x0000000000000000
	assert $ - _secp_p == 104
	_secp_p_r = _secp_p + 32
	_secp_p_r2 = _secp_p + 72
_secp_p_m2:
	qword 0xfffffffefffffc2d, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
_secp_p_sqrt:
	qword 0xffffffffbfffff0c, 0xffffffffffffffff, 0xffffffffffffffff, 0x3fffffffffffffff
_secp_b_mont:
	qword 0x0000000700001ab7, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
_secp_b3_mont:
	qword 0x0000001500005025, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
_secp_gx_mont:
	qword 0xd7362e5a487e2097, 0x231e295329bc66db, 0x979f48c033fd129c, 0x9981e643e9089f48
_secp_gy_mont:
	qword 0xb15ea6d2d3dbabe2, 0x8dfc5d5d1f1dc64d, 0x70b6b59aac19c136, 0xcf3f851fd4a582d6

	// Group order n (104 contiguous bytes)
_secp_n:
	qword 0xbfd25e8cd0364141, 0xbaaedce6af48a03b, 0xfffffffffffffffe, 0xffffffffffffffff
	qword 0x402da1732fc9bebf, 0x4551231950b75fc4, 0x0000000000000001, 0x0000000000000000
	qword SECP_N_M0INV
	qword 0x896cf21467d7d140, 0x741496c20e7cf878, 0xe697f5e45bcd07c6, 0x9d671cd581c69bc5
	assert $ - _secp_n == 104
	_secp_n_r = _secp_n + 32
	_secp_n_r2 = _secp_n + 72
_secp_n_m2:
	qword 0xbfd25e8cd036413f, 0xbaaedce6af48a03b, 0xfffffffffffffffe, 0xffffffffffffffff

_secp_one:
	qword 0x0000000000000001, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000

	// BIP-340 precomputed SHA-256 tag hashes
_bip340_tag_aux:
	byte 0xf1, 0xef, 0x4e, 0x5e, 0xc0, 0x63, 0xca, 0xda, 0x6d, 0x94, 0xca, 0xfa, 0x9d, 0x98, 0x7e, 0xa0
	byte 0x69, 0x26, 0x58, 0x39, 0xec, 0xc1, 0x1f, 0x97, 0x2d, 0x77, 0xa5, 0x2e, 0xd8, 0xc1, 0xcc, 0x90
_bip340_tag_nonce:
	byte 0x07, 0x49, 0x77, 0x34, 0xa7, 0x9b, 0xcb, 0x35, 0x5b, 0x9b, 0x8c, 0x7d, 0x03, 0x4f, 0x12, 0x1c
	byte 0xf4, 0x34, 0xd7, 0x3e, 0xf7, 0x2d, 0xda, 0x19, 0x87, 0x00, 0x61, 0xfb, 0x52, 0xbf, 0xeb, 0x2f
_bip340_tag_challenge:
	byte 0x7b, 0xb5, 0x2d, 0x7a, 0x9f, 0xef, 0x58, 0x32, 0x3e, 0xb1, 0xbf, 0x7a, 0x40, 0x7d, 0xb3, 0x82
	byte 0xd2, 0xf3, 0xf2, 0xd8, 0x1b, 0xb1, 0x22, 0x4f, 0x49, 0xfe, 0x51, 0x8f, 0x6d, 0x48, 0xd3, 0x7c

end

// ============================================================================
// Implementation (region text)
// ============================================================================

region text, align=16

// ---- _u256_zero(out: *U256) ----
align 4
_u256_zero:
	do
		let out @ abi.arg0, z @ abi.t0
		z = 0
		mem64[out + 0] = z
		mem64[out + 8] = z
		mem64[out + 16] = z
		mem64[out + 24] = z
		ret
	end

// ---- _u256_copy(out: *U256, a: *const U256) ----
align 4
_u256_copy:
	do
		let out @ abi.arg0, pa @ abi.arg1, val @ abi.t0
		val = mem64[pa + 0]
		mem64[out + 0] = val
		val = mem64[pa + 8]
		mem64[out + 8] = val
		val = mem64[pa + 16]
		mem64[out + 16] = val
		val = mem64[pa + 24]
		mem64[out + 24] = val
		ret
	end

// ---- _u256_from_be(out: *U256, in32: *const u8) ----
align 4
_u256_from_be:
	do
		let out @ abi.arg0, in32 @ abi.arg1
		let wa @ abi.t0, wb @ abi.t1

		wa = mem64[in32 + 0]
		wb = mem64[in32 + 8]
		if_arch aarch64
			rev @wa, @wa
			rev @wb, @wb
		elseif_arch x86
			bswap @wa
			bswap @wb
		end
		mem64[out + 24] = wa
		mem64[out + 16] = wb

		wa = mem64[in32 + 16]
		wb = mem64[in32 + 24]
		if_arch aarch64
			rev @wa, @wa
			rev @wb, @wb
		elseif_arch x86
			bswap @wa
			bswap @wb
		end
		mem64[out + 8] = wa
		mem64[out + 0] = wb
		ret
	end

// ---- _u256_to_be(out32: *u8, a: *const U256) ----
align 4
_u256_to_be:
	do
		let out32 @ abi.arg0, pa @ abi.arg1
		let wa @ abi.t0, wb @ abi.t1

		wa = mem64[pa + 24]
		wb = mem64[pa + 16]
		if_arch aarch64
			rev @wa, @wa
			rev @wb, @wb
		elseif_arch x86
			bswap @wa
			bswap @wb
		end
		mem64[out32 + 0] = wa
		mem64[out32 + 8] = wb

		wa = mem64[pa + 8]
		wb = mem64[pa + 0]
		if_arch aarch64
			rev @wa, @wa
			rev @wb, @wb
		elseif_arch x86
			bswap @wa
			bswap @wb
		end
		mem64[out32 + 16] = wa
		mem64[out32 + 24] = wb
		ret
	end

// ---- _u256_is_zero(a: *const U256): bool ----
align 4
_u256_is_zero:
	do
		let pa @ abi.arg0, rv @ abi.ret0
		let acc @ abi.t0, val @ abi.t1
		acc = mem64[pa + 0]
		val = mem64[pa + 8]
		acc |= val
		val = mem64[pa + 16]
		acc |= val
		val = mem64[pa + 24]
		acc |= val
		val = acc
		val = -val
		acc |= val
		acc >>= 63
		acc ~= 1
		rv = acc
		ret
	end

// ---- _u256_cmp_lt(a: *const U256, b: *const U256): bool ----
align 4
_u256_cmp_lt:
	do
		let pa @ abi.arg0, pb @ abi.arg1, rv @ abi.ret0
		let la0 @ abi.arg2, la1 @ abi.arg3
		let lb0 @ abi.t0, lb1 @ abi.t1

		la0 = mem64[pa + 0]
		la1 = mem64[pa + 8]
		lb0 = mem64[pb + 0]
		lb1 = mem64[pb + 8]
		if_arch aarch64
			subs @la0, @la0, @lb0
			sbcs @la1, @la1, @lb1
		elseif_arch x86
			sub @la0, @lb0
			sbb @la1, @lb1
		end
		la0 = mem64[pa + 16]
		la1 = mem64[pa + 24]
		lb0 = mem64[pb + 16]
		lb1 = mem64[pb + 24]
		if_arch aarch64
			sbcs @la0, @la0, @lb0
			sbcs @la1, @la1, @lb1
			sbc @lb0, xzr, xzr
		elseif_arch x86
			sbb @la0, @lb0
			sbb @la1, @lb1
			sbb @lb0, @lb0
		end
		lb0 &= 1
		rv = lb0
		ret
	end

// ---- _u256_eq(a: *const U256, b: *const U256): bool ----
align 4
_u256_eq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, rv @ abi.ret0
		let acc @ abi.arg2, va @ abi.t0, vb @ abi.t1

		acc = mem64[pa + 0]
		vb = mem64[pb + 0]
		acc ~= vb

		va = mem64[pa + 8]
		vb = mem64[pb + 8]
		va ~= vb
		acc |= va

		va = mem64[pa + 16]
		vb = mem64[pb + 16]
		va ~= vb
		acc |= va

		va = mem64[pa + 24]
		vb = mem64[pb + 24]
		va ~= vb
		acc |= va

		va = acc
		va = -va
		acc |= va
		acc >>= 63
		acc ~= 1
		rv = acc
		ret
	end

// ---- _u256_reduce_once(out: *U256, a: *const U256, mod_ptr: *const U256) ----
align 4
_u256_reduce_once:
	do
		let out @ abi.arg0, pa @ abi.arg1, pm @ abi.arg2
		let df0 @ abi.arg3, df1 @ abi.arg1, df2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, mask @ abi.t1
		let a0 @ abi.s0, a1 @ abi.s1, a2 @ abi.s2, a3 @ abi.s3, df3 @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			a0 = mem64[pa + 0]
			a1 = mem64[pa + 8]
			a2 = mem64[pa + 16]
			a3 = mem64[pa + 24]

			df0 = a0
			df1 = a1
			df3 = a3

			t0 = mem64[pm + 0]
			t1 = mem64[pm + 8]
			if_arch aarch64
				subs @df0, @df0, @t0
				sbcs @df1, @df1, @t1
			elseif_arch x86
				sub @df0, @t0
				sbb @df1, @t1
			end
			t0 = mem64[pm + 16]
			t1 = mem64[pm + 24]
			df2 = a2
			if_arch aarch64
				sbcs @df2, @df2, @t0
				sbcs @df3, @df3, @t1
				sbc @mask, xzr, xzr
			elseif_arch x86
				sbb @df2, @t0
				sbb @df3, @t1
				sbb @mask, @mask
			end

			t0 = a0
			t0 ~= df0
			t0 &= mask
			df0 ~= t0
			mem64[out + 0] = df0

			t0 = a1
			t0 ~= df1
			t0 &= mask
			df1 ~= t0
			mem64[out + 8] = df1

			t0 = a2
			t0 ~= df2
			t0 &= mask
			df2 ~= t0
			mem64[out + 16] = df2

			t0 = a3
			t0 ~= df3
			t0 &= mask
			df3 ~= t0
			mem64[out + 24] = df3
		end
		ret
	end

// ---- _u256_mod_add(out: *U256, a: *const U256, b: *const U256, mod_ptr: *const U256) ----
align 4
_u256_mod_add:
	do
		let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
		let df0 @ abi.arg1, df1 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let sm0 @ abi.s0, sm1 @ abi.s1, sm2 @ abi.s2, sm3 @ abi.s3, sm4 @ abi.s4, mask @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d2_s: u64, d3_s: u64), align 16
			sm0 = mem64[pa + 0]
			sm1 = mem64[pa + 8]
			sm2 = mem64[pa + 16]
			sm3 = mem64[pa + 24]

			t0 = mem64[pb + 0]
			t1 = mem64[pb + 8]
			if_arch aarch64
				adds @sm0, @sm0, @t0
				adcs @sm1, @sm1, @t1
			elseif_arch x86
				add @sm0, @t0
				adc @sm1, @t1
			end
			t0 = mem64[pb + 16]
			t1 = mem64[pb + 24]
			if_arch aarch64
				adcs @sm2, @sm2, @t0
				adcs @sm3, @sm3, @t1
				adc @sm4, xzr, xzr
			elseif_arch x86
				adc @sm2, @t0
				adc @sm3, @t1
				mov @sm4, 0
				adc @sm4, 0
			end

			df0 = sm0
			df1 = sm1
			t0 = mem64[pm + 0]
			t1 = mem64[pm + 8]
			if_arch aarch64
				subs @df0, @df0, @t0
				sbcs @df1, @df1, @t1
			elseif_arch x86
				sub @df0, @t0
				sbb @df1, @t1
			end
			t0 = sm2
			t1 = mem64[pm + 16]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.d2_s] = t0

			t0 = sm3
			t1 = mem64[pm + 24]
			if_arch aarch64
				sbcs @t0, @t0, @t1
				sbcs @sm4, @sm4, xzr
				sbc @mask, xzr, xzr
			elseif_arch x86
				sbb @t0, @t1
				sbb @sm4, 0
				sbb @mask, @mask
			end
			mem64[stack + frame.d3_s] = t0

			t0 = sm0
			t0 ~= df0
			t0 &= mask
			df0 ~= t0
			mem64[out + 0] = df0

			t0 = sm1
			t0 ~= df1
			t0 &= mask
			df1 ~= t0
			mem64[out + 8] = df1

			t1 = mem64[stack + frame.d2_s]
			t0 = sm2
			t0 ~= t1
			t0 &= mask
			t1 ~= t0
			mem64[out + 16] = t1

			t1 = mem64[stack + frame.d3_s]
			t0 = sm3
			t0 ~= t1
			t0 &= mask
			t1 ~= t0
			mem64[out + 24] = t1
		end
		ret
	end

// ---- _u256_mod_sub(out: *U256, a: *const U256, b: *const U256, mod_ptr: *const U256) ----
align 4
_u256_mod_sub:
	do
		let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
		let m0 @ abi.arg1, m1 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let df0 @ abi.s0, df1 @ abi.s1, df2 @ abi.s2, df3 @ abi.s3, mask @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			df0 = mem64[pa + 0]
			df1 = mem64[pa + 8]
			df2 = mem64[pa + 16]
			df3 = mem64[pa + 24]

			t0 = mem64[pb + 0]
			t1 = mem64[pb + 8]
			if_arch aarch64
				subs @df0, @df0, @t0
				sbcs @df1, @df1, @t1
			elseif_arch x86
				sub @df0, @t0
				sbb @df1, @t1
			end
			t0 = mem64[pb + 16]
			t1 = mem64[pb + 24]
			if_arch aarch64
				sbcs @df2, @df2, @t0
				sbcs @df3, @df3, @t1
				sbc @mask, xzr, xzr
			elseif_arch x86
				sbb @df2, @t0
				sbb @df3, @t1
				sbb @mask, @mask
			end

			m0 = mem64[pm + 0]
			m0 &= mask
			m1 = mem64[pm + 8]
			m1 &= mask
			t0 = mem64[pm + 16]
			t0 &= mask
			t1 = mem64[pm + 24]
			t1 &= mask

			if_arch aarch64
				adds @df0, @df0, @m0
				adcs @df1, @df1, @m1
				adcs @df2, @df2, @t0
				adc @df3, @df3, @t1
			elseif_arch x86
				add @df0, @m0
				adc @df1, @m1
				adc @df2, @t0
				adc @df3, @t1
			end

			mem64[out + 0] = df0
			mem64[out + 8] = df1
			mem64[out + 16] = df2
			mem64[out + 24] = df3
		end
		ret
	end

// ---- _u256_mod_neg(out: *U256, a: *const U256, mod_ptr: *const U256) ----
// Constant-time (-a) mod M = (0 - a) mod M. In-place safe.
align 4
_u256_mod_neg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, pa_s @ abi.s1, pm_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(z_loc: U256), align 16
			out_s = a0
			pa_s = a1
			pm_s = a2
			addr_stack @a0, frame.z_loc
			invoke _u256_zero
			a0 = out_s
			addr_stack @a1, frame.z_loc
			a2 = pa_s
			a3 = pm_s
			invoke _u256_mod_sub
		end
		ret
	end

// ---- _u256_mont_mul(out: *U256, a: *const U256, b: *const U256, mod_ctx: *const u64) ----
align 4
_u256_mont_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ai @ abi.arg0, lo @ abi.arg1, hi @ abi.arg2, j_off @ abi.arg3
		let vx @ abi.t0, tj @ abi.t1
		let a_s @ abi.s0, b_s @ abi.s1, m_s @ abi.s2, carry @ abi.s3, t_ptr @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(t_loc: u64[5], out_s: u64, t5_s: u64, d_loc: u64[4], m0_loc: u64, i_off: u64), align 16
			mem64[stack + frame.out_s] = a0
			a_s = a1
			b_s = a2
			m_s = a3
			vx = mem64[a3 + 64]
			mem64[stack + frame.m0_loc] = vx

			vx = 0
			mem64[stack + frame.t_loc + 0] = vx
			mem64[stack + frame.t_loc + 8] = vx
			mem64[stack + frame.t_loc + 16] = vx
			mem64[stack + frame.t_loc + 24] = vx
			mem64[stack + frame.t_loc + 32] = vx

			addr_stack @t_ptr, frame.t_loc
			mem64[stack + frame.i_off] = vx
			while vx <u 32 do
				ai = mem64[a_s + vx]
				carry = 0
				j_off = 0
				while j_off <u 32 do
					vx = mem64[b_s + j_off]
					tj = mem64[t_ptr + j_off]
					if_arch aarch64
						mul @lo, @ai, @vx
						umulh @hi, @ai, @vx
						adds @lo, @lo, @tj
						adc @hi, @hi, xzr
						adds @lo, @lo, @carry
						adc @carry, @hi, xzr
					elseif_arch x86
						mov rax, @ai
						mul @vx
						add rax, @tj
						adc rdx, 0
						add rax, @carry
						adc rdx, 0
						mov @carry, rdx
						mov @lo, rax
					end
					mem64[t_ptr + j_off] = lo
					j_off += 8
				end

				vx = mem64[stack + frame.t_loc + 32]
				if_arch aarch64
					adds @vx, @vx, @carry
					adc @lo, xzr, xzr
				elseif_arch x86
					add @vx, @carry
					mov @lo, 0
					adc @lo, 0
				end
				mem64[stack + frame.t_loc + 32] = vx
				mem64[stack + frame.t5_s] = lo

				ai = mem64[stack + frame.t_loc + 0]
				vx = mem64[stack + frame.m0_loc]
				ai *= vx

				vx = mem64[m_s + 0]
				tj = mem64[stack + frame.t_loc + 0]
				if_arch aarch64
					mul @lo, @ai, @vx
					umulh @hi, @ai, @vx
					adds @lo, @lo, @tj
					adc @carry, @hi, xzr
				elseif_arch x86
					mov rax, @ai
					mul @vx
					add rax, @tj
					adc rdx, 0
					mov @carry, rdx
				end

				j_off = 8
				while j_off <u 32 do
					vx = mem64[m_s + j_off]
					tj = mem64[t_ptr + j_off]
					if_arch aarch64
						mul @lo, @ai, @vx
						umulh @hi, @ai, @vx
						adds @lo, @lo, @tj
						adc @hi, @hi, xzr
						adds @lo, @lo, @carry
						adc @carry, @hi, xzr
					elseif_arch x86
						mov rax, @ai
						mul @vx
						add rax, @tj
						adc rdx, 0
						add rax, @carry
						adc rdx, 0
						mov @carry, rdx
						mov @lo, rax
					end
					hi = j_off
					hi -= 8
					mem64[t_ptr + hi] = lo
					j_off += 8
				end

				vx = mem64[stack + frame.t_loc + 32]
				if_arch aarch64
					adds @vx, @vx, @carry
					adc @lo, xzr, xzr
				elseif_arch x86
					add @vx, @carry
					mov @lo, 0
					adc @lo, 0
				end
				mem64[stack + frame.t_loc + 24] = vx
				tj = mem64[stack + frame.t5_s]
				tj += lo
				mem64[stack + frame.t_loc + 32] = tj

				vx = mem64[stack + frame.i_off]
				vx += 8
				mem64[stack + frame.i_off] = vx
			end

			lo = mem64[stack + frame.t_loc + 0]
			hi = mem64[stack + frame.t_loc + 8]
			vx = mem64[m_s + 0]
			tj = mem64[m_s + 8]
			if_arch aarch64
				subs @lo, @lo, @vx
				sbcs @hi, @hi, @tj
			elseif_arch x86
				sub @lo, @vx
				sbb @hi, @tj
			end
			mem64[stack + frame.d_loc + 0] = lo
			mem64[stack + frame.d_loc + 8] = hi

			lo = mem64[stack + frame.t_loc + 16]
			hi = mem64[stack + frame.t_loc + 24]
			vx = mem64[m_s + 16]
			tj = mem64[m_s + 24]
			if_arch aarch64
				sbcs @lo, @lo, @vx
				sbcs @hi, @hi, @tj
			elseif_arch x86
				sbb @lo, @vx
				sbb @hi, @tj
			end
			mem64[stack + frame.d_loc + 16] = lo
			mem64[stack + frame.d_loc + 24] = hi

			vx = mem64[stack + frame.t_loc + 32]
			if_arch aarch64
				sbcs @vx, @vx, xzr
				sbc @carry, xzr, xzr
			elseif_arch x86
				sbb @vx, 0
				sbb @carry, @carry
			end

			a_s = mem64[stack + frame.out_s]
			j_off = 0
			while j_off <u 32 do
				lo = mem64[t_ptr + j_off]
				addr_stack @hi, frame.d_loc
				vx = mem64[hi + j_off]
				lo ~= vx
				lo &= carry
				vx ~= lo
				mem64[a_s + j_off] = vx
				j_off += 8
			end
		end
		ret
	end

// ---- _u256_cswap(a: *U256, b: *U256, cond: u64) ----
align 4
_u256_cswap:
	do
		let pa @ abi.arg0, pb @ abi.arg1, cond @ abi.arg2
		let mask @ abi.arg3, va @ abi.t0, vb @ abi.t1

		mask = cond
		mask = -mask

		va = mem64[pa + 0]
		vb = mem64[pb + 0]
		cond = va
		cond ~= vb
		cond &= mask
		va ~= cond
		vb ~= cond
		mem64[pa + 0] = va
		mem64[pb + 0] = vb

		va = mem64[pa + 8]
		vb = mem64[pb + 8]
		cond = va
		cond ~= vb
		cond &= mask
		va ~= cond
		vb ~= cond
		mem64[pa + 8] = va
		mem64[pb + 8] = vb

		va = mem64[pa + 16]
		vb = mem64[pb + 16]
		cond = va
		cond ~= vb
		cond &= mask
		va ~= cond
		vb ~= cond
		mem64[pa + 16] = va
		mem64[pb + 16] = vb

		va = mem64[pa + 24]
		vb = mem64[pb + 24]
		cond = va
		cond ~= vb
		cond &= mask
		va ~= cond
		vb ~= cond
		mem64[pa + 24] = va
		mem64[pb + 24] = vb
		ret
	end

// ---- _u256_mont_pow(out: *U256, base: *const U256, exp: *const U256, mod_ctx: *const u64) ----
// Constant-time modular exponentiation in Montgomery domain: out = base^exp mod M.
align 4
_u256_mont_pow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, exp_s @ abi.s1, mod_s @ abi.s2, limb_i @ abi.s3, bit_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: U256, b_loc: U256, prod: U256, cur_w: u64), align 16
			out_s = a0
			exp_s = a2
			mod_s = a3

			addr_stack @a0, frame.b_loc
			invoke _u256_copy

			addr_stack @a0, frame.acc
			a1 = mod_s
			a1 += 32
			invoke _u256_copy

			limb_i = 4
			while limb_i ~= 0 do
				limb_i -= 1
				t0 = limb_i
				t0 <<= 3
				t1 = mem64[exp_s + t0]
				mem64[stack + frame.cur_w] = t1
				bit_i = 64
				while bit_i ~= 0 do
					addr_stack @a0, frame.acc
					addr_stack @a1, frame.acc
					addr_stack @a2, frame.acc
					a3 = mod_s
					invoke _u256_mont_mul

					addr_stack @a0, frame.prod
					addr_stack @a1, frame.acc
					addr_stack @a2, frame.b_loc
					a3 = mod_s
					invoke _u256_mont_mul

					t0 = mem64[stack + frame.cur_w]
					t1 = t0
					t1 >>= 63
					t0 <<= 1
					mem64[stack + frame.cur_w] = t0

					addr_stack @a0, frame.acc
					addr_stack @a1, frame.prod
					a2 = t1
					invoke _u256_cswap

					bit_i -= 1
				end
			end

			a0 = out_s
			addr_stack @a1, frame.acc
			invoke _u256_copy
		end
		ret
	end

// ---- _point_cswap(p: *SecpPoint, q: *SecpPoint, cond: u64) ----
align 4
_point_cswap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let p_s @ abi.s0, q_s @ abi.s1, c_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			p_s = a0
			q_s = a1
			c_s = a2

			a0 = p_s
			a1 = q_s
			a2 = c_s
			invoke _u256_cswap

			a0 = p_s
			a0 += 32
			a1 = q_s
			a1 += 32
			a2 = c_s
			invoke _u256_cswap

			a0 = p_s
			a0 += 64
			a1 = q_s
			a1 += 64
			a2 = c_s
			invoke _u256_cswap
		end
		ret
	end

// ---- _point_set_inf(p: *SecpPoint) ----
// Sets p = (0 : R : 0) in Montgomery domain.
align 4
_point_set_inf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let p_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			p_s = a0
			invoke _u256_zero
			a0 = p_s
			a0 += 32
			addr @a1, _secp_p_r
			invoke _u256_copy
			a0 = p_s
			a0 += 64
			invoke _u256_zero
		end
		ret
	end

// ---- _point_load_gen(out: *SecpPoint) ----
align 4
_point_load_gen:
	do
		let out @ abi.arg0, src @ abi.arg1
		let va @ abi.t0, vb @ abi.t1

		addr @src, _secp_gx_mont
		va = mem64[src + 0]
		vb = mem64[src + 8]
		mem64[out + 0] = va
		mem64[out + 8] = vb
		va = mem64[src + 16]
		vb = mem64[src + 24]
		mem64[out + 16] = va
		mem64[out + 24] = vb

		addr @src, _secp_gy_mont
		va = mem64[src + 0]
		vb = mem64[src + 8]
		mem64[out + 32] = va
		mem64[out + 40] = vb
		va = mem64[src + 16]
		vb = mem64[src + 24]
		mem64[out + 48] = va
		mem64[out + 56] = vb

		addr @src, _secp_p_r
		va = mem64[src + 0]
		vb = mem64[src + 8]
		mem64[out + 64] = va
		mem64[out + 72] = vb
		va = mem64[src + 16]
		vb = mem64[src + 24]
		mem64[out + 80] = va
		mem64[out + 88] = vb
		ret
	end

// ---- _point_add(out: *SecpPoint, p: *const SecpPoint, q: *const SecpPoint) ----
// Renes-Costello-Batina (2015) Algorithm 7: complete projective addition for a = 0, b = 7.
// In-place safe (out may alias p or q).
align 4
_point_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, p_s @ abi.s1, q_s @ abi.s2, mod_s @ abi.s3, b3_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wt0: U256, wt1: U256, wt2: U256, wt3: U256, wt4: U256, rx: U256, ry: U256, rz: U256), align 16
			out_s = a0
			p_s = a1
			q_s = a2
			addr @mod_s, _secp_p
			addr @b3_s, _secp_b3_mont

			// wt0 = X1 * X2
			addr_stack @a0, frame.wt0
			a1 = p_s
			a2 = q_s
			a3 = mod_s
			invoke _u256_mont_mul

			// wt1 = Y1 * Y2
			addr_stack @a0, frame.wt1
			a1 = p_s
			a1 += 32
			a2 = q_s
			a2 += 32
			a3 = mod_s
			invoke _u256_mont_mul

			// wt2 = Z1 * Z2
			addr_stack @a0, frame.wt2
			a1 = p_s
			a1 += 64
			a2 = q_s
			a2 += 64
			a3 = mod_s
			invoke _u256_mont_mul

			// wt3 = X1 + Y1; wt4 = X2 + Y2; wt3 = wt3 * wt4
			addr_stack @a0, frame.wt3
			a1 = p_s
			a2 = p_s
			a2 += 32
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt4
			a1 = q_s
			a2 = q_s
			a2 += 32
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt4
			a3 = mod_s
			invoke _u256_mont_mul

			// wt4 = wt0 + wt1; wt3 = wt3 - wt4
			addr_stack @a0, frame.wt4
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt1
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt4
			a3 = mod_s
			invoke _u256_mod_sub

			// wt4 = Y1 + Z1; rx = Y2 + Z2; wt4 = wt4 * rx
			addr_stack @a0, frame.wt4
			a1 = p_s
			a1 += 32
			a2 = p_s
			a2 += 64
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.rx
			a1 = q_s
			a1 += 32
			a2 = q_s
			a2 += 64
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt4
			addr_stack @a1, frame.wt4
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u256_mont_mul

			// rx = wt1 + wt2; wt4 = wt4 - rx
			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt4
			addr_stack @a1, frame.wt4
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u256_mod_sub

			// rx = X1 + Z1; ry = X2 + Z2; rx = rx * ry
			addr_stack @a0, frame.rx
			a1 = p_s
			a2 = p_s
			a2 += 64
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.ry
			a1 = q_s
			a2 = q_s
			a2 += 64
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u256_mont_mul

			// ry = wt0 + wt2; ry = rx - ry
			addr_stack @a0, frame.ry
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u256_mod_sub

			// rx = wt0 + wt0; wt0 = rx + wt0 (wt0 = 3 * X1 * X2)
			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u256_mod_add

			// wt2 = b3 * wt2
			addr_stack @a0, frame.wt2
			a1 = b3_s
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mont_mul

			// rz = wt1 + wt2; wt1 = wt1 - wt2
			addr_stack @a0, frame.rz
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_sub

			// ry = b3 * ry
			addr_stack @a0, frame.ry
			a1 = b3_s
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u256_mont_mul

			// rx = wt4 * ry; wt2 = wt3 * wt1; rx = wt2 - rx
			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt4
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.wt2
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt1
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt2
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u256_mod_sub

			// ry = ry * wt0; wt1 = wt1 * rz; ry = wt1 + ry
			addr_stack @a0, frame.ry
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u256_mod_add

			// wt0 = wt0 * wt3; rz = rz * wt4; rz = rz + wt0
			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt3
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.wt4
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u256_mod_add

			// Write (rx, ry, rz) to out
			a0 = out_s
			addr_stack @a1, frame.rx
			invoke _u256_copy

			a0 = out_s
			a0 += 32
			addr_stack @a1, frame.ry
			invoke _u256_copy

			a0 = out_s
			a0 += 64
			addr_stack @a1, frame.rz
			invoke _u256_copy
		end
		ret
	end

// ---- _point_double(out: *SecpPoint, p: *const SecpPoint) ----
// Renes-Costello-Batina (2015) Algorithm 9: complete projective doubling for a = 0, b = 7.
// In-place safe (out may alias p).
align 4
_point_double:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, p_s @ abi.s1, mod_s @ abi.s2, b3_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(wt0: U256, wt1: U256, wt2: U256, rx: U256, ry: U256, rz: U256), align 16
			out_s = a0
			p_s = a1
			addr @mod_s, _secp_p
			addr @b3_s, _secp_b3_mont

			// wt0 = Y * Y
			addr_stack @a0, frame.wt0
			a1 = p_s
			a1 += 32
			a2 = a1
			a3 = mod_s
			invoke _u256_mont_mul

			// rz = 8 * Y^2
			addr_stack @a0, frame.rz
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u256_mod_add

			// wt1 = Y * Z
			addr_stack @a0, frame.wt1
			a1 = p_s
			a1 += 32
			a2 = p_s
			a2 += 64
			a3 = mod_s
			invoke _u256_mont_mul

			// wt2 = Z * Z; wt2 = b3 * wt2
			addr_stack @a0, frame.wt2
			a1 = p_s
			a1 += 64
			a2 = a1
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.wt2
			a1 = b3_s
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mont_mul

			// rx = wt2 * rz
			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt2
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u256_mont_mul

			// ry = wt0 + wt2
			addr_stack @a0, frame.ry
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_add

			// rz = wt1 * rz
			addr_stack @a0, frame.rz
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u256_mont_mul

			// wt1 = wt2 + wt2; wt2 = wt1 + wt2 (9b * Z^2)
			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.wt2
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_add

			addr_stack @a0, frame.wt2
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_add

			// wt0 = wt0 - wt2
			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u256_mod_sub

			// ry = wt0 * ry; ry = rx + ry
			addr_stack @a0, frame.ry
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u256_mod_add

			// wt1 = X * Y; rx = wt0 * wt1; rx = rx + rx
			addr_stack @a0, frame.wt1
			a1 = p_s
			a2 = p_s
			a2 += 32
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt1
			a3 = mod_s
			invoke _u256_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u256_mod_add

			a0 = out_s
			addr_stack @a1, frame.rx
			invoke _u256_copy

			a0 = out_s
			a0 += 32
			addr_stack @a1, frame.ry
			invoke _u256_copy

			a0 = out_s
			a0 += 64
			addr_stack @a1, frame.rz
			invoke _u256_copy
		end
		ret
	end

// ---- _point_mul(out: *SecpPoint, scalar: *const U256, base: *const SecpPoint) ----
// Constant-time Montgomery ladder with complete projective formulas.
align 4
_point_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, k_s @ abi.s1, limb_i @ abi.s2, bit_i @ abi.s3, bit_val @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r0_pt: SecpPoint, r1_pt: SecpPoint, cur_w: u64), align 16
			out_s = a0
			k_s = a1

			// r1_pt = base (copy x, y, z)
			bit_val = a2
			addr_stack @a0, frame.r1_pt
			a1 = bit_val
			invoke _u256_copy
			addr_stack @a0, frame.r1_pt
			a0 += 32
			a1 = bit_val
			a1 += 32
			invoke _u256_copy
			addr_stack @a0, frame.r1_pt
			a0 += 64
			a1 = bit_val
			a1 += 64
			invoke _u256_copy

			// r0_pt = infinity
			addr_stack @a0, frame.r0_pt
			invoke _point_set_inf

			limb_i = 4
			while limb_i ~= 0 do
				limb_i -= 1
				t0 = limb_i
				t0 <<= 3
				t1 = mem64[k_s + t0]
				mem64[stack + frame.cur_w] = t1
				bit_i = 64
				while bit_i ~= 0 do
					t0 = mem64[stack + frame.cur_w]
					bit_val = t0
					bit_val >>= 63
					t0 <<= 1
					mem64[stack + frame.cur_w] = t0

					addr_stack @a0, frame.r0_pt
					addr_stack @a1, frame.r1_pt
					a2 = bit_val
					invoke _point_cswap

					addr_stack @a0, frame.r1_pt
					addr_stack @a1, frame.r0_pt
					addr_stack @a2, frame.r1_pt
					invoke _point_add

					addr_stack @a0, frame.r0_pt
					addr_stack @a1, frame.r0_pt
					invoke _point_double

					addr_stack @a0, frame.r0_pt
					addr_stack @a1, frame.r1_pt
					a2 = bit_val
					invoke _point_cswap

					bit_i -= 1
				end
			end

			a0 = out_s
			addr_stack @a1, frame.r0_pt
			invoke _u256_copy
			a0 = out_s
			a0 += 32
			addr_stack @a1, frame.r0_pt
			a1 += 32
			invoke _u256_copy
			a0 = out_s
			a0 += 64
			addr_stack @a1, frame.r0_pt
			a1 += 64
			invoke _u256_copy

			addr_stack @a0, frame.r0_pt
			a1 = 200
			invoke ct.memzero
		end
		ret
	end

// ---- _point_to_affine(x_out: *U256, y_out: *U256, p: *const SecpPoint): bool ----
// Converts projective Montgomery point to normal-domain affine (x, y). Returns 0 if infinity.
align 4
_point_to_affine:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let x_s @ abi.s0, y_s @ abi.s1, p_s @ abi.s2, mod_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(zinv: U256, tmp: U256), align 16
			x_s = a0
			y_s = a1
			p_s = a2
			addr @mod_s, _secp_p

			a0 = p_s
			a0 += 64
			invoke _u256_is_zero
			if rv ~= 0 then
				rv = 0
			else
				// zinv = Z^(p-2) in Mont domain
				addr_stack @a0, frame.zinv
				a1 = p_s
				a1 += 64
				addr @a2, _secp_p_m2
				a3 = mod_s
				invoke _u256_mont_pow

				// x_out = (X * zinv) * 1 (from Mont to normal)
				addr_stack @a0, frame.tmp
				a1 = p_s
				addr_stack @a2, frame.zinv
				a3 = mod_s
				invoke _u256_mont_mul

				a0 = x_s
				addr_stack @a1, frame.tmp
				addr @a2, _secp_one
				a3 = mod_s
				invoke _u256_mont_mul

				// y_out = (Y * zinv) * 1
				addr_stack @a0, frame.tmp
				a1 = p_s
				a1 += 32
				addr_stack @a2, frame.zinv
				a3 = mod_s
				invoke _u256_mont_mul

				a0 = y_s
				addr_stack @a1, frame.tmp
				addr @a2, _secp_one
				a3 = mod_s
				invoke _u256_mont_mul

				addr_stack @a0, frame.zinv
				a1 = 32
				invoke ct.memzero
				addr_stack @a0, frame.tmp
				a1 = 32
				invoke ct.memzero
				rv = 1
			end
		end
		ret
	end

// ---- _lift_x(out_pt: *SecpPoint, x_be32: *const u8): bool ----
// BIP-340 lift_x: decodes 32B big-endian x < p and computes projective point (xR, yR, R) with even y.
align 4
_lift_x:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let pt_s @ abi.s0, mod_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(x_norm: U256, xm: U256, rhs: U256, ym: U256, y_norm: U256, ysq: U256), align 16
			pt_s = a0
			addr @mod_s, _secp_p

			addr_stack @a0, frame.x_norm
			invoke _u256_from_be

			addr_stack @a0, frame.x_norm
			a1 = mod_s
			invoke _u256_cmp_lt
			if rv == 0 then
				rv = 0
			else
				// xm = x_norm * R^2 * R^-1 = x * R
				addr_stack @a0, frame.xm
				addr_stack @a1, frame.x_norm
				addr @a2, _secp_p_r2
				a3 = mod_s
				invoke _u256_mont_mul

				// rhs = xm^3 + 7R
				addr_stack @a0, frame.rhs
				addr_stack @a1, frame.xm
				addr_stack @a2, frame.xm
				a3 = mod_s
				invoke _u256_mont_mul

				addr_stack @a0, frame.rhs
				addr_stack @a1, frame.rhs
				addr_stack @a2, frame.xm
				a3 = mod_s
				invoke _u256_mont_mul

				addr_stack @a0, frame.rhs
				addr_stack @a1, frame.rhs
				addr @a2, _secp_b_mont
				a3 = mod_s
				invoke _u256_mod_add

				// ym = rhs^((p+1)/4)
				addr_stack @a0, frame.ym
				addr_stack @a1, frame.rhs
				addr @a2, _secp_p_sqrt
				a3 = mod_s
				invoke _u256_mont_pow

				// Verify ym^2 == rhs
				addr_stack @a0, frame.ysq
				addr_stack @a1, frame.ym
				addr_stack @a2, frame.ym
				a3 = mod_s
				invoke _u256_mont_mul

				addr_stack @a0, frame.ysq
				addr_stack @a1, frame.rhs
				invoke _u256_eq
				if rv == 0 then
					rv = 0
				else
					// Convert ym to normal domain to inspect parity
					addr_stack @a0, frame.y_norm
					addr_stack @a1, frame.ym
					addr @a2, _secp_one
					a3 = mod_s
					invoke _u256_mont_mul

					t0 = mem64[stack + frame.y_norm + 0]
					t0 &= 1
					if t0 ~= 0 then
						addr_stack @a0, frame.ym
						addr_stack @a1, frame.ym
						a2 = mod_s
						invoke _u256_mod_neg
					end

					a0 = pt_s
					addr_stack @a1, frame.xm
					invoke _u256_copy

					a0 = pt_s
					a0 += 32
					addr_stack @a1, frame.ym
					invoke _u256_copy

					a0 = pt_s
					a0 += 64
					addr @a1, _secp_p_r
					invoke _u256_copy

					rv = 1
				end
			end
		end
		ret
	end

// ---- _point_decode(out_pt: *SecpPoint, buf: *const u8, len: usize): bool ----
// Decodes SEC1 uncompressed (65B: 0x04||x||y) or compressed (33B: 0x02/0x03||x) secp256k1 point.
align 4
_point_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let pt_s @ abi.s0, buf_s @ abi.s1, mod_s @ abi.s2, tag_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(xn: U256, yn: U256, xm: U256, ym: U256, lhs: U256, rhs: U256), align 16
			pt_s = a0
			buf_s = a1
			addr @mod_s, _secp_p

			if a2 == 65 then
				t0 = mem8[buf_s + 0]
				if t0 ~= 4 then
					rv = 0
				else
					addr_stack @a0, frame.xn
					a1 = buf_s
					a1 += 1
					invoke _u256_from_be

					addr_stack @a0, frame.yn
					a1 = buf_s
					a1 += 33
					invoke _u256_from_be

					addr_stack @a0, frame.xn
					a1 = mod_s
					invoke _u256_cmp_lt
					if rv == 0 then
						rv = 0
					else
						addr_stack @a0, frame.yn
						a1 = mod_s
						invoke _u256_cmp_lt
						if rv == 0 then
							rv = 0
						else
							addr_stack @a0, frame.xm
							addr_stack @a1, frame.xn
							addr @a2, _secp_p_r2
							a3 = mod_s
							invoke _u256_mont_mul

							addr_stack @a0, frame.ym
							addr_stack @a1, frame.yn
							addr @a2, _secp_p_r2
							a3 = mod_s
							invoke _u256_mont_mul

							// lhs = ym^2
							addr_stack @a0, frame.lhs
							addr_stack @a1, frame.ym
							addr_stack @a2, frame.ym
							a3 = mod_s
							invoke _u256_mont_mul

							// rhs = xm^3 + 7R
							addr_stack @a0, frame.rhs
							addr_stack @a1, frame.xm
							addr_stack @a2, frame.xm
							a3 = mod_s
							invoke _u256_mont_mul

							addr_stack @a0, frame.rhs
							addr_stack @a1, frame.rhs
							addr_stack @a2, frame.xm
							a3 = mod_s
							invoke _u256_mont_mul

							addr_stack @a0, frame.rhs
							addr_stack @a1, frame.rhs
							addr @a2, _secp_b_mont
							a3 = mod_s
							invoke _u256_mod_add

							addr_stack @a0, frame.lhs
							addr_stack @a1, frame.rhs
							invoke _u256_eq
							if rv ~= 0 then
								a0 = pt_s
								addr_stack @a1, frame.xm
								invoke _u256_copy
								a0 = pt_s
								a0 += 32
								addr_stack @a1, frame.ym
								invoke _u256_copy
								a0 = pt_s
								a0 += 64
								addr @a1, _secp_p_r
								invoke _u256_copy
								rv = 1
							else
								rv = 0
							end
						end
					end
				end
			elseif a2 == 33 then
				tag_s = mem8[buf_s + 0]
				if tag_s == 2 then
					a0 = pt_s
					a1 = buf_s
					a1 += 1
					invoke _lift_x
				elseif tag_s == 3 then
					a0 = pt_s
					a1 = buf_s
					a1 += 1
					invoke _lift_x
					if rv ~= 0 then
						// _lift_x gives even y; negate for odd y (0x03)
						a0 = pt_s
						a0 += 32
						a1 = a0
						a2 = mod_s
						invoke _u256_mod_neg
						rv = 1
					end
				else
					rv = 0
				end
			else
				rv = 0
			end
		end
		ret
	end

// ---- _tagged_hash_init(ctx: *s256.Sha256Ctx, tag_hash32: *const u8) ----
// Initializes SHA-256 with tag_hash32 || tag_hash32 per BIP-340.
align 4
_tagged_hash_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let ctx_s @ abi.s0, tag_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx_s = a0
			tag_s = a1
			invoke s256.init
			a0 = ctx_s
			a1 = tag_s
			a2 = 32
			invoke s256.update
			a0 = ctx_s
			a1 = tag_s
			a2 = 32
			invoke s256.update
		end
		ret
	end

// ============================================================================
// Public API: secp256k1 ECDH, ECDSA & BIP-340 Schnorr
// ============================================================================

// ---- pubkey(pub65: *u8, priv32: *const u8): bool ----
align 4
pubkey:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let out_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(k: U256, gen_pt: SecpPoint, res_pt: SecpPoint, ax: U256, ay: U256), align 16
			out_s = a0
			ok_s = 0

			addr_stack @a0, frame.k
			invoke _u256_from_be

			addr_stack @a0, frame.k
			invoke _u256_is_zero
			if rv == 0 then
				addr_stack @a0, frame.k
				addr @a1, _secp_n
				invoke _u256_cmp_lt
				if rv ~= 0 then
					addr_stack @a0, frame.gen_pt
					invoke _point_load_gen

					addr_stack @a0, frame.res_pt
					addr_stack @a1, frame.k
					addr_stack @a2, frame.gen_pt
					invoke _point_mul

					addr_stack @a0, frame.ax
					addr_stack @a1, frame.ay
					addr_stack @a2, frame.res_pt
					invoke _point_to_affine
					if rv ~= 0 then
						t0 = 4
						mem8[out_s + 0] = t0
						a0 = out_s
						a0 += 1
						addr_stack @a1, frame.ax
						invoke _u256_to_be
						a0 = out_s
						a0 += 33
						addr_stack @a1, frame.ay
						invoke _u256_to_be
						ok_s = 1
					end
				end
			end

			addr_stack @a0, frame.k
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.res_pt
			a1 = SecpPoint.SIZE
			invoke ct.memzero
			addr_stack @a0, frame.ax
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.ay
			a1 = 32
			invoke ct.memzero
			rv = ok_s
		end
		ret
	end

// ---- pubkey_compressed(pub33: *u8, priv32: *const u8): bool ----
align 4
pubkey_compressed:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let out_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(k: U256, gen_pt: SecpPoint, res_pt: SecpPoint, ax: U256, ay: U256), align 16
			out_s = a0
			ok_s = 0

			addr_stack @a0, frame.k
			invoke _u256_from_be

			addr_stack @a0, frame.k
			invoke _u256_is_zero
			if rv == 0 then
				addr_stack @a0, frame.k
				addr @a1, _secp_n
				invoke _u256_cmp_lt
				if rv ~= 0 then
					addr_stack @a0, frame.gen_pt
					invoke _point_load_gen

					addr_stack @a0, frame.res_pt
					addr_stack @a1, frame.k
					addr_stack @a2, frame.gen_pt
					invoke _point_mul

					addr_stack @a0, frame.ax
					addr_stack @a1, frame.ay
					addr_stack @a2, frame.res_pt
					invoke _point_to_affine
					if rv ~= 0 then
						t0 = mem64[stack + frame.ay + 0]
						t0 &= 1
						t0 |= 2
						mem8[out_s + 0] = t0
						a0 = out_s
						a0 += 1
						addr_stack @a1, frame.ax
						invoke _u256_to_be
						ok_s = 1
					end
				end
			end

			addr_stack @a0, frame.k
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.res_pt
			a1 = SecpPoint.SIZE
			invoke ct.memzero
			addr_stack @a0, frame.ax
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.ay
			a1 = 32
			invoke ct.memzero
			rv = ok_s
		end
		ret
	end

// ---- shared_secret(shared32: *u8, priv32: *const u8, peer_pub: *const u8, peer_len: usize): bool ----
align 4
shared_secret:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let out_s @ abi.s0, peer_s @ abi.s1, plen_s @ abi.s2, ok_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(k: U256, peer_pt: SecpPoint, res_pt: SecpPoint, ax: U256, ay: U256), align 16
			out_s = a0
			peer_s = a2
			plen_s = a3
			ok_s = 0

			addr_stack @a0, frame.k
			invoke _u256_from_be

			addr_stack @a0, frame.k
			invoke _u256_is_zero
			if rv == 0 then
				addr_stack @a0, frame.k
				addr @a1, _secp_n
				invoke _u256_cmp_lt
				if rv ~= 0 then
					addr_stack @a0, frame.peer_pt
					a1 = peer_s
					a2 = plen_s
					invoke _point_decode
					if rv ~= 0 then
						addr_stack @a0, frame.res_pt
						addr_stack @a1, frame.k
						addr_stack @a2, frame.peer_pt
						invoke _point_mul

						addr_stack @a0, frame.ax
						addr_stack @a1, frame.ay
						addr_stack @a2, frame.res_pt
						invoke _point_to_affine
						if rv ~= 0 then
							a0 = out_s
							addr_stack @a1, frame.ax
							invoke _u256_to_be
							ok_s = 1
						end
					end
				end
			end

			addr_stack @a0, frame.k
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.res_pt
			a1 = SecpPoint.SIZE
			invoke ct.memzero
			addr_stack @a0, frame.ax
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.ay
			a1 = 32
			invoke ct.memzero
			rv = ok_s
		end
		ret
	end

// ---- sign_k(sig64: *u8, hash32: *const u8, priv32: *const u8, k32: *const u8): bool ----
align 4
sign_k:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let sig_s @ abi.s0, hash_s @ abi.s1, priv_s @ abi.s2, modn_s @ abi.s3, ok_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d: U256, k: U256, z: U256, r: U256, sv: U256, tmp: U256, gen_pt: SecpPoint, r_pt: SecpPoint), align 16
			sig_s = a0
			hash_s = a1
			priv_s = a2
			addr @modn_s, _secp_n
			ok_s = 0

			// Load k from a3
			addr_stack @a0, frame.k
			a1 = a3
			invoke _u256_from_be

			// Load d from priv_s
			addr_stack @a0, frame.d
			a1 = priv_s
			invoke _u256_from_be

			// Validate 0 < d < n and 0 < k < n
			addr_stack @a0, frame.d
			invoke _u256_is_zero
			if rv == 0 then
				addr_stack @a0, frame.d
				a1 = modn_s
				invoke _u256_cmp_lt
				if rv ~= 0 then
					addr_stack @a0, frame.k
					invoke _u256_is_zero
					if rv == 0 then
						addr_stack @a0, frame.k
						a1 = modn_s
						invoke _u256_cmp_lt
						if rv ~= 0 then
							// R = k * G
							addr_stack @a0, frame.gen_pt
							invoke _point_load_gen
							addr_stack @a0, frame.r_pt
							addr_stack @a1, frame.k
							addr_stack @a2, frame.gen_pt
							invoke _point_mul

							// Affine (r, tmp) = R
							addr_stack @a0, frame.r
							addr_stack @a1, frame.tmp
							addr_stack @a2, frame.r_pt
							invoke _point_to_affine
							if rv ~= 0 then
								// r = R.x mod n
								addr_stack @a0, frame.r
								addr_stack @a1, frame.r
								a2 = modn_s
								invoke _u256_reduce_once

								addr_stack @a0, frame.r
								invoke _u256_is_zero
								if rv == 0 then
									// z = hash32 mod n
									addr_stack @a0, frame.z
									a1 = hash_s
									invoke _u256_from_be
									addr_stack @a0, frame.z
									addr_stack @a1, frame.z
									a2 = modn_s
									invoke _u256_reduce_once

									// Convert r, d, z, k into Montgomery domain mod n
									addr_stack @a0, frame.tmp
									addr_stack @a1, frame.r
									addr @a2, _secp_n_r2
									a3 = modn_s
									invoke _u256_mont_mul

									addr_stack @a0, frame.d
									addr_stack @a1, frame.d
									addr @a2, _secp_n_r2
									a3 = modn_s
									invoke _u256_mont_mul

									addr_stack @a0, frame.z
									addr_stack @a1, frame.z
									addr @a2, _secp_n_r2
									a3 = modn_s
									invoke _u256_mont_mul

									addr_stack @a0, frame.k
									addr_stack @a1, frame.k
									addr @a2, _secp_n_r2
									a3 = modn_s
									invoke _u256_mont_mul

									// sv = (z + r * d) in Mont mod n
									addr_stack @a0, frame.sv
									addr_stack @a1, frame.tmp
									addr_stack @a2, frame.d
									a3 = modn_s
									invoke _u256_mont_mul

									addr_stack @a0, frame.sv
									addr_stack @a1, frame.sv
									addr_stack @a2, frame.z
									a3 = modn_s
									invoke _u256_mod_add

									// k = k^(n-2) in Mont mod n
									addr_stack @a0, frame.k
									addr_stack @a1, frame.k
									addr @a2, _secp_n_m2
									a3 = modn_s
									invoke _u256_mont_pow

									// sv = sv * k^-1 in Mont mod n, then convert out
									addr_stack @a0, frame.sv
									addr_stack @a1, frame.sv
									addr_stack @a2, frame.k
									a3 = modn_s
									invoke _u256_mont_mul

									addr_stack @a0, frame.sv
									addr_stack @a1, frame.sv
									addr @a2, _secp_one
									a3 = modn_s
									invoke _u256_mont_mul

									addr_stack @a0, frame.sv
									invoke _u256_is_zero
									if rv == 0 then
										a0 = sig_s
										addr_stack @a1, frame.r
										invoke _u256_to_be
										a0 = sig_s
										a0 += 32
										addr_stack @a1, frame.sv
										invoke _u256_to_be
										ok_s = 1
									end
								end
							end
						end
					end
				end
			end

			addr_stack @a0, frame.d
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.k
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.z
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.r
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.sv
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.tmp
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.r_pt
			a1 = SecpPoint.SIZE
			invoke ct.memzero
			rv = ok_s
		end
		ret
	end

// ---- verify(pub: *const u8, pub_len: usize, hash32: *const u8, sig64: *const u8): bool ----
align 4
verify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let hash_s @ abi.s0, sig_s @ abi.s1, modn_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(r: U256, sv: U256, z: U256, w: U256, u1: U256, u2: U256, q_pt: SecpPoint, g_pt: SecpPoint, p1_pt: SecpPoint, p2_pt: SecpPoint), align 16
			hash_s = a2
			sig_s = a3
			addr @modn_s, _secp_n

			// Decode public key (33B or 65B)
			a2 = a1
			a1 = a0
			addr_stack @a0, frame.q_pt
			invoke _point_decode
			if rv == 0 then
				rv = 0
			else
				// Parse r, s and check 0 < r < n, 0 < s < n
				addr_stack @a0, frame.r
				a1 = sig_s
				invoke _u256_from_be

				addr_stack @a0, frame.sv
				a1 = sig_s
				a1 += 32
				invoke _u256_from_be

				addr_stack @a0, frame.r
				invoke _u256_is_zero
				if rv ~= 0 then
					rv = 0
				else
					addr_stack @a0, frame.r
					a1 = modn_s
					invoke _u256_cmp_lt
					if rv == 0 then
						rv = 0
					else
						addr_stack @a0, frame.sv
						invoke _u256_is_zero
						if rv ~= 0 then
							rv = 0
						else
							addr_stack @a0, frame.sv
							a1 = modn_s
							invoke _u256_cmp_lt
							if rv == 0 then
								rv = 0
							else
								// z = hash32 mod n
								addr_stack @a0, frame.z
								a1 = hash_s
								invoke _u256_from_be
								addr_stack @a0, frame.z
								addr_stack @a1, frame.z
								a2 = modn_s
								invoke _u256_reduce_once

								// w = s^-1 in Mont mod n
								addr_stack @a0, frame.w
								addr_stack @a1, frame.sv
								addr @a2, _secp_n_r2
								a3 = modn_s
								invoke _u256_mont_mul

								addr_stack @a0, frame.w
								addr_stack @a1, frame.w
								addr @a2, _secp_n_m2
								a3 = modn_s
								invoke _u256_mont_pow

								// u1 = z * w mod n (normal domain: z_norm * w_mont * R^-1 = z * s^-1 mod n!)
								addr_stack @a0, frame.u1
								addr_stack @a1, frame.z
								addr_stack @a2, frame.w
								a3 = modn_s
								invoke _u256_mont_mul

								// u2 = r * w mod n (normal domain!)
								addr_stack @a0, frame.u2
								addr_stack @a1, frame.r
								addr_stack @a2, frame.w
								a3 = modn_s
								invoke _u256_mont_mul

								// P = u1*G + u2*Q
								addr_stack @a0, frame.g_pt
								invoke _point_load_gen

								addr_stack @a0, frame.p1_pt
								addr_stack @a1, frame.u1
								addr_stack @a2, frame.g_pt
								invoke _point_mul

								addr_stack @a0, frame.p2_pt
								addr_stack @a1, frame.u2
								addr_stack @a2, frame.q_pt
								invoke _point_mul

								addr_stack @a0, frame.p1_pt
								addr_stack @a1, frame.p1_pt
								addr_stack @a2, frame.p2_pt
								invoke _point_add

								// Affine (u1, u2) = P
								addr_stack @a0, frame.u1
								addr_stack @a1, frame.u2
								addr_stack @a2, frame.p1_pt
								invoke _point_to_affine
								if rv == 0 then
									rv = 0
								else
									addr_stack @a0, frame.u1
									addr_stack @a1, frame.u1
									a2 = modn_s
									invoke _u256_reduce_once

									addr_stack @a0, frame.u1
									addr_stack @a1, frame.r
									invoke _u256_eq
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- schnorr_pubkey(xonly32: *u8, priv32: *const u8): bool ----
align 4
schnorr_pubkey:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0
		let out_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(k: U256, gen_pt: SecpPoint, res_pt: SecpPoint, ax: U256, ay: U256), align 16
			out_s = a0
			ok_s = 0

			addr_stack @a0, frame.k
			invoke _u256_from_be

			addr_stack @a0, frame.k
			invoke _u256_is_zero
			if rv == 0 then
				addr_stack @a0, frame.k
				addr @a1, _secp_n
				invoke _u256_cmp_lt
				if rv ~= 0 then
					addr_stack @a0, frame.gen_pt
					invoke _point_load_gen

					addr_stack @a0, frame.res_pt
					addr_stack @a1, frame.k
					addr_stack @a2, frame.gen_pt
					invoke _point_mul

					addr_stack @a0, frame.ax
					addr_stack @a1, frame.ay
					addr_stack @a2, frame.res_pt
					invoke _point_to_affine
					if rv ~= 0 then
						a0 = out_s
						addr_stack @a1, frame.ax
						invoke _u256_to_be
						ok_s = 1
					end
				end
			end

			addr_stack @a0, frame.k
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.res_pt
			a1 = SecpPoint.SIZE
			invoke ct.memzero
			addr_stack @a0, frame.ax
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.ay
			a1 = 32
			invoke ct.memzero
			rv = ok_s
		end
		ret
	end

// ---- schnorr_sign(p: *const SchnorrSignParams): bool ----
// Exact BIP-340 Schnorr signing with tagged hashes BIP0340/aux, BIP0340/nonce, BIP0340/challenge.
align 4
schnorr_sign:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p_s @ abi.s0, modn_s @ abi.s1, ok_s @ abi.s2, idx @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(d: U256, d_neg: U256, k: U256, k_neg: U256, ev: U256, sv: U256, ax: U256, ay: U256, px_be: u8[32], rx_be: u8[32], t_buf: u8[32], h_buf: u8[32], gen_pt: SecpPoint, r_pt: SecpPoint, hctx: s256.Sha256Ctx), align 16
			p_s = a0
			addr @modn_s, _secp_n
			ok_s = 0

			// 1. d' = int(priv32); fail if 0 or >= n
			addr_stack @a0, frame.d
			a1 = mem64[p_s + SchnorrSignParams.priv32]
			invoke _u256_from_be

			addr_stack @a0, frame.d
			invoke _u256_is_zero
			if rv == 0 then
				addr_stack @a0, frame.d
				a1 = modn_s
				invoke _u256_cmp_lt
				if rv ~= 0 then
					// 2. P = d' * G -> (ax, ay)
					addr_stack @a0, frame.gen_pt
					invoke _point_load_gen
					addr_stack @a0, frame.r_pt
					addr_stack @a1, frame.d
					addr_stack @a2, frame.gen_pt
					invoke _point_mul

					addr_stack @a0, frame.ax
					addr_stack @a1, frame.ay
					addr_stack @a2, frame.r_pt
					invoke _point_to_affine
					if rv ~= 0 then
						// 3. Constant-time negate d if ay is odd
						addr_stack @a0, frame.d_neg
						addr_stack @a1, frame.d
						a2 = modn_s
						invoke _u256_mod_neg

						t0 = mem64[stack + frame.ay + 0]
						t0 &= 1
						addr_stack @a0, frame.d
						addr_stack @a1, frame.d_neg
						a2 = t0
						invoke _u256_cswap

						// px_be = bytes(Px)
						addr_stack @a0, frame.px_be
						addr_stack @a1, frame.ax
						invoke _u256_to_be

						// 4. t = bytes(d) XOR hash_aux(aux32)
						addr_stack @a0, frame.t_buf
						addr_stack @a1, frame.d
						invoke _u256_to_be

						addr_stack @a0, frame.hctx
						addr @a1, _bip340_tag_aux
						invoke _tagged_hash_init

						addr_stack @a0, frame.hctx
						a1 = mem64[p_s + SchnorrSignParams.aux32]
						a2 = 32
						invoke s256.update

						addr_stack @a0, frame.hctx
						addr_stack @a1, frame.h_buf
						invoke s256.finish

						idx = 0
						while idx <u 32 do
							addr_stack @a0, frame.t_buf
							addr_stack @a1, frame.h_buf
							t0 = mem64[a0 + idx]
							t1 = mem64[a1 + idx]
							t0 ~= t1
							mem64[a0 + idx] = t0
							idx += 8
						end

						// 5. rand = hash_nonce(t || px_be || msg)
						addr_stack @a0, frame.hctx
						addr @a1, _bip340_tag_nonce
						invoke _tagged_hash_init

						addr_stack @a0, frame.hctx
						addr_stack @a1, frame.t_buf
						a2 = 32
						invoke s256.update

						addr_stack @a0, frame.hctx
						addr_stack @a1, frame.px_be
						a2 = 32
						invoke s256.update

						addr_stack @a0, frame.hctx
						a1 = mem64[p_s + SchnorrSignParams.msg]
						a2 = mem64[p_s + SchnorrSignParams.msg_len]
						invoke s256.update

						addr_stack @a0, frame.hctx
						addr_stack @a1, frame.h_buf
						invoke s256.finish

						// 6. k' = int(rand) mod n; fail if 0
						addr_stack @a0, frame.k
						addr_stack @a1, frame.h_buf
						invoke _u256_from_be
						addr_stack @a0, frame.k
						addr_stack @a1, frame.k
						a2 = modn_s
						invoke _u256_reduce_once

						addr_stack @a0, frame.k
						invoke _u256_is_zero
						if rv == 0 then
							// 7. R = k' * G -> (ax, ay)
							addr_stack @a0, frame.r_pt
							addr_stack @a1, frame.k
							addr_stack @a2, frame.gen_pt
							invoke _point_mul

							addr_stack @a0, frame.ax
							addr_stack @a1, frame.ay
							addr_stack @a2, frame.r_pt
							invoke _point_to_affine
							if rv ~= 0 then
								// 8. Constant-time negate k if Ry is odd
								addr_stack @a0, frame.k_neg
								addr_stack @a1, frame.k
								a2 = modn_s
								invoke _u256_mod_neg

								t0 = mem64[stack + frame.ay + 0]
								t0 &= 1
								addr_stack @a0, frame.k
								addr_stack @a1, frame.k_neg
								a2 = t0
								invoke _u256_cswap

								// rx_be = bytes(Rx)
								addr_stack @a0, frame.rx_be
								addr_stack @a1, frame.ax
								invoke _u256_to_be

								// 9. e = int(hash_challenge(rx_be || px_be || msg)) mod n
								addr_stack @a0, frame.hctx
								addr @a1, _bip340_tag_challenge
								invoke _tagged_hash_init

								addr_stack @a0, frame.hctx
								addr_stack @a1, frame.rx_be
								a2 = 32
								invoke s256.update

								addr_stack @a0, frame.hctx
								addr_stack @a1, frame.px_be
								a2 = 32
								invoke s256.update

								addr_stack @a0, frame.hctx
								a1 = mem64[p_s + SchnorrSignParams.msg]
								a2 = mem64[p_s + SchnorrSignParams.msg_len]
								invoke s256.update

								addr_stack @a0, frame.hctx
								addr_stack @a1, frame.h_buf
								invoke s256.finish

								addr_stack @a0, frame.ev
								addr_stack @a1, frame.h_buf
								invoke _u256_from_be
								addr_stack @a0, frame.ev
								addr_stack @a1, frame.ev
								a2 = modn_s
								invoke _u256_reduce_once

								// 10. s = (k + e * d) mod n
								// e_mont = e * R^2 * R^-1 = e*R; sv = e_mont * d * R^-1 = e * d mod n
								addr_stack @a0, frame.ev
								addr_stack @a1, frame.ev
								addr @a2, _secp_n_r2
								a3 = modn_s
								invoke _u256_mont_mul

								addr_stack @a0, frame.sv
								addr_stack @a1, frame.ev
								addr_stack @a2, frame.d
								a3 = modn_s
								invoke _u256_mont_mul

								addr_stack @a0, frame.sv
								addr_stack @a1, frame.sv
								addr_stack @a2, frame.k
								a3 = modn_s
								invoke _u256_mod_add

								// 11. Write sig64 = rx_be || bytes(s)
								a0 = mem64[p_s + SchnorrSignParams.sig64]
								addr_stack @a1, frame.ax
								invoke _u256_to_be

								a0 = mem64[p_s + SchnorrSignParams.sig64]
								a0 += 32
								addr_stack @a1, frame.sv
								invoke _u256_to_be

								ok_s = 1
							end
						end
					end
				end
			end

			// Scrub all secret temporaries, points, and SHA-256 hash context
			addr_stack @a0, frame.d
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.d_neg
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.k
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.k_neg
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.ev
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.sv
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.ax
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.ay
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.t_buf
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.h_buf
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.r_pt
			a1 = SecpPoint.SIZE
			invoke ct.memzero
			addr_stack @a0, frame.hctx
			a1 = s256.Sha256Ctx.SIZE
			invoke ct.memzero

			rv = ok_s
		end
		ret
	end

// ---- schnorr_verify(xonly32: *const u8, msg: *const u8, msg_len: usize, sig64: *const u8): bool ----
align 4
schnorr_verify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let pk_s @ abi.s0, msg_s @ abi.s1, mlen_s @ abi.s2, sig_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(r: U256, sv: U256, ev: U256, rx: U256, ry: U256, h_buf: u8[32], p_pt: SecpPoint, g_pt: SecpPoint, p1_pt: SecpPoint, p2_pt: SecpPoint, hctx: s256.Sha256Ctx), align 16
			pk_s = a0
			msg_s = a1
			mlen_s = a2
			sig_s = a3

			// 1. P = lift_x(xonly32)
			addr_stack @a0, frame.p_pt
			a1 = pk_s
			invoke _lift_x
			if rv == 0 then
				rv = 0
			else
				// 2. r = int(sig[0..32]); fail if r >= p
				addr_stack @a0, frame.r
				a1 = sig_s
				invoke _u256_from_be

				addr_stack @a0, frame.r
				addr @a1, _secp_p
				invoke _u256_cmp_lt
				if rv == 0 then
					rv = 0
				else
					// 3. s = int(sig[32..64]); fail if s >= n
					addr_stack @a0, frame.sv
					a1 = sig_s
					a1 += 32
					invoke _u256_from_be

					addr_stack @a0, frame.sv
					addr @a1, _secp_n
					invoke _u256_cmp_lt
					if rv == 0 then
						rv = 0
					else
						// 4. e = int(hash_challenge(sig[0..32] || pk || msg)) mod n
						addr_stack @a0, frame.hctx
						addr @a1, _bip340_tag_challenge
						invoke _tagged_hash_init

						addr_stack @a0, frame.hctx
						a1 = sig_s
						a2 = 32
						invoke s256.update

						addr_stack @a0, frame.hctx
						a1 = pk_s
						a2 = 32
						invoke s256.update

						addr_stack @a0, frame.hctx
						a1 = msg_s
						a2 = mlen_s
						invoke s256.update

						addr_stack @a0, frame.hctx
						addr_stack @a1, frame.h_buf
						invoke s256.finish

						addr_stack @a0, frame.ev
						addr_stack @a1, frame.h_buf
						invoke _u256_from_be
						addr_stack @a0, frame.ev
						addr_stack @a1, frame.ev
						addr @a2, _secp_n
						invoke _u256_reduce_once

						// 5. R = s * G + e * (-P)
						addr_stack @a0, frame.p_pt
						a0 += 32
						a1 = a0
						addr @a2, _secp_p
						invoke _u256_mod_neg

						addr_stack @a0, frame.g_pt
						invoke _point_load_gen

						addr_stack @a0, frame.p1_pt
						addr_stack @a1, frame.sv
						addr_stack @a2, frame.g_pt
						invoke _point_mul

						addr_stack @a0, frame.p2_pt
						addr_stack @a1, frame.ev
						addr_stack @a2, frame.p_pt
						invoke _point_mul

						addr_stack @a0, frame.p1_pt
						addr_stack @a1, frame.p1_pt
						addr_stack @a2, frame.p2_pt
						invoke _point_add

						// 6. R to affine; fail if infinity, odd Ry, or Rx != r
						addr_stack @a0, frame.rx
						addr_stack @a1, frame.ry
						addr_stack @a2, frame.p1_pt
						invoke _point_to_affine
						if rv == 0 then
							rv = 0
						else
							t0 = mem64[stack + frame.ry + 0]
							t0 &= 1
							if t0 ~= 0 then
								rv = 0
							else
								addr_stack @a0, frame.rx
								addr_stack @a1, frame.r
								invoke _u256_eq
							end
						end
					end
				end
			end
		end
		ret
	end

end
