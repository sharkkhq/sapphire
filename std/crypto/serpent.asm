// std/crypto/serpent.asm — Layer 1: Bitsliced Serpent Block Cipher (128/192/256-bit keys)
// Constant-time bitsliced S-boxes with ZERO table lookups and ZERO rodata.
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: text

module_version 1, 0, 0

// ---- Constants ----
BLOCK_SIZE = 16
KEY_SIZE_128 = 16
KEY_SIZE_192 = 24
KEY_SIZE_256 = 32

// ---- Serpent Expanded Key Schedule (528 bytes, C layout) ----
struct SerpentKey, layout=c
	rk: u32[132] // +0..527  33 round keys (4 x u32 each)
end
assert SerpentKey.SIZE == 528
assert SerpentKey.rk == 0

// ============================================================================
// Contracts
// ============================================================================

contract _sbox_fwd
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _sbox_inv
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init(k: *SerpentKey, key: *const u8, key_len: usize): bool
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// hydro: function encrypt_block(k: *const SerpentKey, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decrypt_block(k: *const SerpentKey, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Internal: _sbox_fwd(st: *u32, sbox_idx: u64) — bitsliced S0..S7 (zero tables)
align 4
_sbox_fwd:
	do
		let st @ abi.arg0, idx @ abi.arg1
		let r_0 @ abi.s0, r_1 @ abi.s1, r_2 @ abi.s2, r_3 @ abi.s3, r_4 @ abi.s4
		let m32 @ abi.t0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			r_0 = mem32[st + 0]
			r_1 = mem32[st + 4]
			r_2 = mem32[st + 8]
			r_3 = mem32[st + 12]
			movi @m32, 0xffffffff

			match idx
				when 0 then
					r_3:32 ^= r_0:32
					r_4:32 := r_1:32
					r_1:32 &= r_3:32
					r_4:32 ^= r_2:32
					r_1:32 ^= r_0:32
					r_0:32 |= r_3:32
					r_0:32 ^= r_4:32
					r_4:32 ^= r_3:32
					r_3:32 ^= r_2:32
					r_2:32 |= r_1:32
					r_2:32 ^= r_4:32
					r_4:32 ^= m32:32
					r_4:32 |= r_1:32
					r_1:32 ^= r_3:32
					r_1:32 ^= r_4:32
					r_3:32 |= r_0:32
					r_1:32 ^= r_3:32
					r_4:32 ^= r_3:32
					mem32[st + 0] = r_1:32
					mem32[st + 4] = r_4:32
					mem32[st + 8] = r_2:32
					mem32[st + 12] = r_0:32
				when 1 then
					r_0:32 ^= m32:32
					r_2:32 ^= m32:32
					r_4:32 := r_0:32
					r_0:32 &= r_1:32
					r_2:32 ^= r_0:32
					r_0:32 |= r_3:32
					r_3:32 ^= r_2:32
					r_1:32 ^= r_0:32
					r_0:32 ^= r_4:32
					r_4:32 |= r_1:32
					r_1:32 ^= r_3:32
					r_2:32 |= r_0:32
					r_2:32 &= r_4:32
					r_0:32 ^= r_1:32
					r_1:32 &= r_2:32
					r_1:32 ^= r_0:32
					r_0:32 &= r_2:32
					r_0:32 ^= r_4:32
					mem32[st + 0] = r_2:32
					mem32[st + 4] = r_0:32
					mem32[st + 8] = r_3:32
					mem32[st + 12] = r_1:32
				when 2 then
					r_4:32 := r_0:32
					r_0:32 &= r_2:32
					r_0:32 ^= r_3:32
					r_2:32 ^= r_1:32
					r_2:32 ^= r_0:32
					r_3:32 |= r_4:32
					r_3:32 ^= r_1:32
					r_4:32 ^= r_2:32
					r_1:32 := r_3:32
					r_3:32 |= r_4:32
					r_3:32 ^= r_0:32
					r_0:32 &= r_1:32
					r_4:32 ^= r_0:32
					r_1:32 ^= r_3:32
					r_1:32 ^= r_4:32
					r_4:32 ^= m32:32
					mem32[st + 0] = r_2:32
					mem32[st + 4] = r_3:32
					mem32[st + 8] = r_1:32
					mem32[st + 12] = r_4:32
				when 3 then
					r_4:32 := r_0:32
					r_0:32 |= r_3:32
					r_3:32 ^= r_1:32
					r_1:32 &= r_4:32
					r_4:32 ^= r_2:32
					r_2:32 ^= r_3:32
					r_3:32 &= r_0:32
					r_4:32 |= r_1:32
					r_3:32 ^= r_4:32
					r_0:32 ^= r_1:32
					r_4:32 &= r_0:32
					r_1:32 ^= r_3:32
					r_4:32 ^= r_2:32
					r_1:32 |= r_0:32
					r_1:32 ^= r_2:32
					r_0:32 ^= r_3:32
					r_2:32 := r_1:32
					r_1:32 |= r_3:32
					r_1:32 ^= r_0:32
					mem32[st + 0] = r_1:32
					mem32[st + 4] = r_2:32
					mem32[st + 8] = r_3:32
					mem32[st + 12] = r_4:32
				when 4 then
					r_1:32 ^= r_3:32
					r_3:32 ^= m32:32
					r_2:32 ^= r_3:32
					r_3:32 ^= r_0:32
					r_4:32 := r_1:32
					r_1:32 &= r_3:32
					r_1:32 ^= r_2:32
					r_4:32 ^= r_3:32
					r_0:32 ^= r_4:32
					r_2:32 &= r_4:32
					r_2:32 ^= r_0:32
					r_0:32 &= r_1:32
					r_3:32 ^= r_0:32
					r_4:32 |= r_1:32
					r_4:32 ^= r_0:32
					r_0:32 |= r_3:32
					r_0:32 ^= r_2:32
					r_2:32 &= r_3:32
					r_0:32 ^= m32:32
					r_4:32 ^= r_2:32
					mem32[st + 0] = r_1:32
					mem32[st + 4] = r_4:32
					mem32[st + 8] = r_0:32
					mem32[st + 12] = r_3:32
				when 5 then
					r_0:32 ^= r_1:32
					r_1:32 ^= r_3:32
					r_3:32 ^= m32:32
					r_4:32 := r_1:32
					r_1:32 &= r_0:32
					r_2:32 ^= r_3:32
					r_1:32 ^= r_2:32
					r_2:32 |= r_4:32
					r_4:32 ^= r_3:32
					r_3:32 &= r_1:32
					r_3:32 ^= r_0:32
					r_4:32 ^= r_1:32
					r_4:32 ^= r_2:32
					r_2:32 ^= r_0:32
					r_0:32 &= r_3:32
					r_2:32 ^= m32:32
					r_0:32 ^= r_4:32
					r_4:32 |= r_3:32
					r_2:32 ^= r_4:32
					mem32[st + 0] = r_1:32
					mem32[st + 4] = r_3:32
					mem32[st + 8] = r_0:32
					mem32[st + 12] = r_2:32
				when 6 then
					r_2:32 ^= m32:32
					r_4:32 := r_3:32
					r_3:32 &= r_0:32
					r_0:32 ^= r_4:32
					r_3:32 ^= r_2:32
					r_2:32 |= r_4:32
					r_1:32 ^= r_3:32
					r_2:32 ^= r_0:32
					r_0:32 |= r_1:32
					r_2:32 ^= r_1:32
					r_4:32 ^= r_0:32
					r_0:32 |= r_3:32
					r_0:32 ^= r_2:32
					r_4:32 ^= r_3:32
					r_4:32 ^= r_0:32
					r_3:32 ^= m32:32
					r_2:32 &= r_4:32
					r_2:32 ^= r_3:32
					mem32[st + 0] = r_0:32
					mem32[st + 4] = r_1:32
					mem32[st + 8] = r_4:32
					mem32[st + 12] = r_2:32
				when 7 then
					r_4:32 := r_1:32
					r_1:32 |= r_2:32
					r_1:32 ^= r_3:32
					r_4:32 ^= r_2:32
					r_2:32 ^= r_1:32
					r_3:32 |= r_4:32
					r_3:32 &= r_0:32
					r_4:32 ^= r_2:32
					r_3:32 ^= r_1:32
					r_1:32 |= r_4:32
					r_1:32 ^= r_0:32
					r_0:32 |= r_4:32
					r_0:32 ^= r_2:32
					r_1:32 ^= r_4:32
					r_2:32 ^= r_1:32
					r_1:32 &= r_0:32
					r_1:32 ^= r_4:32
					r_2:32 ^= m32:32
					r_2:32 |= r_0:32
					r_4:32 ^= r_2:32
					mem32[st + 0] = r_4:32
					mem32[st + 4] = r_3:32
					mem32[st + 8] = r_1:32
					mem32[st + 12] = r_0:32
			end
		end
		ret
	end

// Internal: _sbox_inv(st: *u32, sbox_idx: u64) — inverse bitsliced S0..S7 (zero tables)
align 4
_sbox_inv:
	do
		let st @ abi.arg0, idx @ abi.arg1
		let r_0 @ abi.s0, r_1 @ abi.s1, r_2 @ abi.s2, r_3 @ abi.s3, r_4 @ abi.s4
		let m32 @ abi.t0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			r_0 = mem32[st + 0]
			r_1 = mem32[st + 4]
			r_2 = mem32[st + 8]
			r_3 = mem32[st + 12]
			movi @m32, 0xffffffff

			match idx
				when 0 then
					r_2:32 ^= m32:32
					r_4:32 := r_1:32
					r_1:32 |= r_0:32
					r_4:32 ^= m32:32
					r_1:32 ^= r_2:32
					r_2:32 |= r_4:32
					r_1:32 ^= r_3:32
					r_0:32 ^= r_4:32
					r_2:32 ^= r_0:32
					r_0:32 &= r_3:32
					r_4:32 ^= r_0:32
					r_0:32 |= r_1:32
					r_0:32 ^= r_2:32
					r_3:32 ^= r_4:32
					r_2:32 ^= r_1:32
					r_3:32 ^= r_0:32
					r_3:32 ^= r_1:32
					r_2:32 &= r_3:32
					r_4:32 ^= r_2:32
					mem32[st + 0] = r_0:32
					mem32[st + 4] = r_4:32
					mem32[st + 8] = r_1:32
					mem32[st + 12] = r_3:32
				when 1 then
					r_4:32 := r_1:32
					r_1:32 ^= r_3:32
					r_3:32 &= r_1:32
					r_4:32 ^= r_2:32
					r_3:32 ^= r_0:32
					r_0:32 |= r_1:32
					r_2:32 ^= r_3:32
					r_0:32 ^= r_4:32
					r_0:32 |= r_2:32
					r_1:32 ^= r_3:32
					r_0:32 ^= r_1:32
					r_1:32 |= r_3:32
					r_1:32 ^= r_0:32
					r_4:32 ^= m32:32
					r_4:32 ^= r_1:32
					r_1:32 |= r_0:32
					r_1:32 ^= r_0:32
					r_1:32 |= r_4:32
					r_3:32 ^= r_1:32
					mem32[st + 0] = r_4:32
					mem32[st + 4] = r_0:32
					mem32[st + 8] = r_3:32
					mem32[st + 12] = r_2:32
				when 2 then
					r_2:32 ^= r_3:32
					r_3:32 ^= r_0:32
					r_4:32 := r_3:32
					r_3:32 &= r_2:32
					r_3:32 ^= r_1:32
					r_1:32 |= r_2:32
					r_1:32 ^= r_4:32
					r_4:32 &= r_3:32
					r_2:32 ^= r_3:32
					r_4:32 &= r_0:32
					r_4:32 ^= r_2:32
					r_2:32 &= r_1:32
					r_2:32 |= r_0:32
					r_3:32 ^= m32:32
					r_2:32 ^= r_3:32
					r_0:32 ^= r_3:32
					r_0:32 &= r_1:32
					r_3:32 ^= r_4:32
					r_3:32 ^= r_0:32
					mem32[st + 0] = r_1:32
					mem32[st + 4] = r_4:32
					mem32[st + 8] = r_2:32
					mem32[st + 12] = r_3:32
				when 3 then
					r_4:32 := r_2:32
					r_2:32 ^= r_1:32
					r_0:32 ^= r_2:32
					r_4:32 &= r_2:32
					r_4:32 ^= r_0:32
					r_0:32 &= r_1:32
					r_1:32 ^= r_3:32
					r_3:32 |= r_4:32
					r_2:32 ^= r_3:32
					r_0:32 ^= r_3:32
					r_1:32 ^= r_4:32
					r_3:32 &= r_2:32
					r_3:32 ^= r_1:32
					r_1:32 ^= r_0:32
					r_1:32 |= r_2:32
					r_0:32 ^= r_3:32
					r_1:32 ^= r_4:32
					r_0:32 ^= r_1:32
					mem32[st + 0] = r_2:32
					mem32[st + 4] = r_1:32
					mem32[st + 8] = r_3:32
					mem32[st + 12] = r_0:32
				when 4 then
					r_4:32 := r_2:32
					r_2:32 &= r_3:32
					r_2:32 ^= r_1:32
					r_1:32 |= r_3:32
					r_1:32 &= r_0:32
					r_4:32 ^= r_2:32
					r_4:32 ^= r_1:32
					r_1:32 &= r_2:32
					r_0:32 ^= m32:32
					r_3:32 ^= r_4:32
					r_1:32 ^= r_3:32
					r_3:32 &= r_0:32
					r_3:32 ^= r_2:32
					r_0:32 ^= r_1:32
					r_2:32 &= r_0:32
					r_3:32 ^= r_0:32
					r_2:32 ^= r_4:32
					r_2:32 |= r_3:32
					r_3:32 ^= r_0:32
					r_2:32 ^= r_1:32
					mem32[st + 0] = r_0:32
					mem32[st + 4] = r_3:32
					mem32[st + 8] = r_2:32
					mem32[st + 12] = r_4:32
				when 5 then
					r_1:32 ^= m32:32
					r_4:32 := r_3:32
					r_2:32 ^= r_1:32
					r_3:32 |= r_0:32
					r_3:32 ^= r_2:32
					r_2:32 |= r_1:32
					r_2:32 &= r_0:32
					r_4:32 ^= r_3:32
					r_2:32 ^= r_4:32
					r_4:32 |= r_0:32
					r_4:32 ^= r_1:32
					r_1:32 &= r_2:32
					r_1:32 ^= r_3:32
					r_4:32 ^= r_2:32
					r_3:32 &= r_4:32
					r_4:32 ^= r_1:32
					r_3:32 ^= r_4:32
					r_4:32 ^= m32:32
					r_3:32 ^= r_0:32
					mem32[st + 0] = r_1:32
					mem32[st + 4] = r_4:32
					mem32[st + 8] = r_3:32
					mem32[st + 12] = r_2:32
				when 6 then
					r_0:32 ^= r_2:32
					r_4:32 := r_2:32
					r_2:32 &= r_0:32
					r_4:32 ^= r_3:32
					r_2:32 ^= m32:32
					r_3:32 ^= r_1:32
					r_2:32 ^= r_3:32
					r_4:32 |= r_0:32
					r_0:32 ^= r_2:32
					r_3:32 ^= r_4:32
					r_4:32 ^= r_1:32
					r_1:32 &= r_3:32
					r_1:32 ^= r_0:32
					r_0:32 ^= r_3:32
					r_0:32 |= r_2:32
					r_3:32 ^= r_1:32
					r_4:32 ^= r_0:32
					mem32[st + 0] = r_1:32
					mem32[st + 4] = r_2:32
					mem32[st + 8] = r_4:32
					mem32[st + 12] = r_3:32
				when 7 then
					r_4:32 := r_2:32
					r_2:32 ^= r_0:32
					r_0:32 &= r_3:32
					r_4:32 |= r_3:32
					r_2:32 ^= m32:32
					r_3:32 ^= r_1:32
					r_1:32 |= r_0:32
					r_0:32 ^= r_2:32
					r_2:32 &= r_4:32
					r_3:32 &= r_4:32
					r_1:32 ^= r_2:32
					r_2:32 ^= r_0:32
					r_0:32 |= r_2:32
					r_4:32 ^= r_1:32
					r_0:32 ^= r_3:32
					r_3:32 ^= r_4:32
					r_4:32 |= r_0:32
					r_3:32 ^= r_2:32
					r_4:32 ^= r_2:32
					mem32[st + 0] = r_3:32
					mem32[st + 4] = r_0:32
					mem32[st + 8] = r_1:32
					mem32[st + 12] = r_4:32
			end
		end
		ret
	end

// Initialize Serpent key schedule (16, 24, or 32 bytes)
align 4
init:
	do
		let ks_in @ abi.arg0, key_in @ abi.arg1, klen_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ks @ abi.s0, pre_p @ abi.s1, i_s @ abi.s2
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pre: u32[140]), align 16
			ks := ks_in
			addr_stack @pre_p, frame.pre

			// Zero first 32 bytes of pre, copy key, pad with 0x01 if < 32 bytes
			t0 = 0
			mem64[pre_p + 0] = t0
			mem64[pre_p + 8] = t0
			mem64[pre_p + 16] = t0
			mem64[pre_p + 24] = t0

			t0 = 0
			while t0 <u klen_in do
				t1 = mem8[key_in + t0]
				mem8[pre_p + t0] = t1
				t0 += 1
			end
			if klen_in <u 32 then
				t1 = 1
				mem8[pre_p + klen_in] = t1
			end

			// Affine recurrence: pre[i+8] = rol32(pre[i] ^ pre[i+3] ^ pre[i+5] ^ pre[i+7] ^ PHI ^ i, 11)
			i_s = 0
			while i_s <u 132 do
				a0 := i_s
				a0 <<= 2
				a1 := pre_p
				a1 += a0
				t0 = mem32[a1 + 0]
				t1 = mem32[a1 + 12]
				t0:32 ^= t1:32
				t1 = mem32[a1 + 20]
				t0:32 ^= t1:32
				t1 = mem32[a1 + 28]
				t0:32 ^= t1:32
				movi @t1, 0x9e3779b9
				t0:32 ^= t1:32
				t0:32 ^= i_s:32

				// rol32(t0, 11)
				t1:32 := t0:32
				t0:32 <<= 11
				t1:32 >>= 21
				t0:32 |= t1:32
				mem32[a1 + 32] = t0:32

				i_s += 1
			end

			// Apply S-boxes to pre[8..139] into ks.rk[0..131]
			// Round key r uses S-box (35 - r) & 7
			i_s = 0
			while i_s <u 33 do
				a0 := i_s
				a0 <<= 4
				a2 := pre_p
				a2 += 32
				a2 += a0
				a3 := ks
				a3 += a0

				t0 = mem32[a2 + 0]
				mem32[a3 + 0] = t0:32
				t0 = mem32[a2 + 4]
				mem32[a3 + 4] = t0:32
				t0 = mem32[a2 + 8]
				mem32[a3 + 8] = t0:32
				t0 = mem32[a2 + 12]
				mem32[a3 + 12] = t0:32

				a0 := a3
				a1 = 35
				a1 -= i_s
				a1 &= 7
				invoke _sbox_fwd

				i_s += 1
			end

			// Scrub prekey buffer on stack
			t0 = 0
			i_s = 0
			while i_s <u 560 do
				mem64[pre_p + i_s] = t0
				i_s += 8
			end

			rv = 1
		end
		ret
	end

// Encrypt single 16-byte block: encrypt_block(k, in16, out16)
align 4
encrypt_block:
	do
		let ks_in @ abi.arg0, in_p @ abi.arg1, out_p @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let ks @ abi.s0, out_s @ abi.s1, st_p @ abi.s2, rnd @ abi.s3
		let r_0 @ abi.arg0, r_1 @ abi.arg1, r_2 @ abi.arg2, r_3 @ abi.arg3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u32[4]), align 16
			ks := ks_in
			out_s := out_p
			addr_stack @st_p, frame.st

			t0 = mem32[in_p + 0]
			mem32[st_p + 0] = t0:32
			t0 = mem32[in_p + 4]
			mem32[st_p + 4] = t0:32
			t0 = mem32[in_p + 8]
			mem32[st_p + 8] = t0:32
			t0 = mem32[in_p + 12]
			mem32[st_p + 12] = t0:32

			// 31 full rounds (r = 0..30)
			rnd = 0
			while rnd <u 31 do
				// Key mixing: st ^= K[rnd]
				t0 := rnd
				t0 <<= 4
				a0 := ks
				a0 += t0
				t0 = mem32[st_p + 0]
				t1 = mem32[a0 + 0]
				t0:32 ^= t1:32
				mem32[st_p + 0] = t0:32
				t0 = mem32[st_p + 4]
				t1 = mem32[a0 + 4]
				t0:32 ^= t1:32
				mem32[st_p + 4] = t0:32
				t0 = mem32[st_p + 8]
				t1 = mem32[a0 + 8]
				t0:32 ^= t1:32
				mem32[st_p + 8] = t0:32
				t0 = mem32[st_p + 12]
				t1 = mem32[a0 + 12]
				t0:32 ^= t1:32
				mem32[st_p + 12] = t0:32

				// S-box (rnd & 7)
				a0 := st_p
				a1 := rnd
				a1 &= 7
				invoke _sbox_fwd

				// Linear transform
				r_0 = mem32[st_p + 0]
				r_1 = mem32[st_p + 4]
				r_2 = mem32[st_p + 8]
				r_3 = mem32[st_p + 12]

				// r_0 = rol32(r_0, 13)
				t0:32 := r_0:32
				r_0:32 <<= 13
				t0:32 >>= 19
				r_0:32 |= t0:32

				// r_2 = rol32(r_2, 3)
				t0:32 := r_2:32
				r_2:32 <<= 3
				t0:32 >>= 29
				r_2:32 |= t0:32

				// r_1 ^= r_0 ^ r_2
				r_1:32 ^= r_0:32
				r_1:32 ^= r_2:32

				// r_3 ^= r_2 ^ (r_0 << 3)
				t0:32 := r_0:32
				t0:32 <<= 3
				r_3:32 ^= r_2:32
				r_3:32 ^= t0:32

				// r_1 = rol32(r_1, 1)
				t0:32 := r_1:32
				r_1:32 <<= 1
				t0:32 >>= 31
				r_1:32 |= t0:32

				// r_3 = rol32(r_3, 7)
				t0:32 := r_3:32
				r_3:32 <<= 7
				t0:32 >>= 25
				r_3:32 |= t0:32

				// r_0 ^= r_1 ^ r_3
				r_0:32 ^= r_1:32
				r_0:32 ^= r_3:32

				// r_2 ^= r_3 ^ (r_1 << 7)
				t0:32 := r_1:32
				t0:32 <<= 7
				r_2:32 ^= r_3:32
				r_2:32 ^= t0:32

				// r_0 = rol32(r_0, 5)
				t0:32 := r_0:32
				r_0:32 <<= 5
				t0:32 >>= 27
				r_0:32 |= t0:32

				// r_2 = rol32(r_2, 22)
				t0:32 := r_2:32
				r_2:32 <<= 22
				t0:32 >>= 10
				r_2:32 |= t0:32

				mem32[st_p + 0] = r_0:32
				mem32[st_p + 4] = r_1:32
				mem32[st_p + 8] = r_2:32
				mem32[st_p + 12] = r_3:32

				rnd += 1
			end

			// Final round 31: XOR K[31], S7, XOR K[32]
			a0 := ks
			a0 += 496
			t0 = mem32[st_p + 0]
			t1 = mem32[a0 + 0]
			t0:32 ^= t1:32
			mem32[st_p + 0] = t0:32
			t0 = mem32[st_p + 4]
			t1 = mem32[a0 + 4]
			t0:32 ^= t1:32
			mem32[st_p + 4] = t0:32
			t0 = mem32[st_p + 8]
			t1 = mem32[a0 + 8]
			t0:32 ^= t1:32
			mem32[st_p + 8] = t0:32
			t0 = mem32[st_p + 12]
			t1 = mem32[a0 + 12]
			t0:32 ^= t1:32
			mem32[st_p + 12] = t0:32

			a0 := st_p
			a1 = 7
			invoke _sbox_fwd

			a0 := ks
			a0 += 512
			t0 = mem32[st_p + 0]
			t1 = mem32[a0 + 0]
			t0:32 ^= t1:32
			mem32[out_s + 0] = t0:32
			t0 = mem32[st_p + 4]
			t1 = mem32[a0 + 4]
			t0:32 ^= t1:32
			mem32[out_s + 4] = t0:32
			t0 = mem32[st_p + 8]
			t1 = mem32[a0 + 8]
			t0:32 ^= t1:32
			mem32[out_s + 8] = t0:32
			t0 = mem32[st_p + 12]
			t1 = mem32[a0 + 12]
			t0:32 ^= t1:32
			mem32[out_s + 12] = t0:32

			// Scrub block state on stack
			t0 = 0
			mem64[st_p + 0] = t0
			mem64[st_p + 8] = t0
		end
		ret
	end

// Decrypt single 16-byte block: decrypt_block(k, in16, out16)
align 4
decrypt_block:
	do
		let ks_in @ abi.arg0, in_p @ abi.arg1, out_p @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let ks @ abi.s0, out_s @ abi.s1, st_p @ abi.s2, rnd @ abi.s3
		let r_0 @ abi.arg0, r_1 @ abi.arg1, r_2 @ abi.arg2, r_3 @ abi.arg3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u32[4]), align 16
			ks := ks_in
			out_s := out_p
			addr_stack @st_p, frame.st

			// Undo round 31: XOR K[32], S7^{-1}, XOR K[31]
			a0 := ks
			a0 += 512
			t0 = mem32[in_p + 0]
			t1 = mem32[a0 + 0]
			t0:32 ^= t1:32
			mem32[st_p + 0] = t0:32
			t0 = mem32[in_p + 4]
			t1 = mem32[a0 + 4]
			t0:32 ^= t1:32
			mem32[st_p + 4] = t0:32
			t0 = mem32[in_p + 8]
			t1 = mem32[a0 + 8]
			t0:32 ^= t1:32
			mem32[st_p + 8] = t0:32
			t0 = mem32[in_p + 12]
			t1 = mem32[a0 + 12]
			t0:32 ^= t1:32
			mem32[st_p + 12] = t0:32

			a0 := st_p
			a1 = 7
			invoke _sbox_inv

			a0 := ks
			a0 += 496
			t0 = mem32[st_p + 0]
			t1 = mem32[a0 + 0]
			t0:32 ^= t1:32
			mem32[st_p + 0] = t0:32
			t0 = mem32[st_p + 4]
			t1 = mem32[a0 + 4]
			t0:32 ^= t1:32
			mem32[st_p + 4] = t0:32
			t0 = mem32[st_p + 8]
			t1 = mem32[a0 + 8]
			t0:32 ^= t1:32
			mem32[st_p + 8] = t0:32
			t0 = mem32[st_p + 12]
			t1 = mem32[a0 + 12]
			t0:32 ^= t1:32
			mem32[st_p + 12] = t0:32

			// Rounds 30 down to 0
			rnd = 31
			while rnd ~= 0 do
				rnd -= 1

				// Inverse linear transform
				r_0 = mem32[st_p + 0]
				r_1 = mem32[st_p + 4]
				r_2 = mem32[st_p + 8]
				r_3 = mem32[st_p + 12]

				// r_2 = ror32(r_2, 22)
				t0:32 := r_2:32
				r_2:32 >>= 22
				t0:32 <<= 10
				r_2:32 |= t0:32

				// r_0 = ror32(r_0, 5)
				t0:32 := r_0:32
				r_0:32 >>= 5
				t0:32 <<= 27
				r_0:32 |= t0:32

				// r_2 ^= r_3 ^ (r_1 << 7)
				t0:32 := r_1:32
				t0:32 <<= 7
				r_2:32 ^= r_3:32
				r_2:32 ^= t0:32

				// r_0 ^= r_1 ^ r_3
				r_0:32 ^= r_1:32
				r_0:32 ^= r_3:32

				// r_3 = ror32(r_3, 7)
				t0:32 := r_3:32
				r_3:32 >>= 7
				t0:32 <<= 25
				r_3:32 |= t0:32

				// r_1 = ror32(r_1, 1)
				t0:32 := r_1:32
				r_1:32 >>= 1
				t0:32 <<= 31
				r_1:32 |= t0:32

				// r_3 ^= r_2 ^ (r_0 << 3)
				t0:32 := r_0:32
				t0:32 <<= 3
				r_3:32 ^= r_2:32
				r_3:32 ^= t0:32

				// r_1 ^= r_0 ^ r_2
				r_1:32 ^= r_0:32
				r_1:32 ^= r_2:32

				// r_2 = ror32(r_2, 3)
				t0:32 := r_2:32
				r_2:32 >>= 3
				t0:32 <<= 29
				r_2:32 |= t0:32

				// r_0 = ror32(r_0, 13)
				t0:32 := r_0:32
				r_0:32 >>= 13
				t0:32 <<= 19
				r_0:32 |= t0:32

				mem32[st_p + 0] = r_0:32
				mem32[st_p + 4] = r_1:32
				mem32[st_p + 8] = r_2:32
				mem32[st_p + 12] = r_3:32

				// Inverse S-box (rnd & 7)
				a0 := st_p
				a1 := rnd
				a1 &= 7
				invoke _sbox_inv

				// XOR K[rnd]
				t0 := rnd
				t0 <<= 4
				a0 := ks
				a0 += t0
				t0 = mem32[st_p + 0]
				t1 = mem32[a0 + 0]
				t0:32 ^= t1:32
				mem32[st_p + 0] = t0:32
				t0 = mem32[st_p + 4]
				t1 = mem32[a0 + 4]
				t0:32 ^= t1:32
				mem32[st_p + 4] = t0:32
				t0 = mem32[st_p + 8]
				t1 = mem32[a0 + 8]
				t0:32 ^= t1:32
				mem32[st_p + 8] = t0:32
				t0 = mem32[st_p + 12]
				t1 = mem32[a0 + 12]
				t0:32 ^= t1:32
				mem32[st_p + 12] = t0:32
			end

			r_0 = mem32[st_p + 0]
			mem32[out_s + 0] = r_0:32
			r_1 = mem32[st_p + 4]
			mem32[out_s + 4] = r_1:32
			r_2 = mem32[st_p + 8]
			mem32[out_s + 8] = r_2:32
			r_3 = mem32[st_p + 12]
			mem32[out_s + 12] = r_3:32

			// Scrub block state on stack
			t0 = 0
			mem64[st_p + 0] = t0
			mem64[st_p + 8] = t0
		end
		ret
	end

end
