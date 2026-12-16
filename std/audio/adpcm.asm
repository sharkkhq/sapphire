// std/audio/adpcm.asm — Layer 1: Freestanding ITU-T G.711 (u-law/A-law), IMA/DVI ADPCM & MS-ADPCM
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (zero OS imports, zero syscalls, 0 bytes on import, --no-simd, pin-safe).
// Regions: rodata, text

module_version 1, 0, 0

import "types.asm" as at

// ============================================================================
// Constants
// ============================================================================

_PCM_MIN        = -32768
_PCM_MAX        = 32767
_ULAW_BIAS      = 0x84
_ULAW_CLIP      = 32635
_IMA_STEP_MAX   = 88
_MS_DELTA_MIN   = 16
_MS_DELTA_MAX   = 0x001FFFFF
_MS_COEFF_COUNT = 7

// ============================================================================
// Public Structs
// ============================================================================

struct ImaState, layout=c
	predictor:  i32
	step_index: i32
end

assert ImaState.SIZE == 8
assert ImaState.ALIGN == 4
assert ImaState.predictor == 0
assert ImaState.step_index == 4

struct ImaBlockDesc, layout=c
	src:         ptr
	src_len:     usize
	dst:         ptr
	dst_cap:     usize
	channels:    u32
	block_align: u32
	states:      ptr
end

assert ImaBlockDesc.SIZE == 48
assert ImaBlockDesc.ALIGN == 8
assert ImaBlockDesc.src == 0
assert ImaBlockDesc.src_len == 8
assert ImaBlockDesc.dst == 16
assert ImaBlockDesc.dst_cap == 24
assert ImaBlockDesc.channels == 32
assert ImaBlockDesc.block_align == 36
assert ImaBlockDesc.states == 40

struct MsBlockDesc, layout=c
	src:      ptr
	src_len:  usize
	dst:      ptr
	dst_cap:  usize
	channels: u32
	_pad:     u32
end

assert MsBlockDesc.SIZE == 40
assert MsBlockDesc.ALIGN == 8
assert MsBlockDesc.src == 0
assert MsBlockDesc.src_len == 8
assert MsBlockDesc.dst == 16
assert MsBlockDesc.dst_cap == 24
assert MsBlockDesc.channels == 32
assert MsBlockDesc._pad == 36

// Internal per-channel state for MS-ADPCM block decoding
struct _MsChanState, layout=c
	samp1:  i32
	samp2:  i32
	delta:  i32
	coeff1: i32
	coeff2: i32
	_pad:   i32
end

assert _MsChanState.SIZE == 24
assert _MsChanState.ALIGN == 4
assert _MsChanState.samp1 == 0
assert _MsChanState.samp2 == 4
assert _MsChanState.delta == 8
assert _MsChanState.coeff1 == 12
assert _MsChanState.coeff2 == 16

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function ulaw_to_i16(u: u32): i32
contract ulaw_to_i16
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function i16_to_ulaw(s: i32): u32
contract i16_to_ulaw
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function alaw_to_i16(a: u32): i32
contract alaw_to_i16
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function i16_to_alaw(s: i32): u32
contract i16_to_alaw
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function ulaw_decode(src: *const u8, dst: *i16, count: usize)
contract ulaw_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function ulaw_encode(src: *const i16, dst: *u8, count: usize)
contract ulaw_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function alaw_decode(src: *const u8, dst: *i16, count: usize)
contract alaw_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function alaw_encode(src: *const i16, dst: *u8, count: usize)
contract alaw_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function ima_state_init(st: *ImaState, predictor: i32, step_index: i32)
contract ima_state_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function ima_decode_nibble(st: *ImaState, nibble: u32): i32
contract ima_decode_nibble
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function ima_encode_sample(st: *ImaState, sample: i32): u32
contract ima_encode_sample
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function ima_decode_block(desc: *const ImaBlockDesc): isize
contract ima_decode_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function ima_encode_block(desc: *const ImaBlockDesc): isize
contract ima_encode_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function ms_decode_block(desc: *const MsBlockDesc): isize
contract ms_decode_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _ms_decode_nibble
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Read-Only Data Tables
// ============================================================================

region rodata, align=16

// ITU-T G.711 u-law -> signed 16-bit PCM LUT (256 entries)
_ulaw_table:
	word 0x8284, 0x8684, 0x8a84, 0x8e84, 0x9284, 0x9684, 0x9a84, 0x9e84
	word 0xa284, 0xa684, 0xaa84, 0xae84, 0xb284, 0xb684, 0xba84, 0xbe84
	word 0xc184, 0xc384, 0xc584, 0xc784, 0xc984, 0xcb84, 0xcd84, 0xcf84
	word 0xd184, 0xd384, 0xd584, 0xd784, 0xd984, 0xdb84, 0xdd84, 0xdf84
	word 0xe104, 0xe204, 0xe304, 0xe404, 0xe504, 0xe604, 0xe704, 0xe804
	word 0xe904, 0xea04, 0xeb04, 0xec04, 0xed04, 0xee04, 0xef04, 0xf004
	word 0xf0c4, 0xf144, 0xf1c4, 0xf244, 0xf2c4, 0xf344, 0xf3c4, 0xf444
	word 0xf4c4, 0xf544, 0xf5c4, 0xf644, 0xf6c4, 0xf744, 0xf7c4, 0xf844
	word 0xf8a4, 0xf8e4, 0xf924, 0xf964, 0xf9a4, 0xf9e4, 0xfa24, 0xfa64
	word 0xfaa4, 0xfae4, 0xfb24, 0xfb64, 0xfba4, 0xfbe4, 0xfc24, 0xfc64
	word 0xfc94, 0xfcb4, 0xfcd4, 0xfcf4, 0xfd14, 0xfd34, 0xfd54, 0xfd74
	word 0xfd94, 0xfdb4, 0xfdd4, 0xfdf4, 0xfe14, 0xfe34, 0xfe54, 0xfe74
	word 0xfe8c, 0xfe9c, 0xfeac, 0xfebc, 0xfecc, 0xfedc, 0xfeec, 0xfefc
	word 0xff0c, 0xff1c, 0xff2c, 0xff3c, 0xff4c, 0xff5c, 0xff6c, 0xff7c
	word 0xff88, 0xff90, 0xff98, 0xffa0, 0xffa8, 0xffb0, 0xffb8, 0xffc0
	word 0xffc8, 0xffd0, 0xffd8, 0xffe0, 0xffe8, 0xfff0, 0xfff8, 0x0000
	word 0x7d7c, 0x797c, 0x757c, 0x717c, 0x6d7c, 0x697c, 0x657c, 0x617c
	word 0x5d7c, 0x597c, 0x557c, 0x517c, 0x4d7c, 0x497c, 0x457c, 0x417c
	word 0x3e7c, 0x3c7c, 0x3a7c, 0x387c, 0x367c, 0x347c, 0x327c, 0x307c
	word 0x2e7c, 0x2c7c, 0x2a7c, 0x287c, 0x267c, 0x247c, 0x227c, 0x207c
	word 0x1efc, 0x1dfc, 0x1cfc, 0x1bfc, 0x1afc, 0x19fc, 0x18fc, 0x17fc
	word 0x16fc, 0x15fc, 0x14fc, 0x13fc, 0x12fc, 0x11fc, 0x10fc, 0x0ffc
	word 0x0f3c, 0x0ebc, 0x0e3c, 0x0dbc, 0x0d3c, 0x0cbc, 0x0c3c, 0x0bbc
	word 0x0b3c, 0x0abc, 0x0a3c, 0x09bc, 0x093c, 0x08bc, 0x083c, 0x07bc
	word 0x075c, 0x071c, 0x06dc, 0x069c, 0x065c, 0x061c, 0x05dc, 0x059c
	word 0x055c, 0x051c, 0x04dc, 0x049c, 0x045c, 0x041c, 0x03dc, 0x039c
	word 0x036c, 0x034c, 0x032c, 0x030c, 0x02ec, 0x02cc, 0x02ac, 0x028c
	word 0x026c, 0x024c, 0x022c, 0x020c, 0x01ec, 0x01cc, 0x01ac, 0x018c
	word 0x0174, 0x0164, 0x0154, 0x0144, 0x0134, 0x0124, 0x0114, 0x0104
	word 0x00f4, 0x00e4, 0x00d4, 0x00c4, 0x00b4, 0x00a4, 0x0094, 0x0084
	word 0x0078, 0x0070, 0x0068, 0x0060, 0x0058, 0x0050, 0x0048, 0x0040
	word 0x0038, 0x0030, 0x0028, 0x0020, 0x0018, 0x0010, 0x0008, 0x0000

	// ITU-T G.711 A-law -> signed 16-bit PCM LUT (256 entries)
_alaw_table:
	word 0xea80, 0xeb80, 0xe880, 0xe980, 0xee80, 0xef80, 0xec80, 0xed80
	word 0xe280, 0xe380, 0xe080, 0xe180, 0xe680, 0xe780, 0xe480, 0xe580
	word 0xf540, 0xf5c0, 0xf440, 0xf4c0, 0xf740, 0xf7c0, 0xf640, 0xf6c0
	word 0xf140, 0xf1c0, 0xf040, 0xf0c0, 0xf340, 0xf3c0, 0xf240, 0xf2c0
	word 0xaa00, 0xae00, 0xa200, 0xa600, 0xba00, 0xbe00, 0xb200, 0xb600
	word 0x8a00, 0x8e00, 0x8200, 0x8600, 0x9a00, 0x9e00, 0x9200, 0x9600
	word 0xd500, 0xd700, 0xd100, 0xd300, 0xdd00, 0xdf00, 0xd900, 0xdb00
	word 0xc500, 0xc700, 0xc100, 0xc300, 0xcd00, 0xcf00, 0xc900, 0xcb00
	word 0xfea8, 0xfeb8, 0xfe88, 0xfe98, 0xfee8, 0xfef8, 0xfec8, 0xfed8
	word 0xfe28, 0xfe38, 0xfe08, 0xfe18, 0xfe68, 0xfe78, 0xfe48, 0xfe58
	word 0xffa8, 0xffb8, 0xff88, 0xff98, 0xffe8, 0xfff8, 0xffc8, 0xffd8
	word 0xff28, 0xff38, 0xff08, 0xff18, 0xff68, 0xff78, 0xff48, 0xff58
	word 0xfaa0, 0xfae0, 0xfa20, 0xfa60, 0xfba0, 0xfbe0, 0xfb20, 0xfb60
	word 0xf8a0, 0xf8e0, 0xf820, 0xf860, 0xf9a0, 0xf9e0, 0xf920, 0xf960
	word 0xfd50, 0xfd70, 0xfd10, 0xfd30, 0xfdd0, 0xfdf0, 0xfd90, 0xfdb0
	word 0xfc50, 0xfc70, 0xfc10, 0xfc30, 0xfcd0, 0xfcf0, 0xfc90, 0xfcb0
	word 0x1580, 0x1480, 0x1780, 0x1680, 0x1180, 0x1080, 0x1380, 0x1280
	word 0x1d80, 0x1c80, 0x1f80, 0x1e80, 0x1980, 0x1880, 0x1b80, 0x1a80
	word 0x0ac0, 0x0a40, 0x0bc0, 0x0b40, 0x08c0, 0x0840, 0x09c0, 0x0940
	word 0x0ec0, 0x0e40, 0x0fc0, 0x0f40, 0x0cc0, 0x0c40, 0x0dc0, 0x0d40
	word 0x5600, 0x5200, 0x5e00, 0x5a00, 0x4600, 0x4200, 0x4e00, 0x4a00
	word 0x7600, 0x7200, 0x7e00, 0x7a00, 0x6600, 0x6200, 0x6e00, 0x6a00
	word 0x2b00, 0x2900, 0x2f00, 0x2d00, 0x2300, 0x2100, 0x2700, 0x2500
	word 0x3b00, 0x3900, 0x3f00, 0x3d00, 0x3300, 0x3100, 0x3700, 0x3500
	word 0x0158, 0x0148, 0x0178, 0x0168, 0x0118, 0x0108, 0x0138, 0x0128
	word 0x01d8, 0x01c8, 0x01f8, 0x01e8, 0x0198, 0x0188, 0x01b8, 0x01a8
	word 0x0058, 0x0048, 0x0078, 0x0068, 0x0018, 0x0008, 0x0038, 0x0028
	word 0x00d8, 0x00c8, 0x00f8, 0x00e8, 0x0098, 0x0088, 0x00b8, 0x00a8
	word 0x0560, 0x0520, 0x05e0, 0x05a0, 0x0460, 0x0420, 0x04e0, 0x04a0
	word 0x0760, 0x0720, 0x07e0, 0x07a0, 0x0660, 0x0620, 0x06e0, 0x06a0
	word 0x02b0, 0x0290, 0x02f0, 0x02d0, 0x0230, 0x0210, 0x0270, 0x0250
	word 0x03b0, 0x0390, 0x03f0, 0x03d0, 0x0330, 0x0310, 0x0370, 0x0350

	// IMA/DVI ADPCM 89-entry step size table
_ima_step_table:
	word 7, 8, 9, 10, 11, 12, 13, 14
	word 16, 17, 19, 21, 23, 25, 28, 31
	word 34, 37, 41, 45, 50, 55, 60, 66
	word 73, 80, 88, 97, 107, 118, 130, 143
	word 157, 173, 190, 209, 230, 253, 279, 307
	word 337, 371, 408, 449, 494, 544, 598, 658
	word 724, 796, 876, 963, 1060, 1166, 1282, 1411
	word 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024
	word 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484
	word 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899
	word 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794
	word 32767

	// IMA/DVI ADPCM 16-entry step index delta table (signed bytes)
_ima_index_table:
	byte 0xFF, 0xFF, 0xFF, 0xFF, 2, 4, 6, 8
	byte 0xFF, 0xFF, 0xFF, 0xFF, 2, 4, 6, 8

	// Microsoft ADPCM 16-entry AdaptationTable
_ms_adapt_table:
	word 230, 230, 230, 230, 307, 409, 512, 614
	word 768, 614, 512, 409, 307, 230, 230, 230

	// Microsoft ADPCM 7-entry AdaptCoeff1 table (signed i16)
_ms_coeff1_table:
	word 256, 512, 0, 192, 240, 460, 392

	// Microsoft ADPCM 7-entry AdaptCoeff2 table (signed i16)
_ms_coeff2_table:
	word 0, 0xFF00, 0, 64, 0, 0xFF30, 0xFF18
end

// ============================================================================
// Code
// ============================================================================

region text, align=16

// ulaw_to_i16(u: u32) -> i32
ulaw_to_i16:
	do
		let in_u @ abi.arg0
		let tbl @ abi.t0, idx @ abi.t1
		let out @ abi.ret0

		idx = in_u
		idx &= 0xFF
		addr.near @tbl, _ulaw_table
		out = mem16[tbl + idx * 2]
		out = sext16(out)
		ret
	end

// i16_to_ulaw(s: i32) -> u32
i16_to_ulaw:
	do
		let in_s @ abi.arg0
		let pcm @ abi.t0, sign @ abi.t1, expo @ abi.arg1, tmp @ abi.arg2
		let out @ abi.ret0

		pcm = sext32(in_s)
		sign = 0
		if pcm <s 0 then
			sign = 0x80
			tmp = 0
			tmp -= pcm
			pcm = tmp
		end
		movi @tmp, _ULAW_CLIP
		if pcm >s tmp then
			pcm = tmp
		end
		pcm += _ULAW_BIAS
		pcm >>= 3
		expo = 0
		while pcm >=u 0x20 do
			pcm >>= 1
			expo += 1
		end
		pcm &= 0x0F
		expo <<= 4
		out = sign
		out |= expo
		out |= pcm
		out ~= 0xFF
		out &= 0xFF
		ret
	end

// alaw_to_i16(a: u32) -> i32
alaw_to_i16:
	do
		let in_a @ abi.arg0
		let tbl @ abi.t0, idx @ abi.t1
		let out @ abi.ret0

		idx = in_a
		idx &= 0xFF
		addr.near @tbl, _alaw_table
		out = mem16[tbl + idx * 2]
		out = sext16(out)
		ret
	end

// i16_to_alaw(s: i32) -> u32
i16_to_alaw:
	do
		let in_s @ abi.arg0
		let pcm @ abi.t0, sign @ abi.t1, expo @ abi.arg1, tmp @ abi.arg2
		let out @ abi.ret0

		pcm = sext32(in_s)
		if pcm >=s 0 then
			sign = 0x80
		else
			sign = 0
			tmp = 0
			tmp -= pcm
			tmp -= 1
			pcm = tmp
		end
		movi @tmp, _PCM_MAX
		if pcm >s tmp then
			pcm = tmp
		end
		if pcm <u 256 then
			expo = 0
			pcm >>= 4
		else
			pcm >>= 4
			expo = 1
			while pcm >=u 0x20 do
				pcm >>= 1
				expo += 1
			end
			pcm &= 0x0F
		end
		expo <<= 4
		out = sign
		out |= expo
		out |= pcm
		tmp = 0x55
		out ~= tmp
		out &= 0xFF
		ret
	end

// ulaw_decode(src: *const u8, dst: *i16, count: usize)
ulaw_decode:
	do
		let src @ abi.arg0, dst @ abi.arg1, cnt @ abi.arg2
		let tbl @ abi.arg3, idx @ abi.t0, val @ abi.t1

		if cnt ~= 0 then
			if src ~= 0 then
				if dst ~= 0 then
					addr.near @tbl, _ulaw_table
					repeat
						idx = mem8[src]
						val = mem16[tbl + idx * 2]
						mem16[dst] = val
						src += 1
						dst += 2
						cnt -= 1
					until cnt == 0
				end
			end
		end
		ret
	end

// ulaw_encode(src: *const i16, dst: *u8, count: usize)
ulaw_encode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let s_src @ abi.s0, s_dst @ abi.s1, s_cnt @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_src = a0
			s_dst = a1
			s_cnt = a2
			if s_cnt ~= 0 then
				if s_src ~= 0 then
					if s_dst ~= 0 then
						repeat
							a0 = mem16[s_src]
							a0 = sext16(a0)
							invoke i16_to_ulaw
							mem8[s_dst] = r0
							s_src += 2
							s_dst += 1
							s_cnt -= 1
						until s_cnt == 0
					end
				end
			end
		end
		ret
	end

// alaw_decode(src: *const u8, dst: *i16, count: usize)
alaw_decode:
	do
		let src @ abi.arg0, dst @ abi.arg1, cnt @ abi.arg2
		let tbl @ abi.arg3, idx @ abi.t0, val @ abi.t1

		if cnt ~= 0 then
			if src ~= 0 then
				if dst ~= 0 then
					addr.near @tbl, _alaw_table
					repeat
						idx = mem8[src]
						val = mem16[tbl + idx * 2]
						mem16[dst] = val
						src += 1
						dst += 2
						cnt -= 1
					until cnt == 0
				end
			end
		end
		ret
	end

// alaw_encode(src: *const i16, dst: *u8, count: usize)
alaw_encode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let s_src @ abi.s0, s_dst @ abi.s1, s_cnt @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_src = a0
			s_dst = a1
			s_cnt = a2
			if s_cnt ~= 0 then
				if s_src ~= 0 then
					if s_dst ~= 0 then
						repeat
							a0 = mem16[s_src]
							a0 = sext16(a0)
							invoke i16_to_alaw
							mem8[s_dst] = r0
							s_src += 2
							s_dst += 1
							s_cnt -= 1
						until s_cnt == 0
					end
				end
			end
		end
		ret
	end

// ima_state_init(st: *ImaState, predictor: i32, step_index: i32)
ima_state_init:
	do
		let st @ abi.arg0, pred @ abi.arg1, sidx @ abi.arg2
		let lim @ abi.t0

		if st ~= 0 then
			pred = sext32(pred)
			movi @lim, _PCM_MIN
			if pred <s lim then
				pred = lim
			end
			movi @lim, _PCM_MAX
			if pred >s lim then
				pred = lim
			end
			sidx = sext32(sidx)
			if sidx <s 0 then
				sidx = 0
			end
			if sidx >s _IMA_STEP_MAX then
				sidx = _IMA_STEP_MAX
			end
			mem32[st + ImaState.predictor] = pred
			mem32[st + ImaState.step_index] = sidx
		end
		ret
	end

// ima_decode_nibble(st: *ImaState, nibble: u32) -> i32
ima_decode_nibble:
	do
		let in_st @ abi.arg0, in_nib @ abi.arg1
		let st @ abi.arg2, nib @ abi.arg3
		let step @ abi.t0, diff @ abi.t1
		let out @ abi.ret0

		if in_st == 0 then
			out = 0
			ret
		end
		st = in_st
		nib = in_nib
		nib &= 0x0F

		// Load and clamp step_index
		diff = mem32[st + ImaState.step_index]
		diff = sext32(diff)
		if diff <s 0 then
			diff = 0
		end
		if diff >s _IMA_STEP_MAX then
			diff = _IMA_STEP_MAX
		end

		// step = _ima_step_table[step_index]
		addr.near @step, _ima_step_table
		step = mem16[step + diff * 2]

		// Update step_index = clamp(step_index + _ima_index_table[nib], 0, 88)
		addr.near @out, _ima_index_table
		out = mem8[out + nib]
		out = sext8(out)
		diff += out
		if diff <s 0 then
			diff = 0
		end
		if diff >s _IMA_STEP_MAX then
			diff = _IMA_STEP_MAX
		end
		mem32[st + ImaState.step_index] = diff

		// Compute vpdiff = (step >> 3) + (nib&4 ? step : 0) + (nib&2 ? step>>1 : 0) + (nib&1 ? step>>2 : 0)
		diff = step
		diff >>= 3
		out = nib
		out &= 4
		if out ~= 0 then
			diff += step
		end
		out = nib
		out &= 2
		if out ~= 0 then
			out = step
			out >>= 1
			diff += out
		end
		out = nib
		out &= 1
		if out ~= 0 then
			out = step
			out >>= 2
			diff += out
		end

		// Apply sign bit (nib & 8) to predictor
		out = mem32[st + ImaState.predictor]
		out = sext32(out)
		step = nib
		step &= 8
		if step ~= 0 then
			out -= diff
		else
			out += diff
		end

		// Clamp predictor to [-32768, 32767]
		movi @step, _PCM_MIN
		if out <s step then
			out = step
		end
		movi @step, _PCM_MAX
		if out >s step then
			out = step
		end
		mem32[st + ImaState.predictor] = out
		ret
	end

// ima_encode_sample(st: *ImaState, sample: i32) -> u32
ima_encode_sample:
	do
		let in_st @ abi.arg0, in_samp @ abi.arg1
		let st @ abi.arg2, nib @ abi.arg3
		let step @ abi.t0, diff @ abi.t1
		let out @ abi.ret0

		if in_st == 0 then
			out = 0
			ret
		end
		st = in_st

		// Clamp sample to [-32768, 32767]
		diff = sext32(in_samp)
		movi @step, _PCM_MIN
		if diff <s step then
			diff = step
		end
		movi @step, _PCM_MAX
		if diff >s step then
			diff = step
		end

		// diff = sample - predictor
		step = mem32[st + ImaState.predictor]
		step = sext32(step)
		diff -= step
		nib = 0
		if diff <s 0 then
			nib = 8
			step = 0
			step -= diff
			diff = step
		end

		// Load and clamp step_index
		out = mem32[st + ImaState.step_index]
		out = sext32(out)
		if out <s 0 then
			out = 0
		end
		if out >s _IMA_STEP_MAX then
			out = _IMA_STEP_MAX
		end

		// step = _ima_step_table[step_index]
		addr.near @step, _ima_step_table
		step = mem16[step + out * 2]

		// Quantize diff against step, step>>1, step>>2; accumulate vpdiff in out
		// Save step_index first by updating after quantization using st.step_index
		mem32[st + ImaState.step_index] = out
		out = step
		out >>= 3

		if diff >=s step then
			nib |= 4
			diff -= step
			out += step
		end
		step >>= 1
		if diff >=s step then
			nib |= 2
			diff -= step
			out += step
		end
		step >>= 1
		if diff >=s step then
			nib |= 1
			out += step
		end

		// Update predictor identically to decoder: pred +/- vpdiff
		diff = mem32[st + ImaState.predictor]
		diff = sext32(diff)
		step = nib
		step &= 8
		if step ~= 0 then
			diff -= out
		else
			diff += out
		end
		movi @step, _PCM_MIN
		if diff <s step then
			diff = step
		end
		movi @step, _PCM_MAX
		if diff >s step then
			diff = step
		end
		mem32[st + ImaState.predictor] = diff

		// Update step_index
		diff = mem32[st + ImaState.step_index]
		diff = sext32(diff)
		addr.near @step, _ima_index_table
		step = mem8[step + nib]
		step = sext8(step)
		diff += step
		if diff <s 0 then
			diff = 0
		end
		if diff >s _IMA_STEP_MAX then
			diff = _IMA_STEP_MAX
		end
		mem32[st + ImaState.step_index] = diff

		out = nib
		ret
	end

// ima_decode_block(desc: *const ImaBlockDesc) -> isize
ima_decode_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_desc @ abi.s0, s_states @ abi.s1, s_pos @ abi.s2
		let s_frames @ abi.s3, s_ci @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(local_states: u8[64], nchan: u64, chunk_bytes: u64, src_p: u64, src_len: u64, dst_p: u64, dst_cap: u64, b_idx: u64, cur_byte: u64), align 16
			s_desc = a0
			if s_desc == 0 then
				r0 = at.Status.INVALID
				goto .idb_done
			end

			t0 = mem64[s_desc + ImaBlockDesc.src]
			t1 = mem64[s_desc + ImaBlockDesc.dst]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .idb_done
			end
			if t1 == 0 then
				r0 = at.Status.INVALID
				goto .idb_done
			end
			mem64[stack + frame.src_p] = t0
			mem64[stack + frame.dst_p] = t1

			t0 = mem64[s_desc + ImaBlockDesc.src_len]
			t1 = mem64[s_desc + ImaBlockDesc.dst_cap]
			mem64[stack + frame.src_len] = t0
			mem64[stack + frame.dst_cap] = t1

			t0 = mem32[s_desc + ImaBlockDesc.channels]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .idb_done
			end
			mem64[stack + frame.nchan] = t0

			// Resolve states pointer (caller-provided or 8-channel stack fast path)
			s_states = mem64[s_desc + ImaBlockDesc.states]
			if s_states == 0 then
				if t0 >u 8 then
					r0 = at.Status.INVALID
					goto .idb_done
				end
				addr_stack @s_states, frame.local_states
			end

			// Header & chunk size = channels * 4
			t0 <<= 2
			mem64[stack + frame.chunk_bytes] = t0
			t1 = mem64[stack + frame.src_len]
			if t1 <u t0 then
				r0 = at.Status.CORRUPT
				goto .idb_done
			end
			t1 = mem64[stack + frame.dst_cap]
			if t1 == 0 then
				r0 = at.Status.BUFFER
				goto .idb_done
			end

			// Parse 4-byte header per channel and emit frame 0
			s_ci = 0
			a2 = mem64[stack + frame.nchan]
			a3 = mem64[stack + frame.src_p]
			while s_ci <u a2 do
				t0 = s_ci
				t0 <<= 2
				t0 += a3
				a0 = mem16[t0]
				a0 = sext16(a0)
				a1 = mem8[t0 + 2]
				if a1 >u _IMA_STEP_MAX then
					r0 = at.Status.CORRUPT
					goto .idb_done
				end
				t1 = s_ci
				t1 <<= 3
				t1 += s_states
				mem32[t1 + ImaState.predictor] = a0
				mem32[t1 + ImaState.step_index] = a1

				t0 = mem64[stack + frame.dst_p]
				mem16[t0 + s_ci * 2] = a0
				s_ci += 1
			end

			s_pos = mem64[stack + frame.chunk_bytes]
			s_frames = 1

			// Decode 4-byte (8-nibble) interleaved chunks per channel
			.idb_chunk:
			t1 = mem64[stack + frame.src_len]
			t1 -= s_pos
			t0 = mem64[stack + frame.chunk_bytes]
			if t1 <u t0 then
				if t1 ~= 0 then
					r0 = at.Status.CORRUPT
				else
					r0 = s_frames
				end
				goto .idb_done
			end

			t0 = s_frames
			t0 += 8
			t1 = mem64[stack + frame.dst_cap]
			if t0 >u t1 then
				r0 = at.Status.BUFFER
				goto .idb_done
			end

			s_ci = 0
			.idb_chan:
			t0 = mem64[stack + frame.nchan]
			if s_ci >=u t0 then
				t0 = mem64[stack + frame.chunk_bytes]
				s_pos += t0
				s_frames += 8
				goto .idb_chunk
			end

			t0 = 0
			mem64[stack + frame.b_idx] = t0
			.idb_byte:
			t0 = mem64[stack + frame.b_idx]
			if t0 >=u 4 then
				s_ci += 1
				goto .idb_chan
			end

			// Load byte at src + s_pos + s_ci*4 + b_idx
			t1 = s_ci
			t1 <<= 2
			t1 += s_pos
			t1 += t0
			a2 = mem64[stack + frame.src_p]
			t1 = mem8[a2 + t1]
			mem64[stack + frame.cur_byte] = t1

			// Low nibble -> frame (s_frames + b_idx*2), channel s_ci
			a0 = s_ci
			a0 <<= 3
			a0 += s_states
			a1 = t1
			a1 &= 0x0F
			invoke ima_decode_nibble

			t0 = mem64[stack + frame.b_idx]
			t0 <<= 1
			t0 += s_frames
			t1 = mem64[stack + frame.nchan]
			t0 *= t1
			t0 += s_ci
			t1 = mem64[stack + frame.dst_p]
			mem16[t1 + t0 * 2] = r0

			// High nibble -> frame (s_frames + b_idx*2 + 1), channel s_ci
			a0 = s_ci
			a0 <<= 3
			a0 += s_states
			a1 = mem64[stack + frame.cur_byte]
			a1 >>= 4
			invoke ima_decode_nibble

			t0 = mem64[stack + frame.b_idx]
			t0 <<= 1
			t0 += s_frames
			t0 += 1
			t1 = mem64[stack + frame.nchan]
			t0 *= t1
			t0 += s_ci
			t1 = mem64[stack + frame.dst_p]
			mem16[t1 + t0 * 2] = r0

			t0 = mem64[stack + frame.b_idx]
			t0 += 1
			mem64[stack + frame.b_idx] = t0
			goto .idb_byte

			.idb_done:
		end
		ret
	end

// ima_encode_block(desc: *const ImaBlockDesc) -> isize
ima_encode_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_desc @ abi.s0, s_states @ abi.s1, s_out_pos @ abi.s2
		let s_frame @ abi.s3, s_ci @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(local_states: u8[64], nchan: u64, chunk_bytes: u64, src_p: u64, src_frames: u64, dst_p: u64, target_bytes: u64, use_local: u64, b_idx: u64, lo_nib: u64), align 16
			s_desc = a0
			if s_desc == 0 then
				r0 = at.Status.INVALID
				goto .ieb_done
			end

			t0 = mem64[s_desc + ImaBlockDesc.src]
			t1 = mem64[s_desc + ImaBlockDesc.dst]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .ieb_done
			end
			if t1 == 0 then
				r0 = at.Status.INVALID
				goto .ieb_done
			end
			mem64[stack + frame.src_p] = t0
			mem64[stack + frame.dst_p] = t1

			t0 = mem64[s_desc + ImaBlockDesc.src_len]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .ieb_done
			end
			mem64[stack + frame.src_frames] = t0

			t0 = mem32[s_desc + ImaBlockDesc.channels]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .ieb_done
			end
			mem64[stack + frame.nchan] = t0

			// Resolve states pointer
			s_states = mem64[s_desc + ImaBlockDesc.states]
			if s_states == 0 then
				if t0 >u 8 then
					r0 = at.Status.INVALID
					goto .ieb_done
				end
				addr_stack @s_states, frame.local_states
				t1 = 1
			else
				t1 = 0
			end
			mem64[stack + frame.use_local] = t1

			// chunk_bytes = channels * 4
			t0 <<= 2
			mem64[stack + frame.chunk_bytes] = t0

			// Compute target_bytes from block_align or src_len
			a2 = mem32[s_desc + ImaBlockDesc.block_align]
			a3 = mem64[s_desc + ImaBlockDesc.dst_cap]
			if a2 ~= 0 then
				if a2 <u t0 then
					r0 = at.Status.INVALID
					goto .ieb_done
				end
				// Require block_align to be an exact multiple of chunk_bytes (channels * 4)
				a1 = a2
				while a1 >=u t0 do
					a1 -= t0
				end
				if a1 ~= 0 then
					r0 = at.Status.INVALID
					goto .ieb_done
				end
				if a3 <u a2 then
					r0 = at.Status.BUFFER
					goto .ieb_done
				end
				mem64[stack + frame.target_bytes] = a2
			else
				t1 = mem64[stack + frame.src_frames]
				t1 -= 1
				a1 = t1
				a1 >>= 3
				t1 &= 7
				if t1 ~= 0 then
					a1 += 1
				end
				a1 += 1
				a1 *= t0
				if a3 <u a1 then
					r0 = at.Status.BUFFER
					goto .ieb_done
				end
				mem64[stack + frame.target_bytes] = a1
			end

			// Write 4-byte header per channel from frame 0
			s_ci = 0
			a2 = mem64[stack + frame.nchan]
			while s_ci <u a2 do
				t0 = mem64[stack + frame.src_p]
				a0 = mem16[t0 + s_ci * 2]
				a0 = sext16(a0)

				t1 = s_ci
				t1 <<= 3
				t1 += s_states
				mem32[t1 + ImaState.predictor] = a0

				a3 = mem64[stack + frame.use_local]
				if a3 ~= 0 then
					a1 = 0
				else
					a1 = mem32[t1 + ImaState.step_index]
					a1 = sext32(a1)
					if a1 <s 0 then
						a1 = 0
					end
					if a1 >s _IMA_STEP_MAX then
						a1 = _IMA_STEP_MAX
					end
				end
				mem32[t1 + ImaState.step_index] = a1

				t0 = mem64[stack + frame.dst_p]
				t1 = s_ci
				t1 <<= 2
				t0 += t1
				mem16[t0] = a0
				mem8[t0 + 2] = a1
				a3 = 0
				mem8[t0 + 3] = a3

				s_ci += 1
			end

			s_out_pos = mem64[stack + frame.chunk_bytes]
			s_frame = 1

			// Encode 4-byte (8-sample) interleaved chunks per channel
			.ieb_chunk:
			t0 = mem64[stack + frame.chunk_bytes]
			t0 += s_out_pos
			t1 = mem64[stack + frame.target_bytes]
			if t0 >u t1 then
				r0 = s_out_pos
				goto .ieb_done
			end

			s_ci = 0
			.ieb_chan:
			t0 = mem64[stack + frame.nchan]
			if s_ci >=u t0 then
				t0 = mem64[stack + frame.chunk_bytes]
				s_out_pos += t0
				s_frame += 8
				goto .ieb_chunk
			end

			t0 = 0
			mem64[stack + frame.b_idx] = t0
			.ieb_byte:
			t0 = mem64[stack + frame.b_idx]
			if t0 >=u 4 then
				s_ci += 1
				goto .ieb_chan
			end

			// Sample 0 (low nibble)
			t0 <<= 1
			t0 += s_frame
			t1 = mem64[stack + frame.src_frames]
			if t0 <u t1 then
				t1 = mem64[stack + frame.nchan]
				t0 *= t1
				t0 += s_ci
				t1 = mem64[stack + frame.src_p]
				a1 = mem16[t1 + t0 * 2]
				a1 = sext16(a1)
			else
				a1 = 0
			end
			a0 = s_ci
			a0 <<= 3
			a0 += s_states
			invoke ima_encode_sample
			mem64[stack + frame.lo_nib] = r0

			// Sample 1 (high nibble)
			t0 = mem64[stack + frame.b_idx]
			t0 <<= 1
			t0 += s_frame
			t0 += 1
			t1 = mem64[stack + frame.src_frames]
			if t0 <u t1 then
				t1 = mem64[stack + frame.nchan]
				t0 *= t1
				t0 += s_ci
				t1 = mem64[stack + frame.src_p]
				a1 = mem16[t1 + t0 * 2]
				a1 = sext16(a1)
			else
				a1 = 0
			end
			a0 = s_ci
			a0 <<= 3
			a0 += s_states
			invoke ima_encode_sample

			// Pack (hi << 4) | lo -> dst[s_out_pos + s_ci*4 + b_idx]
			r0 <<= 4
			t0 = mem64[stack + frame.lo_nib]
			r0 |= t0
			t0 = s_ci
			t0 <<= 2
			t0 += s_out_pos
			t1 = mem64[stack + frame.b_idx]
			t0 += t1
			a2 = mem64[stack + frame.dst_p]
			mem8[a2 + t0] = r0

			t1 += 1
			mem64[stack + frame.b_idx] = t1
			goto .ieb_byte

			.ieb_done:
		end
		ret
	end

// _ms_decode_nibble(st: *_MsChanState, nibble: u32) -> i32
_ms_decode_nibble:
	do
		let in_st @ abi.arg0, in_nib @ abi.arg1
		let st @ abi.arg2, nib @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		st = in_st
		nib = in_nib
		nib &= 0x0F

		// pred = trunc((samp1 * coeff1 + samp2 * coeff2) / 256)
		out = mem32[st + _MsChanState.samp1]
		out = sext32(out)
		t0 = mem32[st + _MsChanState.coeff1]
		t0 = sext32(t0)
		out *= t0

		t0 = mem32[st + _MsChanState.samp2]
		t0 = sext32(t0)
		t1 = mem32[st + _MsChanState.coeff2]
		t1 = sext32(t1)
		t0 *= t1

		out += t0
		if out <s 0 then
			out += 255
		end
		out >>>= 8

		// signed_nibble = (nib >= 8) ? (nib - 16) : nib
		t0 = nib
		if t0 >=u 8 then
			t0 -= 16
		end
		t1 = mem32[st + _MsChanState.delta]
		t1 = sext32(t1)
		t0 *= t1
		out += t0

		// Clamp predictor to [-32768, 32767]
		movi @t0, _PCM_MIN
		if out <s t0 then
			out = t0
		end
		movi @t0, _PCM_MAX
		if out >s t0 then
			out = t0
		end

		// Shift history: samp2 = samp1, samp1 = out
		t0 = mem32[st + _MsChanState.samp1]
		mem32[st + _MsChanState.samp2] = t0
		mem32[st + _MsChanState.samp1] = out

		// Update delta = clamp((delta * AdaptationTable[nib]) >> 8, 16, _MS_DELTA_MAX)
		addr.near @t0, _ms_adapt_table
		t0 = mem16[t0 + nib * 2]
		t0 *= t1
		t0 >>>= 8
		if t0 <s _MS_DELTA_MIN then
			t0 = _MS_DELTA_MIN
		end
		movi @t1, _MS_DELTA_MAX
		if t0 >s t1 then
			t0 = t1
		end
		mem32[st + _MsChanState.delta] = t0
		ret
	end

// ms_decode_block(desc: *const MsBlockDesc) -> isize
ms_decode_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_src @ abi.s0, s_dst @ abi.s1, s_rem @ abi.s2
		let s_frames @ abi.s3, s_byte @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ch0: _MsChanState, ch1: _MsChanState), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .mdb_done
			end

			s_src = mem64[a0 + MsBlockDesc.src]
			s_dst = mem64[a0 + MsBlockDesc.dst]
			if s_src == 0 then
				r0 = at.Status.INVALID
				goto .mdb_done
			end
			if s_dst == 0 then
				r0 = at.Status.INVALID
				goto .mdb_done
			end

			s_rem = mem64[a0 + MsBlockDesc.src_len]
			a1 = mem64[a0 + MsBlockDesc.dst_cap]
			a2 = mem32[a0 + MsBlockDesc.channels]

			if a2 == 1 then
				// Mono: 7-byte header
				if s_rem <u 7 then
					r0 = at.Status.CORRUPT
					goto .mdb_done
				end
				s_rem -= 7
				s_frames = s_rem
				s_frames <<= 1
				s_frames += 2
				if s_frames >u a1 then
					r0 = at.Status.BUFFER
					goto .mdb_done
				end

				// Validate predictor index (< 7)
				t0 = mem8[s_src]
				if t0 >=u _MS_COEFF_COUNT then
					r0 = at.Status.CORRUPT
					goto .mdb_done
				end
				addr.near @t1, _ms_coeff1_table
				t1 = mem16[t1 + t0 * 2]
				t1 = sext16(t1)
				mem32[stack + frame.ch0 + _MsChanState.coeff1] = t1
				addr.near @t1, _ms_coeff2_table
				t1 = mem16[t1 + t0 * 2]
				t1 = sext16(t1)
				mem32[stack + frame.ch0 + _MsChanState.coeff2] = t1

				// Load delta (clamp >= 16)
				t0 = mem16[s_src + 1]
				t0 = sext16(t0)
				if t0 <s _MS_DELTA_MIN then
					t0 = _MS_DELTA_MIN
				end
				mem32[stack + frame.ch0 + _MsChanState.delta] = t0

				// Load samp1, samp2; output samp2 then samp1
				t0 = mem16[s_src + 3]
				t0 = sext16(t0)
				mem32[stack + frame.ch0 + _MsChanState.samp1] = t0
				t1 = mem16[s_src + 5]
				t1 = sext16(t1)
				mem32[stack + frame.ch0 + _MsChanState.samp2] = t1
				mem16[s_dst] = t1
				mem16[s_dst + 2] = t0

				s_src += 7
				s_dst += 4
				while s_rem ~= 0 do
					s_byte = mem8[s_src]
					s_src += 1

					// High nibble first
					addr_stack @a0, frame.ch0
					a1 = s_byte
					a1 >>= 4
					invoke _ms_decode_nibble
					mem16[s_dst] = r0

					// Low nibble second
					addr_stack @a0, frame.ch0
					a1 = s_byte
					a1 &= 0x0F
					invoke _ms_decode_nibble
					mem16[s_dst + 2] = r0

					s_dst += 4
					s_rem -= 1
				end
				r0 = s_frames
				goto .mdb_done
			end

			if a2 == 2 then
				// Stereo: 14-byte header
				if s_rem <u 14 then
					r0 = at.Status.CORRUPT
					goto .mdb_done
				end
				s_rem -= 14
				s_frames = s_rem
				s_frames += 2
				if s_frames >u a1 then
					r0 = at.Status.BUFFER
					goto .mdb_done
				end

				// Channel 0 predictor index
				t0 = mem8[s_src]
				if t0 >=u _MS_COEFF_COUNT then
					r0 = at.Status.CORRUPT
					goto .mdb_done
				end
				addr.near @t1, _ms_coeff1_table
				t1 = mem16[t1 + t0 * 2]
				t1 = sext16(t1)
				mem32[stack + frame.ch0 + _MsChanState.coeff1] = t1
				addr.near @t1, _ms_coeff2_table
				t1 = mem16[t1 + t0 * 2]
				t1 = sext16(t1)
				mem32[stack + frame.ch0 + _MsChanState.coeff2] = t1

				// Channel 1 predictor index
				t0 = mem8[s_src + 1]
				if t0 >=u _MS_COEFF_COUNT then
					r0 = at.Status.CORRUPT
					goto .mdb_done
				end
				addr.near @t1, _ms_coeff1_table
				t1 = mem16[t1 + t0 * 2]
				t1 = sext16(t1)
				mem32[stack + frame.ch1 + _MsChanState.coeff1] = t1
				addr.near @t1, _ms_coeff2_table
				t1 = mem16[t1 + t0 * 2]
				t1 = sext16(t1)
				mem32[stack + frame.ch1 + _MsChanState.coeff2] = t1

				// Channel 0 & 1 delta (clamp >= 16)
				t0 = mem16[s_src + 2]
				t0 = sext16(t0)
				if t0 <s _MS_DELTA_MIN then
					t0 = _MS_DELTA_MIN
				end
				mem32[stack + frame.ch0 + _MsChanState.delta] = t0

				t0 = mem16[s_src + 4]
				t0 = sext16(t0)
				if t0 <s _MS_DELTA_MIN then
					t0 = _MS_DELTA_MIN
				end
				mem32[stack + frame.ch1 + _MsChanState.delta] = t0

				// samp1[0], samp1[1], samp2[0], samp2[1]
				t0 = mem16[s_src + 6]
				t0 = sext16(t0)
				mem32[stack + frame.ch0 + _MsChanState.samp1] = t0
				t1 = mem16[s_src + 8]
				t1 = sext16(t1)
				mem32[stack + frame.ch1 + _MsChanState.samp1] = t1
				mem16[s_dst + 4] = t0
				mem16[s_dst + 6] = t1

				t0 = mem16[s_src + 10]
				t0 = sext16(t0)
				mem32[stack + frame.ch0 + _MsChanState.samp2] = t0
				t1 = mem16[s_src + 12]
				t1 = sext16(t1)
				mem32[stack + frame.ch1 + _MsChanState.samp2] = t1
				mem16[s_dst] = t0
				mem16[s_dst + 2] = t1

				s_src += 14
				s_dst += 8
				while s_rem ~= 0 do
					s_byte = mem8[s_src]
					s_src += 1

					// High nibble -> channel 0
					addr_stack @a0, frame.ch0
					a1 = s_byte
					a1 >>= 4
					invoke _ms_decode_nibble
					mem16[s_dst] = r0

					// Low nibble -> channel 1
					addr_stack @a0, frame.ch1
					a1 = s_byte
					a1 &= 0x0F
					invoke _ms_decode_nibble
					mem16[s_dst + 2] = r0

					s_dst += 4
					s_rem -= 1
				end
				r0 = s_frames
				goto .mdb_done
			end

			r0 = at.Status.UNSUPPORTED
			.mdb_done:
		end
		ret
	end
end
