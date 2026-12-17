// std/crypto/sm4.asm — Layer 1: ISO/IEC 18033-3 / GB/T 32907 SM4 Block Cipher (128-bit key & block)
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

KEY_SIZE   = 16
BLOCK_SIZE = 16

struct Sm4Key, layout=c
	rk: u32[32]
end
assert Sm4Key.SIZE == 128
assert Sm4Key.rk == 0

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *Sm4Key, key16: *const u8)
contract init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function encrypt_block(k: *const Sm4Key, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function decrypt_block(k: *const Sm4Key, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _load_be32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_be32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _tau
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _crypt_dir
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16
_sbox:
	byte 0xd6, 0x90, 0xe9, 0xfe, 0xcc, 0xe1, 0x3d, 0xb7, 0x16, 0xb6, 0x14, 0xc2, 0x28, 0xfb, 0x2c, 0x05
	byte 0x2b, 0x67, 0x9a, 0x76, 0x2a, 0xbe, 0x04, 0xc3, 0xaa, 0x44, 0x13, 0x26, 0x49, 0x86, 0x06, 0x99
	byte 0x9c, 0x42, 0x50, 0xf4, 0x91, 0xef, 0x98, 0x7a, 0x33, 0x54, 0x0b, 0x43, 0xed, 0xcf, 0xac, 0x62
	byte 0xe4, 0xb3, 0x1c, 0xa9, 0xc9, 0x08, 0xe8, 0x95, 0x80, 0xdf, 0x94, 0xfa, 0x75, 0x8f, 0x3f, 0xa6
	byte 0x47, 0x07, 0xa7, 0xfc, 0xf3, 0x73, 0x17, 0xba, 0x83, 0x59, 0x3c, 0x19, 0xe6, 0x85, 0x4f, 0xa8
	byte 0x68, 0x6b, 0x81, 0xb2, 0x71, 0x64, 0xda, 0x8b, 0xf8, 0xeb, 0x0f, 0x4b, 0x70, 0x56, 0x9d, 0x35
	byte 0x1e, 0x24, 0x0e, 0x5e, 0x63, 0x58, 0xd1, 0xa2, 0x25, 0x22, 0x7c, 0x3b, 0x01, 0x21, 0x78, 0x87
	byte 0xd4, 0x00, 0x46, 0x57, 0x9f, 0xd3, 0x27, 0x52, 0x4c, 0x36, 0x02, 0xe7, 0xa0, 0xc4, 0xc8, 0x9e
	byte 0xea, 0xbf, 0x8a, 0xd2, 0x40, 0xc7, 0x38, 0xb5, 0xa3, 0xf7, 0xf2, 0xce, 0xf9, 0x61, 0x15, 0xa1
	byte 0xe0, 0xae, 0x5d, 0xa4, 0x9b, 0x34, 0x1a, 0x55, 0xad, 0x93, 0x32, 0x30, 0xf5, 0x8c, 0xb1, 0xe3
	byte 0x1d, 0xf6, 0xe2, 0x2e, 0x82, 0x66, 0xca, 0x60, 0xc0, 0x29, 0x23, 0xab, 0x0d, 0x53, 0x4e, 0x6f
	byte 0xd5, 0xdb, 0x37, 0x45, 0xde, 0xfd, 0x8e, 0x2f, 0x03, 0xff, 0x6a, 0x72, 0x6d, 0x6c, 0x5b, 0x51
	byte 0x8d, 0x1b, 0xaf, 0x92, 0xbb, 0xdd, 0xbc, 0x7f, 0x11, 0xd9, 0x5c, 0x41, 0x1f, 0x10, 0x5a, 0xd8
	byte 0x0a, 0xc1, 0x31, 0x88, 0xa5, 0xcd, 0x7b, 0xbd, 0x2d, 0x74, 0xd0, 0x12, 0xb8, 0xe5, 0xb4, 0xb0
	byte 0x89, 0x69, 0x97, 0x4a, 0x0c, 0x96, 0x77, 0x7e, 0x65, 0xb9, 0xf1, 0x09, 0xc5, 0x6e, 0xc6, 0x84
	byte 0x18, 0xf0, 0x7d, 0xec, 0x3a, 0xdc, 0x4d, 0x20, 0x79, 0xee, 0x5f, 0x3e, 0xd7, 0xcb, 0x39, 0x48

_fk:
	dword 0xa3b1bac6, 0x56aa3350, 0x677d9197, 0xb27022dc

_ck:
	dword 0x00070e15, 0x1c232a31, 0x383f464d, 0x545b6269
	dword 0x70777e85, 0x8c939aa1, 0xa8afb6bd, 0xc4cbd2d9
	dword 0xe0e7eef5, 0xfc030a11, 0x181f262d, 0x343b4249
	dword 0x50575e65, 0x6c737a81, 0x888f969d, 0xa4abb2b9
	dword 0xc0c7ced5, 0xdce3eaf1, 0xf8ff060d, 0x141b2229
	dword 0x30373e45, 0x4c535a61, 0x686f767d, 0x848b9299
	dword 0xa0a7aeb5, 0xbcc3cad1, 0xd8dfe6ed, 0xf4fb0209
	dword 0x10171e25, 0x2c333a41, 0x484f565d, 0x646b7279
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

_load_be32:
	do
		let src @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		t0 = mem8[src + 0]
		t0:32 <<= 24
		t1 = mem8[src + 1]
		t1:32 <<= 16
		t0:32 |= t1:32
		t1 = mem8[src + 2]
		t1:32 <<= 8
		t0:32 |= t1:32
		t1 = mem8[src + 3]
		t0:32 |= t1:32
		rv:32 := t0:32
		ret
	end

_store_be32:
	do
		let dst @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0

		t0:32 := val:32
		t0:32 >>= 24
		mem8[dst + 0] = t0
		t0:32 := val:32
		t0:32 >>= 16
		mem8[dst + 1] = t0
		t0:32 := val:32
		t0:32 >>= 8
		mem8[dst + 2] = t0
		mem8[dst + 3] = val
		ret
	end

_tau:
	do
		let w @ abi.arg0, sbox @ abi.arg1
		let idx @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		idx:32 := w:32
		idx:32 >>= 24
		t0 = mem8[sbox + idx]
		t0:32 <<= 24

		idx:32 := w:32
		idx:32 >>= 16
		idx:32 &= 0xff
		t1 = mem8[sbox + idx]
		t1:32 <<= 16
		t0:32 |= t1:32

		idx:32 := w:32
		idx:32 >>= 8
		idx:32 &= 0xff
		t1 = mem8[sbox + idx]
		t1:32 <<= 8
		t0:32 |= t1:32

		idx:32 := w:32
		idx:32 &= 0xff
		t1 = mem8[sbox + idx]
		t0:32 |= t1:32

		rv:32 := t0:32
		ret
	end

init:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1
		let rk_p @ abi.s0, sbox @ abi.s1, ckp @ abi.s2, idx @ abi.s3, nw @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(k0: u32, k1: u32, k2: u32, k3: u32), align 16
			rk_p = in_k
			sbox = in_key
			addr.near @ckp, _fk

			a0 = sbox
			invoke _load_be32
			t1 = mem32[ckp + 0]
			rv:32 ~= t1:32
			mem32[stack + frame.k0] = rv:32

			a0 = sbox
			a0 += 4
			invoke _load_be32
			t1 = mem32[ckp + 4]
			rv:32 ~= t1:32
			mem32[stack + frame.k1] = rv:32

			a0 = sbox
			a0 += 8
			invoke _load_be32
			t1 = mem32[ckp + 8]
			rv:32 ~= t1:32
			mem32[stack + frame.k2] = rv:32

			a0 = sbox
			a0 += 12
			invoke _load_be32
			t1 = mem32[ckp + 12]
			rv:32 ~= t1:32
			mem32[stack + frame.k3] = rv:32

			addr.near @sbox, _sbox
			addr.near @ckp, _ck
			idx = 0
			while idx <u 32 do
				t0 = mem32[stack + frame.k1]
				t1 = mem32[stack + frame.k2]
				t0:32 ~= t1:32
				t1 = mem32[stack + frame.k3]
				t0:32 ~= t1:32
				t1 = mem32[ckp + idx * 4]
				t0:32 ~= t1:32

				a0:32 := t0:32
				a1 := sbox
				invoke _tau
				nw:32 := rv:32

				// L'(B) = B ^ rotl32(B, 13) ^ rotl32(B, 23)
				t0:32 := nw:32
				t1:32 := nw:32
				t0:32 <<= 13
				t1:32 >>= 19
				t0:32 |= t1:32

				t1:32 := nw:32
				t1:32 <<= 23
				nw:32 ~= t0:32
				nw:32 ~= t1:32

				t0:32 := rv:32
				t0:32 >>= 9
				nw:32 ~= t0:32

				t0 = mem32[stack + frame.k0]
				nw:32 ~= t0:32

				mem32[rk_p + idx * 4] = nw:32

				t0 = mem32[stack + frame.k1]
				mem32[stack + frame.k0] = t0:32
				t0 = mem32[stack + frame.k2]
				mem32[stack + frame.k1] = t0:32
				t0 = mem32[stack + frame.k3]
				mem32[stack + frame.k2] = t0:32
				mem32[stack + frame.k3] = nw:32

				idx += 1
			end
		end
		ret
	end

_crypt_dir:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2, in_dir @ abi.arg3
		let rk_p @ abi.s0, sbox @ abi.s1, idx @ abi.s2, nw @ abi.s3, bb @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(w0: u32, w1: u32, w2: u32, w3: u32, out_p: u64, dir: u64), align 16
			rk_p = in_k
			sbox = in_src
			mem64[stack + frame.out_p] = in_dst
			mem64[stack + frame.dir] = in_dir

			a0 = sbox
			invoke _load_be32
			mem32[stack + frame.w0] = rv:32

			a0 = sbox
			a0 += 4
			invoke _load_be32
			mem32[stack + frame.w1] = rv:32

			a0 = sbox
			a0 += 8
			invoke _load_be32
			mem32[stack + frame.w2] = rv:32

			a0 = sbox
			a0 += 12
			invoke _load_be32
			mem32[stack + frame.w3] = rv:32

			addr.near @sbox, _sbox
			idx = 0
			while idx <u 32 do
				t0 = mem32[stack + frame.w1]
				t1 = mem32[stack + frame.w2]
				t0:32 ~= t1:32
				t1 = mem32[stack + frame.w3]
				t0:32 ~= t1:32

				t1 = mem64[stack + frame.dir]
				if t1 ~= 0 then
					t1 = 31
					t1 -= idx
				else
					t1 = idx
				end
				t1 = mem32[rk_p + t1 * 4]
				t0:32 ~= t1:32

				a0:32 := t0:32
				a1 := sbox
				invoke _tau
				bb:32 := rv:32
				nw:32 := bb:32

				// L(B) = B ^ rotl32(B, 2) ^ rotl32(B, 10) ^ rotl32(B, 18) ^ rotl32(B, 24)
				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 2
				t1:32 >>= 30
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 10
				t1:32 >>= 22
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 18
				t1:32 >>= 14
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0:32 := bb:32
				t1:32 := bb:32
				t0:32 <<= 24
				t1:32 >>= 8
				t0:32 |= t1:32
				nw:32 ~= t0:32

				t0 = mem32[stack + frame.w0]
				nw:32 ~= t0:32

				t0 = mem32[stack + frame.w1]
				mem32[stack + frame.w0] = t0:32
				t0 = mem32[stack + frame.w2]
				mem32[stack + frame.w1] = t0:32
				t0 = mem32[stack + frame.w3]
				mem32[stack + frame.w2] = t0:32
				mem32[stack + frame.w3] = nw:32

				idx += 1
			end

			sbox = mem64[stack + frame.out_p]

			a0 = sbox
			a1 = mem32[stack + frame.w3]
			invoke _store_be32

			a0 = sbox
			a0 += 4
			a1 = mem32[stack + frame.w2]
			invoke _store_be32

			a0 = sbox
			a0 += 8
			a1 = mem32[stack + frame.w1]
			invoke _store_be32

			a0 = sbox
			a0 += 12
			a1 = mem32[stack + frame.w0]
			invoke _store_be32
		end
		ret
	end

encrypt_block:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke _crypt_dir
	end

decrypt_block:
	do
		let a3 @ abi.arg3
		a3 = 1
		tail_invoke _crypt_dir
	end
end
