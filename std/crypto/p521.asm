// std/crypto/p521.asm — Layer 1: Dual-Arch Constant-Time NIST P-521 (secp521r1) ECDH & ECDSA
// Dependencies: none (100% Layer 1 freestanding: zero OS, zero syscalls, zero heap, zero globals).
// Emits 0 bytes on import.
// Field & scalar arithmetic: unified 9x64-bit CIOS Montgomery engine (mod p and mod n).
// Point arithmetic: Renes-Costello-Batina (2015) complete projective formulas for a = -3.
// Constant-time 521-bit Montgomery ladder scalar multiplication with stack secret scrubbing.

module_version 1, 0, 0

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================
SCALAR_SIZE = 66
PUBKEY_SIZE = 133
SHARED_SIZE = 66
SIG_SIZE = 132

// Montgomery inverse constants: (-M^{-1}) mod 2^64
_P_M0INV = 0x0000000000000001
_N_M0INV = 0x1d2f5ccd79a995c7

// 521-bit unsigned integer (9 x 64-bit little-endian limbs)
struct U521, layout=c
	v: u64[9]
end
assert U521.SIZE == 72
assert U521.v == 0

// Projective point (X : Y : Z) in Montgomery domain mod p (infinity = (0 : R : 0))
struct P521Point, layout=c
	x: U521
	y: U521
	z: U521
end
assert P521Point.SIZE == 216
assert P521Point.x == 0
assert P521Point.y == 72
assert P521Point.z == 144

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public NIST P-521 ECDH & ECDSA API ----

// hydro: function pubkey(pub133: *u8, priv66: *const u8): bool
contract pubkey
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end

// hydro: function shared_secret(shared66: *u8, priv66: *const u8, peer_pub133: *const u8): bool
contract shared_secret
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end

// hydro: function sign_k(sig132: *u8, hash66: *const u8, priv66: *const u8, k66: *const u8): bool
contract sign_k
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2880
	stack_net 0
end

// hydro: function verify(pub133: *const u8, hash66: *const u8, sig132: *const u8): bool
contract verify
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3200
	stack_net 0
end

// ---- Internal 521-bit, Montgomery & Point Arithmetic Contracts ----

contract _u521_zero
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u521_copy
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u521_from_be
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u521_to_be
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u521_is_zero
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u521_cmp_lt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u521_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u521_cswap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

contract _u521_mod_add
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _u521_mod_sub
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _u521_mont_mul
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _u521_mont_pow
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract _point_cswap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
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
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _point_add
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1088
	stack_net 0
end

contract _point_double
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract _point_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1792
	stack_net 0
end

contract _point_decode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1088
	stack_net 0
end

contract _point_to_affine
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// ============================================================================
// Read-Only Constants (region rodata)
// ============================================================================

region rodata, align=8

// Prime modulus p = 2^521 - 1
// Montgomery context layout at _p521_p / _p521_n (224 contiguous bytes):
//   +0..+71:    mod (9 x u64)
//   +72..+143:  mont_one (R mod M, 9 x u64)
//   +144..+151: m0inv (-M[0]^-1 mod 2^64)
//   +152..+223: r2 (R^2 mod M, 9 x u64)
// Kept unlabeled internally so dead-code pruning treats each block atomically.
_p521_p:
	qword 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0x00000000000001ff
	qword 0x0080000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
	qword _P_M0INV
	qword 0x0000000000000000, 0x0000400000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
	assert $ - _p521_p == 224
	_p521_p_r = _p521_p + 72
	_p521_p_r2 = _p521_p + 152
_p521_p_m2:
	qword 0xfffffffffffffffd, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0x00000000000001ff
_p521_b_mont:
	qword 0x8014654fae586387, 0x78f7a28fea35a81f, 0x839ab9efc41e961a, 0xbd8b29605e9dd8df, 0xf0ab0c9ca8f63f49, 0xf9dc5a44c8c77884, 0x77516d392dccd98a, 0x0fc94d10d05b42a0, 0x000000000000004d
_p521_gx_mont:
	qword 0xb331a16381adc101, 0x4dfcbf3f18e172de, 0x6f19a459e0c2b521, 0x947f0ee093d17fd4, 0xdd50a5af3bf7f3ac, 0x90fc1457b035a69e, 0x214e32409c829fda, 0xe6cf1f65b311cada, 0x0000000000000074
_p521_gy_mont:
	qword 0x28460e4a5a9e268e, 0x20445f4a3b4fe8b3, 0xb09a9e3843513961, 0x2062a85c809fd683, 0x164bf7394caf7a13, 0x340bd7de8b939f33, 0xeccc7aa224abcda2, 0x022e452fda163e8d, 0x00000000000001e0

	// Group order n (224 contiguous bytes)
_p521_n:
	qword 0xbb6fb71e91386409, 0x3bb5c9b8899c47ae, 0x7fcc0148f709a5d0, 0x51868783bf2f966b, 0xfffffffffffffffa, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0x00000000000001ff
	qword 0xfb80000000000000, 0x28a2482470b763cd, 0x17e2251b23bb31dc, 0xca4019ff5b847b2d, 0x02d73cbc3e206834, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
	qword _N_M0INV
	qword 0x137cd04dcf15dd04, 0xf707badce5547ea3, 0x12a78d38794573ff, 0xd3721ef557f75e06, 0xdd6e23d82e49c7db, 0xcff3d142b7756e3e, 0x5bcc6d61a8e567bc, 0x2d8e03d1492d0d45, 0x000000000000003d
	assert $ - _p521_n == 224
	_p521_n_r = _p521_n + 72
	_p521_n_r2 = _p521_n + 152
_p521_n_m2:
	qword 0xbb6fb71e91386407, 0x3bb5c9b8899c47ae, 0x7fcc0148f709a5d0, 0x51868783bf2f966b, 0xfffffffffffffffa, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0x00000000000001ff

_p521_one:
	qword 0x0000000000000001, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
end

// ============================================================================
// Implementation (region text)
// ============================================================================

region text, align=16

// ---- _u521_zero(out: *U521) ----
align 4
_u521_zero:
	do
		let out @ abi.arg0, z @ abi.t0, idx @ abi.t1
		z = 0
		idx = 0
		while idx <u 72 do
			mem64[out + idx] = z
			idx += 8
		end
		ret
	end

// ---- _u521_copy(out: *U521, a: *const U521) ----
align 4
_u521_copy:
	do
		let out @ abi.arg0, pa @ abi.arg1, val @ abi.t0, idx @ abi.t1
		idx = 0
		while idx <u 72 do
			val = mem64[pa + idx]
			mem64[out + idx] = val
			idx += 8
		end
		ret
	end

// ---- _u521_from_be(out: *U521, in66: *const u8) ----
align 4
_u521_from_be:
	do
		let out @ abi.arg0, in66 @ abi.arg1, idx @ abi.arg2
		let wa @ abi.t0, wb @ abi.t1

		// Top 2 bytes -> limb 8
		wa = mem8[in66 + 0]
		wa <<= 8
		wb = mem8[in66 + 1]
		wa |= wb
		mem64[out + 64] = wa

		// Remaining 64 bytes -> limbs 7..0
		idx = 0
		while idx <u 64 do
			wb = 58
			wb -= idx
			wa = mem64[in66 + wb]
			if_arch aarch64
				rev @wa, @wa
			elseif_arch x86
				bswap @wa
			end
			mem64[out + idx] = wa
			idx += 8
		end
		ret
	end

// ---- _u521_to_be(out66: *u8, a: *const U521) ----
align 4
_u521_to_be:
	do
		let out66 @ abi.arg0, pa @ abi.arg1, idx @ abi.arg2
		let wa @ abi.t0, wb @ abi.t1

		// Limb 8 -> top 2 bytes
		wa = mem64[pa + 64]
		wb = wa
		wb >>= 8
		mem8[out66 + 0] = wb
		mem8[out66 + 1] = wa

		// Limbs 7..0 -> bytes 2..65
		idx = 0
		while idx <u 64 do
			wa = mem64[pa + idx]
			if_arch aarch64
				rev @wa, @wa
			elseif_arch x86
				bswap @wa
			end
			wb = 58
			wb -= idx
			mem64[out66 + wb] = wa
			idx += 8
		end
		ret
	end

// ---- _u521_is_zero(a: *const U521): bool ----
align 4
_u521_is_zero:
	do
		let pa @ abi.arg0, idx @ abi.arg1, rv @ abi.ret0
		let acc @ abi.t0, val @ abi.t1
		acc = 0
		idx = 0
		while idx <u 72 do
			val = mem64[pa + idx]
			acc |= val
			idx += 8
		end
		val = acc
		val = -val
		acc |= val
		acc >>= 63
		acc ~= 1
		rv = acc
		ret
	end

// ---- _u521_cmp_lt(a: *const U521, b: *const U521): bool ----
align 4
_u521_cmp_lt:
	do
		let pa @ abi.arg0, pb @ abi.arg1, rv @ abi.ret0
		let va @ abi.t0, vb @ abi.t1

		va = mem64[pa + 0]
		vb = mem64[pb + 0]
		if_arch aarch64
			subs @va, @va, @vb
		elseif_arch x86
			sub @va, @vb
		end

		va = mem64[pa + 8]
		vb = mem64[pb + 8]
		if_arch aarch64
			sbcs @va, @va, @vb
		elseif_arch x86
			sbb @va, @vb
		end

		va = mem64[pa + 16]
		vb = mem64[pb + 16]
		if_arch aarch64
			sbcs @va, @va, @vb
		elseif_arch x86
			sbb @va, @vb
		end

		va = mem64[pa + 24]
		vb = mem64[pb + 24]
		if_arch aarch64
			sbcs @va, @va, @vb
		elseif_arch x86
			sbb @va, @vb
		end

		va = mem64[pa + 32]
		vb = mem64[pb + 32]
		if_arch aarch64
			sbcs @va, @va, @vb
		elseif_arch x86
			sbb @va, @vb
		end

		va = mem64[pa + 40]
		vb = mem64[pb + 40]
		if_arch aarch64
			sbcs @va, @va, @vb
		elseif_arch x86
			sbb @va, @vb
		end

		va = mem64[pa + 48]
		vb = mem64[pb + 48]
		if_arch aarch64
			sbcs @va, @va, @vb
		elseif_arch x86
			sbb @va, @vb
		end

		va = mem64[pa + 56]
		vb = mem64[pb + 56]
		if_arch aarch64
			sbcs @va, @va, @vb
		elseif_arch x86
			sbb @va, @vb
		end

		va = mem64[pa + 64]
		vb = mem64[pb + 64]
		if_arch aarch64
			sbcs @va, @va, @vb
			sbc @va, xzr, xzr
		elseif_arch x86
			sbb @va, @vb
			sbb @va, @va
		end

		va &= 1
		rv = va
		ret
	end

// ---- _u521_eq(a: *const U521, b: *const U521): bool ----
align 4
_u521_eq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, rv @ abi.ret0
		let acc @ abi.arg2, idx @ abi.arg3, va @ abi.t0, vb @ abi.t1

		acc = 0
		idx = 0
		while idx <u 72 do
			va = mem64[pa + idx]
			vb = mem64[pb + idx]
			va ~= vb
			acc |= va
			idx += 8
		end

		va = acc
		va = -va
		acc |= va
		acc >>= 63
		acc ~= 1
		rv = acc
		ret
	end

// ---- _u521_cswap(a: *U521, b: *U521, cond: u64) ----
align 4
_u521_cswap:
	do
		let pa @ abi.arg0, pb @ abi.arg1, cond @ abi.arg2
		let mask @ abi.arg3, va @ abi.t0, vb @ abi.t1
		let idx @ abi.s0
		frame save abi.s0, align 16
			mask = cond
			mask = -mask

			idx = 0
			while idx <u 72 do
				va = mem64[pa + idx]
				vb = mem64[pb + idx]
				cond = va
				cond ~= vb
				cond &= mask
				va ~= cond
				vb ~= cond
				mem64[pa + idx] = va
				mem64[pb + idx] = vb
				idx += 8
			end
		end
		ret
	end

// ---- _u521_mod_add(out: *U521, a: *const U521, b: *const U521, mod_ptr: *const U521) ----
align 4
_u521_mod_add:
	do
		let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let carry @ abi.s0, mask @ abi.s1, idx @ abi.s2, sm_ptr @ abi.s3, df_ptr @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sm: u64[9], df: u64[9]), align 16
			t0 = mem64[pa + 0]
			t1 = mem64[pb + 0]
			if_arch aarch64
				adds @t0, @t0, @t1
			elseif_arch x86
				add @t0, @t1
			end
			mem64[stack + frame.sm + 0] = t0

			t0 = mem64[pa + 8]
			t1 = mem64[pb + 8]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[stack + frame.sm + 8] = t0

			t0 = mem64[pa + 16]
			t1 = mem64[pb + 16]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[stack + frame.sm + 16] = t0

			t0 = mem64[pa + 24]
			t1 = mem64[pb + 24]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[stack + frame.sm + 24] = t0

			t0 = mem64[pa + 32]
			t1 = mem64[pb + 32]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[stack + frame.sm + 32] = t0

			t0 = mem64[pa + 40]
			t1 = mem64[pb + 40]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[stack + frame.sm + 40] = t0

			t0 = mem64[pa + 48]
			t1 = mem64[pb + 48]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[stack + frame.sm + 48] = t0

			t0 = mem64[pa + 56]
			t1 = mem64[pb + 56]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[stack + frame.sm + 56] = t0

			t0 = mem64[pa + 64]
			t1 = mem64[pb + 64]
			if_arch aarch64
				adcs @t0, @t0, @t1
				adc @carry, xzr, xzr
			elseif_arch x86
				adc @t0, @t1
				mov @carry, 0
				adc @carry, 0
			end
			mem64[stack + frame.sm + 64] = t0

			t0 = mem64[stack + frame.sm + 0]
			t1 = mem64[pm + 0]
			if_arch aarch64
				subs @t0, @t0, @t1
			elseif_arch x86
				sub @t0, @t1
			end
			mem64[stack + frame.df + 0] = t0

			t0 = mem64[stack + frame.sm + 8]
			t1 = mem64[pm + 8]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 8] = t0

			t0 = mem64[stack + frame.sm + 16]
			t1 = mem64[pm + 16]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 16] = t0

			t0 = mem64[stack + frame.sm + 24]
			t1 = mem64[pm + 24]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 24] = t0

			t0 = mem64[stack + frame.sm + 32]
			t1 = mem64[pm + 32]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 32] = t0

			t0 = mem64[stack + frame.sm + 40]
			t1 = mem64[pm + 40]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 40] = t0

			t0 = mem64[stack + frame.sm + 48]
			t1 = mem64[pm + 48]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 48] = t0

			t0 = mem64[stack + frame.sm + 56]
			t1 = mem64[pm + 56]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 56] = t0

			t0 = mem64[stack + frame.sm + 64]
			t1 = mem64[pm + 64]
			if_arch aarch64
				sbcs @t0, @t0, @t1
				sbcs @carry, @carry, xzr
				sbc @mask, xzr, xzr
			elseif_arch x86
				sbb @t0, @t1
				sbb @carry, 0
				sbb @mask, @mask
			end
			mem64[stack + frame.df + 64] = t0

			addr_stack @sm_ptr, frame.sm
			addr_stack @df_ptr, frame.df
			idx = 0
			while idx <u 72 do
				t0 = mem64[sm_ptr + idx]
				t1 = mem64[df_ptr + idx]
				t0 ~= t1
				t0 &= mask
				t1 ~= t0
				mem64[out + idx] = t1
				idx += 8
			end
		end
		ret
	end

// ---- _u521_mod_sub(out: *U521, a: *const U521, b: *const U521, mod_ptr: *const U521) ----
align 4
_u521_mod_sub:
	do
		let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let mask @ abi.s0, idx @ abi.s1
		frame save abi.s0, abi.s1, locals(df: u64[9]), align 16
			t0 = mem64[pa + 0]
			t1 = mem64[pb + 0]
			if_arch aarch64
				subs @t0, @t0, @t1
			elseif_arch x86
				sub @t0, @t1
			end
			mem64[stack + frame.df + 0] = t0

			t0 = mem64[pa + 8]
			t1 = mem64[pb + 8]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 8] = t0

			t0 = mem64[pa + 16]
			t1 = mem64[pb + 16]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 16] = t0

			t0 = mem64[pa + 24]
			t1 = mem64[pb + 24]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 24] = t0

			t0 = mem64[pa + 32]
			t1 = mem64[pb + 32]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 32] = t0

			t0 = mem64[pa + 40]
			t1 = mem64[pb + 40]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 40] = t0

			t0 = mem64[pa + 48]
			t1 = mem64[pb + 48]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 48] = t0

			t0 = mem64[pa + 56]
			t1 = mem64[pb + 56]
			if_arch aarch64
				sbcs @t0, @t0, @t1
			elseif_arch x86
				sbb @t0, @t1
			end
			mem64[stack + frame.df + 56] = t0

			t0 = mem64[pa + 64]
			t1 = mem64[pb + 64]
			if_arch aarch64
				sbcs @t0, @t0, @t1
				sbc @mask, xzr, xzr
			elseif_arch x86
				sbb @t0, @t1
				sbb @mask, @mask
			end
			mem64[stack + frame.df + 64] = t0

			idx = 0
			while idx <u 72 do
				t0 = mem64[pm + idx]
				t0 &= mask
				mem64[out + idx] = t0
				idx += 8
			end

			t0 = mem64[stack + frame.df + 0]
			t1 = mem64[out + 0]
			if_arch aarch64
				adds @t0, @t0, @t1
			elseif_arch x86
				add @t0, @t1
			end
			mem64[out + 0] = t0

			t0 = mem64[stack + frame.df + 8]
			t1 = mem64[out + 8]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 8] = t0

			t0 = mem64[stack + frame.df + 16]
			t1 = mem64[out + 16]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 16] = t0

			t0 = mem64[stack + frame.df + 24]
			t1 = mem64[out + 24]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 24] = t0

			t0 = mem64[stack + frame.df + 32]
			t1 = mem64[out + 32]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 32] = t0

			t0 = mem64[stack + frame.df + 40]
			t1 = mem64[out + 40]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 40] = t0

			t0 = mem64[stack + frame.df + 48]
			t1 = mem64[out + 48]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 48] = t0

			t0 = mem64[stack + frame.df + 56]
			t1 = mem64[out + 56]
			if_arch aarch64
				adcs @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 56] = t0

			t0 = mem64[stack + frame.df + 64]
			t1 = mem64[out + 64]
			if_arch aarch64
				adc @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 64] = t0
		end
		ret
	end

// ---- _u521_mont_mul(out: *U521, a: *const U521, b: *const U521, mod_ctx: *const u64) ----
// mod_ctx layout: +0 mod (U521), +72 mont_one (U521), +144 m0inv (u64).
// Constant-time 9x64-bit CIOS Montgomery multiplication: out = a * b * 2^-576 mod M.
align 4
_u521_mont_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ai @ abi.arg0, lo @ abi.arg1, hi @ abi.arg2, j_off @ abi.arg3
		let vx @ abi.t0, tj @ abi.t1
		let a_s @ abi.s0, b_s @ abi.s1, m_s @ abi.s2, carry @ abi.s3, t_ptr @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(t_loc: u64[10], d_loc: u64[9], out_s: u64, t10_s: u64, m0_loc: u64, i_off: u64), align 16
			mem64[stack + frame.out_s] = a0
			a_s = a1
			b_s = a2
			m_s = a3
			vx = mem64[a3 + 144]
			mem64[stack + frame.m0_loc] = vx

			addr_stack @t_ptr, frame.t_loc
			vx = 0
			j_off = 0
			while j_off <u 80 do
				mem64[t_ptr + j_off] = vx
				j_off += 8
			end

			mem64[stack + frame.i_off] = vx
			while vx <u 72 do
				ai = mem64[a_s + vx]
				carry = 0
				j_off = 0
				while j_off <u 72 do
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

				vx = mem64[stack + frame.t_loc + 72]
				if_arch aarch64
					adds @vx, @vx, @carry
					adc @lo, xzr, xzr
				elseif_arch x86
					add @vx, @carry
					mov @lo, 0
					adc @lo, 0
				end
				mem64[stack + frame.t_loc + 72] = vx
				mem64[stack + frame.t10_s] = lo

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
				while j_off <u 72 do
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

				vx = mem64[stack + frame.t_loc + 72]
				if_arch aarch64
					adds @vx, @vx, @carry
					adc @lo, xzr, xzr
				elseif_arch x86
					add @vx, @carry
					mov @lo, 0
					adc @lo, 0
				end
				mem64[stack + frame.t_loc + 64] = vx
				tj = mem64[stack + frame.t10_s]
				tj += lo
				mem64[stack + frame.t_loc + 72] = tj

				vx = mem64[stack + frame.i_off]
				vx += 8
				mem64[stack + frame.i_off] = vx
			end

			// Constant-time conditional subtract M
			lo = mem64[stack + frame.t_loc + 0]
			vx = mem64[m_s + 0]
			if_arch aarch64
				subs @lo, @lo, @vx
			elseif_arch x86
				sub @lo, @vx
			end
			mem64[stack + frame.d_loc + 0] = lo

			lo = mem64[stack + frame.t_loc + 8]
			vx = mem64[m_s + 8]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 8] = lo

			lo = mem64[stack + frame.t_loc + 16]
			vx = mem64[m_s + 16]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 16] = lo

			lo = mem64[stack + frame.t_loc + 24]
			vx = mem64[m_s + 24]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 24] = lo

			lo = mem64[stack + frame.t_loc + 32]
			vx = mem64[m_s + 32]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 32] = lo

			lo = mem64[stack + frame.t_loc + 40]
			vx = mem64[m_s + 40]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 40] = lo

			lo = mem64[stack + frame.t_loc + 48]
			vx = mem64[m_s + 48]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 48] = lo

			lo = mem64[stack + frame.t_loc + 56]
			vx = mem64[m_s + 56]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 56] = lo

			lo = mem64[stack + frame.t_loc + 64]
			vx = mem64[m_s + 64]
			if_arch aarch64
				sbcs @lo, @lo, @vx
			elseif_arch x86
				sbb @lo, @vx
			end
			mem64[stack + frame.d_loc + 64] = lo

			vx = mem64[stack + frame.t_loc + 72]
			if_arch aarch64
				sbcs @vx, @vx, xzr
				sbc @carry, xzr, xzr
			elseif_arch x86
				sbb @vx, 0
				sbb @carry, @carry
			end

			a_s = mem64[stack + frame.out_s]
			j_off = 0
			while j_off <u 72 do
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

// ---- _u521_mont_pow(out: *U521, base: *const U521, exp: *const U521, mod_ctx: *const u64) ----
// Constant-time 521-bit modular exponentiation in Montgomery domain.
align 4
_u521_mont_pow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, exp_s @ abi.s1, mod_s @ abi.s2, limb_i @ abi.s3, bit_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: U521, b_loc: U521, prod: U521, cur_w: u64), align 16
			out_s = a0
			exp_s = a2
			mod_s = a3

			addr_stack @a0, frame.b_loc
			invoke _u521_copy

			addr_stack @a0, frame.acc
			a1 = mod_s
			a1 += 72
			invoke _u521_copy

			// Limb 8 has only 9 active bits (bits 520..512); shift left by 55
			limb_i = 9
			while limb_i ~= 0 do
				limb_i -= 1
				t0 = limb_i
				t0 <<= 3
				t1 = mem64[exp_s + t0]
				if limb_i == 8 then
					t1 <<= 55
					bit_i = 9
				else
					bit_i = 64
				end
				mem64[stack + frame.cur_w] = t1
				while bit_i ~= 0 do
					addr_stack @a0, frame.acc
					addr_stack @a1, frame.acc
					addr_stack @a2, frame.acc
					a3 = mod_s
					invoke _u521_mont_mul

					addr_stack @a0, frame.prod
					addr_stack @a1, frame.acc
					addr_stack @a2, frame.b_loc
					a3 = mod_s
					invoke _u521_mont_mul

					t0 = mem64[stack + frame.cur_w]
					t1 = t0
					t1 >>= 63
					t0 <<= 1
					mem64[stack + frame.cur_w] = t0

					addr_stack @a0, frame.acc
					addr_stack @a1, frame.prod
					a2 = t1
					invoke _u521_cswap

					bit_i -= 1
				end
			end

			a0 = out_s
			addr_stack @a1, frame.acc
			invoke _u521_copy
		end
		ret
	end

// ---- _point_cswap(p: *P521Point, q: *P521Point, cond: u64) ----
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
			invoke _u521_cswap

			a0 = p_s
			a0 += 72
			a1 = q_s
			a1 += 72
			a2 = c_s
			invoke _u521_cswap

			a0 = p_s
			a0 += 144
			a1 = q_s
			a1 += 144
			a2 = c_s
			invoke _u521_cswap
		end
		ret
	end

// ---- _point_set_inf(p: *P521Point) ----
align 4
_point_set_inf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let p_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			p_s = a0
			invoke _u521_zero
			a0 = p_s
			a0 += 72
			addr @a1, _p521_p_r
			invoke _u521_copy
			a0 = p_s
			a0 += 144
			invoke _u521_zero
		end
		ret
	end

// ---- _point_load_gen(out: *P521Point) ----
align 4
_point_load_gen:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let out_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			out_s = a0
			addr @a1, _p521_gx_mont
			invoke _u521_copy
			a0 = out_s
			a0 += 72
			addr @a1, _p521_gy_mont
			invoke _u521_copy
			a0 = out_s
			a0 += 144
			addr @a1, _p521_p_r
			invoke _u521_copy
		end
		ret
	end

// ---- _point_add(out: *P521Point, p: *const P521Point, q: *const P521Point) ----
// Renes-Costello-Batina (2015) Algorithm 4: complete projective addition for a = -3.
align 4
_point_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, p_s @ abi.s1, q_s @ abi.s2, mod_s @ abi.s3, bm_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wt0: U521, wt1: U521, wt2: U521, wt3: U521, wt4: U521, rx: U521, ry: U521, rz: U521), align 16
			out_s = a0
			p_s = a1
			q_s = a2
			addr @mod_s, _p521_p
			addr @bm_s, _p521_b_mont

			addr_stack @a0, frame.wt0
			a1 = p_s
			a2 = q_s
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt1
			a1 = p_s
			a1 += 72
			a2 = q_s
			a2 += 72
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt2
			a1 = p_s
			a1 += 144
			a2 = q_s
			a2 += 144
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt3
			a1 = p_s
			a2 = p_s
			a2 += 72
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt4
			a1 = q_s
			a2 = q_s
			a2 += 72
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt4
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt4
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt1
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt4
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.wt4
			a1 = p_s
			a1 += 72
			a2 = p_s
			a2 += 144
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rx
			a1 = q_s
			a1 += 72
			a2 = q_s
			a2 += 144
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt4
			addr_stack @a1, frame.wt4
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt4
			addr_stack @a1, frame.wt4
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rx
			a1 = p_s
			a2 = p_s
			a2 += 144
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			a1 = q_s
			a2 = q_s
			a2 += 144
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rz
			a1 = bm_s
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			a1 = bm_s
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.wt2
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt2
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.wt4
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt2
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.wt1
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.wt4
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt1
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.wt1
			a3 = mod_s
			invoke _u521_mod_add

			a0 = out_s
			addr_stack @a1, frame.rx
			invoke _u521_copy
			a0 = out_s
			a0 += 72
			addr_stack @a1, frame.ry
			invoke _u521_copy
			a0 = out_s
			a0 += 144
			addr_stack @a1, frame.rz
			invoke _u521_copy
		end
		ret
	end

// ---- _point_double(out: *P521Point, p: *const P521Point) ----
// Renes-Costello-Batina (2015) Algorithm 6: complete projective doubling for a = -3.
align 4
_point_double:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, p_s @ abi.s1, mod_s @ abi.s2, bm_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(wt0: U521, wt1: U521, wt2: U521, wt3: U521, rx: U521, ry: U521, rz: U521), align 16
			out_s = a0
			p_s = a1
			addr @mod_s, _p521_p
			addr @bm_s, _p521_b_mont

			addr_stack @a0, frame.wt0
			a1 = p_s
			a2 = p_s
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt1
			a1 = p_s
			a1 += 72
			a2 = a1
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt2
			a1 = p_s
			a1 += 144
			a2 = a1
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt3
			a1 = p_s
			a2 = p_s
			a2 += 72
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt3
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rz
			a1 = p_s
			a2 = p_s
			a2 += 144
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			a1 = bm_s
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.wt1
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.wt3
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.wt2
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt2
			addr_stack @a1, frame.wt2
			addr_stack @a2, frame.wt3
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rz
			a1 = bm_s
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.wt3
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt3
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt3
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt2
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.ry
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.wt0
			a1 = p_s
			a1 += 72
			a2 = p_s
			a2 += 144
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.wt0
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt0
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_sub

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.wt0
			addr_stack @a2, frame.wt1
			a3 = mod_s
			invoke _u521_mont_mul

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_add

			addr_stack @a0, frame.rz
			addr_stack @a1, frame.rz
			addr_stack @a2, frame.rz
			a3 = mod_s
			invoke _u521_mod_add

			a0 = out_s
			addr_stack @a1, frame.rx
			invoke _u521_copy
			a0 = out_s
			a0 += 72
			addr_stack @a1, frame.ry
			invoke _u521_copy
			a0 = out_s
			a0 += 144
			addr_stack @a1, frame.rz
			invoke _u521_copy
		end
		ret
	end

// ---- _point_mul(out: *P521Point, scalar: *const U521, base: *const P521Point) ----
// Constant-time 521-bit Montgomery ladder.
align 4
_point_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, k_s @ abi.s1, limb_i @ abi.s2, bit_i @ abi.s3, bit_val @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r0_pt: P521Point, r1_pt: P521Point, cur_w: u64), align 16
			out_s = a0
			k_s = a1

			bit_val = a2
			addr_stack @a0, frame.r1_pt
			a1 = bit_val
			invoke _u521_copy
			addr_stack @a0, frame.r1_pt
			a0 += 72
			a1 = bit_val
			a1 += 72
			invoke _u521_copy
			addr_stack @a0, frame.r1_pt
			a0 += 144
			a1 = bit_val
			a1 += 144
			invoke _u521_copy

			addr_stack @a0, frame.r0_pt
			invoke _point_set_inf

			limb_i = 9
			while limb_i ~= 0 do
				limb_i -= 1
				t0 = limb_i
				t0 <<= 3
				t1 = mem64[k_s + t0]
				if limb_i == 8 then
					t1 <<= 55
					bit_i = 9
				else
					bit_i = 64
				end
				mem64[stack + frame.cur_w] = t1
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
			invoke _u521_copy
			a0 = out_s
			a0 += 72
			addr_stack @a1, frame.r0_pt
			a1 += 72
			invoke _u521_copy
			a0 = out_s
			a0 += 144
			addr_stack @a1, frame.r0_pt
			a1 += 144
			invoke _u521_copy

			// Scrub ladder state
			addr_stack @a0, frame.r0_pt
			invoke _u521_zero
			addr_stack @a0, frame.r0_pt
			a0 += 72
			invoke _u521_zero
			addr_stack @a0, frame.r0_pt
			a0 += 144
			invoke _u521_zero
			addr_stack @a0, frame.r1_pt
			invoke _u521_zero
			addr_stack @a0, frame.r1_pt
			a0 += 72
			invoke _u521_zero
			addr_stack @a0, frame.r1_pt
			a0 += 144
			invoke _u521_zero
		end
		ret
	end

// ---- _point_decode(out_pt: *P521Point, in133: *const u8): bool ----
// Decodes uncompressed SEC1 133B point (0x04 || x(66) || y(66)) and checks y^2 == x^3 - 3x + b.
align 4
_point_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let pt_s @ abi.s0, in_s @ abi.s1, mod_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(xn: U521, yn: U521, xm: U521, ym: U521, lhs: U521, rhs: U521, tmp: U521), align 16
			pt_s = a0
			in_s = a1
			addr @mod_s, _p521_p

			t0 = mem8[in_s + 0]
			if t0 ~= 4 then
				rv = 0
			else
				addr_stack @a0, frame.xn
				a1 = in_s
				a1 += 1
				invoke _u521_from_be

				addr_stack @a0, frame.yn
				a1 = in_s
				a1 += 67
				invoke _u521_from_be

				addr_stack @a0, frame.xn
				a1 = mod_s
				invoke _u521_cmp_lt
				if rv == 0 then
					rv = 0
				else
					addr_stack @a0, frame.yn
					a1 = mod_s
					invoke _u521_cmp_lt
					if rv == 0 then
						rv = 0
					else
						addr_stack @a0, frame.xm
						addr_stack @a1, frame.xn
						addr @a2, _p521_p_r2
						a3 = mod_s
						invoke _u521_mont_mul

						addr_stack @a0, frame.ym
						addr_stack @a1, frame.yn
						addr @a2, _p521_p_r2
						a3 = mod_s
						invoke _u521_mont_mul

						// lhs = ym^2
						addr_stack @a0, frame.lhs
						addr_stack @a1, frame.ym
						addr_stack @a2, frame.ym
						a3 = mod_s
						invoke _u521_mont_mul

						// rhs = xm^3 - 3*xm + b
						addr_stack @a0, frame.rhs
						addr_stack @a1, frame.xm
						addr_stack @a2, frame.xm
						a3 = mod_s
						invoke _u521_mont_mul

						addr_stack @a0, frame.rhs
						addr_stack @a1, frame.rhs
						addr_stack @a2, frame.xm
						a3 = mod_s
						invoke _u521_mont_mul

						addr_stack @a0, frame.tmp
						addr_stack @a1, frame.xm
						addr_stack @a2, frame.xm
						a3 = mod_s
						invoke _u521_mod_add

						addr_stack @a0, frame.tmp
						addr_stack @a1, frame.tmp
						addr_stack @a2, frame.xm
						a3 = mod_s
						invoke _u521_mod_add

						addr_stack @a0, frame.rhs
						addr_stack @a1, frame.rhs
						addr_stack @a2, frame.tmp
						a3 = mod_s
						invoke _u521_mod_sub

						addr_stack @a0, frame.rhs
						addr_stack @a1, frame.rhs
						addr @a2, _p521_b_mont
						a3 = mod_s
						invoke _u521_mod_add

						addr_stack @a0, frame.lhs
						addr_stack @a1, frame.rhs
						invoke _u521_eq
						if rv ~= 0 then
							a0 = pt_s
							addr_stack @a1, frame.xm
							invoke _u521_copy
							a0 = pt_s
							a0 += 72
							addr_stack @a1, frame.ym
							invoke _u521_copy
							a0 = pt_s
							a0 += 144
							addr @a1, _p521_p_r
							invoke _u521_copy
							rv = 1
						else
							rv = 0
						end
					end
				end
			end
		end
		ret
	end

// ---- _point_to_affine(x_out: *U521, y_out: *U521, p: *const P521Point): bool ----
align 4
_point_to_affine:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let x_s @ abi.s0, y_s @ abi.s1, p_s @ abi.s2, mod_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(zinv: U521, tmp: U521), align 16
			x_s = a0
			y_s = a1
			p_s = a2
			addr @mod_s, _p521_p

			a0 = p_s
			a0 += 144
			invoke _u521_is_zero
			if rv ~= 0 then
				rv = 0
			else
				addr_stack @a0, frame.zinv
				a1 = p_s
				a1 += 144
				addr @a2, _p521_p_m2
				a3 = mod_s
				invoke _u521_mont_pow

				addr_stack @a0, frame.tmp
				a1 = p_s
				addr_stack @a2, frame.zinv
				a3 = mod_s
				invoke _u521_mont_mul

				a0 = x_s
				addr_stack @a1, frame.tmp
				addr @a2, _p521_one
				a3 = mod_s
				invoke _u521_mont_mul

				addr_stack @a0, frame.tmp
				a1 = p_s
				a1 += 72
				addr_stack @a2, frame.zinv
				a3 = mod_s
				invoke _u521_mont_mul

				a0 = y_s
				addr_stack @a1, frame.tmp
				addr @a2, _p521_one
				a3 = mod_s
				invoke _u521_mont_mul

				addr_stack @a0, frame.zinv
				invoke _u521_zero
				addr_stack @a0, frame.tmp
				invoke _u521_zero
				rv = 1
			end
		end
		ret
	end

// ============================================================================
// Public API: NIST P-521 ECDH & ECDSA
// ============================================================================

// ---- pubkey(pub133: *u8, priv66: *const u8): bool ----
align 4
pubkey:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let out_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(k: U521, gen_pt: P521Point, res_pt: P521Point, ax: U521, ay: U521), align 16
			out_s = a0
			ok_s = 0

			addr_stack @a0, frame.k
			invoke _u521_from_be

			addr_stack @a0, frame.k
			invoke _u521_is_zero
			if rv == 0 then
				addr_stack @a0, frame.k
				addr @a1, _p521_n
				invoke _u521_cmp_lt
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
						invoke _u521_to_be
						a0 = out_s
						a0 += 67
						addr_stack @a1, frame.ay
						invoke _u521_to_be
						ok_s = 1
					end
				end
			end

			addr_stack @a0, frame.k
			invoke _u521_zero
			addr_stack @a0, frame.res_pt
			invoke _u521_zero
			addr_stack @a0, frame.res_pt
			a0 += 72
			invoke _u521_zero
			addr_stack @a0, frame.res_pt
			a0 += 144
			invoke _u521_zero
			addr_stack @a0, frame.ax
			invoke _u521_zero
			addr_stack @a0, frame.ay
			invoke _u521_zero
			rv = ok_s
		end
		ret
	end

// ---- shared_secret(shared66: *u8, priv66: *const u8, peer_pub133: *const u8): bool ----
align 4
shared_secret:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0
		let out_s @ abi.s0, peer_s @ abi.s1, ok_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(k: U521, peer_pt: P521Point, res_pt: P521Point, ax: U521, ay: U521), align 16
			out_s = a0
			peer_s = a2
			ok_s = 0

			addr_stack @a0, frame.k
			invoke _u521_from_be

			addr_stack @a0, frame.k
			invoke _u521_is_zero
			if rv == 0 then
				addr_stack @a0, frame.k
				addr @a1, _p521_n
				invoke _u521_cmp_lt
				if rv ~= 0 then
					addr_stack @a0, frame.peer_pt
					a1 = peer_s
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
							invoke _u521_to_be
							ok_s = 1
						end
					end
				end
			end

			addr_stack @a0, frame.k
			invoke _u521_zero
			addr_stack @a0, frame.res_pt
			invoke _u521_zero
			addr_stack @a0, frame.res_pt
			a0 += 72
			invoke _u521_zero
			addr_stack @a0, frame.res_pt
			a0 += 144
			invoke _u521_zero
			addr_stack @a0, frame.ax
			invoke _u521_zero
			addr_stack @a0, frame.ay
			invoke _u521_zero
			rv = ok_s
		end
		ret
	end

// ---- sign_k(sig132: *u8, hash66: *const u8, priv66: *const u8, k66: *const u8): bool ----
align 4
sign_k:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let sig_s @ abi.s0, hash_s @ abi.s1, priv_s @ abi.s2, modn_s @ abi.s3, ok_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d: U521, k: U521, z: U521, r: U521, sv: U521, tmp: U521, gen_pt: P521Point, r_pt: P521Point), align 16
			sig_s = a0
			hash_s = a1
			priv_s = a2
			addr @modn_s, _p521_n
			ok_s = 0

			addr_stack @a0, frame.k
			a1 = a3
			invoke _u521_from_be

			addr_stack @a0, frame.d
			a1 = priv_s
			invoke _u521_from_be

			addr_stack @a0, frame.d
			invoke _u521_is_zero
			if rv == 0 then
				addr_stack @a0, frame.d
				a1 = modn_s
				invoke _u521_cmp_lt
				if rv ~= 0 then
					addr_stack @a0, frame.k
					invoke _u521_is_zero
					if rv == 0 then
						addr_stack @a0, frame.k
						a1 = modn_s
						invoke _u521_cmp_lt
						if rv ~= 0 then
							addr_stack @a0, frame.gen_pt
							invoke _point_load_gen
							addr_stack @a0, frame.r_pt
							addr_stack @a1, frame.k
							addr_stack @a2, frame.gen_pt
							invoke _point_mul

							addr_stack @a0, frame.r
							addr_stack @a1, frame.tmp
							addr_stack @a2, frame.r_pt
							invoke _point_to_affine
							if rv ~= 0 then
								// r = R.x mod n via mont_mul(r, r, n_r, n)
								addr_stack @a0, frame.r
								addr_stack @a1, frame.r
								addr @a2, _p521_n_r
								a3 = modn_s
								invoke _u521_mont_mul

								addr_stack @a0, frame.r
								invoke _u521_is_zero
								if rv == 0 then
									// z = hash66 mod n via mont_mul(z, z, n_r, n)
									addr_stack @a0, frame.z
									a1 = hash_s
									invoke _u521_from_be
									addr_stack @a0, frame.z
									addr_stack @a1, frame.z
									addr @a2, _p521_n_r
									a3 = modn_s
									invoke _u521_mont_mul

									// Convert r, d, z, k into Montgomery domain mod n
									addr_stack @a0, frame.tmp
									addr_stack @a1, frame.r
									addr @a2, _p521_n_r2
									a3 = modn_s
									invoke _u521_mont_mul

									addr_stack @a0, frame.d
									addr_stack @a1, frame.d
									addr @a2, _p521_n_r2
									a3 = modn_s
									invoke _u521_mont_mul

									addr_stack @a0, frame.z
									addr_stack @a1, frame.z
									addr @a2, _p521_n_r2
									a3 = modn_s
									invoke _u521_mont_mul

									addr_stack @a0, frame.k
									addr_stack @a1, frame.k
									addr @a2, _p521_n_r2
									a3 = modn_s
									invoke _u521_mont_mul

									// sv = (z + r * d) in Mont mod n
									addr_stack @a0, frame.sv
									addr_stack @a1, frame.tmp
									addr_stack @a2, frame.d
									a3 = modn_s
									invoke _u521_mont_mul

									addr_stack @a0, frame.sv
									addr_stack @a1, frame.sv
									addr_stack @a2, frame.z
									a3 = modn_s
									invoke _u521_mod_add

									// k = k^(n-2) in Mont mod n
									addr_stack @a0, frame.k
									addr_stack @a1, frame.k
									addr @a2, _p521_n_m2
									a3 = modn_s
									invoke _u521_mont_pow

									// sv = sv * k^-1 mod n (normal domain)
									addr_stack @a0, frame.sv
									addr_stack @a1, frame.sv
									addr_stack @a2, frame.k
									a3 = modn_s
									invoke _u521_mont_mul

									addr_stack @a0, frame.sv
									addr_stack @a1, frame.sv
									addr @a2, _p521_one
									a3 = modn_s
									invoke _u521_mont_mul

									addr_stack @a0, frame.sv
									invoke _u521_is_zero
									if rv == 0 then
										a0 = sig_s
										addr_stack @a1, frame.r
										invoke _u521_to_be
										a0 = sig_s
										a0 += 66
										addr_stack @a1, frame.sv
										invoke _u521_to_be
										ok_s = 1
									end
								end
							end
						end
					end
				end
			end

			addr_stack @a0, frame.d
			invoke _u521_zero
			addr_stack @a0, frame.k
			invoke _u521_zero
			addr_stack @a0, frame.z
			invoke _u521_zero
			addr_stack @a0, frame.r
			invoke _u521_zero
			addr_stack @a0, frame.sv
			invoke _u521_zero
			addr_stack @a0, frame.tmp
			invoke _u521_zero
			addr_stack @a0, frame.r_pt
			invoke _u521_zero
			addr_stack @a0, frame.r_pt
			a0 += 72
			invoke _u521_zero
			addr_stack @a0, frame.r_pt
			a0 += 144
			invoke _u521_zero
			rv = ok_s
		end
		ret
	end

// ---- verify(pub133: *const u8, hash66: *const u8, sig132: *const u8): bool ----
align 4
verify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let hash_s @ abi.s0, sig_s @ abi.s1, modn_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(r: U521, sv: U521, z: U521, w: U521, u1: U521, u2: U521, q_pt: P521Point, g_pt: P521Point, p1_pt: P521Point, p2_pt: P521Point), align 16
			hash_s = a1
			sig_s = a2
			addr @modn_s, _p521_n

			a1 = a0
			addr_stack @a0, frame.q_pt
			invoke _point_decode
			if rv == 0 then
				rv = 0
			else
				addr_stack @a0, frame.r
				a1 = sig_s
				invoke _u521_from_be

				addr_stack @a0, frame.sv
				a1 = sig_s
				a1 += 66
				invoke _u521_from_be

				addr_stack @a0, frame.r
				invoke _u521_is_zero
				if rv ~= 0 then
					rv = 0
				else
					addr_stack @a0, frame.r
					a1 = modn_s
					invoke _u521_cmp_lt
					if rv == 0 then
						rv = 0
					else
						addr_stack @a0, frame.sv
						invoke _u521_is_zero
						if rv ~= 0 then
							rv = 0
						else
							addr_stack @a0, frame.sv
							a1 = modn_s
							invoke _u521_cmp_lt
							if rv == 0 then
								rv = 0
							else
								addr_stack @a0, frame.z
								a1 = hash_s
								invoke _u521_from_be
								addr_stack @a0, frame.z
								addr_stack @a1, frame.z
								addr @a2, _p521_n_r
								a3 = modn_s
								invoke _u521_mont_mul

								addr_stack @a0, frame.w
								addr_stack @a1, frame.sv
								addr @a2, _p521_n_r2
								a3 = modn_s
								invoke _u521_mont_mul

								addr_stack @a0, frame.w
								addr_stack @a1, frame.w
								addr @a2, _p521_n_m2
								a3 = modn_s
								invoke _u521_mont_pow

								addr_stack @a0, frame.u1
								addr_stack @a1, frame.z
								addr_stack @a2, frame.w
								a3 = modn_s
								invoke _u521_mont_mul

								addr_stack @a0, frame.u2
								addr_stack @a1, frame.r
								addr_stack @a2, frame.w
								a3 = modn_s
								invoke _u521_mont_mul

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

								addr_stack @a0, frame.u1
								addr_stack @a1, frame.u2
								addr_stack @a2, frame.p1_pt
								invoke _point_to_affine
								if rv == 0 then
									rv = 0
								else
									addr_stack @a0, frame.u1
									addr_stack @a1, frame.u1
									addr @a2, _p521_n_r
									a3 = modn_s
									invoke _u521_mont_mul

									addr_stack @a0, frame.u1
									addr_stack @a1, frame.r
									invoke _u521_eq
								end
							end
						end
					end
				end
			end
		end
		ret
	end

end
