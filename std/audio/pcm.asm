// std/audio/pcm.asm — Layer 1: Freestanding PCM Conversion, Channel Matrix & Audio Math
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (0 bytes on import, zero OS imports, zero hidden globals).
// Regions: text (align=16)
// ABI:
//   All public and internal routines take <= 4 GP arguments (abi.arg0..arg3).
//   Float arguments are passed as IEEE-754 f32 bit patterns in GP registers.
//   Only volatile scalar FP registers (xmm0..xmm5 / s0..s7, d0..d7) are used.
//   Pin-safe: never touches abi.s5, r15, x28, or x18.

module_version 1, 0, 0

import "types.asm" as at

// ---- IEEE-754 Constants ----
_F32_ZERO        = 0x00000000
_F32_HALF        = 0x3F000000
_F32_INV_SQRT2   = 0x3F3504F3
_F32_ONE         = 0x3F800000
_F32_NEG_ONE     = 0xBF800000
_F32_ONE_HALF    = 0x3FC00000
_F32_FOUR_27     = 0x3E17B426
_F32_128         = 0x43000000
_F32_INV_128     = 0x3C000000
_F32_32768       = 0x47000000
_F32_INV_32768   = 0x38000000
_F32_8388608     = 0x4B000000
_F32_INV_8388608 = 0x34000000
_F32_INV_2P32    = 0x2F800000
_F32_ABS_MASK    = 0x7FFFFFFF
_F32_SIGN_BIT    = 0x80000000
_F32_INF_BITS    = 0x7F800000

_F64_2P31        = 0x41E0000000000000
_F64_INV_2P31    = 0x3E00000000000000

_RNG_DEFAULT_SEED = 0x12345678

// ---- Public Contracts ----

// hydro: function sample_bytes(fmt: u32): u32
contract sample_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function format_init(out_fmt: *at.AudioFormat, sample_rate: u32, channels: u32, sample_fmt: u32): i32
contract format_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 80
	stack_net 0
end

// hydro: function to_f32(dst: *f32, src: *const u8, samples: usize, src_fmt: u32): i32
contract to_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function from_f32(dst: *u8, src: *const f32, samples: usize, dst_fmt: u32): i32
contract from_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function convert(desc: *const at.ConvertDesc): i32
contract convert
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 512
	stack_net 0
end

// hydro: function interleave_f32(dst: *f32, planar_ptrs: *const *const f32, frames: u32, channels: u32): i32
contract interleave_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function deinterleave_f32(planar_ptrs: *const *f32, src: *const f32, frames: u32, channels: u32): i32
contract deinterleave_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function matrix_mix_f32(desc: *const at.MatrixDesc): i32
contract matrix_mix_f32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

// hydro: function build_channel_matrix(dst_matrix: *f32, in_ch: u32, out_ch: u32): i32
contract build_channel_matrix
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function meter_f32(src: *const f32, samples: usize, out: *at.MeterResult): i32
contract meter_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function mix_add_f32(dst: *f32, src: *const f32, samples: usize, gain_bits: u32)
contract mix_add_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end

// hydro: function scale_f32(buf: *f32, samples: usize, gain_bits: u32)
contract scale_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end

// hydro: function hard_clip_f32(buf: *f32, samples: usize, limit_bits: u32)
contract hard_clip_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end

// hydro: function soft_clip_f32(buf: *f32, samples: usize)
contract soft_clip_f32
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end

// hydro: function fade_f32(buf: *f32, frames: u32, channels: u32, gains_packed: u64)
contract fade_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function remove_dc_f32(buf: *f32, frames: u32, channels: u32)
contract remove_dc_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function fill_silence(dst: *u8, samples: usize, fmt: u32): i32
contract fill_silence
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// ---- Internal Helper Contracts ----

contract _ulaw_to_i16
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _i16_to_ulaw
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _alaw_to_i16
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _i16_to_alaw
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- ITU-T G.711 Helpers ----

// _ulaw_to_i16(u: u8) -> i16 (sign-extended in i64)
align 16
_ulaw_to_i16:
	do
		let raw @ abi.arg0, mag @ abi.arg1
		let exp @ abi.t0, tmp @ abi.t1
		let res @ abi.ret0

		raw &= 0xFF
		raw ^= 0xFF
		exp = raw
		exp &= 0x70
		exp >>= 4
		mag = raw
		mag &= 0x0F
		mag <<= 3
		mag += 0x84
		while exp ~= 0 do
			mag <<= 1
			exp -= 1
		end
		mag -= 0x84
		tmp = raw
		tmp &= 0x80
		if tmp ~= 0 then
			res = 0
			res -= mag
		else
			res := mag
		end
		ret
	end

// _i16_to_ulaw(pcm: i16) -> u8
align 16
_i16_to_ulaw:
	do
		let pcm @ abi.arg0, sgn @ abi.arg1
		let exp @ abi.arg2, mask @ abi.arg3
		let tmp @ abi.t0, mant @ abi.t1
		let res @ abi.ret0

		pcm = sext16(pcm)
		if pcm <s 0 then
			sgn = 0x80
			tmp = 0
			tmp -= pcm
			pcm = tmp
		else
			sgn = 0
		end
		tmp = 32635
		if pcm >s tmp then
			pcm = tmp
		end
		pcm += 0x84
		exp = 7
		mask = 0x4000
		while exp >u 0 do
			tmp = pcm
			tmp &= mask
			if tmp ~= 0 then
				break
			end
			exp -= 1
			mask >>= 1
		end
		tmp = exp
		tmp += 3
		mant = pcm
		while tmp ~= 0 do
			mant >>= 1
			tmp -= 1
		end
		mant &= 0x0F
		exp <<= 4
		res = sgn
		res |= exp
		res |= mant
		res ^= 0xFF
		res &= 0xFF
		ret
	end

// _alaw_to_i16(a: u8) -> i16 (sign-extended in i64)
align 16
_alaw_to_i16:
	do
		let raw @ abi.arg0, mag @ abi.arg1
		let seg @ abi.t0, tmp @ abi.t1
		let res @ abi.ret0

		raw &= 0xFF
		tmp = 0x55
		raw ^= tmp
		mag = raw
		mag &= 0x0F
		mag <<= 4
		seg = raw
		seg &= 0x70
		seg >>= 4
		if seg == 0 then
			mag += 8
		elseif seg == 1 then
			mag += 0x108
		else
			mag += 0x108
			seg -= 1
			while seg ~= 0 do
				mag <<= 1
				seg -= 1
			end
		end
		tmp = raw
		tmp &= 0x80
		if tmp ~= 0 then
			res := mag
		else
			res = 0
			res -= mag
		end
		ret
	end

// _i16_to_alaw(pcm: i16) -> u8
align 16
_i16_to_alaw:
	do
		let pcm @ abi.arg0, xmask @ abi.arg1
		let seg @ abi.arg2, bit @ abi.arg3
		let tmp @ abi.t0, mant @ abi.t1
		let res @ abi.ret0

		pcm = sext16(pcm)
		if pcm >=s 0 then
			xmask = 0xD5
		else
			xmask = 0x55
			tmp = 0
			tmp -= pcm
			tmp -= 1
			pcm = tmp
		end
		tmp = 32767
		if pcm >s tmp then
			pcm = tmp
		end
		if pcm <u 256 then
			seg = 0
			mant = pcm
			mant >>= 4
			mant &= 0x0F
		else
			seg = 7
			bit = 0x4000
			while seg >u 1 do
				tmp = pcm
				tmp &= bit
				if tmp ~= 0 then
					break
				end
				seg -= 1
				bit >>= 1
			end
			tmp = seg
			tmp += 3
			mant = pcm
			while tmp ~= 0 do
				mant >>= 1
				tmp -= 1
			end
			mant &= 0x0F
		end
		seg <<= 4
		res = seg
		res |= mant
		res ^= xmask
		res &= 0xFF
		ret
	end

// ---- 1. sample_bytes ----

align 16
sample_bytes:
	do
		let fmt @ abi.arg0, res @ abi.ret0, tmp @ abi.t0
		tmp:32 = fmt:32
		match tmp
			when at.SampleFormat.U8, at.SampleFormat.MULAW, at.SampleFormat.ALAW then
				res = 1
			when at.SampleFormat.I16, at.SampleFormat.I16_BE then
				res = 2
			when at.SampleFormat.I24, at.SampleFormat.I24_BE then
				res = 3
			when at.SampleFormat.I32, at.SampleFormat.I32_BE, at.SampleFormat.F32, at.SampleFormat.F32_BE then
				res = 4
			when at.SampleFormat.F64, at.SampleFormat.F64_BE then
				res = 8
			else
				res = 0
		end
		ret
	end

// ---- 2. format_init ----

align 16
format_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_out @ abi.s0, sv_rate @ abi.s1, sv_chan @ abi.s2, sv_fmt @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_out = a0
			sv_rate:32 = a1:32
			sv_chan:32 = a2:32
			sv_fmt:32 = a3:32

			if sv_out == 0 then
				r0 = at.Status.INVALID
			elseif sv_rate == 0 then
				r0 = at.Status.INVALID
			elseif sv_chan == 0 then
				r0 = at.Status.INVALID
			else
				a0 = sv_fmt
				invoke sample_bytes
				if r0 == 0 then
					r0 = at.Status.INVALID
				else
					t0 = sv_chan
					t0 *= r0
					t1 = t0
					t1 >>= 32
					if t1 ~= 0 then
						r0 = at.Status.INVALID
					else
						match sv_chan
							when 1 then
								t1 = at.ChannelMask.MONO
							when 2 then
								t1 = at.ChannelMask.STEREO
							when 4 then
								t1 = at.ChannelMask.QUAD
							when 6 then
								t1 = at.ChannelMask.SURROUND_5_1
							when 8 then
								t1 = at.ChannelMask.SURROUND_7_1
							when 10 then
								movi @t1, at.ChannelMask.ATMOS_5_1_4
							when 12 then
								movi @t1, at.ChannelMask.ATMOS_7_1_4
							else
								t1 = 0
						end
						mem32[sv_out + at.AudioFormat.sample_rate] = sv_rate:32
						mem32[sv_out + at.AudioFormat.channels] = sv_chan:32
						mem32[sv_out + at.AudioFormat.format] = sv_fmt:32
						mem32[sv_out + at.AudioFormat.channel_mask] = t1:32
						mem32[sv_out + at.AudioFormat.frame_bytes] = t0:32
						t1 = 0
						mem32[sv_out + at.AudioFormat._pad] = t1:32
						r0 = at.Status.OK
					end
				end
			end
		end
		ret
	end

// ---- 3. to_f32 ----

align 16
to_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dst @ abi.s0, sv_src @ abi.s1, sv_cnt @ abi.s2, sv_fmt @ abi.s3, sv_aux @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_dst = a0
			sv_src = a1
			sv_cnt = a2
			sv_fmt:32 = a3:32

			if sv_fmt == at.SampleFormat.UNKNOWN then
				r0 = at.Status.INVALID
			else
				a0 = sv_fmt
				invoke sample_bytes
				if r0 == 0 then
					r0 = at.Status.UNSUPPORTED
				elseif sv_cnt == 0 then
					r0 = at.Status.OK
				elseif sv_dst == 0 then
					r0 = at.Status.INVALID
				elseif sv_src == 0 then
					r0 = at.Status.INVALID
				else
					match sv_fmt
						when at.SampleFormat.U8 then
							movi @t1, _F32_INV_128
							if_arch aarch64
								fmov s1, @t1:32
							elseif_arch x86_64
								movd xmm1, @t1:32
							end
							while sv_cnt ~= 0 do
								t0 = mem8[sv_src]
								t0 -= 128
								if_arch aarch64
									scvtf s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									cvtsi2ss xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 1
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I16 then
							movi @t1, _F32_INV_32768
							if_arch aarch64
								fmov s1, @t1:32
							elseif_arch x86_64
								movd xmm1, @t1:32
							end
							while sv_cnt ~= 0 do
								t0 = smem16[sv_src]
								if_arch aarch64
									scvtf s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									cvtsi2ss xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 2
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I16_BE then
							movi @t1, _F32_INV_32768
							if_arch aarch64
								fmov s1, @t1:32
							elseif_arch x86_64
								movd xmm1, @t1:32
							end
							while sv_cnt ~= 0 do
								t0 = mem8[sv_src]
								t0 <<= 8
								t1 = mem8[sv_src + 1]
								t0 |= t1
								t0 = sext16(t0)
								if_arch aarch64
									scvtf s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									cvtsi2ss xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 2
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I24 then
							movi @t1, _F32_INV_8388608
							if_arch aarch64
								fmov s1, @t1:32
							elseif_arch x86_64
								movd xmm1, @t1:32
							end
							while sv_cnt ~= 0 do
								t0 = mem8[sv_src]
								t1 = mem8[sv_src + 1]
								t1 <<= 8
								t0 |= t1
								t1 = mem8[sv_src + 2]
								t1 <<= 16
								t0 |= t1
								t0 <<= 40
								t0 >>>= 40
								if_arch aarch64
									scvtf s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									cvtsi2ss xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 3
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I24_BE then
							movi @t1, _F32_INV_8388608
							if_arch aarch64
								fmov s1, @t1:32
							elseif_arch x86_64
								movd xmm1, @t1:32
							end
							while sv_cnt ~= 0 do
								t0 = mem8[sv_src]
								t0 <<= 16
								t1 = mem8[sv_src + 1]
								t1 <<= 8
								t0 |= t1
								t1 = mem8[sv_src + 2]
								t0 |= t1
								t0 <<= 40
								t0 >>>= 40
								if_arch aarch64
									scvtf s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									cvtsi2ss xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 3
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I32 then
							movi @t1, _F64_INV_2P31
							if_arch aarch64
								fmov d1, @t1
							elseif_arch x86_64
								movq xmm1, @t1
							end
							while sv_cnt ~= 0 do
								t0 = smem32[sv_src]
								if_arch aarch64
									scvtf d0, @t0
									fmul d0, d0, d1
									fcvt s0, d0
									fmov @t0:32, s0
								elseif_arch x86_64
									cvtsi2sd xmm0, @t0
									mulsd xmm0, xmm1
									cvtsd2ss xmm0, xmm0
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I32_BE then
							movi @t1, _F64_INV_2P31
							if_arch aarch64
								fmov d1, @t1
							elseif_arch x86_64
								movq xmm1, @t1
							end
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								if_arch aarch64
									rev @t0:32, @t0:32
								elseif_arch x86_64
									bswap @t0:32
								end
								t0 = sext32(t0)
								if_arch aarch64
									scvtf d0, @t0
									fmul d0, d0, d1
									fcvt s0, d0
									fmov @t0:32, s0
								elseif_arch x86_64
									cvtsi2sd xmm0, @t0
									mulsd xmm0, xmm1
									cvtsd2ss xmm0, xmm0
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F32 then
							movi @sv_aux, _F32_INF_BITS
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_aux then
									t0 = 0
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F32_BE then
							movi @sv_aux, _F32_INF_BITS
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								if_arch aarch64
									rev @t0:32, @t0:32
								elseif_arch x86_64
									bswap @t0:32
								end
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_aux then
									t0 = 0
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F64 then
							movi @sv_aux, _F32_INF_BITS
							while sv_cnt ~= 0 do
								t0 = mem64[sv_src]
								if_arch aarch64
									fmov d0, @t0
									fcvt s0, d0
									fmov @t0:32, s0
								elseif_arch x86_64
									movq xmm0, @t0
									cvtsd2ss xmm0, xmm0
									movd @t0:32, xmm0
								end
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_aux then
									t0 = 0
								end
								mem32[sv_dst] = t0:32
								sv_src += 8
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F64_BE then
							movi @sv_aux, _F32_INF_BITS
							while sv_cnt ~= 0 do
								t0 = mem64[sv_src]
								if_arch aarch64
									rev @t0, @t0
									fmov d0, @t0
									fcvt s0, d0
									fmov @t0:32, s0
								elseif_arch x86_64
									bswap @t0
									movq xmm0, @t0
									cvtsd2ss xmm0, xmm0
									movd @t0:32, xmm0
								end
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_aux then
									t0 = 0
								end
								mem32[sv_dst] = t0:32
								sv_src += 8
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.MULAW then
							movi @sv_aux, _F32_INV_32768
							while sv_cnt ~= 0 do
								a0 = mem8[sv_src]
								invoke _ulaw_to_i16
								t0 := r0
								if_arch aarch64
									fmov s1, @sv_aux:32
									scvtf s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									movd xmm1, @sv_aux:32
									cvtsi2ss xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 1
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.ALAW then
							movi @sv_aux, _F32_INV_32768
							while sv_cnt ~= 0 do
								a0 = mem8[sv_src]
								invoke _alaw_to_i16
								t0 := r0
								if_arch aarch64
									fmov s1, @sv_aux:32
									scvtf s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									movd xmm1, @sv_aux:32
									cvtsi2ss xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_dst] = t0:32
								sv_src += 1
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						else
							r0 = at.Status.UNSUPPORTED
					end
				end
			end
		end
		ret
	end

// ---- 4. from_f32 ----

align 16
from_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dst @ abi.s0, sv_src @ abi.s1, sv_cnt @ abi.s2, sv_fmt @ abi.s3, sv_inf @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_dst = a0
			sv_src = a1
			sv_cnt = a2
			sv_fmt:32 = a3:32
			movi @sv_inf, _F32_INF_BITS

			if sv_fmt == at.SampleFormat.UNKNOWN then
				r0 = at.Status.INVALID
			else
				a0 = sv_fmt
				invoke sample_bytes
				if r0 == 0 then
					r0 = at.Status.UNSUPPORTED
				elseif sv_cnt == 0 then
					r0 = at.Status.OK
				elseif sv_dst == 0 then
					r0 = at.Status.INVALID
				elseif sv_src == 0 then
					r0 = at.Status.INVALID
				else
					// Load [-1.0, +1.0] into s1/s2 (or xmm1/xmm2) for integer paths
					movi @t0, _F32_NEG_ONE
					movi @t1, _F32_ONE
					if_arch aarch64
						fmov s1, @t0:32
						fmov s2, @t1:32
					elseif_arch x86_64
						movd xmm1, @t0:32
						movd xmm2, @t1:32
					end

					match sv_fmt
						when at.SampleFormat.U8 then
							movi @t0, _F32_128
							if_arch aarch64
								fmov s3, @t0:32
							elseif_arch x86_64
								movd xmm3, @t0:32
							end
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fmul s0, s0, s3
									fadd s0, s0, s3
									fcvtns @t0, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									mulss xmm0, xmm3
									addss xmm0, xmm3
									cvtss2si @t0, xmm0
								end
								if t0 <s 0 then
									t0 = 0
								elseif t0 >s 255 then
									t0 = 255
								end
								mem8[sv_dst] = t0
								sv_src += 4
								sv_dst += 1
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I16 then
							movi @t0, _F32_32768
							if_arch aarch64
								fmov s3, @t0:32
							elseif_arch x86_64
								movd xmm3, @t0:32
							end
							a2 = 32767
							a3 = -32768
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fmul s0, s0, s3
									fcvtns @t0, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									mulss xmm0, xmm3
									cvtss2si @t0, xmm0
								end
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								mem16[sv_dst] = t0
								sv_src += 4
								sv_dst += 2
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I16_BE then
							movi @t0, _F32_32768
							if_arch aarch64
								fmov s3, @t0:32
							elseif_arch x86_64
								movd xmm3, @t0:32
							end
							a2 = 32767
							a3 = -32768
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fmul s0, s0, s3
									fcvtns @t0, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									mulss xmm0, xmm3
									cvtss2si @t0, xmm0
								end
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								t1 = t0
								t1 >>= 8
								mem8[sv_dst] = t1
								mem8[sv_dst + 1] = t0
								sv_src += 4
								sv_dst += 2
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I24 then
							movi @t0, _F32_8388608
							if_arch aarch64
								fmov s3, @t0:32
							elseif_arch x86_64
								movd xmm3, @t0:32
							end
							movi @a2, 8388607
							movi @a3, -8388608
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fmul s0, s0, s3
									fcvtns @t0, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									mulss xmm0, xmm3
									cvtss2si @t0, xmm0
								end
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								mem8[sv_dst] = t0
								t1 = t0
								t1 >>= 8
								mem8[sv_dst + 1] = t1
								t1 = t0
								t1 >>= 16
								mem8[sv_dst + 2] = t1
								sv_src += 4
								sv_dst += 3
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I24_BE then
							movi @t0, _F32_8388608
							if_arch aarch64
								fmov s3, @t0:32
							elseif_arch x86_64
								movd xmm3, @t0:32
							end
							movi @a2, 8388607
							movi @a3, -8388608
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fmul s0, s0, s3
									fcvtns @t0, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									mulss xmm0, xmm3
									cvtss2si @t0, xmm0
								end
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								t1 = t0
								t1 >>= 16
								mem8[sv_dst] = t1
								t1 = t0
								t1 >>= 8
								mem8[sv_dst + 1] = t1
								mem8[sv_dst + 2] = t0
								sv_src += 4
								sv_dst += 3
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I32 then
							movi @t0, _F64_2P31
							if_arch aarch64
								fmov d3, @t0
							elseif_arch x86_64
								movq xmm3, @t0
							end
							movi @a2, 2147483647
							movi @a3, -2147483648
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fcvt d0, s0
									fmul d0, d0, d3
									fcvtns @t0, d0
								elseif_arch x86_64
									movd xmm0, @t0:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									cvtss2sd xmm0, xmm0
									mulsd xmm0, xmm3
									cvtsd2si @t0, xmm0
								end
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.I32_BE then
							movi @t0, _F64_2P31
							if_arch aarch64
								fmov d3, @t0
							elseif_arch x86_64
								movq xmm3, @t0
							end
							movi @a2, 2147483647
							movi @a3, -2147483648
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fcvt d0, s0
									fmul d0, d0, d3
									fcvtns @t0, d0
								elseif_arch x86_64
									movd xmm0, @t0:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									cvtss2sd xmm0, xmm0
									mulsd xmm0, xmm3
									cvtsd2si @t0, xmm0
								end
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								if_arch aarch64
									rev @t0:32, @t0:32
								elseif_arch x86_64
									bswap @t0:32
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F32 then
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F32_BE then
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									rev @t0:32, @t0:32
								elseif_arch x86_64
									bswap @t0:32
								end
								mem32[sv_dst] = t0:32
								sv_src += 4
								sv_dst += 4
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F64 then
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fcvt d0, s0
									fmov @t0, d0
								elseif_arch x86_64
									movd xmm0, @t0:32
									cvtss2sd xmm0, xmm0
									movq @t0, xmm0
								end
								mem64[sv_dst] = t0
								sv_src += 4
								sv_dst += 8
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.F64_BE then
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								if_arch aarch64
									fmov s0, @t0:32
									fcvt d0, s0
									fmov @t0, d0
									rev @t0, @t0
								elseif_arch x86_64
									movd xmm0, @t0:32
									cvtss2sd xmm0, xmm0
									movq @t0, xmm0
									bswap @t0
								end
								mem64[sv_dst] = t0
								sv_src += 4
								sv_dst += 8
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.MULAW then
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								movi @t1, _F32_NEG_ONE
								movi @a1, _F32_ONE
								movi @a2, _F32_32768
								if_arch aarch64
									fmov s0, @t0:32
									fmov s1, @t1:32
									fmov s2, @a1:32
									fmov s3, @a2:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fmul s0, s0, s3
									fcvtns @t0, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									movd xmm1, @t1:32
									movd xmm2, @a1:32
									movd xmm3, @a2:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									mulss xmm0, xmm3
									cvtss2si @t0, xmm0
								end
								a2 = 32767
								a3 = -32768
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								a0 = t0
								invoke _i16_to_ulaw
								mem8[sv_dst] = r0
								sv_src += 4
								sv_dst += 1
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						when at.SampleFormat.ALAW then
							while sv_cnt ~= 0 do
								t0 = mem32[sv_src]
								t1 = t0
								t1 &= _F32_ABS_MASK
								if t1 >u sv_inf then
									t0 = 0
								end
								movi @t1, _F32_NEG_ONE
								movi @a1, _F32_ONE
								movi @a2, _F32_32768
								if_arch aarch64
									fmov s0, @t0:32
									fmov s1, @t1:32
									fmov s2, @a1:32
									fmov s3, @a2:32
									fmax s0, s0, s1
									fmin s0, s0, s2
									fmul s0, s0, s3
									fcvtns @t0, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									movd xmm1, @t1:32
									movd xmm2, @a1:32
									movd xmm3, @a2:32
									maxss xmm0, xmm1
									minss xmm0, xmm2
									mulss xmm0, xmm3
									cvtss2si @t0, xmm0
								end
								a2 = 32767
								a3 = -32768
								if t0 >s a2 then
									t0 = a2
								elseif t0 <s a3 then
									t0 = a3
								end
								a0 = t0
								invoke _i16_to_alaw
								mem8[sv_dst] = r0
								sv_src += 4
								sv_dst += 1
								sv_cnt -= 1
							end
							r0 = at.Status.OK

						else
							r0 = at.Status.UNSUPPORTED
					end
				end
			end
		end
		ret
	end

// ---- 5. convert ----

align 16
convert:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_src @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_rng @ abi.s3, sv_lsb @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stage: u8[256], src_fmt: u64, dst_fmt: u64, sb_src: u64, sb_dst: u64, rng_ptr: u64, dither_on: u64, chunk: u64, back_dir: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
			else
				sv_src = mem64[a0 + at.ConvertDesc.src]
				sv_dst = mem64[a0 + at.ConvertDesc.dst]
				sv_rem = mem64[a0 + at.ConvertDesc.samples]
				t0 = mem32[a0 + at.ConvertDesc.src_fmt]
				mem64[stack + frame.src_fmt] = t0
				t0 = mem32[a0 + at.ConvertDesc.dst_fmt]
				mem64[stack + frame.dst_fmt] = t0
				t0 = mem32[a0 + at.ConvertDesc.dither]
				mem64[stack + frame.dither_on] = t0
				t0 = mem64[a0 + at.ConvertDesc.rng_state]
				mem64[stack + frame.rng_ptr] = t0

				// Validate src_fmt and dst_fmt
				a0 = mem64[stack + frame.src_fmt]
				if a0 == at.SampleFormat.UNKNOWN then
					r0 = at.Status.INVALID
				else
					invoke sample_bytes
					if r0 == 0 then
						r0 = at.Status.UNSUPPORTED
					else
						mem64[stack + frame.sb_src] = r0
						a0 = mem64[stack + frame.dst_fmt]
						if a0 == at.SampleFormat.UNKNOWN then
							r0 = at.Status.INVALID
						else
							invoke sample_bytes
							if r0 == 0 then
								r0 = at.Status.UNSUPPORTED
							else
								mem64[stack + frame.sb_dst] = r0
								if sv_rem == 0 then
									r0 = at.Status.OK
								elseif sv_src == 0 then
									r0 = at.Status.INVALID
								elseif sv_dst == 0 then
									r0 = at.Status.INVALID
								else
									t0 = mem64[stack + frame.src_fmt]
									t1 = mem64[stack + frame.dst_fmt]
									a2 = mem64[stack + frame.dither_on]

									// Fast path: same format and no dither -> overlap-safe byte copy
									if t0 == t1 then
										if a2 == 0 then
											if sv_src ~= sv_dst then
												t0 = mem64[stack + frame.sb_src]
												t0 *= sv_rem
												t1 = sv_src
												t1 += t0
												if sv_dst >u sv_src then
													if sv_dst <u t1 then
														// Backward copy for overlapping dst > src
														while t0 ~= 0 do
															t0 -= 1
															a0 = sv_src
															a0 += t0
															a1 = mem8[a0]
															a0 = sv_dst
															a0 += t0
															mem8[a0] = a1
														end
														t0 = 0
													end
												end
												while t0 ~= 0 do
													a1 = mem8[sv_src]
													mem8[sv_dst] = a1
													sv_src += 1
													sv_dst += 1
													t0 -= 1
												end
											end
											r0 = at.Status.OK
											sv_rem = 0
										end
									end

									if sv_rem ~= 0 then
										// Overlap check: support in-place widening (backward chunks) & narrowing (forward chunks);
										// reject crossed partial overlap that would corrupt unread source samples.
										t0 = 0
										mem64[stack + frame.back_dir] = t0
										t0 = mem64[stack + frame.sb_src]
										t0 *= sv_rem
										a0 = sv_src
										a0 += t0 // src_end
										t1 = mem64[stack + frame.sb_dst]
										t1 *= sv_rem
										a1 = sv_dst
										a1 += t1 // dst_end
										if sv_dst <u a0 then
											if sv_src <u a1 then
												// Ranges overlap
												t0 = mem64[stack + frame.sb_src]
												t1 = mem64[stack + frame.sb_dst]
												if sv_dst == sv_src then
													if t1 >u t0 then
														a2 = 1
														mem64[stack + frame.back_dir] = a2
														sv_src = a0
														sv_dst = a1
													end
													r0 = at.Status.OK
												elseif sv_dst >u sv_src then
													if t1 >=u t0 then
														a2 = 1
														mem64[stack + frame.back_dir] = a2
														sv_src = a0
														sv_dst = a1
														r0 = at.Status.OK
													else
														r0 = at.Status.INVALID
														sv_rem = 0
													end
												else
													if t1 >u t0 then
														r0 = at.Status.INVALID
														sv_rem = 0
													else
														r0 = at.Status.OK
													end
												end
											else
												r0 = at.Status.OK
											end
										else
											r0 = at.Status.OK
										end
									end

									if sv_rem ~= 0 then
										// Determine TPDF dither scale (0 if disabled or non-dithered format)
										sv_lsb = 0
										t0 = mem64[stack + frame.dither_on]
										if t0 ~= 0 then
											t1 = mem64[stack + frame.dst_fmt]
											match t1
												when at.SampleFormat.U8 then
													movi @sv_lsb, _F32_INV_128
												when at.SampleFormat.I16 then
													movi @sv_lsb, _F32_INV_32768
												when at.SampleFormat.I16_BE then
													movi @sv_lsb, _F32_INV_32768
												when at.SampleFormat.I24 then
													movi @sv_lsb, _F32_INV_8388608
												when at.SampleFormat.I24_BE then
													movi @sv_lsb, _F32_INV_8388608
												else
													sv_lsb = 0
											end
										end

										// Seed local xorshift32 state
										sv_rng = 0
										if sv_lsb ~= 0 then
											t0 = mem64[stack + frame.rng_ptr]
											if t0 ~= 0 then
												sv_rng = mem32[t0]
											end
											if sv_rng == 0 then
												movi @sv_rng, _RNG_DEFAULT_SEED
											end
										end

										// Stream in 64-sample stack staging chunks (forward or backward for overlap safety)
										r0 = at.Status.OK
										while sv_rem ~= 0 do
											a2 = sv_rem
											if a2 >u 64 then
												a2 = 64
											end
											mem64[stack + frame.chunk] = a2

											t0 = mem64[stack + frame.back_dir]
											if t0 ~= 0 then
												t0 = mem64[stack + frame.sb_src]
												t0 *= a2
												sv_src -= t0
												t1 = mem64[stack + frame.sb_dst]
												t1 *= a2
												sv_dst -= t1
											end

											addr_stack @a0, frame.stage
											a1 = sv_src
											a3 = mem64[stack + frame.src_fmt]
											invoke to_f32
											if r0 ~= at.Status.OK then
												break
											end

											// Apply TPDF dither: sample += ((i64(r1) - i64(r2)) * 2^-32) * lsb
											if sv_lsb ~= 0 then
												addr_stack @a0, frame.stage
												a1 = mem64[stack + frame.chunk]
												movi @t1, _F32_INV_2P32
												if_arch aarch64
													fmov s1, @t1:32
													fmov s2, @sv_lsb:32
													fmul s1, s1, s2
												elseif_arch x86_64
													movd xmm1, @t1:32
													movd xmm2, @sv_lsb:32
													mulss xmm1, xmm2
												end
												while a1 ~= 0 do
													// r1 = xorshift32(sv_rng)
													t0 = sv_rng
													t0 <<= 13
													sv_rng ^= t0
													sv_rng:32 = sv_rng:32
													t0 = sv_rng
													t0 >>= 17
													sv_rng ^= t0
													t0 = sv_rng
													t0 <<= 5
													sv_rng ^= t0
													sv_rng:32 = sv_rng:32
													a2 = sv_rng

													// r2 = xorshift32(sv_rng)
													t0 = sv_rng
													t0 <<= 13
													sv_rng ^= t0
													sv_rng:32 = sv_rng:32
													t0 = sv_rng
													t0 >>= 17
													sv_rng ^= t0
													t0 = sv_rng
													t0 <<= 5
													sv_rng ^= t0
													sv_rng:32 = sv_rng:32
													a3 = sv_rng

													a2 -= a3
													t0 = mem32[a0]
													if_arch aarch64
														scvtf s0, @a2
														fmul s0, s0, s1
														fmov s2, @t0:32
														fadd s2, s2, s0
														fmov @t0:32, s2
													elseif_arch x86_64
														cvtsi2ss xmm0, @a2
														mulss xmm0, xmm1
														movd xmm2, @t0:32
														addss xmm2, xmm0
														movd @t0:32, xmm2
													end
													mem32[a0] = t0:32
													a0 += 4
													a1 -= 1
												end
											end

											a0 = sv_dst
											addr_stack @a1, frame.stage
											a2 = mem64[stack + frame.chunk]
											a3 = mem64[stack + frame.dst_fmt]
											invoke from_f32
											if r0 ~= at.Status.OK then
												break
											end

											a2 = mem64[stack + frame.chunk]
											t0 = mem64[stack + frame.back_dir]
											if t0 == 0 then
												t0 = mem64[stack + frame.sb_src]
												t0 *= a2
												sv_src += t0
												t1 = mem64[stack + frame.sb_dst]
												t1 *= a2
												sv_dst += t1
											end
											sv_rem -= a2
										end

										if sv_lsb ~= 0 then
											t0 = mem64[stack + frame.rng_ptr]
											if t0 ~= 0 then
												mem32[t0] = sv_rng:32
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- 6. interleave_f32 ----

align 16
interleave_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_dst @ abi.s0, sv_ptrs @ abi.s1, sv_frames @ abi.s2, sv_chans @ abi.s3, sv_stride @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_dst = a0
			sv_ptrs = a1
			sv_frames:32 = a2:32
			sv_chans:32 = a3:32

			if sv_chans == 0 then
				r0 = at.Status.INVALID
			elseif sv_frames == 0 then
				r0 = at.Status.OK
			elseif sv_dst == 0 then
				r0 = at.Status.INVALID
			elseif sv_ptrs == 0 then
				r0 = at.Status.INVALID
			else
				sv_stride = sv_chans
				sv_stride <<= 2
				// Pre-validate all channel pointers before mutating dst
				a0 = 0
				while a0 <u sv_chans do
					t0 = a0
					t0 <<= 3
					t0 += sv_ptrs
					a1 = mem64[t0]
					if a1 == 0 then
						break
					end
					a0 += 1
				end
				if a0 ~= sv_chans then
					r0 = at.Status.INVALID
				else
					a0 = 0
					while a0 <u sv_chans do
						t0 = a0
						t0 <<= 3
						t0 += sv_ptrs
						a1 = mem64[t0]
						t0 = a0
						t0 <<= 2
						a2 = sv_dst
						a2 += t0
						a3 = sv_frames
						while a3 ~= 0 do
							t1 = mem32[a1]
							mem32[a2] = t1:32
							a1 += 4
							a2 += sv_stride
							a3 -= 1
						end
						a0 += 1
					end
					r0 = at.Status.OK
				end
			end
		end
		ret
	end

// ---- 7. deinterleave_f32 ----

align 16
deinterleave_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_ptrs @ abi.s0, sv_src @ abi.s1, sv_frames @ abi.s2, sv_chans @ abi.s3, sv_stride @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_ptrs = a0
			sv_src = a1
			sv_frames:32 = a2:32
			sv_chans:32 = a3:32

			if sv_chans == 0 then
				r0 = at.Status.INVALID
			elseif sv_frames == 0 then
				r0 = at.Status.OK
			elseif sv_ptrs == 0 then
				r0 = at.Status.INVALID
			elseif sv_src == 0 then
				r0 = at.Status.INVALID
			else
				sv_stride = sv_chans
				sv_stride <<= 2
				// Pre-validate all channel pointers before mutating any planar dst
				a0 = 0
				while a0 <u sv_chans do
					t0 = a0
					t0 <<= 3
					t0 += sv_ptrs
					a1 = mem64[t0]
					if a1 == 0 then
						break
					end
					a0 += 1
				end
				if a0 ~= sv_chans then
					r0 = at.Status.INVALID
				else
					a0 = 0
					while a0 <u sv_chans do
						t0 = a0
						t0 <<= 3
						t0 += sv_ptrs
						a1 = mem64[t0]
						t0 = a0
						t0 <<= 2
						a2 = sv_src
						a2 += t0
						a3 = sv_frames
						while a3 ~= 0 do
							t1 = mem32[a2]
							mem32[a1] = t1:32
							a1 += 4
							a2 += sv_stride
							a3 -= 1
						end
						a0 += 1
					end
					r0 = at.Status.OK
				end
			end
		end
		ret
	end

// ---- 8. matrix_mix_f32 ----

align 16
matrix_mix_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_src @ abi.s0, sv_dst @ abi.s1, sv_mat @ abi.s2, sv_inch @ abi.s3, sv_outch @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rem_frames: u64, in_bytes: u64, out_bytes: u64, oc: u64), align 16
			if a0 == 0 then
				r0 = at.Status.INVALID
			else
				sv_src = mem64[a0 + at.MatrixDesc.src]
				sv_dst = mem64[a0 + at.MatrixDesc.dst]
				sv_mat = mem64[a0 + at.MatrixDesc.matrix]
				t0 = mem32[a0 + at.MatrixDesc.frames]
				mem64[stack + frame.rem_frames] = t0
				sv_inch = mem32[a0 + at.MatrixDesc.in_ch]
				sv_outch = mem32[a0 + at.MatrixDesc.out_ch]

				if sv_inch == 0 then
					r0 = at.Status.INVALID
				elseif sv_outch == 0 then
					r0 = at.Status.INVALID
				elseif t0 == 0 then
					r0 = at.Status.OK
				elseif sv_src == 0 then
					r0 = at.Status.INVALID
				elseif sv_dst == 0 then
					r0 = at.Status.INVALID
				elseif sv_mat == 0 then
					r0 = at.Status.INVALID
				elseif sv_src == sv_dst then
					r0 = at.Status.INVALID
				else
					t0 = sv_inch
					t0 <<= 2
					mem64[stack + frame.in_bytes] = t0
					t0 = sv_outch
					t0 <<= 2
					mem64[stack + frame.out_bytes] = t0
					// Reject overlapping src and dst ranges
					a0 = mem64[stack + frame.rem_frames]
					t1 = mem64[stack + frame.in_bytes]
					t1 *= a0
					t1 += sv_src
					a1 = t0
					a1 *= a0
					a1 += sv_dst
					if sv_src <u a1 then
						if sv_dst <u t1 then
							r0 = at.Status.INVALID
							t0 = 0
							mem64[stack + frame.rem_frames] = t0
						else
							r0 = at.Status.OK
						end
					else
						r0 = at.Status.OK
					end

					t0 = mem64[stack + frame.rem_frames]
					while t0 ~= 0 do
						t0 -= 1
						mem64[stack + frame.rem_frames] = t0

						a0 = 0
						a1 = sv_mat
						a2 = sv_dst
						while a0 <u sv_outch do
							if_arch aarch64
								fmov s0, wzr
							elseif_arch x86_64
								xorps xmm0, xmm0
							end
							a3 = 0
							t0 = sv_src
							while a3 <u sv_inch do
								t1 = mem32[a1]
								if_arch aarch64
									fmov s1, @t1:32
									ldr s2, [@t0]
									fmul s1, s1, s2
									fadd s0, s0, s1
								elseif_arch x86_64
									movd xmm1, @t1:32
									movss xmm2, dword [@t0]
									mulss xmm1, xmm2
									addss xmm0, xmm1
								end
								a1 += 4
								t0 += 4
								a3 += 1
							end
							if_arch aarch64
								fmov @t1:32, s0
							elseif_arch x86_64
								movd @t1:32, xmm0
							end
							mem32[a2] = t1:32
							a2 += 4
							a0 += 1
						end

						t0 = mem64[stack + frame.in_bytes]
						sv_src += t0
						t0 = mem64[stack + frame.out_bytes]
						sv_dst += t0
						t0 = mem64[stack + frame.rem_frames]
					end
					r0 = at.Status.OK
				end
			end
		end
		ret
	end

// ---- 9. build_channel_matrix ----

align 16
build_channel_matrix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_mat @ abi.s0, sv_in @ abi.s1, sv_out @ abi.s2

		frame save abi.s0, abi.s1, abi.s2, align 16
			sv_mat = a0
			sv_in:32 = a1:32
			sv_out:32 = a2:32

			if sv_mat == 0 then
				r0 = at.Status.INVALID
			elseif sv_in == 0 then
				r0 = at.Status.INVALID
			elseif sv_out == 0 then
				r0 = at.Status.INVALID
			else
				// Zero-fill entire out_ch * in_ch matrix
				t0 = sv_out
				t0 *= sv_in
				a0 = sv_mat
				t1 = 0
				while t0 ~= 0 do
					mem32[a0] = t1:32
					a0 += 4
					t0 -= 1
				end

				movi @t1, _F32_ONE
				if sv_in == sv_out then
					// Identity matrix
					a0 = 0
					while a0 <u sv_in do
						t0 = a0
						t0 *= sv_in
						t0 += a0
						t0 <<= 2
						t0 += sv_mat
						mem32[t0] = t1:32
						a0 += 1
					end
				elseif sv_in == 1 then
					// Mono -> N: duplicate 1.0 to all output channels
					a0 = 0
					while a0 <u sv_out do
						t0 = a0
						t0 <<= 2
						t0 += sv_mat
						mem32[t0] = t1:32
						a0 += 1
					end
				elseif sv_out == 1 then
					// N -> Mono: equal average 1.0 / in_ch (2->1 is exact 0.5)
					if_arch aarch64
						fmov s0, @t1:32
						ucvtf s1, @sv_in
						fdiv s0, s0, s1
						fmov @t1:32, s0
					elseif_arch x86_64
						movd xmm0, @t1:32
						cvtsi2ss xmm1, @sv_in
						divss xmm0, xmm1
						movd @t1:32, xmm0
					end
					a0 = 0
					while a0 <u sv_in do
						t0 = a0
						t0 <<= 2
						t0 += sv_mat
						mem32[t0] = t1:32
						a0 += 1
					end
				elseif sv_out == 2 then
					if sv_in == 6 then
						// 5.1 -> Stereo (ITU-R BS.775): FL,FR,FC,LFE,BL,BR
						movi @t0, _F32_INV_SQRT2
						// Row 0 (L): FL=1, FC=0.7071, BL=0.7071
						mem32[sv_mat + 0] = t1:32
						mem32[sv_mat + 8] = t0:32
						mem32[sv_mat + 16] = t0:32
						// Row 1 (R): offset 24 -> FR=1, FC=0.7071, BR=0.7071
						mem32[sv_mat + 28] = t1:32
						mem32[sv_mat + 32] = t0:32
						mem32[sv_mat + 44] = t0:32
					elseif sv_in == 8 then
						// 7.1 -> Stereo: FL,FR,FC,LFE,BL,BR,SL,SR
						movi @t0, _F32_INV_SQRT2
						// Row 0 (L): FL=1, FC=0.7071, BL=0.7071, SL=0.7071
						mem32[sv_mat + 0] = t1:32
						mem32[sv_mat + 8] = t0:32
						mem32[sv_mat + 16] = t0:32
						mem32[sv_mat + 24] = t0:32
						// Row 1 (R): offset 32 -> FR=1, FC=0.7071, BR=0.7071, SR=0.7071
						mem32[sv_mat + 36] = t1:32
						mem32[sv_mat + 40] = t0:32
						mem32[sv_mat + 52] = t0:32
						mem32[sv_mat + 60] = t0:32
					else
						// General N -> 2 fallback: identity for min(in, out)
						a0 = 0
						while a0 <u 2 do
							if a0 >=u sv_in then
								break
							end
							t0 = a0
							t0 *= sv_in
							t0 += a0
							t0 <<= 2
							t0 += sv_mat
							mem32[t0] = t1:32
							a0 += 1
						end
					end
				else
					// General fallback (includes 2->6, 2->8): identity for min(in_ch, out_ch)
					a1 = sv_in
					if sv_out <u a1 then
						a1 = sv_out
					end
					a0 = 0
					while a0 <u a1 do
						t0 = a0
						t0 *= sv_in
						t0 += a0
						t0 <<= 2
						t0 += sv_mat
						mem32[t0] = t1:32
						a0 += 1
					end
				end
				r0 = at.Status.OK
			end
		end
		ret
	end

// ---- 10. meter_f32 ----

align 16
meter_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_src @ abi.s0, sv_cnt @ abi.s1, sv_out @ abi.s2, sv_peak @ abi.s3, sv_clip @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_src = a0
			sv_cnt = a1
			sv_out = a2

			if sv_out == 0 then
				r0 = at.Status.INVALID
			elseif sv_cnt == 0 then
				t0 = 0
				mem32[sv_out + at.MeterResult.peak_f32] = t0:32
				mem32[sv_out + at.MeterResult.rms_f32] = t0:32
				mem32[sv_out + at.MeterResult.clipped_samples] = t0:32
				mem32[sv_out + at.MeterResult._pad] = t0:32
				r0 = at.Status.OK
			elseif sv_src == 0 then
				r0 = at.Status.INVALID
			else
				sv_peak = 0
				sv_clip = 0
				movi @a0, _F32_INF_BITS
				movi @a1, _F32_ONE
				a2 = sv_cnt

				if_arch aarch64
					fmov d0, xzr
				elseif_arch x86_64
					xorpd xmm0, xmm0
				end

				while a2 ~= 0 do
					t0 = mem32[sv_src]
					t1 = t0
					t1 &= _F32_ABS_MASK
					if t1 >=u a0 then
						// Inf or NaN -> clipped
						sv_clip += 1
						if t1 == a0 then
							if t1 >u sv_peak then
								sv_peak = t1
							end
							// Propagate +Inf into sum_sq so rms_f32 is +Inf
							if_arch aarch64
								fmov s1, @t1:32
								fcvt d1, s1
								fadd d0, d0, d1
							elseif_arch x86_64
								movd xmm1, @t1:32
								cvtss2sd xmm1, xmm1
								addsd xmm0, xmm1
							end
						end
					else
						if t1 >u sv_peak then
							sv_peak = t1
						end
						if t1 >=u a1 then
							sv_clip += 1
						end
						if_arch aarch64
							fmov s1, @t0:32
							fcvt d1, s1
							fmul d1, d1, d1
							fadd d0, d0, d1
						elseif_arch x86_64
							movd xmm1, @t0:32
							cvtss2sd xmm1, xmm1
							mulsd xmm1, xmm1
							addsd xmm0, xmm1
						end
					end
					sv_src += 4
					a2 -= 1
				end

				// rms = f32(sqrt(sum_sq / f64(sv_cnt)))
				if_arch aarch64
					ucvtf d1, @sv_cnt
					fdiv d0, d0, d1
					fsqrt d0, d0
					fcvt s0, d0
					fmov @t0:32, s0
				elseif_arch x86_64
					test @sv_cnt, @sv_cnt
					js .cnt_hi
					cvtsi2sd xmm1, @sv_cnt
					jmp .cnt_ready
					.cnt_hi:
					mov @t0, @sv_cnt
					mov @t1, @sv_cnt
					shr @t0, 1
					and @t1, 1
					or @t0, @t1
					cvtsi2sd xmm1, @t0
					addsd xmm1, xmm1
					.cnt_ready:
					divsd xmm0, xmm1
					sqrtsd xmm0, xmm0
					cvtsd2ss xmm0, xmm0
					movd @t0:32, xmm0
				end

				mem32[sv_out + at.MeterResult.peak_f32] = sv_peak:32
				mem32[sv_out + at.MeterResult.rms_f32] = t0:32
				mem32[sv_out + at.MeterResult.clipped_samples] = sv_clip:32
				t1 = 0
				mem32[sv_out + at.MeterResult._pad] = t1:32
				r0 = at.Status.OK
			end
		end
		ret
	end

// ---- 11. mix_add_f32 ----

align 16
mix_add_f32:
	do
		let dst @ abi.arg0, src @ abi.arg1, cnt @ abi.arg2, gain @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if dst ~= 0 then
			if src ~= 0 then
				if cnt ~= 0 then
					if_arch aarch64
						fmov s2, @gain:32
					elseif_arch x86_64
						movd xmm2, @gain:32
					end
					while cnt ~= 0 do
						t0 = mem32[dst]
						t1 = mem32[src]
						if_arch aarch64
							fmov s0, @t0:32
							fmov s1, @t1:32
							fmul s1, s1, s2
							fadd s0, s0, s1
							fmov @t0:32, s0
						elseif_arch x86_64
							movd xmm0, @t0:32
							movd xmm1, @t1:32
							mulss xmm1, xmm2
							addss xmm0, xmm1
							movd @t0:32, xmm0
						end
						mem32[dst] = t0:32
						dst += 4
						src += 4
						cnt -= 1
					end
				end
			end
		end
		ret
	end

// ---- 12. scale_f32 ----

align 16
scale_f32:
	do
		let buf @ abi.arg0, cnt @ abi.arg1, gain @ abi.arg2
		let t0 @ abi.t0

		if buf ~= 0 then
			if cnt ~= 0 then
				if_arch aarch64
					fmov s1, @gain:32
				elseif_arch x86_64
					movd xmm1, @gain:32
				end
				while cnt ~= 0 do
					t0 = mem32[buf]
					if_arch aarch64
						fmov s0, @t0:32
						fmul s0, s0, s1
						fmov @t0:32, s0
					elseif_arch x86_64
						movd xmm0, @t0:32
						mulss xmm0, xmm1
						movd @t0:32, xmm0
					end
					mem32[buf] = t0:32
					buf += 4
					cnt -= 1
				end
			end
		end
		ret
	end

// ---- 13. hard_clip_f32 ----

align 16
hard_clip_f32:
	do
		let buf @ abi.arg0, cnt @ abi.arg1, lim @ abi.arg2, inf_v @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if buf ~= 0 then
			if cnt ~= 0 then
				movi @inf_v, _F32_INF_BITS
				lim &= _F32_ABS_MASK
				if lim >u inf_v then
					lim = 0
				end
				t0 = lim
				movi @t1, _F32_SIGN_BIT
				t0 |= t1
				if_arch aarch64
					fmov s1, @t0:32
					fmov s2, @lim:32
				elseif_arch x86_64
					movd xmm1, @t0:32
					movd xmm2, @lim:32
				end
				while cnt ~= 0 do
					t0 = mem32[buf]
					t1 = t0
					t1 &= _F32_ABS_MASK
					if t1 >u inf_v then
						t0 = 0
					else
						if_arch aarch64
							fmov s0, @t0:32
							fmax s0, s0, s1
							fmin s0, s0, s2
							fmov @t0:32, s0
						elseif_arch x86_64
							movd xmm0, @t0:32
							maxss xmm0, xmm1
							minss xmm0, xmm2
							movd @t0:32, xmm0
						end
					end
					mem32[buf] = t0:32
					buf += 4
					cnt -= 1
				end
			end
		end
		ret
	end

// ---- 14. soft_clip_f32 ----

align 16
soft_clip_f32:
	do
		let buf @ abi.arg0, cnt @ abi.arg1, inf_v @ abi.arg2, thresh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if buf ~= 0 then
			if cnt ~= 0 then
				movi @inf_v, _F32_INF_BITS
				movi @thresh, _F32_ONE_HALF
				movi @t0, _F32_FOUR_27
				if_arch aarch64
					fmov s3, @t0:32
				elseif_arch x86_64
					movd xmm3, @t0:32
				end
				while cnt ~= 0 do
					t0 = mem32[buf]
					t1 = t0
					t1 &= _F32_ABS_MASK
					if t1 >u inf_v then
						t0 = 0
					elseif t1 >=u thresh then
						movi @t1, _F32_SIGN_BIT
						t0 &= t1
						movi @t1, _F32_ONE
						t0 |= t1
					else
						// y = x - (4/27) * x^3
						if_arch aarch64
							fmov s0, @t0:32
							fmul s1, s0, s0
							fmul s1, s1, s0
							fmul s1, s1, s3
							fsub s0, s0, s1
							fmov @t0:32, s0
						elseif_arch x86_64
							movd xmm0, @t0:32
							movss xmm1, xmm0
							mulss xmm1, xmm0
							mulss xmm1, xmm0
							mulss xmm1, xmm3
							subss xmm0, xmm1
							movd @t0:32, xmm0
						end
					end
					mem32[buf] = t0:32
					buf += 4
					cnt -= 1
				end
			end
		end
		ret
	end

// ---- 15. fade_f32 ----

align 16
fade_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_buf @ abi.s0, sv_frames @ abi.s1, sv_chans @ abi.s2, sv_f @ abi.s3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_buf = a0
			sv_frames:32 = a1:32
			sv_chans:32 = a2:32

			if sv_buf ~= 0 then
				if sv_frames ~= 0 then
					if sv_chans ~= 0 then
						t0:32 = a3:32
						t1 = a3
						t1 >>= 32
						if sv_frames == 1 then
							if_arch aarch64
								fmov s1, @t0:32
							elseif_arch x86_64
								movd xmm1, @t0:32
							end
							a0 = sv_chans
							while a0 ~= 0 do
								t0 = mem32[sv_buf]
								if_arch aarch64
									fmov s0, @t0:32
									fmul s0, s0, s1
									fmov @t0:32, s0
								elseif_arch x86_64
									movd xmm0, @t0:32
									mulss xmm0, xmm1
									movd @t0:32, xmm0
								end
								mem32[sv_buf] = t0:32
								sv_buf += 4
								a0 -= 1
							end
						else
							// d1 = start_f64, d2 = (end_f64 - start_f64) / (frames - 1)
							a1 = sv_frames
							a1 -= 1
							if_arch aarch64
								fmov s1, @t0:32
								fcvt d1, s1
								fmov s2, @t1:32
								fcvt d2, s2
								fsub d2, d2, d1
								ucvtf d3, @a1
								fdiv d2, d2, d3
							elseif_arch x86_64
								movd xmm1, @t0:32
								cvtss2sd xmm1, xmm1
								movd xmm2, @t1:32
								cvtss2sd xmm2, xmm2
								subsd xmm2, xmm1
								cvtsi2sd xmm3, @a1
								divsd xmm2, xmm3
							end
							sv_f = 0
							while sv_f <u sv_frames do
								if_arch aarch64
									ucvtf d0, @sv_f
									fmul d0, d0, d2
									fadd d0, d0, d1
									fcvt s3, d0
								elseif_arch x86_64
									cvtsi2sd xmm0, @sv_f
									mulsd xmm0, xmm2
									addsd xmm0, xmm1
									cvtsd2ss xmm3, xmm0
								end
								a0 = sv_chans
								while a0 ~= 0 do
									t0 = mem32[sv_buf]
									if_arch aarch64
										fmov s0, @t0:32
										fmul s0, s0, s3
										fmov @t0:32, s0
									elseif_arch x86_64
										movd xmm0, @t0:32
										mulss xmm0, xmm3
										movd @t0:32, xmm0
									end
									mem32[sv_buf] = t0:32
									sv_buf += 4
									a0 -= 1
								end
								sv_f += 1
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- 16. remove_dc_f32 ----

align 16
remove_dc_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_buf @ abi.s0, sv_frames @ abi.s1, sv_chans @ abi.s2, sv_stride @ abi.s3, sv_chan @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_buf = a0
			sv_frames:32 = a1:32
			sv_chans:32 = a2:32

			if sv_buf ~= 0 then
				if sv_frames ~= 0 then
					if sv_chans ~= 0 then
						sv_stride = sv_chans
						sv_stride <<= 2
						sv_chan = 0
						while sv_chan <u sv_chans do
							t0 = sv_chan
							t0 <<= 2
							a0 = sv_buf
							a0 += t0

							// Pass 1: accumulate sum in f64
							if_arch aarch64
								fmov d0, xzr
							elseif_arch x86_64
								xorpd xmm0, xmm0
							end
							a1 = a0
							a2 = sv_frames
							while a2 ~= 0 do
								t1 = mem32[a1]
								if_arch aarch64
									fmov s1, @t1:32
									fcvt d1, s1
									fadd d0, d0, d1
								elseif_arch x86_64
									movd xmm1, @t1:32
									cvtss2sd xmm1, xmm1
									addsd xmm0, xmm1
								end
								a1 += sv_stride
								a2 -= 1
							end

							// mean_f32 = f32(sum / frames)
							if_arch aarch64
								ucvtf d1, @sv_frames
								fdiv d0, d0, d1
								fcvt s1, d0
							elseif_arch x86_64
								cvtsi2sd xmm1, @sv_frames
								divsd xmm0, xmm1
								cvtsd2ss xmm1, xmm0
							end

							// Pass 2: subtract mean from channel
							a1 = a0
							a2 = sv_frames
							while a2 ~= 0 do
								t1 = mem32[a1]
								if_arch aarch64
									fmov s0, @t1:32
									fsub s0, s0, s1
									fmov @t1:32, s0
								elseif_arch x86_64
									movd xmm0, @t1:32
									subss xmm0, xmm1
									movd @t1:32, xmm0
								end
								mem32[a1] = t1:32
								a1 += sv_stride
								a2 -= 1
							end

							sv_chan += 1
						end
					end
				end
			end
		end
		ret
	end

// ---- 17. fill_silence ----

align 16
fill_silence:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_dst @ abi.s0, sv_cnt @ abi.s1, sv_fmt @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_dst = a0
			sv_cnt = a1
			sv_fmt:32 = a2:32

			if sv_fmt == at.SampleFormat.UNKNOWN then
				r0 = at.Status.INVALID
			else
				a0 = sv_fmt
				invoke sample_bytes
				if r0 == 0 then
					r0 = at.Status.UNSUPPORTED
				elseif sv_cnt == 0 then
					r0 = at.Status.OK
				elseif sv_dst == 0 then
					r0 = at.Status.INVALID
				else
					sv_cnt *= r0
					match sv_fmt
						when at.SampleFormat.U8 then
							t0 = 0x80
						when at.SampleFormat.MULAW then
							t0 = 0xFF
						when at.SampleFormat.ALAW then
							t0 = 0xD5
						else
							t0 = 0
					end
					while sv_cnt ~= 0 do
						mem8[sv_dst] = t0
						sv_dst += 1
						sv_cnt -= 1
					end
					r0 = at.Status.OK
				end
			end
		end
		ret
	end

end
