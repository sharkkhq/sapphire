// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/magma.asm — Layer 1: GOST 28147-89 / GOST R 34.12-2015 Magma Block Cipher
// 256-bit key, 64-bit block, 32 Feistel rounds.
// Default id-tc26-gost-28147-param-Z S-box via `init`, plus custom 128-byte S-box via `init_with_sbox`.
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

KEY_SIZE = 32
BLOCK_SIZE = 8
SBOX_SIZE = 128
ROUNDS = 32

struct MagmaKey, layout=c
	rk: u32[8]
	sbox: u8[128]
end
assert MagmaKey.SIZE == 160
assert MagmaKey.rk == 0
assert MagmaKey.sbox == 32

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *MagmaKey, key32: *const u8)
contract init
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function init_with_sbox(k: *MagmaKey, key32: *const u8, sbox128: *const u8)
contract init_with_sbox
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function encrypt_block(k: *const MagmaKey, in8: *const u8, out8: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function decrypt_block(k: *const MagmaKey, in8: *const u8, out8: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _load_be32
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_be32
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _g_func
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _crypt_dir
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16
// id-tc26-gost-28147-param-Z (GOST R 34.12-2015 Magma), pi_0 (lowest nibble) .. pi_7 (highest nibble)
_default_sbox:
	byte 12, 4, 6, 2, 10, 5, 11, 9, 14, 8, 13, 7, 0, 3, 15, 1
	byte 6, 8, 2, 3, 9, 10, 5, 12, 1, 14, 4, 7, 11, 13, 0, 15
	byte 11, 3, 5, 8, 2, 15, 10, 13, 14, 1, 7, 4, 12, 9, 6, 0
	byte 12, 8, 2, 1, 13, 4, 15, 6, 7, 0, 10, 5, 3, 14, 9, 11
	byte 7, 15, 5, 10, 8, 1, 6, 13, 0, 9, 3, 14, 11, 4, 2, 12
	byte 5, 13, 15, 6, 9, 2, 12, 10, 11, 7, 8, 1, 4, 3, 14, 0
	byte 8, 14, 2, 5, 6, 9, 1, 12, 15, 4, 11, 0, 13, 10, 3, 7
	byte 1, 7, 14, 13, 0, 5, 8, 3, 4, 15, 10, 6, 9, 12, 11, 2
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

// g(rk, a, sbox_ptr) = rotl32(t((a + rk) mod 2^32), 11)
_g_func:
	do
		let rkw @ abi.arg0, av @ abi.arg1, sbp @ abi.arg2
		let acc @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		rkw:32 += av:32
		acc = 0

		// Nibble 0..7 (pi_0 at offset 0, pi_1 at +16, ..., pi_7 at +112)
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		acc:32 |= t1:32

		sbp += 16
		rkw:32 >>= 4
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		t1:32 <<= 4
		acc:32 |= t1:32

		sbp += 16
		rkw:32 >>= 4
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		t1:32 <<= 8
		acc:32 |= t1:32

		sbp += 16
		rkw:32 >>= 4
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		t1:32 <<= 12
		acc:32 |= t1:32

		sbp += 16
		rkw:32 >>= 4
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		t1:32 <<= 16
		acc:32 |= t1:32

		sbp += 16
		rkw:32 >>= 4
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		t1:32 <<= 20
		acc:32 |= t1:32

		sbp += 16
		rkw:32 >>= 4
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		t1:32 <<= 24
		acc:32 |= t1:32

		sbp += 16
		rkw:32 >>= 4
		t0:32 := rkw:32
		t0 &= 15
		t1 = mem8[sbp + t0]
		t1 &= 15
		t1:32 <<= 28
		acc:32 |= t1:32

		// rotl32(acc, 11)
		t0:32 := acc:32
		t0:32 <<= 11
		t1:32 := acc:32
		t1:32 >>= 21
		t0:32 |= t1:32
		rv:32 := t0:32
		ret
	end

init_with_sbox:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1, in_sbox @ abi.arg2
		let kp @ abi.s0, keyp @ abi.s1, sbp @ abi.s2, idx @ abi.s3
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			kp = in_k
			keyp = in_key
			if in_sbox == 0 then
				addr.near @sbp, _default_sbox
			else
				sbp = in_sbox
			end

			idx = 0
			while idx <u 8 do
				t0 = idx
				t0 <<= 2
				a0 = keyp
				a0 += t0
				invoke _load_be32
				mem32[kp + idx * 4] = rv:32
				idx += 1
			end

			kp += MagmaKey.sbox
			idx = 0
			while idx <u SBOX_SIZE do
				t0 = mem8[sbp + idx]
				t0 &= 15
				mem8[kp + idx] = t0
				idx += 1
			end
		end
		ret
	end

init:
	do
		let a2 @ abi.arg2
		a2 = 0
		tail_invoke init_with_sbox
	end

_crypt_dir:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2, in_dir @ abi.arg3
		let kp @ abi.s0, hi @ abi.s1, lo @ abi.s2, idx @ abi.s3, dir @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(out_p: u64), align 16
			kp = in_k
			dir = in_dir
			mem64[stack + frame.out_p] = in_dst

			a0 = in_src
			invoke _load_be32
			hi:32 := rv:32

			a0 = in_src
			a0 += 4
			invoke _load_be32
			lo:32 := rv:32

			idx = 0
			while idx <u ROUNDS do
				if dir == 0 then
					// Encrypt: K0..K7 x3, then K7..K0
					if idx <u 24 then
						t0 = idx
						t0 &= 7
					else
						t0 = 31
						t0 -= idx
					end
				else
					// Decrypt: K0..K7, then K7..K0 x3
					if idx <u 8 then
						t0 = idx
					else
						t1 = idx
						t1 &= 7
						t0 = 7
						t0 -= t1
					end
				end

				a0 = mem32[kp + t0 * 4]
				a1:32 := lo:32
				a2 = kp
				a2 += MagmaKey.sbox
				invoke _g_func

				hi:32 ~= rv:32
				if idx <u 31 then
					t0:32 := hi:32
					hi:32 := lo:32
					lo:32 := t0:32
				end

				idx += 1
			end

			kp = mem64[stack + frame.out_p]
			a0 = kp
			a1:32 := hi:32
			invoke _store_be32

			a0 = kp
			a0 += 4
			a1:32 := lo:32
			invoke _store_be32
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
