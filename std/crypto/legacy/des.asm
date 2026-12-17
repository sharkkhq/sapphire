// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/des.asm — Layer 1: FIPS 46-3 DES, 3DES (TDEA EDE3), DESX (ECB & CBC + weak-key detector)
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

KEY_SIZE      = 8
KEY_SIZE_3DES = 24
KEY_SIZE_DESX = 24
BLOCK_SIZE    = 8

struct DesKey, layout=c
	sk: u64[16]
end
assert DesKey.SIZE == 128
assert DesKey.sk == 0

struct TripleDesKey, layout=c
	k1: u64[16]
	k2: u64[16]
	k3: u64[16]
end
assert TripleDesKey.SIZE == 384
assert TripleDesKey.k1 == 0
assert TripleDesKey.k2 == 128
assert TripleDesKey.k3 == 256

struct DesxKey, layout=c
	des_k: u64[16]
	pre_white: u64
	post_white: u64
end
assert DesxKey.SIZE == 144
assert DesxKey.des_k == 0
assert DesxKey.pre_white == 128
assert DesxKey.post_white == 136

struct DesCbcParams, layout=c
	key: ptr
	iv: ptr
	src: ptr
	dst: ptr
	len: usize
end
assert DesCbcParams.SIZE == 40
assert DesCbcParams.key == 0
assert DesCbcParams.iv == 8
assert DesCbcParams.src == 16
assert DesCbcParams.dst == 24
assert DesCbcParams.len == 32

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *DesKey, key8: *const u8)
contract init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function is_weak_key(key8: *const u8): bool
contract is_weak_key
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function encrypt_block(k: *const DesKey, in8: *const u8, out8: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 304
	stack_net 0
end

// hydro: function decrypt_block(k: *const DesKey, in8: *const u8, out8: *u8)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 304
	stack_net 0
end

// hydro: function cbc_encrypt(p: *const DesCbcParams): bool
contract cbc_encrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function cbc_decrypt(p: *const DesCbcParams): bool
contract cbc_decrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function init_3des(k: *TripleDesKey, key24: *const u8)
contract init_3des
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function encrypt_block_3des(k: *const TripleDesKey, in8: *const u8, out8: *u8)
contract encrypt_block_3des
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 304
	stack_net 0
end

// hydro: function decrypt_block_3des(k: *const TripleDesKey, in8: *const u8, out8: *u8)
contract decrypt_block_3des
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 304
	stack_net 0
end

// hydro: function cbc_encrypt_3des(p: *const DesCbcParams): bool
contract cbc_encrypt_3des
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function cbc_decrypt_3des(p: *const DesCbcParams): bool
contract cbc_decrypt_3des
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function init_desx(k: *DesxKey, key24: *const u8)
contract init_desx
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function encrypt_block_desx(k: *const DesxKey, in8: *const u8, out8: *u8)
contract encrypt_block_desx
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 304
	stack_net 0
end

// hydro: function decrypt_block_desx(k: *const DesxKey, in8: *const u8, out8: *u8)
contract decrypt_block_desx
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 304
	stack_net 0
end

contract _load_be64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_be64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _shr64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _permute
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _feistel
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _des_crypt_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// ============================================================================
// Read-Only FIPS 46-3 Tables
// ============================================================================

region rodata, align=16

_pc1:
	byte 57, 49, 41, 33, 25, 17,  9
	byte  1, 58, 50, 42, 34, 26, 18
	byte 10,  2, 59, 51, 43, 35, 27
	byte 19, 11,  3, 60, 52, 44, 36
	byte 63, 55, 47, 39, 31, 23, 15
	byte  7, 62, 54, 46, 38, 30, 22
	byte 14,  6, 61, 53, 45, 37, 29
	byte 21, 13,  5, 28, 20, 12,  4

_shifts:
	byte 1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1

_pc2:
	byte 14, 17, 11, 24,  1,  5,  3, 28
	byte 15,  6, 21, 10, 23, 19, 12,  4
	byte 26,  8, 16,  7, 27, 20, 13,  2
	byte 41, 52, 31, 37, 47, 55, 30, 40
	byte 51, 45, 33, 48, 44, 49, 39, 56
	byte 34, 53, 46, 42, 50, 36, 29, 32

_ip:
	byte 58, 50, 42, 34, 26, 18, 10, 2
	byte 60, 52, 44, 36, 28, 20, 12, 4
	byte 62, 54, 46, 38, 30, 22, 14, 6
	byte 64, 56, 48, 40, 32, 24, 16, 8
	byte 57, 49, 41, 33, 25, 17,  9, 1
	byte 59, 51, 43, 35, 27, 19, 11, 3
	byte 61, 53, 45, 37, 29, 21, 13, 5
	byte 63, 55, 47, 39, 31, 23, 15, 7

_fp:
	byte 40, 8, 48, 16, 56, 24, 64, 32
	byte 39, 7, 47, 15, 55, 23, 63, 31
	byte 38, 6, 46, 14, 54, 22, 62, 30
	byte 37, 5, 45, 13, 53, 21, 61, 29
	byte 36, 4, 44, 12, 52, 20, 60, 28
	byte 35, 3, 43, 11, 51, 19, 59, 27
	byte 34, 2, 42, 10, 50, 18, 58, 26
	byte 33, 1, 41,  9, 49, 17, 57, 25

_exp:
	byte 32,  1,  2,  3,  4,  5
	byte  4,  5,  6,  7,  8,  9
	byte  8,  9, 10, 11, 12, 13
	byte 12, 13, 14, 15, 16, 17
	byte 16, 17, 18, 19, 20, 21
	byte 20, 21, 22, 23, 24, 25
	byte 24, 25, 26, 27, 28, 29
	byte 28, 29, 30, 31, 32,  1

_perm_p:
	byte 16,  7, 20, 21, 29, 12, 28, 17
	byte  1, 15, 23, 26,  5, 18, 31, 10
	byte  2,  8, 24, 14, 32, 27,  3,  9
	byte 19, 13, 30,  6, 22, 11,  4, 25

_sboxes:
	// S1
	byte 14,  4, 13,  1,  2, 15, 11,  8,  3, 10,  6, 12,  5,  9,  0,  7
	byte  0, 15,  7,  4, 14,  2, 13,  1, 10,  6, 12, 11,  9,  5,  3,  8
	byte  4,  1, 14,  8, 13,  6,  2, 11, 15, 12,  9,  7,  3, 10,  5,  0
	byte 15, 12,  8,  2,  4,  9,  1,  7,  5, 11,  3, 14, 10,  0,  6, 13
	// S2
	byte 15,  1,  8, 14,  6, 11,  3,  4,  9,  7,  2, 13, 12,  0,  5, 10
	byte  3, 13,  4,  7, 15,  2,  8, 14, 12,  0,  1, 10,  6,  9, 11,  5
	byte  0, 14,  7, 11, 10,  4, 13,  1,  5,  8, 12,  6,  9,  3,  2, 15
	byte 13,  8, 10,  1,  3, 15,  4,  2, 11,  6,  7, 12,  0,  5, 14,  9
	// S3
	byte 10,  0,  9, 14,  6,  3, 15,  5,  1, 13, 12,  7, 11,  4,  2,  8
	byte 13,  7,  0,  9,  3,  4,  6, 10,  2,  8,  5, 14, 12, 11, 15,  1
	byte 13,  6,  4,  9,  8, 15,  3,  0, 11,  1,  2, 12,  5, 10, 14,  7
	byte  1, 10, 13,  0,  6,  9,  8,  7,  4, 15, 14,  3, 11,  5,  2, 12
	// S4
	byte  7, 13, 14,  3,  0,  6,  9, 10,  1,  2,  8,  5, 11, 12,  4, 15
	byte 13,  8, 11,  5,  6, 15,  0,  3,  4,  7,  2, 12,  1, 10, 14,  9
	byte 10,  6,  9,  0, 12, 11,  7, 13, 15,  1,  3, 14,  5,  2,  8,  4
	byte  3, 15,  0,  6, 10,  1, 13,  8,  9,  4,  5, 11, 12,  7,  2, 14
	// S5
	byte  2, 12,  4,  1,  7, 10, 11,  6,  8,  5,  3, 15, 13,  0, 14,  9
	byte 14, 11,  2, 12,  4,  7, 13,  1,  5,  0, 15, 10,  3,  9,  8,  6
	byte  4,  2,  1, 11, 10, 13,  7,  8, 15,  9, 12,  5,  6,  3,  0, 14
	byte 11,  8, 12,  7,  1, 14,  2, 13,  6, 15,  0,  9, 10,  4,  5,  3
	// S6
	byte 12,  1, 10, 15,  9,  2,  6,  8,  0, 13,  3,  4, 14,  7,  5, 11
	byte 10, 15,  4,  2,  7, 12,  9,  5,  6,  1, 13, 14,  0, 11,  3,  8
	byte  9, 14, 15,  5,  2,  8, 12,  3,  7,  0,  4, 10,  1, 13, 11,  6
	byte  4,  3,  2, 12,  9,  5, 15, 10, 11, 14,  1,  7,  6,  0,  8, 13
	// S7
	byte  4, 11,  2, 14, 15,  0,  8, 13,  3, 12,  9,  7,  5, 10,  6,  1
	byte 13,  0, 11,  7,  4,  9,  1, 10, 14,  3,  5, 12,  2, 15,  8,  6
	byte  1,  4, 11, 13, 12,  3,  7, 14, 10, 15,  6,  8,  0,  5,  9,  2
	byte  6, 11, 13,  8,  1,  4, 10,  7,  9,  5,  0, 15, 14,  2,  3, 12
	// S8
	byte 13,  2,  8,  4,  6, 15, 11,  1, 10,  9,  3, 14,  5,  0, 12,  7
	byte  1, 15, 13,  8, 10,  3,  7,  4, 12,  5,  6, 11,  0, 14,  9,  2
	byte  7, 11,  4,  1,  9, 12, 14,  2,  0,  6, 10, 13, 15,  3,  5,  8
	byte  2,  1, 14,  7,  4, 10,  8, 13, 15, 12,  9,  0,  3,  5,  6, 11

	align 8
_parity_mask:
	qword 0xfefefefefefefefe
_weak_keys:
	// 4 weak + 12 semi-weak DES keys with parity bits masked off (& 0xfefefefefefefefe)
	qword 0x0000000000000000, 0xfefefefefefefefe
	qword 0xe0e0e0e0f0f0f0f0, 0x1e1e1e1e0e0e0e0e
	qword 0x00fe00fe00fe00fe, 0xfe00fe00fe00fe00
	qword 0x1ee01ee00ef00ef0, 0xe01ee01ef00ef00e
	qword 0x00e000e000f000f0, 0xe000e000f000f000
	qword 0x1efe1efe0efe0efe, 0xfe1efe1efe0efe0e
	qword 0x001e001e000e000e, 0x1e001e000e000e00
	qword 0xe0fee0fef0fef0fe, 0xfee0fee0fef0fef0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

_load_be64:
	do
		let src @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		t0 = mem8[src + 0]
		t0 <<= 56
		t1 = mem8[src + 1]
		t1 <<= 48
		t0 |= t1
		t1 = mem8[src + 2]
		t1 <<= 40
		t0 |= t1
		t1 = mem8[src + 3]
		t1 <<= 32
		t0 |= t1
		t1 = mem8[src + 4]
		t1 <<= 24
		t0 |= t1
		t1 = mem8[src + 5]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[src + 6]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[src + 7]
		t0 |= t1
		rv := t0
		ret
	end

_store_be64:
	do
		let dst @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0

		t0 := val
		t0 >>= 56
		mem8[dst + 0] = t0
		t0 := val
		t0 >>= 48
		mem8[dst + 1] = t0
		t0 := val
		t0 >>= 40
		mem8[dst + 2] = t0
		t0 := val
		t0 >>= 32
		mem8[dst + 3] = t0
		t0 := val
		t0 >>= 24
		mem8[dst + 4] = t0
		t0 := val
		t0 >>= 16
		mem8[dst + 5] = t0
		t0 := val
		t0 >>= 8
		mem8[dst + 6] = t0
		mem8[dst + 7] = val
		ret
	end

// Portable logical right shift by n (0..63) without architecture-specific shift regs
_shr64:
	do
		let val @ abi.arg0, n @ abi.arg1
		let t0 @ abi.t0
		let rv @ abi.ret0

		t0 := n
		t0 &= 32
		if t0 ~= 0 then
			val >>= 32
		end
		t0 := n
		t0 &= 16
		if t0 ~= 0 then
			val >>= 16
		end
		t0 := n
		t0 &= 8
		if t0 ~= 0 then
			val >>= 8
		end
		t0 := n
		t0 &= 4
		if t0 ~= 0 then
			val >>= 4
		end
		t0 := n
		t0 &= 2
		if t0 ~= 0 then
			val >>= 2
		end
		t0 := n
		t0 &= 1
		if t0 ~= 0 then
			val >>= 1
		end
		rv := val
		ret
	end

// _permute(src: u64, table: *const u8, count: u64, src_bits: u64) -> u64
_permute:
	do
		let in_src @ abi.arg0, in_tbl @ abi.arg1, in_cnt @ abi.arg2, in_bits @ abi.arg3
		let src_v @ abi.s0, tbl @ abi.s1, cnt @ abi.s2, bits_v @ abi.s3, acc @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			src_v = in_src
			tbl = in_tbl
			cnt = in_cnt
			bits_v = in_bits
			acc = 0
			while cnt ~= 0 do
				t0 = mem8[tbl]
				tbl += 1
				a1 = bits_v
				a1 -= t0
				a0 = src_v
				invoke _shr64
				rv &= 1
				acc <<= 1
				acc |= rv
				cnt -= 1
			end
			rv := acc
		end
		ret
	end

// _feistel(r32: u64, sk48: u64) -> u64 (32-bit result)
_feistel:
	do
		let in_r @ abi.arg0, in_sk @ abi.arg1
		let ex @ abi.s0, sb_p @ abi.s1, out32 @ abi.s2, idx @ abi.s3, sk_v @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			sk_v = in_sk
			a0 := in_r
			addr.near @a1, _exp
			a2 = 48
			a3 = 32
			invoke _permute
			ex = rv
			ex ~= sk_v

			addr.near @sb_p, _sboxes
			out32 = 0
			idx = 0
			while idx <u 8 do
				// Extract 6-bit chunk: shift = 42 - idx * 6
				t0 = idx
				t1 = idx
				t0 <<= 2
				t1 <<= 1
				t0 += t1
				a1 = 42
				a1 -= t0
				a0 = ex
				invoke _shr64
				rv &= 0x3f

				// row = ((b & 0x20) >> 4) | (b & 1); col = (b >> 1) & 0x0f; off = row * 16 + col
				t0 = rv
				t0 &= 0x20
				t1 = rv
				t1 &= 1
				t1 <<= 4
				t0 |= t1
				t1 = rv
				t1 >>= 1
				t1 &= 0x0f
				t0 |= t1

				t1 = idx
				t1 <<= 6
				t0 += t1
				t0 = mem8[sb_p + t0]
				out32 <<= 4
				out32 |= t0
				idx += 1
			end

			a0 = out32
			addr.near @a1, _perm_p
			a2 = 32
			a3 = 32
			invoke _permute
		end
		ret
	end

init:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1
		let kp @ abi.s0, c_reg @ abi.s1, d_reg @ abi.s2, idx @ abi.s3, sh_p @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			kp = in_k
			a0 = in_key
			invoke _load_be64
			a0 := rv
			addr.near @a1, _pc1
			a2 = 56
			a3 = 64
			invoke _permute

			c_reg = rv
			c_reg >>= 28
			c_reg &= 0x0fffffff
			d_reg = rv
			d_reg &= 0x0fffffff

			addr.near @sh_p, _shifts
			idx = 0
			while idx <u 16 do
				t0 = mem8[sh_p + idx]
				if t0 == 1 then
					t1 = c_reg
					t1 >>= 27
					c_reg <<= 1
					c_reg |= t1
					c_reg &= 0x0fffffff

					t1 = d_reg
					t1 >>= 27
					d_reg <<= 1
					d_reg |= t1
					d_reg &= 0x0fffffff
				else
					t1 = c_reg
					t1 >>= 26
					c_reg <<= 2
					c_reg |= t1
					c_reg &= 0x0fffffff

					t1 = d_reg
					t1 >>= 26
					d_reg <<= 2
					d_reg |= t1
					d_reg &= 0x0fffffff
				end

				a0 = c_reg
				a0 <<= 28
				a0 |= d_reg
				addr.near @a1, _pc2
				a2 = 48
				a3 = 56
				invoke _permute
				mem64[kp + idx * 8] = rv
				idx += 1
			end
		end
		ret
	end

is_weak_key:
	do
		let in_key @ abi.arg0
		let tbl @ abi.s0, idx @ abi.s1
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			a0 := in_key
			invoke _load_be64
			addr.near @tbl, _parity_mask
			t0 = mem64[tbl]
			rv &= t0

			addr.near @tbl, _weak_keys
			idx = 0
			t0 = 0
			while idx <u 16 do
				t1 = mem64[tbl + idx * 8]
				if rv == t1 then
					t0 = 1
				end
				idx += 1
			end
			rv := t0
		end
		ret
	end

// _des_crypt_u64(k: *const DesKey, blk: u64, dec: u64) -> u64
_des_crypt_u64:
	do
		let in_k @ abi.arg0, in_blk @ abi.arg1, in_dec @ abi.arg2
		let kp @ abi.s0, lv @ abi.s1, rv_w @ abi.s2, idx @ abi.s3, dec @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			kp = in_k
			dec = in_dec

			a0 = in_blk
			addr.near @a1, _ip
			a2 = 64
			a3 = 64
			invoke _permute

			lv = rv
			lv >>= 32
			rv_w:32 := rv:32

			idx = 0
			while idx <u 16 do
				if dec ~= 0 then
					t0 = 15
					t0 -= idx
				else
					t0 = idx
				end
				a0 = rv_w
				a1 = mem64[kp + t0 * 8]
				invoke _feistel
				t0 = lv
				t0 ~= rv
				lv = rv_w
				rv_w = t0
				idx += 1
			end

			a0 = rv_w
			a0 <<= 32
			a0 |= lv
			addr.near @a1, _fp
			a2 = 64
			a3 = 64
			invoke _permute
		end
		ret
	end

encrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, dst @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			dst = in_dst
			a0 = in_src
			invoke _load_be64
			a1 := rv
			a0 = kp
			a2 = 0
			invoke _des_crypt_u64
			a1 := rv
			a0 = dst
			invoke _store_be64
		end
		ret
	end

decrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, dst @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			dst = in_dst
			a0 = in_src
			invoke _load_be64
			a1 := rv
			a0 = kp
			a2 = 1
			invoke _des_crypt_u64
			a1 := rv
			a0 = dst
			invoke _store_be64
		end
		ret
	end

cbc_encrypt:
	do
		let in_p @ abi.arg0
		let kp @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, chain @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(iv_p: u64), align 16
			rem = mem64[in_p + DesCbcParams.len]
			t0 = rem
			t0 &= 7
			if t0 ~= 0 then
				rv = 0
			else
				kp = mem64[in_p + DesCbcParams.key]
				t0 = mem64[in_p + DesCbcParams.iv]
				mem64[stack + frame.iv_p] = t0
				src = mem64[in_p + DesCbcParams.src]
				dst = mem64[in_p + DesCbcParams.dst]

				a0 = t0
				invoke _load_be64
				chain = rv

				while rem ~= 0 do
					a0 = src
					invoke _load_be64
					rv ~= chain
					a1 := rv
					a0 = kp
					a2 = 0
					invoke _des_crypt_u64
					chain = rv
					a0 = dst
					a1 = chain
					invoke _store_be64
					src += 8
					dst += 8
					rem -= 8
				end

				a0 = mem64[stack + frame.iv_p]
				a1 = chain
				invoke _store_be64
				rv = 1
			end
		end
		ret
	end

cbc_decrypt:
	do
		let in_p @ abi.arg0
		let kp @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, chain @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(iv_p: u64, ct: u64), align 16
			rem = mem64[in_p + DesCbcParams.len]
			t0 = rem
			t0 &= 7
			if t0 ~= 0 then
				rv = 0
			else
				kp = mem64[in_p + DesCbcParams.key]
				t0 = mem64[in_p + DesCbcParams.iv]
				mem64[stack + frame.iv_p] = t0
				src = mem64[in_p + DesCbcParams.src]
				dst = mem64[in_p + DesCbcParams.dst]

				a0 = t0
				invoke _load_be64
				chain = rv

				while rem ~= 0 do
					a0 = src
					invoke _load_be64
					mem64[stack + frame.ct] = rv
					a1 := rv
					a0 = kp
					a2 = 1
					invoke _des_crypt_u64
					rv ~= chain
					a1 := rv
					a0 = dst
					invoke _store_be64
					chain = mem64[stack + frame.ct]
					src += 8
					dst += 8
					rem -= 8
				end

				a0 = mem64[stack + frame.iv_p]
				a1 = chain
				invoke _store_be64
				rv = 1
			end
		end
		ret
	end

init_3des:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1
		let kp @ abi.s0, keyp @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			keyp = in_key

			a0 = kp
			a1 = keyp
			invoke init

			a0 = kp
			a0 += TripleDesKey.k2
			a1 = keyp
			a1 += 8
			invoke init

			a0 = kp
			a0 += TripleDesKey.k3
			a1 = keyp
			a1 += 16
			invoke init
		end
		ret
	end

encrypt_block_3des:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, dst @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			dst = in_dst
			a0 = in_src
			invoke _load_be64

			a1 := rv
			a0 = kp
			a2 = 0
			invoke _des_crypt_u64

			a1 := rv
			a0 = kp
			a0 += TripleDesKey.k2
			a2 = 1
			invoke _des_crypt_u64

			a1 := rv
			a0 = kp
			a0 += TripleDesKey.k3
			a2 = 0
			invoke _des_crypt_u64

			a1 := rv
			a0 = dst
			invoke _store_be64
		end
		ret
	end

decrypt_block_3des:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, dst @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			dst = in_dst
			a0 = in_src
			invoke _load_be64

			a1 := rv
			a0 = kp
			a0 += TripleDesKey.k3
			a2 = 1
			invoke _des_crypt_u64

			a1 := rv
			a0 = kp
			a0 += TripleDesKey.k2
			a2 = 0
			invoke _des_crypt_u64

			a1 := rv
			a0 = kp
			a2 = 1
			invoke _des_crypt_u64

			a1 := rv
			a0 = dst
			invoke _store_be64
		end
		ret
	end

cbc_encrypt_3des:
	do
		let in_p @ abi.arg0
		let kp @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, chain @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(iv_p: u64), align 16
			rem = mem64[in_p + DesCbcParams.len]
			t0 = rem
			t0 &= 7
			if t0 ~= 0 then
				rv = 0
			else
				kp = mem64[in_p + DesCbcParams.key]
				t0 = mem64[in_p + DesCbcParams.iv]
				mem64[stack + frame.iv_p] = t0
				src = mem64[in_p + DesCbcParams.src]
				dst = mem64[in_p + DesCbcParams.dst]

				a0 = t0
				invoke _load_be64
				chain = rv

				while rem ~= 0 do
					a0 = src
					invoke _load_be64
					rv ~= chain

					a1 := rv
					a0 = kp
					a2 = 0
					invoke _des_crypt_u64

					a1 := rv
					a0 = kp
					a0 += TripleDesKey.k2
					a2 = 1
					invoke _des_crypt_u64

					a1 := rv
					a0 = kp
					a0 += TripleDesKey.k3
					a2 = 0
					invoke _des_crypt_u64

					chain = rv
					a0 = dst
					a1 = chain
					invoke _store_be64
					src += 8
					dst += 8
					rem -= 8
				end

				a0 = mem64[stack + frame.iv_p]
				a1 = chain
				invoke _store_be64
				rv = 1
			end
		end
		ret
	end

cbc_decrypt_3des:
	do
		let in_p @ abi.arg0
		let kp @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, chain @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(iv_p: u64, ct: u64), align 16
			rem = mem64[in_p + DesCbcParams.len]
			t0 = rem
			t0 &= 7
			if t0 ~= 0 then
				rv = 0
			else
				kp = mem64[in_p + DesCbcParams.key]
				t0 = mem64[in_p + DesCbcParams.iv]
				mem64[stack + frame.iv_p] = t0
				src = mem64[in_p + DesCbcParams.src]
				dst = mem64[in_p + DesCbcParams.dst]

				a0 = t0
				invoke _load_be64
				chain = rv

				while rem ~= 0 do
					a0 = src
					invoke _load_be64
					mem64[stack + frame.ct] = rv

					a1 := rv
					a0 = kp
					a0 += TripleDesKey.k3
					a2 = 1
					invoke _des_crypt_u64

					a1 := rv
					a0 = kp
					a0 += TripleDesKey.k2
					a2 = 0
					invoke _des_crypt_u64

					a1 := rv
					a0 = kp
					a2 = 1
					invoke _des_crypt_u64

					rv ~= chain
					a1 := rv
					a0 = dst
					invoke _store_be64
					chain = mem64[stack + frame.ct]
					src += 8
					dst += 8
					rem -= 8
				end

				a0 = mem64[stack + frame.iv_p]
				a1 = chain
				invoke _store_be64
				rv = 1
			end
		end
		ret
	end

init_desx:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1
		let kp @ abi.s0, keyp @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			keyp = in_key

			a0 = kp
			a1 = keyp
			invoke init

			a0 = keyp
			a0 += 8
			invoke _load_be64
			mem64[kp + DesxKey.pre_white] = rv

			a0 = keyp
			a0 += 16
			invoke _load_be64
			mem64[kp + DesxKey.post_white] = rv
		end
		ret
	end

encrypt_block_desx:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, dst @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			dst = in_dst
			a0 = in_src
			invoke _load_be64
			t0 = mem64[kp + DesxKey.pre_white]
			rv ~= t0

			a1 := rv
			a0 = kp
			a2 = 0
			invoke _des_crypt_u64
			t0 = mem64[kp + DesxKey.post_white]
			rv ~= t0

			a1 := rv
			a0 = dst
			invoke _store_be64
		end
		ret
	end

decrypt_block_desx:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, dst @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			kp = in_k
			dst = in_dst
			a0 = in_src
			invoke _load_be64
			t0 = mem64[kp + DesxKey.post_white]
			rv ~= t0

			a1 := rv
			a0 = kp
			a2 = 1
			invoke _des_crypt_u64
			t0 = mem64[kp + DesxKey.pre_white]
			rv ~= t0

			a1 := rv
			a0 = dst
			invoke _store_be64
		end
		ret
	end
end
