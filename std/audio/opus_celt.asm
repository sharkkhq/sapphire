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
_MAX_PVQ_K     = 64
_CWRS_CAP      = 0x80000000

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

// IEEE-754 f64 bit-pattern constants
_F64_ZERO         = 0x0000000000000000
_F64_ONE          = 0x3FF0000000000000
_F64_HALF         = 0x3FE0000000000000
_F64_NEG_HALF     = 0xBFE0000000000000
_F64_QUARTER      = 0x3FD0000000000000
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
	stack_max 1280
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
	stack_max 480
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
	stack_max 416
	stack_net 0
end

contract _decode_pvq_band
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 576
	stack_net 0
end

contract _quant_all_bands
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 832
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
	stack_max 704
	stack_net 0
end

contract _decode_plc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 896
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
	byte 119, 33, 127, 33, 134, 34, 139, 21, 147, 27, 152, 20, 158, 25
	byte 154, 26, 166, 21, 173, 16, 184, 13, 184, 10, 150, 13, 139, 15
	// LM = 3 (960) intra
	byte 22, 178, 63, 114, 74, 82, 84, 83, 92, 82, 103, 62, 96, 72
	byte 96, 67, 101, 73, 107, 72, 113, 55, 118, 52, 125, 52, 118, 52
	byte 117, 55, 135, 49, 137, 39, 157, 32, 145, 29, 97, 33, 77, 40

	// RFC 6716 cache_caps50[4][2][21]: max bits per band (scaled by N*C*2 in compute_allocation)
_cache_caps50:
	// LM = 0, C = 1
	byte 16, 16, 16, 16, 16, 16, 16, 16, 24, 24, 24, 24, 32, 32, 32, 48, 48, 64, 96, 144, 176
	// LM = 0, C = 2
	byte 32, 32, 32, 32, 32, 32, 32, 32, 48, 48, 48, 48, 64, 64, 64, 96, 96, 128, 192, 255, 255
	// LM = 1, C = 1
	byte 24, 24, 24, 24, 24, 24, 24, 24, 40, 40, 40, 40, 64, 64, 64, 96, 96, 128, 192, 255, 255
	// LM = 1, C = 2
	byte 48, 48, 48, 48, 48, 48, 48, 48, 80, 80, 80, 80, 128, 128, 128, 192, 192, 255, 255, 255, 255
	// LM = 2, C = 1
	byte 40, 40, 40, 40, 40, 40, 40, 40, 72, 72, 72, 72, 128, 128, 128, 192, 192, 255, 255, 255, 255
	// LM = 2, C = 2
	byte 80, 80, 80, 80, 80, 80, 80, 80, 144, 144, 144, 144, 255, 255, 255, 255, 255, 255, 255, 255, 255
	// LM = 3, C = 1
	byte 72, 72, 72, 72, 72, 72, 72, 72, 136, 136, 136, 136, 255, 255, 255, 255, 255, 255, 255, 255, 255
	// LM = 3, C = 2
	byte 144, 144, 144, 144, 144, 144, 144, 144, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255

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
			movi @t0, 22222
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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_scr @ abi.s0, s_ec @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_tmp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start_b: u64, end_b: u64, lm: u64, nch: u64, tot_bits: u64, tot_q3: u64, is_tr: u64, tf_rsv: u64, tf_chg: u64, curr_tf: u64, logp: u64, dlogp: u64, quanta: u64, boost: u64, rem_q3: u64, lo_v: u64, hi_v: u64, mid_v: u64, sum_v: u64), align 16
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

			// ---- 2c. Populate caps[i] from _cache_caps50 (in Q3 bits) ----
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
				t0 = mem8[s_tmp + s_i]
				t0 <<= 3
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
			// width = C * (eBands[i+1] - eBands[i]) << LM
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

			// ---- 2f. Anti-collapse reservation & Stereo flags ----
			a0 = s_ec
			invoke ec.tell_frac
			t0 = mem64[stack + frame.tot_q3]
			t1 = 0
			a2 = res
			a1 = mem64[stack + frame.is_tr]
			if a1 ~= 0 then
				a1 = mem64[stack + frame.lm]
				if a1 >=u 2 then
					a2 += 8
					if t0 >=u a2 then
						t1 = 8
					end
				end
			end
			mem32[s_ctx + _CTX_ANTI_COLL] = t1:32

			t0 = mem64[stack + frame.end_b]
			mem32[s_ctx + _CTX_INTENSITY] = t0:32
			t0 = 0
			mem32[s_ctx + _CTX_DUAL_STEREO] = t0:32

			t0 = mem64[stack + frame.nch]
			if t0 == 2 then
				a0 = s_ec
				invoke ec.tell_frac
				t0 = mem64[stack + frame.tot_q3]
				t1 = mem32[s_ctx + _CTX_ANTI_COLL]
				if t0 >u t1 then
					t0 -= t1
				else
					t0 = 0
				end
				// Need at least 5 bits (40 Q3) for intensity + dual_stereo
				res += 40
				if res <=u t0 then
					a0 = s_ec
					a1 = mem64[stack + frame.end_b]
					t1 = mem64[stack + frame.start_b]
					a1 -= t1
					a1 += 1
					invoke ec.dec_uint
					t1 = mem64[stack + frame.start_b]
					res += t1
					mem32[s_ctx + _CTX_INTENSITY] = res:32

					if res >u t1 then
						a0 = s_ec
						a1 = 1
						invoke ec.dec_bit_logp
						mem32[s_ctx + _CTX_DUAL_STEREO] = res:32
					end
				end
			end

			// ---- 2g. Compute Bit Allocation (Binary search over Q3 bits) ----
			// Remaining Q3 bits = max(0, total_bits*8 - tell_frac - anti_collapse_rsv)
			a0 = s_ec
			invoke ec.tell_frac
			t0 = mem64[stack + frame.tot_bits]
			t0 <<= 3
			t1 = mem32[s_ctx + _CTX_ANTI_COLL]
			res += t1
			if t0 >u res then
				t0 -= res
			else
				t0 = 0
			end
			mem64[stack + frame.rem_q3] = t0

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

			// Binary search scale factor mid in [0..256] such that
			// sum_i clamp((caps[i] * mid) >> 8 + offsets[i] + trim_tilt, 0, caps[i]) <= rem_q3
			t0 = 0
			mem64[stack + frame.lo_v] = t0
			t0 = 256
			mem64[stack + frame.hi_v] = t0

			.alloc_bsearch:
			t0 = mem64[stack + frame.lo_v]
			t1 = mem64[stack + frame.hi_v]
			t0 += 1
			if t0 >=u t1 then
				goto .alloc_bsearch_done
			end
			t0 = mem64[stack + frame.lo_v]
			t0 += t1
			t0 >>= 1
			mem64[stack + frame.mid_v] = t0

			// Evaluate total bits at mid_v
			a0 = 0
			mem64[stack + frame.sum_v] = a0
			s_i = mem64[stack + frame.start_b]
			.alloc_eval_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .alloc_eval_done
			end
			movi @t0, _OFF_CAPS
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			// b = (caps[i] * mid_v) >> 8 + offsets[i]
			t1 = mem64[stack + frame.mid_v]
			a0 = t0
			a0 *= t1
			a0 >>= 8
			movi @t1, _OFF_OFFSETS
			t1 += s_scr
			t1 = mem32[t1 + s_i * 4]
			a0 += t1
			if a0 >u t0 then
				a0 = t0
			end
			t1 = mem64[stack + frame.sum_v]
			t1 += a0
			mem64[stack + frame.sum_v] = t1
			s_i += 1
			goto .alloc_eval_loop

			.alloc_eval_done:
			t0 = mem64[stack + frame.sum_v]
			t1 = mem64[stack + frame.rem_q3]
			a0 = mem64[stack + frame.mid_v]
			if t0 <=u t1 then
				mem64[stack + frame.lo_v] = a0
			else
				mem64[stack + frame.hi_v] = a0
			end
			goto .alloc_bsearch

			.alloc_bsearch_done:
			// Populate band_bits[i], fine_quant[i], fine_priority[i], pulses[i] using lo_v
			s_tmp = 0
			s_i = mem64[stack + frame.start_b]
			.alloc_fill_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .alloc_fill_done
			end
			movi @t0, _OFF_CAPS
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			t1 = mem64[stack + frame.lo_v]
			a0 = t0
			a0 *= t1
			a0 >>= 8
			movi @t1, _OFF_OFFSETS
			t1 += s_scr
			t1 = mem32[t1 + s_i * 4]
			a0 += t1
			if a0 >u t0 then
				a0 = t0
			end
			movi @t1, _OFF_BAND_BITS
			t1 += s_scr
			mem32[t1 + s_i * 4] = a0:32
			s_tmp += a0

			// Split band_bits[i] into fine_quant[i], fine_priority[i], pulses[i]
			// ebits = clamp((bits_i - 8) / (C * 16), 0, 8) if bits_i >= C*8 else 0
			mem64[stack + frame.sum_v] = a0
			t0 = mem64[stack + frame.nch]
			t0 <<= 3
			if a0 <u t0 then
				t1 = 0
			else
				t1 = a0
				t1 -= 8
				a1 = mem64[stack + frame.nch]
				a1 <<= 4
				a0 = t1
				// _udiv64(t1, C*16)
				invoke _udiv64
				t1 = res
				if t1 >u 8 then
					t1 = 8
				end
				a0 = mem64[stack + frame.sum_v]
			end
			movi @a1, _OFF_FINE_Q
			a1 += s_scr
			mem32[a1 + s_i * 4] = t1:32

			// fine_bits_q3 = fine_quant[i] * C * 8
			a2 = mem64[stack + frame.nch]
			t1 *= a2
			t1 <<= 3
			// pulses[i] = bits_i - fine_bits_q3
			a2 = a0
			if a2 >=u t1 then
				a2 -= t1
			else
				a2 = 0
			end
			movi @a1, _OFF_PULSES
			a1 += s_scr
			mem32[a1 + s_i * 4] = a2:32

			// fine_priority[i] = (fine_bits_q3 * 2 < bits_i) ? 1 : 0
			t1 <<= 1
			if t1 <u a0 then
				a2 = 1
			else
				a2 = 0
			end
			movi @a1, _OFF_FINE_P
			a1 += s_scr
			mem32[a1 + s_i * 4] = a2:32

			s_i += 1
			goto .alloc_fill_loop

			.alloc_fill_done:
			// balance = rem_q3 - s_tmp
			t0 = mem64[stack + frame.rem_q3]
			t0 -= s_tmp
			mem32[s_ctx + _CTX_BALANCE] = t0:32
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
				// Sign-extend 32-bit random to i64, scale by 2^-31
				a0 = sext32(res)
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_2P31
				invoke fb.mul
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

// _decode_pvq_leaf(dec: *CeltDecoder, ec_ptr: *EcDec, dst_f64: *u64, packed_nb: u64)
// packed_nb = (n_bins << 32) | b_q3
// Decodes a single PVQ vector via exact combinatorial V(N, K) & cwrsi, L2-normalizes to unit norm.
_decode_pvq_leaf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_u @ abi.s1, s_y @ abi.s2, s_i @ abi.s3, s_k @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ec_p: u64, dst_p: u64, n_bins: u64, b_q3: u64, max_v: u64, best_k: u64, v_tot: u64, idx_v: u64, sum_sq: u64, inv_n: u64, m_val: u64), align 16
			s_dec = a0
			mem64[stack + frame.ec_p] = a1
			mem64[stack + frame.dst_p] = a2

			t0 = a3
			t0 >>= 32
			mem64[stack + frame.n_bins] = t0
			t1:32 = a3:32
			mem64[stack + frame.b_q3] = t1

			if t0 == 0 then
				goto .pvq_leaf_done
			end

			// If b_q3 < 8 (< 1 bit), anti-collapse noise fill
			if t1 <u 8 then
				a0 = s_dec
				a1 = mem64[stack + frame.dst_p]
				a2 = mem64[stack + frame.n_bins]
				invoke _noise_fill_unit
				goto .pvq_leaf_done
			end

			// Special case N == 1: just 1 sign bit -> +1.0 or -1.0
			if t0 == 1 then
				a0 = mem64[stack + frame.ec_p]
				a1 = 2
				invoke ec.dec_uint
				movi @t0, _F64_ONE
				if res ~= 0 then
					a0 = t0
					invoke fb.neg
					t0 = res
				end
				t1 = mem64[stack + frame.dst_p]
				mem64[t1] = t0
				goto .pvq_leaf_done
			end

			// Set up scratch pointers: s_u = _OFF_CWRS_U, s_y = _OFF_TMP_Y
			t0 = mem64[s_dec + CeltDecoder.scratch]
			movi @t1, _OFF_CWRS_U
			s_u = t0
			s_u += t1
			movi @t1, _OFF_TMP_Y
			s_y = t0
			s_y += t1

			// max_v = 1 << min(b_q3 >> 3, 30)
			t0 = mem64[stack + frame.b_q3]
			t0 >>= 3
			if t0 >u 30 then
				t0 = 30
			end
			a0 = 1
			a1 = t0
			invoke _shl64
			mem64[stack + frame.max_v] = res

			// Build U_N[0.._MAX_PVQ_K+1] for dimension N (capped at _CWRS_CAP)
			t0 = 0
			mem64[s_u] = t0
			t0 = 1
			s_i = 1
			while s_i <=u _MAX_PVQ_K + 1 do
				mem64[s_u + s_i * 8] = t0
				s_i += 1
			end

			// Recurrence for n = 2..N
			s_k = 2
			.cwrs_build_n:
			t0 = mem64[stack + frame.n_bins]
			if s_k >u t0 then
				goto .cwrs_build_done
			end
			a0 = 0
			// a0 = prev_diag
			s_i = 1
			while s_i <=u _MAX_PVQ_K + 1 do
				t0 = mem64[s_u + s_i * 8]
				a3 = s_i
				a3 -= 1
				t1 = mem64[s_u + a3 * 8]
				a1 = t0
				a1 += t1
				a1 += a0
				movi @a2, _CWRS_CAP
				if a1 >u a2 then
					a1 = a2
				end
				mem64[s_u + s_i * 8] = a1
				a0 = t0
				s_i += 1
			end
			s_k += 1
			goto .cwrs_build_n

			.cwrs_build_done:
			// Find largest best_k in 1.._MAX_PVQ_K with U[k] + U[k+1] <= max_v
			t0 = 0
			mem64[stack + frame.best_k] = t0
			mem64[stack + frame.v_tot] = t0
			s_i = 1
			while s_i <=u _MAX_PVQ_K do
				t0 = mem64[s_u + s_i * 8]
				a3 = s_i
				a3 += 1
				t1 = mem64[s_u + a3 * 8]
				t0 += t1
				a0 = mem64[stack + frame.max_v]
				if t0 <=u a0 then
					mem64[stack + frame.best_k] = s_i
					mem64[stack + frame.v_tot] = t0
				else
					goto .cwrs_k_found
				end
				s_i += 1
			end

			.cwrs_k_found:
			t0 = mem64[stack + frame.best_k]
			if t0 == 0 then
				a0 = s_dec
				a1 = mem64[stack + frame.dst_p]
				a2 = mem64[stack + frame.n_bins]
				invoke _noise_fill_unit
				goto .pvq_leaf_done
			end

			// Decode PVQ index idx = ec.dec_uint(ec, v_tot)
			a0 = mem64[stack + frame.ec_p]
			a1 = mem64[stack + frame.v_tot]
			invoke ec.dec_uint
			mem64[stack + frame.idx_v] = res

			// Unpack cwrsi(N, best_k, idx_v, s_y)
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

			// Step U down from n to n-1 in-place for k = 1..s_k+1
			a0 = 0
			// prev_n
			a1 = 0
			// prev_nm1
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

			// v0 = U[s_k] + U[s_k + 1]
			t0 = mem64[s_u + s_k * 8]
			a3 = s_k
			a3 += 1
			t1 = mem64[s_u + a3 * 8]
			t0 += t1
			a0 = mem64[stack + frame.idx_v]
			if a0 <u t0 then
				t1 = 0
				mem32[s_y + s_i * 4] = t1:32
			else
				a0 -= t0
				mem64[stack + frame.idx_v] = a0
				t0 = 1
				mem64[stack + frame.m_val] = t0
				.cwrsi_m_loop:
				t0 = mem64[stack + frame.m_val]
				if t0 >u s_k then
					t1 = 0
					mem32[s_y + s_i * 4] = t1:32
					goto .cwrsi_m_done
				end
				// v = U[s_k - m] + U[s_k - m + 1]
				t1 = s_k
				t1 -= t0
				a1 = mem64[s_u + t1 * 8]
				t1 += 1
				a2 = mem64[s_u + t1 * 8]
				a1 += a2
				a0 = mem64[stack + frame.idx_v]
				if a0 <u a1 then
					mem32[s_y + s_i * 4] = t0:32
					s_k -= t0
					goto .cwrsi_m_done
				end
				a0 -= a1
				if a0 <u a1 then
					mem64[stack + frame.idx_v] = a0
					a2 = 0
					a2 -= t0
					mem32[s_y + s_i * 4] = a2:32
					s_k -= t0
					goto .cwrsi_m_done
				end
				a0 -= a1
				mem64[stack + frame.idx_v] = a0
				t0 += 1
				mem64[stack + frame.m_val] = t0
				goto .cwrsi_m_loop
				.cwrsi_m_done:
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

			// Convert y[0..N-1] to f64 and L2-normalize to unit norm
			t0 = 0
			mem64[stack + frame.sum_sq] = t0
			s_i = 0
			.pvq_norm1:
			t0 = mem64[stack + frame.n_bins]
			if s_i >=u t0 then
				goto .pvq_norm1_done
			end
			a0 = mem32[s_y + s_i * 4]
			a0 = sext32(a0)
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
				movi @a0, _F64_ONE
				invoke fb.div
				mem64[stack + frame.inv_n] = res
				s_i = 0
				.pvq_norm2:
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
				goto .pvq_norm2
			end

			.pvq_leaf_done:
		end
		ret
	end

// _decode_pvq_band(dec: *CeltDecoder, ec_ptr: *EcDec, dst_f64: *u64, packed_nb: u64)
// Supports 1-level band splitting for large N (>= 8) and large b_q3 (> 200),
// decoding split angle itheta via dec_uint and combining halves with cos/sin.
_decode_pvq_band:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_ec @ abi.s1, s_dst @ abi.s2, s_i @ abi.s3, s_half @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n_bins: u64, b_q3: u64, g_l: u64, g_r: u64, b_l: u64, b_r: u64), align 16
			s_dec = a0
			s_ec = a1
			s_dst = a2
			t0 = a3
			t0 >>= 32
			mem64[stack + frame.n_bins] = t0
			t1:32 = a3:32
			mem64[stack + frame.b_q3] = t1

			// Split when N >= 8, N even, and b_q3 > 200
			a0 = t0
			a0 &= 1
			if t0 >=u 8 then
				if a0 == 0 then
					if t1 >u 200 then
						// Decode split angle itheta in [0..16] via dec_uint(17)
						a0 = s_ec
						a1 = 17
						invoke ec.dec_uint
						// theta = (pi/2) * (itheta / 16.0)
						a0 := res
						invoke fb.from_i64
						a0 := res
						movi @a1, _F64_INV_16
						invoke fb.mul
						a0 := res
						movi @a1, _F64_HALF_PI
						invoke fb.mul
						s_half = res
						a0 = s_half
						invoke fb.cos
						mem64[stack + frame.g_l] = res
						a0 = s_half
						invoke fb.sin
						mem64[stack + frame.g_r] = res

						// Split remaining bits (subtract ~32 Q3 for itheta)
						t0 = mem64[stack + frame.b_q3]
						if t0 >u 32 then
							t0 -= 32
						else
							t0 = 0
						end
						t1 = t0
						t1 >>= 1
						mem64[stack + frame.b_l] = t1
						t0 -= t1
						mem64[stack + frame.b_r] = t0

						s_half = mem64[stack + frame.n_bins]
						s_half >>= 1

						// Left half
						a0 = s_dec
						a1 = s_ec
						a2 = s_dst
						a3 = s_half
						a3 <<= 32
						t0 = mem64[stack + frame.b_l]
						a3 |= t0
						invoke _decode_pvq_leaf

						// Right half
						a0 = s_dec
						a1 = s_ec
						a2 = s_half
						a2 <<= 3
						a2 += s_dst
						a3 = s_half
						a3 <<= 32
						t0 = mem64[stack + frame.b_r]
						a3 |= t0
						invoke _decode_pvq_leaf

						// Scale left by cos(theta), right by sin(theta)
						s_i = 0
						while s_i <u s_half do
							a0 = mem64[s_dst + s_i * 8]
							a1 = mem64[stack + frame.g_l]
							invoke fb.mul
							mem64[s_dst + s_i * 8] = res

							t0 = s_i
							t0 += s_half
							a0 = mem64[s_dst + t0 * 8]
							a1 = mem64[stack + frame.g_r]
							invoke fb.mul
							t0 = s_i
							t0 += s_half
							mem64[s_dst + t0 * 8] = res
							s_i += 1
						end
						goto .pvq_band_done
					end
				end
			end

			// Non-split leaf decode
			a0 = s_dec
			a1 = s_ec
			a2 = s_dst
			a3 = mem64[stack + frame.n_bins]
			a3 <<= 32
			t0 = mem64[stack + frame.b_q3]
			a3 |= t0
			invoke _decode_pvq_leaf

			.pvq_band_done:
		end
		ret
	end

// _quant_all_bands(dec: *CeltDecoder, desc: *const CeltFrameDesc, ctx: *u8)
// Decodes all bands (mono, intensity stereo, dual stereo, mid-side stereo) into unit-norm X.
_quant_all_bands:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dec @ abi.s0, s_scr @ abi.s1, s_ctx @ abi.s2, s_i @ abi.s3, s_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ec_p: u64, end_b: u64, lm: u64, nch: u64, tot_bits: u64, intens: u64, dual_st: u64, bin_s: u64, bin_n: u64, b_q3: u64, spec0: u64, spec1: u64, g_mid: u64, g_side: u64, inv_flag: u64, gain0: u64, gain1: u64), align 16
			s_dec = a0
			s_scr = mem64[s_dec + CeltDecoder.scratch]
			t0 = mem64[a1 + CeltFrameDesc.ec]
			mem64[stack + frame.ec_p] = t0
			s_ctx = a2

			t0 = mem32[s_ctx + _CTX_END]
			mem64[stack + frame.end_b] = t0
			t0 = mem32[s_ctx + _CTX_LM]
			mem64[stack + frame.lm] = t0
			t0 = mem32[s_ctx + _CTX_CHANS]
			mem64[stack + frame.nch] = t0
			t0 = mem32[s_ctx + _CTX_TOTAL_BITS]
			mem64[stack + frame.tot_bits] = t0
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

			// Zero full spectrum X[0..1][0..959]
			t0 = mem64[stack + frame.spec0]
			s_i = 0
			t1 = 0
			while s_i <u 1920 do
				mem64[t0 + s_i * 8] = t1
				s_i += 1
			end

			s_i = mem32[s_ctx + _CTX_START]
			.qb_band_loop:
			t0 = mem64[stack + frame.end_b]
			if s_i >=u t0 then
				goto .qb_done
			end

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

			movi @t0, _OFF_PULSES
			t0 += s_scr
			t0 = mem32[t0 + s_i * 4]
			mem64[stack + frame.b_q3] = t0

			t1 = mem64[stack + frame.nch]
			if t1 == 1 then
				// Mono band decode
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = mem64[stack + frame.bin_s]
				a2 <<= 3
				t0 = mem64[stack + frame.spec0]
				a2 += t0
				a3 = mem64[stack + frame.bin_n]
				a3 <<= 32
				t0 = mem64[stack + frame.b_q3]
				a3 |= t0
				invoke _decode_pvq_band
				goto .qb_next_band
			end

			// Stereo band decode (C == 2)
			t0 = mem64[stack + frame.intens]
			if s_i >=u t0 then
				// Intensity stereo: decode mid, copy to ch1 with sign bit
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = mem64[stack + frame.bin_s]
				a2 <<= 3
				t0 = mem64[stack + frame.spec0]
				a2 += t0
				a3 = mem64[stack + frame.bin_n]
				a3 <<= 32
				t0 = mem64[stack + frame.b_q3]
				a3 |= t0
				invoke _decode_pvq_band

				a0 = mem64[stack + frame.ec_p]
				invoke ec.tell
				t0 = mem64[stack + frame.tot_bits]
				if res <s t0 then
					a0 = mem64[stack + frame.ec_p]
					a1 = 1
					invoke ec.dec_bit_logp
					mem64[stack + frame.inv_flag] = res
				else
					t0 = 0
					mem64[stack + frame.inv_flag] = t0
				end

				s_j = 0
				.qb_int_loop:
				t0 = mem64[stack + frame.bin_n]
				if s_j >=u t0 then
					goto .qb_next_band
				end
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec0]
				a0 = mem64[t1 + t0 * 8]
				t1 = mem64[stack + frame.inv_flag]
				if t1 ~= 0 then
					invoke fb.neg
					a0 := res
				end
				t0 = mem64[stack + frame.bin_s]
				t0 += s_j
				t1 = mem64[stack + frame.spec1]
				mem64[t1 + t0 * 8] = a0
				s_j += 1
				goto .qb_int_loop
			end

			t0 = mem64[stack + frame.dual_st]
			if t0 ~= 0 then
				// Dual stereo: independent ch0 and ch1
				t0 = mem64[stack + frame.b_q3]
				t1 = t0
				t1 >>= 1
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = mem64[stack + frame.bin_s]
				a2 <<= 3
				a3 = mem64[stack + frame.spec0]
				a2 += a3
				a3 = mem64[stack + frame.bin_n]
				a3 <<= 32
				a3 |= t1
				invoke _decode_pvq_band

				t0 = mem64[stack + frame.b_q3]
				t1 = t0
				t1 >>= 1
				t0 -= t1
				a0 = s_dec
				a1 = mem64[stack + frame.ec_p]
				a2 = mem64[stack + frame.bin_s]
				a2 <<= 3
				a3 = mem64[stack + frame.spec1]
				a2 += a3
				a3 = mem64[stack + frame.bin_n]
				a3 <<= 32
				a3 |= t0
				invoke _decode_pvq_band
				goto .qb_next_band
			end

			// Mid-Side stereo: decode itheta via dec_uint(17)
			a0 = mem64[stack + frame.ec_p]
			invoke ec.tell
			t0 = mem64[stack + frame.tot_bits]
			res += 4
			if res <=s t0 then
				a0 = mem64[stack + frame.ec_p]
				a1 = 17
				invoke ec.dec_uint
			else
				res = 0
			end
			// theta = (pi/2) * (itheta / 16.0)
			a0 := res
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_INV_16
			invoke fb.mul
			a0 := res
			movi @a1, _F64_HALF_PI
			invoke fb.mul
			s_j = res
			a0 = s_j
			invoke fb.cos
			mem64[stack + frame.g_mid] = res
			a0 = s_j
			invoke fb.sin
			mem64[stack + frame.g_side] = res

			// Split remaining bits between mid and side
			t0 = mem64[stack + frame.b_q3]
			if t0 >u 32 then
				t0 -= 32
			else
				t0 = 0
			end
			t1 = t0
			t1 >>= 1
			// Decode M into spec0
			a0 = s_dec
			a1 = mem64[stack + frame.ec_p]
			a2 = mem64[stack + frame.bin_s]
			a2 <<= 3
			a3 = mem64[stack + frame.spec0]
			a2 += a3
			a3 = mem64[stack + frame.bin_n]
			a3 <<= 32
			a3 |= t1
			invoke _decode_pvq_band

			// Decode S into spec1
			t0 = mem64[stack + frame.b_q3]
			if t0 >u 32 then
				t0 -= 32
			else
				t0 = 0
			end
			t1 = t0
			t1 >>= 1
			t0 -= t1
			a0 = s_dec
			a1 = mem64[stack + frame.ec_p]
			a2 = mem64[stack + frame.bin_s]
			a2 <<= 3
			a3 = mem64[stack + frame.spec1]
			a2 += a3
			a3 = mem64[stack + frame.bin_n]
			a3 <<= 32
			a3 |= t0
			invoke _decode_pvq_band

			// Rotate M/S -> L = mid*M + side*S, R = mid*M - side*S
			s_j = 0
			.qb_ms_loop:
			t0 = mem64[stack + frame.bin_n]
			if s_j >=u t0 then
				goto .qb_next_band
			end
			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec0]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.g_mid]
			invoke fb.mul
			mem64[stack + frame.gain0] = res

			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec1]
			a0 = mem64[t1 + t0 * 8]
			a1 = mem64[stack + frame.g_side]
			invoke fb.mul
			mem64[stack + frame.gain1] = res

			a0 = mem64[stack + frame.gain0]
			a1 = mem64[stack + frame.gain1]
			invoke fb.add
			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec0]
			mem64[t1 + t0 * 8] = res

			a0 = mem64[stack + frame.gain0]
			a1 = mem64[stack + frame.gain1]
			invoke fb.sub
			t0 = mem64[stack + frame.bin_s]
			t0 += s_j
			t1 = mem64[stack + frame.spec1]
			mem64[t1 + t0 * 8] = res

			s_j += 1
			goto .qb_ms_loop

			.qb_next_band:
			s_i += 1
			goto .qb_band_loop

			.qb_done:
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_p: u64, fsize: u64, nch: u64, out_ch: u64, short_b: u64, win_p: u64, spec_c: u64, time_c: u64, ovl_c: u64, pf_c: u64, blk: u64, tmp_spec: u64, tmp_out: u64, pf_per: u64, pf_gain: u64, tap_p: u64, g0: u64, g1: u64, g2: u64, acc: u64, pre_m: u64, k_idx: u64), align 16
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

			// Postfilter params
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
					t1 = mem64[stack + frame.ovl_c]
					mem64[t1 + s_i * 8] = res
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

				// Window tail 120 samples into ovl_c[0..119]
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
					t1 = mem64[stack + frame.ovl_c]
					mem64[t1 + s_i * 8] = res
					s_i += 1
				end

				t0 = mem64[stack + frame.blk]
				t0 += 1
				mem64[stack + frame.blk] = t0
				goto .syn_short_loop
			end

			.syn_after_imdct:
			// ---- 3-Tap Comb Postfilter (RFC 6716 §4.3.7) ----
			t0 = mem64[stack + frame.pf_gain]
			t1 = mem64[stack + frame.pf_per]
			if t0 ~= 0 then
				if t1 >=u 15 then
					if t1 <=u 1020 then
						// Iterate backwards (fsize-1 .. 0) so time_c[i-T] reads unmodified pre-postfilter FIR input!
						s_i = mem64[stack + frame.fsize]
						.pf_loop:
						if s_i == 0 then
							goto .pf_update_hist
						end
						s_i -= 1

						// tap0 = g0 * x[i - T]
						t0 = s_i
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
						a1 = mem64[stack + frame.g0]
						invoke fb.mul
						mem64[stack + frame.acc] = res

						// tap1 = g1 * (x[i - T - 1] + x[i - T + 1])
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

						// tap2 = g2 * (x[i - T - 2] + x[i - T + 2]) if g2 != 0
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

						// time_c[i] += pf_gain * acc
						a0 = mem64[stack + frame.acc]
						a1 = mem64[stack + frame.pf_gain]
						invoke fb.mul
						a1 := res
						t0 = mem64[stack + frame.time_c]
						a0 = mem64[t0 + s_i * 8]
						invoke fb.add
						t0 = mem64[stack + frame.time_c]
						mem64[t0 + s_i * 8] = res
						goto .pf_loop
					end
				end
			end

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
			a2 = mem64[stack + frame.time_c]
			s_i = 0
			while s_i <u t1 do
				a1 = t0
				a1 += s_i
				a3 = mem64[a2 + s_i * 8]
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

			// total_bits = ec.storage * 8
			t0 = mem32[s_ec + ec.EcDec.storage]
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

			a0 = s_dec
			a1 = s_desc
			a2 = s_ctx
			invoke _unquant_energy_finalise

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
