// GFX10.3 BVH4 wire format (RADV bvh_defines.h and encode.h).
// Align nodes to 64 bytes. A child ID is (byte_offset >> 3) | type;
// add it to (base_va >> 3) in 64 bits before issuing the next MIMG.
module_version 1, 0, 0

TRI0 = 0
BOX32 = 5
INVALID_NODE = 0xffffffff

struct AmdBvhBox32, layout=c
	children: u32[4]
	bounds: f32[24]
	flags: u32
	reserved: u32[3]
end
assert AmdBvhBox32.bounds == 16
assert AmdBvhBox32.flags == 112
assert AmdBvhBox32.SIZE == 128

struct AmdBvhTri0, layout=c
	vertices: f32[9]
	reserved: u32[3]
	triangle_id: u32
	geometry_id_and_flags: u32
	reserved2: u32
	control: u32
end
assert AmdBvhTri0.triangle_id == 48
assert AmdBvhTri0.control == 60
assert AmdBvhTri0.SIZE == 64

if_abi none
else
	// Four encoded IDs and four (min.xyz, max.xyz) pairs, in matching order.
	// Use INVALID_NODE and NaN bounds for empty slots. Inputs must not overlap output.
	// hydro: function pack_box32(output: *AmdBvhBox32, children: *const u32, bounds: *const f32)
	contract pack_box32
		inputs abi.arg0, abi.arg1, abi.arg2
		clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function pack_tri0(output: *AmdBvhTri0, vertices: *const f32, triangle_id: u32, geometry_id_and_flags: u32)
	contract pack_tri0
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// Zero-based BVH resource covering the 48-bit VA space, not a linear buffer V#.
	// hydro: function make_bvh_srsrc(output: *u32)
	contract make_bvh_srsrc
		inputs abi.arg0
		clobbers abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// Register numbers (not tuple indices). Returns packed little-endian words,
	// or zero for an invalid VGPR range or unaligned/non-general SGPR tuple.
	// hydro: function enc_bvh64_intersect_ray(destination: u32, address: u32, resource: u32): u64
	contract enc_bvh64_intersect_ray
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.arg0, abi.arg2, abi.t0, flags
		stack_max 0
		stack_net 0
	end

	region text, align=16
	pack_box32:
		do
			let dst @ abi.arg0, ids @ abi.arg1, bounds @ abi.arg2, bits_value @ abi.t0, left @ abi.t1
			left = 4
			.ids:
			bits_value:32 = mem32[ids]
			mem32[dst] = bits_value:32
			ids += 4
			dst += 4
			left -= 1
			if left ~= 0 then
				goto .ids
			end
			left = 24
			.bounds:
			bits_value:32 = mem32[bounds]
			mem32[dst] = bits_value:32
			bounds += 4
			dst += 4
			left -= 1
			if left ~= 0 then
				goto .bounds
			end
			mem64[dst] = left
			mem64[dst + 8] = left
			ret
		end

	pack_tri0:
		do
			let dst @ abi.arg0, src @ abi.arg1, primitive @ abi.arg2, geometry @ abi.arg3, bits_value @ abi.t0, left @ abi.t1
			left = 9
			.vertices:
			bits_value:32 = mem32[src]
			mem32[dst] = bits_value:32
			src += 4
			dst += 4
			left -= 1
			if left ~= 0 then
				goto .vertices
			end
			mem32[dst] = left:32
			mem32[dst + 4] = left:32
			mem32[dst + 8] = left:32
			mem32[dst + 12] = primitive:32
			mem32[dst + 16] = geometry:32
			mem32[dst + 20] = left:32
			bits_value = 9 // Return weights of vertices 1 and 2.
			mem32[dst + 24] = bits_value:32
			ret
		end

	make_bvh_srsrc:
		do
			let dst @ abi.arg0, bits_value @ abi.t0
			bits_value = 0
			mem32[dst] = bits_value:32
			movi @bits_value:32, 0x80000000 // closest-first box sort
			mem32[dst + 4] = bits_value:32
			movi @bits_value:32, 0xffffffff
			mem32[dst + 8] = bits_value:32
			movi @bits_value:32, 0x810003ff // BVH, return IJ, size minus one in 64-byte units
			mem32[dst + 12] = bits_value:32
			ret
		end

	enc_bvh64_intersect_ray:
		do
			let dst @ abi.arg0, address @ abi.arg1, resource @ abi.arg2, value @ abi.t0, result @ abi.ret0
			if dst:32 >u 252 then
				goto .invalid
			end
			if address:32 >u 244 then
				goto .invalid
			end
			if resource:32 >u 100 then
				goto .invalid
			end
			value := resource
			value &= 3
			if value ~= 0 then
				goto .invalid
			end
			resource <<= 14
			dst <<= 8
			dst |= resource
			dst:32 |= address:32
			dst <<= 32
			movi @value:32, 0xf19c9f01
			dst |= value
			result := dst
			ret
			.invalid:
			result = 0
			ret
		end
	end
end
