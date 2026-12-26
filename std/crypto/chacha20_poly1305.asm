// std/crypto/chacha20_poly1305.asm — Layer 1: Dual-Arch RFC 8439 ChaCha20-Poly1305 AEAD
// Dependencies: none for `region text` (freestanding, zero OS, zero heap, zero hidden mutable globals);
//               `region text_dispatch` uses `std/arch/dispatch.asm` (0-byte import unless emitted).
// Regions:
//   text          — 100% GP scalar portable `do ... end` (zero SIMD instructions)
//   text_avx2     — opt-in x86-64 AVX2 8-block parallel ChaCha20 (`stream_xor_avx2`, requires=avx2)
//   text_asimd    — opt-in AArch64 ASIMD 4-block parallel ChaCha20 (`stream_xor_asimd`, requires=asimd)
//   text_dispatch — opt-in runtime SIMD auto-dispatch (`stream_xor_auto` via std/arch/dispatch.asm)

module_version 1, 0, 0

import "std/arch/dispatch.asm" as disp

// ---- Constants ----
CHACHA20_KEY_SIZE   = 32
CHACHA20_NONCE_SIZE = 12
CHACHA20_BLOCK_SIZE = 64
POLY1305_KEY_SIZE   = 32
POLY1305_TAG_SIZE   = 16

// ---- AEAD Parameter Record (64 bytes, C layout) ----
struct AeadParams, layout=c
	key:     u64                // +0   *const u8 (32 bytes)
	nonce:   u64                // +8   *const u8 (12 bytes)
	aad:     u64                // +16  *const u8 (aad_len bytes)
	aad_len: u64                // +24  usize
	src:     u64                // +32  *const u8 (len bytes)
	dst:     u64                // +40  *u8 (len bytes)
	len:     u64                // +48  usize
	tag:     u64                // +56  *u8 / *const u8 (16 bytes)
end
assert AeadParams.SIZE == 64
assert AeadParams.key == 0
assert AeadParams.nonce == 8
assert AeadParams.aad == 16
assert AeadParams.aad_len == 24
assert AeadParams.src == 32
assert AeadParams.dst == 40
assert AeadParams.len == 48
assert AeadParams.tag == 56

// ---- Stream XOR Parameter Record (48 bytes, C layout) ----
struct StreamXorParams, layout=c
	key:     u64                // +0   *const u8 (32 bytes)
	nonce:   u64                // +8   *const u8 (12 bytes)
	src:     u64                // +16  *const u8 (len bytes)
	dst:     u64                // +24  *u8 (len bytes)
	len:     u64                // +32  usize
	counter: u32                // +40  u32 initial block counter
	pad0:    u32                // +44  alignment padding (0)
end
assert StreamXorParams.SIZE == 48
assert StreamXorParams.key == 0
assert StreamXorParams.nonce == 8
assert StreamXorParams.src == 16
assert StreamXorParams.dst == 24
assert StreamXorParams.len == 32
assert StreamXorParams.counter == 40
assert StreamXorParams.pad0 == 44

// ---- Internal Poly1305 Streaming State (128 bytes, stack-allocated by caller) ----
struct Poly1305State, layout=c
	h:   u64[5]                 // +0..39   accumulator in 26-bit limbs (h0..h4)
	r:   u64[5]                 // +40..79  clamped r in 26-bit limbs (r0..r4)
	s:   u64[4]                 // +80..111 precomputed 5*r1, 5*r2, 5*r3, 5*r4
	pad: u32[4]                 // +112..127 key[16..32]
end
assert Poly1305State.SIZE == 128
assert Poly1305State.h == 0
assert Poly1305State.r == 40
assert Poly1305State.s == 80
assert Poly1305State.pad == 112

// ============================================================================
// Contracts
// ============================================================================

// prove: secret_mem abi.arg0
contract chacha20_qround
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg2, abi.arg3
// hydro: function block(key32: *const u8, counter: u32, nonce12: *const u8, out64: *u8)
contract block
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function stream_xor(params: *const StreamXorParams)
contract stream_xor
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg1
contract poly1305_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg1
contract poly1305_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract poly1305_update_padded
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg1
contract poly1305_finish
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function mac(key32: *const u8, msg: *const u8, len: usize, tag16: *u8)
contract mac
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function seal(params: *const AeadParams): bool
contract seal
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 752
	stack_net 0
end

// hydro: function open(params: *const AeadParams): bool
contract open
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- ChaCha20 Quarter Round: chacha20_qround(st, packed_offs) ----
// packed_offs = oa | (ob << 8) | (oc << 16) | (od << 24)
align 4
chacha20_qround:
	do
		let st @ abi.arg0, packed @ abi.arg1
		let oa @ abi.arg1, ob @ abi.arg2, oc @ abi.arg3, od @ abi.t0
		let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, tmp @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			od = packed
			od >>= 24
			oc = packed
			oc >>= 16
			oc &= 0xff
			ob = packed
			ob >>= 8
			ob &= 0xff
			oa &= 0xff

			va = mem32[st + oa]
			vb = mem32[st + ob]
			vc = mem32[st + oc]
			vd = mem32[st + od]

			// a += b; d ^= a; d <<<= 16
			va:32 += vb:32
			vd:32 ~= va:32
			tmp:32 = vd:32
			vd:32 <<= 16
			tmp:32 >>= 16
			vd:32 |= tmp:32

			// c += d; b ^= c; b <<<= 12
			vc:32 += vd:32
			vb:32 ~= vc:32
			tmp:32 = vb:32
			vb:32 <<= 12
			tmp:32 >>= 20
			vb:32 |= tmp:32

			// a += b; d ^= a; d <<<= 8
			va:32 += vb:32
			vd:32 ~= va:32
			tmp:32 = vd:32
			vd:32 <<= 8
			tmp:32 >>= 24
			vd:32 |= tmp:32

			// c += d; b ^= c; b <<<= 7
			vc:32 += vd:32
			vb:32 ~= vc:32
			tmp:32 = vb:32
			vb:32 <<= 7
			tmp:32 >>= 25
			vb:32 |= tmp:32

			mem32[st + oa] = va:32
			mem32[st + ob] = vb:32
			mem32[st + oc] = vc:32
			mem32[st + od] = vd:32
		end
		ret
	end

// ---- RFC 8439 §2.3: block(key32, counter, nonce12, out64) ----
align 4
block:
	do
		let key @ abi.arg0, ctr @ abi.arg1, nonce @ abi.arg2, outp @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0, cnt @ abi.s1, work_p @ abi.s2, init_p @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(init_st: u8[64], work_st: u8[64]), align 16
			out_s = outp
			addr_stack @init_p, frame.init_st
			addr_stack @work_p, frame.work_st

			// Constants: "expand 32-byte k"
			movi @t0, 0x61707865
			mem32[init_p + 0] = t0:32
			movi @t0, 0x3320646e
			mem32[init_p + 4] = t0:32
			movi @t0, 0x79622d32
			mem32[init_p + 8] = t0:32
			movi @t0, 0x6b206574
			mem32[init_p + 12] = t0:32

			// Key (8 u32 words)
			cnt = 0
			while cnt <u 32 do
				t0 = mem32[key + cnt]
				t1 = cnt
				t1 += 16
				mem32[init_p + t1] = t0:32
				cnt += 4
			end

			// Counter (u32) + Nonce (3 u32 words)
			mem32[init_p + 48] = ctr:32
			t0 = mem32[nonce + 0]
			mem32[init_p + 52] = t0:32
			t0 = mem32[nonce + 4]
			mem32[init_p + 56] = t0:32
			t0 = mem32[nonce + 8]
			mem32[init_p + 60] = t0:32

			// Copy init_st -> work_st
			cnt = 0
			while cnt <u 64 do
				t0 = mem64[init_p + cnt]
				mem64[work_p + cnt] = t0
				cnt += 8
			end

			// 10 double-rounds (20 rounds)
			cnt = 10
			while cnt ~= 0 do
				// Column rounds
				a0 = work_p
				movi @a1, 0x30201000
				invoke chacha20_qround

				a0 = work_p
				movi @a1, 0x34241404
				invoke chacha20_qround

				a0 = work_p
				movi @a1, 0x38281808
				invoke chacha20_qround

				a0 = work_p
				movi @a1, 0x3c2c1c0c
				invoke chacha20_qround

				// Diagonal rounds
				a0 = work_p
				movi @a1, 0x3c281400
				invoke chacha20_qround

				a0 = work_p
				movi @a1, 0x302c1804
				invoke chacha20_qround

				a0 = work_p
				movi @a1, 0x34201c08
				invoke chacha20_qround

				a0 = work_p
				movi @a1, 0x3824100c
				invoke chacha20_qround

				cnt -= 1
			end

			// Add initial state and serialize little-endian to out64
			cnt = 0
			while cnt <u 64 do
				t0 = mem32[work_p + cnt]
				t1 = mem32[init_p + cnt]
				t0:32 += t1:32
				mem32[out_s + cnt] = t0:32
				cnt += 4
			end

			// Scrub init_st and work_st on stack
			t0 = 0
			cnt = 0
			while cnt <u 64 do
				mem64[init_p + cnt] = t0
				mem64[work_p + cnt] = t0
				cnt += 8
			end
		end
		ret
	end

// ---- RFC 8439 §2.4: stream_xor(params: *const StreamXorParams) ----
align 4
stream_xor:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let key_s @ abi.s0, ctr_s @ abi.s1, nonce_s @ abi.s2
		let src_s @ abi.s3, dst_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(blk: u8[64], rem_s: u64), align 16
			key_s = mem64[a0 + StreamXorParams.key]
			ctr_s = mem32[a0 + StreamXorParams.counter]
			nonce_s = mem64[a0 + StreamXorParams.nonce]
			src_s = mem64[a0 + StreamXorParams.src]
			dst_s = mem64[a0 + StreamXorParams.dst]
			t0 = mem64[a0 + StreamXorParams.len]
			mem64[stack + frame.rem_s] = t0

			a1 = t0
			while a1 ~= 0 do
				a0 = key_s
				a1:32 = ctr_s:32
				a2 = nonce_s
				addr_stack @a3, frame.blk
				invoke block

				ctr_s:32 += 1

				// chunk = min(rem_s, 64)
				a1 = mem64[stack + frame.rem_s]
				if a1 >u 64 then
					a1 = 64
				end

				addr_stack @a3, frame.blk
				a2 = 0
				while a2 <u a1 do
					t0 = mem8[src_s + a2]
					t1 = mem8[a3 + a2]
					t0 ~= t1
					mem8[dst_s + a2] = t0
					a2 += 1
				end

				src_s += a1
				dst_s += a1
				t0 = mem64[stack + frame.rem_s]
				t0 -= a1
				mem64[stack + frame.rem_s] = t0
				a1 = t0
			end

			// Scrub keystream block on stack
			t0 = 0
			addr_stack @a3, frame.blk
			a2 = 0
			while a2 <u 64 do
				mem64[a3 + a2] = t0
				a2 += 8
			end
		end
		ret
	end

// ---- Poly1305: poly1305_init(st, key32) ----
align 4
poly1305_init:
	do
		let st @ abi.arg0, key @ abi.arg1
		let m0 @ abi.arg2, m1 @ abi.arg3
		let tmp @ abi.t0, tmp2 @ abi.t1
		let r0 @ abi.s0, r1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			// Zero accumulator h[0..4]
			tmp = 0
			mem64[st + 0] = tmp
			mem64[st + 8] = tmp
			mem64[st + 16] = tmp
			mem64[st + 24] = tmp
			mem64[st + 32] = tmp

			// Load and clamp r (RFC 8439 §2.5)
			m0 = mem32[key + 0]
			m1 = mem32[key + 4]
			m2 = mem32[key + 8]
			m3 = mem32[key + 12]
			m0 &= 0x0fffffff
			m1 &= 0x0ffffffc
			m2 &= 0x0ffffffc
			m3 &= 0x0ffffffc

			// Extract 26-bit limbs r0..r4 and precompute s1..s4 = 5 * r1..r4
			r0 = m0
			r0 &= 0x03ffffff
			mem64[st + 40] = r0

			r1 = m0
			r1 >>= 26
			tmp = m1
			tmp <<= 6
			r1 |= tmp
			r1 &= 0x03ffffff
			mem64[st + 48] = r1
			tmp2 = r1
			tmp2 <<= 2
			tmp2 += r1
			mem64[st + 80] = tmp2

			r1 = m1
			r1 >>= 20
			tmp = m2
			tmp <<= 12
			r1 |= tmp
			r1 &= 0x03ffffff
			mem64[st + 56] = r1
			tmp2 = r1
			tmp2 <<= 2
			tmp2 += r1
			mem64[st + 88] = tmp2

			r1 = m2
			r1 >>= 14
			tmp = m3
			tmp <<= 18
			r1 |= tmp
			r1 &= 0x03ffffff
			mem64[st + 64] = r1
			tmp2 = r1
			tmp2 <<= 2
			tmp2 += r1
			mem64[st + 96] = tmp2

			r1 = m3
			r1 >>= 8
			mem64[st + 72] = r1
			tmp2 = r1
			tmp2 <<= 2
			tmp2 += r1
			mem64[st + 104] = tmp2

			// Load pad = key[16..32]
			tmp = mem32[key + 16]
			mem32[st + 112] = tmp:32
			tmp = mem32[key + 20]
			mem32[st + 116] = tmp:32
			tmp = mem32[key + 24]
			mem32[st + 120] = tmp:32
			tmp = mem32[key + 28]
			mem32[st + 124] = tmp:32
		end
		ret
	end

// ---- Poly1305: poly1305_block(st, blk16, hibit) ----
align 4
poly1305_block:
	do
		let a0 @ abi.arg0, blk @ abi.arg1, hibit @ abi.arg2
		let m0 @ abi.arg3, m1 @ abi.t0, tmp2 @ abi.t1
		let ah0 @ abi.s0, ah1 @ abi.s1, ah2 @ abi.s2, ah3 @ abi.s3, ah4 @ abi.s4, st @ abi.arg3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d0: u64, d1: u64, d2: u64, d3: u64, d4: u64, st_s: u64), align 16
			mem64[stack + frame.st_s] = a0
			ah0 = mem64[a0 + 0]
			ah1 = mem64[a0 + 8]
			ah2 = mem64[a0 + 16]
			ah3 = mem64[a0 + 24]
			ah4 = mem64[a0 + 32]

			// Load 16-byte block as 4 little-endian u32 words and add h += m (in 26-bit limbs, with hibit in limb 4)
			m0 = mem32[blk + 0]
			m1 = mem32[blk + 4]

			a0 = m0
			a0 &= 0x03ffffff
			ah0 += a0

			a0 = m0
			a0 >>= 26
			tmp2 = m1
			tmp2 <<= 6
			a0 |= tmp2
			a0 &= 0x03ffffff
			ah1 += a0

			m0 = mem32[blk + 8]
			a0 = m1
			a0 >>= 20
			tmp2 = m0
			tmp2 <<= 12
			a0 |= tmp2
			a0 &= 0x03ffffff
			ah2 += a0

			m1 = mem32[blk + 12]
			a0 = m0
			a0 >>= 14
			tmp2 = m1
			tmp2 <<= 18
			a0 |= tmp2
			a0 &= 0x03ffffff
			ah3 += a0

			a0 = m1
			a0 >>= 8
			a0 |= hibit
			ah4 += a0

			st = mem64[stack + frame.st_s]

			// Multiply h *= r (mod 2^130 - 5) in u64 (max sum < 2^60, zero overflow)
			// d0 = ah0*r0 + ah1*s4 + ah2*s3 + ah3*s2 + ah4*s1
			a0 = ah0
			blk = mem64[st + 40]
			a0 *= blk
			blk = ah1
			hibit = mem64[st + 104]
			blk *= hibit
			a0 += blk
			blk = ah2
			hibit = mem64[st + 96]
			blk *= hibit
			a0 += blk
			blk = ah3
			hibit = mem64[st + 88]
			blk *= hibit
			a0 += blk
			blk = ah4
			hibit = mem64[st + 80]
			blk *= hibit
			a0 += blk
			mem64[stack + frame.d0] = a0

			// d1 = ah0*r1 + ah1*r0 + ah2*s4 + ah3*s3 + ah4*s2
			a0 = ah0
			blk = mem64[st + 48]
			a0 *= blk
			blk = ah1
			hibit = mem64[st + 40]
			blk *= hibit
			a0 += blk
			blk = ah2
			hibit = mem64[st + 104]
			blk *= hibit
			a0 += blk
			blk = ah3
			hibit = mem64[st + 96]
			blk *= hibit
			a0 += blk
			blk = ah4
			hibit = mem64[st + 88]
			blk *= hibit
			a0 += blk
			mem64[stack + frame.d1] = a0

			// d2 = ah0*r2 + ah1*r1 + ah2*r0 + ah3*s4 + ah4*s3
			a0 = ah0
			blk = mem64[st + 56]
			a0 *= blk
			blk = ah1
			hibit = mem64[st + 48]
			blk *= hibit
			a0 += blk
			blk = ah2
			hibit = mem64[st + 40]
			blk *= hibit
			a0 += blk
			blk = ah3
			hibit = mem64[st + 104]
			blk *= hibit
			a0 += blk
			blk = ah4
			hibit = mem64[st + 96]
			blk *= hibit
			a0 += blk
			mem64[stack + frame.d2] = a0

			// d3 = ah0*r3 + ah1*r2 + ah2*r1 + ah3*r0 + ah4*s4
			a0 = ah0
			blk = mem64[st + 64]
			a0 *= blk
			blk = ah1
			hibit = mem64[st + 56]
			blk *= hibit
			a0 += blk
			blk = ah2
			hibit = mem64[st + 48]
			blk *= hibit
			a0 += blk
			blk = ah3
			hibit = mem64[st + 40]
			blk *= hibit
			a0 += blk
			blk = ah4
			hibit = mem64[st + 104]
			blk *= hibit
			a0 += blk
			mem64[stack + frame.d3] = a0

			// d4 = ah0*r4 + ah1*r3 + ah2*r2 + ah3*r1 + ah4*r0
			a0 = ah0
			blk = mem64[st + 72]
			a0 *= blk
			blk = ah1
			hibit = mem64[st + 64]
			blk *= hibit
			a0 += blk
			blk = ah2
			hibit = mem64[st + 56]
			blk *= hibit
			a0 += blk
			blk = ah3
			hibit = mem64[st + 48]
			blk *= hibit
			a0 += blk
			blk = ah4
			hibit = mem64[st + 40]
			blk *= hibit
			a0 += blk
			mem64[stack + frame.d4] = a0

			// Partial carry propagation
			a0 = mem64[stack + frame.d0]
			blk = a0
			blk >>= 26
			ah0 = a0
			ah0 &= 0x03ffffff

			a0 = mem64[stack + frame.d1]
			a0 += blk
			blk = a0
			blk >>= 26
			ah1 = a0
			ah1 &= 0x03ffffff

			a0 = mem64[stack + frame.d2]
			a0 += blk
			blk = a0
			blk >>= 26
			ah2 = a0
			ah2 &= 0x03ffffff

			a0 = mem64[stack + frame.d3]
			a0 += blk
			blk = a0
			blk >>= 26
			ah3 = a0
			ah3 &= 0x03ffffff

			a0 = mem64[stack + frame.d4]
			a0 += blk
			blk = a0
			blk >>= 26
			ah4 = a0
			ah4 &= 0x03ffffff

			// Wrap top carry * 5 into ah0
			hibit = blk
			hibit <<= 2
			hibit += blk
			ah0 += hibit
			blk = ah0
			blk >>= 26
			ah0 &= 0x03ffffff
			ah1 += blk

			// Store updated ah0..ah4
			mem64[st + 0] = ah0
			mem64[st + 8] = ah1
			mem64[st + 16] = ah2
			mem64[st + 24] = ah3
			mem64[st + 32] = ah4

			// Scrub intermediate products on stack
			a0 = 0
			mem64[stack + frame.d0] = a0
			mem64[stack + frame.d1] = a0
			mem64[stack + frame.d2] = a0
			mem64[stack + frame.d3] = a0
			mem64[stack + frame.d4] = a0
		end
		ret
	end

// ---- Poly1305: poly1305_update_padded(st, data, len) ----
// Feeds `data || pad16(data)` as full 16-byte blocks (all with hibit = 1<<24).
align 4
poly1305_update_padded:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let st_s @ abi.s0, cur_s @ abi.s1, rem_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(tmp: u8[16]), align 16
			st_s = a0
			cur_s = a1
			rem_s = a2

			while rem_s >=u 16 do
				a0 = st_s
				a1 = cur_s
				movi @a2, 0x01000000
				invoke poly1305_block
				cur_s += 16
				rem_s -= 16
			end

			if rem_s ~= 0 then
				t0 = 0
				mem64[stack + frame.tmp] = t0
				mem64[stack + frame.tmp + 8] = t0
				addr_stack @a1, frame.tmp
				t0 = 0
				while t0 <u rem_s do
					t1 = mem8[cur_s + t0]
					mem8[a1 + t0] = t1
					t0 += 1
				end
				a0 = st_s
				addr_stack @a1, frame.tmp
				movi @a2, 0x01000000
				invoke poly1305_block
				t0 = 0
				mem64[stack + frame.tmp] = t0
				mem64[stack + frame.tmp + 8] = t0
			end
		end
		ret
	end

// ---- Poly1305: poly1305_finish(st, tag16) ----
// Constant-time final reduction mod (2^130 - 5) and addition of pad mod 2^128.
align 4
poly1305_finish:
	do
		let st @ abi.arg0, c @ abi.arg1
		let g0 @ abi.arg2, g1 @ abi.arg3
		let g4 @ abi.t0, tmp @ abi.t1
		let ah0 @ abi.s0, ah1 @ abi.s1, ah2 @ abi.s2, ah3 @ abi.s3, ah4 @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tag_s: u64, g2_s: u64, g3_s: u64), align 16
			mem64[stack + frame.tag_s] = c

			ah0 = mem64[st + 0]
			ah1 = mem64[st + 8]
			ah2 = mem64[st + 16]
			ah3 = mem64[st + 24]
			ah4 = mem64[st + 32]

			// Full carry chain
			c = ah1
			c >>= 26
			ah1 &= 0x03ffffff
			ah2 += c

			c = ah2
			c >>= 26
			ah2 &= 0x03ffffff
			ah3 += c

			c = ah3
			c >>= 26
			ah3 &= 0x03ffffff
			ah4 += c

			c = ah4
			c >>= 26
			ah4 &= 0x03ffffff
			tmp = c
			tmp <<= 2
			tmp += c
			ah0 += tmp

			c = ah0
			c >>= 26
			ah0 &= 0x03ffffff
			ah1 += c

			// Compute g = h + 5 - 2^130
			g0 = ah0
			g0 += 5
			c = g0
			c >>= 26
			g0 &= 0x03ffffff

			g1 = ah1
			g1 += c
			c = g1
			c >>= 26
			g1 &= 0x03ffffff

			g4 = ah2
			g4 += c
			c = g4
			c >>= 26
			g4 &= 0x03ffffff
			mem64[stack + frame.g2_s] = g4

			g4 = ah3
			g4 += c
			c = g4
			c >>= 26
			g4 &= 0x03ffffff
			mem64[stack + frame.g3_s] = g4

			g4 = ah4
			g4 += c
			movi @tmp, 0x04000000
			g4 -= tmp

			// Constant-time select: mask = all-1s if g4 < 0 (keep h), else 0 (use g)
			c = g4
			c >>>= 63
			tmp = c
			tmp = ~tmp

			ah0 &= c
			g0 &= tmp
			ah0 |= g0

			ah1 &= c
			g1 &= tmp
			ah1 |= g1

			ah2 &= c
			g0 = mem64[stack + frame.g2_s]
			g0 &= tmp
			ah2 |= g0

			ah3 &= c
			g1 = mem64[stack + frame.g3_s]
			g1 &= tmp
			ah3 |= g1

			ah4 &= c
			g4 &= tmp
			ah4 |= g4

			// Pack 26-bit limbs into four 32-bit words, add pad[0..3] mod 2^128, and write 16-byte LE tag
			g1 = mem64[stack + frame.tag_s]

			g0:32 = ah0:32
			tmp:32 = ah1:32
			tmp:32 <<= 26
			g0:32 |= tmp:32
			tmp = mem32[st + 112]
			g0 += tmp
			mem32[g1 + 0] = g0:32
			c = g0
			c >>= 32

			g0 = ah1
			g0 >>= 6
			tmp = ah2
			tmp <<= 20
			g0 |= tmp
			g0:32 := g0:32
			tmp = mem32[st + 116]
			g0 += tmp
			g0 += c
			mem32[g1 + 4] = g0:32
			c = g0
			c >>= 32

			g0 = ah2
			g0 >>= 12
			tmp = ah3
			tmp <<= 14
			g0 |= tmp
			g0:32 := g0:32
			tmp = mem32[st + 120]
			g0 += tmp
			g0 += c
			mem32[g1 + 8] = g0:32
			c = g0
			c >>= 32

			g0 = ah3
			g0 >>= 18
			tmp = ah4
			tmp <<= 8
			g0 |= tmp
			g0:32 := g0:32
			tmp = mem32[st + 124]
			g0 += tmp
			g0 += c
			mem32[g1 + 12] = g0:32
		end
		ret
	end

// ---- RFC 8439 §2.5: mac(key32, msg, len, tag16) ----
align 4
mac:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let msg_s @ abi.s0, rem_s @ abi.s1, tag_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pst: Poly1305State, tmp: u8[16]), align 16
			msg_s = a1
			rem_s = a2
			tag_s = a3

			a1 = a0
			addr_stack @a0, frame.pst
			invoke poly1305_init

			while rem_s >=u 16 do
				addr_stack @a0, frame.pst
				a1 = msg_s
				movi @a2, 0x01000000
				invoke poly1305_block
				msg_s += 16
				rem_s -= 16
			end

			if rem_s ~= 0 then
				t0 = 0
				mem64[stack + frame.tmp] = t0
				mem64[stack + frame.tmp + 8] = t0
				addr_stack @a1, frame.tmp
				t0 = 0
				while t0 <u rem_s do
					t1 = mem8[msg_s + t0]
					mem8[a1 + t0] = t1
					t0 += 1
				end
				t1 = 1
				mem8[a1 + rem_s] = t1
				addr_stack @a0, frame.pst
				addr_stack @a1, frame.tmp
				a2 = 0
				invoke poly1305_block
			end

			addr_stack @a0, frame.pst
			a1 = tag_s
			invoke poly1305_finish

			// Scrub Poly1305 state and partial block buffer on stack
			t0 = 0
			addr_stack @a0, frame.pst
			a1 = 0
			while a1 <u Poly1305State.SIZE do
				mem64[a0 + a1] = t0
				a1 += 8
			end
			mem64[stack + frame.tmp] = t0
			mem64[stack + frame.tmp + 8] = t0
		end
		ret
	end

// ---- RFC 8439 §2.8: seal(params: *const AeadParams): bool ----
align 4
seal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let p @ abi.s0
		frame save abi.lr, abi.s0, locals(otk: u8[64], pst: Poly1305State, lens: u8[16], sxp: StreamXorParams), align 16
			p = a0

			// 1. Derive one-time Poly1305 key using block counter 0
			a0 = mem64[p + AeadParams.key]
			a1 = 0
			a2 = mem64[p + AeadParams.nonce]
			addr_stack @a3, frame.otk
			invoke block

			// 2. Encrypt src -> dst starting at block counter 1
			addr_stack @a0, frame.sxp
			t0 = mem64[p + AeadParams.key]
			mem64[a0 + StreamXorParams.key] = t0
			t0 = mem64[p + AeadParams.nonce]
			mem64[a0 + StreamXorParams.nonce] = t0
			t0 = mem64[p + AeadParams.src]
			mem64[a0 + StreamXorParams.src] = t0
			t0 = mem64[p + AeadParams.dst]
			mem64[a0 + StreamXorParams.dst] = t0
			t0 = mem64[p + AeadParams.len]
			mem64[a0 + StreamXorParams.len] = t0
			t0 = 1
			mem32[a0 + StreamXorParams.counter] = t0:32
			t0 = 0
			mem32[a0 + StreamXorParams.pad0] = t0:32
			invoke stream_xor

			// 3. Poly1305 over aad || pad16 || ciphertext || pad16 || le64(aad_len) || le64(len)
			addr_stack @a0, frame.pst
			addr_stack @a1, frame.otk
			invoke poly1305_init

			addr_stack @a0, frame.pst
			a1 = mem64[p + AeadParams.aad]
			a2 = mem64[p + AeadParams.aad_len]
			invoke poly1305_update_padded

			addr_stack @a0, frame.pst
			a1 = mem64[p + AeadParams.dst]
			a2 = mem64[p + AeadParams.len]
			invoke poly1305_update_padded

			t0 = mem64[p + AeadParams.aad_len]
			mem64[stack + frame.lens] = t0
			t0 = mem64[p + AeadParams.len]
			mem64[stack + frame.lens + 8] = t0

			addr_stack @a0, frame.pst
			addr_stack @a1, frame.lens
			a2 = 16
			invoke poly1305_update_padded

			addr_stack @a0, frame.pst
			a1 = mem64[p + AeadParams.tag]
			invoke poly1305_finish

			// Scrub one-time key material (all 64B) and Poly1305 state on stack
			t0 = 0
			addr_stack @a0, frame.otk
			a1 = 0
			while a1 <u 64 do
				mem64[a0 + a1] = t0
				a1 += 8
			end
			addr_stack @a0, frame.pst
			a1 = 0
			while a1 <u Poly1305State.SIZE do
				mem64[a0 + a1] = t0
				a1 += 8
			end

			rv = 1
		end
		ret
	end

// ---- RFC 8439 §2.8: open(params: *const AeadParams): bool ----
align 4
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0
		frame save abi.lr, abi.s0, locals(otk: u8[64], pst: Poly1305State, lens: u8[16], calc_tag: u8[16], sxp: StreamXorParams), align 16
			p = a0

			// 1. Derive one-time Poly1305 key using block counter 0
			a0 = mem64[p + AeadParams.key]
			a1 = 0
			a2 = mem64[p + AeadParams.nonce]
			addr_stack @a3, frame.otk
			invoke block

			// 2. Compute expected tag over aad + ciphertext (src) BEFORE decrypting (in-place safe!)
			addr_stack @a0, frame.pst
			addr_stack @a1, frame.otk
			invoke poly1305_init

			addr_stack @a0, frame.pst
			a1 = mem64[p + AeadParams.aad]
			a2 = mem64[p + AeadParams.aad_len]
			invoke poly1305_update_padded

			addr_stack @a0, frame.pst
			a1 = mem64[p + AeadParams.src]
			a2 = mem64[p + AeadParams.len]
			invoke poly1305_update_padded

			t0 = mem64[p + AeadParams.aad_len]
			mem64[stack + frame.lens] = t0
			t0 = mem64[p + AeadParams.len]
			mem64[stack + frame.lens + 8] = t0

			addr_stack @a0, frame.pst
			addr_stack @a1, frame.lens
			a2 = 16
			invoke poly1305_update_padded

			addr_stack @a0, frame.pst
			addr_stack @a1, frame.calc_tag
			invoke poly1305_finish

			// Scrub one-time key material (all 64B) and Poly1305 state on stack
			t0 = 0
			addr_stack @a0, frame.otk
			a1 = 0
			while a1 <u 64 do
				mem64[a0 + a1] = t0
				a1 += 8
			end
			addr_stack @a0, frame.pst
			a1 = 0
			while a1 <u Poly1305State.SIZE do
				mem64[a0 + a1] = t0
				a1 += 8
			end

			// 3. Constant-time tag comparison (OR-accumulator over all 16 bytes, no early exit)
			a1 = mem64[p + AeadParams.tag]
			addr_stack @a2, frame.calc_tag
			a3 = 0
			a0 = 0
			while a0 <u 16 do
				t0 = mem8[a1 + a0]
				t1 = mem8[a2 + a0]
				t0 ~= t1
				a3 |= t0
				a0 += 1
			end

			// Scrub computed tag on stack
			t0 = 0
			mem64[stack + frame.calc_tag] = t0
			mem64[stack + frame.calc_tag + 8] = t0

			// 4. On mismatch, zero dst[0..len) and return 0; on match, decrypt src -> dst and return 1
			if a3 ~= 0 then
				a1 = mem64[p + AeadParams.dst]
				a2 = mem64[p + AeadParams.len]
				t0 = 0
				while a2 ~= 0 do
					mem8[a1] = t0
					a1 += 1
					a2 -= 1
				end
				rv = 0
			else
				addr_stack @a0, frame.sxp
				t0 = mem64[p + AeadParams.key]
				mem64[a0 + StreamXorParams.key] = t0
				t0 = mem64[p + AeadParams.nonce]
				mem64[a0 + StreamXorParams.nonce] = t0
				t0 = mem64[p + AeadParams.src]
				mem64[a0 + StreamXorParams.src] = t0
				t0 = mem64[p + AeadParams.dst]
				mem64[a0 + StreamXorParams.dst] = t0
				t0 = mem64[p + AeadParams.len]
				mem64[a0 + StreamXorParams.len] = t0
				t0 = 1
				mem32[a0 + StreamXorParams.counter] = t0:32
				t0 = 0
				mem32[a0 + StreamXorParams.pad0] = t0:32
				invoke stream_xor
				rv = 1
			end
		end
		ret
	end

end

// ============================================================================
// Opt-in SIMD 4-Block Parallel ChaCha20 (256 bytes/iter, 100% constant-time)
// ============================================================================

if_arch x86_64
	if_abi win64_x64
		// hydro: function stream_xor_avx2(params: *const StreamXorParams)
		contract stream_xor_avx2
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 768
			stack_net 0
		end
	else
		// hydro: function stream_xor_avx2(params: *const StreamXorParams)
		contract stream_xor_avx2
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, ymm0..ymm15, flags
			stack_max 576
			stack_net 0
		end
	end

	region text_avx2, align=32, requires=avx2, allow_simd

	align 32
	_cc_avx2_rot16:
		byte 2, 3, 0, 1, 6, 7, 4, 5, 10, 11, 8, 9, 14, 15, 12, 13
		byte 2, 3, 0, 1, 6, 7, 4, 5, 10, 11, 8, 9, 14, 15, 12, 13
	_cc_avx2_rot8:
		byte 3, 0, 1, 2, 7, 4, 5, 6, 11, 8, 9, 10, 15, 12, 13, 14
		byte 3, 0, 1, 2, 7, 4, 5, 6, 11, 8, 9, 10, 15, 12, 13, 14
	_cc_avx2_inc07:
		dword 0, 1, 2, 3, 4, 5, 6, 7
	_cc_avx2_c0:
		dword 0x61707865
	_cc_avx2_c1:
		dword 0x3320646e
	_cc_avx2_c2:
		dword 0x79622d32
	_cc_avx2_c3:
		dword 0x6b206574

		// stream_xor_avx2(params: *const StreamXorParams)
		// Processes 8 ChaCha20 blocks (512 bytes) per 20-round iteration in transposed
		// 8x32-bit AVX2 lanes (ymm0..ymm13 = s0..s13, stack = s14..s15, ymm14..ymm15 = scratch).
		// Preserves xmm6..xmm15 on win64_x64. Tails < 512 bytes delegate to scalar `stream_xor`.
		// Scrubs all ymm registers and stack state before returning.
		align 16
	stream_xor_avx2:
		if_abi win64_x64
			mov rax, qword [rcx + StreamXorParams.len]
		else
			mov rax, qword [rdi + StreamXorParams.len]
		end
		cmp rax, 512
		jb stream_xor

		if_abi win64_x64
			sub rsp, 312
			vmovdqu xmmword [rsp + 144], xmm6
			vmovdqu xmmword [rsp + 160], xmm7
			vmovdqu xmmword [rsp + 176], xmm8
			vmovdqu xmmword [rsp + 192], xmm9
			vmovdqu xmmword [rsp + 208], xmm10
			vmovdqu xmmword [rsp + 224], xmm11
			vmovdqu xmmword [rsp + 240], xmm12
			vmovdqu xmmword [rsp + 256], xmm13
			vmovdqu xmmword [rsp + 272], xmm14
			vmovdqu xmmword [rsp + 288], xmm15
			mov r8, qword [rcx + StreamXorParams.key]
			mov r9, qword [rcx + StreamXorParams.nonce]
			mov r10, qword [rcx + StreamXorParams.src]
			mov r11, qword [rcx + StreamXorParams.dst]
			mov edx, dword [rcx + StreamXorParams.counter]
			mov rcx, rax
		else
			sub rsp, 120
			mov r8, qword [rdi + StreamXorParams.key]
			mov r9, qword [rdi + StreamXorParams.nonce]
			mov r10, qword [rdi + StreamXorParams.src]
			mov r11, qword [rdi + StreamXorParams.dst]
			mov edx, dword [rdi + StreamXorParams.counter]
			mov rcx, rax
		end

	.avx2_blk8_lp:
		// Broadcast 16 initial state words across 8x32-bit lanes
		vpbroadcastd ymm0, dword [rel _cc_avx2_c0]
		vpbroadcastd ymm1, dword [rel _cc_avx2_c1]
		vpbroadcastd ymm2, dword [rel _cc_avx2_c2]
		vpbroadcastd ymm3, dword [rel _cc_avx2_c3]
		vpbroadcastd ymm4, dword [r8]
		vpbroadcastd ymm5, dword [r8 + 4]
		vpbroadcastd ymm6, dword [r8 + 8]
		vpbroadcastd ymm7, dword [r8 + 12]
		vpbroadcastd ymm8, dword [r8 + 16]
		vpbroadcastd ymm9, dword [r8 + 20]
		vpbroadcastd ymm10, dword [r8 + 24]
		vpbroadcastd ymm11, dword [r8 + 28]
		vmovd xmm12, edx
		vpbroadcastd ymm12, xmm12
		vpaddd ymm12, ymm12, ymmword [rel _cc_avx2_inc07]
		vpbroadcastd ymm13, dword [r9]
		vpbroadcastd ymm14, dword [r9 + 4]
		vpbroadcastd ymm15, dword [r9 + 8]
		if_abi win64_x64
			vmovdqu ymmword [rsp + 80], ymm14
			vmovdqu ymmword [rsp + 112], ymm15
		else
			vmovdqu ymmword [rsp + 48], ymm14
			vmovdqu ymmword [rsp + 80], ymm15
		end

		mov eax, 10
	.avx2_rnd_lp:
		// ---- Column Rounds 0 & 1 interleaved: QR(0,4,8,12) & QR(1,5,9,13) ----
		vpaddd ymm0, ymm0, ymm4
		vpaddd ymm1, ymm1, ymm5
		vpxor ymm12, ymm12, ymm0
		vpxor ymm13, ymm13, ymm1
		vpshufb ymm12, ymm12, ymmword [rel _cc_avx2_rot16]
		vpshufb ymm13, ymm13, ymmword [rel _cc_avx2_rot16]

		vpaddd ymm8, ymm8, ymm12
		vpaddd ymm9, ymm9, ymm13
		vpxor ymm4, ymm4, ymm8
		vpxor ymm5, ymm5, ymm9
		vpslld ymm14, ymm4, 12
		vpsrld ymm4, ymm4, 20
		vpslld ymm15, ymm5, 12
		vpsrld ymm5, ymm5, 20
		vpxor ymm4, ymm4, ymm14
		vpxor ymm5, ymm5, ymm15

		vpaddd ymm0, ymm0, ymm4
		vpaddd ymm1, ymm1, ymm5
		vpxor ymm12, ymm12, ymm0
		vpxor ymm13, ymm13, ymm1
		vpshufb ymm12, ymm12, ymmword [rel _cc_avx2_rot8]
		vpshufb ymm13, ymm13, ymmword [rel _cc_avx2_rot8]

		vpaddd ymm8, ymm8, ymm12
		vpaddd ymm9, ymm9, ymm13
		vpxor ymm4, ymm4, ymm8
		vpxor ymm5, ymm5, ymm9
		vpslld ymm14, ymm4, 7
		vpsrld ymm4, ymm4, 25
		vpslld ymm15, ymm5, 7
		vpsrld ymm5, ymm5, 25
		vpxor ymm4, ymm4, ymm14
		vpxor ymm5, ymm5, ymm15

		// ---- Column Round 2: QR(2,6,10,s14) ----
		if_abi win64_x64
			vmovdqu ymm14, ymmword [rsp + 80]
		else
			vmovdqu ymm14, ymmword [rsp + 48]
		end
		vpaddd ymm2, ymm2, ymm6
		vpxor ymm14, ymm14, ymm2
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot16]
		vpaddd ymm10, ymm10, ymm14
		vpxor ymm6, ymm6, ymm10
		vpslld ymm15, ymm6, 12
		vpsrld ymm6, ymm6, 20
		vpxor ymm6, ymm6, ymm15
		vpaddd ymm2, ymm2, ymm6
		vpxor ymm14, ymm14, ymm2
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot8]
		vpaddd ymm10, ymm10, ymm14
		vpxor ymm6, ymm6, ymm10
		vpslld ymm15, ymm6, 7
		vpsrld ymm6, ymm6, 25
		vpxor ymm6, ymm6, ymm15
		if_abi win64_x64
			vmovdqu ymmword [rsp + 80], ymm14
		else
			vmovdqu ymmword [rsp + 48], ymm14
		end

		// ---- Column Round 3: QR(3,7,11,s15) — keep s15 in ymm14 for Diagonal Round 0 ----
		if_abi win64_x64
			vmovdqu ymm14, ymmword [rsp + 112]
		else
			vmovdqu ymm14, ymmword [rsp + 80]
		end
		vpaddd ymm3, ymm3, ymm7
		vpxor ymm14, ymm14, ymm3
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot16]
		vpaddd ymm11, ymm11, ymm14
		vpxor ymm7, ymm7, ymm11
		vpslld ymm15, ymm7, 12
		vpsrld ymm7, ymm7, 20
		vpxor ymm7, ymm7, ymm15
		vpaddd ymm3, ymm3, ymm7
		vpxor ymm14, ymm14, ymm3
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot8]
		vpaddd ymm11, ymm11, ymm14
		vpxor ymm7, ymm7, ymm11
		vpslld ymm15, ymm7, 7
		vpsrld ymm7, ymm7, 25
		vpxor ymm7, ymm7, ymm15

		// ---- Diagonal Round 0: QR(0,5,10,s15 in ymm14) ----
		vpaddd ymm0, ymm0, ymm5
		vpxor ymm14, ymm14, ymm0
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot16]
		vpaddd ymm10, ymm10, ymm14
		vpxor ymm5, ymm5, ymm10
		vpslld ymm15, ymm5, 12
		vpsrld ymm5, ymm5, 20
		vpxor ymm5, ymm5, ymm15
		vpaddd ymm0, ymm0, ymm5
		vpxor ymm14, ymm14, ymm0
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot8]
		vpaddd ymm10, ymm10, ymm14
		vpxor ymm5, ymm5, ymm10
		vpslld ymm15, ymm5, 7
		vpsrld ymm5, ymm5, 25
		vpxor ymm5, ymm5, ymm15
		if_abi win64_x64
			vmovdqu ymmword [rsp + 112], ymm14
		else
			vmovdqu ymmword [rsp + 80], ymm14
		end

		// ---- Diagonal Rounds 1 & 2 interleaved: QR(1,6,11,12) & QR(2,7,8,13) ----
		vpaddd ymm1, ymm1, ymm6
		vpaddd ymm2, ymm2, ymm7
		vpxor ymm12, ymm12, ymm1
		vpxor ymm13, ymm13, ymm2
		vpshufb ymm12, ymm12, ymmword [rel _cc_avx2_rot16]
		vpshufb ymm13, ymm13, ymmword [rel _cc_avx2_rot16]

		vpaddd ymm11, ymm11, ymm12
		vpaddd ymm8, ymm8, ymm13
		vpxor ymm6, ymm6, ymm11
		vpxor ymm7, ymm7, ymm8
		vpslld ymm14, ymm6, 12
		vpsrld ymm6, ymm6, 20
		vpslld ymm15, ymm7, 12
		vpsrld ymm7, ymm7, 20
		vpxor ymm6, ymm6, ymm14
		vpxor ymm7, ymm7, ymm15

		vpaddd ymm1, ymm1, ymm6
		vpaddd ymm2, ymm2, ymm7
		vpxor ymm12, ymm12, ymm1
		vpxor ymm13, ymm13, ymm2
		vpshufb ymm12, ymm12, ymmword [rel _cc_avx2_rot8]
		vpshufb ymm13, ymm13, ymmword [rel _cc_avx2_rot8]

		vpaddd ymm11, ymm11, ymm12
		vpaddd ymm8, ymm8, ymm13
		vpxor ymm6, ymm6, ymm11
		vpxor ymm7, ymm7, ymm8
		vpslld ymm14, ymm6, 7
		vpsrld ymm6, ymm6, 25
		vpslld ymm15, ymm7, 7
		vpsrld ymm7, ymm7, 25
		vpxor ymm6, ymm6, ymm14
		vpxor ymm7, ymm7, ymm15

		// ---- Diagonal Round 3: QR(3,4,9,s14) ----
		if_abi win64_x64
			vmovdqu ymm14, ymmword [rsp + 80]
		else
			vmovdqu ymm14, ymmword [rsp + 48]
		end
		vpaddd ymm3, ymm3, ymm4
		vpxor ymm14, ymm14, ymm3
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot16]
		vpaddd ymm9, ymm9, ymm14
		vpxor ymm4, ymm4, ymm9
		vpslld ymm15, ymm4, 12
		vpsrld ymm4, ymm4, 20
		vpxor ymm4, ymm4, ymm15
		vpaddd ymm3, ymm3, ymm4
		vpxor ymm14, ymm14, ymm3
		vpshufb ymm14, ymm14, ymmword [rel _cc_avx2_rot8]
		vpaddd ymm9, ymm9, ymm14
		vpxor ymm4, ymm4, ymm9
		vpslld ymm15, ymm4, 7
		vpsrld ymm4, ymm4, 25
		vpxor ymm4, ymm4, ymm15
		if_abi win64_x64
			vmovdqu ymmword [rsp + 80], ymm14
		else
			vmovdqu ymmword [rsp + 48], ymm14
		end

		dec eax
		jnz .avx2_rnd_lp

		// ---- Finalize: add initial state, 4x4 transpose per row group, XOR with src -> dst ----
		// Row 0: ymm0..ymm3 (+ const) -> offsets 0,64,128,192 (lo128) & 256,320,384,448 (hi128)
		vpbroadcastd ymm14, dword [rel _cc_avx2_c0]
		vpbroadcastd ymm15, dword [rel _cc_avx2_c1]
		vpaddd ymm0, ymm0, ymm14
		vpaddd ymm1, ymm1, ymm15
		vpbroadcastd ymm14, dword [rel _cc_avx2_c2]
		vpbroadcastd ymm15, dword [rel _cc_avx2_c3]
		vpaddd ymm2, ymm2, ymm14
		vpaddd ymm3, ymm3, ymm15

		vpunpckldq ymm14, ymm0, ymm1
		vpunpckhdq ymm15, ymm0, ymm1
		vpunpckldq ymm0, ymm2, ymm3
		vpunpckhdq ymm1, ymm2, ymm3
		vpunpcklqdq ymm2, ymm14, ymm0
		vpunpckhqdq ymm3, ymm14, ymm0
		vpunpcklqdq ymm14, ymm15, ymm1
		vpunpckhqdq ymm15, ymm15, ymm1

		vpxor xmm0, xmm2, xmmword [r10]
		vmovdqu xmmword [r11], xmm0
		vextracti128 xmm1, ymm2, 1
		vpxor xmm1, xmm1, xmmword [r10 + 256]
		vmovdqu xmmword [r11 + 256], xmm1

		vpxor xmm0, xmm3, xmmword [r10 + 64]
		vmovdqu xmmword [r11 + 64], xmm0
		vextracti128 xmm1, ymm3, 1
		vpxor xmm1, xmm1, xmmword [r10 + 320]
		vmovdqu xmmword [r11 + 320], xmm1

		vpxor xmm0, xmm14, xmmword [r10 + 128]
		vmovdqu xmmword [r11 + 128], xmm0
		vextracti128 xmm1, ymm14, 1
		vpxor xmm1, xmm1, xmmword [r10 + 384]
		vmovdqu xmmword [r11 + 384], xmm1

		vpxor xmm0, xmm15, xmmword [r10 + 192]
		vmovdqu xmmword [r11 + 192], xmm0
		vextracti128 xmm1, ymm15, 1
		vpxor xmm1, xmm1, xmmword [r10 + 448]
		vmovdqu xmmword [r11 + 448], xmm1

		// Row 1: ymm4..ymm7 (+ key[0..15]) -> offsets +16
		vpbroadcastd ymm0, dword [r8]
		vpbroadcastd ymm1, dword [r8 + 4]
		vpbroadcastd ymm2, dword [r8 + 8]
		vpbroadcastd ymm3, dword [r8 + 12]
		vpaddd ymm4, ymm4, ymm0
		vpaddd ymm5, ymm5, ymm1
		vpaddd ymm6, ymm6, ymm2
		vpaddd ymm7, ymm7, ymm3

		vpunpckldq ymm14, ymm4, ymm5
		vpunpckhdq ymm15, ymm4, ymm5
		vpunpckldq ymm0, ymm6, ymm7
		vpunpckhdq ymm1, ymm6, ymm7
		vpunpcklqdq ymm2, ymm14, ymm0
		vpunpckhqdq ymm3, ymm14, ymm0
		vpunpcklqdq ymm14, ymm15, ymm1
		vpunpckhqdq ymm15, ymm15, ymm1

		vpxor xmm0, xmm2, xmmword [r10 + 16]
		vmovdqu xmmword [r11 + 16], xmm0
		vextracti128 xmm1, ymm2, 1
		vpxor xmm1, xmm1, xmmword [r10 + 272]
		vmovdqu xmmword [r11 + 272], xmm1

		vpxor xmm0, xmm3, xmmword [r10 + 80]
		vmovdqu xmmword [r11 + 80], xmm0
		vextracti128 xmm1, ymm3, 1
		vpxor xmm1, xmm1, xmmword [r10 + 336]
		vmovdqu xmmword [r11 + 336], xmm1

		vpxor xmm0, xmm14, xmmword [r10 + 144]
		vmovdqu xmmword [r11 + 144], xmm0
		vextracti128 xmm1, ymm14, 1
		vpxor xmm1, xmm1, xmmword [r10 + 400]
		vmovdqu xmmword [r11 + 400], xmm1

		vpxor xmm0, xmm15, xmmword [r10 + 208]
		vmovdqu xmmword [r11 + 208], xmm0
		vextracti128 xmm1, ymm15, 1
		vpxor xmm1, xmm1, xmmword [r10 + 464]
		vmovdqu xmmword [r11 + 464], xmm1

		// Row 2: ymm8..ymm11 (+ key[16..31]) -> offsets +32
		vpbroadcastd ymm0, dword [r8 + 16]
		vpbroadcastd ymm1, dword [r8 + 20]
		vpbroadcastd ymm2, dword [r8 + 24]
		vpbroadcastd ymm3, dword [r8 + 28]
		vpaddd ymm8, ymm8, ymm0
		vpaddd ymm9, ymm9, ymm1
		vpaddd ymm10, ymm10, ymm2
		vpaddd ymm11, ymm11, ymm3

		vpunpckldq ymm14, ymm8, ymm9
		vpunpckhdq ymm15, ymm8, ymm9
		vpunpckldq ymm0, ymm10, ymm11
		vpunpckhdq ymm1, ymm10, ymm11
		vpunpcklqdq ymm2, ymm14, ymm0
		vpunpckhqdq ymm3, ymm14, ymm0
		vpunpcklqdq ymm14, ymm15, ymm1
		vpunpckhqdq ymm15, ymm15, ymm1

		vpxor xmm0, xmm2, xmmword [r10 + 32]
		vmovdqu xmmword [r11 + 32], xmm0
		vextracti128 xmm1, ymm2, 1
		vpxor xmm1, xmm1, xmmword [r10 + 288]
		vmovdqu xmmword [r11 + 288], xmm1

		vpxor xmm0, xmm3, xmmword [r10 + 96]
		vmovdqu xmmword [r11 + 96], xmm0
		vextracti128 xmm1, ymm3, 1
		vpxor xmm1, xmm1, xmmword [r10 + 352]
		vmovdqu xmmword [r11 + 352], xmm1

		vpxor xmm0, xmm14, xmmword [r10 + 160]
		vmovdqu xmmword [r11 + 160], xmm0
		vextracti128 xmm1, ymm14, 1
		vpxor xmm1, xmm1, xmmword [r10 + 416]
		vmovdqu xmmword [r11 + 416], xmm1

		vpxor xmm0, xmm15, xmmword [r10 + 224]
		vmovdqu xmmword [r11 + 224], xmm0
		vextracti128 xmm1, ymm15, 1
		vpxor xmm1, xmm1, xmmword [r10 + 480]
		vmovdqu xmmword [r11 + 480], xmm1

		// Row 3: ymm12, ymm13, s14, s15 (+ ctr+[0..7], nonce[0..11]) -> offsets +48
		vmovd xmm0, edx
		vpbroadcastd ymm0, xmm0
		vpaddd ymm0, ymm0, ymmword [rel _cc_avx2_inc07]
		vpbroadcastd ymm1, dword [r9]
		vpbroadcastd ymm2, dword [r9 + 4]
		vpbroadcastd ymm3, dword [r9 + 8]
		if_abi win64_x64
			vmovdqu ymm4, ymmword [rsp + 80]
			vmovdqu ymm5, ymmword [rsp + 112]
		else
			vmovdqu ymm4, ymmword [rsp + 48]
			vmovdqu ymm5, ymmword [rsp + 80]
		end
		vpaddd ymm12, ymm12, ymm0
		vpaddd ymm13, ymm13, ymm1
		vpaddd ymm4, ymm4, ymm2
		vpaddd ymm5, ymm5, ymm3

		vpunpckldq ymm14, ymm12, ymm13
		vpunpckhdq ymm15, ymm12, ymm13
		vpunpckldq ymm0, ymm4, ymm5
		vpunpckhdq ymm1, ymm4, ymm5
		vpunpcklqdq ymm2, ymm14, ymm0
		vpunpckhqdq ymm3, ymm14, ymm0
		vpunpcklqdq ymm14, ymm15, ymm1
		vpunpckhqdq ymm15, ymm15, ymm1

		vpxor xmm0, xmm2, xmmword [r10 + 48]
		vmovdqu xmmword [r11 + 48], xmm0
		vextracti128 xmm1, ymm2, 1
		vpxor xmm1, xmm1, xmmword [r10 + 304]
		vmovdqu xmmword [r11 + 304], xmm1

		vpxor xmm0, xmm3, xmmword [r10 + 112]
		vmovdqu xmmword [r11 + 112], xmm0
		vextracti128 xmm1, ymm3, 1
		vpxor xmm1, xmm1, xmmword [r10 + 368]
		vmovdqu xmmword [r11 + 368], xmm1

		vpxor xmm0, xmm14, xmmword [r10 + 176]
		vmovdqu xmmword [r11 + 176], xmm0
		vextracti128 xmm1, ymm14, 1
		vpxor xmm1, xmm1, xmmword [r10 + 432]
		vmovdqu xmmword [r11 + 432], xmm1

		vpxor xmm0, xmm15, xmmword [r10 + 240]
		vmovdqu xmmword [r11 + 240], xmm0
		vextracti128 xmm1, ymm15, 1
		vpxor xmm1, xmm1, xmmword [r10 + 496]
		vmovdqu xmmword [r11 + 496], xmm1

		add r10, 512
		add r11, 512
		add edx, 8
		sub rcx, 512
		cmp rcx, 512
		jae .avx2_blk8_lp

		// Scrub all YMM registers and s14/s15 spill slots before restoring Win64 xmm6..xmm15
		vpxor ymm0, ymm0, ymm0
		if_abi win64_x64
			vmovdqu ymmword [rsp + 80], ymm0
			vmovdqu ymmword [rsp + 112], ymm0
		else
			vmovdqu ymmword [rsp + 48], ymm0
			vmovdqu ymmword [rsp + 80], ymm0
		end
		vpxor ymm1, ymm1, ymm1
		vpxor ymm2, ymm2, ymm2
		vpxor ymm3, ymm3, ymm3
		vpxor ymm4, ymm4, ymm4
		vpxor ymm5, ymm5, ymm5
		vpxor ymm6, ymm6, ymm6
		vpxor ymm7, ymm7, ymm7
		vpxor ymm8, ymm8, ymm8
		vpxor ymm9, ymm9, ymm9
		vpxor ymm10, ymm10, ymm10
		vpxor ymm11, ymm11, ymm11
		vpxor ymm12, ymm12, ymm12
		vpxor ymm13, ymm13, ymm13
		vpxor ymm14, ymm14, ymm14
		vpxor ymm15, ymm15, ymm15
		if_abi win64_x64
			vmovdqu xmm6, xmmword [rsp + 144]
			vmovdqu xmm7, xmmword [rsp + 160]
			vmovdqu xmm8, xmmword [rsp + 176]
			vmovdqu xmm9, xmmword [rsp + 192]
			vmovdqu xmm10, xmmword [rsp + 208]
			vmovdqu xmm11, xmmword [rsp + 224]
			vmovdqu xmm12, xmmword [rsp + 240]
			vmovdqu xmm13, xmmword [rsp + 256]
			vmovdqu xmm14, xmmword [rsp + 272]
			vmovdqu xmm15, xmmword [rsp + 288]
		end
		vzeroupper

		// Handle remaining 1..511 bytes via scalar stream_xor
		test rcx, rcx
		jz .avx2_scrub_ret
		if_abi win64_x64
			mov qword [rsp + 32 + StreamXorParams.key], r8
			mov qword [rsp + 32 + StreamXorParams.nonce], r9
			mov qword [rsp + 32 + StreamXorParams.src], r10
			mov qword [rsp + 32 + StreamXorParams.dst], r11
			mov qword [rsp + 32 + StreamXorParams.len], rcx
			mov dword [rsp + 32 + StreamXorParams.counter], edx
			mov dword [rsp + 32 + StreamXorParams.pad0], 0
			lea rcx, [rsp + 32]
		else
			mov qword [rsp + StreamXorParams.key], r8
			mov qword [rsp + StreamXorParams.nonce], r9
			mov qword [rsp + StreamXorParams.src], r10
			mov qword [rsp + StreamXorParams.dst], r11
			mov qword [rsp + StreamXorParams.len], rcx
			mov dword [rsp + StreamXorParams.counter], edx
			mov dword [rsp + StreamXorParams.pad0], 0
			mov rdi, rsp
		end
		call stream_xor

	.avx2_scrub_ret:
		xor eax, eax
		if_abi win64_x64
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			mov qword [rsp + 48], rax
			mov qword [rsp + 56], rax
			mov qword [rsp + 64], rax
			mov qword [rsp + 72], rax
			add rsp, 312
		else
			mov qword [rsp], rax
			mov qword [rsp + 8], rax
			mov qword [rsp + 16], rax
			mov qword [rsp + 24], rax
			mov qword [rsp + 32], rax
			mov qword [rsp + 40], rax
			add rsp, 120
		end
		ret

	end

elseif_arch aarch64
	// hydro: function stream_xor_asimd(params: *const StreamXorParams)
	contract stream_xor_asimd
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, v0..v7, v16..v27, flags
		stack_max 512
		stack_net 0
	end

	region text_asimd, align=16, requires=asimd, allow_simd

	align 16
	_cc_asimd_const:
		dword 0x61707865, 0x3320646e, 0x79622d32, 0x6b206574
		// +16: counter increment (0, 1, 2, 3)
		dword 0, 1, 2, 3
		assert $ - _cc_asimd_const == 32

		// stream_xor_asimd(params: *const StreamXorParams)
		// Processes 4 ChaCha20 blocks (256 bytes) per 20-round iteration in transposed
		// 4x32-bit NEON lanes across caller-saved v0..v7 and v16..v23 (never touches d8..d15).
		// Uses rev32.8h for ROTL16, shl/ushr/orr for ROTL12/8/7, and trn1/trn2/zip1/zip2
		// for 4x4 transpose. Tails < 256 bytes delegate to scalar `stream_xor`.
		align 4
	stream_xor_asimd:
		ldr x5, [x0, #StreamXorParams.len]
		cmp x5, #256
		b.lo stream_xor

		sub sp, sp, #64
		str x30, [sp, #48]

		ldp x1, x2, [x0, #StreamXorParams.key]
		ldp x3, x4, [x0, #StreamXorParams.src]
		ldr w6, [x0, #StreamXorParams.counter]

	.asimd_blk4_lp:
		// Load & broadcast 16 initial state words into v0..v7, v16..v23
		adr x9, _cc_asimd_const
		ldp w10, w11, [x9]
		ldp w12, w13, [x9, #8]
		dup v0.4s, w10
		dup v1.4s, w11
		dup v2.4s, w12
		dup v3.4s, w13

		ldp w10, w11, [x1]
		ldp w12, w13, [x1, #8]
		dup v4.4s, w10
		dup v5.4s, w11
		dup v6.4s, w12
		dup v7.4s, w13

		ldp w10, w11, [x1, #16]
		ldp w12, w13, [x1, #24]
		dup v16.4s, w10
		dup v17.4s, w11
		dup v18.4s, w12
		dup v19.4s, w13

		dup v20.4s, w6
		ldr q24, [x9, #16]
		add v20.4s, v20.4s, v24.4s

		ldp w10, w11, [x2]
		ldr w12, [x2, #8]
		dup v21.4s, w10
		dup v22.4s, w11
		dup v23.4s, w12

		mov w7, #10
	.asimd_rnd_lp:
		// ---- Column Round 0: QR(v0, v4, v16, v20) ----
		add v0.4s, v0.4s, v4.4s
		eor v20.16b, v20.16b, v0.16b
		rev32 v20.8h, v20.8h
		add v16.4s, v16.4s, v20.4s
		eor v4.16b, v4.16b, v16.16b
		shl v24.4s, v4.4s, #12
		ushr v25.4s, v4.4s, #20
		orr v4.16b, v24.16b, v25.16b
		add v0.4s, v0.4s, v4.4s
		eor v20.16b, v20.16b, v0.16b
		shl v24.4s, v20.4s, #8
		ushr v25.4s, v20.4s, #24
		orr v20.16b, v24.16b, v25.16b
		add v16.4s, v16.4s, v20.4s
		eor v4.16b, v4.16b, v16.16b
		shl v24.4s, v4.4s, #7
		ushr v25.4s, v4.4s, #25
		orr v4.16b, v24.16b, v25.16b

		// ---- Column Round 1: QR(v1, v5, v17, v21) ----
		add v1.4s, v1.4s, v5.4s
		eor v21.16b, v21.16b, v1.16b
		rev32 v21.8h, v21.8h
		add v17.4s, v17.4s, v21.4s
		eor v5.16b, v5.16b, v17.16b
		shl v24.4s, v5.4s, #12
		ushr v25.4s, v5.4s, #20
		orr v5.16b, v24.16b, v25.16b
		add v1.4s, v1.4s, v5.4s
		eor v21.16b, v21.16b, v1.16b
		shl v24.4s, v21.4s, #8
		ushr v25.4s, v21.4s, #24
		orr v21.16b, v24.16b, v25.16b
		add v17.4s, v17.4s, v21.4s
		eor v5.16b, v5.16b, v17.16b
		shl v24.4s, v5.4s, #7
		ushr v25.4s, v5.4s, #25
		orr v5.16b, v24.16b, v25.16b

		// ---- Column Round 2: QR(v2, v6, v18, v22) ----
		add v2.4s, v2.4s, v6.4s
		eor v22.16b, v22.16b, v2.16b
		rev32 v22.8h, v22.8h
		add v18.4s, v18.4s, v22.4s
		eor v6.16b, v6.16b, v18.16b
		shl v24.4s, v6.4s, #12
		ushr v25.4s, v6.4s, #20
		orr v6.16b, v24.16b, v25.16b
		add v2.4s, v2.4s, v6.4s
		eor v22.16b, v22.16b, v2.16b
		shl v24.4s, v22.4s, #8
		ushr v25.4s, v22.4s, #24
		orr v22.16b, v24.16b, v25.16b
		add v18.4s, v18.4s, v22.4s
		eor v6.16b, v6.16b, v18.16b
		shl v24.4s, v6.4s, #7
		ushr v25.4s, v6.4s, #25
		orr v6.16b, v24.16b, v25.16b

		// ---- Column Round 3: QR(v3, v7, v19, v23) ----
		add v3.4s, v3.4s, v7.4s
		eor v23.16b, v23.16b, v3.16b
		rev32 v23.8h, v23.8h
		add v19.4s, v19.4s, v23.4s
		eor v7.16b, v7.16b, v19.16b
		shl v24.4s, v7.4s, #12
		ushr v25.4s, v7.4s, #20
		orr v7.16b, v24.16b, v25.16b
		add v3.4s, v3.4s, v7.4s
		eor v23.16b, v23.16b, v3.16b
		shl v24.4s, v23.4s, #8
		ushr v25.4s, v23.4s, #24
		orr v23.16b, v24.16b, v25.16b
		add v19.4s, v19.4s, v23.4s
		eor v7.16b, v7.16b, v19.16b
		shl v24.4s, v7.4s, #7
		ushr v25.4s, v7.4s, #25
		orr v7.16b, v24.16b, v25.16b

		// ---- Diagonal Round 0: QR(v0, v5, v18, v23) ----
		add v0.4s, v0.4s, v5.4s
		eor v23.16b, v23.16b, v0.16b
		rev32 v23.8h, v23.8h
		add v18.4s, v18.4s, v23.4s
		eor v5.16b, v5.16b, v18.16b
		shl v24.4s, v5.4s, #12
		ushr v25.4s, v5.4s, #20
		orr v5.16b, v24.16b, v25.16b
		add v0.4s, v0.4s, v5.4s
		eor v23.16b, v23.16b, v0.16b
		shl v24.4s, v23.4s, #8
		ushr v25.4s, v23.4s, #24
		orr v23.16b, v24.16b, v25.16b
		add v18.4s, v18.4s, v23.4s
		eor v5.16b, v5.16b, v18.16b
		shl v24.4s, v5.4s, #7
		ushr v25.4s, v5.4s, #25
		orr v5.16b, v24.16b, v25.16b

		// ---- Diagonal Round 1: QR(v1, v6, v19, v20) ----
		add v1.4s, v1.4s, v6.4s
		eor v20.16b, v20.16b, v1.16b
		rev32 v20.8h, v20.8h
		add v19.4s, v19.4s, v20.4s
		eor v6.16b, v6.16b, v19.16b
		shl v24.4s, v6.4s, #12
		ushr v25.4s, v6.4s, #20
		orr v6.16b, v24.16b, v25.16b
		add v1.4s, v1.4s, v6.4s
		eor v20.16b, v20.16b, v1.16b
		shl v24.4s, v20.4s, #8
		ushr v25.4s, v20.4s, #24
		orr v20.16b, v24.16b, v25.16b
		add v19.4s, v19.4s, v20.4s
		eor v6.16b, v6.16b, v19.16b
		shl v24.4s, v6.4s, #7
		ushr v25.4s, v6.4s, #25
		orr v6.16b, v24.16b, v25.16b

		// ---- Diagonal Round 2: QR(v2, v7, v16, v21) ----
		add v2.4s, v2.4s, v7.4s
		eor v21.16b, v21.16b, v2.16b
		rev32 v21.8h, v21.8h
		add v16.4s, v16.4s, v21.4s
		eor v7.16b, v7.16b, v16.16b
		shl v24.4s, v7.4s, #12
		ushr v25.4s, v7.4s, #20
		orr v7.16b, v24.16b, v25.16b
		add v2.4s, v2.4s, v7.4s
		eor v21.16b, v21.16b, v2.16b
		shl v24.4s, v21.4s, #8
		ushr v25.4s, v21.4s, #24
		orr v21.16b, v24.16b, v25.16b
		add v16.4s, v16.4s, v21.4s
		eor v7.16b, v7.16b, v16.16b
		shl v24.4s, v7.4s, #7
		ushr v25.4s, v7.4s, #25
		orr v7.16b, v24.16b, v25.16b

		// ---- Diagonal Round 3: QR(v3, v4, v17, v22) ----
		add v3.4s, v3.4s, v4.4s
		eor v22.16b, v22.16b, v3.16b
		rev32 v22.8h, v22.8h
		add v17.4s, v17.4s, v22.4s
		eor v4.16b, v4.16b, v17.16b
		shl v24.4s, v4.4s, #12
		ushr v25.4s, v4.4s, #20
		orr v4.16b, v24.16b, v25.16b
		add v3.4s, v3.4s, v4.4s
		eor v22.16b, v22.16b, v3.16b
		shl v24.4s, v22.4s, #8
		ushr v25.4s, v22.4s, #24
		orr v22.16b, v24.16b, v25.16b
		add v17.4s, v17.4s, v22.4s
		eor v4.16b, v4.16b, v17.16b
		shl v24.4s, v4.4s, #7
		ushr v25.4s, v4.4s, #25
		orr v4.16b, v24.16b, v25.16b

		subs w7, w7, #1
		b.ne .asimd_rnd_lp

		// ---- Add initial state, 4x4 transpose each row group, XOR with src -> dst ----
		// Row 0: v0..v3 (+ const) -> offsets 0, 64, 128, 192
		adr x9, _cc_asimd_const
		ldp w10, w11, [x9]
		ldp w12, w13, [x9, #8]
		dup v24.4s, w10
		dup v25.4s, w11
		dup v26.4s, w12
		dup v27.4s, w13
		add v0.4s, v0.4s, v24.4s
		add v1.4s, v1.4s, v25.4s
		add v2.4s, v2.4s, v26.4s
		add v3.4s, v3.4s, v27.4s

		trn1 v24.4s, v0.4s, v1.4s
		trn2 v25.4s, v0.4s, v1.4s
		trn1 v26.4s, v2.4s, v3.4s
		trn2 v27.4s, v2.4s, v3.4s
		zip1 v0.2d, v24.2d, v26.2d
		zip1 v1.2d, v25.2d, v27.2d
		zip2 v2.2d, v24.2d, v26.2d
		zip2 v3.2d, v25.2d, v27.2d

		ldr q24, [x3]
		ldr q25, [x3, #64]
		ldr q26, [x3, #128]
		ldr q27, [x3, #192]
		eor v0.16b, v0.16b, v24.16b
		eor v1.16b, v1.16b, v25.16b
		eor v2.16b, v2.16b, v26.16b
		eor v3.16b, v3.16b, v27.16b
		str q0, [x4]
		str q1, [x4, #64]
		str q2, [x4, #128]
		str q3, [x4, #192]

		// Row 1: v4..v7 (+ key[0..15]) -> offsets 16, 80, 144, 208
		ldp w10, w11, [x1]
		ldp w12, w13, [x1, #8]
		dup v24.4s, w10
		dup v25.4s, w11
		dup v26.4s, w12
		dup v27.4s, w13
		add v4.4s, v4.4s, v24.4s
		add v5.4s, v5.4s, v25.4s
		add v6.4s, v6.4s, v26.4s
		add v7.4s, v7.4s, v27.4s

		trn1 v24.4s, v4.4s, v5.4s
		trn2 v25.4s, v4.4s, v5.4s
		trn1 v26.4s, v6.4s, v7.4s
		trn2 v27.4s, v6.4s, v7.4s
		zip1 v4.2d, v24.2d, v26.2d
		zip1 v5.2d, v25.2d, v27.2d
		zip2 v6.2d, v24.2d, v26.2d
		zip2 v7.2d, v25.2d, v27.2d

		ldr q24, [x3, #16]
		ldr q25, [x3, #80]
		ldr q26, [x3, #144]
		ldr q27, [x3, #208]
		eor v4.16b, v4.16b, v24.16b
		eor v5.16b, v5.16b, v25.16b
		eor v6.16b, v6.16b, v26.16b
		eor v7.16b, v7.16b, v27.16b
		str q4, [x4, #16]
		str q5, [x4, #80]
		str q6, [x4, #144]
		str q7, [x4, #208]

		// Row 2: v16..v19 (+ key[16..31]) -> offsets 32, 96, 160, 224
		ldp w10, w11, [x1, #16]
		ldp w12, w13, [x1, #24]
		dup v24.4s, w10
		dup v25.4s, w11
		dup v26.4s, w12
		dup v27.4s, w13
		add v16.4s, v16.4s, v24.4s
		add v17.4s, v17.4s, v25.4s
		add v18.4s, v18.4s, v26.4s
		add v19.4s, v19.4s, v27.4s

		trn1 v24.4s, v16.4s, v17.4s
		trn2 v25.4s, v16.4s, v17.4s
		trn1 v26.4s, v18.4s, v19.4s
		trn2 v27.4s, v18.4s, v19.4s
		zip1 v16.2d, v24.2d, v26.2d
		zip1 v17.2d, v25.2d, v27.2d
		zip2 v18.2d, v24.2d, v26.2d
		zip2 v19.2d, v25.2d, v27.2d

		ldr q24, [x3, #32]
		ldr q25, [x3, #96]
		ldr q26, [x3, #160]
		ldr q27, [x3, #224]
		eor v16.16b, v16.16b, v24.16b
		eor v17.16b, v17.16b, v25.16b
		eor v18.16b, v18.16b, v26.16b
		eor v19.16b, v19.16b, v27.16b
		str q16, [x4, #32]
		str q17, [x4, #96]
		str q18, [x4, #160]
		str q19, [x4, #224]

		// Row 3: v20..v23 (+ ctr+[0..3], nonce[0..11]) -> offsets 48, 112, 176, 240
		dup v24.4s, w6
		ldr q25, [x9, #16]
		add v24.4s, v24.4s, v25.4s
		ldp w10, w11, [x2]
		ldr w12, [x2, #8]
		dup v25.4s, w10
		dup v26.4s, w11
		dup v27.4s, w12
		add v20.4s, v20.4s, v24.4s
		add v21.4s, v21.4s, v25.4s
		add v22.4s, v22.4s, v26.4s
		add v23.4s, v23.4s, v27.4s

		trn1 v24.4s, v20.4s, v21.4s
		trn2 v25.4s, v20.4s, v21.4s
		trn1 v26.4s, v22.4s, v23.4s
		trn2 v27.4s, v22.4s, v23.4s
		zip1 v20.2d, v24.2d, v26.2d
		zip1 v21.2d, v25.2d, v27.2d
		zip2 v22.2d, v24.2d, v26.2d
		zip2 v23.2d, v25.2d, v27.2d

		ldr q24, [x3, #48]
		ldr q25, [x3, #112]
		ldr q26, [x3, #176]
		ldr q27, [x3, #240]
		eor v20.16b, v20.16b, v24.16b
		eor v21.16b, v21.16b, v25.16b
		eor v22.16b, v22.16b, v26.16b
		eor v23.16b, v23.16b, v27.16b
		str q20, [x4, #48]
		str q21, [x4, #112]
		str q22, [x4, #176]
		str q23, [x4, #240]

		add x3, x3, #256
		add x4, x4, #256
		add w6, w6, #4
		sub x5, x5, #256
		cmp x5, #256
		b.hs .asimd_blk4_lp

		// Scrub all touched NEON registers
		eor v0.16b, v0.16b, v0.16b
		eor v1.16b, v1.16b, v1.16b
		eor v2.16b, v2.16b, v2.16b
		eor v3.16b, v3.16b, v3.16b
		eor v4.16b, v4.16b, v4.16b
		eor v5.16b, v5.16b, v5.16b
		eor v6.16b, v6.16b, v6.16b
		eor v7.16b, v7.16b, v7.16b
		eor v16.16b, v16.16b, v16.16b
		eor v17.16b, v17.16b, v17.16b
		eor v18.16b, v18.16b, v18.16b
		eor v19.16b, v19.16b, v19.16b
		eor v20.16b, v20.16b, v20.16b
		eor v21.16b, v21.16b, v21.16b
		eor v22.16b, v22.16b, v22.16b
		eor v23.16b, v23.16b, v23.16b
		eor v24.16b, v24.16b, v24.16b
		eor v25.16b, v25.16b, v25.16b
		eor v26.16b, v26.16b, v26.16b
		eor v27.16b, v27.16b, v27.16b

		// Handle remaining 1..255 bytes via scalar stream_xor
		cbz x5, .asimd_done
		stp x1, x2, [sp, #StreamXorParams.key]
		stp x3, x4, [sp, #StreamXorParams.src]
		str x5, [sp, #StreamXorParams.len]
		str w6, [sp, #StreamXorParams.counter]
		str wzr, [sp, #StreamXorParams.pad0]
		mov x0, sp
		bl stream_xor

		// Scrub StreamXorParams on stack
		stp xzr, xzr, [sp]
		stp xzr, xzr, [sp, #16]
		stp xzr, xzr, [sp, #32]

	.asimd_done:
		ldr x30, [sp, #48]
		add sp, sp, #64
		ret

	end
end

// ============================================================================
// Runtime SIMD Auto-Dispatch (opt-in region text_dispatch via std/simd/dispatch)
// ============================================================================

if_abi win64_x64
	contract _cb_stream_xor
		callback
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 768
			stack_net 0
		end

		// hydro: function stream_xor_auto(params: *const StreamXorParams)
		contract stream_xor_auto
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 832
			stack_net 0
		end
	elseif_arch x86_64
		contract _cb_stream_xor
			callback
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile_gp, ymm0..ymm15, flags
				stack_max 768
				stack_net 0
			end

			// hydro: function stream_xor_auto(params: *const StreamXorParams)
			contract stream_xor_auto
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile_gp, ymm0..ymm15, flags
				stack_max 832
				stack_net 0
			end
		elseif_arch aarch64
			contract _cb_stream_xor
				callback
					inputs    abi.arg0
					outputs   none
					clobbers  abi.volatile_gp, v0..v7, v16..v27, flags
					stack_max 768
					stack_net 0
				end

				// hydro: function stream_xor_auto(params: *const StreamXorParams)
				contract stream_xor_auto
					inputs    abi.arg0
					outputs   none
					clobbers  abi.volatile_gp, v0..v7, v16..v27, flags
					stack_max 832
					stack_net 0
				end
			end

			region text_dispatch, align=16

			align 8
			_stream_xor_dispatch_tbl:
				if_arch aarch64
					qword stream_xor_asimd
				else
					qword stream_xor
				end
				if_arch x86_64
					qword stream_xor_avx2
				else
					qword 0
				end
				qword 0
				qword 0

				align 4
			stream_xor_auto:
				do
					let a0 @ abi.arg0, r0 @ abi.ret0
					let params @ abi.s0, fn_ptr @ abi.t0
					frame save abi.lr, abi.s0, align 16
						params := a0
						addr @a0, _stream_xor_dispatch_tbl
						invoke disp.select_host
						fn_ptr := r0
						a0 := params
						invoke_ind @fn_ptr // advise:contract _cb_stream_xor
					end
					ret
				end

			end
