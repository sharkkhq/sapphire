// std/os/audio.asm — Layer 2: Unified Cross-OS PCM Audio Output Facade
// Targets: sysv_x64, aapcs64, darwin_a64, win64_x64, win64_a64 (darwin_x64 ready)
// Zero hidden mutable globals; 0 bytes emitted on import; pin-safe; all public APIs <= 4 GP args.
// Regions:
//   linux:  rodata, text
//   darwin: text
//   win64:  text, iat, idt, rdata

module_version 1, 0, 0

import "../abi/ruby_audio.asm" as raud

if_abi linux
	import "../abi/linux.asm" as sys
end

// ============================================================================
// Constants
// ============================================================================

OK              = 0
ERR_INVALID     = -1
ERR_OPEN        = -2
ERR_IO          = -3
ERR_UNSUPPORTED = -4

FMT_PCM_I16 = 1
FMT_PCM_F32 = 2

CTX_RING_ONLY = 1

DARWIN_AUDIO_PROCS_MAGIC = 0x4151554555453031
RUBY_AUDIO_CTX_MAGIC     = 0x4155443152425931

_STATE_OPEN      = 1
_STATE_PAUSED    = 2
_STATE_RING_ONLY = 4
_STATE_DARWIN_AQ = 8
_STATE_RUBY_AUD1 = 16

// Linux ALSA PCM UAPI ioctl numbers & layout constants
_SNDRV_PCM_IOCTL_HW_PARAMS     = 0xC2604111
_SNDRV_PCM_IOCTL_SW_PARAMS     = 0xC0884113
_SNDRV_PCM_IOCTL_DELAY         = 0x80084121
_SNDRV_PCM_IOCTL_PREPARE       = 0x4140
_SNDRV_PCM_IOCTL_DROP          = 0x4143
_SNDRV_PCM_IOCTL_PAUSE         = 0x40044145
_SNDRV_PCM_IOCTL_WRITEI_FRAMES = 0x40184150

_SNDRV_PCM_HW_PARAMS_SIZE        = 608
_SNDRV_PCM_SW_PARAMS_SIZE        = 136
_SNDRV_PCM_ACCESS_RW_INTERLEAVED = 3
_SNDRV_PCM_FORMAT_S16_LE         = 2
_SNDRV_PCM_FORMAT_FLOAT_LE       = 14
_SNDRV_PCM_SUBFORMAT_STD         = 0

// Darwin AudioToolbox AudioQueue constants
_K_AUDIO_FORMAT_LINEAR_PCM = 0x6C70636D
_K_LINEAR_PCM_FLAG_F32     = 9
_K_LINEAR_PCM_FLAG_I16     = 12
_DARWIN_AQ_BUF_COUNT       = 3

// Win32 winmm constants
_WAVE_MAPPER     = 0xFFFFFFFF
_WAVE_FORMAT_PCM = 1
_WAVE_FORMAT_FLT = 3
_WAVEHDR_SIZE    = 48
_WIN_HDR_COUNT   = 3
_WHDR_DONE       = 0x00000001

// ============================================================================
// Caller-Owned Structs
// ============================================================================

struct AudioConfig, layout=c
	sample_rate:   u32
	channels:      u16
	format:        u16
	buffer_frames: u32
	_pad:          u32
	ring_buf:      ptr
	ring_bytes:    usize
	platform_ctx:  ptr
end

assert AudioConfig.SIZE == 40
assert AudioConfig.ALIGN == 8
assert AudioConfig.sample_rate == 0
assert AudioConfig.channels == 4
assert AudioConfig.format == 6
assert AudioConfig.buffer_frames == 8
assert AudioConfig.ring_buf == 16
assert AudioConfig.ring_bytes == 24
assert AudioConfig.platform_ctx == 32

struct AudioProcs, layout=c
	open:     ptr
	write:    ptr
	pause:    ptr
	close:    ptr
	user_ctx: ptr
end

assert AudioProcs.SIZE == 40
assert AudioProcs.ALIGN == 8
assert AudioProcs.open == 0
assert AudioProcs.write == 8
assert AudioProcs.pause == 16
assert AudioProcs.close == 24
assert AudioProcs.user_ctx == 32

struct DarwinAudioProcs, layout=c
	magic:           u64
	new_output:      ptr
	allocate_buffer: ptr
	enqueue_buffer:  ptr
	start:           ptr
	pause:           ptr
	stop:            ptr
	dispose:         ptr
end

assert DarwinAudioProcs.SIZE == 64
assert DarwinAudioProcs.ALIGN == 8
assert DarwinAudioProcs.magic == 0
assert DarwinAudioProcs.new_output == 8
assert DarwinAudioProcs.allocate_buffer == 16
assert DarwinAudioProcs.enqueue_buffer == 24
assert DarwinAudioProcs.start == 32
assert DarwinAudioProcs.pause == 40
assert DarwinAudioProcs.stop == 48
assert DarwinAudioProcs.dispose == 56

struct RubyAudioCtx, layout=c
	magic:     u64
	ring_va:   u64
	stream_id: u32
	_pad0:     u32
	kick_fn:   u64
	close_fn:  u64
	user_ctx:  u64
end

assert RubyAudioCtx.SIZE == 48
assert RubyAudioCtx.ALIGN == 8
assert RubyAudioCtx.magic == 0
assert RubyAudioCtx.ring_va == 8
assert RubyAudioCtx.stream_id == 16
assert RubyAudioCtx.kick_fn == 24
assert RubyAudioCtx.close_fn == 32
assert RubyAudioCtx.user_ctx == 40

struct AudioStream, layout=c
	ring_buf:            ptr
	ring_bytes:          usize
	read_pos:            usize
	write_pos:           usize
	buffered_frames:     u32
	cap_frames:          u32
	sample_rate:         u32
	frame_bytes:         u32
	channels:            u16
	format:              u16
	state:               u32
	backend_handle:      i64
	procs:               ptr
	win_submit_frame:    u32
	win_inflight_frames: u32
	win_hdr_mask:        u32
	aq_primed_frames:    u32
	win_hdr_frames:      u32[3]
	_win_pad2:           u32
	win_hdr_buf:         u8[144]
end

assert AudioStream.SIZE == 248
assert AudioStream.ALIGN == 8
assert AudioStream.ring_buf == 0
assert AudioStream.ring_bytes == 8
assert AudioStream.read_pos == 16
assert AudioStream.write_pos == 24
assert AudioStream.buffered_frames == 32
assert AudioStream.cap_frames == 36
assert AudioStream.sample_rate == 40
assert AudioStream.frame_bytes == 44
assert AudioStream.channels == 48
assert AudioStream.format == 50
assert AudioStream.state == 52
assert AudioStream.backend_handle == 56
assert AudioStream.procs == 64
assert AudioStream.win_submit_frame == 72
assert AudioStream.win_inflight_frames == 76
assert AudioStream.win_hdr_mask == 80
assert AudioStream.win_hdr_frames == 88
assert AudioStream.win_hdr_buf == 104

// ============================================================================
// Public Contracts (Unified Across All ABI Profiles)
// ============================================================================

if_abi none
else
	// hydro: function open(stream: *AudioStream, cfg: *const AudioConfig): i64
	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end

	// hydro: function write_frames(stream: *AudioStream, pcm_ptr: *const u8, frame_count: u32): i64
	contract write_frames
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 288
		stack_net 0
	end

	// hydro: function read_frames(stream: *AudioStream, dst_pcm: *u8, max_frames: u32): i64
	contract read_frames
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function writable_frames(stream: *const AudioStream): u32
	contract writable_frames
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function available_frames(stream: *const AudioStream): u32
	contract available_frames
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function delay_frames(stream: *const AudioStream): u32
	contract delay_frames
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function sample_rate(stream: *const AudioStream): u32
	contract sample_rate
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function channels(stream: *const AudioStream): u32
	contract channels
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function pause(stream: *AudioStream, paused: bool): i64
	contract pause
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 288
		stack_net 0
	end

	// hydro: function close(stream: *AudioStream): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	// ---- Ruby OS AUD1 Lock-Free Shared Ring Internal Contracts (All 6 ABIs) ----

	contract _cb_ruby_notify
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract _ruby_load_u32
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract _ruby_store_rel_u32
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract _ruby_mod_cap
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract _ruby_open
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 128
			stack_net 0
		end

		contract _ruby_delay_frames
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 96
			stack_net 0
		end

		contract _ruby_writable_frames
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 144
			stack_net 0
		end

		contract _ruby_write_frames
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 160
			stack_net 0
		end

		contract _ruby_pause
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 144
			stack_net 0
		end

		contract _ruby_close
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 96
			stack_net 0
		end

		region _ruby_text, align=16

		_ruby_load_u32:
			do
				let p @ abi.arg0, r0 @ abi.ret0
				if_arch x86_64
					mov @r0:32, [@p]
				elseif_arch aarch64
					ldar @r0:32, [@p]
				end
				ret
			end

		_ruby_store_rel_u32:
			do
				let p @ abi.arg0, v @ abi.arg1
				if_arch x86_64
					mov [@p], @v:32
				elseif_arch aarch64
					stlr @v:32, [@p]
				end
				ret
			end

		_ruby_mod_cap:
			do
				let v @ abi.arg0, r0 @ abi.ret0
				if_arch x86_64
					mov eax, @v:32
					xor edx, edx
					mov r8d, raud.AUD_RING_CAP_FRAMES
					div r8d
					mov @r0:32, edx
				elseif_arch aarch64
					mov w9, raud.AUD_RING_CAP_FRAMES
					udiv w10, @v:32, w9
					msub @r0:32, w10, w9, @v:32
				end
				ret
			end

		_ruby_open:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				let s_st @ abi.s0, s_cfg @ abi.s1, s_ctx @ abi.s2, s_ring @ abi.s3

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					s_st = a0
					s_cfg = a1
					s_ctx = a2

					t0 = mem32[s_cfg + AudioConfig.sample_rate]
					movi @t1, 8000
					if t0 <u t1 then
						goto .rop_inv
					end
					movi @t1, 192000
					if t0 >u t1 then
						goto .rop_inv
					end

					t0 = mem16[s_cfg + AudioConfig.channels]
					if t0 ~= raud.AUD_CHANNELS then
						goto .rop_inv
					end
					t0 = mem16[s_cfg + AudioConfig.format]
					if t0 ~= FMT_PCM_I16 then
						goto .rop_inv
					end

					s_ring = mem64[s_ctx + RubyAudioCtx.ring_va]
					if s_ring == 0 then
						goto .rop_inv
					end
					t0 = mem32[s_ring + raud.AudRingHeader.magic]
					movi @t1, raud.AUD_RING_MAGIC
					if t0 ~= t1 then
						goto .rop_inv
					end
					t0 = mem32[s_ring + raud.AudRingHeader.cap_frames]
					movi @t1, raud.AUD_RING_CAP_FRAMES
					if t0 ~= t1 then
						goto .rop_inv
					end

					t0 = s_ring
					t0 += raud.AUD_RING_HEADER_BYTES
					mem64[s_st + AudioStream.ring_buf] = t0
					movi @t0, raud.AUD_RING_CAP_FRAMES * raud.AUD_BYTES_PER_FRAME
					mem64[s_st + AudioStream.ring_bytes] = t0
					t0 = 0
					mem64[s_st + AudioStream.read_pos] = t0
					mem64[s_st + AudioStream.write_pos] = t0
					mem32[s_st + AudioStream.buffered_frames] = t0:32
					movi @t0, raud.AUD_RING_CAP_FRAMES
					mem32[s_st + AudioStream.cap_frames] = t0:32
					t0 = mem32[s_cfg + AudioConfig.sample_rate]
					mem32[s_st + AudioStream.sample_rate] = t0:32
					t0 = raud.AUD_BYTES_PER_FRAME
					mem32[s_st + AudioStream.frame_bytes] = t0:32
					t0 = raud.AUD_CHANNELS
					mem16[s_st + AudioStream.channels] = t0
					t0 = FMT_PCM_I16
					mem16[s_st + AudioStream.format] = t0
					mem64[s_st + AudioStream.backend_handle] = s_ring
					mem64[s_st + AudioStream.procs] = s_ctx
					t0 = 0
					mem32[s_st + AudioStream.win_submit_frame] = t0:32
					mem32[s_st + AudioStream.win_inflight_frames] = t0:32
					mem32[s_st + AudioStream.win_hdr_mask] = t0:32
					mem32[s_st + AudioStream.aq_primed_frames] = t0:32
					t0 = _STATE_OPEN | _STATE_RUBY_AUD1
					mem32[s_st + AudioStream.state] = t0:32
					r0 = OK
					goto .rop_done

					.rop_inv:
					r0 = ERR_INVALID
					.rop_done:
				end
				ret
			end

		_ruby_delay_frames:
			do
				let a0 @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
				let s_hdr @ abi.s0, s_widx @ abi.s1

				frame save abi.lr, abi.s0, abi.s1, align 16
					s_hdr = mem64[a0 + AudioStream.backend_handle]
					if s_hdr == 0 then
						r0 = 0
						goto .rdf_done
					end
					a0 = s_hdr
					a0 += raud.AudRingHeader.write_idx
					invoke _ruby_load_u32
					s_widx:32 = r0:32

					a0 = s_hdr
					a0 += raud.AudRingHeader.read_idx
					invoke _ruby_load_u32
					s_widx:32 -= r0:32
					movi @t0, raud.AUD_RING_CAP_FRAMES
					if s_widx >u t0 then
						s_widx = t0
					end
					r0:32 := s_widx:32
					.rdf_done:
				end
				ret
			end

		_ruby_writable_frames:
			do
				let t0 @ abi.t0, r0 @ abi.ret0

				frame save abi.lr, align 16
					invoke _ruby_delay_frames
					movi @t0, raud.AUD_RING_CAP_FRAMES
					if r0 >=u t0 then
						r0 = 0
					else
						t0 -= r0
						r0:32 := t0:32
					end
				end
				ret
			end

		_ruby_write_frames:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				let s_st @ abi.s0, s_pcm @ abi.s1, s_cnt @ abi.s2
				let s_hdr @ abi.s3, s_widx @ abi.s4

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					s_st = a0
					s_pcm = a1
					s_cnt:32 = a2:32

					if s_cnt == 0 then
						r0 = 0
						goto .rwf_done
					end
					if s_pcm == 0 then
						r0 = ERR_INVALID
						goto .rwf_done
					end
					t0 = mem32[s_st + AudioStream.state]
					t0 &= _STATE_PAUSED
					if t0 ~= 0 then
						r0 = 0
						goto .rwf_done
					end

					s_hdr = mem64[s_st + AudioStream.backend_handle]
					if s_hdr == 0 then
						r0 = ERR_INVALID
						goto .rwf_done
					end

					a0 = s_hdr
					a0 += raud.AudRingHeader.write_idx
					invoke _ruby_load_u32
					s_widx:32 = r0:32

					a0 = s_hdr
					a0 += raud.AudRingHeader.read_idx
					invoke _ruby_load_u32

					t0:32 = s_widx:32
					t0:32 -= r0:32
					movi @t1, raud.AUD_RING_CAP_FRAMES
					if t0 >=u t1 then
						r0 = 0
						goto .rwf_done
					end
					t1 -= t0
					if s_cnt >u t1 then
						s_cnt = t1
					end

					a0:32 = s_widx:32
					invoke _ruby_mod_cap

					movi @t0, raud.AUD_RING_CAP_FRAMES
					t0 -= r0
					if t0 >u s_cnt then
						t0 = s_cnt
					end
					a3 = s_cnt
					a3 -= t0

					a1 = r0
					a1 <<= 2
					a0 = s_hdr
					a0 += raud.AUD_RING_HEADER_BYTES
					a1 += a0
					a2 = s_pcm

					while t0 ~= 0 do
						t1 = mem32[a2]
						mem32[a1] = t1:32
						a2 += 4
						a1 += 4
						t0 -= 1
					end
					while a3 ~= 0 do
						t1 = mem32[a2]
						mem32[a0] = t1:32
						a2 += 4
						a0 += 4
						a3 -= 1
					end

					s_widx:32 += s_cnt:32
					a0 = s_hdr
					a0 += raud.AudRingHeader.write_idx
					a1:32 = s_widx:32
					invoke _ruby_store_rel_u32

					t0 = mem64[s_st + AudioStream.procs]
					if t0 ~= 0 then
						t1 = mem64[t0 + RubyAudioCtx.kick_fn]
						if t1 ~= 0 then
							a0 = mem32[t0 + RubyAudioCtx.stream_id]
							a1 = mem64[t0 + RubyAudioCtx.user_ctx]
							invoke_ind @t1 // advise:contract _cb_ruby_notify
						end
					end

					r0 = s_cnt
					.rwf_done:
				end
				ret
			end

		_ruby_pause:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				let s_st @ abi.s0

				frame save abi.lr, abi.s0, align 16
					s_st = a0
					if a1 == 0 then
						a0 = s_st
						invoke _ruby_delay_frames
						if r0 ~= 0 then
							t0 = mem64[s_st + AudioStream.procs]
							if t0 ~= 0 then
								t1 = mem64[t0 + RubyAudioCtx.kick_fn]
								if t1 ~= 0 then
									a0 = mem32[t0 + RubyAudioCtx.stream_id]
									a1 = mem64[t0 + RubyAudioCtx.user_ctx]
									invoke_ind @t1 // advise:contract _cb_ruby_notify
								end
							end
						end
					end
					r0 = OK
				end
				ret
			end

		_ruby_close:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

				frame save abi.lr, align 16
					t0 = mem64[a0 + AudioStream.procs]
					if t0 ~= 0 then
						t1 = mem64[t0 + RubyAudioCtx.close_fn]
						if t1 ~= 0 then
							a0 = mem32[t0 + RubyAudioCtx.stream_id]
							a1 = mem64[t0 + RubyAudioCtx.user_ctx]
							invoke_ind @t1 // advise:contract _cb_ruby_notify
						end
					end
					r0 = OK
				end
				ret
			end
		end
	end

	// ============================================================================
	// Linux & Darwin Implementations (Portable `do ... end`)
	// ============================================================================

	if_abi linux
		region rodata, align=8
		_alsa_dev_path:
			cstr "/dev/snd/pcmC0D0p"
		end
	end

	if_abi win64
	elseif_abi none
	else
		contract _atomic_load_u32
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  none
			stack_max 0
			stack_net 0
		end

		contract _atomic_add_u32
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract _atomic_sub_u32
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract _udiv64
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract _ring_advance
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.volatile, abi.lr, flags
			stack_max 48
			stack_net 0
		end

		contract _cb_open
			callback
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			contract _cb_write
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract _cb_pause
					callback
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract _cb_close
						callback
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract _backend_open
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 960
							stack_net 0
						end

						contract _backend_write
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						contract _backend_pause
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 96
							stack_net 0
						end

						contract _backend_close
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 128
							stack_net 0
						end

						contract _backend_delay
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						if_abi linux
							contract _alsa_configure
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 864
								stack_net 0
							end
						elseif_abi darwin
							contract _cb_aq_new_output
								callback
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end

								contract _cb_aq_alloc_buf
									callback
										inputs    abi.arg0, abi.arg1, abi.arg2
										outputs   abi.ret0
										clobbers  abi.volatile, flags
										stack_max 0
										stack_net 0
									end

									contract _cb_aq_enqueue_buf
										callback
											inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
											outputs   abi.ret0
											clobbers  abi.volatile, flags
											stack_max 0
											stack_net 0
										end

										contract _cb_aq_start
											callback
												inputs    abi.arg0, abi.arg1
												outputs   abi.ret0
												clobbers  abi.volatile, flags
												stack_max 0
												stack_net 0
											end

											contract _cb_aq_pause
												callback
													inputs    abi.arg0
													outputs   abi.ret0
													clobbers  abi.volatile, flags
													stack_max 0
													stack_net 0
												end

												contract _cb_aq_stop
													callback
														inputs    abi.arg0, abi.arg1
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end

													contract _darwin_aq_callback
														inputs    abi.arg0, abi.arg1, abi.arg2
														outputs   none
														clobbers  abi.volatile, abi.lr, flags
														stack_max 192
														stack_net 0
													end
												end

												region text, align=16

													emit _ruby_text

												// ---- Lock-Free SPSC Atomic & Division Helpers ----

												_atomic_load_u32:
													do
														if_arch x86
															mov eax, [rdi]
														elseif_arch aarch64
															ldar w0, [x0]
														end
														ret
													end

												_atomic_add_u32:
													do
														if_arch x86
															mov eax, esi
															lock xadd [rdi], eax
														elseif_arch aarch64
															.aa32_loop:
															ldaxr w9, [x0]
															add w10, w9, w1
															stlxr w11, w10, [x0]
															cbnz w11, .aa32_loop
															mov w0, w9
														end
														ret
													end

												_atomic_sub_u32:
													do
														if_arch x86
															mov eax, esi
															neg eax
															lock xadd [rdi], eax
														elseif_arch aarch64
															.as32_loop:
															ldaxr w9, [x0]
															sub w10, w9, w1
															stlxr w11, w10, [x0]
															cbnz w11, .as32_loop
															mov w0, w9
														end
														ret
													end

												_udiv64:
													do
														if_arch x86
															mov rax, rdi
															xor edx, edx
															div rsi
														elseif_arch aarch64
															udiv x0, x0, x1
														end
														ret
													end

												// _ring_advance(stream: *AudioStream, consumed_frames: u32)
												_ring_advance:
													do
														let a0 @ abi.arg0, a1 @ abi.arg1
														let t0 @ abi.t0, t1 @ abi.t1
														let s_st @ abi.s0, s_cnt @ abi.s1

														frame save abi.lr, abi.s0, abi.s1, align 16
															s_st = a0
															s_cnt:32 = a1:32
															if s_cnt == 0 then
																goto .ra_done
															end
															t0 = mem32[s_st + AudioStream.frame_bytes]
															t1 = s_cnt
															t1 *= t0
															t0 = mem64[s_st + AudioStream.read_pos]
															t0 += t1
															t1 = mem64[s_st + AudioStream.ring_bytes]
															while t0 >=u t1 do
																t0 -= t1
															end
															mem64[s_st + AudioStream.read_pos] = t0

															a0 = s_st
															a0 += AudioStream.buffered_frames
															a1 = s_cnt
															invoke _atomic_sub_u32
															.ra_done:
														end
														ret
													end

												// ---- OS-Specific Backend Hooks (Darwin AudioQueue / Linux ALSA + AudioProcs) ----

												if_abi darwin
													// AudioQueueOutputCallback(inUserData: *AudioStream, inAQ: ptr, inBuffer: ptr)
													_darwin_aq_callback:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_st @ abi.s0, s_aq @ abi.s1, s_buf @ abi.s2
															let s_dst @ abi.s3, s_tot @ abi.s4

															frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
																s_st = a0
																s_aq = a1
																s_buf = a2
																if s_st == 0 then
																	goto .daq_done
																end
																if s_buf == 0 then
																	goto .daq_done
																end

																t0 = mem32[s_buf + 0]
																s_dst = mem64[s_buf + 8]
																t1 = mem32[s_st + AudioStream.frame_bytes]
																if s_dst == 0 then
																	goto .daq_done
																end
																if t1 == 0 then
																	goto .daq_done
																end

																a0 = t0
																a1 = t1
																invoke _udiv64
																if r0 == 0 then
																	goto .daq_done
																end
																s_tot = r0

																a0 = s_st
																a1 = s_dst
																a2 = s_tot
																invoke read_frames
																if r0 <s 0 then
																	r0 = 0
																end

																t1 = mem32[s_st + AudioStream.frame_bytes]
																t0 = r0
																t0 *= t1
																s_tot *= t1

																while t0 <u s_tot do
																	a0 = 0
																	mem8[s_dst + t0] = a0
																	t0 += 1
																end

																mem32[s_buf + 16] = s_tot

																t0 = mem64[s_st + AudioStream.procs]
																if t0 ~= 0 then
																	t1 = mem64[t0 + DarwinAudioProcs.enqueue_buffer]
																	if t1 ~= 0 then
																		a0 = s_aq
																		a1 = s_buf
																		a2 = 0
																		a3 = 0
																		invoke_ind @t1 // advise:contract _cb_aq_enqueue_buf
																	end
																end
																.daq_done:
															end
															ret
														end

													_backend_open:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
															let a4 @ abi.arg4, a5 @ abi.arg5
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_st @ abi.s0, s_cfg @ abi.s1, s_ctx @ abi.s2
															let s_aq @ abi.s3, s_bbytes @ abi.s4

															frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(asbd: u8[40], aq_ref: u64, aq_buf: u64, idx: u64), align 16
																s_st = a0
																s_cfg = a1
																s_ctx = a2
																if s_ctx == 0 then
																	t0 = _STATE_OPEN | _STATE_RING_ONLY
																	mem32[s_st + AudioStream.state] = t0
																	r0 = OK
																	goto .dbo_done
																end
																if s_ctx == CTX_RING_ONLY then
																	t0 = _STATE_OPEN | _STATE_RING_ONLY
																	mem32[s_st + AudioStream.state] = t0
																	r0 = OK
																	goto .dbo_done
																end

																mem64[s_st + AudioStream.procs] = s_ctx
																t0 = mem64[s_ctx + DarwinAudioProcs.magic]
																movi @t1, DARWIN_AUDIO_PROCS_MAGIC
																if t0 == t1 then
																	// AudioToolbox AudioQueue native callback-driven output
																	a0 = mem32[s_st + AudioStream.sample_rate]
																	if_arch aarch64
																		ucvtf d0, w0
																		fmov x0, d0
																	elseif_arch x86
																		cvtsi2sd xmm0, rdi
																		movq rdi, xmm0
																	end
																	mem64[stack + frame.asbd + 0] = a0
																	movi @t0, _K_AUDIO_FORMAT_LINEAR_PCM
																	mem32[stack + frame.asbd + 8] = t0
																	t0 = mem16[s_st + AudioStream.format]
																	if t0 == FMT_PCM_F32 then
																		t1 = _K_LINEAR_PCM_FLAG_F32
																		a0 = 32
																	else
																		t1 = _K_LINEAR_PCM_FLAG_I16
																		a0 = 16
																	end
																	mem32[stack + frame.asbd + 12] = t1
																	t0 = mem32[s_st + AudioStream.frame_bytes]
																	mem32[stack + frame.asbd + 16] = t0
																	t1 = 1
																	mem32[stack + frame.asbd + 20] = t1
																	mem32[stack + frame.asbd + 24] = t0
																	t0 = mem16[s_st + AudioStream.channels]
																	mem32[stack + frame.asbd + 28] = t0
																	mem32[stack + frame.asbd + 32] = a0
																	t0 = 0
																	mem32[stack + frame.asbd + 36] = t0
																	mem64[stack + frame.aq_ref] = t0

																	t1 = mem64[s_ctx + DarwinAudioProcs.new_output]
																	if t1 == 0 then
																		goto .dbo_aq_err
																	end
																	addr_stack @a0, frame.asbd
																	addr.near @a1, _darwin_aq_callback
																	a2 = s_st
																	a3 = 0
																	a4 = 0
																	a5 = 0
																	if_arch aarch64
																		add x6, sp, frame.aq_ref
																		blr @t1 // advise:contract _cb_aq_new_output
																	elseif_arch x86
																		lea r10, [rsp + frame.aq_ref]
																		sub rsp, 16
																		mov [rsp], r10
																		call @t1 // advise:contract _cb_aq_new_output
																		add rsp, 16
																	end
																	if r0:32 ~= 0 then
																		goto .dbo_aq_err
																	end
																	s_aq = mem64[stack + frame.aq_ref]
																	if s_aq == 0 then
																		goto .dbo_aq_err
																	end
																	mem64[s_st + AudioStream.backend_handle] = s_aq

																	// Allocate & prime 3 AudioQueue buffers
																	a0 = mem32[s_st + AudioStream.cap_frames]
																	a1 = _DARWIN_AQ_BUF_COUNT
																	invoke _udiv64
																	if r0 == 0 then
																		r0 = 1
																	end
																	t1 = r0
																	t0 = _DARWIN_AQ_BUF_COUNT
																	t1 *= t0
																	mem32[s_st + AudioStream.aq_primed_frames] = t1
																	t0 = mem32[s_st + AudioStream.frame_bytes]
																	s_bbytes = r0
																	s_bbytes *= t0

																	t0 = 0
																	mem64[stack + frame.idx] = t0
																	.dbo_alloc_loop:
																	t0 = mem64[stack + frame.idx]
																	if t0 >=u _DARWIN_AQ_BUF_COUNT then
																		goto .dbo_start_aq
																	end
																	t1 = mem64[s_ctx + DarwinAudioProcs.allocate_buffer]
																	if t1 == 0 then
																		goto .dbo_aq_dispose
																	end
																	a0 = 0
																	mem64[stack + frame.aq_buf] = a0
																	a0 = s_aq
																	a1 = s_bbytes
																	addr_stack @a2, frame.aq_buf
																	invoke_ind @t1 // advise:contract _cb_aq_alloc_buf
																	if r0:32 ~= 0 then
																		goto .dbo_aq_dispose
																	end
																	a1 = mem64[stack + frame.aq_buf]
																	if a1 == 0 then
																		goto .dbo_aq_dispose
																	end
																	t0 = mem64[a1 + 8]
																	if t0 ~= 0 then
																		a2 = 0
																		while a2 <u s_bbytes do
																			a3 = 0
																			mem8[t0 + a2] = a3
																			a2 += 1
																		end
																	end
																	mem32[a1 + 16] = s_bbytes
																	t1 = mem64[s_ctx + DarwinAudioProcs.enqueue_buffer]
																	if t1 == 0 then
																		goto .dbo_aq_dispose
																	end
																	a0 = s_aq
																	a2 = 0
																	a3 = 0
																	invoke_ind @t1 // advise:contract _cb_aq_enqueue_buf
																	if r0:32 ~= 0 then
																		goto .dbo_aq_dispose
																	end
																	t0 = mem64[stack + frame.idx]
																	t0 += 1
																	mem64[stack + frame.idx] = t0
																	goto .dbo_alloc_loop

																	.dbo_start_aq:
																	t0 = _STATE_OPEN | _STATE_DARWIN_AQ
																	mem32[s_st + AudioStream.state] = t0
																	t1 = mem64[s_ctx + DarwinAudioProcs.start]
																	if t1 ~= 0 then
																		a0 = s_aq
																		a1 = 0
																		invoke_ind @t1 // advise:contract _cb_aq_start
																		if r0:32 ~= 0 then
																			goto .dbo_aq_dispose
																		end
																	end
																	r0 = OK
																	goto .dbo_done

																	.dbo_aq_dispose:
																	t1 = mem64[s_ctx + DarwinAudioProcs.dispose]
																	if t1 ~= 0 then
																		a0 = s_aq
																		a1 = 1
																		invoke_ind @t1 // advise:contract _cb_aq_stop
																	end
																	.dbo_aq_err:
																	t0 = 0
																	mem32[s_st + AudioStream.state] = t0
																	t0 = -1
																	mem64[s_st + AudioStream.backend_handle] = t0
																	r0 = ERR_OPEN
																	goto .dbo_done
																end

																// Generic AudioProcs callback backend
																t1 = mem64[s_ctx + AudioProcs.open]
																if t1 ~= 0 then
																	a0 = mem64[s_ctx + AudioProcs.user_ctx]
																	a1 = s_cfg
																	invoke_ind @t1 // advise:contract _cb_open
																	if r0 <s 0 then
																		t0 = 0
																		mem32[s_st + AudioStream.state] = t0
																		goto .dbo_done
																	end
																end
																t0 = _STATE_OPEN
																mem32[s_st + AudioStream.state] = t0
																r0 = OK
																.dbo_done:
															end
															ret
														end

													_backend_write:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_st @ abi.s0, s_wframes @ abi.s1, s_chunk @ abi.s2
															let s_ptr @ abi.s3, s_cons @ abi.s4

															frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
																s_st = a0
																s_wframes:32 = a1:32

																t0 = mem32[s_st + AudioStream.state]
																t0 &= _STATE_DARWIN_AQ
																if t0 ~= 0 then
																	r0 = s_wframes
																	goto .dbw_done
																end

																.dbw_loop:
																a0 = s_st
																a0 += AudioStream.buffered_frames
																invoke _atomic_load_u32
																if r0 == 0 then
																	goto .dbw_ret_ok
																end
																s_chunk = r0

																t0 = mem64[s_st + AudioStream.read_pos]
																t1 = mem64[s_st + AudioStream.ring_bytes]
																t1 -= t0
																s_ptr = mem64[s_st + AudioStream.ring_buf]
																s_ptr += t0

																a0 = mem32[s_st + AudioStream.frame_bytes]
																a1 = s_chunk
																a1 *= a0
																if a1 >u t1 then
																	a0 = t1
																	a1 = mem32[s_st + AudioStream.frame_bytes]
																	invoke _udiv64
																	s_chunk = r0
																end
																if s_chunk == 0 then
																	goto .dbw_ret_ok
																end

																t0 = mem64[s_st + AudioStream.procs]
																if t0 == 0 then
																	goto .dbw_ret_ok
																end
																t1 = mem64[t0 + AudioProcs.write]
																if t1 == 0 then
																	a0 = s_st
																	a1 = s_chunk
																	invoke _ring_advance
																	goto .dbw_loop
																end
																a0 = mem64[t0 + AudioProcs.user_ctx]
																a1 = s_ptr
																a2 = s_chunk
																invoke_ind @t1 // advise:contract _cb_write
																if r0 <s 0 then
																	goto .dbw_done
																end
																if r0 == 0 then
																	goto .dbw_ret_ok
																end
																if r0 >u s_chunk then
																	r0 = s_chunk
																end
																s_cons = r0
																a0 = s_st
																a1 = s_cons
																invoke _ring_advance
																if s_cons <u s_chunk then
																	goto .dbw_ret_ok
																end
																goto .dbw_loop

																.dbw_ret_ok:
																r0 = s_wframes
																.dbw_done:
															end
															ret
														end

													_backend_pause:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

															frame save abi.lr, align 16
																t0 = mem32[a0 + AudioStream.state]
																t0 &= _STATE_DARWIN_AQ
																if t0 ~= 0 then
																	t0 = mem64[a0 + AudioStream.procs]
																	if t0 ~= 0 then
																		a0 = mem64[a0 + AudioStream.backend_handle]
																		if a1 ~= 0 then
																			t1 = mem64[t0 + DarwinAudioProcs.pause]
																			if t1 ~= 0 then
																				invoke_ind @t1 // advise:contract _cb_aq_pause
																			end
																		else
																			t1 = mem64[t0 + DarwinAudioProcs.start]
																			if t1 ~= 0 then
																				a1 = 0
																				invoke_ind @t1 // advise:contract _cb_aq_start
																			end
																		end
																	end
																	r0 = OK
																	goto .dbp_done
																end
																t0 = mem64[a0 + AudioStream.procs]
																if t0 ~= 0 then
																	t1 = mem64[t0 + AudioProcs.pause]
																	if t1 ~= 0 then
																		a0 = mem64[t0 + AudioProcs.user_ctx]
																		invoke_ind @t1 // advise:contract _cb_pause
																		goto .dbp_done
																	end
																end
																r0 = OK
																.dbp_done:
															end
															ret
														end

													_backend_close:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_st @ abi.s0, s_aq @ abi.s1

															frame save abi.lr, abi.s0, abi.s1, align 16
																s_st = a0
																t0 = mem32[s_st + AudioStream.state]
																t0 &= _STATE_DARWIN_AQ
																if t0 ~= 0 then
																	t0 = mem64[s_st + AudioStream.procs]
																	s_aq = mem64[s_st + AudioStream.backend_handle]
																	if t0 ~= 0 then
																		t1 = mem64[t0 + DarwinAudioProcs.stop]
																		if t1 ~= 0 then
																			a0 = s_aq
																			a1 = 1
																			invoke_ind @t1 // advise:contract _cb_aq_stop
																		end
																		t0 = mem64[s_st + AudioStream.procs]
																		t1 = mem64[t0 + DarwinAudioProcs.dispose]
																		if t1 ~= 0 then
																			a0 = s_aq
																			a1 = 1
																			invoke_ind @t1 // advise:contract _cb_aq_stop
																		end
																	end
																	r0 = OK
																	goto .dbc_done
																end
																t0 = mem64[s_st + AudioStream.procs]
																if t0 ~= 0 then
																	t1 = mem64[t0 + AudioProcs.close]
																	if t1 ~= 0 then
																		a0 = mem64[t0 + AudioProcs.user_ctx]
																		invoke_ind @t1 // advise:contract _cb_close
																	end
																end
																r0 = OK
																.dbc_done:
															end
															ret
														end

													_backend_delay:
														do
															let a0 @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
															t0 = mem32[a0 + AudioStream.state]
															t0 &= _STATE_DARWIN_AQ
															if t0 == 0 then
																r0 = 0
																ret
															end
															t0 = mem64[a0 + AudioStream.backend_handle]
															if t0 <=s 0 then
																r0 = 0
																ret
															end
															r0 = mem32[a0 + AudioStream.aq_primed_frames]
															ret
														end

												else
													// Linux: CTX_RING_ONLY -> headless ring; >1 -> AudioProcs; 0 -> configured ALSA PCM
													_alsa_configure:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_fd @ abi.s0, s_st @ abi.s1, s_buf @ abi.s2
															let s_per @ abi.s3, s_cap @ abi.s4

															frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hw: u8[608], sw: u8[136]), align 16
																s_fd = a0
																s_st = a1

																// Zero hw_params (608 bytes)
																addr_stack @s_buf, frame.hw
																t0 = 0
																movi @t1, _SNDRV_PCM_HW_PARAMS_SIZE
																while t0 <u t1 do
																	a0 = 0
																	mem64[s_buf + t0] = a0
																	t0 += 8
																end

																// Access mask: SNDRV_PCM_ACCESS_RW_INTERLEAVED (bit 3)
																t0 = 1 << _SNDRV_PCM_ACCESS_RW_INTERLEAVED
																mem32[s_buf + 4] = t0

																// Format mask: S16_LE (bit 2) or FLOAT_LE (bit 14)
																t0 = mem16[s_st + AudioStream.format]
																if t0 == FMT_PCM_F32 then
																	t1 = 1 << _SNDRV_PCM_FORMAT_FLOAT_LE
																else
																	t1 = 1 << _SNDRV_PCM_FORMAT_S16_LE
																end
																mem32[s_buf + 36] = t1

																// Subformat mask: SNDRV_PCM_SUBFORMAT_STD (bit 0)
																t0 = 1 << _SNDRV_PCM_SUBFORMAT_STD
																mem32[s_buf + 68] = t0

																// Initialize all 21 intervals (offset 260..511) to [0, 0xFFFFFFFF]
																a1 = s_buf
																a1 += 260
																t0 = 0
																movi @a0, 0xFFFFFFFF
																while t0 <u 21 do
																	mem32[a1 + 4] = a0
																	a1 += 12
																	t0 += 1
																end

																// CHANNELS (interval idx 2 -> offset 284)
																t0 = mem16[s_st + AudioStream.channels]
																mem32[s_buf + 284] = t0
																mem32[s_buf + 288] = t0
																t1 = 4
																mem32[s_buf + 292] = t1

																// RATE (interval idx 3 -> offset 296)
																t0 = mem32[s_st + AudioStream.sample_rate]
																mem32[s_buf + 296] = t0
																mem32[s_buf + 300] = t0
																mem32[s_buf + 304] = t1

																// PERIOD_SIZE (idx 5 -> 320) & BUFFER_SIZE (idx 9 -> 368):
																// Allow hardware's full valid interval (integer=1) so tiny cap_frames never
																// drops below hardware DMA minimum; read back negotiated BUFFER_SIZE after HW_PARAMS.
																mem32[s_buf + 328] = t1
																mem32[s_buf + 376] = t1

																// rmask = 0xFFFFFFFF (refine all parameters)
																mem32[s_buf + 512] = a0

																a0 = s_fd
																movi @a1, _SNDRV_PCM_IOCTL_HW_PARAMS
																a2 = s_buf
																sys_trap sys.SYS_IOCTL
																if r0 <s 0 then
																	r0 = ERR_OPEN
																	goto .ac_done
																end

																// Read back kernel-negotiated hardware BUFFER_SIZE for sw_params.stop_threshold
																s_cap = mem32[s_buf + 368]
																if s_cap == 0 then
																	s_cap = mem32[s_st + AudioStream.cap_frames]
																end

																// Zero sw_params (136 bytes)
																addr_stack @s_buf, frame.sw
																t0 = 0
																movi @t1, _SNDRV_PCM_SW_PARAMS_SIZE
																while t0 <u t1 do
																	a0 = 0
																	mem64[s_buf + t0] = a0
																	t0 += 8
																end

																// period_step = 1, avail_min = 1, start_threshold = 1, stop_threshold = cap_frames
																t0 = 1
																mem32[s_buf + 4] = t0
																mem64[s_buf + 16] = t0
																mem64[s_buf + 32] = t0
																mem64[s_buf + 40] = s_cap
																movi @t0, 0x40000000
																mem64[s_buf + 64] = t0

																a0 = s_fd
																movi @a1, _SNDRV_PCM_IOCTL_SW_PARAMS
																a2 = s_buf
																sys_trap sys.SYS_IOCTL
																if r0 <s 0 then
																	r0 = ERR_OPEN
																	goto .ac_done
																end

																a0 = s_fd
																movi @a1, _SNDRV_PCM_IOCTL_PREPARE
																a2 = 0
																sys_trap sys.SYS_IOCTL
																if r0 <s 0 then
																	r0 = ERR_OPEN
																	goto .ac_done
																end

																r0 = OK
																.ac_done:
															end
															ret
														end

													_backend_open:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_st @ abi.s0, s_cfg @ abi.s1, s_ctx @ abi.s2, s_fd @ abi.s3

															frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
																s_st = a0
																s_cfg = a1
																s_ctx = a2
																if s_ctx == CTX_RING_ONLY then
																	t0 = _STATE_OPEN | _STATE_RING_ONLY
																	mem32[s_st + AudioStream.state] = t0
																	r0 = OK
																	goto .lbo_done
																end
																if s_ctx ~= 0 then
																	mem64[s_st + AudioStream.procs] = s_ctx
																	t1 = mem64[s_ctx + AudioProcs.open]
																	if t1 ~= 0 then
																		a0 = mem64[s_ctx + AudioProcs.user_ctx]
																		a1 = s_cfg
																		invoke_ind @t1 // advise:contract _cb_open
																		if r0 <s 0 then
																			t0 = 0
																			mem32[s_st + AudioStream.state] = t0
																			goto .lbo_done
																		end
																	end
																	t0 = _STATE_OPEN
																	mem32[s_st + AudioStream.state] = t0
																	r0 = OK
																	goto .lbo_done
																end

																a0 = sys.AT_FDCWD
																addr.near @a1, _alsa_dev_path
																a2 = sys.O_RDWR | sys.O_NONBLOCK
																if_arch x86
																	xor r10d, r10d
																elseif_arch aarch64
																	mov @a3, 0
																end
																sys_trap sys.SYS_OPENAT
																if r0 <s 0 then
																	t0 = 0
																	mem32[s_st + AudioStream.state] = t0
																	r0 = ERR_OPEN
																	goto .lbo_done
																end
																s_fd = r0
																a0 = s_fd
																a1 = s_st
																invoke _alsa_configure
																if r0 <s 0 then
																	a0 = s_fd
																	sys_trap sys.SYS_CLOSE
																	t0 = 0
																	mem32[s_st + AudioStream.state] = t0
																	r0 = ERR_OPEN
																	goto .lbo_done
																end
																mem64[s_st + AudioStream.backend_handle] = s_fd
																t0 = _STATE_OPEN
																mem32[s_st + AudioStream.state] = t0
																r0 = OK
																.lbo_done:
															end
															ret
														end

													_backend_write:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_st @ abi.s0, s_wframes @ abi.s1, s_chunk @ abi.s2
															let s_ptr @ abi.s3, s_fd @ abi.s4

															frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(xferi: u8[24]), align 16
																s_st = a0
																s_wframes:32 = a1:32

																.lbw_loop:
																a0 = s_st
																a0 += AudioStream.buffered_frames
																invoke _atomic_load_u32
																if r0 == 0 then
																	goto .lbw_ret_ok
																end
																s_chunk = r0

																t0 = mem64[s_st + AudioStream.read_pos]
																t1 = mem64[s_st + AudioStream.ring_bytes]
																t1 -= t0
																s_ptr = mem64[s_st + AudioStream.ring_buf]
																s_ptr += t0

																a0 = mem32[s_st + AudioStream.frame_bytes]
																a1 = s_chunk
																a1 *= a0
																if a1 >u t1 then
																	a0 = t1
																	a1 = mem32[s_st + AudioStream.frame_bytes]
																	invoke _udiv64
																	s_chunk = r0
																end
																if s_chunk == 0 then
																	goto .lbw_ret_ok
																end

																t0 = mem64[s_st + AudioStream.procs]
																if t0 ~= 0 then
																	t1 = mem64[t0 + AudioProcs.write]
																	if t1 == 0 then
																		a0 = s_st
																		a1 = s_chunk
																		invoke _ring_advance
																		goto .lbw_loop
																	end
																	a0 = mem64[t0 + AudioProcs.user_ctx]
																	a1 = s_ptr
																	a2 = s_chunk
																	invoke_ind @t1 // advise:contract _cb_write
																	if r0 <s 0 then
																		goto .lbw_done
																	end
																	if r0 == 0 then
																		goto .lbw_ret_ok
																	end
																	if r0 >u s_chunk then
																		r0 = s_chunk
																	end
																	s_fd = r0
																	a0 = s_st
																	a1 = s_fd
																	invoke _ring_advance
																	if s_fd <u s_chunk then
																		goto .lbw_ret_ok
																	end
																	goto .lbw_loop
																end

																s_fd = mem64[s_st + AudioStream.backend_handle]
																if s_fd <s 0 then
																	goto .lbw_ret_ok
																end

																t0 = 0
																mem64[stack + frame.xferi + 0] = t0
																mem64[stack + frame.xferi + 8] = s_ptr
																mem64[stack + frame.xferi + 16] = s_chunk
																a0 = s_fd
																movi @a1, _SNDRV_PCM_IOCTL_WRITEI_FRAMES
																addr_stack @a2, frame.xferi
																sys_trap sys.SYS_IOCTL
																t0 = -sys.EPIPE
																if r0 == t0 then
																	// XRUN recovery: prepare and retry once
																	a0 = s_fd
																	movi @a1, _SNDRV_PCM_IOCTL_PREPARE
																	a2 = 0
																	sys_trap sys.SYS_IOCTL
																	t0 = 0
																	mem64[stack + frame.xferi + 0] = t0
																	mem64[stack + frame.xferi + 8] = s_ptr
																	mem64[stack + frame.xferi + 16] = s_chunk
																	a0 = s_fd
																	movi @a1, _SNDRV_PCM_IOCTL_WRITEI_FRAMES
																	addr_stack @a2, frame.xferi
																	sys_trap sys.SYS_IOCTL
																end
																t0 = -sys.EAGAIN
																if r0 == t0 then
																	goto .lbw_ret_ok
																end
																if r0 <s 0 then
																	r0 = ERR_IO
																	goto .lbw_done
																end
																t0 = mem64[stack + frame.xferi + 0]
																if t0 <=s 0 then
																	goto .lbw_ret_ok
																end
																if t0 >u s_chunk then
																	t0 = s_chunk
																end
																s_fd = t0
																a0 = s_st
																a1 = s_fd
																invoke _ring_advance
																if s_fd <u s_chunk then
																	goto .lbw_ret_ok
																end
																goto .lbw_loop

																.lbw_ret_ok:
																r0 = s_wframes
																.lbw_done:
															end
															ret
														end

													_backend_pause:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

															frame save abi.lr, align 16
																t0 = mem64[a0 + AudioStream.procs]
																if t0 ~= 0 then
																	t1 = mem64[t0 + AudioProcs.pause]
																	if t1 ~= 0 then
																		a0 = mem64[t0 + AudioProcs.user_ctx]
																		invoke_ind @t1 // advise:contract _cb_pause
																		goto .lbp_done
																	end
																	r0 = OK
																	goto .lbp_done
																end
																t0 = mem64[a0 + AudioStream.backend_handle]
																if t0 >=s 0 then
																	a2 = a1
																	a0 = t0
																	movi @a1, _SNDRV_PCM_IOCTL_PAUSE
																	sys_trap sys.SYS_IOCTL
																end
																r0 = OK
																.lbp_done:
															end
															ret
														end

													_backend_close:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
															let s_fd @ abi.s0

															frame save abi.lr, abi.s0, align 16
																t0 = mem64[a0 + AudioStream.procs]
																if t0 ~= 0 then
																	t1 = mem64[t0 + AudioProcs.close]
																	if t1 ~= 0 then
																		a0 = mem64[t0 + AudioProcs.user_ctx]
																		invoke_ind @t1 // advise:contract _cb_close
																	end
																	r0 = OK
																	goto .lbc_done
																end
																s_fd = mem64[a0 + AudioStream.backend_handle]
																if s_fd >=s 0 then
																	a0 = s_fd
																	movi @a1, _SNDRV_PCM_IOCTL_DROP
																	a2 = 0
																	sys_trap sys.SYS_IOCTL
																	a0 = s_fd
																	sys_trap sys.SYS_CLOSE
																end
																r0 = OK
																.lbc_done:
															end
															ret
														end

													_backend_delay:
														do
															let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
															let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

															frame save abi.lr, locals(hw_delay: i64), align 16
																t0 = mem32[a0 + AudioStream.state]
																t0 &= _STATE_RING_ONLY
																if t0 ~= 0 then
																	r0 = 0
																	goto .lbd_done
																end
																t1 = mem64[a0 + AudioStream.procs]
																if t1 ~= 0 then
																	r0 = 0
																	goto .lbd_done
																end
																a0 = mem64[a0 + AudioStream.backend_handle]
																if a0 <s 0 then
																	r0 = 0
																	goto .lbd_done
																end
																t0 = 0
																mem64[stack + frame.hw_delay] = t0
																movi @a1, _SNDRV_PCM_IOCTL_DELAY
																addr_stack @a2, frame.hw_delay
																sys_trap sys.SYS_IOCTL
																if r0 ~= 0 then
																	r0 = 0
																	goto .lbd_done
																end
																t0 = mem64[stack + frame.hw_delay]
																if t0 <=s 0 then
																	r0 = 0
																else
																	r0 := t0
																end
																.lbd_done:
															end
															ret
														end
												end

												// ---- Public Cross-OS API (Linux & Darwin Portable `do ... end`) ----

												// available_frames(stream: *const AudioStream) -> u32
												available_frames:
													do
														let a0 @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0

														frame save abi.lr, align 16
															if a0 == 0 then
																r0 = 0
																goto .af_done
															end
															t0 = mem32[a0 + AudioStream.state]
															t0 &= _STATE_OPEN
															if t0 == 0 then
																r0 = 0
																goto .af_done
															end
															t0 = mem32[a0 + AudioStream.state]
															t0 &= _STATE_RUBY_AUD1
															if t0 ~= 0 then
																invoke _ruby_delay_frames
																goto .af_done
															end
															a0 += AudioStream.buffered_frames
															invoke _atomic_load_u32
															.af_done:
														end
														ret
													end

												// writable_frames(stream: *const AudioStream) -> u32
												writable_frames:
													do
														let a0 @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
														let s_cap @ abi.s0

														frame save abi.lr, abi.s0, align 16
															if a0 == 0 then
																r0 = 0
																goto .wfq_done
															end
															t0 = mem32[a0 + AudioStream.state]
															t0 &= _STATE_OPEN
															if t0 == 0 then
																r0 = 0
																goto .wfq_done
															end
															t0 = mem32[a0 + AudioStream.state]
															t0 &= _STATE_RUBY_AUD1
															if t0 ~= 0 then
																invoke _ruby_writable_frames
																goto .wfq_done
															end
															s_cap = mem32[a0 + AudioStream.cap_frames]
															a0 += AudioStream.buffered_frames
															invoke _atomic_load_u32
															if r0 >=u s_cap then
																r0 = 0
															else
																s_cap -= r0
																r0:32 := s_cap:32
															end
															.wfq_done:
														end
														ret
													end

												// delay_frames(stream: *const AudioStream) -> u32
												delay_frames:
													do
														let a0 @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
														let s_st @ abi.s0, s_del @ abi.s1

														frame save abi.lr, abi.s0, abi.s1, align 16
															s_st = a0
															if s_st == 0 then
																r0 = 0
																goto .df_done
															end
															t0 = mem32[s_st + AudioStream.state]
															t0 &= _STATE_OPEN
															if t0 == 0 then
																r0 = 0
																goto .df_done
															end
															t0 = mem32[s_st + AudioStream.state]
															t0 &= _STATE_RUBY_AUD1
															if t0 ~= 0 then
																a0 = s_st
																invoke _ruby_delay_frames
																goto .df_done
															end
															a0 = s_st
															a0 += AudioStream.buffered_frames
															invoke _atomic_load_u32
															s_del:32 = r0:32

															a0 = s_st
															invoke _backend_delay
															s_del += r0
															r0:32 := s_del:32
															.df_done:
														end
														ret
													end

												// sample_rate(stream: *const AudioStream) -> u32
												sample_rate:
													do
														let st @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
														if st == 0 then
															r0 = 0
															ret
														end
														t0 = mem32[st + AudioStream.state]
														t0 &= _STATE_OPEN
														if t0 == 0 then
															r0 = 0
															ret
														end
														r0 = mem32[st + AudioStream.sample_rate]
														ret
													end

												// channels(stream: *const AudioStream) -> u32
												channels:
													do
														let st @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
														if st == 0 then
															r0 = 0
															ret
														end
														t0 = mem32[st + AudioStream.state]
														t0 &= _STATE_OPEN
														if t0 == 0 then
															r0 = 0
															ret
														end
														r0 = mem16[st + AudioStream.channels]
														ret
													end

												// open(stream: *AudioStream, cfg: *const AudioConfig) -> i64
												open:
													do
														let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
														let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
														let s_st @ abi.s0, s_cfg @ abi.s1, s_fbytes @ abi.s2
														let s_bframes @ abi.s3

														frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
															s_st = a0
															s_cfg = a1

															if s_st == 0 then
																goto .op_invalid
															end
															if s_cfg == 0 then
																goto .op_invalid
															end

															t0 = mem64[s_cfg + AudioConfig.platform_ctx]
															if t0 >u CTX_RING_ONLY then
																t1 = mem64[t0 + RubyAudioCtx.magic]
																movi @a2, RUBY_AUDIO_CTX_MAGIC
																if t1 == a2 then
																	a0 = s_st
																	a1 = s_cfg
																	a2 = t0
																	invoke _ruby_open
																	goto .op_done
																end
															end

															t0 = mem32[s_cfg + AudioConfig.sample_rate]
															movi @t1, 8000
															if t0 <u t1 then
																goto .op_invalid
															end
															movi @t1, 192000
															if t0 >u t1 then
																goto .op_invalid
															end

															t0 = mem16[s_cfg + AudioConfig.channels]
															if t0 == 0 then
																goto .op_invalid
															end
															if t0 >u 8 then
																goto .op_invalid
															end

															t1 = mem16[s_cfg + AudioConfig.format]
															if t1 == FMT_PCM_I16 then
																s_fbytes = t0
																s_fbytes <<= 1
															elseif t1 == FMT_PCM_F32 then
																s_fbytes = t0
																s_fbytes <<= 2
															else
																goto .op_invalid
															end

															s_bframes = mem32[s_cfg + AudioConfig.buffer_frames]
															if s_bframes == 0 then
																goto .op_invalid
															end
															t0 = mem64[s_cfg + AudioConfig.ring_buf]
															if t0 == 0 then
																goto .op_invalid
															end
															t1 = s_bframes
															t1 *= s_fbytes
															a2 = mem64[s_cfg + AudioConfig.ring_bytes]
															if a2 <u t1 then
																goto .op_invalid
															end

															mem64[s_st + AudioStream.ring_buf] = t0
															mem64[s_st + AudioStream.ring_bytes] = t1
															t0 = 0
															mem64[s_st + AudioStream.read_pos] = t0
															mem64[s_st + AudioStream.write_pos] = t0
															mem32[s_st + AudioStream.buffered_frames] = t0
															mem32[s_st + AudioStream.cap_frames] = s_bframes
															t0 = mem32[s_cfg + AudioConfig.sample_rate]
															mem32[s_st + AudioStream.sample_rate] = t0
															mem32[s_st + AudioStream.frame_bytes] = s_fbytes
															t0 = mem16[s_cfg + AudioConfig.channels]
															mem16[s_st + AudioStream.channels] = t0
															t0 = mem16[s_cfg + AudioConfig.format]
															mem16[s_st + AudioStream.format] = t0
															t0 = -1
															mem64[s_st + AudioStream.backend_handle] = t0
															t0 = 0
															mem64[s_st + AudioStream.procs] = t0
															mem32[s_st + AudioStream.win_submit_frame] = t0
															mem32[s_st + AudioStream.win_inflight_frames] = t0
															mem32[s_st + AudioStream.win_hdr_mask] = t0
															mem32[s_st + AudioStream.aq_primed_frames] = t0

															a0 = s_st
															a1 = s_cfg
															a2 = mem64[s_cfg + AudioConfig.platform_ctx]
															invoke _backend_open
															goto .op_done

															.op_invalid:
															r0 = ERR_INVALID
															.op_done:
														end
														ret
													end

												// read_frames(stream: *AudioStream, dst_pcm: *u8, max_frames: u32) -> i64
												read_frames:
													do
														let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
														let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
														let s_st @ abi.s0, s_dst @ abi.s1, s_frames @ abi.s2
														let s_rpos @ abi.s3, s_bytes @ abi.s4

														frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
															s_st = a0
															s_dst = a1
															s_frames:32 = a2:32

															if s_st == 0 then
																goto .rf_invalid
															end
															t0 = mem32[s_st + AudioStream.state]
															t0 &= _STATE_OPEN
															if t0 == 0 then
																goto .rf_invalid
															end
															if s_frames == 0 then
																r0 = 0
																goto .rf_done
															end
															if s_dst == 0 then
																goto .rf_invalid
															end

															a0 = s_st
															a0 += AudioStream.buffered_frames
															invoke _atomic_load_u32
															if r0 == 0 then
																goto .rf_done
															end
															if s_frames >u r0 then
																s_frames = r0
															end

															t0 = mem32[s_st + AudioStream.frame_bytes]
															s_bytes = s_frames
															s_bytes *= t0

															s_rpos = mem64[s_st + AudioStream.read_pos]
															a0 = mem64[s_st + AudioStream.ring_buf]
															a1 = mem64[s_st + AudioStream.ring_bytes]
															a2 = s_dst
															t0 = s_bytes
															while t0 ~= 0 do
																t1 = mem8[a0 + s_rpos]
																mem8[a2] = t1
																a2 += 1
																s_rpos += 1
																if s_rpos >=u a1 then
																	s_rpos = 0
																end
																t0 -= 1
															end
															mem64[s_st + AudioStream.read_pos] = s_rpos

															a0 = s_st
															a0 += AudioStream.buffered_frames
															a1 = s_frames
															invoke _atomic_sub_u32

															r0 = s_frames
															goto .rf_done

															.rf_invalid:
															r0 = ERR_INVALID
															.rf_done:
														end
														ret
													end

												// write_frames(stream: *AudioStream, pcm_ptr: *const u8, frame_count: u32) -> i64
												write_frames:
													do
														let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
														let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
														let s_st @ abi.s0, s_pcm @ abi.s1, s_frames @ abi.s2
														let s_bytes @ abi.s3, s_wpos @ abi.s4

														frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prev_wpos: u64, prev_rpos: u64), align 16
															s_st = a0
															s_pcm = a1
															s_frames:32 = a2:32

															if s_st == 0 then
																goto .wf_invalid
															end
															t0 = mem32[s_st + AudioStream.state]
															t1 = t0
															t1 &= _STATE_OPEN
															if t1 == 0 then
																goto .wf_invalid
															end
															t1 = t0
															t1 &= _STATE_RUBY_AUD1
															if t1 ~= 0 then
																a0 = s_st
																a1 = s_pcm
																a2 = s_frames
																invoke _ruby_write_frames
																goto .wf_done
															end
															if s_frames ~= 0 then
																if s_pcm == 0 then
																	goto .wf_invalid
																end
															end

															// Pre-drain any ready pending ring frames before checking cap_frames
															// (also allows write_frames(stream, pcm, 0) to flush pending audio)
															t0 = mem32[s_st + AudioStream.state]
															t0 &= _STATE_PAUSED | _STATE_RING_ONLY
															if t0 == 0 then
																a0 = s_st
																a0 += AudioStream.buffered_frames
																invoke _atomic_load_u32
																if r0 ~= 0 then
																	a0 = s_st
																	a1 = 0
																	invoke _backend_write
																	if r0 <s 0 then
																		goto .wf_done
																	end
																end
															end

															if s_frames == 0 then
																r0 = 0
																goto .wf_done
															end

															a0 = s_st
															a0 += AudioStream.buffered_frames
															invoke _atomic_load_u32
															t0 = mem32[s_st + AudioStream.cap_frames]
															if r0 >=u t0 then
																r0 = 0
																goto .wf_done
															end
															t0 -= r0
															if s_frames >u t0 then
																s_frames = t0
															end

															t0 = mem32[s_st + AudioStream.frame_bytes]
															s_bytes = s_frames
															s_bytes *= t0

															s_wpos = mem64[s_st + AudioStream.write_pos]
															mem64[stack + frame.prev_wpos] = s_wpos
															t0 = mem64[s_st + AudioStream.read_pos]
															mem64[stack + frame.prev_rpos] = t0

															a0 = mem64[s_st + AudioStream.ring_buf]
															a1 = mem64[s_st + AudioStream.ring_bytes]
															a2 = s_pcm
															t0 = s_bytes
															while t0 ~= 0 do
																t1 = mem8[a2]
																mem8[a0 + s_wpos] = t1
																a2 += 1
																s_wpos += 1
																if s_wpos >=u a1 then
																	s_wpos = 0
																end
																t0 -= 1
															end
															mem64[s_st + AudioStream.write_pos] = s_wpos

															a0 = s_st
															a0 += AudioStream.buffered_frames
															a1 = s_frames
															invoke _atomic_add_u32

															t0 = mem32[s_st + AudioStream.state]
															t0 &= _STATE_PAUSED | _STATE_RING_ONLY
															if t0 ~= 0 then
																r0 = s_frames
																goto .wf_done
															end

															a0 = s_st
															a1 = s_frames
															invoke _backend_write
															if r0 <s 0 then
																// If no frames were consumed during this backend write, roll back
																// our newly queued frames so caller retry never duplicates audio.
																t0 = mem64[s_st + AudioStream.read_pos]
																t1 = mem64[stack + frame.prev_rpos]
																if t0 == t1 then
																	s_bytes = r0
																	t0 = mem64[stack + frame.prev_wpos]
																	mem64[s_st + AudioStream.write_pos] = t0
																	a0 = s_st
																	a0 += AudioStream.buffered_frames
																	a1 = s_frames
																	invoke _atomic_sub_u32
																	r0 = s_bytes
																else
																	r0 = s_frames
																end
															end
															goto .wf_done

															.wf_invalid:
															r0 = ERR_INVALID
															.wf_done:
														end
														ret
													end

												// pause(stream: *AudioStream, paused: bool) -> i64
												pause:
													do
														let a0 @ abi.arg0, a1 @ abi.arg1
														let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
														let s_st @ abi.s0, s_paused @ abi.s1

														frame save abi.lr, abi.s0, abi.s1, align 16
															s_st = a0
															s_paused = a1
															s_paused &= 0xFF

															if s_st == 0 then
																r0 = ERR_INVALID
																goto .pa_done
															end
															t0 = mem32[s_st + AudioStream.state]
															t1 = t0
															t1 &= _STATE_OPEN
															if t1 == 0 then
																r0 = ERR_INVALID
																goto .pa_done
															end

															if s_paused ~= 0 then
																t0 |= _STATE_PAUSED
															else
																t1 = _STATE_PAUSED
																t1 = ~t1
																t0 &= t1
															end
															mem32[s_st + AudioStream.state] = t0

															t1 = t0
															t1 &= _STATE_RUBY_AUD1
															if t1 ~= 0 then
																a0 = s_st
																a1 = 0
																if s_paused ~= 0 then
																	a1 = 1
																end
																invoke _ruby_pause
																goto .pa_done
															end

															a0 = s_st
															a1 = 0
															if s_paused ~= 0 then
																a1 = 1
															end
															invoke _backend_pause
															if r0 <s 0 then
																goto .pa_done
															end

															// On resume, flush any queued ring frames to push backends
															if s_paused == 0 then
																t0 = mem32[s_st + AudioStream.state]
																t0 &= _STATE_RING_ONLY
																if t0 == 0 then
																	a0 = s_st
																	a0 += AudioStream.buffered_frames
																	invoke _atomic_load_u32
																	if r0 ~= 0 then
																		a0 = s_st
																		a1 = 0
																		invoke _backend_write
																		if r0 <s 0 then
																			goto .pa_done
																		end
																	end
																end
															end
															r0 = OK
															.pa_done:
														end
														ret
													end

												// close(stream: *AudioStream) -> i64 (idempotent)
												close:
													do
														let a0 @ abi.arg0
														let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
														let s_st @ abi.s0

														frame save abi.lr, abi.s0, align 16
															s_st = a0
															if s_st == 0 then
																r0 = OK
																goto .cl_done
															end

															t0 = mem32[s_st + AudioStream.state]
															t1 = t0
															t1 &= _STATE_OPEN
															if t1 == 0 then
																r0 = OK
																goto .cl_done
															end

															t1 = t0
															t1 &= _STATE_RUBY_AUD1
															if t1 ~= 0 then
																a0 = s_st
																invoke _ruby_close
															else
																a0 = s_st
																invoke _backend_close
															end

															t0 = 0
															mem32[s_st + AudioStream.state] = t0
															mem32[s_st + AudioStream.buffered_frames] = t0
															mem64[s_st + AudioStream.read_pos] = t0
															mem64[s_st + AudioStream.write_pos] = t0
															mem64[s_st + AudioStream.procs] = t0
															mem32[s_st + AudioStream.aq_primed_frames] = t0
															t0 = -1
															mem64[s_st + AudioStream.backend_handle] = t0
															r0 = OK
															.cl_done:
														end
														ret
													end
												end
											end

											// ============================================================================
											// Windows winmm.dll Implementation (win64_x64 & win64_a64, Triple-Buffered Ring WAVEHDR)
											// ============================================================================

											if_abi win64
												contract iat_waveOutOpen
													callback
														inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end

													contract iat_waveOutPrepareHeader
														callback
															inputs    abi.arg0, abi.arg1, abi.arg2
															outputs   abi.ret0
															clobbers  abi.volatile, flags
															stack_max 0
															stack_net 0
														end

														contract iat_waveOutUnprepareHeader
															callback
																inputs    abi.arg0, abi.arg1, abi.arg2
																outputs   abi.ret0
																clobbers  abi.volatile, flags
																stack_max 0
																stack_net 0
															end

															contract iat_waveOutWrite
																callback
																	inputs    abi.arg0, abi.arg1, abi.arg2
																	outputs   abi.ret0
																	clobbers  abi.volatile, flags
																	stack_max 0
																	stack_net 0
																end

																contract iat_waveOutPause
																	callback
																		inputs    abi.arg0
																		outputs   abi.ret0
																		clobbers  abi.volatile, flags
																		stack_max 0
																		stack_net 0
																	end

																	contract iat_waveOutRestart
																		callback
																			inputs    abi.arg0
																			outputs   abi.ret0
																			clobbers  abi.volatile, flags
																			stack_max 0
																			stack_net 0
																		end

																		contract iat_waveOutReset
																			callback
																				inputs    abi.arg0
																				outputs   abi.ret0
																				clobbers  abi.volatile, flags
																				stack_max 0
																				stack_net 0
																			end

																			contract iat_waveOutClose
																				callback
																					inputs    abi.arg0
																					outputs   abi.ret0
																					clobbers  abi.volatile, flags
																					stack_max 0
																					stack_net 0
																				end

																				contract _win_reap_headers
																					inputs    abi.arg0
																					outputs   none
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 128
																					stack_net 0
																				end

																				contract _win_submit_headers
																					inputs    abi.arg0
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 128
																					stack_net 0
																				end

																				region text, align=16

																					emit _ruby_text

																				if_arch x86_64
																					// available_frames(rcx=stream) -> eax=u32
																					available_frames:
																						frame save rbx, outargs 32, align 16
																							mov rbx, rcx
																							xor eax, eax
																							test rbx, rbx
																							jz .af_x64_ret
																							mov edx, [rbx + AudioStream.state]
																							test edx, _STATE_OPEN
																							jz .af_x64_ret
																							test edx, _STATE_RUBY_AUD1
																							jz .af_x64_win
																							mov rcx, rbx
																							call _ruby_delay_frames
																							jmp .af_x64_ret
																						.af_x64_win:
																							test edx, _STATE_RING_ONLY
																							jnz .af_x64_read
																							mov rcx, rbx
																							call _win_reap_headers
																						.af_x64_read:
																							mov eax, [rbx + AudioStream.buffered_frames]
																						.af_x64_ret:
																						end
																						ret

																						// delay_frames(rcx=stream) -> eax=u32
																					delay_frames:
																						frame save rbx, outargs 32, align 16
																							mov rbx, rcx
																							xor eax, eax
																							test rbx, rbx
																							jz .df_x64_ret
																							mov edx, [rbx + AudioStream.state]
																							test edx, _STATE_OPEN
																							jz .df_x64_ret
																							test edx, _STATE_RUBY_AUD1
																							jz .df_x64_win
																							mov rcx, rbx
																							call _ruby_delay_frames
																							jmp .df_x64_ret
																						.df_x64_win:
																							test edx, _STATE_RING_ONLY
																							jnz .df_x64_read
																							mov rcx, rbx
																							call _win_reap_headers
																						.df_x64_read:
																							mov eax, [rbx + AudioStream.buffered_frames]
																						.df_x64_ret:
																						end
																						ret

																						// sample_rate(rcx=stream) -> eax=u32
																					sample_rate:
																						xor eax, eax
																						test rcx, rcx
																						jz .sr_x64_ret
																						mov edx, [rcx + AudioStream.state]
																						test edx, _STATE_OPEN
																						jz .sr_x64_ret
																						mov eax, [rcx + AudioStream.sample_rate]
																					.sr_x64_ret:
																						ret

																						// channels(rcx=stream) -> eax=u32
																					channels:
																						xor eax, eax
																						test rcx, rcx
																						jz .ch_x64_ret
																						mov edx, [rcx + AudioStream.state]
																						test edx, _STATE_OPEN
																						jz .ch_x64_ret
																						movzx eax, word [rcx + AudioStream.channels]
																					.ch_x64_ret:
																						ret

																						// writable_frames(rcx=stream) -> eax=u32
																					writable_frames:
																						frame save rbx, outargs 32, align 16
																							mov rbx, rcx
																							xor eax, eax
																							test rbx, rbx
																							jz .wf_x64_ret
																							mov edx, [rbx + AudioStream.state]
																							test edx, _STATE_OPEN
																							jz .wf_x64_ret
																							test edx, _STATE_RUBY_AUD1
																							jz .wf_x64_win
																							mov rcx, rbx
																							call _ruby_writable_frames
																							jmp .wf_x64_ret
																						.wf_x64_win:
																							test edx, _STATE_RING_ONLY
																							jnz .wf_x64_read
																							mov rcx, rbx
																							call _win_reap_headers
																						.wf_x64_read:
																							mov eax, [rbx + AudioStream.cap_frames]
																							mov edx, [rbx + AudioStream.buffered_frames]
																							cmp edx, eax
																							jae .wf_x64_zero
																							sub eax, edx
																							jmp .wf_x64_ret
																						.wf_x64_zero:
																							xor eax, eax
																						.wf_x64_ret:
																						end
																						ret

																						// _win_reap_headers(rcx=stream) — unprepare WHDR_DONE headers & advance ring_buf
																					_win_reap_headers:
																						frame save rbx, r12, r13, r14, rsi, outargs 32, align 16
																							mov rbx, rcx
																							mov rsi, [rbx + AudioStream.backend_handle]
																							test rsi, rsi
																							jz .wrx_done
																							xor r12d, r12d
																							mov r13d, 1
																							lea r14, [rbx + AudioStream.win_hdr_buf]
																						.wrx_loop:
																							cmp r12d, _WIN_HDR_COUNT
																							jae .wrx_done
																							test [rbx + AudioStream.win_hdr_mask], r13d
																							jz .wrx_next
																							mov eax, [r14 + 24]
																							test eax, _WHDR_DONE
																							jz .wrx_next
																							mov rcx, rsi
																							mov rdx, r14
																							mov r8d, _WAVEHDR_SIZE
																							call [iat_waveOutUnprepareHeader] // advise:contract iat_waveOutUnprepareHeader
																							mov eax, r13d
																							not eax
																							and [rbx + AudioStream.win_hdr_mask], eax
																							mov eax, [rbx + AudioStream.win_hdr_frames + r12 * 4]
																							mov dword [rbx + AudioStream.win_hdr_frames + r12 * 4], 0
																							mov ecx, [rbx + AudioStream.win_inflight_frames]
																							cmp ecx, eax
																							jb .wrx_zero_inf
																							sub ecx, eax
																							jmp .wrx_set_inf
																						.wrx_zero_inf:
																							xor ecx, ecx
																						.wrx_set_inf:
																							mov [rbx + AudioStream.win_inflight_frames], ecx
																							mov edx, eax
																							mov ecx, [rbx + AudioStream.frame_bytes]
																							imul rdx, rcx
																							add rdx, [rbx + AudioStream.read_pos]
																							mov r8, [rbx + AudioStream.ring_bytes]
																						.wrx_wrap:
																							cmp rdx, r8
																							jb .wrx_rpos_ok
																							sub rdx, r8
																							jmp .wrx_wrap
																						.wrx_rpos_ok:
																							mov [rbx + AudioStream.read_pos], rdx
																							neg eax
																							lock xadd [rbx + AudioStream.buffered_frames], eax
																						.wrx_next:
																							inc r12d
																							shl r13d, 1
																							add r14, _WAVEHDR_SIZE
																							jmp .wrx_loop
																						.wrx_done:
																						end
																						ret

																						// _win_submit_headers(rcx=stream) -> rax=OK or ERR_IO
																					_win_submit_headers:
																						frame save rbx, r12, r13, r14, rsi, outargs 32, align 16
																							mov rbx, rcx
																						.wsx_loop:
																							mov eax, [rbx + AudioStream.buffered_frames]
																							mov edx, [rbx + AudioStream.win_inflight_frames]
																							cmp eax, edx
																							jbe .wsx_ok
																							sub eax, edx
																							mov esi, eax

																							xor r12d, r12d
																							mov r13d, 1
																							lea r14, [rbx + AudioStream.win_hdr_buf]
																							mov ecx, [rbx + AudioStream.win_hdr_mask]
																						.wsx_find:
																							cmp r12d, _WIN_HDR_COUNT
																							jae .wsx_ok
																							test ecx, r13d
																							jz .wsx_slot
																							inc r12d
																							shl r13d, 1
																							add r14, _WAVEHDR_SIZE
																							jmp .wsx_find

																						.wsx_slot:
																							mov eax, [rbx + AudioStream.cap_frames]
																							mov ecx, [rbx + AudioStream.win_submit_frame]
																							sub eax, ecx
																							cmp esi, eax
																							jbe .wsx_clamped
																							mov esi, eax
																						.wsx_clamped:
																							test esi, esi
																							jz .wsx_ok

																							mov edx, [rbx + AudioStream.frame_bytes]
																							mov eax, ecx
																							imul rax, rdx
																							add rax, [rbx + AudioStream.ring_buf]
																							mov [r14 + 0], rax
																							mov eax, esi
																							imul rax, rdx
																							mov [r14 + 8], eax
																							mov dword [r14 + 12], 0
																							mov qword [r14 + 16], 0
																							mov dword [r14 + 24], 0
																							mov dword [r14 + 28], 0
																							mov qword [r14 + 32], 0
																							mov qword [r14 + 40], 0

																							mov rcx, [rbx + AudioStream.backend_handle]
																							mov rdx, r14
																							mov r8d, _WAVEHDR_SIZE
																							call [iat_waveOutPrepareHeader] // advise:contract iat_waveOutPrepareHeader
																							test eax, eax
																							jnz .wsx_err

																							mov rcx, [rbx + AudioStream.backend_handle]
																							mov rdx, r14
																							mov r8d, _WAVEHDR_SIZE
																							call [iat_waveOutWrite] // advise:contract iat_waveOutWrite
																							test eax, eax
																							jz .wsx_submitted

																							mov rcx, [rbx + AudioStream.backend_handle]
																							mov rdx, r14
																							mov r8d, _WAVEHDR_SIZE
																							call [iat_waveOutUnprepareHeader] // advise:contract iat_waveOutUnprepareHeader
																							jmp .wsx_err

																						.wsx_submitted:
																							or [rbx + AudioStream.win_hdr_mask], r13d
																							mov [rbx + AudioStream.win_hdr_frames + r12 * 4], esi
																							add [rbx + AudioStream.win_inflight_frames], esi
																							mov eax, [rbx + AudioStream.win_submit_frame]
																							add eax, esi
																							cmp eax, [rbx + AudioStream.cap_frames]
																							jb .wsx_set_sf
																							xor eax, eax
																						.wsx_set_sf:
																							mov [rbx + AudioStream.win_submit_frame], eax
																							jmp .wsx_loop

																						.wsx_ok:
																							xor eax, eax
																							jmp .wsx_done
																						.wsx_err:
																							mov rax, ERR_IO
																						.wsx_done:
																						end
																						ret

																						// open(rcx=stream, rdx=cfg) -> rax=OK / negative err
																					open:
																						frame save rbx, r12, r13, r14, outargs 48, locals(wfx: u8[24], hwo: u64), align 16
																							mov rbx, rcx
																							mov r12, rdx
																							test rbx, rbx
																							jz .wop_inv
																							test r12, r12
																							jz .wop_inv

																							mov rax, [r12 + AudioConfig.platform_ctx]
																							cmp rax, CTX_RING_ONLY
																							jbe .wop_std
																							mov rcx, [rax + RubyAudioCtx.magic]
																							mov rdx, RUBY_AUDIO_CTX_MAGIC
																							cmp rcx, rdx
																							jne .wop_std
																							mov rcx, rbx
																							mov rdx, r12
																							mov r8, rax
																							call _ruby_open
																							jmp .wop_done
																						.wop_std:
																							mov eax, [r12 + AudioConfig.sample_rate]
																							cmp eax, 8000
																							jb .wop_inv
																							cmp eax, 192000
																							ja .wop_inv

																							movzx r13d, word [r12 + AudioConfig.channels]
																							test r13d, r13d
																							jz .wop_inv
																							cmp r13d, 8
																							ja .wop_inv

																							movzx eax, word [r12 + AudioConfig.format]
																							cmp eax, FMT_PCM_I16
																							je .wop_i16
																							cmp eax, FMT_PCM_F32
																							je .wop_f32
																							jmp .wop_inv
																						.wop_i16:
																							mov r14d, r13d
																							shl r14d, 1
																							jmp .wop_chkbuf
																						.wop_f32:
																							mov r14d, r13d
																							shl r14d, 2
																						.wop_chkbuf:
																							mov ecx, [r12 + AudioConfig.buffer_frames]
																							test ecx, ecx
																							jz .wop_inv
																							mov rdx, [r12 + AudioConfig.ring_buf]
																							test rdx, rdx
																							jz .wop_inv
																							mov eax, ecx
																							imul rax, r14
																							cmp [r12 + AudioConfig.ring_bytes], rax
																							jb .wop_inv

																							mov [rbx + AudioStream.ring_buf], rdx
																							mov [rbx + AudioStream.ring_bytes], rax
																							mov qword [rbx + AudioStream.read_pos], 0
																							mov qword [rbx + AudioStream.write_pos], 0
																							mov dword [rbx + AudioStream.buffered_frames], 0
																							mov [rbx + AudioStream.cap_frames], ecx
																							mov eax, [r12 + AudioConfig.sample_rate]
																							mov [rbx + AudioStream.sample_rate], eax
																							mov [rbx + AudioStream.frame_bytes], r14d
																							mov [rbx + AudioStream.channels], r13w
																							movzx eax, word [r12 + AudioConfig.format]
																							mov [rbx + AudioStream.format], ax
																							mov qword [rbx + AudioStream.backend_handle], 0
																							mov qword [rbx + AudioStream.procs], 0
																							mov dword [rbx + AudioStream.win_submit_frame], 0
																							mov dword [rbx + AudioStream.win_inflight_frames], 0
																							mov dword [rbx + AudioStream.win_hdr_mask], 0
																							mov dword [rbx + AudioStream.win_hdr_frames + 0], 0
																							mov dword [rbx + AudioStream.win_hdr_frames + 4], 0
																							mov dword [rbx + AudioStream.win_hdr_frames + 8], 0

																							cmp qword [r12 + AudioConfig.platform_ctx], CTX_RING_ONLY
																							je .wop_ring_only

																							movzx eax, word [r12 + AudioConfig.format]
																							cmp eax, FMT_PCM_F32
																							je .wop_wfx_flt
																							mov word [rsp + frame.wfx + 0], _WAVE_FORMAT_PCM
																							mov word [rsp + frame.wfx + 14], 16
																							jmp .wop_wfx_common
																						.wop_wfx_flt:
																							mov word [rsp + frame.wfx + 0], _WAVE_FORMAT_FLT
																							mov word [rsp + frame.wfx + 14], 32
																						.wop_wfx_common:
																							mov [rsp + frame.wfx + 2], r13w
																							mov eax, [r12 + AudioConfig.sample_rate]
																							mov [rsp + frame.wfx + 4], eax
																							imul eax, r14d
																							mov [rsp + frame.wfx + 8], eax
																							mov [rsp + frame.wfx + 12], r14w
																							mov word [rsp + frame.wfx + 16], 0

																							mov qword [rsp + frame.hwo], 0
																							lea rcx, [rsp + frame.hwo]
																							mov edx, _WAVE_MAPPER
																							lea r8, [rsp + frame.wfx]
																							xor r9d, r9d
																							mov qword [rsp + 32], 0
																							mov qword [rsp + 40], 0
																							call [iat_waveOutOpen] // advise:contract iat_waveOutOpen
																							test eax, eax
																							jnz .wop_open_err

																							mov rax, [rsp + frame.hwo]
																							mov [rbx + AudioStream.backend_handle], rax
																							mov dword [rbx + AudioStream.state], _STATE_OPEN
																							xor eax, eax
																							jmp .wop_done

																						.wop_ring_only:
																							mov dword [rbx + AudioStream.state], _STATE_OPEN | _STATE_RING_ONLY
																							xor eax, eax
																							jmp .wop_done
																						.wop_open_err:
																							mov dword [rbx + AudioStream.state], 0
																							mov rax, ERR_OPEN
																							jmp .wop_done
																						.wop_inv:
																							mov rax, ERR_INVALID
																						.wop_done:
																						end
																						ret

																						// read_frames(rcx=stream, rdx=dst_pcm, r8d=max_frames) -> rax=frames / negative err
																					read_frames:
																						frame save rbx, r12, r13, r14, align 16
																							mov rbx, rcx
																							mov r12, rdx
																							mov r13d, r8d
																							test rbx, rbx
																							jz .wrf_inv
																							mov eax, [rbx + AudioStream.state]
																							test eax, _STATE_OPEN
																							jz .wrf_inv
																							test r13d, r13d
																							jz .wrf_zero
																							test r12, r12
																							jz .wrf_inv

																							mov eax, [rbx + AudioStream.buffered_frames]
																							test eax, eax
																							jz .wrf_zero
																							cmp r13d, eax
																							jbe .wrf_copy
																							mov r13d, eax
																						.wrf_copy:
																							mov eax, [rbx + AudioStream.frame_bytes]
																							mov r14d, r13d
																							imul r14, rax

																							mov rcx, [rbx + AudioStream.ring_buf]
																							mov rdx, [rbx + AudioStream.ring_bytes]
																							mov r8, [rbx + AudioStream.read_pos]
																							mov r9, r12
																							mov r10, r14
																						.wrf_loop:
																							test r10, r10
																							jz .wrf_copied
																							mov al, [rcx + r8]
																							mov [r9], al
																							inc r9
																							inc r8
																							cmp r8, rdx
																							jb .wrf_nowrap
																							xor r8d, r8d
																						.wrf_nowrap:
																							dec r10
																							jmp .wrf_loop
																						.wrf_copied:
																							mov [rbx + AudioStream.read_pos], r8
																							mov eax, r13d
																							neg eax
																							lock xadd [rbx + AudioStream.buffered_frames], eax
																							mov eax, r13d
																							jmp .wrf_done
																						.wrf_zero:
																							xor eax, eax
																							jmp .wrf_done
																						.wrf_inv:
																							mov rax, ERR_INVALID
																						.wrf_done:
																						end
																						ret

																						// write_frames(rcx=stream, rdx=pcm_ptr, r8d=frame_count) -> rax=frames / negative err
																					write_frames:
																						frame save rbx, r12, r13, r14, outargs 32, locals(prev_wpos: u64, prev_inf: u64), align 16
																							mov rbx, rcx
																							mov r12, rdx
																							mov r13d, r8d
																							test rbx, rbx
																							jz .wwf_inv
																							mov eax, [rbx + AudioStream.state]
																							test eax, _STATE_OPEN
																							jz .wwf_inv
																							test eax, _STATE_RUBY_AUD1
																							jz .wwf_win
																							mov rcx, rbx
																							mov rdx, r12
																							mov r8d, r13d
																							call _ruby_write_frames
																							jmp .wwf_done
																						.wwf_win:
																							test r13d, r13d
																							jz .wwf_flush_only
																							test r12, r12
																							jz .wwf_inv
																							jmp .wwf_pre_reap

																						.wwf_flush_only:
																							test eax, _STATE_PAUSED | _STATE_RING_ONLY
																							jnz .wwf_zero
																							mov rcx, rbx
																							call _win_reap_headers
																							mov rcx, [rbx + AudioStream.backend_handle]
																							test rcx, rcx
																							jz .wwf_zero
																							mov rcx, rbx
																							call _win_submit_headers
																							test rax, rax
																							js .wwf_io_err
																							jmp .wwf_zero

																						.wwf_pre_reap:
																							test eax, _STATE_RING_ONLY
																							jnz .wwf_check_cap
																							mov rcx, rbx
																							call _win_reap_headers

																						.wwf_check_cap:
																							mov eax, [rbx + AudioStream.cap_frames]
																							mov ecx, [rbx + AudioStream.buffered_frames]
																							cmp ecx, eax
																							jae .wwf_zero
																							sub eax, ecx
																							cmp r13d, eax
																							jbe .wwf_copy
																							mov r13d, eax
																						.wwf_copy:
																							mov eax, [rbx + AudioStream.frame_bytes]
																							mov r14d, r13d
																							imul r14, rax

																							mov rcx, [rbx + AudioStream.ring_buf]
																							mov rdx, [rbx + AudioStream.ring_bytes]
																							mov r8, [rbx + AudioStream.write_pos]
																							mov [rsp + frame.prev_wpos], r8
																							mov eax, [rbx + AudioStream.win_inflight_frames]
																							mov [rsp + frame.prev_inf], rax
																							mov r9, r12
																							mov r10, r14
																						.wwf_loop:
																							test r10, r10
																							jz .wwf_copied
																							mov al, [r9]
																							mov [rcx + r8], al
																							inc r9
																							inc r8
																							cmp r8, rdx
																							jb .wwf_nowrap
																							xor r8d, r8d
																						.wwf_nowrap:
																							dec r10
																							jmp .wwf_loop
																						.wwf_copied:
																							mov [rbx + AudioStream.write_pos], r8
																							mov eax, r13d
																							lock xadd [rbx + AudioStream.buffered_frames], eax

																							mov eax, [rbx + AudioStream.state]
																							test eax, _STATE_PAUSED | _STATE_RING_ONLY
																							jnz .wwf_ret_frames

																							mov rcx, [rbx + AudioStream.backend_handle]
																							test rcx, rcx
																							jz .wwf_ret_frames

																							mov rcx, rbx
																							call _win_submit_headers
																							test rax, rax
																							jns .wwf_ret_frames

																							mov ecx, [rbx + AudioStream.win_inflight_frames]
																							cmp rcx, [rsp + frame.prev_inf]
																							jne .wwf_ret_frames
																							mov rdx, [rsp + frame.prev_wpos]
																							mov [rbx + AudioStream.write_pos], rdx
																							mov eax, r13d
																							neg eax
																							lock xadd [rbx + AudioStream.buffered_frames], eax
																							jmp .wwf_io_err

																						.wwf_ret_frames:
																							mov eax, r13d
																							jmp .wwf_done
																						.wwf_zero:
																							xor eax, eax
																							jmp .wwf_done
																						.wwf_io_err:
																							mov rax, ERR_IO
																							jmp .wwf_done
																						.wwf_inv:
																							mov rax, ERR_INVALID
																						.wwf_done:
																						end
																						ret

																						// pause(rcx=stream, edx=paused) -> rax=OK / negative err
																					pause:
																						frame save rbx, r12, outargs 32, align 16
																							mov rbx, rcx
																							movzx r12d, dl
																							test rbx, rbx
																							jz .wpa_inv
																							mov eax, [rbx + AudioStream.state]
																							test eax, _STATE_OPEN
																							jz .wpa_inv

																							test r12d, r12d
																							jz .wpa_resume
																							or eax, _STATE_PAUSED
																							mov [rbx + AudioStream.state], eax
																							test eax, _STATE_RUBY_AUD1
																							jnz .wpa_ruby
																							mov rcx, [rbx + AudioStream.backend_handle]
																							test rcx, rcx
																							jz .wpa_ok
																							call [iat_waveOutPause] // advise:contract iat_waveOutPause
																							jmp .wpa_ok
																						.wpa_resume:
																							and eax, ~_STATE_PAUSED
																							mov [rbx + AudioStream.state], eax
																							test eax, _STATE_RUBY_AUD1
																							jnz .wpa_ruby
																							mov rcx, [rbx + AudioStream.backend_handle]
																							test rcx, rcx
																							jz .wpa_ok
																							call [iat_waveOutRestart] // advise:contract iat_waveOutRestart
																							mov eax, [rbx + AudioStream.state]
																							test eax, _STATE_RING_ONLY
																							jnz .wpa_ok
																							mov rcx, rbx
																							call _win_reap_headers
																							mov eax, [rbx + AudioStream.buffered_frames]
																							test eax, eax
																							jz .wpa_ok
																							mov rcx, rbx
																							call _win_submit_headers
																							test rax, rax
																							js .wpa_done
																						.wpa_ok:
																							xor eax, eax
																							jmp .wpa_done
																						.wpa_ruby:
																							mov rcx, rbx
																							xor edx, edx
																							test r12d, r12d
																							setnz dl
																							call _ruby_pause
																							jmp .wpa_done
																						.wpa_inv:
																							mov rax, ERR_INVALID
																						.wpa_done:
																						end
																						ret

																						// close(rcx=stream) -> rax=OK (idempotent)
																					close:
																						frame save rbx, r12, r13, r14, outargs 32, align 16
																							mov rbx, rcx
																							test rbx, rbx
																							jz .wcl_ok
																							mov eax, [rbx + AudioStream.state]
																							test eax, _STATE_OPEN
																							jz .wcl_ok
																							test eax, _STATE_RUBY_AUD1
																							jz .wcl_win
																							mov rcx, rbx
																							call _ruby_close
																							jmp .wcl_clear
																						.wcl_win:
																							mov rcx, [rbx + AudioStream.backend_handle]
																							test rcx, rcx
																							jz .wcl_clear
																							call [iat_waveOutReset] // advise:contract iat_waveOutReset

																							xor r12d, r12d
																							mov r13d, 1
																							lea r14, [rbx + AudioStream.win_hdr_buf]
																						.wcl_unprep:
																							cmp r12d, _WIN_HDR_COUNT
																							jae .wcl_close_dev
																							test [rbx + AudioStream.win_hdr_mask], r13d
																							jz .wcl_next_hdr
																							mov rcx, [rbx + AudioStream.backend_handle]
																							mov rdx, r14
																							mov r8d, _WAVEHDR_SIZE
																							call [iat_waveOutUnprepareHeader] // advise:contract iat_waveOutUnprepareHeader
																						.wcl_next_hdr:
																							inc r12d
																							shl r13d, 1
																							add r14, _WAVEHDR_SIZE
																							jmp .wcl_unprep

																						.wcl_close_dev:
																							mov rcx, [rbx + AudioStream.backend_handle]
																							call [iat_waveOutClose] // advise:contract iat_waveOutClose
																						.wcl_clear:
																							mov dword [rbx + AudioStream.state], 0
																							mov dword [rbx + AudioStream.buffered_frames], 0
																							mov qword [rbx + AudioStream.read_pos], 0
																							mov qword [rbx + AudioStream.write_pos], 0
																							mov qword [rbx + AudioStream.backend_handle], 0
																							mov qword [rbx + AudioStream.procs], 0
																							mov dword [rbx + AudioStream.win_submit_frame], 0
																							mov dword [rbx + AudioStream.win_inflight_frames], 0
																							mov dword [rbx + AudioStream.win_hdr_mask], 0
																							mov dword [rbx + AudioStream.win_hdr_frames + 0], 0
																							mov dword [rbx + AudioStream.win_hdr_frames + 4], 0
																							mov dword [rbx + AudioStream.win_hdr_frames + 8], 0
																						.wcl_ok:
																							xor eax, eax
																						end
																						ret

																					elseif_arch aarch64
																						// available_frames(x0=stream) -> w0=u32
																					available_frames:
																						frame save x29, x30, x19, align 16
																							mov x19, x0
																							cbz x19, .af_a64_zero
																							ldr w1, [x19, AudioStream.state]
																							tst w1, _STATE_OPEN
																							b.eq .af_a64_zero
																							tst w1, _STATE_RUBY_AUD1
																							b.eq .af_a64_win
																							mov x0, x19
																							bl _ruby_delay_frames
																							b .af_a64_done
																						.af_a64_win:
																							tst w1, _STATE_RING_ONLY
																							b.ne .af_a64_read
																							mov x0, x19
																							bl _win_reap_headers
																						.af_a64_read:
																							add x1, x19, AudioStream.buffered_frames
																							ldar w0, [x1]
																							b .af_a64_done
																						.af_a64_zero:
																							mov w0, 0
																						.af_a64_done:
																						end
																						ret

																						// delay_frames(x0=stream) -> w0=u32
																					delay_frames:
																						frame save x29, x30, x19, align 16
																							mov x19, x0
																							cbz x19, .df_a64_zero
																							ldr w1, [x19, AudioStream.state]
																							tst w1, _STATE_OPEN
																							b.eq .df_a64_zero
																							tst w1, _STATE_RUBY_AUD1
																							b.eq .df_a64_win
																							mov x0, x19
																							bl _ruby_delay_frames
																							b .df_a64_done
																						.df_a64_win:
																							tst w1, _STATE_RING_ONLY
																							b.ne .df_a64_read
																							mov x0, x19
																							bl _win_reap_headers
																						.df_a64_read:
																							add x1, x19, AudioStream.buffered_frames
																							ldar w0, [x1]
																							b .df_a64_done
																						.df_a64_zero:
																							mov w0, 0
																						.df_a64_done:
																						end
																						ret

																						// sample_rate(x0=stream) -> w0=u32
																					sample_rate:
																						cbz x0, .sr_a64_zero
																						ldr w1, [x0, AudioStream.state]
																						tst w1, _STATE_OPEN
																						b.eq .sr_a64_zero
																						ldr w0, [x0, AudioStream.sample_rate]
																						ret
																					.sr_a64_zero:
																						mov w0, 0
																						ret

																						// channels(x0=stream) -> w0=u32
																					channels:
																						cbz x0, .ch_a64_zero
																						ldr w1, [x0, AudioStream.state]
																						tst w1, _STATE_OPEN
																						b.eq .ch_a64_zero
																						ldrh w0, [x0, AudioStream.channels]
																						ret
																					.ch_a64_zero:
																						mov w0, 0
																						ret

																						// writable_frames(x0=stream) -> w0=u32
																					writable_frames:
																						frame save x29, x30, x19, align 16
																							mov x19, x0
																							cbz x19, .wf_a64_zero
																							ldr w1, [x19, AudioStream.state]
																							tst w1, _STATE_OPEN
																							b.eq .wf_a64_zero
																							tst w1, _STATE_RUBY_AUD1
																							b.eq .wf_a64_win
																							mov x0, x19
																							bl _ruby_writable_frames
																							b .wf_a64_done
																						.wf_a64_win:
																							tst w1, _STATE_RING_ONLY
																							b.ne .wf_a64_read
																							mov x0, x19
																							bl _win_reap_headers
																						.wf_a64_read:
																							ldr w1, [x19, AudioStream.cap_frames]
																							add x2, x19, AudioStream.buffered_frames
																							ldar w2, [x2]
																							cmp w2, w1
																							b.hs .wf_a64_zero
																							sub w0, w1, w2
																							b .wf_a64_done
																						.wf_a64_zero:
																							mov w0, 0
																						.wf_a64_done:
																						end
																						ret

																						// _win_reap_headers(x0=stream)
																					_win_reap_headers:
																						frame save x29, x30, x19, x20, x21, x22, x23, align 16
																							mov x19, x0
																							ldr x23, [x19, AudioStream.backend_handle]
																							cbz x23, .wra_done
																							mov w20, 0
																							mov w21, 1
																							add x22, x19, AudioStream.win_hdr_buf
																						.wra_loop:
																							cmp w20, _WIN_HDR_COUNT
																							b.hs .wra_done
																							ldr w1, [x19, AudioStream.win_hdr_mask]
																							tst w1, w21
																							b.eq .wra_next
																							ldr w2, [x22, 24]
																							tst w2, _WHDR_DONE
																							b.eq .wra_next
																							mov x0, x23
																							mov x1, x22
																							mov w2, _WAVEHDR_SIZE
																							call [iat_waveOutUnprepareHeader] using x8 // advise:contract iat_waveOutUnprepareHeader
																							ldr w1, [x19, AudioStream.win_hdr_mask]
																							bic w1, w1, w21
																							str w1, [x19, AudioStream.win_hdr_mask]
																							add x3, x19, AudioStream.win_hdr_frames
																							ldr w4, [x3, x20, lsl 2]
																							str wzr, [x3, x20, lsl 2]
																							ldr w5, [x19, AudioStream.win_inflight_frames]
																							cmp w5, w4
																							b.lo .wra_zero_inf
																							sub w5, w5, w4
																							b .wra_set_inf
																						.wra_zero_inf:
																							mov w5, 0
																						.wra_set_inf:
																							str w5, [x19, AudioStream.win_inflight_frames]
																							ldr w6, [x19, AudioStream.frame_bytes]
																							umull x6, w4, w6
																							ldr x7, [x19, AudioStream.read_pos]
																							add x7, x7, x6
																							ldr x9, [x19, AudioStream.ring_bytes]
																						.wra_wrap:
																							cmp x7, x9
																							b.lo .wra_rpos_ok
																							sub x7, x7, x9
																							b .wra_wrap
																						.wra_rpos_ok:
																							str x7, [x19, AudioStream.read_pos]
																							add x10, x19, AudioStream.buffered_frames
																						.wra_sub_loop:
																							ldaxr w11, [x10]
																							sub w12, w11, w4
																							stlxr w13, w12, [x10]
																							cbnz w13, .wra_sub_loop
																						.wra_next:
																							add w20, w20, 1
																							lsl w21, w21, 1
																							add x22, x22, _WAVEHDR_SIZE
																							b .wra_loop
																						.wra_done:
																						end
																						ret

																						// _win_submit_headers(x0=stream) -> x0=OK or ERR_IO
																					_win_submit_headers:
																						frame save x29, x30, x19, x20, x21, x22, x23, align 16
																							mov x19, x0
																						.wsa_loop:
																							add x1, x19, AudioStream.buffered_frames
																							ldar w1, [x1]
																							ldr w2, [x19, AudioStream.win_inflight_frames]
																							cmp w1, w2
																							b.ls .wsa_ok
																							sub w23, w1, w2

																							mov w20, 0
																							mov w21, 1
																							add x22, x19, AudioStream.win_hdr_buf
																							ldr w3, [x19, AudioStream.win_hdr_mask]
																						.wsa_find:
																							cmp w20, _WIN_HDR_COUNT
																							b.hs .wsa_ok
																							tst w3, w21
																							b.eq .wsa_slot
																							add w20, w20, 1
																							lsl w21, w21, 1
																							add x22, x22, _WAVEHDR_SIZE
																							b .wsa_find

																						.wsa_slot:
																							ldr w4, [x19, AudioStream.cap_frames]
																							ldr w5, [x19, AudioStream.win_submit_frame]
																							sub w4, w4, w5
																							cmp w23, w4
																							b.ls .wsa_clamped
																							mov w23, w4
																						.wsa_clamped:
																							cbz w23, .wsa_ok

																							ldr w6, [x19, AudioStream.frame_bytes]
																							umull x7, w5, w6
																							ldr x9, [x19, AudioStream.ring_buf]
																							add x9, x9, x7
																							str x9, [x22, 0]
																							mul w7, w23, w6
																							str w7, [x22, 8]
																							str wzr, [x22, 12]
																							str xzr, [x22, 16]
																							str wzr, [x22, 24]
																							str wzr, [x22, 28]
																							str xzr, [x22, 32]
																							str xzr, [x22, 40]

																							ldr x0, [x19, AudioStream.backend_handle]
																							mov x1, x22
																							mov w2, _WAVEHDR_SIZE
																							call [iat_waveOutPrepareHeader] using x8 // advise:contract iat_waveOutPrepareHeader
																							cbnz w0, .wsa_err

																							ldr x0, [x19, AudioStream.backend_handle]
																							mov x1, x22
																							mov w2, _WAVEHDR_SIZE
																							call [iat_waveOutWrite] using x8 // advise:contract iat_waveOutWrite
																							cbz w0, .wsa_submitted

																							ldr x0, [x19, AudioStream.backend_handle]
																							mov x1, x22
																							mov w2, _WAVEHDR_SIZE
																							call [iat_waveOutUnprepareHeader] using x8 // advise:contract iat_waveOutUnprepareHeader
																							b .wsa_err

																						.wsa_submitted:
																							ldr w1, [x19, AudioStream.win_hdr_mask]
																							orr w1, w1, w21
																							str w1, [x19, AudioStream.win_hdr_mask]
																							add x2, x19, AudioStream.win_hdr_frames
																							str w23, [x2, x20, lsl 2]
																							ldr w3, [x19, AudioStream.win_inflight_frames]
																							add w3, w3, w23
																							str w3, [x19, AudioStream.win_inflight_frames]
																							ldr w4, [x19, AudioStream.win_submit_frame]
																							add w4, w4, w23
																							ldr w5, [x19, AudioStream.cap_frames]
																							cmp w4, w5
																							b.lo .wsa_set_sf
																							mov w4, 0
																						.wsa_set_sf:
																							str w4, [x19, AudioStream.win_submit_frame]
																							b .wsa_loop

																						.wsa_ok:
																							mov x0, OK
																							b .wsa_done
																						.wsa_err:
																							mov x0, ERR_IO
																						.wsa_done:
																						end
																						ret

																						// open(x0=stream, x1=cfg) -> x0=OK / negative err
																					open:
																						frame save x29, x30, x19, x20, x21, x22, locals(wfx: u8[24], hwo: u64), align 16
																							mov x19, x0
																							mov x20, x1
																							cbz x19, .aop_inv
																							cbz x20, .aop_inv

																							ldr x6, [x20, AudioConfig.platform_ctx]
																							cmp x6, CTX_RING_ONLY
																							b.ls .aop_std
																							ldr x7, [x6, RubyAudioCtx.magic]
																							movi x8, RUBY_AUDIO_CTX_MAGIC
																							cmp x7, x8
																							b.ne .aop_std
																							mov x0, x19
																							mov x1, x20
																							mov x2, x6
																							bl _ruby_open
																							b .aop_done
																						.aop_std:
																							ldr w2, [x20, AudioConfig.sample_rate]
																							mov w3, 8000
																							cmp w2, w3
																							b.lo .aop_inv
																							movz w3, 0xEE00
																							movk w3, 2, lsl 16
																							cmp w2, w3
																							b.hi .aop_inv

																							ldrh w21, [x20, AudioConfig.channels]
																							cbz w21, .aop_inv
																							cmp w21, 8
																							b.hi .aop_inv

																							ldrh w2, [x20, AudioConfig.format]
																							cmp w2, FMT_PCM_I16
																							b.eq .aop_i16
																							cmp w2, FMT_PCM_F32
																							b.eq .aop_f32
																							b .aop_inv
																						.aop_i16:
																							lsl w22, w21, 1
																							b .aop_chkbuf
																						.aop_f32:
																							lsl w22, w21, 2
																						.aop_chkbuf:
																							ldr w3, [x20, AudioConfig.buffer_frames]
																							cbz w3, .aop_inv
																							ldr x4, [x20, AudioConfig.ring_buf]
																							cbz x4, .aop_inv
																							umull x5, w3, w22
																							ldr x6, [x20, AudioConfig.ring_bytes]
																							cmp x6, x5
																							b.lo .aop_inv

																							str x4, [x19, AudioStream.ring_buf]
																							str x5, [x19, AudioStream.ring_bytes]
																							str xzr, [x19, AudioStream.read_pos]
																							str xzr, [x19, AudioStream.write_pos]
																							str wzr, [x19, AudioStream.buffered_frames]
																							str w3, [x19, AudioStream.cap_frames]
																							ldr w2, [x20, AudioConfig.sample_rate]
																							str w2, [x19, AudioStream.sample_rate]
																							str w22, [x19, AudioStream.frame_bytes]
																							strh w21, [x19, AudioStream.channels]
																							ldrh w2, [x20, AudioConfig.format]
																							strh w2, [x19, AudioStream.format]
																							str xzr, [x19, AudioStream.backend_handle]
																							str xzr, [x19, AudioStream.procs]
																							str wzr, [x19, AudioStream.win_submit_frame]
																							str wzr, [x19, AudioStream.win_inflight_frames]
																							str wzr, [x19, AudioStream.win_hdr_mask]
																							str wzr, [x19, AudioStream.win_hdr_frames + 0]
																							str wzr, [x19, AudioStream.win_hdr_frames + 4]
																							str wzr, [x19, AudioStream.win_hdr_frames + 8]

																							ldr x6, [x20, AudioConfig.platform_ctx]
																							cmp x6, CTX_RING_ONLY
																							b.eq .aop_ring_only

																							add x7, sp, frame.wfx
																							cmp w2, FMT_PCM_F32
																							b.eq .aop_wfx_flt
																							mov w3, _WAVE_FORMAT_PCM
																							mov w4, 16
																							b .aop_wfx_common
																						.aop_wfx_flt:
																							mov w3, _WAVE_FORMAT_FLT
																							mov w4, 32
																						.aop_wfx_common:
																							strh w3, [x7, 0]
																							strh w21, [x7, 2]
																							ldr w5, [x20, AudioConfig.sample_rate]
																							str w5, [x7, 4]
																							mul w6, w5, w22
																							str w6, [x7, 8]
																							strh w22, [x7, 12]
																							strh w4, [x7, 14]
																							strh wzr, [x7, 16]

																							add x0, sp, frame.hwo
																							str xzr, [x0]
																							mov w1, _WAVE_MAPPER
																							mov x2, x7
																							mov x3, 0
																							mov x4, 0
																							mov x5, 0
																							call [iat_waveOutOpen] using x8 // advise:contract iat_waveOutOpen
																							cbnz w0, .aop_open_err

																							ldr x0, [sp, frame.hwo]
																							str x0, [x19, AudioStream.backend_handle]
																							mov w0, _STATE_OPEN
																							str w0, [x19, AudioStream.state]
																							mov x0, OK
																							b .aop_done

																						.aop_ring_only:
																							mov w0, _STATE_OPEN | _STATE_RING_ONLY
																							str w0, [x19, AudioStream.state]
																							mov x0, OK
																							b .aop_done
																						.aop_open_err:
																							str wzr, [x19, AudioStream.state]
																							mov x0, ERR_OPEN
																							b .aop_done
																						.aop_inv:
																							mov x0, ERR_INVALID
																						.aop_done:
																						end
																						ret

																						// read_frames(x0=stream, x1=dst_pcm, w2=max_frames) -> x0=frames / negative err
																					read_frames:
																						frame save x29, x30, x19, x20, x21, x22, align 16
																							mov x19, x0
																							mov x20, x1
																							mov w21, w2
																							cbz x19, .arf_inv
																							ldr w3, [x19, AudioStream.state]
																							tst w3, _STATE_OPEN
																							b.eq .arf_inv
																							cbz w21, .arf_zero
																							cbz x20, .arf_inv

																							add x3, x19, AudioStream.buffered_frames
																							ldar w4, [x3]
																							cbz w4, .arf_zero
																							cmp w21, w4
																							b.ls .arf_copy
																							mov w21, w4
																						.arf_copy:
																							ldr w3, [x19, AudioStream.frame_bytes]
																							umull x22, w21, w3

																							ldr x3, [x19, AudioStream.ring_buf]
																							ldr x4, [x19, AudioStream.ring_bytes]
																							ldr x5, [x19, AudioStream.read_pos]
																							mov x6, x20
																							mov x7, x22
																						.arf_loop:
																							cbz x7, .arf_copied
																							ldrb w9, [x3, x5]
																							strb w9, [x6]
																							add x6, x6, 1
																							add x5, x5, 1
																							cmp x5, x4
																							b.lo .arf_nowrap
																							mov x5, 0
																						.arf_nowrap:
																							sub x7, x7, 1
																							b .arf_loop
																						.arf_copied:
																							str x5, [x19, AudioStream.read_pos]
																							add x10, x19, AudioStream.buffered_frames
																						.arf_sub_loop:
																							ldaxr w11, [x10]
																							sub w12, w11, w21
																							stlxr w13, w12, [x10]
																							cbnz w13, .arf_sub_loop
																							mov w0, w21
																							b .arf_done
																						.arf_zero:
																							mov x0, 0
																							b .arf_done
																						.arf_inv:
																							mov x0, ERR_INVALID
																						.arf_done:
																						end
																						ret

																						// write_frames(x0=stream, x1=pcm_ptr, w2=frame_count) -> x0=frames / negative err
																					write_frames:
																						frame save x29, x30, x19, x20, x21, x22, locals(prev_wpos: u64, prev_inf: u64), align 16
																							mov x19, x0
																							mov x20, x1
																							mov w21, w2
																							cbz x19, .awf_inv
																							ldr w3, [x19, AudioStream.state]
																							tst w3, _STATE_OPEN
																							b.eq .awf_inv
																							tst w3, _STATE_RUBY_AUD1
																							b.eq .awf_win
																							mov x0, x19
																							mov x1, x20
																							mov w2, w21
																							bl _ruby_write_frames
																							b .awf_done
																						.awf_win:
																							cbz w21, .awf_flush_only
																							cbz x20, .awf_inv
																							b .awf_pre_reap

																						.awf_flush_only:
																							tst w3, _STATE_PAUSED | _STATE_RING_ONLY
																							b.ne .awf_zero
																							mov x0, x19
																							bl _win_reap_headers
																							ldr x0, [x19, AudioStream.backend_handle]
																							cbz x0, .awf_zero
																							mov x0, x19
																							bl _win_submit_headers
																							cmp x0, 0
																							b.lt .awf_io_err
																							b .awf_zero

																						.awf_pre_reap:
																							tst w3, _STATE_RING_ONLY
																							b.ne .awf_check_cap
																							mov x0, x19
																							bl _win_reap_headers

																						.awf_check_cap:
																							ldr w3, [x19, AudioStream.cap_frames]
																							add x4, x19, AudioStream.buffered_frames
																							ldar w4, [x4]
																							cmp w4, w3
																							b.hs .awf_zero
																							sub w3, w3, w4
																							cmp w21, w3
																							b.ls .awf_copy
																							mov w21, w3
																						.awf_copy:
																							ldr w3, [x19, AudioStream.frame_bytes]
																							umull x22, w21, w3

																							ldr x3, [x19, AudioStream.ring_buf]
																							ldr x4, [x19, AudioStream.ring_bytes]
																							ldr x5, [x19, AudioStream.write_pos]
																							str x5, [sp, frame.prev_wpos]
																							ldr w9, [x19, AudioStream.win_inflight_frames]
																							str x9, [sp, frame.prev_inf]
																							mov x6, x20
																							mov x7, x22
																						.awf_loop:
																							cbz x7, .awf_copied
																							ldrb w9, [x6]
																							strb w9, [x3, x5]
																							add x6, x6, 1
																							add x5, x5, 1
																							cmp x5, x4
																							b.lo .awf_nowrap
																							mov x5, 0
																						.awf_nowrap:
																							sub x7, x7, 1
																							b .awf_loop
																						.awf_copied:
																							str x5, [x19, AudioStream.write_pos]
																							add x10, x19, AudioStream.buffered_frames
																						.awf_add_loop:
																							ldaxr w11, [x10]
																							add w12, w11, w21
																							stlxr w13, w12, [x10]
																							cbnz w13, .awf_add_loop

																							ldr w3, [x19, AudioStream.state]
																							tst w3, _STATE_PAUSED | _STATE_RING_ONLY
																							b.ne .awf_ret_frames

																							ldr x0, [x19, AudioStream.backend_handle]
																							cbz x0, .awf_ret_frames

																							mov x0, x19
																							bl _win_submit_headers
																							cmp x0, 0
																							b.ge .awf_ret_frames

																							ldr w1, [x19, AudioStream.win_inflight_frames]
																							ldr x2, [sp, frame.prev_inf]
																							cmp x1, x2
																							b.ne .awf_ret_frames
																							ldr x3, [sp, frame.prev_wpos]
																							str x3, [x19, AudioStream.write_pos]
																							add x10, x19, AudioStream.buffered_frames
																						.awf_rb_loop:
																							ldaxr w11, [x10]
																							sub w12, w11, w21
																							stlxr w13, w12, [x10]
																							cbnz w13, .awf_rb_loop
																							b .awf_io_err

																						.awf_ret_frames:
																							mov w0, w21
																							b .awf_done
																						.awf_zero:
																							mov x0, 0
																							b .awf_done
																						.awf_io_err:
																							mov x0, ERR_IO
																							b .awf_done
																						.awf_inv:
																							mov x0, ERR_INVALID
																						.awf_done:
																						end
																						ret

																						// pause(x0=stream, w1=paused) -> x0=OK / negative err
																					pause:
																						frame save x29, x30, x19, x20, align 16
																							mov x19, x0
																							and w20, w1, 0xFF
																							cbz x19, .apa_inv
																							ldr w2, [x19, AudioStream.state]
																							tst w2, _STATE_OPEN
																							b.eq .apa_inv

																							cbz w20, .apa_resume
																							orr w2, w2, _STATE_PAUSED
																							str w2, [x19, AudioStream.state]
																							tst w2, _STATE_RUBY_AUD1
																							b.ne .apa_ruby
																							ldr x0, [x19, AudioStream.backend_handle]
																							cbz x0, .apa_ok
																							call [iat_waveOutPause] using x8 // advise:contract iat_waveOutPause
																							b .apa_ok
																						.apa_resume:
																							bic w2, w2, _STATE_PAUSED
																							str w2, [x19, AudioStream.state]
																							tst w2, _STATE_RUBY_AUD1
																							b.ne .apa_ruby
																							ldr x0, [x19, AudioStream.backend_handle]
																							cbz x0, .apa_ok
																							call [iat_waveOutRestart] using x8 // advise:contract iat_waveOutRestart
																							ldr w2, [x19, AudioStream.state]
																							tst w2, _STATE_RING_ONLY
																							b.ne .apa_ok
																							mov x0, x19
																							bl _win_reap_headers
																							add x1, x19, AudioStream.buffered_frames
																							ldar w1, [x1]
																							cbz w1, .apa_ok
																							mov x0, x19
																							bl _win_submit_headers
																							cmp x0, 0
																							b.lt .apa_done
																						.apa_ok:
																							mov x0, OK
																							b .apa_done
																						.apa_ruby:
																							mov x0, x19
																							cmp w20, 0
																							cset w1, ne
																							bl _ruby_pause
																							b .apa_done
																						.apa_inv:
																							mov x0, ERR_INVALID
																						.apa_done:
																						end
																						ret

																						// close(x0=stream) -> x0=OK (idempotent)
																					close:
																						frame save x29, x30, x19, x20, x21, x22, align 16
																							mov x19, x0
																							cbz x19, .acl_ok
																							ldr w2, [x19, AudioStream.state]
																							tst w2, _STATE_OPEN
																							b.eq .acl_ok
																							tst w2, _STATE_RUBY_AUD1
																							b.eq .acl_win
																							mov x0, x19
																							bl _ruby_close
																							b .acl_clear
																						.acl_win:
																							ldr x0, [x19, AudioStream.backend_handle]
																							cbz x0, .acl_clear
																							call [iat_waveOutReset] using x8 // advise:contract iat_waveOutReset

																							mov w20, 0
																							mov w21, 1
																							add x22, x19, AudioStream.win_hdr_buf
																						.acl_unprep:
																							cmp w20, _WIN_HDR_COUNT
																							b.hs .acl_close_dev
																							ldr w1, [x19, AudioStream.win_hdr_mask]
																							tst w1, w21
																							b.eq .acl_next_hdr
																							ldr x0, [x19, AudioStream.backend_handle]
																							mov x1, x22
																							mov w2, _WAVEHDR_SIZE
																							call [iat_waveOutUnprepareHeader] using x8 // advise:contract iat_waveOutUnprepareHeader
																						.acl_next_hdr:
																							add w20, w20, 1
																							lsl w21, w21, 1
																							add x22, x22, _WAVEHDR_SIZE
																							b .acl_unprep

																						.acl_close_dev:
																							ldr x0, [x19, AudioStream.backend_handle]
																							call [iat_waveOutClose] using x8 // advise:contract iat_waveOutClose
																						.acl_clear:
																							str wzr, [x19, AudioStream.state]
																							str wzr, [x19, AudioStream.buffered_frames]
																							str xzr, [x19, AudioStream.read_pos]
																							str xzr, [x19, AudioStream.write_pos]
																							str xzr, [x19, AudioStream.backend_handle]
																							str xzr, [x19, AudioStream.procs]
																							str wzr, [x19, AudioStream.win_submit_frame]
																							str wzr, [x19, AudioStream.win_inflight_frames]
																							str wzr, [x19, AudioStream.win_hdr_mask]
																							str wzr, [x19, AudioStream.win_hdr_frames + 0]
																							str wzr, [x19, AudioStream.win_hdr_frames + 4]
																							str wzr, [x19, AudioStream.win_hdr_frames + 8]
																						.acl_ok:
																							mov x0, OK
																						end
																						ret
																				end

																				end

																				dll_import winmm, "winmm.dll"
																					waveOutOpen
																					waveOutPrepareHeader
																					waveOutUnprepareHeader
																					waveOutWrite
																					waveOutPause
																					waveOutRestart
																					waveOutReset
																					waveOutClose
																				end

																				region iat, align=8
																					emit winmm_iat
																				end

																				region idt, align=4
																					emit winmm_idt
																				end

																				region rdata, align=8
																					emit winmm_rdata
																				end
																			end
