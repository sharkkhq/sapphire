// Kyogre Standard Library — Layer 1: Composable Vulkan Runtime Helpers (AArch64)
// Zero OS, Win32, or PE dependencies (composes only with std/gfx/vulkan.asm).
// Emits 0 bytes on import. All helpers are contract-proven and platform-neutral.

if_arch aarch64

import "vulkan.asm" as vk

contract find_memory_type
    inputs x0, x1, x2
    outputs x0
    clobbers x3, x4, x5, x6, x7, flags
    stack_max 0
    stack_net 0
end

contract fill_image_barrier
    inputs x0, x1, x2, x3, x4, x5, x6
    clobbers x7
    stack_max 0
    stack_net 0
end

contract fill_buffer_image_copy
    inputs x0, x1, x2
    clobbers x3
    stack_max 0
    stack_net 0
end

region text, align=16

// find_memory_type(x0 = VkPhysicalDeviceMemoryProperties*, w1 = type_bits, w2 = req_flags)
//   -> w0 = matching memoryTypeIndex, or -1 (0xFFFFFFFF) if none
align 4
find_memory_type:
    ldr w3, [x0, 0]             // memoryTypeCount
    add x4, x0, 4               // &memoryTypes[0] (8 bytes each: { propertyFlags, heapIndex })
    mov w5, 0                   // i = 0
.lp:
    cmp w5, w3
    b.hs .none
    mov w6, 1
    lsl w6, w6, w5
    tst w1, w6
    b.eq .next
    ldr w7, [x4]                // memoryTypes[i].propertyFlags
    and w7, w7, w2
    cmp w7, w2
    b.eq .found
.next:
    add x4, x4, 8
    add w5, w5, 1
    b .lp
.found:
    mov w0, w5
    ret
.none:
    mov w0, -1
    ret

// fill_image_barrier(x0 = VkImageMemoryBarrier*, x1 = image, w2 = aspect_mask,
//                     w3 = old_layout, w4 = new_layout, w5 = src_access, w6 = dst_access)
align 4
fill_image_barrier:
    mov w7, vk.VK_STYPE_IMAGE_MEMORY_BARRIER
    str w7, [x0, vk.VkImageMemoryBarrier.s_type]
    str wzr, [x0, vk.VkImageMemoryBarrier._pad0]
    str xzr, [x0, vk.VkImageMemoryBarrier.p_next]
    str w5, [x0, vk.VkImageMemoryBarrier.src_access]
    str w6, [x0, vk.VkImageMemoryBarrier.dst_access]
    str w3, [x0, vk.VkImageMemoryBarrier.old_layout]
    str w4, [x0, vk.VkImageMemoryBarrier.new_layout]
    mov w7, -1                  // VK_QUEUE_FAMILY_IGNORED
    str w7, [x0, vk.VkImageMemoryBarrier.src_queue_fam]
    str w7, [x0, vk.VkImageMemoryBarrier.dst_queue_fam]
    str x1, [x0, vk.VkImageMemoryBarrier.image]
    str w2, [x0, vk.VkImageMemoryBarrier.aspect_mask]
    str wzr, [x0, vk.VkImageMemoryBarrier.base_mip]
    mov w7, 1
    str w7, [x0, vk.VkImageMemoryBarrier.level_count]
    str wzr, [x0, vk.VkImageMemoryBarrier.base_layer]
    str w7, [x0, vk.VkImageMemoryBarrier.layer_count]
    str wzr, [x0, vk.VkImageMemoryBarrier._pad1]
    ret

// fill_buffer_image_copy(x0 = VkBufferImageCopy*, w1 = width, w2 = height)
align 4
fill_buffer_image_copy:
    str xzr, [x0, vk.VkBufferImageCopy.buf_offset]
    str wzr, [x0, vk.VkBufferImageCopy.buf_row_len]
    str wzr, [x0, vk.VkBufferImageCopy.buf_img_h]
    mov w3, vk.VK_IMAGE_ASPECT_COLOR_BIT
    str w3, [x0, vk.VkBufferImageCopy.aspect_mask]
    str wzr, [x0, vk.VkBufferImageCopy.mip_level]
    str wzr, [x0, vk.VkBufferImageCopy.base_layer]
    mov w3, 1
    str w3, [x0, vk.VkBufferImageCopy.layer_count]
    str wzr, [x0, vk.VkBufferImageCopy.img_off_x]
    str wzr, [x0, vk.VkBufferImageCopy.img_off_y]
    str wzr, [x0, vk.VkBufferImageCopy.img_off_z]
    str w1, [x0, vk.VkBufferImageCopy.img_ext_w]
    str w2, [x0, vk.VkBufferImageCopy.img_ext_h]
    str w3, [x0, vk.VkBufferImageCopy.img_ext_d]
    ret

end

end
