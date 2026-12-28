// Only this fixture owns OS threads. Whismur sees two independent workers.
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf
import "std/atomic.asm" as atom
import "std/os/sync_linux.asm" as sync
import "std/os/thread_linux.asm" as thr
import "std/ds/spsc.hydro" as queue
import "std/audio/types.asm" as at
import "std/audio/pcm.hydro" as pcm
import "std/audio/mixer.hydro" as mx
import "std/audio/whismur_types.asm" as wt
import "std/audio/whismur_reduce.hydro" as combine
import "std/audio/whismur_commands.hydro" as commands
import "std/audio/whismur.hydro" as wh

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit atom.text
emit sync.text
emit thr.text
emit queue.text
emit pcm.text
emit mx.text
emit commands.text
emit combine.text
emit wh.text

worker:
	do
		let index @ abi.arg1, status @ abi.ret0, slot @ abi.t0
		frame save abi.lr, align 16
			index = 1
			invoke wh.render_lane
			addr.near @slot, worker_status
			mem64[slot] = status
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let result @ abi.ret0, tmp @ abi.t0, value @ abi.t1
		let lane @ abi.s0, mixer @ abi.s1, storage @ abi.s2, step @ abi.s3, engine @ abi.s4
		addr.near @engine, state
		addr.near @lane, lanes
		addr.near @mixer, mixers
		addr.near @storage, workspace
		step = 1
		.setup:
		addr.near @a1, config
		movi @tmp, 48000
		mem32[a1 + at.MixerConfig.sample_rate] = tmp:32
		tmp = 2
		mem32[a1 + at.MixerConfig.channels] = tmp:32
		tmp = 1
		mem32[a1 + at.MixerConfig.voice_cap] = tmp:32
		mem32[a1 + at.MixerConfig.bus_cap] = tmp:32
		mem64[a1 + at.MixerConfig.voices] = storage
		storage += at.Voice.SIZE
		mem64[a1 + at.MixerConfig.buses] = storage
		storage += at.Bus.SIZE
		mem64[a1 + at.MixerConfig.work_buf] = storage
		tmp = 8
		mem64[a1 + at.MixerConfig.work_floats] = tmp
		storage += 32
		mem64[lane + wt.Lane.mixer] = mixer
		mem64[lane + wt.Lane.output] = storage
		storage += 16
		tmp = 4
		mem64[lane + wt.Lane.capacity] = tmp
		a0 = mixer
		invoke mx.init
		if result ~= 0 then
			goto .fail
		end
		a0 = mixer
		a1 = 0
		a2 = 0
		invoke mx.set_master_flags
		addr.near @a1, source_desc
		addr.near @tmp, source_pcm
		mem64[a1 + at.PlayPcmDesc.data] = tmp
		tmp = 4
		mem64[a1 + at.PlayPcmDesc.frames] = tmp
		movi @tmp, 48000
		mem32[a1 + at.PlayPcmDesc.sample_rate] = tmp:32
		tmp = 2
		mem32[a1 + at.PlayPcmDesc.channels] = tmp:32
		tmp = at.SampleFormat.F32
		mem32[a1 + at.PlayPcmDesc.format] = tmp:32
		movi @tmp, 0x3f800000
		mem32[a1 + at.PlayPcmDesc.gain_f32] = tmp:32
		mem32[a1 + at.PlayPcmDesc.pitch_f32] = tmp:32
		if step == 1 then
			a0 = mixer
			invoke mx.play_pcm
			if result == 0 then
				goto .fail
			end
		else
			addr.near @a0, inbox
			mem64[lane + wt.Lane.commands] = a0
			addr.near @a1, slots
			a2 = 2
			a3 = 1
			invoke commands.init
			if result ~= 0 then
				goto .fail
			end
			addr.near @a0, inbox
			addr.near @a1, source_desc
			addr.near @a2, receipt
			invoke commands.submit_play_pcm
			if result ~= 0 then
				goto .fail
			end
		end
		lane += wt.Lane.SIZE
		mixer += at.Mixer.SIZE
		step += 1
		if step == 2 then
			goto .setup
		end
		addr.near @lane, lanes
		addr.near @tmp, inbox
		mem64[lane + wt.Lane.commands] = tmp
		a0 = engine
		a1 = lane
		a2 = 2
		invoke wh.init
		tmp = at.Status.INVALID
		if result ~= tmp then
			goto .fail
		end
		tmp = 0
		mem64[lane + wt.Lane.commands] = tmp
		a0 = engine
		a1 = lane
		a2 = 2
		invoke wh.init
		if result ~= 0 then
			goto .fail
		end
		step = 4
		a0 = engine
		a1 = 3
		invoke wh.begin_block
		tmp = at.Status.BUFFER
		if result ~= tmp then
			goto .fail
		end
		// A bad second lane must not advance the first or wedge the block.
		mixer = mem64[lane + wt.Lane.SIZE + wt.Lane.mixer]
		tmp = 3
		mem64[mixer + at.Mixer.work_floats] = tmp
		a0 = engine
		addr.near @a1, serial_pcm
		a2 = 4
		a3 = 2
		invoke wh.render
		tmp = at.Status.BUFFER
		if result ~= tmp then
			goto .fail
		end
		tmp = 8
		mem64[mixer + at.Mixer.work_floats] = tmp
		step = 5
		a0 = engine
		a1 = 2
		invoke wh.begin_block
		if result ~= 0 then
			goto .fail
		end
		step = 6
		a0 = engine
		addr.near @a1, parallel_pcm
		a2 = 4
		invoke wh.finish_block
		tmp = at.Status.NEED_MORE
		if result ~= tmp then
			goto .fail
		end
		step = 7
		addr.near @a0, worker
		a1 = engine
		addr.near @a2, worker_top
		addr.near @a3, worker_id
		invoke thr.spawn
		if result <=s 0 then
			goto .fail
		end
		step = 8
		a0 = engine
		a1 = 0
		invoke wh.render_lane
		if result ~= 0 then
			goto .fail
		end
		addr.near @a0, worker_id
		invoke thr.join
		if result ~= 0 then
			goto .fail
		end
		addr.near @tmp, worker_status
		tmp = mem64[tmp]
		if tmp ~= 0 then
			goto .fail
		end
		addr.near @a0, receipt
		invoke commands.completion_result
		if result == 0 then
			goto .fail
		end
		step = 9
		a0 = engine
		a1 = 1
		invoke wh.render_lane
		tmp = at.Status.BUSY
		if result ~= tmp then
			goto .fail
		end
		step = 10
		a0 = engine
		addr.near @a1, parallel_pcm
		a2 = 3
		invoke wh.finish_block
		tmp = at.Status.BUFFER
		if result ~= tmp then
			goto .fail
		end
		step = 11
		a0 = engine
		addr.near @a1, parallel_pcm
		a2 = 4
		invoke wh.finish_block
		if result ~= 0 then
			goto .fail
		end
		step = 12
		a0 = engine
		addr.near @a1, serial_pcm
		a2 = 4
		a3 = 2
		invoke wh.render
		if result ~= 0 then
			goto .fail
		end
		tmp = mem64[engine + wt.Engine.position]
		if tmp ~= 4 then
			goto .fail
		end
		addr.near @a0, parallel_pcm
		addr.near @a1, serial_pcm
		addr.near @a2, expected_pcm
		step = 13
		while step <u 17 do
			tmp = mem32[a0]
			// The second half of the clip reverses polarity. A cursor reset must fail.
			value = mem32[a1]
			movi @a3, 0x80000000
			value ^= a3
			if tmp ~= value then
				goto .fail
			end
			value = mem32[a2]
			// Equal-power center pan uses a polynomial sine approximation.
			if step <u 15 then
				tmp -= value
				tmp += 8
				if tmp >u 16 then
					goto .fail
				end
			elseif tmp ~= value then
				goto .fail
			end
			a0 += 4
			a1 += 4
			a2 += 4
			step += 1
		end
		step = 0
		.fail:
		a0 = step
		sys_trap sys.SYS_EXIT_GROUP
		ret
	end

source_pcm:
	dword 0x3e800000, 0xbe000000, 0x3f400000, 0xbf400000
	dword 0xbe800000, 0x3e000000, 0xbf400000, 0x3f400000
expected_pcm:
	dword 0x3eb504f3, 0xbe3504f3, 0x3f800000, 0xbf800000
text_end:
region storage_area, nobits, align=0x1000
inbox: reserve u8[commands.Queue.SIZE]
slots: reserve u8[2 * commands.Command.SIZE]
receipt: reserve u8[commands.Completion.SIZE]
state: reserve u8[wt.Engine.SIZE]
lanes: reserve u8[2 * wt.Lane.SIZE]
mixers: reserve u8[2 * at.Mixer.SIZE]
config: reserve u8[at.MixerConfig.SIZE]
source_desc: reserve u8[at.PlayPcmDesc.SIZE]
workspace: reserve u8[2 * (at.Voice.SIZE + at.Bus.SIZE + 48)]
parallel_pcm: reserve u8[16]
serial_pcm: reserve u8[16]
worker_id: reserve u8[8]
worker_status: reserve u8[8]
align 16
worker_stack: reserve u8[65536]
worker_top:
mem_end:
end
emit storage_area
