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
PA_CHANNELS_MAX = 32

DARWIN_AUDIO_PROCS_MAGIC    = 0x4151554555453031
DARWIN_AUDIO_PROCS_V2_MAGIC = 0x4151554555453032
RUBY_AUDIO_CTX_MAGIC        = 0x4155443152425931

_STATE_OPEN      = 1
_STATE_PAUSED    = 2
_STATE_RING_ONLY = 4
_STATE_DARWIN_AQ = 8
_STATE_RUBY_AUD1 = 16
_STATE_PULSE     = 32

// Linux PulseAudio Native Protocol v16 constants
_PA_PROTO_VER        = 16
_PA_CHANNEL_CMD      = 0xFFFFFFFF
_PA_INVALID_INDEX    = 0xFFFFFFFF
_PA_CMD_ERROR        = 0
_PA_CMD_REPLY        = 2
_PA_CMD_CREATE_PLAY  = 3
_PA_CMD_DELETE_PLAY  = 4
_PA_CMD_AUTH         = 8
_PA_CMD_SET_CLIENT   = 9
_PA_CMD_CORK_PLAY    = 41
_PA_CMD_REQUEST      = 61
_PA_SAMPLE_S16LE     = 3
_PA_SAMPLE_FLOAT32LE = 5
_PA_VOLUME_NORM      = 0x10000
_PA_MAX_PKT_FRAMES   = 1024

// PulseAudio per-stream state offsets within AudioStream.win_hdr_buf (144B, unused on Linux)
_PA_OFF_CHANNEL      = 0   // u32: playback channel id
_PA_OFF_STREAM_IDX   = 4   // u32: playback stream index
_PA_OFF_CREDIT_BYTES = 8   // u32: server write credit in bytes
_PA_OFF_TLENGTH      = 12  // u32: server target buffer length in bytes
_PA_OFF_NEXT_TAG     = 16  // u32: monotonic command sequence tag
_PA_OFF_RX_STATE     = 20  // u32: 0=header, 1=payload
_PA_OFF_RX_POS       = 24  // u32: bytes read into current rx header/payload
_PA_OFF_RX_NEED      = 28  // u32: total payload bytes expected
_PA_OFF_RX_HDR       = 32  // u8[20]: partial pstream header
_PA_OFF_RX_PAY       = 52  // u8[64]: command payload capture (total 116 <= 144)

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
_K_AQ_PROP_CHANNEL_LAYOUT  = 0x6171636C
_DARWIN_AQ_BUF_COUNT       = 3

// Win32 winmm constants
_WAVE_MAPPER            = 0xFFFFFFFF
_WAVE_FORMAT_PCM        = 1
_WAVE_FORMAT_FLT        = 3
_WAVE_FORMAT_EXTENSIBLE = 0xFFFE
_KSDATA_SUBFMT_HI       = 0x719B3800AA000080 // {..-0010-8000-00AA00389B71} last 8 bytes LE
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
	delay:    ptr
end

assert AudioProcs.SIZE == 48
assert AudioProcs.ALIGN == 8
assert AudioProcs.open == 0
assert AudioProcs.write == 8
assert AudioProcs.pause == 16
assert AudioProcs.close == 24
assert AudioProcs.user_ctx == 32
assert AudioProcs.delay == 40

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

struct DarwinAudioProcsV2, layout=c
	magic:           u64
	new_output:      ptr
	allocate_buffer: ptr
	enqueue_buffer:  ptr
	start:           ptr
	pause:           ptr
	stop:            ptr
	dispose:         ptr
	set_property:    ptr
end

assert DarwinAudioProcsV2.SIZE == 72
assert DarwinAudioProcsV2.ALIGN == 8
assert DarwinAudioProcsV2.set_property == 64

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
		stack_max 2560
		stack_net 0
	end

	// hydro: function write_frames(stream: *AudioStream, pcm_ptr: *const u8, frame_count: u32): i64
	contract write_frames
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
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
		stack_max 384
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
		stack_max 512
		stack_net 0
	end

	// hydro: function close(stream: *AudioStream): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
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

		region _ruby_text, exec, align=16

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
		_proc_environ_path:
			cstr "/proc/self/environ"
		_env_pulse_server:
			byte "PULSE_SERVER="
		_env_pulse_cookie:
			byte "PULSE_COOKIE="
		_env_xdg_runtime:
			byte "XDG_RUNTIME_DIR="
		_env_home:
			byte "HOME="
		_pa_unix_prefix:
			byte "unix:"
		_pa_wslg_path:
			cstr "/mnt/wslg/PulseServer"
		_pa_suffix_native:
			cstr "/pulse/native"
		_pa_run_user_prefix:
			byte "/run/user/"
		_pa_run_user_1000:
			cstr "/run/user/1000/pulse/native"
		_pa_cookie_sub1:
			cstr "/.config/pulse/cookie"
		_pa_cookie_sub2:
			cstr "/.pulse-cookie"
		_pa_app_key:
			cstr "application.name"
		_pa_app_val:
			cstr "sapphire"
		_pa_media_key:
			cstr "media.name"
		_pa_media_val:
			cstr "playback"
			// Verified <pulse/channelmap.h> positions for standard multichannel layouts
		_pa_chmap_4:
			byte 1, 2, 5, 6
		_pa_chmap_6:
			byte 1, 2, 3, 7, 5, 6
		_pa_chmap_8:
			byte 1, 2, 3, 7, 5, 6, 10, 11
		_pa_chmap_10:
			byte 1, 2, 3, 7, 5, 6, 45, 46, 48, 49
		_pa_chmap_12:
			byte 1, 2, 3, 7, 5, 6, 10, 11, 45, 46, 48, 49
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

		contract _copy_bytes
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile, flags
			stack_max 0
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

						contract _cb_delay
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
								stack_max 2432
								stack_net 0
							end

							contract _backend_write
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 384
								stack_net 0
							end

							contract _backend_pause
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 320
								stack_net 0
							end

							contract _backend_close
								inputs    abi.arg0
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 320
								stack_net 0
							end

							contract _backend_delay
								inputs    abi.arg0
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 288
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

								contract _pa_put_be32
									inputs    abi.arg0, abi.arg1
									outputs   none
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end

								contract _pa_get_be32
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end

								contract _pa_send_all
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 128
									stack_net 0
								end

								contract _pa_recv_exact
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 224
									stack_net 0
								end

								contract _pa_recv_reply
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 352
									stack_net 0
								end

								contract _pa_drain_rx
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 192
									stack_net 0
								end

								contract _linux_env_get
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 640
									stack_net 0
								end

								contract _pa_load_cookie
									inputs    abi.arg0
									outputs   none
									clobbers  abi.volatile, abi.lr, flags
									stack_max 1024
									stack_net 0
								end

								contract _pa_try_connect
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 2048
									stack_net 0
								end

								contract _pa_try_env_server
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 2304
									stack_net 0
								end

								contract _pa_try_fallback_sockets
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 2304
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

													// _copy_bytes(dst: *u8, src: *const u8, nbytes: usize)
													_copy_bytes:
														do
															let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
															let t0 @ abi.t0
															while n >=u 8 do
																t0 = mem64[src]
																mem64[dst] = t0
																src += 8
																dst += 8
																n -= 8
															end
															while n ~= 0 do
																t0 = mem8[src]
																mem8[dst] = t0:32
																src += 1
																dst += 1
																n -= 1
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

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(asbd: u8[40], aq_ref: u64, aq_buf: u64, idx: u64, layout: u8[12]), align 16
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
																	movi @t1, DARWIN_AUDIO_PROCS_V2_MAGIC
																	if t0 == t1 then
																		movi @t0, DARWIN_AUDIO_PROCS_MAGIC
																	end
																	movi @t1, DARWIN_AUDIO_PROCS_MAGIC
																	if t0 == t1 then
																		// AudioToolbox AudioQueue native callback-driven output
																		a0 = mem32[s_st + AudioStream.sample_rate]
																		if_arch aarch64
																			ucvtf d0, @a0:32
																			fmov @a0, d0
																		elseif_arch x86
																			cvtsi2sd xmm0, @a0
																			movq @a0, xmm0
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

																		// AudioQueueSetProperty(kAudioQueueProperty_ChannelLayout) for V2 procs (best effort)
																		t0 = mem64[s_ctx + DarwinAudioProcs.magic]
																		movi @t1, DARWIN_AUDIO_PROCS_V2_MAGIC
																		if t0 == t1 then
																			t1 = mem64[s_ctx + DarwinAudioProcsV2.set_property]
																			if t1 ~= 0 then
																				t0 = mem16[s_st + AudioStream.channels]
																				t1 = 0 // mChannelBitmap (non-zero when using UseChannelBitmap)
																				match t0
																					when 1 then
																						movi @t0, 0x00640001 // Mono
																					when 2 then
																						movi @t0, 0x00650002 // Stereo
																					when 4 then
																						movi @t0, 0x006C0004 // Quadraphonic
																					when 6 then
																						movi @t0, 0x00790006 // MPEG_5_1_A
																					when 8 then
																						movi @t0, 0x00BD0008 // WAVE_7_1 (FL,FR,FC,LFE,BL,BR,SL,SR)
																					when 10 then
																						movi @t0, 0x00010000 // UseChannelBitmap (WAVE 5.1.4 order)
																						movi @t1, 0x0002D03F // ChannelMask.ATMOS_5_1_4
																					when 12 then
																						movi @t0, 0x00010000 // UseChannelBitmap (WAVE 7.1.4 order: BL,BR before SL,SR)
																						movi @t1, 0x0002D63F // ChannelMask.ATMOS_7_1_4
																					when 16 then
																						movi @t0, 0x00C10010 // Atmos_9_1_6
																					else
																						movi @t1, 0x00930000 // DiscreteInOrder | channels
																						t0 |= t1
																						t1 = 0
																				end
																				mem32[stack + frame.layout + 0] = t0:32
																				mem32[stack + frame.layout + 4] = t1:32
																				t0 = 0
																				mem32[stack + frame.layout + 8] = t0:32
																				t1 = mem64[s_ctx + DarwinAudioProcsV2.set_property]
																				a0 = s_aq
																				movi @a1, _K_AQ_PROP_CHANNEL_LAYOUT
																				addr_stack @a2, frame.layout
																				a3 = 12
																				invoke_ind @t1 // advise:contract _cb_aq_set_prop
																			end
																		end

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

																	a0 = s_st
																	a0 += AudioStream.buffered_frames
																	invoke _atomic_load_u32
																	if r0 == 0 then
																		if s_wframes == 0 then
																			t0 = mem64[s_st + AudioStream.procs]
																			if t0 ~= 0 then
																				t1 = mem64[t0 + AudioProcs.write]
																				if t1 ~= 0 then
																					a0 = mem64[t0 + AudioProcs.user_ctx]
																					a1 = 0
																					a2 = 0
																					invoke_ind @t1 // advise:contract _cb_write
																					if r0 <s 0 then
																						goto .dbw_done
																					end
																				end
																			end
																		end
																		goto .dbw_ret_ok
																	end
																	goto .dbw_have_frames

																	.dbw_loop:
																	a0 = s_st
																	a0 += AudioStream.buffered_frames
																	invoke _atomic_load_u32
																	if r0 == 0 then
																		goto .dbw_ret_ok
																	end
																	.dbw_have_frames:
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
																let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																frame save abi.lr, align 16
																	t0 = mem32[a0 + AudioStream.state]
																	t0 &= _STATE_DARWIN_AQ
																	if t0 ~= 0 then
																		t0 = mem64[a0 + AudioStream.backend_handle]
																		if t0 <=s 0 then
																			r0 = 0
																		else
																			r0 = mem32[a0 + AudioStream.aq_primed_frames]
																		end
																		goto .dbd_done
																	end
																	t0 = mem64[a0 + AudioStream.procs]
																	if t0 ~= 0 then
																		t1 = mem64[t0 + AudioProcs.delay]
																		if t1 ~= 0 then
																			a0 = mem64[t0 + AudioProcs.user_ctx]
																			invoke_ind @t1 // advise:contract _cb_delay
																			if r0 <s 0 then
																				r0 = 0
																			else
																				r0:32 := r0:32
																			end
																			goto .dbd_done
																		end
																	end
																	r0 = 0
																	.dbd_done:
																end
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

														// ---- Linux PulseAudio Native Protocol v16 (Zero-Libc AF_UNIX Backend) ----

														_pa_put_be32:
															do
																let dst @ abi.arg0, val @ abi.arg1, t0 @ abi.t0
																t0:32 = val:32
																t0:32 >>= 24
																mem8[dst + 0] = t0:32
																t0:32 = val:32
																t0:32 >>= 16
																mem8[dst + 1] = t0:32
																t0:32 = val:32
																t0:32 >>= 8
																mem8[dst + 2] = t0:32
																mem8[dst + 3] = val:32
																ret
															end

														_pa_get_be32:
															do
																let src @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																t0 = mem8[src + 0]
																t0 <<= 24
																t1 = mem8[src + 1]
																t1 <<= 16
																t0 |= t1
																t1 = mem8[src + 2]
																t1 <<= 8
																t0 |= t1
																t1 = mem8[src + 3]
																t0 |= t1
																r0 := t0
																ret
															end

														// _pa_send_all(fd: i64, buf: *const u8, nbytes: usize) -> i64
														_pa_send_all:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
																let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_fd @ abi.s0, s_buf @ abi.s1, s_rem @ abi.s2, s_ret @ abi.s3

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pfd: sys.PollFd, ts: sys.Timespec), align 16
																	s_fd = a0
																	s_buf = a1
																	s_rem = a2
																	s_ret = 0

																	while s_rem ~= 0 do
																		a0 = s_fd
																		a1 = s_buf
																		a2 = s_rem
																		movi @a3, sys.MSG_NOSIGNAL
																		a4 = 0
																		a5 = 0
																		if_arch x86
																			mov r10, @a3
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_SENDTO
																		if r0 >s 0 then
																			s_buf += r0
																			s_rem -= r0
																			s_ret = 0
																			continue
																		end
																		t0 = -sys.EINTR
																		if r0 == t0 then
																			continue
																		end
																		t0 = -sys.EAGAIN
																		if r0 == t0 then
																			if s_ret >=u 10 then
																				r0 = ERR_IO
																				goto .psa_done
																			end
																			s_ret += 1
																			addr_stack @t0, frame.pfd
																			mem32[t0 + sys.PollFd.fd] = s_fd:32
																			t1 = sys.POLLOUT
																			mem16[t0 + sys.PollFd.events] = t1:32
																			t1 = 0
																			mem16[t0 + sys.PollFd.revents] = t1:32
																			mem64[stack + frame.ts + sys.Timespec.tv_sec] = t1
																			movi @t1, 50000000
																			mem64[stack + frame.ts + sys.Timespec.tv_nsec] = t1
																			a0 = t0
																			a1 = 1
																			addr_stack @a2, frame.ts
																			a3 = 0
																			a4 = sys.SIGSET_SIZE
																			if_arch x86
																				xor r10d, r10d
																			elseif_arch aarch64
																			end
																			sys_trap sys.SYS_PPOLL
																			t0 = -sys.EINTR
																			if r0 == t0 then
																				continue
																			end
																			if r0 >s 0 then
																				continue
																			end
																		end
																		r0 = ERR_IO
																		goto .psa_done
																	end
																	r0 = OK
																	.psa_done:
																end
																ret
															end

														// _pa_recv_exact(fd: i64, buf: *u8 | 0, nbytes: usize, timeout_ms: u64) -> i64
														_pa_recv_exact:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
																let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_fd @ abi.s0, s_buf @ abi.s1, s_rem @ abi.s2, s_to @ abi.s3

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pfd: sys.PollFd, ts: sys.Timespec, disc: u8[64]), align 16
																	s_fd = a0
																	s_buf = a1
																	s_rem = a2
																	s_to = a3

																	while s_rem ~= 0 do
																		addr_stack @t0, frame.pfd
																		mem32[t0 + sys.PollFd.fd] = s_fd:32
																		t1 = sys.POLLIN
																		mem16[t0 + sys.PollFd.events] = t1:32
																		t1 = 0
																		mem16[t0 + sys.PollFd.revents] = t1:32
																		a0 = s_to
																		a1 = 0
																		while a0 >=u 1000 do
																			a0 -= 1000
																			a1 += 1
																		end
																		mem64[stack + frame.ts + sys.Timespec.tv_sec] = a1
																		movi @t1, 1000000
																		a0 *= t1
																		mem64[stack + frame.ts + sys.Timespec.tv_nsec] = a0

																		a0 = t0
																		a1 = 1
																		addr_stack @a2, frame.ts
																		a3 = 0
																		a4 = sys.SIGSET_SIZE
																		if_arch x86
																			xor r10d, r10d
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_PPOLL
																		t0 = -sys.EINTR
																		if r0 == t0 then
																			continue
																		end
																		if r0 <=s 0 then
																			r0 = ERR_IO
																			goto .pre_done
																		end

																		a0 = s_fd
																		if s_buf ~= 0 then
																			a1 = s_buf
																			a2 = s_rem
																		else
																			addr_stack @a1, frame.disc
																			a2 = s_rem
																			if a2 >u 64 then
																				a2 = 64
																			end
																		end
																		a3 = 0
																		a4 = 0
																		a5 = 0
																		if_arch x86
																			xor r10d, r10d
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_RECVFROM
																		if r0 >s 0 then
																			if s_buf ~= 0 then
																				s_buf += r0
																			end
																			s_rem -= r0
																			continue
																		end
																		t0 = -sys.EINTR
																		if r0 == t0 then
																			continue
																		end
																		r0 = ERR_IO
																		goto .pre_done
																	end
																	r0 = OK
																	.pre_done:
																end
																ret
															end

														// _pa_recv_reply(fd: i64, want_tag: u32, out_buf: *u8, out_cap: usize) -> i64 (payload_len or -1)
														_pa_recv_reply:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_fd @ abi.s0, s_tag @ abi.s1, s_out @ abi.s2
																let s_cap @ abi.s3, s_cnt @ abi.s4

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[20], plen: u64, chan: u64), align 16
																	s_fd = a0
																	s_tag:32 = a1:32
																	s_out = a2
																	s_cap = a3
																	s_cnt = 0

																	while s_cnt <u 16 do
																		a0 = s_fd
																		addr_stack @a1, frame.hdr
																		a2 = 20
																		movi @a3, 500
																		invoke _pa_recv_exact
																		if r0 <s 0 then
																			r0 = -1
																			goto .prr_done
																		end
																		addr_stack @a0, frame.hdr
																		invoke _pa_get_be32
																		mem64[stack + frame.plen] = r0
																		addr_stack @a0, frame.hdr
																		a0 += 4
																		invoke _pa_get_be32
																		mem64[stack + frame.chan] = r0

																		t0 = mem64[stack + frame.plen]
																		t1 = t0
																		if t1 >u s_cap then
																			t1 = s_cap
																		end
																		if t1 ~= 0 then
																			a0 = s_fd
																			a1 = s_out
																			a2 = t1
																			movi @a3, 500
																			invoke _pa_recv_exact
																			if r0 <s 0 then
																				r0 = -1
																				goto .prr_done
																			end
																		end
																		t0 = mem64[stack + frame.plen]
																		if t0 >u s_cap then
																			a2 = t0
																			a2 -= s_cap
																			a0 = s_fd
																			a1 = 0
																			movi @a3, 500
																			invoke _pa_recv_exact
																			if r0 <s 0 then
																				r0 = -1
																				goto .prr_done
																			end
																		end

																		t0 = mem64[stack + frame.chan]
																		movi @t1, _PA_CHANNEL_CMD
																		if t0 == t1 then
																			t0 = mem64[stack + frame.plen]
																			if t0 >=u 10 then
																				if s_cap >=u 10 then
																					t0 = mem8[s_out + 0]
																					t1 = mem8[s_out + 5]
																					if t0 == 76 then
																						if t1 == 76 then
																							a0 = s_out
																							a0 += 6
																							invoke _pa_get_be32
																							if r0 == s_tag then
																								a0 = s_out
																								a0 += 1
																								invoke _pa_get_be32
																								if r0 == _PA_CMD_REPLY then
																									r0 = mem64[stack + frame.plen]
																									goto .prr_done
																								end
																								if r0 == _PA_CMD_ERROR then
																									r0 = -1
																									goto .prr_done
																								end
																							end
																						end
																					end
																				end
																			end
																		end
																		s_cnt += 1
																	end
																	r0 = -1
																	.prr_done:
																end
																ret
															end

														// _pa_drain_rx(stream: *AudioStream) -> i64
														_pa_drain_rx:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
																let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_st @ abi.s0, s_fd @ abi.s1, s_base @ abi.s2
																let s_pos @ abi.s3, s_need @ abi.s4

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(disc: u8[64]), align 16
																	s_st = a0
																	s_fd = mem64[s_st + AudioStream.backend_handle]
																	if s_fd <s 0 then
																		r0 = ERR_IO
																		goto .pdr_done
																	end
																	s_base = s_st
																	s_base += AudioStream.win_hdr_buf

																	.pdr_loop:
																	t0 = mem32[s_base + _PA_OFF_RX_STATE]
																	s_pos = mem32[s_base + _PA_OFF_RX_POS]
																	if t0 == 0 then
																		a2 = 20
																		a2 -= s_pos
																		a1 = s_base
																		a1 += _PA_OFF_RX_HDR
																		a1 += s_pos
																		a0 = s_fd
																		movi @a3, sys.MSG_DONTWAIT
																		a4 = 0
																		a5 = 0
																		if_arch x86
																			mov r10, @a3
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_RECVFROM
																		t0 = -sys.EINTR
																		if r0 == t0 then
																			goto .pdr_loop
																		end
																		t0 = -sys.EAGAIN
																		if r0 == t0 then
																			r0 = OK
																			goto .pdr_done
																		end
																		if r0 <=s 0 then
																			r0 = ERR_IO
																			goto .pdr_done
																		end
																		s_pos += r0
																		mem32[s_base + _PA_OFF_RX_POS] = s_pos:32
																		if s_pos <u 20 then
																			goto .pdr_loop
																		end
																		a0 = s_base
																		a0 += _PA_OFF_RX_HDR
																		invoke _pa_get_be32
																		if r0 == 0 then
																			t0 = 0
																			mem32[s_base + _PA_OFF_RX_POS] = t0:32
																			goto .pdr_loop
																		end
																		mem32[s_base + _PA_OFF_RX_NEED] = r0:32
																		t0 = 1
																		mem32[s_base + _PA_OFF_RX_STATE] = t0:32
																		t0 = 0
																		mem32[s_base + _PA_OFF_RX_POS] = t0:32
																		goto .pdr_loop
																	end

																	// State 1: reading / discarding payload
																	s_need = mem32[s_base + _PA_OFF_RX_NEED]
																	t1 = s_need
																	t1 -= s_pos
																	if s_pos <u 64 then
																		a2 = 64
																		a2 -= s_pos
																		if a2 >u t1 then
																			a2 = t1
																		end
																		a1 = s_base
																		a1 += _PA_OFF_RX_PAY
																		a1 += s_pos
																	else
																		a2 = 64
																		if a2 >u t1 then
																			a2 = t1
																		end
																		addr_stack @a1, frame.disc
																	end
																	a0 = s_fd
																	movi @a3, sys.MSG_DONTWAIT
																	a4 = 0
																	a5 = 0
																	if_arch x86
																		mov r10, @a3
																	elseif_arch aarch64
																	end
																	sys_trap sys.SYS_RECVFROM
																	t0 = -sys.EINTR
																	if r0 == t0 then
																		goto .pdr_loop
																	end
																	t0 = -sys.EAGAIN
																	if r0 == t0 then
																		r0 = OK
																		goto .pdr_done
																	end
																	if r0 <=s 0 then
																		r0 = ERR_IO
																		goto .pdr_done
																	end
																	s_pos += r0
																	mem32[s_base + _PA_OFF_RX_POS] = s_pos:32
																	if s_pos <u s_need then
																		goto .pdr_loop
																	end

																	// Complete packet received: check for PA_COMMAND_REQUEST
																	a0 = s_base
																	a0 += _PA_OFF_RX_HDR + 4
																	invoke _pa_get_be32
																	movi @t0, _PA_CHANNEL_CMD
																	if r0 == t0 then
																		if s_need >=u 20 then
																			t0 = mem8[s_base + _PA_OFF_RX_PAY + 0]
																			if t0 == 76 then
																				t0 = mem8[s_base + _PA_OFF_RX_PAY + 10]
																				if t0 == 76 then
																					t0 = mem8[s_base + _PA_OFF_RX_PAY + 15]
																					if t0 == 76 then
																						a0 = s_base
																						a0 += _PA_OFF_RX_PAY + 1
																						invoke _pa_get_be32
																						if r0 == _PA_CMD_REQUEST then
																							a0 = s_base
																							a0 += _PA_OFF_RX_PAY + 11
																							invoke _pa_get_be32
																							t0 = mem32[s_base + _PA_OFF_CHANNEL]
																							if r0 == t0 then
																								a0 = s_base
																								a0 += _PA_OFF_RX_PAY + 16
																								invoke _pa_get_be32
																								t0 = mem32[s_base + _PA_OFF_CREDIT_BYTES]
																								t0 += r0
																								movi @t1, 0x7FFFFFFF
																								if t0 >u t1 then
																									t0 = t1
																								end
																								mem32[s_base + _PA_OFF_CREDIT_BYTES] = t0:32
																							end
																						end
																					end
																				end
																			end
																		end
																	end

																	t0 = 0
																	mem32[s_base + _PA_OFF_RX_STATE] = t0:32
																	mem32[s_base + _PA_OFF_RX_POS] = t0:32
																	mem32[s_base + _PA_OFF_RX_NEED] = t0:32
																	goto .pdr_loop

																	.pdr_done:
																end
																ret
															end

														// _linux_env_get(key_ptr: *const u8, key_len: usize, out_buf: *u8, out_cap: usize) -> i64 (len or -1)
														_linux_env_get:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_key @ abi.s0, s_klen @ abi.s1, s_out @ abi.s2
																let s_cap @ abi.s3, s_fd @ abi.s4

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[512], st: u64, mpos: u64, olen: u64), align 16
																	s_key = a0
																	s_klen = a1
																	s_out = a2
																	s_cap = a3

																	if s_cap == 0 then
																		r0 = -1
																		goto .leg_done
																	end

																	a0 = sys.AT_FDCWD
																	addr @a1, _proc_environ_path
																	a2 = sys.O_RDONLY
																	a3 = 0
																	if_arch x86
																		xor r10d, r10d
																	elseif_arch aarch64
																	end
																	sys_trap sys.SYS_OPENAT
																	if r0 <s 0 then
																		r0 = -1
																		goto .leg_done
																	end
																	s_fd = r0

																	t0 = 0
																	mem64[stack + frame.st] = t0
																	mem64[stack + frame.mpos] = t0
																	mem64[stack + frame.olen] = t0

																	.leg_read:
																	a0 = s_fd
																	addr_stack @a1, frame.buf
																	movi @a2, 512
																	sys_trap sys.SYS_READ
																	if r0 <=s 0 then
																		goto .leg_eof
																	end
																	a3 = r0
																	a2 = 0
																	while a2 <u a3 do
																		addr_stack @a0, frame.buf
																		t0 = mem8[a0 + a2]
																		t1 = mem64[stack + frame.st]
																		if t1 == 0 then
																			if t0 == 0 then
																				mem64[stack + frame.mpos] = t1
																			else
																				a1 = mem64[stack + frame.mpos]
																				a0 = mem8[s_key + a1]
																				if t0 == a0 then
																					a1 += 1
																					mem64[stack + frame.mpos] = a1
																					if a1 == s_klen then
																						t1 = 1
																						mem64[stack + frame.st] = t1
																						t1 = 0
																						mem64[stack + frame.olen] = t1
																					end
																				else
																					t1 = 2
																					mem64[stack + frame.st] = t1
																				end
																			end
																		elseif t1 == 1 then
																			a1 = mem64[stack + frame.olen]
																			if t0 == 0 then
																				t0 = 0
																				mem8[s_out + a1] = t0:32
																				a0 = s_fd
																				sys_trap sys.SYS_CLOSE
																				r0 = mem64[stack + frame.olen]
																				goto .leg_done
																			end
																			t1 = a1
																			t1 += 1
																			if t1 <u s_cap then
																				mem8[s_out + a1] = t0:32
																				mem64[stack + frame.olen] = t1
																			end
																		else
																			if t0 == 0 then
																				t1 = 0
																				mem64[stack + frame.st] = t1
																				mem64[stack + frame.mpos] = t1
																			end
																		end
																		a2 += 1
																	end
																	goto .leg_read

																	.leg_eof:
																	a0 = s_fd
																	sys_trap sys.SYS_CLOSE
																	t1 = mem64[stack + frame.st]
																	if t1 == 1 then
																		a1 = mem64[stack + frame.olen]
																		t0 = 0
																		mem8[s_out + a1] = t0:32
																		r0 = a1
																	else
																		r0 = -1
																	end
																	.leg_done:
																end
																ret
															end

														// _pa_load_cookie(cookie_256: *u8)
														_pa_load_cookie:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_ck @ abi.s0, s_hlen @ abi.s1, s_fd @ abi.s2, s_nr @ abi.s3

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(path: u8[256]), align 16
																	s_ck = a0

																	// Try $PULSE_COOKIE
																	addr @a0, _env_pulse_cookie
																	a1 = 13
																	addr_stack @a2, frame.path
																	movi @a3, 256
																	invoke _linux_env_get
																	if r0 >s 0 then
																		a0 = sys.AT_FDCWD
																		addr_stack @a1, frame.path
																		a2 = sys.O_RDONLY
																		a3 = 0
																		if_arch x86
																			xor r10d, r10d
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_OPENAT
																		if r0 >=s 0 then
																			s_fd = r0
																			a0 = s_fd
																			a1 = s_ck
																			movi @a2, 256
																			sys_trap sys.SYS_READ
																			s_hlen = r0
																			a0 = s_fd
																			sys_trap sys.SYS_CLOSE
																			if s_hlen == 256 then
																				goto .plc_done
																			end
																		end
																	end

																	// Try $HOME/.config/pulse/cookie and $HOME/.pulse-cookie
																	addr @a0, _env_home
																	a1 = 5
																	addr_stack @a2, frame.path
																	movi @a3, 224
																	invoke _linux_env_get
																	if r0 >s 0 then
																		s_hlen = r0
																		addr_stack @a0, frame.path
																		a0 += s_hlen
																		addr @a1, _pa_cookie_sub1
																		a2 = 22
																		invoke _copy_bytes
																		a0 = sys.AT_FDCWD
																		addr_stack @a1, frame.path
																		a2 = sys.O_RDONLY
																		a3 = 0
																		if_arch x86
																			xor r10d, r10d
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_OPENAT
																		if r0 >=s 0 then
																			s_fd = r0
																			a0 = s_fd
																			a1 = s_ck
																			movi @a2, 256
																			sys_trap sys.SYS_READ
																			s_nr = r0
																			a0 = s_fd
																			sys_trap sys.SYS_CLOSE
																			if s_nr == 256 then
																				goto .plc_done
																			end
																		end

																		addr_stack @a0, frame.path
																		a0 += s_hlen
																		addr @a1, _pa_cookie_sub2
																		a2 = 15
																		invoke _copy_bytes
																		a0 = sys.AT_FDCWD
																		addr_stack @a1, frame.path
																		a2 = sys.O_RDONLY
																		a3 = 0
																		if_arch x86
																			xor r10d, r10d
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_OPENAT
																		if r0 >=s 0 then
																			s_fd = r0
																			a0 = s_fd
																			a1 = s_ck
																			movi @a2, 256
																			sys_trap sys.SYS_READ
																			s_nr = r0
																			a0 = s_fd
																			sys_trap sys.SYS_CLOSE
																			if s_nr == 256 then
																				goto .plc_done
																			end
																		end
																	end

																	// Fallback: 256 zero bytes (anonymous / PipeWire SO_PEERCRED / WSLg auth)
																	t0 = 0
																	t1 = 0
																	while t0 <u 256 do
																		mem64[s_ck + t0] = t1
																		t0 += 8
																	end
																	.plc_done:
																end
																ret
															end

														// _pa_try_connect(stream: *AudioStream, sock_path: *const u8) -> i64
														_pa_try_connect:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_st @ abi.s0, s_fd @ abi.s1, s_p @ abi.s2
																let s_off @ abi.s3, s_tmp @ abi.s4

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkt: u8[384], cookie: u8[256], sa: u8[112], rep: u8[64]), align 16
																	s_st = a0
																	s_p = a1
																	s_fd = -1

																	// Measure path length (< 108 bytes for sockaddr_un.sun_path)
																	s_off = 0
																	while s_off <u 108 do
																		t0 = mem8[s_p + s_off]
																		if t0 == 0 then
																			break
																		end
																		s_off += 1
																	end
																	if s_off == 0 then
																		goto .ptc_fail
																	end
																	if s_off >=u 108 then
																		goto .ptc_fail
																	end

																	// Build sockaddr_un
																	addr_stack @a0, frame.sa
																	t0 = 0
																	t1 = 0
																	while t0 <u 112 do
																		mem64[a0 + t0] = t1
																		t0 += 8
																	end
																	t0 = sys.AF_UNIX
																	mem16[a0 + 0] = t0:32
																	a0 += 2
																	a1 = s_p
																	a2 = s_off
																	invoke _copy_bytes

																	// Create & connect AF_UNIX stream socket
																	a0 = sys.AF_UNIX
																	movi @a1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
																	a2 = 0
																	sys_trap sys.SYS_SOCKET
																	if r0 <s 0 then
																		goto .ptc_fail
																	end
																	s_fd = r0

																	a0 = s_fd
																	addr_stack @a1, frame.sa
																	a2 = s_off
																	a2 += 3
																	sys_trap sys.SYS_CONNECT
																	if r0 <s 0 then
																		goto .ptc_fail
																	end

																	// Load 256-byte cookie (or zeros for anonymous / SO_PEERCRED auth)
																	addr_stack @a0, frame.cookie
																	invoke _pa_load_cookie

																	// ---- 1. PA_COMMAND_AUTH (cmd=8, tag=1, ver=16, cookie[256]) ----
																	addr_stack @s_p, frame.pkt
																	// 20B header: len=276, chan=0xFFFFFFFF, off_hi=0, off_lo=0, flags=0
																	a0 = s_p
																	movi @a1, 276
																	invoke _pa_put_be32
																	a0 = s_p
																	a0 += 4
																	movi @a1, _PA_CHANNEL_CMD
																	invoke _pa_put_be32
																	t0 = 0
																	mem64[s_p + 8] = t0
																	mem32[s_p + 16] = t0:32
																	// Payload at s_p + 20
																	t0 = 76 // 'L'
																	mem8[s_p + 20] = t0:32
																	a0 = s_p
																	a0 += 21
																	a1 = _PA_CMD_AUTH
																	invoke _pa_put_be32
																	t0 = 76
																	mem8[s_p + 25] = t0:32
																	a0 = s_p
																	a0 += 26
																	a1 = 1
																	invoke _pa_put_be32
																	t0 = 76
																	mem8[s_p + 30] = t0:32
																	a0 = s_p
																	a0 += 31
																	a1 = _PA_PROTO_VER
																	invoke _pa_put_be32
																	t0 = 120 // 'x'
																	mem8[s_p + 35] = t0:32
																	a0 = s_p
																	a0 += 36
																	movi @a1, 256
																	invoke _pa_put_be32
																	a0 = s_p
																	a0 += 40
																	addr_stack @a1, frame.cookie
																	movi @a2, 256
																	invoke _copy_bytes

																	a0 = s_fd
																	a1 = s_p
																	movi @a2, 296
																	invoke _pa_send_all
																	if r0 <s 0 then
																		goto .ptc_fail
																	end
																	a0 = s_fd
																	a1 = 1
																	addr_stack @a2, frame.rep
																	a3 = 64
																	invoke _pa_recv_reply
																	if r0 <s 10 then
																		goto .ptc_fail
																	end

																	// ---- 2. PA_COMMAND_SET_CLIENT_NAME (cmd=9, tag=2, proplist) ----
																	// Payload (49B): L(9) L(2) 'P' 't' "application.name\0" L(9) 'x' be32(9) "sapphire\0" 'N'
																	a0 = s_p
																	a1 = 49
																	invoke _pa_put_be32
																	a0 = s_p
																	a0 += 4
																	movi @a1, _PA_CHANNEL_CMD
																	invoke _pa_put_be32
																	t0 = 0
																	mem64[s_p + 8] = t0
																	mem32[s_p + 16] = t0:32
																	t0 = 76
																	mem8[s_p + 20] = t0:32
																	a0 = s_p
																	a0 += 21
																	a1 = _PA_CMD_SET_CLIENT
																	invoke _pa_put_be32
																	t0 = 76
																	mem8[s_p + 25] = t0:32
																	a0 = s_p
																	a0 += 26
																	a1 = 2
																	invoke _pa_put_be32
																	t0 = 80 // 'P'
																	mem8[s_p + 30] = t0:32
																	t0 = 116 // 't'
																	mem8[s_p + 31] = t0:32
																	a0 = s_p
																	a0 += 32
																	addr @a1, _pa_app_key
																	a2 = 17
																	invoke _copy_bytes
																	t0 = 76
																	mem8[s_p + 49] = t0:32
																	a0 = s_p
																	a0 += 50
																	a1 = 9
																	invoke _pa_put_be32
																	t0 = 120 // 'x'
																	mem8[s_p + 54] = t0:32
																	a0 = s_p
																	a0 += 55
																	a1 = 9
																	invoke _pa_put_be32
																	a0 = s_p
																	a0 += 59
																	addr @a1, _pa_app_val
																	a2 = 9
																	invoke _copy_bytes
																	t0 = 78 // 'N'
																	mem8[s_p + 68] = t0:32

																	a0 = s_fd
																	a1 = s_p
																	a2 = 69
																	invoke _pa_send_all
																	if r0 <s 0 then
																		goto .ptc_fail
																	end
																	a0 = s_fd
																	a1 = 2
																	addr_stack @a2, frame.rep
																	a3 = 64
																	invoke _pa_recv_reply
																	if r0 <s 10 then
																		goto .ptc_fail
																	end

																	// ---- 3. PA_COMMAND_CREATE_PLAYBACK_STREAM (cmd=3, tag=3, v16) ----
																	s_off = 20
																	// L(3) L(3)
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	a1 = _PA_CMD_CREATE_PLAY
																	invoke _pa_put_be32
																	s_off += 4
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	a1 = 3
																	invoke _pa_put_be32
																	s_off += 4
																	// sample_spec: 'a' + fmt(u8) + channels(u8) + rate(be32)
																	t0 = 97 // 'a'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	t0 = mem16[s_st + AudioStream.format]
																	if t0 == FMT_PCM_F32 then
																		t1 = _PA_SAMPLE_FLOAT32LE
																	else
																		t1 = _PA_SAMPLE_S16LE
																	end
																	mem8[s_p + s_off] = t1:32
																	s_off += 1
																	s_tmp = mem16[s_st + AudioStream.channels]
																	mem8[s_p + s_off] = s_tmp:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	a1 = mem32[s_st + AudioStream.sample_rate]
																	invoke _pa_put_be32
																	s_off += 4
																	// channel_map: 'm' + channels(u8) + positions[channels]
																	t0 = 109 // 'm'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	mem8[s_p + s_off] = s_tmp:32
																	s_off += 1
																	if s_tmp == 1 then
																		t0 = 0 // PA_CHANNEL_POSITION_MONO
																		mem8[s_p + s_off] = t0:32
																		s_off += 1
																	elseif s_tmp == 2 then
																		t0 = 1 // FRONT_LEFT
																		mem8[s_p + s_off] = t0:32
																		s_off += 1
																		t0 = 2 // FRONT_RIGHT
																		mem8[s_p + s_off] = t0:32
																		s_off += 1
																	else
																		a0 = 0
																		match s_tmp
																			when 4 then
																				addr @a0, _pa_chmap_4
																			when 6 then
																				addr @a0, _pa_chmap_6
																			when 8 then
																				addr @a0, _pa_chmap_8
																			when 10 then
																				addr @a0, _pa_chmap_10
																			when 12 then
																				addr @a0, _pa_chmap_12
																		end
																		t1 = 0
																		if a0 ~= 0 then
																			while t1 <u s_tmp do
																				t0 = mem8[a0 + t1]
																				mem8[s_p + s_off] = t0:32
																				s_off += 1
																				t1 += 1
																			end
																		else
																			while t1 <u s_tmp do
																				t0 = t1
																				t0 += 12 // PA_CHANNEL_POSITION_AUX0 + i
																				mem8[s_p + s_off] = t0:32
																				s_off += 1
																				t1 += 1
																			end
																		end
																	end
																	// sink_index = PA_INVALID_INDEX, sink_name = NULL
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	movi @a1, _PA_INVALID_INDEX
																	invoke _pa_put_be32
																	s_off += 4
																	t0 = 78 // 'N'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	// maxlength = default, corked = false
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	movi @a1, _PA_INVALID_INDEX
																	invoke _pa_put_be32
																	s_off += 4
																	t0 = 48 // '0'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	// tlength = max(cap_frames * frame_bytes, 1024)
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a1 = mem32[s_st + AudioStream.cap_frames]
																	t0 = mem32[s_st + AudioStream.frame_bytes]
																	a1 *= t0
																	if a1 <u 1024 then
																		movi @a1, 1024
																	end
																	a0 = s_p
																	a0 += s_off
																	invoke _pa_put_be32
																	s_off += 4
																	// prebuf = default, minreq = default, syncid = 0
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	movi @a1, _PA_INVALID_INDEX
																	invoke _pa_put_be32
																	s_off += 4
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	movi @a1, _PA_INVALID_INDEX
																	invoke _pa_put_be32
																	s_off += 4
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	a1 = 0
																	invoke _pa_put_be32
																	s_off += 4
																	// cvolume: 'v' + channels(u8) + channels * be32(PA_VOLUME_NORM)
																	t0 = 118 // 'v'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	mem8[s_p + s_off] = s_tmp:32
																	s_off += 1
																	while s_tmp ~= 0 do
																		a0 = s_p
																		a0 += s_off
																		movi @a1, _PA_VOLUME_NORM
																		invoke _pa_put_be32
																		s_off += 4
																		s_tmp -= 1
																	end
																	// 8 booleans: no_remap..variable_rate (7x'0') + muted ('0') + adjust_latency ('1')
																	t0 = 48 // '0'
																	t1 = 0
																	while t1 <u 8 do
																		mem8[s_p + s_off] = t0:32
																		s_off += 1
																		t1 += 1
																	end
																	t0 = 49 // '1' (adjust_latency)
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	// proplist (v13): 'P' 't' "media.name\0" L(9) 'x' be32(9) "playback\0" 'N'
																	t0 = 80 // 'P'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	t0 = 116 // 't'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	addr @a1, _pa_media_key
																	a2 = 11
																	invoke _copy_bytes
																	s_off += 11
																	t0 = 76
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	a1 = 9
																	invoke _pa_put_be32
																	s_off += 4
																	t0 = 120 // 'x'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	a0 = s_p
																	a0 += s_off
																	a1 = 9
																	invoke _pa_put_be32
																	s_off += 4
																	a0 = s_p
																	a0 += s_off
																	addr @a1, _pa_media_val
																	a2 = 9
																	invoke _copy_bytes
																	s_off += 9
																	t0 = 78 // 'N'
																	mem8[s_p + s_off] = t0:32
																	s_off += 1
																	// 5 booleans (v14+v15): volume_set, early_requests, muted_set, dont_inhibit_auto_suspend, fail_on_suspend
																	t0 = 48 // '0'
																	t1 = 0
																	while t1 <u 5 do
																		mem8[s_p + s_off] = t0:32
																		s_off += 1
																		t1 += 1
																	end

																	// Fill 20B header with payload_len = s_off - 20
																	a0 = s_p
																	a1 = s_off
																	a1 -= 20
																	invoke _pa_put_be32
																	a0 = s_p
																	a0 += 4
																	movi @a1, _PA_CHANNEL_CMD
																	invoke _pa_put_be32
																	t0 = 0
																	mem64[s_p + 8] = t0
																	mem32[s_p + 16] = t0:32

																	a0 = s_fd
																	a1 = s_p
																	a2 = s_off
																	invoke _pa_send_all
																	if r0 <s 0 then
																		goto .ptc_fail
																	end
																	a0 = s_fd
																	a1 = 3
																	addr_stack @a2, frame.rep
																	a3 = 64
																	invoke _pa_recv_reply
																	if r0 <s 25 then
																		goto .ptc_fail
																	end
																	s_tmp = r0 // reply payload len

																	addr_stack @s_p, frame.rep
																	t0 = mem8[s_p + 10]
																	if t0 ~= 76 then
																		goto .ptc_fail
																	end
																	t0 = mem8[s_p + 15]
																	if t0 ~= 76 then
																		goto .ptc_fail
																	end
																	t0 = mem8[s_p + 20]
																	if t0 ~= 76 then
																		goto .ptc_fail
																	end

																	// Zero PulseAudio state block inside AudioStream.win_hdr_buf
																	s_off = s_st
																	s_off += AudioStream.win_hdr_buf
																	t0 = 0
																	t1 = 0
																	while t0 <u 120 do
																		mem64[s_off + t0] = t1
																		t0 += 8
																	end

																	// Store channel, stream_idx, initial requested_bytes credit, tlength, next_tag=4
																	a0 = s_p
																	a0 += 11
																	invoke _pa_get_be32
																	mem32[s_off + _PA_OFF_CHANNEL] = r0:32
																	a0 = s_p
																	a0 += 16
																	invoke _pa_get_be32
																	mem32[s_off + _PA_OFF_STREAM_IDX] = r0:32
																	a0 = s_p
																	a0 += 21
																	invoke _pa_get_be32
																	mem32[s_off + _PA_OFF_CREDIT_BYTES] = r0:32
																	mem32[s_off + _PA_OFF_TLENGTH] = r0:32
																	if s_tmp >=u 35 then
																		t0 = mem8[s_p + 30]
																		if t0 == 76 then
																			a0 = s_p
																			a0 += 31
																			invoke _pa_get_be32
																			if r0 ~= 0 then
																				mem32[s_off + _PA_OFF_TLENGTH] = r0:32
																			end
																		end
																	end
																	t0 = 4
																	mem32[s_off + _PA_OFF_NEXT_TAG] = t0:32

																	mem64[s_st + AudioStream.backend_handle] = s_fd
																	t0 = _STATE_OPEN | _STATE_PULSE
																	mem32[s_st + AudioStream.state] = t0:32
																	r0 = OK
																	goto .ptc_done

																	.ptc_fail:
																	if s_fd >=s 0 then
																		a0 = s_fd
																		sys_trap sys.SYS_CLOSE
																	end
																	r0 = ERR_OPEN
																	.ptc_done:
																end
																ret
															end

														// _pa_try_env_server(stream: *AudioStream) -> i64
														_pa_try_env_server:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_st @ abi.s0, s_p @ abi.s1

																frame save abi.lr, abi.s0, abi.s1, locals(path: u8[128]), align 16
																	s_st = a0
																	addr @a0, _env_pulse_server
																	a1 = 13
																	addr_stack @a2, frame.path
																	a3 = 128
																	invoke _linux_env_get
																	if r0 <=s 0 then
																		r0 = ERR_OPEN
																		goto .ptes_done
																	end
																	addr_stack @s_p, frame.path
																	// Strip optional "unix:" prefix
																	if r0 >=u 6 then
																		addr @a0, _pa_unix_prefix
																		t0 = 0
																		a1 = 1
																		while t0 <u 5 do
																			t1 = mem8[s_p + t0]
																			a2 = mem8[a0 + t0]
																			if t1 ~= a2 then
																				a1 = 0
																				break
																			end
																			t0 += 1
																		end
																		if a1 ~= 0 then
																			s_p += 5
																		end
																	end
																	t0 = mem8[s_p]
																	if t0 ~= 47 then // '/'
																		r0 = ERR_OPEN
																		goto .ptes_done
																	end
																	a0 = s_st
																	a1 = s_p
																	invoke _pa_try_connect
																	.ptes_done:
																end
																ret
															end

														// _pa_try_fallback_sockets(stream: *AudioStream) -> i64
														_pa_try_fallback_sockets:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_st @ abi.s0, s_uid @ abi.s1, s_len @ abi.s2, s_cur @ abi.s3

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(path: u8[128], digs: u8[24]), align 16
																	s_st = a0

																	// 1. WSLg PulseServer
																	a0 = s_st
																	addr @a1, _pa_wslg_path
																	invoke _pa_try_connect
																	if r0 == OK then
																		goto .ptfs_done
																	end

																	// 2. $XDG_RUNTIME_DIR/pulse/native
																	addr @a0, _env_xdg_runtime
																	a1 = 16
																	addr_stack @a2, frame.path
																	a3 = 110
																	invoke _linux_env_get
																	if r0 >s 0 then
																		t0 := r0
																		addr_stack @a0, frame.path
																		a0 += t0
																		addr @a1, _pa_suffix_native
																		a2 = 14
																		invoke _copy_bytes
																		a0 = s_st
																		addr_stack @a1, frame.path
																		invoke _pa_try_connect
																		if r0 == OK then
																			goto .ptfs_done
																		end
																	end

																	// 3. /run/user/<getuid>/pulse/native
																	sys_trap sys.SYS_GETUID
																	s_uid = r0
																	addr_stack @a0, frame.path
																	addr @a1, _pa_run_user_prefix
																	a2 = 10
																	invoke _copy_bytes
																	// Format s_uid decimal digits reversed into frame.digs
																	s_len = 0
																	s_cur = s_uid
																	if s_cur == 0 then
																		addr_stack @a2, frame.digs
																		t1 = 48
																		mem8[a2] = t1:32
																		s_len = 1
																	else
																		while s_cur ~= 0 do
																			a0 = s_cur
																			a1 = 10
																			invoke _udiv64
																			t0 := r0
																			t1 = 10
																			t1 *= t0
																			a0 = s_cur
																			a0 -= t1
																			a0 += 48
																			addr_stack @a2, frame.digs
																			mem8[a2 + s_len] = a0:32
																			s_len += 1
																			s_cur := t0
																		end
																	end
																	addr_stack @a2, frame.digs
																	addr_stack @a0, frame.path
																	a0 += 10
																	t0 = s_len
																	while t0 ~= 0 do
																		t0 -= 1
																		t1 = mem8[a2 + t0]
																		mem8[a0] = t1:32
																		a0 += 1
																	end
																	addr @a1, _pa_suffix_native
																	a2 = 14
																	invoke _copy_bytes
																	a0 = s_st
																	addr_stack @a1, frame.path
																	invoke _pa_try_connect
																	if r0 == OK then
																		goto .ptfs_done
																	end

																	// 4. /run/user/1000/pulse/native (when uid != 1000)
																	if s_uid ~= 1000 then
																		a0 = s_st
																		addr @a1, _pa_run_user_1000
																		invoke _pa_try_connect
																		if r0 == OK then
																			goto .ptfs_done
																		end
																	end

																	r0 = ERR_OPEN
																	.ptfs_done:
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

																	// 1. If PULSE_SERVER is explicitly set, honor it first
																	a0 = s_st
																	invoke _pa_try_env_server
																	if r0 == OK then
																		goto .lbo_done
																	end

																	// 2. Try raw ALSA /dev/snd/pcmC0D0p
																	a0 = sys.AT_FDCWD
																	addr @a1, _alsa_dev_path
																	a2 = sys.O_RDWR | sys.O_NONBLOCK
																	if_arch x86
																		xor r10d, r10d
																	elseif_arch aarch64
																		mov @a3, 0
																	end
																	sys_trap sys.SYS_OPENAT
																	if r0 >=s 0 then
																		s_fd = r0
																		a0 = s_fd
																		a1 = s_st
																		invoke _alsa_configure
																		if r0 >=s 0 then
																			mem64[s_st + AudioStream.backend_handle] = s_fd
																			t0 = _STATE_OPEN
																			mem32[s_st + AudioStream.state] = t0
																			r0 = OK
																			goto .lbo_done
																		end
																		a0 = s_fd
																		sys_trap sys.SYS_CLOSE
																	end

																	// 3. Fallback to PulseAudio / PipeWire-Pulse AF_UNIX sockets
																	a0 = s_st
																	invoke _pa_try_fallback_sockets
																	if r0 == OK then
																		goto .lbo_done
																	end

																	t0 = 0
																	mem32[s_st + AudioStream.state] = t0
																	r0 = ERR_OPEN
																	.lbo_done:
																end
																ret
															end

														_backend_write:
															do
																let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
																let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
																let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
																let s_st @ abi.s0, s_wframes @ abi.s1, s_chunk @ abi.s2
																let s_ptr @ abi.s3, s_fd @ abi.s4

																frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(xferi: u8[24], pa_hdr: u8[20]), align 16
																	s_st = a0
																	s_wframes:32 = a1:32

																	// If PulseAudio backend, drain incoming PA_COMMAND_REQUEST credits first
																	t0 = mem32[s_st + AudioStream.state]
																	t0 &= _STATE_PULSE
																	if t0 ~= 0 then
																		a0 = s_st
																		invoke _pa_drain_rx
																		if r0 <s 0 then
																			goto .lbw_done
																		end
																	end

																	// Entry check: if ring is empty and s_wframes == 0, poll AudioProcs.write(user_ctx, 0, 0)
																	a0 = s_st
																	a0 += AudioStream.buffered_frames
																	invoke _atomic_load_u32
																	if r0 == 0 then
																		if s_wframes == 0 then
																			t0 = mem64[s_st + AudioStream.procs]
																			if t0 ~= 0 then
																				t1 = mem64[t0 + AudioProcs.write]
																				if t1 ~= 0 then
																					a0 = mem64[t0 + AudioProcs.user_ctx]
																					a1 = 0
																					a2 = 0
																					invoke_ind @t1 // advise:contract _cb_write
																					if r0 <s 0 then
																						goto .lbw_done
																					end
																				end
																			end
																		end
																		goto .lbw_ret_ok
																	end
																	goto .lbw_have_frames

																	.lbw_loop:
																	a0 = s_st
																	a0 += AudioStream.buffered_frames
																	invoke _atomic_load_u32
																	if r0 == 0 then
																		goto .lbw_ret_ok
																	end
																	.lbw_have_frames:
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
																		goto .lbw_loop
																	end

																	// PulseAudio AF_UNIX data packet path
																	t0 = mem32[s_st + AudioStream.state]
																	t0 &= _STATE_PULSE
																	if t0 ~= 0 then
																		s_fd = mem64[s_st + AudioStream.backend_handle]
																		if s_fd <s 0 then
																			goto .lbw_ret_ok
																		end
																		a0 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_CREDIT_BYTES]
																		a1 = mem32[s_st + AudioStream.frame_bytes]
																		invoke _udiv64
																		if r0 == 0 then
																			goto .lbw_ret_ok
																		end
																		if s_chunk >u r0 then
																			s_chunk = r0
																		end
																		if s_chunk >u _PA_MAX_PKT_FRAMES then
																			movi @s_chunk, _PA_MAX_PKT_FRAMES
																		end
																		a1 = mem32[s_st + AudioStream.frame_bytes]
																		a1 *= s_chunk
																		// Build 20-byte pstream data header: (send_bytes, channel, 0, 0, 0)
																		addr_stack @a0, frame.pa_hdr
																		invoke _pa_put_be32
																		addr_stack @a0, frame.pa_hdr
																		a0 += 4
																		a1 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_CHANNEL]
																		invoke _pa_put_be32
																		t0 = 0
																		mem64[stack + frame.pa_hdr + 8] = t0
																		mem32[stack + frame.pa_hdr + 16] = t0:32

																		.lbw_pa_hdr:
																		a0 = s_fd
																		addr_stack @a1, frame.pa_hdr
																		a2 = 20
																		movi @a3, sys.MSG_DONTWAIT | sys.MSG_NOSIGNAL
																		a4 = 0
																		a5 = 0
																		if_arch x86
																			mov r10, @a3
																		elseif_arch aarch64
																		end
																		sys_trap sys.SYS_SENDTO
																		t0 = -sys.EINTR
																		if r0 == t0 then
																			goto .lbw_pa_hdr
																		end
																		t0 = -sys.EAGAIN
																		if r0 == t0 then
																			goto .lbw_ret_ok
																		end
																		if r0 <=s 0 then
																			r0 = ERR_IO
																			goto .lbw_done
																		end
																		if r0 <u 20 then
																			addr_stack @a1, frame.pa_hdr
																			a1 += r0
																			a2 = 20
																			a2 -= r0
																			a0 = s_fd
																			invoke _pa_send_all
																			if r0 <s 0 then
																				goto .lbw_done
																			end
																		end
																		a0 = s_fd
																		a1 = s_ptr
																		a2 = mem32[s_st + AudioStream.frame_bytes]
																		a2 *= s_chunk
																		invoke _pa_send_all
																		if r0 <s 0 then
																			goto .lbw_done
																		end
																		t0 = mem32[s_st + AudioStream.frame_bytes]
																		t0 *= s_chunk
																		t1 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_CREDIT_BYTES]
																		if t0 >=u t1 then
																			t1 = 0
																		else
																			t1 -= t0
																		end
																		mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_CREDIT_BYTES] = t1:32
																		a0 = s_st
																		a1 = s_chunk
																		invoke _ring_advance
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
																let s_st @ abi.s0, s_pau @ abi.s1

																frame save abi.lr, abi.s0, abi.s1, locals(pkt: u8[40]), align 16
																	s_st = a0
																	s_pau = a1
																	t0 = mem64[s_st + AudioStream.procs]
																	if t0 ~= 0 then
																		t1 = mem64[t0 + AudioProcs.pause]
																		if t1 ~= 0 then
																			a0 = mem64[t0 + AudioProcs.user_ctx]
																			a1 = s_pau
																			invoke_ind @t1 // advise:contract _cb_pause
																			goto .lbp_done
																		end
																		r0 = OK
																		goto .lbp_done
																	end
																	t0 = mem32[s_st + AudioStream.state]
																	t0 &= _STATE_PULSE
																	if t0 ~= 0 then
																		t0 = mem64[s_st + AudioStream.backend_handle]
																		if t0 >=s 0 then
																			// Send PA_COMMAND_CORK_PLAYBACK_STREAM (36B)
																			addr_stack @a0, frame.pkt
																			a1 = 16
																			invoke _pa_put_be32
																			addr_stack @a0, frame.pkt
																			a0 += 4
																			movi @a1, _PA_CHANNEL_CMD
																			invoke _pa_put_be32
																			t0 = 0
																			mem64[stack + frame.pkt + 8] = t0
																			mem32[stack + frame.pkt + 16] = t0:32
																			t0 = 76
																			mem8[stack + frame.pkt + 20] = t0:32
																			addr_stack @a0, frame.pkt
																			a0 += 21
																			a1 = _PA_CMD_CORK_PLAY
																			invoke _pa_put_be32
																			t0 = 76
																			mem8[stack + frame.pkt + 25] = t0:32
																			t1 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_NEXT_TAG]
																			a1 = t1
																			t1 += 1
																			mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_NEXT_TAG] = t1:32
																			addr_stack @a0, frame.pkt
																			a0 += 26
																			invoke _pa_put_be32
																			t0 = 76
																			mem8[stack + frame.pkt + 30] = t0:32
																			addr_stack @a0, frame.pkt
																			a0 += 31
																			a1 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_CHANNEL]
																			invoke _pa_put_be32
																			if s_pau ~= 0 then
																				t0 = 49 // '1'
																			else
																				t0 = 48 // '0'
																			end
																			mem8[stack + frame.pkt + 35] = t0:32
																			a0 = mem64[s_st + AudioStream.backend_handle]
																			addr_stack @a1, frame.pkt
																			a2 = 36
																			invoke _pa_send_all
																		end
																		r0 = OK
																		goto .lbp_done
																	end
																	t0 = mem64[s_st + AudioStream.backend_handle]
																	if t0 >=s 0 then
																		a2 = s_pau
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
																let s_st @ abi.s0, s_fd @ abi.s1

																frame save abi.lr, abi.s0, abi.s1, locals(pkt: u8[40]), align 16
																	s_st = a0
																	t0 = mem64[s_st + AudioStream.procs]
																	if t0 ~= 0 then
																		t1 = mem64[t0 + AudioProcs.close]
																		if t1 ~= 0 then
																			a0 = mem64[t0 + AudioProcs.user_ctx]
																			invoke_ind @t1 // advise:contract _cb_close
																		end
																		r0 = OK
																		goto .lbc_done
																	end
																	t0 = mem32[s_st + AudioStream.state]
																	t0 &= _STATE_PULSE
																	if t0 ~= 0 then
																		s_fd = mem64[s_st + AudioStream.backend_handle]
																		if s_fd >=s 0 then
																			// Best-effort PA_COMMAND_DELETE_PLAYBACK_STREAM (35B)
																			addr_stack @a0, frame.pkt
																			a1 = 15
																			invoke _pa_put_be32
																			addr_stack @a0, frame.pkt
																			a0 += 4
																			movi @a1, _PA_CHANNEL_CMD
																			invoke _pa_put_be32
																			t0 = 0
																			mem64[stack + frame.pkt + 8] = t0
																			mem32[stack + frame.pkt + 16] = t0:32
																			t0 = 76
																			mem8[stack + frame.pkt + 20] = t0:32
																			addr_stack @a0, frame.pkt
																			a0 += 21
																			a1 = _PA_CMD_DELETE_PLAY
																			invoke _pa_put_be32
																			t0 = 76
																			mem8[stack + frame.pkt + 25] = t0:32
																			t1 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_NEXT_TAG]
																			a1 = t1
																			t1 += 1
																			mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_NEXT_TAG] = t1:32
																			addr_stack @a0, frame.pkt
																			a0 += 26
																			invoke _pa_put_be32
																			t0 = 76
																			mem8[stack + frame.pkt + 30] = t0:32
																			addr_stack @a0, frame.pkt
																			a0 += 31
																			a1 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_CHANNEL]
																			invoke _pa_put_be32
																			a0 = s_fd
																			addr_stack @a1, frame.pkt
																			a2 = 35
																			invoke _pa_send_all
																			a0 = s_fd
																			sys_trap sys.SYS_CLOSE
																		end
																		r0 = OK
																		goto .lbc_done
																	end
																	s_fd = mem64[s_st + AudioStream.backend_handle]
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
																let s_st @ abi.s0

																frame save abi.lr, abi.s0, locals(hw_delay: i64), align 16
																	s_st = a0
																	t0 = mem32[s_st + AudioStream.state]
																	t0 &= _STATE_RING_ONLY
																	if t0 ~= 0 then
																		r0 = 0
																		goto .lbd_done
																	end
																	t1 = mem64[s_st + AudioStream.procs]
																	if t1 ~= 0 then
																		t0 = mem64[t1 + AudioProcs.delay]
																		if t0 ~= 0 then
																			a0 = mem64[t1 + AudioProcs.user_ctx]
																			invoke_ind @t0 // advise:contract _cb_delay
																			if r0 <s 0 then
																				r0 = 0
																			else
																				r0:32 := r0:32
																			end
																			goto .lbd_done
																		end
																		r0 = 0
																		goto .lbd_done
																	end
																	t0 = mem32[s_st + AudioStream.state]
																	t0 &= _STATE_PULSE
																	if t0 ~= 0 then
																		a0 = s_st
																		invoke _pa_drain_rx
																		t0 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_TLENGTH]
																		t1 = mem32[s_st + AudioStream.win_hdr_buf + _PA_OFF_CREDIT_BYTES]
																		if t1 >=u t0 then
																			r0 = 0
																			goto .lbd_done
																		end
																		a0 = t0
																		a0 -= t1
																		a1 = mem32[s_st + AudioStream.frame_bytes]
																		invoke _udiv64
																		r0:32 := r0:32
																		goto .lbd_done
																	end
																	a0 = mem64[s_st + AudioStream.backend_handle]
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
																if t0 >u PA_CHANNELS_MAX then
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
																t0 = mem64[s_st + AudioStream.ring_bytes]
																t0 -= s_rpos
																if t0 >u s_bytes then
																	t0 = s_bytes
																end
																a0 = s_dst
																a1 = mem64[s_st + AudioStream.ring_buf]
																a1 += s_rpos
																a2 = t0
																s_dst += t0
																s_rpos += t0
																s_bytes -= t0
																t1 = mem64[s_st + AudioStream.ring_bytes]
																if s_rpos >=u t1 then
																	s_rpos = 0
																end
																invoke _copy_bytes
																if s_bytes ~= 0 then
																	a0 = s_dst
																	a1 = mem64[s_st + AudioStream.ring_buf]
																	a2 = s_bytes
																	s_rpos = s_bytes
																	invoke _copy_bytes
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
																// (also allows write_frames(stream, 0, 0) to flush pending audio or poll push/socket backends)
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
																	elseif s_frames == 0 then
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

																t0 = mem64[s_st + AudioStream.ring_bytes]
																t0 -= s_wpos
																if t0 >u s_bytes then
																	t0 = s_bytes
																end
																a0 = mem64[s_st + AudioStream.ring_buf]
																a0 += s_wpos
																a1 = s_pcm
																a2 = t0
																s_pcm += t0
																s_wpos += t0
																s_bytes -= t0
																t1 = mem64[s_st + AudioStream.ring_bytes]
																if s_wpos >=u t1 then
																	s_wpos = 0
																end
																invoke _copy_bytes
																if s_bytes ~= 0 then
																	a0 = mem64[s_st + AudioStream.ring_buf]
																	a1 = s_pcm
																	a2 = s_bytes
																	s_wpos = s_bytes
																	invoke _copy_bytes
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
																							frame save rbx, r12, r13, r14, outargs 48, locals(wfx: u8[40], hwo: u64), align 16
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
																								cmp r13d, PA_CHANNELS_MAX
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
																								mov ecx, _WAVE_FORMAT_PCM
																								mov edx, 16
																								jmp .wop_wfx_common
																							.wop_wfx_flt:
																								mov ecx, _WAVE_FORMAT_FLT
																								mov edx, 32
																							.wop_wfx_common:
																								mov [rsp + frame.wfx + 2], r13w
																								mov eax, [r12 + AudioConfig.sample_rate]
																								mov [rsp + frame.wfx + 4], eax
																								imul eax, r14d
																								mov [rsp + frame.wfx + 8], eax
																								mov [rsp + frame.wfx + 12], r14w
																								mov [rsp + frame.wfx + 14], dx
																								cmp r13d, 2
																								ja .wop_wfx_ext
																								mov [rsp + frame.wfx + 0], cx
																								mov word [rsp + frame.wfx + 16], 0
																								jmp .wop_wfx_open
																							.wop_wfx_ext:
																								mov word [rsp + frame.wfx + 0], _WAVE_FORMAT_EXTENSIBLE
																								mov word [rsp + frame.wfx + 16], 22
																								mov [rsp + frame.wfx + 18], dx
																								xor eax, eax
																								cmp r13d, 4
																								je .wop_m4
																								cmp r13d, 6
																								je .wop_m6
																								cmp r13d, 8
																								je .wop_m8
																								cmp r13d, 10
																								je .wop_m10
																								cmp r13d, 12
																								je .wop_m12
																								jmp .wop_mset
																							.wop_m4:
																								mov eax, 0x0033
																								jmp .wop_mset
																							.wop_m6:
																								mov eax, 0x003F
																								jmp .wop_mset
																							.wop_m8:
																								mov eax, 0x063F
																								jmp .wop_mset
																							.wop_m10:
																								mov eax, 0x2D03F
																								jmp .wop_mset
																							.wop_m12:
																								mov eax, 0x2D63F
																							.wop_mset:
																								mov [rsp + frame.wfx + 20], eax
																								mov [rsp + frame.wfx + 24], ecx
																								mov dword [rsp + frame.wfx + 28], 0x00100000
																								mov rax, _KSDATA_SUBFMT_HI
																								mov [rsp + frame.wfx + 32], rax
																							.wop_wfx_open:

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
																								mov r11, rdx
																								sub r11, r8
																								cmp r11, r10
																								jbe .wrf_c1_ready
																								mov r11, r10
																							.wrf_c1_ready:
																								sub r10, r11
																								lea rdx, [rcx + r8]
																								add r8, r11
																								cmp r8, [rbx + AudioStream.ring_bytes]
																								jb .wrf_c1_q
																								xor r8d, r8d
																							.wrf_c1_q:
																								cmp r11, 8
																								jb .wrf_c1_b
																								mov rax, [rdx]
																								mov [r9], rax
																								add rdx, 8
																								add r9, 8
																								sub r11, 8
																								jmp .wrf_c1_q
																							.wrf_c1_b:
																								test r11, r11
																								jz .wrf_c2
																								mov al, [rdx]
																								mov [r9], al
																								inc rdx
																								inc r9
																								dec r11
																								jmp .wrf_c1_b
																							.wrf_c2:
																								test r10, r10
																								jz .wrf_copied
																								mov r8, r10
																								mov rdx, rcx
																							.wrf_c2_q:
																								cmp r10, 8
																								jb .wrf_c2_b
																								mov rax, [rdx]
																								mov [r9], rax
																								add rdx, 8
																								add r9, 8
																								sub r10, 8
																								jmp .wrf_c2_q
																							.wrf_c2_b:
																								test r10, r10
																								jz .wrf_copied
																								mov al, [rdx]
																								mov [r9], al
																								inc rdx
																								inc r9
																								dec r10
																								jmp .wrf_c2_b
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
																								mov r11, rdx
																								sub r11, r8
																								cmp r11, r10
																								jbe .wwf_c1_ready
																								mov r11, r10
																							.wwf_c1_ready:
																								sub r10, r11
																								lea rdx, [rcx + r8]
																								add r8, r11
																								cmp r8, [rbx + AudioStream.ring_bytes]
																								jb .wwf_c1_q
																								xor r8d, r8d
																							.wwf_c1_q:
																								cmp r11, 8
																								jb .wwf_c1_b
																								mov rax, [r9]
																								mov [rdx], rax
																								add r9, 8
																								add rdx, 8
																								sub r11, 8
																								jmp .wwf_c1_q
																							.wwf_c1_b:
																								test r11, r11
																								jz .wwf_c2
																								mov al, [r9]
																								mov [rdx], al
																								inc r9
																								inc rdx
																								dec r11
																								jmp .wwf_c1_b
																							.wwf_c2:
																								test r10, r10
																								jz .wwf_copied
																								mov r8, r10
																								mov rdx, rcx
																							.wwf_c2_q:
																								cmp r10, 8
																								jb .wwf_c2_b
																								mov rax, [r9]
																								mov [rdx], rax
																								add r9, 8
																								add rdx, 8
																								sub r10, 8
																								jmp .wwf_c2_q
																							.wwf_c2_b:
																								test r10, r10
																								jz .wwf_copied
																								mov al, [r9]
																								mov [rdx], al
																								inc r9
																								inc rdx
																								dec r10
																								jmp .wwf_c2_b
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
																							frame save x29, x30, x19, x20, x21, x22, locals(wfx: u8[40], hwo: u64), align 16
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
																								cmp w21, PA_CHANNELS_MAX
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
																								strh w21, [x7, 2]
																								ldr w5, [x20, AudioConfig.sample_rate]
																								str w5, [x7, 4]
																								mul w6, w5, w22
																								str w6, [x7, 8]
																								strh w22, [x7, 12]
																								strh w4, [x7, 14]
																								cmp w21, 2
																								b.hi .aop_wfx_ext
																								strh w3, [x7, 0]
																								strh wzr, [x7, 16]
																								b .aop_wfx_open
																							.aop_wfx_ext:
																								movi w8, _WAVE_FORMAT_EXTENSIBLE
																								strh w8, [x7, 0]
																								mov w8, 22
																								strh w8, [x7, 16]
																								strh w4, [x7, 18]
																								mov w8, 0
																								cmp w21, 4
																								b.eq .aop_m4
																								cmp w21, 6
																								b.eq .aop_m6
																								cmp w21, 8
																								b.eq .aop_m8
																								cmp w21, 10
																								b.eq .aop_m10
																								cmp w21, 12
																								b.eq .aop_m12
																								b .aop_mset
																							.aop_m4:
																								mov w8, 0x0033
																								b .aop_mset
																							.aop_m6:
																								mov w8, 0x003F
																								b .aop_mset
																							.aop_m8:
																								mov w8, 0x063F
																								b .aop_mset
																							.aop_m10:
																								movi w8, 0x2D03F
																								b .aop_mset
																							.aop_m12:
																								movi w8, 0x2D63F
																							.aop_mset:
																								str w8, [x7, 20]
																								str w3, [x7, 24]
																								movi w8, 0x00100000
																								str w8, [x7, 28]
																								movi x8, _KSDATA_SUBFMT_HI
																								str x8, [x7, 32]
																							.aop_wfx_open:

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
																								sub x8, x4, x5
																								cmp x8, x7
																								b.ls .arf_c1_ready
																								mov x8, x7
																							.arf_c1_ready:
																								sub x7, x7, x8
																								add x10, x3, x5
																								add x5, x5, x8
																								cmp x5, x4
																								b.lo .arf_c1_q
																								mov x5, 0
																							.arf_c1_q:
																								cmp x8, 8
																								b.lo .arf_c1_b
																								ldr x9, [x10], 8
																								str x9, [x6], 8
																								sub x8, x8, 8
																								b .arf_c1_q
																							.arf_c1_b:
																								cbz x8, .arf_c2
																								ldrb w9, [x10], 1
																								strb w9, [x6], 1
																								sub x8, x8, 1
																								b .arf_c1_b
																							.arf_c2:
																								cbz x7, .arf_copied
																								mov x5, x7
																								mov x10, x3
																							.arf_c2_q:
																								cmp x7, 8
																								b.lo .arf_c2_b
																								ldr x9, [x10], 8
																								str x9, [x6], 8
																								sub x7, x7, 8
																								b .arf_c2_q
																							.arf_c2_b:
																								cbz x7, .arf_copied
																								ldrb w9, [x10], 1
																								strb w9, [x6], 1
																								sub x7, x7, 1
																								b .arf_c2_b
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
																								sub x8, x4, x5
																								cmp x8, x7
																								b.ls .awf_c1_ready
																								mov x8, x7
																							.awf_c1_ready:
																								sub x7, x7, x8
																								add x10, x3, x5
																								add x5, x5, x8
																								cmp x5, x4
																								b.lo .awf_c1_q
																								mov x5, 0
																							.awf_c1_q:
																								cmp x8, 8
																								b.lo .awf_c1_b
																								ldr x9, [x6], 8
																								str x9, [x10], 8
																								sub x8, x8, 8
																								b .awf_c1_q
																							.awf_c1_b:
																								cbz x8, .awf_c2
																								ldrb w9, [x6], 1
																								strb w9, [x10], 1
																								sub x8, x8, 1
																								b .awf_c1_b
																							.awf_c2:
																								cbz x7, .awf_copied
																								mov x5, x7
																								mov x10, x3
																							.awf_c2_q:
																								cmp x7, 8
																								b.lo .awf_c2_b
																								ldr x9, [x6], 8
																								str x9, [x10], 8
																								sub x7, x7, 8
																								b .awf_c2_q
																							.awf_c2_b:
																								cbz x7, .awf_copied
																								ldrb w9, [x6], 1
																								strb w9, [x10], 1
																								sub x7, x7, 1
																								b .awf_c2_b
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

																				if_abi none
																				else
																					contract _cb_aq_set_prop
																						callback
																							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																							outputs   abi.ret0
																							clobbers  abi.volatile, abi.lr, flags
																							stack_max 0
																							stack_net 0
																						end
																					end
