// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/rc2.asm — Layer 1: RFC 2268 RC2 Block Cipher (1..128-byte key, 1..1024 effective bits)
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

BLOCK_SIZE   = 8
MAX_KEY_SIZE = 128

struct Rc2Key, layout=c
	ek: u16[64]
end
assert Rc2Key.SIZE == 128
assert Rc2Key.ek == 0

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *Rc2Key, key: *const u8, key_len: usize, eff_bits: u32): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function encrypt_block(k: *const Rc2Key, in8: *const u8, out8: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function decrypt_block(k: *const Rc2Key, in8: *const u8, out8: *u8)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// ============================================================================
// Read-Only RFC 2268 PITABLE
// ============================================================================

region rodata, align=16
_pitable:
	byte 0xd9, 0x78, 0xf9, 0xc4, 0x19, 0xdd, 0xb5, 0xed, 0x28, 0xe9, 0xfd, 0x79, 0x4a, 0xa0, 0xd8, 0x9d
	byte 0xc6, 0x7e, 0x37, 0x83, 0x2b, 0x76, 0x53, 0x8e, 0x62, 0x4c, 0x64, 0x88, 0x44, 0x8b, 0xfb, 0xa2
	byte 0x17, 0x9a, 0x59, 0xf5, 0x87, 0xb3, 0x4f, 0x13, 0x61, 0x45, 0x6d, 0x8d, 0x09, 0x81, 0x7d, 0x32
	byte 0xbd, 0x8f, 0x40, 0xeb, 0x86, 0xb7, 0x7b, 0x0b, 0xf0, 0x95, 0x21, 0x22, 0x5c, 0x6b, 0x4e, 0x82
	byte 0x54, 0xd6, 0x65, 0x93, 0xce, 0x60, 0xb2, 0x1c, 0x73, 0x56, 0xc0, 0x14, 0xa7, 0x8c, 0xf1, 0xdc
	byte 0x12, 0x75, 0xca, 0x1f, 0x3b, 0xbe, 0xe4, 0xd1, 0x42, 0x3d, 0xd4, 0x30, 0xa3, 0x3c, 0xb6, 0x26
	byte 0x6f, 0xbf, 0x0e, 0xda, 0x46, 0x69, 0x07, 0x57, 0x27, 0xf2, 0x1d, 0x9b, 0xbc, 0x94, 0x43, 0x03
	byte 0xf8, 0x11, 0xc7, 0xf6, 0x90, 0xef, 0x3e, 0xe7, 0x06, 0xc3, 0xd5, 0x2f, 0xc8, 0x66, 0x1e, 0xd7
	byte 0x08, 0xe8, 0xea, 0xde, 0x80, 0x52, 0xee, 0xf7, 0x84, 0xaa, 0x72, 0xac, 0x35, 0x4d, 0x6a, 0x2a
	byte 0x96, 0x1a, 0xd2, 0x71, 0x5a, 0x15, 0x49, 0x74, 0x4b, 0x9f, 0xd0, 0x5e, 0x04, 0x18, 0xa4, 0xec
	byte 0xc2, 0xe0, 0x41, 0x6e, 0x0f, 0x51, 0xcb, 0xcc, 0x24, 0x91, 0xaf, 0x50, 0xa1, 0xf4, 0x70, 0x39
	byte 0x99, 0x7c, 0x3a, 0x85, 0x23, 0xb8, 0xb4, 0x7a, 0xfc, 0x02, 0x36, 0x5b, 0x25, 0x55, 0x97, 0x31
	byte 0x2d, 0x5d, 0xfa, 0x98, 0xe3, 0x8a, 0x92, 0xae, 0x05, 0xdf, 0x29, 0x10, 0x67, 0x6c, 0xba, 0xc9
	byte 0xd3, 0x00, 0xe6, 0xcf, 0xe1, 0x9e, 0xa8, 0x2c, 0x63, 0x16, 0x01, 0x3f, 0x58, 0xe2, 0x89, 0xa9
	byte 0x0d, 0x38, 0x34, 0x1b, 0xab, 0x33, 0xff, 0xb0, 0xbb, 0x48, 0x0c, 0x5f, 0xb9, 0xb1, 0xcd, 0x2e
	byte 0xc5, 0xf3, 0xdb, 0x47, 0xe5, 0xa5, 0x9c, 0x77, 0x0a, 0xa6, 0x20, 0x68, 0xfe, 0x7f, 0xc1, 0xad
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

init:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1, in_klen @ abi.arg2, in_ebits @ abi.arg3
		let kp @ abi.s0, lbuf @ abi.s1, pit @ abi.s2, t8 @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lb: u8[128]), align 16
			t0:32 := in_ebits:32
			if in_klen == 0 then
				rv = 0
			else
				if in_klen >u 128 then
					rv = 0
				else
					if t0 == 0 then
						rv = 0
					else
						if t0 >u 1024 then
							rv = 0
						else
							kp = in_k
							addr_stack @lbuf, frame.lb
							addr.near @pit, _pitable

							// Copy key[0..key_len-1] into L[0..key_len-1]
							idx = 0
							while idx <u in_klen do
								t1 = mem8[in_key + idx]
								mem8[lbuf + idx] = t1
								idx += 1
							end

							// Expand L[key_len..127]
							idx = in_klen
							while idx <u 128 do
								t1 = idx
								t1 -= 1
								t1 = mem8[lbuf + t1]
								rv = idx
								rv -= in_klen
								rv = mem8[lbuf + rv]
								t1 += rv
								t1 &= 0xff
								t1 = mem8[pit + t1]
								mem8[lbuf + idx] = t1
								idx += 1
							end

							// T8 = (eff_bits + 7) >> 3; shift = 8 * T8 - eff_bits; TM = 0xff >> shift
							t8 = t0
							t8 += 7
							t8 >>= 3

							t1 = t8
							t1 <<= 3
							t1 -= t0

							rv = 0xff
							while t1 ~= 0 do
								rv >>= 1
								t1 -= 1
							end

							// L[128 - T8] = PITABLE[L[128 - T8] & TM]
							idx = 128
							idx -= t8
							t1 = mem8[lbuf + idx]
							t1 &= rv
							t1 = mem8[pit + t1]
							mem8[lbuf + idx] = t1

							// Backward pass: for i = 127 - T8 down to 0
							while idx ~= 0 do
								idx -= 1
								t1 = idx
								t1 += 1
								t1 = mem8[lbuf + t1]
								rv = idx
								rv += t8
								rv = mem8[lbuf + rv]
								t1 ~= rv
								t1 = mem8[pit + t1]
								mem8[lbuf + idx] = t1
							end

							// Pack 64 little-endian u16 words into k.ek
							idx = 0
							while idx <u 64 do
								t0 = idx
								t0 <<= 1
								t1 = mem8[lbuf + t0]
								t0 += 1
								rv = mem8[lbuf + t0]
								rv <<= 8
								t1 |= rv
								mem16[kp + idx * 2] = t1
								idx += 1
							end
							rv = 1
						end
					end
				end
			end
		end
		ret
	end

encrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, rw0 @ abi.s1, rw1 @ abi.s2, rw2 @ abi.s3, rw3 @ abi.s4
		let jidx @ abi.arg1, rnd @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_p: u64), align 16
			kp = in_k
			mem64[stack + frame.dst_p] = in_dst

			// Load 4 little-endian u16 words
			rw0 = mem8[in_src + 0]
			t0 = mem8[in_src + 1]
			t0 <<= 8
			rw0 |= t0

			rw1 = mem8[in_src + 2]
			t0 = mem8[in_src + 3]
			t0 <<= 8
			rw1 |= t0

			rw2 = mem8[in_src + 4]
			t0 = mem8[in_src + 5]
			t0 <<= 8
			rw2 |= t0

			rw3 = mem8[in_src + 6]
			t0 = mem8[in_src + 7]
			t0 <<= 8
			rw3 |= t0

			jidx = 0
			rnd = 0
			while rnd <u 16 do
				// Mix R0 (rotl16 by 1)
				t0 = mem16[kp + jidx * 2]
				rw0 += t0
				t0 = rw3
				t0 &= rw2
				rw0 += t0
				t0 = rw3
				t0 ~= 0xffff
				t0 &= rw1
				rw0 += t0
				rw0 &= 0xffff
				t0 = rw0
				t1 = rw0
				t0 <<= 1
				t1 >>= 15
				t0 |= t1
				rw0 = t0
				rw0 &= 0xffff
				jidx += 1

				// Mix R1 (rotl16 by 2)
				t0 = mem16[kp + jidx * 2]
				rw1 += t0
				t0 = rw0
				t0 &= rw3
				rw1 += t0
				t0 = rw0
				t0 ~= 0xffff
				t0 &= rw2
				rw1 += t0
				rw1 &= 0xffff
				t0 = rw1
				t1 = rw1
				t0 <<= 2
				t1 >>= 14
				t0 |= t1
				rw1 = t0
				rw1 &= 0xffff
				jidx += 1

				// Mix R2 (rotl16 by 3)
				t0 = mem16[kp + jidx * 2]
				rw2 += t0
				t0 = rw1
				t0 &= rw0
				rw2 += t0
				t0 = rw1
				t0 ~= 0xffff
				t0 &= rw3
				rw2 += t0
				rw2 &= 0xffff
				t0 = rw2
				t1 = rw2
				t0 <<= 3
				t1 >>= 13
				t0 |= t1
				rw2 = t0
				rw2 &= 0xffff
				jidx += 1

				// Mix R3 (rotl16 by 5)
				t0 = mem16[kp + jidx * 2]
				rw3 += t0
				t0 = rw2
				t0 &= rw1
				rw3 += t0
				t0 = rw2
				t0 ~= 0xffff
				t0 &= rw0
				rw3 += t0
				rw3 &= 0xffff
				t0 = rw3
				t1 = rw3
				t0 <<= 5
				t1 >>= 11
				t0 |= t1
				rw3 = t0
				rw3 &= 0xffff
				jidx += 1

				// Mash after mix round 4 (5th round) and round 10 (11th round)
				if rnd == 4 then
					t0 = rw3
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw0 += t0
					rw0 &= 0xffff

					t0 = rw0
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw1 += t0
					rw1 &= 0xffff

					t0 = rw1
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw2 += t0
					rw2 &= 0xffff

					t0 = rw2
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw3 += t0
					rw3 &= 0xffff
				end

				if rnd == 10 then
					t0 = rw3
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw0 += t0
					rw0 &= 0xffff

					t0 = rw0
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw1 += t0
					rw1 &= 0xffff

					t0 = rw1
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw2 += t0
					rw2 &= 0xffff

					t0 = rw2
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw3 += t0
					rw3 &= 0xffff
				end

				rnd += 1
			end

			t1 = mem64[stack + frame.dst_p]
			mem8[t1 + 0] = rw0
			t0 = rw0
			t0 >>= 8
			mem8[t1 + 1] = t0

			mem8[t1 + 2] = rw1
			t0 = rw1
			t0 >>= 8
			mem8[t1 + 3] = t0

			mem8[t1 + 4] = rw2
			t0 = rw2
			t0 >>= 8
			mem8[t1 + 5] = t0

			mem8[t1 + 6] = rw3
			t0 = rw3
			t0 >>= 8
			mem8[t1 + 7] = t0
		end
		ret
	end

decrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, rw0 @ abi.s1, rw1 @ abi.s2, rw2 @ abi.s3, rw3 @ abi.s4
		let jidx @ abi.arg1, rnd @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_p: u64), align 16
			kp = in_k
			mem64[stack + frame.dst_p] = in_dst

			// Load 4 little-endian u16 words
			rw0 = mem8[in_src + 0]
			t0 = mem8[in_src + 1]
			t0 <<= 8
			rw0 |= t0

			rw1 = mem8[in_src + 2]
			t0 = mem8[in_src + 3]
			t0 <<= 8
			rw1 |= t0

			rw2 = mem8[in_src + 4]
			t0 = mem8[in_src + 5]
			t0 <<= 8
			rw2 |= t0

			rw3 = mem8[in_src + 6]
			t0 = mem8[in_src + 7]
			t0 <<= 8
			rw3 |= t0

			jidx = 63
			rnd = 0
			while rnd <u 16 do
				// R-Mix R3 (rotr16 by 5)
				t0 = rw3
				t1 = rw3
				t0 >>= 5
				t1 <<= 11
				t0 |= t1
				rw3 = t0
				rw3 &= 0xffff
				t0 = mem16[kp + jidx * 2]
				rw3 -= t0
				t0 = rw2
				t0 &= rw1
				rw3 -= t0
				t0 = rw2
				t0 ~= 0xffff
				t0 &= rw0
				rw3 -= t0
				rw3 &= 0xffff
				jidx -= 1

				// R-Mix R2 (rotr16 by 3)
				t0 = rw2
				t1 = rw2
				t0 >>= 3
				t1 <<= 13
				t0 |= t1
				rw2 = t0
				rw2 &= 0xffff
				t0 = mem16[kp + jidx * 2]
				rw2 -= t0
				t0 = rw1
				t0 &= rw0
				rw2 -= t0
				t0 = rw1
				t0 ~= 0xffff
				t0 &= rw3
				rw2 -= t0
				rw2 &= 0xffff
				jidx -= 1

				// R-Mix R1 (rotr16 by 2)
				t0 = rw1
				t1 = rw1
				t0 >>= 2
				t1 <<= 14
				t0 |= t1
				rw1 = t0
				rw1 &= 0xffff
				t0 = mem16[kp + jidx * 2]
				rw1 -= t0
				t0 = rw0
				t0 &= rw3
				rw1 -= t0
				t0 = rw0
				t0 ~= 0xffff
				t0 &= rw2
				rw1 -= t0
				rw1 &= 0xffff
				jidx -= 1

				// R-Mix R0 (rotr16 by 1)
				t0 = rw0
				t1 = rw0
				t0 >>= 1
				t1 <<= 15
				t0 |= t1
				rw0 = t0
				rw0 &= 0xffff
				t0 = mem16[kp + jidx * 2]
				rw0 -= t0
				t0 = rw3
				t0 &= rw2
				rw0 -= t0
				t0 = rw3
				t0 ~= 0xffff
				t0 &= rw1
				rw0 -= t0
				rw0 &= 0xffff
				if jidx ~= 0 then
					jidx -= 1
				end

				// R-Mash after reverse rounds 4 (5th) and 10 (11th)
				if rnd == 4 then
					t0 = rw2
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw3 -= t0
					rw3 &= 0xffff

					t0 = rw1
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw2 -= t0
					rw2 &= 0xffff

					t0 = rw0
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw1 -= t0
					rw1 &= 0xffff

					t0 = rw3
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw0 -= t0
					rw0 &= 0xffff
				end

				if rnd == 10 then
					t0 = rw2
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw3 -= t0
					rw3 &= 0xffff

					t0 = rw1
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw2 -= t0
					rw2 &= 0xffff

					t0 = rw0
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw1 -= t0
					rw1 &= 0xffff

					t0 = rw3
					t0 &= 63
					t0 = mem16[kp + t0 * 2]
					rw0 -= t0
					rw0 &= 0xffff
				end

				rnd += 1
			end

			t1 = mem64[stack + frame.dst_p]
			mem8[t1 + 0] = rw0
			t0 = rw0
			t0 >>= 8
			mem8[t1 + 1] = t0

			mem8[t1 + 2] = rw1
			t0 = rw1
			t0 >>= 8
			mem8[t1 + 3] = t0

			mem8[t1 + 4] = rw2
			t0 = rw2
			t0 >>= 8
			mem8[t1 + 5] = t0

			mem8[t1 + 6] = rw3
			t0 = rw3
			t0 >>= 8
			mem8[t1 + 7] = t0
		end
		ret
	end
end
