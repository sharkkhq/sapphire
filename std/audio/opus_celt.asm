// std/audio/opus_celt.asm — Layer 1: Freestanding RFC 6716 Section 4.3 Opus CELT Decoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/audio/opus_ec.asm, std/math_f64_bits.asm
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import, pin-safe.
// Regions: rodata, text

module_version 1, 0, 0

import "types.asm" as at
import "opus_ec.asm" as ec
import "../math_f64_bits.asm" as fb

// ============================================================================
// Public Constants
// ============================================================================

SCRATCH_BYTES = 73728

// ============================================================================
// Internal Constants & Scratch Buffer Layout (all 16-byte aligned, <= 73728)
// ============================================================================

_NUM_BANDS     = 21
_OVERLAP_LEN   = 120
_PF_BUF_LEN    = 1024
_MAX_FRAME     = 960
_MAX_PVQ_K     = 128
_CWRS_CAP      = 0x100000000

// Persistent state in caller scratch
_OFF_OLD_BAND_E = 0
_OFF_OLD_LOG_E  = 352
_OFF_OLD_LOG_E2 = 704
_OFF_BG_LOG_E   = 1056
_OFF_OVERLAP    = 1408
_OFF_PF_BUF     = 3328
_OFF_WINDOW     = 19712

// Per-frame work buffers in caller scratch
_OFF_CUR_E      = 20672
_OFF_TF_RES     = 21024
_OFF_OFFSETS    = 21120
_OFF_CAPS       = 21216
_OFF_PULSES     = 21312
_OFF_FINE_Q     = 21408
_OFF_FINE_P     = 21504
_OFF_BAND_BITS  = 21600
_OFF_SPEC       = 21696
_OFF_TIME       = 37056
_OFF_TMP_Y      = 54336
_OFF_CWRS_U     = 55360
_OFF_FFT_Z_RE   = 56384
_OFF_FFT_Z_IM   = 60224
_OFF_FFT_Y_RE   = 64064
_OFF_FFT_Y_IM   = 67904
_OFF_FRAME_CTX  = 71744
_OFF_CWRS_U_BIG = 72000
_OFF_COLLAPSE   = 73088
_OFF_BITS1      = 73152
_OFF_BITS2      = 73248
_OFF_THRESH     = 73344
_OFF_TRIM_OFF   = 73440

// Frame context field offsets inside _OFF_FRAME_CTX (256 bytes)
_CTX_LM           = 0
_CTX_FRAME_SIZE   = 4
_CTX_START        = 8
_CTX_END          = 12
_CTX_CHANS        = 16
_CTX_OUT_CHANS    = 20
_CTX_TOTAL_BITS   = 24
_CTX_SILENCE      = 28
_CTX_TRANSIENT    = 32
_CTX_SHORT_BLOCKS = 36
_CTX_INTRA        = 40
_CTX_SPREAD       = 44
_CTX_ALLOC_TRIM   = 48
_CTX_INTENSITY    = 52
_CTX_DUAL_STEREO  = 56
_CTX_ANTI_COLL    = 60
_CTX_PF_PERIOD    = 64
_CTX_PF_TAPSET    = 68
_CTX_PF_GAIN      = 72
_CTX_BALANCE      = 80
_CTX_CODED_BANDS  = 84
_CTX_REM_BITS_Q3  = 88
_CTX_ANTI_COLL_ON = 96
_CTX_PREV_PF_PER  = 100
_CTX_PREV_PF_TAP  = 104
_CTX_PREV_PF_GAIN = 112

// IEEE-754 f64 bit-pattern constants
_F64_ZERO         = 0x0000000000000000
_F64_ONE          = 0x3FF0000000000000
_F64_TWO          = 0x4000000000000000
_F64_HALF         = 0x3FE0000000000000
_F64_NEG_HALF     = 0xBFE0000000000000
_F64_QUARTER      = 0x3FD0000000000000
_F64_INV_SQRT2    = 0x3FE6A09E667F3BCD
_F64_EPS          = 0x3CD203AF9EE75616
_F64_NEG_9        = 0xC022000000000000
_F64_NEG_28       = 0xC03C000000000000
_F64_POS_32       = 0x4040000000000000
_F64_POS_15_5     = 0x402F000000000000
_F64_PREEMPH      = 0x3FEB333333333333
_F64_INV_32768    = 0x3F00000000000000
_F64_PF_GAIN_STEP = 0x3FB8000000000000
_F64_INV_16       = 0x3FB0000000000000
_F64_HALF_PI      = 0x3FF921FB54442D18
_F64_NEG_1_5      = 0xBFF8000000000000
_F64_INV_2P31     = 0x3E00000000000000
_F64_INV_240      = 0x3F71111111111111
_F64_BETA_INTRA   = 0x3FC3330000000000
_F64_POS_0_75     = 0x3FE8000000000000
_F64_DENORM_EXP   = 0x3CD0000000000000
_F64_EXP_MASK     = 0x7FF0000000000000

// ============================================================================
// Caller-Owned Structs (layout=c + static assertions)
// ============================================================================

struct CeltDecoder, layout=c
	scratch:           ptr
	scratch_len:       usize
	channels:          u32
	loss_count:        u32
	postfilter_period: u32
	postfilter_gain:   u32
	postfilter_tapset: u32
	rng_state:         u32
	preemph_mem:       u32[2]
	initialized:       u32
	_pad:              u32
end

assert CeltDecoder.SIZE == 56
assert CeltDecoder.ALIGN == 8
assert CeltDecoder.scratch == 0
assert CeltDecoder.scratch_len == 8
assert CeltDecoder.channels == 16
assert CeltDecoder.loss_count == 20
assert CeltDecoder.postfilter_period == 24
assert CeltDecoder.postfilter_gain == 28
assert CeltDecoder.postfilter_tapset == 32
assert CeltDecoder.rng_state == 36
assert CeltDecoder.preemph_mem == 40
assert CeltDecoder.initialized == 48
assert CeltDecoder._pad == 52

struct CeltFrameDesc, layout=c
	ec:             ptr
	dst_f32:        ptr
	frame_size:     u32
	start_band:     u32
	end_band:       u32
	coded_channels: u32
	out_channels:   u32
	is_plc:         u32
	_pad:           u32
	_pad2:          u32
end

assert CeltFrameDesc.SIZE == 48
assert CeltFrameDesc.ALIGN == 8
assert CeltFrameDesc.ec == 0
assert CeltFrameDesc.dst_f32 == 8
assert CeltFrameDesc.frame_size == 16
assert CeltFrameDesc.start_band == 20
assert CeltFrameDesc.end_band == 24
assert CeltFrameDesc.coded_channels == 28
assert CeltFrameDesc.out_channels == 32
assert CeltFrameDesc.is_plc == 36
assert CeltFrameDesc._pad == 40
assert CeltFrameDesc._pad2 == 44

struct _ThetaDesc, layout=c
	ec:        ptr
	n_bins:    u32
	b_q3:      i32
	b_blocks:  u32
	b0_blocks: u32
	lm:        i32
	band_i:    u32
	stereo:    u32
	intens:    u32
	rem_bits:  i64
	itheta:    i32
	imid:      i32
	iside:     i32
	delta:     i32
	qalloc:    i32
	inv:       u32
	fill:      u32
	_pad:      u32
end

assert _ThetaDesc.SIZE == 80

struct _BandCall, layout=c
	dst_p:         ptr
	n_bins:        u32
	b_q3:          i32
	b_blocks:      u32
	lm:            i32
	band_i:        u32
	tf_chg:        i32
	gain:          u64
	cm:            u32
	fill:          u32
	lowband_p:     ptr
	lowband_out_p: ptr
end

assert _BandCall.SIZE == 64

struct _PartFrame, layout=c
	dst_p:      ptr
	gain:       u64
	tell_pre:   i64
	lowband_p:  ptr
	n_bins:     u32
	b_q3:       i32
	b_blocks:   u32
	b0_blocks:  u32
	lm:         i32
	state:      u32
	mbits:      i32
	sbits:      i32
	cm_left:    u32
	imid:       u32
	iside:      u32
	itheta:     u32
	swapped:    u32
	fill:       u32
end

assert _PartFrame.SIZE == 88

// ============================================================================
// Public Contracts (All <= 4 GP args, Hydro FFI annotated, 6-ABI pin-safe)
// ============================================================================

// hydro: function query_scratch(): usize
contract query_scratch
	inputs    none
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function init(dec: *CeltDecoder, channels: u32, scratch: *u8, scratch_len: usize): i32
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function reset(dec: *CeltDecoder)
contract reset
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function decode_frame(dec: *CeltDecoder, desc: *const CeltFrameDesc): i32
contract decode_frame
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 2560
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts (All <= 4 GP args, 6-ABI pin-safe)
// ============================================================================

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _sdiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _isqrt32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _bitexact_cos
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _bitexact_log2tan
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _get_pulses
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _cwrs_log2_frac_m1
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _cwrs_build_row
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _exp_rotation
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

contract _haar1
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract _hadamard_deinterleave
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _stereo_merge
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _compute_theta
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

contract _anti_collapse
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

contract _umod64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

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

contract _rng_next
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _init_window
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

contract _unquant_coarse_energy
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 352
	stack_net 0
end

contract _decode_tf_and_alloc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 640
	stack_net 0
end

contract _unquant_fine_energy
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _unquant_energy_finalise
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _noise_fill_unit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract _decode_pvq_leaf
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 960
	stack_net 0
end

contract _decode_pvq_band
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1920
	stack_net 0
end

contract _quant_all_bands
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 2432
	stack_net 0
end

contract _denormalise_bands
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

contract _imdct_block
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 448
	stack_net 0
end

contract _synthesize_and_output
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 832
	stack_net 0
end

contract _decode_plc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end

// ============================================================================
// Read-Only Tables (RFC 6716 Section 4.3)
// ============================================================================

region rodata, align=16

// Standard 48 kHz band boundaries (22 entries, multiply by 1 << LM)
_ebands:
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 20, 24, 28, 34, 40, 48, 60, 78, 100

	// Mean band energies in Q4 (divide by 16.0 for DB6, RFC 6716 Table 55)
_emeans_q4:
	byte 103, 100, 92, 85, 81, 77, 72, 70, 78, 75, 73, 71, 78, 74, 69, 72, 70, 74, 76, 71, 60

	// log2(eBands[i+1] - eBands[i]) in Q3 bits
_log_n:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 8, 8, 8, 8, 16, 16, 16, 21, 21, 24, 29, 34, 36

	// RFC 6716 §4.3.2.1 Laplace probability model e_prob_model[4][2][42]
_e_prob_model:
	// LM = 0 (120) inter
	byte 72, 127, 65, 129, 66, 128, 65, 128, 64, 128, 62, 128, 64, 128
	byte 64, 128, 92, 78, 92, 79, 92, 78, 90, 79, 116, 41, 115, 40
	byte 114, 40, 132, 26, 132, 26, 145, 17, 161, 12, 176, 10, 177, 11
	// LM = 0 (120) intra
	byte 24, 179, 48, 138, 54, 135, 54, 132, 53, 134, 56, 133, 55, 132
	byte 55, 132, 61, 114, 70, 96, 74, 88, 75, 88, 87, 74, 89, 66
	byte 91, 67, 100, 59, 108, 50, 120, 40, 122, 37, 97, 43, 78, 50
	// LM = 1 (240) inter
	byte 83, 78, 84, 81, 88, 75, 86, 74, 87, 71, 90, 73, 93, 74
	byte 93, 74, 109, 40, 114, 36, 117, 34, 117, 34, 143, 17, 145, 18
	byte 146, 19, 162, 12, 165, 10, 178, 7, 189, 6, 190, 8, 177, 9
	// LM = 1 (240) intra
	byte 23, 178, 54, 115, 63, 102, 66, 98, 69, 99, 74, 89, 71, 91
	byte 73, 91, 78, 89, 86, 80, 92, 66, 93, 64, 102, 59, 103, 60
	byte 104, 60, 117, 52, 123, 44, 138, 35, 133, 31, 97, 38, 77, 45
	// LM = 2 (480) inter
	byte 61, 90, 93, 60, 105, 42, 107, 41, 110, 45, 116, 38, 113, 38
	byte 112, 38, 124, 26, 132, 27, 136, 19, 140, 20, 155, 14, 159, 16
	byte 158, 18, 170, 13, 177, 10, 187, 8, 192, 6, 175, 9, 159, 10
	// LM = 2 (480) intra
	byte 21, 178, 59, 110, 71, 86, 75, 85, 84, 83, 91, 66, 88, 73
	byte 87, 72, 92, 75, 98, 72, 105, 58, 107, 54, 115, 52, 114, 55
	byte 112, 56, 129, 51, 132, 40, 150, 33, 140, 29, 98, 35, 77, 42
	// LM = 3 (960) inter
	byte 42, 121, 96, 66, 108, 43, 111, 40, 117, 44, 123, 32, 120, 36
	byte 119, 33, 127, 33, 134, 34, 139, 21, 147, 23, 152, 20, 158, 25
	byte 154, 26, 166, 21, 173, 16, 184, 13, 184, 10, 150, 13, 139, 15
	// LM = 3 (960) intra
	byte 22, 178, 63, 114, 74, 82, 84, 83, 92, 82, 103, 62, 96, 72
	byte 96, 67, 101, 73, 107, 72, 113, 55, 118, 52, 125, 52, 118, 52
	byte 117, 55, 135, 49, 137, 39, 157, 32, 145, 29, 97, 33, 77, 40

	// RFC 6716 cache_caps50[4][2][21]: cap[i] = (cache_caps50[21*(2*LM+C-1)+i] + 64) * C * N >> 2
_cache_caps50:
	// LM = 0, C = 1
	byte 224, 224, 224, 224, 224, 224, 224, 224, 160, 160, 160, 160, 185, 185, 185, 178, 178, 168, 134, 61, 37
	// LM = 0, C = 2
	byte 224, 224, 224, 224, 224, 224, 224, 224, 240, 240, 240, 240, 207, 207, 207, 198, 198, 183, 144, 66, 40
	// LM = 1, C = 1
	byte 160, 160, 160, 160, 160, 160, 160, 160, 185, 185, 185, 185, 193, 193, 193, 183, 183, 172, 138, 64, 38
	// LM = 1, C = 2
	byte 240, 240, 240, 240, 240, 240, 240, 240, 207, 207, 207, 207, 204, 204, 204, 193, 193, 180, 143, 66, 40
	// LM = 2, C = 1
	byte 185, 185, 185, 185, 185, 185, 185, 185, 193, 193, 193, 193, 193, 193, 193, 183, 183, 172, 138, 65, 39
	// LM = 2, C = 2
	byte 207, 207, 207, 207, 207, 207, 207, 207, 204, 204, 204, 204, 201, 201, 201, 188, 188, 176, 141, 66, 40
	// LM = 3, C = 1
	byte 193, 193, 193, 193, 193, 193, 193, 193, 193, 193, 193, 193, 194, 194, 194, 184, 184, 173, 139, 65, 39
	// LM = 3, C = 2
	byte 204, 204, 204, 204, 204, 204, 204, 204, 201, 201, 201, 201, 198, 198, 198, 187, 187, 175, 140, 66, 40

	// RFC 6716 Table 58: band_allocation[11][21]
_band_allocation:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 90, 80, 75, 69, 63, 56, 49, 40, 34, 29, 20, 18, 10, 0, 0, 0, 0, 0, 0, 0, 0
	byte 110, 100, 90, 84, 78, 71, 65, 58, 51, 45, 39, 32, 26, 20, 12, 0, 0, 0, 0, 0, 0
	byte 118, 110, 103, 93, 86, 80, 75, 70, 65, 59, 53, 47, 40, 31, 23, 15, 4, 0, 0, 0, 0
	byte 126, 119, 112, 104, 95, 89, 83, 78, 72, 66, 60, 54, 47, 39, 32, 25, 17, 12, 1, 0, 0
	byte 134, 127, 120, 114, 103, 97, 91, 85, 78, 72, 66, 60, 54, 47, 41, 35, 29, 23, 16, 10, 1
	byte 144, 137, 130, 124, 113, 107, 101, 95, 88, 82, 76, 70, 64, 57, 51, 45, 39, 33, 26, 15, 1
	byte 152, 145, 138, 132, 123, 117, 111, 105, 98, 92, 86, 80, 74, 67, 61, 55, 49, 43, 36, 20, 1
	byte 162, 155, 148, 142, 133, 127, 121, 115, 108, 102, 96, 90, 84, 77, 71, 65, 59, 53, 46, 30, 1
	byte 172, 165, 158, 152, 143, 137, 131, 125, 118, 112, 106, 100, 94, 87, 81, 75, 69, 63, 56, 45, 20
	byte 200, 200, 200, 200, 200, 200, 200, 200, 198, 193, 188, 183, 178, 173, 168, 163, 158, 153, 148, 129, 104

	// RFC 6716 LOG2_FRAC_TABLE[24] (Q3 log2(k+1))
_log2_frac_table:
	byte 0, 8, 13, 16, 19, 21, 23, 24, 26, 27, 28, 29, 30, 31, 32, 32, 33, 34, 34, 35, 36, 36, 37, 37

	// RFC 6716 Hadamard ordery table (offset by stride - 2; N=2, 4, 8, 16)
_ordery_table:
	byte 1, 0
	byte 3, 0, 2, 1
	byte 7, 0, 4, 3, 6, 1, 5, 2
	byte 15, 0, 8, 7, 12, 3, 11, 4, 14, 1, 9, 6, 13, 2, 10, 5

	// RFC 6716 quant_band recombine collapse-mask deinterleave & interleave tables
_bit_deinterleave_table:
	byte 0x00, 0x03, 0x0C, 0x0F, 0x30, 0x33, 0x3C, 0x3F
	byte 0xC0, 0xC3, 0xCC, 0xCF, 0xF0, 0xF3, 0xFC, 0xFF
_bit_interleave_table:
	byte 0, 1, 1, 1, 2, 3, 3, 3, 2, 3, 3, 3, 2, 3, 3, 3

	// RFC 6716 exp_rotation spread factors: NONE=0, LIGHT=15, NORMAL=10, AGGRESSIVE=5
_spread_factors:
	byte 0, 15, 10, 5

	align 2
	// RFC 6716 compute_qn exp2_table8[8]
_exp2_table8:
	word 16384, 17866, 19483, 21247, 23170, 25267, 27554, 30048

	// RFC 6716 Table 56: tf_select_table[4][8] (signed i8)
_tf_select_table:
	byte 0, 0xFF, 0, 0xFF, 0, 0xFF, 0, 0xFF
	byte 0, 0xFF, 0, 0xFE, 1, 0, 1, 0xFF
	byte 0, 0xFE, 0, 0xFD, 2, 0, 1, 0xFF
	byte 0, 0xFE, 0, 0xFD, 3, 0, 1, 0xFF

	// ICDF tables for range decoder
_tapset_icdf:
	byte 2, 1, 0

_spread_icdf:
	byte 25, 23, 2, 0

_trim_icdf:
	byte 126, 124, 119, 109, 87, 41, 19, 9, 4, 2, 0

_small_energy_icdf:
	byte 2, 1, 0

	align 8
	// Inter-frame coarse energy prediction alpha[4] and beta[4] (f64)
_pred_coef:
	qword 0x3FECC00000000000, 0x3FE9800000000000, 0x3FE4C00000000000, 0x3FE0000000000000

_beta_coef:
	qword 0x3FED70C000000000, 0x3FE5C28000000000, 0x3FD7AE0000000000, 0x3FC99A0000000000

	// 3-tap comb postfilter weights (3 tapsets x 3 f64s)
_pf_taps:
	qword 0x3FD3A00000000000, 0x3FCBC80000000000, 0x3FC0980000000000
	qword 0x3FDDB00000000000, 0x3FD1280000000000, 0x0000000000000000
	qword 0x3FE9980000000000, 0x3FB9A00000000000, 0x0000000000000000

	// 15-point IFFT twiddle table: cos(2*pi*k/15), sin(2*pi*k/15) for k = 0..14
_dft15_cos:
	qword 0x3FF0000000000000, 0x3FED3BC3AEFF7F95, 0x3FE5698496E20BD8, 0x3FD3C6EF372FE950
	qword 0xBFBAC2609B3C5762, 0xBFDFFFFFFFFFFFFC, 0xBFE9E3779B97F4A7, 0xBFEF4CFC327A0080
	qword 0xBFEF4CFC327A0080, 0xBFE9E3779B97F4A9, 0xBFE0000000000004, 0xBFBAC2609B3C57A3
	qword 0x3FD3C6EF372FE94C, 0x3FE5698496E20BDA, 0x3FED3BC3AEFF7F96

_dft15_sin:
	qword 0x0000000000000000, 0x3FDA07F921061AD0, 0x3FE7C7D7A833BEC1, 0x3FEE6F0E134454FF
	qword 0x3FEFD31F94F867C7, 0x3FEBB67AE8584CAB, 0x3FE2CF2304755A5F, 0x3FCA9CD9AC4258F5
	qword 0xBFCA9CD9AC4258EC, 0xBFE2CF2304755A5D, 0xBFEBB67AE8584CA8, 0xBFEFD31F94F867C6
	qword 0xBFEE6F0E13445500, 0xBFE7C7D7A833BEC0, 0xBFDA07F921061AD0

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- Low-level portable GP helpers ----

_udiv64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0

		if den == 0 then
			res = 0
			ret
		end
		if_arch aarch64
			udiv @t0, @num, @den
			mov @res, @t0
		elseif_arch x86_64
			mov @t0, @den
			mov @res, @num
			xor rdx, rdx
			div @t0
		end
		ret
	end

_sdiv64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0

		if den == 0 then
			res = 0
			ret
		end
		if_arch aarch64
			sdiv @t0, @num, @den
			mov @res, @t0
		elseif_arch x86_64
			mov @t0, @den
			mov @res, @num
			cqo
			idiv @t0
		end
		ret
	end

// _isqrt32(val: u64) -> u64 (exact floor(sqrt(val)) for val < 2^32)
_isqrt32:
	do
		let val @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let a1 @ abi.arg1, a2 @ abi.arg2

		a1 = val
		a2 = 0
		movi @t0, 0x40000000
		while t0 >u a1 do
			t0 >>= 2
		end
		while t0 ~= 0 do
			t1 = a2
			t1 += t0
			if a1 >=u t1 then
				a1 -= t1
				a2 >>= 1
				a2 += t0
			else
				a2 >>= 1
			end
			t0 >>= 2
		end
		res = a2
		ret
	end

// _bitexact_cos(x: u64) -> u64 (RFC 6716 exact Q15 cosine for x in 0..16384)
_bitexact_cos:
	do
		let x @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let a1 @ abi.arg1

		// x2 = (4096 + x * x) >> 13
		t0 = x
		t0 *= t0
		movi @t1, 4096
		t0 += t1
		t0 >>= 13
		// t0 = x2 (0..32768)
		// t = ((16384 + -626 * x2) >>s 15)
		movi @t1, -626
		t1 *= t0
		movi @a1, 16384
		t1 += a1
		if_arch aarch64
			asr @t1, @t1, #15
		elseif_arch x86_64
			sar @t1, 15
		end
		// t = ((16384 + (8277 + t) * x2) >>s 15)
		movi @a1, 8277
		t1 += a1
		t1 *= t0
		movi @a1, 16384
		t1 += a1
		if_arch aarch64
			asr @t1, @t1, #15
		elseif_arch x86_64
			sar @t1, 15
		end
		// t = ((16384 + (-7651 + t) * x2) >>s 15)
		movi @a1, -7651
		t1 += a1
		t1 *= t0
		movi @a1, 16384
		t1 += a1
		if_arch aarch64
			asr @t1, @t1, #15
		elseif_arch x86_64
			sar @t1, 15
		end
		// return 1 + (32767 - x2) + t
		movi @a1, 32768
		a1 -= t0
		a1 += t1
		res = a1
		ret
	end

// _bitexact_log2tan(isin: u64, icos: u64) -> i64 (RFC 6716 exact Q11 log2(isin/icos))
_bitexact_log2tan:
	do
		let isin @ abi.arg0, icos @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let a2 @ abi.arg2, a3 @ abi.arg3

		// lc = bit_length(icos)
		t0 = icos
		a2 = 0
		while t0 ~= 0 do
			t0 >>= 1
			a2 += 1
		end
		// ls = bit_length(isin)
		t0 = isin
		a3 = 0
		while t0 ~= 0 do
			t0 >>= 1
			a3 += 1
		end

		// icos <<= (15 - lc)
		t0 = icos
		t1 = 15
		if t1 >=u a2 then
			t1 -= a2
			while t1 >u 0 do
				t0 <<= 1
				t1 -= 1
			end
		else
			t1 = a2
			t1 -= 15
			while t1 >u 0 do
				t0 >>= 1
				t1 -= 1
			end
		end
		icos = t0

		// isin <<= (15 - ls)
		t0 = isin
		t1 = 15
		if t1 >=u a3 then
			t1 -= a3
			while t1 >u 0 do
				t0 <<= 1
				t1 -= 1
			end
		else
			t1 = a3
			t1 -= 15
			while t1 >u 0 do
				t0 >>= 1
				t1 -= 1
			end
		end
		isin = t0

		// res = (ls - lc) << 11
		a3 -= a2
		a3 <<= 11

		// t_s = FRAC_MUL16(isin, FRAC_MUL16(isin, -2597) + 7932)
		movi @t0, -2597
		t0 *= isin
		movi @t1, 16384
		t0 += t1
		if_arch aarch64
			asr @t0, @t0, #15
		elseif_arch x86_64
			sar @t0, 15
		end
		movi @t1, 7932
		t0 += t1
		t0 *= isin
		movi @t1, 16384
		t0 += t1
		if_arch aarch64
			asr @t0, @t0, #15
		elseif_arch x86_64
			sar @t0, 15
		end
		a3 += t0

		// t_c = FRAC_MUL16(icos, FRAC_MUL16(icos, -2597) + 7932)
		movi @t0, -2597
		t0 *= icos
		movi @t1, 16384
		t0 += t1
		if_arch aarch64
			asr @t0, @t0, #15
		elseif_arch x86_64
			sar @t0, 15
		end
		movi @t1, 7932
		t0 += t1
		t0 *= icos
		movi @t1, 16384
		t0 += t1
		if_arch aarch64
			asr @t0, @t0, #15
		elseif_arch x86_64
			sar @t0, 15
		end
		a3 -= t0

		res = a3
		ret
	end

// _get_pulses(q: u64) -> u64 (RFC 6716 pseudo-pulse to K mapping)
_get_pulses:
	do
		let q @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if q <u 8 then
			res := q
			ret
		end
		t0 = q
		t0 &= 7
		t0 += 8
		t1 = q
		t1 >>= 3
		t1 -= 1
		while t1 >u 0 do
			t0 <<= 1
			t1 -= 1
		end
		res = t0
		ret
	end

// _cwrs_log2_frac_m1(v: u64) -> u64
// Computes exact RFC 6716 cache[q] = log2_frac_ceil(v, 3) - 1 for 1 <= v < 2^32.
_cwrs_log2_frac_m1:
	do
		let v @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let a1 @ abi.arg1, a2 @ abi.arg2

		// l = bit_length(v) - 1
		t0 = v
		a1 = 0
		while t0 >u 1 do
			t0 >>= 1
			a1 += 1
		end
		// Check if power of 2: (v & (v - 1)) == 0
		t0 = v
		t0 -= 1
		t0 &= v
		if t0 == 0 then
			a1 <<= 3
			if a1 >u 0 then
				a1 -= 1
			end
			res = a1
			ret
		end
		// Normalize v so bit 15 is MSB (ceiling-rounded right shift matching RFC 6716 cache_bits50)
		t0 = v
		if a1 >u 15 then
			t1 = a1
			t1 -= 15
			a2 = 0
			while t1 >u 0 do
				a2 |= t0
				a2 &= 1
				t0 >>= 1
				t1 -= 1
			end
			if a2 ~= 0 then
				t0 += 1
				movi @t1, 65536
				if t0 >=u t1 then
					t0 >>= 1
					a1 += 1
				end
			end
		else
			t1 = 15
			t1 -= a1
			while t1 >u 0 do
				t0 <<= 1
				t1 -= 1
			end
		end
		// 3 squaring iterations for Q3 fractional bits
		a2 = 3
		while a2 >u 0 do
			t0 *= t0
			t0 >>= 15
			t1 = t0
			t1 >>= 16
			a1 <<= 1
			a1 |= t1
			if t1 ~= 0 then
				t0 >>= 1
			end
			a2 -= 1
		end
		res = a1
		ret
	end

// _cwrs_build_row(u_buf: *u64, n_bins: u64, max_k: u64) -> u64
// Builds CWRS U_N[0..max_k+1] in u_buf (capped at _CWRS_CAP = 2^32). Returns max_k.
_cwrs_build_row:
	do
		let u_buf @ abi.arg0, n_bins @ abi.arg1, max_k @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_n @ abi.s0, s_k @ abi.s1, s_lim @ abi.s2, s_cap @ abi.s3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_lim = max_k
			s_lim += 1
			s_cap = 1
			s_cap <<= 32

			t0 = 0
			mem64[u_buf] = t0
			t0 = 1
			s_k = 1
			while s_k <=u s_lim do
				mem64[u_buf + s_k * 8] = t0
				s_k += 1
			end

			s_n = 2
			while s_n <=u n_bins do
				// t1 = prev_diag
				t1 = 0
				s_k = 1
				while s_k <=u s_lim do
					t0 = mem64[u_buf + s_k * 8]
					a3 = s_k
					a3 -= 1
					a3 = mem64[u_buf + a3 * 8]
					a3 += t0
					a3 += t1
					if a3 >u s_cap then
						a3 = s_cap
					end
					mem64[u_buf + s_k * 8] = a3
					t1 = t0
					s_k += 1
				end
				s_n += 1
			end

			res = max_k
		end
		ret
	end

_umod64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if den == 0 then
			res = 0
			ret
		end
		if_arch aarch64
			udiv @t0, @num, @den
			msub @res, @t0, @den, @num
		elseif_arch x86_64
			mov @t0, @den
			mov @res, @num
			xor rdx, rdx
			div @t0
			mov @t1, rdx
			mov @res, @t1
		end
		ret
	end

_shl64:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = val
		t1:32 = sh:32
		if t1:32 >=u 64 then
			res = 0
			ret
		end
		if_arch aarch64
			lsl @res, @t0, @t1
		elseif_arch x86_64
			mov rcx, @t1
			shl @t0, cl
			mov @res, @t0
		end
		ret
	end

_shr64:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = val
		t1:32 = sh:32
		if t1:32 >=u 64 then
			res = 0
			ret
		end
		if_arch aarch64
			lsr @res, @t0, @t1
		elseif_arch x86_64
			mov rcx, @t1
			shr @t0, cl
			mov @res, @t0
		end
		ret
	end

// _rng_next(dec: *CeltDecoder) -> u32 (LCG: state = state * 1664525 + 1013904223)
_rng_next:
	do
		let dec @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = mem32[dec + CeltDecoder.rng_state]
		movi @t1, 1664525
		t0 *= t1
		movi @t1, 1013904223
		t0:32 += t1:32
		mem32[dec + CeltDecoder.rng_state] = t0:32
		res:32 = t0:32
		ret
	end

// _init_window(scratch: *u8)
// Precomputes CELT 120-sample Vorbis overlap window:
// w[n] = sin((pi/2) * sin(pi * (n + 0.5) / 240)^2) for n = 0..119
_init_window:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let s_win @ abi.s0, s_i @ abi.s1, s_tmp @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			movi @s_tmp, _OFF_WINDOW
			s_win = a0
			s_win += s_tmp

			s_i = 0
			while s_i <u _OVERLAP_LEN do
				// x = (i + 0.5) * (pi / 240)
				a0 = s_i
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_HALF
				invoke fb.add
				a0 := res
				movi @a1, fb.PI
				invoke fb.mul
				a0 := res
				movi @a1, _F64_INV_240
				invoke fb.mul
				a0 := res
				invoke fb.sin
				// s = sin(x)^2 * (pi/2)
				a0 := res
				a1 = res
				invoke fb.mul
				a0 := res
				movi @a1, _F64_HALF_PI
				invoke fb.mul
				a0 := res
				invoke fb.sin
				mem64[s_win + s_i * 8] = res
				s_i += 1
			end
		end
		ret
	end

// ============================================================================
// Public API: query_scratch, init, reset
// ============================================================================

align 16
query_scratch:
	do
		let res @ abi.ret0
		movi @res, SCRATCH_BYTES
		ret
	end

align 16
init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0
		let s_dec @ abi.s0, s_ch @ abi.s1, s_scr @ abi.s2, s_slen @ abi.s3

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		a1:32 := a1:32
		if a1:32 <u 1 then
			res = at.Status.INVALID
			ret
		end
		if a1:32 >u 2 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end
		movi @t0, SCRATCH_BYTES
		if a3 <u t0 then
			res = at.Status.BUFFER
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_dec = a0
			s_ch = a1
			s_scr = a2
			s_slen = a3

			mem64[s_dec + CeltDecoder.scratch] = s_scr
			mem64[s_dec + CeltDecoder.scratch_len] = s_slen
			mem32[s_dec + CeltDecoder.channels] = s_ch:32
			t0 = 1
			mem32[s_dec + CeltDecoder.initialized] = t0:32
			t0 = 0
			mem32[s_dec + CeltDecoder._pad] = t0:32

			a0 = s_scr
			invoke _init_window

			a0 = s_dec
			invoke reset

			res = at.Status.OK
		end
		ret
	end

align 16
reset:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_scr @ abi.s1, s_i @ abi.s2

		if a0 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_dec = a0
			s_scr = mem64[s_dec + CeltDecoder.scratch]

			t0 = 0
			mem32[s_dec + CeltDecoder.loss_count] = t0:32
			mem32[s_dec + CeltDecoder.postfilter_period] = t0:32
			mem32[s_dec + CeltDecoder.postfilter_gain] = t0:32
			mem32[s_dec + CeltDecoder.postfilter_tapset] = t0:32
			mem32[s_dec + CeltDecoder.preemph_mem] = t0:32
			mem32[s_dec + CeltDecoder.preemph_mem + 4] = t0:32
			t0 = 0
			mem32[s_dec + CeltDecoder.rng_state] = t0:32

			if s_scr ~= 0 then
				// Zero oldBandE (2*21 f64)
				s_i = 0
				t0 = 0
				while s_i <u 42 do
					mem64[s_scr + s_i * 8] = t0
					s_i += 1
				end

				// Initialize oldLogE, oldLogE2, bgLogE to -28.0
				movi @t0, _F64_NEG_28
				s_i = 0
				while s_i <u 42 do
					t1 = s_scr
					t1 += _OFF_OLD_LOG_E
					mem64[t1 + s_i * 8] = t0
					t1 = s_scr
					t1 += _OFF_OLD_LOG_E2
					mem64[t1 + s_i * 8] = t0
					t1 = s_scr
					t1 += _OFF_BG_LOG_E
					mem64[t1 + s_i * 8] = t0
					s_i += 1
				end

				// Zero overlap_buf (2*120 = 240 f64)
				movi @t1, _OFF_OVERLAP
				t1 += s_scr
				s_i = 0
				t0 = 0
				while s_i <u 240 do
					mem64[t1 + s_i * 8] = t0
					s_i += 1
				end

				// Zero postfilter_buf (2*1024 = 2048 f64)
				movi @t1, _OFF_PF_BUF
				t1 += s_scr
				s_i = 0
				t0 = 0
				while s_i <u 2048 do
					mem64[t1 + s_i * 8] = t0
					s_i += 1
				end
			end
		end
		ret
	end

// ============================================================================
// Stage 1: Coarse Energy Decoding (RFC 6716 §4.3.2.1)
// ============================================================================

// _unquant_coarse_energy(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
_unquant_coarse_energy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_scr @ abi.s0, s_ec @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_chan @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alpha: u64, beta: u64, prev0: u64, prev1: u64, prob_p: u64, qi_f: u64, end_b: u64, nch: u64, tot_bits: u64), align 16
			s_scr = mem64[a0 + CeltDecoder.scratch]
			s_ec = mem64[a1 + CeltFrameDesc.ec]
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0
			t0 = mem32[s_ctx + _CTX_TOTAL_BITS]
			mem64[stack + frame.tot_bits] = t0

			// prev[0] = prev[1] = 0.0
			t0 = 0
			mem64[stack + frame.prev0] = t0
			mem64[stack + frame.prev1] = t0

			// Select alpha, beta and prob_model row based on LM and intra
			t0 = mem32[s_ctx + _CTX_INTRA]
			t1 = mem32[s_ctx + _CTX_LM]
			if t0 ~= 0 then
				a0 = 0
				mem64[stack + frame.alpha] = a0
				movi @a0, _F64_BETA_INTRA
				mem64[stack + frame.beta] = a0
			else
				addr.near @a0, _pred_coef
				a0 = mem64[a0 + t1 * 8]
				mem64[stack + frame.alpha] = a0
				addr.near @a0, _beta_coef
				a0 = mem64[a0 + t1 * 8]
				mem64[stack + frame.beta] = a0
			end

			// prob_p = _e_prob_model + (LM * 2 + intra) * 42
			t1 <<= 1
			t1 += t0
			t0 = 42
			t1 *= t0
			addr.near @a0, _e_prob_model
			a0 += t1
			mem64[stack + frame.prob_p] = a0

			// Zero cur_e for bands outside [start..end)
			movi @t0, _OFF_CUR_E
			t0 += s_scr
			s_i = 0
			t1 = 0
			while s_i <u 42 do
				mem64[t0 + s_i * 8] = t1
				s_i += 1
			end

			s_i = mem32[s_ctx + _CTX_START]
			.ce_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .ce_done
			end

			s_chan = 0
			.ce_ch_loop:
			t0 = mem64[stack + frame.nch]
			if s_chan >=u t0 then
				goto .ce_next_band
			end

			// Check remaining budget: rem = total_bits - ec.tell(ec)
			a0 = s_ec
			invoke ec.tell
			t0 = mem64[stack + frame.tot_bits]
			t0 -= res
			// t0 is remaining bits (signed)
			if t0 <s 1 then
				// Out of bits: qi = -1
				res = -1
			elseif t0 <s 2 then
				a0 = s_ec
				a1 = 1
				invoke ec.dec_bit_logp
				// 0 -> 0, 1 -> -1
				if res ~= 0 then
					res = -1
				end
			elseif t0 <s 15 then
				a0 = s_ec
				addr.near @a1, _small_energy_icdf
				a2 = 2
				invoke ec.dec_icdf
				// 0 -> 0, 1 -> -1, 2 -> -2
				t1 = 0
				t1 -= res
				res = t1
			else
				t1 = mem64[stack + frame.prob_p]
				a0 = s_i
				a0 <<= 1
				a1 = mem8[t1 + a0]
				a1 <<= 7
				a0 += 1
				a2 = mem8[t1 + a0]
				a2 <<= 6
				a0 = s_ec
				invoke ec.laplace_decode
			end

			// Convert qi (i64) to f64
			a0 := res
			invoke fb.from_i64
			mem64[stack + frame.qi_f] = res

			// oldE = max(-9.0, oldBandE[chan * 21 + i])
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			a0 = mem64[s_scr + t0 * 8]
			movi @a1, _F64_NEG_9
			invoke fb.max

			// cur = alpha * oldE + prev[chan] + qi_f
			a0 := res
			a1 = mem64[stack + frame.alpha]
			invoke fb.mul
			a0 := res
			if s_chan == 0 then
				a1 = mem64[stack + frame.prev0]
			else
				a1 = mem64[stack + frame.prev1]
			end
			invoke fb.add
			a0 := res
			a1 = mem64[stack + frame.qi_f]
			invoke fb.add

			// Clamp cur to [-28.0, 32.0]
			a0 := res
			movi @a1, _F64_NEG_28
			movi @a2, _F64_POS_32
			invoke fb.clamp

			// Store cur_e[chan * 21 + i]
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			movi @t1, _OFF_CUR_E
			t1 += s_scr
			mem64[t1 + t0 * 8] = res

			// prev[chan] = prev[chan] + qi_f - beta * qi_f
			a0 = mem64[stack + frame.qi_f]
			a1 = mem64[stack + frame.beta]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.qi_f]
			invoke fb.sub
			a0 := res
			if s_chan == 0 then
				a1 = mem64[stack + frame.prev0]
				invoke fb.add
				mem64[stack + frame.prev0] = res
			else
				a1 = mem64[stack + frame.prev1]
				invoke fb.add
				mem64[stack + frame.prev1] = res
			end

			s_chan += 1
			goto .ce_ch_loop

			.ce_next_band:
			s_i += 1
			goto .ce_band_loop

			.ce_done:
		end
		ret
	end

// ============================================================================
// Stage 2: TF Change, Spread, Dynalloc, Trim, Stereo Flags & Bit Allocation
// ============================================================================

// _decode_tf_and_alloc(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
_decode_tf_and_alloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_scr @ abi.s0, s_ec @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start_b: u64, end_b: u64, lm: u64, nch: u64, tot_bits: u64, tot_q3: u64, is_tr: u64, tf_rsv: u64, tf_chg: u64, curr_tf: u64, logp: u64, dlogp: u64, quanta: u64, boost: u64, total_v: u64, lo_v: u64, hi_v: u64, mid_v: u64, sum_v: u64, skip_rsv: u64, int_rsv: u64, dual_rsv: u64, skip_st: u64, done_v: u64, cb_v: u64, left_v: u64, perc_v: u64, bal_v: u64, step_v: u64, den_v: u64, nclogn_v: u64, off_v: u64, exc_v: u64), align 16
			s_scr = mem64[a0 + CeltDecoder.scratch]
			s_ec = mem64[a1 + CeltFrameDesc.ec]
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_START]
			mem64[stack + frame.start_b] = t0
			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_LM]
			mem64[stack + frame.lm] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0
			t0 = mem32[s_ctx + _CTX_TOTAL_BITS]
			mem64[stack + frame.tot_bits] = t0
			t0 <<= 3
			mem64[stack + frame.tot_q3] = t0
			t0 = mem32[s_ctx + _CTX_TRANSIENT]
			mem64[stack + frame.is_tr] = t0

			// ---- 2a. TF decode (RFC 6716 §4.3.2.2) ----
			a0 = s_ec
			invoke ec.tell
			t0 = mem64[stack + frame.lm]
			t1 = 0
			if t0 >u 0 then
				a0 := res
				a0 += 1
				a1 = mem64[stack + frame.tot_bits]
				if a0 <=s a1 then
					t1 = 1
				end
			end
			mem64[stack + frame.tf_rsv] = t1

			t0 = 0
			mem64[stack + frame.tf_chg] = t0
			mem64[stack + frame.curr_tf] = t0
			t1 = mem64[stack + frame.is_tr]
			if t1 ~= 0 then
				t0 = 2
			else
				t0 = 4
			end
			mem64[stack + frame.logp] = t0

			s_i = mem64[stack + frame.start_b]
			.tf_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .tf_after
			end
			a0 = s_ec
			invoke ec.tell
			t0 = mem64[stack + frame.logp]
			res += t0
			t1 = mem64[stack + frame.tot_bits]
			t0 = mem64[stack + frame.tf_rsv]
			t1 -= t0
			if res <=s t1 then
				a0 = s_ec
				a1 = mem64[stack + frame.logp]
				invoke ec.dec_bit_logp
				t0 = mem64[stack + frame.curr_tf]
				t0 ^= res
				mem64[stack + frame.curr_tf] = t0
				t1 = mem64[stack + frame.tf_chg]
				t1 |= t0
				mem64[stack + frame.tf_chg] = t1
			end
			movi @t0, _OFF_TF_RES
			t0 += s_scr
			t1 = mem64[stack + frame.curr_tf]
			mem32[t0 + s_i * 4] = t1:32
			t0 = mem64[stack + frame.is_tr]
			if t0 ~= 0 then
				t1 = 4
			else
				t1 = 5
			end
			mem64[stack + frame.logp] = t1
			s_i += 1
			goto .tf_loop

			.tf_after:
			// tf_select bit if reserved and table entries differ
			s_tmp = 0
			t0 = mem64[stack + frame.tf_rsv]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.lm]
				a0 <<= 3
				a1 = mem64[stack + frame.is_tr]
				a1 <<= 2
				a0 += a1
				a1 = mem64[stack + frame.tf_chg]
				a0 += a1
				addr.near @t1, _tf_select_table
				t0 = mem8[t1 + a0]
				a0 += 2
				t1 = mem8[t1 + a0]
				if t0 ~= t1 then
					a0 = s_ec
					a1 = 1
					invoke ec.dec_bit_logp
					s_tmp = res
				end
			end
			// Map tf_res[i] through tf_select_table
			s_i = mem64[stack + frame.start_b]
			.tf_map_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .tf_map_done
			end
			movi @t0, _OFF_TF_RES
			t0 += s_scr
			a0 = mem32[t0 + s_i * 4]
			a1 = mem64[stack + frame.lm]
			a1 <<= 3
			a0 += a1
			a1 = mem64[stack + frame.is_tr]
			a1 <<= 2
			a0 += a1
			a1 = s_tmp
			a1 <<= 1
			a0 += a1
			addr.near @t1, _tf_select_table
			a0 = mem8[t1 + a0]
			a0 = sext8(a0)
			mem32[t0 + s_i * 4] = a0:32
			s_i += 1
			goto .tf_map_loop
			.tf_map_done:

			// ---- 2b. Spread decision (RFC 6716 §4.3.3) ----
			a0 = s_ec
			invoke ec.tell
			res += 4
			t0 = mem64[stack + frame.tot_bits]
			if res <=s t0 then
				a0 = s_ec
				addr.near @a1, _spread_icdf
				a2 = 5
				invoke ec.dec_icdf
			else
				res = 2
			end
			mem32[s_ctx + _CTX_SPREAD] = res:32

			// ---- 2c. init_caps: cap[i] = (cache_caps50[21*(2*LM+C-1)+i] + 64) * C * N >> 2 ----
			t0 = mem64[stack + frame.lm]
			t0 <<= 1
			t1 = mem64[stack + frame.nch]
			t1 -= 1
			t0 += t1
			t1 = _NUM_BANDS
			t0 *= t1
			addr.near @s_tmp, _cache_caps50
			s_tmp += t0
			s_i = 0
			while s_i <u _NUM_BANDS do
				addr.near @t0, _ebands
				a0 = s_i
				a0 += 1
				t1 = mem8[t0 + a0]
				a0 = mem8[t0 + s_i]
				t1 -= a0
				a0 = t1
				a1 = mem64[stack + frame.lm]
				invoke _shl64
				// res = N = (eBands[i+1] - eBands[i]) << LM
				t0 = mem8[s_tmp + s_i]
				t0 += 64
				t1 = mem64[stack + frame.nch]
				t0 *= t1
				t0 *= res
				t0 >>= 2
				movi @t1, _OFF_CAPS
				t1 += s_scr
				mem32[t1 + s_i * 4] = t0:32
				movi @t1, _OFF_OFFSETS
				t1 += s_scr
				a0 = 0
				mem32[t1 + s_i * 4] = a0:32
				s_i += 1
			end

			// ---- 2d. Dynalloc boost loop (RFC 6716 §4.3.3) ----
			t0 = 6
			mem64[stack + frame.dlogp] = t0
			s_i = mem64[stack + frame.start_b]
			.dyn_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .dyn_done
			end
			addr.near @t0, _ebands
			a0 = s_i
			a0 += 1
			t1 = mem8[t0 + a0]
			a0 = mem8[t0 + s_i]
			t1 -= a0
			a0 = mem64[stack + frame.nch]
			t1 *= a0
			a0 = t1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			// quanta = min(width << 3, max(48, width))
			t0 = res
			if t0 <u 48 then
				t0 = 48
			end
			t1 = res
			t1 <<= 3
			if t0 >u t1 then
				t0 = t1
			end
			mem64[stack + frame.quanta] = t0

			t0 = mem64[stack + frame.dlogp]
			mem64[stack + frame.logp] = t0
			t0 = 0
			mem64[stack + frame.boost] = t0

			.dyn_boost_loop:
			a0 = s_ec
			invoke ec.tell_frac
			t0 = mem64[stack + frame.logp]
			t0 <<= 3
			res += t0
			t1 = mem64[stack + frame.tot_q3]
			if res >=u t1 then
				goto .dyn_boost_end
			end
			movi @t0, _OFF_CAPS
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			t1 = mem64[stack + frame.boost]
			if t1 >=u t0 then
				goto .dyn_boost_end
			end
			a0 = s_ec
			a1 = mem64[stack + frame.logp]
			invoke ec.dec_bit_logp
			if res == 0 then
				goto .dyn_boost_end
			end
			t0 = mem64[stack + frame.quanta]
			t1 = mem64[stack + frame.boost]
			t1 += t0
			mem64[stack + frame.boost] = t1
			t1 = mem64[stack + frame.tot_q3]
			if t1 >=u t0 then
				t1 -= t0
			else
				t1 = 0
			end
			mem64[stack + frame.tot_q3] = t1
			t0 = 1
			mem64[stack + frame.logp] = t0
			goto .dyn_boost_loop

			.dyn_boost_end:
			t0 = mem64[stack + frame.boost]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.dlogp]
				if t1 >u 2 then
					t1 -= 1
					mem64[stack + frame.dlogp] = t1
				end
			end
			movi @t1, _OFF_OFFSETS
			t1 += s_scr
			mem32[t1 + s_i * 4] = t0:32
			s_i += 1
			goto .dyn_band_loop

			.dyn_done:

			// ---- 2e. Allocation trim (RFC 6716 §4.3.3) ----
			a0 = s_ec
			invoke ec.tell_frac
			res += 48
			t0 = mem64[stack + frame.tot_q3]
			if res <=u t0 then
				a0 = s_ec
				addr.near @a1, _trim_icdf
				a2 = 7
				invoke ec.dec_icdf
			else
				res = 5
			end
			mem32[s_ctx + _CTX_ALLOC_TRIM] = res:32

			// ---- 2f. Anti-collapse reservation & total Q3 budget ----
			// bits = (total_bits << 3) - ec_tell_frac(ec) - 1
			a0 = s_ec
			invoke ec.tell_frac
			t0 = mem64[stack + frame.tot_bits]
			t0 <<= 3
			t0 -= res
			t0 -= 1
			// anti_collapse_rsv = (is_tr && lm >= 2 && bits >= ((lm + 2) << 3)) ? 8 : 0
			t1 = 0
			a1 = mem64[stack + frame.is_tr]
			if a1 ~= 0 then
				a1 = mem64[stack + frame.lm]
				if a1 >=u 2 then
					a2 = a1
					a2 += 2
					a2 <<= 3
					if t0 >=s a2 then
						t1 = 8
					end
				end
			end
			mem32[s_ctx + _CTX_ANTI_COLL] = t1:32
			t0 -= t1
			if t0 <s 0 then
				t0 = 0
			end
			mem64[stack + frame.total_v] = t0

			// Zero pulses, fine_quant, fine_priority, band_bits
			s_i = 0
			t0 = 0
			while s_i <u _NUM_BANDS do
				movi @t1, _OFF_PULSES
				t1 += s_scr
				mem32[t1 + s_i * 4] = t0:32
				movi @t1, _OFF_FINE_Q
				t1 += s_scr
				mem32[t1 + s_i * 4] = t0:32
				movi @t1, _OFF_FINE_P
				t1 += s_scr
				mem32[t1 + s_i * 4] = t0:32
				movi @t1, _OFF_BAND_BITS
				t1 += s_scr
				mem32[t1 + s_i * 4] = t0:32
				s_i += 1
			end

			// ---- 2g. Exact RFC 6716 §4.3.3 clt_compute_allocation ----
			// skip_rsv = total >= 8 ? 8 : 0
			t0 = mem64[stack + frame.total_v]
			if t0 >=s 8 then
				t1 = 8
				t0 -= 8
			else
				t1 = 0
			end
			mem64[stack + frame.skip_rsv] = t1
			mem64[stack + frame.total_v] = t0

			// intensity_rsv & dual_stereo_rsv (stereo only)
			t1 = 0
			mem64[stack + frame.int_rsv] = t1
			mem64[stack + frame.dual_rsv] = t1
			a0 = mem64[stack + frame.nch]
			if a0 == 2 then
				a1 = mem64[stack + frame.end_b]
				a2 = mem64[stack + frame.start_b]
				a1 -= a2
				addr.near @a2, _log2_frac_table
				t1 = mem8[a2 + a1]
				if t1 <=s t0 then
					mem64[stack + frame.int_rsv] = t1
					t0 -= t1
					if t0 >=s 8 then
						t1 = 8
						t0 -= 8
					else
						t1 = 0
					end
					mem64[stack + frame.dual_rsv] = t1
					mem64[stack + frame.total_v] = t0
				end
			end

			// Compute thresh[j] and trim_offset[j] for j = start .. end - 1
			s_i = mem64[stack + frame.start_b]
			.alloc_pre_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .alloc_pre_done
			end
			addr.near @t0, _ebands
			a0 = s_i
			a0 += 1
			t1 = mem8[t0 + a0]
			a0 = mem8[t0 + s_i]
			t1 -= a0
			// t1 = N0 = eBands[j+1] - eBands[j]
			s_tmp = t1
			a0 = t1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			// res = N = N0 << LM
			// thresh[j] = max(C << 3, (3 * N) >> 1)
			t0 = res
			t0 += res
			t0 += res
			t0 >>= 1
			t1 = mem64[stack + frame.nch]
			t1 <<= 3
			if t0 <s t1 then
				t0 = t1
			end
			movi @a0, _OFF_THRESH
			a0 += s_scr
			mem32[a0 + s_i * 4] = t0:32

			// trim_offset[j] = (C * N0 * (alloc_trim - 5 - lm) * (end - j - 1) * (1 << (lm + 3))) >>s 6
			t0 = mem32[s_ctx + _CTX_ALLOC_TRIM]
			t0 -= 5
			t1 = mem64[stack + frame.lm]
			t0 -= t1
			t1 = mem64[stack + frame.nch]
			t0 *= t1
			t0 *= s_tmp
			t1 = mem64[stack + frame.end_b]
			t1 -= s_i
			t1 -= 1
			t0 *= t1
			a0 = 1
			a1 = mem64[stack + frame.lm]
			a1 += 3
			mem64[stack + frame.sum_v] = t0
			invoke _shl64
			t0 = mem64[stack + frame.sum_v]
			t0 *= res
			if_arch aarch64
				asr @t0, @t0, #6
			elseif_arch x86_64
				sar @t0, 6
			end
			// if N == 1 (N0 == 1 && lm == 0): trim_offset[j] -= C << 3
			if s_tmp == 1 then
				t1 = mem64[stack + frame.lm]
				if t1 == 0 then
					t1 = mem64[stack + frame.nch]
					t1 <<= 3
					t0 -= t1
				end
			end
			movi @a0, _OFF_TRIM_OFF
			a0 += s_scr
			mem32[a0 + s_i * 4] = t0:32

			s_i += 1
			goto .alloc_pre_loop
			.alloc_pre_done:

			// Coarse binary search over _band_allocation rows: lo = 0, hi = 11
			t0 = 0
			mem64[stack + frame.lo_v] = t0
			t0 = 11
			mem64[stack + frame.hi_v] = t0

			.alloc_coarse_loop:
			t0 = mem64[stack + frame.hi_v]
			t1 = mem64[stack + frame.lo_v]
			t0 -= t1
			if t0 <=u 1 then
				goto .alloc_coarse_done
			end
			t0 = mem64[stack + frame.lo_v]
			t1 = mem64[stack + frame.hi_v]
			t0 += t1
			t0 >>= 1
			mem64[stack + frame.mid_v] = t0

			t0 = 0
			mem64[stack + frame.done_v] = t0
			mem64[stack + frame.sum_v] = t0
			s_i = mem64[stack + frame.end_b]
			.alloc_coarse_eval:
			t0 = mem64[stack + frame.start_b]
			if s_i <=u t0 then
				goto .alloc_coarse_eval_done
			end
			s_i -= 1
			// bitsj = (C * N0 * band_allocation[mid * 21 + j]) << lm >> 2
			addr.near @t0, _ebands
			a0 = s_i
			a0 += 1
			t1 = mem8[t0 + a0]
			a0 = mem8[t0 + s_i]
			t1 -= a0
			a0 = mem64[stack + frame.nch]
			t1 *= a0
			a0 = mem64[stack + frame.mid_v]
			a1 = _NUM_BANDS
			a0 *= a1
			a0 += s_i
			addr.near @a2, _band_allocation
			a0 = mem8[a2 + a0]
			t1 *= a0
			a0 = t1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			res >>= 2
			// if bitsj > 0: bitsj = max(0, bitsj + trim_off[j])
			if res >s 0 then
				movi @t0, _OFF_TRIM_OFF
				t0 += s_scr
				t0 = mem32[t0 + s_i * 4]
				t0 = sext32(t0)
				res += t0
				if res <s 0 then
					res = 0
				end
			end
			// bitsj += offsets[j]
			movi @t0, _OFF_OFFSETS
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			res += t0
			// if bitsj >= thresh[j] || done
			movi @t0, _OFF_THRESH
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			t1 = mem64[stack + frame.done_v]
			if res >=s t0 then
				t1 = res
				a0 = 1
				mem64[stack + frame.done_v] = a0
				movi @a1, _OFF_CAPS
				a1 += s_scr
				a1 = mem32[a1 + s_i * 4]
				if t1 >s a1 then
					t1 = a1
				end
				t0 = mem64[stack + frame.sum_v]
				t0 += t1
				mem64[stack + frame.sum_v] = t0
			elseif t1 ~= 0 then
				movi @a1, _OFF_CAPS
				a1 += s_scr
				a1 = mem32[a1 + s_i * 4]
				if res >s a1 then
					res = a1
				end
				t0 = mem64[stack + frame.sum_v]
				t0 += res
				mem64[stack + frame.sum_v] = t0
			else
				a1 = mem64[stack + frame.nch]
				a1 <<= 3
				if res >=s a1 then
					t0 = mem64[stack + frame.sum_v]
					t0 += a1
					mem64[stack + frame.sum_v] = t0
				end
			end
			goto .alloc_coarse_eval

			.alloc_coarse_eval_done:
			t0 = mem64[stack + frame.sum_v]
			t1 = mem64[stack + frame.total_v]
			a0 = mem64[stack + frame.mid_v]
			if t0 >s t1 then
				mem64[stack + frame.hi_v] = a0
			else
				mem64[stack + frame.lo_v] = a0
			end
			goto .alloc_coarse_loop

			.alloc_coarse_done:
			// Populate bits1[j], bits2[j], skip_start
			t0 = mem64[stack + frame.start_b]
			mem64[stack + frame.skip_st] = t0
			s_i = t0
			.alloc_b12_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .alloc_b12_done
			end
			addr.near @t0, _ebands
			a0 = s_i
			a0 += 1
			t1 = mem8[t0 + a0]
			a0 = mem8[t0 + s_i]
			t1 -= a0
			a0 = mem64[stack + frame.nch]
			t1 *= a0
			s_tmp = t1
			// bits1j = (C * N0 * band_allocation[lo * 21 + j]) << lm >> 2
			a0 = mem64[stack + frame.lo_v]
			a1 = _NUM_BANDS
			a0 *= a1
			a0 += s_i
			addr.near @a2, _band_allocation
			a0 = mem8[a2 + a0]
			a0 *= s_tmp
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			res >>= 2
			if res >s 0 then
				movi @t0, _OFF_TRIM_OFF
				t0 += s_scr
				t0 = mem32[t0 + s_i * 4]
				t0 = sext32(t0)
				res += t0
				if res <s 0 then
					res = 0
				end
			end
			t0 = mem64[stack + frame.lo_v]
			if t0 >u 0 then
				movi @t1, _OFF_OFFSETS
				t1 += s_scr
				t1 = mem32[t1 + s_i * 4]
				res += t1
			end
			mem64[stack + frame.sum_v] = res
			// bits2j = hi >= 11 ? cap[j] : (C * N0 * band_allocation[hi * 21 + j]) << lm >> 2
			t0 = mem64[stack + frame.hi_v]
			if t0 >=u 11 then
				movi @t1, _OFF_CAPS
				t1 += s_scr
				res = mem32[t1 + s_i * 4]
			else
				a0 = t0
				a1 = _NUM_BANDS
				a0 *= a1
				a0 += s_i
				addr.near @a2, _band_allocation
				a0 = mem8[a2 + a0]
				a0 *= s_tmp
				a1 = mem64[stack + frame.lm]
				invoke _shl64
				res >>= 2
				if res >s 0 then
					movi @t0, _OFF_TRIM_OFF
					t0 += s_scr
					t0 = mem32[t0 + s_i * 4]
					t0 = sext32(t0)
					res += t0
					if res <s 0 then
						res = 0
					end
				end
			end
			movi @t1, _OFF_OFFSETS
			t1 += s_scr
			t1 = mem32[t1 + s_i * 4]
			res += t1
			if t1 >u 0 then
				mem64[stack + frame.skip_st] = s_i
			end
			t0 = mem64[stack + frame.sum_v]
			res -= t0
			if res <s 0 then
				res = 0
			end
			movi @t1, _OFF_BITS1
			t1 += s_scr
			mem32[t1 + s_i * 4] = t0:32
			movi @t1, _OFF_BITS2
			t1 += s_scr
			mem32[t1 + s_i * 4] = res:32

			s_i += 1
			goto .alloc_b12_loop
			.alloc_b12_done:

			// ---- interp_bits2pulses: 6-step fine binary search (lo=0, hi=64) ----
			t0 = 0
			mem64[stack + frame.lo_v] = t0
			mem64[stack + frame.step_v] = t0
			t0 = 64
			mem64[stack + frame.hi_v] = t0

			.alloc_fine_loop:
			t0 = mem64[stack + frame.step_v]
			if t0 >=u 6 then
				goto .alloc_fine_done
			end
			t0 = mem64[stack + frame.lo_v]
			t1 = mem64[stack + frame.hi_v]
			t0 += t1
			t0 >>= 1
			mem64[stack + frame.mid_v] = t0

			t0 = 0
			mem64[stack + frame.done_v] = t0
			mem64[stack + frame.sum_v] = t0
			s_i = mem64[stack + frame.end_b]
			.alloc_fine_eval:
			t0 = mem64[stack + frame.start_b]
			if s_i <=u t0 then
				goto .alloc_fine_eval_done
			end
			s_i -= 1
			movi @t0, _OFF_BITS2
			t0 += s_scr
			a0 = mem32[t0 + s_i * 4]
			a1 = mem64[stack + frame.mid_v]
			a0 *= a1
			a0 >>= 6
			movi @t0, _OFF_BITS1
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			a0 += t0
			// a0 = tmp
			movi @t0, _OFF_THRESH
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			t1 = mem64[stack + frame.done_v]
			if a0 >=s t0 then
				a1 = 1
				mem64[stack + frame.done_v] = a1
				movi @a2, _OFF_CAPS
				a2 += s_scr
				a2 = mem32[a2 + s_i * 4]
				if a0 >s a2 then
					a0 = a2
				end
				t0 = mem64[stack + frame.sum_v]
				t0 += a0
				mem64[stack + frame.sum_v] = t0
			elseif t1 ~= 0 then
				movi @a2, _OFF_CAPS
				a2 += s_scr
				a2 = mem32[a2 + s_i * 4]
				if a0 >s a2 then
					a0 = a2
				end
				t0 = mem64[stack + frame.sum_v]
				t0 += a0
				mem64[stack + frame.sum_v] = t0
			else
				a2 = mem64[stack + frame.nch]
				a2 <<= 3
				if a0 >=s a2 then
					t0 = mem64[stack + frame.sum_v]
					t0 += a2
					mem64[stack + frame.sum_v] = t0
				end
			end
			goto .alloc_fine_eval

			.alloc_fine_eval_done:
			t0 = mem64[stack + frame.sum_v]
			t1 = mem64[stack + frame.total_v]
			a0 = mem64[stack + frame.mid_v]
			if t0 >s t1 then
				mem64[stack + frame.hi_v] = a0
			else
				mem64[stack + frame.lo_v] = a0
			end
			t0 = mem64[stack + frame.step_v]
			t0 += 1
			mem64[stack + frame.step_v] = t0
			goto .alloc_fine_loop

			.alloc_fine_done:
			// Populate initial band_bits[j] and psum using lo_v
			t0 = 0
			mem64[stack + frame.done_v] = t0
			mem64[stack + frame.sum_v] = t0
			s_i = mem64[stack + frame.end_b]
			.alloc_init_bb:
			t0 = mem64[stack + frame.start_b]
			if s_i <=u t0 then
				goto .alloc_init_bb_done
			end
			s_i -= 1
			movi @t0, _OFF_BITS2
			t0 += s_scr
			a0 = mem32[t0 + s_i * 4]
			a1 = mem64[stack + frame.lo_v]
			a0 *= a1
			a0 >>= 6
			movi @t0, _OFF_BITS1
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			a0 += t0
			movi @t0, _OFF_THRESH
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			t1 = mem64[stack + frame.done_v]
			if a0 <s t0 then
				if t1 == 0 then
					a2 = mem64[stack + frame.nch]
					a2 <<= 3
					if a0 >=s a2 then
						a0 = a2
					else
						a0 = 0
					end
				end
			else
				a1 = 1
				mem64[stack + frame.done_v] = a1
			end
			movi @a2, _OFF_CAPS
			a2 += s_scr
			a2 = mem32[a2 + s_i * 4]
			if a0 >s a2 then
				a0 = a2
			end
			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			mem32[t1 + s_i * 4] = a0:32
			t0 = mem64[stack + frame.sum_v]
			t0 += a0
			mem64[stack + frame.sum_v] = t0
			goto .alloc_init_bb

			.alloc_init_bb_done:
			// codedBands loop (band skipping)
			t0 = mem64[stack + frame.end_b]
			mem64[stack + frame.cb_v] = t0
			.alloc_skip_loop:
			s_i = mem64[stack + frame.cb_v]
			s_i -= 1
			t0 = mem64[stack + frame.skip_st]
			if s_i <=s t0 then
				// Return unused skip_rsv
				t0 = mem64[stack + frame.total_v]
				t1 = mem64[stack + frame.skip_rsv]
				t0 += t1
				mem64[stack + frame.total_v] = t0
				goto .alloc_skip_done
			end
			// left = total - psum
			t0 = mem64[stack + frame.total_v]
			t1 = mem64[stack + frame.sum_v]
			t0 -= t1
			if t0 <s 0 then
				t0 = 0
			end
			mem64[stack + frame.left_v] = t0
			// percoeff = left / (eBands[cb] - eBands[start])
			addr.near @a2, _ebands
			a1 = mem64[stack + frame.cb_v]
			a1 = mem8[a2 + a1]
			a0 = mem64[stack + frame.start_b]
			a0 = mem8[a2 + a0]
			a1 -= a0
			s_tmp = a1
			a0 = t0
			invoke _udiv64
			mem64[stack + frame.perc_v] = res
			// left -= span * percoeff
			t0 = mem64[stack + frame.left_v]
			t1 = s_tmp
			t1 *= res
			t0 -= t1
			// rem = max(left - (eBands[j] - eBands[start]), 0)
			addr.near @a2, _ebands
			a0 = mem8[a2 + s_i]
			a1 = mem64[stack + frame.start_b]
			a1 = mem8[a2 + a1]
			a0 -= a1
			t0 -= a0
			if t0 <s 0 then
				t0 = 0
			end
			// band_bits = bits[j] + percoeff * (eBands[cb] - eBands[j]) + rem
			a0 = mem64[stack + frame.cb_v]
			a0 = mem8[a2 + a0]
			a1 = mem8[a2 + s_i]
			a0 -= a1
			a1 = mem64[stack + frame.perc_v]
			a0 *= a1
			a0 += t0
			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			t1 = mem32[t1 + s_i * 4]
			a0 += t1
			s_tmp = a0
			// Check if band_bits >= max(thresh[j], alloc_floor + 8)
			movi @t0, _OFF_THRESH
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			t1 = mem64[stack + frame.nch]
			t1 <<= 3
			t1 += 8
			if t0 <s t1 then
				t0 = t1
			end
			if s_tmp >=s t0 then
				t1 = mem64[stack + frame.skip_rsv]
				if t1 ~= 0 then
					a0 = s_ec
					a1 = 1
					invoke ec.dec_bit_logp
					if res ~= 0 then
						goto .alloc_skip_done
					end
					t0 = mem64[stack + frame.sum_v]
					t0 += 8
					mem64[stack + frame.sum_v] = t0
					s_tmp -= 8
				else
					goto .alloc_skip_done
				end
			end
			// Dynamically mark band s_i as skipped
			t0 = mem64[stack + frame.sum_v]
			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			a0 = mem32[t1 + s_i * 4]
			t0 -= a0
			a1 = mem64[stack + frame.int_rsv]
			t0 -= a1
			if a1 >u 0 then
				a2 = s_i
				a0 = mem64[stack + frame.start_b]
				a2 -= a0
				addr.near @a0, _log2_frac_table
				a1 = mem8[a0 + a2]
				mem64[stack + frame.int_rsv] = a1
			end
			t0 += a1
			a2 = mem64[stack + frame.nch]
			a2 <<= 3
			if s_tmp >=s a2 then
				t0 += a2
				mem32[t1 + s_i * 4] = a2:32
			else
				a0 = 0
				mem32[t1 + s_i * 4] = a0:32
			end
			mem64[stack + frame.sum_v] = t0
			mem64[stack + frame.cb_v] = s_i
			goto .alloc_skip_loop

			.alloc_skip_done:
			t0 = mem64[stack + frame.cb_v]
			mem32[s_ctx + _CTX_CODED_BANDS] = t0:32

			// Decode intensity & dual_stereo if int_rsv > 0
			t0 = mem64[stack + frame.int_rsv]
			if t0 >u 0 then
				a0 = s_ec
				a1 = mem64[stack + frame.cb_v]
				t1 = mem64[stack + frame.start_b]
				a1 -= t1
				a1 += 1
				invoke ec.dec_uint
				t1 = mem64[stack + frame.start_b]
				res += t1
				mem32[s_ctx + _CTX_INTENSITY] = res:32
				if res <=u t1 then
					t0 = mem64[stack + frame.total_v]
					a0 = mem64[stack + frame.dual_rsv]
					t0 += a0
					mem64[stack + frame.total_v] = t0
					a0 = 0
					mem64[stack + frame.dual_rsv] = a0
				end
				t0 = mem64[stack + frame.dual_rsv]
				if t0 >u 0 then
					a0 = s_ec
					a1 = 1
					invoke ec.dec_bit_logp
					mem32[s_ctx + _CTX_DUAL_STEREO] = res:32
				else
					t0 = 0
					mem32[s_ctx + _CTX_DUAL_STEREO] = t0:32
				end
			else
				t0 = 0
				mem32[s_ctx + _CTX_INTENSITY] = t0:32
				mem32[s_ctx + _CTX_DUAL_STEREO] = t0:32
			end

			// Distribute leftover bits across start .. cb_v - 1
			t0 = mem64[stack + frame.total_v]
			t1 = mem64[stack + frame.sum_v]
			t0 -= t1
			mem64[stack + frame.left_v] = t0
			addr.near @a2, _ebands
			a1 = mem64[stack + frame.cb_v]
			a1 = mem8[a2 + a1]
			a0 = mem64[stack + frame.start_b]
			a0 = mem8[a2 + a0]
			a1 -= a0
			s_tmp = a1
			a0 = t0
			invoke _sdiv64
			mem64[stack + frame.perc_v] = res
			t0 = mem64[stack + frame.left_v]
			t1 = s_tmp
			t1 *= res
			t0 -= t1
			mem64[stack + frame.left_v] = t0

			s_i = mem64[stack + frame.start_b]
			.alloc_dist1:
			t0 = mem64[stack + frame.cb_v]
			if s_i >=u t0 then
				goto .alloc_dist1_done
			end
			addr.near @a2, _ebands
			a0 = s_i
			a0 += 1
			a0 = mem8[a2 + a0]
			a1 = mem8[a2 + s_i]
			a0 -= a1
			a1 = mem64[stack + frame.perc_v]
			a0 *= a1
			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			t0 = mem32[t1 + s_i * 4]
			t0 = sext32(t0)
			t0 += a0
			mem32[t1 + s_i * 4] = t0:32
			s_i += 1
			goto .alloc_dist1
			.alloc_dist1_done:

			s_i = mem64[stack + frame.start_b]
			.alloc_dist2:
			t0 = mem64[stack + frame.cb_v]
			if s_i >=u t0 then
				goto .alloc_dist2_done
			end
			t0 = mem64[stack + frame.left_v]
			if t0 <=s 0 then
				goto .alloc_dist2_done
			end
			addr.near @a2, _ebands
			a0 = s_i
			a0 += 1
			a0 = mem8[a2 + a0]
			a1 = mem8[a2 + s_i]
			a0 -= a1
			if t0 <s a0 then
				a0 = t0
			end
			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			a1 = mem32[t1 + s_i * 4]
			a1 = sext32(a1)
			a1 += a0
			mem32[t1 + s_i * 4] = a1:32
			t0 -= a0
			mem64[stack + frame.left_v] = t0
			s_i += 1
			goto .alloc_dist2
			.alloc_dist2_done:

			// ---- Derive fine_quant (ebits), fine_priority, pulses, balance ----
			t0 = 0
			mem64[stack + frame.bal_v] = t0
			s_i = mem64[stack + frame.start_b]
			.alloc_ebits_loop:
			t0 = mem64[stack + frame.cb_v]
			if s_i >=u t0 then
				goto .alloc_ebits_skipped
			end
			addr.near @a2, _ebands
			a0 = s_i
			a0 += 1
			a0 = mem8[a2 + a0]
			a1 = mem8[a2 + s_i]
			a0 -= a1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			// res = N
			s_tmp = res

			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			t0 = mem32[t1 + s_i * 4]
			t0 = sext32(t0)
			a0 = mem64[stack + frame.bal_v]
			t0 += a0
			// t0 = bit = bits[j] + balance
			if s_tmp >u 1 then
				movi @a1, _OFF_CAPS
				a1 += s_scr
				a1 = mem32[a1 + s_i * 4]
				a2 = t0
				a2 -= a1
				if a2 <s 0 then
					a2 = 0
				end
				mem64[stack + frame.exc_v] = a2
				t0 -= a2
				// t0 = bits[j] = bit - excess
				mem64[stack + frame.sum_v] = t0

				// den = C * N + ((C == 2 && N > 2 && !dual_stereo && j < intensity) ? 1 : 0)
				a0 = mem64[stack + frame.nch]
				a0 *= s_tmp
				a1 = mem64[stack + frame.nch]
				if a1 == 2 then
					if s_tmp >u 2 then
						a1 = mem32[s_ctx + _CTX_DUAL_STEREO]
						if a1 == 0 then
							a1 = mem32[s_ctx + _CTX_INTENSITY]
							if s_i <u a1 then
								a0 += 1
							end
						end
					end
				end
				mem64[stack + frame.den_v] = a0

				// NClogN = den * (logN[j] + (lm << 3))
				addr.near @a2, _log_n
				a1 = mem8[a2 + s_i]
				a2 = mem64[stack + frame.lm]
				a2 <<= 3
				a1 += a2
				a0 *= a1
				mem64[stack + frame.nclogn_v] = a0

				// offset = (NClogN >> 1) - den * 21
				a1 = a0
				if_arch aarch64
					asr @a1, @a1, #1
				elseif_arch x86_64
					sar @a1, 1
				end
				a2 = mem64[stack + frame.den_v]
				t1 = 21
				a2 *= t1
				a1 -= a2
				if s_tmp == 2 then
					a2 = mem64[stack + frame.den_v]
					a2 <<= 1
					a1 += a2
				end
				// if bits[j] + offset < den * 16: offset += NClogN >> 2
				// elseif bits[j] + offset < den * 24: offset += NClogN >> 3
				t1 = t0
				t1 += a1
				a2 = mem64[stack + frame.den_v]
				a2 <<= 4
				if t1 <s a2 then
					a2 = a0
					if_arch aarch64
						asr @a2, @a2, #2
					elseif_arch x86_64
						sar @a2, 2
					end
					a1 += a2
				else
					a2 = mem64[stack + frame.den_v]
					t0 = a2
					a2 <<= 4
					t0 <<= 3
					a2 += t0
					if t1 <s a2 then
						a2 = a0
						if_arch aarch64
							asr @a2, @a2, #3
						elseif_arch x86_64
							sar @a2, 3
						end
						a1 += a2
					end
				end
				mem64[stack + frame.off_v] = a1

				// ebits = max(0, bits[j] + offset + (den << 2)) / (den << 3)
				t0 = mem64[stack + frame.sum_v]
				t0 += a1
				a2 = mem64[stack + frame.den_v]
				a2 <<= 2
				t0 += a2
				if t0 <s 0 then
					t0 = 0
				end
				a0 = t0
				a1 = mem64[stack + frame.den_v]
				a1 <<= 3
				invoke _udiv64
				// res = ebits
				// if C * ebits > (bits[j] >> 3): ebits = bits[j] >> (C - 1) >> 3
				t0 = mem64[stack + frame.sum_v]
				t1 = t0
				if_arch aarch64
					asr @t1, @t1, #3
				elseif_arch x86_64
					sar @t1, 3
				end
				a3 = res
				a0 = mem64[stack + frame.nch]
				a0 *= a3
				if a0 >s t1 then
					a1 = mem64[stack + frame.nch]
					a1 -= 1
					if a1 ~= 0 then
						if_arch aarch64
							asr @t1, @t1, #1
						elseif_arch x86_64
							sar @t1, 1
						end
					end
					if t1 <s 0 then
						t1 = 0
					end
					a3 = t1
				end
				if a3 >u 8 then
					a3 = 8
				end
				// fine_priority = (ebits * (den << 3) >= bits[j] + offset) ? 1 : 0
				t0 = mem64[stack + frame.den_v]
				t0 <<= 3
				t0 *= a3
				t1 = mem64[stack + frame.sum_v]
				a0 = mem64[stack + frame.off_v]
				t1 += a0
				if t0 >=s t1 then
					a1 = 1
				else
					a1 = 0
				end
				movi @a2, _OFF_FINE_P
				a2 += s_scr
				mem32[a2 + s_i * 4] = a1:32

				// pulses[j] = bits[j] - (C * ebits << 3)
				t0 = mem64[stack + frame.sum_v]
				a0 = mem64[stack + frame.nch]
				a0 *= a3
				a0 <<= 3
				t0 -= a0
				if t0 <s 0 then
					t0 = 0
				end
				movi @a2, _OFF_PULSES
				a2 += s_scr
				mem32[a2 + s_i * 4] = t0:32
				movi @a2, _OFF_FINE_Q
				a2 += s_scr
				mem32[a2 + s_i * 4] = a3:32
			else
				// N == 1: all bits go to fine energy except C << 3
				a1 = mem64[stack + frame.nch]
				a1 <<= 3
				a2 = t0
				a2 -= a1
				if a2 <s 0 then
					a2 = 0
				end
				mem64[stack + frame.exc_v] = a2
				t0 -= a2
				if t0 <s 0 then
					t0 = 0
				end
				movi @a0, _OFF_PULSES
				a0 += s_scr
				mem32[a0 + s_i * 4] = t0:32
				a1 = 0
				movi @a0, _OFF_FINE_Q
				a0 += s_scr
				mem32[a0 + s_i * 4] = a1:32
				a1 = 1
				movi @a0, _OFF_FINE_P
				a0 += s_scr
				mem32[a0 + s_i * 4] = a1:32
				a3 = 0
			end

			// If excess > 0: allocate extra fine bits
			t0 = mem64[stack + frame.exc_v]
			if t0 >s 0 then
				a0 = t0
				a0 >>= 3
				a1 = mem64[stack + frame.nch]
				if a1 == 2 then
					a0 >>= 1
				end
				a2 = 8
				a2 -= a3
				if a0 >u a2 then
					a0 = a2
				end
				a3 += a0
				movi @t1, _OFF_FINE_Q
				t1 += s_scr
				mem32[t1 + s_i * 4] = a3:32
				// extra_bits = extra_fine * C << 3
				a0 *= a1
				a0 <<= 3
				// fine_priority[j] = extra_bits >= excess - balance
				a2 = t0
				t1 = mem64[stack + frame.bal_v]
				a2 -= t1
				if a0 >=s a2 then
					a1 = 1
				else
					a1 = 0
				end
				movi @t1, _OFF_FINE_P
				t1 += s_scr
				mem32[t1 + s_i * 4] = a1:32
				t0 -= a0
			end
			mem64[stack + frame.bal_v] = t0

			s_i += 1
			goto .alloc_ebits_loop

			.alloc_ebits_skipped:
			t0 = mem64[stack + frame.bal_v]
			mem32[s_ctx + _CTX_BALANCE] = t0:32
			// Skipped bands [cb_v .. end_b - 1] use all their bits for fine energy
			.alloc_skip_ebits:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .alloc_done
			end
			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			a0 = mem32[t1 + s_i * 4]
			a0 >>= 3
			a1 = mem64[stack + frame.nch]
			if a1 == 2 then
				a0 >>= 1
			end
			movi @t1, _OFF_FINE_Q
			t1 += s_scr
			mem32[t1 + s_i * 4] = a0:32
			a1 = 0
			movi @t1, _OFF_PULSES
			t1 += s_scr
			mem32[t1 + s_i * 4] = a1:32
			if a0 <u 1 then
				a1 = 1
			else
				a1 = 0
			end
			movi @t1, _OFF_FINE_P
			t1 += s_scr
			mem32[t1 + s_i * 4] = a1:32
			s_i += 1
			goto .alloc_skip_ebits

			.alloc_done:
		end
		ret
	end

// ============================================================================
// Stage 3: Fine Energy & Energy Finalise (RFC 6716 §4.3.2.3 - §4.3.2.4)
// ============================================================================

// _unquant_fine_energy(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
_unquant_fine_energy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_scr @ abi.s0, s_ec @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_chan @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(end_b: u64, nch: u64, fq: u64, scale: u64), align 16
			s_scr = mem64[a0 + CeltDecoder.scratch]
			s_ec = mem64[a1 + CeltFrameDesc.ec]
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0

			s_i = mem32[s_ctx + _CTX_START]
			.fe_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .fe_done
			end

			movi @t0, _OFF_FINE_Q
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			if t0 == 0 then
				goto .fe_next_band
			end
			mem64[stack + frame.fq] = t0

			// scale = 2^(-fq) = 1.0 / (1 << fq)
			a0 = 1
			a1 = t0
			invoke _shl64
			a0 := res
			invoke fb.from_i64
			a1 := res
			movi @a0, _F64_ONE
			invoke fb.div
			mem64[stack + frame.scale] = res

			s_chan = 0
			.fe_ch_loop:
			t0 = mem64[stack + frame.nch]
			if s_chan >=u t0 then
				goto .fe_next_band
			end

			a0 = s_ec
			a1 = mem64[stack + frame.fq]
			invoke ec.dec_bits

			// offset = (q2 + 0.5) * scale - 0.5
			a0 := res
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_HALF
			invoke fb.add
			a0 := res
			a1 = mem64[stack + frame.scale]
			invoke fb.mul
			a0 := res
			movi @a1, _F64_HALF
			invoke fb.sub

			// cur_e[chan * 21 + i] += offset
			a1 := res
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			movi @t1, _OFF_CUR_E
			t1 += s_scr
			a0 = mem64[t1 + t0 * 8]
			invoke fb.add
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			movi @t1, _OFF_CUR_E
			t1 += s_scr
			mem64[t1 + t0 * 8] = res

			s_chan += 1
			goto .fe_ch_loop

			.fe_next_band:
			s_i += 1
			goto .fe_band_loop

			.fe_done:
		end
		ret
	end

// _unquant_energy_finalise(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
_unquant_energy_finalise:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_scr @ abi.s0, s_ec @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_chan @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(end_b: u64, nch: u64, tot_bits: u64, prio: u64, scale: u64), align 16
			s_scr = mem64[a0 + CeltDecoder.scratch]
			s_ec = mem64[a1 + CeltFrameDesc.ec]
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0
			t0 = mem32[s_ctx + _CTX_TOTAL_BITS]
			mem64[stack + frame.tot_bits] = t0

			t0 = 0
			mem64[stack + frame.prio] = t0
			.ef_prio_loop:
			t0 = mem64[stack + frame.prio]
			if t0 >=u 2 then
				goto .ef_done
			end

			s_i = mem32[s_ctx + _CTX_START]
			.ef_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .ef_next_prio
			end

			movi @t0, _OFF_FINE_Q
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			if t0 >=u 8 then
				goto .ef_next_band
			end
			movi @t1, _OFF_FINE_P
			t1 += s_scr
			t1 = mem32[t1 + s_i * 4]
			a0 = mem64[stack + frame.prio]
			if t1 ~= a0 then
				goto .ef_next_band
			end

			// Check remaining bits: tell(ec) + C <= total_bits
			a0 = s_ec
			invoke ec.tell
			t1 = mem64[stack + frame.nch]
			res += t1
			t0 = mem64[stack + frame.tot_bits]
			if res >s t0 then
				goto .ef_done
			end

			// scale = 2^(-(fq + 1))
			movi @t0, _OFF_FINE_Q
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			t0 += 1
			a0 = 1
			a1 = t0
			invoke _shl64
			a0 := res
			invoke fb.from_i64
			a1 := res
			movi @a0, _F64_ONE
			invoke fb.div
			mem64[stack + frame.scale] = res

			s_chan = 0
			.ef_ch_loop:
			t0 = mem64[stack + frame.nch]
			if s_chan >=u t0 then
				goto .ef_next_band
			end
			a0 = s_ec
			a1 = 1
			invoke ec.dec_bits
			// offset = (q2 - 0.5) * scale
			a0 := res
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_HALF
			invoke fb.sub
			a0 := res
			a1 = mem64[stack + frame.scale]
			invoke fb.mul

			a1 := res
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			movi @t1, _OFF_CUR_E
			t1 += s_scr
			a0 = mem64[t1 + t0 * 8]
			invoke fb.add
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			movi @t1, _OFF_CUR_E
			t1 += s_scr
			mem64[t1 + t0 * 8] = res

			s_chan += 1
			goto .ef_ch_loop

			.ef_next_band:
			s_i += 1
			goto .ef_band_loop

			.ef_next_prio:
			t0 = mem64[stack + frame.prio]
			t0 += 1
			mem64[stack + frame.prio] = t0
			goto .ef_prio_loop

			.ef_done:
		end
		ret
	end

// ============================================================================
// Stage 4: Combinatorial PVQ & Band Decoding (RFC 6716 §4.3.4)
// ============================================================================

// _noise_fill_unit(dec: *CeltDecoder, dst_f64: *u64, n_bins: u64)
// Fills dst_f64[0..n_bins-1] with LCG PRNG normalized to unit L2 norm.
_noise_fill_unit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let s_dec @ abi.s0, s_dst @ abi.s1, s_n @ abi.s2, s_i @ abi.s3, s_sum @ abi.s4

		if a2 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_dec = a0
			s_dst = a1
			s_n = a2
			s_sum = 0

			s_i = 0
			while s_i <u s_n do
				a0 = s_dec
				invoke _rng_next
				// Exact RFC 6716 §4.3.4.3: (i32)seed >> 20
				a0 = sext32(res)
				if_arch aarch64
					asr @a0, @a0, #20
				else
					sar @a0, 20
				end
				invoke fb.from_i64
				mem64[s_dst + s_i * 8] = res
				a0 := res
				a1 = res
				invoke fb.mul
				a1 := res
				a0 = s_sum
				invoke fb.add
				s_sum = res
				s_i += 1
			end

			// Normalize by 1.0 / sqrt(sum)
			a0 = s_sum
			invoke fb.sqrt
			if res ~= 0 then
				a1 := res
				movi @a0, _F64_ONE
				invoke fb.div
				s_sum = res
				s_i = 0
				while s_i <u s_n do
					a0 = mem64[s_dst + s_i * 8]
					a1 = s_sum
					invoke fb.mul
					mem64[s_dst + s_i * 8] = res
					s_i += 1
				end
			else
				movi @a0, _F64_ONE
				mem64[s_dst] = a0
			end
		end
		ret
	end

// _exp_rotation(x_ptr: *f64, len: u64, stride: u64, packed_ks: u64)
// RFC 6716 §4.3.4.4 decoder spreading (dir = -1): packed_ks = (K << 32) | spread
_exp_rotation:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_x @ abi.s0, s_len @ abi.s1, s_str @ abi.s2, s_i @ abi.s3, s_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_val: u64, spread: u64, str2: u64, sub_len: u64, c_val: u64, s_val: u64, pass_str: u64, pass_c: u64, pass_s: u64, cur_x: u64, x1: u64, x2: u64, p1: u64, p2: u64), align 16
			s_x = a0
			s_len = a1
			s_str = a2
			t0 = a3
			t0 >>= 32
			mem64[stack + frame.k_val] = t0
			t1:32 = a3:32
			mem64[stack + frame.spread] = t1

			// if spread == 0 || 2*K >= len || stride == 0: return
			if t1 == 0 then
				goto .er_done
			end
			if t1 >u 3 then
				goto .er_done
			end
			if s_str == 0 then
				goto .er_done
			end
			t0 <<= 1
			if t0 >=u s_len then
				goto .er_done
			end

			// factor = _spread_factors[spread]
			addr.near @a0, _spread_factors
			a1 = mem8[a0 + t1]
			// gain = len / (len + factor * K)
			a0 = mem64[stack + frame.k_val]
			a1 *= a0
			a1 += s_len
			a0 = a1
			invoke fb.from_i64
			mem64[stack + frame.p1] = res
			a0 = s_len
			invoke fb.from_i64
			a0 := res
			a1 = mem64[stack + frame.p1]
			invoke fb.div
			// theta = 0.5 * gain * gain
			a0 := res
			a1 = res
			invoke fb.mul
			a0 := res
			movi @a1, _F64_HALF
			invoke fb.mul
			// ang = (pi / 2) * theta
			a0 := res
			movi @a1, _F64_HALF_PI
			invoke fb.mul
			mem64[stack + frame.p1] = res
			a0 := res
			invoke fb.cos
			mem64[stack + frame.c_val] = res
			a0 = mem64[stack + frame.p1]
			invoke fb.sin
			mem64[stack + frame.s_val] = res

			// stride2 = 0; if len >= 8 * stride: find stride2
			t0 = 0
			mem64[stack + frame.str2] = t0
			t1 = s_str
			t1 <<= 3
			if s_len >=u t1 then
				s_i = 1
				.er_s2_loop:
				// (s_i * s_i + s_i) * stride + (stride >> 2) < len
				t0 = s_i
				t0 *= s_i
				t0 += s_i
				t0 *= s_str
				t1 = s_str
				t1 >>= 2
				t0 += t1
				if t0 <u s_len then
					s_i += 1
					goto .er_s2_loop
				end
				mem64[stack + frame.str2] = s_i
			end

			// sub_len = len / stride
			a0 = s_len
			a1 = s_str
			invoke _udiv64
			mem64[stack + frame.sub_len] = res
			if res <=u 1 then
				goto .er_done
			end

			s_i = 0
			.er_blk_loop:
			if s_i >=u s_str then
				goto .er_done
			end
			t0 = mem64[stack + frame.sub_len]
			t0 *= s_i
			t0 <<= 3
			t0 += s_x
			mem64[stack + frame.cur_x] = t0

			// Pass 1 (if stride2 > 0): exp_rotation1(cur_x, sub_len, stride2, s_val, c_val)
			t0 = mem64[stack + frame.str2]
			if t0 >u 0 then
				mem64[stack + frame.pass_str] = t0
				t1 = mem64[stack + frame.s_val]
				mem64[stack + frame.pass_c] = t1
				t1 = mem64[stack + frame.c_val]
				mem64[stack + frame.pass_s] = t1
				// Forward loop: j = 0 .. sub_len - pass_str - 1
				s_j = 0
				.er_p1_fwd:
				t0 = mem64[stack + frame.sub_len]
				t1 = mem64[stack + frame.pass_str]
				if t0 <=u t1 then
					goto .er_p1_bwd_start
				end
				t0 -= t1
				if s_j >=u t0 then
					goto .er_p1_bwd_start
				end
				t0 = mem64[stack + frame.cur_x]
				a0 = mem64[t0 + s_j * 8]
				mem64[stack + frame.x1] = a0
				t1 = s_j
				a1 = mem64[stack + frame.pass_str]
				t1 += a1
				a0 = mem64[t0 + t1 * 8]
				mem64[stack + frame.x2] = a0
				// new_x2 = c*x2 + s*x1
				a1 = mem64[stack + frame.pass_c]
				invoke fb.mul
				mem64[stack + frame.p1] = res
				a0 = mem64[stack + frame.x1]
				a1 = mem64[stack + frame.pass_s]
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.p1]
				invoke fb.add
				t0 = mem64[stack + frame.cur_x]
				t1 = s_j
				a1 = mem64[stack + frame.pass_str]
				t1 += a1
				mem64[t0 + t1 * 8] = res
				// new_x1 = c*x1 - s*x2
				a0 = mem64[stack + frame.x1]
				a1 = mem64[stack + frame.pass_c]
				invoke fb.mul
				mem64[stack + frame.p1] = res
				a0 = mem64[stack + frame.x2]
				a1 = mem64[stack + frame.pass_s]
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.p1]
				invoke fb.sub
				t0 = mem64[stack + frame.cur_x]
				mem64[t0 + s_j * 8] = res
				s_j += 1
				goto .er_p1_fwd

				.er_p1_bwd_start:
				t0 = mem64[stack + frame.sub_len]
				t1 = mem64[stack + frame.pass_str]
				t1 <<= 1
				if t0 <=u t1 then
					goto .er_p2_start
				end
				s_j = t0
				s_j -= t1
				.er_p1_bwd:
				if s_j == 0 then
					goto .er_p2_start
				end
				s_j -= 1
				t0 = mem64[stack + frame.cur_x]
				a0 = mem64[t0 + s_j * 8]
				mem64[stack + frame.x1] = a0
				t1 = s_j
				a1 = mem64[stack + frame.pass_str]
				t1 += a1
				a0 = mem64[t0 + t1 * 8]
				mem64[stack + frame.x2] = a0
				a1 = mem64[stack + frame.pass_c]
				invoke fb.mul
				mem64[stack + frame.p1] = res
				a0 = mem64[stack + frame.x1]
				a1 = mem64[stack + frame.pass_s]
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.p1]
				invoke fb.add
				t0 = mem64[stack + frame.cur_x]
				t1 = s_j
				a1 = mem64[stack + frame.pass_str]
				t1 += a1
				mem64[t0 + t1 * 8] = res
				a0 = mem64[stack + frame.x1]
				a1 = mem64[stack + frame.pass_c]
				invoke fb.mul
				mem64[stack + frame.p1] = res
				a0 = mem64[stack + frame.x2]
				a1 = mem64[stack + frame.pass_s]
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.p1]
				invoke fb.sub
				t0 = mem64[stack + frame.cur_x]
				mem64[t0 + s_j * 8] = res
				goto .er_p1_bwd
			end

			.er_p2_start:
			// Pass 2: exp_rotation1(cur_x, sub_len, 1, c_val, s_val)
			t0 = 1
			mem64[stack + frame.pass_str] = t0
			t1 = mem64[stack + frame.c_val]
			mem64[stack + frame.pass_c] = t1
			t1 = mem64[stack + frame.s_val]
			mem64[stack + frame.pass_s] = t1

			s_j = 0
			.er_p2_fwd:
			t0 = mem64[stack + frame.sub_len]
			t0 -= 1
			if s_j >=u t0 then
				goto .er_p2_bwd_start
			end
			t0 = mem64[stack + frame.cur_x]
			a0 = mem64[t0 + s_j * 8]
			mem64[stack + frame.x1] = a0
			t1 = s_j
			t1 += 1
			a0 = mem64[t0 + t1 * 8]
			mem64[stack + frame.x2] = a0
			a1 = mem64[stack + frame.pass_c]
			invoke fb.mul
			mem64[stack + frame.p1] = res
			a0 = mem64[stack + frame.x1]
			a1 = mem64[stack + frame.pass_s]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.p1]
			invoke fb.add
			t0 = mem64[stack + frame.cur_x]
			t1 = s_j
			t1 += 1
			mem64[t0 + t1 * 8] = res
			a0 = mem64[stack + frame.x1]
			a1 = mem64[stack + frame.pass_c]
			invoke fb.mul
			mem64[stack + frame.p1] = res
			a0 = mem64[stack + frame.x2]
			a1 = mem64[stack + frame.pass_s]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.p1]
			invoke fb.sub
			t0 = mem64[stack + frame.cur_x]
			mem64[t0 + s_j * 8] = res
			s_j += 1
			goto .er_p2_fwd

			.er_p2_bwd_start:
			t0 = mem64[stack + frame.sub_len]
			if t0 <=u 2 then
				goto .er_next_blk
			end
			s_j = t0
			s_j -= 2
			.er_p2_bwd:
			if s_j == 0 then
				goto .er_next_blk
			end
			s_j -= 1
			t0 = mem64[stack + frame.cur_x]
			a0 = mem64[t0 + s_j * 8]
			mem64[stack + frame.x1] = a0
			t1 = s_j
			t1 += 1
			a0 = mem64[t0 + t1 * 8]
			mem64[stack + frame.x2] = a0
			a1 = mem64[stack + frame.pass_c]
			invoke fb.mul
			mem64[stack + frame.p1] = res
			a0 = mem64[stack + frame.x1]
			a1 = mem64[stack + frame.pass_s]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.p1]
			invoke fb.add
			t0 = mem64[stack + frame.cur_x]
			t1 = s_j
			t1 += 1
			mem64[t0 + t1 * 8] = res
			a0 = mem64[stack + frame.x1]
			a1 = mem64[stack + frame.pass_c]
			invoke fb.mul
			mem64[stack + frame.p1] = res
			a0 = mem64[stack + frame.x2]
			a1 = mem64[stack + frame.pass_s]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.p1]
			invoke fb.sub
			t0 = mem64[stack + frame.cur_x]
			mem64[t0 + s_j * 8] = res
			goto .er_p2_bwd

			.er_next_blk:
			s_i += 1
			goto .er_blk_loop

			.er_done:
		end
		ret
	end

// _haar1(x_ptr: *f64, n0: u64, stride: u64)
// RFC 6716 §4.3.4.5 1-stage Haar butterfly with 1/sqrt(2) scaling.
_haar1:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_x @ abi.s0, s_n0 @ abi.s1, s_str @ abi.s2, s_i @ abi.s3, s_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx0: u64, idx1: u64, v0: u64, v1: u64), align 16
			s_x = a0
			s_n0 = a1
			s_n0 >>= 1
			s_str = a2
			if s_n0 == 0 then
				goto .h1_done
			end

			s_i = 0
			.h1_i_loop:
			if s_i >=u s_str then
				goto .h1_done
			end
			s_j = 0
			.h1_j_loop:
			if s_j >=u s_n0 then
				s_i += 1
				goto .h1_i_loop
			end
			// idx0 = stride * (2 * j) + i, idx1 = idx0 + stride
			t0 = s_j
			t0 <<= 1
			t0 *= s_str
			t0 += s_i
			mem64[stack + frame.idx0] = t0
			t1 = t0
			t1 += s_str
			mem64[stack + frame.idx1] = t1

			a0 = mem64[s_x + t0 * 8]
			movi @a1, _F64_INV_SQRT2
			invoke fb.mul
			mem64[stack + frame.v0] = res

			t1 = mem64[stack + frame.idx1]
			a0 = mem64[s_x + t1 * 8]
			movi @a1, _F64_INV_SQRT2
			invoke fb.mul
			mem64[stack + frame.v1] = res

			a0 = mem64[stack + frame.v0]
			a1 = mem64[stack + frame.v1]
			invoke fb.add
			t0 = mem64[stack + frame.idx0]
			mem64[s_x + t0 * 8] = res

			a0 = mem64[stack + frame.v0]
			a1 = mem64[stack + frame.v1]
			invoke fb.sub
			t1 = mem64[stack + frame.idx1]
			mem64[s_x + t1 * 8] = res

			s_j += 1
			goto .h1_j_loop
			.h1_done:
		end
		ret
	end

// _hadamard_deinterleave(scr: *u8, x_ptr: *f64, n0: u64, packed_sh: u64)
// packed_sh = (stride << 32) | hadamard. Uses _OFF_FFT_Z_RE as temp buffer.
_hadamard_deinterleave:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let s_tmp @ abi.s0, s_x @ abi.s1, s_n0 @ abi.s2, s_i @ abi.s3, s_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(str_v: u64, had_v: u64, ord_p: u64, tot_n: u64), align 16
			movi @s_tmp, _OFF_FFT_Z_RE
			s_tmp += a0
			s_x = a1
			s_n0 = a2
			t0 = a3
			t0 >>= 32
			mem64[stack + frame.str_v] = t0
			t1:32 = a3:32
			mem64[stack + frame.had_v] = t1
			if t0 <=u 1 then
				goto .hd_done
			end
			t1 = t0
			t1 *= s_n0
			mem64[stack + frame.tot_n] = t1

			addr.near @a0, _ordery_table
			a1 = t0
			a1 -= 2
			a0 += a1
			mem64[stack + frame.ord_p] = a0

			s_i = 0
			.hd_i_loop:
			t0 = mem64[stack + frame.str_v]
			if s_i >=u t0 then
				goto .hd_copy
			end
			// a0 = src_row = ordery[i] (or i); bit 1 of had_v selects deinterleave (1) vs interleave (0)
			a0 = mem64[stack + frame.had_v]
			a1 = a0
			a0 &= 1
			if a0 ~= 0 then
				a2 = mem64[stack + frame.ord_p]
				a0 = mem8[a2 + s_i]
			else
				a0 = s_i
			end
			a0 *= s_n0
			a1 &= 2
			s_j = 0
			if a1 == 0 then
				// interleave_hadamard: tmp[j * stride + i] = X[src_row * N0 + j]
				while s_j <u s_n0 do
					t1 = a0
					t1 += s_j
					a2 = mem64[s_x + t1 * 8]
					t1 = s_j
					t1 *= t0
					t1 += s_i
					mem64[s_tmp + t1 * 8] = a2
					s_j += 1
				end
			else
				// deinterleave_hadamard: tmp[src_row * N0 + j] = X[j * stride + i]
				while s_j <u s_n0 do
					t1 = s_j
					t1 *= t0
					t1 += s_i
					a2 = mem64[s_x + t1 * 8]
					t1 = a0
					t1 += s_j
					mem64[s_tmp + t1 * 8] = a2
					s_j += 1
				end
			end
			s_i += 1
			goto .hd_i_loop

			.hd_copy:
			t0 = mem64[stack + frame.tot_n]
			s_i = 0
			while s_i <u t0 do
				a0 = mem64[s_tmp + s_i * 8]
				mem64[s_x + s_i * 8] = a0
				s_i += 1
			end
			.hd_done:
		end
		ret
	end

// _stereo_merge(x_ptr: *f64, y_ptr: *f64, n_bins: u64)
// RFC 6716 §4.3.4.3: L = (X + Y) / ||X + Y||, R = (X - Y) / ||X - Y||
_stereo_merge:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0
		let s_x @ abi.s0, s_y @ abi.s1, s_n @ abi.s2, s_i @ abi.s3, s_el @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(er: u64, lg: u64, rg: u64, xv: u64, yv: u64), align 16
			s_x = a0
			s_y = a1
			s_n = a2
			s_el = 0
			t0 = 0
			mem64[stack + frame.er] = t0

			// Pass 1: compute L = X - Y, R = X + Y in-place and accumulate El, Er (RFC 6716 §4.3.4.3)
			s_i = 0
			while s_i <u s_n do
				a0 = mem64[s_x + s_i * 8]
				a1 = mem64[s_y + s_i * 8]
				mem64[stack + frame.xv] = a0
				mem64[stack + frame.yv] = a1
				invoke fb.sub
				mem64[s_x + s_i * 8] = res
				a0 := res
				a1 = res
				invoke fb.mul
				a1 := res
				a0 = s_el
				invoke fb.add
				s_el = res

				a0 = mem64[stack + frame.xv]
				a1 = mem64[stack + frame.yv]
				invoke fb.add
				mem64[s_y + s_i * 8] = res
				a0 := res
				a1 = res
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.er]
				invoke fb.add
				mem64[stack + frame.er] = res
				s_i += 1
			end

			// lg = El > eps ? 1/sqrt(El) : 0
			a0 = s_el
			movi @a1, _F64_EPS
			invoke fb.cmp_gt
			if res ~= 0 then
				a0 = s_el
				invoke fb.sqrt
				a1 := res
				movi @a0, _F64_ONE
				invoke fb.div
				mem64[stack + frame.lg] = res
			else
				t0 = 0
				mem64[stack + frame.lg] = t0
			end

			// rg = Er > eps ? 1/sqrt(Er) : 0
			a0 = mem64[stack + frame.er]
			movi @a1, _F64_EPS
			invoke fb.cmp_gt
			if res ~= 0 then
				a0 = mem64[stack + frame.er]
				invoke fb.sqrt
				a1 := res
				movi @a0, _F64_ONE
				invoke fb.div
				mem64[stack + frame.rg] = res
			else
				t0 = 0
				mem64[stack + frame.rg] = t0
			end

			// Pass 2: normalize X *= lg, Y *= rg
			s_i = 0
			while s_i <u s_n do
				a0 = mem64[s_x + s_i * 8]
				a1 = mem64[stack + frame.lg]
				invoke fb.mul
				mem64[s_x + s_i * 8] = res

				a0 = mem64[s_y + s_i * 8]
				a1 = mem64[stack + frame.rg]
				invoke fb.mul
				mem64[s_y + s_i * 8] = res
				s_i += 1
			end
		end
		ret
	end

// _compute_theta(td: *_ThetaDesc)
// RFC 6716 §4.3.4.1 exact compute_qn + itheta decoding + bitexact_cos/log2tan + delta.
_compute_theta:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_td @ abi.s0, s_ec @ abi.s1, s_qn @ abi.s2, s_it @ abi.s3, s_tell @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n_v: u64, b_v: u64, st_v: u64, ft_v: u64, fm_v: u64, fl_v: u64, fs_v: u64, x0_v: u64), align 16
			s_td = a0
			s_ec = mem64[s_td + _ThetaDesc.ec]
			t0 = mem32[s_td + _ThetaDesc.n_bins]
			mem64[stack + frame.n_v] = t0
			t0 = mem32[s_td + _ThetaDesc.b_q3]
			t0 = sext32(t0)
			mem64[stack + frame.b_v] = t0
			t0 = mem32[s_td + _ThetaDesc.stereo]
			mem64[stack + frame.st_v] = t0

			t0 = 0
			mem32[s_td + _ThetaDesc.inv] = t0:32
			mem32[s_td + _ThetaDesc.delta] = t0:32

			// pulse_cap = logN[band_i] + (lm << 3)
			t0 = mem32[s_td + _ThetaDesc.band_i]
			addr.near @a0, _log_n
			a0 = mem8[a0 + t0]
			t1 = mem32[s_td + _ThetaDesc.lm]
			t1 = sext32(t1)
			t1 <<= 3
			a0 += t1
			// a0 = pulse_cap
			// offset = (pulse_cap >> 1) - ((stereo && N == 2) ? 16 : 4)
			a1 = a0
			if_arch aarch64
				asr @a1, @a1, #1
			elseif_arch x86_64
				sar @a1, 1
			end
			t0 = mem64[stack + frame.st_v]
			t1 = mem64[stack + frame.n_v]
			if t0 ~= 0 then
				if t1 == 2 then
					a1 -= 16
				else
					a1 -= 4
				end
			else
				a1 -= 4
			end
			// n2 = 2*N - 1 - (stereo && N == 2 ? 1 : 0)
			a2 = t1
			a2 <<= 1
			a2 -= 1
			if t0 ~= 0 then
				if t1 == 2 then
					a2 -= 1
				end
			end
			// qb = celt_sudiv(b + n2 * offset, n2)
			a1 *= a2
			t1 = mem64[stack + frame.b_v]
			a1 += t1
			if a1 <=s 0 then
				a3 = 0
				mem64[stack + frame.ft_v] = a0
			else
				mem64[stack + frame.ft_v] = a0
				a0 = a1
				a1 = a2
				invoke _udiv64
				a3 = res
			end
			// qb = min(qb, b - pulse_cap - 32), min(qb, 64)
			t1 = mem64[stack + frame.b_v]
			t0 = mem64[stack + frame.ft_v]
			t1 -= t0
			t1 -= 32
			if a3 >s t1 then
				a3 = t1
			end
			if a3 >s 64 then
				a3 = 64
			end
			if a3 <s 4 then
				s_qn = 1
			else
				// qn = ((exp2_table8[qb & 7] >> (14 - (qb >> 3))) + 1) >> 1 << 1
				t0 = a3
				t0 &= 7
				addr.near @a0, _exp2_table8
				a0 = mem16[a0 + t0 * 2]
				t1 = a3
				t1 >>= 3
				a1 = 14
				a1 -= t1
				invoke _shr64
				res += 1
				res >>= 1
				res <<= 1
				s_qn = res
			end

			// If stereo && band_i >= intens: force qn = 1
			t0 = mem64[stack + frame.st_v]
			if t0 ~= 0 then
				t0 = mem32[s_td + _ThetaDesc.band_i]
				t1 = mem32[s_td + _ThetaDesc.intens]
				if t0 >=u t1 then
					s_qn = 1
				end
			end

			a0 = s_ec
			invoke ec.tell_frac
			s_tell = res

			s_it = 0
			if s_qn ~= 1 then
				t0 = mem64[stack + frame.st_v]
				t1 = mem64[stack + frame.n_v]
				if t0 ~= 0 then
					if t1 >u 2 then
						// Asymmetric stereo PDF: p0 = 3, x0 = qn >> 1, ft = 3*(x0+1) + x0
						t0 = s_qn
						t0 >>= 1
						mem64[stack + frame.x0_v] = t0
						t1 = t0
						t1 += 1
						a1 = t1
						a1 += t1
						a1 += t1
						// a1 = 3 * (x0 + 1)
						mem64[stack + frame.fl_v] = a1
						a1 += t0
						mem64[stack + frame.ft_v] = a1
						a0 = s_ec
						invoke ec.dec_decode
						mem64[stack + frame.fm_v] = res
						t0 = mem64[stack + frame.fl_v]
						if res <u t0 then
							a0 := res
							a1 = 3
							invoke _udiv64
							s_it = res
							a1 = res
							a1 += res
							a1 += res
							a2 = a1
							a2 += 3
							a0 = s_ec
							a3 = mem64[stack + frame.ft_v]
							invoke ec.dec_update
						else
							a1 = res
							a1 -= t0
							s_it = mem64[stack + frame.x0_v]
							s_it += 1
							s_it += a1
							a1 = res
							a2 = res
							a2 += 1
							a0 = s_ec
							a3 = mem64[stack + frame.ft_v]
							invoke ec.dec_update
						end
						goto .ct_scale_itheta
					end
				end

				// Check uniform (B0 > 1 || stereo) vs triangular PDF (RFC 6716 §4.3.4.1)
				t0 = mem32[s_td + _ThetaDesc.b0_blocks]
				t1 = mem64[stack + frame.st_v]
				if t0 >u 1 then
					a0 = s_ec
					a1 = s_qn
					a1 += 1
					invoke ec.dec_uint
					s_it = res
					goto .ct_scale_itheta
				end
				if t1 ~= 0 then
					a0 = s_ec
					a1 = s_qn
					a1 += 1
					invoke ec.dec_uint
					s_it = res
					goto .ct_scale_itheta
				end

				// Triangular PDF: half = qn >> 1, ft = (half + 1)^2
				t0 = s_qn
				t0 >>= 1
				mem64[stack + frame.x0_v] = t0
				t1 = t0
				t1 += 1
				a1 = t1
				a1 *= t1
				mem64[stack + frame.ft_v] = a1
				a0 = s_ec
				invoke ec.dec_decode
				mem64[stack + frame.fm_v] = res
				// mid_cut = half * (half + 1) >> 1
				t0 = mem64[stack + frame.x0_v]
				t1 = t0
				t1 += 1
				t0 *= t1
				t0 >>= 1
				if res <u t0 then
					a0 := res
					a0 <<= 3
					a0 += 1
					invoke _isqrt32
					res -= 1
					res >>= 1
					s_it = res
					a1 = res
					a2 = res
					a2 += 1
					a1 *= a2
					a1 >>= 1
					// fl = a1, fh = a1 + (s_it + 1)
					a2 = a1
					a2 += s_it
					a2 += 1
					a0 = s_ec
					a3 = mem64[stack + frame.ft_v]
					invoke ec.dec_update
				else
					t0 = res
					a0 = mem64[stack + frame.ft_v]
					a0 -= 1
					a0 -= t0
					a0 <<= 3
					a0 += 1
					invoke _isqrt32
					a1 = s_qn
					a1 += 1
					a1 <<= 1
					a1 -= res
					a1 >>= 1
					s_it = a1
					// fs = qn + 1 - s_it, fl = ft - (fs * (fs + 1) >> 1)
					t0 = s_qn
					t0 += 1
					t0 -= s_it
					t1 = t0
					t1 += 1
					t1 *= t0
					t1 >>= 1
					a1 = mem64[stack + frame.ft_v]
					a1 -= t1
					a2 = a1
					a2 += t0
					a0 = s_ec
					a3 = mem64[stack + frame.ft_v]
					invoke ec.dec_update
				end

				.ct_scale_itheta:
				// itheta = (s_it * 16384) / s_qn
				a0 = s_it
				a0 <<= 14
				a1 = s_qn
				invoke _udiv64
				s_it = res
			else
				// qn == 1
				t0 = mem64[stack + frame.st_v]
				if t0 ~= 0 then
					t0 = mem64[stack + frame.b_v]
					t1 = mem64[s_td + _ThetaDesc.rem_bits]
					if t0 >s 16 then
						if t1 >s 16 then
							a0 = s_ec
							a1 = 2
							invoke ec.dec_bit_logp
							mem32[s_td + _ThetaDesc.inv] = res:32
						end
					end
				end
				s_it = 0
			end

			// qalloc = ec.tell_frac(ec) - s_tell
			a0 = s_ec
			invoke ec.tell_frac
			res -= s_tell
			mem32[s_td + _ThetaDesc.qalloc] = res:32
			t0 = mem64[s_td + _ThetaDesc.rem_bits]
			t0 -= res
			mem64[s_td + _ThetaDesc.rem_bits] = t0

			mem32[s_td + _ThetaDesc.itheta] = s_it:32

			// imid = bitexact_cos(itheta), iside = bitexact_cos(16384 - itheta)
			a0 = s_it
			invoke _bitexact_cos
			mem32[s_td + _ThetaDesc.imid] = res:32
			mem64[stack + frame.fl_v] = res

			movi @a0, 16384
			a0 -= s_it
			invoke _bitexact_cos
			mem32[s_td + _ThetaDesc.iside] = res:32
			mem64[stack + frame.fs_v] = res

			// delta = ((N - 1) * bitexact_log2tan(iside, imid)) >>s 8  (for 0 < itheta < 16384)
			if s_it == 0 then
				movi @t0, -16384
				mem32[s_td + _ThetaDesc.delta] = t0:32
			else
				movi @t1, 16384
				if s_it == t1 then
					movi @t0, 16384
					mem32[s_td + _ThetaDesc.delta] = t0:32
				else
					a0 = mem64[stack + frame.fs_v]
					a1 = mem64[stack + frame.fl_v]
					invoke _bitexact_log2tan
					t0 = mem64[stack + frame.n_v]
					t0 -= 1
					res *= t0
					res += 128
					if_arch aarch64
						asr @res, @res, #8
					elseif_arch x86_64
						sar @res, 8
					end
					mem32[s_td + _ThetaDesc.delta] = res:32
				end
			end
		end
		ret
	end

// _decode_pvq_leaf(dec: *CeltDecoder, ec_ptr: *EcDec, ctx: *u8, call_desc: *_BandCall)
// RFC 6716 §4.3.4.2 exact PVQ leaf: dynamic CWRS U_N (no K=64 cap), exact Q3 bits2pulses,
// remaining_bits clamp, cwrsi unpack, gain-scaled L2 normalization, collapse mask, and exp_rotation.
_decode_pvq_leaf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_u @ abi.s1, s_y @ abi.s2, s_i @ abi.s3, s_k @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ec_p: u64, ctx_p: u64, call_p: u64, dst_p: u64, n_bins: u64, b_q3: u64, b_blk: u64, gain_v: u64, k_bnd: u64, best_q: u64, max_q: u64, lo_q: u64, lo_b: u64, hi_b: u64, best_k: u64, v_tot: u64, idx_v: u64, sum_sq: u64, inv_n: u64, m_val: u64, cm_v: u64, q_bits: u64[41]), align 16
			s_dec = a0
			mem64[stack + frame.ec_p] = a1
			mem64[stack + frame.ctx_p] = a2
			mem64[stack + frame.call_p] = a3

			t0 = mem64[a3 + _BandCall.dst_p]
			mem64[stack + frame.dst_p] = t0
			t0 = mem32[a3 + _BandCall.n_bins]
			mem64[stack + frame.n_bins] = t0
			t1 = mem32[a3 + _BandCall.b_q3]
			t1 = sext32(t1)
			mem64[stack + frame.b_q3] = t1
			t0 = mem32[a3 + _BandCall.b_blocks]
			mem64[stack + frame.b_blk] = t0
			t0 = mem64[a3 + _BandCall.gain]
			mem64[stack + frame.gain_v] = t0
			t0 = 0
			mem32[a3 + _BandCall.cm] = t0:32

			t0 = mem64[stack + frame.n_bins]
			if t0 == 0 then
				goto .pvq_leaf_done
			end

			// Special case N == 1: 1 sign bit if b_q3 >= 8 && rem_bits >= 8
			if t0 == 1 then
				t1 = mem64[stack + frame.b_q3]
				a0 = mem64[stack + frame.ctx_p]
				a1 = mem64[a0 + _CTX_REM_BITS_Q3]
				if t1 >=s 8 then
					if a1 >=s 8 then
						a1 -= 8
						mem64[a0 + _CTX_REM_BITS_Q3] = a1
						a0 = mem64[stack + frame.ec_p]
						a1 = 2
						invoke ec.dec_uint
						t0 = mem64[stack + frame.gain_v]
						if res ~= 0 then
							a0 = t0
							invoke fb.neg
							t0 = res
						end
						t1 = mem64[stack + frame.dst_p]
						mem64[t1] = t0
						a0 = mem64[stack + frame.call_p]
						t1 = 1
						mem32[a0 + _BandCall.cm] = t1:32
						goto .pvq_leaf_done
					end
				end
				// Collapsed N==1: zero
				t0 = 0
				t1 = mem64[stack + frame.dst_p]
				mem64[t1] = t0
				goto .pvq_leaf_done
			end

			// If b_q3 <= 0: collapsed band -> noise fill scaled by gain
			t1 = mem64[stack + frame.b_q3]
			if t1 <=s 0 then
				goto .pvq_leaf_collapse
			end

			// Set up scratch pointers: s_u = _OFF_CWRS_U_BIG, s_y = _OFF_TMP_Y
			t0 = mem64[s_dec + CeltDecoder.scratch]
			movi @t1, _OFF_CWRS_U_BIG
			s_u = t0
			s_u += t1
			movi @t1, _OFF_TMP_Y
			s_y = t0
			s_y += t1

			// Pick tight k_bound for N so CWRS row build is fast and supports K up to 128
			t0 = mem64[stack + frame.n_bins]
			if t0 <=u 5 then
				t1 = 128
			elseif t0 <=u 7 then
				t1 = 88
			elseif t0 <=u 8 then
				t1 = 40
			elseif t0 <=u 16 then
				t1 = 28
			elseif t0 <=u 32 then
				t1 = 14
			else
				t1 = 8
			end
			mem64[stack + frame.k_bnd] = t1

			a0 = s_u
			a1 = t0
			a2 = t1
			invoke _cwrs_build_row

			// Populate q_bits[1..max_q] = cache[q] = _cwrs_log2_frac_m1(U[K] + U[K+1])
			t0 = 0
			mem64[stack + frame.q_bits] = t0
			mem64[stack + frame.max_q] = t0
			s_i = 1
			.pvq_qb_loop:
			if s_i >u 40 then
				goto .pvq_qb_done
			end
			a0 = s_i
			invoke _get_pulses
			t0 = mem64[stack + frame.k_bnd]
			if res >u t0 then
				goto .pvq_qb_done
			end
			t0 = mem64[s_u + res * 8]
			a1 = res
			a1 += 1
			t1 = mem64[s_u + a1 * 8]
			t0 += t1
			a2 = 1
			a2 <<= 32
			if t0 >=u a2 then
				goto .pvq_qb_done
			end
			a0 = t0
			invoke _cwrs_log2_frac_m1
			addr_stack @t0, frame.q_bits
			mem64[t0 + s_i * 8] = res
			mem64[stack + frame.max_q] = s_i
			s_i += 1
			goto .pvq_qb_loop
			.pvq_qb_done:

			t0 = mem64[stack + frame.max_q]
			if t0 == 0 then
				goto .pvq_leaf_collapse
			end

			// Exact RFC 6716 bits2pulses(N, b_q3):
			// bits_m1 = b_q3 - 1; find lo, hi with cache[lo] < bits_m1 <= cache[hi]
			t1 = mem64[stack + frame.b_q3]
			t1 -= 1
			// s_k = lo = 0, s_i = hi = max_q
			s_k = 0
			s_i = t0
			addr_stack @a2, frame.q_bits
			a0 = 0
			while a0 <u 6 do
				a1 = s_k
				a1 += s_i
				a1 += 1
				a1 >>= 1
				a3 = mem64[a2 + a1 * 8]
				if a3 >=s t1 then
					s_i = a1
				else
					s_k = a1
				end
				a0 += 1
			end
			// Tie-break: if bits_m1 - (lo == 0 ? -1 : cache[lo]) <= cache[hi] - bits_m1: best_q = lo else hi
			if s_k == 0 then
				a0 = -1
			else
				a0 = mem64[a2 + s_k * 8]
			end
			a1 = t1
			a1 -= a0
			a3 = mem64[a2 + s_i * 8]
			a3 -= t1
			if a1 >s a3 then
				s_k = s_i
			end
			// s_k = q in 0..max_q

			// Exact remaining_bits clamp: while remaining_bits < 0 && q > 0: q--
			a0 = mem64[stack + frame.ctx_p]
			t0 = mem64[a0 + _CTX_REM_BITS_Q3]
			.pvq_rem_loop:
			if s_k == 0 then
				t1 = 0
				goto .pvq_rem_done
			end
			addr_stack @a2, frame.q_bits
			t1 = mem64[a2 + s_k * 8]
			t1 += 1
			// t1 = curr_bits = pulses2bits(N, s_k)
			a1 = t0
			a1 -= t1
			if a1 <s 0 then
				s_k -= 1
				goto .pvq_rem_loop
			end
			t0 = a1
			.pvq_rem_done:
			a0 = mem64[stack + frame.ctx_p]
			mem64[a0 + _CTX_REM_BITS_Q3] = t0

			if s_k == 0 then
				goto .pvq_leaf_collapse
			end

			// K = _get_pulses(s_k)
			a0 = s_k
			invoke _get_pulses
			mem64[stack + frame.best_k] = res
			t0 = mem64[s_u + res * 8]
			a1 = res
			a1 += 1
			t1 = mem64[s_u + a1 * 8]
			t0 += t1
			mem64[stack + frame.v_tot] = t0

			// Decode PVQ index idx = ec.dec_uint(ec, v_tot)
			a0 = mem64[stack + frame.ec_p]
			a1 = t0
			invoke ec.dec_uint
			mem64[stack + frame.idx_v] = res

			// Unpack exact RFC 6716 cwrsi(N, best_k, idx_v, s_y)
			// Using U(m, *) directly: 0..U(m,k)-1 => y>0, U(m,k)..U(m,k+1)-1 => y==0, U(m,k+1)..V(m,k)-1 => y<0
			s_k = mem64[stack + frame.best_k]
			s_i = 0
			.cwrsi_loop:
			t0 = mem64[stack + frame.n_bins]
			t0 -= 1
			if s_i >=u t0 then
				goto .cwrsi_last
			end

			if s_k == 0 then
				t0 = 0
				mem32[s_y + s_i * 4] = t0:32
				s_i += 1
				goto .cwrsi_loop
			end

			// p = U(m, s_k + 1) BEFORE stepping U down to row m - 1
			a3 = s_k
			a3 += 1
			t0 = mem64[s_u + a3 * 8]
			a0 = mem64[stack + frame.idx_v]
			// a1 = sign (0 => +, 1 => -)
			a1 = 0
			if a0 >=u t0 then
				a0 -= t0
				a1 = 1
			end
			// Find largest k_rem <= s_k with U(m, k_rem) <= a0
			t1 = s_k
			.cwrsi_find_k:
			a2 = mem64[s_u + t1 * 8]
			if a2 >u a0 then
				t1 -= 1
				goto .cwrsi_find_k
			end
			a0 -= a2
			mem64[stack + frame.idx_v] = a0
			// val = s_k - t1; if sign != 0: val = -val
			a2 = s_k
			a2 -= t1
			if a1 ~= 0 then
				a0 = 0
				a0 -= a2
				a2 = a0
			end
			mem32[s_y + s_i * 4] = a2:32
			s_k = t1

			// Step U down from row m to row m - 1 in-place for r = 1..s_k+1
			if s_k >u 0 then
				a0 = 0
				a1 = 0
				a2 = 1
				a3 = s_k
				a3 += 1
				while a2 <=u a3 do
					t0 = mem64[s_u + a2 * 8]
					t1 = t0
					t1 -= a0
					t1 -= a1
					mem64[s_u + a2 * 8] = t1
					a0 = t0
					a1 = t1
					a2 += 1
				end
			end

			s_i += 1
			goto .cwrsi_loop

			.cwrsi_last:
			t0 = mem64[stack + frame.n_bins]
			t0 -= 1
			if s_k == 0 then
				t1 = 0
				mem32[s_y + t0 * 4] = t1:32
			else
				a0 = mem64[stack + frame.idx_v]
				if a0 == 0 then
					mem32[s_y + t0 * 4] = s_k:32
				else
					t1 = 0
					t1 -= s_k
					mem32[s_y + t0 * 4] = t1:32
				end
			end

			// Convert y[0..N-1] to f64, compute sum_sq and collapse mask cm
			t0 = 0
			mem64[stack + frame.sum_sq] = t0
			mem64[stack + frame.cm_v] = t0
			s_i = 0
			.pvq_norm1:
			t0 = mem64[stack + frame.n_bins]
			if s_i >=u t0 then
				goto .pvq_norm1_done
			end
			a0 = mem32[s_y + s_i * 4]
			a0 = sext32(a0)
			if a0 ~= 0 then
				// Mark collapse bit for block (s_i * b_blk / n_bins)
				a1 = mem64[stack + frame.b_blk]
				if a1 <=u 1 then
					t1 = 1
				else
					// blk = s_i / (n_bins / b_blk)
					mem64[stack + frame.m_val] = a0
					a0 = mem64[stack + frame.n_bins]
					invoke _udiv64
					if res >u 0 then
						a1 := res
						a0 = s_i
						invoke _udiv64
						a1 := res
						a0 = 1
						invoke _shl64
						t1 = res
					else
						t1 = 1
					end
					a0 = mem64[stack + frame.m_val]
				end
				t0 = mem64[stack + frame.cm_v]
				t0 |= t1
				mem64[stack + frame.cm_v] = t0
			end
			invoke fb.from_i64
			t0 = mem64[stack + frame.dst_p]
			mem64[t0 + s_i * 8] = res
			a0 := res
			a1 = res
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.sum_sq]
			invoke fb.add
			mem64[stack + frame.sum_sq] = res
			s_i += 1
			goto .pvq_norm1

			.pvq_norm1_done:
			a0 = mem64[stack + frame.sum_sq]
			invoke fb.sqrt
			if res ~= 0 then
				a1 := res
				a0 = mem64[stack + frame.gain_v]
				invoke fb.div
				mem64[stack + frame.inv_n] = res
				s_i = 0
				.pvq_norm2:
				t0 = mem64[stack + frame.n_bins]
				if s_i >=u t0 then
					goto .pvq_after_norm
				end
				t0 = mem64[stack + frame.dst_p]
				a0 = mem64[t0 + s_i * 8]
				a1 = mem64[stack + frame.inv_n]
				invoke fb.mul
				t0 = mem64[stack + frame.dst_p]
				mem64[t0 + s_i * 8] = res
				s_i += 1
				goto .pvq_norm2
			end

			.pvq_after_norm:
			// Apply RFC 6716 §4.3.4.4 exp_rotation (spreading)
			a0 = mem64[stack + frame.dst_p]
			a1 = mem64[stack + frame.n_bins]
			a2 = mem64[stack + frame.b_blk]
			a3 = mem64[stack + frame.best_k]
			a3 <<= 32
			t0 = mem64[stack + frame.ctx_p]
			t0 = mem32[t0 + _CTX_SPREAD]
			a3 |= t0
			invoke _exp_rotation

			t0 = mem64[stack + frame.cm_v]
			a0 = mem64[stack + frame.call_p]
			mem32[a0 + _BandCall.cm] = t0:32
			goto .pvq_leaf_done

			.pvq_leaf_collapse:
			// Exact RFC 6716 §4.3.4.2 zero-pulse fill:
			// cm_mask = (1 << B) - 1; fill &= cm_mask;
			a0 = 1
			a1 = mem64[stack + frame.b_blk]
			invoke _shl64
			res -= 1
			t1 = res
			mem64[stack + frame.cm_v] = t1
			a0 = mem64[stack + frame.call_p]
			t0 = mem32[a0 + _BandCall.fill]
			t0 &= t1
			if t0 == 0 then
				// fill == 0: clear X[0..N-1], cm = 0
				mem32[a0 + _BandCall.cm] = t0:32
				t1 = mem64[stack + frame.dst_p]
				a1 = mem64[stack + frame.n_bins]
				s_i = 0
				while s_i <u a1 do
					mem64[t1 + s_i * 8] = t0
					s_i += 1
				end
				goto .pvq_leaf_done
			end

			t1 = mem64[a0 + _BandCall.lowband_p]
			if t1 == 0 then
				// Noise fill (lowband == NULL): cm = cm_mask
				t0 = mem64[stack + frame.cm_v]
				mem32[a0 + _BandCall.cm] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.dst_p]
				a2 = mem64[stack + frame.n_bins]
				invoke _noise_fill_unit
				s_i = 0
				.pvq_col_scale:
				t0 = mem64[stack + frame.n_bins]
				if s_i >=u t0 then
					goto .pvq_leaf_done
				end
				t0 = mem64[stack + frame.dst_p]
				a0 = mem64[t0 + s_i * 8]
				a1 = mem64[stack + frame.gain_v]
				invoke fb.mul
				t0 = mem64[stack + frame.dst_p]
				mem64[t0 + s_i * 8] = res
				s_i += 1
				goto .pvq_col_scale
			end

			// Folded spectrum (lowband != NULL): X[j] = lowband[j] ± (1/256), cm = fill, renormalize to gain
			mem32[a0 + _BandCall.cm] = t0:32
			t0 = 0
			mem64[stack + frame.sum_sq] = t0
			s_i = 0
			.pvq_fold_loop:
			t0 = mem64[stack + frame.n_bins]
			if s_i >=u t0 then
				goto .pvq_fold_norm
			end
			a0 = s_dec
			invoke _rng_next
			movi @a1, 0x3F70000000000000
			t0 = res
			t0 &= 0x8000
			if t0 == 0 then
				movi @a1, 0xBF70000000000000
			end
			t0 = mem64[stack + frame.call_p]
			t0 = mem64[t0 + _BandCall.lowband_p]
			a0 = mem64[t0 + s_i * 8]
			invoke fb.add
			t0 = mem64[stack + frame.dst_p]
			mem64[t0 + s_i * 8] = res
			a0 := res
			a1 = res
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.sum_sq]
			invoke fb.add
			mem64[stack + frame.sum_sq] = res
			s_i += 1
			goto .pvq_fold_loop

			.pvq_fold_norm:
			a0 = mem64[stack + frame.sum_sq]
			invoke fb.sqrt
			mem64[stack + frame.inv_n] = res
			if res ~= 0 then
				a0 := res
				invoke fb.is_finite
				if res ~= 0 then
					a1 = mem64[stack + frame.inv_n]
					a0 = mem64[stack + frame.gain_v]
					invoke fb.div
					mem64[stack + frame.inv_n] = res
					a0 := res
					invoke fb.is_finite
					if res ~= 0 then
						s_i = 0
						.pvq_fold_n2:
						t0 = mem64[stack + frame.n_bins]
						if s_i >=u t0 then
							goto .pvq_leaf_done
						end
						t0 = mem64[stack + frame.dst_p]
						a0 = mem64[t0 + s_i * 8]
						a1 = mem64[stack + frame.inv_n]
						invoke fb.mul
						t0 = mem64[stack + frame.dst_p]
						mem64[t0 + s_i * 8] = res
						s_i += 1
						goto .pvq_fold_n2
					end
				end
				// Non-finite sum_sq / inv_n: zero dst_p to prevent NaN/Inf propagation
				s_i = 0
				t1 = 0
				.pvq_fold_z:
				t0 = mem64[stack + frame.n_bins]
				if s_i >=u t0 then
					goto .pvq_leaf_done
				end
				t0 = mem64[stack + frame.dst_p]
				mem64[t0 + s_i * 8] = t1
				s_i += 1
				goto .pvq_fold_z
			end

			.pvq_leaf_done:
		end
		ret
	end

// _decode_pvq_band(dec: *CeltDecoder, ec_ptr: *EcDec, ctx: *u8, call_desc: *_BandCall)
// RFC 6716 §4.3.4.1 exact iterative quant_partition + TF resolution (haar1 / hadamard_deinterleave).
_decode_pvq_band:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_ec @ abi.s1, s_ctx @ abi.s2, s_sp @ abi.s3, s_fp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(call_p: u64, orig_dst: u64, orig_n: u64, orig_b0: u64, cur_b: u64, n_b: u64, band_i: u64, recomb: u64, tdiv: u64, long_b: u64, max_bm1: u64, ret_cm: u64, k_bnd: u64, u_ptr: u64, qi: u64, v_last: u64, lb_p: u64, lbo_p: u64, fill_v: u64, td: _ThetaDesc, lcall: _BandCall, pstack: _PartFrame[6]), align 16
			s_dec = a0
			s_ec = a1
			s_ctx = a2
			mem64[stack + frame.call_p] = a3

			t0 = mem64[a3 + _BandCall.dst_p]
			mem64[stack + frame.orig_dst] = t0
			t0 = mem32[a3 + _BandCall.n_bins]
			mem64[stack + frame.orig_n] = t0
			t0 = mem64[a3 + _BandCall.lowband_p]
			mem64[stack + frame.lb_p] = t0
			t0 = mem64[a3 + _BandCall.lowband_out_p]
			mem64[stack + frame.lbo_p] = t0
			t0 = mem32[a3 + _BandCall.fill]
			mem64[stack + frame.fill_v] = t0
			t0 = mem32[a3 + _BandCall.b_blocks]
			if t0 == 0 then
				t0 = 1
			end
			mem64[stack + frame.orig_b0] = t0
			mem64[stack + frame.cur_b] = t0
			if t0 == 1 then
				t1 = 1
			else
				t1 = 0
			end
			mem64[stack + frame.long_b] = t1
			t0 = mem32[a3 + _BandCall.band_i]
			mem64[stack + frame.band_i] = t0

			// N_B = orig_n / orig_b0
			a0 = mem64[stack + frame.orig_n]
			a1 = mem64[stack + frame.orig_b0]
			invoke _udiv64
			mem64[stack + frame.n_b] = res

			// TF resolution adjustment before quant_partition (and transform lowband in lowband_scratch)
			t0 = 0
			mem64[stack + frame.recomb] = t0
			mem64[stack + frame.tdiv] = t0
			a3 = mem64[stack + frame.call_p]
			t0 = mem32[a3 + _BandCall.tf_chg]
			t0 = sext32(t0)

			// Copy lowband to lowband_scratch (_OFF_TIME + 10240) if lowband != 0 and (tf_chg != 0 || orig_b0 > 1)
			t1 = mem64[stack + frame.lb_p]
			if t1 ~= 0 then
				a0 = mem64[stack + frame.orig_b0]
				a1 = 0
				if t0 ~= 0 then
					a1 = 1
				end
				if a0 >u 1 then
					a1 = 1
				end
				if a1 ~= 0 then
					a0 = mem64[s_dec + CeltDecoder.scratch]
					movi @a1, _OFF_TIME + 10240
					a0 += a1
					a2 = mem64[stack + frame.orig_n]
					s_sp = 0
					while s_sp <u a2 do
						a1 = mem64[t1 + s_sp * 8]
						mem64[a0 + s_sp * 8] = a1
						s_sp += 1
					end
					mem64[stack + frame.lb_p] = a0
				end
			end

			if t0 >s 0 then
				// recombine: haar1(lowband, N >> k, 1 << k), interleave fill, halve B, double N_B
				mem64[stack + frame.qi] = t0
				.pb_recomb_loop:
				t0 = mem64[stack + frame.qi]
				if t0 <=s 0 then
					goto .pb_tf_ready
				end
				t1 = mem64[stack + frame.cur_b]
				if t1 <=u 1 then
					goto .pb_tf_ready
				end
				// if lb_p != 0: haar1(lb_p, orig_n >> recomb, 1 << recomb)
				a0 = mem64[stack + frame.lb_p]
				if a0 ~= 0 then
					a0 = mem64[stack + frame.orig_n]
					a1 = mem64[stack + frame.recomb]
					invoke _shr64
					mem64[stack + frame.v_last] = res
					a0 = 1
					a1 = mem64[stack + frame.recomb]
					invoke _shl64
					a2 := res
					a1 = mem64[stack + frame.v_last]
					a0 = mem64[stack + frame.lb_p]
					invoke _haar1
				end
				// fill = bit_interleave_table[fill & 0xF] | (bit_interleave_table[fill >> 4] << 2)
				t0 = mem64[stack + frame.fill_v]
				t1 = t0
				t1 &= 15
				addr.near @a0, _bit_interleave_table
				a1 = mem8[a0 + t1]
				t0 >>= 4
				t0 &= 15
				a2 = mem8[a0 + t0]
				a2 <<= 2
				a1 |= a2
				mem64[stack + frame.fill_v] = a1

				t1 = mem64[stack + frame.cur_b]
				t1 >>= 1
				mem64[stack + frame.cur_b] = t1
				a0 = mem64[stack + frame.n_b]
				a0 <<= 1
				mem64[stack + frame.n_b] = a0
				a1 = mem64[stack + frame.recomb]
				a1 += 1
				mem64[stack + frame.recomb] = a1
				t0 = mem64[stack + frame.qi]
				t0 -= 1
				mem64[stack + frame.qi] = t0
				goto .pb_recomb_loop
			elseif t0 <s 0 then
				// time_divide: haar1(lowband, N_B, B), fill |= fill << B, double B, halve N_B
				t1 = 0
				t1 -= t0
				mem64[stack + frame.qi] = t1
				.pb_tdiv_loop:
				t0 = mem64[stack + frame.qi]
				if t0 <=s 0 then
					goto .pb_tf_ready
				end
				a0 = mem64[stack + frame.n_b]
				a1 = a0
				a1 &= 1
				if a1 ~= 0 then
					goto .pb_tf_ready
				end
				a0 = mem64[stack + frame.lb_p]
				if a0 ~= 0 then
					a1 = mem64[stack + frame.n_b]
					a2 = mem64[stack + frame.cur_b]
					invoke _haar1
				end
				a0 = mem64[stack + frame.fill_v]
				a1 = mem64[stack + frame.cur_b]
				invoke _shl64
				t1 = mem64[stack + frame.fill_v]
				t1 |= res
				mem64[stack + frame.fill_v] = t1

				t1 = mem64[stack + frame.cur_b]
				t1 <<= 1
				mem64[stack + frame.cur_b] = t1
				a0 = mem64[stack + frame.n_b]
				a0 >>= 1
				mem64[stack + frame.n_b] = a0
				a1 = mem64[stack + frame.tdiv]
				a1 += 1
				mem64[stack + frame.tdiv] = a1
				t0 = mem64[stack + frame.qi]
				t0 -= 1
				mem64[stack + frame.qi] = t0
				goto .pb_tdiv_loop
			end

			.pb_tf_ready:
			// If cur_b > 1 && lb_p != 0: deinterleave_hadamard(lb_p, n_b >> recomb, cur_b << recomb, long_b | 2)
			t0 = mem64[stack + frame.cur_b]
			if t0 >u 1 then
				t1 = mem64[stack + frame.lb_p]
				if t1 ~= 0 then
					a0 = mem64[stack + frame.n_b]
					a1 = mem64[stack + frame.recomb]
					invoke _shr64
					mem64[stack + frame.qi] = res
					a0 = mem64[stack + frame.cur_b]
					a1 = mem64[stack + frame.recomb]
					invoke _shl64
					a3 := res
					a3 <<= 32
					t1 = mem64[stack + frame.long_b]
					t1 |= 2
					a3 |= t1
					a2 = mem64[stack + frame.qi]
					a1 = mem64[stack + frame.lb_p]
					a0 = mem64[s_dec + CeltDecoder.scratch]
					invoke _hadamard_deinterleave
				end
			end

			// Push root frame onto pstack[0]
			s_sp = 0
			addr_stack @s_fp, frame.pstack
			a3 = mem64[stack + frame.call_p]
			t0 = mem64[a3 + _BandCall.dst_p]
			mem64[s_fp + _PartFrame.dst_p] = t0
			t0 = mem64[a3 + _BandCall.gain]
			mem64[s_fp + _PartFrame.gain] = t0
			t0 = mem64[stack + frame.lb_p]
			mem64[s_fp + _PartFrame.lowband_p] = t0
			t0 = mem64[stack + frame.fill_v]
			mem32[s_fp + _PartFrame.fill] = t0:32
			t0 = mem32[a3 + _BandCall.n_bins]
			mem32[s_fp + _PartFrame.n_bins] = t0:32
			t0 = mem32[a3 + _BandCall.b_q3]
			mem32[s_fp + _PartFrame.b_q3] = t0:32
			t0 = mem64[stack + frame.cur_b]
			mem32[s_fp + _PartFrame.b_blocks] = t0:32
			mem32[s_fp + _PartFrame.b0_blocks] = t0:32
			t0 = mem32[a3 + _BandCall.lm]
			mem32[s_fp + _PartFrame.lm] = t0:32
			t0 = 0
			mem32[s_fp + _PartFrame.state] = t0:32
			mem32[s_fp + _PartFrame.cm_left] = t0:32
			mem64[stack + frame.ret_cm] = t0

			// Iterative quant_partition loop
			.pb_loop:
			// Compute s_fp = &pstack[s_sp]
			t0 = s_sp
			t1 = _PartFrame.SIZE
			t0 *= t1
			addr_stack @s_fp, frame.pstack
			s_fp += t0

			t0 = mem32[s_fp + _PartFrame.state]
			if t0 == 1 then
				goto .pb_after_left
			end
			if t0 == 2 then
				goto .pb_after_right
			end

			// state == 0: check split condition: LM != -1 && N > 2 && (N & 1) == 0 && b > max_bits_m1(N) + 12
			t0 = mem32[s_fp + _PartFrame.lm]
			t0 = sext32(t0)
			if t0 <s 0 then
				goto .pb_leaf
			end
			t0 = mem32[s_fp + _PartFrame.n_bins]
			if t0 <=u 2 then
				goto .pb_leaf
			end
			t1 = t0
			t1 &= 1
			if t1 ~= 0 then
				goto .pb_leaf
			end
			t1 = mem32[s_fp + _PartFrame.b_q3]
			t1 = sext32(t1)
			if t1 <=s 180 then
				goto .pb_leaf
			end

			// Compute exact max_bits_m1(N) via CWRS
			a0 = mem64[s_dec + CeltDecoder.scratch]
			movi @a1, _OFF_CWRS_U_BIG
			a0 += a1
			mem64[stack + frame.u_ptr] = a0
			if t0 <=u 5 then
				a2 = 128
			elseif t0 <=u 7 then
				a2 = 88
			elseif t0 <=u 8 then
				a2 = 40
			elseif t0 <=u 16 then
				a2 = 28
			elseif t0 <=u 32 then
				a2 = 14
			else
				a2 = 8
			end
			mem64[stack + frame.k_bnd] = a2
			a1 = t0
			invoke _cwrs_build_row

			// Find v_last for largest valid q in 1..40
			t0 = 1
			mem64[stack + frame.v_last] = t0
			mem64[stack + frame.qi] = t0
			.pb_mb_loop:
			t0 = mem64[stack + frame.qi]
			if t0 >u 40 then
				goto .pb_mb_done
			end
			a0 = t0
			invoke _get_pulses
			t1 = mem64[stack + frame.k_bnd]
			if res >u t1 then
				goto .pb_mb_done
			end
			a1 = res
			a0 = mem64[stack + frame.u_ptr]
			t0 = mem64[a0 + a1 * 8]
			a1 += 1
			t1 = mem64[a0 + a1 * 8]
			t0 += t1
			a2 = 1
			a2 <<= 32
			if t0 >=u a2 then
				goto .pb_mb_done
			end
			mem64[stack + frame.v_last] = t0
			t0 = mem64[stack + frame.qi]
			t0 += 1
			mem64[stack + frame.qi] = t0
			goto .pb_mb_loop
			.pb_mb_done:
			a0 = mem64[stack + frame.v_last]
			invoke _cwrs_log2_frac_m1
			res += 12
			t1 = mem32[s_fp + _PartFrame.b_q3]
			t1 = sext32(t1)
			if t1 <=s res then
				goto .pb_leaf
			end
			if s_sp >=u 5 then
				goto .pb_leaf
			end

			// ---- Split this partition! ----
			// If B == 1: fill = (fill & 1) | (fill << 1)
			t0 = mem32[s_fp + _PartFrame.b_blocks]
			if t0 == 1 then
				t1 = mem32[s_fp + _PartFrame.fill]
				a0 = t1
				a0 &= 1
				t1 <<= 1
				t1 |= a0
				mem32[s_fp + _PartFrame.fill] = t1:32
			end
			addr_stack @a0, frame.td
			mem64[a0 + _ThetaDesc.ec] = s_ec
			t0 = mem32[s_fp + _PartFrame.n_bins]
			t0 >>= 1
			mem32[a0 + _ThetaDesc.n_bins] = t0:32
			t0 = mem32[s_fp + _PartFrame.b_q3]
			mem32[a0 + _ThetaDesc.b_q3] = t0:32
			t0 = mem32[s_fp + _PartFrame.b_blocks]
			mem32[a0 + _ThetaDesc.b_blocks] = t0:32
			t0 = mem32[s_fp + _PartFrame.b0_blocks]
			mem32[a0 + _ThetaDesc.b0_blocks] = t0:32
			t0 = mem32[s_fp + _PartFrame.lm]
			t0 = sext32(t0)
			t0 -= 1
			mem32[a0 + _ThetaDesc.lm] = t0:32
			t0 = mem64[stack + frame.band_i]
			mem32[a0 + _ThetaDesc.band_i] = t0:32
			t0 = 0
			mem32[a0 + _ThetaDesc.stereo] = t0:32
			mem32[a0 + _ThetaDesc.intens] = t0:32
			mem32[a0 + _ThetaDesc.fill] = t0:32
			t0 = mem64[s_ctx + _CTX_REM_BITS_Q3]
			mem64[a0 + _ThetaDesc.rem_bits] = t0
			invoke _compute_theta

			// Update remaining_bits and b_q3 -= qalloc
			addr_stack @a0, frame.td
			t0 = mem64[a0 + _ThetaDesc.rem_bits]
			mem64[s_ctx + _CTX_REM_BITS_Q3] = t0
			t1 = mem32[a0 + _ThetaDesc.qalloc]
			t1 = sext32(t1)
			a1 = mem32[s_fp + _PartFrame.b_q3]
			a1 = sext32(a1)
			a1 -= t1
			if a1 <s 0 then
				a1 = 0
			end
			mem32[s_fp + _PartFrame.b_q3] = a1:32

			t0 = mem32[a0 + _ThetaDesc.itheta]
			mem32[s_fp + _PartFrame.itheta] = t0:32
			t1 = mem32[a0 + _ThetaDesc.imid]
			mem32[s_fp + _PartFrame.imid] = t1:32
			t1 = mem32[a0 + _ThetaDesc.iside]
			mem32[s_fp + _PartFrame.iside] = t1:32

			// mbits = clamp((b - delta) >>s 1, 0, b), sbits = b - mbits
			// RFC 6716 §4.3.4.1: forward/pre-echo masking delta bias when B0 > 1 && 0 < itheta < 16384
			t1 = mem32[a0 + _ThetaDesc.delta]
			t1 = sext32(t1)
			a2 = mem32[s_fp + _PartFrame.b0_blocks]
			if a2 >u 1 then
				a3 = t0
				a3 &= 0x3FFF
				if a3 ~= 0 then
					a3 = mem32[s_fp + _PartFrame.lm]
					a3 = sext32(a3)
					a3 -= 1
					movi @a2, 8192
					if t0 >u a2 then
						mem64[stack + frame.qi] = t1
						mem64[stack + frame.v_last] = a1
						a0 = t1
						a1 = 4
						a1 -= a3
						invoke _shr64
						t1 = mem64[stack + frame.qi]
						t1 -= res
						a1 = mem64[stack + frame.v_last]
					else
						mem64[stack + frame.qi] = t1
						mem64[stack + frame.v_last] = a1
						a0 = mem32[s_fp + _PartFrame.n_bins]
						a0 >>= 1
						a0 <<= 3
						a1 = 5
						a1 -= a3
						invoke _shr64
						t1 = mem64[stack + frame.qi]
						t1 += res
						if t1 >s 0 then
							t1 = 0
						end
						a1 = mem64[stack + frame.v_last]
					end
					t0 = mem32[s_fp + _PartFrame.itheta]
				end
			end
			a2 = a1
			a2 -= t1
			if_arch aarch64
				asr @a2, @a2, #1
			elseif_arch x86_64
				sar @a2, 1
			end
			if a2 <s 0 then
				a2 = 0
			end
			if a2 >s a1 then
				a2 = a1
			end
			mem32[s_fp + _PartFrame.mbits] = a2:32
			a1 -= a2
			mem32[s_fp + _PartFrame.sbits] = a1:32

			// If itheta == 0: zero right half, decode only left half (state = 2 so we pop after)
			if t0 == 0 then
				a0 = mem32[s_fp + _PartFrame.n_bins]
				a0 >>= 1
				a1 = mem64[s_fp + _PartFrame.dst_p]
				a2 = a0
				a2 <<= 3
				a1 += a2
				a2 = 0
				t1 = 0
				while a2 <u a0 do
					mem64[a1 + a2 * 8] = t1
					a2 += 1
				end
				t1 = 2
				mem32[s_fp + _PartFrame.state] = t1:32
				t1 = 1
				mem32[s_fp + _PartFrame.swapped] = t1:32
				t1 = 0
				mem32[s_fp + _PartFrame.cm_left] = t1:32
				// Push child for left half with full b_q3 and gain
				s_sp += 1
				a3 = s_fp
				a3 += _PartFrame.SIZE
				t0 = mem64[s_fp + _PartFrame.dst_p]
				mem64[a3 + _PartFrame.dst_p] = t0
				t0 = mem64[s_fp + _PartFrame.gain]
				mem64[a3 + _PartFrame.gain] = t0
				t0 = mem64[s_fp + _PartFrame.lowband_p]
				mem64[a3 + _PartFrame.lowband_p] = t0
				t0 = mem32[s_fp + _PartFrame.fill]
				mem32[a3 + _PartFrame.fill] = t0:32
				t0 = mem32[s_fp + _PartFrame.n_bins]
				t0 >>= 1
				mem32[a3 + _PartFrame.n_bins] = t0:32
				t0 = mem32[s_fp + _PartFrame.b_q3]
				mem32[a3 + _PartFrame.b_q3] = t0:32
				t0 = mem32[s_fp + _PartFrame.b_blocks]
				if t0 >u 1 then
					t0 >>= 1
				end
				mem32[a3 + _PartFrame.b_blocks] = t0:32
				mem32[a3 + _PartFrame.b0_blocks] = t0:32
				t0 = mem32[s_fp + _PartFrame.lm]
				t0 = sext32(t0)
				t0 -= 1
				mem32[a3 + _PartFrame.lm] = t0:32
				t0 = 0
				mem32[a3 + _PartFrame.state] = t0:32
				goto .pb_loop
			end

			// If itheta == 16384: zero left half, decode only right half
			movi @t1, 16384
			if t0 == t1 then
				a0 = mem32[s_fp + _PartFrame.n_bins]
				a0 >>= 1
				a1 = mem64[s_fp + _PartFrame.dst_p]
				a2 = 0
				t1 = 0
				while a2 <u a0 do
					mem64[a1 + a2 * 8] = t1
					a2 += 1
				end
				t1 = 2
				mem32[s_fp + _PartFrame.state] = t1:32
				t1 = 0
				mem32[s_fp + _PartFrame.swapped] = t1:32
				mem32[s_fp + _PartFrame.cm_left] = t1:32
				s_sp += 1
				a3 = s_fp
				a3 += _PartFrame.SIZE
				t0 = a0
				t0 <<= 3
				t0 += a1
				mem64[a3 + _PartFrame.dst_p] = t0
				t0 = mem64[s_fp + _PartFrame.gain]
				mem64[a3 + _PartFrame.gain] = t0
				mem32[a3 + _PartFrame.n_bins] = a0:32
				t0 = mem64[s_fp + _PartFrame.lowband_p]
				if t0 ~= 0 then
					t1 = a0
					t1 <<= 3
					t0 += t1
				end
				mem64[a3 + _PartFrame.lowband_p] = t0
				t0 = mem32[s_fp + _PartFrame.b_blocks]
				if t0 >u 1 then
					t0 >>= 1
				end
				mem32[a3 + _PartFrame.b_blocks] = t0:32
				mem32[a3 + _PartFrame.b0_blocks] = t0:32
				a0 = mem32[s_fp + _PartFrame.fill]
				a1 = t0
				invoke _shr64
				a3 = s_fp
				a3 += _PartFrame.SIZE
				mem32[a3 + _PartFrame.fill] = res:32
				t0 = mem32[s_fp + _PartFrame.b_q3]
				mem32[a3 + _PartFrame.b_q3] = t0:32
				t0 = mem32[s_fp + _PartFrame.lm]
				t0 = sext32(t0)
				t0 -= 1
				mem32[a3 + _PartFrame.lm] = t0:32
				t0 = 0
				mem32[a3 + _PartFrame.state] = t0:32
				goto .pb_loop
			end

			// General split (0 < itheta < 16384): record rem_bits before first child
			// RFC 6716 §4.3.4.1: decode X first if mbits >= sbits, else decode Y first!
			t0 = mem64[s_ctx + _CTX_REM_BITS_Q3]
			mem64[s_fp + _PartFrame.tell_pre] = t0
			t0 = 1
			mem32[s_fp + _PartFrame.state] = t0:32

			t0 = mem32[s_fp + _PartFrame.mbits]
			t0 = sext32(t0)
			t1 = mem32[s_fp + _PartFrame.sbits]
			t1 = sext32(t1)
			if t0 >=s t1 then
				// Normal order: X first (mbits, imid), Y second (sbits, iside)
				a0 = 0
				mem32[s_fp + _PartFrame.swapped] = a0:32
				a0 = mem32[s_fp + _PartFrame.imid]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_32768
				invoke fb.mul
				a0 := res
				a1 = mem64[s_fp + _PartFrame.gain]
				invoke fb.mul

				s_sp += 1
				a3 = s_fp
				a3 += _PartFrame.SIZE
				mem64[a3 + _PartFrame.gain] = res
				t0 = mem64[s_fp + _PartFrame.dst_p]
				mem64[a3 + _PartFrame.dst_p] = t0
				t0 = mem32[s_fp + _PartFrame.n_bins]
				t0 >>= 1
				mem32[a3 + _PartFrame.n_bins] = t0:32
				t0 = mem32[s_fp + _PartFrame.mbits]
				mem32[a3 + _PartFrame.b_q3] = t0:32
				t0 = mem64[s_fp + _PartFrame.lowband_p]
				mem64[a3 + _PartFrame.lowband_p] = t0
				t0 = mem32[s_fp + _PartFrame.fill]
				mem32[a3 + _PartFrame.fill] = t0:32
			else
				// Swapped order: Y first (sbits, iside), X second (mbits, imid)
				a0 = 1
				mem32[s_fp + _PartFrame.swapped] = a0:32
				a0 = mem32[s_fp + _PartFrame.iside]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_32768
				invoke fb.mul
				a0 := res
				a1 = mem64[s_fp + _PartFrame.gain]
				invoke fb.mul

				s_sp += 1
				a3 = s_fp
				a3 += _PartFrame.SIZE
				mem64[a3 + _PartFrame.gain] = res
				t0 = mem32[s_fp + _PartFrame.n_bins]
				t0 >>= 1
				mem32[a3 + _PartFrame.n_bins] = t0:32
				t1 = t0
				t1 <<= 3
				t0 = mem64[s_fp + _PartFrame.dst_p]
				t0 += t1
				mem64[a3 + _PartFrame.dst_p] = t0
				t0 = mem64[s_fp + _PartFrame.lowband_p]
				if t0 ~= 0 then
					t0 += t1
				end
				mem64[a3 + _PartFrame.lowband_p] = t0
				t0 = mem32[s_fp + _PartFrame.sbits]
				mem32[a3 + _PartFrame.b_q3] = t0:32
				a0 = mem32[s_fp + _PartFrame.fill]
				a1 = mem32[s_fp + _PartFrame.b_blocks]
				if a1 >u 1 then
					a1 >>= 1
				end
				invoke _shr64
				a3 = s_fp
				a3 += _PartFrame.SIZE
				mem32[a3 + _PartFrame.fill] = res:32
			end
			t0 = mem32[s_fp + _PartFrame.b_blocks]
			if t0 >u 1 then
				t0 >>= 1
			end
			mem32[a3 + _PartFrame.b_blocks] = t0:32
			mem32[a3 + _PartFrame.b0_blocks] = t0:32
			t0 = mem32[s_fp + _PartFrame.lm]
			t0 = sext32(t0)
			t0 -= 1
			mem32[a3 + _PartFrame.lm] = t0:32
			t0 = 0
			mem32[a3 + _PartFrame.state] = t0:32
			goto .pb_loop

			.pb_after_left:
			// Save first child's cm, rebalance second child's bits using ctx.rem_bits, push second child
			t0 = mem64[stack + frame.ret_cm]
			mem32[s_fp + _PartFrame.cm_left] = t0:32
			t0 = mem64[s_fp + _PartFrame.tell_pre]
			t1 = mem64[s_ctx + _CTX_REM_BITS_Q3]
			// consumed = tell_pre - rem_bits_after
			t0 -= t1

			a1 = mem32[s_fp + _PartFrame.swapped]
			if a1 == 0 then
				// First was X (mbits); rebalance sbits and push Y
				t1 = mem32[s_fp + _PartFrame.mbits]
				t1 = sext32(t1)
				t1 -= t0
				a0 = mem32[s_fp + _PartFrame.sbits]
				a0 = sext32(a0)
				if t1 >s 24 then
					t1 -= 24
					a0 += t1
				end
				if a0 <s 0 then
					a0 = 0
				end
				mem32[s_fp + _PartFrame.sbits] = a0:32
				t0 = 2
				mem32[s_fp + _PartFrame.state] = t0:32

				a0 = mem32[s_fp + _PartFrame.iside]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_32768
				invoke fb.mul
				a0 := res
				a1 = mem64[s_fp + _PartFrame.gain]
				invoke fb.mul

				s_sp += 1
				a3 = s_fp
				a3 += _PartFrame.SIZE
				mem64[a3 + _PartFrame.gain] = res
				t0 = mem32[s_fp + _PartFrame.n_bins]
				t0 >>= 1
				mem32[a3 + _PartFrame.n_bins] = t0:32
				t1 = t0
				t1 <<= 3
				t0 = mem64[s_fp + _PartFrame.dst_p]
				t0 += t1
				mem64[a3 + _PartFrame.dst_p] = t0
				t0 = mem64[s_fp + _PartFrame.lowband_p]
				if t0 ~= 0 then
					t0 += t1
				end
				mem64[a3 + _PartFrame.lowband_p] = t0
				t0 = mem32[s_fp + _PartFrame.sbits]
				mem32[a3 + _PartFrame.b_q3] = t0:32
				a0 = mem32[s_fp + _PartFrame.fill]
				a1 = mem32[s_fp + _PartFrame.b_blocks]
				if a1 >u 1 then
					a1 >>= 1
				end
				invoke _shr64
				a3 = s_fp
				a3 += _PartFrame.SIZE
				mem32[a3 + _PartFrame.fill] = res:32
			else
				// First was Y (sbits); rebalance mbits and push X
				t1 = mem32[s_fp + _PartFrame.sbits]
				t1 = sext32(t1)
				t1 -= t0
				a0 = mem32[s_fp + _PartFrame.mbits]
				a0 = sext32(a0)
				if t1 >s 24 then
					t1 -= 24
					a0 += t1
				end
				if a0 <s 0 then
					a0 = 0
				end
				mem32[s_fp + _PartFrame.mbits] = a0:32
				t0 = 2
				mem32[s_fp + _PartFrame.state] = t0:32

				a0 = mem32[s_fp + _PartFrame.imid]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_32768
				invoke fb.mul
				a0 := res
				a1 = mem64[s_fp + _PartFrame.gain]
				invoke fb.mul

				s_sp += 1
				a3 = s_fp
				a3 += _PartFrame.SIZE
				mem64[a3 + _PartFrame.gain] = res
				t0 = mem64[s_fp + _PartFrame.dst_p]
				mem64[a3 + _PartFrame.dst_p] = t0
				t0 = mem32[s_fp + _PartFrame.n_bins]
				t0 >>= 1
				mem32[a3 + _PartFrame.n_bins] = t0:32
				t0 = mem32[s_fp + _PartFrame.mbits]
				mem32[a3 + _PartFrame.b_q3] = t0:32
				t0 = mem64[s_fp + _PartFrame.lowband_p]
				mem64[a3 + _PartFrame.lowband_p] = t0
				t0 = mem32[s_fp + _PartFrame.fill]
				mem32[a3 + _PartFrame.fill] = t0:32
			end
			t0 = mem32[s_fp + _PartFrame.b_blocks]
			if t0 >u 1 then
				t0 >>= 1
			end
			mem32[a3 + _PartFrame.b_blocks] = t0:32
			mem32[a3 + _PartFrame.b0_blocks] = t0:32
			t0 = mem32[s_fp + _PartFrame.lm]
			t0 = sext32(t0)
			t0 -= 1
			mem32[a3 + _PartFrame.lm] = t0:32
			t0 = 0
			mem32[a3 + _PartFrame.state] = t0:32
			goto .pb_loop

			.pb_after_right:
			// Combine cm_X | (cm_Y << (B0 >> 1)) respecting swapped order
			t0 = mem32[s_fp + _PartFrame.swapped]
			if t0 == 0 then
				// cm_left = cm_X, ret_cm = cm_Y
				t1 = mem64[stack + frame.ret_cm]
				a0 = mem32[s_fp + _PartFrame.b0_blocks]
				if a0 >u 1 then
					a1 = a0
					a1 >>= 1
					a0 = t1
					invoke _shl64
					t1 = res
				end
				t0 = mem32[s_fp + _PartFrame.cm_left]
				t0 |= t1
			else
				// cm_left = cm_Y, ret_cm = cm_X
				t1 = mem32[s_fp + _PartFrame.cm_left]
				a0 = mem32[s_fp + _PartFrame.b0_blocks]
				if a0 >u 1 then
					a1 = a0
					a1 >>= 1
					a0 = t1
					invoke _shl64
					t1 = res
				end
				t0 = mem64[stack + frame.ret_cm]
				t0 |= t1
			end
			mem64[stack + frame.ret_cm] = t0
			if s_sp == 0 then
				goto .pb_post_tf
			end
			s_sp -= 1
			goto .pb_loop

			.pb_leaf:
			addr_stack @a3, frame.lcall
			t0 = mem64[s_fp + _PartFrame.dst_p]
			mem64[a3 + _BandCall.dst_p] = t0
			t0 = mem32[s_fp + _PartFrame.n_bins]
			mem32[a3 + _BandCall.n_bins] = t0:32
			t0 = mem32[s_fp + _PartFrame.b_q3]
			mem32[a3 + _BandCall.b_q3] = t0:32
			t0 = mem32[s_fp + _PartFrame.b_blocks]
			mem32[a3 + _BandCall.b_blocks] = t0:32
			t0 = mem64[s_fp + _PartFrame.gain]
			mem64[a3 + _BandCall.gain] = t0
			t0 = mem64[s_fp + _PartFrame.lowband_p]
			mem64[a3 + _BandCall.lowband_p] = t0
			t0 = mem32[s_fp + _PartFrame.fill]
			mem32[a3 + _BandCall.fill] = t0:32
			a0 = s_dec
			a1 = s_ec
			a2 = s_ctx
			invoke _decode_pvq_leaf
			addr_stack @a3, frame.lcall
			t0 = mem32[a3 + _BandCall.cm]
			mem64[stack + frame.ret_cm] = t0
			if s_sp == 0 then
				goto .pb_post_tf
			end
			s_sp -= 1
			goto .pb_loop

			.pb_post_tf:
			// Exact RFC 6716 quant_band resynth order:
			// 1) if (B0 > 1) interleave_hadamard(X, N_B >> recombine, B0 << recombine, longBlocks)
			t0 = mem64[stack + frame.cur_b]
			if t0 >u 1 then
				a0 = mem64[stack + frame.n_b]
				a1 = mem64[stack + frame.recomb]
				invoke _shr64
				mem64[stack + frame.qi] = res
				a0 = mem64[stack + frame.cur_b]
				a1 = mem64[stack + frame.recomb]
				invoke _shl64
				a3 := res
				a3 <<= 32
				t1 = mem64[stack + frame.long_b]
				a3 |= t1
				a2 = mem64[stack + frame.qi]
				a1 = mem64[stack + frame.orig_dst]
				a0 = mem64[s_dec + CeltDecoder.scratch]
				invoke _hadamard_deinterleave
			end

			// 2) Undo time_divide: for k = 0 .. tdiv-1: B >>= 1; N_B <<= 1; cm |= cm >> B; haar1(X, N_B, B)
			t0 = mem64[stack + frame.tdiv]
			if t0 >u 0 then
				s_sp = 0
				.pb_td_haar:
				t0 = mem64[stack + frame.tdiv]
				if s_sp >=u t0 then
					goto .pb_after_td_haar
				end
				t0 = mem64[stack + frame.cur_b]
				t0 >>= 1
				mem64[stack + frame.cur_b] = t0
				t1 = mem64[stack + frame.n_b]
				t1 <<= 1
				mem64[stack + frame.n_b] = t1
				a0 = mem64[stack + frame.ret_cm]
				a1 = t0
				invoke _shr64
				t0 = mem64[stack + frame.ret_cm]
				t0 |= res
				mem64[stack + frame.ret_cm] = t0
				a0 = mem64[stack + frame.orig_dst]
				a1 = mem64[stack + frame.n_b]
				a2 = mem64[stack + frame.cur_b]
				invoke _haar1
				s_sp += 1
				goto .pb_td_haar
			end

			.pb_after_td_haar:
			// 3) Undo recombine: for k = 0 .. recomb-1: cm = bit_deinterleave_table[cm & 0xF]; haar1(X, N0 >> k, 1 << k)
			t0 = mem64[stack + frame.recomb]
			if t0 >u 0 then
				s_sp = 0
				.pb_rc_haar:
				t0 = mem64[stack + frame.recomb]
				if s_sp >=u t0 then
					goto .pb_finish
				end
				t0 = mem64[stack + frame.ret_cm]
				t0 &= 15
				addr.near @a0, _bit_deinterleave_table
				t0 = mem8[a0 + t0]
				mem64[stack + frame.ret_cm] = t0
				a0 = mem64[stack + frame.orig_n]
				a1 = s_sp
				invoke _shr64
				mem64[stack + frame.qi] = res
				a0 = 1
				a1 = s_sp
				invoke _shl64
				a2 := res
				a1 = mem64[stack + frame.qi]
				a0 = mem64[stack + frame.orig_dst]
				invoke _haar1
				s_sp += 1
				goto .pb_rc_haar
			end

			.pb_finish:
			// Scale output by sqrt(orig_n) into lowband_out if non-NULL
			t0 = mem64[stack + frame.lbo_p]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.orig_n]
				invoke fb.from_i64
				a0 := res
				invoke fb.sqrt
				mem64[stack + frame.v_last] = res
				s_sp = 0
				.pb_lbo_loop:
				t0 = mem64[stack + frame.orig_n]
				if s_sp >=u t0 then
					goto .pb_lbo_done
				end
				t0 = mem64[stack + frame.orig_dst]
				a0 = mem64[t0 + s_sp * 8]
				a1 = mem64[stack + frame.v_last]
				invoke fb.mul
				t1 = mem64[stack + frame.lbo_p]
				mem64[t1 + s_sp * 8] = res
				s_sp += 1
				goto .pb_lbo_loop
				.pb_lbo_done:
			end
			// cm &= (1 << orig_b0) - 1
			a0 = 1
			a1 = mem64[stack + frame.orig_b0]
			invoke _shl64
			res -= 1
			t0 = mem64[stack + frame.ret_cm]
			t0 &= res
			a3 = mem64[stack + frame.call_p]
			mem32[a3 + _BandCall.cm] = t0:32
		end
		ret
	end

// _quant_all_bands(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
// RFC 6716 §4.3.4 exact band loop: balance redistribution, coded_bands, mono, dual stereo,
// mid-side & intensity stereo via _compute_theta + _stereo_merge, and collapse_masks.
_quant_all_bands:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_scr @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ec_p: u64, start_b: u64, end_b: u64, coded_b: u64, lm: u64, nch: u64, tot_q3: u64, short_b: u64, intens: u64, dual_st: u64, bal_v: u64, bin_s: u64, bin_n: u64, b_q3: u64, b_orig: u64, spec0: u64, spec1: u64, norm_p: u64, norm2_p: u64, norm_off: u64, lb_off: u64, upd_lb: u64, x_cm: u64, y_cm: u64, lb_cur: u64, lb2_cur: u64, lbo_cur: u64, lbo2_cur: u64, tell_m: u64, mbits: u64, sbits: u64, cm_m: u64, sign2: u64, g_mid: u64, g_side: u64, td: _ThetaDesc, bcall: _BandCall), align 16
			s_dec = a0
			s_scr = mem64[s_dec + CeltDecoder.scratch]
			t0 = mem64[a1 + CeltFrameDesc.ec]
			mem64[stack + frame.ec_p] = t0
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_START]
			mem64[stack + frame.start_b] = t0
			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_CODED_BANDS]
			mem64[stack + frame.coded_b] = t0
			t0 = mem32[s_ctx + _CTX_LM]
			mem64[stack + frame.lm] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0
			t0 = mem32[s_ctx + _CTX_TOTAL_BITS]
			t0 <<= 3
			t1 = mem32[s_ctx + _CTX_ANTI_COLL]
			t0 -= t1
			mem64[stack + frame.tot_q3] = t0
			t0 = mem32[s_ctx + _CTX_SHORT_BLOCKS]
			mem64[stack + frame.short_b] = t0
			t0 = mem32[s_ctx + _CTX_INTENSITY]
			mem64[stack + frame.intens] = t0
			t0 = mem32[s_ctx + _CTX_DUAL_STEREO]
			mem64[stack + frame.dual_st] = t0

			movi @t0, _OFF_SPEC
			t0 += s_scr
			mem64[stack + frame.spec0] = t0
			movi @t1, 7680
			t0 += t1
			mem64[stack + frame.spec1] = t0

			// Zero full spectrum X[0..1][0..959] and collapse_masks[0..41]
			t0 = mem64[stack + frame.spec0]
			s_i = 0
			t1 = 0
			while s_i <u 1920 do
				mem64[t0 + s_i * 8] = t1
				s_i += 1
			end
			movi @t0, _OFF_COLLAPSE
			t0 += s_scr
			s_i = 0
			while s_i <u 42 do
				mem8[t0 + s_i] = t1
				s_i += 1
			end

			t0 = 0
			mem64[stack + frame.bal_v] = t0
			mem64[stack + frame.lb_off] = t0
			t0 = 1
			mem64[stack + frame.upd_lb] = t0

			// norm_p = _OFF_TIME, norm2_p = _OFF_TIME + 5120 (unused during quant_all_bands)
			// Zero full _OFF_TIME.._OFF_TMP_Y region (17280 bytes = 2160 f64s) so Hybrid / start_band > 0
			// can never read uninitialized caller scratch or stale time-domain PCM.
			movi @t0, _OFF_TIME
			t0 += s_scr
			mem64[stack + frame.norm_p] = t0
			s_i = 0
			t1 = 0
			while s_i <u 2160 do
				mem64[t0 + s_i * 8] = t1
				s_i += 1
			end
			movi @t1, 5120
			t0 += t1
			mem64[stack + frame.norm2_p] = t0

			// norm_off = eBands[start_b] << lm
			t1 = mem64[stack + frame.start_b]
			addr.near @t0, _ebands
			a0 = mem8[t0 + t1]
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.norm_off] = res

			s_i = mem64[stack + frame.start_b]
			.qb_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .qb_done
			end

			// Track tell_frac, balance, remaining_bits (RFC 6716 §4.3.4)
			a0 = mem64[stack + frame.ec_p]
			invoke ec.tell_frac
			t0 = mem64[stack + frame.start_b]
			if s_i ~= t0 then
				t1 = mem64[stack + frame.bal_v]
				t1 -= res
				mem64[stack + frame.bal_v] = t1
			end
			// remaining_bits = tot_q3 - tell - 1
			t0 = mem64[stack + frame.tot_q3]
			t0 -= res
			t0 -= 1
			mem64[s_ctx + _CTX_REM_BITS_Q3] = t0

			mem64[stack + frame.tell_m] = res
			t1 = mem64[stack + frame.coded_b]
			if s_i <u t1 then
				// denom = min(3, coded_b - i)
				a1 = t1
				a1 -= s_i
				if a1 >u 3 then
					a1 = 3
				end
				a0 = mem64[stack + frame.bal_v]
				invoke _sdiv64
				// res = curr_balance
				t1 = res
				movi @a0, _OFF_PULSES
				a0 += s_scr
				a0 = mem32[a0 + s_i * 4]
				a0 += t1
				t0 = mem64[s_ctx + _CTX_REM_BITS_Q3]
				t0 += 1
				if a0 >s t0 then
					a0 = t0
				end
				movi @t1, 16383
				if a0 >s t1 then
					a0 = t1
				end
				if a0 <s 0 then
					a0 = 0
				end
				mem64[stack + frame.b_q3] = a0
			else
				a0 = 0
				mem64[stack + frame.b_q3] = a0
			end
			// balance += pulses[i] + tell
			movi @a2, _OFF_PULSES
			a2 += s_scr
			a2 = mem32[a2 + s_i * 4]
			t0 = mem64[stack + frame.bal_v]
			t0 += a2
			t1 = mem64[stack + frame.tell_m]
			t0 += t1
			mem64[stack + frame.bal_v] = t0

			// bin_s = eBands[i] << LM, bin_n = (eBands[i+1] - eBands[i]) << LM
			addr.near @t0, _ebands
			a0 = mem8[t0 + s_i]
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_s] = res

			addr.near @t0, _ebands
			a1 = s_i
			a1 += 1
			a0 = mem8[t0 + a1]
			t1 = mem8[t0 + s_i]
			a0 -= t1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_n] = res

			t0 = mem64[stack + frame.b_q3]
			mem64[stack + frame.b_orig] = t0

			// Update lowband_offset (RFC 6716 / bands.c line 1512)
			t0 = mem64[stack + frame.upd_lb]
			t1 = mem64[stack + frame.lb_off]
			a0 = 0
			if t0 ~= 0 then
				a0 = 1
			end
			if t1 == 0 then
				a0 = 1
			end
			if a0 ~= 0 then
				t0 = mem64[stack + frame.norm_off]
				t1 = mem64[stack + frame.bin_n]
				t0 += t1
				a1 = mem64[stack + frame.bin_s]
				a2 = mem64[stack + frame.start_b]
				a2 += 1
				if a1 >=u t0 then
					mem64[stack + frame.lb_off] = s_i
				elseif s_i == a2 then
					mem64[stack + frame.lb_off] = s_i
				end
			end

			// Compute effective_lowband, x_cm, y_cm (bands.c lines 1535-1560)
			t0 = 0
			mem64[stack + frame.lb_cur] = t0
			mem64[stack + frame.lb2_cur] = t0
			a0 = 1
			a1 = mem64[stack + frame.short_b]
			invoke _shl64
			res -= 1
			mem64[stack + frame.x_cm] = res
			mem64[stack + frame.y_cm] = res

			t0 = mem64[stack + frame.lb_off]
			if t0 ~= 0 then
				a0 = mem32[s_ctx + _CTX_SPREAD]
				a1 = mem64[stack + frame.short_b]
				movi @a2, _OFF_TF_RES
				a2 += s_scr
				a2 = mem32[a2 + s_i * 4]
				a2 = sext32(a2)
				t1 = 0
				if a0 ~= 3 then
					t1 = 1
				end
				if a1 >u 1 then
					t1 = 1
				end
				if a2 <s 0 then
					t1 = 1
				end
				if t1 ~= 0 then
					// eff_lb = max(0, (eBands[lb_off] << lm) - norm_off - bin_n)
					addr.near @a0, _ebands
					a0 = mem8[a0 + t0]
					a1 = mem64[stack + frame.lm]
					invoke _shl64
					t1 = mem64[stack + frame.norm_off]
					res -= t1
					t1 = mem64[stack + frame.bin_n]
					res -= t1
					if res <s 0 then
						res = 0
					end
					// lb_cur = norm_p + eff_lb*8, lb2_cur = norm2_p + eff_lb*8
					t0 = res
					t0 <<= 3
					t1 = mem64[stack + frame.norm_p]
					t1 += t0
					mem64[stack + frame.lb_cur] = t1
					t1 = mem64[stack + frame.norm2_p]
					t1 += t0
					mem64[stack + frame.lb2_cur] = t1

					// target_start = eff_lb + norm_off, target_end = target_start + bin_n
					t0 = res
					t1 = mem64[stack + frame.norm_off]
					t0 += t1
					mem64[stack + frame.mbits] = t0
					t1 = mem64[stack + frame.bin_n]
					t0 += t1
					mem64[stack + frame.sbits] = t0

					// fold_start = lb_off; while (eBands[--fold_start] << lm) > target_start {}
					s_j = mem64[stack + frame.lb_off]
					.qb_fs_loop:
					if s_j == 0 then
						goto .qb_fs_done
					end
					s_j -= 1
					addr.near @a0, _ebands
					a0 = mem8[a0 + s_j]
					a1 = mem64[stack + frame.lm]
					invoke _shl64
					t0 = mem64[stack + frame.mbits]
					if res >u t0 then
						goto .qb_fs_loop
					end
					.qb_fs_done:
					// s_j = fold_start; now OR collapse_masks for fold_i = fold_start .. fold_end-1
					t0 = 0
					mem64[stack + frame.x_cm] = t0
					mem64[stack + frame.y_cm] = t0
					.qb_fe_loop:
					if s_j >=u s_i then
						goto .qb_fe_done
					end
					movi @a0, _OFF_COLLAPSE
					a0 += s_scr
					a1 = mem64[stack + frame.nch]
					a2 = s_j
					a2 *= a1
					t0 = mem8[a0 + a2]
					t1 = mem64[stack + frame.x_cm]
					t1 |= t0
					mem64[stack + frame.x_cm] = t1
					a2 += a1
					a2 -= 1
					t0 = mem8[a0 + a2]
					t1 = mem64[stack + frame.y_cm]
					t1 |= t0
					mem64[stack + frame.y_cm] = t1

					s_j += 1
					if s_j >=u s_i then
						goto .qb_fe_done
					end
					t0 = mem64[stack + frame.lb_off]
					if s_j <u t0 then
						goto .qb_fe_loop
					end
					addr.near @a0, _ebands
					a0 = mem8[a0 + s_j]
					a1 = mem64[stack + frame.lm]
					invoke _shl64
					t0 = mem64[stack + frame.sbits]
					if res <u t0 then
						goto .qb_fe_loop
					end
					.qb_fe_done:
				end
			end

			// Compute lowband_out pointers (NULL on last band)
			t0 = s_i
			t0 += 1
			t1 = mem64[stack + frame.end_b]
			if t0 <u t1 then
				t0 = mem64[stack + frame.bin_s]
				t1 = mem64[stack + frame.norm_off]
				t0 -= t1
				t0 <<= 3
				t1 = mem64[stack + frame.norm_p]
				t1 += t0
				mem64[stack + frame.lbo_cur] = t1
				t1 = mem64[stack + frame.norm2_p]
				t1 += t0
				mem64[stack + frame.lbo2_cur] = t1
			else
				t0 = 0
				mem64[stack + frame.lbo_cur] = t0
				mem64[stack + frame.lbo2_cur] = t0
			end

			// Switch off dual_stereo at intensity band and average norm + norm2 (bands.c line 1561)
			t0 = mem64[stack + frame.dual_st]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.intens]
				if s_i == t1 then
					t0 = 0
					mem64[stack + frame.dual_st] = t0
					t0 = mem64[stack + frame.bin_s]
					t1 = mem64[stack + frame.norm_off]
					t0 -= t1
					mem64[stack + frame.cm_m] = t0
					s_j = 0
					.qb_avg_norm:
					t0 = mem64[stack + frame.cm_m]
					if s_j >=u t0 then
						goto .qb_avg_done
					end
					t0 = mem64[stack + frame.norm_p]
					a0 = mem64[t0 + s_j * 8]
					t1 = mem64[stack + frame.norm2_p]
					a1 = mem64[t1 + s_j * 8]
					invoke fb.add
					a0 := res
					movi @a1, _F64_HALF
					invoke fb.mul
					t0 = mem64[stack + frame.norm_p]
					mem64[t0 + s_j * 8] = res
					s_j += 1
					goto .qb_avg_norm
					.qb_avg_done:
				end
			end

			// RFC 6716: When lowband folding is active and fewer than bin_n normalized bins exist
			// (bin_s - norm_off < bin_n, e.g. Hybrid Band 18 with 64 bins available and bin_n = 96),
			// wrap-replicate [0 .. bin_s - norm_off) across [bin_s - norm_off .. bin_n).
			t0 = mem64[stack + frame.lb_cur]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.bin_s]
				a1 = mem64[stack + frame.norm_off]
				a0 -= a1
				a1 = mem64[stack + frame.bin_n]
				if a0 >u 0 then
					if a0 <u a1 then
						s_j = a0
						while s_j <u a1 do
							t0 = s_j
							t0 -= a0
							t1 = mem64[stack + frame.norm_p]
							a2 = mem64[t1 + t0 * 8]
							mem64[t1 + s_j * 8] = a2
							t1 = mem64[stack + frame.norm2_p]
							a2 = mem64[t1 + t0 * 8]
							mem64[t1 + s_j * 8] = a2
							s_j += 1
						end
					end
				end
			end

			// ---- Mono band ----
			t1 = mem64[stack + frame.nch]
			if t1 == 1 then
				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec0]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = mem64[stack + frame.bin_n]
				mem32[a3 + _BandCall.n_bins] = t0:32
				t0 = mem64[stack + frame.b_q3]
				mem32[a3 + _BandCall.b_q3] = t0:32
				t0 = mem64[stack + frame.short_b]
				mem32[a3 + _BandCall.b_blocks] = t0:32
				t0 = mem64[stack + frame.lm]
				mem32[a3 + _BandCall.lm] = t0:32
				mem32[a3 + _BandCall.band_i] = s_i:32
				movi @t0, _OFF_TF_RES
				t0 += s_scr
				t0 = mem32[t0 + s_i * 4]
				mem32[a3 + _BandCall.tf_chg] = t0:32
				movi @t0, _F64_ONE
				mem64[a3 + _BandCall.gain] = t0
				t0 = mem64[stack + frame.lb_cur]
				mem64[a3 + _BandCall.lowband_p] = t0
				t0 = mem64[stack + frame.lbo_cur]
				mem64[a3 + _BandCall.lowband_out_p] = t0
				t0 = mem64[stack + frame.x_cm]
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band
				addr_stack @a3, frame.bcall
				t0 = mem32[a3 + _BandCall.cm]
				movi @t1, _OFF_COLLAPSE
				t1 += s_scr
				mem8[t1 + s_i] = t0
				goto .qb_next_band
			end

			// ---- Stereo band (C == 2) ----
			t0 = mem64[stack + frame.dual_st]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.intens]
				if s_i <u t1 then
					// Dual stereo: independent ch0 and ch1 with b/2 each
					addr_stack @a3, frame.bcall
					t0 = mem64[stack + frame.bin_s]
					t0 <<= 3
					t1 = mem64[stack + frame.spec0]
					t0 += t1
					mem64[a3 + _BandCall.dst_p] = t0
					t0 = mem64[stack + frame.bin_n]
					mem32[a3 + _BandCall.n_bins] = t0:32
					t0 = mem64[stack + frame.b_q3]
					t0 >>= 1
					mem32[a3 + _BandCall.b_q3] = t0:32
					t0 = mem64[stack + frame.short_b]
					mem32[a3 + _BandCall.b_blocks] = t0:32
					t0 = mem64[stack + frame.lm]
					mem32[a3 + _BandCall.lm] = t0:32
					mem32[a3 + _BandCall.band_i] = s_i:32
					movi @t0, _OFF_TF_RES
					t0 += s_scr
					t0 = mem32[t0 + s_i * 4]
					mem32[a3 + _BandCall.tf_chg] = t0:32
					movi @t0, _F64_ONE
					mem64[a3 + _BandCall.gain] = t0
					t0 = mem64[stack + frame.lb_cur]
					mem64[a3 + _BandCall.lowband_p] = t0
					t0 = mem64[stack + frame.lbo_cur]
					mem64[a3 + _BandCall.lowband_out_p] = t0
					t0 = mem64[stack + frame.x_cm]
					mem32[a3 + _BandCall.fill] = t0:32
					a0 = s_dec
					a1 = mem64[stack + frame.ec_p]
					a2 = s_ctx
					invoke _decode_pvq_band
					addr_stack @a3, frame.bcall
					t0 = mem32[a3 + _BandCall.cm]
					movi @t1, _OFF_COLLAPSE
					t1 += s_scr
					a0 = s_i
					a0 <<= 1
					mem8[t1 + a0] = t0

					addr_stack @a3, frame.bcall
					t0 = mem64[stack + frame.bin_s]
					t0 <<= 3
					t1 = mem64[stack + frame.spec1]
					t0 += t1
					mem64[a3 + _BandCall.dst_p] = t0
					t0 = mem64[stack + frame.b_q3]
					t0 >>= 1
					mem32[a3 + _BandCall.b_q3] = t0:32
					t0 = mem64[stack + frame.lb2_cur]
					mem64[a3 + _BandCall.lowband_p] = t0
					t0 = mem64[stack + frame.lbo2_cur]
					mem64[a3 + _BandCall.lowband_out_p] = t0
					t0 = mem64[stack + frame.y_cm]
					mem32[a3 + _BandCall.fill] = t0:32
					a0 = s_dec
					a1 = mem64[stack + frame.ec_p]
					a2 = s_ctx
					invoke _decode_pvq_band
					addr_stack @a3, frame.bcall
					t0 = mem32[a3 + _BandCall.cm]
					movi @t1, _OFF_COLLAPSE
					t1 += s_scr
					a0 = s_i
					a0 <<= 1
					a0 += 1
					mem8[t1 + a0] = t0
					goto .qb_next_band
				end
			end

			// Mid-Side / Intensity Stereo via _compute_theta (handles both i < intens and i >= intens!)
			addr_stack @a0, frame.td
			t0 = mem64[stack + frame.ec_p]
			mem64[a0 + _ThetaDesc.ec] = t0
			t0 = mem64[stack + frame.bin_n]
			mem32[a0 + _ThetaDesc.n_bins] = t0:32
			t0 = mem64[stack + frame.b_q3]
			mem32[a0 + _ThetaDesc.b_q3] = t0:32
			t0 = mem64[stack + frame.short_b]
			mem32[a0 + _ThetaDesc.b_blocks] = t0:32
			mem32[a0 + _ThetaDesc.b0_blocks] = t0:32
			t0 = mem64[stack + frame.lm]
			mem32[a0 + _ThetaDesc.lm] = t0:32
			mem32[a0 + _ThetaDesc.band_i] = s_i:32
			t0 = 1
			mem32[a0 + _ThetaDesc.stereo] = t0:32
			t0 = mem64[stack + frame.intens]
			mem32[a0 + _ThetaDesc.intens] = t0:32
			t0 = 0
			mem32[a0 + _ThetaDesc.fill] = t0:32
			t0 = mem64[s_ctx + _CTX_REM_BITS_Q3]
			mem64[a0 + _ThetaDesc.rem_bits] = t0
			invoke _compute_theta

			addr_stack @a0, frame.td
			t0 = mem64[a0 + _ThetaDesc.rem_bits]
			mem64[s_ctx + _CTX_REM_BITS_Q3] = t0
			t1 = mem32[a0 + _ThetaDesc.qalloc]
			t1 = sext32(t1)
			t0 = mem64[stack + frame.b_q3]
			t0 -= t1
			if t0 <s 0 then
				t0 = 0
			end
			mem64[stack + frame.b_q3] = t0

			// Check itheta == 0 (Mid-only / Intensity Stereo)
			t0 = mem32[a0 + _ThetaDesc.itheta]
			if t0 == 0 then
				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec0]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = mem64[stack + frame.bin_n]
				mem32[a3 + _BandCall.n_bins] = t0:32
				t0 = mem64[stack + frame.b_q3]
				mem32[a3 + _BandCall.b_q3] = t0:32
				t0 = mem64[stack + frame.short_b]
				mem32[a3 + _BandCall.b_blocks] = t0:32
				t0 = mem64[stack + frame.lm]
				mem32[a3 + _BandCall.lm] = t0:32
				mem32[a3 + _BandCall.band_i] = s_i:32
				movi @t0, _OFF_TF_RES
				t0 += s_scr
				t0 = mem32[t0 + s_i * 4]
				mem32[a3 + _BandCall.tf_chg] = t0:32
				movi @t0, _F64_ONE
				mem64[a3 + _BandCall.gain] = t0
				t0 = mem64[stack + frame.lb_cur]
				mem64[a3 + _BandCall.lowband_p] = t0
				t0 = mem64[stack + frame.lbo_cur]
				mem64[a3 + _BandCall.lowband_out_p] = t0
				t0 = mem64[stack + frame.x_cm]
				t1 = mem64[stack + frame.y_cm]
				t0 |= t1
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band

				addr_stack @a3, frame.bcall
				t0 = mem32[a3 + _BandCall.cm]
				movi @t1, _OFF_COLLAPSE
				t1 += s_scr
				a0 = s_i
				a0 <<= 1
				mem8[t1 + a0] = t0
				a0 += 1
				mem8[t1 + a0] = t0

				// Copy spec0 -> spec1 (negating if td.inv != 0)
				s_j = 0
				.qb_int_copy:
				t0 = mem64[stack + frame.bin_n]
				if s_j >=u t0 then
					goto .qb_next_band
				end
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec0]
				a0 = mem64[t1 + t0 * 8]
				addr_stack @a1, frame.td
				a1 = mem32[a1 + _ThetaDesc.inv]
				if a1 ~= 0 then
					invoke fb.neg
					a0 := res
				end
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec1]
				mem64[t1 + t0 * 8] = a0
				s_j += 1
				goto .qb_int_copy
			end

			// Check itheta == 16384 (Side-only: L = Y, R = -Y)
			movi @t1, 16384
			if t0 == t1 then
				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec1]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = mem64[stack + frame.bin_n]
				mem32[a3 + _BandCall.n_bins] = t0:32
				t0 = mem64[stack + frame.b_q3]
				mem32[a3 + _BandCall.b_q3] = t0:32
				t0 = mem64[stack + frame.short_b]
				mem32[a3 + _BandCall.b_blocks] = t0:32
				t0 = mem64[stack + frame.lm]
				mem32[a3 + _BandCall.lm] = t0:32
				mem32[a3 + _BandCall.band_i] = s_i:32
				movi @t0, _OFF_TF_RES
				t0 += s_scr
				t0 = mem32[t0 + s_i * 4]
				mem32[a3 + _BandCall.tf_chg] = t0:32
				movi @t0, _F64_ONE
				mem64[a3 + _BandCall.gain] = t0
				t0 = 0
				mem64[a3 + _BandCall.lowband_p] = t0
				mem64[a3 + _BandCall.lowband_out_p] = t0
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band

				addr_stack @a3, frame.bcall
				t0 = mem32[a3 + _BandCall.cm]
				movi @t1, _OFF_COLLAPSE
				t1 += s_scr
				a0 = s_i
				a0 <<= 1
				mem8[t1 + a0] = t0
				a0 += 1
				mem8[t1 + a0] = t0

				s_j = 0
				.qb_side_copy:
				t0 = mem64[stack + frame.bin_n]
				if s_j >=u t0 then
					goto .qb_next_band
				end
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec1]
				a0 = mem64[t1 + t0 * 8]
				invoke fb.neg
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec0]
				mem64[t1 + t0 * 8] = res
				s_j += 1
				goto .qb_side_copy
			end

			// Special case N == 2 with 0 < itheta < 16384: 1 sign bit + orthogonal 2D side
			t0 = mem64[stack + frame.bin_n]
			if t0 == 2 then
				a0 = mem64[stack + frame.ec_p]
				a1 = 1
				invoke ec.dec_bit_logp
				mem64[stack + frame.sign2] = res
				t0 = mem64[stack + frame.b_q3]
				t0 -= 8
				if t0 <s 0 then
					t0 = 0
				end
				mem64[stack + frame.b_q3] = t0
				t1 = mem64[s_ctx + _CTX_REM_BITS_Q3]
				t1 -= 8
				mem64[s_ctx + _CTX_REM_BITS_Q3] = t1

				addr_stack @a0, frame.td
				a0 = mem32[a0 + _ThetaDesc.imid]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_32768
				invoke fb.mul
				mem64[stack + frame.g_mid] = res

				addr_stack @a0, frame.td
				a0 = mem32[a0 + _ThetaDesc.iside]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_32768
				invoke fb.mul
				mem64[stack + frame.g_side] = res

				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec0]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = 2
				mem32[a3 + _BandCall.n_bins] = t0:32
				t0 = mem64[stack + frame.b_q3]
				mem32[a3 + _BandCall.b_q3] = t0:32
				t0 = mem64[stack + frame.short_b]
				mem32[a3 + _BandCall.b_blocks] = t0:32
				t0 = mem64[stack + frame.lm]
				mem32[a3 + _BandCall.lm] = t0:32
				mem32[a3 + _BandCall.band_i] = s_i:32
				t0 = 0
				mem32[a3 + _BandCall.tf_chg] = t0:32
				movi @t0, _F64_ONE
				mem64[a3 + _BandCall.gain] = t0
				t0 = mem64[stack + frame.lb_cur]
				mem64[a3 + _BandCall.lowband_p] = t0
				t0 = mem64[stack + frame.lbo_cur]
				mem64[a3 + _BandCall.lowband_out_p] = t0
				t0 = mem64[stack + frame.x_cm]
				t1 = mem64[stack + frame.y_cm]
				t0 |= t1
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band

				// Y[0] = -sign * X[1] * side, Y[1] = sign * X[0] * side; X *= mid
				t0 = mem64[stack + frame.bin_s]
				t1 = mem64[stack + frame.spec0]
				a0 = mem64[t1 + t0 * 8]
				a1 = mem64[stack + frame.g_side]
				invoke fb.mul
				a0 := res
				t0 = mem64[stack + frame.sign2]
				if t0 ~= 0 then
					invoke fb.neg
					a0 := res
				end
				t0 = mem64[stack + frame.bin_s]
				t0 += 1
				t1 = mem64[stack + frame.spec1]
				mem64[t1 + t0 * 8] = a0

				t0 = mem64[stack + frame.bin_s]
				t0 += 1
				t1 = mem64[stack + frame.spec0]
				a0 = mem64[t1 + t0 * 8]
				a1 = mem64[stack + frame.g_side]
				invoke fb.mul
				a0 := res
				t0 = mem64[stack + frame.sign2]
				if t0 == 0 then
					invoke fb.neg
					a0 := res
				end
				t0 = mem64[stack + frame.bin_s]
				t1 = mem64[stack + frame.spec1]
				mem64[t1 + t0 * 8] = a0

				// Scale X[0], X[1] by g_mid
				t0 = mem64[stack + frame.bin_s]
				t1 = mem64[stack + frame.spec0]
				a0 = mem64[t1 + t0 * 8]
				a1 = mem64[stack + frame.g_mid]
				invoke fb.mul
				t0 = mem64[stack + frame.bin_s]
				t1 = mem64[stack + frame.spec0]
				mem64[t1 + t0 * 8] = res

				t0 = mem64[stack + frame.bin_s]
				t0 += 1
				t1 = mem64[stack + frame.spec0]
				a0 = mem64[t1 + t0 * 8]
				a1 = mem64[stack + frame.g_mid]
				invoke fb.mul
				t0 = mem64[stack + frame.bin_s]
				t0 += 1
				t1 = mem64[stack + frame.spec0]
				mem64[t1 + t0 * 8] = res

				a0 = mem64[stack + frame.bin_s]
				a0 <<= 3
				a1 = a0
				t0 = mem64[stack + frame.spec0]
				a0 += t0
				t1 = mem64[stack + frame.spec1]
				a1 += t1
				a2 = 2
				invoke _stereo_merge
				goto .qb_next_band
			end

			// General Mid-Side Stereo (N > 2, 0 < itheta < 16384)
			// RFC 6716 §4.3.4.3: decode X (Mid) first if mbits >= sbits, else decode Y (Side) first!
			addr_stack @a0, frame.td
			t1 = mem32[a0 + _ThetaDesc.delta]
			t1 = sext32(t1)
			t0 = mem64[stack + frame.b_q3]
			a1 = t0
			a1 -= t1
			if_arch aarch64
				asr @a1, @a1, #1
			elseif_arch x86_64
				sar @a1, 1
			end
			if a1 <s 0 then
				a1 = 0
			end
			if a1 >s t0 then
				a1 = t0
			end
			mem64[stack + frame.mbits] = a1
			t0 -= a1
			mem64[stack + frame.sbits] = t0

			// g_mid = imid / 32768.0, g_side = iside / 32768.0
			a0 = mem32[a0 + _ThetaDesc.imid]
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_INV_32768
			invoke fb.mul
			mem64[stack + frame.g_mid] = res

			addr_stack @a0, frame.td
			a0 = mem32[a0 + _ThetaDesc.iside]
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_INV_32768
			invoke fb.mul
			mem64[stack + frame.g_side] = res

			// Record rem_bits before first channel
			t0 = mem64[s_ctx + _CTX_REM_BITS_Q3]
			mem64[stack + frame.tell_m] = t0

			t0 = mem64[stack + frame.mbits]
			t1 = mem64[stack + frame.sbits]
			if t0 >=s t1 then
				// Decode Mid (spec0) first, rebalance sbits, decode Side (spec1) second
				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec0]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = mem64[stack + frame.bin_n]
				mem32[a3 + _BandCall.n_bins] = t0:32
				t0 = mem64[stack + frame.mbits]
				mem32[a3 + _BandCall.b_q3] = t0:32
				t0 = mem64[stack + frame.short_b]
				mem32[a3 + _BandCall.b_blocks] = t0:32
				t0 = mem64[stack + frame.lm]
				mem32[a3 + _BandCall.lm] = t0:32
				mem32[a3 + _BandCall.band_i] = s_i:32
				movi @t0, _OFF_TF_RES
				t0 += s_scr
				t0 = mem32[t0 + s_i * 4]
				mem32[a3 + _BandCall.tf_chg] = t0:32
				movi @t0, _F64_ONE
				mem64[a3 + _BandCall.gain] = t0
				t0 = mem64[stack + frame.lb_cur]
				mem64[a3 + _BandCall.lowband_p] = t0
				t0 = mem64[stack + frame.lbo_cur]
				mem64[a3 + _BandCall.lowband_out_p] = t0
				t0 = mem64[stack + frame.x_cm]
				t1 = mem64[stack + frame.y_cm]
				t0 |= t1
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band
				addr_stack @a3, frame.bcall
				t0 = mem32[a3 + _BandCall.cm]
				mem64[stack + frame.cm_m] = t0

				// Rebalance sbits using ctx.rem_bits
				t0 = mem64[stack + frame.tell_m]
				t1 = mem64[s_ctx + _CTX_REM_BITS_Q3]
				t0 -= t1
				t1 = mem64[stack + frame.mbits]
				t1 -= t0
				a0 = mem64[stack + frame.sbits]
				if t1 >s 24 then
					t1 -= 24
					a0 += t1
				end
				if a0 <s 0 then
					a0 = 0
				end
				mem64[stack + frame.sbits] = a0

				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec1]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = mem64[stack + frame.sbits]
				mem32[a3 + _BandCall.b_q3] = t0:32
				t0 = mem64[stack + frame.g_side]
				mem64[a3 + _BandCall.gain] = t0
				t0 = 0
				mem64[a3 + _BandCall.lowband_p] = t0
				mem64[a3 + _BandCall.lowband_out_p] = t0
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band
			else
				// Decode Side (spec1) first, rebalance mbits, decode Mid (spec0) second
				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec1]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = mem64[stack + frame.bin_n]
				mem32[a3 + _BandCall.n_bins] = t0:32
				t0 = mem64[stack + frame.sbits]
				mem32[a3 + _BandCall.b_q3] = t0:32
				t0 = mem64[stack + frame.short_b]
				mem32[a3 + _BandCall.b_blocks] = t0:32
				t0 = mem64[stack + frame.lm]
				mem32[a3 + _BandCall.lm] = t0:32
				mem32[a3 + _BandCall.band_i] = s_i:32
				movi @t0, _OFF_TF_RES
				t0 += s_scr
				t0 = mem32[t0 + s_i * 4]
				mem32[a3 + _BandCall.tf_chg] = t0:32
				t0 = mem64[stack + frame.g_side]
				mem64[a3 + _BandCall.gain] = t0
				t0 = 0
				mem64[a3 + _BandCall.lowband_p] = t0
				mem64[a3 + _BandCall.lowband_out_p] = t0
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band
				addr_stack @a3, frame.bcall
				t0 = mem32[a3 + _BandCall.cm]
				mem64[stack + frame.cm_m] = t0

				// Rebalance mbits using ctx.rem_bits
				t0 = mem64[stack + frame.tell_m]
				t1 = mem64[s_ctx + _CTX_REM_BITS_Q3]
				t0 -= t1
				t1 = mem64[stack + frame.sbits]
				t1 -= t0
				a0 = mem64[stack + frame.mbits]
				if t1 >s 24 then
					t1 -= 24
					a0 += t1
				end
				if a0 <s 0 then
					a0 = 0
				end
				mem64[stack + frame.mbits] = a0

				addr_stack @a3, frame.bcall
				t0 = mem64[stack + frame.bin_s]
				t0 <<= 3
				t1 = mem64[stack + frame.spec0]
				t0 += t1
				mem64[a3 + _BandCall.dst_p] = t0
				t0 = mem64[stack + frame.mbits]
				mem32[a3 + _BandCall.b_q3] = t0:32
				movi @t0, _F64_ONE
				mem64[a3 + _BandCall.gain] = t0
				t0 = mem64[stack + frame.lb_cur]
				mem64[a3 + _BandCall.lowband_p] = t0
				t0 = mem64[stack + frame.lbo_cur]
				mem64[a3 + _BandCall.lowband_out_p] = t0
				t0 = mem64[stack + frame.x_cm]
				t1 = mem64[stack + frame.y_cm]
				t0 |= t1
				mem32[a3 + _BandCall.fill] = t0:32
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = s_ctx
				invoke _decode_pvq_band
			end
			addr_stack @a3, frame.bcall
			t0 = mem32[a3 + _BandCall.cm]
			t1 = mem64[stack + frame.cm_m]
			t0 |= t1
			movi @t1, _OFF_COLLAPSE
			t1 += s_scr
			a0 = s_i
			a0 <<= 1
			mem8[t1 + a0] = t0
			a0 += 1
			mem8[t1 + a0] = t0

			// Apply g_mid scaling to Mid (spec0) before stereo_merge (since Mid was decoded at unit norm for folding)
			s_j = 0
			.qb_mid_scale:
			t0 = mem64[stack + frame.bin_n]
			if s_j >=u t0 then
				goto .qb_do_merge
			end
			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec0]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.g_mid]
			invoke fb.mul
			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec0]
			mem64[t1 + t0 * 8] = res
			s_j += 1
			goto .qb_mid_scale

			.qb_do_merge:
			// Exact RFC 6716 stereo_merge(X, Y, N)
			a0 = mem64[stack + frame.bin_s]
			a0 <<= 3
			a1 = a0
			t0 = mem64[stack + frame.spec0]
			a0 += t0
			t1 = mem64[stack + frame.spec1]
			a1 += t1
			a2 = mem64[stack + frame.bin_n]
			invoke _stereo_merge

			.qb_next_band:
			// update_lowband = (b_orig > (bin_n << 3))
			t0 = mem64[stack + frame.bin_n]
			t0 <<= 3
			t1 = mem64[stack + frame.b_orig]
			if t1 >s t0 then
				t0 = 1
			else
				t0 = 0
			end
			mem64[stack + frame.upd_lb] = t0
			s_i += 1
			goto .qb_band_loop

			.qb_done:
		end
		ret
	end

// _anti_collapse(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
// RFC 6716 §4.3.5: inject low-level noise into collapsed short blocks on transient frames and renormalize.
_anti_collapse:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_scr @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_c @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(end_b: u64, lm: u64, nch: u64, short_b: u64, bin_s: u64, bin_n: u64, k_blk: u64, j_idx: u64, spec_c: u64, r_val: u64, sum_sq: u64, inv_n: u64, did_col: u64), align 16
			s_dec = a0
			s_scr = mem64[s_dec + CeltDecoder.scratch]
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_LM]
			mem64[stack + frame.lm] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0
			t0 = mem32[s_ctx + _CTX_SHORT_BLOCKS]
			mem64[stack + frame.short_b] = t0
			if t0 <=u 1 then
				goto .ac_done
			end

			s_i = mem32[s_ctx + _CTX_START]
			.ac_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .ac_done
			end
			addr.near @t0, _ebands
			a0 = mem8[t0 + s_i]
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_s] = res

			addr.near @t0, _ebands
			a1 = s_i
			a1 += 1
			a0 = mem8[t0 + a1]
			t1 = mem8[t0 + s_i]
			a0 -= t1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_n] = res

			s_c = 0
			.ac_ch_loop:
			t0 = mem64[stack + frame.nch]
			if s_c >=u t0 then
				s_i += 1
				goto .ac_band_loop
			end

			movi @t0, _OFF_SPEC
			t0 += s_scr
			if s_c ~= 0 then
				movi @t1, 7680
				t0 += t1
			end
			t1 = mem64[stack + frame.bin_s]
			t1 <<= 3
			t0 += t1
			mem64[stack + frame.spec_c] = t0

			// thresh = 0.5 * exp2(-0.125 * depth), depth = ((1 + pulses[i]) / N0) >> LM
			// sqrt_1 = 1.0 / sqrt(bin_n)
			addr.near @t0, _ebands
			a1 = s_i
			a1 += 1
			a0 = mem8[t0 + a1]
			t1 = mem8[t0 + s_i]
			a0 -= t1
			a1 := a0
			movi @t0, _OFF_PULSES
			t0 += s_scr
			a0 = mem32[t0 + s_i * 4]
			a0 = sext32(a0)
			if a0 <s 0 then
				a0 = 0
			end
			a0 += 1
			invoke _udiv64
			a0 := res
			a1 = mem64[stack + frame.lm]
			invoke _shr64
			a0 := res
			invoke fb.from_i64
			a0 := res
			movi @a1, 0xBFC0000000000000
			invoke fb.mul
			a0 := res
			invoke fb.exp2
			a0 := res
			movi @a1, _F64_HALF
			invoke fb.mul
			mem64[stack + frame.inv_n] = res

			// Ediff = max(0, cur_e[c][i] - min(old_log_e[c][i], old_log_e2[c][i]))
			t0 = s_c
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			a0 = s_scr
			a0 += _OFF_OLD_LOG_E
			a0 = mem64[a0 + t0 * 8]
			a1 = s_scr
			a1 += _OFF_OLD_LOG_E2
			a1 = mem64[a1 + t0 * 8]
			invoke fb.min
			a1 := res
			movi @t1, _OFF_CUR_E
			t1 += s_scr
			t0 = s_c
			a0 = _NUM_BANDS
			t0 *= a0
			t0 += s_i
			a0 = mem64[t1 + t0 * 8]
			invoke fb.sub
			a0 := res
			a1 = 0
			invoke fb.max
			// r = 2.0 * exp2(-Ediff); if LM == 3: r *= sqrt(2); r = min(thresh, r) / sqrt(bin_n)
			a0 := res
			invoke fb.neg
			a0 := res
			invoke fb.exp2
			a0 := res
			movi @a1, _F64_TWO
			invoke fb.mul
			t0 = mem64[stack + frame.lm]
			if t0 == 3 then
				a0 := res
				movi @a1, 0x3FF6A09E667F3BCD
				invoke fb.mul
			end
			a0 := res
			a1 = mem64[stack + frame.inv_n]
			invoke fb.min
			mem64[stack + frame.r_val] = res
			a0 = mem64[stack + frame.bin_n]
			invoke fb.from_i64
			a0 := res
			invoke fb.sqrt
			a1 := res
			a0 = mem64[stack + frame.r_val]
			invoke fb.div
			mem64[stack + frame.r_val] = res

			t0 = 0
			mem64[stack + frame.did_col] = t0
			mem64[stack + frame.k_blk] = t0
			.ac_blk_loop:
			t0 = mem64[stack + frame.k_blk]
			t1 = mem64[stack + frame.short_b]
			if t0 >=u t1 then
				goto .ac_renorm
			end
			// Check collapse_masks[i * nch + c] & (1 << k_blk)
			a0 = 1
			a1 = t0
			invoke _shl64
			t1 = res
			a0 = s_i
			a1 = mem64[stack + frame.nch]
			a0 *= a1
			a0 += s_c
			movi @a1, _OFF_COLLAPSE
			a1 += s_scr
			a2 = mem8[a1 + a0]
			a2 &= t1
			if a2 == 0 then
				a0 = 1
				mem64[stack + frame.did_col] = a0
				t0 = mem64[stack + frame.k_blk]
				mem64[stack + frame.j_idx] = t0
				.ac_inj_loop:
				t0 = mem64[stack + frame.j_idx]
				t1 = mem64[stack + frame.bin_n]
				if t0 >=u t1 then
					goto .ac_next_blk
				end
				a0 = s_dec
				invoke _rng_next
				t1 = res
				a0 = mem64[stack + frame.r_val]
				t1 &= 0x8000
				if t1 == 0 then
					invoke fb.neg
					a0 := res
				end
				t0 = mem64[stack + frame.j_idx]
				t1 = mem64[stack + frame.spec_c]
				mem64[t1 + t0 * 8] = a0
				t1 = mem64[stack + frame.short_b]
				t0 += t1
				mem64[stack + frame.j_idx] = t0
				goto .ac_inj_loop
			end
			.ac_next_blk:
			t0 = mem64[stack + frame.k_blk]
			t0 += 1
			mem64[stack + frame.k_blk] = t0
			goto .ac_blk_loop

			.ac_renorm:
			t0 = mem64[stack + frame.did_col]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.sum_sq] = t0
				mem64[stack + frame.j_idx] = t0
				.ac_n1:
				t0 = mem64[stack + frame.j_idx]
				t1 = mem64[stack + frame.bin_n]
				if t0 >=u t1 then
					goto .ac_n1_done
				end
				t1 = mem64[stack + frame.spec_c]
				a0 = mem64[t1 + t0 * 8]
				a1 = a0
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.sum_sq]
				invoke fb.add
				mem64[stack + frame.sum_sq] = res
				t0 = mem64[stack + frame.j_idx]
				t0 += 1
				mem64[stack + frame.j_idx] = t0
				goto .ac_n1
				.ac_n1_done:
				a0 = mem64[stack + frame.sum_sq]
				invoke fb.sqrt
				if res ~= 0 then
					a1 := res
					movi @a0, _F64_ONE
					invoke fb.div
					mem64[stack + frame.inv_n] = res
					t0 = 0
					mem64[stack + frame.j_idx] = t0
					.ac_n2:
					t0 = mem64[stack + frame.j_idx]
					t1 = mem64[stack + frame.bin_n]
					if t0 >=u t1 then
						goto .ac_ch_next
					end
					t1 = mem64[stack + frame.spec_c]
					a0 = mem64[t1 + t0 * 8]
					a1 = mem64[stack + frame.inv_n]
					invoke fb.mul
					t0 = mem64[stack + frame.j_idx]
					t1 = mem64[stack + frame.spec_c]
					mem64[t1 + t0 * 8] = res
					t0 += 1
					mem64[stack + frame.j_idx] = t0
					goto .ac_n2
				end
			end

			.ac_ch_next:
			s_c += 1
			goto .ac_ch_loop

			.ac_done:
		end
		ret
	end

// _denormalise_bands(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
// Multiplies unit-norm band bins by 2^(cur_e[ch][i] + eMeans[i]/16) and updates persistent energies.
_denormalise_bands:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_scr @ abi.s0, s_ctx @ abi.s1, s_i @ abi.s2, s_j @ abi.s3, s_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(end_b: u64, lm: u64, nch: u64, bin_s: u64, bin_n: u64, spec0: u64, spec1: u64, emean: u64, gain: u64), align 16
			s_scr = mem64[a0 + CeltDecoder.scratch]
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_LM]
			mem64[stack + frame.lm] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0

			movi @t0, _OFF_SPEC
			t0 += s_scr
			mem64[stack + frame.spec0] = t0
			movi @t1, 7680
			t0 += t1
			mem64[stack + frame.spec1] = t0

			s_i = mem32[s_ctx + _CTX_START]
			.dn_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .dn_done
			end

			// bin_s, bin_n
			addr.near @t0, _ebands
			a0 = mem8[t0 + s_i]
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_s] = res

			addr.near @t0, _ebands
			a1 = s_i
			a1 += 1
			a0 = mem8[t0 + a1]
			t1 = mem8[t0 + s_i]
			a0 -= t1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_n] = res

			// eMean = _emeans_q4[i] / 16.0
			addr.near @t0, _emeans_q4
			a0 = mem8[t0 + s_i]
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_INV_16
			invoke fb.mul
			mem64[stack + frame.emean] = res

			// Channel 0
			movi @t0, _OFF_CUR_E
			t0 += s_scr
			a0 = mem64[t0 + s_i * 8]
			mem64[s_scr + s_i * 8] = a0
			t1 = s_scr
			t1 += _OFF_OLD_LOG_E
			a1 = mem64[t1 + s_i * 8]
			mem64[t1 + s_i * 8] = a0
			t1 = s_scr
			t1 += _OFF_OLD_LOG_E2
			mem64[t1 + s_i * 8] = a1

			a1 = mem64[stack + frame.emean]
			invoke fb.add
			a0 := res
			movi @a1, _F64_POS_15_5
			invoke fb.min
			a0 := res
			invoke fb.exp2
			mem64[stack + frame.gain] = res

			s_j = 0
			.dn_ch0_loop:
			t0 = mem64[stack + frame.bin_n]
			if s_j >=u t0 then
				goto .dn_ch1
			end
			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec0]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.gain]
			invoke fb.mul
			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec0]
			mem64[t1 + t0 * 8] = res
			s_j += 1
			goto .dn_ch0_loop

			.dn_ch1:
			t0 = mem64[stack + frame.nch]
			if t0 == 2 then
				movi @t0, _OFF_CUR_E
				t0 += s_scr
				s_tmp = s_i
				s_tmp += _NUM_BANDS
				a0 = mem64[t0 + s_tmp * 8]
				mem64[s_scr + s_tmp * 8] = a0
				t1 = s_scr
				t1 += _OFF_OLD_LOG_E
				a1 = mem64[t1 + s_tmp * 8]
				mem64[t1 + s_tmp * 8] = a0
				t1 = s_scr
				t1 += _OFF_OLD_LOG_E2
				mem64[t1 + s_tmp * 8] = a1

				a1 = mem64[stack + frame.emean]
				invoke fb.add
				a0 := res
				movi @a1, _F64_POS_15_5
				invoke fb.min
				a0 := res
				invoke fb.exp2
				mem64[stack + frame.gain] = res

				s_j = 0
				.dn_ch1_loop:
				t0 = mem64[stack + frame.bin_n]
				if s_j >=u t0 then
					goto .dn_next
				end
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec1]
				a0 = mem64[t1 + t0 * 8]
				a1 = mem64[stack + frame.gain]
				invoke fb.mul
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec1]
				mem64[t1 + t0 * 8] = res
				s_j += 1
				goto .dn_ch1_loop
			end

			.dn_next:
			s_i += 1
			goto .dn_band_loop

			.dn_done:
		end
		ret
	end

// ============================================================================
// Stage 5: Exact Fast CELT IMDCT via 15 * 2^k Complex IFFT (N = 120, 240, 480, 960)
// ============================================================================

// _imdct_block(scratch: *u8, spec_ptr: *const u64, out_ptr: *u64, n_bins: u64)
// Computes exact CELT IMDCT y[n] = sum_{k=0}^{N-1} X[k] * cos((pi/N)*(n + 0.5 + N/2)*(k + 0.5))
// and writes the central (N + 120) samples y[N/2 - 60 .. 3N/2 + 59] to out_ptr[0..N+119].
_imdct_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_scr @ abi.s0, s_zr @ abi.s1, s_zi @ abi.s2, s_i @ abi.s3, s_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(spec_p: u64, out_p: u64, n_v: u64, m_v: u64, l_v: u64, yr_p: u64, yi_p: u64, pi_n: u64, pre_k: u64, ang: u64, cs: u64, sn: u64, x_re: u64, x_im: u64, acc_r: u64, acc_i: u64, r_idx: u64, s_idx: u64, p_idx: u64, len_v: u64, half_v: u64, wlen_r: u64, wlen_i: u64, w_r: u64, w_i: u64, u_r: u64, u_i: u64, v_r: u64, v_i: u64, start_y: u64, end_y: u64), align 16
			s_scr = a0
			mem64[stack + frame.spec_p] = a1
			mem64[stack + frame.out_p] = a2
			mem64[stack + frame.n_v] = a3

			// M = N / 2, L = M / 15
			t0 = a3
			t0 >>= 1
			mem64[stack + frame.m_v] = t0
			a0 = t0
			a1 = 15
			invoke _udiv64
			mem64[stack + frame.l_v] = res

			movi @t0, _OFF_FFT_Z_RE
			s_zr = s_scr
			s_zr += t0
			movi @t0, _OFF_FFT_Z_IM
			s_zi = s_scr
			s_zi += t0
			movi @t0, _OFF_FFT_Y_RE
			t0 += s_scr
			mem64[stack + frame.yr_p] = t0
			movi @t0, _OFF_FFT_Y_IM
			t0 += s_scr
			mem64[stack + frame.yi_p] = t0

			// pi_n = pi / N
			a0 = mem64[stack + frame.n_v]
			invoke fb.from_i64
			a1 := res
			movi @a0, fb.PI
			invoke fb.div
			mem64[stack + frame.pi_n] = res

			// pre_k = (pi / N) * (N + 1)
			a0 = mem64[stack + frame.n_v]
			a0 += 1
			invoke fb.from_i64
			a0 := res
			a1 = mem64[stack + frame.pi_n]
			invoke fb.mul
			mem64[stack + frame.pre_k] = res

			// ---- Step 1: Pre-twiddle Z[m] = (X[2m] - i*X[N-1-2m]) * exp(i * pre_k * (m + 0.25)) ----
			s_i = 0
			.imdct_pre_loop:
			t0 = mem64[stack + frame.m_v]
			if s_i >=u t0 then
				goto .imdct_dft15
			end
			a0 = s_i
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_QUARTER
			invoke fb.add
			a0 := res
			a1 = mem64[stack + frame.pre_k]
			invoke fb.mul
			mem64[stack + frame.ang] = res

			a0 := res
			invoke fb.cos
			mem64[stack + frame.cs] = res
			a0 = mem64[stack + frame.ang]
			invoke fb.sin
			mem64[stack + frame.sn] = res

			// x_re = X[2*m], x_im = -X[N - 1 - 2*m]
			t0 = mem64[stack + frame.spec_p]
			t1 = s_i
			t1 <<= 1
			a0 = mem64[t0 + t1 * 8]
			mem64[stack + frame.x_re] = a0

			a1 = mem64[stack + frame.n_v]
			a1 -= 1
			a1 -= t1
			a0 = mem64[t0 + a1 * 8]
			invoke fb.neg
			mem64[stack + frame.x_im] = res

			// Z_re = x_re * cs - x_im * sn
			a0 = mem64[stack + frame.x_re]
			a1 = mem64[stack + frame.cs]
			invoke fb.mul
			mem64[stack + frame.u_r] = res
			a0 = mem64[stack + frame.x_im]
			a1 = mem64[stack + frame.sn]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.u_r]
			invoke fb.sub
			mem64[s_zr + s_i * 8] = res

			// Z_im = x_re * sn + x_im * cs
			a0 = mem64[stack + frame.x_re]
			a1 = mem64[stack + frame.sn]
			invoke fb.mul
			mem64[stack + frame.u_r] = res
			a0 = mem64[stack + frame.x_im]
			a1 = mem64[stack + frame.cs]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.u_r]
			invoke fb.add
			mem64[s_zi + s_i * 8] = res

			s_i += 1
			goto .imdct_pre_loop

			// ---- Step 2: L independent 15-point IFFTs + inter-stage twiddle exp(+2i*pi*r*s/M) ----
			.imdct_dft15:
			// Store Y[r * L + s] into yr_p / yi_p
			t0 = 0
			mem64[stack + frame.s_idx] = t0
			.dft15_s_loop:
			t0 = mem64[stack + frame.s_idx]
			t1 = mem64[stack + frame.l_v]
			if t0 >=u t1 then
				goto .imdct_radix2
			end

			t0 = 0
			mem64[stack + frame.r_idx] = t0
			.dft15_r_loop:
			t0 = mem64[stack + frame.r_idx]
			if t0 >=u 15 then
				goto .dft15_next_s
			end

			t0 = 0
			mem64[stack + frame.acc_r] = t0
			mem64[stack + frame.acc_i] = t0
			mem64[stack + frame.p_idx] = t0

			.dft15_p_loop:
			t0 = mem64[stack + frame.p_idx]
			if t0 >=u 15 then
				goto .dft15_twiddle
			end

			// idx_z = p * L + s
			t1 = mem64[stack + frame.l_v]
			s_i = t0
			s_i *= t1
			t1 = mem64[stack + frame.s_idx]
			s_i += t1

			// tw_idx = (r * p) % 15
			a0 = mem64[stack + frame.r_idx]
			a0 *= t0
			a1 = 15
			invoke _umod64
			s_j = res

			addr.near @t0, _dft15_cos
			a0 = mem64[t0 + s_j * 8]
			mem64[stack + frame.cs] = a0
			addr.near @t0, _dft15_sin
			a0 = mem64[t0 + s_j * 8]
			mem64[stack + frame.sn] = a0

			// acc_r += Z_re * cs - Z_im * sn
			a0 = mem64[s_zr + s_i * 8]
			a1 = mem64[stack + frame.cs]
			invoke fb.mul
			mem64[stack + frame.u_r] = res
			a0 = mem64[s_zi + s_i * 8]
			a1 = mem64[stack + frame.sn]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.u_r]
			invoke fb.sub
			a1 := res
			a0 = mem64[stack + frame.acc_r]
			invoke fb.add
			mem64[stack + frame.acc_r] = res

			// acc_i += Z_re * sn + Z_im * cs
			a0 = mem64[s_zr + s_i * 8]
			a1 = mem64[stack + frame.sn]
			invoke fb.mul
			mem64[stack + frame.u_r] = res
			a0 = mem64[s_zi + s_i * 8]
			a1 = mem64[stack + frame.cs]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.u_r]
			invoke fb.add
			a1 := res
			a0 = mem64[stack + frame.acc_i]
			invoke fb.add
			mem64[stack + frame.acc_i] = res

			t0 = mem64[stack + frame.p_idx]
			t0 += 1
			mem64[stack + frame.p_idx] = t0
			goto .dft15_p_loop

			.dft15_twiddle:
			// Multiply (acc_r, acc_i) by exp(+i * (2*pi/M) * r * s) = exp(+i * 4 * pi_n * r * s)
			// Note: 2*pi/M = 4*pi/N = 4 * pi_n
			t0 = mem64[stack + frame.r_idx]
			t1 = mem64[stack + frame.s_idx]
			a0 = t0
			a0 *= t1
			if a0 ~= 0 then
				a0 <<= 2
				invoke fb.from_i64
				a0 := res
				a1 = mem64[stack + frame.pi_n]
				invoke fb.mul
				mem64[stack + frame.ang] = res
				a0 := res
				invoke fb.cos
				mem64[stack + frame.cs] = res
				a0 = mem64[stack + frame.ang]
				invoke fb.sin
				mem64[stack + frame.sn] = res

				a0 = mem64[stack + frame.acc_r]
				a1 = mem64[stack + frame.cs]
				invoke fb.mul
				mem64[stack + frame.u_r] = res
				a0 = mem64[stack + frame.acc_i]
				a1 = mem64[stack + frame.sn]
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.u_r]
				invoke fb.sub
				mem64[stack + frame.v_r] = res

				a0 = mem64[stack + frame.acc_r]
				a1 = mem64[stack + frame.sn]
				invoke fb.mul
				mem64[stack + frame.u_r] = res
				a0 = mem64[stack + frame.acc_i]
				a1 = mem64[stack + frame.cs]
				invoke fb.mul
				a1 := res
				a0 = mem64[stack + frame.u_r]
				invoke fb.add
				mem64[stack + frame.v_i] = res
			else
				t0 = mem64[stack + frame.acc_r]
				mem64[stack + frame.v_r] = t0
				t0 = mem64[stack + frame.acc_i]
				mem64[stack + frame.v_i] = t0
			end

			// Store Y[r * L + s]
			t0 = mem64[stack + frame.r_idx]
			t1 = mem64[stack + frame.l_v]
			s_i = t0
			s_i *= t1
			t1 = mem64[stack + frame.s_idx]
			s_i += t1
			t0 = mem64[stack + frame.yr_p]
			t1 = mem64[stack + frame.v_r]
			mem64[t0 + s_i * 8] = t1
			t0 = mem64[stack + frame.yi_p]
			t1 = mem64[stack + frame.v_i]
			mem64[t0 + s_i * 8] = t1

			t0 = mem64[stack + frame.r_idx]
			t0 += 1
			mem64[stack + frame.r_idx] = t0
			goto .dft15_r_loop

			.dft15_next_s:
			t0 = mem64[stack + frame.s_idx]
			t0 += 1
			mem64[stack + frame.s_idx] = t0
			goto .dft15_s_loop

			// ---- Step 3: 15 independent radix-2 IFFTs of size L (in-place on Y[r*L .. r*L+L-1]) ----
			.imdct_radix2:
			t0 = 0
			mem64[stack + frame.r_idx] = t0
			.r2_row_loop:
			t0 = mem64[stack + frame.r_idx]
			if t0 >=u 15 then
				goto .imdct_post
			end

			// Row base pointers in yr_p / yi_p -> reuse x_re / x_im as row_re / row_im
			t1 = mem64[stack + frame.l_v]
			t0 *= t1
			t0 <<= 3
			a0 = mem64[stack + frame.yr_p]
			a0 += t0
			mem64[stack + frame.x_re] = a0
			a0 = mem64[stack + frame.yi_p]
			a0 += t0
			mem64[stack + frame.x_im] = a0

			// Bit-reversal permutation on length L
			s_j = 0
			s_i = 1
			.r2_bitrev:
			t0 = mem64[stack + frame.l_v]
			if s_i >=u t0 then
				goto .r2_bfly
			end
			t1 = t0
			t1 >>= 1
			.r2_br_while:
			a0 = s_j
			a0 &= t1
			if a0 == 0 then
				goto .r2_br_end
			end
			s_j ^= t1
			t1 >>= 1
			goto .r2_br_while
			.r2_br_end:
			s_j ^= t1
			if s_i <u s_j then
				a0 = mem64[stack + frame.x_re]
				t0 = mem64[a0 + s_i * 8]
				t1 = mem64[a0 + s_j * 8]
				mem64[a0 + s_i * 8] = t1
				mem64[a0 + s_j * 8] = t0
				a0 = mem64[stack + frame.x_im]
				t0 = mem64[a0 + s_i * 8]
				t1 = mem64[a0 + s_j * 8]
				mem64[a0 + s_i * 8] = t1
				mem64[a0 + s_j * 8] = t0
			end
			s_i += 1
			goto .r2_bitrev

			// Cooley-Tukey butterflies for len_v = 2, 4, ..., L
			.r2_bfly:
			t0 = 2
			mem64[stack + frame.len_v] = t0
			.r2_len_loop:
			t0 = mem64[stack + frame.len_v]
			t1 = mem64[stack + frame.l_v]
			if t0 >u t1 then
				goto .r2_scatter
			end
			t1 = t0
			t1 >>= 1
			mem64[stack + frame.half_v] = t1

			// wlen = exp(+2i*pi / len_v)
			a0 = t0
			invoke fb.from_i64
			a1 := res
			movi @a0, fb.TAU
			invoke fb.div
			mem64[stack + frame.ang] = res
			a0 := res
			invoke fb.cos
			mem64[stack + frame.wlen_r] = res
			a0 = mem64[stack + frame.ang]
			invoke fb.sin
			mem64[stack + frame.wlen_i] = res

			s_i = 0
			.r2_blk_loop:
			t0 = mem64[stack + frame.l_v]
			if s_i >=u t0 then
				goto .r2_next_len
			end
			movi @t0, _F64_ONE
			mem64[stack + frame.w_r] = t0
			t0 = 0
			mem64[stack + frame.w_i] = t0

			s_j = 0
			.r2_k_loop:
			t0 = mem64[stack + frame.half_v]
			if s_j >=u t0 then
				goto .r2_next_blk
			end
			// idx0 = s_i + s_j, idx1 = idx0 + half_v
			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.x_re]
			a0 = mem64[t1 + t0 * 8]
			mem64[stack + frame.u_r] = a0
			t1 = mem64[stack + frame.x_im]
			a0 = mem64[t1 + t0 * 8]
			mem64[stack + frame.u_i] = a0

			t1 = mem64[stack + frame.half_v]
			t0 += t1
			// v = buf[idx1] * w
			t1 = mem64[stack + frame.x_re]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.w_r]
			invoke fb.mul
			mem64[stack + frame.acc_r] = res
			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.half_v]
			t0 += t1
			t1 = mem64[stack + frame.x_im]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.w_i]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.acc_r]
			invoke fb.sub
			mem64[stack + frame.v_r] = res

			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.half_v]
			t0 += t1
			t1 = mem64[stack + frame.x_re]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.w_i]
			invoke fb.mul
			mem64[stack + frame.acc_r] = res
			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.half_v]
			t0 += t1
			t1 = mem64[stack + frame.x_im]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.w_r]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.acc_r]
			invoke fb.add
			mem64[stack + frame.v_i] = res

			// buf[idx0] = u + v, buf[idx1] = u - v
			a0 = mem64[stack + frame.u_r]
			a1 = mem64[stack + frame.v_r]
			invoke fb.add
			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.x_re]
			mem64[t1 + t0 * 8] = res

			a0 = mem64[stack + frame.u_i]
			a1 = mem64[stack + frame.v_i]
			invoke fb.add
			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.x_im]
			mem64[t1 + t0 * 8] = res

			a0 = mem64[stack + frame.u_r]
			a1 = mem64[stack + frame.v_r]
			invoke fb.sub
			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.half_v]
			t0 += t1
			t1 = mem64[stack + frame.x_re]
			mem64[t1 + t0 * 8] = res

			a0 = mem64[stack + frame.u_i]
			a1 = mem64[stack + frame.v_i]
			invoke fb.sub
			t0 = s_i
			t0 += s_j
			t1 = mem64[stack + frame.half_v]
			t0 += t1
			t1 = mem64[stack + frame.x_im]
			mem64[t1 + t0 * 8] = res

			// w *= wlen
			a0 = mem64[stack + frame.w_r]
			a1 = mem64[stack + frame.wlen_r]
			invoke fb.mul
			mem64[stack + frame.acc_r] = res
			a0 = mem64[stack + frame.w_i]
			a1 = mem64[stack + frame.wlen_i]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.acc_r]
			invoke fb.sub
			mem64[stack + frame.acc_i] = res

			a0 = mem64[stack + frame.w_r]
			a1 = mem64[stack + frame.wlen_i]
			invoke fb.mul
			mem64[stack + frame.acc_r] = res
			a0 = mem64[stack + frame.w_i]
			a1 = mem64[stack + frame.wlen_r]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.acc_r]
			invoke fb.add
			mem64[stack + frame.w_i] = res
			t0 = mem64[stack + frame.acc_i]
			mem64[stack + frame.w_r] = t0

			s_j += 1
			goto .r2_k_loop

			.r2_next_blk:
			t0 = mem64[stack + frame.len_v]
			s_i += t0
			goto .r2_blk_loop

			.r2_next_len:
			t0 = mem64[stack + frame.len_v]
			t0 <<= 1
			mem64[stack + frame.len_v] = t0
			goto .r2_len_loop

			// Scatter row r to W[q * 15 + r] in s_zr / s_zi
			.r2_scatter:
			s_i = 0
			.r2_scat_loop:
			t0 = mem64[stack + frame.l_v]
			if s_i >=u t0 then
				goto .r2_scat_done
			end
			t0 = s_i
			t1 = 15
			t0 *= t1
			t1 = mem64[stack + frame.r_idx]
			t0 += t1
			a0 = mem64[stack + frame.x_re]
			a1 = mem64[a0 + s_i * 8]
			mem64[s_zr + t0 * 8] = a1
			a0 = mem64[stack + frame.x_im]
			a1 = mem64[a0 + s_i * 8]
			mem64[s_zi + t0 * 8] = a1
			s_i += 1
			goto .r2_scat_loop
			.r2_scat_done:

			t0 = mem64[stack + frame.r_idx]
			t0 += 1
			mem64[stack + frame.r_idx] = t0
			goto .r2_row_loop

			// ---- Step 4: Post-twiddle & write central N+120 samples y[N/2-60 .. 3N/2+59] ----
			.imdct_post:
			// start_y = N/2 - 60, end_y = 3*N/2 + 60
			t0 = mem64[stack + frame.m_v]
			t0 -= 60
			mem64[stack + frame.start_y] = t0
			t1 = mem64[stack + frame.n_v]
			t1 += 120
			t0 += t1
			mem64[stack + frame.end_y] = t0

			s_i = 0
			.imdct_post_loop:
			t0 = mem64[stack + frame.m_v]
			if s_i >=u t0 then
				goto .imdct_done
			end

			// U[j] = W[j] * exp(+i * (pi/N) * j)
			a0 = s_i
			invoke fb.from_i64
			a0 := res
			a1 = mem64[stack + frame.pi_n]
			invoke fb.mul
			mem64[stack + frame.ang] = res
			a0 := res
			invoke fb.cos
			mem64[stack + frame.cs] = res
			a0 = mem64[stack + frame.ang]
			invoke fb.sin
			mem64[stack + frame.sn] = res

			// u_r = W_re * cs - W_im * sn
			a0 = mem64[s_zr + s_i * 8]
			a1 = mem64[stack + frame.cs]
			invoke fb.mul
			mem64[stack + frame.acc_r] = res
			a0 = mem64[s_zi + s_i * 8]
			a1 = mem64[stack + frame.sn]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.acc_r]
			invoke fb.sub
			mem64[stack + frame.u_r] = res

			// u_i = W_re * sn + W_im * cs
			a0 = mem64[s_zr + s_i * 8]
			a1 = mem64[stack + frame.sn]
			invoke fb.mul
			mem64[stack + frame.acc_r] = res
			a0 = mem64[s_zi + s_i * 8]
			a1 = mem64[stack + frame.cs]
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.acc_r]
			invoke fb.add
			mem64[stack + frame.u_i] = res

			// Store 4 symmetric samples if inside [start_y, end_y):
			// 1) y[2*j] = +u_r
			s_j = s_i
			s_j <<= 1
			t0 = mem64[stack + frame.start_y]
			t1 = mem64[stack + frame.end_y]
			if s_j >=u t0 then
				if s_j <u t1 then
					s_j -= t0
					a0 = mem64[stack + frame.out_p]
					a1 = mem64[stack + frame.u_r]
					mem64[a0 + s_j * 8] = a1
				end
			end

			// 2) y[N - 1 - 2*j] = -u_r
			a0 = mem64[stack + frame.u_r]
			invoke fb.neg
			mem64[stack + frame.v_r] = res
			s_j = mem64[stack + frame.n_v]
			s_j -= 1
			t0 = s_i
			t0 <<= 1
			s_j -= t0
			t0 = mem64[stack + frame.start_y]
			t1 = mem64[stack + frame.end_y]
			if s_j >=u t0 then
				if s_j <u t1 then
					s_j -= t0
					a0 = mem64[stack + frame.out_p]
					a1 = mem64[stack + frame.v_r]
					mem64[a0 + s_j * 8] = a1
				end
			end

			// 3) y[N + 2*j] = -u_i
			a0 = mem64[stack + frame.u_i]
			invoke fb.neg
			mem64[stack + frame.v_i] = res
			s_j = s_i
			s_j <<= 1
			t0 = mem64[stack + frame.n_v]
			s_j += t0
			t0 = mem64[stack + frame.start_y]
			t1 = mem64[stack + frame.end_y]
			if s_j >=u t0 then
				if s_j <u t1 then
					s_j -= t0
					a0 = mem64[stack + frame.out_p]
					a1 = mem64[stack + frame.v_i]
					mem64[a0 + s_j * 8] = a1
				end
			end

			// 4) y[2*N - 1 - 2*j] = -u_i
			s_j = mem64[stack + frame.n_v]
			s_j <<= 1
			s_j -= 1
			t0 = s_i
			t0 <<= 1
			s_j -= t0
			t0 = mem64[stack + frame.start_y]
			t1 = mem64[stack + frame.end_y]
			if s_j >=u t0 then
				if s_j <u t1 then
					s_j -= t0
					a0 = mem64[stack + frame.out_p]
					a1 = mem64[stack + frame.v_i]
					mem64[a0 + s_j * 8] = a1
				end
			end

			s_i += 1
			goto .imdct_post_loop

			.imdct_done:
		end
		ret
	end

// ============================================================================
// Stage 6: Overlap-Add, 3-Tap Comb Postfilter, De-Emphasis & Interleaved f32 Out
// ============================================================================

// _synthesize_and_output(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
_synthesize_and_output:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_scr @ abi.s1, s_ctx @ abi.s2, s_chan @ abi.s3, s_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_p: u64, fsize: u64, nch: u64, out_ch: u64, short_b: u64, win_p: u64, spec_c: u64, time_c: u64, ovl_c: u64, pf_c: u64, blk: u64, tmp_spec: u64, tmp_out: u64, pf_per: u64, pf_gain: u64, tap_p: u64, g0: u64, g1: u64, g2: u64, opf_per: u64, opf_gain: u64, og0: u64, og1: u64, og2: u64, acc: u64, acc_old: u64, fade_f: u64, pre_m: u64, k_idx: u64), align 16
			s_dec = a0
			s_scr = mem64[s_dec + CeltDecoder.scratch]
			t0 = mem64[a1 + CeltFrameDesc.dst_f32]
			mem64[stack + frame.dst_p] = t0
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_FRAME_SIZE]
			mem64[stack + frame.fsize] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0
			t0 = mem32[s_ctx + _CTX_OUT_CHANS]
			mem64[stack + frame.out_ch] = t0
			t0 = mem32[s_ctx + _CTX_SHORT_BLOCKS]
			mem64[stack + frame.short_b] = t0

			movi @t0, _OFF_WINDOW
			t0 += s_scr
			mem64[stack + frame.win_p] = t0

			// Postfilter params (current and previous for crossfade)
			t0 = mem32[s_ctx + _CTX_PF_PERIOD]
			mem64[stack + frame.pf_per] = t0
			t0 = mem64[s_ctx + _CTX_PF_GAIN]
			mem64[stack + frame.pf_gain] = t0
			t0 = mem32[s_ctx + _CTX_PF_TAPSET]
			if t0 >u 2 then
				t0 = 0
			end
			t1 = 24
			t0 *= t1
			addr.near @a0, _pf_taps
			a0 += t0
			mem64[stack + frame.tap_p] = a0
			t0 = mem64[a0]
			mem64[stack + frame.g0] = t0
			t0 = mem64[a0 + 8]
			mem64[stack + frame.g1] = t0
			t0 = mem64[a0 + 16]
			mem64[stack + frame.g2] = t0

			t0 = mem32[s_ctx + _CTX_PREV_PF_PER]
			mem64[stack + frame.opf_per] = t0
			t0 = mem64[s_ctx + _CTX_PREV_PF_GAIN]
			mem64[stack + frame.opf_gain] = t0
			t0 = mem32[s_ctx + _CTX_PREV_PF_TAP]
			if t0 >u 2 then
				t0 = 0
			end
			t1 = 24
			t0 *= t1
			addr.near @a0, _pf_taps
			a0 += t0
			t0 = mem64[a0]
			mem64[stack + frame.og0] = t0
			t0 = mem64[a0 + 8]
			mem64[stack + frame.og1] = t0
			t0 = mem64[a0 + 16]
			mem64[stack + frame.og2] = t0

			// ---- Per-channel IMDCT + Overlap-Add + Comb Postfilter + De-Emphasis ----
			s_chan = 0
			.syn_ch_loop:
			t0 = mem64[stack + frame.nch]
			if s_chan >=u t0 then
				goto .syn_interleave
			end

			// Channel buffer pointers
			movi @t0, _OFF_SPEC
			t0 += s_scr
			if s_chan ~= 0 then
				movi @t1, 7680
				t0 += t1
			end
			mem64[stack + frame.spec_c] = t0

			movi @t0, _OFF_TIME
			t0 += s_scr
			if s_chan ~= 0 then
				movi @t1, 8640
				t0 += t1
			end
			mem64[stack + frame.time_c] = t0

			movi @t0, _OFF_OVERLAP
			t0 += s_scr
			if s_chan ~= 0 then
				t0 += 960
			end
			mem64[stack + frame.ovl_c] = t0

			movi @t0, _OFF_PF_BUF
			t0 += s_scr
			if s_chan ~= 0 then
				movi @t1, 8192
				t0 += t1
			end
			mem64[stack + frame.pf_c] = t0

			// Long block vs Transient short blocks
			t0 = mem64[stack + frame.short_b]
			if t0 <=u 1 then
				// Single long block IMDCT of size frame_size -> time_c[0..frame_size+119]
				a0 = s_scr
				a1 = mem64[stack + frame.spec_c]
				a2 = mem64[stack + frame.time_c]
				a3 = mem64[stack + frame.fsize]
				invoke _imdct_block

				// Overlap-add first 120 samples: time_c[i] = time_c[i]*w[i] + ovl_c[i]
				s_i = 0
				while s_i <u _OVERLAP_LEN do
					t0 = mem64[stack + frame.time_c]
					a0 = mem64[t0 + s_i * 8]
					t1 = mem64[stack + frame.win_p]
					a1 = mem64[t1 + s_i * 8]
					invoke fb.mul
					a0 := res
					t1 = mem64[stack + frame.ovl_c]
					a1 = mem64[t1 + s_i * 8]
					invoke fb.add
					t0 = mem64[stack + frame.time_c]
					mem64[t0 + s_i * 8] = res
					s_i += 1
				end

				// Save tail 120 samples windowed by w[119-i] into ovl_c[0..119]
				// Sanitize non-finite IMDCT outputs to 0.0 so a corrupt frame cannot poison next frame's overlap state.
				s_i = 0
				while s_i <u _OVERLAP_LEN do
					t0 = mem64[stack + frame.fsize]
					t0 += s_i
					t1 = mem64[stack + frame.time_c]
					a0 = mem64[t1 + t0 * 8]
					t0 = 119
					t0 -= s_i
					t1 = mem64[stack + frame.win_p]
					a1 = mem64[t1 + t0 * 8]
					invoke fb.mul
					a2 = res
					a0 := res
					invoke fb.is_finite
					if res == 0 then
						a2 = 0
					end
					t1 = mem64[stack + frame.ovl_c]
					mem64[t1 + s_i * 8] = a2
					s_i += 1
				end
			else
				// Transient: M = short_b interleaved blocks of 120 bins each
				movi @t0, _OFF_CWRS_U
				t0 += s_scr
				mem64[stack + frame.tmp_spec] = t0

				t0 = 0
				mem64[stack + frame.blk] = t0
				.syn_short_loop:
				t0 = mem64[stack + frame.blk]
				t1 = mem64[stack + frame.short_b]
				if t0 >=u t1 then
					goto .syn_after_imdct
				end

				// Deinterleave spec_c[k * M + blk] -> tmp_spec[k] for k = 0..119
				s_i = 0
				while s_i <u 120 do
					a0 = s_i
					a1 = mem64[stack + frame.short_b]
					a0 *= a1
					t0 = mem64[stack + frame.blk]
					a0 += t0
					t0 = mem64[stack + frame.spec_c]
					a1 = mem64[t0 + a0 * 8]
					t1 = mem64[stack + frame.tmp_spec]
					mem64[t1 + s_i * 8] = a1
					s_i += 1
				end

				// Run 120-bin IMDCT into time_c + blk*120*8 (writes 240 samples)
				a0 = s_scr
				a1 = mem64[stack + frame.tmp_spec]
				a2 = mem64[stack + frame.blk]
				t0 = 960
				a2 *= t0
				t1 = mem64[stack + frame.time_c]
				a2 += t1
				mem64[stack + frame.tmp_out] = a2
				a3 = 120
				invoke _imdct_block

				// Overlap-add first 120 samples with ovl_c[0..119]
				s_i = 0
				while s_i <u _OVERLAP_LEN do
					t0 = mem64[stack + frame.tmp_out]
					a0 = mem64[t0 + s_i * 8]
					t1 = mem64[stack + frame.win_p]
					a1 = mem64[t1 + s_i * 8]
					invoke fb.mul
					a0 := res
					t1 = mem64[stack + frame.ovl_c]
					a1 = mem64[t1 + s_i * 8]
					invoke fb.add
					t0 = mem64[stack + frame.tmp_out]
					mem64[t0 + s_i * 8] = res
					s_i += 1
				end

				// Window tail 120 samples into ovl_c[0..119] (sanitize non-finite values to 0.0)
				s_i = 0
				while s_i <u _OVERLAP_LEN do
					t0 = mem64[stack + frame.tmp_out]
					t0 += 960
					a0 = mem64[t0 + s_i * 8]
					t0 = 119
					t0 -= s_i
					t1 = mem64[stack + frame.win_p]
					a1 = mem64[t1 + t0 * 8]
					invoke fb.mul
					a2 = res
					a0 := res
					invoke fb.is_finite
					if res == 0 then
						a2 = 0
					end
					t1 = mem64[stack + frame.ovl_c]
					mem64[t1 + s_i * 8] = a2
					s_i += 1
				end

				t0 = mem64[stack + frame.blk]
				t0 += 1
				mem64[stack + frame.blk] = t0
				goto .syn_short_loop
			end

			.syn_after_imdct:
			// ---- 3-Tap Comb Postfilter (RFC 6716 §4.3.7: forward IIR + w[i]^2 crossfade) ----
			t0 = mem64[stack + frame.pf_gain]
			t1 = mem64[stack + frame.opf_gain]
			t0 |= t1
			if t0 == 0 then
				goto .pf_update_hist
			end

			s_i = 0
			.pf_loop:
			t0 = mem64[stack + frame.fsize]
			if s_i >=u t0 then
				goto .pf_update_hist
			end

			t0 = 0
			mem64[stack + frame.acc] = t0
			mem64[stack + frame.acc_old] = t0

			// Current postfilter comb tap sum if pf_gain != 0 and 15 <= pf_per <= 1020
			t0 = mem64[stack + frame.pf_gain]
			t1 = mem64[stack + frame.pf_per]
			if t0 ~= 0 then
				if t1 >=u 15 then
					if t1 <=u 1020 then
						// tap0 = g0 * y[i - T]
						t0 = s_i
						if t0 >=u t1 then
							t0 -= t1
							a0 = mem64[stack + frame.time_c]
							a0 = mem64[a0 + t0 * 8]
						else
							t0 += _PF_BUF_LEN
							t0 -= t1
							a0 = mem64[stack + frame.pf_c]
							a0 = mem64[a0 + t0 * 8]
						end
						a1 = mem64[stack + frame.g0]
						invoke fb.mul
						mem64[stack + frame.acc] = res

						// tap1 = g1 * (y[i - T - 1] + y[i - T + 1])
						t0 = s_i
						t1 = mem64[stack + frame.pf_per]
						t1 += 1
						if t0 >=u t1 then
							t0 -= t1
							a0 = mem64[stack + frame.time_c]
							a0 = mem64[a0 + t0 * 8]
						else
							t0 += _PF_BUF_LEN
							t0 -= t1
							a0 = mem64[stack + frame.pf_c]
							a0 = mem64[a0 + t0 * 8]
						end
						mem64[stack + frame.k_idx] = a0

						t0 = s_i
						t0 += 1
						t1 = mem64[stack + frame.pf_per]
						if t0 >=u t1 then
							t0 -= t1
							a0 = mem64[stack + frame.time_c]
							a0 = mem64[a0 + t0 * 8]
						else
							t0 += _PF_BUF_LEN
							t0 -= t1
							a0 = mem64[stack + frame.pf_c]
							a0 = mem64[a0 + t0 * 8]
						end
						a1 = mem64[stack + frame.k_idx]
						invoke fb.add
						a0 := res
						a1 = mem64[stack + frame.g1]
						invoke fb.mul
						a1 := res
						a0 = mem64[stack + frame.acc]
						invoke fb.add
						mem64[stack + frame.acc] = res

						// tap2 = g2 * (y[i - T - 2] + y[i - T + 2]) if g2 != 0
						t0 = mem64[stack + frame.g2]
						if t0 ~= 0 then
							t0 = s_i
							t1 = mem64[stack + frame.pf_per]
							t1 += 2
							if t0 >=u t1 then
								t0 -= t1
								a0 = mem64[stack + frame.time_c]
								a0 = mem64[a0 + t0 * 8]
							else
								t0 += _PF_BUF_LEN
								t0 -= t1
								a0 = mem64[stack + frame.pf_c]
								a0 = mem64[a0 + t0 * 8]
							end
							mem64[stack + frame.k_idx] = a0

							t0 = s_i
							t0 += 2
							t1 = mem64[stack + frame.pf_per]
							if t0 >=u t1 then
								t0 -= t1
								a0 = mem64[stack + frame.time_c]
								a0 = mem64[a0 + t0 * 8]
							else
								t0 += _PF_BUF_LEN
								t0 -= t1
								a0 = mem64[stack + frame.pf_c]
								a0 = mem64[a0 + t0 * 8]
							end
							a1 = mem64[stack + frame.k_idx]
							invoke fb.add
							a0 := res
							a1 = mem64[stack + frame.g2]
							invoke fb.mul
							a1 := res
							a0 = mem64[stack + frame.acc]
							invoke fb.add
							mem64[stack + frame.acc] = res
						end

						a0 = mem64[stack + frame.acc]
						a1 = mem64[stack + frame.pf_gain]
						invoke fb.mul
						mem64[stack + frame.acc] = res
					end
				end
			end

			// RFC 6716 §4.3.7 / celt_decoder.c: 120-sample postfilter delay!
			// [0..119]: old filter only; [120..239]: crossfade old->new with w[s_i - 120]^2; [240..N-1]: new filter only.
			if s_i <u 240 then
				t0 = mem64[stack + frame.opf_gain]
				t1 = mem64[stack + frame.opf_per]
				if t0 ~= 0 then
					if t1 >=u 15 then
						if t1 <=u 1020 then
							t0 = s_i
							if t0 >=u t1 then
								t0 -= t1
								a0 = mem64[stack + frame.time_c]
								a0 = mem64[a0 + t0 * 8]
							else
								t0 += _PF_BUF_LEN
								t0 -= t1
								a0 = mem64[stack + frame.pf_c]
								a0 = mem64[a0 + t0 * 8]
							end
							a1 = mem64[stack + frame.og0]
							invoke fb.mul
							mem64[stack + frame.acc_old] = res

							t0 = s_i
							t1 = mem64[stack + frame.opf_per]
							t1 += 1
							if t0 >=u t1 then
								t0 -= t1
								a0 = mem64[stack + frame.time_c]
								a0 = mem64[a0 + t0 * 8]
							else
								t0 += _PF_BUF_LEN
								t0 -= t1
								a0 = mem64[stack + frame.pf_c]
								a0 = mem64[a0 + t0 * 8]
							end
							mem64[stack + frame.k_idx] = a0

							t0 = s_i
							t0 += 1
							t1 = mem64[stack + frame.opf_per]
							if t0 >=u t1 then
								t0 -= t1
								a0 = mem64[stack + frame.time_c]
								a0 = mem64[a0 + t0 * 8]
							else
								t0 += _PF_BUF_LEN
								t0 -= t1
								a0 = mem64[stack + frame.pf_c]
								a0 = mem64[a0 + t0 * 8]
							end
							a1 = mem64[stack + frame.k_idx]
							invoke fb.add
							a0 := res
							a1 = mem64[stack + frame.og1]
							invoke fb.mul
							a1 := res
							a0 = mem64[stack + frame.acc_old]
							invoke fb.add
							mem64[stack + frame.acc_old] = res

							t0 = mem64[stack + frame.og2]
							if t0 ~= 0 then
								t0 = s_i
								t1 = mem64[stack + frame.opf_per]
								t1 += 2
								if t0 >=u t1 then
									t0 -= t1
									a0 = mem64[stack + frame.time_c]
									a0 = mem64[a0 + t0 * 8]
								else
									t0 += _PF_BUF_LEN
									t0 -= t1
									a0 = mem64[stack + frame.pf_c]
									a0 = mem64[a0 + t0 * 8]
								end
								mem64[stack + frame.k_idx] = a0

								t0 = s_i
								t0 += 2
								t1 = mem64[stack + frame.opf_per]
								if t0 >=u t1 then
									t0 -= t1
									a0 = mem64[stack + frame.time_c]
									a0 = mem64[a0 + t0 * 8]
								else
									t0 += _PF_BUF_LEN
									t0 -= t1
									a0 = mem64[stack + frame.pf_c]
									a0 = mem64[a0 + t0 * 8]
								end
								a1 = mem64[stack + frame.k_idx]
								invoke fb.add
								a0 := res
								a1 = mem64[stack + frame.og2]
								invoke fb.mul
								a1 := res
								a0 = mem64[stack + frame.acc_old]
								invoke fb.add
								mem64[stack + frame.acc_old] = res
							end

							a0 = mem64[stack + frame.acc_old]
							a1 = mem64[stack + frame.opf_gain]
							invoke fb.mul
							mem64[stack + frame.acc_old] = res
						end
					end
				end

				if s_i <u _OVERLAP_LEN then
					t0 = mem64[stack + frame.acc_old]
					mem64[stack + frame.acc] = t0
				else
					// fade_f = w[s_i - 120]^2
					t1 = s_i
					t1 -= _OVERLAP_LEN
					t0 = mem64[stack + frame.win_p]
					a0 = mem64[t0 + t1 * 8]
					a1 = a0
					invoke fb.mul
					mem64[stack + frame.fade_f] = res
					// acc = fade_f * acc + (1.0 - fade_f) * acc_old
					a0 := res
					a1 = mem64[stack + frame.acc]
					invoke fb.mul
					mem64[stack + frame.acc] = res
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.fade_f]
					invoke fb.sub
					a0 := res
					a1 = mem64[stack + frame.acc_old]
					invoke fb.mul
					a1 := res
					a0 = mem64[stack + frame.acc]
					invoke fb.add
					mem64[stack + frame.acc] = res
				end
			end

			// time_c[s_i] += acc
			t0 = mem64[stack + frame.time_c]
			a0 = mem64[t0 + s_i * 8]
			a1 = mem64[stack + frame.acc]
			invoke fb.add
			t0 = mem64[stack + frame.time_c]
			mem64[t0 + s_i * 8] = res

			s_i += 1
			goto .pf_loop

			.pf_update_hist:
			// Update 1024-sample postfilter history buffer
			t0 = _PF_BUF_LEN
			t1 = mem64[stack + frame.fsize]
			t0 -= t1
			a0 = mem64[stack + frame.pf_c]
			s_i = 0
			while s_i <u t0 do
				a1 = s_i
				a1 += t1
				a2 = mem64[a0 + a1 * 8]
				mem64[a0 + s_i * 8] = a2
				s_i += 1
			end
			s_i = 0
			while s_i <u t1 do
				a2 = mem64[stack + frame.time_c]
				a3 = mem64[a2 + s_i * 8]
				movi @a1, _F64_EXP_MASK
				a2 = a3
				a2 &= a1
				if a2 == a1 then
					a3 = 0
				end
				a1 = t0
				a1 += s_i
				mem64[a0 + a1 * 8] = a3
				s_i += 1
			end

			// ---- De-Emphasis: y[n] = x[n]*(1/32768) + 0.85 * preemph_mem[chan] ----
			t0 = s_dec
			t0 += CeltDecoder.preemph_mem
			a0 = mem32[t0 + s_chan * 4]
			invoke fb.from_f32
			mem64[stack + frame.pre_m] = res

			s_i = 0
			.deemph_loop:
			t0 = mem64[stack + frame.fsize]
			if s_i >=u t0 then
				goto .deemph_done
			end
			t0 = mem64[stack + frame.time_c]
			a0 = mem64[t0 + s_i * 8]
			movi @a1, _F64_INV_32768
			invoke fb.mul
			mem64[stack + frame.acc] = res

			a0 = mem64[stack + frame.pre_m]
			movi @a1, _F64_PREEMPH
			invoke fb.mul
			a1 := res
			a0 = mem64[stack + frame.acc]
			invoke fb.add

			// Anti-denormal & NaN/Inf flush: flush subnormals (< _F64_DENORM_EXP) and NaN/Inf (== _F64_EXP_MASK) to 0.0
			movi @t0, _F64_EXP_MASK
			t0 &= res
			movi @t1, _F64_DENORM_EXP
			if t0 <u t1 then
				res = 0
			else
				movi @t1, _F64_EXP_MASK
				if t0 == t1 then
					res = 0
				end
			end

			mem64[stack + frame.pre_m] = res
			// Clamp output to [-1.0, 1.0] before storing to time_c
			a0 := res
			movi @a1, fb.NEG_ONE
			movi @a2, fb.ONE
			invoke fb.clamp
			t0 = mem64[stack + frame.time_c]
			mem64[t0 + s_i * 8] = res
			s_i += 1
			goto .deemph_loop

			.deemph_done:
			// Save preemph_mem[chan] as f32 bits
			a0 = mem64[stack + frame.pre_m]
			invoke fb.to_f32
			t0 = s_dec
			t0 += CeltDecoder.preemph_mem
			mem32[t0 + s_chan * 4] = res:32

			s_chan += 1
			goto .syn_ch_loop

			// ---- Interleaved f32 output to desc.dst_f32 ----
			.syn_interleave:
			movi @t0, _OFF_TIME
			t0 += s_scr
			mem64[stack + frame.time_c] = t0
			movi @t1, 8640
			t0 += t1
			mem64[stack + frame.ovl_c] = t0

			s_i = 0
			.syn_out_loop:
			t0 = mem64[stack + frame.fsize]
			if s_i >=u t0 then
				goto .syn_done
			end

			t0 = mem64[stack + frame.out_ch]
			t1 = mem64[stack + frame.nch]
			if t0 == 1 then
				if t1 == 1 then
					a0 = mem64[stack + frame.time_c]
					a0 = mem64[a0 + s_i * 8]
					invoke fb.to_f32
				else
					// Downmix stereo -> mono: 0.5 * (L + R)
					a0 = mem64[stack + frame.time_c]
					a0 = mem64[a0 + s_i * 8]
					a1 = mem64[stack + frame.ovl_c]
					a1 = mem64[a1 + s_i * 8]
					invoke fb.add
					a0 := res
					movi @a1, _F64_HALF
					invoke fb.mul
					a0 := res
					invoke fb.to_f32
				end
				a2 = mem64[stack + frame.dst_p]
				mem32[a2 + s_i * 4] = res:32
			else
				// out_channels == 2
				a0 = mem64[stack + frame.time_c]
				a0 = mem64[a0 + s_i * 8]
				invoke fb.to_f32
				a2 = s_i
				a2 <<= 3
				t0 = mem64[stack + frame.dst_p]
				a2 += t0
				mem32[a2] = res:32

				if t1 == 1 then
					mem32[a2 + 4] = res:32
				else
					a0 = mem64[stack + frame.ovl_c]
					a0 = mem64[a0 + s_i * 8]
					invoke fb.to_f32
					a2 = s_i
					a2 <<= 3
					t0 = mem64[stack + frame.dst_p]
					a2 += t0
					mem32[a2 + 4] = res:32
				end
			end

			s_i += 1
			goto .syn_out_loop

			.syn_done:
		end
		ret
	end

// ============================================================================
// Stage 7: Packet Loss Concealment (is_plc == 1)
// ============================================================================

// _decode_plc(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
_decode_plc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_scr @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_chan @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(desc_p: u64, end_b: u64, lm: u64, nch: u64, bin_s: u64, bin_n: u64, gain: u64, j_idx: u64, spec_c: u64), align 16
			s_dec = a0
			s_scr = mem64[s_dec + CeltDecoder.scratch]
			mem64[stack + frame.desc_p] = a1
			s_ctx = a2

			// Increment loss_count
			t0 = mem32[s_dec + CeltDecoder.loss_count]
			t0:32 += 1
			mem32[s_dec + CeltDecoder.loss_count] = t0:32

			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_LM]
			mem64[stack + frame.lm] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0

			// Decay postfilter gain by 0.75
			a0 = mem32[s_dec + CeltDecoder.postfilter_gain]
			invoke fb.from_f32
			a0 := res
			movi @a1, _F64_POS_0_75
			invoke fb.mul
			mem64[s_ctx + _CTX_PF_GAIN] = res
			a0 := res
			invoke fb.to_f32
			mem32[s_dec + CeltDecoder.postfilter_gain] = res:32
			t0 = mem32[s_dec + CeltDecoder.postfilter_period]
			mem32[s_ctx + _CTX_PF_PERIOD] = t0:32
			t0 = mem32[s_dec + CeltDecoder.postfilter_tapset]
			mem32[s_ctx + _CTX_PF_TAPSET] = t0:32

			// Zero spectrum X[0..1][0..959]
			movi @t0, _OFF_SPEC
			t0 += s_scr
			s_i = 0
			t1 = 0
			while s_i <u 1920 do
				mem64[t0 + s_i * 8] = t1
				s_i += 1
			end

			// Decay oldBandE by -1.5 per lost frame (floor -28.0) and fill bands with PRNG noise
			s_chan = 0
			.plc_ch_loop:
			t0 = mem64[stack + frame.nch]
			if s_chan >=u t0 then
				goto .plc_synth
			end

			movi @t0, _OFF_SPEC
			t0 += s_scr
			if s_chan ~= 0 then
				movi @t1, 7680
				t0 += t1
			end
			mem64[stack + frame.spec_c] = t0

			s_i = mem32[s_ctx + _CTX_START]
			.plc_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .plc_next_ch
			end

			// Decay oldBandE[chan * 21 + i] -= 1.5, clamp >= -28.0
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			a0 = mem64[s_scr + t0 * 8]
			movi @a1, _F64_NEG_1_5
			invoke fb.add
			a0 := res
			movi @a1, _F64_NEG_28
			invoke fb.max
			t0 = s_chan
			t1 = _NUM_BANDS
			t0 *= t1
			t0 += s_i
			mem64[s_scr + t0 * 8] = res

			// gain = exp2(min(15.5, oldBandE + eMeans[i]/16))
			mem64[stack + frame.gain] = res
			addr.near @t0, _emeans_q4
			a0 = mem8[t0 + s_i]
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_INV_16
			invoke fb.mul
			a0 := res
			a1 = mem64[stack + frame.gain]
			invoke fb.add
			a0 := res
			movi @a1, _F64_POS_15_5
			invoke fb.min
			a0 := res
			invoke fb.exp2
			mem64[stack + frame.gain] = res

			// bin_s, bin_n
			addr.near @t0, _ebands
			a0 = mem8[t0 + s_i]
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_s] = res

			addr.near @t0, _ebands
			a1 = s_i
			a1 += 1
			a0 = mem8[t0 + a1]
			t1 = mem8[t0 + s_i]
			a0 -= t1
			a1 = mem64[stack + frame.lm]
			invoke _shl64
			mem64[stack + frame.bin_n] = res

			// Unit-norm PRNG noise fill
			a0 = s_dec
			a1 = mem64[stack + frame.bin_s]
			a1 <<= 3
			t0 = mem64[stack + frame.spec_c]
			a1 += t0
			a2 = mem64[stack + frame.bin_n]
			invoke _noise_fill_unit

			// Scale by gain
			t0 = 0
			mem64[stack + frame.j_idx] = t0
			.plc_scale_loop:
			t0 = mem64[stack + frame.j_idx]
			t1 = mem64[stack + frame.bin_n]
			if t0 >=u t1 then
				goto .plc_scale_done
			end
			t1 = mem64[stack + frame.bin_s]
			t0 += t1
			t1 = mem64[stack + frame.spec_c]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.gain]
			invoke fb.mul
			t0 = mem64[stack + frame.bin_s]
			t1 = mem64[stack + frame.j_idx]
			t0 += t1
			t1 = mem64[stack + frame.spec_c]
			mem64[t1 + t0 * 8] = res
			t0 = mem64[stack + frame.j_idx]
			t0 += 1
			mem64[stack + frame.j_idx] = t0
			goto .plc_scale_loop
			.plc_scale_done:

			s_i += 1
			goto .plc_band_loop

			.plc_next_ch:
			s_chan += 1
			goto .plc_ch_loop

			.plc_synth:
			t0 = 1
			mem32[s_ctx + _CTX_SHORT_BLOCKS] = t0:32
			a0 = s_dec
			a1 = mem64[stack + frame.desc_p]
			a2 = s_ctx
			invoke _synthesize_and_output
		end
		ret
	end

// ============================================================================
// Public API: decode_frame(dec: *CeltDecoder, desc: *const CeltFrameDesc) -> i32
// ============================================================================

align 16
decode_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_desc @ abi.s1, s_ctx @ abi.s2, s_ec @ abi.s3, s_scr @ abi.s4

		// Validate inputs
		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0 = mem32[a0 + CeltDecoder.initialized]
		if t0 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0 = mem64[a1 + CeltFrameDesc.dst_f32]
		if t0 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lm: u64, fsize: u64, tot_bits: u64, oct: u64, pf_lo: u64), align 16
			s_dec = a0
			s_desc = a1
			s_scr = mem64[s_dec + CeltDecoder.scratch]
			movi @s_ctx, _OFF_FRAME_CTX
			s_ctx += s_scr

			// Validate frame_size -> LM in {0, 1, 2, 3}
			t0 = mem32[s_desc + CeltFrameDesc.frame_size]
			mem64[stack + frame.fsize] = t0
			match t0
				when 120 then
					t1 = 0
				when 240 then
					t1 = 1
				when 480 then
					t1 = 2
				when 960 then
					t1 = 3
				else
					res = at.Status.INVALID
					goto .df_ret
			end
			mem64[stack + frame.lm] = t1

			// Validate channels (1 or 2) and bands (start < end <= 21)
			t0 = mem32[s_desc + CeltFrameDesc.coded_channels]
			if t0 <u 1 then
				res = at.Status.INVALID
				goto .df_ret
			end
			if t0 >u 2 then
				res = at.Status.INVALID
				goto .df_ret
			end
			t0 = mem32[s_desc + CeltFrameDesc.out_channels]
			if t0 <u 1 then
				res = at.Status.INVALID
				goto .df_ret
			end
			if t0 >u 2 then
				res = at.Status.INVALID
				goto .df_ret
			end
			t0 = mem32[s_desc + CeltFrameDesc.start_band]
			t1 = mem32[s_desc + CeltFrameDesc.end_band]
			if t0 >=u t1 then
				res = at.Status.INVALID
				goto .df_ret
			end
			if t1 >u _NUM_BANDS then
				res = at.Status.INVALID
				goto .df_ret
			end

			// Populate common frame context fields
			t0 = mem64[stack + frame.lm]
			mem32[s_ctx + _CTX_LM] = t0:32
			t0 = mem64[stack + frame.fsize]
			mem32[s_ctx + _CTX_FRAME_SIZE] = t0:32
			t0 = mem32[s_desc + CeltFrameDesc.start_band]
			mem32[s_ctx + _CTX_START] = t0:32
			t0 = mem32[s_desc + CeltFrameDesc.end_band]
			mem32[s_ctx + _CTX_END] = t0:32
			t0 = mem32[s_desc + CeltFrameDesc.coded_channels]
			mem32[s_ctx + _CTX_CHANS] = t0:32
			t0 = mem32[s_desc + CeltFrameDesc.out_channels]
			mem32[s_ctx + _CTX_OUT_CHANS] = t0:32

			t0 = 0
			mem32[s_ctx + _CTX_SILENCE] = t0:32
			mem32[s_ctx + _CTX_TRANSIENT] = t0:32
			mem32[s_ctx + _CTX_INTRA] = t0:32
			mem32[s_ctx + _CTX_PF_PERIOD] = t0:32
			mem32[s_ctx + _CTX_PF_TAPSET] = t0:32
			mem64[s_ctx + _CTX_PF_GAIN] = t0
			t0 = 1
			mem32[s_ctx + _CTX_SHORT_BLOCKS] = t0:32

			// Check PLC flag
			t0 = mem32[s_desc + CeltFrameDesc.is_plc]
			if t0 ~= 0 then
				a0 = s_dec
				a1 = s_desc
				a2 = s_ctx
				invoke _decode_plc
				res = mem64[stack + frame.fsize]
				goto .df_ret
			end

			// Normal frame requires non-null ec
			s_ec = mem64[s_desc + CeltFrameDesc.ec]
			if s_ec == 0 then
				res = at.Status.INVALID
				goto .df_ret
			end

			// Reset loss_count on normal frame
			t0 = 0
			mem32[s_dec + CeltDecoder.loss_count] = t0:32

			// total_bits = ec.storage * 8 (guard against 32-bit overflow of storage << 3)
			t0 = mem32[s_ec + ec.EcDec.storage]
			movi @t1, 0x0FFFFFFF
			if t0 >u t1 then
				res = at.Status.CORRUPT
				goto .df_ret
			end
			t0 <<= 3
			mem64[stack + frame.tot_bits] = t0
			mem32[s_ctx + _CTX_TOTAL_BITS] = t0:32

			// ---- Header 1: Silence bit (RFC 6716 §4.3.1) ----
			a0 = s_ec
			invoke ec.tell
			t0 = mem64[stack + frame.tot_bits]
			if res <s t0 then
				a0 = s_ec
				a1 = 15
				invoke ec.dec_bit_logp
			else
				res = 1
			end
			mem32[s_ctx + _CTX_SILENCE] = res:32

			if res ~= 0 then
				// Silence frame: zero spectra, set energies to -28.0, run overlap-add + de-emphasis
				movi @t0, _OFF_SPEC
				t0 += s_scr
				t1 = 0
				a0 = 0
				while a0 <u 1920 do
					mem64[t0 + a0 * 8] = t1
					a0 += 1
				end
				movi @t0, _F64_NEG_28
				a0 = 0
				while a0 <u 42 do
					mem64[s_scr + a0 * 8] = t0
					a1 = s_scr
					a1 += _OFF_OLD_LOG_E
					mem64[a1 + a0 * 8] = t0
					a0 += 1
				end
				t0 = 0
				mem32[s_dec + CeltDecoder.postfilter_gain] = t0:32
				a0 = s_dec
				a1 = s_desc
				a2 = s_ctx
				invoke _synthesize_and_output
				res = mem64[stack + frame.fsize]
				goto .df_ret
			end

			// ---- Save previous postfilter state for crossfade ----
			t0 = mem32[s_dec + CeltDecoder.postfilter_period]
			mem32[s_ctx + _CTX_PREV_PF_PER] = t0:32
			t0 = mem32[s_dec + CeltDecoder.postfilter_tapset]
			mem32[s_ctx + _CTX_PREV_PF_TAP] = t0:32
			a0 = mem32[s_dec + CeltDecoder.postfilter_gain]
			invoke fb.from_f32
			mem64[s_ctx + _CTX_PREV_PF_GAIN] = res
			t0 = 0
			mem32[s_ctx + _CTX_ANTI_COLL_ON] = t0:32

			// ---- Header 2: Postfilter (start_band == 0 && tell + 16 <= total_bits) ----
			t0 = mem32[s_ctx + _CTX_START]
			if t0 == 0 then
				a0 = s_ec
				invoke ec.tell
				res += 16
				t1 = mem64[stack + frame.tot_bits]
				if res <=s t1 then
					a0 = s_ec
					a1 = 1
					invoke ec.dec_bit_logp
					if res ~= 0 then
						// octave = dec_uint(6)
						a0 = s_ec
						a1 = 6
						invoke ec.dec_uint
						mem64[stack + frame.oct] = res

						// period = (16 << oct) + dec_bits(4 + oct) - 1
						a1 = res
						a1 += 4
						a0 = s_ec
						invoke ec.dec_bits
						mem64[stack + frame.pf_lo] = res
						a0 = 16
						a1 = mem64[stack + frame.oct]
						invoke _shl64
						t0 = mem64[stack + frame.pf_lo]
						res += t0
						res -= 1
						mem32[s_ctx + _CTX_PF_PERIOD] = res:32
						mem32[s_dec + CeltDecoder.postfilter_period] = res:32

						// gain = 0.09375 * (dec_bits(3) + 1)
						a0 = s_ec
						a1 = 3
						invoke ec.dec_bits
						res += 1
						a0 := res
						invoke fb.from_i64
						a0 := res
						movi @a1, _F64_PF_GAIN_STEP
						invoke fb.mul
						mem64[s_ctx + _CTX_PF_GAIN] = res
						a0 := res
						invoke fb.to_f32
						mem32[s_dec + CeltDecoder.postfilter_gain] = res:32

						// tapset if tell + 2 <= total_bits
						a0 = s_ec
						invoke ec.tell
						res += 2
						t1 = mem64[stack + frame.tot_bits]
						if res <=s t1 then
							a0 = s_ec
							addr.near @a1, _tapset_icdf
							a2 = 2
							invoke ec.dec_icdf
						else
							res = 0
						end
						mem32[s_ctx + _CTX_PF_TAPSET] = res:32
						mem32[s_dec + CeltDecoder.postfilter_tapset] = res:32
					else
						t0 = 0
						mem32[s_dec + CeltDecoder.postfilter_gain] = t0:32
					end
				end
			end

			// ---- Header 3: Transient flag (LM > 0 && tell + 3 <= total_bits) ----
			t0 = mem64[stack + frame.lm]
			if t0 >u 0 then
				a0 = s_ec
				invoke ec.tell
				res += 3
				t1 = mem64[stack + frame.tot_bits]
				if res <=s t1 then
					a0 = s_ec
					a1 = 3
					invoke ec.dec_bit_logp
					if res ~= 0 then
						t0 = 1
						mem32[s_ctx + _CTX_TRANSIENT] = t0:32
						a0 = 1
						a1 = mem64[stack + frame.lm]
						invoke _shl64
						mem32[s_ctx + _CTX_SHORT_BLOCKS] = res:32
					end
				end
			end

			// ---- Header 4: Intra energy flag (tell + 3 <= total_bits) ----
			a0 = s_ec
			invoke ec.tell
			res += 3
			t1 = mem64[stack + frame.tot_bits]
			if res <=s t1 then
				a0 = s_ec
				a1 = 3
				invoke ec.dec_bit_logp
				mem32[s_ctx + _CTX_INTRA] = res:32
			end

			// ---- Full RFC 6716 §4.3 Pipeline ----
			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _unquant_coarse_energy

			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _decode_tf_and_alloc

			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _unquant_fine_energy

			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _quant_all_bands

			// Decode anti_collapse_on bit if reserved (RFC 6716 §4.3.5: raw bit via ec_dec_bits(1))
			t0 = mem32[s_ctx + _CTX_ANTI_COLL]
			if t0 >u 0 then
				a0 = s_ec
				a1 = 1
				invoke ec.dec_bits
				mem32[s_ctx + _CTX_ANTI_COLL_ON] = res:32
			end

			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _unquant_energy_finalise

			t0 = mem32[s_ctx + _CTX_ANTI_COLL_ON]
			if t0 ~= 0 then
				// RFC 6716 §4.3.5: anti_collapse receives st->rng (post-quant_all_bands), before st->rng = ec->rng
				a0 = s_dec
				a1 = s_desc
				a2 = s_ctx
				invoke _anti_collapse
			end
			// RFC 6716 §4.3.4: persist ec->rng as next frame's quant_all_bands seed
			t1 = mem32[s_ec + ec.EcDec.rng]
			mem32[s_dec + CeltDecoder.rng_state] = t1:32

			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _denormalise_bands

			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _synthesize_and_output

			res = mem64[stack + frame.fsize]
			.df_ret:
		end
		ret
	end

end
