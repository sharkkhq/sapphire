// tests/test_whismur_commands.asm — Dual-arch runtime test for std/audio/whismur_commands.hydro
// Builds as a freestanding Linux ELF64 (sysv_x64 or aapcs64). Exit code 0 = pass, nonzero = failing case.

import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/ds/spsc.hydro" as spsc
import "std/audio/types.asm" as at
import "std/audio/pcm.hydro" as pcm
import "std/audio/mixer.hydro" as mx
import "std/audio/whismur_commands.hydro" as whm

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_cb_stub:
	do
		ret
	end

_fail:
	do
		sys_trap sys.SYS_EXIT
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let q_s @ abi.s0, mx_p @ abi.s1, comps_p @ abi.s2, handle_s @ abi.s3, voice_s @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mcfg: at.MixerConfig, mixer: at.Mixer, pdesc: at.PlayPcmDesc, sdesc: at.PlayStreamDesc, cdesc: whm.PlayCallbackDesc, vcmd: whm.VoiceCommand, bcmd: whm.BusCommand, cmd: whm.Command, comp: whm.Completion, meter: at.MeterResult), align 16
			addr.near @q_s, queue
			addr_stack @mx_p, frame.mixer
			addr.near @comps_p, comp_buf

			// ---- Block A: mixer setup + test vectors ----
			t0 = 48000
			mem32[stack + frame.mcfg + at.MixerConfig.sample_rate] = t0:32
			t0 = 2
			mem32[stack + frame.mcfg + at.MixerConfig.channels] = t0:32
			t0 = 8
			mem32[stack + frame.mcfg + at.MixerConfig.voice_cap] = t0:32
			t0 = 4
			mem32[stack + frame.mcfg + at.MixerConfig.bus_cap] = t0:32
			addr.near @t0, mixer_voices
			mem64[stack + frame.mcfg + at.MixerConfig.voices] = t0
			addr.near @t0, mixer_buses
			mem64[stack + frame.mcfg + at.MixerConfig.buses] = t0
			addr.near @t0, mixer_work
			mem64[stack + frame.mcfg + at.MixerConfig.work_buf] = t0
			t0 = 256
			mem64[stack + frame.mcfg + at.MixerConfig.work_floats] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			if res ~= at.Status.OK then
				a0 = 10
				invoke _fail
			end

			// 16 mono f32 frames of +1.0
			addr.near @t0, pcm_data
			t1 = 0
			while t1 <u 16 do
				movi @a0, 0x3F800000
				mem32[t0 + t1 * 4] = a0:32
				t1 += 1
			end
			// stereo channel gains 0.25, 0.5
			addr.near @t0, channel_gains
			movi @a0, 0x3E800000
			mem32[t0 + 0] = a0:32
			movi @a0, 0x3F000000
			mem32[t0 + 4] = a0:32

			// Stub decoder + ops for play_stream
			addr.near @t0, decoder_ops
			addr.near @t1, _cb_stub
			mem64[t0 + at.DecoderOps.read_f32] = t1
			addr.near @t1, decoder
			addr.near @a0, decoder_ops
			mem64[t1 + at.AudioDecoder.ops] = a0
			movi @a0, 48000
			mem32[t1 + at.AudioDecoder.info + at.StreamInfo.format + at.AudioFormat.sample_rate] = a0:32
			movi @a0, 1
			mem32[t1 + at.AudioDecoder.info + at.StreamInfo.format + at.AudioFormat.channels] = a0:32
			movi @a0, 64
			mem64[t1 + at.AudioDecoder.info + at.StreamInfo.total_frames] = a0

			// ---- Block B: init validation, default drain, alignment ----
			addr.near @a1, ring
			a0 = 0
			a2 = 8
			a3 = 4
			invoke whm.init
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 20
				invoke _fail
			end
			a0 = q_s
			a1 = 0
			a2 = 8
			a3 = 4
			invoke whm.init
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 21
				invoke _fail
			end
			a0 = q_s
			addr.near @a1, ring
			a2 = 3
			a3 = 4
			invoke whm.init
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 22
				invoke _fail
			end
			a0 = q_s
			addr.near @a1, ring
			a2 = 0
			a3 = 4
			invoke whm.init
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 23
				invoke _fail
			end
			// Misaligned Queue pointer -> spsc.init rejects -> INVALID
			addr.near @t0, queue_bad
			t0 += 8
			a0 = t0
			addr.near @a1, ring
			a2 = 8
			a3 = 4
			invoke whm.init
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 24
				invoke _fail
			end
			// max_drain == 0 uses the queue capacity
			a0 = q_s
			addr.near @a1, ring
			a2 = 8
			a3 = 0
			invoke whm.init
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 25
				invoke _fail
			end
			t0:32 = mem32[q_s + whm.Queue.max_drain]
			t1 = 8
			if t0:32 ~= t1:32 then
				a0 = 26
				invoke _fail
			end
			// Bounded drain = 2 for subsequent tests
			a0 = q_s
			addr.near @a1, ring
			a2 = 8
			a3 = 2
			invoke whm.init
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 27
				invoke _fail
			end
			t0:32 = mem32[q_s + whm.Queue.max_drain]
			t1 = 2
			if t0:32 ~= t1:32 then
				a0 = 28
				invoke _fail
			end

			// ---- Block C: null arguments & completion null helpers ----
			addr_stack @a1, frame.pdesc
			addr_stack @a2, frame.comp
			a0 = 0
			invoke whm.submit_play_pcm
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 30
				invoke _fail
			end
			a0 = q_s
			a1 = 0
			addr_stack @a2, frame.comp
			invoke whm.submit_play_pcm
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 31
				invoke _fail
			end
			a0 = q_s
			addr_stack @a1, frame.pdesc
			a2 = 0
			invoke whm.submit_play_pcm
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 32
				invoke _fail
			end
			a0 = q_s
			a1 = 0
			addr_stack @a2, frame.comp
			invoke whm.submit
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 33
				invoke _fail
			end
			t0 = whm.CommandOp.PLAY_PCM
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = 0
			invoke whm.submit_voice
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 34
				invoke _fail
			end
			a0 = q_s
			addr_stack @a1, frame.vcmd
			addr_stack @a2, frame.comp
			invoke whm.submit_voice
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 35
				invoke _fail
			end
			t0 = whm.CommandOp.STOP_VOICE
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			a0 = q_s
			addr_stack @a1, frame.bcmd
			addr_stack @a2, frame.comp
			invoke whm.submit_bus
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 36
				invoke _fail
			end
			a0 = 0
			a1 = mx_p
			invoke whm.drain
			if res ~= 0 then
				a0 = 37
				invoke _fail
			end
			a0 = q_s
			a1 = 0
			invoke whm.drain
			if res ~= 0 then
				a0 = 38
				invoke _fail
			end
			a0 = 0
			invoke whm.completion_reset
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 39
				invoke _fail
			end
			a0 = 0
			invoke whm.completion_ready
			if res ~= 0 then
				a0 = 40
				invoke _fail
			end
			a0 = 0
			invoke whm.completion_status
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 41
				invoke _fail
			end
			a0 = 0
			invoke whm.completion_result
			if res ~= 0 then
				a0 = 42
				invoke _fail
			end

			// ---- Block D: stale DONE reset by submit + null mixer preserves command ----
			// Pre-mark comp0 DONE to prove submit resets it to PENDING.
			t0 = whm.CompletionState.DONE
			mem32[comps_p + whm.Completion.state] = t0:32
			// FLAGS_MASTER limiter=0 dither=1
			t0 = whm.CommandOp.FLAGS_MASTER
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 0
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			t0 = 1
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 50
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_ready
			if res ~= 0 then
				a0 = 51
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.BUSY
			if res ~= t0 then
				a0 = 52
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_result
			if res ~= 0 then
				a0 = 53
				invoke _fail
			end
			// drain with null mixer must not consume
			a0 = q_s
			a1 = 0
			invoke whm.drain
			if res ~= 0 then
				a0 = 54
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_ready
			if res ~= 0 then
				a0 = 55
				invoke _fail
			end
			// now drain with real mixer
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			if res ~= 1 then
				a0 = 56
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_ready
			if res ~= 1 then
				a0 = 57
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 58
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_result
			if res ~= 0 then
				a0 = 59
				invoke _fail
			end
			t0:32 = mem32[mx_p + at.Mixer.limiter_on]
			if t0:32 ~= 0 then
				a0 = 60
				invoke _fail
			end
			t0:32 = mem32[mx_p + at.Mixer.dither_on]
			t1 = 1
			if t0:32 ~= t1:32 then
				a0 = 61
				invoke _fail
			end

			// ---- Block E: bounded drain (max_drain=2) across 3 commands ----
			// 1) CONFIGURE_BUS bus 1 parent 0 gain 1.0
			t0 = whm.CommandOp.CONFIGURE_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 1
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			t0 = 0
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			movi @t0, 0x3F800000
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 62
				invoke _fail
			end
			// 2) GAIN_BUS bus 1 gain 0.5 ramp 0
			t0 = whm.CommandOp.GAIN_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 1
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			movi @t0, 0x3F000000
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			t0 = 0
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			t0 = comps_p
			t0 += whm.Completion.SIZE
			a2 = t0
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 63
				invoke _fail
			end
			// 3) FLAGS_BUS bus 1 MUTED
			t0 = whm.CommandOp.FLAGS_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 1
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			t0 = at.BusFlags.MUTED
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			t0 = 0
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			t0 = comps_p
			t0 += whm.Completion.SIZE
			t0 += whm.Completion.SIZE
			a2 = t0
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 64
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_ready
			if res ~= 0 then
				a0 = 65
				invoke _fail
			end
			// first drain handles exactly 2
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0 = 2
			if res ~= t0 then
				a0 = 66
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_ready
			if res ~= 1 then
				a0 = 67
				invoke _fail
			end
			t0 = comps_p
			t0 += whm.Completion.SIZE
			a0 = t0
			invoke whm.completion_ready
			if res ~= 1 then
				a0 = 68
				invoke _fail
			end
			t0 = comps_p
			t0 += whm.Completion.SIZE
			t0 += whm.Completion.SIZE
			a0 = t0
			invoke whm.completion_ready
			if res ~= 0 then
				a0 = 69
				invoke _fail
			end
			// second drain handles the rest
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0 = 1
			if res ~= t0 then
				a0 = 70
				invoke _fail
			end
			t0 = comps_p
			t0 += whm.Completion.SIZE
			t0 += whm.Completion.SIZE
			a0 = t0
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 71
				invoke _fail
			end
			// Inspect bus 1: ACTIVE|MUTED, parent 0, gain/target 0.5
			t0 = mem64[mx_p + at.Mixer.buses]
			t1 = at.Bus.SIZE
			t0 += t1
			t1:32 = mem32[t0 + at.Bus.flags]
			t1 &= at.BusFlags.ACTIVE
			if t1 == 0 then
				a0 = 72
				invoke _fail
			end
			t1:32 = mem32[t0 + at.Bus.flags]
			t1 &= at.BusFlags.MUTED
			if t1 == 0 then
				a0 = 73
				invoke _fail
			end
			t1:32 = mem32[t0 + at.Bus.parent_bus]
			if t1 ~= 0 then
				a0 = 74
				invoke _fail
			end
			t1:32 = mem32[t0 + at.Bus.gain_f32]
			movi @a0, 0x3F000000
			if t1:32 ~= a0:32 then
				a0 = 75
				invoke _fail
			end

			// ---- Block F: full queue returns explicit BUSY; drain drains it ----
			addr.near @a0, queue2
			addr.near @a1, ring2
			a2 = 2
			a3 = 8
			invoke whm.init
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 76
				invoke _fail
			end
			t0 = whm.CommandOp.GAIN_MASTER
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 0
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			movi @t0, 0x3F000000
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			t0 = 0
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			addr.near @a0, queue2
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 77
				invoke _fail
			end
			addr.near @a0, queue2
			addr_stack @a1, frame.bcmd
			t0 = comps_p
			t0 += whm.Completion.SIZE
			a2 = t0
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 78
				invoke _fail
			end
			addr.near @a0, queue2
			addr_stack @a1, frame.bcmd
			t0 = comps_p
			t0 += whm.Completion.SIZE
			t0 += whm.Completion.SIZE
			a2 = t0
			t1 = whm.CompletionState.DONE
			mem32[a2 + whm.Completion.state] = t1:32
			invoke whm.submit_bus
			t0 = at.Status.BUSY
			if res ~= t0 then
				a0 = 79
				invoke _fail
			end
			a0 = comps_p
			a0 += 2 * whm.Completion.SIZE
			invoke whm.completion_ready
			if res == 0 then
				a0 = 150
				invoke _fail
			end
			addr.near @a0, queue2
			a1 = mx_p
			invoke whm.drain
			t0 = 2
			if res ~= t0 then
				a0 = 80
				invoke _fail
			end
			// empty after drain
			addr.near @a0, queue2
			a1 = mx_p
			invoke whm.drain
			if res ~= 0 then
				a0 = 81
				invoke _fail
			end
			t0:32 = mem32[mx_p + at.Mixer.master_gain_f32]
			movi @a0, 0x3F000000
			if t0:32 ~= a0:32 then
				a0 = 82
				invoke _fail
			end

			// ---- Block G: bus controls (flags clear, ramp gain, effect, meter, invalid) ----
			t0 = whm.CommandOp.FLAGS_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 1
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			t0 = 0
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 83
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			if res ~= 1 then
				a0 = 84
				invoke _fail
			end
			t0 = mem64[mx_p + at.Mixer.buses]
			t1 = at.Bus.SIZE
			t0 += t1
			t1:32 = mem32[t0 + at.Bus.flags]
			t1 &= at.BusFlags.MUTED
			if t1 ~= 0 then
				a0 = 85
				invoke _fail
			end
			// ramp gain to 0.75 over 4 frames
			t0 = whm.CommandOp.GAIN_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 1
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			movi @t0, 0x3F400000
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			t0 = 4
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 86
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			if res ~= 1 then
				a0 = 87
				invoke _fail
			end
			t0 = mem64[mx_p + at.Mixer.buses]
			t1 = at.Bus.SIZE
			t0 += t1
			t1:32 = mem32[t0 + at.Bus.target_gain_f32]
			movi @a0, 0x3F400000
			if t1:32 ~= a0:32 then
				a0 = 88
				invoke _fail
			end
			t1:32 = mem32[t0 + at.Bus.gain_ramp_rem]
			t1 &= 0xFFFF
			if t1 ~= 4 then
				a0 = 89
				invoke _fail
			end
			// EFFECT_BUS with fn/ctx
			t0 = whm.CommandOp.EFFECT_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 1
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			addr.near @t0, _cb_stub
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			addr.near @t0, channel_gains
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 89
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			if res ~= 1 then
				a0 = 90
				invoke _fail
			end
			t0 = mem64[mx_p + at.Mixer.buses]
			t1 = at.Bus.SIZE
			t0 += t1
			t1 = mem64[t0 + at.Bus.fx_ctx]
			addr.near @a0, channel_gains
			if t1 ~= a0 then
				a0 = 91
				invoke _fail
			end
			// METER_BUS
			t0 = whm.CommandOp.METER_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 1
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			addr_stack @t0, frame.meter
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 92
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 93
				invoke _fail
			end
			// invalid bus id 9 -> INVALID
			t0 = whm.CommandOp.GAIN_BUS
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 9
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			movi @t0, 0x3F000000
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			t0 = 0
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 94
				invoke _fail
			end

			// master gain + flags again via queue
			t0 = whm.CommandOp.GAIN_MASTER
			mem32[stack + frame.bcmd + whm.BusCommand.op] = t0:32
			t0 = 0
			mem32[stack + frame.bcmd + whm.BusCommand.bus_id] = t0:32
			movi @t0, 0x3F000000
			mem64[stack + frame.bcmd + whm.BusCommand.value0] = t0
			mem64[stack + frame.bcmd + whm.BusCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.bcmd
			a2 = comps_p
			invoke whm.submit_bus
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 95
				invoke _fail
			end
			t0:32 = mem32[mx_p + at.Mixer.master_gain_f32]
			movi @a0, 0x3F000000
			if t0:32 ~= a0:32 then
				a0 = 96
				invoke _fail
			end

			// ---- Block H: play_pcm + all voice controls ----
			addr.near @t0, pcm_data
			mem64[stack + frame.pdesc + at.PlayPcmDesc.data] = t0
			t0 = 16
			mem64[stack + frame.pdesc + at.PlayPcmDesc.frames] = t0
			t0 = 48000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.sample_rate] = t0:32
			t0 = 1
			mem32[stack + frame.pdesc + at.PlayPcmDesc.channels] = t0:32
			t0 = at.SampleFormat.F32
			mem32[stack + frame.pdesc + at.PlayPcmDesc.format] = t0:32
			t0 = 1
			mem32[stack + frame.pdesc + at.PlayPcmDesc.bus_id] = t0:32
			movi @t0, 0x3F800000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0:32
			t0 = 0
			mem32[stack + frame.pdesc + at.PlayPcmDesc.pan_f32] = t0:32
			movi @t0, 0x3F800000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.pitch_f32] = t0:32
			t0 = 0
			mem32[stack + frame.pdesc + at.PlayPcmDesc.loop_count] = t0:32
			mem64[stack + frame.pdesc + at.PlayPcmDesc.loop_start] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.loop_end] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.resampler] = t0
			a0 = q_s
			addr_stack @a1, frame.pdesc
			a2 = comps_p
			invoke whm.submit_play_pcm
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 100
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0 = 1
			if res ~= t0 then
				a0 = 101
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 102
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_result
			handle_s = res
			if handle_s == 0 then
				a0 = 103
				invoke _fail
			end
			a0 = mx_p
			a1 = handle_s
			invoke mx.voice_is_active
			if res == 0 then
				a0 = 104
				invoke _fail
			end
			// voice ptr = voices + (slot)*Voice.SIZE, slot = low32(handle)-1
			t0:32 = handle_s:32
			t0 -= 1
			t1 = at.Voice.SIZE
			t0 *= t1
			t1 = mem64[mx_p + at.Mixer.voices]
			voice_s = t1
			voice_s += t0
			t0:32 = mem32[voice_s + at.Voice.source_kind]
			t1 = at.VoiceSourceKind.PCM
			if t0:32 ~= t1:32 then
				a0 = 105
				invoke _fail
			end
			// PAUSE=1
			t0 = whm.CommandOp.PAUSE_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 1
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 106
				invoke _fail
			end
			t0:32 = mem32[voice_s + at.Voice.flags]
			t0 &= at.VoiceFlags.PAUSED
			if t0 == 0 then
				a0 = 107
				invoke _fail
			end
			// GAIN 0.25 ramp 0
			t0 = whm.CommandOp.GAIN_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			movi @t0, 0x3E800000
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			t0 = 0
			mem64[stack + frame.vcmd + whm.VoiceCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0:32 = mem32[voice_s + at.Voice.gain_f32]
			movi @a0, 0x3E800000
			if t0:32 ~= a0:32 then
				a0 = 108
				invoke _fail
			end
			// PAN 0 LINEAR
			t0 = whm.CommandOp.PAN_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 0
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			t0 = at.PanLaw.LINEAR
			mem64[stack + frame.vcmd + whm.VoiceCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0:32 = mem32[voice_s + at.Voice.pan_law]
			t1 = at.PanLaw.LINEAR
			if t0:32 ~= t1:32 then
				a0 = 109
				invoke _fail
			end
			// PITCH 2.0
			t0 = whm.CommandOp.PITCH_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			movi @t0, 0x40000000
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0:32 = mem32[voice_s + at.Voice.pitch_f32]
			movi @a0, 0x40000000
			if t0:32 ~= a0:32 then
				a0 = 110
				invoke _fail
			end
			// AUX bus 2 send 0.5
			t0 = whm.CommandOp.AUX_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 2
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			movi @t0, 0x3F000000
			mem64[stack + frame.vcmd + whm.VoiceCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0:32 = mem32[voice_s + at.Voice.aux_bus_id]
			t1 = 2
			if t0:32 ~= t1:32 then
				a0 = 111
				invoke _fail
			end
			t0:32 = mem32[voice_s + at.Voice.aux_send_f32]
			movi @a0, 0x3F000000
			if t0:32 ~= a0:32 then
				a0 = 112
				invoke _fail
			end
			// CHANNEL_GAINS ptr, flags=0
			t0 = whm.CommandOp.CHANNEL_GAINS_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			addr.near @t0, channel_gains
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			t0 = 0
			mem64[stack + frame.vcmd + whm.VoiceCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 113
				invoke _fail
			end
			t0 = mem64[voice_s + at.Voice.chan_gains]
			addr.near @a0, channel_gains
			if t0 ~= a0 then
				a0 = 114
				invoke _fail
			end
			// CHANNEL_GAINS flags != 0 -> explicit INVALID
			t0 = 1
			mem64[stack + frame.vcmd + whm.VoiceCommand.value1] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 115
				invoke _fail
			end
			// PRIORITY 7
			t0 = whm.CommandOp.PRIORITY_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 7
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0:32 = mem32[voice_s + at.Voice.priority]
			t1 = 7
			if t0:32 ~= t1:32 then
				a0 = 116
				invoke _fail
			end
			// DELAY 12
			t0 = whm.CommandOp.DELAY_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 12
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			t0:32 = mem32[voice_s + at.Voice.start_delay]
			t1 = 12
			if t0:32 ~= t1:32 then
				a0 = 117
				invoke _fail
			end
			// STOP fade 0
			t0 = whm.CommandOp.STOP_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 0
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 118
				invoke _fail
			end
			a0 = mx_p
			a1 = handle_s
			invoke mx.voice_is_active
			if res ~= 0 then
				a0 = 119
				invoke _fail
			end
			// stale STOP handle -> explicit INVALID
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 120
				invoke _fail
			end

			// ---- Block I: play_callback ----
			addr.near @t0, _cb_stub
			mem64[stack + frame.cdesc + whm.PlayCallbackDesc.cb_fn] = t0
			addr.near @t0, channel_gains
			mem64[stack + frame.cdesc + whm.PlayCallbackDesc.cb_ctx] = t0
			t0 = 1
			mem64[stack + frame.cdesc + whm.PlayCallbackDesc.bus_and_ch] = t0
			a0 = q_s
			addr_stack @a1, frame.cdesc
			a2 = comps_p
			invoke whm.submit_play_callback
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 121
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 122
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_result
			handle_s = res
			if handle_s == 0 then
				a0 = 123
				invoke _fail
			end
			t0:32 = handle_s:32
			t0 -= 1
			t1 = at.Voice.SIZE
			t0 *= t1
			t1 = mem64[mx_p + at.Mixer.voices]
			voice_s = t1
			voice_s += t0
			t0:32 = mem32[voice_s + at.Voice.source_kind]
			t1 = at.VoiceSourceKind.CALLBACK
			if t0:32 ~= t1:32 then
				a0 = 124
				invoke _fail
			end
			t0 = mem64[voice_s + at.Voice.src_ptr]
			addr.near @a0, _cb_stub
			if t0 ~= a0 then
				a0 = 125
				invoke _fail
			end
			// stop callback voice
			t0 = whm.CommandOp.STOP_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 0
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain

			// ---- Block J: play_stream ----
			addr.near @t0, decoder
			mem64[stack + frame.sdesc + at.PlayStreamDesc.decoder] = t0
			t0 = 0
			mem64[stack + frame.sdesc + at.PlayStreamDesc.resampler] = t0
			t0 = 1
			mem32[stack + frame.sdesc + at.PlayStreamDesc.bus_id] = t0:32
			movi @t0, 0x3F800000
			mem32[stack + frame.sdesc + at.PlayStreamDesc.gain_f32] = t0:32
			t0 = 0
			mem32[stack + frame.sdesc + at.PlayStreamDesc.pan_f32] = t0:32
			movi @t0, 0x3F800000
			mem32[stack + frame.sdesc + at.PlayStreamDesc.pitch_f32] = t0:32
			t0 = 0
			mem32[stack + frame.sdesc + at.PlayStreamDesc.loop_count] = t0:32
			a0 = q_s
			addr_stack @a1, frame.sdesc
			a2 = comps_p
			invoke whm.submit_play_stream
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 130
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 131
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_result
			handle_s = res
			if handle_s == 0 then
				a0 = 132
				invoke _fail
			end
			t0:32 = handle_s:32
			t0 -= 1
			t1 = at.Voice.SIZE
			t0 *= t1
			t1 = mem64[mx_p + at.Mixer.voices]
			voice_s = t1
			voice_s += t0
			t0:32 = mem32[voice_s + at.Voice.source_kind]
			t1 = at.VoiceSourceKind.DECODER
			if t0:32 ~= t1:32 then
				a0 = 133
				invoke _fail
			end
			// stop stream voice
			t0 = whm.CommandOp.STOP_VOICE
			mem32[stack + frame.vcmd + whm.VoiceCommand.op] = t0:32
			mem64[stack + frame.vcmd + whm.VoiceCommand.handle] = handle_s
			t0 = 0
			mem64[stack + frame.vcmd + whm.VoiceCommand.value0] = t0
			a0 = q_s
			addr_stack @a1, frame.vcmd
			a2 = comps_p
			invoke whm.submit_voice
			a0 = q_s
			a1 = mx_p
			invoke whm.drain

			// ---- Block K: explicit play errors + unknown opcode ----
			// play_pcm with null data -> INVALID, result 0
			t0 = 0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.data] = t0
			a0 = q_s
			addr_stack @a1, frame.pdesc
			a2 = comps_p
			invoke whm.submit_play_pcm
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 140
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_result
			if res ~= 0 then
				a0 = 141
				invoke _fail
			end
			// play_stream with null decoder -> INVALID
			t0 = 0
			mem64[stack + frame.sdesc + at.PlayStreamDesc.decoder] = t0
			a0 = q_s
			addr_stack @a1, frame.sdesc
			a2 = comps_p
			invoke whm.submit_play_stream
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 142
				invoke _fail
			end
			// play_callback with null cb_fn -> INVALID
			t0 = 0
			mem64[stack + frame.cdesc + whm.PlayCallbackDesc.cb_fn] = t0
			a0 = q_s
			addr_stack @a1, frame.cdesc
			a2 = comps_p
			invoke whm.submit_play_callback
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.INVALID
			if res ~= t0 then
				a0 = 143
				invoke _fail
			end
			// unknown opcode via generic submit -> UNSUPPORTED
			t0 = 0
			movi @t0, 0x7FFF
			mem32[stack + frame.cmd + whm.Command.op] = t0:32
			a0 = q_s
			addr_stack @a1, frame.cmd
			a2 = comps_p
			invoke whm.submit
			t0 = at.Status.OK
			if res ~= t0 then
				a0 = 144
				invoke _fail
			end
			a0 = q_s
			a1 = mx_p
			invoke whm.drain
			a0 = comps_p
			invoke whm.completion_status
			t0 = at.Status.UNSUPPORTED
			if res ~= t0 then
				a0 = 145
				invoke _fail
			end
			a0 = comps_p
			invoke whm.completion_result
			if res ~= 0 then
				a0 = 146
				invoke _fail
			end

			// Success
			a0 = 0
			invoke _fail
		end
		ret
	end

emit atom.text
emit pcm.text
emit mx.text
emit spsc.text
emit whm.text

_text_end:

region bss_data, nobits, align=0x1000
align 64
queue:      reserve u8[256]
queue2:     reserve u8[256]
ring:       reserve u8[1024]
ring2:      reserve u8[512]
align 16
queue_bad:  reserve u8[256]
comp_buf:   reserve u8[256]
mixer_voices: reserve u8[1280]
mixer_buses:  reserve u8[256]
mixer_work:   reserve u8[1024]
pcm_data:     reserve u8[256]
channel_gains: reserve u8[64]
decoder:      reserve u8[128]
decoder_ops:  reserve u8[64]
_mem_end:
end

emit bss_data
