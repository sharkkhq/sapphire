// std/alloc/growth.asm — Layer 1: Checked Capacity Growth Policy
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Regions: text (usable standalone via `emit growth.text`, no sibling regions)
//
// Deterministic growth policy:
//   - element_bytes == 0 is invalid -> 0.
//   - Any byte-capacity overflow in old * element_bytes or required * element_bytes
//     is rejected -> 0.
//   - If required <= old capacity, the existing capacity is returned unchanged.
//   - Otherwise capacity starts at max(old, 8) and doubles until it covers
//     required. If a doubling step would overflow element count or byte capacity,
//     the result falls back to the exact required capacity (already verified to
//     fit). Initial 8 can likewise fall back to required when element_bytes is
//     large. The result always satisfies capacity >= required and
//     capacity * element_bytes <= U64_MAX.

module_version 1, 0, 0

MIN_INITIAL_CAPACITY = 8

// hydro: function next_capacity(old: u64, required: u64, element_bytes: u64): u64
contract next_capacity
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 16
	stack_net 0
end

// hydro: function required_bytes(count: usize, stride: usize, prefix: usize): usize
contract required_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_net 0
end

// hydro: function align_up(bytes: usize, alignment: usize): usize
contract align_up
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_net 0
end

region text, align=16

// Zero means an empty request, invalid stride or overflow.
required_bytes:
	do
		let count @ abi.arg0, stride @ abi.arg1, prefix @ abi.arg2
		let result @ abi.ret0, high @ abi.t0
		if stride == 0 then
			result = 0
			ret
		end
		high = umulh(count, stride)
		if high ~= 0 then
			result = 0
			ret
		end
		result := count
		result *= stride
		result += prefix
		if result <u prefix then
			result = 0
		end
		ret
	end

align_up:
	do
		let bytes @ abi.arg0, alignment @ abi.arg1, result @ abi.ret0
		let mask @ abi.t0, rounded @ abi.t1
		mask = alignment
		mask -= 1
		rounded = mask
		rounded &= alignment
		if rounded ~= 0 then
			result = 0
			ret
		end
		rounded = bytes
		rounded += mask
		if rounded <u bytes then
			result = 0
			ret
		end
		mask = 0
		mask -= alignment
		rounded &= mask
		result = rounded
		ret
	end

next_capacity:
	do
		let old @ abi.arg0, required @ abi.arg1, elem @ abi.arg2
		let cap @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		// Zero element stride is invalid.
		if elem == 0 then
			cap = 0
			ret
		end

		// required * elem must fit in u64 (high 64 bits == 0).
		t0 = umulh(required, elem)
		if t0 ~= 0 then
			cap = 0
			ret
		end

		// old * elem must fit in u64 as an existing usable capacity.
		t0 = umulh(old, elem)
		if t0 ~= 0 then
			cap = 0
			ret
		end

		// Already large enough: preserve existing capacity.
		if required <=u old then
			cap := old
			ret
		end

		cap := old
		if cap <u MIN_INITIAL_CAPACITY then
			cap = MIN_INITIAL_CAPACITY
		end

		// Only the final candidate can exceed the checked byte requirement.
		while cap <u required do
			t1 = cap
			t1 <<= 1
			if t1 <u cap then
				cap = required
				ret
			end
			cap = t1
		end
		t0 = umulh(cap, elem)
		if t0 ~= 0 then
			cap = required
		end

		ret
	end

end
