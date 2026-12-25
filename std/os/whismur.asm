// Hosted Whismur playback. One control thread, one private render worker.
module_version 1, 0, 0

import "../atomic.asm" as atom
import "../audio/types.asm" as at
import "../audio/whismur_types.asm" as wt
import "../audio/whismur.asm" as mix
import "audio.asm" as audio
import "thread.asm" as thread
import "time.asm" as clock

if_abi linux
	_CALLER_STACK = 1
else
	_CALLER_STACK = 0
end

// Zero before first use. Borrow all storage through successful join.
struct Player, layout=c
	worker: u64[8]
	engine: ptr
	stream: ptr
	output: ptr
	samples: usize
	frames: u32
	active: u32
	poll_ns: u64
	stopping: u32
	failure: i32
end
assert Player.engine == thread.Thread.SIZE

// hydro: function start(player: *Player, stack_desc: *const thread.ThreadStack): i32
contract start
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// Worker error, or zero. A failed worker still needs stop().
// hydro: function status(player: *const Player): i32
contract status
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// Returns join status, not worker status. Retry on join failure.
// hydro: function stop(player: *Player): i32
contract stop
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

contract _run
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

region text, align=16
start:
	do
		let player @ abi.arg0, desc @ abi.arg1, engine @ abi.arg2, device @ abi.arg3
		let tmp @ abi.t0, value @ abi.t1, result @ abi.ret0, state @ abi.s0
		if player == 0 then
			goto .invalid
		end
		tmp = mem32[player + Player.active]
		if tmp ~= 0 then
			result = at.Status.BUSY
			ret
		end
		tmp = _CALLER_STACK
		if tmp ~= 0 then
			// Leave room for the render call chain, trampoline and signal frames.
			if desc == 0 then
				goto .invalid
			end
			tmp = mem64[desc + thread.ThreadStack.size]
			movi @value, 16384
			if tmp <u value then
				goto .invalid
			end
			value = mem64[desc + thread.ThreadStack.base]
			tmp += value
			if tmp <u value then
				goto .invalid
			end
		end
		engine = mem64[player + Player.engine]
		device = mem64[player + Player.stream]
		if engine == 0 then
			goto .invalid
		end
		if device == 0 then
			goto .invalid
		end
		tmp = mem64[player + Player.output]
		if tmp == 0 then
			goto .invalid
		end
		tmp = mem64[player + Player.poll_ns]
		if tmp == 0 then
			goto .invalid
		end
		tmp = mem64[engine + wt.Engine.frames]
		if tmp ~= 0 then
			goto .invalid
		end
		tmp = mem16[device + audio.AudioStream.format]
		if tmp ~= audio.FMT_PCM_F32 then
			goto .invalid
		end
		tmp = mem32[device + audio.AudioStream.state]
		tmp &= audio._STATE_OPEN | audio._STATE_PAUSED
		if tmp ~= audio._STATE_OPEN then
			goto .invalid
		end
		tmp = mem32[engine + wt.Engine.sample_rate]
		value = mem32[device + audio.AudioStream.sample_rate]
		if tmp ~= value then
			goto .invalid
		end
		tmp = mem16[device + audio.AudioStream.channels]
		value = mem32[engine + wt.Engine.channels]
		if tmp ~= value then
			goto .invalid
		end
		value = mem32[player + Player.frames]
		if value == 0 then
			goto .invalid
		end
		tmp *= value
		value = mem64[player + Player.samples]
		if tmp >u value then
			result = at.Status.BUFFER
			ret
		end
		frame save abi.lr, abi.s0, align 16
			state = player
			tmp = 0
			mem32[player + Player.stopping] = tmp:32
			mem32[player + Player.failure] = tmp:32
			device = desc
			engine = player
			addr.near @desc, _run
			invoke thread.spawn
			if result == 0 then
				tmp = 1
				mem32[state + Player.active] = tmp:32
			else
				result = at.Status.IO
			end
		end
		ret
		.invalid:
		result = at.Status.INVALID
		ret
	end

status:
	do
		let player @ abi.arg0, result @ abi.ret0
		if player == 0 then
			result = at.Status.INVALID
			ret
		end
		player += Player.failure
		frame save abi.lr, align 16
			invoke atom.load_acquire_u32
			result = sext32(result)
		end
		ret
	end

stop:
	do
		let player @ abi.arg0, value @ abi.arg1, result @ abi.ret0, state @ abi.s0
		if player == 0 then
			result = at.Status.INVALID
			ret
		end
		value = mem32[player + Player.active]
		if value == 0 then
			result = 0
			ret
		end
		frame save abi.lr, abi.s0, align 16
			state = player
			player += Player.stopping
			value = 1
			invoke atom.store_release_u32
			player = state
			invoke thread.join
			if result == 0 then
				mem32[state + Player.active] = result:32
			else
				result = at.Status.IO
			end
		end
		ret
	end

_run:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let result @ abi.ret0, tmp @ abi.t0
		let player @ abi.s0, device @ abi.s1, cursor @ abi.s2, pending @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			player = a0
			device = mem64[player + Player.stream]
			pending = 0
			.loop:
			a0 = player
			a0 += Player.stopping
			invoke atom.load_acquire_u32
			if result ~= 0 then
				goto .done
			end
			if pending == 0 then
				a0 = device
				invoke audio.writable_frames
				if result == 0 then
					// A full push backend still needs to collect device credits.
					a0 = device
					a1 = 0
					a2 = 0
					invoke audio.write_frames
					if result <s 0 then
						goto .io
					end
					a0 = device
					invoke audio.writable_frames
					if result == 0 then
						goto .wait
					end
				end
				pending = mem32[player + Player.frames]
				cursor = mem64[player + Player.output]
				a0 = mem64[player + Player.engine]
				a1 = cursor
				a2 = mem64[player + Player.samples]
				a3 = pending
				invoke mix.render
				if result ~= 0 then
					a1 = result
					goto .failed
				end
			end
			a0 = device
			a1 = cursor
			a2 = pending
			invoke audio.write_frames
			if result >u pending then
				goto .io
			end
			if result ~= 0 then
				pending -= result
				tmp = mem32[device + audio.AudioStream.frame_bytes]
				tmp *= result
				cursor += tmp
				goto .loop
			end
			.wait:
			a0 = mem64[player + Player.poll_ns]
			invoke clock.sleep_ns
			if result == 0 then
				goto .loop
			end
			.io:
			a1 = at.Status.IO
			.failed:
			a0 = player
			a0 += Player.failure
			invoke atom.store_release_u32
			.done:
			result = 0
		end
		ret
	end
end
