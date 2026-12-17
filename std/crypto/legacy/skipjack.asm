// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/skipjack.asm — Layer 1: NSA Skipjack Block Cipher (80-bit key, 64-bit block, 32 rounds)
// Exact Rule A / Rule B Feistel network and official 256-byte F-table.
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

KEY_SIZE = 10
BLOCK_SIZE = 8
ROUNDS = 32

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function encrypt_block(key10: *const u8, in8: *const u8, out8: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function decrypt_block(key10: *const u8, in8: *const u8, out8: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16
_ftable:
	byte 0xa3, 0xd7, 0x09, 0x83, 0xf8, 0x48, 0xf6, 0xf4, 0xb3, 0x21, 0x15, 0x78, 0x99, 0xb1, 0xaf, 0xf9
	byte 0xe7, 0x2d, 0x4d, 0x8a, 0xce, 0x4c, 0xca, 0x2e, 0x52, 0x95, 0xd9, 0x1e, 0x4e, 0x38, 0x44, 0x28
	byte 0x0a, 0xdf, 0x02, 0xa0, 0x17, 0xf1, 0x60, 0x68, 0x12, 0xb7, 0x7a, 0xc3, 0xe9, 0xfa, 0x3d, 0x53
	byte 0x96, 0x84, 0x6b, 0xba, 0xf2, 0x63, 0x9a, 0x19, 0x7c, 0xae, 0xe5, 0xf5, 0xf7, 0x16, 0x6a, 0xa2
	byte 0x39, 0xb6, 0x7b, 0x0f, 0xc1, 0x93, 0x81, 0x1b, 0xee, 0xb4, 0x1a, 0xea, 0xd0, 0x91, 0x2f, 0xb8
	byte 0x55, 0xb9, 0xda, 0x85, 0x3f, 0x41, 0xbf, 0xe0, 0x5a, 0x58, 0x80, 0x5f, 0x66, 0x0b, 0xd8, 0x90
	byte 0x35, 0xd5, 0xc0, 0xa7, 0x33, 0x06, 0x65, 0x69, 0x45, 0x00, 0x94, 0x56, 0x6d, 0x98, 0x9b, 0x76
	byte 0x97, 0xfc, 0xb2, 0xc2, 0xb0, 0xfe, 0xdb, 0x20, 0xe1, 0xeb, 0xd6, 0xe4, 0xdd, 0x47, 0x4a, 0x1d
	byte 0x42, 0xed, 0x9e, 0x6e, 0x49, 0x3c, 0xcd, 0x43, 0x27, 0xd2, 0x07, 0xd4, 0xde, 0xc7, 0x67, 0x18
	byte 0x89, 0xcb, 0x30, 0x1f, 0x8d, 0xc6, 0x8f, 0xaa, 0xc8, 0x74, 0xdc, 0xc9, 0x5d, 0x5c, 0x31, 0xa4
	byte 0x70, 0x88, 0x61, 0x2c, 0x9f, 0x0d, 0x2b, 0x87, 0x50, 0x82, 0x54, 0x64, 0x26, 0x7d, 0x03, 0x40
	byte 0x34, 0x4b, 0x1c, 0x73, 0xd1, 0xc4, 0xfd, 0x3b, 0xcc, 0xfb, 0x7f, 0xab, 0xe6, 0x3e, 0x5b, 0xa5
	byte 0xad, 0x04, 0x23, 0x9c, 0x14, 0x51, 0x22, 0xf0, 0x29, 0x79, 0x71, 0x7e, 0xff, 0x8c, 0x0e, 0xe2
	byte 0x0c, 0xef, 0xbc, 0x72, 0x75, 0x6f, 0x37, 0xa1, 0xec, 0xd3, 0x8e, 0x62, 0x8b, 0x86, 0x10, 0xe8
	byte 0x08, 0x77, 0x11, 0xbe, 0x92, 0x4f, 0x24, 0xc5, 0x32, 0x36, 0x9d, 0xcf, 0xf3, 0xa6, 0xbb, 0xac
	byte 0x5e, 0x6c, 0xa9, 0x13, 0x57, 0x25, 0xb5, 0xe3, 0xbd, 0xa8, 0x3a, 0x01, 0x05, 0x59, 0x2a, 0x46
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

encrypt_block:
	do
		let in_key @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let wa @ abi.s0, wb @ abi.s1, wc @ abi.s2, wd @ abi.s3, ftbl @ abi.s4
		let g1 @ abi.arg1, g2 @ abi.arg2, kidx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16, locals(out_p: u64, key_p: u64, rnd: u64)
			mem64[stack + frame.key_p] = in_key
			mem64[stack + frame.out_p] = in_dst
			addr.near @ftbl, _ftable

			wa = mem8[in_src + 0]
			wa <<= 8
			t0 = mem8[in_src + 1]
			wa |= t0

			wb = mem8[in_src + 2]
			wb <<= 8
			t0 = mem8[in_src + 3]
			wb |= t0

			wc = mem8[in_src + 4]
			wc <<= 8
			t0 = mem8[in_src + 5]
			wc |= t0

			wd = mem8[in_src + 6]
			wd <<= 8
			t0 = mem8[in_src + 7]
			wd |= t0

			kidx = 0
			t0 = 1
			mem64[stack + frame.rnd] = t0
			while t0 <=u 32 do
				// G permutation on wa using 4 sequential key bytes
				g1 := wa
				g1 >>= 8
				g2 := wa
				g2 &= 0xff

				in_key = mem64[stack + frame.key_p]

				// Step 1: g3 = F[g2 ^ key[kidx]] ^ g1
				t1 = mem8[in_key + kidx]
				t1 ~= g2
				t1 = mem8[ftbl + t1]
				g1 ~= t1
				kidx += 1
				if kidx == 10 then
					kidx = 0
				end

				// Step 2: g4 = F[g3 ^ key[kidx]] ^ g2
				t1 = mem8[in_key + kidx]
				t1 ~= g1
				t1 = mem8[ftbl + t1]
				g2 ~= t1
				kidx += 1
				if kidx == 10 then
					kidx = 0
				end

				// Step 3: g5 = F[g4 ^ key[kidx]] ^ g3
				t1 = mem8[in_key + kidx]
				t1 ~= g2
				t1 = mem8[ftbl + t1]
				g1 ~= t1
				kidx += 1
				if kidx == 10 then
					kidx = 0
				end

				// Step 4: g6 = F[g5 ^ key[kidx]] ^ g4
				t1 = mem8[in_key + kidx]
				t1 ~= g1
				t1 = mem8[ftbl + t1]
				g2 ~= t1
				kidx += 1
				if kidx == 10 then
					kidx = 0
				end

				// g = (g5 << 8) | g6 in g1
				g1 <<= 8
				g1 |= g2

				t0 = mem64[stack + frame.rnd]
				// Rule A for rounds 1..8 and 17..24; Rule B for 9..16 and 25..32
				t1 = t0
				t1 -= 1
				t1 &= 8
				if t1 == 0 then
					// Rule A: (wa, wb, wc, wd) = (g ^ wd ^ rnd, g, wb, wc)
					t1 := g1
					t1 ~= wd
					t1 ~= t0
					wd := wc
					wc := wb
					wb := g1
					wa := t1
				else
					// Rule B: (wa, wb, wc, wd) = (wd, g, wa ^ wb ^ rnd, wc)
					t1 := wa
					t1 ~= wb
					t1 ~= t0
					wa := wd
					wd := wc
					wc := t1
					wb := g1
				end

				t0 += 1
				mem64[stack + frame.rnd] = t0
			end

			in_key = mem64[stack + frame.out_p]
			t0 := wa
			t0 >>= 8
			mem8[in_key + 0] = t0
			mem8[in_key + 1] = wa

			t0 := wb
			t0 >>= 8
			mem8[in_key + 2] = t0
			mem8[in_key + 3] = wb

			t0 := wc
			t0 >>= 8
			mem8[in_key + 4] = t0
			mem8[in_key + 5] = wc

			t0 := wd
			t0 >>= 8
			mem8[in_key + 6] = t0
			mem8[in_key + 7] = wd
		end
		ret
	end

decrypt_block:
	do
		let in_key @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let wa @ abi.s0, wb @ abi.s1, wc @ abi.s2, wd @ abi.s3, ftbl @ abi.s4
		let g5 @ abi.arg1, g6 @ abi.arg2, kidx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16, locals(out_p: u64, key_p: u64, rnd: u64)
			mem64[stack + frame.key_p] = in_key
			mem64[stack + frame.out_p] = in_dst
			addr.near @ftbl, _ftable

			wa = mem8[in_src + 0]
			wa <<= 8
			t0 = mem8[in_src + 1]
			wa |= t0

			wb = mem8[in_src + 2]
			wb <<= 8
			t0 = mem8[in_src + 3]
			wb |= t0

			wc = mem8[in_src + 4]
			wc <<= 8
			t0 = mem8[in_src + 5]
			wc |= t0

			wd = mem8[in_src + 6]
			wd <<= 8
			t0 = mem8[in_src + 7]
			wd |= t0

			// (32 * 4) % 10 = 8; decrement before each lookup
			kidx = 8
			t0 = 32
			mem64[stack + frame.rnd] = t0
			while t0 >u 0 do
				// G^-1 permutation on wb using 4 key bytes in reverse
				g5 := wb
				g5 >>= 8
				g6 := wb
				g6 &= 0xff

				in_key = mem64[stack + frame.key_p]

				// Step 1: g4 = F[g5 ^ key[--kidx]] ^ g6
				if kidx == 0 then
					kidx = 9
				else
					kidx -= 1
				end
				t1 = mem8[in_key + kidx]
				t1 ~= g5
				t1 = mem8[ftbl + t1]
				g6 ~= t1

				// Step 2: g3 = F[g4 ^ key[--kidx]] ^ g5
				if kidx == 0 then
					kidx = 9
				else
					kidx -= 1
				end
				t1 = mem8[in_key + kidx]
				t1 ~= g6
				t1 = mem8[ftbl + t1]
				g5 ~= t1

				// Step 3: g2 = F[g3 ^ key[--kidx]] ^ g4
				if kidx == 0 then
					kidx = 9
				else
					kidx -= 1
				end
				t1 = mem8[in_key + kidx]
				t1 ~= g5
				t1 = mem8[ftbl + t1]
				g6 ~= t1

				// Step 4: g1 = F[g2 ^ key[--kidx]] ^ g3
				if kidx == 0 then
					kidx = 9
				else
					kidx -= 1
				end
				t1 = mem8[in_key + kidx]
				t1 ~= g6
				t1 = mem8[ftbl + t1]
				g5 ~= t1

				// nw1 = (g1 << 8) | g2 in g5
				g5 <<= 8
				g5 |= g6

				t0 = mem64[stack + frame.rnd]
				t1 = t0
				t1 -= 1
				t1 &= 8
				if t1 == 0 then
					// Rule A^-1: (wa, wb, wc, wd) = (nw1, wc, wd, wa ^ wb ^ rnd)
					t1 := wa
					t1 ~= wb
					t1 ~= t0
					wa := g5
					wb := wc
					wc := wd
					wd := t1
				else
					// Rule B^-1: (wa, wb, wc, wd) = (nw1, nw1 ^ wc ^ rnd, wd, wa)
					t1 := g5
					t1 ~= wc
					t1 ~= t0
					wc := wd
					wd := wa
					wa := g5
					wb := t1
				end

				t0 -= 1
				mem64[stack + frame.rnd] = t0
			end

			in_key = mem64[stack + frame.out_p]
			t0 := wa
			t0 >>= 8
			mem8[in_key + 0] = t0
			mem8[in_key + 1] = wa

			t0 := wb
			t0 >>= 8
			mem8[in_key + 2] = t0
			mem8[in_key + 3] = wb

			t0 := wc
			t0 >>= 8
			mem8[in_key + 4] = t0
			mem8[in_key + 5] = wc

			t0 := wd
			t0 >>= 8
			mem8[in_key + 6] = t0
			mem8[in_key + 7] = wd
		end
		ret
	end
end
