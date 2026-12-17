// std/audio/vorbis.asm — Layer 1: Freestanding Vorbis I Audio Decoder
// Dependencies: std/audio/types.asm, std/audio/ogg.asm, std/enc/bitstream.asm, std/math_f64_bits.asm
// Zero OS imports, zero syscalls, zero heap, zero hidden globals, 0 bytes on import, pin-safe.
// Regions: rodata, text

module_version 1, 0, 0

import "types.asm" as at
import "ogg.asm" as ogg
import "../enc/bitstream.asm" as bs
import "../math_f64_bits.asm" as fb

// ============================================================================
// Public Constants
// ============================================================================

OK              = 0
ERR_INVALID     = -1
ERR_HEADER      = -2
ERR_CORRUPT     = -3
ERR_UNSUPPORTED = -4
ERR_BUFFER      = -5

SCRATCH_BYTES        = 786432
STREAM_SCRATCH_BYTES = 917504

// ============================================================================
// Internal Limits & Scratch Buffer Layout (total < 768 KiB)
// ============================================================================

_MAX_CODEBOOKS  = 64
_MAX_HUFF_NODES = 32768
_MAX_VQ_VALS    = 16384
_MAX_FLOORS     = 8
_MAX_RESIDUES   = 8
_MAX_MAPPINGS   = 8
_MAX_MODES      = 64
_MAX_BLOCKSIZE  = 8192
_MAX_HALF_N     = 4096
_MAX_QUARTER_N  = 2048
_MAX_PKT_BYTES  = 16384

_HUFF_EMPTY = 0x7FFFFFFF

// Codebook descriptor (40 bytes)
_CB_SIZE      = 40
_CB_DIM       = 0
_CB_LTYPE     = 2
_CB_SEQP      = 3
_CB_ENTRIES   = 4
_CB_TREE_OFF  = 8
_CB_VQ_OFF    = 12
_CB_LVALS     = 16
_CB_MIN_VAL   = 24
_CB_DELTA_VAL = 32

// Floor 1 descriptor (1024 bytes)
_FL_SIZE       = 1024
_FL_PARTS      = 0
_FL_MAX_CLS    = 1
_FL_MULT       = 2
_FL_RBITS      = 3
_FL_NUM_VALS   = 4
_FL_PART_CLS   = 8
_FL_CLS_DIM    = 40
_FL_CLS_SUB    = 56
_FL_CLS_MBOOK  = 72
_FL_CLS_SBOOK  = 88
_FL_XLIST      = 344

// Residue descriptor (1088 bytes)
_RES_SIZE      = 1088
_RES_TYPE      = 0
_RES_CLASSES   = 2
_RES_CBOOK     = 4
_RES_BEGIN     = 8
_RES_END       = 12
_RES_PSIZE     = 16
_RES_BOOKS     = 24

// Mapping descriptor (128 bytes)
_MAP_SIZE      = 128
_MAP_SUBMAPS   = 0
_MAP_CSTEPS    = 1
_MAP_MUX       = 2
_MAP_SUB_FL    = 8
_MAP_SUB_RES   = 24
_MAP_CMAG      = 40
_MAP_CANG      = 72

// Mode descriptor (4 bytes)
_MODE_SIZE      = 4
_MODE_BLOCKFLAG = 0
_MODE_MAPPING   = 1

// Scratch offsets (all 16-byte aligned)
_OFF_CBS         = 0
_OFF_HUFF_NODES  = 2560
_OFF_VQ_MULTS    = 264704
_OFF_FLOORS      = 330240
_OFF_RESIDUES    = 338432
_OFF_MAPPINGS    = 347136
_OFF_MODES       = 348160
_OFF_PREV_PCM    = 348416
_OFF_SPEC        = 413952
_OFF_IMDCT_RE    = 479488
_OFF_IMDCT_IM    = 495872
_OFF_TIME_BUF    = 512256
_OFF_WIN_BUF     = 577792
_OFF_PART_CLS    = 643328
_OFF_FLOOR_Y     = 651520
_OFF_FLOOR_STEP2 = 653568
_OFF_FLOOR_ORDER = 654080
_OFF_FLOOR_CURVE = 654592
_OFF_PKT_BUF     = 662784
_OFF_CODE_LENS   = 679168
_OFF_TW_COS      = 695552
_OFF_TW_SIN      = 711936
_OFF_TW_META     = 728320
_OFF_END         = 728352

_STREAM_OGG_OFF   = 786432
_STREAM_OGG_CAP   = 65536
_STREAM_PCM_OFF   = 851968
_STREAM_PCM_BYTES = 65536

assert _OFF_END <= SCRATCH_BYTES
assert _STREAM_OGG_OFF == SCRATCH_BYTES
assert _STREAM_OGG_OFF + _STREAM_OGG_CAP == _STREAM_PCM_OFF
assert _STREAM_PCM_OFF + _STREAM_PCM_BYTES == STREAM_SCRATCH_BYTES

// IEEE-754 f64 constants
_F64_HALF_PI   = 0x3FF921FB54442D18
_F64_EIGHTH    = 0x3FC0000000000000
_F64_SCALE_I16 = 0x40DFFF8000000000
_F64_NEG_32768 = 0xC0E0000000000000
_F64_POS_32767 = 0x40DFFF8000000000

// ============================================================================
// Public Structs
// ============================================================================

struct VorbisInfo, layout=c
	sample_rate:     u32
	channels:        u16
	blocksize_0:     u16
	blocksize_1:     u16
	_pad:            u16
	bitrate_nominal: u32
end

assert VorbisInfo.SIZE == 16
assert VorbisInfo.ALIGN == 4

struct VorbisDecoder, layout=c
	scratch:       ptr
	scratch_len:   usize
	sample_rate:   u32
	channels:      u16
	blocksize_0:   u16
	blocksize_1:   u16
	header_stage:  u16
	num_codebooks: u16
	num_floors:    u16
	num_residues:  u16
	num_mappings:  u16
	num_modes:     u16
	prev_n:        u16
	has_prev:      u16
	_pad0:         u16
	huff_used:     u32
	vq_used:       u32
	bitrate_nom:   u32
	total_frames:  u64
end

assert VorbisDecoder.SIZE == 64
assert VorbisDecoder.ALIGN == 8

struct DecodeDesc, layout=c
	ogg_buf:     ptr
	ogg_len:     usize
	out_pcm:     ptr
	max_frames:  usize
	scratch:     ptr
	scratch_len: usize
	out_info:    ptr
	out_is_f32:  u32
	_pad:        u32
end

assert DecodeDesc.SIZE == 64
assert DecodeDesc.ALIGN == 8

struct VorbisStream, layout=c
	ogg_st:      ogg.SourceStream
	dec:         VorbisDecoder
	info:        at.StreamInfo
	scratch:     ptr
	scratch_len: usize
	pcm_pos:     u32
	pcm_len:     u32
	opened:      u32
	eof:         u32
	cur_frame:   u64
end

assert VorbisStream.SIZE == 264
assert VorbisStream.ALIGN == 8
assert VorbisStream.ogg_st == 0
assert VorbisStream.dec == 96
assert VorbisStream.info == 160
assert VorbisStream.scratch == 224
assert VorbisStream.scratch_len == 232
assert VorbisStream.pcm_pos == 240
assert VorbisStream.pcm_len == 244
assert VorbisStream.opened == 248
assert VorbisStream.eof == 252
assert VorbisStream.cur_frame == 256

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function init(dec: *VorbisDecoder, scratch: *u8, scratch_len: usize): i64
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_header(dec: *VorbisDecoder, pkt: *const u8, pkt_len: usize): i64
contract parse_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 512
	stack_net 0
end

// hydro: function get_info(dec: *const VorbisDecoder, out_info: *VorbisInfo): bool
contract get_info
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function decode_packet_f32(dec: *VorbisDecoder, pkt: *const u8, pkt_len: usize, out_pcm: *f32, max_frames: usize): isize
contract decode_packet_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 832
	stack_net 0
end

// hydro: function decode_packet_i16(dec: *VorbisDecoder, pkt: *const u8, pkt_len: usize, out_pcm: *i16, max_frames: usize): isize
contract decode_packet_i16
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 832
	stack_net 0
end

// hydro: function decode_ogg(desc: *const DecodeDesc): isize
contract decode_ogg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1088
	stack_net 0
end

// hydro: function reset_decoder(dec: *VorbisDecoder)
contract reset_decoder
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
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

// hydro: function stream_open(st: *VorbisStream, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo): i32
contract stream_open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function stream_read_f32(st: *VorbisStream, dst: *f32, max_frames: u32): isize
contract stream_read_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function stream_read_i16(st: *VorbisStream, dst: *i16, max_frames: u32): isize
contract stream_read_i16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function stream_seek(st: *VorbisStream, frame_idx: u64): i32
contract stream_seek
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// hydro: function stream_reset(st: *VorbisStream): i32
contract stream_reset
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

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _ilog
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _udivmod64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _sdiv_trunc
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 48
	stack_net 0
end

contract _rb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 48
	stack_net 0
end

contract _float32_unpack
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

contract _lookup1_values
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _build_huff_tree
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _huff_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 112
	stack_net 0
end

contract _vq_add
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	clobbers  abi.volatile, abi.lr, flags
	stack_max 224
	stack_net 0
end

contract _parse_setup_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 448
	stack_net 0
end

contract _decode_floor1
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 224
	stack_net 0
end

contract _synth_floor1
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _decode_residue
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	clobbers  abi.volatile, abi.lr, flags
	stack_max 480
	stack_net 0
end

contract _imdct_n
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

contract _build_window
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _decode_packet_core
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 768
	stack_net 0
end

contract _stream_refill
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_net 0
end

contract _scan_last_granule
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// ============================================================================
// Read-Only Data: Vorbis I Floor 1 Inverse-dB Table (256 f64 entries)
// ============================================================================

region rodata, align=16
_vorbis_floor1_db:
	qword 0x3e7c9687b6622afb, 0x3e7e72211ef8f8a9, 0x3e8036516543d7e7, 0x3e81440778a2f267
	qword 0x3e8263446f17cce6, 0x3e83952c0cd58eca, 0x3e84daf4d264c67d, 0x3e8635e964ed21d7
	qword 0x3e87a76a0d03c211, 0x3e8930edf1ebbd1c, 0x3e8ad4046b5b3a8d, 0x3e8c9256f0e0d125
	qword 0x3e8e6daa98b1dac9, 0x3e9033f10387e90a, 0x3e91417f81cda0e3, 0x3e9260926ca81601
	qword 0x3e93924d2e3801af, 0x3e94d7e6308156d2, 0x3e9632a7eba28c35, 0x3e97a3f26fe53e3e
	qword 0x3e992d3c8a7a14c6, 0x3e9ad0159317375f, 0x3e9c8e26b27b1c76, 0x3e9e6934bb4d4b5c
	qword 0x3ea03190f63d4165, 0x3ea13ef7f04d0b3c, 0x3ea25de0c9ebf417, 0x3ea38f6eba905754
	qword 0x3ea4d4d7ff34f0c9, 0x3ea62f66e8902715, 0x3ea7a07b435dc40c, 0x3ea9298bc0a8ad1e
	qword 0x3eaacc275e149bc2, 0x3eac89f71cf7f639, 0x3eae64bf7b88fc9c, 0x3eb02f31430507db
	qword 0x3eb13c70b33dbcce, 0x3eb25b2f81424048, 0x3eb38c90a69c41f5, 0x3eb4d1ca333d469d
	qword 0x3eb62c265614cb96, 0x3eb79d0492afa13e, 0x3eb925db8394117f, 0x3ebac839bb6ff310
	qword 0x3ebc85c814319c06, 0x3ebe604ae4a73c4f, 0x3ec02cd1e16d8219, 0x3ec139e9e9960b72
	qword 0x3ec2587ea92f961a, 0x3ec389b30e8183fa, 0x3ec4cebcf131d50a, 0x3ec628e647e481cf
	qword 0x3ec7998e7a00983e, 0x3ec9222bbf8839d4, 0x3ecac44cab293d49, 0x3ecc8199c260b179
	qword 0x3ece5bd6f9789de3, 0x3ed02a72e52ab835, 0x3ed13763745fa14e, 0x3ed255ce33a11459
	qword 0x3ed386d5d8eaee6d, 0x3ed4cbb018b3fc7e, 0x3ed625a6aa4b41a8, 0x3ed79618d1e898de
	qword 0x3ed91e7c88392e32, 0x3edac0602ea8c425, 0x3edc7d6bf643225b, 0x3ede5763b0231d50
	qword 0x3ee028143d593589, 0x3ee134dd61ad5f98, 0x3ee2531e2096bb06, 0x3ee383f913eb6280
	qword 0x3ee4c8a3b0cd2d93, 0x3ee6226792655cf1, 0x3ee792a3b68d6588, 0x3ee91acdebb9cfce
	qword 0x3eeabc7437dba671, 0x3eec793ee11b02e2, 0x3eee52f11dc30c62, 0x3ef025b5e9f8fa17
	qword 0x3ef13257b17f464f, 0x3ef2506e70108a1f, 0x3ef3811cb16fff01, 0x3ef4c597b273f7af
	qword 0x3ef61f28e40d1141, 0x3ef78f2f165764ba, 0x3ef9171fc6daeba5, 0x3efab888e9f1172e
	qword 0x3efc75124a9cce3f, 0x3efe4e7f0d919e97, 0x3f002357f2137677, 0x3f012fd2507b5fcb
	qword 0x3f024dbf2c9caa8c, 0x3f037e40c3105d6f, 0x3f04c28c364964ee, 0x3f061beab9a5c4da
	qword 0x3f078bbaf1469675, 0x3f0913723784a046, 0x3f0ab49e318f20b6, 0x3f0c70e65b3ecbe8
	qword 0x3f0e4a0dbee3c959, 0x3f1020fa5689d8be, 0x3f112d4d5905124e, 0x3f124b104584b0e0
	qword 0x3f137b6539d86e85, 0x3f14bf8128125194, 0x3f1618ad0a63aafb, 0x3f178847548cadd8
	qword 0x3f190fc52c1f5430, 0x3f1ab0b3fd1e2986, 0x3f1c6cbb1bccc89c, 0x3f1e459d0e8a59a5
	qword 0x3f201e9d175c20eb, 0x3f212ac8b51eddf7, 0x3f224861c39469da, 0x3f23788a15c83241
	qword 0x3f24bc76909a8a62, 0x3f26156fdaacaa05, 0x3f2784d44029aae5, 0x3f290c18a4ab0763
	qword 0x3f2aacca670197e1, 0x3f2c6890531a1178, 0x3f2e412d09b7029d, 0x3f301c402525a8ad
	qword 0x3f312844815f1c37, 0x3f3245b3af97a23c, 0x3f3375af6cdd2886, 0x3f34b96c5c1782a7
	qword 0x3f36123318e92876, 0x3f378161a285f41a, 0x3f39086cbb8b2020, 0x3f3aa8e154d60585
	qword 0x3f3c64663a535960, 0x3f3e3cbda9d0eab0, 0x3f4019e390648fed, 0x3f4125c0a015fa05
	qword 0x3f424305f9103a1b, 0x3f4372d52c663e39, 0x3f44b662a086ba43, 0x3f460ef6d017e63f
	qword 0x3f477def88d33c97, 0x3f4904c14b5d7836, 0x3f4aa4f8dc98f253, 0x3f4c603cc0fa806a
	qword 0x3f4e384ef45771d6, 0x3f501787539976b3, 0x3f51233d16c2d759, 0x3f524058b07c5163
	qword 0x3f536ffb5463735c, 0x3f54b35963679130, 0x3f560bbb0038e360, 0x3f577a7de2936475
	qword 0x3f5901166a1f8f85, 0x3f5aa11103c9be43, 0x3f5c5c13e190269f, 0x3f5e33e0e94a9810
	qword 0x3f60152b71840cfc, 0x3f6120ba0661f405, 0x3f623dabbfde6830, 0x3f636d21e21517f1
	qword 0x3f64b0507b7eb7a7, 0x3f66087faecb7fd2, 0x3f67770cd3825b80, 0x3f68fd6c12520615
	qword 0x3f6a9d29a12d1990, 0x3f6c57eba4535bf3, 0x3f6e2f73782c3d74, 0x3f7012cfe4a4f2ce
	qword 0x3f711e373ab94051, 0x3f723aff2f758e77, 0x3f736a48ddba3bee, 0x3f74ad481d063d5f
	qword 0x3f760544d9100b98, 0x3f77739c470279d6, 0x3f78f9c243f4dbe6, 0x3f7a9942e37db3f8
	qword 0x3f7c53c3f766287e, 0x3f7e2b06abfb21f3, 0x3f801074b48b4c1f, 0x3f811bb4d994700a
	qword 0x3f8238530d003426, 0x3f8367704073a75b, 0x3f84aa401ec2d292, 0x3f86020a714816c5
	qword 0x3f87702c2f554f8a, 0x3f88f618ff0810f9, 0x3f8a955caf3eada1, 0x3f8c4f9cf6456c1b
	qword 0x3f8e269a84b7458d, 0x3f900e19da57e0f9, 0x3f911932ce55db4b, 0x3f9235a74e2f854b
	qword 0x3f9364980db0f635, 0x3f94a738ad5f6301, 0x3f95fed099cfb92a, 0x3f976cbc96c9b08e
	qword 0x3f98f2704a6add44, 0x3f9a91771c7d4a6a, 0x3f9c4b767e950ef9, 0x3f9e222f101f182f
	qword 0x3fa00bbf597a4d57, 0x3fa116b12d9b29f9, 0x3fa232fbef93e5ea, 0x3fa361c04a999274
	qword 0x3fa4a4319a7934ed, 0x3fa5fb97296ba300, 0x3fa7694d904576c6, 0x3fa8eec80e0ffce7
	qword 0x3faa8d92132c4674, 0x3fac4750aa1a22f4, 0x3fae1dc4362555fb, 0x3fb0096532ce7837
	qword 0x3fb1142fde7b3135, 0x3fb23050fc5810f4, 0x3fb35ee8f72d7c18, 0x3fb4a12afb89d737
	qword 0x3fb5f85e3149e02f, 0x3fb765defdb80d5e, 0x3fb8eb20680804ba, 0x3fba89ad934ba1bf
	qword 0x3fbc432b78d4a80d, 0x3fbe195a192616c0, 0x3fc0070b6208dea1, 0x3fc111aee98cf6f4
	qword 0x3fc22da66be50075, 0x3fc35c120f213026, 0x3fc49e24d9284fd5, 0x3fc5f525b16a70b7
	qword 0x3fc76270e36cf74f, 0x3fc8e7794b706bce, 0x3fca85c9ae096834, 0x3fcc3f06d0ff8c68
	qword 0x3fce14f07d0030d2, 0x3fd004b1eb75038d, 0x3fd10f2e666fcb95, 0x3fd22afc37c96ff6
	qword 0x3fd3593b859225b2, 0x3fd49b1f154409f0, 0x3fd5f1edae18d792, 0x3fd75f035b294675
	qword 0x3fd8e3d2ad8c6ab2, 0x3fda81e669d6de49, 0x3fdc3ae2d4f6e7d3, 0x3fde1087a22050d8
	qword 0x3fe00258cac76402, 0x3fe10cae33da7806, 0x3fe228526f0da9e2, 0x3fe356656762e5a8
	qword 0x3fe49819ccdab99f, 0x3fe5eeb626423402, 0x3fe75b964e608b30, 0x3fe8e02ca5fb51c5
	qword 0x3fea7e03a67dadab, 0x3fec36bf69e2c7b6, 0x3fee0c1f5d93590e, 0x3ff0000000000000

_vorbis_fl1_ranges:
	word 256, 128, 86, 64
end

// ============================================================================
// Code
// ============================================================================

region text, align=16

// _ilog(x: u32) -> u32
_ilog:
	do
		let x @ abi.arg0, v @ abi.arg1, r0 @ abi.ret0
		v:32 = x:32
		r0 = 0
		while v ~= 0 do
			r0 += 1
			v >>= 1
		end
		ret
	end

// _udivmod64(num: u64, den: u64) -> (quot: u64, rem: u64)
_udivmod64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let n @ abi.arg2, d @ abi.arg3, cnt @ abi.arg4
		let bit @ abi.t0, rem @ abi.t1, quot @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1

		n = num
		d = den
		if d == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		quot = 0
		rem = 0
		cnt = 64
		while cnt ~= 0 do
			rem <<= 1
			bit = n
			bit >>= 63
			rem |= bit
			n <<= 1
			quot <<= 1
			if rem >=u d then
				rem -= d
				quot |= 1
			end
			cnt -= 1
		end
		r0 := quot
		r1 := rem
		ret
	end

// _sdiv_trunc(num: i64, den: i64) -> i64 (truncates toward zero, den > 0)
_sdiv_trunc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_neg @ abi.s0

		frame save abi.lr, abi.s0, align 16
			s_neg = 0
			if a0 <s 0 then
				s_neg = 1
				a0 = -a0
			end
			invoke _udivmod64
			if s_neg ~= 0 then
				r0 = -r0
			end
		end
		ret
	end

// _rb(br: *bs.BitReader, nbits: u32) -> (val: u32, ok: bool)
_rb:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a1:32 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		frame save abi.lr, align 16
			invoke bs.read_lsb
		end
		ret
	end

// _float32_unpack(val: u32) -> f64 bits
_float32_unpack:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
		let s_mant @ abi.s0, s_exp @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			t0:32 = a0:32
			s_mant = t0
			movi @a1, 0x1FFFFF
			s_mant &= a1
			s_exp = t0
			movi @a1, 0x7FE00000
			s_exp &= a1
			s_exp >>= 21
			movi @a1, 788
			s_exp -= a1
			a1 = t0
			a1 >>= 31
			if a1 ~= 0 then
				s_mant = -s_mant
			end

			a0 = s_mant
			invoke fb.from_i64
			s_mant := r0

			a0 = s_exp
			invoke fb.from_i64
			a0 := r0
			invoke fb.exp2

			a1 := r0
			a0 = s_mant
			invoke fb.mul
		end
		ret
	end

// _lookup1_values(entries: u32, dim: u32) -> u32
_lookup1_values:
	do
		let entries @ abi.arg0, dim @ abi.arg1
		let ent @ abi.arg2, d @ abi.arg3
		let r @ abi.arg4, prod @ abi.arg5
		let i @ abi.t0, nxt @ abi.t1, r0 @ abi.ret0

		ent:32 = entries:32
		d:32 = dim:32
		if d == 0 then
			r0 = 0
			ret
		end
		if d == 1 then
			r0 := ent
			ret
		end
		r = 0
		while i == i do
			nxt = r
			nxt += 1
			prod = 1
			i = 0
			while i <u d do
				prod *= nxt
				if prod >u ent then
					goto .l1_done
				end
				i += 1
			end
			if prod >u ent then
				goto .l1_done
			end
			r = nxt
		end
		.l1_done:
		r0 := r
		ret
	end

// _build_huff_tree(dec: *VorbisDecoder, entries: u32) -> tree_off (i32) or -1
// Reads codeword lengths from scratch + _OFF_CODE_LENS[0..entries)
_build_huff_tree:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_dec @ abi.s0, s_ent @ abi.s1, s_base @ abi.s2
		let s_nodes @ abi.s3, s_sym @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(markers: u32[36], tree_off: u32, node_cnt: u32, clen: u32, entry_cw: u32), align 16
			s_dec = a0
			s_ent:32 = a1:32
			s_base = mem64[s_dec + VorbisDecoder.scratch]

			// Zero markers[0..35]
			addr_stack @a0, frame.markers
			t0 = 0
			t1 = 0
			while t0 <u 36 do
				mem32[a0 + t0 * 4] = t1
				t0 += 1
			end

			t0 = mem32[s_dec + VorbisDecoder.huff_used]
			movi @t1, _MAX_HUFF_NODES
			if t0 >=u t1 then
				r0 = -1
				goto .bh_done
			end
			mem32[stack + frame.tree_off] = t0
			t1 = 1
			mem32[stack + frame.node_cnt] = t1

			// Pointer to this codebook's node array
			movi @a2, _OFF_HUFF_NODES
			s_nodes = s_base
			s_nodes += a2
			a2 = t0
			a2 <<= 3
			s_nodes += a2

			// Initialize root node [0] = (_HUFF_EMPTY, _HUFF_EMPTY)
			movi @t1, _HUFF_EMPTY
			mem32[s_nodes] = t1
			mem32[s_nodes + 4] = t1

			// Iterate over symbols 0..entries-1
			s_sym = 0
			while s_sym <u s_ent do
				movi @a2, _OFF_CODE_LENS
				a2 += s_base
				t0 = mem8[a2 + s_sym]
				if t0 == 0 then
					goto .bh_next_sym
				end
				if t0 >u 32 then
					r0 = -1
					goto .bh_done
				end
				mem32[stack + frame.clen] = t0

				// entry = markers[clen]
				addr_stack @a0, frame.markers
				a2 = mem32[a0 + t0 * 4]
				mem32[stack + frame.entry_cw] = a2

				// Align codeword MSB to bit 31: a2 <<= (32 - clen)
				a0 = 32
				a0 -= t0
				while a0 ~= 0 do
					a2:32 <<= 1
					a0 -= 1
				end

				// Insert codeword into binary tree from MSB down to bit 0
				a3 = 0 // cur node index
				t1 = t0
				while t1 ~= 0 do
					t1 -= 1
					a0:32 = a2:32
					a0:32 >>= 31
					a2:32 <<= 1

					// node_ptr = s_nodes + a3 * 8 + a0 * 4
					a1 = a3
					a1 <<= 3
					a1 += s_nodes
					if a0 ~= 0 then
						a1 += 4
					end

					if t1 == 0 then
						// Leaf: ~s_sym
						a0 = s_sym
						a0 = ~a0
						mem32[a1] = a0
					else
						a0 = mem32[a1]
						movi @t0, _HUFF_EMPTY
						if a0:32 == t0:32 then
							// Allocate new internal node
							a0 = mem32[stack + frame.node_cnt]
							t0 = mem32[stack + frame.tree_off]
							t0 += a0
							movi @a3, _MAX_HUFF_NODES
							if t0 >=u a3 then
								r0 = -1
								goto .bh_done
							end
							mem32[a1] = a0
							// Init new node
							a3 = a0
							a3 <<= 3
							a3 += s_nodes
							movi @t0, _HUFF_EMPTY
							mem32[a3] = t0
							mem32[a3 + 4] = t0
							t0 = a0
							t0 += 1
							mem32[stack + frame.node_cnt] = t0
							a3 = a0
						else
							a3:32 = a0:32
						end
					end
				end

				// Update markers[clen..1]
				addr_stack @a3, frame.markers
				t0 = mem32[stack + frame.clen]
				while t0 ~= 0 do
					a0 = mem32[a3 + t0 * 4]
					a1 = a0
					a1 &= 1
					if a1 ~= 0 then
						if t0 == 1 then
							a0 += 1
							mem32[a3 + 4] = a0
						else
							a2 = t0
							a2 -= 1
							a0 = mem32[a3 + a2 * 4]
							a0 <<= 1
							mem32[a3 + t0 * 4] = a0
						end
						break
					end
					a0 += 1
					mem32[a3 + t0 * 4] = a0
					t0 -= 1
				end

				// Propagate markers[clen+1..32]
				t0 = mem32[stack + frame.clen]
				t0 += 1
				a2 = mem32[stack + frame.entry_cw]
				while t0 <=u 32 do
					a0 = mem32[a3 + t0 * 4]
					a1 = a0
					a1 >>= 1
					if a1:32 == a2:32 then
						a2:32 = a0:32
						t1 = t0
						t1 -= 1
						a1 = mem32[a3 + t1 * 4]
						a1 <<= 1
						mem32[a3 + t0 * 4] = a1
						t0 += 1
					else
						break
					end
				end

				.bh_next_sym:
				s_sym += 1
			end

			// Commit huff_used
			t0 = mem32[stack + frame.tree_off]
			t1 = mem32[stack + frame.node_cnt]
			a0 = t0
			a0 += t1
			mem32[s_dec + VorbisDecoder.huff_used] = a0
			r0:32 = t0:32
			.bh_done:
		end
		ret
	end

// _huff_decode(dec: *VorbisDecoder, cb_idx: u32, br: *bs.BitReader) -> sym (i32) or -1
_huff_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_nodes @ abi.s0, s_br @ abi.s1, s_cur @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_br = a2
			t0 = mem64[a0 + VorbisDecoder.scratch]
			// cb_ptr = scratch + _OFF_CBS + cb_idx * _CB_SIZE
			t1:32 = a1:32
			a2 = _CB_SIZE
			t1 *= a2
			t1 += t0
			a1 = mem32[t1 + _CB_TREE_OFF]
			a1 <<= 3
			movi @a2, _OFF_HUFF_NODES
			s_nodes = t0
			s_nodes += a2
			s_nodes += a1

			s_cur = 0
			while s_br == s_br do
				a0 = s_br
				a1 = 1
				invoke bs.read_lsb
				if r1 == 0 then
					r0 = -1
					goto .hd_done
				end
				t0 = s_cur
				t0 <<= 3
				t0 += s_nodes
				if r0 ~= 0 then
					t0 += 4
				end
				t1 = mem32[t0]
				movi @t0, _HUFF_EMPTY
				if t1:32 == t0:32 then
					r0 = -1
					goto .hd_done
				end
				t1 = sext32(t1)
				if t1 <s 0 then
					t1 = ~t1
					r0 := t1
					goto .hd_done
				end
				s_cur = t1
			end
			r0 = -1
			.hd_done:
		end
		ret
	end

// _vq_add(dec, cb_idx, sym, dst_f64, step, cur_off_and_max)
// arg5 packs: low32 = cur_off, high32 = max_idx
_vq_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_cb @ abi.s0, s_vq @ abi.s1, s_dst @ abi.s2
		let s_j @ abi.s3, s_last @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym: u64, idx_div: u64, step: u64, cur_off: u64, max_idx: u64, dim: u64, lvals: u64, ltype: u64, seqp: u64), align 16
			t0 = mem64[a0 + VorbisDecoder.scratch]
			t1:32 = a1:32
			a1 = _CB_SIZE
			t1 *= a1
			s_cb = t0
			s_cb += t1

			movi @t1, _OFF_VQ_MULTS
			s_vq = t0
			s_vq += t1
			t1 = mem32[s_cb + _CB_VQ_OFF]
			t1 <<= 2
			s_vq += t1

			s_dst = a3
			a2:32 = a2:32
			mem64[stack + frame.sym] = a2
			a4:32 = a4:32
			mem64[stack + frame.step] = a4

			t0:32 = a5:32
			mem64[stack + frame.cur_off] = t0
			t1 = a5
			t1 >>= 32
			mem64[stack + frame.max_idx] = t1

			t0 = mem16[s_cb + _CB_DIM]
			mem64[stack + frame.dim] = t0
			t0 = mem32[s_cb + _CB_LVALS]
			mem64[stack + frame.lvals] = t0
			t0 = mem8[s_cb + _CB_LTYPE]
			mem64[stack + frame.ltype] = t0
			t0 = mem8[s_cb + _CB_SEQP]
			mem64[stack + frame.seqp] = t0

			t0 = 1
			mem64[stack + frame.idx_div] = t0
			s_last = 0 // f64 0.0
			s_j = 0

			while s_j == s_j do
				t0 = mem64[stack + frame.dim]
				if s_j >=u t0 then
					break
				end

				// Compute multiplicand index
				t1 = mem64[stack + frame.ltype]
				if t1 == 1 then
					a0 = mem64[stack + frame.sym]
					a1 = mem64[stack + frame.idx_div]
					invoke _udivmod64
					a0 := r0
					a1 = mem64[stack + frame.lvals]
					invoke _udivmod64
					t0 := r1
					// idx_div *= lvals
					a0 = mem64[stack + frame.idx_div]
					a1 = mem64[stack + frame.lvals]
					a0 *= a1
					mem64[stack + frame.idx_div] = a0
				else
					t0 = mem64[stack + frame.sym]
					t1 = mem64[stack + frame.dim]
					t0 *= t1
					t0 += s_j
				end

				// v = mults[t0] * delta_val + min_val + last
				a0 = mem32[s_vq + t0 * 4]
				invoke fb.from_i64
				a0 := r0
				a1 = mem64[s_cb + _CB_DELTA_VAL]
				invoke fb.mul
				a0 := r0
				a1 = mem64[s_cb + _CB_MIN_VAL]
				invoke fb.add
				a0 := r0
				a1 = s_last
				invoke fb.add

				t0 = mem64[stack + frame.seqp]
				if t0 ~= 0 then
					s_last := r0
				end

				// idx = cur_off + s_j * step
				t0 = mem64[stack + frame.step]
				t0 *= s_j
				t1 = mem64[stack + frame.cur_off]
				t0 += t1
				t1 = mem64[stack + frame.max_idx]
				if t0 <u t1 then
					a1 := r0
					a0 = mem64[s_dst + t0 * 8]
					invoke fb.add
					t0 = mem64[stack + frame.step]
					t0 *= s_j
					t1 = mem64[stack + frame.cur_off]
					t0 += t1
					mem64[s_dst + t0 * 8] = r0
				end

				s_j += 1
			end
		end
		ret
	end

// _parse_setup_header(dec: *VorbisDecoder, pkt: *const u8, pkt_len: usize) -> i64
_parse_setup_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_dec @ abi.s0, s_base @ abi.s1, s_i @ abi.s2
		let s_j @ abi.s3, s_ptr @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(br: bs.BitReader, cnt: u64, ent: u64, dim: u64, ltype: u64, vbits: u64, cur_len: u64, cur_ent: u64, sparse: u64, tmp0: u64, tmp1: u64, tmp2: u64), align 16
			s_dec = a0
			s_base = mem64[s_dec + VorbisDecoder.scratch]

			// Init BitReader after 7-byte header (0x05 "vorbis")
			addr_stack @a0, frame.br
			a1 += 7
			a2 -= 7
			invoke bs.reader_init

			// ---- 1. Codebooks ----
			addr_stack @a0, frame.br
			a1 = 8
			invoke _rb
			if r1 == 0 then
				goto .ps_err
			end
			t0 = r0
			t0 += 1
			if t0 >u _MAX_CODEBOOKS then
				goto .ps_unsup
			end
			mem16[s_dec + VorbisDecoder.num_codebooks] = t0
			mem64[stack + frame.cnt] = t0

			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.cnt]
				if s_i >=u t0 then
					break
				end

				// Sync 0x564342
				addr_stack @a0, frame.br
				a1 = 24
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				movi @t0, 0x564342
				if r0:32 ~= t0:32 then
					goto .ps_err
				end

				// dim (16), entries (24)
				addr_stack @a0, frame.br
				a1 = 16
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 == 0 then
					goto .ps_err
				end
				mem64[stack + frame.dim] = r0

				addr_stack @a0, frame.br
				a1 = 24
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				movi @t0, _MAX_PKT_BYTES
				if r0 >u t0 then
					goto .ps_unsup
				end
				mem64[stack + frame.ent] = r0

				// s_ptr = codebook descriptor
				s_ptr = s_i
				a2 = _CB_SIZE
				s_ptr *= a2
				s_ptr += s_base
				t0 = mem64[stack + frame.dim]
				mem16[s_ptr + _CB_DIM] = t0
				t0 = mem64[stack + frame.ent]
				mem32[s_ptr + _CB_ENTRIES] = t0

				// Zero code_lens[0..ent)
				movi @t1, _OFF_CODE_LENS
				t1 += s_base
				s_j = 0
				a2 = 0
				while s_j <u t0 do
					mem8[t1 + s_j] = a2
					s_j += 1
				end

				// ordered (1)
				addr_stack @a0, frame.br
				a1 = 1
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 == 0 then
					// Unordered: sparse (1)
					addr_stack @a0, frame.br
					a1 = 1
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					mem64[stack + frame.sparse] = r0
					s_j = 0
					while s_dec == s_dec do
						t0 = mem64[stack + frame.ent]
						if s_j >=u t0 then
							break
						end
						t1 = mem64[stack + frame.sparse]
						if t1 ~= 0 then
							addr_stack @a0, frame.br
							a1 = 1
							invoke _rb
							if r1 == 0 then
								goto .ps_err
							end
							if r0 == 0 then
								goto .ps_cb_next_j
							end
						end
						addr_stack @a0, frame.br
						a1 = 5
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						r0 += 1
						movi @t1, _OFF_CODE_LENS
						t1 += s_base
						mem8[t1 + s_j] = r0
						.ps_cb_next_j:
						s_j += 1
					end
				else
					// Ordered lengths
					addr_stack @a0, frame.br
					a1 = 5
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					r0 += 1
					mem64[stack + frame.cur_len] = r0
					t0 = 0
					mem64[stack + frame.cur_ent] = t0
					while s_dec == s_dec do
						t0 = mem64[stack + frame.cur_ent]
						t1 = mem64[stack + frame.ent]
						if t0 >=u t1 then
							break
						end
						a0 = t1
						a0 -= t0
						invoke _ilog
						a1 := r0
						addr_stack @a0, frame.br
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						t0 = mem64[stack + frame.cur_ent]
						t1 = mem64[stack + frame.ent]
						a2 = t0
						a2 += r0
						if a2 >u t1 then
							goto .ps_err
						end
						mem64[stack + frame.cur_ent] = a2
						movi @a1, _OFF_CODE_LENS
						a1 += s_base
						s_j = mem64[stack + frame.cur_len]
						while t0 <u a2 do
							mem8[a1 + t0] = s_j
							t0 += 1
						end
						s_j += 1
						mem64[stack + frame.cur_len] = s_j
					end
				end

				// Build Huffman tree for this codebook
				a0 = s_dec
				a1 = mem64[stack + frame.ent]
				invoke _build_huff_tree
				r0 = sext32(r0)
				if r0 <s 0 then
					goto .ps_err
				end
				mem32[s_ptr + _CB_TREE_OFF] = r0

				// lookup_type (4)
				addr_stack @a0, frame.br
				a1 = 4
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 >u 2 then
					goto .ps_err
				end
				mem8[s_ptr + _CB_LTYPE] = r0
				mem64[stack + frame.ltype] = r0
				t0 = 0
				mem8[s_ptr + _CB_SEQP] = t0
				mem32[s_ptr + _CB_VQ_OFF] = t0
				mem32[s_ptr + _CB_LVALS] = t0
				mem64[s_ptr + _CB_MIN_VAL] = t0
				mem64[s_ptr + _CB_DELTA_VAL] = t0

				if r0 ~= 0 then
					addr_stack @a0, frame.br
					a1 = 32
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					a0 := r0
					invoke _float32_unpack
					mem64[s_ptr + _CB_MIN_VAL] = r0

					addr_stack @a0, frame.br
					a1 = 32
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					a0 := r0
					invoke _float32_unpack
					mem64[s_ptr + _CB_DELTA_VAL] = r0

					addr_stack @a0, frame.br
					a1 = 4
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					r0 += 1
					mem64[stack + frame.vbits] = r0

					addr_stack @a0, frame.br
					a1 = 1
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					mem8[s_ptr + _CB_SEQP] = r0

					t0 = mem64[stack + frame.ltype]
					if t0 == 1 then
						a0 = mem64[stack + frame.ent]
						a1 = mem64[stack + frame.dim]
						invoke _lookup1_values
						mem64[stack + frame.tmp0] = r0
					else
						t0 = mem64[stack + frame.ent]
						t1 = mem64[stack + frame.dim]
						t0 *= t1
						mem64[stack + frame.tmp0] = t0
					end

					t0 = mem32[s_dec + VorbisDecoder.vq_used]
					t1 = mem64[stack + frame.tmp0]
					a0 = t0
					a0 += t1
					movi @a1, _MAX_VQ_VALS
					if a0 >u a1 then
						goto .ps_unsup
					end
					mem32[s_ptr + _CB_VQ_OFF] = t0
					mem32[s_ptr + _CB_LVALS] = t1
					mem32[s_dec + VorbisDecoder.vq_used] = a0

					// Read lookup_values multiplicands
					s_j = 0
					while s_dec == s_dec do
						t1 = mem64[stack + frame.tmp0]
						if s_j >=u t1 then
							break
						end
						addr_stack @a0, frame.br
						a1 = mem64[stack + frame.vbits]
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						t0 = mem32[s_ptr + _CB_VQ_OFF]
						t0 += s_j
						t0 <<= 2
						movi @t1, _OFF_VQ_MULTS
						t1 += s_base
						mem32[t1 + t0] = r0
						s_j += 1
					end
				end

				s_i += 1
			end

			// ---- 2. Time Domain Transforms ----
			addr_stack @a0, frame.br
			a1 = 6
			invoke _rb
			if r1 == 0 then
				goto .ps_err
			end
			s_i = r0
			s_i += 1
			while s_i ~= 0 do
				addr_stack @a0, frame.br
				a1 = 16
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 0 then
					goto .ps_err
				end
				s_i -= 1
			end

			// ---- 3. Floors (Floor 1) ----
			addr_stack @a0, frame.br
			a1 = 6
			invoke _rb
			if r1 == 0 then
				goto .ps_err
			end
			t0 = r0
			t0 += 1
			if t0 >u _MAX_FLOORS then
				goto .ps_unsup
			end
			mem16[s_dec + VorbisDecoder.num_floors] = t0
			mem64[stack + frame.cnt] = t0

			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.cnt]
				if s_i >=u t0 then
					break
				end
				addr_stack @a0, frame.br
				a1 = 16
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 1 then
					goto .ps_unsup
				end

				movi @t0, _OFF_FLOORS
				s_ptr = s_base
				s_ptr += t0
				t1 = s_i
				t1 <<= 10
				s_ptr += t1

				// partitions (5)
				addr_stack @a0, frame.br
				a1 = 5
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				mem8[s_ptr + _FL_PARTS] = r0
				mem64[stack + frame.tmp0] = r0 // parts

				// partition_class_list[0..parts) and find max_class
				t0 = 0
				mem64[stack + frame.tmp1] = t0 // max_class (plus 1)
				s_j = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.tmp0]
					if s_j >=u t0 then
						break
					end
					addr_stack @a0, frame.br
					a1 = 4
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					a2 = _FL_PART_CLS
					a2 += s_j
					mem8[s_ptr + a2] = r0
					t1 = r0
					t1 += 1
					a2 = mem64[stack + frame.tmp1]
					if t1 >u a2 then
						mem64[stack + frame.tmp1] = t1
					end
					s_j += 1
				end
				t0 = mem64[stack + frame.tmp1]
				mem8[s_ptr + _FL_MAX_CLS] = t0

				// Read class definitions 0..max_class-1
				s_j = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.tmp1]
					if s_j >=u t0 then
						break
					end
					addr_stack @a0, frame.br
					a1 = 3
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					r0 += 1
					a2 = _FL_CLS_DIM
					a2 += s_j
					mem8[s_ptr + a2] = r0

					addr_stack @a0, frame.br
					a1 = 2
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					a2 = _FL_CLS_SUB
					a2 += s_j
					mem8[s_ptr + a2] = r0
					mem64[stack + frame.tmp2] = r0 // csub

					if r0 ~= 0 then
						addr_stack @a0, frame.br
						a1 = 8
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						t0 = mem16[s_dec + VorbisDecoder.num_codebooks]
						if r0 >=u t0 then
							goto .ps_err
						end
					else
						r0 = 0
					end
					a2 = _FL_CLS_MBOOK
					a2 += s_j
					mem8[s_ptr + a2] = r0

					// Read (1 << csub) subclass books
					t1 = mem64[stack + frame.tmp2]
					a2 = 1
					while t1 ~= 0 do
						a2 <<= 1
						t1 -= 1
					end
					mem64[stack + frame.cur_ent] = a2 // 1 << csub
					t0 = 0
					mem64[stack + frame.cur_len] = t0 // k
					while s_dec == s_dec do
						t0 = mem64[stack + frame.cur_len]
						t1 = mem64[stack + frame.cur_ent]
						if t0 >=u t1 then
							break
						end
						addr_stack @a0, frame.br
						a1 = 8
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						if r0 ~= 0 then
							r0 -= 1
							t0 = mem16[s_dec + VorbisDecoder.num_codebooks]
							if r0 >=u t0 then
								goto .ps_err
							end
						else
							r0 = -1
						end
						// store at _FL_CLS_SBOOK + (s_j * 8 + k) * 2
						a2 = s_j
						a2 <<= 3
						t0 = mem64[stack + frame.cur_len]
						a2 += t0
						a2 <<= 1
						a2 += _FL_CLS_SBOOK
						mem16[s_ptr + a2] = r0
						t0 += 1
						mem64[stack + frame.cur_len] = t0
					end
					s_j += 1
				end

				// multiplier (2) + 1, rangebits (4)
				addr_stack @a0, frame.br
				a1 = 2
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				r0 += 1
				mem8[s_ptr + _FL_MULT] = r0

				addr_stack @a0, frame.br
				a1 = 4
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				mem8[s_ptr + _FL_RBITS] = r0
				mem64[stack + frame.vbits] = r0

				// xlist[0] = 0, xlist[1] = 1 << rangebits
				t0 = 0
				mem16[s_ptr + _FL_XLIST] = t0
				t1 = 1
				a2 = r0
				while a2 ~= 0 do
					t1 <<= 1
					a2 -= 1
				end
				mem16[s_ptr + _FL_XLIST + 2] = t1
				t0 = 2
				mem64[stack + frame.cur_ent] = t0 // nv = 2

				// Read partition xlist values
				s_j = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.tmp0]
					if s_j >=u t0 then
						break
					end
					a2 = _FL_PART_CLS
					a2 += s_j
					t1 = mem8[s_ptr + a2]
					a2 = _FL_CLS_DIM
					a2 += t1
					t1 = mem8[s_ptr + a2]
					mem64[stack + frame.cur_len] = t1
					while s_dec == s_dec do
						t1 = mem64[stack + frame.cur_len]
						if t1 == 0 then
							break
						end
						t1 -= 1
						mem64[stack + frame.cur_len] = t1
						addr_stack @a0, frame.br
						a1 = mem64[stack + frame.vbits]
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						t0 = mem64[stack + frame.cur_ent]
						if t0 >=u 256 then
							goto .ps_err
						end
						a2 = t0
						a2 <<= 1
						a2 += _FL_XLIST
						mem16[s_ptr + a2] = r0
						t0 += 1
						mem64[stack + frame.cur_ent] = t0
					end
					s_j += 1
				end
				t0 = mem64[stack + frame.cur_ent]
				mem16[s_ptr + _FL_NUM_VALS] = t0

				s_i += 1
			end

			// ---- 4. Residues ----
			addr_stack @a0, frame.br
			a1 = 6
			invoke _rb
			if r1 == 0 then
				goto .ps_err
			end
			t0 = r0
			t0 += 1
			if t0 >u _MAX_RESIDUES then
				goto .ps_unsup
			end
			mem16[s_dec + VorbisDecoder.num_residues] = t0
			mem64[stack + frame.cnt] = t0

			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.cnt]
				if s_i >=u t0 then
					break
				end
				movi @t0, _OFF_RESIDUES
				s_ptr = s_base
				s_ptr += t0
				t1 = s_i
				a0 = _RES_SIZE
				t1 *= a0
				s_ptr += t1

				addr_stack @a0, frame.br
				a1 = 16
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 >u 2 then
					goto .ps_err
				end
				mem16[s_ptr + _RES_TYPE] = r0

				addr_stack @a0, frame.br
				a1 = 24
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				mem32[s_ptr + _RES_BEGIN] = r0

				addr_stack @a0, frame.br
				a1 = 24
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				mem32[s_ptr + _RES_END] = r0

				addr_stack @a0, frame.br
				a1 = 24
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				r0 += 1
				mem32[s_ptr + _RES_PSIZE] = r0

				addr_stack @a0, frame.br
				a1 = 6
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				r0 += 1
				mem16[s_ptr + _RES_CLASSES] = r0
				mem64[stack + frame.tmp0] = r0 // classes

				addr_stack @a0, frame.br
				a1 = 8
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				t0 = mem16[s_dec + VorbisDecoder.num_codebooks]
				if r0 >=u t0 then
					goto .ps_err
				end
				mem16[s_ptr + _RES_CBOOK] = r0

				// Read cascade bitmasks temporarily into code_lens[0..classes)
				s_j = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.tmp0]
					if s_j >=u t0 then
						break
					end
					addr_stack @a0, frame.br
					a1 = 3
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					mem64[stack + frame.tmp1] = r0 // lo
					addr_stack @a0, frame.br
					a1 = 1
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					if r0 ~= 0 then
						addr_stack @a0, frame.br
						a1 = 5
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						r0 <<= 3
					else
						r0 = 0
					end
					t1 = mem64[stack + frame.tmp1]
					r0 |= t1
					movi @a2, _OFF_CODE_LENS
					a2 += s_base
					mem8[a2 + s_j] = r0
					s_j += 1
				end

				// Read books[class][pass] (init to -1)
				s_j = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.tmp0]
					if s_j >=u t0 then
						break
					end
					movi @a2, _OFF_CODE_LENS
					a2 += s_base
					t1 = mem8[a2 + s_j]
					mem64[stack + frame.tmp2] = t1 // casc
					t0 = 0
					mem64[stack + frame.cur_len] = t0 // pass 0..7
					while s_dec == s_dec do
						t0 = mem64[stack + frame.cur_len]
						if t0 >=u 8 then
							break
						end
						t1 = mem64[stack + frame.tmp2]
						a2 = 1
						a1 = t0
						while a1 ~= 0 do
							a2 <<= 1
							a1 -= 1
						end
						t1 &= a2
						if t1 ~= 0 then
							addr_stack @a0, frame.br
							a1 = 8
							invoke _rb
							if r1 == 0 then
								goto .ps_err
							end
							t0 = mem16[s_dec + VorbisDecoder.num_codebooks]
							if r0 >=u t0 then
								goto .ps_err
							end
						else
							r0 = -1
						end
						a2 = s_j
						a2 <<= 3
						t0 = mem64[stack + frame.cur_len]
						a2 += t0
						a2 <<= 1
						a2 += _RES_BOOKS
						mem16[s_ptr + a2] = r0
						t0 += 1
						mem64[stack + frame.cur_len] = t0
					end
					s_j += 1
				end

				s_i += 1
			end

			// ---- 5. Mappings ----
			addr_stack @a0, frame.br
			a1 = 6
			invoke _rb
			if r1 == 0 then
				goto .ps_err
			end
			t0 = r0
			t0 += 1
			if t0 >u _MAX_MAPPINGS then
				goto .ps_unsup
			end
			mem16[s_dec + VorbisDecoder.num_mappings] = t0
			mem64[stack + frame.cnt] = t0

			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.cnt]
				if s_i >=u t0 then
					break
				end
				movi @t0, _OFF_MAPPINGS
				s_ptr = s_base
				s_ptr += t0
				t1 = s_i
				t1 <<= 7
				s_ptr += t1

				// mapping_type == 0
				addr_stack @a0, frame.br
				a1 = 16
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 0 then
					goto .ps_err
				end

				// submaps
				addr_stack @a0, frame.br
				a1 = 1
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 0 then
					addr_stack @a0, frame.br
					a1 = 4
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					r0 += 1
				else
					r0 = 1
				end
				mem8[s_ptr + _MAP_SUBMAPS] = r0
				mem64[stack + frame.tmp0] = r0 // submaps

				// coupling
				addr_stack @a0, frame.br
				a1 = 1
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 0 then
					addr_stack @a0, frame.br
					a1 = 8
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					r0 += 1
					if r0 >u 32 then
						goto .ps_unsup
					end
					mem8[s_ptr + _MAP_CSTEPS] = r0
					mem64[stack + frame.tmp1] = r0
					a0 = mem16[s_dec + VorbisDecoder.channels]
					a0 -= 1
					invoke _ilog
					mem64[stack + frame.vbits] = r0
					s_j = 0
					while s_dec == s_dec do
						t0 = mem64[stack + frame.tmp1]
						if s_j >=u t0 then
							break
						end
						addr_stack @a0, frame.br
						a1 = mem64[stack + frame.vbits]
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						a2 = _MAP_CMAG
						a2 += s_j
						mem8[s_ptr + a2] = r0

						addr_stack @a0, frame.br
						a1 = mem64[stack + frame.vbits]
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						a2 = _MAP_CANG
						a2 += s_j
						mem8[s_ptr + a2] = r0
						s_j += 1
					end
				else
					t0 = 0
					mem8[s_ptr + _MAP_CSTEPS] = t0
				end

				// reserved (2) == 0
				addr_stack @a0, frame.br
				a1 = 2
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 0 then
					goto .ps_err
				end

				// mux
				t0 = 0
				mem8[s_ptr + _MAP_MUX] = t0
				mem8[s_ptr + _MAP_MUX + 1] = t0
				t1 = mem64[stack + frame.tmp0]
				if t1 >u 1 then
					s_j = 0
					while s_dec == s_dec do
						t0 = mem16[s_dec + VorbisDecoder.channels]
						if s_j >=u t0 then
							break
						end
						addr_stack @a0, frame.br
						a1 = 4
						invoke _rb
						if r1 == 0 then
							goto .ps_err
						end
						t0 = mem64[stack + frame.tmp0]
						if r0 >=u t0 then
							goto .ps_err
						end
						a2 = _MAP_MUX
						a2 += s_j
						mem8[s_ptr + a2] = r0
						s_j += 1
					end
				end

				// submap time/floor/residue
				s_j = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.tmp0]
					if s_j >=u t0 then
						break
					end
					addr_stack @a0, frame.br
					a1 = 8
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					addr_stack @a0, frame.br
					a1 = 8
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					t0 = mem16[s_dec + VorbisDecoder.num_floors]
					if r0 >=u t0 then
						goto .ps_err
					end
					a2 = _MAP_SUB_FL
					a2 += s_j
					mem8[s_ptr + a2] = r0
					addr_stack @a0, frame.br
					a1 = 8
					invoke _rb
					if r1 == 0 then
						goto .ps_err
					end
					t0 = mem16[s_dec + VorbisDecoder.num_residues]
					if r0 >=u t0 then
						goto .ps_err
					end
					a2 = _MAP_SUB_RES
					a2 += s_j
					mem8[s_ptr + a2] = r0
					s_j += 1
				end

				s_i += 1
			end

			// ---- 6. Modes ----
			addr_stack @a0, frame.br
			a1 = 6
			invoke _rb
			if r1 == 0 then
				goto .ps_err
			end
			t0 = r0
			t0 += 1
			if t0 >u _MAX_MODES then
				goto .ps_unsup
			end
			mem16[s_dec + VorbisDecoder.num_modes] = t0
			mem64[stack + frame.cnt] = t0

			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.cnt]
				if s_i >=u t0 then
					break
				end
				movi @t0, _OFF_MODES
				s_ptr = s_base
				s_ptr += t0
				t1 = s_i
				t1 <<= 2
				s_ptr += t1

				addr_stack @a0, frame.br
				a1 = 1
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				mem8[s_ptr + _MODE_BLOCKFLAG] = r0

				addr_stack @a0, frame.br
				a1 = 16
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 0 then
					goto .ps_err
				end

				addr_stack @a0, frame.br
				a1 = 16
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				if r0 ~= 0 then
					goto .ps_err
				end

				addr_stack @a0, frame.br
				a1 = 8
				invoke _rb
				if r1 == 0 then
					goto .ps_err
				end
				t0 = mem16[s_dec + VorbisDecoder.num_mappings]
				if r0 >=u t0 then
					goto .ps_err
				end
				mem8[s_ptr + _MODE_MAPPING] = r0
				s_i += 1
			end

			// Framing bit == 1
			addr_stack @a0, frame.br
			a1 = 1
			invoke _rb
			if r1 == 0 then
				goto .ps_err
			end
			if r0 ~= 1 then
				goto .ps_err
			end

			r0 = OK
			goto .ps_done

			.ps_unsup:
			r0 = ERR_UNSUPPORTED
			goto .ps_done
			.ps_err:
			r0 = ERR_HEADER
			.ps_done:
		end
		ret
	end

// _decode_floor1(dec, br, fl_idx, ch_i) -> 1 nonzero, 0 zero, -1 error
_decode_floor1:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_dec @ abi.s0, s_br @ abi.s1, s_fl @ abi.s2
		let s_y @ abi.s3, s_p @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(parts: u64, off: u64, cval: u64, csub: u64, cdim: u64, cl: u64, k: u64), align 16
			s_dec = a0
			s_br = a1
			t0 = mem64[s_dec + VorbisDecoder.scratch]

			movi @t1, _OFF_FLOORS
			s_fl = t0
			s_fl += t1
			t1:32 = a2:32
			t1 <<= 10
			s_fl += t1

			movi @t1, _OFF_FLOOR_Y
			s_y = t0
			s_y += t1
			t1:32 = a3:32
			t1 <<= 10 // 256 * 4 bytes per channel
			s_y += t1

			// nonzero (1)
			a0 = s_br
			a1 = 1
			invoke _rb
			if r1 == 0 then
				r0 = 0
				goto .df_done
			end
			if r0 == 0 then
				r0 = 0
				goto .df_done
			end

			// range = _vorbis_fl1_ranges[mult - 1]
			t0 = mem8[s_fl + _FL_MULT]
			t0 -= 1
			addr.near @t1, _vorbis_fl1_ranges
			a0 = mem16[t1 + t0 * 2]
			a0 -= 1
			invoke _ilog
			mem64[stack + frame.cdim] = r0 // rbits for Y[0], Y[1]

			a1 := r0
			a0 = s_br
			invoke _rb
			if r1 == 0 then
				r0 = 0
				goto .df_done
			end
			mem32[s_y] = r0

			a0 = s_br
			a1 = mem64[stack + frame.cdim]
			invoke _rb
			if r1 == 0 then
				r0 = 0
				goto .df_done
			end
			mem32[s_y + 4] = r0

			t0 = 2
			mem64[stack + frame.off] = t0
			t0 = mem8[s_fl + _FL_PARTS]
			mem64[stack + frame.parts] = t0

			s_p = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.parts]
				if s_p >=u t0 then
					break
				end
				t1 = _FL_PART_CLS
				t1 += s_p
				t0 = mem8[s_fl + t1]
				mem64[stack + frame.cl] = t0

				t1 = _FL_CLS_DIM
				t1 += t0
				a2 = mem8[s_fl + t1]
				mem64[stack + frame.cdim] = a2

				t1 = _FL_CLS_SUB
				t1 += t0
				a2 = mem8[s_fl + t1]
				mem64[stack + frame.csub] = a2

				if a2 ~= 0 then
					t1 = _FL_CLS_MBOOK
					t1 += t0
					a1 = mem8[s_fl + t1]
					a0 = s_dec
					a2 = s_br
					invoke _huff_decode
					r0 = sext32(r0)
					if r0 <s 0 then
						r0 = 0
						goto .df_done
					end
					mem64[stack + frame.cval] = r0
				else
					t0 = 0
					mem64[stack + frame.cval] = t0
				end

				t0 = 0
				mem64[stack + frame.k] = t0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.k]
					t1 = mem64[stack + frame.cdim]
					if t0 >=u t1 then
						break
					end
					// mask = (1 << csub) - 1
					t1 = mem64[stack + frame.csub]
					a2 = 1
					a3 = t1
					while a3 ~= 0 do
						a2 <<= 1
						a3 -= 1
					end
					a2 -= 1
					a3 = mem64[stack + frame.cval]
					a0 = a3
					a0 &= a2
					// cval >>= csub
					while t1 ~= 0 do
						a3 >>= 1
						t1 -= 1
					end
					mem64[stack + frame.cval] = a3

					// sb = cls_sbook[cl * 8 + a0]
					t1 = mem64[stack + frame.cl]
					t1 <<= 3
					t1 += a0
					t1 <<= 1
					t1 += _FL_CLS_SBOOK
					a1 = mem16[s_fl + t1]
					a1 = sext16(a1)
					if a1 >=s 0 then
						a0 = s_dec
						a2 = s_br
						invoke _huff_decode
						r0 = sext32(r0)
						if r0 <s 0 then
							r0 = 0
							goto .df_done
						end
					else
						r0 = 0
					end
					t0 = mem64[stack + frame.off]
					mem32[s_y + t0 * 4] = r0
					t0 += 1
					mem64[stack + frame.off] = t0

					t0 = mem64[stack + frame.k]
					t0 += 1
					mem64[stack + frame.k] = t0
				end
				s_p += 1
			end
			r0 = 1
			.df_done:
		end
		ret
	end

// _synth_floor1(dec, fl_idx, ch_i, n2)
// Synthesizes Floor 1 curve and multiplies into spec[ch_i][0..n2)
_synth_floor1:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_base @ abi.s0, s_fl @ abi.s1, s_y @ abi.s2
		let s_st2 @ abi.s3, s_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n2: u64, ch_i: u64, nv: u64, rng: u64, mult: u64, lx: u64, ly: u64, hx: u64, hy: u64, adx: u64, ady: u64, base_v: u64, sy_v: u64, err_v: u64, y_cur: u64, lo_i: u64, hi_i: u64), align 16
			s_base = mem64[a0 + VorbisDecoder.scratch]
			mem64[stack + frame.ch_i] = a2
			mem64[stack + frame.n2] = a3

			movi @t0, _OFF_FLOORS
			s_fl = s_base
			s_fl += t0
			t1:32 = a1:32
			t1 <<= 10
			s_fl += t1

			movi @t0, _OFF_FLOOR_Y
			s_y = s_base
			s_y += t0
			t1 = a2
			t1 <<= 10
			s_y += t1

			movi @t0, _OFF_FLOOR_STEP2
			s_st2 = s_base
			s_st2 += t0
			t1 = a2
			t1 <<= 8
			s_st2 += t1

			t0 = mem16[s_fl + _FL_NUM_VALS]
			mem64[stack + frame.nv] = t0
			t1 = mem8[s_fl + _FL_MULT]
			mem64[stack + frame.mult] = t1
			t1 -= 1
			addr.near @a0, _vorbis_fl1_ranges
			t1 = mem16[a0 + t1 * 2]
			mem64[stack + frame.rng] = t1

			// step2[0] = 1, step2[1] = 1
			t1 = 1
			mem8[s_st2] = t1
			mem8[s_st2 + 1] = t1

			// Step 1: amplitude decoding for i = 2..nv-1
			s_i = 2
			while s_base == s_base do
				t0 = mem64[stack + frame.nv]
				if s_i >=u t0 then
					break
				end

				// Find low_neighbor (lo_i) and high_neighbor (hi_i) in 0..s_i-1
				t0 = 0
				mem64[stack + frame.lo_i] = t0
				t0 = 1
				mem64[stack + frame.hi_i] = t0
				a2 = s_i
				a2 <<= 1
				a2 += _FL_XLIST
				a2 = mem16[s_fl + a2] // xi

				a0 = 0
				while a0 <u s_i do
					a1 = a0
					a1 <<= 1
					a1 += _FL_XLIST
					t0 = mem16[s_fl + a1] // xj
					if t0 <u a2 then
						t1 = mem64[stack + frame.lo_i]
						t1 <<= 1
						t1 += _FL_XLIST
						t1 = mem16[s_fl + t1]
						if t0 >=u t1 then
							mem64[stack + frame.lo_i] = a0
						end
					end
					if t0 >u a2 then
						t1 = mem64[stack + frame.hi_i]
						t1 <<= 1
						t1 += _FL_XLIST
						t1 = mem16[s_fl + t1]
						if t0 <=u t1 then
							mem64[stack + frame.hi_i] = a0
						end
					end
					a0 += 1
				end

				// render_point(x0, y0, x1, y1, xi)
				t0 = mem64[stack + frame.lo_i]
				t1 = t0
				t1 <<= 1
				t1 += _FL_XLIST
				a0 = mem16[s_fl + t1] // x0
				a1 = mem32[s_y + t0 * 4]
				a1 = sext32(a1) // y0
				mem64[stack + frame.lx] = a0
				mem64[stack + frame.ly] = a1

				t0 = mem64[stack + frame.hi_i]
				t1 = t0
				t1 <<= 1
				t1 += _FL_XLIST
				a0 = mem16[s_fl + t1] // x1
				a1 = mem32[s_y + t0 * 4]
				a1 = sext32(a1) // y1
				mem64[stack + frame.hx] = a0
				mem64[stack + frame.hy] = a1

				// dy = abs(y1 - y0)
				t0 = mem64[stack + frame.hy]
				t1 = mem64[stack + frame.ly]
				a0 = t0
				a0 -= t1
				if a0 <s 0 then
					a0 = -a0
				end
				// err = dy * (xi - x0)
				a2 = s_i
				a2 <<= 1
				a2 += _FL_XLIST
				a2 = mem16[s_fl + a2]
				t1 = mem64[stack + frame.lx]
				a2 -= t1
				a0 *= a2
				// adx = x1 - x0
				a1 = mem64[stack + frame.hx]
				a1 -= t1
				invoke _udivmod64
				// pred = (y1 >= y0) ? (y0 + off) : (y0 - off)
				t0 = mem64[stack + frame.hy]
				t1 = mem64[stack + frame.ly]
				if t0 >=s t1 then
					t1 += r0
				else
					t1 -= r0
				end
				// t1 = pred
				a0 = mem32[s_y + s_i * 4] // val
				if a0 == 0 then
					a1 = 0
					mem8[s_st2 + s_i] = a1
					mem32[s_y + s_i * 4] = t1
				else
					a1 = 1
					t0 = mem64[stack + frame.lo_i]
					mem8[s_st2 + t0] = a1
					t0 = mem64[stack + frame.hi_i]
					mem8[s_st2 + t0] = a1
					mem8[s_st2 + s_i] = a1

					// highroom = rng - pred, lowroom = pred
					a2 = mem64[stack + frame.rng]
					a2 -= t1 // highroom
					a3 = t1 // lowroom
					if a3 <s a2 then
						t0 = a3
					else
						t0 = a2
					end
					t0 <<= 1 // room

					if a0 >=s t0 then
						if a2 >s a3 then
							// val - lowroom + pred == val
							a1 = a0
						else
							// pred - val + highroom - 1
							a1 = t1
							a1 -= a0
							a1 += a2
							a1 -= 1
						end
					else
						t0 = a0
						t0 &= 1
						if t0 ~= 0 then
							// pred - (val + 1) / 2
							a1 = a0
							a1 += 1
							a1 >>= 1
							a0 = t1
							a0 -= a1
							a1 = a0
						else
							// pred + val / 2
							a1 = a0
							a1 >>= 1
							a1 += t1
						end
					end
					mem32[s_y + s_i * 4] = a1
				end

				s_i += 1
			end

			// Step 2: sort indices 0..nv-1 by xlist (insertion sort)
			movi @a2, _OFF_FLOOR_ORDER
			a2 += s_base
			t0 = mem64[stack + frame.nv]
			s_i = 0
			while s_i <u t0 do
				mem16[a2 + s_i * 2] = s_i
				s_i += 1
			end
			s_i = 1
			while s_i <u t0 do
				a0 = mem16[a2 + s_i * 2] // key idx
				a1 = a0
				a1 <<= 1
				a1 += _FL_XLIST
				a1 = mem16[s_fl + a1] // xlist[key]
				a3 = s_i
				while a3 ~= 0 do
					t1 = a3
					t1 -= 1
					t0 = mem16[a2 + t1 * 2]
					t1 = t0
					t1 <<= 1
					t1 += _FL_XLIST
					t1 = mem16[s_fl + t1]
					if t1 <=u a1 then
						break
					end
					mem16[a2 + a3 * 2] = t0
					a3 -= 1
				end
				mem16[a2 + a3 * 2] = a0
				t0 = mem64[stack + frame.nv]
				s_i += 1
			end

			// Step 3: render_line into _OFF_FLOOR_CURVE[0..n2)
			a0 = mem16[a2] // order[0]
			t0 = mem32[s_y + a0 * 4]
			t0 = sext32(t0)
			t1 = mem64[stack + frame.mult]
			t0 *= t1
			mem64[stack + frame.ly] = t0
			t0 = 0
			mem64[stack + frame.lx] = t0
			mem64[stack + frame.hx] = t0

			s_i = 1
			while s_base == s_base do
				t0 = mem64[stack + frame.nv]
				if s_i >=u t0 then
					break
				end
				movi @a2, _OFF_FLOOR_ORDER
				a2 += s_base
				a0 = mem16[a2 + s_i * 2] // idx
				t1 = mem8[s_st2 + a0]
				if t1 ~= 0 then
					t0 = mem32[s_y + a0 * 4]
					t0 = sext32(t0)
					t1 = mem64[stack + frame.mult]
					t0 *= t1
					mem64[stack + frame.hy] = t0

					t1 = a0
					t1 <<= 1
					t1 += _FL_XLIST
					t1 = mem16[s_fl + t1]
					mem64[stack + frame.hx] = t1

					// dy = hy - ly, adx = hx - lx, ady = abs(dy)
					a0 = mem64[stack + frame.hy]
					a1 = mem64[stack + frame.ly]
					a0 -= a1 // dy
					a2 = a0
					if a2 <s 0 then
						a2 = -a2
					end
					mem64[stack + frame.ady] = a2

					a1 = mem64[stack + frame.hx]
					t0 = mem64[stack + frame.lx]
					a1 -= t0 // adx
					mem64[stack + frame.adx] = a1

					// base = trunc(dy / adx)
					invoke _sdiv_trunc
					mem64[stack + frame.base_v] = r0

					// sy = (dy < 0) ? base - 1 : base + 1
					a0 = mem64[stack + frame.hy]
					a1 = mem64[stack + frame.ly]
					t0 = mem64[stack + frame.base_v]
					if a0 <s a1 then
						t0 -= 1
					else
						t0 += 1
					end
					mem64[stack + frame.sy_v] = t0

					// ady -= abs(base) * adx
					t0 = mem64[stack + frame.base_v]
					if t0 <s 0 then
						t0 = -t0
					end
					t1 = mem64[stack + frame.adx]
					t0 *= t1
					a2 = mem64[stack + frame.ady]
					a2 -= t0
					mem64[stack + frame.ady] = a2

					// Bresenham line
					a0 = mem64[stack + frame.lx] // x
					a1 = mem64[stack + frame.ly] // y
					a2 = 0 // err
					movi @a3, _OFF_FLOOR_CURVE
					a3 += s_base
					t0 = mem64[stack + frame.n2]
					if a0 <u t0 then
						mem16[a3 + a0 * 2] = a1
					end
					a0 += 1
					while s_base == s_base do
						t1 = mem64[stack + frame.hx]
						if a0 >=u t1 then
							break
						end
						t1 = mem64[stack + frame.ady]
						a2 += t1
						t1 = mem64[stack + frame.adx]
						if a2 >=s t1 then
							a2 -= t1
							t1 = mem64[stack + frame.sy_v]
							a1 += t1
						else
							t1 = mem64[stack + frame.base_v]
							a1 += t1
						end
						if a0 <u t0 then
							mem16[a3 + a0 * 2] = a1
						end
						a0 += 1
					end

					t0 = mem64[stack + frame.hx]
					mem64[stack + frame.lx] = t0
					t0 = mem64[stack + frame.hy]
					mem64[stack + frame.ly] = t0
				end
				s_i += 1
			end

			// Fill tail [hx..n2) with ly
			movi @a3, _OFF_FLOOR_CURVE
			a3 += s_base
			a0 = mem64[stack + frame.hx]
			a1 = mem64[stack + frame.ly]
			t0 = mem64[stack + frame.n2]
			while a0 <u t0 do
				mem16[a3 + a0 * 2] = a1
				a0 += 1
			end

			// Step 4: Multiply spec[ch_i][0..n2) by FLOOR1_FROMDB[clamp(curve[i], 0, 255)]
			movi @t0, _OFF_SPEC
			s_y = s_base
			s_y += t0
			t1 = mem64[stack + frame.ch_i]
			t1 <<= 15 // 4096 * 8 bytes per channel
			s_y += t1

			addr.near @s_st2, _vorbis_floor1_db
			movi @s_fl, _OFF_FLOOR_CURVE
			s_fl += s_base
			s_i = 0
			while s_base == s_base do
				t0 = mem64[stack + frame.n2]
				if s_i >=u t0 then
					break
				end
				t1 = mem16[s_fl + s_i * 2]
				t1 = sext16(t1)
				if t1 <s 0 then
					t1 = 0
				elseif t1 >s 255 then
					t1 = 255
				end
				a0 = mem64[s_y + s_i * 8]
				a1 = mem64[s_st2 + t1 * 8]
				invoke fb.mul
				mem64[s_y + s_i * 8] = r0
				s_i += 1
			end
		end
		ret
	end

// _decode_residue(dec, br, res_idx, n2, ch_mask, ch_info)
// ch_mask: bit 0 = decode ch0, bit 1 = decode ch1
// ch_info: low8 = ch_cnt (1 or 2), bits 8..15 = ch0, bits 16..23 = ch1
_decode_residue:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_dec @ abi.s0, s_br @ abi.s1, s_res @ abi.s2
		let s_pass @ abi.s3, s_pc @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n2: u64, ch_mask: u64, ch_cnt: u64, ch0: u64, ch1: u64, rtype: u64, actual_sz: u64, r_beg: u64, psize: u64, parts: u64, classes: u64, cbook: u64, c_dim: u64, k: u64, jc: u64, j: u64, bk: u64, cb_dim: u64, step: u64, dst: u64, base: u64), align 16
			s_dec = a0
			s_br = a1
			t0 = mem64[s_dec + VorbisDecoder.scratch]
			mem64[stack + frame.base] = t0

			movi @t1, _OFF_RESIDUES
			s_res = t0
			s_res += t1
			t1:32 = a2:32
			a0 = _RES_SIZE
			t1 *= a0
			s_res += t1

			mem64[stack + frame.n2] = a3
			mem64[stack + frame.ch_mask] = a4
			t0 = a5
			t0 &= 0xFF
			mem64[stack + frame.ch_cnt] = t0
			t0 = a5
			t0 >>= 8
			t0 &= 0xFF
			mem64[stack + frame.ch0] = t0
			t0 = a5
			t0 >>= 16
			t0 &= 0xFF
			mem64[stack + frame.ch1] = t0

			t0 = mem16[s_res + _RES_TYPE]
			mem64[stack + frame.rtype] = t0

			// actual_sz = (rtype == 2) ? n2 * ch_cnt : n2
			t1 = mem64[stack + frame.n2]
			if t0 == 2 then
				a0 = mem64[stack + frame.ch_cnt]
				t1 *= a0
			end
			mem64[stack + frame.actual_sz] = t1

			// r_beg = min(begin, actual_sz), r_end = min(end, actual_sz)
			a0 = mem32[s_res + _RES_BEGIN]
			if a0 >u t1 then
				a0 = t1
			end
			mem64[stack + frame.r_beg] = a0
			a1 = mem32[s_res + _RES_END]
			if a1 >u t1 then
				a1 = t1
			end
			if a1 <=u a0 then
				goto .dr_done
			end

			a0 = a1
			t0 = mem64[stack + frame.r_beg]
			a0 -= t0
			a1 = mem32[s_res + _RES_PSIZE]
			mem64[stack + frame.psize] = a1
			if a1 == 0 then
				goto .dr_done
			end
			invoke _udivmod64
			if r0 == 0 then
				goto .dr_done
			end
			mem64[stack + frame.parts] = r0

			t0 = mem16[s_res + _RES_CLASSES]
			mem64[stack + frame.classes] = t0
			t1 = mem16[s_res + _RES_CBOOK]
			mem64[stack + frame.cbook] = t1

			// c_dim = cbs[cbook].dim
			a0 = mem64[stack + frame.base]
			a1 = _CB_SIZE
			t1 *= a1
			a0 += t1
			t0 = mem16[a0 + _CB_DIM]
			mem64[stack + frame.c_dim] = t0

			// If rtype == 2, zero time_buf[0..actual_sz)
			t0 = mem64[stack + frame.rtype]
			if t0 == 2 then
				a0 = mem64[stack + frame.base]
				movi @t1, _OFF_TIME_BUF
				a0 += t1
				t1 = mem64[stack + frame.actual_sz]
				a1 = 0
				a2 = 0
				while a1 <u t1 do
					mem64[a0 + a1 * 8] = a2
					a1 += 1
				end
			end

			// 8 passes
			s_pass = 0
			while s_pass <u 8 do
				s_pc = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.parts]
					if s_pc >=u t0 then
						break
					end

					if s_pass == 0 then
						t0 = mem64[stack + frame.rtype]
						if t0 == 2 then
							// Decode 1 classword into part_cls[0][pc..pc+c_dim)
							a0 = s_dec
							a1 = mem64[stack + frame.cbook]
							a2 = s_br
							invoke _huff_decode
							r0 = sext32(r0)
							if r0 <s 0 then
								goto .dr_end_passes
							end
							a3 := r0
							t0 = mem64[stack + frame.c_dim]
							while t0 ~= 0 do
								t0 -= 1
								mem64[stack + frame.k] = t0
								a0 = a3
								a1 = mem64[stack + frame.classes]
								invoke _udivmod64
								a3 := r0
								a1 := r1
								t0 = mem64[stack + frame.k]
								a2 = s_pc
								a2 += t0
								movi @t1, _MAX_BLOCKSIZE
								if a2 <u t1 then
									a0 = mem64[stack + frame.base]
									movi @t1, _OFF_PART_CLS
									a0 += t1
									mem8[a0 + a2] = a1
								end
							end
						else
							// Type 0/1: per active channel
							t0 = 0
							mem64[stack + frame.jc] = t0
							while s_dec == s_dec do
								t0 = mem64[stack + frame.jc]
								t1 = mem64[stack + frame.ch_cnt]
								if t0 >=u t1 then
									break
								end
								a2 = mem64[stack + frame.ch_mask]
								a3 = 1
								if t0 ~= 0 then
									a3 = 2
								end
								a2 &= a3
								if a2 ~= 0 then
									a0 = s_dec
									a1 = mem64[stack + frame.cbook]
									a2 = s_br
									invoke _huff_decode
									r0 = sext32(r0)
									if r0 <s 0 then
										goto .dr_end_passes
									end
									a3 := r0
									t0 = mem64[stack + frame.c_dim]
									while t0 ~= 0 do
										t0 -= 1
										mem64[stack + frame.k] = t0
										a0 = a3
										a1 = mem64[stack + frame.classes]
										invoke _udivmod64
										a3 := r0
										a1 := r1
										t0 = mem64[stack + frame.k]
										a2 = s_pc
										a2 += t0
										movi @t1, _MAX_HALF_N
										if a2 <u t1 then
											a0 = mem64[stack + frame.base]
											movi @t1, _OFF_PART_CLS
											a0 += t1
											t1 = mem64[stack + frame.jc]
											t1 <<= 12 // 4096 per ch
											a0 += t1
											mem8[a0 + a2] = a1
										end
									end
								end
								t0 = mem64[stack + frame.jc]
								t0 += 1
								mem64[stack + frame.jc] = t0
							end
						end
					end

					// Decode c_dim partitions
					t0 = 0
					mem64[stack + frame.k] = t0
					while s_dec == s_dec do
						t0 = mem64[stack + frame.k]
						t1 = mem64[stack + frame.c_dim]
						if t0 >=u t1 then
							break
						end
						t1 = mem64[stack + frame.parts]
						if s_pc >=u t1 then
							break
						end

						t0 = mem64[stack + frame.rtype]
						if t0 == 2 then
							// Interleaved Type 2 -> time_buf
							a0 = mem64[stack + frame.base]
							movi @t1, _OFF_PART_CLS
							a0 += t1
							t0 = mem8[a0 + s_pc]
							t0 <<= 3
							t0 += s_pass
							t0 <<= 1
							t0 += _RES_BOOKS
							t1 = mem16[s_res + t0]
							t1 = sext16(t1)
							if t1 >=s 0 then
								mem64[stack + frame.bk] = t1
								a0 = mem64[stack + frame.base]
								t0 = t1
								a1 = _CB_SIZE
								t0 *= a1
								a0 += t0
								t0 = mem16[a0 + _CB_DIM]
								mem64[stack + frame.cb_dim] = t0

								a0 = mem64[stack + frame.base]
								movi @t1, _OFF_TIME_BUF
								a0 += t1
								mem64[stack + frame.dst] = a0

								t0 = 0
								mem64[stack + frame.j] = t0
								while s_dec == s_dec do
									t0 = mem64[stack + frame.j]
									t1 = mem64[stack + frame.psize]
									if t0 >=u t1 then
										break
									end
									a0 = s_dec
									a1 = mem64[stack + frame.bk]
									a2 = s_br
									invoke _huff_decode
									r0 = sext32(r0)
									if r0 <s 0 then
										goto .dr_end_passes
									end
									// _vq_add(dec, bk, sym, dst, 1, pack(off+j, actual_sz))
									a2 := r0
									a0 = s_dec
									a1 = mem64[stack + frame.bk]
									a3 = mem64[stack + frame.dst]
									a4 = 1
									t0 = mem64[stack + frame.psize]
									t0 *= s_pc
									t1 = mem64[stack + frame.r_beg]
									t0 += t1
									t1 = mem64[stack + frame.j]
									t0 += t1
									a5 = mem64[stack + frame.actual_sz]
									a5 <<= 32
									a5 |= t0
									invoke _vq_add

									t0 = mem64[stack + frame.j]
									t1 = mem64[stack + frame.cb_dim]
									t0 += t1
									mem64[stack + frame.j] = t0
								end
							end
						else
							// Type 0 or 1: per active channel
							t0 = 0
							mem64[stack + frame.jc] = t0
							while s_dec == s_dec do
								t0 = mem64[stack + frame.jc]
								t1 = mem64[stack + frame.ch_cnt]
								if t0 >=u t1 then
									break
								end
								a2 = mem64[stack + frame.ch_mask]
								a3 = 1
								if t0 ~= 0 then
									a3 = 2
								end
								a2 &= a3
								if a2 ~= 0 then
									a0 = mem64[stack + frame.base]
									movi @t1, _OFF_PART_CLS
									a0 += t1
									t1 = t0
									t1 <<= 12
									a0 += t1
									t0 = mem8[a0 + s_pc]
									t0 <<= 3
									t0 += s_pass
									t0 <<= 1
									t0 += _RES_BOOKS
									t1 = mem16[s_res + t0]
									t1 = sext16(t1)
									if t1 >=s 0 then
										mem64[stack + frame.bk] = t1
										a0 = mem64[stack + frame.base]
										t0 = t1
										a1 = _CB_SIZE
										t0 *= a1
										a0 += t0
										t0 = mem16[a0 + _CB_DIM]
										mem64[stack + frame.cb_dim] = t0

										// dst = spec[ch_list[jc]]
										t0 = mem64[stack + frame.jc]
										if t0 == 0 then
											t1 = mem64[stack + frame.ch0]
										else
											t1 = mem64[stack + frame.ch1]
										end
										t1 <<= 15
										movi @a0, _OFF_SPEC
										a1 = mem64[stack + frame.base]
										a0 += a1
										a0 += t1
										mem64[stack + frame.dst] = a0

										t0 = mem64[stack + frame.rtype]
										if t0 == 0 then
											// Type 0: step = psize / cb_dim
											a0 = mem64[stack + frame.psize]
											a1 = mem64[stack + frame.cb_dim]
											invoke _udivmod64
											mem64[stack + frame.step] = r0
											t0 = 0
											mem64[stack + frame.j] = t0
											while s_dec == s_dec do
												t0 = mem64[stack + frame.j]
												t1 = mem64[stack + frame.step]
												if t0 >=u t1 then
													break
												end
												a0 = s_dec
												a1 = mem64[stack + frame.bk]
												a2 = s_br
												invoke _huff_decode
												r0 = sext32(r0)
												if r0 <s 0 then
													goto .dr_end_passes
												end
												a2 := r0
												a0 = s_dec
												a1 = mem64[stack + frame.bk]
												a3 = mem64[stack + frame.dst]
												a4 = mem64[stack + frame.step]
												t0 = mem64[stack + frame.psize]
												t0 *= s_pc
												t1 = mem64[stack + frame.r_beg]
												t0 += t1
												t1 = mem64[stack + frame.j]
												t0 += t1
												a5 = mem64[stack + frame.n2]
												a5 <<= 32
												a5 |= t0
												invoke _vq_add

												t0 = mem64[stack + frame.j]
												t0 += 1
												mem64[stack + frame.j] = t0
											end
										else
											// Type 1
											t0 = 0
											mem64[stack + frame.j] = t0
											while s_dec == s_dec do
												t0 = mem64[stack + frame.j]
												t1 = mem64[stack + frame.psize]
												if t0 >=u t1 then
													break
												end
												a0 = s_dec
												a1 = mem64[stack + frame.bk]
												a2 = s_br
												invoke _huff_decode
												r0 = sext32(r0)
												if r0 <s 0 then
													goto .dr_end_passes
												end
												a2 := r0
												a0 = s_dec
												a1 = mem64[stack + frame.bk]
												a3 = mem64[stack + frame.dst]
												a4 = 1
												t0 = mem64[stack + frame.psize]
												t0 *= s_pc
												t1 = mem64[stack + frame.r_beg]
												t0 += t1
												t1 = mem64[stack + frame.j]
												t0 += t1
												a5 = mem64[stack + frame.n2]
												a5 <<= 32
												a5 |= t0
												invoke _vq_add

												t0 = mem64[stack + frame.j]
												t1 = mem64[stack + frame.cb_dim]
												t0 += t1
												mem64[stack + frame.j] = t0
											end
										end
									end
								end
								t0 = mem64[stack + frame.jc]
								t0 += 1
								mem64[stack + frame.jc] = t0
							end
						end

						s_pc += 1
						t0 = mem64[stack + frame.k]
						t0 += 1
						mem64[stack + frame.k] = t0
					end
				end
				s_pass += 1
			end

			.dr_end_passes:
			// If rtype == 2, deinterleave time_buf into spec[ch0] (and spec[ch1])
			t0 = mem64[stack + frame.rtype]
			if t0 == 2 then
				a0 = mem64[stack + frame.base]
				movi @t1, _OFF_TIME_BUF
				a0 += t1 // src
				a1 = mem64[stack + frame.base]
				movi @t1, _OFF_SPEC
				a1 += t1
				t0 = mem64[stack + frame.ch0]
				t0 <<= 15
				a1 += t0 // dst0

				t0 = mem64[stack + frame.ch_cnt]
				if t0 == 1 then
					a2 = 0
					t1 = mem64[stack + frame.n2]
					while a2 <u t1 do
						a3 = mem64[a0 + a2 * 8]
						mem64[a1 + a2 * 8] = a3
						a2 += 1
					end
				else
					a2 = mem64[stack + frame.base]
					movi @t1, _OFF_SPEC
					a2 += t1
					t0 = mem64[stack + frame.ch1]
					t0 <<= 15
					a2 += t0 // dst1

					a3 = 0
					t1 = mem64[stack + frame.n2]
					while a3 <u t1 do
						t0 = a3
						t0 <<= 1
						a4 = mem64[a0 + t0 * 8]
						mem64[a1 + a3 * 8] = a4
						t0 += 1
						a4 = mem64[a0 + t0 * 8]
						mem64[a2 + a3 * 8] = a4
						a3 += 1
					end
				end
			end

			.dr_done:
		end
		ret
	end

// _imdct_n(dec, spec_ptr, out_ptr, n)
// Exact O(N log N) Vorbis I IMDCT via M = N/4 radix-2 DIT FFT
_imdct_n:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_re @ abi.s0, s_im @ abi.s1, s_spec @ abi.s2
		let s_k @ abi.s3, s_m @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_p: u64, n: u64, n2: u64, tw_step: u64, f_ang: u64, f_c: u64, f_s: u64, f_a: u64, f_b: u64, length: u64, half: u64, i_idx: u64, wlen_re: u64, wlen_im: u64, w_re: u64, w_im: u64, u_re: u64, u_im: u64, v_re: u64, v_im: u64, tw_cos_p: u64, tw_sin_p: u64), align 16
			t0 = mem64[a0 + VorbisDecoder.scratch]
			movi @t1, _OFF_IMDCT_RE
			s_re = t0
			s_re += t1
			movi @t1, _OFF_IMDCT_IM
			s_im = t0
			s_im += t1
			movi @t1, _OFF_TW_COS
			a0 = t0
			a0 += t1
			mem64[stack + frame.tw_cos_p] = a0
			movi @t1, _OFF_TW_SIN
			a0 = t0
			a0 += t1
			mem64[stack + frame.tw_sin_p] = a0

			s_spec = a1
			mem64[stack + frame.out_p] = a2
			mem64[stack + frame.n] = a3
			t1 = a3
			t1 >>= 1
			mem64[stack + frame.n2] = t1
			s_m = a3
			s_m >>= 2

			// Populate cached twiddle tables if cached_tw_n != n
			movi @t1, _OFF_TW_META
			t0 += t1
			t1 = mem64[t0]
			if t1 ~= a3 then
				// tw_step = -2 * pi / N
				a0 = a3
				invoke fb.from_i64
				a1 := r0
				movi @a0, fb.TAU
				invoke fb.div
				a0 := r0
				invoke fb.neg
				mem64[stack + frame.tw_step] = r0

				s_k = 0
				while s_k <u s_m do
					a0 = s_k
					invoke fb.from_i64
					a0 := r0
					movi @a1, _F64_EIGHTH
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.tw_step]
					invoke fb.mul
					mem64[stack + frame.f_ang] = r0

					a0 := r0
					invoke fb.cos
					t0 = mem64[stack + frame.tw_cos_p]
					mem64[t0 + s_k * 8] = r0

					a0 = mem64[stack + frame.f_ang]
					invoke fb.sin
					t0 = mem64[stack + frame.tw_sin_p]
					mem64[t0 + s_k * 8] = r0

					s_k += 1
				end

				t0 = mem64[stack + frame.tw_sin_p]
				movi @t1, _OFF_TW_META - _OFF_TW_SIN
				t0 += t1
				t1 = mem64[stack + frame.n]
				mem64[t0] = t1
			end

			// 1. Pre-twiddle: Z[k] = (X[2k] + i * X[N/2-1-2k]) * exp(-i * 2pi/N * (k + 0.125))
			s_k = 0
			while s_k <u s_m do
				t0 = mem64[stack + frame.tw_cos_p]
				a0 = mem64[t0 + s_k * 8]
				mem64[stack + frame.f_c] = a0
				t0 = mem64[stack + frame.tw_sin_p]
				a0 = mem64[t0 + s_k * 8]
				mem64[stack + frame.f_s] = a0

				// a = X[2k], b = X[n2 - 1 - 2k]
				t0 = s_k
				t0 <<= 1
				a0 = mem64[s_spec + t0 * 8]
				mem64[stack + frame.f_a] = a0
				t1 = mem64[stack + frame.n2]
				t1 -= 1
				t1 -= t0
				a1 = mem64[s_spec + t1 * 8]
				mem64[stack + frame.f_b] = a1

				// re = a*c - b*s, im = a*s + b*c
				a0 = mem64[stack + frame.f_a]
				a1 = mem64[stack + frame.f_c]
				invoke fb.mul
				mem64[stack + frame.u_re] = r0
				a0 = mem64[stack + frame.f_b]
				a1 = mem64[stack + frame.f_s]
				invoke fb.mul
				a1 := r0
				a0 = mem64[stack + frame.u_re]
				invoke fb.sub
				mem64[s_re + s_k * 8] = r0

				a0 = mem64[stack + frame.f_a]
				a1 = mem64[stack + frame.f_s]
				invoke fb.mul
				mem64[stack + frame.u_re] = r0
				a0 = mem64[stack + frame.f_b]
				a1 = mem64[stack + frame.f_c]
				invoke fb.mul
				a1 := r0
				a0 = mem64[stack + frame.u_re]
				invoke fb.add
				mem64[s_im + s_k * 8] = r0

				s_k += 1
			end

			// 2. Bit-reversal permutation on M elements
			a0 = 0 // j
			s_k = 1 // i
			while s_k <u s_m do
				a1 = s_m
				a1 >>= 1 // bit
				while s_re == s_re do
					t0 = a0
					t0 &= a1
					if t0 == 0 then
						break
					end
					a0 ~= a1
					a1 >>= 1
				end
				a0 ~= a1
				if s_k <u a0 then
					t0 = mem64[s_re + s_k * 8]
					t1 = mem64[s_re + a0 * 8]
					mem64[s_re + s_k * 8] = t1
					mem64[s_re + a0 * 8] = t0
					t0 = mem64[s_im + s_k * 8]
					t1 = mem64[s_im + a0 * 8]
					mem64[s_im + s_k * 8] = t1
					mem64[s_im + a0 * 8] = t0
				end
				s_k += 1
			end

			// 3. Radix-2 DIT FFT butterflies
			t0 = 2
			mem64[stack + frame.length] = t0
			while s_re == s_re do
				t0 = mem64[stack + frame.length]
				if t0 >u s_m then
					break
				end
				t1 = t0
				t1 >>= 1
				mem64[stack + frame.half] = t1

				// ang = -2*pi / length
				a0 = t0
				invoke fb.from_i64
				a1 := r0
				movi @a0, fb.TAU
				invoke fb.div
				a0 := r0
				invoke fb.neg
				mem64[stack + frame.f_ang] = r0

				a0 := r0
				invoke fb.cos
				mem64[stack + frame.wlen_re] = r0
				a0 = mem64[stack + frame.f_ang]
				invoke fb.sin
				mem64[stack + frame.wlen_im] = r0

				t0 = 0
				mem64[stack + frame.i_idx] = t0
				while s_re == s_re do
					t0 = mem64[stack + frame.i_idx]
					if t0 >=u s_m then
						break
					end
					movi @t1, fb.ONE
					mem64[stack + frame.w_re] = t1
					t1 = 0
					mem64[stack + frame.w_im] = t1

					s_k = 0
					while s_re == s_re do
						t1 = mem64[stack + frame.half]
						if s_k >=u t1 then
							break
						end
						// idx1 = i_idx + s_k, idx2 = idx1 + half
						t0 = mem64[stack + frame.i_idx]
						t0 += s_k
						a0 = mem64[s_re + t0 * 8]
						mem64[stack + frame.u_re] = a0
						a0 = mem64[s_im + t0 * 8]
						mem64[stack + frame.u_im] = a0

						t0 += t1
						a0 = mem64[s_re + t0 * 8]
						mem64[stack + frame.f_a] = a0
						a0 = mem64[s_im + t0 * 8]
						mem64[stack + frame.f_b] = a0

						// v = Z[idx2] * w
						a0 = mem64[stack + frame.f_a]
						a1 = mem64[stack + frame.w_re]
						invoke fb.mul
						mem64[stack + frame.f_c] = r0
						a0 = mem64[stack + frame.f_b]
						a1 = mem64[stack + frame.w_im]
						invoke fb.mul
						a1 := r0
						a0 = mem64[stack + frame.f_c]
						invoke fb.sub
						mem64[stack + frame.v_re] = r0

						a0 = mem64[stack + frame.f_a]
						a1 = mem64[stack + frame.w_im]
						invoke fb.mul
						mem64[stack + frame.f_c] = r0
						a0 = mem64[stack + frame.f_b]
						a1 = mem64[stack + frame.w_re]
						invoke fb.mul
						a1 := r0
						a0 = mem64[stack + frame.f_c]
						invoke fb.add
						mem64[stack + frame.v_im] = r0

						// Z[idx1] = u + v, Z[idx2] = u - v
						a0 = mem64[stack + frame.u_re]
						a1 = mem64[stack + frame.v_re]
						invoke fb.add
						t0 = mem64[stack + frame.i_idx]
						t0 += s_k
						mem64[s_re + t0 * 8] = r0

						a0 = mem64[stack + frame.u_im]
						a1 = mem64[stack + frame.v_im]
						invoke fb.add
						t0 = mem64[stack + frame.i_idx]
						t0 += s_k
						mem64[s_im + t0 * 8] = r0

						a0 = mem64[stack + frame.u_re]
						a1 = mem64[stack + frame.v_re]
						invoke fb.sub
						t0 = mem64[stack + frame.i_idx]
						t0 += s_k
						t1 = mem64[stack + frame.half]
						t0 += t1
						mem64[s_re + t0 * 8] = r0

						a0 = mem64[stack + frame.u_im]
						a1 = mem64[stack + frame.v_im]
						invoke fb.sub
						t0 = mem64[stack + frame.i_idx]
						t0 += s_k
						t1 = mem64[stack + frame.half]
						t0 += t1
						mem64[s_im + t0 * 8] = r0

						// w *= wlen
						a0 = mem64[stack + frame.w_re]
						a1 = mem64[stack + frame.wlen_re]
						invoke fb.mul
						mem64[stack + frame.f_c] = r0
						a0 = mem64[stack + frame.w_im]
						a1 = mem64[stack + frame.wlen_im]
						invoke fb.mul
						a1 := r0
						a0 = mem64[stack + frame.f_c]
						invoke fb.sub
						mem64[stack + frame.f_s] = r0 // new w_re

						a0 = mem64[stack + frame.w_re]
						a1 = mem64[stack + frame.wlen_im]
						invoke fb.mul
						mem64[stack + frame.f_c] = r0
						a0 = mem64[stack + frame.w_im]
						a1 = mem64[stack + frame.wlen_re]
						invoke fb.mul
						a1 := r0
						a0 = mem64[stack + frame.f_c]
						invoke fb.add
						mem64[stack + frame.w_im] = r0
						t0 = mem64[stack + frame.f_s]
						mem64[stack + frame.w_re] = t0

						s_k += 1
					end

					t0 = mem64[stack + frame.i_idx]
					t1 = mem64[stack + frame.length]
					t0 += t1
					mem64[stack + frame.i_idx] = t0
				end

				t0 = mem64[stack + frame.length]
				t0 <<= 1
				mem64[stack + frame.length] = t0
			end

			// 4. Post-twiddle & unpack into out_p[0..N)
			s_spec = mem64[stack + frame.out_p]
			t0 = s_m
			t0 >>= 1
			mem64[stack + frame.half] = t0 // H = M / 2

			s_k = 0
			while s_k <u s_m do
				t0 = mem64[stack + frame.tw_cos_p]
				a0 = mem64[t0 + s_k * 8]
				mem64[stack + frame.f_c] = a0
				t0 = mem64[stack + frame.tw_sin_p]
				a0 = mem64[t0 + s_k * 8]
				mem64[stack + frame.f_s] = a0

				a0 = mem64[s_re + s_k * 8]
				mem64[stack + frame.f_a] = a0
				a0 = mem64[s_im + s_k * 8]
				mem64[stack + frame.f_b] = a0

				// g_re = a*c - b*s
				a0 = mem64[stack + frame.f_a]
				a1 = mem64[stack + frame.f_c]
				invoke fb.mul
				mem64[stack + frame.u_re] = r0
				a0 = mem64[stack + frame.f_b]
				a1 = mem64[stack + frame.f_s]
				invoke fb.mul
				a1 := r0
				a0 = mem64[stack + frame.u_re]
				invoke fb.sub
				mem64[stack + frame.v_re] = r0

				// g_im = a*s + b*c
				a0 = mem64[stack + frame.f_a]
				a1 = mem64[stack + frame.f_s]
				invoke fb.mul
				mem64[stack + frame.u_re] = r0
				a0 = mem64[stack + frame.f_b]
				a1 = mem64[stack + frame.f_c]
				invoke fb.mul
				a1 := r0
				a0 = mem64[stack + frame.u_re]
				invoke fb.add
				mem64[stack + frame.v_im] = r0

				// Quadrant unpack
				t0 = mem64[stack + frame.half]
				if s_k <u t0 then
					// n = s_k in 0..H-1:
					// y[M + 2n] = g_im, y[M - 1 - 2n] = -g_im
					// y[3M + 2n] = -g_re, y[3M - 1 - 2n] = -g_re
					a0 = mem64[stack + frame.v_im]
					a1 = a0
					movi @t1, fb.SIGN_BIT
					a1 ~= t1 // -g_im
					t0 = s_k
					t0 <<= 1
					a2 = s_m
					a2 += t0
					mem64[s_spec + a2 * 8] = a0
					a2 = s_m
					a2 -= 1
					a2 -= t0
					mem64[s_spec + a2 * 8] = a1

					a0 = mem64[stack + frame.v_re]
					a0 ~= t1 // -g_re
					a2 = s_m
					a2 += s_m
					a2 += s_m // 3M
					a3 = a2
					a3 += t0
					mem64[s_spec + a3 * 8] = a0
					a2 -= 1
					a2 -= t0
					mem64[s_spec + a2 * 8] = a0
				else
					// k = s_k - H in 0..H-1:
					// y[2k] = g_re, y[2M - 1 - 2k] = -g_re
					// y[2M + 2k] = g_im, y[4M - 1 - 2k] = g_im
					t0 = s_k
					t1 = mem64[stack + frame.half]
					t0 -= t1
					t0 <<= 1 // 2k
					movi @t1, fb.SIGN_BIT
					a0 = mem64[stack + frame.v_re]
					a1 = a0
					a1 ~= t1 // -g_re
					mem64[s_spec + t0 * 8] = a0
					a2 = s_m
					a2 <<= 1 // 2M
					a3 = a2
					a3 -= 1
					a3 -= t0
					mem64[s_spec + a3 * 8] = a1

					a0 = mem64[stack + frame.v_im]
					a3 = a2
					a3 += t0
					mem64[s_spec + a3 * 8] = a0
					a2 <<= 1 // 4M
					a2 -= 1
					a2 -= t0
					mem64[s_spec + a2 * 8] = a0
				end

				s_k += 1
			end
		end
		ret
	end

// _build_window(dec, n, left_n, right_n)
// Fills scratch + _OFF_WIN_BUF[0..n) with exact Vorbis I slope window
_build_window:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_win @ abi.s0, s_i @ abi.s1, s_ls @ abi.s2
		let s_le @ abi.s3, s_rs @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n: u64, re: u64, l_step: u64, r_step: u64, win_key: u64, meta_p: u64), align 16
			t0 = mem64[a0 + VorbisDecoder.scratch]
			movi @t1, _OFF_WIN_BUF
			s_win = t0
			s_win += t1

			movi @t1, _OFF_TW_META
			t0 += t1
			mem64[stack + frame.meta_p] = t0

			// key = (n << 32) | (left_n << 16) | right_n
			s_i = a1
			s_i <<= 32
			t1 = a2
			t1 <<= 16
			s_i |= t1
			s_i |= a3
			t1 = mem64[t0 + 8]
			if t1 == s_i then
				goto .bw_done
			end
			mem64[stack + frame.win_key] = s_i

			mem64[stack + frame.n] = a1
			// ls = n/4 - left_n/2, le = n/4 + left_n/2
			t0 = a1
			t0 >>= 2
			t1 = a2
			t1 >>= 1
			s_ls = t0
			s_ls -= t1
			s_le = t0
			s_le += t1

			// rs = 3*n/4 - right_n/2, re = 3*n/4 + right_n/2
			t0 = a1
			t0 >>= 2
			t1 = t0
			t0 += t1
			t0 += t1 // 3*n/4
			t1 = a3
			t1 >>= 1
			s_rs = t0
			s_rs -= t1
			t0 += t1
			mem64[stack + frame.re] = t0

			// l_step = pi / (2 * left_n), r_step = pi / (2 * right_n)
			a0 = a2
			a0 <<= 1
			invoke fb.from_i64
			a1 := r0
			movi @a0, fb.PI
			invoke fb.div
			mem64[stack + frame.l_step] = r0

			a0 = a3
			a0 <<= 1
			invoke fb.from_i64
			a1 := r0
			movi @a0, fb.PI
			invoke fb.div
			mem64[stack + frame.r_step] = r0

			// [0..ls) = 0.0
			s_i = 0
			t0 = 0
			while s_i <u s_ls do
				mem64[s_win + s_i * 8] = t0
				s_i += 1
			end

			// [ls..le) = sin(pi/2 * sin(l_step * (i - ls + 0.5))^2)
			while s_i <u s_le do
				a0 = s_i
				a0 -= s_ls
				invoke fb.from_i64
				a0 := r0
				movi @a1, fb.HALF
				invoke fb.add
				a0 := r0
				a1 = mem64[stack + frame.l_step]
				invoke fb.mul
				a0 := r0
				invoke fb.sin
				a0 := r0
				a1 := r0
				invoke fb.mul
				a0 := r0
				movi @a1, _F64_HALF_PI
				invoke fb.mul
				a0 := r0
				invoke fb.sin
				mem64[s_win + s_i * 8] = r0
				s_i += 1
			end

			// [le..rs) = 1.0
			movi @t0, fb.ONE
			while s_i <u s_rs do
				mem64[s_win + s_i * 8] = t0
				s_i += 1
			end

			// [rs..re) = sin(pi/2 * sin(r_step * (i - rs + 0.5) + pi/2)^2)
			while s_win == s_win do
				t0 = mem64[stack + frame.re]
				if s_i >=u t0 then
					break
				end
				a0 = s_i
				a0 -= s_rs
				invoke fb.from_i64
				a0 := r0
				movi @a1, fb.HALF
				invoke fb.add
				a0 := r0
				a1 = mem64[stack + frame.r_step]
				invoke fb.mul
				a0 := r0
				movi @a1, _F64_HALF_PI
				invoke fb.add
				a0 := r0
				invoke fb.sin
				a0 := r0
				a1 := r0
				invoke fb.mul
				a0 := r0
				movi @a1, _F64_HALF_PI
				invoke fb.mul
				a0 := r0
				invoke fb.sin
				mem64[s_win + s_i * 8] = r0
				s_i += 1
			end

			// [re..n) = 0.0
			t0 = 0
			while s_win == s_win do
				t1 = mem64[stack + frame.n]
				if s_i >=u t1 then
					break
				end
				mem64[s_win + s_i * 8] = t0
				s_i += 1
			end

			t0 = mem64[stack + frame.meta_p]
			t1 = mem64[stack + frame.win_key]
			mem64[t0 + 8] = t1
			.bw_done:
		end
		ret
	end

// _decode_packet_core(dec, pkt, pkt_len, out_pcm, max_frames, is_f32) -> frames_decoded or negative err
_decode_packet_core:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_dec @ abi.s0, s_base @ abi.s1, s_map @ abi.s2
		let s_i @ abi.s3, s_n @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(br: bs.BitReader, out_pcm: u64, max_frames: u64, is_f32: u64, chs: u64, n2: u64, left_n: u64, right_n: u64, no_res: u64, floor_nz: u64, sm: u64, out_len: u64, prev_n: u64, c_shift: u64, cur_ch: u64, f_m: u64, f_a: u64, f_s: u64, tmp_p: u64), align 16
			s_dec = a0
			mem64[stack + frame.out_pcm] = a3
			mem64[stack + frame.max_frames] = a4
			mem64[stack + frame.is_f32] = a5

			if s_dec == 0 then
				r0 = ERR_INVALID
				goto .dp_done
			end
			t0 = mem16[s_dec + VorbisDecoder.header_stage]
			if t0 ~= 3 then
				r0 = ERR_HEADER
				goto .dp_done
			end
			if a1 == 0 then
				r0 = ERR_INVALID
				goto .dp_done
			end
			if a2 == 0 then
				r0 = 0
				goto .dp_done
			end
			if a4 ~= 0 then
				if a3 == 0 then
					r0 = ERR_INVALID
					goto .dp_done
				end
			end

			s_base = mem64[s_dec + VorbisDecoder.scratch]
			t0 = mem16[s_dec + VorbisDecoder.channels]
			mem64[stack + frame.chs] = t0

			addr_stack @a0, frame.br
			invoke bs.reader_init

			// Audio packet type bit == 0
			addr_stack @a0, frame.br
			a1 = 1
			invoke _rb
			if r1 == 0 then
				r0 = ERR_CORRUPT
				goto .dp_done
			end
			if r0 ~= 0 then
				r0 = ERR_CORRUPT
				goto .dp_done
			end

			// mode_idx = rb(ilog(num_modes - 1))
			a0 = mem16[s_dec + VorbisDecoder.num_modes]
			a0 -= 1
			invoke _ilog
			a1 := r0
			addr_stack @a0, frame.br
			invoke _rb
			if r1 == 0 then
				r0 = ERR_CORRUPT
				goto .dp_done
			end
			t0 = mem16[s_dec + VorbisDecoder.num_modes]
			if r0 >=u t0 then
				r0 = ERR_CORRUPT
				goto .dp_done
			end

			// Lookup mode
			movi @t0, _OFF_MODES
			t0 += s_base
			t1 = r0
			t1 <<= 2
			t0 += t1
			a2 = mem8[t0 + _MODE_BLOCKFLAG]
			a3 = mem8[t0 + _MODE_MAPPING]

			// s_map = mappings[a3]
			movi @t0, _OFF_MAPPINGS
			s_map = s_base
			s_map += t0
			t1 = a3
			t1 <<= 7
			s_map += t1

			if a2 ~= 0 then
				s_n = mem16[s_dec + VorbisDecoder.blocksize_1]
				addr_stack @a0, frame.br
				a1 = 1
				invoke _rb
				if r1 == 0 then
					r0 = ERR_CORRUPT
					goto .dp_done
				end
				if r0 ~= 0 then
					t0 = mem16[s_dec + VorbisDecoder.blocksize_1]
				else
					t0 = mem16[s_dec + VorbisDecoder.blocksize_0]
				end
				t0 >>= 1
				mem64[stack + frame.left_n] = t0

				addr_stack @a0, frame.br
				a1 = 1
				invoke _rb
				if r1 == 0 then
					r0 = ERR_CORRUPT
					goto .dp_done
				end
				if r0 ~= 0 then
					t0 = mem16[s_dec + VorbisDecoder.blocksize_1]
				else
					t0 = mem16[s_dec + VorbisDecoder.blocksize_0]
				end
				t0 >>= 1
				mem64[stack + frame.right_n] = t0
			else
				s_n = mem16[s_dec + VorbisDecoder.blocksize_0]
				t0 = s_n
				t0 >>= 1
				mem64[stack + frame.left_n] = t0
				mem64[stack + frame.right_n] = t0
			end
			t0 = s_n
			t0 >>= 1
			mem64[stack + frame.n2] = t0

			// 1. Floor decode for each channel
			t0 = 0
			mem64[stack + frame.no_res] = t0
			mem64[stack + frame.floor_nz] = t0
			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.chs]
				if s_i >=u t0 then
					break
				end
				t1 = _MAP_MUX
				t1 += s_i
				a2 = mem8[s_map + t1]
				t1 = _MAP_SUB_FL
				t1 += a2
				a2 = mem8[s_map + t1]
				a0 = s_dec
				addr_stack @a1, frame.br
				a3 = s_i
				invoke _decode_floor1
				t0 = 1
				if s_i ~= 0 then
					t0 = 2
				end
				if r0 == 0 then
					t1 = mem64[stack + frame.no_res]
					t1 |= t0
					mem64[stack + frame.no_res] = t1
				else
					t1 = mem64[stack + frame.floor_nz]
					t1 |= t0
					mem64[stack + frame.floor_nz] = t1
				end
				s_i += 1
			end

			// Propagate coupling nonzero into no_res
			t0 = mem8[s_map + _MAP_CSTEPS]
			s_i = 0
			while s_i <u t0 do
				a2 = _MAP_CMAG
				a2 += s_i
				a0 = mem8[s_map + a2]
				a2 = _MAP_CANG
				a2 += s_i
				a1 = mem8[s_map + a2]
				a2 = 1
				if a0 ~= 0 then
					a2 = 2
				end
				a3 = 1
				if a1 ~= 0 then
					a3 = 2
				end
				t1 = mem64[stack + frame.no_res]
				// If either mag or ang has residue (bit == 0), clear both bits
				r0 = a2
				r0 |= a3
				r1 = t1
				r1 &= r0
				if r1 ~= r0 then
					r0 = ~r0
					t1 &= r0
					mem64[stack + frame.no_res] = t1
				end
				s_i += 1
			end

			// Zero spec[0..chs)[0..n2)
			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.chs]
				if s_i >=u t0 then
					break
				end
				movi @a0, _OFF_SPEC
				a0 += s_base
				t1 = s_i
				t1 <<= 15
				a0 += t1
				a1 = 0
				a2 = 0
				t1 = mem64[stack + frame.n2]
				while a1 <u t1 do
					mem64[a0 + a1 * 8] = a2
					a1 += 1
				end
				s_i += 1
			end

			// 2. Residue decode per submap
			t0 = 0
			mem64[stack + frame.sm] = t0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.sm]
				t1 = mem8[s_map + _MAP_SUBMAPS]
				if t0 >=u t1 then
					break
				end
				// Collect channels belonging to submap sm
				a4 = 0 // ch_mask (active bits)
				a5 = 0 // ch_cnt | (ch0<<8) | (ch1<<16)
				a2 = 0 // ch_cnt
				s_i = 0
				while s_dec == s_dec do
					t1 = mem64[stack + frame.chs]
					if s_i >=u t1 then
						break
					end
					t1 = _MAP_MUX
					t1 += s_i
					a0 = mem8[s_map + t1]
					if a0 == t0 then
						if a2 == 0 then
							a1 = s_i
							a1 <<= 8
							a5 |= a1
						else
							a1 = s_i
							a1 <<= 16
							a5 |= a1
						end
						// Check if channel has residue
						a0 = 1
						if s_i ~= 0 then
							a0 = 2
						end
						t1 = mem64[stack + frame.no_res]
						t1 &= a0
						if t1 == 0 then
							a1 = 1
							if a2 ~= 0 then
								a1 = 2
							end
							a4 |= a1
						end
						a2 += 1
					end
					s_i += 1
				end
				a5 |= a2

				if a4 ~= 0 then
					a0 = s_dec
					addr_stack @a1, frame.br
					t1 = _MAP_SUB_RES
					t1 += t0
					a2 = mem8[s_map + t1]
					a3 = mem64[stack + frame.n2]
					invoke _decode_residue
				end

				t0 = mem64[stack + frame.sm]
				t0 += 1
				mem64[stack + frame.sm] = t0
			end

			// 3. Inverse polar channel coupling (in reverse order)
			t0 = mem8[s_map + _MAP_CSTEPS]
			mem64[stack + frame.sm] = t0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.sm]
				if t0 == 0 then
					break
				end
				t0 -= 1
				mem64[stack + frame.sm] = t0
				a2 = _MAP_CMAG
				a2 += t0
				a0 = mem8[s_map + a2]
				a2 = _MAP_CANG
				a2 += t0
				a1 = mem8[s_map + a2]

				movi @t1, _OFF_SPEC
				t1 += s_base
				a0 <<= 15
				a0 += t1
				mem64[stack + frame.tmp_p] = a0 // M_v
				a1 <<= 15
				a1 += t1
				mem64[stack + frame.cur_ch] = a1 // A_v

				s_i = 0
				while s_dec == s_dec do
					t0 = mem64[stack + frame.n2]
					if s_i >=u t0 then
						break
					end
					a2 = mem64[stack + frame.tmp_p]
					a0 = mem64[a2 + s_i * 8]
					mem64[stack + frame.f_m] = a0
					a3 = mem64[stack + frame.cur_ch]
					a1 = mem64[a3 + s_i * 8]
					mem64[stack + frame.f_a] = a1

					// Check m > 0.0
					a1 = 0
					invoke fb.cmp_gt
					if r0 ~= 0 then
						// m > 0: check a > 0
						a0 = mem64[stack + frame.f_a]
						a1 = 0
						invoke fb.cmp_gt
						if r0 ~= 0 then
							// new_a = m - a
							a0 = mem64[stack + frame.f_m]
							a1 = mem64[stack + frame.f_a]
							invoke fb.sub
							a3 = mem64[stack + frame.cur_ch]
							mem64[a3 + s_i * 8] = r0
						else
							// new_m = m + a, new_a = m
							a0 = mem64[stack + frame.f_m]
							a1 = mem64[stack + frame.f_a]
							invoke fb.add
							a2 = mem64[stack + frame.tmp_p]
							mem64[a2 + s_i * 8] = r0
							a0 = mem64[stack + frame.f_m]
							a3 = mem64[stack + frame.cur_ch]
							mem64[a3 + s_i * 8] = a0
						end
					else
						// m <= 0: check a > 0
						a0 = mem64[stack + frame.f_a]
						a1 = 0
						invoke fb.cmp_gt
						if r0 ~= 0 then
							// new_a = m + a
							a0 = mem64[stack + frame.f_m]
							a1 = mem64[stack + frame.f_a]
							invoke fb.add
							a3 = mem64[stack + frame.cur_ch]
							mem64[a3 + s_i * 8] = r0
						else
							// new_m = m - a, new_a = m
							a0 = mem64[stack + frame.f_m]
							a1 = mem64[stack + frame.f_a]
							invoke fb.sub
							a2 = mem64[stack + frame.tmp_p]
							mem64[a2 + s_i * 8] = r0
							a0 = mem64[stack + frame.f_m]
							a3 = mem64[stack + frame.cur_ch]
							mem64[a3 + s_i * 8] = a0
						end
					end
					s_i += 1
				end
			end

			// 4. Floor 1 synthesis & dot product per channel
			s_i = 0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.chs]
				if s_i >=u t0 then
					break
				end
				t0 = 1
				if s_i ~= 0 then
					t0 = 2
				end
				t1 = mem64[stack + frame.floor_nz]
				t1 &= t0
				if t1 == 0 then
					// Zero spectrum for this channel
					movi @a0, _OFF_SPEC
					a0 += s_base
					t1 = s_i
					t1 <<= 15
					a0 += t1
					a1 = 0
					a2 = 0
					t1 = mem64[stack + frame.n2]
					while a1 <u t1 do
						mem64[a0 + a1 * 8] = a2
						a1 += 1
					end
				else
					t1 = _MAP_MUX
					t1 += s_i
					a1 = mem8[s_map + t1]
					t1 = _MAP_SUB_FL
					t1 += a1
					a1 = mem8[s_map + t1]
					a0 = s_dec
					a2 = s_i
					a3 = mem64[stack + frame.n2]
					invoke _synth_floor1
				end
				s_i += 1
			end

			// 5. Build Vorbis window for current packet
			a0 = s_dec
			a1 = s_n
			a2 = mem64[stack + frame.left_n]
			a3 = mem64[stack + frame.right_n]
			invoke _build_window

			// 6. Compute overlap-add output length
			t0 = mem16[s_dec + VorbisDecoder.has_prev]
			if t0 ~= 0 then
				t1 = mem16[s_dec + VorbisDecoder.prev_n]
				mem64[stack + frame.prev_n] = t1
				a0 = t1
				a0 += s_n
				a0 >>= 2 // out_len = (prev_n + n) / 4
				mem64[stack + frame.out_len] = a0
				a1 = mem64[stack + frame.max_frames]
				if a0 >u a1 then
					r0 = ERR_BUFFER
					goto .dp_done
				end
				a1 = mem64[stack + frame.out_pcm]
				if a1 == 0 then
					r0 = ERR_INVALID
					goto .dp_done
				end
				// c_shift = prev_n/4 - n/4 (signed)
				a0 = t1
				a0 >>= 2
				a1 = s_n
				a1 >>= 2
				a0 -= a1
				mem64[stack + frame.c_shift] = a0
			else
				t0 = 0
				mem64[stack + frame.out_len] = t0
				mem64[stack + frame.prev_n] = t0
				mem64[stack + frame.c_shift] = t0
			end

			// 7. Per-channel IMDCT, windowing, overlap-add output, and save right half into prev_pcm
			t0 = 0
			mem64[stack + frame.cur_ch] = t0
			while s_dec == s_dec do
				t0 = mem64[stack + frame.cur_ch]
				t1 = mem64[stack + frame.chs]
				if t0 >=u t1 then
					break
				end

				// IMDCT spec[cur_ch] -> time_buf[0..n)
				a0 = s_dec
				movi @a1, _OFF_SPEC
				a1 += s_base
				t1 = t0
				t1 <<= 15
				a1 += t1
				movi @a2, _OFF_TIME_BUF
				a2 += s_base
				a3 = s_n
				invoke _imdct_n

				// Apply window: time_buf[i] *= win_buf[i]
				s_i = 0
				while s_i <u s_n do
					movi @a2, _OFF_TIME_BUF
					a2 += s_base
					movi @a3, _OFF_WIN_BUF
					a3 += s_base
					a0 = mem64[a2 + s_i * 8]
					a1 = mem64[a3 + s_i * 8]
					invoke fb.mul
					movi @a2, _OFF_TIME_BUF
					a2 += s_base
					mem64[a2 + s_i * 8] = r0
					s_i += 1
				end

				// Overlap-add if has_prev
				t0 = mem16[s_dec + VorbisDecoder.has_prev]
				if t0 ~= 0 then
					// prev_pcm[cur_ch] holds previous packet's right half [0..prev_n/2)
					movi @a0, _OFF_PREV_PCM
					a0 += s_base
					t1 = mem64[stack + frame.cur_ch]
					t1 <<= 15
					a0 += t1
					mem64[stack + frame.tmp_p] = a0

					s_i = 0
					while s_dec == s_dec do
						t0 = mem64[stack + frame.out_len]
						if s_i >=u t0 then
							break
						end
						// sum = (i < prev_n/2 ? prev_pcm[i] : 0) + (0 <= c_idx < n/2 ? time_buf[c_idx] : 0)
						t1 = mem64[stack + frame.prev_n]
						t1 >>= 1
						if s_i <u t1 then
							a2 = mem64[stack + frame.tmp_p]
							a0 = mem64[a2 + s_i * 8]
						else
							a0 = 0
						end
						mem64[stack + frame.f_s] = a0

						a2 = s_i
						t1 = mem64[stack + frame.c_shift]
						a2 -= t1 // c_idx (signed)
						t1 = mem64[stack + frame.n2]
						if a2 >=s 0 then
							if a2 <s t1 then
								movi @a3, _OFF_TIME_BUF
								a3 += s_base
								a1 = mem64[a3 + a2 * 8]
								a0 = mem64[stack + frame.f_s]
								invoke fb.add
								mem64[stack + frame.f_s] = r0
							end
						end

						// Write interleaved sample at (s_i * chs + cur_ch)
						a0 = mem64[stack + frame.f_s]
						t0 = mem64[stack + frame.is_f32]
						if t0 ~= 0 then
							invoke fb.to_f32
							t0 = s_i
							t1 = mem64[stack + frame.chs]
							t0 *= t1
							t1 = mem64[stack + frame.cur_ch]
							t0 += t1
							a2 = mem64[stack + frame.out_pcm]
							mem32[a2 + t0 * 4] = r0
						else
							// Clamp f64 to [-1.0, +1.0] (with NaN -> 0.0) before scaling so +Inf never wraps on x86-64
							movi @a1, fb.NEG_ONE
							movi @a2, fb.ONE
							invoke fb.clamp
							a0 := r0
							invoke fb.is_nan
							if r0 ~= 0 then
								a0 = 0
							else
								a0 = mem64[stack + frame.f_s]
								movi @a1, fb.NEG_ONE
								movi @a2, fb.ONE
								invoke fb.clamp
								a0 := r0
							end
							movi @a1, _F64_SCALE_I16
							invoke fb.mul
							a0 := r0
							invoke fb.to_i64
							movi @t0, 32767
							if r0 >s t0 then
								r0 = t0
							end
							movi @t0, -32768
							if r0 <s t0 then
								r0 = t0
							end
							t0 = s_i
							t1 = mem64[stack + frame.chs]
							t0 *= t1
							t1 = mem64[stack + frame.cur_ch]
							t0 += t1
							a2 = mem64[stack + frame.out_pcm]
							mem16[a2 + t0 * 2] = r0
						end

						s_i += 1
					end
				end

				// Copy right half time_buf[n/2..n) into prev_pcm[cur_ch][0..n/2)
				movi @a0, _OFF_PREV_PCM
				a0 += s_base
				t1 = mem64[stack + frame.cur_ch]
				t1 <<= 15
				a0 += t1
				movi @a1, _OFF_TIME_BUF
				a1 += s_base
				t0 = mem64[stack + frame.n2]
				t1 = t0
				t1 <<= 3
				a1 += t1
				a2 = 0
				while a2 <u t0 do
					a3 = mem64[a1 + a2 * 8]
					mem64[a0 + a2 * 8] = a3
					a2 += 1
				end

				t0 = mem64[stack + frame.cur_ch]
				t0 += 1
				mem64[stack + frame.cur_ch] = t0
			end

			mem16[s_dec + VorbisDecoder.prev_n] = s_n
			t0 = 1
			mem16[s_dec + VorbisDecoder.has_prev] = t0
			r0 = mem64[stack + frame.out_len]
			t0 = mem64[s_dec + VorbisDecoder.total_frames]
			t0 += r0
			mem64[s_dec + VorbisDecoder.total_frames] = t0
			.dp_done:
		end
		ret
	end

// ============================================================================
// Public API Implementations
// ============================================================================

// init(dec: *VorbisDecoder, scratch: *u8, scratch_len: usize) -> i64
init:
	do
		let dec @ abi.arg0, scratch @ abi.arg1, slen @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		if dec == 0 then
			r0 = ERR_INVALID
			ret
		end
		if scratch == 0 then
			r0 = ERR_INVALID
			ret
		end
		movi @t0, SCRATCH_BYTES
		if slen <u t0 then
			r0 = ERR_BUFFER
			ret
		end

		t1 = 0
		mem64[dec + VorbisDecoder.scratch] = scratch
		mem64[dec + VorbisDecoder.scratch_len] = slen
		mem64[dec + VorbisDecoder.sample_rate] = t1
		mem64[dec + VorbisDecoder.blocksize_1] = t1
		mem64[dec + VorbisDecoder.num_residues] = t1
		mem64[dec + VorbisDecoder.has_prev] = t1
		mem64[dec + VorbisDecoder.vq_used] = t1
		mem64[dec + VorbisDecoder.total_frames] = t1
		movi @t0, _OFF_TW_META
		t0 += scratch
		mem64[t0] = t1
		mem64[t0 + 8] = t1
		r0 = OK
		ret
	end

// get_info(dec: *const VorbisDecoder, out_info: *VorbisInfo) -> bool
get_info:
	do
		let dec @ abi.arg0, out @ abi.arg1
		let t0 @ abi.t0, r0 @ abi.ret0

		if dec == 0 then
			r0 = 0
			ret
		end
		if out == 0 then
			r0 = 0
			ret
		end
		t0 = mem16[dec + VorbisDecoder.header_stage]
		if t0 == 0 then
			r0 = 0
			ret
		end

		t0 = mem32[dec + VorbisDecoder.sample_rate]
		mem32[out + VorbisInfo.sample_rate] = t0
		t0 = mem16[dec + VorbisDecoder.channels]
		mem16[out + VorbisInfo.channels] = t0
		t0 = mem16[dec + VorbisDecoder.blocksize_0]
		mem16[out + VorbisInfo.blocksize_0] = t0
		t0 = mem16[dec + VorbisDecoder.blocksize_1]
		mem16[out + VorbisInfo.blocksize_1] = t0
		t0 = 0
		mem16[out + VorbisInfo._pad] = t0
		t0 = mem32[dec + VorbisDecoder.bitrate_nom]
		mem32[out + VorbisInfo.bitrate_nominal] = t0
		r0 = 1
		ret
	end

// parse_header(dec: *VorbisDecoder, pkt: *const u8, pkt_len: usize) -> i64
parse_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_dec @ abi.s0, s_pkt @ abi.s1, s_len @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_dec = a0
			s_pkt = a1
			s_len = a2

			if s_dec == 0 then
				r0 = ERR_INVALID
				goto .ph_done
			end
			if s_pkt == 0 then
				r0 = ERR_INVALID
				goto .ph_done
			end
			if s_len <u 7 then
				r0 = ERR_HEADER
				goto .ph_done
			end

			// Verify "vorbis" signature at bytes 1..6
			t0 = mem32[s_pkt + 1]
			movi @t1, 0x62726F76 // "vorb" LE
			if t0:32 ~= t1:32 then
				r0 = ERR_HEADER
				goto .ph_done
			end
			t0 = mem16[s_pkt + 5]
			movi @t1, 0x7369 // "is" LE
			if t0:32 ~= t1:32 then
				r0 = ERR_HEADER
				goto .ph_done
			end

			t0 = mem16[s_dec + VorbisDecoder.header_stage]
			t1 = mem8[s_pkt]

			if t0 == 0 then
				// Identification header (type 1, len >= 30)
				if t1 ~= 1 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				if s_len <u 30 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				// version == 0
				t0 = mem32[s_pkt + 7]
				if t0:32 ~= 0 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				// channels 1..2
				t0 = mem8[s_pkt + 11]
				if t0 == 0 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				if t0 >u 2 then
					r0 = ERR_UNSUPPORTED
					goto .ph_done
				end
				mem16[s_dec + VorbisDecoder.channels] = t0

				// sample_rate > 0
				t0 = mem32[s_pkt + 12]
				if t0:32 == 0 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				mem32[s_dec + VorbisDecoder.sample_rate] = t0

				t0 = mem32[s_pkt + 20]
				mem32[s_dec + VorbisDecoder.bitrate_nom] = t0

				// blocksize_0 & blocksize_1 (exponents 6..13 -> 64..8192)
				t0 = mem8[s_pkt + 28]
				a0 = t0
				a0 &= 0x0F
				a1 = t0
				a1 >>= 4
				if a0 <u 6 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				if a1 >u 13 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				if a0 >u a1 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				t1 = 1
				while a0 ~= 0 do
					t1 <<= 1
					a0 -= 1
				end
				mem16[s_dec + VorbisDecoder.blocksize_0] = t1
				t1 = 1
				while a1 ~= 0 do
					t1 <<= 1
					a1 -= 1
				end
				mem16[s_dec + VorbisDecoder.blocksize_1] = t1

				// framing bit (byte 29 bit 0 == 1)
				t0 = mem8[s_pkt + 29]
				t0 &= 1
				if t0 ~= 1 then
					r0 = ERR_HEADER
					goto .ph_done
				end

				t0 = 1
				mem16[s_dec + VorbisDecoder.header_stage] = t0
				r0 = OK
				goto .ph_done
			end

			if t0 == 1 then
				// Comment header (type 3)
				if t1 ~= 3 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				// Skip vendor string and user comment list, verify framing bit
				a0 = 7
				a1 = a0
				a1 += 4
				if a1 >u s_len then
					r0 = ERR_HEADER
					goto .ph_done
				end
				t0 = mem32[s_pkt + a0]
				a0 = a1
				a0 += t0
				a1 = a0
				a1 += 4
				if a1 >u s_len then
					r0 = ERR_HEADER
					goto .ph_done
				end
				t1 = mem32[s_pkt + a0] // user_comment_list_length
				a0 = a1
				while t1 ~= 0 do
					a1 = a0
					a1 += 4
					if a1 >u s_len then
						r0 = ERR_HEADER
						goto .ph_done
					end
					a2 = mem32[s_pkt + a0]
					a0 = a1
					a0 += a2
					if a0 >u s_len then
						r0 = ERR_HEADER
						goto .ph_done
					end
					t1 -= 1
				end
				if a0 >=u s_len then
					r0 = ERR_HEADER
					goto .ph_done
				end
				t0 = mem8[s_pkt + a0]
				t0 &= 1
				if t0 ~= 1 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				t0 = 2
				mem16[s_dec + VorbisDecoder.header_stage] = t0
				r0 = OK
				goto .ph_done
			end

			if t0 == 2 then
				// Setup header (type 5)
				if t1 ~= 5 then
					r0 = ERR_HEADER
					goto .ph_done
				end
				a0 = s_dec
				a1 = s_pkt
				a2 = s_len
				invoke _parse_setup_header
				if r0 == OK then
					t0 = 3
					mem16[s_dec + VorbisDecoder.header_stage] = t0
				end
				goto .ph_done
			end

			r0 = ERR_HEADER
			.ph_done:
		end
		ret
	end

// decode_packet_f32(dec, pkt, pkt_len, out_pcm, max_frames) -> isize
decode_packet_f32:
	do
		let a5 @ abi.arg5
		frame save abi.lr, align 16
			a5 = 1
			invoke _decode_packet_core
		end
		ret
	end

// decode_packet_i16(dec, pkt, pkt_len, out_pcm, max_frames) -> isize
decode_packet_i16:
	do
		let a5 @ abi.arg5
		frame save abi.lr, align 16
			a5 = 0
			invoke _decode_packet_core
		end
		ret
	end

// decode_ogg(desc: *const DecodeDesc) -> isize (frames decoded, or negative err)
decode_ogg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_desc @ abi.s0, s_pkt @ abi.s1, s_frames @ abi.s2
		let s_max @ abi.s3, s_is_f32 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: ogg.StreamState, dec: VorbisDecoder, pkt_len: u64, out_p: u64, fbytes: u64), align 16
			s_desc = a0
			if s_desc == 0 then
				r0 = ERR_INVALID
				goto .do_done
			end

			// Init VorbisDecoder
			addr_stack @a0, frame.dec
			a1 = mem64[s_desc + DecodeDesc.scratch]
			a2 = mem64[s_desc + DecodeDesc.scratch_len]
			invoke init
			if r0 <s 0 then
				goto .do_done
			end

			// Init Ogg StreamState
			addr_stack @a0, frame.st
			a1 = mem64[s_desc + DecodeDesc.ogg_buf]
			a2 = mem64[s_desc + DecodeDesc.ogg_len]
			invoke ogg.stream_init

			s_pkt = mem64[s_desc + DecodeDesc.scratch]
			movi @t0, _OFF_PKT_BUF
			s_pkt += t0

			// Parse 3 Vorbis header packets
			t0 = 0
			mem64[stack + frame.fbytes] = t0 // header index 0..2
			while s_desc == s_desc do
				t0 = mem64[stack + frame.fbytes]
				if t0 >=u 3 then
					break
				end
				addr_stack @a0, frame.st
				a1 = s_pkt
				movi @a2, _MAX_PKT_BYTES
				addr_stack @a3, frame.pkt_len
				invoke ogg.next_packet
				if r0:32 ~= ogg.PKT_OK then
					r0 = ERR_HEADER
					goto .do_done
				end
				addr_stack @a0, frame.dec
				a1 = s_pkt
				a2 = mem64[stack + frame.pkt_len]
				invoke parse_header
				if r0 <s 0 then
					goto .do_done
				end
				t0 = mem64[stack + frame.fbytes]
				t0 += 1
				mem64[stack + frame.fbytes] = t0
			end

			// Fill out_info if requested
			a1 = mem64[s_desc + DecodeDesc.out_info]
			if a1 ~= 0 then
				addr_stack @a0, frame.dec
				invoke get_info
			end

			// Frame stride in bytes
			s_is_f32 = mem32[s_desc + DecodeDesc.out_is_f32]
			t0 = mem16[stack + frame.dec + VorbisDecoder.channels]
			if s_is_f32 ~= 0 then
				t0 <<= 2
			else
				t0 <<= 1
			end
			mem64[stack + frame.fbytes] = t0

			t0 = mem64[s_desc + DecodeDesc.out_pcm]
			mem64[stack + frame.out_p] = t0
			s_max = mem64[s_desc + DecodeDesc.max_frames]
			s_frames = 0

			// Decode audio packets until EOF
			while s_desc == s_desc do
				addr_stack @a0, frame.st
				a1 = s_pkt
				movi @a2, _MAX_PKT_BYTES
				addr_stack @a3, frame.pkt_len
				invoke ogg.next_packet
				if r0:32 == ogg.PKT_EOF then
					break
				end
				if r0:32 ~= ogg.PKT_OK then
					r0 = ERR_CORRUPT
					goto .do_done
				end

				addr_stack @a0, frame.dec
				a1 = s_pkt
				a2 = mem64[stack + frame.pkt_len]
				a3 = mem64[stack + frame.out_p]
				a4 = s_max
				a4 -= s_frames
				a5 = s_is_f32
				invoke _decode_packet_core
				if r0 <s 0 then
					goto .do_done
				end

				s_frames += r0
				t0 = mem64[stack + frame.fbytes]
				t0 *= r0
				t1 = mem64[stack + frame.out_p]
				t1 += t0
				mem64[stack + frame.out_p] = t1
			end

			// Trim to EOS granule_pos if positive and <= s_frames
			t0 = mem64[stack + frame.st + ogg.StreamState.granule_pos]
			if t0 >s 0 then
				if t0 <u s_frames then
					s_frames = t0
				end
			end

			r0 = s_frames
			.do_done:
		end
		ret
	end

// reset_decoder(dec: *VorbisDecoder)
reset_decoder:
	do
		let dec @ abi.arg0, t0 @ abi.t0

		if dec == 0 then
			ret
		end
		t0 = 0
		mem16[dec + VorbisDecoder.prev_n] = t0
		mem16[dec + VorbisDecoder.has_prev] = t0
		mem64[dec + VorbisDecoder.total_frames] = t0
		ret
	end

// probe(head: *const u8, len: usize) -> u32
probe:
	do
		let head @ abi.arg0, len @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		if head == 0 then
			r0 = 0
			ret
		end
		if len <u 35 then
			r0 = 0
			ret
		end

		// Verify "OggS" at +0
		t0 = mem32[head]
		movi @t1, 0x5367674F
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end

		// First packet starts at 27 + head[26]; need 7 bytes for "\x01vorbis"
		t0 = mem8[head + 26]
		t0 += 27
		t1 = t0
		t1 += 7
		if t1 >u len then
			r0 = 0
			ret
		end

		t0 += head
		t1 = mem8[t0]
		if t1 ~= 1 then
			r0 = 0
			ret
		end
		t1 = mem32[t0 + 1]
		movi @len, 0x62726F76 // "vorb" LE
		if t1:32 ~= len:32 then
			r0 = 0
			ret
		end
		t1 = mem16[t0 + 5]
		movi @len, 0x7369 // "is" LE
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

// _stream_refill(st: *VorbisStream) -> isize (>0 frames buffered, 0 on EOF, <0 on error)
_stream_refill:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_st @ abi.s0, s_sc @ abi.s1, s_pkt @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pkt_len: u64), align 16
			s_st = a0
			s_sc = mem64[s_st + VorbisStream.scratch]
			movi @t0, _OFF_PKT_BUF
			s_pkt = s_sc
			s_pkt += t0

			while s_st == s_st do
				t0 = mem32[s_st + VorbisStream.eof]
				if t0:32 ~= 0 then
					r0 = 0
					goto .sr_done
				end

				a0 = s_st
				a1 = s_pkt
				movi @a2, _MAX_PKT_BYTES
				addr_stack @a3, frame.pkt_len
				invoke ogg.source_next_packet
				if r0:32 == ogg.PKT_EOF then
					t0 = 1
					mem32[s_st + VorbisStream.eof] = t0:32
					r0 = 0
					goto .sr_done
				end
				if r0:32 ~= ogg.PKT_OK then
					r0 = at.Status.CORRUPT
					goto .sr_done
				end

				t0 = mem64[stack + frame.pkt_len]
				if t0 == 0 then
					continue
				end

				// Skip Vorbis header packets (first byte bit 0 == 1)
				t1 = mem8[s_pkt]
				t1 &= 1
				if t1 ~= 0 then
					continue
				end

				a0 = s_st
				a0 += VorbisStream.dec
				a1 = s_pkt
				a2 = t0
				movi @t1, _STREAM_PCM_OFF
				a3 = s_sc
				a3 += t1
				t1 = mem16[a0 + VorbisDecoder.channels]
				if t1 == 1 then
					movi @a4, 16384
				else
					movi @a4, 8192
				end
				a5 = 1
				invoke _decode_packet_core
				if r0 <s 0 then
					r0 = at.Status.CORRUPT
					goto .sr_done
				end
				if r0 == 0 then
					continue
				end

				// Trim final packet on EOS page to granule_pos when applicable
				t0 = mem8[s_st + ogg.SourceStream.eos_seen]
				if t0 ~= 0 then
					t0 = mem8[s_st + ogg.SourceStream.seg_idx]
					t1 = mem8[s_st + ogg.SourceStream.num_segments]
					if t0 >=u t1 then
						t0 = mem64[s_st + ogg.SourceStream.granule_pos]
						if t0 >s 0 then
							t1 = mem64[s_st + VorbisStream.cur_frame]
							a2 = t1
							a2 += r0
							if a2 >u t0 then
								if t0 >u t1 then
									r0 = t0
									r0 -= t1
								else
									t0 = 1
									mem32[s_st + VorbisStream.eof] = t0:32
									r0 = 0
									goto .sr_done
								end
							end
						end
					end
				end

				t0 = 0
				mem32[s_st + VorbisStream.pcm_pos] = t0:32
				mem32[s_st + VorbisStream.pcm_len] = r0:32
				goto .sr_done
			end

			r0 = 0
			.sr_done:
		end
		ret
	end

// _scan_last_granule(st: *VorbisStream, src: *at.ByteSource, tail_buf: *u8, tail_cap: usize) -> total_frames: u64
// Scans the last Ogg page (tail up to tail_cap bytes) of a seekable ByteSource to extract the
// final granule_pos for st.ogg_st.serial, then restores the ByteSource position back to where it was.
_scan_last_granule:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_st @ abi.s0, s_src @ abi.s1, s_buf @ abi.s2, s_cap @ abi.s3, s_best @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_off: u64, tail_len: u64, got: u64, pos: u64, serial: u64, pinfo: ogg.PageInfo), align 16
			s_st = a0
			s_src = a1
			s_buf = a2
			s_cap = a3
			s_best = 0

			t0 = mem64[s_src + at.ByteSource.seek]
			if t0 == 0 then
				goto .slg_done
			end
			t0 = mem64[s_src + at.ByteSource.read]
			if t0 == 0 then
				goto .slg_done
			end

			// Save current stream offset (prefer ByteSource.tell, fallback to ogg next_file_off)
			t0 = mem64[s_st + ogg.SourceStream.next_file_off]
			mem64[stack + frame.saved_off] = t0
			t1 = mem64[s_src + at.ByteSource.tell]
			if t1 ~= 0 then
				a0 = mem64[s_src + at.ByteSource.ctx]
				invoke_ind @t1 // advise:contract _cb_io_1
				if r0 >=s 0 then
					mem64[stack + frame.saved_off] = r0
				end
			end

			// Determine stream end (prefer ogg.stream_end, else seek(0, END))
			t0 = mem64[s_st + ogg.SourceStream.stream_end]
			if t0 == 0 then
				t1 = mem64[s_src + at.ByteSource.seek]
				a0 = mem64[s_src + at.ByteSource.ctx]
				a1 = 0
				a2 = at.SeekWhence.END
				invoke_ind @t1 // advise:contract _cb_io_3
				if r0 >s 0 then
					t0 = r0
					mem64[s_st + ogg.SourceStream.stream_end] = t0
				else
					t0 = 0
				end
			end
			if t0 <=u 27 then
				goto .slg_restore
			end

			// tail_len = min(file_end, tail_cap), tail_off = file_end - tail_len
			a1 = t0
			if a1 >u s_cap then
				a1 = s_cap
			end
			mem64[stack + frame.tail_len] = a1
			t0 -= a1

			// Seek to tail_off
			t1 = mem64[s_src + at.ByteSource.seek]
			a0 = mem64[s_src + at.ByteSource.ctx]
			a1 = t0
			a2 = at.SeekWhence.SET
			invoke_ind @t1 // advise:contract _cb_io_3
			if r0 <s 0 then
				goto .slg_restore
			end

			// Read up to tail_len bytes into s_buf
			t0 = 0
			mem64[stack + frame.got] = t0
			while s_st == s_st do
				t0 = mem64[stack + frame.got]
				t1 = mem64[stack + frame.tail_len]
				if t0 >=u t1 then
					break
				end
				a2 = t1
				a2 -= t0
				a1 = s_buf
				a1 += t0
				a0 = mem64[s_src + at.ByteSource.ctx]
				t1 = mem64[s_src + at.ByteSource.read]
				invoke_ind @t1 // advise:contract _cb_io_3
				if r0 <=s 0 then
					break
				end
				t0 = mem64[stack + frame.got]
				t1 = mem64[stack + frame.tail_len]
				t1 -= t0
				if r0 >u t1 then
					r0 = t1
				end
				t0 += r0
				mem64[stack + frame.got] = t0
			end

			// Scan tail buffer for valid Ogg pages belonging to this logical bitstream
			t0 = mem32[s_st + ogg.SourceStream.serial]
			mem64[stack + frame.serial] = t0
			t0 = 0
			mem64[stack + frame.pos] = t0
			while s_st == s_st do
				t0 = mem64[stack + frame.pos]
				t1 = mem64[stack + frame.got]
				a0 = t0
				a0 += 27
				if a0 >u t1 then
					break
				end
				a0 = s_buf
				a0 += t0
				a1 = mem32[a0]
				movi @a2, 0x5367674F
				if a1:32 == a2:32 then
					a1 = t1
					a1 -= t0
					addr_stack @a2, frame.pinfo
					invoke ogg.parse_page
					if r0 ~= 0 then
						t0 = mem32[stack + frame.pinfo + ogg.PageInfo.serial]
						t1 = mem64[stack + frame.serial]
						if t0:32 == t1:32 then
							t0 = mem64[stack + frame.pinfo + ogg.PageInfo.granule_pos]
							if t0 >s 0 then
								s_best = t0
							end
						end
						t0 = mem64[stack + frame.pos]
						t1 = mem32[stack + frame.pinfo + ogg.PageInfo.page_len]
						t0 += t1
						mem64[stack + frame.pos] = t0
						continue
					end
				end
				t0 = mem64[stack + frame.pos]
				t0 += 1
				mem64[stack + frame.pos] = t0
			end

			.slg_restore:
			// Restore ByteSource position back to right after the 3 Vorbis headers
			t1 = mem64[s_src + at.ByteSource.seek]
			a0 = mem64[s_src + at.ByteSource.ctx]
			a1 = mem64[stack + frame.saved_off]
			a2 = at.SeekWhence.SET
			invoke_ind @t1 // advise:contract _cb_io_3

			.slg_done:
			r0 = s_best
		end
		ret
	end

// stream_open(st: *VorbisStream, src: *at.ByteSource, scratch: *const at.ScratchSlice, out_info: *at.StreamInfo) -> i32
stream_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_st @ abi.s0, s_src @ abi.s1, s_sc @ abi.s2, s_out @ abi.s3, s_idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkt_len: u64, sc_len: u64), align 16
			s_st = a0
			s_src = a1
			s_out = a3

			if s_st == 0 then
				r0 = at.Status.INVALID
				goto .so_done
			end
			if s_src == 0 then
				r0 = at.Status.INVALID
				goto .so_done
			end
			if a2 == 0 then
				r0 = at.Status.INVALID
				goto .so_done
			end

			s_sc = mem64[a2 + at.ScratchSlice.buf]
			t0 = mem64[a2 + at.ScratchSlice.len]
			if s_sc == 0 then
				r0 = at.Status.INVALID
				goto .so_done
			end
			movi @t1, STREAM_SCRATCH_BYTES
			if t0 <u t1 then
				r0 = at.Status.BUFFER
				goto .so_done
			end
			mem64[stack + frame.sc_len] = t0

			// Reset stream state fields
			t0 = 0
			mem64[s_st + VorbisStream.scratch] = s_sc
			t1 = mem64[stack + frame.sc_len]
			mem64[s_st + VorbisStream.scratch_len] = t1
			mem32[s_st + VorbisStream.pcm_pos] = t0:32
			mem32[s_st + VorbisStream.pcm_len] = t0:32
			mem32[s_st + VorbisStream.opened] = t0:32
			mem32[s_st + VorbisStream.eof] = t0:32
			mem64[s_st + VorbisStream.cur_frame] = t0

			// Init Ogg SourceStream with page buffer at [786432 .. 851968)
			a0 = s_st
			a1 = s_src
			movi @t0, _STREAM_OGG_OFF
			a2 = s_sc
			a2 += t0
			movi @a3, _STREAM_OGG_CAP
			invoke ogg.source_init
			if r0 <s 0 then
				goto .so_done
			end

			// Init VorbisDecoder with scratch [0 .. 786432)
			a0 = s_st
			a0 += VorbisStream.dec
			a1 = s_sc
			movi @a2, SCRATCH_BYTES
			invoke init
			if r0 <s 0 then
				r0 = at.Status.INVALID
				goto .so_done
			end

			// Read and parse the 3 Vorbis header packets (ID, Comment, Setup)
			s_idx = 0
			while s_idx <u 3 do
				a0 = s_st
				movi @t0, _OFF_PKT_BUF
				a1 = s_sc
				a1 += t0
				movi @a2, _MAX_PKT_BYTES
				addr_stack @a3, frame.pkt_len
				invoke ogg.source_next_packet
				if r0:32 ~= ogg.PKT_OK then
					r0 = at.Status.CORRUPT
					goto .so_done
				end

				a0 = s_st
				a0 += VorbisStream.dec
				movi @t0, _OFF_PKT_BUF
				a1 = s_sc
				a1 += t0
				a2 = mem64[stack + frame.pkt_len]
				invoke parse_header
				if r0 <s 0 then
					t0 = ERR_UNSUPPORTED
					if r0 == t0 then
						r0 = at.Status.UNSUPPORTED
					else
						r0 = at.Status.CORRUPT
					end
					goto .so_done
				end
				s_idx += 1
			end

			// If seekable, scan last Ogg page (tail up to 64 KiB) for exact total_frames
			s_idx = 0
			t1 = mem64[s_src + at.ByteSource.seek]
			if t1 ~= 0 then
				a0 = s_st
				a1 = s_src
				movi @t0, _STREAM_PCM_OFF
				a2 = s_sc
				a2 += t0
				movi @a3, _STREAM_PCM_BYTES
				invoke _scan_last_granule
				s_idx = r0
			end

			// Populate st.info (at.StreamInfo)
			a0 = s_st
			a0 += VorbisStream.info
			a1 = s_st
			a1 += VorbisStream.dec

			t0 = mem32[a1 + VorbisDecoder.sample_rate]
			mem32[a0 + at.AudioFormat.sample_rate] = t0:32
			t0 = mem16[a1 + VorbisDecoder.channels]
			mem32[a0 + at.AudioFormat.channels] = t0:32
			t1 = at.SampleFormat.F32
			mem32[a0 + at.AudioFormat.format] = t1:32
			if t0 == 1 then
				t1 = at.ChannelMask.MONO
			else
				t1 = at.ChannelMask.STEREO
			end
			mem32[a0 + at.AudioFormat.channel_mask] = t1:32
			t0 <<= 2
			mem32[a0 + at.AudioFormat.frame_bytes] = t0:32
			t0 = 0
			mem32[a0 + at.AudioFormat._pad] = t0:32

			t1 = at.CodecId.OGG_VORBIS
			mem32[a0 + at.StreamInfo.codec] = t1:32
			t1 = mem64[s_src + at.ByteSource.seek]
			if t1 ~= 0 then
				t1 = at.StreamFlags.SEEKABLE
			else
				t1 = 0
			end
			mem32[a0 + at.StreamInfo.flags] = t1:32
			mem64[a0 + at.StreamInfo.total_frames] = s_idx
			mem64[a1 + VorbisDecoder.total_frames] = s_idx
			mem64[a0 + at.StreamInfo.loop_start] = t0
			mem64[a0 + at.StreamInfo.loop_end] = t0
			t1 = mem32[a1 + VorbisDecoder.bitrate_nom]
			mem32[a0 + at.StreamInfo.bitrate_bps] = t1:32
			mem32[a0 + at.StreamInfo.pre_skip] = t0:32

			// Copy StreamInfo to out_info if non-null
			if s_out ~= 0 then
				t0 = mem64[a0 + 0]
				mem64[s_out + 0] = t0
				t0 = mem64[a0 + 8]
				mem64[s_out + 8] = t0
				t0 = mem64[a0 + 16]
				mem64[s_out + 16] = t0
				t0 = mem64[a0 + 24]
				mem64[s_out + 24] = t0
				t0 = mem64[a0 + 32]
				mem64[s_out + 32] = t0
				t0 = mem64[a0 + 40]
				mem64[s_out + 40] = t0
				t0 = mem64[a0 + 48]
				mem64[s_out + 48] = t0
				t0 = mem64[a0 + 56]
				mem64[s_out + 56] = t0
			end

			t0 = 1
			mem32[s_st + VorbisStream.opened] = t0:32
			r0 = at.Status.OK
			.so_done:
		end
		ret
	end

// stream_read_f32(st: *VorbisStream, dst: *f32, max_frames: u32) -> isize
stream_read_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_st @ abi.s0, s_dst @ abi.s1, s_max @ abi.s2, s_written @ abi.s3, s_chs @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_st = a0
			s_dst = a1
			s_max:32 = a2:32

			if s_st == 0 then
				r0 = at.Status.INVALID
				goto .srf_done
			end
			if s_max == 0 then
				r0 = 0
				goto .srf_done
			end
			if s_dst == 0 then
				r0 = at.Status.INVALID
				goto .srf_done
			end
			t0 = mem32[s_st + VorbisStream.opened]
			if t0:32 == 0 then
				r0 = at.Status.INVALID
				goto .srf_done
			end

			t0 = s_st
			t0 += VorbisStream.dec
			s_chs = mem16[t0 + VorbisDecoder.channels]
			s_written = 0

			while s_written <u s_max do
				t0 = mem32[s_st + VorbisStream.pcm_pos]
				t1 = mem32[s_st + VorbisStream.pcm_len]
				if t0 >=u t1 then
					a0 = s_st
					invoke _stream_refill
					if r0 <s 0 then
						if s_written ~= 0 then
							break
						end
						goto .srf_done
					end
					if r0 == 0 then
						break
					end
					t0 = mem32[s_st + VorbisStream.pcm_pos]
					t1 = mem32[s_st + VorbisStream.pcm_len]
				end

				// take = min(pcm_len - pcm_pos, max_frames - written)
				a0 = t1
				a0 -= t0
				a1 = s_max
				a1 -= s_written
				if a0 >u a1 then
					a0 = a1
				end

				// src_p = scratch + _STREAM_PCM_OFF + pcm_pos * chs * 4
				a1 = mem64[s_st + VorbisStream.scratch]
				movi @a2, _STREAM_PCM_OFF
				a1 += a2
				a2 = t0
				a2 *= s_chs
				a2 <<= 2
				a1 += a2

				// Copy a0 * s_chs f32 samples
				a2 = a0
				a2 *= s_chs
				while a2 ~= 0 do
					t1 = mem32[a1]
					mem32[s_dst] = t1:32
					a1 += 4
					s_dst += 4
					a2 -= 1
				end

				t0 += a0
				mem32[s_st + VorbisStream.pcm_pos] = t0:32
				s_written += a0
				t1 = mem64[s_st + VorbisStream.cur_frame]
				t1 += a0
				mem64[s_st + VorbisStream.cur_frame] = t1
			end

			r0 = s_written
			.srf_done:
		end
		ret
	end

// stream_read_i16(st: *VorbisStream, dst: *i16, max_frames: u32) -> isize
stream_read_i16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_st @ abi.s0, s_dst @ abi.s1, s_max @ abi.s2, s_written @ abi.s3, s_src @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chs: u64, take: u64, rem: u64), align 16
			s_st = a0
			s_dst = a1
			s_max:32 = a2:32

			if s_st == 0 then
				r0 = at.Status.INVALID
				goto .sri_done
			end
			if s_max == 0 then
				r0 = 0
				goto .sri_done
			end
			if s_dst == 0 then
				r0 = at.Status.INVALID
				goto .sri_done
			end
			t0 = mem32[s_st + VorbisStream.opened]
			if t0:32 == 0 then
				r0 = at.Status.INVALID
				goto .sri_done
			end

			t0 = s_st
			t0 += VorbisStream.dec
			t1 = mem16[t0 + VorbisDecoder.channels]
			mem64[stack + frame.chs] = t1
			s_written = 0

			while s_written <u s_max do
				t0 = mem32[s_st + VorbisStream.pcm_pos]
				t1 = mem32[s_st + VorbisStream.pcm_len]
				if t0 >=u t1 then
					a0 = s_st
					invoke _stream_refill
					if r0 <s 0 then
						if s_written ~= 0 then
							break
						end
						goto .sri_done
					end
					if r0 == 0 then
						break
					end
					t0 = mem32[s_st + VorbisStream.pcm_pos]
					t1 = mem32[s_st + VorbisStream.pcm_len]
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

				// s_src = scratch + _STREAM_PCM_OFF + pcm_pos * chs * 4
				s_src = mem64[s_st + VorbisStream.scratch]
				movi @a2, _STREAM_PCM_OFF
				s_src += a2
				t1 = mem64[stack + frame.chs]
				a2 = t0
				a2 *= t1
				a2 <<= 2
				s_src += a2

				// Convert take * chs f32 samples to clamped i16
				a0 *= t1
				mem64[stack + frame.rem] = a0
				while s_st == s_st do
					t0 = mem64[stack + frame.rem]
					if t0 == 0 then
						break
					end
					t0 -= 1
					mem64[stack + frame.rem] = t0

					a0 = mem32[s_src]
					s_src += 4
					invoke fb.from_f32
					a0 := r0
					movi @a1, fb.NEG_ONE
					movi @a2, fb.ONE
					invoke fb.clamp
					a0 := r0
					movi @a1, _F64_SCALE_I16
					invoke fb.mul
					a0 := r0
					invoke fb.to_i64
					movi @t0, 32767
					if r0 >s t0 then
						r0 = t0
					end
					movi @t0, -32768
					if r0 <s t0 then
						r0 = t0
					end
					mem16[s_dst] = r0
					s_dst += 2
				end

				a0 = mem64[stack + frame.take]
				t0 = mem32[s_st + VorbisStream.pcm_pos]
				t0 += a0
				mem32[s_st + VorbisStream.pcm_pos] = t0:32
				s_written += a0
				t1 = mem64[s_st + VorbisStream.cur_frame]
				t1 += a0
				mem64[s_st + VorbisStream.cur_frame] = t1
			end

			r0 = s_written
			.sri_done:
		end
		ret
	end

// stream_seek(st: *VorbisStream, frame_idx: u64) -> i32
stream_seek:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_st @ abi.s0, s_target @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			s_st = a0
			s_target = a1

			if s_st == 0 then
				r0 = at.Status.INVALID
				goto .ssk_done
			end
			t0 = mem32[s_st + VorbisStream.opened]
			if t0:32 == 0 then
				r0 = at.Status.INVALID
				goto .ssk_done
			end

			a0 = s_st
			a1 = s_target
			invoke ogg.source_seek_granule
			if r0 <s 0 then
				goto .ssk_done
			end

			a0 = s_st
			a0 += VorbisStream.dec
			invoke reset_decoder

			t0 = 0
			mem32[s_st + VorbisStream.pcm_pos] = t0:32
			mem32[s_st + VorbisStream.pcm_len] = t0:32
			mem32[s_st + VorbisStream.eof] = t0:32

			t0 = mem64[s_st + ogg.SourceStream.page_file_off]
			t1 = mem64[s_st + ogg.SourceStream.stream_start]
			if t0 == t1 then
				t0 = 0
				mem64[s_st + VorbisStream.cur_frame] = t0
			else
				mem64[s_st + VorbisStream.cur_frame] = s_target
			end

			r0 = at.Status.OK
			.ssk_done:
		end
		ret
	end

// stream_reset(st: *VorbisStream) -> i32
stream_reset:
	do
		let a1 @ abi.arg1
		frame save abi.lr, align 16
			a1 = 0
			invoke stream_seek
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
		t0 = at.CodecId.OGG_VORBIS
		mem32[ops + at.DecoderOps.codec_id] = t0:32
		t0 = 0
		mem32[ops + at.DecoderOps._pad] = t0:32
		addr.near @t0, probe
		mem64[ops + at.DecoderOps.probe] = t0
		addr.near @t0, query_scratch
		mem64[ops + at.DecoderOps.query_scratch] = t0
		addr.near @t0, stream_open
		mem64[ops + at.DecoderOps.open] = t0
		addr.near @t0, stream_read_f32
		mem64[ops + at.DecoderOps.read_f32] = t0
		addr.near @t0, stream_read_i16
		mem64[ops + at.DecoderOps.read_i16] = t0
		addr.near @t0, stream_seek
		mem64[ops + at.DecoderOps.seek] = t0
		addr.near @t0, stream_reset
		mem64[ops + at.DecoderOps.reset] = t0
		ret
	end
end

contract _cb_io_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _cb_io_3
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end
