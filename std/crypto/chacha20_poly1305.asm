// std/crypto/chacha20_poly1305.asm — Layer 1: Dual-Arch RFC 8439 ChaCha20-Poly1305 AEAD
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. 100% pure portable `do ... end` (zero native arms).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

module_version 1, 0, 0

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

contract chacha20_qround
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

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

contract poly1305_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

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
