// std/audio/opus_silk.asm — Layer 1: Freestanding RFC 6716 §4.2 Opus SILK Speech Decoder + 48 kHz Upsampler
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/audio/opus_ec.asm, std/math_f64_bits.asm (0 bytes on import, pin-safe).
// Regions: rodata (align=16), text (align=16) (callers emitting silk.text must also emit silk.rodata, ec.text, and fb.text).

module_version 1, 0, 0

import "types.asm" as at
import "opus_ec.asm" as ec
import "../math_f64_bits.asm" as fb

// ============================================================================
// Constants & Scratch Layout (Total == 16384 bytes)
// ============================================================================

_SIG_INACTIVE = 0
_SIG_UNVOICED = 1
_SIG_VOICED = 2

_CODE_INDEP = 0
_CODE_INDEP_NO_LTP = 1
_CODE_COND = 2

// Persistent decoder state in scratch (0 .. 3392)
_SCR_PREV_NLSF_Q15 = 0
_SCR_OUT_BUF = 128
_SCR_S_LPC_Q14 = 2816
_SCR_RESAMP_HIST = 2944
_SCR_PREV_LPC_A_Q12 = 3200
_SCR_STEREO_STATE = 3328

// Offsets within _SCR_STEREO_STATE (64 bytes)
_ST_SMID = 0
_ST_SSIDE = 4
_ST_PREV_MID_ONLY = 8
_ST_FIRST_RESET = 12
_ST_EC_PREV_LAG = 20
_ST_EC_PREV_SIG = 28
_ST_PREV_FS_KHZ = 36
_ST_PREV_CODED_CH = 40

// Per-packet / per-frame scratch buffers (3392 .. 16384)
_SCR_VAD_FLAGS = 3392
_SCR_LBRR_FLAGS = 3424
_SCR_GAINS_Q16 = 3456
_SCR_NLSF_Q15 = 3472
_SCR_NLSF_INTERP_Q15 = 3536
_SCR_LPC_A_Q12 = 3600
_SCR_PITCH_LAGS = 3728
_SCR_LTP_COEF_Q14 = 3744
_SCR_EXC_Q14 = 3824
_SCR_PULSES = 5104
_SCR_BLOCK_NPULSES = 6384
_SCR_BLOCK_LSB = 6480
_SCR_SLTP_Q15 = 6576
_SCR_SLTP_I16 = 9136
_SCR_WORK_POLY = 9776
_SCR_CH_PCM = 10160
_SCR_FRAME_TMP = 14096
_SCR_FRAME_CTX = 16112
_SCRATCH_SIZE = 16384

_OUT_BUF_STRIDE = 1344
_CH_PCM_STRIDE = 1968
_FRAME_TMP_STRIDE = 656

_CTX_FS_KHZ = 0
_CTX_DUR_MS = 4
_CTX_NFRAMES = 8
_CTX_NB_SUBFR = 12
_CTX_SUBFR_LEN = 16
_CTX_FRAME_LEN = 20
_CTX_LPC_ORDER = 24
_CTX_CODED_CH = 28
_CTX_OUT_CH = 32
_CTX_SIGNAL_TYPE = 36
_CTX_QUANT_OFF = 40
_CTX_NLSF_INTERP = 44
_CTX_LTP_SCALE = 48
_CTX_MID_ONLY = 52
_CTX_STEREO_P0 = 56
_CTX_STEREO_P1 = 60
_CTX_IS_LBRR = 64
_CTX_LAST_GAIN_TMP = 68
_CTX_PREV_SIG_TMP = 72
_CTX_LAG_PREV_TMP = 76
_CTX_VAD_CUR = 80
_CTX_LTP_MEM_LEN = 84

_F64_INV_32768 = 0x3F00000000000000
_F64_DENORM_THRESH = 0x3BD0000000000000

// ============================================================================
// Caller-Owned Structs (layout=c + static assertions)
// ============================================================================

struct SilkDecoder, layout=c
	scratch: ptr
	scratch_len: usize
	channels: u32
	fs_khz: u32
	loss_count: u32
	initialized: u32
	prev_gain_q16: i32[2]
	prev_signal_type: u32[2]
	lag_prev: i32[2]
	last_gain_idx: i32[2]
	stereo_pred_prev_q13: i32[2]
	rng_state: u32
	_pad: u32
end

assert SilkDecoder.SIZE == 80
assert SilkDecoder.ALIGN == 8
assert SilkDecoder.scratch == 0
assert SilkDecoder.scratch_len == 8
assert SilkDecoder.channels == 16
assert SilkDecoder.fs_khz == 20
assert SilkDecoder.loss_count == 24
assert SilkDecoder.initialized == 28
assert SilkDecoder.prev_gain_q16 == 32
assert SilkDecoder.prev_signal_type == 40
assert SilkDecoder.lag_prev == 48
assert SilkDecoder.last_gain_idx == 56
assert SilkDecoder.stereo_pred_prev_q13 == 64
assert SilkDecoder.rng_state == 72
assert SilkDecoder._pad == 76

struct SilkFrameDesc, layout=c
	ec: ptr
	dst_f32: ptr
	fs_khz: u32
	duration_ms: u32
	coded_channels: u32
	out_channels: u32
	resample_48k: u32
	is_plc: u32
	_pad: u32
end

assert SilkFrameDesc.SIZE == 48
assert SilkFrameDesc.ALIGN == 8
assert SilkFrameDesc.ec == 0
assert SilkFrameDesc.dst_f32 == 8
assert SilkFrameDesc.fs_khz == 16
assert SilkFrameDesc.duration_ms == 20
assert SilkFrameDesc.coded_channels == 24
assert SilkFrameDesc.out_channels == 28
assert SilkFrameDesc.resample_48k == 32
assert SilkFrameDesc.is_plc == 36
assert SilkFrameDesc._pad == 40

// ============================================================================
// Public Contracts (All <= 4 GP args, Hydro FFI annotated, 6-ABI pin-safe)
// ============================================================================

// hydro: function query_scratch(): usize
contract query_scratch
	inputs none
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init(dec: *SilkDecoder, channels: u32, scratch: *u8, scratch_len: usize): i32
contract init
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

// hydro: function reset(dec: *SilkDecoder)
contract reset
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function decode_frame(dec: *SilkDecoder, desc: *const SilkFrameDesc): isize
contract decode_frame
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1280
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts (All <= 4 GP args)
// ============================================================================

contract _zero_mem
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _sar64
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _shl64
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _sdiv64
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _clz32
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _log2lin
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _clamp_f64_to_f32
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _bwexpander_32
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _lpc_inv_pred_gain
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _lpc_analysis_filter
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract _nlsf_stabilize
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract _nlsf2a
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 512
	stack_net 0
end

contract _decode_split
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _shell_decode
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 320
	stack_net 0
end

contract _decode_gains
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _decode_nlsf
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 896
	stack_net 0
end

contract _decode_pitch_ltp
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _decode_pulses
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 512
	stack_net 0
end

contract _synth_frame
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 448
	stack_net 0
end

contract _decode_channel_frame
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 1024
	stack_net 0
end

contract _stereo_decode_pred
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _stereo_unmix
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 384
	stack_net 0
end

contract _plc_channel
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 384
	stack_net 0
end

contract _upsample_48k
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

contract _write_native_out
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Read-Only RFC 6716 §4.2 Tables & Polyphase 48 kHz Sinc FIR Filters
// ============================================================================

region rodata, align=16
_tbl_lbrr_2_icdf:
	byte 203, 150, 0
_tbl_lbrr_3_icdf:
	byte 215, 195, 166, 125, 110, 82, 0
_tbl_stereo_pred_joint_icdf:
	byte 249, 247, 246, 245, 244, 234, 210, 202, 201, 200, 197, 174, 82, 59, 56, 55
	byte 54, 46, 22, 12, 11, 10, 9, 7, 0
_tbl_stereo_only_mid_icdf:
	byte 64, 0
_tbl_uniform3_icdf:
	byte 171, 85, 0
_tbl_uniform4_icdf:
	byte 192, 128, 64, 0
_tbl_uniform5_icdf:
	byte 205, 154, 102, 51, 0
_tbl_uniform6_icdf:
	byte 213, 171, 128, 85, 43, 0
_tbl_uniform8_icdf:
	byte 224, 192, 160, 128, 96, 64, 32, 0
_tbl_type_no_vad_icdf:
	byte 230, 0
_tbl_type_vad_icdf:
	byte 232, 158, 10, 0
_tbl_gain_icdf:
	byte 224, 112, 44, 15, 3, 2, 1, 0, 254, 237, 192, 132, 70, 23, 4, 0
	byte 255, 252, 226, 155, 61, 11, 2, 0
_tbl_delta_gain_icdf:
	byte 250, 245, 234, 203, 71, 50, 42, 38, 35, 33, 31, 29, 28, 27, 26, 25
	byte 24, 23, 22, 21, 20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9
	byte 8, 7, 6, 5, 4, 3, 2, 1, 0
_tbl_nlsf_interp_icdf:
	byte 243, 221, 192, 181, 0
_tbl_nlsf_ext_icdf:
	byte 100, 40, 16, 7, 3, 1, 0
_tbl_nlsf_cb1_icdf_nb:
	byte 212, 178, 148, 129, 108, 96, 85, 82, 79, 77, 61, 59, 57, 56, 51, 49
	byte 48, 45, 42, 41, 40, 38, 36, 34, 31, 30, 21, 12, 10, 3, 1, 0
	byte 255, 245, 244, 236, 233, 225, 217, 203, 190, 176, 175, 161, 149, 136, 125, 114
	byte 102, 91, 81, 71, 60, 52, 43, 35, 28, 20, 19, 18, 12, 11, 5, 0
_tbl_nlsf_cb1_icdf_wb:
	byte 225, 204, 201, 184, 183, 175, 158, 154, 153, 135, 119, 115, 113, 110, 109, 99
	byte 98, 95, 79, 68, 52, 50, 48, 45, 43, 32, 31, 27, 18, 10, 3, 0
	byte 255, 251, 235, 230, 212, 201, 196, 182, 167, 166, 163, 151, 138, 124, 110, 104
	byte 90, 78, 76, 70, 69, 57, 45, 34, 24, 21, 11, 6, 5, 4, 3, 0
_tbl_nlsf_cb2_icdf_nb:
	byte 255, 254, 253, 238, 14, 3, 2, 1, 0, 255, 254, 252, 218, 35, 3, 2
	byte 1, 0, 255, 254, 250, 208, 59, 4, 2, 1, 0, 255, 254, 246, 194, 71
	byte 10, 2, 1, 0, 255, 252, 236, 183, 82, 8, 2, 1, 0, 255, 252, 235
	byte 180, 90, 17, 2, 1, 0, 255, 248, 224, 171, 97, 30, 4, 1, 0, 255
	byte 254, 236, 173, 95, 37, 7, 1, 0
_tbl_nlsf_cb2_icdf_wb:
	byte 255, 254, 253, 244, 12, 3, 2, 1, 0, 255, 254, 252, 224, 38, 3, 2
	byte 1, 0, 255, 254, 251, 209, 57, 4, 2, 1, 0, 255, 254, 244, 195, 69
	byte 4, 2, 1, 0, 255, 251, 232, 184, 84, 7, 2, 1, 0, 255, 254, 240
	byte 186, 86, 14, 2, 1, 0, 255, 254, 239, 178, 91, 30, 5, 1, 0, 255
	byte 248, 227, 177, 100, 19, 2, 1, 0
_tbl_nlsf_cb2_sel_nb:
	byte 16, 0, 0, 0, 0, 99, 66, 36, 36, 34, 36, 34, 34, 34, 34, 83
	byte 69, 36, 52, 34, 116, 102, 70, 68, 68, 176, 102, 68, 68, 34, 65, 85
	byte 68, 84, 36, 116, 141, 152, 139, 170, 132, 187, 184, 216, 137, 132, 249, 168
	byte 185, 139, 104, 102, 100, 68, 68, 178, 218, 185, 185, 170, 244, 216, 187, 187
	byte 170, 244, 187, 187, 219, 138, 103, 155, 184, 185, 137, 116, 183, 155, 152, 136
	byte 132, 217, 184, 184, 170, 164, 217, 171, 155, 139, 244, 169, 184, 185, 170, 164
	byte 216, 223, 218, 138, 214, 143, 188, 218, 168, 244, 141, 136, 155, 170, 168, 138
	byte 220, 219, 139, 164, 219, 202, 216, 137, 168, 186, 246, 185, 139, 116, 185, 219
	byte 185, 138, 100, 100, 134, 100, 102, 34, 68, 68, 100, 68, 168, 203, 221, 218
	byte 168, 167, 154, 136, 104, 70, 164, 246, 171, 137, 139, 137, 155, 218, 219, 139
_tbl_nlsf_cb2_sel_wb:
	byte 0, 0, 0, 0, 0, 0, 0, 1, 100, 102, 102, 68, 68, 36, 34, 96
	byte 164, 107, 158, 185, 180, 185, 139, 102, 64, 66, 36, 34, 34, 0, 1, 32
	byte 208, 139, 141, 191, 152, 185, 155, 104, 96, 171, 104, 166, 102, 102, 102, 132
	byte 1, 0, 0, 0, 0, 16, 16, 0, 80, 109, 78, 107, 185, 139, 103, 101
	byte 208, 212, 141, 139, 173, 153, 123, 103, 36, 0, 0, 0, 0, 0, 0, 1
	byte 48, 0, 0, 0, 0, 0, 0, 32, 68, 135, 123, 119, 119, 103, 69, 98
	byte 68, 103, 120, 118, 118, 102, 71, 98, 134, 136, 157, 184, 182, 153, 139, 134
	byte 208, 168, 248, 75, 189, 143, 121, 107, 32, 49, 34, 34, 34, 0, 17, 2
	byte 210, 235, 139, 123, 185, 137, 105, 134, 98, 135, 104, 182, 100, 183, 171, 134
	byte 100, 70, 68, 70, 66, 66, 34, 131, 64, 166, 102, 68, 36, 2, 1, 0
	byte 134, 166, 102, 68, 34, 34, 66, 132, 212, 246, 158, 139, 107, 107, 87, 102
	byte 100, 219, 125, 122, 137, 118, 103, 132, 114, 135, 137, 105, 171, 106, 50, 34
	byte 164, 214, 141, 143, 185, 151, 121, 103, 192, 34, 0, 0, 0, 0, 0, 1
	byte 208, 109, 74, 187, 134, 249, 159, 137, 102, 110, 154, 118, 87, 101, 119, 101
	byte 0, 2, 0, 36, 36, 66, 68, 35, 96, 164, 102, 100, 36, 0, 2, 33
	byte 167, 138, 174, 102, 100, 84, 2, 2, 100, 107, 120, 119, 36, 197, 24, 0
_tbl_nlsf_cb1_nb:
	byte 12, 35, 60, 83, 108, 132, 157, 180, 206, 228, 15, 32, 55, 77, 101, 125
	byte 151, 175, 201, 225, 19, 42, 66, 89, 114, 137, 162, 184, 209, 230, 12, 25
	byte 50, 72, 97, 120, 147, 172, 200, 223, 26, 44, 69, 90, 114, 135, 159, 180
	byte 205, 225, 13, 22, 53, 80, 106, 130, 156, 180, 205, 228, 15, 25, 44, 64
	byte 90, 115, 142, 168, 196, 222, 19, 24, 62, 82, 100, 120, 145, 168, 190, 214
	byte 22, 31, 50, 79, 103, 120, 151, 170, 203, 227, 21, 29, 45, 65, 106, 124
	byte 150, 171, 196, 224, 30, 49, 75, 97, 121, 142, 165, 186, 209, 229, 19, 25
	byte 52, 70, 93, 116, 143, 166, 192, 219, 26, 34, 62, 75, 97, 118, 145, 167
	byte 194, 217, 25, 33, 56, 70, 91, 113, 143, 165, 196, 223, 21, 34, 51, 72
	byte 97, 117, 145, 171, 196, 222, 20, 29, 50, 67, 90, 117, 144, 168, 197, 221
	byte 22, 31, 48, 66, 95, 117, 146, 168, 196, 222, 24, 33, 51, 77, 116, 134
	byte 158, 180, 200, 224, 21, 28, 70, 87, 106, 124, 149, 170, 194, 217, 26, 33
	byte 53, 64, 83, 117, 152, 173, 204, 225, 27, 34, 65, 95, 108, 129, 155, 174
	byte 210, 225, 20, 26, 72, 99, 113, 131, 154, 176, 200, 219, 34, 43, 61, 78
	byte 93, 114, 155, 177, 205, 229, 23, 29, 54, 97, 124, 138, 163, 179, 209, 229
	byte 30, 38, 56, 89, 118, 129, 158, 178, 200, 231, 21, 29, 49, 63, 85, 111
	byte 142, 163, 193, 222, 27, 48, 77, 103, 133, 158, 179, 196, 215, 232, 29, 47
	byte 74, 99, 124, 151, 176, 198, 220, 237, 33, 42, 61, 76, 93, 121, 155, 174
	byte 207, 225, 29, 53, 87, 112, 136, 154, 170, 188, 208, 227, 24, 30, 52, 84
	byte 131, 150, 166, 186, 203, 229, 37, 48, 64, 84, 104, 118, 156, 177, 201, 230
_tbl_nlsf_cb1_wb:
	byte 7, 23, 38, 54, 69, 85, 100, 116, 131, 147, 162, 178, 193, 208, 223, 239
	byte 13, 25, 41, 55, 69, 83, 98, 112, 127, 142, 157, 171, 187, 203, 220, 236
	byte 15, 21, 34, 51, 61, 78, 92, 106, 126, 136, 152, 167, 185, 205, 225, 240
	byte 10, 21, 36, 50, 63, 79, 95, 110, 126, 141, 157, 173, 189, 205, 221, 237
	byte 17, 20, 37, 51, 59, 78, 89, 107, 123, 134, 150, 164, 184, 205, 224, 240
	byte 10, 15, 32, 51, 67, 81, 96, 112, 129, 142, 158, 173, 189, 204, 220, 236
	byte 8, 21, 37, 51, 65, 79, 98, 113, 126, 138, 155, 168, 179, 192, 209, 218
	byte 12, 15, 34, 55, 63, 78, 87, 108, 118, 131, 148, 167, 185, 203, 219, 236
	byte 16, 19, 32, 36, 56, 79, 91, 108, 118, 136, 154, 171, 186, 204, 220, 237
	byte 11, 28, 43, 58, 74, 89, 105, 120, 135, 150, 165, 180, 196, 211, 226, 241
	byte 6, 16, 33, 46, 60, 75, 92, 107, 123, 137, 156, 169, 185, 199, 214, 225
	byte 11, 19, 30, 44, 57, 74, 89, 105, 121, 135, 152, 169, 186, 202, 218, 234
	byte 12, 19, 29, 46, 57, 71, 88, 100, 120, 132, 148, 165, 182, 199, 216, 233
	byte 17, 23, 35, 46, 56, 77, 92, 106, 123, 134, 152, 167, 185, 204, 222, 237
	byte 14, 17, 45, 53, 63, 75, 89, 107, 115, 132, 151, 171, 188, 206, 221, 240
	byte 9, 16, 29, 40, 56, 71, 88, 103, 119, 137, 154, 171, 189, 205, 222, 237
	byte 16, 19, 36, 48, 57, 76, 87, 105, 118, 132, 150, 167, 185, 202, 218, 236
	byte 12, 17, 29, 54, 71, 81, 94, 104, 126, 136, 149, 164, 182, 201, 221, 237
	byte 15, 28, 47, 62, 79, 97, 115, 129, 142, 155, 168, 180, 194, 208, 223, 238
	byte 8, 14, 30, 45, 62, 78, 94, 111, 127, 143, 159, 175, 192, 207, 223, 239
	byte 17, 30, 49, 62, 79, 92, 107, 119, 132, 145, 160, 174, 190, 204, 220, 235
	byte 14, 19, 36, 45, 61, 76, 91, 108, 121, 138, 154, 172, 189, 205, 222, 238
	byte 12, 18, 31, 45, 60, 76, 91, 107, 123, 138, 154, 171, 187, 204, 221, 236
	byte 13, 17, 31, 43, 53, 70, 83, 103, 114, 131, 149, 167, 185, 203, 220, 237
	byte 17, 22, 35, 42, 58, 78, 93, 110, 125, 139, 155, 170, 188, 206, 224, 240
	byte 8, 15, 34, 50, 67, 83, 99, 115, 131, 146, 162, 178, 193, 209, 224, 239
	byte 13, 16, 41, 66, 73, 86, 95, 111, 128, 137, 150, 163, 183, 206, 225, 241
	byte 17, 25, 37, 52, 63, 75, 92, 102, 119, 132, 144, 160, 175, 191, 212, 231
	byte 19, 31, 49, 65, 83, 100, 117, 133, 147, 161, 174, 187, 200, 213, 227, 242
	byte 18, 31, 52, 68, 88, 103, 117, 126, 138, 149, 163, 177, 192, 207, 223, 239
	byte 16, 29, 47, 61, 76, 90, 106, 119, 133, 147, 161, 176, 193, 209, 224, 240
	byte 15, 21, 35, 50, 61, 73, 86, 97, 110, 119, 129, 141, 175, 198, 218, 237
_tbl_nlsf_pred_nb_q8:
	byte 179, 138, 140, 148, 151, 149, 153, 151, 163, 116, 67, 82, 59, 92, 72, 100
	byte 89, 92
_tbl_nlsf_pred_wb_q8:
	byte 175, 148, 160, 176, 178, 173, 174, 164, 177, 174, 196, 182, 198, 192, 182, 68
	byte 62, 66, 60, 72, 117, 85, 90, 118, 136, 151, 142, 160, 142, 155
_tbl_ordering16:
	byte 0, 15, 8, 7, 4, 11, 12, 3, 2, 13, 10, 5, 6, 9, 14, 1
_tbl_ordering10:
	byte 0, 9, 6, 3, 4, 5, 8, 1, 2, 7
_tbl_pitch_lag_icdf:
	byte 253, 250, 244, 233, 212, 182, 150, 131, 120, 110, 98, 85, 72, 60, 49, 40
	byte 32, 25, 19, 15, 13, 11, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
_tbl_pitch_delta_icdf:
	byte 210, 208, 206, 203, 199, 193, 183, 168, 142, 104, 74, 52, 37, 27, 20, 14
	byte 10, 6, 4, 2, 0
_tbl_pitch_contour_nb20_icdf:
	byte 188, 176, 155, 138, 119, 97, 67, 43, 26, 10, 0
_tbl_pitch_contour_nb10_icdf:
	byte 113, 63, 0
_tbl_pitch_contour_wb20_icdf:
	byte 223, 201, 183, 167, 152, 138, 124, 111, 98, 88, 79, 70, 62, 56, 50, 44
	byte 39, 35, 31, 27, 24, 21, 18, 16, 14, 12, 10, 8, 6, 4, 3, 2
	byte 1, 0
_tbl_pitch_contour_wb10_icdf:
	byte 165, 119, 80, 61, 47, 35, 27, 20, 14, 9, 4, 0
_tbl_pitch_cb_nb20:
	byte 0, 2, 255, 255, 255, 0, 0, 1, 1, 0, 1, 0, 1, 0, 0, 0
	byte 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0
	byte 0, 0, 255, 2, 1, 0, 1, 1, 0, 0, 255, 255
_tbl_pitch_cb_nb10:
	byte 0, 1, 0, 0, 0, 1
_tbl_pitch_cb_wb20:
	byte 0, 0, 1, 255, 0, 1, 255, 0, 255, 1, 254, 2, 254, 254, 2, 253
	byte 2, 3, 253, 252, 3, 252, 4, 4, 251, 5, 250, 251, 6, 249, 6, 5
	byte 8, 247, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 255, 1, 0, 0
	byte 1, 255, 0, 1, 255, 255, 1, 255, 2, 1, 255, 2, 254, 254, 2, 254
	byte 2, 2, 3, 253, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0
	byte 0, 1, 255, 1, 0, 0, 2, 1, 255, 2, 255, 255, 2, 255, 2, 2
	byte 255, 3, 254, 254, 254, 3, 0, 1, 0, 0, 1, 0, 1, 255, 2, 255
	byte 2, 255, 2, 3, 254, 3, 254, 254, 4, 4, 253, 5, 253, 252, 6, 252
	byte 6, 5, 251, 8, 250, 251, 249, 9
_tbl_pitch_cb_wb10:
	byte 0, 0, 1, 255, 1, 255, 2, 254, 2, 254, 3, 253, 0, 1, 0, 1
	byte 255, 2, 255, 2, 254, 3, 254, 3
_tbl_ltp_per_icdf:
	byte 179, 99, 0
_tbl_ltp_gain0_icdf:
	byte 71, 56, 43, 30, 21, 12, 6, 0
_tbl_ltp_gain1_icdf:
	byte 199, 165, 144, 124, 109, 96, 84, 71, 61, 51, 42, 32, 23, 15, 8, 0
_tbl_ltp_gain2_icdf:
	byte 241, 225, 211, 199, 187, 175, 164, 153, 142, 132, 123, 114, 105, 96, 88, 80
	byte 72, 64, 57, 50, 44, 38, 33, 29, 24, 20, 16, 12, 9, 5, 2, 0
_tbl_ltp_vq0_q7:
	byte 4, 6, 24, 7, 5, 0, 0, 2, 0, 0, 12, 28, 41, 13, 252, 247
	byte 15, 42, 25, 14, 1, 254, 62, 41, 247, 246, 37, 65, 252, 3, 250, 4
	byte 66, 7, 248, 16, 14, 38, 253, 33
_tbl_ltp_vq1_q7:
	byte 13, 22, 39, 23, 12, 255, 36, 64, 27, 250, 249, 10, 55, 43, 17, 1
	byte 1, 8, 1, 1, 6, 245, 74, 53, 247, 244, 55, 76, 244, 8, 253, 3
	byte 93, 27, 252, 26, 39, 59, 3, 248, 2, 0, 77, 11, 9, 248, 22, 44
	byte 250, 7, 40, 9, 26, 3, 9, 249, 20, 101, 249, 4, 3, 248, 42, 26
	byte 0, 241, 33, 68, 2, 23, 254, 55, 46, 254, 15, 3, 255, 21, 16, 41
_tbl_ltp_vq2_q7:
	byte 250, 27, 61, 39, 5, 245, 42, 88, 4, 1, 254, 60, 65, 6, 252, 255
	byte 251, 73, 56, 1, 247, 19, 94, 29, 247, 0, 12, 99, 6, 4, 8, 237
	byte 102, 46, 243, 3, 2, 13, 3, 2, 9, 235, 84, 72, 238, 245, 46, 104
	byte 234, 8, 18, 38, 48, 23, 0, 240, 70, 83, 235, 11, 5, 245, 117, 22
	byte 248, 250, 23, 117, 244, 3, 3, 248, 95, 28, 4, 246, 15, 77, 60, 241
	byte 255, 4, 124, 2, 252, 3, 38, 84, 24, 231, 2, 13, 42, 13, 31, 21
	byte 252, 56, 46, 255, 255, 35, 79, 243, 19, 249, 65, 88, 247, 242, 20, 4
	byte 81, 49, 227, 20, 0, 75, 3, 239, 5, 247, 44, 92, 248, 1, 253, 22
	byte 69, 31, 250, 95, 41, 244, 5, 39, 67, 16, 252, 1, 0, 250, 120, 55
	byte 220, 243, 44, 122, 4, 232, 81, 5, 11, 3, 7, 2, 0, 9, 10, 88
_tbl_ltp_scale_icdf:
	byte 128, 64, 0
_tbl_rate_levels_icdf:
	byte 241, 190, 178, 132, 87, 74, 41, 14, 0, 223, 193, 157, 140, 106, 57, 39
	byte 18, 0
_tbl_pulses_icdf:
	byte 125, 51, 26, 18, 15, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2
	byte 1, 0, 198, 105, 45, 22, 15, 12, 11, 10, 9, 8, 7, 6, 5, 4
	byte 3, 2, 1, 0, 213, 162, 116, 83, 59, 43, 32, 24, 18, 15, 12, 9
	byte 7, 6, 5, 3, 2, 0, 239, 187, 116, 59, 28, 16, 11, 10, 9, 8
	byte 7, 6, 5, 4, 3, 2, 1, 0, 250, 229, 188, 135, 86, 51, 30, 19
	byte 13, 10, 8, 6, 5, 4, 3, 2, 1, 0, 249, 235, 213, 185, 156, 128
	byte 103, 83, 66, 53, 42, 33, 26, 21, 17, 13, 10, 0, 254, 249, 235, 206
	byte 164, 118, 77, 46, 27, 16, 10, 7, 5, 4, 3, 2, 1, 0, 255, 253
	byte 249, 239, 220, 191, 156, 119, 85, 57, 37, 23, 15, 10, 6, 4, 2, 0
	byte 255, 253, 251, 246, 237, 223, 203, 179, 152, 124, 98, 75, 55, 40, 29, 21
	byte 15, 0, 255, 254, 253, 247, 220, 162, 106, 67, 42, 28, 18, 12, 9, 6
	byte 4, 3, 2, 0
_tbl_shell_offsets:
	byte 0, 0, 2, 5, 9, 14, 20, 27, 35, 44, 54, 65, 77, 90, 104, 119
	byte 135
_tbl_shell_tab0:
	byte 128, 0, 214, 42, 0, 235, 128, 21, 0, 244, 184, 72, 11, 0, 248, 214
	byte 128, 42, 7, 0, 248, 225, 170, 80, 25, 5, 0, 251, 236, 198, 126, 54
	byte 18, 3, 0, 250, 238, 211, 159, 82, 35, 15, 5, 0, 250, 231, 203, 168
	byte 128, 88, 53, 25, 6, 0, 252, 238, 216, 185, 148, 108, 71, 40, 18, 4
	byte 0, 253, 243, 225, 199, 166, 128, 90, 57, 31, 13, 3, 0, 254, 246, 233
	byte 212, 183, 147, 109, 73, 44, 23, 10, 2, 0, 255, 250, 240, 223, 198, 166
	byte 128, 90, 58, 33, 16, 6, 1, 0, 255, 251, 244, 231, 210, 181, 146, 110
	byte 75, 46, 25, 12, 5, 1, 0, 255, 253, 248, 238, 221, 196, 164, 128, 92
	byte 60, 35, 18, 8, 3, 1, 0, 255, 253, 249, 242, 229, 208, 180, 146, 110
	byte 76, 48, 27, 14, 7, 3, 1, 0
_tbl_shell_tab1:
	byte 129, 0, 207, 50, 0, 236, 129, 20, 0, 245, 185, 72, 10, 0, 249, 213
	byte 129, 42, 6, 0, 250, 226, 169, 87, 27, 4, 0, 251, 233, 194, 130, 62
	byte 20, 4, 0, 250, 236, 207, 160, 99, 47, 17, 3, 0, 255, 240, 217, 182
	byte 131, 81, 41, 11, 1, 0, 255, 254, 233, 201, 159, 107, 61, 20, 2, 1
	byte 0, 255, 249, 233, 206, 170, 128, 86, 50, 23, 7, 1, 0, 255, 250, 238
	byte 217, 186, 148, 108, 70, 39, 18, 6, 1, 0, 255, 252, 243, 226, 200, 166
	byte 128, 90, 56, 30, 13, 4, 1, 0, 255, 252, 245, 231, 209, 180, 146, 110
	byte 76, 47, 25, 11, 4, 1, 0, 255, 253, 248, 237, 219, 194, 163, 128, 93
	byte 62, 37, 19, 8, 3, 1, 0, 255, 254, 250, 241, 226, 205, 177, 145, 111
	byte 79, 51, 30, 15, 6, 2, 1, 0
_tbl_shell_tab2:
	byte 129, 0, 203, 54, 0, 234, 129, 23, 0, 245, 184, 73, 10, 0, 250, 215
	byte 129, 41, 5, 0, 252, 232, 173, 86, 24, 3, 0, 253, 240, 200, 129, 56
	byte 15, 2, 0, 253, 244, 217, 164, 94, 38, 10, 1, 0, 253, 245, 226, 189
	byte 132, 71, 27, 7, 1, 0, 253, 246, 231, 203, 159, 105, 56, 23, 6, 1
	byte 0, 255, 248, 235, 213, 179, 133, 85, 47, 19, 5, 1, 0, 255, 254, 243
	byte 221, 194, 159, 117, 70, 37, 12, 2, 1, 0, 255, 254, 248, 234, 208, 171
	byte 128, 85, 48, 22, 8, 2, 1, 0, 255, 254, 250, 240, 220, 189, 149, 107
	byte 67, 36, 16, 6, 2, 1, 0, 255, 254, 251, 243, 227, 201, 166, 128, 90
	byte 55, 29, 13, 5, 2, 1, 0, 255, 254, 252, 246, 234, 213, 183, 147, 109
	byte 73, 43, 22, 10, 4, 2, 1, 0
_tbl_shell_tab3:
	byte 130, 0, 200, 58, 0, 231, 130, 26, 0, 244, 184, 76, 12, 0, 249, 214
	byte 130, 43, 6, 0, 252, 232, 173, 87, 24, 3, 0, 253, 241, 203, 131, 56
	byte 14, 2, 0, 254, 246, 221, 167, 94, 35, 8, 1, 0, 254, 249, 232, 193
	byte 130, 65, 23, 5, 1, 0, 255, 251, 239, 211, 162, 99, 45, 15, 4, 1
	byte 0, 255, 251, 243, 223, 186, 131, 74, 33, 11, 3, 1, 0, 255, 252, 245
	byte 230, 202, 158, 105, 57, 24, 8, 2, 1, 0, 255, 253, 247, 235, 214, 179
	byte 132, 84, 44, 19, 7, 2, 1, 0, 255, 254, 250, 240, 223, 196, 159, 112
	byte 69, 36, 15, 6, 2, 1, 0, 255, 254, 253, 245, 231, 209, 176, 136, 93
	byte 55, 27, 11, 3, 2, 1, 0, 255, 254, 253, 252, 239, 221, 194, 158, 117
	byte 76, 42, 18, 4, 3, 2, 1, 0
_tbl_lsb_icdf:
	byte 120, 0
_tbl_sign_icdf:
	byte 254, 49, 67, 77, 82, 93, 99, 198, 11, 18, 24, 31, 36, 45, 255, 46
	byte 66, 78, 87, 94, 104, 208, 14, 21, 32, 42, 51, 66, 255, 94, 104, 109
	byte 112, 115, 118, 248, 53, 69, 80, 88, 95, 102
	align 2
_tbl_stereo_pred_quant_q13:
	word 51804, 55486, 57270, 58010, 59036, 60536, 62586, 64716, 820, 2950, 5000, 6500
	word 7526, 8266, 10050, 13732
_tbl_cos_tab_q12:
	word 8192, 8190, 8182, 8170, 8152, 8130, 8104, 8072, 8034, 7994, 7946, 7896
	word 7840, 7778, 7714, 7644, 7568, 7490, 7406, 7318, 7226, 7128, 7026, 6922
	word 6812, 6698, 6580, 6458, 6332, 6204, 6070, 5934, 5792, 5648, 5502, 5352
	word 5198, 5040, 4880, 4718, 4552, 4382, 4212, 4038, 3862, 3684, 3502, 3320
	word 3136, 2948, 2760, 2570, 2378, 2186, 1990, 1794, 1598, 1400, 1202, 1002
	word 802, 602, 402, 202, 0, 65334, 65134, 64934, 64734, 64534, 64334, 64136
	word 63938, 63742, 63546, 63350, 63158, 62966, 62776, 62588, 62400, 62216, 62034, 61852
	word 61674, 61498, 61324, 61154, 60984, 60818, 60656, 60496, 60338, 60184, 60034, 59888
	word 59744, 59602, 59466, 59332, 59204, 59078, 58956, 58838, 58724, 58614, 58510, 58408
	word 58310, 58218, 58130, 58046, 57968, 57892, 57822, 57758, 57696, 57640, 57590, 57542
	word 57502, 57464, 57432, 57406, 57384, 57366, 57354, 57346, 57344
_tbl_nlsf_wght_nb_q9:
	word 2897, 2314, 2314, 2314, 2287, 2287, 2314, 2300, 2327, 2287, 2888, 2580
	word 2394, 2367, 2314, 2274, 2274, 2274, 2274, 2194, 2487, 2340, 2340, 2314
	word 2314, 2314, 2340, 2340, 2367, 2354, 3216, 2766, 2340, 2340, 2314, 2274
	word 2221, 2207, 2261, 2194, 2460, 2474, 2367, 2394, 2394, 2394, 2394, 2367
	word 2407, 2314, 3479, 3056, 2127, 2207, 2274, 2274, 2274, 2287, 2314, 2261
	word 3282, 3141, 2580, 2394, 2247, 2221, 2207, 2194, 2194, 2114, 4096, 3845
	word 2221, 2620, 2620, 2407, 2314, 2394, 2367, 2074, 3178, 3244, 2367, 2221
	word 2553, 2434, 2340, 2314, 2167, 2221, 3338, 3488, 2726, 2194, 2261, 2460
	word 2354, 2367, 2207, 2101, 2354, 2420, 2327, 2367, 2394, 2420, 2420, 2420
	word 2460, 2367, 3779, 3629, 2434, 2527, 2367, 2274, 2274, 2300, 2207, 2048
	word 3254, 3225, 2713, 2846, 2447, 2327, 2300, 2300, 2274, 2127, 3263, 3300
	word 2753, 2806, 2447, 2261, 2261, 2247, 2127, 2101, 2873, 2981, 2633, 2367
	word 2407, 2354, 2194, 2247, 2247, 2114, 3225, 3197, 2633, 2580, 2274, 2181
	word 2247, 2221, 2221, 2141, 3178, 3310, 2740, 2407, 2274, 2274, 2274, 2287
	word 2194, 2114, 3141, 3272, 2460, 2061, 2287, 2500, 2367, 2487, 2434, 2181
	word 3507, 3282, 2314, 2700, 2647, 2474, 2367, 2394, 2340, 2127, 3423, 3535
	word 3038, 3056, 2300, 1950, 2221, 2274, 2274, 2274, 3404, 3366, 2087, 2687
	word 2873, 2354, 2420, 2274, 2474, 2540, 3760, 3488, 1950, 2660, 2897, 2527
	word 2394, 2367, 2460, 2261, 3028, 3272, 2740, 2888, 2740, 2154, 2127, 2287
	word 2234, 2247, 3695, 3657, 2025, 1969, 2660, 2700, 2580, 2500, 2327, 2367
	word 3207, 3413, 2354, 2074, 2888, 2888, 2340, 2487, 2247, 2167, 3338, 3366
	word 2846, 2780, 2327, 2154, 2274, 2287, 2114, 2061, 2327, 2300, 2181, 2167
	word 2181, 2367, 2633, 2700, 2700, 2553, 2407, 2434, 2221, 2261, 2221, 2221
	word 2340, 2420, 2607, 2700, 3038, 3244, 2806, 2888, 2474, 2074, 2300, 2314
	word 2354, 2380, 2221, 2154, 2127, 2287, 2500, 2793, 2793, 2620, 2580, 2367
	word 3676, 3713, 2234, 1838, 2181, 2753, 2726, 2673, 2513, 2207, 2793, 3160
	word 2726, 2553, 2846, 2513, 2181, 2394, 2221, 2181
_tbl_nlsf_wght_wb_q9:
	word 3657, 2925, 2925, 2925, 2925, 2925, 2925, 2925, 2925, 2925, 2925, 2925
	word 2963, 2963, 2925, 2846, 3216, 3085, 2972, 3056, 3056, 3010, 3010, 3010
	word 2963, 2963, 3010, 2972, 2888, 2846, 2846, 2726, 3920, 4014, 2981, 3207
	word 3207, 2934, 3056, 2846, 3122, 3244, 2925, 2846, 2620, 2553, 2780, 2925
	word 3516, 3197, 3010, 3103, 3019, 2888, 2925, 2925, 2925, 2925, 2888, 2888
	word 2888, 2888, 2888, 2753, 5054, 5054, 2934, 3573, 3385, 3056, 3085, 2793
	word 3160, 3160, 2972, 2846, 2513, 2540, 2753, 2888, 4428, 4149, 2700, 2753
	word 2972, 3010, 2925, 2846, 2981, 3019, 2925, 2925, 2925, 2925, 2888, 2726
	word 3620, 3019, 2972, 3056, 3056, 2873, 2806, 3056, 3216, 3047, 2981, 3291
	word 3291, 2981, 3310, 2991, 5227, 5014, 2540, 3338, 3526, 3385, 3197, 3094
	word 3376, 2981, 2700, 2647, 2687, 2793, 2846, 2673, 5081, 5174, 4615, 4428
	word 2460, 2897, 3047, 3207, 3169, 2687, 2740, 2888, 2846, 2793, 2846, 2700
	word 3122, 2888, 2963, 2925, 2925, 2925, 2925, 2963, 2963, 2963, 2963, 2925
	word 2925, 2963, 2963, 2963, 4202, 3207, 2981, 3103, 3010, 2888, 2888, 2925
	word 2972, 2873, 2916, 3019, 2972, 3010, 3197, 2873, 3760, 3760, 3244, 3103
	word 2981, 2888, 2925, 2888, 2972, 2934, 2793, 2793, 2846, 2888, 2888, 2660
	word 3854, 4014, 3207, 3122, 3244, 2934, 3047, 2963, 2963, 3085, 2846, 2793
	word 2793, 2793, 2793, 2580, 3845, 4080, 3357, 3516, 3094, 2740, 3010, 2934
	word 3122, 3085, 2846, 2846, 2647, 2647, 2846, 2806, 5147, 4894, 3225, 3845
	word 3441, 3169, 2897, 3413, 3451, 2700, 2580, 2673, 2740, 2846, 2806, 2753
	word 4109, 3789, 3291, 3160, 2925, 2888, 2888, 2925, 2793, 2740, 2793, 2740
	word 2793, 2846, 2888, 2806, 5081, 5054, 3047, 3545, 3244, 3056, 3085, 2944
	word 3103, 2897, 2740, 2740, 2740, 2846, 2793, 2620, 4309, 4309, 2860, 2527
	word 3207, 3376, 3376, 3075, 3075, 3376, 3056, 2846, 2647, 2580, 2726, 2753
	word 3056, 2916, 2806, 2888, 2740, 2687, 2897, 3103, 3150, 3150, 3216, 3169
	word 3056, 3010, 2963, 2846, 4375, 3882, 2925, 2888, 2846, 2888, 2846, 2846
	word 2888, 2888, 2888, 2846, 2888, 2925, 2888, 2846, 2981, 2916, 2916, 2981
	word 2981, 3056, 3122, 3216, 3150, 3056, 3010, 2972, 2972, 2972, 2925, 2740
	word 4229, 4149, 3310, 3347, 2925, 2963, 2888, 2981, 2981, 2846, 2793, 2740
	word 2846, 2846, 2846, 2793, 4080, 4014, 3103, 3010, 2925, 2925, 2925, 2888
	word 2925, 2925, 2846, 2846, 2846, 2793, 2888, 2780, 4615, 4575, 3169, 3441
	word 3207, 2981, 2897, 3038, 3122, 2740, 2687, 2687, 2687, 2740, 2793, 2700
	word 4149, 4269, 3789, 3657, 2726, 2780, 2888, 2888, 3010, 2972, 2925, 2846
	word 2687, 2687, 2793, 2888, 4215, 3554, 2753, 2846, 2846, 2888, 2888, 2888
	word 2925, 2925, 2888, 2925, 2925, 2925, 2963, 2888, 5174, 4921, 2261, 3432
	word 3789, 3479, 3347, 2846, 3310, 3479, 3150, 2897, 2460, 2487, 2753, 2925
	word 3451, 3685, 3122, 3197, 3357, 3047, 3207, 3207, 2981, 3216, 3085, 2925
	word 2925, 2687, 2540, 2434, 2981, 3010, 2793, 2793, 2740, 2793, 2846, 2972
	word 3056, 3103, 3150, 3150, 3150, 3103, 3010, 3010, 2944, 2873, 2687, 2726
	word 2780, 3010, 3432, 3545, 3357, 3244, 3056, 3010, 2963, 2925, 2888, 2846
	word 3019, 2944, 2897, 3010, 3010, 2972, 3019, 3103, 3056, 3056, 3010, 2888
	word 2846, 2925, 2925, 2888, 3920, 3967, 3010, 3197, 3357, 3216, 3291, 3291
	word 3479, 3704, 3441, 2726, 2181, 2460, 2580, 2607
_tbl_nlsf_delta_min_nb_q15:
	word 250, 3, 6, 3, 3, 3, 4, 3, 3, 3, 461
_tbl_nlsf_delta_min_wb_q15:
	word 100, 3, 40, 3, 3, 3, 5, 14, 14, 10, 11, 3
	word 8, 9, 7, 3, 347
_tbl_ltp_scale_q14:
	word 15565, 12288, 8192
	align 4
_tbl_poly_8k:
	dword 0x3B9E25B8, 0xBCD58F7D, 0x3D7AD266, 0x3F6B8614, 0x3D7AD266, 0xBCD58F7D, 0x3B9E25B8, 0x80000000
	dword 0x3A9BFB96, 0xBA5FC356, 0xBD338E04, 0x3F60E8A4, 0x3E5B243A, 0xBD71A566, 0x3C24F85C, 0xB9069DA5
	dword 0xBA0C6B7B, 0x3C5BDFC1, 0xBDC9363D, 0x3F431D22, 0x3ECC8F0C, 0xBDBAB740, 0x3C7B7163, 0xBA04882C
	dword 0xBA5E3AB6, 0x3C9129B5, 0xBDE0177C, 0x3F17B130, 0x3F17B130, 0xBDE0177C, 0x3C9129B5, 0xBA5E3AB6
	dword 0xBA04882C, 0x3C7B7163, 0xBDBAB740, 0x3ECC8F0C, 0x3F431D22, 0xBDC9363D, 0x3C5BDFC1, 0xBA0C6B7B
	dword 0xB9069DA5, 0x3C24F85C, 0xBD71A566, 0x3E5B243A, 0x3F60E8A4, 0xBD338E04, 0xBA5FC356, 0x3A9BFB96
_tbl_poly_12k:
	dword 0x3B9E25B8, 0xBCD58F7D, 0x3D7AD266, 0x3F6B8614, 0x3D7AD266, 0xBCD58F7D, 0x3B9E25B8, 0x80000000
	dword 0x38E0FDF3, 0x3BFB4B07, 0xBD9DEEA6, 0x3F54214E, 0x3E9BAC9E, 0xBD9B75D2, 0x3C52A9AB, 0xB99A9795
	dword 0xBA5E3AB6, 0x3C9129B5, 0xBDE0177C, 0x3F17B130, 0x3F17B130, 0xBDE0177C, 0x3C9129B5, 0xBA5E3AB6
	dword 0xB99A9795, 0x3C52A9AB, 0xBD9B75D2, 0x3E9BAC9E, 0x3F54214E, 0xBD9DEEA6, 0x3BFB4B07, 0x38E0FDF3
_tbl_poly_16k:
	dword 0x3B9E25B8, 0xBCD58F7D, 0x3D7AD266, 0x3F6B8614, 0x3D7AD266, 0xBCD58F7D, 0x3B9E25B8, 0x80000000
	dword 0xBA0C6B7B, 0x3C5BDFC1, 0xBDC9363D, 0x3F431D22, 0x3ECC8F0C, 0xBDBAB740, 0x3C7B7163, 0xBA04882C
	dword 0xBA04882C, 0x3C7B7163, 0xBDBAB740, 0x3ECC8F0C, 0x3F431D22, 0xBDC9363D, 0x3C5BDFC1, 0xBA0C6B7B
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// _zero_mem(dst: *u8, bytes: usize)
_zero_mem:
	do
		let dst @ abi.arg0, nbytes @ abi.arg1
		let t0 @ abi.t0

		t0 = 0
		while nbytes >=u 8 do
			mem64[dst] = t0
			dst += 8
			nbytes -= 8
		end
		while nbytes >u 0 do
			mem8[dst] = t0
			dst += 1
			nbytes -= 1
		end
		ret
	end

// _sar64(val: i64, shift: u32) -> i64
_sar64:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let t0 @ abi.t0, res @ abi.ret0

		if_arch aarch64
			asr @res, @val, @sh
		elseif_arch x86_64
			mov @t0, @val
			mov rcx, @sh
			sar @t0, cl
			mov @res, @t0
		end
		ret
	end

// _shl64(val: u64, shift: u32) -> u64
_shl64:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let t0 @ abi.t0, res @ abi.ret0

		if_arch aarch64
			lsl @res, @val, @sh
		elseif_arch x86_64
			mov @t0, @val
			mov rcx, @sh
			shl @t0, cl
			mov @res, @t0
		end
		ret
	end

// _sdiv64(num: i64, den: i64) -> i64 (0 if den == 0)
_sdiv64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let t0 @ abi.t0, res @ abi.ret0

		if den == 0 then
			res = 0
			ret
		end
		if_arch aarch64
			sdiv @res, @num, @den
		elseif_arch x86_64
			mov @t0, @den
			mov rax, @num
			cqo
			idiv @t0
		end
		ret
	end

// _clz32(val: u32) -> u32 (32 if val == 0)
_clz32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		t0:32 := a0:32
		if t0 == 0 then
			res = 32
			ret
		end
		res = 0
		movi @t1, 0x80000000
		while res <u 32 do
			a1 = t0
			a1 &= t1
			if a1 ~= 0 then
				ret
			end
			t0 <<= 1
			res += 1
		end
		ret
	end

// _log2lin(in_log_q7: i32) -> i32 (RFC 6716 §4.2.7.4 silk_log2lin)
_log2lin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_in @ abi.s0, p_out @ abi.s1, p_frac @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			p_in = sext32(a0)
			if p_in <s 0 then
				res = 0
				goto .l2l_done
			end
			if p_in >s 3967 then
				movi @res, 0x7FFFFFFF
				goto .l2l_done
			end

			a1 = p_in
			a1 >>= 7
			a0 = 1
			invoke _shl64
			p_out = res

			p_frac = p_in
			p_frac &= 127

			t0 = 128
			t0 -= p_frac
			t0 *= p_frac
			movi @t1, -174
			t0 *= t1
			a0 = t0
			a1 = 16
			invoke _sar64
			res += p_frac

			res *= p_out
			a0 := res
			a1 = 7
			invoke _sar64
			res += p_out

			movi @t0, 0x7FFFFFFF
			if res >s t0 then
				res = t0
			end
			.l2l_done:
		end
		ret
	end

// _clamp_f64_to_f32(val_f64: u64) -> u32 (anti-denormal flush + clamp to [-1.0, 1.0])
_clamp_f64_to_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let v_cur @ abi.s0

		frame save abi.lr, abi.s0, align 16
			v_cur = a0
			invoke fb.is_finite
			if res == 0 then
				res = 0
				goto .cf_done
			end

			a0 = v_cur
			invoke fb.abs
			a0 := res
			movi @a1, _F64_DENORM_THRESH
			invoke fb.cmp_lt
			if res ~= 0 then
				res = 0
				goto .cf_done
			end

			a0 = v_cur
			movi @a1, fb.NEG_ONE
			invoke fb.cmp_lt
			if res ~= 0 then
				movi @v_cur, fb.NEG_ONE
			else
				a0 = v_cur
				movi @a1, fb.ONE
				invoke fb.cmp_gt
				if res ~= 0 then
					movi @v_cur, fb.ONE
				end
			end

			a0 = v_cur
			invoke fb.to_f32
			.cf_done:
		end
		ret
	end

// ============================================================================
// Public Lifecycle: query_scratch, init, reset
// ============================================================================

query_scratch:
	do
		let res @ abi.ret0
		movi @res, _SCRATCH_SIZE
		ret
	end

// reset(dec: *SilkDecoder)
reset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let p_dec @ abi.s0, p_scr @ abi.s1, k_idx @ abi.s2

		if a0 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			p_dec = a0
			p_scr = mem64[p_dec + SilkDecoder.scratch]

			t0 = 0
			mem32[p_dec + SilkDecoder.loss_count] = t0:32
			mem32[p_dec + SilkDecoder.prev_signal_type] = t0:32
			mem32[p_dec + SilkDecoder.prev_signal_type + 4] = t0:32
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13] = t0:32
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13 + 4] = t0:32

			t0 = 100
			mem32[p_dec + SilkDecoder.lag_prev] = t0:32
			mem32[p_dec + SilkDecoder.lag_prev + 4] = t0:32

			t0 = 10
			mem32[p_dec + SilkDecoder.last_gain_idx] = t0:32
			mem32[p_dec + SilkDecoder.last_gain_idx + 4] = t0:32

			movi @t0, 65536
			mem32[p_dec + SilkDecoder.prev_gain_q16] = t0:32
			mem32[p_dec + SilkDecoder.prev_gain_q16 + 4] = t0:32

			movi @t0, 0x12345678
			mem32[p_dec + SilkDecoder.rng_state] = t0:32

			if p_scr ~= 0 then
				a0 = p_scr
				movi @a1, _SCRATCH_SIZE
				invoke _zero_mem

				// first_frame_after_reset[0..1] = 1
				movi @t0, _SCR_STEREO_STATE
				t0 += p_scr
				t1 = 1
				mem32[t0 + _ST_FIRST_RESET] = t1:32
				mem32[t0 + _ST_FIRST_RESET + 4] = t1:32
			end
		end
		ret
	end

// init(dec: *SilkDecoder, channels: u32, scratch: *u8, scratch_len: usize) -> i32
init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let res @ abi.ret0
		let p_dec @ abi.s0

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
		movi @t0, _SCRATCH_SIZE
		if a3 <u t0 then
			res = at.Status.BUFFER
			ret
		end

		frame save abi.lr, abi.s0, align 16
			p_dec = a0
			mem64[p_dec + SilkDecoder.scratch] = a2
			mem64[p_dec + SilkDecoder.scratch_len] = a3
			mem32[p_dec + SilkDecoder.channels] = a1:32
			t0 = 0
			mem32[p_dec + SilkDecoder.fs_khz] = t0:32
			t0 = 1
			mem32[p_dec + SilkDecoder.initialized] = t0:32
			t0 = 0
			mem32[p_dec + SilkDecoder._pad] = t0:32

			a0 = p_dec
			invoke reset
			res = at.Status.OK
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.5 LPC Bandwidth Expansion, Schur Stability & NLSF2A
// ============================================================================

// _bwexpander_32(ar: *i32, d: u32, chirp_q16: i32)
_bwexpander_32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let res @ abi.ret0
		let p_ar @ abi.s0, p_d @ abi.s1, p_chirp @ abi.s2, p_cm1 @ abi.s3, p_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p_ar = a0
			p_d = a1
			p_chirp = sext32(a2)
			p_cm1 = p_chirp
			movi @t0, 65536
			p_cm1 -= t0

			p_i = 0
			while p_i <u p_d do
				a0 = mem32[p_ar + p_i * 4]
				a0 = sext32(a0)
				a0 *= p_chirp
				a1 = 16
				invoke _sar64
				mem32[p_ar + p_i * 4] = res:32

				t0 = p_d
				t0 -= 1
				if p_i <u t0 then
					a0 = p_chirp
					a0 *= p_cm1
					movi @t0, 32768
					a0 += t0
					a1 = 16
					invoke _sar64
					p_chirp += res
				end
				p_i += 1
			end
		end
		ret
	end

// _lpc_inv_pred_gain(a_q12: *i32, order: u32) -> i32 (0 if unstable, else invGain_Q30)
_lpc_inv_pred_gain:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_k @ abi.s0, p_n @ abi.s1, inv_g @ abi.s2, rc_q31 @ abi.s3, rc_m2 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(atmp: i32[16], mult2q: u64, tmp1: u64, tmp2: u64, tmp3: u64), align 16
			// DC_resp check & convert Q12 -> QA=24
			t0 = 0
			p_k = 0
			addr_stack @a2, frame.atmp
			while p_k <u a1 do
				t1 = mem32[a0 + p_k * 4]
				t1 = sext32(t1)
				t0 += t1
				t1 <<= 12
				mem32[a2 + p_k * 4] = t1:32
				p_k += 1
			end
			movi @t1, 4096
			if t0 >=s t1 then
				res = 0
				goto .ipg_done
			end

			movi @inv_g, 0x40000000
			p_k = a1
			p_k -= 1
			.ipg_k_loop:
			if p_k == 0 then
				goto .ipg_k0
			end

			addr_stack @a2, frame.atmp
			t0 = mem32[a2 + p_k * 4]
			t0 = sext32(t0)
			movi @t1, 16773022
			if t0 >s t1 then
				res = 0
				goto .ipg_done
			end
			movi @t1, -16773022
			if t0 <s t1 then
				res = 0
				goto .ipg_done
			end

			// rc_Q31 = -(A_QA[k] << 7)
			rc_q31 = t0
			rc_q31 <<= 7
			rc_q31 = -rc_q31

			// rc_mult1_Q30 = (1 << 30) - ((rc_Q31 * rc_Q31) >> 32)
			a0 = rc_q31
			a0 *= rc_q31
			a1 = 32
			invoke _sar64
			movi @t0, 0x40000000
			t0 -= res
			if t0 <=s 0 then
				res = 0
				goto .ipg_done
			end
			mem64[stack + frame.tmp1] = t0

			// invGain_Q30 = ((invGain_Q30 * rc_mult1_Q30) >> 32) << 2
			a0 = inv_g
			a0 *= t0
			a1 = 32
			invoke _sar64
			inv_g = res
			inv_g <<= 2
			movi @t1, 107374
			if inv_g <s t1 then
				res = 0
				goto .ipg_done
			end

			// mult2Q = 32 - clz32(|rc_mult1_Q30|)
			a0 = mem64[stack + frame.tmp1]
			invoke _clz32
			t0 = 32
			t0 -= res
			mem64[stack + frame.mult2q] = t0

			// rc_mult2 = (1LL << (mult2Q + 30)) / rc_mult1_Q30
			a1 = t0
			a1 += 30
			a0 = 1
			invoke _shl64
			a0 := res
			a1 = mem64[stack + frame.tmp1]
			invoke _sdiv64
			movi @t0, 0x7FFFFFFF
			if res >s t0 then
				res = t0
			end
			rc_m2 = res

			// Update AR coefficients: for n = 0 .. ((k + 1) >> 1) - 1
			p_n = 0
			.ipg_n_loop:
			t0 = p_k
			t0 += 1
			t0 >>= 1
			if p_n >=u t0 then
				goto .ipg_n_done
			end
			addr_stack @a2, frame.atmp
			t0 = mem32[a2 + p_n * 4]
			t0 = sext32(t0)
			mem64[stack + frame.tmp1] = t0
			a0 = p_k
			a0 -= p_n
			a0 -= 1
			t1 = mem32[a2 + a0 * 4]
			t1 = sext32(t1)
			mem64[stack + frame.tmp2] = t1

			// new A_QA[n] = RSHIFT_ROUND64(SAT32(tmp1 - RSHIFT_ROUND64(tmp2 * rc_Q31, 31)) * rc_mult2, mult2Q)
			a0 = t1
			a0 *= rc_q31
			movi @t0, 0x40000000
			a0 += t0
			a1 = 31
			invoke _sar64
			t0 = mem64[stack + frame.tmp1]
			t0 -= res
			movi @t1, 0x7FFFFFFF
			if t0 >s t1 then
				t0 = t1
			end
			movi @t1, -2147483648
			if t0 <s t1 then
				t0 = t1
			end
			t0 *= rc_m2
			a1 = mem64[stack + frame.mult2q]
			if a1 >u 0 then
				mem64[stack + frame.tmp3] = t0
				a0 = 1
				a1 -= 1
				invoke _shl64
				t0 = mem64[stack + frame.tmp3]
				t0 += res
				a0 = t0
				a1 = mem64[stack + frame.mult2q]
				invoke _sar64
			else
				res = t0
			end
			movi @t1, 0x7FFFFFFF
			if res >s t1 then
				res = 0
				goto .ipg_done
			end
			movi @t1, -2147483648
			if res <s t1 then
				res = 0
				goto .ipg_done
			end
			addr_stack @a2, frame.atmp
			mem32[a2 + p_n * 4] = res:32

			// new A_QA[k - n - 1]
			a0 = mem64[stack + frame.tmp1]
			a0 *= rc_q31
			movi @t0, 0x40000000
			a0 += t0
			a1 = 31
			invoke _sar64
			t0 = mem64[stack + frame.tmp2]
			t0 -= res
			movi @t1, 0x7FFFFFFF
			if t0 >s t1 then
				t0 = t1
			end
			movi @t1, -2147483648
			if t0 <s t1 then
				t0 = t1
			end
			t0 *= rc_m2
			a1 = mem64[stack + frame.mult2q]
			if a1 >u 0 then
				mem64[stack + frame.tmp3] = t0
				a0 = 1
				a1 -= 1
				invoke _shl64
				t0 = mem64[stack + frame.tmp3]
				t0 += res
				a0 = t0
				a1 = mem64[stack + frame.mult2q]
				invoke _sar64
			else
				res = t0
			end
			movi @t1, 0x7FFFFFFF
			if res >s t1 then
				res = 0
				goto .ipg_done
			end
			movi @t1, -2147483648
			if res <s t1 then
				res = 0
				goto .ipg_done
			end
			t1 = res
			addr_stack @a2, frame.atmp
			a0 = p_k
			a0 -= p_n
			a0 -= 1
			mem32[a2 + a0 * 4] = t1:32

			p_n += 1
			goto .ipg_n_loop
			.ipg_n_done:

			p_k -= 1
			goto .ipg_k_loop

			.ipg_k0:
			addr_stack @a2, frame.atmp
			t0 = mem32[a2]
			t0 = sext32(t0)
			movi @t1, 16773022
			if t0 >s t1 then
				res = 0
				goto .ipg_done
			end
			movi @t1, -16773022
			if t0 <s t1 then
				res = 0
				goto .ipg_done
			end
			rc_q31 = t0
			rc_q31 <<= 7
			rc_q31 = -rc_q31
			a0 = rc_q31
			a0 *= rc_q31
			a1 = 32
			invoke _sar64
			movi @t0, 0x40000000
			t0 -= res
			a0 = inv_g
			a0 *= t0
			a1 = 32
			invoke _sar64
			inv_g = res
			inv_g <<= 2
			movi @t1, 107374
			if inv_g <s t1 then
				res = 0
			else
				res = inv_g
			end
			.ipg_done:
		end
		ret
	end

// _lpc_analysis_filter(out_i16: *i16, in_i16: *i16, b_q12: *i32, len_and_d: u64)
// len_and_d = (d << 32) | len
_lpc_analysis_filter:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_out @ abi.s0, p_in @ abi.s1, p_b @ abi.s2, p_ix @ abi.s3, p_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(len: u64, ord: u64), align 16
			p_out = a0
			p_in = a1
			p_b = a2
			t0:32 := a3:32
			mem64[stack + frame.len] = t0
			t1 = a3
			t1 >>= 32
			mem64[stack + frame.ord] = t1

			// First d samples = 0
			p_j = 0
			t0 = 0
			while p_j <u t1 do
				mem16[p_out + p_j * 2] = t0
				p_j += 1
			end

			p_ix = mem64[stack + frame.ord]
			.laf_loop:
			t0 = mem64[stack + frame.len]
			if p_ix >=u t0 then
				goto .laf_done
			end

			a3 = 0
			p_j = 0
			t1 = mem64[stack + frame.ord]
			while p_j <u t1 do
				a0 = p_ix
				a0 -= 1
				a0 -= p_j
				a1 = mem16[p_in + a0 * 2]
				a1 = sext16(a1)
				a2 = mem32[p_b + p_j * 4]
				a2 = sext32(a2)
				a1 *= a2
				a3 += a1
				p_j += 1
			end

			// out32_Q12 = (in[ix] << 12) - out32_Q12 (wrapped 32-bit, then RSHIFT_ROUND by 12)
			a0 = mem16[p_in + p_ix * 2]
			a0 = sext16(a0)
			a0 <<= 12
			a0 -= a3
			a0 = sext32(a0)
			a0 += 2048
			a1 = 12
			invoke _sar64

			movi @t0, 32767
			if res >s t0 then
				res = t0
			end
			movi @t0, -32768
			if res <s t0 then
				res = t0
			end
			mem16[p_out + p_ix * 2] = res

			p_ix += 1
			goto .laf_loop
			.laf_done:
		end
		ret
	end

// _nlsf_stabilize(nlsf_ptr: *i32, delta_min_ptr: *i16, order: u32)
_nlsf_stabilize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_nlsf @ abi.s0, p_dm @ abi.s1, p_ord @ abi.s2, p_loops @ abi.s3, p_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(min_diff: u64, min_idx: u64, min_c: u64, max_c: u64), align 16
			p_nlsf = a0
			p_dm = a1
			p_ord = a2

			p_loops = 0
			while p_loops <u 20 do
				// First element
				t0 = mem32[p_nlsf]
				t0 = sext32(t0)
				t1 = mem16[p_dm]
				t1 = sext16(t1)
				t0 -= t1
				mem64[stack + frame.min_diff] = t0
				t0 = 0
				mem64[stack + frame.min_idx] = t0

				// Middle elements 1..L-1
				p_i = 1
				while p_i <u p_ord do
					a0 = p_i
					a0 -= 1
					t0 = mem32[p_nlsf + p_i * 4]
					t0 = sext32(t0)
					t1 = mem32[p_nlsf + a0 * 4]
					t1 = sext32(t1)
					a1 = mem16[p_dm + p_i * 2]
					a1 = sext16(a1)
					t1 += a1
					t0 -= t1
					a2 = mem64[stack + frame.min_diff]
					if t0 <s a2 then
						mem64[stack + frame.min_diff] = t0
						mem64[stack + frame.min_idx] = p_i
					end
					p_i += 1
				end

				// Last element
				a0 = p_ord
				a0 -= 1
				t0 = mem32[p_nlsf + a0 * 4]
				t0 = sext32(t0)
				t1 = mem16[p_dm + p_ord * 2]
				t1 = sext16(t1)
				t0 += t1
				movi @t1, 32768
				t1 -= t0
				a2 = mem64[stack + frame.min_diff]
				if t1 <s a2 then
					mem64[stack + frame.min_diff] = t1
					mem64[stack + frame.min_idx] = p_ord
				end

				a2 = mem64[stack + frame.min_diff]
				if a2 >=s 0 then
					goto .ns_done
				end

				a2 = mem64[stack + frame.min_idx]
				if a2 == 0 then
					t0 = mem16[p_dm]
					t0 = sext16(t0)
					mem32[p_nlsf] = t0:32
				elseif a2 == p_ord then
					movi @t0, 32768
					t1 = mem16[p_dm + p_ord * 2]
					t1 = sext16(t1)
					t0 -= t1
					a0 = p_ord
					a0 -= 1
					mem32[p_nlsf + a0 * 4] = t0:32
				else
					// min_center = sum(dm[0..I-1]) + (dm[I] >> 1)
					t0 = 0
					p_i = 0
					while p_i <u a2 do
						t1 = mem16[p_dm + p_i * 2]
						t1 = sext16(t1)
						t0 += t1
						p_i += 1
					end
					t1 = mem16[p_dm + a2 * 2]
					t1 = sext16(t1)
					t1 >>= 1
					t0 += t1
					mem64[stack + frame.min_c] = t0

					// max_center = 32768 - sum(dm[I+1..L]) - (dm[I] >> 1)
					movi @t0, 32768
					p_i = p_ord
					while p_i >u a2 do
						t1 = mem16[p_dm + p_i * 2]
						t1 = sext16(t1)
						t0 -= t1
						p_i -= 1
					end
					t1 = mem16[p_dm + a2 * 2]
					t1 = sext16(t1)
					t1 >>= 1
					t0 -= t1
					mem64[stack + frame.max_c] = t0

					// center = clamp(RSHIFT_ROUND(nlsf[I-1] + nlsf[I], 1), min_c, max_c)
					a0 = a2
					a0 -= 1
					t0 = mem32[p_nlsf + a0 * 4]
					t0 = sext32(t0)
					t1 = mem32[p_nlsf + a2 * 4]
					t1 = sext32(t1)
					t0 += t1
					t0 += 1
					a0 = t0
					a1 = 1
					invoke _sar64
					t0 = res
					t1 = mem64[stack + frame.min_c]
					if t0 <s t1 then
						t0 = t1
					end
					t1 = mem64[stack + frame.max_c]
					if t0 >s t1 then
						t0 = t1
					end

					a2 = mem64[stack + frame.min_idx]
					t1 = mem16[p_dm + a2 * 2]
					t1 = sext16(t1)
					a1 = t1
					a1 >>= 1
					t0 -= a1
					a0 = a2
					a0 -= 1
					mem32[p_nlsf + a0 * 4] = t0:32
					t0 += t1
					mem32[p_nlsf + a2 * 4] = t0:32
				end

				p_loops += 1
			end

			// Fallback if 20 loops exhausted: insertion sort + forward/backward clamp
			p_i = 1
			while p_i <u p_ord do
				t0 = mem32[p_nlsf + p_i * 4]
				t0 = sext32(t0)
				a0 = p_i
				while a0 >u 0 do
					a1 = a0
					a1 -= 1
					t1 = mem32[p_nlsf + a1 * 4]
					t1 = sext32(t1)
					if t1 <=s t0 then
						break
					end
					mem32[p_nlsf + a0 * 4] = t1:32
					a0 -= 1
				end
				mem32[p_nlsf + a0 * 4] = t0:32
				p_i += 1
			end

			t0 = mem32[p_nlsf]
			t0 = sext32(t0)
			t1 = mem16[p_dm]
			t1 = sext16(t1)
			if t0 <s t1 then
				mem32[p_nlsf] = t1:32
			end
			p_i = 1
			while p_i <u p_ord do
				a0 = p_i
				a0 -= 1
				t0 = mem32[p_nlsf + a0 * 4]
				t0 = sext32(t0)
				t1 = mem16[p_dm + p_i * 2]
				t1 = sext16(t1)
				t0 += t1
				movi @a1, 32767
				if t0 >s a1 then
					t0 = a1
				end
				t1 = mem32[p_nlsf + p_i * 4]
				t1 = sext32(t1)
				if t1 <s t0 then
					mem32[p_nlsf + p_i * 4] = t0:32
				end
				p_i += 1
			end

			a0 = p_ord
			a0 -= 1
			movi @t0, 32768
			t1 = mem16[p_dm + p_ord * 2]
			t1 = sext16(t1)
			t0 -= t1
			t1 = mem32[p_nlsf + a0 * 4]
			t1 = sext32(t1)
			if t1 >s t0 then
				mem32[p_nlsf + a0 * 4] = t0:32
			end

			p_i = p_ord
			p_i -= 1
			while p_i >u 0 do
				p_i -= 1
				a0 = p_i
				a0 += 1
				t0 = mem32[p_nlsf + a0 * 4]
				t0 = sext32(t0)
				t1 = mem16[p_dm + a0 * 2]
				t1 = sext16(t1)
				t0 -= t1
				t1 = mem32[p_nlsf + p_i * 4]
				t1 = sext32(t1)
				if t1 >s t0 then
					mem32[p_nlsf + p_i * 4] = t0:32
				end
			end
			.ns_done:
		end
		ret
	end

// _nlsf2a(nlsf_ptr: *i32, a_q12_ptr: *i32, order: u32, poly_ptr: *i64)
// Exact RFC 6716 silk_NLSF2A + silk_LPC_fit + Schur stability loop
_nlsf2a:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_nlsf @ abi.s0, p_a @ abi.s1, p_poly @ abi.s2, p_k @ abi.s3, p_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ord: u64, dd: u64, p_base: u64, q_base: u64, pass: u64, ck: u64, a32_qa1: i32[16], max_abs: u64, max_idx: u64), align 16
			p_nlsf = a0
			p_a = a1
			mem64[stack + frame.ord] = a2
			t0 = a2
			t0 >>= 1
			mem64[stack + frame.dd] = t0
			p_poly = a3
			t0 = a3
			t0 += 128
			mem64[stack + frame.p_base] = t0
			t0 += 128
			mem64[stack + frame.q_base] = t0

			// 1. Convert NLSF[k] to 2*cos(LSF) in QA=16 with ordering16 / ordering10
			p_k = 0
			.n2a_cos_loop:
			t0 = mem64[stack + frame.ord]
			if p_k >=u t0 then
				goto .n2a_cos_done
			end
			a0 = mem32[p_nlsf + p_k * 4]
			a0 = sext32(a0)
			if a0 <s 0 then
				a0 = 0
			end
			movi @t1, 32767
			if a0 >s t1 then
				a0 = t1
			end
			a1 = a0
			a1 >>= 8
			a2 = a0
			a2 &= 255
			addr.near @a3, _tbl_cos_tab_q12
			t0 = mem16[a3 + a1 * 2]
			t0 = sext16(t0)
			a1 += 1
			t1 = mem16[a3 + a1 * 2]
			t1 = sext16(t1)
			t1 -= t0
			t1 *= a2
			t0 <<= 8
			t0 += t1
			t0 += 8
			a0 = t0
			a1 = 4
			invoke _sar64

			t0 = mem64[stack + frame.ord]
			if t0 == 16 then
				addr.near @a3, _tbl_ordering16
			else
				addr.near @a3, _tbl_ordering10
			end
			t1 = mem8[a3 + p_k]
			mem64[p_poly + t1 * 8] = res
			p_k += 1
			goto .n2a_cos_loop
			.n2a_cos_done:

			// 2. Build even P(z) (pass=0) and odd Q(z) (pass=1) in QA=16
			t0 = 0
			mem64[stack + frame.pass] = t0
			.n2a_pass_loop:
			t1 = mem64[stack + frame.pass]
			if t1 >=u 2 then
				goto .n2a_pass_done
			end
			if t1 == 0 then
				p_nlsf = mem64[stack + frame.p_base]
			else
				p_nlsf = mem64[stack + frame.q_base]
			end

			// out[0] = 1 << 16, out[1] = -cLSF[pass]
			movi @t0, 65536
			mem64[p_nlsf] = t0
			t0 = mem64[p_poly + t1 * 8]
			t0 = -t0
			mem64[p_nlsf + 8] = t0

			p_k = 1
			.n2a_k_loop:
			t0 = mem64[stack + frame.dd]
			if p_k >=u t0 then
				goto .n2a_k_done
			end
			t1 = p_k
			t1 <<= 1
			t0 = mem64[stack + frame.pass]
			t1 += t0
			t0 = mem64[p_poly + t1 * 8]
			mem64[stack + frame.ck] = t0

			// out[k+1] = (out[k-1] << 1) - RSHIFT_ROUND64(ftmp * out[k], 16)
			a0 = mem64[p_nlsf + p_k * 8]
			a0 *= t0
			movi @t1, 32768
			a0 += t1
			a1 = 16
			invoke _sar64
			a2 = p_k
			a2 -= 1
			t0 = mem64[p_nlsf + a2 * 8]
			t0 <<= 1
			t0 -= res
			a2 = p_k
			a2 += 1
			mem64[p_nlsf + a2 * 8] = t0

			// for n = k down to 2: out[n] += out[n-2] - RSHIFT_ROUND64(ftmp * out[n-1], 16)
			p_j = p_k
			while p_j >=u 2 do
				a2 = p_j
				a2 -= 1
				a0 = mem64[p_nlsf + a2 * 8]
				t0 = mem64[stack + frame.ck]
				a0 *= t0
				movi @t1, 32768
				a0 += t1
				a1 = 16
				invoke _sar64
				t0 = mem64[p_nlsf + p_j * 8]
				a2 = p_j
				a2 -= 2
				t1 = mem64[p_nlsf + a2 * 8]
				t0 += t1
				t0 -= res
				mem64[p_nlsf + p_j * 8] = t0
				p_j -= 1
			end

			// out[1] -= ftmp
			t0 = mem64[p_nlsf + 8]
			t1 = mem64[stack + frame.ck]
			t0 -= t1
			mem64[p_nlsf + 8] = t0

			p_k += 1
			goto .n2a_k_loop
			.n2a_k_done:

			t0 = mem64[stack + frame.pass]
			t0 += 1
			mem64[stack + frame.pass] = t0
			goto .n2a_pass_loop
			.n2a_pass_done:

			// 3. Combine P and Q into a32_QA1[0..d-1] (QA+1 = 17)
			p_k = 0
			.n2a_comb_loop:
			t0 = mem64[stack + frame.dd]
			if p_k >=u t0 then
				goto .n2a_comb_done
			end
			t0 = mem64[stack + frame.p_base]
			a2 = p_k
			a2 += 1
			a0 = mem64[t0 + a2 * 8]
			a1 = mem64[t0 + p_k * 8]
			a0 += a1
			p_nlsf = a0

			t0 = mem64[stack + frame.q_base]
			a0 = mem64[t0 + a2 * 8]
			a1 = mem64[t0 + p_k * 8]
			a0 -= a1
			p_j = a0

			// a32_QA1[k] = -Qtmp - Ptmp; a32_QA1[d-1-k] = Qtmp - Ptmp
			addr_stack @a3, frame.a32_qa1
			t0 = p_j
			t0 = -t0
			t0 -= p_nlsf
			mem32[a3 + p_k * 4] = t0:32

			t0 = p_j
			t0 -= p_nlsf
			t1 = mem64[stack + frame.ord]
			t1 -= 1
			t1 -= p_k
			mem32[a3 + t1 * 4] = t0:32

			p_k += 1
			goto .n2a_comb_loop
			.n2a_comb_done:

			// 4. silk_LPC_fit(a_Q12, a32_QA1, 12, 17, d)
			p_j = 0
			.n2a_fit_loop:
			if p_j >=u 10 then
				goto .n2a_fit_sat
			end
			t0 = 0
			mem64[stack + frame.max_abs] = t0
			mem64[stack + frame.max_idx] = t0
			addr_stack @a3, frame.a32_qa1
			p_k = 0
			t1 = mem64[stack + frame.ord]
			while p_k <u t1 do
				a0 = mem32[a3 + p_k * 4]
				a0 = sext32(a0)
				if a0 <s 0 then
					a0 = -a0
				end
				a1 = mem64[stack + frame.max_abs]
				if a0 >s a1 then
					mem64[stack + frame.max_abs] = a0
					mem64[stack + frame.max_idx] = p_k
				end
				p_k += 1
			end

			a0 = mem64[stack + frame.max_abs]
			a0 += 16
			a1 = 5
			invoke _sar64
			movi @t0, 32767
			if res <=s t0 then
				goto .n2a_fit_round
			end
			movi @t0, 163838
			if res >s t0 then
				res = t0
			end
			// chirp_Q16 = 65470 - (((maxabs - 32767) << 14) / ((maxabs * (idx + 1)) >> 2))
			t1 = res
			a0 = t1
			movi @t0, 32767
			a0 -= t0
			a0 <<= 14
			a1 = mem64[stack + frame.max_idx]
			a1 += 1
			a1 *= t1
			a1 >>= 2
			invoke _sdiv64
			movi @a2, 65470
			a2 -= res
			addr_stack @a0, frame.a32_qa1
			a1 = mem64[stack + frame.ord]
			invoke _bwexpander_32

			p_j += 1
			goto .n2a_fit_loop

			.n2a_fit_sat:
			p_k = 0
			.n2a_sat_loop:
			t1 = mem64[stack + frame.ord]
			if p_k >=u t1 then
				goto .n2a_stab_start
			end
			addr_stack @a3, frame.a32_qa1
			a0 = mem32[a3 + p_k * 4]
			a0 = sext32(a0)
			a0 += 16
			a1 = 5
			invoke _sar64
			movi @t0, 32767
			if res >s t0 then
				res = t0
			end
			movi @t0, -32768
			if res <s t0 then
				res = t0
			end
			mem32[p_a + p_k * 4] = res:32
			res <<= 5
			addr_stack @a3, frame.a32_qa1
			mem32[a3 + p_k * 4] = res:32
			p_k += 1
			goto .n2a_sat_loop

			.n2a_fit_round:
			p_k = 0
			.n2a_rnd_loop:
			t1 = mem64[stack + frame.ord]
			if p_k >=u t1 then
				goto .n2a_stab_start
			end
			addr_stack @a3, frame.a32_qa1
			a0 = mem32[a3 + p_k * 4]
			a0 = sext32(a0)
			a0 += 16
			a1 = 5
			invoke _sar64
			mem32[p_a + p_k * 4] = res:32
			p_k += 1
			goto .n2a_rnd_loop

			// 5. Up to 16 Schur stability iterations
			.n2a_stab_start:
			p_j = 0
			.n2a_stab_loop:
			if p_j >=u 16 then
				goto .n2a_done
			end
			a0 = p_a
			a1 = mem64[stack + frame.ord]
			invoke _lpc_inv_pred_gain
			if res ~= 0 then
				goto .n2a_done
			end

			a0 = 2
			a1 = p_j
			invoke _shl64
			movi @a2, 65536
			a2 -= res
			addr_stack @a0, frame.a32_qa1
			a1 = mem64[stack + frame.ord]
			invoke _bwexpander_32

			p_k = 0
			.n2a_reconv:
			t1 = mem64[stack + frame.ord]
			if p_k >=u t1 then
				goto .n2a_reconv_done
			end
			addr_stack @a3, frame.a32_qa1
			a0 = mem32[a3 + p_k * 4]
			a0 = sext32(a0)
			a0 += 16
			a1 = 5
			invoke _sar64
			mem32[p_a + p_k * 4] = res:32
			p_k += 1
			goto .n2a_reconv
			.n2a_reconv_done:

			p_j += 1
			goto .n2a_stab_loop
			.n2a_done:
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.1 Stereo Prediction Weights
// ============================================================================

// _stereo_decode_pred(p_ec: *EcDec, p_scr: *u8, side_vad: u32)
_stereo_decode_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_scr @ abi.s1, s_vad @ abi.s2, q_arr0 @ abi.s3, q_arr1 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_i: u64, coarse: u64, idx: u64), align 16
			p_ec = a0
			p_scr = a1
			s_vad = a2

			a0 = p_ec
			addr.near @a1, _tbl_stereo_pred_joint_icdf
			a2 = 8
			invoke ec.dec_icdf
			q_arr0 = res
			a0 := res
			a1 = 5
			invoke _sdiv64
			q_arr1 = q_arr0
			t0 = res
			t1 = 5
			t0 *= t1
			q_arr1 -= t0
			q_arr0 = res
			t1 = 3
			q_arr0 *= t1
			q_arr1 *= t1

			t0 = 0
			mem64[stack + frame.k_i] = t0
			.sdp_loop:
			t1 = mem64[stack + frame.k_i]
			if t1 >=u 2 then
				goto .sdp_done
			end
			if t1 == 0 then
				mem64[stack + frame.coarse] = q_arr0
			else
				mem64[stack + frame.coarse] = q_arr1
			end

			a0 = p_ec
			addr.near @a1, _tbl_uniform3_icdf
			a2 = 8
			invoke ec.dec_icdf
			t0 = mem64[stack + frame.coarse]
			res += t0
			if res >u 14 then
				res = 14
			end
			mem64[stack + frame.idx] = res

			a0 = p_ec
			addr.near @a1, _tbl_uniform5_icdf
			a2 = 8
			invoke ec.dec_icdf

			// step_Q13 = ((quant[idx+1] - low_Q13) * 6554) >> 16
			// pred_Q13 = low_Q13 + step_Q13 * (2 * ix1 + 1)
			t1 = res
			t1 <<= 1
			t1 += 1
			mem64[stack + frame.coarse] = t1
			addr.near @t0, _tbl_stereo_pred_quant_q13
			a0 = mem64[stack + frame.idx]
			a1 = mem16[t0 + a0 * 2]
			a1 = sext16(a1)
			a0 += 1
			a2 = mem16[t0 + a0 * 2]
			a2 = sext16(a2)
			a2 -= a1
			movi @t0, 6554
			a0 = a2
			a0 *= t0
			mem64[stack + frame.idx] = a1
			a1 = 16
			invoke _sar64
			t1 = mem64[stack + frame.coarse]
			res *= t1
			t0 = mem64[stack + frame.idx]
			res += t0

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem64[stack + frame.k_i]
			if t1 == 0 then
				mem32[t0 + _CTX_STEREO_P0] = res:32
			else
				mem32[t0 + _CTX_STEREO_P1] = res:32
			end

			t1 += 1
			mem64[stack + frame.k_i] = t1
			goto .sdp_loop
			.sdp_done:

			// pred_Q13[0] -= pred_Q13[1]
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			a0 = mem32[t0 + _CTX_STEREO_P0]
			a0 = sext32(a0)
			a1 = mem32[t0 + _CTX_STEREO_P1]
			a1 = sext32(a1)
			a0 -= a1
			mem32[t0 + _CTX_STEREO_P0] = a0:32

			if s_vad == 0 then
				a0 = p_ec
				addr.near @a1, _tbl_stereo_only_mid_icdf
				a2 = 8
				invoke ec.dec_icdf
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				mem32[t0 + _CTX_MID_ONLY] = res:32
			else
				t1 = 0
				mem32[t0 + _CTX_MID_ONLY] = t1:32
			end
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.4 Subframe Gains
// ============================================================================

// _decode_gains(p_ec: *EcDec, p_scr: *u8, nb_subfr: u32, cond: u32)
// cond: 0=INDEP, 1=INDEP_NO_LTP, 2=CONDITIONAL
_decode_gains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_scr @ abi.s1, p_nsub @ abi.s2, p_cond @ abi.s3, p_k @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(last_idx: u64, sig: u64, msb: u64), align 16
			p_ec = a0
			p_scr = a1
			p_nsub = a2
			p_cond = a3

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_SIGNAL_TYPE]
			mem64[stack + frame.sig] = t1
			t1 = mem32[t0 + _CTX_LAST_GAIN_TMP]
			t1 = sext32(t1)
			mem64[stack + frame.last_idx] = t1

			p_k = 0
			while p_k <u p_nsub do
				if p_k == 0 then
					if p_cond ~= _CODE_COND then
						a0 = p_ec
						addr.near @a1, _tbl_gain_icdf
						t0 = mem64[stack + frame.sig]
						t0 <<= 3
						a1 += t0
						a2 = 8
						invoke ec.dec_icdf
						mem64[stack + frame.msb] = res

						a0 = p_ec
						addr.near @a1, _tbl_uniform8_icdf
						a2 = 8
						invoke ec.dec_icdf
						t0 = mem64[stack + frame.msb]
						t0 <<= 3
						res |= t0

						// *prev_ind = max(ind[0], *prev_ind - 16)
						t1 = mem64[stack + frame.last_idx]
						t1 -= 16
						if t1 >s res then
							res = t1
						end
						goto .dg_have_idx
					end
				end

				a0 = p_ec
				addr.near @a1, _tbl_delta_gain_icdf
				a2 = 8
				invoke ec.dec_icdf
				t0 = res
				t0 <<= 1
				t0 -= 16
				t1 = mem64[stack + frame.last_idx]
				t1 += res
				t1 -= 4
				if t0 >s t1 then
					res = t0
				else
					res = t1
				end

				.dg_have_idx:
				if res <s 0 then
					res = 0
				end
				if res >s 63 then
					res = 63
				end
				mem64[stack + frame.last_idx] = res

				// gain_Q16 = silk_log2lin(min(((1907825 * prev_ind) >> 16) + 2090, 3967))
				movi @t0, 1907825
				a0 := res
				a0 *= t0
				a1 = 16
				invoke _sar64
				movi @t0, 2090
				res += t0
				movi @t0, 3967
				if res >s t0 then
					res = t0
				end
				a0 := res
				invoke _log2lin

				movi @t0, _SCR_GAINS_Q16
				t0 += p_scr
				mem32[t0 + p_k * 4] = res:32

				p_k += 1
			end

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem64[stack + frame.last_idx]
			mem32[t0 + _CTX_LAST_GAIN_TMP] = t1:32
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.5 NLSF Decoding & Interpolation
// ============================================================================

// _decode_nlsf(p_ec: *EcDec, p_scr: *u8, fs_khz: u32, ch_idx: u32)
_decode_nlsf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_scr @ abi.s1, p_ord @ abi.s2, p_i @ abi.s3, p_cb1 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fs: u64, ch_i: u64, stage1: u64, qstep: u64, out_q10: u64, is_lbrr: u64, res_q: i32[16], ec_ix: u32[16], pred_q8: u8[16], res_q10: i32[16]), align 16
			p_ec = a0
			p_scr = a1
			mem64[stack + frame.fs] = a2
			mem64[stack + frame.ch_i] = a3

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_IS_LBRR]
			mem64[stack + frame.is_lbrr] = t1

			if a2 == 16 then
				p_ord = 16
				movi @t0, 9830
				mem64[stack + frame.qstep] = t0
			else
				p_ord = 10
				movi @t0, 11796
				mem64[stack + frame.qstep] = t0
			end

			// 1. Decode Stage 1 CB1 index using CB1_iCDF[(signalType >> 1) * 32]
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_SIGNAL_TYPE]
			t1 >>= 1
			t1 <<= 5
			a0 = p_ec
			if p_ord == 16 then
				addr.near @a1, _tbl_nlsf_cb1_icdf_wb
			else
				addr.near @a1, _tbl_nlsf_cb1_icdf_nb
			end
			a1 += t1
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.stage1] = res

			// 2. silk_NLSF_unpack: unpack ec_ix[0..ord-1] and pred_q8[0..ord-1]
			if p_ord == 16 then
				addr.near @p_cb1, _tbl_nlsf_cb2_sel_wb
				addr.near @a3, _tbl_nlsf_pred_wb_q8
			else
				addr.near @p_cb1, _tbl_nlsf_cb2_sel_nb
				addr.near @a3, _tbl_nlsf_pred_nb_q8
			end
			t0 = p_ord
			t0 >>= 1
			t0 *= res
			p_cb1 += t0

			p_i = 0
			while p_i <u p_ord do
				t0 = p_i
				t0 >>= 1
				a0 = mem8[p_cb1 + t0]

				// Even element i
				t1 = a0
				t1 >>= 1
				t1 &= 7
				a1 = 9
				t1 *= a1
				addr_stack @a2, frame.ec_ix
				mem32[a2 + p_i * 4] = t1:32

				t1 = a0
				t1 &= 1
				a1 = p_ord
				a1 -= 1
				t1 *= a1
				t1 += p_i
				t1 = mem8[a3 + t1]
				addr_stack @a2, frame.pred_q8
				mem8[a2 + p_i] = t1

				// Odd element i + 1
				t1 = a0
				t1 >>= 5
				t1 &= 7
				a1 = 9
				t1 *= a1
				a2 = p_i
				a2 += 1
				addr_stack @t0, frame.ec_ix
				mem32[t0 + a2 * 4] = t1:32

				a1 = p_ord
				a1 -= 1
				if a2 <u a1 then
					t1 = a0
					t1 >>= 4
					t1 &= 1
					t1 *= a1
					t1 += a2
					t1 = mem8[a3 + t1]
				else
					t1 = 0
				end
				addr_stack @t0, frame.pred_q8
				mem8[t0 + a2] = t1

				p_i += 2
			end

			// 3. Decode Stage 2 residual indices (single EXT decode when Ix == 0 or Ix == 8)
			p_i = 0
			while p_i <u p_ord do
				a0 = p_ec
				if p_ord == 16 then
					addr.near @a1, _tbl_nlsf_cb2_icdf_wb
				else
					addr.near @a1, _tbl_nlsf_cb2_icdf_nb
				end
				addr_stack @t0, frame.ec_ix
				t1 = mem32[t0 + p_i * 4]
				a1 += t1
				a2 = 8
				invoke ec.dec_icdf
				p_cb1 = res

				if p_cb1 == 0 then
					a0 = p_ec
					addr.near @a1, _tbl_nlsf_ext_icdf
					a2 = 8
					invoke ec.dec_icdf
					p_cb1 -= res
				elseif p_cb1 == 8 then
					a0 = p_ec
					addr.near @a1, _tbl_nlsf_ext_icdf
					a2 = 8
					invoke ec.dec_icdf
					p_cb1 += res
				end
				p_cb1 -= 4
				addr_stack @t0, frame.res_q
				mem32[t0 + p_i * 4] = p_cb1:32
				p_i += 1
			end

			// 4. Decode NLSF interpolation factor
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_NB_SUBFR]
			if t1 == 4 then
				a0 = p_ec
				addr.near @a1, _tbl_nlsf_interp_icdf
				a2 = 8
				invoke ec.dec_icdf
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				mem32[t0 + _CTX_NLSF_INTERP] = res:32
			else
				t1 = 4
				mem32[t0 + _CTX_NLSF_INTERP] = t1:32
			end

			// If LBRR skip, stop here after consuming bits
			t0 = mem64[stack + frame.is_lbrr]
			if t0 ~= 0 then
				goto .dn_done
			end

			// 5. silk_NLSF_residual_dequant (backward loop ord-1 .. 0)
			t0 = 0
			mem64[stack + frame.out_q10] = t0
			p_i = p_ord
			while p_i >u 0 do
				p_i -= 1
				// pred_Q10 = (out_Q10 * pred_q8[i]) >> 8
				addr_stack @t0, frame.pred_q8
				a0 = mem8[t0 + p_i]
				t1 = mem64[stack + frame.out_q10]
				a0 *= t1
				a1 = 8
				invoke _sar64
				p_cb1 = res

				// idx_Q10 = (indices[i] << 10) +/- 102
				addr_stack @t0, frame.res_q
				a0 = mem32[t0 + p_i * 4]
				a0 = sext32(a0)
				a0 <<= 10
				if a0 >s 0 then
					a0 -= 102
				elseif a0 <s 0 then
					a0 += 102
				end

				// out_Q10 = pred_Q10 + ((idx_Q10 * quant_step_size_Q16) >> 16)
				t0 = mem64[stack + frame.qstep]
				a0 *= t0
				a1 = 16
				invoke _sar64
				res += p_cb1
				mem64[stack + frame.out_q10] = res
				addr_stack @t0, frame.res_q10
				mem32[t0 + p_i * 4] = res:32
			end

			// 6. Combine Stage 1 CB1_NLSF_Q8 and inverse CB1_Wght_Q9
			p_i = 0
			while p_i <u p_ord do
				t0 = mem64[stack + frame.stage1]
				t0 *= p_ord
				t0 += p_i
				if p_ord == 16 then
					addr.near @a2, _tbl_nlsf_cb1_wb
					addr.near @a3, _tbl_nlsf_wght_wb_q9
				else
					addr.near @a2, _tbl_nlsf_cb1_nb
					addr.near @a3, _tbl_nlsf_wght_nb_q9
				end
				p_cb1 = mem8[a2 + t0]
				p_cb1 <<= 7
				a1 = mem16[a3 + t0 * 2]
				a1 = sext16(a1)
				addr_stack @t0, frame.res_q10
				a0 = mem32[t0 + p_i * 4]
				a0 = sext32(a0)
				a0 <<= 14
				invoke _sdiv64
				res += p_cb1
				if res <s 0 then
					res = 0
				end
				movi @t0, 32767
				if res >s t0 then
					res = t0
				end
				movi @t0, _SCR_NLSF_Q15
				t0 += p_scr
				mem32[t0 + p_i * 4] = res:32
				p_i += 1
			end

			// 7. Stabilize NLSF with exact per-index deltaMin_Q15
			movi @a0, _SCR_NLSF_Q15
			a0 += p_scr
			if p_ord == 16 then
				addr.near @a1, _tbl_nlsf_delta_min_wb_q15
			else
				addr.near @a1, _tbl_nlsf_delta_min_nb_q15
			end
			a2 = p_ord
			invoke _nlsf_stabilize

			// 8. Convert current NLSF to PredCoef_Q12[1]
			movi @a0, _SCR_NLSF_Q15
			a0 += p_scr
			movi @a1, _SCR_LPC_A_Q12
			a1 += p_scr
			a1 += 64
			a2 = p_ord
			movi @a3, _SCR_WORK_POLY
			a3 += p_scr
			invoke _nlsf2a

			// 9. Disable interpolation on first_frame_after_reset == 1
			movi @t0, _SCR_STEREO_STATE
			t0 += p_scr
			t1 = mem64[stack + frame.ch_i]
			t0 += _ST_FIRST_RESET
			t0 = mem32[t0 + t1 * 4]
			if t0 ~= 0 then
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				t1 = 4
				mem32[t0 + _CTX_NLSF_INTERP] = t1:32
			end

			// 10. Interpolate NLSF for first half (NO duplicate stabilization!)
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			p_cb1 = mem32[t0 + _CTX_NLSF_INTERP]
			if p_cb1 <u 4 then
				p_i = 0
				while p_i <u p_ord do
					t0 = mem64[stack + frame.ch_i]
					t0 <<= 6
					t0 += p_scr
					a0 = mem32[t0 + p_i * 4]
					a0 = sext32(a0)
					movi @t1, _SCR_NLSF_Q15
					t1 += p_scr
					a1 = mem32[t1 + p_i * 4]
					a1 = sext32(a1)
					a1 -= a0
					a1 *= p_cb1
					mem64[stack + frame.out_q10] = a0
					a0 = a1
					a1 = 2
					invoke _sar64
					t0 = mem64[stack + frame.out_q10]
					t0 += res
					movi @t1, _SCR_NLSF_INTERP_Q15
					t1 += p_scr
					mem32[t1 + p_i * 4] = t0:32
					p_i += 1
				end

				movi @a0, _SCR_NLSF_INTERP_Q15
				a0 += p_scr
				movi @a1, _SCR_LPC_A_Q12
				a1 += p_scr
				a2 = p_ord
				movi @a3, _SCR_WORK_POLY
				a3 += p_scr
				invoke _nlsf2a
			else
				p_i = 0
				while p_i <u p_ord do
					movi @t0, _SCR_LPC_A_Q12
					t0 += p_scr
					a0 = t0
					a0 += 64
					t1 = mem32[a0 + p_i * 4]
					mem32[t0 + p_i * 4] = t1:32
					p_i += 1
				end
			end
			.dn_done:
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.6 Pitch Lag & 5-Tap LTP Filter
// ============================================================================

// _decode_pitch_ltp(p_ec: *EcDec, p_scr: *u8, fs_khz: u32, cond: u32)
// cond: 0=INDEP, 1=INDEP_NO_LTP, 2=CONDITIONAL
_decode_pitch_ltp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_scr @ abi.s1, p_lag_idx @ abi.s2, p_k @ abi.s3, p_per @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fs: u64, cond: u64, min_lag: u64, max_lag: u64, nb_subfr: u64, high_idx: u64, cbk_sz: u64, contour: u64), align 16
			p_ec = a0
			p_scr = a1
			mem64[stack + frame.fs] = a2
			mem64[stack + frame.cond] = a3

			t0 = a2
			t0 <<= 1
			mem64[stack + frame.min_lag] = t0
			t0 = a2
			t1 = 18
			t0 *= t1
			mem64[stack + frame.max_lag] = t0

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_NB_SUBFR]
			mem64[stack + frame.nb_subfr] = t1

			// 1. Decode lagIndex (delta against ec_prevLagIndex if COND && ec_prevSignalType == VOICED)
			if a3 == _CODE_COND then
				t1 = mem32[t0 + _CTX_PREV_SIG_TMP]
				if t1 == _SIG_VOICED then
					a0 = p_ec
					addr.near @a1, _tbl_pitch_delta_icdf
					a2 = 8
					invoke ec.dec_icdf
					if res >u 0 then
						movi @t0, _SCR_FRAME_CTX
						t0 += p_scr
						p_lag_idx = mem32[t0 + _CTX_LAG_PREV_TMP]
						p_lag_idx = sext32(p_lag_idx)
						p_lag_idx += res
						p_lag_idx -= 9
						goto .dpl_have_lag_idx
					end
				end
			end

			a0 = p_ec
			addr.near @a1, _tbl_pitch_lag_icdf
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.high_idx] = res

			a0 = p_ec
			t0 = mem64[stack + frame.fs]
			if t0 == 8 then
				addr.near @a1, _tbl_uniform4_icdf
			elseif t0 == 12 then
				addr.near @a1, _tbl_uniform6_icdf
			else
				addr.near @a1, _tbl_uniform8_icdf
			end
			a2 = 8
			invoke ec.dec_icdf

			t0 = mem64[stack + frame.fs]
			t0 >>= 1
			p_lag_idx = mem64[stack + frame.high_idx]
			p_lag_idx *= t0
			p_lag_idx += res

			.dpl_have_lag_idx:
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			mem32[t0 + _CTX_LAG_PREV_TMP] = p_lag_idx:32

			// 2. Decode contour index
			a0 = p_ec
			t0 = mem64[stack + frame.fs]
			t1 = mem64[stack + frame.nb_subfr]
			if t0 == 8 then
				if t1 == 4 then
					addr.near @a1, _tbl_pitch_contour_nb20_icdf
				else
					addr.near @a1, _tbl_pitch_contour_nb10_icdf
				end
			else
				if t1 == 4 then
					addr.near @a1, _tbl_pitch_contour_wb20_icdf
				else
					addr.near @a1, _tbl_pitch_contour_wb10_icdf
				end
			end
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.contour] = res

			// 3. silk_decode_pitch: lag = min_lag + lagIndex; pitchL[k] = clamp(lag + CB[k*cbk_size + contour], min, max)
			t0 = mem64[stack + frame.fs]
			t1 = mem64[stack + frame.nb_subfr]
			if t0 == 8 then
				if t1 == 4 then
					addr.near @p_per, _tbl_pitch_cb_nb20
					a0 = 11
				else
					addr.near @p_per, _tbl_pitch_cb_nb10
					a0 = 3
				end
			else
				if t1 == 4 then
					addr.near @p_per, _tbl_pitch_cb_wb20
					a0 = 34
				else
					addr.near @p_per, _tbl_pitch_cb_wb10
					a0 = 12
				end
			end
			mem64[stack + frame.cbk_sz] = a0

			p_k = 0
			.dpl_cnt_loop:
			t1 = mem64[stack + frame.nb_subfr]
			if p_k >=u t1 then
				goto .dpl_cnt_done
			end
			a0 = p_k
			a1 = mem64[stack + frame.cbk_sz]
			a0 *= a1
			a1 = mem64[stack + frame.contour]
			a0 += a1
			t0 = mem8[p_per + a0]
			t0 = sext8(t0)
			t1 = mem64[stack + frame.min_lag]
			t0 += t1
			t0 += p_lag_idx
			if t0 <s t1 then
				t0 = t1
			end
			t1 = mem64[stack + frame.max_lag]
			if t0 >s t1 then
				t0 = t1
			end
			movi @t1, _SCR_PITCH_LAGS
			t1 += p_scr
			mem32[t1 + p_k * 4] = t0:32
			p_k += 1
			goto .dpl_cnt_loop
			.dpl_cnt_done:

			// 4. Decode PERIndex & LTP gain indices -> LTP_COEF_Q14 (= vq_Q7 << 7)
			a0 = p_ec
			addr.near @a1, _tbl_ltp_per_icdf
			a2 = 8
			invoke ec.dec_icdf
			p_per = res

			p_k = 0
			.dpl_ltp_loop:
			t1 = mem64[stack + frame.nb_subfr]
			if p_k >=u t1 then
				goto .dpl_ltp_done
			end
			a0 = p_ec
			if p_per == 0 then
				addr.near @a1, _tbl_ltp_gain0_icdf
			elseif p_per == 1 then
				addr.near @a1, _tbl_ltp_gain1_icdf
			else
				addr.near @a1, _tbl_ltp_gain2_icdf
			end
			a2 = 8
			invoke ec.dec_icdf

			if p_per == 0 then
				addr.near @t0, _tbl_ltp_vq0_q7
			elseif p_per == 1 then
				addr.near @t0, _tbl_ltp_vq1_q7
			else
				addr.near @t0, _tbl_ltp_vq2_q7
			end
			t1 = 5
			res *= t1
			t0 += res

			movi @t1, _SCR_LTP_COEF_Q14
			t1 += p_scr
			a0 = p_k
			a1 = 20
			a0 *= a1
			t1 += a0

			a1 = 0
			while a1 <u 5 do
				a2 = mem8[t0 + a1]
				a2 = sext8(a2)
				a2 <<= 7
				mem32[t1 + a1 * 4] = a2:32
				a1 += 1
			end
			p_k += 1
			goto .dpl_ltp_loop
			.dpl_ltp_done:

			// 5. LTP_scaleIndex: read ONLY when condCoding == CODE_INDEPENDENTLY (0)
			a0 = mem64[stack + frame.cond]
			if a0 == _CODE_INDEP then
				a0 = p_ec
				addr.near @a1, _tbl_ltp_scale_icdf
				a2 = 8
				invoke ec.dec_icdf
				addr.near @t1, _tbl_ltp_scale_q14
				res = mem16[t1 + res * 2]
			else
				movi @res, 15565
			end
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			mem32[t0 + _CTX_LTP_SCALE] = res:32
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.8 Excitation Shell Decoder (Depth-First)
// ============================================================================

// _decode_split(p_ec: *EcDec, sum: u32, tbl_ptr: *const u8) -> u32
_decode_split:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let res @ abi.ret0

		if a1 == 0 then
			res = 0
			ret
		end
		if a1 >u 16 then
			a1 = 16
		end
		addr.near @t0, _tbl_shell_offsets
		t0 = mem8[t0 + a1]
		a1 = a2
		a1 += t0
		a2 = 8
		frame save abi.lr, align 16
			invoke ec.dec_icdf
		end
		ret
	end

// _shell_decode(p_ec: *EcDec, pulses_ptr: *i32, sum: u32)
// Exact depth-first silk_shell_decoder for 16 pulses
_shell_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_out @ abi.s1, p_sum @ abi.s2, h_idx @ abi.s3, q_idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p3: u32[2], p2: u32[4], p1: u32[8]), align 16
			p_ec = a0
			p_out = a1
			p_sum = a2

			// Level 3: p3[0], p3[1] = split(p_sum, tab3)
			a0 = p_ec
			a1 = p_sum
			addr.near @a2, _tbl_shell_tab3
			invoke _decode_split
			addr_stack @t0, frame.p3
			mem32[t0] = res:32
			t1 = p_sum
			t1 -= res
			mem32[t0 + 4] = t1:32

			// Depth-first over half h_idx = 0..1
			h_idx = 0
			while h_idx <u 2 do
				// Level 2: p2[2*h], p2[2*h+1] = split(p3[h], tab2)
				addr_stack @t0, frame.p3
				a1 = mem32[t0 + h_idx * 4]
				p_sum = a1
				a0 = p_ec
				addr.near @a2, _tbl_shell_tab2
				invoke _decode_split
				t1 = p_sum
				t1 -= res
				a1 = res
				addr_stack @t0, frame.p2
				a0 = h_idx
				a0 <<= 1
				mem32[t0 + a0 * 4] = a1:32
				a0 += 1
				mem32[t0 + a0 * 4] = t1:32

				// Depth-first over quarter q_idx = 0..1 within half
				q_idx = 0
				while q_idx <u 2 do
					a0 = h_idx
					a0 <<= 1
					a0 += q_idx
					addr_stack @t0, frame.p2
					a1 = mem32[t0 + a0 * 4]
					p_sum = a1
					a0 = p_ec
					addr.near @a2, _tbl_shell_tab1
					invoke _decode_split
					t1 = p_sum
					t1 -= res
					a2 = res
					addr_stack @t0, frame.p1
					a0 = h_idx
					a0 <<= 2
					a1 = q_idx
					a1 <<= 1
					a0 += a1
					mem32[t0 + a0 * 4] = a2:32
					a0 += 1
					mem32[t0 + a0 * 4] = t1:32

					// Left pair of quarter: p0[4*(2h+q)+0..1] = split(p1[2*(2h+q)], tab0)
					addr_stack @t0, frame.p1
					a0 = h_idx
					a0 <<= 2
					a1 = q_idx
					a1 <<= 1
					a0 += a1
					a1 = mem32[t0 + a0 * 4]
					p_sum = a1
					a0 = p_ec
					addr.near @a2, _tbl_shell_tab0
					invoke _decode_split
					t1 = p_sum
					t1 -= res
					a2 = res
					a0 = h_idx
					a0 <<= 3
					a1 = q_idx
					a1 <<= 2
					a0 += a1
					mem32[p_out + a0 * 4] = a2:32
					a0 += 1
					mem32[p_out + a0 * 4] = t1:32

					// Right pair of quarter: p0[4*(2h+q)+2..3] = split(p1[2*(2h+q)+1], tab0)
					addr_stack @t0, frame.p1
					a0 = h_idx
					a0 <<= 2
					a1 = q_idx
					a1 <<= 1
					a0 += a1
					a0 += 1
					a1 = mem32[t0 + a0 * 4]
					p_sum = a1
					a0 = p_ec
					addr.near @a2, _tbl_shell_tab0
					invoke _decode_split
					t1 = p_sum
					t1 -= res
					a2 = res
					a0 = h_idx
					a0 <<= 3
					a1 = q_idx
					a1 <<= 2
					a0 += a1
					a0 += 2
					mem32[p_out + a0 * 4] = a2:32
					a0 += 1
					mem32[p_out + a0 * 4] = t1:32

					q_idx += 1
				end

				h_idx += 1
			end
		end
		ret
	end

// _decode_pulses(p_ec: *EcDec, p_scr: *u8, frame_len: u32, signal_type: u32)
_decode_pulses:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_scr @ abi.s1, p_b @ abi.s2, p_nblk @ abi.s3, p_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flen: u64, sig: u64, seed: u64, rlvl: u64, lsb: u64, off_q10: u64, tmp_v: u64, sign_icdf: u8[8]), align 16
			p_ec = a0
			p_scr = a1
			mem64[stack + frame.flen] = a2
			mem64[stack + frame.sig] = a3

			p_nblk = a2
			p_nblk += 15
			p_nblk >>= 4

			// 1. Seed (end of silk_decode_indices)
			a0 = p_ec
			addr.near @a1, _tbl_uniform4_icdf
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.seed] = res

			// 2. RateLevelIndex
			a0 = p_ec
			addr.near @a1, _tbl_rate_levels_icdf
			t0 = mem64[stack + frame.sig]
			if t0 == _SIG_VOICED then
				a1 += 9
			end
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.rlvl] = res

			// 3. Sum-weighted pulses per block
			p_b = 0
			while p_b <u p_nblk do
				a0 = p_ec
				addr.near @a1, _tbl_pulses_icdf
				t0 = mem64[stack + frame.rlvl]
				t1 = 18
				t0 *= t1
				a1 += t0
				a2 = 8
				invoke ec.dec_icdf

				p_j = 0
				while res == 17 do
					p_j += 1
					a0 = p_ec
					addr.near @a1, _tbl_pulses_icdf
					a1 += 162
					if p_j == 10 then
						a1 += 1
					end
					a2 = 8
					invoke ec.dec_icdf
				end
				movi @t0, _SCR_BLOCK_NPULSES
				t0 += p_scr
				mem32[t0 + p_b * 4] = res:32
				movi @t0, _SCR_BLOCK_LSB
				t0 += p_scr
				mem32[t0 + p_b * 4] = p_j:32
				p_b += 1
			end

			// 4. Pass 1: Shell decoding across ALL blocks (depth-first)
			p_b = 0
			while p_b <u p_nblk do
				movi @t0, _SCR_BLOCK_NPULSES
				t0 += p_scr
				a2 = mem32[t0 + p_b * 4]

				t0 = p_b
				t0 <<= 6
				t0 += p_scr
				movi @t1, _SCR_PULSES
				t0 += t1

				if a2 >u 0 then
					a0 = p_ec
					a1 = t0
					invoke _shell_decode
				else
					p_j = 0
					t1 = 0
					while p_j <u 16 do
						mem32[t0 + p_j * 4] = t1:32
						p_j += 1
					end
				end
				p_b += 1
			end

			// 5. Pass 2: LSB decoding across ALL blocks
			p_b = 0
			while p_b <u p_nblk do
				movi @t0, _SCR_BLOCK_LSB
				t0 += p_scr
				t1 = mem32[t0 + p_b * 4]
				if t1 >u 0 then
					mem64[stack + frame.lsb] = t1
					p_j = 0
					while p_j <u 16 do
						t0 = p_b
						t0 <<= 6
						t0 += p_scr
						movi @t1, _SCR_PULSES
						t0 += t1
						a3 = mem32[t0 + p_j * 4]
						t1 = mem64[stack + frame.lsb]
						mem64[stack + frame.rlvl] = t1
						.dp_lsb_loop:
						t1 = mem64[stack + frame.rlvl]
						if t1 == 0 then
							goto .dp_lsb_done
						end
						mem64[stack + frame.tmp_v] = a3
						a0 = p_ec
						addr.near @a1, _tbl_lsb_icdf
						a2 = 8
						invoke ec.dec_icdf
						a3 = mem64[stack + frame.tmp_v]
						a3 <<= 1
						a3 += res
						t1 = mem64[stack + frame.rlvl]
						t1 -= 1
						mem64[stack + frame.rlvl] = t1
						goto .dp_lsb_loop
						.dp_lsb_done:
						t0 = p_b
						t0 <<= 6
						t0 += p_scr
						movi @t1, _SCR_PULSES
						t0 += t1
						mem32[t0 + p_j * 4] = a3:32
						p_j += 1
					end
					// sum_pulses[b] |= nLS << 5
					movi @t0, _SCR_BLOCK_NPULSES
					t0 += p_scr
					a0 = mem32[t0 + p_b * 4]
					t1 = mem64[stack + frame.lsb]
					t1 <<= 5
					a0 |= t1
					mem32[t0 + p_b * 4] = a0:32
				end
				p_b += 1
			end

			// 6. Pass 3: Sign bits using 42-entry silk_sign_iCDF
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_QUANT_OFF]
			a0 = mem64[stack + frame.sig]
			a0 <<= 1
			a0 += t1
			a1 = 7
			a0 *= a1
			mem64[stack + frame.rlvl] = a0

			p_b = 0
			while p_b <u p_nblk do
				movi @t0, _SCR_BLOCK_NPULSES
				t0 += p_scr
				t1 = mem32[t0 + p_b * 4]
				if t1 >u 0 then
					t1 &= 0x1F
					if t1 >u 6 then
						t1 = 6
					end
					t0 = mem64[stack + frame.rlvl]
					t0 += t1
					addr.near @a1, _tbl_sign_icdf
					t0 = mem8[a1 + t0]
					addr_stack @a2, frame.sign_icdf
					mem8[a2] = t0
					t0 = 0
					mem8[a2 + 1] = t0

					p_j = 0
					while p_j <u 16 do
						t0 = p_b
						t0 <<= 6
						t0 += p_scr
						movi @t1, _SCR_PULSES
						t0 += t1
						t1 = mem32[t0 + p_j * 4]
						if t1 >u 0 then
							a0 = p_ec
							addr_stack @a1, frame.sign_icdf
							a2 = 8
							invoke ec.dec_icdf
							if res == 0 then
								t0 = p_b
								t0 <<= 6
								t0 += p_scr
								movi @t1, _SCR_PULSES
								t0 += t1
								t1 = mem32[t0 + p_j * 4]
								t1 = -t1
								mem32[t0 + p_j * 4] = t1:32
							end
						end
						p_j += 1
					end
				end
				p_b += 1
			end

			// 7. Quantization offset + PRNG dither -> exc_q14
			// Voiced: {32, 100}, Unvoiced/Inactive: {100, 240}
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_QUANT_OFF]
			a0 = mem64[stack + frame.sig]
			if a0 == _SIG_VOICED then
				if t1 == 0 then
					t0 = 32
				else
					t0 = 100
				end
			else
				if t1 == 0 then
					t0 = 100
				else
					t0 = 240
				end
			end
			t0 <<= 4
			mem64[stack + frame.off_q10] = t0

			p_b = mem64[stack + frame.seed]
			p_j = 0
			.dp_exc_loop:
			t0 = mem64[stack + frame.flen]
			if p_j >=u t0 then
				goto .dp_exc_done
			end
			movi @t0, 196314165
			p_b *= t0
			movi @t0, 907633515
			p_b += t0
			p_b:32 := p_b:32

			movi @t0, _SCR_PULSES
			t0 += p_scr
			a0 = mem32[t0 + p_j * 4]
			a0 = sext32(a0)
			a1 = a0
			a1 <<= 14
			if a1 >s 0 then
				a1 -= 1280
			elseif a1 <s 0 then
				a1 += 1280
			end
			t0 = mem64[stack + frame.off_q10]
			a1 += t0

			t1 = p_b
			t1 >>= 31
			if t1 ~= 0 then
				a1 = -a1
			end
			p_b:32 += a0:32

			movi @t0, _SCR_EXC_Q14
			t0 += p_scr
			mem32[t0 + p_j * 4] = a1:32

			p_j += 1
			goto .dp_exc_loop
			.dp_exc_done:
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.9 Core Synthesis (Gain Rescaling + LTP Re-Whitening + LPC)
// ============================================================================

// _synth_frame(p_dec: *SilkDecoder, p_scr: *u8, ch_idx: u32, frame_off: u32)
// Writes decoded i16 frame into _SCR_FRAME_TMP[ch_idx][2 .. 2 + frame_len - 1]
_synth_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_dec @ abi.s0, p_scr @ abi.s1, sf_i @ abi.s2, n_i @ abi.s3, j_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ch_i: u64, nb_subfr: u64, subfr_len: u64, frame_len: u64, lpc_ord: u64, ltp_mem: u64, sig: u64, nlsf_interp: u64, ltp_scale: u64, out_base: u64, slpc_base: u64, tmp_base: u64, a_base: u64, gain_q10: u64, inv_gain_q31: u64, gain_adj_q16: u64, lag: u64, sltp_idx: u64, pres: u64, acc: u64), align 16
			p_dec = a0
			p_scr = a1
			mem64[stack + frame.ch_i] = a2

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_NB_SUBFR]
			mem64[stack + frame.nb_subfr] = t1
			t1 = mem32[t0 + _CTX_SUBFR_LEN]
			mem64[stack + frame.subfr_len] = t1
			t1 = mem32[t0 + _CTX_FRAME_LEN]
			mem64[stack + frame.frame_len] = t1
			t1 = mem32[t0 + _CTX_LPC_ORDER]
			mem64[stack + frame.lpc_ord] = t1
			t1 = mem32[t0 + _CTX_LTP_MEM_LEN]
			mem64[stack + frame.ltp_mem] = t1
			mem64[stack + frame.sltp_idx] = t1
			t1 = mem32[t0 + _CTX_SIGNAL_TYPE]
			mem64[stack + frame.sig] = t1
			t1 = mem32[t0 + _CTX_NLSF_INTERP]
			mem64[stack + frame.nlsf_interp] = t1
			t1 = mem32[t0 + _CTX_LTP_SCALE]
			mem64[stack + frame.ltp_scale] = t1

			t0 = a2
			movi @t1, _OUT_BUF_STRIDE
			t0 *= t1
			t0 += p_scr
			t0 += _SCR_OUT_BUF
			mem64[stack + frame.out_base] = t0

			t0 = a2
			t0 <<= 6
			t0 += p_scr
			movi @t1, _SCR_S_LPC_Q14
			t0 += t1
			mem64[stack + frame.slpc_base] = t0

			// tmp_base points to _SCR_FRAME_TMP[ch_idx] + 4 (i.e. &samplesOut1_tmp[ch][2])
			t0 = a2
			movi @t1, _FRAME_TMP_STRIDE
			t0 *= t1
			t0 += p_scr
			movi @t1, _SCR_FRAME_TMP
			t0 += t1
			t0 += 4
			mem64[stack + frame.tmp_base] = t0

			sf_i = 0
			.sf_subfr_loop:
			t0 = mem64[stack + frame.nb_subfr]
			if sf_i >=u t0 then
				goto .sf_update_outbuf
			end

			movi @t0, _SCR_LPC_A_Q12
			t0 += p_scr
			if sf_i >=u 2 then
				t0 += 64
			end
			mem64[stack + frame.a_base] = t0

			// Gain_Q10 = Gains_Q16[k] >> 6; inv_gain_Q31 = (1LL << 47) / Gains_Q16[k]
			movi @t0, _SCR_GAINS_Q16
			t0 += p_scr
			a1 = mem32[t0 + sf_i * 4]
			a1 = sext32(a1)
			if a1 <=s 0 then
				a1 = 1
			end
			t0 = a1
			t0 >>= 6
			mem64[stack + frame.gain_q10] = t0

			// Compute inv_gain_Q31
			movi @a0, 0x0000800000000000
			invoke _sdiv64
			movi @t0, 0x7FFFFFFF
			if res >s t0 then
				res = t0
			end
			mem64[stack + frame.inv_gain_q31] = res

			// Check gain change vs prev_gain_q16 -> rescale sLPC_Q14[0..15]
			movi @t0, _SCR_GAINS_Q16
			t0 += p_scr
			a1 = mem32[t0 + sf_i * 4]
			a1 = sext32(a1)
			if a1 <=s 0 then
				a1 = 1
			end
			t1 = mem64[stack + frame.ch_i]
			a2 = p_dec
			a2 += SilkDecoder.prev_gain_q16
			a0 = mem32[a2 + t1 * 4]
			a0 = sext32(a0)
			mem32[a2 + t1 * 4] = a1:32

			if a1 ~= a0 then
				a0 <<= 16
				invoke _sdiv64
				movi @t0, 0x7FFFFFFF
				if res >s t0 then
					res = t0
				end
				mem64[stack + frame.gain_adj_q16] = res

				j_i = 0
				while j_i <u 16 do
					t0 = mem64[stack + frame.slpc_base]
					a0 = mem32[t0 + j_i * 4]
					a0 = sext32(a0)
					t1 = mem64[stack + frame.gain_adj_q16]
					a0 *= t1
					a1 = 16
					invoke _sar64
					t0 = mem64[stack + frame.slpc_base]
					mem32[t0 + j_i * 4] = res:32
					j_i += 1
				end
			else
				movi @t0, 65536
				mem64[stack + frame.gain_adj_q16] = t0
			end

			// Voiced LTP re-whitening or gain rescaling of sLTP_Q15
			t0 = mem64[stack + frame.sig]
			if t0 ~= _SIG_VOICED then
				goto .sf_start_samples
			end

			movi @t0, _SCR_PITCH_LAGS
			t0 += p_scr
			t1 = mem32[t0 + sf_i * 4]
			mem64[stack + frame.lag] = t1

			// Re-whiten if k == 0 || (k == 2 && nlsf_interp < 4)
			t0 = 0
			if sf_i == 0 then
				t0 = 1
			elseif sf_i == 2 then
				t1 = mem64[stack + frame.nlsf_interp]
				if t1 <u 4 then
					t0 = 1
				end
			end

			if t0 ~= 0 then
				// If k == 2, copy first 2 subframes of tmp_base into outBuf[ltp_mem..]
				if sf_i == 2 then
					t0 = mem64[stack + frame.subfr_len]
					t0 <<= 1
					a0 = mem64[stack + frame.out_base]
					t1 = mem64[stack + frame.ltp_mem]
					t1 <<= 1
					a0 += t1
					a1 = mem64[stack + frame.tmp_base]
					j_i = 0
					while j_i <u t0 do
						a2 = mem16[a1 + j_i * 2]
						mem16[a0 + j_i * 2] = a2
						j_i += 1
					end
				end

				// start_idx = ltp_mem - lag - lpc_ord - 2
				n_i = mem64[stack + frame.ltp_mem]
				t0 = mem64[stack + frame.lag]
				n_i -= t0
				t0 = mem64[stack + frame.lpc_ord]
				n_i -= t0
				n_i -= 2
				if n_i <s 0 then
					n_i = 0
				end

				// _lpc_analysis_filter(&sLTP_i16[start_idx], &outBuf[start_idx + k*subfr_len], A_Q12, (d<<32)|(ltp_mem - start_idx))
				movi @a0, _SCR_SLTP_I16
				a0 += p_scr
				t0 = n_i
				t0 <<= 1
				a0 += t0

				a1 = sf_i
				t1 = mem64[stack + frame.subfr_len]
				a1 *= t1
				a1 += n_i
				a1 <<= 1
				t1 = mem64[stack + frame.out_base]
				a1 += t1

				a2 = mem64[stack + frame.a_base]

				a3 = mem64[stack + frame.lpc_ord]
				a3 <<= 32
				t0 = mem64[stack + frame.ltp_mem]
				t0 -= n_i
				a3 |= t0
				invoke _lpc_analysis_filter

				// On k == 0, apply LTP_scale_Q14: inv_gain_Q31 = ((inv_gain_Q31 * LTP_scale_Q14) >> 16) << 2
				if sf_i == 0 then
					a0 = mem64[stack + frame.inv_gain_q31]
					t0 = mem64[stack + frame.ltp_scale]
					a0 *= t0
					a1 = 16
					invoke _sar64
					res <<= 2
					mem64[stack + frame.inv_gain_q31] = res
				end

				// Populate sLTP_Q15[sltp_idx - i - 1] = (inv_gain_Q31 * sLTP_i16[ltp_mem - i - 1]) >> 16
				j_i = 0
				.sf_rew_loop:
				t0 = mem64[stack + frame.lag]
				t0 += 2
				if j_i >=u t0 then
					goto .sf_start_samples
				end
				a2 = mem64[stack + frame.ltp_mem]
				a2 -= j_i
				a2 -= 1
				movi @t0, _SCR_SLTP_I16
				t0 += p_scr
				a0 = mem16[t0 + a2 * 2]
				a0 = sext16(a0)
				t1 = mem64[stack + frame.inv_gain_q31]
				a0 *= t1
				a1 = 16
				invoke _sar64
				a2 = mem64[stack + frame.sltp_idx]
				a2 -= j_i
				a2 -= 1
				movi @t0, _SCR_SLTP_Q15
				t0 += p_scr
				mem32[t0 + a2 * 4] = res:32
				j_i += 1
				goto .sf_rew_loop
			else
				// Scale sLTP_Q15 by gain_adj_Q16 if gain changed
				t0 = mem64[stack + frame.gain_adj_q16]
				movi @t1, 65536
				if t0 ~= t1 then
					j_i = 0
					.sf_gadj_loop:
					t0 = mem64[stack + frame.lag]
					t0 += 2
					if j_i >=u t0 then
						goto .sf_start_samples
					end
					a2 = mem64[stack + frame.sltp_idx]
					a2 -= j_i
					a2 -= 1
					movi @t0, _SCR_SLTP_Q15
					t0 += p_scr
					a0 = mem32[t0 + a2 * 4]
					a0 = sext32(a0)
					t1 = mem64[stack + frame.gain_adj_q16]
					a0 *= t1
					a1 = 16
					invoke _sar64
					a2 = mem64[stack + frame.sltp_idx]
					a2 -= j_i
					a2 -= 1
					movi @t0, _SCR_SLTP_Q15
					t0 += p_scr
					mem32[t0 + a2 * 4] = res:32
					j_i += 1
					goto .sf_gadj_loop
				end
			end

			.sf_start_samples:
			n_i = 0
			.sf_samp_loop:
			t0 = mem64[stack + frame.subfr_len]
			if n_i >=u t0 then
				goto .sf_samp_done
			end

			t0 = sf_i
			t1 = mem64[stack + frame.subfr_len]
			t0 *= t1
			t0 += n_i
			movi @t1, _SCR_EXC_Q14
			t1 += p_scr
			a0 = mem32[t1 + t0 * 4]
			a0 = sext32(a0)
			mem64[stack + frame.pres] = a0

			// 5-tap LTP filter on sLTP_Q15
			t0 = mem64[stack + frame.sig]
			if t0 == _SIG_VOICED then
				t0 = 2
				mem64[stack + frame.acc] = t0
				j_i = 0
				while j_i <u 5 do
					a0 = mem64[stack + frame.sltp_idx]
					t1 = mem64[stack + frame.lag]
					a0 -= t1
					a0 += 2
					a0 -= j_i
					movi @t0, _SCR_SLTP_Q15
					t0 += p_scr
					a1 = mem32[t0 + a0 * 4]
					a1 = sext32(a1)

					movi @t0, _SCR_LTP_COEF_Q14
					t0 += p_scr
					t1 = sf_i
					a2 = 20
					t1 *= a2
					t0 += t1
					a2 = mem32[t0 + j_i * 4]
					a2 = sext32(a2)

					a0 = a1
					a0 *= a2
					a1 = 16
					invoke _sar64
					t0 = mem64[stack + frame.acc]
					t0 += res
					mem64[stack + frame.acc] = t0
					j_i += 1
				end

				t0 = mem64[stack + frame.acc]
				t0 <<= 1
				t1 = mem64[stack + frame.pres]
				t1 += t0
				mem64[stack + frame.pres] = t1

				// sLTP_Q15[sltp_idx++] = pres << 1
				t1 <<= 1
				a0 = mem64[stack + frame.sltp_idx]
				movi @t0, _SCR_SLTP_Q15
				t0 += p_scr
				mem32[t0 + a0 * 4] = t1:32
				a0 += 1
				mem64[stack + frame.sltp_idx] = a0
			end

			// All-pole LPC synthesis (per-tap SMLAWB >> 16, bias = lpc_order >> 1)
			t0 = mem64[stack + frame.lpc_ord]
			t0 >>= 1
			mem64[stack + frame.acc] = t0
			j_i = 0
			.sf_lpc_loop:
			a2 = mem64[stack + frame.lpc_ord]
			if j_i >=u a2 then
				goto .sf_lpc_done
			end
			t0 = mem64[stack + frame.slpc_base]
			t1 = mem64[stack + frame.a_base]
			a0 = mem32[t0 + j_i * 4]
			a0 = sext32(a0)
			a1 = mem32[t1 + j_i * 4]
			a1 = sext32(a1)
			a0 *= a1
			a1 = 16
			invoke _sar64
			t0 = mem64[stack + frame.acc]
			t0 += res
			mem64[stack + frame.acc] = t0
			j_i += 1
			goto .sf_lpc_loop
			.sf_lpc_done:

			// sLPC_new = ADD_SAT32(pres_Q14, LSHIFT_SAT32(LPC_pred_Q10, 4))
			a0 = mem64[stack + frame.acc]
			a0 <<= 4
			movi @t0, 0x7FFFFFFF
			if a0 >s t0 then
				a0 = t0
			end
			movi @t0, -2147483648
			if a0 <s t0 then
				a0 = t0
			end
			t1 = mem64[stack + frame.pres]
			a0 += t1
			movi @t0, 0x7FFFFFFF
			if a0 >s t0 then
				a0 = t0
			end
			movi @t0, -2147483648
			if a0 <s t0 then
				a0 = t0
			end

			// Shift sLPC_Q14[15..1] = sLPC_Q14[14..0], sLPC_Q14[0] = a0
			t0 = mem64[stack + frame.slpc_base]
			j_i = 15
			while j_i >u 0 do
				a2 = j_i
				a2 -= 1
				t1 = mem32[t0 + a2 * 4]
				mem32[t0 + j_i * 4] = t1:32
				j_i -= 1
			end
			mem32[t0] = a0:32

			// pxq[k*subfr_len + n] = SAT16(RSHIFT_ROUND((sLPC_new * Gain_Q10) >> 16, 8))
			t0 = mem64[stack + frame.gain_q10]
			a0 *= t0
			a1 = 16
			invoke _sar64
			res += 128
			a0 := res
			a1 = 8
			invoke _sar64
			movi @t0, 32767
			if res >s t0 then
				res = t0
			end
			movi @t0, -32768
			if res <s t0 then
				res = t0
			end

			t0 = sf_i
			t1 = mem64[stack + frame.subfr_len]
			t0 *= t1
			t0 += n_i
			t1 = mem64[stack + frame.tmp_base]
			mem16[t1 + t0 * 2] = res

			n_i += 1
			goto .sf_samp_loop
			.sf_samp_done:

			sf_i += 1
			goto .sf_subfr_loop

			// Update outBuf: memmove(outBuf, &outBuf[frame_len], mv_len); memcpy(&outBuf[mv_len], tmp_base, frame_len)
			.sf_update_outbuf:
			a0 = mem64[stack + frame.ltp_mem]
			a1 = mem64[stack + frame.frame_len]
			a0 -= a1
			t0 = mem64[stack + frame.out_base]
			j_i = 0
			while j_i <u a0 do
				a2 = j_i
				a2 += a1
				t1 = mem16[t0 + a2 * 2]
				mem16[t0 + j_i * 2] = t1
				j_i += 1
			end
			a2 = mem64[stack + frame.tmp_base]
			j_i = 0
			while j_i <u a1 do
				t1 = mem16[a2 + j_i * 2]
				a3 = a0
				a3 += j_i
				mem16[t0 + a3 * 2] = t1
				j_i += 1
			end
		end
		ret
	end

// ============================================================================
// Per-Channel SILK Frame Decoder
// ============================================================================

// _decode_channel_frame(p_dec: *SilkDecoder, p_desc: *const SilkFrameDesc, ch_idx: u32, fr_idx: u32)
// Note: fr_idx bits [7:0] = fr_i, bits [15:8] = condCoding (0, 1, or 2)
_decode_channel_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_dec @ abi.s0, p_scr @ abi.s1, p_ec @ abi.s2, ch_i @ abi.s3, fr_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cond: u64, fs_khz: u64, nb_subfr: u64, frame_len: u64, is_lbrr: u64), align 16
			p_dec = a0
			p_scr = mem64[p_dec + SilkDecoder.scratch]
			p_ec = mem64[a1 + SilkFrameDesc.ec]
			ch_i = a2
			fr_i = a3
			fr_i &= 0xFF
			t0 = a3
			t0 >>= 8
			mem64[stack + frame.cond] = t0

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_FS_KHZ]
			mem64[stack + frame.fs_khz] = t1
			t1 = mem32[t0 + _CTX_NB_SUBFR]
			mem64[stack + frame.nb_subfr] = t1
			t1 = mem32[t0 + _CTX_FRAME_LEN]
			mem64[stack + frame.frame_len] = t1
			t1 = mem32[t0 + _CTX_IS_LBRR]
			mem64[stack + frame.is_lbrr] = t1

			// Load ec_prevSignalType, ec_prevLagIndex, LastGainIndex into frame ctx
			movi @a0, _SCR_STEREO_STATE
			a0 += p_scr
			a0 += _ST_EC_PREV_SIG
			t1 = mem32[a0 + ch_i * 4]
			mem32[t0 + _CTX_PREV_SIG_TMP] = t1:32
			movi @a0, _SCR_STEREO_STATE
			a0 += p_scr
			a0 += _ST_EC_PREV_LAG
			t1 = mem32[a0 + ch_i * 4]
			mem32[t0 + _CTX_LAG_PREV_TMP] = t1:32

			t1 = mem64[stack + frame.is_lbrr]
			if t1 == 0 then
				a0 = p_dec
				a0 += SilkDecoder.last_gain_idx
				t1 = mem32[a0 + ch_i * 4]
				mem32[t0 + _CTX_LAST_GAIN_TMP] = t1:32
			else
				t1 = 10
				mem32[t0 + _CTX_LAST_GAIN_TMP] = t1:32
			end

			// 1. Signal type & quantOffsetType
			t1 = mem32[t0 + _CTX_VAD_CUR]
			if t1 == 0 then
				a0 = p_ec
				addr.near @a1, _tbl_type_no_vad_icdf
				a2 = 8
				invoke ec.dec_icdf
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				t1 = _SIG_INACTIVE
				mem32[t0 + _CTX_SIGNAL_TYPE] = t1:32
				mem32[t0 + _CTX_QUANT_OFF] = res:32
			else
				a0 = p_ec
				addr.near @a1, _tbl_type_vad_icdf
				a2 = 8
				invoke ec.dec_icdf
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				t1 = res
				t1 >>= 1
				t1 += 1
				mem32[t0 + _CTX_SIGNAL_TYPE] = t1:32
				res &= 1
				mem32[t0 + _CTX_QUANT_OFF] = res:32
			end

			// 2. Gains
			a0 = p_ec
			a1 = p_scr
			a2 = mem64[stack + frame.nb_subfr]
			a3 = mem64[stack + frame.cond]
			invoke _decode_gains

			// 3. NLSFs
			a0 = p_ec
			a1 = p_scr
			a2 = mem64[stack + frame.fs_khz]
			a3 = ch_i
			invoke _decode_nlsf

			// 4. Pitch & LTP (if voiced)
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_SIGNAL_TYPE]
			if t1 == _SIG_VOICED then
				a0 = p_ec
				a1 = p_scr
				a2 = mem64[stack + frame.fs_khz]
				a3 = mem64[stack + frame.cond]
				invoke _decode_pitch_ltp
			end

			// Always update ec_prevSignalType and ec_prevLagIndex (even on LBRR skip)
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			movi @a0, _SCR_STEREO_STATE
			a0 += p_scr
			a0 += _ST_EC_PREV_SIG
			t1 = mem32[t0 + _CTX_SIGNAL_TYPE]
			mem32[a0 + ch_i * 4] = t1:32
			if t1 == _SIG_VOICED then
				movi @a0, _SCR_STEREO_STATE
				a0 += p_scr
				a0 += _ST_EC_PREV_LAG
				t1 = mem32[t0 + _CTX_LAG_PREV_TMP]
				mem32[a0 + ch_i * 4] = t1:32
			end

			// 5. Seed + Excitation pulses
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			a3 = mem32[t0 + _CTX_SIGNAL_TYPE]
			a0 = p_ec
			a1 = p_scr
			a2 = mem64[stack + frame.frame_len]
			invoke _decode_pulses

			t0 = mem64[stack + frame.is_lbrr]
			if t0 ~= 0 then
				goto .dcf_done
			end

			// 6. Save persistent channel state
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			a0 = p_dec
			a0 += SilkDecoder.last_gain_idx
			t1 = mem32[t0 + _CTX_LAST_GAIN_TMP]
			mem32[a0 + ch_i * 4] = t1:32

			a0 = p_dec
			a0 += SilkDecoder.prev_signal_type
			t1 = mem32[t0 + _CTX_SIGNAL_TYPE]
			mem32[a0 + ch_i * 4] = t1:32

			a0 = p_dec
			a0 += SilkDecoder.lag_prev
			if t1 == _SIG_VOICED then
				a1 = mem64[stack + frame.nb_subfr]
				a1 -= 1
				movi @t1, _SCR_PITCH_LAGS
				t1 += p_scr
				t1 = mem32[t1 + a1 * 4]
			else
				t1 = 0
			end
			mem32[a0 + ch_i * 4] = t1:32

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			a2 = mem32[t0 + _CTX_LPC_ORDER]
			a0 = 0
			while a0 <u a2 do
				movi @t0, _SCR_NLSF_Q15
				t0 += p_scr
				t1 = mem32[t0 + a0 * 4]
				a1 = ch_i
				a1 <<= 6
				a1 += p_scr
				mem32[a1 + a0 * 4] = t1:32

				movi @t0, _SCR_LPC_A_Q12
				t0 += p_scr
				t0 += 64
				t1 = mem32[t0 + a0 * 4]
				a1 = ch_i
				a1 <<= 6
				a1 += p_scr
				movi @t0, _SCR_PREV_LPC_A_Q12
				a1 += t0
				mem32[a1 + a0 * 4] = t1:32
				a0 += 1
			end

			// 7. Run core synthesis
			a0 = p_dec
			a1 = p_scr
			a2 = ch_i
			a3 = fr_i
			t0 = mem64[stack + frame.frame_len]
			a3 *= t0
			invoke _synth_frame

			// Clear first_frame_after_reset[ch_i]
			movi @t0, _SCR_STEREO_STATE
			t0 += p_scr
			t0 += _ST_FIRST_RESET
			t1 = 0
			mem32[t0 + ch_i * 4] = t1:32
			.dcf_done:
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.8 Exact Integer Stereo Unmixing (silk_stereo_MS_to_LR)
// ============================================================================

// _stereo_unmix(p_dec: *SilkDecoder, p_scr: *u8, frame_off: u32, frame_len: u32)
// Operates on i16 _SCR_FRAME_TMP[0..1], writes L/R i16 into _SCR_CH_PCM[0..1][frame_off..]
_stereo_unmix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_dec @ abi.s0, p_scr @ abi.s1, n_i @ abi.s2, x1_p @ abi.s3, x2_p @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_off: u64, flen: u64, sm_len: u64, p0_cur: u64, p1_cur: u64, p0_run: u64, p1_run: u64, d0: u64, d1: u64, sum: u64), align 16
			p_dec = a0
			p_scr = a1
			mem64[stack + frame.f_off] = a2
			mem64[stack + frame.flen] = a3

			movi @x1_p, _SCR_FRAME_TMP
			x1_p += p_scr
			x2_p = x1_p
			movi @t0, _FRAME_TMP_STRIDE
			x2_p += t0

			// Buffering: copy sMid/sSide -> x1[0..1]/x2[0..1], save x1[flen..flen+1]/x2[flen..flen+1]
			movi @t0, _SCR_STEREO_STATE
			t0 += p_scr
			t1 = mem32[t0 + _ST_SMID]
			mem32[x1_p] = t1:32
			t1 = mem32[t0 + _ST_SSIDE]
			mem32[x2_p] = t1:32

			a0 = a3
			a0 <<= 1
			t1 = mem32[x1_p + a0]
			mem32[t0 + _ST_SMID] = t1:32
			t1 = mem32[x2_p + a0]
			mem32[t0 + _ST_SSIDE] = t1:32

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_FS_KHZ]
			t1 <<= 3
			mem64[stack + frame.sm_len] = t1

			a0 = mem32[t0 + _CTX_STEREO_P0]
			a0 = sext32(a0)
			mem64[stack + frame.p0_cur] = a0
			a1 = mem32[t0 + _CTX_STEREO_P1]
			a1 = sext32(a1)
			mem64[stack + frame.p1_cur] = a1

			t0 = mem32[p_dec + SilkDecoder.stereo_pred_prev_q13]
			t0 = sext32(t0)
			mem64[stack + frame.p0_run] = t0
			t1 = mem32[p_dec + SilkDecoder.stereo_pred_prev_q13 + 4]
			t1 = sext32(t1)
			mem64[stack + frame.p1_run] = t1

			// denom_Q16 = 65536 / (8 * fs_kHz)
			movi @a0, 65536
			a1 = mem64[stack + frame.sm_len]
			invoke _sdiv64
			mem64[stack + frame.sum] = res

			// delta0 = RSHIFT_ROUND((pred0 - prev0) * denom_Q16, 16)
			t1 = res
			a0 = mem64[stack + frame.p0_cur]
			t0 = mem64[stack + frame.p0_run]
			a0 -= t0
			a0 *= t1
			movi @t0, 32768
			a0 += t0
			a1 = 16
			invoke _sar64
			mem64[stack + frame.d0] = res

			a0 = mem64[stack + frame.p1_cur]
			t0 = mem64[stack + frame.p1_run]
			a0 -= t0
			t1 = mem64[stack + frame.sum]
			a0 *= t1
			movi @t0, 32768
			a0 += t0
			a1 = 16
			invoke _sar64
			mem64[stack + frame.d1] = res

			// Apply 3-tap [1, 2, 1]/4 predictor to side channel
			n_i = 0
			.su_loop:
			t0 = mem64[stack + frame.flen]
			if n_i >=u t0 then
				goto .su_lr
			end

			t1 = mem64[stack + frame.sm_len]
			if n_i <u t1 then
				t0 = mem64[stack + frame.p0_run]
				a0 = mem64[stack + frame.d0]
				t0 += a0
				mem64[stack + frame.p0_run] = t0
				t0 = mem64[stack + frame.p1_run]
				a0 = mem64[stack + frame.d1]
				t0 += a0
				mem64[stack + frame.p1_run] = t0
			elseif n_i == t1 then
				t0 = mem64[stack + frame.p0_cur]
				mem64[stack + frame.p0_run] = t0
				t0 = mem64[stack + frame.p1_cur]
				mem64[stack + frame.p1_run] = t0
			end

			// sum_Q11 = ((x1[n] + x1[n+2] + 2*x1[n+1]) << 9)
			a0 = mem16[x1_p + n_i * 2]
			a0 = sext16(a0)
			t0 = n_i
			t0 += 1
			a1 = mem16[x1_p + t0 * 2]
			a1 = sext16(a1)
			t1 = n_i
			t1 += 2
			a2 = mem16[x1_p + t1 * 2]
			a2 = sext16(a2)
			a0 += a2
			a2 = a1
			a2 <<= 1
			a0 += a2
			a0 <<= 9

			// sum = (x2[n+1] << 8) + ((sum_Q11 * p0) >> 16)
			t1 = mem64[stack + frame.p0_run]
			a0 *= t1
			a1 = 16
			invoke _sar64
			t0 = n_i
			t0 += 1
			a2 = mem16[x2_p + t0 * 2]
			a2 = sext16(a2)
			a2 <<= 8
			a2 += res
			mem64[stack + frame.sum] = a2

			// sum += ((x1[n+1] << 11) * p1) >> 16
			t0 = n_i
			t0 += 1
			a0 = mem16[x1_p + t0 * 2]
			a0 = sext16(a0)
			a0 <<= 11
			t1 = mem64[stack + frame.p1_run]
			a0 *= t1
			a1 = 16
			invoke _sar64
			t0 = mem64[stack + frame.sum]
			t0 += res
			t0 += 128
			a0 = t0
			a1 = 8
			invoke _sar64
			movi @t0, 32767
			if res >s t0 then
				res = t0
			end
			movi @t0, -32768
			if res <s t0 then
				res = t0
			end
			t0 = n_i
			t0 += 1
			mem16[x2_p + t0 * 2] = res

			n_i += 1
			goto .su_loop

			.su_lr:
			t0 = mem64[stack + frame.p0_cur]
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13] = t0:32
			t0 = mem64[stack + frame.p1_cur]
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13 + 4] = t0:32

			// Convert M/S at x1[1..flen], x2[1..flen] to L/R in _SCR_CH_PCM[0..1][f_off..]
			movi @a2, _SCR_CH_PCM
			a2 += p_scr
			t0 = mem64[stack + frame.f_off]
			t0 <<= 1
			a2 += t0
			a3 = a2
			movi @t0, _CH_PCM_STRIDE
			a3 += t0

			n_i = 0
			.su_lr_loop:
			t1 = mem64[stack + frame.flen]
			if n_i >=u t1 then
				goto .su_lr_done
			end
			t0 = n_i
			t0 += 1
			a0 = mem16[x1_p + t0 * 2]
			a0 = sext16(a0)
			a1 = mem16[x2_p + t0 * 2]
			a1 = sext16(a1)

			// L = SAT16(x1 + x2)
			t0 = a0
			t0 += a1
			movi @t1, 32767
			if t0 >s t1 then
				t0 = t1
			end
			movi @t1, -32768
			if t0 <s t1 then
				t0 = t1
			end
			mem16[a2 + n_i * 2] = t0

			// R = SAT16(x1 - x2)
			t0 = a0
			t0 -= a1
			movi @t1, 32767
			if t0 >s t1 then
				t0 = t1
			end
			movi @t1, -32768
			if t0 <s t1 then
				t0 = t1
			end
			mem16[a3 + n_i * 2] = t0

			n_i += 1
			goto .su_lr_loop
			.su_lr_done:
		end
		ret
	end

// ============================================================================
// Packet Loss Concealment (is_plc == 1)
// ============================================================================

// _plc_channel(p_dec: *SilkDecoder, p_scr: *u8, ch_idx: u32, total_frames: u32)
_plc_channel:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_dec @ abi.s0, p_scr @ abi.s1, n_i @ abi.s2, j_i @ abi.s3, rng @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ch_i: u64, nframes: u64, lpc_ord: u64, ltp_mem: u64, out_base: u64, slpc_base: u64, alpc_base: u64, pcm_base: u64, gain_q10: u64, lag: u64, voiced: u64, exc: u64), align 16
			p_dec = a0
			p_scr = a1
			mem64[stack + frame.ch_i] = a2
			mem64[stack + frame.nframes] = a3

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_LPC_ORDER]
			mem64[stack + frame.lpc_ord] = t1
			t1 = mem32[t0 + _CTX_LTP_MEM_LEN]
			mem64[stack + frame.ltp_mem] = t1

			t1 = p_dec
			t1 += SilkDecoder.prev_gain_q16
			a0 = mem32[t1 + a2 * 4]
			a0 = sext32(a0)
			movi @t0, 55706
			a0 *= t0
			a1 = 16
			invoke _sar64
			a2 = mem64[stack + frame.ch_i]
			t1 = p_dec
			t1 += SilkDecoder.prev_gain_q16
			mem32[t1 + a2 * 4] = res:32
			res >>= 6
			mem64[stack + frame.gain_q10] = res

			// Reset LastGainIndex = 10 on packet loss
			t0 = 10
			t1 = p_dec
			t1 += SilkDecoder.last_gain_idx
			mem32[t1 + a2 * 4] = t0:32

			a0 = p_dec
			a0 += SilkDecoder.prev_signal_type
			t0 = mem32[a0 + a2 * 4]
			a0 = p_dec
			a0 += SilkDecoder.lag_prev
			t1 = mem32[a0 + a2 * 4]
			t1 = sext32(t1)
			if t0 == _SIG_VOICED then
				if t1 >=s 16 then
					if t1 <=s 288 then
						t0 = 1
					else
						t0 = 0
					end
				else
					t0 = 0
				end
			else
				t0 = 0
			end
			mem64[stack + frame.voiced] = t0
			mem64[stack + frame.lag] = t1

			t0 = a2
			movi @t1, _OUT_BUF_STRIDE
			t0 *= t1
			t0 += p_scr
			t0 += _SCR_OUT_BUF
			mem64[stack + frame.out_base] = t0

			t0 = a2
			t0 <<= 6
			t0 += p_scr
			movi @t1, _SCR_S_LPC_Q14
			t0 += t1
			mem64[stack + frame.slpc_base] = t0

			t0 = a2
			t0 <<= 6
			t0 += p_scr
			movi @t1, _SCR_PREV_LPC_A_Q12
			t0 += t1
			mem64[stack + frame.alpc_base] = t0

			t0 = a2
			movi @t1, _CH_PCM_STRIDE
			t0 *= t1
			t0 += p_scr
			movi @t1, _SCR_CH_PCM
			t0 += t1
			mem64[stack + frame.pcm_base] = t0

			rng = mem32[p_dec + SilkDecoder.rng_state]

			n_i = 0
			.plc_loop:
			t0 = mem64[stack + frame.nframes]
			if n_i >=u t0 then
				goto .plc_done
			end

			movi @t0, 196314165
			rng *= t0
			movi @t0, 907633515
			rng += t0
			rng:32 := rng:32

			a0 = sext32(rng)
			a1 = 20
			invoke _sar64
			mem64[stack + frame.exc] = res

			a3 = 0
			j_i = 0
			t0 = mem64[stack + frame.slpc_base]
			t1 = mem64[stack + frame.alpc_base]
			.plc_lpc_loop:
			a2 = mem64[stack + frame.lpc_ord]
			if j_i >=u a2 then
				goto .plc_lpc_done
			end
			a0 = mem32[t0 + j_i * 4]
			a0 = sext32(a0)
			a1 = mem32[t1 + j_i * 4]
			a1 = sext32(a1)
			a0 *= a1
			a3 += a0
			j_i += 1
			goto .plc_lpc_loop
			.plc_lpc_done:

			a0 = a3
			a1 = 12
			invoke _sar64
			t0 = mem64[stack + frame.exc]
			res += t0

			movi @t0, 536870911
			if res >s t0 then
				res = t0
			end
			movi @t0, -536870912
			if res <s t0 then
				res = t0
			end

			t0 = mem64[stack + frame.slpc_base]
			j_i = 15
			while j_i >u 0 do
				a2 = j_i
				a2 -= 1
				t1 = mem32[t0 + a2 * 4]
				mem32[t0 + j_i * 4] = t1:32
				j_i -= 1
			end
			mem32[t0] = res:32

			a0 := res
			t0 = mem64[stack + frame.gain_q10]
			a0 *= t0
			a1 = 24
			invoke _sar64
			movi @t0, 32767
			if res >s t0 then
				res = t0
			end
			movi @t0, -32768
			if res <s t0 then
				res = t0
			end

			t0 = mem64[stack + frame.pcm_base]
			mem16[t0 + n_i * 2] = res

			n_i += 1
			goto .plc_loop
			.plc_done:

			mem32[p_dec + SilkDecoder.rng_state] = rng:32
		end
		ret
	end

// ============================================================================
// Output Channel Formatting & Integrated 8/12/16 kHz -> 48 kHz Polyphase FIR
// ============================================================================

// _write_native_out(p_scr: *u8, p_desc: *const SilkFrameDesc, total_native_frames: u32) -> isize
_write_native_out:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_scr @ abi.s0, p_dst @ abi.s1, n_i @ abi.s2, nframes @ abi.s3, coded_ch @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_ch: u64, ch0_p: u64, ch1_p: u64), align 16
			p_scr = a0
			p_dst = mem64[a1 + SilkFrameDesc.dst_f32]
			nframes = a2
			coded_ch = mem32[a1 + SilkFrameDesc.coded_channels]
			t0 = mem32[a1 + SilkFrameDesc.out_channels]
			mem64[stack + frame.out_ch] = t0

			movi @t0, _SCR_CH_PCM
			t0 += p_scr
			mem64[stack + frame.ch0_p] = t0
			movi @t1, _CH_PCM_STRIDE
			t0 += t1
			mem64[stack + frame.ch1_p] = t0

			n_i = 0
			while n_i <u nframes do
				t0 = mem64[stack + frame.ch0_p]
				a0 = mem16[t0 + n_i * 2]
				a0 = sext16(a0)
				t1 = mem64[stack + frame.out_ch]
				if t1 == 1 then
					if coded_ch == 2 then
						t0 = mem64[stack + frame.ch1_p]
						t1 = mem16[t0 + n_i * 2]
						t1 = sext16(t1)
						a0 += t1
						a1 = 1
						invoke _sar64
						a0 := res
					end
					invoke fb.from_i64
					a0 := res
					movi @a1, _F64_INV_32768
					invoke fb.mul
					a0 := res
					invoke _clamp_f64_to_f32
					mem32[p_dst + n_i * 4] = res:32
				else
					invoke fb.from_i64
					a0 := res
					movi @a1, _F64_INV_32768
					invoke fb.mul
					a0 := res
					invoke _clamp_f64_to_f32
					t1 = n_i
					t1 <<= 3
					t1 += p_dst
					mem32[t1] = res:32
					if coded_ch == 2 then
						t0 = mem64[stack + frame.ch1_p]
						a0 = mem16[t0 + n_i * 2]
						a0 = sext16(a0)
						invoke fb.from_i64
						a0 := res
						movi @a1, _F64_INV_32768
						invoke fb.mul
						a0 := res
						invoke _clamp_f64_to_f32
					end
					t1 = n_i
					t1 <<= 3
					t1 += p_dst
					mem32[t1 + 4] = res:32
				end
				n_i += 1
			end

			res = nframes
		end
		ret
	end

// _upsample_48k(p_dec: *SilkDecoder, p_desc: *const SilkFrameDesc, total_native_frames: u32) -> isize
_upsample_48k:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_scr @ abi.s0, p_dst @ abi.s1, ch_i @ abi.s2, n_i @ abi.s3, ph_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nframes: u64, ratio: u64, out_ch: u64, coded_ch: u64, poly_tbl: u64, hist_p: u64, pcm_p: u64, tap_i: u64, acc_f64: u64, tmp_f64: u64), align 16
			p_scr = mem64[a0 + SilkDecoder.scratch]
			p_dst = mem64[a1 + SilkFrameDesc.dst_f32]
			mem64[stack + frame.nframes] = a2

			t0 = mem32[a1 + SilkFrameDesc.out_channels]
			mem64[stack + frame.out_ch] = t0
			t0 = mem32[a1 + SilkFrameDesc.coded_channels]
			mem64[stack + frame.coded_ch] = t0

			t0 = mem32[a1 + SilkFrameDesc.fs_khz]
			if t0 == 8 then
				t1 = 6
				addr.near @a0, _tbl_poly_8k
			elseif t0 == 12 then
				t1 = 4
				addr.near @a0, _tbl_poly_12k
			else
				t1 = 3
				addr.near @a0, _tbl_poly_16k
			end
			mem64[stack + frame.ratio] = t1
			mem64[stack + frame.poly_tbl] = a0

			// If coded_ch == 2 and out_ch == 1, downmix ch0 in-place
			t0 = mem64[stack + frame.out_ch]
			t1 = mem64[stack + frame.coded_ch]
			if t0 == 1 then
				if t1 == 2 then
					n_i = 0
					.up_dmix_loop:
					t0 = mem64[stack + frame.nframes]
					if n_i >=u t0 then
						goto .up_dmix_done
					end
					movi @t0, _SCR_CH_PCM
					t0 += p_scr
					a0 = mem16[t0 + n_i * 2]
					a0 = sext16(a0)
					movi @t1, _CH_PCM_STRIDE
					t0 += t1
					a1 = mem16[t0 + n_i * 2]
					a1 = sext16(a1)
					a0 += a1
					a1 = 1
					invoke _sar64
					movi @t0, _SCR_CH_PCM
					t0 += p_scr
					mem16[t0 + n_i * 2] = res
					n_i += 1
					goto .up_dmix_loop
					.up_dmix_done:
				end
			end

			ch_i = 0
			.up_ch_loop:
			t0 = mem64[stack + frame.out_ch]
			if ch_i >=u t0 then
				goto .up_ch_done
			end

			t0 = ch_i
			t1 = mem64[stack + frame.coded_ch]
			if t0 >=u t1 then
				t0 = 0
			end
			movi @t1, _CH_PCM_STRIDE
			t0 *= t1
			t0 += p_scr
			movi @t1, _SCR_CH_PCM
			t0 += t1
			mem64[stack + frame.pcm_p] = t0

			t0 = ch_i
			t0 <<= 7
			t0 += p_scr
			movi @t1, _SCR_RESAMP_HIST
			t0 += t1
			mem64[stack + frame.hist_p] = t0

			n_i = 0
			.up_n_loop:
			t0 = mem64[stack + frame.nframes]
			if n_i >=u t0 then
				goto .up_n_done
			end

			// Shift 8-tap f32 history and push new sample (i16 -> f32)
			t0 = mem64[stack + frame.hist_p]
			t1 = 0
			while t1 <u 7 do
				a2 = t1
				a2 += 1
				a0 = mem32[t0 + a2 * 4]
				mem32[t0 + t1 * 4] = a0:32
				t1 += 1
			end
			t1 = mem64[stack + frame.pcm_p]
			a0 = mem16[t1 + n_i * 2]
			a0 = sext16(a0)
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_INV_32768
			invoke fb.mul
			a0 := res
			invoke fb.to_f32
			t0 = mem64[stack + frame.hist_p]
			mem32[t0 + 28] = res:32

			ph_i = 0
			.up_ph_loop:
			t0 = mem64[stack + frame.ratio]
			if ph_i >=u t0 then
				goto .up_ph_done
			end

			t0 = 0
			mem64[stack + frame.acc_f64] = t0
			mem64[stack + frame.tap_i] = t0
			.up_tap_loop:
			t1 = mem64[stack + frame.tap_i]
			if t1 >=u 8 then
				goto .up_tap_done
			end
			t0 = mem64[stack + frame.hist_p]
			a0 = mem32[t0 + t1 * 4]
			invoke fb.from_f32
			mem64[stack + frame.tmp_f64] = res

			t0 = ph_i
			t0 <<= 3
			t1 = mem64[stack + frame.tap_i]
			t0 += t1
			t1 = mem64[stack + frame.poly_tbl]
			a0 = mem32[t1 + t0 * 4]
			invoke fb.from_f32

			a0 := res
			a1 = mem64[stack + frame.tmp_f64]
			invoke fb.mul
			a0 := res
			a1 = mem64[stack + frame.acc_f64]
			invoke fb.add
			mem64[stack + frame.acc_f64] = res

			t1 = mem64[stack + frame.tap_i]
			t1 += 1
			mem64[stack + frame.tap_i] = t1
			goto .up_tap_loop
			.up_tap_done:

			a0 = mem64[stack + frame.acc_f64]
			invoke _clamp_f64_to_f32

			t0 = n_i
			t1 = mem64[stack + frame.ratio]
			t0 *= t1
			t0 += ph_i
			t1 = mem64[stack + frame.out_ch]
			t0 *= t1
			t0 += ch_i
			mem32[p_dst + t0 * 4] = res:32

			ph_i += 1
			goto .up_ph_loop
			.up_ph_done:

			n_i += 1
			goto .up_n_loop
			.up_n_done:

			ch_i += 1
			goto .up_ch_loop
			.up_ch_done:

			res = mem64[stack + frame.nframes]
			t0 = mem64[stack + frame.ratio]
			res *= t0
		end
		ret
	end

// ============================================================================
// Public Entry Point: decode_frame
// ============================================================================

// decode_frame(dec: *SilkDecoder, desc: *const SilkFrameDesc) -> isize
decode_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_dec @ abi.s0, p_desc @ abi.s1, p_scr @ abi.s2, ch_i @ abi.s3, fr_i @ abi.s4

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_ec: u64, fs_khz: u64, dur_ms: u64, nframes: u64, nb_subfr: u64, subfr_len: u64, frame_len: u64, coded_ch: u64, out_ch: u64, is_plc: u64, total_native: u64), align 16
			p_dec = a0
			p_desc = a1
			p_scr = mem64[p_dec + SilkDecoder.scratch]

			t0 = mem32[p_dec + SilkDecoder.initialized]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .df_done
			end
			if p_scr == 0 then
				res = at.Status.INVALID
				goto .df_done
			end

			t0 = mem64[p_desc + SilkFrameDesc.dst_f32]
			if t0 == 0 then
				res = at.Status.INVALID
				goto .df_done
			end

			t0 = mem32[p_desc + SilkFrameDesc.is_plc]
			mem64[stack + frame.is_plc] = t0
			t1 = mem64[p_desc + SilkFrameDesc.ec]
			mem64[stack + frame.p_ec] = t1
			if t0 == 0 then
				if t1 == 0 then
					res = at.Status.INVALID
					goto .df_done
				end
			end

			t0 = mem32[p_desc + SilkFrameDesc.fs_khz]
			if t0 ~= 8 then
				if t0 ~= 12 then
					if t0 ~= 16 then
						res = at.Status.INVALID
						goto .df_done
					end
				end
			end
			mem64[stack + frame.fs_khz] = t0
			mem32[p_dec + SilkDecoder.fs_khz] = t0:32

			t0 = mem32[p_desc + SilkFrameDesc.duration_ms]
			mem64[stack + frame.dur_ms] = t0
			match t0
				when 10 then
					t1 = 1
					mem64[stack + frame.nframes] = t1
					t1 = 2
					mem64[stack + frame.nb_subfr] = t1
				when 20 then
					t1 = 1
					mem64[stack + frame.nframes] = t1
					t1 = 4
					mem64[stack + frame.nb_subfr] = t1
				when 40 then
					t1 = 2
					mem64[stack + frame.nframes] = t1
					t1 = 4
					mem64[stack + frame.nb_subfr] = t1
				when 60 then
					t1 = 3
					mem64[stack + frame.nframes] = t1
					t1 = 4
					mem64[stack + frame.nb_subfr] = t1
				else
					res = at.Status.INVALID
					goto .df_done
			end

			t0 = mem32[p_desc + SilkFrameDesc.coded_channels]
			if t0 <u 1 then
				res = at.Status.INVALID
				goto .df_done
			end
			if t0 >u 2 then
				res = at.Status.INVALID
				goto .df_done
			end
			mem64[stack + frame.coded_ch] = t0

			t0 = mem32[p_desc + SilkFrameDesc.out_channels]
			if t0 <u 1 then
				res = at.Status.INVALID
				goto .df_done
			end
			if t0 >u 2 then
				res = at.Status.INVALID
				goto .df_done
			end
			mem64[stack + frame.out_ch] = t0

			// Detect fs_khz change -> reset channel synthesis & prediction state
			movi @t0, _SCR_STEREO_STATE
			t0 += p_scr
			t1 = mem32[t0 + _ST_PREV_FS_KHZ]
			a0 = mem64[stack + frame.fs_khz]
			if t1 ~= a0 then
				mem32[t0 + _ST_PREV_FS_KHZ] = a0:32
				a1 = 1
				mem32[t0 + _ST_FIRST_RESET] = a1:32
				mem32[t0 + _ST_FIRST_RESET + 4] = a1:32
				a1 = 0
				mem32[t0 + _ST_EC_PREV_LAG] = a1:32
				mem32[t0 + _ST_EC_PREV_LAG + 4] = a1:32
				mem32[t0 + _ST_EC_PREV_SIG] = a1:32
				mem32[t0 + _ST_EC_PREV_SIG + 4] = a1:32

				a1 = 100
				mem32[p_dec + SilkDecoder.lag_prev] = a1:32
				mem32[p_dec + SilkDecoder.lag_prev + 4] = a1:32
				a1 = 10
				mem32[p_dec + SilkDecoder.last_gain_idx] = a1:32
				mem32[p_dec + SilkDecoder.last_gain_idx + 4] = a1:32
				a1 = 0
				mem32[p_dec + SilkDecoder.prev_signal_type] = a1:32
				mem32[p_dec + SilkDecoder.prev_signal_type + 4] = a1:32

				a0 = p_scr
				a0 += _SCR_OUT_BUF
				movi @a1, 2688
				invoke _zero_mem
				a0 = p_scr
				movi @t0, _SCR_S_LPC_Q14
				a0 += t0
				a1 = 128
				invoke _zero_mem
				a0 = p_scr
				movi @t0, _SCR_RESAMP_HIST
				a0 += t0
				a1 = 256
				invoke _zero_mem
			end

			t0 = mem64[stack + frame.fs_khz]
			t1 = 5
			t0 *= t1
			mem64[stack + frame.subfr_len] = t0
			t1 = mem64[stack + frame.nb_subfr]
			t0 *= t1
			mem64[stack + frame.frame_len] = t0
			t1 = mem64[stack + frame.nframes]
			t0 *= t1
			mem64[stack + frame.total_native] = t0

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem64[stack + frame.fs_khz]
			mem32[t0 + _CTX_FS_KHZ] = t1:32
			a0 = t1
			a1 = 20
			a0 *= a1
			mem32[t0 + _CTX_LTP_MEM_LEN] = a0:32
			if t1 == 16 then
				t1 = 16
			else
				t1 = 10
			end
			mem32[t0 + _CTX_LPC_ORDER] = t1:32
			t1 = mem64[stack + frame.dur_ms]
			mem32[t0 + _CTX_DUR_MS] = t1:32
			t1 = mem64[stack + frame.nframes]
			mem32[t0 + _CTX_NFRAMES] = t1:32
			t1 = mem64[stack + frame.nb_subfr]
			mem32[t0 + _CTX_NB_SUBFR] = t1:32
			t1 = mem64[stack + frame.subfr_len]
			mem32[t0 + _CTX_SUBFR_LEN] = t1:32
			t1 = mem64[stack + frame.frame_len]
			mem32[t0 + _CTX_FRAME_LEN] = t1:32
			t1 = mem64[stack + frame.coded_ch]
			mem32[t0 + _CTX_CODED_CH] = t1:32
			t1 = mem64[stack + frame.out_ch]
			mem32[t0 + _CTX_OUT_CH] = t1:32

			// ---- PLC Path ----
			t0 = mem64[stack + frame.is_plc]
			if t0 ~= 0 then
				t0 = mem32[p_dec + SilkDecoder.loss_count]
				t0:32 += 1
				mem32[p_dec + SilkDecoder.loss_count] = t0:32

				ch_i = 0
				.df_plc_loop:
				t0 = mem64[stack + frame.coded_ch]
				if ch_i >=u t0 then
					goto .df_emit_output
				end
				a0 = p_dec
				a1 = p_scr
				a2 = ch_i
				a3 = mem64[stack + frame.total_native]
				invoke _plc_channel
				ch_i += 1
				goto .df_plc_loop
			end

			t0 = 0
			mem32[p_dec + SilkDecoder.loss_count] = t0:32

			// ---- 1. Header Flags: VAD (nframes) + LBRR (1) per channel ----
			ch_i = 0
			.df_hdr_ch_loop:
			t0 = mem64[stack + frame.coded_ch]
			if ch_i >=u t0 then
				goto .df_hdr_done
			end
			fr_i = 0
			.df_hdr_fr_loop:
			t0 = mem64[stack + frame.nframes]
			if fr_i >=u t0 then
				goto .df_hdr_fr_done
			end
			a0 = mem64[stack + frame.p_ec]
			a1 = 1
			invoke ec.dec_bit_logp
			t0 = ch_i
			t1 = 3
			t0 *= t1
			t0 += fr_i
			movi @t1, _SCR_VAD_FLAGS
			t1 += p_scr
			mem32[t1 + t0 * 4] = res:32
			fr_i += 1
			goto .df_hdr_fr_loop
			.df_hdr_fr_done:

			a0 = mem64[stack + frame.p_ec]
			a1 = 1
			invoke ec.dec_bit_logp
			movi @t1, _SCR_LBRR_FLAGS
			t1 += p_scr
			mem32[t1 + ch_i * 4] = res:32
			ch_i += 1
			goto .df_hdr_ch_loop
			.df_hdr_done:

			// ---- 2. LBRR Per-Frame Flags ----
			ch_i = 0
			.df_lbrr_flg_loop:
			t0 = mem64[stack + frame.coded_ch]
			if ch_i >=u t0 then
				goto .df_lbrr_flg_done
			end
			movi @t1, _SCR_LBRR_FLAGS
			t1 += p_scr
			t0 = mem32[t1 + ch_i * 4]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.nframes]
				if t0 == 1 then
					res = 1
				elseif t0 == 2 then
					a0 = mem64[stack + frame.p_ec]
					addr.near @a1, _tbl_lbrr_2_icdf
					a2 = 8
					invoke ec.dec_icdf
					res += 1
				else
					a0 = mem64[stack + frame.p_ec]
					addr.near @a1, _tbl_lbrr_3_icdf
					a2 = 8
					invoke ec.dec_icdf
					res += 1
				end
				movi @t1, _SCR_LBRR_FLAGS
				t1 += p_scr
				t1 += 8
				mem32[t1 + ch_i * 4] = res:32
			else
				t0 = 0
				t1 += 8
				mem32[t1 + ch_i * 4] = t0:32
			end
			ch_i += 1
			goto .df_lbrr_flg_loop
			.df_lbrr_flg_done:

			// Skip any LBRR frames cleanly (matching dec_API.c)
			fr_i = 0
			.df_lbrr_fr_loop:
			t0 = mem64[stack + frame.nframes]
			if fr_i >=u t0 then
				goto .df_lbrr_skip_done
			end
			ch_i = 0
			.df_lbrr_ch_loop:
			t0 = mem64[stack + frame.coded_ch]
			if ch_i >=u t0 then
				goto .df_lbrr_ch_done
			end
			a0 = 1
			a1 = fr_i
			invoke _shl64
			movi @t1, _SCR_LBRR_FLAGS
			t1 += p_scr
			t1 += 8
			t0 = mem32[t1 + ch_i * 4]
			t0 &= res
			if t0 ~= 0 then
				// If stereo & ch_i == 0, decode stereo pred (and mid_only if side LBRR == 0)
				t0 = mem64[stack + frame.coded_ch]
				if t0 == 2 then
					if ch_i == 0 then
						movi @t1, _SCR_LBRR_FLAGS
						t1 += p_scr
						t1 += 12
						t0 = mem32[t1]
						t0 &= res
						a2 = t0
						a0 = mem64[stack + frame.p_ec]
						a1 = p_scr
						invoke _stereo_decode_pred
					end
				end

				// condCoding = CODE_COND if fr_i > 0 && prev LBRR flag set else CODE_INDEP
				if fr_i >u 0 then
					a0 = 1
					a1 = fr_i
					a1 -= 1
					invoke _shl64
					movi @t1, _SCR_LBRR_FLAGS
					t1 += p_scr
					t1 += 8
					t0 = mem32[t1 + ch_i * 4]
					t0 &= res
					a3 = fr_i
					if t0 ~= 0 then
						t0 = _CODE_COND
						t0 <<= 8
						a3 |= t0
					end
				else
					a3 = fr_i
				end

				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				t1 = 1
				mem32[t0 + _CTX_IS_LBRR] = t1:32
				mem32[t0 + _CTX_VAD_CUR] = t1:32
				a0 = p_dec
				a1 = p_desc
				a2 = ch_i
				invoke _decode_channel_frame
			end
			ch_i += 1
			goto .df_lbrr_ch_loop
			.df_lbrr_ch_done:
			fr_i += 1
			goto .df_lbrr_fr_loop
			.df_lbrr_skip_done:

			// ---- 3. Regular SILK Frames ----
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = 0
			mem32[t0 + _CTX_IS_LBRR] = t1:32

			fr_i = 0
			.df_reg_loop:
			t0 = mem64[stack + frame.nframes]
			if fr_i >=u t0 then
				goto .df_emit_output
			end

			t0 = mem64[stack + frame.coded_ch]
			if t0 == 2 then
				movi @t1, _SCR_VAD_FLAGS
				t1 += p_scr
				t1 += 12
				a2 = mem32[t1 + fr_i * 4]
				a0 = mem64[stack + frame.p_ec]
				a1 = p_scr
				invoke _stereo_decode_pred

				// Reset side channel state if switching from mid_only=1 to mid_only=0
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				t1 = mem32[t0 + _CTX_MID_ONLY]
				if t1 == 0 then
					movi @t0, _SCR_STEREO_STATE
					t0 += p_scr
					t1 = mem32[t0 + _ST_PREV_MID_ONLY]
					if t1 ~= 0 then
						a0 = p_scr
						a0 += _SCR_OUT_BUF
						movi @t1, _OUT_BUF_STRIDE
						a0 += t1
						a1 = t1
						invoke _zero_mem
						a0 = p_scr
						movi @t1, _SCR_S_LPC_Q14
						a0 += t1
						a0 += 64
						a1 = 64
						invoke _zero_mem
						t0 = 100
						mem32[p_dec + SilkDecoder.lag_prev + 4] = t0:32
						t0 = 10
						mem32[p_dec + SilkDecoder.last_gain_idx + 4] = t0:32
						t0 = 0
						mem32[p_dec + SilkDecoder.prev_signal_type + 4] = t0:32
						movi @t0, _SCR_STEREO_STATE
						t0 += p_scr
						t1 = 1
						mem32[t0 + _ST_FIRST_RESET + 4] = t1:32
					end
				end
			end

			// Decode mid (ch 0): condCoding = (fr_i == 0) ? CODE_INDEP : CODE_COND
			movi @t1, _SCR_VAD_FLAGS
			t1 += p_scr
			t0 = mem32[t1 + fr_i * 4]
			movi @t1, _SCR_FRAME_CTX
			t1 += p_scr
			mem32[t1 + _CTX_VAD_CUR] = t0:32
			a3 = fr_i
			if fr_i >u 0 then
				t0 = _CODE_COND
				t0 <<= 8
				a3 |= t0
			end
			a0 = p_dec
			a1 = p_desc
			a2 = 0
			invoke _decode_channel_frame

			// Decode side (ch 1) if stereo, else copy mono with 1-sample sMid buffering
			t0 = mem64[stack + frame.coded_ch]
			if t0 == 2 then
				movi @t1, _SCR_FRAME_CTX
				t1 += p_scr
				t0 = mem32[t1 + _CTX_MID_ONLY]
				if t0 == 0 then
					movi @t1, _SCR_VAD_FLAGS
					t1 += p_scr
					t1 += 12
					t0 = mem32[t1 + fr_i * 4]
					movi @t1, _SCR_FRAME_CTX
					t1 += p_scr
					mem32[t1 + _CTX_VAD_CUR] = t0:32

					a3 = fr_i
					if fr_i >u 0 then
						movi @t0, _SCR_STEREO_STATE
						t0 += p_scr
						t1 = mem32[t0 + _ST_PREV_MID_ONLY]
						if t1 ~= 0 then
							t0 = _CODE_INDEP_NO_LTP
						else
							t0 = _CODE_COND
						end
						t0 <<= 8
						a3 |= t0
					end
					a0 = p_dec
					a1 = p_desc
					a2 = 1
					invoke _decode_channel_frame
				else
					movi @a0, _SCR_FRAME_TMP
					a0 += p_scr
					movi @t0, _FRAME_TMP_STRIDE
					a0 += t0
					a0 += 4
					a1 = mem64[stack + frame.frame_len]
					a1 <<= 1
					invoke _zero_mem
				end

				// Update prev_decode_only_middle
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				t1 = mem32[t0 + _CTX_MID_ONLY]
				movi @t0, _SCR_STEREO_STATE
				t0 += p_scr
				mem32[t0 + _ST_PREV_MID_ONLY] = t1:32

				a0 = p_dec
				a1 = p_scr
				a2 = fr_i
				t0 = mem64[stack + frame.frame_len]
				a2 *= t0
				a3 = t0
				invoke _stereo_unmix
			else
				// Mono: 2-sample sMid buffering matching dec_API.c, copy x1[1..flen] -> _SCR_CH_PCM[0][fr_i*flen..]
				movi @a0, _SCR_FRAME_TMP
				a0 += p_scr
				movi @t0, _SCR_STEREO_STATE
				t0 += p_scr
				t1 = mem32[t0 + _ST_SMID]
				mem32[a0] = t1:32
				a1 = mem64[stack + frame.frame_len]
				a2 = a1
				a2 <<= 1
				t1 = mem32[a0 + a2]
				mem32[t0 + _ST_SMID] = t1:32

				movi @a2, _SCR_CH_PCM
				a2 += p_scr
				t0 = fr_i
				t0 *= a1
				t0 <<= 1
				a2 += t0

				ch_i = 0
				while ch_i <u a1 do
					t0 = ch_i
					t0 += 1
					t1 = mem16[a0 + t0 * 2]
					mem16[a2 + ch_i * 2] = t1
					ch_i += 1
				end
			end

			fr_i += 1
			goto .df_reg_loop

			// ---- 4. Emit Output ----
			.df_emit_output:
			t0 = mem32[p_desc + SilkFrameDesc.resample_48k]
			if t0 ~= 0 then
				a0 = p_dec
				a1 = p_desc
				a2 = mem64[stack + frame.total_native]
				invoke _upsample_48k
			else
				a0 = p_scr
				a1 = p_desc
				a2 = mem64[stack + frame.total_native]
				invoke _write_native_out
			end

			.df_done:
		end
		ret
	end

end
