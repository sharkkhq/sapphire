// std/hash/xxhash.asm — Layer 1: Complete Official xxHash Family (XXH32, XXH64, XXH3-64, XXH3-128)
// Matches Yann Collet's official xxHash v0.8.2 specification bit-for-bit across all length tiers.
// Dependencies: none (freestanding, zero OS/syscalls, zero global mutable state, 0-byte import, pin-safe).
// Regions: rodata, text, text_avx2 (x86-64 requires=avx2), text_asimd (AArch64 requires=asimd), text_dispatch (runtime SIMD dispatch via std/arch/dispatch.asm)

module_version 1, 0, 0

import "std/arch/dispatch.asm" as disp

XXH_PRIME32_1 = 0x9E3779B1
XXH_PRIME32_2 = 0x85EBCA77
XXH_PRIME32_3 = 0xC2B2AE3D
XXH_PRIME32_4 = 0x27D4EB2F
XXH_PRIME32_5 = 0x165667B1

XXH_PRIME64_1 = 0x9E3779B185EBCA87
XXH_PRIME64_2 = 0xC2B2AE3D27D4EB4F
XXH_PRIME64_3 = 0x165667B19E3779F9
XXH_PRIME64_4 = 0x85EBCA77C2B2AE63
XXH_PRIME64_5 = 0x27D4EB2F165667C5

XXH_PRIME_MX1 = 0x165667919E3779F9
XXH_PRIME_MX2 = 0x9FB21C651E98DF25

struct Xxh32State, layout=c
	total_len: u32
	large_len: u32
	acc1:      u32
	acc2:      u32
	acc3:      u32
	acc4:      u32
	buf:       u8[16]
	buf_len:   u32
	_pad:      u32
end
assert Xxh32State.SIZE == 48

struct Xxh64State, layout=c
	total_len: u64
	acc1:      u64
	acc2:      u64
	acc3:      u64
	acc4:      u64
	buf:       u8[32]
	buf_len:   u32
	_pad:      u32
end
assert Xxh64State.SIZE == 80

// ============================================================================
// Public Contracts & Hydro FFI Signatures
// ============================================================================

// hydro: function xxh32(src: *const u8, len: usize, seed: u32): u32
contract xxh32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function xxh32_init(st: *Xxh32State, seed: u32)
contract xxh32_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function xxh32_update(st: *Xxh32State, src: *const u8, len: usize)
contract xxh32_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function xxh32_finish(st: *const Xxh32State): u32
contract xxh32_finish
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function xxh64(src: *const u8, len: usize, seed: u64): u64
contract xxh64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function xxh64_init(st: *Xxh64State, seed: u64)
contract xxh64_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function xxh64_update(st: *Xxh64State, src: *const u8, len: usize)
contract xxh64_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function xxh64_finish(st: *const Xxh64State): u64
contract xxh64_finish
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function xxh3_64(src: *const u8, len: usize): u64
contract xxh3_64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function xxh3_64_seed(src: *const u8, len: usize, seed: u64): u64
contract xxh3_64_seed
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function xxh3_128(src: *const u8, len: usize, out16: *u8)
contract xxh3_128
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function xxh3_128_seed(src: *const u8, len: usize, seed: u64, out16: *u8)
contract xxh3_128_seed
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _xxh32_finalize
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _xxh64_avalanche
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _xxh64_merge_round
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _xxh64_finalize
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _mul128
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _mul128_fold64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _xxh3_avalanche
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _xxh3_rrmxmx
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _xxh3_mix16b
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _xxh3_mix32b
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _xxh3_acc_512
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _xxh3_scramble_acc
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _xxh3_merge_accs
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _xxh3_hash_long_loop
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _xxh3_init_custom_secret
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Read-Only Data: Official XXH3_kSecret[192] & XXH3_INIT_ACC[8]
// ============================================================================

region rodata, align=16
_xxh3_ksecret:
	byte 0xb8, 0xfe, 0x6c, 0x39, 0x23, 0xa4, 0x4b, 0xbe, 0x7c, 0x01, 0x81, 0x2c, 0xf7, 0x21, 0xad, 0x1c
	byte 0xde, 0xd4, 0x6d, 0xe9, 0x83, 0x90, 0x97, 0xdb, 0x72, 0x40, 0xa4, 0xa4, 0xb7, 0xb3, 0x67, 0x1f
	byte 0xcb, 0x79, 0xe6, 0x4e, 0xcc, 0xc0, 0xe5, 0x78, 0x82, 0x5a, 0xd0, 0x7d, 0xcc, 0xff, 0x72, 0x21
	byte 0xb8, 0x08, 0x46, 0x74, 0xf7, 0x43, 0x24, 0x8e, 0xe0, 0x35, 0x90, 0xe6, 0x81, 0x3a, 0x26, 0x4c
	byte 0x3c, 0x28, 0x52, 0xbb, 0x91, 0xc3, 0x00, 0xcb, 0x88, 0xd0, 0x65, 0x8b, 0x1b, 0x53, 0x2e, 0xa3
	byte 0x71, 0x64, 0x48, 0x97, 0xa2, 0x0d, 0xf9, 0x4e, 0x38, 0x19, 0xef, 0x46, 0xa9, 0xde, 0xac, 0xd8
	byte 0xa8, 0xfa, 0x76, 0x3f, 0xe3, 0x9c, 0x34, 0x3f, 0xf9, 0xdc, 0xbb, 0xc7, 0xc7, 0x0b, 0x4f, 0x1d
	byte 0x8a, 0x51, 0xe0, 0x4b, 0xcd, 0xb4, 0x59, 0x31, 0xc8, 0x9f, 0x7e, 0xc9, 0xd9, 0x78, 0x73, 0x64
	byte 0xea, 0xc5, 0xac, 0x83, 0x34, 0xd3, 0xeb, 0xc3, 0xc5, 0x81, 0xa0, 0xff, 0xfa, 0x13, 0x63, 0xeb
	byte 0x17, 0x0d, 0xdd, 0x51, 0xb7, 0xf0, 0xda, 0x49, 0xd3, 0x16, 0x55, 0x26, 0x29, 0xd4, 0x68, 0x9e
	byte 0x2b, 0x16, 0xbe, 0x58, 0x7d, 0x47, 0xa1, 0xfc, 0x8f, 0xf8, 0xb8, 0xd1, 0x7a, 0xd0, 0x31, 0xce
	byte 0x45, 0xcb, 0x3a, 0x8f, 0x95, 0x16, 0x04, 0x28, 0xaf, 0xd7, 0xfb, 0xca, 0xbb, 0x4b, 0x40, 0x7e

_xxh3_init_acc:
	qword 0x00000000C2B2AE3D
	qword 0x9E3779B185EBCA87
	qword 0xC2B2AE3D27D4EB4F
	qword 0x165667B19E3779F9
	qword 0x85EBCA77C2B2AE63
	qword 0x0000000085EBCA77
	qword 0x27D4EB2F165667C5
	qword 0x000000009E3779B1
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ----------------------------------------------------------------------------
// XXH32
// ----------------------------------------------------------------------------

// _xxh32_finalize(arg0=h32, arg1=src, arg2=rem) -> ret0=u32
_xxh32_finalize:
	do
		let h_in @ abi.arg0, src @ abi.arg1, rem @ abi.arg2
		let p_c @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let acc @ abi.ret0

		acc:32 := h_in:32
		while rem >=u 4 do
			t0:32 = mem32[src]
			movi @p_c, XXH_PRIME32_3
			t0:32 *= p_c:32
			acc:32 += t0:32
			if_arch aarch64
				ror @acc:32, @acc:32, 15
			elseif_arch x86
				rol @acc:32, 17
			end
			movi @p_c, XXH_PRIME32_4
			acc:32 *= p_c:32
			src += 4
			rem -= 4
		end
		while rem >u 0 do
			t0 = mem8[src]
			movi @p_c, XXH_PRIME32_5
			t0:32 *= p_c:32
			acc:32 += t0:32
			if_arch aarch64
				ror @acc:32, @acc:32, 21
			elseif_arch x86
				rol @acc:32, 11
			end
			movi @p_c, XXH_PRIME32_1
			acc:32 *= p_c:32
			src += 1
			rem -= 1
		end
		t1:32 = acc:32
		t1:32 >>= 15
		acc:32 ~= t1:32
		movi @p_c, XXH_PRIME32_2
		acc:32 *= p_c:32
		t1:32 = acc:32
		t1:32 >>= 13
		acc:32 ~= t1:32
		movi @p_c, XXH_PRIME32_3
		acc:32 *= p_c:32
		t1:32 = acc:32
		t1:32 >>= 16
		acc:32 ~= t1:32
		ret
	end

// xxh32(arg0=src, arg1=len, arg2=seed) -> ret0=u32
xxh32:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc4: u64, orig_len: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, p_c @ abi.arg3
			let src @ abi.s0, rem @ abi.s1, acc1 @ abi.s2, acc2 @ abi.s3, acc3 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1
			let h32 @ abi.ret0

			src = a0
			rem = a1
			mem64[stack + frame.orig_len] = rem
			t0:32 = a2:32

			if rem >=u 16 then
				acc3:32 = t0:32
				movi @p_c, XXH_PRIME32_2
				acc2:32 = t0:32
				acc2:32 += p_c:32
				movi @p_c, XXH_PRIME32_1
				acc1:32 = acc2:32
				acc1:32 += p_c:32
				t1:32 = t0:32
				t1:32 -= p_c:32
				mem64[stack + frame.acc4] = t1

				while rem >=u 16 do
					t0:32 = mem32[src]
					movi @p_c, XXH_PRIME32_2
					t0:32 *= p_c:32
					acc1:32 += t0:32
					if_arch aarch64
						ror @acc1:32, @acc1:32, 19
					elseif_arch x86
						rol @acc1:32, 13
					end
					movi @p_c, XXH_PRIME32_1
					acc1:32 *= p_c:32

					t0:32 = mem32[src + 4]
					movi @p_c, XXH_PRIME32_2
					t0:32 *= p_c:32
					acc2:32 += t0:32
					if_arch aarch64
						ror @acc2:32, @acc2:32, 19
					elseif_arch x86
						rol @acc2:32, 13
					end
					movi @p_c, XXH_PRIME32_1
					acc2:32 *= p_c:32

					t0:32 = mem32[src + 8]
					movi @p_c, XXH_PRIME32_2
					t0:32 *= p_c:32
					acc3:32 += t0:32
					if_arch aarch64
						ror @acc3:32, @acc3:32, 19
					elseif_arch x86
						rol @acc3:32, 13
					end
					movi @p_c, XXH_PRIME32_1
					acc3:32 *= p_c:32

					t1 = mem64[stack + frame.acc4]
					t0:32 = mem32[src + 12]
					movi @p_c, XXH_PRIME32_2
					t0:32 *= p_c:32
					t1:32 += t0:32
					if_arch aarch64
						ror @t1:32, @t1:32, 19
					elseif_arch x86
						rol @t1:32, 13
					end
					movi @p_c, XXH_PRIME32_1
					t1:32 *= p_c:32
					mem64[stack + frame.acc4] = t1

					src += 16
					rem -= 16
				end

				t1 = mem64[stack + frame.acc4]
				if_arch aarch64
					ror @acc1:32, @acc1:32, 31
					ror @acc2:32, @acc2:32, 25
					ror @acc3:32, @acc3:32, 20
					ror @t1:32, @t1:32, 14
				elseif_arch x86
					rol @acc1:32, 1
					rol @acc2:32, 7
					rol @acc3:32, 12
					rol @t1:32, 18
				end
				h32:32 = acc1:32
				h32:32 += acc2:32
				h32:32 += acc3:32
				h32:32 += t1:32
			else
				movi @p_c, XXH_PRIME32_5
				h32:32 = t0:32
				h32:32 += p_c:32
			end

			t0 = mem64[stack + frame.orig_len]
			h32:32 += t0:32
			a0:32 := h32:32
			a1 = src
			a2 = rem
			invoke _xxh32_finalize
		end
		ret
	end

// xxh32_init(arg0=st, arg1=seed)
xxh32_init:
	do
		let st @ abi.arg0, seed @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = 0
		mem32[st + Xxh32State.total_len] = t0:32
		mem32[st + Xxh32State.large_len] = t0:32
		mem32[st + Xxh32State.buf_len] = t0:32
		mem32[st + Xxh32State._pad] = t0:32

		t0:32 = seed:32
		mem32[st + Xxh32State.acc3] = t0:32
		movi @t1, XXH_PRIME32_2
		t0:32 += t1:32
		mem32[st + Xxh32State.acc2] = t0:32
		movi @t1, XXH_PRIME32_1
		t0:32 += t1:32
		mem32[st + Xxh32State.acc1] = t0:32
		t0:32 = seed:32
		t0:32 -= t1:32
		mem32[st + Xxh32State.acc4] = t0:32
		ret
	end

// xxh32_update(arg0=st, arg1=src, arg2=len)
xxh32_update:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc4: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, p_c @ abi.arg3
			let st @ abi.s0, src @ abi.s1, rem @ abi.s2, blen @ abi.s3, acc1 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1

			st = a0
			src = a1
			rem = a2

			if rem ~= 0 then
				t0:32 = mem32[st + Xxh32State.total_len]
				t0:32 += rem:32
				mem32[st + Xxh32State.total_len] = t0:32
				t1 = 1
				if rem >=u 16 then
					mem32[st + Xxh32State.large_len] = t1:32
				end
				if t0:32 >=u 16 then
					mem32[st + Xxh32State.large_len] = t1:32
				end

				blen = mem32[st + Xxh32State.buf_len]
				t0 = blen
				t0 += rem
				if t0 <u 16 then
					t0 = st
					t0 += Xxh32State.buf
					while rem >u 0 do
						t1 = mem8[src]
						mem8[t0 + blen] = t1
						blen += 1
						src += 1
						rem -= 1
					end
					mem32[st + Xxh32State.buf_len] = blen:32
				else
					if blen >u 0 then
						t0 = st
						t0 += Xxh32State.buf
						while blen <u 16 do
							t1 = mem8[src]
							mem8[t0 + blen] = t1
							blen += 1
							src += 1
							rem -= 1
						end
						acc1:32 = mem32[st + Xxh32State.acc1]
						t0:32 = mem32[st + Xxh32State.buf]
						movi @p_c, XXH_PRIME32_2
						t0:32 *= p_c:32
						acc1:32 += t0:32
						if_arch aarch64
							ror @acc1:32, @acc1:32, 19
						elseif_arch x86
							rol @acc1:32, 13
						end
						movi @p_c, XXH_PRIME32_1
						acc1:32 *= p_c:32
						mem32[st + Xxh32State.acc1] = acc1:32

						acc1:32 = mem32[st + Xxh32State.acc2]
						t0:32 = mem32[st + Xxh32State.buf + 4]
						movi @p_c, XXH_PRIME32_2
						t0:32 *= p_c:32
						acc1:32 += t0:32
						if_arch aarch64
							ror @acc1:32, @acc1:32, 19
						elseif_arch x86
							rol @acc1:32, 13
						end
						movi @p_c, XXH_PRIME32_1
						acc1:32 *= p_c:32
						mem32[st + Xxh32State.acc2] = acc1:32

						acc1:32 = mem32[st + Xxh32State.acc3]
						t0:32 = mem32[st + Xxh32State.buf + 8]
						movi @p_c, XXH_PRIME32_2
						t0:32 *= p_c:32
						acc1:32 += t0:32
						if_arch aarch64
							ror @acc1:32, @acc1:32, 19
						elseif_arch x86
							rol @acc1:32, 13
						end
						movi @p_c, XXH_PRIME32_1
						acc1:32 *= p_c:32
						mem32[st + Xxh32State.acc3] = acc1:32

						acc1:32 = mem32[st + Xxh32State.acc4]
						t0:32 = mem32[st + Xxh32State.buf + 12]
						movi @p_c, XXH_PRIME32_2
						t0:32 *= p_c:32
						acc1:32 += t0:32
						if_arch aarch64
							ror @acc1:32, @acc1:32, 19
						elseif_arch x86
							rol @acc1:32, 13
						end
						movi @p_c, XXH_PRIME32_1
						acc1:32 *= p_c:32
						mem32[st + Xxh32State.acc4] = acc1:32

						t0 = 0
						mem32[st + Xxh32State.buf_len] = t0:32
					end

					if rem >=u 16 then
						acc1:32 = mem32[st + Xxh32State.acc1]
						blen:32 = mem32[st + Xxh32State.acc2]
						t1:32 = mem32[st + Xxh32State.acc4]
						mem64[stack + frame.acc4] = t1
						while rem >=u 16 do
							t0:32 = mem32[src]
							movi @p_c, XXH_PRIME32_2
							t0:32 *= p_c:32
							acc1:32 += t0:32
							if_arch aarch64
								ror @acc1:32, @acc1:32, 19
							elseif_arch x86
								rol @acc1:32, 13
							end
							movi @p_c, XXH_PRIME32_1
							acc1:32 *= p_c:32

							t0:32 = mem32[src + 4]
							movi @p_c, XXH_PRIME32_2
							t0:32 *= p_c:32
							blen:32 += t0:32
							if_arch aarch64
								ror @blen:32, @blen:32, 19
							elseif_arch x86
								rol @blen:32, 13
							end
							movi @p_c, XXH_PRIME32_1
							blen:32 *= p_c:32

							t1:32 = mem32[st + Xxh32State.acc3]
							t0:32 = mem32[src + 8]
							movi @p_c, XXH_PRIME32_2
							t0:32 *= p_c:32
							t1:32 += t0:32
							if_arch aarch64
								ror @t1:32, @t1:32, 19
							elseif_arch x86
								rol @t1:32, 13
							end
							movi @p_c, XXH_PRIME32_1
							t1:32 *= p_c:32
							mem32[st + Xxh32State.acc3] = t1:32

							t1 = mem64[stack + frame.acc4]
							t0:32 = mem32[src + 12]
							movi @p_c, XXH_PRIME32_2
							t0:32 *= p_c:32
							t1:32 += t0:32
							if_arch aarch64
								ror @t1:32, @t1:32, 19
							elseif_arch x86
								rol @t1:32, 13
							end
							movi @p_c, XXH_PRIME32_1
							t1:32 *= p_c:32
							mem64[stack + frame.acc4] = t1

							src += 16
							rem -= 16
						end
						mem32[st + Xxh32State.acc1] = acc1:32
						mem32[st + Xxh32State.acc2] = blen:32
						t1 = mem64[stack + frame.acc4]
						mem32[st + Xxh32State.acc4] = t1:32
					end

					blen = 0
					t0 = st
					t0 += Xxh32State.buf
					while rem >u 0 do
						t1 = mem8[src]
						mem8[t0 + blen] = t1
						blen += 1
						src += 1
						rem -= 1
					end
					mem32[st + Xxh32State.buf_len] = blen:32
				end
			end
		end
		ret
	end

// xxh32_finish(arg0=st) -> ret0=u32
xxh32_finish:
	do
		frame save abi.lr, abi.s0, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0
			let t0 @ abi.t0, t1 @ abi.t1
			let h32 @ abi.ret0

			st = a0
			t0:32 = mem32[st + Xxh32State.large_len]
			if t0:32 ~= 0 then
				a1:32 = mem32[st + Xxh32State.acc1]
				a2:32 = mem32[st + Xxh32State.acc2]
				a3:32 = mem32[st + Xxh32State.acc3]
				t1:32 = mem32[st + Xxh32State.acc4]
				if_arch aarch64
					ror @a1:32, @a1:32, 31
					ror @a2:32, @a2:32, 25
					ror @a3:32, @a3:32, 20
					ror @t1:32, @t1:32, 14
				elseif_arch x86
					rol @a1:32, 1
					rol @a2:32, 7
					rol @a3:32, 12
					rol @t1:32, 18
				end
				h32:32 = a1:32
				h32:32 += a2:32
				h32:32 += a3:32
				h32:32 += t1:32
			else
				h32:32 = mem32[st + Xxh32State.acc3]
				movi @t1, XXH_PRIME32_5
				h32:32 += t1:32
			end
			t0:32 = mem32[st + Xxh32State.total_len]
			h32:32 += t0:32

			a0:32 := h32:32
			t1 = st
			t1 += Xxh32State.buf
			a1 = t1
			a2 = mem32[st + Xxh32State.buf_len]
			invoke _xxh32_finalize
		end
		ret
	end

// ----------------------------------------------------------------------------
// XXH64
// ----------------------------------------------------------------------------

// _xxh64_avalanche(arg0=h64) -> ret0=u64
_xxh64_avalanche:
	do
		let h_in @ abi.arg0, t0 @ abi.t0, p_c @ abi.t1
		let acc @ abi.ret0

		acc := h_in
		t0 = acc
		t0 >>= 33
		acc ~= t0
		movi @p_c, XXH_PRIME64_2
		acc *= p_c
		t0 = acc
		t0 >>= 29
		acc ~= t0
		movi @p_c, XXH_PRIME64_3
		acc *= p_c
		t0 = acc
		t0 >>= 32
		acc ~= t0
		ret
	end

// _xxh64_merge_round(arg0=acc, arg1=val) -> ret0=u64
_xxh64_merge_round:
	do
		let acc_in @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0, p_c @ abi.t1
		let acc @ abi.ret0

		t0 = val
		movi @p_c, XXH_PRIME64_2
		t0 *= p_c
		if_arch aarch64
			ror @t0, @t0, 33
		elseif_arch x86
			rol @t0, 31
		end
		movi @p_c, XXH_PRIME64_1
		t0 *= p_c
		acc := acc_in
		acc ~= t0
		acc *= p_c
		movi @p_c, XXH_PRIME64_4
		acc += p_c
		ret
	end

// _xxh64_finalize(arg0=h64, arg1=src, arg2=rem) -> ret0=u64
_xxh64_finalize:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let acc @ abi.s0, src @ abi.s1, rem @ abi.s2
			let t0 @ abi.t0, p_c @ abi.t1

			acc = a0
			src = a1
			rem = a2

			while rem >=u 8 do
				t0 = mem64[src]
				movi @p_c, XXH_PRIME64_2
				t0 *= p_c
				if_arch aarch64
					ror @t0, @t0, 33
				elseif_arch x86
					rol @t0, 31
				end
				movi @p_c, XXH_PRIME64_1
				t0 *= p_c
				acc ~= t0
				if_arch aarch64
					ror @acc, @acc, 37
				elseif_arch x86
					rol @acc, 27
				end
				acc *= p_c
				movi @p_c, XXH_PRIME64_4
				acc += p_c
				src += 8
				rem -= 8
			end
			if rem >=u 4 then
				t0 = mem32[src]
				movi @p_c, XXH_PRIME64_1
				t0 *= p_c
				acc ~= t0
				if_arch aarch64
					ror @acc, @acc, 41
				elseif_arch x86
					rol @acc, 23
				end
				movi @p_c, XXH_PRIME64_2
				acc *= p_c
				movi @p_c, XXH_PRIME64_3
				acc += p_c
				src += 4
				rem -= 4
			end
			while rem >u 0 do
				t0 = mem8[src]
				movi @p_c, XXH_PRIME64_5
				t0 *= p_c
				acc ~= t0
				if_arch aarch64
					ror @acc, @acc, 53
				elseif_arch x86
					rol @acc, 11
				end
				movi @p_c, XXH_PRIME64_1
				acc *= p_c
				src += 1
				rem -= 1
			end
			a0 = acc
			invoke _xxh64_avalanche
		end
		ret
	end

// xxh64(arg0=src, arg1=len, arg2=seed) -> ret0=u64
xxh64:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc4: u64, orig_len: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, p_c @ abi.arg3
			let src @ abi.s0, rem @ abi.s1, acc1 @ abi.s2, acc2 @ abi.s3, acc3 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1
			let h64 @ abi.ret0

			src = a0
			rem = a1
			mem64[stack + frame.orig_len] = rem
			t0 = a2

			if rem >=u 32 then
				acc3 = t0
				movi @p_c, XXH_PRIME64_2
				acc2 = t0
				acc2 += p_c
				movi @p_c, XXH_PRIME64_1
				acc1 = acc2
				acc1 += p_c
				t1 = t0
				t1 -= p_c
				mem64[stack + frame.acc4] = t1

				while rem >=u 32 do
					t0 = mem64[src]
					movi @p_c, XXH_PRIME64_2
					t0 *= p_c
					acc1 += t0
					if_arch aarch64
						ror @acc1, @acc1, 33
					elseif_arch x86
						rol @acc1, 31
					end
					movi @p_c, XXH_PRIME64_1
					acc1 *= p_c

					t0 = mem64[src + 8]
					movi @p_c, XXH_PRIME64_2
					t0 *= p_c
					acc2 += t0
					if_arch aarch64
						ror @acc2, @acc2, 33
					elseif_arch x86
						rol @acc2, 31
					end
					movi @p_c, XXH_PRIME64_1
					acc2 *= p_c

					t0 = mem64[src + 16]
					movi @p_c, XXH_PRIME64_2
					t0 *= p_c
					acc3 += t0
					if_arch aarch64
						ror @acc3, @acc3, 33
					elseif_arch x86
						rol @acc3, 31
					end
					movi @p_c, XXH_PRIME64_1
					acc3 *= p_c

					t1 = mem64[stack + frame.acc4]
					t0 = mem64[src + 24]
					movi @p_c, XXH_PRIME64_2
					t0 *= p_c
					t1 += t0
					if_arch aarch64
						ror @t1, @t1, 33
					elseif_arch x86
						rol @t1, 31
					end
					movi @p_c, XXH_PRIME64_1
					t1 *= p_c
					mem64[stack + frame.acc4] = t1

					src += 32
					rem -= 32
				end

				t0 = acc1
				t1 = acc2
				p_c = acc3
				h64 = mem64[stack + frame.acc4]
				if_arch aarch64
					ror @t0, @t0, 63
					ror @t1, @t1, 57
					ror @p_c, @p_c, 52
					ror @h64, @h64, 46
				elseif_arch x86
					rol @t0, 1
					rol @t1, 7
					rol @p_c, 12
					rol @h64, 18
				end
				h64 += t0
				h64 += t1
				h64 += p_c

				a0 := h64
				a1 = acc1
				invoke _xxh64_merge_round
				a0 := h64
				a1 = acc2
				invoke _xxh64_merge_round
				a0 := h64
				a1 = acc3
				invoke _xxh64_merge_round
				a0 := h64
				a1 = mem64[stack + frame.acc4]
				invoke _xxh64_merge_round
			else
				movi @p_c, XXH_PRIME64_5
				h64 = t0
				h64 += p_c
			end

			t0 = mem64[stack + frame.orig_len]
			h64 += t0
			a0 := h64
			a1 = src
			a2 = rem
			invoke _xxh64_finalize
		end
		ret
	end

// xxh64_init(arg0=st, arg1=seed)
xxh64_init:
	do
		let st @ abi.arg0, seed @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = 0
		mem64[st + Xxh64State.total_len] = t0
		mem32[st + Xxh64State.buf_len] = t0:32
		mem32[st + Xxh64State._pad] = t0:32

		t0 = seed
		mem64[st + Xxh64State.acc3] = t0
		movi @t1, XXH_PRIME64_2
		t0 += t1
		mem64[st + Xxh64State.acc2] = t0
		movi @t1, XXH_PRIME64_1
		t0 += t1
		mem64[st + Xxh64State.acc1] = t0
		t0 = seed
		t0 -= t1
		mem64[st + Xxh64State.acc4] = t0
		ret
	end

// xxh64_update(arg0=st, arg1=src, arg2=len)
xxh64_update:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc4: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, p_c @ abi.arg3
			let st @ abi.s0, src @ abi.s1, rem @ abi.s2, blen @ abi.s3, acc1 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1

			st = a0
			src = a1
			rem = a2

			if rem ~= 0 then
				t0 = mem64[st + Xxh64State.total_len]
				t0 += rem
				mem64[st + Xxh64State.total_len] = t0

				blen = mem32[st + Xxh64State.buf_len]
				t0 = blen
				t0 += rem
				if t0 <u 32 then
					t0 = st
					t0 += Xxh64State.buf
					while rem >u 0 do
						t1 = mem8[src]
						mem8[t0 + blen] = t1
						blen += 1
						src += 1
						rem -= 1
					end
					mem32[st + Xxh64State.buf_len] = blen:32
				else
					if blen >u 0 then
						t0 = st
						t0 += Xxh64State.buf
						while blen <u 32 do
							t1 = mem8[src]
							mem8[t0 + blen] = t1
							blen += 1
							src += 1
							rem -= 1
						end
						acc1 = mem64[st + Xxh64State.acc1]
						t0 = mem64[st + Xxh64State.buf]
						movi @p_c, XXH_PRIME64_2
						t0 *= p_c
						acc1 += t0
						if_arch aarch64
							ror @acc1, @acc1, 33
						elseif_arch x86
							rol @acc1, 31
						end
						movi @p_c, XXH_PRIME64_1
						acc1 *= p_c
						mem64[st + Xxh64State.acc1] = acc1

						acc1 = mem64[st + Xxh64State.acc2]
						t0 = mem64[st + Xxh64State.buf + 8]
						movi @p_c, XXH_PRIME64_2
						t0 *= p_c
						acc1 += t0
						if_arch aarch64
							ror @acc1, @acc1, 33
						elseif_arch x86
							rol @acc1, 31
						end
						movi @p_c, XXH_PRIME64_1
						acc1 *= p_c
						mem64[st + Xxh64State.acc2] = acc1

						acc1 = mem64[st + Xxh64State.acc3]
						t0 = mem64[st + Xxh64State.buf + 16]
						movi @p_c, XXH_PRIME64_2
						t0 *= p_c
						acc1 += t0
						if_arch aarch64
							ror @acc1, @acc1, 33
						elseif_arch x86
							rol @acc1, 31
						end
						movi @p_c, XXH_PRIME64_1
						acc1 *= p_c
						mem64[st + Xxh64State.acc3] = acc1

						acc1 = mem64[st + Xxh64State.acc4]
						t0 = mem64[st + Xxh64State.buf + 24]
						movi @p_c, XXH_PRIME64_2
						t0 *= p_c
						acc1 += t0
						if_arch aarch64
							ror @acc1, @acc1, 33
						elseif_arch x86
							rol @acc1, 31
						end
						movi @p_c, XXH_PRIME64_1
						acc1 *= p_c
						mem64[st + Xxh64State.acc4] = acc1

						t0 = 0
						mem32[st + Xxh64State.buf_len] = t0:32
					end

					if rem >=u 32 then
						acc1 = mem64[st + Xxh64State.acc1]
						blen = mem64[st + Xxh64State.acc2]
						t1 = mem64[st + Xxh64State.acc4]
						mem64[stack + frame.acc4] = t1
						while rem >=u 32 do
							t0 = mem64[src]
							movi @p_c, XXH_PRIME64_2
							t0 *= p_c
							acc1 += t0
							if_arch aarch64
								ror @acc1, @acc1, 33
							elseif_arch x86
								rol @acc1, 31
							end
							movi @p_c, XXH_PRIME64_1
							acc1 *= p_c

							t0 = mem64[src + 8]
							movi @p_c, XXH_PRIME64_2
							t0 *= p_c
							blen += t0
							if_arch aarch64
								ror @blen, @blen, 33
							elseif_arch x86
								rol @blen, 31
							end
							movi @p_c, XXH_PRIME64_1
							blen *= p_c

							t1 = mem64[st + Xxh64State.acc3]
							t0 = mem64[src + 16]
							movi @p_c, XXH_PRIME64_2
							t0 *= p_c
							t1 += t0
							if_arch aarch64
								ror @t1, @t1, 33
							elseif_arch x86
								rol @t1, 31
							end
							movi @p_c, XXH_PRIME64_1
							t1 *= p_c
							mem64[st + Xxh64State.acc3] = t1

							t1 = mem64[stack + frame.acc4]
							t0 = mem64[src + 24]
							movi @p_c, XXH_PRIME64_2
							t0 *= p_c
							t1 += t0
							if_arch aarch64
								ror @t1, @t1, 33
							elseif_arch x86
								rol @t1, 31
							end
							movi @p_c, XXH_PRIME64_1
							t1 *= p_c
							mem64[stack + frame.acc4] = t1

							src += 32
							rem -= 32
						end
						mem64[st + Xxh64State.acc1] = acc1
						mem64[st + Xxh64State.acc2] = blen
						t1 = mem64[stack + frame.acc4]
						mem64[st + Xxh64State.acc4] = t1
					end

					blen = 0
					t0 = st
					t0 += Xxh64State.buf
					while rem >u 0 do
						t1 = mem8[src]
						mem8[t0 + blen] = t1
						blen += 1
						src += 1
						rem -= 1
					end
					mem32[st + Xxh64State.buf_len] = blen:32
				end
			end
		end
		ret
	end

// xxh64_finish(arg0=st) -> ret0=u64
xxh64_finish:
	do
		frame save abi.lr, abi.s0, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0
			let t0 @ abi.t0, t1 @ abi.t1
			let h64 @ abi.ret0

			st = a0
			t0 = mem64[st + Xxh64State.total_len]
			if t0 >=u 32 then
				a1 = mem64[st + Xxh64State.acc1]
				a2 = mem64[st + Xxh64State.acc2]
				a3 = mem64[st + Xxh64State.acc3]
				t1 = mem64[st + Xxh64State.acc4]
				if_arch aarch64
					ror @a1, @a1, 63
					ror @a2, @a2, 57
					ror @a3, @a3, 52
					ror @t1, @t1, 46
				elseif_arch x86
					rol @a1, 1
					rol @a2, 7
					rol @a3, 12
					rol @t1, 18
				end
				h64 = a1
				h64 += a2
				h64 += a3
				h64 += t1

				a0 := h64
				a1 = mem64[st + Xxh64State.acc1]
				invoke _xxh64_merge_round
				a0 := h64
				a1 = mem64[st + Xxh64State.acc2]
				invoke _xxh64_merge_round
				a0 := h64
				a1 = mem64[st + Xxh64State.acc3]
				invoke _xxh64_merge_round
				a0 := h64
				a1 = mem64[st + Xxh64State.acc4]
				invoke _xxh64_merge_round
			else
				h64 = mem64[st + Xxh64State.acc3]
				movi @t1, XXH_PRIME64_5
				h64 += t1
			end
			t0 = mem64[st + Xxh64State.total_len]
			h64 += t0

			a0 := h64
			t1 = st
			t1 += Xxh64State.buf
			a1 = t1
			a2 = mem32[st + Xxh64State.buf_len]
			invoke _xxh64_finalize
		end
		ret
	end

// ----------------------------------------------------------------------------
// XXH3 Shared Helpers
// ----------------------------------------------------------------------------

// _mul128(arg0=a, arg1=b) -> (ret0=lo, ret1=hi)
_mul128:
	do
		let a @ abi.arg0, b @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let lo @ abi.ret0, hi @ abi.ret1

		t0 = a
		t1 = b
		if_arch aarch64
			mul @lo, @t0, @t1
			umulh @hi, @t0, @t1
		elseif_arch x86
			mov rax, @t0
			mul @t1
		end
		ret
	end

// _mul128_fold64(arg0=a, arg1=b) -> ret0 = lo ^ hi
_mul128_fold64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let lo @ abi.ret0, hi @ abi.ret1

		t0 = a
		t1 = b
		if_arch aarch64
			mul @lo, @t0, @t1
			umulh @hi, @t0, @t1
		elseif_arch x86
			mov rax, @t0
			mul @t1
		end
		lo ~= hi
		ret
	end

// _xxh3_avalanche(arg0=h64) -> ret0=u64
_xxh3_avalanche:
	do
		let h_in @ abi.arg0, t0 @ abi.t0, p_c @ abi.t1
		let acc @ abi.ret0

		acc := h_in
		t0 = acc
		t0 >>= 37
		acc ~= t0
		movi @p_c, XXH_PRIME_MX1
		acc *= p_c
		t0 = acc
		t0 >>= 32
		acc ~= t0
		ret
	end

// _xxh3_rrmxmx(arg0=h64, arg1=len) -> ret0=u64
_xxh3_rrmxmx:
	do
		let h_in @ abi.arg0, len @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, p_c @ abi.arg2
		let acc @ abi.ret0

		acc := h_in
		t0 = acc
		t1 = acc
		if_arch aarch64
			ror @t0, @t0, 15
			ror @t1, @t1, 40
		elseif_arch x86
			rol @t0, 49
			rol @t1, 24
		end
		acc ~= t0
		acc ~= t1
		movi @p_c, XXH_PRIME_MX2
		acc *= p_c
		t0 = acc
		t0 >>= 35
		t0 += len
		acc ~= t0
		acc *= p_c
		t0 = acc
		t0 >>= 28
		acc ~= t0
		ret
	end

// _xxh3_mix16b(arg0=input, arg1=secret, arg2=seed) -> ret0=u64
_xxh3_mix16b:
	do
		let inp @ abi.arg0, sec @ abi.arg1, seed @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, a3 @ abi.arg3
		let lo @ abi.ret0, hi @ abi.ret1

		t0 = mem64[sec]
		t0 += seed
		a3 = mem64[inp]
		t0 ~= a3

		t1 = mem64[sec + 8]
		t1 -= seed
		a3 = mem64[inp + 8]
		t1 ~= a3

		if_arch aarch64
			mul @lo, @t0, @t1
			umulh @hi, @t0, @t1
		elseif_arch x86
			mov rax, @t0
			mul @t1
		end
		lo ~= hi
		ret
	end

// _xxh3_mix32b(arg0=acc_ptr[2], arg1=in1, arg2=in2, arg3=sec_and_seed_ptr[2])
_xxh3_mix32b:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let acc_p @ abi.s0, in1 @ abi.s1, in2 @ abi.s2, sec @ abi.s3, seed @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			acc_p = a0
			in1 = a1
			in2 = a2
			t0 = a3
			sec = mem64[t0]
			seed = mem64[t0 + 8]

			a0 = in1
			a1 = sec
			a2 = seed
			invoke _xxh3_mix16b
			t0 = mem64[acc_p]
			t0 += rv
			t1 = mem64[in2]
			a3 = mem64[in2 + 8]
			t1 += a3
			t0 ~= t1
			mem64[acc_p] = t0

			a0 = in2
			t1 = sec
			t1 += 16
			a1 = t1
			a2 = seed
			invoke _xxh3_mix16b
			t0 = mem64[acc_p + 8]
			t0 += rv
			t1 = mem64[in1]
			a3 = mem64[in1 + 8]
			t1 += a3
			t0 ~= t1
			mem64[acc_p + 8] = t0
		end
		ret
	end

// _xxh3_acc_512(arg0=acc_ptr, arg1=stripe, arg2=sec)
_xxh3_acc_512:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let acc_p @ abi.s0, stripe @ abi.s1, sec @ abi.s2
			let t0 @ abi.t0, t1 @ abi.t1

			acc_p = a0
			stripe = a1
			sec = a2

			// Pair 0 (lanes 0, 1)
			a0 = mem64[stripe]
			a1 = mem64[stripe + 8]
			t0 = mem64[sec]
			t1 = mem64[sec + 8]
			t0 ~= a0
			t1 ~= a1
			a2:32 = t0:32
			t0 >>= 32
			a2 *= t0
			a3 = mem64[acc_p]
			a3 += a1
			a3 += a2
			mem64[acc_p] = a3
			a2:32 = t1:32
			t1 >>= 32
			a2 *= t1
			a3 = mem64[acc_p + 8]
			a3 += a0
			a3 += a2
			mem64[acc_p + 8] = a3

			// Pair 1 (lanes 2, 3)
			a0 = mem64[stripe + 16]
			a1 = mem64[stripe + 24]
			t0 = mem64[sec + 16]
			t1 = mem64[sec + 24]
			t0 ~= a0
			t1 ~= a1
			a2:32 = t0:32
			t0 >>= 32
			a2 *= t0
			a3 = mem64[acc_p + 16]
			a3 += a1
			a3 += a2
			mem64[acc_p + 16] = a3
			a2:32 = t1:32
			t1 >>= 32
			a2 *= t1
			a3 = mem64[acc_p + 24]
			a3 += a0
			a3 += a2
			mem64[acc_p + 24] = a3

			// Pair 2 (lanes 4, 5)
			a0 = mem64[stripe + 32]
			a1 = mem64[stripe + 40]
			t0 = mem64[sec + 32]
			t1 = mem64[sec + 40]
			t0 ~= a0
			t1 ~= a1
			a2:32 = t0:32
			t0 >>= 32
			a2 *= t0
			a3 = mem64[acc_p + 32]
			a3 += a1
			a3 += a2
			mem64[acc_p + 32] = a3
			a2:32 = t1:32
			t1 >>= 32
			a2 *= t1
			a3 = mem64[acc_p + 40]
			a3 += a0
			a3 += a2
			mem64[acc_p + 40] = a3

			// Pair 3 (lanes 6, 7)
			a0 = mem64[stripe + 48]
			a1 = mem64[stripe + 56]
			t0 = mem64[sec + 48]
			t1 = mem64[sec + 56]
			t0 ~= a0
			t1 ~= a1
			a2:32 = t0:32
			t0 >>= 32
			a2 *= t0
			a3 = mem64[acc_p + 48]
			a3 += a1
			a3 += a2
			mem64[acc_p + 48] = a3
			a2:32 = t1:32
			t1 >>= 32
			a2 *= t1
			a3 = mem64[acc_p + 56]
			a3 += a0
			a3 += a2
			mem64[acc_p + 56] = a3
		end
		ret
	end

// _xxh3_scramble_acc(arg0=acc_ptr, arg1=sec)
_xxh3_scramble_acc:
	do
		let acc_p @ abi.arg0, sec @ abi.arg1
		let idx @ abi.arg2, p_c @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		idx = 0
		movi @p_c, XXH_PRIME32_1
		while idx <u 8 do
			t0 = mem64[acc_p + idx * 8]
			t1 = t0
			t1 >>= 47
			t0 ~= t1
			t1 = mem64[sec + idx * 8]
			t0 ~= t1
			t0 *= p_c
			mem64[acc_p + idx * 8] = t0
			idx += 1
		end
		ret
	end

// _xxh3_merge_accs(arg0=acc_ptr, arg1=sec, arg2=start) -> ret0=u64
_xxh3_merge_accs:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let acc_p @ abi.s0, sec @ abi.s1, res @ abi.s2, idx @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0, hi @ abi.ret1

			acc_p = a0
			sec = a1
			res = a2
			idx = 0
			while idx <u 4 do
				t1 = idx
				t1 <<= 4
				t0 = mem64[acc_p + t1]
				a0 = mem64[sec + t1]
				a0 ~= t0

				t1 += 8
				t0 = mem64[acc_p + t1]
				a1 = mem64[sec + t1]
				a1 ~= t0

				t0 := a0
				t1 := a1
				if_arch aarch64
					mul @rv, @t0, @t1
					umulh @hi, @t0, @t1
				elseif_arch x86
					mov rax, @t0
					mul @t1
				end
				rv ~= hi
				res += rv
				idx += 1
			end
			a0 = res
			invoke _xxh3_avalanche
		end
		ret
	end

// _xxh3_init_custom_secret(arg0=dst192, arg1=seed)
_xxh3_init_custom_secret:
	do
		let dst @ abi.arg0, seed @ abi.arg1
		let ksec @ abi.arg2, off @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		addr @ksec, _xxh3_ksecret
		off = 0
		while off <u 192 do
			t0 = mem64[ksec + off]
			t0 += seed
			mem64[dst + off] = t0
			off += 8
			t1 = mem64[ksec + off]
			t1 -= seed
			mem64[dst + off] = t1
			off += 8
		end
		ret
	end

// _xxh3_hash_long_loop(arg0=acc_ptr, arg1=src, arg2=len, arg3=sec192)
_xxh3_hash_long_loop:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig_src: u64, orig_len: u64, orig_sec: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let acc_p @ abi.s0, cur_src @ abi.s1, cur_sec @ abi.s2, s_cnt @ abi.s3, nb_blk @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1

			acc_p = a0
			cur_src = a1
			mem64[stack + frame.orig_src] = a1
			mem64[stack + frame.orig_len] = a2
			cur_sec = a3
			mem64[stack + frame.orig_sec] = a3

			// Initialize acc[0..7] from _xxh3_init_acc
			addr @t0, _xxh3_init_acc
			t1 = mem64[t0]
			mem64[acc_p] = t1
			t1 = mem64[t0 + 8]
			mem64[acc_p + 8] = t1
			t1 = mem64[t0 + 16]
			mem64[acc_p + 16] = t1
			t1 = mem64[t0 + 24]
			mem64[acc_p + 24] = t1
			t1 = mem64[t0 + 32]
			mem64[acc_p + 32] = t1
			t1 = mem64[t0 + 40]
			mem64[acc_p + 40] = t1
			t1 = mem64[t0 + 48]
			mem64[acc_p + 48] = t1
			t1 = mem64[t0 + 56]
			mem64[acc_p + 56] = t1

			nb_blk = a2
			nb_blk -= 1
			nb_blk >>= 10

			while nb_blk >u 0 do
				s_cnt = 16
				while s_cnt >u 0 do
					// Pair 0 (lanes 0, 1)
					a0 = mem64[cur_src]
					a1 = mem64[cur_src + 8]
					t0 = mem64[cur_sec]
					t1 = mem64[cur_sec + 8]
					t0 ~= a0
					t1 ~= a1
					a2:32 = t0:32
					t0 >>= 32
					a2 *= t0
					a3 = mem64[acc_p]
					a3 += a1
					a3 += a2
					mem64[acc_p] = a3
					a2:32 = t1:32
					t1 >>= 32
					a2 *= t1
					a3 = mem64[acc_p + 8]
					a3 += a0
					a3 += a2
					mem64[acc_p + 8] = a3

					// Pair 1 (lanes 2, 3)
					a0 = mem64[cur_src + 16]
					a1 = mem64[cur_src + 24]
					t0 = mem64[cur_sec + 16]
					t1 = mem64[cur_sec + 24]
					t0 ~= a0
					t1 ~= a1
					a2:32 = t0:32
					t0 >>= 32
					a2 *= t0
					a3 = mem64[acc_p + 16]
					a3 += a1
					a3 += a2
					mem64[acc_p + 16] = a3
					a2:32 = t1:32
					t1 >>= 32
					a2 *= t1
					a3 = mem64[acc_p + 24]
					a3 += a0
					a3 += a2
					mem64[acc_p + 24] = a3

					// Pair 2 (lanes 4, 5)
					a0 = mem64[cur_src + 32]
					a1 = mem64[cur_src + 40]
					t0 = mem64[cur_sec + 32]
					t1 = mem64[cur_sec + 40]
					t0 ~= a0
					t1 ~= a1
					a2:32 = t0:32
					t0 >>= 32
					a2 *= t0
					a3 = mem64[acc_p + 32]
					a3 += a1
					a3 += a2
					mem64[acc_p + 32] = a3
					a2:32 = t1:32
					t1 >>= 32
					a2 *= t1
					a3 = mem64[acc_p + 40]
					a3 += a0
					a3 += a2
					mem64[acc_p + 40] = a3

					// Pair 3 (lanes 6, 7)
					a0 = mem64[cur_src + 48]
					a1 = mem64[cur_src + 56]
					t0 = mem64[cur_sec + 48]
					t1 = mem64[cur_sec + 56]
					t0 ~= a0
					t1 ~= a1
					a2:32 = t0:32
					t0 >>= 32
					a2 *= t0
					a3 = mem64[acc_p + 48]
					a3 += a1
					a3 += a2
					mem64[acc_p + 48] = a3
					a2:32 = t1:32
					t1 >>= 32
					a2 *= t1
					a3 = mem64[acc_p + 56]
					a3 += a0
					a3 += a2
					mem64[acc_p + 56] = a3

					cur_src += 64
					cur_sec += 8
					s_cnt -= 1
				end

				// cur_sec is now sec + 128
				a0 = acc_p
				a1 = cur_sec
				invoke _xxh3_scramble_acc
				cur_sec -= 128
				nb_blk -= 1
			end

			s_cnt = mem64[stack + frame.orig_len]
			s_cnt -= 1
			s_cnt &= 1023
			s_cnt >>= 6
			while s_cnt >u 0 do
				a0 = acc_p
				a1 = cur_src
				a2 = cur_sec
				invoke _xxh3_acc_512
				cur_src += 64
				cur_sec += 8
				s_cnt -= 1
			end

			a0 = acc_p
			t0 = mem64[stack + frame.orig_src]
			t1 = mem64[stack + frame.orig_len]
			t0 += t1
			t0 -= 64
			a1 = t0
			t0 = mem64[stack + frame.orig_sec]
			t0 += 121
			a2 = t0
			invoke _xxh3_acc_512
		end
		ret
	end

// ----------------------------------------------------------------------------
// XXH3 64-bit
// ----------------------------------------------------------------------------

// xxh3_64(arg0=src, arg1=len) -> ret0=u64
xxh3_64:
	do
		let a2 @ abi.arg2
		a2 = 0
		tail_invoke xxh3_64_seed
	end

// xxh3_64_seed(arg0=src, arg1=len, arg2=seed) -> ret0=u64
xxh3_64_seed:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: u64[8], csec: u8[192], rounds: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, len @ abi.s1, seed @ abi.s2, sec @ abi.s3, acc @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0, hi @ abi.ret1

			src = a0
			len = a1
			seed = a2
			addr @sec, _xxh3_ksecret

			if len <=u 16 then
				if len >u 8 then
					// 9..16
					t0 = mem64[sec + 24]
					t1 = mem64[sec + 32]
					t0 ~= t1
					t0 += seed
					t1 = mem64[src]
					t0 ~= t1
					acc = t0

					t0 = mem64[sec + 40]
					t1 = mem64[sec + 48]
					t0 ~= t1
					t0 -= seed
					t1 = src
					t1 += len
					t1 -= 8
					t1 = mem64[t1]
					t0 ~= t1
					mem64[stack + frame.rounds] = t0

					a0 = acc
					a1 = t0
					invoke _mul128_fold64

					if_arch aarch64
						rev @acc, @acc
					elseif_arch x86
						bswap @acc
					end
					acc += len
					t0 = mem64[stack + frame.rounds]
					acc += t0
					acc += rv
					a0 = acc
					invoke _xxh3_avalanche
				elseif len >=u 4 then
					// 4..8
					t0:32 = seed:32
					if_arch aarch64
						rev @t0:32, @t0:32
					elseif_arch x86
						bswap @t0:32
					end
					t0 <<= 32
					seed ~= t0

					t0 = mem32[src]
					t0 <<= 32
					t1 = src
					t1 += len
					t1 -= 4
					acc = mem32[t1]
					acc += t0

					t0 = mem64[sec + 8]
					t1 = mem64[sec + 16]
					t0 ~= t1
					t0 -= seed
					acc ~= t0

					a0 = acc
					a1 = len
					invoke _xxh3_rrmxmx
				elseif len >u 0 then
					// 1..3
					t0 = mem8[src]
					t0 <<= 16
					t1 = len
					t1 >>= 1
					acc = mem8[src + t1]
					acc <<= 24
					acc |= t0
					t1 = len
					t1 -= 1
					t0 = mem8[src + t1]
					acc |= t0
					t0 = len
					t0 <<= 8
					acc |= t0

					t0 = mem32[sec]
					t1 = mem32[sec + 4]
					t0:32 ~= t1:32
					t0 += seed
					acc ~= t0
					a0 = acc
					invoke _xxh64_avalanche
				else
					// len == 0
					t0 = mem64[sec + 56]
					t1 = mem64[sec + 64]
					t0 ~= t1
					t0 ~= seed
					a0 = t0
					invoke _xxh64_avalanche
				end
			elseif len <=u 128 then
				// 17..128
				movi @t0, XXH_PRIME64_1
				acc = len
				acc *= t0
				if len >u 32 then
					if len >u 64 then
						if len >u 96 then
							t0 = src
							t0 += 48
							a0 = t0
							t0 = sec
							t0 += 96
							a1 = t0
							a2 = seed
							invoke _xxh3_mix16b
							acc += rv

							t0 = src
							t0 += len
							t0 -= 64
							a0 = t0
							t0 = sec
							t0 += 112
							a1 = t0
							a2 = seed
							invoke _xxh3_mix16b
							acc += rv
						end
						t0 = src
						t0 += 32
						a0 = t0
						t0 = sec
						t0 += 64
						a1 = t0
						a2 = seed
						invoke _xxh3_mix16b
						acc += rv

						t0 = src
						t0 += len
						t0 -= 48
						a0 = t0
						t0 = sec
						t0 += 80
						a1 = t0
						a2 = seed
						invoke _xxh3_mix16b
						acc += rv
					end
					t0 = src
					t0 += 16
					a0 = t0
					t0 = sec
					t0 += 32
					a1 = t0
					a2 = seed
					invoke _xxh3_mix16b
					acc += rv

					t0 = src
					t0 += len
					t0 -= 32
					a0 = t0
					t0 = sec
					t0 += 48
					a1 = t0
					a2 = seed
					invoke _xxh3_mix16b
					acc += rv
				end
				a0 = src
				a1 = sec
				a2 = seed
				invoke _xxh3_mix16b
				acc += rv

				t0 = src
				t0 += len
				t0 -= 16
				a0 = t0
				t0 = sec
				t0 += 16
				a1 = t0
				a2 = seed
				invoke _xxh3_mix16b
				acc += rv

				a0 = acc
				invoke _xxh3_avalanche
			elseif len <=u 240 then
				// 129..240
				movi @t0, XXH_PRIME64_1
				acc = len
				acc *= t0
				t0 = 0
				mem64[stack + frame.rounds] = t0
				while t0 <u 8 do
					t1 = t0
					t1 <<= 4
					a0 = src
					a0 += t1
					a1 = sec
					a1 += t1
					t0 = mem64[a1]
					t0 += seed
					a3 = mem64[a0]
					t0 ~= a3
					t1 = mem64[a1 + 8]
					t1 -= seed
					a3 = mem64[a0 + 8]
					t1 ~= a3
					if_arch aarch64
						mul @rv, @t0, @t1
						umulh @hi, @t0, @t1
					elseif_arch x86
						mov rax, @t0
						mul @t1
					end
					rv ~= hi
					acc += rv
					t0 = mem64[stack + frame.rounds]
					t0 += 1
					mem64[stack + frame.rounds] = t0
				end
				a0 = acc
				invoke _xxh3_avalanche
				acc = rv

				t0 = mem64[stack + frame.rounds]
				t1 = len
				t1 >>= 4
				while t0 <u t1 do
					t1 = t0
					t1 <<= 4
					a0 = src
					a0 += t1
					t1 = t0
					t1 -= 8
					t1 <<= 4
					t1 += 3
					a1 = sec
					a1 += t1
					t0 = mem64[a1]
					t0 += seed
					a3 = mem64[a0]
					t0 ~= a3
					t1 = mem64[a1 + 8]
					t1 -= seed
					a3 = mem64[a0 + 8]
					t1 ~= a3
					if_arch aarch64
						mul @rv, @t0, @t1
						umulh @hi, @t0, @t1
					elseif_arch x86
						mov rax, @t0
						mul @t1
					end
					rv ~= hi
					acc += rv
					t0 = mem64[stack + frame.rounds]
					t0 += 1
					mem64[stack + frame.rounds] = t0
					t1 = len
					t1 >>= 4
				end

				t0 = src
				t0 += len
				t0 -= 16
				a0 = t0
				t0 = sec
				t0 += 119
				a1 = t0
				a2 = seed
				invoke _xxh3_mix16b
				acc += rv

				a0 = acc
				invoke _xxh3_avalanche
			else
				// > 240
				if seed ~= 0 then
					addr_stack @t0, frame.csec
					a0 = t0
					a1 = seed
					invoke _xxh3_init_custom_secret
					addr_stack @sec, frame.csec
				end
				addr_stack @t0, frame.acc
				a0 = t0
				a1 = src
				a2 = len
				a3 = sec
				invoke _xxh3_hash_long_loop

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 11
				a1 = t1
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				a2 = t1
				invoke _xxh3_merge_accs
			end
		end
		ret
	end

// ----------------------------------------------------------------------------
// XXH3 128-bit
// ----------------------------------------------------------------------------

// xxh3_128(arg0=src, arg1=len, arg2=out16)
xxh3_128:
	do
		let a2 @ abi.arg2, a3 @ abi.arg3
		a3 = a2
		a2 = 0
		tail_invoke xxh3_128_seed
	end

// xxh3_128_seed(arg0=src, arg1=len, arg2=seed, arg3=out16)
xxh3_128_seed:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: u64[8], csec: u8[192], pair: u64[2], sec_seed: u64[2], rounds: u64, tmp: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, len @ abi.s1, seed @ abi.s2, out_p @ abi.s3, sec @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0, rv1 @ abi.ret1

			src = a0
			len = a1
			seed = a2
			out_p = a3
			addr @sec, _xxh3_ksecret

			if len <=u 16 then
				if len >u 8 then
					// 9..16
					t0 = mem64[sec + 32]
					t1 = mem64[sec + 40]
					t0 ~= t1
					t0 -= seed
					t1 = mem64[src]
					t0 ~= t1
					t1 = src
					t1 += len
					t1 -= 8
					t1 = mem64[t1]
					mem64[stack + frame.tmp] = t1
					t0 ~= t1
					a0 = t0
					movi @t1, XXH_PRIME64_1
					a1 = t1
					invoke _mul128
					t0 = len
					t0 -= 1
					t0 <<= 54
					t0 += rv0
					mem64[stack + frame.pair] = t0

					t0 = mem64[sec + 48]
					t1 = mem64[sec + 56]
					t0 ~= t1
					t0 += seed
					t1 = mem64[stack + frame.tmp]
					t1 ~= t0
					t0:32 = t1:32
					movi @a0, XXH_PRIME32_2 - 1
					t0 *= a0
					t0 += t1
					t0 += rv1
					mem64[stack + frame.pair + 8] = t0

					t1 = t0
					if_arch aarch64
						rev @t1, @t1
					elseif_arch x86
						bswap @t1
					end
					t0 = mem64[stack + frame.pair]
					t0 ~= t1

					a0 = t0
					movi @t1, XXH_PRIME64_2
					a1 = t1
					invoke _mul128
					mem64[stack + frame.pair] = rv0
					t0 = mem64[stack + frame.pair + 8]
					movi @t1, XXH_PRIME64_2
					t0 *= t1
					t0 += rv1
					mem64[stack + frame.pair + 8] = t0

					a0 = mem64[stack + frame.pair]
					invoke _xxh3_avalanche
					mem64[out_p] = rv0
					a0 = mem64[stack + frame.pair + 8]
					invoke _xxh3_avalanche
					mem64[out_p + 8] = rv0
				elseif len >=u 4 then
					// 4..8
					t0:32 = seed:32
					if_arch aarch64
						rev @t0:32, @t0:32
					elseif_arch x86
						bswap @t0:32
					end
					t0 <<= 32
					seed ~= t0

					t0 = mem32[src]
					t1 = src
					t1 += len
					t1 -= 4
					t1 = mem32[t1]
					t1 <<= 32
					t0 += t1
					t1 = mem64[sec + 16]
					a0 = mem64[sec + 24]
					t1 ~= a0
					t1 += seed
					t0 ~= t1

					a0 = t0
					t1 = len
					t1 <<= 2
					movi @a1, XXH_PRIME64_1
					a1 += t1
					invoke _mul128
					t0 = rv0
					t1 = rv1
					a0 = t0
					a0 <<= 1
					t1 += a0
					a0 = t1
					a0 >>= 3
					t0 ~= a0

					a0 = t0
					a0 >>= 35
					t0 ~= a0
					movi @a0, XXH_PRIME_MX2
					t0 *= a0
					a0 = t0
					a0 >>= 28
					t0 ~= a0
					mem64[out_p] = t0

					a0 = t1
					invoke _xxh3_avalanche
					mem64[out_p + 8] = rv0
				elseif len >u 0 then
					// 1..3
					t0 = mem8[src]
					t0 <<= 16
					t1 = len
					t1 >>= 1
					a0 = mem8[src + t1]
					a0 <<= 24
					a0 |= t0
					t1 = len
					t1 -= 1
					t0 = mem8[src + t1]
					a0 |= t0
					t0 = len
					t0 <<= 8
					a0 |= t0
					mem64[stack + frame.tmp] = a0

					t0 = mem32[sec]
					t1 = mem32[sec + 4]
					t0:32 ~= t1:32
					t0 += seed
					a0 ~= t0
					invoke _xxh64_avalanche
					mem64[out_p] = rv0

					t0 = mem64[stack + frame.tmp]
					if_arch aarch64
						rev @t0:32, @t0:32
						ror @t0:32, @t0:32, 19
					elseif_arch x86
						bswap @t0:32
						rol @t0:32, 13
					end
					t1 = mem32[sec + 8]
					a1 = mem32[sec + 12]
					t1:32 ~= a1:32
					t1 -= seed
					t0 ~= t1
					a0 = t0
					invoke _xxh64_avalanche
					mem64[out_p + 8] = rv0
				else
					// len == 0
					t0 = mem64[sec + 64]
					t1 = mem64[sec + 72]
					t0 ~= t1
					t0 ~= seed
					a0 = t0
					invoke _xxh64_avalanche
					mem64[out_p] = rv0

					t0 = mem64[sec + 80]
					t1 = mem64[sec + 88]
					t0 ~= t1
					t0 ~= seed
					a0 = t0
					invoke _xxh64_avalanche
					mem64[out_p + 8] = rv0
				end
			elseif len <=u 128 then
				// 17..128
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				mem64[stack + frame.pair] = t1
				t0 = 0
				mem64[stack + frame.pair + 8] = t0
				mem64[stack + frame.sec_seed + 8] = seed

				if len >u 32 then
					if len >u 64 then
						if len >u 96 then
							t0 = sec
							t0 += 96
							mem64[stack + frame.sec_seed] = t0
							addr_stack @t0, frame.pair
							a0 = t0
							t0 = src
							t0 += 48
							a1 = t0
							t0 = src
							t0 += len
							t0 -= 64
							a2 = t0
							addr_stack @t0, frame.sec_seed
							a3 = t0
							invoke _xxh3_mix32b
						end
						t0 = sec
						t0 += 64
						mem64[stack + frame.sec_seed] = t0
						addr_stack @t0, frame.pair
						a0 = t0
						t0 = src
						t0 += 32
						a1 = t0
						t0 = src
						t0 += len
						t0 -= 48
						a2 = t0
						addr_stack @t0, frame.sec_seed
						a3 = t0
						invoke _xxh3_mix32b
					end
					t0 = sec
					t0 += 32
					mem64[stack + frame.sec_seed] = t0
					addr_stack @t0, frame.pair
					a0 = t0
					t0 = src
					t0 += 16
					a1 = t0
					t0 = src
					t0 += len
					t0 -= 32
					a2 = t0
					addr_stack @t0, frame.sec_seed
					a3 = t0
					invoke _xxh3_mix32b
				end
				mem64[stack + frame.sec_seed] = sec
				addr_stack @t0, frame.pair
				a0 = t0
				a1 = src
				t0 = src
				t0 += len
				t0 -= 16
				a2 = t0
				addr_stack @t0, frame.sec_seed
				a3 = t0
				invoke _xxh3_mix32b

				t0 = mem64[stack + frame.pair]
				t1 = mem64[stack + frame.pair + 8]
				a0 = t0
				a0 += t1
				invoke _xxh3_avalanche
				mem64[out_p] = rv0

				t0 = mem64[stack + frame.pair]
				movi @t1, XXH_PRIME64_1
				t0 *= t1
				a0 = t0
				t0 = mem64[stack + frame.pair + 8]
				movi @t1, XXH_PRIME64_4
				t0 *= t1
				a0 += t0
				t0 = len
				t0 -= seed
				movi @t1, XXH_PRIME64_2
				t0 *= t1
				a0 += t0
				invoke _xxh3_avalanche
				t0 = 0
				t0 -= rv0
				mem64[out_p + 8] = t0
			elseif len <=u 240 then
				// 129..240
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				mem64[stack + frame.pair] = t1
				t0 = 0
				mem64[stack + frame.pair + 8] = t0
				mem64[stack + frame.sec_seed + 8] = seed
				mem64[stack + frame.rounds] = t0

				while t0 <u 4 do
					t1 = t0
					t1 <<= 5
					t0 = sec
					t0 += t1
					mem64[stack + frame.sec_seed] = t0
					addr_stack @t0, frame.pair
					a0 = t0
					a1 = src
					a1 += t1
					a2 = a1
					a2 += 16
					addr_stack @t0, frame.sec_seed
					a3 = t0
					invoke _xxh3_mix32b
					t0 = mem64[stack + frame.rounds]
					t0 += 1
					mem64[stack + frame.rounds] = t0
				end

				a0 = mem64[stack + frame.pair]
				invoke _xxh3_avalanche
				mem64[stack + frame.pair] = rv0
				a0 = mem64[stack + frame.pair + 8]
				invoke _xxh3_avalanche
				mem64[stack + frame.pair + 8] = rv0

				t0 = mem64[stack + frame.rounds]
				t1 = len
				t1 >>= 5
				while t0 <u t1 do
					t1 = t0
					t1 -= 4
					t1 <<= 5
					t1 += 3
					t1 += sec
					mem64[stack + frame.sec_seed] = t1
					t1 = t0
					t1 <<= 5
					addr_stack @t0, frame.pair
					a0 = t0
					a1 = src
					a1 += t1
					a2 = a1
					a2 += 16
					addr_stack @t0, frame.sec_seed
					a3 = t0
					invoke _xxh3_mix32b
					t0 = mem64[stack + frame.rounds]
					t0 += 1
					mem64[stack + frame.rounds] = t0
					t1 = len
					t1 >>= 5
				end

				t0 = sec
				t0 += 103
				mem64[stack + frame.sec_seed] = t0
				t0 = 0
				t0 -= seed
				mem64[stack + frame.sec_seed + 8] = t0
				addr_stack @t0, frame.pair
				a0 = t0
				t0 = src
				t0 += len
				t0 -= 16
				a1 = t0
				t0 = src
				t0 += len
				t0 -= 32
				a2 = t0
				addr_stack @t0, frame.sec_seed
				a3 = t0
				invoke _xxh3_mix32b

				t0 = mem64[stack + frame.pair]
				t1 = mem64[stack + frame.pair + 8]
				a0 = t0
				a0 += t1
				invoke _xxh3_avalanche
				mem64[out_p] = rv0

				t0 = mem64[stack + frame.pair]
				movi @t1, XXH_PRIME64_1
				t0 *= t1
				a0 = t0
				t0 = mem64[stack + frame.pair + 8]
				movi @t1, XXH_PRIME64_4
				t0 *= t1
				a0 += t0
				t0 = len
				t0 -= seed
				movi @t1, XXH_PRIME64_2
				t0 *= t1
				a0 += t0
				invoke _xxh3_avalanche
				t0 = 0
				t0 -= rv0
				mem64[out_p + 8] = t0
			else
				// > 240
				if seed ~= 0 then
					addr_stack @t0, frame.csec
					a0 = t0
					a1 = seed
					invoke _xxh3_init_custom_secret
					addr_stack @sec, frame.csec
				end
				addr_stack @t0, frame.acc
				a0 = t0
				a1 = src
				a2 = len
				a3 = sec
				invoke _xxh3_hash_long_loop

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 11
				a1 = t1
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				a2 = t1
				invoke _xxh3_merge_accs
				mem64[out_p] = rv0

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 117
				a1 = t1
				movi @t0, XXH_PRIME64_2
				t1 = len
				t1 *= t0
				t1 = ~t1
				a2 = t1
				invoke _xxh3_merge_accs
				mem64[out_p + 8] = rv0
			end
		end
		ret
	end
end

// ============================================================================
// Opt-In x86-64 AVX2 Acceleration (requires=avx2, uses only ymm0..ymm5)
// ============================================================================

if_arch x86_64
	contract _xxh3_hash_long_loop_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 16
		stack_net 0
	end

	contract xxh3_64_avx2
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 640
		stack_net 0
	end

	contract xxh3_64_seed_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 640
		stack_net 0
	end

	contract xxh3_128_avx2
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, ymm0..ymm5, flags
		stack_max 640
		stack_net 0
	end

	region text_avx2, exec, align=32, requires=avx2, allow_simd

	// _xxh3_hash_long_loop_avx2(arg0=acc_ptr, arg1=src, arg2=len, arg3=sec192)
	// Uses only ymm0..ymm5 (caller-saved on both sysv_x64 and win64_x64).
	_xxh3_hash_long_loop_avx2:
		push rbx
		if_abi win64_x64
			mov r10, rcx
			mov rbx, rdx
			mov rdx, r8
			mov r8, rbx
		else
			mov r10, rdi
			mov rbx, rsi
			mov r9, rcx
			mov r8, rbx
		end

		lea rax, [rel _xxh3_init_acc]
		vmovdqu ymm0, ymmword [rax]
		vmovdqu ymm1, ymmword [rax + 32]

		lea rcx, [rdx - 1]
		shr rcx, 10
		test rcx, rcx
		jz .avx2_tail_stripes

	.avx2_block_lp:
		mov r11, r9
		mov eax, 16
	.avx2_stripe_lp:
		vmovdqu ymm2, ymmword [r8]
		vpxor ymm3, ymm2, ymmword [r11]
		vpshufd ymm5, ymm2, 0x4E
		vpsrlq ymm4, ymm3, 32
		vpmuludq ymm4, ymm3, ymm4
		vpaddq ymm0, ymm0, ymm5
		vpaddq ymm0, ymm0, ymm4

		vmovdqu ymm2, ymmword [r8 + 32]
		vpxor ymm3, ymm2, ymmword [r11 + 32]
		vpshufd ymm5, ymm2, 0x4E
		vpsrlq ymm4, ymm3, 32
		vpmuludq ymm4, ymm3, ymm4
		vpaddq ymm1, ymm1, ymm5
		vpaddq ymm1, ymm1, ymm4

		add r8, 64
		add r11, 8
		dec eax
		jnz .avx2_stripe_lp

		// r11 == sec + 128; AVX2 scrambleAcc
		mov eax, XXH_PRIME32_1
		vmovd xmm5, eax
		vpbroadcastd ymm5, xmm5

		vpsrlq ymm2, ymm0, 47
		vpxor ymm0, ymm0, ymm2
		vpxor ymm0, ymm0, ymmword [r11]
		vpsrlq ymm2, ymm0, 32
		vpmuludq ymm0, ymm0, ymm5
		vpmuludq ymm2, ymm2, ymm5
		vpsllq ymm2, ymm2, 32
		vpaddq ymm0, ymm0, ymm2

		vpsrlq ymm2, ymm1, 47
		vpxor ymm1, ymm1, ymm2
		vpxor ymm1, ymm1, ymmword [r11 + 32]
		vpsrlq ymm2, ymm1, 32
		vpmuludq ymm1, ymm1, ymm5
		vpmuludq ymm2, ymm2, ymm5
		vpsllq ymm2, ymm2, 32
		vpaddq ymm1, ymm1, ymm2

		dec rcx
		jnz .avx2_block_lp

	.avx2_tail_stripes:
		lea rcx, [rdx - 1]
		and rcx, 1023
		shr rcx, 6
		test rcx, rcx
		jz .avx2_last_stripe
		mov r11, r9
	.avx2_tail_lp:
		vmovdqu ymm2, ymmword [r8]
		vpxor ymm3, ymm2, ymmword [r11]
		vpshufd ymm5, ymm2, 0x4E
		vpsrlq ymm4, ymm3, 32
		vpmuludq ymm4, ymm3, ymm4
		vpaddq ymm0, ymm0, ymm5
		vpaddq ymm0, ymm0, ymm4

		vmovdqu ymm2, ymmword [r8 + 32]
		vpxor ymm3, ymm2, ymmword [r11 + 32]
		vpshufd ymm5, ymm2, 0x4E
		vpsrlq ymm4, ymm3, 32
		vpmuludq ymm4, ymm3, ymm4
		vpaddq ymm1, ymm1, ymm5
		vpaddq ymm1, ymm1, ymm4

		add r8, 64
		add r11, 8
		dec rcx
		jnz .avx2_tail_lp

	.avx2_last_stripe:
		lea r8, [rbx + rdx - 64]
		lea r11, [r9 + 121]

		vmovdqu ymm2, ymmword [r8]
		vpxor ymm3, ymm2, ymmword [r11]
		vpshufd ymm5, ymm2, 0x4E
		vpsrlq ymm4, ymm3, 32
		vpmuludq ymm4, ymm3, ymm4
		vpaddq ymm0, ymm0, ymm5
		vpaddq ymm0, ymm0, ymm4

		vmovdqu ymm2, ymmword [r8 + 32]
		vpxor ymm3, ymm2, ymmword [r11 + 32]
		vpshufd ymm5, ymm2, 0x4E
		vpsrlq ymm4, ymm3, 32
		vpmuludq ymm4, ymm3, ymm4
		vpaddq ymm1, ymm1, ymm5
		vpaddq ymm1, ymm1, ymm4

		vmovdqu ymmword [r10], ymm0
		vmovdqu ymmword [r10 + 32], ymm1
		vzeroupper
		pop rbx
		ret

		// xxh3_64_avx2(arg0=src, arg1=len) -> ret0=u64
	xxh3_64_avx2:
		do
			let a2 @ abi.arg2
			a2 = 0
			tail_invoke xxh3_64_seed_avx2
		end

	// xxh3_64_seed_avx2(arg0=src, arg1=len, arg2=seed) -> ret0=u64
	xxh3_64_seed_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if a1 <=u 240 then
				tail_invoke xxh3_64_seed
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(acc: u64[8], csec: u8[192]), align 16
				let src @ abi.s0, len @ abi.s1, seed @ abi.s2, sec @ abi.s3
				let t0 @ abi.t0, t1 @ abi.t1

				src = a0
				len = a1
				seed = a2
				addr @sec, _xxh3_ksecret
				if seed ~= 0 then
					addr_stack @t0, frame.csec
					a0 = t0
					a1 = seed
					invoke _xxh3_init_custom_secret
					addr_stack @sec, frame.csec
				end
				addr_stack @t0, frame.acc
				a0 = t0
				a1 = src
				a2 = len
				a3 = sec
				invoke _xxh3_hash_long_loop_avx2

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 11
				a1 = t1
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				a2 = t1
				invoke _xxh3_merge_accs
			end
			ret
		end

	// xxh3_128_avx2(arg0=src, arg1=len, arg2=out16)
	xxh3_128_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if a1 <=u 240 then
				tail_invoke xxh3_128
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(acc: u64[8]), align 16
				let src @ abi.s0, len @ abi.s1, out_p @ abi.s2, sec @ abi.s3
				let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0

				src = a0
				len = a1
				out_p = a2
				addr @sec, _xxh3_ksecret
				addr_stack @t0, frame.acc
				a0 = t0
				a1 = src
				a2 = len
				a3 = sec
				invoke _xxh3_hash_long_loop_avx2

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 11
				a1 = t1
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				a2 = t1
				invoke _xxh3_merge_accs
				mem64[out_p] = rv0

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 117
				a1 = t1
				movi @t0, XXH_PRIME64_2
				t1 = len
				t1 *= t0
				t1 = ~t1
				a2 = t1
				invoke _xxh3_merge_accs
				mem64[out_p + 8] = rv0
			end
			ret
		end
	end
end

// ============================================================================
// Opt-In AArch64 ASIMD NEON Acceleration (requires=asimd, uses v0..v7, v16..v21)
// ============================================================================

if_arch aarch64
	contract _xxh3_hash_long_loop_asimd
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
		stack_max 0
		stack_net 0
	end

	contract xxh3_64_asimd
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
		stack_max 640
		stack_net 0
	end

	contract xxh3_64_seed_asimd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
		stack_max 640
		stack_net 0
	end

	contract xxh3_128_asimd
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
		stack_max 640
		stack_net 0
	end

	region text_asimd, exec, align=16, requires=asimd, allow_simd

	// _xxh3_hash_long_loop_asimd(x0=acc_ptr, x1=src, x2=len, x3=sec192)
	// Uses only caller-saved v0..v7 and v16..v21 (never touches d8..d15).
	_xxh3_hash_long_loop_asimd:
		adr x9, _xxh3_init_acc
		ldr q0, [x9]
		ldr q1, [x9, #16]
		ldr q2, [x9, #32]
		ldr q3, [x9, #48]

		movz w9, #0x79b1
		movk w9, #0x9e37, lsl #16
		dup v7.2s, w9

		mov x4, x1
		sub x6, x2, #1
		lsr x6, x6, #10
		cbz x6, .asimd_tail_stripes

	.asimd_block_lp:
		mov x5, x3
		mov x7, #16
	.asimd_stripe_lp:
		ldr q16, [x4]
		ldr q17, [x5]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v0.2d, v0.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v0.2d, v20.2s, v21.2s

		ldr q16, [x4, #16]
		ldr q17, [x5, #16]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v1.2d, v1.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v1.2d, v20.2s, v21.2s

		ldr q16, [x4, #32]
		ldr q17, [x5, #32]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v2.2d, v2.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v2.2d, v20.2s, v21.2s

		ldr q16, [x4, #48]
		ldr q17, [x5, #48]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v3.2d, v3.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v3.2d, v20.2s, v21.2s

		add x4, x4, #64
		add x5, x5, #8
		subs x7, x7, #1
		b.ne .asimd_stripe_lp

		// x5 == sec + 128; NEON scrambleAcc
		ushr v16.2d, v0.2d, #47
		eor v0.16b, v0.16b, v16.16b
		ldr q17, [x5]
		eor v0.16b, v0.16b, v17.16b
		xtn v18.2s, v0.2d
		shrn v19.2s, v0.2d, #32
		umull v0.2d, v18.2s, v7.2s
		umull v19.2d, v19.2s, v7.2s
		shl v19.2d, v19.2d, #32
		add v0.2d, v0.2d, v19.2d

		ushr v16.2d, v1.2d, #47
		eor v1.16b, v1.16b, v16.16b
		ldr q17, [x5, #16]
		eor v1.16b, v1.16b, v17.16b
		xtn v18.2s, v1.2d
		shrn v19.2s, v1.2d, #32
		umull v1.2d, v18.2s, v7.2s
		umull v19.2d, v19.2s, v7.2s
		shl v19.2d, v19.2d, #32
		add v1.2d, v1.2d, v19.2d

		ushr v16.2d, v2.2d, #47
		eor v2.16b, v2.16b, v16.16b
		ldr q17, [x5, #32]
		eor v2.16b, v2.16b, v17.16b
		xtn v18.2s, v2.2d
		shrn v19.2s, v2.2d, #32
		umull v2.2d, v18.2s, v7.2s
		umull v19.2d, v19.2s, v7.2s
		shl v19.2d, v19.2d, #32
		add v2.2d, v2.2d, v19.2d

		ushr v16.2d, v3.2d, #47
		eor v3.16b, v3.16b, v16.16b
		ldr q17, [x5, #48]
		eor v3.16b, v3.16b, v17.16b
		xtn v18.2s, v3.2d
		shrn v19.2s, v3.2d, #32
		umull v3.2d, v18.2s, v7.2s
		umull v19.2d, v19.2s, v7.2s
		shl v19.2d, v19.2d, #32
		add v3.2d, v3.2d, v19.2d

		subs x6, x6, #1
		b.ne .asimd_block_lp

	.asimd_tail_stripes:
		sub x6, x2, #1
		and x6, x6, #1023
		lsr x6, x6, #6
		cbz x6, .asimd_last_stripe
		mov x5, x3
	.asimd_tail_lp:
		ldr q16, [x4]
		ldr q17, [x5]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v0.2d, v0.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v0.2d, v20.2s, v21.2s

		ldr q16, [x4, #16]
		ldr q17, [x5, #16]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v1.2d, v1.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v1.2d, v20.2s, v21.2s

		ldr q16, [x4, #32]
		ldr q17, [x5, #32]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v2.2d, v2.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v2.2d, v20.2s, v21.2s

		ldr q16, [x4, #48]
		ldr q17, [x5, #48]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v3.2d, v3.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v3.2d, v20.2s, v21.2s

		add x4, x4, #64
		add x5, x5, #8
		subs x6, x6, #1
		b.ne .asimd_tail_lp

	.asimd_last_stripe:
		add x4, x1, x2
		sub x4, x4, #64
		add x5, x3, #121

		ldr q16, [x4]
		ldr q17, [x5]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v0.2d, v0.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v0.2d, v20.2s, v21.2s

		ldr q16, [x4, #16]
		ldr q17, [x5, #16]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v1.2d, v1.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v1.2d, v20.2s, v21.2s

		ldr q16, [x4, #32]
		ldr q17, [x5, #32]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v2.2d, v2.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v2.2d, v20.2s, v21.2s

		ldr q16, [x4, #48]
		ldr q17, [x5, #48]
		eor v18.16b, v16.16b, v17.16b
		ext v19.16b, v16.16b, v16.16b, #8
		add v3.2d, v3.2d, v19.2d
		xtn v20.2s, v18.2d
		shrn v21.2s, v18.2d, #32
		umlal v3.2d, v20.2s, v21.2s

		str q0, [x0]
		str q1, [x0, #16]
		str q2, [x0, #32]
		str q3, [x0, #48]
		ret

		// xxh3_64_asimd(arg0=src, arg1=len) -> ret0=u64
	xxh3_64_asimd:
		do
			let a2 @ abi.arg2
			a2 = 0
			tail_invoke xxh3_64_seed_asimd
		end

	// xxh3_64_seed_asimd(arg0=src, arg1=len, arg2=seed) -> ret0=u64
	xxh3_64_seed_asimd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if a1 <=u 240 then
				tail_invoke xxh3_64_seed
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(acc: u64[8], csec: u8[192]), align 16
				let src @ abi.s0, len @ abi.s1, seed @ abi.s2, sec @ abi.s3
				let t0 @ abi.t0, t1 @ abi.t1

				src = a0
				len = a1
				seed = a2
				addr @sec, _xxh3_ksecret
				if seed ~= 0 then
					addr_stack @t0, frame.csec
					a0 = t0
					a1 = seed
					invoke _xxh3_init_custom_secret
					addr_stack @sec, frame.csec
				end
				addr_stack @t0, frame.acc
				a0 = t0
				a1 = src
				a2 = len
				a3 = sec
				invoke _xxh3_hash_long_loop_asimd

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 11
				a1 = t1
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				a2 = t1
				invoke _xxh3_merge_accs
			end
			ret
		end

	// xxh3_128_asimd(arg0=src, arg1=len, arg2=out16)
	xxh3_128_asimd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if a1 <=u 240 then
				tail_invoke xxh3_128
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(acc: u64[8]), align 16
				let src @ abi.s0, len @ abi.s1, out_p @ abi.s2, sec @ abi.s3
				let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0

				src = a0
				len = a1
				out_p = a2
				addr @sec, _xxh3_ksecret
				addr_stack @t0, frame.acc
				a0 = t0
				a1 = src
				a2 = len
				a3 = sec
				invoke _xxh3_hash_long_loop_asimd

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 11
				a1 = t1
				movi @t0, XXH_PRIME64_1
				t1 = len
				t1 *= t0
				a2 = t1
				invoke _xxh3_merge_accs
				mem64[out_p] = rv0

				addr_stack @t0, frame.acc
				a0 = t0
				t1 = sec
				t1 += 117
				a1 = t1
				movi @t0, XXH_PRIME64_2
				t1 = len
				t1 *= t0
				t1 = ~t1
				a2 = t1
				invoke _xxh3_merge_accs
				mem64[out_p + 8] = rv0
			end
			ret
		end
	end
end

// ============================================================================
// Runtime SIMD Auto-Dispatch (opt-in region text_dispatch via std/simd/dispatch)
// ============================================================================

if_arch x86_64
	contract _cb_xxh3_64
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 640
			stack_net 0
		end

		contract _cb_xxh3_128
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				clobbers  abi.volatile_gp, ymm0..ymm5, flags
				stack_max 640
				stack_net 0
			end

			// hydro: function xxh3_64_auto(src: *const u8, len: usize): u64
			contract xxh3_64_auto
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile_gp, ymm0..ymm5, flags
				stack_max 704
				stack_net 0
			end

			// hydro: function xxh3_128_auto(src: *const u8, len: usize, out16: *u8)
			contract xxh3_128_auto
				inputs    abi.arg0, abi.arg1, abi.arg2
				clobbers  abi.volatile_gp, ymm0..ymm5, flags
				stack_max 704
				stack_net 0
			end
		elseif_arch aarch64
			contract _cb_xxh3_64
				callback
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
					stack_max 640
					stack_net 0
				end

				contract _cb_xxh3_128
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2
						clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
						stack_max 640
						stack_net 0
					end

					// hydro: function xxh3_64_auto(src: *const u8, len: usize): u64
					contract xxh3_64_auto
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
						stack_max 704
						stack_net 0
					end

					// hydro: function xxh3_128_auto(src: *const u8, len: usize, out16: *u8)
					contract xxh3_128_auto
						inputs    abi.arg0, abi.arg1, abi.arg2
						clobbers  abi.volatile_gp, v0..v7, v16..v21, flags
						stack_max 704
						stack_net 0
					end
				end

				region text_dispatch, exec, align=16
				align 8
				_xxh3_64_dispatch_tbl:
					if_arch aarch64
						qword xxh3_64_asimd
					else
						qword xxh3_64
					end
					if_arch x86_64
						qword xxh3_64_avx2
					else
						qword 0
					end
					qword 0
					qword 0

					align 8
				_xxh3_128_dispatch_tbl:
					if_arch aarch64
						qword xxh3_128_asimd
					else
						qword xxh3_128
					end
					if_arch x86_64
						qword xxh3_128_avx2
					else
						qword 0
					end
					qword 0
					qword 0

					align 4
					// xxh3_64_auto(arg0=src, arg1=len) -> ret0=u64
				xxh3_64_auto:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
						let src @ abi.s0, len @ abi.s1, fn_ptr @ abi.t0
						frame save abi.lr, abi.s0, abi.s1, align 16
							src := a0
							len := a1
							addr @a0, _xxh3_64_dispatch_tbl
							invoke disp.select_host
							fn_ptr := r0
							a0 := src
							a1 := len
							invoke_ind @fn_ptr // advise:contract _cb_xxh3_64
						end
						ret
					end

				align 4
				// xxh3_128_auto(arg0=src, arg1=len, arg2=out16)
				xxh3_128_auto:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
						let src @ abi.s0, len @ abi.s1, out_p @ abi.s2, fn_ptr @ abi.t0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
							src := a0
							len := a1
							out_p := a2
							addr @a0, _xxh3_128_dispatch_tbl
							invoke disp.select_host
							fn_ptr := r0
							a0 := src
							a1 := len
							a2 := out_p
							invoke_ind @fn_ptr // advise:contract _cb_xxh3_128
						end
						ret
					end
				end
