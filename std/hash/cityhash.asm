// std/hash/cityhash.asm — Layer 1: Google CityHash v1.1 (CityHash32, CityHash64, CityHash128)
// Matches Google's official CityHash v1.1 specification bit-for-bit.
// Dependencies: none (freestanding, zero OS/syscalls, zero global mutable state, 0-byte import, pin-safe).
// Regions: text

module_version 1, 0, 0

CITY_K0 = 0xC3A5C85C97CB3127
CITY_K1 = 0xB492B66FBE98F273
CITY_K2 = 0x9AE16A3B2F90404F
CITY_KMUL = 0x9DDFEA08EB382D69

CITY_C1 = 0xCC9E2D51
CITY_C2 = 0x1B873593
CITY_M3_N = 0xE6546B64
CITY_FMIX1 = 0x85EBCA6B
CITY_FMIX2 = 0xC2B2AE35

// ============================================================================
// Public Contracts & Hydro FFI Signatures
// ============================================================================

// hydro: function city32(src: *const u8, len: usize): u32
contract city32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function city64(src: *const u8, len: usize): u64
contract city64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function city64_seed(src: *const u8, len: usize, seed: u64): u64
contract city64_seed
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function city128(src: *const u8, len: usize, out16: *u8)
contract city128
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _fmix32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _mur32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _hash_len16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _hash_len16_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _hash_len0to16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _hash_len17to32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _hash_len33to64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _weak_hash32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _city_murmur
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _city128_with_seed
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ----------------------------------------------------------------------------
// CityHash32
// ----------------------------------------------------------------------------

// _fmix32(arg0=h) -> ret0=u32
_fmix32:
	do
		let h_in @ abi.arg0, t0 @ abi.t0, c_v @ abi.t1
		let acc @ abi.ret0

		acc:32 := h_in:32
		t0:32 = acc:32
		t0:32 >>= 16
		acc:32 ~= t0:32
		movi @c_v, CITY_FMIX1
		acc:32 *= c_v:32
		t0:32 = acc:32
		t0:32 >>= 13
		acc:32 ~= t0:32
		movi @c_v, CITY_FMIX2
		acc:32 *= c_v:32
		t0:32 = acc:32
		t0:32 >>= 16
		acc:32 ~= t0:32
		ret
	end

// _mur32(arg0=a, arg1=h) -> ret0=u32
_mur32:
	do
		let a_in @ abi.arg0, h_in @ abi.arg1
		let t0 @ abi.t0, c_v @ abi.t1
		let acc @ abi.ret0

		t0:32 = a_in:32
		movi @c_v, CITY_C1
		t0:32 *= c_v:32
		if_arch aarch64
			ror @t0:32, @t0:32, 17
		elseif_arch x86
			ror @t0:32, 17
		end
		movi @c_v, CITY_C2
		t0:32 *= c_v:32
		acc:32 := h_in:32
		acc:32 ~= t0:32
		if_arch aarch64
			ror @acc:32, @acc:32, 19
		elseif_arch x86
			ror @acc:32, 19
		end
		t0:32 = 5
		acc:32 *= t0:32
		movi @c_v, CITY_M3_N
		acc:32 += c_v:32
		ret
	end

// city32(arg0=src, arg1=len) -> ret0=u32
city32:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(iters: u64, a0_s: u64, a4_s: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, len @ abi.s1, h_v @ abi.s2, g_v @ abi.s3, f_v @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			src = a0
			len = a1

			if len <=u 24 then
				if len <=u 12 then
					if len <=u 4 then
						// Hash32Len0to4: b=0, c=9
						h_v = 0
						g_v = 9
						f_v = 0
						while f_v <u len do
							t0 = mem8[src + f_v]
							t0 = sext8(t0)
							movi @t1, CITY_C1
							h_v:32 *= t1:32
							h_v:32 += t0:32
							g_v:32 ~= h_v:32
							f_v += 1
						end
						a0:32 = len:32
						a1:32 = g_v:32
						invoke _mur32
						a1:32 = rv:32
						a0:32 = h_v:32
						invoke _mur32
						a0:32 := rv:32
						invoke _fmix32
					else
						// Hash32Len5to12
						h_v:32 = len:32
						g_v:32 = len:32
						t0:32 = 5
						g_v:32 *= t0:32
						f_v = g_v
						// a = len + fetch32(s)
						t0:32 = mem32[src]
						h_v:32 += t0:32
						// b = len*5 + fetch32(s + len - 4)
						t1 = src
						t1 += len
						t1 -= 4
						t0:32 = mem32[t1]
						g_v:32 += t0:32
						// c = 9 + fetch32(s + ((len >> 1) & 4))
						t1 = len
						t1 >>= 1
						t1 &= 4
						t0:32 = mem32[src + t1]
						t0:32 += 9
						mem64[stack + frame.a0_s] = t0

						a0:32 = h_v:32
						a1:32 = f_v:32
						invoke _mur32
						a1:32 = rv:32
						a0:32 = g_v:32
						invoke _mur32
						a1:32 = rv:32
						t0 = mem64[stack + frame.a0_s]
						a0:32 = t0:32
						invoke _mur32
						a0:32 := rv:32
						invoke _fmix32
					end
				else
					// Hash32Len13to24
					// a = fetch32(s - 4 + (len >> 1))
					t0 = len
					t0 >>= 1
					t1 = src
					t1 += t0
					t1 -= 4
					a0:32 = mem32[t1]
					a1:32 = len:32
					invoke _mur32
					// b = fetch32(s + 4)
					a1:32 = rv:32
					a0:32 = mem32[src + 4]
					invoke _mur32
					// c = fetch32(s + len - 8)
					a1:32 = rv:32
					t1 = src
					t1 += len
					t1 -= 8
					a0:32 = mem32[t1]
					invoke _mur32
					// d = fetch32(s + (len >> 1))
					a1:32 = rv:32
					t0 = len
					t0 >>= 1
					a0:32 = mem32[src + t0]
					invoke _mur32
					// e = fetch32(s)
					a1:32 = rv:32
					a0:32 = mem32[src]
					invoke _mur32
					// f = fetch32(s + len - 4)
					a1:32 = rv:32
					t1 = src
					t1 += len
					t1 -= 4
					a0:32 = mem32[t1]
					invoke _mur32
					a0:32 := rv:32
					invoke _fmix32
				end
			else
				// len > 24
				h_v:32 = len:32
				movi @t0, CITY_C1
				g_v:32 = len:32
				g_v:32 *= t0:32
				f_v:32 = g_v:32

				// a0 = rotr32(fetch32(s+len-4)*C1, 17)*C2; h ^= a0; h = rotr(h,19)*5 + M3_N
				t1 = src
				t1 += len
				t0:32 = mem32[t1 - 4]
				movi @a2, CITY_C1
				t0:32 *= a2:32
				if_arch aarch64
					ror @t0:32, @t0:32, 17
				elseif_arch x86
					ror @t0:32, 17
				end
				movi @a3, CITY_C2
				t0:32 *= a3:32
				h_v:32 ~= t0:32
				if_arch aarch64
					ror @h_v:32, @h_v:32, 19
				elseif_arch x86
					ror @h_v:32, 19
				end
				t0:32 = 5
				h_v:32 *= t0:32
				movi @t0, CITY_M3_N
				h_v:32 += t0:32

				// a2 = rotr32(fetch32(s+len-16)*C1, 17)*C2; h ^= a2; ...
				t0:32 = mem32[t1 - 16]
				t0:32 *= a2:32
				if_arch aarch64
					ror @t0:32, @t0:32, 17
				elseif_arch x86
					ror @t0:32, 17
				end
				t0:32 *= a3:32
				h_v:32 ~= t0:32
				if_arch aarch64
					ror @h_v:32, @h_v:32, 19
				elseif_arch x86
					ror @h_v:32, 19
				end
				t0:32 = 5
				h_v:32 *= t0:32
				movi @t0, CITY_M3_N
				h_v:32 += t0:32

				// a1 = rotr32(fetch32(s+len-8)*C1, 17)*C2; g ^= a1; ...
				t0:32 = mem32[t1 - 8]
				t0:32 *= a2:32
				if_arch aarch64
					ror @t0:32, @t0:32, 17
				elseif_arch x86
					ror @t0:32, 17
				end
				t0:32 *= a3:32
				g_v:32 ~= t0:32
				if_arch aarch64
					ror @g_v:32, @g_v:32, 19
				elseif_arch x86
					ror @g_v:32, 19
				end
				t0:32 = 5
				g_v:32 *= t0:32
				movi @t0, CITY_M3_N
				g_v:32 += t0:32

				// a3 = rotr32(fetch32(s+len-12)*C1, 17)*C2; g ^= a3; ...
				t0:32 = mem32[t1 - 12]
				t0:32 *= a2:32
				if_arch aarch64
					ror @t0:32, @t0:32, 17
				elseif_arch x86
					ror @t0:32, 17
				end
				t0:32 *= a3:32
				g_v:32 ~= t0:32
				if_arch aarch64
					ror @g_v:32, @g_v:32, 19
				elseif_arch x86
					ror @g_v:32, 19
				end
				t0:32 = 5
				g_v:32 *= t0:32
				movi @t0, CITY_M3_N
				g_v:32 += t0:32

				// a4 = rotr32(fetch32(s+len-20)*C1, 17)*C2; f += a4; ...
				t0:32 = mem32[t1 - 20]
				t0:32 *= a2:32
				if_arch aarch64
					ror @t0:32, @t0:32, 17
				elseif_arch x86
					ror @t0:32, 17
				end
				t0:32 *= a3:32
				f_v:32 += t0:32
				if_arch aarch64
					ror @f_v:32, @f_v:32, 19
				elseif_arch x86
					ror @f_v:32, 19
				end
				t0:32 = 5
				f_v:32 *= t0:32
				movi @t0, CITY_M3_N
				f_v:32 += t0:32

				// iters = (len - 1) / 20
				t0 = len
				t0 -= 1
				t1 = 20
				// Portable unsigned division by 20 via loop-free udiv? Let's use repeated or mulhi!
				// Actually len is usize; compute q = (len - 1) / 20 using 128-bit mulhi or simple udiv.
				if_arch aarch64
					udiv @t0, @t0, @t1
				elseif_arch x86
					mov rax, @t0
					xor rdx, rdx
					div @t1
					mov @t0, rax
				end
				mem64[stack + frame.iters] = t0

				repeat
					movi @a2, CITY_C1
					movi @a3, CITY_C2

					// a0 = rotr32(fetch32(s)*C1, 17)*C2
					t0:32 = mem32[src]
					t0:32 *= a2:32
					if_arch aarch64
						ror @t0:32, @t0:32, 17
					elseif_arch x86
						ror @t0:32, 17
					end
					t0:32 *= a3:32
					mem64[stack + frame.a0_s] = t0

					// h ^= a0; h = rotr(h, 18)*5 + M3_N
					h_v:32 ~= t0:32
					if_arch aarch64
						ror @h_v:32, @h_v:32, 18
					elseif_arch x86
						ror @h_v:32, 18
					end
					t1:32 = 5
					h_v:32 *= t1:32
					movi @t1, CITY_M3_N
					h_v:32 += t1:32

					// a1 = fetch32(s + 4); f += a1; f = rotr(f, 19)*C1
					a0:32 = mem32[src + 4]
					f_v:32 += a0:32
					if_arch aarch64
						ror @f_v:32, @f_v:32, 19
					elseif_arch x86
						ror @f_v:32, 19
					end
					f_v:32 *= a2:32

					// a2_val = rotr32(fetch32(s + 8)*C1, 17)*C2; g += a2_val; g = rotr(g, 18)*5 + M3_N
					t0:32 = mem32[src + 8]
					t0:32 *= a2:32
					if_arch aarch64
						ror @t0:32, @t0:32, 17
					elseif_arch x86
						ror @t0:32, 17
					end
					t0:32 *= a3:32
					g_v:32 += t0:32
					if_arch aarch64
						ror @g_v:32, @g_v:32, 18
					elseif_arch x86
						ror @g_v:32, 18
					end
					t1:32 = 5
					g_v:32 *= t1:32
					movi @t1, CITY_M3_N
					g_v:32 += t1:32

					// a3_val = rotr32(fetch32(s + 12)*C1, 17)*C2; h ^= a3_val + a1; h = rotr(h, 19)*5 + M3_N
					t0:32 = mem32[src + 12]
					t0:32 *= a2:32
					if_arch aarch64
						ror @t0:32, @t0:32, 17
					elseif_arch x86
						ror @t0:32, 17
					end
					t0:32 *= a3:32
					t0:32 += a0:32
					h_v:32 ~= t0:32
					if_arch aarch64
						ror @h_v:32, @h_v:32, 19
					elseif_arch x86
						ror @h_v:32, 19
					end
					t1:32 = 5
					h_v:32 *= t1:32
					movi @t1, CITY_M3_N
					h_v:32 += t1:32

					// a4 = fetch32(s + 16); g ^= a4; g = bswap32(g)*5
					a1:32 = mem32[src + 16]
					g_v:32 ~= a1:32
					if_arch aarch64
						rev @g_v:32, @g_v:32
					elseif_arch x86
						bswap @g_v:32
					end
					t1:32 = 5
					g_v:32 *= t1:32

					// h += a4 * 5; h = bswap32(h)
					a1:32 *= t1:32
					h_v:32 += a1:32
					if_arch aarch64
						rev @h_v:32, @h_v:32
					elseif_arch x86
						bswap @h_v:32
					end

					// f += a0
					t0 = mem64[stack + frame.a0_s]
					f_v:32 += t0:32

					// PERMUTE3(f, h, g) -> (new_f, new_h, new_g) = (g, f, h)
					t0:32 = f_v:32
					f_v:32 = g_v:32
					g_v:32 = h_v:32
					h_v:32 = t0:32

					src += 20
					t0 = mem64[stack + frame.iters]
					t0 -= 1
					mem64[stack + frame.iters] = t0
				until t0 == 0

				movi @a2, CITY_C1
				movi @a3, CITY_M3_N
				t1:32 = 5

				if_arch aarch64
					ror @g_v:32, @g_v:32, 11
				elseif_arch x86
					ror @g_v:32, 11
				end
				g_v:32 *= a2:32
				if_arch aarch64
					ror @g_v:32, @g_v:32, 17
				elseif_arch x86
					ror @g_v:32, 17
				end
				g_v:32 *= a2:32

				if_arch aarch64
					ror @f_v:32, @f_v:32, 11
				elseif_arch x86
					ror @f_v:32, 11
				end
				f_v:32 *= a2:32
				if_arch aarch64
					ror @f_v:32, @f_v:32, 17
				elseif_arch x86
					ror @f_v:32, 17
				end
				f_v:32 *= a2:32

				h_v:32 += g_v:32
				if_arch aarch64
					ror @h_v:32, @h_v:32, 19
				elseif_arch x86
					ror @h_v:32, 19
				end
				h_v:32 *= t1:32
				h_v:32 += a3:32
				if_arch aarch64
					ror @h_v:32, @h_v:32, 17
				elseif_arch x86
					ror @h_v:32, 17
				end
				h_v:32 *= a2:32

				h_v:32 += f_v:32
				if_arch aarch64
					ror @h_v:32, @h_v:32, 19
				elseif_arch x86
					ror @h_v:32, 19
				end
				h_v:32 *= t1:32
				h_v:32 += a3:32
				if_arch aarch64
					ror @h_v:32, @h_v:32, 17
				elseif_arch x86
					ror @h_v:32, 17
				end
				h_v:32 *= a2:32
				rv:32 = h_v:32
			end
		end
		ret
	end

// ----------------------------------------------------------------------------
// CityHash64 & CityHash128 Shared Helpers
// ----------------------------------------------------------------------------

// _hash_len16(arg0=u, arg1=v) -> ret0=u64
_hash_len16:
	do
		let u_v @ abi.arg0, v_v @ abi.arg1
		let t0 @ abi.t0, km @ abi.t1
		let acc @ abi.ret0

		movi @km, CITY_KMUL
		t0 = u_v
		t0 ~= v_v
		t0 *= km
		acc = t0
		acc >>= 47
		t0 ~= acc
		acc = v_v
		acc ~= t0
		acc *= km
		t0 = acc
		t0 >>= 47
		acc ~= t0
		acc *= km
		ret
	end

// _hash_len16_mul(arg0=u, arg1=v, arg2=mul) -> ret0=u64
_hash_len16_mul:
	do
		let u_v @ abi.arg0, v_v @ abi.arg1, km @ abi.arg2
		let t0 @ abi.t0
		let acc @ abi.ret0

		t0 = u_v
		t0 ~= v_v
		t0 *= km
		acc = t0
		acc >>= 47
		t0 ~= acc
		acc = v_v
		acc ~= t0
		acc *= km
		t0 = acc
		t0 >>= 47
		acc ~= t0
		acc *= km
		ret
	end

// _hash_len0to16(arg0=src, arg1=len) -> ret0=u64
_hash_len0to16:
	do
		frame save abi.lr, abi.s0, abi.s1, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, len @ abi.s1
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			src = a0
			len = a1
			if len >=u 8 then
				movi @a2, CITY_K2
				t0 = len
				t0 <<= 1
				a2 += t0
				// a = fetch64(s) + K2
				movi @t0, CITY_K2
				a0 = mem64[src]
				a0 += t0
				// b = fetch64(s + len - 8)
				t1 = src
				t1 += len
				t1 -= 8
				a1 = mem64[t1]
				// c = rotr64(b, 37) * mul + a
				t0 = a1
				if_arch aarch64
					ror @t0, @t0, 37
				elseif_arch x86
					ror @t0, 37
				end
				t0 *= a2
				t0 += a0
				// d = (rotr64(a, 25) + b) * mul
				t1 = a0
				if_arch aarch64
					ror @t1, @t1, 25
				elseif_arch x86
					ror @t1, 25
				end
				t1 += a1
				t1 *= a2
				a0 = t0
				a1 = t1
				invoke _hash_len16_mul
			elseif len >=u 4 then
				movi @a2, CITY_K2
				t0 = len
				t0 <<= 1
				a2 += t0
				t0 = mem32[src]
				t0 <<= 3
				a0 = len
				a0 += t0
				t1 = src
				t1 += len
				t1 -= 4
				a1 = mem32[t1]
				invoke _hash_len16_mul
			elseif len >u 0 then
				t0 = mem8[src]
				t1 = len
				t1 >>= 1
				a3 = mem8[src + t1]
				a3 <<= 8
				t0:32 += a3:32
				t1 = len
				t1 -= 1
				a3 = mem8[src + t1]
				a3 <<= 2
				a3:32 += len:32
				// ShiftMix((u64)y * K2 ^ (u64)z * K0) * K2
				movi @a0, CITY_K2
				movi @a1, CITY_K0
				t0 *= a0
				a3 *= a1
				t0 ~= a3
				t1 = t0
				t1 >>= 47
				t0 ~= t1
				t0 *= a0
				rv = t0
			else
				movi @rv, CITY_K2
			end
		end
		ret
	end

// _hash_len17to32(arg0=src, arg1=len) -> ret0=u64
_hash_len17to32:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let src @ abi.s0, len @ abi.s1, av @ abi.s2, bv @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1

			src = a0
			len = a1
			movi @a2, CITY_K2
			t0 = len
			t0 <<= 1
			a2 += t0

			// a = fetch64(s) * K1
			movi @t0, CITY_K1
			av = mem64[src]
			av *= t0
			// b = fetch64(s + 8)
			bv = mem64[src + 8]
			// c = fetch64(s + len - 8) * mul
			t1 = src
			t1 += len
			t0 = mem64[t1 - 8]
			t0 *= a2
			// d = fetch64(s + len - 16) * K2
			a0 = mem64[t1 - 16]
			movi @t1, CITY_K2
			a0 *= t1

			// arg0 = rotr64(a + b, 43) + rotr64(c, 30) + d
			t1 = av
			t1 += bv
			if_arch aarch64
				ror @t1, @t1, 43
			elseif_arch x86
				ror @t1, 43
			end
			a0 += t1
			t1 = t0
			if_arch aarch64
				ror @t1, @t1, 30
			elseif_arch x86
				ror @t1, 30
			end
			a0 += t1

			// arg1 = a + rotr64(b + K2, 18) + c
			movi @t1, CITY_K2
			t1 += bv
			if_arch aarch64
				ror @t1, @t1, 18
			elseif_arch x86
				ror @t1, 18
			end
			a1 = av
			a1 += t1
			a1 += t0
			invoke _hash_len16_mul
		end
		ret
	end

// _hash_len33to64(arg0=src, arg1=len) -> ret0=u64
_hash_len33to64:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mul_s: u64, c_s: u64, d_s: u64, g_s: u64, h_s: u64, x_s: u64, z_s: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let src @ abi.s0, len @ abi.s1, av @ abi.s2, bv @ abi.s3, fv @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			src = a0
			len = a1
			movi @t0, CITY_K2
			t1 = len
			t1 <<= 1
			t0 += t1
			mem64[stack + frame.mul_s] = t0

			// a = fetch64(s) * K2, b = fetch64(s + 8)
			movi @t1, CITY_K2
			av = mem64[src]
			av *= t1
			bv = mem64[src + 8]

			// c = fetch64(s+len-24), d = fetch64(s+len-32), g = fetch64(s+len-8), h = fetch64(s+len-16)*mul
			a2 = src
			a2 += len
			t0 = mem64[a2 - 24]
			mem64[stack + frame.c_s] = t0
			t0 = mem64[a2 - 32]
			mem64[stack + frame.d_s] = t0
			t0 = mem64[a2 - 8]
			mem64[stack + frame.g_s] = t0
			t0 = mem64[a2 - 16]
			t1 = mem64[stack + frame.mul_s]
			t0 *= t1
			mem64[stack + frame.h_s] = t0

			// e = fetch64(s+16)*K2, f = fetch64(s+24)*9
			movi @t1, CITY_K2
			a0 = mem64[src + 16]
			a0 *= t1
			fv = mem64[src + 24]
			t1 = 9
			fv *= t1

			// z = e + f + c
			t0 = a0
			t0 += fv
			t1 = mem64[stack + frame.c_s]
			t0 += t1
			mem64[stack + frame.z_s] = t0

			// x = rotr64(e + f, 42) + c
			t0 = a0
			t0 += fv
			if_arch aarch64
				ror @t0, @t0, 42
			elseif_arch x86
				ror @t0, 42
			end
			t0 += t1
			mem64[stack + frame.x_s] = t0

			// u = rotr64(a + g, 43) + (rotr64(b, 30) + c) * 9
			t0 = mem64[stack + frame.g_s]
			t0 += av
			a0 = t0
			if_arch aarch64
				ror @a0, @a0, 43
			elseif_arch x86
				ror @a0, 43
			end
			a1 = bv
			if_arch aarch64
				ror @a1, @a1, 30
			elseif_arch x86
				ror @a1, 30
			end
			a1 += t1
			t1 = 9
			a1 *= t1
			a0 += a1
			// a0 = u

			// v = ((a + g) ^ d) + f + 1
			t1 = mem64[stack + frame.d_s]
			t0 ~= t1
			t0 += fv
			t0 += 1
			// t0 = v

			// w = bswap64((u + v) * mul) + h
			a1 = a0
			a1 += t0
			t1 = mem64[stack + frame.mul_s]
			a1 *= t1
			if_arch aarch64
				rev @a1, @a1
			elseif_arch x86
				bswap @a1
			end
			a2 = mem64[stack + frame.h_s]
			a1 += a2
			// a1 = w

			// y = (bswap64((v + w) * mul) + g) * mul
			t0 += a1
			t0 *= t1
			if_arch aarch64
				rev @t0, @t0
			elseif_arch x86
				bswap @t0
			end
			a2 = mem64[stack + frame.g_s]
			t0 += a2
			t0 *= t1
			// t0 = y

			// a = bswap64((x + z) * mul + y) + b
			a0 = mem64[stack + frame.x_s]
			a2 = mem64[stack + frame.z_s]
			a0 += a2
			a0 *= t1
			a0 += t0
			if_arch aarch64
				rev @a0, @a0
			elseif_arch x86
				bswap @a0
			end
			a0 += bv
			// a0 = new a

			// b = ShiftMix((z + a) * mul + d + h) * mul
			a0 += a2
			a0 *= t1
			a2 = mem64[stack + frame.d_s]
			a0 += a2
			a2 = mem64[stack + frame.h_s]
			a0 += a2
			t0 = a0
			t0 >>= 47
			a0 ~= t0
			a0 *= t1

			// return b + x
			t0 = mem64[stack + frame.x_s]
			rv := a0
			rv += t0
		end
		ret
	end

// _weak_hash32(arg0=s_ptr, arg1=a, arg2=b) -> (ret0=lo, ret1=hi)
_weak_hash32:
	do
		let sp_p @ abi.arg0, a_in @ abi.arg1, b_in @ abi.arg2
		let zv @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		t0 = a_in
		t1 = b_in
		// Load all 4 qwords from sp_p BEFORE touching r0 (which aliases sp_p on aapcs64)
		zv = mem64[sp_p + 24]
		a_in = mem64[sp_p + 8]
		b_in = mem64[sp_p + 16]
		r0 = mem64[sp_p]
		// a += w (s[0])
		t0 += r0
		// b = rotr64(b + a + z, 21)
		t1 += t0
		t1 += zv
		if_arch aarch64
			ror @t1, @t1, 21
		elseif_arch x86
			ror @t1, 21
		end
		// c = a; a += x (s[8]); a += y (s[16])
		r0 = t0
		t0 += a_in
		t0 += b_in
		// r1 = c = old a (note: r1 aliases a_in on aapcs64 and b_in on sysv_x64, both now dead!)
		r1 = r0
		// b += rotr64(a, 44)
		r0 = t0
		if_arch aarch64
			ror @r0, @r0, 44
		elseif_arch x86
			ror @r0, 44
		end
		t1 += r0
		// return (a + z, b + c)
		r0 = t0
		r0 += zv
		r1 += t1
		ret
	end

// ----------------------------------------------------------------------------
// CityHash64
// ----------------------------------------------------------------------------

// city64(arg0=src, arg1=len) -> ret0=u64
city64:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_lo: u64, v_hi: u64, w_lo: u64, w_hi: u64, rem: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let src @ abi.s0, xv @ abi.s1, yv @ abi.s2, zv @ abi.s3, ck1 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0, rv1 @ abi.ret1

			src = a0
			t0 = a1
			if t0 <=u 32 then
				if t0 <=u 16 then
					invoke _hash_len0to16
				else
					invoke _hash_len17to32
				end
			elseif t0 <=u 64 then
				invoke _hash_len33to64
			else
				mem64[stack + frame.rem] = t0
				movi @ck1, CITY_K1

				// end_p = src + len
				t1 = src
				t1 += t0
				xv = mem64[t1 - 40]
				yv = mem64[t1 - 16]
				a2 = mem64[t1 - 56]
				yv += a2

				// z = HashLen16(fetch64(end-48) + len, fetch64(end-24))
				a0 = mem64[t1 - 48]
				a0 += t0
				a1 = mem64[t1 - 24]
				invoke _hash_len16
				zv = rv0

				// v = WeakHashLen32WithSeeds(end-64, len, z)
				t0 = mem64[stack + frame.rem]
				t1 = src
				t1 += t0
				t1 -= 64
				a0 = t1
				a1 = t0
				a2 = zv
				invoke _weak_hash32
				mem64[stack + frame.v_lo] = rv0
				mem64[stack + frame.v_hi] = rv1

				// w = WeakHashLen32WithSeeds(end-32, y + K1, x)
				t0 = mem64[stack + frame.rem]
				t1 = src
				t1 += t0
				t1 -= 32
				a0 = t1
				a1 = yv
				a1 += ck1
				a2 = xv
				invoke _weak_hash32
				mem64[stack + frame.w_lo] = rv0
				mem64[stack + frame.w_hi] = rv1

				// x = x * K1 + fetch64(s)
				xv *= ck1
				t0 = mem64[src]
				xv += t0

				// rem = (len - 1) & ~63
				t0 = mem64[stack + frame.rem]
				t0 -= 1
				t1 = 63
				t1 = ~t1
				t0 &= t1
				mem64[stack + frame.rem] = t0

				repeat
					// x = rotr64(x + y + v_lo + fetch64(s + 8), 37) * K1
					xv += yv
					t0 = mem64[stack + frame.v_lo]
					xv += t0
					t0 = mem64[src + 8]
					xv += t0
					if_arch aarch64
						ror @xv, @xv, 37
					elseif_arch x86
						ror @xv, 37
					end
					xv *= ck1

					// y = rotr64(y + v_hi + fetch64(s + 48), 42) * K1
					t0 = mem64[stack + frame.v_hi]
					yv += t0
					t0 = mem64[src + 48]
					yv += t0
					if_arch aarch64
						ror @yv, @yv, 42
					elseif_arch x86
						ror @yv, 42
					end
					yv *= ck1

					// x ^= w_hi; y += v_lo + fetch64(s + 40)
					t0 = mem64[stack + frame.w_hi]
					xv ~= t0
					t0 = mem64[stack + frame.v_lo]
					yv += t0
					t0 = mem64[src + 40]
					yv += t0

					// z = rotr64(z + w_lo, 33) * K1
					t0 = mem64[stack + frame.w_lo]
					zv += t0
					if_arch aarch64
						ror @zv, @zv, 33
					elseif_arch x86
						ror @zv, 33
					end
					zv *= ck1

					// v = WeakHashLen32WithSeeds(s, v_hi * K1, x + w_lo)
					a0 = src
					a1 = mem64[stack + frame.v_hi]
					a1 *= ck1
					a2 = mem64[stack + frame.w_lo]
					a2 += xv
					invoke _weak_hash32
					mem64[stack + frame.v_lo] = rv0
					mem64[stack + frame.v_hi] = rv1

					// w = WeakHashLen32WithSeeds(s + 32, z + w_hi, y + fetch64(s + 16))
					a0 = src
					a0 += 32
					a1 = mem64[stack + frame.w_hi]
					a1 += zv
					a2 = mem64[src + 16]
					a2 += yv
					invoke _weak_hash32
					mem64[stack + frame.w_lo] = rv0
					mem64[stack + frame.w_hi] = rv1

					// swap(z, x)
					t0 = zv
					zv = xv
					xv = t0

					src += 64
					t0 = mem64[stack + frame.rem]
					t0 -= 64
					mem64[stack + frame.rem] = t0
				until t0 == 0

				// HashLen16(HashLen16(v_lo, w_lo) + ShiftMix(y)*K1 + z, HashLen16(v_hi, w_hi) + x)
				a0 = mem64[stack + frame.v_lo]
				a1 = mem64[stack + frame.w_lo]
				invoke _hash_len16
				t0 = yv
				t0 >>= 47
				yv ~= t0
				yv *= ck1
				yv += zv
				yv += rv0

				a0 = mem64[stack + frame.v_hi]
				a1 = mem64[stack + frame.w_hi]
				invoke _hash_len16
				a1 = rv0
				a1 += xv
				a0 = yv
				invoke _hash_len16
			end
		end
		ret
	end

// city64_seed(arg0=src, arg1=len, arg2=seed) -> ret0=u64
city64_seed:
	do
		frame save abi.lr, abi.s0, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let seed @ abi.s0, t0 @ abi.t0, rv @ abi.ret0

			seed = a2
			invoke city64
			movi @t0, CITY_K2
			a0 := rv
			a0 -= t0
			a1 = seed
			invoke _hash_len16
		end
		ret
	end

// ----------------------------------------------------------------------------
// CityHash128
// ----------------------------------------------------------------------------

// _city_murmur(arg0=src, arg1=len, arg2=seed_pair_ptr, arg3=out16)
_city_murmur:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cv: u64, dv: u64, out_p: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, len @ abi.s1, av @ abi.s2, bv @ abi.s3, ck1 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			src = a0
			len = a1
			av = mem64[a2]
			bv = mem64[a2 + 8]
			mem64[stack + frame.out_p] = a3
			movi @ck1, CITY_K1

			if len <=u 16 then
				// a = ShiftMix(a * K1) * K1
				av *= ck1
				t0 = av
				t0 >>= 47
				av ~= t0
				av *= ck1
				// c = b * K1 + HashLen0to16(s, len)
				a0 = src
				a1 = len
				invoke _hash_len0to16
				t0 = bv
				t0 *= ck1
				t0 += rv
				mem64[stack + frame.cv] = t0
				// d = ShiftMix(a + (len >= 8 ? fetch64(s) : c))
				if len >=u 8 then
					t0 = mem64[src]
				end
				t0 += av
				t1 = t0
				t1 >>= 47
				t0 ~= t1
				mem64[stack + frame.dv] = t0
			else
				// c = HashLen16(fetch64(s+len-8) + K1, a)
				t1 = src
				t1 += len
				a0 = mem64[t1 - 8]
				a0 += ck1
				a1 = av
				invoke _hash_len16
				mem64[stack + frame.cv] = rv

				// d = HashLen16(b + len, c + fetch64(s+len-16))
				t1 = src
				t1 += len
				a1 = mem64[t1 - 16]
				a1 += rv
				a0 = bv
				a0 += len
				invoke _hash_len16
				mem64[stack + frame.dv] = rv
				av += rv

				// l = len - 16 (> 0)
				len -= 16
				repeat
					t0 = mem64[src]
					t0 *= ck1
					t1 = t0
					t1 >>= 47
					t0 ~= t1
					t0 *= ck1
					av ~= t0
					av *= ck1
					bv ~= av

					t0 = mem64[src + 8]
					t0 *= ck1
					t1 = t0
					t1 >>= 47
					t0 ~= t1
					t0 *= ck1
					t1 = mem64[stack + frame.cv]
					t1 ~= t0
					t1 *= ck1
					mem64[stack + frame.cv] = t1
					t0 = mem64[stack + frame.dv]
					t0 ~= t1
					mem64[stack + frame.dv] = t0

					src += 16
					if len <=u 16 then
						len = 0
					else
						len -= 16
					end
				until len == 0
			end

			a0 = av
			a1 = mem64[stack + frame.cv]
			invoke _hash_len16
			av = rv

			a0 = mem64[stack + frame.dv]
			a1 = bv
			invoke _hash_len16
			bv = rv

			t0 = av
			t0 ~= bv
			t1 = mem64[stack + frame.out_p]
			mem64[t1] = t0

			a0 = bv
			a1 = av
			invoke _hash_len16
			t1 = mem64[stack + frame.out_p]
			mem64[t1 + 8] = rv
		end
		ret
	end

// _city128_with_seed(arg0=src, arg1=len, arg2=seed_pair_ptr, arg3=out16)
_city128_with_seed:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_lo: u64, v_hi: u64, w_lo: u64, w_hi: u64, rem: u64, out_p: u64, tail_done: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, xv @ abi.s1, yv @ abi.s2, zv @ abi.s3, ck1 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0, rv1 @ abi.ret1

			if a1 <u 128 then
				invoke _city_murmur
			else
				src = a0
				mem64[stack + frame.rem] = a1
				mem64[stack + frame.out_p] = a3
				movi @ck1, CITY_K1

				xv = mem64[a2]
				yv = mem64[a2 + 8]
				zv = a1
				zv *= ck1

				// v_lo = rotr64(y ^ K1, 49) * K1 + fetch64(s)
				t0 = yv
				t0 ~= ck1
				if_arch aarch64
					ror @t0, @t0, 49
				elseif_arch x86
					ror @t0, 49
				end
				t0 *= ck1
				t1 = mem64[src]
				t0 += t1
				mem64[stack + frame.v_lo] = t0

				// v_hi = rotr64(v_lo, 42) * K1 + fetch64(s + 8)
				if_arch aarch64
					ror @t0, @t0, 42
				elseif_arch x86
					ror @t0, 42
				end
				t0 *= ck1
				t1 = mem64[src + 8]
				t0 += t1
				mem64[stack + frame.v_hi] = t0

				// w_lo = rotr64(y + z, 35) * K1 + x
				t0 = yv
				t0 += zv
				if_arch aarch64
					ror @t0, @t0, 35
				elseif_arch x86
					ror @t0, 35
				end
				t0 *= ck1
				t0 += xv
				mem64[stack + frame.w_lo] = t0

				// w_hi = rotr64(x + fetch64(s + 88), 53) * K1
				t0 = mem64[src + 88]
				t0 += xv
				if_arch aarch64
					ror @t0, @t0, 53
				elseif_arch x86
					ror @t0, 53
				end
				t0 *= ck1
				mem64[stack + frame.w_hi] = t0

				repeat
					// 1st 64B half
					xv += yv
					t0 = mem64[stack + frame.v_lo]
					xv += t0
					t0 = mem64[src + 8]
					xv += t0
					if_arch aarch64
						ror @xv, @xv, 37
					elseif_arch x86
						ror @xv, 37
					end
					xv *= ck1

					t0 = mem64[stack + frame.v_hi]
					yv += t0
					t0 = mem64[src + 48]
					yv += t0
					if_arch aarch64
						ror @yv, @yv, 42
					elseif_arch x86
						ror @yv, 42
					end
					yv *= ck1

					t0 = mem64[stack + frame.w_hi]
					xv ~= t0
					t0 = mem64[stack + frame.v_lo]
					yv += t0
					t0 = mem64[src + 40]
					yv += t0

					t0 = mem64[stack + frame.w_lo]
					zv += t0
					if_arch aarch64
						ror @zv, @zv, 33
					elseif_arch x86
						ror @zv, 33
					end
					zv *= ck1

					a0 = src
					a1 = mem64[stack + frame.v_hi]
					a1 *= ck1
					a2 = mem64[stack + frame.w_lo]
					a2 += xv
					invoke _weak_hash32
					mem64[stack + frame.v_lo] = rv0
					mem64[stack + frame.v_hi] = rv1

					a0 = src
					a0 += 32
					a1 = mem64[stack + frame.w_hi]
					a1 += zv
					a2 = mem64[src + 16]
					a2 += yv
					invoke _weak_hash32
					mem64[stack + frame.w_lo] = rv0
					mem64[stack + frame.w_hi] = rv1

					t0 = zv
					zv = xv
					xv = t0
					src += 64

					// 2nd 64B half
					xv += yv
					t0 = mem64[stack + frame.v_lo]
					xv += t0
					t0 = mem64[src + 8]
					xv += t0
					if_arch aarch64
						ror @xv, @xv, 37
					elseif_arch x86
						ror @xv, 37
					end
					xv *= ck1

					t0 = mem64[stack + frame.v_hi]
					yv += t0
					t0 = mem64[src + 48]
					yv += t0
					if_arch aarch64
						ror @yv, @yv, 42
					elseif_arch x86
						ror @yv, 42
					end
					yv *= ck1

					t0 = mem64[stack + frame.w_hi]
					xv ~= t0
					t0 = mem64[stack + frame.v_lo]
					yv += t0
					t0 = mem64[src + 40]
					yv += t0

					t0 = mem64[stack + frame.w_lo]
					zv += t0
					if_arch aarch64
						ror @zv, @zv, 33
					elseif_arch x86
						ror @zv, 33
					end
					zv *= ck1

					a0 = src
					a1 = mem64[stack + frame.v_hi]
					a1 *= ck1
					a2 = mem64[stack + frame.w_lo]
					a2 += xv
					invoke _weak_hash32
					mem64[stack + frame.v_lo] = rv0
					mem64[stack + frame.v_hi] = rv1

					a0 = src
					a0 += 32
					a1 = mem64[stack + frame.w_hi]
					a1 += zv
					a2 = mem64[src + 16]
					a2 += yv
					invoke _weak_hash32
					mem64[stack + frame.w_lo] = rv0
					mem64[stack + frame.w_hi] = rv1

					t0 = zv
					zv = xv
					xv = t0
					src += 64

					t0 = mem64[stack + frame.rem]
					t0 -= 128
					mem64[stack + frame.rem] = t0
				until t0 <u 128

				// Reuse ck1 register for CITY_K0
				movi @ck1, CITY_K0

				// x += rotr64(v_lo + z, 49) * K0
				t0 = mem64[stack + frame.v_lo]
				t0 += zv
				if_arch aarch64
					ror @t0, @t0, 49
				elseif_arch x86
					ror @t0, 49
				end
				t0 *= ck1
				xv += t0

				// y = y * K0 + rotr64(w_hi, 37)
				yv *= ck1
				t0 = mem64[stack + frame.w_hi]
				if_arch aarch64
					ror @t0, @t0, 37
				elseif_arch x86
					ror @t0, 37
				end
				yv += t0

				// z = z * K0 + rotr64(w_lo, 27)
				zv *= ck1
				t0 = mem64[stack + frame.w_lo]
				if_arch aarch64
					ror @t0, @t0, 27
				elseif_arch x86
					ror @t0, 27
				end
				zv += t0

				// w_lo *= 9; v_lo *= K0
				t0 = mem64[stack + frame.w_lo]
				t1 = 9
				t0 *= t1
				mem64[stack + frame.w_lo] = t0

				t0 = mem64[stack + frame.v_lo]
				t0 *= ck1
				mem64[stack + frame.v_lo] = t0

				// Tail loop: tail_done = 0; while (tail_done < rem)
				t0 = 0
				mem64[stack + frame.tail_done] = t0
				t1 = mem64[stack + frame.rem]
				while t0 <u t1 do
					t0 += 32
					mem64[stack + frame.tail_done] = t0

					// y = rotr64(x + y, 42) * K0 + v_hi
					yv += xv
					if_arch aarch64
						ror @yv, @yv, 42
					elseif_arch x86
						ror @yv, 42
					end
					yv *= ck1
					t1 = mem64[stack + frame.v_hi]
					yv += t1

					// ptr = s + rem - tail_done
					t1 = src
					a0 = mem64[stack + frame.rem]
					t1 += a0
					t1 -= t0

					// w_lo += fetch64(ptr + 16)
					a0 = mem64[t1 + 16]
					a1 = mem64[stack + frame.w_lo]
					a1 += a0
					mem64[stack + frame.w_lo] = a1

					// x = x * K0 + w_lo
					xv *= ck1
					xv += a1

					// z += w_hi + fetch64(ptr)
					a0 = mem64[t1]
					a1 = mem64[stack + frame.w_hi]
					zv += a1
					zv += a0

					// w_hi += v_lo
					a0 = mem64[stack + frame.v_lo]
					a1 += a0
					mem64[stack + frame.w_hi] = a1

					// v = WeakHashLen32WithSeeds(ptr, v_lo + z, v_hi); v_lo *= K0
					a0 = t1
					a1 = mem64[stack + frame.v_lo]
					a1 += zv
					a2 = mem64[stack + frame.v_hi]
					invoke _weak_hash32
					rv0 *= ck1
					mem64[stack + frame.v_lo] = rv0
					mem64[stack + frame.v_hi] = rv1

					t0 = mem64[stack + frame.tail_done]
					t1 = mem64[stack + frame.rem]
				end

				// x = HashLen16(x, v_lo); y = HashLen16(y + z, w_lo)
				a0 = xv
				a1 = mem64[stack + frame.v_lo]
				invoke _hash_len16
				xv = rv0

				a0 = yv
				a0 += zv
				a1 = mem64[stack + frame.w_lo]
				invoke _hash_len16
				yv = rv0

				// out[0] = HashLen16(x + v_hi, w_hi) + y
				a0 = xv
				t0 = mem64[stack + frame.v_hi]
				a0 += t0
				a1 = mem64[stack + frame.w_hi]
				invoke _hash_len16
				rv0 += yv
				t1 = mem64[stack + frame.out_p]
				mem64[t1] = rv0

				// out[1] = HashLen16(x + w_hi, y + v_hi)
				a0 = xv
				t0 = mem64[stack + frame.w_hi]
				a0 += t0
				a1 = yv
				t0 = mem64[stack + frame.v_hi]
				a1 += t0
				invoke _hash_len16
				t1 = mem64[stack + frame.out_p]
				mem64[t1 + 8] = rv0
			end
		end
		ret
	end

// city128(arg0=src, arg1=len, arg2=out16)
city128:
	do
		frame save abi.lr, locals(seed_pair: u64[2]), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1

			a3 = a2
			if a1 >=u 16 then
				t0 = mem64[a0]
				mem64[stack + frame.seed_pair] = t0
				movi @t1, CITY_K0
				t0 = mem64[a0 + 8]
				t0 += t1
				mem64[stack + frame.seed_pair + 8] = t0
				a0 += 16
				a1 -= 16
			else
				movi @t0, CITY_K0
				movi @t1, CITY_K1
				mem64[stack + frame.seed_pair] = t0
				mem64[stack + frame.seed_pair + 8] = t1
			end
			addr_stack @a2, frame.seed_pair
			invoke _city128_with_seed
		end
		ret
	end
end
