// std/crypto/camellia.asm — Layer 1: RFC 3713 Camellia Block Cipher (128/192/256-bit keys)
// Constant-time: zero secret-dependent branches, single-pass batched 8-way 32-u64 scan
// over _cam_s1 (identical cache-line touches), O(1) _rol128, and zeroed stack locals on return.
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: rodata, text

module_version 1, 0, 0

// ---- Constants ----
BLOCK_SIZE = 16
KEY_SIZE_128 = 16
KEY_SIZE_192 = 24
KEY_SIZE_256 = 32

// ---- Camellia Expanded Key Schedule (280 bytes, C layout) ----
struct CamelliaKey, layout=c
	rounds: u32 // +0    18 (128-bit) or 24 (192/256-bit)
	pad0: u32 // +4    alignment padding
	kw: u64[4] // +8    whitening keys kw1..kw4
	rk: u64[24] // +40   round keys k1..k18 (or k1..k24)
	ke: u64[6] // +232  FL/FLINV keys ke1..ke4 (or ke1..ke6)
end
assert CamelliaKey.SIZE == 280
assert CamelliaKey.rounds == 0
assert CamelliaKey.kw == 8
assert CamelliaKey.rk == 40
assert CamelliaKey.ke == 232

// ============================================================================
// Contracts
// ============================================================================

contract _load_be64
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _store_be64
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _rol128
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _cam_f
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _cam_fl
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _cam_flinv
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init(k: *CamelliaKey, key: *const u8, key_len: usize): bool
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function encrypt_block(k: *const CamelliaKey, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function decrypt_block(k: *const CamelliaKey, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

// ============================================================================
// Read-Only SBOX1 Table (RFC 3713 §2.4, 256 bytes)
// ============================================================================

region rodata, align=16

_cam_s1:
	byte 0x70, 0x82, 0x2c, 0xec, 0xb3, 0x27, 0xc0, 0xe5, 0xe4, 0x85, 0x57, 0x35, 0xea, 0x0c, 0xae, 0x41
	byte 0x23, 0xef, 0x6b, 0x93, 0x45, 0x19, 0xa5, 0x21, 0xed, 0x0e, 0x4f, 0x4e, 0x1d, 0x65, 0x92, 0xbd
	byte 0x86, 0xb8, 0xaf, 0x8f, 0x7c, 0xeb, 0x1f, 0xce, 0x3e, 0x30, 0xdc, 0x5f, 0x5e, 0xc5, 0x0b, 0x1a
	byte 0xa6, 0xe1, 0x39, 0xca, 0xd5, 0x47, 0x5d, 0x3d, 0xd9, 0x01, 0x5a, 0xd6, 0x51, 0x56, 0x6c, 0x4d
	byte 0x8b, 0x0d, 0x9a, 0x66, 0xfb, 0xcc, 0xb0, 0x2d, 0x74, 0x12, 0x2b, 0x20, 0xf0, 0xb1, 0x84, 0x99
	byte 0xdf, 0x4c, 0xcb, 0xc2, 0x34, 0x7e, 0x76, 0x05, 0x6d, 0xb7, 0xa9, 0x31, 0xd1, 0x17, 0x04, 0xd7
	byte 0x14, 0x58, 0x3a, 0x61, 0xde, 0x1b, 0x11, 0x1c, 0x32, 0x0f, 0x9c, 0x16, 0x53, 0x18, 0xf2, 0x22
	byte 0xfe, 0x44, 0xcf, 0xb2, 0xc3, 0xb5, 0x7a, 0x91, 0x24, 0x08, 0xe8, 0xa8, 0x60, 0xfc, 0x69, 0x50
	byte 0xaa, 0xd0, 0xa0, 0x7d, 0xa1, 0x89, 0x62, 0x97, 0x54, 0x5b, 0x1e, 0x95, 0xe0, 0xff, 0x64, 0xd2
	byte 0x10, 0xc4, 0x00, 0x48, 0xa3, 0xf7, 0x75, 0xdb, 0x8a, 0x03, 0xe6, 0xda, 0x09, 0x3f, 0xdd, 0x94
	byte 0x87, 0x5c, 0x83, 0x02, 0xcd, 0x4a, 0x90, 0x33, 0x73, 0x67, 0xf6, 0xf3, 0x9d, 0x7f, 0xbf, 0xe2
	byte 0x52, 0x9b, 0xd8, 0x26, 0xc8, 0x37, 0xc6, 0x3b, 0x81, 0x96, 0x6f, 0x4b, 0x13, 0xbe, 0x63, 0x2e
	byte 0xe9, 0x79, 0xa7, 0x8c, 0x9f, 0x6e, 0xbc, 0x8e, 0x29, 0xf5, 0xf9, 0xb6, 0x2f, 0xfd, 0xb4, 0x59
	byte 0x78, 0x98, 0x06, 0x6a, 0xe7, 0x46, 0x71, 0xba, 0xd4, 0x25, 0xab, 0x42, 0x88, 0xa2, 0x8d, 0xfa
	byte 0x72, 0x07, 0xb9, 0x55, 0xf8, 0xee, 0xac, 0x0a, 0x36, 0x49, 0x2a, 0x68, 0x3c, 0x38, 0xf1, 0xa4
	byte 0x40, 0x28, 0xd3, 0x7b, 0xbb, 0xc9, 0x43, 0xc1, 0x15, 0xe3, 0xad, 0xf4, 0x77, 0xc7, 0x80, 0x9e

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Internal: _load_be64(ptr: *const u8): u64
align 4
_load_be64:
	do
		let p @ abi.arg0
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, i @ abi.arg1
		t0 = 0
		i = 0
		while i <u 8 do
			t0 <<= 8
			t1 = mem8[p + i]
			t0 |= t1
			i += 1
		end
		rv := t0
		ret
	end

// Internal: _store_be64(ptr: *u8, val: u64)
align 4
_store_be64:
	do
		let p @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0, i @ abi.t1
		i = 8
		while i ~= 0 do
			i -= 1
			t0 := val
			t0 &= 0xff
			mem8[p + i] = t0
			val >>= 8
		end
		ret
	end

// Internal: _rol128(hi: u64, lo: u64, n: u64): (new_hi, new_lo)
// O(1) constant-time 128-bit left rotation via 6-step barrel rotator.
align 4
_rol128:
	do
		let hi @ abi.arg0, lo @ abi.arg1, n @ abi.arg2
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		n &= 127
		if n >=u 64 then
			t0 := hi
			hi := lo
			lo := t0
			n -= 64
		end
		t0 := n
		t0 &= 32
		if t0 ~= 0 then
			t0 := hi
			t0 <<= 32
			t1 := lo
			t1 >>= 32
			t0 |= t1
			t1 := lo
			t1 <<= 32
			hi >>= 32
			t1 |= hi
			hi := t0
			lo := t1
		end
		t0 := n
		t0 &= 16
		if t0 ~= 0 then
			t0 := hi
			t0 <<= 16
			t1 := lo
			t1 >>= 48
			t0 |= t1
			t1 := lo
			t1 <<= 16
			hi >>= 48
			t1 |= hi
			hi := t0
			lo := t1
		end
		t0 := n
		t0 &= 8
		if t0 ~= 0 then
			t0 := hi
			t0 <<= 8
			t1 := lo
			t1 >>= 56
			t0 |= t1
			t1 := lo
			t1 <<= 8
			hi >>= 56
			t1 |= hi
			hi := t0
			lo := t1
		end
		t0 := n
		t0 &= 4
		if t0 ~= 0 then
			t0 := hi
			t0 <<= 4
			t1 := lo
			t1 >>= 60
			t0 |= t1
			t1 := lo
			t1 <<= 4
			hi >>= 60
			t1 |= hi
			hi := t0
			lo := t1
		end
		t0 := n
		t0 &= 2
		if t0 ~= 0 then
			t0 := hi
			t0 <<= 2
			t1 := lo
			t1 >>= 62
			t0 |= t1
			t1 := lo
			t1 <<= 2
			hi >>= 62
			t1 |= hi
			hi := t0
			lo := t1
		end
		t0 := n
		t0 &= 1
		if t0 ~= 0 then
			t0 := hi
			t0 <<= 1
			t1 := lo
			t1 >>= 63
			t0 |= t1
			t1 := lo
			t1 <<= 1
			hi >>= 63
			t1 |= hi
			hi := t0
			lo := t1
		end
		t0 := hi
		t1 := lo
		rv0 := t0
		rv1 := t1
		ret
	end

// Internal: _cam_f(x: u64, k: u64): u64 (RFC 3713 §2.2)
// Constant-time: single-pass batched 8-way 32-u64 scan over _cam_s1.
align 4
_cam_f:
	do
		let x_in @ abi.arg0, k_in @ abi.arg1
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sb @ abi.s0, w @ abi.s1, wval @ abi.s2, j @ abi.s3, acc @ abi.s4
		let u0 @ abi.arg2, u1 @ abi.arg3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u8[8], tb: u8[8]), align 16
			addr.near @sb, _cam_s1
			x_in ^= k_in

			// Prepare 8 S1 input indices in frame.idx[0..7]
			t0 := x_in
			t0 >>= 56
			t0 &= 0xff
			mem8[stack + frame.idx + 0] = t0

			t0 := x_in
			t0 >>= 48
			t0 &= 0xff
			mem8[stack + frame.idx + 1] = t0

			t0 := x_in
			t0 >>= 40
			t0 &= 0xff
			mem8[stack + frame.idx + 2] = t0

			// idx[3] = rol8((x >> 32) & 0xff, 1)
			t0 := x_in
			t0 >>= 32
			t0 &= 0xff
			t1 := t0
			t0 <<= 1
			t1 >>= 7
			t0 |= t1
			t0 &= 0xff
			mem8[stack + frame.idx + 3] = t0

			t0 := x_in
			t0 >>= 24
			t0 &= 0xff
			mem8[stack + frame.idx + 4] = t0

			t0 := x_in
			t0 >>= 16
			t0 &= 0xff
			mem8[stack + frame.idx + 5] = t0

			// idx[6] = rol8((x >> 8) & 0xff, 1)
			t0 := x_in
			t0 >>= 8
			t0 &= 0xff
			t1 := t0
			t0 <<= 1
			t1 >>= 7
			t0 |= t1
			t0 &= 0xff
			mem8[stack + frame.idx + 6] = t0

			t0 := x_in
			t0 &= 0xff
			mem8[stack + frame.idx + 7] = t0

			// Single-pass batched 8-way 32-u64 constant-time scan over _cam_s1
			t0 = 0
			mem64[stack + frame.tb] = t0
			w = 0
			while w <u 32 do
				t0 := w
				t0 <<= 3
				wval = mem64[sb + t0]
				j = 0
				while j <u 8 do
					addr_stack @u0, frame.idx
					u1 = mem8[u0 + j]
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
					acc := wval
					k_in := u1
					k_in >>= 2
					k_in &= 1
					k_in = -k_in
					t1 := acc
					t1 >>= 32
					t1 ^= acc
					t1 &= k_in
					acc ^= t1

					k_in := u1
					k_in >>= 1
					k_in &= 1
					k_in = -k_in
					t1 := acc
					t1 >>= 16
					t1 ^= acc
					t1 &= k_in
					acc ^= t1

					k_in := u1
					k_in &= 1
					k_in = -k_in
					t1 := acc
					t1 >>= 8
					t1 ^= acc
					t1 &= k_in
					acc ^= t1

					acc &= 0xff
					acc &= t0
					addr_stack @u0, frame.tb
					t1 = mem8[u0 + j]
					t1 |= acc
					mem8[u0 + j] = t1
					j += 1
				end
				w += 1
			end

			// Apply post-S1 rotations for t2, t3, t5, t6
			// t2 = rol8(tb[1], 1)
			t0 = mem8[stack + frame.tb + 1]
			t1 := t0
			t0 <<= 1
			t1 >>= 7
			t0 |= t1
			t0 &= 0xff
			mem8[stack + frame.tb + 1] = t0

			// t3 = ror8(tb[2], 1)
			t0 = mem8[stack + frame.tb + 2]
			t1 := t0
			t0 >>= 1
			t1 <<= 7
			t0 |= t1
			t0 &= 0xff
			mem8[stack + frame.tb + 2] = t0

			// t5 = rol8(tb[4], 1)
			t0 = mem8[stack + frame.tb + 4]
			t1 := t0
			t0 <<= 1
			t1 >>= 7
			t0 |= t1
			t0 &= 0xff
			mem8[stack + frame.tb + 4] = t0

			// t6 = ror8(tb[5], 1)
			t0 = mem8[stack + frame.tb + 5]
			t1 := t0
			t0 >>= 1
			t1 <<= 7
			t0 |= t1
			t0 &= 0xff
			mem8[stack + frame.tb + 5] = t0

			// P-function: load t1..t8 and mix
			// Reuse b_lo = t1^t2^t3^t4? Better compute each y_i directly from tb[0..7]
			// y1 = t1 ^ t3 ^ t4 ^ t6 ^ t7 ^ t8
			u0 = mem8[stack + frame.tb + 0]
			t0 = mem8[stack + frame.tb + 2]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 3]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 5]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 6]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 7]
			u0 ^= t0
			acc := u0

			// y2 = t1 ^ t2 ^ t4 ^ t5 ^ t7 ^ t8
			u0 = mem8[stack + frame.tb + 0]
			t0 = mem8[stack + frame.tb + 1]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 3]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 4]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 6]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 7]
			u0 ^= t0
			acc <<= 8
			acc |= u0

			// y3 = t1 ^ t2 ^ t3 ^ t5 ^ t6 ^ t8
			u0 = mem8[stack + frame.tb + 0]
			t0 = mem8[stack + frame.tb + 1]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 2]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 4]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 5]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 7]
			u0 ^= t0
			acc <<= 8
			acc |= u0

			// y4 = t2 ^ t3 ^ t4 ^ t5 ^ t6 ^ t7
			u0 = mem8[stack + frame.tb + 1]
			t0 = mem8[stack + frame.tb + 2]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 3]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 4]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 5]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 6]
			u0 ^= t0
			acc <<= 8
			acc |= u0

			// y5 = t1 ^ t2 ^ t6 ^ t7 ^ t8
			u0 = mem8[stack + frame.tb + 0]
			t0 = mem8[stack + frame.tb + 1]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 5]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 6]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 7]
			u0 ^= t0
			acc <<= 8
			acc |= u0

			// y6 = t2 ^ t3 ^ t5 ^ t7 ^ t8
			u0 = mem8[stack + frame.tb + 1]
			t0 = mem8[stack + frame.tb + 2]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 4]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 6]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 7]
			u0 ^= t0
			acc <<= 8
			acc |= u0

			// y7 = t3 ^ t4 ^ t5 ^ t6 ^ t8
			u0 = mem8[stack + frame.tb + 2]
			t0 = mem8[stack + frame.tb + 3]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 4]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 5]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 7]
			u0 ^= t0
			acc <<= 8
			acc |= u0

			// y8 = t1 ^ t4 ^ t5 ^ t6 ^ t7
			u0 = mem8[stack + frame.tb + 0]
			t0 = mem8[stack + frame.tb + 3]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 4]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 5]
			u0 ^= t0
			t0 = mem8[stack + frame.tb + 6]
			u0 ^= t0
			acc <<= 8
			acc |= u0

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.idx] = t0
			mem64[stack + frame.tb] = t0
			rv := acc
		end
		ret
	end

// Internal: _cam_fl(x: u64, kl: u64): u64
align 4
_cam_fl:
	do
		let x @ abi.arg0, kl @ abi.arg1
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let xl @ abi.arg2, xr @ abi.arg3
		xl := x
		xl >>= 32
		xr:32 := x:32

		// xr ^= rol32(xl & (kl >> 32), 1)
		t0 := kl
		t0 >>= 32
		t0:32 &= xl:32
		t1:32 := t0:32
		t0:32 <<= 1
		t1:32 >>= 31
		t0:32 |= t1:32
		xr:32 ^= t0:32

		// xl ^= (xr | (kl & 0xffffffff))
		t0:32 := kl:32
		t0:32 |= xr:32
		xl:32 ^= t0:32

		xl <<= 32
		xl |= xr
		rv := xl
		ret
	end

// Internal: _cam_flinv(y: u64, kr: u64): u64
align 4
_cam_flinv:
	do
		let y @ abi.arg0, kr @ abi.arg1
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let yl @ abi.arg2, yr @ abi.arg3
		yl := y
		yl >>= 32
		yr:32 := y:32

		// yl ^= (yr | (kr & 0xffffffff))
		t0:32 := kr:32
		t0:32 |= yr:32
		yl:32 ^= t0:32

		// yr ^= rol32(yl & (kr >> 32), 1)
		t0 := kr
		t0 >>= 32
		t0:32 &= yl:32
		t1:32 := t0:32
		t0:32 <<= 1
		t1:32 >>= 31
		t0:32 |= t1:32
		yr:32 ^= t0:32

		yl <<= 32
		yl |= yr
		rv := yl
		ret
	end

// Initialize Camellia key schedule (16, 24, or 32 bytes)
align 4
init:
	do
		let ks_in @ abi.arg0, key_in @ abi.arg1, klen_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv0 @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0
		let ks @ abi.s0, klen @ abi.s1, d_1 @ abi.s2, d_2 @ abi.s3, key_s @ abi.s4
		if ks_in == 0 then
			rv0 = 0
			ret
		end
		if key_in == 0 then
			rv0 = 0
			ret
		end
		if klen_in ~= 16 then
			if klen_in ~= 24 then
				if klen_in ~= 32 then
					rv0 = 0
					ret
				end
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kl_hi: u64, kl_lo: u64, kr_hi: u64, kr_lo: u64, ka_hi: u64, ka_lo: u64, kb_hi: u64, kb_lo: u64), align 16
			ks := ks_in
			key_s := key_in
			klen := klen_in

			// Load KL
			a0 := key_s
			invoke _load_be64
			mem64[stack + frame.kl_hi] = rv0
			a0 := key_s
			a0 += 8
			invoke _load_be64
			mem64[stack + frame.kl_lo] = rv0

			// Load KR
			if klen == 16 then
				t0 = 0
				mem64[stack + frame.kr_hi] = t0
				mem64[stack + frame.kr_lo] = t0
			else
				a0 := key_s
				a0 += 16
				invoke _load_be64
				mem64[stack + frame.kr_hi] = rv0
				if klen == 24 then
					t0 = -1
					rv0 ^= t0
					mem64[stack + frame.kr_lo] = rv0
				else
					a0 := key_s
					a0 += 24
					invoke _load_be64
					mem64[stack + frame.kr_lo] = rv0
				end
			end

			// Compute KA
			d_1 = mem64[stack + frame.kl_hi]
			t0 = mem64[stack + frame.kr_hi]
			d_1 ^= t0
			d_2 = mem64[stack + frame.kl_lo]
			t0 = mem64[stack + frame.kr_lo]
			d_2 ^= t0

			a0 := d_1
			movi @a1, 0xa09e667f3bcc908b
			invoke _cam_f
			d_2 ^= rv0

			a0 := d_2
			movi @a1, 0xb67ae8584caa73b2
			invoke _cam_f
			d_1 ^= rv0

			t0 = mem64[stack + frame.kl_hi]
			d_1 ^= t0
			t0 = mem64[stack + frame.kl_lo]
			d_2 ^= t0

			a0 := d_1
			movi @a1, 0xc6ef372fe94f82be
			invoke _cam_f
			d_2 ^= rv0

			a0 := d_2
			movi @a1, 0x54ff53a5f1d36f1c
			invoke _cam_f
			d_1 ^= rv0

			mem64[stack + frame.ka_hi] = d_1
			mem64[stack + frame.ka_lo] = d_2

			if klen == 16 then
				t0 = 18
				mem32[ks + CamelliaKey.rounds] = t0:32
				t0 = 0
				mem32[ks + 4] = t0:32

				// kw1, kw2 = KL
				t0 = mem64[stack + frame.kl_hi]
				mem64[ks + CamelliaKey.kw + 0] = t0
				t0 = mem64[stack + frame.kl_lo]
				mem64[ks + CamelliaKey.kw + 8] = t0
				// kw3, kw4 = KA <<< 111
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 111
				invoke _rol128
				mem64[ks + CamelliaKey.kw + 16] = rv0
				mem64[ks + CamelliaKey.kw + 24] = rv1

				// k1, k2 = KA
				t0 = mem64[stack + frame.ka_hi]
				mem64[ks + CamelliaKey.rk + 0] = t0
				t0 = mem64[stack + frame.ka_lo]
				mem64[ks + CamelliaKey.rk + 8] = t0

				// k3, k4 = KL <<< 15
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 15
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 16] = rv0
				mem64[ks + CamelliaKey.rk + 24] = rv1

				// k5, k6 = KA <<< 15
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 15
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 32] = rv0
				mem64[ks + CamelliaKey.rk + 40] = rv1

				// ke1, ke2 = KA <<< 30
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 30
				invoke _rol128
				mem64[ks + CamelliaKey.ke + 0] = rv0
				mem64[ks + CamelliaKey.ke + 8] = rv1

				// k7, k8 = KL <<< 45
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 45
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 48] = rv0
				mem64[ks + CamelliaKey.rk + 56] = rv1

				// k9 = (KA <<< 45)_hi
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 45
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 64] = rv0

				// k10 = (KL <<< 60)_lo
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 60
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 72] = rv1

				// k11, k12 = KA <<< 60
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 60
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 80] = rv0
				mem64[ks + CamelliaKey.rk + 88] = rv1

				// ke3, ke4 = KL <<< 77
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 77
				invoke _rol128
				mem64[ks + CamelliaKey.ke + 16] = rv0
				mem64[ks + CamelliaKey.ke + 24] = rv1

				// k13, k14 = KL <<< 94
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 94
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 96] = rv0
				mem64[ks + CamelliaKey.rk + 104] = rv1

				// k15, k16 = KA <<< 94
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 94
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 112] = rv0
				mem64[ks + CamelliaKey.rk + 120] = rv1

				// k17, k18 = KL <<< 111
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 111
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 128] = rv0
				mem64[ks + CamelliaKey.rk + 136] = rv1
			else
				// 192-bit or 256-bit key: compute KB
				t0 = 24
				mem32[ks + CamelliaKey.rounds] = t0:32
				t0 = 0
				mem32[ks + 4] = t0:32

				d_1 = mem64[stack + frame.ka_hi]
				t0 = mem64[stack + frame.kr_hi]
				d_1 ^= t0
				d_2 = mem64[stack + frame.ka_lo]
				t0 = mem64[stack + frame.kr_lo]
				d_2 ^= t0

				a0 := d_1
				movi @a1, 0x10e527fade682d1d
				invoke _cam_f
				d_2 ^= rv0

				a0 := d_2
				movi @a1, 0xb05688c2b3e6c1fd
				invoke _cam_f
				d_1 ^= rv0

				mem64[stack + frame.kb_hi] = d_1
				mem64[stack + frame.kb_lo] = d_2

				// kw1, kw2 = KL
				t0 = mem64[stack + frame.kl_hi]
				mem64[ks + CamelliaKey.kw + 0] = t0
				t0 = mem64[stack + frame.kl_lo]
				mem64[ks + CamelliaKey.kw + 8] = t0
				// kw3, kw4 = KB <<< 111
				a0 = mem64[stack + frame.kb_hi]
				a1 = mem64[stack + frame.kb_lo]
				a2 = 111
				invoke _rol128
				mem64[ks + CamelliaKey.kw + 16] = rv0
				mem64[ks + CamelliaKey.kw + 24] = rv1

				// k1, k2 = KB
				t0 = mem64[stack + frame.kb_hi]
				mem64[ks + CamelliaKey.rk + 0] = t0
				t0 = mem64[stack + frame.kb_lo]
				mem64[ks + CamelliaKey.rk + 8] = t0

				// k3, k4 = KR <<< 15
				a0 = mem64[stack + frame.kr_hi]
				a1 = mem64[stack + frame.kr_lo]
				a2 = 15
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 16] = rv0
				mem64[ks + CamelliaKey.rk + 24] = rv1

				// k5, k6 = KA <<< 15
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 15
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 32] = rv0
				mem64[ks + CamelliaKey.rk + 40] = rv1

				// ke1, ke2 = KR <<< 30
				a0 = mem64[stack + frame.kr_hi]
				a1 = mem64[stack + frame.kr_lo]
				a2 = 30
				invoke _rol128
				mem64[ks + CamelliaKey.ke + 0] = rv0
				mem64[ks + CamelliaKey.ke + 8] = rv1

				// k7, k8 = KB <<< 30
				a0 = mem64[stack + frame.kb_hi]
				a1 = mem64[stack + frame.kb_lo]
				a2 = 30
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 48] = rv0
				mem64[ks + CamelliaKey.rk + 56] = rv1

				// k9, k10 = KL <<< 45
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 45
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 64] = rv0
				mem64[ks + CamelliaKey.rk + 72] = rv1

				// k11, k12 = KA <<< 45
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 45
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 80] = rv0
				mem64[ks + CamelliaKey.rk + 88] = rv1

				// ke3, ke4 = KL <<< 60
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 60
				invoke _rol128
				mem64[ks + CamelliaKey.ke + 16] = rv0
				mem64[ks + CamelliaKey.ke + 24] = rv1

				// k13, k14 = KR <<< 60
				a0 = mem64[stack + frame.kr_hi]
				a1 = mem64[stack + frame.kr_lo]
				a2 = 60
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 96] = rv0
				mem64[ks + CamelliaKey.rk + 104] = rv1

				// k15, k16 = KB <<< 60
				a0 = mem64[stack + frame.kb_hi]
				a1 = mem64[stack + frame.kb_lo]
				a2 = 60
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 112] = rv0
				mem64[ks + CamelliaKey.rk + 120] = rv1

				// k17, k18 = KL <<< 77
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 77
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 128] = rv0
				mem64[ks + CamelliaKey.rk + 136] = rv1

				// ke5, ke6 = KA <<< 77
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 77
				invoke _rol128
				mem64[ks + CamelliaKey.ke + 32] = rv0
				mem64[ks + CamelliaKey.ke + 40] = rv1

				// k19, k20 = KR <<< 94
				a0 = mem64[stack + frame.kr_hi]
				a1 = mem64[stack + frame.kr_lo]
				a2 = 94
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 144] = rv0
				mem64[ks + CamelliaKey.rk + 152] = rv1

				// k21, k22 = KA <<< 94
				a0 = mem64[stack + frame.ka_hi]
				a1 = mem64[stack + frame.ka_lo]
				a2 = 94
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 160] = rv0
				mem64[ks + CamelliaKey.rk + 168] = rv1

				// k23, k24 = KL <<< 111
				a0 = mem64[stack + frame.kl_hi]
				a1 = mem64[stack + frame.kl_lo]
				a2 = 111
				invoke _rol128
				mem64[ks + CamelliaKey.rk + 176] = rv0
				mem64[ks + CamelliaKey.rk + 184] = rv1
			end

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.kl_hi] = t0
			mem64[stack + frame.kl_lo] = t0
			mem64[stack + frame.kr_hi] = t0
			mem64[stack + frame.kr_lo] = t0
			mem64[stack + frame.ka_hi] = t0
			mem64[stack + frame.ka_lo] = t0
			mem64[stack + frame.kb_hi] = t0
			mem64[stack + frame.kb_lo] = t0

			rv0 = 1
		end
		ret
	end

// Encrypt single 16-byte block: encrypt_block(k, in16, out16)
align 4
encrypt_block:
	do
		let ks_in @ abi.arg0, in_p @ abi.arg1, out_p @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0, t0 @ abi.t0
		let ks @ abi.s0, out_s @ abi.s1, d_1 @ abi.s2, d_2 @ abi.s3, grp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ngrp: u64, in_s: u64, rk_i: u64), align 16
			ks := ks_in
			mem64[stack + frame.in_s] = in_p
			out_s := out_p

			a0 := in_p
			invoke _load_be64
			t0 = mem64[ks + CamelliaKey.kw + 0]
			d_1 := rv
			d_1 ^= t0

			a0 = mem64[stack + frame.in_s]
			a0 += 8
			invoke _load_be64
			t0 = mem64[ks + CamelliaKey.kw + 8]
			d_2 := rv
			d_2 ^= t0

			t0 = mem32[ks + CamelliaKey.rounds]
			if t0 == 18 then
				t0 = 3
			else
				t0 = 4
			end
			mem64[stack + frame.ngrp] = t0

			grp = 0
			while grp <u t0 do
				// 6 Feistel rounds (3 pairs)
				a0 := grp
				a0 <<= 2
				a1 := grp
				a1 <<= 1
				a0 += a1
				mem64[stack + frame.rk_i] = a0

				// Pair 0
				a1 = mem64[stack + frame.rk_i]
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_1
				invoke _cam_f
				d_2 ^= rv

				a1 = mem64[stack + frame.rk_i]
				a1 += 1
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_2
				invoke _cam_f
				d_1 ^= rv

				// Pair 1
				a1 = mem64[stack + frame.rk_i]
				a1 += 2
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_1
				invoke _cam_f
				d_2 ^= rv

				a1 = mem64[stack + frame.rk_i]
				a1 += 3
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_2
				invoke _cam_f
				d_1 ^= rv

				// Pair 2
				a1 = mem64[stack + frame.rk_i]
				a1 += 4
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_1
				invoke _cam_f
				d_2 ^= rv

				a1 = mem64[stack + frame.rk_i]
				a1 += 5
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_2
				invoke _cam_f
				d_1 ^= rv

				// FL / FLINV between groups
				t0 = mem64[stack + frame.ngrp]
				a0 := t0
				a0 -= 1
				if grp <u a0 then
					a1 := grp
					a1 <<= 4
					a1 += CamelliaKey.ke
					a1 = mem64[ks + a1]
					a0 := d_1
					invoke _cam_fl
					d_1 := rv

					a1 := grp
					a1 <<= 4
					a1 += CamelliaKey.ke + 8
					a1 = mem64[ks + a1]
					a0 := d_2
					invoke _cam_flinv
					d_2 := rv
				end

				grp += 1
				t0 = mem64[stack + frame.ngrp]
			end

			// Final swap + output whitening (kw3, kw4)
			t0 = mem64[ks + CamelliaKey.kw + 16]
			d_2 ^= t0
			t0 = mem64[ks + CamelliaKey.kw + 24]
			d_1 ^= t0

			a0 := out_s
			a1 := d_2
			invoke _store_be64
			a0 := out_s
			a0 += 8
			a1 := d_1
			invoke _store_be64

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.ngrp] = t0
			mem64[stack + frame.in_s] = t0
			mem64[stack + frame.rk_i] = t0
		end
		ret
	end

// Decrypt single 16-byte block: decrypt_block(k, in16, out16)
align 4
decrypt_block:
	do
		let ks_in @ abi.arg0, in_p @ abi.arg1, out_p @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0, t0 @ abi.t0
		let ks @ abi.s0, out_s @ abi.s1, d_1 @ abi.s2, d_2 @ abi.s3, grp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_s: u64, rk_i: u64), align 16
			ks := ks_in
			mem64[stack + frame.in_s] = in_p
			out_s := out_p

			a0 := in_p
			invoke _load_be64
			t0 = mem64[ks + CamelliaKey.kw + 16]
			d_1 := rv
			d_1 ^= t0

			a0 = mem64[stack + frame.in_s]
			a0 += 8
			invoke _load_be64
			t0 = mem64[ks + CamelliaKey.kw + 24]
			d_2 := rv
			d_2 ^= t0

			t0 = mem32[ks + CamelliaKey.rounds]
			if t0 == 18 then
				grp = 3
			else
				grp = 4
			end

			while grp ~= 0 do
				grp -= 1
				// 6 Feistel rounds in reverse: base+5 down to base+0
				a0 := grp
				a0 <<= 2
				a1 := grp
				a1 <<= 1
				a0 += a1
				mem64[stack + frame.rk_i] = a0

				// Pair 0: k[base+5], k[base+4]
				a1 = mem64[stack + frame.rk_i]
				a1 += 5
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_1
				invoke _cam_f
				d_2 ^= rv

				a1 = mem64[stack + frame.rk_i]
				a1 += 4
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_2
				invoke _cam_f
				d_1 ^= rv

				// Pair 1: k[base+3], k[base+2]
				a1 = mem64[stack + frame.rk_i]
				a1 += 3
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_1
				invoke _cam_f
				d_2 ^= rv

				a1 = mem64[stack + frame.rk_i]
				a1 += 2
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_2
				invoke _cam_f
				d_1 ^= rv

				// Pair 2: k[base+1], k[base+0]
				a1 = mem64[stack + frame.rk_i]
				a1 += 1
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_1
				invoke _cam_f
				d_2 ^= rv

				a1 = mem64[stack + frame.rk_i]
				a1 <<= 3
				a1 += CamelliaKey.rk
				a1 = mem64[ks + a1]
				a0 := d_2
				invoke _cam_f
				d_1 ^= rv

				// FL / FLINV between groups (swapped ke keys)
				if grp ~= 0 then
					a1 := grp
					a1 -= 1
					a1 <<= 4
					a1 += CamelliaKey.ke + 8
					a1 = mem64[ks + a1]
					a0 := d_1
					invoke _cam_fl
					d_1 := rv

					a1 := grp
					a1 -= 1
					a1 <<= 4
					a1 += CamelliaKey.ke
					a1 = mem64[ks + a1]
					a0 := d_2
					invoke _cam_flinv
					d_2 := rv
				end
			end

			// Final swap + output whitening (kw1, kw2)
			t0 = mem64[ks + CamelliaKey.kw + 0]
			d_2 ^= t0
			t0 = mem64[ks + CamelliaKey.kw + 8]
			d_1 ^= t0

			a0 := out_s
			a1 := d_2
			invoke _store_be64
			a0 := out_s
			a0 += 8
			a1 := d_1
			invoke _store_be64

			// Zero all stack locals before return
			t0 = 0
			mem64[stack + frame.in_s] = t0
			mem64[stack + frame.rk_i] = t0
		end
		ret
	end

end
