// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/a51.asm — Layer 1: GSM A5/1 3-LFSR Stream Cipher
// 19/22/23-bit LFSRs, 64-bit key + 22-bit frame counter, majority clocking, 100 warmup clocks,
// 228-bit GSM burst keystream output (114 bits A->B + 114 bits B->A).
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: text

module_version 1, 0, 0

KEY_SIZE = 8
BURST_BITS = 114
BURST_BYTES = 15

R1_MASK = 0x07ffff
R2_MASK = 0x3fffff
R3_MASK = 0x7fffff
R1_TAPS = 0x072000
R2_TAPS = 0x300000
R3_TAPS = 0x700080

struct A51State, layout=c
	reg1: u32
	reg2: u32
	reg3: u32
end
assert A51State.SIZE == 12
assert A51State.reg1 == 0
assert A51State.reg2 == 4
assert A51State.reg3 == 8

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *A51State, key8: *const u8, frame22: u32)
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function keystream_bits(st: *A51State, out_bits: *u8, nbits: usize)
contract keystream_bits
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function gsm_burst(key8: *const u8, frame22: u32, out_a_to_b_15: *u8, out_b_to_a_15: *u8)
contract gsm_burst
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _parity
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _clock_all
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _clock_maj
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Return parity (0 or 1) of 32-bit value in arg0
_parity:
	do
		let val @ abi.arg0, t0 @ abi.t0, rv @ abi.ret0

		t0:32 := val:32
		t0:32 >>= 16
		val:32 ~= t0:32
		t0:32 := val:32
		t0:32 >>= 8
		val:32 ~= t0:32
		t0:32 := val:32
		t0:32 >>= 4
		val:32 ~= t0:32
		t0:32 := val:32
		t0:32 >>= 2
		val:32 ~= t0:32
		t0:32 := val:32
		t0:32 >>= 1
		val:32 ~= t0:32
		val &= 1
		rv := val
		ret
	end

// Unconditionally clock all 3 LFSRs and XOR `bit` into each feedback bit
_clock_all:
	do
		let in_st @ abi.arg0, in_bit @ abi.arg1
		let st @ abi.s0, fbit @ abi.s1, lv @ abi.s2
		let a0 @ abi.arg0, t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			st = in_st
			fbit = in_bit
			fbit &= 1

			// R1
			lv = mem32[st + A51State.reg1]
			a0:32 := lv:32
			movi @t0, R1_TAPS
			a0:32 &= t0:32
			invoke _parity
			rv ~= fbit
			lv:32 <<= 1
			lv:32 |= rv:32
			movi @t0, R1_MASK
			lv:32 &= t0:32
			mem32[st + A51State.reg1] = lv:32

			// R2
			lv = mem32[st + A51State.reg2]
			a0:32 := lv:32
			movi @t0, R2_TAPS
			a0:32 &= t0:32
			invoke _parity
			rv ~= fbit
			lv:32 <<= 1
			lv:32 |= rv:32
			movi @t0, R2_MASK
			lv:32 &= t0:32
			mem32[st + A51State.reg2] = lv:32

			// R3
			lv = mem32[st + A51State.reg3]
			a0:32 := lv:32
			movi @t0, R3_TAPS
			a0:32 &= t0:32
			invoke _parity
			rv ~= fbit
			lv:32 <<= 1
			lv:32 |= rv:32
			movi @t0, R3_MASK
			lv:32 &= t0:32
			mem32[st + A51State.reg3] = lv:32
		end
		ret
	end

// Majority-clock R1 (bit 8), R2 (bit 10), R3 (bit 10)
_clock_maj:
	do
		let in_st @ abi.arg0
		let st @ abi.s0, maj @ abi.s1, lv @ abi.s2
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			st = in_st

			t0 = mem32[st + A51State.reg1]
			t0:32 >>= 8
			t0 &= 1
			maj = t0

			t0 = mem32[st + A51State.reg2]
			t0:32 >>= 10
			t0 &= 1
			maj += t0

			t0 = mem32[st + A51State.reg3]
			t0:32 >>= 10
			t0 &= 1
			maj += t0

			if maj >=u 2 then
				maj = 1
			else
				maj = 0
			end

			// Clock R1 if c1 == maj
			lv = mem32[st + A51State.reg1]
			t0:32 := lv:32
			t0:32 >>= 8
			t0 &= 1
			if t0 == maj then
				a0:32 := lv:32
				movi @t1, R1_TAPS
				a0:32 &= t1:32
				invoke _parity
				lv:32 <<= 1
				lv:32 |= rv:32
				movi @t1, R1_MASK
				lv:32 &= t1:32
				mem32[st + A51State.reg1] = lv:32
			end

			// Clock R2 if c2 == maj
			lv = mem32[st + A51State.reg2]
			t0:32 := lv:32
			t0:32 >>= 10
			t0 &= 1
			if t0 == maj then
				a0:32 := lv:32
				movi @t1, R2_TAPS
				a0:32 &= t1:32
				invoke _parity
				lv:32 <<= 1
				lv:32 |= rv:32
				movi @t1, R2_MASK
				lv:32 &= t1:32
				mem32[st + A51State.reg2] = lv:32
			end

			// Clock R3 if c3 == maj
			lv = mem32[st + A51State.reg3]
			t0:32 := lv:32
			t0:32 >>= 10
			t0 &= 1
			if t0 == maj then
				a0:32 := lv:32
				movi @t1, R3_TAPS
				a0:32 &= t1:32
				invoke _parity
				lv:32 <<= 1
				lv:32 |= rv:32
				movi @t1, R3_MASK
				lv:32 &= t1:32
				mem32[st + A51State.reg3] = lv:32
			end
		end
		ret
	end

init:
	do
		let in_st @ abi.arg0, in_key @ abi.arg1, in_frame @ abi.arg2
		let st @ abi.s0, kp @ abi.s1, frm @ abi.s2, idx @ abi.s3, cur @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(bidx: u64), align 16
			st = in_st
			kp = in_key
			frm:32 := in_frame:32

			t0 = 0
			mem32[st + A51State.reg1] = t0:32
			mem32[st + A51State.reg2] = t0:32
			mem32[st + A51State.reg3] = t0:32

			// 64 key-setup clocks (8 bytes, LSB first per byte)
			t0 = 0
			mem64[stack + frame.bidx] = t0
			while t0 <u 8 do
				cur = mem8[kp + t0]
				idx = 0
				while idx <u 8 do
					a1 := cur
					a1 &= 1
					cur >>= 1
					a0 = st
					invoke _clock_all
					idx += 1
				end
				t0 = mem64[stack + frame.bidx]
				t0 += 1
				mem64[stack + frame.bidx] = t0
			end

			// 22 frame-counter clocks (LSB first)
			idx = 0
			while idx <u 22 do
				a1:32 := frm:32
				a1 &= 1
				frm:32 >>= 1
				a0 = st
				invoke _clock_all
				idx += 1
			end

			// 100 majority-clock warmup steps
			idx = 0
			while idx <u 100 do
				a0 = st
				invoke _clock_maj
				idx += 1
			end
		end
		ret
	end

keystream_bits:
	do
		let in_st @ abi.arg0, in_out @ abi.arg1, in_nbits @ abi.arg2
		let st @ abi.s0, outp @ abi.s1, nbits @ abi.s2, idx @ abi.s3, bmask @ abi.s4
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(bidx: u64), align 16
			st = in_st
			outp = in_out
			nbits = in_nbits

			// Zero output bytes: (nbits + 7) >> 3
			t0 = nbits
			t0 += 7
			t0 >>= 3
			idx = 0
			t1 = 0
			while idx <u t0 do
				mem8[outp + idx] = t1
				idx += 1
			end

			t0 = 0
			mem64[stack + frame.bidx] = t0
			bmask = 0x80
			idx = 0
			while idx <u nbits do
				a0 = st
				invoke _clock_maj

				// Output bit = (r1 >> 18) ^ (r2 >> 21) ^ (r3 >> 22)
				t0 = mem32[st + A51State.reg1]
				t0:32 >>= 18
				t1 = mem32[st + A51State.reg2]
				t1:32 >>= 21
				t0 ~= t1
				t1 = mem32[st + A51State.reg3]
				t1:32 >>= 22
				t0 ~= t1
				t0 &= 1

				if t0 ~= 0 then
					// Pack MSB-first into outp[bidx]
					t1 = mem64[stack + frame.bidx]
					a0 = mem8[outp + t1]
					a0 |= bmask
					mem8[outp + t1] = a0
				end

				bmask >>= 1
				if bmask == 0 then
					bmask = 0x80
					t1 = mem64[stack + frame.bidx]
					t1 += 1
					mem64[stack + frame.bidx] = t1
				end

				idx += 1
			end
		end
		ret
	end

gsm_burst:
	do
		let in_key @ abi.arg0, in_frame @ abi.arg1, in_ab @ abi.arg2, in_ba @ abi.arg3
		let ab_p @ abi.s0, ba_p @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.lr, locals(st_r1: u32, st_r2: u32, st_r3: u32), align 16
			ab_p = in_ab
			ba_p = in_ba

			a2:32 := in_frame:32
			a1 = in_key
			addr_stack @a0, frame.st_r1
			invoke init

			addr_stack @a0, frame.st_r1
			a1 = ab_p
			a2 = BURST_BITS
			invoke keystream_bits

			addr_stack @a0, frame.st_r1
			a1 = ba_p
			a2 = BURST_BITS
			invoke keystream_bits
		end
		ret
	end
end
