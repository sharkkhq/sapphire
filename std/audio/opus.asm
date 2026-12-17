// std/audio/opus.asm — Layer 1: Freestanding RFC 6716 Opus Framing / Hybrid / PLC & RFC 7845 OggOpus Decoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/{types,ogg,pcm,opus_ec,opus_celt,opus_silk}.asm, std/math_f64_bits.asm
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import, pin-safe.
// Regions: rodata (align=16), text (align=16)

module_version 1, 0, 0

import "types.asm" as at
import "ogg.asm" as ogg
import "pcm.asm" as pcm
import "../math_f64_bits.asm" as fb
import "opus_ec.asm" as ec
import "opus_celt.asm" as celt
import "opus_silk.asm" as silk

// ============================================================================
// Public Constants
// ============================================================================

enum Mode
	SILK = 0
	HYBRID = 1
	CELT = 2
end

enum Bandwidth
	NB = 0
	MB = 1
	WB = 2
	SWB = 3
	FB = 4
end

SAMPLE_RATE = 48000
MAX_FRAME_SAMPLES = 5760
PRE_ROLL_SAMPLES = 3840

RAW_SCRATCH_BYTES = 153600
STREAM_SCRATCH_BYTES = 481280

// ============================================================================
// Internal Scratch Layout & Constants
// ============================================================================

_CELT_SCRATCH_BYTES = 73728
_SILK_SCRATCH_BYTES = 16384

_RAW_OFF_CELT = 0
_RAW_OFF_SILK = 73728
_RAW_OFF_SILK_TMP = 90112
_RAW_OFF_CELT_TMP = 98304
_RAW_OFF_FRAME_OFFS = 106496
_RAW_OFF_FRAME_LENS = 106752
_RAW_OFF_I16_STAGE = 107008
_RAW_OFF_END = 153088

assert _RAW_OFF_CELT + _CELT_SCRATCH_BYTES == _RAW_OFF_SILK
assert _RAW_OFF_SILK + _SILK_SCRATCH_BYTES == _RAW_OFF_SILK_TMP
assert _RAW_OFF_END <= RAW_SCRATCH_BYTES

_STR_OFF_RAW = 0
_STR_OFF_OGG_PAGE = 153600
_STR_OGG_PAGE_CAP = 65536
_STR_OFF_PKT_BUF = 219136
_STR_PKT_BUF_CAP = 65536
_STR_OFF_PCM_BUF = 284672
_STR_PCM_BUF_BYTES = 196608

assert _STR_OFF_RAW + RAW_SCRATCH_BYTES == _STR_OFF_OGG_PAGE
assert _STR_OFF_OGG_PAGE + _STR_OGG_PAGE_CAP == _STR_OFF_PKT_BUF
assert _STR_OFF_PKT_BUF + _STR_PKT_BUF_CAP == _STR_OFF_PCM_BUF
assert _STR_OFF_PCM_BUF + _STR_PCM_BUF_BYTES == STREAM_SCRATCH_BYTES

// TOC config entry offsets (8 bytes per config 0..31)
_TOC_ENT_FSIZE = 0
_TOC_ENT_MODE = 2
_TOC_ENT_BW = 3
_TOC_ENT_SILK_FS = 4
_TOC_ENT_SILK_DUR = 5
_TOC_ENT_CELT_START = 6
_TOC_ENT_CELT_END = 7

// Magic constants (LE 32-bit)
_MAGIC_OGGS = 0x5367674F
_MAGIC_OPUS = 0x7375704F
_MAGIC_HEAD = 0x64616548
_MAGIC_TAGS = 0x73676154

// IEEE-754 f64 bit patterns
_F64_ZERO = 0x0000000000000000
_F64_ONE = 0x3FF0000000000000
_F64_TEN = 0x4024000000000000
_F64_5120 = 0x40B4000000000000

// ============================================================================
// Caller-Owned Structs (layout=c + static assertions)
// ============================================================================

struct OpusTocInfo, layout=c
	config: u32
	mode: u32
	bandwidth: u32
	frame_size: u32
	coded_channels: u32
	frame_count: u32
end

assert OpusTocInfo.SIZE == 24
assert OpusTocInfo.ALIGN == 4
assert OpusTocInfo.config == 0
assert OpusTocInfo.mode == 4
assert OpusTocInfo.bandwidth == 8
assert OpusTocInfo.frame_size == 12
assert OpusTocInfo.coded_channels == 16
assert OpusTocInfo.frame_count == 20

struct OpusRawDecoder, layout=c
	celt_dec: celt.CeltDecoder
	silk_dec: silk.SilkDecoder
	scratch: ptr
	scratch_len: usize
	channels: u32
	last_mode: u32
	last_frame_size: u32
	last_bandwidth: u32
	last_coded_ch: u32
	output_gain_q8: i32
	gain_f64: u64
	initialized: u32
	_pad: u32
end

assert OpusRawDecoder.SIZE == 192
assert OpusRawDecoder.ALIGN == 8
assert OpusRawDecoder.celt_dec == 0
assert OpusRawDecoder.silk_dec == 56
assert OpusRawDecoder.scratch == 136
assert OpusRawDecoder.scratch_len == 144
assert OpusRawDecoder.channels == 152
assert OpusRawDecoder.last_mode == 156
assert OpusRawDecoder.last_frame_size == 160
assert OpusRawDecoder.last_bandwidth == 164
assert OpusRawDecoder.last_coded_ch == 168
assert OpusRawDecoder.output_gain_q8 == 172
assert OpusRawDecoder.gain_f64 == 176
assert OpusRawDecoder.initialized == 184

struct OpusDecoder, layout=c
	ogg_st: ogg.SourceStream
	raw: OpusRawDecoder
	info: at.StreamInfo
	scratch: ptr
	scratch_len: usize
	pre_skip: u32
	skip_rem: u32
	pcm_pos: u32
	pcm_len: u32
	input_rate: u32
	output_gain_q8: i32
	mapping_family: u8
	stream_count: u8
	coupled_count: u8
	opened: u8
	eof: u8
	_pad0: u8[3]
	chan_map: u8[8]
	cur_frame: u64
	decoded_granule: u64
	last_page_gran: i64
	header_end_off: u64
end

assert OpusDecoder.SIZE == 440
assert OpusDecoder.ALIGN == 8
assert OpusDecoder.ogg_st == 0
assert OpusDecoder.raw == 96
assert OpusDecoder.info == 288
assert OpusDecoder.scratch == 352
assert OpusDecoder.scratch_len == 360
assert OpusDecoder.pre_skip == 368
assert OpusDecoder.skip_rem == 372
assert OpusDecoder.pcm_pos == 376
assert OpusDecoder.pcm_len == 380
assert OpusDecoder.input_rate == 384
assert OpusDecoder.output_gain_q8 == 388
assert OpusDecoder.mapping_family == 392
assert OpusDecoder.stream_count == 393
assert OpusDecoder.coupled_count == 394
assert OpusDecoder.opened == 395
assert OpusDecoder.eof == 396
assert OpusDecoder.chan_map == 400
assert OpusDecoder.cur_frame == 408
assert OpusDecoder.decoded_granule == 416
assert OpusDecoder.last_page_gran == 424
assert OpusDecoder.header_end_off == 432

// ============================================================================
// Public Contracts (All <= 4 GP args, Hydro FFI annotated, 6-ABI pin-safe)
// ============================================================================

// hydro: function parse_toc(pkt: *const u8, pkt_len: usize, out_toc: *OpusTocInfo): i32
contract parse_toc
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function raw_query_scratch(): usize
contract raw_query_scratch
	inputs none
	outputs abi.ret0
	clobbers none
	stack_max 0
	stack_net 0
end

// hydro: function raw_init(dec: *OpusRawDecoder, channels: u32, scratch: *u8, scratch_len: usize): i32
contract raw_init
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

// hydro: function raw_reset(dec: *OpusRawDecoder)
contract raw_reset
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function raw_decode_f32(dec: *OpusRawDecoder, pkt: *const u8, pkt_len: usize, dst_f32: *f32): isize
contract raw_decode_f32
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 2944
	stack_net 0
end

// hydro: function raw_decode_i16(dec: *OpusRawDecoder, pkt: *const u8, pkt_len: usize, dst_i16: *i16): isize
contract raw_decode_i16
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 3072
	stack_net 0
end

// hydro: function probe(head: *const u8, len: usize): u32
contract probe
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function query_scratch(info: *const at.StreamInfo): usize
contract query_scratch
	inputs abi.arg0
	outputs abi.ret0
	clobbers none
	stack_max 0
	stack_net 0
end

// hydro: function open(dec: *OpusDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract open
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_f32(dec: *OpusDecoder, dst: *f32, max_frames: u32): isize
contract read_f32
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_i16(dec: *OpusDecoder, dst: *i16, max_frames: u32): isize
contract read_i16
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function seek(dec: *OpusDecoder, frame_idx: u64): i32
contract seek
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function reset(dec: *OpusDecoder): i32
contract reset
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function fill_decoder_ops(out_ops: *at.DecoderOps)
contract fill_decoder_ops
	inputs abi.arg0
	outputs none
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts (All <= 4 GP args)
// ============================================================================

contract _zero_bytes
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _copy_bytes
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _udivmod64
	inputs abi.arg0, abi.arg1
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _parse_packet_frames
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract _compute_gain_f64
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _apply_gain_f32
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _sum_hybrid_f32
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _decode_plc_raw
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 2816
	stack_net 0
end

contract _stream_refill
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// ============================================================================
// Read-Only Data: RFC 6716 Table 2 (32 Configs x 8 bytes = 256 bytes)
// Entry layout: u16 frame_size, u8 mode, u8 bw, u8 silk_fs, u8 silk_dur, u8 celt_start, u8 celt_end
// ============================================================================

region rodata, align=16

_toc_table:
	// 0..3: SILK-only NB (8 kHz), 10/20/40/60 ms
	byte 0xE0, 0x01, Mode.SILK, Bandwidth.NB, 8, 10, 0, 0
	byte 0xC0, 0x03, Mode.SILK, Bandwidth.NB, 8, 20, 0, 0
	byte 0x80, 0x07, Mode.SILK, Bandwidth.NB, 8, 40, 0, 0
	byte 0x40, 0x0B, Mode.SILK, Bandwidth.NB, 8, 60, 0, 0
	// 4..7: SILK-only MB (12 kHz), 10/20/40/60 ms
	byte 0xE0, 0x01, Mode.SILK, Bandwidth.MB, 12, 10, 0, 0
	byte 0xC0, 0x03, Mode.SILK, Bandwidth.MB, 12, 20, 0, 0
	byte 0x80, 0x07, Mode.SILK, Bandwidth.MB, 12, 40, 0, 0
	byte 0x40, 0x0B, Mode.SILK, Bandwidth.MB, 12, 60, 0, 0
	// 8..11: SILK-only WB (16 kHz), 10/20/40/60 ms
	byte 0xE0, 0x01, Mode.SILK, Bandwidth.WB, 16, 10, 0, 0
	byte 0xC0, 0x03, Mode.SILK, Bandwidth.WB, 16, 20, 0, 0
	byte 0x80, 0x07, Mode.SILK, Bandwidth.WB, 16, 40, 0, 0
	byte 0x40, 0x0B, Mode.SILK, Bandwidth.WB, 16, 60, 0, 0
	// 12..13: Hybrid SWB (16 kHz SILK + CELT 17..19), 10/20 ms
	byte 0xE0, 0x01, Mode.HYBRID, Bandwidth.SWB, 16, 10, 17, 19
	byte 0xC0, 0x03, Mode.HYBRID, Bandwidth.SWB, 16, 20, 17, 19
	// 14..15: Hybrid FB (16 kHz SILK + CELT 17..21), 10/20 ms
	byte 0xE0, 0x01, Mode.HYBRID, Bandwidth.FB, 16, 10, 17, 21
	byte 0xC0, 0x03, Mode.HYBRID, Bandwidth.FB, 16, 20, 17, 21
	// 16..19: CELT-only NB (0..13), 2.5/5/10/20 ms
	byte 0x78, 0x00, Mode.CELT, Bandwidth.NB, 0, 0, 0, 13
	byte 0xF0, 0x00, Mode.CELT, Bandwidth.NB, 0, 0, 0, 13
	byte 0xE0, 0x01, Mode.CELT, Bandwidth.NB, 0, 0, 0, 13
	byte 0xC0, 0x03, Mode.CELT, Bandwidth.NB, 0, 0, 0, 13
	// 20..23: CELT-only WB (0..17), 2.5/5/10/20 ms
	byte 0x78, 0x00, Mode.CELT, Bandwidth.WB, 0, 0, 0, 17
	byte 0xF0, 0x00, Mode.CELT, Bandwidth.WB, 0, 0, 0, 17
	byte 0xE0, 0x01, Mode.CELT, Bandwidth.WB, 0, 0, 0, 17
	byte 0xC0, 0x03, Mode.CELT, Bandwidth.WB, 0, 0, 0, 17
	// 24..27: CELT-only SWB (0..19), 2.5/5/10/20 ms
	byte 0x78, 0x00, Mode.CELT, Bandwidth.SWB, 0, 0, 0, 19
	byte 0xF0, 0x00, Mode.CELT, Bandwidth.SWB, 0, 0, 0, 19
	byte 0xE0, 0x01, Mode.CELT, Bandwidth.SWB, 0, 0, 0, 19
	byte 0xC0, 0x03, Mode.CELT, Bandwidth.SWB, 0, 0, 0, 19
	// 28..31: CELT-only FB (0..21), 2.5/5/10/20 ms
	byte 0x78, 0x00, Mode.CELT, Bandwidth.FB, 0, 0, 0, 21
	byte 0xF0, 0x00, Mode.CELT, Bandwidth.FB, 0, 0, 0, 21
	byte 0xE0, 0x01, Mode.CELT, Bandwidth.FB, 0, 0, 0, 21
	byte 0xC0, 0x03, Mode.CELT, Bandwidth.FB, 0, 0, 0, 21

end

// ============================================================================
// Executable Text Region
// ============================================================================

region text, align=16

// _zero_bytes(dst: *u8, len: usize)
_zero_bytes:
	do
		let dst @ abi.arg0, n @ abi.arg1
		let i @ abi.t0, z @ abi.t1

		i = 0
		z = 0
		while i <u n do
			mem8[dst + i] = z
			i += 1
		end
		ret
	end

// _copy_bytes(dst: *u8, src: *const u8, len: usize)
_copy_bytes:
	do
		let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
		let i @ abi.t0, b @ abi.t1

		i = 0
		while i <u n do
			b = mem8[src + i]
			mem8[dst + i] = b
			i += 1
		end
		ret
	end

// _udivmod64(num: u64, den: u64) -> (quot: abi.ret0, rem: abi.ret1)
_udivmod64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_num @ abi.s0, s_den @ abi.s1, s_q @ abi.s2, s_r @ abi.s3, s_bit @ abi.s4

		if den == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_num = num
			s_den = den
			s_q = 0
			s_r = 0
			s_bit = 64

			while s_bit >u 0 do
				s_bit -= 1
				s_r <<= 1
				t0 = s_num
				t0 >>= 63
				s_r |= t0
				s_num <<= 1
				s_q <<= 1
				if s_r >=u s_den then
					s_r -= s_den
					s_q |= 1
				end
			end

			r0 = s_q
			r1 = s_r
		end
		ret
	end

// _compute_gain_f64(gain_q8: i32) -> f64 bits (10^(gain_q8 / 5120.0))
_compute_gain_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let t0 @ abi.t0

		t0 = sext32(a0)
		if t0 == 0 then
			movi @r0, _F64_ONE
			ret
		end

		frame save abi.lr, align 16
			a0 = t0
			invoke fb.from_i64
			a0 := r0
			movi @a1, _F64_5120
			invoke fb.div
			a1 = r0
			movi @a0, _F64_TEN
			invoke fb.pow
		end
		ret
	end

// _apply_gain_f32(buf: *f32, samples: usize, gain_f64: u64)
_apply_gain_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let s_buf @ abi.s0, s_n @ abi.s1, s_gain @ abi.s2, s_i @ abi.s3

		if a0 == 0 then
			ret
		end
		if a1 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(vprod: u64), align 16
			s_buf = a0
			s_n = a1
			s_gain = a2
			s_i = 0

			while s_i <u s_n do
				a0 = mem32[s_buf + s_i * 4]
				invoke fb.from_f32
				a0 := r0
				a1 = s_gain
				invoke fb.mul
				mem64[stack + frame.vprod] = r0
				a0 := r0
				invoke fb.is_finite
				if r0 == 0 then
					t0 = 0
				else
					a0 = mem64[stack + frame.vprod]
					invoke fb.to_f32
					t0 = r0
				end
				mem32[s_buf + s_i * 4] = t0:32
				s_i += 1
			end
		end
		ret
	end

// _sum_hybrid_f32(dst: *f32, silk_buf: *const f32, celt_buf: *const f32, samples: usize)
// NaN-safe finite sum dst[i] = finite(silk_buf[i] + celt_buf[i])
_sum_hybrid_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let s_dst @ abi.s0, s_silk @ abi.s1, s_celt @ abi.s2, s_n @ abi.s3, s_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(va: u64, vsum: u64), align 16
			s_dst = a0
			s_silk = a1
			s_celt = a2
			s_n = a3
			s_i = 0

			while s_i <u s_n do
				a0 = mem32[s_silk + s_i * 4]
				invoke fb.from_f32
				mem64[stack + frame.va] = r0

				a0 = mem32[s_celt + s_i * 4]
				invoke fb.from_f32
				a1 = r0
				a0 = mem64[stack + frame.va]
				invoke fb.add
				mem64[stack + frame.vsum] = r0

				a0 := r0
				invoke fb.is_finite
				if r0 == 0 then
					t0 = 0
				else
					a0 = mem64[stack + frame.vsum]
					invoke fb.to_f32
					t0 = r0
				end
				mem32[s_dst + s_i * 4] = t0:32
				s_i += 1
			end
		end
		ret
	end

// _parse_packet_frames(pkt: *const u8, pkt_len: usize, out_offs: *u32, out_lens: *u32) -> i32 (M >= 1 or Status < 0)
_parse_packet_frames:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_pkt @ abi.s0, s_len @ abi.s1, s_offs @ abi.s2, s_lens @ abi.s3, s_pos @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.CORRUPT
			ret
		end
		movi @t0, 0x0FFFFFFF
		if a1 >u t0 then
			r0 = at.Status.CORRUPT
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fsize: u64, mcnt: u64, pend: u64, vbr_flag: u64, sum_len: u64, idx: u64), align 16
			s_pkt = a0
			s_len = a1
			s_offs = a2
			s_lens = a3

			// Look up frame_size for config = (pkt[0] >> 3) & 31
			t0 = mem8[s_pkt]
			t1 = t0
			t1 >>= 3
			t1 &= 31
			t1 <<= 3
			addr.near @a0, _toc_table
			t1 += a0
			t1 = mem16[t1 + _TOC_ENT_FSIZE]
			mem64[stack + frame.fsize] = t1

			t0 &= 3
			s_pos = 1

			// ---- Code 0: 1 frame ----
			if t0 == 0 then
				t1 = s_len
				t1 -= 1
				if s_offs ~= 0 then
					a0 = 1
					mem32[s_offs] = a0:32
				end
				if s_lens ~= 0 then
					mem32[s_lens] = t1:32
				end
				r0 = 1
				goto .ppf_done
			end

			// ---- Code 1: 2 equal-sized CBR frames ----
			if t0 == 1 then
				t1 = s_len
				t1 -= 1
				a0 = t1
				a0 &= 1
				if a0 ~= 0 then
					r0 = at.Status.CORRUPT
					goto .ppf_done
				end
				t1 >>= 1
				if s_offs ~= 0 then
					a0 = 1
					mem32[s_offs] = a0:32
					a0 = 1
					a0 += t1
					mem32[s_offs + 4] = a0:32
				end
				if s_lens ~= 0 then
					mem32[s_lens] = t1:32
					mem32[s_lens + 4] = t1:32
				end
				r0 = 2
				goto .ppf_done
			end

			// ---- Code 2: 2 VBR frames ----
			if t0 == 2 then
				if s_pos >=u s_len then
					r0 = at.Status.CORRUPT
					goto .ppf_done
				end
				t1 = mem8[s_pkt + s_pos]
				s_pos += 1
				if t1 >=u 252 then
					if s_pos >=u s_len then
						r0 = at.Status.CORRUPT
						goto .ppf_done
					end
					a0 = mem8[s_pkt + s_pos]
					s_pos += 1
					a0 <<= 2
					t1 += a0
				end
				a0 = s_len
				a0 -= s_pos
				if t1 >u a0 then
					r0 = at.Status.CORRUPT
					goto .ppf_done
				end
				a0 -= t1
				if s_offs ~= 0 then
					mem32[s_offs] = s_pos:32
					a1 = s_pos
					a1 += t1
					mem32[s_offs + 4] = a1:32
				end
				if s_lens ~= 0 then
					mem32[s_lens] = t1:32
					mem32[s_lens + 4] = a0:32
				end
				r0 = 2
				goto .ppf_done
			end

			// ---- Code 3: Arbitrary M frames (1..48), CBR or VBR, optional padding ----
			if s_pos >=u s_len then
				r0 = at.Status.CORRUPT
				goto .ppf_done
			end
			t0 = mem8[s_pkt + s_pos]
			s_pos += 1

			// v = (b >> 7) & 1
			t1 = t0
			t1 >>= 7
			t1 &= 1
			mem64[stack + frame.vbr_flag] = t1

			// M = b & 63
			a0 = t0
			a0 &= 63
			if a0 == 0 then
				r0 = at.Status.CORRUPT
				goto .ppf_done
			end
			if a0 >u 48 then
				r0 = at.Status.CORRUPT
				goto .ppf_done
			end
			mem64[stack + frame.mcnt] = a0

			// Total packet duration must not exceed 120 ms (5760 samples)
			t1 = mem64[stack + frame.fsize]
			t1 *= a0
			movi @a0, MAX_FRAME_SAMPLES
			if t1 >u a0 then
				r0 = at.Status.CORRUPT
				goto .ppf_done
			end

			// Optional padding: p = (b >> 6) & 1
			t0 >>= 6
			t0 &= 1
			if t0 ~= 0 then
				a1 = 0
				.ppf_pad_loop:
				if s_pos >=u s_len then
					r0 = at.Status.CORRUPT
					goto .ppf_done
				end
				t1 = mem8[s_pkt + s_pos]
				s_pos += 1
				if t1 == 255 then
					a1 += 254
					t0 = s_len
					t0 -= s_pos
					if a1 >u t0 then
						r0 = at.Status.CORRUPT
						goto .ppf_done
					end
					goto .ppf_pad_loop
				end
				a1 += t1
				t0 = s_len
				t0 -= s_pos
				if a1 >u t0 then
					r0 = at.Status.CORRUPT
					goto .ppf_done
				end
				t0 = s_len
				t0 -= a1
				mem64[stack + frame.pend] = t0
			else
				mem64[stack + frame.pend] = s_len
			end

			t0 = mem64[stack + frame.vbr_flag]
			if t0 == 0 then
				// Code 3 CBR: remaining payload bytes must divide evenly by M
				a0 = mem64[stack + frame.pend]
				a0 -= s_pos
				a1 = mem64[stack + frame.mcnt]
				invoke _udivmod64
				if r1 ~= 0 then
					r0 = at.Status.CORRUPT
					goto .ppf_done
				end
				// a1 = frame_len (preserve before writing a0, which aliases r0 on aapcs64)
				a1 = r0
				t0 = 0
				t1 = mem64[stack + frame.mcnt]
				a0 = s_pos
				while t0 <u t1 do
					if s_offs ~= 0 then
						mem32[s_offs + t0 * 4] = a0:32
					end
					if s_lens ~= 0 then
						mem32[s_lens + t0 * 4] = a1:32
					end
					a0 += a1
					t0 += 1
				end
				r0 = t1
				goto .ppf_done
			end

			// Code 3 VBR: read M - 1 frame lengths
			t0 = 0
			mem64[stack + frame.sum_len] = t0
			mem64[stack + frame.idx] = t0
			a1 = mem64[stack + frame.mcnt]
			a1 -= 1
			a2 = mem64[stack + frame.pend]

			while t0 <u a1 do
				if s_pos >=u a2 then
					r0 = at.Status.CORRUPT
					goto .ppf_done
				end
				t1 = mem8[s_pkt + s_pos]
				s_pos += 1
				if t1 >=u 252 then
					if s_pos >=u a2 then
						r0 = at.Status.CORRUPT
						goto .ppf_done
					end
					a0 = mem8[s_pkt + s_pos]
					s_pos += 1
					a0 <<= 2
					t1 += a0
				end
				if s_lens ~= 0 then
					mem32[s_lens + t0 * 4] = t1:32
				end
				a0 = mem64[stack + frame.sum_len]
				a0 += t1
				mem64[stack + frame.sum_len] = a0
				t0 += 1
			end

			a0 = a2
			a0 -= s_pos
			t1 = mem64[stack + frame.sum_len]
			if t1 >u a0 then
				r0 = at.Status.CORRUPT
				goto .ppf_done
			end
			a0 -= t1
			if s_lens ~= 0 then
				mem32[s_lens + a1 * 4] = a0:32
			end

			if s_offs ~= 0 then
				t0 = 0
				t1 = mem64[stack + frame.mcnt]
				a0 = s_pos
				while t0 <u t1 do
					mem32[s_offs + t0 * 4] = a0:32
					if s_lens ~= 0 then
						a1 = mem32[s_lens + t0 * 4]
						a0 += a1
					end
					t0 += 1
				end
			end

			r0 = mem64[stack + frame.mcnt]

			.ppf_done:
		end
		ret
	end

// ============================================================================
// Public Raw RFC 6716 API
// ============================================================================

// parse_toc(pkt: *const u8, pkt_len: usize, out_toc: *OpusTocInfo) -> i32
parse_toc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_pkt @ abi.s0, s_len @ abi.s1, s_out @ abi.s2

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.CORRUPT
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_pkt = a0
			s_len = a1
			s_out = a2

			a0 = s_pkt
			a1 = s_len
			a2 = 0
			a3 = 0
			invoke _parse_packet_frames
			if r0 <s 0 then
				goto .pt_done
			end

			mem32[s_out + OpusTocInfo.frame_count] = r0:32

			t0 = mem8[s_pkt]
			// config = (toc >> 3) & 31
			t1 = t0
			t1 >>= 3
			t1 &= 31
			mem32[s_out + OpusTocInfo.config] = t1:32

			// coded_channels = ((toc >> 2) & 1) + 1
			a0 = t0
			a0 >>= 2
			a0 &= 1
			a0 += 1
			mem32[s_out + OpusTocInfo.coded_channels] = a0:32

			// Look up mode, bandwidth, frame_size from _toc_table
			t1 <<= 3
			addr.near @a0, _toc_table
			t1 += a0
			a0 = mem8[t1 + _TOC_ENT_MODE]
			mem32[s_out + OpusTocInfo.mode] = a0:32
			a0 = mem8[t1 + _TOC_ENT_BW]
			mem32[s_out + OpusTocInfo.bandwidth] = a0:32
			a0 = mem16[t1 + _TOC_ENT_FSIZE]
			mem32[s_out + OpusTocInfo.frame_size] = a0:32

			r0 = at.Status.OK
			.pt_done:
		end
		ret
	end

// raw_query_scratch() -> usize
raw_query_scratch:
	do
		let r0 @ abi.ret0
		movi @r0, RAW_SCRATCH_BYTES
		ret
	end

// raw_init(dec: *OpusRawDecoder, channels: u32, scratch: *u8, scratch_len: usize) -> i32
raw_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_ch @ abi.s1, s_scr @ abi.s2, s_slen @ abi.s3

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 <u 1 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 >u 2 then
			r0 = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			r0 = at.Status.BUFFER
			ret
		end
		movi @t0, RAW_SCRATCH_BYTES
		if a3 <u t0 then
			r0 = at.Status.BUFFER
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_dec = a0
			s_ch = a1
			s_scr = a2
			s_slen = a3

			a0 = s_dec
			a1 = OpusRawDecoder.SIZE
			invoke _zero_bytes

			mem64[s_dec + OpusRawDecoder.scratch] = s_scr
			mem64[s_dec + OpusRawDecoder.scratch_len] = s_slen
			mem32[s_dec + OpusRawDecoder.channels] = s_ch:32

			t0 = Mode.CELT
			mem32[s_dec + OpusRawDecoder.last_mode] = t0:32
			t0 = 960
			mem32[s_dec + OpusRawDecoder.last_frame_size] = t0:32
			t0 = Bandwidth.FB
			mem32[s_dec + OpusRawDecoder.last_bandwidth] = t0:32
			mem32[s_dec + OpusRawDecoder.last_coded_ch] = s_ch:32
			t0 = 0
			mem32[s_dec + OpusRawDecoder.output_gain_q8] = t0:32
			movi @t0, _F64_ONE
			mem64[s_dec + OpusRawDecoder.gain_f64] = t0

			// Init CELT sub-decoder
			a0 = s_dec
			a0 += OpusRawDecoder.celt_dec
			a1 = s_ch
			a2 = s_scr
			movi @a3, _CELT_SCRATCH_BYTES
			invoke celt.init
			if r0 <s 0 then
				goto .ri_done
			end

			// Init SILK sub-decoder
			a0 = s_dec
			a0 += OpusRawDecoder.silk_dec
			a1 = s_ch
			a2 = s_scr
			movi @t0, _RAW_OFF_SILK
			a2 += t0
			movi @a3, _SILK_SCRATCH_BYTES
			invoke silk.init
			if r0 <s 0 then
				goto .ri_done
			end

			t0 = 1
			mem32[s_dec + OpusRawDecoder.initialized] = t0:32
			r0 = at.Status.OK

			.ri_done:
		end
		ret
	end

// raw_reset(dec: *OpusRawDecoder)
raw_reset:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0
		let s_dec @ abi.s0

		if a0 == 0 then
			ret
		end
		t0 = mem32[a0 + OpusRawDecoder.initialized]
		if t0 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, align 16
			s_dec = a0

			a0 = s_dec
			a0 += OpusRawDecoder.celt_dec
			invoke celt.reset

			a0 = s_dec
			a0 += OpusRawDecoder.silk_dec
			invoke silk.reset

			t0 = Mode.CELT
			mem32[s_dec + OpusRawDecoder.last_mode] = t0:32
			t0 = 960
			mem32[s_dec + OpusRawDecoder.last_frame_size] = t0:32
			t0 = Bandwidth.FB
			mem32[s_dec + OpusRawDecoder.last_bandwidth] = t0:32
			t0 = mem32[s_dec + OpusRawDecoder.channels]
			mem32[s_dec + OpusRawDecoder.last_coded_ch] = t0:32
		end
		ret
	end

// _decode_plc_raw(dec: *OpusRawDecoder, dst_f32: *f32) -> isize
_decode_plc_raw:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_dst @ abi.s1, s_scr @ abi.s2, s_fsize @ abi.s3, s_och @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sdesc: silk.SilkFrameDesc, cdesc: celt.CeltFrameDesc, mode: u64, bw: u64, cch: u64), align 16
			s_dec = a0
			s_dst = a1
			s_scr = mem64[s_dec + OpusRawDecoder.scratch]
			s_fsize = mem32[s_dec + OpusRawDecoder.last_frame_size]
			if s_fsize == 0 then
				s_fsize = 960
			end
			s_och = mem32[s_dec + OpusRawDecoder.channels]
			t0 = mem32[s_dec + OpusRawDecoder.last_mode]
			mem64[stack + frame.mode] = t0
			t0 = mem32[s_dec + OpusRawDecoder.last_bandwidth]
			mem64[stack + frame.bw] = t0
			t0 = mem32[s_dec + OpusRawDecoder.last_coded_ch]
			if t0 <u 1 then
				t0 = s_och
			end
			if t0 >u 2 then
				t0 = 2
			end
			mem64[stack + frame.cch] = t0

			t0 = mem64[stack + frame.mode]
			if t0 == Mode.SILK then
				// SILK PLC
				t1 = 0
				mem64[stack + frame.sdesc + silk.SilkFrameDesc.ec] = t1
				mem64[stack + frame.sdesc + silk.SilkFrameDesc.dst_f32] = s_dst
				t1 = mem64[stack + frame.bw]
				if t1 == Bandwidth.NB then
					a0 = 8
				else
					if t1 == Bandwidth.MB then
						a0 = 12
					else
						a0 = 16
					end
				end
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.fs_khz] = a0:32
				// dur_ms = fsize / 48 (480->10, 960->20, 1920->40, 2880->60)
				match s_fsize
					when 480 then
						a0 = 10
					when 1920 then
						a0 = 40
					when 2880 then
						a0 = 60
					else
						a0 = 20
						s_fsize = 960
				end
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.duration_ms] = a0:32
				a0 = mem64[stack + frame.cch]
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.coded_channels] = a0:32
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.out_channels] = s_och:32
				a0 = 1
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.resample_48k] = a0:32
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.is_plc] = a0:32

				a0 = s_dec
				a0 += OpusRawDecoder.silk_dec
				addr_stack @a1, frame.sdesc
				invoke silk.decode_frame
				if r0 <s 0 then
					goto .plc_done
				end
				goto .plc_gain
			end

			if t0 == Mode.CELT then
				// CELT PLC
				t1 = 0
				mem64[stack + frame.cdesc + celt.CeltFrameDesc.ec] = t1
				mem64[stack + frame.cdesc + celt.CeltFrameDesc.dst_f32] = s_dst
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.frame_size] = s_fsize:32
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.start_band] = t1:32
				t1 = mem64[stack + frame.bw]
				match t1
					when Bandwidth.NB then
						a0 = 13
					when Bandwidth.WB then
						a0 = 17
					when Bandwidth.SWB then
						a0 = 19
					else
						a0 = 21
				end
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.end_band] = a0:32
				a0 = mem64[stack + frame.cch]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.coded_channels] = a0:32
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.out_channels] = s_och:32
				a0 = 1
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.is_plc] = a0:32

				a0 = s_dec
				a0 += OpusRawDecoder.celt_dec
				addr_stack @a1, frame.cdesc
				invoke celt.decode_frame
				if r0 <s 0 then
					goto .plc_done
				end
				goto .plc_gain
			end

			// HYBRID PLC: SILK 16kHz PLC + CELT high-band (17..19|21) PLC summed
			t1 = 0
			mem64[stack + frame.sdesc + silk.SilkFrameDesc.ec] = t1
			movi @t1, _RAW_OFF_SILK_TMP
			t1 += s_scr
			mem64[stack + frame.sdesc + silk.SilkFrameDesc.dst_f32] = t1
			a0 = 16
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.fs_khz] = a0:32
			if s_fsize == 480 then
				a0 = 10
			else
				a0 = 20
				s_fsize = 960
			end
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.duration_ms] = a0:32
			a0 = mem64[stack + frame.cch]
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.coded_channels] = a0:32
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.out_channels] = s_och:32
			a0 = 1
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.resample_48k] = a0:32
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.is_plc] = a0:32

			a0 = s_dec
			a0 += OpusRawDecoder.silk_dec
			addr_stack @a1, frame.sdesc
			invoke silk.decode_frame
			if r0 <s 0 then
				goto .plc_done
			end

			t1 = 0
			mem64[stack + frame.cdesc + celt.CeltFrameDesc.ec] = t1
			movi @t1, _RAW_OFF_CELT_TMP
			t1 += s_scr
			mem64[stack + frame.cdesc + celt.CeltFrameDesc.dst_f32] = t1
			mem32[stack + frame.cdesc + celt.CeltFrameDesc.frame_size] = s_fsize:32
			a0 = 17
			mem32[stack + frame.cdesc + celt.CeltFrameDesc.start_band] = a0:32
			t1 = mem64[stack + frame.bw]
			if t1 == Bandwidth.SWB then
				a0 = 19
			else
				a0 = 21
			end
			mem32[stack + frame.cdesc + celt.CeltFrameDesc.end_band] = a0:32
			a0 = mem64[stack + frame.cch]
			mem32[stack + frame.cdesc + celt.CeltFrameDesc.coded_channels] = a0:32
			mem32[stack + frame.cdesc + celt.CeltFrameDesc.out_channels] = s_och:32
			a0 = 1
			mem32[stack + frame.cdesc + celt.CeltFrameDesc.is_plc] = a0:32

			a0 = s_dec
			a0 += OpusRawDecoder.celt_dec
			addr_stack @a1, frame.cdesc
			invoke celt.decode_frame
			if r0 <s 0 then
				goto .plc_done
			end

			a0 = s_dst
			movi @a1, _RAW_OFF_SILK_TMP
			a1 += s_scr
			movi @a2, _RAW_OFF_CELT_TMP
			a2 += s_scr
			a3 = s_fsize
			a3 *= s_och
			invoke _sum_hybrid_f32

			.plc_gain:
			t0 = mem32[s_dec + OpusRawDecoder.output_gain_q8]
			if t0:32 ~= 0 then
				a0 = s_dst
				a1 = s_fsize
				a1 *= s_och
				a2 = mem64[s_dec + OpusRawDecoder.gain_f64]
				invoke _apply_gain_f32
			end
			r0 = s_fsize

			.plc_done:
		end
		ret
	end

// raw_decode_f32(dec: *OpusRawDecoder, pkt: *const u8, pkt_len: usize, dst_f32: *f32) -> isize
raw_decode_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_pkt @ abi.s1, s_scr @ abi.s2, s_dst @ abi.s3, s_fi @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a3 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + OpusRawDecoder.initialized]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		// Packet Loss Concealment (pkt == 0 || pkt_len == 0)
		if a1 == 0 then
			a1 = a3
			tail_invoke _decode_plc_raw
		end
		if a2 == 0 then
			a1 = a3
			tail_invoke _decode_plc_raw
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ec_st: ec.EcDec, sdesc: silk.SilkFrameDesc, cdesc: celt.CeltFrameDesc, pkt_len: u64, mcnt: u64, mode: u64, fsize: u64, silk_fs: u64, silk_dur: u64, celt_start: u64, celt_end: u64, cch: u64, och: u64, tot_fr: u64, cur_dst: u64, flen: u64), align 16
			s_dec = a0
			s_pkt = a1
			mem64[stack + frame.pkt_len] = a2
			s_dst = a3
			s_scr = mem64[s_dec + OpusRawDecoder.scratch]

			// Parse RFC 6716 packet framing into scratch tables
			a0 = s_pkt
			a1 = mem64[stack + frame.pkt_len]
			movi @a2, _RAW_OFF_FRAME_OFFS
			a2 += s_scr
			movi @a3, _RAW_OFF_FRAME_LENS
			a3 += s_scr
			invoke _parse_packet_frames
			if r0 <s 0 then
				goto .rdf_done
			end
			mem64[stack + frame.mcnt] = r0

			// Decode TOC byte
			t0 = mem8[s_pkt]
			t1 = t0
			t1 >>= 2
			t1 &= 1
			t1 += 1
			mem64[stack + frame.cch] = t1
			mem32[s_dec + OpusRawDecoder.last_coded_ch] = t1:32

			t1 = mem32[s_dec + OpusRawDecoder.channels]
			mem64[stack + frame.och] = t1

			t0 >>= 3
			t0 &= 31
			t0 <<= 3
			addr.near @a0, _toc_table
			t0 += a0

			t1 = mem16[t0 + _TOC_ENT_FSIZE]
			mem64[stack + frame.fsize] = t1
			mem32[s_dec + OpusRawDecoder.last_frame_size] = t1:32

			t1 = mem8[t0 + _TOC_ENT_MODE]
			mem64[stack + frame.mode] = t1

			// Reset inactive sub-decoder on mode transitions before updating last_mode
			a1 = mem32[s_dec + OpusRawDecoder.last_mode]
			if a1 ~= t1 then
				if a1 == Mode.SILK then
					mem64[stack + frame.cur_dst] = t0
					a0 = s_dec
					a0 += OpusRawDecoder.celt_dec
					invoke celt.reset
					t0 = mem64[stack + frame.cur_dst]
				elseif a1 == Mode.CELT then
					mem64[stack + frame.cur_dst] = t0
					a0 = s_dec
					a0 += OpusRawDecoder.silk_dec
					invoke silk.reset
					t0 = mem64[stack + frame.cur_dst]
				end
				t1 = mem64[stack + frame.mode]
			end
			mem32[s_dec + OpusRawDecoder.last_mode] = t1:32

			t1 = mem8[t0 + _TOC_ENT_BW]
			mem32[s_dec + OpusRawDecoder.last_bandwidth] = t1:32

			t1 = mem8[t0 + _TOC_ENT_SILK_FS]
			mem64[stack + frame.silk_fs] = t1
			t1 = mem8[t0 + _TOC_ENT_SILK_DUR]
			mem64[stack + frame.silk_dur] = t1
			t1 = mem8[t0 + _TOC_ENT_CELT_START]
			mem64[stack + frame.celt_start] = t1
			t1 = mem8[t0 + _TOC_ENT_CELT_END]
			mem64[stack + frame.celt_end] = t1

			t0 = 0
			mem64[stack + frame.tot_fr] = t0
			mem64[stack + frame.cur_dst] = s_dst
			s_fi = 0

			.rdf_frame_loop:
			t0 = mem64[stack + frame.mcnt]
			if s_fi >=u t0 then
				goto .rdf_after_frames
			end

			movi @t0, _RAW_OFF_FRAME_OFFS
			t0 += s_scr
			a1 = mem32[t0 + s_fi * 4]
			a1 += s_pkt

			movi @t0, _RAW_OFF_FRAME_LENS
			t0 += s_scr
			a2 = mem32[t0 + s_fi * 4]
			mem64[stack + frame.flen] = a2

			// Zero-byte DTX frame -> output silence
			if a2 == 0 then
				a0 = mem64[stack + frame.cur_dst]
				a1 = mem64[stack + frame.fsize]
				t0 = mem64[stack + frame.och]
				a1 *= t0
				a1 <<= 2
				invoke _zero_bytes
				goto .rdf_next_frame
			end

			// Init shared RFC 6716 range decoder on frame slice
			addr_stack @a0, frame.ec_st
			invoke ec.init
			if r0 <s 0 then
				goto .rdf_done
			end

			t0 = mem64[stack + frame.mode]

			// ---- Mode 0: SILK-only ----
			if t0 == Mode.SILK then
				addr_stack @t1, frame.ec_st
				mem64[stack + frame.sdesc + silk.SilkFrameDesc.ec] = t1
				t1 = mem64[stack + frame.cur_dst]
				mem64[stack + frame.sdesc + silk.SilkFrameDesc.dst_f32] = t1
				t1 = mem64[stack + frame.silk_fs]
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.fs_khz] = t1:32
				t1 = mem64[stack + frame.silk_dur]
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.duration_ms] = t1:32
				t1 = mem64[stack + frame.cch]
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.coded_channels] = t1:32
				t1 = mem64[stack + frame.och]
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.out_channels] = t1:32
				t1 = 1
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.resample_48k] = t1:32
				t1 = 0
				mem32[stack + frame.sdesc + silk.SilkFrameDesc.is_plc] = t1:32

				a0 = s_dec
				a0 += OpusRawDecoder.silk_dec
				addr_stack @a1, frame.sdesc
				invoke silk.decode_frame
				if r0 <s 0 then
					goto .rdf_done
				end
				goto .rdf_next_frame
			end

			// ---- Mode 2: CELT-only ----
			if t0 == Mode.CELT then
				addr_stack @t1, frame.ec_st
				mem64[stack + frame.cdesc + celt.CeltFrameDesc.ec] = t1
				t1 = mem64[stack + frame.cur_dst]
				mem64[stack + frame.cdesc + celt.CeltFrameDesc.dst_f32] = t1
				t1 = mem64[stack + frame.fsize]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.frame_size] = t1:32
				t1 = 0
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.start_band] = t1:32
				t1 = mem64[stack + frame.celt_end]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.end_band] = t1:32
				t1 = mem64[stack + frame.cch]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.coded_channels] = t1:32
				t1 = mem64[stack + frame.och]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.out_channels] = t1:32
				t1 = 0
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.is_plc] = t1:32

				a0 = s_dec
				a0 += OpusRawDecoder.celt_dec
				addr_stack @a1, frame.cdesc
				invoke celt.decode_frame
				if r0 <s 0 then
					goto .rdf_done
				end
				goto .rdf_next_frame
			end

			// ---- Mode 1: Hybrid (SILK WB 16 kHz + CELT 17..19|21 on ONE shared EcDec) ----
			addr_stack @t1, frame.ec_st
			mem64[stack + frame.sdesc + silk.SilkFrameDesc.ec] = t1
			movi @t1, _RAW_OFF_SILK_TMP
			t1 += s_scr
			mem64[stack + frame.sdesc + silk.SilkFrameDesc.dst_f32] = t1
			t1 = 16
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.fs_khz] = t1:32
			t1 = mem64[stack + frame.silk_dur]
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.duration_ms] = t1:32
			t1 = mem64[stack + frame.cch]
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.coded_channels] = t1:32
			t1 = mem64[stack + frame.och]
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.out_channels] = t1:32
			t1 = 1
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.resample_48k] = t1:32
			t1 = 0
			mem32[stack + frame.sdesc + silk.SilkFrameDesc.is_plc] = t1:32

			a0 = s_dec
			a0 += OpusRawDecoder.silk_dec
			addr_stack @a1, frame.sdesc
			invoke silk.decode_frame
			if r0 <s 0 then
				goto .rdf_done
			end

			// RFC 6716 §4.2.5: Hybrid redundancy flag (+ celt_to_silk + redundancy_bytes) before CELT suffix
			addr_stack @a0, frame.ec_st
			invoke ec.tell
			r0 += 37
			t1 = mem64[stack + frame.flen]
			t1 <<= 3
			if r0 <=s t1 then
				addr_stack @a0, frame.ec_st
				a1 = 12
				invoke ec.dec_bit_logp
				if r0 ~= 0 then
					addr_stack @a0, frame.ec_st
					a1 = 1
					invoke ec.dec_bit_logp
					addr_stack @a0, frame.ec_st
					a1 = 256
					invoke ec.dec_uint
					r0 += 2
					t0 = mem32[stack + frame.ec_st + ec.EcDec.storage]
					if r0 >u t0 then
						r0 = at.Status.CORRUPT
						goto .rdf_done
					end
					t0 -= r0
					mem32[stack + frame.ec_st + ec.EcDec.storage] = t0:32
					mem64[stack + frame.flen] = t0
					addr_stack @a0, frame.ec_st
					invoke ec.tell
					t0 = mem64[stack + frame.flen]
					t0 <<= 3
					if r0 >s t0 then
						r0 = at.Status.CORRUPT
						goto .rdf_done
					end
				end
			end

			// Check if range coder still has bits for CELT high-band suffix
			addr_stack @a0, frame.ec_st
			invoke ec.tell
			r0 += 1
			t1 = mem64[stack + frame.flen]
			t1 <<= 3
			if r0 <=s t1 then
				addr_stack @t1, frame.ec_st
				mem64[stack + frame.cdesc + celt.CeltFrameDesc.ec] = t1
				movi @t1, _RAW_OFF_CELT_TMP
				t1 += s_scr
				mem64[stack + frame.cdesc + celt.CeltFrameDesc.dst_f32] = t1
				t1 = mem64[stack + frame.fsize]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.frame_size] = t1:32
				t1 = mem64[stack + frame.celt_start]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.start_band] = t1:32
				t1 = mem64[stack + frame.celt_end]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.end_band] = t1:32
				t1 = mem64[stack + frame.cch]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.coded_channels] = t1:32
				t1 = mem64[stack + frame.och]
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.out_channels] = t1:32
				t1 = 0
				mem32[stack + frame.cdesc + celt.CeltFrameDesc.is_plc] = t1:32

				a0 = s_dec
				a0 += OpusRawDecoder.celt_dec
				addr_stack @a1, frame.cdesc
				invoke celt.decode_frame
				if r0 <s 0 then
					goto .rdf_done
				end

				a0 = mem64[stack + frame.cur_dst]
				movi @a1, _RAW_OFF_SILK_TMP
				a1 += s_scr
				movi @a2, _RAW_OFF_CELT_TMP
				a2 += s_scr
				a3 = mem64[stack + frame.fsize]
				t0 = mem64[stack + frame.och]
				a3 *= t0
				invoke _sum_hybrid_f32
			else
				// Copy SILK output directly if no bits remain for CELT
				a0 = mem64[stack + frame.cur_dst]
				movi @a1, _RAW_OFF_SILK_TMP
				a1 += s_scr
				a2 = mem64[stack + frame.fsize]
				t0 = mem64[stack + frame.och]
				a2 *= t0
				a2 <<= 2
				invoke _copy_bytes
			end

			.rdf_next_frame:
			t0 = mem64[stack + frame.fsize]
			t1 = mem64[stack + frame.tot_fr]
			t1 += t0
			mem64[stack + frame.tot_fr] = t1

			t1 = mem64[stack + frame.och]
			t0 *= t1
			t0 <<= 2
			t1 = mem64[stack + frame.cur_dst]
			t1 += t0
			mem64[stack + frame.cur_dst] = t1

			s_fi += 1
			goto .rdf_frame_loop

			.rdf_after_frames:
			t0 = mem32[s_dec + OpusRawDecoder.output_gain_q8]
			if t0:32 ~= 0 then
				a0 = s_dst
				a1 = mem64[stack + frame.tot_fr]
				t1 = mem64[stack + frame.och]
				a1 *= t1
				a2 = mem64[s_dec + OpusRawDecoder.gain_f64]
				invoke _apply_gain_f32
			end
			r0 = mem64[stack + frame.tot_fr]

			.rdf_done:
		end
		ret
	end

// raw_decode_i16(dec: *OpusRawDecoder, pkt: *const u8, pkt_len: usize, dst_i16: *i16) -> isize
raw_decode_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_dst @ abi.s1, s_stage @ abi.s2, s_nf @ abi.s3

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a3 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + OpusRawDecoder.initialized]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_dec = a0
			s_dst = a3
			s_stage = mem64[s_dec + OpusRawDecoder.scratch]
			movi @t0, _RAW_OFF_I16_STAGE
			s_stage += t0

			a0 = s_dec
			a3 = s_stage
			invoke raw_decode_f32
			if r0 <=s 0 then
				goto .rdi_done
			end
			s_nf = r0

			a0 = s_dst
			a1 = s_stage
			a2 = s_nf
			t0 = mem32[s_dec + OpusRawDecoder.channels]
			a2 *= t0
			a3 = at.SampleFormat.I16
			invoke pcm.from_f32
			if r0 <s 0 then
				goto .rdi_done
			end
			r0 = s_nf

			.rdi_done:
		end
		ret
	end

// ============================================================================
// Public RFC 7845 OggOpus Streaming Container & DecoderOps API
// ============================================================================

// probe(head: *const u8, len: usize) -> u32
probe:
	do
		let head @ abi.arg0, len @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		if head == 0 then
			r0 = 0
			ret
		end
		if len <u 36 then
			r0 = 0
			ret
		end

		// Verify "OggS" at +0
		t0 = mem32[head]
		movi @t1, _MAGIC_OGGS
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end

		// First packet begins at 27 + head[26]; require 8 bytes for "OpusHead"
		t0 = mem8[head + 26]
		t0 += 27
		t1 = t0
		t1 += 8
		if t1 >u len then
			r0 = 0
			ret
		end

		t0 += head
		t1 = mem32[t0]
		movi @len, _MAGIC_OPUS
		if t1:32 ~= len:32 then
			r0 = 0
			ret
		end
		t1 = mem32[t0 + 4]
		movi @len, _MAGIC_HEAD
		if t1:32 ~= len:32 then
			r0 = 0
			ret
		end

		r0 = 95
		ret
	end

// query_scratch(info: *const at.StreamInfo) -> usize
query_scratch:
	do
		let r0 @ abi.ret0
		movi @r0, STREAM_SCRATCH_BYTES
		ret
	end

// open(dec: *OpusDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo) -> i32
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_src @ abi.s1, s_scr @ abi.s2, s_out @ abi.s3, s_pkt @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			r0 = at.Status.BUFFER
			ret
		end

		t0 = mem64[a2 + at.ScratchSlice.buf]
		t1 = mem64[a2 + at.ScratchSlice.len]
		if t0 == 0 then
			r0 = at.Status.BUFFER
			ret
		end
		movi @a2, STREAM_SCRATCH_BYTES
		if t1 <u a2 then
			r0 = at.Status.BUFFER
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkt_len: u64, slen: u64, ch: u64, preskip: u64, gain_q8: u64, map_fam: u64), align 16
			s_dec = a0
			s_src = a1
			s_scr = t0
			mem64[stack + frame.slen] = t1
			s_out = a3

			// Zero decoder struct
			a0 = s_dec
			a1 = OpusDecoder.SIZE
			invoke _zero_bytes

			mem64[s_dec + OpusDecoder.scratch] = s_scr
			t0 = mem64[stack + frame.slen]
			mem64[s_dec + OpusDecoder.scratch_len] = t0

			// Initialize Ogg SourceStream
			a0 = s_dec
			a1 = s_src
			a2 = s_scr
			movi @t0, _STR_OFF_OGG_PAGE
			a2 += t0
			movi @a3, _STR_OGG_PAGE_CAP
			invoke ogg.source_init
			if r0 <s 0 then
				goto .op_done
			end

			movi @s_pkt, _STR_OFF_PKT_BUF
			s_pkt += s_scr

			// ---- Packet 0: OpusHead (RFC 7845 §5.1) ----
			a0 = s_dec
			a1 = s_pkt
			movi @a2, _STR_PKT_BUF_CAP
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0 ~= ogg.PKT_OK then
				r0 = at.Status.CORRUPT
				goto .op_done
			end

			t0 = mem64[stack + frame.pkt_len]
			if t0 <u 19 then
				r0 = at.Status.CORRUPT
				goto .op_done
			end

			// Validate "OpusHead"
			t0 = mem32[s_pkt]
			movi @t1, _MAGIC_OPUS
			if t0:32 ~= t1:32 then
				r0 = at.Status.CORRUPT
				goto .op_done
			end
			t0 = mem32[s_pkt + 4]
			movi @t1, _MAGIC_HEAD
			if t0:32 ~= t1:32 then
				r0 = at.Status.CORRUPT
				goto .op_done
			end

			// Version: upper nibble must be 0 (RFC 7845 §5.1)
			t0 = mem8[s_pkt + 8]
			t0 &= 0xF0
			if t0 ~= 0 then
				r0 = at.Status.UNSUPPORTED
				goto .op_done
			end

			// Channel count (must be >= 1)
			t0 = mem8[s_pkt + 9]
			if t0 == 0 then
				r0 = at.Status.CORRUPT
				goto .op_done
			end
			mem64[stack + frame.ch] = t0

			// Pre-skip (u16 LE), input sample rate (u32 LE), output gain (i16 LE Q7.8)
			t0 = mem16[s_pkt + 10]
			mem64[stack + frame.preskip] = t0
			mem32[s_dec + OpusDecoder.pre_skip] = t0:32
			mem32[s_dec + OpusDecoder.skip_rem] = t0:32

			t0 = mem32[s_pkt + 12]
			mem32[s_dec + OpusDecoder.input_rate] = t0:32

			t0 = mem16[s_pkt + 16]
			t0 = sext16(t0)
			mem64[stack + frame.gain_q8] = t0
			mem32[s_dec + OpusDecoder.output_gain_q8] = t0:32

			// Channel mapping family
			t0 = mem8[s_pkt + 18]
			mem64[stack + frame.map_fam] = t0
			mem8[s_dec + OpusDecoder.mapping_family] = t0

			if t0 == 0 then
				t1 = mem64[stack + frame.ch]
				if t1 >u 2 then
					r0 = at.Status.CORRUPT
					goto .op_done
				end
				a0 = 1
				mem8[s_dec + OpusDecoder.stream_count] = a0
				a0 = t1
				a0 -= 1
				mem8[s_dec + OpusDecoder.coupled_count] = a0
				a0 = 0
				mem8[s_dec + OpusDecoder.chan_map + 0] = a0
				a0 = 1
				mem8[s_dec + OpusDecoder.chan_map + 1] = a0
			else
				if t0 == 1 then
					// Single-stream decoder supports 1..2 channels under mapping family 1 (reject >2ch multistream explicitly)
					t1 = mem64[stack + frame.ch]
					if t1 >u 2 then
						r0 = at.Status.UNSUPPORTED
						goto .op_done
					end
					a0 = t1
					a0 += 21
					a1 = mem64[stack + frame.pkt_len]
					if a1 <u a0 then
						r0 = at.Status.CORRUPT
						goto .op_done
					end
					a0 = mem8[s_pkt + 19]
					a1 = mem8[s_pkt + 20]
					if a0 == 0 then
						r0 = at.Status.CORRUPT
						goto .op_done
					end
					if a0 >u 1 then
						r0 = at.Status.UNSUPPORTED
						goto .op_done
					end
					if a1 >u a0 then
						r0 = at.Status.CORRUPT
						goto .op_done
					end
					a2 = a0
					a2 += a1
					if a2 >u 255 then
						r0 = at.Status.CORRUPT
						goto .op_done
					end
					mem8[s_dec + OpusDecoder.stream_count] = a0
					mem8[s_dec + OpusDecoder.coupled_count] = a1

					// Validate and copy channel mapping table
					a0 = 0
					while a0 <u t1 do
						a3 = s_pkt
						a3 += a0
						a1 = mem8[a3 + 21]
						if a1 ~= 255 then
							if a1 >=u a2 then
								r0 = at.Status.CORRUPT
								goto .op_done
							end
						end
						a3 = s_dec
						a3 += a0
						mem8[a3 + OpusDecoder.chan_map] = a1
						a0 += 1
					end
				else
					r0 = at.Status.UNSUPPORTED
					goto .op_done
				end
			end

			// ---- Packet 1: OpusTags (RFC 7845 §5.2) ----
			a0 = s_dec
			a1 = s_pkt
			movi @a2, _STR_PKT_BUF_CAP
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0 ~= ogg.PKT_OK then
				r0 = at.Status.CORRUPT
				goto .op_done
			end
			t0 = mem64[stack + frame.pkt_len]
			if t0 <u 8 then
				r0 = at.Status.CORRUPT
				goto .op_done
			end
			t0 = mem32[s_pkt]
			movi @t1, _MAGIC_OPUS
			if t0:32 ~= t1:32 then
				r0 = at.Status.CORRUPT
				goto .op_done
			end
			t0 = mem32[s_pkt + 4]
			movi @t1, _MAGIC_TAGS
			if t0:32 ~= t1:32 then
				r0 = at.Status.CORRUPT
				goto .op_done
			end

			t0 = mem64[s_dec + ogg.SourceStream.next_file_off]
			mem64[s_dec + OpusDecoder.header_end_off] = t0

			// Initialize embedded raw Opus decoder with stream's 1 + coupled_count channels (RFC 7845 §5.1.1)
			a0 = s_dec
			a0 += OpusDecoder.raw
			a1 = mem8[s_dec + OpusDecoder.coupled_count]
			a1 += 1
			a2 = s_scr
			movi @a3, RAW_SCRATCH_BYTES
			invoke raw_init
			if r0 <s 0 then
				goto .op_done
			end

			// Configure output gain on raw decoder
			a0 = mem64[stack + frame.gain_q8]
			mem32[s_dec + OpusDecoder.raw + OpusRawDecoder.output_gain_q8] = a0:32
			invoke _compute_gain_f64
			mem64[s_dec + OpusDecoder.raw + OpusRawDecoder.gain_f64] = r0

			// Populate at.StreamInfo (always 48000 Hz F32 per RFC 7845)
			a0 = s_dec
			a0 += OpusDecoder.info
			movi @a1, SAMPLE_RATE
			a2 = mem64[stack + frame.ch]
			a3 = at.SampleFormat.F32
			invoke pcm.format_init
			if r0 <s 0 then
				goto .op_done
			end

			t0 = at.CodecId.OGG_OPUS
			mem32[s_dec + OpusDecoder.info + at.StreamInfo.codec] = t0:32

			t0 = at.StreamFlags.VBR
			t1 = mem64[s_src + at.ByteSource.seek]
			if t1 ~= 0 then
				a0 = mem64[s_dec + ogg.SourceStream.stream_end]
				a1 = mem64[s_dec + ogg.SourceStream.stream_start]
				if a0 >u a1 then
					t0 |= at.StreamFlags.SEEKABLE
				end
			end
			mem32[s_dec + OpusDecoder.info + at.StreamInfo.flags] = t0:32

			t0 = mem64[stack + frame.preskip]
			mem32[s_dec + OpusDecoder.info + at.StreamInfo.pre_skip] = t0:32

			t0 = 1
			mem8[s_dec + OpusDecoder.opened] = t0

			if s_out ~= 0 then
				a0 = s_out
				a1 = s_dec
				a1 += OpusDecoder.info
				a2 = at.StreamInfo.SIZE
				invoke _copy_bytes
			end

			r0 = at.Status.OK

			.op_done:
		end
		ret
	end

// _stream_refill(dec: *OpusDecoder) -> isize (>0 frames available, 0 EOF, <0 error)
_stream_refill:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_scr @ abi.s1, s_pkt @ abi.s2, s_pcm @ abi.s3, s_nf @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkt_len: u64), align 16
			s_dec = a0
			s_scr = mem64[s_dec + OpusDecoder.scratch]
			movi @s_pkt, _STR_OFF_PKT_BUF
			s_pkt += s_scr
			movi @s_pcm, _STR_OFF_PCM_BUF
			s_pcm += s_scr

			.sr_loop:
			t0 = mem8[s_dec + OpusDecoder.eof]
			if t0 ~= 0 then
				r0 = 0
				goto .sr_done
			end

			a0 = s_dec
			a1 = s_pkt
			movi @a2, _STR_PKT_BUF_CAP
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0 == ogg.PKT_EOF then
				t0 = 1
				mem8[s_dec + OpusDecoder.eof] = t0
				r0 = 0
				goto .sr_done
			end
			if r0 <s 0 then
				r0 = at.Status.CORRUPT
				goto .sr_done
			end

			t0 = mem64[stack + frame.pkt_len]
			if t0 == 0 then
				goto .sr_loop
			end

			// Skip OpusHead / OpusTags header packets (e.g. after seeking to stream_start)
			if t0 >=u 8 then
				t1 = mem32[s_pkt]
				movi @a0, _MAGIC_OPUS
				if t1:32 == a0:32 then
					t1 = mem32[s_pkt + 4]
					movi @a0, _MAGIC_HEAD
					if t1:32 == a0:32 then
						goto .sr_loop
					end
					movi @a0, _MAGIC_TAGS
					if t1:32 == a0:32 then
						goto .sr_loop
					end
				end
			end

			// Decode raw Opus packet into staging PCM buffer
			a0 = s_dec
			a0 += OpusDecoder.raw
			a1 = s_pkt
			a2 = mem64[stack + frame.pkt_len]
			a3 = s_pcm
			invoke raw_decode_f32
			if r0 <s 0 then
				goto .sr_done
			end
			if r0 == 0 then
				goto .sr_loop
			end
			s_nf = r0

			// Apply OggOpus chan_map for mapping_family == 1 (1..2 raw_ch -> 1..2 out_ch)
			t0 = mem8[s_dec + OpusDecoder.mapping_family]
			if t0 == 1 then
				t0 = mem32[s_dec + OpusDecoder.raw + OpusRawDecoder.channels]
				t1 = mem32[s_dec + OpusDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
				a0 = mem8[s_dec + OpusDecoder.chan_map + 0]
				if t1 == 1 then
					if t0 == 1 then
						// 1 -> 1: keep ch 0 or silence (255)
						if a0 == 255 then
							a0 = s_pcm
							a1 = s_nf
							a1 <<= 2
							invoke _zero_bytes
						end
					else
						// 2 -> 1: select L (0), R (1), or silence (255) forward in-place
						if a0 == 255 then
							a0 = s_pcm
							a1 = s_nf
							a1 <<= 2
							invoke _zero_bytes
						else
							a2 = 0
							while a2 <u s_nf do
								a3 = a2
								a3 <<= 3
								a3 += s_pcm
								if a0 == 0 then
									t0:32 = mem32[a3]
								else
									t0:32 = mem32[a3 + 4]
								end
								a1 = a2
								a1 <<= 2
								a1 += s_pcm
								mem32[a1] = t0:32
								a2 += 1
							end
						end
					end
				else
					a1 = mem8[s_dec + OpusDecoder.chan_map + 1]
					if t0 == 1 then
						// 1 -> 2: expand mono stream backward in-place honoring chan_map[0..1]
						t1 = 0
						a2 = s_nf
						while a2 >u 0 do
							a2 -= 1
							a3 = a2
							a3 <<= 2
							a3 += s_pcm
							t0:32 = mem32[a3]
							a3 = a2
							a3 <<= 3
							a3 += s_pcm
							if a0 == 0 then
								mem32[a3] = t0:32
							else
								mem32[a3] = t1:32
							end
							if a1 == 0 then
								mem32[a3 + 4] = t0:32
							else
								mem32[a3 + 4] = t1:32
							end
						end
					else
						// 2 -> 2: identity if [0, 1], else remap in-place
						t0 = 0
						if a0 ~= 0 then
							t0 = 1
						end
						if a1 ~= 1 then
							t0 = 1
						end
						if t0 ~= 0 then
							a2 = 0
							while a2 <u s_nf do
								a3 = a2
								a3 <<= 3
								a3 += s_pcm
								t0:32 = mem32[a3]
								t1:32 = mem32[a3 + 4]
								a0 = mem8[s_dec + OpusDecoder.chan_map + 0]
								if a0 == 0 then
									mem32[a3] = t0:32
								elseif a0 == 1 then
									mem32[a3] = t1:32
								else
									r0 = 0
									mem32[a3] = r0:32
								end
								a1 = mem8[s_dec + OpusDecoder.chan_map + 1]
								if a1 == 0 then
									mem32[a3 + 4] = t0:32
								elseif a1 == 1 then
									mem32[a3 + 4] = t1:32
								else
									r0 = 0
									mem32[a3 + 4] = r0:32
								end
								a2 += 1
							end
						end
					end
				end
			end

			// Advance decoded granule counter
			t0 = mem64[s_dec + OpusDecoder.decoded_granule]
			t0 += s_nf
			mem64[s_dec + OpusDecoder.decoded_granule] = t0

			// EOS final-page trimming per RFC 7845 §4
			t1 = mem8[s_dec + ogg.SourceStream.eos_seen]
			if t1 ~= 0 then
				a0 = mem8[s_dec + ogg.SourceStream.seg_idx]
				a1 = mem8[s_dec + ogg.SourceStream.num_segments]
				if a0 >=u a1 then
					a2 = mem64[s_dec + ogg.SourceStream.granule_pos]
					if a2 >=s 0 then
						if t0 >u a2 then
							a0 = t0
							a0 -= a2
							if a0 >=u s_nf then
								s_nf = 0
							else
								s_nf -= a0
							end
							mem64[s_dec + OpusDecoder.decoded_granule] = a2
						end
					end
				end
			end

			if s_nf == 0 then
				goto .sr_loop
			end

			// Apply pre-skip / seek-skip trimming
			t0 = mem32[s_dec + OpusDecoder.skip_rem]
			if t0 >u 0 then
				if t0 >=u s_nf then
					t0 -= s_nf
					mem32[s_dec + OpusDecoder.skip_rem] = t0:32
					t1 = 0
					mem32[s_dec + OpusDecoder.pcm_pos] = t1:32
					mem32[s_dec + OpusDecoder.pcm_len] = t1:32
					goto .sr_loop
				else
					mem32[s_dec + OpusDecoder.pcm_pos] = t0:32
					mem32[s_dec + OpusDecoder.pcm_len] = s_nf:32
					t1 = 0
					mem32[s_dec + OpusDecoder.skip_rem] = t1:32
					r0 = s_nf
					r0 -= t0
					goto .sr_done
				end
			end

			t1 = 0
			mem32[s_dec + OpusDecoder.pcm_pos] = t1:32
			mem32[s_dec + OpusDecoder.pcm_len] = s_nf:32
			r0 = s_nf

			.sr_done:
		end
		ret
	end

// read_f32(dec: *OpusDecoder, dst: *f32, max_frames: u32) -> isize
read_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_dst @ abi.s1, s_max @ abi.s2, s_written @ abi.s3, s_ch @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem8[a0 + OpusDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2:32 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcm_base: u64, take: u64), align 16
			s_dec = a0
			s_dst = a1
			s_max = a2
			s_max <<= 32
			s_max >>= 32
			s_written = 0
			s_ch = mem32[s_dec + OpusDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]

			t0 = mem64[s_dec + OpusDecoder.scratch]
			movi @t1, _STR_OFF_PCM_BUF
			t0 += t1
			mem64[stack + frame.pcm_base] = t0

			while s_written <u s_max do
				t0 = mem32[s_dec + OpusDecoder.pcm_pos]
				t1 = mem32[s_dec + OpusDecoder.pcm_len]
				if t0 >=u t1 then
					a0 = s_dec
					invoke _stream_refill
					if r0 <=s 0 then
						if s_written >u 0 then
							r0 = s_written
						end
						goto .rf32_done
					end
					t0 = mem32[s_dec + OpusDecoder.pcm_pos]
					t1 = mem32[s_dec + OpusDecoder.pcm_len]
				end

				// take = min(pcm_len - pcm_pos, max_frames - written)
				a0 = t1
				a0 -= t0
				a1 = s_max
				a1 -= s_written
				if a0 >u a1 then
					a0 = a1
				end
				mem64[stack + frame.take] = a0

				// Copy take * s_ch * 4 bytes
				a1 = t0
				a1 *= s_ch
				a1 <<= 2
				t0 = mem64[stack + frame.pcm_base]
				a1 += t0

				a2 = a0
				a2 *= s_ch
				a2 <<= 2

				a0 = s_written
				a0 *= s_ch
				a0 <<= 2
				a0 += s_dst
				invoke _copy_bytes

				t0 = mem32[s_dec + OpusDecoder.pcm_pos]
				t1 = mem64[stack + frame.take]
				t0 += t1
				mem32[s_dec + OpusDecoder.pcm_pos] = t0:32
				s_written += t1

				t0 = mem64[s_dec + OpusDecoder.cur_frame]
				t0 += t1
				mem64[s_dec + OpusDecoder.cur_frame] = t0
			end

			r0 = s_written
			.rf32_done:
		end
		ret
	end

// read_i16(dec: *OpusDecoder, dst: *i16, max_frames: u32) -> isize
read_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_dst @ abi.s1, s_max @ abi.s2, s_written @ abi.s3, s_ch @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem8[a0 + OpusDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2:32 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pcm_base: u64, take: u64), align 16
			s_dec = a0
			s_dst = a1
			s_max = a2
			s_max <<= 32
			s_max >>= 32
			s_written = 0
			s_ch = mem32[s_dec + OpusDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]

			t0 = mem64[s_dec + OpusDecoder.scratch]
			movi @t1, _STR_OFF_PCM_BUF
			t0 += t1
			mem64[stack + frame.pcm_base] = t0

			while s_written <u s_max do
				t0 = mem32[s_dec + OpusDecoder.pcm_pos]
				t1 = mem32[s_dec + OpusDecoder.pcm_len]
				if t0 >=u t1 then
					a0 = s_dec
					invoke _stream_refill
					if r0 <=s 0 then
						if s_written >u 0 then
							r0 = s_written
						end
						goto .ri16_done
					end
					t0 = mem32[s_dec + OpusDecoder.pcm_pos]
					t1 = mem32[s_dec + OpusDecoder.pcm_len]
				end

				a0 = t1
				a0 -= t0
				a1 = s_max
				a1 -= s_written
				if a0 >u a1 then
					a0 = a1
				end
				mem64[stack + frame.take] = a0

				// Convert take * s_ch f32 samples to i16
				a1 = t0
				a1 *= s_ch
				a1 <<= 2
				t0 = mem64[stack + frame.pcm_base]
				a1 += t0

				a2 = a0
				a2 *= s_ch

				a0 = s_written
				a0 *= s_ch
				a0 <<= 1
				a0 += s_dst
				a3 = at.SampleFormat.I16
				invoke pcm.from_f32
				if r0 <s 0 then
					goto .ri16_done
				end

				t0 = mem32[s_dec + OpusDecoder.pcm_pos]
				t1 = mem64[stack + frame.take]
				t0 += t1
				mem32[s_dec + OpusDecoder.pcm_pos] = t0:32
				s_written += t1

				t0 = mem64[s_dec + OpusDecoder.cur_frame]
				t0 += t1
				mem64[s_dec + OpusDecoder.cur_frame] = t0
			end

			r0 = s_written
			.ri16_done:
		end
		ret
	end

// seek(dec: *OpusDecoder, frame_idx: u64) -> i32
// RFC 7845 §4: seeks to max(0, target_granule - 3840) (80 ms pre-roll), resets SILK & CELT, skips headers & pre-roll.
seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_dec @ abi.s0, s_fidx @ abi.s1, s_tgran @ abi.s2, s_sgran @ abi.s3, s_page_off @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem8[a0 + OpusDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkt_len: u64), align 16
			s_dec = a0
			s_fidx = a1

			// target_granule = frame_idx + pre_skip (overflow-checked)
			if s_fidx <s 0 then
				r0 = at.Status.SEEK
				goto .sk_done
			end
			t0 = mem32[s_dec + OpusDecoder.pre_skip]
			s_tgran = s_fidx
			s_tgran += t0
			if s_tgran <u s_fidx then
				r0 = at.Status.SEEK
				goto .sk_done
			end

			// RFC 7845 §4: 80 ms (3840 samples) pre-roll
			if s_tgran >u PRE_ROLL_SAMPLES then
				s_sgran = s_tgran
				s_sgran -= PRE_ROLL_SAMPLES
			else
				s_sgran = 0
			end

			a0 = s_dec
			a1 = s_sgran
			invoke ogg.source_seek_granule
			if r0 <s 0 then
				goto .sk_done
			end

			// Reset SILK & CELT decoder state
			a0 = s_dec
			a0 += OpusDecoder.raw
			invoke raw_reset

			t0 = 0
			mem32[s_dec + OpusDecoder.pcm_pos] = t0:32
			mem32[s_dec + OpusDecoder.pcm_len] = t0:32
			mem8[s_dec + OpusDecoder.eof] = t0
			mem32[s_dec + OpusDecoder.skip_rem] = t0:32

			s_page_off = mem64[s_dec + ogg.SourceStream.page_file_off]
			t1 = mem64[s_dec + ogg.SourceStream.stream_start]
			if s_page_off == t1 then
				t0 = 0
				mem64[s_dec + OpusDecoder.decoded_granule] = t0
				t0 = s_tgran
				movi @t1, 0xFFFFFFFF
				if t0 >u t1 then
					t0 = t1
				end
				mem32[s_dec + OpusDecoder.skip_rem] = t0:32
				mem64[s_dec + OpusDecoder.cur_frame] = s_fidx
				r0 = at.Status.OK
				goto .sk_done
			end

			// Landed on a page at s_page_off > stream_start: decode & discard packets on that page to establish exact granule
			.sk_page_loop:
			a0 = s_dec
			a1 = mem64[s_dec + OpusDecoder.scratch]
			movi @t0, _STR_OFF_PKT_BUF
			a1 += t0
			movi @a2, _STR_PKT_BUF_CAP
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0 ~= ogg.PKT_OK then
				// Reached EOF or error
				t0 = 1
				mem8[s_dec + OpusDecoder.eof] = t0
				mem64[s_dec + OpusDecoder.cur_frame] = s_fidx
				r0 = at.Status.OK
				goto .sk_done
			end

			// Decode non-header packet to warm up SILK/CELT state
			t0 = mem64[stack + frame.pkt_len]
			a1 = mem64[s_dec + OpusDecoder.scratch]
			movi @t1, _STR_OFF_PKT_BUF
			a1 += t1
			if t0 >=u 8 then
				t1 = mem32[a1]
				movi @a0, _MAGIC_OPUS
				if t1:32 == a0:32 then
					t1 = mem32[a1 + 4]
					movi @a0, _MAGIC_HEAD
					if t1:32 == a0:32 then
						goto .sk_check_page_end
					end
					movi @a0, _MAGIC_TAGS
					if t1:32 == a0:32 then
						goto .sk_check_page_end
					end
				end
			end

			a0 = s_dec
			a0 += OpusDecoder.raw
			a2 = t0
			a3 = mem64[s_dec + OpusDecoder.scratch]
			movi @t1, _STR_OFF_PCM_BUF
			a3 += t1
			invoke raw_decode_f32

			.sk_check_page_end:
			t0 = mem8[s_dec + ogg.SourceStream.seg_idx]
			t1 = mem8[s_dec + ogg.SourceStream.num_segments]
			if t0 <u t1 then
				goto .sk_page_loop
			end

			// Sync decoded_granule to page's granule_pos and set skip_rem for remaining pre-roll
			t0 = mem64[s_dec + ogg.SourceStream.granule_pos]
			if t0 <s 0 then
				t0 = 0
			end
			mem64[s_dec + OpusDecoder.decoded_granule] = t0
			if s_tgran >u t0 then
				t1 = s_tgran
				t1 -= t0
				movi @a0, 0xFFFFFFFF
				if t1 >u a0 then
					t1 = a0
				end
				mem32[s_dec + OpusDecoder.skip_rem] = t1:32
			else
				t1 = 0
				mem32[s_dec + OpusDecoder.skip_rem] = t1:32
			end
			mem64[s_dec + OpusDecoder.cur_frame] = s_fidx
			r0 = at.Status.OK

			.sk_done:
		end
		ret
	end

// reset(dec: *OpusDecoder) -> i32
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
fill_decoder_ops:
	do
		let ops @ abi.arg0, t0 @ abi.t0

		if ops == 0 then
			ret
		end
		t0 = at.CodecId.OGG_OPUS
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

end
