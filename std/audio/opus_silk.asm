// std/audio/opus_silk.asm — Layer 1: Freestanding RFC 6716 §4.2 Opus SILK Speech Decoder + 48 kHz Upsampler
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/audio/opus_ec.asm, std/math_f64_bits.asm (0 bytes on import, pin-safe).
// Regions: rodata (align=16), text (align=16) (callers emitting silk.text must also emit silk.rodata, ec.text, and fb.text).

module_version 1, 0, 0

import "types.asm" as at
import "opus_ec.asm" as ec
import "../math_f64_bits.asm" as fb

// ============================================================================
// Constants & Scratch Layout
// ============================================================================

_SIG_INACTIVE = 0
_SIG_UNVOICED = 1
_SIG_VOICED = 2

_SCR_PREV_NLSF_Q15 = 0
_SCR_OUT_BUF = 128
_SCR_S_LPC_Q14 = 4224
_SCR_RESAMP_HIST = 4352
_SCR_PREV_LPC_A_Q12 = 4608
_SCR_STEREO_PREV_MID = 4736
_SCR_VAD_FLAGS = 4864
_SCR_LBRR_FLAGS = 4896
_SCR_GAINS_Q16 = 4928
_SCR_NLSF_Q15 = 4944
_SCR_NLSF_INTERP_Q15 = 5008
_SCR_LPC_A_Q12 = 5072
_SCR_PITCH_LAGS = 5200
_SCR_LTP_COEF_Q7 = 5216
_SCR_EXC_Q14 = 5296
_SCR_PULSES = 6576
_SCR_BLOCK_NPULSES = 7856
_SCR_BLOCK_LSB = 7952
_SCR_CH_PCM = 8048
_SCR_WORK_POLY = 15728
_SCR_FRAME_CTX = 16112
_SCRATCH_SIZE = 16384

_OUT_BUF_STRIDE = 2048
_OUT_BUF_HIST = 320
_CH_PCM_STRIDE = 3840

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

_F64_SCALE_Q30_PCM = 0x3D20000000000000
_F64_INV_8192 = 0x3F20000000000000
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
	stack_max 1024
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

contract _log2lin
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _cos_q12
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _clamp_f64_to_f32
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

contract _nlsf_stabilize
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 160
	stack_net 0
end

contract _nlsf2a
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _decode_split
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_max 128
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
	stack_max 480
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
	stack_max 384
	stack_net 0
end

contract _synth_frame
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

contract _decode_channel_frame
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile, abi.lr, flags
	stack_max 640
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
	clobbers abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

contract _plc_channel
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile, abi.lr, flags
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
	byte 192, 134, 88, 53, 28, 13, 5, 0, 246, 214, 152, 90, 44, 17, 5, 0
	byte 246, 215, 154, 91, 44, 17, 5, 0
_tbl_delta_gain_icdf:
	byte 252, 245, 232, 190, 86, 48, 33, 25, 20, 16, 13, 11, 9, 8, 7, 6
	byte 5, 5, 4, 4, 3, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1
	byte 1, 1, 1, 1, 1, 1, 1, 1, 0
_tbl_nlsf_interp_icdf:
	byte 243, 221, 192, 181, 0
_tbl_nlsf_ext_icdf:
	byte 100, 0
_tbl_nlsf_cb1_icdf:
	byte 248, 240, 232, 224, 216, 208, 200, 192, 184, 176, 168, 160, 152, 144, 136, 128
	byte 120, 112, 104, 96, 88, 80, 72, 64, 56, 48, 40, 32, 24, 16, 8, 0
_tbl_nlsf_cb2_icdf:
	byte 254, 251, 241, 205, 51, 15, 5, 2, 0
_tbl_nlsf_cb1_nb:
	byte 5, 8, 17, 39, 70, 106, 144, 179, 209, 234, 5, 10, 25, 49, 81, 118
	byte 154, 187, 215, 237, 6, 16, 34, 60, 93, 129, 165, 196, 221, 240, 9, 22
	byte 43, 70, 104, 140, 175, 205, 227, 244, 12, 29, 51, 81, 116, 152, 186, 213
	byte 234, 247, 16, 35, 60, 91, 127, 163, 196, 222, 240, 250, 19, 41, 69, 102
	byte 138, 175, 207, 231, 246, 253, 22, 47, 77, 112, 150, 186, 217, 239, 251, 254
	byte 8, 18, 32, 51, 74, 102, 132, 163, 195, 226, 11, 24, 40, 61, 86, 113
	byte 143, 172, 201, 229, 14, 30, 49, 72, 97, 125, 153, 181, 207, 232, 17, 36
	byte 58, 82, 108, 136, 163, 189, 213, 235, 21, 43, 67, 93, 120, 148, 174, 198
	byte 220, 239, 24, 49, 75, 103, 131, 159, 184, 207, 226, 242, 27, 55, 84, 113
	byte 143, 170, 195, 216, 232, 245, 30, 61, 93, 124, 154, 182, 205, 224, 238, 248
	byte 16, 32, 47, 62, 79, 98, 120, 148, 181, 217, 19, 38, 56, 73, 90, 109
	byte 131, 157, 187, 220, 23, 44, 64, 83, 101, 120, 141, 166, 193, 224, 26, 50
	byte 73, 94, 113, 132, 152, 174, 199, 227, 29, 57, 82, 104, 124, 143, 162, 183
	byte 206, 230, 32, 63, 90, 115, 136, 155, 173, 192, 212, 233, 36, 69, 99, 125
	byte 147, 166, 183, 200, 218, 237, 39, 75, 108, 136, 158, 177, 194, 209, 224, 240
	byte 24, 46, 62, 74, 83, 93, 109, 133, 167, 209, 28, 52, 71, 84, 94, 105
	byte 119, 142, 173, 212, 31, 58, 80, 95, 106, 116, 130, 150, 179, 215, 34, 64
	byte 88, 105, 117, 127, 140, 159, 185, 219, 37, 71, 97, 116, 129, 139, 151, 168
	byte 192, 222, 41, 77, 106, 126, 140, 150, 161, 176, 198, 225, 44, 83, 114, 137
	byte 151, 162, 172, 185, 204, 228, 47, 89, 123, 147, 163, 173, 182, 194, 210, 232
_tbl_nlsf_cb1_wb:
	byte 5, 8, 11, 14, 21, 36, 55, 76, 100, 124, 148, 171, 192, 210, 227, 242
	byte 5, 8, 11, 18, 30, 46, 66, 88, 111, 135, 158, 180, 199, 216, 231, 244
	byte 5, 8, 15, 26, 39, 56, 77, 99, 123, 146, 169, 189, 207, 222, 235, 246
	byte 6, 13, 22, 33, 49, 67, 88, 111, 134, 157, 179, 198, 215, 228, 239, 248
	byte 8, 17, 28, 41, 58, 77, 99, 122, 145, 168, 189, 207, 223, 234, 243, 250
	byte 10, 21, 34, 49, 67, 87, 110, 133, 157, 179, 200, 217, 230, 241, 248, 252
	byte 12, 25, 40, 57, 76, 98, 121, 145, 168, 190, 210, 226, 238, 247, 251, 254
	byte 14, 29, 46, 64, 85, 108, 132, 156, 180, 201, 220, 235, 245, 248, 251, 254
	byte 5, 10, 17, 25, 36, 48, 63, 79, 97, 116, 136, 156, 176, 196, 216, 236
	byte 7, 15, 23, 33, 45, 58, 74, 90, 108, 127, 146, 165, 184, 203, 221, 238
	byte 9, 19, 29, 41, 54, 69, 85, 102, 120, 138, 156, 174, 192, 209, 225, 241
	byte 11, 23, 35, 49, 63, 79, 96, 113, 131, 149, 167, 183, 200, 215, 229, 243
	byte 13, 27, 41, 56, 73, 89, 107, 125, 143, 160, 177, 193, 207, 221, 233, 245
	byte 15, 31, 47, 64, 82, 100, 118, 136, 154, 171, 187, 202, 215, 227, 237, 247
	byte 18, 35, 53, 72, 91, 110, 129, 148, 166, 182, 198, 211, 223, 233, 241, 249
	byte 20, 40, 60, 80, 100, 120, 140, 159, 177, 193, 208, 220, 231, 239, 246, 251
	byte 10, 21, 31, 41, 51, 60, 71, 82, 94, 108, 123, 141, 161, 183, 206, 231
	byte 13, 25, 37, 48, 60, 71, 82, 93, 105, 119, 134, 150, 169, 189, 210, 233
	byte 15, 29, 43, 56, 69, 81, 93, 105, 117, 130, 144, 160, 176, 195, 214, 235
	byte 17, 33, 49, 64, 78, 91, 104, 116, 128, 141, 154, 169, 184, 201, 219, 237
	byte 19, 37, 55, 72, 87, 102, 115, 128, 140, 152, 165, 178, 192, 207, 223, 239
	byte 21, 42, 61, 80, 96, 112, 126, 139, 151, 163, 175, 187, 200, 213, 227, 241
	byte 23, 46, 67, 87, 106, 122, 137, 151, 163, 174, 185, 196, 208, 219, 231, 243
	byte 25, 50, 73, 95, 115, 133, 148, 162, 174, 185, 196, 205, 215, 225, 235, 246
	byte 16, 31, 45, 56, 65, 73, 79, 85, 91, 100, 111, 126, 146, 169, 196, 225
	byte 18, 35, 51, 64, 74, 83, 90, 96, 103, 111, 121, 136, 153, 175, 200, 227
	byte 20, 39, 57, 72, 84, 93, 101, 107, 114, 122, 132, 145, 161, 181, 204, 229
	byte 22, 44, 63, 79, 93, 104, 112, 119, 126, 133, 142, 154, 169, 187, 208, 232
	byte 24, 48, 69, 87, 102, 114, 123, 130, 137, 144, 152, 163, 177, 193, 212, 234
	byte 27, 52, 75, 95, 111, 124, 134, 142, 149, 155, 163, 172, 184, 199, 217, 236
	byte 29, 56, 81, 103, 120, 135, 145, 153, 160, 166, 173, 182, 192, 205, 221, 238
	byte 31, 60, 87, 110, 130, 145, 156, 165, 171, 177, 183, 191, 200, 211, 225, 240
_tbl_nlsf_pred_q8:
	byte 96, 112, 112, 112, 112, 112, 112, 112, 112, 112, 112, 112, 112, 112, 96, 0
_tbl_pitch_lag_icdf:
	byte 253, 250, 244, 233, 212, 182, 150, 131, 120, 110, 98, 85, 72, 60, 49, 40
	byte 32, 25, 19, 15, 13, 11, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
_tbl_pitch_delta_icdf:
	byte 210, 208, 206, 203, 199, 193, 183, 168, 142, 104, 74, 52, 37, 27, 20, 14
	byte 10, 7, 4, 2, 0
_tbl_pitch_contour_nb20_icdf:
	byte 223, 201, 183, 167, 152, 138, 124, 111, 98, 88, 0
_tbl_pitch_contour_nb10_icdf:
	byte 165, 119, 0
_tbl_pitch_contour_wb20_icdf:
	byte 248, 241, 233, 226, 218, 211, 203, 196, 188, 181, 173, 166, 158, 151, 143, 136
	byte 128, 120, 113, 105, 98, 90, 83, 75, 68, 60, 53, 45, 38, 30, 23, 15
	byte 8, 0
_tbl_pitch_contour_wb10_icdf:
	byte 223, 191, 165, 144, 126, 110, 95, 81, 68, 56, 44, 0
_tbl_pitch_contour_nb20_off:
	byte 0, 0, 0, 0, 255, 0, 0, 1, 1, 0, 0, 255, 254, 255, 0, 1
	byte 2, 1, 0, 255, 255, 255, 1, 1, 1, 1, 255, 255, 0, 1, 1, 0
	byte 0, 255, 255, 0, 254, 0, 1, 2, 2, 0, 255, 254
_tbl_pitch_contour_nb10_off:
	byte 0, 0, 255, 1, 1, 255
_tbl_pitch_contour_wb20_off:
	byte 253, 253, 2, 3, 254, 254, 2, 2, 255, 254, 1, 1, 0, 255, 1, 0
	byte 1, 255, 0, 255, 2, 0, 0, 254, 3, 0, 255, 253, 253, 254, 2, 3
	byte 254, 254, 1, 2, 255, 255, 1, 1, 0, 255, 0, 0, 1, 0, 0, 255
	byte 2, 0, 255, 254, 3, 1, 255, 253, 253, 254, 1, 3, 254, 255, 1, 2
	byte 255, 255, 0, 1, 0, 0, 0, 0, 1, 0, 255, 255, 2, 1, 255, 254
	byte 3, 1, 254, 253, 253, 255, 1, 3, 254, 255, 0, 2, 255, 0, 0, 1
	byte 0, 0, 255, 0, 1, 1, 255, 255, 2, 1, 254, 254, 3, 2, 254, 253
	byte 253, 255, 0, 3, 254, 0, 0, 2, 255, 0, 255, 1, 0, 1, 255, 0
	byte 1, 1, 254, 255, 2, 2, 254, 254
_tbl_pitch_contour_wb10_off:
	byte 0, 0, 255, 0, 0, 255, 1, 0, 0, 1, 255, 1, 1, 255, 254, 1
	byte 2, 255, 254, 2, 2, 254, 253, 2
_tbl_ltp_per_icdf:
	byte 160, 100, 0
_tbl_ltp_gain0_icdf:
	byte 224, 192, 160, 128, 96, 64, 32, 0
_tbl_ltp_gain1_icdf:
	byte 240, 224, 208, 192, 176, 160, 144, 128, 112, 96, 80, 64, 48, 32, 16, 0
_tbl_ltp_gain2_icdf:
	byte 248, 240, 232, 224, 216, 208, 200, 192, 184, 176, 168, 160, 152, 144, 136, 128
	byte 120, 112, 104, 96, 88, 80, 72, 64, 56, 48, 40, 32, 24, 16, 8, 0
_tbl_ltp_vq0_q7:
	byte 253, 6, 23, 6, 253, 253, 8, 31, 8, 253, 252, 10, 39, 10, 252, 251
	byte 12, 47, 12, 251, 250, 14, 55, 14, 250, 249, 16, 63, 16, 249, 248, 18
	byte 70, 18, 248, 247, 20, 78, 20, 247
_tbl_ltp_vq1_q7:
	byte 253, 6, 23, 5, 254, 252, 9, 31, 7, 253, 251, 11, 39, 9, 252, 250
	byte 13, 47, 11, 251, 249, 15, 55, 12, 250, 249, 17, 63, 14, 250, 248, 19
	byte 70, 16, 249, 247, 22, 78, 18, 248, 253, 6, 23, 6, 253, 253, 8, 31
	byte 8, 253, 252, 10, 39, 10, 252, 251, 12, 47, 12, 251, 250, 14, 55, 14
	byte 250, 249, 16, 63, 16, 249, 248, 18, 70, 18, 248, 247, 20, 78, 20, 247
_tbl_ltp_vq2_q7:
	byte 253, 7, 23, 5, 254, 252, 9, 31, 6, 253, 251, 12, 39, 8, 252, 250
	byte 14, 47, 9, 252, 249, 16, 55, 11, 251, 248, 19, 63, 13, 250, 247, 21
	byte 70, 14, 249, 246, 24, 78, 16, 249, 253, 6, 23, 5, 254, 252, 9, 31
	byte 7, 253, 251, 11, 39, 9, 252, 250, 13, 47, 11, 251, 249, 15, 55, 12
	byte 250, 249, 17, 63, 14, 250, 248, 19, 70, 16, 249, 247, 22, 78, 18, 248
	byte 253, 6, 23, 6, 253, 253, 8, 31, 8, 253, 252, 10, 39, 10, 252, 251
	byte 12, 47, 12, 251, 250, 14, 55, 14, 250, 249, 16, 63, 16, 249, 248, 18
	byte 70, 18, 248, 247, 20, 78, 20, 247, 254, 5, 23, 6, 253, 253, 7, 31
	byte 9, 252, 252, 9, 39, 11, 251, 251, 11, 47, 13, 250, 250, 12, 55, 15
	byte 249, 250, 14, 63, 17, 249, 249, 16, 70, 19, 248, 248, 18, 78, 22, 247
_tbl_ltp_scale_icdf:
	byte 128, 64, 0
_tbl_rate_levels_icdf:
	byte 253, 250, 240, 210, 160, 100, 50, 16, 0, 254, 251, 244, 224, 184, 128, 68
	byte 22, 0
_tbl_pulses_icdf:
	byte 61, 12, 6, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5
	byte 5, 0, 104, 28, 9, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5
	byte 5, 5, 5, 0, 154, 62, 21, 8, 6, 5, 5, 5, 5, 5, 5, 5
	byte 5, 5, 5, 5, 5, 0, 200, 116, 53, 21, 10, 6, 5, 5, 5, 5
	byte 5, 5, 5, 5, 5, 5, 5, 0, 233, 179, 113, 61, 29, 14, 8, 6
	byte 5, 5, 5, 5, 5, 5, 5, 5, 5, 0, 249, 224, 180, 127, 79, 44
	byte 23, 13, 8, 6, 5, 5, 5, 5, 5, 5, 5, 0, 255, 247, 229, 196
	byte 154, 110, 72, 44, 26, 15, 9, 7, 6, 5, 5, 5, 5, 0, 255, 255
	byte 251, 241, 223, 195, 161, 124, 90, 61, 39, 24, 15, 10, 7, 6, 5, 0
	byte 255, 255, 255, 255, 252, 246, 235, 218, 194, 166, 134, 102, 73, 49, 29, 15
	byte 5, 0, 222, 154, 86, 41, 18, 9, 6, 5, 5, 5, 5, 5, 5, 5
	byte 5, 5, 5, 0
_tbl_shell_offsets:
	byte 0, 0, 2, 5, 9, 14, 20, 27, 35, 44, 54, 65, 77, 90, 104, 119
	byte 135
_tbl_shell_tab0:
	byte 128, 0, 191, 65, 0, 223, 128, 33, 0, 239, 175, 81, 17, 0, 247, 207
	byte 128, 49, 9, 0, 251, 227, 167, 89, 29, 5, 0, 254, 239, 197, 128, 59
	byte 17, 2, 0, 255, 246, 217, 162, 94, 39, 10, 1, 0, 255, 250, 232, 190
	byte 128, 66, 24, 6, 1, 0, 255, 253, 241, 210, 159, 97, 46, 15, 3, 1
	byte 0, 255, 254, 247, 225, 184, 128, 72, 31, 9, 2, 1, 0, 255, 255, 250
	byte 236, 205, 156, 100, 51, 20, 6, 1, 1, 0, 255, 255, 253, 243, 220, 180
	byte 128, 76, 36, 13, 3, 1, 1, 0, 255, 255, 254, 248, 232, 200, 154, 102
	byte 56, 24, 8, 2, 1, 1, 0, 255, 255, 255, 251, 240, 216, 177, 128, 79
	byte 40, 16, 5, 1, 1, 1, 0, 255, 255, 255, 253, 245, 228, 196, 153, 103
	byte 60, 28, 11, 3, 1, 1, 1, 0
_tbl_shell_tab1:
	byte 128, 0, 189, 67, 0, 220, 128, 36, 0, 236, 173, 83, 20, 0, 245, 203
	byte 128, 53, 11, 0, 250, 223, 165, 91, 33, 6, 0, 253, 236, 194, 128, 62
	byte 20, 3, 0, 254, 244, 214, 160, 96, 42, 12, 2, 0, 255, 249, 229, 187
	byte 128, 69, 27, 7, 1, 0, 255, 252, 238, 207, 157, 99, 49, 18, 4, 1
	byte 0, 255, 253, 245, 222, 182, 128, 74, 34, 11, 3, 1, 0, 255, 255, 249
	byte 233, 202, 155, 101, 54, 23, 7, 1, 1, 0, 255, 255, 252, 241, 217, 178
	byte 128, 78, 39, 15, 4, 1, 1, 0, 255, 255, 253, 246, 228, 197, 153, 103
	byte 59, 28, 10, 3, 1, 1, 0, 255, 255, 254, 249, 237, 212, 175, 128, 81
	byte 44, 19, 7, 2, 1, 1, 0, 255, 255, 255, 252, 243, 224, 193, 151, 105
	byte 63, 32, 13, 4, 1, 1, 1, 0
_tbl_shell_tab2:
	byte 128, 0, 186, 70, 0, 217, 128, 39, 0, 234, 171, 85, 22, 0, 243, 200
	byte 128, 56, 13, 0, 249, 220, 163, 93, 36, 7, 0, 252, 233, 190, 128, 66
	byte 23, 4, 0, 253, 241, 211, 159, 97, 45, 15, 3, 0, 255, 247, 225, 184
	byte 128, 72, 31, 9, 1, 0, 255, 250, 235, 204, 156, 100, 52, 21, 6, 1
	byte 0, 255, 252, 242, 219, 179, 128, 77, 37, 14, 4, 1, 0, 255, 254, 247
	byte 230, 198, 153, 103, 58, 26, 9, 2, 1, 0, 255, 255, 250, 238, 213, 175
	byte 128, 81, 43, 18, 6, 1, 1, 0, 255, 255, 252, 243, 225, 194, 151, 105
	byte 62, 31, 13, 4, 1, 1, 0, 255, 255, 253, 247, 234, 209, 172, 128, 84
	byte 47, 22, 9, 3, 1, 1, 0, 255, 255, 254, 250, 240, 221, 190, 150, 106
	byte 66, 35, 16, 6, 2, 1, 1, 0
_tbl_shell_tab3:
	byte 128, 0, 184, 72, 0, 214, 128, 42, 0, 231, 168, 88, 25, 0, 241, 197
	byte 128, 59, 15, 0, 247, 216, 161, 95, 40, 9, 0, 250, 229, 187, 128, 69
	byte 27, 6, 0, 252, 238, 207, 157, 99, 49, 18, 4, 0, 254, 244, 221, 181
	byte 128, 75, 35, 12, 2, 0, 255, 248, 231, 200, 154, 102, 56, 25, 8, 1
	byte 0, 255, 251, 239, 214, 176, 128, 80, 42, 17, 5, 1, 0, 255, 253, 244
	byte 226, 194, 152, 104, 62, 30, 12, 3, 1, 0, 255, 254, 248, 234, 209, 172
	byte 128, 84, 47, 22, 8, 2, 1, 0, 255, 255, 250, 240, 221, 190, 150, 106
	byte 66, 35, 16, 6, 1, 1, 0, 255, 255, 252, 245, 230, 205, 169, 128, 87
	byte 51, 26, 11, 4, 1, 1, 0, 255, 255, 253, 248, 237, 216, 186, 148, 108
	byte 70, 40, 19, 8, 3, 1, 1, 0
_tbl_lsb_icdf:
	byte 128, 0
_tbl_sign_icdf:
	byte 128, 0
	align 2
_tbl_stereo_pred_quant_q13:
	word 51804, 55486, 57270, 58010, 59036, 60536, 62586, 64716, 820, 2950, 5000, 6500
	word 7526, 8266, 10050, 13732
_tbl_cos_tab_q12:
	word 4096, 4095, 4091, 4085, 4076, 4065, 4052, 4036, 4017, 3996, 3973, 3948
	word 3920, 3889, 3857, 3822, 3784, 3745, 3703, 3659, 3612, 3564, 3513, 3461
	word 3406, 3349, 3290, 3229, 3166, 3102, 3035, 2967, 2896, 2824, 2751, 2675
	word 2598, 2520, 2440, 2359, 2276, 2191, 2106, 2019, 1931, 1842, 1751, 1660
	word 1567, 1474, 1380, 1285, 1189, 1092, 995, 897, 799, 700, 601, 501
	word 401, 301, 201, 101, 0, 65435, 65335, 65235, 65135, 65035, 64935, 64836
	word 64737, 64639, 64541, 64444, 64347, 64251, 64156, 64062, 63969, 63876, 63785, 63694
	word 63605, 63517, 63430, 63345, 63260, 63177, 63096, 63016, 62938, 62861, 62785, 62712
	word 62640, 62569, 62501, 62434, 62370, 62307, 62246, 62187, 62130, 62075, 62023, 61972
	word 61924, 61877, 61833, 61791, 61752, 61714, 61679, 61647, 61616, 61588, 61563, 61540
	word 61519, 61500, 61484, 61471, 61460, 61451, 61445, 61441, 61440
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

			// out = 1 << (in_log_q7 >> 7)
			a1 = p_in
			a1 >>= 7
			a0 = 1
			invoke _shl64
			p_out = res

			// frac = in_log_q7 & 127
			p_frac = p_in
			p_frac &= 127

			// poly = frac + ((frac * (128 - frac) * (-174)) >> 16)
			t0 = 128
			t0 -= p_frac
			t0 *= p_frac
			movi @t1, -174
			t0 *= t1
			a0 = t0
			a1 = 16
			invoke _sar64
			res += p_frac

			// out += (out * poly) >> 7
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

// _cos_q12(nlsf_q15: i32) -> i32 (RFC 6716 silk_LSFCosTab_FIX_Q12 linear interpolation)
_cos_q12:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let tbl @ abi.arg1, idx @ abi.arg2, frac @ abi.arg3

		t0 = sext32(a0)
		if t0 <s 0 then
			t0 = 0
		end
		movi @t1, 32768
		if t0 >=s t1 then
			movi @res, -4096
			ret
		end
		idx = t0
		idx >>= 8
		frac = t0
		frac &= 255
		addr.near @tbl, _tbl_cos_tab_q12
		t0 = mem16[tbl + idx * 2]
		t0 = sext16(t0)
		idx += 1
		t1 = mem16[tbl + idx * 2]
		t1 = sext16(t1)
		t1 -= t0
		t1 *= frac
		if t1 <s 0 then
			t1 = -t1
			t1 >>= 8
			t1 = -t1
		else
			t1 >>= 8
		end
		res = t0
		res += t1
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
			mem32[p_dec + SilkDecoder.lag_prev] = t0:32
			mem32[p_dec + SilkDecoder.lag_prev + 4] = t0:32
			mem32[p_dec + SilkDecoder.last_gain_idx] = t0:32
			mem32[p_dec + SilkDecoder.last_gain_idx + 4] = t0:32
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13] = t0:32
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13 + 4] = t0:32

			movi @t0, 65536
			mem32[p_dec + SilkDecoder.prev_gain_q16] = t0:32
			mem32[p_dec + SilkDecoder.prev_gain_q16 + 4] = t0:32

			movi @t0, 0x12345678
			mem32[p_dec + SilkDecoder.rng_state] = t0:32

			if p_scr ~= 0 then
				a0 = p_scr
				movi @a1, _SCRATCH_SIZE
				invoke _zero_mem

				// Initialize prev_nlsf_q15[0..1][0..15] to uniform spacing (k+1)*1928
				k_idx = 0
				while k_idx <u 16 do
					t0 = k_idx
					t0 += 1
					movi @t1, 1928
					t0 *= t1
					mem32[p_scr + k_idx * 4] = t0:32
					t1 = p_scr
					t1 += 64
					mem32[t1 + k_idx * 4] = t0:32
					k_idx += 1
				end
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
			t0 = 16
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
// NLSF Stabilization & Exact Cosine Polynomial NLSF-to-LPC (RFC 6716 §4.2.7.5)
// ============================================================================

// _nlsf_stabilize(nlsf_ptr: *i32, order: u32)
_nlsf_stabilize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_nlsf @ abi.s0, p_ord @ abi.s1, p_md @ abi.s2, p_pass @ abi.s3, p_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p_nlsf = a0
			p_ord = a1

			// min_delta = 3277 / order
			movi @a0, 3277
			a1 = p_ord
			invoke _sdiv64
			p_md = res

			p_pass = 0
			while p_pass <u 16 do
				t0 = mem32[p_nlsf]
				t0 = sext32(t0)
				if t0 <s p_md then
					mem32[p_nlsf] = p_md:32
				end

				p_i = 1
				while p_i <u p_ord do
					a2 = p_i
					a2 -= 1
					t0 = mem32[p_nlsf + a2 * 4]
					t0 = sext32(t0)
					t1 = mem32[p_nlsf + p_i * 4]
					t1 = sext32(t1)
					a0 = t1
					a0 -= t0
					if a0 <s p_md then
						a1 = t0
						a1 += t1
						a1 >>= 1
						t0 = p_md
						t0 >>= 1
						t1 = a1
						t1 -= t0
						a1 += t0
						if t1 <s p_md then
							t1 = p_md
							a1 = t1
							a1 += p_md
						end
						mem32[p_nlsf + a2 * 4] = t1:32
						mem32[p_nlsf + p_i * 4] = a1:32
					end
					p_i += 1
				end

				movi @t1, 32768
				t1 -= p_md
				a2 = p_ord
				a2 -= 1
				t0 = mem32[p_nlsf + a2 * 4]
				t0 = sext32(t0)
				if t0 >s t1 then
					mem32[p_nlsf + a2 * 4] = t1:32
				end
				p_pass += 1
			end

			t0 = mem32[p_nlsf]
			t0 = sext32(t0)
			if t0 <s 1 then
				t0 = 1
				mem32[p_nlsf] = t0:32
			end
			p_i = 1
			while p_i <u p_ord do
				a2 = p_i
				a2 -= 1
				t0 = mem32[p_nlsf + a2 * 4]
				t0 = sext32(t0)
				t0 += 1
				t1 = mem32[p_nlsf + p_i * 4]
				t1 = sext32(t1)
				if t1 <s t0 then
					t1 = t0
				end
				movi @a0, 32766
				if t1 >s a0 then
					t1 = a0
				end
				mem32[p_nlsf + p_i * 4] = t1:32
				p_i += 1
			end
		end
		ret
	end

// _nlsf2a(nlsf_ptr: *i32, a_q12_ptr: *i32, order: u32, poly_ptr: *i64)
_nlsf2a:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_nlsf @ abi.s0, p_a @ abi.s1, p_poly @ abi.s2, p_k @ abi.s3, p_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ord: u64, dd: u64, p_base: u64, q_base: u64, pass: u64, ck: u64), align 16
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

			// 1. Compute c[k] = cos_q12(nlsf[k]) into poly[0..order-1]
			p_k = 0
			.n2a_cos_loop:
			t0 = mem64[stack + frame.ord]
			if p_k >=u t0 then
				goto .n2a_cos_done
			end
			a0 = mem32[p_nlsf + p_k * 4]
			invoke _cos_q12
			mem64[p_poly + p_k * 8] = res
			p_k += 1
			goto .n2a_cos_loop
			.n2a_cos_done:

			// 2. Build even polynomial P(z) (pass=0) and odd polynomial Q(z) (pass=1)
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

			// P[0] = 1 << 20
			movi @t0, 1048576
			mem64[p_nlsf] = t0

			// P[1] = -(c[pass] << 9)
			t0 = mem64[p_poly + t1 * 8]
			t0 <<= 9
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

			// P[k+1] = (P[k-1] << 1) - ((ck * P[k]) >> 11)
			a0 = mem64[p_nlsf + p_k * 8]
			a0 *= t0
			a1 = 11
			invoke _sar64
			a2 = p_k
			a2 -= 1
			t0 = mem64[p_nlsf + a2 * 8]
			t0 <<= 1
			t0 -= res
			a2 = p_k
			a2 += 1
			mem64[p_nlsf + a2 * 8] = t0

			// for j = k down to 2: P[j] = P[j] + P[j-2] - ((ck * P[j-1]) >> 11)
			p_j = p_k
			while p_j >=u 2 do
				a2 = p_j
				a2 -= 1
				a0 = mem64[p_nlsf + a2 * 8]
				t0 = mem64[stack + frame.ck]
				a0 *= t0
				a1 = 11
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

			// P[1] = P[1] - ((ck * P[0]) >> 11)
			a0 = mem64[p_nlsf]
			t0 = mem64[stack + frame.ck]
			a0 *= t0
			a1 = 11
			invoke _sar64
			t0 = mem64[p_nlsf + 8]
			t0 -= res
			mem64[p_nlsf + 8] = t0

			p_k += 1
			goto .n2a_k_loop
			.n2a_k_done:

			t0 = mem64[stack + frame.pass]
			t0 += 1
			mem64[stack + frame.pass] = t0
			goto .n2a_pass_loop
			.n2a_pass_done:

			// 3. Combine P and Q into a_q12[0..order-1]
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

			// a_q12[k] = -((p_tmp + q_tmp) >> 9)
			a0 = p_nlsf
			a0 += p_j
			a1 = 9
			invoke _sar64
			res = -res
			mem32[p_a + p_k * 4] = res:32

			// a_q12[order - 1 - k] = -((p_tmp - q_tmp) >> 9)
			a0 = p_nlsf
			a0 -= p_j
			a1 = 9
			invoke _sar64
			res = -res
			t0 = mem64[stack + frame.ord]
			t0 -= 1
			t0 -= p_k
			mem32[p_a + t0 * 4] = res:32

			p_k += 1
			goto .n2a_comb_loop
			.n2a_comb_done:

			// 4. Bandwidth expansion / stability guard (chirp if max |a_q12| > 16384)
			p_j = 0
			while p_j <u 16 do
				p_nlsf = 0
				p_k = 0
				.n2a_max_loop:
				t1 = mem64[stack + frame.ord]
				if p_k >=u t1 then
					goto .n2a_max_done
				end
				t0 = mem32[p_a + p_k * 4]
				t0 = sext32(t0)
				if t0 <s 0 then
					t0 = -t0
				end
				if t0 >s p_nlsf then
					p_nlsf = t0
				end
				p_k += 1
				goto .n2a_max_loop
				.n2a_max_done:

				movi @t0, 16384
				if p_nlsf <=s t0 then
					goto .n2a_done
				end

				movi @p_nlsf, 65012
				p_k = 0
				.n2a_chirp_loop:
				t1 = mem64[stack + frame.ord]
				if p_k >=u t1 then
					goto .n2a_chirp_done
				end
				a0 = mem32[p_a + p_k * 4]
				a0 = sext32(a0)
				a0 *= p_nlsf
				a1 = 16
				invoke _sar64
				mem32[p_a + p_k * 4] = res:32

				movi @t0, 65012
				p_nlsf *= t0
				p_nlsf >>= 16
				p_k += 1
				goto .n2a_chirp_loop
				.n2a_chirp_done:

				p_j += 1
			end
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

			t1 = res
			t1 <<= 1
			t1 += 1
			addr.near @t0, _tbl_stereo_pred_quant_q13
			a0 = mem64[stack + frame.idx]
			a1 = mem16[t0 + a0 * 2]
			a1 = sext16(a1)
			a0 += 1
			a2 = mem16[t0 + a0 * 2]
			a2 = sext16(a2)
			a2 -= a1
			a2 *= t1
			mem64[stack + frame.coarse] = a1
			a0 = a2
			a1 = 10
			invoke _sdiv64
			t0 = mem64[stack + frame.coarse]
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

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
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
					if p_cond == 0 then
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

				movi @t0, 1860
				res *= t0
				res >>= 6
				movi @t0, 2090
				res += t0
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fs: u64, ch_i: u64, stage1: u64, res_q: i32[16], pred_q10: u64, qstep: u64, cur_q10: u64), align 16
			p_ec = a0
			p_scr = a1
			mem64[stack + frame.fs] = a2
			mem64[stack + frame.ch_i] = a3

			if a2 == 16 then
				p_ord = 16
				movi @t0, 9830
				mem64[stack + frame.qstep] = t0
			else
				p_ord = 10
				movi @t0, 11796
				mem64[stack + frame.qstep] = t0
			end

			a0 = p_ec
			addr.near @a1, _tbl_nlsf_cb1_icdf
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.stage1] = res

			p_i = 0
			while p_i <u p_ord do
				a0 = p_ec
				addr.near @a1, _tbl_nlsf_cb2_icdf
				a2 = 8
				invoke ec.dec_icdf
				p_cb1 = res
				p_cb1 -= 4

				movi @t0, -4
				if p_cb1 == t0 then
					t0 = 0
					mem64[stack + frame.pred_q10] = t0
					.dn_neg_ext:
					t0 = mem64[stack + frame.pred_q10]
					if t0 >=u 6 then
						goto .dn_ext_done
					end
					a0 = p_ec
					addr.near @a1, _tbl_nlsf_ext_icdf
					a2 = 8
					invoke ec.dec_icdf
					if res == 0 then
						goto .dn_ext_done
					end
					p_cb1 -= 1
					t0 = mem64[stack + frame.pred_q10]
					t0 += 1
					mem64[stack + frame.pred_q10] = t0
					goto .dn_neg_ext
				elseif p_cb1 == 4 then
					t0 = 0
					mem64[stack + frame.pred_q10] = t0
					.dn_pos_ext:
					t0 = mem64[stack + frame.pred_q10]
					if t0 >=u 6 then
						goto .dn_ext_done
					end
					a0 = p_ec
					addr.near @a1, _tbl_nlsf_ext_icdf
					a2 = 8
					invoke ec.dec_icdf
					if res == 0 then
						goto .dn_ext_done
					end
					p_cb1 += 1
					t0 = mem64[stack + frame.pred_q10]
					t0 += 1
					mem64[stack + frame.pred_q10] = t0
					goto .dn_pos_ext
				end
				.dn_ext_done:
				addr_stack @t0, frame.res_q
				mem32[t0 + p_i * 4] = p_cb1:32
				p_i += 1
			end

			t0 = mem64[stack + frame.fs]
			if t0 == 16 then
				addr.near @p_cb1, _tbl_nlsf_cb1_wb
			else
				addr.near @p_cb1, _tbl_nlsf_cb1_nb
			end
			t0 = mem64[stack + frame.stage1]
			t0 *= p_ord
			p_cb1 += t0

			t0 = 0
			mem64[stack + frame.pred_q10] = t0
			p_i = p_ord
			while p_i >u 0 do
				p_i -= 1
				addr_stack @t0, frame.res_q
				a0 = mem32[t0 + p_i * 4]
				a0 = sext32(a0)
				t1 = a0
				t1 <<= 10
				if a0 >s 0 then
					t1 -= 102
				elseif a0 <s 0 then
					t1 += 102
				end
				t0 = mem64[stack + frame.pred_q10]
				t1 += t0
				mem64[stack + frame.cur_q10] = t1

				if p_i >u 0 then
					addr.near @t0, _tbl_nlsf_pred_q8
					a2 = p_i
					a2 -= 1
					a0 = mem8[t0 + a2]
					a0 *= t1
					a1 = 8
					invoke _sar64
					mem64[stack + frame.pred_q10] = res
				end

				a0 = mem64[stack + frame.cur_q10]
				t0 = mem64[stack + frame.qstep]
				a0 *= t0
				a1 = 11
				invoke _sar64
				t0 = mem8[p_cb1 + p_i]
				t0 <<= 7
				res += t0
				if res <s 1 then
					res = 1
				end
				movi @t0, 32766
				if res >s t0 then
					res = t0
				end
				movi @t0, _SCR_NLSF_Q15
				t0 += p_scr
				mem32[t0 + p_i * 4] = res:32
			end

			movi @a0, _SCR_NLSF_Q15
			a0 += p_scr
			a1 = p_ord
			invoke _nlsf_stabilize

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

			movi @a0, _SCR_NLSF_Q15
			a0 += p_scr
			movi @a1, _SCR_LPC_A_Q12
			a1 += p_scr
			a1 += 64
			a2 = p_ord
			movi @a3, _SCR_WORK_POLY
			a3 += p_scr
			invoke _nlsf2a

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			p_cb1 = mem32[t0 + _CTX_NLSF_INTERP]
			if p_cb1 <u 4 then
				t0 = mem64[stack + frame.ch_i]
				t0 <<= 6
				t0 += p_scr
				p_i = 0
				while p_i <u p_ord do
					a0 = mem32[t0 + p_i * 4]
					a0 = sext32(a0)
					movi @t1, _SCR_NLSF_Q15
					t1 += p_scr
					a1 = mem32[t1 + p_i * 4]
					a1 = sext32(a1)
					a1 -= a0
					a1 *= p_cb1
					if a1 <s 0 then
						a1 = -a1
						a1 >>= 2
						a1 = -a1
					else
						a1 >>= 2
					end
					a0 += a1
					movi @t1, _SCR_NLSF_INTERP_Q15
					t1 += p_scr
					mem32[t1 + p_i * 4] = a0:32
					p_i += 1
				end

				movi @a0, _SCR_NLSF_INTERP_Q15
				a0 += p_scr
				a1 = p_ord
				invoke _nlsf_stabilize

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
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.7.6 Pitch Lag & 5-Tap LTP Filter
// ============================================================================

// _decode_pitch_ltp(p_ec: *EcDec, p_scr: *u8, fs_khz: u32, cond: u32)
_decode_pitch_ltp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_scr @ abi.s1, p_lag @ abi.s2, p_k @ abi.s3, p_per @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fs: u64, cond: u64, min_lag: u64, max_lag: u64, nb_subfr: u64, high_idx: u64), align 16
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

			p_lag = 0
			if a3 ~= 0 then
				t1 = mem32[t0 + _CTX_PREV_SIG_TMP]
				if t1 == _SIG_VOICED then
					a0 = p_ec
					addr.near @a1, _tbl_pitch_delta_icdf
					a2 = 8
					invoke ec.dec_icdf
					if res >u 0 then
						movi @t0, _SCR_FRAME_CTX
						t0 += p_scr
						p_lag = mem32[t0 + _CTX_LAG_PREV_TMP]
						p_lag = sext32(p_lag)
						p_lag += res
						p_lag -= 9
						goto .dpl_clamp_lag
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
			p_lag = mem64[stack + frame.high_idx]
			p_lag *= t0
			p_lag += res
			t0 = mem64[stack + frame.min_lag]
			p_lag += t0

			.dpl_clamp_lag:
			t0 = mem64[stack + frame.min_lag]
			if p_lag <s t0 then
				p_lag = t0
			end
			t0 = mem64[stack + frame.max_lag]
			if p_lag >s t0 then
				p_lag = t0
			end
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			mem32[t0 + _CTX_LAG_PREV_TMP] = p_lag:32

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

			t0 = mem64[stack + frame.fs]
			t1 = mem64[stack + frame.nb_subfr]
			if t0 == 8 then
				if t1 == 4 then
					addr.near @p_per, _tbl_pitch_contour_nb20_off
				else
					addr.near @p_per, _tbl_pitch_contour_nb10_off
				end
			else
				if t1 == 4 then
					addr.near @p_per, _tbl_pitch_contour_wb20_off
				else
					addr.near @p_per, _tbl_pitch_contour_wb10_off
				end
			end
			res *= t1
			p_per += res

			p_k = 0
			.dpl_cnt_loop:
			t1 = mem64[stack + frame.nb_subfr]
			if p_k >=u t1 then
				goto .dpl_cnt_done
			end
			t0 = mem8[p_per + p_k]
			t0 = sext8(t0)
			t0 += p_lag
			t1 = mem64[stack + frame.min_lag]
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

			movi @t1, _SCR_LTP_COEF_Q7
			t1 += p_scr
			a0 = p_k
			a1 = 20
			a0 *= a1
			t1 += a0

			a1 = 0
			while a1 <u 5 do
				a2 = mem8[t0 + a1]
				a2 = sext8(a2)
				mem32[t1 + a1 * 4] = a2:32
				a1 += 1
			end
			p_k += 1
			goto .dpl_ltp_loop
			.dpl_ltp_done:

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_PREV_SIG_TMP]
			a0 = mem64[stack + frame.cond]
			if a0 == 0 then
				a0 = p_ec
				addr.near @a1, _tbl_ltp_scale_icdf
				a2 = 8
				invoke ec.dec_icdf
				addr.near @t1, _tbl_ltp_scale_q14
				res = mem16[t1 + res * 2]
			elseif t1 ~= _SIG_VOICED then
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
// RFC 6716 §4.2.7.8 Excitation Shell Decoder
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

// _decode_pulses(p_ec: *EcDec, p_scr: *u8, frame_len: u32, signal_type: u32)
_decode_pulses:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_ec @ abi.s0, p_scr @ abi.s1, p_b @ abi.s2, p_nblk @ abi.s3, p_j @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flen: u64, sig: u64, seed: u64, rlvl: u64, p8: u32[2], p4: u32[4], p2: u32[8], lsb: u64, off_q10: u64), align 16
			p_ec = a0
			p_scr = a1
			mem64[stack + frame.flen] = a2
			mem64[stack + frame.sig] = a3

			p_nblk = a2
			p_nblk += 15
			p_nblk >>= 4

			a0 = p_ec
			addr.near @a1, _tbl_uniform4_icdf
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.seed] = res

			a0 = p_ec
			addr.near @a1, _tbl_rate_levels_icdf
			t0 = mem64[stack + frame.sig]
			if t0 == _SIG_VOICED then
				a1 += 9
			end
			a2 = 8
			invoke ec.dec_icdf
			mem64[stack + frame.rlvl] = res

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
					if p_j >=u 10 then
						res = 16
						goto .dp_blk_done
					end
					a0 = p_ec
					addr.near @a1, _tbl_pulses_icdf
					a1 += 162
					a2 = 8
					invoke ec.dec_icdf
				end
				.dp_blk_done:
				movi @t0, _SCR_BLOCK_NPULSES
				t0 += p_scr
				mem32[t0 + p_b * 4] = res:32
				movi @t0, _SCR_BLOCK_LSB
				t0 += p_scr
				mem32[t0 + p_b * 4] = p_j:32
				p_b += 1
			end

			p_b = 0
			while p_b <u p_nblk do
				movi @t0, _SCR_BLOCK_NPULSES
				t0 += p_scr
				a1 = mem32[t0 + p_b * 4]
				movi @t0, _SCR_BLOCK_LSB
				t0 += p_scr
				t1 = mem32[t0 + p_b * 4]
				mem64[stack + frame.lsb] = t1

				if a1 == 0 then
					p_j = 0
					t0 = p_b
					t0 <<= 6
					t0 += p_scr
					movi @t1, _SCR_PULSES
					t0 += t1
					t1 = 0
					while p_j <u 16 do
						mem32[t0 + p_j * 4] = t1:32
						p_j += 1
					end
					goto .dp_do_lsbs
				end

				p_j = a1
				a0 = p_ec
				addr.near @a2, _tbl_shell_tab3
				invoke _decode_split
				addr_stack @t0, frame.p8
				mem32[t0] = res:32
				t1 = p_j
				t1 -= res
				mem32[t0 + 4] = t1:32

				p_j = 0
				while p_j <u 2 do
					addr_stack @t0, frame.p8
					a1 = mem32[t0 + p_j * 4]
					a0 = p_ec
					addr.near @a2, _tbl_shell_tab2
					invoke _decode_split
					addr_stack @t0, frame.p8
					t1 = mem32[t0 + p_j * 4]
					t1 -= res
					addr_stack @t0, frame.p4
					a1 = p_j
					a1 <<= 3
					t0 += a1
					mem32[t0] = res:32
					mem32[t0 + 4] = t1:32
					p_j += 1
				end

				p_j = 0
				while p_j <u 4 do
					addr_stack @t0, frame.p4
					a1 = mem32[t0 + p_j * 4]
					a0 = p_ec
					addr.near @a2, _tbl_shell_tab1
					invoke _decode_split
					addr_stack @t0, frame.p4
					t1 = mem32[t0 + p_j * 4]
					t1 -= res
					addr_stack @t0, frame.p2
					a1 = p_j
					a1 <<= 3
					t0 += a1
					mem32[t0] = res:32
					mem32[t0 + 4] = t1:32
					p_j += 1
				end

				p_j = 0
				while p_j <u 8 do
					addr_stack @t0, frame.p2
					a1 = mem32[t0 + p_j * 4]
					a0 = p_ec
					addr.near @a2, _tbl_shell_tab0
					invoke _decode_split
					addr_stack @t0, frame.p2
					t1 = mem32[t0 + p_j * 4]
					t1 -= res
					t0 = p_b
					t0 <<= 6
					t0 += p_scr
					movi @a1, _SCR_PULSES
					t0 += a1
					a1 = p_j
					a1 <<= 3
					t0 += a1
					mem32[t0] = res:32
					mem32[t0 + 4] = t1:32
					p_j += 1
				end

				.dp_do_lsbs:
				t0 = mem64[stack + frame.lsb]
				if t0 >u 0 then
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
						mem64[stack + frame.off_q10] = a3
						a0 = p_ec
						addr.near @a1, _tbl_lsb_icdf
						a2 = 8
						invoke ec.dec_icdf
						a3 = mem64[stack + frame.off_q10]
						a3 <<= 1
						a3 |= res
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
				end

				p_b += 1
			end

			// 4. Sign bits
			p_j = 0
			.dp_sign_loop:
			t0 = mem64[stack + frame.flen]
			if p_j >=u t0 then
				goto .dp_sign_done
			end
			movi @t0, _SCR_PULSES
			t0 += p_scr
			t1 = mem32[t0 + p_j * 4]
			if t1 >u 0 then
				a0 = p_ec
				addr.near @a1, _tbl_sign_icdf
				a2 = 8
				invoke ec.dec_icdf
				if res == 0 then
					movi @t0, _SCR_PULSES
					t0 += p_scr
					t1 = mem32[t0 + p_j * 4]
					t1 = -t1
					mem32[t0 + p_j * 4] = t1:32
				end
			end
			p_j += 1
			goto .dp_sign_loop
			.dp_sign_done:

			// 5. Quantization offset + PRNG dither -> exc_q14
			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_QUANT_OFF]
			a0 = mem64[stack + frame.sig]
			if a0 == _SIG_VOICED then
				if t1 == 0 then
					t0 = 100
				else
					t0 = 240
				end
			else
				if t1 == 0 then
					t0 = 25
				else
					t0 = 240
				end
			end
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
			a1 <<= 10
			if a0 >s 0 then
				a1 -= 80
			elseif a0 <s 0 then
				a1 += 80
			end
			t0 = mem64[stack + frame.off_q10]
			a1 += t0

			t1 = p_b
			t1 >>= 31
			if t1 ~= 0 then
				a1 = -a1
			end
			p_b:32 += a0:32

			a1 <<= 4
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
// RFC 6716 §4.2.7.9 LTP + All-Pole LPC Synthesis Filter
// ============================================================================

// _synth_frame(p_dec: *SilkDecoder, p_scr: *u8, ch_idx: u32, frame_off: u32)
_synth_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_dec @ abi.s0, p_scr @ abi.s1, sf_i @ abi.s2, n_i @ abi.s3, j_i @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ch_i: u64, f_off: u64, nb_subfr: u64, subfr_len: u64, lpc_ord: u64, sig: u64, out_base: u64, slpc_base: u64, pcm_base: u64, a_base: u64, gain_f64: u64, lag: u64, pres: u64), align 16
			p_dec = a0
			p_scr = a1
			mem64[stack + frame.ch_i] = a2
			mem64[stack + frame.f_off] = a3

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_NB_SUBFR]
			mem64[stack + frame.nb_subfr] = t1
			t1 = mem32[t0 + _CTX_SUBFR_LEN]
			mem64[stack + frame.subfr_len] = t1
			t1 = mem32[t0 + _CTX_LPC_ORDER]
			mem64[stack + frame.lpc_ord] = t1
			t1 = mem32[t0 + _CTX_SIGNAL_TYPE]
			mem64[stack + frame.sig] = t1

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
			movi @t1, _CH_PCM_STRIDE
			t0 *= t1
			t0 += p_scr
			movi @t1, _SCR_CH_PCM
			t0 += t1
			mem64[stack + frame.pcm_base] = t0

			sf_i = 0
			.sf_subfr_loop:
			t0 = mem64[stack + frame.nb_subfr]
			if sf_i >=u t0 then
				goto .sf_done
			end

			movi @t0, _SCR_LPC_A_Q12
			t0 += p_scr
			if sf_i >=u 2 then
				t0 += 64
			end
			mem64[stack + frame.a_base] = t0

			movi @t0, _SCR_GAINS_Q16
			t0 += p_scr
			a0 = mem32[t0 + sf_i * 4]
			a0 = sext32(a0)
			t1 = mem64[stack + frame.ch_i]
			a1 = p_dec
			a1 += SilkDecoder.prev_gain_q16
			mem32[a1 + t1 * 4] = a0:32
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_SCALE_Q30_PCM
			invoke fb.mul
			mem64[stack + frame.gain_f64] = res

			t0 = mem64[stack + frame.sig]
			if t0 == _SIG_VOICED then
				movi @t0, _SCR_PITCH_LAGS
				t0 += p_scr
				t1 = mem32[t0 + sf_i * 4]
				mem64[stack + frame.lag] = t1
			end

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

			t0 = mem64[stack + frame.sig]
			if t0 == _SIG_VOICED then
				movi @t0, _SCR_LTP_COEF_Q7
				t0 += p_scr
				t1 = sf_i
				a0 = 20
				t1 *= a0
				t0 += t1

				a3 = 0
				j_i = 0
				while j_i <u 5 do
					a0 = _OUT_BUF_HIST
					a0 += n_i
					t1 = mem64[stack + frame.lag]
					a0 -= t1
					a0 += 2
					a0 -= j_i
					t1 = mem64[stack + frame.out_base]
					a1 = mem32[t1 + a0 * 4]
					a1 = sext32(a1)
					a2 = mem32[t0 + j_i * 4]
					a2 = sext32(a2)
					a1 *= a2
					a3 += a1
					j_i += 1
				end
				a0 = a3
				a1 = 7
				invoke _sar64
				t0 = mem64[stack + frame.pres]
				t0 += res
				mem64[stack + frame.pres] = t0
			end

			// All-pole LPC synthesis
			a3 = 0
			j_i = 0
			t0 = mem64[stack + frame.slpc_base]
			t1 = mem64[stack + frame.a_base]
			.sf_lpc_loop:
			a2 = mem64[stack + frame.lpc_ord]
			if j_i >=u a2 then
				goto .sf_lpc_done
			end
			a0 = mem32[t0 + j_i * 4]
			a0 = sext32(a0)
			a1 = mem32[t1 + j_i * 4]
			a1 = sext32(a1)
			a0 *= a1
			a3 += a0
			j_i += 1
			goto .sf_lpc_loop
			.sf_lpc_done:

			a0 = a3
			a1 = 12
			invoke _sar64
			t0 = mem64[stack + frame.pres]
			res += t0

			movi @t0, 536870911
			if res >s t0 then
				res = t0
			end
			movi @t0, -536870912
			if res <s t0 then
				res = t0
			end

			// Shift s_lpc_q14
			t0 = mem64[stack + frame.slpc_base]
			j_i = mem64[stack + frame.lpc_ord]
			j_i -= 1
			while j_i >u 0 do
				a2 = j_i
				a2 -= 1
				t1 = mem32[t0 + a2 * 4]
				mem32[t0 + j_i * 4] = t1:32
				j_i -= 1
			end
			mem32[t0] = res:32

			t0 = mem64[stack + frame.out_base]
			t1 = _OUT_BUF_HIST
			t1 += n_i
			mem32[t0 + t1 * 4] = res:32

			a0 := res
			invoke fb.from_i64
			a0 := res
			a1 = mem64[stack + frame.gain_f64]
			invoke fb.mul
			a0 := res
			invoke _clamp_f64_to_f32

			t0 = sf_i
			t1 = mem64[stack + frame.subfr_len]
			t0 *= t1
			t0 += n_i
			t1 = mem64[stack + frame.f_off]
			t0 += t1
			t1 = mem64[stack + frame.pcm_base]
			mem32[t1 + t0 * 4] = res:32

			n_i += 1
			goto .sf_samp_loop
			.sf_samp_done:

			// Shift out_buf[0..319] left by subfr_len
			t0 = mem64[stack + frame.out_base]
			t1 = mem64[stack + frame.subfr_len]
			j_i = 0
			while j_i <u _OUT_BUF_HIST do
				a0 = j_i
				a0 += t1
				a1 = mem32[t0 + a0 * 4]
				mem32[t0 + j_i * 4] = a1:32
				j_i += 1
			end

			sf_i += 1
			goto .sf_subfr_loop
			.sf_done:
		end
		ret
	end

// ============================================================================
// Per-Channel SILK Frame Decoder
// ============================================================================

// _decode_channel_frame(p_dec: *SilkDecoder, p_desc: *const SilkFrameDesc, ch_idx: u32, fr_idx: u32)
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

			if t1 == 0 then
				if fr_i >u 0 then
					t1 = 1
				else
					t1 = 0
				end
			else
				t1 = 0
			end
			mem64[stack + frame.cond] = t1

			t1 = mem64[stack + frame.is_lbrr]
			if t1 == 0 then
				a0 = p_dec
				a0 += SilkDecoder.last_gain_idx
				t1 = mem32[a0 + ch_i * 4]
				mem32[t0 + _CTX_LAST_GAIN_TMP] = t1:32
				a0 = p_dec
				a0 += SilkDecoder.prev_signal_type
				t1 = mem32[a0 + ch_i * 4]
				mem32[t0 + _CTX_PREV_SIG_TMP] = t1:32
				a0 = p_dec
				a0 += SilkDecoder.lag_prev
				t1 = mem32[a0 + ch_i * 4]
				mem32[t0 + _CTX_LAG_PREV_TMP] = t1:32
			else
				t1 = 0
				mem32[t0 + _CTX_LAST_GAIN_TMP] = t1:32
				mem32[t0 + _CTX_PREV_SIG_TMP] = t1:32
				mem32[t0 + _CTX_LAG_PREV_TMP] = t1:32
			end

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

			a0 = p_ec
			a1 = p_scr
			a2 = mem64[stack + frame.nb_subfr]
			a3 = mem64[stack + frame.cond]
			invoke _decode_gains

			a0 = p_ec
			a1 = p_scr
			a2 = mem64[stack + frame.fs_khz]
			a3 = ch_i
			invoke _decode_nlsf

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
			t1 = mem32[t0 + _CTX_LAG_PREV_TMP]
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

			a0 = p_dec
			a1 = p_scr
			a2 = ch_i
			a3 = fr_i
			t0 = mem64[stack + frame.frame_len]
			a3 *= t0
			invoke _synth_frame
			.dcf_done:
		end
		ret
	end

// ============================================================================
// RFC 6716 §4.2.8 Stereo Unmixing (Mid/Side -> Left/Right)
// ============================================================================

// _stereo_unmix(p_dec: *SilkDecoder, p_scr: *u8, frame_off: u32, frame_len: u32)
_stereo_unmix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let p_dec @ abi.s0, p_scr @ abi.s1, n_i @ abi.s2, mid_p @ abi.s3, side_p @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flen: u64, sm_len: u64, p0_prev: u64, p1_prev: u64, p0_cur: u64, p1_cur: u64, m_prev: u64, m_cur: u64, m_next: u64, p0_f: u64, p1_f: u64, s_rec: u64), align 16
			p_dec = a0
			p_scr = a1
			mem64[stack + frame.flen] = a3

			movi @mid_p, _SCR_CH_PCM
			mid_p += p_scr
			t0 = a2
			t0 <<= 2
			mid_p += t0
			side_p = mid_p
			movi @t0, _CH_PCM_STRIDE
			side_p += t0

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_FS_KHZ]
			t1 <<= 3
			if t1 >u a3 then
				t1 = a3
			end
			mem64[stack + frame.sm_len] = t1

			t1 = mem32[p_dec + SilkDecoder.stereo_pred_prev_q13]
			t1 = sext32(t1)
			mem64[stack + frame.p0_prev] = t1
			t1 = mem32[p_dec + SilkDecoder.stereo_pred_prev_q13 + 4]
			t1 = sext32(t1)
			mem64[stack + frame.p1_prev] = t1

			t1 = mem32[t0 + _CTX_STEREO_P0]
			t1 = sext32(t1)
			mem64[stack + frame.p0_cur] = t1
			t1 = mem32[t0 + _CTX_STEREO_P1]
			t1 = sext32(t1)
			mem64[stack + frame.p1_cur] = t1

			movi @t0, _SCR_STEREO_PREV_MID
			t0 += p_scr
			t1 = mem32[t0 + 4]
			mem64[stack + frame.m_prev] = t1

			n_i = 0
			.su_loop:
			t0 = mem64[stack + frame.flen]
			if n_i >=u t0 then
				goto .su_done
			end

			t0 = mem64[stack + frame.sm_len]
			if n_i <u t0 then
				a0 = mem64[stack + frame.p0_cur]
				t1 = mem64[stack + frame.p0_prev]
				a0 -= t1
				a0 *= n_i
				a1 = t0
				invoke _sdiv64
				t1 = mem64[stack + frame.p0_prev]
				res += t1
				a0 := res
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_8192
				invoke fb.mul
				mem64[stack + frame.p0_f] = res

				a0 = mem64[stack + frame.p1_cur]
				t1 = mem64[stack + frame.p1_prev]
				a0 -= t1
				a0 *= n_i
				a1 = mem64[stack + frame.sm_len]
				invoke _sdiv64
				t1 = mem64[stack + frame.p1_prev]
				res += t1
				a0 := res
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_8192
				invoke fb.mul
				mem64[stack + frame.p1_f] = res
			else
				a0 = mem64[stack + frame.p0_cur]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_8192
				invoke fb.mul
				mem64[stack + frame.p0_f] = res

				a0 = mem64[stack + frame.p1_cur]
				invoke fb.from_i64
				a0 := res
				movi @a1, _F64_INV_8192
				invoke fb.mul
				mem64[stack + frame.p1_f] = res
			end

			a0 = mem32[mid_p + n_i * 4]
			invoke fb.from_f32
			mem64[stack + frame.m_cur] = res

			t0 = n_i
			t0 += 1
			t1 = mem64[stack + frame.flen]
			if t0 >=u t1 then
				t0 = n_i
			end
			a0 = mem32[mid_p + t0 * 4]
			invoke fb.from_f32
			mem64[stack + frame.m_next] = res

			a0 = mem64[stack + frame.m_prev]
			invoke fb.from_f32

			a0 := res
			a1 = mem64[stack + frame.m_next]
			invoke fb.add
			a0 := res
			a1 = mem64[stack + frame.p1_f]
			invoke fb.mul
			mem64[stack + frame.s_rec] = res

			a0 = mem64[stack + frame.m_cur]
			a1 = mem64[stack + frame.p0_f]
			invoke fb.mul
			a0 := res
			a1 = mem64[stack + frame.s_rec]
			invoke fb.add
			mem64[stack + frame.s_rec] = res

			a0 = mem32[side_p + n_i * 4]
			invoke fb.from_f32
			a0 := res
			a1 = mem64[stack + frame.s_rec]
			invoke fb.add
			mem64[stack + frame.s_rec] = res

			t0 = mem32[mid_p + n_i * 4]
			mem64[stack + frame.m_prev] = t0

			a0 = mem64[stack + frame.m_cur]
			a1 = mem64[stack + frame.s_rec]
			invoke fb.add
			a0 := res
			invoke _clamp_f64_to_f32
			mem32[mid_p + n_i * 4] = res:32

			a0 = mem64[stack + frame.m_cur]
			a1 = mem64[stack + frame.s_rec]
			invoke fb.sub
			a0 := res
			invoke _clamp_f64_to_f32
			mem32[side_p + n_i * 4] = res:32

			n_i += 1
			goto .su_loop
			.su_done:

			movi @t0, _SCR_STEREO_PREV_MID
			t0 += p_scr
			t1 = mem64[stack + frame.m_prev]
			mem32[t0 + 4] = t1:32

			t1 = mem64[stack + frame.p0_cur]
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13] = t1:32
			t1 = mem64[stack + frame.p1_cur]
			mem32[p_dec + SilkDecoder.stereo_pred_prev_q13 + 4] = t1:32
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ch_i: u64, nframes: u64, lpc_ord: u64, out_base: u64, slpc_base: u64, alpc_base: u64, pcm_base: u64, gain_f64: u64, lag: u64, voiced: u64, exc: u64), align 16
			p_dec = a0
			p_scr = a1
			mem64[stack + frame.ch_i] = a2
			mem64[stack + frame.nframes] = a3

			movi @t0, _SCR_FRAME_CTX
			t0 += p_scr
			t1 = mem32[t0 + _CTX_LPC_ORDER]
			mem64[stack + frame.lpc_ord] = t1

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

			a0 := res
			invoke fb.from_i64
			a0 := res
			movi @a1, _F64_SCALE_Q30_PCM
			invoke fb.mul
			mem64[stack + frame.gain_f64] = res

			a2 = mem64[stack + frame.ch_i]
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

			t0 = mem64[stack + frame.voiced]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.out_base]
				t1 = _OUT_BUF_HIST
				a0 = mem64[stack + frame.lag]
				t1 -= a0
				a0 = mem32[t0 + t1 * 4]
				a0 = sext32(a0)
				movi @t1, 55706
				a0 *= t1
				a1 = 16
				invoke _sar64
				t0 = mem64[stack + frame.exc]
				t0 += res
				mem64[stack + frame.exc] = t0
			end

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
			j_i = mem64[stack + frame.lpc_ord]
			j_i -= 1
			while j_i >u 0 do
				a2 = j_i
				a2 -= 1
				t1 = mem32[t0 + a2 * 4]
				mem32[t0 + j_i * 4] = t1:32
				j_i -= 1
			end
			mem32[t0] = res:32

			t0 = mem64[stack + frame.out_base]
			j_i = 0
			while j_i <u 319 do
				a2 = j_i
				a2 += 1
				t1 = mem32[t0 + a2 * 4]
				mem32[t0 + j_i * 4] = t1:32
				j_i += 1
			end
			mem32[t0 + 1276] = res:32

			a0 := res
			invoke fb.from_i64
			a0 := res
			a1 = mem64[stack + frame.gain_f64]
			invoke fb.mul
			a0 := res
			invoke _clamp_f64_to_f32

			t0 = mem64[stack + frame.pcm_base]
			mem32[t0 + n_i * 4] = res:32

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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_ch: u64, ch0_p: u64, ch1_p: u64, l_f64: u64), align 16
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
				a0 = mem32[t0 + n_i * 4]
				t1 = mem64[stack + frame.out_ch]
				if t1 == 1 then
					if coded_ch == 2 then
						invoke fb.from_f32
						mem64[stack + frame.l_f64] = res
						t0 = mem64[stack + frame.ch1_p]
						a0 = mem32[t0 + n_i * 4]
						invoke fb.from_f32
						a0 := res
						a1 = mem64[stack + frame.l_f64]
						invoke fb.add
						a0 := res
						movi @a1, fb.HALF
						invoke fb.mul
						a0 := res
						invoke fb.to_f32
						mem32[p_dst + n_i * 4] = res:32
					else
						mem32[p_dst + n_i * 4] = a0:32
					end
				else
					t1 = n_i
					t1 <<= 3
					t1 += p_dst
					mem32[t1] = a0:32
					if coded_ch == 2 then
						t0 = mem64[stack + frame.ch1_p]
						a0 = mem32[t0 + n_i * 4]
					end
					mem32[t1 + 4] = a0:32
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
					a0 = mem32[t0 + n_i * 4]
					invoke fb.from_f32
					mem64[stack + frame.tmp_f64] = res
					movi @t0, _SCR_CH_PCM
					t0 += p_scr
					movi @t1, _CH_PCM_STRIDE
					t0 += t1
					a0 = mem32[t0 + n_i * 4]
					invoke fb.from_f32
					a0 := res
					a1 = mem64[stack + frame.tmp_f64]
					invoke fb.add
					a0 := res
					movi @a1, fb.HALF
					invoke fb.mul
					a0 := res
					invoke fb.to_f32
					movi @t0, _SCR_CH_PCM
					t0 += p_scr
					mem32[t0 + n_i * 4] = res:32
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
			a0 = mem32[t1 + n_i * 4]
			mem32[t0 + 28] = a0:32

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

			// Skip any LBRR frames cleanly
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
				movi @t0, _SCR_FRAME_CTX
				t0 += p_scr
				t1 = 1
				mem32[t0 + _CTX_IS_LBRR] = t1:32
				mem32[t0 + _CTX_VAD_CUR] = t1:32
				a0 = p_dec
				a1 = p_desc
				a2 = ch_i
				a3 = fr_i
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
			end

			// Decode mid (ch 0)
			movi @t1, _SCR_VAD_FLAGS
			t1 += p_scr
			t0 = mem32[t1 + fr_i * 4]
			movi @t1, _SCR_FRAME_CTX
			t1 += p_scr
			mem32[t1 + _CTX_VAD_CUR] = t0:32
			a0 = p_dec
			a1 = p_desc
			a2 = 0
			a3 = fr_i
			invoke _decode_channel_frame

			// Decode side (ch 1) if stereo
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
					a0 = p_dec
					a1 = p_desc
					a2 = 1
					a3 = fr_i
					invoke _decode_channel_frame
				else
					movi @a0, _SCR_CH_PCM
					a0 += p_scr
					movi @t0, _CH_PCM_STRIDE
					a0 += t0
					t0 = fr_i
					t1 = mem64[stack + frame.frame_len]
					t0 *= t1
					t0 <<= 2
					a0 += t0
					a1 = t1
					a1 <<= 2
					invoke _zero_mem
				end

				a0 = p_dec
				a1 = p_scr
				a2 = fr_i
				t0 = mem64[stack + frame.frame_len]
				a2 *= t0
				a3 = t0
				invoke _stereo_unmix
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
