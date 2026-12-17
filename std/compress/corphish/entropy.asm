// std/compress/corphish/entropy.asm — Layer 1: Corphish Sub-Stream Entropy Envelope
// Dependencies: std/enc/rans.asm (freestanding, zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe)
// Portable 6-ABI (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`).
// Implements docs/corphish-spec.md §3:
//   ENT_RAW (0), ENT_RLE (1), ENT_HUFF4 (2), ENT_RANS4 (3), ENT_RANS8 (4).
// Regions: text

module_version 1, 0, 0

import "std/enc/rans.asm" as rans

// ============================================================================
// Constants
// ============================================================================

enum EntMode
	RAW = 0
	RLE
	HUFF4
	RANS4
	RANS8
end

ENT_RAW = EntMode.RAW
ENT_RLE = EntMode.RLE
ENT_HUFF4 = EntMode.HUFF4
ENT_RANS4 = EntMode.RANS4
ENT_RANS8 = EntMode.RANS8

HUFF_MAX_BITS = 11
HUFF_LUT_SIZE = 2048
HUFF_LUT_MASK = 2047

RANS_SCALE = 4096
ULEB_MAX_VAL = 268435455

// Scratch sizes & internal offsets (all 8-byte aligned)
DEC_SCRATCH_BYTES = 16384
DEC_OFF_NORM = 0
DEC_OFF_HUFF_LENS = 512
DEC_OFF_HUFF_BL = 768
DEC_OFF_HUFF_LUT = 1024
DEC_OFF_RANS_TBL = 1024

ENC_FIXED_SCRATCH = 16384
ENC_OFF_COUNTS = 0
ENC_OFF_NORM = 1024
ENC_OFF_RANS_TBL = 1536
ENC_OFF_HUFF_LENS = 1024
ENC_OFF_HUFF_CODES = 1280
ENC_OFF_HUFF_BL = 1792
ENC_OFF_FREQ_HDR = 0
ENC_OFF_HUFF_WORK = 2560

// Offsets inside _build_huff_lens work buffer (6656 bytes, all < 4096!)
HWORK_PARENT = 0
HWORK_ACTIVE = 1024
HWORK_DEPTH = 1536
HWORK_WEIGHT = 2560

// ============================================================================
// Caller-Owned Structs
// ============================================================================

struct EntropyEncParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	allowed_modes: u32
	_pad: u32
end

assert EntropyEncParams.SIZE == 56
assert EntropyEncParams.ALIGN == 8
assert EntropyEncParams.src == 0
assert EntropyEncParams.src_len == 8
assert EntropyEncParams.dst == 16
assert EntropyEncParams.dst_cap == 24
assert EntropyEncParams.scratch == 32
assert EntropyEncParams.scratch_len == 40
assert EntropyEncParams.allowed_modes == 48
assert EntropyEncParams._pad == 52

struct EntropyDecParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	max_raw_len: usize
	scratch: ptr
	scratch_len: usize
	out_ptr: ptr
	out_raw_len: ptr
end

assert EntropyDecParams.SIZE == 64
assert EntropyDecParams.ALIGN == 8
assert EntropyDecParams.src == 0
assert EntropyDecParams.src_len == 8
assert EntropyDecParams.dst == 16
assert EntropyDecParams.max_raw_len == 24
assert EntropyDecParams.scratch == 32
assert EntropyDecParams.scratch_len == 40
assert EntropyDecParams.out_ptr == 48
assert EntropyDecParams.out_raw_len == 56

// Internal descriptor structs for <= 4 register arg helpers
struct _HuffLaneCtx, layout=c
	lens: ptr
	codes: ptr
	dst: ptr
	dst_cap: usize
end

assert _HuffLaneCtx.SIZE == 32
assert _HuffLaneCtx.ALIGN == 8
assert _HuffLaneCtx.lens == 0
assert _HuffLaneCtx.codes == 8
assert _HuffLaneCtx.dst == 16
assert _HuffLaneCtx.dst_cap == 24

struct _DecSubCtx, layout=c
	p: ptr
	pay_ptr: ptr
	pay_len: usize
	raw_len: usize
	mode: u32
	_pad: u32
end

assert _DecSubCtx.SIZE == 40
assert _DecSubCtx.ALIGN == 8
assert _DecSubCtx.p == 0
assert _DecSubCtx.pay_ptr == 8
assert _DecSubCtx.pay_len == 16
assert _DecSubCtx.raw_len == 24
assert _DecSubCtx.mode == 32
assert _DecSubCtx._pad == 36

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function enc_scratch_size(max_raw_len: usize): usize
contract enc_scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function dec_scratch_size(): usize
contract dec_scratch_size
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode_mode(p: *const EntropyEncParams, mode: u32): (usize, bool)
contract encode_mode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function encode_best(p: *const EntropyEncParams): (usize, bool)
contract encode_best
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// hydro: function decode(p: *const EntropyDecParams): (usize, bool)
contract decode
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// ============================================================================
// Internal Contracts
// ============================================================================

contract _uleb_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _write_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _read_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _build_huff_lens
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _build_huff_enc_codes
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _build_huff_dec_lut
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _encode_huff4_lane
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _encode_huff4
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _decode_huff4
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _write_freq_hdr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _read_freq_hdr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _encode_rans
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _decode_rans
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Returns required encoder scratch size in bytes for max_raw_len.
enc_scratch_size:
	do
		let max_len @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp := max_len
		tmp <<= 1
		tmp += max_len
		res = 16640
		res += tmp
		ret
	end

// Returns fixed decoder scratch size in bytes (16 KiB).
dec_scratch_size:
	do
		let res @ abi.ret0
		res = DEC_SCRATCH_BYTES
		ret
	end

// Returns canonical ULEB128 byte length (1..4), or 0 if val > ULEB_MAX_VAL.
_uleb_size:
	do
		let val @ abi.arg0, res @ abi.ret0, lim @ abi.t0
		movi @lim, ULEB_MAX_VAL
		if val >u lim then
			res = 0
		elseif val <u 128 then
			res = 1
		else
			lim = 16384
			if val <u lim then
				res = 2
			else
				movi @lim, 2097152
				if val <u lim then
					res = 3
				else
					res = 4
				end
			end
		end
		ret
	end

// Writes canonical ULEB128 (max 4 bytes) at dst + pos. Returns new pos, or 0 on error.
_write_uleb:
	do
		let dst_in @ abi.arg0, pos_in @ abi.arg1, cap_in @ abi.arg2, val_in @ abi.arg3
		let dst @ abi.s0, pos @ abi.s1, cap @ abi.s2, val @ abi.s3
		let bval @ abi.t0, lim @ abi.t1, res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dst := dst_in
			pos := pos_in
			cap := cap_in
			val := val_in
			movi @lim, ULEB_MAX_VAL
			if val >u lim then
				res = 0
			else
				res = 1
				while res ~= 0 do
					if pos >=u cap then
						pos = 0
						break
					end
					bval := val
					bval &= 127
					val >>= 7
					if val ~= 0 then
						bval |= 128
					end
					mem8[dst + pos] = bval
					pos += 1
					if val == 0 then
						break
					end
				end
				res := pos
			end
		end
		ret
	end

// Reads canonical ULEB128 (max 4 bytes) at src + pos.
// Returns (val, new_pos) where new_pos == 0 indicates failure (truncated, >4B, or non-minimal).
_read_uleb:
	do
		let src_in @ abi.arg0, pos_in @ abi.arg1, lim_in @ abi.arg2
		let src @ abi.s0, pos @ abi.s1, lim @ abi.s2, acc @ abi.s3, sh @ abi.s4
		let bval @ abi.t0, part @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := src_in
			pos := pos_in
			lim := lim_in
			acc = 0
			sh = 0
			r0 = 0
			r1 = 0

			while pos <u lim do
				bval = mem8[src + pos]
				pos += 1
				part := bval
				part &= 127
				if_arch x86_64
					mov rcx, @sh
					shl @part, cl
				elseif_arch aarch64
					lsl @part, @part, @sh
				end
				acc |= part
				part := bval
				part &= 128
				if part == 0 then
					if sh >u 0 then
						if bval == 0 then
							// Non-minimal trailing zero byte
							r0 = 0
							r1 = 0
							break
						end
					end
					r0 := acc
					r1 := pos
					break
				end
				sh += 7
				if sh >=u 28 then
					// Exceeded max 4 bytes
					r0 = 0
					r1 = 0
					break
				end
			end
		end
		ret
	end

// Builds length-limited (<= 11 bits, strict Kraft == 2048) canonical code lengths from counts[256].
// Returns (max_sym, ok). Fails if fewer than 2 active symbols.
_build_huff_lens:
	do
		let counts_in @ abi.arg0, lens_in @ abi.arg1, work_in @ abi.arg2
		let counts @ abi.s0, lens @ abi.s1, work @ abi.s2, n_act @ abi.s3, idx @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, aux0 @ abi.arg0, aux1 @ abi.arg1, aux2 @ abi.arg2, aux3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(q1: u64, q2: u64, total_n: u64, kraft: u64, deficit: u64), align 16
			counts := counts_in
			lens := lens_in
			work := work_in

			// Zero lens_out[0..255]
			idx = 0
			val = 0
			while idx <u 256 do
				mem64[lens + idx] = val
				idx += 8
			end

			// Collect active symbols with count > 0 into active[0..n_act-1]
			n_act = 0
			idx = 0
			while idx <u 256 do
				tmp := idx
				tmp <<= 2
				val = mem32[counts + tmp]
				if val >u 0 then
					tmp := n_act
					tmp <<= 1
					tmp += HWORK_ACTIVE
					mem16[work + tmp] = idx
					n_act += 1
				end
				idx += 1
			end

			if n_act <u 2 then
				r0 = 0
				r1 = 0
			else
				// Insertion sort active[0..n_act-1] by ascending counts[sym]
				idx = 1
				while idx <u n_act do
					tmp := idx
					tmp <<= 1
					tmp += HWORK_ACTIVE
					aux0 = mem16[work + tmp]
					tmp := aux0
					tmp <<= 2
					aux1 = mem32[counts + tmp]
					aux2 := idx
					while aux2 >u 0 do
						tmp := aux2
						tmp -= 1
						tmp <<= 1
						tmp += HWORK_ACTIVE
						aux3 = mem16[work + tmp]
						tmp := aux3
						tmp <<= 2
						val = mem32[counts + tmp]
						if val <=u aux1 then
							break
						end
						tmp := aux2
						tmp <<= 1
						tmp += HWORK_ACTIVE
						mem16[work + tmp] = aux3
						aux2 -= 1
					end
					tmp := aux2
					tmp <<= 1
					tmp += HWORK_ACTIVE
					mem16[work + tmp] = aux0
					idx += 1
				end

				// Initialize leaf weights weight[0..n_act-1]
				idx = 0
				while idx <u n_act do
					tmp := idx
					tmp <<= 1
					tmp += HWORK_ACTIVE
					aux0 = mem16[work + tmp]
					tmp := aux0
					tmp <<= 2
					val = mem32[counts + tmp]
					tmp := idx
					tmp <<= 3
					tmp += HWORK_WEIGHT
					mem64[work + tmp] = val
					idx += 1
				end

				// Two-queue Huffman tree construction: internal nodes n_act .. 2*n_act - 2
				tmp = 0
				mem64[stack + frame.q1] = tmp
				mem64[stack + frame.q2] = n_act
				tmp := n_act
				tmp <<= 1
				tmp -= 1
				mem64[stack + frame.total_n] = tmp

				idx := n_act
				while idx <u tmp do
					// Pick left child
					aux0 = mem64[stack + frame.q1]
					aux1 = mem64[stack + frame.q2]
					if aux0 <u n_act then
						if aux1 >=u idx then
							aux2 := aux0
							aux0 += 1
							mem64[stack + frame.q1] = aux0
						else
							tmp := aux0
							tmp <<= 3
							tmp += HWORK_WEIGHT
							val = mem64[work + tmp]
							tmp := aux1
							tmp <<= 3
							tmp += HWORK_WEIGHT
							aux3 = mem64[work + tmp]
							if val <=u aux3 then
								aux2 := aux0
								aux0 += 1
								mem64[stack + frame.q1] = aux0
							else
								aux2 := aux1
								aux1 += 1
								mem64[stack + frame.q2] = aux1
							end
						end
					else
						aux2 := aux1
						aux1 += 1
						mem64[stack + frame.q2] = aux1
					end

					// Pick right child into aux3
					aux0 = mem64[stack + frame.q1]
					aux1 = mem64[stack + frame.q2]
					if aux0 <u n_act then
						if aux1 >=u idx then
							aux3 := aux0
							aux0 += 1
							mem64[stack + frame.q1] = aux0
						else
							tmp := aux0
							tmp <<= 3
							tmp += HWORK_WEIGHT
							val = mem64[work + tmp]
							tmp := aux1
							tmp <<= 3
							tmp += HWORK_WEIGHT
							tmp = mem64[work + tmp]
							if val <=u tmp then
								aux3 := aux0
								aux0 += 1
								mem64[stack + frame.q1] = aux0
							else
								aux3 := aux1
								aux1 += 1
								mem64[stack + frame.q2] = aux1
							end
						end
					else
						aux3 := aux1
						aux1 += 1
						mem64[stack + frame.q2] = aux1
					end

					// parent[left] = idx, parent[right] = idx
					tmp := aux2
					tmp <<= 1
					mem16[work + tmp] = idx
					tmp := aux3
					tmp <<= 1
					mem16[work + tmp] = idx

					// weight[idx] = weight[left] + weight[right]
					tmp := aux2
					tmp <<= 3
					tmp += HWORK_WEIGHT
					val = mem64[work + tmp]
					tmp := aux3
					tmp <<= 3
					tmp += HWORK_WEIGHT
					tmp = mem64[work + tmp]
					val += tmp
					tmp := idx
					tmp <<= 3
					tmp += HWORK_WEIGHT
					mem64[work + tmp] = val

					idx += 1
					tmp = mem64[stack + frame.total_n]
				end

				// Compute unconstrained depths from root down to 0
				idx = mem64[stack + frame.total_n]
				idx -= 1
				tmp := idx
				tmp <<= 1
				tmp += HWORK_DEPTH
				val = 0
				mem16[work + tmp] = val

				while idx >u 0 do
					idx -= 1
					tmp := idx
					tmp <<= 1
					aux0 = mem16[work + tmp]
					tmp := aux0
					tmp <<= 1
					tmp += HWORK_DEPTH
					val = mem16[work + tmp]
					val += 1
					tmp := idx
					tmp <<= 1
					tmp += HWORK_DEPTH
					mem16[work + tmp] = val
				end

				// Clamp leaf depths to HUFF_MAX_BITS (11) and sum Kraft weights
				aux1 = 0
				idx = 0
				while idx <u n_act do
					tmp := idx
					tmp <<= 1
					tmp += HWORK_DEPTH
					val = mem16[work + tmp]
					if val >u HUFF_MAX_BITS then
						val = HUFF_MAX_BITS
						mem16[work + tmp] = val
					end
					aux2 = HUFF_MAX_BITS
					aux2 -= val
					tmp = 1
					if_arch x86_64
						mov rcx, @aux2
						shl @tmp, cl
					elseif_arch aarch64
						lsl @tmp, @tmp, @aux2
					end
					aux1 += tmp
					idx += 1
				end
				mem64[stack + frame.kraft] = aux1

				// Step 5a: while kraft > 2048, lengthen lowest-freq symbol with depth < 11
				while aux1 >u HUFF_LUT_SIZE do
					idx = 0
					while idx <u n_act do
						tmp := idx
						tmp <<= 1
						tmp += HWORK_DEPTH
						val = mem16[work + tmp]
						if val <u HUFF_MAX_BITS then
							aux2 = 10
							aux2 -= val
							val += 1
							mem16[work + tmp] = val
							tmp = 1
							if_arch x86_64
								mov rcx, @aux2
								shl @tmp, cl
							elseif_arch aarch64
								lsl @tmp, @tmp, @aux2
							end
							aux1 -= tmp
							break
						end
						idx += 1
					end
				end

				// Step 5b: while kraft < 2048, shorten highest-freq symbol whose gain fits deficit
				while aux1 <u HUFF_LUT_SIZE do
					tmp = HUFF_LUT_SIZE
					tmp -= aux1
					mem64[stack + frame.deficit] = tmp
					idx := n_act
					while idx >u 0 do
						idx -= 1
						tmp := idx
						tmp <<= 1
						tmp += HWORK_DEPTH
						val = mem16[work + tmp]
						if val >u 1 then
							aux2 = HUFF_MAX_BITS
							aux2 -= val
							tmp = 1
							if_arch x86_64
								mov rcx, @aux2
								shl @tmp, cl
							elseif_arch aarch64
								lsl @tmp, @tmp, @aux2
							end
							aux2 = mem64[stack + frame.deficit]
							if tmp <=u aux2 then
								val -= 1
								aux2 := idx
								aux2 <<= 1
								aux2 += HWORK_DEPTH
								mem16[work + aux2] = val
								aux1 += tmp
								break
							end
						end
					end
				end

				// Emit lens_out[active[i]] = depth[i] and compute max_sym
				aux0 = 0
				idx = 0
				while idx <u n_act do
					tmp := idx
					tmp <<= 1
					tmp += HWORK_ACTIVE
					aux1 = mem16[work + tmp]
					tmp := idx
					tmp <<= 1
					tmp += HWORK_DEPTH
					val = mem16[work + tmp]
					mem8[lens + aux1] = val
					if aux1 >u aux0 then
						aux0 := aux1
					end
					idx += 1
				end

				r0 := aux0
				r1 = 1
			end
		end
		ret
	end

// Builds bit-reversed canonical Huffman codes[0..num_syms-1] (u16) for LSB-first emission.
// tmp_bl points to 64 bytes (bl_count: u16[16] + next_code: u16[16]).
_build_huff_enc_codes:
	do
		let lens_in @ abi.arg0, nsyms_in @ abi.arg1, codes_in @ abi.arg2, bl_in @ abi.arg3
		let lens @ abi.s0, nsyms @ abi.s1, codes @ abi.s2, blp @ abi.s3, idx @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, code @ abi.arg1, rev @ abi.arg2, k @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			lens := lens_in
			nsyms := nsyms_in
			codes := codes_in
			blp := bl_in

			// Zero bl_count[16] and next_code[16] (64 bytes)
			idx = 0
			val = 0
			while idx <u 64 do
				mem64[blp + idx] = val
				idx += 8
			end

			// Count lengths
			idx = 0
			while idx <u nsyms do
				val = mem8[lens + idx]
				if val >u 0 then
					tmp := val
					tmp <<= 1
					code = mem16[blp + tmp]
					code += 1
					mem16[blp + tmp] = code
				end
				idx += 1
			end

			// Compute canonical starting codes for bits 1..11
			code = 0
			idx = 1
			while idx <=u HUFF_MAX_BITS do
				tmp := idx
				tmp -= 1
				tmp <<= 1
				val = mem16[blp + tmp]
				code += val
				code <<= 1
				tmp := idx
				tmp <<= 1
				tmp += 32
				mem16[blp + tmp] = code
				idx += 1
			end

			// Assign and bit-reverse codes for each symbol
			idx = 0
			while idx <u nsyms do
				val = mem8[lens + idx]
				if val >u 0 then
					tmp := val
					tmp <<= 1
					tmp += 32
					code = mem16[blp + tmp]
					rev := code
					rev += 1
					mem16[blp + tmp] = rev

					// Bit-reverse low `val` bits of `code` into `rev`
					rev = 0
					k := val
					while k >u 0 do
						rev <<= 1
						tmp := code
						tmp &= 1
						rev |= tmp
						code >>= 1
						k -= 1
					end

					tmp := idx
					tmp <<= 1
					mem16[codes + tmp] = rev
				end
				idx += 1
			end
		end
		ret
	end

// Builds 2048-entry O(1) Huffman decode LUT: u16 entry = (len << 8) | sym.
// tmp_bl points to 64 bytes (bl_count: u16[16] + next_code: u16[16]).
_build_huff_dec_lut:
	do
		let lens_in @ abi.arg0, nsyms_in @ abi.arg1, lut_in @ abi.arg2, bl_in @ abi.arg3
		let lens @ abi.s0, nsyms @ abi.s1, lut @ abi.s2, blp @ abi.s3, idx @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, code @ abi.arg1, rev @ abi.arg2, step @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			lens := lens_in
			nsyms := nsyms_in
			lut := lut_in
			blp := bl_in

			// Zero bl_count[16] + next_code[16]
			idx = 0
			val = 0
			while idx <u 64 do
				mem64[blp + idx] = val
				idx += 8
			end

			// Count lengths
			idx = 0
			while idx <u nsyms do
				val = mem8[lens + idx]
				if val >u 0 then
					tmp := val
					tmp <<= 1
					code = mem16[blp + tmp]
					code += 1
					mem16[blp + tmp] = code
				end
				idx += 1
			end

			// Compute canonical starting codes
			code = 0
			idx = 1
			while idx <=u HUFF_MAX_BITS do
				tmp := idx
				tmp -= 1
				tmp <<= 1
				val = mem16[blp + tmp]
				code += val
				code <<= 1
				tmp := idx
				tmp <<= 1
				tmp += 32
				mem16[blp + tmp] = code
				idx += 1
			end

			// Populate 2048-entry LUT for each active symbol
			idx = 0
			while idx <u nsyms do
				val = mem8[lens + idx]
				if val >u 0 then
					tmp := val
					tmp <<= 1
					tmp += 32
					code = mem16[blp + tmp]
					rev := code
					rev += 1
					mem16[blp + tmp] = rev

					// Bit-reverse low `val` bits of `code` into `rev`
					rev = 0
					step := val
					while step >u 0 do
						rev <<= 1
						tmp := code
						tmp &= 1
						rev |= tmp
						code >>= 1
						step -= 1
					end

					// step = 1 << val
					tmp = 1
					if_arch x86_64
						mov rcx, @val
						shl @tmp, cl
					elseif_arch aarch64
						lsl @tmp, @tmp, @val
					end
					step := tmp

					// entry = (val << 8) | idx
					code := val
					code <<= 8
					code |= idx

					while rev <u HUFF_LUT_SIZE do
						tmp := rev
						tmp <<= 1
						mem16[lut + tmp] = code
						rev += step
					end
				end
				idx += 1
			end
		end
		ret
	end

// Encodes one round-robin lane (lane in 0..3) of ENT_HUFF4 LSB-first bitstream.
// Returns (bytes_written, ok).
_encode_huff4_lane:
	do
		let src_in @ abi.arg0, slen_in @ abi.arg1, lane_in @ abi.arg2, ctx_in @ abi.arg3
		let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, bitbuf @ abi.s3, bitcnt @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, out_p @ abi.arg1, out_pos @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lens_p: u64, codes_p: u64, dst_cap: u64, ok: u64), align 16
			src := src_in
			slen := slen_in
			pos := lane_in

			tmp = mem64[ctx_in + _HuffLaneCtx.lens]
			mem64[stack + frame.lens_p] = tmp
			tmp = mem64[ctx_in + _HuffLaneCtx.codes]
			mem64[stack + frame.codes_p] = tmp
			out_p = mem64[ctx_in + _HuffLaneCtx.dst]
			tmp = mem64[ctx_in + _HuffLaneCtx.dst_cap]
			mem64[stack + frame.dst_cap] = tmp

			bitbuf = 0
			bitcnt = 0
			out_pos = 0
			tmp = 1
			mem64[stack + frame.ok] = tmp

			while pos <u slen do
				val = mem8[src + pos]
				tmp = mem64[stack + frame.codes_p]
				tmp += val
				tmp += val
				tmp = mem16[tmp]
				// Shift bit-reversed code left by bitcnt and OR into bitbuf
				if_arch x86_64
					mov rcx, @bitcnt
					shl @tmp, cl
				elseif_arch aarch64
					lsl @tmp, @tmp, @bitcnt
				end
				bitbuf |= tmp

				tmp = mem64[stack + frame.lens_p]
				val = mem8[tmp + val]
				bitcnt += val

				while bitcnt >=u 8 do
					tmp = mem64[stack + frame.dst_cap]
					if out_pos >=u tmp then
						tmp = 0
						mem64[stack + frame.ok] = tmp
						break
					end
					tmp := bitbuf
					tmp &= 255
					mem8[out_p + out_pos] = tmp
					out_pos += 1
					bitbuf >>= 8
					bitcnt -= 8
				end
				tmp = mem64[stack + frame.ok]
				if tmp == 0 then
					break
				end
				pos += 4
			end

			tmp = mem64[stack + frame.ok]
			if tmp == 1 then
				if bitcnt >u 0 then
					tmp = mem64[stack + frame.dst_cap]
					if out_pos >=u tmp then
						tmp = 0
						mem64[stack + frame.ok] = tmp
					else
						tmp := bitbuf
						tmp &= 255
						mem8[out_p + out_pos] = tmp
						out_pos += 1
					end
				end
			end

			tmp = mem64[stack + frame.ok]
			if tmp == 1 then
				r0 := out_pos
				r1 = 1
			else
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

// Encodes ENT_HUFF4 sub-stream. Returns (bytes_written, ok).
_encode_huff4:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, src @ abi.s1, slen @ abi.s2, scr @ abi.s3, pos @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(lane_ctx: u64[4], lane_lens: u64[4], lane_cap: u64, max_sym: u64, pay_len: u64, dst_p: u64, dst_cap: u64, ok: u64), align 16
			p := p_in
			src = mem64[p + EntropyEncParams.src]
			slen = mem64[p + EntropyEncParams.src_len]
			scr = mem64[p + EntropyEncParams.scratch]
			tmp = mem64[p + EntropyEncParams.dst]
			mem64[stack + frame.dst_p] = tmp
			tmp = mem64[p + EntropyEncParams.dst_cap]
			mem64[stack + frame.dst_cap] = tmp

			// Validate slen >= 4, slen <= ULEB_MAX_VAL, scratch sufficient
			movi @tmp, ULEB_MAX_VAL
			val := slen
			val <<= 1
			a1 = ENC_FIXED_SCRATCH
			val += a1
			val += 128
			a0 = mem64[p + EntropyEncParams.scratch_len]
			if slen <u 4 then
				r0 = 0
				r1 = 0
			elseif slen >u tmp then
				r0 = 0
				r1 = 0
			elseif scr == 0 then
				r0 = 0
				r1 = 0
			elseif a0 <u val then
				r0 = 0
				r1 = 0
			else
				// Zero counts[256] (1024 bytes)
				pos = 0
				val = 0
				while pos <u 1024 do
					mem64[scr + pos] = val
					pos += 8
				end

				// Histogram src[0..slen-1]
				pos = 0
				while pos <u slen do
					tmp = mem8[src + pos]
					tmp <<= 2
					val = mem32[scr + tmp]
					val += 1
					mem32[scr + tmp] = val
					pos += 1
				end

				// Build length-limited canonical Huffman lengths (<= 11 bits, Kraft == 2048)
				a0 := scr
				a1 := scr
				a1 += ENC_OFF_HUFF_LENS
				a2 := scr
				a2 += ENC_OFF_HUFF_WORK
				invoke _build_huff_lens
				if r1 == 0 then
					r0 = 0
					r1 = 0
				else
					mem64[stack + frame.max_sym] = r0

					// Build bit-reversed canonical codes
					a0 := scr
					a0 += ENC_OFF_HUFF_LENS
					a1 = mem64[stack + frame.max_sym]
					a1 += 1
					a2 := scr
					a2 += ENC_OFF_HUFF_CODES
					a3 := scr
					a3 += ENC_OFF_HUFF_BL
					invoke _build_huff_enc_codes

					// Encode 4 round-robin lanes into scratch staging area
					// lane_cap = (slen >> 1) + 16
					tmp := slen
					tmp >>= 1
					tmp += 16
					mem64[stack + frame.lane_cap] = tmp

					addr_stack @a3, frame.lane_ctx
					val := scr
					val += ENC_OFF_HUFF_LENS
					mem64[a3 + _HuffLaneCtx.lens] = val
					val := scr
					val += ENC_OFF_HUFF_CODES
					mem64[a3 + _HuffLaneCtx.codes] = val
					mem64[a3 + _HuffLaneCtx.dst_cap] = tmp

					pos = 0
					r1 = 1
					while pos <u 4 do
						// lane_dst = scr + ENC_FIXED_SCRATCH + pos * lane_cap
						tmp = mem64[stack + frame.lane_cap]
						val = 0
						a0 := pos
						while a0 >u 0 do
							val += tmp
							a0 -= 1
						end
						val += scr
						tmp = ENC_FIXED_SCRATCH
						val += tmp
						addr_stack @a3, frame.lane_ctx
						mem64[a3 + _HuffLaneCtx.dst] = val

						a0 := src
						a1 := slen
						a2 := pos
						invoke _encode_huff4_lane
						if r1 == 0 then
							break
						end
						addr_stack @tmp, frame.lane_lens
						val := pos
						val <<= 3
						mem64[tmp + val] = r0
						pos += 1
					end

					if r1 == 0 then
						r0 = 0
						r1 = 0
					else
						// Compute payload_len = 1 + packed_bytes + uleb(l0) + uleb(l1) + uleb(l2) + l0 + l1 + l2 + l3
						// packed_bytes = (max_sym + 2) >> 1
						tmp = mem64[stack + frame.max_sym]
						tmp += 2
						tmp >>= 1
						tmp += 1
						mem64[stack + frame.pay_len] = tmp

						// Add ULEB sizes of lane 0, 1, 2
						pos = 0
						tmp = 1
						mem64[stack + frame.ok] = tmp
						while pos <u 3 do
							addr_stack @tmp, frame.lane_lens
							val := pos
							val <<= 3
							a0 = mem64[tmp + val]
							invoke _uleb_size
							if r0 == 0 then
								tmp = 0
								mem64[stack + frame.ok] = tmp
								break
							end
							tmp = mem64[stack + frame.pay_len]
							tmp += r0
							mem64[stack + frame.pay_len] = tmp
							pos += 1
						end

						tmp = mem64[stack + frame.ok]
						if tmp == 0 then
							r0 = 0
							r1 = 0
						else
							// Add all 4 lane lengths
							addr_stack @tmp, frame.lane_lens
							val = mem64[stack + frame.pay_len]
							a0 = mem64[tmp]
							val += a0
							a0 = mem64[tmp + 8]
							val += a0
							a0 = mem64[tmp + 16]
							val += a0
							a0 = mem64[tmp + 24]
							val += a0
							mem64[stack + frame.pay_len] = val

							// Check pay_len <= ULEB_MAX_VAL
							a0 := val
							invoke _uleb_size
							if r0 == 0 then
								r0 = 0
								r1 = 0
							else
								// Write outer header: [ENT_HUFF4] [ULEB(slen)] [ULEB(pay_len)]
								a0 = mem64[stack + frame.dst_p]
								a2 = mem64[stack + frame.dst_cap]
								if a2 <u 1 then
									r0 = 0
									r1 = 0
								else
									tmp = ENT_HUFF4
									mem8[a0] = tmp
									a1 = 1
									a3 := slen
									invoke _write_uleb
									if r0 == 0 then
										r0 = 0
										r1 = 0
									else
										a1 := r0
										a0 = mem64[stack + frame.dst_p]
										a2 = mem64[stack + frame.dst_cap]
										a3 = mem64[stack + frame.pay_len]
										invoke _write_uleb
										if r0 == 0 then
											r0 = 0
											r1 = 0
										else
											pos := r0
											// Check dst_cap >= pos + pay_len
											tmp = mem64[stack + frame.pay_len]
											val = mem64[stack + frame.dst_cap]
											val -= pos
											if val <u tmp then
												r0 = 0
												r1 = 0
											else
												// Write num_syms_m1
												a0 = mem64[stack + frame.dst_p]
												tmp = mem64[stack + frame.max_sym]
												mem8[a0 + pos] = tmp
												pos += 1

												// Write packed 4-bit code lengths (lo nibble then hi nibble)
												a1 = 0
												a2 := tmp
												a2 += 1
												while a1 <u a2 do
													tmp := scr
													tmp += ENC_OFF_HUFF_LENS
													val = mem8[tmp + a1]
													a1 += 1
													if a1 <u a2 then
														a3 = mem8[tmp + a1]
														a3 <<= 4
														val |= a3
														a1 += 1
													end
													mem8[a0 + pos] = val
													pos += 1
												end

												// Write ULEB128(len0), ULEB128(len1), ULEB128(len2)
												a0 = mem64[stack + frame.dst_p]
												a1 := pos
												a2 = mem64[stack + frame.dst_cap]
												addr_stack @tmp, frame.lane_lens
												a3 = mem64[tmp]
												invoke _write_uleb
												a1 := r0
												a0 = mem64[stack + frame.dst_p]
												a2 = mem64[stack + frame.dst_cap]
												addr_stack @tmp, frame.lane_lens
												a3 = mem64[tmp + 8]
												invoke _write_uleb
												a1 := r0
												a0 = mem64[stack + frame.dst_p]
												a2 = mem64[stack + frame.dst_cap]
												addr_stack @tmp, frame.lane_lens
												a3 = mem64[tmp + 16]
												invoke _write_uleb
												pos := r0

												// Copy 4 lanes sequentially from staging area to dst + pos
												a0 = 0
												while a0 <u 4 do
													addr_stack @tmp, frame.lane_lens
													val := a0
													val <<= 3
													a1 = mem64[tmp + val]

													// lane_src = scr + ENC_FIXED_SCRATCH + a0 * lane_cap
													tmp = mem64[stack + frame.lane_cap]
													val = 0
													a2 := a0
													while a2 >u 0 do
														val += tmp
														a2 -= 1
													end
													val += scr
													tmp = ENC_FIXED_SCRATCH
													val += tmp

													a3 = mem64[stack + frame.dst_p]
													a2 = 0
													while a2 <u a1 do
														tmp = mem8[val + a2]
														mem8[a3 + pos] = tmp
														pos += 1
														a2 += 1
													end
													a0 += 1
												end

												r0 := pos
												r1 = 1
											end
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

// Decodes ENT_HUFF4 payload into p.dst. Returns ok (0/1).
_decode_huff4:
	do
		let ctx_in @ abi.arg0
		let p @ abi.s0, pay @ abi.s1, pay_len @ abi.s2, scr @ abi.s3, pos @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(raw_len: u64, dst_p: u64, num_syms: u64, lane_ptrs: u64[4], lane_ends: u64[4], lane_idx: u64, ok: u64, nz_cnt: u64, kraft: u64, hdr_end: u64, cur_end: u64), align 16
			p = mem64[ctx_in + _DecSubCtx.p]
			pay = mem64[ctx_in + _DecSubCtx.pay_ptr]
			pay_len = mem64[ctx_in + _DecSubCtx.pay_len]
			tmp = mem64[ctx_in + _DecSubCtx.raw_len]
			mem64[stack + frame.raw_len] = tmp
			scr = mem64[p + EntropyDecParams.scratch]
			tmp = mem64[p + EntropyDecParams.dst]
			mem64[stack + frame.dst_p] = tmp

			// Validate basic preconditions
			a0 = mem64[p + EntropyDecParams.scratch_len]
			a1 = DEC_SCRATCH_BYTES
			tmp = mem64[stack + frame.raw_len]
			if tmp <u 4 then
				r0 = 0
			elseif pay_len <u 5 then
				r0 = 0
			elseif scr == 0 then
				r0 = 0
			elseif a0 <u a1 then
				r0 = 0
			else
				// Byte 0: num_syms_m1 in 1..255 => num_syms in 2..256
				val = mem8[pay]
				if val == 0 then
					r0 = 0
				else
					val += 1
					mem64[stack + frame.num_syms] = val
					// packed_bytes = (num_syms + 1) >> 1
					tmp := val
					tmp += 1
					tmp >>= 1
					pos := tmp
					pos += 1
					if pos >u pay_len then
						r0 = 0
					else
						// Zero huff_lens[0..255]
						a0 = 0
						a1 = 0
						a2 := scr
						a2 += DEC_OFF_HUFF_LENS
						while a0 <u 256 do
							mem64[a2 + a0] = a1
							a0 += 8
						end

						// Unpack 4-bit code lengths, validate <= 11, count nonzero & Kraft sum
						// Save hdr_end = pos; use pos (abi.s4) as sym_i, a1 (abi.arg1) as byte_idx, frame.kraft for kraft_sum
						mem64[stack + frame.hdr_end] = pos
						pos = 0
						a1 = 1
						tmp = 1
						mem64[stack + frame.ok] = tmp
						tmp = 0
						mem64[stack + frame.nz_cnt] = tmp
						mem64[stack + frame.kraft] = tmp
						while pos <u val do
							tmp = mem8[pay + a1]
							a1 += 1

							// Low nibble -> sym pos
							a2 := tmp
							a2 &= 15
							if a2 >u HUFF_MAX_BITS then
								tmp = 0
								mem64[stack + frame.ok] = tmp
								break
							end
							if a2 >u 0 then
								tmp = mem64[stack + frame.nz_cnt]
								tmp += 1
								mem64[stack + frame.nz_cnt] = tmp
								// kraft += 1 << (11 - a2)
								tmp := scr
								tmp += DEC_OFF_HUFF_LENS
								mem8[tmp + pos] = a2
								tmp = HUFF_MAX_BITS
								tmp -= a2
								a2 = 1
								if_arch x86_64
									mov rcx, @tmp
									shl @a2, cl
								elseif_arch aarch64
									lsl @a2, @a2, @tmp
								end
								tmp = mem64[stack + frame.kraft]
								tmp += a2
								mem64[stack + frame.kraft] = tmp
								// Reload packed byte for high nibble
								tmp := a1
								tmp -= 1
								tmp = mem8[pay + tmp]
							end
							pos += 1

							if pos <u val then
								// High nibble -> sym pos
								a2 := tmp
								a2 >>= 4
								if a2 >u HUFF_MAX_BITS then
									tmp = 0
									mem64[stack + frame.ok] = tmp
									break
								end
								if a2 >u 0 then
									tmp = mem64[stack + frame.nz_cnt]
									tmp += 1
									mem64[stack + frame.nz_cnt] = tmp
									tmp := scr
									tmp += DEC_OFF_HUFF_LENS
									mem8[tmp + pos] = a2
									tmp = HUFF_MAX_BITS
									tmp -= a2
									a2 = 1
									if_arch x86_64
										mov rcx, @tmp
										shl @a2, cl
									elseif_arch aarch64
										lsl @a2, @a2, @tmp
									end
									tmp = mem64[stack + frame.kraft]
									tmp += a2
									mem64[stack + frame.kraft] = tmp
								end
								pos += 1
							else
								// Odd num_syms: unused high nibble must be 0
								a2 := tmp
								a2 >>= 4
								if a2 ~= 0 then
									tmp = 0
									mem64[stack + frame.ok] = tmp
									break
								end
							end
						end
						pos = mem64[stack + frame.hdr_end]

						tmp = mem64[stack + frame.ok]
						val = mem64[stack + frame.nz_cnt]
						a2 = mem64[stack + frame.kraft]
						if tmp == 0 then
							r0 = 0
						elseif val <u 2 then
							r0 = 0
						elseif a2 ~= HUFF_LUT_SIZE then
							r0 = 0
						else
							// Read ULEB128[3] (len0, len1, len2) starting at pay + pos
							a0 := pay
							a1 := pos
							a2 := pay_len
							invoke _read_uleb
							if r1 == 0 then
								r0 = 0
							else
								addr_stack @tmp, frame.lane_ends
								mem64[tmp] = r0
								pos := r1
								a0 := pay
								a1 := pos
								a2 := pay_len
								invoke _read_uleb
								if r1 == 0 then
									r0 = 0
								else
									addr_stack @tmp, frame.lane_ends
									mem64[tmp + 8] = r0
									pos := r1
									a0 := pay
									a1 := pos
									a2 := pay_len
									invoke _read_uleb
									if r1 == 0 then
										r0 = 0
									else
										addr_stack @tmp, frame.lane_ends
										mem64[tmp + 16] = r0
										pos := r1

										// Compute lane pointers and check bounds against pay_len
										val := pay_len
										val -= pos
										a0 = mem64[tmp]
										a1 = mem64[tmp + 8]
										a2 = mem64[tmp + 16]
										a3 := a0
										a3 += a1
										a3 += a2
										if a3 >u val then
											r0 = 0
										else
											// Store lane_ptrs[0..3] and lane_ends[0..3]
											addr_stack @val, frame.lane_ptrs
											a3 := pay
											a3 += pos
											mem64[val] = a3
											a3 += a0
											mem64[tmp] = a3
											mem64[val + 8] = a3
											a3 += a1
											mem64[tmp + 8] = a3
											mem64[val + 16] = a3
											a3 += a2
											mem64[tmp + 16] = a3
											mem64[val + 24] = a3
											a3 := pay
											a3 += pay_len
											mem64[tmp + 24] = a3

											// Build 2048-entry O(1) decode LUT
											a0 := scr
											a0 += DEC_OFF_HUFF_LENS
											a1 = mem64[stack + frame.num_syms]
											a2 := scr
											a2 += DEC_OFF_HUFF_LUT
											a3 := scr
											a3 += DEC_OFF_HUFF_BL
											invoke _build_huff_dec_lut

											// Decode 4 independent round-robin lanes (lane 0..3)
											// Reuse s0 = dst_p, s1 = lut_p, s2 = raw_len, s3 = bitbuf, s4 = bitcnt
											p = mem64[stack + frame.dst_p]
											pay := scr
											pay += DEC_OFF_HUFF_LUT
											pay_len = mem64[stack + frame.raw_len]

											tmp = 0
											mem64[stack + frame.lane_idx] = tmp
											val = 1
											mem64[stack + frame.ok] = val
											while tmp <u 4 do
												val := tmp
												val <<= 3
												addr_stack @a1, frame.lane_ptrs
												a1 = mem64[a1 + val]
												addr_stack @a2, frame.lane_ends
												a2 = mem64[a2 + val]
												mem64[stack + frame.cur_end] = a2
												a2 := tmp
												scr = 0
												pos = 0

												while a2 <u pay_len do
													// Refill bitbuf (scr) while bitcnt (pos) < 11 and ptr (a1) < cur_end
													while pos <u HUFF_MAX_BITS do
														val = mem64[stack + frame.cur_end]
														if a1 >=u val then
															break
														end
														tmp = mem8[a1]
														a1 += 1
														if_arch x86_64
															mov rcx, @pos
															shl @tmp, cl
														elseif_arch aarch64
															lsl @tmp, @tmp, @pos
														end
														scr |= tmp
														pos += 8
													end

													// O(1) LUT lookup: entry = lut[bitbuf & 2047]
													tmp := scr
													tmp &= HUFF_LUT_MASK
													tmp <<= 1
													val = mem16[pay + tmp]
													tmp := val
													tmp >>= 8
													if pos <u tmp then
														tmp = 0
														mem64[stack + frame.ok] = tmp
														break
													end
													val &= 255
													mem8[p + a2] = val
													// Consume `tmp` bits from bitbuf (scr)
													if_arch x86_64
														mov rcx, @tmp
														shr @scr, cl
													elseif_arch aarch64
														lsr @scr, @scr, @tmp
													end
													pos -= tmp
													a2 += 4
												end

												tmp = mem64[stack + frame.ok]
												if tmp == 0 then
													break
												end
												// Verify exact stream consumption & zero-padded tail
												val = mem64[stack + frame.cur_end]
												if a1 ~= val then
													tmp = 0
													mem64[stack + frame.ok] = tmp
													break
												end
												if pos >=u 8 then
													tmp = 0
													mem64[stack + frame.ok] = tmp
													break
												end
												if scr ~= 0 then
													tmp = 0
													mem64[stack + frame.ok] = tmp
													break
												end

												tmp = mem64[stack + frame.lane_idx]
												tmp += 1
												mem64[stack + frame.lane_idx] = tmp
											end
											r0 = mem64[stack + frame.ok]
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

// Encodes 256 normalized u16 frequencies (sum == 4096) into compact §3 freq header.
// Returns (hdr_len, ok).
_write_freq_hdr:
	do
		let norm_in @ abi.arg0, dst_in @ abi.arg1, cap_in @ abi.arg2
		let norm @ abi.s0, dst @ abi.s1, cap @ abi.s2, sym @ abi.s3, pos @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, run @ abi.arg0, ok @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			norm := norm_in
			dst := dst_in
			cap := cap_in
			sym = 0
			pos = 0
			ok = 1

			while sym <u 256 do
				tmp := sym
				tmp <<= 1
				val = mem16[norm + tmp]

				if val == 0 then
					// 0x00..0x7F: run of 1..128 zero-frequency symbols
					run = 1
					while run <u 128 do
						tmp := sym
						tmp += run
						if tmp >=u 256 then
							break
						end
						tmp <<= 1
						tmp = mem16[norm + tmp]
						if tmp ~= 0 then
							break
						end
						run += 1
					end
					if pos >=u cap then
						ok = 0
						break
					end
					tmp := run
					tmp -= 1
					mem8[dst + pos] = tmp
					pos += 1
					sym += run
				elseif val == 1 then
					// Check for >= 2 consecutive freq=1 symbols -> 0xD0..0xDF (run 2..17)
					run = 1
					while run <u 17 do
						tmp := sym
						tmp += run
						if tmp >=u 256 then
							break
						end
						tmp <<= 1
						tmp = mem16[norm + tmp]
						if tmp ~= 1 then
							break
						end
						run += 1
					end
					if pos >=u cap then
						ok = 0
						break
					end
					if run >=u 2 then
						tmp := run
						tmp -= 2
						val = 0xD0
						tmp |= val
						mem8[dst + pos] = tmp
						pos += 1
						sym += run
					else
						tmp = 0x80
						mem8[dst + pos] = tmp
						pos += 1
						sym += 1
					end
				elseif val <=u 64 then
					// 0x80..0xBF: 1 symbol with freq = 1..64
					if pos >=u cap then
						ok = 0
						break
					end
					tmp := val
					tmp += 0x7F
					mem8[dst + pos] = tmp
					pos += 1
					sym += 1
				else
					// 0xC0..0xCF + next_byte: 1 symbol with freq = 1..4096
					tmp := pos
					tmp += 1
					if tmp >=u cap then
						ok = 0
						break
					end
					val -= 1
					tmp := val
					tmp >>= 8
					tmp |= 0xC0
					mem8[dst + pos] = tmp
					pos += 1
					tmp := val
					tmp &= 255
					mem8[dst + pos] = tmp
					pos += 1
					sym += 1
				end
			end

			if ok == 1 then
				r0 := pos
				r1 = 1
			else
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

// Decodes compact §3 freq header from src[0..pay_len) into norm_out (RansNorm).
// Validates sym_count == 256, sum == 4096, rejects reserved opcodes 0xE0..0xFF.
// Returns (bytes_consumed, ok).
_read_freq_hdr:
	do
		let src_in @ abi.arg0, plen_in @ abi.arg1, norm_in @ abi.arg2
		let src @ abi.s0, plen @ abi.s1, norm @ abi.s2, pos @ abi.s3, sym @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, sum @ abi.arg0, run @ abi.arg1, ok @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := src_in
			plen := plen_in
			norm := norm_in

			// Zero norm_out (512 bytes)
			pos = 0
			val = 0
			while pos <u 512 do
				mem64[norm + pos] = val
				pos += 8
			end

			pos = 0
			sym = 0
			sum = 0
			ok = 1

			while sym <u 256 do
				if pos >=u plen then
					ok = 0
					break
				end
				val = mem8[src + pos]
				pos += 1

				if val <u 0x80 then
					// 0x00..0x7F: run of (val + 1) zeros
					run := val
					run += 1
					tmp := sym
					tmp += run
					if tmp >u 256 then
						ok = 0
						break
					end
					sym := tmp
				elseif val <u 0xC0 then
					// 0x80..0xBF: 1 symbol, freq = (val - 0x80) + 1
					val -= 0x7F
					tmp := sym
					tmp <<= 1
					mem16[norm + tmp] = val
					sum += val
					sym += 1
				elseif val <u 0xD0 then
					// 0xC0..0xCF + next_byte: freq = (((val & 0x0F) << 8) | next) + 1
					if pos >=u plen then
						ok = 0
						break
					end
					val &= 15
					val <<= 8
					tmp = mem8[src + pos]
					pos += 1
					val |= tmp
					val += 1
					tmp := sym
					tmp <<= 1
					mem16[norm + tmp] = val
					sum += val
					sym += 1
				elseif val <u 0xE0 then
					// 0xD0..0xDF: run of (val & 0x0F) + 2 consecutive freq=1 symbols
					run := val
					run &= 15
					run += 2
					tmp := sym
					tmp += run
					if tmp >u 256 then
						ok = 0
						break
					end
					sum += run
					val = 1
					while run >u 0 do
						tmp := sym
						tmp <<= 1
						mem16[norm + tmp] = val
						sym += 1
						run -= 1
					end
				else
					// 0xE0..0xFF: reserved, must reject
					ok = 0
					break
				end
			end

			tmp = RANS_SCALE
			if ok == 0 then
				r0 = 0
				r1 = 0
			elseif sym ~= 256 then
				r0 = 0
				r1 = 0
			elseif sum ~= tmp then
				r0 = 0
				r1 = 0
			else
				r0 := pos
				r1 = 1
			end
		end
		ret
	end

// Encodes ENT_RANS4 (mode=3) or ENT_RANS8 (mode=4) using std/enc/rans.asm.
// Returns (bytes_written, ok).
_encode_rans:
	do
		let p_in @ abi.arg0, mode_in @ abi.arg1
		let p @ abi.s0, src @ abi.s1, slen @ abi.s2, scr @ abi.s3, mode @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(rp: u64[5], hdr_len: u64, coded_len: u64, pay_len: u64, stage_cap: u64), align 16
			p := p_in
			mode := mode_in
			src = mem64[p + EntropyEncParams.src]
			slen = mem64[p + EntropyEncParams.src_len]
			scr = mem64[p + EntropyEncParams.scratch]

			// Minimum raw_len: 4 for RANS4, 8 for RANS8
			tmp = 4
			if mode == ENT_RANS8 then
				tmp = 8
			end
			val := slen
			val <<= 1
			val += 128
			mem64[stack + frame.stage_cap] = val
			a0 := val
			a3 = ENC_FIXED_SCRATCH
			a0 += a3
			a1 = mem64[p + EntropyEncParams.scratch_len]
			movi @a2, ULEB_MAX_VAL

			if slen <u tmp then
				r0 = 0
				r1 = 0
			elseif slen >u a2 then
				r0 = 0
				r1 = 0
			elseif scr == 0 then
				r0 = 0
				r1 = 0
			elseif a1 <u a0 then
				r0 = 0
				r1 = 0
			else
				// Zero counts[256] (1024 bytes)
				a0 = 0
				val = 0
				while a0 <u 1024 do
					mem64[scr + a0] = val
					a0 += 8
				end

				// Build byte histogram
				a0 = 0
				while a0 <u slen do
					tmp = mem8[src + a0]
					tmp <<= 2
					val = mem32[scr + tmp]
					val += 1
					mem32[scr + tmp] = val
					a0 += 1
				end

				// Normalize frequencies via rans.normalize_freqs
				a0 := scr
				a1 = 256
				a2 := scr
				a2 += ENC_OFF_NORM
				invoke rans.normalize_freqs
				if r0 == 0 then
					r0 = 0
					r1 = 0
				else
					// Build rANS encode table via rans.build_enc_table
					a0 := scr
					a0 += ENC_OFF_NORM
					a1 := scr
					a1 += ENC_OFF_RANS_TBL
					invoke rans.build_enc_table
					if r0 == 0 then
						r0 = 0
						r1 = 0
					else
						// Encode compact freq header into ENC_OFF_FREQ_HDR (512B)
						a0 := scr
						a0 += ENC_OFF_NORM
						a1 := scr
						a1 += ENC_OFF_FREQ_HDR
						a2 = 512
						invoke _write_freq_hdr
						if r1 == 0 then
							r0 = 0
							r1 = 0
						else
							mem64[stack + frame.hdr_len] = r0

							// Encode payload into scratch staging buffer via rans.encode_4way / encode_8way
							addr_stack @a0, frame.rp
							mem64[a0 + rans.RansParams.src] = src
							mem64[a0 + rans.RansParams.src_len] = slen
							tmp := scr
							val = ENC_FIXED_SCRATCH
							tmp += val
							mem64[a0 + rans.RansParams.dst] = tmp
							tmp = mem64[stack + frame.stage_cap]
							mem64[a0 + rans.RansParams.dst_cap] = tmp
							tmp := scr
							tmp += ENC_OFF_RANS_TBL
							mem64[a0 + rans.RansParams.table] = tmp

							if mode == ENT_RANS4 then
								invoke rans.encode_4way
							else
								invoke rans.encode_8way
							end

							if r1 == 0 then
								r0 = 0
								r1 = 0
							else
								mem64[stack + frame.coded_len] = r0
								val := r0
								tmp = mem64[stack + frame.hdr_len]
								val += tmp
								mem64[stack + frame.pay_len] = val

								// Check pay_len fits in 4-byte ULEB128
								a0 := val
								invoke _uleb_size
								if r0 == 0 then
									r0 = 0
									r1 = 0
								else
									// Write [mode] [ULEB(slen)] [ULEB(pay_len)] [freq_hdr] [rans_coded]
									a0 = mem64[p + EntropyEncParams.dst]
									a2 = mem64[p + EntropyEncParams.dst_cap]
									if a2 <u 1 then
										r0 = 0
										r1 = 0
									else
										mem8[a0] = mode
										a1 = 1
										a3 := slen
										invoke _write_uleb
										if r0 == 0 then
											r0 = 0
											r1 = 0
										else
											a1 := r0
											a0 = mem64[p + EntropyEncParams.dst]
											a2 = mem64[p + EntropyEncParams.dst_cap]
											a3 = mem64[stack + frame.pay_len]
											invoke _write_uleb
											if r0 == 0 then
												r0 = 0
												r1 = 0
											else
												a1 := r0
												val = mem64[p + EntropyEncParams.dst_cap]
												val -= a1
												tmp = mem64[stack + frame.pay_len]
												if val <u tmp then
													r0 = 0
													r1 = 0
												else
													a0 = mem64[p + EntropyEncParams.dst]
													// Copy freq_hdr
													a2 = mem64[stack + frame.hdr_len]
													a3 := scr
													a3 += ENC_OFF_FREQ_HDR
													val = 0
													while val <u a2 do
														tmp = mem8[a3 + val]
														mem8[a0 + a1] = tmp
														a1 += 1
														val += 1
													end

													// Copy rans_coded
													a2 = mem64[stack + frame.coded_len]
													a3 := scr
													tmp = ENC_FIXED_SCRATCH
													a3 += tmp
													val = 0
													while val <u a2 do
														tmp = mem8[a3 + val]
														mem8[a0 + a1] = tmp
														a1 += 1
														val += 1
													end

													r0 := a1
													r1 = 1
												end
											end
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

// Decodes ENT_RANS4 / ENT_RANS8 payload into p.dst using std/enc/rans.asm.
// Returns ok (0/1).
_decode_rans:
	do
		let ctx_in @ abi.arg0
		let p @ abi.s0, pay @ abi.s1, pay_len @ abi.s2, scr @ abi.s3, mode @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dp: u64[5], raw_len: u64), align 16
			p = mem64[ctx_in + _DecSubCtx.p]
			pay = mem64[ctx_in + _DecSubCtx.pay_ptr]
			pay_len = mem64[ctx_in + _DecSubCtx.pay_len]
			tmp = mem64[ctx_in + _DecSubCtx.raw_len]
			mem64[stack + frame.raw_len] = tmp
			mode = mem32[ctx_in + _DecSubCtx.mode]
			scr = mem64[p + EntropyDecParams.scratch]

			val = 4
			if mode == ENT_RANS8 then
				val = 8
			end
			a0 = mem64[p + EntropyDecParams.scratch_len]
			a1 = DEC_SCRATCH_BYTES
			if tmp <u val then
				r0 = 0
			elseif pay_len == 0 then
				r0 = 0
			elseif scr == 0 then
				r0 = 0
			elseif a0 <u a1 then
				r0 = 0
			else
				// Decode compact freq header into DEC_OFF_NORM
				a0 := pay
				a1 := pay_len
				a2 := scr
				a2 += DEC_OFF_NORM
				invoke _read_freq_hdr
				if r1 == 0 then
					r0 = 0
				else
					// Advance pay past freq header
					pay += r0
					pay_len -= r0

					// Build rANS decode table via rans.build_dec_table
					a0 := scr
					a0 += DEC_OFF_NORM
					a1 := scr
					a1 += DEC_OFF_RANS_TBL
					invoke rans.build_dec_table
					if r0 == 0 then
						r0 = 0
					else
						// Decode via rans.decode_4way or rans.decode_8way
						addr_stack @a0, frame.dp
						mem64[a0 + rans.RansDecParams.src] = pay
						mem64[a0 + rans.RansDecParams.src_len] = pay_len
						tmp = mem64[p + EntropyDecParams.dst]
						mem64[a0 + rans.RansDecParams.dst] = tmp
						tmp = mem64[stack + frame.raw_len]
						mem64[a0 + rans.RansDecParams.out_len] = tmp
						tmp := scr
						tmp += DEC_OFF_RANS_TBL
						mem64[a0 + rans.RansDecParams.table] = tmp

						if mode == ENT_RANS4 then
							invoke rans.decode_4way
						else
							invoke rans.decode_8way
						end
					end
				end
			end
		end
		ret
	end

// Encodes using a specific entropy mode (0..4). Returns (bytes_written, ok).
encode_mode:
	do
		let p_in @ abi.arg0, mode_in @ abi.arg1
		let p @ abi.s0, src @ abi.s1, slen @ abi.s2, dst @ abi.s3, dcap @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			p := p_in
			a3 := mode_in
			a3 <<= 32
			a3 >>= 32
			src = mem64[p + EntropyEncParams.src]
			slen = mem64[p + EntropyEncParams.src_len]
			dst = mem64[p + EntropyEncParams.dst]
			dcap = mem64[p + EntropyEncParams.dst_cap]

			movi @tmp, ULEB_MAX_VAL
			if dst == 0 then
				r0 = 0
				r1 = 0
			elseif slen >u tmp then
				r0 = 0
				r1 = 0
			elseif slen >u 0 then
				if src == 0 then
					r0 = 0
					r1 = 0
				else
					if a3 == ENT_RAW then
						if dcap <u 1 then
							r0 = 0
							r1 = 0
						else
							tmp = ENT_RAW
							mem8[dst] = tmp
							a0 := dst
							a1 = 1
							a2 := dcap
							a3 := slen
							invoke _write_uleb
							if r0 == 0 then
								r0 = 0
								r1 = 0
							else
								val := dcap
								val -= r0
								if val <u slen then
									r0 = 0
									r1 = 0
								else
									a0 := r0
									a1 = 0
									while a1 <u slen do
										tmp = mem8[src + a1]
										mem8[dst + a0] = tmp
										a0 += 1
										a1 += 1
									end
									r0 := a0
									r1 = 1
								end
							end
						end
					elseif a3 == ENT_RLE then
						// Verify all bytes equal src[0]
						val = mem8[src]
						a0 = 1
						a1 = 1
						while a0 <u slen do
							tmp = mem8[src + a0]
							if tmp ~= val then
								a1 = 0
								break
							end
							a0 += 1
						end
						if a1 == 0 then
							r0 = 0
							r1 = 0
						elseif dcap <u 3 then
							r0 = 0
							r1 = 0
						else
							tmp = ENT_RLE
							mem8[dst] = tmp
							a0 := dst
							a1 = 1
							a2 := dcap
							a3 := slen
							invoke _write_uleb
							if r0 == 0 then
								r0 = 0
								r1 = 0
							elseif r0 >=u dcap then
								r0 = 0
								r1 = 0
							else
								val = mem8[src]
								mem8[dst + r0] = val
								r0 += 1
								r1 = 1
							end
						end
					elseif a3 == ENT_HUFF4 then
						a0 := p
						invoke _encode_huff4
					elseif a3 == ENT_RANS4 then
						a0 := p
						a1 = ENT_RANS4
						invoke _encode_rans
					elseif a3 == ENT_RANS8 then
						a0 := p
						a1 = ENT_RANS8
						invoke _encode_rans
					else
						r0 = 0
						r1 = 0
					end
				end
			else
				// slen == 0: only ENT_RAW is valid -> [0x00, 0x00]
				if a3 == ENT_RAW then
					if dcap <u 2 then
						r0 = 0
						r1 = 0
					else
						tmp = 0
						mem8[dst] = tmp
						mem8[dst + 1] = tmp
						r0 = 2
						r1 = 1
					end
				else
					r0 = 0
					r1 = 0
				end
			end
		end
		ret
	end

// Evaluates allowed modes in p.allowed_modes and emits the strictly smallest valid encoding.
// Returns (bytes_written, ok).
encode_best:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, src @ abi.s1, slen @ abi.s2, allowed @ abi.s3, best_len @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(trial_p: u64[7], trial_buf: u64, have_best: u64), align 16
			p := p_in
			src = mem64[p + EntropyEncParams.src]
			slen = mem64[p + EntropyEncParams.src_len]
			allowed = mem32[p + EntropyEncParams.allowed_modes]
			tmp = mem64[p + EntropyEncParams.dst]
			movi @val, ULEB_MAX_VAL

			if tmp == 0 then
				r0 = 0
				r1 = 0
			elseif slen >u val then
				r0 = 0
				r1 = 0
			elseif slen == 0 then
				// Empty stream MUST use ENT_RAW
				tmp := allowed
				tmp &= 1
				if tmp == 0 then
					r0 = 0
					r1 = 0
				else
					a0 := p
					a1 = ENT_RAW
					invoke encode_mode
				end
			elseif src == 0 then
				r0 = 0
				r1 = 0
			else
				// Check constant stream -> ENT_RLE if allowed
				tmp := allowed
				tmp &= 2
				a2 = 0
				if tmp ~= 0 then
					val = mem8[src]
					a0 = 1
					a2 = 1
					while a0 <u slen do
						tmp = mem8[src + a0]
						if tmp ~= val then
							a2 = 0
							break
						end
						a0 += 1
					end
				end

				if a2 == 1 then
					a0 := p
					a1 = ENT_RLE
					invoke encode_mode
				else
					// General case: try allowed HUFF4 / RANS4 / RANS8 into trial_buf, compare with RAW
					best_len = 0
					best_len -= 1
					tmp = 0
					mem64[stack + frame.have_best] = tmp

					tmp := allowed
					tmp &= 28
					if tmp ~= 0 then
						if slen >=u 4 then
							// Verify scratch >= enc_scratch_size(slen)
							a0 := slen
							invoke enc_scratch_size
							val = mem64[p + EntropyEncParams.scratch]
							tmp = mem64[p + EntropyEncParams.scratch_len]
							if val ~= 0 then
								if tmp >=u r0 then
									// trial_buf = scratch + ENC_FIXED_SCRATCH + 2*slen + 128
									a0 := slen
									a0 <<= 1
									tmp = ENC_FIXED_SCRATCH
									a0 += tmp
									a0 += 128
									a1 := val
									a1 += a0
									mem64[stack + frame.trial_buf] = a1

									// trial_cap = min(dst_cap, slen + 128)
									a2 := slen
									a2 += 128
									tmp = mem64[p + EntropyEncParams.dst_cap]
									if tmp <u a2 then
										a2 := tmp
									end

									addr_stack @tmp, frame.trial_p
									mem64[tmp + EntropyEncParams.src] = src
									mem64[tmp + EntropyEncParams.src_len] = slen
									mem64[tmp + EntropyEncParams.dst] = a1
									mem64[tmp + EntropyEncParams.dst_cap] = a2
									mem64[tmp + EntropyEncParams.scratch] = val
									mem64[tmp + EntropyEncParams.scratch_len] = a0
									a0 = 0
									mem64[tmp + EntropyEncParams.allowed_modes] = a0

									// Try ENT_HUFF4 (bit 2)
									val := allowed
									val &= 4
									if val ~= 0 then
										addr_stack @a0, frame.trial_p
										a1 = ENT_HUFF4
										invoke encode_mode
										if r1 == 1 then
											if r0 <u best_len then
												best_len := r0
												val = 1
												mem64[stack + frame.have_best] = val
												a0 = mem64[p + EntropyEncParams.dst]
												a1 = mem64[stack + frame.trial_buf]
												a2 = 0
												while a2 <u best_len do
													tmp = mem8[a1 + a2]
													mem8[a0 + a2] = tmp
													a2 += 1
												end
											end
										end
									end

									// Try ENT_RANS4 (bit 3)
									val := allowed
									val &= 8
									if val ~= 0 then
										addr_stack @a0, frame.trial_p
										a1 = ENT_RANS4
										invoke encode_mode
										if r1 == 1 then
											if r0 <u best_len then
												best_len := r0
												val = 1
												mem64[stack + frame.have_best] = val
												a0 = mem64[p + EntropyEncParams.dst]
												a1 = mem64[stack + frame.trial_buf]
												a2 = 0
												while a2 <u best_len do
													tmp = mem8[a1 + a2]
													mem8[a0 + a2] = tmp
													a2 += 1
												end
											end
										end
									end

									// Try ENT_RANS8 (bit 4, requires slen >= 8)
									val := allowed
									val &= 16
									if val ~= 0 then
										if slen >=u 8 then
											addr_stack @a0, frame.trial_p
											a1 = ENT_RANS8
											invoke encode_mode
											if r1 == 1 then
												if r0 <u best_len then
													best_len := r0
													val = 1
													mem64[stack + frame.have_best] = val
													a0 = mem64[p + EntropyEncParams.dst]
													a1 = mem64[stack + frame.trial_buf]
													a2 = 0
													while a2 <u best_len do
														tmp = mem8[a1 + a2]
														mem8[a0 + a2] = tmp
														a2 += 1
													end
												end
											end
										end
									end
								end
							end
						end
					end

					// Compare with ENT_RAW if allowed (bit 0)
					val := allowed
					val &= 1
					if val ~= 0 then
						a0 := slen
						invoke _uleb_size
						tmp := r0
						tmp += 1
						tmp += slen
						val = mem64[stack + frame.have_best]
						if val == 0 then
							a0 := p
							a1 = ENT_RAW
							invoke encode_mode
						elseif tmp <u best_len then
							a0 := p
							a1 = ENT_RAW
							invoke encode_mode
						else
							r0 := best_len
							r1 = 1
						end
					else
						val = mem64[stack + frame.have_best]
						if val == 1 then
							r0 := best_len
							r1 = 1
						else
							r0 = 0
							r1 = 0
						end
					end
				end
			end
		end
		ret
	end

// Decodes next Corphish entropy sub-stream from p.src[0..p.src_len).
// Returns (src_bytes_consumed, ok); writes *p.out_ptr and *p.out_raw_len on success.
decode:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, src @ abi.s1, slen @ abi.s2, mode @ abi.s3, raw_len @ abi.s4
		let tmp @ abi.t0, val @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(sub_ctx: u64[5], pay_pos: u64, pay_len: u64), align 16
			p := p_in
			src = mem64[p + EntropyDecParams.src]
			slen = mem64[p + EntropyDecParams.src_len]
			tmp = mem64[p + EntropyDecParams.out_ptr]
			val = mem64[p + EntropyDecParams.out_raw_len]

			if src == 0 then
				r0 = 0
				r1 = 0
			elseif slen <u 2 then
				r0 = 0
				r1 = 0
			elseif tmp == 0 then
				r0 = 0
				r1 = 0
			elseif val == 0 then
				r0 = 0
				r1 = 0
			else
				mode = mem8[src]
				// Read ULEB128(raw_len) starting at offset 1
				a0 := src
				a1 = 1
				a2 := slen
				invoke _read_uleb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				else
					raw_len := r0
					mem64[stack + frame.pay_pos] = r1
					tmp = mem64[p + EntropyDecParams.max_raw_len]
					if raw_len >u tmp then
						r0 = 0
						r1 = 0
					elseif mode == ENT_RAW then
						// Zero-copy alias directly into src + hdr_len
						val := slen
						val -= r1
						if val <u raw_len then
							r0 = 0
							r1 = 0
						else
							tmp := src
							tmp += r1
							a0 = mem64[p + EntropyDecParams.out_ptr]
							mem64[a0] = tmp
							a0 = mem64[p + EntropyDecParams.out_raw_len]
							mem64[a0] = raw_len
							r0 := r1
							r0 += raw_len
							r1 = 1
						end
					elseif mode == ENT_RLE then
						// Requires raw_len >= 1 and 1 fill byte
						a0 = mem64[p + EntropyDecParams.dst]
						if raw_len == 0 then
							r0 = 0
							r1 = 0
						elseif r1 >=u slen then
							r0 = 0
							r1 = 0
						elseif a0 == 0 then
							r0 = 0
							r1 = 0
						else
							val = mem8[src + r1]
							r1 += 1
							mem64[stack + frame.pay_pos] = r1
							// Broadcast fill byte across 8 bytes for fast fill
							tmp := val
							tmp <<= 8
							val |= tmp
							tmp := val
							tmp <<= 16
							val |= tmp
							tmp := val
							tmp <<= 32
							val |= tmp

							a1 = 0
							a2 := raw_len
							a2 &= 7
							tmp := raw_len
							tmp -= a2
							while a1 <u tmp do
								mem64[a0 + a1] = val
								a1 += 8
							end
							while a1 <u raw_len do
								mem8[a0 + a1] = val
								a1 += 1
							end

							a1 = mem64[p + EntropyDecParams.out_ptr]
							mem64[a1] = a0
							a1 = mem64[p + EntropyDecParams.out_raw_len]
							mem64[a1] = raw_len
							r0 = mem64[stack + frame.pay_pos]
							r1 = 1
						end
					elseif mode <=u ENT_RANS8 then
						// ENT_HUFF4 (2), ENT_RANS4 (3), ENT_RANS8 (4): read ULEB128(payload_len)
						a0 = mem64[p + EntropyDecParams.dst]
						if a0 == 0 then
							r0 = 0
							r1 = 0
						else
							a0 := src
							a1 = mem64[stack + frame.pay_pos]
							a2 := slen
							invoke _read_uleb
							if r1 == 0 then
								r0 = 0
								r1 = 0
							else
								mem64[stack + frame.pay_len] = r0
								mem64[stack + frame.pay_pos] = r1
								val := slen
								val -= r1
								if val <u r0 then
									r0 = 0
									r1 = 0
								else
									addr_stack @a0, frame.sub_ctx
									mem64[a0 + _DecSubCtx.p] = p
									tmp := src
									val = mem64[stack + frame.pay_pos]
									tmp += val
									mem64[a0 + _DecSubCtx.pay_ptr] = tmp
									val = mem64[stack + frame.pay_len]
									mem64[a0 + _DecSubCtx.pay_len] = val
									mem64[a0 + _DecSubCtx.raw_len] = raw_len
									mem32[a0 + _DecSubCtx.mode] = mode

									if mode == ENT_HUFF4 then
										invoke _decode_huff4
									else
										invoke _decode_rans
									end

									if r0 == 0 then
										r0 = 0
										r1 = 0
									else
										tmp = mem64[p + EntropyDecParams.dst]
										a0 = mem64[p + EntropyDecParams.out_ptr]
										mem64[a0] = tmp
										a0 = mem64[p + EntropyDecParams.out_raw_len]
										mem64[a0] = raw_len
										r0 = mem64[stack + frame.pay_pos]
										tmp = mem64[stack + frame.pay_len]
										r0 += tmp
										r1 = 1
									end
								end
							end
						end
					else
						r0 = 0
						r1 = 0
					end
				end
			end
		end
		ret
	end

end
