// std/audio/au.asm — Layer 1: Freestanding Sun/NeXT .au Audio Decoder & Encoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (L0), std/audio/stream.asm (L1), std/audio/pcm.asm (L1).
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import.
// Pin-safe: never touches abi.s5, r15, x28, or x18. All routines take <= 4 GP arguments.
// Regions: text (align=16)

module_version 1, 0, 0

import "types.asm" as at
import "stream.asm" as astream
import "pcm.asm" as pcm

// ============================================================================
// Constants
// ============================================================================

_AU_MAGIC        = 0x2E736E64
_AU_HEADER_MIN   = 24
_AU_UNKNOWN_SIZE = 0xFFFFFFFF
_AU_SCRATCH_DEF  = 4096

_AU_ENC_MULAW = 1
_AU_ENC_S8    = 2
_AU_ENC_I16   = 3
_AU_ENC_I24   = 4
_AU_ENC_I32   = 5
_AU_ENC_F32   = 6
_AU_ENC_F64   = 7
_AU_ENC_ALAW  = 27

// ============================================================================
// Caller-Owned Structs (C layout + static assertions)
// ============================================================================

struct AuDecoder, layout=c
	src:         ptr
	scratch:     ptr
	scratch_len: usize
	info:        at.StreamInfo
	data_off:    u64
	data_size:   u64
	cur_frame:   u64
	unknown_len: u32
	is_s8:       u32
	opened:      u32
	_pad:        u32
end

assert AuDecoder.SIZE == 128
assert AuDecoder.ALIGN == 8
assert AuDecoder.src == 0
assert AuDecoder.scratch == 8
assert AuDecoder.scratch_len == 16
assert AuDecoder.info == 24
assert AuDecoder.data_off == 88
assert AuDecoder.data_size == 96
assert AuDecoder.cur_frame == 104
assert AuDecoder.unknown_len == 112
assert AuDecoder.is_s8 == 116
assert AuDecoder.opened == 120
assert AuDecoder._pad == 124

struct AuEncoder, layout=c
	sink:           ptr
	scratch:        ptr
	scratch_len:    usize
	cfg:            at.EncoderConfig
	header_off:     u64
	data_bytes:     u64
	frames_written: u64
	au_enc:         u32
	wire_fmt:       u32
	opened:         u32
	finished:       u32
end

assert AuEncoder.SIZE == 104
assert AuEncoder.ALIGN == 8
assert AuEncoder.sink == 0
assert AuEncoder.scratch == 8
assert AuEncoder.scratch_len == 16
assert AuEncoder.cfg == 24
assert AuEncoder.header_off == 64
assert AuEncoder.data_bytes == 72
assert AuEncoder.frames_written == 80
assert AuEncoder.au_enc == 88
assert AuEncoder.wire_fmt == 92
assert AuEncoder.opened == 96
assert AuEncoder.finished == 100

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

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _read_frames
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _enc_write_frames
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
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

// hydro: function open(dec: *AuDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_f32(dec: *AuDecoder, dst: *f32, max_frames: u32): isize
contract read_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_i16(dec: *AuDecoder, dst: *i16, max_frames: u32): isize
contract read_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function seek(dec: *AuDecoder, frame_idx: u64): i32
contract seek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function reset(dec: *AuDecoder): i32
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

// hydro: function enc_open(enc: *AuEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice): i32
contract enc_open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_f32(enc: *AuEncoder, src: *const f32, frames: u32): isize
contract enc_write_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_i16(enc: *AuEncoder, src: *const i16, frames: u32): isize
contract enc_write_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_finish(enc: *AuEncoder): i32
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

// ---- Internal Helpers ----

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

// ============================================================================
// Decoder Implementation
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
		if len <u _AU_HEADER_MIN then
			res = 0
			ret
		end

		// Read big-endian magic at +0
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
		movi @t1, _AU_MAGIC
		if t0:32 ~= t1:32 then
			res = 0
			ret
		end

		// Read big-endian data_offset at +4 (must be >= 24)
		t0 = mem8[head + 4]
		t0 <<= 24
		t1 = mem8[head + 5]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[head + 6]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[head + 7]
		t0 |= t1
		if t0 <u _AU_HEADER_MIN then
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
		t0 = _AU_SCRATCH_DEF
		if info ~= 0 then
			res:32 = mem32[info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			if res >u t0 then
				ret
			end
		end
		res = t0
		ret
	end

// open(dec: *AuDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo) -> i32
align 16
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let sv_dec @ abi.s0, sv_src @ abi.s1, sv_out @ abi.s2
		let sv_sbuf @ abi.s3, sv_slen @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0 = 0
		mem32[a0 + AuDecoder.opened] = t0:32
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[24], base_off: u64, data_offset: u64, data_size: u64, enc_id: u64, srate: u64, chans: u64, wire_fmt: u64, is_s8: u64, is_lossless: u64), align 16
			sv_dec = a0
			sv_src = a1
			sv_out = a3
			sv_sbuf = mem64[a2 + at.ScratchSlice.buf]
			sv_slen = mem64[a2 + at.ScratchSlice.len]

			if sv_sbuf == 0 then
				res = at.Status.BUFFER
				goto .done
			end
			if sv_slen == 0 then
				res = at.Status.BUFFER
				goto .done
			end

			// Record initial stream offset if source supports tell
			t0 = 0
			mem64[stack + frame.base_off] = t0
			t1 = mem64[sv_src + at.ByteSource.tell]
			if t1 ~= 0 then
				a0 = sv_src
				invoke astream.source_tell
				if res >=s 0 then
					mem64[stack + frame.base_off] = res
				end
			end

			// Read 24-byte Sun/NeXT .snd header
			a0 = sv_src
			addr_stack @a1, frame.hdr
			a2 = _AU_HEADER_MIN
			invoke astream.source_read_exact
			if res ~= at.Status.OK then
				goto .done
			end

			// +0: magic ".snd" (0x2E736E64)
			addr_stack @a0, frame.hdr
			invoke _read_be32
			movi @t0, _AU_MAGIC
			if res:32 ~= t0:32 then
				res = at.Status.CORRUPT
				goto .done
			end

			// +4: data_offset (>= 24)
			addr_stack @a0, frame.hdr
			a0 += 4
			invoke _read_be32
			if res <u _AU_HEADER_MIN then
				res = at.Status.CORRUPT
				goto .done
			end
			mem64[stack + frame.data_offset] = res

			// +8: data_size (0xFFFFFFFF = unknown/live)
			addr_stack @a0, frame.hdr
			a0 += 8
			invoke _read_be32
			mem64[stack + frame.data_size] = res

			// +12: encoding
			addr_stack @a0, frame.hdr
			a0 += 12
			invoke _read_be32
			mem64[stack + frame.enc_id] = res

			// +16: sample_rate (> 0)
			addr_stack @a0, frame.hdr
			a0 += 16
			invoke _read_be32
			if res == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			mem64[stack + frame.srate] = res

			// +20: channels (>= 1, zero artificial cap)
			addr_stack @a0, frame.hdr
			a0 += 20
			invoke _read_be32
			if res == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			mem64[stack + frame.chans] = res

			// Map .au encoding ID to SampleFormat + flags
			t0 = mem64[stack + frame.enc_id]
			t1 = 0
			mem64[stack + frame.is_s8] = t1
			mem64[stack + frame.is_lossless] = t1
			match t0
				when _AU_ENC_MULAW then
					t1 = at.SampleFormat.MULAW
					mem64[stack + frame.wire_fmt] = t1
				when _AU_ENC_S8 then
					t1 = at.SampleFormat.U8
					mem64[stack + frame.wire_fmt] = t1
					t1 = 1
					mem64[stack + frame.is_s8] = t1
					mem64[stack + frame.is_lossless] = t1
				when _AU_ENC_I16 then
					t1 = at.SampleFormat.I16_BE
					mem64[stack + frame.wire_fmt] = t1
					t1 = 1
					mem64[stack + frame.is_lossless] = t1
				when _AU_ENC_I24 then
					t1 = at.SampleFormat.I24_BE
					mem64[stack + frame.wire_fmt] = t1
					t1 = 1
					mem64[stack + frame.is_lossless] = t1
				when _AU_ENC_I32 then
					t1 = at.SampleFormat.I32_BE
					mem64[stack + frame.wire_fmt] = t1
					t1 = 1
					mem64[stack + frame.is_lossless] = t1
				when _AU_ENC_F32 then
					t1 = at.SampleFormat.F32_BE
					mem64[stack + frame.wire_fmt] = t1
					t1 = 1
					mem64[stack + frame.is_lossless] = t1
				when _AU_ENC_F64 then
					t1 = at.SampleFormat.F64_BE
					mem64[stack + frame.wire_fmt] = t1
					t1 = 1
					mem64[stack + frame.is_lossless] = t1
				when _AU_ENC_ALAW then
					t1 = at.SampleFormat.ALAW
					mem64[stack + frame.wire_fmt] = t1
				else
					res = at.Status.UNSUPPORTED
					goto .done
			end

			// Initialize AudioFormat in dec.info.format
			a0 = sv_dec
			a0 += AuDecoder.info
			a1 = mem64[stack + frame.srate]
			a2 = mem64[stack + frame.chans]
			a3 = mem64[stack + frame.wire_fmt]
			invoke pcm.format_init
			if res ~= at.Status.OK then
				res = at.Status.OVERFLOW
				goto .done
			end

			// Scratch buffer must hold at least one full frame
			t0:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			if sv_slen <u t0 then
				res = at.Status.BUFFER
				goto .done
			end

			// Skip annotation metadata between byte 24 and data_offset
			t0 = mem64[stack + frame.data_offset]
			if t0 >u _AU_HEADER_MIN then
				a0 = sv_src
				a1 = t0
				a1 -= _AU_HEADER_MIN
				invoke astream.source_skip
				if res ~= at.Status.OK then
					goto .done
				end
			end

			// Populate StreamInfo metadata & flags
			t0 = at.CodecId.AU
			mem32[sv_dec + AuDecoder.info + at.StreamInfo.codec] = t0:32

			t0 = at.StreamFlags.BIG_ENDIAN
			t1 = mem64[sv_src + at.ByteSource.seek]
			if t1 ~= 0 then
				t0 |= at.StreamFlags.SEEKABLE
			end
			t1 = mem64[stack + frame.is_lossless]
			if t1 ~= 0 then
				t0 |= at.StreamFlags.LOSSLESS
			end

			a0 = mem64[stack + frame.data_size]
			movi @t1, _AU_UNKNOWN_SIZE
			if a0:32 == t1:32 then
				t0 |= at.StreamFlags.LIVE
				mem32[sv_dec + AuDecoder.info + at.StreamInfo.flags] = t0:32
				t1 = 0
				mem64[sv_dec + AuDecoder.info + at.StreamInfo.total_frames] = t1
				mem64[sv_dec + AuDecoder.data_size] = t1
				t1 = 1
				mem32[sv_dec + AuDecoder.unknown_len] = t1:32
			else
				mem32[sv_dec + AuDecoder.info + at.StreamInfo.flags] = t0:32
				mem64[sv_dec + AuDecoder.data_size] = a0
				t1 = 0
				mem32[sv_dec + AuDecoder.unknown_len] = t1:32
				a1:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
				invoke _udiv64
				mem64[sv_dec + AuDecoder.info + at.StreamInfo.total_frames] = res
			end

			t0 = 0
			mem64[sv_dec + AuDecoder.info + at.StreamInfo.loop_start] = t0
			mem64[sv_dec + AuDecoder.info + at.StreamInfo.loop_end] = t0
			mem32[sv_dec + AuDecoder.info + at.StreamInfo.pre_skip] = t0:32

			// bitrate_bps = min(sample_rate * frame_bytes * 8, 0xFFFFFFFF)
			t0 = mem64[stack + frame.srate]
			t1:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			t0 *= t1
			t0 <<= 3
			t1 = t0
			t1 >>= 32
			if t1 ~= 0 then
				movi @t0, 0xFFFFFFFF
			end
			mem32[sv_dec + AuDecoder.info + at.StreamInfo.bitrate_bps] = t0:32

			// Store decoder state
			mem64[sv_dec + AuDecoder.src] = sv_src
			mem64[sv_dec + AuDecoder.scratch] = sv_sbuf
			mem64[sv_dec + AuDecoder.scratch_len] = sv_slen
			t0 = mem64[stack + frame.base_off]
			t1 = mem64[stack + frame.data_offset]
			t0 += t1
			mem64[sv_dec + AuDecoder.data_off] = t0
			t0 = 0
			mem64[sv_dec + AuDecoder.cur_frame] = t0
			t0 = mem64[stack + frame.is_s8]
			mem32[sv_dec + AuDecoder.is_s8] = t0:32
			t0 = 1
			mem32[sv_dec + AuDecoder.opened] = t0:32
			t0 = 0
			mem32[sv_dec + AuDecoder._pad] = t0:32

			// Copy StreamInfo to caller if requested (64 bytes = 8 x u64)
			if sv_out ~= 0 then
				t0 = 0
				while t0 <u at.StreamInfo.SIZE do
					a0 = sv_dec
					a0 += AuDecoder.info
					a0 += t0
					t1 = mem64[a0]
					a1 = sv_out
					a1 += t0
					mem64[a1] = t1
					t0 += 8
				end
			end

			res = at.Status.OK
			.done:
		end
		ret
	end

// _read_frames(dec: *AuDecoder, dst: ptr, max_frames: u32, out_is_i16: u32) -> isize
align 16
_read_frames:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_i16 @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AuDecoder.opened]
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(desc: u8[48], fbytes: u64, cap_frames: u64, want_bytes: u64, got_bytes: u64, got_frames: u64), align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_done = 0
			sv_i16:32 = a3:32

			t0:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			mem64[stack + frame.fbytes] = t0

			// Clamp requested frames to remaining known length (unless live/unknown)
			t1:32 = mem32[sv_dec + AuDecoder.unknown_len]
			if t1:32 == 0 then
				a0 = mem64[sv_dec + AuDecoder.info + at.StreamInfo.total_frames]
				a1 = mem64[sv_dec + AuDecoder.cur_frame]
				if a1 >=u a0 then
					res = 0
					goto .done
				end
				a0 -= a1
				if sv_rem >u a0 then
					sv_rem = a0
				end
			end

			// Compute max frames per scratch chunk
			a0 = mem64[sv_dec + AuDecoder.scratch_len]
			a1 = mem64[stack + frame.fbytes]
			invoke _udiv64
			if res == 0 then
				res = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.cap_frames] = res

			while sv_rem >u 0 do
				t0 = mem64[stack + frame.cap_frames]
				if sv_rem <u t0 then
					t0 = sv_rem
				end
				t1 = mem64[stack + frame.fbytes]
				t0 *= t1
				mem64[stack + frame.want_bytes] = t0

				// Read up to want_bytes from ByteSource into scratch
				t1 = 0
				mem64[stack + frame.got_bytes] = t1
				while t1 <u t0 do
					a0 = mem64[sv_dec + AuDecoder.src]
					a1 = mem64[sv_dec + AuDecoder.scratch]
					a1 += t1
					a2 = t0
					a2 -= t1
					invoke astream.source_read
					if res <s 0 then
						if sv_done >u 0 then
							res = sv_done
						end
						goto .done
					end
					if res == 0 then
						break
					end
					t1 = mem64[stack + frame.got_bytes]
					t1 += res
					t0 = mem64[stack + frame.want_bytes]
					if t1 >u t0 then
						t1 = t0
					end
					mem64[stack + frame.got_bytes] = t1
				end

				// Convert complete frames read
				a0 = mem64[stack + frame.got_bytes]
				a1 = mem64[stack + frame.fbytes]
				invoke _udiv64
				if res == 0 then
					break
				end
				mem64[stack + frame.got_frames] = res

				// samples = got_frames * channels
				t0:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
				t0 *= res

				// If encoding == 2 (signed 8-bit linear PCM), bias i8 -> u8 via XOR 0x80
				t1:32 = mem32[sv_dec + AuDecoder.is_s8]
				if t1:32 ~= 0 then
					a0 = mem64[sv_dec + AuDecoder.scratch]
					a1 = t0
					while a1 >u 0 do
						t1 = mem8[a0]
						t1 ^= 0x80
						mem8[a0] = t1
						a0 += 1
						a1 -= 1
					end
				end

				if sv_i16 == 0 then
					a0 = sv_dst
					a1 = mem64[sv_dec + AuDecoder.scratch]
					a2 = t0
					a3:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.format]
					invoke pcm.to_f32
					if res ~= at.Status.OK then
						if sv_done >u 0 then
							res = sv_done
						end
						goto .done
					end
					t0 = mem64[stack + frame.got_frames]
					t1:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
					t1 *= t0
					t1 <<= 2
					sv_dst += t1
				else
					addr_stack @a0, frame.desc
					t1 = mem64[sv_dec + AuDecoder.scratch]
					mem64[a0 + at.ConvertDesc.src] = t1
					mem64[a0 + at.ConvertDesc.dst] = sv_dst
					mem64[a0 + at.ConvertDesc.samples] = t0
					t1:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.format]
					mem32[a0 + at.ConvertDesc.src_fmt] = t1:32
					t1 = at.SampleFormat.I16
					mem32[a0 + at.ConvertDesc.dst_fmt] = t1:32
					t1 = 0
					mem32[a0 + at.ConvertDesc.dither] = t1:32
					mem32[a0 + at.ConvertDesc._pad] = t1:32
					mem64[a0 + at.ConvertDesc.rng_state] = t1
					invoke pcm.convert
					if res ~= at.Status.OK then
						if sv_done >u 0 then
							res = sv_done
						end
						goto .done
					end
					t0 = mem64[stack + frame.got_frames]
					t1:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
					t1 *= t0
					t1 <<= 1
					sv_dst += t1
				end

				t0 = mem64[stack + frame.got_frames]
				sv_done += t0
				sv_rem -= t0
				t1 = mem64[sv_dec + AuDecoder.cur_frame]
				t1 += t0
				mem64[sv_dec + AuDecoder.cur_frame] = t1

				// Stop if source hit EOF mid-chunk
				t0 = mem64[stack + frame.got_bytes]
				t1 = mem64[stack + frame.want_bytes]
				if t0 <u t1 then
					break
				end
			end

			res = sv_done
			.done:
		end
		ret
	end

// read_f32(dec: *AuDecoder, dst: *f32, max_frames: u32) -> isize
align 16
read_f32:
	do
		let a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 0
			invoke _read_frames
		end
		ret
	end

// read_i16(dec: *AuDecoder, dst: *i16, max_frames: u32) -> isize
align 16
read_i16:
	do
		let a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 1
			invoke _read_frames
		end
		ret
	end

// seek(dec: *AuDecoder, frame_idx: u64) -> i32
align 16
seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, lo @ abi.ret0, hi @ abi.ret1
		let sv_dec @ abi.s0, sv_fidx @ abi.s1

		if a0 == 0 then
			lo = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AuDecoder.opened]
		if t0:32 == 0 then
			lo = at.Status.INVALID
			ret
		end
		t0 = mem64[a0 + AuDecoder.src]
		if t0 == 0 then
			lo = at.Status.INVALID
			ret
		end
		t1 = mem64[t0 + at.ByteSource.seek]
		if t1 == 0 then
			lo = at.Status.UNSUPPORTED
			ret
		end

		t1:32 = mem32[a0 + AuDecoder.unknown_len]
		if t1:32 == 0 then
			t1 = mem64[a0 + AuDecoder.info + at.StreamInfo.total_frames]
			if a1 >u t1 then
				lo = at.Status.SEEK
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_dec = a0
			sv_fidx = a1

			// Checked 64x64 -> 128-bit multiply: byte_delta = frame_idx * frame_bytes
			t0 = sv_fidx
			t1:32 = mem32[sv_dec + AuDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			if_arch aarch64
				mul @lo, @t0, @t1
				umulh @hi, @t0, @t1
			elseif_arch x86_64
				mov @lo, @t0
				mul @t1
			end
			if hi ~= 0 then
				lo = at.Status.SEEK
				goto .done
			end

			t0 = mem64[sv_dec + AuDecoder.data_off]
			lo += t0
			if lo <u t0 then
				lo = at.Status.SEEK
				goto .done
			end
			if lo <s 0 then
				lo = at.Status.SEEK
				goto .done
			end

			a1 = lo
			a0 = mem64[sv_dec + AuDecoder.src]
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if lo <s 0 then
				goto .done
			end

			mem64[sv_dec + AuDecoder.cur_frame] = sv_fidx
			lo = at.Status.OK
			.done:
		end
		ret
	end

// reset(dec: *AuDecoder) -> i32
align 16
reset:
	do
		let a1 @ abi.arg1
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
		let ops @ abi.arg0, t0 @ abi.t0
		if ops == 0 then
			ret
		end
		t0 = at.CodecId.AU
		mem32[ops + at.DecoderOps.codec_id] = t0:32
		t0 = 0
		mem32[ops + at.DecoderOps._pad] = t0:32
		addr.near @t0, probe
		mem64[ops + at.DecoderOps.probe] = t0
		addr.near @t0, query_scratch
		mem64[ops + at.DecoderOps.query_scratch] = t0
		addr.near @t0, open
		mem64[ops + at.DecoderOps.open] = t0
		addr.near @t0, read_f32
		mem64[ops + at.DecoderOps.read_f32] = t0
		addr.near @t0, read_i16
		mem64[ops + at.DecoderOps.read_i16] = t0
		addr.near @t0, seek
		mem64[ops + at.DecoderOps.seek] = t0
		addr.near @t0, reset
		mem64[ops + at.DecoderOps.reset] = t0
		ret
	end

// ============================================================================
// Encoder Implementation
// ============================================================================

// enc_query_scratch(cfg: *const at.EncoderConfig) -> usize
align 16
enc_query_scratch:
	do
		let cfg @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
		t0 = _AU_SCRATCH_DEF
		if cfg ~= 0 then
			res:32 = mem32[cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			if res >u t0 then
				ret
			end
		end
		res = t0
		ret
	end

// enc_open(enc: *AuEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice) -> i32
align 16
enc_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let sv_enc @ abi.s0, sv_sink @ abi.s1, sv_cfg @ abi.s2
		let sv_sbuf @ abi.s3, sv_slen @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0 = 0
		mem32[a0 + AuEncoder.opened] = t0:32
		mem32[a0 + AuEncoder.finished] = t0:32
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[24], srate: u64, chans: u64, au_enc: u64, wire_fmt: u64, hdr_off: u64), align 16
			sv_enc = a0
			sv_sink = a1
			sv_cfg = a2
			sv_sbuf = mem64[a3 + at.ScratchSlice.buf]
			sv_slen = mem64[a3 + at.ScratchSlice.len]

			if sv_sbuf == 0 then
				res = at.Status.BUFFER
				goto .done
			end
			if sv_slen == 0 then
				res = at.Status.BUFFER
				goto .done
			end

			t0:32 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			mem64[stack + frame.srate] = t0

			t0:32 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			mem64[stack + frame.chans] = t0

			// Map requested SampleFormat -> (.au encoding ID, big-endian wire SampleFormat)
			t0:32 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.format]
			match t0
				when at.SampleFormat.I16, at.SampleFormat.I16_BE then
					t1 = _AU_ENC_I16
					mem64[stack + frame.au_enc] = t1
					t1 = at.SampleFormat.I16_BE
					mem64[stack + frame.wire_fmt] = t1
				when at.SampleFormat.I24, at.SampleFormat.I24_BE then
					t1 = _AU_ENC_I24
					mem64[stack + frame.au_enc] = t1
					t1 = at.SampleFormat.I24_BE
					mem64[stack + frame.wire_fmt] = t1
				when at.SampleFormat.I32, at.SampleFormat.I32_BE then
					t1 = _AU_ENC_I32
					mem64[stack + frame.au_enc] = t1
					t1 = at.SampleFormat.I32_BE
					mem64[stack + frame.wire_fmt] = t1
				when at.SampleFormat.F32, at.SampleFormat.F32_BE then
					t1 = _AU_ENC_F32
					mem64[stack + frame.au_enc] = t1
					t1 = at.SampleFormat.F32_BE
					mem64[stack + frame.wire_fmt] = t1
				when at.SampleFormat.F64, at.SampleFormat.F64_BE then
					t1 = _AU_ENC_F64
					mem64[stack + frame.au_enc] = t1
					t1 = at.SampleFormat.F64_BE
					mem64[stack + frame.wire_fmt] = t1
				when at.SampleFormat.MULAW then
					t1 = _AU_ENC_MULAW
					mem64[stack + frame.au_enc] = t1
					t1 = at.SampleFormat.MULAW
					mem64[stack + frame.wire_fmt] = t1
				when at.SampleFormat.ALAW then
					t1 = _AU_ENC_ALAW
					mem64[stack + frame.au_enc] = t1
					t1 = at.SampleFormat.ALAW
					mem64[stack + frame.wire_fmt] = t1
				else
					res = at.Status.UNSUPPORTED
					goto .done
			end

			// Copy EncoderConfig into enc.cfg (40 bytes = 5 x u64)
			t0 = 0
			while t0 <u at.EncoderConfig.SIZE do
				a0 = sv_cfg
				a0 += t0
				t1 = mem64[a0]
				a1 = sv_enc
				a1 += AuEncoder.cfg
				a1 += t0
				mem64[a1] = t1
				t0 += 8
			end

			// Canonicalize enc.cfg.format via pcm.format_init
			a0 = sv_enc
			a0 += AuEncoder.cfg
			a1 = mem64[stack + frame.srate]
			a2 = mem64[stack + frame.chans]
			a3 = mem64[stack + frame.wire_fmt]
			invoke pcm.format_init
			if res ~= at.Status.OK then
				res = at.Status.OVERFLOW
				goto .done
			end
			t0 = at.CodecId.AU
			mem32[sv_enc + AuEncoder.cfg + at.EncoderConfig.codec] = t0:32

			// Scratch buffer must hold at least one full wire frame
			t0:32 = mem32[sv_enc + AuEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			if sv_slen <u t0 then
				res = at.Status.BUFFER
				goto .done
			end

			// Record initial header offset if sink supports tell
			t0 = 0
			mem64[stack + frame.hdr_off] = t0
			t1 = mem64[sv_sink + at.ByteSink.tell]
			if t1 ~= 0 then
				a0 = sv_sink
				invoke astream.sink_tell
				if res >=s 0 then
					mem64[stack + frame.hdr_off] = res
				end
			end

			// Build 24-byte big-endian .snd header with data_size = 0xFFFFFFFF initially
			addr_stack @a0, frame.hdr
			movi @a1, _AU_MAGIC
			invoke _write_be32

			addr_stack @a0, frame.hdr
			a0 += 4
			a1 = _AU_HEADER_MIN
			invoke _write_be32

			addr_stack @a0, frame.hdr
			a0 += 8
			movi @a1, _AU_UNKNOWN_SIZE
			invoke _write_be32

			addr_stack @a0, frame.hdr
			a0 += 12
			a1 = mem64[stack + frame.au_enc]
			invoke _write_be32

			addr_stack @a0, frame.hdr
			a0 += 16
			a1 = mem64[stack + frame.srate]
			invoke _write_be32

			addr_stack @a0, frame.hdr
			a0 += 20
			a1 = mem64[stack + frame.chans]
			invoke _write_be32

			// Write 24-byte header to sink
			a0 = sv_sink
			addr_stack @a1, frame.hdr
			a2 = _AU_HEADER_MIN
			invoke astream.sink_write_all
			if res ~= at.Status.OK then
				goto .done
			end

			// Populate encoder state
			mem64[sv_enc + AuEncoder.sink] = sv_sink
			mem64[sv_enc + AuEncoder.scratch] = sv_sbuf
			mem64[sv_enc + AuEncoder.scratch_len] = sv_slen
			t0 = mem64[stack + frame.hdr_off]
			mem64[sv_enc + AuEncoder.header_off] = t0
			t0 = 0
			mem64[sv_enc + AuEncoder.data_bytes] = t0
			mem64[sv_enc + AuEncoder.frames_written] = t0
			t0 = mem64[stack + frame.au_enc]
			mem32[sv_enc + AuEncoder.au_enc] = t0:32
			t0 = mem64[stack + frame.wire_fmt]
			mem32[sv_enc + AuEncoder.wire_fmt] = t0:32
			t0 = 1
			mem32[sv_enc + AuEncoder.opened] = t0:32
			t0 = 0
			mem32[sv_enc + AuEncoder.finished] = t0:32

			res = at.Status.OK
			.done:
		end
		ret
	end

// _enc_write_frames(enc: *AuEncoder, src: ptr, frames: u32, src_is_i16: u32) -> isize
align 16
_enc_write_frames:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let sv_enc @ abi.s0, sv_src @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_i16 @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AuEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AuEncoder.finished]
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(desc: u8[48], fbytes: u64, cap_frames: u64, chunk: u64, out_bytes: u64), align 16
			sv_enc = a0
			sv_src = a1
			sv_rem = a2
			sv_done = 0
			sv_i16:32 = a3:32

			t0:32 = mem32[sv_enc + AuEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .done
			end
			mem64[stack + frame.fbytes] = t0

			a0 = mem64[sv_enc + AuEncoder.scratch_len]
			a1 = t0
			invoke _udiv64
			if res == 0 then
				res = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.cap_frames] = res

			while sv_rem >u 0 do
				t0 = mem64[stack + frame.cap_frames]
				if sv_rem <u t0 then
					t0 = sv_rem
				end
				mem64[stack + frame.chunk] = t0

				t1 = mem64[stack + frame.fbytes]
				t1 *= t0
				mem64[stack + frame.out_bytes] = t1

				t1:32 = mem32[sv_enc + AuEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				t1 *= t0

				if sv_i16 == 0 then
					a0 = mem64[sv_enc + AuEncoder.scratch]
					a1 = sv_src
					a2 = t1
					a3:32 = mem32[sv_enc + AuEncoder.wire_fmt]
					invoke pcm.from_f32
					if res ~= at.Status.OK then
						if sv_done >u 0 then
							res = sv_done
						end
						goto .done
					end
				else
					addr_stack @a0, frame.desc
					mem64[a0 + at.ConvertDesc.src] = sv_src
					t0 = mem64[sv_enc + AuEncoder.scratch]
					mem64[a0 + at.ConvertDesc.dst] = t0
					mem64[a0 + at.ConvertDesc.samples] = t1
					t0 = at.SampleFormat.I16
					mem32[a0 + at.ConvertDesc.src_fmt] = t0:32
					t0:32 = mem32[sv_enc + AuEncoder.wire_fmt]
					mem32[a0 + at.ConvertDesc.dst_fmt] = t0:32
					t0 = 0
					mem32[a0 + at.ConvertDesc.dither] = t0:32
					mem32[a0 + at.ConvertDesc._pad] = t0:32
					mem64[a0 + at.ConvertDesc.rng_state] = t0
					invoke pcm.convert
					if res ~= at.Status.OK then
						if sv_done >u 0 then
							res = sv_done
						end
						goto .done
					end
				end

				a0 = mem64[sv_enc + AuEncoder.sink]
				a1 = mem64[sv_enc + AuEncoder.scratch]
				a2 = mem64[stack + frame.out_bytes]
				invoke astream.sink_write_all
				if res ~= at.Status.OK then
					if sv_done >u 0 then
						res = sv_done
					end
					goto .done
				end

				t0 = mem64[stack + frame.chunk]
				t1:32 = mem32[sv_enc + AuEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				t1 *= t0
				if sv_i16 == 0 then
					t1 <<= 2
				else
					t1 <<= 1
				end
				sv_src += t1

				sv_done += t0
				sv_rem -= t0
				t1 = mem64[sv_enc + AuEncoder.frames_written]
				t1 += t0
				mem64[sv_enc + AuEncoder.frames_written] = t1
				t0 = mem64[stack + frame.out_bytes]
				t1 = mem64[sv_enc + AuEncoder.data_bytes]
				t1 += t0
				mem64[sv_enc + AuEncoder.data_bytes] = t1
			end

			res = sv_done
			.done:
		end
		ret
	end

// enc_write_f32(enc: *AuEncoder, src: *const f32, frames: u32) -> isize
align 16
enc_write_f32:
	do
		let a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 0
			invoke _enc_write_frames
		end
		ret
	end

// enc_write_i16(enc: *AuEncoder, src: *const i16, frames: u32) -> isize
align 16
enc_write_i16:
	do
		let a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 1
			invoke _enc_write_frames
		end
		ret
	end

// enc_finish(enc: *AuEncoder) -> i32
align 16
enc_finish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let sv_enc @ abi.s0, sv_sink @ abi.s1

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AuEncoder.opened]
		if t0:32 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a0 + AuEncoder.finished]
		if t0:32 ~= 0 then
			res = at.Status.OK
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(patch_buf: u8[8]), align 16
			sv_enc = a0
			sv_sink = mem64[sv_enc + AuEncoder.sink]
			t0 = 1
			mem32[sv_enc + AuEncoder.finished] = t0:32

			// Patch data_size at header_off + 8 if sink is seekable
			t0 = mem64[sv_sink + at.ByteSink.seek]
			if t0 ~= 0 then
				a1 = mem64[sv_enc + AuEncoder.data_bytes]
				movi @t1, _AU_UNKNOWN_SIZE
				if a1 >u t1 then
					a1 = t1
				end
				addr_stack @a0, frame.patch_buf
				invoke _write_be32

				a0 = sv_sink
				a1 = mem64[sv_enc + AuEncoder.header_off]
				a1 += 8
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if res >=s 0 then
					a0 = sv_sink
					addr_stack @a1, frame.patch_buf
					a2 = 4
					invoke astream.sink_write_all
					if res ~= at.Status.OK then
						goto .done
					end

					// Restore sink position to end of audio payload
					a0 = sv_sink
					a1 = mem64[sv_enc + AuEncoder.header_off]
					a1 += _AU_HEADER_MIN
					t0 = mem64[sv_enc + AuEncoder.data_bytes]
					a1 += t0
					a2 = at.SeekWhence.SET
					invoke astream.sink_seek
				end
			end

			// Flush sink if callback is provided
			t0 = mem64[sv_sink + at.ByteSink.flush]
			if t0 ~= 0 then
				a0 = mem64[sv_sink + at.ByteSink.ctx]
				invoke_ind @t0 // advise:contract astream.cb_io_1
				if res <s 0 then
					goto .done
				end
			end

			res = at.Status.OK
			.done:
		end
		ret
	end

// fill_encoder_ops(out_ops: *at.EncoderOps)
align 16
fill_encoder_ops:
	do
		let ops @ abi.arg0, t0 @ abi.t0
		if ops == 0 then
			ret
		end
		t0 = at.CodecId.AU
		mem32[ops + at.EncoderOps.codec_id] = t0:32
		t0 = 0
		mem32[ops + at.EncoderOps._pad] = t0:32
		addr.near @t0, enc_query_scratch
		mem64[ops + at.EncoderOps.query_scratch] = t0
		addr.near @t0, enc_open
		mem64[ops + at.EncoderOps.open] = t0
		addr.near @t0, enc_write_f32
		mem64[ops + at.EncoderOps.write_f32] = t0
		addr.near @t0, enc_write_i16
		mem64[ops + at.EncoderOps.write_i16] = t0
		addr.near @t0, enc_finish
		mem64[ops + at.EncoderOps.finish] = t0
		ret
	end

end
