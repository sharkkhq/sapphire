// std/audio/flac.asm — Layer 1: Freestanding RFC 9639 Native FLAC & Ogg-FLAC Decoder and Encoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/{types,stream,pcm,ogg}.asm (0 bytes on import, zero OS imports, zero syscalls).
// Regions: rodata (align=16), text (align=16).
// Pin-safe: never touches abi.s5, r15, x28, x18, or callee-saved FP regs. All routines take <= 4 GP args.

module_version 1, 0, 0

import "types.asm" as at
import "stream.asm" as astream
import "pcm.asm" as pcm
import "ogg.asm" as ogg

// ============================================================================
// Constants & Scratch Layouts
// ============================================================================

_MAGIC_FLAC = 0x43614C66
_MAGIC_OGGS = 0x5367674F

_DEC_OGG_BUF_OFF  = 0
_DEC_OGG_BUF_CAP  = 65536
_DEC_IN_BUF_OFF   = 65536
_DEC_IN_BUF_CAP   = 131072
_DEC_SEEK_BUF_OFF = 196608
_DEC_MAX_SEEKS    = 256
_DEC_PCM_BUF_OFF  = 204800
_DEC_MIN_SCRATCH  = 270336
_DEC_DEF_SCRATCH  = 524288

_ENC_MAX_BLK      = 4096
_ENC_CH_STRIDE    = 32768
_ENC_CH_BUF_OFF   = 0
_ENC_MID_BUF_OFF  = 262144
_ENC_SIDE_BUF_OFF = 294912
_ENC_RES_TMP_OFF  = 327680
_ENC_RES_BEST_OFF = 360448
_ENC_OUT_BUF_OFF  = 393216
_ENC_OUT_BUF_CAP  = 131072
_ENC_DEF_SCRATCH  = 524288

_F32_INF_BITS = 0x7F800000
_F32_ABS_MASK = 0x7FFFFFFF
_F32_NEG_ONE  = 0xBF800000
_F32_ONE      = 0x3F800000

// ============================================================================
// Caller-Owned Structs (layout=c + static assertions)
// ============================================================================

struct SeekPoint, layout=c
	sample_num:    u64
	stream_offset: u64
	frame_samples: u32
	_pad:          u32
end

assert SeekPoint.SIZE == 24
assert SeekPoint.ALIGN == 8
assert SeekPoint.sample_num == 0
assert SeekPoint.stream_offset == 8
assert SeekPoint.frame_samples == 16

struct FlacDecoder, layout=c
	src:             ptr
	scratch:         ptr
	scratch_len:     usize
	info:            at.StreamInfo
	ogg_st:          ogg.SourceStream
	first_frame_off: u64
	file_size:       u64
	cur_frame:       u64
	total_samples:   u64
	in_file_off:     u64
	in_len:          u32
	in_pos:          u32
	min_blocksize:   u32
	max_blocksize:   u32
	min_framesize:   u32
	max_framesize:   u32
	sample_rate:     u32
	channels:        u32
	bps:             u32
	is_ogg:          u32
	ogg_hdr_rem:     u32
	seek_count:      u32
	blk_frames:      u32
	blk_pos:         u32
	eof_reached:     u32
	opened:          u32
	md5:             u8[16]
end

assert FlacDecoder.SIZE == 304
assert FlacDecoder.ALIGN == 8
assert FlacDecoder.src == 0
assert FlacDecoder.scratch == 8
assert FlacDecoder.scratch_len == 16
assert FlacDecoder.info == 24
assert FlacDecoder.ogg_st == 88
assert FlacDecoder.first_frame_off == 184
assert FlacDecoder.file_size == 192
assert FlacDecoder.cur_frame == 200
assert FlacDecoder.total_samples == 208
assert FlacDecoder.in_file_off == 216
assert FlacDecoder.in_len == 224
assert FlacDecoder.in_pos == 228
assert FlacDecoder.min_blocksize == 232
assert FlacDecoder.max_blocksize == 236
assert FlacDecoder.sample_rate == 248
assert FlacDecoder.channels == 252
assert FlacDecoder.bps == 256
assert FlacDecoder.is_ogg == 260
assert FlacDecoder.seek_count == 268
assert FlacDecoder.blk_frames == 272
assert FlacDecoder.blk_pos == 276
assert FlacDecoder.eof_reached == 280
assert FlacDecoder.opened == 284
assert FlacDecoder.md5 == 288

struct FlacEncoder, layout=c
	sink:           ptr
	scratch:        ptr
	scratch_len:    usize
	cfg:            at.EncoderConfig
	header_off:     u64
	total_samples:  u64
	frame_number:   u64
	sample_rate:    u32
	channels:       u32
	bps:            u32
	blocksize:      u32
	block_fill:     u32
	min_blocksize:  u32
	max_blocksize:  u32
	min_framesize:  u32
	max_framesize:  u32
	quality:        u32
	opened:         u32
	finished:       u32
end

assert FlacEncoder.SIZE == 136
assert FlacEncoder.ALIGN == 8
assert FlacEncoder.sink == 0
assert FlacEncoder.scratch == 8
assert FlacEncoder.scratch_len == 16
assert FlacEncoder.cfg == 24
assert FlacEncoder.header_off == 64
assert FlacEncoder.total_samples == 72
assert FlacEncoder.frame_number == 80
assert FlacEncoder.sample_rate == 88
assert FlacEncoder.channels == 92
assert FlacEncoder.bps == 96
assert FlacEncoder.blocksize == 100
assert FlacEncoder.block_fill == 104
assert FlacEncoder.min_blocksize == 108
assert FlacEncoder.max_blocksize == 112
assert FlacEncoder.min_framesize == 116
assert FlacEncoder.max_framesize == 120
assert FlacEncoder.quality == 124
assert FlacEncoder.opened == 128
assert FlacEncoder.finished == 132

// ============================================================================
// Internal Descriptor Structs
// ============================================================================

struct _BitR, layout=c
	data:      ptr
	len:       usize
	pos:       usize
	bit_buf:   u64
	bit_count: u32
	err:       u32
end

assert _BitR.SIZE == 40
assert _BitR.ALIGN == 8

struct _BitW, layout=c
	data:      ptr
	cap:       usize
	pos:       usize
	bit_buf:   u64
	bit_count: u32
	err:       u32
end

assert _BitW.SIZE == 40
assert _BitW.ALIGN == 8

struct _FrameHdr, layout=c
	sample_num:  u64
	blocksize:   u32
	sample_rate: u32
	channels:    u32
	ch_assign:   u32
	bps:         u32
	var_block:   u32
	hdr_bytes:   u32
	_pad:        u32
end

assert _FrameHdr.SIZE == 40
assert _FrameHdr.ALIGN == 8

struct _RiceDesc, layout=c
	br:         ptr
	dst:        ptr
	blocksize:  u32
	pred_order: u32
end

assert _RiceDesc.SIZE == 24
assert _RiceDesc.ALIGN == 8

struct _SubDecDesc, layout=c
	br:        ptr
	dst:       ptr
	blocksize: u32
	sub_bps:   u32
end

assert _SubDecDesc.SIZE == 24
assert _SubDecDesc.ALIGN == 8

struct _SubEncPlan, layout=c
	samples:     ptr
	res_tmp:     ptr
	res_best:    ptr
	n:           u32
	sub_bps:     u32
	quality:     u32
	best_type:   u32
	best_bits:   u64
	best_po:     u32
	best_method: u32
	best_qlp_sh: u32
	best_order:  u32
	coeffs:      i64[8]
end

assert _SubEncPlan.SIZE == 128
assert _SubEncPlan.ALIGN == 8

// ============================================================================
// Public Routine Contracts (<= 4 GP args, pin-safe, Hydro FFI annotated)
// ============================================================================

// hydro: function crc8(data: *const u8, len: usize): u32
contract crc8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function crc16(data: *const u8, len: usize): u32
contract crc16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function probe(head: *const u8, len: usize): u32
contract probe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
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

// hydro: function open(dec: *FlacDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_i32(dec: *FlacDecoder, dst: *i32, max_frames: u32): isize
contract read_i32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function read_i16(dec: *FlacDecoder, dst: *i16, max_frames: u32): isize
contract read_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function read_f32(dec: *FlacDecoder, dst: *f32, max_frames: u32): isize
contract read_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function seek(dec: *FlacDecoder, frame_idx: u64): i32
contract seek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function reset(dec: *FlacDecoder): i32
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

// hydro: function enc_open(enc: *FlacEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice): i32
contract enc_open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_i32(enc: *FlacEncoder, src: *const i32, frames: u32): isize
contract enc_write_i32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_i16(enc: *FlacEncoder, src: *const i16, frames: u32): isize
contract enc_write_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_write_f32(enc: *FlacEncoder, src: *const f32, frames: u32): isize
contract enc_write_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function enc_finish(enc: *FlacEncoder): i32
contract enc_finish
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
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
// Internal Helper Contracts (all <= 4 GP args)
// ============================================================================

contract _shl64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _shr64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _sar64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _ilog2_u64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _zero_bytes
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _copy_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _br_read_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _br_read_signed
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _br_read_unary
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _br_align_byte
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _bw_write_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _bw_write_unary
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _bw_flush_byte
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _decode_utf8_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _encode_utf8_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _parse_streaminfo
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _parse_frame_header
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _decode_rice_residual
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _decode_subframe
	inputs    abi.arg0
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

contract _scan_frame_header
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _enc_write_streaminfo
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _enc_rice_eval
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _enc_rice_write
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _enc_lpc8_fit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _enc_subframe_eval
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _enc_subframe_write
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _enc_flush_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// ============================================================================
// Read-Only Data Tables (CRC-8 poly 0x07, CRC-16 poly 0x8005, Sample Rates)
// ============================================================================

region rodata, align=16

_flac_crc8_table:
	byte 0x00, 0x07, 0x0E, 0x09, 0x1C, 0x1B, 0x12, 0x15, 0x38, 0x3F, 0x36, 0x31, 0x24, 0x23, 0x2A, 0x2D
	byte 0x70, 0x77, 0x7E, 0x79, 0x6C, 0x6B, 0x62, 0x65, 0x48, 0x4F, 0x46, 0x41, 0x54, 0x53, 0x5A, 0x5D
	byte 0xE0, 0xE7, 0xEE, 0xE9, 0xFC, 0xFB, 0xF2, 0xF5, 0xD8, 0xDF, 0xD6, 0xD1, 0xC4, 0xC3, 0xCA, 0xCD
	byte 0x90, 0x97, 0x9E, 0x99, 0x8C, 0x8B, 0x82, 0x85, 0xA8, 0xAF, 0xA6, 0xA1, 0xB4, 0xB3, 0xBA, 0xBD
	byte 0xC7, 0xC0, 0xC9, 0xCE, 0xDB, 0xDC, 0xD5, 0xD2, 0xFF, 0xF8, 0xF1, 0xF6, 0xE3, 0xE4, 0xED, 0xEA
	byte 0xB7, 0xB0, 0xB9, 0xBE, 0xAB, 0xAC, 0xA5, 0xA2, 0x8F, 0x88, 0x81, 0x86, 0x93, 0x94, 0x9D, 0x9A
	byte 0x27, 0x20, 0x29, 0x2E, 0x3B, 0x3C, 0x35, 0x32, 0x1F, 0x18, 0x11, 0x16, 0x03, 0x04, 0x0D, 0x0A
	byte 0x57, 0x50, 0x59, 0x5E, 0x4B, 0x4C, 0x45, 0x42, 0x6F, 0x68, 0x61, 0x66, 0x73, 0x74, 0x7D, 0x7A
	byte 0x89, 0x8E, 0x87, 0x80, 0x95, 0x92, 0x9B, 0x9C, 0xB1, 0xB6, 0xBF, 0xB8, 0xAD, 0xAA, 0xA3, 0xA4
	byte 0xF9, 0xFE, 0xF7, 0xF0, 0xE5, 0xE2, 0xEB, 0xEC, 0xC1, 0xC6, 0xCF, 0xC8, 0xDD, 0xDA, 0xD3, 0xD4
	byte 0x69, 0x6E, 0x67, 0x60, 0x75, 0x72, 0x7B, 0x7C, 0x51, 0x56, 0x5F, 0x58, 0x4D, 0x4A, 0x43, 0x44
	byte 0x19, 0x1E, 0x17, 0x10, 0x05, 0x02, 0x0B, 0x0C, 0x21, 0x26, 0x2F, 0x28, 0x3D, 0x3A, 0x33, 0x34
	byte 0x4E, 0x49, 0x40, 0x47, 0x52, 0x55, 0x5C, 0x5B, 0x76, 0x71, 0x78, 0x7F, 0x6A, 0x6D, 0x64, 0x63
	byte 0x3E, 0x39, 0x30, 0x37, 0x22, 0x25, 0x2C, 0x2B, 0x06, 0x01, 0x08, 0x0F, 0x1A, 0x1D, 0x14, 0x13
	byte 0xAE, 0xA9, 0xA0, 0xA7, 0xB2, 0xB5, 0xBC, 0xBB, 0x96, 0x91, 0x98, 0x9F, 0x8A, 0x8D, 0x84, 0x83
	byte 0xDE, 0xD9, 0xD0, 0xD7, 0xC2, 0xC5, 0xCC, 0xCB, 0xE6, 0xE1, 0xE8, 0xEF, 0xFA, 0xFD, 0xF4, 0xF3

_flac_crc16_table:
	word 0x0000, 0x8005, 0x800F, 0x000A, 0x801B, 0x001E, 0x0014, 0x8011
	word 0x8033, 0x0036, 0x003C, 0x8039, 0x0028, 0x802D, 0x8027, 0x0022
	word 0x8063, 0x0066, 0x006C, 0x8069, 0x0078, 0x807D, 0x8077, 0x0072
	word 0x0050, 0x8055, 0x805F, 0x005A, 0x804B, 0x004E, 0x0044, 0x8041
	word 0x80C3, 0x00C6, 0x00CC, 0x80C9, 0x00D8, 0x80DD, 0x80D7, 0x00D2
	word 0x00F0, 0x80F5, 0x80FF, 0x00FA, 0x80EB, 0x00EE, 0x00E4, 0x80E1
	word 0x00A0, 0x80A5, 0x80AF, 0x00AA, 0x80BB, 0x00BE, 0x00B4, 0x80B1
	word 0x8093, 0x0096, 0x009C, 0x8099, 0x0088, 0x808D, 0x8087, 0x0082
	word 0x8183, 0x0186, 0x018C, 0x8189, 0x0198, 0x819D, 0x8197, 0x0192
	word 0x01B0, 0x81B5, 0x81BF, 0x01BA, 0x81AB, 0x01AE, 0x01A4, 0x81A1
	word 0x01E0, 0x81E5, 0x81EF, 0x01EA, 0x81FB, 0x01FE, 0x01F4, 0x81F1
	word 0x81D3, 0x01D6, 0x01DC, 0x81D9, 0x01C8, 0x81CD, 0x81C7, 0x01C2
	word 0x0140, 0x8145, 0x814F, 0x014A, 0x815B, 0x015E, 0x0154, 0x8151
	word 0x8173, 0x0176, 0x017C, 0x8179, 0x0168, 0x816D, 0x8167, 0x0162
	word 0x8123, 0x0126, 0x012C, 0x8129, 0x0138, 0x813D, 0x8137, 0x0132
	word 0x0110, 0x8115, 0x811F, 0x011A, 0x810B, 0x010E, 0x0104, 0x8101
	word 0x8303, 0x0306, 0x030C, 0x8309, 0x0318, 0x831D, 0x8317, 0x0312
	word 0x0330, 0x8335, 0x833F, 0x033A, 0x832B, 0x032E, 0x0324, 0x8321
	word 0x0360, 0x8365, 0x836F, 0x036A, 0x837B, 0x037E, 0x0374, 0x8371
	word 0x8353, 0x0356, 0x035C, 0x8359, 0x0348, 0x834D, 0x8347, 0x0342
	word 0x03C0, 0x83C5, 0x83CF, 0x03CA, 0x83DB, 0x03DE, 0x03D4, 0x83D1
	word 0x83F3, 0x03F6, 0x03FC, 0x83F9, 0x03E8, 0x83ED, 0x83E7, 0x03E2
	word 0x83A3, 0x03A6, 0x03AC, 0x83A9, 0x03B8, 0x83BD, 0x83B7, 0x03B2
	word 0x0390, 0x8395, 0x839F, 0x039A, 0x838B, 0x038E, 0x0384, 0x8381
	word 0x0280, 0x8285, 0x828F, 0x028A, 0x829B, 0x029E, 0x0294, 0x8291
	word 0x82B3, 0x02B6, 0x02BC, 0x82B9, 0x02A8, 0x82AD, 0x82A7, 0x02A2
	word 0x82E3, 0x02E6, 0x02EC, 0x82E9, 0x02F8, 0x82FD, 0x82F7, 0x02F2
	word 0x02D0, 0x82D5, 0x82DF, 0x02DA, 0x82CB, 0x02CE, 0x02C4, 0x82C1
	word 0x8243, 0x0246, 0x024C, 0x8249, 0x0258, 0x825D, 0x8257, 0x0252
	word 0x0270, 0x8275, 0x827F, 0x027A, 0x826B, 0x026E, 0x0264, 0x8261
	word 0x0220, 0x8225, 0x822F, 0x022A, 0x823B, 0x023E, 0x0234, 0x8231
	word 0x8213, 0x0216, 0x021C, 0x8219, 0x0208, 0x820D, 0x8207, 0x0202

_flac_srate_table:
	dword 0, 88200, 176400, 192000, 8000, 16000, 22050, 24000, 32000, 44100, 48000, 96000

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- Portable Variable-Shift & Utility Helpers ----

_shl64:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let tmp @ abi.t0, res @ abi.ret0
		if_arch x86_64
			mov @tmp, @val
			mov rcx, @sh
			shl @tmp, cl
			mov @res, @tmp
		elseif_arch aarch64
			lsl @res, @val, @sh
		end
		ret
	end

_shr64:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let tmp @ abi.t0, res @ abi.ret0
		if_arch x86_64
			mov @tmp, @val
			mov rcx, @sh
			shr @tmp, cl
			mov @res, @tmp
		elseif_arch aarch64
			lsr @res, @val, @sh
		end
		ret
	end

_sar64:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let tmp @ abi.t0, res @ abi.ret0
		if_arch x86_64
			mov @tmp, @val
			mov rcx, @sh
			sar @tmp, cl
			mov @res, @tmp
		elseif_arch aarch64
			asr @res, @val, @sh
		end
		ret
	end

// _ilog2_u64(v: u64) -> floor(log2(v)) for v > 0, else 0
_ilog2_u64:
	do
		let val @ abi.arg0, acc @ abi.t0, res @ abi.ret0
		acc = 0
		if val >u 1 then
			while val >u 1 do
				val >>= 1
				acc += 1
			end
		end
		res := acc
		ret
	end

_zero_bytes:
	do
		let dst @ abi.arg0, rem @ abi.arg1
		let zero @ abi.t0
		zero = 0
		while rem >=u 8 do
			mem64[dst] = zero
			dst += 8
			rem -= 8
		end
		while rem >u 0 do
			mem8[dst] = zero
			dst += 1
			rem -= 1
		end
		ret
	end

_copy_bytes:
	do
		let dst @ abi.arg0, src @ abi.arg1, rem @ abi.arg2
		let tmp @ abi.t0
		while rem >=u 8 do
			tmp = mem64[src]
			mem64[dst] = tmp
			src += 8
			dst += 8
			rem -= 8
		end
		while rem >u 0 do
			tmp = mem8[src]
			mem8[dst] = tmp
			src += 1
			dst += 1
			rem -= 1
		end
		ret
	end

// ============================================================================
// Public CRC-8 (poly 0x07) & CRC-16 (poly 0x8005)
// ============================================================================

// crc8(data: *const u8, len: usize) -> u32
crc8:
	do
		let data @ abi.arg0, len @ abi.arg1
		let src @ abi.arg2, tbl @ abi.arg3
		let idx @ abi.t0, by @ abi.t1
		let crc @ abi.ret0

		src = data
		crc = 0
		if len ~= 0 then
			if src ~= 0 then
				addr.near @tbl, _flac_crc8_table
				repeat
					by = mem8[src]
					idx = crc
					idx ^= by
					idx &= 0xFF
					crc = mem8[tbl + idx]
					src += 1
					len -= 1
				until len == 0
			end
		end
		ret
	end

// crc16(data: *const u8, len: usize) -> u32
crc16:
	do
		let data @ abi.arg0, len @ abi.arg1
		let src @ abi.arg2, tbl @ abi.arg3
		let idx @ abi.t0, by @ abi.t1
		let crc @ abi.ret0

		src = data
		crc = 0
		if len ~= 0 then
			if src ~= 0 then
				addr.near @tbl, _flac_crc16_table
				repeat
					by = mem8[src]
					idx = crc
					idx >>= 8
					idx ^= by
					idx &= 0xFF
					crc <<= 8
					crc &= 0xFFFF
					by = mem16[tbl + idx * 2]
					crc ^= by
					src += 1
					len -= 1
				until len == 0
			end
		end
		ret
	end

// ============================================================================
// Internal MSB BitReader & BitWriter (supports 1..33 bits)
// ============================================================================

// _br_read_bits(br: *_BitR, nbits: u32) -> u64
_br_read_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_br @ abi.s0, sv_nb @ abi.s1, sv_buf @ abi.s2, sv_cnt @ abi.s3, sv_val @ abi.s4

		if a1:32 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_br = a0
			sv_nb:32 = a1:32
			sv_buf = mem64[sv_br + _BitR.bit_buf]
			sv_cnt = mem32[sv_br + _BitR.bit_count]

			// Refill up to 56..64 bits from byte buffer
			a0 = mem64[sv_br + _BitR.pos]
			a1 = mem64[sv_br + _BitR.len]
			t0 = mem64[sv_br + _BitR.data]
			while sv_cnt <=u 56 do
				if a0 >=u a1 then
					break
				end
				t1 = mem8[t0 + a0]
				a0 += 1
				sv_buf <<= 8
				sv_buf |= t1
				sv_cnt += 8
			end
			mem64[sv_br + _BitR.pos] = a0

			if sv_cnt <u sv_nb then
				t0 = 1
				mem32[sv_br + _BitR.err] = t0:32
				mem64[sv_br + _BitR.bit_buf] = sv_buf
				mem32[sv_br + _BitR.bit_count] = sv_cnt:32
				r0 = 0
			else
				sv_cnt -= sv_nb
				a0 = sv_buf
				a1 = sv_cnt
				invoke _shr64
				sv_val = r0

				if sv_cnt == 0 then
					sv_buf = 0
				else
					a1 = 64
					a1 -= sv_cnt
					a0 = sv_buf
					invoke _shl64
					a0 := r0
					a1 = 64
					a1 -= sv_cnt
					invoke _shr64
					sv_buf = r0
				end

				mem64[sv_br + _BitR.bit_buf] = sv_buf
				mem32[sv_br + _BitR.bit_count] = sv_cnt:32
				r0 = sv_val
			end
		end
		ret
	end

// _br_read_signed(br: *_BitR, nbits: u32) -> i64
_br_read_signed:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let sv_nb @ abi.s0

		frame save abi.lr, abi.s0, align 16
			sv_nb:32 = a1:32
			invoke _br_read_bits
			if sv_nb >u 0 then
				if sv_nb <u 64 then
					a0 := r0
					a1 = 64
					a1 -= sv_nb
					invoke _shl64
					a0 := r0
					a1 = 64
					a1 -= sv_nb
					invoke _sar64
				end
			end
		end
		ret
	end

// _br_read_unary(br: *_BitR) -> u64 (count of 0 bits before terminating 1 bit)
_br_read_unary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_br @ abi.s0, sv_q @ abi.s1, sv_buf @ abi.s2, sv_cnt @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(bit_val: u64), align 16
			sv_br = a0
			sv_q = 0
			sv_buf = mem64[sv_br + _BitR.bit_buf]
			sv_cnt = mem32[sv_br + _BitR.bit_count]

			.un_loop:
			// Refill if empty
			if sv_cnt == 0 then
				a0 = mem64[sv_br + _BitR.pos]
				a1 = mem64[sv_br + _BitR.len]
				if a0 >=u a1 then
					t0 = 1
					mem32[sv_br + _BitR.err] = t0:32
					r0 = 0
					goto .un_done
				end
				t0 = mem64[sv_br + _BitR.data]
				while sv_cnt <=u 56 do
					if a0 >=u a1 then
						break
					end
					t1 = mem8[t0 + a0]
					a0 += 1
					sv_buf <<= 8
					sv_buf |= t1
					sv_cnt += 8
				end
				mem64[sv_br + _BitR.pos] = a0
			end

			// Fast skip all-zero buffer
			if sv_buf == 0 then
				sv_q += sv_cnt
				sv_cnt = 0
				movi @t0, 1048576
				if sv_q >u t0 then
					t0 = 1
					mem32[sv_br + _BitR.err] = t0:32
					r0 = 0
					goto .un_done
				end
				goto .un_loop
			end

			// Inspect MSB of remaining sv_cnt bits
			sv_cnt -= 1
			a0 = sv_buf
			a1 = sv_cnt
			invoke _shr64
			t0 = r0
			t0 &= 1
			mem64[stack + frame.bit_val] = t0
			if sv_cnt == 0 then
				sv_buf = 0
			else
				a0 = sv_buf
				a1 = 64
				a1 -= sv_cnt
				invoke _shl64
				a0 := r0
				a1 = 64
				a1 -= sv_cnt
				invoke _shr64
				sv_buf = r0
			end

			t0 = mem64[stack + frame.bit_val]
			if t0 ~= 0 then
				mem64[sv_br + _BitR.bit_buf] = sv_buf
				mem32[sv_br + _BitR.bit_count] = sv_cnt:32
				r0 = sv_q
				goto .un_done
			end
			sv_q += 1
			goto .un_loop

			.un_done:
		end
		ret
	end

// _br_align_byte(br: *_BitR)
_br_align_byte:
	do
		let br @ abi.arg0
		let cnt @ abi.t0, pos @ abi.t1, zero @ abi.arg1

		cnt = mem32[br + _BitR.bit_count]
		cnt >>= 3
		pos = mem64[br + _BitR.pos]
		if cnt <=u pos then
			pos -= cnt
		else
			pos = 0
		end
		zero = 0
		mem64[br + _BitR.pos] = pos
		mem64[br + _BitR.bit_buf] = zero
		mem32[br + _BitR.bit_count] = zero:32
		ret
	end

// _bw_write_bits(bw: *_BitW, val: u64, nbits: u32)
_bw_write_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_bw @ abi.s0, sv_val @ abi.s1, sv_nb @ abi.s2, sv_buf @ abi.s3, sv_cnt @ abi.s4

		if a2:32 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_bw = a0
			sv_val = a1
			sv_nb:32 = a2:32

			t0 = mem32[sv_bw + _BitW.err]
			if t0 ~= 0 then
				goto .bww_done
			end

			// Mask sv_val to low sv_nb bits
			if sv_nb <u 64 then
				a0 = sv_val
				a1 = 64
				a1 -= sv_nb
				invoke _shl64
				a0 := r0
				a1 = 64
				a1 -= sv_nb
				invoke _shr64
				sv_val = r0
			end

			sv_buf = mem64[sv_bw + _BitW.bit_buf]
			sv_cnt = mem32[sv_bw + _BitW.bit_count]

			a0 = sv_buf
			a1 = sv_nb
			invoke _shl64
			sv_buf = r0
			sv_buf |= sv_val
			sv_cnt += sv_nb

			while sv_cnt >=u 8 do
				t0 = mem64[sv_bw + _BitW.pos]
				t1 = mem64[sv_bw + _BitW.cap]
				if t0 >=u t1 then
					t0 = 1
					mem32[sv_bw + _BitW.err] = t0:32
					goto .bww_done
				end
				sv_cnt -= 8
				a0 = sv_buf
				a1 = sv_cnt
				invoke _shr64
				t0 = mem64[sv_bw + _BitW.pos]
				t1 = mem64[sv_bw + _BitW.data]
				mem8[t1 + t0] = r0
				t0 += 1
				mem64[sv_bw + _BitW.pos] = t0
			end

			if sv_cnt == 0 then
				sv_buf = 0
			else
				a0 = sv_buf
				a1 = 64
				a1 -= sv_cnt
				invoke _shl64
				a0 := r0
				a1 = 64
				a1 -= sv_cnt
				invoke _shr64
				sv_buf = r0
			end

			mem64[sv_bw + _BitW.bit_buf] = sv_buf
			mem32[sv_bw + _BitW.bit_count] = sv_cnt:32
			.bww_done:
		end
		ret
	end

// _bw_write_unary(bw: *_BitW, q: u64)
_bw_write_unary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let sv_bw @ abi.s0, sv_q @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_bw = a0
			sv_q = a1
			while sv_q >=u 32 do
				a0 = sv_bw
				a1 = 0
				a2 = 32
				invoke _bw_write_bits
				sv_q -= 32
			end
			a0 = sv_bw
			a1 = 1
			a2 = sv_q
			a2 += 1
			invoke _bw_write_bits
		end
		ret
	end

// _bw_flush_byte(bw: *_BitW) -> usize (byte count)
_bw_flush_byte:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let sv_bw @ abi.s0

		frame save abi.lr, abi.s0, align 16
			sv_bw = a0
			t0 = mem32[sv_bw + _BitW.bit_count]
			if t0 >u 0 then
				a0 = sv_bw
				a1 = 0
				a2 = 8
				a2 -= t0
				invoke _bw_write_bits
			end
			r0 = mem64[sv_bw + _BitW.pos]
		end
		ret
	end

// ============================================================================
// RFC 9639 UTF-8 Coded Integer (1..7 bytes)
// ============================================================================

// _decode_utf8_u64(buf: *const u8, len: usize, out_val: *u64) -> i64 (bytes consumed, or -1)
_decode_utf8_u64:
	do
		let buf @ abi.arg0, len @ abi.arg1, out_p @ abi.arg2
		let acc @ abi.arg3, by @ abi.t0, rem @ abi.t1
		let res @ abi.ret0

		if len == 0 then
			res = -1
			ret
		end

		by = mem8[buf]
		if by <u 0x80 then
			mem64[out_p] = by
			res = 1
			ret
		end

		if by <u 0xC0 then
			res = -1
			ret
		elseif by <u 0xE0 then
			acc = by
			acc &= 0x1F
			rem = 1
		elseif by <u 0xF0 then
			acc = by
			acc &= 0x0F
			rem = 2
		elseif by <u 0xF8 then
			acc = by
			acc &= 0x07
			rem = 3
		elseif by <u 0xFC then
			acc = by
			acc &= 0x03
			rem = 4
		elseif by <u 0xFE then
			acc = by
			acc &= 0x01
			rem = 5
		elseif by == 0xFE then
			acc = 0
			rem = 6
		else
			res = -1
			ret
		end

		by = rem
		by += 1
		if by >u len then
			res = -1
			ret
		end

		len = by
		buf += 1
		while rem >u 0 do
			by = mem8[buf]
			buf += 1
			if by <u 0x80 then
				res = -1
				ret
			end
			if by >=u 0xC0 then
				res = -1
				ret
			end
			by &= 0x3F
			acc <<= 6
			acc |= by
			rem -= 1
		end

		mem64[out_p] = acc
		res = len
		ret
	end

// _encode_utf8_u64(dst: *u8, val: u64) -> usize (bytes written, 1..7)
_encode_utf8_u64:
	do
		let dst @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if val <u 0x80 then
			mem8[dst] = val
			res = 1
			ret
		end
		if val <u 0x800 then
			t0 = val
			t0 >>= 6
			t0 |= 0xC0
			mem8[dst] = t0
			t1 = val
			t1 &= 0x3F
			t1 |= 0x80
			mem8[dst + 1] = t1
			res = 2
			ret
		end
		movi @t1, 0x10000
		if val <u t1 then
			t0 = val
			t0 >>= 12
			t0 |= 0xE0
			mem8[dst] = t0
			t0 = val
			t0 >>= 6
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 1] = t0
			t0 = val
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 2] = t0
			res = 3
			ret
		end
		movi @t1, 0x200000
		if val <u t1 then
			t0 = val
			t0 >>= 18
			t0 |= 0xF0
			mem8[dst] = t0
			t0 = val
			t0 >>= 12
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 1] = t0
			t0 = val
			t0 >>= 6
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 2] = t0
			t0 = val
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 3] = t0
			res = 4
			ret
		end
		movi @t1, 0x4000000
		if val <u t1 then
			t0 = val
			t0 >>= 24
			t0 |= 0xF8
			mem8[dst] = t0
			t0 = val
			t0 >>= 18
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 1] = t0
			t0 = val
			t0 >>= 12
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 2] = t0
			t0 = val
			t0 >>= 6
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 3] = t0
			t0 = val
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 4] = t0
			res = 5
			ret
		end
		movi @t1, 0x80000000
		if val <u t1 then
			t0 = val
			t0 >>= 30
			t0 |= 0xFC
			mem8[dst] = t0
			t0 = val
			t0 >>= 24
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 1] = t0
			t0 = val
			t0 >>= 18
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 2] = t0
			t0 = val
			t0 >>= 12
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 3] = t0
			t0 = val
			t0 >>= 6
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 4] = t0
			t0 = val
			t0 &= 0x3F
			t0 |= 0x80
			mem8[dst + 5] = t0
			res = 6
			ret
		end
		t0 = 0xFE
		mem8[dst] = t0
		t0 = val
		t0 >>= 30
		t0 &= 0x3F
		t0 |= 0x80
		mem8[dst + 1] = t0
		t0 = val
		t0 >>= 24
		t0 &= 0x3F
		t0 |= 0x80
		mem8[dst + 2] = t0
		t0 = val
		t0 >>= 18
		t0 &= 0x3F
		t0 |= 0x80
		mem8[dst + 3] = t0
		t0 = val
		t0 >>= 12
		t0 &= 0x3F
		t0 |= 0x80
		mem8[dst + 4] = t0
		t0 = val
		t0 >>= 6
		t0 &= 0x3F
		t0 |= 0x80
		mem8[dst + 5] = t0
		t0 = val
		t0 &= 0x3F
		t0 |= 0x80
		mem8[dst + 6] = t0
		res = 7
		ret
	end

// ============================================================================
// STREAMINFO Parser & Frame Header Parser
// ============================================================================

// _parse_streaminfo(dec: *FlacDecoder, buf: *const u8) -> i32 (Status)
_parse_streaminfo:
	do
		let dec @ abi.arg0, buf @ abi.arg1
		let pk0 @ abi.arg2, pk1 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		// min_blocksize (u16 BE)
		t0 = mem8[buf + 0]
		t0 <<= 8
		t1 = mem8[buf + 1]
		t0 |= t1
		mem32[dec + FlacDecoder.min_blocksize] = t0:32

		// max_blocksize (u16 BE), must be >= 16
		t0 = mem8[buf + 2]
		t0 <<= 8
		t1 = mem8[buf + 3]
		t0 |= t1
		if t0 <u 16 then
			res = at.Status.CORRUPT
			ret
		end
		mem32[dec + FlacDecoder.max_blocksize] = t0:32

		// min_framesize (u24 BE)
		t0 = mem8[buf + 4]
		t0 <<= 16
		t1 = mem8[buf + 5]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[buf + 6]
		t0 |= t1
		mem32[dec + FlacDecoder.min_framesize] = t0:32

		// max_framesize (u24 BE)
		t0 = mem8[buf + 7]
		t0 <<= 16
		t1 = mem8[buf + 8]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[buf + 9]
		t0 |= t1
		mem32[dec + FlacDecoder.max_framesize] = t0:32

		// Bytes 10..17 -> 64-bit BE packed (20b sr, 3b ch-1, 5b bps-1, 36b total_samples)
		pk0 = 0
		pk1 = 10
		while pk1 <u 18 do
			t0 = mem8[buf + pk1]
			pk0 <<= 8
			pk0 |= t0
			pk1 += 1
		end

		// sample_rate (top 20 bits)
		t0 = pk0
		t0 >>= 44
		if t0 == 0 then
			res = at.Status.CORRUPT
			ret
		end
		mem32[dec + FlacDecoder.sample_rate] = t0:32

		// channels ((bits 43..41) + 1 => 1..8)
		t0 = pk0
		t0 >>= 41
		t0 &= 7
		t0 += 1
		mem32[dec + FlacDecoder.channels] = t0:32

		// bps ((bits 40..36) + 1 => 4..32)
		t0 = pk0
		t0 >>= 36
		t0 &= 31
		t0 += 1
		if t0 <u 4 then
			res = at.Status.CORRUPT
			ret
		end
		mem32[dec + FlacDecoder.bps] = t0:32

		// total_samples (low 36 bits)
		t0 = pk0
		t0 <<= 28
		t0 >>= 28
		mem64[dec + FlacDecoder.total_samples] = t0

		// Copy 16-byte MD5 (bytes 18..33)
		t0 = mem64[buf + 18]
		mem64[dec + FlacDecoder.md5] = t0
		t0 = mem64[buf + 26]
		mem64[dec + FlacDecoder.md5 + 8] = t0

		res = at.Status.OK
		ret
	end

// _parse_frame_header(dec: *const FlacDecoder, buf: *const u8, len: usize, out_hdr: *_FrameHdr) -> i32
_parse_frame_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_buf @ abi.s1, sv_len @ abi.s2, sv_hdr @ abi.s3, sv_pos @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bs_code: u64, sr_code: u64, ch_asgn: u64, ss_code: u64, utf_val: u64), align 16
			sv_dec = a0
			sv_buf = a1
			sv_len = a2
			sv_hdr = a3

			if sv_len <u 6 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end

			// Sync code: 0xFF followed by 0xF8 or 0xF9 (14-bit 0x3FFE + reserved 0 + strategy)
			t0 = mem8[sv_buf + 0]
			if t0 ~= 0xFF then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			t0 = mem8[sv_buf + 1]
			t1 = t0
			t1 &= 0xFC
			if t1 ~= 0xF8 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			t0 &= 1
			mem32[sv_hdr + _FrameHdr.var_block] = t0:32

			// Byte 2: bs_code (hi 4) | sr_code (lo 4)
			t0 = mem8[sv_buf + 2]
			t1 = t0
			t1 >>= 4
			if t1 == 0 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			mem64[stack + frame.bs_code] = t1
			t0 &= 0x0F
			if t0 == 15 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			mem64[stack + frame.sr_code] = t0

			// Byte 3: ch_assign (hi 4) | ss_code (bits 3..1) | reserved 0 (bit 0)
			t0 = mem8[sv_buf + 3]
			t1 = t0
			t1 &= 1
			if t1 ~= 0 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			t1 = t0
			t1 >>= 4
			if t1 >u 10 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			mem64[stack + frame.ch_asgn] = t1
			mem32[sv_hdr + _FrameHdr.ch_assign] = t1:32
			if t1 <=u 7 then
				t1 += 1
			else
				t1 = 2
			end
			mem32[sv_hdr + _FrameHdr.channels] = t1:32

			t1 = t0
			t1 >>= 1
			t1 &= 7
			if t1 == 3 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			mem64[stack + frame.ss_code] = t1

			// Decode UTF-8 frame/sample number at offset 4
			a0 = sv_buf
			a0 += 4
			a1 = sv_len
			a1 -= 4
			addr_stack @a2, frame.utf_val
			invoke _decode_utf8_u64
			if r0 <s 0 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			sv_pos = 4
			sv_pos += r0
			t0 = mem64[stack + frame.utf_val]
			mem64[sv_hdr + _FrameHdr.sample_num] = t0

			// Resolve blocksize
			t0 = mem64[stack + frame.bs_code]
			if t0 == 1 then
				t1 = 192
			elseif t0 <=u 5 then
				t0 -= 2
				a0 = 576
				a1 = t0
				invoke _shl64
				t1 = r0
			elseif t0 == 6 then
				if sv_pos >=u sv_len then
					r0 = at.Status.CORRUPT
					goto .pfh_done
				end
				t1 = mem8[sv_buf + sv_pos]
				sv_pos += 1
				t1 += 1
			elseif t0 == 7 then
				t1 = sv_pos
				t1 += 2
				if t1 >u sv_len then
					r0 = at.Status.CORRUPT
					goto .pfh_done
				end
				a0 = sv_buf
				a0 += sv_pos
				t1 = mem8[a0]
				t1 <<= 8
				t0 = mem8[a0 + 1]
				t1 |= t0
				sv_pos += 2
				t1 += 1
			else
				t0 -= 8
				a0 = 256
				a1 = t0
				invoke _shl64
				t1 = r0
			end
			mem32[sv_hdr + _FrameHdr.blocksize] = t1:32

			// Resolve sample_rate
			t0 = mem64[stack + frame.sr_code]
			if t0 == 0 then
				t1 = mem32[sv_dec + FlacDecoder.sample_rate]
			elseif t0 <=u 11 then
				addr.near @a0, _flac_srate_table
				t1 = mem32[a0 + t0 * 4]
			elseif t0 == 12 then
				if sv_pos >=u sv_len then
					r0 = at.Status.CORRUPT
					goto .pfh_done
				end
				t1 = mem8[sv_buf + sv_pos]
				sv_pos += 1
				a0 = 1000
				t1 *= a0
			elseif t0 == 13 then
				t1 = sv_pos
				t1 += 2
				if t1 >u sv_len then
					r0 = at.Status.CORRUPT
					goto .pfh_done
				end
				a0 = sv_buf
				a0 += sv_pos
				t1 = mem8[a0]
				t1 <<= 8
				t0 = mem8[a0 + 1]
				t1 |= t0
				sv_pos += 2
			else
				t1 = sv_pos
				t1 += 2
				if t1 >u sv_len then
					r0 = at.Status.CORRUPT
					goto .pfh_done
				end
				a0 = sv_buf
				a0 += sv_pos
				t1 = mem8[a0]
				t1 <<= 8
				t0 = mem8[a0 + 1]
				t1 |= t0
				sv_pos += 2
				a0 = 10
				t1 *= a0
			end
			mem32[sv_hdr + _FrameHdr.sample_rate] = t1:32

			// Resolve sample size (bps)
			t0 = mem64[stack + frame.ss_code]
			match t0
				when 0 then
					t1 = mem32[sv_dec + FlacDecoder.bps]
				when 1 then
					t1 = 8
				when 2 then
					t1 = 12
				when 4 then
					t1 = 16
				when 5 then
					t1 = 20
				when 6 then
					t1 = 24
				when 7 then
					t1 = 32
				else
					r0 = at.Status.CORRUPT
					goto .pfh_done
			end
			mem32[sv_hdr + _FrameHdr.bps] = t1:32

			// Verify CRC-8 byte at sv_pos
			if sv_pos >=u sv_len then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end
			a0 = sv_buf
			a1 = sv_pos
			invoke crc8
			t0 = mem8[sv_buf + sv_pos]
			if r0:32 ~= t0:32 then
				r0 = at.Status.CORRUPT
				goto .pfh_done
			end

			sv_pos += 1
			mem32[sv_hdr + _FrameHdr.hdr_bytes] = sv_pos:32
			r0 = at.Status.OK

			.pfh_done:
		end
		ret
	end

// ============================================================================
// Rice / Rice2 Residual Decoder & Subframe Decoder
// ============================================================================

// _decode_rice_residual(desc: *_RiceDesc) -> i32 (Status)
_decode_rice_residual:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_br @ abi.s0, sv_dst @ abi.s1, sv_nparts @ abi.s2, sv_part @ abi.s3, sv_cnt @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pbits: u64, esc_val: u64, part_sz: u64, pred_ord: u64, param: u64, idx: u64, po: u64), align 16
			sv_br = mem64[a0 + _RiceDesc.br]
			sv_dst = mem64[a0 + _RiceDesc.dst]
			t0 = mem32[a0 + _RiceDesc.blocksize]
			mem64[stack + frame.part_sz] = t0
			t1 = mem32[a0 + _RiceDesc.pred_order]
			mem64[stack + frame.pred_ord] = t1

			// 2-bit coding method: 0 = RICE (4b, esc 15), 1 = RICE2 (5b, esc 31)
			a0 = sv_br
			a1 = 2
			invoke _br_read_bits
			if r0 == 0 then
				t0 = 4
				t1 = 15
			elseif r0 == 1 then
				t0 = 5
				t1 = 31
			else
				r0 = at.Status.CORRUPT
				goto .drr_done
			end
			mem64[stack + frame.pbits] = t0
			mem64[stack + frame.esc_val] = t1

			// 4-bit partition order po (0..15)
			a0 = sv_br
			a1 = 4
			invoke _br_read_bits
			mem64[stack + frame.po] = r0

			// nparts = 1 << po; verify blocksize % nparts == 0 and (blocksize >> po) >= pred_order
			a1 = r0
			a0 = 1
			invoke _shl64
			sv_nparts = r0

			t1 = mem64[stack + frame.part_sz]
			a0 = t1
			a1 = sv_nparts
			a1 -= 1
			a0 &= a1
			if a0 ~= 0 then
				r0 = at.Status.CORRUPT
				goto .drr_done
			end

			a0 = t1
			a1 = mem64[stack + frame.po]
			invoke _shr64
			mem64[stack + frame.part_sz] = r0

			t1 = mem64[stack + frame.pred_ord]
			if r0 <u t1 then
				r0 = at.Status.CORRUPT
				goto .drr_done
			end

			t0 = 0
			mem64[stack + frame.idx] = t0
			sv_part = 0
			while sv_part <u sv_nparts do
				// Sample count in this partition
				sv_cnt = mem64[stack + frame.part_sz]
				if sv_part == 0 then
					t0 = mem64[stack + frame.pred_ord]
					sv_cnt -= t0
				end

				// Read Rice parameter (4 or 5 bits)
				a0 = sv_br
				a1 = mem64[stack + frame.pbits]
				invoke _br_read_bits
				t0 = mem32[sv_br + _BitR.err]
				if t0 ~= 0 then
					r0 = at.Status.CORRUPT
					goto .drr_done
				end
				mem64[stack + frame.param] = r0

				t1 = mem64[stack + frame.esc_val]
				if r0 == t1 then
					// Escape partition: 5-bit raw_bps
					a0 = sv_br
					a1 = 5
					invoke _br_read_bits
					mem64[stack + frame.param] = r0
					while sv_cnt >u 0 do
						t0 = mem64[stack + frame.param]
						if t0 == 0 then
							r0 = 0
						else
							a0 = sv_br
							a1 = t0
							invoke _br_read_signed
						end
						t1 = mem64[stack + frame.idx]
						mem64[sv_dst + t1 * 8] = r0
						t1 += 1
						mem64[stack + frame.idx] = t1
						sv_cnt -= 1
					end
				else
					// Normal Rice partition
					while sv_cnt >u 0 do
						a0 = sv_br
						invoke _br_read_unary
						t0 = mem32[sv_br + _BitR.err]
						if t0 ~= 0 then
							r0 = at.Status.CORRUPT
							goto .drr_done
						end
						a1 = mem64[stack + frame.param]
						if a1 >u 0 then
							a0 := r0
							invoke _shl64
							t0 = r0
							mem64[stack + frame.esc_val] = t0
							a0 = sv_br
							a1 = mem64[stack + frame.param]
							invoke _br_read_bits
							t0 = mem64[stack + frame.esc_val]
							r0 |= t0
						end
						// Restore esc_val for next partition (if pbits==4 -> 15 else 31)
						// Zigzag unfold: (u & 1) ? -((u >> 1) + 1) : (u >> 1)
						t0 = r0
						t0 &= 1
						r0 >>= 1
						if t0 ~= 0 then
							r0 += 1
							t1 = 0
							t1 -= r0
							r0 = t1
						end
						t1 = mem64[stack + frame.idx]
						mem64[sv_dst + t1 * 8] = r0
						t1 += 1
						mem64[stack + frame.idx] = t1
						sv_cnt -= 1
					end
					// Restore esc_val after inner loop
					t0 = mem64[stack + frame.pbits]
					if t0 == 4 then
						t1 = 15
					else
						t1 = 31
					end
					mem64[stack + frame.esc_val] = t1
				end

				t0 = mem32[sv_br + _BitR.err]
				if t0 ~= 0 then
					r0 = at.Status.CORRUPT
					goto .drr_done
				end
				sv_part += 1
			end

			r0 = at.Status.OK
			.drr_done:
		end
		ret
	end

// _decode_subframe(desc: *_SubDecDesc) -> i32 (Status)
_decode_subframe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_br @ abi.s0, sv_dst @ abi.s1, sv_blk @ abi.s2, sv_bps @ abi.s3, sv_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sf_type: u64, wasted: u64, order: u64, qlp_prec: u64, qlp_sh: u64, rdesc: _RiceDesc, coeffs: i64[32]), align 16
			sv_br = mem64[a0 + _SubDecDesc.br]
			sv_dst = mem64[a0 + _SubDecDesc.dst]
			sv_blk = mem32[a0 + _SubDecDesc.blocksize]
			sv_bps = mem32[a0 + _SubDecDesc.sub_bps]

			// Read 8-bit subframe header
			a0 = sv_br
			a1 = 8
			invoke _br_read_bits
			t0 = mem32[sv_br + _BitR.err]
			if t0 ~= 0 then
				r0 = at.Status.CORRUPT
				goto .dsf_done
			end

			// Bit 7 MUST be 0
			t0 = r0
			t0 &= 0x80
			if t0 ~= 0 then
				r0 = at.Status.CORRUPT
				goto .dsf_done
			end

			t1 = r0
			t1 >>= 1
			t1 &= 0x3F
			mem64[stack + frame.sf_type] = t1

			// Bit 0: wasted bits flag
			t0 = r0
			t0 &= 1
			if t0 ~= 0 then
				a0 = sv_br
				invoke _br_read_unary
				t1 = mem32[sv_br + _BitR.err]
				if t1 ~= 0 then
					r0 = at.Status.CORRUPT
					goto .dsf_done
				end
				r0 += 1
				if r0 >=u sv_bps then
					r0 = at.Status.CORRUPT
					goto .dsf_done
				end
				sv_bps -= r0
				mem64[stack + frame.wasted] = r0
			else
				t0 = 0
				mem64[stack + frame.wasted] = t0
			end

			t0 = mem64[stack + frame.sf_type]
			if t0 == 0 then
				// CONSTANT
				a0 = sv_br
				a1 = sv_bps
				invoke _br_read_signed
				sv_i = 0
				while sv_i <u sv_blk do
					mem64[sv_dst + sv_i * 8] = r0
					sv_i += 1
				end
			elseif t0 == 1 then
				// VERBATIM
				sv_i = 0
				while sv_i <u sv_blk do
					a0 = sv_br
					a1 = sv_bps
					invoke _br_read_signed
					mem64[sv_dst + sv_i * 8] = r0
					sv_i += 1
				end
			elseif t0 >=u 8 then
				if t0 <=u 12 then
					// FIXED (order 0..4)
					t0 -= 8
					mem64[stack + frame.order] = t0
					if t0 >u sv_blk then
						r0 = at.Status.CORRUPT
						goto .dsf_done
					end

					// Read warm-up samples
					sv_i = 0
					while sv_i <u t0 do
						a0 = sv_br
						a1 = sv_bps
						invoke _br_read_signed
						mem64[sv_dst + sv_i * 8] = r0
						sv_i += 1
						t0 = mem64[stack + frame.order]
					end

					// Decode Rice residuals into sv_dst + order*8
					mem64[stack + frame.rdesc + _RiceDesc.br] = sv_br
					t0 = mem64[stack + frame.order]
					t1 = t0
					t1 <<= 3
					t1 += sv_dst
					mem64[stack + frame.rdesc + _RiceDesc.dst] = t1
					mem32[stack + frame.rdesc + _RiceDesc.blocksize] = sv_blk:32
					mem32[stack + frame.rdesc + _RiceDesc.pred_order] = t0:32
					addr_stack @a0, frame.rdesc
					invoke _decode_rice_residual
					if r0 ~= at.Status.OK then
						goto .dsf_done
					end

					// Apply exact i64 FIXED recurrence
					t0 = mem64[stack + frame.order]
					sv_i = t0
					match t0
						when 1 then
							while sv_i <u sv_blk do
								t0 = mem64[sv_dst + sv_i * 8]
								a0 = sv_i
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								t0 += t1
								mem64[sv_dst + sv_i * 8] = t0
								sv_i += 1
							end
						when 2 then
							while sv_i <u sv_blk do
								t0 = mem64[sv_dst + sv_i * 8]
								a0 = sv_i
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								t1 <<= 1
								t0 += t1
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								t0 -= t1
								mem64[sv_dst + sv_i * 8] = t0
								sv_i += 1
							end
						when 3 then
							while sv_i <u sv_blk do
								t0 = mem64[sv_dst + sv_i * 8]
								a0 = sv_i
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								a1 = t1
								a1 <<= 1
								a1 += t1
								t0 += a1
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								a1 = t1
								a1 <<= 1
								a1 += t1
								t0 -= a1
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								t0 += t1
								mem64[sv_dst + sv_i * 8] = t0
								sv_i += 1
							end
						when 4 then
							while sv_i <u sv_blk do
								t0 = mem64[sv_dst + sv_i * 8]
								a0 = sv_i
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								t1 <<= 2
								t0 += t1
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								a1 = t1
								a1 <<= 2
								t1 <<= 1
								a1 += t1
								t0 -= a1
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								t1 <<= 2
								t0 += t1
								a0 -= 1
								t1 = mem64[sv_dst + a0 * 8]
								t0 -= t1
								mem64[sv_dst + sv_i * 8] = t0
								sv_i += 1
							end
					end
				elseif t0 >=u 32 then
					// LPC (order 1..32)
					t0 -= 31
					mem64[stack + frame.order] = t0
					if t0 >u sv_blk then
						r0 = at.Status.CORRUPT
						goto .dsf_done
					end

					// Read warm-up samples
					sv_i = 0
					while sv_i <u t0 do
						a0 = sv_br
						a1 = sv_bps
						invoke _br_read_signed
						mem64[sv_dst + sv_i * 8] = r0
						sv_i += 1
						t0 = mem64[stack + frame.order]
					end

					// 4-bit qlp_prec (15 invalid), +1 => 1..15 bits
					a0 = sv_br
					a1 = 4
					invoke _br_read_bits
					if r0 == 15 then
						r0 = at.Status.CORRUPT
						goto .dsf_done
					end
					r0 += 1
					mem64[stack + frame.qlp_prec] = r0

					// 5-bit signed qlp_shift (negative is invalid per RFC 9639)
					a0 = sv_br
					a1 = 5
					invoke _br_read_signed
					if r0 <s 0 then
						r0 = at.Status.CORRUPT
						goto .dsf_done
					end
					mem64[stack + frame.qlp_sh] = r0

					// Read order signed qlp_prec-bit coefficients
					sv_i = 0
					t0 = mem64[stack + frame.order]
					while sv_i <u t0 do
						a0 = sv_br
						a1 = mem64[stack + frame.qlp_prec]
						invoke _br_read_signed
						addr_stack @t1, frame.coeffs
						mem64[t1 + sv_i * 8] = r0
						sv_i += 1
						t0 = mem64[stack + frame.order]
					end

					// Decode Rice residuals into sv_dst + order*8
					mem64[stack + frame.rdesc + _RiceDesc.br] = sv_br
					t0 = mem64[stack + frame.order]
					t1 = t0
					t1 <<= 3
					t1 += sv_dst
					mem64[stack + frame.rdesc + _RiceDesc.dst] = t1
					mem32[stack + frame.rdesc + _RiceDesc.blocksize] = sv_blk:32
					mem32[stack + frame.rdesc + _RiceDesc.pred_order] = t0:32
					addr_stack @a0, frame.rdesc
					invoke _decode_rice_residual
					if r0 ~= at.Status.OK then
						goto .dsf_done
					end

					// Reconstruct using exact 64-bit i64 LPC accumulator
					sv_i = mem64[stack + frame.order]
					while sv_i <u sv_blk do
						a0 = 0          // sum = 0
						a1 = 0          // j = 0
						t0 = mem64[stack + frame.order]
						while a1 <u t0 do
							addr_stack @t1, frame.coeffs
							a2 = mem64[t1 + a1 * 8]
							t1 = sv_i
							t1 -= 1
							t1 -= a1
							t1 = mem64[sv_dst + t1 * 8]
							a2 *= t1
							a0 += a2
							a1 += 1
						end
						// sum >>> qlp_sh
						a1 = mem64[stack + frame.qlp_sh]
						invoke _sar64
						t0 = mem64[sv_dst + sv_i * 8]
						t0 += r0
						mem64[sv_dst + sv_i * 8] = t0
						sv_i += 1
					end
				else
					r0 = at.Status.CORRUPT
					goto .dsf_done
				end
			else
				r0 = at.Status.CORRUPT
				goto .dsf_done
			end

			t0 = mem32[sv_br + _BitR.err]
			if t0 ~= 0 then
				r0 = at.Status.CORRUPT
				goto .dsf_done
			end

			// Apply wasted bits shift-left if k > 0
			t0 = mem64[stack + frame.wasted]
			if t0 >u 0 then
				sv_i = 0
				while sv_i <u sv_blk do
					a0 = mem64[sv_dst + sv_i * 8]
					a1 = mem64[stack + frame.wasted]
					invoke _shl64
					mem64[sv_dst + sv_i * 8] = r0
					sv_i += 1
				end
			end

			r0 = at.Status.OK
			.dsf_done:
		end
		ret
	end

// ============================================================================
// Frame Fetch & Decode Driver (Native FLAC + Ogg-FLAC)
// ============================================================================

// _decode_next_frame(dec: *FlacDecoder) -> i32 (1 = frame decoded, 0 = EOF, <0 = Status)
_decode_next_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_in @ abi.s1, sv_pcm @ abi.s2, sv_ch @ abi.s3, sv_blk @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(br: _BitR, fhdr: _FrameHdr, sdesc: _SubDecDesc, pkt_len: u64, ch_asgn: u64), align 16
			sv_dec = a0
			sv_in = mem64[sv_dec + FlacDecoder.scratch]
			movi @t0, _DEC_IN_BUF_OFF
			sv_in += t0
			sv_pcm = mem64[sv_dec + FlacDecoder.scratch]
			movi @t0, _DEC_PCM_BUF_OFF
			sv_pcm += t0

			// Refill input buffer (Ogg packet OR native FLAC sliding window)
			t0 = mem32[sv_dec + FlacDecoder.is_ogg]
			if t0 ~= 0 then
				// Ogg-FLAC: pull next audio packet, skipping header/metadata packets (first byte != 0xFF)
				.dnf_ogg_next:
				a0 = sv_dec
				a0 += FlacDecoder.ogg_st
				a1 = sv_in
				movi @a2, _DEC_IN_BUF_CAP
				addr_stack @a3, frame.pkt_len
				invoke ogg.source_next_packet
				if r0 == ogg.PKT_EOF then
					t0 = 1
					mem32[sv_dec + FlacDecoder.eof_reached] = t0:32
					r0 = 0
					goto .dnf_done
				end
				if r0 ~= ogg.PKT_OK then
					r0 = at.Status.CORRUPT
					goto .dnf_done
				end
				t0 = mem64[stack + frame.pkt_len]
				if t0 <u 2 then
					goto .dnf_ogg_next
				end
				t1 = mem8[sv_in]
				if t1 ~= 0xFF then
					goto .dnf_ogg_next
				end
				mem32[sv_dec + FlacDecoder.in_len] = t0:32
				t0 = 0
				mem32[sv_dec + FlacDecoder.in_pos] = t0:32
			else
				// Native FLAC: compact unread bytes to front of in_buf
				t0 = mem32[sv_dec + FlacDecoder.in_pos]
				t1 = mem32[sv_dec + FlacDecoder.in_len]
				if t0 >u 0 then
					if t0 <u t1 then
						a2 = t1
						a2 -= t0
						a0 = sv_in
						a1 = sv_in
						a1 += t0
						invoke _copy_bytes
						t0 = mem32[sv_dec + FlacDecoder.in_pos]
						t1 = mem32[sv_dec + FlacDecoder.in_len]
						t1 -= t0
					else
						t1 = 0
					end
					a0 = mem64[sv_dec + FlacDecoder.in_file_off]
					a0 += t0
					mem64[sv_dec + FlacDecoder.in_file_off] = a0
					mem32[sv_dec + FlacDecoder.in_len] = t1:32
					t0 = 0
					mem32[sv_dec + FlacDecoder.in_pos] = t0:32
				end

				// Top up in_buf up to _DEC_IN_BUF_CAP
				t1 = mem32[sv_dec + FlacDecoder.in_len]
				movi @a3, _DEC_IN_BUF_CAP
				while t1 <u a3 do
					a0 = mem64[sv_dec + FlacDecoder.src]
					a1 = sv_in
					a1 += t1
					movi @a2, _DEC_IN_BUF_CAP
					a2 -= t1
					invoke astream.source_read
					if r0 <s 0 then
						goto .dnf_done
					end
					if r0 == 0 then
						break
					end
					t1 = mem32[sv_dec + FlacDecoder.in_len]
					t1 += r0
					mem32[sv_dec + FlacDecoder.in_len] = t1:32
					movi @a3, _DEC_IN_BUF_CAP
				end

				t1 = mem32[sv_dec + FlacDecoder.in_len]
				if t1 == 0 then
					t0 = 1
					mem32[sv_dec + FlacDecoder.eof_reached] = t0:32
					r0 = 0
					goto .dnf_done
				end
			end

			// Parse frame header + verify CRC-8
			a0 = sv_dec
			a1 = sv_in
			a2 = mem32[sv_dec + FlacDecoder.in_len]
			addr_stack @a3, frame.fhdr
			invoke _parse_frame_header
			if r0 ~= at.Status.OK then
				goto .dnf_done
			end

			sv_blk = mem32[stack + frame.fhdr + _FrameHdr.blocksize]
			sv_ch = mem32[stack + frame.fhdr + _FrameHdr.channels]
			// Enforce frame format consistency with STREAMINFO (prevents mid-stream OOB)
			t0 = mem32[sv_dec + FlacDecoder.channels]
			if sv_ch ~= t0 then
				r0 = at.Status.CORRUPT
				goto .dnf_done
			end
			t0 = mem32[stack + frame.fhdr + _FrameHdr.bps]
			t1 = mem32[sv_dec + FlacDecoder.bps]
			if t0 ~= t1 then
				r0 = at.Status.CORRUPT
				goto .dnf_done
			end
			t0 = mem32[stack + frame.fhdr + _FrameHdr.sample_rate]
			t1 = mem32[sv_dec + FlacDecoder.sample_rate]
			if t0 ~= t1 then
				r0 = at.Status.CORRUPT
				goto .dnf_done
			end
			t0 = mem32[stack + frame.fhdr + _FrameHdr.ch_assign]
			mem64[stack + frame.ch_asgn] = t0

			// Check pcm_buf capacity: sv_blk * sv_ch * 8 <= scratch_len - _DEC_PCM_BUF_OFF
			t0 = sv_blk
			t0 *= sv_ch
			t0 <<= 3
			t1 = mem64[sv_dec + FlacDecoder.scratch_len]
			movi @a0, _DEC_PCM_BUF_OFF
			t1 -= a0
			if t0 >u t1 then
				r0 = at.Status.BUFFER
				goto .dnf_done
			end

			// Init BitReader at hdr_bytes offset inside sv_in
			mem64[stack + frame.br + _BitR.data] = sv_in
			t0 = mem32[sv_dec + FlacDecoder.in_len]
			mem64[stack + frame.br + _BitR.len] = t0
			t0 = mem32[stack + frame.fhdr + _FrameHdr.hdr_bytes]
			mem64[stack + frame.br + _BitR.pos] = t0
			t0 = 0
			mem64[stack + frame.br + _BitR.bit_buf] = t0
			mem32[stack + frame.br + _BitR.bit_count] = t0:32
			mem32[stack + frame.br + _BitR.err] = t0:32

			// Decode all subframes
			sv_ch = 0
			a2 = mem32[stack + frame.fhdr + _FrameHdr.channels]
			while sv_ch <u a2 do
				t0 = mem32[stack + frame.fhdr + _FrameHdr.bps]
				t1 = mem64[stack + frame.ch_asgn]
				if t1 == 8 then
					if sv_ch == 1 then
						t0 += 1
					end
				elseif t1 == 9 then
					if sv_ch == 0 then
						t0 += 1
					end
				elseif t1 == 10 then
					if sv_ch == 1 then
						t0 += 1
					end
				end

				addr_stack @a0, frame.br
				mem64[stack + frame.sdesc + _SubDecDesc.br] = a0
				a1 = sv_ch
				a1 *= sv_blk
				a1 <<= 3
				a1 += sv_pcm
				mem64[stack + frame.sdesc + _SubDecDesc.dst] = a1
				mem32[stack + frame.sdesc + _SubDecDesc.blocksize] = sv_blk:32
				mem32[stack + frame.sdesc + _SubDecDesc.sub_bps] = t0:32
				addr_stack @a0, frame.sdesc
				invoke _decode_subframe
				if r0 ~= at.Status.OK then
					goto .dnf_done
				end
				sv_ch += 1
				a2 = mem32[stack + frame.fhdr + _FrameHdr.channels]
			end

			// Byte-align & verify CRC-16 footer
			addr_stack @a0, frame.br
			invoke _br_align_byte
			a1 = mem64[stack + frame.br + _BitR.pos]
			t0 = a1
			t0 += 2
			t1 = mem32[sv_dec + FlacDecoder.in_len]
			if t0 >u t1 then
				r0 = at.Status.CORRUPT
				goto .dnf_done
			end

			a0 = sv_in
			// a1 = frame_body_len
			invoke crc16
			a1 = mem64[stack + frame.br + _BitR.pos]
			a2 = sv_in
			a2 += a1
			t0 = mem8[a2]
			t0 <<= 8
			t1 = mem8[a2 + 1]
			t0 |= t1
			if r0:32 ~= t0:32 then
				r0 = at.Status.CORRUPT
				goto .dnf_done
			end

			// Advance in_pos past CRC-16
			a1 += 2
			mem32[sv_dec + FlacDecoder.in_pos] = a1:32

			// Apply stereo decorrelation (Left-Side=8, Right-Side=9, Mid-Side=10)
			t0 = mem64[stack + frame.ch_asgn]
			if t0 >=u 8 then
				a0 = sv_pcm                 // ch0
				a1 = sv_blk
				a1 <<= 3
				a1 += sv_pcm                // ch1
				a2 = 0
				if t0 == 8 then
					// Left-Side: R = L - S
					while a2 <u sv_blk do
						t0 = mem64[a0 + a2 * 8]
						t1 = mem64[a1 + a2 * 8]
						t0 -= t1
						mem64[a1 + a2 * 8] = t0
						a2 += 1
					end
				elseif t0 == 9 then
					// Right-Side: L = R + S
					while a2 <u sv_blk do
						t0 = mem64[a0 + a2 * 8]
						t1 = mem64[a1 + a2 * 8]
						t0 += t1
						mem64[a0 + a2 * 8] = t0
						a2 += 1
					end
				else
					// Mid-Side: s = S; m = (M << 1) | (s & 1); L = (m + s) >>> 1; R = (m - s) >>> 1
					while a2 <u sv_blk do
						t0 = mem64[a0 + a2 * 8]
						t1 = mem64[a1 + a2 * 8]
						a3 = t1
						a3 &= 1
						t0 <<= 1
						t0 |= a3
						a3 = t0
						a3 += t1
						a3 >>>= 1
						mem64[a0 + a2 * 8] = a3
						t0 -= t1
						t0 >>>= 1
						mem64[a1 + a2 * 8] = t0
						a2 += 1
					end
				end
			end

			mem32[sv_dec + FlacDecoder.blk_frames] = sv_blk:32
			t0 = 0
			mem32[sv_dec + FlacDecoder.blk_pos] = t0:32
			r0 = 1

			.dnf_done:
		end
		ret
	end

// ============================================================================
// Public Decoder API
// ============================================================================

// probe(head: *const u8, len: usize) -> u32 (0..100 confidence)
probe:
	do
		let head @ abi.arg0, len @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, off @ abi.arg2
		let res @ abi.ret0

		if head == 0 then
			res = 0
			ret
		end
		if len <u 4 then
			res = 0
			ret
		end

		// Direct Native FLAC: "fLaC"
		t0 = mem32[head]
		movi @t1, _MAGIC_FLAC
		if t0:32 == t1:32 then
			res = 100
			ret
		end

		// Ogg-FLAC: "OggS" with BOS payload starting with 0x7F "FLAC"
		movi @t1, _MAGIC_OGGS
		if t0:32 == t1:32 then
			if len >=u 33 then
				off = mem8[head + 26]
				off += 27
				t0 = off
				t0 += 5
				if t0 <=u len then
					off += head
					t0 = mem8[off]
					if t0 == 0x7F then
						t0 = mem8[off + 1]
						if t0 == 0x46 then
							t0 = mem8[off + 2]
							if t0 == 0x4C then
								t0 = mem8[off + 3]
								if t0 == 0x41 then
									t0 = mem8[off + 4]
									if t0 == 0x43 then
										res = 100
										ret
									end
								end
							end
						end
					end
				end
			end
			res = 0
			ret
		end

		// ID3v2-prefixed Native FLAC: "ID3" + synchsafe size + "fLaC"
		if len >=u 14 then
			t0 = mem8[head + 0]
			if t0 == 0x49 then
				t0 = mem8[head + 1]
				if t0 == 0x44 then
					t0 = mem8[head + 2]
					if t0 == 0x33 then
						t0 = mem8[head + 6]
						t1 = mem8[head + 7]
						off = t0
						off |= t1
						t0 = mem8[head + 8]
						off |= t0
						t0 = mem8[head + 9]
						off |= t0
						off &= 0x80
						if off == 0 then
							off = mem8[head + 6]
							off <<= 21
							t0 = mem8[head + 7]
							t0 <<= 14
							off |= t0
							t0 = mem8[head + 8]
							t0 <<= 7
							off |= t0
							t0 = mem8[head + 9]
							off |= t0
							off += 10
							t0 = mem8[head + 5]
							t0 &= 0x10
							if t0 ~= 0 then
								off += 10
							end
							t0 = off
							t0 += 4
							if t0 <=u len then
								t0 = mem32[head + off]
								movi @t1, _MAGIC_FLAC
								if t0:32 == t1:32 then
									res = 95
									ret
								end
							end
						end
					end
				end
			end
		end

		res = 0
		ret
	end

// query_scratch(info: *const at.StreamInfo) -> usize
query_scratch:
	do
		let res @ abi.ret0
		movi @res, _DEC_DEF_SCRATCH
		ret
	end

// open(dec: *FlacDecoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo) -> i32
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_src @ abi.s1, sv_out @ abi.s2, sv_buf @ abi.s3, sv_len @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		t0 = mem64[a2 + at.ScratchSlice.buf]
		t1 = mem64[a2 + at.ScratchSlice.len]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		movi @t0, _DEC_MIN_SCRATCH
		if t1 <u t0 then
			r0 = at.Status.BUFFER
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr4: u8[16], si_buf: u8[40], pkt_len: u64, start_off: u64, got_si: u64, is_last: u64, btype: u64, blen: u64), align 16
			sv_dec = a0
			sv_src = a1
			sv_out = a3
			sv_buf = mem64[a2 + at.ScratchSlice.buf]
			sv_len = mem64[a2 + at.ScratchSlice.len]

			// Zero FlacDecoder
			a0 = sv_dec
			a1 = FlacDecoder.SIZE
			invoke _zero_bytes

			mem64[sv_dec + FlacDecoder.src] = sv_src
			mem64[sv_dec + FlacDecoder.scratch] = sv_buf
			mem64[sv_dec + FlacDecoder.scratch_len] = sv_len

			// Record initial stream offset & size if available
			a0 = sv_src
			invoke astream.source_tell
			if r0 <s 0 then
				r0 = 0
			end
			mem64[stack + frame.start_off] = r0

			a0 = sv_src
			invoke astream.source_size
			if r0 <s 0 then
				r0 = 0
			end
			mem64[sv_dec + FlacDecoder.file_size] = r0

			// Read first 4 magic bytes
			a0 = sv_src
			addr_stack @a1, frame.hdr4
			a2 = 4
			invoke astream.source_read_exact
			if r0 ~= at.Status.OK then
				r0 = at.Status.CORRUPT
				goto .open_done
			end

			// Check for ID3v2 prefix ("ID3")
			t0 = mem8[stack + frame.hdr4 + 0]
			if t0 == 0x49 then
				t0 = mem8[stack + frame.hdr4 + 1]
				if t0 == 0x44 then
					t0 = mem8[stack + frame.hdr4 + 2]
					if t0 == 0x33 then
						// Read remaining 6 bytes of 10-byte ID3v2 header
						a0 = sv_src
						addr_stack @a1, frame.hdr4
						a1 += 4
						a2 = 6
						invoke astream.source_read_exact
						if r0 ~= at.Status.OK then
							r0 = at.Status.CORRUPT
							goto .open_done
						end
						t0 = mem8[stack + frame.hdr4 + 6]
						t1 = mem8[stack + frame.hdr4 + 7]
						a0 = t0
						a0 |= t1
						t0 = mem8[stack + frame.hdr4 + 8]
						a0 |= t0
						t0 = mem8[stack + frame.hdr4 + 9]
						a0 |= t0
						a0 &= 0x80
						if a0 ~= 0 then
							r0 = at.Status.CORRUPT
							goto .open_done
						end
						a1 = mem8[stack + frame.hdr4 + 6]
						a1 <<= 21
						t0 = mem8[stack + frame.hdr4 + 7]
						t0 <<= 14
						a1 |= t0
						t0 = mem8[stack + frame.hdr4 + 8]
						t0 <<= 7
						a1 |= t0
						t0 = mem8[stack + frame.hdr4 + 9]
						a1 |= t0
						t0 = mem8[stack + frame.hdr4 + 5]
						t0 &= 0x10
						if t0 ~= 0 then
							a1 += 10
						end
						a0 = sv_src
						invoke astream.source_skip
						if r0 ~= at.Status.OK then
							r0 = at.Status.CORRUPT
							goto .open_done
						end
						// Read 4-byte "fLaC" magic after ID3v2
						a0 = sv_src
						addr_stack @a1, frame.hdr4
						a2 = 4
						invoke astream.source_read_exact
						if r0 ~= at.Status.OK then
							r0 = at.Status.CORRUPT
							goto .open_done
						end
					end
				end
			end

			t0 = mem32[stack + frame.hdr4]
			movi @t1, _MAGIC_OGGS
			if t0:32 == t1:32 then
				// ---- Ogg-FLAC Path ----
				t0 = 1
				mem32[sv_dec + FlacDecoder.is_ogg] = t0:32

				// Seek back to start_off so ogg.SourceStream sees "OggS"
				a0 = sv_src
				a1 = mem64[stack + frame.start_off]
				a2 = at.SeekWhence.SET
				invoke astream.source_seek
				if r0 <s 0 then
					r0 = at.Status.SEEK
					goto .open_done
				end

				a0 = sv_dec
				a0 += FlacDecoder.ogg_st
				a1 = sv_src
				a2 = sv_buf
				a2 += _DEC_OGG_BUF_OFF
				movi @a3, _DEC_OGG_BUF_CAP
				invoke ogg.source_init
				if r0 ~= at.Status.OK then
					goto .open_done
				end

				// Read BOS packet into in_buf
				a0 = sv_dec
				a0 += FlacDecoder.ogg_st
				a1 = sv_buf
				movi @t0, _DEC_IN_BUF_OFF
				a1 += t0
				movi @a2, _DEC_IN_BUF_CAP
				addr_stack @a3, frame.pkt_len
				invoke ogg.source_next_packet
				if r0 ~= ogg.PKT_OK then
					r0 = at.Status.CORRUPT
					goto .open_done
				end

				t0 = mem64[stack + frame.pkt_len]
				if t0 <u 51 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				a1 = sv_buf
				movi @t0, _DEC_IN_BUF_OFF
				a1 += t0
				// Verify 0x7F "FLAC" 0x01 0x00
				t0 = mem8[a1 + 0]
				if t0 ~= 0x7F then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				t0 = mem8[a1 + 1]
				if t0 ~= 0x46 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				t0 = mem8[a1 + 2]
				if t0 ~= 0x4C then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				t0 = mem8[a1 + 3]
				if t0 ~= 0x41 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				t0 = mem8[a1 + 4]
				if t0 ~= 0x43 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				t0 = mem8[a1 + 5]
				if t0 ~= 1 then
					r0 = at.Status.UNSUPPORTED
					goto .open_done
				end
				// Verify "fLaC" at offset 9..12
				t0 = mem32[a1 + 9]
				movi @t1, _MAGIC_FLAC
				if t0:32 ~= t1:32 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				// Verify STREAMINFO block header at offset 13..16
				t0 = mem8[a1 + 13]
				t1 = t0
				t1 >>= 7
				mem64[stack + frame.is_last] = t1
				t0 &= 0x7F
				if t0 ~= 0 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end

				// header_count at offset 7..8 (u16 BE)
				t0 = mem8[a1 + 7]
				t0 <<= 8
				t1 = mem8[a1 + 8]
				t0 |= t1
				mem32[sv_dec + FlacDecoder.ogg_hdr_rem] = t0:32

				// Parse 34-byte STREAMINFO at offset 17..50
				a0 = sv_dec
				a1 += 17
				invoke _parse_streaminfo
				if r0 ~= at.Status.OK then
					goto .open_done
				end

				// Consume remaining metadata header packets
				t0 = mem64[stack + frame.is_last]
				while t0 == 0 do
					a0 = sv_dec
					a0 += FlacDecoder.ogg_st
					a1 = sv_buf
					movi @t1, _DEC_IN_BUF_OFF
					a1 += t1
					movi @a2, _DEC_IN_BUF_CAP
					addr_stack @a3, frame.pkt_len
					invoke ogg.source_next_packet
					if r0 ~= ogg.PKT_OK then
						r0 = at.Status.CORRUPT
						goto .open_done
					end
					t1 = mem64[stack + frame.pkt_len]
					if t1 <u 4 then
						r0 = at.Status.CORRUPT
						goto .open_done
					end
					a1 = sv_buf
					movi @t1, _DEC_IN_BUF_OFF
					a1 += t1
					t0 = mem8[a1]
					a0 = t0
					a0 &= 0x7F
					if a0 == 127 then
						r0 = at.Status.CORRUPT
						goto .open_done
					end
					t0 >>= 7
					mem64[stack + frame.is_last] = t0
				end
			else
				// ---- Native FLAC Path ----
				movi @t1, _MAGIC_FLAC
				if t0:32 ~= t1:32 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end

				t0 = 0
				mem64[stack + frame.got_si] = t0
				mem64[stack + frame.is_last] = t0

				.meta_loop:
				a0 = sv_src
				addr_stack @a1, frame.hdr4
				a2 = 4
				invoke astream.source_read_exact
				if r0 ~= at.Status.OK then
					r0 = at.Status.CORRUPT
					goto .open_done
				end

				t0 = mem8[stack + frame.hdr4 + 0]
				t1 = t0
				t1 >>= 7
				mem64[stack + frame.is_last] = t1
				t0 &= 0x7F
				if t0 == 127 then
					r0 = at.Status.CORRUPT
					goto .open_done
				end
				mem64[stack + frame.btype] = t0

				t1 = mem8[stack + frame.hdr4 + 1]
				t1 <<= 16
				a0 = mem8[stack + frame.hdr4 + 2]
				a0 <<= 8
				t1 |= a0
				a0 = mem8[stack + frame.hdr4 + 3]
				t1 |= a0
				mem64[stack + frame.blen] = t1

				// First metadata block MUST be STREAMINFO (type 0)
				a0 = mem64[stack + frame.got_si]
				if a0 == 0 then
					if t0 ~= 0 then
						r0 = at.Status.CORRUPT
						goto .open_done
					end
				end

				if t0 == 0 then
					// STREAMINFO (must be 34 bytes)
					if t1 ~= 34 then
						r0 = at.Status.CORRUPT
						goto .open_done
					end
					a0 = sv_src
					addr_stack @a1, frame.si_buf
					a2 = 34
					invoke astream.source_read_exact
					if r0 ~= at.Status.OK then
						r0 = at.Status.CORRUPT
						goto .open_done
					end
					a0 = sv_dec
					addr_stack @a1, frame.si_buf
					invoke _parse_streaminfo
					if r0 ~= at.Status.OK then
						goto .open_done
					end
					t0 = 1
					mem64[stack + frame.got_si] = t0
				elseif t0 == 3 then
					// SEEKTABLE: 18-byte entries
					while t1 >=u 18 do
						mem64[stack + frame.blen] = t1
						a0 = sv_src
						addr_stack @a1, frame.si_buf
						a2 = 18
						invoke astream.source_read_exact
						if r0 ~= at.Status.OK then
							r0 = at.Status.CORRUPT
							goto .open_done
						end
						// Parse sample_num (u64 BE)
						a0 = 0
						a1 = 0
						while a1 <u 8 do
							addr_stack @t0, frame.si_buf
							t0 = mem8[t0 + a1]
							a0 <<= 8
							a0 |= t0
							a1 += 1
						end
						// Skip placeholder 0xFFFFFFFFFFFFFFFF
						t0 = -1
						if a0 ~= t0 then
							a2 = mem32[sv_dec + FlacDecoder.seek_count]
							if a2 <u _DEC_MAX_SEEKS then
								a3 = sv_buf
								movi @t0, _DEC_SEEK_BUF_OFF
								a3 += t0
								t0 = a2
								t1 = SeekPoint.SIZE
								t0 *= t1
								a3 += t0
								mem64[a3 + SeekPoint.sample_num] = a0
								// Parse stream_offset (u64 BE)
								a0 = 0
								a1 = 8
								while a1 <u 16 do
									addr_stack @t0, frame.si_buf
									t0 = mem8[t0 + a1]
									a0 <<= 8
									a0 |= t0
									a1 += 1
								end
								mem64[a3 + SeekPoint.stream_offset] = a0
								// Parse frame_samples (u16 BE)
								t0 = mem8[stack + frame.si_buf + 16]
								t0 <<= 8
								t1 = mem8[stack + frame.si_buf + 17]
								t0 |= t1
								mem32[a3 + SeekPoint.frame_samples] = t0:32
								t0 = 0
								mem32[a3 + SeekPoint._pad] = t0:32
								a2 += 1
								mem32[sv_dec + FlacDecoder.seek_count] = a2:32
							end
						end
						t1 = mem64[stack + frame.blen]
						t1 -= 18
					end
					if t1 >u 0 then
						a0 = sv_src
						a1 = t1
						invoke astream.source_skip
						if r0 ~= at.Status.OK then
							r0 = at.Status.CORRUPT
							goto .open_done
						end
					end
				else
					// Skip PADDING, APPLICATION, VORBIS_COMMENT, CUESHEET, PICTURE, unknown
					if t1 >u 0 then
						a0 = sv_src
						a1 = t1
						invoke astream.source_skip
						if r0 ~= at.Status.OK then
							r0 = at.Status.CORRUPT
							goto .open_done
						end
					end
				end

				t0 = mem64[stack + frame.is_last]
				if t0 == 0 then
					goto .meta_loop
				end

				// Record first_frame_off
				a0 = sv_src
				invoke astream.source_tell
				if r0 <s 0 then
					r0 = 0
				end
				mem64[sv_dec + FlacDecoder.first_frame_off] = r0
				mem64[sv_dec + FlacDecoder.in_file_off] = r0
			end

			// Populate StreamInfo
			t0 = mem32[sv_dec + FlacDecoder.bps]
			if t0 <=u 16 then
				a3 = at.SampleFormat.I16
			elseif t0 <=u 24 then
				a3 = at.SampleFormat.I24
			else
				a3 = at.SampleFormat.I32
			end
			a0 = sv_dec
			a0 += FlacDecoder.info
			a1 = mem32[sv_dec + FlacDecoder.sample_rate]
			a2 = mem32[sv_dec + FlacDecoder.channels]
			invoke pcm.format_init
			if r0 ~= at.Status.OK then
				goto .open_done
			end

			t0 = mem32[sv_dec + FlacDecoder.is_ogg]
			if t0 ~= 0 then
				t1 = at.CodecId.OGG_FLAC
			else
				t1 = at.CodecId.FLAC
			end
			mem32[sv_dec + FlacDecoder.info + at.StreamInfo.codec] = t1:32

			t0 = at.StreamFlags.LOSSLESS
			t0 |= at.StreamFlags.VBR
			t1 = mem64[sv_src + at.ByteSource.seek]
			if t1 ~= 0 then
				t0 |= at.StreamFlags.SEEKABLE
			end
			mem32[sv_dec + FlacDecoder.info + at.StreamInfo.flags] = t0:32
			t0 = mem64[sv_dec + FlacDecoder.total_samples]
			mem64[sv_dec + FlacDecoder.info + at.StreamInfo.total_frames] = t0

			if sv_out ~= 0 then
				a0 = sv_out
				a1 = sv_dec
				a1 += FlacDecoder.info
				a2 = at.StreamInfo.SIZE
				invoke _copy_bytes
			end

			t0 = 1
			mem32[sv_dec + FlacDecoder.opened] = t0:32
			r0 = at.Status.OK

			.open_done:
		end
		ret
	end

// read_i32(dec: *FlacDecoder, dst: *i32, max_frames: u32) -> isize
read_i32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_pcm @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_done = 0
			sv_pcm = mem64[sv_dec + FlacDecoder.scratch]
			movi @t0, _DEC_PCM_BUF_OFF
			sv_pcm += t0

			while sv_rem >u 0 do
				t0 = mem32[sv_dec + FlacDecoder.blk_pos]
				t1 = mem32[sv_dec + FlacDecoder.blk_frames]
				if t0 >=u t1 then
					a0 = sv_dec
					invoke _decode_next_frame
					if r0 <s 0 then
						if sv_done >u 0 then
							break
						end
						goto .ri32_done
					end
					if r0 == 0 then
						break
					end
					t0 = mem32[sv_dec + FlacDecoder.blk_pos]
					t1 = mem32[sv_dec + FlacDecoder.blk_frames]
				end

				// Copy min(sv_rem, blk_frames - blk_pos) frames interleaved i32
				a0 = t1
				a0 -= t0
				if a0 >u sv_rem then
					a0 = sv_rem
				end
				a1 = mem32[sv_dec + FlacDecoder.channels]
				while a0 >u 0 do
					a2 = 0
					while a2 <u a1 do
						a3 = a2
						a3 *= t1
						a3 += t0
						a3 = mem64[sv_pcm + a3 * 8]
						mem32[sv_dst] = a3:32
						sv_dst += 4
						a2 += 1
					end
					t0 += 1
					sv_done += 1
					sv_rem -= 1
					a0 -= 1
				end
				mem32[sv_dec + FlacDecoder.blk_pos] = t0:32
			end

			t0 = mem64[sv_dec + FlacDecoder.cur_frame]
			t0 += sv_done
			mem64[sv_dec + FlacDecoder.cur_frame] = t0
			r0 = sv_done

			.ri32_done:
		end
		ret
	end

// read_i16(dec: *FlacDecoder, dst: *i16, max_frames: u32) -> isize
read_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_pcm @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bps: u64, bpos: u64, bcnt: u64, take: u64, chan: u64, nch: u64), align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_done = 0
			sv_pcm = mem64[sv_dec + FlacDecoder.scratch]
			movi @t0, _DEC_PCM_BUF_OFF
			sv_pcm += t0
			t0 = mem32[sv_dec + FlacDecoder.bps]
			mem64[stack + frame.bps] = t0
			t0 = mem32[sv_dec + FlacDecoder.channels]
			mem64[stack + frame.nch] = t0

			while sv_rem >u 0 do
				t0 = mem32[sv_dec + FlacDecoder.blk_pos]
				t1 = mem32[sv_dec + FlacDecoder.blk_frames]
				if t0 >=u t1 then
					a0 = sv_dec
					invoke _decode_next_frame
					if r0 <s 0 then
						if sv_done >u 0 then
							break
						end
						goto .ri16_done
					end
					if r0 == 0 then
						break
					end
					t0 = mem32[sv_dec + FlacDecoder.blk_pos]
					t1 = mem32[sv_dec + FlacDecoder.blk_frames]
				end

				mem64[stack + frame.bpos] = t0
				mem64[stack + frame.bcnt] = t1
				a0 = t1
				a0 -= t0
				if a0 >u sv_rem then
					a0 = sv_rem
				end
				mem64[stack + frame.take] = a0

				while a0 >u 0 do
					t0 = 0
					mem64[stack + frame.chan] = t0
					t1 = mem64[stack + frame.nch]
					while t0 <u t1 do
						a2 = mem64[stack + frame.bcnt]
						a3 = t0
						a3 *= a2
						a2 = mem64[stack + frame.bpos]
						a3 += a2
						a0 = mem64[sv_pcm + a3 * 8]
						a1 = mem64[stack + frame.bps]
						if a1 <u 16 then
							t1 = 16
							t1 -= a1
							a1 = t1
							invoke _shl64
							a0 := r0
						elseif a1 >u 16 then
							a1 -= 16
							invoke _sar64
							a0 := r0
						end
						a2 = 32767
						a3 = -32768
						if a0 >s a2 then
							a0 = a2
						elseif a0 <s a3 then
							a0 = a3
						end
						mem16[sv_dst] = a0
						sv_dst += 2
						t0 = mem64[stack + frame.chan]
						t0 += 1
						mem64[stack + frame.chan] = t0
						t1 = mem64[stack + frame.nch]
					end
					t0 = mem64[stack + frame.bpos]
					t0 += 1
					mem64[stack + frame.bpos] = t0
					sv_done += 1
					sv_rem -= 1
					a0 = mem64[stack + frame.take]
					a0 -= 1
					mem64[stack + frame.take] = a0
				end
				t0 = mem64[stack + frame.bpos]
				mem32[sv_dec + FlacDecoder.blk_pos] = t0:32
			end

			t0 = mem64[sv_dec + FlacDecoder.cur_frame]
			t0 += sv_done
			mem64[sv_dec + FlacDecoder.cur_frame] = t0
			r0 = sv_done

			.ri16_done:
		end
		ret
	end

// read_f32(dec: *FlacDecoder, dst: *f32, max_frames: u32) -> isize
read_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_pcm @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scale_f64: u64), align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_done = 0
			sv_pcm = mem64[sv_dec + FlacDecoder.scratch]
			movi @t0, _DEC_PCM_BUF_OFF
			sv_pcm += t0

			// Exact power-of-2 f64 scale = 2^(-(bps - 1)) = (1024 - bps) << 52
			t0 = mem32[sv_dec + FlacDecoder.bps]
			t1 = 1024
			t1 -= t0
			t1 <<= 52
			mem64[stack + frame.scale_f64] = t1

			while sv_rem >u 0 do
				t0 = mem32[sv_dec + FlacDecoder.blk_pos]
				t1 = mem32[sv_dec + FlacDecoder.blk_frames]
				if t0 >=u t1 then
					a0 = sv_dec
					invoke _decode_next_frame
					if r0 <s 0 then
						if sv_done >u 0 then
							break
						end
						goto .rf32_done
					end
					if r0 == 0 then
						break
					end
					t0 = mem32[sv_dec + FlacDecoder.blk_pos]
					t1 = mem32[sv_dec + FlacDecoder.blk_frames]
				end

				a0 = t1
				a0 -= t0
				if a0 >u sv_rem then
					a0 = sv_rem
				end
				a1 = mem32[sv_dec + FlacDecoder.channels]
				a3 = mem64[stack + frame.scale_f64]
				if_arch aarch64
					fmov d1, @a3
				elseif_arch x86_64
					movq xmm1, @a3
				end

				while a0 >u 0 do
					a2 = 0
					while a2 <u a1 do
						a3 = a2
						a3 *= t1
						a3 += t0
						a3 = mem64[sv_pcm + a3 * 8]
						if_arch aarch64
							scvtf d0, @a3
							fmul d0, d0, d1
							fcvt s0, d0
							fmov @a3:32, s0
						elseif_arch x86_64
							cvtsi2sd xmm0, @a3
							mulsd xmm0, xmm1
							cvtsd2ss xmm0, xmm0
							movd @a3:32, xmm0
						end
						mem32[sv_dst] = a3:32
						sv_dst += 4
						a2 += 1
					end
					t0 += 1
					sv_done += 1
					sv_rem -= 1
					a0 -= 1
				end
				mem32[sv_dec + FlacDecoder.blk_pos] = t0:32
			end

			t0 = mem64[sv_dec + FlacDecoder.cur_frame]
			t0 += sv_done
			mem64[sv_dec + FlacDecoder.cur_frame] = t0
			r0 = sv_done

			.rf32_done:
		end
		ret
	end

// _scan_frame_header(dec: *FlacDecoder, start_off: u64, limit_off: u64, out_hdr: *_FrameHdr) -> i64
// Scans native FLAC [start_off, limit_off) for first valid sync + CRC-8 header.
// Returns file offset (>= 0) on success, or -1 if none found.
_scan_frame_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_cur @ abi.s1, sv_lim @ abi.s2, sv_hdr @ abi.s3, sv_in @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chunk: u64, idx: u64), align 16
			sv_dec = a0
			sv_cur = a1
			sv_lim = a2
			sv_hdr = a3
			sv_in = mem64[sv_dec + FlacDecoder.scratch]
			movi @t0, _DEC_IN_BUF_OFF
			sv_in += t0

			while sv_cur <u sv_lim do
				t0 = sv_lim
				t0 -= sv_cur
				if t0 <u 6 then
					break
				end
				movi @t1, 8192
				if t0 >u t1 then
					t0 = t1
				end
				mem64[stack + frame.chunk] = t0

				a0 = mem64[sv_dec + FlacDecoder.src]
				a1 = sv_cur
				a2 = at.SeekWhence.SET
				invoke astream.source_seek
				if r0 <s 0 then
					break
				end

				a0 = mem64[sv_dec + FlacDecoder.src]
				a1 = sv_in
				a2 = mem64[stack + frame.chunk]
				invoke astream.source_read
				if r0 <=s 0 then
					break
				end
				mem64[stack + frame.chunk] = r0

				t0 = 0
				mem64[stack + frame.idx] = t0
				t1 = mem64[stack + frame.chunk]
				while t0 <u t1 do
					t1 -= t0
					if t1 <u 6 then
						break
					end
					a2 = sv_in
					a2 += t0
					a0 = mem8[a2]
					if a0 == 0xFF then
						a1 = mem8[a2 + 1]
						a1 &= 0xFC
						if a1 == 0xF8 then
							a0 = sv_dec
							a1 = a2
							a2 = t1
							a3 = sv_hdr
							invoke _parse_frame_header
							if r0 == at.Status.OK then
								t0 = mem64[stack + frame.idx]
								r0 = sv_cur
								r0 += t0
								goto .sfh_done
							end
						end
					end
					t0 = mem64[stack + frame.idx]
					t0 += 1
					mem64[stack + frame.idx] = t0
					t1 = mem64[stack + frame.chunk]
				end

				t0 = mem64[stack + frame.chunk]
				if t0 <=u 5 then
					break
				end
				t0 -= 5
				sv_cur += t0
			end

			r0 = -1
			.sfh_done:
		end
		ret
	end

// reset(dec: *FlacDecoder) -> i32
reset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let sv_dec @ abi.s0

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, align 16
			sv_dec = a0
			t0 = mem32[sv_dec + FlacDecoder.is_ogg]
			if t0 ~= 0 then
				a0 = sv_dec
				a0 += FlacDecoder.ogg_st
				a1 = 0
				invoke ogg.source_seek_granule
				if r0 ~= at.Status.OK then
					goto .rst_done
				end
			else
				a0 = mem64[sv_dec + FlacDecoder.src]
				a1 = mem64[sv_dec + FlacDecoder.first_frame_off]
				a2 = at.SeekWhence.SET
				invoke astream.source_seek
				if r0 <s 0 then
					r0 = at.Status.SEEK
					goto .rst_done
				end
				t0 = mem64[sv_dec + FlacDecoder.first_frame_off]
				mem64[sv_dec + FlacDecoder.in_file_off] = t0
			end

			t0 = 0
			mem64[sv_dec + FlacDecoder.cur_frame] = t0
			mem32[sv_dec + FlacDecoder.in_len] = t0:32
			mem32[sv_dec + FlacDecoder.in_pos] = t0:32
			mem32[sv_dec + FlacDecoder.blk_frames] = t0:32
			mem32[sv_dec + FlacDecoder.blk_pos] = t0:32
			mem32[sv_dec + FlacDecoder.eof_reached] = t0:32
			r0 = at.Status.OK

			.rst_done:
		end
		ret
	end

// seek(dec: *FlacDecoder, frame_idx: u64) -> i32
seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_dec @ abi.s0, sv_tgt @ abi.s1, sv_lo @ abi.s2, sv_hi @ abi.s3, sv_best @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacDecoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fhdr: _FrameHdr, cur_samp: u64, mid: u64), align 16
			sv_dec = a0
			sv_tgt = a1

			if sv_tgt == 0 then
				a0 = sv_dec
				invoke reset
				goto .sk_done
			end

			t0 = mem32[sv_dec + FlacDecoder.is_ogg]
			if t0 ~= 0 then
				// Ogg-FLAC seek: reset to stream start and decode forward to sv_tgt
				a0 = sv_dec
				invoke reset
				if r0 ~= at.Status.OK then
					goto .sk_done
				end
				// Skip header packets by seeking to first audio packet?
				// Easier: reset Ogg stream to 0 and skip header packets until audio frame sync 0xFF 0xF8/0xF9
				t0 = 0
				mem64[stack + frame.cur_samp] = t0
				while t0 <=u sv_tgt do
					a0 = sv_dec
					invoke _decode_next_frame
					if r0 <=s 0 then
						r0 = at.Status.SEEK
						goto .sk_done
					end
					t0 = mem64[stack + frame.cur_samp]
					t1 = mem32[sv_dec + FlacDecoder.blk_frames]
					a0 = t0
					a0 += t1
					if sv_tgt <u a0 then
						a1 = sv_tgt
						a1 -= t0
						mem32[sv_dec + FlacDecoder.blk_pos] = a1:32
						mem64[sv_dec + FlacDecoder.cur_frame] = sv_tgt
						r0 = at.Status.OK
						goto .sk_done
					end
					mem64[stack + frame.cur_samp] = a0
					t0 = a0
				end
				r0 = at.Status.SEEK
				goto .sk_done
			end

			// Native FLAC seek
			t0 = mem64[sv_dec + FlacDecoder.src]
			t1 = mem64[t0 + at.ByteSource.seek]
			if t1 == 0 then
				r0 = at.Status.UNSUPPORTED
				goto .sk_done
			end

			sv_lo = mem64[sv_dec + FlacDecoder.first_frame_off]
			sv_hi = mem64[sv_dec + FlacDecoder.file_size]
			sv_best = sv_lo

			// Bracket using SEEKTABLE if available
			a0 = mem32[sv_dec + FlacDecoder.seek_count]
			if a0 >u 0 then
				a1 = mem64[sv_dec + FlacDecoder.scratch]
				movi @t0, _DEC_SEEK_BUF_OFF
				a1 += t0
				a2 = 0
				while a2 <u a0 do
					a3 = a2
					t0 = SeekPoint.SIZE
					a3 *= t0
					a3 += a1
					t0 = mem64[a3 + SeekPoint.sample_num]
					t1 = mem64[a3 + SeekPoint.stream_offset]
					a3 = mem64[sv_dec + FlacDecoder.first_frame_off]
					t1 += a3
					if t0 <=u sv_tgt then
						if t1 >u sv_lo then
							sv_lo = t1
							sv_best = t1
						end
					else
						if sv_hi == 0 then
							sv_hi = t1
						elseif t1 <u sv_hi then
							sv_hi = t1
						end
						break
					end
					a2 += 1
				end
			end

			// Binary search [sv_lo, sv_hi) while range > 4096 bytes
			if sv_hi >u sv_lo then
				while sv_hi >u sv_lo do
					t0 = sv_hi
					t0 -= sv_lo
					movi @t1, 4096
					if t0 <=u t1 then
						break
					end
					t0 >>= 1
					t0 += sv_lo
					mem64[stack + frame.mid] = t0

					a0 = sv_dec
					a1 = t0
					a2 = sv_hi
					addr_stack @a3, frame.fhdr
					invoke _scan_frame_header
					if r0 <s 0 then
						sv_hi = mem64[stack + frame.mid]
					else
						mem64[stack + frame.cur_samp] = r0
						// Compute starting sample number of found frame
						t0 = mem64[stack + frame.fhdr + _FrameHdr.sample_num]
						t1 = mem32[stack + frame.fhdr + _FrameHdr.var_block]
						if t1 == 0 then
							a0 = mem32[sv_dec + FlacDecoder.max_blocksize]
							t0 *= a0
						end
						if t0 <=u sv_tgt then
							sv_best = mem64[stack + frame.cur_samp]
							sv_lo = sv_best
							t1 = mem32[stack + frame.fhdr + _FrameHdr.hdr_bytes]
							sv_lo += t1
						else
							sv_hi = mem64[stack + frame.mid]
						end
					end
				end
			end

			// Seek to sv_best and decode forward to exact sv_tgt
			a0 = mem64[sv_dec + FlacDecoder.src]
			a1 = sv_best
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if r0 <s 0 then
				r0 = at.Status.SEEK
				goto .sk_done
			end

			mem64[sv_dec + FlacDecoder.in_file_off] = sv_best
			t0 = 0
			mem32[sv_dec + FlacDecoder.in_len] = t0:32
			mem32[sv_dec + FlacDecoder.in_pos] = t0:32
			mem32[sv_dec + FlacDecoder.blk_frames] = t0:32
			mem32[sv_dec + FlacDecoder.blk_pos] = t0:32
			mem32[sv_dec + FlacDecoder.eof_reached] = t0:32

			// Inspect header at sv_best to learn exact starting sample number
			a0 = sv_dec
			a1 = sv_best
			a2 = sv_best
			movi @t0, 65536
			a2 += t0
			if sv_hi <u a2 then
				a2 = sv_hi
			end
			addr_stack @a3, frame.fhdr
			invoke _scan_frame_header
			if r0 <s 0 then
				r0 = at.Status.SEEK
				goto .sk_done
			end
			sv_best = r0

			a0 = mem64[sv_dec + FlacDecoder.src]
			a1 = sv_best
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if r0 <s 0 then
				r0 = at.Status.SEEK
				goto .sk_done
			end
			mem64[sv_dec + FlacDecoder.in_file_off] = sv_best

			t0 = mem64[stack + frame.fhdr + _FrameHdr.sample_num]
			t1 = mem32[stack + frame.fhdr + _FrameHdr.var_block]
			if t1 == 0 then
				a0 = mem32[sv_dec + FlacDecoder.max_blocksize]
				t0 *= a0
			end
			mem64[stack + frame.cur_samp] = t0

			// Decode frames until cur_samp <= sv_tgt < cur_samp + blk_frames
			while t0 <=u sv_tgt do
				a0 = sv_dec
				invoke _decode_next_frame
				if r0 <=s 0 then
					r0 = at.Status.SEEK
					goto .sk_done
				end
				t0 = mem64[stack + frame.cur_samp]
				t1 = mem32[sv_dec + FlacDecoder.blk_frames]
				a0 = t0
				a0 += t1
				if sv_tgt <u a0 then
					a1 = sv_tgt
					a1 -= t0
					mem32[sv_dec + FlacDecoder.blk_pos] = a1:32
					mem64[sv_dec + FlacDecoder.cur_frame] = sv_tgt
					r0 = at.Status.OK
					goto .sk_done
				end
				mem64[stack + frame.cur_samp] = a0
				t0 = a0
			end

			r0 = at.Status.SEEK
			.sk_done:
		end
		ret
	end

// fill_decoder_ops(out_ops: *at.DecoderOps)
fill_decoder_ops:
	do
		let ops @ abi.arg0, tmp @ abi.t0
		if ops == 0 then
			ret
		end
		tmp = at.CodecId.FLAC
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
// RFC 9639 Native FLAC Encoder Internals
// ============================================================================

// _enc_write_streaminfo(enc: *const FlacEncoder, dst34: *u8)
_enc_write_streaminfo:
	do
		let enc @ abi.arg0, dst @ abi.arg1
		let pk0 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		// Zero 34 bytes first
		t0 = 0
		mem64[dst + 0] = t0
		mem64[dst + 8] = t0
		mem64[dst + 16] = t0
		mem64[dst + 24] = t0
		mem16[dst + 32] = t0

		// min_blocksize (u16 BE)
		t0 = mem32[enc + FlacEncoder.min_blocksize]
		t1 = t0
		t1 >>= 8
		mem8[dst + 0] = t1
		mem8[dst + 1] = t0

		// max_blocksize (u16 BE)
		t0 = mem32[enc + FlacEncoder.max_blocksize]
		t1 = t0
		t1 >>= 8
		mem8[dst + 2] = t1
		mem8[dst + 3] = t0

		// min_framesize (u24 BE)
		t0 = mem32[enc + FlacEncoder.min_framesize]
		t1 = t0
		t1 >>= 16
		mem8[dst + 4] = t1
		t1 = t0
		t1 >>= 8
		mem8[dst + 5] = t1
		mem8[dst + 6] = t0

		// max_framesize (u24 BE)
		t0 = mem32[enc + FlacEncoder.max_framesize]
		t1 = t0
		t1 >>= 16
		mem8[dst + 7] = t1
		t1 = t0
		t1 >>= 8
		mem8[dst + 8] = t1
		mem8[dst + 9] = t0

		// Pack 64-bit BE: 20b sr | 3b (ch-1) | 5b (bps-1) | 36b total_samples
		pk0 = mem32[enc + FlacEncoder.sample_rate]
		pk0 <<= 44
		t0 = mem32[enc + FlacEncoder.channels]
		t0 -= 1
		t0 &= 7
		t0 <<= 41
		pk0 |= t0
		t0 = mem32[enc + FlacEncoder.bps]
		t0 -= 1
		t0 &= 31
		t0 <<= 36
		pk0 |= t0
		t0 = mem64[enc + FlacEncoder.total_samples]
		t0 <<= 28
		t0 >>= 28
		pk0 |= t0

		t1 = 17
		while t1 >=u 10 do
			mem8[dst + t1] = pk0
			pk0 >>= 8
			t1 -= 1
		end
		ret
	end

// _enc_rice_eval(res_buf: *const i64, n: u32, order: u32, po: u32) -> (bits: u64, method: u32)
// Evaluates exact bit cost of Rice/Rice2 residual coding for partition order po.
_enc_rice_eval:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv_res @ abi.s0, sv_nparts @ abi.s1, sv_part @ abi.s2, sv_bits @ abi.s3, sv_idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n_val: u64, po_val: u64, part_sz: u64, order: u64, method: u64, cnt: u64, sum_u: u64, max_u: u64, param: u64), align 16
			sv_res = a0
			mem64[stack + frame.n_val] = a1
			mem64[stack + frame.order] = a2
			mem64[stack + frame.po_val] = a3
			t0 = 0
			mem64[stack + frame.method] = t0

			// nparts = 1 << po; part_sz = n >> po
			a0 = 1
			a1 = a3
			invoke _shl64
			sv_nparts = r0

			a0 = mem64[stack + frame.n_val]
			a1 = mem64[stack + frame.po_val]
			invoke _shr64
			mem64[stack + frame.part_sz] = r0

			// Header bits: 2 (coding method) + 4 (partition order) = 6
			sv_bits = 6
			sv_idx = 0
			sv_part = 0

			while sv_part <u sv_nparts do
				a0 = mem64[stack + frame.part_sz]
				if sv_part == 0 then
					t0 = mem64[stack + frame.order]
					a0 -= t0
				end
				mem64[stack + frame.cnt] = a0

				// Compute sum of zigzag u and max zigzag u over partition
				t0 = 0
				t1 = 0
				a1 = 0
				while a1 <u a0 do
					a2 = sv_idx
					a2 += a1
					a3 = mem64[sv_res + a2 * 8]
					if a3 >=s 0 then
						a3 <<= 1
					else
						a2 = 0
						a2 -= a3
						a2 <<= 1
						a2 -= 1
						a3 = a2
					end
					t0 += a3
					if a3 >u t1 then
						t1 = a3
					end
					a1 += 1
				end
				mem64[stack + frame.sum_u] = t0
				mem64[stack + frame.max_u] = t1

				// Choose optimal Rice parameter p from mean_u = sum_u / (2 * cnt)
				a0 = mem64[stack + frame.cnt]
				if a0 == 0 then
					r0 = 0
				else
					// Approximate floor(log2(sum_u / (2*cnt))) using ilog2(sum_u) - ilog2(cnt) - 1
					a0 = t0
					invoke _ilog2_u64
					mem64[stack + frame.param] = r0
					a0 = mem64[stack + frame.cnt]
					invoke _ilog2_u64
					t0 = mem64[stack + frame.param]
					if t0 >u r0 then
						t0 -= r0
						if t0 >u 0 then
							t0 -= 1
						end
					else
						t0 = 0
					end
					r0 = t0
				end

				// Ensure max_u >> p <= 512 so unary codes never explode
				mem64[stack + frame.param] = r0
				while r0 <u 30 do
					a1 = r0
					a0 = mem64[stack + frame.max_u]
					invoke _shr64
					if r0 <=u 512 then
						break
					end
					r0 = mem64[stack + frame.param]
					r0 += 1
					mem64[stack + frame.param] = r0
				end

				t0 = mem64[stack + frame.param]
				if t0 >u 30 then
					t0 = 30
					mem64[stack + frame.param] = t0
				end
				if t0 >u 14 then
					t1 = 1
					mem64[stack + frame.method] = t1
				end

				// Exact bit cost for this partition: sum_{i} ((u >> p) + 1 + p)
				a0 = mem64[stack + frame.cnt]
				a1 = 0
				while a1 <u a0 do
					a2 = sv_idx
					a2 += a1
					a3 = mem64[sv_res + a2 * 8]
					if a3 >=s 0 then
						a3 <<= 1
					else
						r0 = 0
						r0 -= a3
						r0 <<= 1
						r0 -= 1
						a3 = r0
					end
					mem64[stack + frame.sum_u] = a1
					a0 = a3
					a1 = mem64[stack + frame.param]
					invoke _shr64
					sv_bits += r0
					sv_bits += 1
					t0 = mem64[stack + frame.param]
					sv_bits += t0
					a1 = mem64[stack + frame.sum_u]
					a1 += 1
					a0 = mem64[stack + frame.cnt]
				end

				a0 = mem64[stack + frame.cnt]
				sv_idx += a0
				sv_part += 1
			end

			// Add per-partition parameter header bits (4 bits for RICE, 5 bits for RICE2)
			r1 = mem64[stack + frame.method]
			if r1 == 0 then
				t0 = sv_nparts
				t0 <<= 2
			else
				t0 = sv_nparts
				t0 <<= 2
				t0 += sv_nparts
			end
			sv_bits += t0
			r0 = sv_bits
		end
		ret
	end

// _enc_rice_write(bw: *_BitW, plan: *const _SubEncPlan)
_enc_rice_write:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_bw @ abi.s0, sv_plan @ abi.s1, sv_nparts @ abi.s2, sv_part @ abi.s3, sv_idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(part_sz: u64, pbits: u64, cnt: u64, max_u: u64, param: u64, loop_i: u64, u_val: u64), align 16
			sv_bw = a0
			sv_plan = a1

			// Write 2-bit coding method & 4-bit partition order
			t0 = mem32[sv_plan + _SubEncPlan.best_method]
			if t0 == 0 then
				t1 = 4
			else
				t1 = 5
			end
			mem64[stack + frame.pbits] = t1

			a0 = sv_bw
			a1 = t0
			a2 = 2
			invoke _bw_write_bits

			a0 = sv_bw
			a1 = mem32[sv_plan + _SubEncPlan.best_po]
			a2 = 4
			invoke _bw_write_bits

			// nparts = 1 << po; part_sz = n >> po
			a0 = 1
			a1 = mem32[sv_plan + _SubEncPlan.best_po]
			invoke _shl64
			sv_nparts = r0

			a0 = mem32[sv_plan + _SubEncPlan.n]
			a1 = mem32[sv_plan + _SubEncPlan.best_po]
			invoke _shr64
			mem64[stack + frame.part_sz] = r0

			sv_idx = 0
			sv_part = 0
			while sv_part <u sv_nparts do
				a0 = mem64[stack + frame.part_sz]
				if sv_part == 0 then
					t0 = mem32[sv_plan + _SubEncPlan.best_order]
					a0 -= t0
				end
				mem64[stack + frame.cnt] = a0

				// Recompute optimal parameter for this partition (exact same rule as _enc_rice_eval)
				t0 = 0
				t1 = 0
				a1 = 0
				a2 = mem64[sv_plan + _SubEncPlan.res_best]
				while a1 <u a0 do
					a3 = sv_idx
					a3 += a1
					a3 = mem64[a2 + a3 * 8]
					if a3 >=s 0 then
						a3 <<= 1
					else
						mem64[stack + frame.u_val] = t0
						t0 = 0
						t0 -= a3
						t0 <<= 1
						t0 -= 1
						a3 = t0
						t0 = mem64[stack + frame.u_val]
					end
					t0 += a3
					if a3 >u t1 then
						t1 = a3
					end
					a1 += 1
				end
				mem64[stack + frame.max_u] = t1

				a0 = mem64[stack + frame.cnt]
				if a0 == 0 then
					r0 = 0
				else
					a0 = t0
					invoke _ilog2_u64
					mem64[stack + frame.param] = r0
					a0 = mem64[stack + frame.cnt]
					invoke _ilog2_u64
					t0 = mem64[stack + frame.param]
					if t0 >u r0 then
						t0 -= r0
						if t0 >u 0 then
							t0 -= 1
						end
					else
						t0 = 0
					end
					r0 = t0
				end

				mem64[stack + frame.param] = r0
				while r0 <u 30 do
					a1 = r0
					a0 = mem64[stack + frame.max_u]
					invoke _shr64
					if r0 <=u 512 then
						break
					end
					r0 = mem64[stack + frame.param]
					r0 += 1
					mem64[stack + frame.param] = r0
				end

				t0 = mem64[stack + frame.param]
				t1 = mem64[stack + frame.pbits]
				if t1 == 4 then
					if t0 >u 14 then
						t0 = 14
					end
				else
					if t0 >u 30 then
						t0 = 30
					end
				end
				mem64[stack + frame.param] = t0

				// Write Rice parameter
				a0 = sv_bw
				a1 = t0
				a2 = mem64[stack + frame.pbits]
				invoke _bw_write_bits

				// Emit partition residuals
				t0 = 0
				mem64[stack + frame.loop_i] = t0
				t1 = mem64[stack + frame.cnt]
				while t0 <u t1 do
					a2 = mem64[sv_plan + _SubEncPlan.res_best]
					a3 = sv_idx
					a3 += t0
					r0 = mem64[a2 + a3 * 8]
					if r0 >=s 0 then
						r0 <<= 1
					else
						a3 = 0
						a3 -= r0
						a3 <<= 1
						a3 -= 1
						r0 = a3
					end
					mem64[stack + frame.u_val] = r0

					// q = u >> param
					a0 := r0
					a1 = mem64[stack + frame.param]
					invoke _shr64
					a1 = r0
					a0 = sv_bw
					invoke _bw_write_unary

					// Low param bits of u
					t1 = mem64[stack + frame.param]
					if t1 >u 0 then
						a0 = sv_bw
						a1 = mem64[stack + frame.u_val]
						a2 = t1
						invoke _bw_write_bits
					end

					t0 = mem64[stack + frame.loop_i]
					t0 += 1
					mem64[stack + frame.loop_i] = t0
					t1 = mem64[stack + frame.cnt]
				end

				a0 = mem64[stack + frame.cnt]
				sv_idx += a0
				sv_part += 1
			end
		end
		ret
	end

// _enc_lpc8_fit(samples: *const i64, n: u32, out_plan: *_SubEncPlan) -> i32 (1 = ok, 0 = degenerate)
// Autocorrelation + Levinson-Durbin order-8 LPC predictor using volatile scalar f64 (d0..d5 / xmm0..xmm5) only.
_enc_lpc8_fit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_s @ abi.s0, sv_n @ abi.s1, sv_plan @ abi.s2, sv_m @ abi.s3, sv_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ac: u64[9], lp: u64[9], tmp: u64[9], err_f64: u64, scale_f64: u64), align 16
			sv_s = a0
			sv_n:32 = a1:32
			sv_plan = a2

			if sv_n <=u 8 then
				r0 = 0
				goto .lpc_done
			end

			// Compute autocorrelation ac[0..8] in f64
			sv_m = 0
			while sv_m <=u 8 do
				if_arch aarch64
					fmov d0, xzr
				elseif_arch x86_64
					xorpd xmm0, xmm0
				end
				sv_j = sv_m
				while sv_j <u sv_n do
					t0 = mem64[sv_s + sv_j * 8]
					a0 = sv_j
					a0 -= sv_m
					t1 = mem64[sv_s + a0 * 8]
					if_arch aarch64
						scvtf d1, @t0
						scvtf d2, @t1
						fmul d1, d1, d2
						fadd d0, d0, d1
					elseif_arch x86_64
						cvtsi2sd xmm1, @t0
						cvtsi2sd xmm2, @t1
						mulsd xmm1, xmm2
						addsd xmm0, xmm1
					end
					sv_j += 1
				end
				if_arch aarch64
					fmov @t0, d0
				elseif_arch x86_64
					movq @t0, xmm0
				end
				addr_stack @a0, frame.ac
				mem64[a0 + sv_m * 8] = t0
				sv_m += 1
			end

			// Check ac[0] > 0.0 (positive non-zero IEEE-754 f64 -> bit pattern > 0 and sign bit 0)
			t0 = mem64[stack + frame.ac]
			if t0 == 0 then
				r0 = 0
				goto .lpc_done
			end

			// Zero lp[0..8]
			sv_m = 0
			t1 = 0
			while sv_m <=u 8 do
				addr_stack @a0, frame.lp
				mem64[a0 + sv_m * 8] = t1
				sv_m += 1
			end

			// err = ac[0]
			mem64[stack + frame.err_f64] = t0

			// Levinson-Durbin recursion for m = 1..8
			sv_m = 1
			while sv_m <=u 8 do
				// acc = ac[m] - sum_{j=1..m-1} lp[j] * ac[m - j]
				addr_stack @a0, frame.ac
				t0 = mem64[a0 + sv_m * 8]
				if_arch aarch64
					fmov d0, @t0
				elseif_arch x86_64
					movq xmm0, @t0
				end

				sv_j = 1
				while sv_j <u sv_m do
					addr_stack @a1, frame.lp
					t0 = mem64[a1 + sv_j * 8]
					a2 = sv_m
					a2 -= sv_j
					addr_stack @a1, frame.ac
					t1 = mem64[a1 + a2 * 8]
					if_arch aarch64
						fmov d1, @t0
						fmov d2, @t1
						fmul d1, d1, d2
						fsub d0, d0, d1
					elseif_arch x86_64
						movq xmm1, @t0
						movq xmm2, @t1
						mulsd xmm1, xmm2
						subsd xmm0, xmm1
					end
					sv_j += 1
				end

				// Check err > 1e-6 (0x3EB0C6F7A0B5ED8D)
				t0 = mem64[stack + frame.err_f64]
				movi @t1, 0x3EB0C6F7A0B5ED8D
				if t0 <=s t1 then
					break
				end

				// k = acc / err (in d1 / xmm1)
				if_arch aarch64
					fmov d2, @t0
					fdiv d1, d0, d2
					fmov @t0, d1
				elseif_arch x86_64
					movq xmm2, @t0
					movsd xmm1, xmm0
					divsd xmm1, xmm2
					movq @t0, xmm1
				end

				// Guard stability: if |k| >= 0.999 (0x3FEFF7CED916872B) stop
				t1 = t0
				t1 <<= 1
				t1 >>= 1
				movi @a0, 0x3FEFF7CED916872B
				if t1 >=u a0 then
					break
				end

				// tmp[m] = k
				addr_stack @a0, frame.tmp
				mem64[a0 + sv_m * 8] = t0

				// tmp[j] = lp[j] - k * lp[m - j] for j = 1..m-1
				sv_j = 1
				while sv_j <u sv_m do
					addr_stack @a1, frame.lp
					t1 = mem64[a1 + sv_j * 8]
					a2 = sv_m
					a2 -= sv_j
					a3 = mem64[a1 + a2 * 8]
					if_arch aarch64
						fmov d1, @t0
						fmov d2, @t1
						fmov d3, @a3
						fmul d1, d1, d3
						fsub d2, d2, d1
						fmov @t1, d2
					elseif_arch x86_64
						movq xmm1, @t0
						movq xmm2, @t1
						movq xmm3, @a3
						mulsd xmm1, xmm3
						subsd xmm2, xmm1
						movq @t1, xmm2
					end
					addr_stack @a1, frame.tmp
					mem64[a1 + sv_j * 8] = t1
					sv_j += 1
				end

				// Copy tmp[1..m] -> lp[1..m]
				sv_j = 1
				while sv_j <=u sv_m do
					addr_stack @a1, frame.tmp
					t1 = mem64[a1 + sv_j * 8]
					addr_stack @a2, frame.lp
					mem64[a2 + sv_j * 8] = t1
					sv_j += 1
				end

				// err *= (1.0 - k * k)
				t1 = mem64[stack + frame.err_f64]
				movi @a0, 0x3FF0000000000000
				if_arch aarch64
					fmov d1, @t0
					fmul d1, d1, d1
					fmov d2, @a0
					fsub d2, d2, d1
					fmov d3, @t1
					fmul d3, d3, d2
					fmov @t1, d3
				elseif_arch x86_64
					movq xmm1, @t0
					mulsd xmm1, xmm1
					movq xmm2, @a0
					subsd xmm2, xmm1
					movq xmm3, @t1
					mulsd xmm3, xmm2
					movq @t1, xmm3
				end
				mem64[stack + frame.err_f64] = t1
				sv_m += 1
			end

			// Find max |lp[1..8]| (in f64 bits with sign cleared)
			t0 = 0
			sv_j = 1
			while sv_j <=u 8 do
				addr_stack @a0, frame.lp
				t1 = mem64[a0 + sv_j * 8]
				t1 <<= 1
				t1 >>= 1
				if t1 >u t0 then
					t0 = t1
				end
				sv_j += 1
			end
			if t0 == 0 then
				r0 = 0
				goto .lpc_done
			end

			// Compute qlp_sh in 0..15 so max_abs * (1 << qlp_sh) <= 2047.0
			// max_abs f64 exponent = (t0 >> 52) - 1023; we want exp + qlp_sh <= 10 (since 2^10 = 1024 <= 2047)
			t1 = t0
			t1 >>= 52
			// Ideal sh = 10 - (t1 - 1023) = 1033 - t1
			if t1 >=u 1033 then
				sv_m = 0
			else
				sv_m = 1033
				sv_m -= t1
				if sv_m >u 15 then
					sv_m = 15
				end
			end
			mem32[sv_plan + _SubEncPlan.best_qlp_sh] = sv_m:32

			// scale_f64 = 2^sv_m = (1023 + sv_m) << 52
			t0 = 1023
			t0 += sv_m
			t0 <<= 52
			mem64[stack + frame.scale_f64] = t0

			// Quantize lp[1..8] into sv_plan.coeffs[0..7], clamped to [-2048, 2047]
			sv_j = 0
			while sv_j <u 8 do
				a0 = sv_j
				a0 += 1
				addr_stack @a1, frame.lp
				t0 = mem64[a1 + a0 * 8]
				t1 = mem64[stack + frame.scale_f64]
				if_arch aarch64
					fmov d0, @t0
					fmov d1, @t1
					fmul d0, d0, d1
					fcvtns @t0, d0
				elseif_arch x86_64
					movq xmm0, @t0
					movq xmm1, @t1
					mulsd xmm0, xmm1
					cvtsd2si @t0, xmm0
				end
				a2 = 2047
				a3 = -2048
				if t0 >s a2 then
					t0 = a2
				elseif t0 <s a3 then
					t0 = a3
				end
				a1 = sv_plan
				a1 += _SubEncPlan.coeffs
				mem64[a1 + sv_j * 8] = t0
				sv_j += 1
			end

			r0 = 1
			.lpc_done:
		end
		ret
	end

// _enc_subframe_eval(plan: *_SubEncPlan)
// Evaluates CONSTANT, VERBATIM, FIXED (0..4), and (if quality >= 1) LPC8; fills best_* & res_best.
_enc_subframe_eval:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv_plan @ abi.s0, sv_s @ abi.s1, sv_n @ abi.s2, sv_ord @ abi.s3, sv_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(po: u64, res_tmp: u64, res_best: u64, sub_bps: u64, qlp_sh: u64), align 16
			sv_plan = a0
			sv_s = mem64[sv_plan + _SubEncPlan.samples]
			sv_n = mem32[sv_plan + _SubEncPlan.n]
			t0 = mem64[sv_plan + _SubEncPlan.res_tmp]
			mem64[stack + frame.res_tmp] = t0
			t0 = mem64[sv_plan + _SubEncPlan.res_best]
			mem64[stack + frame.res_best] = t0
			t0 = mem32[sv_plan + _SubEncPlan.sub_bps]
			mem64[stack + frame.sub_bps] = t0

			// 1. Check CONSTANT (all samples identical)
			t0 = mem64[sv_s]
			sv_i = 1
			while sv_i <u sv_n do
				t1 = mem64[sv_s + sv_i * 8]
				if t1 ~= t0 then
					break
				end
				sv_i += 1
			end
			if sv_i == sv_n then
				t0 = 0
				mem32[sv_plan + _SubEncPlan.best_type] = t0:32
				mem32[sv_plan + _SubEncPlan.best_order] = t0:32
				t0 = mem64[stack + frame.sub_bps]
				t0 += 8
				mem64[sv_plan + _SubEncPlan.best_bits] = t0
				goto .sfe_done
			end

			// 2. Initialize baseline with VERBATIM: 8 + n * sub_bps
			t0 = 1
			mem32[sv_plan + _SubEncPlan.best_type] = t0:32
			t0 = 0
			mem32[sv_plan + _SubEncPlan.best_order] = t0:32
			t0 = sv_n
			t1 = mem64[stack + frame.sub_bps]
			t0 *= t1
			t0 += 8
			mem64[sv_plan + _SubEncPlan.best_bits] = t0

			// 3. Evaluate FIXED orders 0..4
			sv_ord = 0
			while sv_ord <=u 4 do
				if sv_ord >u sv_n then
					break
				end

				// Compute exact i64 residuals into res_tmp[0 .. sv_n - sv_ord - 1]
				a0 = mem64[stack + frame.res_tmp]
				sv_i = sv_ord
				while sv_i <u sv_n do
					t0 = mem64[sv_s + sv_i * 8]
					match sv_ord
						when 1 then
							a1 = sv_i
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							t0 -= t1
						when 2 then
							a1 = sv_i
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							t1 <<= 1
							t0 -= t1
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							t0 += t1
						when 3 then
							a1 = sv_i
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							a2 = t1
							a2 <<= 1
							a2 += t1
							t0 -= a2
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							a2 = t1
							a2 <<= 1
							a2 += t1
							t0 += a2
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							t0 -= t1
						when 4 then
							a1 = sv_i
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							t1 <<= 2
							t0 -= t1
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							a2 = t1
							a2 <<= 2
							t1 <<= 1
							a2 += t1
							t0 += a2
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							t1 <<= 2
							t0 -= t1
							a1 -= 1
							t1 = mem64[sv_s + a1 * 8]
							t0 += t1
					end
					a1 = sv_i
					a1 -= sv_ord
					mem64[a0 + a1 * 8] = t0
					sv_i += 1
				end

				// Try partition orders po = 0..4
				t0 = 0
				mem64[stack + frame.po] = t0
				while t0 <=u 4 do
					a0 = 1
					a1 = t0
					invoke _shl64
					// Verify sv_n % (1 << po) == 0 and (sv_n >> po) >= sv_ord
					a1 = r0
					a1 -= 1
					a2 = sv_n
					a2 &= a1
					if a2 == 0 then
						a0 = sv_n
						a1 = mem64[stack + frame.po]
						invoke _shr64
						if r0 >=u sv_ord then
							a0 = mem64[stack + frame.res_tmp]
							a1 = sv_n
							a2 = sv_ord
							a3 = mem64[stack + frame.po]
							invoke _enc_rice_eval
							// Total bits = 8 + sv_ord * sub_bps + r0
							t1 = sv_ord
							t0 = mem64[stack + frame.sub_bps]
							t1 *= t0
							t1 += 8
							r0 += t1
							t0 = mem64[sv_plan + _SubEncPlan.best_bits]
							if r0 <u t0 then
								mem64[sv_plan + _SubEncPlan.best_bits] = r0
								t1 = sv_ord
								t1 += 8
								mem32[sv_plan + _SubEncPlan.best_type] = t1:32
								mem32[sv_plan + _SubEncPlan.best_order] = sv_ord:32
								t1 = mem64[stack + frame.po]
								mem32[sv_plan + _SubEncPlan.best_po] = t1:32
								mem32[sv_plan + _SubEncPlan.best_method] = r1:32
								// Copy residuals to res_best
								a0 = mem64[stack + frame.res_best]
								a1 = mem64[stack + frame.res_tmp]
								a2 = sv_n
								a2 -= sv_ord
								a2 <<= 3
								invoke _copy_bytes
							end
						end
					end
					t0 = mem64[stack + frame.po]
					t0 += 1
					mem64[stack + frame.po] = t0
				end

				sv_ord += 1
			end

			// 4. If quality >= 1 and sv_n > 8, evaluate LPC order 8
			t0 = mem32[sv_plan + _SubEncPlan.quality]
			if t0 >=u 1 then
				if sv_n >u 8 then
					a0 = sv_s
					a1 = sv_n
					a2 = sv_plan
					invoke _enc_lpc8_fit
					if r0 ~= 0 then
						t0 = mem32[sv_plan + _SubEncPlan.best_qlp_sh]
						mem64[stack + frame.qlp_sh] = t0

						// Compute exact i64 LPC8 residuals into res_tmp[0 .. sv_n - 9]
						sv_i = 8
						while sv_i <u sv_n do
							a0 = 0
							a1 = 0
							a2 = sv_plan
							a2 += _SubEncPlan.coeffs
							while a1 <u 8 do
								t0 = mem64[a2 + a1 * 8]
								t1 = sv_i
								t1 -= 1
								t1 -= a1
								t1 = mem64[sv_s + t1 * 8]
								t0 *= t1
								a0 += t0
								a1 += 1
							end
							a1 = mem64[stack + frame.qlp_sh]
							invoke _sar64
							t0 = mem64[sv_s + sv_i * 8]
							t0 -= r0
							a0 = mem64[stack + frame.res_tmp]
							a1 = sv_i
							a1 -= 8
							mem64[a0 + a1 * 8] = t0
							sv_i += 1
						end

						// Evaluate Rice partition orders po = 0..4 for LPC8
						t0 = 0
						mem64[stack + frame.po] = t0
						while t0 <=u 4 do
							a0 = 1
							a1 = t0
							invoke _shl64
							a1 = r0
							a1 -= 1
							a2 = sv_n
							a2 &= a1
							if a2 == 0 then
								a0 = sv_n
								a1 = mem64[stack + frame.po]
								invoke _shr64
								if r0 >=u 8 then
									a0 = mem64[stack + frame.res_tmp]
									a1 = sv_n
									a2 = 8
									a3 = mem64[stack + frame.po]
									invoke _enc_rice_eval
									// Header bits: 8 + 8*sub_bps + 4 (prec) + 5 (shift) + 8*12 (coeffs) = 113 + 8*sub_bps
									t1 = mem64[stack + frame.sub_bps]
									t1 <<= 3
									t1 += 113
									r0 += t1
									t0 = mem64[sv_plan + _SubEncPlan.best_bits]
									if r0 <u t0 then
										mem64[sv_plan + _SubEncPlan.best_bits] = r0
										t1 = 39                 // 31 + 8 = LPC order 8
										mem32[sv_plan + _SubEncPlan.best_type] = t1:32
										t1 = 8
										mem32[sv_plan + _SubEncPlan.best_order] = t1:32
										t1 = mem64[stack + frame.po]
										mem32[sv_plan + _SubEncPlan.best_po] = t1:32
										mem32[sv_plan + _SubEncPlan.best_method] = r1:32
										a0 = mem64[stack + frame.res_best]
										a1 = mem64[stack + frame.res_tmp]
										a2 = sv_n
										a2 -= 8
										a2 <<= 3
										invoke _copy_bytes
									end
								end
							end
							t0 = mem64[stack + frame.po]
							t0 += 1
							mem64[stack + frame.po] = t0
						end
					end
				end
			end

			.sfe_done:
		end
		ret
	end

// _enc_subframe_write(bw: *_BitW, plan: *const _SubEncPlan)
_enc_subframe_write:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let sv_bw @ abi.s0, sv_plan @ abi.s1, sv_s @ abi.s2, sv_i @ abi.s3, sv_lim @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_bw = a0
			sv_plan = a1
			sv_s = mem64[sv_plan + _SubEncPlan.samples]

			// Write 8-bit subframe header: (0 << 7) | (best_type << 1) | 0
			t0 = mem32[sv_plan + _SubEncPlan.best_type]
			a0 = sv_bw
			a1 = t0
			a1 <<= 1
			a2 = 8
			invoke _bw_write_bits

			t0 = mem32[sv_plan + _SubEncPlan.best_type]
			if t0 == 0 then
				// CONSTANT
				a0 = sv_bw
				a1 = mem64[sv_s]
				a2 = mem32[sv_plan + _SubEncPlan.sub_bps]
				invoke _bw_write_bits
			elseif t0 == 1 then
				// VERBATIM
				sv_i = 0
				sv_lim = mem32[sv_plan + _SubEncPlan.n]
				while sv_i <u sv_lim do
					a0 = sv_bw
					a1 = mem64[sv_s + sv_i * 8]
					a2 = mem32[sv_plan + _SubEncPlan.sub_bps]
					invoke _bw_write_bits
					sv_i += 1
				end
			elseif t0 <=u 12 then
				// FIXED (order 0..4)
				sv_i = 0
				sv_lim = mem32[sv_plan + _SubEncPlan.best_order]
				while sv_i <u sv_lim do
					a0 = sv_bw
					a1 = mem64[sv_s + sv_i * 8]
					a2 = mem32[sv_plan + _SubEncPlan.sub_bps]
					invoke _bw_write_bits
					sv_i += 1
				end
				a0 = sv_bw
				a1 = sv_plan
				invoke _enc_rice_write
			else
				// LPC (order 8, qlp_prec = 12)
				sv_i = 0
				sv_lim = mem32[sv_plan + _SubEncPlan.best_order]
				while sv_i <u sv_lim do
					a0 = sv_bw
					a1 = mem64[sv_s + sv_i * 8]
					a2 = mem32[sv_plan + _SubEncPlan.sub_bps]
					invoke _bw_write_bits
					sv_i += 1
				end

				// 4-bit qlp_prec - 1 = 11 (12 bits)
				a0 = sv_bw
				a1 = 11
				a2 = 4
				invoke _bw_write_bits

				// 5-bit qlp_shift
				a0 = sv_bw
				a1 = mem32[sv_plan + _SubEncPlan.best_qlp_sh]
				a2 = 5
				invoke _bw_write_bits

				// Write order 12-bit signed coefficients
				sv_i = 0
				while sv_i <u sv_lim do
					a1 = sv_plan
					a1 += _SubEncPlan.coeffs
					a1 = mem64[a1 + sv_i * 8]
					a0 = sv_bw
					a2 = 12
					invoke _bw_write_bits
					sv_i += 1
				end

				a0 = sv_bw
				a1 = sv_plan
				invoke _enc_rice_write
			end
		end
		ret
	end

// _enc_flush_block(enc: *FlacEncoder) -> i32 (Status)
_enc_flush_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_enc @ abi.s0, sv_n @ abi.s1, sv_out @ abi.s2, sv_ch @ abi.s3, sv_pos @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bw: _BitW, plan: _SubEncPlan, ch_asgn: u64, use_ms: u64, lr_bits: u64, ms_bits: u64, bs_code: u64, sr_code: u64), align 16
			sv_enc = a0
			sv_n = mem32[sv_enc + FlacEncoder.block_fill]
			if sv_n == 0 then
				r0 = at.Status.OK
				goto .efb_done
			end

			sv_out = mem64[sv_enc + FlacEncoder.scratch]
			movi @t0, _ENC_OUT_BUF_OFF
			sv_out += t0
			sv_ch = mem32[sv_enc + FlacEncoder.channels]

			t0 = 0
			mem64[stack + frame.use_ms] = t0
			t0 = sv_ch
			t0 -= 1
			mem64[stack + frame.ch_asgn] = t0

			// If stereo (channels == 2), compare Independent LR vs Mid-Side bit cost
			if sv_ch == 2 then
				a0 = mem64[sv_enc + FlacEncoder.scratch]
				a1 = a0
				movi @t0, _ENC_CH_STRIDE
				a1 += t0                    // ch1 = R
				a2 = a0
				movi @t0, _ENC_MID_BUF_OFF
				a2 += t0                    // M
				a3 = a0
				movi @t0, _ENC_SIDE_BUF_OFF
				a3 += t0                    // S
				sv_pos = 0
				while sv_pos <u sv_n do
					t0 = mem64[a0 + sv_pos * 8]
					t1 = mem64[a1 + sv_pos * 8]
					t0 += t1
					t0 >>>= 1
					mem64[a2 + sv_pos * 8] = t0
					t0 = mem64[a0 + sv_pos * 8]
					t0 -= t1
					mem64[a3 + sv_pos * 8] = t0
					sv_pos += 1
				end

				// Eval L
				t0 = mem64[sv_enc + FlacEncoder.scratch]
				mem64[stack + frame.plan + _SubEncPlan.samples] = t0
				t1 = t0
				movi @a0, _ENC_RES_TMP_OFF
				t1 += a0
				mem64[stack + frame.plan + _SubEncPlan.res_tmp] = t1
				t1 = t0
				movi @a0, _ENC_RES_BEST_OFF
				t1 += a0
				mem64[stack + frame.plan + _SubEncPlan.res_best] = t1
				mem32[stack + frame.plan + _SubEncPlan.n] = sv_n:32
				t1 = mem32[sv_enc + FlacEncoder.bps]
				mem32[stack + frame.plan + _SubEncPlan.sub_bps] = t1:32
				t1 = mem32[sv_enc + FlacEncoder.quality]
				mem32[stack + frame.plan + _SubEncPlan.quality] = t1:32
				addr_stack @a0, frame.plan
				invoke _enc_subframe_eval
				t0 = mem64[stack + frame.plan + _SubEncPlan.best_bits]
				mem64[stack + frame.lr_bits] = t0

				// Eval R
				t0 = mem64[sv_enc + FlacEncoder.scratch]
				movi @a0, _ENC_CH_STRIDE
				t0 += a0
				mem64[stack + frame.plan + _SubEncPlan.samples] = t0
				addr_stack @a0, frame.plan
				invoke _enc_subframe_eval
				t0 = mem64[stack + frame.plan + _SubEncPlan.best_bits]
				t1 = mem64[stack + frame.lr_bits]
				t1 += t0
				mem64[stack + frame.lr_bits] = t1

				// Eval M
				t0 = mem64[sv_enc + FlacEncoder.scratch]
				movi @a0, _ENC_MID_BUF_OFF
				t0 += a0
				mem64[stack + frame.plan + _SubEncPlan.samples] = t0
				addr_stack @a0, frame.plan
				invoke _enc_subframe_eval
				t0 = mem64[stack + frame.plan + _SubEncPlan.best_bits]
				mem64[stack + frame.ms_bits] = t0

				// Eval S (bps + 1)
				t0 = mem64[sv_enc + FlacEncoder.scratch]
				movi @a0, _ENC_SIDE_BUF_OFF
				t0 += a0
				mem64[stack + frame.plan + _SubEncPlan.samples] = t0
				t1 = mem32[sv_enc + FlacEncoder.bps]
				t1 += 1
				mem32[stack + frame.plan + _SubEncPlan.sub_bps] = t1:32
				addr_stack @a0, frame.plan
				invoke _enc_subframe_eval
				t0 = mem64[stack + frame.plan + _SubEncPlan.best_bits]
				t1 = mem64[stack + frame.ms_bits]
				t1 += t0
				mem64[stack + frame.ms_bits] = t1

				t0 = mem64[stack + frame.lr_bits]
				if t1 <u t0 then
					t0 = 1
					mem64[stack + frame.use_ms] = t0
					t0 = 10
					mem64[stack + frame.ch_asgn] = t0
				end
			end

			// Build Frame Header at sv_out
			// Sync: 0xFF, 0xF8 (fixed blocksize strategy = 0)
			t0 = 0xFF
			mem8[sv_out + 0] = t0
			t0 = 0xF8
			mem8[sv_out + 1] = t0

			// Blocksize code
			movi @t1, 4096
			if sv_n == t1 then
				t0 = 12
			elseif sv_n == 2048 then
				t0 = 11
			elseif sv_n == 1024 then
				t0 = 10
			elseif sv_n == 512 then
				t0 = 9
			elseif sv_n == 256 then
				t0 = 8
			elseif sv_n == 2304 then
				t0 = 4
			elseif sv_n == 1152 then
				t0 = 3
			elseif sv_n == 576 then
				t0 = 2
			elseif sv_n == 192 then
				t0 = 1
			elseif sv_n <=u 256 then
				t0 = 6
			else
				movi @t1, 4608
				if sv_n == t1 then
					t0 = 5
				else
					t0 = 7
				end
			end
			mem64[stack + frame.bs_code] = t0

			// Sample rate code (search standard table 1..11, else 0 = from STREAMINFO)
			t1 = mem32[sv_enc + FlacEncoder.sample_rate]
			a0 = 0
			a1 = 1
			addr.near @a2, _flac_srate_table
			while a1 <=u 11 do
				a3 = mem32[a2 + a1 * 4]
				if a3:32 == t1:32 then
					a0 = a1
					break
				end
				a1 += 1
			end
			mem64[stack + frame.sr_code] = a0

			// Byte 2: (bs_code << 4) | sr_code
			t0 <<= 4
			t0 |= a0
			mem8[sv_out + 2] = t0

			// Byte 3: (ch_asgn << 4) | (ss_code << 1) | 0
			t0 = mem32[sv_enc + FlacEncoder.bps]
			match t0
				when 8 then
					t1 = 1
				when 12 then
					t1 = 2
				when 16 then
					t1 = 4
				when 20 then
					t1 = 5
				when 24 then
					t1 = 6
				when 32 then
					t1 = 7
				else
					t1 = 0
			end
			t1 <<= 1
			t0 = mem64[stack + frame.ch_asgn]
			t0 <<= 4
			t0 |= t1
			mem8[sv_out + 3] = t0

			// UTF-8 frame number at offset 4
			a0 = sv_out
			a0 += 4
			a1 = mem64[sv_enc + FlacEncoder.frame_number]
			invoke _encode_utf8_u64
			sv_pos = 4
			sv_pos += r0

			// Extra blocksize bytes if bs_code == 6 or 7
			t0 = mem64[stack + frame.bs_code]
			if t0 == 6 then
				t1 = sv_n
				t1 -= 1
				mem8[sv_out + sv_pos] = t1
				sv_pos += 1
			elseif t0 == 7 then
				t1 = sv_n
				t1 -= 1
				a0 = t1
				a0 >>= 8
				a1 = sv_out
				a1 += sv_pos
				mem8[a1] = a0
				mem8[a1 + 1] = t1
				sv_pos += 2
			end

			// CRC-8 over header bytes [0 .. sv_pos)
			a0 = sv_out
			a1 = sv_pos
			invoke crc8
			mem8[sv_out + sv_pos] = r0
			sv_pos += 1

			// Init BitWriter at sv_pos inside sv_out
			mem64[stack + frame.bw + _BitW.data] = sv_out
			movi @t0, _ENC_OUT_BUF_CAP
			mem64[stack + frame.bw + _BitW.cap] = t0
			mem64[stack + frame.bw + _BitW.pos] = sv_pos
			t0 = 0
			mem64[stack + frame.bw + _BitW.bit_buf] = t0
			mem32[stack + frame.bw + _BitW.bit_count] = t0:32
			mem32[stack + frame.bw + _BitW.err] = t0:32

			// Encode & write each subframe
			sv_pos = 0
			while sv_pos <u sv_ch do
				t0 = mem64[sv_enc + FlacEncoder.scratch]
				t1 = mem64[stack + frame.use_ms]
				if t1 ~= 0 then
					if sv_pos == 0 then
						a0 = t0
						movi @a2, _ENC_MID_BUF_OFF
						a0 += a2
						a1 = mem32[sv_enc + FlacEncoder.bps]
					else
						a0 = t0
						movi @a2, _ENC_SIDE_BUF_OFF
						a0 += a2
						a1 = mem32[sv_enc + FlacEncoder.bps]
						a1 += 1
					end
				else
					a0 = sv_pos
					a0 <<= 15
					a0 += t0
					a1 = mem32[sv_enc + FlacEncoder.bps]
				end

				mem64[stack + frame.plan + _SubEncPlan.samples] = a0
				t1 = t0
				movi @a2, _ENC_RES_TMP_OFF
				t1 += a2
				mem64[stack + frame.plan + _SubEncPlan.res_tmp] = t1
				t1 = t0
				movi @a2, _ENC_RES_BEST_OFF
				t1 += a2
				mem64[stack + frame.plan + _SubEncPlan.res_best] = t1
				mem32[stack + frame.plan + _SubEncPlan.n] = sv_n:32
				mem32[stack + frame.plan + _SubEncPlan.sub_bps] = a1:32
				t1 = mem32[sv_enc + FlacEncoder.quality]
				mem32[stack + frame.plan + _SubEncPlan.quality] = t1:32

				addr_stack @a0, frame.plan
				invoke _enc_subframe_eval

				addr_stack @a0, frame.bw
				addr_stack @a1, frame.plan
				invoke _enc_subframe_write

				sv_pos += 1
			end

			// Byte-align & compute CRC-16 footer
			addr_stack @a0, frame.bw
			invoke _bw_flush_byte
			sv_pos = r0

			t0 = mem32[stack + frame.bw + _BitW.err]
			if t0 ~= 0 then
				r0 = at.Status.BUFFER
				goto .efb_done
			end
			t0 = sv_pos
			t0 += 2
			movi @t1, _ENC_OUT_BUF_CAP
			if t0 >u t1 then
				r0 = at.Status.BUFFER
				goto .efb_done
			end

			a0 = sv_out
			a1 = sv_pos
			invoke crc16
			t0 = r0
			t0 >>= 8
			a2 = sv_out
			a2 += sv_pos
			mem8[a2] = t0
			mem8[a2 + 1] = r0
			sv_pos += 2

			// Write complete frame to sink
			a0 = mem64[sv_enc + FlacEncoder.sink]
			a1 = sv_out
			a2 = sv_pos
			invoke astream.sink_write_all
			if r0 ~= at.Status.OK then
				goto .efb_done
			end

			// Update STREAMINFO statistics
			t0 = mem64[sv_enc + FlacEncoder.total_samples]
			t0 += sv_n
			mem64[sv_enc + FlacEncoder.total_samples] = t0
			t0 = mem64[sv_enc + FlacEncoder.frame_number]
			t0 += 1
			mem64[sv_enc + FlacEncoder.frame_number] = t0

			t0 = mem32[sv_enc + FlacEncoder.min_blocksize]
			if t0 == 0 then
				mem32[sv_enc + FlacEncoder.min_blocksize] = sv_n:32
			elseif sv_n <u t0 then
				mem32[sv_enc + FlacEncoder.min_blocksize] = sv_n:32
			end
			t0 = mem32[sv_enc + FlacEncoder.max_blocksize]
			if sv_n >u t0 then
				mem32[sv_enc + FlacEncoder.max_blocksize] = sv_n:32
			end

			t0 = mem32[sv_enc + FlacEncoder.min_framesize]
			if t0 == 0 then
				mem32[sv_enc + FlacEncoder.min_framesize] = sv_pos:32
			elseif sv_pos <u t0 then
				mem32[sv_enc + FlacEncoder.min_framesize] = sv_pos:32
			end
			t0 = mem32[sv_enc + FlacEncoder.max_framesize]
			if sv_pos >u t0 then
				mem32[sv_enc + FlacEncoder.max_framesize] = sv_pos:32
			end

			t0 = 0
			mem32[sv_enc + FlacEncoder.block_fill] = t0:32
			r0 = at.Status.OK

			.efb_done:
		end
		ret
	end

// ============================================================================
// Public Encoder API
// ============================================================================

// enc_query_scratch(cfg: *const at.EncoderConfig) -> usize
enc_query_scratch:
	do
		let res @ abi.ret0
		movi @res, _ENC_DEF_SCRATCH
		ret
	end

// enc_open(enc: *FlacEncoder, sink: *at.ByteSink, cfg: *const at.EncoderConfig, scratch: *const at.ScratchSlice) -> i32
enc_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_enc @ abi.s0, sv_sink @ abi.s1, sv_cfg @ abi.s2, sv_buf @ abi.s3, sv_len @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a3 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		t0 = mem64[a3 + at.ScratchSlice.buf]
		t1 = mem64[a3 + at.ScratchSlice.len]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		movi @t0, _ENC_DEF_SCRATCH
		if t1 <u t0 then
			r0 = at.Status.BUFFER
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr42: u8[48]), align 16
			sv_enc = a0
			sv_sink = a1
			sv_cfg = a2
			sv_buf = mem64[a3 + at.ScratchSlice.buf]
			sv_len = mem64[a3 + at.ScratchSlice.len]

			// Validate sample_rate (1..655350) & channels (1..8)
			t0 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .eo_done
			end
			movi @t1, 655350
			if t0 >u t1 then
				r0 = at.Status.INVALID
				goto .eo_done
			end
			t0 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .eo_done
			end
			if t0 >u 8 then
				r0 = at.Status.INVALID
				goto .eo_done
			end

			// Zero FlacEncoder
			a0 = sv_enc
			a1 = FlacEncoder.SIZE
			invoke _zero_bytes

			mem64[sv_enc + FlacEncoder.sink] = sv_sink
			mem64[sv_enc + FlacEncoder.scratch] = sv_buf
			mem64[sv_enc + FlacEncoder.scratch_len] = sv_len

			// Copy EncoderConfig
			a0 = sv_enc
			a0 += FlacEncoder.cfg
			a1 = sv_cfg
			a2 = at.EncoderConfig.SIZE
			invoke _copy_bytes

			t0 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.sample_rate]
			mem32[sv_enc + FlacEncoder.sample_rate] = t0:32
			t0 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.channels]
			mem32[sv_enc + FlacEncoder.channels] = t0:32

			// Select bit depth (8, 16, or 24)
			t0 = mem32[sv_cfg + at.EncoderConfig.format + at.AudioFormat.format]
			if t0 == at.SampleFormat.U8 then
				t1 = 8
			elseif t0 == at.SampleFormat.I16 then
				t1 = 16
			elseif t0 == at.SampleFormat.I16_BE then
				t1 = 16
			elseif t0 == at.SampleFormat.UNKNOWN then
				t1 = 16
			else
				t1 = 24
			end
			mem32[sv_enc + FlacEncoder.bps] = t1:32

			t0 = _ENC_MAX_BLK
			mem32[sv_enc + FlacEncoder.blocksize] = t0:32
			t0 = mem32[sv_cfg + at.EncoderConfig.quality]
			mem32[sv_enc + FlacEncoder.quality] = t0:32

			// Record header offset
			a0 = sv_sink
			invoke astream.sink_tell
			if r0 <s 0 then
				r0 = 0
			end
			mem64[sv_enc + FlacEncoder.header_off] = r0

			// Write 4B "fLaC" + 4B STREAMINFO block header (is_last=1, type=0, len=34) + 34B STREAMINFO
			movi @t0, _MAGIC_FLAC
			mem32[stack + frame.hdr42 + 0] = t0:32
			t0 = 0x80
			mem8[stack + frame.hdr42 + 4] = t0
			t0 = 0
			mem8[stack + frame.hdr42 + 5] = t0
			mem8[stack + frame.hdr42 + 6] = t0
			t0 = 34
			mem8[stack + frame.hdr42 + 7] = t0

			a0 = sv_enc
			addr_stack @a1, frame.hdr42
			a1 += 8
			invoke _enc_write_streaminfo

			a0 = sv_sink
			addr_stack @a1, frame.hdr42
			a2 = 42
			invoke astream.sink_write_all
			if r0 ~= at.Status.OK then
				goto .eo_done
			end

			t0 = 1
			mem32[sv_enc + FlacEncoder.opened] = t0:32
			r0 = at.Status.OK

			.eo_done:
		end
		ret
	end

// enc_write_i32(enc: *FlacEncoder, src: *const i32, frames: u32) -> isize
enc_write_i32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_enc @ abi.s0, sv_src @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_ch @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.finished]
		if t0 ~= 0 then
			r0 = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_enc = a0
			sv_src = a1
			sv_rem = a2
			sv_done = 0
			sv_ch = mem32[sv_enc + FlacEncoder.channels]

			while sv_rem >u 0 do
				a0 = mem32[sv_enc + FlacEncoder.block_fill]
				a1 = mem64[sv_enc + FlacEncoder.scratch]
				a2 = 0
				while a2 <u sv_ch do
					t0 = smem32[sv_src]
					sv_src += 4
					a3 = a2
					a3 <<= 15
					a3 += a1
					mem64[a3 + a0 * 8] = t0
					a2 += 1
				end
				a0 += 1
				mem32[sv_enc + FlacEncoder.block_fill] = a0:32
				sv_done += 1
				sv_rem -= 1

				t1 = mem32[sv_enc + FlacEncoder.blocksize]
				if a0 >=u t1 then
					a0 = sv_enc
					invoke _enc_flush_block
					if r0 ~= at.Status.OK then
						goto .ew32_done
					end
				end
			end

			r0 = sv_done
			.ew32_done:
		end
		ret
	end

// enc_write_i16(enc: *FlacEncoder, src: *const i16, frames: u32) -> isize
enc_write_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_enc @ abi.s0, sv_src @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_ch @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.finished]
		if t0 ~= 0 then
			r0 = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_enc = a0
			sv_src = a1
			sv_rem = a2
			sv_done = 0
			sv_ch = mem32[sv_enc + FlacEncoder.channels]

			while sv_rem >u 0 do
				a0 = mem32[sv_enc + FlacEncoder.block_fill]
				a1 = mem64[sv_enc + FlacEncoder.scratch]
				a2 = 0
				t1 = mem32[sv_enc + FlacEncoder.bps]
				while a2 <u sv_ch do
					t0 = smem16[sv_src]
					sv_src += 2
					if t1 == 8 then
						t0 >>>= 8
					elseif t1 == 24 then
						t0 <<= 8
					end
					a3 = a2
					a3 <<= 15
					a3 += a1
					mem64[a3 + a0 * 8] = t0
					a2 += 1
				end
				a0 += 1
				mem32[sv_enc + FlacEncoder.block_fill] = a0:32
				sv_done += 1
				sv_rem -= 1

				t1 = mem32[sv_enc + FlacEncoder.blocksize]
				if a0 >=u t1 then
					a0 = sv_enc
					invoke _enc_flush_block
					if r0 ~= at.Status.OK then
						goto .ew16_done
					end
				end
			end

			r0 = sv_done
			.ew16_done:
		end
		ret
	end

// enc_write_f32(enc: *FlacEncoder, src: *const f32, frames: u32) -> isize
enc_write_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let sv_enc @ abi.s0, sv_src @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_ch @ abi.s4

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.finished]
		if t0 ~= 0 then
			r0 = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			r0 = 0
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scale_f64: u64, max_s: i64, min_s: i64), align 16
			sv_enc = a0
			sv_src = a1
			sv_rem = a2
			sv_done = 0
			sv_ch = mem32[sv_enc + FlacEncoder.channels]

			// scale_f64 = 2^(bps - 1) = (1022 + bps) << 52
			t0 = mem32[sv_enc + FlacEncoder.bps]
			t1 = 1022
			t1 += t0
			t1 <<= 52
			mem64[stack + frame.scale_f64] = t1

			// max_s = (1 << (bps - 1)) - 1; min_s = -(1 << (bps - 1))
			a0 = 1
			a1 = t0
			a1 -= 1
			invoke _shl64
			t0 = r0
			t0 -= 1
			mem64[stack + frame.max_s] = t0
			t1 = 0
			t1 -= r0
			mem64[stack + frame.min_s] = t1

			while sv_rem >u 0 do
				a0 = mem32[sv_enc + FlacEncoder.block_fill]
				a1 = mem64[sv_enc + FlacEncoder.scratch]
				a2 = 0
				while a2 <u sv_ch do
					t0 = mem32[sv_src]
					sv_src += 4
					// Sanitize NaN/Inf -> 0
					t1 = t0
					t1 &= _F32_ABS_MASK
					movi @a3, _F32_INF_BITS
					if t1 >=u a3 then
						t0 = 0
					end
					movi @t1, _F32_NEG_ONE
					movi @a3, _F32_ONE
					if_arch aarch64
						fmov s0, @t0:32
						fmov s1, @t1:32
						fmov s2, @a3:32
						fmax s0, s0, s1
						fmin s0, s0, s2
						fcvt d0, s0
					elseif_arch x86_64
						movd xmm0, @t0:32
						movd xmm1, @t1:32
						movd xmm2, @a3:32
						maxss xmm0, xmm1
						minss xmm0, xmm2
						cvtss2sd xmm0, xmm0
					end
					a3 = mem64[stack + frame.scale_f64]
					if_arch aarch64
						fmov d3, @a3
						fmul d0, d0, d3
						fcvtns @t0, d0
					elseif_arch x86_64
						movq xmm3, @a3
						mulsd xmm0, xmm3
						cvtsd2si @t0, xmm0
					end
					t1 = mem64[stack + frame.max_s]
					if t0 >s t1 then
						t0 = t1
					end
					t1 = mem64[stack + frame.min_s]
					if t0 <s t1 then
						t0 = t1
					end
					a3 = a2
					a3 <<= 15
					a3 += a1
					mem64[a3 + a0 * 8] = t0
					a2 += 1
				end
				a0 += 1
				mem32[sv_enc + FlacEncoder.block_fill] = a0:32
				sv_done += 1
				sv_rem -= 1

				t1 = mem32[sv_enc + FlacEncoder.blocksize]
				if a0 >=u t1 then
					a0 = sv_enc
					invoke _enc_flush_block
					if r0 ~= at.Status.OK then
						goto .ewf_done
					end
				end
			end

			r0 = sv_done
			.ewf_done:
		end
		ret
	end

// enc_finish(enc: *FlacEncoder) -> i32
enc_finish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let sv_enc @ abi.s0, sv_sink @ abi.s1

		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.opened]
		if t0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + FlacEncoder.finished]
		if t0 ~= 0 then
			r0 = at.Status.OK
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(si34: u8[40]), align 16
			sv_enc = a0
			sv_sink = mem64[sv_enc + FlacEncoder.sink]

			// Flush any remaining buffered frames
			t0 = mem32[sv_enc + FlacEncoder.block_fill]
			if t0 >u 0 then
				a0 = sv_enc
				invoke _enc_flush_block
				if r0 ~= at.Status.OK then
					goto .ef_done
				end
			end

			// Ensure valid RFC 9639 STREAMINFO blocksize (>= 16) even if 0 frames written
			t0 = mem32[sv_enc + FlacEncoder.max_blocksize]
			if t0 == 0 then
				a1 = mem32[sv_enc + FlacEncoder.blocksize]
				mem32[sv_enc + FlacEncoder.min_blocksize] = a1:32
				mem32[sv_enc + FlacEncoder.max_blocksize] = a1:32
			end

			// Patch STREAMINFO at header_off + 8 if sink is seekable
			t0 = mem64[sv_sink + at.ByteSink.seek]
			if t0 ~= 0 then
				a0 = sv_sink
				a1 = mem64[sv_enc + FlacEncoder.header_off]
				a1 += 8
				a2 = at.SeekWhence.SET
				invoke astream.sink_seek
				if r0 >=s 0 then
					a0 = sv_enc
					addr_stack @a1, frame.si34
					invoke _enc_write_streaminfo

					a0 = sv_sink
					addr_stack @a1, frame.si34
					a2 = 34
					invoke astream.sink_write_all
					if r0 ~= at.Status.OK then
						goto .ef_done
					end

					a0 = sv_sink
					a1 = 0
					a2 = at.SeekWhence.END
					invoke astream.sink_seek
				end
			end

			t0 = 1
			mem32[sv_enc + FlacEncoder.finished] = t0:32
			r0 = at.Status.OK

			.ef_done:
		end
		ret
	end

// fill_encoder_ops(out_ops: *at.EncoderOps)
fill_encoder_ops:
	do
		let ops @ abi.arg0, tmp @ abi.t0
		if ops == 0 then
			ret
		end
		tmp = at.CodecId.FLAC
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
