// std/audio/qoa.asm — Layer 1: Freestanding QOA v1.0 (Quite OK Audio) Decoder & Encoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (L0), std/audio/stream.asm (L1), std/audio/pcm.asm (L1).
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import.
// Pin-safe: never touches abi.s5, r15, x28, or x18. All routines take <= 4 GP arguments.
// Regions: rodata (align=16), text (align=16)

module_version 1, 0, 0

import "types.asm" as at
import "stream.asm" as astream
import "pcm.asm" as pcm

// ============================================================================
// Constants (QOA v1.0 Specification)
// ============================================================================

_QOA_MAGIC            = 0x716F6166
_QOA_SLICE_LEN        = 20
_QOA_SLICES_PER_FRAME = 256
_QOA_FRAME_LEN        = 5120
_QOA_LMS_LEN          = 4
_QOA_MIN_FILESIZE     = 16
_QOA_DEC_PER_CH       = 12320
_QOA_ENC_PER_CH       = 12336
_QOA_SCRATCH_PAD      = 64

// ============================================================================
// Caller-Owned Structs (C layout + static assertions)
// ============================================================================

struct QoaDecoder, layout=c
	src:             ptr
	scratch:         ptr
	scratch_len:     usize
	info:            at.StreamInfo
	first_frame_off: u64
	cur_frame:       u64
	frame_pos:       u32
	frame_len:       u32
	first_fsize:     u32
	first_fsamples:  u32
	opened:          u32
	_pad:            u32
end

assert QoaDecoder.SIZE == 128
assert QoaDecoder.ALIGN == 8
assert QoaDecoder.src == 0
assert QoaDecoder.scratch == 8
assert QoaDecoder.scratch_len == 16
assert QoaDecoder.info == 24
assert QoaDecoder.first_frame_off == 88
assert QoaDecoder.cur_frame == 96
assert QoaDecoder.frame_pos == 104
assert QoaDecoder.frame_len == 108
assert QoaDecoder.first_fsize == 112
assert QoaDecoder.first_fsamples == 116
assert QoaDecoder.opened == 120
assert QoaDecoder._pad == 124

struct QoaEncoder, layout=c
	sink:         ptr
	scratch:      ptr
	scratch_len:  usize
	cfg:          at.EncoderConfig
	header_off:   u64
	total_frames: u64
	buf_frames:   u32
	opened:       u32
	finished:     u32
	_pad:         u32
end

assert QoaEncoder.SIZE == 96
assert QoaEncoder.ALIGN == 8
assert QoaEncoder.sink == 0
assert QoaEncoder.scratch == 8
assert QoaEncoder.scratch_len == 16
assert QoaEncoder.cfg == 24
assert QoaEncoder.header_off == 64
assert QoaEncoder.total_frames == 72
assert QoaEncoder.buf_frames == 80
assert QoaEncoder.opened == 84
assert QoaEncoder.finished == 88
assert QoaEncoder._pad == 92

// ============================================================================
// Internal Helper Contracts (all <= 4 GP args)
// ============================================================================

contract _read_be32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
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

contract _read_be64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _write_be64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _copy_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _decode_frame_body
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _decode_next_frame
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _enc_slice
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _enc_flush_frame
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// ============================================================================
// Public Routine Contracts (all <= 4 GP args, pin-safe, Hydro FFI annotated)
// ============================================================================

// hydro: function probe(head: *const u8, len: usize): u32
contract probe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function query_scratch(info: *const at.StreamInfo): usize
contract query_scratch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function open(dec: *QoaDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_i16(dec: *QoaDecoder, dst: *i16, max_frames: u32): isize
contract read_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function read_f32(dec: *QoaDecoder, dst: *f32, max_frames: u32): isize
contract read_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function seek(dec: *QoaDecoder, frame_idx: u64): i32
contract seek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function reset(dec: *QoaDecoder): i32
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
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function enc_open(enc: *QoaEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice): i32
contract enc_open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_i16(enc: *QoaEncoder, src: *const i16, frames: u32): isize
contract enc_write_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_f32(enc: *QoaEncoder, src: *const f32, frames: u32): isize
contract enc_write_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_finish(enc: *QoaEncoder): i32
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
// Region: rodata (QOA v1.0 Lookup Tables)
// ============================================================================

region rodata, align=16

// qoa_dequant_tab[16][8]: 128 x i16 (256 bytes)
_qoa_dequant_tab:
	word 1, -1, 3, -3, 5, -5, 7, -7
	word 5, -5, 18, -18, 32, -32, 49, -49
	word 16, -16, 53, -53, 95, -95, 147, -147
	word 34, -34, 113, -113, 203, -203, 315, -315
	word 63, -63, 210, -210, 378, -378, 588, -588
	word 104, -104, 345, -345, 621, -621, 966, -966
	word 158, -158, 528, -528, 950, -950, 1477, -1477
	word 228, -228, 760, -760, 1368, -1368, 2128, -2128
	word 316, -316, 1053, -1053, 1895, -1895, 2947, -2947
	word 422, -422, 1405, -1405, 2529, -2529, 3934, -3934
	word 548, -548, 1828, -1828, 3290, -3290, 5117, -5117
	word 696, -696, 2320, -2320, 4176, -4176, 6496, -6496
	word 868, -868, 2893, -2893, 5207, -5207, 8099, -8099
	word 1064, -1064, 3548, -3548, 6386, -6386, 9933, -9933
	word 1286, -1286, 4288, -4288, 7718, -7718, 12005, -12005
	word 1536, -1536, 5120, -5120, 9216, -9216, 14336, -14336

	// qoa_reciprocal_tab[16]: 16 x u32 (64 bytes)
_qoa_reciprocal_tab:
	dword 65536, 9363, 3121, 1457, 781, 475, 311, 216
	dword 156, 117, 90, 71, 57, 47, 39, 32

	// qoa_quant_tab[17]: 17 x u8 (padded to 32 bytes)
_qoa_quant_tab:
	byte 7, 7, 7, 5, 5, 3, 3, 1, 0, 0, 2, 2, 4, 4, 6, 6
	byte 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

end

// ============================================================================
// Region: text (Layer 1 Freestanding Implementation)
// ============================================================================

region text, align=16

// ---- Internal Byte-Order, Division & Copy Helpers ----

// _read_be32(p: *const u8) -> u32
align 16
_read_be32:
	do
		let p @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0 = mem8[p]
		t0 <<= 24
		t1 = mem8[p + 1]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[p + 2]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[p + 3]
		t0 |= t1
		res = t0
		ret
	end

// _write_be32(p: *u8, val: u32)
align 16
_write_be32:
	do
		let p @ abi.arg0, val @ abi.arg1, t0 @ abi.t0
		t0 = val
		t0 >>= 24
		mem8[p] = t0
		t0 = val
		t0 >>= 16
		mem8[p + 1] = t0
		t0 = val
		t0 >>= 8
		mem8[p + 2] = t0
		mem8[p + 3] = val
		ret
	end

// _read_be64(p: *const u8) -> u64
align 16
_read_be64:
	do
		let p @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0 = mem8[p]
		t0 <<= 56
		t1 = mem8[p + 1]
		t1 <<= 48
		t0 |= t1
		t1 = mem8[p + 2]
		t1 <<= 40
		t0 |= t1
		t1 = mem8[p + 3]
		t1 <<= 32
		t0 |= t1
		t1 = mem8[p + 4]
		t1 <<= 24
		t0 |= t1
		t1 = mem8[p + 5]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[p + 6]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[p + 7]
		t0 |= t1
		res = t0
		ret
	end

// _write_be64(p: *u8, val: u64)
align 16
_write_be64:
	do
		let p @ abi.arg0, val @ abi.arg1, t0 @ abi.t0
		t0 = val
		t0 >>= 56
		mem8[p] = t0
		t0 = val
		t0 >>= 48
		mem8[p + 1] = t0
		t0 = val
		t0 >>= 40
		mem8[p + 2] = t0
		t0 = val
		t0 >>= 32
		mem8[p + 3] = t0
		t0 = val
		t0 >>= 24
		mem8[p + 4] = t0
		t0 = val
		t0 >>= 16
		mem8[p + 5] = t0
		t0 = val
		t0 >>= 8
		mem8[p + 6] = t0
		mem8[p + 7] = val
		ret
	end

// _udiv64(num: u64, den: u64) -> quotient: u64
align 16
_udiv64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let t0 @ abi.t0, res @ abi.ret0
		if den == 0 then
			res = 0
			ret
		end
		if_arch aarch64
			udiv @res, @num, @den
		elseif_arch x86_64
			mov @t0, @den
			mov rax, @num
			xor rdx, rdx
			div @t0
		end
		ret
	end

// _copy_bytes(dst: *u8, src: *const u8, len: usize)
align 16
_copy_bytes:
	do
		let dst @ abi.arg0, src @ abi.arg1, rem @ abi.arg2
		let idx @ abi.t0, val @ abi.t1
		if rem == 0 then
			ret
		end
		idx = 0
		while rem >=u 8 do
			val = mem64[src + idx]
			mem64[dst + idx] = val
			idx += 8
			rem -= 8
		end
		while rem >u 0 do
			val = mem8[src + idx]
			mem8[dst + idx] = val
			idx += 1
			rem -= 1
		end
		ret
	end

// ============================================================================
// Internal Decoder Frame Helpers
// ============================================================================

// _decode_frame_body(dec: *QoaDecoder, fsamples: u32, fsize: u32) -> i32
// Reads channels*16 LMS bytes + slice bytes from dec.src and decodes interleaved i16 into scratch.
align 16
_decode_frame_body:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dec @ abi.s0, sv_nch @ abi.s1, sv_fsamp @ abi.s2, sv_slice @ abi.s3, sv_dst @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wire_lms: u8[16], lms_base: u64, pcm_base: u64, raw_base: u64, deq_base: u64, raw_p: u64, sidx: u64, slen: u64, chan: u64, fsize_v: u64, stride: u64, lms_c: u64, deq_row: u64, si_rem: u64), align 16
			sv_dec = a0
			sv_fsamp:32 = a1:32
			t0:32 = a2:32
			mem64[stack + frame.fsize_v] = t0

			sv_nch:32 = mem32[sv_dec + QoaDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			t0 = mem64[sv_dec + QoaDecoder.scratch]
			mem64[stack + frame.lms_base] = t0

			// pcm_base = lms_base + nch * 32
			t1 = sv_nch
			t1 <<= 5
			t0 += t1
			mem64[stack + frame.pcm_base] = t0

			// raw_base = pcm_base + nch * 10240
			t1 = 10240
			t1 *= sv_nch
			t0 += t1
			mem64[stack + frame.raw_base] = t0

			addr.near @t0, _qoa_dequant_tab
			mem64[stack + frame.deq_base] = t0

			t0 = sv_nch
			t0 <<= 1
			mem64[stack + frame.stride] = t0

			// Step 1: Read and unpack channels * 16 bytes of LMS state
			t0 = 0
			mem64[stack + frame.chan] = t0
			while t0 <u sv_nch do
				a0 = mem64[sv_dec + QoaDecoder.src]
				addr_stack @a1, frame.wire_lms
				a2 = 16
				invoke astream.source_read_exact
				if res <s 0 then
					t0 = at.Status.EOF
					if res == t0 then
						res = at.Status.CORRUPT
					end
					goto .done
				end

				// Unpack 4 x BE i16 history + 4 x BE i16 weights -> 8 x i32 in lms[chan]
				t0 = mem64[stack + frame.chan]
				t0 <<= 5
				sv_dst = mem64[stack + frame.lms_base]
				sv_dst += t0
				addr_stack @a0, frame.wire_lms
				a1 = 0
				while a1 <u 8 do
					t0 = mem8[a0]
					t0 <<= 8
					t1 = mem8[a0 + 1]
					t0 |= t1
					t0 = sext16(t0)
					mem32[sv_dst] = t0:32
					a0 += 2
					sv_dst += 4
					a1 += 1
				end

				t0 = mem64[stack + frame.chan]
				t0 += 1
				mem64[stack + frame.chan] = t0
			end

			// Step 2: Read slice_bytes = fsize - 8 - nch * 16 into raw_base
			t0 = sv_nch
			t0 <<= 4
			t0 += 8
			t1 = mem64[stack + frame.fsize_v]
			if t1 <u t0 then
				res = at.Status.CORRUPT
				goto .done
			end
			t1 -= t0
			a2 = t1
			t0 = sv_nch
			t0 <<= 11
			if a2 >u t0 then
				res = at.Status.CORRUPT
				goto .done
			end

			a0 = mem64[sv_dec + QoaDecoder.src]
			a1 = mem64[stack + frame.raw_base]
			invoke astream.source_read_exact
			if res <s 0 then
				t0 = at.Status.EOF
				if res == t0 then
					res = at.Status.CORRUPT
				end
				goto .done
			end

			// Step 3: Decode slices
			t0 = mem64[stack + frame.raw_base]
			mem64[stack + frame.raw_p] = t0
			t0 = 0
			mem64[stack + frame.sidx] = t0

			while t0 <u sv_fsamp do
				t1 = sv_fsamp
				t1 -= t0
				if t1 >u _QOA_SLICE_LEN then
					t1 = _QOA_SLICE_LEN
				end
				mem64[stack + frame.slen] = t1

				t0 = 0
				mem64[stack + frame.chan] = t0
				while t0 <u sv_nch do
					a0 = mem64[stack + frame.raw_p]
					invoke _read_be64
					sv_slice = res
					a0 = mem64[stack + frame.raw_p]
					a0 += 8
					mem64[stack + frame.raw_p] = a0

					// sf = (slice >> 60) & 0xF; slice <<= 4
					t0 = sv_slice
					t0 >>= 60
					t0 &= 15
					sv_slice <<= 4

					// deq_row = deq_base + sf * 16
					t0 <<= 4
					t1 = mem64[stack + frame.deq_base]
					t0 += t1
					mem64[stack + frame.deq_row] = t0

					// lms_c = lms_base + chan * 32
					t0 = mem64[stack + frame.chan]
					t1 = t0
					t1 <<= 5
					a0 = mem64[stack + frame.lms_base]
					t1 += a0
					mem64[stack + frame.lms_c] = t1

					// sv_dst = pcm_base + (sidx * nch + chan) * 2
					t1 = mem64[stack + frame.sidx]
					t1 *= sv_nch
					t1 += t0
					t1 <<= 1
					sv_dst = mem64[stack + frame.pcm_base]
					sv_dst += t1

					t0 = mem64[stack + frame.slen]
					mem64[stack + frame.si_rem] = t0

					while t0 >u 0 do
						// lms_predict(lms_c) -> a2
						a3 = mem64[stack + frame.lms_c]
						a2 = smem32[a3]
						t1 = smem32[a3 + 16]
						a2 *= t1

						a0 = smem32[a3 + 4]
						t1 = smem32[a3 + 20]
						a0 *= t1
						a2 += a0

						a0 = smem32[a3 + 8]
						t1 = smem32[a3 + 24]
						a0 *= t1
						a2 += a0

						a0 = smem32[a3 + 12]
						t1 = smem32[a3 + 28]
						a0 *= t1
						a2 += a0

						a2 >>>= 13

						// quantized = (sv_slice >> 61) & 7; sv_slice <<= 3
						a0 = sv_slice
						a0 >>= 61
						a0 &= 7
						sv_slice <<= 3

						// dequantized = smem16[deq_row + q * 2] -> a1
						a0 <<= 1
						t1 = mem64[stack + frame.deq_row]
						a0 += t1
						a1 = smem16[a0]

						// reconstructed = clamp_s16(predicted + dequantized) -> a2
						a2 += a1
						t1 = 32767
						if a2 >s t1 then
							a2 = t1
						else
							t1 = -32768
							if a2 <s t1 then
								a2 = t1
							end
						end

						mem16[sv_dst] = a2
						t1 = mem64[stack + frame.stride]
						sv_dst += t1

						// lms_update(lms_c, reconstructed=a2, dequantized=a1)
						// delta = dequantized >>> 4 -> a1
						a1 >>>= 4
						// w[0] += (h[0] < 0) ? -delta : delta
						t0 = smem32[a3]
						t1 = smem32[a3 + 16]
						if t0 <s 0 then
							t1 -= a1
						else
							t1 += a1
						end
						mem32[a3 + 16] = t1:32

						t0 = smem32[a3 + 4]
						t1 = smem32[a3 + 20]
						if t0 <s 0 then
							t1 -= a1
						else
							t1 += a1
						end
						mem32[a3 + 20] = t1:32
						mem32[a3] = t0:32

						t0 = smem32[a3 + 8]
						t1 = smem32[a3 + 24]
						if t0 <s 0 then
							t1 -= a1
						else
							t1 += a1
						end
						mem32[a3 + 24] = t1:32
						mem32[a3 + 4] = t0:32

						t0 = smem32[a3 + 12]
						t1 = smem32[a3 + 28]
						if t0 <s 0 then
							t1 -= a1
						else
							t1 += a1
						end
						mem32[a3 + 28] = t1:32
						mem32[a3 + 8] = t0:32

						mem32[a3 + 12] = a2:32

						t0 = mem64[stack + frame.si_rem]
						t0 -= 1
						mem64[stack + frame.si_rem] = t0
					end

					t0 = mem64[stack + frame.chan]
					t0 += 1
					mem64[stack + frame.chan] = t0
				end

				t0 = mem64[stack + frame.sidx]
				t1 = mem64[stack + frame.slen]
				t0 += t1
				mem64[stack + frame.sidx] = t0
			end

			res = at.Status.OK
			.done:
		end
		ret
	end

// _decode_next_frame(dec: *QoaDecoder) -> i32 (1=decoded, 0=EOF, <0=Status)
align 16
_decode_next_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dec @ abi.s0, sv_nch @ abi.s1, sv_fsamp @ abi.s2, sv_fsize @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fhdr: u8[8]), align 16
			sv_dec = a0

			// If total_frames is known and cur_frame >= total_frames, signal EOF
			t0 = mem64[sv_dec + QoaDecoder.info + at.StreamInfo.total_frames]
			if t0 ~= 0 then
				t1 = mem64[sv_dec + QoaDecoder.cur_frame]
				if t1 >=u t0 then
					res = 0
					goto .done
				end
			end

			a0 = mem64[sv_dec + QoaDecoder.src]
			addr_stack @a1, frame.fhdr
			a2 = 8
			invoke astream.source_read_exact
			if res <s 0 then
				t0 = at.Status.EOF
				if res == t0 then
					res = 0
				end
				goto .done
			end

			addr_stack @a0, frame.fhdr
			invoke _read_be64

			// Parse frame header: channels[63:56], sr[55:32], fsamples[31:16], fsize[15:0]
			sv_nch = res
			sv_nch >>= 56
			sv_nch &= 0xFF

			t0 = res
			t0 >>= 32
			t0 &= 0xFFFFFF

			sv_fsamp = res
			sv_fsamp >>= 16
			sv_fsamp &= 0xFFFF

			sv_fsize = res
			sv_fsize &= 0xFFFF

			// Validate against stream format
			t1:32 = mem32[sv_dec + QoaDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			if sv_nch ~= t1 then
				res = at.Status.CORRUPT
				goto .done
			end
			t1:32 = mem32[sv_dec + QoaDecoder.info + at.StreamInfo.format + at.AudioFormat.sample_rate]
			if t0 ~= t1 then
				res = at.Status.CORRUPT
				goto .done
			end
			if sv_fsamp == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			t0 = _QOA_FRAME_LEN
			if sv_fsamp >u t0 then
				res = at.Status.CORRUPT
				goto .done
			end

			// expected_fsize = 8 + nch * 16 + ((fsamp + 19) / 20) * nch * 8
			a0 = sv_fsamp
			a0 += 19
			a1 = 20
			invoke _udiv64
			res *= sv_nch
			res <<= 3
			t0 = sv_nch
			t0 <<= 4
			res += t0
			res += 8
			if sv_fsize ~= res then
				res = at.Status.CORRUPT
				goto .done
			end

			a0 = sv_dec
			a1 = sv_fsamp
			a2 = sv_fsize
			invoke _decode_frame_body
			if res <s 0 then
				goto .done
			end

			// Clamp frame_len to remaining total_frames if known
			t0 = mem64[sv_dec + QoaDecoder.info + at.StreamInfo.total_frames]
			if t0 ~= 0 then
				t1 = mem64[sv_dec + QoaDecoder.cur_frame]
				t0 -= t1
				if sv_fsamp >u t0 then
					sv_fsamp = t0
				end
			end
			t0 = 0
			mem32[sv_dec + QoaDecoder.frame_pos] = t0:32
			mem32[sv_dec + QoaDecoder.frame_len] = sv_fsamp:32
			res = 1
			.done:
		end
		ret
	end

// ============================================================================
// Public Decoder Implementation
// ============================================================================

// probe(head: *const u8, len: usize) -> u32
align 16
probe:
	do
		let head @ abi.arg0, len @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if head == 0 then
			res = 0
			ret
		end
		if len <u _QOA_MIN_FILESIZE then
			res = 0
			ret
		end

		// Check "qoaf" BE32 magic at +0
		t0 = mem8[head]
		t0 <<= 24
		t1 = mem8[head + 1]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[head + 2]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[head + 3]
		t0 |= t1
		movi @t1, _QOA_MAGIC
		if t0 ~= t1 then
			res = 0
			ret
		end

		// Check first frame header: channels >= 1, samplerate >= 1, fsamples in 1..5120
		t0 = mem8[head + 8]
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem8[head + 9]
		t0 <<= 16
		t1 = mem8[head + 10]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[head + 11]
		t0 |= t1
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem8[head + 12]
		t0 <<= 8
		t1 = mem8[head + 13]
		t0 |= t1
		if t0 == 0 then
			res = 0
			ret
		end
		t1 = _QOA_FRAME_LEN
		if t0 >u t1 then
			res = 0
			ret
		end

		res = 95
		ret
	end

// query_scratch(info: *const at.StreamInfo) -> usize
align 16
query_scratch:
	do
		let info @ abi.arg0, t0 @ abi.t0, res @ abi.ret0

		t0 = 2
		if info ~= 0 then
			res:32 = mem32[info + at.StreamInfo.format + at.AudioFormat.channels]
			if res ~= 0 then
				t0 = res
			end
		end
		res = _QOA_DEC_PER_CH
		res *= t0
		res += _QOA_SCRATCH_PAD
		ret
	end

// open(dec: *QoaDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo) -> i32
align 16
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dec @ abi.s0, sv_src @ abi.s1, sv_nch @ abi.s2, sv_sr @ abi.s3, sv_fsamp @ abi.s4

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
		t0 = mem64[a2 + at.ScratchSlice.buf]
		if t0 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[16], scratch_buf: u64, scratch_len: u64, out_info: u64, total_samples: u64, first_off: u64, fsize_v: u64), align 16
			sv_dec = a0
			sv_src = a1
			t0 = mem64[a2 + at.ScratchSlice.buf]
			mem64[stack + frame.scratch_buf] = t0
			t0 = mem64[a2 + at.ScratchSlice.len]
			mem64[stack + frame.scratch_len] = t0
			mem64[stack + frame.out_info] = a3

			// Zero decoder struct (128 bytes = 16 qwords)
			t0 = 0
			t1 = 0
			while t1 <u QoaDecoder.SIZE do
				mem64[sv_dec + t1] = t0
				t1 += 8
			end

			// Record starting stream offset (0 if tell unsupported)
			a0 = sv_src
			invoke astream.source_tell
			if res <s 0 then
				res = 0
			end
			res += 8
			mem64[stack + frame.first_off] = res

			// Read 8B file header + 8B first frame header = 16 bytes
			a0 = sv_src
			addr_stack @a1, frame.hdr
			a2 = 16
			invoke astream.source_read_exact
			if res <s 0 then
				t0 = at.Status.EOF
				if res == t0 then
					res = at.Status.CORRUPT
				end
				goto .done
			end

			// Validate "qoaf" magic
			addr_stack @a0, frame.hdr
			invoke _read_be32
			movi @t0, _QOA_MAGIC
			if res ~= t0 then
				res = at.Status.CORRUPT
				goto .done
			end

			// Read total samples (BE32 at +4)
			addr_stack @a0, frame.hdr
			a0 += 4
			invoke _read_be32
			mem64[stack + frame.total_samples] = res

			// Parse first frame header (BE64 at +8)
			addr_stack @a0, frame.hdr
			a0 += 8
			invoke _read_be64

			sv_nch = res
			sv_nch >>= 56
			sv_nch &= 0xFF

			sv_sr = res
			sv_sr >>= 32
			sv_sr &= 0xFFFFFF

			sv_fsamp = res
			sv_fsamp >>= 16
			sv_fsamp &= 0xFFFF

			t0 = res
			t0 &= 0xFFFF
			mem64[stack + frame.fsize_v] = t0

			if sv_nch == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			if sv_sr == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			if sv_fsamp == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			t0 = _QOA_FRAME_LEN
			if sv_fsamp >u t0 then
				res = at.Status.CORRUPT
				goto .done
			end

			// Validate expected frame size
			a0 = sv_fsamp
			a0 += 19
			a1 = 20
			invoke _udiv64
			res *= sv_nch
			res <<= 3
			t0 = sv_nch
			t0 <<= 4
			res += t0
			res += 8
			t1 = mem64[stack + frame.fsize_v]
			if t1 ~= res then
				res = at.Status.CORRUPT
				goto .done
			end

			// Validate scratch capacity for arbitrary channel count
			t0 = _QOA_DEC_PER_CH
			t0 *= sv_nch
			t0 += _QOA_SCRATCH_PAD
			t1 = mem64[stack + frame.scratch_len]
			if t1 <u t0 then
				res = at.Status.BUFFER
				goto .done
			end

			// Populate AudioFormat inside dec.info
			a0 = sv_dec
			a0 += QoaDecoder.info + at.StreamInfo.format
			a1 = sv_sr
			a2 = sv_nch
			a3 = at.SampleFormat.I16
			invoke pcm.format_init
			if res <s 0 then
				goto .done
			end

			// Populate StreamInfo fields
			t0 = at.CodecId.QOA
			mem32[sv_dec + QoaDecoder.info + at.StreamInfo.codec] = t0:32

			t0 = 0
			t1 = mem64[sv_src + at.ByteSource.seek]
			if t1 ~= 0 then
				t1 = mem64[stack + frame.total_samples]
				if t1 ~= 0 then
					t0 = at.StreamFlags.SEEKABLE
				end
			end
			mem32[sv_dec + QoaDecoder.info + at.StreamInfo.flags] = t0:32

			t0 = mem64[stack + frame.total_samples]
			mem64[sv_dec + QoaDecoder.info + at.StreamInfo.total_frames] = t0

			// bitrate_bps = (fsize * 8 * sr) / fsamples
			a0 = mem64[stack + frame.fsize_v]
			a0 <<= 3
			a0 *= sv_sr
			a1 = sv_fsamp
			invoke _udiv64
			mem32[sv_dec + QoaDecoder.info + at.StreamInfo.bitrate_bps] = res:32

			// Populate QoaDecoder state
			mem64[sv_dec + QoaDecoder.src] = sv_src
			t0 = mem64[stack + frame.scratch_buf]
			mem64[sv_dec + QoaDecoder.scratch] = t0
			t0 = mem64[stack + frame.scratch_len]
			mem64[sv_dec + QoaDecoder.scratch_len] = t0
			t0 = mem64[stack + frame.first_off]
			mem64[sv_dec + QoaDecoder.first_frame_off] = t0
			t0 = mem64[stack + frame.fsize_v]
			mem32[sv_dec + QoaDecoder.first_fsize] = t0:32
			mem32[sv_dec + QoaDecoder.first_fsamples] = sv_fsamp:32

			// Decode first frame immediately (supports non-seekable streaming with zero seek)
			a0 = sv_dec
			a1 = sv_fsamp
			a2 = mem64[stack + frame.fsize_v]
			invoke _decode_frame_body
			if res <s 0 then
				goto .done
			end

			t0 = 0
			mem32[sv_dec + QoaDecoder.frame_pos] = t0:32
			mem32[sv_dec + QoaDecoder.frame_len] = sv_fsamp:32
			t0 = 1
			mem32[sv_dec + QoaDecoder.opened] = t0:32

			a0 = mem64[stack + frame.out_info]
			if a0 ~= 0 then
				a1 = sv_dec
				a1 += QoaDecoder.info
				a2 = at.StreamInfo.SIZE
				invoke _copy_bytes
			end

			res = at.Status.OK
			.done:
		end
		ret
	end

// read_i16(dec: *QoaDecoder, dst: *i16, max_frames: u32) -> isize
align 16
read_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_read @ abi.s3, sv_fbytes @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaDecoder.opened]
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcm_base: u64, take_v: u64), align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_read = 0

			t0:32 = mem32[sv_dec + QoaDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			sv_fbytes = t0
			sv_fbytes <<= 1

			t1 = t0
			t1 <<= 5
			a0 = mem64[sv_dec + QoaDecoder.scratch]
			t1 += a0
			mem64[stack + frame.pcm_base] = t1

			while sv_rem >u 0 do
				t0:32 = mem32[sv_dec + QoaDecoder.frame_pos]
				t1:32 = mem32[sv_dec + QoaDecoder.frame_len]
				if t0 >=u t1 then
					a0 = sv_dec
					invoke _decode_next_frame
					if res == 0 then
						break
					end
					if res <s 0 then
						if sv_read >u 0 then
							break
						end
						goto .done
					end
					t0:32 = mem32[sv_dec + QoaDecoder.frame_pos]
					t1:32 = mem32[sv_dec + QoaDecoder.frame_len]
				end

				// take = min(frame_len - frame_pos, sv_rem)
				t1 -= t0
				if t1 >u sv_rem then
					t1 = sv_rem
				end
				mem64[stack + frame.take_v] = t1

				// Copy take * sv_fbytes from pcm_base + frame_pos * sv_fbytes to sv_dst
				a0 = sv_dst
				a1 = t0
				a1 *= sv_fbytes
				a2 = mem64[stack + frame.pcm_base]
				a1 += a2
				a2 = t1
				a2 *= sv_fbytes
				invoke _copy_bytes

				// Advance cursors
				t1 = mem64[stack + frame.take_v]
				t0:32 = mem32[sv_dec + QoaDecoder.frame_pos]
				t0 += t1
				mem32[sv_dec + QoaDecoder.frame_pos] = t0:32

				t0 = mem64[sv_dec + QoaDecoder.cur_frame]
				t0 += t1
				mem64[sv_dec + QoaDecoder.cur_frame] = t0

				t0 = t1
				t0 *= sv_fbytes
				sv_dst += t0
				sv_read += t1
				sv_rem -= t1
			end

			res = sv_read
			.done:
		end
		ret
	end

// read_f32(dec: *QoaDecoder, dst: *f32, max_frames: u32) -> isize
align 16
read_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_read @ abi.s3, sv_nch @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaDecoder.opened]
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcm_base: u64, take_v: u64), align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_read = 0

			sv_nch:32 = mem32[sv_dec + QoaDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			t1 = sv_nch
			t1 <<= 5
			t0 = mem64[sv_dec + QoaDecoder.scratch]
			t1 += t0
			mem64[stack + frame.pcm_base] = t1

			while sv_rem >u 0 do
				t0:32 = mem32[sv_dec + QoaDecoder.frame_pos]
				t1:32 = mem32[sv_dec + QoaDecoder.frame_len]
				if t0 >=u t1 then
					a0 = sv_dec
					invoke _decode_next_frame
					if res == 0 then
						break
					end
					if res <s 0 then
						if sv_read >u 0 then
							break
						end
						goto .done
					end
					t0:32 = mem32[sv_dec + QoaDecoder.frame_pos]
					t1:32 = mem32[sv_dec + QoaDecoder.frame_len]
				end

				t1 -= t0
				if t1 >u sv_rem then
					t1 = sv_rem
				end
				mem64[stack + frame.take_v] = t1

				// Convert directly from pcm_base + frame_pos * nch * 2 -> sv_dst via pcm.to_f32
				a0 = sv_dst
				a1 = t0
				a1 *= sv_nch
				a1 <<= 1
				a2 = mem64[stack + frame.pcm_base]
				a1 += a2
				a2 = t1
				a2 *= sv_nch
				a3 = at.SampleFormat.I16
				invoke pcm.to_f32
				if res <s 0 then
					if sv_read >u 0 then
						break
					end
					goto .done
				end

				t1 = mem64[stack + frame.take_v]
				t0:32 = mem32[sv_dec + QoaDecoder.frame_pos]
				t0 += t1
				mem32[sv_dec + QoaDecoder.frame_pos] = t0:32

				t0 = mem64[sv_dec + QoaDecoder.cur_frame]
				t0 += t1
				mem64[sv_dec + QoaDecoder.cur_frame] = t0

				t0 = t1
				t0 *= sv_nch
				t0 <<= 2
				sv_dst += t0
				sv_read += t1
				sv_rem -= t1
			end

			res = sv_read
			.done:
		end
		ret
	end

// seek(dec: *QoaDecoder, frame_idx: u64) -> i32
// O(1) exact frame seek: qoa_frame = frame_idx / 5120, sub = frame_idx % 5120.
align 16
seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dec @ abi.s0, sv_idx @ abi.s1, sv_qframe @ abi.s2, sv_sub @ abi.s3

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaDecoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0 = mem64[a0 + QoaDecoder.src]
		if t0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t1 = mem64[t0 + at.ByteSource.seek]
		if t1 == 0 then
			res = at.Status.UNSUPPORTED
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_dec = a0
			sv_idx = a1

			t0 = mem64[sv_dec + QoaDecoder.info + at.StreamInfo.total_frames]
			if t0 ~= 0 then
				if sv_idx >u t0 then
					res = at.Status.SEEK
					goto .done
				end
				if sv_idx == t0 then
					mem64[sv_dec + QoaDecoder.cur_frame] = sv_idx
					t1 = 0
					mem32[sv_dec + QoaDecoder.frame_pos] = t1:32
					mem32[sv_dec + QoaDecoder.frame_len] = t1:32
					res = at.Status.OK
					goto .done
				end
			end

			// qoa_frame = frame_idx / 5120; sub = frame_idx - qoa_frame * 5120
			a0 = sv_idx
			a1 = _QOA_FRAME_LEN
			invoke _udiv64
			sv_qframe = res

			t0 = _QOA_FRAME_LEN
			t0 *= sv_qframe
			sv_sub = sv_idx
			sv_sub -= t0

			// full_fsize = 8 + channels * 2064
			t0:32 = mem32[sv_dec + QoaDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			t1 = 2064
			t0 *= t1
			t0 += 8

			// byte_off = first_frame_off + qoa_frame * full_fsize
			t1 = sv_qframe
			t1 *= t0
			t0 = mem64[sv_dec + QoaDecoder.first_frame_off]
			t1 += t0

			a0 = mem64[sv_dec + QoaDecoder.src]
			a1 = t1
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if res <s 0 then
				res = at.Status.SEEK
				goto .done
			end

			// Set cur_frame to start of target QOA frame before decoding
			t0 = _QOA_FRAME_LEN
			t0 *= sv_qframe
			mem64[sv_dec + QoaDecoder.cur_frame] = t0

			a0 = sv_dec
			invoke _decode_next_frame
			if res <=s 0 then
				if res == 0 then
					res = at.Status.SEEK
				end
				goto .done
			end

			t0:32 = mem32[sv_dec + QoaDecoder.frame_len]
			if sv_sub >=u t0 then
				res = at.Status.SEEK
				goto .done
			end

			mem32[sv_dec + QoaDecoder.frame_pos] = sv_sub:32
			mem64[sv_dec + QoaDecoder.cur_frame] = sv_idx
			res = at.Status.OK
			.done:
		end
		ret
	end

// reset(dec: *QoaDecoder) -> i32
align 16
reset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, align 16
			a1 = 0
			invoke seek
		end
		ret
	end

// fill_decoder_ops(out_ops: *at.DecoderOps)
align 16
fill_decoder_ops:
	do
		let ops @ abi.arg0, tmp @ abi.t0
		if ops == 0 then
			ret
		end
		tmp = at.CodecId.QOA
		mem32[ops + at.DecoderOps.codec_id] = tmp:32
		tmp = 0
		mem32[ops + at.DecoderOps._pad] = tmp:32
		addr.near @tmp, probe
		mem64[ops + at.DecoderOps.probe] = tmp
		addr.near @tmp, query_scratch
		mem64[ops + at.DecoderOps.query_scratch] = tmp
		addr.near @tmp, open
		mem64[ops + at.DecoderOps.open] = tmp
		addr.near @tmp, read_f32
		mem64[ops + at.DecoderOps.read_f32] = tmp
		addr.near @tmp, read_i16
		mem64[ops + at.DecoderOps.read_i16] = tmp
		addr.near @tmp, seek
		mem64[ops + at.DecoderOps.seek] = tmp
		addr.near @tmp, reset
		mem64[ops + at.DecoderOps.reset] = tmp
		ret
	end

// ============================================================================
// Internal Encoder Helpers
// ============================================================================

// _enc_slice(enc: *QoaEncoder, chan: u32, sample_idx: u32, slice_len: u32) -> best_slice: u64
// Exact QOA v1.0 reference slice search across all 16 scalefactors starting from prev_sf[chan].
// Updates lms[chan] and prev_sf[chan] in scratch.
align 16
_enc_slice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_rank @ abi.s0, sv_slice @ abi.s1, sv_pcm @ abi.s2, sv_stride @ abi.s3, sv_clms @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(best_lms: u8[32], cur_lms: u8[32], best_rank: u64, best_slice: u64, best_sf: u64, lms_ptr: u64, pcm_base: u64, prev_sf_ptr: u64, prev_sf: u64, deq_base: u64, quant_base: u64, recip_base: u64, slen: u64, sfi: u64, cur_sf: u64, recip: u64, deq_row: u64, si_rem: u64), align 16
			// Save inputs & compute pointers
			t0:32 = mem32[a0 + QoaEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			sv_stride = t0
			sv_stride <<= 1

			a1:32 = a1:32
			a2:32 = a2:32
			a3:32 = a3:32
			mem64[stack + frame.slen] = a3

			// lms_ptr = scratch + chan * 32
			sv_pcm = mem64[a0 + QoaEncoder.scratch]
			t1 = a1
			t1 <<= 5
			t1 += sv_pcm
			mem64[stack + frame.lms_ptr] = t1

			// pcm_base = scratch + nch * 32 + (sample_idx * nch + chan) * 2
			t1 = t0
			t1 <<= 5
			t1 += sv_pcm
			a2 *= t0
			a2 += a1
			a2 <<= 1
			t1 += a2
			mem64[stack + frame.pcm_base] = t1

			// prev_sf_ptr = scratch + nch * 12320 + chan
			t1 = _QOA_DEC_PER_CH
			t1 *= t0
			t1 += sv_pcm
			t1 += a1
			mem64[stack + frame.prev_sf_ptr] = t1
			t0 = mem8[t1]
			mem64[stack + frame.prev_sf] = t0

			addr.near @t0, _qoa_dequant_tab
			mem64[stack + frame.deq_base] = t0
			addr.near @t0, _qoa_quant_tab
			mem64[stack + frame.quant_base] = t0
			addr.near @t0, _qoa_reciprocal_tab
			mem64[stack + frame.recip_base] = t0

			t0 = -1
			mem64[stack + frame.best_rank] = t0
			t0 = 0
			mem64[stack + frame.best_slice] = t0
			mem64[stack + frame.best_sf] = t0

			addr_stack @sv_clms, frame.cur_lms

			t0 = 0
			mem64[stack + frame.sfi] = t0
			while t0 <u 16 do
				// sf = (sfi + prev_sf) & 15
				t1 = mem64[stack + frame.prev_sf]
				t1 += t0
				t1 &= 15
				mem64[stack + frame.cur_sf] = t1

				// Load reciprocal[sf] and deq_row = deq_base + sf * 16
				a0 = t1
				a0 <<= 2
				a1 = mem64[stack + frame.recip_base]
				a0 += a1
				a0:32 = mem32[a0]
				mem64[stack + frame.recip] = a0

				a0 = t1
				a0 <<= 4
				a1 = mem64[stack + frame.deq_base]
				a0 += a1
				mem64[stack + frame.deq_row] = a0

				// Copy lms_ptr -> cur_lms (32 bytes = 4 qwords)
				a0 = mem64[stack + frame.lms_ptr]
				a1 = mem64[a0]
				mem64[sv_clms] = a1
				a1 = mem64[a0 + 8]
				mem64[sv_clms + 8] = a1
				a1 = mem64[a0 + 16]
				mem64[sv_clms + 16] = a1
				a1 = mem64[a0 + 24]
				mem64[sv_clms + 24] = a1

				sv_rank = 0
				sv_slice = t1
				sv_pcm = mem64[stack + frame.pcm_base]
				t0 = mem64[stack + frame.slen]
				mem64[stack + frame.si_rem] = t0

				while t0 >u 0 do
					// lms_predict(cur_lms) -> a2
					a2 = smem32[sv_clms]
					t1 = smem32[sv_clms + 16]
					a2 *= t1

					a0 = smem32[sv_clms + 4]
					t1 = smem32[sv_clms + 20]
					a0 *= t1
					a2 += a0

					a0 = smem32[sv_clms + 8]
					t1 = smem32[sv_clms + 24]
					a0 *= t1
					a2 += a0

					a0 = smem32[sv_clms + 12]
					t1 = smem32[sv_clms + 28]
					a0 *= t1
					a2 += a0

					a2 >>>= 13

					// sample = smem16[sv_pcm]; residual = sample - predicted -> a0
					a3 = smem16[sv_pcm]
					sv_pcm += sv_stride
					a0 = a3
					a0 -= a2

					// qoa_div(residual=a0, recip) -> t0
					t1 = mem64[stack + frame.recip]
					t1 *= a0
					t0 = 32768
					t1 += t0
					t1 >>>= 16
					t0 = t1
					if a0 >s 0 then
						t0 += 1
					elseif a0 <s 0 then
						t0 -= 1
					end
					if t1 >s 0 then
						t0 -= 1
					elseif t1 <s 0 then
						t0 += 1
					end

					// clamp(scaled, -8, 8) + 8 -> index into quant_tab
					t1 = -8
					if t0 <s t1 then
						t0 = t1
					elseif t0 >s 8 then
						t0 = 8
					end
					t0 += 8
					t1 = mem64[stack + frame.quant_base]
					t0 += t1
					a0 = mem8[t0]

					// slice = (slice << 3) | q
					sv_slice <<= 3
					sv_slice |= a0

					// dequantized = smem16[deq_row + q * 2] -> a1
					a0 <<= 1
					t1 = mem64[stack + frame.deq_row]
					a0 += t1
					a1 = smem16[a0]

					// reconstructed = clamp_s16(predicted + dequantized) -> a2
					a2 += a1
					t1 = 32767
					if a2 >s t1 then
						a2 = t1
					else
						t1 = -32768
						if a2 <s t1 then
							a2 = t1
						end
					end

					// weights_penalty = ((w0^2 + w1^2 + w2^2 + w3^2) >>> 18) - 0x8ff
					t0 = smem32[sv_clms + 16]
					t0 *= t0
					t1 = smem32[sv_clms + 20]
					t1 *= t1
					t0 += t1
					t1 = smem32[sv_clms + 24]
					t1 *= t1
					t0 += t1
					t1 = smem32[sv_clms + 28]
					t1 *= t1
					t0 += t1
					t0 >>>= 18
					t0 -= 0x8FF
					if t0 <s 0 then
						t0 = 0
					end
					t0 *= t0

					// error = sample - reconstructed; cur_rank += error^2 + penalty^2
					a3 -= a2
					a3 *= a3
					sv_rank += a3
					sv_rank += t0

					t1 = mem64[stack + frame.best_rank]
					if sv_rank >u t1 then
						break
					end

					// lms_update(cur_lms, reconstructed=a2, dequantized=a1)
					a1 >>>= 4
					t0 = smem32[sv_clms]
					t1 = smem32[sv_clms + 16]
					if t0 <s 0 then
						t1 -= a1
					else
						t1 += a1
					end
					mem32[sv_clms + 16] = t1:32

					t0 = smem32[sv_clms + 4]
					t1 = smem32[sv_clms + 20]
					if t0 <s 0 then
						t1 -= a1
					else
						t1 += a1
					end
					mem32[sv_clms + 20] = t1:32
					mem32[sv_clms] = t0:32

					t0 = smem32[sv_clms + 8]
					t1 = smem32[sv_clms + 24]
					if t0 <s 0 then
						t1 -= a1
					else
						t1 += a1
					end
					mem32[sv_clms + 24] = t1:32
					mem32[sv_clms + 4] = t0:32

					t0 = smem32[sv_clms + 12]
					t1 = smem32[sv_clms + 28]
					if t0 <s 0 then
						t1 -= a1
					else
						t1 += a1
					end
					mem32[sv_clms + 28] = t1:32
					mem32[sv_clms + 8] = t0:32

					mem32[sv_clms + 12] = a2:32

					t0 = mem64[stack + frame.si_rem]
					t0 -= 1
					mem64[stack + frame.si_rem] = t0
				end

				// If cur_rank < best_rank, commit best
				t1 = mem64[stack + frame.best_rank]
				if sv_rank <u t1 then
					mem64[stack + frame.best_rank] = sv_rank
					mem64[stack + frame.best_slice] = sv_slice
					t0 = mem64[stack + frame.cur_sf]
					mem64[stack + frame.best_sf] = t0

					addr_stack @a0, frame.best_lms
					a1 = mem64[sv_clms]
					mem64[a0] = a1
					a1 = mem64[sv_clms + 8]
					mem64[a0 + 8] = a1
					a1 = mem64[sv_clms + 16]
					mem64[a0 + 16] = a1
					a1 = mem64[sv_clms + 24]
					mem64[a0 + 24] = a1
				end

				t0 = mem64[stack + frame.sfi]
				t0 += 1
				mem64[stack + frame.sfi] = t0
			end

			// Commit best_lms -> lms_ptr and best_sf -> prev_sf_ptr
			a0 = mem64[stack + frame.lms_ptr]
			addr_stack @a1, frame.best_lms
			t0 = mem64[a1]
			mem64[a0] = t0
			t0 = mem64[a1 + 8]
			mem64[a0 + 8] = t0
			t0 = mem64[a1 + 16]
			mem64[a0 + 16] = t0
			t0 = mem64[a1 + 24]
			mem64[a0 + 24] = t0

			a0 = mem64[stack + frame.prev_sf_ptr]
			t0 = mem64[stack + frame.best_sf]
			mem8[a0] = t0

			// Shift partial slice left by (20 - slen) * 3 bits
			res = mem64[stack + frame.best_slice]
			t0 = _QOA_SLICE_LEN
			t1 = mem64[stack + frame.slen]
			t0 -= t1
			while t0 >u 0 do
				res <<= 3
				t0 -= 1
			end
		end
		ret
	end

// _enc_flush_frame(enc: *QoaEncoder) -> i32
align 16
_enc_flush_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_enc @ abi.s0, sv_nch @ abi.s1, sv_fsamp @ abi.s2, sv_raw @ abi.s3, sv_sidx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fhdr: u8[8], wire_lms: u8[16], raw_base: u64, slice_bytes: u64, slen: u64, chan: u64), align 16
			sv_enc = a0
			sv_fsamp:32 = mem32[sv_enc + QoaEncoder.buf_frames]
			if sv_fsamp == 0 then
				res = at.Status.OK
				goto .done
			end

			sv_nch:32 = mem32[sv_enc + QoaEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]

			// num_slices = (fsamp + 19) / 20; slice_bytes = num_slices * nch * 8
			a0 = sv_fsamp
			a0 += 19
			a1 = 20
			invoke _udiv64
			res *= sv_nch
			res <<= 3
			mem64[stack + frame.slice_bytes] = res

			// fsize = 8 + nch * 16 + slice_bytes (must fit in 16-bit QOA fsize field)
			t0 = sv_nch
			t0 <<= 4
			t0 += 8
			t0 += res
			movi @t1, 65535
			if t0 >u t1 then
				res = at.Status.OVERFLOW
				goto .done
			end

			// Build 8-byte frame header: (nch << 56) | (sr << 32) | (fsamp << 16) | fsize
			a1 = sv_nch
			a1 <<= 56
			t1:32 = mem32[sv_enc + QoaEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			t1 <<= 32
			a1 |= t1
			t1 = sv_fsamp
			t1 <<= 16
			a1 |= t1
			a1 |= t0

			addr_stack @a0, frame.fhdr
			invoke _write_be64

			a0 = mem64[sv_enc + QoaEncoder.sink]
			addr_stack @a1, frame.fhdr
			a2 = 8
			invoke astream.sink_write_all
			if res <s 0 then
				goto .done
			end

			// Write channels * 16 bytes of LMS state (BEFORE encoding slices)
			t0 = 0
			mem64[stack + frame.chan] = t0
			while t0 <u sv_nch do
				t1 = t0
				t1 <<= 5
				a0 = mem64[sv_enc + QoaEncoder.scratch]
				t1 += a0
				addr_stack @a0, frame.wire_lms
				a1 = 0
				while a1 <u 8 do
					a2 = smem32[t1]
					a3 = a2
					a3 >>= 8
					mem8[a0] = a3
					mem8[a0 + 1] = a2
					t1 += 4
					a0 += 2
					a1 += 1
				end

				a0 = mem64[sv_enc + QoaEncoder.sink]
				addr_stack @a1, frame.wire_lms
				a2 = 16
				invoke astream.sink_write_all
				if res <s 0 then
					goto .done
				end

				t0 = mem64[stack + frame.chan]
				t0 += 1
				mem64[stack + frame.chan] = t0
			end

			// raw_base = scratch + nch * (32 + 10240) = scratch + nch * 10272
			sv_raw = 10272
			sv_raw *= sv_nch
			t0 = mem64[sv_enc + QoaEncoder.scratch]
			sv_raw += t0
			mem64[stack + frame.raw_base] = sv_raw

			// Encode all slices
			sv_sidx = 0
			while sv_sidx <u sv_fsamp do
				t0 = sv_fsamp
				t0 -= sv_sidx
				if t0 >u _QOA_SLICE_LEN then
					t0 = _QOA_SLICE_LEN
				end
				mem64[stack + frame.slen] = t0

				t0 = 0
				mem64[stack + frame.chan] = t0
				while t0 <u sv_nch do
					a0 = sv_enc
					a1 = t0
					a2 = sv_sidx
					a3 = mem64[stack + frame.slen]
					invoke _enc_slice

					a1 = res
					a0 = sv_raw
					invoke _write_be64
					sv_raw += 8

					t0 = mem64[stack + frame.chan]
					t0 += 1
					mem64[stack + frame.chan] = t0
				end

				t0 = mem64[stack + frame.slen]
				sv_sidx += t0
			end

			// Flush encoded slice bytes to sink
			a0 = mem64[sv_enc + QoaEncoder.sink]
			a1 = mem64[stack + frame.raw_base]
			a2 = mem64[stack + frame.slice_bytes]
			invoke astream.sink_write_all
			if res <s 0 then
				goto .done
			end

			t0 = mem64[sv_enc + QoaEncoder.total_frames]
			t0 += sv_fsamp
			mem64[sv_enc + QoaEncoder.total_frames] = t0
			t0 = 0
			mem32[sv_enc + QoaEncoder.buf_frames] = t0:32
			res = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// Public Encoder Implementation
// ============================================================================

// enc_query_scratch(cfg: *const at.EncoderConfig) -> usize
align 16
enc_query_scratch:
	do
		let cfg @ abi.arg0, t0 @ abi.t0, res @ abi.ret0

		t0 = 2
		if cfg ~= 0 then
			res:32 = mem32[cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			if res ~= 0 then
				t0 = res
			end
		end
		res = _QOA_ENC_PER_CH
		res *= t0
		res += _QOA_SCRATCH_PAD
		ret
	end

// enc_open(enc: *QoaEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice) -> i32
align 16
enc_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_enc @ abi.s0, sv_sink @ abi.s1, sv_cfg @ abi.s2, sv_nch @ abi.s3, sv_scratch @ abi.s4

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
		t0 = mem64[a3 + at.ScratchSlice.buf]
		if t0 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[8], scratch_len: u64), align 16
			sv_enc = a0
			sv_sink = a1
			sv_cfg = a2
			sv_scratch = mem64[a3 + at.ScratchSlice.buf]
			t0 = mem64[a3 + at.ScratchSlice.len]
			mem64[stack + frame.scratch_len] = t0

			// Validate channels (1..255) and sample_rate (1..0xFFFFFF)
			sv_nch:32 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			if sv_nch == 0 then
				res = at.Status.INVALID
				goto .done
			end
			if sv_nch >u 255 then
				res = at.Status.UNSUPPORTED
				goto .done
			end
			t0:32 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			movi @t1, 0xFFFFFF
			if t0 >u t1 then
				res = at.Status.UNSUPPORTED
				goto .done
			end

			// Validate scratch capacity
			t0 = _QOA_ENC_PER_CH
			t0 *= sv_nch
			t0 += _QOA_SCRATCH_PAD
			t1 = mem64[stack + frame.scratch_len]
			if t1 <u t0 then
				res = at.Status.BUFFER
				goto .done
			end

			// Zero encoder struct (96 bytes = 12 qwords)
			t0 = 0
			t1 = 0
			while t1 <u QoaEncoder.SIZE do
				mem64[sv_enc + t1] = t0
				t1 += 8
			end

			// Query header offset (0 if tell unsupported)
			a0 = sv_sink
			invoke astream.sink_tell
			if res <s 0 then
				res = 0
			end
			mem64[sv_enc + QoaEncoder.header_off] = res

			mem64[sv_enc + QoaEncoder.sink] = sv_sink
			mem64[sv_enc + QoaEncoder.scratch] = sv_scratch
			t0 = mem64[stack + frame.scratch_len]
			mem64[sv_enc + QoaEncoder.scratch_len] = t0

			// Copy EncoderConfig (40 bytes)
			a0 = sv_enc
			a0 += QoaEncoder.cfg
			a1 = sv_cfg
			a2 = at.EncoderConfig.SIZE
			invoke _copy_bytes

			// Initialize per-channel LMS state: h=[0,0,0,0], w=[0,0,-8192,16384]
			a0 = sv_scratch
			a1 = 0
			while a1 <u sv_nch do
				t0 = 0
				mem64[a0] = t0
				mem64[a0 + 8] = t0
				mem64[a0 + 16] = t0
				movi @t0, -8192
				mem32[a0 + 24] = t0:32
				movi @t0, 16384
				mem32[a0 + 28] = t0:32
				a0 += 32
				a1 += 1
			end

			// Zero prev_sf[0..nch-1] at scratch + nch * 12320
			a0 = _QOA_DEC_PER_CH
			a0 *= sv_nch
			a0 += sv_scratch
			a1 = 0
			t0 = 0
			while a1 <u sv_nch do
				mem8[a0 + a1] = t0
				a1 += 1
			end

			// Write 8-byte "qoaf" file header (total_samples = 0 initially)
			addr_stack @a0, frame.hdr
			movi @a1, _QOA_MAGIC
			invoke _write_be32
			addr_stack @a0, frame.hdr
			a0 += 4
			a1 = 0
			invoke _write_be32

			a0 = sv_sink
			addr_stack @a1, frame.hdr
			a2 = 8
			invoke astream.sink_write_all
			if res <s 0 then
				goto .done
			end

			t0 = 1
			mem32[sv_enc + QoaEncoder.opened] = t0:32
			res = at.Status.OK
			.done:
		end
		ret
	end

// enc_write_i16(enc: *QoaEncoder, src: *const i16, frames: u32) -> isize
align 16
enc_write_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_enc @ abi.s0, sv_src @ abi.s1, sv_rem @ abi.s2, sv_written @ abi.s3, sv_fbytes @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaEncoder.finished]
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcm_base: u64, take_v: u64), align 16
			sv_enc = a0
			sv_src = a1
			sv_rem = a2
			sv_written = 0

			t0:32 = mem32[sv_enc + QoaEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			sv_fbytes = t0
			sv_fbytes <<= 1

			t1 = t0
			t1 <<= 5
			a0 = mem64[sv_enc + QoaEncoder.scratch]
			t1 += a0
			mem64[stack + frame.pcm_base] = t1

			while sv_rem >u 0 do
				t0:32 = mem32[sv_enc + QoaEncoder.buf_frames]
				t1 = _QOA_FRAME_LEN
				t1 -= t0
				if t1 >u sv_rem then
					t1 = sv_rem
				end
				mem64[stack + frame.take_v] = t1

				// Copy take * sv_fbytes from sv_src to pcm_base + buf_frames * sv_fbytes
				a0 = t0
				a0 *= sv_fbytes
				a1 = mem64[stack + frame.pcm_base]
				a0 += a1
				a1 = sv_src
				a2 = t1
				a2 *= sv_fbytes
				invoke _copy_bytes

				t1 = mem64[stack + frame.take_v]
				t0:32 = mem32[sv_enc + QoaEncoder.buf_frames]
				t0 += t1
				mem32[sv_enc + QoaEncoder.buf_frames] = t0:32

				a0 = t1
				a0 *= sv_fbytes
				sv_src += a0
				sv_written += t1
				sv_rem -= t1

				t1 = _QOA_FRAME_LEN
				if t0 == t1 then
					a0 = sv_enc
					invoke _enc_flush_frame
					if res <s 0 then
						goto .done
					end
				end
			end

			res = sv_written
			.done:
		end
		ret
	end

// enc_write_f32(enc: *QoaEncoder, src: *const f32, frames: u32) -> isize
align 16
enc_write_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_enc @ abi.s0, sv_src @ abi.s1, sv_rem @ abi.s2, sv_written @ abi.s3, sv_nch @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaEncoder.finished]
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcm_base: u64, take_v: u64), align 16
			sv_enc = a0
			sv_src = a1
			sv_rem = a2
			sv_written = 0

			sv_nch:32 = mem32[sv_enc + QoaEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			t1 = sv_nch
			t1 <<= 5
			t0 = mem64[sv_enc + QoaEncoder.scratch]
			t1 += t0
			mem64[stack + frame.pcm_base] = t1

			while sv_rem >u 0 do
				t0:32 = mem32[sv_enc + QoaEncoder.buf_frames]
				t1 = _QOA_FRAME_LEN
				t1 -= t0
				if t1 >u sv_rem then
					t1 = sv_rem
				end
				mem64[stack + frame.take_v] = t1

				// Convert directly into pcm_base + buf_frames * nch * 2 via pcm.from_f32
				a0 = t0
				a0 *= sv_nch
				a0 <<= 1
				a1 = mem64[stack + frame.pcm_base]
				a0 += a1
				a1 = sv_src
				a2 = t1
				a2 *= sv_nch
				a3 = at.SampleFormat.I16
				invoke pcm.from_f32
				if res <s 0 then
					goto .done
				end

				t1 = mem64[stack + frame.take_v]
				t0:32 = mem32[sv_enc + QoaEncoder.buf_frames]
				t0 += t1
				mem32[sv_enc + QoaEncoder.buf_frames] = t0:32

				a0 = t1
				a0 *= sv_nch
				a0 <<= 2
				sv_src += a0
				sv_written += t1
				sv_rem -= t1

				t1 = _QOA_FRAME_LEN
				if t0 == t1 then
					a0 = sv_enc
					invoke _enc_flush_frame
					if res <s 0 then
						goto .done
					end
				end
			end

			res = sv_written
			.done:
		end
		ret
	end

// enc_finish(enc: *QoaEncoder) -> i32
align 16
enc_finish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0
		let sv_enc @ abi.s0, sv_endpos @ abi.s1

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + QoaEncoder.finished]
		if t0:32 ~= 0 then
			res = at.Status.OK
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(buf4: u8[4]), align 16
			sv_enc = a0

			// Flush partial trailing frame if any
			t0:32 = mem32[sv_enc + QoaEncoder.buf_frames]
			if t0 ~= 0 then
				a0 = sv_enc
				invoke _enc_flush_frame
				if res <s 0 then
					goto .done
				end
			end

			// Patch total samples (u32 BE) at header_off + 4 if sink is seekable
			a0 = mem64[sv_enc + QoaEncoder.sink]
			t0 = mem64[a0 + at.ByteSink.seek]
			if t0 ~= 0 then
				invoke astream.sink_tell
				sv_endpos = res

				a0 = mem64[sv_enc + QoaEncoder.sink]
				a1 = mem64[sv_enc + QoaEncoder.header_off]
				a1 += 4
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if res >=s 0 then
					a1 = mem64[sv_enc + QoaEncoder.total_frames]
					t0 = a1
					t0 >>= 32
					if t0 ~= 0 then
						a1 = 0
					end
					addr_stack @a0, frame.buf4
					invoke _write_be32

					a0 = mem64[sv_enc + QoaEncoder.sink]
					addr_stack @a1, frame.buf4
					a2 = 4
					invoke astream.sink_write_all

					if sv_endpos >=s 0 then
						a0 = mem64[sv_enc + QoaEncoder.sink]
						a1 = sv_endpos
						a2 = at.SeekWhence.SET
						invoke astream.sink_seek
					end
				end
			end

			t0 = 1
			mem32[sv_enc + QoaEncoder.finished] = t0:32
			res = at.Status.OK
			.done:
		end
		ret
	end

// fill_encoder_ops(out_ops: *at.EncoderOps)
align 16
fill_encoder_ops:
	do
		let ops @ abi.arg0, tmp @ abi.t0
		if ops == 0 then
			ret
		end
		tmp = at.CodecId.QOA
		mem32[ops + at.EncoderOps.codec_id] = tmp:32
		tmp = 0
		mem32[ops + at.EncoderOps._pad] = tmp:32
		addr.near @tmp, enc_query_scratch
		mem64[ops + at.EncoderOps.query_scratch] = tmp
		addr.near @tmp, enc_open
		mem64[ops + at.EncoderOps.open] = tmp
		addr.near @tmp, enc_write_f32
		mem64[ops + at.EncoderOps.write_f32] = tmp
		addr.near @tmp, enc_write_i16
		mem64[ops + at.EncoderOps.write_i16] = tmp
		addr.near @tmp, enc_finish
		mem64[ops + at.EncoderOps.finish] = tmp
		ret
	end

end
