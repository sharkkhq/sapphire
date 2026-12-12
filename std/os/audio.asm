// std/os/audio.asm — Layer 2: Unified Cross-OS PCM Audio Output Facade
// Targets: sysv_x64, aapcs64, darwin_a64, win64_x64, win64_a64
// Zero hidden mutable globals; 0 bytes emitted on import; pin-safe; all public APIs <= 4 GP args.
// Regions:
//   linux:  rodata, text
//   darwin: text
//   win64:  text, iat, idt, rdata

module_version 1, 0, 0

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

_STATE_OPEN      = 1
_STATE_PAUSED    = 2
_STATE_RING_ONLY = 4

// Linux ALSA PCM ioctl numbers
_SNDRV_PCM_IOCTL_PREPARE = 0x4140
_SNDRV_PCM_IOCTL_DROP    = 0x4143
_SNDRV_PCM_IOCTL_PAUSE   = 0x40044145

// Win32 winmm constants
_WAVE_MAPPER     = 0xFFFFFFFF
_WAVE_FORMAT_PCM = 1
_WAVE_FORMAT_FLT = 3
_WAVEHDR_SIZE    = 48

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

struct AudioStream, layout=c
	ring_buf:        ptr
	ring_bytes:      usize
	read_pos:        usize
	write_pos:       usize
	buffered_frames: u32
	cap_frames:      u32
	sample_rate:     u32
	frame_bytes:     u32
	channels:        u16
	format:          u16
	state:           u32
	backend_handle:  i64
	procs:           ptr
	win_hdr_buf:     u8[64]
end

assert AudioStream.SIZE == 136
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
assert AudioStream.win_hdr_buf == 72

// ============================================================================
// Public Contracts (Unified Across All 5 ABI Profiles)
// ============================================================================

if_abi none
else
	// hydro: function open(stream: *AudioStream, cfg: *const AudioConfig): i64
	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function write_frames(stream: *AudioStream, pcm_ptr: *const u8, frame_count: u32): i64
	contract write_frames
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function writable_frames(stream: *const AudioStream): u32
	contract writable_frames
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
		stack_max 128
		stack_net 0
	end

	// hydro: function close(stream: *AudioStream): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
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
						stack_max 64
						stack_net 0
					end

					contract _backend_write
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 64
						stack_net 0
					end

					contract _backend_pause
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 64
						stack_net 0
					end

					contract _backend_close
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 64
						stack_net 0
					end

					region text, align=16

					// OS-specific backend hooks (Linux ALSA / Darwin AudioProcs)
					if_abi darwin
						_backend_open:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
								let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								let s_st @ abi.s0, s_cfg @ abi.s1, s_ctx @ abi.s2

								frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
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
								let s_frames @ abi.s0

								frame save abi.lr, abi.s0, align 16
									s_frames = a2
									t0 = mem64[a0 + AudioStream.procs]
									if t0 ~= 0 then
										t1 = mem64[t0 + AudioProcs.write]
										if t1 ~= 0 then
											a0 = mem64[t0 + AudioProcs.user_ctx]
											invoke_ind @t1 // advise:contract _cb_write
											goto .dbw_done
										end
									end
									r0 = s_frames
									.dbw_done:
								end
								ret
							end

						_backend_pause:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1
								let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

								frame save abi.lr, align 16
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
								let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

								frame save abi.lr, align 16
									t0 = mem64[a0 + AudioStream.procs]
									if t0 ~= 0 then
										t1 = mem64[t0 + AudioProcs.close]
										if t1 ~= 0 then
											a0 = mem64[t0 + AudioProcs.user_ctx]
											invoke_ind @t1 // advise:contract _cb_close
										end
									end
									r0 = OK
								end
								ret
							end

					else
						// Linux: CTX_RING_ONLY -> headless ring; >1 -> AudioProcs; 0 -> ALSA /dev/snd/pcmC0D0p
						_backend_open:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
								let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								let s_st @ abi.s0, s_cfg @ abi.s1, s_ctx @ abi.s2

								frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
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
									mem64[s_st + AudioStream.backend_handle] = r0
									a0 := r0
									movi @a1, _SNDRV_PCM_IOCTL_PREPARE
									a2 = 0
									sys_trap sys.SYS_IOCTL
									t0 = _STATE_OPEN
									mem32[s_st + AudioStream.state] = t0
									r0 = OK
									.lbo_done:
								end
								ret
							end

						_backend_write:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
								let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								let s_frames @ abi.s0

								frame save abi.lr, abi.s0, align 16
									s_frames = a2
									t0 = mem64[a0 + AudioStream.procs]
									if t0 ~= 0 then
										t1 = mem64[t0 + AudioProcs.write]
										if t1 ~= 0 then
											a0 = mem64[t0 + AudioProcs.user_ctx]
											invoke_ind @t1 // advise:contract _cb_write
											goto .lbw_done
										end
										r0 = s_frames
										goto .lbw_done
									end
									t0 = mem64[a0 + AudioStream.backend_handle]
									if t0 >=s 0 then
										a0 = t0
										a2 = a3
										sys_trap sys.SYS_WRITE
										if r0 <s 0 then
											r0 = ERR_IO
											goto .lbw_done
										end
									end
									r0 = s_frames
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
					end

					// writable_frames(stream: *const AudioStream) -> u32
					writable_frames:
						do
							let st @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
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
							t0 = mem32[st + AudioStream.cap_frames]
							t1 = mem32[st + AudioStream.buffered_frames]
							if t1 >=u t0 then
								r0 = 0
							else
								t0 -= t1
								r0:32 := t0:32
							end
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

					// write_frames(stream: *AudioStream, pcm_ptr: *const u8, frame_count: u32) -> i64
					write_frames:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let s_st @ abi.s0, s_pcm @ abi.s1, s_frames @ abi.s2
							let s_bytes @ abi.s3, s_wpos @ abi.s4

							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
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
								if s_frames == 0 then
									r0 = 0
									goto .wf_done
								end
								if s_pcm == 0 then
									goto .wf_invalid
								end

								t0 = mem32[s_st + AudioStream.cap_frames]
								t1 = mem32[s_st + AudioStream.buffered_frames]
								if t1 >=u t0 then
									r0 = 0
									goto .wf_done
								end
								t0 -= t1
								if s_frames >u t0 then
									s_frames = t0
								end

								t0 = mem32[s_st + AudioStream.frame_bytes]
								s_bytes = s_frames
								s_bytes *= t0

								s_wpos = mem64[s_st + AudioStream.write_pos]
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
								t0 = mem32[s_st + AudioStream.buffered_frames]
								t0 += s_frames
								mem32[s_st + AudioStream.buffered_frames] = t0

								t0 = mem32[s_st + AudioStream.state]
								t1 = t0
								t1 &= _STATE_PAUSED | _STATE_RING_ONLY
								if t1 ~= 0 then
									r0 = s_frames
									goto .wf_done
								end

								a0 = s_st
								a1 = s_pcm
								a2 = s_frames
								a3 = s_bytes
								invoke _backend_write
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

								a0 = s_st
								a1 = 0
								if s_paused ~= 0 then
									a1 = 1
								end
								invoke _backend_pause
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

								a0 = s_st
								invoke _backend_close

								t0 = 0
								mem32[s_st + AudioStream.state] = t0
								mem32[s_st + AudioStream.buffered_frames] = t0
								mem64[s_st + AudioStream.read_pos] = t0
								mem64[s_st + AudioStream.write_pos] = t0
								mem64[s_st + AudioStream.procs] = t0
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
				// Windows winmm.dll Implementation (win64_x64 & win64_a64)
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

												region text, align=16

												if_arch x86_64
													// writable_frames(rcx=stream) -> eax=u32
													writable_frames:
														xor eax, eax
														test rcx, rcx
														jz .wf_x64_ret
														mov edx, [rcx + AudioStream.state]
														test edx, _STATE_OPEN
														jz .wf_x64_ret
														mov eax, [rcx + AudioStream.cap_frames]
														mov edx, [rcx + AudioStream.buffered_frames]
														cmp edx, eax
														jae .wf_x64_zero
														sub eax, edx
														ret
													.wf_x64_zero:
														xor eax, eax
													.wf_x64_ret:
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

														// write_frames(rcx=stream, rdx=pcm_ptr, r8d=frame_count) -> rax=frames / negative err
													write_frames:
														frame save rbx, r12, r13, r14, outargs 32, align 16
															mov rbx, rcx
															mov r12, rdx
															mov r13d, r8d
															test rbx, rbx
															jz .wwf_inv
															mov eax, [rbx + AudioStream.state]
															test eax, _STATE_OPEN
															jz .wwf_inv
															test r13d, r13d
															jz .wwf_zero
															test r12, r12
															jz .wwf_inv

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
															add [rbx + AudioStream.buffered_frames], r13d

															mov eax, [rbx + AudioStream.state]
															test eax, _STATE_PAUSED | _STATE_RING_ONLY
															jnz .wwf_ret_frames

															mov rcx, [rbx + AudioStream.backend_handle]
															test rcx, rcx
															jz .wwf_ret_frames

															lea rdx, [rbx + AudioStream.win_hdr_buf]
															mov [rdx + 0], r12
															mov [rdx + 8], r14d
															mov dword [rdx + 12], 0
															mov qword [rdx + 16], 0
															mov dword [rdx + 24], 0
															mov dword [rdx + 28], 0
															mov qword [rdx + 32], 0
															mov qword [rdx + 40], 0
															mov r8d, _WAVEHDR_SIZE
															call [iat_waveOutPrepareHeader] // advise:contract iat_waveOutPrepareHeader
															test eax, eax
															jnz .wwf_io_err

															mov rcx, [rbx + AudioStream.backend_handle]
															lea rdx, [rbx + AudioStream.win_hdr_buf]
															mov r8d, _WAVEHDR_SIZE
															call [iat_waveOutWrite] // advise:contract iat_waveOutWrite
															test eax, eax
															jnz .wwf_io_err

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
															mov rcx, [rbx + AudioStream.backend_handle]
															test rcx, rcx
															jz .wpa_ok
															call [iat_waveOutPause] // advise:contract iat_waveOutPause
															jmp .wpa_ok
														.wpa_resume:
															and eax, ~_STATE_PAUSED
															mov [rbx + AudioStream.state], eax
															mov rcx, [rbx + AudioStream.backend_handle]
															test rcx, rcx
															jz .wpa_ok
															call [iat_waveOutRestart] // advise:contract iat_waveOutRestart
														.wpa_ok:
															xor eax, eax
															jmp .wpa_done
														.wpa_inv:
															mov rax, ERR_INVALID
														.wpa_done:
														end
														ret

														// close(rcx=stream) -> rax=OK (idempotent)
													close:
														frame save rbx, outargs 32, align 16
															mov rbx, rcx
															test rbx, rbx
															jz .wcl_ok
															mov eax, [rbx + AudioStream.state]
															test eax, _STATE_OPEN
															jz .wcl_ok
															mov rcx, [rbx + AudioStream.backend_handle]
															test rcx, rcx
															jz .wcl_clear
															call [iat_waveOutReset] // advise:contract iat_waveOutReset
															mov rcx, [rbx + AudioStream.backend_handle]
															call [iat_waveOutClose] // advise:contract iat_waveOutClose
														.wcl_clear:
															mov dword [rbx + AudioStream.state], 0
															mov dword [rbx + AudioStream.buffered_frames], 0
															mov qword [rbx + AudioStream.read_pos], 0
															mov qword [rbx + AudioStream.write_pos], 0
															mov qword [rbx + AudioStream.backend_handle], 0
														.wcl_ok:
															xor eax, eax
														end
														ret

													elseif_arch aarch64
														// writable_frames(x0=stream) -> w0=u32
													writable_frames:
														cbz x0, .wf_a64_zero
														ldr w1, [x0, AudioStream.state]
														tst w1, _STATE_OPEN
														b.eq .wf_a64_zero
														ldr w1, [x0, AudioStream.cap_frames]
														ldr w2, [x0, AudioStream.buffered_frames]
														cmp w2, w1
														b.hs .wf_a64_zero
														sub w0, w1, w2
														ret
													.wf_a64_zero:
														mov w0, 0
														ret

														// open(x0=stream, x1=cfg) -> x0=OK / negative err
													open:
														frame save x29, x30, x19, x20, x21, x22, locals(wfx: u8[24], hwo: u64), align 16
															mov x19, x0
															mov x20, x1
															cbz x19, .aop_inv
															cbz x20, .aop_inv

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
															call [iat_waveOutOpen] using x8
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

														// write_frames(x0=stream, x1=pcm_ptr, w2=frame_count) -> x0=frames / negative err
													write_frames:
														frame save x29, x30, x19, x20, x21, x22, align 16
															mov x19, x0
															mov x20, x1
															mov w21, w2
															cbz x19, .awf_inv
															ldr w3, [x19, AudioStream.state]
															tst w3, _STATE_OPEN
															b.eq .awf_inv
															cbz w21, .awf_zero
															cbz x20, .awf_inv

															ldr w3, [x19, AudioStream.cap_frames]
															ldr w4, [x19, AudioStream.buffered_frames]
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
															ldr w3, [x19, AudioStream.buffered_frames]
															add w3, w3, w21
															str w3, [x19, AudioStream.buffered_frames]

															ldr w3, [x19, AudioStream.state]
															tst w3, _STATE_PAUSED | _STATE_RING_ONLY
															b.ne .awf_ret_frames

															ldr x0, [x19, AudioStream.backend_handle]
															cbz x0, .awf_ret_frames

															add x1, x19, AudioStream.win_hdr_buf
															str x20, [x1, 0]
															str w22, [x1, 8]
															str wzr, [x1, 12]
															str xzr, [x1, 16]
															str wzr, [x1, 24]
															str wzr, [x1, 28]
															str xzr, [x1, 32]
															str xzr, [x1, 40]
															mov w2, _WAVEHDR_SIZE
															call [iat_waveOutPrepareHeader] using x8
															cbnz w0, .awf_io_err

															ldr x0, [x19, AudioStream.backend_handle]
															add x1, x19, AudioStream.win_hdr_buf
															mov w2, _WAVEHDR_SIZE
															call [iat_waveOutWrite] using x8
															cbnz w0, .awf_io_err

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
															ldr x0, [x19, AudioStream.backend_handle]
															cbz x0, .apa_ok
															call [iat_waveOutPause] using x8
															b .apa_ok
														.apa_resume:
															bic w2, w2, _STATE_PAUSED
															str w2, [x19, AudioStream.state]
															ldr x0, [x19, AudioStream.backend_handle]
															cbz x0, .apa_ok
															call [iat_waveOutRestart] using x8
														.apa_ok:
															mov x0, OK
															b .apa_done
														.apa_inv:
															mov x0, ERR_INVALID
														.apa_done:
														end
														ret

														// close(x0=stream) -> x0=OK (idempotent)
													close:
														frame save x29, x30, x19, align 16
															mov x19, x0
															cbz x19, .acl_ok
															ldr w2, [x19, AudioStream.state]
															tst w2, _STATE_OPEN
															b.eq .acl_ok
															ldr x0, [x19, AudioStream.backend_handle]
															cbz x0, .acl_clear
															call [iat_waveOutReset] using x8
															ldr x0, [x19, AudioStream.backend_handle]
															call [iat_waveOutClose] using x8
														.acl_clear:
															str wzr, [x19, AudioStream.state]
															str wzr, [x19, AudioStream.buffered_frames]
															str xzr, [x19, AudioStream.read_pos]
															str xzr, [x19, AudioStream.write_pos]
															str xzr, [x19, AudioStream.backend_handle]
														.acl_ok:
															mov x0, OK
														end
														ret
												end

												end

												dll_import winmm, "winmm.dll"
													waveOutOpen
													waveOutPrepareHeader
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
