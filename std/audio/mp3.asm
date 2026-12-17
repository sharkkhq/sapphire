// std/audio/mp3.asm — Layer 1: Freestanding ISO/IEC 11172-3 & 13818-3 MPEG-1/2/2.5 Layer III Decoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (L0), std/audio/stream.asm (L1), std/audio/pcm.asm (L1), std/math_f64_bits.asm (L1).
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import.
// Pin-safe: never touches abi.s5, r15, x28, x18, or callee-saved FP regs (xmm6..15 / d8..15).
// All public and internal routines take <= 4 GP arguments.
// Regions: rodata (align=16), text (align=16)

module_version 1, 0, 0

import "types.asm" as at
import "stream.asm" as astream
import "pcm.asm" as pcm
import "../math_f64_bits.asm" as fb

// ============================================================================
// Constants & Scratch Buffer Layout (total 65536 bytes, all 16-byte aligned)
// ============================================================================

_MP3_SCRATCH_BYTES  = 65536
_IN_BUF_CAP         = 8192
_RES_MAX_HIST       = 4096
_RES_CAP            = 6144
_MAX_SCAN_BYTES     = 65536
_MP3_DECODER_DELAY  = 529

// Scratch offsets
_SCR_IN_BUF         = 0        // 8192 bytes: input read-ahead buffer
_SCR_RESERVOIR      = 8192     // 6144 bytes: bit reservoir (<=4096 history + <=1536 frame + pad)
_SCR_SYNTH_V        = 14336    // 8192 bytes: V[2][1024] f32 synthesis FIFO
_SCR_PREV_BLCK      = 22528    // 4608 bytes: prev_blck[2][576] f32 IMDCT overlap
_SCR_PCM_OUT        = 27136    // 9216 bytes: decoded interleaved f32 PCM (1152*2*4)
_SCR_IS_BUF         = 36352    // 2304 bytes: is[576] i32 Huffman output
_SCR_XR_BUF         = 38656    // 4608 bytes: xr[2][576] f32 spectral values
_SCR_REORD_BUF      = 43264    // 2304 bytes: temp 576 f32 buffer (reorder / IMDCT work)
_SCR_SIDE_INFO      = 45568    // 1024 bytes: parsed frame header, side info, scf, bit reader
_SCR_POW43          = 46592    // 4096 bytes: precomputed i^(4/3) f32 for i=0..1023
_SCR_COS_SYNTH      = 50688    // 8192 bytes: 64x32 synthesis cosine matrix f32
_SCR_IMDCT_WIN      = 58880    // 512 bytes:  4 IMDCT windows (win0=0, win1=144, win2=288, win3=336)
_SCR_COS36          = 59392    // 2592 bytes: 36x18 IMDCT cosine matrix f32
_SCR_COS12          = 61984    // 288 bytes:  12x6 IMDCT cosine matrix f32
_SCR_SYNTH_U        = 62272    // 2048 bytes: synthesis U[512] f32 working vector
_SCR_TOC            = 64320    // 128 bytes:  100-byte Xing TOC
_SCR_END            = 64448

assert _SCR_END <= _MP3_SCRATCH_BYTES

// IMDCT window sub-offsets inside _SCR_IMDCT_WIN
_WIN0_OFF           = 0        // 36 f32 (144 bytes)
_WIN1_OFF           = 144      // 36 f32 (144 bytes)
_WIN2_OFF           = 288      // 12 f32 (48 bytes)
_WIN3_OFF           = 336      // 36 f32 (144 bytes)

// Side-info & frame-state layout inside _SCR_SIDE_INFO
_SI_MAIN_DATA_BEGIN = 0        // u32
_SI_HDR_VER         = 4        // u32: 0=2.5, 2=2, 3=1
_SI_HDR_SR_IDX      = 8        // u32: 0..8
_SI_HDR_MODE        = 12       // u32: 0=stereo, 1=joint, 2=dual, 3=mono
_SI_HDR_MODE_EXT    = 16       // u32: bit0=IS, bit1=MS
_SI_HDR_CHANNELS    = 20       // u32: 1 or 2
_SI_HDR_N_GRANULES  = 24       // u32: 2 (MPEG-1) or 1 (MPEG-2/2.5)
_SI_HDR_FRAME_SIZE  = 28       // u32
_SI_HDR_MAIN_OFF    = 32       // u32: header + crc + side_info bytes
_SI_HDR_BITRATE     = 36       // u32: bps
_SI_HDR_SAMPLE_RATE = 40       // u32: Hz
_SI_HDR_SIDE_OFF    = 44       // u32: header + crc bytes (4 or 6)
_SI_SCFSI           = 48       // u8[8]: ch*4 + band (48..55)
_SI_GR_BASE         = 64       // 4 x 48-byte granule descriptors (64..255)
_SI_GR_SIZE         = 48
_SI_SCF_L           = 256      // u8[2*24]: ch*24 + sfb (256..303)
_SI_SCF_S           = 304      // u8[2*40]: ch*40 + sfb*3 + win (304..383)
_SI_IS_ILLEGAL      = 384      // u8[40]: illegal IS pos per band for ch1 (384..423)
_SI_BR              = 432      // BitReader struct (32 bytes: 432..463)

// Granule info fields (offset within 48-byte _SI_GR_BASE entry)
_GR_PART23_LEN      = 0        // u16
_GR_BIG_VALUES      = 2        // u16
_GR_GLOBAL_GAIN     = 4        // u16
_GR_SCF_COMPRESS    = 6        // u16
_GR_WIN_SWITCH      = 8        // u8
_GR_BLOCK_TYPE      = 9        // u8
_GR_MIXED_BLOCK     = 10       // u8
_GR_PREFLAG         = 11       // u8
_GR_SCF_SCALE       = 12       // u8
_GR_COUNT1_TAB      = 13       // u8
_GR_REG0_CNT        = 14       // u8
_GR_REG1_CNT        = 15       // u8
_GR_TAB_SEL         = 16       // u8[3]
_GR_SUB_GAIN        = 19       // u8[3]
_GR_RZERO           = 22       // u16

// BitReader fields (offset within _SI_BR)
_BR_BUF             = 0        // u64 ptr
_BR_POS             = 8        // u64 bit offset
_BR_LIMIT           = 16       // u64 total bits in buf
_BR_GR_END          = 24       // u64 current granule end bit

// IEEE-754 constants
_F32_ZERO           = 0x00000000
_F32_ONE            = 0x3F800000
_F32_INV_SQRT2      = 0x3F3504F3
_F32_SIGN_BIT       = 0x80000000
_F64_PI_DIV_64      = 0x3FA921FB54442D18   // pi / 64
_F64_PI_DIV_36      = 0x3FB657184AE74487   // pi / 36
_F64_PI_DIV_12      = 0x3FD0C152382D7365   // pi / 12
_F64_PI_DIV_72      = 0x3FA657184AE74487   // pi / 72
_F64_PI_DIV_24      = 0x3FC0C152382D7365   // pi / 24
_F64_HALF           = 0x3FE0000000000000   // 0.5

// Magic constants
_MAGIC_XING         = 0x58696E67
_MAGIC_INFO         = 0x496E666F
_MAGIC_VBRI         = 0x56425249
_MAGIC_LAME         = 0x4C414D45
_MAGIC_LAVC         = 0x4C617663
_MAGIC_LAVF         = 0x4C617666

// ============================================================================
// Caller-Owned Struct (C layout + static assertions)
// ============================================================================

struct Mp3Decoder, layout=c
	src:             ptr
	scratch:         ptr
	scratch_len:     usize
	info:            at.StreamInfo
	first_frame_off: u64
	cur_frame:       u64
	file_size:       u64
	vbr_frames:      u32
	vbr_bytes:       u32
	encoder_delay:   u32
	encoder_padding: u32
	pcm_pos:         u32
	pcm_len:         u32
	res_len:         u32
	in_pos:          u32
	in_len:          u32
	in_eof:          u32
	mpeg_ver:        u32
	sr_idx:          u32
	spf:             u32
	channels:        u32
	has_toc:         u32
	cbr_bitrate:     u32
	skip_frames:     u32
	opened:          u32
	_pad:            u32
end

assert Mp3Decoder.SIZE == 192
assert Mp3Decoder.ALIGN == 8
assert Mp3Decoder.src == 0
assert Mp3Decoder.scratch == 8
assert Mp3Decoder.scratch_len == 16
assert Mp3Decoder.info == 24
assert Mp3Decoder.first_frame_off == 88
assert Mp3Decoder.cur_frame == 96
assert Mp3Decoder.file_size == 104
assert Mp3Decoder.vbr_frames == 112
assert Mp3Decoder.vbr_bytes == 116
assert Mp3Decoder.encoder_delay == 120
assert Mp3Decoder.encoder_padding == 124
assert Mp3Decoder.pcm_pos == 128
assert Mp3Decoder.pcm_len == 132
assert Mp3Decoder.res_len == 136
assert Mp3Decoder.in_pos == 140
assert Mp3Decoder.in_len == 144
assert Mp3Decoder.in_eof == 148
assert Mp3Decoder.mpeg_ver == 152
assert Mp3Decoder.sr_idx == 156
assert Mp3Decoder.spf == 160
assert Mp3Decoder.channels == 164
assert Mp3Decoder.has_toc == 168
assert Mp3Decoder.cbr_bitrate == 172
assert Mp3Decoder.skip_frames == 176
assert Mp3Decoder.opened == 180
assert Mp3Decoder._pad == 184

// ============================================================================
// Internal Helper Contracts (all <= 4 GP args, pin-safe)
// ============================================================================

contract _zero_bytes
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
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

contract _move_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg2, abi.t0, abi.t1, flags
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

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _br_peek_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _br_read_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _parse_header
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _mp3_init_tables
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _in_fill
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _parse_side_info
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _decode_scalefactors
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _decode_huffman
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _requantize
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _apply_stereo
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _reorder_short
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _antialias
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _imdct_and_ola
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _synth_granule
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _decode_next_frame
	inputs    abi.arg0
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
	clobbers  abi.volatile_gp, abi.lr, flags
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

// hydro: function open(dec: *Mp3Decoder, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_f32(dec: *Mp3Decoder, dst: *f32, max_frames: u32): isize
contract read_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function read_i16(dec: *Mp3Decoder, dst: *i16, max_frames: u32): isize
contract read_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function seek(dec: *Mp3Decoder, frame_idx: u64): i32
contract seek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function reset(dec: *Mp3Decoder): i32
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
region rodata, align=16

align 2
_tbl_bitrate_m1:
	word 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0
	align 2
_tbl_bitrate_m2:
	word 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0
	align 4
_tbl_sample_rate:
	dword 44100, 48000, 32000, 22050, 24000, 16000, 11025, 12000, 8000
	align 2
_tbl_sfb_long:
	word 0, 4, 8, 12, 16, 20, 24, 30, 36, 44, 52, 62, 74, 90, 110, 134, 162, 196, 238, 288, 342, 418, 576
	word 0, 4, 8, 12, 16, 20, 24, 30, 36, 42, 50, 60, 72, 88, 106, 128, 156, 190, 230, 276, 330, 384, 576
	word 0, 4, 8, 12, 16, 20, 24, 30, 36, 44, 54, 66, 82, 102, 126, 156, 194, 240, 296, 364, 448, 550, 576
	word 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576
	word 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 114, 136, 162, 194, 232, 278, 332, 394, 464, 540, 576
	word 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576
	word 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576
	word 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576
	word 0, 12, 24, 36, 48, 60, 72, 88, 108, 132, 160, 192, 232, 280, 336, 400, 476, 566, 568, 570, 572, 574, 576
	align 2
_tbl_sfb_short:
	word 0, 4, 8, 12, 16, 22, 30, 40, 52, 66, 84, 106, 136, 192
	word 0, 4, 8, 12, 16, 22, 28, 38, 50, 64, 80, 100, 126, 192
	word 0, 4, 8, 12, 16, 22, 30, 42, 58, 78, 104, 138, 180, 192
	word 0, 4, 8, 12, 18, 24, 32, 42, 56, 74, 100, 132, 174, 192
	word 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 136, 180, 192
	word 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 134, 174, 192
	word 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 134, 174, 192
	word 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 134, 174, 192
	word 0, 8, 16, 24, 36, 52, 72, 96, 124, 160, 162, 164, 166, 192
_tbl_slen1:
	byte 0, 0, 0, 0, 3, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4
_tbl_slen2:
	byte 0, 1, 2, 3, 0, 1, 2, 3, 1, 2, 3, 1, 2, 3, 2, 3
_tbl_pretab:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 3, 3, 2, 0
_tbl_nr_sfb:
	byte 6, 5, 5, 5, 9, 9, 9, 9, 6, 9, 9, 9
	byte 6, 5, 7, 3, 9, 9, 12, 6, 6, 9, 12, 6
	byte 11, 10, 0, 0, 18, 18, 0, 0, 15, 18, 0, 0
	byte 7, 7, 7, 0, 12, 12, 12, 0, 6, 15, 12, 0
	byte 6, 6, 6, 3, 12, 9, 9, 6, 6, 12, 9, 6
	byte 8, 8, 5, 0, 15, 12, 9, 0, 6, 18, 9, 0
	align 4
_tbl_aa_cs:
	dword 0x3F5B84A8, 0x3F61B9D8, 0x3F731ADD, 0x3F7BBA81, 0x3F7EDA41, 0x3F7FC8FD, 0x3F7FF965, 0x3F7FFF8D
	align 4
_tbl_aa_ca:
	dword 0xBF03B5FE, 0xBEF186DA, 0xBEA07302, 0xBE3A4774, 0xBDC1B01D, 0xBD27CB87, 0xBC68A11D, 0xBB727B46
	align 4
_tbl_pow2_frac:
	dword 0x3F800000, 0x3F9837F0, 0x3FB504F3, 0x3FD744FD
	align 4
_tbl_is_m1_l:
	dword 0x00000000, 0x3E58658C, 0x3EBB67AF, 0x3F000000, 0x3F224C29, 0x3F49E69D, 0x3F800000
	align 4
_tbl_is_m1_r:
	dword 0x3F800000, 0x3F49E69D, 0x3F224C29, 0x3F000000, 0x3EBB67AF, 0x3E58658C, 0x248D3132
	align 2
_tbl_huff_index:
	word 0, 32, 64, 98, 0, 132, 180, 218, 292, 364, 426, 538, 648, 746, 0, 1126
	word 1460, 1460, 1460, 1460, 1460, 1460, 1460, 1460, 1842, 1842, 1842, 1842, 1842, 1842, 1842, 1842
_tbl_huff_linbits:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 1, 2, 3, 4, 6, 8, 10, 13, 4, 5, 6, 7, 8, 9, 11, 13
_tbl_huff_tab32:
	byte 130, 162, 193, 209, 44, 28, 76, 140, 9, 9, 9, 9, 9, 9, 9, 9
	byte 190, 254, 222, 238, 126, 94, 157, 157, 109, 61, 173, 205
_tbl_huff_tab33:
	byte 252, 236, 220, 204, 188, 172, 156, 140, 124, 108, 92, 76, 60, 44, 28, 12
	align 2
_tbl_huff_tabs:
	word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	word 785, 785, 785, 785, 784, 784, 784, 784, 513, 513, 513, 513, 513, 513, 513, 513
	word 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256
	word 65281, 1313, 1298, 1282, 785, 785, 785, 785, 784, 784, 784, 784, 769, 769, 769, 769
	word 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256
	word 290, 288, 65281, 1313, 1298, 1282, 769, 769, 769, 769, 529, 529, 529, 529, 529, 529
	word 529, 529, 528, 528, 528, 528, 528, 528, 528, 528, 512, 512, 512, 512, 512, 512
	word 512, 512, 290, 288, 65283, 65218, 65185, 65169, 785, 785, 785, 785, 784, 784, 784, 784
	word 769, 769, 769, 769, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256
	word 256, 256, 256, 256, 819, 818, 547, 547, 275, 275, 275, 275, 561, 560, 515, 546
	word 289, 274, 288, 258, 65282, 65249, 1329, 1299, 1314, 1312, 1057, 1057, 1042, 1042, 1026, 1026
	word 784, 784, 784, 784, 529, 529, 529, 529, 529, 529, 529, 529, 769, 769, 769, 769
	word 768, 768, 768, 768, 563, 560, 306, 306, 291, 259, 65284, 65123, 65059, 64994, 1298, 64961
	word 1041, 1041, 784, 784, 784, 784, 769, 769, 769, 769, 256, 256, 256, 256, 256, 256
	word 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 65153, 65137, 1107, 1092, 1106, 1061
	word 849, 849, 789, 789, 1104, 1091, 773, 773, 1076, 1075, 341, 340, 325, 309, 834, 804
	word 577, 577, 532, 532, 516, 516, 832, 818, 803, 816, 561, 561, 531, 531, 515, 546
	word 289, 289, 288, 258, 65284, 65107, 65043, 64977, 1057, 1057, 1042, 1042, 529, 529, 529, 529
	word 529, 529, 529, 529, 784, 784, 784, 784, 769, 769, 769, 769, 512, 512, 512, 512
	word 512, 512, 512, 512, 65154, 1077, 65121, 1106, 1061, 1104, 849, 849, 789, 789, 1091, 1076
	word 1029, 1075, 834, 834, 597, 581, 340, 340, 339, 324, 804, 833, 532, 532, 832, 772
	word 818, 803, 817, 787, 816, 771, 290, 290, 290, 290, 288, 258, 65283, 65187, 65122, 65089
	word 65073, 1329, 1299, 65057, 1314, 1312, 1057, 1057, 1042, 1042, 1026, 1026, 785, 785, 785, 785
	word 784, 784, 784, 784, 769, 769, 769, 769, 768, 768, 768, 768, 65217, 851, 821, 65201
	word 836, 850, 805, 849, 341, 340, 325, 336, 533, 533, 579, 579, 564, 564, 773, 832
	word 578, 548, 563, 516, 321, 276, 306, 291, 304, 259, 65285, 64964, 64803, 64706, 64673, 64657
	word 1041, 1041, 784, 784, 784, 784, 769, 769, 769, 769, 256, 256, 256, 256, 256, 256
	word 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 65025, 65009, 64993, 1396, 1351, 1381
	word 1366, 1395, 1335, 1380, 64977, 1334, 1138, 1138, 1063, 1063, 1350, 1392, 1031, 1031, 1062, 1062
	word 1364, 1363, 1120, 1120, 1333, 1348, 881, 881, 881, 881, 375, 374, 359, 373, 343, 358
	word 341, 325, 791, 791, 1123, 1122, 64833, 1105, 1045, 64817, 865, 865, 790, 790, 774, 774
	word 1104, 1029, 338, 293, 323, 308, 64737, 64721, 833, 788, 772, 818, 803, 816, 322, 292
	word 307, 320, 561, 531, 515, 546, 289, 274, 288, 258, 65285, 65011, 64931, 64851, 64771, 64705
	word 64690, 1298, 1057, 1057, 1312, 1282, 785, 785, 785, 785, 784, 784, 784, 784, 769, 769
	word 769, 769, 512, 512, 512, 512, 512, 512, 512, 512, 1399, 1398, 1383, 1367, 1382, 1396
	word 1351, 65025, 1381, 1366, 1139, 1139, 1079, 1079, 1124, 1124, 1364, 1349, 1363, 1333, 882, 882
	word 882, 882, 807, 807, 807, 807, 1094, 1094, 1136, 1136, 373, 341, 535, 535, 881, 775
	word 867, 822, 774, 64945, 324, 338, 64865, 849, 550, 550, 866, 864, 609, 609, 293, 336
	word 534, 534, 789, 835, 773, 64785, 834, 804, 308, 307, 833, 788, 832, 772, 562, 562
	word 547, 547, 305, 275, 560, 515, 290, 290, 65284, 65139, 65059, 64979, 64914, 64883, 64817, 64801
	word 64786, 1329, 1299, 1314, 1057, 1057, 1042, 1042, 1312, 1282, 1024, 1024, 785, 785, 785, 785
	word 784, 784, 784, 784, 769, 769, 769, 769, 65153, 1127, 1141, 1111, 1126, 1140, 1095, 1110
	word 869, 869, 883, 883, 1079, 1109, 882, 882, 375, 374, 807, 868, 838, 881, 791, 65073
	word 867, 822, 368, 263, 852, 837, 836, 64993, 610, 610, 550, 550, 352, 336, 534, 534
	word 865, 774, 851, 821, 850, 805, 593, 533, 579, 564, 773, 832, 578, 578, 548, 548
	word 577, 577, 307, 276, 306, 291, 516, 560, 259, 259, 65286, 63429, 63029, 62772, 62627, 62562
	word 62529, 62513, 1041, 1041, 1040, 1040, 769, 769, 769, 769, 256, 256, 256, 256, 256, 256
	word 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 64769, 64484, 64323, 64259, 64178, 64131
	word 64067, 64001, 63986, 63954, 63922, 63889, 63874, 63842, 63810, 63777, 63762, 63729, 63714, 63682, 63650, 1565
	word 63617, 63601, 63585, 63569, 1731, 1730, 1580, 1717, 63553, 1729, 1564, 63537, 1548, 63521, 63505, 1715
	word 1595, 63489, 1714, 63473, 1610, 63457, 1609, 63441, 1323, 1323, 1457, 1457, 1307, 1307, 1712, 1547
	word 1641, 1700, 1699, 1594, 1685, 1625, 1442, 1442, 1322, 1322, 64756, 64563, 64626, 1279, 1278, 1277
	word 1262, 1276, 1261, 1275, 1215, 1260, 1229, 64577, 974, 974, 989, 989, 64593, 735, 478, 478
	word 495, 463, 506, 414, 64497, 1003, 958, 1017, 927, 942, 987, 957, 431, 476, 1272, 1167
	word 1228, 64353, 1256, 64337, 895, 895, 941, 941, 1242, 1227, 1212, 1135, 1014, 1014, 490, 489
	word 503, 487, 910, 1013, 985, 925, 863, 894, 970, 955, 1012, 847, 64193, 831, 755, 755
	word 984, 909, 428, 366, 754, 559, 64145, 752, 486, 457, 924, 997, 698, 698, 983, 893
	word 740, 740, 908, 877, 739, 739, 667, 667, 953, 938, 497, 287, 271, 271, 683, 606
	word 590, 712, 726, 574, 302, 302, 738, 736, 481, 286, 526, 725, 605, 711, 636, 724
	word 696, 651, 589, 681, 666, 710, 364, 467, 573, 695, 466, 466, 301, 465, 379, 379
	word 709, 604, 665, 679, 316, 316, 634, 633, 436, 436, 464, 269, 424, 394, 452, 332
	word 438, 363, 347, 408, 393, 448, 331, 422, 362, 407, 392, 421, 346, 406, 391, 376
	word 375, 359, 1441, 1306, 63169, 1290, 63153, 1337, 63137, 63121, 1426, 1321, 63105, 1411, 1336, 63089
	word 63073, 63057, 1169, 1169, 1049, 1049, 1424, 1289, 1412, 1352, 1319, 63041, 1154, 1154, 1064, 1064
	word 1153, 1153, 416, 390, 360, 404, 403, 389, 344, 374, 373, 343, 358, 372, 327, 357
	word 342, 311, 356, 326, 1395, 1394, 1137, 1137, 1047, 1047, 1365, 1392, 1287, 1379, 1334, 1364
	word 1349, 1378, 1318, 1363, 792, 792, 792, 792, 1152, 1152, 1032, 1032, 1121, 1121, 1046, 1046
	word 1120, 1120, 1030, 1030, 62641, 1106, 1061, 1104, 849, 849, 789, 789, 1091, 1076, 1029, 1090
	word 1060, 1075, 833, 833, 309, 324, 532, 532, 832, 772, 818, 803, 561, 561, 531, 560
	word 515, 546, 289, 274, 288, 258, 65286, 64357, 63957, 63700, 63540, 63412, 63283, 63203, 63123, 63059
	word 62994, 62962, 62929, 62914, 62881, 1314, 1313, 1298, 1312, 1282, 785, 785, 785, 785, 1040, 1040
	word 1025, 1025, 768, 768, 768, 768, 64770, 64738, 64706, 64674, 64641, 64625, 64609, 64593, 64577, 64561
	word 64545, 64529, 64513, 64497, 64481, 64466, 1724, 1647, 64433, 64417, 1631, 1767, 1662, 1738, 1708, 1723
	word 64401, 1780, 1615, 1779, 1599, 1677, 1646, 1778, 1583, 64385, 1777, 1567, 1737, 1692, 1765, 1722
	word 1707, 1630, 1751, 1661, 1764, 1614, 1736, 1676, 1763, 1750, 1645, 1598, 1721, 1691, 1762, 1706
	word 1582, 1761, 1566, 64369, 1749, 1629, 767, 766, 751, 765, 494, 494, 735, 764, 719, 749
	word 734, 763, 447, 447, 748, 718, 477, 506, 431, 491, 446, 476, 461, 505, 415, 430
	word 475, 445, 504, 399, 460, 489, 414, 503, 383, 474, 429, 459, 502, 502, 746, 752
	word 488, 398, 501, 473, 413, 472, 486, 271, 480, 270, 64097, 64081, 1357, 64065, 64049, 64033
	word 1341, 1325, 64017, 1489, 1463, 1403, 1309, 64001, 1372, 1448, 1418, 1476, 1356, 1462, 1387, 63985
	word 1475, 1340, 1447, 1402, 1386, 63969, 1068, 1068, 1474, 1461, 455, 380, 468, 440, 395, 425
	word 410, 454, 364, 467, 466, 464, 453, 269, 409, 448, 268, 432, 1371, 1473, 1432, 1417
	word 1308, 1460, 1355, 1446, 1459, 1431, 1083, 1083, 1401, 1416, 1458, 1445, 1067, 1067, 1370, 1457
	word 1051, 1051, 1291, 1430, 1385, 1444, 1354, 1415, 1400, 1443, 1082, 1082, 1173, 1113, 1186, 1066
	word 1185, 1050, 63569, 1158, 1128, 1172, 1097, 1171, 1081, 63553, 1157, 1112, 416, 266, 375, 400
	word 1170, 1142, 1127, 1065, 793, 793, 1169, 1033, 1156, 1096, 1141, 1111, 1155, 1080, 1126, 1140
	word 898, 898, 808, 808, 897, 897, 792, 792, 1095, 1152, 1032, 1125, 1110, 1139, 1079, 1124
	word 882, 807, 838, 881, 853, 791, 63217, 867, 368, 263, 822, 852, 837, 866, 806, 865
	word 63137, 851, 352, 262, 534, 534, 821, 836, 594, 594, 549, 549, 593, 593, 533, 533
	word 848, 773, 579, 579, 564, 578, 548, 563, 276, 276, 577, 576, 306, 291, 516, 560
	word 305, 305, 275, 259, 65285, 64644, 63478, 62916, 62708, 62579, 62513, 62497, 1041, 1041, 1040, 1040
	word 769, 769, 769, 769, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256, 256
	word 256, 256, 256, 256, 65025, 65009, 64993, 64977, 1530, 64961, 64945, 1528, 1527, 1407, 1526, 1391
	word 1023, 1023, 1023, 1023, 1525, 1375, 1268, 1268, 1103, 1103, 1087, 1087, 1039, 1039, 1523, 64932
	word 815, 815, 815, 815, 510, 495, 509, 479, 508, 463, 507, 447, 431, 505, 415, 399
	word 64802, 64754, 1262, 64721, 1259, 1244, 64705, 1258, 1228, 64689, 64673, 1196, 64657, 1253, 987, 987
	word 748, 64769, 493, 493, 462, 477, 414, 414, 686, 669, 478, 446, 461, 445, 474, 429
	word 487, 458, 412, 471, 1266, 1264, 1009, 1009, 799, 799, 64517, 64260, 64084, 63955, 63859, 63779
	word 63715, 63650, 63603, 63539, 1257, 1257, 1483, 1468, 1512, 1422, 1497, 1406, 1467, 1496, 1421, 1510
	word 1134, 1134, 1225, 1225, 1466, 1451, 1374, 1405, 1252, 1252, 1358, 1480, 1164, 1164, 1251, 1251
	word 1238, 1238, 1389, 1465, 64129, 1054, 1101, 64113, 1207, 64097, 830, 830, 1248, 1038, 1237, 1117
	word 1223, 1148, 1236, 1208, 411, 426, 395, 410, 379, 269, 1193, 1222, 1132, 1235, 1221, 1116
	word 976, 976, 1192, 1162, 1177, 1220, 1131, 1191, 963, 963, 63889, 961, 780, 63873, 558, 558
	word 994, 993, 437, 408, 393, 407, 829, 978, 813, 797, 947, 63793, 721, 721, 377, 392
	word 844, 950, 828, 890, 706, 706, 812, 859, 796, 960, 948, 843, 934, 874, 571, 571
	word 63617, 690, 555, 689, 421, 346, 539, 539, 944, 779, 918, 873, 932, 842, 903, 888
	word 570, 570, 931, 917, 674, 674, 62961, 1562, 62945, 1609, 62929, 1654, 1322, 1322, 1441, 1441
	word 1696, 1546, 1683, 1593, 1669, 1624, 1426, 1426, 1321, 1321, 1639, 1680, 1425, 1425, 1305, 1305
	word 1545, 1668, 1608, 1623, 1667, 1592, 1638, 1666, 1320, 1320, 1652, 1607, 1409, 1409, 1304, 1304
	word 1288, 1288, 1664, 1637, 1395, 1395, 1335, 1335, 1622, 1636, 1394, 1394, 1319, 1319, 1606, 1621
	word 1392, 1392, 1137, 1137, 1137, 1137, 345, 390, 360, 375, 404, 373, 1047, 62785, 62769, 62753
	word 1062, 1121, 1046, 62737, 1077, 62721, 1106, 1061, 789, 789, 1105, 1104, 263, 355, 310, 340
	word 325, 354, 352, 262, 339, 324, 1091, 1076, 1029, 1090, 1060, 1075, 833, 833, 788, 788
	word 1088, 1028, 818, 818, 803, 803, 561, 561, 531, 531, 816, 771, 546, 546, 289, 274
	word 288, 258, 65283, 65219, 65155, 65090, 65058, 65027, 1279, 1279, 64725, 64357, 64085, 63780, 63636, 63508
	word 63347, 63283, 63203, 63122, 63091, 63025, 63010, 1313, 1298, 62977, 1041, 1041, 1040, 1040, 1025, 1025
	word 1024, 1024, 1022, 1007, 1021, 991, 1020, 975, 1019, 959, 687, 687, 1018, 1017, 671, 671
	word 655, 655, 1016, 1015, 639, 639, 758, 758, 623, 623, 757, 607, 756, 591, 755, 575
	word 754, 559, 543, 543, 1009, 783, 64961, 64915, 64851, 64787, 496, 64946, 750, 749, 734, 748
	word 974, 989, 1003, 958, 988, 973, 1002, 942, 987, 957, 972, 1001, 926, 986, 941, 971
	word 956, 1000, 910, 985, 925, 999, 894, 970, 64465, 64449, 64434, 1390, 64401, 1436, 1509, 1451
	word 1374, 64385, 1405, 1358, 1480, 1420, 64369, 1507, 1494, 1389, 1342, 1465, 1435, 1450, 1326, 1505
	word 1310, 1493, 1373, 1479, 1404, 1492, 1464, 1419, 428, 443, 472, 397, 736, 526, 464, 464
	word 486, 457, 442, 471, 484, 482, 1357, 1449, 1434, 1478, 1388, 1491, 1341, 1490, 1325, 1489
	word 1463, 1403, 1309, 1477, 1372, 1448, 1418, 1433, 1476, 1356, 1462, 1387, 64097, 1475, 1340, 1447
	word 1402, 1474, 1324, 1461, 1371, 1473, 269, 448, 1432, 1417, 1308, 1460, 63825, 1459, 63809, 1441
	word 1099, 1099, 1446, 1386, 1431, 1401, 63793, 1289, 1083, 1083, 1160, 1160, 1458, 1445, 1067, 1067
	word 1370, 1457, 1307, 1430, 1129, 1129, 1098, 1098, 268, 432, 267, 416, 266, 400, 63649, 1144
	word 1187, 1082, 1173, 1113, 1186, 1066, 1050, 1158, 1128, 1143, 1172, 1097, 1171, 1081, 420, 391
	word 1157, 1112, 1170, 1142, 1127, 1065, 1169, 1049, 1156, 1096, 1141, 1111, 1155, 1080, 1126, 1154
	word 1064, 1153, 1140, 1095, 1048, 63377, 1125, 1110, 1137, 63361, 823, 823, 1139, 1138, 807, 807
	word 384, 264, 368, 263, 868, 838, 853, 791, 867, 822, 852, 837, 866, 806, 865, 790
	word 63217, 851, 821, 836, 352, 262, 850, 805, 849, 63137, 533, 533, 835, 820, 336, 261
	word 578, 548, 563, 577, 532, 532, 832, 772, 562, 562, 547, 547, 305, 275, 560, 515
	word 290, 290, 288, 258
	align 4
_tbl_synth_d:
	dword 0x00000000, 0xB7800000, 0xB7800000, 0xB7800000, 0xB7800000, 0xB7800000, 0xB7800000, 0xB8000000
	dword 0xB8000000, 0xB8000000, 0xB8000000, 0xB8400000, 0xB8400000, 0xB8800000, 0xB8800000, 0xB8A00000
	dword 0xB8A00000, 0xB8C00000, 0xB8E00000, 0xB8E00000, 0xB9000000, 0xB9100000, 0xB9200000, 0xB9300000
	dword 0xB9500000, 0xB9600000, 0xB9800000, 0xB9880000, 0xB9980000, 0xB9A80000, 0xB9C00000, 0xB9D00000
	dword 0xB9E80000, 0xB9F80000, 0xBA0C0000, 0xBA180000, 0xBA240000, 0xBA340000, 0xBA440000, 0xBA540000
	dword 0xBA680000, 0xBA7C0000, 0xBA880000, 0xBA920000, 0xBA9E0000, 0xBAAA0000, 0xBAB60000, 0xBAC20000
	dword 0xBAD00000, 0xBADE0000, 0xBAEA0000, 0xBAFA0000, 0xBB040000, 0xBB0B0000, 0xBB130000, 0xBB1A0000
	dword 0xBB210000, 0xBB290000, 0xBB300000, 0xBB370000, 0xBB3E0000, 0xBB440000, 0xBB4A0000, 0xBB500000
	dword 0x3B550000, 0x3B5A0000, 0x3B5E0000, 0x3B610000, 0x3B630000, 0x3B640000, 0x3B640000, 0x3B630000
	dword 0x3B600000, 0x3B5D0000, 0x3B570000, 0x3B500000, 0x3B480000, 0x3B3D0000, 0x3B310000, 0x3B230000
	dword 0x3B120000, 0x3AFE0000, 0x3AD40000, 0x3AA60000, 0x3A640000, 0x39E80000, 0xB8000000, 0xBA100000
	dword 0xBA900000, 0xBADE0000, 0xBB190000, 0xBB450000, 0xBB740000, 0xBB930000, 0xBBAD8000, 0xBBC88000
	dword 0xBBE58000, 0xBC01C000, 0xBC114000, 0xBC214000, 0xBC31C000, 0xBC42C000, 0xBC540000, 0xBC65C000
	dword 0xBC77C000, 0xBC850000, 0xBC8E2000, 0xBC974000, 0xBCA06000, 0xBCA98000, 0xBCB28000, 0xBCBB4000
	dword 0xBCC3E000, 0xBCCC4000, 0xBCD44000, 0xBCDBE000, 0xBCE32000, 0xBCE9C000, 0xBCEFE000, 0xBCF54000
	dword 0xBCFA2000, 0xBCFE0000, 0xBD009000, 0xBD01B000, 0xBD025000, 0xBD027000, 0xBD020000, 0xBD00F000
	dword 0x3CFEA000, 0x3CFA0000, 0x3CF40000, 0x3CECA000, 0x3CE3C000, 0x3CD96000, 0x3CCD8000, 0x3CBFE000
	dword 0x3CB0C000, 0x3CA00000, 0x3C8D6000, 0x3C728000, 0x3C468000, 0x3C174000, 0x3BC90000, 0x3B390000
	dword 0xBA340000, 0xBB900000, 0xBC084000, 0xBC4B8000, 0xBC88E000, 0xBCAD8000, 0xBCD38000, 0xBCFAC000
	dword 0xBD11A000, 0xBD267000, 0xBD3BC000, 0xBD517000, 0xBD679000, 0xBD7DF000, 0xBD8A4800, 0xBD95A000
	dword 0xBDA10800, 0xBDAC6800, 0xBDB7B800, 0xBDC2E800, 0xBDCDE800, 0xBDD8B800, 0xBDE33800, 0xBDED6800
	dword 0xBDF73000, 0xBE004400, 0xBE04AC00, 0xBE08CC00, 0xBE0C9800, 0xBE100C00, 0xBE132000, 0xBE15C400
	dword 0xBE17FC00, 0xBE19B800, 0xBE1AF000, 0xBE1B9C00, 0xBE1BB800, 0xBE1B3C00, 0xBE1A1C00, 0xBE185800
	dword 0xBE15E000, 0xBE12B400, 0xBE0ECC00, 0xBE0A2000, 0xBE04B000, 0xBDFCE000, 0xBDEEC000, 0xBDDEF000
	dword 0x3DCD7000, 0x3DBA3800, 0x3DA54000, 0x3D8E8800, 0x3D6C0000, 0x3D377000, 0x3CFEA000, 0x3C874000
	dword 0x3A8C0000, 0xBC798000, 0xBD04A000, 0xBD4E4000, 0xBD8DA800, 0xBDB5D000, 0xBDDF9000, 0xBE057000
	dword 0xBE1BDC00, 0xBE32FC00, 0xBE4AD000, 0xBE635000, 0xBE7C6C00, 0xBE8B0E00, 0xBE982C00, 0xBEA58A00
	dword 0xBEB32200, 0xBEC0EC00, 0xBECEE400, 0xBEDD0200, 0xBEEB4000, 0xBEF99600, 0xBF03FF00, 0xBF0B3800
	dword 0xBF127100, 0xBF19A800, 0xBF20D800, 0xBF27FE00, 0xBF2F1500, 0xBF361900, 0xBF3D0600, 0xBF43D900
	dword 0xBF4A8D00, 0xBF511E00, 0xBF578A00, 0xBF5DCA00, 0xBF63DD00, 0xBF69BE00, 0xBF6F6900, 0xBF74DC00
	dword 0xBF7A1300, 0xBF7F0A00, 0xBF81DF00, 0xBF841680, 0xBF862A00, 0xBF881780, 0xBF89DF00, 0xBF8B7E00
	dword 0xBF8CF480, 0xBF8E4180, 0xBF8F6380, 0xBF905A00, 0xBF912480, 0xBF91C300, 0xBF923400, 0xBF927800
	dword 0x3F928F00, 0x3F927800, 0x3F923400, 0x3F91C300, 0x3F912480, 0x3F905A00, 0x3F8F6380, 0x3F8E4180
	dword 0x3F8CF480, 0x3F8B7E00, 0x3F89DF00, 0x3F881780, 0x3F862A00, 0x3F841680, 0x3F81DF00, 0x3F7F0A00
	dword 0x3F7A1300, 0x3F74DC00, 0x3F6F6900, 0x3F69BE00, 0x3F63DD00, 0x3F5DCA00, 0x3F578A00, 0x3F511E00
	dword 0x3F4A8D00, 0x3F43D900, 0x3F3D0600, 0x3F361900, 0x3F2F1500, 0x3F27FE00, 0x3F20D800, 0x3F19A800
	dword 0x3F127100, 0x3F0B3800, 0x3F03FF00, 0x3EF99600, 0x3EEB4000, 0x3EDD0200, 0x3ECEE400, 0x3EC0EC00
	dword 0x3EB32200, 0x3EA58A00, 0x3E982C00, 0x3E8B0E00, 0x3E7C6C00, 0x3E635000, 0x3E4AD000, 0x3E32FC00
	dword 0x3E1BDC00, 0x3E057000, 0x3DDF9000, 0x3DB5D000, 0x3D8DA800, 0x3D4E4000, 0x3D04A000, 0x3C798000
	dword 0xBA8C0000, 0xBC874000, 0xBCFEA000, 0xBD377000, 0xBD6C0000, 0xBD8E8800, 0xBDA54000, 0xBDBA3800
	dword 0x3DCD7000, 0x3DDEF000, 0x3DEEC000, 0x3DFCE000, 0x3E04B000, 0x3E0A2000, 0x3E0ECC00, 0x3E12B400
	dword 0x3E15E000, 0x3E185800, 0x3E1A1C00, 0x3E1B3C00, 0x3E1BB800, 0x3E1B9C00, 0x3E1AF000, 0x3E19B800
	dword 0x3E17FC00, 0x3E15C400, 0x3E132000, 0x3E100C00, 0x3E0C9800, 0x3E08CC00, 0x3E04AC00, 0x3E004400
	dword 0x3DF73000, 0x3DED6800, 0x3DE33800, 0x3DD8B800, 0x3DCDE800, 0x3DC2E800, 0x3DB7B800, 0x3DAC6800
	dword 0x3DA10800, 0x3D95A000, 0x3D8A4800, 0x3D7DF000, 0x3D679000, 0x3D517000, 0x3D3BC000, 0x3D267000
	dword 0x3D11A000, 0x3CFAC000, 0x3CD38000, 0x3CAD8000, 0x3C88E000, 0x3C4B8000, 0x3C084000, 0x3B900000
	dword 0x3A340000, 0xBB390000, 0xBBC90000, 0xBC174000, 0xBC468000, 0xBC728000, 0xBC8D6000, 0xBCA00000
	dword 0xBCB0C000, 0xBCBFE000, 0xBCCD8000, 0xBCD96000, 0xBCE3C000, 0xBCECA000, 0xBCF40000, 0xBCFA0000
	dword 0x3CFEA000, 0x3D00F000, 0x3D020000, 0x3D027000, 0x3D025000, 0x3D01B000, 0x3D009000, 0x3CFE0000
	dword 0x3CFA2000, 0x3CF54000, 0x3CEFE000, 0x3CE9C000, 0x3CE32000, 0x3CDBE000, 0x3CD44000, 0x3CCC4000
	dword 0x3CC3E000, 0x3CBB4000, 0x3CB28000, 0x3CA98000, 0x3CA06000, 0x3C974000, 0x3C8E2000, 0x3C850000
	dword 0x3C77C000, 0x3C65C000, 0x3C540000, 0x3C42C000, 0x3C31C000, 0x3C214000, 0x3C114000, 0x3C01C000
	dword 0x3BE58000, 0x3BC88000, 0x3BAD8000, 0x3B930000, 0x3B740000, 0x3B450000, 0x3B190000, 0x3ADE0000
	dword 0x3A900000, 0x3A100000, 0x38000000, 0xB9E80000, 0xBA640000, 0xBAA60000, 0xBAD40000, 0xBAFE0000
	dword 0xBB120000, 0xBB230000, 0xBB310000, 0xBB3D0000, 0xBB480000, 0xBB500000, 0xBB570000, 0xBB5D0000
	dword 0xBB600000, 0xBB630000, 0xBB640000, 0xBB640000, 0xBB630000, 0xBB610000, 0xBB5E0000, 0xBB5A0000
	dword 0x3B550000, 0x3B500000, 0x3B4A0000, 0x3B440000, 0x3B3E0000, 0x3B370000, 0x3B300000, 0x3B290000
	dword 0x3B210000, 0x3B1A0000, 0x3B130000, 0x3B0B0000, 0x3B040000, 0x3AFA0000, 0x3AEA0000, 0x3ADE0000
	dword 0x3AD00000, 0x3AC20000, 0x3AB60000, 0x3AAA0000, 0x3A9E0000, 0x3A920000, 0x3A880000, 0x3A7C0000
	dword 0x3A680000, 0x3A540000, 0x3A440000, 0x3A340000, 0x3A240000, 0x3A180000, 0x3A0C0000, 0x39F80000
	dword 0x39E80000, 0x39D00000, 0x39C00000, 0x39A80000, 0x39980000, 0x39880000, 0x39800000, 0x39600000
	dword 0x39500000, 0x39300000, 0x39200000, 0x39100000, 0x39000000, 0x38E00000, 0x38E00000, 0x38C00000
	dword 0x38A00000, 0x38A00000, 0x38800000, 0x38800000, 0x38400000, 0x38400000, 0x38000000, 0x38000000
	dword 0x38000000, 0x38000000, 0x37800000, 0x37800000, 0x37800000, 0x37800000, 0x37800000, 0x37800000

end
// ============================================================================
// Region: text (Layer 1 freestanding implementation)
// ============================================================================

region text, align=16

// ---- 0. Basic Memory, Endian, Division & Bit-Reader Helpers ----

// _zero_bytes(arg0=dst, arg1=len)
align 16
_zero_bytes:
	do
		let dst @ abi.arg0, rem @ abi.arg1, zval @ abi.t0

		zval = 0
		while rem >=u 8 do
			mem64[dst] = zval
			dst += 8
			rem -= 8
		end
		while rem >u 0 do
			mem8[dst] = zval
			dst += 1
			rem -= 1
		end
		ret
	end

// _copy_bytes(arg0=dst, arg1=src, arg2=len)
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

// _move_bytes(arg0=dst, arg1=src, arg2=len) — overlap-safe memmove
align 16
_move_bytes:
	do
		let dst @ abi.arg0, src @ abi.arg1, rem @ abi.arg2
		let idx @ abi.t0, val @ abi.t1

		if rem == 0 then
			ret
		end
		if dst == src then
			ret
		end
		if dst >u src then
			idx = rem
			while idx >=u 8 do
				idx -= 8
				val = mem64[src + idx]
				mem64[dst + idx] = val
			end
			while idx >u 0 do
				idx -= 1
				val = mem8[src + idx]
				mem8[dst + idx] = val
			end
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

// _read_be32(arg0=ptr) -> ret0=u32
align 16
_read_be32:
	do
		let ptr_p @ abi.arg0, res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1

		tmp0 = mem8[ptr_p]
		tmp0 <<= 24
		tmp1 = mem8[ptr_p + 1]
		tmp1 <<= 16
		tmp0 |= tmp1
		tmp1 = mem8[ptr_p + 2]
		tmp1 <<= 8
		tmp0 |= tmp1
		tmp1 = mem8[ptr_p + 3]
		tmp0 |= tmp1
		res := tmp0
		ret
	end

// _udiv64(arg0=num, arg1=den) -> ret0=quot (returns 0 if den==0)
align 16
_udiv64:
	do
		let num @ abi.arg0, den @ abi.arg1, quot @ abi.ret0, tmp @ abi.t0

		if den == 0 then
			quot = 0
			ret
		end
		if_arch aarch64
			udiv @quot, @num, @den
		elseif_arch x86_64
			mov @tmp, @den
			mov @quot, @num
			xor rdx, rdx
			div @tmp
		end
		ret
	end

// _br_peek_bits(arg0=br_ptr, arg1=nbits) -> ret0=u32 (1..24 bits, zero-padded past limit)
align 16
_br_peek_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_buf @ abi.s0, sv_lim @ abi.s1, sv_rsh @ abi.s2

		if a1 == 0 then
			res = 0
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, align 16
			sv_buf = mem64[a0 + _BR_BUF]
			tmp0 = mem64[a0 + _BR_POS]
			sv_lim = mem64[a0 + _BR_LIMIT]
			sv_lim += 7
			sv_lim >>= 3
			sv_rsh = 32
			sv_rsh -= a1

			a2 = tmp0
			a2 >>= 3 // byte_idx
			a3 = tmp0
			a3 &= 7  // bit_off

			// Load up to 4 bytes safely into res (big-endian)
			res = 0
			if a2 <u sv_lim then
				tmp1 = mem8[sv_buf + a2]
				tmp1 <<= 24
				res |= tmp1
			end
			tmp0 = a2
			tmp0 += 1
			if tmp0 <u sv_lim then
				tmp1 = mem8[sv_buf + tmp0]
				tmp1 <<= 16
				res |= tmp1
			end
			tmp0 = a2
			tmp0 += 2
			if tmp0 <u sv_lim then
				tmp1 = mem8[sv_buf + tmp0]
				tmp1 <<= 8
				res |= tmp1
			end
			tmp0 = a2
			tmp0 += 3
			if tmp0 <u sv_lim then
				tmp1 = mem8[sv_buf + tmp0]
				res |= tmp1
			end

			// Shift left by bit_off (0..7), then right by (32 - nbits)
			tmp0 = a3
			if_arch aarch64
				lsl @res:32, @res:32, @tmp0:32
				lsr @res:32, @res:32, @sv_rsh:32
			elseif_arch x86_64
				mov rcx, @tmp0
				shl @res:32, cl
				mov rcx, @sv_rsh
				shr @res:32, cl
			end
		end
		ret
	end

// _br_read_bits(arg0=br_ptr, arg1=nbits) -> ret0=u32 (advances bit_pos by nbits)
align 16
_br_read_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, tmp0 @ abi.t0
		let sv_br @ abi.s0, sv_nb @ abi.s1

		if a1 == 0 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_br = a0
			sv_nb = a1
			invoke _br_peek_bits
			tmp0 = mem64[sv_br + _BR_POS]
			tmp0 += sv_nb
			mem64[sv_br + _BR_POS] = tmp0
		end
		ret
	end

// ---- 1. Frame Header Parser ----

// _parse_header(arg0=hdr_ptr, arg1=out_si_ptr) -> ret0=1 if valid Layer III, else 0
// Fills _SI_HDR_* fields in out_si_ptr if valid.
align 16
_parse_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_hdr @ abi.s0, sv_si @ abi.s1, sv_ver @ abi.s2, sv_sr @ abi.s3, sv_br @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_si = a1
			invoke _read_be32
			sv_hdr = res

			// Check 11-bit sync == 0x7FF
			tmp0 = sv_hdr
			tmp0 >>= 21
			if tmp0 ~= 0x7FF then
				res = 0
				goto .done
			end

			// Version: 0=2.5, 1=reserved(reject), 2=2, 3=1
			sv_ver = sv_hdr
			sv_ver >>= 19
			sv_ver &= 3
			if sv_ver == 1 then
				res = 0
				goto .done
			end

			// Layer: must be 1 (Layer III)
			tmp0 = sv_hdr
			tmp0 >>= 17
			tmp0 &= 3
			if tmp0 ~= 1 then
				res = 0
				goto .done
			end

			// Bitrate index: 1..14 (reject 0 free-format and 15 reserved)
			sv_br = sv_hdr
			sv_br >>= 12
			sv_br &= 15
			if sv_br == 0 then
				res = 0
				goto .done
			end
			if sv_br == 15 then
				res = 0
				goto .done
			end

			// Sample rate index: 0..2 (reject 3)
			sv_sr = sv_hdr
			sv_sr >>= 10
			sv_sr &= 3
			if sv_sr == 3 then
				res = 0
				goto .done
			end

			// Map (ver, sr_raw) -> combined sr_idx (0..2 MPEG1, 3..5 MPEG2, 6..8 MPEG2.5)
			if sv_ver == 2 then
				sv_sr += 3
			elseif sv_ver == 0 then
				sv_sr += 6
			end

			// Lookup bitrate_kbps
			if sv_ver == 3 then
				addr.near @tmp0, _tbl_bitrate_m1
			else
				addr.near @tmp0, _tbl_bitrate_m2
			end
			tmp1 = sv_br
			tmp1 <<= 1
			sv_br = mem16[tmp0 + tmp1]
			tmp0 = 1000
			sv_br *= tmp0 // bitrate_bps

			// Lookup sample_rate
			addr.near @tmp0, _tbl_sample_rate
			tmp1 = sv_sr
			tmp1 <<= 2
			a1 = mem32[tmp0 + tmp1] // sample_rate

			// frame_size = ((ver==3 ? 144 : 72) * bitrate_bps) / sample_rate + pad
			if sv_ver == 3 then
				a0 = 144
			else
				a0 = 72
			end
			a0 *= sv_br
			// save sample_rate in tmp0 before call? No, reload from table after _udiv64
			invoke _udiv64
			tmp0 = sv_hdr
			tmp0 >>= 9
			tmp0 &= 1 // pad
			res += tmp0 // frame_size

			// Write fields into si if sv_si != 0
			if sv_si ~= 0 then
				mem32[sv_si + _SI_HDR_VER] = sv_ver:32
				mem32[sv_si + _SI_HDR_SR_IDX] = sv_sr:32
				mem32[sv_si + _SI_HDR_FRAME_SIZE] = res:32
				mem32[sv_si + _SI_HDR_BITRATE] = sv_br:32

				addr.near @tmp0, _tbl_sample_rate
				tmp1 = sv_sr
				tmp1 <<= 2
				tmp0 = mem32[tmp0 + tmp1]
				mem32[sv_si + _SI_HDR_SAMPLE_RATE] = tmp0:32

				// mode & mode_ext & channels
				tmp0 = sv_hdr
				tmp0 >>= 6
				tmp0 &= 3
				mem32[sv_si + _SI_HDR_MODE] = tmp0:32
				if tmp0 == 3 then
					tmp1 = 1
				else
					tmp1 = 2
				end
				mem32[sv_si + _SI_HDR_CHANNELS] = tmp1:32

				tmp0 = sv_hdr
				tmp0 >>= 4
				tmp0 &= 3
				mem32[sv_si + _SI_HDR_MODE_EXT] = tmp0:32

				// n_granules
				if sv_ver == 3 then
					tmp0 = 2
				else
					tmp0 = 1
				end
				mem32[sv_si + _SI_HDR_N_GRANULES] = tmp0:32

				// side_off = 4 + (prot == 0 ? 2 : 0)
				tmp0 = sv_hdr
				tmp0 >>= 16
				tmp0 &= 1
				if tmp0 == 0 then
					a0 = 6
				else
					a0 = 4
				end
				mem32[sv_si + _SI_HDR_SIDE_OFF] = a0:32

				// side_info_size: MPEG1 -> 17 mono / 32 stereo; MPEG2 -> 9 mono / 17 stereo
				tmp1 = mem32[sv_si + _SI_HDR_CHANNELS]
				if sv_ver == 3 then
					if tmp1 == 1 then
						a1 = 17
					else
						a1 = 32
					end
				else
					if tmp1 == 1 then
						a1 = 9
					else
						a1 = 17
					end
				end
				a0 += a1 // main_off
				mem32[sv_si + _SI_HDR_MAIN_OFF] = a0:32

				// Reject if frame_size < main_off
				tmp0 = mem32[sv_si + _SI_HDR_FRAME_SIZE]
				if tmp0 <u a0 then
					res = 0
					goto .done
				end
			end
			res = 1
			.done:
		end
		ret
	end

// ---- 2. Precomputed Trig, Window & Pow43 Table Initialization ----

// _mp3_init_tables(arg0=scratch_ptr)
align 16
_mp3_init_tables:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_scr @ abi.s0, sv_i @ abi.s1, sv_k @ abi.s2, sv_dst @ abi.s3, sv_val @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_scr = a0

			// 1) _SCR_POW43[0..1023]: i^(4/3) = i * cbrt(i) as f32
			movi @sv_dst, _SCR_POW43
			sv_dst += sv_scr
			sv_i = 0
			while sv_i <u 1024 do
				if sv_i == 0 then
					tmp0 = 0
					mem32[sv_dst] = tmp0:32
				else
					a0 = sv_i
					invoke fb.from_u64
					sv_val = res
					a0 = sv_val
					invoke fb.cbrt
					a1 = res
					a0 = sv_val
					invoke fb.mul
					a0 := res
					invoke fb.to_f32
					mem32[sv_dst] = res:32
				end
				sv_dst += 4
				sv_i += 1
			end

			// 2) _SCR_COS_SYNTH[64][32]: cos((16 + i) * (2*k + 1) * pi / 64)
			movi @sv_dst, _SCR_COS_SYNTH
			sv_dst += sv_scr
			sv_i = 0
			while sv_i <u 64 do
				sv_k = 0
				while sv_k <u 32 do
					tmp0 = sv_i
					tmp0 += 16
					tmp1 = sv_k
					tmp1 <<= 1
					tmp1 += 1
					tmp0 *= tmp1
					a0 = tmp0
					invoke fb.from_u64
					a0 := res
					movi @a1, _F64_PI_DIV_64
					invoke fb.mul
					a0 := res
					invoke fb.cos
					a0 := res
					invoke fb.to_f32
					mem32[sv_dst] = res:32
					sv_dst += 4
					sv_k += 1
				end
				sv_i += 1
			end

			// 3) _SCR_IMDCT_WIN:
			// win0[0..35]: sin(pi/36 * (i + 0.5))
			movi @sv_dst, _SCR_IMDCT_WIN
			sv_dst += sv_scr
			sv_i = 0
			while sv_i <u 36 do
				a0 = sv_i
				invoke fb.from_u64
				a0 := res
				movi @a1, _F64_HALF
				invoke fb.add
				a0 := res
				movi @a1, _F64_PI_DIV_36
				invoke fb.mul
				a0 := res
				invoke fb.sin
				a0 := res
				invoke fb.to_f32
				mem32[sv_dst] = res:32
				sv_dst += 4
				sv_i += 1
			end

			// win1[0..35] (start): 0..17=win0, 18..23=1.0, 24..29=sin(pi/12*(i-18+0.5)), 30..35=0.0
			sv_i = 0
			while sv_i <u 36 do
				if sv_i <u 18 then
					tmp0 = sv_i
					tmp0 <<= 2
					movi @tmp1, _SCR_IMDCT_WIN
					tmp1 += sv_scr
					res = mem32[tmp1 + tmp0]
				elseif sv_i <u 24 then
					movi @res, _F32_ONE
				elseif sv_i <u 30 then
					a0 = sv_i
					a0 -= 18
					invoke fb.from_u64
					a0 := res
					movi @a1, _F64_HALF
					invoke fb.add
					a0 := res
					movi @a1, _F64_PI_DIV_12
					invoke fb.mul
					a0 := res
					invoke fb.sin
					a0 := res
					invoke fb.to_f32
				else
					res = 0
				end
				mem32[sv_dst] = res:32
				sv_dst += 4
				sv_i += 1
			end

			// win2[0..11] (short): sin(pi/12 * (i + 0.5))
			sv_i = 0
			while sv_i <u 12 do
				a0 = sv_i
				invoke fb.from_u64
				a0 := res
				movi @a1, _F64_HALF
				invoke fb.add
				a0 := res
				movi @a1, _F64_PI_DIV_12
				invoke fb.mul
				a0 := res
				invoke fb.sin
				a0 := res
				invoke fb.to_f32
				mem32[sv_dst] = res:32
				sv_dst += 4
				sv_i += 1
			end

			// win3[0..35] (stop): 0..5=0.0, 6..11=sin(pi/12*(i-6+0.5)), 12..17=1.0, 18..35=win0
			sv_i = 0
			while sv_i <u 36 do
				if sv_i <u 6 then
					res = 0
				elseif sv_i <u 12 then
					a0 = sv_i
					a0 -= 6
					invoke fb.from_u64
					a0 := res
					movi @a1, _F64_HALF
					invoke fb.add
					a0 := res
					movi @a1, _F64_PI_DIV_12
					invoke fb.mul
					a0 := res
					invoke fb.sin
					a0 := res
					invoke fb.to_f32
				elseif sv_i <u 18 then
					movi @res, _F32_ONE
				else
					tmp0 = sv_i
					tmp0 <<= 2
					movi @tmp1, _SCR_IMDCT_WIN
					tmp1 += sv_scr
					res = mem32[tmp1 + tmp0]
				end
				mem32[sv_dst] = res:32
				sv_dst += 4
				sv_i += 1
			end

			// 4) _SCR_COS36[36][18]: cos((pi/72) * (2*i + 1 + 18) * (2*k + 1))
			movi @sv_dst, _SCR_COS36
			sv_dst += sv_scr
			sv_i = 0
			while sv_i <u 36 do
				sv_k = 0
				while sv_k <u 18 do
					tmp0 = sv_i
					tmp0 <<= 1
					tmp0 += 19
					tmp1 = sv_k
					tmp1 <<= 1
					tmp1 += 1
					tmp0 *= tmp1
					a0 = tmp0
					invoke fb.from_u64
					a0 := res
					movi @a1, _F64_PI_DIV_72
					invoke fb.mul
					a0 := res
					invoke fb.cos
					a0 := res
					invoke fb.to_f32
					mem32[sv_dst] = res:32
					sv_dst += 4
					sv_k += 1
				end
				sv_i += 1
			end

			// 5) _SCR_COS12[12][6]: cos((pi/24) * (2*i + 1 + 6) * (2*k + 1))
			movi @sv_dst, _SCR_COS12
			sv_dst += sv_scr
			sv_i = 0
			while sv_i <u 12 do
				sv_k = 0
				while sv_k <u 6 do
					tmp0 = sv_i
					tmp0 <<= 1
					tmp0 += 7
					tmp1 = sv_k
					tmp1 <<= 1
					tmp1 += 1
					tmp0 *= tmp1
					a0 = tmp0
					invoke fb.from_u64
					a0 := res
					movi @a1, _F64_PI_DIV_24
					invoke fb.mul
					a0 := res
					invoke fb.cos
					a0 := res
					invoke fb.to_f32
					mem32[sv_dst] = res:32
					sv_dst += 4
					sv_k += 1
				end
				sv_i += 1
			end
		end
		ret
	end

// ---- 3. Input Buffer Refill ----

// _in_fill(arg0=dec, arg1=min_bytes) -> ret0=avail_bytes (>=0) or negative Status
align 16
_in_fill:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_dec @ abi.s0, sv_min @ abi.s1, sv_buf @ abi.s2, sv_avail @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_dec = a0
			sv_min = a1
			sv_buf = mem64[sv_dec + Mp3Decoder.scratch]

			tmp0 = mem32[sv_dec + Mp3Decoder.in_pos]
			tmp1 = mem32[sv_dec + Mp3Decoder.in_len]
			sv_avail = tmp1
			sv_avail -= tmp0
			if sv_avail >=u sv_min then
				res = sv_avail
				goto .done
			end

			// Compact remaining bytes to start of _SCR_IN_BUF
			if tmp0 >u 0 then
				if sv_avail >u 0 then
					a0 = sv_buf
					a1 = sv_buf
					a1 += tmp0
					a2 = sv_avail
					invoke _move_bytes
				end
				tmp0 = 0
				mem32[sv_dec + Mp3Decoder.in_pos] = tmp0:32
				mem32[sv_dec + Mp3Decoder.in_len] = sv_avail:32
			end

			tmp0 = mem32[sv_dec + Mp3Decoder.in_eof]
			if tmp0 ~= 0 then
				res = sv_avail
				goto .done
			end

			// Read until we have at least sv_min bytes or EOF
			while sv_avail <u sv_min do
				tmp0 = _IN_BUF_CAP
				tmp0 -= sv_avail
				if tmp0 == 0 then
					break
				end
				a0 = mem64[sv_dec + Mp3Decoder.src]
				a1 = sv_buf
				a1 += sv_avail
				a2 = tmp0
				invoke astream.source_read
				if res <s 0 then
					goto .done
				end
				if res == 0 then
					tmp0 = 1
					mem32[sv_dec + Mp3Decoder.in_eof] = tmp0:32
					break
				end
				sv_avail += res
				mem32[sv_dec + Mp3Decoder.in_len] = sv_avail:32
			end
			res = sv_avail
			.done:
		end
		ret
	end

// ---- 4. Side Info Parser (MPEG-1 & MPEG-2/2.5) ----

// _parse_side_info(arg0=frame_ptr, arg1=si_ptr) -> ret0=1 if valid, 0 if corrupt
align 16
_parse_side_info:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_si @ abi.s0, sv_br @ abi.s1, sv_ver @ abi.s2, sv_gr @ abi.s3, sv_ch @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nch: u64, ngr: u64, gr_ptr: u64), align 16
			sv_si = a1
			sv_ver = mem32[sv_si + _SI_HDR_VER]
			tmp0 = mem32[sv_si + _SI_HDR_CHANNELS]
			mem64[stack + frame.nch] = tmp0
			tmp1 = mem32[sv_si + _SI_HDR_N_GRANULES]
			mem64[stack + frame.ngr] = tmp1

			// Init bit reader on side info bytes
			sv_br = sv_si
			sv_br += _SI_BR
			tmp0 = mem32[sv_si + _SI_HDR_SIDE_OFF]
			a0 += tmp0
			mem64[sv_br + _BR_BUF] = a0
			tmp1 = 0
			mem64[sv_br + _BR_POS] = tmp1
			tmp1 = mem32[sv_si + _SI_HDR_MAIN_OFF]
			tmp1 -= tmp0
			tmp1 <<= 3
			mem64[sv_br + _BR_LIMIT] = tmp1

			// Zero scfsi[8]
			tmp0 = 0
			mem64[sv_si + _SI_SCFSI] = tmp0

			if sv_ver == 3 then
				// MPEG-1: 9-bit main_data_begin, private_bits (5 mono / 3 stereo), scfsi[ch][4]
				a0 = sv_br
				a1 = 9
				invoke _br_read_bits
				mem32[sv_si + _SI_MAIN_DATA_BEGIN] = res:32

				a0 = sv_br
				tmp0 = mem64[stack + frame.nch]
				if tmp0 == 1 then
					a1 = 5
				else
					a1 = 3
				end
				invoke _br_read_bits

				sv_ch = 0
				tmp1 = mem64[stack + frame.nch]
				while sv_ch <u tmp1 do
					sv_gr = 0
					while sv_gr <u 4 do
						a0 = sv_br
						a1 = 1
						invoke _br_read_bits
						tmp0 = sv_ch
						tmp0 <<= 2
						tmp0 += sv_gr
						tmp0 += _SI_SCFSI
						mem8[sv_si + tmp0] = res
						sv_gr += 1
					end
					sv_ch += 1
					tmp1 = mem64[stack + frame.nch]
				end
			else
				// MPEG-2 / 2.5: 8-bit main_data_begin, private_bits (1 mono / 2 stereo)
				a0 = sv_br
				a1 = 8
				invoke _br_read_bits
				mem32[sv_si + _SI_MAIN_DATA_BEGIN] = res:32

				a0 = sv_br
				tmp0 = mem64[stack + frame.nch]
				if tmp0 == 1 then
					a1 = 1
				else
					a1 = 2
				end
				invoke _br_read_bits
			end

			// Parse granule/channel info
			sv_gr = 0
			tmp1 = mem64[stack + frame.ngr]
			while sv_gr <u tmp1 do
				sv_ch = 0
				tmp1 = mem64[stack + frame.nch]
				while sv_ch <u tmp1 do
					// gr_ptr = sv_si + _SI_GR_BASE + (sv_gr * 2 + sv_ch) * _SI_GR_SIZE
					tmp0 = sv_gr
					tmp0 <<= 1
					tmp0 += sv_ch
					tmp1 = _SI_GR_SIZE
					tmp0 *= tmp1
					tmp0 += _SI_GR_BASE
					tmp0 += sv_si
					mem64[stack + frame.gr_ptr] = tmp0

					// part2_3_length (12)
					a0 = sv_br
					a1 = 12
					invoke _br_read_bits
					tmp0 = mem64[stack + frame.gr_ptr]
					mem16[tmp0 + _GR_PART23_LEN] = res

					// big_values (9)
					a0 = sv_br
					a1 = 9
					invoke _br_read_bits
					if res >u 288 then
						res = 0
						goto .done
					end
					tmp0 = mem64[stack + frame.gr_ptr]
					mem16[tmp0 + _GR_BIG_VALUES] = res

					// global_gain (8)
					a0 = sv_br
					a1 = 8
					invoke _br_read_bits
					tmp0 = mem64[stack + frame.gr_ptr]
					mem16[tmp0 + _GR_GLOBAL_GAIN] = res

					// scalefac_compress (4 for MPEG-1, 9 for MPEG-2/2.5)
					a0 = sv_br
					if sv_ver == 3 then
						a1 = 4
					else
						a1 = 9
					end
					invoke _br_read_bits
					tmp0 = mem64[stack + frame.gr_ptr]
					mem16[tmp0 + _GR_SCF_COMPRESS] = res

					// window_switching_flag (1)
					a0 = sv_br
					a1 = 1
					invoke _br_read_bits
					tmp0 = mem64[stack + frame.gr_ptr]
					mem8[tmp0 + _GR_WIN_SWITCH] = res

					if res ~= 0 then
						// block_type (2) — 0 is forbidden when window_switching_flag == 1
						a0 = sv_br
						a1 = 2
						invoke _br_read_bits
						if res == 0 then
							res = 0
							goto .done
						end
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_BLOCK_TYPE] = res

						// mixed_block_flag (1)
						a0 = sv_br
						a1 = 1
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_MIXED_BLOCK] = res

						// table_select[0..1] (5 bits each), table_select[2] = 0
						a0 = sv_br
						a1 = 5
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_TAB_SEL] = res

						a0 = sv_br
						a1 = 5
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_TAB_SEL + 1] = res
						tmp1 = 0
						mem8[tmp0 + _GR_TAB_SEL + 2] = tmp1

						// subblock_gain[0..2] (3 bits each)
						a0 = sv_br
						a1 = 3
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_SUB_GAIN] = res

						a0 = sv_br
						a1 = 3
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_SUB_GAIN + 1] = res

						a0 = sv_br
						a1 = 3
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_SUB_GAIN + 2] = res

						// region0_count = (block_type == 2 && mixed == 0) ? 8 : 7  (wait: ISO 11172-3: 8 if block_type==2 && !mixed else 7)
						tmp0 = mem64[stack + frame.gr_ptr]
						tmp1 = mem8[tmp0 + _GR_BLOCK_TYPE]
						a0 = mem8[tmp0 + _GR_MIXED_BLOCK]
						if tmp1 == 2 then
							if a0 == 0 then
								a1 = 8
							else
								a1 = 7
							end
						else
							a1 = 7
						end
						mem8[tmp0 + _GR_REG0_CNT] = a1
						a1 = 36
						mem8[tmp0 + _GR_REG1_CNT] = a1
					else
						// Normal long block
						tmp0 = mem64[stack + frame.gr_ptr]
						tmp1 = 0
						mem8[tmp0 + _GR_BLOCK_TYPE] = tmp1
						mem8[tmp0 + _GR_MIXED_BLOCK] = tmp1
						mem8[tmp0 + _GR_SUB_GAIN] = tmp1
						mem8[tmp0 + _GR_SUB_GAIN + 1] = tmp1
						mem8[tmp0 + _GR_SUB_GAIN + 2] = tmp1

						// table_select[0..2] (5 bits each)
						a0 = sv_br
						a1 = 5
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_TAB_SEL] = res

						a0 = sv_br
						a1 = 5
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_TAB_SEL + 1] = res

						a0 = sv_br
						a1 = 5
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_TAB_SEL + 2] = res

						// region0_count (4), region1_count (3)
						a0 = sv_br
						a1 = 4
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_REG0_CNT] = res

						a0 = sv_br
						a1 = 3
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_REG1_CNT] = res
					end

					// preflag (1 bit for MPEG-1; set during scalefactor decode for MPEG-2)
					if sv_ver == 3 then
						a0 = sv_br
						a1 = 1
						invoke _br_read_bits
						tmp0 = mem64[stack + frame.gr_ptr]
						mem8[tmp0 + _GR_PREFLAG] = res
					else
						tmp0 = mem64[stack + frame.gr_ptr]
						tmp1 = 0
						mem8[tmp0 + _GR_PREFLAG] = tmp1
					end

					// scalefac_scale (1)
					a0 = sv_br
					a1 = 1
					invoke _br_read_bits
					tmp0 = mem64[stack + frame.gr_ptr]
					mem8[tmp0 + _GR_SCF_SCALE] = res

					// count1table_select (1)
					a0 = sv_br
					a1 = 1
					invoke _br_read_bits
					tmp0 = mem64[stack + frame.gr_ptr]
					mem8[tmp0 + _GR_COUNT1_TAB] = res

					sv_ch += 1
					tmp1 = mem64[stack + frame.nch]
				end
				sv_gr += 1
				tmp1 = mem64[stack + frame.ngr]
			end

			res = 1
			.done:
		end
		ret
	end
// ---- 5. Scalefactor Decoder (MPEG-1 & MPEG-2/2.5 LSF) ----

// _decode_scalefactors(arg0=si_ptr, arg1=gr, arg2=chan)
align 16
_decode_scalefactors:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_si @ abi.s0, sv_gr_p @ abi.s1, sv_br @ abi.s2, sv_idx @ abi.s3, sv_cnt @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gr_i: u64, ch_i: u64, slen: u8[8], part_cnt: u8[8], scf_dst: u64, is_ill_dst: u64, p_idx: u64, sfb_i: u64, w_i: u64, is_short: u64, is_mixed: u64), align 16
			sv_si = a0
			mem64[stack + frame.gr_i] = a1
			mem64[stack + frame.ch_i] = a2

			// sv_gr_p = si + _SI_GR_BASE + (gr*2 + ch)*_SI_GR_SIZE
			tmp0 = a1
			tmp0 <<= 1
			tmp0 += a2
			tmp1 = _SI_GR_SIZE
			tmp0 *= tmp1
			tmp0 += _SI_GR_BASE
			sv_gr_p = sv_si
			sv_gr_p += tmp0

			sv_br = sv_si
			sv_br += _SI_BR

			// Determine block type
			tmp0 = mem8[sv_gr_p + _GR_WIN_SWITCH]
			tmp1 = mem8[sv_gr_p + _GR_BLOCK_TYPE]
			a0 = mem8[sv_gr_p + _GR_MIXED_BLOCK]
			if tmp0 ~= 0 then
				if tmp1 == 2 then
					tmp0 = 1
				else
					tmp0 = 0
				end
			else
				tmp0 = 0
			end
			mem64[stack + frame.is_short] = tmp0
			mem64[stack + frame.is_mixed] = a0

			// Check MPEG-1 vs MPEG-2/2.5
			tmp0 = mem32[sv_si + _SI_HDR_VER]
			if tmp0 == 3 then
				// ---- MPEG-1 Scalefactors ----
				tmp1 = mem16[sv_gr_p + _GR_SCF_COMPRESS]
				addr.near @a0, _tbl_slen1
				a1 = mem8[a0 + tmp1]
				mem8[stack + frame.slen] = a1
				addr.near @a0, _tbl_slen2
				a1 = mem8[a0 + tmp1]
				mem8[stack + frame.slen + 1] = a1

				// Set is_illegal[0..39] = 7 for MPEG-1
				tmp0 = sv_si
				tmp0 += _SI_IS_ILLEGAL
				sv_idx = 0
				tmp1 = 7
				while sv_idx <u 40 do
					mem8[tmp0 + sv_idx] = tmp1
					sv_idx += 1
				end

				tmp0 = mem64[stack + frame.is_short]
				if tmp0 ~= 0 then
					// Short or Mixed block
					tmp1 = mem64[stack + frame.is_mixed]
					if tmp1 ~= 0 then
						// Mixed: scf_l[ch][0..7] with slen1
						a0 = mem64[stack + frame.ch_i]
						tmp0 = 24
						a0 *= tmp0
						a0 += _SI_SCF_L
						a0 += sv_si
						mem64[stack + frame.scf_dst] = a0
						sv_idx = 0
						while sv_idx <u 8 do
							a0 = sv_br
							a1 = mem8[stack + frame.slen]
							invoke _br_read_bits
							tmp0 = mem64[stack + frame.scf_dst]
							mem8[tmp0 + sv_idx] = res
							sv_idx += 1
						end
						// scf_s[ch][3..11][0..2]: 3..5 with slen1, 6..11 with slen2
						sv_idx = 3
					else
						// Pure short: scf_s[ch][0..11][0..2]: 0..5 with slen1, 6..11 with slen2
						sv_idx = 0
					end
					a0 = mem64[stack + frame.ch_i]
					tmp0 = 40
					a0 *= tmp0
					a0 += _SI_SCF_S
					a0 += sv_si
					mem64[stack + frame.scf_dst] = a0

					while sv_idx <u 12 do
						sv_cnt = 0
						while sv_cnt <u 3 do
							a0 = sv_br
							if sv_idx <u 6 then
								a1 = mem8[stack + frame.slen]
							else
								a1 = mem8[stack + frame.slen + 1]
							end
							invoke _br_read_bits
							tmp0 = sv_idx
							tmp1 = 3
							tmp0 *= tmp1
							tmp0 += sv_cnt
							tmp1 = mem64[stack + frame.scf_dst]
							mem8[tmp1 + tmp0] = res
							sv_cnt += 1
						end
						sv_idx += 1
					end
					// Zero sfb 12
					tmp1 = mem64[stack + frame.scf_dst]
					tmp0 = 0
					mem8[tmp1 + 36] = tmp0
					mem8[tmp1 + 37] = tmp0
					mem8[tmp1 + 38] = tmp0
				else
					// Long block: 4 scfsi groups: 0..5 (slen1), 6..10 (slen1), 11..15 (slen2), 16..20 (slen2)
					a0 = mem64[stack + frame.ch_i]
					tmp0 = 24
					a0 *= tmp0
					a0 += _SI_SCF_L
					a0 += sv_si
					mem64[stack + frame.scf_dst] = a0

					// Group 0: 0..5
					tmp0 = mem64[stack + frame.gr_i]
					tmp1 = mem64[stack + frame.ch_i]
					tmp1 <<= 2
					tmp1 += _SI_SCFSI
					a0 = mem8[sv_si + tmp1]
					if tmp0 == 0 then
						a0 = 0
					end
					if a0 == 0 then
						sv_idx = 0
						while sv_idx <u 6 do
							a0 = sv_br
							a1 = mem8[stack + frame.slen]
							invoke _br_read_bits
							tmp0 = mem64[stack + frame.scf_dst]
							mem8[tmp0 + sv_idx] = res
							sv_idx += 1
						end
					end

					// Group 1: 6..10
					tmp0 = mem64[stack + frame.gr_i]
					tmp1 = mem64[stack + frame.ch_i]
					tmp1 <<= 2
					tmp1 += _SI_SCFSI + 1
					a0 = mem8[sv_si + tmp1]
					if tmp0 == 0 then
						a0 = 0
					end
					if a0 == 0 then
						sv_idx = 6
						while sv_idx <u 11 do
							a0 = sv_br
							a1 = mem8[stack + frame.slen]
							invoke _br_read_bits
							tmp0 = mem64[stack + frame.scf_dst]
							mem8[tmp0 + sv_idx] = res
							sv_idx += 1
						end
					end

					// Group 2: 11..15
					tmp0 = mem64[stack + frame.gr_i]
					tmp1 = mem64[stack + frame.ch_i]
					tmp1 <<= 2
					tmp1 += _SI_SCFSI + 2
					a0 = mem8[sv_si + tmp1]
					if tmp0 == 0 then
						a0 = 0
					end
					if a0 == 0 then
						sv_idx = 11
						while sv_idx <u 16 do
							a0 = sv_br
							a1 = mem8[stack + frame.slen + 1]
							invoke _br_read_bits
							tmp0 = mem64[stack + frame.scf_dst]
							mem8[tmp0 + sv_idx] = res
							sv_idx += 1
						end
					end

					// Group 3: 16..20
					tmp0 = mem64[stack + frame.gr_i]
					tmp1 = mem64[stack + frame.ch_i]
					tmp1 <<= 2
					tmp1 += _SI_SCFSI + 3
					a0 = mem8[sv_si + tmp1]
					if tmp0 == 0 then
						a0 = 0
					end
					if a0 == 0 then
						sv_idx = 16
						while sv_idx <u 21 do
							a0 = sv_br
							a1 = mem8[stack + frame.slen + 1]
							invoke _br_read_bits
							tmp0 = mem64[stack + frame.scf_dst]
							mem8[tmp0 + sv_idx] = res
							sv_idx += 1
						end
					end
					tmp0 = mem64[stack + frame.scf_dst]
					tmp1 = 0
					mem8[tmp0 + 21] = tmp1
				end
			else
				// ---- MPEG-2 / 2.5 (LSF) Scalefactors ----
				// Zero is_illegal[0..39] before decoding so stale bytes never trigger spurious IS
				tmp0 = sv_si
				tmp0 += _SI_IS_ILLEGAL
				sv_idx = 0
				tmp1 = 0
				while sv_idx <u 40 do
					mem8[tmp0 + sv_idx] = tmp1
					sv_idx += 1
				end
				// Check if intensity stereo on ch1: mode==1 && (mode_ext&1)!=0 && ch==1
				tmp0 = mem32[sv_si + _SI_HDR_MODE]
				tmp1 = mem32[sv_si + _SI_HDR_MODE_EXT]
				tmp1 &= 1
				a0 = mem64[stack + frame.ch_i]
				sv_cnt = 0 // is_ist_ch1
				if tmp0 == 1 then
					if tmp1 ~= 0 then
						if a0 == 1 then
							sv_cnt = 1
						end
					end
				end

				sv_idx = mem16[sv_gr_p + _GR_SCF_COMPRESS]
				if sv_cnt == 0 then
					// Non-intensity MPEG-2: 3 ranges: <400 (tab 0), <500 (tab 1), >=500 (tab 2, preflag=1)
					if sv_idx <u 400 then
						// slen0 = (sfc>>4)/5, slen1 = (sfc>>4)%5, slen2 = (sfc&15)>>2, slen3 = sfc&3
						tmp0 = sv_idx
						tmp0 >>= 4
						a0 = tmp0
						a1 = 5
						invoke _udiv64
						mem8[stack + frame.slen] = res
						tmp1 = res
						a0 = 5
						tmp1 *= a0
						tmp0 = sv_idx
						tmp0 >>= 4
						tmp0 -= tmp1
						mem8[stack + frame.slen + 1] = tmp0
						tmp0 = sv_idx
						tmp0 >>= 2
						tmp0 &= 3
						mem8[stack + frame.slen + 2] = tmp0
						tmp0 = sv_idx
						tmp0 &= 3
						mem8[stack + frame.slen + 3] = tmp0
						tmp0 = 0
						mem8[sv_gr_p + _GR_PREFLAG] = tmp0
						sv_cnt = 0 // table_idx
					elseif sv_idx <u 500 then
						sv_idx -= 400
						tmp0 = sv_idx
						tmp0 >>= 2
						a0 = tmp0
						a1 = 5
						invoke _udiv64
						mem8[stack + frame.slen] = res
						tmp1 = res
						a0 = 5
						tmp1 *= a0
						tmp0 = sv_idx
						tmp0 >>= 2
						tmp0 -= tmp1
						mem8[stack + frame.slen + 1] = tmp0
						tmp0 = sv_idx
						tmp0 &= 3
						mem8[stack + frame.slen + 2] = tmp0
						tmp0 = 0
						mem8[stack + frame.slen + 3] = tmp0
						mem8[sv_gr_p + _GR_PREFLAG] = tmp0
						sv_cnt = 1 // table_idx
					else
						sv_idx -= 500
						a0 = sv_idx
						a1 = 3
						invoke _udiv64
						mem8[stack + frame.slen] = res
						tmp1 = res
						a0 = 3
						tmp1 *= a0
						sv_idx -= tmp1
						mem8[stack + frame.slen + 1] = sv_idx
						tmp0 = 0
						mem8[stack + frame.slen + 2] = tmp0
						mem8[stack + frame.slen + 3] = tmp0
						tmp0 = 1
						mem8[sv_gr_p + _GR_PREFLAG] = tmp0
						sv_cnt = 2 // table_idx
					end
				else
					// Intensity stereo ch1: sfc >>= 1; ranges <180 (tab 3), <244 (tab 4), >=244 (tab 5)
					sv_idx >>= 1
					tmp0 = 0
					mem8[sv_gr_p + _GR_PREFLAG] = tmp0
					if sv_idx <u 180 then
						a0 = sv_idx
						a1 = 36
						invoke _udiv64
						mem8[stack + frame.slen] = res
						tmp1 = res
						a0 = 36
						tmp1 *= a0
						sv_idx -= tmp1
						a0 = sv_idx
						a1 = 6
						invoke _udiv64
						mem8[stack + frame.slen + 1] = res
						tmp1 = res
						a0 = 6
						tmp1 *= a0
						sv_idx -= tmp1
						mem8[stack + frame.slen + 2] = sv_idx
						tmp0 = 0
						mem8[stack + frame.slen + 3] = tmp0
						sv_cnt = 3
					elseif sv_idx <u 244 then
						sv_idx -= 180
						tmp0 = sv_idx
						tmp0 >>= 4
						mem8[stack + frame.slen] = tmp0
						tmp0 = sv_idx
						tmp0 >>= 2
						tmp0 &= 3
						mem8[stack + frame.slen + 1] = tmp0
						tmp0 = sv_idx
						tmp0 &= 3
						mem8[stack + frame.slen + 2] = tmp0
						tmp0 = 0
						mem8[stack + frame.slen + 3] = tmp0
						sv_cnt = 4
					else
						sv_idx -= 244
						a0 = sv_idx
						a1 = 3
						invoke _udiv64
						mem8[stack + frame.slen] = res
						tmp1 = res
						a0 = 3
						tmp1 *= a0
						sv_idx -= tmp1
						mem8[stack + frame.slen + 1] = sv_idx
						tmp0 = 0
						mem8[stack + frame.slen + 2] = tmp0
						mem8[stack + frame.slen + 3] = tmp0
						sv_cnt = 5
					end
				end

				// block_idx: 0=long, 1=short, 2=mixed
				tmp0 = mem64[stack + frame.is_short]
				tmp1 = mem64[stack + frame.is_mixed]
				if tmp0 == 0 then
					a0 = 0
				elseif tmp1 ~= 0 then
					a0 = 2
				else
					a0 = 1
				end

				// Copy 4 partition counts from _tbl_nr_sfb[sv_cnt*12 + a0*4]
				tmp0 = sv_cnt
				tmp1 = 12
				tmp0 *= tmp1
				tmp1 = a0
				tmp1 <<= 2
				tmp0 += tmp1
				addr.near @a1, _tbl_nr_sfb
				a1 += tmp0
				tmp0 = mem32[a1]
				mem32[stack + frame.part_cnt] = tmp0:32

				// Read scalefactors into flat temp or directly into scf_l / scf_s + is_illegal
				tmp0 = sv_si
				tmp0 += _SI_IS_ILLEGAL
				mem64[stack + frame.is_ill_dst] = tmp0

				tmp0 = mem64[stack + frame.is_short]
				if tmp0 == 0 then
					// Long: 21 bands into scf_l[ch][0..20]
					a0 = mem64[stack + frame.ch_i]
					tmp0 = 24
					a0 *= tmp0
					a0 += _SI_SCF_L
					a0 += sv_si
					mem64[stack + frame.scf_dst] = a0
					sv_idx = 0 // flat band index
					tmp0 = 0
					mem64[stack + frame.p_idx] = tmp0
					while tmp0 <u 4 do
						addr_stack @a0, frame.part_cnt
						sv_cnt = mem8[a0 + tmp0]
						addr_stack @a0, frame.slen
						a1 = mem8[a0 + tmp0]
						mem64[stack + frame.w_i] = a1 // bits for this partition
						// illegal = (1 << bits) - 1
						tmp1 = 1
						while a1 >u 0 do
							tmp1 <<= 1
							a1 -= 1
						end
						tmp1 -= 1
						mem64[stack + frame.sfb_i] = tmp1 // illegal_val
						while sv_cnt >u 0 do
							a0 = sv_br
							a1 = mem64[stack + frame.w_i]
							invoke _br_read_bits
							if sv_idx <u 21 then
								tmp0 = mem64[stack + frame.scf_dst]
								mem8[tmp0 + sv_idx] = res
								tmp1 = mem64[stack + frame.ch_i]
								if tmp1 == 1 then
									tmp0 = mem64[stack + frame.is_ill_dst]
									a0 = mem64[stack + frame.sfb_i]
									mem8[tmp0 + sv_idx] = a0
								end
							end
							sv_idx += 1
							sv_cnt -= 1
						end
						tmp0 = mem64[stack + frame.p_idx]
						tmp0 += 1
						mem64[stack + frame.p_idx] = tmp0
					end
					tmp0 = mem64[stack + frame.scf_dst]
					tmp1 = 0
					mem8[tmp0 + 21] = tmp1
				else
					// Short (36 values) or Mixed (6 long + 30 short = 36? wait: mixed has 6 long + 27 short = 33!)
					a0 = mem64[stack + frame.ch_i]
					tmp0 = 40
					a0 *= tmp0
					a0 += _SI_SCF_S
					a0 += sv_si
					mem64[stack + frame.scf_dst] = a0

					sv_idx = 0
					tmp0 = 0
					mem64[stack + frame.p_idx] = tmp0
					while tmp0 <u 4 do
						addr_stack @a0, frame.part_cnt
						sv_cnt = mem8[a0 + tmp0]
						addr_stack @a0, frame.slen
						a1 = mem8[a0 + tmp0]
						mem64[stack + frame.w_i] = a1
						tmp1 = 1
						while a1 >u 0 do
							tmp1 <<= 1
							a1 -= 1
						end
						tmp1 -= 1
						mem64[stack + frame.sfb_i] = tmp1
						while sv_cnt >u 0 do
							a0 = sv_br
							a1 = mem64[stack + frame.w_i]
							invoke _br_read_bits
							a2 = res
							tmp0 = mem64[stack + frame.is_mixed]
							if tmp0 ~= 0 then
								if sv_idx <u 6 then
									tmp1 = mem64[stack + frame.ch_i]
									a0 = 24
									tmp1 *= a0
									tmp1 += _SI_SCF_L
									tmp1 += sv_si
									mem8[tmp1 + sv_idx] = a2
								else
									// sfb 3..11 -> offset (sv_idx - 6) + 9 in scf_s
									tmp1 = sv_idx
									tmp1 += 3
									if tmp1 <u 36 then
										a0 = mem64[stack + frame.scf_dst]
										mem8[a0 + tmp1] = a2
									end
								end
							else
								if sv_idx <u 36 then
									a0 = mem64[stack + frame.scf_dst]
									mem8[a0 + sv_idx] = a2
								end
							end
							tmp1 = mem64[stack + frame.ch_i]
							if tmp1 == 1 then
								if sv_idx <u 39 then
									tmp0 = mem64[stack + frame.is_ill_dst]
									a0 = mem64[stack + frame.sfb_i]
									mem8[tmp0 + sv_idx] = a0
								end
							end
							sv_idx += 1
							sv_cnt -= 1
						end
						tmp0 = mem64[stack + frame.p_idx]
						tmp0 += 1
						mem64[stack + frame.p_idx] = tmp0
					end
					tmp0 = mem64[stack + frame.scf_dst]
					tmp1 = 0
					mem8[tmp0 + 36] = tmp1
					mem8[tmp0 + 37] = tmp1
					mem8[tmp0 + 38] = tmp1
				end
			end
		end
		ret
	end

// ---- 6. Complete ISO Huffman Decoder (All 32 Big-Values Tables + Count1 A & B) ----

// _decode_huffman(arg0=scratch, arg1=gr, arg2=chan)
// Decodes quantized spectral integers into _SCR_IS_BUF[0..575], sets _GR_RZERO,
// and advances bit reader to _BR_GR_END.
align 16
_decode_huffman:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_scr @ abi.s0, sv_br @ abi.s1, sv_gr_p @ abi.s2, sv_idx @ abi.s3, sv_end @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_buf: u64, reg1: u64, reg2: u64, big_end: u64, linb: u64, val_x: u64, val_y: u64, cb_ptr: u64, leaf_v: u64, q_idx: u64), align 16
			sv_scr = a0
			movi @sv_br, _SCR_SIDE_INFO + _SI_BR
			sv_br += sv_scr

			// sv_gr_p = si + _SI_GR_BASE + (gr*2 + ch)*_SI_GR_SIZE
			tmp0 = a1
			tmp0 <<= 1
			tmp0 += a2
			tmp1 = _SI_GR_SIZE
			tmp0 *= tmp1
			movi @tmp1, _SCR_SIDE_INFO + _SI_GR_BASE
			tmp0 += tmp1
			sv_gr_p = sv_scr
			sv_gr_p += tmp0

			movi @tmp0, _SCR_IS_BUF
			tmp0 += sv_scr
			mem64[stack + frame.is_buf] = tmp0

			// Compute region1_start and region2_start
			tmp0 = mem8[sv_gr_p + _GR_WIN_SWITCH]
			tmp1 = mem8[sv_gr_p + _GR_BLOCK_TYPE]
			a0 = mem8[sv_gr_p + _GR_MIXED_BLOCK]
			if tmp0 ~= 0 then
				if tmp1 == 2 then
					if a0 == 0 then
						// Pure short block: region1 = 36 (3 * sfb_s[3] = 36; 54 for 8kHz)
						movi @tmp0, _SCR_SIDE_INFO
						tmp0 += sv_scr
						tmp0 = mem32[tmp0 + _SI_HDR_SR_IDX]
						if tmp0 == 8 then
							a1 = 54
						else
							a1 = 36
						end
						mem64[stack + frame.reg1] = a1
						a1 = 576
						mem64[stack + frame.reg2] = a1
						goto .regions_done
					end
				end
				// Mixed or start/stop with window_switching_flag == 1
				movi @tmp0, _SCR_SIDE_INFO
				tmp0 += sv_scr
				tmp0 = mem32[tmp0 + _SI_HDR_SR_IDX]
				tmp1 = 23
				tmp0 *= tmp1
				tmp1 = mem8[sv_gr_p + _GR_REG0_CNT]
				tmp1 += 1
				if tmp1 >u 22 then
					tmp1 = 22
				end
				tmp0 += tmp1
				tmp0 <<= 1
				addr.near @a0, _tbl_sfb_long
				a1 = mem16[a0 + tmp0]
				mem64[stack + frame.reg1] = a1
				a1 = 576
				mem64[stack + frame.reg2] = a1
			else
				// Normal long block
				movi @tmp0, _SCR_SIDE_INFO
				tmp0 += sv_scr
				tmp0 = mem32[tmp0 + _SI_HDR_SR_IDX]
				tmp1 = 23
				tmp0 *= tmp1
				a0 = mem8[sv_gr_p + _GR_REG0_CNT]
				tmp1 = a0
				tmp1 += 1
				if tmp1 >u 22 then
					tmp1 = 22
				end
				tmp1 += tmp0
				tmp1 <<= 1
				addr.near @a1, _tbl_sfb_long
				a2 = mem16[a1 + tmp1]
				mem64[stack + frame.reg1] = a2

				tmp1 = mem8[sv_gr_p + _GR_REG1_CNT]
				tmp1 += a0
				tmp1 += 2
				if tmp1 >u 22 then
					tmp1 = 22
				end
				tmp1 += tmp0
				tmp1 <<= 1
				a2 = mem16[a1 + tmp1]
				mem64[stack + frame.reg2] = a2
			end
			.regions_done:

			tmp0 = mem16[sv_gr_p + _GR_BIG_VALUES]
			tmp0 <<= 1
			if tmp0 >u 576 then
				tmp0 = 576
			end
			mem64[stack + frame.big_end] = tmp0

			sv_end = mem64[sv_br + _BR_GR_END]
			sv_idx = 0

			// ---- Big Values Loop ----
			tmp0 = mem64[stack + frame.big_end]
			while sv_idx <u tmp0 do
				tmp1 = mem64[sv_br + _BR_POS]
				if tmp1 >=u sv_end then
					break
				end

				// Select table based on region
				a0 = mem64[stack + frame.reg1]
				a1 = mem64[stack + frame.reg2]
				if sv_idx <u a0 then
					tmp1 = mem8[sv_gr_p + _GR_TAB_SEL]
				elseif sv_idx <u a1 then
					tmp1 = mem8[sv_gr_p + _GR_TAB_SEL + 1]
				else
					tmp1 = mem8[sv_gr_p + _GR_TAB_SEL + 2]
				end

				if tmp1 == 0 then
					tmp0 = 0
					mem64[stack + frame.val_x] = tmp0
					mem64[stack + frame.val_y] = tmp0
				elseif tmp1 == 4 then
					tmp0 = 0
					mem64[stack + frame.val_x] = tmp0
					mem64[stack + frame.val_y] = tmp0
				elseif tmp1 == 14 then
					tmp0 = 0
					mem64[stack + frame.val_x] = tmp0
					mem64[stack + frame.val_y] = tmp0
				else
					// Lookup linbits and codebook pointer
					addr.near @a0, _tbl_huff_linbits
					a1 = mem8[a0 + tmp1]
					mem64[stack + frame.linb] = a1

					addr.near @a0, _tbl_huff_index
					tmp1 <<= 1
					a1 = mem16[a0 + tmp1]
					a1 <<= 1
					addr.near @a0, _tbl_huff_tabs
					a0 += a1
					mem64[stack + frame.cb_ptr] = a0

					// Multi-level LUT decode (root width = 5)
					a0 = sv_br
					a1 = 5
					invoke _br_peek_bits
					tmp0 = mem64[stack + frame.cb_ptr]
					res <<= 1
					tmp1 = smem16[tmp0 + res]
					a2 = 5 // current w

					while tmp1 <s 0 do
						// Advance bit_pos by w
						a0 = mem64[sv_br + _BR_POS]
						a0 += a2
						mem64[sv_br + _BR_POS] = a0
						// new w = leaf & 7; sub_off = -(leaf >> 3)
						a2 = tmp1
						a2 &= 7
						tmp1 >>>= 3
						a0 = 0
						a0 -= tmp1
						mem64[stack + frame.leaf_v] = a0
						mem64[stack + frame.q_idx] = a2

						a0 = sv_br
						a1 = a2
						invoke _br_peek_bits
						tmp1 = mem64[stack + frame.leaf_v]
						tmp1 += res
						tmp1 <<= 1
						tmp0 = mem64[stack + frame.cb_ptr]
						tmp1 = smem16[tmp0 + tmp1]
						a2 = mem64[stack + frame.q_idx]
					end

					// Terminal leaf: bits = leaf >> 8, x = leaf & 0xF, y = (leaf >> 4) & 0xF
					mem64[stack + frame.leaf_v] = tmp1
					tmp0 = tmp1
					tmp0 >>= 8
					a0 = mem64[sv_br + _BR_POS]
					a0 += tmp0
					mem64[sv_br + _BR_POS] = a0

					a0 = tmp1
					a0 &= 15
					mem64[stack + frame.val_x] = a0
					a1 = tmp1
					a1 >>= 4
					a1 &= 15
					mem64[stack + frame.val_y] = a1

					// Linbits & sign for x
					a0 = mem64[stack + frame.val_x]
					if a0 == 15 then
						a1 = mem64[stack + frame.linb]
						if a1 >u 0 then
							a0 = sv_br
							invoke _br_read_bits
							tmp0 = mem64[stack + frame.val_x]
							tmp0 += res
							mem64[stack + frame.val_x] = tmp0
						end
					end
					a0 = mem64[stack + frame.val_x]
					if a0 ~= 0 then
						a0 = sv_br
						a1 = 1
						invoke _br_read_bits
						if res ~= 0 then
							tmp0 = 0
							tmp1 = mem64[stack + frame.val_x]
							tmp0 -= tmp1
							mem64[stack + frame.val_x] = tmp0
						end
					end

					// Linbits & sign for y
					a0 = mem64[stack + frame.val_y]
					if a0 == 15 then
						a1 = mem64[stack + frame.linb]
						if a1 >u 0 then
							a0 = sv_br
							invoke _br_read_bits
							tmp0 = mem64[stack + frame.val_y]
							tmp0 += res
							mem64[stack + frame.val_y] = tmp0
						end
					end
					a0 = mem64[stack + frame.val_y]
					if a0 ~= 0 then
						a0 = sv_br
						a1 = 1
						invoke _br_read_bits
						if res ~= 0 then
							tmp0 = 0
							tmp1 = mem64[stack + frame.val_y]
							tmp0 -= tmp1
							mem64[stack + frame.val_y] = tmp0
						end
					end
				end

				// Store x, y into is_buf[sv_idx], is_buf[sv_idx + 1]
				tmp0 = mem64[stack + frame.is_buf]
				tmp1 = sv_idx
				tmp1 <<= 2
				a0 = mem64[stack + frame.val_x]
				tmp0 += tmp1
				mem32[tmp0] = a0:32
				a1 = mem64[stack + frame.val_y]
				mem32[tmp0 + 4] = a1:32

				sv_idx += 2
				tmp0 = mem64[stack + frame.big_end]
			end

			// ---- Count1 Quad Loop ----
			while sv_idx <=u 572 do
				tmp0 = mem64[sv_br + _BR_POS]
				if tmp0 >=u sv_end then
					break
				end

				tmp1 = mem8[sv_gr_p + _GR_COUNT1_TAB]
				if tmp1 == 0 then
					addr.near @a0, _tbl_huff_tab32
				else
					addr.near @a0, _tbl_huff_tab33
				end
				mem64[stack + frame.cb_ptr] = a0

				// Peek 4 bits
				a0 = sv_br
				a1 = 4
				invoke _br_peek_bits
				tmp0 = mem64[stack + frame.cb_ptr]
				tmp1 = mem8[tmp0 + res]
				a0 = tmp1
				a0 &= 8
				if a0 == 0 then
					// Secondary lookup: idx = (leaf >> 3) + next (leaf & 3) bits
					a1 = tmp1
					a1 &= 3
					tmp1 >>= 3
					mem64[stack + frame.leaf_v] = tmp1
					a0 = sv_br
					a1 += 4
					mem64[stack + frame.q_idx] = a1
					invoke _br_peek_bits
					// Extract bottom (q_idx - 4) bits
					a1 = mem64[stack + frame.q_idx]
					a1 -= 4
					tmp0 = 1
					while a1 >u 0 do
						tmp0 <<= 1
						a1 -= 1
					end
					tmp0 -= 1
					res &= tmp0
					tmp0 = mem64[stack + frame.leaf_v]
					res += tmp0
					tmp0 = mem64[stack + frame.cb_ptr]
					tmp1 = mem8[tmp0 + res]
				end

				// Advance bit_pos by (leaf & 7)
				mem64[stack + frame.leaf_v] = tmp1
				tmp0 = tmp1
				tmp0 &= 7
				a0 = mem64[sv_br + _BR_POS]
				a0 += tmp0
				if a0 >u sv_end then
					// Quad overran part2_3_length — stop cleanly
					break
				end
				mem64[sv_br + _BR_POS] = a0

				// Decode 4 quad elements v, w, x, y (bits 7, 6, 5, 4 of leaf)
				tmp0 = 0
				mem64[stack + frame.q_idx] = tmp0
				while tmp0 <u 4 do
					tmp1 = mem64[stack + frame.leaf_v]
					a0 = 7
					a0 -= tmp0
					while a0 >u 0 do
						tmp1 >>= 1
						a0 -= 1
					end
					tmp1 &= 1
					if tmp1 ~= 0 then
						a0 = sv_br
						a1 = 1
						invoke _br_read_bits
						if res ~= 0 then
							tmp1 = -1
						else
							tmp1 = 1
						end
					end
					a0 = mem64[stack + frame.is_buf]
					a1 = sv_idx
					tmp0 = mem64[stack + frame.q_idx]
					a1 += tmp0
					a1 <<= 2
					mem32[a0 + a1] = tmp1:32

					tmp0 = mem64[stack + frame.q_idx]
					tmp0 += 1
					mem64[stack + frame.q_idx] = tmp0
				end
				sv_idx += 4
			end

			// Record rzero and zero-fill remaining bins [sv_idx..575]
			mem16[sv_gr_p + _GR_RZERO] = sv_idx
			tmp0 = mem64[stack + frame.is_buf]
			tmp1 = 0
			while sv_idx <u 576 do
				a0 = sv_idx
				a0 <<= 2
				mem32[tmp0 + a0] = tmp1:32
				sv_idx += 1
			end

			// Strictly set bit_pos = gr_end
			mem64[sv_br + _BR_POS] = sv_end
		end
		ret
	end

// ---- 7. Requantization ----

// _requantize(arg0=scratch, arg1=gr, arg2=chan)
// Reads _SCR_IS_BUF[0..575], writes _SCR_XR_BUF[ch*576 .. ch*576+575] as f32.
align 16
_requantize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_scr @ abi.s0, sv_gr_p @ abi.s1, sv_idx @ abi.s2, sv_xr @ abi.s3, sv_is @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ch_i: u64, sr_idx: u64, is_short: u64, is_mixed: u64, gg_base: u64, scf_sh: u64, preflag: u64, sfb: u64, win: u64, sfb_rem: u64, sfb_w: u64, sf_val: u64, sub_g: u64, mag: u64, neg_f: u64, q_exp: u64), align 16
			sv_scr = a0
			mem64[stack + frame.ch_i] = a2

			tmp0 = a1
			tmp0 <<= 1
			tmp0 += a2
			tmp1 = _SI_GR_SIZE
			tmp0 *= tmp1
			movi @tmp1, _SCR_SIDE_INFO + _SI_GR_BASE
			tmp0 += tmp1
			sv_gr_p = sv_scr
			sv_gr_p += tmp0

			movi @tmp0, _SCR_SIDE_INFO

			tmp0 += sv_scr

			tmp0 = mem32[tmp0 + _SI_HDR_SR_IDX]
			mem64[stack + frame.sr_idx] = tmp0

			// gg_base = global_gain - 210 (signed i64)
			tmp0 = mem16[sv_gr_p + _GR_GLOBAL_GAIN]
			tmp0 -= 210
			mem64[stack + frame.gg_base] = tmp0

			// scf_sh = 2 << scalefac_scale  (2 if 0, 4 if 1)
			tmp0 = mem8[sv_gr_p + _GR_SCF_SCALE]
			tmp1 = 2
			if tmp0 ~= 0 then
				tmp1 = 4
			end
			mem64[stack + frame.scf_sh] = tmp1

			tmp0 = mem8[sv_gr_p + _GR_PREFLAG]
			mem64[stack + frame.preflag] = tmp0

			tmp0 = mem8[sv_gr_p + _GR_WIN_SWITCH]
			tmp1 = mem8[sv_gr_p + _GR_BLOCK_TYPE]
			a0 = mem8[sv_gr_p + _GR_MIXED_BLOCK]
			if tmp0 ~= 0 then
				if tmp1 == 2 then
					tmp0 = 1
				else
					tmp0 = 0
				end
			else
				tmp0 = 0
			end
			mem64[stack + frame.is_short] = tmp0
			mem64[stack + frame.is_mixed] = a0

			movi @sv_is, _SCR_IS_BUF
			sv_is += sv_scr
			movi @sv_xr, _SCR_XR_BUF
			sv_xr += sv_scr
			if a2 == 1 then
				sv_xr += 2304 // 576 * 4
			end

			// Track sfb & window as we iterate sv_idx = 0..575
			sv_idx = 0
			tmp0 = 0
			mem64[stack + frame.sfb] = tmp0
			mem64[stack + frame.win] = tmp0
			mem64[stack + frame.sfb_rem] = tmp0

			while sv_idx <u 576 do
				// Determine whether current bin is in long or short part
				tmp0 = mem64[stack + frame.is_short]
				tmp1 = mem64[stack + frame.is_mixed]
				a0 = 0 // cur_is_short
				if tmp0 ~= 0 then
					if tmp1 == 0 then
						a0 = 1
					elseif sv_idx >=u 36 then
						a0 = 1
					end
				end

				// Advance sfb / win when sfb_rem == 0
				tmp0 = mem64[stack + frame.sfb_rem]
				if tmp0 == 0 then
					if a0 == 0 then
						// Long band
						if sv_idx == 0 then
							tmp1 = 0
						else
							tmp1 = mem64[stack + frame.sfb]
							tmp1 += 1
						end
						if tmp1 >u 21 then
							tmp1 = 21
						end
						mem64[stack + frame.sfb] = tmp1
						// width = sfb_long[sr][sfb+1] - sfb_long[sr][sfb]
						a1 = mem64[stack + frame.sr_idx]
						tmp0 = 23
						a1 *= tmp0
						a1 += tmp1
						a1 <<= 1
						addr.near @a2, _tbl_sfb_long
						a2 += a1
						tmp0 = mem16[a2 + 2]
						a1 = mem16[a2]
						tmp0 -= a1
						mem64[stack + frame.sfb_rem] = tmp0
						// sf_val = scf_l[ch][sfb] + preflag * pretab[sfb]
						a1 = mem64[stack + frame.ch_i]
						tmp0 = 24
						a1 *= tmp0
						movi @a2, _SCR_SIDE_INFO + _SI_SCF_L
						a1 += a2
						a1 += tmp1
						tmp0 = mem8[sv_scr + a1]
						a2 = mem64[stack + frame.preflag]
						if a2 ~= 0 then
							addr.near @a1, _tbl_pretab
							a2 = mem8[a1 + tmp1]
							tmp0 += a2
						end
						mem64[stack + frame.sf_val] = tmp0
						tmp0 = 0
						mem64[stack + frame.sub_g] = tmp0
					else
						// Short band (pre-reordered: for each sfb, win=0..2, width samples each)
						if sv_idx == 0 then
							tmp1 = 0
							a1 = 0
						elseif sv_idx == 36 then
							// Mixed transition at bin 36 -> sfb=3, win=0
							tmp0 = mem64[stack + frame.is_mixed]
							if tmp0 ~= 0 then
								tmp1 = 3
								a1 = 0
							else
								a1 = mem64[stack + frame.win]
								a1 += 1
								tmp1 = mem64[stack + frame.sfb]
								if a1 >=u 3 then
									a1 = 0
									tmp1 += 1
								end
							end
						else
							a1 = mem64[stack + frame.win]
							a1 += 1
							tmp1 = mem64[stack + frame.sfb]
							if a1 >=u 3 then
								a1 = 0
								tmp1 += 1
							end
						end
						if tmp1 >u 12 then
							tmp1 = 12
						end
						mem64[stack + frame.sfb] = tmp1
						mem64[stack + frame.win] = a1

						// width = sfb_short[sr][sfb+1] - sfb_short[sr][sfb]
						a2 = mem64[stack + frame.sr_idx]
						tmp0 = 14
						a2 *= tmp0
						a2 += tmp1
						a2 <<= 1
						addr.near @tmp0, _tbl_sfb_short
						tmp0 += a2
						a0 = mem16[tmp0 + 2]
						a2 = mem16[tmp0]
						a0 -= a2
						mem64[stack + frame.sfb_rem] = a0

						// sf_val = scf_s[ch][sfb*3 + win]
						a2 = mem64[stack + frame.ch_i]
						tmp0 = 40
						a2 *= tmp0
						movi @tmp0, _SCR_SIDE_INFO + _SI_SCF_S
						a2 += tmp0
						tmp0 = tmp1
						tmp0 += tmp1
						tmp0 += tmp1
						tmp0 += a1
						a2 += tmp0
						tmp0 = mem8[sv_scr + a2]
						mem64[stack + frame.sf_val] = tmp0

						// sub_g = subblock_gain[win]
						tmp0 = sv_gr_p
						tmp0 += _GR_SUB_GAIN
						tmp0 = mem8[tmp0 + a1]
						mem64[stack + frame.sub_g] = tmp0
					end
				end

				// Decrement sfb_rem
				tmp0 = mem64[stack + frame.sfb_rem]
				tmp0 -= 1
				mem64[stack + frame.sfb_rem] = tmp0

				// Read is[sv_idx]
				tmp0 = sv_idx
				tmp0 <<= 2
				a0 = smem32[sv_is + tmp0]
				if a0 == 0 then
					tmp1 = 0
					mem32[sv_xr + tmp0] = tmp1:32
				else
					// Separate sign & magnitude
					if a0 <s 0 then
						tmp1 = 1
						mem64[stack + frame.neg_f] = tmp1
						tmp1 = 0
						tmp1 -= a0
						mem64[stack + frame.mag] = tmp1
					else
						tmp1 = 0
						mem64[stack + frame.neg_f] = tmp1
						mem64[stack + frame.mag] = a0
					end

					// Q = gg_base - 8*sub_g - scf_sh*sf_val
					tmp0 = mem64[stack + frame.gg_base]
					tmp1 = mem64[stack + frame.sub_g]
					tmp1 <<= 3
					tmp0 -= tmp1
					tmp1 = mem64[stack + frame.sf_val]
					a1 = mem64[stack + frame.scf_sh]
					tmp1 *= a1
					tmp0 -= tmp1
					mem64[stack + frame.q_exp] = tmp0

					// Get mag^(4/3) as f32 bit pattern in a2
					a0 = mem64[stack + frame.mag]
					if a0 <u 1024 then
						a0 <<= 2
						movi @a1, _SCR_POW43
						a1 += sv_scr
						a2 = mem32[a1 + a0]
					else
						invoke fb.from_u64
						mem64[stack + frame.mag] = res
						a0 := res
						invoke fb.cbrt
						a1 = res
						a0 = mem64[stack + frame.mag]
						invoke fb.mul
						a0 := res
						invoke fb.to_f32
						a2 = res
					end

					// Compute 2^(Q/4) = 2^(Q>>>2) * pow2_frac[Q & 3]
					tmp0 = mem64[stack + frame.q_exp]
					tmp1 = tmp0
					tmp1 >>>= 2
					tmp1 += 127
					if tmp1 <=s 0 then
						a2 = 0
					else
						if tmp1 >s 254 then
							tmp1 = 254
						end
						tmp1 <<= 23 // f32 bits of 2^(Q>>>2)
						tmp0 &= 3
						tmp0 <<= 2
						addr.near @a0, _tbl_pow2_frac
						a1 = mem32[a0 + tmp0] // f32 bits of 2^((Q&3)/4)

						if_arch aarch64
							fmov s0, @a2:32
							fmov s1, @tmp1:32
							fmov s2, @a1:32
							fmul s1, s1, s2
							fmul s0, s0, s1
							fmov @a2:32, s0
						elseif_arch x86_64
							movd xmm0, @a2:32
							movd xmm1, @tmp1:32
							movd xmm2, @a1:32
							mulss xmm1, xmm2
							mulss xmm0, xmm1
							movd @a2:32, xmm0
						end
					end

					// Apply sign
					tmp0 = mem64[stack + frame.neg_f]
					if tmp0 ~= 0 then
						movi @tmp1, _F32_SIGN_BIT
						a2 ^= tmp1
					end

					tmp0 = sv_idx
					tmp0 <<= 2
					mem32[sv_xr + tmp0] = a2:32
				end

				sv_idx += 1
			end
		end
		ret
	end

// ---- 8. Joint Stereo (Mid-Side & MPEG-1/MPEG-2 Intensity Stereo) ----

// _apply_stereo(arg0=scratch, arg1=gr)
align 16
_apply_stereo:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_scr @ abi.s0, sv_xl @ abi.s1, sv_xr @ abi.s2, sv_idx @ abi.s3, sv_gr0 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mode_ext: u64, ver: u64, sr_idx: u64, rzero1: u64, is_short: u64, is_mixed: u64, m2_sh: u64, sfb: u64, win: u64, sfb_rem: u64, kl_bits: u64, kr_bits: u64, is_band_active: u64), align 16
			sv_scr = a0
			// Check mode == 1 (joint stereo) and channels == 2
			movi @tmp0, _SCR_SIDE_INFO
			tmp0 += sv_scr
			tmp0 = mem32[tmp0 + _SI_HDR_MODE]
			if tmp0 ~= 1 then
				goto .done
			end
			movi @tmp0, _SCR_SIDE_INFO
			tmp0 += sv_scr
			tmp0 = mem32[tmp0 + _SI_HDR_CHANNELS]
			if tmp0 ~= 2 then
				goto .done
			end
			movi @tmp0, _SCR_SIDE_INFO
			tmp0 += sv_scr
			tmp0 = mem32[tmp0 + _SI_HDR_MODE_EXT]
			if tmp0 == 0 then
				goto .done
			end
			mem64[stack + frame.mode_ext] = tmp0

			movi @tmp0, _SCR_SIDE_INFO

			tmp0 += sv_scr

			tmp0 = mem32[tmp0 + _SI_HDR_VER]
			mem64[stack + frame.ver] = tmp0
			movi @tmp0, _SCR_SIDE_INFO
			tmp0 += sv_scr
			tmp0 = mem32[tmp0 + _SI_HDR_SR_IDX]
			mem64[stack + frame.sr_idx] = tmp0

			// sv_gr0 = si + _SI_GR_BASE + (gr*2)*_SI_GR_SIZE
			tmp0 = a1
			tmp0 <<= 1
			tmp1 = _SI_GR_SIZE
			tmp0 *= tmp1
			movi @tmp1, _SCR_SIDE_INFO + _SI_GR_BASE
			tmp0 += tmp1
			sv_gr0 = sv_scr
			sv_gr0 += tmp0

			// rzero of ch1 (gr1 = sv_gr0 + _SI_GR_SIZE)
			tmp0 = mem16[sv_gr0 + _SI_GR_SIZE + _GR_RZERO]
			mem64[stack + frame.rzero1] = tmp0
			tmp0 = mem16[sv_gr0 + _SI_GR_SIZE + _GR_SCF_COMPRESS]
			tmp0 &= 1
			mem64[stack + frame.m2_sh] = tmp0

			movi @sv_xl, _SCR_XR_BUF
			sv_xl += sv_scr
			sv_xr = sv_xl
			sv_xr += 2304

			// Fast path: MS stereo only (mode_ext == 2)
			tmp0 = mem64[stack + frame.mode_ext]
			if tmp0 == 2 then
				movi @tmp1, _F32_INV_SQRT2
				if_arch aarch64
					fmov s2, @tmp1:32
				elseif_arch x86_64
					movd xmm2, @tmp1:32
				end
				sv_idx = 0
				while sv_idx <u 576 do
					tmp0 = sv_idx
					tmp0 <<= 2
					if_arch aarch64
						ldr s0, [@sv_xl, @tmp0]
						ldr s1, [@sv_xr, @tmp0]
						fadd s3, s0, s1
						fsub s4, s0, s1
						fmul s3, s3, s2
						fmul s4, s4, s2
						str s3, [@sv_xl, @tmp0]
						str s4, [@sv_xr, @tmp0]
					elseif_arch x86_64
						mov @a0, @sv_xl
						add @a0, @tmp0
						mov @a1, @sv_xr
						add @a1, @tmp0
						movss xmm0, dword [@a0]
						movss xmm1, dword [@a1]
						movss xmm3, xmm0
						addss xmm3, xmm1
						subss xmm0, xmm1
						mulss xmm3, xmm2
						mulss xmm0, xmm2
						movss dword [@a0], xmm3
						movss dword [@a1], xmm0
					end
					sv_idx += 1
				end
				goto .done
			end

			// Intensity stereo (optionally combined with MS stereo on lower bands)
			tmp0 = mem8[sv_gr0 + _GR_WIN_SWITCH]
			tmp1 = mem8[sv_gr0 + _GR_BLOCK_TYPE]
			a0 = mem8[sv_gr0 + _GR_MIXED_BLOCK]
			if tmp0 ~= 0 then
				if tmp1 == 2 then
					tmp0 = 1
				else
					tmp0 = 0
				end
			else
				tmp0 = 0
			end
			mem64[stack + frame.is_short] = tmp0
			mem64[stack + frame.is_mixed] = a0

			sv_idx = 0
			tmp0 = 0
			mem64[stack + frame.sfb] = tmp0
			mem64[stack + frame.win] = tmp0
			mem64[stack + frame.sfb_rem] = tmp0
			mem64[stack + frame.is_band_active] = tmp0

			while sv_idx <u 576 do
				tmp0 = mem64[stack + frame.sfb_rem]
				if tmp0 == 0 then
					// Advance band
					tmp0 = mem64[stack + frame.is_short]
					tmp1 = mem64[stack + frame.is_mixed]
					a0 = 0
					if tmp0 ~= 0 then
						if tmp1 == 0 then
							a0 = 1
						elseif sv_idx >=u 36 then
							a0 = 1
						end
					end

					if a0 == 0 then
						if sv_idx == 0 then
							tmp1 = 0
						else
							tmp1 = mem64[stack + frame.sfb]
							tmp1 += 1
						end
						if tmp1 >u 21 then
							tmp1 = 21
						end
						mem64[stack + frame.sfb] = tmp1
						a1 = mem64[stack + frame.sr_idx]
						tmp0 = 23
						a1 *= tmp0
						a1 += tmp1
						a1 <<= 1
						addr.near @a2, _tbl_sfb_long
						a2 += a1
						tmp0 = mem16[a2 + 2]
						a1 = mem16[a2]
						tmp0 -= a1
						mem64[stack + frame.sfb_rem] = tmp0
						// is_pos = scf_l[1][sfb], illegal = is_illegal[sfb]
						movi @a1, _SCR_SIDE_INFO + _SI_SCF_L + 24
						a1 += sv_scr
						a0 = mem8[a1 + tmp1]
						movi @a1, _SCR_SIDE_INFO + _SI_IS_ILLEGAL
						a1 += sv_scr
						a1 = mem8[a1 + tmp1]
					else
						if sv_idx == 0 then
							tmp1 = 0
							a1 = 0
						elseif sv_idx == 36 then
							tmp0 = mem64[stack + frame.is_mixed]
							if tmp0 ~= 0 then
								tmp1 = 3
								a1 = 0
							else
								a1 = mem64[stack + frame.win]
								a1 += 1
								tmp1 = mem64[stack + frame.sfb]
								if a1 >=u 3 then
									a1 = 0
									tmp1 += 1
								end
							end
						else
							a1 = mem64[stack + frame.win]
							a1 += 1
							tmp1 = mem64[stack + frame.sfb]
							if a1 >=u 3 then
								a1 = 0
								tmp1 += 1
							end
						end
						if tmp1 >u 12 then
							tmp1 = 12
						end
						mem64[stack + frame.sfb] = tmp1
						mem64[stack + frame.win] = a1

						a2 = mem64[stack + frame.sr_idx]
						tmp0 = 14
						a2 *= tmp0
						a2 += tmp1
						a2 <<= 1
						addr.near @tmp0, _tbl_sfb_short
						tmp0 += a2
						a0 = mem16[tmp0 + 2]
						a2 = mem16[tmp0]
						a0 -= a2
						mem64[stack + frame.sfb_rem] = a0

						// is_pos = scf_s[1][sfb*3 + win]
						tmp0 = tmp1
						tmp0 += tmp1
						tmp0 += tmp1
						tmp0 += a1
						movi @a2, _SCR_SIDE_INFO + _SI_SCF_S + 40
						a2 += sv_scr
						a0 = mem8[a2 + tmp0]
						movi @a2, _SCR_SIDE_INFO + _SI_IS_ILLEGAL
						a2 += sv_scr
						a1 = mem8[a2 + tmp0]
					end

					// Check if IS applies to this band: sv_idx >= rzero1 && is_pos < illegal
					tmp0 = mem64[stack + frame.rzero1]
					if sv_idx >=u tmp0 then
						if a0 <u a1 then
							tmp1 = 1
							mem64[stack + frame.is_band_active] = tmp1
							tmp0 = mem64[stack + frame.ver]
							if tmp0 == 3 then
								// MPEG-1: lookup _tbl_is_m1_l[a0], _tbl_is_m1_r[a0]
								if a0 >u 6 then
									a0 = 6
								end
								a0 <<= 2
								addr.near @tmp0, _tbl_is_m1_l
								tmp1 = mem32[tmp0 + a0]
								mem64[stack + frame.kl_bits] = tmp1
								addr.near @tmp0, _tbl_is_m1_r
								tmp1 = mem32[tmp0 + a0]
								mem64[stack + frame.kr_bits] = tmp1
							else
								// MPEG-2: k = 2^(-0.25 << m2_sh), ratio = k^((is_pos+1)>>1)
								movi @tmp1, _F32_ONE
								if a0 == 0 then
									mem64[stack + frame.kl_bits] = tmp1
									mem64[stack + frame.kr_bits] = tmp1
								else
									// Q_neg = -(((a0 + 1) >> 1) << m2_sh)
									a1 = a0
									a1 += 1
									a1 >>= 1
									a2 = mem64[stack + frame.m2_sh]
									if a2 ~= 0 then
										a1 <<= 1
									end
									tmp0 = 0
									tmp0 -= a1 // negative quarter-powers of 2
									a1 = tmp0
									a1 >>>= 2
									a1 += 127
									a1 <<= 23
									tmp0 &= 3
									tmp0 <<= 2
									addr.near @a2, _tbl_pow2_frac
									a2 = mem32[a2 + tmp0]
									if_arch aarch64
										fmov s0, @a1:32
										fmov s1, @a2:32
										fmul s0, s0, s1
										fmov @a1:32, s0
									elseif_arch x86_64
										movd xmm0, @a1:32
										movd xmm1, @a2:32
										mulss xmm0, xmm1
										movd @a1:32, xmm0
									end
									// Odd is_pos: kl=ratio, kr=1.0; Even: kl=1.0, kr=ratio
									a0 &= 1
									if a0 ~= 0 then
										mem64[stack + frame.kl_bits] = a1
										mem64[stack + frame.kr_bits] = tmp1
									else
										mem64[stack + frame.kl_bits] = tmp1
										mem64[stack + frame.kr_bits] = a1
									end
								end
							end
						else
							tmp1 = 0
							mem64[stack + frame.is_band_active] = tmp1
						end
					else
						tmp1 = 0
						mem64[stack + frame.is_band_active] = tmp1
					end
				end

				tmp0 = mem64[stack + frame.sfb_rem]
				tmp0 -= 1
				mem64[stack + frame.sfb_rem] = tmp0

				// Apply IS or MS to bin sv_idx
				tmp0 = sv_idx
				tmp0 <<= 2
				a0 = mem64[stack + frame.is_band_active]
				if a0 ~= 0 then
					a1 = mem64[stack + frame.kl_bits]
					a2 = mem64[stack + frame.kr_bits]
					if_arch aarch64
						ldr s0, [@sv_xl, @tmp0]
						fmov s1, @a1:32
						fmov s2, @a2:32
						fmul s3, s0, s1
						fmul s4, s0, s2
						str s3, [@sv_xl, @tmp0]
						str s4, [@sv_xr, @tmp0]
					elseif_arch x86_64
						mov @tmp1, @sv_xl
						add @tmp1, @tmp0
						movss xmm0, dword [@tmp1]
						movd xmm1, @a1:32
						movd xmm2, @a2:32
						movss xmm3, xmm0
						mulss xmm3, xmm1
						mulss xmm0, xmm2
						movss dword [@tmp1], xmm3
						mov @tmp1, @sv_xr
						add @tmp1, @tmp0
						movss dword [@tmp1], xmm0
					end
				else
					a1 = mem64[stack + frame.mode_ext]
					a1 &= 2
					if a1 ~= 0 then
						movi @a2, _F32_INV_SQRT2
						if_arch aarch64
							fmov s2, @a2:32
							ldr s0, [@sv_xl, @tmp0]
							ldr s1, [@sv_xr, @tmp0]
							fadd s3, s0, s1
							fsub s4, s0, s1
							fmul s3, s3, s2
							fmul s4, s4, s2
							str s3, [@sv_xl, @tmp0]
							str s4, [@sv_xr, @tmp0]
						elseif_arch x86_64
							movd xmm2, @a2:32
							mov @a0, @sv_xl
							add @a0, @tmp0
							mov @a1, @sv_xr
							add @a1, @tmp0
							movss xmm0, dword [@a0]
							movss xmm1, dword [@a1]
							movss xmm3, xmm0
							addss xmm3, xmm1
							subss xmm0, xmm1
							mulss xmm3, xmm2
							mulss xmm0, xmm2
							movss dword [@a0], xmm3
							movss dword [@a1], xmm0
						end
					end
				end

				sv_idx += 1
			end
			.done:
		end
		ret
	end

// ---- 9. Short-Block Reordering ----

// _reorder_short(arg0=scratch, arg1=gr, arg2=chan)
align 16
_reorder_short:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_scr @ abi.s0, sv_xr @ abi.s1, sv_dst @ abi.s2, sv_sfb @ abi.s3, sv_src_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sr_idx: u64, start_sfb: u64, sfb_len: u64, sfb_start: u64, w_i: u64, j_i: u64), align 16
			sv_scr = a0
			// Check if block_type == 2
			tmp0 = a1
			tmp0 <<= 1
			tmp0 += a2
			tmp1 = _SI_GR_SIZE
			tmp0 *= tmp1
			movi @tmp1, _SCR_SIDE_INFO + _SI_GR_BASE
			tmp0 += tmp1
			tmp1 = sv_scr
			tmp1 += tmp0

			a0 = mem8[tmp1 + _GR_WIN_SWITCH]
			if a0 == 0 then
				goto .done
			end
			a0 = mem8[tmp1 + _GR_BLOCK_TYPE]
			if a0 ~= 2 then
				goto .done
			end

			a0 = mem8[tmp1 + _GR_MIXED_BLOCK]
			if a0 ~= 0 then
				tmp0 = 3
				sv_src_i = 36
			else
				tmp0 = 0
				sv_src_i = 0
			end
			mem64[stack + frame.start_sfb] = tmp0

			movi @tmp0, _SCR_SIDE_INFO

			tmp0 += sv_scr

			tmp0 = mem32[tmp0 + _SI_HDR_SR_IDX]
			mem64[stack + frame.sr_idx] = tmp0

			movi @sv_xr, _SCR_XR_BUF
			sv_xr += sv_scr
			if a2 == 1 then
				sv_xr += 2304
			end
			movi @sv_dst, _SCR_REORD_BUF
			sv_dst += sv_scr

			// Copy first 36 floats untouched if mixed
			if sv_src_i == 36 then
				a0 = sv_dst
				a1 = sv_xr
				a2 = 144
				invoke _copy_bytes
			end

			// For sfb = start_sfb..12, for win = 0..2, for j = 0..len-1:
			// lin = sfb_start + j; sb = lin / 6; k = lin % 6; dst_idx = sb*18 + win*6 + k
			sv_sfb = mem64[stack + frame.start_sfb]
			while sv_sfb <u 13 do
				tmp0 = mem64[stack + frame.sr_idx]
				tmp1 = 14
				tmp0 *= tmp1
				tmp0 += sv_sfb
				tmp0 <<= 1
				addr.near @a0, _tbl_sfb_short
				a0 += tmp0
				tmp1 = mem16[a0]
				a1 = mem16[a0 + 2]
				a1 -= tmp1
				mem64[stack + frame.sfb_start] = tmp1
				mem64[stack + frame.sfb_len] = a1

				tmp0 = 0
				mem64[stack + frame.w_i] = tmp0
				while tmp0 <u 3 do
					tmp1 = 0
					mem64[stack + frame.j_i] = tmp1
					a2 = mem64[stack + frame.sfb_len]
					while tmp1 <u a2 do
						// lin = sfb_start + j
						a0 = mem64[stack + frame.sfb_start]
						a0 += tmp1
						// sb = lin / 6, k = lin % 6  (lin < 192 -> fast div by 6)
						a1 = a0
						// Use exact: sb = (a0 * 43691) >> 18  (valid for 0..192!)
						tmp0 = 43691
						a1 *= tmp0
						a1 >>= 18
						tmp0 = 6
						tmp0 *= a1
						a0 -= tmp0 // k = lin - sb*6
						// dst_idx = sb*18 + win*6 + k
						tmp0 = 18
						a1 *= tmp0
						tmp0 = mem64[stack + frame.w_i]
						a2 = 6
						tmp0 *= a2
						a1 += tmp0
						a1 += a0
						a1 <<= 2

						tmp0 = sv_src_i
						tmp0 <<= 2
						a0 = mem32[sv_xr + tmp0]
						mem32[sv_dst + a1] = a0:32

						sv_src_i += 1
						tmp1 = mem64[stack + frame.j_i]
						tmp1 += 1
						mem64[stack + frame.j_i] = tmp1
						a2 = mem64[stack + frame.sfb_len]
					end
					tmp0 = mem64[stack + frame.w_i]
					tmp0 += 1
					mem64[stack + frame.w_i] = tmp0
				end
				sv_sfb += 1
			end

			// Copy reordered 576 floats back to sv_xr
			a0 = sv_xr
			a1 = sv_dst
			a2 = 2304
			invoke _copy_bytes
			.done:
		end
		ret
	end

// ---- 10. Anti-Aliasing Butterflies ----

// _antialias(arg0=xr_ptr, arg1=n_boundaries)
align 16
_antialias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_xr @ abi.s0, sv_sb @ abi.s1, sv_cs @ abi.s2, sv_ca @ abi.s3, sv_i @ abi.s4

		if a1 == 0 then
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_xr = a0
			sv_sb = a1
			addr.near @sv_cs, _tbl_aa_cs
			addr.near @sv_ca, _tbl_aa_ca

			while sv_sb >u 0 do
				// Boundary between sv_xr[0..17] and sv_xr[18..35]
				sv_i = 0
				while sv_i <u 8 do
					// bu = 17 - sv_i, bd = 18 + sv_i
					tmp0 = 17
					tmp0 -= sv_i
					tmp0 <<= 2
					tmp1 = 18
					tmp1 += sv_i
					tmp1 <<= 2
					a0 = sv_i
					a0 <<= 2
					if_arch aarch64
						ldr s0, [@sv_xr, @tmp0]  // a = xr[17 - i]
						ldr s1, [@sv_xr, @tmp1]  // b = xr[18 + i]
						ldr s2, [@sv_cs, @a0]    // cs[i]
						ldr s3, [@sv_ca, @a0]    // ca[i]
						fmul s4, s0, s2
						fmul s5, s1, s3
						fsub s4, s4, s5           // a*cs - b*ca
						fmul s1, s1, s2
						fmul s0, s0, s3
						fadd s1, s1, s0           // b*cs + a*ca
						str s4, [@sv_xr, @tmp0]
						str s1, [@sv_xr, @tmp1]
					elseif_arch x86_64
						mov @a1, @sv_xr
						add @a1, @tmp0
						movss xmm0, dword [@a1]
						mov @a2, @sv_xr
						add @a2, @tmp1
						movss xmm1, dword [@a2]
						mov @tmp0, @sv_cs
						add @tmp0, @a0
						movss xmm2, dword [@tmp0]
						mov @tmp1, @sv_ca
						add @tmp1, @a0
						movss xmm3, dword [@tmp1]
						movss xmm4, xmm0
						mulss xmm4, xmm2
						movss xmm5, xmm1
						mulss xmm5, xmm3
						subss xmm4, xmm5
						mulss xmm1, xmm2
						mulss xmm0, xmm3
						addss xmm1, xmm0
						movss dword [@a1], xmm4
						movss dword [@a2], xmm1
					end
					sv_i += 1
				end
				sv_xr += 72 // 18 * 4
				sv_sb -= 1
			end
		end
		ret
	end

// ---- 11. IMDCT (36-point & 3x12-point) + Windowing + Overlap-Add + Frequency Inversion ----

// _imdct_and_ola(arg0=scratch, arg1=gr, arg2=chan)
align 16
_imdct_and_ola:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_scr @ abi.s0, sv_xr @ abi.s1, sv_prev @ abi.s2, sv_sb @ abi.s3, sv_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(btype: u64, mixed: u64, raw: u32[36], win_p: u64, cos_p: u64, k_i: u64, w_i: u64, sb_xr: u64), align 16
			sv_scr = a0

			tmp0 = a1
			tmp0 <<= 1
			tmp0 += a2
			tmp1 = _SI_GR_SIZE
			tmp0 *= tmp1
			movi @tmp1, _SCR_SIDE_INFO + _SI_GR_BASE
			tmp0 += tmp1
			tmp1 = sv_scr
			tmp1 += tmp0

			a0 = mem8[tmp1 + _GR_WIN_SWITCH]
			if a0 ~= 0 then
				a0 = mem8[tmp1 + _GR_BLOCK_TYPE]
				a1 = mem8[tmp1 + _GR_MIXED_BLOCK]
			else
				a0 = 0
				a1 = 0
			end
			mem64[stack + frame.btype] = a0
			mem64[stack + frame.mixed] = a1

			movi @sv_xr, _SCR_XR_BUF
			sv_xr += sv_scr
			movi @sv_prev, _SCR_PREV_BLCK
			sv_prev += sv_scr
			if a2 == 1 then
				sv_xr += 2304
				sv_prev += 2304
			end

			sv_sb = 0
			while sv_sb <u 32 do
				// sb_xr = sv_xr + sv_sb * 72
				tmp0 = sv_sb
				tmp1 = 72
				tmp0 *= tmp1
				tmp1 = sv_xr
				tmp1 += tmp0
				mem64[stack + frame.sb_xr] = tmp1

				// Determine if this subband is short
				a0 = mem64[stack + frame.btype]
				a1 = mem64[stack + frame.mixed]
				tmp0 = 0
				if a0 == 2 then
					if a1 == 0 then
						tmp0 = 1
					elseif sv_sb >=u 2 then
						tmp0 = 1
					end
				end

				if tmp0 ~= 0 then
					// ---- 3x12-point Short IMDCT ----
					addr_stack @a0, frame.raw
					a1 = 144
					invoke _zero_bytes

					movi @tmp0, _SCR_COS12
					tmp0 += sv_scr
					mem64[stack + frame.cos_p] = tmp0
					movi @tmp0, _SCR_IMDCT_WIN + _WIN2_OFF
					tmp0 += sv_scr
					mem64[stack + frame.win_p] = tmp0

					tmp0 = 0
					mem64[stack + frame.w_i] = tmp0
					while tmp0 <u 3 do
						// in_ptr = sb_xr + w*24 (6 floats per window)
						sv_i = 0
						while sv_i <u 12 do
							if_arch aarch64
								fmov s0, wzr
							elseif_arch x86_64
								xorps xmm0, xmm0
							end
							// sum_{k=0..5} in[k] * cos12[i*6 + k]
							a0 = mem64[stack + frame.w_i]
							tmp0 = 24
							a0 *= tmp0
							tmp1 = mem64[stack + frame.sb_xr]
							a0 += tmp1
							a1 = sv_i
							a1 *= tmp0
							tmp1 = mem64[stack + frame.cos_p]
							a1 += tmp1
							a2 = 0
							while a2 <u 24 do
								if_arch aarch64
									ldr s1, [@a0, @a2]
									ldr s2, [@a1, @a2]
									fmul s1, s1, s2
									fadd s0, s0, s1
								elseif_arch x86_64
									mov @tmp0, @a0
									add @tmp0, @a2
									mov @tmp1, @a1
									add @tmp1, @a2
									movss xmm1, dword [@tmp0]
									movss xmm2, dword [@tmp1]
									mulss xmm1, xmm2
									addss xmm0, xmm1
								end
								a2 += 4
							end
							// Multiply by win2[sv_i] and add into raw[6 + 6*w + sv_i]
							a0 = sv_i
							a0 <<= 2
							a1 = mem64[stack + frame.win_p]
							a1 += a0
							tmp0 = mem64[stack + frame.w_i]
							tmp1 = 6
							tmp0 *= tmp1
							tmp0 += 6
							tmp0 += sv_i
							tmp0 <<= 2
							addr_stack @a2, frame.raw
							a2 += tmp0
							if_arch aarch64
								ldr s1, [@a1]
								fmul s0, s0, s1
								ldr s2, [@a2]
								fadd s0, s0, s2
								str s0, [@a2]
							elseif_arch x86_64
								movss xmm1, dword [@a1]
								mulss xmm0, xmm1
								movss xmm2, dword [@a2]
								addss xmm0, xmm2
								movss dword [@a2], xmm0
							end
							sv_i += 1
						end
						tmp0 = mem64[stack + frame.w_i]
						tmp0 += 1
						mem64[stack + frame.w_i] = tmp0
					end
				else
					// ---- 36-point Long/Start/Stop IMDCT ----
					movi @tmp0, _SCR_COS36
					tmp0 += sv_scr
					mem64[stack + frame.cos_p] = tmp0

					// Select window: type 0 if mixed && sb < 2, else btype (0, 1, 3)
					a0 = mem64[stack + frame.btype]
					a1 = mem64[stack + frame.mixed]
					if a1 ~= 0 then
						if sv_sb <u 2 then
							a0 = 0
						end
					end
					movi @tmp0, _SCR_IMDCT_WIN
					tmp0 += sv_scr
					if a0 == 1 then
						tmp0 += _WIN1_OFF
					elseif a0 == 3 then
						tmp0 += _WIN3_OFF
					end
					mem64[stack + frame.win_p] = tmp0

					sv_i = 0
					while sv_i <u 36 do
						if_arch aarch64
							fmov s0, wzr
						elseif_arch x86_64
							xorps xmm0, xmm0
						end
						a0 = mem64[stack + frame.sb_xr]
						a1 = sv_i
						tmp0 = 72
						a1 *= tmp0
						tmp1 = mem64[stack + frame.cos_p]
						a1 += tmp1
						a2 = 0
						while a2 <u 72 do
							if_arch aarch64
								ldr s1, [@a0, @a2]
								ldr s2, [@a1, @a2]
								fmul s1, s1, s2
								fadd s0, s0, s1
							elseif_arch x86_64
								mov @tmp0, @a0
								add @tmp0, @a2
								mov @tmp1, @a1
								add @tmp1, @a2
								movss xmm1, dword [@tmp0]
								movss xmm2, dword [@tmp1]
								mulss xmm1, xmm2
								addss xmm0, xmm1
							end
							a2 += 4
						end
						// Multiply by win[sv_i] and store to raw[sv_i]
						a0 = sv_i
						a0 <<= 2
						a1 = mem64[stack + frame.win_p]
						a1 += a0
						addr_stack @a2, frame.raw
						a2 += a0
						if_arch aarch64
							ldr s1, [@a1]
							fmul s0, s0, s1
							str s0, [@a2]
						elseif_arch x86_64
							movss xmm1, dword [@a1]
							mulss xmm0, xmm1
							movss dword [@a2], xmm0
						end
						sv_i += 1
					end
				end

				// Overlap-add + save prev_blck + frequency inversion
				// prev_p = sv_prev + sv_sb * 72
				tmp0 = sv_sb
				tmp1 = 72
				tmp0 *= tmp1
				a1 = sv_prev
				a1 += tmp0
				a0 = mem64[stack + frame.sb_xr]
				addr_stack @a2, frame.raw

				sv_i = 0
				while sv_i <u 18 do
					tmp0 = sv_i
					tmp0 <<= 2
					if_arch aarch64
						ldr s0, [@a2, @tmp0]
						ldr s1, [@a1, @tmp0]
						fadd s0, s0, s1
						fmov @tmp1:32, s0
					elseif_arch x86_64
						mov @tmp1, @a2
						add @tmp1, @tmp0
						movss xmm0, dword [@tmp1]
						mov @tmp1, @a1
						add @tmp1, @tmp0
						movss xmm1, dword [@tmp1]
						addss xmm0, xmm1
						movd @tmp1:32, xmm0
					end
					a3 = sv_sb
					a3 &= sv_i
					a3 &= 1
					if a3 ~= 0 then
						movi @a3, _F32_SIGN_BIT
						tmp1 ^= a3
					end
					mem32[a0 + tmp0] = tmp1:32
					tmp1 = tmp0
					tmp1 += 72
					tmp1 = mem32[a2 + tmp1]
					mem32[a1 + tmp0] = tmp1:32
					sv_i += 1
				end

				sv_sb += 1
			end
		end
		ret
	end

// ---- 12. 32-Subband Polyphase Synthesis Filterbank ----

// _synth_granule(arg0=scratch, arg1=gr)
// Synthesizes 18 time slots x 32 samples = 576 PCM frames per channel into _SCR_PCM_OUT.
align 16
_synth_granule:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_scr @ abi.s0, sv_v @ abi.s1, sv_u @ abi.s2, sv_d @ abi.s3, sv_slot @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gr_i: u64, nch: u64, ch_i: u64, xr_p: u64, cos_p: u64, pcm_base: u64, idx_i: u64, idx_j: u64, sub_s: u32[32]), align 16
			sv_scr = a0
			mem64[stack + frame.gr_i] = a1
			movi @tmp0, _SCR_SIDE_INFO
			tmp0 += sv_scr
			tmp0 = mem32[tmp0 + _SI_HDR_CHANNELS]
			mem64[stack + frame.nch] = tmp0

			movi @sv_u, _SCR_SYNTH_U
			sv_u += sv_scr
			addr.near @sv_d, _tbl_synth_d
			movi @tmp0, _SCR_COS_SYNTH
			tmp0 += sv_scr
			mem64[stack + frame.cos_p] = tmp0

			// pcm_base = _SCR_PCM_OUT + gr * 576 * nch * 4
			tmp0 = a1
			tmp1 = 576
			tmp0 *= tmp1
			tmp1 = mem64[stack + frame.nch]
			tmp0 *= tmp1
			tmp0 <<= 2
			movi @tmp1, _SCR_PCM_OUT
			tmp0 += tmp1
			tmp0 += sv_scr
			mem64[stack + frame.pcm_base] = tmp0

			tmp0 = 0
			mem64[stack + frame.ch_i] = tmp0
			tmp1 = mem64[stack + frame.nch]
			while tmp0 <u tmp1 do
				// sv_v = _SCR_SYNTH_V + ch * 4096
				movi @sv_v, _SCR_SYNTH_V
				sv_v += sv_scr
				movi @a0, _SCR_XR_BUF
				a0 += sv_scr
				if tmp0 == 1 then
					a1 = 4096
					sv_v += a1
					a0 += 2304
				end
				mem64[stack + frame.xr_p] = a0

				sv_slot = 0
				while sv_slot <u 18 do
					// Gather 32 subband samples S[k] = xr[k*18 + slot] into stack sub_s[0..31]
					addr_stack @a0, frame.sub_s
					a1 = mem64[stack + frame.xr_p]
					tmp0 = sv_slot
					tmp0 <<= 2
					a1 += tmp0
					a2 = 0
					while a2 <u 32 do
						tmp1 = mem32[a1]
						mem32[a0] = tmp1:32
						a0 += 4
						a1 += 72 // 18 * 4
						a2 += 1
					end

					// Shift V[0..959] -> V[64..1023] (960 * 4 = 3840 bytes)
					a0 = sv_v
					a0 += 256
					a1 = sv_v
					a2 = 3840
					invoke _move_bytes

					// Matrixing 32 -> 64: V[i] = sum_{k=0..31} cos_synth[i*32 + k] * sub_s[k]
					tmp0 = 0
					mem64[stack + frame.idx_i] = tmp0
					while tmp0 <u 64 do
						if_arch aarch64
							fmov s0, wzr
						elseif_arch x86_64
							xorps xmm0, xmm0
						end
						addr_stack @a0, frame.sub_s
						a1 = tmp0
						a1 <<= 7 // 32 * 4 = 128
						tmp1 = mem64[stack + frame.cos_p]
						a1 += tmp1
						a2 = 0
						while a2 <u 128 do
							if_arch aarch64
								ldr s1, [@a0, @a2]
								ldr s2, [@a1, @a2]
								fmul s1, s1, s2
								fadd s0, s0, s1
							elseif_arch x86_64
								mov @tmp0, @a0
								add @tmp0, @a2
								mov @tmp1, @a1
								add @tmp1, @a2
								movss xmm1, dword [@tmp0]
								movss xmm2, dword [@tmp1]
								mulss xmm1, xmm2
								addss xmm0, xmm1
							end
							a2 += 4
						end
						tmp0 = mem64[stack + frame.idx_i]
						tmp1 = tmp0
						tmp1 <<= 2
						if_arch aarch64
							str s0, [@sv_v, @tmp1]
						elseif_arch x86_64
							mov @a0, @sv_v
							add @a0, @tmp1
							movss dword [@a0], xmm0
						end
						tmp0 += 1
						mem64[stack + frame.idx_i] = tmp0
					end

					// Build U[512]: for i=0..7, j=0..31:
					// U[i*64 + j] = V[i*128 + j], U[i*64 + 32 + j] = V[i*128 + 96 + j]
					a0 = 0
					while a0 <u 8 do
						// Copy 32 floats (128 bytes)
						tmp0 = a0
						tmp0 <<= 8 // i*64*4 = i*256
						tmp1 = a0
						tmp1 <<= 9 // i*128*4 = i*512
						tmp0 += sv_u
						tmp1 += sv_v
						a1 = 0
						while a1 <u 128 do
							a2 = mem64[tmp1 + a1]
							mem64[tmp0 + a1] = a2
							a1 += 8
						end
						tmp0 += 128
						tmp1 += 384
						a1 = 0
						while a1 <u 128 do
							a2 = mem64[tmp1 + a1]
							mem64[tmp0 + a1] = a2
							a1 += 8
						end
						a0 += 1
					end

					// Window & sum 32 PCM samples:
					// out[j] = sum_{i=0..15} U[j + 32*i] * D[j + 32*i]
					tmp0 = 0
					mem64[stack + frame.idx_j] = tmp0
					while tmp0 <u 32 do
						if_arch aarch64
							fmov s0, wzr
						elseif_arch x86_64
							xorps xmm0, xmm0
						end
						a0 = tmp0
						a0 <<= 2 // byte offset for j
						a1 = 0
						while a1 <u 16 do
							if_arch aarch64
								ldr s1, [@sv_u, @a0]
								ldr s2, [@sv_d, @a0]
								fmul s1, s1, s2
								fadd s0, s0, s1
							elseif_arch x86_64
								mov @tmp0, @sv_u
								add @tmp0, @a0
								mov @tmp1, @sv_d
								add @tmp1, @a0
								movss xmm1, dword [@tmp0]
								movss xmm2, dword [@tmp1]
								mulss xmm1, xmm2
								addss xmm0, xmm1
							end
							a0 += 128 // 32 * 4
							a1 += 1
						end

						// Write interleaved PCM at pcm_base + ((slot*32 + j) * nch + ch) * 4
						tmp0 = mem64[stack + frame.idx_j]
						a0 = sv_slot
						a0 <<= 5
						a0 += tmp0
						a1 = mem64[stack + frame.nch]
						a0 *= a1
						a1 = mem64[stack + frame.ch_i]
						a0 += a1
						a0 <<= 2
						a1 = mem64[stack + frame.pcm_base]
						a0 += a1
						if_arch aarch64
							str s0, [@a0]
						elseif_arch x86_64
							movss dword [@a0], xmm0
						end

						tmp0 += 1
						mem64[stack + frame.idx_j] = tmp0
					end

					sv_slot += 1
				end

				tmp0 = mem64[stack + frame.ch_i]
				tmp0 += 1
				mem64[stack + frame.ch_i] = tmp0
				tmp1 = mem64[stack + frame.nch]
			end
		end
		ret
	end
// ---- 13. Frame Decoding Orchestrator ----

// _decode_next_frame(arg0=dec) -> ret0=1 if PCM frame produced, 0 if EOF, negative Status on error
align 16
_decode_next_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_dec @ abi.s0, sv_scr @ abi.s1, sv_si @ abi.s2, sv_gr @ abi.s3, sv_ch @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scan_rem: u64, fsize: u64, moff: u64, mlen: u64, mdb: u64, fptr: u64, ngr: u64, nch: u64), align 16
			sv_dec = a0
			sv_scr = mem64[sv_dec + Mp3Decoder.scratch]
			movi @sv_si, _SCR_SIDE_INFO
			sv_si += sv_scr

			.next_frame_loop:
			movi @tmp0, _MAX_SCAN_BYTES
			mem64[stack + frame.scan_rem] = tmp0

			// Sync scan for next valid Layer III frame
			.sync_loop:
			a0 = sv_dec
			a1 = 4
			invoke _in_fill
			if res <s 0 then
				goto .done
			end
			if res <u 4 then
				res = 0 // EOF
				goto .done
			end

			a2 = res // save avail bytes
			tmp0 = mem32[sv_dec + Mp3Decoder.in_pos]
			a0 = sv_scr
			a0 += tmp0
			// Quick check for ID3v1 "TAG" at end of stream (128 bytes left)
			tmp1 = mem8[a0]
			if tmp1 == 0x54 then
				tmp1 = mem8[a0 + 1]
				if tmp1 == 0x41 then
					tmp1 = mem8[a0 + 2]
					if tmp1 == 0x47 then
						tmp0 = mem32[sv_dec + Mp3Decoder.in_eof]
						if tmp0 ~= 0 then
							if a2 == 128 then
								res = 0 // Clean EOF at ID3v1 tag
								goto .done
							end
						end
					end
				end
			end

			a1 = sv_si
			invoke _parse_header
			if res ~= 0 then
				// Require MPEG version, sample-rate index, and channel count to match stream format
				tmp0 = mem32[sv_si + _SI_HDR_VER]
				tmp1 = mem32[sv_dec + Mp3Decoder.mpeg_ver]
				if tmp0 == tmp1 then
					tmp0 = mem32[sv_si + _SI_HDR_SR_IDX]
					tmp1 = mem32[sv_dec + Mp3Decoder.sr_idx]
					if tmp0 == tmp1 then
						tmp0 = mem32[sv_si + _SI_HDR_CHANNELS]
						tmp1 = mem32[sv_dec + Mp3Decoder.channels]
						if tmp0 == tmp1 then
							// Valid header! Ensure full frame_size is buffered
							tmp0 = mem32[sv_si + _SI_HDR_FRAME_SIZE]
							mem64[stack + frame.fsize] = tmp0
							a0 = sv_dec
							a1 = tmp0
							invoke _in_fill
							if res <s 0 then
								goto .done
							end
							tmp0 = mem64[stack + frame.fsize]
							if res <u tmp0 then
								res = 0 // Truncated trailing frame -> clean EOF
								goto .done
							end
							goto .have_frame
						end
					end
				end
			end

			// Advance by 1 byte and continue scanning
			tmp0 = mem32[sv_dec + Mp3Decoder.in_pos]
			tmp0 += 1
			mem32[sv_dec + Mp3Decoder.in_pos] = tmp0:32
			tmp1 = mem64[stack + frame.scan_rem]
			if tmp1 == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			tmp1 -= 1
			mem64[stack + frame.scan_rem] = tmp1
			goto .sync_loop

			.have_frame:
			// fptr = sv_scr + in_pos
			tmp0 = mem32[sv_dec + Mp3Decoder.in_pos]
			tmp1 = sv_scr
			tmp1 += tmp0
			mem64[stack + frame.fptr] = tmp1

			// Advance in_pos past this frame
			tmp1 = mem64[stack + frame.fsize]
			tmp0 += tmp1
			mem32[sv_dec + Mp3Decoder.in_pos] = tmp0:32

			// Parse side info
			a0 = mem64[stack + frame.fptr]
			a1 = sv_si
			invoke _parse_side_info
			if res == 0 then
				// Corrupt side info — reset reservoir and try next frame
				tmp0 = 0
				mem32[sv_dec + Mp3Decoder.res_len] = tmp0:32
				goto .next_frame_loop
			end

			// Extract main_data_begin, main_off, main_len
			tmp0 = mem32[sv_si + _SI_MAIN_DATA_BEGIN]
			mem64[stack + frame.mdb] = tmp0
			tmp0 = mem32[sv_si + _SI_HDR_MAIN_OFF]
			mem64[stack + frame.moff] = tmp0
			tmp1 = mem64[stack + frame.fsize]
			tmp1 -= tmp0
			mem64[stack + frame.mlen] = tmp1

			// Append current frame's main_data to _SCR_RESERVOIR + res_len
			// Ensure res_len <= _RES_MAX_HIST first (already maintained, guard defensively)
			tmp0 = mem32[sv_dec + Mp3Decoder.res_len]
			movi @tmp1, _RES_MAX_HIST
			if tmp0 >u tmp1 then
				tmp0 = _RES_MAX_HIST
				mem32[sv_dec + Mp3Decoder.res_len] = tmp0:32
			end

			// Copy main_data into reservoir + res_len
			movi @a0, _SCR_RESERVOIR
			a0 += sv_scr
			a0 += tmp0
			a1 = mem64[stack + frame.fptr]
			tmp0 = mem64[stack + frame.moff]
			a1 += tmp0
			a2 = mem64[stack + frame.mlen]
			invoke _copy_bytes

			// Zero-pad 8 bytes after appended main_data for safe bit peeking
			tmp0 = mem32[sv_dec + Mp3Decoder.res_len]
			tmp1 = mem64[stack + frame.mlen]
			tmp0 += tmp1
			movi @a0, _SCR_RESERVOIR
			a0 += sv_scr
			a0 += tmp0
			tmp1 = 0
			mem64[a0] = tmp1

			// Check if main_data_begin <= old res_len
			tmp0 = mem32[sv_dec + Mp3Decoder.res_len]
			tmp1 = mem64[stack + frame.mdb]
			if tmp1 >u tmp0 then
				// Insufficient reservoir (e.g. right after open/seek): save reservoir and skip frame
				tmp1 = mem64[stack + frame.mlen]
				tmp0 += tmp1
				movi @tmp1, _RES_MAX_HIST
				if tmp0 >u tmp1 then
					a1 = tmp0
					movi @a2, _RES_MAX_HIST
					a1 -= a2
					movi @a0, _SCR_RESERVOIR
					a0 += sv_scr
					a1 += a0
					a2 = _RES_MAX_HIST
					invoke _move_bytes
					tmp0 = _RES_MAX_HIST
				end
				mem32[sv_dec + Mp3Decoder.res_len] = tmp0:32
				goto .next_frame_loop
			end

			// Setup BitReader on reservoir starting at (res_len - main_data_begin)
			tmp0 -= tmp1 // start_byte
			movi @a0, _SCR_RESERVOIR
			a0 += sv_scr
			a0 += tmp0
			a1 = sv_si
			a1 += _SI_BR
			mem64[a1 + _BR_BUF] = a0
			tmp0 = 0
			mem64[a1 + _BR_POS] = tmp0
			tmp0 = mem64[stack + frame.mdb]
			tmp1 = mem64[stack + frame.mlen]
			tmp0 += tmp1
			tmp0 <<= 3
			mem64[a1 + _BR_LIMIT] = tmp0

			// Decode granules
			tmp0 = mem32[sv_si + _SI_HDR_N_GRANULES]
			mem64[stack + frame.ngr] = tmp0
			tmp0 = mem32[sv_si + _SI_HDR_CHANNELS]
			mem64[stack + frame.nch] = tmp0

			sv_gr = 0
			tmp0 = mem64[stack + frame.ngr]
			while sv_gr <u tmp0 do
				// Decode scalefactors + Huffman + requantize for each channel
				sv_ch = 0
				tmp1 = mem64[stack + frame.nch]
				while sv_ch <u tmp1 do
					// Compute gr_end_bit = br.pos + gr_info.part2_3_length
					a0 = sv_gr
					a0 <<= 1
					a0 += sv_ch
					tmp0 = _SI_GR_SIZE
					a0 *= tmp0
					a0 += _SI_GR_BASE
					a0 += sv_si
					a1 = mem16[a0 + _GR_PART23_LEN]
					a2 = mem64[sv_si + _SI_BR + _BR_POS]
					a1 += a2
					a0 = mem64[sv_si + _SI_BR + _BR_LIMIT]
					if a1 >u a0 then
						a1 = a0
					end
					mem64[sv_si + _SI_BR + _BR_GR_END] = a1

					a0 = sv_si
					a1 = sv_gr
					a2 = sv_ch
					invoke _decode_scalefactors

					a0 = sv_scr
					a1 = sv_gr
					a2 = sv_ch
					invoke _decode_huffman

					a0 = sv_scr
					a1 = sv_gr
					a2 = sv_ch
					invoke _requantize

					sv_ch += 1
					tmp1 = mem64[stack + frame.nch]
				end

				// Joint stereo (MS / Intensity)
				a0 = sv_scr
				a1 = sv_gr
				invoke _apply_stereo

				// Reorder + Anti-Alias + IMDCT + Overlap-Add + Freq Inversion per channel
				sv_ch = 0
				tmp1 = mem64[stack + frame.nch]
				while sv_ch <u tmp1 do
					a0 = sv_scr
					a1 = sv_gr
					a2 = sv_ch
					invoke _reorder_short

					// Anti-aliasing: 31 boundaries for long, 1 for mixed, 0 for pure short
					a0 = sv_gr
					a0 <<= 1
					a0 += sv_ch
					tmp0 = _SI_GR_SIZE
					a0 *= tmp0
					a0 += _SI_GR_BASE
					a0 += sv_si
					a1 = mem8[a0 + _GR_WIN_SWITCH]
					a2 = mem8[a0 + _GR_BLOCK_TYPE]
					tmp0 = mem8[a0 + _GR_MIXED_BLOCK]
					if a1 ~= 0 then
						if a2 == 2 then
							if tmp0 ~= 0 then
								a1 = 1
							else
								a1 = 0
							end
						else
							a1 = 31
						end
					else
						a1 = 31
					end
					movi @a0, _SCR_XR_BUF
					a0 += sv_scr
					if sv_ch == 1 then
						a0 += 2304
					end
					invoke _antialias

					a0 = sv_scr
					a1 = sv_gr
					a2 = sv_ch
					invoke _imdct_and_ola

					sv_ch += 1
					tmp1 = mem64[stack + frame.nch]
				end

				// 32-subband polyphase synthesis filterbank
				a0 = sv_scr
				a1 = sv_gr
				invoke _synth_granule

				sv_gr += 1
				tmp0 = mem64[stack + frame.ngr]
			end

			// Update and compact bit reservoir to <= _RES_MAX_HIST
			tmp0 = mem32[sv_dec + Mp3Decoder.res_len]
			tmp1 = mem64[stack + frame.mlen]
			tmp0 += tmp1
			movi @tmp1, _RES_MAX_HIST
			if tmp0 >u tmp1 then
				a1 = tmp0
				movi @a2, _RES_MAX_HIST
				a1 -= a2
				movi @a0, _SCR_RESERVOIR
				a0 += sv_scr
				a1 += a0
				a2 = _RES_MAX_HIST
				invoke _move_bytes
				tmp0 = _RES_MAX_HIST
			end
			mem32[sv_dec + Mp3Decoder.res_len] = tmp0:32

			// Publish decoded PCM frame count (1152 for MPEG-1, 576 for MPEG-2/2.5)
			tmp0 = mem64[stack + frame.ngr]
			tmp1 = 576
			tmp0 *= tmp1
			tmp1 = mem32[sv_dec + Mp3Decoder.skip_frames]
			if tmp1 >=u tmp0 then
				tmp1 -= tmp0
				mem32[sv_dec + Mp3Decoder.skip_frames] = tmp1:32
				goto .next_frame_loop
			end
			mem32[sv_dec + Mp3Decoder.pcm_pos] = tmp1:32
			mem32[sv_dec + Mp3Decoder.pcm_len] = tmp0:32
			tmp0 = 0
			mem32[sv_dec + Mp3Decoder.skip_frames] = tmp0:32

			res = 1
			.done:
		end
		ret
	end

// ============================================================================
// Public API Routines (all <= 4 GP args, pin-safe, Hydro FFI annotated)
// ============================================================================

// ---- 1. probe ----

// probe(arg0=head, arg1=len) -> ret0=u32 (95=ID3 or 2 valid MP3 frames, 80=1 valid MP3 frame, 0=none)
align 16
probe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_head @ abi.s0, sv_len @ abi.s1, sv_off @ abi.s2, sv_si @ abi.s3, sv_found @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end
		if a1 <u 4 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(si0: u8[64], si1: u8[64]), align 16
			sv_head = a0
			sv_len = a1

			// Check valid ID3v2 header: "ID3", ver < 0xFF, rev < 0xFF, 4 synchsafe bytes < 0x80
			if sv_len >=u 10 then
				tmp0 = mem8[sv_head]
				if tmp0 == 0x49 then
					tmp0 = mem8[sv_head + 1]
					if tmp0 == 0x44 then
						tmp0 = mem8[sv_head + 2]
						if tmp0 == 0x33 then
							tmp0 = mem8[sv_head + 3]
							tmp1 = mem8[sv_head + 4]
							if tmp0 <u 0xFF then
								if tmp1 <u 0xFF then
									tmp0 = mem8[sv_head + 6]
									tmp1 = mem8[sv_head + 7]
									tmp0 |= tmp1
									tmp1 = mem8[sv_head + 8]
									tmp0 |= tmp1
									tmp1 = mem8[sv_head + 9]
									tmp0 |= tmp1
									tmp0 &= 0x80
									if tmp0 == 0 then
										res = 95
										goto .done
									end
								end
							end
						end
					end
				end
			end

			// Scan for valid MP3 Layer III frame header(s)
			addr_stack @sv_si, frame.si0
			sv_found = 0
			sv_off = 0
			tmp1 = sv_len
			tmp1 -= 4
			while sv_off <=u tmp1 do
				tmp0 = mem8[sv_head + sv_off]
				if tmp0 == 0xFF then
					a0 = sv_head
					a0 += sv_off
					a1 = sv_si
					invoke _parse_header
					if res ~= 0 then
						sv_found = 1
						// Check for consecutive second valid frame at sv_off + frame_size
						tmp0 = mem32[sv_si + _SI_HDR_FRAME_SIZE]
						tmp1 = sv_off
						tmp1 += tmp0
						a0 = tmp1
						a0 += 4
						if a0 <=u sv_len then
							a0 = sv_head
							a0 += tmp1
							addr_stack @a1, frame.si1
							invoke _parse_header
							if res ~= 0 then
								// Verify same MPEG version & sample rate
								addr_stack @a1, frame.si1
								tmp0 = mem32[sv_si + _SI_HDR_VER]
								tmp1 = mem32[a1 + _SI_HDR_VER]
								if tmp0 == tmp1 then
									tmp0 = mem32[sv_si + _SI_HDR_SR_IDX]
									tmp1 = mem32[a1 + _SI_HDR_SR_IDX]
									if tmp0 == tmp1 then
										res = 95
										goto .done
									end
								end
							end
						end
					end
				end
				sv_off += 1
				movi @tmp0, 4096
				if sv_off >=u tmp0 then
					break
				end
				tmp1 = sv_len
				tmp1 -= 4
			end

			if sv_found ~= 0 then
				res = 80
			else
				res = 0
			end
			.done:
		end
		ret
	end

// ---- 2. query_scratch ----

// query_scratch(arg0=info) -> ret0=usize
align 16
query_scratch:
	do
		let res @ abi.ret0
		movi @res, _MP3_SCRATCH_BYTES
		ret
	end

// ---- 3. open ----

// open(arg0=dec, arg1=src, arg2=scratch, arg3=out_info) -> ret0=Status
align 16
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_dec @ abi.s0, sv_src @ abi.s1, sv_scr @ abi.s2, sv_out @ abi.s3, sv_si @ abi.s4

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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scr_len: u64, off_cur: u64, scan_rem: u64, fsize: u64, xing_off: u64, xing_flags: u64, is_vbr: u64, consumed_hdr: u64), align 16
			sv_dec = a0
			sv_src = a1
			sv_out = a3
			sv_scr = mem64[a2 + at.ScratchSlice.buf]
			tmp0 = mem64[a2 + at.ScratchSlice.len]
			mem64[stack + frame.scr_len] = tmp0

			if sv_scr == 0 then
				res = at.Status.INVALID
				goto .done
			end
			movi @tmp1, _MP3_SCRATCH_BYTES
			if tmp0 <u tmp1 then
				res = at.Status.BUFFER
				goto .done
			end

			// Zero Mp3Decoder struct
			a0 = sv_dec
			a1 = Mp3Decoder.SIZE
			invoke _zero_bytes

			mem64[sv_dec + Mp3Decoder.src] = sv_src
			mem64[sv_dec + Mp3Decoder.scratch] = sv_scr
			tmp0 = mem64[stack + frame.scr_len]
			mem64[sv_dec + Mp3Decoder.scratch_len] = tmp0

			// Zero working scratch buffers (reservoir, synth V, prev_blck, pcm_out, toc)
			movi @a0, _SCR_RESERVOIR
			a0 += sv_scr
			movi @a1, _RES_CAP + 8192 + 4608 + 9216
			invoke _zero_bytes
			movi @a0, _SCR_TOC
			a0 += sv_scr
			a1 = 128
			invoke _zero_bytes

			// Precompute pow43, cos_synth, imdct windows, cos36, cos12
			a0 = sv_scr
			invoke _mp3_init_tables

			// Query total stream size if supported
			a0 = sv_src
			invoke astream.source_size
			if res >=s 0 then
				mem64[sv_dec + Mp3Decoder.file_size] = res
			end

			tmp0 = 0
			mem64[stack + frame.off_cur] = tmp0
			mem64[stack + frame.is_vbr] = tmp0
			mem64[stack + frame.consumed_hdr] = tmp0

			// Skip leading ID3v2 tags (loop in case of stacked tags)
			.id3_loop:
			a0 = sv_dec
			a1 = 10
			invoke _in_fill
			if res <s 0 then
				goto .done
			end
			if res <u 10 then
				goto .scan_first
			end
			tmp0 = mem32[sv_dec + Mp3Decoder.in_pos]
			a0 = sv_scr
			a0 += tmp0
			tmp1 = mem8[a0]
			if tmp1 ~= 0x49 then
				goto .scan_first
			end
			tmp1 = mem8[a0 + 1]
			if tmp1 ~= 0x44 then
				goto .scan_first
			end
			tmp1 = mem8[a0 + 2]
			if tmp1 ~= 0x33 then
				goto .scan_first
			end
			// Validate synchsafe size bytes
			tmp1 = mem8[a0 + 6]
			a1 = mem8[a0 + 7]
			tmp1 |= a1
			a1 = mem8[a0 + 8]
			tmp1 |= a1
			a1 = mem8[a0 + 9]
			tmp1 |= a1
			tmp1 &= 0x80
			if tmp1 ~= 0 then
				goto .scan_first
			end
			// tag_size = 10 + synchsafe + (10 if footer flag 0x10)
			tmp1 = mem8[a0 + 6]
			tmp1 <<= 21
			a1 = mem8[a0 + 7]
			a1 <<= 14
			tmp1 |= a1
			a1 = mem8[a0 + 8]
			a1 <<= 7
			tmp1 |= a1
			a1 = mem8[a0 + 9]
			tmp1 |= a1
			tmp1 += 10
			a1 = mem8[a0 + 5]
			a1 &= 0x10
			if a1 ~= 0 then
				tmp1 += 10
			end

			// Track stream offset
			a2 = mem64[stack + frame.off_cur]
			a2 += tmp1
			mem64[stack + frame.off_cur] = a2

			// Advance in_buf or source_skip
			a0 = mem32[sv_dec + Mp3Decoder.in_pos]
			a1 = mem32[sv_dec + Mp3Decoder.in_len]
			a1 -= a0 // avail in buffer
			if tmp1 <=u a1 then
				a0 += tmp1
				mem32[sv_dec + Mp3Decoder.in_pos] = a0:32
			else
				// Drain buffer and skip remainder via source_skip
				tmp1 -= a1
				a0 = 0
				mem32[sv_dec + Mp3Decoder.in_pos] = a0:32
				mem32[sv_dec + Mp3Decoder.in_len] = a0:32
				a0 = sv_src
				a1 = tmp1
				invoke astream.source_skip
				if res <s 0 then
					goto .done
				end
			end
			goto .id3_loop

			// Scan for first valid MP3 Layer III frame
			.scan_first:
			movi @sv_si, _SCR_SIDE_INFO
			sv_si += sv_scr
			movi @tmp0, _MAX_SCAN_BYTES
			mem64[stack + frame.scan_rem] = tmp0

			.first_sync_loop:
			a0 = sv_dec
			a1 = 4
			invoke _in_fill
			if res <s 0 then
				goto .done
			end
			if res <u 4 then
				res = at.Status.CORRUPT
				goto .done
			end
			tmp0 = mem32[sv_dec + Mp3Decoder.in_pos]
			a0 = sv_scr
			a0 += tmp0
			a1 = sv_si
			invoke _parse_header
			if res ~= 0 then
				tmp0 = mem32[sv_si + _SI_HDR_FRAME_SIZE]
				mem64[stack + frame.fsize] = tmp0
				a0 = sv_dec
				a1 = tmp0
				invoke _in_fill
				if res <s 0 then
					goto .done
				end
				tmp0 = mem64[stack + frame.fsize]
				if res <u tmp0 then
					res = at.Status.CORRUPT
					goto .done
				end
				goto .found_first
			end

			tmp0 = mem32[sv_dec + Mp3Decoder.in_pos]
			tmp0 += 1
			mem32[sv_dec + Mp3Decoder.in_pos] = tmp0:32
			tmp1 = mem64[stack + frame.off_cur]
			tmp1 += 1
			mem64[stack + frame.off_cur] = tmp1
			tmp1 = mem64[stack + frame.scan_rem]
			if tmp1 == 0 then
				res = at.Status.CORRUPT
				goto .done
			end
			tmp1 -= 1
			mem64[stack + frame.scan_rem] = tmp1
			goto .first_sync_loop

			.found_first:
			// Save stream parameters from first frame header
			tmp0 = mem32[sv_si + _SI_HDR_VER]
			mem32[sv_dec + Mp3Decoder.mpeg_ver] = tmp0:32
			if tmp0 == 3 then
				tmp1 = 1152
			else
				tmp1 = 576
			end
			mem32[sv_dec + Mp3Decoder.spf] = tmp1:32
			tmp0 = mem32[sv_si + _SI_HDR_SR_IDX]
			mem32[sv_dec + Mp3Decoder.sr_idx] = tmp0:32
			tmp0 = mem32[sv_si + _SI_HDR_CHANNELS]
			mem32[sv_dec + Mp3Decoder.channels] = tmp0:32
			tmp0 = mem32[sv_si + _SI_HDR_BITRATE]
			mem32[sv_dec + Mp3Decoder.cbr_bitrate] = tmp0:32

			// Check for Xing / Info header at _SI_HDR_MAIN_OFF
			tmp0 = mem32[sv_si + _SI_HDR_MAIN_OFF]
			tmp1 = mem64[stack + frame.fsize]
			a1 = tmp0
			a1 += 8
			if a1 <=u tmp1 then
				a0 = mem32[sv_dec + Mp3Decoder.in_pos]
				a0 += tmp0
				a0 += sv_scr
				mem64[stack + frame.xing_off] = tmp0
				invoke _read_be32
				movi @tmp1, _MAGIC_XING
				movi @a1, _MAGIC_INFO
				if res == tmp1 then
					tmp0 = 1
					mem64[stack + frame.is_vbr] = tmp0
					goto .parse_xing
				elseif res == a1 then
					goto .parse_xing
				end
			end

			// Check for VBRI header at offset 36 (4 + 32)
			tmp1 = mem64[stack + frame.fsize]
			if tmp1 >=u 54 then
				a0 = mem32[sv_dec + Mp3Decoder.in_pos]
				a0 += 36
				a0 += sv_scr
				invoke _read_be32
				movi @tmp1, _MAGIC_VBRI
				if res == tmp1 then
					tmp0 = 1
					mem64[stack + frame.is_vbr] = tmp0
					mem64[stack + frame.consumed_hdr] = tmp0
					a0 = mem32[sv_dec + Mp3Decoder.in_pos]
					a0 += 46
					a0 += sv_scr
					invoke _read_be32
					mem32[sv_dec + Mp3Decoder.vbr_bytes] = res:32
					a0 = mem32[sv_dec + Mp3Decoder.in_pos]
					a0 += 50
					a0 += sv_scr
					invoke _read_be32
					mem32[sv_dec + Mp3Decoder.vbr_frames] = res:32
				end
			end
			goto .finish_open

			.parse_xing:
			tmp0 = 1
			mem64[stack + frame.consumed_hdr] = tmp0
			tmp0 = mem64[stack + frame.xing_off]
			tmp0 += 4 // skip "Xing"/"Info"
			a0 = mem32[sv_dec + Mp3Decoder.in_pos]
			a0 += tmp0
			a0 += sv_scr
			invoke _read_be32
			mem64[stack + frame.xing_flags] = res
			tmp0 = mem64[stack + frame.xing_off]
			tmp0 += 8
			mem64[stack + frame.xing_off] = tmp0

			// frames (flag bit 0)
			tmp1 = res
			tmp1 &= 1
			if tmp1 ~= 0 then
				a0 = tmp0
				a0 += 4
				a1 = mem64[stack + frame.fsize]
				if a0 <=u a1 then
					a0 = mem32[sv_dec + Mp3Decoder.in_pos]
					a0 += tmp0
					a0 += sv_scr
					invoke _read_be32
					mem32[sv_dec + Mp3Decoder.vbr_frames] = res:32
					tmp0 = mem64[stack + frame.xing_off]
					tmp0 += 4
					mem64[stack + frame.xing_off] = tmp0
				end
			end

			// bytes (flag bit 1)
			tmp1 = mem64[stack + frame.xing_flags]
			tmp1 &= 2
			if tmp1 ~= 0 then
				tmp0 = mem64[stack + frame.xing_off]
				a0 = tmp0
				a0 += 4
				a1 = mem64[stack + frame.fsize]
				if a0 <=u a1 then
					a0 = mem32[sv_dec + Mp3Decoder.in_pos]
					a0 += tmp0
					a0 += sv_scr
					invoke _read_be32
					mem32[sv_dec + Mp3Decoder.vbr_bytes] = res:32
					tmp0 = mem64[stack + frame.xing_off]
					tmp0 += 4
					mem64[stack + frame.xing_off] = tmp0
				end
			end

			// 100-entry TOC (flag bit 2)
			tmp1 = mem64[stack + frame.xing_flags]
			tmp1 &= 4
			if tmp1 ~= 0 then
				tmp0 = mem64[stack + frame.xing_off]
				a0 = tmp0
				a0 += 100
				a1 = mem64[stack + frame.fsize]
				if a0 <=u a1 then
					movi @a0, _SCR_TOC
					a0 += sv_scr
					a1 = mem32[sv_dec + Mp3Decoder.in_pos]
					a1 += tmp0
					a1 += sv_scr
					a2 = 100
					invoke _copy_bytes
					tmp1 = 1
					mem32[sv_dec + Mp3Decoder.has_toc] = tmp1:32
					tmp0 = mem64[stack + frame.xing_off]
					tmp0 += 100
					mem64[stack + frame.xing_off] = tmp0
				end
			end

			// quality (flag bit 3)
			tmp1 = mem64[stack + frame.xing_flags]
			tmp1 &= 8
			if tmp1 ~= 0 then
				tmp0 = mem64[stack + frame.xing_off]
				tmp0 += 4
				mem64[stack + frame.xing_off] = tmp0
			end

			// Optional LAME/Lavc/Lavf gapless tag (+21 bytes -> 24-bit delay/padding)
			tmp0 = mem64[stack + frame.xing_off]
			a0 = tmp0
			a0 += 24
			a1 = mem64[stack + frame.fsize]
			if a0 <=u a1 then
				a0 = mem32[sv_dec + Mp3Decoder.in_pos]
				a0 += tmp0
				a0 += sv_scr
				invoke _read_be32
				movi @tmp1, _MAGIC_LAME
				movi @a1, _MAGIC_LAVC
				movi @a2, _MAGIC_LAVF
				tmp0 = 0
				if res == tmp1 then
					tmp0 = 1
				elseif res == a1 then
					tmp0 = 1
				elseif res == a2 then
					tmp0 = 1
				end
				if tmp0 ~= 0 then
					a0 = mem32[sv_dec + Mp3Decoder.in_pos]
					tmp0 = mem64[stack + frame.xing_off]
					a0 += tmp0
					a0 += 21
					a0 += sv_scr
					tmp0 = mem8[a0]
					tmp0 <<= 4
					tmp1 = mem8[a0 + 1]
					a1 = tmp1
					a1 >>= 4
					tmp0 |= a1 // encoder_delay
					mem32[sv_dec + Mp3Decoder.encoder_delay] = tmp0:32
					a1 = tmp0
					a1 += _MP3_DECODER_DELAY
					mem32[sv_dec + Mp3Decoder.skip_frames] = a1:32
					tmp1 &= 15
					tmp1 <<= 8
					a1 = mem8[a0 + 2]
					tmp1 |= a1 // encoder_padding
					mem32[sv_dec + Mp3Decoder.encoder_padding] = tmp1:32
				end
			end

			.finish_open:
			// If first frame was Xing/Info/VBRI, consume it and advance first_frame_off
			tmp0 = mem64[stack + frame.consumed_hdr]
			if tmp0 ~= 0 then
				tmp1 = mem64[stack + frame.fsize]
				a0 = mem32[sv_dec + Mp3Decoder.in_pos]
				a0 += tmp1
				mem32[sv_dec + Mp3Decoder.in_pos] = a0:32
				a1 = mem64[stack + frame.off_cur]
				a1 += tmp1
				mem64[stack + frame.off_cur] = a1
			end

			tmp0 = mem64[stack + frame.off_cur]
			mem64[sv_dec + Mp3Decoder.first_frame_off] = tmp0

			// Populate StreamInfo
			a0 = sv_dec
			a0 += Mp3Decoder.info + at.StreamInfo.format
			a1 = mem32[sv_si + _SI_HDR_SAMPLE_RATE]
			a2 = mem32[sv_dec + Mp3Decoder.channels]
			a3 = at.SampleFormat.F32
			invoke pcm.format_init

			tmp0 = at.CodecId.MP3
			mem32[sv_dec + Mp3Decoder.info + at.StreamInfo.codec] = tmp0:32

			// flags: SEEKABLE if src.seek != 0, VBR if Xing/VBRI
			tmp0 = 0
			tmp1 = mem64[sv_src + at.ByteSource.seek]
			if tmp1 ~= 0 then
				tmp0 |= at.StreamFlags.SEEKABLE
			end
			tmp1 = mem64[stack + frame.is_vbr]
			if tmp1 ~= 0 then
				tmp0 |= at.StreamFlags.VBR
			end
			mem32[sv_dec + Mp3Decoder.info + at.StreamInfo.flags] = tmp0:32

			// total_frames: from vbr_frames if present, else estimate from file_size
			tmp0 = mem32[sv_dec + Mp3Decoder.vbr_frames]
			if tmp0 >u 0 then
				tmp1 = mem32[sv_dec + Mp3Decoder.spf]
				tmp0 *= tmp1
				a0 = mem32[sv_dec + Mp3Decoder.encoder_delay]
				a1 = mem32[sv_dec + Mp3Decoder.encoder_padding]
				a0 += a1
				if tmp0 >u a0 then
					tmp0 -= a0
				end
			else
				tmp0 = mem64[sv_dec + Mp3Decoder.file_size]
				tmp1 = mem64[sv_dec + Mp3Decoder.first_frame_off]
				if tmp0 >u tmp1 then
					a0 = tmp0
					a0 -= tmp1
					a1 = mem64[stack + frame.fsize]
					invoke _udiv64
					tmp0 = res
					tmp1 = mem32[sv_dec + Mp3Decoder.spf]
					tmp0 *= tmp1
				else
					tmp0 = 0
				end
			end
			mem64[sv_dec + Mp3Decoder.info + at.StreamInfo.total_frames] = tmp0

			tmp0 = mem32[sv_dec + Mp3Decoder.cbr_bitrate]
			mem32[sv_dec + Mp3Decoder.info + at.StreamInfo.bitrate_bps] = tmp0:32
			tmp0 = mem32[sv_dec + Mp3Decoder.encoder_delay]
			mem32[sv_dec + Mp3Decoder.info + at.StreamInfo.pre_skip] = tmp0:32

			tmp0 = 1
			mem32[sv_dec + Mp3Decoder.opened] = tmp0:32

			// Copy StreamInfo to out_info if non-null
			if sv_out ~= 0 then
				a0 = sv_out
				a1 = sv_dec
				a1 += Mp3Decoder.info
				a2 = at.StreamInfo.SIZE
				invoke _copy_bytes
			end

			res = at.Status.OK
			.done:
		end
		ret
	end

// ---- 4. read_f32 ----

// read_f32(arg0=dec, arg1=dst, arg2=max_frames) -> ret0=isize frames read (0=EOF, <0=Status)
align 16
read_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_fb @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		tmp0 = mem32[a0 + Mp3Decoder.opened]
		if tmp0 == 0 then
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chunk: u64), align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_done = 0
			sv_fb = mem32[sv_dec + Mp3Decoder.channels]
			sv_fb <<= 2 // frame_bytes (f32 * channels)

			// Clamp to total_frames if known (trims trailing encoder_padding)
			tmp0 = mem64[sv_dec + Mp3Decoder.info + at.StreamInfo.total_frames]
			if tmp0 >u 0 then
				tmp1 = mem64[sv_dec + Mp3Decoder.cur_frame]
				if tmp1 >=u tmp0 then
					res = 0
					goto .done
				end
				tmp0 -= tmp1
				if sv_rem >u tmp0 then
					sv_rem = tmp0
				end
			end

			while sv_rem >u 0 do
				tmp0 = mem32[sv_dec + Mp3Decoder.pcm_pos]
				tmp1 = mem32[sv_dec + Mp3Decoder.pcm_len]
				if tmp0 >=u tmp1 then
					a0 = sv_dec
					invoke _decode_next_frame
					if res <s 0 then
						if sv_done >u 0 then
							res = sv_done
						end
						goto .done
					end
					if res == 0 then
						break // EOF
					end
					tmp0 = mem32[sv_dec + Mp3Decoder.pcm_pos]
					tmp1 = mem32[sv_dec + Mp3Decoder.pcm_len]
				end

				tmp1 -= tmp0 // avail frames
				if tmp1 >u sv_rem then
					tmp1 = sv_rem
				end
				mem64[stack + frame.chunk] = tmp1

				// Copy tmp1 * sv_fb bytes from _SCR_PCM_OUT + tmp0 * sv_fb
				movi @a0, _SCR_PCM_OUT
				a1 = mem64[sv_dec + Mp3Decoder.scratch]
				a1 += a0
				a0 = tmp0
				a0 *= sv_fb
				a1 += a0
				a0 = sv_dst
				a2 = tmp1
				a2 *= sv_fb
				invoke _copy_bytes

				tmp1 = mem64[stack + frame.chunk]
				tmp0 = mem32[sv_dec + Mp3Decoder.pcm_pos]
				tmp0 += tmp1
				mem32[sv_dec + Mp3Decoder.pcm_pos] = tmp0:32

				a0 = tmp1
				a0 *= sv_fb
				sv_dst += a0
				sv_done += tmp1
				sv_rem -= tmp1
			end

			tmp0 = mem64[sv_dec + Mp3Decoder.cur_frame]
			tmp0 += sv_done
			mem64[sv_dec + Mp3Decoder.cur_frame] = tmp0
			res = sv_done
			.done:
		end
		ret
	end

// ---- 5. read_i16 ----

// read_i16(arg0=dec, arg1=dst, arg2=max_frames) -> ret0=isize frames read (0=EOF, <0=Status)
align 16
read_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_dec @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_done @ abi.s3, sv_ch @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		tmp0 = mem32[a0 + Mp3Decoder.opened]
		if tmp0 == 0 then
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chunk: u64), align 16
			sv_dec = a0
			sv_dst = a1
			sv_rem = a2
			sv_done = 0
			sv_ch = mem32[sv_dec + Mp3Decoder.channels]

			// Clamp to total_frames if known (trims trailing encoder_padding)
			tmp0 = mem64[sv_dec + Mp3Decoder.info + at.StreamInfo.total_frames]
			if tmp0 >u 0 then
				tmp1 = mem64[sv_dec + Mp3Decoder.cur_frame]
				if tmp1 >=u tmp0 then
					res = 0
					goto .done
				end
				tmp0 -= tmp1
				if sv_rem >u tmp0 then
					sv_rem = tmp0
				end
			end

			while sv_rem >u 0 do
				tmp0 = mem32[sv_dec + Mp3Decoder.pcm_pos]
				tmp1 = mem32[sv_dec + Mp3Decoder.pcm_len]
				if tmp0 >=u tmp1 then
					a0 = sv_dec
					invoke _decode_next_frame
					if res <s 0 then
						if sv_done >u 0 then
							res = sv_done
						end
						goto .done
					end
					if res == 0 then
						break
					end
					tmp0 = mem32[sv_dec + Mp3Decoder.pcm_pos]
					tmp1 = mem32[sv_dec + Mp3Decoder.pcm_len]
				end

				tmp1 -= tmp0
				if tmp1 >u sv_rem then
					tmp1 = sv_rem
				end
				mem64[stack + frame.chunk] = tmp1

				// Convert tmp1 * sv_ch f32 samples -> i16 via pcm.from_f32
				a0 = sv_dst
				movi @a2, _SCR_PCM_OUT
				a1 = mem64[sv_dec + Mp3Decoder.scratch]
				a1 += a2
				a2 = tmp0
				a2 *= sv_ch
				a2 <<= 2
				a1 += a2
				a2 = tmp1
				a2 *= sv_ch
				a3 = at.SampleFormat.I16
				invoke pcm.from_f32
				if res ~= at.Status.OK then
					if sv_done >u 0 then
						res = sv_done
					end
					goto .done
				end

				tmp1 = mem64[stack + frame.chunk]
				tmp0 = mem32[sv_dec + Mp3Decoder.pcm_pos]
				tmp0 += tmp1
				mem32[sv_dec + Mp3Decoder.pcm_pos] = tmp0:32

				a0 = tmp1
				a0 *= sv_ch
				a0 <<= 1 // i16 bytes
				sv_dst += a0
				sv_done += tmp1
				sv_rem -= tmp1
			end

			tmp0 = mem64[sv_dec + Mp3Decoder.cur_frame]
			tmp0 += sv_done
			mem64[sv_dec + Mp3Decoder.cur_frame] = tmp0
			res = sv_done
			.done:
		end
		ret
	end

// ---- 6. seek ----

// seek(arg0=dec, arg1=frame_idx) -> ret0=Status
align 16
seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, tmp0 @ abi.t0, tmp1 @ abi.t1
		let sv_dec @ abi.s0, sv_fidx @ abi.s1, sv_off @ abi.s2, sv_skip @ abi.s3, sv_scr @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		tmp0 = mem32[a0 + Mp3Decoder.opened]
		if tmp0 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mp3_frame: u64, limit: u64), align 16
			sv_dec = a0
			sv_fidx = a1
			sv_scr = mem64[sv_dec + Mp3Decoder.scratch]

			// Verify source supports seek
			tmp0 = mem64[sv_dec + Mp3Decoder.src]
			tmp1 = mem64[tmp0 + at.ByteSource.seek]
			if tmp1 == 0 then
				res = at.Status.UNSUPPORTED
				goto .done
			end

			if sv_fidx == 0 then
				sv_off = mem64[sv_dec + Mp3Decoder.first_frame_off]
				sv_skip = mem32[sv_dec + Mp3Decoder.encoder_delay]
				tmp0 = mem32[sv_dec + Mp3Decoder.encoder_padding]
				tmp0 |= sv_skip
				if tmp0 ~= 0 then
					sv_skip += _MP3_DECODER_DELAY
				end
			else
				// Check Xing TOC seek
				tmp0 = mem32[sv_dec + Mp3Decoder.has_toc]
				tmp1 = mem64[sv_dec + Mp3Decoder.info + at.StreamInfo.total_frames]
				a0 = mem32[sv_dec + Mp3Decoder.vbr_bytes]
				if tmp0 ~= 0 then
					if tmp1 >u 0 then
						if a0 >u 0 then
							// pct = min(99, (min(sv_fidx, total_frames) * 100) / total_frames) — overflow-safe
							if sv_fidx >=u tmp1 then
								res = 99
							else
								a0 = sv_fidx
								a1 = 100
								a0 *= a1
								a1 = tmp1
								invoke _udiv64
								if res >u 99 then
									res = 99
								end
							end
							movi @tmp0, _SCR_TOC
							tmp0 += sv_scr
							tmp1 = mem8[tmp0 + res] // toc[pct] (0..255)
							// byte_off = first_frame_off + (vbr_bytes * toc[pct]) / 256, clamped to file_size
							a0 = mem32[sv_dec + Mp3Decoder.vbr_bytes]
							a0 *= tmp1
							a0 >>= 8
							sv_off = mem64[sv_dec + Mp3Decoder.first_frame_off]
							sv_off += a0
							tmp0 = mem64[sv_dec + Mp3Decoder.file_size]
							if tmp0 >u 0 then
								if sv_off >u tmp0 then
									sv_off = tmp0
								end
							end
							sv_skip = 0
							tmp0 = mem32[sv_dec + Mp3Decoder.encoder_delay]
							tmp1 = mem32[sv_dec + Mp3Decoder.encoder_padding]
							tmp0 |= tmp1
							if tmp0 ~= 0 then
								sv_skip = _MP3_DECODER_DELAY
							end
							goto .do_seek
						end
					end
				end

				// CBR fallback: estimate avg_frame_bytes = (spf * cbr_bitrate) / (8 * sample_rate)
				a0 = mem32[sv_dec + Mp3Decoder.spf]
				a1 = mem32[sv_dec + Mp3Decoder.cbr_bitrate]
				a0 *= a1
				a1 = mem32[sv_dec + Mp3Decoder.info + at.StreamInfo.format + at.AudioFormat.sample_rate]
				a1 <<= 3
				invoke _udiv64
				if res <u 4 then
					res = 4
				end
				sv_off = res // avg_frame_bytes

				// target_raw = sat_add(sv_fidx, gapless ? encoder_delay + _MP3_DECODER_DELAY : 0)
				a0 = sv_fidx
				tmp0 = mem32[sv_dec + Mp3Decoder.encoder_delay]
				tmp1 = mem32[sv_dec + Mp3Decoder.encoder_padding]
				tmp1 |= tmp0
				if tmp1 ~= 0 then
					tmp0 += _MP3_DECODER_DELAY
					a0 += tmp0
					if a0 <u sv_fidx then
						movi @a0, 0xFFFFFFFFFFFFFFFF
					end
				end
				sv_skip = a0

				// mp3_frame = target_raw / spf; rem = target_raw % spf
				a1 = mem32[sv_dec + Mp3Decoder.spf]
				invoke _udiv64
				tmp0 = res // target mp3 frame
				tmp1 = tmp0
				a0 = mem32[sv_dec + Mp3Decoder.spf]
				tmp1 *= a0
				sv_skip -= tmp1 // sub-frame remainder

				// Pre-roll 2 MP3 frames for bit reservoir priming
				if tmp0 >=u 2 then
					tmp0 -= 2
					tmp1 = mem32[sv_dec + Mp3Decoder.spf]
					tmp1 <<= 1
					sv_skip += tmp1
				else
					tmp1 = tmp0
					a0 = mem32[sv_dec + Mp3Decoder.spf]
					tmp1 *= a0
					sv_skip += tmp1
					tmp0 = 0
				end

				// Guard avg_frame_bytes * mp3_frame + first_frame_off against u64 overflow
				// and clamp to file_size (or max positive i64 if file_size is unknown)
				mem64[stack + frame.mp3_frame] = tmp0
				a0 = mem64[sv_dec + Mp3Decoder.file_size]
				if a0 == 0 then
					movi @a0, 0x7FFFFFFFFFFFFFFF
				end
				mem64[stack + frame.limit] = a0
				tmp1 = mem64[sv_dec + Mp3Decoder.first_frame_off]
				if tmp1 >=u a0 then
					sv_off = a0
				else
					a0 -= tmp1
					a1 = sv_off
					invoke _udiv64
					tmp0 = mem64[stack + frame.mp3_frame]
					if tmp0 >u res then
						sv_off = mem64[stack + frame.limit]
					else
						sv_off *= tmp0
						tmp1 = mem64[sv_dec + Mp3Decoder.first_frame_off]
						sv_off += tmp1
					end
				end
			end

			.do_seek:
			a0 = mem64[sv_dec + Mp3Decoder.src]
			a1 = sv_off
			a2 = at.SeekWhence.SET
			invoke astream.source_seek
			if res <s 0 then
				goto .done
			end

			// Reset streaming & DSP state
			tmp0 = 0
			mem32[sv_dec + Mp3Decoder.in_pos] = tmp0:32
			mem32[sv_dec + Mp3Decoder.in_len] = tmp0:32
			mem32[sv_dec + Mp3Decoder.in_eof] = tmp0:32
			mem32[sv_dec + Mp3Decoder.res_len] = tmp0:32
			mem32[sv_dec + Mp3Decoder.pcm_pos] = tmp0:32
			mem32[sv_dec + Mp3Decoder.pcm_len] = tmp0:32
			mem32[sv_dec + Mp3Decoder.skip_frames] = sv_skip:32
			mem64[sv_dec + Mp3Decoder.cur_frame] = sv_fidx

			// Zero synth V & prev_blck overlap
			movi @a0, _SCR_SYNTH_V
			a0 += sv_scr
			a1 = 8192 + 4608
			invoke _zero_bytes

			res = at.Status.OK
			.done:
		end
		ret
	end

// ---- 7. reset ----

// reset(arg0=dec) -> ret0=Status
align 16
reset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		a1 = 0
		tail_invoke seek
	end

// ---- 8. fill_decoder_ops ----

// fill_decoder_ops(arg0=out_ops)
align 16
fill_decoder_ops:
	do
		let ops @ abi.arg0, tmp @ abi.t0

		if ops == 0 then
			ret
		end
		tmp = at.CodecId.MP3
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

end
