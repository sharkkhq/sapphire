// Default: deliberately split every block across an odd-sized device ring.
// bench_whismur.py varies these fixture parameters for native measurements.
VOICES = 1
BLOCK = 128
RING = 31
PERIOD = 0
NATIVE = 0
FAULT = 0
DURATION = 500000000
LIMIT = 65536
PROBES = 0

import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf
import "std/atomic.asm" as atom
import "std/os/sync_linux.asm" as sync
import "std/os/thread.asm" as thr
import "std/os/time.asm" as clock
import "std/os/audio.asm" as audio
import "std/os/whismur.asm" as playback
import "std/ds/spsc.asm" as queue
import "std/audio/types.asm" as at
import "std/audio/pcm.asm" as pcm
import "std/audio/mixer.asm" as mx
import "std/audio/whismur_types.asm" as wt
import "std/audio/whismur_reduce.asm" as combine
import "std/audio/whismur_commands.asm" as commands
import "std/audio/whismur.asm" as wh

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit atom.text
emit sync.text
emit thr.text
emit clock.text
emit audio.rodata
emit audio.text
emit queue.text
emit pcm.text
emit mx.text
emit commands.text
emit combine.text
emit wh.text
emit playback.text

// The simulated device consumes at most one period per credit. A zero
// return forces the worker to poll again without advancing the mix.
sink:
	do
		let data @ abi.arg1, count @ abi.arg2, tmp @ abi.t0, value @ abi.t1, result @ abi.ret0
		let base @ abi.s0, source @ abi.s1, frames @ abi.s2, used @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			addr.near @base, report
			source = data
			frames = count
			used = mem64[base + 8]
			if frames == 0 then
				goto .wait
			end
			movi @tmp, LIMIT
			if used >=u tmp then
				goto .wait
			end
			tmp = FAULT
			if tmp ~= 0 then
				result = audio.ERR_IO
				goto .done
			end
			invoke clock.clock_monotonic_ns
			value = mem64[base + 16]
			if result <u value then
				goto .wait
			end
			if value == 0 then
				value = result
			end
			movi @tmp, PERIOD
			if tmp ~= 0 then
				// The backend can offer several queued blocks in one call.
				if frames >u BLOCK then
					frames = BLOCK
				end
			end
			value += tmp
			mem64[base + 16] = value
			data = base
			data += 24
			mem64[data + used * 8] = result
			used += 1
			mem64[base + 8] = used
			// Odd ring sizes force partial writes. Check every sample's sign
			// against the alternating clip, including across wrap boundaries.
			tmp = RING
			if tmp == 31 then
				value = mem64[base]
				count = frames
				while count ~= 0 do
					tmp = smem32[source]
					if tmp == 0 then
						goto .bad
					end
					tmp >>= 63
					tmp ^= value
					tmp &= 1
					if tmp ~= 0 then
						goto .bad
					end
					value += 1
					source += 8
					count -= 1
				end
			end
			value = mem64[base]
			value += frames
			mem64[base] = value
			result = frames
			goto .done
			.bad:
			result = audio.ERR_IO
			goto .done
			.wait:
			result = 0
			.done:
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let result @ abi.ret0, tmp @ abi.t0, value @ abi.t1
		let player @ abi.s0, device @ abi.s1, engine @ abi.s2, step @ abi.s3, left @ abi.s4
		addr.near @player, runtime
		addr.near @device, stream
		addr.near @engine, state
		step = 1
		addr.near @a0, mixer
		addr.near @a1, config
		movi @tmp, 48000
		mem32[a1 + at.MixerConfig.sample_rate] = tmp:32
		tmp = 2
		mem32[a1 + at.MixerConfig.channels] = tmp:32
		tmp = VOICES
		mem32[a1 + at.MixerConfig.voice_cap] = tmp:32
		tmp = 1
		mem32[a1 + at.MixerConfig.bus_cap] = tmp:32
		addr.near @tmp, voices
		mem64[a1 + at.MixerConfig.voices] = tmp
		addr.near @tmp, bus
		mem64[a1 + at.MixerConfig.buses] = tmp
		addr.near @tmp, work
		mem64[a1 + at.MixerConfig.work_buf] = tmp
		movi @tmp, BLOCK * 4
		mem64[a1 + at.MixerConfig.work_floats] = tmp
		invoke mx.init
		if result ~= 0 then
			goto .exit
		end
		step = 2
		addr.near @a1, clip
		addr.near @tmp, waveform
		mem64[a1 + at.PlayPcmDesc.data] = tmp
		tmp = 2
		mem64[a1 + at.PlayPcmDesc.frames] = tmp
		mem32[a1 + at.PlayPcmDesc.channels] = tmp:32
		movi @tmp, 48000
		mem32[a1 + at.PlayPcmDesc.sample_rate] = tmp:32
		tmp = at.SampleFormat.F32
		mem32[a1 + at.PlayPcmDesc.format] = tmp:32
		movi @tmp, 0x3f800000
		mem32[a1 + at.PlayPcmDesc.pitch_f32] = tmp:32
		movi @tmp, 0x3b800000
		value = NATIVE
		if value ~= 0 then
			tmp = 0
		end
		mem32[a1 + at.PlayPcmDesc.gain_f32] = tmp:32
		tmp = -1
		mem32[a1 + at.PlayPcmDesc.loop_count] = tmp:32
		left = VOICES
		while left ~= 0 do
			addr.near @a0, mixer
			addr.near @a1, clip
			invoke mx.play_pcm
			if result == 0 then
				goto .exit
			end
			left -= 1
		end
		step = 3
		addr.near @a0, inbox
		addr.near @a1, slots
		a2 = 2
		a3 = 1
		invoke commands.init
		if result ~= 0 then
			goto .exit
		end
		a0 = engine
		addr.near @a1, lane
		addr.near @tmp, inbox
		mem64[a1 + wt.Lane.commands] = tmp
		addr.near @tmp, mixer
		mem64[a1 + wt.Lane.mixer] = tmp
		addr.near @tmp, scratch
		mem64[a1 + wt.Lane.output] = tmp
		movi @tmp, BLOCK * 2
		mem64[a1 + wt.Lane.capacity] = tmp
		a2 = 1
		invoke wh.init
		if result ~= 0 then
			goto .exit
		end
		step = 4
		a0 = device
		addr.near @a1, settings
		movi @tmp, 48000
		mem32[a1 + audio.AudioConfig.sample_rate] = tmp:32
		tmp = 2
		mem16[a1 + audio.AudioConfig.channels] = tmp:32
		tmp = audio.FMT_PCM_F32
		mem16[a1 + audio.AudioConfig.format] = tmp:32
		tmp = RING
		mem32[a1 + audio.AudioConfig.buffer_frames] = tmp:32
		tmp <<= 3
		mem64[a1 + audio.AudioConfig.ring_bytes] = tmp
		addr.near @tmp, ring
		mem64[a1 + audio.AudioConfig.ring_buf] = tmp
		tmp = NATIVE
		if tmp == 0 then
			addr.near @tmp, procs
			addr.near @value, sink
			mem64[tmp + audio.AudioProcs.write] = value
			mem64[a1 + audio.AudioConfig.platform_ctx] = tmp
		end
		invoke audio.open
		if result ~= 0 then
			goto .exit
		end
		step = 5
		mem64[player + playback.Player.engine] = engine
		mem64[player + playback.Player.stream] = device
		addr.near @tmp, output
		mem64[player + playback.Player.output] = tmp
		tmp = BLOCK
		mem32[player + playback.Player.frames] = tmp:32
		movi @tmp, 250000
		mem64[player + playback.Player.poll_ns] = tmp
		addr.near @a1, desc
		addr.near @tmp, worker_stack
		mem64[a1 + thr.ThreadStack.base] = tmp
		tmp = 64
		mem64[a1 + thr.ThreadStack.size] = tmp
		a0 = player
		invoke playback.start
		tmp = at.Status.INVALID
		if result ~= tmp then
			goto .exit
		end
		addr.near @a1, desc
		movi @tmp, 65536
		mem64[a1 + thr.ThreadStack.size] = tmp
		a0 = player
		invoke playback.start
		tmp = at.Status.BUFFER
		if result ~= tmp then
			goto .exit
		end
		step = 6
		movi @tmp, BLOCK * 2
		mem64[player + playback.Player.samples] = tmp
		a0 = player
		addr.near @a1, desc
		invoke playback.start
		if result ~= 0 then
			goto .exit
		end
		step = 7
		a0 = player
		addr.near @a1, desc
		invoke playback.start
		tmp = at.Status.BUSY
		if result ~= tmp then
			goto .exit
		end
		// Submit from the caller, then leave it idle for the entire run.
		addr.near @a0, inbox
		addr.near @a1, change
		tmp = commands.CommandOp.GAIN_MASTER
		mem32[a1 + commands.BusCommand.op] = tmp:32
		movi @tmp, 0x3f000000
		mem64[a1 + commands.BusCommand.value0] = tmp
		addr.near @a2, receipt
		invoke commands.submit_bus
		if result ~= 0 then
			goto .exit
		end
		left = PROBES
		while left ~= 0 do
			.await:
			addr.near @a0, receipt
			invoke commands.completion_ready
			if result == 0 then
				goto .await
			end
			// Vary the phase of submission relative to the device clock.
			movi @a0, 310000
			tmp = left
			tmp <<= 13
			a0 += tmp
			invoke clock.sleep_ns
			invoke clock.clock_monotonic_ns
			addr.near @tmp, delays
			mem64[tmp + left * 8] = result
			addr.near @a0, inbox
			addr.near @a1, change
			addr.near @a2, receipt
			invoke commands.submit_bus
			if result ~= 0 then
				goto .exit
			end
			.observe:
			addr.near @a0, receipt
			invoke commands.completion_ready
			if result == 0 then
				goto .observe
			end
			invoke clock.clock_monotonic_ns
			addr.near @tmp, delays
			value = mem64[tmp + left * 8]
			result -= value
			mem64[tmp + left * 8] = result
			left -= 1
		end
		movi @a0, DURATION
		invoke clock.sleep_ns
		step = 8
		a0 = player
		invoke playback.stop
		if result ~= 0 then
			goto .exit
		end
		a0 = player
		invoke playback.stop
		if result ~= 0 then
			goto .exit
		end
		a0 = device
		invoke audio.close
		if result ~= 0 then
			goto .exit
		end
		step = 9
		a0 = player
		invoke playback.status
		tmp = FAULT
		if tmp ~= 0 then
			tmp = at.Status.IO
			if result ~= tmp then
				goto .exit
			end
			step = 0
			goto .exit
		end
		if result ~= 0 then
			goto .exit
		end
		step = 10
		addr.near @a0, receipt
		invoke commands.completion_status
		if result ~= 0 then
			goto .exit
		end
		addr.near @a1, report
		tmp = mem64[engine + wt.Engine.position]
		mem64[a1 + 16] = tmp
		value = NATIVE
		if value == 0 then
			value = mem64[a1]
			if value <u 256 then
				goto .exit
			end
			tmp -= value
			movi @value, BLOCK + RING
			if tmp >u value then
				goto .exit
			end
		end
		a2 = mem64[a1 + 8]
		a2 <<= 3
		a2 += 24
		tmp = PROBES
		if tmp ~= 0 then
			addr.near @a1, delays
			a1 += 8
			a2 = tmp
			a2 <<= 3
		end
		a0 = 1
		sys_trap sys.SYS_WRITE
		step = 0
		.exit:
		a0 = step
		sys_trap sys.SYS_EXIT_GROUP
		ret
	end
waveform:
	dword 0x3e800000, 0x3e800000, 0xbe800000, 0xbe800000
text_end:
region storage_area, nobits, align=0x1000
inbox: reserve u8[commands.Queue.SIZE]
slots: reserve u8[2 * commands.Command.SIZE]
change: reserve u8[commands.BusCommand.SIZE]
receipt: reserve u8[commands.Completion.SIZE]
runtime: reserve u8[playback.Player.SIZE]
stream: reserve u8[audio.AudioStream.SIZE]
settings: reserve u8[audio.AudioConfig.SIZE]
procs: reserve u8[audio.AudioProcs.SIZE]
state: reserve u8[wt.Engine.SIZE]
lane: reserve u8[wt.Lane.SIZE]
mixer: reserve u8[at.Mixer.SIZE]
config: reserve u8[at.MixerConfig.SIZE]
clip: reserve u8[at.PlayPcmDesc.SIZE]
voices: reserve u8[VOICES * at.Voice.SIZE]
bus: reserve u8[at.Bus.SIZE]
work: reserve u8[BLOCK * 16]
scratch: reserve u8[BLOCK * 8]
output: reserve u8[BLOCK * 8]
ring: reserve u8[RING * 8]
report: reserve u64[LIMIT + 3]
delays: reserve u64[PROBES + 1]
desc: reserve u8[thr.ThreadStack.SIZE]
align 16
worker_stack: reserve u8[65536]
mem_end:
end
emit storage_area
