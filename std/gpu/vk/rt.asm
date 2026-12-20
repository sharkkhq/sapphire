// std/gpu/vk/rt.asm — Layer 1: Composable Vulkan Runtime Helpers (All 6 ABIs)
// Zero OS, Win32, or PE dependencies (composes only with std/abi/vulkan.asm).
// Emits 0 bytes on import. Pin-safe, <= 4 GP args, contract-proven across all 6 ABIs.

module_version 1, 0, 0

import "std/abi/vulkan.asm" as vk

// Compact descriptor for portable fill_image_barrier (32 bytes, <= 4 GP args across all 6 ABIs)
struct VkImageBarrierDesc
	image:       u64
	aspect_mask: u32
	old_layout:  u32
	new_layout:  u32
	src_access:  u32
	dst_access:  u32
	_pad0:       u32
end
assert VkImageBarrierDesc.SIZE == 32

// hydro: function find_memory_type(mem_props: *const u8, type_bits: u32, req_flags: u32): i32
contract find_memory_type
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function fill_image_barrier(out_barrier: *vk.VkImageMemoryBarrier, desc: *const VkImageBarrierDesc)
contract fill_image_barrier
	inputs    abi.arg0, abi.arg1
	clobbers  abi.t0, abi.t1
	stack_max 0
	stack_net 0
end

// hydro: function fill_buffer_image_copy(out_copy: *vk.VkBufferImageCopy, width: u32, height: u32)
contract fill_buffer_image_copy
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

region text, align=16

// find_memory_type(arg0 = VkPhysicalDeviceMemoryProperties*, arg1 = type_bits, arg2 = req_flags)
//   -> ret0 = matching memoryTypeIndex, or -1 (0xFFFFFFFF) if none
find_memory_type:
	do
		let props @ abi.arg0, tbits @ abi.arg1, req @ abi.arg2, cur @ abi.arg3
		let idx @ abi.t0, tmp @ abi.t1, res @ abi.ret0
		movi @cur, 0xffffffff
		tbits = tbits & cur
		req = req & cur
		cur = mem32[props]          // memoryTypeCount
		props = props + 4           // &memoryTypes[0] (8B each: { propertyFlags, heapIndex })
		idx = 0
		while idx <u cur do
			tmp := tbits
			tmp = tmp & 1
			if tmp ~= 0 then
				tmp = mem32[props]  // memoryTypes[i].propertyFlags
				tmp = tmp & req
				if tmp == req then
					res := idx
					ret
				end
			end
			props = props + 8
			tbits = tbits >> 1
			idx = idx + 1
		end
		res = -1
		ret
	end

// fill_image_barrier(arg0 = VkImageMemoryBarrier*, arg1 = const VkImageBarrierDesc*)
fill_image_barrier:
	do
		let out @ abi.arg0, desc @ abi.arg1, tmp @ abi.t0, z @ abi.t1
		z = 0
		tmp = vk.VK_STYPE_IMAGE_MEMORY_BARRIER
		mem32[out + vk.VkImageMemoryBarrier.s_type] = tmp
		mem32[out + vk.VkImageMemoryBarrier._pad0] = z
		mem64[out + vk.VkImageMemoryBarrier.p_next] = z
		tmp = mem32[desc + VkImageBarrierDesc.src_access]
		mem32[out + vk.VkImageMemoryBarrier.src_access] = tmp
		tmp = mem32[desc + VkImageBarrierDesc.dst_access]
		mem32[out + vk.VkImageMemoryBarrier.dst_access] = tmp
		tmp = mem32[desc + VkImageBarrierDesc.old_layout]
		mem32[out + vk.VkImageMemoryBarrier.old_layout] = tmp
		tmp = mem32[desc + VkImageBarrierDesc.new_layout]
		mem32[out + vk.VkImageMemoryBarrier.new_layout] = tmp
		movi @tmp, vk.VK_QUEUE_FAMILY_IGNORED
		mem32[out + vk.VkImageMemoryBarrier.src_queue_fam] = tmp
		mem32[out + vk.VkImageMemoryBarrier.dst_queue_fam] = tmp
		tmp = mem64[desc + VkImageBarrierDesc.image]
		mem64[out + vk.VkImageMemoryBarrier.image] = tmp
		tmp = mem32[desc + VkImageBarrierDesc.aspect_mask]
		mem32[out + vk.VkImageMemoryBarrier.aspect_mask] = tmp
		mem32[out + vk.VkImageMemoryBarrier.base_mip] = z
		tmp = 1
		mem32[out + vk.VkImageMemoryBarrier.level_count] = tmp
		mem32[out + vk.VkImageMemoryBarrier.base_layer] = z
		mem32[out + vk.VkImageMemoryBarrier.layer_count] = tmp
		mem32[out + vk.VkImageMemoryBarrier._pad1] = z
		ret
	end

// fill_buffer_image_copy(arg0 = VkBufferImageCopy*, arg1 = width, arg2 = height)
fill_buffer_image_copy:
	do
		let out @ abi.arg0, w @ abi.arg1, h @ abi.arg2, tmp @ abi.t0
		tmp = 0
		mem64[out + vk.VkBufferImageCopy.buf_offset] = tmp
		mem32[out + vk.VkBufferImageCopy.buf_row_len] = tmp
		mem32[out + vk.VkBufferImageCopy.buf_img_h] = tmp
		mem32[out + vk.VkBufferImageCopy.mip_level] = tmp
		mem32[out + vk.VkBufferImageCopy.base_layer] = tmp
		mem32[out + vk.VkBufferImageCopy.img_off_x] = tmp
		mem32[out + vk.VkBufferImageCopy.img_off_y] = tmp
		mem32[out + vk.VkBufferImageCopy.img_off_z] = tmp
		tmp = vk.VK_IMAGE_ASPECT_COLOR_BIT
		mem32[out + vk.VkBufferImageCopy.aspect_mask] = tmp
		tmp = 1
		mem32[out + vk.VkBufferImageCopy.layer_count] = tmp
		mem32[out + vk.VkBufferImageCopy.img_ext_w] = w
		mem32[out + vk.VkBufferImageCopy.img_ext_h] = h
		mem32[out + vk.VkBufferImageCopy.img_ext_d] = tmp
		ret
	end

end
