// std/crypto/kuznyechik.asm — Layer 1: GOST R 34.12-2015 / RFC 7801 Kuznyechik (256-bit key, 128-bit block)
// Constant-time: branchless _gf_mul, single-pass batched 16-way 32-u64 scan over _pi/_pi_inv,
// and zeroed stack locals on return.
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

KEY_SIZE   = 32
BLOCK_SIZE = 16

struct KuznyechikKey, layout=c
	rk: u8[160]                 // 10 round keys x 16 bytes
end
assert KuznyechikKey.SIZE == 160
assert KuznyechikKey.rk == 0

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *KuznyechikKey, key32: *const u8)
contract init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function encrypt_block(k: *const KuznyechikKey, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

// hydro: function decrypt_block(k: *const KuznyechikKey, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

contract _gf_mul
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _sbox16_ct
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _lin_l
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _lin_l_inv
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// ============================================================================
// Read-Only Tables (RFC 7801 S-box Pi, Pi^-1, and Linear Vector l)
// ============================================================================

region rodata, align=16
_pi:
	byte 0xfc, 0xee, 0xdd, 0x11, 0xcf, 0x6e, 0x31, 0x16, 0xfb, 0xc4, 0xfa, 0xda, 0x23, 0xc5, 0x04, 0x4d
	byte 0xe9, 0x77, 0xf0, 0xdb, 0x93, 0x2e, 0x99, 0xba, 0x17, 0x36, 0xf1, 0xbb, 0x14, 0xcd, 0x5f, 0xc1
	byte 0xf9, 0x18, 0x65, 0x5a, 0xe2, 0x5c, 0xef, 0x21, 0x81, 0x1c, 0x3c, 0x42, 0x8b, 0x01, 0x8e, 0x4f
	byte 0x05, 0x84, 0x02, 0xae, 0xe3, 0x6a, 0x8f, 0xa0, 0x06, 0x0b, 0xed, 0x98, 0x7f, 0xd4, 0xd3, 0x1f
	byte 0xeb, 0x34, 0x2c, 0x51, 0xea, 0xc8, 0x48, 0xab, 0xf2, 0x2a, 0x68, 0xa2, 0xfd, 0x3a, 0xce, 0xcc
	byte 0xb5, 0x70, 0x0e, 0x56, 0x08, 0x0c, 0x76, 0x12, 0xbf, 0x72, 0x13, 0x47, 0x9c, 0xb7, 0x5d, 0x87
	byte 0x15, 0xa1, 0x96, 0x29, 0x10, 0x7b, 0x9a, 0xc7, 0xf3, 0x91, 0x78, 0x6f, 0x9d, 0x9e, 0xb2, 0xb1
	byte 0x32, 0x75, 0x19, 0x3d, 0xff, 0x35, 0x8a, 0x7e, 0x6d, 0x54, 0xc6, 0x80, 0xc3, 0xbd, 0x0d, 0x57
	byte 0xdf, 0xf5, 0x24, 0xa9, 0x3e, 0xa8, 0x43, 0xc9, 0xd7, 0x79, 0xd6, 0xf6, 0x7c, 0x22, 0xb9, 0x03
	byte 0xe0, 0x0f, 0xec, 0xde, 0x7a, 0x94, 0xb0, 0xbc, 0xdc, 0xe8, 0x28, 0x50, 0x4e, 0x33, 0x0a, 0x4a
	byte 0xa7, 0x97, 0x60, 0x73, 0x1e, 0x00, 0x62, 0x44, 0x1a, 0xb8, 0x38, 0x82, 0x64, 0x9f, 0x26, 0x41
	byte 0xad, 0x45, 0x46, 0x92, 0x27, 0x5e, 0x55, 0x2f, 0x8c, 0xa3, 0xa5, 0x7d, 0x69, 0xd5, 0x95, 0x3b
	byte 0x07, 0x58, 0xb3, 0x40, 0x86, 0xac, 0x1d, 0xf7, 0x30, 0x37, 0x6b, 0xe4, 0x88, 0xd9, 0xe7, 0x89
	byte 0xe1, 0x1b, 0x83, 0x49, 0x4c, 0x3f, 0xf8, 0xfe, 0x8d, 0x53, 0xaa, 0x90, 0xca, 0xd8, 0x85, 0x61
	byte 0x20, 0x71, 0x67, 0xa4, 0x2d, 0x2b, 0x09, 0x5b, 0xcb, 0x9b, 0x25, 0xd0, 0xbe, 0xe5, 0x6c, 0x52
	byte 0x59, 0xa6, 0x74, 0xd2, 0xe6, 0xf4, 0xb4, 0xc0, 0xd1, 0x66, 0xaf, 0xc2, 0x39, 0x4b, 0x63, 0xb6

_pi_inv:
	byte 0xa5, 0x2d, 0x32, 0x8f, 0x0e, 0x30, 0x38, 0xc0, 0x54, 0xe6, 0x9e, 0x39, 0x55, 0x7e, 0x52, 0x91
	byte 0x64, 0x03, 0x57, 0x5a, 0x1c, 0x60, 0x07, 0x18, 0x21, 0x72, 0xa8, 0xd1, 0x29, 0xc6, 0xa4, 0x3f
	byte 0xe0, 0x27, 0x8d, 0x0c, 0x82, 0xea, 0xae, 0xb4, 0x9a, 0x63, 0x49, 0xe5, 0x42, 0xe4, 0x15, 0xb7
	byte 0xc8, 0x06, 0x70, 0x9d, 0x41, 0x75, 0x19, 0xc9, 0xaa, 0xfc, 0x4d, 0xbf, 0x2a, 0x73, 0x84, 0xd5
	byte 0xc3, 0xaf, 0x2b, 0x86, 0xa7, 0xb1, 0xb2, 0x5b, 0x46, 0xd3, 0x9f, 0xfd, 0xd4, 0x0f, 0x9c, 0x2f
	byte 0x9b, 0x43, 0xef, 0xd9, 0x79, 0xb6, 0x53, 0x7f, 0xc1, 0xf0, 0x23, 0xe7, 0x25, 0x5e, 0xb5, 0x1e
	byte 0xa2, 0xdf, 0xa6, 0xfe, 0xac, 0x22, 0xf9, 0xe2, 0x4a, 0xbc, 0x35, 0xca, 0xee, 0x78, 0x05, 0x6b
	byte 0x51, 0xe1, 0x59, 0xa3, 0xf2, 0x71, 0x56, 0x11, 0x6a, 0x89, 0x94, 0x65, 0x8c, 0xbb, 0x77, 0x3c
	byte 0x7b, 0x28, 0xab, 0xd2, 0x31, 0xde, 0xc4, 0x5f, 0xcc, 0xcf, 0x76, 0x2c, 0xb8, 0xd8, 0x2e, 0x36
	byte 0xdb, 0x69, 0xb3, 0x14, 0x95, 0xbe, 0x62, 0xa1, 0x3b, 0x16, 0x66, 0xe9, 0x5c, 0x6c, 0x6d, 0xad
	byte 0x37, 0x61, 0x4b, 0xb9, 0xe3, 0xba, 0xf1, 0xa0, 0x85, 0x83, 0xda, 0x47, 0xc5, 0xb0, 0x33, 0xfa
	byte 0x96, 0x6f, 0x6e, 0xc2, 0xf6, 0x50, 0xff, 0x5d, 0xa9, 0x8e, 0x17, 0x1b, 0x97, 0x7d, 0xec, 0x58
	byte 0xf7, 0x1f, 0xfb, 0x7c, 0x09, 0x0d, 0x7a, 0x67, 0x45, 0x87, 0xdc, 0xe8, 0x4f, 0x1d, 0x4e, 0x04
	byte 0xeb, 0xf8, 0xf3, 0x3e, 0x3d, 0xbd, 0x8a, 0x88, 0xdd, 0xcd, 0x0b, 0x13, 0x98, 0x02, 0x93, 0x80
	byte 0x90, 0xd0, 0x24, 0x34, 0xcb, 0xed, 0xf4, 0xce, 0x99, 0x10, 0x44, 0x40, 0x92, 0x3a, 0x01, 0x26
	byte 0x12, 0x1a, 0x48, 0x68, 0xf5, 0x81, 0x8b, 0xc7, 0xd6, 0x20, 0x0a, 0x08, 0x00, 0x4c, 0xd7, 0x74

_lvec:
	byte 148, 32, 133, 16, 194, 192, 1, 251, 1, 192, 194, 16, 133, 32, 148, 1
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// GF(2^8) multiply modulo x^8 + x^7 + x^6 + x + 1 (0x1C3) — branchless constant-time
_gf_mul:
	do
		let x @ abi.arg0, y @ abi.arg1, cnt @ abi.arg2, poly @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		x &= 0xff
		y &= 0xff
		poly = 0xc3
		t0 = 0
		cnt = 8
		while cnt ~= 0 do
			// t0 ^= x & (0 - (y & 1))
			t1 := y
			t1 &= 1
			t1 = -t1
			t1 &= x
			t0 ^= t1
			// x = ((x << 1) & 0xff) ^ (0xc3 & (0 - ((x >> 7) & 1)))
			t1 := x
			t1 >>= 7
			t1 &= 1
			t1 = -t1
			t1 &= poly
			x <<= 1
			x &= 0xff
			x ^= t1
			y >>= 1
			cnt -= 1
		end
		rv := t0
		ret
	end

// Single-pass batched 16-way 32-u64 constant-time S-box lookup:
// Applies tbl256[buf16[j]] for all j in 0..15, touching every cache line identically.
_sbox16_ct:
	do
		let in_buf @ abi.arg0, in_tbl @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, u0 @ abi.arg2, u1 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let buf @ abi.s0, tbl @ abi.s1, w @ abi.s2, wval @ abi.s3, j @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out16: u8[16]), align 16
			buf := in_buf
			tbl := in_tbl

			t0 = 0
			mem64[stack + frame.out16 + 0] = t0
			mem64[stack + frame.out16 + 8] = t0

			w = 0
			while w <u 32 do
				t0 := w
				t0 <<= 3
				wval = mem64[tbl + t0]
				j = 0
				while j <u 16 do
					u1 = mem8[buf + j]
					// eq_mask = -1 iff (u1 >> 3) == w else 0
					t0 := u1
					t0 >>= 3
					t0 ^= w
					t1 := t0
					t1 = -t1
					t0 |= t1
					t0 >>= 63
					t0 -= 1
					// Extract byte (u1 & 7) from wval via 3-bit CT barrel shift
					a0 := wval
					a1 := u1
					a1 >>= 2
					a1 &= 1
					a1 = -a1
					t1 := a0
					t1 >>= 32
					t1 ^= a0
					t1 &= a1
					a0 ^= t1

					a1 := u1
					a1 >>= 1
					a1 &= 1
					a1 = -a1
					t1 := a0
					t1 >>= 16
					t1 ^= a0
					t1 &= a1
					a0 ^= t1

					a1 := u1
					a1 &= 1
					a1 = -a1
					t1 := a0
					t1 >>= 8
					t1 ^= a0
					t1 &= a1
					a0 ^= t1

					a0 &= 0xff
					a0 &= t0
					addr_stack @u0, frame.out16
					t1 = mem8[u0 + j]
					t1 |= a0
					mem8[u0 + j] = t1
					j += 1
				end
				w += 1
			end

			addr_stack @u0, frame.out16
			j = 0
			while j <u 16 do
				t0 = mem8[u0 + j]
				mem8[buf + j] = t0
				j += 1
			end

			// Zero stack locals before return
			t0 = 0
			mem64[stack + frame.out16 + 0] = t0
			mem64[stack + frame.out16 + 8] = t0
		end
		ret
	end

// L(buf[0..15]) in-place: 16 applications of R
_lin_l:
	do
		let in_p @ abi.arg0
		let buf @ abi.s0, lvp @ abi.s1, round @ abi.s2, idx @ abi.s3, acc @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			buf = in_p
			addr.near @lvp, _lvec
			round = 0
			while round <u 16 do
				acc = 0
				idx = 0
				while idx <u 16 do
					a0 = mem8[buf + idx]
					a1 = mem8[lvp + idx]
					invoke _gf_mul
					acc ~= rv
					idx += 1
				end
				idx = 15
				while idx >u 0 do
					t0 = idx
					t0 -= 1
					t1 = mem8[buf + t0]
					mem8[buf + idx] = t1
					idx = t0
				end
				mem8[buf + 0] = acc
				round += 1
			end
		end
		ret
	end

// L^-1(buf[0..15]) in-place: 16 applications of R^-1
_lin_l_inv:
	do
		let in_p @ abi.arg0
		let buf @ abi.s0, lvp @ abi.s1, round @ abi.s2, idx @ abi.s3, acc @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			buf = in_p
			addr.near @lvp, _lvec
			round = 0
			while round <u 16 do
				acc = mem8[buf + 0]
				idx = 0
				while idx <u 15 do
					t0 = idx
					t0 += 1
					t1 = mem8[buf + t0]
					mem8[buf + idx] = t1
					idx = t0
				end
				mem8[buf + 15] = acc

				acc = 0
				idx = 0
				while idx <u 16 do
					a0 = mem8[buf + idx]
					a1 = mem8[lvp + idx]
					invoke _gf_mul
					acc ~= rv
					idx += 1
				end
				mem8[buf + 15] = acc
				round += 1
			end
		end
		ret
	end

init:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1
		let rk_p @ abi.s0, pi_p @ abi.s1, pair @ abi.s2, j @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, p1 @ abi.arg1, p2 @ abi.arg2, p3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(k1: u8[16], k2: u8[16], cbuf: u8[16], tmp: u8[16]), align 16
			rk_p = in_k
			addr.near @pi_p, _pi
			addr_stack @p2, frame.k1
			addr_stack @p3, frame.k2

			idx = 0
			while idx <u 16 do
				t0 = mem8[in_key + idx]
				mem8[rk_p + idx] = t0
				mem8[p2 + idx] = t0
				t1 = idx
				t1 += 16
				t0 = mem8[in_key + t1]
				mem8[rk_p + t1] = t0
				mem8[p3 + idx] = t0
				idx += 1
			end

			pair = 0
			while pair <u 4 do
				j = 1
				while j <=u 8 do
					addr_stack @p1, frame.cbuf
					idx = 0
					t0 = 0
					while idx <u 15 do
						mem8[p1 + idx] = t0
						idx += 1
					end
					t0 = pair
					t0 <<= 3
					t0 += j
					mem8[p1 + 15] = t0

					addr_stack @a0, frame.cbuf
					invoke _lin_l

					addr_stack @p1, frame.k1
					addr_stack @p2, frame.cbuf
					addr_stack @p3, frame.tmp
					idx = 0
					while idx <u 16 do
						t0 = mem8[p1 + idx]
						t1 = mem8[p2 + idx]
						t0 ~= t1
						mem8[p3 + idx] = t0
						idx += 1
					end

					addr_stack @a0, frame.tmp
					p1 := pi_p
					invoke _sbox16_ct

					addr_stack @a0, frame.tmp
					invoke _lin_l

					addr_stack @p1, frame.k1
					addr_stack @p2, frame.k2
					addr_stack @p3, frame.tmp
					idx = 0
					while idx <u 16 do
						t0 = mem8[p1 + idx]
						t1 = mem8[p2 + idx]
						mem8[p2 + idx] = t0
						t0 = mem8[p3 + idx]
						t0 ~= t1
						mem8[p1 + idx] = t0
						idx += 1
					end

					j += 1
				end

				j = pair
				j += 1
				j <<= 5
				addr_stack @p1, frame.k1
				addr_stack @p2, frame.k2
				idx = 0
				while idx <u 16 do
					t0 = mem8[p1 + idx]
					t1 = j
					t1 += idx
					mem8[rk_p + t1] = t0
					t0 = mem8[p2 + idx]
					t1 += 16
					mem8[rk_p + t1] = t0
					idx += 1
				end

				pair += 1
			end

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.k1 + 0] = t0
			mem64[stack + frame.k1 + 8] = t0
			mem64[stack + frame.k2 + 0] = t0
			mem64[stack + frame.k2 + 8] = t0
			mem64[stack + frame.cbuf + 0] = t0
			mem64[stack + frame.cbuf + 8] = t0
			mem64[stack + frame.tmp + 0] = t0
			mem64[stack + frame.tmp + 8] = t0
		end
		ret
	end

encrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let rk_p @ abi.s0, dst_p @ abi.s1, pi_p @ abi.s2, round @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, st_p @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(st: u8[16]), align 16
			rk_p = in_k
			dst_p = in_dst
			addr.near @pi_p, _pi
			addr_stack @st_p, frame.st

			idx = 0
			while idx <u 16 do
				t0 = mem8[in_src + idx]
				mem8[st_p + idx] = t0
				idx += 1
			end

			round = 0
			while round <u 9 do
				addr_stack @st_p, frame.st
				idx = 0
				while idx <u 16 do
					t1 = round
					t1 <<= 4
					t1 += idx
					t0 = mem8[st_p + idx]
					t1 = mem8[rk_p + t1]
					t0 ~= t1
					mem8[st_p + idx] = t0
					idx += 1
				end
				addr_stack @a0, frame.st
				a1 := pi_p
				invoke _sbox16_ct
				addr_stack @a0, frame.st
				invoke _lin_l
				round += 1
			end

			addr_stack @st_p, frame.st
			idx = 0
			while idx <u 16 do
				t1 = 144
				t1 += idx
				t0 = mem8[st_p + idx]
				t1 = mem8[rk_p + t1]
				t0 ~= t1
				mem8[dst_p + idx] = t0
				idx += 1
			end

			// Zero stack locals before return
			t0 = 0
			mem64[stack + frame.st + 0] = t0
			mem64[stack + frame.st + 8] = t0
		end
		ret
	end

decrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let rk_p @ abi.s0, dst_p @ abi.s1, pi_p @ abi.s2, round @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, st_p @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(st: u8[16]), align 16
			rk_p = in_k
			dst_p = in_dst
			addr.near @pi_p, _pi_inv
			addr_stack @st_p, frame.st

			idx = 0
			while idx <u 16 do
				t1 = 144
				t1 += idx
				t0 = mem8[in_src + idx]
				t1 = mem8[rk_p + t1]
				t0 ~= t1
				mem8[st_p + idx] = t0
				idx += 1
			end

			round = 9
			while round >u 0 do
				round -= 1
				addr_stack @a0, frame.st
				invoke _lin_l_inv

				addr_stack @a0, frame.st
				a1 := pi_p
				invoke _sbox16_ct

				addr_stack @st_p, frame.st
				idx = 0
				while idx <u 16 do
					t0 = mem8[st_p + idx]
					t1 = round
					t1 <<= 4
					t1 += idx
					t1 = mem8[rk_p + t1]
					t0 ~= t1
					mem8[st_p + idx] = t0
					idx += 1
				end
			end

			addr_stack @st_p, frame.st
			idx = 0
			while idx <u 16 do
				t0 = mem8[st_p + idx]
				mem8[dst_p + idx] = t0
				idx += 1
			end

			// Zero stack locals before return
			t0 = 0
			mem64[stack + frame.st + 0] = t0
			mem64[stack + frame.st + 8] = t0
		end
		ret
	end
end
