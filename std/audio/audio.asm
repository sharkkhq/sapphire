// std/audio/audio.asm — Layer 1: Unified Prefix-Free Audio Umbrella API
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes emitted on import.
// Callers register and emit only the codecs they link, paying zero bytes for unused codecs.

module_version 1, 0, 0

import "types.asm" as at
import "pcm.asm" as pcm
import "stream.asm" as astream
import "mixer.asm" as mx

// ============================================================================
// Zero-Byte Prefix-Free Re-Exports
// ============================================================================

// PCM
alias sample_bytes         = pcm.sample_bytes
alias format_init          = pcm.format_init
alias convert              = pcm.convert
alias meter_f32            = pcm.meter_f32
alias build_channel_matrix = pcm.build_channel_matrix
alias matrix_mix_f32       = pcm.matrix_mix_f32
alias fill_silence         = pcm.fill_silence

// Streaming
alias mem_source_init    = astream.mem_source_init
alias mem_sink_init      = astream.mem_sink_init
alias byte_ring_init     = astream.byte_ring_init
alias byte_ring_push     = astream.byte_ring_push
alias byte_ring_finish   = astream.byte_ring_finish
alias pcm_ring_init      = astream.pcm_ring_init
alias pcm_ring_write     = astream.pcm_ring_write
alias pcm_ring_read      = astream.pcm_ring_read
alias pcm_ring_available = astream.pcm_ring_available
alias pcm_ring_writable  = astream.pcm_ring_writable

// Mixer
alias mixer_init         = mx.init
alias set_master_gain    = mx.set_master_gain
alias set_master_flags   = mx.set_master_flags
alias bus_configure      = mx.bus_configure
alias bus_set_gain       = mx.bus_set_gain
alias bus_set_flags      = mx.bus_set_flags
alias bus_set_effect     = mx.bus_set_effect
alias bus_get_meter      = mx.bus_get_meter
alias play_pcm           = mx.play_pcm
alias play_stream        = mx.play_stream
alias play_callback      = mx.play_callback
alias voice_stop         = mx.voice_stop
alias voice_pause        = mx.voice_pause
alias voice_set_gain     = mx.voice_set_gain
alias voice_set_pan      = mx.voice_set_pan
alias voice_set_pitch    = mx.voice_set_pitch
alias voice_set_aux           = mx.voice_set_aux
alias voice_set_channel_gains = mx.voice_set_channel_gains
alias voice_set_priority      = mx.voice_set_priority
alias voice_set_start_delay   = mx.voice_set_start_delay
alias voice_is_active         = mx.voice_is_active
alias active_voice_count = mx.active_voice_count
alias render_f32         = mx.render_f32
alias render_i16         = mx.render_i16

// ============================================================================
// Descriptor Structs (Caller-Owned, C Layout, Static Assertions)
// ============================================================================

struct OpenDesc, layout=c
	src:          ptr
	reg:          ptr
	ops_override: ptr
	state_buf:    ptr
	scratch:      at.ScratchSlice
end

assert OpenDesc.SIZE == 48
assert OpenDesc.ALIGN == 8
assert OpenDesc.src == 0
assert OpenDesc.reg == 8
assert OpenDesc.ops_override == 16
assert OpenDesc.state_buf == 24
assert OpenDesc.scratch == 32

struct EncodeOpenDesc, layout=c
	sink:         ptr
	reg:          ptr
	ops_override: ptr
	state_buf:    ptr
	cfg:          ptr
	scratch:      at.ScratchSlice
end

assert EncodeOpenDesc.SIZE == 56
assert EncodeOpenDesc.ALIGN == 8
assert EncodeOpenDesc.sink == 0
assert EncodeOpenDesc.reg == 8
assert EncodeOpenDesc.ops_override == 16
assert EncodeOpenDesc.state_buf == 24
assert EncodeOpenDesc.cfg == 32
assert EncodeOpenDesc.scratch == 40

// ============================================================================
// Magic Constants (Little-Endian)
// ============================================================================

_MAGIC_RIFF = 0x46464952
_MAGIC_RF64 = 0x34364652
_MAGIC_WAVE = 0x45564157
_MAGIC_FORM = 0x4D524F46
_MAGIC_AIFF = 0x46464941
_MAGIC_AIFC = 0x43464941
_MAGIC_SND  = 0x646E732E
_MAGIC_FLAC = 0x43614C66
_MAGIC_QOAF = 0x66616F71
_MAGIC_OGGS = 0x5367674F
_MAGIC_VORB = 0x62726F76
_MAGIC_IS   = 0x7369
_MAGIC_OPUS = 0x7375704F
_MAGIC_HEAD = 0x64616548
_MAGIC_OFLC = 0x43414C46

// ============================================================================
// Typed Callback Contracts for Pluggable Codec Dispatch
// ============================================================================

contract _cb_probe
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_net 0
	end

	contract _cb_open4
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_net 0
		end

		contract _cb_io3
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_net 0
			end

			contract _cb_seek
				callback
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_net 0
				end

				contract _cb_status1
					callback
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_net 0
					end

					// ============================================================================
					// Public Umbrella Contracts (18 functions, all <= 4 GP args, Hydro FFI)
					// ============================================================================

					// hydro: function registry_init_decoders(reg: *at.CodecRegistry, slots: *u64, cap: u32): i32
					contract registry_init_decoders
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.t0, flags
						stack_max 0
						stack_net 0
					end

					// hydro: function registry_init_encoders(reg: *at.CodecRegistry, slots: *u64, cap: u32): i32
					contract registry_init_encoders
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.t0, flags
						stack_max 0
						stack_net 0
					end

					// hydro: function register_decoder(reg: *at.CodecRegistry, ops: *const at.DecoderOps): i32
					contract register_decoder
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
						stack_max 32
						stack_net 0
					end

					// hydro: function register_encoder(reg: *at.CodecRegistry, ops: *const at.EncoderOps): i32
					contract register_encoder
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
						stack_max 32
						stack_net 0
					end

					// hydro: function find_decoder(reg: *const at.CodecRegistry, codec_id: u32): *const at.DecoderOps
					contract find_decoder
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
						stack_max 0
						stack_net 0
					end

					// hydro: function find_encoder(reg: *const at.CodecRegistry, codec_id: u32): *const at.EncoderOps
					contract find_encoder
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
						stack_max 0
						stack_net 0
					end

					// hydro: function probe_bytes(head: *const u8, len: usize): u32
					contract probe_bytes
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
						stack_max 0
						stack_net 0
					end

					// hydro: function probe_registry(reg: *const at.CodecRegistry, head: *const u8, len: usize): *const at.DecoderOps
					contract probe_registry
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 96
						stack_net 0
					end

					// hydro: function open(dec: *at.AudioDecoder, desc: *const OpenDesc): i32
					contract open
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 256
						stack_net 0
					end

					// hydro: function info(dec: *const at.AudioDecoder, out_info: *at.StreamInfo): i32
					contract info
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.arg0, abi.t0, abi.t1, flags
						stack_max 0
						stack_net 0
					end

					// hydro: function read_f32(dec: *at.AudioDecoder, dst: *f32, max_frames: u32): isize
					contract read_f32
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 48
						stack_net 0
					end

					// hydro: function read_i16(dec: *at.AudioDecoder, dst: *i16, max_frames: u32): isize
					contract read_i16
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 1248
						stack_net 0
					end

					// hydro: function seek(dec: *at.AudioDecoder, frame_idx: u64): i32
					contract seek
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 48
						stack_net 0
					end

					// hydro: function reset(dec: *at.AudioDecoder): i32
					contract reset
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 48
						stack_net 0
					end

					// hydro: function encode_open(enc: *at.AudioEncoder, desc: *const EncodeOpenDesc): i32
					contract encode_open
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 128
						stack_net 0
					end

					// hydro: function encode_f32(enc: *at.AudioEncoder, src: *const f32, frames: u32): isize
					contract encode_f32
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 736
						stack_net 0
					end

					// hydro: function encode_i16(enc: *at.AudioEncoder, src: *const i16, frames: u32): isize
					contract encode_i16
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 1248
						stack_net 0
					end

					// hydro: function encode_finish(enc: *at.AudioEncoder): i32
					contract encode_finish
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 48
						stack_net 0
					end

					// ============================================================================
					// Implementation
					// ============================================================================

					region text, align=16

					// ---- 1. registry_init_decoders(reg, slots, cap) -> Status ----
					registry_init_decoders:
						do
							let reg @ abi.arg0, slots @ abi.arg1, cap @ abi.arg2
							let t0 @ abi.t0, r0 @ abi.ret0
							if reg == 0 then
								r0 = at.Status.INVALID
								ret
							end
							if cap:32 ~= 0 then
								if slots == 0 then
									r0 = at.Status.INVALID
									ret
								end
							end
							mem64[reg + at.CodecRegistry.decoders] = slots
							t0:32 = 0
							mem32[reg + at.CodecRegistry.dec_count] = t0:32
							mem32[reg + at.CodecRegistry.dec_cap] = cap:32
							r0 = at.Status.OK
							ret
						end

					// ---- 2. registry_init_encoders(reg, slots, cap) -> Status ----
					registry_init_encoders:
						do
							let reg @ abi.arg0, slots @ abi.arg1, cap @ abi.arg2
							let t0 @ abi.t0, r0 @ abi.ret0
							if reg == 0 then
								r0 = at.Status.INVALID
								ret
							end
							if cap:32 ~= 0 then
								if slots == 0 then
									r0 = at.Status.INVALID
									ret
								end
							end
							mem64[reg + at.CodecRegistry.encoders] = slots
							t0:32 = 0
							mem32[reg + at.CodecRegistry.enc_count] = t0:32
							mem32[reg + at.CodecRegistry.enc_cap] = cap:32
							r0 = at.Status.OK
							ret
						end

					// ---- 3. register_decoder(reg, ops) -> Status ----
					register_decoder:
						do
							let reg @ abi.arg0, ops @ abi.arg1, slots @ abi.arg2, idx @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let s_reg @ abi.s0
							if reg == 0 then
								r0 = at.Status.INVALID
								ret
							end
							if ops == 0 then
								r0 = at.Status.INVALID
								ret
							end
							t0 = mem32[ops + at.DecoderOps.codec_id]
							if t0:32 == 0 then
								r0 = at.Status.INVALID
								ret
							end
							slots = mem64[reg + at.CodecRegistry.decoders]
							if slots == 0 then
								r0 = at.Status.INVALID
								ret
							end
							frame save abi.s0, align 16
								s_reg := reg
								t0 = mem32[s_reg + at.CodecRegistry.dec_count]
								idx = 0
								while idx:32 <u t0:32 do
									t1 = mem64[slots + idx * 8]
									if t1 == ops then
										r0 = at.Status.OK
										goto .rd_done
									end
									if t1 ~= 0 then
										t1 = mem32[t1 + at.DecoderOps.codec_id]
										r0 = mem32[ops + at.DecoderOps.codec_id]
										if t1:32 == r0:32 then
											mem64[slots + idx * 8] = ops
											r0 = at.Status.OK
											goto .rd_done
										end
									end
									idx:32 += 1
								end
								t1 = mem32[s_reg + at.CodecRegistry.dec_cap]
								if t0:32 >=u t1:32 then
									r0 = at.Status.OVERFLOW
									goto .rd_done
								end
								t1 := t0
								t1 <<= 3
								mem64[slots + t1] = ops
								t0:32 += 1
								mem32[s_reg + at.CodecRegistry.dec_count] = t0:32
								r0 = at.Status.OK
								.rd_done:
							end
							ret
						end

					// ---- 4. register_encoder(reg, ops) -> Status ----
					register_encoder:
						do
							let reg @ abi.arg0, ops @ abi.arg1, slots @ abi.arg2, idx @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let s_reg @ abi.s0
							if reg == 0 then
								r0 = at.Status.INVALID
								ret
							end
							if ops == 0 then
								r0 = at.Status.INVALID
								ret
							end
							t0 = mem32[ops + at.EncoderOps.codec_id]
							if t0:32 == 0 then
								r0 = at.Status.INVALID
								ret
							end
							slots = mem64[reg + at.CodecRegistry.encoders]
							if slots == 0 then
								r0 = at.Status.INVALID
								ret
							end
							frame save abi.s0, align 16
								s_reg := reg
								t0 = mem32[s_reg + at.CodecRegistry.enc_count]
								idx = 0
								while idx:32 <u t0:32 do
									t1 = mem64[slots + idx * 8]
									if t1 == ops then
										r0 = at.Status.OK
										goto .re_done
									end
									if t1 ~= 0 then
										t1 = mem32[t1 + at.EncoderOps.codec_id]
										r0 = mem32[ops + at.EncoderOps.codec_id]
										if t1:32 == r0:32 then
											mem64[slots + idx * 8] = ops
											r0 = at.Status.OK
											goto .re_done
										end
									end
									idx:32 += 1
								end
								t1 = mem32[s_reg + at.CodecRegistry.enc_cap]
								if t0:32 >=u t1:32 then
									r0 = at.Status.OVERFLOW
									goto .re_done
								end
								t1 := t0
								t1 <<= 3
								mem64[slots + t1] = ops
								t0:32 += 1
								mem32[s_reg + at.CodecRegistry.enc_count] = t0:32
								r0 = at.Status.OK
								.re_done:
							end
							ret
						end

					// ---- 5. find_decoder(reg, codec_id) -> *const DecoderOps | 0 ----
					find_decoder:
						do
							let reg @ abi.arg0, cid @ abi.arg1
							let slots @ abi.arg2, cnt @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							if reg == 0 then
								r0 = 0
								ret
							end
							if cid:32 == 0 then
								r0 = 0
								ret
							end
							slots = mem64[reg + at.CodecRegistry.decoders]
							cnt = mem32[reg + at.CodecRegistry.dec_count]
							if slots == 0 then
								r0 = 0
								ret
							end
							t0 = 0
							while t0 <u cnt do
								t1 = mem64[slots + t0 * 8]
								if t1 ~= 0 then
									r0:32 = mem32[t1 + at.DecoderOps.codec_id]
									if r0:32 == cid:32 then
										r0 := t1
										ret
									end
								end
								t0 += 1
							end
							r0 = 0
							ret
						end

					// ---- 6. find_encoder(reg, codec_id) -> *const EncoderOps | 0 ----
					find_encoder:
						do
							let reg @ abi.arg0, cid @ abi.arg1
							let slots @ abi.arg2, cnt @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							if reg == 0 then
								r0 = 0
								ret
							end
							if cid:32 == 0 then
								r0 = 0
								ret
							end
							slots = mem64[reg + at.CodecRegistry.encoders]
							cnt = mem32[reg + at.CodecRegistry.enc_count]
							if slots == 0 then
								r0 = 0
								ret
							end
							t0 = 0
							while t0 <u cnt do
								t1 = mem64[slots + t0 * 8]
								if t1 ~= 0 then
									r0:32 = mem32[t1 + at.EncoderOps.codec_id]
									if r0:32 == cid:32 then
										r0 := t1
										ret
									end
								end
								t0 += 1
							end
							r0 = 0
							ret
						end

					// ---- 7. probe_bytes(head, len) -> CodecId ----
					probe_bytes:
						do
							let head @ abi.arg0, len @ abi.arg1
							let p @ abi.arg2, rem @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							if head == 0 then
								r0 = at.CodecId.UNKNOWN
								ret
							end
							if len <u 2 then
								r0 = at.CodecId.UNKNOWN
								ret
							end
							if len >=u 4 then
								t0:32 = mem32[head]
								// WAV: "RIFF" or "RF64" + "WAVE" at +8
								movi @p, _MAGIC_RIFF
								if t0:32 == p:32 then
									goto .check_wave
								end
								movi @p, _MAGIC_RF64
								if t0:32 == p:32 then
									.check_wave:
									if len >=u 12 then
										t1:32 = mem32[head + 8]
										movi @p, _MAGIC_WAVE
										if t1:32 == p:32 then
											r0 = at.CodecId.WAV
											ret
										end
									end
								end
								// AIFF: "FORM" + ("AIFF" or "AIFC") at +8
								movi @p, _MAGIC_FORM
								if t0:32 == p:32 then
									if len >=u 12 then
										t1:32 = mem32[head + 8]
										movi @p, _MAGIC_AIFF
										if t1:32 == p:32 then
											r0 = at.CodecId.AIFF
											ret
										end
										movi @p, _MAGIC_AIFC
										if t1:32 == p:32 then
											r0 = at.CodecId.AIFF
											ret
										end
									end
								end
								// AU: ".snd"
								movi @p, _MAGIC_SND
								if t0:32 == p:32 then
									r0 = at.CodecId.AU
									ret
								end
								// FLAC: "fLaC"
								movi @p, _MAGIC_FLAC
								if t0:32 == p:32 then
									r0 = at.CodecId.FLAC
									ret
								end
								// QOA: "qoaf"
								movi @p, _MAGIC_QOAF
								if t0:32 == p:32 then
									r0 = at.CodecId.QOA
									ret
								end
								// Ogg container: "OggS" -> inspect BOS payload at 27 + head[26]
								movi @p, _MAGIC_OGGS
								if t0:32 == p:32 then
									if len >=u 28 then
										t1 = mem8[head + 26]
										t1 += 27
										if t1 <u len then
											p := head
											p += t1
											rem := len
											rem -= t1
											if rem >=u 7 then
												t0 = mem8[p]
												if t0 == 1 then
													t0:32 = mem32[p + 1]
													movi @t1, _MAGIC_VORB
													if t0:32 == t1:32 then
														t0 = mem16[p + 5]
														movi @t1, _MAGIC_IS
														if t0 == t1 then
															r0 = at.CodecId.OGG_VORBIS
															ret
														end
													end
												end
											end
											if rem >=u 8 then
												t0:32 = mem32[p]
												movi @t1, _MAGIC_OPUS
												if t0:32 == t1:32 then
													t0:32 = mem32[p + 4]
													movi @t1, _MAGIC_HEAD
													if t0:32 == t1:32 then
														r0 = at.CodecId.OGG_OPUS
														ret
													end
												end
											end
											if rem >=u 5 then
												t0 = mem8[p]
												if t0 == 0x7F then
													t0:32 = mem32[p + 1]
													movi @t1, _MAGIC_OFLC
													if t0:32 == t1:32 then
														r0 = at.CodecId.OGG_FLAC
														ret
													end
												end
											end
										end
									end
								end
							end
							// MP3: "ID3" tag
							if len >=u 3 then
								t0 = mem8[head]
								if t0 == 0x49 then
									t1 = mem8[head + 1]
									if t1 == 0x44 then
										t1 = mem8[head + 2]
										if t1 == 0x33 then
											r0 = at.CodecId.MP3
											ret
										end
									end
								end
							end
							// MP3: MPEG Layer III frame sync (0xFF, (b1 & 0xE0) == 0xE0 && (b1 & 0x06) == 0x02)
							t0 = mem8[head]
							if t0 == 0xFF then
								t1 = mem8[head + 1]
								p := t1
								p &= 0xE0
								if p == 0xE0 then
									t1 &= 0x06
									if t1 == 0x02 then
										r0 = at.CodecId.MP3
										ret
									end
								end
							end
							r0 = at.CodecId.UNKNOWN
							ret
						end

					// ---- 8. probe_registry(reg, head, len) -> *const DecoderOps | 0 ----
					probe_registry:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let slots @ abi.s0, idx @ abi.s1, cnt @ abi.s2
							let best_ops @ abi.s3, best_score @ abi.s4
							let t0 @ abi.t0, r0 @ abi.ret0
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(head_p: u64, len_v: u64), align 16
								if a0 == 0 then
									r0 = 0
									goto .done
								end
								if a1 == 0 then
									r0 = 0
									goto .done
								end
								if a2 == 0 then
									r0 = 0
									goto .done
								end
								slots = mem64[a0 + at.CodecRegistry.decoders]
								cnt = mem32[a0 + at.CodecRegistry.dec_count]
								if slots == 0 then
									r0 = 0
									goto .done
								end
								if cnt == 0 then
									r0 = 0
									goto .done
								end
								mem64[stack + frame.head_p] = a1
								mem64[stack + frame.len_v] = a2
								best_ops = 0
								best_score = 0
								idx = 0
								while idx <u cnt do
									t0 = mem64[slots + idx * 8]
									if t0 ~= 0 then
										t0 = mem64[t0 + at.DecoderOps.probe]
										if t0 ~= 0 then
											a0 = mem64[stack + frame.head_p]
											a1 = mem64[stack + frame.len_v]
											invoke_ind @t0 // advise:contract _cb_probe
											if r0:32 >u best_score:32 then
												best_score:32 = r0:32
												best_ops = mem64[slots + idx * 8]
											end
										end
									end
									idx += 1
								end
								r0 := best_ops
								.done:
							end
							ret
						end

					// ---- 9. open(dec, desc) -> Status ----
					open:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let dec @ abi.s0, desc @ abi.s1, src @ abi.s2
							let ops @ abi.s3, state_buf @ abi.s4
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[64], pos: u64, got: u64), align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a1 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								dec := a0
								desc := a1
								// Zero AudioDecoder (96 bytes = 12 qwords)
								t0 = 0
								t1 = 0
								while t0 <u at.AudioDecoder.SIZE do
									mem64[dec + t0] = t1
									t0 += 8
								end
								src = mem64[desc + OpenDesc.src]
								state_buf = mem64[desc + OpenDesc.state_buf]
								if src == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if state_buf == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								ops = mem64[desc + OpenDesc.ops_override]
								if ops ~= 0 then
									goto .have_ops
								end
								// Auto-detect via registry on seekable ByteSource
								t0 = mem64[desc + OpenDesc.reg]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[src + at.ByteSource.seek]
								if t0 == 0 then
									r0 = at.Status.SEEK
									goto .done
								end
								a0 := src
								invoke astream.source_tell
								if r0 <s 0 then
									r0 = at.Status.SEEK
									goto .done
								end
								mem64[stack + frame.pos] = r0
								a0 := src
								addr_stack @a1, frame.hdr
								a2 = 64
								invoke astream.source_read
								mem64[stack + frame.got] = r0
								// Always seek back to original position
								a0 := src
								a1 = mem64[stack + frame.pos]
								a2 = at.SeekWhence.SET
								invoke astream.source_seek
								if r0 <s 0 then
									r0 = at.Status.SEEK
									goto .done
								end
								t0 = mem64[stack + frame.got]
								if t0 <s 0 then
									r0 := t0
									goto .done
								end
								if t0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								a0 = mem64[desc + OpenDesc.reg]
								addr_stack @a1, frame.hdr
								a2 := t0
								invoke probe_registry
								if r0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								ops := r0

								.have_ops:
								t0 = mem64[ops + at.DecoderOps.open]
								if t0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								a0 := state_buf
								a1 := src
								a2 := desc
								a2 += OpenDesc.scratch
								a3 := dec
								a3 += at.AudioDecoder.info
								invoke_ind @t0 // advise:contract _cb_open4
								if r0:32 ~= 0 then
									r0 = sext32(r0)
									goto .done
								end
								mem64[dec + at.AudioDecoder.ops] = ops
								mem64[dec + at.AudioDecoder.state] = state_buf
								mem64[dec + at.AudioDecoder.src] = src
								t0:32 = 1
								mem32[dec + at.AudioDecoder.flags] = t0:32
								r0 = at.Status.OK
								.done:
							end
							ret
						end

					// ---- 10. info(dec, out_info) -> Status ----
					info:
						do
							let dec @ abi.arg0, out_info @ abi.arg1
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							if dec == 0 then
								r0 = at.Status.INVALID
								ret
							end
							if out_info == 0 then
								r0 = at.Status.INVALID
								ret
							end
							t0 = mem64[dec + at.AudioDecoder.ops]
							if t0 == 0 then
								r0 = at.Status.INVALID
								ret
							end
							// Copy StreamInfo (64 bytes = 8 qwords)
							dec += at.AudioDecoder.info
							t0 = 0
							while t0 <u at.StreamInfo.SIZE do
								t1 = mem64[dec + t0]
								mem64[out_info + t0] = t1
								t0 += 8
							end
							r0 = at.Status.OK
							ret
						end

					// ---- 11. read_f32(dec, dst, max_frames) -> isize ----
					read_f32:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let t0 @ abi.t0, r0 @ abi.ret0
							frame save abi.lr, align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a1 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[a0 + at.AudioDecoder.ops]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[t0 + at.DecoderOps.read_f32]
								if t0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								if a2:32 == 0 then
									r0 = 0
									goto .done
								end
								a0 = mem64[a0 + at.AudioDecoder.state]
								a2:32 = a2:32
								invoke_ind @t0 // advise:contract _cb_io3
								.done:
							end
							ret
						end

					// ---- 12. read_i16(dec, dst, max_frames) -> isize ----
					read_i16:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let dec @ abi.s0, dst @ abi.s1, rem @ abi.s2
							let total @ abi.s3, chunk @ abi.s4
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stage: u8[1024], fn_f32: u64, ch: u64, want: u64), align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a1 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[a0 + at.AudioDecoder.ops]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a2:32 == 0 then
									r0 = 0
									goto .done
								end
								// Fast path: codec provides native read_i16
								t1 = mem64[t0 + at.DecoderOps.read_i16]
								if t1 ~= 0 then
									a0 = mem64[a0 + at.AudioDecoder.state]
									a2:32 = a2:32
									invoke_ind @t1 // advise:contract _cb_io3
									goto .done
								end
								// Fallback: stream via read_f32 into f32[256] stack staging buffer + pcm.from_f32(I16)
								t1 = mem64[t0 + at.DecoderOps.read_f32]
								if t1 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								dec := a0
								dst := a1
								rem:32 = a2:32
								mem64[stack + frame.fn_f32] = t1
								t0 = mem32[dec + at.AudioDecoder.info + at.StreamInfo.format + at.AudioFormat.channels]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if t0 >u 256 then
									r0 = at.Status.INVALID
									goto .done
								end
								mem64[stack + frame.ch] = t0
								// Compute chunk = 256 / ch
								if t0 == 1 then
									chunk = 256
								else
									if t0 == 2 then
										chunk = 128
									else
										chunk = 0
										t1 = 256
										while t1 >=u t0 do
											t1 -= t0
											chunk += 1
										end
									end
								end
								total = 0
								while rem >u 0 do
									a2 := rem
									if a2 >u chunk then
										a2 := chunk
									end
									mem64[stack + frame.want] = a2
									a0 = mem64[dec + at.AudioDecoder.state]
									addr_stack @a1, frame.stage
									t0 = mem64[stack + frame.fn_f32]
									invoke_ind @t0 // advise:contract _cb_io3
									if r0 <s 0 then
										if total >u 0 then
											goto .ret_total
										end
										goto .done
									end
									if r0 == 0 then
										goto .ret_total
									end
									t1 = mem64[stack + frame.want]
									if r0 >u t1 then
										r0 := t1
									end
									// Convert got * ch f32 samples -> i16
									t0 = mem64[stack + frame.ch]
									t1 := r0
									t1 *= t0
									total += r0
									rem -= r0
									t0 = mem64[stack + frame.want]
									if r0 <u t0 then
										rem = 0
									end
									a0 := dst
									addr_stack @a1, frame.stage
									a2 := t1
									a3 = at.SampleFormat.I16
									t1 <<= 1
									dst += t1
									invoke pcm.from_f32
								end
								.ret_total:
								r0 := total
								.done:
							end
							ret
						end

					// ---- 13. seek(dec, frame_idx) -> Status ----
					seek:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1
							let t0 @ abi.t0, r0 @ abi.ret0
							frame save abi.lr, align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[a0 + at.AudioDecoder.ops]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[t0 + at.DecoderOps.seek]
								if t0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								a0 = mem64[a0 + at.AudioDecoder.state]
								invoke_ind @t0 // advise:contract _cb_seek
								.done:
							end
							ret
						end

					// ---- 14. reset(dec) -> Status ----
					reset:
						do
							let a0 @ abi.arg0
							let t0 @ abi.t0, r0 @ abi.ret0
							frame save abi.lr, align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[a0 + at.AudioDecoder.ops]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[t0 + at.DecoderOps.reset]
								if t0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								a0 = mem64[a0 + at.AudioDecoder.state]
								invoke_ind @t0 // advise:contract _cb_status1
								.done:
							end
							ret
						end

					// ---- 15. encode_open(enc, desc) -> Status ----
					encode_open:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let enc @ abi.s0, desc @ abi.s1, sink @ abi.s2
							let ops @ abi.s3, cfg @ abi.s4
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a1 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								enc := a0
								desc := a1
								// Zero AudioEncoder (64 bytes = 8 qwords)
								t0 = 0
								t1 = 0
								while t0 <u at.AudioEncoder.SIZE do
									mem64[enc + t0] = t1
									t0 += 8
								end
								sink = mem64[desc + EncodeOpenDesc.sink]
								cfg = mem64[desc + EncodeOpenDesc.cfg]
								t0 = mem64[desc + EncodeOpenDesc.state_buf]
								if sink == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if cfg == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								ops = mem64[desc + EncodeOpenDesc.ops_override]
								if ops == 0 then
									a0 = mem64[desc + EncodeOpenDesc.reg]
									if a0 == 0 then
										r0 = at.Status.INVALID
										goto .done
									end
									a1:32 = mem32[cfg + at.EncoderConfig.codec]
									invoke find_encoder
									if r0 == 0 then
										r0 = at.Status.UNSUPPORTED
										goto .done
									end
									ops := r0
								end
								t0 = mem64[ops + at.EncoderOps.open]
								if t0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								a0 = mem64[desc + EncodeOpenDesc.state_buf]
								a1 := sink
								a2 := cfg
								a3 := desc
								a3 += EncodeOpenDesc.scratch
								invoke_ind @t0 // advise:contract _cb_open4
								if r0:32 ~= 0 then
									r0 = sext32(r0)
									goto .done
								end
								mem64[enc + at.AudioEncoder.ops] = ops
								t0 = mem64[desc + EncodeOpenDesc.state_buf]
								mem64[enc + at.AudioEncoder.state] = t0
								mem64[enc + at.AudioEncoder.sink] = sink
								// Copy EncoderConfig (40 bytes = 10 dwords, 4-byte aligned)
								a0 := enc
								a0 += at.AudioEncoder.cfg
								t0 = 0
								while t0 <u at.EncoderConfig.SIZE do
									t1:32 = mem32[cfg + t0]
									mem32[a0 + t0] = t1:32
									t0 += 4
								end
								r0 = at.Status.OK
								.done:
							end
							ret
						end

					// ---- 16. encode_f32(enc, src, frames) -> isize ----
					encode_f32:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let enc @ abi.s0, src @ abi.s1, rem @ abi.s2
							let total @ abi.s3, chunk @ abi.s4
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stage: u8[512], fn_i16: u64, ch: u64, want: u64), align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a1 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[a0 + at.AudioEncoder.ops]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a2:32 == 0 then
									r0 = 0
									goto .done
								end
								// Fast path: codec provides native write_f32
								t1 = mem64[t0 + at.EncoderOps.write_f32]
								if t1 ~= 0 then
									a0 = mem64[a0 + at.AudioEncoder.state]
									a2:32 = a2:32
									invoke_ind @t1 // advise:contract _cb_io3
									goto .done
								end
								// Fallback: convert f32 -> i16[256] staging buffer + write_i16
								t1 = mem64[t0 + at.EncoderOps.write_i16]
								if t1 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								enc := a0
								src := a1
								rem:32 = a2:32
								mem64[stack + frame.fn_i16] = t1
								t0 = mem32[enc + at.AudioEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if t0 >u 256 then
									r0 = at.Status.INVALID
									goto .done
								end
								mem64[stack + frame.ch] = t0
								// Compute chunk = 256 / ch
								if t0 == 1 then
									chunk = 256
								else
									if t0 == 2 then
										chunk = 128
									else
										chunk = 0
										t1 = 256
										while t1 >=u t0 do
											t1 -= t0
											chunk += 1
										end
									end
								end
								total = 0
								while rem >u 0 do
									t1 := rem
									if t1 >u chunk then
										t1 := chunk
									end
									mem64[stack + frame.want] = t1
									t0 = mem64[stack + frame.ch]
									a2 := t1
									a2 *= t0
									addr_stack @a0, frame.stage
									a1 := src
									a3 = at.SampleFormat.I16
									invoke pcm.from_f32
									a0 = mem64[enc + at.AudioEncoder.state]
									addr_stack @a1, frame.stage
									a2 = mem64[stack + frame.want]
									t0 = mem64[stack + frame.fn_i16]
									invoke_ind @t0 // advise:contract _cb_io3
									if r0 <s 0 then
										if total >u 0 then
											goto .ret_total
										end
										goto .done
									end
									if r0 == 0 then
										goto .ret_total
									end
									t1 = mem64[stack + frame.want]
									if r0 >u t1 then
										r0 := t1
									end
									total += r0
									rem -= r0
									t0 = mem64[stack + frame.ch]
									t1 := r0
									t1 *= t0
									t1 <<= 2
									src += t1
									t0 = mem64[stack + frame.want]
									if r0 <u t0 then
										goto .ret_total
									end
								end
								.ret_total:
								r0 := total
								.done:
							end
							ret
						end

					// ---- 17. encode_i16(enc, src, frames) -> isize ----
					encode_i16:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let enc @ abi.s0, src @ abi.s1, rem @ abi.s2
							let total @ abi.s3, chunk @ abi.s4
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stage: u8[1024], fn_f32: u64, ch: u64, want: u64), align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a1 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[a0 + at.AudioEncoder.ops]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if a2:32 == 0 then
									r0 = 0
									goto .done
								end
								// Fast path: codec provides native write_i16
								t1 = mem64[t0 + at.EncoderOps.write_i16]
								if t1 ~= 0 then
									a0 = mem64[a0 + at.AudioEncoder.state]
									a2:32 = a2:32
									invoke_ind @t1 // advise:contract _cb_io3
									goto .done
								end
								// Fallback: convert i16 -> f32[256] staging buffer + write_f32
								t1 = mem64[t0 + at.EncoderOps.write_f32]
								if t1 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								enc := a0
								src := a1
								rem:32 = a2:32
								mem64[stack + frame.fn_f32] = t1
								t0 = mem32[enc + at.AudioEncoder.cfg + at.EncoderConfig.format + at.AudioFormat.channels]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								if t0 >u 256 then
									r0 = at.Status.INVALID
									goto .done
								end
								mem64[stack + frame.ch] = t0
								// Compute chunk = 256 / ch
								if t0 == 1 then
									chunk = 256
								else
									if t0 == 2 then
										chunk = 128
									else
										chunk = 0
										t1 = 256
										while t1 >=u t0 do
											t1 -= t0
											chunk += 1
										end
									end
								end
								total = 0
								while rem >u 0 do
									t1 := rem
									if t1 >u chunk then
										t1 := chunk
									end
									mem64[stack + frame.want] = t1
									t0 = mem64[stack + frame.ch]
									a2 := t1
									a2 *= t0
									addr_stack @a0, frame.stage
									a1 := src
									a3 = at.SampleFormat.I16
									invoke pcm.to_f32
									a0 = mem64[enc + at.AudioEncoder.state]
									addr_stack @a1, frame.stage
									a2 = mem64[stack + frame.want]
									t0 = mem64[stack + frame.fn_f32]
									invoke_ind @t0 // advise:contract _cb_io3
									if r0 <s 0 then
										if total >u 0 then
											goto .ret_total
										end
										goto .done
									end
									if r0 == 0 then
										goto .ret_total
									end
									t1 = mem64[stack + frame.want]
									if r0 >u t1 then
										r0 := t1
									end
									total += r0
									rem -= r0
									t0 = mem64[stack + frame.ch]
									t1 := r0
									t1 *= t0
									t1 <<= 1
									src += t1
									t0 = mem64[stack + frame.want]
									if r0 <u t0 then
										goto .ret_total
									end
								end
								.ret_total:
								r0 := total
								.done:
							end
							ret
						end

					// ---- 18. encode_finish(enc) -> Status ----
					encode_finish:
						do
							let a0 @ abi.arg0
							let t0 @ abi.t0, r0 @ abi.ret0
							frame save abi.lr, align 16
								if a0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[a0 + at.AudioEncoder.ops]
								if t0 == 0 then
									r0 = at.Status.INVALID
									goto .done
								end
								t0 = mem64[t0 + at.EncoderOps.finish]
								if t0 == 0 then
									r0 = at.Status.UNSUPPORTED
									goto .done
								end
								a0 = mem64[a0 + at.AudioEncoder.state]
								invoke_ind @t0 // advise:contract _cb_status1
								.done:
							end
							ret
						end

					end
