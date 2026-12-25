// Whismur: freestanding block scheduler. Dispatch/join are host barriers;
// no worker spins, takes a lock, or modifies another worker's state.
module_version 1, 0, 0

import "types.asm" as at
import "mixer.asm" as mx
import "whismur_types.asm" as wt
import "whismur_commands.asm" as commands
import "whismur_reduce.asm" as combine

// hydro: function init(engine: *wt.Engine, lanes: *wt.Lane, count: usize): i32
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function begin_block(engine: *wt.Engine, frames: u32): i32
contract begin_block
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 32
	stack_net 0
end

// hydro: function render_lane(engine: *const wt.Engine, index: usize): i32
contract render_lane
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 1024
	stack_net 0
end

// hydro: function finish_block(engine: *wt.Engine, output: *f32, samples: usize): i32
contract finish_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 256
	stack_net 0
end

// hydro: function render(engine: *wt.Engine, output: *f32, samples: usize, frames: u32): i32
contract render
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 1152
	stack_net 0
end

region text, align=16
init:
	do
		let engine @ abi.arg0, lanes @ abi.arg1, count @ abi.arg2, lane @ abi.arg3
		let result @ abi.ret0, tmp @ abi.t0, mixer @ abi.t1
		let rate @ abi.s0, channels @ abi.s1, left @ abi.s2
		if engine == 0 then
			result = at.Status.INVALID
			ret
		end
		if lanes == 0 then
			result = at.Status.INVALID
			ret
		end
		if count == 0 then
			result = at.Status.INVALID
			ret
		end
		tmp = count
		tmp >>= 58 // 64-byte lane stride
		if tmp ~= 0 then
			result = at.Status.OVERFLOW
			ret
		end
		tmp = wt.Lane.SIZE
		tmp *= count
		tmp += lanes
		if tmp <u lanes then
			result = at.Status.OVERFLOW
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			lane = lanes
			left = count
			while left ~= 0 do
				mixer = mem64[lane + wt.Lane.mixer]
				if mixer == 0 then
					goto .invalid
				end
				tmp = mem64[lane + wt.Lane.output]
				if tmp == 0 then
					goto .invalid
				end
				// Reject duplicate worker state at setup, never during dispatch.
				let previous @ abi.s3, other @ abi.s4
				previous = lanes
				while previous <u lane do
					other = mem64[previous + wt.Lane.mixer]
					if other == mixer then
						goto .invalid
					end
					other = mem64[previous + wt.Lane.output]
					if other == tmp then
						goto .invalid
					end
					other = mem64[previous + wt.Lane.commands]
					if other ~= 0 then
						tmp = mem64[lane + wt.Lane.commands]
						if other == tmp then
							goto .invalid
						end
						tmp = mem64[lane + wt.Lane.output]
					end
					previous += wt.Lane.SIZE
				end
				if left == count then
					rate = mem32[mixer + at.Mixer.sample_rate]
					channels = mem32[mixer + at.Mixer.channels]
					if rate == 0 then
						goto .invalid
					end
					if channels == 0 then
						goto .invalid
					end
				end
				tmp = mem32[mixer + at.Mixer.sample_rate]
				if tmp ~= rate then
					goto .invalid
				end
				tmp = mem32[mixer + at.Mixer.channels]
				if tmp ~= channels then
					goto .invalid
				end
				left -= 1
				lane += wt.Lane.SIZE
			end
			mem64[engine + wt.Engine.lanes] = lanes
			mem64[engine + wt.Engine.count] = count
			mem32[engine + wt.Engine.sample_rate] = rate:32
			mem32[engine + wt.Engine.channels] = channels:32
			mem64[engine + wt.Engine.frames] = left
			mem64[engine + wt.Engine.position] = left
			result = at.Status.OK
			goto .done
			.invalid:
			result = at.Status.INVALID
			.done:
		end
		ret
	end

begin_block:
	do
		let engine @ abi.arg0, frames @ abi.arg1, left @ abi.arg2, lane @ abi.arg3
		let result @ abi.ret0, samples @ abi.t0, tmp @ abi.t1
		frames:32 = frames:32
		if engine == 0 then
			result = at.Status.INVALID
			ret
		end
		if frames == 0 then
			result = at.Status.INVALID
			ret
		end
		tmp = mem64[engine + wt.Engine.frames]
		if tmp ~= 0 then
			result = at.Status.BUSY
			ret
		end
		samples = mem32[engine + wt.Engine.channels]
		samples *= frames
		tmp = samples
		tmp >>= 62
		if tmp ~= 0 then
			result = at.Status.OVERFLOW
			ret
		end
		left = mem64[engine + wt.Engine.count]
		if left == 0 then
			result = at.Status.INVALID
			ret
		end
		lane = mem64[engine + wt.Engine.lanes]
		let worker @ abi.s0, required @ abi.s1
		frame save abi.s0, abi.s1, align 16
			while left ~= 0 do
				tmp = mem64[lane + wt.Lane.capacity]
				if tmp <u samples then
					goto .short
				end
				// Preflight every mixer before draining any queue or advancing voices.
				worker = mem64[lane + wt.Lane.mixer]
				tmp = mem32[worker + at.Mixer.bus_cap]
				tmp += 1
				required = mem32[engine + wt.Engine.channels]
				required *= tmp
				tmp = mem64[worker + at.Mixer.work_floats]
				if tmp <u required then
					goto .short
				end
				tmp = 0
				mem64[lane + wt.Lane.rendered] = tmp
				lane += wt.Lane.SIZE
				left -= 1
			end
			mem64[engine + wt.Engine.frames] = frames
			result = at.Status.OK
			goto .done
			.short:
			result = at.Status.BUFFER
			.done:
		end
		ret
	end

render_lane:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, tmp @ abi.t0, result @ abi.ret0
		let lane @ abi.s0, frames @ abi.s1
		if a0 == 0 then
			result = at.Status.INVALID
			ret
		end
		tmp = mem64[a0 + wt.Engine.count]
		if a1 >=u tmp then
			result = at.Status.INVALID
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			frames = mem64[a0 + wt.Engine.frames]
			lane = mem64[a0 + wt.Engine.lanes]
			tmp = wt.Lane.SIZE
			tmp *= a1
			lane += tmp
			tmp = mem64[lane + wt.Lane.rendered]
			if frames == 0 then
				result = at.Status.INVALID
			elseif tmp ~= 0 then
				result = at.Status.BUSY
			else
				a0 = mem64[lane + wt.Lane.commands]
				if a0 ~= 0 then
					a1 = mem64[lane + wt.Lane.mixer]
					invoke commands.drain
				end
				a0 = mem64[lane + wt.Lane.mixer]
				a1 = mem64[lane + wt.Lane.output]
				a2 = frames
				invoke mx.render_f32
				if result == frames then
					mem64[lane + wt.Lane.rendered] = frames
					result = at.Status.OK
				end
			end
		end
		ret
	end

finish_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		let lane @ abi.t0, tmp @ abi.t1, engine @ abi.s0, frames @ abi.s1
		if a0 == 0 then
			result = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			result = at.Status.INVALID
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			engine = a0
			frames = mem64[engine + wt.Engine.frames]
			a3 = mem32[engine + wt.Engine.channels]
			a3 *= frames
			if frames == 0 then
				result = at.Status.INVALID
			elseif a2 <u a3 then
				result = at.Status.BUFFER
			else
				a0 = mem64[engine + wt.Engine.lanes]
				lane = a0
				a2 = mem64[engine + wt.Engine.count]
				while a2 ~= 0 do
					tmp = mem64[lane + wt.Lane.rendered]
					if tmp ~= frames then
						result = at.Status.NEED_MORE
						goto .done
					end
					lane += wt.Lane.SIZE
					a2 -= 1
				end
				a2 = a1
				a1 = mem64[engine + wt.Engine.count]
				invoke combine.reduce
				tmp = mem64[engine + wt.Engine.position]
				tmp += frames
				mem64[engine + wt.Engine.position] = tmp
				tmp = 0
				mem64[engine + wt.Engine.frames] = tmp
				result = at.Status.OK
			end
			.done:
		end
		ret
	end

render:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, tmp @ abi.t0
		let engine @ abi.s0, destination @ abi.s1, samples @ abi.s2, index @ abi.s3
		if a0 == 0 then
			result = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			result = at.Status.INVALID
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			engine = a0
			destination = a1
			samples = a2
			a1:32 = a3:32
			tmp = mem32[engine + wt.Engine.channels]
			tmp *= a1
			if tmp >u samples then
				result = at.Status.BUFFER
				goto .done
			end
			invoke begin_block
			if result ~= 0 then
				goto .done
			end
			index = 0
			.loop:
			a0 = engine
			a1 = index
			invoke render_lane
			if result ~= 0 then
				goto .done
			end
			index += 1
			tmp = mem64[engine + wt.Engine.count]
			if index <u tmp then
				goto .loop
			end
			a0 = engine
			a1 = destination
			a2 = samples
			invoke finish_block
			.done:
		end
		ret
	end
end
