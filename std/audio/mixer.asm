// std/audio/mixer.asm — Layer 1: Freestanding Multi-Voice Real-Time Audio Mixer & Submix Bus DAG
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/audio/pcm.asm (0 bytes on import, zero OS imports, zero hidden globals).
// Regions: text (align=16)
// ABI:
//   All public and internal routines take <= 4 GP arguments (abi.arg0..arg3).
//   Float arguments are passed as IEEE-754 f32 bit patterns in GP registers.
//   Only volatile scalar FP registers (xmm0..xmm5 / s0..s7, d0..d7) are used.
//   Pin-safe: never touches abi.s5, r15, x28, or x18.
//   Zero artificial caps on voices, buses, or channels.

module_version 1, 0, 0

import "types.asm" as at
import "pcm.asm" as pcm

// ---- IEEE-754 & Mixer Constants ----
_F32_ZERO         = 0x00000000
_F32_HALF         = 0x3F000000
_F32_ONE          = 0x3F800000
_F32_NEG_ONE      = 0xBF800000
_F32_INV_32768    = 0x38000000
_F32_INV_2P32     = 0x2F800000
_F32_PI_HALF      = 0x3FC90FDB
_F32_SIN_C3       = 0xBE2AAAAB
_F32_SIN_C5       = 0x3C088889
_F32_SIN_C7       = 0xB9500D01
_F32_ABS_MASK     = 0x7FFFFFFF
_F32_SIGN_BIT     = 0x80000000
_F32_INF_BITS     = 0x7F800000
_F64_2P32         = 0x41F0000000000000
_RNG_DEFAULT_SEED = 0x12345678

_BUS_FLAG_MASK    = at.BusFlags.MUTED | at.BusFlags.SOLO | at.BusFlags.BYPASS_FX

// ---- Typed Callback Contracts for Pluggable Dispatch ----

contract _cb_seek
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_net 0
	end

	contract _cb_read_f32
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_net 0
		end

		contract _cb_audio_fn
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_net 0
			end

			contract _cb_fx_fn
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					clobbers  abi.volatile, flags
					stack_net 0
				end

				// ---- Public Contracts (25 functions, all <= 4 GP args, Hydro FFI annotated) ----

				// hydro: function init(mx: *at.Mixer, cfg: *const at.MixerConfig): i32
				contract init
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 80
					stack_net 0
				end

				// hydro: function set_master_gain(mx: *at.Mixer, gain_bits: u32): i32
				contract set_master_gain
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function set_master_flags(mx: *at.Mixer, limiter_on: u32, dither_on: u32): i32
				contract set_master_flags
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function bus_configure(mx: *at.Mixer, bus_id: u32, parent_bus: u32, gain_bits: u32): i32
				contract bus_configure
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function bus_set_gain(mx: *at.Mixer, bus_id: u32, gain_bits: u32, ramp_frames: u32): i32
				contract bus_set_gain
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function bus_set_flags(mx: *at.Mixer, bus_id: u32, flags: u32): i32
				contract bus_set_flags
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function bus_set_effect(mx: *at.Mixer, bus_id: u32, fx_fn: *u8, fx_ctx: *u8): i32
				contract bus_set_effect
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function bus_get_meter(mx: *const at.Mixer, bus_id: u32, out_meter: *at.MeterResult): i32
				contract bus_get_meter
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function play_pcm(mx: *at.Mixer, desc: *const at.PlayPcmDesc): u64
				contract play_pcm
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 96
					stack_net 0
				end

				// hydro: function play_stream(mx: *at.Mixer, desc: *const at.PlayStreamDesc): u64
				contract play_stream
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 96
					stack_net 0
				end

				// hydro: function play_callback(mx: *at.Mixer, cb_fn: *u8, cb_ctx: *u8, bus_and_ch: u64): u64
				contract play_callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 96
					stack_net 0
				end

				// hydro: function voice_stop(mx: *at.Mixer, handle: u64, fade_frames: u32): i32
				contract voice_stop
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_pause(mx: *at.Mixer, handle: u64, paused: u32): i32
				contract voice_pause
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_set_gain(mx: *at.Mixer, handle: u64, gain_bits: u32, ramp_frames: u32): i32
				contract voice_set_gain
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_set_pan(mx: *at.Mixer, handle: u64, pan_bits: u32, pan_law: u32): i32
				contract voice_set_pan
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_set_pitch(mx: *at.Mixer, handle: u64, pitch_bits: u32): i32
				contract voice_set_pitch
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_set_aux(mx: *at.Mixer, handle: u64, aux_bus_id: u32, send_gain_bits: u32): i32
				contract voice_set_aux
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_set_channel_gains(mx: *at.Mixer, handle: u64, gains_ptr: *const f32, flags: u32): i32
				contract voice_set_channel_gains
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_set_priority(mx: *at.Mixer, handle: u64, priority: u32): i32
				contract voice_set_priority
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_set_start_delay(mx: *at.Mixer, handle: u64, delay_frames: u32): i32
				contract voice_set_start_delay
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function voice_is_active(mx: *const at.Mixer, handle: u64): u32
				contract voice_is_active
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 48
					stack_net 0
				end

				// hydro: function active_voice_count(mx: *const at.Mixer): u32
				contract active_voice_count
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function find_quietest_voice(mx: *const at.Mixer): u64
				contract find_quietest_voice
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function render_f32(mx: *at.Mixer, dst: *f32, frames: u32): isize
				contract render_f32
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 576
					stack_net 0
				end

				// hydro: function render_i16(mx: *at.Mixer, dst: *i16, frames: u32): isize
				contract render_i16
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 768
					stack_net 0
				end

				// ---- Internal Helper Contracts ----

				contract _udiv64
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract _resolve_voice
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract _alloc_voice
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract _deactivate_voice
					inputs    abi.arg0
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				contract _compute_pan_gains
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract _read_sample_f32
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 160
					stack_net 0
				end

				contract _pull_pcm_voice
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					clobbers  abi.volatile, flags
					stack_max 384
					stack_net 0
				end

				contract _pull_stream_voice
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					clobbers  abi.volatile, flags
					stack_max 192
					stack_net 0
				end

				contract _mix_voice_to_buses
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					clobbers  abi.volatile, flags
					stack_max 224
					stack_net 0
				end

				// ============================================================================
				// Implementation
				// ============================================================================
				region text, align=16

				// ---- Internal Helpers ----

				// _udiv64(num: u64, den: u64) -> quotient: u64
				align 16
				_udiv64:
					do
						let num @ abi.arg0, den @ abi.arg1
						let t0 @ abi.t0, res @ abi.ret0
						if den == 0 then
							res = 0
							ret
						end
						if_arch aarch64
							udiv @res, @num, @den
						elseif_arch x86_64
							mov @t0, @den
							mov rax, @num
							xor rdx, rdx
							div @t0
						end
						ret
					end

				// _resolve_voice(mx: *const at.Mixer, handle: u64) -> *at.Voice or 0
				align 16
				_resolve_voice:
					do
						let mx @ abi.arg0, handle @ abi.arg1
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let a2 @ abi.arg2, a3 @ abi.arg3

						if mx == 0 then
							r0 = 0
							ret
						end
						if handle == 0 then
							r0 = 0
							ret
						end

						t0:32 = handle:32
						if t0 == 0 then
							r0 = 0
							ret
						end
						t0 -= 1 // slot_idx

						t1 = handle
						t1 >>= 32 // handle_gen
						if t1 == 0 then
							r0 = 0
							ret
						end

						a2 = mem32[mx + at.Mixer.voice_cap]
						if t0 >=u a2 then
							r0 = 0
							ret
						end

						a3 = at.Voice.SIZE
						t0 *= a3
						a3 = mem64[mx + at.Mixer.voices]
						t0 += a3 // vptr

						a2 = mem32[t0 + at.Voice.generation]
						if a2 ~= t1 then
							r0 = 0
							ret
						end

						a2 = mem32[t0 + at.Voice.flags]
						a2 &= at.VoiceFlags.ACTIVE
						if a2 == 0 then
							r0 = 0
							ret
						end

						r0 := t0
						ret
					end

				// _alloc_voice(mx: *at.Mixer) -> slot_idx (0..voice_cap-1) or -1 if full
				// Zeroes allocated slot while preserving its generation (setting >= 1).
				align 16
				_alloc_voice:
					do
						let mx @ abi.arg0, r0 @ abi.ret0
						let t0 @ abi.t0, t1 @ abi.t1
						let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

						a1 = mem32[mx + at.Mixer.voice_cap]
						a2 = mem64[mx + at.Mixer.voices]
						a3 = 0 // slot_idx

						while a3 <u a1 do
							t0 = mem32[a2 + at.Voice.flags]
							t0 &= at.VoiceFlags.ACTIVE
							if t0 == 0 then
								t1 = mem32[a2 + at.Voice.generation]
								if t1 == 0 then
									t1 = 1
								end
								// Zero 160 bytes (20 u64s)
								t0 = 0
								r0 = a2
								a1 = at.Voice.SIZE
								while a1 ~= 0 do
									mem64[r0] = t0
									r0 += 8
									a1 -= 8
								end
								mem32[a2 + at.Voice.generation] = t1:32
								r0 := a3
								ret
							end
							a2 += at.Voice.SIZE
							a3 += 1
						end

						r0 = -1
						ret
					end

				// _deactivate_voice(vptr: *at.Voice)
				align 16
				_deactivate_voice:
					do
						let vptr @ abi.arg0, t0 @ abi.t0

						t0 = mem32[vptr + at.Voice.flags]
						t0 &= ~at.VoiceFlags.ACTIVE
						t0 &= ~at.VoiceFlags.FADE_STOP
						mem32[vptr + at.Voice.flags] = t0:32

						t0 = mem32[vptr + at.Voice.generation]
						t0 += 1
						t0:32 = t0:32
						if t0 == 0 then
							t0 = 1
						end
						mem32[vptr + at.Voice.generation] = t0:32
						ret
					end

				// _compute_pan_gains(pan_bits: u32, pan_law: u32) -> u64 (low32 = gain_L, high32 = gain_R)
				align 16
				_compute_pan_gains:
					do
						let pan @ abi.arg0, law @ abi.arg1
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let a2 @ abi.arg2, a3 @ abi.arg3

						// Sanitize NaN -> 0.0 and clamp pan to [-1.0, +1.0]
						t0:32 = pan:32
						t1 = t0
						t1 &= _F32_ABS_MASK
						movi @a2, _F32_INF_BITS
						if t1 >u a2 then
							t0 = 0
						end
						movi @a2, _F32_NEG_ONE
						movi @a3, _F32_ONE
						if_arch aarch64
							fmov s0, @t0:32
							fmov s1, @a2:32
							fmov s2, @a3:32
							fmax s0, s0, s1
							fmin s0, s0, s2
						elseif_arch x86_64
							movd xmm0, @t0:32
							movd xmm1, @a2:32
							movd xmm2, @a3:32
							maxss xmm0, xmm1
							minss xmm0, xmm2
						end

						law:32 = law:32
						if law == at.PanLaw.LINEAR then
							// gain_L = clamp(1.0 - pan, 0.0, 1.0), gain_R = clamp(1.0 + pan, 0.0, 1.0)
							if_arch aarch64
								fmov s3, wzr
								fsub s4, s2, s0
								fmax s4, s4, s3
								fmin s4, s4, s2
								fadd s5, s2, s0
								fmax s5, s5, s3
								fmin s5, s5, s2
								fmov @t0:32, s4
								fmov @t1:32, s5
							elseif_arch x86_64
								xorps xmm3, xmm3
								movss xmm4, xmm2
								subss xmm4, xmm0
								maxss xmm4, xmm3
								minss xmm4, xmm2
								movss xmm5, xmm2
								addss xmm5, xmm0
								maxss xmm5, xmm3
								minss xmm5, xmm2
								movd @t0:32, xmm4
								movd @t1:32, xmm5
							end
						elseif law == at.PanLaw.CONSTANT_SUM then
							// t = (pan + 1.0) * 0.5; gain_L = 1.0 - t, gain_R = t
							movi @a2, _F32_HALF
							if_arch aarch64
								fmov s3, @a2:32
								fadd s5, s0, s2
								fmul s5, s5, s3
								fsub s4, s2, s5
								fmov @t0:32, s4
								fmov @t1:32, s5
							elseif_arch x86_64
								movd xmm3, @a2:32
								movss xmm5, xmm0
								addss xmm5, xmm2
								mulss xmm5, xmm3
								movss xmm4, xmm2
								subss xmm4, xmm5
								movd @t0:32, xmm4
								movd @t1:32, xmm5
							end
						else
							// EQUAL_POWER: t = (pan + 1.0) * 0.5; gain_L = sin((1-t)*pi/2), gain_R = sin(t*pi/2)
							// Degree-7 Taylor polynomial on [0, pi/2]: x*(1 + x^2*(c3 + x^2*(c5 + x^2*c7)))
							movi @a2, _F32_HALF
							movi @a3, _F32_PI_HALF
							if_arch aarch64
								fmov s3, @a2:32
								fadd s1, s0, s2
								fmul s1, s1, s3 // t
								fsub s0, s2, s1 // 1 - t
								fmov s3, @a3:32
								fmul s0, s0, s3 // xL
								fmul s1, s1, s3 // xR
							elseif_arch x86_64
								movd xmm3, @a2:32
								movss xmm1, xmm0
								addss xmm1, xmm2
								mulss xmm1, xmm3 // t
								movss xmm0, xmm2
								subss xmm0, xmm1 // 1 - t
								movd xmm3, @a3:32
								mulss xmm0, xmm3 // xL
								mulss xmm1, xmm3 // xR
							end

							// Evaluate sin(xL) -> t0
							movi @a2, _F32_SIN_C7
							movi @a3, _F32_SIN_C5
							movi @t0, _F32_SIN_C3
							if_arch aarch64
								fmul s3, s0, s0 // xL^2
								fmov s4, @a2:32
								fmov s5, @a3:32
								fmul s4, s4, s3
								fadd s4, s4, s5
								fmov s5, @t0:32
								fmul s4, s4, s3
								fadd s4, s4, s5
								fmul s4, s4, s3
								fadd s4, s4, s2
								fmul s4, s4, s0
								fmov @t0:32, s4
							elseif_arch x86_64
								movss xmm3, xmm0
								mulss xmm3, xmm0 // xL^2
								movd xmm4, @a2:32
								movd xmm5, @a3:32
								mulss xmm4, xmm3
								addss xmm4, xmm5
								movd xmm5, @t0:32
								mulss xmm4, xmm3
								addss xmm4, xmm5
								mulss xmm4, xmm3
								addss xmm4, xmm2
								mulss xmm4, xmm0
								movd @t0:32, xmm4
							end

							// Evaluate sin(xR) -> t1
							movi @t1, _F32_SIN_C3
							if_arch aarch64
								fmul s3, s1, s1 // xR^2
								fmov s4, @a2:32
								fmov s5, @a3:32
								fmul s4, s4, s3
								fadd s4, s4, s5
								fmov s5, @t1:32
								fmul s4, s4, s3
								fadd s4, s4, s5
								fmul s4, s4, s3
								fadd s4, s4, s2
								fmul s4, s4, s1
								fmov @t1:32, s4
							elseif_arch x86_64
								movss xmm3, xmm1
								mulss xmm3, xmm1 // xR^2
								movd xmm4, @a2:32
								movd xmm5, @a3:32
								mulss xmm4, xmm3
								addss xmm4, xmm5
								movd xmm5, @t1:32
								mulss xmm4, xmm3
								addss xmm4, xmm5
								mulss xmm4, xmm3
								addss xmm4, xmm2
								mulss xmm4, xmm1
								movd @t1:32, xmm4
							end
						end

						t0:32 = t0:32
						t1:32 = t1:32
						t1 <<= 32
						r0 = t0
						r0 |= t1
						ret
					end

				// _read_sample_f32(sample_ptr: *const u8, fmt: u32) -> f32 bits in ret0
				align 16
				_read_sample_f32:
					do
						let ptr_a @ abi.arg0, fmt_a @ abi.arg1
						let a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						fmt_a:32 = fmt_a:32
						if fmt_a == at.SampleFormat.F32 then
							r0 = mem32[ptr_a]
							ret
						elseif fmt_a == at.SampleFormat.I16 then
							t0 = smem16[ptr_a]
							movi @t1, _F32_INV_32768
							if_arch aarch64
								fmov s1, @t1:32
								scvtf s0, @t0:32
								fmul s0, s0, s1
								fmov @r0:32, s0
							elseif_arch x86_64
								movd xmm1, @t1:32
								cvtsi2ss xmm0, @t0:32
								mulss xmm0, xmm1
								movd @r0:32, xmm0
							end
							ret
						end

						// General fallback for all remaining SampleFormats via pcm.to_f32
						frame save abi.lr, locals(tmp_f: u64), align 16
							a3 := fmt_a
							fmt_a := ptr_a
							addr_stack @ptr_a, frame.tmp_f
							a2 = 1
							invoke pcm.to_f32
							r0 = mem32[stack + frame.tmp_f]
						end
						ret
					end

				// _pull_pcm_voice(mx: *at.Mixer, voice: *at.Voice, scratch: *f32, blk_frames: u32)
				align 16
				_pull_pcm_voice:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_v @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_phase @ abi.s3, sv_step @ abi.s4

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mx_ch: u64, src_ch: u64, src_fmt: u64, sb: u64, fbytes: u64, src_ptr: u64, src_frames: u64, loop_start: u64, loop_end: u64, idx0: u64, idx1: u64, frac_bits: u64, ch_i: u64, s0_bits: u64, acc_bits: u64), align 16
							sv_v = a1
							sv_dst = a2
							sv_rem:32 = a3:32

							t0 = mem32[a0 + at.Mixer.channels]
							mem64[stack + frame.mx_ch] = t0
							t0 = mem32[sv_v + at.Voice.src_channels]
							mem64[stack + frame.src_ch] = t0
							t0 = mem32[sv_v + at.Voice.src_format]
							mem64[stack + frame.src_fmt] = t0

							// Compute step_q32 = u64((double(src_rate) / double(mx.sample_rate)) * double(pitch_f32) * 2^32)
							t0 = mem32[sv_v + at.Voice.src_rate]
							t1 = mem32[a0 + at.Mixer.sample_rate]
							a2 = mem32[sv_v + at.Voice.pitch_f32]
							movi @a3, _F64_2P32
							if_arch aarch64
								ucvtf d0, @t0
								ucvtf d1, @t1
								fdiv d0, d0, d1
								fmov s2, @a2:32
								fcvt d2, s2
								fmul d0, d0, d2
								fmov d3, @a3
								fmul d0, d0, d3
								fcvtzu @sv_step, d0
							elseif_arch x86_64
								cvtsi2sd xmm0, @t0
								cvtsi2sd xmm1, @t1
								divsd xmm0, xmm1
								movd xmm2, @a2:32
								cvtss2sd xmm2, xmm2
								mulsd xmm0, xmm2
								movq xmm3, @a3
								mulsd xmm0, xmm3
								cvttsd2si @sv_step, xmm0
							end
							if sv_step == 0 then
								sv_step = 1
							end

							a0 = mem64[stack + frame.src_fmt]
							invoke pcm.sample_bytes
							mem64[stack + frame.sb] = r0
							t0 = mem64[stack + frame.src_ch]
							t0 *= r0
							mem64[stack + frame.fbytes] = t0

							t0 = mem64[sv_v + at.Voice.src_ptr]
							mem64[stack + frame.src_ptr] = t0
							t0 = mem64[sv_v + at.Voice.src_frames]
							mem64[stack + frame.src_frames] = t0
							t0 = mem64[sv_v + at.Voice.loop_start]
							mem64[stack + frame.loop_start] = t0
							t0 = mem64[sv_v + at.Voice.loop_end]
							mem64[stack + frame.loop_end] = t0

							sv_phase = mem64[sv_v + at.Voice.phase_q32]

							while sv_rem ~= 0 do
								t0 = sv_phase
								t0 >>= 32 // idx0
								t1 = mem64[stack + frame.src_frames]
								if t0 >=u t1 then
									// Zero remaining frames and deactivate voice
									a0 = mem64[stack + frame.mx_ch]
									a0 *= sv_rem
									t1 = 0
									while a0 ~= 0 do
										mem32[sv_dst] = t1:32
										sv_dst += 4
										a0 -= 1
									end
									a0 = sv_v
									invoke _deactivate_voice
									sv_rem = 0
									break
								end

								mem64[stack + frame.idx0] = t0

								// Compute idx1 with loop wrap or end clamp
								a1 = t0
								a1 += 1
								a2 = mem32[sv_v + at.Voice.flags]
								a2 &= at.VoiceFlags.LOOPING
								if a2 ~= 0 then
									a3 = mem64[stack + frame.loop_end]
									if a1 >=u a3 then
										a1 = mem64[stack + frame.loop_start]
									end
								else
									if a1 >=u t1 then
										a1 = t1
										a1 -= 1
									end
								end
								mem64[stack + frame.idx1] = a1

								// Compute frac = float(sv_phase & 0xFFFFFFFF) * 2^-32
								a0:32 = sv_phase:32
								movi @a1, _F32_INV_2P32
								if_arch aarch64
									ucvtf s0, @a0
									fmov s1, @a1:32
									fmul s0, s0, s1
									fmov @a2:32, s0
								elseif_arch x86_64
									cvtsi2ss xmm0, @a0
									movd xmm1, @a1:32
									mulss xmm0, xmm1
									movd @a2:32, xmm0
								end
								mem64[stack + frame.frac_bits] = a2

								// Render one frame with channel adaptation
								t0 = mem64[stack + frame.src_ch]
								t1 = mem64[stack + frame.mx_ch]

								if t0 == 1 then
									// Mono source -> broadcast to all mx_ch output channels
									a0 = mem64[stack + frame.idx0]
									a1 = mem64[stack + frame.fbytes]
									a0 *= a1
									t0 = mem64[stack + frame.src_ptr]
									a0 += t0
									a1 = mem64[stack + frame.src_fmt]
									invoke _read_sample_f32
									mem64[stack + frame.s0_bits] = r0

									a0 = mem64[stack + frame.idx1]
									a1 = mem64[stack + frame.fbytes]
									a0 *= a1
									t0 = mem64[stack + frame.src_ptr]
									a0 += t0
									a1 = mem64[stack + frame.src_fmt]
									invoke _read_sample_f32

									a0 = mem64[stack + frame.s0_bits]
									a1 = mem64[stack + frame.frac_bits]
									if_arch aarch64
										fmov s0, @a0:32
										fmov s1, @r0:32
										fmov s2, @a1:32
										fsub s1, s1, s0
										fmul s1, s1, s2
										fadd s0, s0, s1
										fmov @t0:32, s0
									elseif_arch x86_64
										movd xmm0, @a0:32
										movd xmm1, @r0:32
										movd xmm2, @a1:32
										subss xmm1, xmm0
										mulss xmm1, xmm2
										addss xmm0, xmm1
										movd @t0:32, xmm0
									end

									t1 = mem64[stack + frame.mx_ch]
									while t1 ~= 0 do
										mem32[sv_dst] = t0:32
										sv_dst += 4
										t1 -= 1
									end
								elseif t1 == 1 then
									// Multi-channel source -> mono downmix (average across src_ch)
									t0 = 0
									mem64[stack + frame.acc_bits] = t0
									mem64[stack + frame.ch_i] = t0
									t1 = mem64[stack + frame.src_ch]
									while t0 <u t1 do
										a2 = mem64[stack + frame.sb]
										a2 *= t0 // ch_byte_off

										a0 = mem64[stack + frame.idx0]
										a1 = mem64[stack + frame.fbytes]
										a0 *= a1
										t1 = mem64[stack + frame.src_ptr]
										a0 += t1
										a0 += a2
										a1 = mem64[stack + frame.src_fmt]
										invoke _read_sample_f32
										mem64[stack + frame.s0_bits] = r0

										t0 = mem64[stack + frame.ch_i]
										a2 = mem64[stack + frame.sb]
										a2 *= t0
										a0 = mem64[stack + frame.idx1]
										a1 = mem64[stack + frame.fbytes]
										a0 *= a1
										t1 = mem64[stack + frame.src_ptr]
										a0 += t1
										a0 += a2
										a1 = mem64[stack + frame.src_fmt]
										invoke _read_sample_f32

										a0 = mem64[stack + frame.s0_bits]
										a1 = mem64[stack + frame.frac_bits]
										a2 = mem64[stack + frame.acc_bits]
										if_arch aarch64
											fmov s0, @a0:32
											fmov s1, @r0:32
											fmov s2, @a1:32
											fmov s3, @a2:32
											fsub s1, s1, s0
											fmul s1, s1, s2
											fadd s0, s0, s1
											fadd s3, s3, s0
											fmov @a2:32, s3
										elseif_arch x86_64
											movd xmm0, @a0:32
											movd xmm1, @r0:32
											movd xmm2, @a1:32
											movd xmm3, @a2:32
											subss xmm1, xmm0
											mulss xmm1, xmm2
											addss xmm0, xmm1
											addss xmm3, xmm0
											movd @a2:32, xmm3
										end
										mem64[stack + frame.acc_bits] = a2

										t0 = mem64[stack + frame.ch_i]
										t0 += 1
										mem64[stack + frame.ch_i] = t0
										t1 = mem64[stack + frame.src_ch]
									end

									a0 = mem64[stack + frame.acc_bits]
									a1 = mem64[stack + frame.src_ch]
									if_arch aarch64
										fmov s0, @a0:32
										ucvtf s1, @a1
										fdiv s0, s0, s1
										fmov @t0:32, s0
									elseif_arch x86_64
										movd xmm0, @a0:32
										cvtsi2ss xmm1, @a1
										divss xmm0, xmm1
										movd @t0:32, xmm0
									end
									mem32[sv_dst] = t0:32
									sv_dst += 4
								else
									// General N-to-M channel copy (interpolated for c < src_ch, 0.0 for c >= src_ch)
									t0 = 0
									mem64[stack + frame.ch_i] = t0
									t1 = mem64[stack + frame.mx_ch]
									while t0 <u t1 do
										a3 = mem64[stack + frame.src_ch]
										if t0 <u a3 then
											a2 = mem64[stack + frame.sb]
											a2 *= t0

											a0 = mem64[stack + frame.idx0]
											a1 = mem64[stack + frame.fbytes]
											a0 *= a1
											t1 = mem64[stack + frame.src_ptr]
											a0 += t1
											a0 += a2
											a1 = mem64[stack + frame.src_fmt]
											invoke _read_sample_f32
											mem64[stack + frame.s0_bits] = r0

											t0 = mem64[stack + frame.ch_i]
											a2 = mem64[stack + frame.sb]
											a2 *= t0
											a0 = mem64[stack + frame.idx1]
											a1 = mem64[stack + frame.fbytes]
											a0 *= a1
											t1 = mem64[stack + frame.src_ptr]
											a0 += t1
											a0 += a2
											a1 = mem64[stack + frame.src_fmt]
											invoke _read_sample_f32

											a0 = mem64[stack + frame.s0_bits]
											a1 = mem64[stack + frame.frac_bits]
											if_arch aarch64
												fmov s0, @a0:32
												fmov s1, @r0:32
												fmov s2, @a1:32
												fsub s1, s1, s0
												fmul s1, s1, s2
												fadd s0, s0, s1
												fmov @t1:32, s0
											elseif_arch x86_64
												movd xmm0, @a0:32
												movd xmm1, @r0:32
												movd xmm2, @a1:32
												subss xmm1, xmm0
												mulss xmm1, xmm2
												addss xmm0, xmm1
												movd @t1:32, xmm0
											end
										else
											t1 = 0
										end
										mem32[sv_dst] = t1:32
										sv_dst += 4

										t0 = mem64[stack + frame.ch_i]
										t0 += 1
										mem64[stack + frame.ch_i] = t0
										t1 = mem64[stack + frame.mx_ch]
									end
								end

								// Advance phase_q32 and handle loop wrap
								sv_phase += sv_step
								t0 = mem32[sv_v + at.Voice.flags]
								t0 &= at.VoiceFlags.LOOPING
								if t0 ~= 0 then
									a2 = mem64[stack + frame.loop_end]
									a3 = mem64[stack + frame.loop_start]
									a0 = a2
									a0 -= a3 // loop_len
									a0 <<= 32
									if a0 ~= 0 then
										t1 = sv_phase
										t1 >>= 32
										while t1 >=u a2 do
											sv_phase -= a0
											a1 = smem32[sv_v + at.Voice.loop_rem]
											if a1 >s 0 then
												a1 -= 1
												mem32[sv_v + at.Voice.loop_rem] = a1:32
												if a1 == 0 then
													t0 = mem32[sv_v + at.Voice.flags]
													t0 &= ~at.VoiceFlags.LOOPING
													mem32[sv_v + at.Voice.flags] = t0:32
													break
												end
											end
											t1 = sv_phase
											t1 >>= 32
										end
									end
								end

								sv_rem -= 1
							end

							mem64[sv_v + at.Voice.phase_q32] = sv_phase
							// Deactivate immediately if non-looping voice reached exact end of buffer
							a0 = mem32[sv_v + at.Voice.flags]
							a1 = a0
							a1 &= at.VoiceFlags.ACTIVE
							if a1 ~= 0 then
								a0 &= at.VoiceFlags.LOOPING
								if a0 == 0 then
									t0 = sv_phase
									t0 >>= 32
									t1 = mem64[stack + frame.src_frames]
									if t0 >=u t1 then
										a0 = sv_v
										invoke _deactivate_voice
									end
								end
							end
						end
						ret
					end

				// _pull_stream_voice(mx: *at.Mixer, voice: *at.Voice, scratch: *f32, blk_frames: u32)
				// Pulls from either DECODER or CALLBACK voice, with channel adaptation and looping.
				align 16
				_pull_stream_voice:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_v @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_src_ch @ abi.s3, sv_dst_ch @ abi.s4

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kind: u64, got: u64, retried: u64, chunk: u64), align 16
							sv_v = a1
							sv_dst = a2
							sv_rem:32 = a3:32
							sv_dst_ch = mem32[a0 + at.Mixer.channels]
							sv_src_ch = mem32[sv_v + at.Voice.src_channels]
							t0 = mem32[sv_v + at.Voice.source_kind]
							mem64[stack + frame.kind] = t0
							t0 = 0
							mem64[stack + frame.retried] = t0

							while sv_rem ~= 0 do
								// Compute chunk size that fits in sv_dst (sv_rem * sv_dst_ch floats)
								if sv_src_ch <=u sv_dst_ch then
									a2 = sv_rem
								else
									a0 = sv_rem
									a0 *= sv_dst_ch
									a1 = sv_src_ch
									invoke _udiv64
									a2 = r0
									if a2 == 0 then
										// Buffer too small for even 1 src frame; zero remainder and finish
										a0 = sv_rem
										a0 *= sv_dst_ch
										t0 = 0
										while a0 ~= 0 do
											mem32[sv_dst] = t0:32
											sv_dst += 4
											a0 -= 1
										end
										sv_rem = 0
										break
									end
									if a2 >u sv_rem then
										a2 = sv_rem
									end
								end
								mem64[stack + frame.chunk] = a2

								t0 = mem64[stack + frame.kind]
								if t0 == at.VoiceSourceKind.DECODER then
									t1 = mem64[sv_v + at.Voice.src_ptr] // *at.AudioDecoder
									a0 = mem64[t1 + at.AudioDecoder.state]
									a1 = sv_dst
									a2 = mem64[stack + frame.chunk]
									t0 = mem64[t1 + at.AudioDecoder.ops]
									t0 = mem64[t0 + at.DecoderOps.read_f32]
									invoke_ind @t0 // advise:contract _cb_read_f32
								else
									// CALLBACK voice
									a0 = mem64[sv_v + at.Voice.src_ctx]
									a1 = sv_dst
									a2 = mem64[stack + frame.chunk]
									a3 = sv_src_ch
									t0 = mem64[sv_v + at.Voice.src_ptr]
									invoke_ind @t0 // advise:contract _cb_audio_fn
								end

								if r0 <=s 0 then
									// Check decoder looping on EOF
									t0 = mem64[stack + frame.kind]
									t1 = mem64[stack + frame.retried]
									a3 = 0
									if t0 == at.VoiceSourceKind.DECODER then
										if t1 == 0 then
											a0 = mem32[sv_v + at.Voice.flags]
											a0 &= at.VoiceFlags.LOOPING
											if a0 ~= 0 then
												a1 = smem32[sv_v + at.Voice.loop_rem]
												if a1 ~= 0 then
													t1 = mem64[sv_v + at.Voice.src_ptr]
													t0 = mem64[t1 + at.AudioDecoder.ops]
													t0 = mem64[t0 + at.DecoderOps.seek]
													if t0 ~= 0 then
														a0 = mem64[t1 + at.AudioDecoder.state]
														a1 = 0
														invoke_ind @t0 // advise:contract _cb_seek
														if r0 == at.Status.OK then
															a1 = smem32[sv_v + at.Voice.loop_rem]
															if a1 >s 0 then
																a1 -= 1
																mem32[sv_v + at.Voice.loop_rem] = a1:32
																if a1 == 0 then
																	t0 = mem32[sv_v + at.Voice.flags]
																	t0 &= ~at.VoiceFlags.LOOPING
																	mem32[sv_v + at.Voice.flags] = t0:32
																end
															end
															a3 = 1
															mem64[stack + frame.retried] = a3
														else
															a3 = 0
														end
													end
												end
											end
										end
									end

									if a3 == 0 then
										// Zero remaining frames and deactivate voice
										a0 = sv_rem
										a0 *= sv_dst_ch
										t0 = 0
										while a0 ~= 0 do
											mem32[sv_dst] = t0:32
											sv_dst += 4
											a0 -= 1
										end
										a0 = sv_v
										invoke _deactivate_voice
										sv_rem = 0
										break
									end
								else
									// Clamp got to chunk
									t0 = mem64[stack + frame.chunk]
									if r0 >u t0 then
										r0 = t0
									end
									mem64[stack + frame.got] = r0
									t0 = 0
									mem64[stack + frame.retried] = t0

									// Channel adaptation in-place on sv_dst
									if sv_src_ch <u sv_dst_ch then
										// Expand backward from frame got-1 down to 0
										a0 := r0 // frame index
										while a0 ~= 0 do
											a0 -= 1
											a1 = a0
											a1 *= sv_src_ch
											a1 <<= 2
											a1 += sv_dst // src_frame_ptr

											a2 = a0
											a2 *= sv_dst_ch
											a2 <<= 2
											a2 += sv_dst // dst_frame_ptr

											if sv_src_ch == 1 then
												t0 = mem32[a1]
												a3 = sv_dst_ch
												while a3 ~= 0 do
													a3 -= 1
													t1 = a3
													t1 <<= 2
													t1 += a2
													mem32[t1] = t0:32
												end
											else
												a3 = sv_dst_ch
												while a3 ~= 0 do
													a3 -= 1
													if a3 <u sv_src_ch then
														t1 = a3
														t1 <<= 2
														t1 += a1
														t0 = mem32[t1]
													else
														t0 = 0
													end
													t1 = a3
													t1 <<= 2
													t1 += a2
													mem32[t1] = t0:32
												end
											end
										end
									elseif sv_src_ch >u sv_dst_ch then
										// Downmix forward from frame 0 to got-1
										a0 = 0
										t0 = mem64[stack + frame.got]
										while a0 <u t0 do
											a1 = a0
											a1 *= sv_src_ch
											a1 <<= 2
											a1 += sv_dst // src_frame_ptr

											a2 = a0
											a2 *= sv_dst_ch
											a2 <<= 2
											a2 += sv_dst // dst_frame_ptr

											if sv_dst_ch == 1 then
												// Average all src_ch channels
												if_arch aarch64
													fmov s0, wzr
												elseif_arch x86_64
													xorps xmm0, xmm0
												end
												a3 = 0
												while a3 <u sv_src_ch do
													t1 = a3
													t1 <<= 2
													t1 += a1
													t0 = mem32[t1]
													if_arch aarch64
														fmov s1, @t0:32
														fadd s0, s0, s1
													elseif_arch x86_64
														movd xmm1, @t0:32
														addss xmm0, xmm1
													end
													a3 += 1
												end
												if_arch aarch64
													ucvtf s1, @sv_src_ch
													fdiv s0, s0, s1
													fmov @t0:32, s0
												elseif_arch x86_64
													cvtsi2ss xmm1, @sv_src_ch
													divss xmm0, xmm1
													movd @t0:32, xmm0
												end
												mem32[a2] = t0:32
											else
												a3 = 0
												while a3 <u sv_dst_ch do
													t1 = a3
													t1 <<= 2
													t1 += a1
													t0 = mem32[t1]
													t1 = a3
													t1 <<= 2
													t1 += a2
													mem32[t1] = t0:32
													a3 += 1
												end
											end
											a0 += 1
											t0 = mem64[stack + frame.got]
										end
									end

									r0 = mem64[stack + frame.got]
									t0 = r0
									t0 *= sv_dst_ch
									t0 <<= 2
									sv_dst += t0
									sv_rem -= r0
								end
							end
						end
						ret
					end

				// _mix_voice_to_buses(mx: *at.Mixer, voice: *at.Voice, scratch: *f32, frames_and_off: u64)
				// frames_and_off: low32 = frames to mix from scratch, high32 = frame offset into bus/aux buffers.
				align 16
				_mix_voice_to_buses:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_v @ abi.s0, sv_src @ abi.s1, sv_bus @ abi.s2, sv_aux @ abi.s3, sv_rem @ abi.s4

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mx_ch: u64, gain_bits: u64, step_bits: u64, target_bits: u64, ramp_rem: u64, pan_l: u64, pan_r: u64, aux_gain: u64, muted: u64, chan_gains: u64, src_ch: u64, mode: u64), align 16
							sv_v = a1
							sv_src = a2
							sv_rem:32 = a3:32
							a3 >>= 32 // bus frame offset

							t0 = mem32[a0 + at.Mixer.channels]
							mem64[stack + frame.mx_ch] = t0
							a3 *= t0
							a3 <<= 2 // bus byte offset = frame_off * mx_ch * 4

							// Resolve main bus buffer pointer
							t0 = mem32[sv_v + at.Voice.bus_id]
							t1 = at.Bus.SIZE
							t0 *= t1
							t1 = mem64[a0 + at.Mixer.buses]
							t0 += t1
							sv_bus = mem64[t0 + at.Bus.buf_ptr]
							sv_bus += a3

							// Resolve optional aux bus buffer pointer
							sv_aux = 0
							t0 = mem32[sv_v + at.Voice.aux_send_f32]
							mem64[stack + frame.aux_gain] = t0
							t1 = t0
							t1 &= _F32_ABS_MASK
							if t1 ~= 0 then
								t0 = mem32[sv_v + at.Voice.aux_bus_id]
								a1 = mem32[a0 + at.Mixer.bus_cap]
								if t0 <u a1 then
									t1 = at.Bus.SIZE
									t0 *= t1
									t1 = mem64[a0 + at.Mixer.buses]
									t0 += t1
									a1 = mem32[t0 + at.Bus.flags]
									a1 &= at.BusFlags.ACTIVE
									if a1 ~= 0 then
										sv_aux = mem64[t0 + at.Bus.buf_ptr]
										sv_aux += a3
									end
								end
							end

							t0 = mem32[sv_v + at.Voice.flags]
							t0 &= at.VoiceFlags.MUTED
							mem64[stack + frame.muted] = t0

							t0 = mem32[sv_v + at.Voice.gain_f32]
							mem64[stack + frame.gain_bits] = t0
							t0 = mem32[sv_v + at.Voice.gain_step_f32]
							mem64[stack + frame.step_bits] = t0
							t0 = mem32[sv_v + at.Voice.target_gain_f32]
							mem64[stack + frame.target_bits] = t0
							t0 = mem32[sv_v + at.Voice.gain_ramp_rem]
							mem64[stack + frame.ramp_rem] = t0

							t0 = mem64[sv_v + at.Voice.chan_gains]
							mem64[stack + frame.chan_gains] = t0
							t1 = mem32[sv_v + at.Voice.src_channels]
							mem64[stack + frame.src_ch] = t1
							a1 = mem64[stack + frame.mx_ch]
							if t0 ~= 0 then
								a2 = 1 // Spatial / arbitrary N-channel gains
							elseif a1 == 2 then
								a2 = 2 // Stereo pan
							elseif a1 >u 2 then
								if t1 == 1 then
									a2 = 3 // 2D mono -> FL/FR pan (Miles 7.2d; ch 2..N-1 untouched)
								else
									a2 = 4 // Multi-channel bed scalar gain
								end
							else
								a2 = 4 // Mono scalar gain
							end
							mem64[stack + frame.mode] = a2

							// Compute stereo pan gains for mode 2 (stereo) or mode 3 (2D mono on >2ch)
							if a2 == 2 then
								a0 = mem32[sv_v + at.Voice.pan_f32]
								a1 = mem32[sv_v + at.Voice.pan_law]
								invoke _compute_pan_gains
								t0:32 = r0:32
								mem64[stack + frame.pan_l] = t0
								r0 >>= 32
								mem64[stack + frame.pan_r] = r0
							elseif a2 == 3 then
								a0 = mem32[sv_v + at.Voice.pan_f32]
								a1 = mem32[sv_v + at.Voice.pan_law]
								invoke _compute_pan_gains
								t0:32 = r0:32
								mem64[stack + frame.pan_l] = t0
								r0 >>= 32
								mem64[stack + frame.pan_r] = r0
							end

							// Per-frame gain ramp + pan/spatial + bus/aux accumulation
							while sv_rem ~= 0 do
								t0 = mem64[stack + frame.muted]
								if t0 == 0 then
									a0 = mem64[stack + frame.gain_bits]
									a1 = mem64[stack + frame.mx_ch]
									t0 = mem64[stack + frame.mode]
									if t0 == 1 then
										// Case 1: Spatial / arbitrary N-channel routing via Voice.chan_gains
										a2 = mem64[stack + frame.src_ch]
										if a2 == 1 then
											t0 = mem32[sv_src]
											if_arch aarch64
												fmov s0, @t0:32
											elseif_arch x86_64
												movd xmm0, @t0:32
											end
										else
											if a2 >u a1 then
												a2 = a1
											end
											if_arch aarch64
												fmov s0, wzr
											elseif_arch x86_64
												xorps xmm0, xmm0
											end
											a3 = 0
											while a3 <u a2 do
												t0 = mem32[sv_src + a3 * 4]
												if_arch aarch64
													fmov s1, @t0:32
													fadd s0, s0, s1
												elseif_arch x86_64
													movd xmm1, @t0:32
													addss xmm0, xmm1
												end
												a3 += 1
											end
											if_arch aarch64
												ucvtf s1, @a2
												fdiv s0, s0, s1
											elseif_arch x86_64
												cvtsi2ss xmm1, @a2
												divss xmm0, xmm1
											end
										end

										// s0/xmm0 = s * gain; s5/xmm5 = aux_gain
										t0 = mem64[stack + frame.aux_gain]
										if_arch aarch64
											fmov s1, @a0:32
											fmul s0, s0, s1
											fmov s5, @t0:32
										elseif_arch x86_64
											movd xmm1, @a0:32
											mulss xmm0, xmm1
											movd xmm5, @t0:32
										end

										a2 = mem64[stack + frame.chan_gains]
										a3 = 0
										while a3 <u a1 do
											t0 = mem32[a2 + a3 * 4]
											t1 = t0
											t1 &= _F32_ABS_MASK
											movi @r0, _F32_INF_BITS
											if t1 >=u r0 then
												t0 = 0
											end
											if_arch aarch64
												fmov s1, @t0:32
												fmul s1, s0, s1
												ldr s2, [@sv_bus]
												fadd s2, s2, s1
												str s2, [@sv_bus]
											elseif_arch x86_64
												movd xmm1, @t0:32
												mulss xmm1, xmm0
												movss xmm2, dword [@sv_bus]
												addss xmm2, xmm1
												movss dword [@sv_bus], xmm2
											end
											if sv_aux ~= 0 then
												if_arch aarch64
													fmul s2, s1, s5
													ldr s3, [@sv_aux]
													fadd s3, s3, s2
													str s3, [@sv_aux]
												elseif_arch x86_64
													movss xmm2, xmm1
													mulss xmm2, xmm5
													addss xmm2, dword [@sv_aux]
													movss dword [@sv_aux], xmm2
												end
												sv_aux += 4
											end
											sv_bus += 4
											a3 += 1
										end
										a1 <<= 2
										sv_src += a1
									elseif t0 == 2 then
										// Case 2: Stereo pan (mx_ch == 2, chan_gains == 0)
										a2 = mem64[stack + frame.pan_l]
										a3 = mem64[stack + frame.pan_r]
										t0 = mem32[sv_src]
										t1 = mem32[sv_src + 4]
										if_arch aarch64
											fmov s0, @t0:32
											fmov s1, @t1:32
											fmov s2, @a0:32
											fmov s3, @a2:32
											fmov s4, @a3:32
											fmul s0, s0, s2
											fmul s0, s0, s3
											fmul s1, s1, s2
											fmul s1, s1, s4
											ldr s3, [@sv_bus]
											ldr s4, [@sv_bus, #4]
											fadd s3, s3, s0
											fadd s4, s4, s1
											str s3, [@sv_bus]
											str s4, [@sv_bus, #4]
										elseif_arch x86_64
											movd xmm0, @t0:32
											movd xmm1, @t1:32
											movd xmm2, @a0:32
											movd xmm3, @a2:32
											movd xmm4, @a3:32
											mulss xmm0, xmm2
											mulss xmm0, xmm3
											mulss xmm1, xmm2
											mulss xmm1, xmm4
											addss xmm0, dword [@sv_bus]
											addss xmm1, dword [@sv_bus + 4]
											movss dword [@sv_bus], xmm0
											movss dword [@sv_bus + 4], xmm1
										end
										if sv_aux ~= 0 then
											// Recompute sL/sR * aux_gain cleanly from scratch
											a2 = mem64[stack + frame.pan_l]
											a3 = mem64[stack + frame.pan_r]
											a1 = mem64[stack + frame.aux_gain]
											if_arch aarch64
												fmov s0, @t0:32
												fmov s1, @t1:32
												fmov s2, @a0:32
												fmov s5, @a1:32
												fmul s2, s2, s5
												fmov s3, @a2:32
												fmov s4, @a3:32
												fmul s0, s0, s2
												fmul s0, s0, s3
												fmul s1, s1, s2
												fmul s1, s1, s4
												ldr s3, [@sv_aux]
												ldr s4, [@sv_aux, #4]
												fadd s3, s3, s0
												fadd s4, s4, s1
												str s3, [@sv_aux]
												str s4, [@sv_aux, #4]
											elseif_arch x86_64
												movd xmm0, @t0:32
												movd xmm1, @t1:32
												movd xmm2, @a0:32
												movd xmm5, @a1:32
												mulss xmm2, xmm5
												movd xmm3, @a2:32
												movd xmm4, @a3:32
												mulss xmm0, xmm2
												mulss xmm0, xmm3
												mulss xmm1, xmm2
												mulss xmm1, xmm4
												addss xmm0, dword [@sv_aux]
												addss xmm1, dword [@sv_aux + 4]
												movss dword [@sv_aux], xmm0
												movss dword [@sv_aux + 4], xmm1
											end
											sv_aux += 8
										end
										sv_src += 8
										sv_bus += 8
									elseif t0 == 3 then
										// Case 3: 2D mono on >2ch bus -> pan onto FL (ch 0) & FR (ch 1) only
										a2 = mem64[stack + frame.pan_l]
										a3 = mem64[stack + frame.pan_r]
										t0 = mem32[sv_src]
										if_arch aarch64
											fmov s0, @t0:32
											fmov s2, @a0:32
											fmul s0, s0, s2
											fmov s3, @a2:32
											fmov s4, @a3:32
											fmul s1, s0, s4
											fmul s0, s0, s3
											ldr s3, [@sv_bus]
											ldr s4, [@sv_bus, #4]
											fadd s3, s3, s0
											fadd s4, s4, s1
											str s3, [@sv_bus]
											str s4, [@sv_bus, #4]
										elseif_arch x86_64
											movd xmm0, @t0:32
											movd xmm2, @a0:32
											mulss xmm0, xmm2
											movd xmm3, @a2:32
											movd xmm4, @a3:32
											movss xmm1, xmm0
											mulss xmm0, xmm3
											mulss xmm1, xmm4
											movss xmm3, dword [@sv_bus]
											movss xmm4, dword [@sv_bus + 4]
											addss xmm3, xmm0
											addss xmm4, xmm1
											movss dword [@sv_bus], xmm3
											movss dword [@sv_bus + 4], xmm4
										end
										a1 <<= 2
										if sv_aux ~= 0 then
											r0 = mem64[stack + frame.aux_gain]
											if_arch aarch64
												fmov s5, @r0:32
												fmul s0, s0, s5
												fmul s1, s1, s5
												ldr s3, [@sv_aux]
												ldr s4, [@sv_aux, #4]
												fadd s3, s3, s0
												fadd s4, s4, s1
												str s3, [@sv_aux]
												str s4, [@sv_aux, #4]
											elseif_arch x86_64
												movd xmm5, @r0:32
												mulss xmm0, xmm5
												mulss xmm1, xmm5
												addss xmm0, dword [@sv_aux]
												addss xmm1, dword [@sv_aux + 4]
												movss dword [@sv_aux], xmm0
												movss dword [@sv_aux + 4], xmm1
											end
											sv_aux += a1
										end
										sv_src += a1
										sv_bus += a1
									else
										// Case 4: Mono or multi-channel bed scalar gain accumulation
										a2 = mem64[stack + frame.aux_gain]
										a3 = 0
										while a3 <u a1 do
											t0 = mem32[sv_src]
											if_arch aarch64
												fmov s0, @t0:32
												fmov s1, @a0:32
												fmul s0, s0, s1
												ldr s2, [@sv_bus]
												fadd s2, s2, s0
												str s2, [@sv_bus]
											elseif_arch x86_64
												movd xmm0, @t0:32
												movd xmm1, @a0:32
												mulss xmm0, xmm1
												movss xmm2, dword [@sv_bus]
												addss xmm2, xmm0
												movss dword [@sv_bus], xmm2
											end
											if sv_aux ~= 0 then
												if_arch aarch64
													fmov s3, @a2:32
													fmul s0, s0, s3
													ldr s4, [@sv_aux]
													fadd s4, s4, s0
													str s4, [@sv_aux]
												elseif_arch x86_64
													movd xmm3, @a2:32
													mulss xmm0, xmm3
													addss xmm0, dword [@sv_aux]
													movss dword [@sv_aux], xmm0
												end
												sv_aux += 4
											end
											sv_src += 4
											sv_bus += 4
											a3 += 1
										end
									end
								else
									// Muted: advance pointers only
									a1 = mem64[stack + frame.mx_ch]
									a1 <<= 2
									sv_src += a1
									sv_bus += a1
									if sv_aux ~= 0 then
										sv_aux += a1
									end
								end

								// Advance per-frame gain ramp
								a0 = mem64[stack + frame.ramp_rem]
								if a0 ~= 0 then
									a0 -= 1
									mem64[stack + frame.ramp_rem] = a0
									if a0 == 0 then
										t0 = mem64[stack + frame.target_bits]
										mem64[stack + frame.gain_bits] = t0
										t0 = 0
										mem64[stack + frame.step_bits] = t0
										t1 = mem32[sv_v + at.Voice.flags]
										t1 &= at.VoiceFlags.FADE_STOP
										if t1 ~= 0 then
											a0 = sv_v
											invoke _deactivate_voice
											sv_rem = 0
											break
										end
									else
										a1 = mem64[stack + frame.gain_bits]
										a2 = mem64[stack + frame.step_bits]
										if_arch aarch64
											fmov s0, @a1:32
											fmov s1, @a2:32
											fadd s0, s0, s1
											fmov @a1:32, s0
										elseif_arch x86_64
											movd xmm0, @a1:32
											movd xmm1, @a2:32
											addss xmm0, xmm1
											movd @a1:32, xmm0
										end
										mem64[stack + frame.gain_bits] = a1
									end
								end

								sv_rem -= 1
							end

							t0 = mem64[stack + frame.gain_bits]
							mem32[sv_v + at.Voice.gain_f32] = t0:32
							t0 = mem64[stack + frame.step_bits]
							mem32[sv_v + at.Voice.gain_step_f32] = t0:32
							t0 = mem64[stack + frame.ramp_rem]
							mem32[sv_v + at.Voice.gain_ramp_rem] = t0:32
						end
						ret
					end

				// ============================================================================
				// Public Setup & Master Functions
				// ============================================================================

				// ---- 1. init ----
				align 16
				init:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_mx @ abi.s0, sv_cfg @ abi.s1, sv_vcap @ abi.s2, sv_bcap @ abi.s3, sv_ch @ abi.s4

						frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
							sv_mx = a0
							sv_cfg = a1

							if sv_mx == 0 then
								r0 = at.Status.INVALID
							elseif sv_cfg == 0 then
								r0 = at.Status.INVALID
							else
								t0 = mem32[sv_cfg + at.MixerConfig.sample_rate]
								sv_ch = mem32[sv_cfg + at.MixerConfig.channels]
								sv_vcap = mem32[sv_cfg + at.MixerConfig.voice_cap]
								sv_bcap = mem32[sv_cfg + at.MixerConfig.bus_cap]
								a0 = mem64[sv_cfg + at.MixerConfig.voices]
								a1 = mem64[sv_cfg + at.MixerConfig.buses]
								t1 = mem64[sv_cfg + at.MixerConfig.work_buf]

								if t0 == 0 then
									r0 = at.Status.INVALID
								elseif sv_ch == 0 then
									r0 = at.Status.INVALID
								elseif sv_vcap == 0 then
									r0 = at.Status.INVALID
								elseif sv_bcap == 0 then
									r0 = at.Status.INVALID
								elseif a0 == 0 then
									r0 = at.Status.INVALID
								elseif a1 == 0 then
									r0 = at.Status.INVALID
								elseif t1 == 0 then
									r0 = at.Status.INVALID
								else
									// Require work_floats >= (bus_cap + 1) * channels
									t1 = sv_bcap
									t1 += 1
									t1 *= sv_ch
									a0 = mem64[sv_cfg + at.MixerConfig.work_floats]
									if a0 <u t1 then
										r0 = at.Status.BUFFER
									else
										// Populate Mixer struct
										mem32[sv_mx + at.Mixer.sample_rate] = t0:32
										mem32[sv_mx + at.Mixer.channels] = sv_ch:32
										mem32[sv_mx + at.Mixer.voice_cap] = sv_vcap:32
										mem32[sv_mx + at.Mixer.bus_cap] = sv_bcap:32

										t0 = mem64[sv_cfg + at.MixerConfig.voices]
										mem64[sv_mx + at.Mixer.voices] = t0
										t1 = mem64[sv_cfg + at.MixerConfig.buses]
										mem64[sv_mx + at.Mixer.buses] = t1
										a1 = mem64[sv_cfg + at.MixerConfig.work_buf]
										mem64[sv_mx + at.Mixer.work_buf] = a1
										mem64[sv_mx + at.Mixer.work_floats] = a0

										movi @a0, _F32_ONE
										mem32[sv_mx + at.Mixer.master_gain_f32] = a0:32
										a0 = 1
										mem32[sv_mx + at.Mixer.limiter_on] = a0:32
										a0 = 0
										mem32[sv_mx + at.Mixer.dither_on] = a0:32
										movi @a0, _RNG_DEFAULT_SEED
										mem32[sv_mx + at.Mixer.rng_state] = a0:32
										a0 = 0
										mem64[sv_mx + at.Mixer.total_rendered] = a0

										// Zero all voices and set initial generation = 1
										while sv_vcap ~= 0 do
											a1 = 0
											a0 = t0
											sv_ch = at.Voice.SIZE
											while sv_ch ~= 0 do
												mem64[a0] = a1
												a0 += 8
												sv_ch -= 8
											end
											a1 = 1
											mem32[t0 + at.Voice.generation] = a1:32
											t0 += at.Voice.SIZE
											sv_vcap -= 1
										end

										// Zero all buses
										while sv_bcap ~= 0 do
											a1 = 0
											a0 = t1
											sv_ch = at.Bus.SIZE
											while sv_ch ~= 0 do
												mem64[a0] = a1
												a0 += 8
												sv_ch -= 8
											end
											t1 += at.Bus.SIZE
											sv_bcap -= 1
										end

										// Activate Master bus 0 (parent_bus = 0, gain = 1.0, flags = ACTIVE)
										t1 = mem64[sv_mx + at.Mixer.buses]
										a0 = at.BusFlags.ACTIVE
										mem32[t1 + at.Bus.flags] = a0:32
										a0 = 0
										mem32[t1 + at.Bus.parent_bus] = a0:32
										movi @a0, _F32_ONE
										mem32[t1 + at.Bus.gain_f32] = a0:32
										mem32[t1 + at.Bus.target_gain_f32] = a0:32

										r0 = at.Status.OK
									end
								end
							end
						end
						ret
					end

				// ---- 2. set_master_gain ----
				align 16
				set_master_gain:
					do
						let mx @ abi.arg0, gain @ abi.arg1
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						if mx == 0 then
							r0 = at.Status.INVALID
							ret
						end
						t0:32 = gain:32
						t0 &= _F32_ABS_MASK
						movi @t1, _F32_INF_BITS
						if t0 >=u t1 then
							r0 = at.Status.INVALID
							ret
						end
						mem32[mx + at.Mixer.master_gain_f32] = gain:32
						r0 = at.Status.OK
						ret
					end

				// ---- 3. set_master_flags ----
				align 16
				set_master_flags:
					do
						let mx @ abi.arg0, lim @ abi.arg1, dith @ abi.arg2
						let r0 @ abi.ret0, t0 @ abi.t0

						if mx == 0 then
							r0 = at.Status.INVALID
							ret
						end
						t0:32 = lim:32
						if t0 ~= 0 then
							t0 = 1
						end
						mem32[mx + at.Mixer.limiter_on] = t0:32

						t0:32 = dith:32
						if t0 ~= 0 then
							t0 = 1
						end
						mem32[mx + at.Mixer.dither_on] = t0:32

						r0 = at.Status.OK
						ret
					end

				// ============================================================================
				// Submix Bus DAG Functions
				// ============================================================================

				// ---- 4. bus_configure ----
				align 16
				bus_configure:
					do
						let mx @ abi.arg0, bid @ abi.arg1, pid @ abi.arg2, gain @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						if mx == 0 then
							r0 = at.Status.INVALID
							ret
						end
						bid:32 = bid:32
						pid:32 = pid:32
						t0 = mem32[mx + at.Mixer.bus_cap]
						if bid >=u t0 then
							r0 = at.Status.INVALID
							ret
						end
						if bid == 0 then
							if pid ~= 0 then
								r0 = at.Status.INVALID
								ret
							end
						else
							if pid >=u bid then
								r0 = at.Status.INVALID
								ret
							end
						end

						t0:32 = gain:32
						t0 &= _F32_ABS_MASK
						movi @t1, _F32_INF_BITS
						if t0 >=u t1 then
							r0 = at.Status.INVALID
							ret
						end

						t0 = at.Bus.SIZE
						t0 *= bid
						t1 = mem64[mx + at.Mixer.buses]
						t0 += t1

						t1 = mem32[t0 + at.Bus.flags]
						t1 |= at.BusFlags.ACTIVE
						mem32[t0 + at.Bus.flags] = t1:32
						mem32[t0 + at.Bus.parent_bus] = pid:32
						mem32[t0 + at.Bus.gain_f32] = gain:32
						mem32[t0 + at.Bus.target_gain_f32] = gain:32
						t1 = 0
						mem32[t0 + at.Bus.gain_step_f32] = t1:32
						mem32[t0 + at.Bus.gain_ramp_rem] = t1:32
						mem32[t0 + at.Bus.pan_f32] = t1:32

						r0 = at.Status.OK
						ret
					end

				// ---- 5. bus_set_gain ----
				align 16
				bus_set_gain:
					do
						let mx @ abi.arg0, bid @ abi.arg1, gain @ abi.arg2, ramp @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						if mx == 0 then
							r0 = at.Status.INVALID
							ret
						end
						bid:32 = bid:32
						t0 = mem32[mx + at.Mixer.bus_cap]
						if bid >=u t0 then
							r0 = at.Status.INVALID
							ret
						end

						t0:32 = gain:32
						t0 &= _F32_ABS_MASK
						movi @t1, _F32_INF_BITS
						if t0 >=u t1 then
							r0 = at.Status.INVALID
							ret
						end

						t0 = at.Bus.SIZE
						t0 *= bid
						t1 = mem64[mx + at.Mixer.buses]
						t0 += t1

						t1 = mem32[t0 + at.Bus.flags]
						t1 &= at.BusFlags.ACTIVE
						if t1 == 0 then
							r0 = at.Status.INVALID
							ret
						end

						ramp:32 = ramp:32
						if ramp == 0 then
							mem32[t0 + at.Bus.gain_f32] = gain:32
							mem32[t0 + at.Bus.target_gain_f32] = gain:32
							t1 = 0
							mem32[t0 + at.Bus.gain_step_f32] = t1:32
							mem32[t0 + at.Bus.gain_ramp_rem] = t1:32
						else
							mem32[t0 + at.Bus.target_gain_f32] = gain:32
							t1 = mem32[t0 + at.Bus.gain_f32]
							if_arch aarch64
								fmov s0, @gain:32
								fmov s1, @t1:32
								fsub s0, s0, s1
								ucvtf s2, @ramp
								fdiv s0, s0, s2
								fmov @t1:32, s0
							elseif_arch x86_64
								movd xmm0, @gain:32
								movd xmm1, @t1:32
								subss xmm0, xmm1
								cvtsi2ss xmm2, @ramp
								divss xmm0, xmm2
								movd @t1:32, xmm0
							end
							mem32[t0 + at.Bus.gain_step_f32] = t1:32
							mem32[t0 + at.Bus.gain_ramp_rem] = ramp:32
						end

						r0 = at.Status.OK
						ret
					end

				// ---- 6. bus_set_flags ----
				align 16
				bus_set_flags:
					do
						let mx @ abi.arg0, bid @ abi.arg1, fl @ abi.arg2
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						if mx == 0 then
							r0 = at.Status.INVALID
							ret
						end
						bid:32 = bid:32
						t0 = mem32[mx + at.Mixer.bus_cap]
						if bid >=u t0 then
							r0 = at.Status.INVALID
							ret
						end

						t0 = at.Bus.SIZE
						t0 *= bid
						t1 = mem64[mx + at.Mixer.buses]
						t0 += t1

						t1 = mem32[t0 + at.Bus.flags]
						t1 &= at.BusFlags.ACTIVE
						if t1 == 0 then
							r0 = at.Status.INVALID
							ret
						end

						fl:32 = fl:32
						fl &= _BUS_FLAG_MASK
						fl |= at.BusFlags.ACTIVE
						mem32[t0 + at.Bus.flags] = fl:32
						r0 = at.Status.OK
						ret
					end

				// ---- 7. bus_set_effect ----
				align 16
				bus_set_effect:
					do
						let mx @ abi.arg0, bid @ abi.arg1, fx_fn @ abi.arg2, fx_ctx @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						if mx == 0 then
							r0 = at.Status.INVALID
							ret
						end
						bid:32 = bid:32
						t0 = mem32[mx + at.Mixer.bus_cap]
						if bid >=u t0 then
							r0 = at.Status.INVALID
							ret
						end

						t0 = at.Bus.SIZE
						t0 *= bid
						t1 = mem64[mx + at.Mixer.buses]
						t0 += t1

						t1 = mem32[t0 + at.Bus.flags]
						t1 &= at.BusFlags.ACTIVE
						if t1 == 0 then
							r0 = at.Status.INVALID
							ret
						end

						mem64[t0 + at.Bus.fx_fn] = fx_fn
						mem64[t0 + at.Bus.fx_ctx] = fx_ctx
						r0 = at.Status.OK
						ret
					end

				// ---- 8. bus_get_meter ----
				align 16
				bus_get_meter:
					do
						let mx @ abi.arg0, bid @ abi.arg1, out_m @ abi.arg2
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						if mx == 0 then
							r0 = at.Status.INVALID
							ret
						end
						if out_m == 0 then
							r0 = at.Status.INVALID
							ret
						end
						bid:32 = bid:32
						t0 = mem32[mx + at.Mixer.bus_cap]
						if bid >=u t0 then
							r0 = at.Status.INVALID
							ret
						end

						t0 = at.Bus.SIZE
						t0 *= bid
						t1 = mem64[mx + at.Mixer.buses]
						t0 += t1

						t1 = mem32[t0 + at.Bus.peak_f32]
						mem32[out_m + at.MeterResult.peak_f32] = t1:32
						t1 = mem32[t0 + at.Bus.rms_f32]
						mem32[out_m + at.MeterResult.rms_f32] = t1:32
						t1 = 0
						mem32[out_m + at.MeterResult.clipped_samples] = t1:32
						mem32[out_m + at.MeterResult._pad] = t1:32
						r0 = at.Status.OK
						ret
					end

				// ============================================================================
				// Voice Playback & Control Functions
				// ============================================================================

				// ---- 9. play_pcm ----
				align 16
				play_pcm:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_mx @ abi.s0, sv_desc @ abi.s1, sv_slot @ abi.s2, sv_v @ abi.s3

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
							sv_mx = a0
							sv_desc = a1

							if sv_mx == 0 then
								r0 = 0
							elseif sv_desc == 0 then
								r0 = 0
							else
								t0 = mem64[sv_desc + at.PlayPcmDesc.data]
								t1 = mem64[sv_desc + at.PlayPcmDesc.frames]
								a0 = mem32[sv_desc + at.PlayPcmDesc.sample_rate]
								a1 = mem32[sv_desc + at.PlayPcmDesc.channels]
								if t0 == 0 then
									r0 = 0
								elseif t1 == 0 then
									r0 = 0
								elseif a0 == 0 then
									r0 = 0
								elseif a1 == 0 then
									r0 = 0
								else
									t0 = mem32[sv_desc + at.PlayPcmDesc.bus_id]
									t1 = mem32[sv_mx + at.Mixer.bus_cap]
									if t0 >=u t1 then
										r0 = 0
									else
										// Verify target bus is active
										t1 = at.Bus.SIZE
										t0 *= t1
										t1 = mem64[sv_mx + at.Mixer.buses]
										t0 += t1
										t1 = mem32[t0 + at.Bus.flags]
										t1 &= at.BusFlags.ACTIVE
										if t1 == 0 then
											r0 = 0
										else
											a0 = mem32[sv_desc + at.PlayPcmDesc.format]
											invoke pcm.sample_bytes
											if r0 == 0 then
												r0 = 0
											else
												a0 = sv_mx
												invoke _alloc_voice
												if r0 <s 0 then
													r0 = 0
												else
													sv_slot = r0
													t0 = at.Voice.SIZE
													t0 *= sv_slot
													sv_v = mem64[sv_mx + at.Mixer.voices]
													sv_v += t0

													t0 = at.VoiceFlags.ACTIVE
													t1 = smem32[sv_desc + at.PlayPcmDesc.loop_count]
													if t1 ~= 0 then
														t0 |= at.VoiceFlags.LOOPING
													end
													mem32[sv_v + at.Voice.flags] = t0:32
													mem32[sv_v + at.Voice.loop_rem] = t1:32

													t0 = at.VoiceSourceKind.PCM
													mem32[sv_v + at.Voice.source_kind] = t0:32
													t0 = mem32[sv_desc + at.PlayPcmDesc.bus_id]
													mem32[sv_v + at.Voice.bus_id] = t0:32
													t0 = mem32[sv_desc + at.PlayPcmDesc.format]
													mem32[sv_v + at.Voice.src_format] = t0:32
													t0 = mem32[sv_desc + at.PlayPcmDesc.channels]
													mem32[sv_v + at.Voice.src_channels] = t0:32
													t0 = mem32[sv_desc + at.PlayPcmDesc.sample_rate]
													mem32[sv_v + at.Voice.src_rate] = t0:32
													t0 = at.PanLaw.EQUAL_POWER
													mem32[sv_v + at.Voice.pan_law] = t0:32

													t0 = mem32[sv_desc + at.PlayPcmDesc.gain_f32]
													t1 = t0
													t1 &= _F32_ABS_MASK
													movi @a0, _F32_INF_BITS
													if t1 >=u a0 then
														t0 = 0
													end
													mem32[sv_v + at.Voice.gain_f32] = t0:32
													mem32[sv_v + at.Voice.target_gain_f32] = t0:32
													t0 = mem32[sv_desc + at.PlayPcmDesc.pan_f32]
													t1 = t0
													t1 &= _F32_ABS_MASK
													if t1 >=u a0 then
														t0 = 0
													end
													mem32[sv_v + at.Voice.pan_f32] = t0:32

													t0 = mem32[sv_desc + at.PlayPcmDesc.pitch_f32]
													t1 = t0
													t1 >>= 31
													if t0 == 0 then
														movi @t0, _F32_ONE
													elseif t1 ~= 0 then
														movi @t0, _F32_ONE
													elseif t0 >=u a0 then
														movi @t0, _F32_ONE
													end
													mem32[sv_v + at.Voice.pitch_f32] = t0:32

													t0 = mem64[sv_desc + at.PlayPcmDesc.data]
													mem64[sv_v + at.Voice.src_ptr] = t0
													t1 = mem64[sv_desc + at.PlayPcmDesc.frames]
													mem64[sv_v + at.Voice.src_frames] = t1

													t0 = mem64[sv_desc + at.PlayPcmDesc.loop_end]
													if t0 == 0 then
														t0 = t1
													elseif t0 >u t1 then
														t0 = t1
													end
													mem64[sv_v + at.Voice.loop_end] = t0

													t1 = mem64[sv_desc + at.PlayPcmDesc.loop_start]
													if t1 >=u t0 then
														t1 = 0
													end
													mem64[sv_v + at.Voice.loop_start] = t1

													t0 = mem64[sv_desc + at.PlayPcmDesc.resampler]
													mem64[sv_v + at.Voice.resampler] = t0

													// Build handle = (gen << 32) | (slot + 1)
													r0 = mem32[sv_v + at.Voice.generation]
													r0 <<= 32
													t0 = sv_slot
													t0 += 1
													r0 |= t0
												end
											end
										end
									end
								end
							end
						end
						ret
					end

				// ---- 10. play_stream ----
				align 16
				play_stream:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_mx @ abi.s0, sv_desc @ abi.s1, sv_dec @ abi.s2, sv_v @ abi.s3, sv_slot @ abi.s4

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
							sv_mx = a0
							sv_desc = a1

							if sv_mx == 0 then
								r0 = 0
							elseif sv_desc == 0 then
								r0 = 0
							else
								sv_dec = mem64[sv_desc + at.PlayStreamDesc.decoder]
								if sv_dec == 0 then
									r0 = 0
								else
									t0 = mem64[sv_dec + at.AudioDecoder.ops]
									if t0 == 0 then
										r0 = 0
									else
										t1 = mem64[t0 + at.DecoderOps.read_f32]
										a0 = mem32[sv_dec + at.AudioDecoder.info + at.StreamInfo.format + at.AudioFormat.sample_rate]
										a1 = mem32[sv_dec + at.AudioDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
										if t1 == 0 then
											r0 = 0
										elseif a0 == 0 then
											r0 = 0
										elseif a1 == 0 then
											r0 = 0
										else
											t0 = mem32[sv_desc + at.PlayStreamDesc.bus_id]
											t1 = mem32[sv_mx + at.Mixer.bus_cap]
											if t0 >=u t1 then
												r0 = 0
											else
												t1 = at.Bus.SIZE
												t0 *= t1
												t1 = mem64[sv_mx + at.Mixer.buses]
												t0 += t1
												t1 = mem32[t0 + at.Bus.flags]
												t1 &= at.BusFlags.ACTIVE
												if t1 == 0 then
													r0 = 0
												else
													a0 = sv_mx
													invoke _alloc_voice
													if r0 <s 0 then
														r0 = 0
													else
														sv_slot = r0
														t0 = at.Voice.SIZE
														t0 *= sv_slot
														sv_v = mem64[sv_mx + at.Mixer.voices]
														sv_v += t0

														t0 = at.VoiceFlags.ACTIVE
														t1 = smem32[sv_desc + at.PlayStreamDesc.loop_count]
														if t1 ~= 0 then
															t0 |= at.VoiceFlags.LOOPING
														end
														mem32[sv_v + at.Voice.flags] = t0:32
														mem32[sv_v + at.Voice.loop_rem] = t1:32

														t0 = at.VoiceSourceKind.DECODER
														mem32[sv_v + at.Voice.source_kind] = t0:32
														t0 = mem32[sv_desc + at.PlayStreamDesc.bus_id]
														mem32[sv_v + at.Voice.bus_id] = t0:32
														t0 = at.SampleFormat.F32
														mem32[sv_v + at.Voice.src_format] = t0:32
														t0 = mem32[sv_dec + at.AudioDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
														mem32[sv_v + at.Voice.src_channels] = t0:32
														t0 = mem32[sv_dec + at.AudioDecoder.info + at.StreamInfo.format + at.AudioFormat.sample_rate]
														mem32[sv_v + at.Voice.src_rate] = t0:32
														t0 = at.PanLaw.EQUAL_POWER
														mem32[sv_v + at.Voice.pan_law] = t0:32

														t0 = mem32[sv_desc + at.PlayStreamDesc.gain_f32]
														t1 = t0
														t1 &= _F32_ABS_MASK
														movi @a0, _F32_INF_BITS
														if t1 >=u a0 then
															t0 = 0
														end
														mem32[sv_v + at.Voice.gain_f32] = t0:32
														mem32[sv_v + at.Voice.target_gain_f32] = t0:32
														t0 = mem32[sv_desc + at.PlayStreamDesc.pan_f32]
														t1 = t0
														t1 &= _F32_ABS_MASK
														if t1 >=u a0 then
															t0 = 0
														end
														mem32[sv_v + at.Voice.pan_f32] = t0:32

														t0 = mem32[sv_desc + at.PlayStreamDesc.pitch_f32]
														t1 = t0
														t1 >>= 31
														if t0 == 0 then
															movi @t0, _F32_ONE
														elseif t1 ~= 0 then
															movi @t0, _F32_ONE
														elseif t0 >=u a0 then
															movi @t0, _F32_ONE
														end
														mem32[sv_v + at.Voice.pitch_f32] = t0:32

														mem64[sv_v + at.Voice.src_ptr] = sv_dec
														t0 = mem64[sv_dec + at.AudioDecoder.info + at.StreamInfo.total_frames]
														mem64[sv_v + at.Voice.src_frames] = t0
														t0 = mem64[sv_desc + at.PlayStreamDesc.resampler]
														mem64[sv_v + at.Voice.resampler] = t0

														r0 = mem32[sv_v + at.Voice.generation]
														r0 <<= 32
														t0 = sv_slot
														t0 += 1
														r0 |= t0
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

				// ---- 11. play_callback ----
				align 16
				play_callback:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_mx @ abi.s0, sv_fn @ abi.s1, sv_ctx @ abi.s2, sv_bid @ abi.s3, sv_ch @ abi.s4

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
							sv_mx = a0
							sv_fn = a1
							sv_ctx = a2
							sv_bid:32 = a3:32
							sv_ch = a3
							sv_ch >>= 32

							if sv_mx == 0 then
								r0 = 0
							elseif sv_fn == 0 then
								r0 = 0
							else
								if sv_ch == 0 then
									sv_ch = mem32[sv_mx + at.Mixer.channels]
								end
								t0 = mem32[sv_mx + at.Mixer.bus_cap]
								if sv_bid >=u t0 then
									r0 = 0
								else
									t0 = at.Bus.SIZE
									t0 *= sv_bid
									t1 = mem64[sv_mx + at.Mixer.buses]
									t0 += t1
									t1 = mem32[t0 + at.Bus.flags]
									t1 &= at.BusFlags.ACTIVE
									if t1 == 0 then
										r0 = 0
									else
										a0 = sv_mx
										invoke _alloc_voice
										if r0 <s 0 then
											r0 = 0
										else
											a1 = r0
											t0 = at.Voice.SIZE
											t0 *= a1
											t1 = mem64[sv_mx + at.Mixer.voices]
											t1 += t0 // vptr

											a0 = at.VoiceFlags.ACTIVE
											mem32[t1 + at.Voice.flags] = a0:32
											a0 = at.VoiceSourceKind.CALLBACK
											mem32[t1 + at.Voice.source_kind] = a0:32
											mem32[t1 + at.Voice.bus_id] = sv_bid:32
											a0 = at.SampleFormat.F32
											mem32[t1 + at.Voice.src_format] = a0:32
											mem32[t1 + at.Voice.src_channels] = sv_ch:32
											a0 = mem32[sv_mx + at.Mixer.sample_rate]
											mem32[t1 + at.Voice.src_rate] = a0:32
											a0 = at.PanLaw.EQUAL_POWER
											mem32[t1 + at.Voice.pan_law] = a0:32

											movi @a0, _F32_ONE
											mem32[t1 + at.Voice.gain_f32] = a0:32
											mem32[t1 + at.Voice.target_gain_f32] = a0:32
											mem32[t1 + at.Voice.pitch_f32] = a0:32

											mem64[t1 + at.Voice.src_ptr] = sv_fn
											mem64[t1 + at.Voice.src_ctx] = sv_ctx

											t0 = mem32[t1 + at.Voice.generation]
											t0 <<= 32
											r0 = a1
											r0 += 1
											r0 |= t0
										end
									end
								end
							end
						end
						ret
					end

				// ---- 12. voice_stop ----
				align 16
				voice_stop:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_fade @ abi.s0

						frame save abi.lr, abi.s0, align 16
							sv_fade:32 = a2:32
							invoke _resolve_voice
							if r0 == 0 then
								r0 = at.Status.INVALID
							else
								if sv_fade == 0 then
									a0 := r0
									invoke _deactivate_voice
								else
									t0 = 0
									mem32[r0 + at.Voice.target_gain_f32] = t0:32
									t1 = mem32[r0 + at.Voice.gain_f32]
									if_arch aarch64
										fmov s0, wzr
										fmov s1, @t1:32
										fsub s0, s0, s1
										ucvtf s2, @sv_fade
										fdiv s0, s0, s2
										fmov @t1:32, s0
									elseif_arch x86_64
										xorps xmm0, xmm0
										movd xmm1, @t1:32
										subss xmm0, xmm1
										cvtsi2ss xmm2, @sv_fade
										divss xmm0, xmm2
										movd @t1:32, xmm0
									end
									mem32[r0 + at.Voice.gain_step_f32] = t1:32
									mem32[r0 + at.Voice.gain_ramp_rem] = sv_fade:32
									t0 = mem32[r0 + at.Voice.flags]
									t0 |= at.VoiceFlags.FADE_STOP
									mem32[r0 + at.Voice.flags] = t0:32
								end
								r0 = at.Status.OK
							end
						end
						ret
					end

				// ---- 13. voice_pause ----
				align 16
				voice_pause:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let r0 @ abi.ret0, t0 @ abi.t0
						let sv_p @ abi.s0

						frame save abi.lr, abi.s0, align 16
							sv_p:32 = a2:32
							invoke _resolve_voice
							if r0 == 0 then
								r0 = at.Status.INVALID
							else
								t0 = mem32[r0 + at.Voice.flags]
								if sv_p ~= 0 then
									t0 |= at.VoiceFlags.PAUSED
								else
									t0 &= ~at.VoiceFlags.PAUSED
								end
								mem32[r0 + at.Voice.flags] = t0:32
								r0 = at.Status.OK
							end
						end
						ret
					end

				// ---- 14. voice_set_gain ----
				align 16
				voice_set_gain:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_gain @ abi.s0, sv_ramp @ abi.s1

						frame save abi.lr, abi.s0, abi.s1, align 16
							sv_gain:32 = a2:32
							sv_ramp:32 = a3:32

							t0 = sv_gain
							t0 &= _F32_ABS_MASK
							movi @t1, _F32_INF_BITS
							if t0 >=u t1 then
								r0 = at.Status.INVALID
							else
								invoke _resolve_voice
								if r0 == 0 then
									r0 = at.Status.INVALID
								else
									// Cancel pending fade-stop if caller sets a new gain
									t0 = mem32[r0 + at.Voice.flags]
									t0 &= ~at.VoiceFlags.FADE_STOP
									mem32[r0 + at.Voice.flags] = t0:32

									if sv_ramp == 0 then
										mem32[r0 + at.Voice.gain_f32] = sv_gain:32
										mem32[r0 + at.Voice.target_gain_f32] = sv_gain:32
										t0 = 0
										mem32[r0 + at.Voice.gain_step_f32] = t0:32
										mem32[r0 + at.Voice.gain_ramp_rem] = t0:32
									else
										mem32[r0 + at.Voice.target_gain_f32] = sv_gain:32
										t1 = mem32[r0 + at.Voice.gain_f32]
										if_arch aarch64
											fmov s0, @sv_gain:32
											fmov s1, @t1:32
											fsub s0, s0, s1
											ucvtf s2, @sv_ramp
											fdiv s0, s0, s2
											fmov @t1:32, s0
										elseif_arch x86_64
											movd xmm0, @sv_gain:32
											movd xmm1, @t1:32
											subss xmm0, xmm1
											cvtsi2ss xmm2, @sv_ramp
											divss xmm0, xmm2
											movd @t1:32, xmm0
										end
										mem32[r0 + at.Voice.gain_step_f32] = t1:32
										mem32[r0 + at.Voice.gain_ramp_rem] = sv_ramp:32
									end
									r0 = at.Status.OK
								end
							end
						end
						ret
					end

				// ---- 15. voice_set_pan ----
				align 16
				voice_set_pan:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_pan @ abi.s0, sv_law @ abi.s1

						frame save abi.lr, abi.s0, abi.s1, align 16
							sv_pan:32 = a2:32
							sv_law:32 = a3:32

							t0 = sv_pan
							t0 &= _F32_ABS_MASK
							movi @t1, _F32_INF_BITS
							if t0 >u t1 then
								r0 = at.Status.INVALID
							elseif sv_law >u at.PanLaw.CONSTANT_SUM then
								r0 = at.Status.INVALID
							else
								invoke _resolve_voice
								if r0 == 0 then
									r0 = at.Status.INVALID
								else
									// Clamp pan to [-1.0, +1.0]
									movi @t0, _F32_NEG_ONE
									movi @t1, _F32_ONE
									if_arch aarch64
										fmov s0, @sv_pan:32
										fmov s1, @t0:32
										fmov s2, @t1:32
										fmax s0, s0, s1
										fmin s0, s0, s2
										fmov @sv_pan:32, s0
									elseif_arch x86_64
										movd xmm0, @sv_pan:32
										movd xmm1, @t0:32
										movd xmm2, @t1:32
										maxss xmm0, xmm1
										minss xmm0, xmm2
										movd @sv_pan:32, xmm0
									end
									mem32[r0 + at.Voice.pan_f32] = sv_pan:32
									mem32[r0 + at.Voice.pan_law] = sv_law:32
									r0 = at.Status.OK
								end
							end
						end
						ret
					end

				// ---- 16. voice_set_pitch ----
				align 16
				voice_set_pitch:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_pitch @ abi.s0

						frame save abi.lr, abi.s0, align 16
							sv_pitch:32 = a2:32

							// Require strictly positive finite pitch: 0 < bits < 0x7F800000
							// (also rejects all negative floats, -0.0, +/-Inf, and NaN since bit 31 >= 0x80000000)
							movi @t1, _F32_INF_BITS
							if sv_pitch == 0 then
								r0 = at.Status.INVALID
							elseif sv_pitch >=u t1 then
								r0 = at.Status.INVALID
							else
								invoke _resolve_voice
								if r0 == 0 then
									r0 = at.Status.INVALID
								else
									mem32[r0 + at.Voice.pitch_f32] = sv_pitch:32
									r0 = at.Status.OK
								end
							end
						end
						ret
					end

				// ---- 17. voice_set_aux ----
				align 16
				voice_set_aux:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_mx @ abi.s0, sv_aux @ abi.s1, sv_gain @ abi.s2

						frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
							sv_mx = a0
							sv_aux:32 = a2:32
							sv_gain:32 = a3:32

							t0 = sv_gain
							t0 &= _F32_ABS_MASK
							movi @t1, _F32_INF_BITS
							if sv_mx == 0 then
								r0 = at.Status.INVALID
							elseif t0 >=u t1 then
								r0 = at.Status.INVALID
							else
								t0 = mem32[sv_mx + at.Mixer.bus_cap]
								if sv_aux >=u t0 then
									r0 = at.Status.INVALID
								else
									invoke _resolve_voice
									if r0 == 0 then
										r0 = at.Status.INVALID
									else
										mem32[r0 + at.Voice.aux_bus_id] = sv_aux:32
										mem32[r0 + at.Voice.aux_send_f32] = sv_gain:32
										r0 = at.Status.OK
									end
								end
							end
						end
						ret
					end

				// ---- 18. voice_set_channel_gains ----
				align 16
				voice_set_channel_gains:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0
						let sv_gains @ abi.s0, sv_flags @ abi.s1

						frame save abi.lr, abi.s0, abi.s1, align 16
							sv_gains = a2
							sv_flags:32 = a3:32
							if sv_flags ~= 0 then
								r0 = at.Status.INVALID
							else
								invoke _resolve_voice
								if r0 == 0 then
									r0 = at.Status.INVALID
								else
									mem64[r0 + at.Voice.chan_gains] = sv_gains
									t0 = mem32[r0 + at.Voice.flags]
									if sv_gains ~= 0 then
										t0 |= at.VoiceFlags.SPATIAL
									else
										t0 &= ~at.VoiceFlags.SPATIAL
									end
									mem32[r0 + at.Voice.flags] = t0:32
									r0 = at.Status.OK
								end
							end
						end
						ret
					end

				// ---- 19. voice_set_priority ----
				align 16
				voice_set_priority:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let r0 @ abi.ret0
						let sv_prio @ abi.s0

						frame save abi.lr, abi.s0, align 16
							sv_prio:32 = a2:32
							invoke _resolve_voice
							if r0 == 0 then
								r0 = at.Status.INVALID
							else
								mem32[r0 + at.Voice.priority] = sv_prio:32
								r0 = at.Status.OK
							end
						end
						ret
					end

				// ---- 20. voice_set_start_delay ----
				align 16
				voice_set_start_delay:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let r0 @ abi.ret0
						let sv_delay @ abi.s0

						frame save abi.lr, abi.s0, align 16
							sv_delay:32 = a2:32
							invoke _resolve_voice
							if r0 == 0 then
								r0 = at.Status.INVALID
							else
								mem32[r0 + at.Voice.start_delay] = sv_delay:32
								r0 = at.Status.OK
							end
						end
						ret
					end

				// ---- 18. voice_is_active ----
				align 16
				voice_is_active:
					do
						let r0 @ abi.ret0

						frame save abi.lr, align 16
							invoke _resolve_voice
							if r0 ~= 0 then
								r0 = 1
							end
						end
						ret
					end

				// ---- 19. active_voice_count ----
				align 16
				active_voice_count:
					do
						let mx @ abi.arg0, r0 @ abi.ret0
						let t0 @ abi.t0, t1 @ abi.t1, a1 @ abi.arg1

						if mx == 0 then
							r0 = 0
							ret
						end
						a1 = mem32[mx + at.Mixer.voice_cap]
						t0 = mem64[mx + at.Mixer.voices]
						r0 = 0
						while a1 ~= 0 do
							t1 = mem32[t0 + at.Voice.flags]
							t1 &= at.VoiceFlags.ACTIVE
							if t1 ~= 0 then
								r0 += 1
							end
							t0 += at.Voice.SIZE
							a1 -= 1
						end
						ret
					end

				// ---- 20. find_quietest_voice ----
				align 16
				find_quietest_voice:
					do
						let a0 @ abi.arg0, r0 @ abi.ret0
						let t0 @ abi.t0, t1 @ abi.t1
						let sv_vptr @ abi.s0, sv_cap @ abi.s1, sv_idx @ abi.s2, sv_best_h @ abi.s3, sv_best_g @ abi.s4

						frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
							if a0 == 0 then
								r0 = 0
							else
								sv_cap = mem32[a0 + at.Mixer.voice_cap]
								sv_vptr = mem64[a0 + at.Mixer.voices]
								sv_idx = 0
								sv_best_h = 0
								sv_best_g = -1

								while sv_idx <u sv_cap do
									t0 = mem32[sv_vptr + at.Voice.flags]
									t0 &= at.VoiceFlags.ACTIVE
									if t0 ~= 0 then
										// Lexicographic key: (priority << 32) | abs(gain_f32)
										t1 = mem32[sv_vptr + at.Voice.priority]
										t1 <<= 32
										t0 = mem32[sv_vptr + at.Voice.gain_f32]
										t0 &= _F32_ABS_MASK
										t1 |= t0
										if sv_best_h == 0 then
											sv_best_g = t1
											t0 = mem32[sv_vptr + at.Voice.generation]
											t0 <<= 32
											sv_best_h = sv_idx
											sv_best_h += 1
											sv_best_h |= t0
										elseif t1 <u sv_best_g then
											sv_best_g = t1
											t0 = mem32[sv_vptr + at.Voice.generation]
											t0 <<= 32
											sv_best_h = sv_idx
											sv_best_h += 1
											sv_best_h |= t0
										end
									end
									sv_vptr += at.Voice.SIZE
									sv_idx += 1
								end
								r0 := sv_best_h
							end
						end
						ret
					end

				// ============================================================================
				// Rendering Engine
				// ============================================================================

				// ---- 21. render_f32 ----
				align 16
				render_f32:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_mx @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_blk @ abi.s3, sv_idx @ abi.s4

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(total_frames: u64, max_blk: u64, blk_samples: u64, scratch_ptr: u64, any_solo: u64, bus_ptr: u64, meter_tmp: u8[16], bus_gain: u64, bus_step: u64, bus_target: u64, bus_ramp: u64, v_delay: u64), align 16
							sv_mx = a0
							sv_dst = a1
							sv_rem:32 = a2:32
							mem64[stack + frame.total_frames] = sv_rem

							if sv_mx == 0 then
								r0 = at.Status.INVALID
							elseif sv_rem == 0 then
								r0 = 0
							elseif sv_dst == 0 then
								r0 = at.Status.INVALID
							else
								// Compute max_blk = work_floats / ((bus_cap + 1) * channels)
								a1 = mem32[sv_mx + at.Mixer.bus_cap]
								a1 += 1
								t0 = mem32[sv_mx + at.Mixer.channels]
								a1 *= t0
								a0 = mem64[sv_mx + at.Mixer.work_floats]
								invoke _udiv64
								if r0 == 0 then
									r0 = at.Status.BUFFER
								else
									mem64[stack + frame.max_blk] = r0

									while sv_rem ~= 0 do
										sv_blk = sv_rem
										t0 = mem64[stack + frame.max_blk]
										if sv_blk >u t0 then
											sv_blk = t0
										end

										t0 = mem32[sv_mx + at.Mixer.channels]
										t0 *= sv_blk
										mem64[stack + frame.blk_samples] = t0

										// Step 1: Partition work_buf into bus_cap bus buffers + 1 scratch buffer, zero active buses, detect SOLO
										t1 = t0
										t1 <<= 2 // bytes per buffer
										a0 = mem64[sv_mx + at.Mixer.work_buf]
										a1 = mem64[sv_mx + at.Mixer.buses]
										a2 = mem32[sv_mx + at.Mixer.bus_cap]
										a3 = 0 // any_solo
										sv_idx = 0
										while sv_idx <u a2 do
											mem64[a1 + at.Bus.buf_ptr] = a0
											t0 = mem32[a1 + at.Bus.flags]
											// Clear internal pass-through solo flag (bit 4 = 0x10)
											t1 = 0x10
											t1 = ~t1
											t0 &= t1
											mem32[a1 + at.Bus.flags] = t0:32
											t1 = t0
											t1 &= at.BusFlags.ACTIVE
											if t1 ~= 0 then
												if sv_idx ~= 0 then
													t1 = t0
													t1 &= at.BusFlags.SOLO
													if t1 ~= 0 then
														a3 = 1
													end
												end
												// Zero this bus buffer
												mem64[stack + frame.any_solo] = a3
												t0 = a0
												t1 = mem64[stack + frame.blk_samples]
												a3 = 0
												while t1 ~= 0 do
													mem32[t0] = a3:32
													t0 += 4
													t1 -= 1
												end
												a3 = mem64[stack + frame.any_solo]
											end
											t1 = mem64[stack + frame.blk_samples]
											t1 <<= 2
											a0 += t1
											a1 += at.Bus.SIZE
											sv_idx += 1
										end
										mem64[stack + frame.scratch_ptr] = a0
										mem64[stack + frame.any_solo] = a3

										// Step 2: Render and mix all active, unpaused voices
										sv_idx = 0
										t0 = mem32[sv_mx + at.Mixer.voice_cap]
										while sv_idx <u t0 do
											t0 = at.Voice.SIZE
											t0 *= sv_idx
											t1 = mem64[sv_mx + at.Mixer.voices]
											t0 += t1 // vptr
											t1 = mem32[t0 + at.Voice.flags]
											a0 = t1
											a0 &= at.VoiceFlags.ACTIVE
											if a0 ~= 0 then
												a0 = t1
												a0 &= at.VoiceFlags.PAUSED
												if a0 == 0 then
													a0 = mem32[t0 + at.Voice.start_delay]
													if a0 >=u sv_blk then
														a0 -= sv_blk
														mem32[t0 + at.Voice.start_delay] = a0:32
													else
														mem64[stack + frame.v_delay] = a0
														if a0 ~= 0 then
															t1 = 0
															mem32[t0 + at.Voice.start_delay] = t1:32
														end
														a3 = sv_blk
														a3 -= a0
														a1 = t0 // vptr
														a0 = sv_mx
														a2 = mem64[stack + frame.scratch_ptr]
														t1 = mem32[a1 + at.Voice.source_kind]
														if t1 == at.VoiceSourceKind.PCM then
															invoke _pull_pcm_voice
														elseif t1 == at.VoiceSourceKind.DECODER then
															invoke _pull_stream_voice
														elseif t1 == at.VoiceSourceKind.CALLBACK then
															invoke _pull_stream_voice
														end

														// Mix pulled (sv_blk - delay) frames into bus/aux starting at frame offset delay
														t0 = at.Voice.SIZE
														t0 *= sv_idx
														t1 = mem64[sv_mx + at.Mixer.voices]
														t0 += t1
														a0 = sv_mx
														a1 = t0
														a2 = mem64[stack + frame.scratch_ptr]
														t1 = mem64[stack + frame.v_delay]
														a3 = sv_blk
														a3 -= t1
														t1 <<= 32
														a3 |= t1
														invoke _mix_voice_to_buses
													end
												end
											end
											sv_idx += 1
											t0 = mem32[sv_mx + at.Mixer.voice_cap]
										end

										// Step 3: Walk buses top-down from bus_cap - 1 down to 0 (DAG order)
										sv_idx = mem32[sv_mx + at.Mixer.bus_cap]
										while sv_idx ~= 0 do
											sv_idx -= 1
											t0 = at.Bus.SIZE
											t0 *= sv_idx
											t1 = mem64[sv_mx + at.Mixer.buses]
											t0 += t1
											mem64[stack + frame.bus_ptr] = t0

											t1 = mem32[t0 + at.Bus.flags]
											t1 &= at.BusFlags.ACTIVE
											if t1 ~= 0 then
												// Pluggable bus insert FX
												a3 = mem64[t0 + at.Bus.fx_fn]
												if a3 ~= 0 then
													t1 = mem32[t0 + at.Bus.flags]
													t1 &= at.BusFlags.BYPASS_FX
													if t1 == 0 then
														a0 = mem64[t0 + at.Bus.fx_ctx]
														a1 = mem64[t0 + at.Bus.buf_ptr]
														a2 = sv_blk
														t1 = a3
														a3 = mem32[sv_mx + at.Mixer.channels]
														invoke_ind @t1 // advise:contract _cb_fx_fn
													end
												end

												// Apply bus gain ramp
												t0 = mem64[stack + frame.bus_ptr]
												a0 = mem32[t0 + at.Bus.gain_f32]
												a1 = mem32[t0 + at.Bus.gain_ramp_rem]
												if a1 == 0 then
													movi @t1, _F32_ONE
													if a0 ~= t1 then
														a2 = a0
														a0 = mem64[t0 + at.Bus.buf_ptr]
														a1 = mem64[stack + frame.blk_samples]
														invoke pcm.scale_f32
													end
												else
													mem64[stack + frame.bus_gain] = a0
													mem64[stack + frame.bus_ramp] = a1
													a2 = mem32[t0 + at.Bus.gain_step_f32]
													mem64[stack + frame.bus_step] = a2
													a2 = mem32[t0 + at.Bus.target_gain_f32]
													mem64[stack + frame.bus_target] = a2

													a0 = mem64[t0 + at.Bus.buf_ptr]
													a1 = sv_blk
													a2 = mem32[sv_mx + at.Mixer.channels]
													while a1 ~= 0 do
														a3 = mem64[stack + frame.bus_gain]
														if_arch aarch64
															fmov s1, @a3:32
														elseif_arch x86_64
															movd xmm1, @a3:32
														end
														t1 = a2
														while t1 ~= 0 do
															if_arch aarch64
																ldr s0, [@a0]
																fmul s0, s0, s1
																str s0, [@a0]
															elseif_arch x86_64
																movss xmm0, dword [@a0]
																mulss xmm0, xmm1
																movss dword [@a0], xmm0
															end
															a0 += 4
															t1 -= 1
														end

														t1 = mem64[stack + frame.bus_ramp]
														if t1 ~= 0 then
															t1 -= 1
															mem64[stack + frame.bus_ramp] = t1
															if t1 == 0 then
																a3 = mem64[stack + frame.bus_target]
																mem64[stack + frame.bus_gain] = a3
																a3 = 0
																mem64[stack + frame.bus_step] = a3
															else
																a3 = mem64[stack + frame.bus_gain]
																r0 = mem64[stack + frame.bus_step]
																if_arch aarch64
																	fmov s0, @a3:32
																	fmov s2, @r0:32
																	fadd s0, s0, s2
																	fmov @a3:32, s0
																elseif_arch x86_64
																	movd xmm0, @a3:32
																	movd xmm2, @r0:32
																	addss xmm0, xmm2
																	movd @a3:32, xmm0
																end
																mem64[stack + frame.bus_gain] = a3
															end
														end
														a1 -= 1
													end

													t0 = mem64[stack + frame.bus_ptr]
													a0 = mem64[stack + frame.bus_gain]
													mem32[t0 + at.Bus.gain_f32] = a0:32
													a0 = mem64[stack + frame.bus_step]
													mem32[t0 + at.Bus.gain_step_f32] = a0:32
													a0 = mem64[stack + frame.bus_ramp]
													mem32[t0 + at.Bus.gain_ramp_rem] = a0:32
												end

												// Compute bus peak & RMS meter
												t0 = mem64[stack + frame.bus_ptr]
												a0 = mem64[t0 + at.Bus.buf_ptr]
												a1 = mem64[stack + frame.blk_samples]
												addr_stack @a2, frame.meter_tmp
												invoke pcm.meter_f32
												t0 = mem64[stack + frame.bus_ptr]
												a0 = mem32[stack + frame.meter_tmp + at.MeterResult.peak_f32]
												mem32[t0 + at.Bus.peak_f32] = a0:32
												a0 = mem32[stack + frame.meter_tmp + at.MeterResult.rms_f32]
												mem32[t0 + at.Bus.rms_f32] = a0:32

												// Route submix bus (bus_id > 0) to parent bus if not muted & passes solo
												if sv_idx ~= 0 then
													t1 = mem32[t0 + at.Bus.flags]
													a0 = t1
													a0 &= at.BusFlags.MUTED
													if a0 == 0 then
														a1 = 1
														a2 = mem64[stack + frame.any_solo]
														if a2 ~= 0 then
															a0 = at.BusFlags.SOLO | 0x10
															a0 &= t1
															if a0 == 0 then
																a1 = 0
															end
														end
														if a1 ~= 0 then
															a2 = mem32[t0 + at.Bus.parent_bus]
															a3 = at.Bus.SIZE
															a2 *= a3
															a3 = mem64[sv_mx + at.Mixer.buses]
															a2 += a3
															a3 = mem32[a2 + at.Bus.flags]
															t1 = a3
															t1 &= at.BusFlags.ACTIVE
															if t1 ~= 0 then
																// Propagate solo-child pass-through upward so soloed child submix reaches Master
																a3 |= 0x10
																mem32[a2 + at.Bus.flags] = a3:32
																a0 = mem64[a2 + at.Bus.buf_ptr]
																a1 = mem64[t0 + at.Bus.buf_ptr]
																a2 = mem64[stack + frame.blk_samples]
																movi @a3, _F32_ONE
																invoke pcm.mix_add_f32
															end
														end
													end
												end
											end
										end

										// Step 4: Master bus 0 gain, optional soft-clip limiter, copy to dst
										t0 = mem64[sv_mx + at.Mixer.buses] // bus 0
										t1 = mem32[t0 + at.Bus.flags]
										t1 &= at.BusFlags.MUTED
										if t1 ~= 0 then
											a0 = sv_dst
											a1 = mem64[stack + frame.blk_samples]
											t1 = 0
											while a1 ~= 0 do
												mem32[a0] = t1:32
												a0 += 4
												a1 -= 1
											end
										else
											a0 = mem64[t0 + at.Bus.buf_ptr]
											a1 = mem64[stack + frame.blk_samples]
											a2 = mem32[sv_mx + at.Mixer.master_gain_f32]
											movi @t1, _F32_ONE
											if a2 ~= t1 then
												invoke pcm.scale_f32
											end

											t1 = mem32[sv_mx + at.Mixer.limiter_on]
											if t1 ~= 0 then
												t0 = mem64[sv_mx + at.Mixer.buses]
												a0 = mem64[t0 + at.Bus.buf_ptr]
												a1 = mem64[stack + frame.blk_samples]
												invoke pcm.soft_clip_f32
											end

											t0 = mem64[sv_mx + at.Mixer.buses]
											a0 = mem64[t0 + at.Bus.buf_ptr]
											if sv_dst ~= a0 then
												a1 = sv_dst
												a2 = mem64[stack + frame.blk_samples]
												while a2 ~= 0 do
													t1 = mem32[a0]
													mem32[a1] = t1:32
													a0 += 4
													a1 += 4
													a2 -= 1
												end
											end
										end

										// Advance total_rendered, dst pointer, and remaining frames
										t0 = mem64[sv_mx + at.Mixer.total_rendered]
										t0 += sv_blk
										mem64[sv_mx + at.Mixer.total_rendered] = t0

										t0 = mem64[stack + frame.blk_samples]
										t0 <<= 2
										sv_dst += t0
										sv_rem -= sv_blk
									end

									r0 = mem64[stack + frame.total_frames]
								end
							end
						end
						ret
					end

				// ---- 22. render_i16 ----
				align 16
				render_i16:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						let sv_mx @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_max @ abi.s3, sv_blk @ abi.s4

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(total_frames: u64, cdesc: u8[at.ConvertDesc.SIZE]), align 16
							sv_mx = a0
							sv_dst = a1
							sv_rem:32 = a2:32
							mem64[stack + frame.total_frames] = sv_rem

							if sv_mx == 0 then
								r0 = at.Status.INVALID
							elseif sv_rem == 0 then
								r0 = 0
							elseif sv_dst == 0 then
								r0 = at.Status.INVALID
							else
								// Compute max_blk = work_floats / ((bus_cap + 1) * channels)
								a1 = mem32[sv_mx + at.Mixer.bus_cap]
								a1 += 1
								t0 = mem32[sv_mx + at.Mixer.channels]
								a1 *= t0
								a0 = mem64[sv_mx + at.Mixer.work_floats]
								invoke _udiv64
								if r0 == 0 then
									r0 = at.Status.BUFFER
								else
									sv_max = r0
									while sv_rem ~= 0 do
										sv_blk = sv_rem
										if sv_blk >u sv_max then
											sv_blk = sv_max
										end

										// Render one sub-block directly into work_buf (bus 0 buffer, zero-copy)
										a0 = sv_mx
										a1 = mem64[sv_mx + at.Mixer.work_buf]
										a2 = sv_blk
										invoke render_f32
										if r0 <s 0 then
											break
										end

										// Convert work_buf (F32) -> sv_dst (I16) with optional TPDF dither
										t0 = mem64[sv_mx + at.Mixer.work_buf]
										mem64[stack + frame.cdesc + at.ConvertDesc.src] = t0
										mem64[stack + frame.cdesc + at.ConvertDesc.dst] = sv_dst
										t1 = mem32[sv_mx + at.Mixer.channels]
										t1 *= sv_blk
										mem64[stack + frame.cdesc + at.ConvertDesc.samples] = t1
										t0 = at.SampleFormat.F32
										mem32[stack + frame.cdesc + at.ConvertDesc.src_fmt] = t0:32
										t0 = at.SampleFormat.I16
										mem32[stack + frame.cdesc + at.ConvertDesc.dst_fmt] = t0:32
										t0 = mem32[sv_mx + at.Mixer.dither_on]
										mem32[stack + frame.cdesc + at.ConvertDesc.dither] = t0:32
										t0 = 0
										mem32[stack + frame.cdesc + at.ConvertDesc._pad] = t0:32
										t0 = sv_mx
										t0 += at.Mixer.rng_state
										mem64[stack + frame.cdesc + at.ConvertDesc.rng_state] = t0

										addr_stack @a0, frame.cdesc
										invoke pcm.convert
										if r0 ~= at.Status.OK then
											break
										end

										t1 = mem32[sv_mx + at.Mixer.channels]
										t1 *= sv_blk
										t1 <<= 1 // 2 bytes per i16 sample
										sv_dst += t1
										sv_rem -= sv_blk
									end

									if sv_rem == 0 then
										r0 = mem64[stack + frame.total_frames]
									end
								end
							end
						end
						ret
					end

				end
