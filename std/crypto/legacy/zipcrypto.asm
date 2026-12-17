// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/zipcrypto.asm — Layer 1: PKZIP APPNOTE Traditional 3-Key Stream Cipher
// Uses std/hash/crc32.asm (IEEE 802.3 polynomial 0xEDB88320).
// Dependencies: std/hash/crc32.asm (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: text (callers must also emit crc32.rodata and crc32.text)

module_version 1, 0, 0

import "std/hash/crc32.asm" as crc32

KEY0_INIT = 0x12345678
KEY1_INIT = 0x23456789
KEY2_INIT = 0x34567890
LCG_MUL = 134775813

struct ZipCryptoState, layout=c
	keys: u32[3]
end
assert ZipCryptoState.SIZE == 12
assert ZipCryptoState.keys == 0

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *ZipCryptoState, password: *const u8, pw_len: usize)
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function encrypt(st: *ZipCryptoState, src: *const u8, dst: *u8, len: usize)
contract encrypt
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function decrypt(st: *ZipCryptoState, src: *const u8, dst: *u8, len: usize)
contract decrypt
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _update_keys
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _decrypt_byte
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Return next keystream byte: ((temp * (temp ^ 1)) >> 8) & 0xff, where temp = (key2 | 2) & 0xffff
_decrypt_byte:
	do
		let st @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		t0 = mem32[st + 8]
		t0 |= 2
		t0 &= 0xffff
		t1 := t0
		t1 ~= 1
		t0 *= t1
		t0 >>= 8
		t0 &= 0xff
		rv := t0
		ret
	end

// Update the 3 PKZIP keys with a single plaintext byte using std/hash/crc32.asm.
_update_keys:
	do
		let in_st @ abi.arg0, in_byte @ abi.arg1
		let st @ abi.s0, tmpk @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, locals(ch: u8), align 16
			st = in_st
			mem8[stack + frame.ch] = in_byte

			// key0 = crc32_raw(key0, ch) = ~crc32.update(~key0, &ch, 1)
			a0 = mem32[st + 0]
			a0:32 = ~a0:32
			addr_stack @a1, frame.ch
			a2 = 1
			invoke crc32.update
			rv:32 = ~rv:32
			mem32[st + 0] = rv:32

			// key1 = ((key1 + (key0 & 0xff)) * 134775813 + 1) mod 2^32
			t0:32 := rv:32
			t0 &= 0xff
			tmpk = mem32[st + 4]
			tmpk:32 += t0:32
			movi @t0, LCG_MUL
			tmpk:32 *= t0:32
			tmpk:32 += 1
			mem32[st + 4] = tmpk:32

			// key2 = crc32_raw(key2, key1 >> 24)
			tmpk:32 >>= 24
			mem8[stack + frame.ch] = tmpk
			a0 = mem32[st + 8]
			a0:32 = ~a0:32
			addr_stack @a1, frame.ch
			a2 = 1
			invoke crc32.update
			rv:32 = ~rv:32
			mem32[st + 8] = rv:32
		end
		ret
	end

init:
	do
		let in_st @ abi.arg0, in_pw @ abi.arg1, in_len @ abi.arg2
		let st @ abi.s0, pw @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			st = in_st
			pw = in_pw
			rem = in_len

			movi @t0, KEY0_INIT
			mem32[st + 0] = t0:32
			movi @t0, KEY1_INIT
			mem32[st + 4] = t0:32
			movi @t0, KEY2_INIT
			mem32[st + 8] = t0:32

			while rem >u 0 do
				a0 = st
				a1 = mem8[pw]
				invoke _update_keys
				pw += 1
				rem -= 1
			end
		end
		ret
	end

encrypt:
	do
		let in_st @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2, in_len @ abi.arg3
		let st @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, ptb @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			st = in_st
			src = in_src
			dst = in_dst
			rem = in_len

			while rem >u 0 do
				ptb = mem8[src]
				a0 = st
				invoke _decrypt_byte
				rv ~= ptb
				mem8[dst] = rv
				a0 = st
				a1 = ptb
				invoke _update_keys
				src += 1
				dst += 1
				rem -= 1
			end
		end
		ret
	end

decrypt:
	do
		let in_st @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2, in_len @ abi.arg3
		let st @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, ptb @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			st = in_st
			src = in_src
			dst = in_dst
			rem = in_len

			while rem >u 0 do
				ptb = mem8[src]
				a0 = st
				invoke _decrypt_byte
				ptb ~= rv
				mem8[dst] = ptb
				a0 = st
				a1 = ptb
				invoke _update_keys
				src += 1
				dst += 1
				rem -= 1
			end
		end
		ret
	end
end
