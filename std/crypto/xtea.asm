// std/crypto/xtea.asm — Layer 1: Dual-Arch Freestanding 128-bit XTEA Block Cipher
// Supports raw 32-bit word block ops plus big-endian and little-endian byte ECB helpers.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero hidden mutable globals).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28).

module_version 1, 0, 0

KEY_SIZE = 16
BLOCK_SIZE = 8
DEFAULT_ROUNDS = 32
DELTA = 0x9E3779B9

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function encrypt_block(key4: *const u32, v0_v1: *u32, rounds: u32)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function decrypt_block(key4: *const u32, v0_v1: *u32, rounds: u32)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function encrypt_be(key16: *const u8, buf: *u8, len: usize, rounds: u32): bool
contract encrypt_be
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decrypt_be(key16: *const u8, buf: *u8, len: usize, rounds: u32): bool
contract decrypt_be
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function encrypt_le(key16: *const u8, buf: *u8, len: usize, rounds: u32): bool
contract encrypt_le
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decrypt_le(key16: *const u8, buf: *u8, len: usize, rounds: u32): bool
contract decrypt_le
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _load_u32_be
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_u32_be
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _load_u32_le
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_u32_le
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

align 16
_load_u32_be:
	do
		let p @ abi.arg0, rv @ abi.ret0, b @ abi.t0, acc @ abi.t1
		acc = mem8[p]
		acc <<= 8
		b = mem8[p + 1]
		acc |= b
		acc <<= 8
		b = mem8[p + 2]
		acc |= b
		acc <<= 8
		b = mem8[p + 3]
		acc |= b
		rv = acc
		ret
	end

align 16
_store_u32_be:
	do
		let p @ abi.arg0, v @ abi.arg1, b @ abi.t0
		b = v
		b >>= 24
		mem8[p] = b
		b = v
		b >>= 16
		mem8[p + 1] = b
		b = v
		b >>= 8
		mem8[p + 2] = b
		mem8[p + 3] = v
		ret
	end

align 16
_load_u32_le:
	do
		let p @ abi.arg0, rv @ abi.ret0, b @ abi.t0, acc @ abi.t1
		acc = mem8[p + 3]
		acc <<= 8
		b = mem8[p + 2]
		acc |= b
		acc <<= 8
		b = mem8[p + 1]
		acc |= b
		acc <<= 8
		b = mem8[p]
		acc |= b
		rv = acc
		ret
	end

align 16
_store_u32_le:
	do
		let p @ abi.arg0, v @ abi.arg1, b @ abi.t0
		mem8[p] = v
		b = v
		b >>= 8
		mem8[p + 1] = b
		b = v
		b >>= 16
		mem8[p + 2] = b
		b = v
		b >>= 24
		mem8[p + 3] = b
		ret
	end

// encrypt_block(key4: *const u32, v0_v1: *u32, rounds: u32)
align 16
encrypt_block:
	do
		let key4 @ abi.arg0, vp @ abi.arg1, rounds @ abi.arg2
		let lo_v @ abi.arg3, hi_v @ abi.s3, sum @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let delta @ abi.s0, mask32 @ abi.s1, kword @ abi.s2

		if key4 == 0 then
			ret
		end
		if vp == 0 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			movi @mask32, 0xFFFFFFFF
			rounds &= mask32
			if rounds == 0 then
				rounds = DEFAULT_ROUNDS
			end

			lo_v = mem32[vp]
			hi_v = mem32[vp + 4]
			sum = 0
			movi @delta, DELTA

			while rounds >u 0 do
				// lo_v += (((hi_v << 4) ^ (hi_v >> 5)) + hi_v) ^ (sum + key[sum & 3])
				t0 = hi_v
				t0 <<= 4
				t0 &= mask32
				t1 = hi_v
				t1 >>= 5
				t0 ~= t1
				t0 += hi_v
				t0 &= mask32

				t1 = sum
				t1 &= 3
				kword = mem32[key4 + t1 * 4]
				t1 = sum
				t1 += kword
				t1 &= mask32

				t0 ~= t1
				lo_v += t0
				lo_v &= mask32

				// sum += DELTA
				sum += delta
				sum &= mask32

				// hi_v += (((lo_v << 4) ^ (lo_v >> 5)) + lo_v) ^ (sum + key[(sum >> 11) & 3])
				t0 = lo_v
				t0 <<= 4
				t0 &= mask32
				t1 = lo_v
				t1 >>= 5
				t0 ~= t1
				t0 += lo_v
				t0 &= mask32

				t1 = sum
				t1 >>= 11
				t1 &= 3
				kword = mem32[key4 + t1 * 4]
				t1 = sum
				t1 += kword
				t1 &= mask32

				t0 ~= t1
				hi_v += t0
				hi_v &= mask32

				rounds -= 1
			end

			mem32[vp] = lo_v
			mem32[vp + 4] = hi_v
		end
		ret
	end

// decrypt_block(key4: *const u32, v0_v1: *u32, rounds: u32)
align 16
decrypt_block:
	do
		let key4 @ abi.arg0, vp @ abi.arg1, rounds @ abi.arg2
		let lo_v @ abi.arg3, hi_v @ abi.s3, sum @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let delta @ abi.s0, mask32 @ abi.s1, kword @ abi.s2

		if key4 == 0 then
			ret
		end
		if vp == 0 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			movi @mask32, 0xFFFFFFFF
			rounds &= mask32
			if rounds == 0 then
				rounds = DEFAULT_ROUNDS
			end

			lo_v = mem32[vp]
			hi_v = mem32[vp + 4]
			movi @delta, DELTA
			sum = delta
			sum *= rounds
			sum &= mask32

			while rounds >u 0 do
				// hi_v -= (((lo_v << 4) ^ (lo_v >> 5)) + lo_v) ^ (sum + key[(sum >> 11) & 3])
				t0 = lo_v
				t0 <<= 4
				t0 &= mask32
				t1 = lo_v
				t1 >>= 5
				t0 ~= t1
				t0 += lo_v
				t0 &= mask32

				t1 = sum
				t1 >>= 11
				t1 &= 3
				kword = mem32[key4 + t1 * 4]
				t1 = sum
				t1 += kword
				t1 &= mask32

				t0 ~= t1
				hi_v -= t0
				hi_v &= mask32

				// sum -= DELTA
				sum -= delta
				sum &= mask32

				// lo_v -= (((hi_v << 4) ^ (hi_v >> 5)) + hi_v) ^ (sum + key[sum & 3])
				t0 = hi_v
				t0 <<= 4
				t0 &= mask32
				t1 = hi_v
				t1 >>= 5
				t0 ~= t1
				t0 += hi_v
				t0 &= mask32

				t1 = sum
				t1 &= 3
				kword = mem32[key4 + t1 * 4]
				t1 = sum
				t1 += kword
				t1 &= mask32

				t0 ~= t1
				lo_v -= t0
				lo_v &= mask32

				rounds -= 1
			end

			mem32[vp] = lo_v
			mem32[vp + 4] = hi_v
		end
		ret
	end

// encrypt_be(key16: *const u8, buf: *u8, len: usize, rounds: u32) -> bool
align 16
encrypt_be:
	do
		let key_in @ abi.arg0, buf_in @ abi.arg1, len_in @ abi.arg2, rounds_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let cur @ abi.s0, rem @ abi.s1, rnd @ abi.s2, idx @ abi.s3, kp @ abi.s4

		if key_in == 0 then
			rv = 0
			ret
		end
		t0 = len_in
		t0 &= 7
		if t0 ~= 0 then
			rv = 0
			ret
		end
		if len_in == 0 then
			rv = 1
			ret
		end
		if buf_in == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key4: u32[4], blk: u32[2]), align 16
			kp = key_in
			cur = buf_in
			rem = len_in
			rnd = rounds_in
			movi @t0, 0xFFFFFFFF
			rnd &= t0

			idx = 0
			while idx <u 4 do
				a0 = kp
				t0 = idx
				t0 <<= 2
				a0 += t0
				invoke _load_u32_be
				addr_stack @t0, frame.key4
				mem32[t0 + idx * 4] = rv
				idx += 1
			end

			while rem >u 0 do
				a0 = cur
				invoke _load_u32_be
				mem32[stack + frame.blk] = rv

				a0 = cur
				a0 += 4
				invoke _load_u32_be
				mem32[stack + frame.blk + 4] = rv

				addr_stack @a0, frame.key4
				addr_stack @a1, frame.blk
				a2 = rnd
				invoke encrypt_block

				a0 = cur
				a1 = mem32[stack + frame.blk]
				invoke _store_u32_be

				a0 = cur
				a0 += 4
				a1 = mem32[stack + frame.blk + 4]
				invoke _store_u32_be

				cur += 8
				rem -= 8
			end

			rv = 1
		end
		ret
	end

// decrypt_be(key16: *const u8, buf: *u8, len: usize, rounds: u32) -> bool
align 16
decrypt_be:
	do
		let key_in @ abi.arg0, buf_in @ abi.arg1, len_in @ abi.arg2, rounds_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let cur @ abi.s0, rem @ abi.s1, rnd @ abi.s2, idx @ abi.s3, kp @ abi.s4

		if key_in == 0 then
			rv = 0
			ret
		end
		t0 = len_in
		t0 &= 7
		if t0 ~= 0 then
			rv = 0
			ret
		end
		if len_in == 0 then
			rv = 1
			ret
		end
		if buf_in == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key4: u32[4], blk: u32[2]), align 16
			kp = key_in
			cur = buf_in
			rem = len_in
			rnd = rounds_in
			movi @t0, 0xFFFFFFFF
			rnd &= t0

			idx = 0
			while idx <u 4 do
				a0 = kp
				t0 = idx
				t0 <<= 2
				a0 += t0
				invoke _load_u32_be
				addr_stack @t0, frame.key4
				mem32[t0 + idx * 4] = rv
				idx += 1
			end

			while rem >u 0 do
				a0 = cur
				invoke _load_u32_be
				mem32[stack + frame.blk] = rv

				a0 = cur
				a0 += 4
				invoke _load_u32_be
				mem32[stack + frame.blk + 4] = rv

				addr_stack @a0, frame.key4
				addr_stack @a1, frame.blk
				a2 = rnd
				invoke decrypt_block

				a0 = cur
				a1 = mem32[stack + frame.blk]
				invoke _store_u32_be

				a0 = cur
				a0 += 4
				a1 = mem32[stack + frame.blk + 4]
				invoke _store_u32_be

				cur += 8
				rem -= 8
			end

			rv = 1
		end
		ret
	end

// encrypt_le(key16: *const u8, buf: *u8, len: usize, rounds: u32) -> bool
align 16
encrypt_le:
	do
		let key_in @ abi.arg0, buf_in @ abi.arg1, len_in @ abi.arg2, rounds_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let cur @ abi.s0, rem @ abi.s1, rnd @ abi.s2, idx @ abi.s3, kp @ abi.s4

		if key_in == 0 then
			rv = 0
			ret
		end
		t0 = len_in
		t0 &= 7
		if t0 ~= 0 then
			rv = 0
			ret
		end
		if len_in == 0 then
			rv = 1
			ret
		end
		if buf_in == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key4: u32[4], blk: u32[2]), align 16
			kp = key_in
			cur = buf_in
			rem = len_in
			rnd = rounds_in
			movi @t0, 0xFFFFFFFF
			rnd &= t0

			idx = 0
			while idx <u 4 do
				a0 = kp
				t0 = idx
				t0 <<= 2
				a0 += t0
				invoke _load_u32_le
				addr_stack @t0, frame.key4
				mem32[t0 + idx * 4] = rv
				idx += 1
			end

			while rem >u 0 do
				a0 = cur
				invoke _load_u32_le
				mem32[stack + frame.blk] = rv

				a0 = cur
				a0 += 4
				invoke _load_u32_le
				mem32[stack + frame.blk + 4] = rv

				addr_stack @a0, frame.key4
				addr_stack @a1, frame.blk
				a2 = rnd
				invoke encrypt_block

				a0 = cur
				a1 = mem32[stack + frame.blk]
				invoke _store_u32_le

				a0 = cur
				a0 += 4
				a1 = mem32[stack + frame.blk + 4]
				invoke _store_u32_le

				cur += 8
				rem -= 8
			end

			rv = 1
		end
		ret
	end

// decrypt_le(key16: *const u8, buf: *u8, len: usize, rounds: u32) -> bool
align 16
decrypt_le:
	do
		let key_in @ abi.arg0, buf_in @ abi.arg1, len_in @ abi.arg2, rounds_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let cur @ abi.s0, rem @ abi.s1, rnd @ abi.s2, idx @ abi.s3, kp @ abi.s4

		if key_in == 0 then
			rv = 0
			ret
		end
		t0 = len_in
		t0 &= 7
		if t0 ~= 0 then
			rv = 0
			ret
		end
		if len_in == 0 then
			rv = 1
			ret
		end
		if buf_in == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key4: u32[4], blk: u32[2]), align 16
			kp = key_in
			cur = buf_in
			rem = len_in
			rnd = rounds_in
			movi @t0, 0xFFFFFFFF
			rnd &= t0

			idx = 0
			while idx <u 4 do
				a0 = kp
				t0 = idx
				t0 <<= 2
				a0 += t0
				invoke _load_u32_le
				addr_stack @t0, frame.key4
				mem32[t0 + idx * 4] = rv
				idx += 1
			end

			while rem >u 0 do
				a0 = cur
				invoke _load_u32_le
				mem32[stack + frame.blk] = rv

				a0 = cur
				a0 += 4
				invoke _load_u32_le
				mem32[stack + frame.blk + 4] = rv

				addr_stack @a0, frame.key4
				addr_stack @a1, frame.blk
				a2 = rnd
				invoke decrypt_block

				a0 = cur
				a1 = mem32[stack + frame.blk]
				invoke _store_u32_le

				a0 = cur
				a0 += 4
				a1 = mem32[stack + frame.blk + 4]
				invoke _store_u32_le

				cur += 8
				rem -= 8
			end

			rv = 1
		end
		ret
	end

end
