// Emit atomic.text, stream.text and this module's text once each.
// Caller owns an aligned PcmRing and disjoint storage for capacity frames.
// Initialize before sharing; never reset while either endpoint is active.
// One producer publishes, one device callback consumes into a separate block.
// The driver owns DMA synchronization and cache maintenance after consume.
module_version 1, 0, 0

import "types.asm" as at
import "stream.asm" as stream

// Power-of-two capacity >= 2. Returns at.Status.
// hydro: function init(ring: *at.PcmRing, storage: *f32, capacity: u64, format: *const at.AudioFormat): i32
contract init
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// Returns frames or zero without publishing a partial block.
// hydro: function publish(ring: *at.PcmRing, samples: *const f32, frames: u32): u32
contract publish
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_net 0
end

// Returns real frames, excluding silence. Each short request increments
// ring.underruns once (read on the consumer or after stopping it).
// hydro: function consume(ring: *at.PcmRing, destination: *f32, frames: u32): u32
contract consume
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.lr, flags
	stack_net 0
end

contract _stride
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16
_stride:
	do
		let ring @ abi.arg0, stride @ abi.ret0, value @ abi.t0, expected @ abi.t1
		if ring == 0 then
			stride = 0
			ret
		end
		value = mem32[ring + at.PcmRing.format]
		expected = mem32[ring + at.PcmRing.channels]
		expected <<= 2
		stride = mem32[ring + at.PcmRing.frame_bytes]
		if value ~= at.SampleFormat.F32 then
			stride = 0
		elseif stride ~= expected then
			stride = 0
		end
		ret
	end

init:
	do
		let format @ abi.arg3, value @ abi.t0, stride @ abi.t1, result @ abi.ret0
		if format == 0 then
			goto .invalid
		end
		value = mem32[format + at.AudioFormat.format]
		if value ~= at.SampleFormat.F32 then
			goto .invalid
		end
		value = mem32[format + at.AudioFormat.sample_rate]
		if value == 0 then
			goto .invalid
		end
		value = mem32[format + at.AudioFormat.channels]
		if value == 0 then
			goto .invalid
		end
		value <<= 2
		stride = mem32[format + at.AudioFormat.frame_bytes]
		if value ~= stride then
			goto .invalid
		end
		tail_invoke stream.pcm_ring_init
		.invalid:
		result = at.Status.INVALID
		ret
	end

publish:
	do
		let ring @ abi.arg0, source @ abi.arg1, frames @ abi.arg2, result @ abi.ret0
		let state @ abi.s0, samples @ abi.s1, count @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			state = ring
			samples = source
			count:32 = frames:32
			invoke _stride
			if result == 0 then
				goto .done
			end
			// Only the consumer can move a cursor before our write, freeing space.
			ring = state
			invoke stream.pcm_ring_writable
			if result <u count then
				result = 0
			else
				ring = state
				source = samples
				frames = count
				invoke stream.pcm_ring_write
			end
			.done:
		end
		ret
	end

consume:
	do
		let ring @ abi.arg0, destination @ abi.arg1, frames @ abi.arg2, result @ abi.ret0
		let cursor @ abi.s0, limit @ abi.s1, stride @ abi.s2, zero @ abi.t0
		let state @ abi.s3
		if destination == 0 then
			result = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			state = ring
			cursor = destination
			invoke _stride
			if result == 0 then
				goto .done
			end
			stride = result
			ring = state
			limit:32 = frames:32
			limit *= stride
			limit += cursor
			if limit <u cursor then
				result = 0
			else
				invoke stream.pcm_ring_read
				stride *= result
				cursor += stride
				zero = 0
				while cursor <u limit do
					mem32[cursor] = zero:32
					cursor += 4
				end
			end
			.done:
		end
		ret
	end
end
