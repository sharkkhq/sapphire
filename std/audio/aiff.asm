// std/audio/aiff.asm — Layer 1: Freestanding AIFF & AIFF-C Audio Decoder and Encoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (L0), std/audio/stream.asm (L1), std/audio/pcm.asm (L1).
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import, pin-safe.
// All public and internal routines take <= 4 GP arguments (abi.arg0..arg3).

module_version 1, 0, 0

import "types.asm" as at
import "stream.asm" as astream
import "pcm.asm" as pcm

// ============================================================================
// Constants & Big-Endian FourCC Identifiers
// ============================================================================

_SCRATCH_DEFAULT = 4096

_FOURCC_FORM = 0x464F524D
_FOURCC_AIFF = 0x41494646
_FOURCC_AIFC = 0x41494643
_FOURCC_FVER = 0x46564552
_FOURCC_COMM = 0x434F4D4D
_FOURCC_SSND = 0x53534E44

_FOURCC_NONE = 0x4E4F4E45
_FOURCC_TWOS = 0x74776F73
_FOURCC_SOWT = 0x736F7774
_FOURCC_FL32 = 0x666C3332
_FOURCC_FL32_UC = 0x464C3332
_FOURCC_FL64 = 0x666C3634
_FOURCC_FL64_UC = 0x464C3634
_FOURCC_ULAW = 0x756C6177
_FOURCC_ULAW_UC = 0x554C4157
_FOURCC_ALAW = 0x616C6177
_FOURCC_ALAW_UC = 0x414C4157

_AIFC_VERSION_1 = 0xA2805140

// ============================================================================
// Caller-Owned Structs (C layout + static assertions)
// ============================================================================

struct AiffDecoder, layout=c
	src:         ptr
	scratch:     ptr
	scratch_len: usize
	info:        at.StreamInfo
	data_off:    u64
	data_size:   u64
	cur_frame:   u64
	is_s8:       u32
	opened:      u32
end

assert AiffDecoder.SIZE == 120
assert AiffDecoder.ALIGN == 8
assert AiffDecoder.src == 0
assert AiffDecoder.scratch == 8
assert AiffDecoder.scratch_len == 16
assert AiffDecoder.info == 24
assert AiffDecoder.data_off == 88
assert AiffDecoder.data_size == 96
assert AiffDecoder.cur_frame == 104
assert AiffDecoder.is_s8 == 112
assert AiffDecoder.opened == 116

struct AiffEncoder, layout=c
	sink:           ptr
	scratch:        ptr
	scratch_len:    usize
	cfg:            at.EncoderConfig
	header_off:     u64
	frames_written: u64
	data_bytes:     u64
	is_aifc:        u32
	opened:         u32
	finished:       u32
	_pad:           u32
end

assert AiffEncoder.SIZE == 104
assert AiffEncoder.ALIGN == 8
assert AiffEncoder.sink == 0
assert AiffEncoder.scratch == 8
assert AiffEncoder.scratch_len == 16
assert AiffEncoder.cfg == 24
assert AiffEncoder.header_off == 64
assert AiffEncoder.frames_written == 72
assert AiffEncoder.data_bytes == 80
assert AiffEncoder.is_aifc == 88
assert AiffEncoder.opened == 92
assert AiffEncoder.finished == 96

// ============================================================================
// Internal Helper Contracts (<= 4 GP args)
// ============================================================================

contract _read_be16
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _read_be32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _write_be16
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _write_be32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _xor_s8_buf
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _parse_ext80_u32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _write_ext80_u32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Public Routine Contracts (all <= 4 GP args, pin-safe, Hydro FFI annotated)
// ============================================================================

// hydro: function probe(head: *const u8, len: usize): u32
contract probe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.lr, flags
	stack_net 0
end

// hydro: function query_scratch(info: *const at.StreamInfo): usize
contract query_scratch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function open(dec: *AiffDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_f32(dec: *AiffDecoder, dst: *f32, max_frames: u32): isize
contract read_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_i16(dec: *AiffDecoder, dst: *i16, max_frames: u32): isize
contract read_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function seek(dec: *AiffDecoder, frame_idx: u64): i32
contract seek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function reset(dec: *AiffDecoder): i32
contract reset
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function fill_decoder_ops(out_ops: *at.DecoderOps)
contract fill_decoder_ops
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function enc_query_scratch(cfg: *const at.EncoderConfig): usize
contract enc_query_scratch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function enc_open(enc: *AiffEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice): i32
contract enc_open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_f32(enc: *AiffEncoder, src: *const f32, frames: u32): isize
contract enc_write_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_i16(enc: *AiffEncoder, src: *const i16, frames: u32): isize
contract enc_write_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_finish(enc: *AiffEncoder): i32
contract enc_finish
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function fill_encoder_ops(out_ops: *at.EncoderOps)
contract fill_encoder_ops
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding implementation)
// ============================================================================

region text, align=16

// ---- Big-Endian & Pure-Integer Helpers ----

// _read_be16(arg0=ptr) -> ret0=u16
align 16
_read_be16:
	do
		let p @ abi.arg0, hi @ abi.t0, lo @ abi.t1, res @ abi.ret0
		hi = mem8[p]
		hi <<= 8
		lo = mem8[p + 1]
		hi |= lo
		res := hi
		ret
	end

// _read_be32(arg0=ptr) -> ret0=u32
align 16
_read_be32:
	do
		let p @ abi.arg0, acc @ abi.t0, b @ abi.t1, res @ abi.ret0
		acc = mem8[p]
		acc <<= 8
		b = mem8[p + 1]
		acc |= b
		acc <<= 8
		b = mem8[p + 2]
		acc |= b
		acc <<= 8
		b = mem8[p + 3]
		acc |= b
		res := acc
		ret
	end

// _write_be16(arg0=dst, arg1=val)
align 16
_write_be16:
	do
		let dst @ abi.arg0, val @ abi.arg1, tmp @ abi.t0
		tmp = val
		tmp >>= 8
		mem8[dst] = tmp
		mem8[dst + 1] = val
		ret
	end

// _write_be32(arg0=dst, arg1=val)
align 16
_write_be32:
	do
		let dst @ abi.arg0, val @ abi.arg1, tmp @ abi.t0
		tmp = val
		tmp >>= 24
		mem8[dst] = tmp
		tmp = val
		tmp >>= 16
		mem8[dst + 1] = tmp
		tmp = val
		tmp >>= 8
		mem8[dst + 2] = tmp
		mem8[dst + 3] = val
		ret
	end

// _udiv64(arg0=num, arg1=den) -> ret0=quotient (returns 0 if den == 0)
align 16
_udiv64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let quot @ abi.arg2, rem @ abi.arg3
		let cnt @ abi.t0, bit @ abi.t1
		let res @ abi.ret0

		if den == 0 then
			res = 0
			ret
		end
		quot = 0
		rem = 0
		cnt = 64
		while cnt ~= 0 do
			rem <<= 1
			bit = num
			bit >>= 63
			rem |= bit
			num <<= 1
			quot <<= 1
			if rem >=u den then
				rem -= den
				quot |= 1
			end
			cnt -= 1
		end
		res := quot
		ret
	end

// _xor_s8_buf(arg0=buf, arg1=count) — toggles bit 7 on each byte (i8 <-> u8)
align 16
_xor_s8_buf:
	do
		let buf @ abi.arg0, rem @ abi.arg1, val @ abi.t0
		while rem ~= 0 do
			val = mem8[buf]
			val ^= 0x80
			mem8[buf] = val
			buf += 1
			rem -= 1
		end
		ret
	end

// _parse_ext80_u32(arg0=ptr) -> ret0=u32 sample rate (0 if invalid/negative/NaN/Inf/overflow)
align 16
_parse_ext80_u32:
	do
		let p @ abi.arg0
		let se @ abi.arg1, mant @ abi.arg2, idx @ abi.arg3
		let tmp @ abi.t0, sh @ abi.t1
		let res @ abi.ret0

		// Read 16-bit big-endian sign + biased exponent
		se = mem8[p]
		se <<= 8
		tmp = mem8[p + 1]
		se |= tmp

		// Reject negative sign (bit 15 == 1)
		tmp = se
		tmp &= 0x8000
		if tmp ~= 0 then
			res = 0
			ret
		end

		// Reject exp == 0x7FFF (NaN/Inf), exp < 16383 (< 1.0 or 0), exp > 16414 (>= 2^32)
		tmp = 16383
		if se <u tmp then
			res = 0
			ret
		end
		tmp = 16414
		if se >u tmp then
			res = 0
			ret
		end

		// Read 64-bit big-endian mantissa from p+2..p+9
		mant = 0
		idx = 2
		while idx <u 10 do
			mant <<= 8
			tmp = mem8[p + idx]
			mant |= tmp
			idx += 1
		end

		if mant == 0 then
			res = 0
			ret
		end

		// shift = 63 - (se - 16383) = 16446 - se (in range 32..63)
		sh = 16446
		sh -= se

		// Compute val = mant >> sh (via loop for portable 6-ABI shift)
		// Also track the last shifted-out bit for nearest-integer rounding.
		idx = 0
		while sh ~= 0 do
			idx = mant
			idx &= 1
			mant >>= 1
			sh -= 1
		end

		// Round half up if not overflowing u32
		if idx ~= 0 then
			movi @tmp, 0xFFFFFFFF
			if mant <u tmp then
				mant += 1
			end
		end

		movi @tmp, 0xFFFFFFFF
		if mant >u tmp then
			res = 0
			ret
		end

		res := mant
		ret
	end

// _write_ext80_u32(arg0=dst, arg1=rate: u32) — encodes rate bit-exactly as 10-byte BE IEEE-754 ext80
align 16
_write_ext80_u32:
	do
		let dst @ abi.arg0, rate @ abi.arg1
		let exp @ abi.arg2, idx @ abi.arg3
		let tmp @ abi.t0, mant @ abi.t1

		mant:32 = rate:32
		if mant == 0 then
			idx = 0
			tmp = 0
			while idx <u 10 do
				mem8[dst + idx] = tmp
				idx += 1
			end
			ret
		end

		// Normalize mant left until bit 63 is 1 (signed value < 0)
		exp = 16446
		while mant >=s 0 do
			mant <<= 1
			exp -= 1
		end

		// Write 2-byte big-endian exponent
		tmp = exp
		tmp >>= 8
		mem8[dst] = tmp
		mem8[dst + 1] = exp

		// Write 8-byte big-endian mantissa at dst+2..dst+9
		idx = 9
		while idx >=u 2 do
			mem8[dst + idx] = mant
			mant >>= 8
			idx -= 1
		end
		ret
	end

// ============================================================================
// Public Decoder Routines
// ============================================================================

// probe(arg0=head, arg1=len) -> ret0=95 (AIFF/AIFC) or 0
align 16
probe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let head_s @ abi.s0

		if a0 == 0 then
			res = 0
			ret
		end
		if a1 <u 12 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, align 16
			head_s = a0
			invoke _read_be32
			movi @t0, _FOURCC_FORM
			if res:32 ~= t0:32 then
				res = 0
			else
				a0 = head_s
				a0 += 8
				invoke _read_be32
				movi @t0, _FOURCC_AIFF
				movi @t1, _FOURCC_AIFC
				if res:32 == t0:32 then
					res = 95
				elseif res:32 == t1:32 then
					res = 95
				else
					res = 0
				end
			end
		end
		ret
	end

// query_scratch(arg0=info) -> ret0=4096
align 16
query_scratch:
	do
		let res @ abi.ret0
		res = _SCRATCH_DEFAULT
		ret
	end

// open(arg0=dec, arg1=src, arg2=scratch, arg3=out_info) -> ret0=Status
align 16
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let dec_s @ abi.s0, src_s @ abi.s1, rel_s @ abi.s2, end_s @ abi.s3, flags_s @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[32], out_info: u64, sc_buf: u64, sc_len: u64, base_off: u64, is_aifc: u64, has_comm: u64, has_ssnd: u64, ssnd_first: u64, data_off: u64, data_size: u64, csize: u64, pad: u64, num_ch: u64, num_fr: u64, sbits: u64, srate: u64, sfmt: u64, is_s8: u64, sflags: u64), align 16
			dec_s = a0
			src_s = a1
			mem64[stack + frame.out_info] = a3

			// Validate scratch slice
			t0 = mem64[a2 + at.ScratchSlice.buf]
			t1 = mem64[a2 + at.ScratchSlice.len]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			if t1 == 0 then
				res = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.sc_buf] = t0
			mem64[stack + frame.sc_len] = t1

			// Mark decoder closed and zero tracking locals
			t0 = 0
			mem32[dec_s + AiffDecoder.opened] = t0:32
			mem32[dec_s + AiffDecoder.is_s8] = t0:32
			mem64[stack + frame.base_off] = t0
			mem64[stack + frame.is_aifc] = t0
			mem64[stack + frame.has_comm] = t0
			mem64[stack + frame.has_ssnd] = t0
			mem64[stack + frame.ssnd_first] = t0
			mem64[stack + frame.data_off] = t0
			mem64[stack + frame.data_size] = t0
			mem64[stack + frame.is_s8] = t0
			mem64[stack + frame.sflags] = t0

			// Query starting byte offset if source supports tell
			t0 = mem64[src_s + at.ByteSource.tell]
			if t0 ~= 0 then
				a0 = src_s
				invoke astream.source_tell
				if res >=s 0 then
					mem64[stack + frame.base_off] = res
				end
			end

			// Read 12-byte FORM container header
			a0 = src_s
			addr_stack @a1, frame.hdr
			a2 = 12
			invoke astream.source_read_exact
			if res ~= at.Status.OK then
				goto .done
			end

			// Verify "FORM"
			addr_stack @a0, frame.hdr
			invoke _read_be32
			movi @t0, _FOURCC_FORM
			if res:32 ~= t0:32 then
				res = at.Status.CORRUPT
				goto .done
			end

			// Read form_size (must be >= 4)
			addr_stack @a0, frame.hdr
			a0 += 4
			invoke _read_be32
			if res <u 4 then
				res = at.Status.CORRUPT
				goto .done
			end
			end_s = res
			end_s += 8

			// Verify "AIFF" or "AIFC"
			addr_stack @a0, frame.hdr
			a0 += 8
			invoke _read_be32
			movi @t0, _FOURCC_AIFF
			movi @t1, _FOURCC_AIFC
			if res:32 == t0:32 then
				t0 = 0
				mem64[stack + frame.is_aifc] = t0
			elseif res:32 == t1:32 then
				t0 = 1
				mem64[stack + frame.is_aifc] = t0
			else
				res = at.Status.CORRUPT
				goto .done
			end

			rel_s = 12

			// Sequential chunk parsing loop
			while rel_s <u end_s do
				t0 = end_s
				t0 -= rel_s
				if t0 <u 8 then
					break
				end

				// Read 8-byte chunk header
				a0 = src_s
				addr_stack @a1, frame.hdr
				a2 = 8
				invoke astream.source_read_exact
				if res ~= at.Status.OK then
					goto .done
				end
				rel_s += 8

				addr_stack @a0, frame.hdr
				invoke _read_be32
				flags_s := res // chunk_id in flags_s

				addr_stack @a0, frame.hdr
				a0 += 4
				invoke _read_be32
				mem64[stack + frame.csize] = res
				t0 = res
				t0 &= 1
				mem64[stack + frame.pad] = t0

				// Check "COMM"
				movi @t0, _FOURCC_COMM
				if flags_s:32 == t0:32 then
					t0 = mem64[stack + frame.is_aifc]
					t1 = mem64[stack + frame.csize]
					if t0 == 0 then
						if t1 <u 18 then
							res = at.Status.CORRUPT
							goto .done
						end
						a2 = 18
					else
						if t1 <u 22 then
							res = at.Status.CORRUPT
							goto .done
						end
						a2 = 22
					end

					// Read COMM base (18 bytes for AIFF, 22 bytes for AIFC)
					a0 = src_s
					addr_stack @a1, frame.hdr
					invoke astream.source_read_exact
					if res ~= at.Status.OK then
						goto .done
					end

					// numChannels (be16 at +0)
					addr_stack @a0, frame.hdr
					invoke _read_be16
					if res == 0 then
						res = at.Status.CORRUPT
						goto .done
					end
					mem64[stack + frame.num_ch] = res

					// numSampleFrames (be32 at +2)
					addr_stack @a0, frame.hdr
					a0 += 2
					invoke _read_be32
					mem64[stack + frame.num_fr] = res

					// sampleSize (be16 at +6)
					addr_stack @a0, frame.hdr
					a0 += 6
					invoke _read_be16
					mem64[stack + frame.sbits] = res

					// sampleRate (ext80 at +8..+17)
					addr_stack @a0, frame.hdr
					a0 += 8
					invoke _parse_ext80_u32
					if res == 0 then
						res = at.Status.CORRUPT
						goto .done
					end
					mem64[stack + frame.srate] = res

					// Determine SampleFormat, is_s8, and StreamFlags
					t0 = 0
					mem64[stack + frame.is_s8] = t0
					t0 = mem64[stack + frame.is_aifc]
					if t0 == 0 then
						// Standard AIFF: signed big-endian PCM
						t1 = mem64[stack + frame.sbits]
						match t1
							when 8 then
								t0 = at.SampleFormat.U8
								a0 = 1
								mem64[stack + frame.is_s8] = a0
							when 16 then
								t0 = at.SampleFormat.I16_BE
							when 24 then
								t0 = at.SampleFormat.I24_BE
							when 32 then
								t0 = at.SampleFormat.I32_BE
							else
								res = at.Status.UNSUPPORTED
								goto .done
						end
						mem64[stack + frame.sfmt] = t0
						t0 = at.StreamFlags.LOSSLESS
						t0 |= at.StreamFlags.BIG_ENDIAN
						mem64[stack + frame.sflags] = t0
					else
						// AIFF-C: inspect compressionType fourCC at +18
						addr_stack @a0, frame.hdr
						a0 += 18
						invoke _read_be32
						a1 := res // compressionType
						t1 = mem64[stack + frame.sbits]

						movi @t0, _FOURCC_NONE
						movi @a2, _FOURCC_TWOS
						if a1:32 == t0:32 then
							a3 = 1
						elseif a1:32 == a2:32 then
							a3 = 1
						else
							a3 = 0
						end

						if a3 ~= 0 then
							// NONE / twos -> big-endian signed PCM
							match t1
								when 8 then
									t0 = at.SampleFormat.U8
									a0 = 1
									mem64[stack + frame.is_s8] = a0
								when 16 then
									t0 = at.SampleFormat.I16_BE
								when 24 then
									t0 = at.SampleFormat.I24_BE
								when 32 then
									t0 = at.SampleFormat.I32_BE
								else
									res = at.Status.UNSUPPORTED
									goto .done
							end
							mem64[stack + frame.sfmt] = t0
							t0 = at.StreamFlags.LOSSLESS
							t0 |= at.StreamFlags.BIG_ENDIAN
							mem64[stack + frame.sflags] = t0
						else
							movi @t0, _FOURCC_SOWT
							if a1:32 == t0:32 then
								// sowt -> little-endian signed PCM
								match t1
									when 8 then
										t0 = at.SampleFormat.U8
										a0 = 1
										mem64[stack + frame.is_s8] = a0
									when 16 then
										t0 = at.SampleFormat.I16
									when 24 then
										t0 = at.SampleFormat.I24
									when 32 then
										t0 = at.SampleFormat.I32
									else
										res = at.Status.UNSUPPORTED
										goto .done
								end
								mem64[stack + frame.sfmt] = t0
								t0 = at.StreamFlags.LOSSLESS
								mem64[stack + frame.sflags] = t0
							else
								movi @t0, _FOURCC_FL32
								movi @a2, _FOURCC_FL32_UC
								if a1:32 == t0:32 then
									a3 = 1
								elseif a1:32 == a2:32 then
									a3 = 1
								else
									a3 = 0
								end

								if a3 ~= 0 then
									if t1 ~= 32 then
										res = at.Status.UNSUPPORTED
										goto .done
									end
									t0 = at.SampleFormat.F32_BE
									mem64[stack + frame.sfmt] = t0
									t0 = at.StreamFlags.BIG_ENDIAN
									mem64[stack + frame.sflags] = t0
								else
									movi @t0, _FOURCC_FL64
									movi @a2, _FOURCC_FL64_UC
									if a1:32 == t0:32 then
										a3 = 1
									elseif a1:32 == a2:32 then
										a3 = 1
									else
										a3 = 0
									end

									if a3 ~= 0 then
										if t1 ~= 64 then
											res = at.Status.UNSUPPORTED
											goto .done
										end
										t0 = at.SampleFormat.F64_BE
										mem64[stack + frame.sfmt] = t0
										t0 = at.StreamFlags.BIG_ENDIAN
										mem64[stack + frame.sflags] = t0
									else
										movi @t0, _FOURCC_ULAW
										movi @a2, _FOURCC_ULAW_UC
										if a1:32 == t0:32 then
											a3 = 1
										elseif a1:32 == a2:32 then
											a3 = 1
										else
											a3 = 0
										end

										if a3 ~= 0 then
											t0 = at.SampleFormat.MULAW
											mem64[stack + frame.sfmt] = t0
											t0 = 0
											mem64[stack + frame.sflags] = t0
										else
											movi @t0, _FOURCC_ALAW
											movi @a2, _FOURCC_ALAW_UC
											if a1:32 == t0:32 then
												a3 = 1
											elseif a1:32 == a2:32 then
												a3 = 1
											else
												a3 = 0
											end

											if a3 ~= 0 then
												t0 = at.SampleFormat.ALAW
												mem64[stack + frame.sfmt] = t0
												t0 = 0
												mem64[stack + frame.sflags] = t0
											else
												res = at.Status.UNSUPPORTED
												goto .done
											end
										end
									end
								end
							end
						end
					end

					// Skip remaining COMM bytes + odd pad byte
					t0 = mem64[stack + frame.is_aifc]
					if t0 == 0 then
						t1 = 18
					else
						t1 = 22
					end
					a1 = mem64[stack + frame.csize]
					a1 -= t1
					t0 = mem64[stack + frame.pad]
					a1 += t0
					if a1 >u 0 then
						a0 = src_s
						invoke astream.source_skip
						if res ~= at.Status.OK then
							goto .done
						end
					end

					t0 = mem64[stack + frame.csize]
					rel_s += t0
					t0 = mem64[stack + frame.pad]
					rel_s += t0
					t0 = 1
					mem64[stack + frame.has_comm] = t0

					// If SSND was already seen earlier, stop scanning now
					t0 = mem64[stack + frame.has_ssnd]
					if t0 ~= 0 then
						break
					end
				else
					// Check "SSND"
					movi @t0, _FOURCC_SSND
					if flags_s:32 == t0:32 then
						t1 = mem64[stack + frame.csize]
						if t1 <u 8 then
							res = at.Status.CORRUPT
							goto .done
						end

						// Read 8-byte SSND header (offset, blockSize)
						a0 = src_s
						addr_stack @a1, frame.hdr
						a2 = 8
						invoke astream.source_read_exact
						if res ~= at.Status.OK then
							goto .done
						end
						rel_s += 8

						addr_stack @a0, frame.hdr
						invoke _read_be32
						a1 := res // ssnd_offset

						t0 = mem64[stack + frame.csize]
						t0 -= 8
						if a1 >u t0 then
							res = at.Status.CORRUPT
							goto .done
						end
						t0 -= a1
						mem64[stack + frame.data_size] = t0

						// Skip ssnd_offset bytes
						if a1 >u 0 then
							rel_s += a1
							a0 = src_s
							invoke astream.source_skip
							if res ~= at.Status.OK then
								goto .done
							end
						end

						// Record data_off = base_off + rel_s
						t0 = mem64[stack + frame.base_off]
						t0 += rel_s
						mem64[stack + frame.data_off] = t0
						t0 = 1
						mem64[stack + frame.has_ssnd] = t0

						// If COMM was already parsed, stop right at start of SSND payload!
						t0 = mem64[stack + frame.has_comm]
						if t0 ~= 0 then
							break
						end

						// SSND appeared before COMM: must be seekable to come back later
						t0 = mem64[src_s + at.ByteSource.seek]
						if t0 == 0 then
							res = at.Status.UNSUPPORTED
							goto .done
						end
						t0 = 1
						mem64[stack + frame.ssnd_first] = t0

						// Skip SSND payload + pad to reach COMM
						a1 = mem64[stack + frame.data_size]
						t0 = mem64[stack + frame.pad]
						a1 += t0
						if a1 >u 0 then
							rel_s += a1
							a0 = src_s
							invoke astream.source_skip
							if res ~= at.Status.OK then
								goto .done
							end
						end
					else
						// Unknown / metadata chunk (FVER, MARK, INST, NAME, AUTH, ANNO, etc.): skip
						a1 = mem64[stack + frame.csize]
						t0 = mem64[stack + frame.pad]
						a1 += t0
						if a1 >u 0 then
							rel_s += a1
							a0 = src_s
							invoke astream.source_skip
							if res ~= at.Status.OK then
								goto .done
							end
						end
					end
				end
			end

			// Require both COMM and SSND
			t0 = mem64[stack + frame.has_comm]
			if t0 == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			t0 = mem64[stack + frame.has_ssnd]
			if t0 == 0 then
				res = at.Status.CORRUPT
				goto .done
			end

			// Initialize AudioFormat inside dec.info.format
			a0 = dec_s
			a0 += AiffDecoder.info
			a1 = mem64[stack + frame.srate]
			a2 = mem64[stack + frame.num_ch]
			a3 = mem64[stack + frame.sfmt]
			invoke pcm.format_init
			if res ~= at.Status.OK then
				goto .done
			end

			// Verify scratch buffer can hold at least one full frame
			t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.frame_bytes]
			t1 = mem64[stack + frame.sc_len]
			if t1 <u t0 then
				res = at.Status.BUFFER
				goto .done
			end

			// If SSND preceded COMM, seek back to data_off
			t1 = mem64[stack + frame.ssnd_first]
			if t1 ~= 0 then
				a0 = src_s
				a1 = mem64[stack + frame.data_off]
				a2 = at.SeekWhence.SET
				invoke astream.source_seek
				if res <s 0 then
					res = at.Status.SEEK
					goto .done
				end
			end

			// Clamp total_frames to available frames in SSND payload
			a0 = mem64[stack + frame.data_size]
			a1:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.frame_bytes]
			invoke _udiv64
			t0 = mem64[stack + frame.num_fr]
			if t0 == 0 then
				t0 = res
			elseif t0 >u res then
				t0 = res
			end

			// Populate StreamInfo fields
			a0 = at.CodecId.AIFF
			mem32[dec_s + AiffDecoder.info + at.StreamInfo.codec] = a0:32

			a1 = mem64[stack + frame.sflags]
			t1 = mem64[src_s + at.ByteSource.seek]
			if t1 ~= 0 then
				a1 |= at.StreamFlags.SEEKABLE
			end
			mem32[dec_s + AiffDecoder.info + at.StreamInfo.flags] = a1:32
			mem64[dec_s + AiffDecoder.info + at.StreamInfo.total_frames] = t0
			t1 = 0
			mem64[dec_s + AiffDecoder.info + at.StreamInfo.loop_start] = t1
			mem64[dec_s + AiffDecoder.info + at.StreamInfo.loop_end] = t1
			mem32[dec_s + AiffDecoder.info + at.StreamInfo.pre_skip] = t1:32

			// bitrate_bps = sample_rate * frame_bytes * 8 (saturated to u32)
			t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.sample_rate]
			t1:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.frame_bytes]
			t0 *= t1
			t0 <<= 3
			movi @a0, 0xFFFFFFFF
			if t0 >u a0 then
				t0 = a0
			end
			mem32[dec_s + AiffDecoder.info + at.StreamInfo.bitrate_bps] = t0:32

			// Populate AiffDecoder state
			mem64[dec_s + AiffDecoder.src] = src_s
			t0 = mem64[stack + frame.sc_buf]
			mem64[dec_s + AiffDecoder.scratch] = t0
			t0 = mem64[stack + frame.sc_len]
			mem64[dec_s + AiffDecoder.scratch_len] = t0
			t0 = mem64[stack + frame.data_off]
			mem64[dec_s + AiffDecoder.data_off] = t0
			t0 = mem64[stack + frame.data_size]
			mem64[dec_s + AiffDecoder.data_size] = t0
			t0 = 0
			mem64[dec_s + AiffDecoder.cur_frame] = t0
			t0 = mem64[stack + frame.is_s8]
			mem32[dec_s + AiffDecoder.is_s8] = t0:32
			t0 = 1
			mem32[dec_s + AiffDecoder.opened] = t0:32

			// Copy StreamInfo to out_info if requested
			a1 = mem64[stack + frame.out_info]
			if a1 ~= 0 then
				a0 = dec_s
				a0 += AiffDecoder.info
				t0 = 0
				while t0 <u at.StreamInfo.SIZE do
					t1 = mem64[a0 + t0]
					mem64[a1 + t0] = t1
					t0 += 8
				end
			end

			res = at.Status.OK
			.done:
		end
		ret
	end

// read_f32(arg0=dec, arg1=dst, arg2=max_frames) -> ret0=frames_read or negative Status
align 16
read_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let dec_s @ abi.s0, dst_s @ abi.s1, rem_s @ abi.s2, done_s @ abi.s3, maxc_s @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffDecoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end

		// Check remaining frames
		t0 = mem64[a0 + AiffDecoder.cur_frame]
		t1 = mem64[a0 + AiffDecoder.info + at.StreamInfo.total_frames]
		if t0 >=u t1 then
			res = 0
			ret
		end
		t1 -= t0
		if a2 >u t1 then
			a2 = t1
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chunk_bytes: u64, got_bytes: u64, fbytes: u64), align 16
			dec_s = a0
			dst_s = a1
			rem_s = a2
			done_s = 0

			// maxc_s = scratch_len / frame_bytes
			t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.frame_bytes]
			mem64[stack + frame.fbytes] = t0
			a0 = mem64[dec_s + AiffDecoder.scratch_len]
			a1 = t0
			invoke _udiv64
			maxc_s = res
			if maxc_s == 0 then
				res = at.Status.BUFFER
				goto .done
			end

			while rem_s >u 0 do
				t0 = rem_s
				if t0 >u maxc_s then
					t0 = maxc_s
				end
				t1 = mem64[stack + frame.fbytes]
				t0 *= t1
				mem64[stack + frame.chunk_bytes] = t0
				t1 = 0
				mem64[stack + frame.got_bytes] = t1

				// Read chunk_bytes from ByteSource (handling partial reads)
				t0 = mem64[stack + frame.got_bytes]
				t1 = mem64[stack + frame.chunk_bytes]
				while t0 <u t1 do
					a2 = t1
					a2 -= t0
					a0 = mem64[dec_s + AiffDecoder.src]
					a1 = mem64[dec_s + AiffDecoder.scratch]
					a1 += t0
					invoke astream.source_read
					if res <s 0 then
						t0 = mem64[stack + frame.got_bytes]
						if t0 == 0 then
							if done_s == 0 then
								goto .done
							end
						end
						break
					end
					if res == 0 then
						break
					end
					t0 = mem64[stack + frame.got_bytes]
					t0 += res
					mem64[stack + frame.got_bytes] = t0
					t1 = mem64[stack + frame.chunk_bytes]
				end

				a0 = mem64[stack + frame.got_bytes]
				a1 = mem64[stack + frame.fbytes]
				invoke _udiv64
				if res == 0 then
					break
				end

				// res = got_frames; compute got_samples = got_frames * channels
				t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.channels]
				t1 = res
				t1 *= t0

				// Save got_frames in chunk_bytes slot temporarily
				mem64[stack + frame.chunk_bytes] = res

				// If signed 8-bit AIFF, convert i8 -> u8 in-place before pcm.to_f32
				t0:32 = mem32[dec_s + AiffDecoder.is_s8]
				if t0:32 ~= 0 then
					a0 = mem64[dec_s + AiffDecoder.scratch]
					a1 = t1
					invoke _xor_s8_buf
					t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.channels]
					t1 = mem64[stack + frame.chunk_bytes]
					t1 *= t0
				end

				// Convert scratch -> dst_s as f32
				a0 = dst_s
				a1 = mem64[dec_s + AiffDecoder.scratch]
				a2 = t1
				a3:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.format]
				invoke pcm.to_f32
				if res ~= at.Status.OK then
					goto .done
				end

				// Advance cursors
				t0 = mem64[stack + frame.chunk_bytes] // got_frames
				t1:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.channels]
				a0 = t0
				a0 *= t1
				a0 <<= 2
				dst_s += a0

				a1 = mem64[dec_s + AiffDecoder.cur_frame]
				a1 += t0
				mem64[dec_s + AiffDecoder.cur_frame] = a1

				done_s += t0
				rem_s -= t0

				// Stop if we hit a short read / EOF
				t1 = mem64[stack + frame.fbytes]
				t0 *= t1
				a0 = mem64[stack + frame.got_bytes]
				if a0 <u t0 then
					break
				end
			end

			res = done_s
			.done:
		end
		ret
	end

// read_i16(arg0=dec, arg1=dst, arg2=max_frames) -> ret0=frames_read or negative Status
align 16
read_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let dec_s @ abi.s0, dst_s @ abi.s1, rem_s @ abi.s2, done_s @ abi.s3, maxc_s @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffDecoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end

		t0 = mem64[a0 + AiffDecoder.cur_frame]
		t1 = mem64[a0 + AiffDecoder.info + at.StreamInfo.total_frames]
		if t0 >=u t1 then
			res = 0
			ret
		end
		t1 -= t0
		if a2 >u t1 then
			a2 = t1
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(desc: u8[48], chunk_bytes: u64, got_bytes: u64, fbytes: u64), align 16
			dec_s = a0
			dst_s = a1
			rem_s = a2
			done_s = 0

			t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.frame_bytes]
			mem64[stack + frame.fbytes] = t0
			a0 = mem64[dec_s + AiffDecoder.scratch_len]
			a1 = t0
			invoke _udiv64
			maxc_s = res
			if maxc_s == 0 then
				res = at.Status.BUFFER
				goto .done
			end

			while rem_s >u 0 do
				t0 = rem_s
				if t0 >u maxc_s then
					t0 = maxc_s
				end
				t1 = mem64[stack + frame.fbytes]
				t0 *= t1
				mem64[stack + frame.chunk_bytes] = t0
				t1 = 0
				mem64[stack + frame.got_bytes] = t1

				t0 = mem64[stack + frame.got_bytes]
				t1 = mem64[stack + frame.chunk_bytes]
				while t0 <u t1 do
					a2 = t1
					a2 -= t0
					a0 = mem64[dec_s + AiffDecoder.src]
					a1 = mem64[dec_s + AiffDecoder.scratch]
					a1 += t0
					invoke astream.source_read
					if res <s 0 then
						t0 = mem64[stack + frame.got_bytes]
						if t0 == 0 then
							if done_s == 0 then
								goto .done
							end
						end
						break
					end
					if res == 0 then
						break
					end
					t0 = mem64[stack + frame.got_bytes]
					t0 += res
					mem64[stack + frame.got_bytes] = t0
					t1 = mem64[stack + frame.chunk_bytes]
				end

				a0 = mem64[stack + frame.got_bytes]
				a1 = mem64[stack + frame.fbytes]
				invoke _udiv64
				if res == 0 then
					break
				end

				mem64[stack + frame.chunk_bytes] = res // got_frames
				t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.channels]
				t1 = res
				t1 *= t0

				// If signed 8-bit AIFF, convert i8 -> u8 in-place before pcm.convert
				t0:32 = mem32[dec_s + AiffDecoder.is_s8]
				if t0:32 ~= 0 then
					a0 = mem64[dec_s + AiffDecoder.scratch]
					a1 = t1
					invoke _xor_s8_buf
					t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.channels]
					t1 = mem64[stack + frame.chunk_bytes]
					t1 *= t0
				end

				// Populate ConvertDesc on stack: scratch -> dst_s (I16)
				addr_stack @a0, frame.desc
				a1 = mem64[dec_s + AiffDecoder.scratch]
				mem64[a0 + at.ConvertDesc.src] = a1
				mem64[a0 + at.ConvertDesc.dst] = dst_s
				mem64[a0 + at.ConvertDesc.samples] = t1
				t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.format]
				mem32[a0 + at.ConvertDesc.src_fmt] = t0:32
				t0:32 = at.SampleFormat.I16
				mem32[a0 + at.ConvertDesc.dst_fmt] = t0:32
				t0 = 0
				mem32[a0 + at.ConvertDesc.dither] = t0:32
				mem32[a0 + at.ConvertDesc._pad] = t0:32
				mem64[a0 + at.ConvertDesc.rng_state] = t0
				invoke pcm.convert
				if res ~= at.Status.OK then
					goto .done
				end

				t0 = mem64[stack + frame.chunk_bytes] // got_frames
				t1:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.channels]
				a0 = t0
				a0 *= t1
				a0 <<= 1
				dst_s += a0

				a1 = mem64[dec_s + AiffDecoder.cur_frame]
				a1 += t0
				mem64[dec_s + AiffDecoder.cur_frame] = a1

				done_s += t0
				rem_s -= t0

				t1 = mem64[stack + frame.fbytes]
				t0 *= t1
				a0 = mem64[stack + frame.got_bytes]
				if a0 <u t0 then
					break
				end
			end

			res = done_s
			.done:
		end
		ret
	end

// seek(arg0=dec, arg1=frame_idx) -> ret0=Status
align 16
seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let dec_s @ abi.s0, fr_s @ abi.s1

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffDecoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0 = mem64[a0 + AiffDecoder.info + at.StreamInfo.total_frames]
		if a1 >u t0 then
			res = at.Status.SEEK
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			dec_s = a0
			fr_s = a1

			t0:32 = mem32[dec_s + AiffDecoder.info + at.AudioFormat.frame_bytes]
			a1 = fr_s
			a1 *= t0
			t1 = mem64[dec_s + AiffDecoder.data_off]
			a1 += t1

			a0 = mem64[dec_s + AiffDecoder.src]
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if res <s 0 then
				goto .done
			end

			mem64[dec_s + AiffDecoder.cur_frame] = fr_s
			res = at.Status.OK
			.done:
		end
		ret
	end

// reset(arg0=dec) -> ret0=Status
align 16
reset:
	do
		let a1 @ abi.arg1
		a1 = 0
		tail_invoke seek
	end

// fill_decoder_ops(arg0=out_ops)
align 16
fill_decoder_ops:
	do
		let out @ abi.arg0, tmp @ abi.t0

		if out == 0 then
			ret
		end

		tmp:32 = at.CodecId.AIFF
		mem32[out + at.DecoderOps.codec_id] = tmp:32
		tmp:32 = 0
		mem32[out + at.DecoderOps._pad] = tmp:32

		addr.near @tmp, probe
		mem64[out + at.DecoderOps.probe] = tmp
		addr.near @tmp, query_scratch
		mem64[out + at.DecoderOps.query_scratch] = tmp
		addr.near @tmp, open
		mem64[out + at.DecoderOps.open] = tmp
		addr.near @tmp, read_f32
		mem64[out + at.DecoderOps.read_f32] = tmp
		addr.near @tmp, read_i16
		mem64[out + at.DecoderOps.read_i16] = tmp
		addr.near @tmp, seek
		mem64[out + at.DecoderOps.seek] = tmp
		addr.near @tmp, reset
		mem64[out + at.DecoderOps.reset] = tmp
		ret
	end

// ============================================================================
// Public Encoder Routines
// ============================================================================

// enc_query_scratch(arg0=cfg) -> ret0=4096
align 16
enc_query_scratch:
	do
		let res @ abi.ret0
		res = _SCRATCH_DEFAULT
		ret
	end

// enc_open(arg0=enc, arg1=sink, arg2=cfg, arg3=scratch) -> ret0=Status
align 16
enc_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let enc_s @ abi.s0, sink_s @ abi.s1, cfg_s @ abi.s2, sc_s @ abi.s3, wire_s @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a3 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[80], is_aifc: u64, sbits: u64, fourcc: u64, srate: u64, num_ch: u64, hdr_off: u64), align 16
			enc_s = a0
			sink_s = a1
			cfg_s = a2
			sc_s = a3

			// Mark encoder closed
			t0 = 0
			mem32[enc_s + AiffEncoder.opened] = t0:32
			mem32[enc_s + AiffEncoder.finished] = t0:32

			// Validate scratch slice
			t0 = mem64[sc_s + at.ScratchSlice.buf]
			t1 = mem64[sc_s + at.ScratchSlice.len]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			if t1 == 0 then
				res = at.Status.BUFFER
				goto .done
			end

			// Validate sample_rate & channels (AIFF numChannels is u16)
			t0:32 = mem32[cfg_s + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			mem64[stack + frame.srate] = t0

			t1:32 = mem32[cfg_s + at.EncoderConfig.format + at.AudioFormat.channels]
			if t1 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			movi @t0, 65535
			if t1 >u t0 then
				res = at.Status.UNSUPPORTED
				goto .done
			end
			mem64[stack + frame.num_ch] = t1

			// Map requested SampleFormat to AIFF or AIFF-C wire format
			t0:32 = mem32[cfg_s + at.EncoderConfig.format + at.AudioFormat.format]
			match t0
				when at.SampleFormat.U8 then
					wire_s = at.SampleFormat.U8
					t0 = 0
					t1 = 8
					a0 = 0
				when at.SampleFormat.I16_BE then
					wire_s = at.SampleFormat.I16_BE
					t0 = 0
					t1 = 16
					a0 = 0
				when at.SampleFormat.I24_BE then
					wire_s = at.SampleFormat.I24_BE
					t0 = 0
					t1 = 24
					a0 = 0
				when at.SampleFormat.I32_BE then
					wire_s = at.SampleFormat.I32_BE
					t0 = 0
					t1 = 32
					a0 = 0
				when at.SampleFormat.I16 then
					wire_s = at.SampleFormat.I16
					t0 = 1
					t1 = 16
					movi @a0, _FOURCC_SOWT
				when at.SampleFormat.I24 then
					wire_s = at.SampleFormat.I24
					t0 = 1
					t1 = 24
					movi @a0, _FOURCC_SOWT
				when at.SampleFormat.I32 then
					wire_s = at.SampleFormat.I32
					t0 = 1
					t1 = 32
					movi @a0, _FOURCC_SOWT
				when at.SampleFormat.F32, at.SampleFormat.F32_BE then
					wire_s = at.SampleFormat.F32_BE
					t0 = 1
					t1 = 32
					movi @a0, _FOURCC_FL32
				when at.SampleFormat.F64, at.SampleFormat.F64_BE then
					wire_s = at.SampleFormat.F64_BE
					t0 = 1
					t1 = 64
					movi @a0, _FOURCC_FL64
				when at.SampleFormat.MULAW then
					wire_s = at.SampleFormat.MULAW
					t0 = 1
					t1 = 16
					movi @a0, _FOURCC_ULAW
				when at.SampleFormat.ALAW then
					wire_s = at.SampleFormat.ALAW
					t0 = 1
					t1 = 16
					movi @a0, _FOURCC_ALAW
				else
					res = at.Status.UNSUPPORTED
					goto .done
			end
			mem64[stack + frame.is_aifc] = t0
			mem64[stack + frame.sbits] = t1
			mem64[stack + frame.fourcc] = a0

			// Copy EncoderConfig to enc.cfg and normalize enc.cfg.format via pcm.format_init
			a0 = enc_s
			a0 += AiffEncoder.cfg
			t0 = 0
			while t0 <u at.EncoderConfig.SIZE do
				t1 = mem64[cfg_s + t0]
				mem64[a0 + t0] = t1
				t0 += 8
			end
			a0 = enc_s
			a0 += AiffEncoder.cfg
			a1 = mem64[stack + frame.srate]
			a2 = mem64[stack + frame.num_ch]
			a3 = wire_s
			invoke pcm.format_init
			if res ~= at.Status.OK then
				goto .done
			end
			t0:32 = at.CodecId.AIFF
			mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.codec] = t0:32

			// Verify scratch can hold at least one frame
			t0:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			t1 = mem64[sc_s + at.ScratchSlice.len]
			if t1 <u t0 then
				res = at.Status.BUFFER
				goto .done
			end

			// Record header offset in sink (0 if tell is absent)
			t0 = 0
			mem64[stack + frame.hdr_off] = t0
			t0 = mem64[sink_s + at.ByteSink.tell]
			if t0 ~= 0 then
				a0 = sink_s
				invoke astream.sink_tell
				if res >=s 0 then
					mem64[stack + frame.hdr_off] = res
				end
			end

			// Build FORM/AIFF (54 bytes) or FORM/AIFC (72 bytes) header on stack
			t0 = mem64[stack + frame.is_aifc]
			if t0 == 0 then
				// ---- Standard 54-byte AIFF Header ----
				addr_stack @a0, frame.hdr
				movi @a1, _FOURCC_FORM
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 4
				a1 = 46
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 8
				movi @a1, _FOURCC_AIFF
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 12
				movi @a1, _FOURCC_COMM
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 16
				a1 = 18
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 20
				a1 = mem64[stack + frame.num_ch]
				invoke _write_be16

				addr_stack @a0, frame.hdr
				a0 += 22
				a1 = 0
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 26
				a1 = mem64[stack + frame.sbits]
				invoke _write_be16

				addr_stack @a0, frame.hdr
				a0 += 28
				a1 = mem64[stack + frame.srate]
				invoke _write_ext80_u32

				addr_stack @a0, frame.hdr
				a0 += 38
				movi @a1, _FOURCC_SSND
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 42
				a1 = 8
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 46
				a1 = 0
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 50
				a1 = 0
				invoke _write_be32

				a0 = sink_s
				addr_stack @a1, frame.hdr
				a2 = 54
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end
			else
				// ---- 72-byte AIFF-C Header (FORM + FVER + COMM + SSND) ----
				addr_stack @a0, frame.hdr
				movi @a1, _FOURCC_FORM
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 4
				a1 = 64
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 8
				movi @a1, _FOURCC_AIFC
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 12
				movi @a1, _FOURCC_FVER
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 16
				a1 = 4
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 20
				movi @a1, _AIFC_VERSION_1
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 24
				movi @a1, _FOURCC_COMM
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 28
				a1 = 24
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 32
				a1 = mem64[stack + frame.num_ch]
				invoke _write_be16

				addr_stack @a0, frame.hdr
				a0 += 34
				a1 = 0
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 38
				a1 = mem64[stack + frame.sbits]
				invoke _write_be16

				addr_stack @a0, frame.hdr
				a0 += 40
				a1 = mem64[stack + frame.srate]
				invoke _write_ext80_u32

				addr_stack @a0, frame.hdr
				a0 += 50
				a1 = mem64[stack + frame.fourcc]
				invoke _write_be32

				// Empty Pascal string (len=0 + pad=0) at +54..+55
				addr_stack @a0, frame.hdr
				a0 += 54
				a1 = 0
				invoke _write_be16

				addr_stack @a0, frame.hdr
				a0 += 56
				movi @a1, _FOURCC_SSND
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 60
				a1 = 8
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 64
				a1 = 0
				invoke _write_be32

				addr_stack @a0, frame.hdr
				a0 += 68
				a1 = 0
				invoke _write_be32

				a0 = sink_s
				addr_stack @a1, frame.hdr
				a2 = 72
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end
			end

			// Populate AiffEncoder state
			mem64[enc_s + AiffEncoder.sink] = sink_s
			t0 = mem64[sc_s + at.ScratchSlice.buf]
			mem64[enc_s + AiffEncoder.scratch] = t0
			t0 = mem64[sc_s + at.ScratchSlice.len]
			mem64[enc_s + AiffEncoder.scratch_len] = t0
			t0 = mem64[stack + frame.hdr_off]
			mem64[enc_s + AiffEncoder.header_off] = t0
			t0 = 0
			mem64[enc_s + AiffEncoder.frames_written] = t0
			mem64[enc_s + AiffEncoder.data_bytes] = t0
			t0 = mem64[stack + frame.is_aifc]
			mem32[enc_s + AiffEncoder.is_aifc] = t0:32
			t0 = 1
			mem32[enc_s + AiffEncoder.opened] = t0:32
			t0 = 0
			mem32[enc_s + AiffEncoder.finished] = t0:32
			mem32[enc_s + AiffEncoder._pad] = t0:32

			res = at.Status.OK
			.done:
		end
		ret
	end

// enc_write_f32(arg0=enc, arg1=src, arg2=frames) -> ret0=frames_written or negative Status
align 16
enc_write_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let enc_s @ abi.s0, src_s @ abi.s1, rem_s @ abi.s2, done_s @ abi.s3, maxc_s @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffEncoder.finished]
		if t0:32 ~= 0 then
			res = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chunk_fr: u64, chunk_bytes: u64, fbytes: u64), align 16
			enc_s = a0
			src_s = a1
			rem_s = a2
			done_s = 0

			t0:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			mem64[stack + frame.fbytes] = t0
			a0 = mem64[enc_s + AiffEncoder.scratch_len]
			a1 = t0
			invoke _udiv64
			maxc_s = res
			if maxc_s == 0 then
				res = at.Status.BUFFER
				goto .done
			end

			while rem_s >u 0 do
				t0 = rem_s
				if t0 >u maxc_s then
					t0 = maxc_s
				end
				mem64[stack + frame.chunk_fr] = t0

				t1 = mem64[stack + frame.fbytes]
				a0 = t0
				a0 *= t1
				mem64[stack + frame.chunk_bytes] = a0

				// samples = chunk_fr * channels
				t1:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				a2 = t0
				a2 *= t1

				a0 = mem64[enc_s + AiffEncoder.scratch]
				a1 = src_s
				a3:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.format]
				invoke pcm.from_f32
				if res ~= at.Status.OK then
					goto .done
				end

				// If wire format is U8, convert u8 -> signed i8 for AIFF
				t0:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.format]
				if t0:32 == at.SampleFormat.U8 then
					a0 = mem64[enc_s + AiffEncoder.scratch]
					a1 = mem64[stack + frame.chunk_fr]
					t1:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
					a1 *= t1
					invoke _xor_s8_buf
				end

				a0 = mem64[enc_s + AiffEncoder.sink]
				a1 = mem64[enc_s + AiffEncoder.scratch]
				a2 = mem64[stack + frame.chunk_bytes]
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end

				t0 = mem64[stack + frame.chunk_fr]
				t1:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				a0 = t0
				a0 *= t1
				a0 <<= 2
				src_s += a0

				a1 = mem64[enc_s + AiffEncoder.frames_written]
				a1 += t0
				mem64[enc_s + AiffEncoder.frames_written] = a1

				a1 = mem64[enc_s + AiffEncoder.data_bytes]
				a2 = mem64[stack + frame.chunk_bytes]
				a1 += a2
				mem64[enc_s + AiffEncoder.data_bytes] = a1

				done_s += t0
				rem_s -= t0
			end

			res = done_s
			.done:
		end
		ret
	end

// enc_write_i16(arg0=enc, arg1=src, arg2=frames) -> ret0=frames_written or negative Status
align 16
enc_write_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let enc_s @ abi.s0, src_s @ abi.s1, rem_s @ abi.s2, done_s @ abi.s3, maxc_s @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffEncoder.finished]
		if t0:32 ~= 0 then
			res = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(desc: u8[48], chunk_fr: u64, chunk_bytes: u64, fbytes: u64), align 16
			enc_s = a0
			src_s = a1
			rem_s = a2
			done_s = 0

			t0:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			mem64[stack + frame.fbytes] = t0
			a0 = mem64[enc_s + AiffEncoder.scratch_len]
			a1 = t0
			invoke _udiv64
			maxc_s = res
			if maxc_s == 0 then
				res = at.Status.BUFFER
				goto .done
			end

			while rem_s >u 0 do
				t0 = rem_s
				if t0 >u maxc_s then
					t0 = maxc_s
				end
				mem64[stack + frame.chunk_fr] = t0

				t1 = mem64[stack + frame.fbytes]
				a0 = t0
				a0 *= t1
				mem64[stack + frame.chunk_bytes] = a0

				// samples = chunk_fr * channels
				t1:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				a2 = t0
				a2 *= t1

				// ConvertDesc: src_s (I16) -> scratch (wire format)
				addr_stack @a0, frame.desc
				mem64[a0 + at.ConvertDesc.src] = src_s
				a1 = mem64[enc_s + AiffEncoder.scratch]
				mem64[a0 + at.ConvertDesc.dst] = a1
				mem64[a0 + at.ConvertDesc.samples] = a2
				t0:32 = at.SampleFormat.I16
				mem32[a0 + at.ConvertDesc.src_fmt] = t0:32
				t0:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.format]
				mem32[a0 + at.ConvertDesc.dst_fmt] = t0:32
				t0 = 0
				mem32[a0 + at.ConvertDesc.dither] = t0:32
				mem32[a0 + at.ConvertDesc._pad] = t0:32
				mem64[a0 + at.ConvertDesc.rng_state] = t0
				invoke pcm.convert
				if res ~= at.Status.OK then
					goto .done
				end

				// If wire format is U8, convert u8 -> signed i8 for AIFF
				t0:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.format]
				if t0:32 == at.SampleFormat.U8 then
					a0 = mem64[enc_s + AiffEncoder.scratch]
					a1 = mem64[stack + frame.chunk_fr]
					t1:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
					a1 *= t1
					invoke _xor_s8_buf
				end

				a0 = mem64[enc_s + AiffEncoder.sink]
				a1 = mem64[enc_s + AiffEncoder.scratch]
				a2 = mem64[stack + frame.chunk_bytes]
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end

				t0 = mem64[stack + frame.chunk_fr]
				t1:32 = mem32[enc_s + AiffEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				a0 = t0
				a0 *= t1
				a0 <<= 1
				src_s += a0

				a1 = mem64[enc_s + AiffEncoder.frames_written]
				a1 += t0
				mem64[enc_s + AiffEncoder.frames_written] = a1

				a1 = mem64[enc_s + AiffEncoder.data_bytes]
				a2 = mem64[stack + frame.chunk_bytes]
				a1 += a2
				mem64[enc_s + AiffEncoder.data_bytes] = a1

				done_s += t0
				rem_s -= t0
			end

			res = done_s
			.done:
		end
		ret
	end

// enc_finish(arg0=enc) -> ret0=Status
align 16
enc_finish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let enc_s @ abi.s0, sink_s @ abi.s1, pad_s @ abi.s2, fsz_s @ abi.s3, ssz_s @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AiffEncoder.finished]
		if t0:32 ~= 0 then
			res = at.Status.OK
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[8]), align 16
			enc_s = a0
			sink_s = mem64[enc_s + AiffEncoder.sink]

			// Write 1 zero pad byte if data_bytes is odd (IFF word-alignment rule)
			t0 = mem64[enc_s + AiffEncoder.data_bytes]
			pad_s = t0
			pad_s &= 1
			if pad_s ~= 0 then
				addr_stack @a1, frame.buf
				t1 = 0
				mem8[a1] = t1
				a0 = sink_s
				a2 = 1
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end
			end

			// Compute patched chunk sizes & verify 32-bit IFF bounds
			t0:32 = mem32[enc_s + AiffEncoder.is_aifc]
			if t0:32 == 0 then
				fsz_s = 46
			else
				fsz_s = 64
			end
			t1 = mem64[enc_s + AiffEncoder.data_bytes]
			fsz_s += t1
			fsz_s += pad_s

			ssz_s = t1
			ssz_s += 8

			movi @t0, 0xFFFFFFFF
			if fsz_s >u t0 then
				res = at.Status.OVERFLOW
				goto .done
			end
			t1 = mem64[enc_s + AiffEncoder.frames_written]
			if t1 >u t0 then
				res = at.Status.OVERFLOW
				goto .done
			end

			// Patch FORM size, COMM.numSampleFrames, and SSND size if sink is seekable
			t0 = mem64[sink_s + at.ByteSink.seek]
			if t0 ~= 0 then
				// 1. Patch FORM size at header_off + 4
				a0 = sink_s
				a1 = mem64[enc_s + AiffEncoder.header_off]
				a1 += 4
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if res <s 0 then
					res = at.Status.SEEK
					goto .done
				end
				addr_stack @a0, frame.buf
				a1 = fsz_s
				invoke _write_be32
				a0 = sink_s
				addr_stack @a1, frame.buf
				a2 = 4
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end

				// 2. Patch COMM.numSampleFrames at header_off + (22 for AIFF, 34 for AIFC)
				a0 = sink_s
				a1 = mem64[enc_s + AiffEncoder.header_off]
				t0:32 = mem32[enc_s + AiffEncoder.is_aifc]
				if t0:32 == 0 then
					a1 += 22
				else
					a1 += 34
				end
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if res <s 0 then
					res = at.Status.SEEK
					goto .done
				end
				addr_stack @a0, frame.buf
				a1 = mem64[enc_s + AiffEncoder.frames_written]
				invoke _write_be32
				a0 = sink_s
				addr_stack @a1, frame.buf
				a2 = 4
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end

				// 3. Patch SSND size at header_off + (42 for AIFF, 60 for AIFC)
				a0 = sink_s
				a1 = mem64[enc_s + AiffEncoder.header_off]
				t0:32 = mem32[enc_s + AiffEncoder.is_aifc]
				if t0:32 == 0 then
					a1 += 42
				else
					a1 += 60
				end
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if res <s 0 then
					res = at.Status.SEEK
					goto .done
				end
				addr_stack @a0, frame.buf
				a1 = ssz_s
				invoke _write_be32
				a0 = sink_s
				addr_stack @a1, frame.buf
				a2 = 4
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					goto .done
				end

				// 4. Seek back to end of FORM container (header_off + 8 + form_size)
				a0 = sink_s
				a1 = mem64[enc_s + AiffEncoder.header_off]
				a1 += 8
				a1 += fsz_s
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if res <s 0 then
					res = at.Status.SEEK
					goto .done
				end
			end

			t0:32 = 1
			mem32[enc_s + AiffEncoder.finished] = t0:32
			res = at.Status.OK
			.done:
		end
		ret
	end

// fill_encoder_ops(arg0=out_ops)
align 16
fill_encoder_ops:
	do
		let out @ abi.arg0, tmp @ abi.t0

		if out == 0 then
			ret
		end

		tmp:32 = at.CodecId.AIFF
		mem32[out + at.EncoderOps.codec_id] = tmp:32
		tmp:32 = 0
		mem32[out + at.EncoderOps._pad] = tmp:32

		addr.near @tmp, enc_query_scratch
		mem64[out + at.EncoderOps.query_scratch] = tmp
		addr.near @tmp, enc_open
		mem64[out + at.EncoderOps.open] = tmp
		addr.near @tmp, enc_write_f32
		mem64[out + at.EncoderOps.write_f32] = tmp
		addr.near @tmp, enc_write_i16
		mem64[out + at.EncoderOps.write_i16] = tmp
		addr.near @tmp, enc_finish
		mem64[out + at.EncoderOps.finish] = tmp
		ret
	end

end
