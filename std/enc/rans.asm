// std/enc/rans.asm — Layer 1: Freestanding 32-bit Byte-Aligned rANS Entropy Codec
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable 6-ABI (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`).
// Canonical Fabian Giesen / Jarek Duda formulation:
//   PROB_BITS = 12 (SCALE = 4096), BYTE_L = 1 << 23 (byte renormalization).
//   Division-free reciprocal multiplication in the hot encode loop; O(1) 4096-slot decode table.
//   Supports 1-way, 4-way, and 8-way interleaved lanes.
// Regions: text

module_version 1, 0, 0

PROB_BITS = 12
SCALE = 4096
SCALE_MASK = 4095
BYTE_L = 8388608
MAX_SYMS = 256

// ============================================================================
// Caller-Owned Structs
// ============================================================================

struct RansNorm, layout=c
	freqs: u16[256]
end

assert RansNorm.SIZE == 512
assert RansNorm.ALIGN == 2
assert RansNorm.freqs == 0

struct RansEncTable, layout=c
	start: u16[256]
	freq: u16[256]
	rcp_freq: u32[256]
	rcp_shift: u8[256]
	bias: u32[256]
	cmpl_freq: u16[256]
end

assert RansEncTable.SIZE == 3840
assert RansEncTable.ALIGN == 4
assert RansEncTable.start == 0
assert RansEncTable.freq == 512
assert RansEncTable.rcp_freq == 1024
assert RansEncTable.rcp_shift == 2048
assert RansEncTable.bias == 2304
assert RansEncTable.cmpl_freq == 3328

struct RansDecTable, layout=c
	sym: u8[4096]
	freq: u16[256]
	start: u16[256]
end

assert RansDecTable.SIZE == 5120
assert RansDecTable.ALIGN == 2
assert RansDecTable.sym == 0
assert RansDecTable.freq == 4096
assert RansDecTable.start == 4608

struct RansDecTableFast, layout=c
	lut: u32[4096]
end

assert RansDecTableFast.SIZE == 16384
assert RansDecTableFast.ALIGN == 4
assert RansDecTableFast.lut == 0

struct RansParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	table: ptr
end

assert RansParams.SIZE == 40
assert RansParams.ALIGN == 8
assert RansParams.src == 0
assert RansParams.src_len == 8
assert RansParams.dst == 16
assert RansParams.dst_cap == 24
assert RansParams.table == 32

struct RansDecParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	out_len: usize
	table: ptr
end

assert RansDecParams.SIZE == 40
assert RansDecParams.ALIGN == 8
assert RansDecParams.src == 0
assert RansDecParams.src_len == 8
assert RansDecParams.dst == 16
assert RansDecParams.out_len == 24
assert RansDecParams.table == 32

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function normalize_freqs(counts: *const u32, num_syms: u32, out_norm: *RansNorm): bool
contract normalize_freqs
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function build_enc_table(norm: *const RansNorm, out_enc: *RansEncTable): bool
contract build_enc_table
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function build_dec_table(norm: *const RansNorm, out_dec: *RansDecTable): bool
contract build_dec_table
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function build_dec_table_fast(norm: *const RansNorm, out_dec: *RansDecTableFast): bool
contract build_dec_table_fast
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function encode_1way(p: *const RansParams): (usize, bool)
contract encode_1way
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decode_1way(p: *const RansDecParams): bool
contract decode_1way
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function encode_4way(p: *const RansParams): (usize, bool)
contract encode_4way
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decode_4way(p: *const RansDecParams): bool
contract decode_4way
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function encode_8way(p: *const RansParams): (usize, bool)
contract encode_8way
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decode_8way(p: *const RansDecParams): bool
contract decode_8way
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decode_4way_fast(p: *const RansDecParams): bool
contract decode_4way_fast
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decode_8way_fast(p: *const RansDecParams): bool
contract decode_8way_fast
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _encode_nway
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _decode_nway
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

normalize_freqs:
	do
		let counts_in @ abi.arg0, nsyms_in @ abi.arg1, out_in @ abi.arg2
		let counts @ abi.s0, nsyms @ abi.s1, out @ abi.s2, total @ abi.s3, nsum @ abi.s4
		let idx @ abi.t0, val @ abi.t1, ptr_w @ abi.arg2, best_i @ abi.arg3
		let quo @ abi.ret0, best_v @ abi.arg0
		let res @ abi.ret0

		nsyms_in <<= 32
		nsyms_in >>= 32
		if counts_in == 0 then
			res = 0
			ret
		end
		if out_in == 0 then
			res = 0
			ret
		end
		if nsyms_in == 0 then
			res = 0
			ret
		end
		if nsyms_in >u MAX_SYMS then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			counts := counts_in
			nsyms := nsyms_in
			out := out_in

			// Zero out_norm (512 bytes = 64 * 8)
			idx = 0
			val = 0
			while idx <u RansNorm.SIZE do
				mem64[out + idx] = val
				idx += 8
			end

			// Compute total count in u64 and find highest-count symbol
			total = 0
			best_i = 0
			best_v = 0
			idx = 0
			while idx <u nsyms do
				ptr_w := idx
				ptr_w <<= 2
				val = mem32[counts + ptr_w]
				total += val
				if val >u best_v then
					best_v := val
					best_i := idx
				end
				idx += 1
			end

			if total == 0 then
				res = 0
			else
				// Initial scaling: f = max(1, (count * 4096) / total) for count > 0
				nsum = 0
				idx = 0
				while idx <u nsyms do
					ptr_w := idx
					ptr_w <<= 2
					val = mem32[counts + ptr_w]
					if val >u 0 then
						val <<= PROB_BITS
						if_arch x86_64
							mov rax, @val
							xor edx, edx
							div @total
						elseif_arch aarch64
							udiv @quo, @val, @total
						end
						if quo == 0 then
							quo = 1
						end
						ptr_w := idx
						ptr_w <<= 1
						mem16[out + ptr_w] = quo
						nsum += quo
					end
					idx += 1
				end

				// Adjust sum to exact SCALE (4096)
				val = SCALE
				if nsum <u val then
					val -= nsum
					ptr_w := best_i
					ptr_w <<= 1
					quo = mem16[out + ptr_w]
					quo += val
					mem16[out + ptr_w] = quo
				else
					while nsum >u SCALE_MASK do
						val = SCALE
						if nsum == val then
							break
						end
						best_i = 0
						best_v = 0
						idx = 0
						while idx <u nsyms do
							ptr_w := idx
							ptr_w <<= 1
							val = mem16[out + ptr_w]
							if val >u 1 then
								if val >u best_v then
									best_v := val
									best_i := idx
								end
							end
							idx += 1
						end
						ptr_w := best_i
						ptr_w <<= 1
						val = mem16[out + ptr_w]
						val -= 1
						mem16[out + ptr_w] = val
						nsum -= 1
					end
				end

				res = 1
			end
		end
		ret
	end

build_enc_table:
	do
		let norm_in @ abi.arg0, enc_in @ abi.arg1
		let norm @ abi.s0, enc @ abi.s1, cum @ abi.s2, idx @ abi.s3, freq @ abi.s4
		let val @ abi.t0, tmp @ abi.t1, sh @ abi.arg2, ptr_w @ abi.arg3
		let quo @ abi.ret0
		let res @ abi.ret0

		if norm_in == 0 then
			res = 0
			ret
		end
		if enc_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			norm := norm_in
			enc := enc_in

			// Validate sum(freqs) == 4096
			cum = 0
			idx = 0
			while idx <u MAX_SYMS do
				ptr_w := idx
				ptr_w <<= 1
				val = mem16[norm + ptr_w]
				cum += val
				idx += 1
			end

			val = SCALE
			if cum ~= val then
				res = 0
			else
				// Zero output table (3840 bytes = 480 * 8)
				idx = 0
				val = 0
				while idx <u RansEncTable.SIZE do
					mem64[enc + idx] = val
					idx += 8
				end

				cum = 0
				idx = 0
				while idx <u MAX_SYMS do
					ptr_w := idx
					ptr_w <<= 1
					freq = mem16[norm + ptr_w]

					// Store start[idx] and freq[idx]
					val := enc
					val += ptr_w
					mem16[val + RansEncTable.start] = cum
					mem16[val + RansEncTable.freq] = freq

					if freq >u 0 then
						// cmpl_freq = 4096 - freq
						tmp = SCALE
						tmp -= freq
						mem16[val + RansEncTable.cmpl_freq] = tmp

						if freq == 1 then
							// Exact division-free constants for freq == 1:
							// q = (x * 0xFFFFFFFF) >> 32 = x - 1; bias = start + 4095
							ptr_w := idx
							ptr_w <<= 2
							val := enc
							val += ptr_w
							movi @tmp, 0xFFFFFFFF
							mem32[val + RansEncTable.rcp_freq] = tmp
							tmp = 0
							ptr_w := enc
							ptr_w += idx
							mem8[ptr_w + RansEncTable.rcp_shift] = tmp
							tmp := cum
							tmp += SCALE_MASK
							mem32[val + RansEncTable.bias] = tmp
						else
							// shift = ceil(log2(freq)), rcp_shift = shift - 1
							// rcp_freq = ((1ULL << (shift + 31)) + freq - 1) / freq
							sh = 0
							tmp = 1
							while freq >u tmp do
								tmp <<= 1
								sh += 1
							end
							// Store rcp_shift = sh - 1 before x86 div clobbers rdx
							val := sh
							val -= 1
							ptr_w := enc
							ptr_w += idx
							mem8[ptr_w + RansEncTable.rcp_shift] = val

							val := sh
							val += 31
							tmp = 1
							if_arch x86_64
								mov rcx, @val
								shl @tmp, cl
							elseif_arch aarch64
								lsl @tmp, @tmp, @val
							end
							tmp += freq
							tmp -= 1
							if_arch x86_64
								mov rax, @tmp
								xor edx, edx
								div @freq
							elseif_arch aarch64
								udiv @quo, @tmp, @freq
							end

							ptr_w := idx
							ptr_w <<= 2
							val := enc
							val += ptr_w
							mem32[val + RansEncTable.rcp_freq] = quo
							mem32[val + RansEncTable.bias] = cum
						end
						cum += freq
					end

					idx += 1
				end

				res = 1
			end
		end
		ret
	end

build_dec_table:
	do
		let norm_in @ abi.arg0, dec_in @ abi.arg1
		let norm @ abi.s0, dec @ abi.s1, cum @ abi.s2, idx @ abi.s3
		let freq @ abi.t0, cnt @ abi.t1, ptr_w @ abi.arg2, end_pos @ abi.arg3
		let res @ abi.ret0

		if norm_in == 0 then
			res = 0
			ret
		end
		if dec_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			norm := norm_in
			dec := dec_in

			// Validate sum(freqs) == 4096
			cum = 0
			idx = 0
			while idx <u MAX_SYMS do
				ptr_w := idx
				ptr_w <<= 1
				freq = mem16[norm + ptr_w]
				cum += freq
				idx += 1
			end

			freq = SCALE
			if cum ~= freq then
				res = 0
			else
				cum = 0
				idx = 0
				while idx <u MAX_SYMS do
					ptr_w := idx
					ptr_w <<= 1
					freq = mem16[norm + ptr_w]

					cnt := dec
					cnt += ptr_w
					mem16[cnt + RansDecTable.freq] = freq
					mem16[cnt + RansDecTable.start] = cum

					end_pos := cum
					end_pos += freq
					while cum <u end_pos do
						mem8[dec + cum] = idx
						cum += 1
					end

					idx += 1
				end
				res = 1
			end
		end
		ret
	end

// Builds 16 KiB single-load u32[4096] decode LUT:
//   entry = ((freq - 1) << 20) | ((slot - start[sym]) << 8) | sym
// Exact for all freq in 1..4096 (including single-symbol freq == 4096).
build_dec_table_fast:
	do
		let norm_in @ abi.arg0, dec_in @ abi.arg1
		let norm @ abi.s0, dec @ abi.s1, cum @ abi.s2, idx @ abi.s3
		let freq @ abi.t0, entry @ abi.t1, ptr_w @ abi.arg2, end_pos @ abi.arg3
		let res @ abi.ret0

		if norm_in == 0 then
			res = 0
			ret
		end
		if dec_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			norm := norm_in
			dec := dec_in

			// Validate sum(freqs) == 4096
			cum = 0
			idx = 0
			while idx <u MAX_SYMS do
				ptr_w := idx
				ptr_w <<= 1
				freq = mem16[norm + ptr_w]
				cum += freq
				idx += 1
			end

			freq = SCALE
			if cum ~= freq then
				res = 0
			else
				cum = 0
				idx = 0
				while idx <u MAX_SYMS do
					ptr_w := idx
					ptr_w <<= 1
					freq = mem16[norm + ptr_w]
					if freq >u 0 then
						// entry = ((freq - 1) << 20) | sym; bias increments by +256 per slot
						entry := freq
						entry -= 1
						entry <<= 20
						entry |= idx
						end_pos := cum
						end_pos += freq
						ptr_w := cum
						ptr_w <<= 2
						while cum <u end_pos do
							mem32[dec + ptr_w] = entry
							entry += 256
							ptr_w += 4
							cum += 1
						end
					end
					idx += 1
				end
				res = 1
			end
		end
		ret
	end

encode_1way:
	do
		let p_in @ abi.arg0, n_arg @ abi.arg1
		frame save abi.lr, align 16
			n_arg = 1
			invoke _encode_nway
		end
		ret
	end

encode_4way:
	do
		let p_in @ abi.arg0, n_arg @ abi.arg1
		frame save abi.lr, align 16
			n_arg = 4
			invoke _encode_nway
		end
		ret
	end

encode_8way:
	do
		let p_in @ abi.arg0, n_arg @ abi.arg1
		frame save abi.lr, align 16
			n_arg = 8
			invoke _encode_nway
		end
		ret
	end

decode_1way:
	do
		let p_in @ abi.arg0, n_arg @ abi.arg1
		frame save abi.lr, align 16
			n_arg = 1
			invoke _decode_nway
		end
		ret
	end

// Unrolled 4-way rANS decoder (standard RansDecTable).
// Keeps all 4 lane states in registers (s0..s3), packs 4 decoded bytes into one mem32 store.
decode_4way:
	do
		let p_in @ abi.arg0
		let ln0 @ abi.s0, ln1 @ abi.s1, ln2 @ abi.s2, ln3 @ abi.s3, in_cur @ abi.s4
		let t2 @ abi.arg0, tbl @ abi.arg1, dst_cur @ abi.arg2, pack @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(states: u32[4], in_end: u64, in_safe: u64, dst_end4: u64, dst_end: u64, ok: u64), align 16
			tbl = mem64[p_in + RansDecParams.table]
			t0 = mem64[p_in + RansDecParams.src_len]
			in_cur = mem64[p_in + RansDecParams.src]
			dst_cur = mem64[p_in + RansDecParams.dst]
			t1 = mem64[p_in + RansDecParams.out_len]

			if tbl == 0 then
				res = 0
			elseif t1 == 0 then
				if t0 == 0 then
					res = 1
				else
					res = 0
				end
			elseif in_cur == 0 then
				res = 0
			elseif dst_cur == 0 then
				res = 0
			elseif t0 <u 16 then
				res = 0
			else
				// Compute in_end, in_safe (in_end - 8 when rem >= 8), dst_end, dst_end4
				t2 := in_cur
				t2 += t0
				mem64[stack + frame.in_end] = t2
				if t0 >=u 24 then
					t2 -= 8
					mem64[stack + frame.in_safe] = t2
				else
					t2 = 0
					mem64[stack + frame.in_safe] = t2
				end
				t2 := dst_cur
				t2 += t1
				mem64[stack + frame.dst_end] = t2
				t0 := t1
				t0 &= 3
				t2 -= t0
				mem64[stack + frame.dst_end4] = t2

				// Load initial 4 states and verify all >= BYTE_L
				ln0 = mem32[in_cur]
				ln1 = mem32[in_cur + 4]
				ln2 = mem32[in_cur + 8]
				ln3 = mem32[in_cur + 12]
				in_cur += 16
				movi @t0, BYTE_L
				if ln0 <u t0 then
					res = 0
				elseif ln1 <u t0 then
					res = 0
				elseif ln2 <u t0 then
					res = 0
				elseif ln3 <u t0 then
					res = 0
				else
					// Fast interior 4-way unrolled loop: 0 bounds checks, 0 state spills
					t0 = mem64[stack + frame.dst_end4]
					t1 = mem64[stack + frame.in_safe]
					while dst_cur <u t0 do
						if in_cur >u t1 then
							break
						end

						// Lane 0
						t0 := ln0
						t0 &= SCALE_MASK
						t1 = mem8[tbl + t0]
						pack := t1
						ln0 >>= PROB_BITS
						t1 <<= 1
						t1 += tbl
						t2 = mem16[t1 + RansDecTable.freq]
						if_arch x86_64
							imul @ln0, @t2
						elseif_arch aarch64
							mul @ln0, @ln0, @t2
						end
						ln0 += t0
						t2 = mem16[t1 + RansDecTable.start]
						ln0 -= t2
						movi @t0, BYTE_L
						while ln0 <u t0 do
							t1 = mem8[in_cur]
							in_cur += 1
							ln0 <<= 8
							ln0 |= t1
						end

						// Lane 1
						t0 := ln1
						t0 &= SCALE_MASK
						t1 = mem8[tbl + t0]
						t2 := t1
						t2 <<= 8
						pack |= t2
						ln1 >>= PROB_BITS
						t1 <<= 1
						t1 += tbl
						t2 = mem16[t1 + RansDecTable.freq]
						if_arch x86_64
							imul @ln1, @t2
						elseif_arch aarch64
							mul @ln1, @ln1, @t2
						end
						ln1 += t0
						t2 = mem16[t1 + RansDecTable.start]
						ln1 -= t2
						movi @t0, BYTE_L
						while ln1 <u t0 do
							t1 = mem8[in_cur]
							in_cur += 1
							ln1 <<= 8
							ln1 |= t1
						end

						// Lane 2
						t0 := ln2
						t0 &= SCALE_MASK
						t1 = mem8[tbl + t0]
						t2 := t1
						t2 <<= 16
						pack |= t2
						ln2 >>= PROB_BITS
						t1 <<= 1
						t1 += tbl
						t2 = mem16[t1 + RansDecTable.freq]
						if_arch x86_64
							imul @ln2, @t2
						elseif_arch aarch64
							mul @ln2, @ln2, @t2
						end
						ln2 += t0
						t2 = mem16[t1 + RansDecTable.start]
						ln2 -= t2
						movi @t0, BYTE_L
						while ln2 <u t0 do
							t1 = mem8[in_cur]
							in_cur += 1
							ln2 <<= 8
							ln2 |= t1
						end

						// Lane 3
						t0 := ln3
						t0 &= SCALE_MASK
						t1 = mem8[tbl + t0]
						t2 := t1
						t2 <<= 24
						pack |= t2
						ln3 >>= PROB_BITS
						t1 <<= 1
						t1 += tbl
						t2 = mem16[t1 + RansDecTable.freq]
						if_arch x86_64
							imul @ln3, @t2
						elseif_arch aarch64
							mul @ln3, @ln3, @t2
						end
						ln3 += t0
						t2 = mem16[t1 + RansDecTable.start]
						ln3 -= t2
						movi @t0, BYTE_L
						while ln3 <u t0 do
							t1 = mem8[in_cur]
							in_cur += 1
							ln3 <<= 8
							ln3 |= t1
						end

						mem32[dst_cur] = pack
						dst_cur += 4
						t0 = mem64[stack + frame.dst_end4]
						t1 = mem64[stack + frame.in_safe]
					end

					// Spill states for checked scalar tail (final <8 input bytes & out_len & 3)
					addr_stack @t0, frame.states
					mem32[t0] = ln0
					mem32[t0 + 4] = ln1
					mem32[t0 + 8] = ln2
					mem32[t0 + 12] = ln3

					// Reuse ln0=st_base, ln1=dst_end, ln2=in_end, ln3=lane_idx
					ln0 := t0
					ln1 = mem64[stack + frame.dst_end]
					ln2 = mem64[stack + frame.in_end]
					ln3 = 0
					t0 = 1
					mem64[stack + frame.ok] = t0
					while dst_cur <u ln1 do
						pack := ln3
						pack &= 3
						pack <<= 2
						t0 = mem32[ln0 + pack]

						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						mem8[dst_cur] = t2
						dst_cur += 1

						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						pack = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @pack
						elseif_arch aarch64
							mul @t0, @t0, @pack
						end
						t0 += t1
						pack = mem16[t2 + RansDecTable.start]
						t0 -= pack

						movi @t1, BYTE_L
						while t0 <u t1 do
							if in_cur >=u ln2 then
								t2 = 0
								mem64[stack + frame.ok] = t2
								break
							end
							t2 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t2
						end
						t2 = mem64[stack + frame.ok]
						if t2 == 0 then
							break
						end
						pack := ln3
						pack &= 3
						pack <<= 2
						mem32[ln0 + pack] = t0
						ln3 += 1
					end

					res = mem64[stack + frame.ok]
					if res ~= 0 then
						if in_cur ~= ln2 then
							res = 0
						else
							movi @t1, BYTE_L
							t0 = mem32[ln0]
							if t0 ~= t1 then
								res = 0
							else
								t0 = mem32[ln0 + 4]
								if t0 ~= t1 then
									res = 0
								else
									t0 = mem32[ln0 + 8]
									if t0 ~= t1 then
										res = 0
									else
										t0 = mem32[ln0 + 12]
										if t0 ~= t1 then
											res = 0
										end
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// Unrolled 8-way rANS decoder (standard RansDecTable).
// Decodes 8 symbols per iteration into one mem64 store.
decode_8way:
	do
		let p_in @ abi.arg0
		let in_cur @ abi.s0, st_base @ abi.s1, tbl @ abi.s2, dst_cur @ abi.s3, pack @ abi.s4
		let t3 @ abi.arg0, byte_l @ abi.arg1, t2 @ abi.arg2, in_safe @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(states: u32[8], in_end: u64, dst_end8: u64, dst_end: u64, ok: u64), align 16
			tbl = mem64[p_in + RansDecParams.table]
			t0 = mem64[p_in + RansDecParams.src_len]
			in_cur = mem64[p_in + RansDecParams.src]
			dst_cur = mem64[p_in + RansDecParams.dst]
			t1 = mem64[p_in + RansDecParams.out_len]

			if tbl == 0 then
				res = 0
			elseif t1 == 0 then
				if t0 == 0 then
					res = 1
				else
					res = 0
				end
			elseif in_cur == 0 then
				res = 0
			elseif dst_cur == 0 then
				res = 0
			elseif t0 <u 32 then
				res = 0
			else
				in_safe := in_cur
				in_safe += t0
				mem64[stack + frame.in_end] = in_safe
				if t0 >=u 48 then
					in_safe -= 16
				else
					in_safe = 0
				end
				t2 := dst_cur
				t2 += t1
				mem64[stack + frame.dst_end] = t2
				t0 := t1
				t0 &= 7
				t2 -= t0
				mem64[stack + frame.dst_end8] = t2

				// Load initial 8 states and verify all >= BYTE_L
				addr_stack @st_base, frame.states
				movi @byte_l, BYTE_L
				t0 = 0
				t1 = 1
				while t0 <u 32 do
					t2 = mem32[in_cur + t0]
					if t2 <u byte_l then
						t1 = 0
						break
					end
					mem32[st_base + t0] = t2
					t0 += 4
				end
				in_cur += 32

				if t1 == 0 then
					res = 0
				else
					// Fast interior 8-way unrolled loop: 0 bounds checks, 1 mem64 store per 8 bytes
					t0 = mem64[stack + frame.dst_end8]
					while dst_cur <u t0 do
						if in_cur >u in_safe then
							break
						end

						// Lane 0..7 unrolled
						t0 = mem32[st_base]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						pack := t2
						pack <<= 56
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base] = t0

						t0 = mem32[st_base + 4]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						t3 := t2
						t3 <<= 56
						pack >>= 8
						pack |= t3
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 4] = t0

						t0 = mem32[st_base + 8]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						t3 := t2
						t3 <<= 56
						pack >>= 8
						pack |= t3
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 8] = t0

						t0 = mem32[st_base + 12]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						t3 := t2
						t3 <<= 56
						pack >>= 8
						pack |= t3
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 12] = t0

						t0 = mem32[st_base + 16]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						t3 := t2
						t3 <<= 56
						pack >>= 8
						pack |= t3
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 16] = t0

						t0 = mem32[st_base + 20]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						t3 := t2
						t3 <<= 56
						pack >>= 8
						pack |= t3
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 20] = t0

						t0 = mem32[st_base + 24]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						t3 := t2
						t3 <<= 56
						pack >>= 8
						pack |= t3
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 24] = t0

						t0 = mem32[st_base + 28]
						t1 := t0
						t1 &= SCALE_MASK
						t2 = mem8[tbl + t1]
						t3 := t2
						t3 <<= 56
						pack >>= 8
						pack |= t3
						t0 >>= PROB_BITS
						t2 <<= 1
						t2 += tbl
						t3 = mem16[t2 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t3
						elseif_arch aarch64
							mul @t0, @t0, @t3
						end
						t0 += t1
						t3 = mem16[t2 + RansDecTable.start]
						t0 -= t3
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 28] = t0

						mem64[dst_cur] = pack
						dst_cur += 8
						t0 = mem64[stack + frame.dst_end8]
					end

					// Checked scalar tail (reuse in_safe=in_end, pack=lane_idx)
					in_safe = mem64[stack + frame.in_end]
					pack = 0
					t0 = 1
					mem64[stack + frame.ok] = t0
					t0 = mem64[stack + frame.dst_end]
					while dst_cur <u t0 do
						t2 := pack
						t2 &= 7
						t2 <<= 2
						t0 = mem32[st_base + t2]

						t1 := t0
						t1 &= SCALE_MASK
						t3 = mem8[tbl + t1]
						mem8[dst_cur] = t3
						dst_cur += 1

						t0 >>= PROB_BITS
						t3 <<= 1
						t3 += tbl
						t2 = mem16[t3 + RansDecTable.freq]
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t0 += t1
						t2 = mem16[t3 + RansDecTable.start]
						t0 -= t2

						while t0 <u byte_l do
							if in_cur >=u in_safe then
								t2 = 0
								mem64[stack + frame.ok] = t2
								break
							end
							t2 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t2
						end
						t2 = mem64[stack + frame.ok]
						if t2 == 0 then
							break
						end
						t2 := pack
						t2 &= 7
						t2 <<= 2
						mem32[st_base + t2] = t0
						pack += 1
						t0 = mem64[stack + frame.dst_end]
					end

					t0 = mem64[stack + frame.ok]
					if t0 == 0 then
						res = 0
					elseif in_cur ~= in_safe then
						res = 0
					else
						t2 = 1
						t0 = 0
						while t0 <u 32 do
							t1 = mem32[st_base + t0]
							if t1 ~= byte_l then
								t2 = 0
								break
							end
							t0 += 4
						end
						res := t2
					end
				end
			end
		end
		ret
	end

// Unrolled 4-way rANS decoder using 16 KiB single-load RansDecTableFast.
// Keeps all 4 lane states in registers (s0..s3), BYTE_L in arg0, 1 mem32 load per symbol, 1 mem32 store per 4 bytes.
decode_4way_fast:
	do
		let p_in @ abi.arg0
		let ln0 @ abi.s0, ln1 @ abi.s1, ln2 @ abi.s2, ln3 @ abi.s3, in_cur @ abi.s4
		let byte_l @ abi.arg0, tbl @ abi.arg1, dst_cur @ abi.arg2, pack @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(states: u32[4], in_end: u64, in_safe: u64, dst_end4: u64, dst_end: u64, ok: u64), align 16
			tbl = mem64[p_in + RansDecParams.table]
			t0 = mem64[p_in + RansDecParams.src_len]
			in_cur = mem64[p_in + RansDecParams.src]
			dst_cur = mem64[p_in + RansDecParams.dst]
			t1 = mem64[p_in + RansDecParams.out_len]

			if tbl == 0 then
				res = 0
			elseif t1 == 0 then
				if t0 == 0 then
					res = 1
				else
					res = 0
				end
			elseif in_cur == 0 then
				res = 0
			elseif dst_cur == 0 then
				res = 0
			elseif t0 <u 16 then
				res = 0
			else
				byte_l := in_cur
				byte_l += t0
				mem64[stack + frame.in_end] = byte_l
				if t0 >=u 24 then
					byte_l -= 8
					mem64[stack + frame.in_safe] = byte_l
				else
					byte_l = 0
					mem64[stack + frame.in_safe] = byte_l
				end
				byte_l := dst_cur
				byte_l += t1
				mem64[stack + frame.dst_end] = byte_l
				t0 := t1
				t0 &= 3
				byte_l -= t0
				mem64[stack + frame.dst_end4] = byte_l

				ln0 = mem32[in_cur]
				ln1 = mem32[in_cur + 4]
				ln2 = mem32[in_cur + 8]
				ln3 = mem32[in_cur + 12]
				in_cur += 16
				movi @byte_l, BYTE_L
				if ln0 <u byte_l then
					res = 0
				elseif ln1 <u byte_l then
					res = 0
				elseif ln2 <u byte_l then
					res = 0
				elseif ln3 <u byte_l then
					res = 0
				else
					// Fast interior 4-way single-load LUT loop
					t0 = mem64[stack + frame.dst_end4]
					t1 = mem64[stack + frame.in_safe]
					while dst_cur <u t0 do
						if in_cur >u t1 then
							break
						end

						// Lane 0
						t0 := ln0
						t0 &= SCALE_MASK
						t0 <<= 2
						t0 = mem32[tbl + t0]
						pack := t0
						pack &= 255
						ln0 >>= PROB_BITS
						t1 := t0
						t1 >>= 20
						t1 += 1
						if_arch x86_64
							imul @ln0, @t1
						elseif_arch aarch64
							mul @ln0, @ln0, @t1
						end
						t0 >>= 8
						t0 &= SCALE_MASK
						ln0 += t0
						while ln0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							ln0 <<= 8
							ln0 |= t1
						end

						// Lane 1
						t0 := ln1
						t0 &= SCALE_MASK
						t0 <<= 2
						t0 = mem32[tbl + t0]
						t1 := t0
						t1 &= 255
						t1 <<= 8
						pack |= t1
						ln1 >>= PROB_BITS
						t1 := t0
						t1 >>= 20
						t1 += 1
						if_arch x86_64
							imul @ln1, @t1
						elseif_arch aarch64
							mul @ln1, @ln1, @t1
						end
						t0 >>= 8
						t0 &= SCALE_MASK
						ln1 += t0
						while ln1 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							ln1 <<= 8
							ln1 |= t1
						end

						// Lane 2
						t0 := ln2
						t0 &= SCALE_MASK
						t0 <<= 2
						t0 = mem32[tbl + t0]
						t1 := t0
						t1 &= 255
						t1 <<= 16
						pack |= t1
						ln2 >>= PROB_BITS
						t1 := t0
						t1 >>= 20
						t1 += 1
						if_arch x86_64
							imul @ln2, @t1
						elseif_arch aarch64
							mul @ln2, @ln2, @t1
						end
						t0 >>= 8
						t0 &= SCALE_MASK
						ln2 += t0
						while ln2 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							ln2 <<= 8
							ln2 |= t1
						end

						// Lane 3
						t0 := ln3
						t0 &= SCALE_MASK
						t0 <<= 2
						t0 = mem32[tbl + t0]
						t1 := t0
						t1 &= 255
						t1 <<= 24
						pack |= t1
						ln3 >>= PROB_BITS
						t1 := t0
						t1 >>= 20
						t1 += 1
						if_arch x86_64
							imul @ln3, @t1
						elseif_arch aarch64
							mul @ln3, @ln3, @t1
						end
						t0 >>= 8
						t0 &= SCALE_MASK
						ln3 += t0
						while ln3 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							ln3 <<= 8
							ln3 |= t1
						end

						mem32[dst_cur] = pack
						dst_cur += 4
						t0 = mem64[stack + frame.dst_end4]
						t1 = mem64[stack + frame.in_safe]
					end

					// Spill states for checked scalar tail
					addr_stack @t0, frame.states
					mem32[t0] = ln0
					mem32[t0 + 4] = ln1
					mem32[t0 + 8] = ln2
					mem32[t0 + 12] = ln3

					ln0 := t0
					ln1 = mem64[stack + frame.dst_end]
					ln2 = mem64[stack + frame.in_end]
					ln3 = 0
					t0 = 1
					mem64[stack + frame.ok] = t0
					while dst_cur <u ln1 do
						pack := ln3
						pack &= 3
						pack <<= 2
						t0 = mem32[ln0 + pack]

						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						mem8[dst_cur] = t1
						dst_cur += 1

						t0 >>= PROB_BITS
						pack := t1
						pack >>= 20
						pack += 1
						if_arch x86_64
							imul @t0, @pack
						elseif_arch aarch64
							mul @t0, @t0, @pack
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1

						while t0 <u byte_l do
							if in_cur >=u ln2 then
								t1 = 0
								mem64[stack + frame.ok] = t1
								break
							end
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						t1 = mem64[stack + frame.ok]
						if t1 == 0 then
							break
						end
						pack := ln3
						pack &= 3
						pack <<= 2
						mem32[ln0 + pack] = t0
						ln3 += 1
					end

					t0 = mem64[stack + frame.ok]
					if t0 == 0 then
						res = 0
					elseif in_cur ~= ln2 then
						res = 0
					else
						t1 = 1
						t0 = mem32[ln0]
						if t0 ~= byte_l then
							t1 = 0
						else
							t0 = mem32[ln0 + 4]
							if t0 ~= byte_l then
								t1 = 0
							else
								t0 = mem32[ln0 + 8]
								if t0 ~= byte_l then
									t1 = 0
								else
									t0 = mem32[ln0 + 12]
									if t0 ~= byte_l then
										t1 = 0
									end
								end
							end
						end
						res := t1
					end
				end
			end
		end
		ret
	end

// Unrolled 8-way rANS decoder using 16 KiB single-load RansDecTableFast.
// 1 mem32 load per symbol, 1 mem64 store per 8 decoded bytes.
decode_8way_fast:
	do
		let p_in @ abi.arg0
		let in_cur @ abi.s0, in_safe @ abi.s1, tbl @ abi.s2, dst_cur @ abi.s3, pack @ abi.s4
		let st_base @ abi.arg0, byte_l @ abi.arg1, t2 @ abi.arg2, dst_end8 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(states: u32[8], in_end: u64, dst_end: u64, ok: u64), align 16
			tbl = mem64[p_in + RansDecParams.table]
			t0 = mem64[p_in + RansDecParams.src_len]
			in_cur = mem64[p_in + RansDecParams.src]
			dst_cur = mem64[p_in + RansDecParams.dst]
			t1 = mem64[p_in + RansDecParams.out_len]

			if tbl == 0 then
				res = 0
			elseif t1 == 0 then
				if t0 == 0 then
					res = 1
				else
					res = 0
				end
			elseif in_cur == 0 then
				res = 0
			elseif dst_cur == 0 then
				res = 0
			elseif t0 <u 32 then
				res = 0
			else
				in_safe := in_cur
				in_safe += t0
				mem64[stack + frame.in_end] = in_safe
				if t0 >=u 48 then
					in_safe -= 16
				else
					in_safe = 0
				end
				dst_end8 := dst_cur
				dst_end8 += t1
				mem64[stack + frame.dst_end] = dst_end8
				t0 := t1
				t0 &= 7
				dst_end8 -= t0

				addr_stack @st_base, frame.states
				movi @byte_l, BYTE_L
				t0 = 0
				t1 = 1
				while t0 <u 32 do
					t2 = mem32[in_cur + t0]
					if t2 <u byte_l then
						t1 = 0
						break
					end
					mem32[st_base + t0] = t2
					t0 += 4
				end
				in_cur += 32

				if t1 == 0 then
					res = 0
				else
					while dst_cur <u dst_end8 do
						if in_cur >u in_safe then
							break
						end

						// Lane 0
						t0 = mem32[st_base]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						pack := t1
						pack &= 255
						pack <<= 56
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base] = t0

						// Lane 1
						t0 = mem32[st_base + 4]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						t2 := t1
						t2 &= 255
						t2 <<= 56
						pack >>= 8
						pack |= t2
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 4] = t0

						// Lane 2
						t0 = mem32[st_base + 8]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						t2 := t1
						t2 &= 255
						t2 <<= 56
						pack >>= 8
						pack |= t2
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 8] = t0

						// Lane 3
						t0 = mem32[st_base + 12]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						t2 := t1
						t2 &= 255
						t2 <<= 56
						pack >>= 8
						pack |= t2
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 12] = t0

						// Lane 4
						t0 = mem32[st_base + 16]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						t2 := t1
						t2 &= 255
						t2 <<= 56
						pack >>= 8
						pack |= t2
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 16] = t0

						// Lane 5
						t0 = mem32[st_base + 20]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						t2 := t1
						t2 &= 255
						t2 <<= 56
						pack >>= 8
						pack |= t2
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 20] = t0

						// Lane 6
						t0 = mem32[st_base + 24]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						t2 := t1
						t2 &= 255
						t2 <<= 56
						pack >>= 8
						pack |= t2
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 24] = t0

						// Lane 7
						t0 = mem32[st_base + 28]
						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						t2 := t1
						t2 &= 255
						t2 <<= 56
						pack >>= 8
						pack |= t2
						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1
						while t0 <u byte_l do
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						mem32[st_base + 28] = t0

						mem64[dst_cur] = pack
						dst_cur += 8
					end

					// Checked scalar tail
					in_safe = mem64[stack + frame.in_end]
					dst_end8 = mem64[stack + frame.dst_end]
					pack = 0
					t0 = 1
					mem64[stack + frame.ok] = t0
					while dst_cur <u dst_end8 do
						t2 := pack
						t2 &= 7
						t2 <<= 2
						t0 = mem32[st_base + t2]

						t1 := t0
						t1 &= SCALE_MASK
						t1 <<= 2
						t1 = mem32[tbl + t1]
						mem8[dst_cur] = t1
						dst_cur += 1

						t0 >>= PROB_BITS
						t2 := t1
						t2 >>= 20
						t2 += 1
						if_arch x86_64
							imul @t0, @t2
						elseif_arch aarch64
							mul @t0, @t0, @t2
						end
						t1 >>= 8
						t1 &= SCALE_MASK
						t0 += t1

						while t0 <u byte_l do
							if in_cur >=u in_safe then
								t1 = 0
								mem64[stack + frame.ok] = t1
								break
							end
							t1 = mem8[in_cur]
							in_cur += 1
							t0 <<= 8
							t0 |= t1
						end
						t1 = mem64[stack + frame.ok]
						if t1 == 0 then
							break
						end
						t2 := pack
						t2 &= 7
						t2 <<= 2
						mem32[st_base + t2] = t0
						pack += 1
					end

					t0 = mem64[stack + frame.ok]
					if t0 == 0 then
						res = 0
					elseif in_cur ~= in_safe then
						res = 0
					else
						t2 = 1
						t0 = 0
						while t0 <u 32 do
							t1 = mem32[st_base + t0]
							if t1 ~= byte_l then
								t2 = 0
								break
							end
							t0 += 4
						end
						res := t2
					end
				end
			end
		end
		ret
	end

// Internal N-way rANS encoder (n_lanes in {1, 4, 8}).
// Writes backward from dst + dst_cap, then shifts payload down to dst[0..].
_encode_nway:
	do
		let p_in @ abi.arg0, nlanes_in @ abi.arg1
		let src_p @ abi.s0, tbl @ abi.s1, out_cur @ abi.s2, idx @ abi.s3, st_base @ abi.s4
		let state @ abi.t0, tmp @ abi.t1, sym @ abi.arg1
		let lane @ abi.arg2, qval @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(states: u32[8], nlanes: u64, lane_mask: u64, dst_ptr: u64, dst_end: u64, ok: u64), align 16
			src_p := p_in
			mem64[stack + frame.nlanes] = nlanes_in
			tmp := nlanes_in
			tmp -= 1
			mem64[stack + frame.lane_mask] = tmp
			tbl = mem64[src_p + RansParams.table]
			idx = mem64[src_p + RansParams.src_len]
			tmp = mem64[src_p + RansParams.dst]
			mem64[stack + frame.dst_ptr] = tmp
			out_cur = mem64[src_p + RansParams.dst_cap]
			src_p = mem64[src_p + RansParams.src]

			if tbl == 0 then
				r0 = 0
				r1 = 0
			elseif idx == 0 then
				r0 = 0
				r1 = 1
			else
				lane = mem64[stack + frame.nlanes]
				lane <<= 2
				if src_p == 0 then
					r0 = 0
					r1 = 0
				elseif tmp == 0 then
					r0 = 0
					r1 = 0
				elseif out_cur <u lane then
					r0 = 0
					r1 = 0
				else
					// out_cur = dst + dst_cap; dst_end = dst + dst_cap
					out_cur += tmp
					mem64[stack + frame.dst_end] = out_cur

					addr_stack @st_base, frame.states
					// Initialize all N lanes to BYTE_L
					lane = mem64[stack + frame.nlanes]
					tmp = 0
					movi @state, BYTE_L
					while tmp <u lane do
						qval := tmp
						qval <<= 2
						mem32[st_base + qval] = state
						tmp += 1
					end

					// Encode symbols in reverse order: idx = src_len - 1 down to 0
					tmp = 1
					mem64[stack + frame.ok] = tmp
					while idx >u 0 do
						idx -= 1
						sym = mem8[src_p + idx]

						// Load freq[sym] and check > 0
						tmp := sym
						tmp <<= 1
						tmp += tbl
						qval = mem16[tmp + RansEncTable.freq]
						if qval == 0 then
							tmp = 0
							mem64[stack + frame.ok] = tmp
							break
						end

						// Load lane state
						lane = mem64[stack + frame.lane_mask]
						lane &= idx
						lane <<= 2
						state = mem32[st_base + lane]

						// Renormalize: x_max = freq << 19
						tmp := qval
						tmp <<= 19
						if state >=u tmp then
							qval = mem64[stack + frame.dst_ptr]
							while state >=u tmp do
								if out_cur == qval then
									break
								end
								out_cur -= 1
								mem8[out_cur] = state
								state >>= 8
							end
							if state >=u tmp then
								tmp = 0
								mem64[stack + frame.ok] = tmp
								break
							end
						end

						// Division-free step:
						// q = ((u64)state * rcp_freq[sym]) >> (32 + rcp_shift[sym])
						// state = state + bias[sym] + q * cmpl_freq[sym]
						tmp := sym
						tmp <<= 2
						tmp += tbl
						qval = mem32[tmp + RansEncTable.rcp_freq]
						if_arch x86_64
							imul @qval, @state
						elseif_arch aarch64
							mul @qval, @qval, @state
						end
						qval >>= 32

						// Add bias[sym] while tmp already points to tbl + (sym << 2)
						tmp = mem32[tmp + RansEncTable.bias]
						state += tmp

						tmp := tbl
						tmp += sym
						tmp = mem8[tmp + RansEncTable.rcp_shift]
						// Move qval into r0 (rax/x0) so shift never collides with rcx
						r0 := qval
						if_arch x86_64
							mov rcx, @tmp
							shr @r0, cl
						elseif_arch aarch64
							lsr @r0, @r0, @tmp
						end

						// Multiply q * cmpl_freq[sym] and add to state
						tmp := sym
						tmp <<= 1
						tmp += tbl
						tmp = mem16[tmp + RansEncTable.cmpl_freq]
						if_arch x86_64
							imul @r0, @tmp
						elseif_arch aarch64
							mul @r0, @r0, @tmp
						end
						state += r0

						mem32[st_base + lane] = state
					end

					tmp = mem64[stack + frame.ok]
					if tmp == 0 then
						r0 = 0
						r1 = 0
					else
						// Flush final N states in reverse lane order (4 bytes LE each)
						lane = mem64[stack + frame.nlanes]
						tmp := lane
						tmp <<= 2
						qval = mem64[stack + frame.dst_ptr]
						sym := out_cur
						sym -= qval
						if sym <u tmp then
							r0 = 0
							r1 = 0
						else
							while lane >u 0 do
								lane -= 1
								tmp := lane
								tmp <<= 2
								state = mem32[st_base + tmp]
								out_cur -= 4
								mem32[out_cur] = state
							end

							// Shift [out_cur .. dst_end) down to [dst_ptr .. dst_ptr + out_len)
							// Forward u64 copy is 100% overlap-safe for any gap >= 1!
							tmp = mem64[stack + frame.dst_end]
							tmp -= out_cur
							if out_cur >u qval then
								idx = 0
								sym := tmp
								sym &= 7
								lane := tmp
								lane -= sym
								while idx <u lane do
									state = mem64[out_cur + idx]
									mem64[qval + idx] = state
									idx += 8
								end
								while idx <u tmp do
									state = mem8[out_cur + idx]
									mem8[qval + idx] = state
									idx += 1
								end
							end
							r0 := tmp
							r1 = 1
						end
					end
				end
			end
		end
		ret
	end

// Internal N-way rANS decoder (n_lanes in {1, 4, 8}).
// Verifies initial states >= BYTE_L, exact src_len consumption, and final states == BYTE_L.
_decode_nway:
	do
		let p_in @ abi.arg0, nlanes_in @ abi.arg1
		let out_len @ abi.s0, tbl @ abi.s1, in_pos @ abi.s2, idx @ abi.s3, st_base @ abi.s4
		let state @ abi.t0, tmp @ abi.t1, slot @ abi.arg0, sym @ abi.arg1
		let lane @ abi.arg2, slen @ abi.arg3
		let res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(states: u32[8], nlanes: u64, src_ptr: u64, dst_ptr: u64, ok: u64), align 16
			out_len := p_in
			mem64[stack + frame.nlanes] = nlanes_in
			tbl = mem64[out_len + RansDecParams.table]
			slen = mem64[out_len + RansDecParams.src_len]
			state = mem64[out_len + RansDecParams.src]
			mem64[stack + frame.src_ptr] = state
			tmp = mem64[out_len + RansDecParams.dst]
			mem64[stack + frame.dst_ptr] = tmp
			out_len = mem64[out_len + RansDecParams.out_len]

			if tbl == 0 then
				res = 0
			elseif out_len == 0 then
				if slen == 0 then
					res = 1
				else
					res = 0
				end
			else
				state = mem64[stack + frame.src_ptr]
				tmp = mem64[stack + frame.dst_ptr]
				lane = mem64[stack + frame.nlanes]
				lane <<= 2
				if state == 0 then
					res = 0
				elseif tmp == 0 then
					res = 0
				elseif slen <u lane then
					res = 0
				else
					addr_stack @st_base, frame.states
					// Load initial N states (4 bytes LE each) and verify >= BYTE_L
					lane = mem64[stack + frame.nlanes]
					idx = 0
					tmp = 1
					mem64[stack + frame.ok] = tmp
					movi @slot, BYTE_L
					while idx <u lane do
						tmp := idx
						tmp <<= 2
						state = mem64[stack + frame.src_ptr]
						state = mem32[state + tmp]
						if state <u slot then
							tmp = 0
							mem64[stack + frame.ok] = tmp
							break
						end
						mem32[st_base + tmp] = state
						idx += 1
					end

					tmp = mem64[stack + frame.ok]
					if tmp ~= 0 then
						in_pos := lane
						in_pos <<= 2
						idx = 0
						while idx <u out_len do
							lane = mem64[stack + frame.nlanes]
							lane -= 1
							lane &= idx
							lane <<= 2
							state = mem32[st_base + lane]

							// slot = state & 4095; sym = tbl.sym[slot]
							slot := state
							slot &= SCALE_MASK
							sym = mem8[tbl + slot]
							tmp = mem64[stack + frame.dst_ptr]
							mem8[tmp + idx] = sym

							// state = freq[sym] * (state >> 12) + slot - start[sym]
							state >>= PROB_BITS
							tmp := sym
							tmp <<= 1
							tmp += tbl
							sym = mem16[tmp + RansDecTable.freq]
							if_arch x86_64
								imul @state, @sym
							elseif_arch aarch64
								mul @state, @state, @sym
							end
							state += slot
							sym = mem16[tmp + RansDecTable.start]
							state -= sym

							// Renormalize while state < BYTE_L
							movi @slot, BYTE_L
							while state <u slot do
								if in_pos >=u slen then
									tmp = 0
									mem64[stack + frame.ok] = tmp
									break
								end
								tmp = mem64[stack + frame.src_ptr]
								sym = mem8[tmp + in_pos]
								in_pos += 1
								state <<= 8
								state |= sym
							end
							tmp = mem64[stack + frame.ok]
							if tmp == 0 then
								break
							end

							mem32[st_base + lane] = state
							idx += 1
						end

						// Verify exact src_len consumption and all final states == BYTE_L
						tmp = mem64[stack + frame.ok]
						if tmp ~= 0 then
							if in_pos ~= slen then
								tmp = 0
								mem64[stack + frame.ok] = tmp
							else
								lane = mem64[stack + frame.nlanes]
								idx = 0
								movi @slot, BYTE_L
								while idx <u lane do
									tmp := idx
									tmp <<= 2
									state = mem32[st_base + tmp]
									if state ~= slot then
										tmp = 0
										mem64[stack + frame.ok] = tmp
										break
									end
									idx += 1
								end
							end
						end
					end
					res = mem64[stack + frame.ok]
				end
			end
		end
		ret
	end

end
