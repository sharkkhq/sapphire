// std/crypto/streebog.asm — Layer 1: Portable GOST R 34.11-2012 (RFC 6986) Streebog-256 & Streebog-512
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`), --no-simd, pin-safe.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Structs
// ============================================================================

BLOCK_SIZE      = 64
DIGEST_256_SIZE = 32
DIGEST_512_SIZE = 64

struct StreebogState
	h:       u8[64]             // +0..63    512-bit hash state (little-endian)
	n_sum:   u8[64]             // +64..127  512-bit bit counter N (mod 2^512)
	sigma:   u8[64]             // +128..191 512-bit checksum Sigma (mod 2^512)
	buf:     u8[64]             // +192..255 partial 64-byte message block
	buf_len: u32                // +256..259 buffered bytes (0..63)
	out_len: u32                // +260..263 32 (Streebog-256) or 64 (Streebog-512)
end
assert StreebogState.SIZE == 264
assert StreebogState.h == 0
assert StreebogState.n_sum == 64
assert StreebogState.sigma == 128
assert StreebogState.buf == 192
assert StreebogState.buf_len == 256
assert StreebogState.out_len == 260

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _add512
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _add512_u64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _lps
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _g_n
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

contract _init_common
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_256(st: *StreebogState)
contract init_256
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init_512(st: *StreebogState)
contract init_512
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function update(st: *StreebogState, data: *const u8, len: usize)
contract update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function finish(st: *StreebogState, out: *u8)
contract finish
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function hash_256(data: *const u8, len: usize, out32: *u8)
contract hash_256
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// hydro: function hash_512(data: *const u8, len: usize, out64: *u8)
contract hash_512
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

align 16
_streebog_pi:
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

	align 16
_streebog_a:
	qword 0x8e20faa72ba0b470, 0x47107ddd9b505a38, 0xad08b0e0c3282d1c, 0xd8045870ef14980e
	qword 0x6c022c38f90a4c07, 0x3601161cf205268d, 0x1b8e0b0e798c13c8, 0x83478b07b2468764
	qword 0xa011d380818e8f40, 0x5086e740ce47c920, 0x2843fd2067adea10, 0x14aff010bdd87508
	qword 0x0ad97808d06cb404, 0x05e23c0468365a02, 0x8c711e02341b2d01, 0x46b60f011a83988e
	qword 0x90dab52a387ae76f, 0x486dd4151c3dfdb9, 0x24b86a840e90f0d2, 0x125c354207487869
	qword 0x092e94218d243cba, 0x8a174a9ec8121e5d, 0x4585254f64090fa0, 0xaccc9ca9328a8950
	qword 0x9d4df05d5f661451, 0xc0a878a0a1330aa6, 0x60543c50de970553, 0x302a1e286fc58ca7
	qword 0x18150f14b9ec46dd, 0x0c84890ad27623e0, 0x0642ca05693b9f70, 0x0321658cba93c138
	qword 0x86275df09ce8aaa8, 0x439da0784e745554, 0xafc0503c273aa42a, 0xd960281e9d1d5215
	qword 0xe230140fc0802984, 0x71180a8960409a42, 0xb60c05ca30204d21, 0x5b068c651810a89e
	qword 0x456c34887a3805b9, 0xac361a443d1c8cd2, 0x561b0d22900e4669, 0x2b838811480723ba
	qword 0x9bcf4486248d9f5d, 0xc3e9224312c8c1a0, 0xeffa11af0964ee50, 0xf97d86d98a327728
	qword 0xe4fa2054a80b329c, 0x727d102a548b194e, 0x39b008152acb8227, 0x9258048415eb419d
	qword 0x492c024284fbaec0, 0xaa16012142f35760, 0x550b8e9e21f7a530, 0xa48b474f9ef5dc18
	qword 0x70a6a56e2440598e, 0x3853dc371220a247, 0x1ca76e95091051ad, 0x0edd37c48a08a6d8
	qword 0x07e095624504536c, 0x8d70c431ac02a736, 0xc83862965601dd1b, 0x641c314b2b8ee083

	align 16
_streebog_c:
	// C[1]
	qword 0xdd806559f2a64507, 0x05767436cc744d23, 0xa2422a08a460d315, 0x4b7ce09192676901
	qword 0x714eb88d7585c4fc, 0x2f6a76432e45d016, 0xebcb2f81c0657c1f, 0xb1085bda1ecadae9
	// C[2]
	qword 0xe679047021b19bb7, 0x55dda21bd7cbcd56, 0x5cb561c2db0aa7ca, 0x9ab5176b12d69958
	qword 0x61d55e0f16b50131, 0xf3feea720a232b98, 0x4fe39d460f70b5d7, 0x6fa3b58aa99d2f1a
	// C[3]
	qword 0x991e96f50aba0ab2, 0xc2b6f443867adb31, 0xc1c93a376062db09, 0xd3e20fe490359eb1
	qword 0xf2ea7514b1297b7b, 0x06f15e5f529c1f8b, 0x0a39fc286a3d8435, 0xf574dcac2bce2fc7
	// C[4]
	qword 0x220cbebc84e3d12e, 0x3453eaa193e837f1, 0xd8b71333935203be, 0xa9d72c82ed03d675
	qword 0x9d721cad685e353f, 0x488e857e335c3c7d, 0xf948e1a05d71e4dd, 0xef1fdfb3e81566d2
	// C[5]
	qword 0x601758fd7c6cfe57, 0x7a56a27ea9ea63f5, 0xdfff00b723271a16, 0xbfcd1747253af5a3
	qword 0x359e35d7800fffbd, 0x7f151c1f1686104a, 0x9a3f410c6ca92363, 0x4bea6bacad474799
	// C[6]
	qword 0xfa68407a46647d6e, 0xbf71c57236904f35, 0x0af21f66c2bec6b6, 0xcffaa6b71c9ab7b4
	qword 0x187f9ab49af08ec6, 0x2d66c4f95142a46c, 0x6fa4c33b7a3039c0, 0xae4faeae1d3ad3d9
	// C[7]
	qword 0x8886564d3a14d493, 0x3517454ca23c4af3, 0x06476983284a0504, 0x0992abc52d822c37
	qword 0xd3473e33197a93c9, 0x399ec6c7e6bf87c9, 0x51ac86febf240954, 0xf4c70e16eeaac5ec
	// C[8]
	qword 0xa47f0dd4bf02e71e, 0x36acc2355951a8d9, 0x69d18d2bd1a5c42f, 0xf4892bcb929b0690
	qword 0x89b4443b4ddbc49a, 0x4eb7f8719c36de1e, 0x03e7aa020c6e4141, 0x9b1f5b424d93c9a7
	// C[9]
	qword 0x7261445183235adb, 0x0e38dc92cb1f2a60, 0x7b2b8a9aa6079c54, 0x800a440bdbb2ceb1
	qword 0x3cd955b7e00d0984, 0x3a7d3a1b25894224, 0x944c9ad8ec165fde, 0x378f5a541631229b
	// C[10]
	qword 0x74b4c7fb98459ced, 0x3698fad1153bb6c3, 0x7a1e6c303b7652f4, 0x9fe76702af69334b
	qword 0x1fffe18a1b336103, 0x8941e71cff8a78db, 0x382ae548b2e4f3f3, 0xabbedea680056f52
	// C[11]
	qword 0x6bcaa4cd81f32d1b, 0xdea2594ac06fd85d, 0xefbacd1d7d476e98, 0x8a1d71efea48b9ca
	qword 0x2001802114846679, 0xd8fa6bbbebab0761, 0x3002c6cd635afe94, 0x7bcd9ed0efc889fb
	// C[12]
	qword 0x48bc924af11bd720, 0xfaf417d5d9b21b99, 0xe71da4aa88e12852, 0x5d80ef9d1891cc86
	qword 0xf82012d430219f9b, 0xcda43c32bcdf1d77, 0xd21380b00449b17a, 0x378ee767f11631ba

	// _add512(arg0=u8[64]* dst, arg1=const u8[64]* src)
	// dst = (dst + src) mod 2^512 (little-endian)
	align 16
_add512:
	do
		let dst @ abi.arg0, src @ abi.arg1
		let idx @ abi.arg2, carry @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		carry = 0
		idx = 0
		while idx <u 64 do
			t0 = mem8[dst + idx]
			t1 = mem8[src + idx]
			t0 += t1
			t0 += carry
			mem8[dst + idx] = t0
			carry := t0
			carry >>= 8
			idx += 1
		end
		ret
	end

// _add512_u64(arg0=u8[64]* dst, arg1=u64 addend)
// dst = (dst + addend) mod 2^512 (little-endian)
align 16
_add512_u64:
	do
		let dst @ abi.arg0, carry @ abi.arg1
		let idx @ abi.arg2, t0 @ abi.t0

		idx = 0
		while idx <u 64 do
			if carry == 0 then
				ret
			end
			t0 = mem8[dst + idx]
			t0 += carry
			mem8[dst + idx] = t0
			carry := t0
			carry >>= 8
			idx += 1
		end
		ret
	end

// _lps(arg0=u8[64]* state)
// In-place L(P(S(state))) transformation per RFC 6986 Section 7.
align 16
_lps:
	do
		let st_in @ abi.arg0
		let st @ abi.s0, tmp_p @ abi.s1, tbl @ abi.s2, row @ abi.s3, col @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: u8[64]), align 16
			st := st_in
			addr_stack @tmp_p, frame.tmp

			// S + P: tmp[row*8 + col] = PI[st[col*8 + row]]
			addr.near @tbl, _streebog_pi
			row = 0
			while row <u 8 do
				col = 0
				while col <u 8 do
					t0 := col
					t0 <<= 3
					t0 += row
					a0 = mem8[st + t0]
					a1 = mem8[tbl + a0]

					t1 := row
					t1 <<= 3
					t1 += col
					mem8[tmp_p + t1] = a1
					col += 1
				end
				row += 1
			end

			// L: multiply each 64-bit word tmp[row] by GF(2) matrix A
			addr.near @tbl, _streebog_a
			row = 0
			while row <u 8 do
				a0 = mem64[tmp_p + row * 8]
				a1 = 0
				col = 0
				while col <u 64 do
					t0 := a0
					t0 >>= 63
					if t0 ~= 0 then
						t1 = mem64[tbl + col * 8]
						a1 ^= t1
					end
					a0 <<= 1
					col += 1
				end
				mem64[st + row * 8] = a1
				row += 1
			end
		end
		ret
	end

// _g_n(arg0=u8[64]* h, arg1=const u8[64]* m, arg2=const u8[64]* n_ptr_or_null)
// RFC 6986 Section 8: h = E(LPS(h ^ N), m) ^ h ^ m
align 16
_g_n:
	do
		let h_in @ abi.arg0, m_in @ abi.arg1, n_in @ abi.arg2
		let hp @ abi.s0, mp @ abi.s1, kp @ abi.s2, sp_b @ abi.s3, rnd @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kbuf: u8[64], sbuf: u8[64]), align 16
			hp := h_in
			mp := m_in
			addr_stack @kp, frame.kbuf
			addr_stack @sp_b, frame.sbuf

			// K = h ^ N (or K = h if n_in == 0), S = m
			a0 = 0
			while a0 <u 8 do
				t0 = mem64[hp + a0 * 8]
				if n_in ~= 0 then
					t1 = mem64[n_in + a0 * 8]
					t0 ^= t1
				end
				mem64[kp + a0 * 8] = t0
				t1 = mem64[mp + a0 * 8]
				mem64[sp_b + a0 * 8] = t1
				a0 += 1
			end

			// K = LPS(h ^ N)
			a0 := kp
			invoke _lps

			// 12 rounds of E(K, m)
			rnd = 0
			while rnd <u 12 do
				// S = LPS(S ^ K)
				a0 = 0
				while a0 <u 8 do
					t0 = mem64[sp_b + a0 * 8]
					t1 = mem64[kp + a0 * 8]
					t0 ^= t1
					mem64[sp_b + a0 * 8] = t0
					a0 += 1
				end
				a0 := sp_b
				invoke _lps

				// K = LPS(K ^ C[rnd])
				addr.near @a1, _streebog_c
				t0 := rnd
				t0 <<= 6
				a1 += t0
				a0 = 0
				while a0 <u 8 do
					t0 = mem64[kp + a0 * 8]
					t1 = mem64[a1 + a0 * 8]
					t0 ^= t1
					mem64[kp + a0 * 8] = t0
					a0 += 1
				end
				a0 := kp
				invoke _lps

				rnd += 1
			end

			// h = (S ^ K) ^ h ^ m
			a0 = 0
			while a0 <u 8 do
				t0 = mem64[sp_b + a0 * 8]
				t1 = mem64[kp + a0 * 8]
				t0 ^= t1
				t1 = mem64[hp + a0 * 8]
				t0 ^= t1
				t1 = mem64[mp + a0 * 8]
				t0 ^= t1
				mem64[hp + a0 * 8] = t0
				a0 += 1
			end
		end
		ret
	end

// _init_common(arg0=StreebogState*, arg1=iv_byte (0x01 or 0x00), arg2=out_len (32 or 64))
align 16
_init_common:
	do
		let st @ abi.arg0, iv_b @ abi.arg1, olen @ abi.arg2
		let idx @ abi.t0, z @ abi.t1

		if st == 0 then
			ret
		end
		idx = 0
		while idx <u 64 do
			mem8[st + idx] = iv_b
			idx += 1
		end
		z = 0
		idx = 64
		while idx <u 256 do
			mem64[st + idx] = z
			idx += 8
		end
		mem32[st + StreebogState.buf_len] = z
		mem32[st + StreebogState.out_len] = olen
		ret
	end

align 16
init_256:
	do
		let iv_b @ abi.arg1, olen @ abi.arg2
		frame save abi.lr, align 16
			iv_b = 1
			olen = DIGEST_256_SIZE
			invoke _init_common
		end
		ret
	end

align 16
init_512:
	do
		let iv_b @ abi.arg1, olen @ abi.arg2
		frame save abi.lr, align 16
			iv_b = 0
			olen = DIGEST_512_SIZE
			invoke _init_common
		end
		ret
	end

// update(arg0=StreebogState*, arg1=const u8* data, arg2=usize len)
align 16
update:
	do
		let st_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let st @ abi.s0, dp @ abi.s1, rem @ abi.s2, blen @ abi.s3, take @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if st_in == 0 then
			ret
		end
		if len_in == 0 then
			ret
		end
		if data_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st := st_in
			dp := data_in
			rem := len_in
			blen = mem32[st + StreebogState.buf_len]

			// Fill partial buffer first
			if blen ~= 0 then
				take = BLOCK_SIZE
				take -= blen
				if take >u rem then
					take := rem
				end
				a1 := st
				a1 += StreebogState.buf
				t0 = 0
				while t0 <u take do
					t1 = mem8[dp + t0]
					a0 := blen
					a0 += t0
					mem8[a1 + a0] = t1
					t0 += 1
				end
				blen += take
				dp += take
				rem -= take
				if blen == BLOCK_SIZE then
					a0 := st
					a1 := st
					a1 += StreebogState.buf
					a2 := st
					a2 += StreebogState.n_sum
					invoke _g_n

					a0 := st
					a0 += StreebogState.n_sum
					a1 = 512
					invoke _add512_u64

					a0 := st
					a0 += StreebogState.sigma
					a1 := st
					a1 += StreebogState.buf
					invoke _add512

					blen = 0
				end
			end

			// Process full 64-byte blocks directly from input
			while rem >=u BLOCK_SIZE do
				a0 := st
				a1 := dp
				a2 := st
				a2 += StreebogState.n_sum
				invoke _g_n

				a0 := st
				a0 += StreebogState.n_sum
				a1 = 512
				invoke _add512_u64

				a0 := st
				a0 += StreebogState.sigma
				a1 := dp
				invoke _add512

				dp += BLOCK_SIZE
				rem -= BLOCK_SIZE
			end

			// Buffer trailing bytes
			if rem ~= 0 then
				a1 := st
				a1 += StreebogState.buf
				t0 = 0
				while t0 <u rem do
					t1 = mem8[dp + t0]
					mem8[a1 + t0] = t1
					t0 += 1
				end
				blen := rem
			end

			mem32[st + StreebogState.buf_len] = blen
		end
		ret
	end

// finish(arg0=StreebogState*, arg1=u8* out)
align 16
finish:
	do
		let st_in @ abi.arg0, out_in @ abi.arg1
		let st @ abi.s0, op @ abi.s1, blen @ abi.s2, buf_p @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if st_in == 0 then
			ret
		end
		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st := st_in
			op := out_in
			blen = mem32[st + StreebogState.buf_len]
			buf_p := st
			buf_p += StreebogState.buf

			// Pad final block: buf[blen] = 0x01, buf[blen+1..63] = 0x00
			t0 = 1
			mem8[buf_p + blen] = t0
			t0 = blen
			t0 += 1
			t1 = 0
			while t0 <u BLOCK_SIZE do
				mem8[buf_p + t0] = t1
				t0 += 1
			end

			// h = g_N(h, buf)
			a0 := st
			a1 := buf_p
			a2 := st
			a2 += StreebogState.n_sum
			invoke _g_n

			// N = N + blen * 8
			a0 := st
			a0 += StreebogState.n_sum
			a1 := blen
			a1 <<= 3
			invoke _add512_u64

			// Sigma = Sigma + buf
			a0 := st
			a0 += StreebogState.sigma
			a1 := buf_p
			invoke _add512

			// h = g_0(h, N)
			a0 := st
			a1 := st
			a1 += StreebogState.n_sum
			a2 = 0
			invoke _g_n

			// h = g_0(h, Sigma)
			a0 := st
			a1 := st
			a1 += StreebogState.sigma
			a2 = 0
			invoke _g_n

			// Output: 64 bytes h[0..63] for Streebog-512, or upper 32 bytes h[32..63] for Streebog-256
			a0 = mem32[st + StreebogState.out_len]
			if a0 == DIGEST_256_SIZE then
				a1 := st
				a1 += 32
				t0 = 0
				while t0 <u DIGEST_256_SIZE do
					t1 = mem8[a1 + t0]
					mem8[op + t0] = t1
					t0 += 1
				end
			else
				t0 = 0
				while t0 <u DIGEST_512_SIZE do
					t1 = mem8[st + t0]
					mem8[op + t0] = t1
					t0 += 1
				end
			end
		end
		ret
	end

// hash_256(arg0=const u8* data, arg1=usize len, arg2=u8* out32)
align 16
hash_256:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, op @ abi.s2, st_p @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u8[StreebogState.SIZE]), align 16
			dp := data_in
			dlen := len_in
			op := out_in
			addr_stack @st_p, frame.st

			a0 := st_p
			invoke init_256

			a0 := st_p
			a1 := dp
			a2 := dlen
			invoke update

			a0 := st_p
			a1 := op
			invoke finish
		end
		ret
	end

// hash_512(arg0=const u8* data, arg1=usize len, arg2=u8* out64)
align 16
hash_512:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, op @ abi.s2, st_p @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u8[StreebogState.SIZE]), align 16
			dp := data_in
			dlen := len_in
			op := out_in
			addr_stack @st_p, frame.st

			a0 := st_p
			invoke init_512

			a0 := st_p
			a1 := dp
			a2 := dlen
			invoke update

			a0 := st_p
			a1 := op
			invoke finish
		end
		ret
	end

end
