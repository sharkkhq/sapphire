// std/crypto/curve448.asm — Layer 1: Dual-Arch Constant-Time RFC 7748 X448 & RFC 8032 Ed448
// Dependencies: Layer 1 only (sha3.asm, ct.asm).
// Zero OS dependencies, zero syscalls, zero heap, zero globals. Emits 0 bytes on import.
// Field & scalar arithmetic: unified 7x64-bit CIOS Montgomery engine (mod p and mod L).
// Constant-time Montgomery ladder for X448 and Ed448 private-key operations with stack scrubbing.

module_version 1, 0, 0

import "std/crypto/sha3.asm" as sha3
import "std/crypto/ct.asm" as ct

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================
X448_KEY_SIZE = 56
ED448_SEED_SIZE = 57
ED448_PUBKEY_SIZE = 57
ED448_SIG_SIZE = 114

// Montgomery inverse constants: (-M^{-1}) mod 2^64
C448_P_M0INV = 0x0000000000000001
C448_L_M0INV = 0x03bd440fae918bc5

// 448-bit unsigned integer (7 x 64-bit little-endian limbs)
struct U448, layout=c
	v: u64[7]
end
assert U448.SIZE == 56
assert U448.v == 0

// Projective Edwards point (X : Y : Z) in Montgomery domain mod p (identity = (0 : R : R))
struct Ed448Point, layout=c
	x: U448
	y: U448
	z: U448
end
assert Ed448Point.SIZE == 168
assert Ed448Point.x == 0
assert Ed448Point.y == 56
assert Ed448Point.z == 112

// Ed448 signing parameter record (56 bytes, C layout)
struct Ed448SignParams, layout=c
	sig114: u64
	msg: u64
	msg_len: u64
	seed57: u64
	pub57: u64
	ctx: u64
	ctx_len: u64
end
assert Ed448SignParams.SIZE == 56
assert Ed448SignParams.sig114 == 0
assert Ed448SignParams.msg == 8
assert Ed448SignParams.msg_len == 16
assert Ed448SignParams.seed57 == 24
assert Ed448SignParams.pub57 == 32
assert Ed448SignParams.ctx == 40
assert Ed448SignParams.ctx_len == 48

// Ed448 context-aware verification parameter record (48 bytes, C layout)
struct Ed448VerifyParams, layout=c
	sig114: u64
	msg: u64
	msg_len: u64
	pub57: u64
	ctx: u64
	ctx_len: u64
end
assert Ed448VerifyParams.SIZE == 48
assert Ed448VerifyParams.sig114 == 0
assert Ed448VerifyParams.msg == 8
assert Ed448VerifyParams.msg_len == 16
assert Ed448VerifyParams.pub57 == 24
assert Ed448VerifyParams.ctx == 32
assert Ed448VerifyParams.ctx_len == 40

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// ---- Public RFC 7748 X448 & RFC 8032 Ed448 API ----

// hydro: function x448_pubkey(pub56: *u8, priv56: *const u8): bool
contract x448_pubkey
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1728
	stack_net 0
end

// hydro: function x448_shared_secret(out56: *u8, priv56: *const u8, peer56: *const u8): bool
contract x448_shared_secret
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end

// hydro: function ed448_pubkey(pub57: *u8, seed57: *const u8)
contract ed448_pubkey
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 2240
	stack_net 0
end

// hydro: function ed448_sign(p: *const Ed448SignParams): bool
contract ed448_sign
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end

// hydro: function ed448_verify(sig114: *const u8, msg: *const u8, msg_len: usize, pub57: *const u8): bool
contract ed448_verify
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3072
	stack_net 0
end

// hydro: function ed448_verify_ctx(p: *const Ed448VerifyParams): bool
contract ed448_verify_ctx
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2944
	stack_net 0
end

// ---- Internal 448-bit, Montgomery & Edwards Point Contracts ----

contract _u448_zero
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

contract _u448_copy
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

contract _u448_is_zero
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u448_cmp_lt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u448_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _u448_cswap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

contract _u448_mod_add
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _u448_mod_sub
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _u448_mod_neg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _u448_mont_mul
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _u448_mont_pow
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract _sc_reduce114
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract _ed_cswap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _ed_set_id
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ed_load_base
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ed_add
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

contract _ed_double
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

contract _ed_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1440
	stack_net 0
end

contract _ed_encode
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract _ed_decode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

contract _dom4_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// ============================================================================
// Read-Only Constants (region rodata)
// ============================================================================

region rodata, align=8

// Goldilocks prime p = 2^448 - 2^224 - 1
// Montgomery context layout at _c448_p / _c448_l (176 contiguous bytes):
//   +0..+55:    mod (7 x u64)
//   +56..+111:  mont_one (R mod M, 7 x u64)
//   +112..+119: m0inv (-M[0]^-1 mod 2^64)
//   +120..+175: r2 (R^2 mod M, 7 x u64)
// Kept unlabeled internally so dead-code pruning treats each block atomically.
_c448_p:
	qword 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xfffffffeffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
	qword 0x0000000000000001, 0x0000000000000000, 0x0000000000000000, 0x0000000100000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
	qword C448_P_M0INV
	qword 0x0000000000000002, 0x0000000000000000, 0x0000000000000000, 0x0000000300000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
	assert $ - _c448_p == 176
	_c448_p_r = _c448_p + 56
	_c448_p_r2 = _c448_p + 120
_c448_p_m2:
	qword 0xfffffffffffffffd, 0xffffffffffffffff, 0xffffffffffffffff, 0xfffffffeffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
_c448_p_m3d4:
	qword 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffbfffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0x3fffffffffffffff
_c448_a24_mont:
	qword 0x00000000000098a9, 0x0000000000000000, 0x0000000000000000, 0x000098a900000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
_c448_d_mont:
	qword 0xffffffffffff6756, 0xffffffffffffffff, 0xffffffffffffffff, 0xffff6755ffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff
_c448_bx_mont:
	qword 0x6d35bf93b17aa383, 0x65fab7bc2914f8fe, 0x7e9b28e44cd37ab7, 0x9be886a7f2ed152a, 0xc7295e6eb444d6fb, 0x6ef0905d88b9ee96, 0x420685f0ea8836d1
_c448_by_mont:
	qword 0x04ac119c79a99632, 0x5486da8e9ac23c21, 0xa98abb416ef259fc, 0x012232506ee00948, 0xe6acaf94714fa9dd, 0xf7687a33ab50a1f0, 0xd81f4fba18417765

	// Ed448 subgroup order L (176 contiguous bytes)
_c448_l:
	qword 0x2378c292ab5844f3, 0x216cc2728dc58f55, 0xc44edb49aed63690, 0xffffffff7cca23e9, 0xffffffffffffffff, 0xffffffffffffffff, 0x3fffffffffffffff
	qword 0x721cf5b5529eec34, 0x7a4cf635c8e9c2ab, 0xeec492d944a725bf, 0x000000020cd77058, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000
	qword C448_L_M0INV
	qword 0xe3539257049b9b60, 0x7af32c4bc1b195d9, 0x0d66de2388ea1859, 0xae17cf725ee4d838, 0x1a9cc14ba3c47c44, 0x2052bcb7e4d070af, 0x3402a939f823b729
	assert $ - _c448_l == 176
	_c448_l_r = _c448_l + 56
	_c448_l_r2 = _c448_l + 120
_c448_l_r3:
	qword 0x62db79e25f9b74ed, 0x32d533584f61d636, 0x3e0d0c8b5fa74964, 0x178769ed878dfcda, 0xe4c71af86754b842, 0xed66e7f42bab736d, 0x0d30a4f69d3af5f1

_c448_one:
	qword 0x0000000000000001, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000, 0x0000000000000000

_dom4_prefix:
	byte 0x53, 0x69, 0x67, 0x45, 0x64, 0x34, 0x34, 0x38, 0x00

end

// ============================================================================
// Implementation (region text)
// ============================================================================

region text, align=16

// ---- _u448_zero(out: *U448) ----
align 4
_u448_zero:
	do
		let out @ abi.arg0, z @ abi.t0
		z = 0
		mem64[out + 0] = z
		mem64[out + 8] = z
		mem64[out + 16] = z
		mem64[out + 24] = z
		mem64[out + 32] = z
		mem64[out + 40] = z
		mem64[out + 48] = z
		ret
	end

// ---- _u448_copy(out: *U448, a: *const U448) ----
align 4
_u448_copy:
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
		val = mem64[pa + 32]
		mem64[out + 32] = val
		val = mem64[pa + 40]
		mem64[out + 40] = val
		val = mem64[pa + 48]
		mem64[out + 48] = val
		ret
	end

// ---- _u448_is_zero(a: *const U448): bool ----
align 4
_u448_is_zero:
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
		val = mem64[pa + 32]
		acc |= val
		val = mem64[pa + 40]
		acc |= val
		val = mem64[pa + 48]
		acc |= val
		val = acc
		val = -val
		acc |= val
		acc >>= 63
		acc ~= 1
		rv = acc
		ret
	end

// ---- _u448_cmp_lt(a: *const U448, b: *const U448): bool ----
align 4
_u448_cmp_lt:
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
			sbc @va, xzr, xzr
		elseif_arch x86
			sbb @va, @vb
			sbb @va, @va
		end

		va &= 1
		rv = va
		ret
	end

// ---- _u448_eq(a: *const U448, b: *const U448): bool ----
align 4
_u448_eq:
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

		va = mem64[pa + 32]
		vb = mem64[pb + 32]
		va ~= vb
		acc |= va

		va = mem64[pa + 40]
		vb = mem64[pb + 40]
		va ~= vb
		acc |= va

		va = mem64[pa + 48]
		vb = mem64[pb + 48]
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

// ---- _u448_cswap(a: *U448, b: *U448, cond: u64) ----
align 4
_u448_cswap:
	do
		let pa @ abi.arg0, pb @ abi.arg1, cond @ abi.arg2
		let mask @ abi.arg3, va @ abi.t0, vb @ abi.t1
		let idx @ abi.s0
		frame save abi.s0, align 16
			mask = cond
			mask = -mask

			idx = 0
			while idx <u 56 do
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

// ---- _u448_mod_add(out: *U448, a: *const U448, b: *const U448, mod_ptr: *const U448) ----
align 4
_u448_mod_add:
	do
		let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let carry @ abi.s0, mask @ abi.s1, idx @ abi.s2, sm_ptr @ abi.s3, df_ptr @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sm: u64[7], df: u64[7]), align 16
			// sm = a + b, carry = top carry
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
				adc @carry, xzr, xzr
			elseif_arch x86
				adc @t0, @t1
				mov @carry, 0
				adc @carry, 0
			end
			mem64[stack + frame.sm + 48] = t0

			// df = (carry, sm) - M; mask = -1 if borrow else 0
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
				sbcs @carry, @carry, xzr
				sbc @mask, xzr, xzr
			elseif_arch x86
				sbb @t0, @t1
				sbb @carry, 0
				sbb @mask, @mask
			end
			mem64[stack + frame.df + 48] = t0

			// Constant-time select: mask == -1 -> sm, mask == 0 -> df
			addr_stack @sm_ptr, frame.sm
			addr_stack @df_ptr, frame.df
			idx = 0
			while idx <u 56 do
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

// ---- _u448_mod_sub(out: *U448, a: *const U448, b: *const U448, mod_ptr: *const U448) ----
align 4
_u448_mod_sub:
	do
		let out @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2, pm @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let mask @ abi.s0
		frame save abi.s0, locals(df: u64[7]), align 16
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
				sbc @mask, xzr, xzr
			elseif_arch x86
				sbb @t0, @t1
				sbb @mask, @mask
			end
			mem64[stack + frame.df + 48] = t0

			// If borrow (mask == -1), add M; else add 0.
			// Pre-mask M[0..6] onto df -> wait: bitwise AND modifies flags, so load & mask carefully!
			// Use pa as temporary pointer? No, just compute out = df + (M & mask) with carry in a register or 2-step!
			// Even cleaner: mask M into stack? Wait: we only have 7 limbs, let's mask M into out first, then add df + out!
			t0 = mem64[pm + 0]
			t0 &= mask
			mem64[out + 0] = t0
			t0 = mem64[pm + 8]
			t0 &= mask
			mem64[out + 8] = t0
			t0 = mem64[pm + 16]
			t0 &= mask
			mem64[out + 16] = t0
			t0 = mem64[pm + 24]
			t0 &= mask
			mem64[out + 24] = t0
			t0 = mem64[pm + 32]
			t0 &= mask
			mem64[out + 32] = t0
			t0 = mem64[pm + 40]
			t0 &= mask
			mem64[out + 40] = t0
			t0 = mem64[pm + 48]
			t0 &= mask
			mem64[out + 48] = t0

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
				adc @t0, @t0, @t1
			elseif_arch x86
				adc @t0, @t1
			end
			mem64[out + 48] = t0
		end
		ret
	end

// ---- _u448_mod_neg(out: *U448, a: *const U448, mod_ptr: *const U448) ----
align 4
_u448_mod_neg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, pa_s @ abi.s1, pm_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(z_loc: U448), align 16
			out_s = a0
			pa_s = a1
			pm_s = a2
			addr_stack @a0, frame.z_loc
			invoke _u448_zero
			a0 = out_s
			addr_stack @a1, frame.z_loc
			a2 = pa_s
			a3 = pm_s
			invoke _u448_mod_sub
		end
		ret
	end

// ---- _u448_mont_mul(out: *U448, a: *const U448, b: *const U448, mod_ctx: *const u64) ----
// mod_ctx layout: +0 mod (U448), +56 mont_one (U448), +112 m0inv (u64).
// Constant-time 7x64-bit CIOS Montgomery multiplication: out = a * b * 2^-448 mod M.
align 4
_u448_mont_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ai @ abi.arg0, lo @ abi.arg1, hi @ abi.arg2, j_off @ abi.arg3
		let vx @ abi.t0, tj @ abi.t1
		let a_s @ abi.s0, b_s @ abi.s1, m_s @ abi.s2, carry @ abi.s3, t_ptr @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(t_loc: u64[8], d_loc: u64[7], out_s: u64, t8_s: u64, m0_loc: u64, i_off: u64), align 16
			mem64[stack + frame.out_s] = a0
			a_s = a1
			b_s = a2
			m_s = a3
			vx = mem64[a3 + 112]
			mem64[stack + frame.m0_loc] = vx

			addr_stack @t_ptr, frame.t_loc
			vx = 0
			j_off = 0
			while j_off <u 64 do
				mem64[t_ptr + j_off] = vx
				j_off += 8
			end

			mem64[stack + frame.i_off] = vx
			while vx <u 56 do
				ai = mem64[a_s + vx]
				carry = 0
				j_off = 0
				while j_off <u 56 do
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

				vx = mem64[stack + frame.t_loc + 56]
				if_arch aarch64
					adds @vx, @vx, @carry
					adc @lo, xzr, xzr
				elseif_arch x86
					add @vx, @carry
					mov @lo, 0
					adc @lo, 0
				end
				mem64[stack + frame.t_loc + 56] = vx
				mem64[stack + frame.t8_s] = lo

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
				while j_off <u 56 do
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

				vx = mem64[stack + frame.t_loc + 56]
				if_arch aarch64
					adds @vx, @vx, @carry
					adc @lo, xzr, xzr
				elseif_arch x86
					add @vx, @carry
					mov @lo, 0
					adc @lo, 0
				end
				mem64[stack + frame.t_loc + 48] = vx
				tj = mem64[stack + frame.t8_s]
				tj += lo
				mem64[stack + frame.t_loc + 56] = tj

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

			vx = mem64[stack + frame.t_loc + 56]
			if_arch aarch64
				sbcs @vx, @vx, xzr
				sbc @carry, xzr, xzr
			elseif_arch x86
				sbb @vx, 0
				sbb @carry, @carry
			end

			a_s = mem64[stack + frame.out_s]
			j_off = 0
			while j_off <u 56 do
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

// ---- _u448_mont_pow(out: *U448, base: *const U448, exp: *const U448, mod_ctx: *const u64) ----
align 4
_u448_mont_pow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, exp_s @ abi.s1, mod_s @ abi.s2, limb_i @ abi.s3, bit_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: U448, b_loc: U448, prod: U448, cur_w: u64), align 16
			out_s = a0
			exp_s = a2
			mod_s = a3

			addr_stack @a0, frame.b_loc
			invoke _u448_copy

			addr_stack @a0, frame.acc
			a1 = mod_s
			a1 += 56
			invoke _u448_copy

			limb_i = 7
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
					invoke _u448_mont_mul

					addr_stack @a0, frame.prod
					addr_stack @a1, frame.acc
					addr_stack @a2, frame.b_loc
					a3 = mod_s
					invoke _u448_mont_mul

					t0 = mem64[stack + frame.cur_w]
					t1 = t0
					t1 >>= 63
					t0 <<= 1
					mem64[stack + frame.cur_w] = t0

					addr_stack @a0, frame.acc
					addr_stack @a1, frame.prod
					a2 = t1
					invoke _u448_cswap

					bit_i -= 1
				end
			end

			a0 = out_s
			addr_stack @a1, frame.acc
			invoke _u448_copy
		end
		ret
	end

// ---- _sc_reduce114(out: *U448, in114: *const u8) ----
// Reduces 114-byte little-endian integer mod L into [0, L-1].
align 4
_sc_reduce114:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, in_s @ abi.s1, modl_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(h0: U448, h1: U448, h2: U448, acc: U448), align 16
			out_s = a0
			in_s = a1
			addr @modl_s, _c448_l

			// h0 = in114[0..56] mod L via mont_mul(h0, L_r, L)
			addr_stack @a0, frame.h0
			a1 = in_s
			invoke _u448_copy

			addr_stack @a0, frame.acc
			addr_stack @a1, frame.h0
			addr @a2, _c448_l_r
			a3 = modl_s
			invoke _u448_mont_mul

			// h1 = in114[56..112] * R mod L via mont_mul(h1, L_r2, L)
			addr_stack @a0, frame.h1
			a1 = in_s
			a1 += 56
			invoke _u448_copy

			addr_stack @a0, frame.h1
			addr_stack @a1, frame.h1
			addr @a2, _c448_l_r2
			a3 = modl_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.acc
			addr_stack @a1, frame.acc
			addr_stack @a2, frame.h1
			a3 = modl_s
			invoke _u448_mod_add

			// h2 = (in114[112] | (in114[113] << 8)) * R^2 mod L via mont_mul(h2, L_r3, L)
			addr_stack @a0, frame.h2
			invoke _u448_zero
			t0 = mem8[in_s + 112]
			t1 = mem8[in_s + 113]
			t1 <<= 8
			t0 |= t1
			mem64[stack + frame.h2 + 0] = t0

			addr_stack @a0, frame.h2
			addr_stack @a1, frame.h2
			addr @a2, _c448_l_r3
			a3 = modl_s
			invoke _u448_mont_mul

			a0 = out_s
			addr_stack @a1, frame.acc
			addr_stack @a2, frame.h2
			a3 = modl_s
			invoke _u448_mod_add
		end
		ret
	end

// ---- _ed_cswap(p: *Ed448Point, q: *Ed448Point, cond: u64) ----
align 4
_ed_cswap:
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
			invoke _u448_cswap

			a0 = p_s
			a0 += 56
			a1 = q_s
			a1 += 56
			a2 = c_s
			invoke _u448_cswap

			a0 = p_s
			a0 += 112
			a1 = q_s
			a1 += 112
			a2 = c_s
			invoke _u448_cswap
		end
		ret
	end

// ---- _ed_set_id(p: *Ed448Point) ----
// Identity (0 : 1 : 1) in Mont domain = (0 : R : R).
align 4
_ed_set_id:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let p_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			p_s = a0
			invoke _u448_zero
			a0 = p_s
			a0 += 56
			addr @a1, _c448_p_r
			invoke _u448_copy
			a0 = p_s
			a0 += 112
			addr @a1, _c448_p_r
			invoke _u448_copy
		end
		ret
	end

// ---- _ed_load_base(p: *Ed448Point) ----
align 4
_ed_load_base:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let p_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			p_s = a0
			addr @a1, _c448_bx_mont
			invoke _u448_copy
			a0 = p_s
			a0 += 56
			addr @a1, _c448_by_mont
			invoke _u448_copy
			a0 = p_s
			a0 += 112
			addr @a1, _c448_p_r
			invoke _u448_copy
		end
		ret
	end

// ---- _ed_add(out: *Ed448Point, p: *const Ed448Point, q: *const Ed448Point) ----
// RFC 8032 §5.2.4 complete projective addition for untwisted Edwards curve (a = 1, d = -39081).
align 4
_ed_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, p_s @ abi.s1, q_s @ abi.s2, mod_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fa: U448, fb: U448, fc: U448, fd: U448, fe: U448, ff: U448, fg: U448, fh: U448, rx: U448, ry: U448, rz: U448), align 16
			out_s = a0
			p_s = a1
			q_s = a2
			addr @mod_s, _c448_p

			// A = Z1 * Z2; B = A^2
			addr_stack @a0, frame.fa
			a1 = p_s
			a1 += 112
			a2 = q_s
			a2 += 112
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.fb
			addr_stack @a1, frame.fa
			addr_stack @a2, frame.fa
			a3 = mod_s
			invoke _u448_mont_mul

			// C = X1 * X2; D = Y1 * Y2
			addr_stack @a0, frame.fc
			a1 = p_s
			a2 = q_s
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.fd
			a1 = p_s
			a1 += 56
			a2 = q_s
			a2 += 56
			a3 = mod_s
			invoke _u448_mont_mul

			// E = d * C * D
			addr_stack @a0, frame.fe
			addr_stack @a1, frame.fc
			addr_stack @a2, frame.fd
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.fe
			addr @a1, _c448_d_mont
			addr_stack @a2, frame.fe
			a3 = mod_s
			invoke _u448_mont_mul

			// F = B - E; G = B + E
			addr_stack @a0, frame.ff
			addr_stack @a1, frame.fb
			addr_stack @a2, frame.fe
			a3 = mod_s
			invoke _u448_mod_sub

			addr_stack @a0, frame.fg
			addr_stack @a1, frame.fb
			addr_stack @a2, frame.fe
			a3 = mod_s
			invoke _u448_mod_add

			// H = (X1 + Y1) * (X2 + Y2)
			addr_stack @a0, frame.fh
			a1 = p_s
			a2 = p_s
			a2 += 56
			a3 = mod_s
			invoke _u448_mod_add

			addr_stack @a0, frame.rx
			a1 = q_s
			a2 = q_s
			a2 += 56
			a3 = mod_s
			invoke _u448_mod_add

			addr_stack @a0, frame.fh
			addr_stack @a1, frame.fh
			addr_stack @a2, frame.rx
			a3 = mod_s
			invoke _u448_mont_mul

			// X3 = A * F * (H - C - D)
			addr_stack @a0, frame.fh
			addr_stack @a1, frame.fh
			addr_stack @a2, frame.fc
			a3 = mod_s
			invoke _u448_mod_sub

			addr_stack @a0, frame.fh
			addr_stack @a1, frame.fh
			addr_stack @a2, frame.fd
			a3 = mod_s
			invoke _u448_mod_sub

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.fa
			addr_stack @a2, frame.ff
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.fh
			a3 = mod_s
			invoke _u448_mont_mul

			// Y3 = A * G * (D - C)
			addr_stack @a0, frame.ry
			addr_stack @a1, frame.fd
			addr_stack @a2, frame.fc
			a3 = mod_s
			invoke _u448_mod_sub

			addr_stack @a0, frame.fh
			addr_stack @a1, frame.fa
			addr_stack @a2, frame.fg
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.fh
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u448_mont_mul

			// Z3 = F * G
			addr_stack @a0, frame.rz
			addr_stack @a1, frame.ff
			addr_stack @a2, frame.fg
			a3 = mod_s
			invoke _u448_mont_mul

			a0 = out_s
			addr_stack @a1, frame.rx
			invoke _u448_copy
			a0 = out_s
			a0 += 56
			addr_stack @a1, frame.ry
			invoke _u448_copy
			a0 = out_s
			a0 += 112
			addr_stack @a1, frame.rz
			invoke _u448_copy
		end
		ret
	end

// ---- _ed_double(out: *Ed448Point, p: *const Ed448Point) ----
// RFC 8032 §5.2.4 complete projective doubling for Ed448.
align 4
_ed_double:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let out_s @ abi.s0, p_s @ abi.s1, mod_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fb: U448, fc: U448, fd: U448, fe: U448, fh: U448, fj: U448, rx: U448, ry: U448, rz: U448), align 16
			out_s = a0
			p_s = a1
			addr @mod_s, _c448_p

			// B = (X1 + Y1)^2
			addr_stack @a0, frame.fb
			a1 = p_s
			a2 = p_s
			a2 += 56
			a3 = mod_s
			invoke _u448_mod_add

			addr_stack @a0, frame.fb
			addr_stack @a1, frame.fb
			addr_stack @a2, frame.fb
			a3 = mod_s
			invoke _u448_mont_mul

			// C = X1^2; D = Y1^2; E = C + D
			addr_stack @a0, frame.fc
			a1 = p_s
			a2 = p_s
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.fd
			a1 = p_s
			a1 += 56
			a2 = a1
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.fe
			addr_stack @a1, frame.fc
			addr_stack @a2, frame.fd
			a3 = mod_s
			invoke _u448_mod_add

			// H = Z1^2; J = E - 2 * H
			addr_stack @a0, frame.fh
			a1 = p_s
			a1 += 112
			a2 = a1
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.fh
			addr_stack @a1, frame.fh
			addr_stack @a2, frame.fh
			a3 = mod_s
			invoke _u448_mod_add

			addr_stack @a0, frame.fj
			addr_stack @a1, frame.fe
			addr_stack @a2, frame.fh
			a3 = mod_s
			invoke _u448_mod_sub

			// X3 = (B - E) * J
			addr_stack @a0, frame.rx
			addr_stack @a1, frame.fb
			addr_stack @a2, frame.fe
			a3 = mod_s
			invoke _u448_mod_sub

			addr_stack @a0, frame.rx
			addr_stack @a1, frame.rx
			addr_stack @a2, frame.fj
			a3 = mod_s
			invoke _u448_mont_mul

			// Y3 = E * (C - D)
			addr_stack @a0, frame.ry
			addr_stack @a1, frame.fc
			addr_stack @a2, frame.fd
			a3 = mod_s
			invoke _u448_mod_sub

			addr_stack @a0, frame.ry
			addr_stack @a1, frame.fe
			addr_stack @a2, frame.ry
			a3 = mod_s
			invoke _u448_mont_mul

			// Z3 = E * J
			addr_stack @a0, frame.rz
			addr_stack @a1, frame.fe
			addr_stack @a2, frame.fj
			a3 = mod_s
			invoke _u448_mont_mul

			a0 = out_s
			addr_stack @a1, frame.rx
			invoke _u448_copy
			a0 = out_s
			a0 += 56
			addr_stack @a1, frame.ry
			invoke _u448_copy
			a0 = out_s
			a0 += 112
			addr_stack @a1, frame.rz
			invoke _u448_copy
		end
		ret
	end

// ---- _ed_mul(out: *Ed448Point, scalar: *const U448, base: *const Ed448Point) ----
// Constant-time 448-bit Montgomery ladder using complete Edwards formulas.
align 4
_ed_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, k_s @ abi.s1, limb_i @ abi.s2, bit_i @ abi.s3, bit_val @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r0_pt: Ed448Point, r1_pt: Ed448Point, cur_w: u64), align 16
			out_s = a0
			k_s = a1

			bit_val = a2
			addr_stack @a0, frame.r1_pt
			a1 = bit_val
			invoke _u448_copy
			addr_stack @a0, frame.r1_pt
			a0 += 56
			a1 = bit_val
			a1 += 56
			invoke _u448_copy
			addr_stack @a0, frame.r1_pt
			a0 += 112
			a1 = bit_val
			a1 += 112
			invoke _u448_copy

			addr_stack @a0, frame.r0_pt
			invoke _ed_set_id

			limb_i = 7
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
					invoke _ed_cswap

					addr_stack @a0, frame.r1_pt
					addr_stack @a1, frame.r0_pt
					addr_stack @a2, frame.r1_pt
					invoke _ed_add

					addr_stack @a0, frame.r0_pt
					addr_stack @a1, frame.r0_pt
					invoke _ed_double

					addr_stack @a0, frame.r0_pt
					addr_stack @a1, frame.r1_pt
					a2 = bit_val
					invoke _ed_cswap

					bit_i -= 1
				end
			end

			a0 = out_s
			addr_stack @a1, frame.r0_pt
			invoke _u448_copy
			a0 = out_s
			a0 += 56
			addr_stack @a1, frame.r0_pt
			a1 += 56
			invoke _u448_copy
			a0 = out_s
			a0 += 112
			addr_stack @a1, frame.r0_pt
			a1 += 112
			invoke _u448_copy

			addr_stack @a0, frame.r0_pt
			a1 = 344
			invoke ct.memzero
		end
		ret
	end

// ---- _ed_encode(out57: *u8, p: *const Ed448Point) ----
align 4
_ed_encode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let out_s @ abi.s0, p_s @ abi.s1, mod_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(zinv: U448, ax: U448, ay: U448), align 16
			out_s = a0
			p_s = a1
			addr @mod_s, _c448_p

			addr_stack @a0, frame.zinv
			a1 = p_s
			a1 += 112
			addr @a2, _c448_p_m2
			a3 = mod_s
			invoke _u448_mont_pow

			// ax = X * zinv * 1 (normal)
			addr_stack @a0, frame.ax
			a1 = p_s
			addr_stack @a2, frame.zinv
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.ax
			addr_stack @a1, frame.ax
			addr @a2, _c448_one
			a3 = mod_s
			invoke _u448_mont_mul

			// ay = Y * zinv * 1 (normal)
			addr_stack @a0, frame.ay
			a1 = p_s
			a1 += 56
			addr_stack @a2, frame.zinv
			a3 = mod_s
			invoke _u448_mont_mul

			addr_stack @a0, frame.ay
			addr_stack @a1, frame.ay
			addr @a2, _c448_one
			a3 = mod_s
			invoke _u448_mont_mul

			a0 = out_s
			addr_stack @a1, frame.ay
			invoke _u448_copy

			t0 = mem64[stack + frame.ax + 0]
			t0 &= 1
			t0 <<= 7
			mem8[out_s + 56] = t0
		end
		ret
	end

// ---- _ed_decode(out_pt: *Ed448Point, in57: *const u8): bool ----
// RFC 8032 §5.2.3 Ed448 point decoding.
align 4
_ed_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let pt_s @ abi.s0, in_s @ abi.s1, mod_s @ abi.s2, sign_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(yn: U448, ym: U448, y2: U448, fu: U448, fv: U448, u2: U448, u3v: U448, u5v3: U448, xm: U448, xn: U448, chk: U448), align 16
			pt_s = a0
			in_s = a1
			addr @mod_s, _c448_p

			// Byte 56 bits 0..6 must be 0
			t0 = mem8[in_s + 56]
			sign_s = t0
			sign_s >>= 7
			t0 &= 127
			if t0 ~= 0 then
				rv = 0
			else
				addr_stack @a0, frame.yn
				a1 = in_s
				invoke _u448_copy

				// y must be strictly < p
				addr_stack @a0, frame.yn
				a1 = mod_s
				invoke _u448_cmp_lt
				if rv == 0 then
					rv = 0
				else
					// ym = yn * R
					addr_stack @a0, frame.ym
					addr_stack @a1, frame.yn
					addr @a2, _c448_p_r2
					a3 = mod_s
					invoke _u448_mont_mul

					// y2 = ym^2; fu = y2 - R; fv = d * y2 - R
					addr_stack @a0, frame.y2
					addr_stack @a1, frame.ym
					addr_stack @a2, frame.ym
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.fu
					addr_stack @a1, frame.y2
					addr @a2, _c448_p_r
					a3 = mod_s
					invoke _u448_mod_sub

					addr_stack @a0, frame.fv
					addr @a1, _c448_d_mont
					addr_stack @a2, frame.y2
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.fv
					addr_stack @a1, frame.fv
					addr @a2, _c448_p_r
					a3 = mod_s
					invoke _u448_mod_sub

					// xm = (u^3 * v) * (u^5 * v^3)^((p - 3) / 4)
					addr_stack @a0, frame.u2
					addr_stack @a1, frame.fu
					addr_stack @a2, frame.fu
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.u3v
					addr_stack @a1, frame.u2
					addr_stack @a2, frame.fu
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.u3v
					addr_stack @a1, frame.u3v
					addr_stack @a2, frame.fv
					a3 = mod_s
					invoke _u448_mont_mul

					// u5v3 = u3v * u2 * v^2
					addr_stack @a0, frame.u5v3
					addr_stack @a1, frame.u3v
					addr_stack @a2, frame.u2
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.chk
					addr_stack @a1, frame.fv
					addr_stack @a2, frame.fv
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.u5v3
					addr_stack @a1, frame.u5v3
					addr_stack @a2, frame.chk
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.xm
					addr_stack @a1, frame.u5v3
					addr @a2, _c448_p_m3d4
					a3 = mod_s
					invoke _u448_mont_pow

					addr_stack @a0, frame.xm
					addr_stack @a1, frame.xm
					addr_stack @a2, frame.u3v
					a3 = mod_s
					invoke _u448_mont_mul

					// Verify v * xm^2 == u
					addr_stack @a0, frame.chk
					addr_stack @a1, frame.xm
					addr_stack @a2, frame.xm
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.chk
					addr_stack @a1, frame.chk
					addr_stack @a2, frame.fv
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.chk
					addr_stack @a1, frame.fu
					invoke _u448_eq
					if rv == 0 then
						rv = 0
					else
						// Convert xm to normal domain for sign/zero check
						addr_stack @a0, frame.xn
						addr_stack @a1, frame.xm
						addr @a2, _c448_one
						a3 = mod_s
						invoke _u448_mont_mul

						addr_stack @a0, frame.xn
						invoke _u448_is_zero
						if rv ~= 0 then
							if sign_s ~= 0 then
								rv = 0
							else
								a0 = pt_s
								addr_stack @a1, frame.xm
								invoke _u448_copy
								a0 = pt_s
								a0 += 56
								addr_stack @a1, frame.ym
								invoke _u448_copy
								a0 = pt_s
								a0 += 112
								addr @a1, _c448_p_r
								invoke _u448_copy
								rv = 1
							end
						else
							t0 = mem64[stack + frame.xn + 0]
							t0 &= 1
							if t0 ~= sign_s then
								addr_stack @a0, frame.xm
								addr_stack @a1, frame.xm
								a2 = mod_s
								invoke _u448_mod_neg
							end
							a0 = pt_s
							addr_stack @a1, frame.xm
							invoke _u448_copy
							a0 = pt_s
							a0 += 56
							addr_stack @a1, frame.ym
							invoke _u448_copy
							a0 = pt_s
							a0 += 112
							addr @a1, _c448_p_r
							invoke _u448_copy
							rv = 1
						end
					end
				end
			end
		end
		ret
	end

// ---- _dom4_init(st: *sha3.Sha3State, ctx: *const u8, ctx_len: usize) ----
// Initializes SHAKE256 and absorbs dom4(0, ctx) = "SigEd448" || 0x00 || len(ctx) || ctx.
align 4
_dom4_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let st_s @ abi.s0, ctx_s @ abi.s1, clen_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(len_b: u8[8]), align 16
			st_s = a0
			ctx_s = a1
			clen_s = a2

			invoke sha3.init_shake256

			a0 = st_s
			addr @a1, _dom4_prefix
			a2 = 9
			invoke sha3.absorb

			mem8[stack + frame.len_b + 0] = clen_s
			a0 = st_s
			addr_stack @a1, frame.len_b
			a2 = 1
			invoke sha3.absorb

			if clen_s ~= 0 then
				a0 = st_s
				a1 = ctx_s
				a2 = clen_s
				invoke sha3.absorb
			end
		end
		ret
	end

// ============================================================================
// Public API: RFC 7748 X448
// ============================================================================

// ---- x448_shared_secret(out56: *u8, priv56: *const u8, peer56: *const u8): bool ----
align 4
x448_shared_secret:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, mod_s @ abi.s1, swap_s @ abi.s2, limb_i @ abi.s3, bit_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k: U448, x1: U448, x2: U448, z2: U448, x3: U448, z3: U448, fa: U448, faa: U448, fb: U448, fbb: U448, fe: U448, fc: U448, fd: U448, fda: U448, fcb: U448, cur_w: u64, kt_s: u64), align 16
			out_s = a0
			addr @mod_s, _c448_p

			// Copy & clamp priv56: k[0] &= 252; k[55] |= 128
			addr_stack @a0, frame.k
			invoke _u448_copy

			t0 = mem8[stack + frame.k + 0]
			t0 &= 252
			mem8[stack + frame.k + 0] = t0
			t0 = mem8[stack + frame.k + 55]
			t0 |= 128
			mem8[stack + frame.k + 55] = t0

			// Decode peer56 into Montgomery domain mod p (auto-reduces mod p)
			addr_stack @a0, frame.x1
			a1 = a2
			addr @a2, _c448_p_r2
			a3 = mod_s
			invoke _u448_mont_mul

			// Ladder init: x2 = R, z2 = 0, x3 = x1, z3 = R, swap = 0
			addr_stack @a0, frame.x2
			addr @a1, _c448_p_r
			invoke _u448_copy

			addr_stack @a0, frame.z2
			invoke _u448_zero

			addr_stack @a0, frame.x3
			addr_stack @a1, frame.x1
			invoke _u448_copy

			addr_stack @a0, frame.z3
			addr @a1, _c448_p_r
			invoke _u448_copy

			swap_s = 0
			limb_i = 7
			while limb_i ~= 0 do
				limb_i -= 1
				t0 = limb_i
				t0 <<= 3
				addr_stack @a0, frame.k
				t1 = mem64[a0 + t0]
				mem64[stack + frame.cur_w] = t1
				bit_i = 64
				while bit_i ~= 0 do
					t0 = mem64[stack + frame.cur_w]
					t1 = t0
					t1 >>= 63
					t0 <<= 1
					mem64[stack + frame.cur_w] = t0
					mem64[stack + frame.kt_s] = t1

					swap_s ~= t1
					addr_stack @a0, frame.x2
					addr_stack @a1, frame.x3
					a2 = swap_s
					invoke _u448_cswap

					addr_stack @a0, frame.z2
					addr_stack @a1, frame.z3
					a2 = swap_s
					invoke _u448_cswap

					swap_s = mem64[stack + frame.kt_s]

					// A = x2 + z2; AA = A^2
					addr_stack @a0, frame.fa
					addr_stack @a1, frame.x2
					addr_stack @a2, frame.z2
					a3 = mod_s
					invoke _u448_mod_add

					addr_stack @a0, frame.faa
					addr_stack @a1, frame.fa
					addr_stack @a2, frame.fa
					a3 = mod_s
					invoke _u448_mont_mul

					// B = x2 - z2; BB = B^2
					addr_stack @a0, frame.fb
					addr_stack @a1, frame.x2
					addr_stack @a2, frame.z2
					a3 = mod_s
					invoke _u448_mod_sub

					addr_stack @a0, frame.fbb
					addr_stack @a1, frame.fb
					addr_stack @a2, frame.fb
					a3 = mod_s
					invoke _u448_mont_mul

					// E = AA - BB
					addr_stack @a0, frame.fe
					addr_stack @a1, frame.faa
					addr_stack @a2, frame.fbb
					a3 = mod_s
					invoke _u448_mod_sub

					// C = x3 + z3; D = x3 - z3
					addr_stack @a0, frame.fc
					addr_stack @a1, frame.x3
					addr_stack @a2, frame.z3
					a3 = mod_s
					invoke _u448_mod_add

					addr_stack @a0, frame.fd
					addr_stack @a1, frame.x3
					addr_stack @a2, frame.z3
					a3 = mod_s
					invoke _u448_mod_sub

					// DA = D * A; CB = C * B
					addr_stack @a0, frame.fda
					addr_stack @a1, frame.fd
					addr_stack @a2, frame.fa
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.fcb
					addr_stack @a1, frame.fc
					addr_stack @a2, frame.fb
					a3 = mod_s
					invoke _u448_mont_mul

					// x3 = (DA + CB)^2
					addr_stack @a0, frame.x3
					addr_stack @a1, frame.fda
					addr_stack @a2, frame.fcb
					a3 = mod_s
					invoke _u448_mod_add

					addr_stack @a0, frame.x3
					addr_stack @a1, frame.x3
					addr_stack @a2, frame.x3
					a3 = mod_s
					invoke _u448_mont_mul

					// z3 = x1 * (DA - CB)^2
					addr_stack @a0, frame.z3
					addr_stack @a1, frame.fda
					addr_stack @a2, frame.fcb
					a3 = mod_s
					invoke _u448_mod_sub

					addr_stack @a0, frame.z3
					addr_stack @a1, frame.z3
					addr_stack @a2, frame.z3
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.z3
					addr_stack @a1, frame.z3
					addr_stack @a2, frame.x1
					a3 = mod_s
					invoke _u448_mont_mul

					// x2 = AA * BB
					addr_stack @a0, frame.x2
					addr_stack @a1, frame.faa
					addr_stack @a2, frame.fbb
					a3 = mod_s
					invoke _u448_mont_mul

					// z2 = E * (AA + a24 * E)
					addr_stack @a0, frame.z2
					addr @a1, _c448_a24_mont
					addr_stack @a2, frame.fe
					a3 = mod_s
					invoke _u448_mont_mul

					addr_stack @a0, frame.z2
					addr_stack @a1, frame.faa
					addr_stack @a2, frame.z2
					a3 = mod_s
					invoke _u448_mod_add

					addr_stack @a0, frame.z2
					addr_stack @a1, frame.fe
					addr_stack @a2, frame.z2
					a3 = mod_s
					invoke _u448_mont_mul

					bit_i -= 1
				end
			end

			addr_stack @a0, frame.x2
			addr_stack @a1, frame.x3
			a2 = swap_s
			invoke _u448_cswap

			addr_stack @a0, frame.z2
			addr_stack @a1, frame.z3
			a2 = swap_s
			invoke _u448_cswap

			// Result = x2 * z2^(p - 2) * 1
			addr_stack @a0, frame.z2
			addr_stack @a1, frame.z2
			addr @a2, _c448_p_m2
			a3 = mod_s
			invoke _u448_mont_pow

			addr_stack @a0, frame.x2
			addr_stack @a1, frame.x2
			addr_stack @a2, frame.z2
			a3 = mod_s
			invoke _u448_mont_mul

			a0 = out_s
			addr_stack @a1, frame.x2
			addr @a2, _c448_one
			a3 = mod_s
			invoke _u448_mont_mul

			// Constant-time all-zero check (returns 1 if non-zero, 0 if all-zero)
			a0 = out_s
			invoke _u448_is_zero
			swap_s = rv
			swap_s ~= 1

			// Scrub stack secrets
			addr_stack @a0, frame.k
			a1 = 840
			invoke ct.memzero
			t0 = 0
			mem64[stack + frame.cur_w] = t0
			mem64[stack + frame.kt_s] = t0

			rv = swap_s
		end
		ret
	end

// ---- x448_pubkey(pub56: *u8, priv56: *const u8): bool ----
align 4
x448_pubkey:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let pub_s @ abi.s0, priv_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(base_u: U448), align 16
			pub_s = a0
			priv_s = a1
			addr_stack @a0, frame.base_u
			invoke _u448_zero
			t0 = 5
			mem64[stack + frame.base_u + 0] = t0
			a0 = pub_s
			a1 = priv_s
			addr_stack @a2, frame.base_u
			invoke x448_shared_secret
		end
		ret
	end

// ============================================================================
// Public API: RFC 8032 Ed448
// ============================================================================

// ---- ed448_pubkey(pub57: *u8, seed57: *const u8) ----
align 4
ed448_pubkey:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let pub_s @ abi.s0
		frame save abi.lr, abi.s0, locals(h114: u8[114], pad0: u8[6], base_pt: Ed448Point, res_pt: Ed448Point), align 16
			pub_s = a0

			// h114 = SHAKE256(seed57, 114)
			a0 = a1
			a1 = 57
			addr_stack @a2, frame.h114
			a3 = 114
			invoke sha3.shake256

			// Clamp s = h114[0..56]: s[0] &= 0xfc; s[55] |= 0x80
			t0 = mem8[stack + frame.h114 + 0]
			t0 &= 252
			mem8[stack + frame.h114 + 0] = t0
			t0 = mem8[stack + frame.h114 + 55]
			t0 |= 128
			mem8[stack + frame.h114 + 55] = t0

			addr_stack @a0, frame.base_pt
			invoke _ed_load_base

			addr_stack @a0, frame.res_pt
			addr_stack @a1, frame.h114
			addr_stack @a2, frame.base_pt
			invoke _ed_mul

			a0 = pub_s
			addr_stack @a1, frame.res_pt
			invoke _ed_encode

			addr_stack @a0, frame.h114
			a1 = 114
			invoke ct.memzero
			addr_stack @a0, frame.res_pt
			a1 = Ed448Point.SIZE
			invoke ct.memzero
		end
		ret
	end

// ---- ed448_sign(p: *const Ed448SignParams): bool ----
align 4
ed448_sign:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let p_s @ abi.s0, modl_s @ abi.s1, ok_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(h114: u8[114], pad0: u8[6], tmp114: u8[114], pad1: u8[6], r_sc: U448, k_sc: U448, s_sc: U448, base_pt: Ed448Point, r_pt: Ed448Point, st: sha3.Sha3State), align 16
			p_s = a0
			addr @modl_s, _c448_l
			ok_s = 0

			t0 = mem64[p_s + Ed448SignParams.ctx_len]
			if t0 <=u 255 then
				// 1. h114 = SHAKE256(seed57, 114); clamp h114[0..56]
				a0 = mem64[p_s + Ed448SignParams.seed57]
				a1 = 57
				addr_stack @a2, frame.h114
				a3 = 114
				invoke sha3.shake256

				t0 = mem8[stack + frame.h114 + 0]
				t0 &= 252
				mem8[stack + frame.h114 + 0] = t0
				t0 = mem8[stack + frame.h114 + 55]
				t0 |= 128
				mem8[stack + frame.h114 + 55] = t0

				// 2. r = SHAKE256(dom4(0, ctx) || h114[57..114] || msg, 114) mod L
				addr_stack @a0, frame.st
				a1 = mem64[p_s + Ed448SignParams.ctx]
				a2 = mem64[p_s + Ed448SignParams.ctx_len]
				invoke _dom4_init

				addr_stack @a0, frame.st
				addr_stack @a1, frame.h114
				a1 += 57
				a2 = 57
				invoke sha3.absorb

				t0 = mem64[p_s + Ed448SignParams.msg_len]
				if t0 ~= 0 then
					addr_stack @a0, frame.st
					a1 = mem64[p_s + Ed448SignParams.msg]
					a2 = t0
					invoke sha3.absorb
				end

				addr_stack @a0, frame.st
				addr_stack @a1, frame.tmp114
				a2 = 114
				invoke sha3.finish

				addr_stack @a0, frame.r_sc
				addr_stack @a1, frame.tmp114
				invoke _sc_reduce114

				// 3. R = r * B; encode R to sig114[0..57]
				addr_stack @a0, frame.base_pt
				invoke _ed_load_base

				addr_stack @a0, frame.r_pt
				addr_stack @a1, frame.r_sc
				addr_stack @a2, frame.base_pt
				invoke _ed_mul

				a0 = mem64[p_s + Ed448SignParams.sig114]
				addr_stack @a1, frame.r_pt
				invoke _ed_encode

				// 4. k = SHAKE256(dom4(0, ctx) || R(57) || pub57(57) || msg, 114) mod L
				addr_stack @a0, frame.st
				a1 = mem64[p_s + Ed448SignParams.ctx]
				a2 = mem64[p_s + Ed448SignParams.ctx_len]
				invoke _dom4_init

				addr_stack @a0, frame.st
				a1 = mem64[p_s + Ed448SignParams.sig114]
				a2 = 57
				invoke sha3.absorb

				addr_stack @a0, frame.st
				a1 = mem64[p_s + Ed448SignParams.pub57]
				a2 = 57
				invoke sha3.absorb

				t0 = mem64[p_s + Ed448SignParams.msg_len]
				if t0 ~= 0 then
					addr_stack @a0, frame.st
					a1 = mem64[p_s + Ed448SignParams.msg]
					a2 = t0
					invoke sha3.absorb
				end

				addr_stack @a0, frame.st
				addr_stack @a1, frame.tmp114
				a2 = 114
				invoke sha3.finish

				addr_stack @a0, frame.k_sc
				addr_stack @a1, frame.tmp114
				invoke _sc_reduce114

				// 5. S = (r + k * s) mod L
				// k_mont = k * L_r2 * R^-1 = k*R; s_sc = s * k_mont * R^-1 = k * s mod L
				addr_stack @a0, frame.k_sc
				addr_stack @a1, frame.k_sc
				addr @a2, _c448_l_r2
				a3 = modl_s
				invoke _u448_mont_mul

				addr_stack @a0, frame.s_sc
				addr_stack @a1, frame.h114
				addr_stack @a2, frame.k_sc
				a3 = modl_s
				invoke _u448_mont_mul

				addr_stack @a0, frame.s_sc
				addr_stack @a1, frame.r_sc
				addr_stack @a2, frame.s_sc
				a3 = modl_s
				invoke _u448_mod_add

				// Write S (56B LE) + 0x00 to sig114[57..114]
				a0 = mem64[p_s + Ed448SignParams.sig114]
				a0 += 57
				addr_stack @a1, frame.s_sc
				invoke _u448_copy
				a0 = mem64[p_s + Ed448SignParams.sig114]
				t0 = 0
				mem8[a0 + 113] = t0

				ok_s = 1
			end

			addr_stack @a0, frame.h114
			a1 = 240
			invoke ct.memzero
			addr_stack @a0, frame.r_sc
			a1 = 168
			invoke ct.memzero
			addr_stack @a0, frame.r_pt
			a1 = Ed448Point.SIZE
			invoke ct.memzero
			addr_stack @a0, frame.st
			a1 = sha3.Sha3State.SIZE
			invoke ct.memzero

			rv = ok_s
		end
		ret
	end

// ---- ed448_verify_ctx(p: *const Ed448VerifyParams): bool ----
align 4
ed448_verify_ctx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let p_s @ abi.s0, mod_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(tmp114: u8[114], pad0: u8[6], s_sc: U448, k_sc: U448, a_pt: Ed448Point, r_pt: Ed448Point, b_pt: Ed448Point, lhs_pt: Ed448Point, rhs_pt: Ed448Point, c1: U448, c2: U448, st: sha3.Sha3State), align 16
			p_s = a0
			addr @mod_s, _c448_p

			t0 = mem64[p_s + Ed448VerifyParams.ctx_len]
			if t0 >u 255 then
				rv = 0
			else
				// Decode A from pub57
				addr_stack @a0, frame.a_pt
				a1 = mem64[p_s + Ed448VerifyParams.pub57]
				invoke _ed_decode
				if rv == 0 then
					rv = 0
				else
					// Decode R from sig114[0..57]
					addr_stack @a0, frame.r_pt
					a1 = mem64[p_s + Ed448VerifyParams.sig114]
					invoke _ed_decode
					if rv == 0 then
						rv = 0
					else
						// Check S < L (byte 113 must be 0, S_56 < L)
						a1 = mem64[p_s + Ed448VerifyParams.sig114]
						t0 = mem8[a1 + 113]
						if t0 ~= 0 then
							rv = 0
						else
							addr_stack @a0, frame.s_sc
							a1 += 57
							invoke _u448_copy

							addr_stack @a0, frame.s_sc
							addr @a1, _c448_l
							invoke _u448_cmp_lt
							if rv == 0 then
								rv = 0
							else
								// k = SHAKE256(dom4(0, ctx) || R(57) || pub57(57) || msg, 114) mod L
								addr_stack @a0, frame.st
								a1 = mem64[p_s + Ed448VerifyParams.ctx]
								a2 = mem64[p_s + Ed448VerifyParams.ctx_len]
								invoke _dom4_init

								addr_stack @a0, frame.st
								a1 = mem64[p_s + Ed448VerifyParams.sig114]
								a2 = 57
								invoke sha3.absorb

								addr_stack @a0, frame.st
								a1 = mem64[p_s + Ed448VerifyParams.pub57]
								a2 = 57
								invoke sha3.absorb

								t0 = mem64[p_s + Ed448VerifyParams.msg_len]
								if t0 ~= 0 then
									addr_stack @a0, frame.st
									a1 = mem64[p_s + Ed448VerifyParams.msg]
									a2 = t0
									invoke sha3.absorb
								end

								addr_stack @a0, frame.st
								addr_stack @a1, frame.tmp114
								a2 = 114
								invoke sha3.finish

								addr_stack @a0, frame.k_sc
								addr_stack @a1, frame.tmp114
								invoke _sc_reduce114

								// LHS = [S]B; RHS = R + [k]A
								addr_stack @a0, frame.b_pt
								invoke _ed_load_base

								addr_stack @a0, frame.lhs_pt
								addr_stack @a1, frame.s_sc
								addr_stack @a2, frame.b_pt
								invoke _ed_mul

								addr_stack @a0, frame.rhs_pt
								addr_stack @a1, frame.k_sc
								addr_stack @a2, frame.a_pt
								invoke _ed_mul

								addr_stack @a0, frame.rhs_pt
								addr_stack @a1, frame.r_pt
								addr_stack @a2, frame.rhs_pt
								invoke _ed_add

								// Projective equality: X1*Z2 == X2*Z1 AND Y1*Z2 == Y2*Z1
								addr_stack @a0, frame.c1
								addr_stack @a1, frame.lhs_pt
								addr_stack @a2, frame.rhs_pt
								a2 += 112
								a3 = mod_s
								invoke _u448_mont_mul

								addr_stack @a0, frame.c2
								addr_stack @a1, frame.rhs_pt
								addr_stack @a2, frame.lhs_pt
								a2 += 112
								a3 = mod_s
								invoke _u448_mont_mul

								addr_stack @a0, frame.c1
								addr_stack @a1, frame.c2
								invoke _u448_eq
								if rv == 0 then
									rv = 0
								else
									addr_stack @a0, frame.c1
									addr_stack @a1, frame.lhs_pt
									a1 += 56
									addr_stack @a2, frame.rhs_pt
									a2 += 112
									a3 = mod_s
									invoke _u448_mont_mul

									addr_stack @a0, frame.c2
									addr_stack @a1, frame.rhs_pt
									a1 += 56
									addr_stack @a2, frame.lhs_pt
									a2 += 112
									a3 = mod_s
									invoke _u448_mont_mul

									addr_stack @a0, frame.c1
									addr_stack @a1, frame.c2
									invoke _u448_eq
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- ed448_verify(sig114: *const u8, msg: *const u8, msg_len: usize, pub57: *const u8): bool ----
align 4
ed448_verify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		frame save abi.lr, locals(vp: Ed448VerifyParams), align 16
			mem64[stack + frame.vp + Ed448VerifyParams.sig114] = a0
			mem64[stack + frame.vp + Ed448VerifyParams.msg] = a1
			mem64[stack + frame.vp + Ed448VerifyParams.msg_len] = a2
			mem64[stack + frame.vp + Ed448VerifyParams.pub57] = a3
			t0 = 0
			mem64[stack + frame.vp + Ed448VerifyParams.ctx] = t0
			mem64[stack + frame.vp + Ed448VerifyParams.ctx_len] = t0
			addr_stack @a0, frame.vp
			invoke ed448_verify_ctx
		end
		ret
	end

end
