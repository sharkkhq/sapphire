// std/audio/wav_io.asm — Layer 1: Freestanding Streaming WAV / RF64 Decoder & Encoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/{types,stream,pcm,adpcm}.asm (0 bytes on import, zero OS imports, zero syscalls).
// Regions: rodata (align=16), text (align=16).
// Pin-safe: never touches abi.s5, r15, x28, or x18. All routines take <= 4 GP arguments.

module_version 1, 0, 0

import "types.asm" as at
import "stream.asm" as astream
import "pcm.asm" as pcm
import "adpcm.asm" as adpcm

// ============================================================================
// Constants
// ============================================================================

_FOURCC_RIFF = 0x46464952
_FOURCC_RF64 = 0x34364652
_FOURCC_WAVE = 0x45564157
_FOURCC_DS64 = 0x34367364
_FOURCC_FMT  = 0x20746D66
_FOURCC_DATA = 0x61746164
_FOURCC_SMPL = 0x6C706D73
_FOURCC_FACT = 0x74636166

_FMT_PCM        = 0x0001
_FMT_MS_ADPCM   = 0x0002
_FMT_IEEE_FLOAT = 0x0003
_FMT_ALAW       = 0x0006
_FMT_MULAW      = 0x0007
_FMT_IMA_ADPCM  = 0x0011
_FMT_EXTENSIBLE = 0xFFFE

_U32_MAX        = 0xFFFFFFFF
_MIN_SCRATCH    = 4096
_ENC_FLAG_RF64  = 1

// ============================================================================
// Caller-Owned State Structs
// ============================================================================

struct WavDecoder, layout=c
	src:             ptr
	scratch:         ptr
	scratch_len:     usize
	info:            at.StreamInfo
	data_off:        u64
	data_size:       u64
	cur_frame:       u64
	bytes_read:      u64
	fmt_tag:         u32
	block_align:     u32
	samples_per_blk: u32
	adpcm_pos:       u32
	adpcm_len:       u32
	is_rf64:         u32
	opened:          u32
	_pad:            u32
	_reserved:       u64
end

assert WavDecoder.SIZE == 160
assert WavDecoder.ALIGN == 8
assert WavDecoder.src == 0
assert WavDecoder.scratch == 8
assert WavDecoder.scratch_len == 16
assert WavDecoder.info == 24
assert WavDecoder.data_off == 88
assert WavDecoder.data_size == 96
assert WavDecoder.cur_frame == 104
assert WavDecoder.bytes_read == 112
assert WavDecoder.fmt_tag == 120
assert WavDecoder.block_align == 124
assert WavDecoder.samples_per_blk == 128
assert WavDecoder.adpcm_pos == 132
assert WavDecoder.adpcm_len == 136
assert WavDecoder.is_rf64 == 140
assert WavDecoder.opened == 144

struct WavEncoder, layout=c
	sink:           ptr
	scratch:        ptr
	scratch_len:    usize
	cfg:            at.EncoderConfig
	header_off:     u64
	data_bytes:     u64
	frames_written: u64
	data_size_off:  u64
	fmt_tag:        u32
	is_rf64:        u32
	is_extensible:  u32
	opened:         u32
	finished:       u32
	_pad:           u32
	_reserved:      u64
end

assert WavEncoder.SIZE == 128
assert WavEncoder.ALIGN == 8
assert WavEncoder.sink == 0
assert WavEncoder.scratch == 8
assert WavEncoder.scratch_len == 16
assert WavEncoder.cfg == 24
assert WavEncoder.header_off == 64
assert WavEncoder.data_bytes == 72
assert WavEncoder.frames_written == 80
assert WavEncoder.data_size_off == 88
assert WavEncoder.fmt_tag == 96
assert WavEncoder.is_rf64 == 100
assert WavEncoder.is_extensible == 104
assert WavEncoder.opened == 108
assert WavEncoder.finished == 112

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _udivmod
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _zero_qwords
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _adpcm_scratch_offsets
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _decode_adpcm_block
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
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function open(dec: *WavDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function read_f32(dec: *WavDecoder, dst: *f32, max_frames: u32): isize
contract read_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_i16(dec: *WavDecoder, dst: *i16, max_frames: u32): isize
contract read_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function seek(dec: *WavDecoder, frame_idx: u64): i32
contract seek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function reset(dec: *WavDecoder): i32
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
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function enc_open(enc: *WavEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice): i32
contract enc_open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_f32(enc: *WavEncoder, src: *const f32, frames: u32): isize
contract enc_write_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_i16(enc: *WavEncoder, src: *const i16, frames: u32): isize
contract enc_write_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_finish(enc: *WavEncoder): i32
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
// Read-Only Data Tables
// ============================================================================

region rodata, align=16

// KSDATAFORMAT_SUBTYPE_PCM: 01 00 00 00 00 00 10 00 80 00 00 AA 00 38 9B 71
_guid_pcm:
	byte 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00
	byte 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71

	// KSDATAFORMAT_SUBTYPE_IEEE_FLOAT: 03 00 00 00 00 00 10 00 80 00 00 AA 00 38 9B 71
_guid_ieee_float:
	byte 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00
	byte 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71

end

// ============================================================================
// Region: text (Layer 1 freestanding implementation)
// ============================================================================

region text, align=16

// _udivmod(arg0=a, arg1=b) -> ret0=quotient, ret1=remainder (b > 0)
_udivmod:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0, rem @ abi.ret1
		let tmp @ abi.t0, t1 @ abi.t1

		if_arch aarch64
			mov @t1, @a
			mov @tmp, @b
			udiv @q, @t1, @tmp
			msub @rem, @q, @tmp, @t1
		elseif_arch x86_64
			mov @tmp, @b
			mov rax, @a
			xor edx, edx
			div @tmp
		end
		ret
	end

// _zero_qwords(arg0=ptr, arg1=qword_count)
_zero_qwords:
	do
		let dst @ abi.arg0, cnt @ abi.arg1
		let idx @ abi.t0, zval @ abi.t1

		idx = 0
		zval = 0
		while cnt >u 0 do
			mem64[dst + idx] = zval
			idx += 8
			cnt -= 1
		end
		ret
	end

// _adpcm_scratch_offsets(arg0=dec) -> ret0=pcm_off, ret1=states_off (0 if unused)
_adpcm_scratch_offsets:
	do
		let dec @ abi.arg0
		let r_pcm @ abi.ret0, r_st @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = mem32[dec + WavDecoder.block_align]
		t0 += 7
		t0 &= -8
		r_st = 0

		t1 = mem32[dec + WavDecoder.fmt_tag]
		if t1 == _FMT_IMA_ADPCM then
			t1 = mem32[dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			if t1 >u 8 then
				r_st = t0
				t1 <<= 3
				t0 += t1
			end
		end
		r_pcm = t0
		ret
	end

// _decode_adpcm_block(arg0=dec) -> ret0=decoded_frames (>0), 0 on EOF, or negative Status
_decode_adpcm_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_dec @ abi.s0, s_pcm_off @ abi.s1, s_st_off @ abi.s2, s_blk @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ima_desc: adpcm.ImaBlockDesc, ms_desc: adpcm.MsBlockDesc), align 16
			s_dec = a0
			s_blk = mem32[s_dec + WavDecoder.block_align]

			// Check remaining bytes in data chunk
			t0 = mem64[s_dec + WavDecoder.bytes_read]
			t1 = mem64[s_dec + WavDecoder.data_size]
			if t0 >=u t1 then
				r0 = 0
				goto .done
			end
			t1 -= t0
			if t1 <u s_blk then
				r0 = 0
				goto .done
			end

			// Compute scratch layout
			a0 = s_dec
			invoke _adpcm_scratch_offsets
			s_pcm_off = r0
			s_st_off = r1

			// Read one raw block into scratch[0..s_blk)
			a0 = mem64[s_dec + WavDecoder.src]
			a1 = mem64[s_dec + WavDecoder.scratch]
			a2 = s_blk
			invoke astream.source_read_exact
			if r0 <s 0 then
				t0 = at.Status.EOF
				if r0 == t0 then
					r0 = 0
				end
				goto .done
			end

			t0 = mem64[s_dec + WavDecoder.bytes_read]
			t0 += s_blk
			mem64[s_dec + WavDecoder.bytes_read] = t0

			t0 = mem32[s_dec + WavDecoder.fmt_tag]
			if t0 == _FMT_IMA_ADPCM then
				t0 = mem64[s_dec + WavDecoder.scratch]
				mem64[stack + frame.ima_desc + adpcm.ImaBlockDesc.src] = t0
				mem64[stack + frame.ima_desc + adpcm.ImaBlockDesc.src_len] = s_blk
				t1 = t0
				t1 += s_pcm_off
				mem64[stack + frame.ima_desc + adpcm.ImaBlockDesc.dst] = t1
				t1 = mem32[s_dec + WavDecoder.samples_per_blk]
				mem64[stack + frame.ima_desc + adpcm.ImaBlockDesc.dst_cap] = t1
				t1 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
				mem32[stack + frame.ima_desc + adpcm.ImaBlockDesc.channels] = t1
				mem32[stack + frame.ima_desc + adpcm.ImaBlockDesc.block_align] = s_blk
				if s_st_off ~= 0 then
					t1 = t0
					t1 += s_st_off
					mem64[stack + frame.ima_desc + adpcm.ImaBlockDesc.states] = t1
				else
					t1 = 0
					mem64[stack + frame.ima_desc + adpcm.ImaBlockDesc.states] = t1
				end
				addr_stack @a0, frame.ima_desc
				invoke adpcm.ima_decode_block
			else
				t0 = mem64[s_dec + WavDecoder.scratch]
				mem64[stack + frame.ms_desc + adpcm.MsBlockDesc.src] = t0
				mem64[stack + frame.ms_desc + adpcm.MsBlockDesc.src_len] = s_blk
				t1 = t0
				t1 += s_pcm_off
				mem64[stack + frame.ms_desc + adpcm.MsBlockDesc.dst] = t1
				t1 = mem32[s_dec + WavDecoder.samples_per_blk]
				mem64[stack + frame.ms_desc + adpcm.MsBlockDesc.dst_cap] = t1
				t1 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
				mem32[stack + frame.ms_desc + adpcm.MsBlockDesc.channels] = t1
				t1 = 0
				mem32[stack + frame.ms_desc + adpcm.MsBlockDesc._pad] = t1
				addr_stack @a0, frame.ms_desc
				invoke adpcm.ms_decode_block
			end

			if r0 >s 0 then
				t0 = 0
				mem32[s_dec + WavDecoder.adpcm_pos] = t0
				mem32[s_dec + WavDecoder.adpcm_len] = r0
			end

			.done:
		end
		ret
	end

// ============================================================================
// Public Decoder Implementation
// ============================================================================

// probe(arg0=head, arg1=len) -> ret0=u32 (95 or 0)
probe:
	do
		let head @ abi.arg0, nlen @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		if head == 0 then
			r0 = 0
			ret
		end
		if nlen <u 12 then
			r0 = 0
			ret
		end
		t0 = mem32[head]
		movi @t1, _FOURCC_RIFF
		if t0 ~= t1 then
			movi @t1, _FOURCC_RF64
			if t0 ~= t1 then
				r0 = 0
				ret
			end
		end
		t0 = mem32[head + 8]
		movi @t1, _FOURCC_WAVE
		if t0 ~= t1 then
			r0 = 0
			ret
		end
		r0 = 95
		ret
	end

// query_scratch(arg0=info) -> ret0=usize
query_scratch:
	do
		let info @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		if info == 0 then
			r0 = _MIN_SCRATCH
			ret
		end
		t0 = mem32[info + at.StreamInfo.codec]
		if t0 == at.CodecId.IMA_ADPCM then
			t1 = mem32[info + at.StreamInfo.format + at.AudioFormat.channels]
			if t1 == 0 then
				t1 = 2
			end
			t1 <<= 12
			r0 = _MIN_SCRATCH
			t1 += r0
			if t1 >u r0 then
				r0 = t1
			end
			ret
		end
		if t0 == at.CodecId.MS_ADPCM then
			t1 = mem32[info + at.StreamInfo.format + at.AudioFormat.channels]
			if t1 == 0 then
				t1 = 2
			end
			t1 <<= 12
			r0 = _MIN_SCRATCH
			t1 += r0
			if t1 >u r0 then
				r0 = t1
			end
			ret
		end
		t0 = mem32[info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
		r0 = _MIN_SCRATCH
		if t0 >u r0 then
			r0 = t0
		end
		ret
	end

// open(arg0=dec, arg1=src, arg2=scratch, arg3=out_info) -> ret0=Status
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_dec @ abi.s0, s_src @ abi.s1, s_out @ abi.s2, s_pos @ abi.s3, s_flags @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[64], ds64_data: u64, ds64_samples: u64, fact_samples: u64, loop_start: u64, loop_end: u64, chunk_sz: u64, chunk_pad: u64, chunk_id: u64, sc_buf: u64, sc_len: u64, parsed_bits: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			s_dec = a0
			s_src = a1
			s_out = a3

			t0 = mem64[a2 + at.ScratchSlice.buf]
			t1 = mem64[a2 + at.ScratchSlice.len]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if t1 == 0 then
				r0 = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.sc_buf] = t0
			mem64[stack + frame.sc_len] = t1

			// Zero WavDecoder (160 bytes = 20 qwords)
			a0 = s_dec
			a1 = 20
			invoke _zero_qwords

			t0 = mem64[stack + frame.sc_buf]
			t1 = mem64[stack + frame.sc_len]
			mem64[s_dec + WavDecoder.src] = s_src
			mem64[s_dec + WavDecoder.scratch] = t0
			mem64[s_dec + WavDecoder.scratch_len] = t1

			// Initialize local parse state
			// parsed_bits: bit0=has_fmt, bit1=has_ds64, bit2=has_fact, bit3=has_loop, bit4=is_lossless
			t0 = 0
			mem64[stack + frame.ds64_data] = t0
			mem64[stack + frame.ds64_samples] = t0
			mem64[stack + frame.fact_samples] = t0
			mem64[stack + frame.loop_start] = t0
			mem64[stack + frame.loop_end] = t0
			mem64[stack + frame.parsed_bits] = t0

			// Read 12-byte RIFF/RF64 header
			a0 = s_src
			addr_stack @a1, frame.hdr
			a2 = 12
			invoke astream.source_read_exact
			if r0 <s 0 then
				t0 = at.Status.EOF
				if r0 == t0 then
					r0 = at.Status.CORRUPT
				end
				goto .done
			end

			t0 = mem32[stack + frame.hdr]
			movi @t1, _FOURCC_RIFF
			if t0 == t1 then
				t0 = 0
				mem32[s_dec + WavDecoder.is_rf64] = t0
			else
				movi @t1, _FOURCC_RF64
				if t0 == t1 then
					t0 = 1
					mem32[s_dec + WavDecoder.is_rf64] = t0
				else
					r0 = at.Status.CORRUPT
					goto .done
				end
			end

			t0 = mem32[stack + frame.hdr + 8]
			movi @t1, _FOURCC_WAVE
			if t0 ~= t1 then
				r0 = at.Status.CORRUPT
				goto .done
			end

			s_pos = 12

			// Sequential chunk scanning loop (works on non-seekable ByteRing)
			.chunk_loop:
			a0 = s_src
			addr_stack @a1, frame.hdr
			a2 = 8
			invoke astream.source_read_exact
			if r0 <s 0 then
				t0 = at.Status.EOF
				if r0 == t0 then
					r0 = at.Status.CORRUPT
				end
				goto .done
			end
			s_pos += 8

			t0 = mem32[stack + frame.hdr]
			t1 = mem32[stack + frame.hdr + 4]
			mem64[stack + frame.chunk_id] = t0
			mem64[stack + frame.chunk_sz] = t1
			t1 &= 1
			mem64[stack + frame.chunk_pad] = t1

			// ---- "data" chunk ----
			movi @t1, _FOURCC_DATA
			if t0 == t1 then
				t0 = mem64[stack + frame.parsed_bits]
				t0 &= 1
				if t0 == 0 then
					r0 = at.Status.CORRUPT
					goto .done
				end
				goto .found_data
			end

			// ---- "ds64" chunk ----
			movi @t1, _FOURCC_DS64
			if t0 == t1 then
				t0 = mem64[stack + frame.chunk_sz]
				if t0 <u 28 then
					r0 = at.Status.CORRUPT
					goto .done
				end
				a0 = s_src
				addr_stack @a1, frame.hdr
				a2 = 28
				invoke astream.source_read_exact
				if r0 <s 0 then
					t0 = at.Status.EOF
					if r0 == t0 then
						r0 = at.Status.CORRUPT
					end
					goto .done
				end
				t0 = mem64[stack + frame.hdr + 8]
				t1 = mem64[stack + frame.hdr + 16]
				mem64[stack + frame.ds64_data] = t0
				mem64[stack + frame.ds64_samples] = t1
				t0 = mem64[stack + frame.parsed_bits]
				t0 |= 2
				mem64[stack + frame.parsed_bits] = t0

				t0 = mem64[stack + frame.chunk_sz]
				t0 -= 28
				t1 = mem64[stack + frame.chunk_pad]
				t0 += t1
				if t0 >u 0 then
					a0 = s_src
					a1 = t0
					invoke astream.source_skip
					if r0 <s 0 then
						t0 = at.Status.EOF
						if r0 == t0 then
							r0 = at.Status.CORRUPT
						end
						goto .done
					end
				end
				t0 = mem64[stack + frame.chunk_sz]
				t1 = mem64[stack + frame.chunk_pad]
				s_pos += t0
				s_pos += t1
				goto .chunk_loop
			end

			// ---- "fmt " chunk ----
			movi @t1, _FOURCC_FMT
			if t0 == t1 then
				t0 = mem64[stack + frame.chunk_sz]
				if t0 <u 16 then
					r0 = at.Status.CORRUPT
					goto .done
				end
				a2 = t0
				if a2 >u 40 then
					a2 = 40
				end
				s_flags = a2
				a0 = s_src
				addr_stack @a1, frame.hdr
				invoke astream.source_read_exact
				if r0 <s 0 then
					t0 = at.Status.EOF
					if r0 == t0 then
						r0 = at.Status.CORRUPT
					end
					goto .done
				end

				// Skip remainder of fmt chunk + RIFF pad byte
				t0 = mem64[stack + frame.chunk_sz]
				t0 -= s_flags
				t1 = mem64[stack + frame.chunk_pad]
				t0 += t1
				if t0 >u 0 then
					a0 = s_src
					a1 = t0
					invoke astream.source_skip
					if r0 <s 0 then
						t0 = at.Status.EOF
						if r0 == t0 then
							r0 = at.Status.CORRUPT
						end
						goto .done
					end
				end
				t0 = mem64[stack + frame.chunk_sz]
				t1 = mem64[stack + frame.chunk_pad]
				s_pos += t0
				s_pos += t1

				// Parse fmt header fields
				a0 = mem16[stack + frame.hdr]
				a1 = mem16[stack + frame.hdr + 2]
				a2 = mem32[stack + frame.hdr + 4]
				if a1 == 0 then
					r0 = at.Status.CORRUPT
					goto .done
				end
				if a2 == 0 then
					r0 = at.Status.CORRUPT
					goto .done
				end

				mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.sample_rate] = a2
				mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels] = a1

				// Default channel mask
				t0 = 0
				if a1 == 1 then
					t0 = at.ChannelMask.MONO
				else
					if a1 == 2 then
						t0 = at.ChannelMask.STEREO
					end
				end
				mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channel_mask] = t0

				// Bitrate = avg_bytes_per_sec * 8 (saturate to u32 max)
				t0 = mem32[stack + frame.hdr + 8]
				t0 <<= 3
				movi @t1, _U32_MAX
				if t0 >u t1 then
					t0 = t1
				end
				mem32[s_dec + WavDecoder.info + at.StreamInfo.bitrate_bps] = t0

				// Handle WAVE_FORMAT_EXTENSIBLE (0xFFFE)
				t0 = _FMT_EXTENSIBLE
				if a0 == t0 then
					t1 = mem64[stack + frame.chunk_sz]
					if t1 <u 40 then
						r0 = at.Status.CORRUPT
						goto .done
					end
					t0 = mem32[stack + frame.hdr + 20]
					mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channel_mask] = t0

					// Compare 16-byte SubFormat GUID at hdr + 24
					addr.near @a3, _guid_pcm
					t0 = mem64[stack + frame.hdr + 24]
					t1 = mem64[a3]
					if t0 == t1 then
						t0 = mem64[stack + frame.hdr + 32]
						t1 = mem64[a3 + 8]
						if t0 == t1 then
							a0 = _FMT_PCM
							goto .fmt_tag_resolved
						end
					end
					addr.near @a3, _guid_ieee_float
					t0 = mem64[stack + frame.hdr + 24]
					t1 = mem64[a3]
					if t0 == t1 then
						t0 = mem64[stack + frame.hdr + 32]
						t1 = mem64[a3 + 8]
						if t0 == t1 then
							a0 = _FMT_IEEE_FLOAT
							goto .fmt_tag_resolved
						end
					end
					r0 = at.Status.UNSUPPORTED
					goto .done
				end

				.fmt_tag_resolved:
				mem32[s_dec + WavDecoder.fmt_tag] = a0
				a3 = mem16[stack + frame.hdr + 14]
				s_flags = mem16[stack + frame.hdr + 12]

				// Dispatch on resolved format tag (a0=tag, a1=channels, a3=bits, s_flags=block_align)
				if a0 == _FMT_PCM then
					t0 = at.SampleFormat.UNKNOWN
					if a3 == 8 then
						t0 = at.SampleFormat.U8
					end
					if a3 == 16 then
						t0 = at.SampleFormat.I16
					end
					if a3 == 24 then
						t0 = at.SampleFormat.I24
					end
					if a3 == 32 then
						t0 = at.SampleFormat.I32
					end
					if t0 == at.SampleFormat.UNKNOWN then
						r0 = at.Status.UNSUPPORTED
						goto .done
					end
					t1 = mem64[stack + frame.parsed_bits]
					t1 |= 16
					mem64[stack + frame.parsed_bits] = t1
					goto .fmt_pcm_common
				end

				if a0 == _FMT_IEEE_FLOAT then
					t0 = at.SampleFormat.UNKNOWN
					if a3 == 32 then
						t0 = at.SampleFormat.F32
					end
					if a3 == 64 then
						t0 = at.SampleFormat.F64
					end
					if t0 == at.SampleFormat.UNKNOWN then
						r0 = at.Status.UNSUPPORTED
						goto .done
					end
					t1 = mem64[stack + frame.parsed_bits]
					t1 |= 16
					mem64[stack + frame.parsed_bits] = t1
					goto .fmt_pcm_common
				end

				if a0 == _FMT_ALAW then
					if a3 ~= 8 then
						r0 = at.Status.UNSUPPORTED
						goto .done
					end
					t0 = at.SampleFormat.ALAW
					goto .fmt_pcm_common
				end

				if a0 == _FMT_MULAW then
					if a3 ~= 8 then
						r0 = at.Status.UNSUPPORTED
						goto .done
					end
					t0 = at.SampleFormat.MULAW
					goto .fmt_pcm_common
				end

				if a0 == _FMT_IMA_ADPCM then
					if a3 ~= 4 then
						r0 = at.Status.UNSUPPORTED
						goto .done
					end
					// chunk_bytes = channels * 4
					t0 = a1
					t0 <<= 2
					if s_flags <u t0 then
						r0 = at.Status.CORRUPT
						goto .done
					end
					// Verify block_align is a multiple of channels * 4, and compute samples_per_blk
					a0 = s_flags
					a1 = t0
					invoke _udivmod
					if r1 ~= 0 then
						r0 = at.Status.CORRUPT
						goto .done
					end
					// samples_per_blk = 1 + ((block_align / (4*ch)) - 1) * 8
					t1 = r0
					t1 -= 1
					t1 <<= 3
					t1 += 1
					mem32[s_dec + WavDecoder.block_align] = s_flags
					mem32[s_dec + WavDecoder.samples_per_blk] = t1
					t0 = at.SampleFormat.I16
					mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.format] = t0
					t0 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
					t0 <<= 1
					mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes] = t0
					t0 = at.CodecId.IMA_ADPCM
					mem32[s_dec + WavDecoder.info + at.StreamInfo.codec] = t0
					t0 = mem64[stack + frame.parsed_bits]
					t0 |= 1
					mem64[stack + frame.parsed_bits] = t0
					goto .chunk_loop
				end

				if a0 == _FMT_MS_ADPCM then
					if a3 ~= 4 then
						r0 = at.Status.UNSUPPORTED
						goto .done
					end
					if a1 == 1 then
						if s_flags <u 7 then
							r0 = at.Status.CORRUPT
							goto .done
						end
						t1 = s_flags
						t1 -= 7
						t1 <<= 1
						t1 += 2
					else
						if a1 == 2 then
							if s_flags <u 14 then
								r0 = at.Status.CORRUPT
								goto .done
							end
							t1 = s_flags
							t1 -= 14
							t1 += 2
						else
							r0 = at.Status.UNSUPPORTED
							goto .done
						end
					end
					mem32[s_dec + WavDecoder.block_align] = s_flags
					mem32[s_dec + WavDecoder.samples_per_blk] = t1
					t0 = at.SampleFormat.I16
					mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.format] = t0
					t0 = a1
					t0 <<= 1
					mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes] = t0
					t0 = at.CodecId.MS_ADPCM
					mem32[s_dec + WavDecoder.info + at.StreamInfo.codec] = t0
					t0 = mem64[stack + frame.parsed_bits]
					t0 |= 1
					mem64[stack + frame.parsed_bits] = t0
					goto .chunk_loop
				end

				r0 = at.Status.UNSUPPORTED
				goto .done

				.fmt_pcm_common:
				// t0 = SampleFormat, a1 = channels, s_flags = block_align
				mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.format] = t0
				a0 = t0
				invoke pcm.sample_bytes
				if r0 == 0 then
					r0 = at.Status.UNSUPPORTED
					goto .done
				end
				// frame_bytes = channels * sample_bytes (overflow check against u32)
				t0 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
				t0 *= r0
				movi @t1, _U32_MAX
				if t0 >u t1 then
					r0 = at.Status.OVERFLOW
					goto .done
				end
				if s_flags ~= 0 then
					if s_flags ~= t0 then
						r0 = at.Status.CORRUPT
						goto .done
					end
				else
					s_flags = t0
				end
				mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes] = t0
				mem32[s_dec + WavDecoder.block_align] = s_flags
				t0 = at.CodecId.WAV
				mem32[s_dec + WavDecoder.info + at.StreamInfo.codec] = t0
				t0 = mem64[stack + frame.parsed_bits]
				t0 |= 1
				mem64[stack + frame.parsed_bits] = t0
				goto .chunk_loop
			end

			// ---- "fact" chunk ----
			movi @t1, _FOURCC_FACT
			if t0 == t1 then
				t0 = mem64[stack + frame.chunk_sz]
				if t0 >=u 4 then
					a0 = s_src
					addr_stack @a1, frame.hdr
					a2 = 4
					invoke astream.source_read_exact
					if r0 <s 0 then
						t0 = at.Status.EOF
						if r0 == t0 then
							r0 = at.Status.CORRUPT
						end
						goto .done
					end
					t0 = mem32[stack + frame.hdr]
					mem64[stack + frame.fact_samples] = t0
					t0 = mem64[stack + frame.parsed_bits]
					t0 |= 4
					mem64[stack + frame.parsed_bits] = t0

					t0 = mem64[stack + frame.chunk_sz]
					t0 -= 4
					t1 = mem64[stack + frame.chunk_pad]
					t0 += t1
					if t0 >u 0 then
						a0 = s_src
						a1 = t0
						invoke astream.source_skip
						if r0 <s 0 then
							t0 = at.Status.EOF
							if r0 == t0 then
								r0 = at.Status.CORRUPT
							end
							goto .done
						end
					end
				else
					t1 = mem64[stack + frame.chunk_pad]
					t0 += t1
					if t0 >u 0 then
						a0 = s_src
						a1 = t0
						invoke astream.source_skip
						if r0 <s 0 then
							t0 = at.Status.EOF
							if r0 == t0 then
								r0 = at.Status.CORRUPT
							end
							goto .done
						end
					end
				end
				t0 = mem64[stack + frame.chunk_sz]
				t1 = mem64[stack + frame.chunk_pad]
				s_pos += t0
				s_pos += t1
				goto .chunk_loop
			end

			// ---- "smpl" chunk ----
			movi @t1, _FOURCC_SMPL
			if t0 == t1 then
				t0 = mem64[stack + frame.chunk_sz]
				if t0 >=u 60 then
					a0 = s_src
					addr_stack @a1, frame.hdr
					a2 = 60
					invoke astream.source_read_exact
					if r0 <s 0 then
						t0 = at.Status.EOF
						if r0 == t0 then
							r0 = at.Status.CORRUPT
						end
						goto .done
					end
					t0 = mem32[stack + frame.hdr + 28]
					if t0 >u 0 then
						t0 = mem32[stack + frame.hdr + 44]
						t1 = mem32[stack + frame.hdr + 48]
						mem64[stack + frame.loop_start] = t0
						mem64[stack + frame.loop_end] = t1
						t0 = mem64[stack + frame.parsed_bits]
						t0 |= 8
						mem64[stack + frame.parsed_bits] = t0
					end
					t0 = mem64[stack + frame.chunk_sz]
					t0 -= 60
					t1 = mem64[stack + frame.chunk_pad]
					t0 += t1
					if t0 >u 0 then
						a0 = s_src
						a1 = t0
						invoke astream.source_skip
						if r0 <s 0 then
							t0 = at.Status.EOF
							if r0 == t0 then
								r0 = at.Status.CORRUPT
							end
							goto .done
						end
					end
				else
					t1 = mem64[stack + frame.chunk_pad]
					t0 += t1
					if t0 >u 0 then
						a0 = s_src
						a1 = t0
						invoke astream.source_skip
						if r0 <s 0 then
							t0 = at.Status.EOF
							if r0 == t0 then
								r0 = at.Status.CORRUPT
							end
							goto .done
						end
					end
				end
				t0 = mem64[stack + frame.chunk_sz]
				t1 = mem64[stack + frame.chunk_pad]
				s_pos += t0
				s_pos += t1
				goto .chunk_loop
			end

			// ---- Unknown chunk: skip payload + RIFF pad byte ----
			t0 = mem64[stack + frame.chunk_sz]
			t1 = mem64[stack + frame.chunk_pad]
			t0 += t1
			if t0 >u 0 then
				a0 = s_src
				a1 = t0
				invoke astream.source_skip
				if r0 <s 0 then
					t0 = at.Status.EOF
					if r0 == t0 then
						r0 = at.Status.CORRUPT
					end
					goto .done
				end
			end
			t0 = mem64[stack + frame.chunk_sz]
			t1 = mem64[stack + frame.chunk_pad]
			s_pos += t0
			s_pos += t1
			goto .chunk_loop

			// ---- Finalize after reaching "data" payload ----
			.found_data:
			t0 = mem64[stack + frame.chunk_sz]
			t1 = mem32[s_dec + WavDecoder.is_rf64]
			if t1 ~= 0 then
				movi @t1, _U32_MAX
				if t0 == t1 then
					t1 = mem64[stack + frame.parsed_bits]
					t1 &= 2
					if t1 == 0 then
						r0 = at.Status.CORRUPT
						goto .done
					end
					t0 = mem64[stack + frame.ds64_data]
				end
			end
			mem64[s_dec + WavDecoder.data_size] = t0

			// Query exact data offset via source_tell if available
			a0 = s_src
			invoke astream.source_tell
			if r0 >=s 0 then
				mem64[s_dec + WavDecoder.data_off] = r0
			else
				mem64[s_dec + WavDecoder.data_off] = s_pos
			end

			// Compute total_frames & verify scratch capacity
			t0 = mem32[s_dec + WavDecoder.fmt_tag]
			if t0 == _FMT_IMA_ADPCM then
				goto .finalize_adpcm
			end
			if t0 == _FMT_MS_ADPCM then
				goto .finalize_adpcm
			end

			// Non-ADPCM: total_frames = data_size / frame_bytes
			a0 = mem64[s_dec + WavDecoder.data_size]
			a1 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			t0 = mem64[s_dec + WavDecoder.scratch_len]
			if t0 <u a1 then
				r0 = at.Status.BUFFER
				goto .done
			end
			invoke _udivmod
			mem64[s_dec + WavDecoder.info + at.StreamInfo.total_frames] = r0
			goto .finalize_flags

			.finalize_adpcm:
			a0 = s_dec
			invoke _adpcm_scratch_offsets
			// r0 = pcm_off; need pcm_off + samples_per_blk * frame_bytes
			t0 = mem32[s_dec + WavDecoder.samples_per_blk]
			t1 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			t0 *= t1
			t0 += r0
			t1 = mem64[s_dec + WavDecoder.scratch_len]
			if t1 <u t0 then
				r0 = at.Status.BUFFER
				goto .done
			end

			a0 = mem64[s_dec + WavDecoder.data_size]
			a1 = mem32[s_dec + WavDecoder.block_align]
			invoke _udivmod
			t0 = r0
			t1 = mem32[s_dec + WavDecoder.samples_per_blk]
			t0 *= t1

			// Clamp ADPCM total_frames to ds64_samples or fact_samples when present and smaller
			t1 = mem64[stack + frame.parsed_bits]
			t1 &= 2
			if t1 ~= 0 then
				t1 = mem64[stack + frame.ds64_samples]
				if t1 >u 0 then
					if t1 <u t0 then
						t0 = t1
					end
				end
			else
				t1 = mem64[stack + frame.parsed_bits]
				t1 &= 4
				if t1 ~= 0 then
					t1 = mem64[stack + frame.fact_samples]
					if t1 >u 0 then
						if t1 <u t0 then
							t0 = t1
						end
					end
				end
			end
			mem64[s_dec + WavDecoder.info + at.StreamInfo.total_frames] = t0

			.finalize_flags:
			s_flags = 0
			t0 = mem64[s_src + at.ByteSource.seek]
			if t0 ~= 0 then
				s_flags |= at.StreamFlags.SEEKABLE
			end
			t0 = mem64[stack + frame.parsed_bits]
			t1 = t0
			t1 &= 16
			if t1 ~= 0 then
				s_flags |= at.StreamFlags.LOSSLESS
			end
			t1 = t0
			t1 &= 8
			if t1 ~= 0 then
				s_flags |= at.StreamFlags.HAS_LOOP
				t0 = mem64[stack + frame.loop_start]
				t1 = mem64[stack + frame.loop_end]
				mem64[s_dec + WavDecoder.info + at.StreamInfo.loop_start] = t0
				mem64[s_dec + WavDecoder.info + at.StreamInfo.loop_end] = t1
			end
			mem32[s_dec + WavDecoder.info + at.StreamInfo.flags] = s_flags

			t0 = 1
			mem32[s_dec + WavDecoder.opened] = t0

			// Copy StreamInfo (64 bytes = 8 qwords) to out_info if provided
			if s_out ~= 0 then
				a0 = s_dec
				a0 += WavDecoder.info
				t0 = 0
				while t0 <u 64 do
					t1 = mem64[a0 + t0]
					mem64[s_out + t0] = t1
					t0 += 8
				end
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// read_f32(arg0=dec, arg1=dst, arg2=max_frames) -> ret0=isize
read_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_dec @ abi.s0, s_dst @ abi.s1, s_want @ abi.s2, s_done @ abi.s3, s_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcm_off: u64, fbytes: u64, nchan: u64, max_chunk: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavDecoder.opened]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			movi @t0, _U32_MAX
			a2 &= t0
			if a2 == 0 then
				r0 = 0
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			s_dec = a0
			s_dst = a1
			s_want = a2
			s_done = 0

			// Clamp want to remaining frames
			t0 = mem64[s_dec + WavDecoder.info + at.StreamInfo.total_frames]
			t1 = mem64[s_dec + WavDecoder.cur_frame]
			if t1 >=u t0 then
				r0 = 0
				goto .done
			end
			t0 -= t1
			if s_want >u t0 then
				s_want = t0
			end

			t0 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			t1 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			mem64[stack + frame.fbytes] = t0
			mem64[stack + frame.nchan] = t1

			t0 = mem32[s_dec + WavDecoder.fmt_tag]
			if t0 == _FMT_IMA_ADPCM then
				goto .adpcm_path
			end
			if t0 == _FMT_MS_ADPCM then
				goto .adpcm_path
			end

			// ---- PCM / IEEE_FLOAT / ALAW / MULAW streaming path ----
			a0 = mem64[s_dec + WavDecoder.scratch_len]
			a1 = mem64[stack + frame.fbytes]
			invoke _udivmod
			if r0 == 0 then
				r0 = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.max_chunk] = r0

			while s_done <u s_want do
				s_tmp = s_want
				s_tmp -= s_done
				t0 = mem64[stack + frame.max_chunk]
				if s_tmp >u t0 then
					s_tmp = t0
				end

				// Clamp against remaining data_size bytes
				t0 = mem64[s_dec + WavDecoder.data_size]
				t1 = mem64[s_dec + WavDecoder.bytes_read]
				if t1 >=u t0 then
					goto .ret_done
				end
				t0 -= t1
				t1 = mem64[stack + frame.fbytes]
				a2 = s_tmp
				a2 *= t1
				if a2 >u t0 then
					a0 = t0
					a1 = t1
					invoke _udivmod
					s_tmp = r0
					if s_tmp == 0 then
						goto .ret_done
					end
					t1 = mem64[stack + frame.fbytes]
					a2 = s_tmp
					a2 *= t1
				end

				a0 = mem64[s_dec + WavDecoder.src]
				a1 = mem64[s_dec + WavDecoder.scratch]
				invoke astream.source_read_exact
				if r0 <s 0 then
					t0 = at.Status.EOF
					if r0 == t0 then
						goto .ret_done
					end
					if s_done >u 0 then
						goto .ret_done
					end
					goto .done
				end

				t0 = mem64[stack + frame.fbytes]
				t0 *= s_tmp
				t1 = mem64[s_dec + WavDecoder.bytes_read]
				t1 += t0
				mem64[s_dec + WavDecoder.bytes_read] = t1

				// Convert raw samples in scratch -> f32 in s_dst
				a2 = mem64[stack + frame.nchan]
				a2 *= s_tmp
				a0 = s_dst
				a1 = mem64[s_dec + WavDecoder.scratch]
				a3 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.format]
				invoke pcm.to_f32
				if r0 <s 0 then
					if s_done >u 0 then
						goto .ret_done
					end
					goto .done
				end

				t0 = mem64[stack + frame.nchan]
				t0 *= s_tmp
				t0 <<= 2
				s_dst += t0
				s_done += s_tmp
				t0 = mem64[s_dec + WavDecoder.cur_frame]
				t0 += s_tmp
				mem64[s_dec + WavDecoder.cur_frame] = t0
			end
			goto .ret_done

			// ---- ADPCM streaming path (buffered block decode) ----
			.adpcm_path:
			a0 = s_dec
			invoke _adpcm_scratch_offsets
			mem64[stack + frame.pcm_off] = r0

			while s_done <u s_want do
				t0 = mem32[s_dec + WavDecoder.adpcm_pos]
				t1 = mem32[s_dec + WavDecoder.adpcm_len]
				if t0 <u t1 then
					s_tmp = t1
					s_tmp -= t0
					t1 = s_want
					t1 -= s_done
					if s_tmp >u t1 then
						s_tmp = t1
					end

					// src_i16 = scratch + pcm_off + adpcm_pos * frame_bytes
					a1 = mem64[stack + frame.fbytes]
					a1 *= t0
					t1 = mem64[s_dec + WavDecoder.scratch]
					a1 += t1
					t1 = mem64[stack + frame.pcm_off]
					a1 += t1

					a2 = mem64[stack + frame.nchan]
					a2 *= s_tmp
					a0 = s_dst
					a3 = at.SampleFormat.I16
					invoke pcm.to_f32
					if r0 <s 0 then
						if s_done >u 0 then
							goto .ret_done
						end
						goto .done
					end

					t0 = mem32[s_dec + WavDecoder.adpcm_pos]
					t0 += s_tmp
					mem32[s_dec + WavDecoder.adpcm_pos] = t0

					t0 = mem64[stack + frame.nchan]
					t0 *= s_tmp
					t0 <<= 2
					s_dst += t0
					s_done += s_tmp
					t0 = mem64[s_dec + WavDecoder.cur_frame]
					t0 += s_tmp
					mem64[s_dec + WavDecoder.cur_frame] = t0
				else
					a0 = s_dec
					invoke _decode_adpcm_block
					if r0 <=s 0 then
						if r0 == 0 then
							goto .ret_done
						end
						if s_done >u 0 then
							goto .ret_done
						end
						goto .done
					end
				end
			end

			.ret_done:
			r0 = s_done
			.done:
		end
		ret
	end

// read_i16(arg0=dec, arg1=dst, arg2=max_frames) -> ret0=isize
read_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_dec @ abi.s0, s_dst @ abi.s1, s_want @ abi.s2, s_done @ abi.s3, s_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fbuf: u32[256], nchan: u64, fbytes: u64, chunk_fr: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavDecoder.opened]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			movi @t0, _U32_MAX
			a2 &= t0
			if a2 == 0 then
				r0 = 0
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			s_dec = a0
			s_dst = a1
			s_want = a2
			s_done = 0

			// Fast path: native PCM I16 direct read
			t0 = mem32[s_dec + WavDecoder.fmt_tag]
			if t0 == _FMT_PCM then
				t1 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.format]
				if t1 == at.SampleFormat.I16 then
					t0 = mem64[s_dec + WavDecoder.info + at.StreamInfo.total_frames]
					t1 = mem64[s_dec + WavDecoder.cur_frame]
					if t1 >=u t0 then
						r0 = 0
						goto .done
					end
					t0 -= t1
					if s_want >u t0 then
						s_want = t0
					end
					t0 = mem64[s_dec + WavDecoder.data_size]
					t1 = mem64[s_dec + WavDecoder.bytes_read]
					if t1 >=u t0 then
						r0 = 0
						goto .done
					end
					t0 -= t1
					s_tmp = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
					a2 = s_want
					a2 *= s_tmp
					if a2 >u t0 then
						a0 = t0
						a1 = s_tmp
						invoke _udivmod
						s_want = r0
						if s_want == 0 then
							r0 = 0
							goto .done
						end
						a2 = s_want
						a2 *= s_tmp
					end

					a0 = mem64[s_dec + WavDecoder.src]
					a1 = s_dst
					invoke astream.source_read_exact
					if r0 <s 0 then
						t0 = at.Status.EOF
						if r0 == t0 then
							r0 = 0
						end
						goto .done
					end
					t0 = s_want
					t0 *= s_tmp
					t1 = mem64[s_dec + WavDecoder.bytes_read]
					t1 += t0
					mem64[s_dec + WavDecoder.bytes_read] = t1
					t0 = mem64[s_dec + WavDecoder.cur_frame]
					t0 += s_want
					mem64[s_dec + WavDecoder.cur_frame] = t0
					r0 = s_want
					goto .done
				end
			end

			t0 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
			t1 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			mem64[stack + frame.nchan] = t0
			mem64[stack + frame.fbytes] = t1

			// General path via read_f32 + pcm.from_f32 when channels <= 256
			if t0 <=u 256 then
				a0 = 256
				a1 = t0
				invoke _udivmod
				mem64[stack + frame.chunk_fr] = r0

				while s_done <u s_want do
					a2 = s_want
					a2 -= s_done
					t0 = mem64[stack + frame.chunk_fr]
					if a2 >u t0 then
						a2 = t0
					end
					a0 = s_dec
					addr_stack @a1, frame.fbuf
					invoke read_f32
					if r0 <=s 0 then
						if r0 == 0 then
							goto .ret_done
						end
						if s_done >u 0 then
							goto .ret_done
						end
						goto .done
					end
					s_tmp = r0
					a2 = mem64[stack + frame.nchan]
					a2 *= s_tmp
					a0 = s_dst
					addr_stack @a1, frame.fbuf
					a3 = at.SampleFormat.I16
					invoke pcm.from_f32
					if r0 <s 0 then
						if s_done >u 0 then
							goto .ret_done
						end
						goto .done
					end
					t0 = mem64[stack + frame.nchan]
					t0 *= s_tmp
					t0 <<= 1
					s_dst += t0
					s_done += s_tmp
				end
				goto .ret_done
			end

			// High-channel-count (> 256 ch) non-ADPCM fallback: 1 frame at a time in 256-sample slices
			t0 = mem32[s_dec + WavDecoder.fmt_tag]
			if t0 == _FMT_IMA_ADPCM then
				r0 = at.Status.BUFFER
				goto .done
			end
			if t0 == _FMT_MS_ADPCM then
				r0 = at.Status.BUFFER
				goto .done
			end

			t0 = mem64[s_dec + WavDecoder.info + at.StreamInfo.total_frames]
			t1 = mem64[s_dec + WavDecoder.cur_frame]
			if t1 >=u t0 then
				r0 = 0
				goto .done
			end
			t0 -= t1
			if s_want >u t0 then
				s_want = t0
			end

			a0 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.format]
			invoke pcm.sample_bytes
			mem64[stack + frame.chunk_fr] = r0

			while s_done <u s_want do
				t0 = mem64[s_dec + WavDecoder.data_size]
				t1 = mem64[s_dec + WavDecoder.bytes_read]
				if t1 >=u t0 then
					goto .ret_done
				end
				t0 -= t1
				a2 = mem64[stack + frame.fbytes]
				if t0 <u a2 then
					goto .ret_done
				end

				a0 = mem64[s_dec + WavDecoder.src]
				a1 = mem64[s_dec + WavDecoder.scratch]
				invoke astream.source_read_exact
				if r0 <s 0 then
					t0 = at.Status.EOF
					if r0 == t0 then
						goto .ret_done
					end
					if s_done >u 0 then
						goto .ret_done
					end
					goto .done
				end

				t0 = mem64[stack + frame.fbytes]
				t1 = mem64[s_dec + WavDecoder.bytes_read]
				t1 += t0
				mem64[s_dec + WavDecoder.bytes_read] = t1

				// Convert frame's channels in 256-sample slices
				s_tmp = 0
				.slice_loop:
				t0 = mem64[stack + frame.nchan]
				if s_tmp >=u t0 then
					goto .slice_done
				end
				a2 = t0
				a2 -= s_tmp
				if a2 >u 256 then
					a2 = 256
				end
				t0 = mem64[stack + frame.chunk_fr]
				t0 *= s_tmp
				a1 = mem64[s_dec + WavDecoder.scratch]
				a1 += t0
				addr_stack @a0, frame.fbuf
				a3 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.format]
				invoke pcm.to_f32
				if r0 <s 0 then
					goto .done
				end

				a2 = mem64[stack + frame.nchan]
				a2 -= s_tmp
				if a2 >u 256 then
					a2 = 256
				end
				a0 = s_dst
				addr_stack @a1, frame.fbuf
				a3 = at.SampleFormat.I16
				invoke pcm.from_f32
				if r0 <s 0 then
					goto .done
				end

				a2 = mem64[stack + frame.nchan]
				a2 -= s_tmp
				if a2 >u 256 then
					a2 = 256
				end
				s_tmp += a2
				a2 <<= 1
				s_dst += a2
				goto .slice_loop
				.slice_done:

				s_done += 1
				t0 = mem64[s_dec + WavDecoder.cur_frame]
				t0 += 1
				mem64[s_dec + WavDecoder.cur_frame] = t0
			end

			.ret_done:
			r0 = s_done
			.done:
		end
		ret
	end

// seek(arg0=dec, arg1=frame_idx) -> ret0=Status
seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_dec @ abi.s0, s_idx @ abi.s1, s_off @ abi.s2, s_intra @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavDecoder.opened]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			s_dec = a0
			s_idx = a1

			t0 = mem64[s_dec + WavDecoder.src]
			t1 = mem64[t0 + at.ByteSource.seek]
			if t1 == 0 then
				r0 = at.Status.UNSUPPORTED
				goto .done
			end

			t0 = mem64[s_dec + WavDecoder.info + at.StreamInfo.total_frames]
			if s_idx >u t0 then
				r0 = at.Status.SEEK
				goto .done
			end

			t0 = mem32[s_dec + WavDecoder.fmt_tag]
			if t0 == _FMT_IMA_ADPCM then
				goto .seek_adpcm
			end
			if t0 == _FMT_MS_ADPCM then
				goto .seek_adpcm
			end

			// O(1) exact frame seek for PCM / IEEE_FLOAT / ALAW / MULAW
			t0 = mem32[s_dec + WavDecoder.info + at.StreamInfo.format + at.AudioFormat.frame_bytes]
			s_off = s_idx
			s_off *= t0
			t1 = mem64[s_dec + WavDecoder.data_off]
			a1 = t1
			a1 += s_off
			if a1 <u t1 then
				r0 = at.Status.SEEK
				goto .done
			end
			if a1 <s 0 then
				r0 = at.Status.SEEK
				goto .done
			end
			a0 = mem64[s_dec + WavDecoder.src]
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if r0 <s 0 then
				goto .done
			end
			mem64[s_dec + WavDecoder.bytes_read] = s_off
			mem64[s_dec + WavDecoder.cur_frame] = s_idx
			r0 = at.Status.OK
			goto .done

			// Exact block seek + intra-block skip for ADPCM
			.seek_adpcm:
			a0 = s_idx
			a1 = mem32[s_dec + WavDecoder.samples_per_blk]
			invoke _udivmod
			s_intra = r1

			t1 = mem32[s_dec + WavDecoder.block_align]
			s_off = r0
			s_off *= t1
			t1 = mem64[s_dec + WavDecoder.data_off]
			a1 = t1
			a1 += s_off
			if a1 <u t1 then
				r0 = at.Status.SEEK
				goto .done
			end
			if a1 <s 0 then
				r0 = at.Status.SEEK
				goto .done
			end
			a0 = mem64[s_dec + WavDecoder.src]
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if r0 <s 0 then
				goto .done
			end

			mem64[s_dec + WavDecoder.bytes_read] = s_off
			t0 = 0
			mem32[s_dec + WavDecoder.adpcm_pos] = t0
			mem32[s_dec + WavDecoder.adpcm_len] = t0
			mem64[s_dec + WavDecoder.cur_frame] = s_idx

			if s_intra >u 0 then
				a0 = s_dec
				invoke _decode_adpcm_block
				if r0 <=s 0 then
					if r0 == 0 then
						r0 = at.Status.SEEK
					end
					goto .done
				end
				if s_intra >u r0 then
					r0 = at.Status.SEEK
					goto .done
				end
				mem32[s_dec + WavDecoder.adpcm_pos] = s_intra
			end
			r0 = at.Status.OK
			.done:
		end
		ret
	end

// reset(arg0=dec) -> ret0=Status
reset:
	do
		let a1 @ abi.arg1
		frame save abi.lr, align 16
			a1 = 0
			invoke seek
		end
		ret
	end

// fill_decoder_ops(arg0=out_ops)
fill_decoder_ops:
	do
		let out @ abi.arg0, t0 @ abi.t0

		if out == 0 then
			ret
		end
		t0 = at.CodecId.WAV
		mem32[out + at.DecoderOps.codec_id] = t0
		t0 = 0
		mem32[out + at.DecoderOps._pad] = t0
		addr.near @t0, probe
		mem64[out + at.DecoderOps.probe] = t0
		addr.near @t0, query_scratch
		mem64[out + at.DecoderOps.query_scratch] = t0
		addr.near @t0, open
		mem64[out + at.DecoderOps.open] = t0
		addr.near @t0, read_f32
		mem64[out + at.DecoderOps.read_f32] = t0
		addr.near @t0, read_i16
		mem64[out + at.DecoderOps.read_i16] = t0
		addr.near @t0, seek
		mem64[out + at.DecoderOps.seek] = t0
		addr.near @t0, reset
		mem64[out + at.DecoderOps.reset] = t0
		ret
	end

// ============================================================================
// Public Encoder Implementation
// ============================================================================

// enc_query_scratch(arg0=cfg) -> ret0=usize
enc_query_scratch:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0, r0 @ abi.ret0
		let s_cfg @ abi.s0

		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = _MIN_SCRATCH
				goto .done
			end
			s_cfg = a0
			t0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			if t0 == 0 then
				a0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.format]
				invoke pcm.sample_bytes
				t0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				t0 *= r0
			end
			r0 = _MIN_SCRATCH
			if t0 >u r0 then
				r0 = t0
			end
			.done:
		end
		ret
	end

// enc_open(arg0=enc, arg1=sink, arg2=cfg, arg3=scratch) -> ret0=Status
enc_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_enc @ abi.s0, s_sink @ abi.s1, s_cfg @ abi.s2, s_pos @ abi.s3, s_fbytes @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[112], sc_buf: u64, sc_len: u64, bits_ps: u64, fmt_tag: u64, is_rf64: u64, is_ext: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if a3 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			s_enc = a0
			s_sink = a1
			s_cfg = a2

			t0 = mem64[a3 + at.ScratchSlice.buf]
			t1 = mem64[a3 + at.ScratchSlice.len]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if t1 == 0 then
				r0 = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.sc_buf] = t0
			mem64[stack + frame.sc_len] = t1

			t0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			t1 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if t1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Validate sample format and resolve (fmt_tag, bits_per_sample, sample_bytes)
			t0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.format]
			a0 = 0
			a1 = 0
			a2 = 0
			if t0 == at.SampleFormat.U8 then
				a0 = _FMT_PCM
				a1 = 8
				a2 = 1
			end
			if t0 == at.SampleFormat.I16 then
				a0 = _FMT_PCM
				a1 = 16
				a2 = 2
			end
			if t0 == at.SampleFormat.I24 then
				a0 = _FMT_PCM
				a1 = 24
				a2 = 3
			end
			if t0 == at.SampleFormat.I32 then
				a0 = _FMT_PCM
				a1 = 32
				a2 = 4
			end
			if t0 == at.SampleFormat.F32 then
				a0 = _FMT_IEEE_FLOAT
				a1 = 32
				a2 = 4
			end
			if t0 == at.SampleFormat.F64 then
				a0 = _FMT_IEEE_FLOAT
				a1 = 64
				a2 = 8
			end
			if t0 == at.SampleFormat.ALAW then
				a0 = _FMT_ALAW
				a1 = 8
				a2 = 1
			end
			if t0 == at.SampleFormat.MULAW then
				a0 = _FMT_MULAW
				a1 = 8
				a2 = 1
			end
			if a0 == 0 then
				r0 = at.Status.UNSUPPORTED
				goto .done
			end

			mem64[stack + frame.fmt_tag] = a0
			mem64[stack + frame.bits_ps] = a1

			// frame_bytes = channels * sample_bytes (must fit in u16 nBlockAlign)
			s_fbytes = t1
			s_fbytes *= a2
			movi @t0, 0xFFFF
			if s_fbytes >u t0 then
				r0 = at.Status.OVERFLOW
				goto .done
			end
			t0 = mem64[stack + frame.sc_len]
			if t0 <u s_fbytes then
				r0 = at.Status.BUFFER
				goto .done
			end

			// Zero WavEncoder (128 bytes = 16 qwords)
			a0 = s_enc
			a1 = 16
			invoke _zero_qwords

			// Copy EncoderConfig (40 bytes = 5 qwords)
			a0 = s_enc
			a0 += WavEncoder.cfg
			t0 = 0
			while t0 <u 40 do
				t1 = mem64[s_cfg + t0]
				mem64[a0 + t0] = t1
				t0 += 8
			end
			mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes] = s_fbytes

			t0 = mem64[stack + frame.sc_buf]
			t1 = mem64[stack + frame.sc_len]
			mem64[s_enc + WavEncoder.sink] = s_sink
			mem64[s_enc + WavEncoder.scratch] = t0
			mem64[s_enc + WavEncoder.scratch_len] = t1

			// Determine RF64 and WAVE_FORMAT_EXTENSIBLE flags
			t0 = mem32[s_cfg + at.EncoderConfig.flags]
			t0 &= _ENC_FLAG_RF64
			mem64[stack + frame.is_rf64] = t0

			t0 = 0
			t1 = mem64[stack + frame.fmt_tag]
			if t1 == _FMT_PCM then
				a0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
				if a0 >u 2 then
					t0 = 1
				end
			else
				if t1 == _FMT_IEEE_FLOAT then
					a0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
					if a0 >u 2 then
						t0 = 1
					end
				end
			end
			mem64[stack + frame.is_ext] = t0

			// Record starting sink offset if sink_tell is supported
			a0 = s_sink
			invoke astream.sink_tell
			if r0 >=s 0 then
				mem64[s_enc + WavEncoder.header_off] = r0
			else
				t0 = 0
				mem64[s_enc + WavEncoder.header_off] = t0
			end

			// Build header in stack buffer hdr[0..104)
			t0 = mem64[stack + frame.is_rf64]
			if t0 ~= 0 then
				movi @t0, _FOURCC_RF64
				mem32[stack + frame.hdr] = t0
				movi @t0, _U32_MAX
				mem32[stack + frame.hdr + 4] = t0
			else
				movi @t0, _FOURCC_RIFF
				mem32[stack + frame.hdr] = t0
				t0 = 0
				mem32[stack + frame.hdr + 4] = t0
			end
			movi @t0, _FOURCC_WAVE
			mem32[stack + frame.hdr + 8] = t0
			s_pos = 12

			// Optional ds64 chunk (36 bytes) for RF64
			t0 = mem64[stack + frame.is_rf64]
			if t0 ~= 0 then
				addr_stack @a0, frame.hdr
				a0 += s_pos
				movi @t0, _FOURCC_DS64
				mem32[a0] = t0
				t0 = 28
				mem32[a0 + 4] = t0
				t0 = 0
				mem64[a0 + 8] = t0
				mem64[a0 + 16] = t0
				mem64[a0 + 24] = t0
				mem32[a0 + 32] = t0
				s_pos += 36
			end

			// "fmt " chunk
			addr_stack @a0, frame.hdr
			a0 += s_pos
			movi @t0, _FOURCC_FMT
			mem32[a0] = t0

			a1 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			a2 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			a3 = a2
			a3 *= s_fbytes

			t0 = mem64[stack + frame.is_ext]
			if t0 ~= 0 then
				t0 = 40
				mem32[a0 + 4] = t0
				t0 = _FMT_EXTENSIBLE
				mem16[a0 + 8] = t0
				mem16[a0 + 10] = a1
				mem32[a0 + 12] = a2
				mem32[a0 + 16] = a3
				mem16[a0 + 20] = s_fbytes
				t0 = mem64[stack + frame.bits_ps]
				mem16[a0 + 22] = t0
				t1 = 22
				mem16[a0 + 24] = t1
				mem16[a0 + 26] = t0
				t0 = mem32[s_cfg + at.EncoderConfig.format + at.AudioFormat.channel_mask]
				mem32[a0 + 28] = t0

				t0 = mem64[stack + frame.fmt_tag]
				if t0 == _FMT_IEEE_FLOAT then
					addr.near @a1, _guid_ieee_float
				else
					addr.near @a1, _guid_pcm
				end
				t0 = mem64[a1]
				t1 = mem64[a1 + 8]
				mem64[a0 + 32] = t0
				mem64[a0 + 40] = t1
				s_pos += 48
			else
				t0 = 16
				mem32[a0 + 4] = t0
				t0 = mem64[stack + frame.fmt_tag]
				mem16[a0 + 8] = t0
				mem16[a0 + 10] = a1
				mem32[a0 + 12] = a2
				mem32[a0 + 16] = a3
				mem16[a0 + 20] = s_fbytes
				t0 = mem64[stack + frame.bits_ps]
				mem16[a0 + 22] = t0
				s_pos += 24
			end

			// "data" chunk header (8 bytes)
			addr_stack @a0, frame.hdr
			a0 += s_pos
			movi @t0, _FOURCC_DATA
			mem32[a0] = t0
			t0 = s_pos
			t0 += 4
			mem64[s_enc + WavEncoder.data_size_off] = t0

			t0 = mem64[stack + frame.is_rf64]
			if t0 ~= 0 then
				movi @t0, _U32_MAX
				mem32[a0 + 4] = t0
			else
				t0 = 0
				mem32[a0 + 4] = t0
			end
			s_pos += 8

			// Write assembled header
			a0 = s_sink
			addr_stack @a1, frame.hdr
			a2 = s_pos
			invoke astream.sink_write_all
			if r0 <s 0 then
				goto .done
			end

			t0 = mem64[stack + frame.fmt_tag]
			mem32[s_enc + WavEncoder.fmt_tag] = t0
			t0 = mem64[stack + frame.is_rf64]
			mem32[s_enc + WavEncoder.is_rf64] = t0
			t0 = mem64[stack + frame.is_ext]
			mem32[s_enc + WavEncoder.is_extensible] = t0
			t0 = 1
			mem32[s_enc + WavEncoder.opened] = t0
			r0 = at.Status.OK
			.done:
		end
		ret
	end

// enc_write_f32(arg0=enc, arg1=src, arg2=frames) -> ret0=isize
enc_write_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_enc @ abi.s0, s_src @ abi.s1, s_want @ abi.s2, s_done @ abi.s3, s_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fbytes: u64, nchan: u64, max_chunk: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavEncoder.opened]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavEncoder.finished]
			if t0 ~= 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			movi @t0, _U32_MAX
			a2 &= t0
			if a2 == 0 then
				r0 = 0
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			s_enc = a0
			s_src = a1
			s_want = a2
			s_done = 0

			t0 = mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			t1 = mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			mem64[stack + frame.fbytes] = t0
			mem64[stack + frame.nchan] = t1

			a0 = mem64[s_enc + WavEncoder.scratch_len]
			a1 = t0
			invoke _udivmod
			if r0 == 0 then
				r0 = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.max_chunk] = r0

			while s_done <u s_want do
				s_tmp = s_want
				s_tmp -= s_done
				t0 = mem64[stack + frame.max_chunk]
				if s_tmp >u t0 then
					s_tmp = t0
				end

				a2 = mem64[stack + frame.nchan]
				a2 *= s_tmp
				a0 = mem64[s_enc + WavEncoder.scratch]
				a1 = s_src
				a3 = mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.format]
				invoke pcm.from_f32
				if r0 <s 0 then
					goto .done
				end

				a2 = mem64[stack + frame.fbytes]
				a2 *= s_tmp
				a0 = mem64[s_enc + WavEncoder.sink]
				a1 = mem64[s_enc + WavEncoder.scratch]
				invoke astream.sink_write_all
				if r0 <s 0 then
					goto .done
				end

				t0 = mem64[stack + frame.fbytes]
				t0 *= s_tmp
				t1 = mem64[s_enc + WavEncoder.data_bytes]
				t1 += t0
				mem64[s_enc + WavEncoder.data_bytes] = t1

				t0 = mem64[s_enc + WavEncoder.frames_written]
				t0 += s_tmp
				mem64[s_enc + WavEncoder.frames_written] = t0

				t0 = mem64[stack + frame.nchan]
				t0 *= s_tmp
				t0 <<= 2
				s_src += t0
				s_done += s_tmp
			end

			r0 = s_done
			.done:
		end
		ret
	end

// enc_write_i16(arg0=enc, arg1=src, arg2=frames) -> ret0=isize
enc_write_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_enc @ abi.s0, s_src @ abi.s1, s_want @ abi.s2, s_done @ abi.s3, s_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(desc: at.ConvertDesc, fbytes: u64, nchan: u64, max_chunk: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavEncoder.opened]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavEncoder.finished]
			if t0 ~= 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			movi @t0, _U32_MAX
			a2 &= t0
			if a2 == 0 then
				r0 = 0
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			s_enc = a0
			s_src = a1
			s_want = a2
			s_done = 0

			t0 = mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.frame_bytes]
			t1 = mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			mem64[stack + frame.fbytes] = t0
			mem64[stack + frame.nchan] = t1

			// Fast path: direct write when target format is I16
			t1 = mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.format]
			if t1 == at.SampleFormat.I16 then
				s_tmp = s_want
				s_tmp *= t0
				a0 = mem64[s_enc + WavEncoder.sink]
				a1 = s_src
				a2 = s_tmp
				invoke astream.sink_write_all
				if r0 <s 0 then
					goto .done
				end
				t0 = mem64[s_enc + WavEncoder.data_bytes]
				t0 += s_tmp
				mem64[s_enc + WavEncoder.data_bytes] = t0
				t0 = mem64[s_enc + WavEncoder.frames_written]
				t0 += s_want
				mem64[s_enc + WavEncoder.frames_written] = t0
				r0 = s_want
				goto .done
			end

			// General path via pcm.convert
			a0 = mem64[s_enc + WavEncoder.scratch_len]
			a1 = t0
			invoke _udivmod
			if r0 == 0 then
				r0 = at.Status.BUFFER
				goto .done
			end
			mem64[stack + frame.max_chunk] = r0

			while s_done <u s_want do
				s_tmp = s_want
				s_tmp -= s_done
				t0 = mem64[stack + frame.max_chunk]
				if s_tmp >u t0 then
					s_tmp = t0
				end

				mem64[stack + frame.desc + at.ConvertDesc.src] = s_src
				t0 = mem64[s_enc + WavEncoder.scratch]
				mem64[stack + frame.desc + at.ConvertDesc.dst] = t0
				t0 = mem64[stack + frame.nchan]
				t0 *= s_tmp
				mem64[stack + frame.desc + at.ConvertDesc.samples] = t0
				t0 = at.SampleFormat.I16
				mem32[stack + frame.desc + at.ConvertDesc.src_fmt] = t0
				t0 = mem32[s_enc + WavEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.format]
				mem32[stack + frame.desc + at.ConvertDesc.dst_fmt] = t0
				t0 = 0
				mem32[stack + frame.desc + at.ConvertDesc.dither] = t0
				mem32[stack + frame.desc + at.ConvertDesc._pad] = t0
				mem64[stack + frame.desc + at.ConvertDesc.rng_state] = t0

				addr_stack @a0, frame.desc
				invoke pcm.convert
				if r0 <s 0 then
					goto .done
				end

				a2 = mem64[stack + frame.fbytes]
				a2 *= s_tmp
				a0 = mem64[s_enc + WavEncoder.sink]
				a1 = mem64[s_enc + WavEncoder.scratch]
				invoke astream.sink_write_all
				if r0 <s 0 then
					goto .done
				end

				t0 = mem64[stack + frame.fbytes]
				t0 *= s_tmp
				t1 = mem64[s_enc + WavEncoder.data_bytes]
				t1 += t0
				mem64[s_enc + WavEncoder.data_bytes] = t1

				t0 = mem64[s_enc + WavEncoder.frames_written]
				t0 += s_tmp
				mem64[s_enc + WavEncoder.frames_written] = t0

				t0 = mem64[stack + frame.nchan]
				t0 *= s_tmp
				t0 <<= 1
				s_src += t0
				s_done += s_tmp
			end

			r0 = s_done
			.done:
		end
		ret
	end

// enc_finish(arg0=enc) -> ret0=Status
enc_finish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_enc @ abi.s0, s_sink @ abi.s1, s_pad @ abi.s2, s_end @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(patch: u8[32]), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavEncoder.opened]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem32[a0 + WavEncoder.finished]
			if t0 ~= 0 then
				r0 = at.Status.OK
				goto .done
			end

			s_enc = a0
			s_sink = mem64[s_enc + WavEncoder.sink]
			t0 = 1
			mem32[s_enc + WavEncoder.finished] = t0

			// RIFF word-alignment pad byte if data_bytes is odd
			s_pad = mem64[s_enc + WavEncoder.data_bytes]
			s_pad &= 1
			if s_pad ~= 0 then
				t0 = 0
				mem8[stack + frame.patch] = t0
				a0 = s_sink
				addr_stack @a1, frame.patch
				a2 = 1
				invoke astream.sink_write_all
				if r0 <s 0 then
					goto .done
				end
			end

			// If sink is not seekable, we are done
			t0 = mem64[s_sink + at.ByteSink.seek]
			if t0 == 0 then
				r0 = at.Status.OK
				goto .done
			end

			// header_total = data_size_off + 4
			// riff_payload = (header_total - 8) + data_bytes + pad
			// end_off = header_off + header_total + data_bytes + pad
			t0 = mem64[s_enc + WavEncoder.data_size_off]
			t0 += 4
			t1 = mem64[s_enc + WavEncoder.data_bytes]
			t0 += t1
			t0 += s_pad
			s_end = mem64[s_enc + WavEncoder.header_off]
			s_end += t0

			// t0 = total file bytes; riff_payload = t0 - 8
			t0 -= 8

			t1 = mem32[s_enc + WavEncoder.is_rf64]
			if t1 ~= 0 then
				// Patch ds64 body at header_off + 20: riff_size(8), data_size(8), sample_count(8)
				mem64[stack + frame.patch] = t0
				t1 = mem64[s_enc + WavEncoder.data_bytes]
				mem64[stack + frame.patch + 8] = t1
				t1 = mem64[s_enc + WavEncoder.frames_written]
				mem64[stack + frame.patch + 16] = t1

				a0 = s_sink
				a1 = mem64[s_enc + WavEncoder.header_off]
				a1 += 20
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if r0 <s 0 then
					goto .done
				end

				a0 = s_sink
				addr_stack @a1, frame.patch
				a2 = 24
				invoke astream.sink_write_all
				if r0 <s 0 then
					goto .done
				end
			else
				// Patch RIFF size at header_off + 4 (reject > 4 GiB in non-RF64 mode)
				movi @t1, _U32_MAX
				if t0 >u t1 then
					r0 = at.Status.OVERFLOW
					goto .done
				end
				mem32[stack + frame.patch] = t0

				a0 = s_sink
				a1 = mem64[s_enc + WavEncoder.header_off]
				a1 += 4
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if r0 <s 0 then
					goto .done
				end

				a0 = s_sink
				addr_stack @a1, frame.patch
				a2 = 4
				invoke astream.sink_write_all
				if r0 <s 0 then
					goto .done
				end

				// Patch data chunk size at header_off + data_size_off
				t0 = mem64[s_enc + WavEncoder.data_bytes]
				movi @t1, _U32_MAX
				if t0 >u t1 then
					r0 = at.Status.OVERFLOW
					goto .done
				end
				mem32[stack + frame.patch] = t0

				a0 = s_sink
				a1 = mem64[s_enc + WavEncoder.header_off]
				t0 = mem64[s_enc + WavEncoder.data_size_off]
				a1 += t0
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if r0 <s 0 then
					goto .done
				end

				a0 = s_sink
				addr_stack @a1, frame.patch
				a2 = 4
				invoke astream.sink_write_all
				if r0 <s 0 then
					goto .done
				end
			end

			// Seek back to end of stream
			a0 = s_sink
			a1 = s_end
			a2 = at.SeekWhence.SET
			invoke astream.sink_seek
			if r0 <s 0 then
				goto .done
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// fill_encoder_ops(arg0=out_ops)
fill_encoder_ops:
	do
		let out @ abi.arg0, t0 @ abi.t0

		if out == 0 then
			ret
		end
		t0 = at.CodecId.WAV
		mem32[out + at.EncoderOps.codec_id] = t0
		t0 = 0
		mem32[out + at.EncoderOps._pad] = t0
		addr.near @t0, enc_query_scratch
		mem64[out + at.EncoderOps.query_scratch] = t0
		addr.near @t0, enc_open
		mem64[out + at.EncoderOps.open] = t0
		addr.near @t0, enc_write_f32
		mem64[out + at.EncoderOps.write_f32] = t0
		addr.near @t0, enc_write_i16
		mem64[out + at.EncoderOps.write_i16] = t0
		addr.near @t0, enc_finish
		mem64[out + at.EncoderOps.finish] = t0
		ret
	end

end
