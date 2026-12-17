// std/crypto/twofish.asm — Layer 1: Schneier Twofish Block Cipher (128/192/256-bit keys)
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: rodata, text

module_version 1, 0, 0

// ---- Constants ----
BLOCK_SIZE = 16
KEY_SIZE_128 = 16
KEY_SIZE_192 = 24
KEY_SIZE_256 = 32

// ---- Twofish Expanded Key Schedule (4264 bytes, C layout) ----
struct TwofishKey, layout=c
	k_words: u32 // +0     2 (128-bit), 3 (192-bit), or 4 (256-bit)
	pad0: u32 // +4     alignment padding
	rk: u32[40] // +8     40 round/whitening subkeys K0..K39
	sbox: u32[1024] // +168   4 x 256 MDS-premultiplied key-dependent S-boxes
end
assert TwofishKey.SIZE == 4264
assert TwofishKey.k_words == 0
assert TwofishKey.rk == 8
assert TwofishKey.sbox == 168

// ============================================================================
// Contracts
// ============================================================================

contract _gf_mul
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _mds_col
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _h_func
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function init(k: *TwofishKey, key: *const u8, key_len: usize): bool
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 368
	stack_net 0
end

// hydro: function encrypt_block(k: *const TwofishKey, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function decrypt_block(k: *const TwofishKey, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16

_tf_q0:
	byte 0xa9, 0x67, 0xb3, 0xe8, 0x04, 0xfd, 0xa3, 0x76, 0x9a, 0x92, 0x80, 0x78, 0xe4, 0xdd, 0xd1, 0x38
	byte 0x0d, 0xc6, 0x35, 0x98, 0x18, 0xf7, 0xec, 0x6c, 0x43, 0x75, 0x37, 0x26, 0xfa, 0x13, 0x94, 0x48
	byte 0xf2, 0xd0, 0x8b, 0x30, 0x84, 0x54, 0xdf, 0x23, 0x19, 0x5b, 0x3d, 0x59, 0xf3, 0xae, 0xa2, 0x82
	byte 0x63, 0x01, 0x83, 0x2e, 0xd9, 0x51, 0x9b, 0x7c, 0xa6, 0xeb, 0xa5, 0xbe, 0x16, 0x0c, 0xe3, 0x61
	byte 0xc0, 0x8c, 0x3a, 0xf5, 0x73, 0x2c, 0x25, 0x0b, 0xbb, 0x4e, 0x89, 0x6b, 0x53, 0x6a, 0xb4, 0xf1
	byte 0xe1, 0xe6, 0xbd, 0x45, 0xe2, 0xf4, 0xb6, 0x66, 0xcc, 0x95, 0x03, 0x56, 0xd4, 0x1c, 0x1e, 0xd7
	byte 0xfb, 0xc3, 0x8e, 0xb5, 0xe9, 0xcf, 0xbf, 0xba, 0xea, 0x77, 0x39, 0xaf, 0x33, 0xc9, 0x62, 0x71
	byte 0x81, 0x79, 0x09, 0xad, 0x24, 0xcd, 0xf9, 0xd8, 0xe5, 0xc5, 0xb9, 0x4d, 0x44, 0x08, 0x86, 0xe7
	byte 0xa1, 0x1d, 0xaa, 0xed, 0x06, 0x70, 0xb2, 0xd2, 0x41, 0x7b, 0xa0, 0x11, 0x31, 0xc2, 0x27, 0x90
	byte 0x20, 0xf6, 0x60, 0xff, 0x96, 0x5c, 0xb1, 0xab, 0x9e, 0x9c, 0x52, 0x1b, 0x5f, 0x93, 0x0a, 0xef
	byte 0x91, 0x85, 0x49, 0xee, 0x2d, 0x4f, 0x8f, 0x3b, 0x47, 0x87, 0x6d, 0x46, 0xd6, 0x3e, 0x69, 0x64
	byte 0x2a, 0xce, 0xcb, 0x2f, 0xfc, 0x97, 0x05, 0x7a, 0xac, 0x7f, 0xd5, 0x1a, 0x4b, 0x0e, 0xa7, 0x5a
	byte 0x28, 0x14, 0x3f, 0x29, 0x88, 0x3c, 0x4c, 0x02, 0xb8, 0xda, 0xb0, 0x17, 0x55, 0x1f, 0x8a, 0x7d
	byte 0x57, 0xc7, 0x8d, 0x74, 0xb7, 0xc4, 0x9f, 0x72, 0x7e, 0x15, 0x22, 0x12, 0x58, 0x07, 0x99, 0x34
	byte 0x6e, 0x50, 0xde, 0x68, 0x65, 0xbc, 0xdb, 0xf8, 0xc8, 0xa8, 0x2b, 0x40, 0xdc, 0xfe, 0x32, 0xa4
	byte 0xca, 0x10, 0x21, 0xf0, 0xd3, 0x5d, 0x0f, 0x00, 0x6f, 0x9d, 0x36, 0x42, 0x4a, 0x5e, 0xc1, 0xe0

_tf_q1:
	byte 0x75, 0xf3, 0xc6, 0xf4, 0xdb, 0x7b, 0xfb, 0xc8, 0x4a, 0xd3, 0xe6, 0x6b, 0x45, 0x7d, 0xe8, 0x4b
	byte 0xd6, 0x32, 0xd8, 0xfd, 0x37, 0x71, 0xf1, 0xe1, 0x30, 0x0f, 0xf8, 0x1b, 0x87, 0xfa, 0x06, 0x3f
	byte 0x5e, 0xba, 0xae, 0x5b, 0x8a, 0x00, 0xbc, 0x9d, 0x6d, 0xc1, 0xb1, 0x0e, 0x80, 0x5d, 0xd2, 0xd5
	byte 0xa0, 0x84, 0x07, 0x14, 0xb5, 0x90, 0x2c, 0xa3, 0xb2, 0x73, 0x4c, 0x54, 0x92, 0x74, 0x36, 0x51
	byte 0x38, 0xb0, 0xbd, 0x5a, 0xfc, 0x60, 0x62, 0x96, 0x6c, 0x42, 0xf7, 0x10, 0x7c, 0x28, 0x27, 0x8c
	byte 0x13, 0x95, 0x9c, 0xc7, 0x24, 0x46, 0x3b, 0x70, 0xca, 0xe3, 0x85, 0xcb, 0x11, 0xd0, 0x93, 0xb8
	byte 0xa6, 0x83, 0x20, 0xff, 0x9f, 0x77, 0xc3, 0xcc, 0x03, 0x6f, 0x08, 0xbf, 0x40, 0xe7, 0x2b, 0xe2
	byte 0x79, 0x0c, 0xaa, 0x82, 0x41, 0x3a, 0xea, 0xb9, 0xe4, 0x9a, 0xa4, 0x97, 0x7e, 0xda, 0x7a, 0x17
	byte 0x66, 0x94, 0xa1, 0x1d, 0x3d, 0xf0, 0xde, 0xb3, 0x0b, 0x72, 0xa7, 0x1c, 0xef, 0xd1, 0x53, 0x3e
	byte 0x8f, 0x33, 0x26, 0x5f, 0xec, 0x76, 0x2a, 0x49, 0x81, 0x88, 0xee, 0x21, 0xc4, 0x1a, 0xeb, 0xd9
	byte 0xc5, 0x39, 0x99, 0xcd, 0xad, 0x31, 0x8b, 0x01, 0x18, 0x23, 0xdd, 0x1f, 0x4e, 0x2d, 0xf9, 0x48
	byte 0x4f, 0xf2, 0x65, 0x8e, 0x78, 0x5c, 0x58, 0x19, 0x8d, 0xe5, 0x98, 0x57, 0x67, 0x7f, 0x05, 0x64
	byte 0xaf, 0x63, 0xb6, 0xfe, 0xf5, 0xb7, 0x3c, 0xa5, 0xce, 0xe9, 0x68, 0x44, 0xe0, 0x4d, 0x43, 0x69
	byte 0x29, 0x2e, 0xac, 0x15, 0x59, 0xa8, 0x0a, 0x9e, 0x6e, 0x47, 0xdf, 0x34, 0x35, 0x6a, 0xcf, 0xdc
	byte 0x22, 0xc9, 0xc0, 0x9b, 0x89, 0xd4, 0xed, 0xab, 0x12, 0xa2, 0x0d, 0x52, 0xbb, 0x02, 0x2f, 0xa9
	byte 0xd7, 0x61, 0x1e, 0xb4, 0x50, 0x04, 0xf6, 0xc2, 0x16, 0x25, 0x86, 0x56, 0x55, 0x09, 0xbe, 0x91

_tf_rs:
	byte 0x01, 0xa4, 0x55, 0x87, 0x5a, 0x58, 0xdb, 0x9e
	byte 0xa4, 0x56, 0x82, 0xf3, 0x1e, 0xc6, 0x68, 0xe5
	byte 0x02, 0xa1, 0xfc, 0xc1, 0x47, 0xae, 0x3d, 0x19
	byte 0xa4, 0x55, 0x87, 0x5a, 0x58, 0xdb, 0x9e, 0x03

_tf_mds:
	byte 0x01, 0xef, 0x5b, 0x5b
	byte 0x5b, 0xef, 0xef, 0x01
	byte 0xef, 0x5b, 0x01, 0xef
	byte 0xef, 0x01, 0xef, 0x5b

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Internal: _gf_mul(a: u8, b: u8, poly_low8: u8): u8
align 4
_gf_mul:
	do
		let a_in @ abi.arg0, b_in @ abi.arg1, poly @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, cnt @ abi.arg3
		let acc @ abi.t1
		// Use a_in, b_in directly; avoid clobbering a_in via rv on aapcs64
		acc = 0
		cnt = 8
		while cnt ~= 0 do
			t0 := b_in
			t0 &= 1
			if t0 ~= 0 then
				acc ^= a_in
			end
			t0 := a_in
			t0 &= 0x80
			a_in <<= 1
			a_in &= 0xff
			if t0 ~= 0 then
				a_in ^= poly
			end
			b_in >>= 1
			cnt -= 1
		end
		rv := acc
		ret
	end

// Internal: _mds_col(col: u64 (0..3), y: u8): u32
align 4
_mds_col:
	do
		let col_in @ abi.arg0, y_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let col_s @ abi.s0, y_s @ abi.s1, res_s @ abi.s2, row_s @ abi.s3, mds_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			col_s := col_in
			y_s := y_in
			addr.near @mds_p, _tf_mds
			res_s = 0
			row_s = 0
			while row_s <u 4 do
				t0 := row_s
				t0 <<= 2
				t0 += col_s
				a0 = mem8[mds_p + t0]
				a1 := y_s
				a2 = 0x69
				invoke _gf_mul
				// Shift byte into position (row_s * 8)
				t0 := row_s
				if t0 == 1 then
					rv <<= 8
				end
				if t0 == 2 then
					rv <<= 16
				end
				if t0 == 3 then
					rv <<= 24
				end
				res_s |= rv
				row_s += 1
			end
			rv := res_s
		end
		ret
	end

// Internal: _h_func(x: u32, L: *const u32, k_words: u64): u32
align 4
_h_func:
	do
		let x_in @ abi.arg0, l_in @ abi.arg1, k_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let l_s @ abi.s0, q0_p @ abi.s1, q1_p @ abi.s2, acc_s @ abi.s3, idx_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(yb: u8[4]), align 16
			l_s := l_in
			addr.near @q0_p, _tf_q0
			addr.near @q1_p, _tf_q1

			// Unpack x into yb[0..3]
			t0 := x_in
			t0 &= 0xff
			mem8[stack + frame.yb + 0] = t0
			t0 := x_in
			t0 >>= 8
			t0 &= 0xff
			mem8[stack + frame.yb + 1] = t0
			t0 := x_in
			t0 >>= 16
			t0 &= 0xff
			mem8[stack + frame.yb + 2] = t0
			t0 := x_in
			t0 >>= 24
			t0 &= 0xff
			mem8[stack + frame.yb + 3] = t0

			if k_in == 4 then
				t0 = mem8[stack + frame.yb + 0]
				t0 = mem8[q1_p + t0]
				t1 = mem8[l_s + 12]
				t0 ^= t1
				mem8[stack + frame.yb + 0] = t0

				t0 = mem8[stack + frame.yb + 1]
				t0 = mem8[q0_p + t0]
				t1 = mem8[l_s + 13]
				t0 ^= t1
				mem8[stack + frame.yb + 1] = t0

				t0 = mem8[stack + frame.yb + 2]
				t0 = mem8[q0_p + t0]
				t1 = mem8[l_s + 14]
				t0 ^= t1
				mem8[stack + frame.yb + 2] = t0

				t0 = mem8[stack + frame.yb + 3]
				t0 = mem8[q1_p + t0]
				t1 = mem8[l_s + 15]
				t0 ^= t1
				mem8[stack + frame.yb + 3] = t0
			end

			if k_in >=u 3 then
				t0 = mem8[stack + frame.yb + 0]
				t0 = mem8[q1_p + t0]
				t1 = mem8[l_s + 8]
				t0 ^= t1
				mem8[stack + frame.yb + 0] = t0

				t0 = mem8[stack + frame.yb + 1]
				t0 = mem8[q1_p + t0]
				t1 = mem8[l_s + 9]
				t0 ^= t1
				mem8[stack + frame.yb + 1] = t0

				t0 = mem8[stack + frame.yb + 2]
				t0 = mem8[q0_p + t0]
				t1 = mem8[l_s + 10]
				t0 ^= t1
				mem8[stack + frame.yb + 2] = t0

				t0 = mem8[stack + frame.yb + 3]
				t0 = mem8[q0_p + t0]
				t1 = mem8[l_s + 11]
				t0 ^= t1
				mem8[stack + frame.yb + 3] = t0
			end

			// Stage 2 & 1 & final q-box
			// y0 = q1[q0[q0[y0] ^ L1_0] ^ L0_0]
			t0 = mem8[stack + frame.yb + 0]
			t0 = mem8[q0_p + t0]
			t1 = mem8[l_s + 4]
			t0 ^= t1
			t0 = mem8[q0_p + t0]
			t1 = mem8[l_s + 0]
			t0 ^= t1
			t0 = mem8[q1_p + t0]
			mem8[stack + frame.yb + 0] = t0

			// y1 = q0[q0[q1[y1] ^ L1_1] ^ L0_1]
			t0 = mem8[stack + frame.yb + 1]
			t0 = mem8[q1_p + t0]
			t1 = mem8[l_s + 5]
			t0 ^= t1
			t0 = mem8[q0_p + t0]
			t1 = mem8[l_s + 1]
			t0 ^= t1
			t0 = mem8[q0_p + t0]
			mem8[stack + frame.yb + 1] = t0

			// y2 = q1[q1[q0[y2] ^ L1_2] ^ L0_2]
			t0 = mem8[stack + frame.yb + 2]
			t0 = mem8[q0_p + t0]
			t1 = mem8[l_s + 6]
			t0 ^= t1
			t0 = mem8[q1_p + t0]
			t1 = mem8[l_s + 2]
			t0 ^= t1
			t0 = mem8[q1_p + t0]
			mem8[stack + frame.yb + 2] = t0

			// y3 = q0[q1[q1[y3] ^ L1_3] ^ L0_3]
			t0 = mem8[stack + frame.yb + 3]
			t0 = mem8[q1_p + t0]
			t1 = mem8[l_s + 7]
			t0 ^= t1
			t0 = mem8[q1_p + t0]
			t1 = mem8[l_s + 3]
			t0 ^= t1
			t0 = mem8[q0_p + t0]
			mem8[stack + frame.yb + 3] = t0

			// MDS multiply
			acc_s = 0
			idx_s = 0
			while idx_s <u 4 do
				addr_stack @t0, frame.yb
				a1 = mem8[t0 + idx_s]
				a0 := idx_s
				invoke _mds_col
				acc_s ^= rv
				idx_s += 1
			end
			rv := acc_s
		end
		ret
	end

// Initialize Twofish key schedule (16, 24, or 32 bytes)
align 4
init:
	do
		let ks_in @ abi.arg0, key_in @ abi.arg1, klen_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ks @ abi.s0, key_s @ abi.s1, kw @ abi.s2, i_s @ abi.s3, j_s @ abi.s4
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(me: u32[4], mo: u32[4], s_vec: u32[4], q0_p: u64, q1_p: u64, row_v: u64, col_v: u64, acc_v: u64, a_v: u64), align 16
			ks := ks_in
			key_s := key_in
			kw := klen_in
			kw >>= 3
			mem32[ks + TwofishKey.k_words] = kw:32
			t0 = 0
			mem32[ks + 4] = t0:32

			// Split key into Me (even 32-bit words) and Mo (odd 32-bit words)
			i_s = 0
			while i_s <u kw do
				t0 := i_s
				t0 <<= 3
				t1 = mem32[key_s + t0]
				addr_stack @a0, frame.me
				a1 := i_s
				a1 <<= 2
				mem32[a0 + a1] = t1:32

				t0 += 4
				t1 = mem32[key_s + t0]
				addr_stack @a0, frame.mo
				mem32[a0 + a1] = t1:32
				i_s += 1
			end

			// Compute S vector via RS matrix (stored in reverse order: s_vec[k-1-i] = S_i)
			i_s = 0
			while i_s <u kw do
				t0 = 0
				mem64[stack + frame.row_v] = t0
				while t0 <u 4 do
					t1 = 0
					mem64[stack + frame.acc_v] = t1
					mem64[stack + frame.col_v] = t1
					j_s = 0
					while j_s <u 8 do
						// RS[row][col] * key[8*i + col] in GF(2^8, 0x14d)
						addr.near @a0, _tf_rs
						t0 = mem64[stack + frame.row_v]
						t0 <<= 3
						t0 += j_s
						a0 = mem8[a0 + t0]

						t1 := i_s
						t1 <<= 3
						t1 += j_s
						a1 = mem8[key_s + t1]

						a2 = 0x4d
						invoke _gf_mul

						t1 = mem64[stack + frame.acc_v]
						t1 ^= rv
						mem64[stack + frame.acc_v] = t1
						j_s += 1
					end

					// Store byte into s_vec[(kw - 1 - i_s)*4 + row]
					t0 := kw
					t0 -= 1
					t0 -= i_s
					t0 <<= 2
					t1 = mem64[stack + frame.row_v]
					t0 += t1
					addr_stack @a0, frame.s_vec
					t1 = mem64[stack + frame.acc_v]
					mem8[a0 + t0] = t1

					t0 = mem64[stack + frame.row_v]
					t0 += 1
					mem64[stack + frame.row_v] = t0
				end
				i_s += 1
			end

			// Generate 40 subkeys K0..K39
			i_s = 0
			while i_s <u 20 do
				// A = h(2*i * 0x01010101, Me, kw)
				a0 := i_s
				a0 <<= 1
				movi @t0, 0x01010101
				a0:32 *= t0:32
				addr_stack @a1, frame.me
				a2 := kw
				invoke _h_func
				mem64[stack + frame.a_v] = rv

				// B = rol32(h((2*i + 1) * 0x01010101, Mo, kw), 8)
				a0 := i_s
				a0 <<= 1
				a0 += 1
				movi @t0, 0x01010101
				a0:32 *= t0:32
				addr_stack @a1, frame.mo
				a2 := kw
				invoke _h_func
				t0:32 := rv:32
				t1:32 := rv:32
				t0:32 <<= 8
				t1:32 >>= 24
				t0:32 |= t1:32

				// K[2i] = (A + B) mod 2^32
				a0 = mem64[stack + frame.a_v]
				a1:32 := a0:32
				a1:32 += t0:32
				j_s := i_s
				j_s <<= 3
				j_s += TwofishKey.rk
				mem32[ks + j_s] = a1:32

				// K[2i+1] = rol32((A + 2*B) mod 2^32, 9)
				a1:32 := t0:32
				a1:32 <<= 1
				a1:32 += a0:32
				t1:32 := a1:32
				a1:32 <<= 9
				t1:32 >>= 23
				a1:32 |= t1:32
				j_s += 4
				mem32[ks + j_s] = a1:32

				i_s += 1
			end

			// Precompute 4 x 256 MDS-combined S-boxes
			addr.near @t0, _tf_q0
			mem64[stack + frame.q0_p] = t0
			addr.near @t0, _tf_q1
			mem64[stack + frame.q1_p] = t0

			i_s = 0
			while i_s <u 256 do
				// Column 0
				t0 := i_s
				addr_stack @a1, frame.s_vec
				if kw == 4 then
					a0 = mem64[stack + frame.q1_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 12]
					t0 ^= t1
				end
				if kw >=u 3 then
					a0 = mem64[stack + frame.q1_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 8]
					t0 ^= t1
				end
				a0 = mem64[stack + frame.q0_p]
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 4]
				t0 ^= t1
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 0]
				t0 ^= t1
				a0 = mem64[stack + frame.q1_p]
				a1 = mem8[a0 + t0]
				a0 = 0
				invoke _mds_col
				j_s := i_s
				j_s <<= 2
				j_s += TwofishKey.sbox
				mem32[ks + j_s] = rv:32

				// Column 1
				t0 := i_s
				addr_stack @a1, frame.s_vec
				if kw == 4 then
					a0 = mem64[stack + frame.q0_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 13]
					t0 ^= t1
				end
				if kw >=u 3 then
					a0 = mem64[stack + frame.q1_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 9]
					t0 ^= t1
				end
				a0 = mem64[stack + frame.q1_p]
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 5]
				t0 ^= t1
				a0 = mem64[stack + frame.q0_p]
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 1]
				t0 ^= t1
				a1 = mem8[a0 + t0]
				a0 = 1
				invoke _mds_col
				j_s := i_s
				j_s <<= 2
				j_s += TwofishKey.sbox + 1024
				mem32[ks + j_s] = rv:32

				// Column 2
				t0 := i_s
				addr_stack @a1, frame.s_vec
				if kw == 4 then
					a0 = mem64[stack + frame.q0_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 14]
					t0 ^= t1
				end
				if kw >=u 3 then
					a0 = mem64[stack + frame.q0_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 10]
					t0 ^= t1
				end
				a0 = mem64[stack + frame.q0_p]
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 6]
				t0 ^= t1
				a0 = mem64[stack + frame.q1_p]
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 2]
				t0 ^= t1
				a1 = mem8[a0 + t0]
				a0 = 2
				invoke _mds_col
				j_s := i_s
				j_s <<= 2
				j_s += TwofishKey.sbox + 2048
				mem32[ks + j_s] = rv:32

				// Column 3
				t0 := i_s
				addr_stack @a1, frame.s_vec
				if kw == 4 then
					a0 = mem64[stack + frame.q1_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 15]
					t0 ^= t1
				end
				if kw >=u 3 then
					a0 = mem64[stack + frame.q0_p]
					t0 = mem8[a0 + t0]
					t1 = mem8[a1 + 11]
					t0 ^= t1
				end
				a0 = mem64[stack + frame.q1_p]
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 7]
				t0 ^= t1
				t0 = mem8[a0 + t0]
				t1 = mem8[a1 + 3]
				t0 ^= t1
				a0 = mem64[stack + frame.q0_p]
				a1 = mem8[a0 + t0]
				a0 = 3
				invoke _mds_col
				j_s := i_s
				j_s <<= 2
				j_s += TwofishKey.sbox + 3072
				mem32[ks + j_s] = rv:32

				i_s += 1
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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let sb @ abi.s0, r_0 @ abi.s1, r_1 @ abi.s2, r_2 @ abi.s3, r_3 @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ks_s: u64, out_s: u64, rnd: u64, f0: u64), align 16
			mem64[stack + frame.ks_s] = ks_in
			mem64[stack + frame.out_s] = out_p
			sb := ks_in
			sb += TwofishKey.sbox

			// Load + input whitening (K0..K3)
			r_0 = mem32[in_p + 0]
			t0 = mem32[ks_in + TwofishKey.rk + 0]
			r_0:32 ^= t0:32
			r_1 = mem32[in_p + 4]
			t0 = mem32[ks_in + TwofishKey.rk + 4]
			r_1:32 ^= t0:32
			r_2 = mem32[in_p + 8]
			t0 = mem32[ks_in + TwofishKey.rk + 8]
			r_2:32 ^= t0:32
			r_3 = mem32[in_p + 12]
			t0 = mem32[ks_in + TwofishKey.rk + 12]
			r_3:32 ^= t0:32

			t0 = 0
			mem64[stack + frame.rnd] = t0
			while t0 <u 16 do
				// T0 = g(r_0) in a0
				t1 := r_0
				t1 &= 0xff
				t1 <<= 2
				a0 = mem32[sb + t1]

				t1 := r_0
				t1 >>= 8
				t1 &= 0xff
				t1 <<= 2
				t1 += 1024
				a1 = mem32[sb + t1]
				a0:32 ^= a1:32

				t1 := r_0
				t1 >>= 16
				t1 &= 0xff
				t1 <<= 2
				t1 += 2048
				a1 = mem32[sb + t1]
				a0:32 ^= a1:32

				t1 := r_0
				t1 >>= 24
				t1 &= 0xff
				t1 <<= 2
				t1 += 3072
				a1 = mem32[sb + t1]
				a0:32 ^= a1:32

				// T1 = g(rol32(r_1, 8)) in a1
				// rol32(r_1, 8) bytes are (b3, b0, b1, b2)
				t1 := r_1
				t1 >>= 24
				t1 &= 0xff
				t1 <<= 2
				a1 = mem32[sb + t1]

				t1 := r_1
				t1 &= 0xff
				t1 <<= 2
				t1 += 1024
				a2 = mem32[sb + t1]
				a1:32 ^= a2:32

				t1 := r_1
				t1 >>= 8
				t1 &= 0xff
				t1 <<= 2
				t1 += 2048
				a2 = mem32[sb + t1]
				a1:32 ^= a2:32

				t1 := r_1
				t1 >>= 16
				t1 &= 0xff
				t1 <<= 2
				t1 += 3072
				a2 = mem32[sb + t1]
				a1:32 ^= a2:32

				// F0 = T0 + T1 + K[2r+8], F1 = T0 + 2*T1 + K[2r+9]
				a2 = mem64[stack + frame.ks_s]
				t0 = mem64[stack + frame.rnd]
				t1 := t0
				t1 <<= 3
				t1 += TwofishKey.rk + 32
				a3 = mem32[a2 + t1]
				a3:32 += a0:32
				a3:32 += a1:32
				mem64[stack + frame.f0] = a3

				t1 += 4
				a3 = mem32[a2 + t1]
				a3:32 += a0:32
				a1:32 <<= 1
				a3:32 += a1:32

				// r_2 = ror32(r_2 ^ F0, 1)
				a0 = mem64[stack + frame.f0]
				r_2:32 ^= a0:32
				t1:32 := r_2:32
				r_2:32 >>= 1
				t1:32 <<= 31
				r_2:32 |= t1:32

				// r_3 = rol32(r_3, 1) ^ F1
				t1:32 := r_3:32
				r_3:32 <<= 1
				t1:32 >>= 31
				r_3:32 |= t1:32
				r_3:32 ^= a3:32

				// Swap (r_0, r_1) <-> (r_2, r_3)
				t1 := r_0
				r_0 := r_2
				r_2 := t1
				t1 := r_1
				r_1 := r_3
				r_3 := t1

				t0 = mem64[stack + frame.rnd]
				t0 += 1
				mem64[stack + frame.rnd] = t0
			end

			// Undo last swap + output whitening (K4..K7)
			a2 = mem64[stack + frame.ks_s]
			a3 = mem64[stack + frame.out_s]

			t0 = mem32[a2 + TwofishKey.rk + 16]
			r_2:32 ^= t0:32
			mem32[a3 + 0] = r_2:32

			t0 = mem32[a2 + TwofishKey.rk + 20]
			r_3:32 ^= t0:32
			mem32[a3 + 4] = r_3:32

			t0 = mem32[a2 + TwofishKey.rk + 24]
			r_0:32 ^= t0:32
			mem32[a3 + 8] = r_0:32

			t0 = mem32[a2 + TwofishKey.rk + 28]
			r_1:32 ^= t0:32
			mem32[a3 + 12] = r_1:32
		end
		ret
	end

// Decrypt single 16-byte block: decrypt_block(k, in16, out16)
align 4
decrypt_block:
	do
		let ks_in @ abi.arg0, in_p @ abi.arg1, out_p @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let sb @ abi.s0, r_0 @ abi.s1, r_1 @ abi.s2, r_2 @ abi.s3, r_3 @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ks_s: u64, out_s: u64, rnd: u64, f0: u64), align 16
			mem64[stack + frame.ks_s] = ks_in
			mem64[stack + frame.out_s] = out_p
			sb := ks_in
			sb += TwofishKey.sbox

			// Load + input whitening (K4..K7)
			r_0 = mem32[in_p + 0]
			t0 = mem32[ks_in + TwofishKey.rk + 16]
			r_0:32 ^= t0:32
			r_1 = mem32[in_p + 4]
			t0 = mem32[ks_in + TwofishKey.rk + 20]
			r_1:32 ^= t0:32
			r_2 = mem32[in_p + 8]
			t0 = mem32[ks_in + TwofishKey.rk + 24]
			r_2:32 ^= t0:32
			r_3 = mem32[in_p + 12]
			t0 = mem32[ks_in + TwofishKey.rk + 28]
			r_3:32 ^= t0:32

			t0 = 16
			mem64[stack + frame.rnd] = t0
			while t0 ~= 0 do
				t0 -= 1
				mem64[stack + frame.rnd] = t0

				// T0 = g(r_0) in a0
				t1 := r_0
				t1 &= 0xff
				t1 <<= 2
				a0 = mem32[sb + t1]

				t1 := r_0
				t1 >>= 8
				t1 &= 0xff
				t1 <<= 2
				t1 += 1024
				a1 = mem32[sb + t1]
				a0:32 ^= a1:32

				t1 := r_0
				t1 >>= 16
				t1 &= 0xff
				t1 <<= 2
				t1 += 2048
				a1 = mem32[sb + t1]
				a0:32 ^= a1:32

				t1 := r_0
				t1 >>= 24
				t1 &= 0xff
				t1 <<= 2
				t1 += 3072
				a1 = mem32[sb + t1]
				a0:32 ^= a1:32

				// T1 = g(rol32(r_1, 8)) in a1
				t1 := r_1
				t1 >>= 24
				t1 &= 0xff
				t1 <<= 2
				a1 = mem32[sb + t1]

				t1 := r_1
				t1 &= 0xff
				t1 <<= 2
				t1 += 1024
				a2 = mem32[sb + t1]
				a1:32 ^= a2:32

				t1 := r_1
				t1 >>= 8
				t1 &= 0xff
				t1 <<= 2
				t1 += 2048
				a2 = mem32[sb + t1]
				a1:32 ^= a2:32

				t1 := r_1
				t1 >>= 16
				t1 &= 0xff
				t1 <<= 2
				t1 += 3072
				a2 = mem32[sb + t1]
				a1:32 ^= a2:32

				// F0 = T0 + T1 + K[2r+8], F1 = T0 + 2*T1 + K[2r+9]
				a2 = mem64[stack + frame.ks_s]
				t0 = mem64[stack + frame.rnd]
				t1 := t0
				t1 <<= 3
				t1 += TwofishKey.rk + 32
				a3 = mem32[a2 + t1]
				a3:32 += a0:32
				a3:32 += a1:32
				mem64[stack + frame.f0] = a3

				t1 += 4
				a3 = mem32[a2 + t1]
				a3:32 += a0:32
				a1:32 <<= 1
				a3:32 += a1:32

				// r_2 = rol32(r_2, 1) ^ F0
				t1:32 := r_2:32
				r_2:32 <<= 1
				t1:32 >>= 31
				r_2:32 |= t1:32
				a0 = mem64[stack + frame.f0]
				r_2:32 ^= a0:32

				// r_3 = ror32(r_3 ^ F1, 1)
				r_3:32 ^= a3:32
				t1:32 := r_3:32
				r_3:32 >>= 1
				t1:32 <<= 31
				r_3:32 |= t1:32

				// Swap (r_0, r_1) <-> (r_2, r_3)
				t1 := r_0
				r_0 := r_2
				r_2 := t1
				t1 := r_1
				r_1 := r_3
				r_3 := t1

				t0 = mem64[stack + frame.rnd]
			end

			// Undo last swap + output whitening (K0..K3)
			a2 = mem64[stack + frame.ks_s]
			a3 = mem64[stack + frame.out_s]

			t0 = mem32[a2 + TwofishKey.rk + 0]
			r_2:32 ^= t0:32
			mem32[a3 + 0] = r_2:32

			t0 = mem32[a2 + TwofishKey.rk + 4]
			r_3:32 ^= t0:32
			mem32[a3 + 4] = r_3:32

			t0 = mem32[a2 + TwofishKey.rk + 8]
			r_0:32 ^= t0:32
			mem32[a3 + 8] = r_0:32

			t0 = mem32[a2 + TwofishKey.rk + 12]
			r_1:32 ^= t0:32
			mem32[a3 + 12] = r_1:32
		end
		ret
	end

end
