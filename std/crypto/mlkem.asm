// std/crypto/mlkem.asm — Layer 1: Portable FIPS 203 ML-KEM (512 / 768 / 1024)
// Dependencies: std/crypto/sha3.asm, std/crypto/ct.asm
// Zero OS, zero libc, zero hidden heap allocation. Emits 0 bytes on import.
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`), --no-simd, pin-safe.
// Regions: text

module_version 1, 0, 0

import "std/crypto/sha3.asm" as sha3
import "std/crypto/ct.asm" as ct

// ============================================================================
// Layer 0: Constants & Structs
// ============================================================================

Q = 3329
N = 256
SS_SIZE = 32
SCRATCH_SIZE = 8192

MLKEM512_EK_SIZE = 800
MLKEM512_DK_SIZE = 1632
MLKEM512_CT_SIZE = 768

MLKEM768_EK_SIZE = 1184
MLKEM768_DK_SIZE = 2400
MLKEM768_CT_SIZE = 1088

MLKEM1024_EK_SIZE = 1568
MLKEM1024_DK_SIZE = 3168
MLKEM1024_CT_SIZE = 1568

_BARRETT_V = 1290167
_COMPRESS_M = 10321340
_INV_N128 = 3303

// Internal scratch buffer layout (total 8192 bytes, 16-byte aligned)
_SCR_VEC0 = 0
_SCR_VEC1 = 2048
_SCR_POLY0 = 4096
_SCR_POLY1 = 4608
_SCR_POLY2 = 5120
_SCR_CT_PRIME = 5632
_SCR_SHA3 = 7232
_SCR_PRF = 7456
_SCR_MH = 7712
_SCR_KR = 7776
_SCR_KBAR = 7840
_SCR_SEED = 7872

struct MlkemParams, layout=c
	level: u32
	_pad: u32
	ek: ptr
	dk: ptr
	ct_buf: ptr
	ss: ptr
	seed: ptr
	scratch: ptr
	scratch_len: usize
end
assert MlkemParams.SIZE == 64
assert MlkemParams.level == 0
assert MlkemParams._pad == 4
assert MlkemParams.ek == 8
assert MlkemParams.dk == 16
assert MlkemParams.ct_buf == 24
assert MlkemParams.ss == 32
assert MlkemParams.seed == 40
assert MlkemParams.scratch == 48
assert MlkemParams.scratch_len == 56

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _level_to_k
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _memcpy
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _poly_zero
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _poly_add
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _poly_sub
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _ntt
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _intt
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _poly_basemul_acc
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _byte_encode
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _byte_decode
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _poly_compress
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _poly_decompress
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _sample_ntt
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract _sample_cbd
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

contract _kpke_encrypt
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 1152
	stack_net 0
end

contract _kpke_decrypt
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function ek_size(level: u32): usize
contract ek_size
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function dk_size(level: u32): usize
contract dk_size
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function ct_size(level: u32): usize
contract ct_size
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function scratch_size(level: u32): usize
contract scratch_size
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function keygen_derand(p: *const MlkemParams): bool
contract keygen_derand
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 1152
	stack_net 0
end

// hydro: function encaps_derand(p: *const MlkemParams): bool
contract encaps_derand
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// hydro: function decaps(p: *const MlkemParams): bool
contract decaps
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 1344
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

align 16
_mlkem_zetas:
	word 1, 1729, 2580, 3289, 2642, 630, 1897, 848
	word 1062, 1919, 193, 797, 2786, 3260, 569, 1746
	word 296, 2447, 1339, 1476, 3046, 56, 2240, 1333
	word 1426, 2094, 535, 2882, 2393, 2879, 1974, 821
	word 289, 331, 3253, 1756, 1197, 2304, 2277, 2055
	word 650, 1977, 2513, 632, 2865, 33, 1320, 1915
	word 2319, 1435, 807, 452, 1438, 2868, 1534, 2402
	word 2647, 2617, 1481, 648, 2474, 3110, 1227, 910
	word 17, 2761, 583, 2649, 1637, 723, 2288, 1100
	word 1409, 2662, 3281, 233, 756, 2156, 3015, 3050
	word 1703, 1651, 2789, 1789, 1847, 952, 1461, 2687
	word 939, 2308, 2437, 2388, 733, 2337, 268, 641
	word 1584, 2298, 2037, 3220, 375, 2549, 2090, 1645
	word 1063, 319, 2773, 757, 2099, 561, 2466, 2594
	word 2804, 1092, 403, 1026, 1143, 2150, 2775, 886
	word 1722, 1212, 1874, 1029, 2110, 2935, 885, 2154

	// _level_to_k(arg0=level) -> ret0 (2, 3, 4, or 0)
	align 16
_level_to_k:
	do
		let lvl @ abi.arg0, res @ abi.ret0
		let lv @ abi.t0

		lv:32 := lvl:32
		res = 0
		match lv
			when 512 then
				res = 2
			when 768 then
				res = 3
			when 1024 then
				res = 4
		end
		ret
	end

// ek_size(arg0=level) -> ret0
align 16
ek_size:
	do
		let lvl @ abi.arg0, res @ abi.ret0
		let lv @ abi.t0

		lv:32 := lvl:32
		res = 0
		match lv
			when 512 then
				res = MLKEM512_EK_SIZE
			when 768 then
				res = MLKEM768_EK_SIZE
			when 1024 then
				res = MLKEM1024_EK_SIZE
		end
		ret
	end

// dk_size(arg0=level) -> ret0
align 16
dk_size:
	do
		let lvl @ abi.arg0, res @ abi.ret0
		let lv @ abi.t0

		lv:32 := lvl:32
		res = 0
		match lv
			when 512 then
				res = MLKEM512_DK_SIZE
			when 768 then
				res = MLKEM768_DK_SIZE
			when 1024 then
				res = MLKEM1024_DK_SIZE
		end
		ret
	end

// ct_size(arg0=level) -> ret0
align 16
ct_size:
	do
		let lvl @ abi.arg0, res @ abi.ret0
		let lv @ abi.t0

		lv:32 := lvl:32
		res = 0
		match lv
			when 512 then
				res = MLKEM512_CT_SIZE
			when 768 then
				res = MLKEM768_CT_SIZE
			when 1024 then
				res = MLKEM1024_CT_SIZE
		end
		ret
	end

// scratch_size(arg0=level) -> ret0
align 16
scratch_size:
	do
		let lvl @ abi.arg0, res @ abi.ret0
		let lv @ abi.t0

		lv:32 := lvl:32
		res = 0
		match lv
			when 512 then
				res = SCRATCH_SIZE
			when 768 then
				res = SCRATCH_SIZE
			when 1024 then
				res = SCRATCH_SIZE
		end
		ret
	end

// _memcpy(arg0=dst, arg1=src, arg2=len)
align 16
_memcpy:
	do
		let dst_p @ abi.arg0, src_p @ abi.arg1, len_v @ abi.arg2
		let idx @ abi.t0, bv @ abi.t1

		idx = 0
		while idx <u len_v do
			bv = mem8[src_p + idx]
			mem8[dst_p + idx] = bv
			idx += 1
		end
		ret
	end

// _poly_zero(arg0=poly)
align 16
_poly_zero:
	do
		let poly_p @ abi.arg0
		let idx @ abi.t0, zv @ abi.t1

		zv = 0
		idx = 0
		while idx <u 64 do
			mem64[poly_p + idx * 8] = zv
			idx += 1
		end
		ret
	end

// _poly_add(arg0=dst, arg1=src) — dst[i] = (dst[i] + src[i]) mod q (branchless)
align 16
_poly_add:
	do
		let dst_p @ abi.arg0, src_p @ abi.arg1
		let idx @ abi.arg2, qv @ abi.arg3
		let av @ abi.t0, bv @ abi.t1, mv @ abi.s0

		frame save abi.s0, align 16
			qv = Q
			idx = 0
			while idx <u N do
				av = mem16[dst_p + idx * 2]
				bv = mem16[src_p + idx * 2]
				av += bv
				av -= qv
				mv := av
				mv >>= 63
				bv = 0
				bv -= mv
				bv &= qv
				av += bv
				mem16[dst_p + idx * 2] = av
				idx += 1
			end
		end
		ret
	end

// _poly_sub(arg0=dst, arg1=src) — dst[i] = (dst[i] - src[i]) mod q (branchless)
align 16
_poly_sub:
	do
		let dst_p @ abi.arg0, src_p @ abi.arg1
		let idx @ abi.arg2, qv @ abi.arg3
		let av @ abi.t0, bv @ abi.t1, mv @ abi.s0

		frame save abi.s0, align 16
			qv = Q
			idx = 0
			while idx <u N do
				av = mem16[dst_p + idx * 2]
				bv = mem16[src_p + idx * 2]
				av -= bv
				mv := av
				mv >>= 63
				bv = 0
				bv -= mv
				bv &= qv
				av += bv
				mem16[dst_p + idx * 2] = av
				idx += 1
			end
		end
		ret
	end

// _ntt(arg0=poly) — FIPS 203 Algorithm 9 forward NTT in-place
align 16
_ntt:
	do
		let poly_in @ abi.arg0
		let poly_p @ abi.s0, ztab @ abi.s1, len_v @ abi.s2, start_v @ abi.s3, zi @ abi.s4
		let j_idx @ abi.arg0, j_end @ abi.arg1, zeta_v @ abi.arg2, qv @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_fj: u64), align 16
			poly_p := poly_in
			addr.near @ztab, _mlkem_zetas
			qv = Q

			zi = 1
			len_v = 128
			while len_v >=u 2 do
				start_v = 0
				while start_v <u N do
					zeta_v = mem16[ztab + zi * 2]
					zi += 1

					j_idx := start_v
					j_end := start_v
					j_end += len_v
					while j_idx <u j_end do
						// t = (zeta * f[j + len]) mod q
						t0 := j_idx
						t0 += len_v
						t0 = mem16[poly_p + t0 * 2]
						t0 *= zeta_v
						t1 := t0
						movi @qv, _BARRETT_V
						t1 *= qv
						qv = Q
						t1 >>= 32
						t1 *= qv
						t0 -= t1
						// branchless reduce [0, 2q-1] -> [0, q-1]
						t0 -= qv
						t1 := t0
						t1 >>= 63
						t1 *= qv
						t0 += t1

						// Save t = (zeta * f[j + len]) mod q
						mem64[stack + frame.tmp_fj] = t0

						// f[j + len] = (f[j] - t) mod q
						t1 = mem16[poly_p + j_idx * 2]
						t1 -= t0
						t0 := t1
						t0 >>= 63
						t0 *= qv
						t1 += t0
						t0 := j_idx
						t0 += len_v
						mem16[poly_p + t0 * 2] = t1

						// f[j] = (f[j] + t) mod q
						t1 = mem16[poly_p + j_idx * 2]
						t0 = mem64[stack + frame.tmp_fj]
						t1 += t0
						t1 -= qv
						t0 := t1
						t0 >>= 63
						t0 *= qv
						t1 += t0
						mem16[poly_p + j_idx * 2] = t1

						j_idx += 1
					end
					start_v += len_v
					start_v += len_v
				end
				len_v >>= 1
			end
		end
		ret
	end

// _intt(arg0=poly) — FIPS 203 Algorithm 10 inverse NTT in-place
align 16
_intt:
	do
		let poly_in @ abi.arg0
		let poly_p @ abi.s0, ztab @ abi.s1, len_v @ abi.s2, start_v @ abi.s3, zi @ abi.s4
		let j_idx @ abi.arg0, j_end @ abi.arg1, zeta_v @ abi.arg2, qv @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_a: u64), align 16
			poly_p := poly_in
			addr.near @ztab, _mlkem_zetas
			qv = Q

			zi = 127
			len_v = 2
			while len_v <=u 128 do
				start_v = 0
				while start_v <u N do
					zeta_v = mem16[ztab + zi * 2]
					zi -= 1

					j_idx := start_v
					j_end := start_v
					j_end += len_v
					while j_idx <u j_end do
						// t = f[j]
						t0 = mem16[poly_p + j_idx * 2]
						mem64[stack + frame.tmp_a] = t0

						// f[j + len]
						t1 := j_idx
						t1 += len_v
						t1 = mem16[poly_p + t1 * 2]

						// f[j] = (t + f[j + len]) mod q
						t0 += t1
						t0 -= qv
						t1 := t0
						t1 >>= 63
						t1 *= qv
						t0 += t1
						mem16[poly_p + j_idx * 2] = t0

						// diff = (f[j + len] - t) mod q
						t1 := j_idx
						t1 += len_v
						t0 = mem16[poly_p + t1 * 2]
						t1 = mem64[stack + frame.tmp_a]
						t0 -= t1
						t1 := t0
						t1 >>= 63
						t1 *= qv
						t0 += t1

						// f[j + len] = (zeta * diff) mod q
						t0 *= zeta_v
						t1 := t0
						movi @qv, _BARRETT_V
						t1 *= qv
						qv = Q
						t1 >>= 32
						t1 *= qv
						t0 -= t1
						t0 -= qv
						t1 := t0
						t1 >>= 63
						t1 *= qv
						t0 += t1

						t1 := j_idx
						t1 += len_v
						mem16[poly_p + t1 * 2] = t0

						j_idx += 1
					end
					start_v += len_v
					start_v += len_v
				end
				len_v <<= 1
			end

			// Multiply every coeff by 3303 = 128^-1 mod 3329
			zeta_v = _INV_N128
			j_idx = 0
			while j_idx <u N do
				t0 = mem16[poly_p + j_idx * 2]
				t0 *= zeta_v
				t1 := t0
				movi @qv, _BARRETT_V
				t1 *= qv
				qv = Q
				t1 >>= 32
				t1 *= qv
				t0 -= t1
				t0 -= qv
				t1 := t0
				t1 >>= 63
				t1 *= qv
				t0 += t1
				mem16[poly_p + j_idx * 2] = t0
				j_idx += 1
			end
		end
		ret
	end

// _poly_basemul_acc(arg0=acc, arg1=a, arg2=b) — FIPS 203 Alg 11+12 accumulate
align 16
_poly_basemul_acc:
	do
		let acc_in @ abi.arg0, a_in @ abi.arg1, b_in @ abi.arg2
		let acc_p @ abi.s0, a_p @ abi.s1, b_p @ abi.s2, ztab @ abi.s3, idx @ abi.s4
		let a0v @ abi.arg0, a1v @ abi.arg1, b0v @ abi.arg2, qv @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(b1v: u64, gam: u64), align 16
			acc_p := acc_in
			a_p := a_in
			b_p := b_in
			addr.near @ztab, _mlkem_zetas
			qv = Q

			idx = 0
			while idx <u 128 do
				// gamma = ZETAS[64 + (idx >> 1)], negated mod q if (idx & 1) == 1
				t0 := idx
				t0 >>= 1
				t0 += 64
				t0 = mem16[ztab + t0 * 2]
				t1 := idx
				t1 &= 1
				if t1 ~= 0 then
					t1 := qv
					t1 -= t0
					t0 := t1
				end
				mem64[stack + frame.gam] = t0

				// Load a0, a1, b0, b1 at index 2*idx, 2*idx+1
				t0 := idx
				t0 <<= 1
				a0v = mem16[a_p + t0 * 2]
				b0v = mem16[b_p + t0 * 2]
				t0 += 1
				a1v = mem16[a_p + t0 * 2]
				t1 = mem16[b_p + t0 * 2]
				mem64[stack + frame.b1v] = t1

				// p1 = (a1 * b1) mod q
				t0 := a1v
				t0 *= t1
				t1 := t0
				movi @qv, _BARRETT_V
				t1 *= qv
				qv = Q
				t1 >>= 32
				t1 *= qv
				t0 -= t1
				t0 -= qv
				t1 := t0
				t1 >>= 63
				t1 *= qv
				t0 += t1

				// p1 = (p1 * gamma) mod q
				t1 = mem64[stack + frame.gam]
				t0 *= t1
				t1 := t0
				movi @qv, _BARRETT_V
				t1 *= qv
				qv = Q
				t1 >>= 32
				t1 *= qv
				t0 -= t1
				t0 -= qv
				t1 := t0
				t1 >>= 63
				t1 *= qv
				t0 += t1

				// c0 = (a0 * b0 + p1 + acc[2*idx]) mod q
				t1 := a0v
				t1 *= b0v
				t0 += t1
				t1 := idx
				t1 <<= 1
				t1 = mem16[acc_p + t1 * 2]
				t0 += t1
				t1 := t0
				movi @qv, _BARRETT_V
				t1 *= qv
				qv = Q
				t1 >>= 32
				t1 *= qv
				t0 -= t1
				t0 -= qv
				t1 := t0
				t1 >>= 63
				t1 *= qv
				t0 += t1
				t1 := idx
				t1 <<= 1
				mem16[acc_p + t1 * 2] = t0

				// c1 = (a0 * b1 + a1 * b0 + acc[2*idx + 1]) mod q
				t0 := a0v
				t1 = mem64[stack + frame.b1v]
				t0 *= t1
				t1 := a1v
				t1 *= b0v
				t0 += t1
				t1 := idx
				t1 <<= 1
				t1 += 1
				t1 = mem16[acc_p + t1 * 2]
				t0 += t1
				t1 := t0
				movi @qv, _BARRETT_V
				t1 *= qv
				qv = Q
				t1 >>= 32
				t1 *= qv
				t0 -= t1
				t0 -= qv
				t1 := t0
				t1 >>= 63
				t1 *= qv
				t0 += t1
				t1 := idx
				t1 <<= 1
				t1 += 1
				mem16[acc_p + t1 * 2] = t0

				idx += 1
			end
		end
		ret
	end

// _byte_encode(arg0=out, arg1=poly, arg2=d) — FIPS 203 Alg 5 (d in {1,4,5,10,11,12})
align 16
_byte_encode:
	do
		let out_in @ abi.arg0, poly_in @ abi.arg1, d_in @ abi.arg2
		let out_p @ abi.s0, poly_p @ abi.s1, d_bits @ abi.s2, acc_v @ abi.s3, pow2 @ abi.s4
		let nbits @ abi.arg0, idx @ abi.arg1, pos @ abi.arg2, pow2d @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			out_p := out_in
			poly_p := poly_in
			d_bits := d_in

			// Compute pow2d = 1 << d_bits
			pow2d = 1
			t0 := d_bits
			while t0 ~= 0 do
				pow2d <<= 1
				t0 -= 1
			end

			acc_v = 0
			pow2 = 1
			nbits = 0
			pos = 0
			idx = 0
			while idx <u N do
				t0 = mem16[poly_p + idx * 2]
				t0 *= pow2
				acc_v |= t0
				nbits += d_bits
				pow2 *= pow2d
				while nbits >=u 8 do
					t1 := acc_v
					t1 &= 0xFF
					mem8[out_p + pos] = t1
					pos += 1
					acc_v >>= 8
					nbits -= 8
					pow2 >>= 8
				end
				idx += 1
			end
		end
		ret
	end

// _byte_decode(arg0=poly, arg1=in, arg2=d, arg3=check_mod) -> ret0 (1=ok, 0=invalid coeff>=q)
align 16
_byte_decode:
	do
		let poly_in @ abi.arg0, in_in @ abi.arg1, d_in @ abi.arg2, chk_in @ abi.arg3
		let poly_p @ abi.s0, in_p @ abi.s1, d_bits @ abi.s2, acc_v @ abi.s3, pow2 @ abi.s4
		let nbits @ abi.arg0, idx @ abi.arg1, pos @ abi.arg2, mask_v @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chk_v: u64, ok_v: u64), align 16
			poly_p := poly_in
			in_p := in_in
			d_bits := d_in
			mem64[stack + frame.chk_v] = chk_in
			t0 = 1
			mem64[stack + frame.ok_v] = t0

			// mask_v = (1 << d_bits) - 1
			mask_v = 1
			t0 := d_bits
			while t0 ~= 0 do
				mask_v <<= 1
				t0 -= 1
			end
			mask_v -= 1

			acc_v = 0
			pow2 = 1
			nbits = 0
			pos = 0
			idx = 0
			while idx <u N do
				while nbits <u d_bits do
					t0 = mem8[in_p + pos]
					pos += 1
					t0 *= pow2
					acc_v |= t0
					nbits += 8
					pow2 <<= 8
				end

				t0 := acc_v
				t0 &= mask_v
				nbits -= d_bits

				match d_bits
					when 1 then
						acc_v >>= 1
						pow2 >>= 1
					when 4 then
						acc_v >>= 4
						pow2 >>= 4
					when 5 then
						acc_v >>= 5
						pow2 >>= 5
					when 10 then
						acc_v >>= 10
						pow2 >>= 10
					when 11 then
						acc_v >>= 11
						pow2 >>= 11
					when 12 then
						acc_v >>= 12
						pow2 >>= 12
				end

				if d_bits == 12 then
					t1 = mem64[stack + frame.chk_v]
					if t1 ~= 0 then
						if t0 >=u Q then
							t1 = 0
							mem64[stack + frame.ok_v] = t1
						end
					else
						if t0 >=u Q then
							t0 -= Q
						end
					end
				end

				mem16[poly_p + idx * 2] = t0
				idx += 1
			end

			res = mem64[stack + frame.ok_v]
		end
		ret
	end

// _poly_compress(arg0=poly, arg1=d) — in-place FIPS 203 Compress_d (d in {1,4,5,10,11})
align 16
_poly_compress:
	do
		let poly_in @ abi.arg0, d_in @ abi.arg1
		let poly_p @ abi.s0, pow2d @ abi.s1, mask_v @ abi.s2, cmul @ abi.s3
		let idx @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			poly_p := poly_in
			pow2d = 1
			t0 := d_in
			while t0 ~= 0 do
				pow2d <<= 1
				t0 -= 1
			end
			mask_v := pow2d
			mask_v -= 1
			movi @cmul, _COMPRESS_M

			idx = 0
			while idx <u N do
				t0 = mem16[poly_p + idx * 2]
				t0 *= pow2d
				t0 += 1664
				t0 *= cmul
				t0 >>= 35
				t0 &= mask_v
				mem16[poly_p + idx * 2] = t0
				idx += 1
			end
		end
		ret
	end

// _poly_decompress(arg0=poly, arg1=d) — in-place FIPS 203 Decompress_d (d in {1,4,5,10,11})
align 16
_poly_decompress:
	do
		let poly_in @ abi.arg0, d_in @ abi.arg1
		let poly_p @ abi.s0, d_bits @ abi.s1, half_v @ abi.s2, qv @ abi.s3
		let idx @ abi.arg0, t0 @ abi.t0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			poly_p := poly_in
			d_bits := d_in
			qv = Q

			// half_v = 1 << (d_bits - 1)
			half_v = 1
			t0 := d_bits
			t0 -= 1
			while t0 ~= 0 do
				half_v <<= 1
				t0 -= 1
			end

			idx = 0
			while idx <u N do
				t0 = mem16[poly_p + idx * 2]
				t0 *= qv
				t0 += half_v
				match d_bits
					when 1 then
						t0 >>= 1
					when 4 then
						t0 >>= 4
					when 5 then
						t0 >>= 5
					when 10 then
						t0 >>= 10
					when 11 then
						t0 >>= 11
				end
				mem16[poly_p + idx * 2] = t0
				idx += 1
			end
		end
		ret
	end

// _sample_ntt(arg0=poly, arg1=rho, arg2=b0|(b1<<8), arg3=scratch) — FIPS 203 Alg 7
align 16
_sample_ntt:
	do
		let poly_in @ abi.arg0, rho_in @ abi.arg1, ij_in @ abi.arg2, scr_in @ abi.arg3
		let poly_p @ abi.s0, scr_p @ abi.s1, cnt @ abi.s2, pos @ abi.s3, buf_p @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ij_v: u64), align 16
			poly_p := poly_in
			scr_p := scr_in
			mem64[stack + frame.ij_v] = ij_in

			// Build 34-byte seed = rho[0..32] || b0 || b1 at scr_p + _SCR_SEED
			a0 = _SCR_SEED
			a0 += scr_p
			a1 := rho_in
			a2 = 32
			invoke _memcpy

			a0 = _SCR_SEED
			a0 += scr_p
			t0 = mem64[stack + frame.ij_v]
			t1 := t0
			t1 &= 0xFF
			mem8[a0 + 32] = t1
			t0 >>= 8
			t0 &= 0xFF
			mem8[a0 + 33] = t0

			// Initialize SHAKE128 and absorb 34-byte seed
			a0 = _SCR_SHA3
			a0 += scr_p
			invoke sha3.init_shake128

			a0 = _SCR_SHA3
			a0 += scr_p
			a1 = _SCR_SEED
			a1 += scr_p
			a2 = 34
			invoke sha3.absorb

			buf_p = _SCR_PRF
			buf_p += scr_p
			cnt = 0
			pos = 168

			while cnt <u N do
				if pos >=u 168 then
					a0 = _SCR_SHA3
					a0 += scr_p
					a1 := buf_p
					a2 = 168
					invoke sha3.squeeze
					pos = 0
				end

				// 3-byte chunk: b0, b1, b2
				// d1 = b0 + 256 * (b1 & 0x0F)
				t0 = mem8[buf_p + pos]
				pos += 1
				t1 = mem8[buf_p + pos]
				pos += 1
				a0 := t1
				a0 &= 0x0F
				a0 <<= 8
				a0 |= t0

				// d2 = (b1 >> 4) + 16 * b2
				t1 >>= 4
				t0 = mem8[buf_p + pos]
				pos += 1
				t0 <<= 4
				t0 |= t1

				if a0 <u Q then
					mem16[poly_p + cnt * 2] = a0
					cnt += 1
				end
				if cnt <u N then
					if t0 <u Q then
						mem16[poly_p + cnt * 2] = t0
						cnt += 1
					end
				end
			end
		end
		ret
	end

// _sample_cbd(arg0=poly, arg1=sigma, arg2=nonce|(eta<<8), arg3=scratch) — PRF + Alg 8
align 16
_sample_cbd:
	do
		let poly_in @ abi.arg0, sig_in @ abi.arg1, en_in @ abi.arg2, scr_in @ abi.arg3
		let poly_p @ abi.s0, buf_p @ abi.s1, eta_v @ abi.s2, idx @ abi.s3, qv @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nonce_v: u64, scr_v: u64), align 16
			poly_p := poly_in
			mem64[stack + frame.scr_v] = scr_in
			t0 := en_in
			t0 &= 0xFF
			mem64[stack + frame.nonce_v] = t0
			eta_v := en_in
			eta_v >>= 8

			// Build 33-byte PRF input = sigma[0..32] || nonce
			a0 = _SCR_SEED
			a0 += scr_in
			a1 := sig_in
			a2 = 32
			invoke _memcpy

			a0 = mem64[stack + frame.scr_v]
			t1 = _SCR_SEED
			a0 += t1
			t0 = mem64[stack + frame.nonce_v]
			mem8[a0 + 32] = t0

			// buf_p = scr + _SCR_PRF, out_len = 64 * eta
			buf_p = mem64[stack + frame.scr_v]
			t1 = _SCR_PRF
			buf_p += t1
			a1 = 33
			a2 := buf_p
			a3 := eta_v
			a3 <<= 6
			invoke sha3.shake256

			qv = Q
			if eta_v == 2 then
				// 128 bytes -> 256 coeffs (2 coeffs per byte)
				idx = 0
				while idx <u 128 do
					a0 = mem8[buf_p + idx]

					// coeff 2*idx: x = bit0 + bit1, y = bit2 + bit3
					t0 := a0
					t0 &= 1
					t1 := a0
					t1 >>= 1
					t1 &= 1
					t0 += t1

					t1 := a0
					t1 >>= 2
					t1 &= 1
					a1 := a0
					a1 >>= 3
					a1 &= 1
					t1 += a1

					t0 -= t1
					t1 := t0
					t1 >>= 63
					t1 *= qv
					t0 += t1
					a2 := idx
					a2 <<= 1
					mem16[poly_p + a2 * 2] = t0

					// coeff 2*idx + 1: x = bit4 + bit5, y = bit6 + bit7
					t0 := a0
					t0 >>= 4
					t0 &= 1
					t1 := a0
					t1 >>= 5
					t1 &= 1
					t0 += t1

					t1 := a0
					t1 >>= 6
					t1 &= 1
					a1 := a0
					a1 >>= 7
					a1 &= 1
					t1 += a1

					t0 -= t1
					t1 := t0
					t1 >>= 63
					t1 *= qv
					t0 += t1
					a2 += 1
					mem16[poly_p + a2 * 2] = t0

					idx += 1
				end
			else
				// eta == 3: 64 groups of 3 bytes -> 4 coeffs per group
				idx = 0
				while idx <u 64 do
					a2 := idx
					a2 += idx
					a2 += idx
					a0 = mem8[buf_p + a2]
					a2 += 1
					t0 = mem8[buf_p + a2]
					t0 <<= 8
					a0 |= t0
					a2 += 1
					t0 = mem8[buf_p + a2]
					t0 <<= 16
					a0 |= t0

					a3 = 0
					while a3 <u 4 do
						// x = bit0 + bit1 + bit2
						t0 := a0
						t0 &= 1
						t1 := a0
						t1 >>= 1
						t1 &= 1
						t0 += t1
						t1 := a0
						t1 >>= 2
						t1 &= 1
						t0 += t1

						// y = bit3 + bit4 + bit5
						t1 := a0
						t1 >>= 3
						t1 &= 1
						a1 := a0
						a1 >>= 4
						a1 &= 1
						t1 += a1
						a1 := a0
						a1 >>= 5
						a1 &= 1
						t1 += a1

						t0 -= t1
						t1 := t0
						t1 >>= 63
						t1 *= qv
						t0 += t1

						a2 := idx
						a2 <<= 2
						a2 += a3
						mem16[poly_p + a2 * 2] = t0

						a0 >>= 6
						a3 += 1
					end
					idx += 1
				end
			end
		end
		ret
	end

// _kpke_encrypt(arg0=k, arg1=ek, arg2=ct_out, arg3=scratch) -> ret0 (1=ok, 0=invalid ek)
// Expects m at scratch+_SCR_MH (32B) and r at scratch+_SCR_KR+32 (32B)
align 16
_kpke_encrypt:
	do
		let k_in @ abi.arg0, ek_in @ abi.arg1, ct_in @ abi.arg2, scr_in @ abi.arg3
		let k_val @ abi.s0, ek_p @ abi.s1, ct_p @ abi.s2, scr_p @ abi.s3, i_idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(j_idx: u64, eta1: u64, du_v: u64, dv_v: u64, rho_p: u64, r_p: u64), align 16
			k_val := k_in
			ek_p := ek_in
			ct_p := ct_in
			scr_p := scr_in

			// Derive parameter set constants from k_val
			if k_val == 2 then
				t0 = 3
				mem64[stack + frame.eta1] = t0
				t0 = 10
				mem64[stack + frame.du_v] = t0
				t0 = 4
				mem64[stack + frame.dv_v] = t0
			else
				t0 = 2
				mem64[stack + frame.eta1] = t0
				if k_val == 3 then
					t0 = 10
					mem64[stack + frame.du_v] = t0
					t0 = 4
					mem64[stack + frame.dv_v] = t0
				else
					t0 = 11
					mem64[stack + frame.du_v] = t0
					t0 = 5
					mem64[stack + frame.dv_v] = t0
				end
			end

			// rho_p = ek + 384 * k
			t0 := k_val
			t1 = 384
			t0 *= t1
			t0 += ek_p
			mem64[stack + frame.rho_p] = t0

			// r_p = scr + _SCR_KR + 32
			t0 = _SCR_KR
			t0 += scr_p
			t0 += 32
			mem64[stack + frame.r_p] = t0

			// 1. Decode t_hat[0..k-1] into _SCR_VEC0 with strict modulus check (< 3329)
			i_idx = 0
			while i_idx <u k_val do
				a0 := i_idx
				a0 <<= 9
				a0 += scr_p
				a1 := i_idx
				t0 = 384
				a1 *= t0
				a1 += ek_p
				a2 = 12
				a3 = 1
				invoke _byte_decode
				if res == 0 then
					res = 0
					goto _enc_done
				end
				i_idx += 1
			end

			// 2. Sample y[0..k-1] (eta1, nonces 0..k-1) into _SCR_VEC1 and NTT
			i_idx = 0
			while i_idx <u k_val do
				a0 := i_idx
				a0 <<= 9
				a0 += scr_p
				a0 += _SCR_VEC1
				a1 = mem64[stack + frame.r_p]
				a2 = mem64[stack + frame.eta1]
				a2 <<= 8
				a2 |= i_idx
				a3 := scr_p
				invoke _sample_cbd

				a0 := i_idx
				a0 <<= 9
				a0 += scr_p
				a0 += _SCR_VEC1
				invoke _ntt
				i_idx += 1
			end

			// 3. For each i in 0..k-1: u[i] = INTT(sum_j A^T[i][j] * y_hat[j]) + e1[i]
			//    Compress_du + ByteEncode_du -> ct_out[i * 32 * du]
			i_idx = 0
			while i_idx <u k_val do
				a0 = _SCR_POLY0
				a0 += scr_p
				t1 = 0
				t0 = 0
				while t0 <u 64 do
					mem64[a0 + t0 * 8] = t1
					t0 += 1
				end

				t0 = 0
				mem64[stack + frame.j_idx] = t0
				while t0 <u k_val do
					// SampleNTT(rho || i || j) -> _SCR_POLY1
					a0 = _SCR_POLY1
					a0 += scr_p
					a1 = mem64[stack + frame.rho_p]
					a2 := t0
					a2 <<= 8
					a2 |= i_idx
					a3 := scr_p
					invoke _sample_ntt

					// acc += _SCR_POLY1 * y_hat[j]
					a0 = _SCR_POLY0
					a0 += scr_p
					a1 = _SCR_POLY1
					a1 += scr_p
					a2 = mem64[stack + frame.j_idx]
					a2 <<= 9
					a2 += scr_p
					a2 += _SCR_VEC1
					invoke _poly_basemul_acc

					t0 = mem64[stack + frame.j_idx]
					t0 += 1
					mem64[stack + frame.j_idx] = t0
				end

				a0 = _SCR_POLY0
				a0 += scr_p
				invoke _intt

				// Sample e1[i] (eta2=2, nonce = k + i) -> _SCR_POLY2
				a0 = _SCR_POLY2
				a0 += scr_p
				a1 = mem64[stack + frame.r_p]
				a2 = 2
				a2 <<= 8
				t0 := k_val
				t0 += i_idx
				a2 |= t0
				a3 := scr_p
				invoke _sample_cbd

				a0 = _SCR_POLY0
				a0 += scr_p
				a1 = _SCR_POLY2
				a1 += scr_p
				invoke _poly_add

				a0 = _SCR_POLY0
				a0 += scr_p
				a1 = mem64[stack + frame.du_v]
				invoke _poly_compress

				// ct_out + i * (32 * du)
				a0 = mem64[stack + frame.du_v]
				a0 <<= 5
				a0 *= i_idx
				a0 += ct_p
				a1 = _SCR_POLY0
				a1 += scr_p
				a2 = mem64[stack + frame.du_v]
				invoke _byte_encode

				i_idx += 1
			end

			// 4. v = INTT(sum_j t_hat[j] * y_hat[j]) + e2 + Decompress_1(ByteDecode_1(m))
			a0 = _SCR_POLY0
			a0 += scr_p
			invoke _poly_zero

			i_idx = 0
			while i_idx <u k_val do
				a0 = _SCR_POLY0
				a0 += scr_p
				a1 := i_idx
				a1 <<= 9
				a1 += scr_p
				a2 := i_idx
				a2 <<= 9
				a2 += scr_p
				a2 += _SCR_VEC1
				invoke _poly_basemul_acc
				i_idx += 1
			end

			a0 = _SCR_POLY0
			a0 += scr_p
			invoke _intt

			// e2 (eta2=2, nonce = 2*k) -> _SCR_POLY2
			a0 = _SCR_POLY2
			a0 += scr_p
			a1 = mem64[stack + frame.r_p]
			a2 = 2
			a2 <<= 8
			t0 := k_val
			t0 <<= 1
			a2 |= t0
			a3 := scr_p
			invoke _sample_cbd

			a0 = _SCR_POLY0
			a0 += scr_p
			a1 = _SCR_POLY2
			a1 += scr_p
			invoke _poly_add

			// mu = Decompress_1(ByteDecode_1(m)) -> _SCR_POLY1
			a0 = _SCR_POLY1
			a0 += scr_p
			a1 = _SCR_MH
			a1 += scr_p
			a2 = 1
			a3 = 0
			invoke _byte_decode

			a0 = _SCR_POLY1
			a0 += scr_p
			a1 = 1
			invoke _poly_decompress

			a0 = _SCR_POLY0
			a0 += scr_p
			a1 = _SCR_POLY1
			a1 += scr_p
			invoke _poly_add

			// Compress_dv + ByteEncode_dv -> ct_out + 32 * du * k
			a0 = _SCR_POLY0
			a0 += scr_p
			a1 = mem64[stack + frame.dv_v]
			invoke _poly_compress

			a0 = mem64[stack + frame.du_v]
			a0 <<= 5
			a0 *= k_val
			a0 += ct_p
			a1 = _SCR_POLY0
			a1 += scr_p
			a2 = mem64[stack + frame.dv_v]
			invoke _byte_encode

			res = 1
		_enc_done:
		end
		ret
	end

// _kpke_decrypt(arg0=k, arg1=dk_pke, arg2=ct, arg3=scratch) — writes m' (32B) to scratch+_SCR_MH
align 16
_kpke_decrypt:
	do
		let k_in @ abi.arg0, dkp_in @ abi.arg1, ct_in @ abi.arg2, scr_in @ abi.arg3
		let k_val @ abi.s0, dkp_p @ abi.s1, ct_p @ abi.s2, scr_p @ abi.s3, i_idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(du_v: u64, dv_v: u64), align 16
			k_val := k_in
			dkp_p := dkp_in
			ct_p := ct_in
			scr_p := scr_in

			if k_val == 4 then
				t0 = 11
				mem64[stack + frame.du_v] = t0
				t0 = 5
				mem64[stack + frame.dv_v] = t0
			else
				t0 = 10
				mem64[stack + frame.du_v] = t0
				t0 = 4
				mem64[stack + frame.dv_v] = t0
			end

			a0 = _SCR_POLY0
			a0 += scr_p
			invoke _poly_zero

			// acc = sum_i s_hat[i] * NTT(u'[i])
			i_idx = 0
			while i_idx <u k_val do
				// u'[i] -> _SCR_POLY1
				a0 = _SCR_POLY1
				a0 += scr_p
				a1 = mem64[stack + frame.du_v]
				a1 <<= 5
				a1 *= i_idx
				a1 += ct_p
				a2 = mem64[stack + frame.du_v]
				a3 = 0
				invoke _byte_decode

				a0 = _SCR_POLY1
				a0 += scr_p
				a1 = mem64[stack + frame.du_v]
				invoke _poly_decompress

				a0 = _SCR_POLY1
				a0 += scr_p
				invoke _ntt

				// s_hat[i] -> _SCR_POLY2
				a0 = _SCR_POLY2
				a0 += scr_p
				a1 := i_idx
				t0 = 384
				a1 *= t0
				a1 += dkp_p
				a2 = 12
				a3 = 0
				invoke _byte_decode

				a0 = _SCR_POLY0
				a0 += scr_p
				a1 = _SCR_POLY2
				a1 += scr_p
				a2 = _SCR_POLY1
				a2 += scr_p
				invoke _poly_basemul_acc

				i_idx += 1
			end

			a0 = _SCR_POLY0
			a0 += scr_p
			invoke _intt

			// v' -> _SCR_POLY1
			a0 = _SCR_POLY1
			a0 += scr_p
			a1 = mem64[stack + frame.du_v]
			a1 <<= 5
			a1 *= k_val
			a1 += ct_p
			a2 = mem64[stack + frame.dv_v]
			a3 = 0
			invoke _byte_decode

			a0 = _SCR_POLY1
			a0 += scr_p
			a1 = mem64[stack + frame.dv_v]
			invoke _poly_decompress

			// w = v' - acc -> _SCR_POLY1
			a0 = _SCR_POLY1
			a0 += scr_p
			a1 = _SCR_POLY0
			a1 += scr_p
			invoke _poly_sub

			// m' = ByteEncode_1(Compress_1(w)) -> scratch + _SCR_MH
			a0 = _SCR_POLY1
			a0 += scr_p
			a1 = 1
			invoke _poly_compress

			a0 = _SCR_MH
			a0 += scr_p
			a1 = _SCR_POLY1
			a1 += scr_p
			a2 = 1
			invoke _byte_encode
		end
		ret
	end

// keygen_derand(arg0=p: *const MlkemParams) -> ret0 (bool)
// Uses seed[0..32] = d, seed[32..64] = z
align 16
keygen_derand:
	do
		let p_in @ abi.arg0
		let p_ptr @ abi.s0, k_val @ abi.s1, scr_p @ abi.s2, i_idx @ abi.s3, j_idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ek_p: u64, dk_p: u64, seed_p: u64, eta1: u64, ek_sz: u64), align 16
			p_ptr := p_in

			a0 = mem32[p_ptr + MlkemParams.level]
			invoke _level_to_k
			k_val := res
			if k_val == 0 then
				res = 0
				goto _kg_fail
			end

			t0 = mem64[p_ptr + MlkemParams.ek]
			mem64[stack + frame.ek_p] = t0
			if t0 == 0 then
				res = 0
				goto _kg_fail
			end
			t0 = mem64[p_ptr + MlkemParams.dk]
			mem64[stack + frame.dk_p] = t0
			if t0 == 0 then
				res = 0
				goto _kg_fail
			end
			t0 = mem64[p_ptr + MlkemParams.seed]
			mem64[stack + frame.seed_p] = t0
			if t0 == 0 then
				res = 0
				goto _kg_fail
			end
			scr_p = mem64[p_ptr + MlkemParams.scratch]
			if scr_p == 0 then
				res = 0
				goto _kg_fail
			end
			t0 = mem64[p_ptr + MlkemParams.scratch_len]
			a0 = SCRATCH_SIZE
			if t0 <u a0 then
				res = 0
				goto _kg_fail
			end

			// eta1 = 3 if k==2 else 2; ek_sz = 384*k + 32
			if k_val == 2 then
				t0 = 3
			else
				t0 = 2
			end
			mem64[stack + frame.eta1] = t0
			t0 := k_val
			t1 = 384
			t0 *= t1
			t0 += 32
			mem64[stack + frame.ek_sz] = t0

			// (rho, sigma) = G(d || k) -> scr + _SCR_KR (64B)
			a0 = _SCR_MH
			a0 += scr_p
			a1 = mem64[stack + frame.seed_p]
			a2 = 32
			invoke _memcpy
			a0 = _SCR_MH
			a0 += scr_p
			mem8[a0 + 32] = k_val
			a1 = 33
			a2 = _SCR_KR
			a2 += scr_p
			invoke sha3.sha3_512

			// Sample s[0..k-1] (eta1, nonces 0..k-1) -> _SCR_VEC0, NTT, encode into dk_pke
			i_idx = 0
			while i_idx <u k_val do
				a0 := i_idx
				a0 <<= 9
				a0 += scr_p
				a1 = _SCR_KR
				a1 += scr_p
				a1 += 32
				a2 = mem64[stack + frame.eta1]
				a2 <<= 8
				a2 |= i_idx
				a3 := scr_p
				invoke _sample_cbd

				a0 := i_idx
				a0 <<= 9
				a0 += scr_p
				invoke _ntt

				// dk_pke[384*i .. 384*(i+1)] = ByteEncode_12(s_hat[i])
				a0 := i_idx
				t0 = 384
				a0 *= t0
				t0 = mem64[stack + frame.dk_p]
				a0 += t0
				a1 := i_idx
				a1 <<= 9
				a1 += scr_p
				a2 = 12
				invoke _byte_encode

				i_idx += 1
			end

			// For each row i in 0..k-1:
			//   e_hat[i] = NTT(SamplePolyCBD_eta1(sigma, k + i)) -> _SCR_POLY0
			//   t_hat[i] = e_hat[i] + sum_j A[i][j] * s_hat[j]
			//   ek[384*i .. 384*(i+1)] = ByteEncode_12(t_hat[i])
			i_idx = 0
			while i_idx <u k_val do
				a0 = _SCR_POLY0
				a0 += scr_p
				a1 = _SCR_KR
				a1 += scr_p
				a1 += 32
				a2 = mem64[stack + frame.eta1]
				a2 <<= 8
				t0 := k_val
				t0 += i_idx
				a2 |= t0
				a3 := scr_p
				invoke _sample_cbd

				a0 = _SCR_POLY0
				a0 += scr_p
				invoke _ntt

				j_idx = 0
				while j_idx <u k_val do
					// A[i][j] = SampleNTT(rho || j || i) -> _SCR_POLY1
					a0 = _SCR_POLY1
					a0 += scr_p
					a1 = _SCR_KR
					a1 += scr_p
					a2 := i_idx
					a2 <<= 8
					a2 |= j_idx
					a3 := scr_p
					invoke _sample_ntt

					a0 = _SCR_POLY0
					a0 += scr_p
					a1 = _SCR_POLY1
					a1 += scr_p
					a2 := j_idx
					a2 <<= 9
					a2 += scr_p
					invoke _poly_basemul_acc

					j_idx += 1
				end

				a0 := i_idx
				t0 = 384
				a0 *= t0
				t0 = mem64[stack + frame.ek_p]
				a0 += t0
				a1 = _SCR_POLY0
				a1 += scr_p
				a2 = 12
				invoke _byte_encode

				i_idx += 1
			end

			// ek[384*k .. 384*k+32] = rho
			a0 := k_val
			t0 = 384
			a0 *= t0
			t0 = mem64[stack + frame.ek_p]
			a0 += t0
			a1 = _SCR_KR
			a1 += scr_p
			a2 = 32
			invoke _memcpy

			// dk = dk_pke (384k) || ek (384k+32) || H(ek) (32) || z (32)
			a0 := k_val
			t0 = 384
			a0 *= t0
			t0 = mem64[stack + frame.dk_p]
			a0 += t0
			a1 = mem64[stack + frame.ek_p]
			a2 = mem64[stack + frame.ek_sz]
			invoke _memcpy

			// H(ek) -> dk + 768k + 32
			a0 = mem64[stack + frame.ek_p]
			a1 = mem64[stack + frame.ek_sz]
			a2 := k_val
			t0 = 768
			a2 *= t0
			a2 += 32
			t0 = mem64[stack + frame.dk_p]
			a2 += t0
			invoke sha3.sha3_256

			// z = seed[32..64] -> dk + 768k + 64
			a0 := k_val
			t0 = 768
			a0 *= t0
			a0 += 64
			t0 = mem64[stack + frame.dk_p]
			a0 += t0
			a1 = mem64[stack + frame.seed_p]
			a1 += 32
			a2 = 32
			invoke _memcpy

			// Wipe scratch
			a0 := scr_p
			a1 = SCRATCH_SIZE
			invoke ct.memzero

			res = 1
		_kg_fail:
		end
		ret
	end

// encaps_derand(arg0=p: *const MlkemParams) -> ret0 (bool)
// Uses seed[0..32] = m
align 16
encaps_derand:
	do
		let p_in @ abi.arg0
		let p_ptr @ abi.s0, k_val @ abi.s1, scr_p @ abi.s2, ek_p @ abi.s3, ct_p @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ss_p: u64, seed_p: u64, ek_sz: u64, ok_v: u64), align 16
			p_ptr := p_in

			a0 = mem32[p_ptr + MlkemParams.level]
			invoke _level_to_k
			k_val := res
			if k_val == 0 then
				res = 0
				goto _encaps_fail
			end

			ek_p = mem64[p_ptr + MlkemParams.ek]
			if ek_p == 0 then
				res = 0
				goto _encaps_fail
			end
			ct_p = mem64[p_ptr + MlkemParams.ct_buf]
			if ct_p == 0 then
				res = 0
				goto _encaps_fail
			end
			t0 = mem64[p_ptr + MlkemParams.ss]
			mem64[stack + frame.ss_p] = t0
			if t0 == 0 then
				res = 0
				goto _encaps_fail
			end
			t0 = mem64[p_ptr + MlkemParams.seed]
			mem64[stack + frame.seed_p] = t0
			if t0 == 0 then
				res = 0
				goto _encaps_fail
			end
			scr_p = mem64[p_ptr + MlkemParams.scratch]
			if scr_p == 0 then
				res = 0
				goto _encaps_fail
			end
			t0 = mem64[p_ptr + MlkemParams.scratch_len]
			a0 = SCRATCH_SIZE
			if t0 <u a0 then
				res = 0
				goto _encaps_fail
			end

			// ek_sz = 384*k + 32
			t0 := k_val
			a0 = 384
			t0 *= a0
			t0 += 32
			mem64[stack + frame.ek_sz] = t0

			// scratch+_SCR_MH = m (32B) || H(ek) (32B)
			a0 = _SCR_MH
			a0 += scr_p
			a1 = mem64[stack + frame.seed_p]
			a2 = 32
			invoke _memcpy

			a0 := ek_p
			a1 = mem64[stack + frame.ek_sz]
			a2 = _SCR_MH
			a2 += scr_p
			a2 += 32
			invoke sha3.sha3_256

			// (K, r) = G(m || H(ek)) -> scratch + _SCR_KR
			a0 = _SCR_MH
			a0 += scr_p
			a1 = 64
			a2 = _SCR_KR
			a2 += scr_p
			invoke sha3.sha3_512

			// ct = K-PKE.Encrypt(ek, m, r) — also validates every 12-bit coeff of ek < 3329
			a0 := k_val
			a1 := ek_p
			a2 := ct_p
			a3 := scr_p
			invoke _kpke_encrypt
			mem64[stack + frame.ok_v] = res

			if res ~= 0 then
				a0 = mem64[stack + frame.ss_p]
				a1 = _SCR_KR
				a1 += scr_p
				a2 = 32
				invoke _memcpy
			end

			// Wipe scratch
			a0 := scr_p
			a1 = SCRATCH_SIZE
			invoke ct.memzero

			res = mem64[stack + frame.ok_v]
		_encaps_fail:
		end
		ret
	end

// decaps(arg0=p: *const MlkemParams) -> ret0 (bool)
// Constant-time Fujisaki-Okamoto implicit rejection via ct.eq + ct.cmov
align 16
decaps:
	do
		let p_in @ abi.arg0
		let p_ptr @ abi.s0, k_val @ abi.s1, scr_p @ abi.s2, dk_p @ abi.s3, ct_p @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ss_p: u64, ek_p: u64, h_p: u64, z_p: u64, ek_sz: u64, ct_sz: u64, eq_ok: u64), align 16
			p_ptr := p_in

			a0 = mem32[p_ptr + MlkemParams.level]
			invoke _level_to_k
			k_val := res
			if k_val == 0 then
				res = 0
				goto _decaps_fail
			end

			a0 = mem32[p_ptr + MlkemParams.level]
			invoke ct_size
			mem64[stack + frame.ct_sz] = res

			dk_p = mem64[p_ptr + MlkemParams.dk]
			if dk_p == 0 then
				res = 0
				goto _decaps_fail
			end
			ct_p = mem64[p_ptr + MlkemParams.ct_buf]
			if ct_p == 0 then
				res = 0
				goto _decaps_fail
			end
			t0 = mem64[p_ptr + MlkemParams.ss]
			mem64[stack + frame.ss_p] = t0
			if t0 == 0 then
				res = 0
				goto _decaps_fail
			end
			scr_p = mem64[p_ptr + MlkemParams.scratch]
			if scr_p == 0 then
				res = 0
				goto _decaps_fail
			end
			t0 = mem64[p_ptr + MlkemParams.scratch_len]
			a0 = SCRATCH_SIZE
			if t0 <u a0 then
				res = 0
				goto _decaps_fail
			end

			// Parse dk = dk_pke (384k) || ek_pke (384k+32) || h (32) || z (32)
			t0 := k_val
			a0 = 384
			t0 *= a0
			a1 := dk_p
			a1 += t0
			mem64[stack + frame.ek_p] = a1
			t0 += 32
			mem64[stack + frame.ek_sz] = t0

			a1 += t0
			mem64[stack + frame.h_p] = a1
			a1 += 32
			mem64[stack + frame.z_p] = a1

			// FIPS 203 §7.3 hash check: H(ek_pke) == h
			a0 = mem64[stack + frame.ek_p]
			a1 = mem64[stack + frame.ek_sz]
			a2 = _SCR_KBAR
			a2 += scr_p
			invoke sha3.sha3_256

			a0 = mem64[stack + frame.h_p]
			a1 = _SCR_KBAR
			a1 += scr_p
			a2 = 32
			invoke ct.eq
			if res == 0 then
				a0 := scr_p
				a1 = SCRATCH_SIZE
				invoke ct.memzero
				res = 0
				goto _decaps_fail
			end

			// 1. m' = K-PKE.Decrypt(dk_pke, c) -> scratch + _SCR_MH
			a0 := k_val
			a1 := dk_p
			a2 := ct_p
			a3 := scr_p
			invoke _kpke_decrypt

			// 2. (K', r') = G(m' || h) -> scratch + _SCR_KR
			a0 = _SCR_MH
			a0 += scr_p
			a0 += 32
			a1 = mem64[stack + frame.h_p]
			a2 = 32
			invoke _memcpy

			a0 = _SCR_MH
			a0 += scr_p
			a1 = 64
			a2 = _SCR_KR
			a2 += scr_p
			invoke sha3.sha3_512

			// 3. K_bar = J(z || c) = SHAKE256(z || c, 32) -> scratch + _SCR_KBAR
			a0 = _SCR_SHA3
			a0 += scr_p
			invoke sha3.init_shake256

			a0 = _SCR_SHA3
			a0 += scr_p
			a1 = mem64[stack + frame.z_p]
			a2 = 32
			invoke sha3.absorb

			a0 = _SCR_SHA3
			a0 += scr_p
			a1 := ct_p
			a2 = mem64[stack + frame.ct_sz]
			invoke sha3.absorb

			a0 = _SCR_SHA3
			a0 += scr_p
			a1 = _SCR_KBAR
			a1 += scr_p
			a2 = 32
			invoke sha3.finish

			// 4. c' = K-PKE.Encrypt(ek_pke, m', r') -> scratch + _SCR_CT_PRIME
			a0 := k_val
			a1 = mem64[stack + frame.ek_p]
			a2 = _SCR_CT_PRIME
			a2 += scr_p
			a3 := scr_p
			invoke _kpke_encrypt
			if res == 0 then
				a0 := scr_p
				a1 = SCRATCH_SIZE
				invoke ct.memzero
				res = 0
				goto _decaps_fail
			end

			// 5. Constant-time comparison c == c' and selection between K' and K_bar
			a0 := ct_p
			a1 = _SCR_CT_PRIME
			a1 += scr_p
			a2 = mem64[stack + frame.ct_sz]
			invoke ct.eq
			mem64[stack + frame.eq_ok] = res

			// Default ss = K_bar, then ct.cmov(ss, K', 32, eq_ok)
			a0 = mem64[stack + frame.ss_p]
			a1 = _SCR_KBAR
			a1 += scr_p
			a2 = 32
			invoke _memcpy

			a0 = mem64[stack + frame.ss_p]
			a1 = _SCR_KR
			a1 += scr_p
			a2 = 32
			a3 = mem64[stack + frame.eq_ok]
			invoke ct.cmov

			// Wipe scratch
			a0 := scr_p
			a1 = SCRATCH_SIZE
			invoke ct.memzero

			res = 1
		_decaps_fail:
		end
		ret
	end

end
